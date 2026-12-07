// Flight dynamics and world simulation for Acornsoft Aviator: the 6DOF flight model,
// undercarriage springs, stalls, engine and throttle, the twin guns, The Theme (the alien
// invasion), the skill zones and landings. A line-for-line port of RUST/src/flight.rs.

import Foundation

public struct Bullet {
    public var x, y, z: Int
    public var dx, dy, dz: Int
    public var life: Int
}

public struct Alien {
    public var objectId: Int
    public var state: Int
    public var slot: Int
    public var scale: Int
    public var isAlive: Bool
    public var x, y, z: Int
    public var dx, dy, dz: Int
}

public final class FlightModel {
    public static let groundY = 0
    public static let runwayWidth = 256
    public static let runwayLength = 24 * 256
    public static let maxFuel = 65
    public static let acornsvilleX = 20 * 256
    public static let acornsvilleZ = 30 * 256
    public static let townCenterX = 1580
    public static let townCenterZ = 1150
    public static let bridgeCenterX = 19960
    public static let bridgeCenterZ = 34438

    public var matrices = RotationMatrices()

    // World position
    public var xPlane = 0, yPlane = 0, zPlane = 0
    public var xPlaneAccum = 0.0, yPlaneAccum = 0.0, zPlaneAccum = 0.0
    public var authenticFps = false

    // World velocity
    public var xVelocity = 0, yVelocity = 0, zVelocity = 0
    public var xVelocityAccum = 0.0, yVelocityAccum = 0.0, zVelocityAccum = 0.0

    // Plane-relative velocity
    public var xVelocityP = 0, yVelocityP = 0, zVelocityP = 0

    // Acceleration
    public var dxVelocity = 0, dyVelocity = 0, dzVelocity = 0

    // Orientation (16-bit angles)
    public var xPlaneAngle = 0, yPlaneAngle = 0, zPlaneAngle = 0
    public var xAngleAccum = 0.0, yAngleAccum = 0.0, zAngleAccum = 0.0

    // Turn rates
    public var xTurn = 0, yTurn = 0, zTurn = 0
    public var xTurnAccum = 0.0, yTurnAccum = 0.0, zTurnAccum = 0.0
    public var dxTurn = 0, dyTurn = 0, dzTurn = 0

    // Control surfaces (-128..+127)
    public var elevatorPos = 0, rudderPos = 0, aileronPos = 0

    // Engine and systems
    public var engineStatus = 0      // 0 off, 1 running
    public var throttle = 0          // 0..1280
    public var engineRpm = 0         // 0..31
    public var fuel = FlightModel.maxFuel
    public var fuelAccumulator = 0.0
    public var refuelAccumulator = 0.0
    public var ucStatus = 1          // 1 down, 0 up
    public var flapsStatus = 0       // 0 up, 1 down
    public var brakesStatus = 1      // 1 on, 0 off

    // Flight conditions
    public var onGround = 1
    public var stalling = false
    public var gForceHigh = false
    public var crashed = false
    public var crashReason = ""
    public var reached512ft = false
    public var landingStatus = 0x40
    public var touchdownSqueal = false

    /// 0 ahead, 1 left, 2 right, 3 rear
    public var viewDirection = 0

    public var turbulence = 0

    public var bullets: [Bullet] = []
    public var gunTimer = 0

    public var themeActive = false
    public var alienWave = 1
    public var alienSpeed = 12
    public var aliens: [Alien] = []
    public var alienSpawnTimer = 0
    public var alienUpdateTimer = 0
    public var alienClock = 0.0
    /// Rust/Python v1.0 alien pace (every 4th frame at any frame rate). Only the Rust trace uses it.
    public var legacyAlienPace = false
    /// Rust/Python v1.0 6DOF flight model (including original yaw matrix sign and uncapped trim).
    public var legacyFlightModel = false
    public var alienDestroyedCount = 0
    public var tooLate = false

    public var score = 0
    public var highScore = 0
    public var scoreDisplayTimer = 0
    public var scoreBanner = ""

    /// Source of the turbulence jolts; replaceable so tests can be repeatable.
    public var random: () -> Double = { Double.random(in: 0..<1) }

    public init() { reset() }

    public func reset() {
        let rx = WorldData.objectX(1), ry = WorldData.objectY(1), rz = WorldData.objectZ(1)
        xPlane = rx + 127; yPlane = ry + 10; zPlane = rz + 1024
        xPlaneAccum = Double(xPlane); yPlaneAccum = Double(yPlane); zPlaneAccum = Double(zPlane)
        authenticFps = false

        xVelocity = 0; yVelocity = 0; zVelocity = 0
        xVelocityAccum = 0; yVelocityAccum = 0; zVelocityAccum = 0
        xVelocityP = 0; yVelocityP = 0; zVelocityP = 0
        dxVelocity = 0; dyVelocity = 0; dzVelocity = 0

        xPlaneAngle = 0; yPlaneAngle = 0; zPlaneAngle = 0
        xAngleAccum = 0; yAngleAccum = 0; zAngleAccum = 0
        xTurn = 0; yTurn = 0; zTurn = 0
        xTurnAccum = 0; yTurnAccum = 0; zTurnAccum = 0
        dxTurn = 0; dyTurn = 0; dzTurn = 0

        elevatorPos = 0; rudderPos = 0; aileronPos = 0

        engineStatus = 0; throttle = 0; engineRpm = 0
        fuel = FlightModel.maxFuel
        fuelAccumulator = 0; refuelAccumulator = 0
        ucStatus = 1; flapsStatus = 0; brakesStatus = 1

        onGround = 1
        stalling = false; gForceHigh = false; crashed = false
        crashReason = ""
        reached512ft = false
        landingStatus = 0x40
        touchdownSqueal = false

        viewDirection = 0
        turbulence = 0
        bullets.removeAll()
        gunTimer = 0

        themeActive = false
        alienWave = 1; alienSpeed = 12
        aliens.removeAll()
        alienSpawnTimer = 0; alienUpdateTimer = 0; alienClock = 0; alienDestroyedCount = 0
        tooLate = false

        score = 0
        scoreDisplayTimer = 0
        scoreBanner = ""

        updateMatrices()
    }

    public func updateMatrices() {
        matrices.compute(pitch: xPlaneAngle, yaw: yPlaneAngle, roll: zPlaneAngle, legacyYawSign: legacyFlightModel)
    }

    // MARK: Controls

    public func setElevator(_ v: Int) { elevatorPos = min(max(v, -128), 127) }
    public func setAilerons(_ v: Int) { aileronPos = min(max(v, -128), 127) }
    public func setRudder(_ v: Int) { rudderPos = min(max(v, -128), 127) }
    public func centerRudder() { rudderPos = 0 }

    public func adjustThrottle(_ delta: Int) {
        if engineStatus == 0 { return }
        throttle = min(max(throttle + delta, 0), 1280)
        engineRpm = min(throttle / 40, 31)
    }

    @discardableResult
    public func toggleEngine() -> Bool {
        if fuel <= 0 {
            engineStatus = 0; throttle = 0; engineRpm = 0
            return false
        }
        if engineStatus == 0 {
            engineStatus = 1
            if throttle == 0 { throttle = 200 }
            engineRpm = min(throttle / 40, 31)
        } else {
            engineStatus = 0; throttle = 0; engineRpm = 0
        }
        return engineStatus != 0
    }

    @discardableResult
    public func toggleUndercarriage() -> Bool {
        if onGround != 0 && ucStatus == 1 { return true }
        ucStatus = 1 - ucStatus
        return ucStatus != 0
    }

    @discardableResult
    public func toggleFlaps() -> Bool {
        flapsStatus = 1 - flapsStatus
        return flapsStatus != 0
    }

    @discardableResult
    public func toggleBrakes() -> Bool {
        brakesStatus = 1 - brakesStatus
        return brakesStatus != 0
    }

    @discardableResult
    public func cycleView() -> Int {
        viewDirection = (viewDirection + 1) % 4
        return viewDirection
    }

    public var viewName: String {
        switch viewDirection {
        case 1: return "Left"
        case 2: return "Right"
        case 3: return "Rear"
        default: return "Forward"
        }
    }

    // MARK: Weapons and The Theme

    @discardableResult
    public func triggerGuns() -> Bool {
        if gunTimer > 0 { return false }
        if onGround != 0 && brakesStatus == 1 && engineStatus == 0 && !themeActive {
            startTheme()
            return true
        }
        let (bx, by, bz) = matrices.bodyToWorld(0, 0, 3200)
        let (lx, ly, lz) = matrices.bodyToWorld(-40, -10, 20)
        bullets.append(Bullet(x: xPlane + lx, y: yPlane + ly, z: zPlane + lz,
                              dx: xVelocity + bx, dy: yVelocity + by, dz: zVelocity + bz, life: 18))
        let (rx, ry, rz) = matrices.bodyToWorld(40, -10, 20)
        bullets.append(Bullet(x: xPlane + rx, y: yPlane + ry, z: zPlane + rz,
                              dx: xVelocity + bx, dy: yVelocity + by, dz: zVelocity + bz, life: 18))
        gunTimer = 3
        return true
    }

    /// Calls off The Theme: the aliens go and the wave count starts again (the score stays).
    /// (New in the Swift version: in v1.0 F8 could only start it.)
    public func stopTheme() {
        themeActive = false
        alienWave = 1; alienSpeed = 12
        aliens.removeAll()
        alienSpawnTimer = 0; alienUpdateTimer = 0; alienClock = 0; alienDestroyedCount = 0
        tooLate = false
        showScoreBanner("THE THEME: STAND DOWN", 60)
    }

    public func startTheme() {
        themeActive = true
        aliens.removeAll()
        alienDestroyedCount = 0
        tooLate = false
        showScoreBanner("THE THEME: DEFEND ACORNSVILLE!", 60)
        for i in 0..<8 {
            let id = 16 + i
            aliens.append(Alien(objectId: id, state: 0, slot: 30, scale: 1, isAlive: true,
                                x: WorldData.objectX(id), y: WorldData.objectY(id), z: WorldData.objectZ(id),
                                dx: 0, dy: 0, dz: 0))
        }
    }

    public func updateBullets() {
        let old = bullets
        var active: [Bullet] = []
        var exploded: [Int] = []
        for var b in old {
            b.x += b.dx >> 8
            b.y += b.dy >> 8
            b.z += b.dz >> 8
            b.life -= 1
            if b.y <= FlightModel.groundY { continue }
            var hit = false
            if themeActive {
                for (i, a) in aliens.enumerated() where a.isAlive {
                    let d = (b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y) + (b.z - a.z) * (b.z - a.z)
                    let r = 120 * a.scale
                    if d < r * r {
                        hit = true
                        exploded.append(i)
                        break
                    }
                }
            }
            if !hit && b.life > 0 { active.append(b) }
        }
        bullets = active
        for i in exploded { explodeAlien(i) }
    }

    /// Set when an alien is destroyed this frame, for the explosion sound.
    public var alienExploded = false

    public func explodeAlien(_ i: Int) {
        aliens[i].isAlive = false
        alienDestroyedCount += 1
        alienExploded = true
        let state = aliens[i].state, scale = aliens[i].scale
        let pts = state == 0 ? 100 : (state < 22 ? 200 * min(scale, 4) : 1000)
        addScore(pts, "ALIEN DESTROYED +\(pts)")

        let dx = xPlane - aliens[i].x, dy = yPlane - aliens[i].y, dz = zPlane - aliens[i].z
        let dist = Double(dx * dx + dy * dy + dz * dz).squareRoot()
        if dist < 4000 {
            let shock = round64(1920.0 * (1.0 - dist / 4000.0))
            turbulence = max(turbulence, shock)
        }
        if alienDestroyedCount >= 8 {
            addScore(500, "WAVE CLEARED! BONUS +500")
            alienWave += 1
            alienSpeed += 4
            startTheme()
        }
    }

    public func updateTheme() {
        if !themeActive || crashed || tooLate { return }
        // The aliens move every 4th frame at the original 12.5 fps. The Rust and Python
        // versions counted 60 fps frames, so at 60 fps The Theme ran ~5x too fast
        // (TOO LATE after ~23 s). This keeps the original pace at either rate.
        alienClock += (authenticFps || legacyAlienPace) ? 1.0 : 12.5 / 60.0
        if alienClock < 4 - 1e-9 { return }
        alienClock = max(alienClock - 4, 0)
        alienUpdateTimer = 0

        var feeding = 0
        var hasFlying = false
        for i in aliens.indices where aliens[i].isAlive {
            if aliens[i].slot == 31 || aliens[i].slot == 32 {
                feeding += 1
                aliens[i].state += 1
                let s = aliens[i].state
                if s == 6 || s == 12 || s == 18 {
                    aliens[i].scale = min(aliens[i].scale * 2, 8)
                }
                if aliens[i].state >= 22 && !hasFlying {
                    aliens[i].slot = 33
                    aliens[i].state = 23
                    hasFlying = true
                }
            } else if aliens[i].slot == 33 {
                hasFlying = true
                aliens[i].state += 1
                let targetX = legacyFlightModel ? FlightModel.acornsvilleX : FlightModel.townCenterX
                let targetZ = legacyFlightModel ? FlightModel.acornsvilleZ : FlightModel.townCenterZ
                let dx = targetX - aliens[i].x
                let dz = targetZ - aliens[i].z
                let dist = Double(dx * dx + dz * dz).squareRoot()
                if dist < 300 {
                    tooLate = true
                    showScoreBanner("TOO LATE! ACORNSVILLE DESTROYED", 80)
                    return
                }
                let speed = Double(alienSpeed * 16)
                aliens[i].dx = round64((Double(dx) / max(dist, 1)) * speed)
                aliens[i].dz = round64((Double(dz) / max(dist, 1)) * speed)
                aliens[i].dy = aliens[i].y < 1200 ? 10 : 0
                aliens[i].x += aliens[i].dx
                aliens[i].y += aliens[i].dy
                aliens[i].z += aliens[i].dz
            }
        }
        for i in aliens.indices where aliens[i].isAlive && aliens[i].state == 0 && feeding < 2 {
            aliens[i].slot = feeding == 0 ? 31 : 32
            aliens[i].state = 1
            feeding += 1
        }
    }

    // MARK: Physics

    private func randomInRange(_ half: Int) -> Int {
        // Uniform integer in -half...half, like fastrand::i32(-half..=half).
        let n = 2 * half + 1
        return -half + min(Int(random() * Double(n)), n - 1)
    }

    public func updatePhysics() {
        if crashed { return }
        alienExploded = false
        if gunTimer > 0 { gunTimer -= 1 }

        updateBullets()
        updateTheme()
        checkFlyingSkills()

        let yPlaneHi = min(max(yPlane >> 8, 0), 127)
        let airDensity = max(16, (255 - yPlaneHi) * 2)

        // Gravity and undercarriage springs
        var yGravity = -512
        if onGround != 0 && ucStatus == 1 && dyVelocity < 0 {
            yGravity = -512 - (dyVelocity / 2 + 1)
        }
        let (_, gy, _) = matrices.pitchRollRotate(0, Double(yGravity), 0)

        // Body-relative velocity
        let (bx, by, bz) = matrices.worldToBody(Double(xVelocity), Double(yVelocity), Double(zVelocity))
        xVelocityP = bx; yVelocityP = by; zVelocityP = bz
        let forwardSpeed = zVelocityP
        let verticalSpeedP = yVelocityP
        let sideSpeedP = xVelocityP

        if yPlane >= 512 * 8 { reached512ft = true }

        // Stalls
        let groundLevel = ucStatus == 1 ? 10 : 5
        let stallThreshold = abs(verticalSpeedP) * 4
        let wasStalling = stalling
        if onGround != 0 || yPlane <= groundLevel {
            stalling = false
        } else if stalling {
            if (forwardSpeed >> 8) >= 11 && forwardSpeed > stallThreshold { stalling = false }
        } else if forwardSpeed <= stallThreshold && yPlane > groundLevel {
            stalling = true
        }
        if stalling && !wasStalling && yPlane > 160 {
            zTurn += yTurn >= 0 ? 320 : -320
        }

        // Moments and forces
        var xMoments = verticalSpeedP * 2 - ((xTurn * 250) >> 8)
        let yMoments = sideSpeedP * 2 - ((yTurn * 250) >> 8)
        let zMoments = -zTurn * 2

        let xLiftDrag = sideSpeedP * 8
        let yLiftDrag = verticalSpeedP * 8
        let zLiftDrag = forwardSpeed * 2
        let zSlipMoment = xLiftDrag

        var yFlapsLift = 0
        if zLiftDrag > 0 {
            if flapsStatus == 0 {
                let trimFlow = legacyFlightModel ? zLiftDrag : min(zLiftDrag, 9000)
                let trimNum = legacyFlightModel ? 8 : 4
                xMoments += (trimFlow * trimNum) >> 8
            } else {
                xMoments -= (zLiftDrag * 4) >> 8
                yFlapsLift = zLiftDrag
            }
        }

        let ctrlFlow = legacyFlightModel ? zLiftDrag : min(max(zLiftDrag, -8500), 8500)
        let xControls = (ctrlFlow * elevatorPos) >> 8
        let yControls = (ctrlFlow * rudderPos) >> 8
        let zControls = (ctrlFlow * aileronPos) >> 8

        let yLiftFactor = stalling ? 39 : 156
        var zDragFactor = 22
        if ucStatus == 1 { zDragFactor += 10 }
        if flapsStatus == 1 { zDragFactor += 200 }
        if engineStatus == 1 { zDragFactor += 20 }

        let gLimit = stalling ? 53 : 13
        gForceHigh = abs(yLiftDrag >> 8) >= gLimit

        let xMomentsSc = (xMoments * 212) >> 8
        let yMomentsSc = (yMoments * 201) >> 10
        let zMomentsSc = (zMoments * 204) >> 9

        let xLiftSc = (xLiftDrag * 176) >> 7
        let yLiftSc = (yLiftDrag * yLiftFactor) >> 4
        let zDragSc = (zLiftDrag * zDragFactor) >> 8

        let zSlipSc = (zSlipMoment * 40) >> 13
        let yFlapsSc = flapsStatus != 0 ? (yFlapsLift * 152) >> 6 : 0

        var xCtrlSc = (xControls * 255) >> 9
        var yCtrlSc = (yControls * 141) >> 10
        var zCtrlSc = (zControls * 190) >> 10

        if turbulence > 0 {
            let half = turbulence / 2
            if half > 0 {
                xCtrlSc += randomInRange(half)
                yCtrlSc += randomInRange(half)
                zCtrlSc += randomInRange(half)
            }
            turbulence = max(turbulence - 40, 0)
        }

        dxTurn = xMomentsSc + xCtrlSc + (gy >> 4)
        dyTurn = yMomentsSc + yCtrlSc
        dzTurn = zMomentsSc + zCtrlSc - zSlipSc

        // Thrust
        let throtSc = throttle >= 1024 ? throttle * 2 : throttle
        let thrust = engineStatus != 0 ? (throtSc * airDensity) >> 8 : 0

        let xLinear = -xLiftSc
        let yLinear = yFlapsSc - yLiftSc
        var zLinear = thrust - zDragSc

        // Ground handling
        if onGround != 0 {
            if abs(forwardSpeed) >= 20 { yTurn += rudderPos * 4 }
            dzTurn = 0
            zTurn = 0
            zPlaneAngle = 0
            zAngleAccum = 0
            zLinear -= brakesStatus == 1 ? 400 : 20

            if ucStatus == 1 {
                if abs(forwardSpeed) < 500 && elevatorPos <= 0 {
                    xPlaneAngle = 0; xTurn = 0; dxTurn = 0; xAngleAccum = 0
                } else if xPlaneAngle < 0 || xPlaneAngle > 32768 {
                    xPlaneAngle = 0; xTurn = 0; xAngleAccum = 0
                } else if xPlaneAngle > 1792 {
                    xPlaneAngle = 1792; xTurn = 0; xAngleAccum = 1792
                }
            } else if xPlaneAngle < 0 || xPlaneAngle > 32768 {
                xPlaneAngle = 0; xTurn = 0; xAngleAccum = 0
            }

            if forwardSpeed <= 10 && thrust == 0 {
                zVelocity = 0; zVelocityAccum = 0
                xVelocity = 0; xVelocityAccum = 0
                landingStatus = 0x40
                if engineStatus == 0 && brakesStatus == 1 && isOnRunway() && fuel < FlightModel.maxFuel {
                    refuelAccumulator += 1.0 / 19.2
                    if refuelAccumulator >= 1.0 {
                        let inc = trunc64(refuelAccumulator)
                        fuel = min(fuel + inc, FlightModel.maxFuel)
                        refuelAccumulator -= Double(inc)
                    }
                }
            }
        }

        // Forces into world coordinates
        var (worldFx, worldFy, worldFz) = matrices.bodyToWorld(Double(xLinear), Double(yLinear), Double(zLinear))
        worldFy -= 4096
        dxVelocity = worldFx * 2
        dyVelocity = worldFy * 2
        dzVelocity = worldFz * 2
        _ = (worldFx, worldFz)

        let dtScale = !authenticFps ? 12.5 / 60.0 : 1.0

        xVelocityAccum += (Double(dxVelocity) * dtScale) / 256.0
        yVelocityAccum += (Double(dyVelocity) * dtScale) / 256.0
        zVelocityAccum += (Double(dzVelocity) * dtScale) / 256.0
        xVelocity = round64(xVelocityAccum)
        yVelocity = round64(yVelocityAccum)
        zVelocity = round64(zVelocityAccum)

        xTurnAccum += Double(dxTurn) * dtScale
        yTurnAccum += Double(dyTurn) * dtScale
        zTurnAccum += Double(dzTurn) * dtScale
        xTurn = round64(xTurnAccum)
        yTurn = round64(yTurnAccum)
        zTurn = round64(zTurnAccum)

        let (rx, ry, rz) = matrices.rollRotate(Double(xTurn), Double(yTurn), Double(zTurn))
        let rollMult = legacyFlightModel ? 1.50 : 0.95
        xAngleAccum += (Double(rx) * 0.25) * dtScale
        yAngleAccum += (Double(ry) * 0.50) * dtScale
        zAngleAccum += (Double(rz) * rollMult) * dtScale
        xPlaneAngle = round64(xAngleAccum) & 0xFFFF
        yPlaneAngle = round64(yAngleAccum) & 0xFFFF
        zPlaneAngle = round64(zAngleAccum) & 0xFFFF

        xPlaneAccum += (Double(xVelocity) * dtScale) / 256.0
        yPlaneAccum += (Double(yVelocity) * dtScale) / 256.0
        zPlaneAccum += (Double(zVelocity) * dtScale) / 256.0
        xPlane = round64(xPlaneAccum)
        yPlane = round64(yPlaneAccum)
        zPlane = round64(zPlaneAccum)

        // Ground contact and touchdown
        touchdownSqueal = false
        let groundLevel2 = ucStatus == 1 ? 10 : 5
        if yPlaneAccum <= Double(groundLevel2) {
            yPlane = groundLevel2
            yPlaneAccum = Double(groundLevel2)
            if onGround == 0 { processTouchdown() }
            if yVelocity < 0 {
                yVelocity = 0
                yVelocityAccum = 0
            }
            onGround = 1
            stalling = false
        } else {
            onGround = 0
        }

        // Flaps retract themselves above 160 mph
        if forwardSpeed > 160 * 32 && flapsStatus == 1 { flapsStatus = 0 }

        // Fuel
        if engineStatus == 1 && throttle > 0 {
            fuelAccumulator += (Double(max(throttle, 1)) / (16.0 * 65536.0)) * (12.5 / 60.0)
            if fuelAccumulator >= 1.0 {
                let drain = trunc64(fuelAccumulator)
                fuel = max(fuel - drain, 0)
                fuelAccumulator -= Double(drain)
                if fuel == 0 {
                    engineStatus = 0; throttle = 0; engineRpm = 0
                }
            }
        }

        updateMatrices()
    }

    public func processTouchdown() {
        let descentRate = abs(yVelocity)
        let forwardSpd = abs(zVelocityP)
        var rollAngle = abs(zPlaneAngle)
        if rollAngle > 32768 { rollAngle = 65536 - rollAngle }

        if ucStatus == 0 { triggerCrash("BELLY LANDING - GEAR UP"); return }
        if descentRate > 1200 { triggerCrash("HARD IMPACT - DESCENT RATE TOO HIGH"); return }
        if rollAngle > 4500 { triggerCrash("WINGTIP GROUND CONTACT - CARTWHEEL"); return }
        if forwardSpd > 240 * 32 { triggerCrash("LANDED TOO FAST"); return }

        onGround = 1
        touchdownSqueal = true
        yVelocity = 0

        if isOnRunway() {
            if reached512ft {
                addScore(150, "PERFECT RUNWAY LANDING +150")
                reached512ft = false
            }
        } else if reached512ft {
            addScore(50, "FIELD LANDING +50")
            reached512ft = false
        }
    }

    public func isOnRunway() -> Bool {
        let dx = xPlane - WorldData.objectX(1)
        let dz = zPlane - WorldData.objectZ(1)
        return (0...FlightModel.runwayWidth).contains(dx) && (0...FlightModel.runwayLength).contains(dz)
    }

    public func triggerCrash(_ reason: String) {
        crashed = true
        crashReason = reason
        engineStatus = 0; throttle = 0; engineRpm = 0
        showScoreBanner("CRASH: \(reason)", 80)
    }

    public func checkFlyingSkills() {
        if onGround != 0 || crashed { return }
        if legacyFlightModel {
            let z = WorldData.self
            // Zone 0: the suspension bridge (legacy bug kept for Trace parity)
            let bX = (z.skillZoneHi[0] << 8) | z.skillZoneLo[0]
            let bZ = (z.skillZoneHi[2] << 8) | z.skillZoneLo[2]
            let bSize = z.skillZoneSize[0] << 8
            if abs(xPlane - bX) < bSize && abs(zPlane - bZ) < bSize {
                if yPlane > 40 && yPlane < 320 && scoreDisplayTimer == 0 {
                    addScore(250, "SKILL: UNDER SUSPENSION BRIDGE +250")
                }
            }
            // Zone 1: Acornsville High Street
            let hX = (z.skillZoneHi[1] << 8) | z.skillZoneLo[1]
            let hZ = (z.skillZoneHi[3] << 8) | z.skillZoneLo[3]
            let hSize = z.skillZoneSize[1] << 8
            if abs(xPlane - hX) < hSize && abs(zPlane - hZ) < hSize {
                if yPlane > 40 && yPlane < 250 && scoreDisplayTimer == 0 {
                    addScore(200, "SKILL: ACORNSVILLE HIGH STREET +200")
                }
            }
            return
        }

        // Suspension Bridge (Object 2 span at 19608..20312, Z=34406..34470, deck Y=80)
        if abs(xPlane - FlightModel.bridgeCenterX) < 420 && abs(zPlane - FlightModel.bridgeCenterZ) < 220 {
            if yPlane > 10 && yPlane < 85 && scoreDisplayTimer == 0 {
                addScore(250, "SKILL: UNDER SUSPENSION BRIDGE +250")
            }
        }
        // Acornsville High Street (Object 34 at X=1088..2112, Z=832..1664)
        if abs(xPlane - FlightModel.townCenterX) < 600 && abs(zPlane - FlightModel.townCenterZ) < 500 {
            if yPlane > 10 && yPlane < 260 && scoreDisplayTimer == 0 {
                addScore(200, "SKILL: ACORNSVILLE HIGH STREET +200")
            }
        }
    }

    public func addScore(_ points: Int, _ banner: String) {
        score += points
        if score > highScore { highScore = score }
        if !banner.isEmpty { showScoreBanner(banner, 40) }
    }

    public func showScoreBanner(_ msg: String, _ duration: Int) {
        scoreBanner = msg
        scoreDisplayTimer = duration
    }

    public func tickScoreTimer() {
        if scoreDisplayTimer > 0 {
            scoreDisplayTimer -= 1
            if scoreDisplayTimer == 0 { scoreBanner = "" }
        }
    }
}
