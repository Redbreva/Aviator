//! Display and Graphics Renderer for Acornsoft AVIATOR (Model B).
//!
//! Supports:
//! 1. Authentic 1983 BBC Model B Mode 5 (160x256, 4-colour double-buffered) CRT scanline emulation:
//!    - DASHBD.bin cockpit ROM unpacking with live analog dials, needles, artificial horizon,
//!      25-mile radar display, status lamps, and joystick crosshair.
//!    - CRT scanlines and selectable phosphor tints (CLASSIC full-colour, GREEN P31, AMBER P20).
//! 2. Native High-Resolution Anti-Aliased Vector Mode (1024x768):
//!    - Crisp anti-aliased 3D wireframe canopy with sub-pixel precision.
//!    - Dedicated high-precision vector cockpit dashboard (1024x288) featuring precision bezels,
//!      dual-hand altimeter, smooth rolling artificial horizon, cardinal compass, ASI, VSI,
//!      turn/slip coordinator, center stick console, 25-mile radar scope, and status lamps.
//!    - TrueType monospace typography (Menlo Bold) for HUD alerts and gauge legends.

#![allow(dead_code)]

use crate::flight::FlightModel;
use crate::font::bbc_glyph_8x8;
use crate::world_data::{
    LINES, OBJECT_POINTS, POINTS, X_GROUP_OBJECT_HI, X_OBJECT_HI, X_OBJECT_LO,
    Y_OBJECT_HI, Y_OBJECT_LO, Z_GROUP_OBJECT_HI, Z_OBJECT_HI, Z_OBJECT_LO,
};
use eframe::egui::{
    self, Align2, Color32, ColorImage, FontFamily, FontId, Pos2, Rect, Stroke,
    TextureHandle, TextureOptions,
};
use std::collections::{HashMap, HashSet};
use std::f64::consts::PI;

pub const COL_BLACK: (u8, u8, u8) = (0, 0, 0);
pub const COL_WHITE: (u8, u8, u8) = (245, 245, 245);
pub const COL_AMBER: (u8, u8, u8) = (255, 176, 0);
pub const COL_GREEN: (u8, u8, u8) = (32, 232, 40);
pub const COL_RED: (u8, u8, u8) = (235, 45, 40);
pub const COL_BLUE: (u8, u8, u8) = (40, 80, 248);
pub const COL_CYAN: (u8, u8, u8) = (40, 235, 235);
pub const COL_YELLOW: (u8, u8, u8) = (252, 242, 32);
pub const COL_DIM_WHITE: (u8, u8, u8) = (165, 170, 180);
pub const COL_DARK_GRAY: (u8, u8, u8) = (35, 38, 48);
pub const COL_PANEL_BG: (u8, u8, u8) = (14, 16, 22);
pub const COL_HORIZON: (u8, u8, u8) = (215, 215, 225);

/// Embedded DASHBD.bin (3,840 bytes) decoded from BBC Mode 5
static DASHBD_ROM: &[u8] = include_bytes!("data/DASHBD.bin");

/// Software 160x256 pixel framebuffer for Authentic 1983 BBC Mode 5.
pub struct PixelBuffer {
    pub width: i32,
    pub height: i32,
    pub pixels: Vec<(u8, u8, u8)>,
}

impl PixelBuffer {
    pub fn new(width: i32, height: i32) -> Self {
        Self {
            width,
            height,
            pixels: vec![COL_BLACK; (width * height) as usize],
        }
    }

    pub fn clear(&mut self, col: (u8, u8, u8)) {
        self.pixels.fill(col);
    }

    #[inline]
    pub fn set_at(&mut self, x: i32, y: i32, col: (u8, u8, u8)) {
        if x < 0 || x >= self.width || y < 0 || y >= self.height {
            return;
        }
        self.pixels[(y * self.width + x) as usize] = col;
    }

    #[inline]
    pub fn get_at(&self, x: i32, y: i32) -> (u8, u8, u8) {
        if x < 0 || x >= self.width || y < 0 || y >= self.height {
            return COL_BLACK;
        }
        self.pixels[(y * self.width + x) as usize]
    }

    pub fn fill_rect(&mut self, x0: i32, y0: i32, w: i32, h: i32, col: (u8, u8, u8)) {
        let x_start = x0.max(0);
        let y_start = y0.max(0);
        let x_end = (x0 + w).min(self.width);
        let y_end = (y0 + h).min(self.height);
        for y in y_start..y_end {
            let row = (y * self.width) as usize;
            for x in x_start..x_end {
                self.pixels[row + x as usize] = col;
            }
        }
    }

    pub fn draw_line(&mut self, mut x0: i32, mut y0: i32, x1: i32, y1: i32, col: (u8, u8, u8)) {
        let dx = (x1 - x0).abs();
        let dy = -(y1 - y0).abs();
        let sx = if x0 < x1 { 1 } else { -1 };
        let sy = if y0 < y1 { 1 } else { -1 };
        let mut err = dx + dy;

        loop {
            self.set_at(x0, y0, col);
            if x0 == x1 && y0 == y1 {
                break;
            }
            let e2 = 2 * err;
            if e2 >= dy {
                err += dy;
                x0 += sx;
            }
            if e2 <= dx {
                err += dx;
                y0 += sy;
            }
        }
    }

    pub fn draw_text(&mut self, text: &str, mut x: i32, y: i32, col: (u8, u8, u8), center_x: bool) {
        let char_count = text.chars().count() as i32;
        let pitch = 7;
        if center_x {
            x -= (char_count * pitch) / 2;
        }
        let mut cx = x;
        for ch in text.chars() {
            if ch != ' ' {
                let rows = bbc_glyph_8x8(ch);
                for (ry, &row_byte) in rows.iter().enumerate() {
                    if row_byte == 0 {
                        continue;
                    }
                    let shifted = row_byte << 1;
                    for rx in 0..8 {
                        if (shifted & (0x80 >> rx)) != 0 {
                            self.set_at(cx + rx, y + ry as i32, col);
                        }
                    }
                }
            }
            cx += pitch;
        }
    }
}

pub struct AviatorRenderer {
    pub hires_mode: bool,
    pub scanlines_enabled: bool,
    pub phosphor_mode: String, // "CLASSIC", "GREEN", "AMBER"
    pub show_gunsights: bool,

    // BBC Mode 5 Framebuffer (160x256)
    pub fb: PixelBuffer,
    // Decoded DASHBD.bin cockpit background (160x96)
    pub dash_pixels: Vec<(u8, u8, u8)>,

    // Texture handle for presenting BBC mode framebuffer
    bbc_texture: Option<TextureHandle>,

    pub upside_down_flasher: i32,
}

impl AviatorRenderer {
    pub const LOGICAL_W: i32 = 160;
    pub const LOGICAL_H: i32 = 256;
    pub const CANOPY_H_BBC: i32 = 160;
    pub const DASH_H_BBC: i32 = 96;

    pub const HI_W: f32 = 1024.0;
    pub const HI_H: f32 = 768.0;
    pub const CANOPY_H_HI: f32 = 480.0;
    pub const DASH_H_HI: f32 = 288.0;

    // BBC Mode 5 Dashboard Coordinates
    pub const POS_COMPASS_BBC: (i32, i32) = (54, 232);
    pub const POS_AIRSPEED_BBC: (i32, i32) = (21, 183);
    pub const POS_ALTIMETER_BBC: (i32, i32) = (22, 228);
    pub const POS_VSI_BBC: (i32, i32) = (106, 184);
    pub const POS_TURN_SLIP_BBC: (i32, i32) = (106, 230);
    pub const POS_HORIZON_BBC: (i32, i32) = (54, 185);
    pub const POS_JOYSTICK_BBC: (i32, i32) = (80, 216);
    pub const POS_RADAR_BBC: (i32, i32) = (140, 200);

    pub const POS_LAMP_THEME_BBC: (i32, i32) = (4, 242);
    pub const POS_LAMP_GEAR_BBC: (i32, i32) = (128, 242);
    pub const POS_LAMP_FLAPS_BBC: (i32, i32) = (138, 242);
    pub const POS_LAMP_BRAKES_BBC: (i32, i32) = (148, 242);

    pub fn new(hires_mode: bool, scanlines: bool) -> Self {
        let mut r = Self {
            hires_mode,
            scanlines_enabled: scanlines,
            phosphor_mode: "CLASSIC".to_string(),
            show_gunsights: true,
            fb: PixelBuffer::new(Self::LOGICAL_W, Self::LOGICAL_H),
            dash_pixels: vec![COL_BLACK; (Self::LOGICAL_W * Self::DASH_H_BBC) as usize],
            bbc_texture: None,
            upside_down_flasher: 0,
        };
        r.decode_dashboard_rom();
        r
    }

    fn decode_dashboard_rom(&mut self) {
        let palette = [COL_BLACK, COL_RED, COL_YELLOW, COL_WHITE];
        let mut idx = 0;
        for char_row in 0..12 {
            for char_col in 0..40 {
                for line in 0..8 {
                    if idx >= DASHBD_ROM.len() {
                        break;
                    }
                    let b = DASHBD_ROM[idx];
                    idx += 1;
                    // 4 pixels per byte in Mode 5
                    let p0 = ((b >> 7) & 1) | (((b >> 3) & 1) << 1);
                    let p1 = ((b >> 6) & 1) | (((b >> 2) & 1) << 1);
                    let p2 = ((b >> 5) & 1) | (((b >> 1) & 1) << 1);
                    let p3 = ((b >> 4) & 1) | ((b & 1) << 1);

                    let base_x = char_col * 4;
                    let base_y = char_row * 8 + line;

                    let row_idx = (base_y * Self::LOGICAL_W + base_x) as usize;
                    self.dash_pixels[row_idx + 0] = palette[p0 as usize];
                    self.dash_pixels[row_idx + 1] = palette[p1 as usize];
                    self.dash_pixels[row_idx + 2] = palette[p2 as usize];
                    self.dash_pixels[row_idx + 3] = palette[p3 as usize];
                }
            }
        }
    }

    pub fn tint_rgb(&self, col: (u8, u8, u8)) -> Color32 {
        let (r, g, b) = col;
        match self.phosphor_mode.as_str() {
            "GREEN" => {
                let lum = (0.299 * r as f64 + 0.587 * g as f64 + 0.114 * b as f64) / 255.0;
                Color32::from_rgb((lum * 45.0) as u8, (lum * 255.0) as u8, (lum * 70.0) as u8)
            }
            "AMBER" => {
                let lum = (0.299 * r as f64 + 0.587 * g as f64 + 0.114 * b as f64) / 255.0;
                Color32::from_rgb((lum * 255.0) as u8, (lum * 185.0) as u8, (lum * 45.0) as u8)
            }
            _ => Color32::from_rgb(r, g, b),
        }
    }

    // -------------------------------------------------------------------------
    // 2D Cohen-Sutherland Line Clipping
    // -------------------------------------------------------------------------
    const INSIDE: i32 = 0;
    const LEFT: i32 = 1;
    const RIGHT: i32 = 2;
    const BOTTOM: i32 = 4;
    const TOP: i32 = 8;

    fn compute_outcode(x: f64, y: f64, xmin: f64, ymin: f64, xmax: f64, ymax: f64) -> i32 {
        let mut code = Self::INSIDE;
        if x < xmin {
            code |= Self::LEFT;
        } else if x > xmax {
            code |= Self::RIGHT;
        }
        if y < ymin {
            code |= Self::TOP;
        } else if y > ymax {
            code |= Self::BOTTOM;
        }
        code
    }

    pub fn clip_line(
        &self,
        mut x0: f64, mut y0: f64,
        mut x1: f64, mut y1: f64,
        xmin: f64, ymin: f64,
        xmax: f64, ymax: f64,
    ) -> Option<(f64, f64, f64, f64)> {
        let mut code0 = Self::compute_outcode(x0, y0, xmin, ymin, xmax, ymax);
        let mut code1 = Self::compute_outcode(x1, y1, xmin, ymin, xmax, ymax);

        loop {
            if (code0 | code1) == 0 {
                return Some((x0, y0, x1, y1));
            } else if (code0 & code1) != 0 {
                return None;
            } else {
                let code_out = if code0 != 0 { code0 } else { code1 };
                let (x, y);

                if (code_out & Self::TOP) != 0 {
                    x = x0 + (x1 - x0) * (ymin - y0) / (y1 - y0);
                    y = ymin;
                } else if (code_out & Self::BOTTOM) != 0 {
                    x = x0 + (x1 - x0) * (ymax - y0) / (y1 - y0);
                    y = ymax;
                } else if (code_out & Self::RIGHT) != 0 {
                    y = y0 + (y1 - y0) * (xmax - x0) / (x1 - x0);
                    x = xmax;
                } else {
                    y = y0 + (y1 - y0) * (xmin - x0) / (x1 - x0);
                    x = xmin;
                }

                if code_out == code0 {
                    x0 = x;
                    y0 = y;
                    code0 = Self::compute_outcode(x0, y0, xmin, ymin, xmax, ymax);
                } else {
                    x1 = x;
                    y1 = y;
                    code1 = Self::compute_outcode(x1, y1, xmin, ymin, xmax, ymax);
                }
            }
        }
    }

    fn resolve_obj(&self, pt_id: usize) -> usize {
        let mut curr = OBJECT_POINTS[pt_id];
        let mut visited = HashSet::new();
        while curr >= 40 && !visited.contains(&curr) {
            visited.insert(curr);
            let nxt = curr - 40;
            if nxt < OBJECT_POINTS.len() {
                curr = OBJECT_POINTS[nxt];
            } else {
                break;
            }
        }
        if curr < 40 { curr } else { 0 }
    }

    pub fn compute_transformed_points(&self, flight: &FlightModel) -> HashMap<usize, (f64, f64, f64)> {
        let view_offsets = [0, 49152, 16384, 32768];
        let view_yaw_offset = view_offsets[flight.view_direction];

        let ox1 = (X_OBJECT_HI[1] << 8) | X_OBJECT_LO[1];
        let oy1 = (Y_OBJECT_HI[1] << 8) | Y_OBJECT_LO[1];
        let oz1 = (Z_OBJECT_HI[1] << 8) | Z_OBJECT_LO[1];

        let mut world_pts: HashMap<usize, (i64, i64, i64)> = HashMap::new();

        world_pts.insert(1, (ox1, oy1, oz1));
        world_pts.insert(2, (ox1, oy1, oz1 + 6144));
        world_pts.insert(3, (ox1 + 256, oy1, oz1 + 6144));
        world_pts.insert(4, (ox1 + 256, oy1, oz1));
        world_pts.insert(5, (ox1 + 128, oy1, oz1));
        for i in 0..14 {
            world_pts.insert(6 + i, (ox1 + 128, oy1, oz1 + (i as i64 + 1) * 384));
        }

        for pt_id in 0..POINTS.len() {
            if world_pts.contains_key(&pt_id) {
                continue;
            }
            let obj_id = self.resolve_obj(pt_id);
            if obj_id < 40 {
                let (ox, oy, oz) = if (6..=9).contains(&obj_id) {
                    (
                        X_GROUP_OBJECT_HI[(obj_id - 6) * 8] << 8,
                        0,
                        Z_GROUP_OBJECT_HI[(obj_id - 6) * 8] << 8,
                    )
                } else {
                    (
                        (X_OBJECT_HI[obj_id] << 8) | X_OBJECT_LO[obj_id],
                        (Y_OBJECT_HI[obj_id] << 8) | Y_OBJECT_LO[obj_id],
                        (Z_OBJECT_HI[obj_id] << 8) | Z_OBJECT_LO[obj_id],
                    )
                };
                let (px, py, pz, scale) = POINTS[pt_id];
                world_pts.insert(pt_id, (ox + (px << scale), oy + (py << scale), oz + (pz << scale)));
            }
        }

        let mut body_pts = HashMap::new();
        for (&pid, &(wx, wy, wz)) in &world_pts {
            let rx = (wx - flight.x_plane) as f64;
            let ry = (wy - flight.y_plane) as f64;
            let rz = (wz - flight.z_plane) as f64;

            let (bx, by, bz) = flight.matrices.world_to_body(rx, ry, rz);
            let mut fbx = bx as f64;
            let fby = by as f64;
            let mut fbz = bz as f64;

            if view_yaw_offset != 0 {
                let ang = (view_yaw_offset as f64 * 2.0 * PI) / 65536.0;
                let cos_a = ang.cos();
                let sin_a = ang.sin();
                let nx = fbx * cos_a + fbz * sin_a;
                let nz = -fbx * sin_a + fbz * cos_a;
                fbx = nx;
                fbz = nz;
            }

            body_pts.insert(pid, (fbx, fby, fbz));
        }
        body_pts
    }

    // -------------------------------------------------------------------------
    // BBC MODE 5 RENDERING
    // -------------------------------------------------------------------------
    pub fn render_frame_bbc(&mut self, flight: &FlightModel) {
        // 1. Clear Canopy (160x160)
        self.fb.fill_rect(0, 0, Self::LOGICAL_W, Self::CANOPY_H_BBC, COL_BLACK);

        // Horizon line
        let roll = (flight.z_plane_angle as f64 * 2.0 * PI) / 65536.0;
        let mut pitch = flight.x_plane_angle;
        if pitch > 32768 {
            pitch -= 65536;
        }
        let pitch_rad = (pitch as f64 * 2.0 * PI) / 65536.0;
        let horizon_y = 96.0 + 512.0 * pitch_rad.tan();

        let dx = 100.0 * roll.cos();
        let dy = 100.0 * roll.sin();
        if let Some((hx0, hy0, hx1, hy1)) = self.clip_line(
            80.0 - dx, horizon_y + dy,
            80.0 + dx, horizon_y - dy,
            0.0, 0.0, 159.0, 159.0,
        ) {
            self.fb.draw_line(hx0.round() as i32, hy0.round() as i32, hx1.round() as i32, hy1.round() as i32, COL_HORIZON);
        }

        // 3D Wireframe World
        let body_pts = self.compute_transformed_points(flight);
        let z_near = 15.0;

        for (line_id, &(p_start, p_end)) in LINES.iter().enumerate() {
            if line_id == 0 {
                continue;
            }
            let (Some(&b0_raw), Some(&b1_raw)) = (body_pts.get(&p_start), body_pts.get(&p_end)) else {
                continue;
            };

            let mut b0 = b0_raw;
            let mut b1 = b1_raw;

            if b0.2 <= z_near && b1.2 <= z_near {
                continue;
            }

            if b0.2 < z_near {
                let t = (z_near - b0.2) / (b1.2 - b0.2);
                b0.0 += t * (b1.0 - b0.0);
                b0.1 += t * (b1.1 - b0.1);
                b0.2 = z_near;
            } else if b1.2 < z_near {
                let t = (z_near - b1.2) / (b0.2 - b1.2);
                b1.0 += t * (b0.0 - b1.0);
                b1.1 += t * (b0.1 - b1.1);
                b1.2 = z_near;
            }

            let sx0 = 80.0 + 256.0 * (b0.0 / b0.2);
            let sy0 = 96.0 - 512.0 * (b0.1 / b0.2);
            let sx1 = 80.0 + 256.0 * (b1.0 / b1.2);
            let sy1 = 96.0 - 512.0 * (b1.1 / b1.2);

            if let Some((cx0, cy0, cx1, cy1)) = self.clip_line(sx0, sy0, sx1, sy1, 0.0, 0.0, 159.0, 159.0) {
                self.fb.draw_line(cx0.round() as i32, cy0.round() as i32, cx1.round() as i32, cy1.round() as i32, COL_WHITE);
            }
        }

        // Bullets
        for b in &flight.bullets {
            let (bx, by, bz) = flight.matrices.world_to_body(
                (b.x - flight.x_plane) as f64,
                (b.y - flight.y_plane) as f64,
                (b.z - flight.z_plane) as f64,
            );
            if bz > 10 {
                let sx = 80.0 + 256.0 * (bx as f64 / bz as f64);
                let sy = 96.0 - 512.0 * (by as f64 / bz as f64);
                if (0.0..160.0).contains(&sx) && (0.0..160.0).contains(&sy) {
                    self.fb.set_at(sx as i32, sy as i32, COL_AMBER);
                }
            }
        }

        // Aliens
        if flight.theme_active {
            for alien in &flight.aliens {
                if !alien.is_alive {
                    continue;
                }
                let (ax, ay, az) = flight.matrices.world_to_body(
                    (alien.x - flight.x_plane) as f64,
                    (alien.y - flight.y_plane) as f64,
                    (alien.z - flight.z_plane) as f64,
                );
                if az > 20 {
                    let asx = 80.0 + 256.0 * (ax as f64 / az as f64);
                    let asy = 96.0 - 512.0 * (ay as f64 / az as f64);
                    if (-50.0..210.0).contains(&asx) && (-50.0..210.0).contains(&asy) {
                        let size = (160 * alien.scale * 16 / az as i32).max(2) as f64;
                        let alien_pts = [
                            (asx, asy - size), (asx + size, asy),
                            (asx, asy + size), (asx - size, asy),
                        ];
                        for i in 0..4 {
                            let (p1, p2) = (alien_pts[i], alien_pts[(i + 1) % 4]);
                            if let Some((x0, y0, x1, y1)) = self.clip_line(p1.0, p1.1, p2.0, p2.1, 0.0, 0.0, 159.0, 159.0) {
                                self.fb.draw_line(x0.round() as i32, y0.round() as i32, x1.round() as i32, y1.round() as i32, COL_GREEN);
                            }
                        }
                    }
                }
            }
        }

        // Canopy rivets & boundary
        for &(rx, ry) in &[
            (2, 2), (157, 2), (2, 157), (157, 157),
            (40, 0), (120, 0), (0, 40), (159, 40), (0, 120), (159, 120),
        ] {
            self.fb.set_at(rx, ry, COL_WHITE);
        }
        self.fb.draw_line(0, 159, 159, 159, COL_WHITE);

        // Reflector gunsight
        if self.show_gunsights && flight.view_direction == 0 {
            let (cx, cy) = (80, 56);
            self.fb.set_at(cx, cy, COL_AMBER);
            for &(dx, dy) in &[(-1, 0), (1, 0), (0, -1), (0, 1)] {
                self.fb.set_at(cx + dx, cy + dy, COL_AMBER);
            }
            for deg in (0..360).step_by(45) {
                let rad = (deg as f64).to_radians();
                self.fb.set_at(
                    cx + (14.0 * rad.cos()).round() as i32,
                    cy + (14.0 * rad.sin()).round() as i32,
                    COL_AMBER,
                );
            }
        }

        // HUD alerts in BBC Mode
        if flight.stalling {
            self.fb.draw_text("STALL", 80, 20, COL_RED, true);
        }
        if flight.g_force_high {
            self.fb.draw_text("G", 80, 32, COL_AMBER, true);
        }
        if !flight.score_banner.is_empty() {
            self.fb.draw_text(&flight.score_banner, 80, 6, COL_WHITE, true);
        }

        // 2. Blit Decoded Dashboard (160x96)
        let dash_start = (Self::CANOPY_H_BBC * Self::LOGICAL_W) as usize;
        self.fb.pixels[dash_start..dash_start + self.dash_pixels.len()]
            .copy_from_slice(&self.dash_pixels);

        // Dials & Needles on BBC Dashboard
        // Compass
        let heading_rad = (flight.y_plane_angle as f64 * 2.0 * PI) / 65536.0;
        self.draw_dial_needle_bbc(Self::POS_COMPASS_BBC, heading_rad, 7, COL_WHITE);

        // Airspeed
        let airspeed = ((flight.z_velocity_p as f64 * 125.0) / 3072.0).max(0.0);
        let spd_frac = (airspeed / 400.0).min(1.0);
        let spd_angle = (225.0 - spd_frac * 270.0).to_radians();
        self.draw_dial_needle_bbc(Self::POS_AIRSPEED_BBC, spd_angle, 8, COL_WHITE);

        // Altimeter
        let alt_feet = (flight.y_plane / 4).max(0);
        let hundreds_angle = (((alt_feet % 1000) as f64 * 360.0 / 1000.0) - 90.0).to_radians();
        let thousands_angle = (((alt_feet % 10000) as f64 * 360.0 / 10000.0) - 90.0).to_radians();
        self.draw_dial_needle_bbc(Self::POS_ALTIMETER_BBC, thousands_angle, 5, COL_WHITE);
        self.draw_dial_needle_bbc(Self::POS_ALTIMETER_BBC, hundreds_angle, 8, COL_WHITE);

        // VSI
        let vsi = (flight.y_velocity * 4).clamp(-2000, 2000);
        let vsi_angle = (-90.0 + (vsi as f64 / 2000.0) * 80.0).to_radians();
        self.draw_dial_needle_bbc(Self::POS_VSI_BBC, vsi_angle, 8, COL_WHITE);

        // Turn & Slip
        let turn_deflection = (flight.y_turn >> 5).clamp(-8, 8) as i32;
        let slip_deflection = (flight.x_turn >> 6).clamp(-8, 8) as i32;
        let (cx, cy) = Self::POS_TURN_SLIP_BBC;
        self.fb.draw_line(cx, cy, cx + turn_deflection, cy - 8, COL_WHITE);
        self.fb.draw_line(cx + slip_deflection - 1, cy + 6, cx + slip_deflection + 1, cy + 6, COL_WHITE);

        // Artificial Horizon
        let (ah_cx, ah_cy) = Self::POS_HORIZON_BBC;
        let offset_y = pitch as f64 / 128.0;
        let h_len = 8.0;
        let hx0 = ah_cx as f64 - h_len * roll.cos();
        let hy0 = ah_cy as f64 + offset_y + h_len * roll.sin();
        let hx1 = ah_cx as f64 + h_len * roll.cos();
        let hy1 = ah_cy as f64 + offset_y - h_len * roll.sin();
        if let Some((x0, y0, x1, y1)) = self.clip_line(
            hx0, hy0, hx1, hy1,
            ah_cx as f64 - 11.0, ah_cy as f64 - 11.0,
            ah_cx as f64 + 11.0, ah_cy as f64 + 11.0,
        ) {
            self.fb.draw_line(x0.round() as i32, y0.round() as i32, x1.round() as i32, y1.round() as i32, COL_WHITE);
        }

        // Joystick crosshair & rudder bar
        let (j_cx, j_cy) = Self::POS_JOYSTICK_BBC;
        let stick_x = j_cx + (flight.aileron_pos >> 4) as i32;
        let stick_y = j_cy + (flight.elevator_pos >> 4) as i32;
        self.fb.draw_line(j_cx - 5, stick_y, j_cx + 5, stick_y, COL_WHITE);
        self.fb.draw_line(stick_x, j_cy - 8, stick_x, j_cy + 8, COL_WHITE);

        let rudder_deflection = (flight.rudder_pos >> 4).clamp(-8, 8) as i32;
        let rx = j_cx + rudder_deflection;
        self.fb.draw_line(rx, 230, rx, 234, COL_WHITE);

        // Fuel column (x=2..3, y=166..231)
        if flight.fuel > 0 {
            let fuel_h = (flight.fuel as i32).clamp(0, 65);
            let fuel_top = 231 - fuel_h;
            let f_col = if flight.fuel > 15 { COL_YELLOW } else { COL_RED };
            self.fb.draw_line(2, 231, 2, fuel_top, f_col);
            self.fb.draw_line(3, 231, 3, fuel_top, f_col);
        }

        // Engine thrust bar (x=124..154, y=166..172)
        let throt_frac = (flight.throttle as f64 / 1280.0).clamp(0.0, 1.0);
        let throt_x = 124 + (throt_frac * 30.0).round() as i32;
        self.fb.draw_line(throt_x, 166, throt_x, 172, COL_WHITE);

        // Status Lamps
        if flight.theme_active {
            self.fb.set_at(Self::POS_LAMP_THEME_BBC.0, Self::POS_LAMP_THEME_BBC.1, COL_RED);
        }
        if flight.uc_status == 1 {
            self.fb.set_at(Self::POS_LAMP_GEAR_BBC.0, Self::POS_LAMP_GEAR_BBC.1, COL_GREEN);
        }
        if flight.flaps_status == 1 {
            self.fb.set_at(Self::POS_LAMP_FLAPS_BBC.0, Self::POS_LAMP_FLAPS_BBC.1, COL_AMBER);
        }
        if flight.brakes_status == 1 {
            self.fb.set_at(Self::POS_LAMP_BRAKES_BBC.0, Self::POS_LAMP_BRAKES_BBC.1, COL_AMBER);
        }

        // Radar (rcx=140, rcy=200)
        let (rcx, rcy) = Self::POS_RADAR_BBC;
        self.fb.set_at(rcx, rcy, COL_WHITE);
        let radar_scale = 14.0 / 65536.0;
        let rwy_x = (X_OBJECT_HI[1] << 8) | X_OBJECT_LO[1];
        let rwy_z = (Z_OBJECT_HI[1] << 8) | Z_OBJECT_LO[1];
        let r_dx = ((rwy_x - flight.x_plane) as f64 * radar_scale).round() as i32;
        let r_dy = ((rwy_z - flight.z_plane) as f64 * radar_scale).round() as i32;
        if r_dx * r_dx + r_dy * r_dy <= 196 {
            self.fb.set_at(rcx + r_dx, rcy - r_dy, COL_WHITE);
        }

        if flight.theme_active {
            for alien in &flight.aliens {
                if !alien.is_alive {
                    continue;
                }
                let a_dx = ((alien.x - flight.x_plane) as f64 * radar_scale).round() as i32;
                let a_dy = ((alien.z - flight.z_plane) as f64 * radar_scale).round() as i32;
                if a_dx * a_dx + a_dy * a_dy <= 196 {
                    self.fb.set_at(rcx + a_dx, rcy - a_dy, COL_RED);
                }
            }
        }
    }

    fn draw_dial_needle_bbc(&mut self, center: (i32, i32), angle_rad: f64, length: i32, col: (u8, u8, u8)) {
        let (cx, cy) = center;
        let nx = cx + (length as f64 * angle_rad.cos()).round() as i32;
        let ny = cy - (length as f64 * angle_rad.sin()).round() as i32;
        self.fb.draw_line(cx, cy, nx, ny, col);
    }

    pub fn present_bbc_framebuffer(&mut self, ctx: &egui::Context, painter: &egui::Painter, game_rect: Rect) {
        let w = 1024usize;
        let h = 768usize;
        let mut pixels = vec![Color32::BLACK; w * h];
        let scanline_col = Color32::from_rgb(12, 12, 12);

        for hy in 0..h {
            let ly = (hy * Self::LOGICAL_H as usize) / h;
            let is_scanline = self.scanlines_enabled && (hy % 3 == 0);
            let row_off = hy * w;

            for hx in 0..w {
                let lx = (hx * Self::LOGICAL_W as usize) / w;
                let raw = self.fb.get_at(lx as i32, ly as i32);
                let c32 = if is_scanline {
                    scanline_col
                } else {
                    self.tint_rgb(raw)
                };
                pixels[row_off + hx] = c32;
            }
        }

        let img = ColorImage {
            size: [w, h],
            source_size: egui::vec2(w as f32, h as f32),
            pixels,
        };

        let tex = self.bbc_texture.get_or_insert_with(|| {
            ctx.load_texture("bbc_aviator_fb", img.clone(), TextureOptions::NEAREST)
        });
        tex.set(img, TextureOptions::NEAREST);
        painter.image(tex.id(), game_rect, Rect::from_min_max(Pos2::ZERO, Pos2::new(1.0, 1.0)), Color32::WHITE);
    }

    // -------------------------------------------------------------------------
    // NATIVE HI-RES VECTOR MODE (1024x768)
    // -------------------------------------------------------------------------
    #[inline]
    fn map_pt(&self, game_rect: Rect, hx: f32, hy: f32) -> Pos2 {
        let s = game_rect.width() / Self::HI_W;
        Pos2::new(game_rect.left() + hx * s, game_rect.top() + hy * s)
    }

    pub fn render_frame_hires(&mut self, painter: &egui::Painter, game_rect: Rect, flight: &FlightModel) {
        let s = game_rect.width() / Self::HI_W;

        // 1. Black Background
        painter.rect_filled(game_rect, 0.0, Color32::BLACK);

        // Canopy View (0..480 in logical 1024 space)
        let cx_hi = 512.0;
        let cy_hi = 288.0;
        let fov_x = 1638.4;
        let fov_y = 1536.0;

        let roll = (flight.z_plane_angle as f64 * 2.0 * PI) / 65536.0;
        let mut pitch = flight.x_plane_angle;
        if pitch > 32768 {
            pitch -= 65536;
        }
        let pitch_rad = (pitch as f64 * 2.0 * PI) / 65536.0;
        let horizon_y = cy_hi + fov_y * pitch_rad.tan();

        let h_len = 1200.0;
        let dx = h_len * roll.cos();
        let dy = h_len * roll.sin();
        if let Some((x0, y0, x1, y1)) = self.clip_line(
            cx_hi - dx, horizon_y + dy,
            cx_hi + dx, horizon_y - dy,
            0.0, 0.0, 1023.0, 479.0,
        ) {
            painter.line_segment(
                [self.map_pt(game_rect, x0 as f32, y0 as f32), self.map_pt(game_rect, x1 as f32, y1 as f32)],
                Stroke::new((1.5 * s).max(1.0), self.tint_rgb(COL_HORIZON)),
            );
        }

        // 3D Wireframe World
        let body_pts = self.compute_transformed_points(flight);
        let z_near = 15.0;

        for (line_id, &(p_start, p_end)) in LINES.iter().enumerate() {
            if line_id == 0 {
                continue;
            }
            let (Some(&b0_raw), Some(&b1_raw)) = (body_pts.get(&p_start), body_pts.get(&p_end)) else {
                continue;
            };

            let mut b0 = b0_raw;
            let mut b1 = b1_raw;

            if b0.2 <= z_near && b1.2 <= z_near {
                continue;
            }

            if b0.2 < z_near {
                let t = (z_near - b0.2) / (b1.2 - b0.2);
                b0.0 += t * (b1.0 - b0.0);
                b0.1 += t * (b1.1 - b0.1);
                b0.2 = z_near;
            } else if b1.2 < z_near {
                let t = (z_near - b1.2) / (b0.2 - b1.2);
                b1.0 += t * (b0.0 - b1.0);
                b1.1 += t * (b0.1 - b1.1);
                b1.2 = z_near;
            }

            let sx0 = cx_hi + fov_x * (b0.0 / b0.2);
            let sy0 = cy_hi - fov_y * (b0.1 / b0.2);
            let sx1 = cx_hi + fov_x * (b1.0 / b1.2);
            let sy1 = cy_hi - fov_y * (b1.1 / b1.2);

            if let Some((x0, y0, x1, y1)) = self.clip_line(sx0, sy0, sx1, sy1, 0.0, 0.0, 1023.0, 479.0) {
                painter.line_segment(
                    [self.map_pt(game_rect, x0 as f32, y0 as f32), self.map_pt(game_rect, x1 as f32, y1 as f32)],
                    Stroke::new((1.5 * s).max(1.0), self.tint_rgb(COL_WHITE)),
                );
            }
        }

        // Bullets
        for b in &flight.bullets {
            let (bx, by, bz) = flight.matrices.world_to_body(
                (b.x - flight.x_plane) as f64,
                (b.y - flight.y_plane) as f64,
                (b.z - flight.z_plane) as f64,
            );
            if bz > 10 {
                let sx = cx_hi + fov_x * (bx as f64 / bz as f64);
                let sy = cy_hi - fov_y * (by as f64 / bz as f64);
                if (0.0..1024.0).contains(&sx) && (0.0..480.0).contains(&sy) {
                    let pt = self.map_pt(game_rect, sx as f32, sy as f32);
                    painter.circle_filled(pt, 3.0 * s, self.tint_rgb(COL_AMBER));
                    painter.circle_filled(pt, 1.2 * s, Color32::WHITE);
                }
            }
        }

        // Aliens
        if flight.theme_active {
            for alien in &flight.aliens {
                if !alien.is_alive {
                    continue;
                }
                let (ax, ay, az) = flight.matrices.world_to_body(
                    (alien.x - flight.x_plane) as f64,
                    (alien.y - flight.y_plane) as f64,
                    (alien.z - flight.z_plane) as f64,
                );
                if az > 20 {
                    let asx = cx_hi + fov_x * (ax as f64 / az as f64);
                    let asy = cy_hi - fov_y * (ay as f64 / az as f64);
                    if (-100.0..1124.0).contains(&asx) && (-100.0..580.0).contains(&asy) {
                        let size = ((1024.0 * alien.scale as f64 * 16.0) / az as f64).max(6.0);
                        let pts = [
                            (asx, asy - size), (asx + size, asy),
                            (asx, asy + size), (asx - size, asy),
                        ];
                        for i in 0..4 {
                            let (p1, p2) = (pts[i], pts[(i + 1) % 4]);
                            if let Some((x0, y0, x1, y1)) = self.clip_line(p1.0, p1.1, p2.0, p2.1, 0.0, 0.0, 1023.0, 479.0) {
                                painter.line_segment(
                                    [self.map_pt(game_rect, x0 as f32, y0 as f32), self.map_pt(game_rect, x1 as f32, y1 as f32)],
                                    Stroke::new((1.5 * s).max(1.0), self.tint_rgb(COL_GREEN)),
                                );
                            }
                        }
                    }
                }
            }
        }

        // Canopy border line
        painter.line_segment(
            [self.map_pt(game_rect, 0.0, 479.0), self.map_pt(game_rect, 1023.0, 479.0)],
            Stroke::new((2.0 * s).max(1.0), Color32::WHITE),
        );

        // Canopy rivets
        for &(rx, ry) in &[
            (8.0, 8.0), (1016.0, 8.0), (8.0, 472.0), (1016.0, 472.0),
            (256.0, 4.0), (768.0, 4.0), (4.0, 160.0), (1020.0, 160.0), (4.0, 320.0), (1020.0, 320.0),
        ] {
            painter.circle_filled(self.map_pt(game_rect, rx, ry), 3.0 * s, Color32::from_rgb(165, 170, 180));
            painter.circle_filled(self.map_pt(game_rect, rx, ry), 1.0 * s, Color32::WHITE);
        }

        // Reflector Gunsight
        if self.show_gunsights && flight.view_direction == 0 {
            let gx = 512.0;
            let gy = 175.0;
            let gpt = self.map_pt(game_rect, gx, gy);
            painter.circle_filled(gpt, 4.0 * s, self.tint_rgb(COL_AMBER));
            painter.circle_filled(gpt, 1.5 * s, Color32::WHITE);

            for &r_rad in &[32.0, 70.0] {
                painter.circle_stroke(gpt, r_rad * s, Stroke::new((1.5 * s).max(1.0), self.tint_rgb(COL_AMBER)));
            }

            for deg in &[0, 45, 90, 135, 180, 225, 270, 315] {
                let rad = (*deg as f64).to_radians();
                let p0 = self.map_pt(game_rect, gx + 60.0 * rad.cos() as f32, gy + 60.0 * rad.sin() as f32);
                let p1 = self.map_pt(game_rect, gx + 82.0 * rad.cos() as f32, gy + 82.0 * rad.sin() as f32);
                painter.line_segment([p0, p1], Stroke::new((1.5 * s).max(1.0), self.tint_rgb(COL_AMBER)));
            }
        }

        // HUD text alerts
        let font_title = FontId::new(28.0 * s, FontFamily::Monospace);
        let font_med = FontId::new(20.0 * s, FontFamily::Monospace);
        let font_sm = FontId::new(14.0 * s, FontFamily::Monospace);

        if flight.stalling {
            painter.text(self.map_pt(game_rect, 512.0, 40.0), Align2::CENTER_TOP, "STALL", font_title.clone(), Color32::from_rgb(255, 60, 60));
        }
        if flight.g_force_high {
            painter.text(self.map_pt(game_rect, 512.0, 85.0), Align2::CENTER_TOP, "HIGH G", font_med.clone(), self.tint_rgb(COL_AMBER));
        }
        if !flight.score_banner.is_empty() {
            painter.text(self.map_pt(game_rect, 512.0, 14.0), Align2::CENTER_TOP, &flight.score_banner, font_med.clone(), Color32::WHITE);
        }

        let view_names = ["FORWARD", "LEFT", "RIGHT", "REAR"];
        painter.text(
            self.map_pt(game_rect, 24.0, 16.0),
            Align2::LEFT_TOP,
            &format!("VIEW: {}", view_names[flight.view_direction]),
            font_sm.clone(),
            Color32::from_rgb(40, 235, 235),
        );
        painter.text(
            self.map_pt(game_rect, 512.0, 16.0),
            Align2::CENTER_TOP,
            "GRAPHICS: NATIVE HI-RES VECTOR MODE (1024x768)",
            font_sm.clone(),
            Color32::WHITE,
        );

        // 2. Vector Cockpit Dashboard (y0 = 480 .. 768)
        let y0 = Self::CANOPY_H_HI;
        let h = Self::DASH_H_HI;
        let w = Self::HI_W;

        let dash_rect = Rect::from_min_max(self.map_pt(game_rect, 0.0, y0), self.map_pt(game_rect, w, y0 + h));
        painter.rect_filled(dash_rect, 0.0, Color32::from_rgb(14, 16, 22));
        painter.line_segment(
            [self.map_pt(game_rect, 0.0, y0), self.map_pt(game_rect, w, y0)],
            Stroke::new((2.0 * s).max(1.0), Color32::WHITE),
        );

        // Vertical cluster dividers
        for &div_x in &[52.0, 244.0, 436.0, 588.0, 768.0] {
            painter.line_segment(
                [self.map_pt(game_rect, div_x, y0), self.map_pt(game_rect, div_x, y0 + h)],
                Stroke::new((1.0 * s).max(1.0), Color32::from_rgb(35, 38, 48)),
            );
        }

        // Throttle lever (14..38, y0 + 18 .. y0 + h - 18)
        let throt_rect = Rect::from_min_max(self.map_pt(game_rect, 14.0, y0 + 18.0), self.map_pt(game_rect, 38.0, y0 + h - 18.0));
        painter.rect_filled(throt_rect, 0.0, Color32::BLACK);
        painter.rect_stroke(throt_rect, 0.0, Stroke::new((1.0 * s).max(1.0), Color32::WHITE), eframe::egui::StrokeKind::Inside);

        let throt_frac = (flight.throttle as f32 / 1280.0).clamp(0.0, 1.0);
        let fill_h = throt_frac * (throt_rect.height() - 4.0 * s);
        if fill_h > 0.0 {
            let fill_col = if throt_frac > 0.75 { self.tint_rgb(COL_GREEN) } else { self.tint_rgb(COL_AMBER) };
            let fill_r = Rect::from_min_max(
                Pos2::new(throt_rect.left() + 2.0 * s, throt_rect.bottom() - 2.0 * s - fill_h),
                Pos2::new(throt_rect.right() - 2.0 * s, throt_rect.bottom() - 2.0 * s),
            );
            painter.rect_filled(fill_r, 0.0, fill_col);
        }
        for i in 0..5 {
            let ty = throt_rect.bottom() - (i as f32) * (throt_rect.height() / 4.0);
            painter.line_segment(
                [Pos2::new(throt_rect.right(), ty), Pos2::new(throt_rect.right() + 4.0 * s, ty)],
                Stroke::new((1.0 * s).max(1.0), Color32::from_rgb(165, 170, 180)),
            );
        }
        painter.text(self.map_pt(game_rect, 26.0, y0 + h - 16.0), Align2::CENTER_CENTER, "THR", font_sm.clone(), Color32::from_rgb(40, 235, 235));

        // Dial 1: Airspeed Indicator (ASI) (cx=148, cy=y0 + 72, r=54)
        let asi_c = self.map_pt(game_rect, 148.0, y0 + 72.0);
        let dial_r = 54.0 * s;
        self.draw_vector_bezel(painter, asi_c, dial_r);
        painter.text(Pos2::new(asi_c.x, asi_c.y + 18.0 * s), Align2::CENTER_CENTER, "ASI", font_sm.clone(), Color32::from_rgb(40, 235, 235));

        for spd in (0..=400).step_by(40) {
            let frac = spd as f64 / 400.0;
            let ang = (225.0 - frac * 270.0).to_radians();
            let p0 = Pos2::new(asi_c.x + (dial_r - 6.0 * s) * ang.cos() as f32, asi_c.y - (dial_r - 6.0 * s) * ang.sin() as f32);
            let p1 = Pos2::new(asi_c.x + (dial_r - 2.0 * s) * ang.cos() as f32, asi_c.y - (dial_r - 2.0 * s) * ang.sin() as f32);
            painter.line_segment([p0, p1], Stroke::new((1.0 * s).max(1.0), Color32::WHITE));
            if spd == 80 || spd == 160 || spd == 240 || spd == 320 || spd == 400 {
                let lp = Pos2::new(asi_c.x + (dial_r - 16.0 * s) * ang.cos() as f32, asi_c.y - (dial_r - 16.0 * s) * ang.sin() as f32);
                painter.text(lp, Align2::CENTER_CENTER, &(spd / 10).to_string(), FontId::new(10.0 * s, FontFamily::Monospace), Color32::WHITE);
            }
        }
        let airspeed = ((flight.z_velocity_p as f64 * 125.0) / 3072.0).max(0.0);
        let spd_frac = (airspeed / 400.0).min(1.0);
        let spd_angle = (225.0 - spd_frac * 270.0).to_radians();
        self.draw_vector_needle(painter, asi_c, spd_angle, 44.0 * s, 2.0 * s, Color32::WHITE, Some(Color32::from_rgb(252, 242, 32)));

        // Dial 2: Altimeter (ALT) (cx=148, cy=y0 + 204, r=54)
        let alt_c = self.map_pt(game_rect, 148.0, y0 + 204.0);
        self.draw_vector_bezel(painter, alt_c, dial_r);
        painter.text(Pos2::new(alt_c.x, alt_c.y - 24.0 * s), Align2::CENTER_CENTER, "ALT", font_sm.clone(), Color32::from_rgb(40, 235, 235));
        for num in 0..10 {
            let ang = (90.0 - num as f64 * 36.0).to_radians();
            let p0 = Pos2::new(alt_c.x + (dial_r - 6.0 * s) * ang.cos() as f32, alt_c.y - (dial_r - 6.0 * s) * ang.sin() as f32);
            let p1 = Pos2::new(alt_c.x + (dial_r - 2.0 * s) * ang.cos() as f32, alt_c.y - (dial_r - 2.0 * s) * ang.sin() as f32);
            painter.line_segment([p0, p1], Stroke::new((1.0 * s).max(1.0), Color32::WHITE));
            let lp = Pos2::new(alt_c.x + (dial_r - 16.0 * s) * ang.cos() as f32, alt_c.y - (dial_r - 16.0 * s) * ang.sin() as f32);
            painter.text(lp, Align2::CENTER_CENTER, &num.to_string(), FontId::new(10.0 * s, FontFamily::Monospace), Color32::WHITE);
        }
        let alt_feet = (flight.y_plane / 4).max(0);
        let thousands_angle = (90.0 - (alt_feet % 10000) as f64 * 360.0 / 10000.0).to_radians();
        let hundreds_angle = (90.0 - (alt_feet % 1000) as f64 * 360.0 / 1000.0).to_radians();
        self.draw_vector_needle(painter, alt_c, thousands_angle, 28.0 * s, 4.0 * s, Color32::from_rgb(180, 185, 195), None);
        self.draw_vector_needle(painter, alt_c, hundreds_angle, 44.0 * s, 2.0 * s, Color32::WHITE, Some(self.tint_rgb(COL_AMBER)));

        // Dial 3: Artificial Horizon (cx=340, cy=y0 + 72, r=54)
        let ah_c = self.map_pt(game_rect, 340.0, y0 + 72.0);
        self.draw_vector_bezel(painter, ah_c, dial_r);
        let offset_y = (pitch as f64 / 64.0) * 1.5;
        let hx0 = 340.0 - 45.0 * roll.cos();
        let hy0 = (y0 as f64 + 72.0) + offset_y + 45.0 * roll.sin();
        let hx1 = 340.0 + 45.0 * roll.cos();
        let hy1 = (y0 as f64 + 72.0) + offset_y - 45.0 * roll.sin();
        if let Some((x0, y0, x1, y1)) = self.clip_line(
            hx0, hy0, hx1, hy1,
            340.0 - 44.0, (y0 as f64 + 72.0) - 44.0,
            340.0 + 44.0, (y0 as f64 + 72.0) + 44.0,
        ) {
            painter.line_segment(
                [self.map_pt(game_rect, x0 as f32, y0 as f32), self.map_pt(game_rect, x1 as f32, y1 as f32)],
                Stroke::new((2.0 * s).max(1.0), Color32::WHITE),
            );
        }
        // Fixed miniature aircraft symbol
        painter.line_segment(
            [Pos2::new(ah_c.x - 24.0 * s, ah_c.y), Pos2::new(ah_c.x - 8.0 * s, ah_c.y)],
            Stroke::new((2.0 * s).max(1.0), Color32::from_rgb(252, 242, 32)),
        );
        painter.line_segment(
            [Pos2::new(ah_c.x + 8.0 * s, ah_c.y), Pos2::new(ah_c.x + 24.0 * s, ah_c.y)],
            Stroke::new((2.0 * s).max(1.0), Color32::from_rgb(252, 242, 32)),
        );
        painter.circle_filled(ah_c, 3.0 * s, Color32::from_rgb(252, 242, 32));

        if flight.z_plane_angle.abs() > 16384 {
            self.upside_down_flasher = (self.upside_down_flasher + 1) % 8;
            if self.upside_down_flasher < 4 {
                painter.line_segment(
                    [Pos2::new(ah_c.x - 20.0 * s, ah_c.y - 36.0 * s), Pos2::new(ah_c.x + 20.0 * s, ah_c.y - 36.0 * s)],
                    Stroke::new((2.0 * s).max(1.0), Color32::from_rgb(255, 60, 60)),
                );
            }
        }

        // Dial 4: Cardinal Compass (cx=340, cy=y0 + 204, r=54)
        let comp_c = self.map_pt(game_rect, 340.0, y0 + 204.0);
        self.draw_vector_bezel(painter, comp_c, dial_r);
        let cardinals = [
            (0, "N", Color32::from_rgb(255, 60, 60)),
            (90, "E", Color32::from_rgb(252, 242, 32)),
            (180, "S", Color32::WHITE),
            (270, "W", Color32::from_rgb(252, 242, 32)),
        ];
        for (deg, card, col) in cardinals {
            let ang = (90.0 - deg as f64).to_radians();
            let lp = Pos2::new(comp_c.x + (dial_r - 16.0 * s) * ang.cos() as f32, comp_c.y - (dial_r - 16.0 * s) * ang.sin() as f32);
            painter.text(lp, Align2::CENTER_CENTER, card, font_sm.clone(), col);
        }
        let comp_needle_ang = (90.0 - (flight.y_plane_angle as f64 * 360.0 / 65536.0)).to_radians();
        self.draw_vector_needle(painter, comp_c, comp_needle_ang, 42.0 * s, 2.0 * s, Color32::WHITE, Some(Color32::from_rgb(255, 60, 60)));

        // Cluster 4: Control Console (Stick & Rudder) (cx=512, cy=y0 + 130)
        let stick_box = Rect::from_min_max(self.map_pt(game_rect, 452.0, y0 + 16.0), self.map_pt(game_rect, 572.0, y0 + 244.0));
        painter.rect_filled(stick_box, 0.0, Color32::BLACK);
        painter.rect_stroke(stick_box, 0.0, Stroke::new((1.0 * s).max(1.0), Color32::WHITE), eframe::egui::StrokeKind::Inside);

        let stick_cx = stick_box.center().x;
        let stick_cy = stick_box.center().y - 12.0 * s;

        // Subtle crosshair
        painter.line_segment(
            [Pos2::new(stick_cx - 40.0 * s, stick_cy), Pos2::new(stick_cx + 40.0 * s, stick_cy)],
            Stroke::new((1.0 * s).max(1.0), Color32::from_rgb(45, 48, 56)),
        );
        painter.line_segment(
            [Pos2::new(stick_cx, stick_cy - 60.0 * s), Pos2::new(stick_cx, stick_cy + 60.0 * s)],
            Stroke::new((1.0 * s).max(1.0), Color32::from_rgb(45, 48, 56)),
        );

        let stick_pt = Pos2::new(
            stick_cx + (flight.aileron_pos as f32 / 128.0) * 44.0 * s,
            stick_cy + (flight.elevator_pos as f32 / 128.0) * 60.0 * s,
        );
        painter.circle_filled(stick_pt, 5.0 * s, Color32::from_rgb(252, 242, 32));
        painter.circle_filled(stick_pt, 2.0 * s, Color32::WHITE);

        // Rudder bar below stick
        let rud_track = Rect::from_min_max(
            Pos2::new(stick_cx - 40.0 * s, stick_box.bottom() - 36.0 * s),
            Pos2::new(stick_cx + 40.0 * s, stick_box.bottom() - 34.0 * s),
        );
        painter.rect_filled(rud_track, 0.0, Color32::from_rgb(80, 85, 100));
        let rud_pos_x = stick_cx + (flight.rudder_pos as f32 / 128.0) * 36.0 * s;
        let rud_marker = Rect::from_min_max(
            Pos2::new(rud_pos_x - 5.0 * s, stick_box.bottom() - 40.0 * s),
            Pos2::new(rud_pos_x + 5.0 * s, stick_box.bottom() - 30.0 * s),
        );
        painter.rect_filled(rud_marker, 0.0, Color32::from_rgb(40, 235, 235));
        painter.text(Pos2::new(stick_cx, stick_box.bottom() - 14.0 * s), Align2::CENTER_CENTER, "CONTROLS", font_sm.clone(), Color32::from_rgb(40, 235, 235));

        // Dial 5: VSI (cx=676, cy=y0 + 72, r=54)
        let vsi_c = self.map_pt(game_rect, 676.0, y0 + 72.0);
        self.draw_vector_bezel(painter, vsi_c, dial_r);
        painter.text(Pos2::new(vsi_c.x + 18.0 * s, vsi_c.y - 6.0 * s), Align2::CENTER_CENTER, "VSI", font_sm.clone(), Color32::from_rgb(40, 235, 235));
        for tick in -3..=3 {
            let t_ang = (180.0 + tick as f64 * 25.0).to_radians();
            let p0 = Pos2::new(vsi_c.x + (dial_r - 6.0 * s) * t_ang.cos() as f32, vsi_c.y - (dial_r - 6.0 * s) * t_ang.sin() as f32);
            let p1 = Pos2::new(vsi_c.x + (dial_r - 2.0 * s) * t_ang.cos() as f32, vsi_c.y - (dial_r - 2.0 * s) * t_ang.sin() as f32);
            painter.line_segment([p0, p1], Stroke::new((1.0 * s).max(1.0), Color32::WHITE));
        }
        let vsi = (flight.y_velocity * 4).clamp(-2000, 2000);
        let vsi_angle = (180.0 + (vsi as f64 / 2000.0) * 75.0).to_radians();
        self.draw_vector_needle(painter, vsi_c, vsi_angle, 44.0 * s, 2.0 * s, Color32::WHITE, Some(Color32::from_rgb(40, 235, 235)));

        // Dial 6: Turn & Slip (cx=676, cy=y0 + 204, r=54)
        let ts_c = self.map_pt(game_rect, 676.0, y0 + 204.0);
        self.draw_vector_bezel(painter, ts_c, dial_r);
        painter.text(Pos2::new(ts_c.x - 32.0 * s, ts_c.y - 12.0 * s), Align2::CENTER_CENTER, "L", font_sm.clone(), Color32::WHITE);
        painter.text(Pos2::new(ts_c.x + 24.0 * s, ts_c.y - 12.0 * s), Align2::CENTER_CENTER, "R", font_sm.clone(), Color32::WHITE);

        let turn_def = (flight.y_turn as f32 / 32.0).clamp(-32.0, 32.0) * s;
        painter.line_segment(
            [ts_c, Pos2::new(ts_c.x + turn_def, ts_c.y - 38.0 * s)],
            Stroke::new((2.0 * s).max(1.0), Color32::WHITE),
        );

        let slip_def = (flight.x_turn as f32 / 64.0).clamp(-24.0, 24.0) * s;
        let slip_tube = Rect::from_min_max(
            Pos2::new(ts_c.x - 28.0 * s, ts_c.y + 18.0 * s),
            Pos2::new(ts_c.x + 28.0 * s, ts_c.y + 32.0 * s),
        );
        painter.rect_stroke(slip_tube, 0.0, Stroke::new((1.0 * s).max(1.0), Color32::from_rgb(45, 48, 56)), eframe::egui::StrokeKind::Inside);
        painter.circle_filled(Pos2::new(ts_c.x + slip_def, ts_c.y + 25.0 * s), 5.0 * s, Color32::WHITE);

        // Cluster 6: Fuel, Radar & Status Lamps
        // Fuel Bar
        let fuel_box = Rect::from_min_max(self.map_pt(game_rect, 788.0, y0 + 16.0), self.map_pt(game_rect, 1004.0, y0 + 36.0));
        painter.rect_filled(fuel_box, 0.0, Color32::BLACK);
        painter.rect_stroke(fuel_box, 0.0, Stroke::new((1.0 * s).max(1.0), Color32::WHITE), eframe::egui::StrokeKind::Inside);
        let fuel_frac = (flight.fuel as f32 / 65.0).clamp(0.0, 1.0);
        let fuel_w = fuel_frac * (fuel_box.width() - 4.0 * s);
        if fuel_w > 0.0 {
            let col = if fuel_frac > 0.35 {
                self.tint_rgb(COL_GREEN)
            } else if fuel_frac > 0.15 {
                self.tint_rgb(COL_AMBER)
            } else {
                Color32::from_rgb(255, 60, 60)
            };
            let fill_r = Rect::from_min_max(
                Pos2::new(fuel_box.left() + 2.0 * s, fuel_box.top() + 2.0 * s),
                Pos2::new(fuel_box.left() + 2.0 * s + fuel_w, fuel_box.bottom() - 2.0 * s),
            );
            painter.rect_filled(fill_r, 0.0, col);
        }
        painter.text(fuel_box.center(), Align2::CENTER_CENTER, &format!("FUEL: {} GAL", flight.fuel), font_sm.clone(), Color32::WHITE);

        // Radar Scope
        let radar_c = self.map_pt(game_rect, 896.0, y0 + 145.0);
        let radar_r = 68.0 * s;
        let radar_box = Rect::from_min_max(
            Pos2::new(radar_c.x - radar_r - 8.0 * s, radar_c.y - radar_r - 8.0 * s),
            Pos2::new(radar_c.x + radar_r + 8.0 * s, radar_c.y + radar_r + 8.0 * s),
        );
        painter.rect_filled(radar_box, 0.0, Color32::BLACK);
        painter.rect_stroke(radar_box, 0.0, Stroke::new((1.0 * s).max(1.0), Color32::WHITE), eframe::egui::StrokeKind::Inside);
        painter.circle_filled(radar_c, radar_r, Color32::from_rgb(8, 24, 16));
        painter.circle_stroke(radar_c, radar_r, Stroke::new((1.0 * s).max(1.0), self.tint_rgb(COL_GREEN)));
        painter.circle_stroke(radar_c, radar_r * 0.5, Stroke::new((1.0 * s).max(1.0), Color32::from_rgb(20, 60, 35)));
        painter.line_segment(
            [Pos2::new(radar_c.x - radar_r, radar_c.y), Pos2::new(radar_c.x + radar_r, radar_c.y)],
            Stroke::new((1.0 * s).max(1.0), Color32::from_rgb(20, 60, 35)),
        );
        painter.line_segment(
            [Pos2::new(radar_c.x, radar_c.y - radar_r), Pos2::new(radar_c.x, radar_c.y + radar_r)],
            Stroke::new((1.0 * s).max(1.0), Color32::from_rgb(20, 60, 35)),
        );

        // Center aircraft cross
        painter.line_segment([Pos2::new(radar_c.x - 5.0 * s, radar_c.y), Pos2::new(radar_c.x + 5.0 * s, radar_c.y)], Stroke::new((1.0 * s).max(1.0), Color32::WHITE));
        painter.line_segment([Pos2::new(radar_c.x, radar_c.y - 5.0 * s), Pos2::new(radar_c.x, radar_c.y + 5.0 * s)], Stroke::new((1.0 * s).max(1.0), Color32::WHITE));

        let radar_scale = radar_r / 65536.0;
        let rwy_x = (X_OBJECT_HI[1] << 8) | X_OBJECT_LO[1];
        let rwy_z = (Z_OBJECT_HI[1] << 8) | Z_OBJECT_LO[1];
        let rx = radar_c.x + (rwy_x - flight.x_plane) as f32 * radar_scale;
        let ry = radar_c.y - (rwy_z - flight.z_plane) as f32 * radar_scale;
        if (rx - radar_c.x).powi(2) + (ry - radar_c.y).powi(2) <= radar_r * radar_r {
            painter.circle_filled(Pos2::new(rx, ry), 3.0 * s, Color32::WHITE);
        }

        if flight.theme_active {
            for alien in &flight.aliens {
                if !alien.is_alive {
                    continue;
                }
                let ax = radar_c.x + (alien.x - flight.x_plane) as f32 * radar_scale;
                let ay = radar_c.y - (alien.z - flight.z_plane) as f32 * radar_scale;
                if (ax - radar_c.x).powi(2) + (ay - radar_c.y).powi(2) <= radar_r * radar_r {
                    painter.circle_filled(Pos2::new(ax, ay), 4.0 * s, Color32::from_rgb(255, 60, 60));
                }
            }
        }
        painter.text(Pos2::new(radar_c.x, radar_box.bottom() + 10.0 * s), Align2::CENTER_CENTER, "RADAR 25 MI", font_sm.clone(), self.tint_rgb(COL_GREEN));

        // Status Lamps row below radar (U, F, B, T)
        let lamps = [
            ("U", flight.uc_status == 1, Color32::from_rgb(32, 232, 40)),
            ("F", flight.flaps_status == 1, self.tint_rgb(COL_AMBER)),
            ("B", flight.brakes_status == 1, self.tint_rgb(COL_AMBER)),
            ("T", flight.theme_active, Color32::from_rgb(255, 60, 60)),
        ];
        for (i, (lbl, active, col)) in lamps.iter().enumerate() {
            let lx = 788.0 + (i as f32) * 44.0;
            let lr = Rect::from_min_max(self.map_pt(game_rect, lx, y0 + 246.0), self.map_pt(game_rect, lx + 36.0, y0 + 270.0));
            let bg = if *active { *col } else { Color32::from_rgb(21, 22, 29) };
            let border = if *active { Color32::WHITE } else { Color32::from_rgb(46, 49, 62) };
            let text_col = if *active { Color32::BLACK } else { Color32::from_rgb(140, 145, 160) };

            painter.rect_filled(lr, 0.0, bg);
            painter.rect_stroke(lr, 0.0, Stroke::new((1.0 * s).max(1.0), border), eframe::egui::StrokeKind::Inside);
            painter.text(lr.center(), Align2::CENTER_CENTER, *lbl, font_sm.clone(), text_col);
        }
    }

    fn draw_vector_bezel(&self, painter: &egui::Painter, c: Pos2, r: f32) {
        painter.circle_filled(c, r + 4.0, Color32::from_rgb(35, 38, 48));
        painter.circle_filled(c, r, Color32::BLACK);
        painter.circle_stroke(c, r, Stroke::new(1.5, Color32::WHITE));
    }

    fn draw_vector_needle(
        &self,
        painter: &egui::Painter,
        c: Pos2,
        angle_rad: f64,
        length: f32,
        width: f32,
        col: Color32,
        tip_col: Option<Color32>,
    ) {
        let cos_a = angle_rad.cos() as f32;
        let sin_a = angle_rad.sin() as f32;
        let tip = Pos2::new(c.x + length * cos_a, c.y - length * sin_a);

        if let Some(tc) = tip_col {
            let mid = Pos2::new(c.x + length * 0.7 * cos_a, c.y - length * 0.7 * sin_a);
            painter.line_segment([c, mid], Stroke::new(width, col));
            painter.line_segment([mid, tip], Stroke::new(width, tc));
        } else {
            painter.line_segment([c, tip], Stroke::new(width, col));
        }

        painter.circle_filled(c, 5.0, Color32::from_rgb(45, 48, 56));
        painter.circle_filled(c, 2.0, Color32::WHITE);
    }
}
