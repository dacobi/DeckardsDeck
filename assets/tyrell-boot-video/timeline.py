"""Deterministic event timeline for the Tessier-Ashpool / Tyrell OS boot video.

Both the video renderer and audio synthesizer consume this single timeline so
every visual character, glitch, keystroke, and XFree86 mode switch is strictly
frame-synchronized with its sound effect.
"""

from __future__ import annotations

import os
import re
import subprocess
from dataclasses import dataclass, field
from typing import List

FPS_ALIGN = 60.0


@dataclass(frozen=True)
class CharEvent:
    t: float
    ch: str
    # Style hint: "normal", "bright", "alert", "error", "dim", "banner", "prompt", "user"
    style: str = "normal"
    # Optional sound hint per character: None, "tick", "dot", "glitch_tick", "key", "enter"
    sound: str | None = None


@dataclass(frozen=True)
class EffectEvent:
    t: float
    duration: float
    kind: str
    intensity: float = 1.0


@dataclass(frozen=True)
class ClipEvent:
    t: float
    duration: float
    path: str
    name: str
    # Optional audio-only splice ranges [(start_s, end_s), ...] with crossfade (s)
    segments: tuple[tuple[float, float], ...] = ()
    crossfade: float = 0.0


@dataclass
class Timeline:
    char_events: List[CharEvent] = field(default_factory=list)
    effect_events: List[EffectEvent] = field(default_factory=list)
    clip_events: List[ClipEvent] = field(default_factory=list)
    t_hack1_start: float = 0.0
    t_intrusion_start: float = 0.0
    t_morescript_start: float = 0.0
    t_hack2_start: float = 0.0
    t_takeover_start: float = 0.0
    t_boot_end: float = 0.0
    t_prompt_start: float = 0.0
    t_prompt_end: float = 0.0
    t_typing_start: float = 0.0
    t_enter_press: float = 0.0
    t_xfree86_start: float = 0.0
    total_duration: float = 0.0


def probe_clip_duration(path: str, fallback: float) -> float:
    """Return exact clip duration aligned to 60fps frame boundary via ffprobe."""
    if path and os.path.isfile(path):
        try:
            out = subprocess.check_output(
                [
                    "ffprobe",
                    "-v",
                    "error",
                    "-show_entries",
                    "format=duration",
                    "-of",
                    "default=noprint_wrappers=1:nokey=1",
                    path,
                ],
                text=True,
                stderr=subprocess.DEVNULL,
            ).strip()
            dur = float(out)
            if dur > 0.05:
                return max(1, int(round(dur * FPS_ALIGN))) / FPS_ALIGN
        except Exception:
            pass
    return max(1, int(round(fallback * FPS_ALIGN))) / FPS_ALIGN


def build_timeline(
    prompt_text: str = "eldon@nexus-la.tyrell.corp $ ",
    xfree86_hold: float = 4.0,
    hack1_path: str | None = None,
    hack2_path: str | None = None,
    morescript_path: str | None = None,
) -> Timeline:
    """Construct the complete timestamped sequence for boot, clips, shell, and XFree86."""
    proj_dir = os.path.dirname(os.path.abspath(__file__))
    if hack1_path is None:
        hack1_path = os.path.join(proj_dir, "hack1.mp4")
    if hack2_path is None:
        hack2_path = os.path.join(proj_dir, "hack2.mp4")
    if morescript_path is None:
        morescript_path = os.path.join(proj_dir, "morescript.txt")

    tl = Timeline()
    t = 0.0

    def emit_effect(kind: str, duration: float = 0.1, intensity: float = 1.0, offset: float = 0.0) -> None:
        tl.effect_events.append(EffectEvent(t=t + offset, duration=duration, kind=kind, intensity=intensity))

    def emit_text(
        text: str,
        cps: float = 145.0,
        style: str = "normal",
        sound: str | None = "tick",
        dot_cps: float = 230.0,
        tick_stride: int = 2,
    ) -> None:
        nonlocal t
        for idx, ch in enumerate(text):
            if ch == ".":
                dt = 1.0 / dot_cps
                snd = "dot" if (sound and idx % 2 == 0) else None
            elif ch == " ":
                dt = 0.65 / cps
                snd = None
            else:
                dt = 1.0 / cps
                snd = sound if (sound and idx % tick_stride == 0) else None
            tl.char_events.append(CharEvent(t=t, ch=ch, style=style, sound=snd))
            t += dt

    def newline(pause: float = 0.05) -> None:
        nonlocal t
        tl.char_events.append(CharEvent(t=t, ch="\n", style="normal", sound=None))
        t += pause

    def emit_status_line(
        prefix: str,
        dots: str,
        status: str,
        cps: float = 145.0,
        dot_cps: float = 220.0,
        pre_status_pause: float = 0.16,
        post_pause: float = 0.08,
        status_style: str = "bright",
        seek: bool = True,
        ok_sound: str = "status_ok",
    ) -> None:
        nonlocal t
        if seek:
            emit_effect("seek_click", duration=0.06, intensity=0.7)
        emit_text(prefix, cps=cps, style="normal", sound="tick")
        if dots:
            emit_text(dots, cps=dot_cps, dot_cps=dot_cps, style="dim", sound="dot")
        t += pre_status_pause
        if status:
            if ok_sound:
                emit_effect(ok_sound, duration=0.09, intensity=0.8)
            emit_text(status, cps=220.0, style=status_style, sound=None)
        newline(pause=post_pause)

    # ------------------------------------------------------------------
    # 0. CRT Power-on & BIOS POST Beep
    # ------------------------------------------------------------------
    emit_effect("crt_power_on", duration=0.85, intensity=1.0)
    t = 0.45
    emit_effect("post_beep", duration=0.11, intensity=1.0)
    t = 0.72

    # ------------------------------------------------------------------
    # 1. Tessier-Ashpool BIOS Header
    # ------------------------------------------------------------------
    emit_text("TESSIER-ASHPOOL S.A. // VILLA STRAYLIGHT ORBITAL NODE 04", cps=155.0, style="bright")
    newline(0.06)
    emit_text("TA-BIOS v4.19.84 (C) FREESIDE SYSTEMS DIVISION", cps=155.0, style="normal")
    newline(0.06)
    emit_text("CPU: HOSAKA-9000 NEURAL ARRAY @ 4.80 THz", cps=155.0, style="normal")
    newline(0.06)
    emit_status_line(
        "MEM: 65536 PB OPTICAL CORE ",
        "......................",
        " OK",
        cps=150.0,
        dot_cps=190.0,
        pre_status_pause=0.22,
        post_pause=0.14,
    )
    newline(0.08)

    # ------------------------------------------------------------------
    # 2. Subsystem Initialization
    # ------------------------------------------------------------------
    emit_status_line(
        "INITIALIZING SENSORY-NET BUS ",
        "....................",
        " OK",
        cps=145.0,
        dot_cps=200.0,
        pre_status_pause=0.18,
        post_pause=0.08,
    )
    emit_status_line(
        "MOUNTING STRAYLIGHT SUB-CORE [0x004F:0x9A12] ",
        "...",
        " OK",
        cps=145.0,
        dot_cps=180.0,
        pre_status_pause=0.20,
        post_pause=0.08,
    )
    emit_status_line(
        "LOADING BLACK-ICE DAEMON [MANTICORE-IV] ",
        "........",
        " ACTIVE",
        cps=145.0,
        dot_cps=185.0,
        pre_status_pause=0.22,
        post_pause=0.10,
        status_style="bright",
        ok_sound="status_active",
    )

    # Hang right before gene-lock fails
    emit_effect("seek_click", duration=0.07, intensity=0.8)
    emit_text("VERIFYING CRYPTOGRAPHIC GENE-LOCK ", cps=140.0, style="normal")
    emit_text(".............. ", cps=140.0, dot_cps=120.0, style="dim", sound="dot")
    t += 0.48
    newline(0.02)

    # ------------------------------------------------------------------
    # 3a. Scripted Hack 1 CRT fault burst synced to hack1.mp4 audio (0.81s)
    # ------------------------------------------------------------------
    t = int(round(t * FPS_ALIGN)) / FPS_ALIGN
    hack1_dur = probe_clip_duration(hack1_path, 0.81)
    tl.t_hack1_start = t
    tl.clip_events.append(ClipEvent(t=t, duration=hack1_dur, path=hack1_path, name="hack1"))
    t += hack1_dur

    # ------------------------------------------------------------------
    # 3b. Return to pre-hack1 CRT text -> RED CAPS "INTRUSION ATTEMPT DETECTED"
    # ------------------------------------------------------------------
    t += 0.14
    tl.t_intrusion_start = t
    emit_effect("ice_alert", duration=0.28, intensity=0.95)
    emit_text("INTRUSION ATTEMPT DETECTED", cps=175.0, style="error", sound="tick")
    newline(0.16)
    newline(0.05)

    # ------------------------------------------------------------------
    # 3c. Condensed ALL-CAPS Tessier-Ashpool defense log (morescript.txt)
    # ------------------------------------------------------------------
    tl.t_morescript_start = t
    if morescript_path and os.path.isfile(morescript_path):
        with open(morescript_path, "r", encoding="utf-8") as fp:
            more_lines = fp.read().splitlines()
    else:
        more_lines = []

    status_re = re.compile(r"^(.*?)(\.{3,})(\s*\[[^\]]+\]\s*)$")
    prev_blank = True
    for raw_line in more_lines:
        line = raw_line.rstrip().replace("\u2014", "--").replace("\u2013", "-").upper()
        if line == "":
            newline(0.07)
            prev_blank = True
            continue
        m = status_re.match(line)
        if m:
            st_tag = m.group(3).strip()
            is_alert = "ALERT" in st_tag or "FAIL" in st_tag
            emit_status_line(
                m.group(1),
                m.group(2),
                m.group(3),
                cps=225.0,
                dot_cps=340.0,
                pre_status_pause=0.08,
                post_pause=0.05,
                status_style="error" if is_alert else "bright",
                seek=prev_blank,
                ok_sound="err_alarm" if is_alert else "status_ok",
            )
        else:
            if line.startswith("CRITICAL:"):
                line_style = "error"
                emit_effect("ice_alert", duration=0.18, intensity=0.80)
            elif line.startswith("WARNING:") or line.startswith("WATCHDOG:"):
                line_style = "amber"
                emit_effect("seek_click", duration=0.06, intensity=0.75)
            else:
                line_style = "normal"
                if prev_blank:
                    emit_effect("seek_click", duration=0.05, intensity=0.6)
            emit_text(line, cps=215.0, style=line_style, sound="tick", tick_stride=2)
            newline(0.07)
        prev_blank = False

    t += 0.20

    # ------------------------------------------------------------------
    # 3d. Scripted Hack 2 5-beat exploit climax synced to spliced hack2.mp4 audio (~5.00s)
    #     Keeps 0.00-2.62s (initial hit + first peak) crossfaded (0.12s) into 7.59-10.09s (surge + final slam)
    # ------------------------------------------------------------------
    t = int(round(t * FPS_ALIGN)) / FPS_ALIGN
    hack2_full = probe_clip_duration(hack2_path, 10.09)
    if hack2_full >= 9.5:
        h2_segs = ((0.00, 2.62), (max(2.62, hack2_full - 2.50), hack2_full))
        h2_xfade = 0.12
        raw_dur = sum(b - a for a, b in h2_segs) - h2_xfade * (len(h2_segs) - 1)
        hack2_dur = max(1, int(round(raw_dur * FPS_ALIGN))) / FPS_ALIGN
    else:
        h2_segs = ()
        h2_xfade = 0.0
        hack2_dur = hack2_full
    tl.t_hack2_start = t
    tl.clip_events.append(
        ClipEvent(t=t, duration=hack2_dur, path=hack2_path, name="hack2", segments=h2_segs, crossfade=h2_xfade)
    )
    t += hack2_dur

    # ------------------------------------------------------------------
    # 3e. Clear back to empty green monitor -> "SYSTEM TAKEOVER SUCCESSFUL"
    # ------------------------------------------------------------------
    tl.char_events.append(CharEvent(t=t, ch="\x0c", style="normal", sound=None))
    t += 0.22
    tl.t_takeover_start = t
    emit_effect("bus_override", duration=0.22, intensity=0.90)
    emit_effect("boot_success", duration=0.45, intensity=0.85, offset=0.08)
    emit_text("SYSTEM TAKEOVER SUCCESSFUL", cps=165.0, style="bright", sound="tick")
    newline(0.20)
    newline(0.10)

    # ------------------------------------------------------------------
    # 4. Register Flush & Boot Vector Takeover
    # ------------------------------------------------------------------
    emit_status_line(
        "FLUSHING TESSIER-ASHPOOL VOLATILE REGISTERS ",
        "...",
        " DONE",
        cps=155.0,
        dot_cps=180.0,
        pre_status_pause=0.18,
        post_pause=0.07,
    )
    emit_status_line(
        "RE-MAPPING BOOT VECTOR TO EXTERNAL ROM ",
        ".........",
        " OK",
        cps=155.0,
        dot_cps=200.0,
        pre_status_pause=0.18,
        post_pause=0.09,
    )
    emit_text(
        'SIGNATURE VERIFIED: TYRELL CORP // "MORE HUMAN THAN HUMAN"',
        cps=150.0,
        style="bright",
        sound="tick",
    )
    newline(0.28)
    newline(0.10)

    # ------------------------------------------------------------------
    # 5. Tyrell OS v9.6 Banner
    # ------------------------------------------------------------------
    emit_effect("tyrell_chime", duration=0.85, intensity=1.0)
    emit_text("=" * 60, cps=320.0, style="banner", sound="tick", tick_stride=4)
    newline(0.04)
    emit_text("  TYRELL OS v9.6 (NEXUS KERNEL 4.12.0-ESPER)", cps=180.0, style="banner", sound="tick")
    newline(0.04)
    emit_text("  (C) TYRELL CORPORATION - LOS ANGELES / OFF-WORLD", cps=180.0, style="banner", sound="tick")
    newline(0.04)
    emit_text("=" * 60, cps=320.0, style="banner", sound="tick", tick_stride=4)
    newline(0.22)
    newline(0.08)

    # ------------------------------------------------------------------
    # 6. Kernel Subsystem Boot Log
    # ------------------------------------------------------------------
    emit_effect("seek_click", duration=0.05, intensity=0.55)
    emit_text("[  0.014] Initializing synthetic kernel subsystems...", cps=165.0, style="normal", sound="tick")
    newline(0.14)

    emit_status_line(
        "[  0.089] Loading Voight-Kampff biometric hooks ",
        "..........",
        " OK",
        cps=170.0,
        dot_cps=250.0,
        pre_status_pause=0.12,
        post_pause=0.07,
    )
    emit_status_line(
        "[  0.142] Mounting Esper optical-frame filesystem ",
        "........",
        " OK",
        cps=170.0,
        dot_cps=250.0,
        pre_status_pause=0.12,
        post_pause=0.07,
    )
    emit_status_line(
        "[  0.215] Spoofing Freeside orbital telemetry beacons ",
        "....",
        " OK",
        cps=170.0,
        dot_cps=250.0,
        pre_status_pause=0.12,
        post_pause=0.07,
    )
    emit_status_line(
        "[  0.304] Disabling Tessier-Ashpool deadman triggers ",
        ".....",
        " OK",
        cps=170.0,
        dot_cps=250.0,
        pre_status_pause=0.12,
        post_pause=0.08,
    )
    emit_status_line(
        "[  0.418] Allocating neural-bridge workspace ",
        ".............",
        " OK",
        cps=170.0,
        dot_cps=250.0,
        pre_status_pause=0.13,
        post_pause=0.08,
    )
    emit_status_line(
        "[  0.512] Starting Tyrell remote uplink daemon ",
        "...........",
        " READY",
        cps=170.0,
        dot_cps=250.0,
        pre_status_pause=0.15,
        post_pause=0.14,
        status_style="bright",
        ok_sound="status_ready",
    )
    newline(0.12)

    emit_effect("boot_success", duration=0.45, intensity=1.0)
    emit_text("BOOT PROCESS SUCCESSFUL", cps=165.0, style="bright", sound="tick")
    tl.t_boot_end = t

    # ------------------------------------------------------------------
    # 7. Wait ~0.5s -> Shell Prompt -> Wait ~0.5s -> Human Typing "startx" + Enter
    # ------------------------------------------------------------------
    newline(0.02)
    newline(0.48)  # total ~0.50s pause after BOOT PROCESS SUCCESSFUL

    tl.t_prompt_start = t
    emit_text(prompt_text, cps=260.0, style="prompt", sound="tick", tick_stride=3)
    tl.t_prompt_end = t

    # Wait 0.5s with blinking cursor before human begins typing
    t += 0.50
    tl.t_typing_start = t

    # Medium human typing cadence for "startx" (slightly varied per key)
    startx_chars = ["s", "t", "a", "r", "t", "x"]
    key_delays = [0.145, 0.120, 0.165, 0.130, 0.155, 0.190]
    for ch, delay in zip(startx_chars, key_delays):
        tl.char_events.append(CharEvent(t=t, ch=ch, style="user", sound="key"))
        emit_effect("key_click", duration=0.04, intensity=0.95)
        t += delay

    # Press <ENTER>
    tl.t_enter_press = t
    tl.char_events.append(CharEvent(t=t, ch="\n", style="user", sound="enter"))
    emit_effect("key_enter", duration=0.06, intensity=1.0)

    # ------------------------------------------------------------------
    # 8. 2.0s Delay -> Default XFree86 Root Window
    # ------------------------------------------------------------------
    # Shortly after Enter, terminal switches video mode (CRT relay click + sync blank)
    emit_effect("mode_switch_blank", duration=1.85, intensity=1.0, offset=0.15)
    emit_effect("crt_relay_off", duration=0.12, intensity=1.0, offset=0.22)
    emit_effect("crt_relay_on", duration=0.28, intensity=1.0, offset=1.82)

    tl.t_xfree86_start = tl.t_enter_press + 2.00
    emit_effect("xfree86_on", duration=0.35, intensity=1.0, offset=2.00)

    tl.total_duration = tl.t_xfree86_start + xfree86_hold
    return tl


if __name__ == "__main__":
    timeline = build_timeline()
    print(f"Total chars:     {len(timeline.char_events)}")
    print(f"Total effects:   {len(timeline.effect_events)}")
    print(f"Boot ends at:    {timeline.t_boot_end:.2f}s")
    print(f"Prompt appears:  {timeline.t_prompt_start:.2f}s .. {timeline.t_prompt_end:.2f}s")
    print(f"Typing 'startx': {timeline.t_typing_start:.2f}s -> Enter at {timeline.t_enter_press:.2f}s")
    print(f"XFree86 starts:  {timeline.t_xfree86_start:.2f}s")
    print(f"Total duration:  {timeline.total_duration:.2f}s")
