// The game itself, without a window: flight, the screens (flight, crash, too late, title),
// pause, timing and display switches, the function keys and the saved record. The app
// feeds it controls once a frame and plays the sounds and rumbles it asks for.
// Ported from RUST/src/game.rs.

import Foundation

/// One frame's controls, from the keyboard and the controller combined.
public struct FlightControls {
    public var elevator = 0.0      // -1 dive .. +1 climb
    public var aileron = 0.0       // -1 bank left .. +1 bank right
    public var rudder = 0.0        // -1 yaw left .. +1 yaw right
    public var throttleUp = 0.0    // 0..1
    public var throttleDown = 0.0  // 0..1
    public var fireGuns = false
    public var toggleGear = false
    public var toggleFlaps = false
    public var toggleBrakes = false
    public var toggleEngine = false
    public var themeToggle = false
    public var toggleGunsight = false
    public var toggleChase = false
    public var restartGame = false
    public var viewCycle = false
    public var pauseToggle = false
    public var centerRudder = false
    /// A press that starts or carries on, away from the cockpit
    public var goOn = false

    public init() {}
}

/// What the app should play or do this frame.
public enum GameEvent: Equatable {
    case gunfire, crash, stall, gForce, touchdown, scoreChime
    case engine(band: Int)   // keep the engine note at this RPM band (0..31)
    case engineStop
    case hiresChanged(Bool)
    case chaseChanged(Bool)
    case rumble(low: Float, high: Float, ms: Int)
}

/// How strongly the controller's sticks move the controls. HIGH is the v1.0 (Rust and
/// Python) feel; MEDIUM and LOW soften the centre and limit full stick.
public enum StickSensitivity: String, CaseIterable {
    case low = "LOW", medium = "MEDIUM", high = "HIGH"

    /// Response curve exponent (after the dead zone) and the most a full stick gives.
    public var curve: (exponent: Double, scale: Double) {
        switch self {
        case .low: return (2.6, 0.45)
        case .medium: return (2.2, 0.65)
        case .high: return (1.35, 1.0)
        }
    }

    /// Shapes one stick axis (-1...1) after a 0.12 dead zone.
    public func shape(_ x: Double) -> Double {
        let dead = 0.12
        if abs(x) < dead { return 0 }
        let norm = min((abs(x) - dead) / (1 - dead), 1)
        return (x > 0 ? 1 : -1) * pow(norm, curve.exponent) * curve.scale
    }

    public var next: StickSensitivity {
        switch self { case .low: return .medium; case .medium: return .high; case .high: return .low }
    }
}

/// The pages in front of a flight: the title, and one press away the keys and how to play.
public enum TitleInfo { case none, controls, briefing }

public enum GameScreen: String {
    case title = "TITLE", flight = "FLIGHT", crashed = "CRASHED", gameOver = "GAME_OVER"
}

/// The record kept between games (same fields as the Python and Rust versions' JSON).
public struct SavedRecords: Codable {
    public var high_score: Int = 0
    public var best_pilot: String = "FLT LT CRAMMOND"
    public var game: String = "Acornsoft Aviator (1983 BBC Model B)"
    public var aircraft: String = "Supermarine Spitfire Mk II"
    public var engine: String = "Rolls-Royce Merlin XII"

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        high_score = (try? c.decode(Int.self, forKey: .high_score)) ?? 0
        best_pilot = (try? c.decode(String.self, forKey: .best_pilot)) ?? "FLT LT CRAMMOND"
    }
}

public final class Session {
    public let flight = FlightModel()
    public let bbc = BBCRenderer()

    public var screen: GameScreen = .flight
    public var info: TitleInfo = .none
    public var paused = false
    public var authenticFps = false
    public var hiresMode = false
    /// The picture from behind the Spitfire, in the corner of the Hi-Res view
    public var chaseView = false
    public var phosphor: Phosphor = .classic
    public var scanlines = true
    public var useController = true
    public var showKeyStrip = true
    public var stickSensitivity: StickSensitivity = .medium

    public private(set) var highScore = 0
    public private(set) var bestPilot = "FLT LT CRAMMOND"
    public var bannerMessage = ""
    public var bannerTimer = 0.0

    public private(set) var events: [GameEvent] = []
    private let recordsURL: URL?

    /// The record file: ~/Library/Application Support/Aviator/aviator_records.json.
    public static func defaultRecordsURL() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent("Aviator", isDirectory: true).appendingPathComponent("aviator_records.json")
    }

    public init(recordsURL: URL? = Session.defaultRecordsURL()) {
        self.recordsURL = recordsURL
        if let url = recordsURL, let data = try? Data(contentsOf: url),
           let rec = try? JSONDecoder().decode(SavedRecords.self, from: data) {
            highScore = rec.high_score
            bestPilot = rec.best_pilot
        }
        flight.highScore = highScore
        bbc.wrapBanners = true
        bbc.headingUpRadar = true
        bannerMessage = "ACORNSOFT AVIATOR - READY FOR TAKEOFF"
        bannerTimer = 3.0
        flight.showScoreBanner("ACORNSOFT AVIATOR - READY FOR TAKEOFF", 180)
    }

    /// Takes the events gathered since the last call.
    public func drainEvents() -> [GameEvent] {
        defer { events.removeAll() }
        return events
    }

    public func showMessage(_ text: String, _ duration: Double) {
        bannerMessage = text
        bannerTimer = duration
        flight.showScoreBanner(text, round64(duration * 60.0))
    }

    public func saveRecords() {
        guard let url = recordsURL else { return }
        var rec = SavedRecords()
        rec.high_score = highScore
        rec.best_pilot = bestPilot
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(rec) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url)
    }

    public func restartFlight() {
        flight.reset()
        events.append(.engineStop)
        paused = false
        screen = .flight
        showMessage("RUNWAY 36 - ENGINE OFF - BRAKES ON", 2.5)
    }

    private func fireGuns() {
        if flight.triggerGuns() {
            events.append(.gunfire)
            events.append(.rumble(low: 0.4, high: 0.6, ms: 120))
        }
    }

    private func toggleEngine() {
        let running = flight.toggleEngine()
        if !running { events.append(.engineStop) }
        showMessage(running ? "ENGINE RUNNING" : "ENGINE STOPPED", 2.0)
    }

    /// F8, the strip button and the right-stick click: The Theme on, or off again.
    private func toggleTheme() {
        if flight.themeActive {
            flight.stopTheme()
        } else {
            flight.startTheme()
            events.append(.scoreChime)
        }
    }

    /// F1..F12, from the keyboard or the strip under the screen.
    public func functionKey(_ n: Int) {
        // On the title page only these keys do anything
        if screen == .title {
            switch n {
            case 1: continueKey(); return
            case 6: info = info == .controls ? .none : .controls; return
            case 8: info = info == .briefing ? .none : .briefing; return
            case 7, 11, 12: break
            default: return
            }
        }
        switch n {
        case 1: flight.cycleView()
        case 2: toggleEngine()
        case 3: flight.toggleUndercarriage()
        case 4: flight.toggleFlaps()
        case 5: flight.toggleBrakes()
        case 6: fireGuns()
        case 7: useController.toggle()
        case 8: toggleTheme()
        case 9: paused.toggle()
        case 10: restartFlight()
        case 11:
            authenticFps.toggle()
            flight.authenticFps = authenticFps
            showMessage("TIMING: " + (authenticFps ? "AUTHENTIC 1983 BBC 12.5 FPS" : "MODERN SMOOTH 60 FPS"), 2.0)
        case 12:
            hiresMode.toggle()
            events.append(.hiresChanged(hiresMode))
            showMessage("GRAPHICS: " + (hiresMode ? "NATIVE HI-RES VECTOR MODE (1024x768)" : "AUTHENTIC BBC MODE 5 (160x256)"), 2.5)
        default: break
        }
    }

    /// C, the View menu and the D-pad's left: the chase view on or off. Only the Hi-Res view has one.
    public func toggleChase() {
        guard screen == .flight else { return }
        guard hiresMode else { showMessage("CHASE VIEW IS IN HI-RES ONLY - PRESS F12", 2.5); return }
        chaseView.toggle()
        events.append(.chaseChanged(chaseView))
        showMessage("CHASE VIEW " + (chaseView ? "ON" : "OFF"), 1.5)
    }

    public func cyclePhosphor() {
        phosphor = phosphor.next
        showMessage("PHOSPHOR: \(phosphor.rawValue)", 2.0)
    }

    public func cycleStickSensitivity() {
        stickSensitivity = stickSensitivity.next
        showMessage("STICK SENSITIVITY: \(stickSensitivity.rawValue)", 2.0)
    }

    /// The title page, with no message left over from before.
    public func openTitle() {
        screen = .title
        info = .none
        bannerMessage = ""
        bannerTimer = 0
    }

    /// Escape: back from a page of information to the title, or between the title page and the flight.
    public func escape() {
        if screen != .title { openTitle() } else if info != .none { info = .none } else { screen = .flight }
    }

    /// Space or Return on the title, crash and too-late screens. Returns true if it restarted.
    @discardableResult
    public func continueKey() -> Bool {
        guard screen == .title || screen == .crashed || screen == .gameOver else { return false }
        info = .none
        restartFlight()
        return true
    }

    public func controllerChanged(_ message: String) {
        showMessage(message, 3.0)
        events.append(.scoreChime)
    }

    /// The frame rate the game runs at.
    public var framesPerSecond: Double { authenticFps ? 13 : 60 }

    /// Runs one frame. `dt` is the real time since the last frame, in seconds.
    public func step(_ c: FlightControls, dt: Double) {
        if bannerTimer > 0 {
            bannerTimer = max(bannerTimer - dt, 0)
            if bannerTimer <= 0 { bannerMessage = "" }
        }
        flight.tickScoreTimer()

        // P (or Options) pauses and resumes, whatever the screen.
        if c.pauseToggle && screen == .flight { paused.toggle() }

        guard screen == .flight && !paused else { return }

        flight.setElevator(round64(c.elevator * 127))
        flight.setAilerons(round64(c.aileron * 127))
        if abs(c.rudder) > 0.05 {
            flight.setRudder(round64(c.rudder * 127))
        } else if c.centerRudder {
            flight.centerRudder()
        }
        if c.throttleUp > 0.05 { flight.adjustThrottle(round64(c.throttleUp * 60)) }
        if c.throttleDown > 0.05 { flight.adjustThrottle(-round64(c.throttleDown * 60)) }

        if c.fireGuns { fireGuns() }
        if c.toggleEngine { toggleEngine() }
        if c.toggleGear { flight.toggleUndercarriage() }
        if c.toggleFlaps { flight.toggleFlaps() }
        if c.toggleBrakes { flight.toggleBrakes() }
        if c.viewCycle { flight.cycleView() }
        if c.toggleGunsight { bbc.showGunsights.toggle() }
        if c.toggleChase { toggleChase() }
        if c.themeToggle { toggleTheme() }
        if c.restartGame { restartFlight() }

        flight.updatePhysics()

        events.append(flight.engineStatus == 1 ? .engine(band: flight.engineRpm) : .engineStop)
        if flight.touchdownSqueal {
            events.append(.touchdown)
            events.append(.rumble(low: 0.5, high: 0.5, ms: 200))
        }
        if flight.stalling {
            events.append(.stall)
            events.append(.rumble(low: 0.3, high: 0.3, ms: 80))
        }
        if flight.gForceHigh { events.append(.gForce) }

        if flight.crashed {
            events.append(.crash)
            events.append(.rumble(low: 1.0, high: 1.0, ms: 600))
            screen = .crashed
            recordScore()
        } else if flight.tooLate {
            screen = .gameOver
            recordScore()
        }
    }

    private func recordScore() {
        if flight.score > highScore {
            highScore = flight.score
            saveRecords()
        }
    }
}
