"""FullHD (1920x1080 @ 60fps) green-phosphor CRT & XFree86 root window renderer.

Renders the deterministic Timeline from timeline.py into RGB24 frames using
Pillow (for crisp bitmap-aligned VGA typography & bloom blur) and NumPy
(for P31 phosphor persistence, scanlines, vignette, CRT glitches, and the
authentic XFree86 root_weave + XC_X_cursor).
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Callable, List, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

from audio_synth import extract_clip_envelope
from timeline import CharEvent, ClipEvent, EffectEvent, Timeline

WIDTH = 1920
HEIGHT = 1080
FPS = 60

DEFAULT_FONT_PATH = "/usr/share/fonts/TTF/BigBlueTerm437NerdFontMono-Regular.ttf"

# Tri-tone 1984 CRT Phosphor palette:
# P31 Emerald Green (host OS) + Crimson Red (ICE faults) + Hot Amber / Phosphor-White (attacker ROM payload)
STYLE_COLORS = {
    "dim": (24, 155, 52),
    "normal": (52, 230, 88),
    "prompt": (84, 245, 114),
    "user": (128, 255, 150),
    "bright": (118, 255, 140),
    "banner": (122, 255, 144),
    "amber_dim": (195, 128, 24),
    "amber": (255, 188, 52),
    "amber_bright": (255, 226, 120),
    "white_hot": (242, 255, 238),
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
        self.xfree86_frame = self._build_xfree86_root_window()

        # Precompute 60fps audio RMS envelopes for hack1 / hack2 so visuals lock to exact sound peaks
        self._clip_envelopes: dict[str, np.ndarray] = {
            ev.name: extract_clip_envelope(ev, fps=self.fps) for ev in self.tl.clip_events
        }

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

    def _clip_energy(self, clip_ev: ClipEvent, rel_t: float) -> float:
        env = self._clip_envelopes.get(clip_ev.name)
        if env is None or len(env) == 0:
            return 0.6
        fi = max(0, min(len(env) - 1, int(round(rel_t * self.fps))))
        return float(env[fi])

    def _put_text(self, draw: ImageDraw.ImageDraw, col: int, row: int, text: str, style: str = "normal") -> None:
        if row < 0 or row >= self.visible_rows:
            return
        max_len = self.cols - col
        if max_len <= 0:
            return
        draw.text(
            (self.margin_x + col * self.char_w, self.margin_y + row * self.line_h),
            text[:max_len],
            font=self.font,
            fill=STYLE_COLORS.get(style, STYLE_COLORS["normal"]),
        )

    def _fill_cells(self, draw: ImageDraw.ImageDraw, col: int, row: int, w_cols: int, h_rows: int, rgb: Tuple[int, int, int]) -> None:
        x0 = self.margin_x + col * self.char_w - 4
        y0 = self.margin_y + row * self.line_h - 2
        x1 = self.margin_x + (col + w_cols) * self.char_w + 4
        y1 = self.margin_y + (row + h_rows) * self.line_h + 2
        draw.rectangle((x0, y0, x1, y1), fill=rgb)

    def _bloom_canvas(self, canvas: Image.Image) -> Tuple[np.ndarray, np.ndarray]:
        text_np = np.asarray(canvas, dtype=np.float32)
        small_tight = canvas.resize((WIDTH // 2, HEIGHT // 2), Image.Resampling.BILINEAR)
        small_tight = small_tight.filter(ImageFilter.GaussianBlur(radius=2.5))
        tight_np = np.asarray(small_tight.resize((WIDTH, HEIGHT), Image.Resampling.BILINEAR), dtype=np.float32)
        small_wide = canvas.resize((WIDTH // 4, HEIGHT // 4), Image.Resampling.BILINEAR)
        small_wide = small_wide.filter(ImageFilter.GaussianBlur(radius=5.5))
        wide_np = np.asarray(small_wide.resize((WIDTH, HEIGHT), Image.Resampling.BILINEAR), dtype=np.float32)
        bloom_np = tight_np * 0.60 + wide_np * np.array([0.74, 0.72, 0.30], dtype=np.float32)
        return text_np, bloom_np

    def _render_hack1_frame(self, t: float, rel_t: float, dur: float, energy: float, frame_idx: int) -> np.ndarray:
        """0.81s scripted CRT gene-lock fault burst tearing over the live green BIOS screen."""
        prog = rel_t / max(dur, 1e-6)
        canvas = Image.new("RGB", (WIDTH, HEIGHT), (0, 0, 0))
        draw = ImageDraw.Draw(canvas)

        # Draw existing pre-hack1 BIOS rows underneath, with glitchy corruption on high audio peaks
        total_lines = len(self._lines)
        start_row = max(0, total_lines - self.visible_rows)
        visible = self._lines[start_row:]
        glitch_chars = "#%@!?/\\*01AF9E"
        for vis_r, row_chars in enumerate(visible):
            line_str = "".join(ch for ch, _ in row_chars)
            if energy > 0.45 and self._rng.random() < 0.38 * energy:
                chars = list(line_str)
                for _ in range(min(6, max(1, len(chars) // 8))):
                    if chars:
                        idx = int(self._rng.integers(0, len(chars)))
                        chars[idx] = glitch_chars[int(self._rng.integers(0, len(glitch_chars)))]
                line_str = "".join(chars)
                st = "error_dim" if self._rng.random() < 0.45 else "dim"
            else:
                st = "normal"
            self._put_text(draw, 0, vis_r, line_str, st)

        # Center crimson/amber ANSI hardware-fault interrupt modal (0.10..0.72s)
        if 0.10 <= prog <= 0.88:
            bx, by, bw, bh = 11, 10, 58, 7
            self._fill_cells(draw, bx, by, bw, bh, (18, 4, 4))
            border_st = "error" if (frame_idx // 2) % 2 == 0 else "alert"
            self._put_text(draw, bx, by, "+" + "=" * (bw - 2) + "+", border_st)
            for rr in range(by + 1, by + bh - 1):
                self._put_text(draw, bx, rr, "|", border_st)
                self._put_text(draw, bx + bw - 1, rr, "|", border_st)
            self._put_text(draw, bx, by + bh - 1, "+" + "=" * (bw - 2) + "+", border_st)

            # Inverted crimson header flash
            if (frame_idx // 3) % 2 == 0:
                self._fill_cells(draw, bx + 2, by + 1, bw - 4, 1, (185, 22, 18))
                self._put_text(draw, bx + 3, by + 1, "!! GENE-LOCK PARITY FAULT // 0x004F:0x9A12 !!", "white_hot")
            else:
                self._put_text(draw, bx + 3, by + 1, "!! GENE-LOCK PARITY FAULT // 0x004F:0x9A12 !!", "error")

            self._put_text(draw, bx + 3, by + 2, "-" * (bw - 6), "error_dim")
            self._put_text(draw, bx + 3, by + 3, ">> FOREIGN ROM SHADOW INJECTION ON PORT0 <<", "amber")

            # Rapid live corrupted opcode burst synced to frame_idx
            rng_local = np.random.default_rng(7001 + frame_idx * 17)
            hx = " ".join(f"{int(v):02X}" for v in rng_local.integers(0, 256, size=12))
            self._put_text(draw, bx + 3, by + 4, f"004F:9A12  {hx}", "amber_bright" if energy > 0.7 else "amber_dim")
            self._put_text(draw, bx + 3, by + 5, "IRQ 0x0E :: HANDING OFF TO MANTICORE-IV IDS...", "error")

        text_np, bloom_np = self._bloom_canvas(canvas)
        phosphor_now = text_np + bloom_np
        self._persistence = np.maximum(phosphor_now, self._persistence * 0.72)
        frame = self.crt_bg + phosphor_now + (self._persistence - phosphor_now) * 0.45

        # Audio-driven CRT horizontal sync tear + red chromatic split
        glitch_strength = min(1.35, 0.45 + 0.95 * energy)
        frame = self._apply_crt_glitch(frame, glitch_strength)

        # Brief sync snap near end of hack1 as CRT recovers back to green BIOS
        if prog > 0.88:
            snap = (prog - 0.88) / 0.12
            frame *= 1.0 - 0.55 * math.sin(snap * math.pi)

        flicker = 0.985 + 0.015 * math.sin(2.0 * math.pi * 17.3 * t)
        frame = frame * self.scanline_mask * self.vignette_mask * flicker
        return np.clip(frame, 0, 255).astype(np.uint8)

    def _render_hack2_frame(self, t: float, rel_t: float, dur: float, energy: float, frame_idx: int) -> np.ndarray:
        """5.00s scripted 5-beat tri-tone 1984 CRT exploit climax locked to spliced hack2 audio."""
        prog = rel_t / max(dur, 1e-6)
        rf = int(round(rel_t * self.fps))

        # Beat 5 (4.72..5.00s): White-hot phosphor surge -> CRT vertical beam collapse -> clean dark cut
        if rel_t >= dur - 0.28:
            tail_p = (rel_t - (dur - 0.28)) / 0.28
            if tail_p < 0.38:
                # Blinding peak flash over violently torn screen
                base = self._render_hack2_hud_layer(rel_t, dur, energy, rf, overdrive=True)
                flash = 1.0 + 1.35 * (tail_p / 0.38) * max(0.6, energy)
                base = self._apply_crt_glitch(base * flash, 1.35)
                base[:, :, 0] += 36.0 * (tail_p / 0.38)
                base[:, :, 1] += 48.0 * (tail_p / 0.38)
                base[:, :, 2] += 22.0 * (tail_p / 0.38)
                frame = base * self.scanline_mask * self.vignette_mask
                return np.clip(frame, 0, 255).astype(np.uint8)
            elif tail_p < 0.82:
                # Violent CRT vertical beam collapse snapping to a thin blazing line
                cp = (tail_p - 0.38) / 0.44
                half_h = max(1, int((HEIGHT * 0.48) * ((1.0 - cp) ** 2.6)))
                frame = self.crt_bg * 0.35
                y_mid = HEIGHT // 2
                y0 = max(0, y_mid - half_h)
                y1 = min(HEIGHT, y_mid + half_h)
                # Compressed blazing phosphor strip
                band_bright = 1.0 + 1.2 * cp
                frame[y0:y1, 90 : WIDTH - 90, 0] += 135.0 * (1.0 - 0.4 * cp) * band_bright
                frame[y0:y1, 90 : WIDTH - 90, 1] += 230.0 * band_bright
                frame[y0:y1, 90 : WIDTH - 90, 2] += 110.0 * (1.0 - 0.3 * cp) * band_bright
                # Hot center core scanline
                frame[y_mid - 2 : y_mid + 2, 110 : WIDTH - 110] = np.array([255.0, 255.0, 240.0], dtype=np.float32)
                frame *= self.scanline_mask * self.vignette_mask
                return np.clip(frame, 0, 255).astype(np.uint8)
            else:
                # Clean dark P31 glass reset right before SYSTEM TAKEOVER SUCCESSFUL
                self._persistence *= 0.45
                frame = self.crt_bg * 0.65 + self._persistence * 0.25
                frame *= self.scanline_mask * self.vignette_mask
                return np.clip(frame, 0, 255).astype(np.uint8)

        frame = self._render_hack2_hud_layer(rel_t, dur, energy, rf, overdrive=(rel_t >= 3.70))

        # Audio-reactive CRT glitch intensity scaled per beat
        if 1.45 <= rel_t < 2.62:
            # Beat 2: First big audio peak (1.6-2.5s) -> heavy parity-trap shatter tearing
            g = 0.55 + 0.85 * energy
            frame = self._apply_crt_glitch(frame, g)
        elif rel_t >= 3.70:
            # Beat 4: Accelerating 8.7s surge -> escalating shear + phosphor overdrive
            surge_p = min(1.0, (rel_t - 3.70) / 1.02)
            g = 0.35 + 0.80 * energy + 0.35 * surge_p
            frame = self._apply_crt_glitch(frame, g)
        elif energy > 0.48:
            # Beat 1 & 3: crisp subtle sync jitters on transients
            frame = self._apply_crt_glitch(frame, 0.22 + 0.45 * energy)

        flicker = 0.986 + 0.014 * math.sin(2.0 * math.pi * 15.1 * t)
        frame = frame * self.scanline_mask * self.vignette_mask * flicker
        grain = self._rng.uniform(-1.5, 1.5, size=(HEIGHT, WIDTH, 1)).astype(np.float32)
        return np.clip(frame + grain, 0, 255).astype(np.uint8)

    def _render_hack2_hud_layer(
        self,
        rel_t: float,
        dur: float,
        energy: float,
        rf: int,
        overdrive: bool = False,
    ) -> np.ndarray:
        """Draw the 80x28 tri-tone ANSI Exploit HUD for Beats 1-4 of Hack 2."""
        canvas = Image.new("RGB", (WIDTH, HEIGHT), (0, 0, 0))
        draw = ImageDraw.Draw(canvas)

        # Compute live ICE integrity (100% -> 64% in Beat 1, 64% -> 22% in Beat 2, 22% -> 0% in Beat 3-4)
        if rel_t < 1.45:
            ice_pct = int(round(94 - 30 * (rel_t / 1.45)))
        elif rel_t < 2.60:
            ice_pct = int(round(64 - 42 * ((rel_t - 1.45) / 1.15)))
        elif rel_t < 3.75:
            ice_pct = int(round(22 - 22 * ((rel_t - 2.60) / 1.15)))
        else:
            ice_pct = 0

        # ----- Top HUD Banner (rows 0..1) -----
        if rel_t < 2.60:
            self._fill_cells(draw, 0, 0, 80, 1, (145, 18, 16) if (rf // 4) % 2 == 0 else (95, 12, 12))
            self._put_text(draw, 1, 0, "FAULT HANDLER // VILLA STRAYLIGHT NODE04 -- MANTICORE-IV BREACH IN PROGRESS", "white_hot")
        else:
            self._fill_cells(draw, 0, 0, 80, 1, (160, 96, 12) if (rf // 4) % 2 == 0 else (110, 66, 8))
            self._put_text(draw, 1, 0, "TYRELL ROM-SHADOW INJECTOR // NEXUS-9.6 -- OVERRIDING TA-BIOS BOOT VECTOR", "white_hot")
        self._put_text(draw, 0, 1, "=" * 80, "error" if rel_t < 2.60 else "amber")

        # ----- Left Pane (cols 0..45, rows 3..18): Live Scrolling Bus Hex / Opcode Dump -----
        self._put_text(draw, 0, 2, "+--[ BUS 0x004F MEMORY SHADOW DUMP ]---------+", "amber" if rel_t >= 2.60 else "normal")
        scroll_step = rf // (1 if overdrive else 2)
        for row_i in range(15):
            r = 3 + row_i
            addr = 0x9A00 + ((scroll_step + row_i) * 8) % 0x05F8
            lrng = np.random.default_rng(19840 + scroll_step + row_i)
            bvals = lrng.integers(0, 256, size=8)
            hex_part = " ".join(f"{int(v):02X}" for v in bvals)
            ascii_part = "".join(chr(int(v)) if 33 <= int(v) <= 126 else "." for v in bvals)
            line = f"| 004F:{addr:04X} {hex_part} {ascii_part} |"
            is_injected = ((row_i + scroll_step) % (2 if overdrive else 4)) == 0
            if rel_t >= 3.70 and is_injected:
                st = "white_hot" if energy > 0.72 else "amber_bright"
            elif 1.45 <= rel_t < 2.60 and (row_i % 3 == 0):
                st = "error" if energy > 0.65 else "alert"
            elif is_injected:
                st = "amber"
            else:
                st = "dim"
            self._put_text(draw, 0, r, line, st)
        self._put_text(draw, 0, 18, "+" + "-" * 44 + "+", "amber_dim" if rel_t >= 2.60 else "dim")

        # ----- Right Pane (cols 47..79, rows 2..18): Manticore-IV ICE & Hijack Telemetry -----
        rx = 47
        rw = 33
        box_st = "error" if ice_pct > 25 else "amber"
        self._put_text(draw, rx, 2, "+--[ ICE & BUS TELEMETRY ]------+", box_st)
        for rr in range(3, 18):
            self._put_text(draw, rx, rr, "|", box_st)
            self._put_text(draw, rx + rw - 1, rr, "|", box_st)
        self._put_text(draw, rx, 18, "+" + "-" * (rw - 2) + "+", box_st)

        # ICE integrity meter
        self._put_text(draw, rx + 2, 3, "MANTICORE-IV ICE INTEGRITY:", "alert" if ice_pct > 0 else "amber_bright")
        filled = int(round((ice_pct / 100.0) * 20))
        bar = "[" + "#" * filled + "." * (20 - filled) + f"] {ice_pct:02d}%"
        bar_st = "error" if ice_pct > 30 else ("amber" if ice_pct > 0 else "white_hot")
        self._put_text(draw, rx + 2, 4, bar, bar_st)

        if ice_pct == 0:
            if (rf // 3) % 2 == 0:
                self._fill_cells(draw, rx + 2, 5, 29, 1, (165, 95, 10))
                self._put_text(draw, rx + 4, 5, ">> ICE STATUS: TERMINATED <<", "white_hot")
            else:
                self._put_text(draw, rx + 4, 5, ">> ICE STATUS: TERMINATED <<", "amber_bright")
        elif rel_t >= 1.45:
            self._put_text(draw, rx + 2, 5, "STATE: PARITY-TRAP COLLAPSING", "error")
        else:
            self._put_text(draw, rx + 2, 5, "STATE: BLACK-ICE DEFENSIVE", "normal")

        self._put_text(draw, rx + 2, 6, "-" * 29, "dim")

        # Cryptographic Key-Block Lock-in (8 x 4-hex blocks)
        self._put_text(draw, rx + 2, 7, "GENE-LOCK KEY DECRYPTION:", "amber")
        target_keys = ["9F4A", "E20C", "7B11", "004F", "9A12", "5459", "524C", "9600"]
        locked_n = 0 if rel_t < 1.2 else min(8, int((rel_t - 1.2) / 0.34))
        krng = np.random.default_rng(5000 + rf * 31)
        row_k1 = []
        row_k2 = []
        for ki in range(8):
            blk = target_keys[ki] if ki < locked_n else f"{int(krng.integers(0, 65536)):04X}"
            if ki < 4:
                row_k1.append(f"[{blk}]")
            else:
                row_k2.append(f"[{blk}]")
        self._put_text(draw, rx + 2, 8, " ".join(row_k1), "amber_bright" if locked_n >= 4 else "amber_dim")
        self._put_text(draw, rx + 2, 9, " ".join(row_k2), "white_hot" if locked_n >= 8 else "amber_dim")

        self._put_text(draw, rx + 2, 10, "-" * 29, "dim")

        # Subsystem hijack checklist
        checks = [
            ("PARITY-TRAP", 1.55, "SHATTERED", "ACTIVE"),
            ("GENE-LOCK  ", 2.65, "BYPASSED ", "LOCKED"),
            ("BUS ARBIT. ", 3.10, "HIJACKED ", "HOST  "),
            ("DEADMAN SW.", 3.50, "SEVERED  ", "ARMED "),
            ("BOOT VECTOR", 3.95, "TYRELL9.6", "TA-419"),
        ]
        for ci, (label, flip_t, done_tag, pre_tag) in enumerate(checks):
            rr = 11 + ci
            flipped = rel_t >= flip_t
            self._put_text(draw, rx + 2, rr, f"{label} .... ", "normal" if not flipped else "amber_dim")
            self._put_text(
                draw,
                rx + 18,
                rr,
                f"[{done_tag}]" if flipped else f"[{pre_tag}]",
                ("white_hot" if overdrive else "amber_bright") if flipped else "error_dim",
            )

        # Bottom telemetry gauge inside right pane
        sig_db = int(round(12 + 86 * energy))
        self._put_text(draw, rx + 2, 17, f"ROM UPLINK PWR: +{sig_db:02d} dB [SYNC]", "bright" if rel_t >= 3.2 else "amber")

        # ----- Bottom Exploit Console Log (rows 20..27) -----
        self._put_text(draw, 0, 19, "+--[ EXPLOIT PAYLOAD STREAM :: NEXUS-9.6 ]-------------------------------------+", "amber")
        log_timeline = [
            (0.00, "> [0x004F] FAULT HANDLER INTERCEPTED -- MOUNTING EXTERNAL ROM SHADOW", "amber"),
            (0.45, "> INJECTING SYNTHETIC HANDSHAKE FRAME (OUI: TYRELL-CORP-LA)", "amber"),
            (0.95, "! [MANTICORE-IV] WARNING: BLACK-ICE VOLTAGE SPIKE ON PORT0", "error"),
            (1.48, "> FIRING COUNTER-PHASE PARITY OVERFLOW AT 0x004F:0x9A12 ...", "amber_bright"),
            (1.75, "!! CRITICAL: MANTICORE PARITY-TRAP SHATTERED -- RING BUFFER FLOODED !!", "error"),
            (2.25, "> EXTRACTING 256-BIT OPTICAL-CORE PAGE KEYS FROM SHADOW CACHE", "amber"),
            (2.70, "> GENE-LOCK VERIFIER BYPASSED :: ROOT PRIVILEGE ESCALATED [UID=0]", "amber_bright"),
            (3.15, "> SEVERING TESSIER-ASHPOOL DEADMAN QUARANTINE [0000:0000..001E]", "amber"),
            (3.60, "> FLUSHING MANTICORE-IV SHARDS -- ZEROING WATCHDOG TIMERS", "amber_bright"),
            (3.95, "> WRITING TYRELL OS v9.6 KERNEL IMAGE -> BOOT VECTOR 0x0000:0000", "white_hot"),
            (4.30, "> EXEC: MOV CR0, 0x80000011 ; JMP FAR 0xF000:0xFFF0 // MORE HUMAN THAN HUMAN", "white_hot"),
        ]
        shown_logs = [item for item in log_timeline if rel_t >= item[0]][-7:]
        for li, (_, msg, st) in enumerate(shown_logs):
            self._put_text(draw, 1, 20 + li, msg, st)
        self._put_text(draw, 0, 27, "+" + "-" * 78 + "+", "amber_dim")

        # Beat 2 (1.55..2.45s): Bold flashing collision banner during the big first audio peak
        if 1.55 <= rel_t <= 2.45 and (rf // 3) % 2 == 0:
            self._fill_cells(draw, 7, 9, 66, 3, (82, 10, 10))
            self._put_text(draw, 7, 9, "+" + "=" * 64 + "+", "error")
            self._put_text(draw, 10, 10, "!! BLACK-ICE PARITY-TRAP SHATTERED :: BUS 0x004F BREACHED !!", "white_hot")
            self._put_text(draw, 7, 11, "+" + "=" * 64 + "+", "error")

        # Beat 4 (4.10..4.72s): Flashing takeover banner on the 8.7s audio surge
        if 4.10 <= rel_t < 4.72 and (rf // 2) % 2 == 0:
            self._fill_cells(draw, 12, 12, 56, 3, (68, 32, 4))
            self._put_text(draw, 12, 12, "+" + "=" * 54 + "+", "amber_bright")
            self._put_text(draw, 15, 13, ">> COMMITTING TYRELL BOOT VECTOR // HOLD SYNC <<", "white_hot")
            self._put_text(draw, 12, 14, "+" + "=" * 54 + "+", "amber_bright")

        text_np, bloom_np = self._bloom_canvas(canvas)
        phosphor_now = text_np + bloom_np * (1.28 if overdrive else 1.05)
        self._persistence = np.maximum(phosphor_now, self._persistence * 0.72)
        return self.crt_bg + phosphor_now + (self._persistence - phosphor_now) * 0.45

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
        # Phase C: Scripted Tri-Tone CRT Breach Sequences (synced to hack1 / hack2 audio)
        # ------------------------------------------------------------------
        clip_ev = self._active_clip(t)
        if clip_ev is not None:
            rel_t = max(0.0, t - clip_ev.t)
            energy = self._clip_energy(clip_ev, rel_t)
            if clip_ev.name == "hack1":
                return self._render_hack1_frame(t, rel_t, clip_ev.duration, energy, frame_idx)
            return self._render_hack2_frame(t, rel_t, clip_ev.duration, energy, frame_idx)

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

        for fidx in range(total_frames):
            rgb = self.render_frame(fidx)
            write_callback(rgb.tobytes())
            if fidx in preview_frame_map:
                Image.fromarray(rgb, mode="RGB").save(preview_frame_map[fidx])
        return total_frames
