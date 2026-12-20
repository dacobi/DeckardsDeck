"""FullHD (1920x1080 @ 60fps) green-phosphor CRT & XFree86 root window renderer.

Renders the deterministic Timeline from timeline.py into RGB24 frames using
Pillow (for crisp bitmap-aligned VGA typography & bloom blur) and NumPy
(for P31 phosphor persistence, scanlines, vignette, CRT glitches, and the
authentic XFree86 root_weave + XC_X_cursor).
"""

from __future__ import annotations

import math
import subprocess
from dataclasses import dataclass
from typing import Callable, List, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

from timeline import CharEvent, ClipEvent, EffectEvent, Timeline

WIDTH = 1920
HEIGHT = 1080
FPS = 60

DEFAULT_FONT_PATH = "/usr/share/fonts/TTF/BigBlueTerm437NerdFontMono-Regular.ttf"

# Monochrome P31 green phosphor palette + fiery crimson red fault/intrusion accents
STYLE_COLORS = {
    "dim": (24, 155, 52),
    "normal": (52, 230, 88),
    "prompt": (84, 245, 114),
    "user": (128, 255, 150),
    "bright": (118, 255, 140),
    "banner": (122, 255, 144),
    "error_dim": (210, 52, 42),
    "alert": (255, 76, 54),
    "error": (255, 48, 38),
}

# Authentic X11/XFree86 default XC_X_cursor (16x16 bitmap: '#' = black, '.' = transparent)
# Rendered with a 1-unit white halo outline around the black X, then scaled 2x -> 32x32.
X11_X_CURSOR_16 = [
    "###..........###",
    "####........####",
    "#####......#####",
    ".#####....#####.",
    "..#####..#####..",
    "...##########...",
    "....########....",
    ".....######.....",
    ".....######.....",
    "....########....",
    "...##########...",
    "..#####..#####..",
    ".#####....#####.",
    "#####......#####",
    "####........####",
    "###..........###",
]


@dataclass
class TerminalState:
    lines: List[List[Tuple[str, str]]]
    cursor_row: int
    cursor_col: int


class _ClipStream:
    """Streams decoded 1920x1080@60fps RGB24 frames from an external MP4 clip."""

    def __init__(self, path: str, width: int = WIDTH, height: int = HEIGHT, fps: int = FPS) -> None:
        self.width = width
        self.height = height
        self.frame_bytes = width * height * 3
        self._last_frame = np.zeros((height, width, 3), dtype=np.uint8)
        self._proc = subprocess.Popen(
            [
                "ffmpeg",
                "-v",
                "error",
                "-i",
                path,
                "-vf",
                f"scale={width}:{height}:flags=lanczos,fps={fps}",
                "-f",
                "rawvideo",
                "-pix_fmt",
                "rgb24",
                "pipe:1",
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )

    def read_frame(self) -> np.ndarray:
        if self._proc is None or self._proc.stdout is None:
            return self._last_frame
        buf = self._proc.stdout.read(self.frame_bytes)
        if len(buf) == self.frame_bytes:
            self._last_frame = np.frombuffer(buf, dtype=np.uint8).reshape((self.height, self.width, 3)).copy()
        return self._last_frame

    def close(self) -> None:
        if self._proc is not None:
            try:
                if self._proc.stdout is not None:
                    self._proc.stdout.close()
            except Exception:
                pass
            try:
                self._proc.terminate()
                self._proc.wait(timeout=2)
            except Exception:
                try:
                    self._proc.kill()
                except Exception:
                    pass
            self._proc = None


class CRTVideoRenderer:
    def __init__(
        self,
        timeline: Timeline,
        font_path: str = DEFAULT_FONT_PATH,
        font_size: int = 30,
        fps: int = FPS,
    ) -> None:
        self.tl = timeline
        self.fps = fps
        self.font = ImageFont.truetype(font_path, font_size)
        self.char_w = int(round(self.font.getlength("M")))  # 20 px for size 30
        self.line_h = 34
        self.cols = 80
        self.visible_rows = 28

        # Center the 80x28 terminal grid on the 1920x1080 FullHD canvas
        self.margin_x = (WIDTH - self.cols * self.char_w) // 2  # 160 px
        self.margin_y = (HEIGHT - self.visible_rows * self.line_h) // 2  # 64 px

        # Precompute CRT static masks (scanlines + subtle radial vignette)
        self.scanline_mask = self._build_scanline_mask()
        self.vignette_mask = self._build_vignette_mask(edge_darkness=0.34)
        # Gentler scanlines + vignette for spliced video clips so they stay vivid inside the CRT tube
        self.clip_scanline_mask = (0.50 + 0.50 * self.scanline_mask).astype(np.float32)
        self.clip_vignette_mask = (0.55 + 0.45 * self.vignette_mask).astype(np.float32)
        self.xfree86_frame = self._build_xfree86_root_window()

        # Active external video clip stream (opened lazily on clip entry, closed on exit)
        self._active_clip_ev: ClipEvent | None = None
        self._active_clip_stream: _ClipStream | None = None

        # Precompute CRT tube background (deep P31 phosphor dark glass)
        bg = np.zeros((HEIGHT, WIDTH, 3), dtype=np.float32)
        bg[:, :, 0] = 2.0
        bg[:, :, 1] = 10.0
        bg[:, :, 2] = 4.0
        self.crt_bg = bg * self.vignette_mask

        # Pre-index events for fast sequential frame stepping
        self._char_idx = 0
        self._lines: List[List[Tuple[str, str]]] = [[]]
        self._persistence = np.zeros((HEIGHT, WIDTH, 3), dtype=np.float32)
        self._rng = np.random.default_rng(201911)

        # Cache last rendered raw terminal text layer when text & cursor didn't change
        self._last_text_key: Tuple[int, bool] | None = None
        self._cached_text_np: np.ndarray | None = None
        self._cached_bloom_np: np.ndarray | None = None

    @staticmethod
    def _build_scanline_mask() -> np.ndarray:
        """Subtle 3-pixel CRT scanline modulation (bright, mid, dark trough)."""
        y = np.arange(HEIGHT, dtype=np.int32)
        pattern = np.array([1.00, 0.93, 0.74], dtype=np.float32)
        mask = pattern[y % 3]
        return mask[:, None, None]

    @staticmethod
    def _build_vignette_mask(edge_darkness: float = 0.34) -> np.ndarray:
        """Smooth radial CRT tube vignette."""
        yy, xx = np.mgrid[0:HEIGHT, 0:WIDTH].astype(np.float32)
        nx = (xx - WIDTH * 0.5) / (WIDTH * 0.5)
        ny = (yy - HEIGHT * 0.5) / (HEIGHT * 0.5)
        r2 = nx * nx + ny * ny
        vig = np.clip(1.0 - edge_darkness * (r2 ** 1.35) * 0.65, 0.52, 1.0)
        return vig[:, :, None].astype(np.float32)

    @staticmethod
    def _build_xfree86_root_window() -> np.ndarray:
        """Build the iconic default XFree86 root window:
        White background with the canonical X11 root_weave (0x02, 0x05, 0x08, 0x05)
        black checkerboard pattern of 45-degree rotated lines, plus the classic
        centered X11 XC_X_cursor with crisp white halo.
        """
        # Canonical X11 root_weave 4x4 bitmap = union of 45-deg lines:
        # (x + y) % 4 == 1  OR  (x - y) % 4 == 1
        # Scaled 2x (8x8 tile) so every 45-degree black line and white diamond
        # stays razor-sharp through H.264 4:2:0 encoding without turning gray.
        scale = 2
        y = (np.arange(HEIGHT) // scale)[:, None]
        x = (np.arange(WIDTH) // scale)[None, :]
        is_black = (((x + y) % 4) == 1) | (((x - y) % 4) == 1)

        img = np.full((HEIGHT, WIDTH, 3), 255, dtype=np.uint8)
        img[is_black] = (0, 0, 0)

        # Apply an ultra-subtle monitor bezel darkening only at extreme corners
        # (keeps center 95% pure crisp #FFFFFF / #000000 with zero scanline moire)
        yy, xx = np.mgrid[0:HEIGHT, 0:WIDTH].astype(np.float32)
        nx = (xx - WIDTH * 0.5) / (WIDTH * 0.5)
        ny = (yy - HEIGHT * 0.5) / (HEIGHT * 0.5)
        edge = np.clip(1.0 - 0.05 * ((nx * nx + ny * ny) ** 2.5), 0.90, 1.0)[:, :, None]
        img = np.clip(img.astype(np.float32) * edge, 0, 255).astype(np.uint8)
        return img

    def _advance_chars(self, t: float) -> None:
        """Advance terminal buffer to include all CharEvents with event.t <= t."""
        events = self.tl.char_events
        n = len(events)
        while self._char_idx < n and events[self._char_idx].t <= t:
            ev: CharEvent = events[self._char_idx]
            if ev.ch == "\x0c":
                self._lines = [[]]
                self._persistence.fill(0.0)
                self._last_text_key = None
            elif ev.ch == "\n":
                self._lines.append([])
            else:
                if len(self._lines[-1]) >= self.cols:
                    self._lines.append([])
                self._lines[-1].append((ev.ch, ev.style))
            self._char_idx += 1

    def _active_clip(self, t: float) -> ClipEvent | None:
        for ev in self.tl.clip_events:
            if ev.t <= t < ev.t + ev.duration - 1e-6:
                return ev
        return None

    def _close_active_clip(self) -> None:
        if self._active_clip_stream is not None:
            self._active_clip_stream.close()
            self._active_clip_stream = None
        self._active_clip_ev = None

    def _active_effects(self, t: float) -> List[Tuple[EffectEvent, float]]:
        """Return (event, normalized_progress_0_to_1) for active effects at time t."""
        active = []
        for ev in self.tl.effect_events:
            if ev.t <= t <= ev.t + ev.duration:
                prog = (t - ev.t) / max(ev.duration, 1e-6)
                active.append((ev, prog))
        return active

    def _render_text_and_bloom(self, cursor_on: bool) -> Tuple[np.ndarray, np.ndarray]:
        """Render current visible terminal rows + optional cursor into RGB float32 + bloom."""
        key = (self._char_idx, cursor_on)
        if self._last_text_key == key and self._cached_text_np is not None and self._cached_bloom_np is not None:
            return self._cached_text_np, self._cached_bloom_np

        canvas = Image.new("RGB", (WIDTH, HEIGHT), (0, 0, 0))
        draw = ImageDraw.Draw(canvas)

        total_lines = len(self._lines)
        start_row = max(0, total_lines - self.visible_rows)
        visible = self._lines[start_row:]

        for vis_r, row_chars in enumerate(visible):
            y = self.margin_y + vis_r * self.line_h
            # Batch contiguous runs of the same style for fast Pillow drawing
            col = 0
            while col < len(row_chars):
                style = row_chars[col][1]
                run_start = col
                chars = []
                while col < len(row_chars) and row_chars[col][1] == style:
                    chars.append(row_chars[col][0])
                    col += 1
                text_run = "".join(chars)
                color = STYLE_COLORS.get(style, STYLE_COLORS["normal"])
                draw.text((self.margin_x + run_start * self.char_w, y), text_run, font=self.font, fill=color)

        # Draw blinking solid phosphor block cursor at active write position
        if cursor_on and visible:
            cur_row = len(visible) - 1
            cur_col = min(len(visible[-1]), self.cols - 1)
            cx = self.margin_x + cur_col * self.char_w
            cy = self.margin_y + cur_row * self.line_h + 3
            draw.rectangle((cx, cy, cx + self.char_w - 2, cy + self.line_h - 6), fill=(115, 255, 138))

        text_np = np.asarray(canvas, dtype=np.float32)

        # Two-scale green phosphor bloom (tight crisp glow + wider soft CRT halo)
        small_tight = canvas.resize((WIDTH // 2, HEIGHT // 2), Image.Resampling.BILINEAR)
        small_tight = small_tight.filter(ImageFilter.GaussianBlur(radius=2.5))
        tight_np = np.asarray(small_tight.resize((WIDTH, HEIGHT), Image.Resampling.BILINEAR), dtype=np.float32)

        small_wide = canvas.resize((WIDTH // 4, HEIGHT // 4), Image.Resampling.BILINEAR)
        small_wide = small_wide.filter(ImageFilter.GaussianBlur(radius=5.5))
        wide_np = np.asarray(small_wide.resize((WIDTH, HEIGHT), Image.Resampling.BILINEAR), dtype=np.float32)

        # Preserve both lush P31 emerald green bloom and fiery crimson red fault bloom
        bloom_np = tight_np * 0.58 + wide_np * np.array([0.68, 0.72, 0.24], dtype=np.float32)

        self._last_text_key = key
        self._cached_text_np = text_np
        self._cached_bloom_np = bloom_np
        return text_np, bloom_np

    def _apply_crt_glitch(self, frame: np.ndarray, intensity: float) -> np.ndarray:
        """Apply authentic horizontal CRT sync-tear shear, red chromatic aberration & static."""
        out = frame.copy()

        # Red-channel horizontal chromatic split (classic RGB deflection misalignment)
        chroma_shift = int(round((5 + 11 * intensity) * float(self._rng.choice([-1, 1]))))
        out[:, :, 0] = np.maximum(out[:, :, 0], np.roll(frame[:, :, 1], chroma_shift, axis=1) * (0.55 * intensity))

        num_bands = int(6 + 11 * intensity)
        for _ in range(num_bands):
            y0 = int(self._rng.integers(0, HEIGHT - 40))
            bh = int(self._rng.integers(4, 36))
            shift = int(self._rng.integers(-int(48 * intensity), int(48 * intensity) + 1))
            if shift != 0:
                out[y0 : y0 + bh] = np.roll(out[y0 : y0 + bh], shift, axis=1)
                # Infuse occasional torn bands with crimson phosphor bleed
                if self._rng.random() < 0.55:
                    out[y0 : y0 + bh, :, 0] += out[y0 : y0 + bh, :, 1] * (0.45 * intensity)
                    out[y0 : y0 + bh, :, 1] *= max(0.35, 1.0 - 0.50 * intensity)

        # Subtle crimson-tinted phosphor surge + horizontal red static interference bars
        surge = 1.0 + 0.22 * intensity * float(self._rng.uniform(0.4, 1.0))
        out *= surge
        out[:, :, 0] += 10.0 * intensity

        num_bars = 2 if intensity > 0.7 else 1
        for _ in range(num_bars):
            if self._rng.random() < 0.85:
                sy = int(self._rng.integers(40, HEIGHT - 40))
                sh = int(self._rng.integers(2, 8))
                noise = self._rng.uniform(0, 175 * intensity, size=(sh, WIDTH, 1)).astype(np.float32)
                out[sy : sy + sh] += noise * np.array([1.0, 0.16, 0.12], dtype=np.float32)
        return out

    def render_frame(self, frame_idx: int) -> np.ndarray:
        """Render frame `frame_idx` (sequentially) and return HxWx3 uint8 RGB."""
        t = frame_idx / float(self.fps)
        self._advance_chars(t)
        effects = self._active_effects(t)

        # ------------------------------------------------------------------
        # Phase C: Spliced External Video Clips (hack1.mp4 / hack2.mp4)
        # ------------------------------------------------------------------
        clip_ev = self._active_clip(t)
        if clip_ev is not None:
            if self._active_clip_ev is not clip_ev:
                self._close_active_clip()
                self._active_clip_ev = clip_ev
                self._active_clip_stream = _ClipStream(clip_ev.path, WIDTH, HEIGHT, self.fps)
            assert self._active_clip_stream is not None
            raw_rgb = self._active_clip_stream.read_frame()
            flicker = 0.992 + 0.008 * math.sin(2.0 * math.pi * 12.7 * t)
            frame = raw_rgb.astype(np.float32) * self.clip_scanline_mask * self.clip_vignette_mask * flicker
            return np.clip(frame, 0, 255).astype(np.uint8)
        elif self._active_clip_ev is not None:
            self._close_active_clip()

        # ------------------------------------------------------------------
        # Phase B: XFree86 Root Window (t >= t_xfree86_start)
        # ------------------------------------------------------------------
        if t >= self.tl.t_xfree86_start:
            dt = t - self.tl.t_xfree86_start
            if dt < 0.14:
                # Brief authentic CRT graphics-mode horizontal-sync lock-in
                frame = self.xfree86_frame.astype(np.float32)
                frac = dt / 0.14
                # Quick vertical opening + slight sync jitter settling
                open_half = max(4, int((HEIGHT * 0.5) * (0.25 + 0.75 * (1.0 - (1.0 - frac) ** 3))))
                mask = np.zeros((HEIGHT, 1, 1), dtype=np.float32)
                mask[HEIGHT // 2 - open_half : HEIGHT // 2 + open_half] = 1.0
                if frac < 0.55:
                    shift = int((1.0 - frac / 0.55) * 18 * math.sin(frame_idx * 2.7))
                    frame = np.roll(frame, shift, axis=1)
                # Slight bright sync flash decaying cleanly to 1.0
                flash = 1.0 + 0.18 * (1.0 - frac)
                frame = np.clip(frame * mask * flash, 0, 255).astype(np.uint8)
                return frame
            return self.xfree86_frame

        # ------------------------------------------------------------------
        # Phase A2: Mode-Switch Blank Delay (after pressing Enter on startx)
        # ------------------------------------------------------------------
        blank_ev = next(((ev, p) for ev, p in effects if ev.kind == "mode_switch_blank"), None)
        if blank_ev is not None:
            _, prog = blank_ev
            # Decay existing phosphor persistence quickly into black screen
            self._persistence *= 0.68
            frame = self.crt_bg * 0.35 + self._persistence * 0.6
            if prog < 0.08:
                # Classic CRT vertical beam collapse line when leaving text mode
                collapse_f = 1.0 - prog / 0.08
                line_half = max(1, int(4 * collapse_f))
                y_mid = HEIGHT // 2
                frame[y_mid - line_half : y_mid + line_half, 120 : WIDTH - 120, 0] += 80.0 * collapse_f
                frame[y_mid - line_half : y_mid + line_half, 120 : WIDTH - 120, 1] += 230.0 * collapse_f
                frame[y_mid - line_half : y_mid + line_half, 120 : WIDTH - 120, 2] += 100.0 * collapse_f
            elif 0.88 < prog < 0.94:
                # Subtle CRT mode-clock sync click flicker right before XFree86
                frame += np.array([4.0, 14.0, 6.0], dtype=np.float32)
            frame *= self.scanline_mask * self.vignette_mask
            return np.clip(frame, 0, 255).astype(np.uint8)

        # ------------------------------------------------------------------
        # Phase A1: Green Phosphor CRT Boot & Shell
        # ------------------------------------------------------------------
        # Determine cursor visibility (solid while actively typing/printing, blinking during idle pauses)
        recent_char = (
            self._char_idx > 0
            and (t - self.tl.char_events[self._char_idx - 1].t) < 0.12
        )
        if t < 0.55:
            cursor_on = False
        elif recent_char:
            cursor_on = True
        else:
            cursor_on = (int(t * 2.4) % 2) == 0

        text_np, bloom_np = self._render_text_and_bloom(cursor_on=cursor_on)

        # Update P31 phosphor persistence buffer (afterglow on scrolling & cursor blink)
        phosphor_now = text_np + bloom_np
        self._persistence = np.maximum(phosphor_now, self._persistence * 0.76)

        # Combine CRT dark glass background + live phosphor + faint afterglow
        frame = self.crt_bg + phosphor_now + (self._persistence - phosphor_now) * 0.55

        # CRT Power-On warm-up (first 0.85s)
        power_ev = next(((ev, p) for ev, p in effects if ev.kind == "crt_power_on"), None)
        if power_ev is not None:
            _, prog = power_ev
            if prog < 0.35:
                # Thin horizontal green warmup beam opening vertically
                open_p = prog / 0.35
                half_h = max(2, int((HEIGHT * 0.5) * (open_p ** 2.2)))
                beam = np.zeros((HEIGHT, WIDTH, 3), dtype=np.float32)
                y0 = HEIGHT // 2 - half_h
                y1 = HEIGHT // 2 + half_h
                beam[y0:y1] = frame[y0:y1] * min(1.0, open_p * 1.4)
                # Bright hot center scanline right as tube fires
                glow_strength = (1.0 - open_p) * 1.15
                beam[HEIGHT // 2 - 3 : HEIGHT // 2 + 3, 100 : WIDTH - 100] += (
                    np.array([90.0, 255.0, 120.0], dtype=np.float32) * glow_strength
                )
                frame = beam
            else:
                warm = 0.65 + 0.35 * min(1.0, (prog - 0.35) / 0.50)
                frame *= warm

        # Apply CRT sync glitch if active during fault / carrier-loss / ICE break
        glitch_evs = [(ev, p) for ev, p in effects if ev.kind == "crt_glitch"]
        if glitch_evs:
            max_intensity = max(ev.intensity * (1.0 - 0.4 * p) for ev, p in glitch_evs)
            frame = self._apply_crt_glitch(frame, max_intensity)

        # Scanlines + radial vignette + subtle 60Hz CRT flicker + micro-dither
        flicker = 0.988 + 0.012 * math.sin(2.0 * math.pi * 12.7 * t)
        frame = frame * self.scanline_mask * self.vignette_mask * flicker

        # Tiny phosphor grain so dark gradients encode smoothly without H.264 banding
        grain = self._rng.uniform(-1.5, 1.5, size=(HEIGHT, WIDTH, 1)).astype(np.float32)
        frame += grain

        return np.clip(frame, 0, 255).astype(np.uint8)

    def stream_frames(
        self,
        write_callback: Callable[[bytes], None],
        preview_times: dict[str, float] | None = None,
        preview_out_dir: str | None = None,
    ) -> int:
        """Render every frame in order and send raw RGB24 bytes to write_callback."""
        total_frames = int(math.ceil(self.tl.total_duration * self.fps))
        preview_frame_map: dict[int, str] = {}
        if preview_times and preview_out_dir:
            for name, pt in preview_times.items():
                fidx = max(0, min(total_frames - 1, int(round(pt * self.fps))))
                preview_frame_map[fidx] = f"{preview_out_dir}/{name}.png"

        try:
            for fidx in range(total_frames):
                rgb = self.render_frame(fidx)
                write_callback(rgb.tobytes())
                if fidx in preview_frame_map:
                    Image.fromarray(rgb, mode="RGB").save(preview_frame_map[fidx])
        finally:
            self._close_active_clip()
        return total_frames
