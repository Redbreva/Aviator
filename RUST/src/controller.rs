//! Xbox Bluetooth & Sony PS5 DualSense Controller + BBC Model B Keyboard Input Manager for Aviator.

#![allow(dead_code)]

use eframe::egui::{self, Key};
use std::ffi::CStr;

#[repr(C)]
#[derive(Clone, Copy)]
pub struct BbcGamepadRaw {
    pub connected: i32,
    pub name: [u8; 64],
    pub lx: f32,
    pub ly: f32,
    pub rx: f32,
    pub ry: f32,
    pub l2: f32,
    pub r2: f32,
    pub buttons: u32,
}

impl Default for BbcGamepadRaw {
    fn default() -> Self {
        Self {
            connected: 0,
            name: [0; 64],
            lx: 0.0,
            ly: 0.0,
            rx: 0.0,
            ry: 0.0,
            l2: 0.0,
            r2: 0.0,
            buttons: 0,
        }
    }
}

#[cfg(target_os = "macos")]
extern "C" {
    fn bbc_poll_gamepad(out_state: *mut BbcGamepadRaw);
    fn bbc_rumble(low_freq: f32, high_freq: f32, duration_ms: i32);
}

#[derive(Clone, Debug, Default)]
pub struct FlightControlState {
    pub elevator: f64,       // -1.0 (dive / nose down) .. +1.0 (climb / nose up)
    pub aileron: f64,        // -1.0 (bank left) .. +1.0 (bank right)
    pub rudder: f64,         // -1.0 (yaw left) .. +1.0 (yaw right)
    pub throttle_up: f64,    // 0.0 .. 1.0 (RT trigger or RB)
    pub throttle_down: f64,  // 0.0 .. 1.0 (LB or D-Pad Down)
    pub throttle_delta: f64, // -1.0 .. +1.0
    pub fire_guns: bool,
    pub toggle_gear: bool,
    pub toggle_flaps: bool,
    pub toggle_brakes: bool,
    pub toggle_engine: bool,
    pub theme_toggle: bool,
    pub toggle_score: bool,
    pub toggle_gunsight: bool,
    pub toggle_joystick: bool,
    pub restart_game: bool,
    pub view_cycle: bool,
    pub pause_toggle: bool,
    pub center_rudder: bool,
    pub controller_name: String,
    pub controller_connected: bool,
}

pub struct InputController {
    pub use_controller: bool,
    pub rumble_enabled: bool,
    prev_connected: bool,
    prev_buttons: u32,
    last_raw: BbcGamepadRaw,
    pub connected_name: String,
}

impl InputController {
    const DEADZONE: f64 = 0.12;

    pub fn new() -> Self {
        let mut ctrl = Self {
            use_controller: true,
            rumble_enabled: true,
            prev_connected: false,
            prev_buttons: 0,
            last_raw: BbcGamepadRaw::default(),
            connected_name: String::new(),
        };
        let _ = ctrl.poll_gamepad_events();
        ctrl
    }

    fn apply_deadzone(&self, val: f64) -> f64 {
        if val.abs() < Self::DEADZONE {
            return 0.0;
        }
        let sign = if val > 0.0 { 1.0 } else { -1.0 };
        let norm = (val.abs() - Self::DEADZONE) / (1.0 - Self::DEADZONE);
        sign * norm.powf(1.35)
    }

    pub fn rumble(&self, low_freq: f32, high_freq: f32, duration_ms: i32) {
        if !self.rumble_enabled {
            return;
        }
        #[cfg(target_os = "macos")]
        unsafe {
            bbc_rumble(low_freq, high_freq, duration_ms);
        }
    }

    /// Polls gamepad for hotplug messages and newly pressed buttons.
    pub fn poll_gamepad_events(&mut self) -> (Option<String>, Vec<usize>) {
        let mut raw = BbcGamepadRaw::default();
        #[cfg(target_os = "macos")]
        unsafe {
            bbc_poll_gamepad(&mut raw);
        }

        let is_conn = raw.connected != 0;
        let mut hotplug_msg = None;

        if is_conn {
            let cstr = CStr::from_bytes_until_nul(&raw.name).unwrap_or_default();
            self.connected_name = cstr.to_string_lossy().into_owned();
        } else {
            self.connected_name.clear();
        }

        if is_conn && !self.prev_connected {
            hotplug_msg = Some(format!("CONTROLLER READY: {}", self.connected_name.to_uppercase()));
        } else if !is_conn && self.prev_connected {
            hotplug_msg = Some("CONTROLLER DISCONNECTED".to_string());
        }

        let mut pressed_buttons = Vec::new();
        if is_conn {
            let newly_pressed = raw.buttons & !self.prev_buttons;
            for b in 0..16 {
                if (newly_pressed & (1u32 << b)) != 0 {
                    pressed_buttons.push(b);
                }
            }
        }

        self.prev_connected = is_conn;
        self.prev_buttons = raw.buttons;
        self.last_raw = raw;

        (hotplug_msg, pressed_buttons)
    }

    /// Polls flight controls combining keyboard and gamepad.
    pub fn poll_flight_controls(&mut self, ctx: &egui::Context) -> (FlightControlState, Option<String>) {
        let (hotplug_msg, newly_pressed_btns) = self.poll_gamepad_events();

        let mut state = FlightControlState {
            controller_name: self.connected_name.clone(),
            controller_connected: self.prev_connected,
            ..Default::default()
        };

        // --- Keyboard Controls ---
        let mut kb_elevator = 0.0;
        let mut kb_aileron = 0.0;
        let mut kb_rudder = 0.0;
        let mut kb_throttle_up = 0.0;
        let mut kb_throttle_down = 0.0;
        let mut kb_fire = false;

        ctx.input(|i| {
            // Elevator: L / Up Arrow = dive (-), Comma / Period / Down Arrow = climb (+)
            if i.key_down(Key::L) || i.key_down(Key::ArrowUp) {
                kb_elevator -= 1.0;
            }
            if i.key_down(Key::Comma) || i.key_down(Key::Period) || i.key_down(Key::ArrowDown) {
                kb_elevator += 1.0;
            }

            // Aileron: S / Left Arrow = bank left (-), D / Right Arrow = bank right (+)
            if i.key_down(Key::S) || i.key_down(Key::ArrowLeft) {
                kb_aileron -= 1.0;
            }
            if i.key_down(Key::D) || i.key_down(Key::ArrowRight) {
                kb_aileron += 1.0;
            }

            // Rudder: A = yaw left (-), Semicolon / Quote / Equals = yaw right (+)
            if i.key_down(Key::A) {
                kb_rudder -= 1.0;
            }
            if i.key_down(Key::Semicolon) || i.key_down(Key::Quote) || i.key_down(Key::Equals) {
                kb_rudder += 1.0;
            }

            // Center rudder: Shift+W
            if i.modifiers.shift && i.key_pressed(Key::W) {
                state.center_rudder = true;
            }

            // Throttle: E = increase, W = decrease
            if i.key_down(Key::E) {
                kb_throttle_up = 1.0;
            }
            if !i.modifiers.shift && i.key_down(Key::W) {
                kb_throttle_down = 1.0;
            }

            // Machine guns: Space or Enter
            if i.key_down(Key::Space) || i.key_down(Key::Enter) {
                kb_fire = true;
            }

            // Single-press toggles
            if i.key_pressed(Key::U) {
                state.toggle_gear = true;
            }
            if i.key_pressed(Key::F) {
                state.toggle_flaps = true;
            }
            if i.key_pressed(Key::B) {
                state.toggle_brakes = true;
            }
            if i.key_pressed(Key::T) {
                state.toggle_engine = true;
            }
            if i.key_pressed(Key::P) {
                state.pause_toggle = true;
            }
            if i.key_pressed(Key::R) {
                state.restart_game = true;
            }
            if i.key_pressed(Key::Tab) {
                state.view_cycle = true;
            }
            if i.key_pressed(Key::G) {
                state.toggle_gunsight = true;
            }
            if i.key_pressed(Key::J) {
                state.toggle_joystick = true;
            }
        });

        // --- Gamepad Controls (Xbox & PS5 DualSense) ---
        let mut gp_elevator: f64 = 0.0;
        let mut gp_aileron: f64 = 0.0;
        let mut gp_rudder: f64 = 0.0;
        let mut gp_throttle_up: f64 = 0.0;
        let mut gp_throttle_down: f64 = 0.0;
        let mut gp_fire = false;

        if self.prev_connected && self.use_controller {
            // Left Stick X: aileron bank
            let lx = self.apply_deadzone(self.last_raw.lx as f64);
            gp_aileron = lx;

            // Left Stick Y: pitch (Pull back / down is climb (+), Push forward / up is dive (-))
            // In macos_bridge.m, ly was negated to match SDL2: -1.0 UP (dive), +1.0 DOWN (climb)
            let ly = self.apply_deadzone(self.last_raw.ly as f64);
            gp_elevator = ly;

            // Right Stick X: rudder yaw
            let rx = self.apply_deadzone(self.last_raw.rx as f64);
            gp_rudder = rx;

            // Analog Triggers: RT/R2 (Throttle Up) and LT/L2 (Fire Guns)
            let r2 = self.last_raw.r2 as f64;
            if r2 > 0.05 {
                gp_throttle_up = r2;
            }
            let l2 = self.last_raw.l2 as f64;
            if l2 > 0.25 {
                gp_fire = true;
            }

            let b = self.last_raw.buttons;
            // D-Pad Up / Down throttle
            if (b & (1 << 11)) != 0 {
                gp_throttle_up = gp_throttle_up.max(0.6);
            }
            if (b & (1 << 12)) != 0 {
                gp_throttle_down = gp_throttle_down.max(0.6);
            }

            // Bumpers: RB (R1) = Throttle Up
            if (b & (1 << 10)) != 0 {
                gp_throttle_up = 1.0;
            }

            // Newly pressed buttons
            for &btn in &newly_pressed_btns {
                match btn {
                    0 => state.toggle_gear = true,        // A / Cross
                    1 => state.view_cycle = true,         // B / Circle
                    2 => state.center_rudder = true,      // X / Square
                    3 => state.toggle_engine = true,      // Y / Triangle
                    4 | 15 => state.restart_game = true,  // View / Back / Touchpad
                    6 => state.pause_toggle = true,       // Menu / Options
                    7 => state.toggle_gunsight = true,    // LS / L3
                    8 => state.theme_toggle = true,       // RS / R3
                    9 => state.toggle_brakes = true,      // LB / L1
                    10 => state.toggle_flaps = true,      // RB / R1
                    _ => {}
                }
            }
        }

        // Combine Keyboard and Gamepad inputs
        state.elevator = (kb_elevator + gp_elevator).clamp(-1.0, 1.0);
        state.aileron = (kb_aileron + gp_aileron).clamp(-1.0, 1.0);
        state.rudder = (kb_rudder + gp_rudder).clamp(-1.0, 1.0);

        state.throttle_up = (kb_throttle_up + gp_throttle_up).clamp(0.0, 1.0);
        state.throttle_down = (kb_throttle_down + gp_throttle_down).clamp(0.0, 1.0);
        state.throttle_delta = state.throttle_up - state.throttle_down;
        state.fire_guns = kb_fire || gp_fire;

        (state, hotplug_msg)
    }
}
