"""
Main Game Controller for Acornsoft AVIATOR (Model B Edition).

Handles window lifecycle, authentic BBC keyboard mappings, Xbox & PlayStation
Bluetooth controller input, 6DOF flight physics, sound effects, and dual graphics modes.
"""

from __future__ import annotations
import json
import math
import os
import sys
from typing import Dict, List, Optional, Tuple
import pygame

from .flight import FlightModel
from .renderer import AviatorRenderer
from .sound import AviatorSoundSystem
from .controller import AviatorControllerManager, ControllerState
from .key_strip import FunctionKeyStrip
from .font import BbcFont


class AviatorGame:
    """Top-level game controller for Acornsoft Aviator (Model B)."""

    DEFAULT_WIDTH = 1024
    DEFAULT_CANVAS_HEIGHT = 768
    STRIP_HEIGHT = FunctionKeyStrip.STRIP_HEIGHT
    DEFAULT_HEIGHT = DEFAULT_CANVAS_HEIGHT + STRIP_HEIGHT

    def __init__(self, base_dir: str) -> None:
        pygame.init()
        pygame.display.set_caption("Acornsoft AVIATOR (1983 BBC Model B - Spitfire Mk II)")

        self.base_dir = os.path.abspath(base_dir)
        self.project_root = os.path.dirname(self.base_dir)
        self.saves_dir = os.path.join(self.project_root, "SAVES")
        os.makedirs(self.saves_dir, exist_ok=True)
        self.records_file = os.path.join(self.saves_dir, "aviator_records.json")

        # Window & Display
        self.window = pygame.display.set_mode((self.DEFAULT_WIDTH, self.DEFAULT_HEIGHT), pygame.RESIZABLE)
        self.clock = pygame.time.Clock()
        self.font = BbcFont()

        # Subsystems
        self.flight = FlightModel()
        self.renderer = AviatorRenderer(hires_mode=False, scanlines=True)
        self.sound = AviatorSoundSystem(enabled=True)
        self.controller = AviatorControllerManager()
        self.key_strip = FunctionKeyStrip()
        self.strip_surf = pygame.Surface((self.DEFAULT_WIDTH, self.STRIP_HEIGHT), depth=32)
        self.last_viewport_rect: Tuple[int, int, int, int] = (0, 0, self.DEFAULT_WIDTH, self.DEFAULT_HEIGHT)

        # Function Key Strip interaction
        self.show_key_strip: bool = True
        self.hover_strip_btn: Optional[int] = None

        # Game state: Start directly in cockpit in flight mode (authentic BBC Model B behavior)
        self.game_state: str = "FLIGHT"
        self.paused: bool = False
        self.authentic_fps: bool = False  # False = 60 FPS, True = 12.5 FPS (2MHz 6502)

        # High Scores & Records
        self.high_score: int = 0
        self.best_pilot: str = "FLT LT CRAMMOND"
        self._load_records()
        self.flight.high_score = self.high_score
        self.show_message("ACORNSOFT AVIATOR - READY FOR TAKEOFF", 3.0)

        # Timing
        self.running: bool = True
        self.frame_count: int = 0

    def show_message(self, text: str, duration: float = 2.5) -> None:
        """Display temporary on-screen message banner."""
        self.flight.show_score_banner(text, int(duration * 60))

    def _load_records(self) -> None:
        """Load persistent pilot records from SAVES/aviator_records.json."""
        if not os.path.exists(self.records_file):
            self._save_records()
            return
        try:
            with open(self.records_file, "r") as f:
                data = json.load(f)
                self.high_score = data.get("high_score", 0)
                self.best_pilot = data.get("best_pilot", "FLT LT CRAMMOND")
        except Exception:
            pass

    def _save_records(self) -> None:
        """Persist pilot records to disk."""
        data = {
            "high_score": self.high_score,
            "best_pilot": self.best_pilot,
            "game": "Acornsoft Aviator (1983 BBC Model B)",
            "aircraft": "Supermarine Spitfire Mk II",
            "engine": "Rolls-Royce Merlin XII",
        }
        try:
            with open(self.records_file, "w") as f:
                json.dump(data, f, indent=2)
        except Exception:
            pass

    def restart_flight(self) -> None:
        """Reset flight state and aircraft position to Runway 36 heading North."""
        self.flight.reset()
        self.sound.stop_engine()
        self.paused = False
        self.game_state = "FLIGHT"
        self.show_message("RUNWAY 36 - ENGINE OFF - BRAKES ON", 2.5)

    # -------------------------------------------------------------------------
    # Input Handling & Events
    # -------------------------------------------------------------------------
    def handle_events(self) -> None:
        """Process keyboard, mouse clicks, and controller hotplugging."""
        ctrl_state = self.controller.poll()

        for event in pygame.event.get():
            if event.type == pygame.QUIT:
                self.running = False
                return

            hotplug_msg = self.controller.handle_joy_hotplug(event)
            if hotplug_msg:
                self.show_message(hotplug_msg, 3.0)
                self.sound.play_score_chime()

            elif event.type == pygame.VIDEORESIZE:
                self.window = pygame.display.set_mode((event.w, event.h), pygame.RESIZABLE)

            elif event.type == pygame.MOUSEMOTION:
                self._handle_mouse_motion(event.pos)

            elif event.type == pygame.MOUSEBUTTONDOWN:
                if event.button == 1:
                    self._handle_mouse_click(event.pos)

            elif event.type == pygame.KEYDOWN:
                self._handle_keydown(event)

        if self.game_state == "FLIGHT" and not self.paused:
            self._apply_controller_inputs(ctrl_state)

    def _window_to_strip_coords(self, pos: Tuple[int, int]) -> Optional[Tuple[float, float]]:
        dx, dy, dw, dh = self.last_viewport_rect
        if dw <= 0 or dh <= 0:
            return None
        total_h = self.renderer.HI_H + self.STRIP_HEIGHT
        rx = (pos[0] - dx) * (self.renderer.HI_W / dw)
        ry = (pos[1] - dy) * (total_h / dh)
        return rx, ry - self.renderer.HI_H

    def _handle_mouse_motion(self, pos: Tuple[int, int]) -> None:
        """Update hover state on Function Key Strip."""
        if not self.show_key_strip:
            self.hover_strip_btn = None
            return
        coords = self._window_to_strip_coords(pos)
        if coords is None:
            self.hover_strip_btn = None
            return
        sx, sy = coords
        rect = pygame.Rect(0, 0, self.DEFAULT_WIDTH, self.STRIP_HEIGHT)
        self.hover_strip_btn = self.key_strip.get_button_at(sx, sy, rect)

    def _handle_mouse_click(self, pos: Tuple[int, int]) -> None:
        """Handle clicks on Function Key Strip buttons."""
        if not self.show_key_strip:
            return
        coords = self._window_to_strip_coords(pos)
        if coords is None:
            return
        sx, sy = coords
        rect = pygame.Rect(0, 0, self.DEFAULT_WIDTH, self.STRIP_HEIGHT)
        btn_idx = self.key_strip.get_button_at(sx, sy, rect)
        if btn_idx is not None:
            self._trigger_function_key(btn_idx + 1)

    def _trigger_function_key(self, f_num: int) -> None:
        """Dispatch action corresponding to Function Keys F1..F12."""
        if f_num == 1:  # F1: View
            self.flight.cycle_view()
        elif f_num == 2:  # F2: Engine
            running = self.flight.toggle_engine()
            self.sound.toggle_engine_sound(running)
            msg = "ENGINE RUNNING" if running else "ENGINE STOPPED"
            self.show_message(msg, 2.0)
        elif f_num == 3:  # F3: Gear
            self.flight.toggle_undercarriage()
        elif f_num == 4:  # F4: Flaps
            self.flight.toggle_flaps()
        elif f_num == 5:  # F5: Brakes
            self.flight.toggle_brakes()
        elif f_num == 6:  # F6: Fire Guns
            if self.flight.trigger_guns():
                self.sound.play_gunfire()
                self.controller.rumble(0.4, 0.6, 120)
        elif f_num == 7:  # F7: Controls Mode (Keys / Joystick)
            self.controller.use_controller = not self.controller.use_controller
        elif f_num == 8:  # F8: The Theme
            if not self.flight.theme_active:
                self.flight.start_theme()
                self.sound.play_score_chime()
        elif f_num == 9:  # F9: Pause
            self.paused = not self.paused
        elif f_num == 10:  # F10: Restart
            self.restart_flight()
        elif f_num == 11:  # F11: Timing (12.5 FPS / 60 FPS)
            self.authentic_fps = not self.authentic_fps
            self.flight.authentic_fps = self.authentic_fps
            fps_str = "AUTHENTIC 1983 BBC 12.5 FPS" if self.authentic_fps else "MODERN SMOOTH 60 FPS"
            self.show_message(f"TIMING: {fps_str}", 2.0)
        elif f_num == 12:  # F12: Display (BBC CRT / Hi-Res)
            self.renderer.hires_mode = not self.renderer.hires_mode
            gfx_str = "NATIVE HI-RES VECTOR MODE (1024x768)" if self.renderer.hires_mode else "AUTHENTIC BBC MODE 5 (160x256)"
            self.show_message(f"GRAPHICS: {gfx_str}", 2.5)

    def _handle_keydown(self, event: pygame.event.Event) -> None:
        """Handle authentic BBC Micro keyboard inputs."""
        # Global hotkeys
        if event.key == pygame.K_ESCAPE:
            if self.game_state == "TITLE":
                self.running = False
            else:
                self.game_state = "TITLE"
            return

        # Title screen dismiss
        if self.game_state in ("TITLE", "CRASHED", "GAME_OVER"):
            if event.key in (pygame.K_SPACE, pygame.K_RETURN):
                self.restart_flight()
                self.game_state = "FLIGHT"
                return

        # Phosphor mode cycle hotkey (O or Shift+F12)
        if event.key == pygame.K_o or (event.key == pygame.K_F12 and (event.mod & pygame.KMOD_SHIFT)):
            modes = ["CLASSIC", "GREEN", "AMBER"]
            self.renderer.phosphor_mode = modes[(modes.index(self.renderer.phosphor_mode) + 1) % len(modes)]
            self.show_message(f"PHOSPHOR: {self.renderer.phosphor_mode}", 2.0)
            return

        # Function Keys F1..F12
        if pygame.K_F1 <= event.key <= pygame.K_F12:
            f_num = event.key - pygame.K_F1 + 1
            self._trigger_function_key(f_num)
            return

        # In-Flight Key Mappings (Authentic BBC Micro layout)
        if self.game_state == "FLIGHT":
            # Primary Flight Controls (Stick & Rudder)
            # Pitch: L / Up Arrow (stick forward, dive), < / COMMA / Down Arrow (stick back, climb)
            if event.key in (pygame.K_l, pygame.K_UP):
                self.flight.set_elevator(self.flight.elevator_pos - 24)
            elif event.key in (pygame.K_COMMA, pygame.K_LESS, pygame.K_DOWN):
                self.flight.set_elevator(self.flight.elevator_pos + 24)

            # Roll (Ailerons): S / Left Arrow (bank left), D / Right Arrow (bank right)
            elif event.key in (pygame.K_s, pygame.K_LEFT):
                if pygame.key.get_mods() & pygame.KMOD_SHIFT:
                    self.sound.toggle_sound()
                else:
                    self.flight.set_ailerons(self.flight.aileron_pos - 32)
            elif event.key in (pygame.K_d, pygame.K_RIGHT):
                self.flight.set_ailerons(self.flight.aileron_pos + 32)

            # Rudder: A (left), + / EQUALS / SEMICOLON (right), SHIFT+W (center)
            elif event.key == pygame.K_a:
                self.flight.set_rudder(self.flight.rudder_pos - 32)
            elif event.key in (pygame.K_EQUALS, pygame.K_PLUS, pygame.K_SEMICOLON):
                self.flight.set_rudder(self.flight.rudder_pos + 32)

            # Throttle: E (open/increase), W (close/decrease)
            elif event.key == pygame.K_e:
                if self.flight.engine_status == 0:
                    running = self.flight.toggle_engine()
                    self.sound.toggle_engine_sound(running)
                    self.show_message("ENGINE RUNNING", 2.0)
                else:
                    self.flight.adjust_throttle(80)
            elif event.key == pygame.K_w:
                if pygame.key.get_mods() & pygame.KMOD_SHIFT:
                    self.flight.center_rudder()
                else:
                    self.flight.adjust_throttle(-80)

            # Engine Ignition Toggle: T or Shift+E
            elif event.key == pygame.K_t:
                running = self.flight.toggle_engine()
                self.sound.toggle_engine_sound(running)
                msg = "ENGINE RUNNING" if running else "ENGINE STOPPED"
                self.show_message(msg, 2.0)

            # Undercarriage: U
            elif event.key == pygame.K_u:
                self.flight.toggle_undercarriage()

            # Flaps: F
            elif event.key == pygame.K_f:
                self.flight.toggle_flaps()

            # Wheel Brakes: B
            elif event.key == pygame.K_b:
                self.flight.toggle_brakes()

            # Machine Guns: RETURN or SPACE
            elif event.key in (pygame.K_RETURN, pygame.K_SPACE):
                if self.flight.trigger_guns():
                    self.sound.play_gunfire()
                    self.controller.rumble(0.4, 0.6, 120)

            # Canopy View: TAB
            elif event.key == pygame.K_TAB:
                self.flight.cycle_view()

            # The Theme defense start: T
            elif event.key == pygame.K_t:
                if not self.flight.theme_active:
                    self.flight.start_theme()
                    self.sound.play_score_chime()

            # Toggle Gunsights: G
            elif event.key == pygame.K_g:
                self.renderer.show_gunsights = not self.renderer.show_gunsights

            # Pause: P
            elif event.key == pygame.K_p:
                self.paused = not self.paused

    def _apply_controller_inputs(self, ctrl: ControllerState) -> None:
        """Apply Xbox / PlayStation analog flight stick inputs."""
        if not ctrl.connected or not self.controller.use_controller:
            return

        # Pitch & Roll from Left Thumbstick
        stick_pitch = int(ctrl.pitch * 127)
        stick_roll = int(ctrl.roll * 127)
        self.flight.set_elevator(stick_pitch)
        self.flight.set_ailerons(stick_roll)

        # Rudder from Bumpers or Right Stick X (auto-center when stick released)
        if abs(ctrl.rudder) > 0.05:
            self.flight.set_rudder(int(ctrl.rudder * 127))
        else:
            self.flight.set_rudder(0)

        # Throttle from Analog Triggers
        if ctrl.throttle_up > 0.05:
            self.flight.adjust_throttle(int(ctrl.throttle_up * 60))
        if ctrl.throttle_down > 0.05:
            self.flight.adjust_throttle(-int(ctrl.throttle_down * 60))

        # Buttons
        if ctrl.fire_guns:
            if self.flight.trigger_guns():
                self.sound.play_gunfire()
                self.controller.rumble(0.4, 0.6, 120)

        if ctrl.engine_toggle:
            running = self.flight.toggle_engine()
            self.sound.toggle_engine_sound(running)
            msg = "ENGINE RUNNING" if running else "ENGINE STOPPED"
            self.show_message(msg, 2.0)

        if ctrl.gear_toggle:
            self.flight.toggle_undercarriage()

        if ctrl.flaps_toggle:
            self.flight.toggle_flaps()

        if ctrl.brakes_toggle:
            self.flight.toggle_brakes()

        if ctrl.center_rudder:
            self.flight.center_rudder()

        if ctrl.view_cycle:
            self.flight.cycle_view()

        if ctrl.toggle_gunsight:
            self.renderer.show_gunsights = not self.renderer.show_gunsights

        if ctrl.theme_toggle and not self.flight.theme_active:
            self.flight.start_theme()
            self.sound.play_score_chime()

        if ctrl.pause_toggle:
            self.paused = not self.paused

        if ctrl.restart_game:
            self.restart_flight()

    # -------------------------------------------------------------------------
    # Physics & Simulation Update
    # -------------------------------------------------------------------------
    def update(self) -> None:
        """Step simulation, sound, aerodynamics, aliens, and scoring."""
        if self.paused:
            return

        self.frame_count += 1

        if self.game_state == "FLIGHT":
            self.flight.update_physics()

            # Update Merlin XII engine sound pitch & volume
            if self.flight.engine_status == 1:
                self.sound.set_engine_rpm(self.flight.engine_rpm, running=True)
            else:
                self.sound.stop_engine()

            # Touchdown sound & rumble
            if self.flight.touchdown_squeal:
                self.sound.play_touchdown()
                self.controller.rumble(0.5, 0.5, 200)

            # Stall warning sound & shudder (only active if wing airflow separates)
            if self.flight.stalling:
                self.sound.play_stall_warning()
                self.controller.rumble(0.3, 0.3, 80)

            # G-force warning beep
            if self.flight.g_force_high:
                self.sound.play_g_force_beep()

            # Check crash
            if self.flight.crashed:
                self.sound.play_crash()
                self.controller.rumble(1.0, 1.0, 600)
                self.game_state = "CRASHED"
                self._check_high_score()

            # Check alien takeover
            elif self.flight.too_late:
                self.game_state = "GAME_OVER"
                self._check_high_score()

    def _check_high_score(self) -> None:
        """Record high scores upon flight termination."""
        if self.flight.score > self.high_score:
            self.high_score = self.flight.score
            self._save_records()

    # -------------------------------------------------------------------------
    # Rendering & Viewport Assembly
    # -------------------------------------------------------------------------
    def render(self) -> None:
        """Render complete application display with Key Strip."""
        # 1. Update Function Key Strip surface
        if self.show_key_strip:
            self.key_strip.render(
                surface=self.strip_surf,
                rect=pygame.Rect(0, 0, self.DEFAULT_WIDTH, self.STRIP_HEIGHT),
                view_name=self.flight.get_view_name(),
                engine_running=(self.flight.engine_status == 1),
                gear_down=(self.flight.uc_status == 1),
                flaps_down=(self.flight.flaps_status == 1),
                brakes_on=(self.flight.brakes_status == 1),
                joystick_active=self.controller.use_controller,
                authentic_fps=self.authentic_fps,
                hires_mode=self.renderer.hires_mode,
                hover_idx=self.hover_strip_btn,
                phosphor_mode=self.renderer.phosphor_mode,
            )
            strip = self.strip_surf
        else:
            strip = None

        # 2. Render screen content onto active buffer
        if self.game_state == "TITLE":
            self._render_title_screen()
        elif self.game_state in ("FLIGHT", "CRASHED", "GAME_OVER"):
            self.renderer.render_frame(self.flight)
            if self.game_state == "CRASHED":
                self._render_crash_overlay()
            elif self.game_state == "GAME_OVER":
                self._render_game_over_overlay()
            if self.paused:
                self._render_paused_overlay()

        # 3. Present composite to window (handling CRT scanlines, phosphor mode, and 4:3 scaling)
        self.last_viewport_rect = self.renderer.present_to_window(self.window, strip)

    def _render_title_screen(self) -> None:
        """Render authentic 1983 Acornsoft Aviator splash and mission briefing."""
        target = self.renderer.active_surface()

        if self.renderer.hires_mode:
            target.fill((8, 10, 15))
            # Header
            self.font.draw_text_hi(target, "ACORNSOFT", 512, 40, color=(255, 60, 60), size="lg", center_x=True)
            self.font.draw_text_hi(target, "AVIATOR", 512, 85, color=(255, 230, 80), size="lg", center_x=True)
            self.font.draw_text_hi(target, "BY GEOFF CRAMMOND", 512, 135, color=(160, 200, 255), size="med", center_x=True)
            self.font.draw_text_hi(target, "(C) ACORNSOFT 1983", 512, 165, color=(180, 180, 180), size="sm", center_x=True)

            # Aircraft Specs
            pygame.draw.line(target, (45, 50, 65), (200, 200), (824, 200), 1)
            self.font.draw_text_hi(target, "SUPERMARINE SPITFIRE MK II", 512, 215, color=(100, 230, 120), size="med", center_x=True)
            self.font.draw_text_hi(target, "ROLLS-ROYCE MERLIN XII", 512, 245, color=(100, 230, 120), size="med", center_x=True)
            pygame.draw.line(target, (45, 50, 65), (200, 280), (824, 280), 1)

            # Controls Box
            self.font.draw_text_hi(target, "PRIMARY FLIGHT CONTROLS", 512, 305, color=(255, 200, 50), size="med", center_x=True)
            controls = [
                ("PITCH (ELEVATOR)", "L (UP) / < (DOWN) or LEFT STICK Y"),
                ("ROLL (AILERONS)", "S (LEFT) / D (RIGHT) or LEFT STICK X"),
                ("RUDDER (YAW)", "A (LEFT) / + (RIGHT) / SHIFT-W (CTR)"),
                ("THROTTLE", "E (OPEN) / W (CLOSE) or RIGHT TRIGGER"),
                ("ENGINE / GEAR / FLAPS / BRAKES", "E/T (ENGINE) | U (GEAR) | F (FLAPS) | B (BRAKES)"),
                ("MACHINE GUNS", "RETURN / SPACE or RIGHT SHOULDER"),
            ]
            y = 345
            for title, desc in controls:
                self.font.draw_text_hi(target, title, 220, y, color=(200, 205, 220), size="sm")
                self.font.draw_text_hi(target, desc, 520, y, color=(240, 240, 250), size="sm")
                y += 24

            # The Theme briefing
            pygame.draw.line(target, (45, 50, 65), (200, 505), (824, 505), 1)
            self.font.draw_text_hi(target, "THE THEME: DEFEND ACORNSVILLE", 512, 520, color=(255, 80, 80), size="med", center_x=True)
            self.font.draw_text_hi(target, "FIRE MACHINE GUNS AT REST ON RUNWAY TO COMMENCE INVASION DEFENSE", 512, 550, color=(210, 215, 225), size="sm", center_x=True)
            pygame.draw.line(target, (45, 50, 65), (200, 585), (824, 585), 1)

            # Record & Start prompt
            self.font.draw_text_hi(target, f"STATION RECORD: {self.high_score:05d} PTS  |  PILOT: {self.best_pilot}", 512, 615, color=(255, 235, 100), size="med", center_x=True)
            if (pygame.time.get_ticks() % 1000 < 550):
                self.font.draw_text_hi(target, "PRESS SPACE OR RETURN TO FLY", 512, 680, color=(255, 255, 255), size="med", center_x=True)

        else:
            # Authentic BBC Mode 5 (160x256)
            target.fill((0, 0, 0))
            self.font.render_text(target, "ACORNSOFT", 44, 20, color=(255, 60, 60))
            self.font.render_text(target, "AVIATOR", 52, 34, color=(255, 230, 80))
            self.font.render_text(target, "BY GEOFF CRAMMOND", 16, 52, color=(160, 200, 255))
            self.font.render_text(target, "(C) ACORNSOFT 1983", 16, 64, color=(180, 180, 180))

            self.font.render_text(target, "SUPERMARINE SPITFIRE MK II", 0, 84, color=(100, 230, 120))
            self.font.render_text(target, "ROLLS-ROYCE MERLIN XII", 8, 96, color=(100, 230, 120))

            self.font.render_text(target, "KEYBOARD / CONTROLLER", 4, 116, color=(255, 200, 50))
            self.font.render_text(target, "PITCH: L / <  (STICK)", 8, 128, color=(220, 220, 220))
            self.font.render_text(target, "ROLL : S / D  (STICK)", 8, 138, color=(220, 220, 220))
            self.font.render_text(target, "THROT: E / W  (R-TRIG)", 8, 148, color=(220, 220, 220))
            self.font.render_text(target, "ENG:E GEAR:U FLAP:F BRK:B", 0, 158, color=(220, 220, 220))
            self.font.render_text(target, "GUNS : RETURN / SPACE", 8, 168, color=(255, 140, 80))

            self.font.render_text(target, "THE THEME: DEFEND TOWN", 4, 188, color=(255, 80, 80))
            self.font.render_text(target, "FIRE GUNS AT REST TO START", 0, 198, color=(200, 200, 200))

            self.font.render_text(target, f"RECORD: {self.high_score:05d}", 28, 218, color=(255, 235, 100))
            prompt = "PRESS SPACE TO FLY" if (pygame.time.get_ticks() % 1000 < 500) else ""
            self.font.render_text(target, prompt, 16, 238, color=(255, 255, 255))

    def _render_crash_overlay(self) -> None:
        """Display crash reason and prompt to restart."""
        target = self.renderer.active_surface()
        if self.renderer.hires_mode:
            overlay = pygame.Surface((self.DEFAULT_WIDTH, 200), pygame.SRCALPHA)
            overlay.fill((40, 10, 10, 220))
            target.blit(overlay, (0, 200))
            self.font.draw_text_hi(target, "CRASH!", 512, 220, color=(255, 70, 70), size="lg", center_x=True)
            self.font.draw_text_hi(target, self.flight.crash_reason, 512, 275, color=(255, 220, 220), size="med", center_x=True)
            self.font.draw_text_hi(target, "PRESS SPACE OR F10 TO RESTART", 512, 330, color=(255, 255, 120), size="med", center_x=True)
        else:
            self.font.render_text(target, "CRASH!", 56, 70, color=(255, 70, 70))
            self.font.render_text(target, self.flight.crash_reason[:20], 8, 90, color=(255, 220, 220))
            self.font.render_text(target, "PRESS SPACE TO RESTART", 8, 110, color=(255, 255, 120))

    def _render_game_over_overlay(self) -> None:
        """Display Acornsville destruction mission failure."""
        target = self.renderer.active_surface()
        if self.renderer.hires_mode:
            overlay = pygame.Surface((self.DEFAULT_WIDTH, 200), pygame.SRCALPHA)
            overlay.fill((50, 10, 10, 220))
            target.blit(overlay, (0, 200))
            self.font.draw_text_hi(target, "TOO LATE!", 512, 220, color=(255, 60, 60), size="lg", center_x=True)
            self.font.draw_text_hi(target, "ACORNSVILLE HAS BEEN DESTROYED", 512, 270, color=(255, 210, 210), size="med", center_x=True)
            self.font.draw_text_hi(target, f"FINAL DEFENSE SCORE: {self.flight.score:05d} PTS", 512, 310, color=(255, 235, 100), size="med", center_x=True)
            self.font.draw_text_hi(target, "PRESS SPACE OR F10 TO RESTART", 512, 350, color=(255, 255, 120), size="med", center_x=True)
        else:
            self.font.render_text(target, "TOO LATE!", 48, 70, color=(255, 60, 60))
            self.font.render_text(target, "TOWN DESTROYED", 24, 90, color=(255, 210, 210))
            self.font.render_text(target, f"SCORE: {self.flight.score:05d}", 36, 110, color=(255, 235, 100))

    def _render_paused_overlay(self) -> None:
        """Display paused indicator."""
        target = self.renderer.active_surface()
        if self.renderer.hires_mode:
            self.font.draw_text_hi(target, "PAUSED", 512, 220, color=(255, 230, 80), size="lg", center_x=True)
        else:
            self.font.render_text(target, "PAUSED", 56, 75, color=(255, 230, 80))

    # -------------------------------------------------------------------------
    # Main Execution Loop
    # -------------------------------------------------------------------------
    def run(self) -> None:
        """Main application execution loop."""
        while self.running:
            fps = 13 if self.authentic_fps else 60
            self.clock.tick(fps)
            self.handle_events()
            self.update()
            self.render()

        pygame.quit()
