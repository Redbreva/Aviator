import AppKit
import AviatorCore
import BBCController
import CoreHaptics
import GameController

/// Keyboard and Xbox / PlayStation controller input, combined into one frame's controls.
/// Ported from RUST/src/controller.rs and the controller half of RUST/src/macos_bridge.m.
final class Input {
    // Mac virtual key codes (ANSI layout)
    enum K {
        static let a: UInt16 = 0, s: UInt16 = 1, d: UInt16 = 2, f: UInt16 = 3, g: UInt16 = 5, c: UInt16 = 8, b: UInt16 = 11
        static let w: UInt16 = 13, e: UInt16 = 14, r: UInt16 = 15, t: UInt16 = 17, o: UInt16 = 31, u: UInt16 = 32
        static let p: UInt16 = 35, l: UInt16 = 37, quote: UInt16 = 39, semicolon: UInt16 = 41
        static let comma: UInt16 = 43, period: UInt16 = 47, equals: UInt16 = 24
        static let tab: UInt16 = 48, space: UInt16 = 49, ret: UInt16 = 36, enter: UInt16 = 76, escape: UInt16 = 53
        static let left: UInt16 = 123, right: UInt16 = 124, down: UInt16 = 125, up: UInt16 = 126
        static let fKeys: [UInt16: Int] = [122: 1, 120: 2, 99: 3, 118: 4, 96: 5, 97: 6, 98: 7, 100: 8, 101: 9, 109: 10, 103: 11, 111: 12]
    }

    private var down = Set<UInt16>()
    private var pressed: [UInt16] = []
    private(set) var shift = false
    var useController = true

    let controllerMonitor = BBCControllerMonitor()
    var hasController: Bool { controllerMonitor.hasController }
    var controllerBattery: BBCControllerBattery? { controllerMonitor.battery }

    // Controller state
    private var prevConnected = false
    private var prevButtons: UInt32 = 0
    private(set) var connectedName = ""
    private var discoveryStarted = false
    private var hapticEngine: CHHapticEngine?
    private weak var hapticController: GCController?

    // MARK: Keyboard

    func keyDown(_ code: UInt16, repeat isRepeat: Bool) {
        if isRepeat { return }   // a key still held is not a new press
        pressed.append(code)
        down.insert(code)
    }

    func keyUp(_ code: UInt16) { down.remove(code) }
    func flagsChanged(_ flags: NSEvent.ModifierFlags) { shift = flags.contains(.shift) }

    /// Space or Return has just started the flight, and must be let go before it fires the guns, which on the runway
    /// would start The Theme.
    func dropStartKeys() { down.subtract([K.space, K.ret, K.enter]) }

    func clearAll() {
        down.removeAll()
        pressed.removeAll()
        shift = false
    }

    /// Keys pressed since the last call (each press once), for the app-level hotkeys.
    func takePressed() -> [UInt16] {
        defer { pressed.removeAll() }
        return pressed
    }

    private func isDown(_ codes: UInt16...) -> Bool { codes.contains { down.contains($0) } }

    // MARK: Controller

    private func currentController() -> GCController? {
        controllerMonitor.refreshController()
        return controllerMonitor.controller
    }

    struct Pad {
        var connected = false
        var lx: Float = 0, ly: Float = 0, rx: Float = 0, ry: Float = 0, l2: Float = 0, r2: Float = 0
        var buttons: UInt32 = 0
    }

    /// Reads the controller with the SDL2 conventions the Rust and Python versions use:
    /// stick y is -1 up, and the buttons are SDL's numbers 0..15.
    private func readPad() -> Pad {
        var p = Pad()
        guard let c = currentController(), let gp = c.extendedGamepad else { connectedName = ""; return p }
        p.connected = true
        var name = c.vendorName ?? ""
        if name.isEmpty { name = c.productCategory }
        connectedName = name
        p.lx = gp.leftThumbstick.xAxis.value
        p.ly = -gp.leftThumbstick.yAxis.value
        p.rx = gp.rightThumbstick.xAxis.value
        p.ry = -gp.rightThumbstick.yAxis.value
        p.l2 = gp.leftTrigger.value
        p.r2 = gp.rightTrigger.value
        var m: UInt32 = 0
        func set(_ on: Bool?, _ bit: Int) { if on == true { m |= 1 << UInt32(bit) } }
        set(gp.buttonA.isPressed, 0)
        set(gp.buttonB.isPressed, 1)
        set(gp.buttonX.isPressed, 2)
        set(gp.buttonY.isPressed, 3)
        set(gp.buttonOptions?.isPressed, 4)
        set(gp.buttonHome?.isPressed, 5)
        set(gp.buttonMenu.isPressed, 6)
        set(gp.leftThumbstickButton?.isPressed, 7)
        set(gp.rightThumbstickButton?.isPressed, 8)
        set(gp.leftShoulder.isPressed, 9)
        set(gp.rightShoulder.isPressed, 10)
        set(gp.dpad.up.isPressed, 11)
        set(gp.dpad.down.isPressed, 12)
        set(gp.dpad.left.isPressed, 13)
        set(gp.dpad.right.isPressed, 14)
        let share = c.physicalInputProfile.buttons["Button Share"]?.isPressed ?? false
        let touch = c.physicalInputProfile.buttons["Touchpad Button"]?.isPressed ?? false
        set(share || touch, 15)
        p.buttons = m
        return p
    }

    var sensitivity: StickSensitivity = .medium

    private func shaped(_ v: Float) -> Double { sensitivity.shape(Double(v)) }

    /// One frame's controls, plus a message if a controller came or went.
    /// `takeKeyPresses` hands the frame's key presses in (each press is used once).
    func poll(keyPresses: [UInt16]) -> (FlightControls, String?) {
        let pad = readPad()
        var hotplug: String? = nil
        if pad.connected && !prevConnected { hotplug = "CONTROLLER READY: \(connectedName.uppercased())" }
        else if !pad.connected && prevConnected { hotplug = "CONTROLLER DISCONNECTED" }
        let newly = pad.connected ? pad.buttons & ~prevButtons : 0
        prevConnected = pad.connected
        prevButtons = pad.buttons

        var c = FlightControls()

        // Keyboard: the BBC layout, plus the arrow keys
        var kbElev = 0.0, kbAil = 0.0, kbRud = 0.0
        if isDown(K.l, K.up) { kbElev -= 1 }
        if isDown(K.comma, K.period, K.down) { kbElev += 1 }
        if isDown(K.s, K.left) { kbAil -= 1 }
        if isDown(K.d, K.right) { kbAil += 1 }
        if isDown(K.a) { kbRud -= 1 }
        if isDown(K.semicolon, K.quote, K.equals) { kbRud += 1 }
        let kbUp = isDown(K.e) ? 1.0 : 0.0
        let kbDown = (!shift && isDown(K.w)) ? 1.0 : 0.0
        let kbFire = isDown(K.space, K.ret, K.enter)
        for k in keyPresses {
            switch k {
            case K.w where shift: c.centerRudder = true
            case K.u: c.toggleGear = true
            case K.f: c.toggleFlaps = true
            case K.b: c.toggleBrakes = true
            case K.t: c.toggleEngine = true
            case K.p: c.pauseToggle = true
            case K.r: c.restartGame = true
            case K.tab: c.viewCycle = true
            case K.g: c.toggleGunsight = true
            case K.c: c.toggleChase = true
            default: break
            }
        }

        // Controller
        var gpElev = 0.0, gpAil = 0.0, gpRud = 0.0, gpUp = 0.0, gpDown = 0.0, gpFire = false
        if pad.connected && useController {
            gpAil = shaped(pad.lx)
            gpElev = shaped(pad.ly)
            gpRud = shaped(pad.rx)
            if pad.r2 > 0.05 { gpUp = Double(pad.r2) }
            if pad.l2 > 0.05 { gpDown = Double(pad.l2) }
            let b = pad.buttons
            if b & (1 << 11) != 0 { gpUp = max(gpUp, 0.65) }
            if b & (1 << 12) != 0 { gpDown = max(gpDown, 0.65) }
            if b & (1 << 10) != 0 { gpFire = true }
            for bit in 0..<16 where newly & (1 << UInt32(bit)) != 0 {
                switch bit {
                case 0: c.toggleGear = true; c.goOn = true
                case 1: c.viewCycle = true
                case 2: c.centerRudder = true
                case 3: c.toggleEngine = true
                case 4, 15: c.restartGame = true
                case 6: c.pauseToggle = true; c.goOn = true
                case 7: c.toggleGunsight = true
                case 8: c.themeToggle = true
                case 9: c.toggleBrakes = true
                case 13: c.toggleChase = true
                case 14: c.toggleFlaps = true
                default: break
                }
            }
        }

        c.elevator = min(max(kbElev + gpElev, -1), 1)
        c.aileron = min(max(kbAil + gpAil, -1), 1)
        c.rudder = min(max(kbRud + gpRud, -1), 1)
        c.throttleUp = min(max(kbUp + gpUp, 0), 1)
        c.throttleDown = min(max(kbDown + gpDown, 0), 1)
        c.fireGuns = kbFire || gpFire
        return (c, hotplug)
    }

    // MARK: Rumble

    func rumble(low: Float, high: Float, ms: Int) {
        guard let c = currentController(), let haptics = c.haptics else { return }
        if hapticEngine == nil || hapticController !== c {
            hapticEngine = haptics.createEngine(withLocality: .default)
            hapticController = c
            guard let engine = hapticEngine else { return }
            engine.stoppedHandler = { [weak self] _ in self?.hapticEngine = nil }
            do { try engine.start() } catch { hapticEngine = nil; return }
        }
        guard let engine = hapticEngine else { return }
        let lo = max(0, min(1, low)), hi = max(0, min(1, high))
        let intensity = max(lo, hi)
        let sharpness = (lo + hi) > 0.001 ? hi / (lo + hi) : 0.5
        let ev = CHHapticEvent(eventType: .hapticContinuous,
                               parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                                            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)],
                               relativeTime: 0, duration: max(0.01, Double(ms) / 1000))
        do {
            let player = try engine.makePlayer(with: CHHapticPattern(events: [ev], parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            hapticEngine = nil
        }
    }
}
