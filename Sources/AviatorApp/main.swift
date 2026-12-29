import AppKit
import AviatorCore
import BBCAppShell
import BBCController
import QuartzCore

/// The game view: draws the frame and passes keys and the mouse on.
final class GameView: NSView {
    weak var app: AppDelegate?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let app, let ctx = NSGraphicsContext.current?.cgContext else { return }
        app.screen.draw(app.session, in: ctx, size: bounds.size)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited],
                                       owner: self, userInfo: nil))
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) { super.keyDown(with: event); return }
        app?.input.keyDown(event.keyCode, repeat: event.isARepeat)
    }

    override func keyUp(with event: NSEvent) { app?.input.keyUp(event.keyCode) }
    override func flagsChanged(with event: NSEvent) { app?.input.flagsChanged(event.modifierFlags) }

    private func point(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    override func mouseMoved(with event: NSEvent) { app?.mouseMoved(point(event)) }
    override func mouseDragged(with event: NSEvent) { app?.mouseMoved(point(event)) }
    override func mouseExited(with event: NSEvent) { app?.mouseMoved(CGPoint(x: -1, y: -1)) }
    override func mouseDown(with event: NSEvent) { app?.mouseDown(point(event)) }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var view: GameView!
    let session = Session()
    let screen = Screen()
    let input = Input()
    let audio = Audio()
    lazy var controllerSession = BBCControllerSession(monitor: input.controllerMonitor, allowedModes: [.keys, .joystick])
    private var displayLink: CADisplayLink?
    private var lastTime: CFTimeInterval = 0
    private var accumulator = 0.0

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        if let saved = UserDefaults.standard.string(forKey: "stickSensitivity"),
           let level = StickSensitivity(rawValue: saved) { session.stickSensitivity = level }
        // Classic the first time the game is run, then the display last chosen with F12
        session.hiresMode = UserDefaults.standard.bool(forKey: "hiresMode")
        session.chaseView = UserDefaults.standard.bool(forKey: "chaseView")
        audio.setHires(session.hiresMode)
        // A connected controller is used from the start, unless F7 last chose the keyboard
        UserDefaults.standard.register(defaults: ["controlMode": "joystick"])
        session.useController = controllerSession.isJoystickActive
        // The collection's standard frame: a 1024 x 768 picture over the 64-high key strip
        window = BBCAppShell.makeWindow(BBCWindowConfig(title: "Aviator"), delegate: self)

        view = GameView(frame: NSRect(origin: .zero, size: window.contentLayoutRect.size))
        view.app = self
        view.autoresizingMask = [.width, .height]
        window.contentView = view
        session.openTitle()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)

        let link = view.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationDidResignActive(_ notification: Notification) { input.clearAll() }

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Aviator", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Aviator", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Aviator", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let gameItem = NSMenuItem()
        main.addItem(gameItem)
        let gameMenu = NSMenu(title: "Game")
        gameMenu.addItem(withTitle: "Pause / Resume (F9)", action: #selector(menuPause), keyEquivalent: "p")
        gameMenu.addItem(withTitle: "Return to Title (Esc)", action: #selector(menuTitle), keyEquivalent: "")
        gameItem.submenu = gameMenu

        let viewItem = NSMenuItem()
        main.addItem(viewItem)
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "BBC / Hi-Res Display (F12)", action: #selector(menuDisplay), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Chase View On / Off (C)", action: #selector(menuChase), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Next Phosphor Colour (O)", action: #selector(menuPhosphor), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Controller Stick Sensitivity (Shift+F7)", action: #selector(menuSensitivity), keyEquivalent: "")
        let fs = viewMenu.addItem(withTitle: "Toggle Full Screen", action: #selector(menuFullScreen), keyEquivalent: "f")
        fs.keyEquivalentModifierMask = [.command, .control]
        viewItem.submenu = viewMenu
        NSApp.mainMenu = main
    }

    @objc func menuSensitivity() { changeSensitivity() }

    /// Next stick sensitivity, remembered between games.
    func changeSensitivity() {
        session.cycleStickSensitivity()
        UserDefaults.standard.set(session.stickSensitivity.rawValue, forKey: "stickSensitivity")
    }

    @objc func menuPause() { session.functionKey(9) }
    @objc func menuTitle() { if session.screen != .title { session.escape() } }
    @objc func menuDisplay() { session.functionKey(12) }
    @objc func menuChase() { session.toggleChase() }
    @objc func menuPhosphor() { session.cyclePhosphor() }
    @objc func menuFullScreen() { window.toggleFullScreen(nil) }

    // MARK: Mouse

    private var strip: CGRect { Screen.layout(view.bounds.size, showStrip: session.showKeyStrip).strip }

    func mouseMoved(_ p: CGPoint) {
        let h = session.showKeyStrip ? KeyStrip.button(at: p, strip: strip) : nil
        if h != screen.hover { screen.hover = h; view.needsDisplay = true }
    }

    func handleFunctionKey(_ f: Int) {
        if f == 7 {
            if !input.hasController {
                session.useController = false
                session.showMessage("NO CONTROLLER CONNECTED - USING KEYS", 2.5)
                return
            }
            controllerSession.cycleMode()
            session.useController = controllerSession.isJoystickActive
            session.showMessage("CONTROLS: \(controllerSession.statusText(showNoController: false))", 2.5)
            return
        }
        if f == 9 {
            controllerSession.clearPauseBanner()
        }
        session.functionKey(f)
    }

    func mouseDown(_ p: CGPoint) {
        guard session.showKeyStrip, let i = KeyStrip.button(at: p, strip: strip) else { return }
        handleFunctionKey(i + 1)
    }

    // MARK: Frame loop

    @objc func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = lastTime == 0 ? 0 : min(now - lastTime, 0.25)
        lastTime = now
        accumulator += dt
        let period = 1.0 / session.framesPerSecond
        var stepped = false
        var steps = 0
        while accumulator >= period && steps < 4 {
            accumulator -= period
            steps += 1
            step(period)
            stepped = true
        }
        if steps == 4 { accumulator = 0 }
        if stepped { view.needsDisplay = true }
    }

    /// One game frame: keys, controller, the simulation, then sounds and rumble.
    func step(_ dt: Double) {
        audio.updateCooldowns(dt)
        let ctrlTick = controllerSession.tick(
            dt: dt,
            isPlaying: session.screen == .flight && !session.paused,
            isPaused: session.paused,
            allowBatteryPopup: session.screen == .flight
        )
        if ctrlTick.shouldAutoPause {
            session.paused = true
            session.useController = false
            session.showMessage("CONTROLLER DISCONNECTED - PAUSED (KEYS ACTIVE)", 4.5)
        }
        if ctrlTick.didReconnect {
            session.useController = true
            session.showMessage("CONTROLLER RECONNECTED - JOYSTICK READY", 3.5)
        }
        if controllerSession.showLowBatteryBanner && session.bannerMessage.isEmpty {
            session.showMessage("CONTROLLER BATTERY LOW (\(controllerSession.lowBatteryToastPercent)%)", 4.5)
        }
        input.useController = session.useController
        input.sensitivity = session.stickSensitivity

        // App-level keys, as the Rust version handled them outside the flight controls
        let presses = input.takePressed()
        for k in presses {
            if k == Input.K.escape { session.escape() }
            if k == Input.K.space || k == Input.K.ret || k == Input.K.enter {
                if session.paused { controllerSession.clearPauseBanner() }
                if session.continueKey() { input.dropStartKeys() }
            }
            if k == Input.K.o || (k == 111 && input.shift) { session.cyclePhosphor(); continue }
            if k == 98 && input.shift { changeSensitivity(); continue }   // Shift+F7
            if let f = Input.K.fKeys[k] { handleFunctionKey(f) }
        }

        var (controls, hotplug) = input.poll(keyPresses: presses)
        if controls.pauseToggle && session.paused {
            controllerSession.clearPauseBanner()
        }
        // The controller's A or Menu, which start a flight from the title or after a crash, do nothing else either.
        if controls.goOn && session.continueKey() { controls = FlightControls() }
        if let hotplug { session.controllerChanged(hotplug) }
        session.step(controls, dt: dt)

        for e in session.drainEvents() {
            switch e {
            case .gunfire: audio.play("gunfire")
            case .crash: audio.play("crash")
            case .stall: audio.stall()
            case .gForce: audio.gForce()
            case .touchdown: audio.play("touchdown")
            case .scoreChime: audio.play("score")
            case .engine(let band): audio.setEngine(band: band)
            case .engineStop: audio.stopEngine()
            case .hiresChanged(let on):
                audio.setHires(on)
                UserDefaults.standard.set(on, forKey: "hiresMode")
            case .chaseChanged(let on): UserDefaults.standard.set(on, forKey: "chaseView")
            case .rumble(let lo, let hi, let ms): input.rumble(low: lo, high: hi, ms: ms)
            }
        }
        // The engine is silent while paused and away from the cockpit
        if session.paused || session.screen != .flight { audio.silence() }
        if session.screen == .title { screen.titleFlight.step(dt) }
        if session.screen == .flight && !session.paused { screen.chase.follow(session.flight, dt) }
    }
}

// MARK: - Entry

let args = CommandLine.arguments
if args.contains("--trace") {
    FileHandle.standardOutput.write(Trace.run().data(using: .utf8)!)
    exit(0)
}
if let i = args.firstIndex(of: "--icon"), i + 1 < args.count {
    IconRenderer.write(to: args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    Snapshot.run(outputDirectory: args[i + 1])
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
