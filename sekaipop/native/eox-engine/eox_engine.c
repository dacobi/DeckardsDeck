// Echoes Of XMMS (EOX) — native FFmpeg (libavformat/libavcodec/libswresample)
// + PipeWire/PulseAudio (libpulse-simple) audio decoding & FFT telemetry engine.
//
// Controlled via newline-delimited JSON on stdin; emits JSON events on stdout.
// Routes through PipeWire's default system sink (pa_simple dev=NULL) so audio
// automatically follows DeckardsDeck's active system output and EasyEffects EQ.

#define _POSIX_C_SOURCE 200809L

#include <ctype.h>
#include <math.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/channel_layout.h>
#include <libavutil/dict.h>
#include <libavutil/mathematics.h>
#include <libavutil/opt.h>
#include <libswresample/swresample.h>

#include <pulse/error.h>
#include <pulse/simple.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

#define OUT_RATE       48000
#define OUT_CHANNELS   2
#define CHUNK_FRAMES   960      // 20 ms at 48 kHz -> ultra-responsive pause/seek
#define FFT_N          256
#define NUM_BARS       16
#define WAVE_POINTS    32
#define PATH_MAX_LEN   4096

typedef enum {
    STATE_STOPPED = 0,
    STATE_PLAYING = 1,
    STATE_PAUSED  = 2
} PlayState;

typedef struct {
    pthread_mutex_t mu;
    pthread_cond_t  cv;

    bool quit;
    PlayState state;
    PlayState desired_state;

    bool load_pending;
    char pending_path[PATH_MAX_LEN];
    bool pending_autoplay;

    bool seek_pending;
    double seek_target;

    float volume;   // 0.0 .. 1.0
    float balance;  // -1.0 (left) .. +1.0 (right)

    char current_path[PATH_MAX_LEN];
    double duration;
    double position;
} Engine;

static Engine g_eng;
static pthread_mutex_t g_stdout_mu = PTHREAD_MUTEX_INITIALIZER;

static double mono_now_sec(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1e-9;
}

static void json_write_escaped(FILE *fp, const char *s) {
    fputc('"', fp);
    if (s) {
        for (const unsigned char *p = (const unsigned char *)s; *p; p++) {
            switch (*p) {
                case '"':  fputs("\\\"", fp); break;
                case '\\': fputs("\\\\", fp); break;
                case '\b': fputs("\\b", fp);  break;
                case '\f': fputs("\\f", fp);  break;
                case '\n': fputs("\\n", fp);  break;
                case '\r': fputs("\\r", fp);  break;
                case '\t': fputs("\\t", fp);  break;
                default:
                    if (*p < 0x20)
                        fprintf(fp, "\\u%04x", *p);
                    else
                        fputc(*p, fp);
                    break;
            }
        }
    }
    fputc('"', fp);
}

static const char *state_str(PlayState s) {
    switch (s) {
        case STATE_PLAYING: return "playing";
        case STATE_PAUSED:  return "paused";
        default:            return "stopped";
    }
}

static void emit_state(PlayState s) {
    pthread_mutex_lock(&g_stdout_mu);
    fprintf(stdout, "{\"type\":\"state\",\"state\":\"%s\"}\n", state_str(s));
    fflush(stdout);
    pthread_mutex_unlock(&g_stdout_mu);
}

static void emit_eof(void) {
    pthread_mutex_lock(&g_stdout_mu);
    fputs("{\"type\":\"eof\"}\n", stdout);
    fflush(stdout);
    pthread_mutex_unlock(&g_stdout_mu);
}

static void emit_error(const char *msg) {
    pthread_mutex_lock(&g_stdout_mu);
    fputs("{\"type\":\"error\",\"message\":", stdout);
    json_write_escaped(stdout, msg ? msg : "unknown error");
    fputs("}\n", stdout);
    fflush(stdout);
    pthread_mutex_unlock(&g_stdout_mu);
}

static const char *dict_get_ci(AVDictionary *d, const char *key) {
    if (!d)
        return NULL;
    AVDictionaryEntry *e = av_dict_get(d, key, NULL, 0);
    return (e && e->value && e->value[0]) ? e->value : NULL;
}

static void emit_meta_event(
    const char *event_type,
    const char *path,
    AVFormatContext *fmt,
    AVStream *st,
    AVCodecParameters *par
) {
    const char *title = dict_get_ci(fmt->metadata, "title");
    if (!title && st) title = dict_get_ci(st->metadata, "title");
    const char *artist = dict_get_ci(fmt->metadata, "artist");
    if (!artist && st) artist = dict_get_ci(st->metadata, "artist");
    const char *album = dict_get_ci(fmt->metadata, "album");
    if (!album && st) album = dict_get_ci(st->metadata, "album");

    double dur = 0.0;
    if (fmt->duration > 0 && fmt->duration != AV_NOPTS_VALUE)
        dur = (double)fmt->duration / (double)AV_TIME_BASE;
    else if (st && st->duration > 0 && st->duration != AV_NOPTS_VALUE)
        dur = (double)st->duration * av_q2d(st->time_base);

    int64_t br = 0;
    if (par && par->bit_rate > 0)
        br = par->bit_rate / 1000;
    else if (fmt->bit_rate > 0)
        br = fmt->bit_rate / 1000;

    int sr = par ? par->sample_rate : 0;
    int ch = par ? par->ch_layout.nb_channels : 0;

    pthread_mutex_lock(&g_stdout_mu);
    fprintf(stdout, "{\"type\":\"%s\",\"path\":", event_type);
    json_write_escaped(stdout, path);
    fputs(",\"title\":", stdout);
    json_write_escaped(stdout, title ? title : "");
    fputs(",\"artist\":", stdout);
    json_write_escaped(stdout, artist ? artist : "");
    fputs(",\"album\":", stdout);
    json_write_escaped(stdout, album ? album : "");
    fprintf(
        stdout,
        ",\"duration\":%.3f,\"bitrate\":%lld,\"sampleRate\":%d,\"channels\":%d}\n",
        dur,
        (long long)br,
        sr,
        ch
    );
    fflush(stdout);
    pthread_mutex_unlock(&g_stdout_mu);
}

static void probe_file(const char *path) {
    if (!path || !path[0])
        return;
    AVFormatContext *fmt = NULL;
    if (avformat_open_input(&fmt, path, NULL, NULL) < 0)
        return;
    if (avformat_find_stream_info(fmt, NULL) < 0) {
        avformat_close_input(&fmt);
        return;
    }
    int idx = av_find_best_stream(fmt, AVMEDIA_TYPE_AUDIO, -1, -1, NULL, 0);
    AVStream *st = (idx >= 0) ? fmt->streams[idx] : NULL;
    AVCodecParameters *par = st ? st->codecpar : NULL;
    emit_meta_event("probe_result", path, fmt, st, par);
    avformat_close_input(&fmt);
}

// ── Real-time 16-band logarithmic spectrum + 32-sample oscilloscope ──────────

typedef struct {
    float ring[FFT_N];
    int   pos;
    float smooth_bars[NUM_BARS];
    float hann[FFT_N];
    float cos_tab[FFT_N / 2][FFT_N];
    float sin_tab[FFT_N / 2][FFT_N];
    int   band_lo[NUM_BARS];
    int   band_hi[NUM_BARS];
} VizState;

static void viz_init(VizState *v) {
    memset(v, 0, sizeof(*v));
    for (int n = 0; n < FFT_N; n++)
        v->hann[n] = 0.5f * (1.0f - cosf(2.0f * (float)M_PI * (float)n / (float)(FFT_N - 1)));

    int half = FFT_N / 2;
    for (int k = 0; k < half; k++) {
        for (int n = 0; n < FFT_N; n++) {
            float ang = 2.0f * (float)M_PI * (float)k * (float)n / (float)FFT_N;
            v->cos_tab[k][n] = cosf(ang);
            v->sin_tab[k][n] = sinf(ang);
        }
    }

    // 16 logarithmic bands across 1..127 bins (187.5 Hz bin spacing at 48kHz/256)
    const double f_min = 1.0;
    const double f_max = (double)(half - 1);
    int prev = 1;
    for (int b = 0; b < NUM_BARS; b++) {
        double t1 = (double)(b + 1) / (double)NUM_BARS;
        int hi = (int)llround(f_min * pow(f_max / f_min, t1));
        if (hi < prev) hi = prev;
        if (hi >= half) hi = half - 1;
        v->band_lo[b] = prev;
        v->band_hi[b] = hi;
        prev = hi + 1;
        if (prev >= half) prev = half - 1;
    }
}

static void viz_push(VizState *v, const float *stereo, int frames) {
    for (int i = 0; i < frames; i++) {
        float mono = 0.5f * (stereo[i * 2] + stereo[i * 2 + 1]);
        v->ring[v->pos] = mono;
        v->pos = (v->pos + 1) & (FFT_N - 1);
    }
}

static void viz_emit_tick(VizState *v, double pos_sec, double dur_sec) {
    float windowed[FFT_N];
    for (int n = 0; n < FFT_N; n++) {
        int idx = (v->pos + n) & (FFT_N - 1);
        windowed[n] = v->ring[idx] * v->hann[n];
    }

    int half = FFT_N / 2;
    float mag[FFT_N / 2];
    mag[0] = 0.0f;
    for (int k = 1; k < half; k++) {
        float re = 0.0f, im = 0.0f;
        const float *ct = v->cos_tab[k];
        const float *st = v->sin_tab[k];
        for (int n = 0; n < FFT_N; n++) {
            float x = windowed[n];
            re += x * ct[n];
            im -= x * st[n];
        }
        mag[k] = sqrtf(re * re + im * im) * (2.0f / (float)FFT_N);
    }

    float bars[NUM_BARS];
    for (int b = 0; b < NUM_BARS; b++) {
        float peak = 0.0f;
        for (int k = v->band_lo[b]; k <= v->band_hi[b]; k++) {
            if (mag[k] > peak) peak = mag[k];
        }
        // Subtle high-frequency tilt + dB compression into [0..1]
        float boosted = peak * (1.0f + 0.14f * (float)b);
        float db = 20.0f * log10f(boosted + 1e-5f);
        float norm = (db + 54.0f) / 48.0f;
        if (norm < 0.0f) norm = 0.0f;
        if (norm > 1.0f) norm = 1.0f;
        // Fast attack, smooth decay
        if (norm > v->smooth_bars[b])
            v->smooth_bars[b] = 0.72f * norm + 0.28f * v->smooth_bars[b];
        else
            v->smooth_bars[b] = 0.30f * norm + 0.70f * v->smooth_bars[b];
        bars[b] = v->smooth_bars[b];
    }

    pthread_mutex_lock(&g_stdout_mu);
    fprintf(stdout, "{\"type\":\"tick\",\"pos\":%.3f,\"duration\":%.3f,\"bars\":[", pos_sec, dur_sec);
    for (int b = 0; b < NUM_BARS; b++)
        fprintf(stdout, "%s%.3f", b ? "," : "", bars[b]);
    fputs("],\"wave\":[", stdout);
    int step = FFT_N / WAVE_POINTS;
    for (int w = 0; w < WAVE_POINTS; w++) {
        int idx = (v->pos + w * step) & (FFT_N - 1);
        float sample = v->ring[idx];
        if (sample < -1.0f) sample = -1.0f;
        if (sample > 1.0f) sample = 1.0f;
        fprintf(stdout, "%s%.3f", w ? "," : "", sample);
    }
    fputs("]}\n", stdout);
    fflush(stdout);
    pthread_mutex_unlock(&g_stdout_mu);
}

// ── PipeWire / PulseAudio output helper ────────────────────────────────────

static pa_simple *open_pa_output(void) {
    pa_sample_spec ss;
    ss.format = PA_SAMPLE_FLOAT32LE;
    ss.rate = OUT_RATE;
    ss.channels = OUT_CHANNELS;

    pa_buffer_attr attr;
    attr.maxlength = (uint32_t)-1;
    attr.tlength   = (uint32_t)(OUT_RATE * OUT_CHANNELS * sizeof(float) / 15); // ~66 ms buffer
    attr.prebuf    = (uint32_t)-1;
    attr.minreq    = (uint32_t)-1;
    attr.fragsize  = (uint32_t)-1;

    int err = 0;
    pa_simple *pa = pa_simple_new(
        NULL,
        "EOX",
        PA_STREAM_PLAYBACK,
        NULL, // default system output sink (follows PipeWire / EasyEffects live)
        "Echoes Of XMMS",
        &ss,
        NULL,
        &attr,
        &err
    );
    if (!pa) {
        char buf[256];
        snprintf(buf, sizeof(buf), "PipeWire/PulseAudio open failed: %s", pa_strerror(err));
        emit_error(buf);
    }
    return pa;
}

// ── Playback thread ────────────────────────────────────────────────────────

typedef struct {
    AVFormatContext *fmt;
    AVCodecContext  *dec;
    SwrContext      *swr;
    AVPacket        *pkt;
    AVFrame         *frame;
    int              stream_idx;
    double           time_base;
    double           duration;
    double           pts_sec;
} Decoder;

static void decoder_close(Decoder *d) {
    if (d->frame) av_frame_free(&d->frame);
    if (d->pkt)   av_packet_free(&d->pkt);
    if (d->swr)   swr_free(&d->swr);
    if (d->dec)   avcodec_free_context(&d->dec);
    if (d->fmt)   avformat_close_input(&d->fmt);
    memset(d, 0, sizeof(*d));
    d->stream_idx = -1;
}

static bool decoder_open(Decoder *d, const char *path) {
    decoder_close(d);
    if (avformat_open_input(&d->fmt, path, NULL, NULL) < 0) {
        emit_error("Could not open audio file");
        return false;
    }
    if (avformat_find_stream_info(d->fmt, NULL) < 0) {
        emit_error("Could not read stream info");
        decoder_close(d);
        return false;
    }
    const AVCodec *codec = NULL;
    d->stream_idx = av_find_best_stream(d->fmt, AVMEDIA_TYPE_AUDIO, -1, -1, &codec, 0);
    if (d->stream_idx < 0 || !codec) {
        emit_error("No supported audio stream found");
        decoder_close(d);
        return false;
    }

    AVStream *st = d->fmt->streams[d->stream_idx];
    d->dec = avcodec_alloc_context3(codec);
    if (!d->dec || avcodec_parameters_to_context(d->dec, st->codecpar) < 0
            || avcodec_open2(d->dec, codec, NULL) < 0) {
        emit_error("Could not initialize audio decoder");
        decoder_close(d);
        return false;
    }

    AVChannelLayout out_ch = AV_CHANNEL_LAYOUT_STEREO;
    AVChannelLayout in_ch;
    av_channel_layout_default(&in_ch, d->dec->ch_layout.nb_channels > 0 ? d->dec->ch_layout.nb_channels : 2);
    if (d->dec->ch_layout.order != AV_CHANNEL_ORDER_UNSPEC) {
        av_channel_layout_uninit(&in_ch);
        av_channel_layout_copy(&in_ch, &d->dec->ch_layout);
    }

    int swr_rc = swr_alloc_set_opts2(
        &d->swr,
        &out_ch,
        AV_SAMPLE_FMT_FLT,
        OUT_RATE,
        &in_ch,
        d->dec->sample_fmt,
        d->dec->sample_rate > 0 ? d->dec->sample_rate : OUT_RATE,
        0,
        NULL
    );
    av_channel_layout_uninit(&in_ch);
    if (swr_rc < 0 || !d->swr || swr_init(d->swr) < 0) {
        emit_error("Could not initialize audio resampler");
        decoder_close(d);
        return false;
    }

    d->pkt = av_packet_alloc();
    d->frame = av_frame_alloc();
    d->time_base = av_q2d(st->time_base);
    if (d->fmt->duration > 0 && d->fmt->duration != AV_NOPTS_VALUE)
        d->duration = (double)d->fmt->duration / (double)AV_TIME_BASE;
    else if (st->duration > 0 && st->duration != AV_NOPTS_VALUE)
        d->duration = (double)st->duration * d->time_base;
    else
        d->duration = 0.0;
    d->pts_sec = 0.0;

    emit_meta_event("track", path, d->fmt, st, st->codecpar);
    return true;
}

static void *playback_thread(void *arg) {
    (void)arg;
    Decoder dec;
    memset(&dec, 0, sizeof(dec));
    dec.stream_idx = -1;

    VizState viz;
    viz_init(&viz);

    pa_simple *pa = NULL;
    float *pcm_buf = NULL;
    int pcm_cap = 0;
    double last_tick = 0.0;

    for (;;) {
        pthread_mutex_lock(&g_eng.mu);
        while (!g_eng.quit && !g_eng.load_pending && g_eng.desired_state != STATE_PLAYING) {
            if (g_eng.desired_state == STATE_STOPPED && g_eng.state != STATE_STOPPED) {
                g_eng.state = STATE_STOPPED;
                g_eng.position = 0.0;
                pthread_mutex_unlock(&g_eng.mu);
                if (pa) {
                    pa_simple_flush(pa, NULL);
                    pa_simple_free(pa);
                    pa = NULL;
                }
                if (dec.fmt) {
                    av_seek_frame(dec.fmt, dec.stream_idx, 0, AVSEEK_FLAG_BACKWARD);
                    avcodec_flush_buffers(dec.dec);
                    dec.pts_sec = 0.0;
                }
                viz_init(&viz);
                emit_state(STATE_STOPPED);
                viz_emit_tick(&viz, 0.0, dec.duration);
                pthread_mutex_lock(&g_eng.mu);
                continue;
            }
            if (g_eng.desired_state == STATE_PAUSED && g_eng.state == STATE_PLAYING) {
                g_eng.state = STATE_PAUSED;
                pthread_mutex_unlock(&g_eng.mu);
                if (pa) pa_simple_flush(pa, NULL);
                emit_state(STATE_PAUSED);
                pthread_mutex_lock(&g_eng.mu);
                continue;
            }
            if (g_eng.seek_pending && dec.fmt) {
                double target = g_eng.seek_target;
                g_eng.seek_pending = false;
                pthread_mutex_unlock(&g_eng.mu);
                int64_t ts = (int64_t)(target / dec.time_base);
                av_seek_frame(dec.fmt, dec.stream_idx, ts, AVSEEK_FLAG_BACKWARD);
                avcodec_flush_buffers(dec.dec);
                dec.pts_sec = target;
                viz_emit_tick(&viz, target, dec.duration);
                pthread_mutex_lock(&g_eng.mu);
                g_eng.position = target;
                continue;
            }
            pthread_cond_wait(&g_eng.cv, &g_eng.mu);
        }

        if (g_eng.quit) {
            pthread_mutex_unlock(&g_eng.mu);
            break;
        }

        if (g_eng.load_pending) {
            char path[PATH_MAX_LEN];
            snprintf(path, sizeof(path), "%s", g_eng.pending_path);
            bool autoplay = g_eng.pending_autoplay;
            g_eng.load_pending = false;
            g_eng.seek_pending = false;
            pthread_mutex_unlock(&g_eng.mu);

            if (pa) {
                pa_simple_flush(pa, NULL);
                pa_simple_free(pa);
                pa = NULL;
            }
            viz_init(&viz);

            if (decoder_open(&dec, path)) {
                pthread_mutex_lock(&g_eng.mu);
                snprintf(g_eng.current_path, sizeof(g_eng.current_path), "%s", path);
                g_eng.duration = dec.duration;
                g_eng.position = 0.0;
                g_eng.desired_state = autoplay ? STATE_PLAYING : STATE_STOPPED;
                g_eng.state = autoplay ? STATE_PLAYING : STATE_STOPPED;
                PlayState st = g_eng.state;
                pthread_mutex_unlock(&g_eng.mu);
                emit_state(st);
                viz_emit_tick(&viz, 0.0, dec.duration);
                last_tick = mono_now_sec();
            } else {
                pthread_mutex_lock(&g_eng.mu);
                g_eng.desired_state = STATE_STOPPED;
                g_eng.state = STATE_STOPPED;
                pthread_mutex_unlock(&g_eng.mu);
                emit_state(STATE_STOPPED);
            }
            continue;
        }

        if (!dec.fmt) {
            g_eng.desired_state = STATE_STOPPED;
            g_eng.state = STATE_STOPPED;
            pthread_mutex_unlock(&g_eng.mu);
            emit_state(STATE_STOPPED);
            continue;
        }

        bool need_seek = g_eng.seek_pending;
        double seek_to = g_eng.seek_target;
        g_eng.seek_pending = false;
        if (g_eng.state != STATE_PLAYING) {
            g_eng.state = STATE_PLAYING;
            pthread_mutex_unlock(&g_eng.mu);
            emit_state(STATE_PLAYING);
        } else {
            pthread_mutex_unlock(&g_eng.mu);
        }

        if (need_seek) {
            if (pa) pa_simple_flush(pa, NULL);
            int64_t ts = (int64_t)(seek_to / dec.time_base);
            av_seek_frame(dec.fmt, dec.stream_idx, ts, AVSEEK_FLAG_BACKWARD);
            avcodec_flush_buffers(dec.dec);
            dec.pts_sec = seek_to;
            viz_emit_tick(&viz, seek_to, dec.duration);
            last_tick = mono_now_sec();
        }

        if (!pa) {
            pa = open_pa_output();
            if (!pa) {
                pthread_mutex_lock(&g_eng.mu);
                g_eng.desired_state = STATE_STOPPED;
                g_eng.state = STATE_STOPPED;
                pthread_mutex_unlock(&g_eng.mu);
                emit_state(STATE_STOPPED);
                continue;
            }
        }

        // Read next audio packet
        int rrc = av_read_frame(dec.fmt, dec.pkt);
        if (rrc < 0) {
            // EOF reached
            avcodec_send_packet(dec.dec, NULL);
            while (avcodec_receive_frame(dec.dec, dec.frame) == 0) {
                av_frame_unref(dec.frame);
            }
            if (pa) {
                pa_simple_drain(pa, NULL);
                pa_simple_free(pa);
                pa = NULL;
            }
            av_seek_frame(dec.fmt, dec.stream_idx, 0, AVSEEK_FLAG_BACKWARD);
            avcodec_flush_buffers(dec.dec);
            dec.pts_sec = 0.0;
            viz_init(&viz);

            pthread_mutex_lock(&g_eng.mu);
            if (!g_eng.load_pending && !g_eng.quit) {
                g_eng.desired_state = STATE_STOPPED;
                g_eng.state = STATE_STOPPED;
                g_eng.position = 0.0;
            }
            bool send_eof = !g_eng.load_pending && !g_eng.quit;
            pthread_mutex_unlock(&g_eng.mu);
            if (send_eof) {
                emit_state(STATE_STOPPED);
                emit_eof();
            }
            continue;
        }

        if (dec.pkt->stream_index != dec.stream_idx) {
            av_packet_unref(dec.pkt);
            continue;
        }

        if (avcodec_send_packet(dec.dec, dec.pkt) < 0) {
            av_packet_unref(dec.pkt);
            continue;
        }
        av_packet_unref(dec.pkt);

        while (avcodec_receive_frame(dec.dec, dec.frame) == 0) {
            if (dec.frame->best_effort_timestamp != AV_NOPTS_VALUE)
                dec.pts_sec = (double)dec.frame->best_effort_timestamp * dec.time_base;

            int out_samples = (int)av_rescale_rnd(
                swr_get_delay(dec.swr, dec.dec->sample_rate) + dec.frame->nb_samples,
                OUT_RATE,
                dec.dec->sample_rate > 0 ? dec.dec->sample_rate : OUT_RATE,
                AV_ROUND_UP
            );
            if (out_samples > pcm_cap) {
                float *nb = (float *)realloc(pcm_buf, (size_t)out_samples * OUT_CHANNELS * sizeof(float));
                if (!nb) {
                    av_frame_unref(dec.frame);
                    break;
                }
                pcm_buf = nb;
                pcm_cap = out_samples;
            }

            uint8_t *out_planes[1] = { (uint8_t *)pcm_buf };
            int converted = swr_convert(
                dec.swr,
                out_planes,
                out_samples,
                (const uint8_t **)dec.frame->extended_data,
                dec.frame->nb_samples
            );
            av_frame_unref(dec.frame);

            if (converted <= 0)
                continue;

            int offset = 0;
            while (offset < converted) {
                pthread_mutex_lock(&g_eng.mu);
                bool interrupt = g_eng.quit || g_eng.load_pending || g_eng.seek_pending || g_eng.desired_state != STATE_PLAYING;
                float vol = g_eng.volume;
                float bal = g_eng.balance;
                pthread_mutex_unlock(&g_eng.mu);
                if (interrupt)
                    break;

                int n = converted - offset;
                if (n > CHUNK_FRAMES) n = CHUNK_FRAMES;

                float gain = powf(vol < 0.0f ? 0.0f : (vol > 1.0f ? 1.0f : vol), 1.6f);
                float lg = gain * (bal > 0.0f ? (1.0f - bal) : 1.0f);
                float rg = gain * (bal < 0.0f ? (1.0f + bal) : 1.0f);

                float *chunk = pcm_buf + (size_t)offset * OUT_CHANNELS;
                // Tap spectrum/oscilloscope pre-volume (classic XMMS behavior: bars stay vivid at low volume)
                viz_push(&viz, chunk, n);

                for (int i = 0; i < n; i++) {
                    chunk[i * 2]     *= lg;
                    chunk[i * 2 + 1] *= rg;
                }

                int pa_err = 0;
                if (pa_simple_write(pa, chunk, (size_t)n * OUT_CHANNELS * sizeof(float), &pa_err) < 0) {
                    pa_simple_free(pa);
                    pa = NULL;
                    break;
                }

                dec.pts_sec += (double)n / (double)OUT_RATE;
                offset += n;

                double now = mono_now_sec();
                if (now - last_tick >= 0.036) {
                    last_tick = now;
                    pthread_mutex_lock(&g_eng.mu);
                    g_eng.position = dec.pts_sec;
                    pthread_mutex_unlock(&g_eng.mu);
                    viz_emit_tick(&viz, dec.pts_sec, dec.duration);
                }
            }
        }
    }

    if (pa) {
        pa_simple_flush(pa, NULL);
        pa_simple_free(pa);
    }
    free(pcm_buf);
    decoder_close(&dec);
    return NULL;
}

// ── Lightweight JSON field extractors for stdin commands ───────────────────

static bool json_get_string(const char *json, const char *key, char *out, size_t out_sz) {
    char pat[128];
    snprintf(pat, sizeof(pat), "\"%s\"", key);
    const char *p = strstr(json, pat);
    if (!p) return false;
    p += strlen(pat);
    while (*p && (*p == ' ' || *p == '\t' || *p == ':')) p++;
    if (*p != '"') return false;
    p++;
    size_t i = 0;
    while (*p && *p != '"' && i + 1 < out_sz) {
        if (*p == '\\' && p[1]) {
            p++;
            switch (*p) {
                case '"':  out[i++] = '"';  break;
                case '\\': out[i++] = '\\'; break;
                case '/':  out[i++] = '/';  break;
                case 'n':  out[i++] = '\n'; break;
                case 'r':  out[i++] = '\r'; break;
                case 't':  out[i++] = '\t'; break;
                default:   out[i++] = *p;   break;
            }
            p++;
        } else {
            out[i++] = *p++;
        }
    }
    out[i] = '\0';
    return true;
}

static bool json_get_double(const char *json, const char *key, double *out) {
    char pat[128];
    snprintf(pat, sizeof(pat), "\"%s\"", key);
    const char *p = strstr(json, pat);
    if (!p) return false;
    p += strlen(pat);
    while (*p && (*p == ' ' || *p == '\t' || *p == ':')) p++;
    char *end = NULL;
    double v = strtod(p, &end);
    if (end == p) return false;
    *out = v;
    return true;
}

static bool json_get_bool(const char *json, const char *key, bool fallback) {
    char pat[128];
    snprintf(pat, sizeof(pat), "\"%s\"", key);
    const char *p = strstr(json, pat);
    if (!p) return fallback;
    p += strlen(pat);
    while (*p && (*p == ' ' || *p == '\t' || *p == ':')) p++;
    if (strncmp(p, "true", 4) == 0) return true;
    if (strncmp(p, "false", 5) == 0) return false;
    return fallback;
}

int main(void) {
    av_log_set_level(AV_LOG_QUIET);

    memset(&g_eng, 0, sizeof(g_eng));
    pthread_mutex_init(&g_eng.mu, NULL);
    pthread_cond_init(&g_eng.cv, NULL);
    g_eng.volume = 0.85f;
    g_eng.balance = 0.0f;
    g_eng.state = STATE_STOPPED;
    g_eng.desired_state = STATE_STOPPED;

    pthread_t th;
    if (pthread_create(&th, NULL, playback_thread, NULL) != 0) {
        emit_error("Failed to start playback thread");
        return 1;
    }

    pthread_mutex_lock(&g_stdout_mu);
    fputs("{\"type\":\"ready\"}\n", stdout);
    fflush(stdout);
    pthread_mutex_unlock(&g_stdout_mu);

    char line[PATH_MAX_LEN + 512];
    while (fgets(line, sizeof(line), stdin)) {
        char cmd[64];
        if (!json_get_string(line, "cmd", cmd, sizeof(cmd)))
            continue;

        if (strcmp(cmd, "load") == 0) {
            char path[PATH_MAX_LEN];
            if (json_get_string(line, "path", path, sizeof(path))) {
                bool autoplay = json_get_bool(line, "autoplay", true);
                pthread_mutex_lock(&g_eng.mu);
                snprintf(g_eng.pending_path, sizeof(g_eng.pending_path), "%s", path);
                g_eng.pending_autoplay = autoplay;
                g_eng.load_pending = true;
                g_eng.seek_pending = false;
                pthread_cond_broadcast(&g_eng.cv);
                pthread_mutex_unlock(&g_eng.mu);
            }
        } else if (strcmp(cmd, "play") == 0) {
            pthread_mutex_lock(&g_eng.mu);
            g_eng.desired_state = STATE_PLAYING;
            pthread_cond_broadcast(&g_eng.cv);
            pthread_mutex_unlock(&g_eng.mu);
        } else if (strcmp(cmd, "pause") == 0) {
            pthread_mutex_lock(&g_eng.mu);
            g_eng.desired_state = (g_eng.desired_state == STATE_PLAYING) ? STATE_PAUSED : STATE_PLAYING;
            pthread_cond_broadcast(&g_eng.cv);
            pthread_mutex_unlock(&g_eng.mu);
        } else if (strcmp(cmd, "stop") == 0) {
            pthread_mutex_lock(&g_eng.mu);
            g_eng.desired_state = STATE_STOPPED;
            pthread_cond_broadcast(&g_eng.cv);
            pthread_mutex_unlock(&g_eng.mu);
        } else if (strcmp(cmd, "seek") == 0) {
            double pos = 0.0;
            if (json_get_double(line, "pos", &pos)) {
                if (pos < 0.0) pos = 0.0;
                pthread_mutex_lock(&g_eng.mu);
                g_eng.seek_target = pos;
                g_eng.seek_pending = true;
                pthread_cond_broadcast(&g_eng.cv);
                pthread_mutex_unlock(&g_eng.mu);
            }
        } else if (strcmp(cmd, "volume") == 0) {
            double vol = 0.85;
            if (json_get_double(line, "value", &vol)) {
                if (vol < 0.0) vol = 0.0;
                if (vol > 1.0) vol = 1.0;
                pthread_mutex_lock(&g_eng.mu);
                g_eng.volume = (float)vol;
                pthread_mutex_unlock(&g_eng.mu);
            }
        } else if (strcmp(cmd, "balance") == 0) {
            double bal = 0.0;
            if (json_get_double(line, "value", &bal)) {
                if (bal < -1.0) bal = -1.0;
                if (bal > 1.0) bal = 1.0;
                pthread_mutex_lock(&g_eng.mu);
                g_eng.balance = (float)bal;
                pthread_mutex_unlock(&g_eng.mu);
            }
        } else if (strcmp(cmd, "probe") == 0) {
            char path[PATH_MAX_LEN];
            if (json_get_string(line, "path", path, sizeof(path)))
                probe_file(path);
        } else if (strcmp(cmd, "quit") == 0) {
            break;
        }
    }

    pthread_mutex_lock(&g_eng.mu);
    g_eng.quit = true;
    pthread_cond_broadcast(&g_eng.cv);
    pthread_mutex_unlock(&g_eng.mu);

    pthread_join(th, NULL);
    pthread_cond_destroy(&g_eng.cv);
    pthread_mutex_destroy(&g_eng.mu);
    return 0;
}
