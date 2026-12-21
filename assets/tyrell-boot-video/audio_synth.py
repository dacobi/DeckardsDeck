"""Procedural 48 kHz stereo audio synthesizer driven by timeline.py.

Generates authentic retro CRT ambience, BIOS POST beep, serial/teletype output
pulses, optical-drive seek clicks, parity-fault/carrier-loss/ICE-breaker drama,
Tyrell OS synthetic boot chime, mechanical Model-M keystrokes for 'startx', and
CRT mode-switch relay clicks into XFree86.
"""

from __future__ import annotations

import math
import os
import subprocess
import wave

import numpy as np

from timeline import CharEvent, ClipEvent, EffectEvent, Timeline

SAMPLE_RATE = 48000


def _soft_clip(x: np.ndarray, drive: float = 1.0) -> np.ndarray:
    return np.tanh(x * drive) / math.tanh(max(drive, 1e-4))


def _one_pole_lowpass(x: np.ndarray, cutoff_hz: float, sr: int = SAMPLE_RATE) -> np.ndarray:
    """Fast vectorized FFT low-pass filter (no scipy required)."""
    n = len(x)
    if n < 4:
        return x
    freqs = np.fft.rfftfreq(n, d=1.0 / sr)
    spec = np.fft.rfft(x)
    # Smooth 2nd-order Butterworth-like magnitude rolloff
    h = 1.0 / np.sqrt(1.0 + (freqs / max(cutoff_hz, 1.0)) ** 4)
    return np.fft.irfft(spec * h, n=n)


def _bandpass(x: np.ndarray, low_hz: float, high_hz: float, sr: int = SAMPLE_RATE) -> np.ndarray:
    n = len(x)
    if n < 4:
        return x
    freqs = np.fft.rfftfreq(n, d=1.0 / sr)
    spec = np.fft.rfft(x)
    hp = 1.0 / np.sqrt(1.0 + (low_hz / np.maximum(freqs, 1e-3)) ** 4)
    hp[0] = 0.0
    lp = 1.0 / np.sqrt(1.0 + (freqs / max(high_hz, 1.0)) ** 4)
    return np.fft.irfft(spec * hp * lp, n=n)


def _mix_mono(buf: np.ndarray, t_sec: float, sig: np.ndarray, gain: float = 1.0, pan: float = 0.0) -> None:
    """Mix mono signal `sig` into stereo `buf` (N x 2) at timestamp `t_sec`."""
    idx = int(round(t_sec * SAMPLE_RATE))
    if idx >= len(buf) or len(sig) == 0:
        return
    start_sig = 0
    if idx < 0:
        start_sig = -idx
        idx = 0
    avail = min(len(sig) - start_sig, len(buf) - idx)
    if avail <= 0:
        return
    s = sig[start_sig : start_sig + avail] * gain
    # Constant-power stereo pan (-1 = left, 0 = center, +1 = right)
    angle = (pan + 1.0) * (math.pi * 0.25)
    buf[idx : idx + avail, 0] += s * math.cos(angle)
    buf[idx : idx + avail, 1] += s * math.sin(angle)


def _mix_stereo(buf: np.ndarray, t_sec: float, sig_l: np.ndarray, sig_r: np.ndarray, gain: float = 1.0) -> None:
    idx = int(round(t_sec * SAMPLE_RATE))
    if idx >= len(buf) or len(sig_l) == 0:
        return
    avail = min(len(sig_l), len(buf) - idx)
    if avail <= 0:
        return
    buf[idx : idx + avail, 0] += sig_l[:avail] * gain
    buf[idx : idx + avail, 1] += sig_r[:avail] * gain


def _synth_ambience(n_samples: int, tl: Timeline, rng: np.random.Generator) -> np.ndarray:
    """Continuous CRT mains hum + faint orbital mainframe fan + subtle scan tone."""
    t = np.arange(n_samples, dtype=np.float64) / SAMPLE_RATE

    # Warm CRT power transformer hum (60 Hz + gentle harmonics)
    hum = (
        0.55 * np.sin(2.0 * np.pi * 60.0 * t)
        + 0.28 * np.sin(2.0 * np.pi * 120.0 * t + 0.4)
        + 0.12 * np.sin(2.0 * np.pi * 180.0 * t + 1.1)
    )
    hum_env = np.clip(t / 0.45, 0.0, 1.0)
    hum *= hum_env * 0.032

    # Gentle stereo mainframe cooling fan / room tone (low-passed decorrelated noise)
    fan_l = _bandpass(rng.standard_normal(n_samples), 90.0, 620.0) * 0.016
    fan_r = _bandpass(rng.standard_normal(n_samples), 95.0, 600.0) * 0.016

    # Very soft CRT flyback/high-voltage whisper (non-fatiguing 6.8 kHz / 7.9 kHz)
    # Dips cleanly during the 2s mode-switch blank and shifts slightly for XFree86
    fly_freq = np.where(t >= tl.t_xfree86_start, 7920.0, 6840.0)
    fly_phase = 2.0 * np.pi * np.cumsum(fly_freq) / SAMPLE_RATE
    fly_env = np.clip((t - 0.15) / 0.50, 0.0, 1.0)
    # Dip during mode switch blank
    blank_start = tl.t_enter_press + 0.22
    blank_end = tl.t_xfree86_start - 0.05
    in_blank = (t >= blank_start) & (t <= blank_end)
    fly_env = np.where(in_blank, fly_env * 0.18, fly_env)
    fly = np.sin(fly_phase) * fly_env * 0.0055

    stereo = np.zeros((n_samples, 2), dtype=np.float64)
    stereo[:, 0] = hum + fan_l + fly
    stereo[:, 1] = hum + fan_r + fly

    # Duck CRT ambience cleanly during spliced external video clips (25ms ramps)
    if tl.clip_events:
        duck = np.ones(n_samples, dtype=np.float64)
        ramp_n = int(0.025 * SAMPLE_RATE)
        for ev in tl.clip_events:
            i0 = max(0, min(n_samples, int(round(ev.t * SAMPLE_RATE))))
            i1 = max(0, min(n_samples, int(round((ev.t + ev.duration) * SAMPLE_RATE))))
            if i1 <= i0:
                continue
            duck[i0:i1] = 0.0
            if ramp_n > 0:
                f0 = max(0, i0 - ramp_n)
                if i0 > f0:
                    duck[f0:i0] = np.minimum(duck[f0:i0], np.linspace(1.0, 0.0, i0 - f0))
                f1 = min(n_samples, i1 + ramp_n)
                if f1 > i1:
                    duck[i1:f1] = np.minimum(duck[i1:f1], np.linspace(0.0, 1.0, f1 - i1))
        stereo *= duck[:, None]

    return stereo


def _load_clip_audio(
    path: str,
    max_duration: float,
    segments: tuple[tuple[float, float], ...] = (),
    crossfade: float = 0.0,
) -> tuple[np.ndarray, np.ndarray]:
    """Decode stereo 48 kHz float audio from an external clip, optionally splicing segments."""
    if not path or not os.path.isfile(path):
        empty = np.zeros(0, dtype=np.float64)
        return empty, empty
    raw = subprocess.check_output(
        [
            "ffmpeg",
            "-v",
            "error",
            "-i",
            path,
            "-vn",
            "-f",
            "f32le",
            "-ac",
            "2",
            "-ar",
            str(SAMPLE_RATE),
            "pipe:1",
        ],
        stderr=subprocess.DEVNULL,
    )
    if not raw:
        empty = np.zeros(0, dtype=np.float64)
        return empty, empty
    arr = np.frombuffer(raw, dtype=np.float32).astype(np.float64)
    frames = len(arr) // 2
    if frames == 0:
        empty = np.zeros(0, dtype=np.float64)
        return empty, empty
    full_stereo = arr[: frames * 2].reshape((frames, 2)).copy()

    if segments:
        chunks = []
        for s0, s1 in segments:
            i0 = max(0, min(len(full_stereo), int(round(s0 * SAMPLE_RATE))))
            i1 = max(i0, min(len(full_stereo), int(round(s1 * SAMPLE_RATE))))
            if i1 > i0:
                chunks.append(full_stereo[i0:i1].copy())
        if not chunks:
            empty = np.zeros(0, dtype=np.float64)
            return empty, empty
        xf_n = max(0, int(round(crossfade * SAMPLE_RATE)))
        stereo = chunks[0]
        for nxt in chunks[1:]:
            ov = min(xf_n, len(stereo) // 2, len(nxt) // 2)
            if ov > 4:
                # Equal-power cosine crossfade so spliced audio has zero click or volume dip
                theta = np.linspace(0.0, math.pi * 0.5, ov)[:, None]
                blended = stereo[-ov:] * np.cos(theta) + nxt[:ov] * np.sin(theta)
                stereo = np.concatenate([stereo[:-ov], blended, nxt[ov:]], axis=0)
            else:
                stereo = np.concatenate([stereo, nxt], axis=0)
    else:
        stereo = full_stereo

    max_frames = int(round(max_duration * SAMPLE_RATE))
    if max_frames > 0 and len(stereo) > max_frames:
        stereo = stereo[:max_frames]

    # Gain-match quieter clips cleanly toward -3.5 dBFS peak (capped at +15 dB)
    peak = float(np.max(np.abs(stereo)))
    if peak > 1e-5:
        target = 10.0 ** (-3.5 / 20.0)
        gain = min(target / peak, 10.0 ** (15.0 / 20.0))
        stereo *= gain

    # Short 12ms outer edge fades so splice transitions never click
    fade_n = min(int(0.012 * SAMPLE_RATE), len(stereo) // 4)
    if fade_n > 1:
        stereo[:fade_n] *= np.linspace(0.0, 1.0, fade_n)[:, None]
        stereo[-fade_n:] *= np.linspace(1.0, 0.0, fade_n)[:, None]

    return stereo[:, 0], stereo[:, 1]


def extract_clip_envelope(ev: ClipEvent, fps: int = 60) -> np.ndarray:
    """Return a per-frame normalized [0..1] RMS energy envelope for a ClipEvent's audio."""
    n_frames = max(1, int(math.ceil(ev.duration * fps)))
    cl, cr = _load_clip_audio(ev.path, ev.duration, segments=ev.segments, crossfade=ev.crossfade)
    if len(cl) == 0:
        return np.full(n_frames, 0.5, dtype=np.float32)
    mono = 0.5 * (cl + cr)
    env = np.zeros(n_frames, dtype=np.float32)
    spf = SAMPLE_RATE / float(fps)
    for fi in range(n_frames):
        i0 = int(fi * spf)
        i1 = min(len(mono), max(i0 + 1, int((fi + 1) * spf)))
        if i0 < len(mono):
            env[fi] = float(np.sqrt(np.mean(mono[i0:i1] ** 2)))
    peak = float(np.max(env))
    if peak > 1e-6:
        env = np.clip(env / peak, 0.0, 1.0)
    return env


def _synth_crt_power_on(rng: np.random.Generator) -> np.ndarray:
    dur = 0.85
    n = int(dur * SAMPLE_RATE)
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
    # Degauss coil low electromagnetic thump
    degauss_f = 58.0 - 18.0 * np.exp(-t * 6.0)
    degauss = np.sin(2.0 * np.pi * np.cumsum(degauss_f) / SAMPLE_RATE) * np.exp(-t * 5.2) * 0.45
    # Static HV tube crackle + rising soft charge whine
    crackle = _bandpass(rng.standard_normal(n), 1800.0, 8500.0) * np.exp(-t * 8.5) * 0.14
    whine_f = 1200.0 + 4800.0 * (1.0 - np.exp(-t * 4.5))
    whine = np.sin(2.0 * np.pi * np.cumsum(whine_f) / SAMPLE_RATE) * np.sin(np.pi * np.clip(t / 0.65, 0, 1)) * 0.06
    return degauss + crackle + whine


def _synth_post_beep() -> np.ndarray:
    """Authentic IBM PC BIOS POST chassis speaker beep (~1000 Hz, 95ms)."""
    dur = 0.105
    n = int(dur * SAMPLE_RATE)
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
    sq = np.sign(np.sin(2.0 * np.pi * 1000.0 * t))
    filtered = _bandpass(sq, 400.0, 3600.0)
    env = np.ones(n)
    fade = int(0.004 * SAMPLE_RATE)
    env[:fade] = np.linspace(0.0, 1.0, fade)
    env[-fade:] = np.linspace(1.0, 0.0, fade)
    return filtered * env * 0.24


def _synth_char_tick(kind: str, rng: np.random.Generator) -> np.ndarray:
    if kind == "dot":
        dur = 0.007
        n = int(dur * SAMPLE_RATE)
        t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
        freq = 1280.0 + rng.uniform(-60.0, 60.0)
        sig = np.sin(2.0 * np.pi * freq * t) * np.exp(-t * 520.0)
        return sig * 0.055
    if kind == "glitch_tick":
        dur = 0.011
        n = int(dur * SAMPLE_RATE)
        t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
        freq = rng.uniform(700.0, 3400.0)
        sig = np.sign(np.sin(2.0 * np.pi * freq * t)) * 0.5 + rng.standard_normal(n) * 0.4
        sig = _bandpass(sig, 500.0, 4800.0) * np.exp(-t * 280.0)
        return sig * 0.095
    # Standard subtle machine serial/teletype pulse
    dur = 0.008
    n = int(dur * SAMPLE_RATE)
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
    freq = 1950.0 + rng.uniform(-180.0, 180.0)
    click = np.sin(2.0 * np.pi * freq * t) + 0.35 * rng.standard_normal(n)
    click = _bandpass(click, 900.0, 4500.0) * np.exp(-t * 460.0)
    return click * 0.068


def _synth_seek_click(rng: np.random.Generator) -> np.ndarray:
    """Short optical/disk subsystem seek actuator double-tap."""
    dur = 0.055
    n = int(dur * SAMPLE_RATE)
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
    tap1 = np.exp(-t * 240.0) * (np.sin(2.0 * np.pi * 310.0 * t) + 0.5 * rng.standard_normal(n))
    t2 = np.maximum(0.0, t - 0.019)
    tap2 = np.where(t >= 0.019, np.exp(-t2 * 260.0) * (np.sin(2.0 * np.pi * 270.0 * t2) + 0.45 * rng.standard_normal(n)), 0.0)
    return _bandpass(tap1 + 0.75 * tap2, 180.0, 2600.0) * 0.14


def _synth_status_blip(kind: str) -> np.ndarray:
    if kind == "status_active":
        notes = [(740.0, 0.032), (988.0, 0.048)]
    elif kind == "status_ready":
        notes = [(660.0, 0.032), (880.0, 0.032), (1320.0, 0.065)]
    else:
        notes = [(880.0, 0.025), (1320.0, 0.040)]
    parts = []
    for freq, dur in notes:
        n = int(dur * SAMPLE_RATE)
        t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
        env = np.sin(np.pi * np.clip(t / dur, 0.0, 1.0)) ** 0.5
        sig = (np.sin(2.0 * np.pi * freq * t) + 0.2 * np.sin(2.0 * np.pi * freq * 2.0 * t)) * env
        parts.append(sig)
    return np.concatenate(parts) * 0.11


def _synth_err_alarm() -> np.ndarray:
    """Harsh dissonant dual-tone BIOS parity fault alarm."""
    dur = 0.36
    n = int(dur * SAMPLE_RATE)
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
    s1 = np.sign(np.sin(2.0 * np.pi * 355.0 * t))
    s2 = np.sign(np.sin(2.0 * np.pi * 208.0 * t))
    gate = 0.65 + 0.35 * np.sign(np.sin(2.0 * np.pi * 24.0 * t))
    sig = _bandpass((0.6 * s1 + 0.5 * s2) * gate, 180.0, 2900.0)
    env = np.exp(-t * 3.2)
    env[:120] *= np.linspace(0, 1, 120)
    return sig * env * 0.25


def _synth_data_burst(rng: np.random.Generator) -> np.ndarray:
    """FSK modem / memory-dump binary data chatter."""
    dur = 0.34
    n = int(dur * SAMPLE_RATE)
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
    # 60 bps-ish rapid symbol hops
    step = int(0.008 * SAMPLE_RATE)
    freqs = np.zeros(n)
    palette = [1150.0, 1650.0, 2150.0, 2650.0]
    for i in range(0, n, step):
        freqs[i : i + step] = palette[int(rng.integers(0, len(palette)))]
    phase = 2.0 * np.pi * np.cumsum(freqs) / SAMPLE_RATE
    sig = np.sign(np.sin(phase)) * 0.6 + rng.standard_normal(n) * 0.35
    sig = _bandpass(sig, 500.0, 4200.0)
    env = np.sin(np.pi * np.clip(t / dur, 0, 1)) ** 0.35
    return sig * env * 0.16


def _synth_carrier_lost(rng: np.random.Generator) -> np.ndarray:
    """Classic carrier-drop screech collapsing into noisy static."""
    dur = 0.46
    n = int(dur * SAMPLE_RATE)
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
    f = 2250.0 * np.exp(-t * 4.2) + 280.0 + 190.0 * np.sin(2.0 * np.pi * 45.0 * t)
    carrier = np.sin(2.0 * np.pi * np.cumsum(f) / SAMPLE_RATE)
    noise = _bandpass(rng.standard_normal(n), 350.0, 5200.0)
    sig = _soft_clip(carrier * 0.8 + noise * 0.9, drive=1.8)
    env = np.exp(-t * 3.5)
    env[:150] *= np.linspace(0, 1, 150)
    return sig * env * 0.24


def _synth_bus_override() -> np.ndarray:
    dur = 0.22
    n = int(dur * SAMPLE_RATE)
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
    thud = np.sin(2.0 * np.pi * 115.0 * t) * np.exp(-t * 25.0) * 0.7
    chirp_f = np.linspace(480.0, 1080.0, n)
    chirp = np.sin(2.0 * np.pi * np.cumsum(chirp_f) / SAMPLE_RATE) * np.exp(-t * 11.0) * 0.45
    return (thud + chirp) * 0.24


def _synth_ice_alert(intensity: float = 1.0) -> np.ndarray:
    dur = 0.26
    n = int(dur * SAMPLE_RATE)
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
    # Two urgent staccato security warning chirps
    f = np.where((t % 0.13) < 0.065, 1120.0, 840.0)
    gate = np.where((t % 0.13) < 0.095, 1.0, 0.12)
    sig = _bandpass(np.sign(np.sin(2.0 * np.pi * np.cumsum(f) / SAMPLE_RATE)), 450.0, 3400.0)
    env = np.exp(-t * 4.0) * gate
    env[:100] *= np.linspace(0, 1, 100)
    return sig * env * 0.19 * intensity


def _synth_ice_subvert(rng: np.random.Generator) -> np.ndarray:
    dur = 0.30
    n = int(dur * SAMPLE_RATE)
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
    f = 1120.0 * np.exp(-t * 2.8) + 260.0 * np.sin(2.0 * np.pi * 32.0 * t)
    mod = np.sin(2.0 * np.pi * 170.0 * t)
    sig = np.sin(2.0 * np.pi * np.cumsum(f) / SAMPLE_RATE) * (0.6 + 0.4 * mod)
    sig += _bandpass(rng.standard_normal(n), 800.0, 4800.0) * 0.35
    env = np.exp(-t * 4.5)
    env[:100] *= np.linspace(0, 1, 100)
    return _soft_clip(sig, 1.5) * env * 0.22


def _synth_ice_broken(rng: np.random.Generator) -> np.ndarray:
    """Dramatic ICE defense collapse + crisp Tyrell ROM lock-in ping."""
    dur = 0.56
    n = int(dur * SAMPLE_RATE)
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
    # Descending power-down saw + sub impact
    f = 880.0 * np.exp(-t * 5.8) + 65.0
    phase = np.cumsum(f) / SAMPLE_RATE
    saw = 2.0 * (phase - np.floor(phase + 0.5))
    sweep = _one_pole_lowpass(saw, 1400.0) * np.exp(-t * 4.2) * 0.55
    sub = np.sin(2.0 * np.pi * 72.0 * t) * np.exp(-t * 7.5) * 0.55
    shatter = _bandpass(rng.standard_normal(n), 1400.0, 6200.0) * np.exp(-t * 12.0) * 0.28
    # Clean crystalline ROM override lock ping at +0.22s
    t_ping = np.maximum(0.0, t - 0.20)
    ping = np.where(
        t >= 0.20,
        (np.sin(2.0 * np.pi * 1174.66 * t_ping) + 0.4 * np.sin(2.0 * np.pi * 1760.0 * t_ping))
        * np.exp(-t_ping * 9.5)
        * 0.35,
        0.0,
    )
    return (sweep + sub + shatter + ping) * 0.30


def _synth_tyrell_chime() -> tuple[np.ndarray, np.ndarray]:
    """Dark cyberpunk Vangelis-inspired synthetic D-minor9 stereo boot chord."""
    dur = 1.05
    n = int(dur * SAMPLE_RATE)
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
    # D3, A3, D4, E4, F4, A4 (rich Blade Runner harmonic palette)
    freqs = [146.83, 220.00, 293.66, 329.63, 349.23, 440.00]
    sig_l = np.zeros(n, dtype=np.float64)
    sig_r = np.zeros(n, dtype=np.float64)
    for idx, f in enumerate(freqs):
        # Slight analog chorus detune L vs R
        detune = 0.0028 * (1 + idx * 0.15)
        wl = np.sin(2.0 * np.pi * f * (1.0 - detune) * t) + 0.28 * np.sin(2.0 * np.pi * f * 2.0 * t)
        wr = np.sin(2.0 * np.pi * f * (1.0 + detune) * t) + 0.28 * np.sin(2.0 * np.pi * f * 2.0 * t)
        weight = 1.0 / (1.0 + idx * 0.22)
        sig_l += wl * weight
        sig_r += wr * weight
    attack = np.clip(t / 0.035, 0.0, 1.0)
    decay = np.exp(-t * 2.8)
    env = attack * decay
    sig_l = _one_pole_lowpass(sig_l, 2200.0) * env * 0.14
    sig_r = _one_pole_lowpass(sig_r, 2200.0) * env * 0.14
    return sig_l, sig_r


def _synth_boot_success() -> tuple[np.ndarray, np.ndarray]:
    """Clean, authoritative 3-note ascending system-ready chime."""
    notes = [(587.33, 0.0, 0.18), (880.00, 0.085, 0.22), (1174.66, 0.175, 0.34)]
    dur = 0.55
    n = int(dur * SAMPLE_RATE)
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
    sig_l = np.zeros(n, dtype=np.float64)
    sig_r = np.zeros(n, dtype=np.float64)
    for freq, start, ndur in notes:
        tn = t - start
        mask = tn >= 0.0
        tm = np.where(mask, tn, 0.0)
        env = np.where(mask, np.clip(tm / 0.008, 0.0, 1.0) * np.exp(-tm * (5.5 / ndur * 0.25)), 0.0)
        sig_l += (np.sin(2.0 * np.pi * freq * 0.999 * tm) + 0.18 * np.sin(2.0 * np.pi * freq * 2.0 * tm)) * env
        sig_r += (np.sin(2.0 * np.pi * freq * 1.001 * tm) + 0.18 * np.sin(2.0 * np.pi * freq * 2.0 * tm)) * env
    return sig_l * 0.14, sig_r * 0.14


def _synth_mechanical_key(is_enter: bool, rng: np.random.Generator) -> np.ndarray:
    """Realistic IBM Model M buckling-spring mechanical key click + housing thock."""
    dur = 0.095 if is_enter else 0.075
    n = int(dur * SAMPLE_RATE)
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE

    # 1. Sharp metallic spring snap (first ~2.5 ms)
    snap_raw = rng.standard_normal(n)
    snap_f_lo = 2600.0 if is_enter else 3200.0
    snap = _bandpass(snap_raw, snap_f_lo, 7800.0) * np.exp(-t * 780.0) * (0.95 if is_enter else 0.85)

    # 2. Hollow plastic keycap bottom-out thock (~2-18 ms)
    thock_f = rng.uniform(250.0, 310.0) if is_enter else rng.uniform(360.0, 470.0)
    thock = (
        np.sin(2.0 * np.pi * thock_f * t) * 0.65
        + np.sin(2.0 * np.pi * (thock_f * 1.85) * t) * 0.35
    ) * np.exp(-t * (125.0 if is_enter else 165.0))

    # 3. Stabilizer rattle on Enter + soft key-up release click ~42ms later
    rel_delay = 0.052 if is_enter else 0.042
    t_rel = np.maximum(0.0, t - rel_delay)
    rel = np.where(
        t >= rel_delay,
        _bandpass(rng.standard_normal(n), 2200.0, 5800.0) * np.exp(-t_rel * 620.0) * 0.32,
        0.0,
    )

    sig = snap + thock * (0.85 if is_enter else 0.62) + rel
    return sig * (0.42 if is_enter else 0.32)


def _synth_crt_relay(turning_on: bool, rng: np.random.Generator) -> np.ndarray:
    """Authentic CRT monitor video-mode switch electromagnetic relay click + sync sweep."""
    dur = 0.28 if turning_on else 0.14
    n = int(dur * SAMPLE_RATE)
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE

    # Mechanical relay switch clack
    clack = _bandpass(rng.standard_normal(n), 600.0, 5400.0) * np.exp(-t * 360.0) * 0.65
    body = np.sin(2.0 * np.pi * (210.0 if turning_on else 240.0) * t) * np.exp(-t * 110.0) * 0.45

    if turning_on:
        # Second relay latch at +0.032s + brief rising deflection lock sweep
        t2 = np.maximum(0.0, t - 0.032)
        latch = np.where(t >= 0.032, _bandpass(rng.standard_normal(n), 900.0, 6000.0) * np.exp(-t2 * 420.0) * 0.55, 0.0)
        f = 750.0 + 3100.0 * (1.0 - np.exp(-t * 14.0))
        sweep = np.sin(2.0 * np.pi * np.cumsum(f) / SAMPLE_RATE) * np.exp(-t * 10.5) * 0.14
        # Soft degauss bloom
        hum_pop = np.sin(2.0 * np.pi * 62.0 * t) * np.exp(-t * 11.0) * 0.25
        return (clack + body + latch + sweep + hum_pop) * 0.36
    else:
        f = 2800.0 * np.exp(-t * 18.0) + 420.0
        sweep = np.sin(2.0 * np.pi * np.cumsum(f) / SAMPLE_RATE) * np.exp(-t * 18.0) * 0.12
        return (clack + body + sweep) * 0.32


def synthesize_audio(tl: Timeline, wav_path: str) -> dict[str, float]:
    """Synthesize the complete 48 kHz 16-bit stereo WAV aligned to `tl`."""
    rng = np.random.default_rng(41984)
    n_samples = int(math.ceil(tl.total_duration * SAMPLE_RATE))

    buf = _synth_ambience(n_samples, tl, rng)

    # 1. Character output micro-sounds (machine ticks & dot pulses)
    for ev in tl.char_events:
        if ev.sound in ("tick", "dot", "glitch_tick"):
            sig = _synth_char_tick(ev.sound, rng)
            pan = float(rng.uniform(-0.14, 0.14))
            _mix_mono(buf, ev.t, sig, gain=1.0, pan=pan)

    # 2. High-level EffectEvents (beeps, alarms, chimes, keystrokes, CRT relays)
    for ev in tl.effect_events:
        k = ev.kind
        if k == "crt_power_on":
            _mix_mono(buf, ev.t, _synth_crt_power_on(rng), gain=0.85)
        elif k == "post_beep":
            _mix_mono(buf, ev.t, _synth_post_beep(), gain=1.0)
        elif k == "seek_click":
            _mix_mono(buf, ev.t, _synth_seek_click(rng), gain=ev.intensity, pan=float(rng.uniform(-0.25, 0.25)))
        elif k in ("status_ok", "status_active", "status_ready"):
            _mix_mono(buf, ev.t, _synth_status_blip(k), gain=ev.intensity)
        elif k == "err_alarm":
            _mix_mono(buf, ev.t, _synth_err_alarm(), gain=ev.intensity)
        elif k == "data_burst":
            _mix_mono(buf, ev.t, _synth_data_burst(rng), gain=ev.intensity)
        elif k == "carrier_lost":
            _mix_mono(buf, ev.t, _synth_carrier_lost(rng), gain=ev.intensity)
        elif k == "bus_override":
            _mix_mono(buf, ev.t, _synth_bus_override(), gain=ev.intensity)
        elif k == "ice_alert":
            _mix_mono(buf, ev.t, _synth_ice_alert(ev.intensity), gain=1.0)
        elif k == "ice_subvert":
            _mix_mono(buf, ev.t, _synth_ice_subvert(rng), gain=ev.intensity)
        elif k == "ice_broken":
            _mix_mono(buf, ev.t, _synth_ice_broken(rng), gain=ev.intensity)
        elif k == "tyrell_chime":
            sl, sr = _synth_tyrell_chime()
            _mix_stereo(buf, ev.t, sl, sr, gain=ev.intensity)
        elif k == "boot_success":
            sl, sr = _synth_boot_success()
            _mix_stereo(buf, ev.t, sl, sr, gain=ev.intensity)
        elif k == "key_click":
            _mix_mono(buf, ev.t, _synth_mechanical_key(False, rng), gain=ev.intensity, pan=float(rng.uniform(-0.18, 0.18)))
        elif k == "key_enter":
            _mix_mono(buf, ev.t, _synth_mechanical_key(True, rng), gain=ev.intensity, pan=0.12)
        elif k == "crt_relay_off":
            _mix_mono(buf, ev.t, _synth_crt_relay(False, rng), gain=ev.intensity)
        elif k == "crt_relay_on":
            _mix_mono(buf, ev.t, _synth_crt_relay(True, rng), gain=ev.intensity)

    # 3. Spliced external video clips' stereo audio tracks
    for ev in tl.clip_events:
        cl, cr = _load_clip_audio(ev.path, ev.duration, segments=ev.segments, crossfade=ev.crossfade)
        if len(cl) > 0:
            _mix_stereo(buf, ev.t, cl, cr, gain=1.0)

    # Gentle master soft-limiter + normalize to -2.0 dBFS peak for clean broadcast headroom
    buf = _soft_clip(buf, drive=1.15)
    peak = float(np.max(np.abs(buf)))
    target_peak = 10.0 ** (-2.0 / 20.0)  # ~0.794
    if peak > 1e-6:
        buf *= target_peak / max(peak, target_peak)

    # Short 120ms fade-out at very end so the clip ends cleanly with zero click
    fade_out = int(0.12 * SAMPLE_RATE)
    if fade_out < n_samples:
        ramp = np.linspace(1.0, 0.0, fade_out)[:, None]
        buf[-fade_out:] *= ramp

    pcm = np.clip(np.round(buf * 32767.0), -32768, 32767).astype(np.int16)

    with wave.open(wav_path, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(pcm.tobytes())

    final_peak_db = 20.0 * math.log10(max(float(np.max(np.abs(buf))), 1e-9))
    rms_db = 20.0 * math.log10(max(float(np.sqrt(np.mean(buf * buf))), 1e-9))
    return {
        "duration_s": n_samples / float(SAMPLE_RATE),
        "peak_dbfs": final_peak_db,
        "rms_dbfs": rms_db,
    }


if __name__ == "__main__":
    from timeline import build_timeline

    tl = build_timeline()
    stats = synthesize_audio(tl, "/tmp/test_boot_audio.wav")
    print("Audio synthesized:", stats)
