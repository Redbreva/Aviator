import XCTest
@testable import AviatorCore

final class AviatorCoreTests: XCTestCase {
    func testMathHelpers() {
        XCTAssertEqual(M6502.u8(256), 0)
        XCTAssertEqual(M6502.u8(-1), 255)
        XCTAssertEqual(M6502.s8(255), -1)
        XCTAssertEqual(M6502.s8(128), -128)
        XCTAssertEqual(M6502.s16(65535), -1)
        XCTAssertEqual(M6502.s16(32768), -32768)
        let (r, c, _) = M6502.adc8(250, 10, 0)
        XCTAssertEqual(r, 4); XCTAssertEqual(c, 1)
        let (r2, c2, _) = M6502.sbc8(10, 5, 1)
        XCTAssertEqual(r2, 5); XCTAssertEqual(c2, 1)
    }

    func testSineTable() {
        XCTAssertEqual(M6502.sine16Bit(0), 0)
        XCTAssertEqual(M6502.sine16Bit(16384), 65535)
        XCTAssertEqual(M6502.sine16Bit(32768), 0)
        XCTAssertEqual(M6502.sine16Bit(49152), -65535)
    }

    func testRotationRoundTrip() {
        var m = RotationMatrices()
        m.compute(pitch: 0, yaw: 0, roll: 0)
        let (wx, wy, wz) = m.bodyToWorld(0, 0, 100)
        XCTAssertLessThanOrEqual(abs(wz - 100), 2)
        let (_, _, bz) = m.worldToBody(Double(wx), Double(wy), Double(wz))
        XCTAssertLessThanOrEqual(abs(bz - 100), 2)
    }

    func testWorldData() {
        XCTAssertEqual(WorldData.lines.count, 193)
        XCTAssertEqual(WorldData.points.count, 216)
        XCTAssertEqual(WorldData.objectPoints.count, 216)
        XCTAssertEqual(WorldData.maxObjDistance.count, 40)
        XCTAssertGreaterThan(WorldData.objectX(1), 0)
        XCTAssertGreaterThan(WorldData.objectZ(1), 0)
    }

    func testStartAndTakeOffRoll() {
        let f = FlightModel()
        XCTAssertEqual(f.onGround, 1)
        XCTAssertEqual(f.ucStatus, 1)
        XCTAssertEqual(f.brakesStatus, 1)
        XCTAssertEqual(f.engineStatus, 0)
        XCTAssertEqual(f.fuel, 65)
        XCTAssertTrue(f.isOnRunway())
        XCTAssertTrue(f.toggleEngine())
        XCTAssertGreaterThan(f.throttle, 0)
        XCTAssertFalse(f.toggleBrakes())
        f.adjustThrottle(1000)
        XCTAssertGreaterThanOrEqual(f.throttle, 1000)
        for _ in 0..<20 { f.updatePhysics() }
        XCTAssertGreaterThanOrEqual(f.zVelocity, 0)
    }

    func testGunsAndTheme() {
        let f = FlightModel()
        XCTAssertTrue(f.triggerGuns())
        XCTAssertTrue(f.themeActive)
        XCTAssertEqual(f.aliens.count, 8)
        f.gunTimer = 0
        f.engineStatus = 1
        f.brakesStatus = 0
        XCTAssertTrue(f.triggerGuns())
        XCTAssertEqual(f.bullets.count, 2)
    }

    func testDashboardDecodes() {
        let r = BBCRenderer()
        XCTAssertEqual(DashboardROM.bytes.count, 3840)
        XCTAssertEqual(r.dashPixels.count, 160 * 96)
        XCTAssertGreaterThan(r.dashPixels.filter { $0 != Palette.black }.count, 1000)
    }

    /// Checksums of the scripted flight in `Trace` as produced by the Rust version's own code
    /// (RUST/src flight, renderer and sound, run through the same script on 2026-12-04).
    func testMatchesRustVersion() {
        let lines = Trace.run().split(separator: "\n")
        XCTAssertEqual(lines.count, 1569)
        XCTAssertEqual(lines.first(where: { $0.hasPrefix("fb 900 ") }), "fb 900 b80b63e23799f894")
        XCTAssertEqual(lines.first(where: { $0.hasPrefix("fb 600 ") }), "fb 600 17c822f660b74da2")
        XCTAssertEqual(lines.first(where: { $0.hasPrefix("snd hires 31 ") }), "snd hires 31 83343c159224ae79")
        XCTAssertEqual(lines.last, "snd fx 0e62fadbc924ecb9 732ff8cabe8abd1a a20a22b4d15f8129 a6b0b2ef4f84f514")
        XCTAssertTrue(lines.contains { $0.hasPrefix("1442 pos 50869 212 19537 vel 94 -178 -64 vp -99 -180 53 ang 2752 38596 62616") })
    }

    func testSessionCrashRecordAndRestart() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("r.json")
        let s = Session(recordsURL: url)
        XCTAssertFalse(s.continueKey())          // Space in flight does not restart
        s.flight.score = 1234
        s.flight.triggerCrash("TEST")
        s.step(FlightControls(), dt: 1.0 / 60)
        XCTAssertEqual(s.screen, .crashed)
        XCTAssertEqual(s.highScore, 1234)
        let saved = try JSONDecoder().decode(SavedRecords.self, from: Data(contentsOf: url))
        XCTAssertEqual(saved.high_score, 1234)
        XCTAssertEqual(Session(recordsURL: url).highScore, 1234)
        XCTAssertTrue(s.continueKey())
        XCTAssertEqual(s.screen, .flight)
        XCTAssertFalse(s.flight.crashed)
    }

    func testPauseStopsTheFlight() {
        let s = Session(recordsURL: nil)
        var c = FlightControls()
        c.pauseToggle = true
        s.step(c, dt: 1.0 / 60)
        XCTAssertTrue(s.paused)
        s.step(c, dt: 1.0 / 60)                  // P again resumes
        XCTAssertFalse(s.paused)
    }

    /// The Theme keeps the original 12.5 fps pace at 60 fps (v1.0 ran it ~5x too fast):
    /// the same number of alien moves whichever frame rate is chosen.
    func testThemePaceMatchesAtBothFrameRates() {
        func secondsToTooLate(authentic: Bool) -> Double {
            let s = Session(recordsURL: nil)
            if authentic { s.functionKey(11) }
            var c = FlightControls(); c.fireGuns = true
            s.step(c, dt: 1 / s.framesPerSecond)
            XCTAssertTrue(s.flight.themeActive)
            var n = 1
            while !s.flight.tooLate && n < 200_000 { s.step(FlightControls(), dt: 1 / s.framesPerSecond); n += 1 }
            XCTAssertTrue(s.flight.tooLate)
            return Double(n) / (authentic ? 12.5 : 60)
        }
        let slow = secondsToTooLate(authentic: true), fast = secondsToTooLate(authentic: false)
        print("THEME_SECONDS authentic=\(slow) smooth=\(fast)")
        XCTAssertGreaterThan(fast, 90)
        XCTAssertEqual(fast, slow, accuracy: 2)
    }

    func testF8SwitchesTheThemeOnAndOff() {
        let s = Session(recordsURL: nil)
        s.functionKey(8)
        XCTAssertTrue(s.flight.themeActive)
        XCTAssertEqual(s.flight.aliens.count, 8)
        s.functionKey(8)
        XCTAssertFalse(s.flight.themeActive)
        XCTAssertTrue(s.flight.aliens.isEmpty)
        XCTAssertFalse(s.flight.tooLate)
        var c = FlightControls(); c.themeToggle = true   // the right-stick click does the same
        s.step(c, dt: 1.0 / 60)
        XCTAssertTrue(s.flight.themeActive)
    }

    func testStickSensitivity() {
        // HIGH is exactly the v1.0 curve
        for x in [0.05, 0.2, 0.5, 0.9, 1.0, -0.7] {
            let v1: Double = abs(x) < 0.12 ? 0 : (x > 0 ? 1 : -1) * pow((abs(x) - 0.12) / 0.88, 1.35)
            XCTAssertEqual(StickSensitivity.high.shape(x), v1, accuracy: 1e-12)
        }
        // Softer settings give less at every deflection, and the sign is kept
        for x in [0.2, 0.5, 1.0] {
            XCTAssertLessThan(StickSensitivity.medium.shape(x), StickSensitivity.high.shape(x))
            XCTAssertLessThan(StickSensitivity.low.shape(x), StickSensitivity.medium.shape(x))
            XCTAssertEqual(StickSensitivity.medium.shape(-x), -StickSensitivity.medium.shape(x))
        }
        XCTAssertEqual(StickSensitivity.medium.shape(1.0), 0.65, accuracy: 1e-12)
        let s = Session(recordsURL: nil)
        XCTAssertEqual(s.stickSensitivity, .medium)
        s.cycleStickSensitivity()
        XCTAssertEqual(s.stickSensitivity, .high)
    }

    func testBBCBannerWrappingFitsScreenWidth() {
        let f = FlightModel()
        let r = BBCRenderer()
        r.wrapBanners = true
        for banner in [
            "ACORNSOFT AVIATOR - READY FOR TAKEOFF",
            "CONTROLLER READY: DUALSENSE WIRELESS CONTROLLER",
            "GRAPHICS: NATIVE HI-RES VECTOR MODE (1024x768)",
        ] {
            f.showScoreBanner(banner, 180)
            r.render(f)
            let wrapped = PixelBuffer.wrapLines(banner, maxChars: 21)
            XCTAssertGreaterThan(wrapped.count, 1)
            for line in wrapped { XCTAssertLessThanOrEqual(line.count, 21) }
            // Confirm no banner pixels bleed to the left/right edges (x = 0..3 or 157..159) in text rows 6..26
            for y in 6..<30 where y != 10 {
                for x in [0, 1, 2, 157, 158, 159] {
                    XCTAssertEqual(r.fb.get(x, y), Palette.black, "Banner clipped at (\(x),\(y)) for \(banner)")
                }
            }
        }
    }

    func testStableCoordinatedFlightAndNoRunawaySpin() {
        // 1. Hands-off cruise after takeoff: zero stalls, gentle pitch, reaches > 200 mph
        let f1 = FlightModel()
        _ = f1.toggleEngine()
        _ = f1.toggleBrakes()
        f1.adjustThrottle(1280)
        var maxMph = 0.0
        for n in 0..<1200 {
            f1.setElevator((200..<290).contains(n) ? 45 : 0)
            if f1.yPlane > 80 && f1.ucStatus == 1 { _ = f1.toggleUndercarriage() }
            f1.updatePhysics()
            XCTAssertFalse(f1.stalling, "Unexpected stall at frame \(n)")
            XCTAssertFalse(f1.crashed, "Unexpected crash at frame \(n)")
            maxMph = max(maxMph, Projection.airspeed(f1))
        }
        let pitchDeg = Double(Projection.pitchAndRoll(f1).pitch) * 360.0 / 65536.0
        XCTAssertGreaterThan(pitchDeg, -5.0)
        XCTAssertLessThan(pitchDeg, 25.0)
        XCTAssertGreaterThan(maxMph, 200.0)

        // 2. Coordinated right bank: turns right (East), tiny sideslip, no stalls
        let f2 = FlightModel()
        _ = f2.toggleEngine()
        _ = f2.toggleBrakes()
        f2.adjustThrottle(1280)
        let startX = f2.xPlane
        for n in 0..<900 {
            f2.setElevator((200..<290).contains(n) ? 45 : 0)
            f2.setAilerons((460..<520).contains(n) ? 45 : 0)
            if f2.yPlane > 80 && f2.ucStatus == 1 { _ = f2.toggleUndercarriage() }
            f2.updatePhysics()
            XCTAssertFalse(f2.stalling, "Unexpected stall during right bank at frame \(n)")
        }
        XCTAssertGreaterThan(f2.yPlaneAngle, 0)
        XCTAssertLessThan(f2.yPlaneAngle, 16384)
        XCTAssertGreaterThan(f2.xPlane, startX)
        XCTAssertLessThan(abs(f2.xVelocityP), 150)

        // 3. Right rudder turns heading right (positive yPlaneAngle), not left
        let f3 = FlightModel()
        _ = f3.toggleEngine()
        _ = f3.toggleBrakes()
        f3.adjustThrottle(1280)
        for n in 0..<500 {
            f3.setElevator((200..<290).contains(n) ? 45 : 0)
            if f3.yPlane > 80 && f3.ucStatus == 1 { _ = f3.toggleUndercarriage() }
            f3.setRudder(n >= 420 ? 40 : 0)
            f3.updatePhysics()
        }
        XCTAssertGreaterThan(f3.yPlaneAngle, 0)
        XCTAssertLessThan(f3.yPlaneAngle, 16384)
    }

    func testHeadingUpRadarRotatesWithAircraftHeading() {
        // Target due North (+Z) by 10,000 units
        let r0 = Projection.radarRelative(dx: 0, dz: 10000, heading: 0)
        XCTAssertEqual(r0.right, 0, accuracy: 1e-6)
        XCTAssertEqual(r0.ahead, 10000, accuracy: 1e-6)

        // Heading East (+90 deg): North is off the left wing (-right)
        let rE = Projection.radarRelative(dx: 0, dz: 10000, heading: .pi / 2)
        XCTAssertEqual(rE.right, -10000, accuracy: 1e-6)
        XCTAssertEqual(rE.ahead, 0, accuracy: 1e-6)

        // Heading South (180 deg): North is behind (-ahead)
        let rS = Projection.radarRelative(dx: 0, dz: 10000, heading: .pi)
        XCTAssertEqual(rS.right, 0, accuracy: 1e-6)
        XCTAssertEqual(rS.ahead, -10000, accuracy: 1e-6)

        // Heading West (270 deg): North is off the right wing (+right)
        let rW = Projection.radarRelative(dx: 0, dz: 10000, heading: 3 * .pi / 2)
        XCTAssertEqual(rW.right, 10000, accuracy: 1e-6)
        XCTAssertEqual(rW.ahead, 0, accuracy: 1e-6)

        // Live BBC radar centers on ROM aircraft cross (140, 207) and moves blip around it
        let f = FlightModel()
        f.xPlane = WorldData.objectX(1) + 128
        f.zPlane = WorldData.objectZ(1) + 3072 - 24000
        let r = BBCRenderer()
        r.headingUpRadar = true

        f.yPlaneAngle = 0
        r.render(f)
        XCTAssertEqual(r.fb.get(140, 198), Palette.white)
        XCTAssertEqual(r.fb.get(140, 200), Palette.black) // no stray pixel at legacy (140, 200)

        f.yPlaneAngle = 16384 // facing East -> runway due North is left
        r.render(f)
        XCTAssertEqual(r.fb.get(131, 207), Palette.white)

        f.yPlaneAngle = 32768 // facing South -> runway due North is behind
        r.render(f)
        XCTAssertEqual(r.fb.get(140, 216), Palette.white)

        f.yPlaneAngle = 49152 // facing West -> runway due North is right
        r.render(f)
        XCTAssertEqual(r.fb.get(149, 207), Palette.white)
    }

    func testHierarchicalWorldPointsAndBridgeSkillZone() {
        let wp = Projection.worldPoints(legacy: false)
        // Suspension Bridge tower tops (child points resolved via parent chain)
        XCTAssertEqual(wp[55]?.0, 19608)
        XCTAssertEqual(wp[55]?.1, 160)
        XCTAssertEqual(wp[55]?.2, 34406)
        XCTAssertEqual(wp[56]?.0, 20312)
        XCTAssertEqual(wp[56]?.1, 160)
        XCTAssertEqual(wp[56]?.2, 34406)

        // Acornsville Clock Tower top corners
        XCTAssertEqual(wp[201]?.0, 1248)
        XCTAssertEqual(wp[201]?.1, 512)
        XCTAssertEqual(wp[201]?.2, 1152)
        XCTAssertEqual(wp[99]?.0, 1376)
        XCTAssertEqual(wp[99]?.1, 512)
        XCTAssertEqual(wp[99]?.2, 1408)

        // Unplaced alien template meshes (objects 30...33) are omitted
        XCTAssertNil(wp[178])

        // Climbing out from Runway 36 must NOT award the bridge bonus
        let f = FlightModel()
        f.onGround = 0
        f.yPlane = 180
        f.checkFlyingSkills()
        XCTAssertEqual(f.score, 0)

        // Flying underneath the real Suspension Bridge DOES award +250
        f.xPlane = FlightModel.bridgeCenterX
        f.yPlane = 50
        f.zPlane = FlightModel.bridgeCenterZ
        f.checkFlyingSkills()
        XCTAssertEqual(f.score, 250)
        XCTAssertEqual(f.scoreBanner, "SKILL: UNDER SUSPENSION BRIDGE +250")
    }
}
