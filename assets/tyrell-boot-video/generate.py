#!/usr/bin/env python3
"""Generate the FullHD (1920x1080 @ 60fps) Tessier-Ashpool / Tyrell OS boot video.

Usage:
    python3 generate.py
    python3 generate.py --output /home/dacobi/Videos/tyrell_boot_sequence.mp4
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
import time

from audio_synth import synthesize_audio
from timeline import build_timeline
from video_render import CRTVideoRenderer, DEFAULT_FONT_PATH, FPS, HEIGHT, WIDTH


def parse_args() -> argparse.Namespace:
    proj_dir = os.path.dirname(os.path.abspath(__file__))
    default_out = os.path.abspath(os.path.join(proj_dir, "..", "..", "sekaipop", "assets", "video", "tyrell-boot-sequence.mp4"))
    parser = argparse.ArgumentParser(description="Render Tessier-Ashpool / Tyrell OS CRT boot video.")
    parser.add_argument(
        "--output",
        default=default_out,
        help="Output MP4 file path.",
    )
    parser.add_argument(
        "--prompt",
        default="eldon@nexus-la.tyrell.corp $ ",
        help="Shell prompt printed after BOOT PROCESS SUCCESSFUL.",
    )
    parser.add_argument(
        "--font",
        default=DEFAULT_FONT_PATH,
        help="Path to monospace TrueType/OpenType font.",
    )
    parser.add_argument(
        "--hack1",
        default=os.path.join(proj_dir, "hack1.mp4"),
        help="Path to first hack clip spliced before INTRUSION ATTEMPT DETECTED.",
    )
    parser.add_argument(
        "--hack2",
        default=os.path.join(proj_dir, "hack2.mp4"),
        help="Path to second hack clip spliced after morescript.txt.",
    )
    parser.add_argument(
        "--morescript",
        default=os.path.join(proj_dir, "morescript.txt"),
        help="Path to green defense log text printed after INTRUSION ATTEMPT DETECTED.",
    )
    parser.add_argument(
        "--xfree86-hold",
        type=float,
        default=4.0,
        help="Seconds to hold the default XFree86 root window at the end.",
    )
    parser.add_argument(
        "--preview-dir",
        default="",
        help="Optional directory to save verification PNG stills at key moments.",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    t0 = time.perf_counter()

    out_path = os.path.abspath(args.output)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)

    proj_dir = os.path.dirname(os.path.abspath(__file__))
    wav_path = os.path.join(proj_dir, "boot_audio.wav")

    # 1. Build deterministic timeline
    tl = build_timeline(
        prompt_text=args.prompt,
        xfree86_hold=args.xfree86_hold,
        hack1_path=args.hack1,
        hack2_path=args.hack2,
        morescript_path=args.morescript,
    )
    print(f"[timeline] total duration: {tl.total_duration:.2f}s ({len(tl.char_events)} chars, {len(tl.effect_events)} effects, {len(tl.clip_events)} clips)")
    print(
        f"[timeline] hack1={tl.t_hack1_start:.2f}s | intrusion={tl.t_intrusion_start:.2f}s | "
        f"morescript={tl.t_morescript_start:.2f}s | hack2={tl.t_hack2_start:.2f}s | "
        f"takeover={tl.t_takeover_start:.2f}s | xfree86={tl.t_xfree86_start:.2f}s "
        f"(PAGE2_XROOT_START_MS={int(round(tl.t_xfree86_start * 1000))})"
    )

    # 2. Synthesize synchronized stereo WAV
    print("[audio] synthesizing 48 kHz stereo audio...")
    audio_stats = synthesize_audio(tl, wav_path)
    print(
        f"[audio] wrote {wav_path} ({audio_stats['duration_s']:.2f}s, "
        f"peak={audio_stats['peak_dbfs']:.1f} dBFS, rms={audio_stats['rms_dbfs']:.1f} dBFS)"
    )

    # 3. Prepare preview capture timestamps if requested
    preview_times = None
    preview_dir = None
    if args.preview_dir:
        preview_dir = os.path.abspath(args.preview_dir)
        os.makedirs(preview_dir, exist_ok=True)
        preview_times = {
            "01_bios_pre_hack1": max(0.5, tl.t_hack1_start - 0.10),
            "02_hack1_fault": tl.t_hack1_start + 0.35,
            "03_intrusion_morescript": tl.t_morescript_start + 1.80,
            "04_morescript_end": max(tl.t_morescript_start, tl.t_hack2_start - 0.10),
            "05_hack2_beat1_dump": tl.t_hack2_start + 0.80,
            "06_hack2_beat2_shatter": tl.t_hack2_start + 1.85,
            "07_hack2_beat3_hijack": tl.t_hack2_start + 3.20,
            "08_hack2_beat4_surge": tl.t_hack2_start + 4.35,
            "09_takeover_clean": tl.t_takeover_start + 0.35,
            "10_xfree86_root": tl.t_xfree86_start + 0.50,
        }

    # 4. Launch ffmpeg and stream raw 1920x1080 @ 60fps RGB24 frames directly
    ffmpeg_cmd = [
        "ffmpeg",
        "-y",
        "-loglevel",
        "warning",
        "-f",
        "rawvideo",
        "-pix_fmt",
        "rgb24",
        "-s",
        f"{WIDTH}x{HEIGHT}",
        "-r",
        str(FPS),
        "-i",
        "pipe:0",
        "-i",
        wav_path,
        "-c:v",
        "libx264",
        "-preset",
        "medium",
        "-crf",
        "16",
        "-pix_fmt",
        "yuv420p",
        "-c:a",
        "aac",
        "-b:a",
        "192k",
        "-movflags",
        "+faststart",
        "-shortest",
        out_path,
    ]

    print(f"[video] rendering {WIDTH}x{HEIGHT} @ {FPS}fps -> {out_path}")
    renderer = CRTVideoRenderer(tl, font_path=args.font, fps=FPS)
    proc = subprocess.Popen(ffmpeg_cmd, stdin=subprocess.PIPE)
    assert proc.stdin is not None

    try:
        total_frames = renderer.stream_frames(
            proc.stdin.write,
            preview_times=preview_times,
            preview_out_dir=preview_dir,
        )
    finally:
        proc.stdin.close()

    rc = proc.wait()
    if rc != 0:
        print(f"[error] ffmpeg exited with code {rc}", file=sys.stderr)
        return rc

    elapsed = time.perf_counter() - t0
    size_mb = os.path.getsize(out_path) / (1024.0 * 1024.0)
    print(f"[done] rendered {total_frames} frames in {elapsed:.1f}s -> {out_path} ({size_mb:.2f} MB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
