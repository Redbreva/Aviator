//! 6502 8-Bit & 16-Bit Fixed-Point Arithmetic and Matrix Engine for Acornsoft Aviator (1983).
//!
//! Implements the exact 8-bit and 16-bit wrap-around semantics of the MOS 6502 CPU in the
//! BBC Model B, together with Geoff Crammond's core mathematical and 3D rotation matrix
//! routines as documented in Mark Moxon's disassembly (https://aviator.bbcelite.com/).

#![allow(dead_code)]

use std::f64::consts::PI;

/// Wrap any integer to an unsigned 8-bit value (0..255).
#[inline]
pub fn u8(val: i64) -> i64 {
    val & 0xFF
}

/// Interpret an integer's low 8 bits as a signed two's-complement byte (-128..+127).
#[inline]
pub fn s8(val: i64) -> i64 {
    let b = val & 0xFF;
    if (b & 0x80) != 0 {
        b - 0x100
    } else {
        b
    }
}

/// Wrap any integer to an unsigned 16-bit value (0..65535).
#[inline]
pub fn u16(val: i64) -> i64 {
    val & 0xFFFF
}

/// Interpret an integer's low 16 bits as a signed two's-complement word (-32768..+32767).
#[inline]
pub fn s16(val: i64) -> i64 {
    let w = val & 0xFFFF;
    if (w & 0x8000) != 0 {
        w - 0x10000
    } else {
        w
    }
}

/// Split 16-bit int into (hi_u8, lo_u8).
#[inline]
pub fn split_u16(val: i64) -> (i64, i64) {
    let w = val & 0xFFFF;
    ((w >> 8) & 0xFF, w & 0xFF)
}

/// Combine (hi_u8, lo_u8) into unsigned 16-bit int.
#[inline]
pub fn join_u16(hi: i64, lo: i64) -> i64 {
    ((hi & 0xFF) << 8) | (lo & 0xFF)
}

/// Combine (hi_u8, lo_u8) into signed 16-bit int (-32768..+32767).
#[inline]
pub fn join_s16(hi: i64, lo: i64) -> i64 {
    s16(join_u16(hi, lo))
}

/// Exact 6502 ADC on 8-bit values.
/// Returns: (result_u8, carry_out, overflow_out)
#[inline]
pub fn adc8(a: i64, b: i64, carry_in: i64) -> (i64, i64, i64) {
    let a8 = a & 0xFF;
    let b8 = b & 0xFF;
    let c = if carry_in != 0 { 1 } else { 0 };
    let raw = a8 + b8 + c;
    let res = raw & 0xFF;
    let carry_out = if raw > 0xFF { 1 } else { 0 };
    let overflow_out = if (!(a8 ^ b8) & (a8 ^ res) & 0x80) != 0 { 1 } else { 0 };
    (res, carry_out, overflow_out)
}

/// Exact 6502 SBC on 8-bit values.
/// Returns: (result_u8, carry_out, overflow_out)
#[inline]
pub fn sbc8(a: i64, b: i64, carry_in: i64) -> (i64, i64, i64) {
    let a8 = a & 0xFF;
    let b8 = b & 0xFF;
    let c = if carry_in != 0 { 1 } else { 0 };
    let raw = a8 - b8 - (1 - c);
    let res = raw & 0xFF;
    let carry_out = if raw >= 0 { 1 } else { 0 };
    let overflow_out = if ((a8 ^ b8) & (a8 ^ res) & 0x80) != 0 { 1 } else { 0 };
    (res, carry_out, overflow_out)
}

/// 16-bit split (Hi, Lo) addition with 8-bit carry propagation.
#[inline]
pub fn add16_carry(hi_a: i64, lo_a: i64, hi_b: i64, lo_b: i64) -> (i64, i64) {
    let sum_lo = (lo_a & 0xFF) + (lo_b & 0xFF);
    let carry = sum_lo >> 8;
    let sum_hi = (hi_a & 0xFF) + (hi_b & 0xFF) + carry;
    (sum_hi & 0xFF, sum_lo & 0xFF)
}

/// 16-bit split (Hi, Lo) subtraction with 8-bit borrow propagation.
#[inline]
pub fn sub16_borrow(hi_a: i64, lo_a: i64, hi_b: i64, lo_b: i64) -> (i64, i64) {
    let diff_lo = (lo_a & 0xFF) - (lo_b & 0xFF);
    let borrow = if diff_lo < 0 { 1 } else { 0 };
    let diff_hi = (hi_a & 0xFF) - (hi_b & 0xFF) - borrow;
    (diff_hi & 0xFF, diff_lo & 0xFF)
}

/// 6502 Multiply8x8: multiplies two unsigned 8-bit integers.
/// Returns: (hi_u8, lo_u8) representing (a * b).
#[inline]
pub fn multiply_8x8(a: i64, b: i64) -> (i64, i64) {
    let prod = (a & 0xFF) * (b & 0xFF);
    ((prod >> 8) & 0xFF, prod & 0xFF)
}

/// 6502 Multiply8x16: multiplies an unsigned 8-bit scale factor by a signed 16-bit integer.
/// Returns signed 24-bit product divided by 256.
#[inline]
pub fn multiply_8x16(u8_val: i64, s16_val: i64) -> i64 {
    let scale = u8_val & 0xFF;
    let val = s16(s16_val);
    (scale * val) >> 8
}

/// 257-entry 16-bit sine lookup table matching Crammond's sinLo / sinHi in Aviator.
fn sin_table_entry(i: usize) -> i64 {
    if i >= 256 {
        return 65535;
    }
    let n = ((i as f64 / 256.0) * (PI / 2.0)).sin();
    if n >= 1.0 {
        65535
    } else {
        (n * 65536.0) as i64
    }
}

/// Authentic 16-bit sine lookup from Crammond's Sine16Bit routine.
/// Takes angle in range 0..65535 and returns signed 16-bit amplitude (-65535..+65535).
pub fn sine_16bit(angle_u16: i64) -> i64 {
    let angle = angle_u16 & 0xFFFF;
    let quad = (angle >> 14) & 3;
    let sub = angle & 0x3FFF; // 14-bit quarter-circle angle (0..16383)
    let idx = (sub >> 6) as usize; // 0..256
    let frac = sub & 0x3F; // interpolation fraction

    let (s0, s1) = if quad == 0 || quad == 2 {
        (sin_table_entry(idx), sin_table_entry(idx + 1))
    } else {
        // Descending in quadrants 1 and 3
        let rev_idx = 256 - idx;
        let prev = if rev_idx > 0 { rev_idx - 1 } else { 0 };
        (sin_table_entry(rev_idx), sin_table_entry(prev))
    };

    let val = s0 + (((s1 - s0) * frac) >> 6);
    if quad == 2 || quad == 3 {
        -val
    } else {
        val
    }
}

/// Manages the 4 rotation matrices in Acornsoft Aviator:
/// - Matrix 1: Rotates outside world coordinates into the plane's frame of reference
///             (Roll -> Pitch -> Yaw).
/// - Matrix 2: Transpose / inverse of Matrix 1 (plane -> outside world).
/// - Matrix 3: Rotates plane coordinates into outside world by roll angle only.
/// - Matrix 4: Rotates outside world into plane by roll and pitch only (used for gravity).
#[derive(Debug, Clone)]
pub struct RotationMatrices {
    pub m1: [f64; 9],
    pub m2: [f64; 9],
    pub m3: [f64; 9],
    pub m4: [f64; 9],
}

impl Default for RotationMatrices {
    fn default() -> Self {
        Self::new()
    }
}

impl RotationMatrices {
    pub fn new() -> Self {
        Self {
            m1: [0.0; 9],
            m2: [0.0; 9],
            m3: [0.0; 9],
            m4: [0.0; 9],
        }
    }

    /// Recompute matrices 1 to 4 using the exact Aviator orientation geometry:
    /// - pitch_rad: xRotation (nose up / down)
    /// - yaw_rad:   yRotation (heading / compass)
    /// - roll_rad:  zRotation (bank left / right)
    pub fn update(&mut self, pitch_rad: f64, yaw_rad: f64, roll_rad: f64) {
        let cx = pitch_rad.cos();
        let sx = pitch_rad.sin();
        let cy = yaw_rad.cos();
        let sy = yaw_rad.sin();
        let cz = roll_rad.cos();
        let sz = roll_rad.sin();

        // Matrix 1 (world -> plane body: roll -> pitch -> yaw):
        self.m1 = [
            cy * cz - sy * sx * sz, -cx * sz, sy * cz + cy * sx * sz,
            cy * sz + sy * sx * cz, cx * cz, sy * sz - cy * sx * cz,
            -sy * cx, sx, cy * cx,
        ];

        // Matrix 2 (plane body -> world): Transpose of Matrix 1
        self.m2 = [
            self.m1[0], self.m1[3], self.m1[6],
            self.m1[1], self.m1[4], self.m1[7],
            self.m1[2], self.m1[5], self.m1[8],
        ];

        // Matrix 3 (roll angle only):
        self.m3 = [
            cz, -sz, 0.0,
            sz, cz, 0.0,
            0.0, 0.0, 1.0,
        ];

        // Matrix 4 (roll and pitch only, used for gravity):
        self.m4 = [
            cz, -sz, 0.0,
            cx * sz, cx * cz, -sx,
            sx * sz, sx * cz, cx,
        ];
    }

    /// Multiply 3D vector by matrix 1, 2, 3, or 4:
    /// v_out = Matrix * v_in
    pub fn transform_vector(&self, vec: (f64, f64, f64), matrix_num: i32) -> (f64, f64, f64) {
        let m = match matrix_num {
            1 => &self.m1,
            2 => &self.m2,
            3 => &self.m3,
            4 => &self.m4,
            _ => &self.m1,
        };

        let (x, y, z) = vec;
        let rx = m[0] * x + m[1] * y + m[2] * z;
        let ry = m[3] * x + m[4] * y + m[5] * z;
        let rz = m[6] * x + m[7] * y + m[8] * z;
        (rx, ry, rz)
    }

    /// Compute matrices from 16-bit integer angles (0..65535).
    pub fn compute(&mut self, pitch: i64, yaw: i64, roll: i64) {
        let pitch_rad = (pitch as f64 * 2.0 * PI) / 65536.0;
        let yaw_rad = (yaw as f64 * 2.0 * PI) / 65536.0;
        let roll_rad = (roll as f64 * 2.0 * PI) / 65536.0;
        self.update(pitch_rad, yaw_rad, roll_rad);
    }

    pub fn world_to_body(&self, x: f64, y: f64, z: f64) -> (i64, i64, i64) {
        let (rx, ry, rz) = self.transform_vector((x, y, z), 1);
        (rx.round() as i64, ry.round() as i64, rz.round() as i64)
    }

    pub fn body_to_world(&self, x: f64, y: f64, z: f64) -> (i64, i64, i64) {
        let (rx, ry, rz) = self.transform_vector((x, y, z), 2);
        (rx.round() as i64, ry.round() as i64, rz.round() as i64)
    }

    pub fn roll_rotate(&self, x: f64, y: f64, z: f64) -> (i64, i64, i64) {
        let (rx, ry, rz) = self.transform_vector((x, y, z), 3);
        (rx.round() as i64, ry.round() as i64, rz.round() as i64)
    }

    pub fn pitch_roll_rotate(&self, x: f64, y: f64, z: f64) -> (i64, i64, i64) {
        let (rx, ry, rz) = self.transform_vector((x, y, z), 4);
        (rx.round() as i64, ry.round() as i64, rz.round() as i64)
    }
}
