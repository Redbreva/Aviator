"""
Function Key Label Strip for Acornsoft AVIATOR (1983 BBC Model B Edition).
Emulates the BBC Micro red function key template strip with full mouse clickability.
"""

from __future__ import annotations
from typing import Dict, List, Optional, Tuple
import pygame


class FunctionKeyStrip:
    STRIP_HEIGHT = 64
    NUM_BUTTONS = 12

    def __init__(self) -> None:
        self.f_key_font: Optional[pygame.font.Font] = None
        self.label_font: Optional[pygame.font.Font] = None
        self._cache: Dict[Tuple[str, Tuple[int, int, int]], pygame.Surface] = {}
        self._init_fonts()

    def _init_fonts(self) -> None:
        if not pygame.font.get_init():
            try:
                pygame.font.init()
            except Exception:
                return
        sysfonts = ["menlo", "monaco", "sfnsmono", "consolas", "courier", "dejavusansmono", "monospace"]
        try:
            self.f_key_font = pygame.font.SysFont(sysfonts, 12, bold=True)
            self.label_font = pygame.font.SysFont(sysfonts, 11, bold=False)
        except Exception:
            try:
                self.f_key_font = pygame.font.Font(None, 16)
                self.label_font = pygame.font.Font(None, 15)
            except Exception:
                self.f_key_font = None
                self.label_font = None

    def _render_text(self, text: str, font: Optional[pygame.font.Font], color: Tuple[int, int, int]) -> Optional[pygame.Surface]:
        if font is None or not text:
            return None
        key = (text, color)
        surf = self._cache.get(key)
        if surf is None:
            try:
                surf = font.render(text, True, color)
                self._cache[key] = surf
            except Exception:
                return None
        return surf

    def get_button_specs(
        self,
        view_name: str,
        engine_running: bool,
        gear_down: bool,
        flaps_down: bool,
        brakes_on: bool,
        joystick_active: bool,
        authentic_fps: bool,
        hires_mode: bool,
        phosphor_mode: str = "CLASSIC",
    ) -> List[Tuple[str, str, List[str]]]:
        eng_lbl = "RUN" if engine_running else "OFF"
        gear_lbl = "DOWN" if gear_down else "UP"
        flaps_lbl = "DOWN" if flaps_down else "UP"
        brakes_lbl = "ON" if brakes_on else "OFF"
        ctrl_lbl = "JOY" if joystick_active else "KEYS"
        fps_lbl = "12.5 FPS" if authentic_fps else "60 FPS"
        if hires_mode:
            gfx_lbl = "Hi-Res"
        elif phosphor_mode == "GREEN":
            gfx_lbl = "BBC Green"
        elif phosphor_mode == "AMBER":
            gfx_lbl = "BBC Amber"
        else:
            gfx_lbl = "BBC Mode"

        return [
            ("F1",  "TAB", ["View", view_name]),
            ("F2",  "E",   ["Engine", eng_lbl]),
            ("F3",  "U",   ["Gear", gear_lbl]),
            ("F4",  "F",   ["Flaps", flaps_lbl]),
            ("F5",  "B",   ["Brakes", brakes_lbl]),
            ("F6",  "RET", ["Fire Guns", ".303 Cal"]),
            ("F7",  "J",   ["Controls", ctrl_lbl]),
            ("F8",  "T",   ["The Theme", "Defense"]),
            ("F9",  "P",   ["Pause", "Flight"]),
            ("F10", "R",   ["Restart", "Mission"]),
            ("F11", "",    ["Timing", fps_lbl]),
            ("F12", "",    ["Display", gfx_lbl]),
        ]

    def get_button_at(self, x: float, y: float, rect: pygame.Rect) -> Optional[int]:
        if not rect.collidepoint(x, y):
            return None
        rel_x = x - rect.x
        btn_w = rect.width / self.NUM_BUTTONS
        idx = int(rel_x // btn_w)
        if 0 <= idx < self.NUM_BUTTONS:
            return idx
        return None

    def render(
        self,
        surface: pygame.Surface,
        rect: pygame.Rect,
        view_name: str,
        engine_running: bool,
        gear_down: bool,
        flaps_down: bool,
        brakes_on: bool,
        joystick_active: bool,
        authentic_fps: bool,
        hires_mode: bool,
        hover_idx: Optional[int] = None,
        phosphor_mode: str = "CLASSIC",
    ) -> None:
        pygame.draw.rect(surface, (16, 17, 22), rect)
        pygame.draw.line(surface, (70, 75, 95), (rect.x, rect.y), (rect.right, rect.y), 1)

        specs = self.get_button_specs(
            view_name,
            engine_running,
            gear_down,
            flaps_down,
            brakes_on,
            joystick_active,
            authentic_fps,
            hires_mode,
            phosphor_mode,
        )
        btn_w = rect.width / self.NUM_BUTTONS

        for i, (f_k, n_k, lines) in enumerate(specs):
            bx = int(rect.x + i * btn_w)
            bw = int(rect.x + (i + 1) * btn_w) - bx
            btn_r = pygame.Rect(bx + 1, rect.y + 3, bw - 2, rect.height - 6)

            is_hover = (i == hover_idx)

            if is_hover:
                bg_col = (28, 30, 42)
                border_col = (130, 140, 170)
            else:
                bg_col = (21, 22, 29)
                border_col = (46, 49, 62)

            pygame.draw.rect(surface, bg_col, btn_r, border_radius=3)
            pygame.draw.rect(surface, border_col, btn_r, width=1, border_radius=3)

            # Red BBC Function Key label
            f_col = (215, 75, 75) if f_k.startswith("F") else (110, 130, 170)
            f_surf = self._render_text(f_k, self.f_key_font, f_col)
            if f_surf:
                surface.blit(f_surf, (btn_r.x + 5, btn_r.y + 4))

            # Alternate shortcut key (TAB, E, U, etc.)
            if n_k:
                sep_surf = self._render_text("/", self.f_key_font, (80, 85, 105))
                n_col = (230, 230, 240)
                n_surf = self._render_text(n_k, self.f_key_font, n_col)
                if sep_surf and f_surf:
                    surface.blit(sep_surf, (btn_r.x + 5 + f_surf.get_width() + 2, btn_r.y + 4))
                if n_surf and sep_surf and f_surf:
                    surface.blit(n_surf, (btn_r.x + 5 + f_surf.get_width() + sep_surf.get_width() + 4, btn_r.y + 4))

            # Action labels
            line_y = btn_r.y + 24
            for line in lines:
                l_col = (195, 200, 215)
                # Highlights for active states
                if line in ("RUN", "DOWN", "ON", "JOY", "Hi-Res"):
                    l_col = (110, 220, 120)
                elif line in ("OFF", "UP", "KEYS", "BBC Mode"):
                    l_col = (175, 180, 195)
                elif line == ".303 Cal":
                    l_col = (245, 190, 80)
                l_surf = self._render_text(line, self.label_font, l_col)
                if l_surf:
                    surface.blit(l_surf, (btn_r.x + 5, line_y))
                    line_y += 14
