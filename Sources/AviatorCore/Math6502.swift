// 6502 8-bit and 16-bit arithmetic helpers, the 16-bit sine table and the four rotation
// matrices of Acornsoft Aviator (1983), after Mark Moxon's disassembly
// (https://aviator.bbcelite.com/). A line-for-line port of RUST/src/cpu6502_math.rs.

import Foundation

/// Rust's `f64 as i64`: truncates toward zero, saturates, and gives 0 for NaN.
@inline(__always)
public func trunc64(_ d: Double) -> Int {
    if d.isNaN { return 0 }
    if d >= 9.2e18 { return Int.max }
    if d <= -9.2e18 { return Int.min }
    return Int(d)
}

/// Rust's `x.round() as i64`: rounds half away from zero, then converts as `trunc64`.
@inline(__always)
public func round64(_ d: Double) -> Int { trunc64(d.rounded()) }

/// Rust's `%` on f64 (the remainder takes the sign of the dividend).
@inline(__always)
public func fmod64(_ a: Double, _ b: Double) -> Double { a.truncatingRemainder(dividingBy: b) }

public enum M6502 {
    public static func u8(_ v: Int) -> Int { v & 0xFF }

    public static func s8(_ v: Int) -> Int {
        let b = v & 0xFF
        return (b & 0x80) != 0 ? b - 0x100 : b
    }

    public static func u16(_ v: Int) -> Int { v & 0xFFFF }

    public static func s16(_ v: Int) -> Int {
        let w = v & 0xFFFF
        return (w & 0x8000) != 0 ? w - 0x10000 : w
    }

    public static func splitU16(_ v: Int) -> (hi: Int, lo: Int) {
        let w = v & 0xFFFF
        return ((w >> 8) & 0xFF, w & 0xFF)
    }

    public static func joinU16(_ hi: Int, _ lo: Int) -> Int { ((hi & 0xFF) << 8) | (lo & 0xFF) }
    public static func joinS16(_ hi: Int, _ lo: Int) -> Int { s16(joinU16(hi, lo)) }

    /// 6502 ADC on 8-bit values: (result, carry out, overflow out).
    public static func adc8(_ a: Int, _ b: Int, _ carryIn: Int) -> (Int, Int, Int) {
        let a8 = a & 0xFF, b8 = b & 0xFF
        let raw = a8 + b8 + (carryIn != 0 ? 1 : 0)
        let res = raw & 0xFF
        let carry = raw > 0xFF ? 1 : 0
        let overflow = (~(a8 ^ b8) & (a8 ^ res) & 0x80) != 0 ? 1 : 0
        return (res, carry, overflow)
    }

    /// 6502 SBC on 8-bit values: (result, carry out, overflow out).
    public static func sbc8(_ a: Int, _ b: Int, _ carryIn: Int) -> (Int, Int, Int) {
        let a8 = a & 0xFF, b8 = b & 0xFF
        let raw = a8 - b8 - (1 - (carryIn != 0 ? 1 : 0))
        let res = raw & 0xFF
        let carry = raw >= 0 ? 1 : 0
        let overflow = ((a8 ^ b8) & (a8 ^ res) & 0x80) != 0 ? 1 : 0
        return (res, carry, overflow)
    }

    public static func multiply8x8(_ a: Int, _ b: Int) -> (hi: Int, lo: Int) {
        let p = (a & 0xFF) * (b & 0xFF)
        return ((p >> 8) & 0xFF, p & 0xFF)
    }

    public static func multiply8x16(_ u8Val: Int, _ s16Val: Int) -> Int {
        ((u8Val & 0xFF) * s16(s16Val)) >> 8
    }

    private static func sinTableEntry(_ i: Int) -> Int {
        if i >= 256 { return 65535 }
        let n = sin((Double(i) / 256.0) * (Double.pi / 2.0))
        return n >= 1.0 ? 65535 : trunc64(n * 65536.0)
    }

    /// Crammond's Sine16Bit: angle 0..65535 in, signed amplitude -65535..+65535 out.
    public static func sine16Bit(_ angleU16: Int) -> Int {
        let angle = angleU16 & 0xFFFF
        let quad = (angle >> 14) & 3
        let sub = angle & 0x3FFF
        let idx = sub >> 6
        let frac = sub & 0x3F
        let s0: Int, s1: Int
        if quad == 0 || quad == 2 {
            s0 = sinTableEntry(idx)
            s1 = sinTableEntry(idx + 1)
        } else {
            let rev = 256 - idx
            let prev = rev > 0 ? rev - 1 : 0
            s0 = sinTableEntry(rev)
            s1 = sinTableEntry(prev)
        }
        let v = s0 + (((s1 - s0) * frac) >> 6)
        return (quad == 2 || quad == 3) ? -v : v
    }
}

/// The four rotation matrices: 1 world to plane, 2 plane to world, 3 roll only,
/// 4 roll and pitch (used for gravity).
public struct RotationMatrices {
    public var m1 = [Double](repeating: 0, count: 9)
    public var m2 = [Double](repeating: 0, count: 9)
    public var m3 = [Double](repeating: 0, count: 9)
    public var m4 = [Double](repeating: 0, count: 9)

    public init() {}

    public mutating func update(pitch: Double, yaw: Double, roll: Double, legacyYawSign: Bool = false) {
        let cx = cos(pitch), sx = sin(pitch)
        let cy = cos(yaw), sy = legacyYawSign ? sin(yaw) : -sin(yaw)
        let cz = cos(roll), sz = sin(roll)
        m1 = [
            cy * cz - sy * sx * sz, -cx * sz, sy * cz + cy * sx * sz,
            cy * sz + sy * sx * cz, cx * cz, sy * sz - cy * sx * cz,
            -sy * cx, sx, cy * cx,
        ]
        m2 = [m1[0], m1[3], m1[6], m1[1], m1[4], m1[7], m1[2], m1[5], m1[8]]
        m3 = [cz, -sz, 0, sz, cz, 0, 0, 0, 1]
        m4 = [cz, -sz, 0, cx * sz, cx * cz, -sx, sx * sz, sx * cz, cx]
    }

    /// Matrices from 16-bit angles (0..65535).
    public mutating func compute(pitch: Int, yaw: Int, roll: Int, legacyYawSign: Bool = false) {
        let k = 2.0 * Double.pi / 65536.0
        update(pitch: Double(pitch) * k, yaw: Double(yaw) * k, roll: Double(roll) * k, legacyYawSign: legacyYawSign)
    }

    @inline(__always)
    private func apply(_ m: [Double], _ x: Double, _ y: Double, _ z: Double) -> (Int, Int, Int) {
        (round64(m[0] * x + m[1] * y + m[2] * z),
         round64(m[3] * x + m[4] * y + m[5] * z),
         round64(m[6] * x + m[7] * y + m[8] * z))
    }

    public func worldToBody(_ x: Double, _ y: Double, _ z: Double) -> (Int, Int, Int) { apply(m1, x, y, z) }
    public func bodyToWorld(_ x: Double, _ y: Double, _ z: Double) -> (Int, Int, Int) { apply(m2, x, y, z) }
    public func rollRotate(_ x: Double, _ y: Double, _ z: Double) -> (Int, Int, Int) { apply(m3, x, y, z) }
    public func pitchRollRotate(_ x: Double, _ y: Double, _ z: Double) -> (Int, Int, Int) { apply(m4, x, y, z) }
}
