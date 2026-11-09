//! Function key label strip for Acornsoft AVIATOR (1983 BBC Model B Edition).
//! Emulates the authentic BBC Micro keyboard template strip with modern clickability.

#![allow(dead_code)]

use eframe::egui::{self, Align2, Color32, CornerRadius, FontFamily, FontId, Pos2, Rect, Stroke, StrokeKind};

pub struct FunctionKeyStrip;

impl FunctionKeyStrip {
    pub const STRIP_HEIGHT: f32 = 64.0;
    pub const NUM_BUTTONS: usize = 12;

    pub fn get_button_specs(
        view_name: &str,
        engine_running: bool,
        gear_down: bool,
        flaps_down: bool,
        brakes_on: bool,
        joystick_active: bool,
        authentic_fps: bool,
        hires_mode: bool,
        phosphor_mode: &str,
    ) -> Vec<(&'static str, &'static str, Vec<String>)> {
        let eng_lbl = if engine_running { "RUN" } else { "OFF" };
        let gear_lbl = if gear_down { "DOWN" } else { "UP" };
        let flaps_lbl = if flaps_down { "DOWN" } else { "UP" };
        let brakes_lbl = if brakes_on { "ON" } else { "OFF" };
        let ctrl_lbl = if joystick_active { "JOY" } else { "KEYS" };
        let fps_lbl = if authentic_fps { "12.5 FPS" } else { "60 FPS" };
        let gfx_lbl = if hires_mode {
            "Hi-Res"
        } else if phosphor_mode == "GREEN" {
            "BBC Green"
        } else if phosphor_mode == "AMBER" {
            "BBC Amber"
        } else {
            "BBC Mode"
        };

        vec![
            ("F1",  "TAB", vec!["View".to_string(), view_name.to_string()]),
            ("F2",  "E",   vec!["Engine".to_string(), eng_lbl.to_string()]),
            ("F3",  "U",   vec!["Gear".to_string(), gear_lbl.to_string()]),
            ("F4",  "F",   vec!["Flaps".to_string(), flaps_lbl.to_string()]),
            ("F5",  "B",   vec!["Brakes".to_string(), brakes_lbl.to_string()]),
            ("F6",  "RET", vec!["Fire Guns".to_string(), ".303 Cal".to_string()]),
            ("F7",  "J",   vec!["Controls".to_string(), ctrl_lbl.to_string()]),
            ("F8",  "T",   vec!["The Theme".to_string(), "Defense".to_string()]),
            ("F9",  "P",   vec!["Pause".to_string(), "Flight".to_string()]),
            ("F10", "R",   vec!["Restart".to_string(), "Mission".to_string()]),
            ("F11", "",    vec!["Timing".to_string(), fps_lbl.to_string()]),
            ("F12", "",    vec!["Display".to_string(), gfx_lbl.to_string()]),
        ]
    }

    pub fn get_button_at(pos: Pos2, strip_rect: Rect) -> Option<usize> {
        if !strip_rect.contains(pos) {
            return None;
        }
        let rel_x = pos.x - strip_rect.left();
        let btn_w = strip_rect.width() / Self::NUM_BUTTONS as f32;
        let idx = (rel_x / btn_w).floor() as usize;
        if idx < Self::NUM_BUTTONS {
            Some(idx)
        } else {
            None
        }
    }

    pub fn render(
        painter: &egui::Painter,
        strip_rect: Rect,
        scale: f32,
        view_name: &str,
        engine_running: bool,
        gear_down: bool,
        flaps_down: bool,
        brakes_on: bool,
        joystick_active: bool,
        authentic_fps: bool,
        hires_mode: bool,
        hover_idx: Option<usize>,
        phosphor_mode: &str,
    ) {
        // Dark charcoal background
        painter.rect_filled(strip_rect, 0.0, Color32::from_rgb(16, 17, 22));
        // Top accent line
        painter.line_segment(
            [strip_rect.left_top(), strip_rect.right_top()],
            Stroke::new(1.0 * scale, Color32::from_rgb(70, 75, 95)),
        );

        let specs = Self::get_button_specs(
            view_name,
            engine_running,
            gear_down,
            flaps_down,
            brakes_on,
            joystick_active,
            authentic_fps,
            hires_mode,
            phosphor_mode,
        );
        let btn_w = strip_rect.width() / Self::NUM_BUTTONS as f32;

        for (i, (f_k, n_k, lines)) in specs.iter().enumerate() {
            let bx = strip_rect.left() + i as f32 * btn_w;
            let bw = (strip_rect.left() + (i + 1) as f32 * btn_w) - bx;
            let btn_r = Rect::from_min_size(
                Pos2::new(bx + 1.0 * scale, strip_rect.top() + 3.0 * scale),
                egui::vec2(bw - 2.0 * scale, strip_rect.height() - 6.0 * scale),
            );

            let is_hover = Some(i) == hover_idx;

            let (bg_col, border_col) = if is_hover {
                (Color32::from_rgb(28, 30, 42), Color32::from_rgb(130, 140, 170))
            } else {
                (Color32::from_rgb(21, 22, 29), Color32::from_rgb(46, 49, 62))
            };

            let cr = CornerRadius::same((3.0 * scale).round() as u8);
            painter.rect_filled(btn_r, cr, bg_col);
            painter.rect_stroke(btn_r, cr, Stroke::new(1.0 * scale, border_col), StrokeKind::Inside);

            // Red function key label
            let f_col = if f_k.starts_with('F') {
                Color32::from_rgb(215, 75, 75)
            } else {
                Color32::from_rgb(110, 130, 170)
            };
            let f_font = FontId::new(12.0 * scale, FontFamily::Monospace);
            let header_pos = Pos2::new(btn_r.left() + 5.0 * scale, btn_r.top() + 4.0 * scale);
            let f_rect = painter.text(header_pos, Align2::LEFT_TOP, *f_k, f_font.clone(), f_col);

            if !n_k.is_empty() {
                let sep_pos = Pos2::new(f_rect.right() + 2.0 * scale, btn_r.top() + 4.0 * scale);
                let sep_rect = painter.text(
                    sep_pos,
                    Align2::LEFT_TOP,
                    "/",
                    f_font.clone(),
                    Color32::from_rgb(80, 85, 105),
                );
                let n_col = Color32::from_rgb(230, 230, 240);
                let n_pos = Pos2::new(sep_rect.right() + 2.0 * scale, btn_r.top() + 4.0 * scale);
                painter.text(n_pos, Align2::LEFT_TOP, *n_k, f_font, n_col);
            }

            // Action labels
            let lbl_font = FontId::new(11.0 * scale, FontFamily::Monospace);
            let line_spacing = 13.0 * scale;
            let total_h = lines.len() as f32 * line_spacing;
            let start_y = btn_r.top() + 22.0 * scale + ((btn_r.height() - 22.0 * scale) - total_h) * 0.5;

            for (j, line) in lines.iter().enumerate() {
                let cy = start_y + (j as f32 + 0.5) * line_spacing;
                let lbl_col = match line.as_str() {
                    "RUN" | "DOWN" | "ON" | "JOY" | "Hi-Res" => Color32::from_rgb(110, 220, 120),
                    ".303 Cal" => Color32::from_rgb(245, 190, 80),
                    "OFF" | "UP" | "KEYS" | "BBC Mode" => Color32::from_rgb(175, 180, 195),
                    _ => Color32::from_rgb(195, 200, 215),
                };
                painter.text(
                    Pos2::new(btn_r.center().x, cy),
                    Align2::CENTER_CENTER,
                    line,
                    lbl_font.clone(),
                    lbl_col,
                );
            }
        }
    }
}
