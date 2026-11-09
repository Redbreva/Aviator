//! Flight Dynamics and World Simulation for Acornsoft AVIATOR (Model B).
//! Accurately replicates Geoff Crammond's 6DOF aerodynamic physics engine,
//! undercarriage spring simulation, stall dynamics, engine throttle,
//! twin machine guns, The Theme (alien invasion), skill zones, and landing logic.

#![allow(dead_code)]

use crate::cpu6502_math::RotationMatrices;
use crate::world_data::{
    SKILL_ZONE_HI, SKILL_ZONE_LO, SKILL_ZONE_SIZE,
    X_OBJECT_HI, X_OBJECT_LO, Y_OBJECT_HI, Y_OBJECT_LO, Z_OBJECT_HI, Z_OBJECT_LO,
};

#[derive(Clone, Debug)]
pub struct Bullet {
    pub x: i64,
    pub y: i64,
    pub z: i64,
    pub dx: i64,
    pub dy: i64,
    pub dz: i64,
    pub life: i32,
}

#[derive(Clone, Debug)]
pub struct Alien {
    pub object_id: usize,
    pub state: i32,
    pub slot: i32,
    pub scale: i32,
    pub is_alive: bool,
    pub x: i64,
    pub y: i64,
    pub z: i64,
    pub dx: i64,
    pub dy: i64,
    pub dz: i64,
}

pub struct FlightModel {
    pub matrices: RotationMatrices,

    // World position of Spitfire
    pub x_plane: i64,
    pub y_plane: i64,
    pub z_plane: i64,
    pub x_plane_accum: f64,
    pub y_plane_accum: f64,
    pub z_plane_accum: f64,
    pub authentic_fps: bool,

    // Linear world velocity
    pub x_velocity: i64,
    pub y_velocity: i64,
    pub z_velocity: i64,
    pub x_velocity_accum: f64,
    pub y_velocity_accum: f64,
    pub z_velocity_accum: f64,

    // Plane-relative velocity
    pub x_velocity_p: i64,
    pub y_velocity_p: i64,
    pub z_velocity_p: i64,

    // Acceleration vectors
    pub dx_velocity: i64,
    pub dy_velocity: i64,
    pub dz_velocity: i64,

    // Angular orientation (16-bit angles: 0..65535)
    pub x_plane_angle: i64,
    pub y_plane_angle: i64,
    pub z_plane_angle: i64,
    pub x_angle_accum: f64,
    pub y_angle_accum: f64,
    pub z_angle_accum: f64,

    // Angular turn rates
    pub x_turn: i64,
    pub y_turn: i64,
    pub z_turn: i64,
    pub x_turn_accum: f64,
    pub y_turn_accum: f64,
    pub z_turn_accum: f64,

    pub dx_turn: i64,
    pub dy_turn: i64,
    pub dz_turn: i64,

    // Control surfaces (-128..+127)
    pub elevator_pos: i64,
    pub rudder_pos: i64,
    pub aileron_pos: i64,

    // Engine & Aircraft systems
    pub engine_status: i32, // 0: Off, 1: Running
    pub throttle: i64,      // 0..1280
    pub engine_rpm: i32,    // 0..31
    pub fuel: i32,          // 0..65
    pub fuel_accumulator: f64,
    pub refuel_accumulator: f64,
    pub uc_status: i32,     // 1: Down, 0: Up
    pub flaps_status: i32,  // 0: Up, 1: Down
    pub brakes_status: i32, // 1: On, 0: Off

    // Flight conditions
    pub on_ground: i32, // 1: Ground, 0: Airborne
    pub stalling: bool,
    pub g_force_high: bool,
    pub crashed: bool,
    pub crash_reason: String,
    pub reached_512ft: bool,
    pub landing_status: i32,
    pub touchdown_squeal: bool,

    // View direction: 0: Ahead, 1: Left, 2: Right, 3: Rear
    pub view_direction: usize,

    // Turbulence
    pub turbulence: i64,

    // Bullets & Alien invasion
    pub bullets: Vec<Bullet>,
    pub gun_timer: i32,

    pub theme_active: bool,
    pub alien_wave: i32,
    pub alien_speed: i64,
    pub aliens: Vec<Alien>,
    pub alien_spawn_timer: i32,
    pub alien_update_timer: i32,
    pub alien_destroyed_count: i32,
    pub too_late: bool,

    // Score & Banner
    pub score: i64,
    pub high_score: i64,
    pub score_display_timer: i32,
    pub score_banner: String,
}

impl Default for FlightModel {
    fn default() -> Self {
        Self::new()
    }
}

impl FlightModel {
    pub const GROUND_Y: i64 = 0;
    pub const RUNWAY_WIDTH: i64 = 256;
    pub const RUNWAY_LENGTH: i64 = 24 * 256; // 6144
    pub const MAX_FUEL: i32 = 65;
    pub const ACORNSVILLE_X: i64 = 20 * 256;
    pub const ACORNSVILLE_Z: i64 = 30 * 256;

    pub fn new() -> Self {
        let mut model = Self {
            matrices: RotationMatrices::new(),
            x_plane: 0,
            y_plane: 0,
            z_plane: 0,
            x_plane_accum: 0.0,
            y_plane_accum: 0.0,
            z_plane_accum: 0.0,
            authentic_fps: false,
            x_velocity: 0,
            y_velocity: 0,
            z_velocity: 0,
            x_velocity_accum: 0.0,
            y_velocity_accum: 0.0,
            z_velocity_accum: 0.0,
            x_velocity_p: 0,
            y_velocity_p: 0,
            z_velocity_p: 0,
            dx_velocity: 0,
            dy_velocity: 0,
            dz_velocity: 0,
            x_plane_angle: 0,
            y_plane_angle: 0,
            z_plane_angle: 0,
            x_angle_accum: 0.0,
            y_angle_accum: 0.0,
            z_angle_accum: 0.0,
            x_turn: 0,
            y_turn: 0,
            z_turn: 0,
            x_turn_accum: 0.0,
            y_turn_accum: 0.0,
            z_turn_accum: 0.0,
            dx_turn: 0,
            dy_turn: 0,
            dz_turn: 0,
            elevator_pos: 0,
            rudder_pos: 0,
            aileron_pos: 0,
            engine_status: 0,
            throttle: 0,
            engine_rpm: 0,
            fuel: Self::MAX_FUEL,
            fuel_accumulator: 0.0,
            refuel_accumulator: 0.0,
            uc_status: 1,
            flaps_status: 0,
            brakes_status: 1,
            on_ground: 1,
            stalling: false,
            g_force_high: false,
            crashed: false,
            crash_reason: String::new(),
            reached_512ft: false,
            landing_status: 0x40,
            touchdown_squeal: false,
            view_direction: 0,
            turbulence: 0,
            bullets: Vec::new(),
            gun_timer: 0,
            theme_active: false,
            alien_wave: 1,
            alien_speed: 12,
            aliens: Vec::new(),
            alien_spawn_timer: 0,
            alien_update_timer: 0,
            alien_destroyed_count: 0,
            too_late: false,
            score: 0,
            high_score: 0,
            score_display_timer: 0,
            score_banner: String::new(),
        };
        model.reset();
        model
    }

    pub fn reset(&mut self) {
        let rwy_x = (X_OBJECT_HI[1] << 8) | X_OBJECT_LO[1];
        let rwy_y = (Y_OBJECT_HI[1] << 8) | Y_OBJECT_LO[1];
        let rwy_z = (Z_OBJECT_HI[1] << 8) | Z_OBJECT_LO[1];

        self.x_plane = rwy_x + 127;
        self.y_plane = rwy_y + 10;
        self.z_plane = rwy_z + 1024;
        self.x_plane_accum = self.x_plane as f64;
        self.y_plane_accum = self.y_plane as f64;
        self.z_plane_accum = self.z_plane as f64;
        self.authentic_fps = false;

        self.x_velocity = 0;
        self.y_velocity = 0;
        self.z_velocity = 0;
        self.x_velocity_accum = 0.0;
        self.y_velocity_accum = 0.0;
        self.z_velocity_accum = 0.0;

        self.x_velocity_p = 0;
        self.y_velocity_p = 0;
        self.z_velocity_p = 0;

        self.dx_velocity = 0;
        self.dy_velocity = 0;
        self.dz_velocity = 0;

        self.x_plane_angle = 0;
        self.y_plane_angle = 0;
        self.z_plane_angle = 0;
        self.x_angle_accum = 0.0;
        self.y_angle_accum = 0.0;
        self.z_angle_accum = 0.0;

        self.x_turn = 0;
        self.y_turn = 0;
        self.z_turn = 0;
        self.x_turn_accum = 0.0;
        self.y_turn_accum = 0.0;
        self.z_turn_accum = 0.0;

        self.dx_turn = 0;
        self.dy_turn = 0;
        self.dz_turn = 0;

        self.elevator_pos = 0;
        self.rudder_pos = 0;
        self.aileron_pos = 0;

        self.engine_status = 0;
        self.throttle = 0;
        self.engine_rpm = 0;
        self.fuel = Self::MAX_FUEL;
        self.fuel_accumulator = 0.0;
        self.refuel_accumulator = 0.0;
        self.uc_status = 1;
        self.flaps_status = 0;
        self.brakes_status = 1;

        self.on_ground = 1;
        self.stalling = false;
        self.g_force_high = false;
        self.crashed = false;
        self.crash_reason.clear();
        self.reached_512ft = false;
        self.landing_status = 0x40;
        self.touchdown_squeal = false;

        self.view_direction = 0;
        self.turbulence = 0;
        self.bullets.clear();
        self.gun_timer = 0;

        self.theme_active = false;
        self.alien_wave = 1;
        self.alien_speed = 12;
        self.aliens.clear();
        self.alien_spawn_timer = 0;
        self.alien_update_timer = 0;
        self.alien_destroyed_count = 0;
        self.too_late = false;

        self.score = 0;
        self.score_display_timer = 0;
        self.score_banner.clear();

        self.update_matrices();
    }

    pub fn update_matrices(&mut self) {
        self.matrices.compute(self.x_plane_angle, self.y_plane_angle, self.z_plane_angle);
    }

    // -------------------------------------------------------------------------
    // Flight Controls
    // -------------------------------------------------------------------------
    pub fn set_elevator(&mut self, val: i64) {
        self.elevator_pos = val.clamp(-128, 127);
    }

    pub fn set_ailerons(&mut self, val: i64) {
        self.aileron_pos = val.clamp(-128, 127);
    }

    pub fn set_rudder(&mut self, val: i64) {
        self.rudder_pos = val.clamp(-128, 127);
    }

    pub fn center_rudder(&mut self) {
        self.rudder_pos = 0;
    }

    pub fn adjust_throttle(&mut self, delta: i64) {
        if self.engine_status == 0 {
            return;
        }
        self.throttle = (self.throttle + delta).clamp(0, 1280);
        self.engine_rpm = ((self.throttle / 40) as i32).min(31);
    }

    pub fn toggle_engine(&mut self) -> bool {
        if self.fuel <= 0 {
            self.engine_status = 0;
            self.throttle = 0;
            self.engine_rpm = 0;
            return false;
        }

        if self.engine_status == 0 {
            self.engine_status = 1;
            if self.throttle == 0 {
                self.throttle = 200; // Idle
            }
            self.engine_rpm = ((self.throttle / 40) as i32).min(31);
        } else {
            self.engine_status = 0;
            self.throttle = 0;
            self.engine_rpm = 0;
        }
        self.engine_status != 0
    }

    pub fn toggle_undercarriage(&mut self) -> bool {
        if self.on_ground != 0 && self.uc_status == 1 {
            return true;
        }
        self.uc_status = 1 - self.uc_status;
        self.uc_status != 0
    }

    pub fn toggle_flaps(&mut self) -> bool {
        self.flaps_status = 1 - self.flaps_status;
        self.flaps_status != 0
    }

    pub fn toggle_brakes(&mut self) -> bool {
        self.brakes_status = 1 - self.brakes_status;
        self.brakes_status != 0
    }

    pub fn cycle_view(&mut self) -> usize {
        self.view_direction = (self.view_direction + 1) % 4;
        self.view_direction
    }

    pub fn get_view_name(&self) -> &'static str {
        match self.view_direction {
            0 => "Forward",
            1 => "Left",
            2 => "Right",
            3 => "Rear",
            _ => "Forward",
        }
    }

    // -------------------------------------------------------------------------
    // Weapons & The Theme
    // -------------------------------------------------------------------------
    pub fn trigger_guns(&mut self) -> bool {
        if self.gun_timer > 0 {
            return false;
        }

        if self.on_ground != 0 && self.brakes_status == 1 && self.engine_status == 0 && !self.theme_active {
            self.start_theme();
            return true;
        }

        let bullet_speed = 3200.0;
        let (bx, by, bz) = self.matrices.body_to_world(0.0, 0.0, bullet_speed);

        // Left wing gun
        let (lx, ly, lz) = self.matrices.body_to_world(-40.0, -10.0, 20.0);
        self.bullets.push(Bullet {
            x: self.x_plane + lx,
            y: self.y_plane + ly,
            z: self.z_plane + lz,
            dx: self.x_velocity + bx,
            dy: self.y_velocity + by,
            dz: self.z_velocity + bz,
            life: 18,
        });

        // Right wing gun
        let (rx, ry, rz) = self.matrices.body_to_world(40.0, -10.0, 20.0);
        self.bullets.push(Bullet {
            x: self.x_plane + rx,
            y: self.y_plane + ry,
            z: self.z_plane + rz,
            dx: self.x_velocity + bx,
            dy: self.y_velocity + by,
            dz: self.z_velocity + bz,
            life: 18,
        });

        self.gun_timer = 3;
        true
    }

    pub fn start_theme(&mut self) {
        self.theme_active = true;
        self.aliens.clear();
        self.alien_destroyed_count = 0;
        self.too_late = false;
        self.show_score_banner("THE THEME: DEFEND ACORNSVILLE!", 60);

        for i in 0..8 {
            let obj_id = 16 + i;
            let ox = (X_OBJECT_HI[obj_id] << 8) | X_OBJECT_LO[obj_id];
            let oy = (Y_OBJECT_HI[obj_id] << 8) | Y_OBJECT_LO[obj_id];
            let oz = (Z_OBJECT_HI[obj_id] << 8) | Z_OBJECT_LO[obj_id];
            self.aliens.push(Alien {
                object_id: obj_id,
                state: 0,
                slot: 30,
                scale: 1,
                is_alive: true,
                x: ox,
                y: oy,
                z: oz,
                dx: 0,
                dy: 0,
                dz: 0,
            });
        }
    }

    pub fn update_bullets(&mut self) {
        let bullets = std::mem::take(&mut self.bullets);
        let mut active_bullets = Vec::new();
        let mut exploded_aliens = Vec::new();

        for mut b in bullets {
            b.x += b.dx >> 8;
            b.y += b.dy >> 8;
            b.z += b.dz >> 8;
            b.life -= 1;

            if b.y <= Self::GROUND_Y {
                continue;
            }

            let mut hit = false;
            if self.theme_active {
                for (alien_idx, alien) in self.aliens.iter().enumerate() {
                    if !alien.is_alive {
                        continue;
                    }
                    let dist_sq = (b.x - alien.x).pow(2) + (b.y - alien.y).pow(2) + (b.z - alien.z).pow(2);
                    let hit_radius = (120 * alien.scale) as i64;
                    if dist_sq < hit_radius * hit_radius {
                        hit = true;
                        exploded_aliens.push(alien_idx);
                        break;
                    }
                }
            }

            if !hit && b.life > 0 {
                active_bullets.push(b);
            }
        }
        self.bullets = active_bullets;

        for alien_idx in exploded_aliens {
            self.explode_alien(alien_idx);
        }
    }

    pub fn explode_alien(&mut self, alien_idx: usize) {
        self.aliens[alien_idx].is_alive = false;
        self.alien_destroyed_count += 1;

        let state = self.aliens[alien_idx].state;
        let scale = self.aliens[alien_idx].scale;
        let pts = if state == 0 {
            100
        } else if state < 22 {
            200 * scale.min(4) as i64
        } else {
            1000
        };

        self.add_score(pts, &format!("ALIEN DESTROYED +{}", pts));

        let dist = (((self.x_plane - self.aliens[alien_idx].x).pow(2)
            + (self.y_plane - self.aliens[alien_idx].y).pow(2)
            + (self.z_plane - self.aliens[alien_idx].z).pow(2)) as f64)
            .sqrt();

        if dist < 4000.0 {
            let shock = (1920.0 * (1.0 - dist / 4000.0)).round() as i64;
            self.turbulence = self.turbulence.max(shock);
        }

        if self.alien_destroyed_count >= 8 {
            self.add_score(500, "WAVE CLEARED! BONUS +500");
            self.alien_wave += 1;
            self.alien_speed += 4;
            self.start_theme();
        }
    }

    pub fn update_theme(&mut self) {
        if !self.theme_active || self.crashed || self.too_late {
            return;
        }

        self.alien_update_timer += 1;
        if self.alien_update_timer < 4 {
            return;
        }
        self.alien_update_timer = 0;

        let mut feeding_count = 0;
        let mut has_flying = false;

        for alien in &mut self.aliens {
            if !alien.is_alive {
                continue;
            }

            if alien.slot == 31 || alien.slot == 32 {
                feeding_count += 1;
                alien.state += 1;
                if alien.state == 6 || alien.state == 12 || alien.state == 18 {
                    alien.scale = (alien.scale * 2).min(8);
                }
                if alien.state >= 22 && !has_flying {
                    alien.slot = 33;
                    alien.state = 23;
                    has_flying = true;
                }
            } else if alien.slot == 33 {
                has_flying = true;
                alien.state += 1;

                let dx = Self::ACORNSVILLE_X - alien.x;
                let dz = Self::ACORNSVILLE_Z - alien.z;
                let dist = ((dx * dx + dz * dz) as f64).sqrt();

                if dist < 300.0 {
                    self.too_late = true;
                    self.show_score_banner("TOO LATE! ACORNSVILLE DESTROYED", 80);
                    return;
                }

                let speed = (self.alien_speed * 16) as f64;
                alien.dx = ((dx as f64 / dist.max(1.0)) * speed).round() as i64;
                alien.dz = ((dz as f64 / dist.max(1.0)) * speed).round() as i64;
                alien.dy = if alien.y < 1200 { 10 } else { 0 };

                alien.x += alien.dx;
                alien.y += alien.dy;
                alien.z += alien.dz;
            }
        }

        for alien in &mut self.aliens {
            if alien.is_alive && alien.state == 0 && feeding_count < 2 {
                alien.slot = if feeding_count == 0 { 31 } else { 32 };
                alien.state = 1;
                feeding_count += 1;
            }
        }
    }

    // -------------------------------------------------------------------------
    // Aerodynamic Physics Engine
    // -------------------------------------------------------------------------
    pub fn update_physics(&mut self) {
        if self.crashed {
            return;
        }

        if self.gun_timer > 0 {
            self.gun_timer -= 1;
        }

        self.update_bullets();
        self.update_theme();
        self.check_flying_skills();

        let y_plane_hi = (self.y_plane >> 8).clamp(0, 127);
        let air_density = (16_i64).max((255 - y_plane_hi) * 2);

        // Part 1: Gravity vector and undercarriage springs
        let mut y_gravity = -512;
        if self.on_ground != 0 && self.uc_status == 1 && self.dy_velocity < 0 {
            y_gravity = -512 - (self.dy_velocity / 2 + 1);
        }

        let (_gx, gy, _gz) = self.matrices.pitch_roll_rotate(0.0, y_gravity as f64, 0.0);

        // Part 2: Body relative velocity
        let (bx, by, bz) = self.matrices.world_to_body(
            self.x_velocity as f64,
            self.y_velocity as f64,
            self.z_velocity as f64,
        );
        self.x_velocity_p = bx;
        self.y_velocity_p = by;
        self.z_velocity_p = bz;

        let forward_speed = self.z_velocity_p;
        let vertical_speed_p = self.y_velocity_p;
        let side_speed_p = self.x_velocity_p;

        if self.y_plane >= 512 * 8 {
            self.reached_512ft = true;
        }

        // Part 2b: Stall detection
        let ground_level = if self.uc_status == 1 { 10 } else { 5 };
        let stall_threshold = vertical_speed_p.abs() * 4;
        let was_stalling = self.stalling;

        if self.on_ground != 0 || self.y_plane <= ground_level {
            self.stalling = false;
        } else if self.stalling {
            if (forward_speed >> 8) >= 11 && forward_speed > stall_threshold {
                self.stalling = false;
            }
        } else if forward_speed <= stall_threshold && self.y_plane > ground_level {
            self.stalling = true;
        }

        if self.stalling && !was_stalling && self.y_plane > 160 {
            let wing_drop = if self.y_turn >= 0 { 320 } else { -320 };
            self.z_turn += wing_drop;
        }

        // Part 2c: Aerodynamic Moments & Forces
        let mut x_moments = vertical_speed_p * 2 - ((self.x_turn * 250) >> 8);
        let y_moments = side_speed_p * 2 - ((self.y_turn * 250) >> 8);
        let z_moments = -self.z_turn * 2;

        let x_lift_drag = side_speed_p * 8;
        let y_lift_drag = vertical_speed_p * 8;
        let z_lift_drag = forward_speed * 2;

        let z_slip_moment = x_lift_drag;

        let mut y_flaps_lift = 0;
        if z_lift_drag > 0 {
            if self.flaps_status == 0 {
                x_moments += (z_lift_drag * 8) >> 8;
            } else {
                x_moments -= (z_lift_drag * 4) >> 8;
                y_flaps_lift = z_lift_drag;
            }
        }

        // Primary Flight Controls
        let x_controls = (z_lift_drag * self.elevator_pos) >> 8;
        let y_controls = (z_lift_drag * self.rudder_pos) >> 8;
        let z_controls = (z_lift_drag * self.aileron_pos) >> 8;

        // Scaling factors
        let y_lift_factor = if self.stalling { 39 } else { 156 };
        let mut z_drag_factor = 22;
        if self.uc_status == 1 {
            z_drag_factor += 10;
        }
        if self.flaps_status == 1 {
            z_drag_factor += 200;
        }
        if self.engine_status == 1 {
            z_drag_factor += 20;
        }

        let g_limit = if self.stalling { 53 } else { 13 };
        self.g_force_high = (y_lift_drag >> 8).abs() >= g_limit;

        let x_moments_sc = (x_moments * 212) >> 8;
        let y_moments_sc = (y_moments * 201) >> 10;
        let z_moments_sc = (z_moments * 204) >> 9;

        let x_lift_sc = (x_lift_drag * 176) >> 7;
        let y_lift_sc = (y_lift_drag * y_lift_factor) >> 4;
        let z_drag_sc = (z_lift_drag * z_drag_factor) >> 8;

        let z_slip_sc = (z_slip_moment * 40) >> 13;
        let y_flaps_sc = if self.flaps_status != 0 {
            (y_flaps_lift * 152) >> 6
        } else {
            0
        };

        let mut x_ctrl_sc = (x_controls * 255) >> 9;
        let mut y_ctrl_sc = (y_controls * 141) >> 10;
        let mut z_ctrl_sc = (z_controls * 190) >> 10;

        if self.turbulence > 0 {
            let half = (self.turbulence / 2) as i32;
            if half > 0 {
                let r1 = fastrand::i32(-half..=half) as i64;
                let r2 = fastrand::i32(-half..=half) as i64;
                let r3 = fastrand::i32(-half..=half) as i64;
                x_ctrl_sc += r1;
                y_ctrl_sc += r2;
                z_ctrl_sc += r3;
            }
            self.turbulence = (self.turbulence - 40).max(0);
        }

        // Turning rates
        self.dx_turn = x_moments_sc + x_ctrl_sc + (gy >> 4);
        self.dy_turn = y_moments_sc + y_ctrl_sc;
        self.dz_turn = z_moments_sc + z_ctrl_sc - z_slip_sc;

        // Thrust
        let throt_sc = if self.throttle >= 1024 {
            self.throttle * 2
        } else {
            self.throttle
        };
        let thrust = if self.engine_status != 0 {
            (throt_sc * air_density) >> 8
        } else {
            0
        };

        let x_linear = -x_lift_sc;
        let y_linear = y_flaps_sc - y_lift_sc;
        let mut z_linear = thrust - z_drag_sc;

        // Ground Handling
        if self.on_ground != 0 {
            if forward_speed.abs() >= 20 {
                self.y_turn += self.rudder_pos * 4;
            }

            self.dz_turn = 0;
            self.z_turn = 0;
            self.z_plane_angle = 0;
            self.z_angle_accum = 0.0;

            if self.brakes_status == 1 {
                z_linear -= 400;
            } else {
                z_linear -= 20;
            }

            if self.uc_status == 1 {
                if forward_speed.abs() < 500 && self.elevator_pos <= 0 {
                    self.x_plane_angle = 0;
                    self.x_turn = 0;
                    self.dx_turn = 0;
                    self.x_angle_accum = 0.0;
                } else if self.x_plane_angle < 0 || self.x_plane_angle > 32768 {
                    self.x_plane_angle = 0;
                    self.x_turn = 0;
                    self.x_angle_accum = 0.0;
                } else if self.x_plane_angle > 1792 {
                    self.x_plane_angle = 1792;
                    self.x_turn = 0;
                    self.x_angle_accum = 1792.0;
                }
            } else if self.x_plane_angle < 0 || self.x_plane_angle > 32768 {
                self.x_plane_angle = 0;
                self.x_turn = 0;
                self.x_angle_accum = 0.0;
            }

            if forward_speed <= 10 && thrust == 0 {
                self.z_velocity = 0;
                self.z_velocity_accum = 0.0;
                self.x_velocity = 0;
                self.x_velocity_accum = 0.0;
                self.landing_status = 0x40;

                if self.engine_status == 0 && self.brakes_status == 1 && self.is_on_runway() && self.fuel < Self::MAX_FUEL {
                    self.refuel_accumulator += 1.0 / 19.2;
                    if self.refuel_accumulator >= 1.0 {
                        let inc = self.refuel_accumulator as i32;
                        self.fuel = (self.fuel + inc).min(Self::MAX_FUEL);
                        self.refuel_accumulator -= inc as f64;
                    }
                }
            }
        }

        // Linear forces into world coordinates (Matrix 2)
        let (world_fx, mut world_fy, world_fz) = self.matrices.body_to_world(
            x_linear as f64,
            y_linear as f64,
            z_linear as f64,
        );

        world_fy -= 4096;

        self.dx_velocity = world_fx * 2;
        self.dy_velocity = world_fy * 2;
        self.dz_velocity = world_fz * 2;

        let dt_scale = if !self.authentic_fps { 12.5 / 60.0 } else { 1.0 };

        self.x_velocity_accum += (self.dx_velocity as f64 * dt_scale) / 256.0;
        self.y_velocity_accum += (self.dy_velocity as f64 * dt_scale) / 256.0;
        self.z_velocity_accum += (self.dz_velocity as f64 * dt_scale) / 256.0;
        self.x_velocity = self.x_velocity_accum.round() as i64;
        self.y_velocity = self.y_velocity_accum.round() as i64;
        self.z_velocity = self.z_velocity_accum.round() as i64;

        self.x_turn_accum += self.dx_turn as f64 * dt_scale;
        self.y_turn_accum += self.dy_turn as f64 * dt_scale;
        self.z_turn_accum += self.dz_turn as f64 * dt_scale;
        self.x_turn = self.x_turn_accum.round() as i64;
        self.y_turn = self.y_turn_accum.round() as i64;
        self.z_turn = self.z_turn_accum.round() as i64;

        let (rx, ry, rz) = self.matrices.roll_rotate(
            self.x_turn as f64,
            self.y_turn as f64,
            self.z_turn as f64,
        );

        self.x_angle_accum += (rx as f64 * 0.25) * dt_scale;
        self.y_angle_accum += (ry as f64 * 0.50) * dt_scale;
        self.z_angle_accum += (rz as f64 * 1.50) * dt_scale;
        self.x_plane_angle = (self.x_angle_accum.round() as i64) & 0xFFFF;
        self.y_plane_angle = (self.y_angle_accum.round() as i64) & 0xFFFF;
        self.z_plane_angle = (self.z_angle_accum.round() as i64) & 0xFFFF;

        self.x_plane_accum += (self.x_velocity as f64 * dt_scale) / 256.0;
        self.y_plane_accum += (self.y_velocity as f64 * dt_scale) / 256.0;
        self.z_plane_accum += (self.z_velocity as f64 * dt_scale) / 256.0;

        self.x_plane = self.x_plane_accum.round() as i64;
        self.y_plane = self.y_plane_accum.round() as i64;
        self.z_plane = self.z_plane_accum.round() as i64;

        // Ground contact & touchdown
        self.touchdown_squeal = false;
        let ground_level = if self.uc_status == 1 { 10 } else { 5 };
        if self.y_plane_accum <= ground_level as f64 {
            self.y_plane = ground_level;
            self.y_plane_accum = ground_level as f64;
            if self.on_ground == 0 {
                self.process_touchdown();
            }
            if self.y_velocity < 0 {
                self.y_velocity = 0;
                self.y_velocity_accum = 0.0;
            }
            self.on_ground = 1;
            self.stalling = false;
        } else {
            self.on_ground = 0;
        }

        // Automatic flap retraction at high airspeed (> 160 mph)
        if forward_speed > 160 * 32 && self.flaps_status == 1 {
            self.flaps_status = 0;
        }

        // Fuel consumption
        if self.engine_status == 1 && self.throttle > 0 {
            let fuel_delta = (self.throttle.max(1) as f64 / (16.0 * 65536.0)) * (12.5 / 60.0);
            self.fuel_accumulator += fuel_delta;
            if self.fuel_accumulator >= 1.0 {
                let drain = self.fuel_accumulator as i32;
                self.fuel = (self.fuel - drain).max(0);
                self.fuel_accumulator -= drain as f64;
                if self.fuel == 0 {
                    self.engine_status = 0;
                    self.throttle = 0;
                    self.engine_rpm = 0;
                }
            }
        }

        self.update_matrices();
    }

    pub fn process_touchdown(&mut self) {
        let descent_rate = self.y_velocity.abs();
        let forward_spd = self.z_velocity_p.abs();
        let mut roll_angle = self.z_plane_angle.abs();
        if roll_angle > 32768 {
            roll_angle = 65536 - roll_angle;
        }

        if self.uc_status == 0 {
            self.trigger_crash("BELLY LANDING - GEAR UP");
            return;
        }
        if descent_rate > 1200 {
            self.trigger_crash("HARD IMPACT - DESCENT RATE TOO HIGH");
            return;
        }
        if roll_angle > 4500 {
            self.trigger_crash("WINGTIP GROUND CONTACT - CARTWHEEL");
            return;
        }
        if forward_spd > 240 * 32 {
            self.trigger_crash("LANDED TOO FAST");
            return;
        }

        self.on_ground = 1;
        self.touchdown_squeal = true;
        self.y_velocity = 0;

        if self.is_on_runway() {
            if self.reached_512ft {
                self.add_score(150, "PERFECT RUNWAY LANDING +150");
                self.reached_512ft = false;
            }
        } else if self.reached_512ft {
            self.add_score(50, "FIELD LANDING +50");
            self.reached_512ft = false;
        }
    }

    pub fn is_on_runway(&self) -> bool {
        let rwy_x = (X_OBJECT_HI[1] << 8) | X_OBJECT_LO[1];
        let rwy_z = (Z_OBJECT_HI[1] << 8) | Z_OBJECT_LO[1];
        let dx = self.x_plane - rwy_x;
        let dz = self.z_plane - rwy_z;
        (0..=Self::RUNWAY_WIDTH).contains(&dx) && (0..=Self::RUNWAY_LENGTH).contains(&dz)
    }

    pub fn trigger_crash(&mut self, reason: &str) {
        self.crashed = true;
        self.crash_reason = reason.to_string();
        self.engine_status = 0;
        self.throttle = 0;
        self.engine_rpm = 0;
        self.show_score_banner(&format!("CRASH: {}", reason), 80);
    }

    pub fn check_flying_skills(&mut self) {
        if self.on_ground != 0 || self.crashed {
            return;
        }

        // Zone 0: Suspension bridge
        let b_x = (SKILL_ZONE_HI[0] << 8) | SKILL_ZONE_LO[0];
        let b_z = (SKILL_ZONE_HI[2] << 8) | SKILL_ZONE_LO[2];
        let b_size = SKILL_ZONE_SIZE[0] << 8;

        if (self.x_plane - b_x).abs() < b_size && (self.z_plane - b_z).abs() < b_size {
            if self.y_plane > 40 && self.y_plane < 320 && self.score_display_timer == 0 {
                self.add_score(250, "SKILL: UNDER SUSPENSION BRIDGE +250");
            }
        }

        // Zone 1: Acornsville High Street
        let h_x = (SKILL_ZONE_HI[1] << 8) | SKILL_ZONE_LO[1];
        let h_z = (SKILL_ZONE_HI[3] << 8) | SKILL_ZONE_LO[3];
        let h_size = SKILL_ZONE_SIZE[1] << 8;

        if (self.x_plane - h_x).abs() < h_size && (self.z_plane - h_z).abs() < h_size {
            if self.y_plane > 40 && self.y_plane < 250 && self.score_display_timer == 0 {
                self.add_score(200, "SKILL: ACORNSVILLE HIGH STREET +200");
            }
        }
    }

    pub fn add_score(&mut self, points: i64, banner: &str) {
        self.score += points;
        if self.score > self.high_score {
            self.high_score = self.score;
        }
        if !banner.is_empty() {
            self.show_score_banner(banner, 40);
        }
    }

    pub fn show_score_banner(&mut self, msg: &str, duration: i32) {
        self.score_banner = msg.to_string();
        self.score_display_timer = duration;
    }

    pub fn tick_score_timer(&mut self) {
        if self.score_display_timer > 0 {
            self.score_display_timer -= 1;
            if self.score_display_timer == 0 {
                self.score_banner.clear();
            }
        }
    }
}
