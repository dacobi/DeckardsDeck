// Echoes Of XMMS (EOX) — native FFmpeg (libavformat/libavcodec/libswresample)
// + PipeWire/PulseAudio (libpulse-simple) audio decoding & FFT telemetry engine.
//
// Controlled via newline-delimited JSON on stdin; emits JSON events on stdout.
// Routes through PipeWire's default system sink (pa_simple dev=NULL) so audio
// automatically follows DeckardsDeck's active system output and EasyEffects EQ.

#define _POSIX_C_SOURCE 200809L

#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <math.h>
#include <poll.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

#ifndef EOX_NO_MPRIS
#include <sys/eventfd.h>
#include <systemd/sd-bus.h>
#endif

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
#define FFT_N           256
#define NUM_BARS        16
#define WAVE_POINTS     32
#define PATH_MAX_LEN    4096
#define HEADERS_MAX_LEN 2048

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
    char pending_source_path[PATH_MAX_LEN];
    char pending_title[512];
    char pending_artist[512];
    char pending_album[512];
    char pending_art_url[PATH_MAX_LEN + 64];
    char pending_headers[HEADERS_MAX_LEN];
    bool pending_autoplay;

    bool seek_pending;
    double seek_target;

    float volume;   // 0.0 .. 1.0
    float balance;  // -1.0 (left) .. +1.0 (right)

    char current_path[PATH_MAX_LEN];
    char meta_title[512];
    char meta_artist[512];
    char meta_album[512];
    char meta_art_url[PATH_MAX_LEN + 64];
    uint64_t track_serial;
    double duration;
    double position;

    bool shuffle;
    char repeat_mode[16];
    bool can_next;
    bool can_prev;

    bool mpris_dirty_state;
    bool mpris_dirty_meta;
    bool mpris_dirty_vol;
    bool mpris_dirty_opts;
    bool mpris_seeked;
    double mpris_seeked_pos;
    int mpris_efd;
} Engine;

static Engine g_eng;
static pthread_mutex_t g_stdout_mu = PTHREAD_MUTEX_INITIALIZER;

static void mpris_wake(void) {
#ifndef EOX_NO_MPRIS
    if (g_eng.mpris_efd >= 0) {
        uint64_t one = 1;
        ssize_t r = write(g_eng.mpris_efd, &one, sizeof(one));
        (void)r;
    }
#endif
}

static void mpris_mark_locked(bool state, bool meta, bool vol, bool opts, bool seeked, double seek_pos) {
    if (state)  g_eng.mpris_dirty_state = true;
    if (meta)   g_eng.mpris_dirty_meta  = true;
    if (vol)    g_eng.mpris_dirty_vol   = true;
    if (opts)   g_eng.mpris_dirty_opts  = true;
    if (seeked) {
        g_eng.mpris_seeked = true;
        g_eng.mpris_seeked_pos = seek_pos;
    }
    mpris_wake();
}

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

static void emit_mpris_cmd(const char *action) {
    pthread_mutex_lock(&g_stdout_mu);
    fputs("{\"type\":\"mpris_cmd\",\"action\":", stdout);
    json_write_escaped(stdout, action);
    fputs("}\n", stdout);
    fflush(stdout);
    pthread_mutex_unlock(&g_stdout_mu);
}

static void emit_mpris_cmd_double(const char *action, double val) {
    pthread_mutex_lock(&g_stdout_mu);
    fputs("{\"type\":\"mpris_cmd\",\"action\":", stdout);
    json_write_escaped(stdout, action);
    fprintf(stdout, ",\"value\":%.4f}\n", val);
    fflush(stdout);
    pthread_mutex_unlock(&g_stdout_mu);
}

static void emit_mpris_cmd_bool(const char *action, bool val) {
    pthread_mutex_lock(&g_stdout_mu);
    fputs("{\"type\":\"mpris_cmd\",\"action\":", stdout);
    json_write_escaped(stdout, action);
    fprintf(stdout, ",\"value\":%s}\n", val ? "true" : "false");
    fflush(stdout);
    pthread_mutex_unlock(&g_stdout_mu);
}

static void emit_mpris_cmd_str(const char *action, const char *val) {
    pthread_mutex_lock(&g_stdout_mu);
    fputs("{\"type\":\"mpris_cmd\",\"action\":", stdout);
    json_write_escaped(stdout, action);
    fputs(",\"value\":", stdout);
    json_write_escaped(stdout, val ? val : "");
    fputs("}\n", stdout);
    fflush(stdout);
    pthread_mutex_unlock(&g_stdout_mu);
}

// ── File URI encoding + embedded/folder cover art extraction ───────────────

static bool is_http_url(const char *s) {
    return s && (strncmp(s, "http://", 7) == 0 || strncmp(s, "https://", 8) == 0);
}

static void file_uri_encode(const char *path, char *out, size_t out_sz) {
    if (!path || !path[0] || out_sz < 10) {
        if (out && out_sz > 0) out[0] = '\0';
        return;
    }
    static const char hex[] = "0123456789ABCDEF";
    size_t pos = 0;
    const char *prefix = "file://";
    for (size_t i = 0; prefix[i] && pos + 1 < out_sz; i++)
        out[pos++] = prefix[i];
    for (const unsigned char *p = (const unsigned char *)path; *p && pos + 4 < out_sz; p++) {
        unsigned char c = *p;
        bool safe = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')
            || c == '/' || c == '-' || c == '_' || c == '.' || c == '~' || c == ':';
        if (safe) {
            out[pos++] = (char)c;
        } else {
            out[pos++] = '%';
            out[pos++] = hex[(c >> 4) & 0xF];
            out[pos++] = hex[c & 0xF];
        }
    }
    out[pos] = '\0';
}

static void fallback_basename_no_ext(const char *path, char *out, size_t out_sz) {
    if (!path || !path[0] || out_sz == 0) {
        if (out && out_sz > 0) out[0] = '\0';
        return;
    }
    const char *slash = strrchr(path, '/');
    const char *base = slash ? (slash + 1) : path;
    const char *dot = strrchr(base, '.');
    size_t len = (dot && dot > base) ? (size_t)(dot - base) : strlen(base);
    if (len >= out_sz) len = out_sz - 1;
    memcpy(out, base, len);
    out[len] = '\0';
}

static bool ensure_art_cache_dir(char *dir, size_t dir_sz) {
    const char *xdg = getenv("XDG_CACHE_HOME");
    const char *home = getenv("HOME");
    char base[PATH_MAX_LEN];
    if (xdg && xdg[0])
        snprintf(base, sizeof(base), "%s", xdg);
    else if (home && home[0])
        snprintf(base, sizeof(base), "%s/.cache", home);
    else
        return false;

    mkdir(base, 0755);
    char mid[PATH_MAX_LEN + 32];
    if (snprintf(mid, sizeof(mid), "%s/sekaipop", base) >= (int)sizeof(mid))
        return false;
    mkdir(mid, 0755);
    if (snprintf(dir, dir_sz, "%s/eox-art", mid) >= (int)dir_sz)
        return false;
    if (mkdir(dir, 0755) < 0 && errno != EEXIST)
        return false;
    return true;
}

static bool str_eq_ci(const char *a, const char *b) {
    while (*a && *b) {
        if (tolower((unsigned char)*a) != tolower((unsigned char)*b))
            return false;
        a++;
        b++;
    }
    return *a == '\0' && *b == '\0';
}

static bool find_folder_cover(const char *audio_path, char *out_url, size_t out_sz) {
    const char *slash = strrchr(audio_path, '/');
    if (!slash || slash == audio_path)
        return false;
    size_t dlen = (size_t)(slash - audio_path);
    if (dlen >= PATH_MAX_LEN - 2)
        return false;
    char dir[PATH_MAX_LEN];
    memcpy(dir, audio_path, dlen);
    dir[dlen] = '\0';

    static const char *const stems[] = { "cover", "folder", "front", "album", "art", "albumart", NULL };
    static const char *const exts[]  = { "jpg", "jpeg", "png", "webp", NULL };

    DIR *dp = opendir(dir);
    if (!dp)
        return false;

    bool found = false;
    char match_path[PATH_MAX_LEN + 300];
    match_path[0] = '\0';

    struct dirent *de;
    while ((de = readdir(dp)) != NULL) {
        const char *name = de->d_name;
        if (name[0] == '.')
            continue;
        const char *dot = strrchr(name, '.');
        if (!dot || dot == name)
            continue;
        const char *ext = dot + 1;
        bool ext_ok = false;
        for (int e = 0; exts[e]; e++) {
            if (str_eq_ci(ext, exts[e])) { ext_ok = true; break; }
        }
        if (!ext_ok)
            continue;
        size_t slen = (size_t)(dot - name);
        if (slen >= 64)
            continue;
        char stem[64];
        memcpy(stem, name, slen);
        stem[slen] = '\0';
        for (int s = 0; stems[s]; s++) {
            if (str_eq_ci(stem, stems[s])) {
                snprintf(match_path, sizeof(match_path), "%s/%s", dir, name);
                found = true;
                break;
            }
        }
        if (found)
            break;
    }
    closedir(dp);

    if (found) {
        file_uri_encode(match_path, out_url, out_sz);
        return true;
    }
    return false;
}

static void extract_cover_art(AVFormatContext *fmt, const char *audio_path, char *out_url, size_t out_sz) {
    if (out_url && out_sz > 0)
        out_url[0] = '\0';
    if (!fmt || !audio_path || !audio_path[0])
        return;

    // 1. Embedded album art via FFmpeg AV_DISPOSITION_ATTACHED_PIC
    for (unsigned i = 0; i < fmt->nb_streams; i++) {
        AVStream *st = fmt->streams[i];
        if (!st || !(st->disposition & AV_DISPOSITION_ATTACHED_PIC))
            continue;
        const uint8_t *data = st->attached_pic.data;
        int size = st->attached_pic.size;
        if (!data || size <= 16)
            continue;

        const char *ext = "jpg";
        if ((st->codecpar && st->codecpar->codec_id == AV_CODEC_ID_PNG)
                || (size >= 4 && data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47))
            ext = "png";
        else if (st->codecpar && st->codecpar->codec_id == AV_CODEC_ID_WEBP)
            ext = "webp";

        char cache_dir[PATH_MAX_LEN];
        if (!ensure_art_cache_dir(cache_dir, sizeof(cache_dir)))
            break;

        // 64-bit FNV-1a hash of path + size + header bytes
        uint64_t h = 14695981039346656037ULL;
        for (const unsigned char *p = (const unsigned char *)audio_path; *p; p++)
            h = (h ^ *p) * 1099511628211ULL;
        h = (h ^ (uint64_t)size) * 1099511628211ULL;
        int sample_n = size < 128 ? size : 128;
        for (int k = 0; k < sample_n; k++)
            h = (h ^ data[k]) * 1099511628211ULL;

        char img_path[PATH_MAX_LEN + 64];
        if (snprintf(img_path, sizeof(img_path), "%s/%016llx.%s", cache_dir, (unsigned long long)h, ext) >= (int)sizeof(img_path))
            break;

        struct stat sb;
        if (stat(img_path, &sb) != 0 || sb.st_size != size) {
            char tmp_path[PATH_MAX_LEN + 96];
            if (snprintf(tmp_path, sizeof(tmp_path), "%s.tmp.%ld", img_path, (long)getpid()) < (int)sizeof(tmp_path)) {
                FILE *fp = fopen(tmp_path, "wb");
                if (fp) {
                    size_t wrote = fwrite(data, 1, (size_t)size, fp);
                    fclose(fp);
                    if (wrote == (size_t)size)
                        rename(tmp_path, img_path);
                    else
                        unlink(tmp_path);
                }
            }
        }
        if (stat(img_path, &sb) == 0 && sb.st_size > 0) {
            file_uri_encode(img_path, out_url, out_sz);
            return;
        }
    }

    // 2. Fallback: folder cover image beside audio file
    find_folder_cover(audio_path, out_url, out_sz);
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
    AVCodecParameters *par,
    const char *art_url,
    const char *title_override,
    const char *artist_override,
    const char *album_override
) {
    const char *title = (title_override && title_override[0]) ? title_override : dict_get_ci(fmt->metadata, "title");
    if (!title && st) title = dict_get_ci(st->metadata, "title");
    if (!title) title = dict_get_ci(fmt->metadata, "icy-name");
    const char *artist = (artist_override && artist_override[0]) ? artist_override : dict_get_ci(fmt->metadata, "artist");
    if (!artist && st) artist = dict_get_ci(st->metadata, "artist");
    const char *album = (album_override && album_override[0]) ? album_override : dict_get_ci(fmt->metadata, "album");
    if (!album && st) album = dict_get_ci(st->metadata, "album");
    if (!album) album = dict_get_ci(fmt->metadata, "icy-genre");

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
    else {
        const char *icy_br = dict_get_ci(fmt->metadata, "icy-br");
        if (icy_br && icy_br[0]) {
            long long parsed_br = strtoll(icy_br, NULL, 10);
            if (parsed_br > 0) br = (int64_t)parsed_br;
        }
    }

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
    if (art_url) {
        fputs(",\"artUrl\":", stdout);
        json_write_escaped(stdout, art_url);
    }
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
    if (!path || !path[0] || is_http_url(path))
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
    emit_meta_event("probe_result", path, fmt, st, par, NULL, NULL, NULL, NULL);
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
    bool             is_http;
    bool             is_live;
    char             canonical_path[PATH_MAX_LEN];
    char             last_icy_title[512];
    char             last_icy_station[512];
} Decoder;

static void emit_icy_meta(
    const char *path,
    const char *stream_title,
    const char *station,
    const char *artist,
    const char *title
) {
    pthread_mutex_lock(&g_stdout_mu);
    fputs("{\"type\":\"icy_meta\",\"path\":", stdout);
    json_write_escaped(stdout, path ? path : "");
    fputs(",\"streamTitle\":", stdout);
    json_write_escaped(stdout, stream_title ? stream_title : "");
    fputs(",\"station\":", stdout);
    json_write_escaped(stdout, station ? station : "");
    fputs(",\"artist\":", stdout);
    json_write_escaped(stdout, artist ? artist : "");
    fputs(",\"title\":", stdout);
    json_write_escaped(stdout, title ? title : "");
    fputs("}\n", stdout);
    fflush(stdout);
    pthread_mutex_unlock(&g_stdout_mu);
}

static void split_icy_stream_title(const char *raw, char *out_artist, size_t artist_sz, char *out_title, size_t title_sz) {
    if (out_artist && artist_sz > 0) out_artist[0] = '\0';
    if (out_title && title_sz > 0) out_title[0] = '\0';
    if (!raw || !raw[0])
        return;
    while (*raw && isspace((unsigned char)*raw)) raw++;
    size_t len = strlen(raw);
    while (len > 0 && isspace((unsigned char)raw[len - 1])) len--;
    if (len == 0)
        return;
    const char *sep = strstr(raw, " - ");
    if (sep && sep > raw && (size_t)(sep - raw) + 3 < len) {
        size_t alen = (size_t)(sep - raw);
        while (alen > 0 && isspace((unsigned char)raw[alen - 1])) alen--;
        if (alen >= artist_sz) alen = artist_sz - 1;
        memcpy(out_artist, raw, alen);
        out_artist[alen] = '\0';

        const char *tstart = sep + 3;
        size_t tlen = len - (size_t)(tstart - raw);
        while (tlen > 0 && isspace((unsigned char)*tstart)) { tstart++; tlen--; }
        while (tlen > 0 && isspace((unsigned char)tstart[tlen - 1])) tlen--;
        if (tlen >= title_sz) tlen = title_sz - 1;
        memcpy(out_title, tstart, tlen);
        out_title[tlen] = '\0';
        return;
    }
    if (len >= title_sz) len = title_sz - 1;
    memcpy(out_title, raw, len);
    out_title[len] = '\0';
}

static void check_icy_metadata(Decoder *d, bool force) {
    if (!d || !d->is_http || !d->fmt)
        return;
    const char *stitle = dict_get_ci(d->fmt->metadata, "StreamTitle");
    const char *station = dict_get_ci(d->fmt->metadata, "icy-name");
    const char *cur_t = stitle ? stitle : "";
    const char *cur_s = station ? station : "";
    bool changed = (strcmp(cur_t, d->last_icy_title) != 0) || (strcmp(cur_s, d->last_icy_station) != 0);
    if (!changed && !force)
        return;
    if (!cur_t[0] && !cur_s[0])
        return;

    snprintf(d->last_icy_title, sizeof(d->last_icy_title), "%s", cur_t);
    snprintf(d->last_icy_station, sizeof(d->last_icy_station), "%s", cur_s);

    char artist[512];
    char title[512];
    split_icy_stream_title(cur_t, artist, sizeof(artist), title, sizeof(title));

    pthread_mutex_lock(&g_eng.mu);
    if (title[0]) {
        snprintf(g_eng.meta_title, sizeof(g_eng.meta_title), "%s", title);
        snprintf(g_eng.meta_artist, sizeof(g_eng.meta_artist), "%s", artist);
        if (cur_s[0])
            snprintf(g_eng.meta_album, sizeof(g_eng.meta_album), "%s", cur_s);
    } else if (cur_s[0]) {
        snprintf(g_eng.meta_title, sizeof(g_eng.meta_title), "%s", cur_s);
    }
    mpris_mark_locked(false, true, false, false, false, 0.0);
    pthread_mutex_unlock(&g_eng.mu);

    emit_icy_meta(d->canonical_path, cur_t, cur_s, artist, title);
}

static void decoder_close(Decoder *d) {
    if (d->frame) av_frame_free(&d->frame);
    if (d->pkt)   av_packet_free(&d->pkt);
    if (d->swr)   swr_free(&d->swr);
    if (d->dec)   avcodec_free_context(&d->dec);
    if (d->fmt)   avformat_close_input(&d->fmt);
    memset(d, 0, sizeof(*d));
    d->stream_idx = -1;
}

typedef struct {
    char path[PATH_MAX_LEN];
    char source_path[PATH_MAX_LEN];
    char title[512];
    char artist[512];
    char album[512];
    char art_url[PATH_MAX_LEN + 64];
    char headers[HEADERS_MAX_LEN];
} LoadSpec;

static bool decoder_open(Decoder *d, const LoadSpec *spec) {
    decoder_close(d);
    const char *path = spec->path;
    const char *canonical = spec->source_path[0] ? spec->source_path : spec->path;
    bool is_http = is_http_url(path);

    int open_rc = -1;
    if (is_http) {
        AVDictionary *opts = NULL;
        av_dict_set(&opts, "reconnect", "1", 0);
        av_dict_set(&opts, "reconnect_streamed", "1", 0);
        av_dict_set(&opts, "reconnect_delay_max", "5", 0);
        av_dict_set(&opts, "rw_timeout", "15000000", 0);
        av_dict_set(&opts, "icy", "1", 0);
        if (!strstr(spec->headers, "User-Agent:") && !strstr(spec->headers, "user-agent:"))
            av_dict_set(&opts, "user_agent", "EchoesOfXMMS/1.0", 0);
        if (spec->headers[0])
            av_dict_set(&opts, "headers", spec->headers, 0);
        open_rc = avformat_open_input(&d->fmt, path, NULL, &opts);
        av_dict_free(&opts);
    } else {
        open_rc = avformat_open_input(&d->fmt, path, NULL, NULL);
    }
    if (open_rc < 0) {
        char avbuf[128] = {0};
        av_strerror(open_rc, avbuf, sizeof(avbuf));
        char msg[256];
        snprintf(msg, sizeof(msg), "%s: %s",
                 is_http ? "Stream open failed" : "Could not open audio file",
                 avbuf[0] ? avbuf : "unknown error");
        emit_error(msg);
        return false;
    }
    int info_rc = avformat_find_stream_info(d->fmt, NULL);
    if (info_rc < 0) {
        char avbuf[128] = {0};
        av_strerror(info_rc, avbuf, sizeof(avbuf));
        char msg[256];
        snprintf(msg, sizeof(msg), "Could not read stream info: %s",
                 avbuf[0] ? avbuf : "unknown error");
        emit_error(msg);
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
    d->is_http = is_http;
    d->is_live = is_http && (d->duration <= 0.0);
    snprintf(d->canonical_path, sizeof(d->canonical_path), "%s", canonical);

    const char *title = spec->title[0] ? spec->title : dict_get_ci(d->fmt->metadata, "title");
    if (!title) title = dict_get_ci(st->metadata, "title");
    if (!title) title = dict_get_ci(d->fmt->metadata, "icy-name");
    const char *artist = spec->artist[0] ? spec->artist : dict_get_ci(d->fmt->metadata, "artist");
    if (!artist) artist = dict_get_ci(st->metadata, "artist");
    const char *album = spec->album[0] ? spec->album : dict_get_ci(d->fmt->metadata, "album");
    if (!album) album = dict_get_ci(st->metadata, "album");
    if (!album) album = dict_get_ci(d->fmt->metadata, "icy-genre");

    char art_url[PATH_MAX_LEN + 64];
    art_url[0] = '\0';
    if (!is_http)
        extract_cover_art(d->fmt, path, art_url, sizeof(art_url));
    if (!art_url[0] && spec->art_url[0])
        snprintf(art_url, sizeof(art_url), "%s", spec->art_url);

    pthread_mutex_lock(&g_eng.mu);
    snprintf(g_eng.current_path, sizeof(g_eng.current_path), "%s", canonical);
    snprintf(g_eng.meta_title, sizeof(g_eng.meta_title), "%s", title ? title : "");
    snprintf(g_eng.meta_artist, sizeof(g_eng.meta_artist), "%s", artist ? artist : "");
    snprintf(g_eng.meta_album, sizeof(g_eng.meta_album), "%s", album ? album : "");
    snprintf(g_eng.meta_art_url, sizeof(g_eng.meta_art_url), "%s", art_url);
    g_eng.track_serial++;
    g_eng.duration = d->duration;
    g_eng.position = 0.0;
    mpris_mark_locked(false, true, false, false, false, 0.0);
    pthread_mutex_unlock(&g_eng.mu);

    emit_meta_event("track", canonical, d->fmt, st, st->codecpar, art_url,
                    spec->title, spec->artist, spec->album);
    if (d->is_http)
        check_icy_metadata(d, true);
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
    double last_icy_poll = 0.0;

    for (;;) {
        pthread_mutex_lock(&g_eng.mu);
        while (!g_eng.quit && !g_eng.load_pending && g_eng.desired_state != STATE_PLAYING) {
            if (g_eng.desired_state == STATE_STOPPED && g_eng.state != STATE_STOPPED) {
                g_eng.state = STATE_STOPPED;
                g_eng.position = 0.0;
                mpris_mark_locked(true, false, false, false, false, 0.0);
                pthread_mutex_unlock(&g_eng.mu);
                if (pa) {
                    pa_simple_flush(pa, NULL);
                    pa_simple_free(pa);
                    pa = NULL;
                }
                if (dec.fmt) {
                    if (dec.is_live) {
                        decoder_close(&dec);
                    } else {
                        av_seek_frame(dec.fmt, dec.stream_idx, 0, AVSEEK_FLAG_BACKWARD);
                        avcodec_flush_buffers(dec.dec);
                        dec.pts_sec = 0.0;
                    }
                }
                viz_init(&viz);
                emit_state(STATE_STOPPED);
                viz_emit_tick(&viz, 0.0, dec.duration);
                pthread_mutex_lock(&g_eng.mu);
                continue;
            }
            if (g_eng.desired_state == STATE_PAUSED && g_eng.state == STATE_PLAYING) {
                g_eng.state = STATE_PAUSED;
                mpris_mark_locked(true, false, false, false, false, 0.0);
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
                if (!dec.is_live && dec.duration > 0.0) {
                    int64_t ts = (int64_t)(target / dec.time_base);
                    av_seek_frame(dec.fmt, dec.stream_idx, ts, AVSEEK_FLAG_BACKWARD);
                    avcodec_flush_buffers(dec.dec);
                    dec.pts_sec = target;
                    viz_emit_tick(&viz, target, dec.duration);
                    pthread_mutex_lock(&g_eng.mu);
                    g_eng.position = target;
                    mpris_mark_locked(false, false, false, false, true, target);
                } else {
                    pthread_mutex_lock(&g_eng.mu);
                }
                continue;
            }
            pthread_cond_wait(&g_eng.cv, &g_eng.mu);
        }

        if (g_eng.quit) {
            pthread_mutex_unlock(&g_eng.mu);
            break;
        }

        if (g_eng.load_pending) {
            LoadSpec spec;
            memset(&spec, 0, sizeof(spec));
            snprintf(spec.path, sizeof(spec.path), "%s", g_eng.pending_path);
            snprintf(spec.source_path, sizeof(spec.source_path), "%s", g_eng.pending_source_path);
            snprintf(spec.title, sizeof(spec.title), "%s", g_eng.pending_title);
            snprintf(spec.artist, sizeof(spec.artist), "%s", g_eng.pending_artist);
            snprintf(spec.album, sizeof(spec.album), "%s", g_eng.pending_album);
            snprintf(spec.art_url, sizeof(spec.art_url), "%s", g_eng.pending_art_url);
            snprintf(spec.headers, sizeof(spec.headers), "%s", g_eng.pending_headers);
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

            if (decoder_open(&dec, &spec)) {
                pthread_mutex_lock(&g_eng.mu);
                g_eng.desired_state = autoplay ? STATE_PLAYING : STATE_STOPPED;
                g_eng.state = autoplay ? STATE_PLAYING : STATE_STOPPED;
                PlayState st = g_eng.state;
                mpris_mark_locked(true, true, false, false, false, 0.0);
                pthread_mutex_unlock(&g_eng.mu);
                emit_state(st);
                viz_emit_tick(&viz, 0.0, dec.duration);
                last_tick = mono_now_sec();
            } else {
                pthread_mutex_lock(&g_eng.mu);
                g_eng.desired_state = STATE_STOPPED;
                g_eng.state = STATE_STOPPED;
                mpris_mark_locked(true, false, false, false, false, 0.0);
                pthread_mutex_unlock(&g_eng.mu);
                emit_state(STATE_STOPPED);
            }
            continue;
        }

        if (!dec.fmt) {
            g_eng.desired_state = STATE_STOPPED;
            g_eng.state = STATE_STOPPED;
            mpris_mark_locked(true, false, false, false, false, 0.0);
            pthread_mutex_unlock(&g_eng.mu);
            emit_state(STATE_STOPPED);
            continue;
        }

        bool need_seek = g_eng.seek_pending;
        double seek_to = g_eng.seek_target;
        g_eng.seek_pending = false;
        if (g_eng.state != STATE_PLAYING) {
            g_eng.state = STATE_PLAYING;
            mpris_mark_locked(true, false, false, false, false, 0.0);
            pthread_mutex_unlock(&g_eng.mu);
            emit_state(STATE_PLAYING);
        } else {
            pthread_mutex_unlock(&g_eng.mu);
        }

        if (need_seek && !dec.is_live && dec.duration > 0.0) {
            if (pa) pa_simple_flush(pa, NULL);
            int64_t ts = (int64_t)(seek_to / dec.time_base);
            av_seek_frame(dec.fmt, dec.stream_idx, ts, AVSEEK_FLAG_BACKWARD);
            avcodec_flush_buffers(dec.dec);
            dec.pts_sec = seek_to;
            pthread_mutex_lock(&g_eng.mu);
            g_eng.position = seek_to;
            mpris_mark_locked(false, false, false, false, true, seek_to);
            pthread_mutex_unlock(&g_eng.mu);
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
        if (dec.is_http) {
            double now_icy = mono_now_sec();
            if ((dec.fmt->event_flags & AVFMT_EVENT_FLAG_METADATA_UPDATED) || (now_icy - last_icy_poll >= 0.5)) {
                dec.fmt->event_flags &= ~AVFMT_EVENT_FLAG_METADATA_UPDATED;
                last_icy_poll = now_icy;
                check_icy_metadata(&dec, false);
            }
        }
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
                mpris_mark_locked(true, false, false, false, false, 0.0);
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

                pthread_mutex_lock(&g_eng.mu);
                g_eng.position = dec.pts_sec;
                pthread_mutex_unlock(&g_eng.mu);

                double now = mono_now_sec();
                if (now - last_tick >= 0.036) {
                    last_tick = now;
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

// ── Native MPRIS2 D-Bus Service (org.mpris.MediaPlayer2.eox via sd-bus) ────

#ifndef EOX_NO_MPRIS

static const char *mpris_playback_status(PlayState s) {
    switch (s) {
        case STATE_PLAYING: return "Playing";
        case STATE_PAUSED:  return "Paused";
        default:            return "Stopped";
    }
}

static const char *mpris_loop_status(const char *rep) {
    if (rep && strcmp(rep, "one") == 0) return "Track";
    if (rep && strcmp(rep, "all") == 0) return "Playlist";
    return "None";
}

// Root interface methods
static int mpris_method_raise(sd_bus_message *m, void *userdata, sd_bus_error *err) {
    (void)userdata; (void)err;
    emit_mpris_cmd("raise");
    return sd_bus_reply_method_return(m, "");
}

static int mpris_method_quit(sd_bus_message *m, void *userdata, sd_bus_error *err) {
    (void)userdata; (void)err;
    emit_mpris_cmd("close");
    return sd_bus_reply_method_return(m, "");
}

// Root interface property getters
static int mpris_prop_true(sd_bus *b, const char *p, const char *i, const char *pr,
                           sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    return sd_bus_message_append(reply, "b", 1);
}

static int mpris_prop_false(sd_bus *b, const char *p, const char *i, const char *pr,
                            sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    return sd_bus_message_append(reply, "b", 0);
}

static int mpris_prop_identity(sd_bus *b, const char *p, const char *i, const char *pr,
                               sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    return sd_bus_message_append(reply, "s", "Echoes Of XMMS");
}

static int mpris_prop_desktop_entry(sd_bus *b, const char *p, const char *i, const char *pr,
                                    sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    return sd_bus_message_append(reply, "s", "eox");
}

static int mpris_prop_uri_schemes(sd_bus *b, const char *p, const char *i, const char *pr,
                                  sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    return sd_bus_message_append(reply, "as", 3, "file", "http", "https");
}

static int mpris_prop_mime_types(sd_bus *b, const char *p, const char *i, const char *pr,
                                 sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    return sd_bus_message_append(
        reply, "as", 8,
        "audio/mpeg", "audio/flac", "audio/ogg", "audio/opus",
        "audio/wav", "audio/x-wav", "audio/mp4", "audio/aac"
    );
}

// Player interface methods
static int mpris_method_next(sd_bus_message *m, void *u, sd_bus_error *err) {
    (void)u; (void)err;
    emit_mpris_cmd("next");
    return sd_bus_reply_method_return(m, "");
}

static int mpris_method_prev(sd_bus_message *m, void *u, sd_bus_error *err) {
    (void)u; (void)err;
    emit_mpris_cmd("prev");
    return sd_bus_reply_method_return(m, "");
}

static int mpris_method_pause(sd_bus_message *m, void *u, sd_bus_error *err) {
    (void)u; (void)err;
    emit_mpris_cmd("pause");
    return sd_bus_reply_method_return(m, "");
}

static int mpris_method_play_pause(sd_bus_message *m, void *u, sd_bus_error *err) {
    (void)u; (void)err;
    emit_mpris_cmd("playPause");
    return sd_bus_reply_method_return(m, "");
}

static int mpris_method_stop(sd_bus_message *m, void *u, sd_bus_error *err) {
    (void)u; (void)err;
    emit_mpris_cmd("stop");
    return sd_bus_reply_method_return(m, "");
}

static int mpris_method_play(sd_bus_message *m, void *u, sd_bus_error *err) {
    (void)u; (void)err;
    emit_mpris_cmd("play");
    return sd_bus_reply_method_return(m, "");
}

static int mpris_method_seek(sd_bus_message *m, void *u, sd_bus_error *err) {
    (void)u; (void)err;
    int64_t offset_us = 0;
    int r = sd_bus_message_read(m, "x", &offset_us);
    if (r < 0) return r;
    pthread_mutex_lock(&g_eng.mu);
    double target = g_eng.position + ((double)offset_us / 1e6);
    if (target < 0.0) target = 0.0;
    if (g_eng.duration > 0.0 && target > g_eng.duration) target = g_eng.duration;
    g_eng.seek_target = target;
    g_eng.seek_pending = true;
    pthread_cond_broadcast(&g_eng.cv);
    pthread_mutex_unlock(&g_eng.mu);
    return sd_bus_reply_method_return(m, "");
}

static int mpris_method_set_position(sd_bus_message *m, void *u, sd_bus_error *err) {
    (void)u; (void)err;
    const char *track_id = NULL;
    int64_t pos_us = 0;
    int r = sd_bus_message_read(m, "ox", &track_id, &pos_us);
    if (r < 0) return r;
    (void)track_id;
    double target = (double)pos_us / 1e6;
    if (target < 0.0) target = 0.0;
    pthread_mutex_lock(&g_eng.mu);
    if (g_eng.duration > 0.0 && target > g_eng.duration) target = g_eng.duration;
    g_eng.seek_target = target;
    g_eng.seek_pending = true;
    pthread_cond_broadcast(&g_eng.cv);
    pthread_mutex_unlock(&g_eng.mu);
    return sd_bus_reply_method_return(m, "");
}

// Player interface properties
static int mpris_prop_playback_status(sd_bus *b, const char *p, const char *i, const char *pr,
                                      sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    pthread_mutex_lock(&g_eng.mu);
    PlayState st = g_eng.state;
    pthread_mutex_unlock(&g_eng.mu);
    return sd_bus_message_append(reply, "s", mpris_playback_status(st));
}

static int mpris_prop_loop_get(sd_bus *b, const char *p, const char *i, const char *pr,
                               sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    char rep[16];
    pthread_mutex_lock(&g_eng.mu);
    snprintf(rep, sizeof(rep), "%s", g_eng.repeat_mode);
    pthread_mutex_unlock(&g_eng.mu);
    return sd_bus_message_append(reply, "s", mpris_loop_status(rep));
}

static int mpris_prop_loop_set(sd_bus *b, const char *p, const char *i, const char *pr,
                               sd_bus_message *val, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    const char *s = NULL;
    int r = sd_bus_message_read(val, "s", &s);
    if (r < 0) return r;
    const char *mode = "off";
    if (s && strcmp(s, "Track") == 0) mode = "one";
    else if (s && strcmp(s, "Playlist") == 0) mode = "all";
    pthread_mutex_lock(&g_eng.mu);
    snprintf(g_eng.repeat_mode, sizeof(g_eng.repeat_mode), "%s", mode);
    mpris_mark_locked(false, false, false, true, false, 0.0);
    pthread_mutex_unlock(&g_eng.mu);
    emit_mpris_cmd_str("repeat", mode);
    return 0;
}

static int mpris_prop_rate_get(sd_bus *b, const char *p, const char *i, const char *pr,
                               sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    return sd_bus_message_append(reply, "d", 1.0);
}

static int mpris_prop_rate_set(sd_bus *b, const char *p, const char *i, const char *pr,
                               sd_bus_message *val, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    double d = 1.0;
    return sd_bus_message_read(val, "d", &d);
}

static int mpris_prop_shuffle_get(sd_bus *b, const char *p, const char *i, const char *pr,
                                  sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    pthread_mutex_lock(&g_eng.mu);
    int shuf = g_eng.shuffle ? 1 : 0;
    pthread_mutex_unlock(&g_eng.mu);
    return sd_bus_message_append(reply, "b", shuf);
}

static int mpris_prop_shuffle_set(sd_bus *b, const char *p, const char *i, const char *pr,
                                  sd_bus_message *val, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    int shuf = 0;
    int r = sd_bus_message_read(val, "b", &shuf);
    if (r < 0) return r;
    pthread_mutex_lock(&g_eng.mu);
    g_eng.shuffle = (shuf != 0);
    mpris_mark_locked(false, false, false, true, false, 0.0);
    pthread_mutex_unlock(&g_eng.mu);
    emit_mpris_cmd_bool("shuffle", shuf != 0);
    return 0;
}

static int mpris_prop_volume_get(sd_bus *b, const char *p, const char *i, const char *pr,
                                 sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    pthread_mutex_lock(&g_eng.mu);
    double vol = (double)g_eng.volume;
    pthread_mutex_unlock(&g_eng.mu);
    return sd_bus_message_append(reply, "d", vol);
}

static int mpris_prop_volume_set(sd_bus *b, const char *p, const char *i, const char *pr,
                                 sd_bus_message *val, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    double vol = 0.85;
    int r = sd_bus_message_read(val, "d", &vol);
    if (r < 0) return r;
    if (vol < 0.0) vol = 0.0;
    if (vol > 1.0) vol = 1.0;
    pthread_mutex_lock(&g_eng.mu);
    g_eng.volume = (float)vol;
    mpris_mark_locked(false, false, true, false, false, 0.0);
    pthread_mutex_unlock(&g_eng.mu);
    emit_mpris_cmd_double("volume", vol);
    return 0;
}

static int mpris_prop_position_get(sd_bus *b, const char *p, const char *i, const char *pr,
                                   sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    pthread_mutex_lock(&g_eng.mu);
    int64_t pos_us = (int64_t)llround(g_eng.position * 1000000.0);
    pthread_mutex_unlock(&g_eng.mu);
    if (pos_us < 0) pos_us = 0;
    return sd_bus_message_append(reply, "x", pos_us);
}

static int mpris_prop_can_next(sd_bus *b, const char *p, const char *i, const char *pr,
                               sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    pthread_mutex_lock(&g_eng.mu);
    int v = g_eng.can_next ? 1 : 0;
    pthread_mutex_unlock(&g_eng.mu);
    return sd_bus_message_append(reply, "b", v);
}

static int mpris_prop_can_prev(sd_bus *b, const char *p, const char *i, const char *pr,
                               sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    pthread_mutex_lock(&g_eng.mu);
    int v = g_eng.can_prev ? 1 : 0;
    pthread_mutex_unlock(&g_eng.mu);
    return sd_bus_message_append(reply, "b", v);
}

static int mpris_prop_can_seek(sd_bus *b, const char *p, const char *i, const char *pr,
                               sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    pthread_mutex_lock(&g_eng.mu);
    int v = (g_eng.duration > 0.0) ? 1 : 0;
    pthread_mutex_unlock(&g_eng.mu);
    return sd_bus_message_append(reply, "b", v);
}

static int mpris_prop_metadata(sd_bus *b, const char *p, const char *i, const char *pr,
                               sd_bus_message *reply, void *u, sd_bus_error *err) {
    (void)b; (void)p; (void)i; (void)pr; (void)u; (void)err;
    char path[PATH_MAX_LEN];
    char title[512];
    char artist[512];
    char album[512];
    char art_url[PATH_MAX_LEN + 64];
    uint64_t serial = 0;
    double dur = 0.0;

    pthread_mutex_lock(&g_eng.mu);
    snprintf(path, sizeof(path), "%s", g_eng.current_path);
    snprintf(title, sizeof(title), "%s", g_eng.meta_title);
    snprintf(artist, sizeof(artist), "%s", g_eng.meta_artist);
    snprintf(album, sizeof(album), "%s", g_eng.meta_album);
    snprintf(art_url, sizeof(art_url), "%s", g_eng.meta_art_url);
    serial = g_eng.track_serial;
    dur = g_eng.duration;
    pthread_mutex_unlock(&g_eng.mu);

    int r = sd_bus_message_open_container(reply, 'a', "{sv}");
    if (r < 0) return r;

    if (path[0]) {
        char track_id[64];
        snprintf(track_id, sizeof(track_id), "/org/eox/track/%llu", (unsigned long long)(serial ? serial : 1));
        r = sd_bus_message_append(reply, "{sv}", "mpris:trackid", "o", track_id);
        if (r < 0) return r;

        if (dur > 0.0) {
            int64_t len_us = (int64_t)llround(dur * 1000000.0);
            r = sd_bus_message_append(reply, "{sv}", "mpris:length", "x", len_us);
            if (r < 0) return r;
        }

        if (!title[0])
            fallback_basename_no_ext(path, title, sizeof(title));
        r = sd_bus_message_append(reply, "{sv}", "xesam:title", "s", title);
        if (r < 0) return r;

        if (artist[0]) {
            r = sd_bus_message_open_container(reply, 'e', "sv");
            if (r < 0) return r;
            r = sd_bus_message_append(reply, "s", "xesam:artist");
            if (r < 0) return r;
            r = sd_bus_message_open_container(reply, 'v', "as");
            if (r < 0) return r;
            r = sd_bus_message_append(reply, "as", 1, artist);
            if (r < 0) return r;
            r = sd_bus_message_close_container(reply);
            if (r < 0) return r;
            r = sd_bus_message_close_container(reply);
            if (r < 0) return r;
        }

        if (album[0]) {
            r = sd_bus_message_append(reply, "{sv}", "xesam:album", "s", album);
            if (r < 0) return r;
        }

        if (is_http_url(path)) {
            r = sd_bus_message_append(reply, "{sv}", "xesam:url", "s", path);
            if (r < 0) return r;
        } else {
            char file_url[PATH_MAX_LEN + 64];
            file_uri_encode(path, file_url, sizeof(file_url));
            if (file_url[0]) {
                r = sd_bus_message_append(reply, "{sv}", "xesam:url", "s", file_url);
                if (r < 0) return r;
            }
        }

        if (art_url[0]) {
            r = sd_bus_message_append(reply, "{sv}", "mpris:artUrl", "s", art_url);
            if (r < 0) return r;
        }
    }

    return sd_bus_message_close_container(reply);
}

static const sd_bus_vtable g_mpris_root_vtable[] = {
    SD_BUS_VTABLE_START(0),
    SD_BUS_METHOD("Raise", "", "", mpris_method_raise, SD_BUS_VTABLE_UNPRIVILEGED),
    SD_BUS_METHOD("Quit",  "", "", mpris_method_quit,  SD_BUS_VTABLE_UNPRIVILEGED),
    SD_BUS_PROPERTY("CanQuit",            "b",  mpris_prop_true,          0, SD_BUS_VTABLE_PROPERTY_CONST),
    SD_BUS_PROPERTY("CanRaise",           "b",  mpris_prop_true,          0, SD_BUS_VTABLE_PROPERTY_CONST),
    SD_BUS_PROPERTY("HasTrackList",       "b",  mpris_prop_false,         0, SD_BUS_VTABLE_PROPERTY_CONST),
    SD_BUS_PROPERTY("Identity",           "s",  mpris_prop_identity,      0, SD_BUS_VTABLE_PROPERTY_CONST),
    SD_BUS_PROPERTY("DesktopEntry",       "s",  mpris_prop_desktop_entry, 0, SD_BUS_VTABLE_PROPERTY_CONST),
    SD_BUS_PROPERTY("SupportedUriSchemes","as", mpris_prop_uri_schemes,   0, SD_BUS_VTABLE_PROPERTY_CONST),
    SD_BUS_PROPERTY("SupportedMimeTypes", "as", mpris_prop_mime_types,    0, SD_BUS_VTABLE_PROPERTY_CONST),
    SD_BUS_VTABLE_END
};

static const sd_bus_vtable g_mpris_player_vtable[] = {
    SD_BUS_VTABLE_START(0),
    SD_BUS_METHOD("Next",        "",   "", mpris_method_next,         SD_BUS_VTABLE_UNPRIVILEGED),
    SD_BUS_METHOD("Previous",    "",   "", mpris_method_prev,         SD_BUS_VTABLE_UNPRIVILEGED),
    SD_BUS_METHOD("Pause",       "",   "", mpris_method_pause,        SD_BUS_VTABLE_UNPRIVILEGED),
    SD_BUS_METHOD("PlayPause",   "",   "", mpris_method_play_pause,   SD_BUS_VTABLE_UNPRIVILEGED),
    SD_BUS_METHOD("Stop",        "",   "", mpris_method_stop,         SD_BUS_VTABLE_UNPRIVILEGED),
    SD_BUS_METHOD("Play",        "",   "", mpris_method_play,         SD_BUS_VTABLE_UNPRIVILEGED),
    SD_BUS_METHOD("Seek",        "x",  "", mpris_method_seek,         SD_BUS_VTABLE_UNPRIVILEGED),
    SD_BUS_METHOD("SetPosition", "ox", "", mpris_method_set_position, SD_BUS_VTABLE_UNPRIVILEGED),
    SD_BUS_SIGNAL("Seeked",      "x",  0),
    SD_BUS_PROPERTY("PlaybackStatus", "s",     mpris_prop_playback_status, 0, SD_BUS_VTABLE_PROPERTY_EMITS_CHANGE),
    SD_BUS_WRITABLE_PROPERTY("LoopStatus", "s", mpris_prop_loop_get,    mpris_prop_loop_set,    0, SD_BUS_VTABLE_PROPERTY_EMITS_CHANGE),
    SD_BUS_WRITABLE_PROPERTY("Rate",       "d", mpris_prop_rate_get,    mpris_prop_rate_set,    0, SD_BUS_VTABLE_PROPERTY_EMITS_CHANGE),
    SD_BUS_WRITABLE_PROPERTY("Shuffle",    "b", mpris_prop_shuffle_get, mpris_prop_shuffle_set, 0, SD_BUS_VTABLE_PROPERTY_EMITS_CHANGE),
    SD_BUS_PROPERTY("Metadata",       "a{sv}", mpris_prop_metadata,        0, SD_BUS_VTABLE_PROPERTY_EMITS_CHANGE),
    SD_BUS_WRITABLE_PROPERTY("Volume",     "d", mpris_prop_volume_get,  mpris_prop_volume_set,  0, SD_BUS_VTABLE_PROPERTY_EMITS_CHANGE),
    SD_BUS_PROPERTY("Position",       "x",     mpris_prop_position_get,    0, 0),
    SD_BUS_PROPERTY("MinimumRate",    "d",     mpris_prop_rate_get,        0, SD_BUS_VTABLE_PROPERTY_CONST),
    SD_BUS_PROPERTY("MaximumRate",    "d",     mpris_prop_rate_get,        0, SD_BUS_VTABLE_PROPERTY_CONST),
    SD_BUS_PROPERTY("CanGoNext",      "b",     mpris_prop_can_next,        0, SD_BUS_VTABLE_PROPERTY_EMITS_CHANGE),
    SD_BUS_PROPERTY("CanGoPrevious",  "b",     mpris_prop_can_prev,        0, SD_BUS_VTABLE_PROPERTY_EMITS_CHANGE),
    SD_BUS_PROPERTY("CanPlay",        "b",     mpris_prop_true,            0, SD_BUS_VTABLE_PROPERTY_CONST),
    SD_BUS_PROPERTY("CanPause",       "b",     mpris_prop_true,            0, SD_BUS_VTABLE_PROPERTY_CONST),
    SD_BUS_PROPERTY("CanSeek",        "b",     mpris_prop_can_seek,        0, SD_BUS_VTABLE_PROPERTY_EMITS_CHANGE),
    SD_BUS_PROPERTY("CanControl",     "b",     mpris_prop_true,            0, SD_BUS_VTABLE_PROPERTY_CONST),
    SD_BUS_VTABLE_END
};

static void *mpris_thread(void *arg) {
    (void)arg;
    sd_bus *bus = NULL;
    sd_bus_slot *slot_root = NULL;
    sd_bus_slot *slot_player = NULL;

    if (sd_bus_open_user(&bus) < 0 || !bus)
        return NULL;

    if (sd_bus_add_object_vtable(bus, &slot_root, "/org/mpris/MediaPlayer2",
                                 "org.mpris.MediaPlayer2", g_mpris_root_vtable, NULL) < 0
            || sd_bus_add_object_vtable(bus, &slot_player, "/org/mpris/MediaPlayer2",
                                        "org.mpris.MediaPlayer2.Player", g_mpris_player_vtable, NULL) < 0
            || sd_bus_request_name(bus, "org.mpris.MediaPlayer2.eox", SD_BUS_NAME_REPLACE_EXISTING) < 0) {
        if (slot_player) sd_bus_slot_unref(slot_player);
        if (slot_root)   sd_bus_slot_unref(slot_root);
        sd_bus_unref(bus);
        return NULL;
    }

    for (;;) {
        while (sd_bus_process(bus, NULL) > 0) {}

        pthread_mutex_lock(&g_eng.mu);
        bool quit = g_eng.quit;
        bool d_state = g_eng.mpris_dirty_state;
        bool d_meta  = g_eng.mpris_dirty_meta;
        bool d_vol   = g_eng.mpris_dirty_vol;
        bool d_opts  = g_eng.mpris_dirty_opts;
        bool seeked  = g_eng.mpris_seeked;
        double seek_pos = g_eng.mpris_seeked_pos;
        g_eng.mpris_dirty_state = false;
        g_eng.mpris_dirty_meta  = false;
        g_eng.mpris_dirty_vol   = false;
        g_eng.mpris_dirty_opts  = false;
        g_eng.mpris_seeked      = false;
        pthread_mutex_unlock(&g_eng.mu);

        if (quit)
            break;

        if (d_state) {
            sd_bus_emit_properties_changed(bus, "/org/mpris/MediaPlayer2",
                                           "org.mpris.MediaPlayer2.Player", "PlaybackStatus", NULL);
        }
        if (d_meta) {
            sd_bus_emit_properties_changed(bus, "/org/mpris/MediaPlayer2",
                                           "org.mpris.MediaPlayer2.Player", "Metadata", "CanSeek", NULL);
        }
        if (d_vol) {
            sd_bus_emit_properties_changed(bus, "/org/mpris/MediaPlayer2",
                                           "org.mpris.MediaPlayer2.Player", "Volume", NULL);
        }
        if (d_opts) {
            sd_bus_emit_properties_changed(bus, "/org/mpris/MediaPlayer2",
                                           "org.mpris.MediaPlayer2.Player",
                                           "Shuffle", "LoopStatus", "CanGoNext", "CanGoPrevious", NULL);
        }
        if (seeked) {
            int64_t us = (int64_t)llround(seek_pos * 1000000.0);
            if (us < 0) us = 0;
            sd_bus_emit_signal(bus, "/org/mpris/MediaPlayer2",
                               "org.mpris.MediaPlayer2.Player", "Seeked", "x", us);
        }
        sd_bus_flush(bus);

        int bfd = sd_bus_get_fd(bus);
        int bev = sd_bus_get_events(bus);
        uint64_t usec = 0;
        int timeout_ms = 200;
        if (sd_bus_get_timeout(bus, &usec) > 0 && usec != UINT64_MAX) {
            uint64_t ms = usec / 1000;
            if (ms < (uint64_t)timeout_ms) timeout_ms = (int)ms;
        }

        struct pollfd pfds[2];
        nfds_t nfds = 0;
        if (bfd >= 0) {
            pfds[nfds].fd = bfd;
            pfds[nfds].events = (short)bev;
            pfds[nfds].revents = 0;
            nfds++;
        }
        if (g_eng.mpris_efd >= 0) {
            pfds[nfds].fd = g_eng.mpris_efd;
            pfds[nfds].events = POLLIN;
            pfds[nfds].revents = 0;
            nfds++;
        }
        if (nfds > 0) {
            int pr = poll(pfds, nfds, timeout_ms);
            if (pr > 0 && g_eng.mpris_efd >= 0 && nfds > 0 && (pfds[nfds - 1].revents & POLLIN)) {
                uint64_t val = 0;
                ssize_t rr = read(g_eng.mpris_efd, &val, sizeof(val));
                (void)rr;
            }
        }
    }

    sd_bus_release_name(bus, "org.mpris.MediaPlayer2.eox");
    sd_bus_slot_unref(slot_player);
    sd_bus_slot_unref(slot_root);
    sd_bus_flush_close_unref(bus);
    return NULL;
}

#endif // !EOX_NO_MPRIS

int main(void) {
    av_log_set_level(AV_LOG_QUIET);
    avformat_network_init();

    memset(&g_eng, 0, sizeof(g_eng));
    pthread_mutex_init(&g_eng.mu, NULL);
    pthread_cond_init(&g_eng.cv, NULL);
    g_eng.volume = 0.85f;
    g_eng.balance = 0.0f;
    g_eng.state = STATE_STOPPED;
    g_eng.desired_state = STATE_STOPPED;
    snprintf(g_eng.repeat_mode, sizeof(g_eng.repeat_mode), "%s", "off");
    g_eng.can_next = true;
    g_eng.can_prev = true;
    g_eng.mpris_efd = -1;

#ifndef EOX_NO_MPRIS
    g_eng.mpris_efd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
#endif

    pthread_t th;
    if (pthread_create(&th, NULL, playback_thread, NULL) != 0) {
        emit_error("Failed to start playback thread");
        return 1;
    }

#ifndef EOX_NO_MPRIS
    pthread_t mpris_th;
    bool mpris_started = (pthread_create(&mpris_th, NULL, mpris_thread, NULL) == 0);
#endif

    pthread_mutex_lock(&g_stdout_mu);
    fputs("{\"type\":\"ready\"}\n", stdout);
    fflush(stdout);
    pthread_mutex_unlock(&g_stdout_mu);

    char line[16384];
    while (fgets(line, sizeof(line), stdin)) {
        char cmd[64];
        if (!json_get_string(line, "cmd", cmd, sizeof(cmd)))
            continue;

        if (strcmp(cmd, "load") == 0) {
            char path[PATH_MAX_LEN];
            if (json_get_string(line, "path", path, sizeof(path))) {
                char source_path[PATH_MAX_LEN] = "";
                char title[512] = "";
                char artist[512] = "";
                char album[512] = "";
                char art_url[PATH_MAX_LEN + 64] = "";
                char headers[HEADERS_MAX_LEN] = "";
                json_get_string(line, "sourcePath", source_path, sizeof(source_path));
                json_get_string(line, "title", title, sizeof(title));
                json_get_string(line, "artist", artist, sizeof(artist));
                json_get_string(line, "album", album, sizeof(album));
                json_get_string(line, "artUrl", art_url, sizeof(art_url));
                json_get_string(line, "headers", headers, sizeof(headers));
                bool autoplay = json_get_bool(line, "autoplay", true);
                pthread_mutex_lock(&g_eng.mu);
                snprintf(g_eng.pending_path, sizeof(g_eng.pending_path), "%s", path);
                snprintf(g_eng.pending_source_path, sizeof(g_eng.pending_source_path), "%s", source_path);
                snprintf(g_eng.pending_title, sizeof(g_eng.pending_title), "%s", title);
                snprintf(g_eng.pending_artist, sizeof(g_eng.pending_artist), "%s", artist);
                snprintf(g_eng.pending_album, sizeof(g_eng.pending_album), "%s", album);
                snprintf(g_eng.pending_art_url, sizeof(g_eng.pending_art_url), "%s", art_url);
                snprintf(g_eng.pending_headers, sizeof(g_eng.pending_headers), "%s", headers);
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
        } else if (strcmp(cmd, "clear") == 0) {
            pthread_mutex_lock(&g_eng.mu);
            g_eng.desired_state = STATE_STOPPED;
            g_eng.current_path[0] = '\0';
            g_eng.meta_title[0] = '\0';
            g_eng.meta_artist[0] = '\0';
            g_eng.meta_album[0] = '\0';
            g_eng.meta_art_url[0] = '\0';
            g_eng.duration = 0.0;
            g_eng.position = 0.0;
            mpris_mark_locked(true, true, false, false, false, 0.0);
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
                mpris_mark_locked(false, false, true, false, false, 0.0);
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
        } else if (strcmp(cmd, "mpris_state") == 0) {
            bool shuf = json_get_bool(line, "shuffle", false);
            bool cn   = json_get_bool(line, "canNext", true);
            bool cp   = json_get_bool(line, "canPrev", true);
            char rep[16] = "off";
            json_get_string(line, "repeat", rep, sizeof(rep));
            pthread_mutex_lock(&g_eng.mu);
            g_eng.shuffle = shuf;
            g_eng.can_next = cn;
            g_eng.can_prev = cp;
            snprintf(g_eng.repeat_mode, sizeof(g_eng.repeat_mode), "%s", rep);
            mpris_mark_locked(false, false, false, true, false, 0.0);
            pthread_mutex_unlock(&g_eng.mu);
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
    mpris_wake();
    pthread_cond_broadcast(&g_eng.cv);
    pthread_mutex_unlock(&g_eng.mu);

    pthread_join(th, NULL);
#ifndef EOX_NO_MPRIS
    if (mpris_started)
        pthread_join(mpris_th, NULL);
    if (g_eng.mpris_efd >= 0)
        close(g_eng.mpris_efd);
#endif
    pthread_cond_destroy(&g_eng.cv);
    pthread_mutex_destroy(&g_eng.mu);
    avformat_network_deinit();
    return 0;
}
