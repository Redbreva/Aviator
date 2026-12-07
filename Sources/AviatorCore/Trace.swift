// A scripted 1,500-frame flight that prints the flight state every frame, a checksum of the
// BBC screen every 25 frames and checksums of the synthesised sounds. The same script run on
// the Rust version's own code gives the same text, which is how this port was checked
// (`AviatorApp --trace`).

import Foundation

public enum Trace {
    static func fnv(_ bytes: [UInt8]) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in bytes { h ^= UInt64(b); h = h &* 0x100_0000_01b3 }
        return h
    }

    static func hex(_ v: UInt64) -> String {
        let s = String(v, radix: 16)
        return String(repeating: "0", count: max(0, 16 - s.count)) + s
    }

    static func screenSum(_ px: [RGB]) -> UInt64 {
        var b: [UInt8] = []
        b.reserveCapacity(px.count * 3)
        for p in px { b.append(UInt8(Palette.r(p))); b.append(UInt8(Palette.g(p))); b.append(UInt8(Palette.b(p))) }
        return fnv(b)
    }

    static func soundSum(_ s: [Int16]) -> UInt64 {
        var b: [UInt8] = []
        b.reserveCapacity(s.count * 2)
        for v in s { let u = UInt16(bitPattern: v); b.append(UInt8(u & 0xFF)); b.append(UInt8(u >> 8)) }
        return fnv(b)
    }

    public static func run() -> String {
        let f = FlightModel()
        f.legacyAlienPace = true  // the Rust v1.0 pace, so the trace matches Rust exactly
        f.legacyFlightModel = true
        let r = BBCRenderer()
        var out: [String] = []
        for n in 0..<1500 {
            if n == 3 { f.toggleEngine() }
            if n == 6 { f.toggleBrakes() }
            if n >= 10 && n < 200 { f.adjustThrottle(60) }
            if n >= 250 && n < 320 { f.setElevator(80) } else if n >= 700 && n < 760 { f.setElevator(-100) } else { f.setElevator(0) }
            if n == 400 { f.toggleUndercarriage() }
            if n >= 450 && n < 480 { f.setAilerons(60) } else if n >= 480 && n < 510 { f.setAilerons(-60) } else { f.setAilerons(0) }
            if n >= 520 && n < 540 { f.setRudder(40) } else if n == 540 { f.centerRudder() }
            if n == 600 { f.startTheme() }
            if n == 610 || n == 640 || n == 641 { f.triggerGuns() }
            if n == 800 { f.toggleFlaps() }
            if n == 900 { f.cycleView() }
            if n == 1000 { f.cycleView(); f.cycleView(); f.cycleView() }
            if n == 1100 { f.adjustThrottle(-500) }
            f.updatePhysics()
            f.tickScoreTimer()
            let al = f.aliens.reduce(0) { $0 + $1.x + $1.y * 3 + $1.z * 7 + $1.state * 11 + $1.slot * 13 + $1.scale }
            out.append("\(n) pos \(f.xPlane) \(f.yPlane) \(f.zPlane) vel \(f.xVelocity) \(f.yVelocity) \(f.zVelocity) "
                       + "vp \(f.xVelocityP) \(f.yVelocityP) \(f.zVelocityP) ang \(f.xPlaneAngle) \(f.yPlaneAngle) \(f.zPlaneAngle) "
                       + "turn \(f.xTurn) \(f.yTurn) \(f.zTurn) fuel \(f.fuel) thr \(f.throttle) rpm \(f.engineRpm) "
                       + "gnd \(f.onGround) st \(f.stalling ? 1 : 0) g \(f.gForceHigh ? 1 : 0) cr \(f.crashed ? 1 : 0) "
                       + "sc \(f.score) ban '\(f.scoreBanner)' bul \(f.bullets.count) al \(f.aliens.count) \(al)")
            if n % 25 == 0 {
                r.render(f)
                out.append("fb \(n) \(hex(screenSum(r.fb.pixels)))")
            }
        }
        for b in [0, 7, 15, 31] {
            let p = Double(b) / 31.0, s = p * 350.0
            out.append("snd bbc \(b) \(hex(soundSum(SoundSynth.engineBBC(throttle: p, speed: s))))")
            out.append("snd hires \(b) \(hex(soundSum(SoundSynth.engineHiResRust(throttle: p, speed: s))))")
        }
        out.append("snd fx \(hex(soundSum(SoundSynth.gunfire()))) \(hex(soundSum(SoundSynth.alienExplosion()))) "
                   + "\(hex(soundSum(SoundSynth.crash()))) \(hex(soundSum(SoundSynth.stall())))")
        return out.joined(separator: "\n") + "\n"
    }
}
