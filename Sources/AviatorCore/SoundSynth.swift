// Procedural sound for Aviator: the Merlin engine in 32 RPM bands (BBC SN76489-style square
// waves for BBC mode, a deeper V12 for Hi-Res), the guns, the alien explosion, the crash and
// the warning beeps, as 22,050 Hz mono WAV files in memory. Ported from RUST/src/sound.rs,
// including its random number generator, so each sound is sample-for-sample the same.

import Foundation

public enum SoundSynth {
    public static let sampleRate = 22050
    public static let rpmBands = 32

    /// Rust's wrapping LCG step: state * 6364136223846793005 + 1.
    @inline(__always)
    static func lcg(_ s: inout UInt64) {
        s = s &* 6364136223846793005 &+ 1
    }

    @inline(__always)
    static func sample(_ v: Double) -> Int16 {
        let c = min(max(v, -32767.0), 32767.0)
        return Int16(c.isNaN ? 0 : c.rounded(.towardZero))
    }

    public static func wav(_ samples: [Int16]) -> Data {
        var d = Data(capacity: 44 + samples.count * 2)
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let dataSize = UInt32(samples.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataSize)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1)
        u32(UInt32(sampleRate)); u32(UInt32(sampleRate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(dataSize)
        for s in samples { u16(UInt16(bitPattern: s)) }
        return d
    }

    /// BBC-mode engine loop for a throttle fraction and speed.
    public static func engineBBC(throttle pct: Double, speed: Double) -> [Int16] {
        let baseFreq = 42.0 + pct * 70.0 + min(speed, 400.0) * 0.12
        let cycles = max(4, round64(baseFreq * 0.16))
        let n = max(256, round64(Double(cycles) / baseFreq * Double(sampleRate)))
        var out = [Int16](); out.reserveCapacity(n)
        let duty = 0.40 + 0.15 * pct
        var rng = UInt64(max(trunc64(baseFreq * 100.0), 0))
        var noise = 1.0
        for i in 0..<n {
            let phase = Double(i) * Double(cycles) / Double(n)
            let sq1 = fmod64(phase, 1.0) < duty ? 1.0 : -1.0
            let sq2 = fmod64(phase * 2.0, 1.0) < 0.5 ? 1.0 : -1.0
            let sub = fmod64(phase * 0.5, 1.0) < 0.35 ? 1.0 : -1.0
            if i % 7 == 0 {
                lcg(&rng)
                noise = (rng >> 32) & 1 == 1 ? 1.0 : -1.0
            }
            let sig = sq1 * 0.50 + sq2 * 0.28 + sub * 0.14 + noise * 0.08
            out.append(sample(sig * 0.25 * 32767.0))
        }
        return out
    }

    /// Hi-Res engine loop: a Rolls-Royce Merlin V12 (firing pulses with the V12's half-order
    /// lumpiness), propeller blade-pass, supercharger whine and airflow.
    ///
    /// Every part repeats a whole number of times in the loop, so the loop joins without a
    /// click, and the harmonics stop below the Nyquist limit. (The v1.0 sound, kept below as
    /// `engineHiResRust` for the Rust trace, used free-running tones that stepped at every
    /// join, about six clicks a second, and drove the mix hard into tanh.)
    public static func engineHiRes(throttle pct: Double, speed: Double) -> [Int16] {
        let rpm = 800.0 + pct * (3000.0 - 800.0)
        let fireFreq = (rpm / 60.0) * 6.0                 // 80..300 Hz
        var cycles = max(8, round64(fireFreq * 0.5))       // about half a second
        if cycles % 2 == 1 { cycles += 1 }                 // so half-order tones fit too
        let n = round64(Double(cycles) / fireFreq * Double(sampleRate))
        let f0 = Double(cycles) * Double(sampleRate) / Double(n)   // the exact loop-locked firing rate
        let nyquist = Double(sampleRate) / 2 * 0.9
        let pi2 = 2.0 * Double.pi
        let airflow = min(speed, 400.0) / 400.0

        // Fixed pseudo-random phases (the same every run)
        var rng = UInt64(max(trunc64(rpm), 0)) &* 6364136223846793005 &+ 19830501
        func rand() -> Double { lcg(&rng); return Double(rng >> 32) / 4294967296.0 }

        // Tones: (multiple of the firing rate, amplitude, phase)
        var tones: [(Double, Double, Double)] = []
        for k in 1...10 {                                   // firing pulses, softly rolled off
            let m = Double(k)
            if m * f0 < nyquist { tones.append((m, 0.55 / pow(m, 1.25), rand() * pi2)) }
        }
        tones.append((0.5, 0.30, rand() * pi2))             // V12 half-order rumble / blade-pass
        tones.append((1.5, 0.12, rand() * pi2))
        let whineK = 9.0                                    // supercharger, rising with throttle
        if whineK * f0 < nyquist { tones.append((whineK, 0.025 + 0.045 * pct, rand() * pi2)) }

        // Airflow: band-limited noise made of loop-periodic partials (200..2000 Hz)
        let loopHz = Double(sampleRate) / Double(n)
        var noise: [(Double, Double, Double)] = []          // (cycles per loop, amp, phase)
        for _ in 0..<48 {
            let hz = 200 + rand() * 1800
            noise.append(((hz / loopHz).rounded(), (0.010 + 0.025 * airflow) * (0.5 + rand()), rand() * pi2))
        }

        var out = [Int16](); out.reserveCapacity(n)
        for i in 0..<n {
            let phase = Double(i) / Double(n)               // 0..1 over the loop
            let p = pi2 * Double(cycles) * phase
            var v = 0.0
            for (m, a, ph) in tones { v += sin(p * m + ph) * a }
            for (c, a, ph) in noise { v += sin(pi2 * c * phase + ph) * a }
            out.append(sample(tanh(v * 0.9) * 0.55 * 32767.0))
        }
        return out
    }

    /// The v1.0 (Rust) Hi-Res engine loop, kept only so the Rust trace still matches.
    static func engineHiResRust(throttle pct: Double, speed: Double) -> [Int16] {
        let rpm = 800.0 + pct * (3000.0 - 800.0)
        let fireFreq = (rpm / 60.0) * 6.0
        let cycles = max(6, round64(fireFreq * 0.16))
        let n = max(256, round64(Double(cycles) / fireFreq * Double(sampleRate)))
        var out = [Int16](); out.reserveCapacity(n)
        let dt = 1.0 / Double(sampleRate)
        var rng = UInt64(max(trunc64(rpm), 0)) &* 6364136223846793005 &+ 19830501
        let pi = Double.pi
        for i in 0..<n {
            let t = Double(i) * dt
            let phase = Double(i) * Double(cycles) / Double(n)
            let p = 2.0 * pi * phase
            let tau1 = fmod64(p, pi)
            let tau2 = fmod64(p + pi / 3.0, pi)
            let pulse1 = exp(-2.0 * tau1) * sin(tau1)
            let pulse2 = exp(-2.0 * tau2) * sin(tau2) * 0.95
            let h1 = sin(p) * 0.60
            let h2 = sin(p * 2.0 + 0.3) * 0.38
            let h3 = sin(p * 3.0 + 0.7) * 0.22
            let h4 = sin(p * 4.0 + 1.1) * 0.14
            let whine = sin(2.0 * pi * (fireFreq * 8.5) * t) * (0.04 + 0.08 * pct)
            let propFreq = (rpm / 60.0) * 3.0
            let wash = sin(2.0 * pi * propFreq * t) * (0.08 + (min(speed, 400.0) / 400.0) * 0.10)
            lcg(&rng)
            let turb = (Double(rng >> 32) / 4294967296.0 - 0.5) * 0.08
            let raw = (pulse1 + pulse2) * 0.65 + h1 + h2 + h3 + h4 + whine + wash + turb
            out.append(sample(tanh(raw * 1.4) * 0.50 * 32767.0))
        }
        return out
    }

    public static func gunfire() -> [Int16] {
        let duration = 0.09
        let n = trunc64(Double(sampleRate) * duration)
        var out = [Int16](); out.reserveCapacity(n)
        var rng: UInt64 = 42
        for i in 0..<n {
            let t = Double(i) / Double(sampleRate)
            let f = 480.0 * max(0.2, 1.0 - t / duration)
            let sq = fmod64(t * f, 1.0) < 0.5 ? 1.0 : -1.0
            lcg(&rng)
            let noise = Double(rng >> 32) / 4294967296.0 * 2.0 - 1.0
            let env = max(0.0, 1.0 - pow(t / duration, 1.5))
            out.append(sample((sq * 0.6 + noise * 0.4) * env * 0.45 * 32767.0))
        }
        return out
    }

    public static func alienExplosion() -> [Int16] {
        let duration = 0.28
        let n = trunc64(Double(sampleRate) * duration)
        var out = [Int16](); out.reserveCapacity(n)
        var rng: UInt64 = 1234
        for i in 0..<n {
            let t = Double(i) / Double(sampleRate)
            let f = 600.0 + 1200.0 * (1.0 - t / duration)
            let sq = fmod64(t * f, 1.0) < 0.5 ? 1.0 : -1.0
            lcg(&rng)
            let noise = Double(rng >> 32) / 4294967296.0 * 2.0 - 1.0
            let env = max(0.0, 1.0 - t / duration)
            out.append(sample((sq * 0.45 + noise * 0.55) * env * 0.50 * 32767.0))
        }
        return out
    }

    public static func crash() -> [Int16] {
        let duration = 0.65
        let n = trunc64(Double(sampleRate) * duration)
        var out = [Int16](); out.reserveCapacity(n)
        var rng: UInt64 = 999
        for i in 0..<n {
            let t = Double(i) / Double(sampleRate)
            lcg(&rng)
            let noise = Double(rng >> 32) / 4294967296.0 * 2.0 - 1.0
            let low = sin(2.0 * Double.pi * 55.0 * t)
            let env = max(0.0, pow(1.0 - t / duration, 0.8))
            out.append(sample((noise * 0.75 + low * 0.25) * env * 0.65 * 32767.0))
        }
        return out
    }

    public static func beep(freq: Double, duration: Double, volume: Double) -> [Int16] {
        let n = trunc64(Double(sampleRate) * duration)
        var out = [Int16](); out.reserveCapacity(n)
        for i in 0..<n {
            let t = Double(i) / Double(sampleRate)
            let sq = fmod64(t * freq, 1.0) < 0.5 ? 1.0 : -1.0
            let env = t < duration - 0.01 ? 1.0 : max(0.0, (duration - t) / 0.01)
            out.append(sample(sq * env * volume * 32767.0))
        }
        return out
    }

    /// The beeps the game uses: stall horn, G warning, touchdown and score chime.
    public static func stall() -> [Int16] { beep(freq: 220, duration: 0.08, volume: 0.35) }
    public static func gForce() -> [Int16] { beep(freq: 440, duration: 0.18, volume: 0.40) }
    public static func touchdown() -> [Int16] { beep(freq: 140, duration: 0.06, volume: 0.30) }
    public static func score() -> [Int16] { beep(freq: 880, duration: 0.12, volume: 0.30) }
}
