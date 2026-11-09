"""
Xbox Bluetooth & Sony DualShock / DualSense Controller + BBC Model B Keyboard Input Manager.

Supports:
- Automatic discovery and hot-plugging of Xbox Wireless Controller and Sony DualShock 4 /
  PS5 DualSense Wireless Controller (Bluetooth or USB-C on macOS).
- Full 1983 Acornsoft BBC Model B keyboard layout:
  * Elevator: 'L' (dive / forward), '<' or ',' / '.' (climb / pull back)
  * Aileron:  'S' (bank left), 'D' (bank right)
  * Rudder:   'A' (left rudder), '+' or ';' / '\'' (right rudder)
  * Throttle: 'E' (increase), 'W' (decrease)
  * Ignition: 'T' (starter motor / toggle engine)
  * Gear:     'U' (undercarriage up/down)
  * Flaps:    'F' (flaps on/off)
  * Brakes:   'B' (wheel brakes on/off)
  * Guns:     SHIFT / Space / RETURN (fire twin Browning .303 guns)
  * Score:    'P' (show high score / current score)
  * Reset:    RETURN (new flight / restart)
  * Mode:     TAB (cycle canopy view)
- Modern gamepad flight stick controls:
  * Left Stick Y: Progressive pitch (elevator dive/climb)
  * Left Stick X: Progressive roll (aileron banking)
  * Right Stick X: Progressive yaw (rudder / tailwheel steering)
  * RT (R2) Trigger / RB: Analog throttle up
  * LT (L2) Trigger / LB: Fire guns / Brakes
  * Y (Triangle): Engine ignition toggle
  * A (Cross): Undercarriage gear toggle
  * B (Circle): Canopy view cycle
  * X (Square): Center rudder pedals
  * LB (L1): Wheel brakes toggle
  * RB (R1): Split flaps toggle
  * LS (L3): Toggle illuminated gunsights
  * RS (R3): Toggle The Theme invasion defense
  * View / Touchpad: Restart mission
  * Menu / Options: Pause simulation
"""

from __future__ import annotations
from dataclasses import dataclass
import math
from typing import Optional, Set
import pygame

try:
    from pygame._sdl2 import controller as sdl2_controller
    HAS_SDL2_CONTROLLER = True
except Exception:
    sdl2_controller = None
    HAS_SDL2_CONTROLLER = False


@dataclass
class FlightControlState:
    """Per-frame flight input state from Controller + BBC Keyboard."""
    elevator: float = 0.0          # -1.0 (dive / nose down) .. +1.0 (climb / nose up)
    aileron: float = 0.0           # -1.0 (bank left) .. +1.0 (bank right)
    rudder: float = 0.0            # -1.0 (yaw left) .. +1.0 (yaw right)
    throttle_delta: float = 0.0    # -1.0 .. +1.0
    throttle_up: float = 0.0       # 0.0 .. 1.0 (RT trigger or RB)
    throttle_down: float = 0.0     # 0.0 .. 1.0 (LB or D-Pad Down)
    fire_guns: bool = False
    toggle_gear: bool = False
    toggle_flaps: bool = False
    toggle_brakes: bool = False
    toggle_engine: bool = False
    theme_toggle: bool = False
    toggle_score: bool = False
    toggle_gunsight: bool = False
    toggle_joystick: bool = False
    restart_game: bool = False
    view_cycle: bool = False
    pause_toggle: bool = False
    center_rudder: bool = False
    controller_name: str = ""
    controller_connected: bool = False

    @property
    def pitch(self) -> float:
        return self.elevator

    @property
    def roll(self) -> float:
        return self.aileron

    @property
    def throttle(self) -> float:
        return max(0.0, self.throttle_delta)

    @property
    def engine_toggle(self) -> bool:
        return self.toggle_engine

    @property
    def gear_toggle(self) -> bool:
        return self.toggle_gear

    @property
    def flaps_toggle(self) -> bool:
        return self.toggle_flaps

    @property
    def brakes_toggle(self) -> bool:
        return self.toggle_brakes

    @property
    def connected(self) -> bool:
        return self.controller_connected


ControllerState = FlightControlState


class InputController:
    """Manages Xbox Bluetooth / Sony DualShock gamepad and BBC Micro keyboard input."""

    DEADZONE = 0.12

    def __init__(self) -> None:
        self.use_controller: bool = True
        try:
            if not pygame.joystick.get_init():
                pygame.joystick.init()
        except Exception:
            pass

        if HAS_SDL2_CONTROLLER and sdl2_controller is not None:
            try:
                if not sdl2_controller.get_init():
                    sdl2_controller.init()
            except Exception:
                pass

        self.joystick: Optional[pygame.joystick.JoystickType] = None
        self.sdl_ctrl: Optional[object] = None
        self.rumble_enabled: bool = True
        self._prev_buttons: Set[int] = set()
        self._prev_keys: Set[int] = set()
        self._scan_controllers()

    def _scan_controllers(self) -> None:
        """Scan and initialize any available game controller."""
        try:
            count = pygame.joystick.get_count()
        except Exception:
            count = 0

        if count > 0 and self.joystick is None:
            try:
                self.joystick = pygame.joystick.Joystick(0)
            except Exception:
                self.joystick = None

            if HAS_SDL2_CONTROLLER and sdl2_controller is not None:
                try:
                    if sdl2_controller.is_controller(0):
                        self.sdl_ctrl = sdl2_controller.Controller(0)
                    else:
                        self.sdl_ctrl = None
                except Exception:
                    self.sdl_ctrl = None
        elif count == 0:
            self.joystick = None
            self.sdl_ctrl = None

    @property
    def has_sdl_controller(self) -> bool:
        return self.sdl_ctrl is not None

    @property
    def connected_name(self) -> str:
        if self.sdl_ctrl is not None:
            try:
                name = getattr(self.sdl_ctrl, "name", None)
                if callable(name):
                    name = name()
                if name:
                    return str(name)
            except Exception:
                pass
        if self.joystick is not None:
            try:
                return self.joystick.get_name() or "Game Controller"
            except Exception:
                pass
        return ""

    @property
    def controller_name(self) -> str:
        return self.connected_name

    def is_connected(self) -> bool:
        return (self.joystick is not None) or (self.sdl_ctrl is not None)

    def handle_joy_hotplug(self, event: pygame.event.Event) -> Optional[str]:
        """Handle dynamic controller pairing / disconnection events."""
        event_type = event.type
        add_events = (getattr(pygame, "JOYDEVICEADDED", -1), getattr(pygame, "CONTROLLERDEVICEADDED", -2))
        rem_events = (getattr(pygame, "JOYDEVICEREMOVED", -3), getattr(pygame, "CONTROLLERDEVICEREMOVED", -4))

        if event_type in add_events:
            self.joystick = None
            self.sdl_ctrl = None
            self._scan_controllers()
            if self.is_connected():
                name = self.connected_name or "GAME CONTROLLER"
                return f"CONTROLLER CONNECTED: {name.upper()}"
        elif event_type in rem_events:
            self.joystick = None
            self.sdl_ctrl = None
            self._scan_controllers()
            return "CONTROLLER DISCONNECTED"
        return None

    def rumble(self, low_freq: float, high_freq: float, duration_ms: int) -> None:
        """Trigger force-feedback rumble on supported Xbox / Sony Bluetooth gamepads."""
        if not self.rumble_enabled:
            return
        if self.sdl_ctrl is not None and hasattr(self.sdl_ctrl, "rumble"):
            try:
                self.sdl_ctrl.rumble(low_freq, high_freq, duration_ms)
                return
            except Exception:
                pass
        if self.joystick is not None and hasattr(self.joystick, "rumble"):
            try:
                self.joystick.rumble(low_freq, high_freq, duration_ms)
            except Exception:
                pass

    def _apply_deadzone(self, val: float) -> float:
        if abs(val) < self.DEADZONE:
            return 0.0
        return (val - math.copysign(self.DEADZONE, val)) / (1.0 - self.DEADZONE)

    def poll(self) -> FlightControlState:
        """Poll keyboard and gamepad inputs and return unified FlightControlState."""
        self._scan_controllers()
        state = FlightControlState()
        state.controller_connected = self.is_connected()
        state.controller_name = self.connected_name

        keys = pygame.key.get_pressed()

        # Keyboard elevator: 'L' = dive (-1.0), '<' or ',' / '.' = climb (+1.0)
        # Modern arrow keys: Up = dive (-1.0), Down = climb (+1.0)
        kb_elevator = 0.0
        if keys[pygame.K_l] or keys[pygame.K_UP]:
            kb_elevator -= 1.0
        if keys[pygame.K_COMMA] or keys[pygame.K_PERIOD] or keys[pygame.K_LESS] or keys[pygame.K_DOWN]:
            kb_elevator += 1.0

        # Keyboard ailerons: 'S' = bank left (-1.0), 'D' = bank right (+1.0)
        kb_aileron = 0.0
        if keys[pygame.K_s] or keys[pygame.K_LEFT]:
            kb_aileron -= 1.0
        if keys[pygame.K_d] or keys[pygame.K_RIGHT]:
            kb_aileron += 1.0

        # Keyboard rudder: 'A' = yaw left (-1.0), '+' or ';' / '\'' = yaw right (+1.0)
        kb_rudder = 0.0
        if keys[pygame.K_a]:
            kb_rudder -= 1.0
        if keys[pygame.K_SEMICOLON] or keys[pygame.K_QUOTE] or keys[pygame.K_PLUS] or keys[pygame.K_EQUALS]:
            kb_rudder += 1.0

        # Keyboard throttle: 'E' = increase (+1.0), 'W' = decrease (-1.0)
        kb_throttle = 0.0
        if keys[pygame.K_e]:
            kb_throttle += 1.0
        if keys[pygame.K_w]:
            kb_throttle -= 1.0

        # Gunfire: SHIFT, RETURN, or SPACEBAR
        kb_fire = bool(keys[pygame.K_LSHIFT] or keys[pygame.K_RSHIFT] or keys[pygame.K_SPACE] or keys[pygame.K_RETURN])

        # Single-press toggle keys
        def just_pressed(k: int) -> bool:
            return bool(keys[k] and k not in self._prev_keys)

        state.toggle_gear = just_pressed(pygame.K_u)
        state.toggle_flaps = just_pressed(pygame.K_f)
        state.toggle_brakes = just_pressed(pygame.K_b)
        state.toggle_engine = just_pressed(pygame.K_t)
        state.toggle_score = just_pressed(pygame.K_p)
        state.toggle_joystick = just_pressed(pygame.K_j)
        state.restart_game = just_pressed(pygame.K_r)
        state.view_cycle = just_pressed(pygame.K_TAB)

        curr_keys = {k for k in range(len(keys)) if keys[k]}
        self._prev_keys = curr_keys

        # Gamepad input polling
        gp_elevator = 0.0
        gp_aileron = 0.0
        gp_rudder = 0.0
        gp_throttle_up = 0.0
        gp_throttle_down = 0.0
        gp_fire = False

        curr_buttons: Set[int] = set()

        if self.sdl_ctrl is not None:
            try:
                # Left stick X: aileron bank
                ax_x = self.sdl_ctrl.get_axis(0) / 32767.0
                gp_aileron = self._apply_deadzone(ax_x)

                # Left stick Y: pitch (Pull back / down is climb, Push forward / up is dive)
                ax_y = self.sdl_ctrl.get_axis(1) / 32767.0
                gp_elevator = self._apply_deadzone(ax_y)

                # Right stick X: rudder yaw
                rx = self.sdl_ctrl.get_axis(2) / 32767.0
                gp_rudder = self._apply_deadzone(rx)

                # Analog Triggers:
                # In SDL2 GameController, triggers range from 0 to 32767
                lt_raw = self.sdl_ctrl.get_axis(4)
                rt_raw = self.sdl_ctrl.get_axis(5)
                lt = max(0.0, min(1.0, lt_raw / 32767.0))
                rt = max(0.0, min(1.0, rt_raw / 32767.0))

                # RT (R2): Analog Throttle Up
                if rt > 0.10:
                    gp_throttle_up = rt

                # LT (L2): Fire Guns
                if lt > 0.25:
                    gp_fire = True

                # Bumpers: RB (R1) = Throttle Up, LB (L1) = Throttle Down / Brakes
                # Buttons enumeration:
                # 0: A (Cross), 1: B (Circle), 2: X (Square), 3: Y (Triangle)
                # 4: Back (View / Touchpad), 5: Guide, 6: Start (Menu / Options)
                # 7: L3 (LS), 8: R3 (RS), 9: LB (L1), 10: RB (R1)
                # 11: Dpad Up, 12: Dpad Down, 13: Dpad Left, 14: Dpad Right
                for b_idx in range(16):
                    try:
                        if self.sdl_ctrl.get_button(b_idx):
                            curr_buttons.add(b_idx)
                    except Exception:
                        pass

                # D-Pad incremental throttle
                if 11 in curr_buttons:  # D-Pad Up
                    gp_throttle_up = max(gp_throttle_up, 0.6)
                if 12 in curr_buttons:  # D-Pad Down
                    gp_throttle_down = max(gp_throttle_down, 0.6)

                # Right Bumper (RB / R1): Throttle up
                if 10 in curr_buttons:
                    gp_throttle_up = 1.0

            except Exception:
                pass

        elif self.joystick is not None:
            try:
                num_axes = self.joystick.get_numaxes() if hasattr(self.joystick, "get_numaxes") else self.joystick.get_num_axes()
                if num_axes >= 2:
                    gp_aileron = self._apply_deadzone(self.joystick.get_axis(0))
                    gp_elevator = self._apply_deadzone(self.joystick.get_axis(1))

                if num_axes >= 4:
                    gp_rudder = self._apply_deadzone(self.joystick.get_axis(2))

                # Triggers on standard macOS USB/Bluetooth gamepad
                if num_axes >= 6:
                    lt_axis = self.joystick.get_axis(4)
                    rt_axis = self.joystick.get_axis(5)
                    # Convert to 0..1 range if needed
                    if rt_axis > 0.15:
                        gp_throttle_up = rt_axis
                    if lt_axis > 0.25:
                        gp_fire = True

                num_btns = self.joystick.get_numbuttons() if hasattr(self.joystick, "get_numbuttons") else self.joystick.get_num_buttons()
                for b_idx in range(num_btns):
                    if self.joystick.get_button(b_idx):
                        curr_buttons.add(b_idx)

                num_hats = self.joystick.get_numhats() if hasattr(self.joystick, "get_numhats") else self.joystick.get_num_hats()
                if num_hats > 0:
                    hat_x, hat_y = self.joystick.get_hat(0)
                    if hat_x < 0:
                        gp_rudder = -1.0
                    elif hat_x > 0:
                        gp_rudder = 1.0
                    if hat_y > 0:
                        gp_throttle_up = 0.6
                    elif hat_y < 0:
                        gp_throttle_down = 0.6
            except Exception:
                pass

        # Gamepad single-press button actions
        def btn_just_pressed(b_idx: int) -> bool:
            return (b_idx in curr_buttons) and (b_idx not in self._prev_buttons)

        # Mappings matching CONTROLS.md:
        # A (Cross) Button 0: Toggle Undercarriage (Gear)
        # B (Circle) Button 1: Cycle Canopy View
        # X (Square) Button 2: Center Rudder Pedals
        # Y (Triangle) Button 3: Toggle Engine (Merlin XII)
        # Back (View / Touchpad) Button 4: Restart Flight
        # Menu (Start / Options) Button 6: Pause Simulation
        # LS (L3) Button 7: Toggle Gunsights
        # RS (R3) Button 8: Toggle The Theme
        # LB (L1) Button 9: Toggle Brakes
        # RB (R1) Button 10: Toggle Flaps
        if btn_just_pressed(0):
            state.toggle_gear = True
        if btn_just_pressed(1):
            state.view_cycle = True
        if btn_just_pressed(2):
            state.center_rudder = True
        if btn_just_pressed(3):
            state.toggle_engine = True
        if btn_just_pressed(4) or btn_just_pressed(15):
            state.restart_game = True
        if btn_just_pressed(6):
            state.pause_toggle = True
        if btn_just_pressed(7):
            state.toggle_gunsight = True
        if btn_just_pressed(8):
            state.theme_toggle = True
        if btn_just_pressed(9):
            state.toggle_brakes = True
        if btn_just_pressed(10):
            state.toggle_flaps = True

        self._prev_buttons = curr_buttons

        # Combine Keyboard and Gamepad inputs
        state.elevator = max(-1.0, min(1.0, kb_elevator + gp_elevator))
        state.aileron = max(-1.0, min(1.0, kb_aileron + gp_aileron))
        state.rudder = max(-1.0, min(1.0, kb_rudder + gp_rudder))
        state.throttle_up = max(0.0, min(1.0, (1.0 if kb_throttle > 0 else 0.0) + gp_throttle_up))
        state.throttle_down = max(0.0, min(1.0, (1.0 if kb_throttle < 0 else 0.0) + gp_throttle_down))
        state.throttle_delta = state.throttle_up - state.throttle_down
        state.fire_guns = kb_fire or gp_fire

        return state


# Class alias matching naming conventions
AviatorControllerManager = InputController
