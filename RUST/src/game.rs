//! Main Game Loop & State Controller for Acornsoft AVIATOR (1983 BBC Model B Edition).

#![allow(dead_code)]

use crate::controller::{FlightControlState, InputController};
use crate::flight::FlightModel;
use crate::key_strip::FunctionKeyStrip;
use crate::renderer::AviatorRenderer;
use crate::sound::AviatorSoundSystem;
use eframe::egui::{
    self, Align2, Color32, FontFamily, FontId, Key, Pos2, Rect, Stroke, Ui,
};
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::PathBuf;
use std::time::{Duration, Instant};

#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct SavedRecords {
    #[serde(default)]
    pub high_score: i64,
    #[serde(default = "default_pilot")]
    pub best_pilot: String,
    #[serde(default = "default_game")]
    pub game: String,
    #[serde(default = "default_aircraft")]
    pub aircraft: String,
    #[serde(default = "default_engine")]
    pub engine: String,
}

fn default_pilot() -> String {
    "FLT LT CRAMMOND".to_string()
}
fn default_game() -> String {
    "Acornsoft Aviator (1983 BBC Model B)".to_string()
}
fn default_aircraft() -> String {
    "Supermarine Spitfire Mk II".to_string()
}
fn default_engine() -> String {
    "Rolls-Royce Merlin XII".to_string()
}

impl Default for SavedRecords {
    fn default() -> Self {
        Self {
            high_score: 0,
            best_pilot: default_pilot(),
            game: default_game(),
            aircraft: default_aircraft(),
            engine: default_engine(),
        }
    }
}

pub struct AviatorGame {
    pub saves_dir: PathBuf,
    pub records_file: PathBuf,

    pub flight: FlightModel,
    pub renderer: AviatorRenderer,
    pub sound: AviatorSoundSystem,
    pub input: InputController,

    pub game_state: String, // "TITLE", "FLIGHT", "CRASHED", "GAME_OVER"
    pub paused: bool,
    pub authentic_fps: bool,

    pub show_key_strip: bool,
    pub hover_strip_btn: Option<usize>,

    pub high_score: i64,
    pub best_pilot: String,

    pub banner_message: String,
    pub banner_timer: f64,

    last_frame_instant: Instant,
    last_ctrl_state: FlightControlState,
}

impl AviatorGame {
    pub const DEFAULT_WIDTH: f32 = 1024.0;
    pub const DEFAULT_CANVAS_HEIGHT: f32 = 768.0;
    pub const STRIP_HEIGHT: f32 = FunctionKeyStrip::STRIP_HEIGHT;

    pub fn new(base_dir: PathBuf) -> Self {
        let saves_dir = if base_dir.join("SAVES").exists() || base_dir.join("CONTROLS.md").exists() {
            base_dir.join("SAVES")
        } else if let Some(parent) = base_dir.parent() {
            if parent.join("SAVES").exists() {
                parent.join("SAVES")
            } else {
                base_dir.join("saves")
            }
        } else {
            base_dir.join("saves")
        };

        let _ = fs::create_dir_all(&saves_dir);
        let records_file = saves_dir.join("aviator_records.json");

        let mut high_score = 0;
        let mut best_pilot = default_pilot();

        if let Ok(content) = fs::read_to_string(&records_file) {
            if let Ok(rec) = serde_json::from_str::<SavedRecords>(&content) {
                high_score = rec.high_score;
                best_pilot = rec.best_pilot;
            }
        }

        let mut flight = FlightModel::new();
        flight.high_score = high_score;

        let mut game = Self {
            saves_dir,
            records_file,
            flight,
            renderer: AviatorRenderer::new(false, true),
            sound: AviatorSoundSystem::new(true),
            input: InputController::new(),
            game_state: "FLIGHT".to_string(),
            paused: false,
            authentic_fps: false,
            show_key_strip: true,
            hover_strip_btn: None,
            high_score,
            best_pilot,
            banner_message: "ACORNSOFT AVIATOR - READY FOR TAKEOFF".to_string(),
            banner_timer: 3.0,
            last_frame_instant: Instant::now(),
            last_ctrl_state: FlightControlState::default(),
        };

        game.flight.show_score_banner("ACORNSOFT AVIATOR - READY FOR TAKEOFF", 180);
        game
    }

    pub fn show_message(&mut self, text: &str, duration: f64) {
        self.banner_message = text.to_string();
        self.banner_timer = duration;
        self.flight.show_score_banner(text, (duration * 60.0).round() as i32);
    }

    pub fn save_records(&self) {
        let rec = SavedRecords {
            high_score: self.high_score,
            best_pilot: self.best_pilot.clone(),
            game: default_game(),
            aircraft: default_aircraft(),
            engine: default_engine(),
        };
        if let Ok(json) = serde_json::to_string_pretty(&rec) {
            let _ = fs::write(&self.records_file, json);
        }
    }

    pub fn restart_flight(&mut self) {
        self.flight.reset();
        self.sound.stop_engine();
        self.paused = false;
        self.game_state = "FLIGHT".to_string();
        self.show_message("RUNWAY 36 - ENGINE OFF - BRAKES ON", 2.5);
    }

    pub fn trigger_function_key(&mut self, f_num: usize) {
        match f_num {
            1 => {
                self.flight.cycle_view();
            }
            2 => {
                let running = self.flight.toggle_engine();
                self.sound.toggle_engine_sound(running);
                let msg = if running { "ENGINE RUNNING" } else { "ENGINE STOPPED" };
                self.show_message(msg, 2.0);
            }
            3 => {
                self.flight.toggle_undercarriage();
            }
            4 => {
                self.flight.toggle_flaps();
            }
            5 => {
                self.flight.toggle_brakes();
            }
            6 => {
                if self.flight.trigger_guns() {
                    self.sound.play_gunfire();
                    self.input.rumble(0.4, 0.6, 120);
                }
            }
            7 => {
                self.input.use_controller = !self.input.use_controller;
            }
            8 => {
                if !self.flight.theme_active {
                    self.flight.start_theme();
                    self.sound.play_score_chime();
                }
            }
            9 => {
                self.paused = !self.paused;
            }
            10 => {
                self.restart_flight();
            }
            11 => {
                self.authentic_fps = !self.authentic_fps;
                self.flight.authentic_fps = self.authentic_fps;
                let fps_str = if self.authentic_fps {
                    "AUTHENTIC 1983 BBC 12.5 FPS"
                } else {
                    "MODERN SMOOTH 60 FPS"
                };
                self.show_message(&format!("TIMING: {}", fps_str), 2.0);
            }
            12 => {
                self.renderer.hires_mode = !self.renderer.hires_mode;
                self.sound.set_hires_mode(self.renderer.hires_mode);
                let gfx_str = if self.renderer.hires_mode {
                    "NATIVE HI-RES VECTOR MODE (1024x768)"
                } else {
                    "AUTHENTIC BBC MODE 5 (160x256)"
                };
                self.show_message(&format!("GRAPHICS: {}", gfx_str), 2.5);
            }
            _ => {}
        }
    }
}

impl eframe::App for AviatorGame {
    fn ui(&mut self, ui: &mut Ui, _frame: &mut eframe::Frame) {
        let ctx = ui.ctx().clone();
        let now = Instant::now();
        let dt = now.duration_since(self.last_frame_instant).as_secs_f64().min(0.06);
        self.last_frame_instant = now;

        self.sound.update_cooldowns(dt);
        if self.banner_timer > 0.0 {
            self.banner_timer = (self.banner_timer - dt).max(0.0);
            if self.banner_timer <= 0.0 {
                self.banner_message.clear();
            }
        }
        self.flight.tick_score_timer();

        // 1. Layout calculation (aspect-ratio locked letterbox)
        let win_rect = ui.max_rect();
        ui.painter().rect_filled(win_rect, 0.0, Color32::from_rgb(10, 11, 14));

        let strip_h = if self.show_key_strip { FunctionKeyStrip::STRIP_HEIGHT } else { 0.0 };
        let logical_w = 1024.0_f32;
        let logical_h = 768.0_f32 + strip_h;
        let scale = (win_rect.width() / logical_w).min(win_rect.height() / logical_h).max(0.1);

        let target_w = logical_w * scale;
        let target_h = logical_h * scale;
        let ox = win_rect.left() + (win_rect.width() - target_w) * 0.5;
        let oy = win_rect.top() + (win_rect.height() - target_h) * 0.5;

        let game_rect = Rect::from_min_size(Pos2::new(ox, oy), egui::vec2(1024.0 * scale, 768.0 * scale));
        let strip_rect = Rect::from_min_size(Pos2::new(ox, oy + 768.0 * scale), egui::vec2(1024.0 * scale, strip_h * scale));

        // 2. Poll inputs
        let (ctrl_state, hotplug_msg) = self.input.poll_flight_controls(&ctx);
        if let Some(msg) = hotplug_msg {
            self.show_message(&msg, 3.0);
            self.sound.play_score_chime();
        }

        // Handle raw key presses and hotkeys
        let mut f_pressed = None;
        ctx.input(|i| {
            if i.key_pressed(Key::Escape) {
                if self.game_state == "TITLE" {
                    self.game_state = "FLIGHT".to_string();
                } else {
                    self.game_state = "TITLE".to_string();
                }
            }

            if self.game_state == "TITLE" || self.game_state == "CRASHED" || self.game_state == "GAME_OVER" {
                if i.key_pressed(Key::Space) || i.key_pressed(Key::Enter) {
                    self.restart_flight();
                }
            }

            // O or Shift+F12 cycles phosphor tint
            if i.key_pressed(Key::O) || (i.modifiers.shift && i.key_pressed(Key::F12)) {
                let modes = ["CLASSIC", "GREEN", "AMBER"];
                let idx = modes.iter().position(|&m| m == self.renderer.phosphor_mode).unwrap_or(0);
                self.renderer.phosphor_mode = modes[(idx + 1) % modes.len()].to_string();
                self.show_message(&format!("PHOSPHOR: {}", self.renderer.phosphor_mode), 2.0);
            }

            // Function Keys F1..F12
            for f in 1..=12 {
                let k = match f {
                    1 => Key::F1,
                    2 => Key::F2,
                    3 => Key::F3,
                    4 => Key::F4,
                    5 => Key::F5,
                    6 => Key::F6,
                    7 => Key::F7,
                    8 => Key::F8,
                    9 => Key::F9,
                    10 => Key::F10,
                    11 => Key::F11,
                    12 => Key::F12,
                    _ => Key::F1,
                };
                if i.key_pressed(k) {
                    f_pressed = Some(f);
                }
            }
        });

        if let Some(f) = f_pressed {
            self.trigger_function_key(f);
        }

        // 3. Simulation update in FLIGHT mode
        if self.game_state == "FLIGHT" && !self.paused {
            // Apply analog / keyboard stick inputs
            let pitch_val = (ctrl_state.elevator * 127.0).round() as i64;
            let roll_val = (ctrl_state.aileron * 127.0).round() as i64;
            let rudder_val = (ctrl_state.rudder * 127.0).round() as i64;

            self.flight.set_elevator(pitch_val);
            self.flight.set_ailerons(roll_val);
            if ctrl_state.rudder.abs() > 0.05 {
                self.flight.set_rudder(rudder_val);
            } else if ctrl_state.center_rudder {
                self.flight.center_rudder();
            }

            // Continuous Throttle delta
            if ctrl_state.throttle_up > 0.05 {
                self.flight.adjust_throttle((ctrl_state.throttle_up * 60.0).round() as i64);
            }
            if ctrl_state.throttle_down > 0.05 {
                self.flight.adjust_throttle(-(ctrl_state.throttle_down * 60.0).round() as i64);
            }

            // Gamepad & keyboard single-trigger actions
            if ctrl_state.fire_guns {
                if self.flight.trigger_guns() {
                    self.sound.play_gunfire();
                    self.input.rumble(0.4, 0.6, 120);
                }
            }
            if ctrl_state.toggle_engine {
                let running = self.flight.toggle_engine();
                self.sound.toggle_engine_sound(running);
                let msg = if running { "ENGINE RUNNING" } else { "ENGINE STOPPED" };
                self.show_message(msg, 2.0);
            }
            if ctrl_state.toggle_gear {
                self.flight.toggle_undercarriage();
            }
            if ctrl_state.toggle_flaps {
                self.flight.toggle_flaps();
            }
            if ctrl_state.toggle_brakes {
                self.flight.toggle_brakes();
            }
            if ctrl_state.view_cycle {
                self.flight.cycle_view();
            }
            if ctrl_state.toggle_gunsight {
                self.renderer.show_gunsights = !self.renderer.show_gunsights;
            }
            if ctrl_state.theme_toggle && !self.flight.theme_active {
                self.flight.start_theme();
                self.sound.play_score_chime();
            }
            if ctrl_state.pause_toggle {
                self.paused = !self.paused;
            }
            if ctrl_state.restart_game {
                self.restart_flight();
            }

            // Step aerodynamics physics
            self.flight.update_physics();

            // Sound updates
            if self.flight.engine_status == 1 {
                self.sound.set_engine_rpm(self.flight.engine_rpm, true);
            } else {
                self.sound.stop_engine();
            }

            if self.flight.touchdown_squeal {
                self.sound.play_touchdown();
                self.input.rumble(0.5, 0.5, 200);
            }

            if self.flight.stalling {
                self.sound.play_stall_warning();
                self.input.rumble(0.3, 0.3, 80);
            }

            if self.flight.g_force_high {
                self.sound.play_g_force_beep();
            }

            if self.flight.crashed {
                self.sound.play_crash();
                self.input.rumble(1.0, 1.0, 600);
                self.game_state = "CRASHED".to_string();
                if self.flight.score > self.high_score {
                    self.high_score = self.flight.score;
                    self.save_records();
                }
            } else if self.flight.too_late {
                self.game_state = "GAME_OVER".to_string();
                if self.flight.score > self.high_score {
                    self.high_score = self.flight.score;
                    self.save_records();
                }
            }
        }

        // 4. Render display
        if self.game_state == "TITLE" {
            self.render_title_screen(ui.painter(), game_rect, scale);
        } else {
            if self.renderer.hires_mode {
                self.renderer.render_frame_hires(ui.painter(), game_rect, &self.flight);
            } else {
                self.renderer.render_frame_bbc(&self.flight);
                self.renderer.present_bbc_framebuffer(&ctx, ui.painter(), game_rect);
            }

            // Overlays
            if self.game_state == "CRASHED" {
                self.render_crash_overlay(ui.painter(), game_rect, scale);
            } else if self.game_state == "GAME_OVER" {
                self.render_game_over_overlay(ui.painter(), game_rect, scale);
            }
            if self.paused {
                self.render_paused_overlay(ui.painter(), game_rect, scale);
            }
        }

        // 5. Render & click Function Key Strip
        if self.show_key_strip {
            let mut hover_idx = None;
            let mut clicked_strip = false;

            ctx.input(|i| {
                if let Some(pos) = i.pointer.hover_pos() {
                    hover_idx = FunctionKeyStrip::get_button_at(pos, strip_rect);
                }
                if i.pointer.primary_clicked() {
                    if let Some(pos) = i.pointer.hover_pos() {
                        if strip_rect.contains(pos) {
                            clicked_strip = true;
                        }
                    }
                }
            });

            self.hover_strip_btn = hover_idx;
            if clicked_strip {
                if let Some(btn_idx) = hover_idx {
                    self.trigger_function_key(btn_idx + 1);
                }
            }

            FunctionKeyStrip::render(
                ui.painter(),
                strip_rect,
                scale,
                self.flight.get_view_name(),
                self.flight.engine_status == 1,
                self.flight.uc_status == 1,
                self.flight.flaps_status == 1,
                self.flight.brakes_status == 1,
                self.input.use_controller,
                self.authentic_fps,
                self.renderer.hires_mode,
                self.hover_strip_btn,
                &self.renderer.phosphor_mode,
            );
        }

        // Repaint scheduling
        let target_fps = if self.authentic_fps { 13 } else { 60 };
        ctx.request_repaint_after(Duration::from_millis(1000 / target_fps));
    }
}

impl AviatorGame {
    fn render_title_screen(&self, painter: &egui::Painter, game_rect: Rect, s: f32) {
        painter.rect_filled(game_rect, 0.0, Color32::from_rgb(8, 10, 15));

        let font_title = FontId::new(32.0 * s, FontFamily::Monospace);
        let font_head = FontId::new(22.0 * s, FontFamily::Monospace);
        let font_med = FontId::new(18.0 * s, FontFamily::Monospace);
        let font_sm = FontId::new(14.0 * s, FontFamily::Monospace);

        let cx = game_rect.center().x;
        let top = game_rect.top();

        painter.text(Pos2::new(cx, top + 40.0 * s), Align2::CENTER_TOP, "ACORNSOFT", font_head.clone(), Color32::from_rgb(255, 60, 60));
        painter.text(Pos2::new(cx, top + 80.0 * s), Align2::CENTER_TOP, "AVIATOR", font_title.clone(), Color32::from_rgb(255, 230, 80));
        painter.text(Pos2::new(cx, top + 130.0 * s), Align2::CENTER_TOP, "BY GEOFF CRAMMOND", font_med.clone(), Color32::from_rgb(160, 200, 255));
        painter.text(Pos2::new(cx, top + 160.0 * s), Align2::CENTER_TOP, "(C) ACORNSOFT 1983", font_sm.clone(), Color32::from_rgb(180, 180, 180));

        // Divider
        painter.line_segment(
            [Pos2::new(cx - 300.0 * s, top + 195.0 * s), Pos2::new(cx + 300.0 * s, top + 195.0 * s)],
            Stroke::new(1.0 * s, Color32::from_rgb(45, 50, 65)),
        );

        painter.text(Pos2::new(cx, top + 210.0 * s), Align2::CENTER_TOP, "SUPERMARINE SPITFIRE MK II", font_med.clone(), Color32::from_rgb(100, 230, 120));
        painter.text(Pos2::new(cx, top + 240.0 * s), Align2::CENTER_TOP, "ROLLS-ROYCE MERLIN XII", font_med.clone(), Color32::from_rgb(100, 230, 120));

        painter.line_segment(
            [Pos2::new(cx - 300.0 * s, top + 275.0 * s), Pos2::new(cx + 300.0 * s, top + 275.0 * s)],
            Stroke::new(1.0 * s, Color32::from_rgb(45, 50, 65)),
        );

        painter.text(Pos2::new(cx, top + 295.0 * s), Align2::CENTER_TOP, "PRIMARY FLIGHT CONTROLS", font_med.clone(), Color32::from_rgb(255, 200, 50));

        let controls = [
            ("PITCH (ELEVATOR)", "L (UP) / < (DOWN) or LEFT STICK Y"),
            ("ROLL (AILERONS)", "S (LEFT) / D (RIGHT) or LEFT STICK X"),
            ("RUDDER (YAW)", "A (LEFT) / + (RIGHT) / SHIFT-W (CTR)"),
            ("THROTTLE", "E (OPEN) / W (CLOSE) or RIGHT TRIGGER"),
            ("ENGINE / GEAR / FLAPS / BRAKES", "E/T (ENGINE) | U (GEAR) | F (FLAPS) | B (BRAKES)"),
            ("MACHINE GUNS", "RETURN / SPACE or RIGHT SHOULDER"),
        ];

        let mut y = top + 335.0 * s;
        for (title, desc) in controls {
            painter.text(Pos2::new(cx - 280.0 * s, y), Align2::LEFT_TOP, title, font_sm.clone(), Color32::from_rgb(200, 205, 220));
            painter.text(Pos2::new(cx + 20.0 * s, y), Align2::LEFT_TOP, desc, font_sm.clone(), Color32::from_rgb(240, 240, 250));
            y += 24.0 * s;
        }

        painter.line_segment(
            [Pos2::new(cx - 300.0 * s, top + 490.0 * s), Pos2::new(cx + 300.0 * s, top + 490.0 * s)],
            Stroke::new(1.0 * s, Color32::from_rgb(45, 50, 65)),
        );

        painter.text(Pos2::new(cx, top + 505.0 * s), Align2::CENTER_TOP, "THE THEME: DEFEND ACORNSVILLE", font_med.clone(), Color32::from_rgb(255, 80, 80));
        painter.text(
            Pos2::new(cx, top + 535.0 * s),
            Align2::CENTER_TOP,
            "FIRE MACHINE GUNS AT REST ON RUNWAY TO COMMENCE INVASION DEFENSE",
            font_sm.clone(),
            Color32::from_rgb(210, 215, 225),
        );

        painter.line_segment(
            [Pos2::new(cx - 300.0 * s, top + 570.0 * s), Pos2::new(cx + 300.0 * s, top + 570.0 * s)],
            Stroke::new(1.0 * s, Color32::from_rgb(45, 50, 65)),
        );

        painter.text(
            Pos2::new(cx, top + 600.0 * s),
            Align2::CENTER_TOP,
            &format!("STATION RECORD: {:05} PTS  |  PILOT: {}", self.high_score, self.best_pilot),
            font_med.clone(),
            Color32::from_rgb(255, 235, 100),
        );

        painter.text(
            Pos2::new(cx, top + 670.0 * s),
            Align2::CENTER_TOP,
            "PRESS SPACE OR RETURN TO FLY",
            font_med.clone(),
            Color32::WHITE,
        );
    }

    fn render_crash_overlay(&self, painter: &egui::Painter, game_rect: Rect, s: f32) {
        let box_r = Rect::from_min_max(
            Pos2::new(game_rect.left(), game_rect.top() + 200.0 * s),
            Pos2::new(game_rect.right(), game_rect.top() + 400.0 * s),
        );
        painter.rect_filled(box_r, 0.0, Color32::from_rgba_premultiplied(40, 10, 10, 220));

        let cx = game_rect.center().x;
        painter.text(Pos2::new(cx, box_r.top() + 20.0 * s), Align2::CENTER_TOP, "CRASH!", FontId::new(28.0 * s, FontFamily::Monospace), Color32::from_rgb(255, 70, 70));
        painter.text(Pos2::new(cx, box_r.top() + 75.0 * s), Align2::CENTER_TOP, &self.flight.crash_reason, FontId::new(20.0 * s, FontFamily::Monospace), Color32::from_rgb(255, 220, 220));
        painter.text(Pos2::new(cx, box_r.top() + 130.0 * s), Align2::CENTER_TOP, "PRESS SPACE OR F10 TO RESTART", FontId::new(18.0 * s, FontFamily::Monospace), Color32::from_rgb(255, 255, 120));
    }

    fn render_game_over_overlay(&self, painter: &egui::Painter, game_rect: Rect, s: f32) {
        let box_r = Rect::from_min_max(
            Pos2::new(game_rect.left(), game_rect.top() + 200.0 * s),
            Pos2::new(game_rect.right(), game_rect.top() + 400.0 * s),
        );
        painter.rect_filled(box_r, 0.0, Color32::from_rgba_premultiplied(50, 10, 10, 220));

        let cx = game_rect.center().x;
        painter.text(Pos2::new(cx, box_r.top() + 20.0 * s), Align2::CENTER_TOP, "TOO LATE!", FontId::new(28.0 * s, FontFamily::Monospace), Color32::from_rgb(255, 60, 60));
        painter.text(Pos2::new(cx, box_r.top() + 70.0 * s), Align2::CENTER_TOP, "ACORNSVILLE HAS BEEN DESTROYED", FontId::new(20.0 * s, FontFamily::Monospace), Color32::from_rgb(255, 210, 210));
        painter.text(Pos2::new(cx, box_r.top() + 110.0 * s), Align2::CENTER_TOP, &format!("FINAL DEFENSE SCORE: {:05} PTS", self.flight.score), FontId::new(18.0 * s, FontFamily::Monospace), Color32::from_rgb(255, 235, 100));
        painter.text(Pos2::new(cx, box_r.top() + 150.0 * s), Align2::CENTER_TOP, "PRESS SPACE OR F10 TO RESTART", FontId::new(18.0 * s, FontFamily::Monospace), Color32::from_rgb(255, 255, 120));
    }

    fn render_paused_overlay(&self, painter: &egui::Painter, game_rect: Rect, s: f32) {
        painter.text(
            Pos2::new(game_rect.center().x, game_rect.top() + 220.0 * s),
            Align2::CENTER_TOP,
            "PAUSED",
            FontId::new(28.0 * s, FontFamily::Monospace),
            Color32::from_rgb(255, 230, 80),
        );
    }
}
