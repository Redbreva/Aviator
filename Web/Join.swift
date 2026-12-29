import AppleShims
import AviatorCore
import BBCController

/// What the Mac's AppDelegate keeps between frames, and how it starts. The rest of it, from main.swift, is the class AppDelegate made from
/// this one.
class Player {
    /// The Mac's view, as far as the game needs one.
    final class View { var bounds = CGRect.zero, needsDisplay = true }
    let view = View(), session = Session(), screen = Screen(), input = Input(), audio = Audio()
    lazy var controllerSession = BBCControllerSession(monitor: input.controllerMonitor, allowedModes: [.keys, .joystick])
    var lastTime = 0.0, accumulator = 0.0
    /// How far the stick has been held to the right, for the tests.
    var banked = 0.0

    init() {
        let settings = UserDefaults.standard
        if let saved = settings.string(forKey: "stickSensitivity"), let level = StickSensitivity(rawValue: saved) { session.stickSensitivity = level }
        session.hiresMode = settings.bool(forKey: "hiresMode")
        session.chaseView = settings.bool(forKey: "chaseView")
        audio.setHires(session.hiresMode)
        if settings.string(forKey: "controlMode") == nil { settings.set("joystick", forKey: "controlMode") }
        session.useController = controllerSession.isJoystickActive
        session.openTitle()
    }
}

func makeGame() -> PaintedGame { AppDelegate() }

/// Puts Scenery.mesh back as the game expects it, after Export.swift has laid it out to pack smaller.
func scenery(_ from: URL) -> Bytes? {
    guard let packed = try? Bytes(contentsOf: from) else { return nil }
    let words = packed.withUnsafeBytes { Array($0.bindMemory(to: UInt32.self)) }, models = Int(words[1])
    var out = words, at = 2 + models * 5
    for model in 0..<models {
        let head = words[(2 + model * 5)...].prefix(5).map { Int(truncatingIfNeeded: $0) }, points = head[2], corners = head[3] + head[4]
        for part in 0..<5 { for i in 0..<points { out[at + i * 5 + part] = words[at + part * points + i] } }
        at += points * 5 + corners
    }
    return out.withUnsafeBufferPointer { Bytes(buffer: $0) }
}

/// What the Mac's GameView and window do.
extension AppDelegate: PaintedGame {
    /// The page keeps what it last drew, so when the game has no new frame there is nothing to do.
    func drawFrame(_ ctx: CGContext, _ size: CGSize) {
        if size != view.bounds.size { view.needsDisplay = true }
        view.bounds.size = size
        tick(WebClock.now)
        guard view.needsDisplay else { return }
        view.needsDisplay = false
        if session.screen == .flight && !session.paused { banked += Double(session.flight.aileronPos) / 127 }
        screen.draw(session, in: ctx, size: size)
    }

    func keyDown(_ k: WebKey) { input.keyDown(k.keyCode, repeat: k.isARepeat) }
    func keyUp(_ k: WebKey) { input.keyUp(k.keyCode) }
    func modifiers(shift: Bool, control: Bool) { input.flagsChanged(shift ? .shift : []) }
    func mouse(_ kind: Int32, _ button: Int, _ p: CGPoint) {
        if kind == 1 { if button == 0 { mouseDown(p) } } else { mouseMoved(kind == 3 ? CGPoint(x: -1, y: -1) : p) }
    }

    /// The two shortcuts in the Mac's menus: Pause / Resume, and Toggle Full Screen.
    func command(_ letter: String) -> Bool {
        switch letter {
        case "p": menuPause()
        case "f": js_fullscreen()
        default: return false
        }
        return true
    }

    /// Pauses too, which the Mac game doesn't: a browser stops drawing a page that is out of sight.
    func leave() {
        input.clearAll()
        if session.screen == .flight { session.paused = true }
    }
    func fullscreen(_ on: Bool) {}
    var numberKeysInPlay: Int { 0 }

    /// 0 the score, 1 the height in feet, 2 the airspeed, 3 the aliens left, 4 the title page, a flight or its end, 8 the engine, 9 the gear,
    /// 10 the flaps, 11 the brakes, 12 the throttle, 13 the frames a second, 14 the window looked through, 15 which page is over the title,
    /// 16 The Theme, 17 the gunsight, 18 the elevator, 19 the rudder, 20 the monitor, 21 the best score, 22 the stick's sensitivity, 23
    /// whether a controller is used, 24 the chase view.
    func testState(_ which: Int32) -> Double {
        let f = session.flight
        switch which {
        case 0: return Double(f.score)
        case 1: return Double(f.yPlane / 4)
        case 2: return Projection.airspeed(f)
        case 3: return Double(f.aliens.filter(\.isAlive).count)
        case 4: return session.screen == .title ? 0 : session.screen == .flight ? 1 : 3
        case 5: return session.hiresMode ? 0 : 2
        case 6: return session.paused ? 1 : 0
        case 7: return banked
        case 8: return Double(f.engineStatus)
        case 9: return Double(f.ucStatus)
        case 10: return Double(f.flapsStatus)
        case 11: return Double(f.brakesStatus)
        case 12: return Double(f.throttle)
        case 13: return session.framesPerSecond
        case 14: return Double(f.viewDirection)
        case 15: return session.info == .none ? 0 : session.info == .controls ? 1 : 2
        case 16: return f.themeActive ? 1 : 0
        case 17: return session.bbc.showGunsights ? 1 : 0
        case 18: return Double(f.elevatorPos)
        case 19: return Double(f.rudderPos)
        case 20: return Double(Phosphor.allCases.firstIndex(of: session.phosphor)!)
        case 21: return Double(session.highScore)
        case 22: return Double(StickSensitivity.allCases.firstIndex(of: session.stickSensitivity)!)
        case 23: return session.useController ? 1 : 0
        case 24: return session.chaseView ? 1 : 0
        default: return 0
        }
    }

    /// 0 a flight on the runway, 1 one in the air, which may be 0 coming to the bridge, 1 to the town or 2 high over the hills, 2 the title
    /// page, 3 on the ground with no wheels down, which is a crash, 4 points, 5 as many frames of flight with nobody at the controls.
    func testSet(_ which: Int32, _ value: Int) {
        let f = session.flight
        switch which {
        case 0, 1:
            session.continueKey()
            session.restartFlight()
            session.info = .none
            guard which == 1 else { return }
            let (x, y, z, heading) = [(19960, 135, 33050, 0), (2750, 420, 2750, 39321), (15000, 4000, 20000, 8192)][value]
            (f.xPlane, f.yPlane, f.zPlane, f.yPlaneAngle) = (x, y, z, heading)
            (f.xPlaneAccum, f.yPlaneAccum, f.zPlaneAccum, f.yAngleAccum) = (Double(x), Double(y), Double(z), Double(heading))
            (f.engineStatus, f.throttle, f.engineRpm, f.ucStatus, f.brakesStatus, f.onGround) = (1, 960, 24, 0, 0, 0)
            f.updateMatrices()
            (f.xVelocity, f.yVelocity, f.zVelocity) = f.matrices.bodyToWorld(0, 0, 4200)
            (f.xVelocityAccum, f.yVelocityAccum, f.zVelocityAccum) = (Double(f.xVelocity), Double(f.yVelocity), Double(f.zVelocity))
        case 2: session.paused = false; session.openTitle()
        case 3: (f.onGround, f.ucStatus, f.yPlaneAccum) = (0, 0, 1)
        case 4: f.addScore(value, "")
        default: for _ in 0..<value { session.step(FlightControls(), dt: 1 / 60) }
        }
        view.needsDisplay = true
    }
}

// MARK: The Mac's proofs, run in the browser

/// Draws the moments of flight that the Mac's --snapshot saves, up to the n-th, counting from 1, and says how many there are.
@_expose(wasm, "test_picture") @_cdecl("test_picture")
public func testPicture(_ n: Int32) -> Int32 {
    var count: Int32 = 0
    Snapshot.run { session, screen, name in
        count += 1
        guard count <= n else { return }
        canvas.begin(scaleX: 2, scaleY: 2, shadows: 1)        // the Mac's are drawn that way
        screen.draw(session, in: canvas, size: CGSize(width: 1024, height: 832))
        canvas.show()
    }
    return count
}

nonisolated(unsafe) var traced: [UInt8] = []
/// Leaves a part of what the Mac's --trace prints in the inbox, in parts of 256 KB from 0.
@_expose(wasm, "test_trace") @_cdecl("test_trace")
public func testTrace(_ part: Int32) -> Int32 {
    if part == 0 { traced = Array(Trace.run().utf8) }
    let some = traced.dropFirst(Int(part) << 18).prefix(1 << 18)
    some.withUnsafeBytes { if $0.count > 0 { inbox.copyMemory(from: $0.baseAddress!, byteCount: $0.count) } }
    return Int32(some.count)
}
