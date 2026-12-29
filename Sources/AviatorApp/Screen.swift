import AppKit
import AviatorCore
import BBCFrame

/// Draws one whole frame into a window-sized flipped context: the letterboxed 1024x768 game,
/// the title page or overlays, and the function key strip. Ported from the drawing half of
/// RUST/src/game.rs and RUST/src/key_strip.rs.
final class Screen {
    static let logicalW: CGFloat = 1024, canopyAndDash: CGFloat = 768, stripH: CGFloat = 64

    var hover: Int? = nil
    let titleFlight = TitleFlight()
    let chase = ChaseCamera()
    private var flasher = 0

    struct Layout {
        var game: CGRect
        var strip: CGRect
        var scale: CGFloat
    }

    static func layout(_ size: CGSize, showStrip: Bool) -> Layout {
        let sh = showStrip ? stripH : 0
        let lh = canopyAndDash + sh
        let s = max(min(size.width / logicalW, size.height / lh), 0.1)
        let tw = logicalW * s, th = lh * s
        let ox = (size.width - tw) / 2, oy = (size.height - th) / 2
        return Layout(game: CGRect(x: ox, y: oy, width: logicalW * s, height: canopyAndDash * s),
                      strip: CGRect(x: ox, y: oy + canopyAndDash * s, width: logicalW * s, height: sh * s),
                      scale: s)
    }

    func draw(_ session: Session, in ctx: CGContext, size: CGSize) {
        let p = Painter(ctx: ctx)
        p.rectFilled(CGRect(origin: .zero, size: size), Painter.color(0, 0, 0))
        let l = Screen.layout(size, showStrip: session.showKeyStrip)
        ctx.saveGState()
        ctx.clip(to: l.game)
        if session.screen == .title {
            drawTitle(p, l.game, session)
        } else {
            if session.hiresMode {
                HiResView.draw(p, rect: l.game, flight: session.flight, session: session,
                               chase: session.chaseView && session.screen == .flight ? chase : nil, flasher: &flasher)
            } else {
                session.bbc.render(session.flight)
                if let img = Screen.bbcImage(session) { p.image(img, in: l.game) }
            }
            if session.screen == .crashed { drawCrash(p, l.game, l.scale, session) }
            else if session.screen == .gameOver { drawGameOver(p, l.game, l.scale, session) }
            if session.paused {
                p.text(CGPoint(x: l.game.midX, y: l.game.minY + 220 * l.scale), .centerTop, "PAUSED", 28 * l.scale, Painter.color(255, 230, 80))
            }
        }
        ctx.restoreGState()
        if session.showKeyStrip { KeyStrip.draw(p, l.strip, l.scale, session, hover: hover) }
    }

    static func bbcImage(_ session: Session) -> CGImage? {
        let px = session.bbc.present(scanlines: session.scanlines, phosphor: session.phosphor)
        let data = px.withUnsafeBufferPointer { Data(buffer: $0) } as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        let info = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)
        return CGImage(width: 1024, height: 768, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 1024 * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info, provider: provider,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private static let logo: CGImage? = {
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
        return TitleLogo.image("AVIATOR", width: 1720, height: 380, style: TitleLogo.Style(
            fade: [(0, c(1, 1, 0.92)), (0.45, c(1, 0.86, 0.36)), (0.55, c(0.93, 0.56, 0.12)), (1, c(0.62, 0.2, 0.05))],
            glow: c(1, 0.62, 0.2)))
    }()

    /// The title page over the demonstration flight, or the page of keys or of how to play.
    private func drawTitle(_ p: Painter, _ g: CGRect, _ session: Session) {
        let demo = titleFlight.session
        (demo.hiresMode, demo.phosphor, demo.scanlines) = (session.hiresMode, session.phosphor, session.scanlines)
        if session.hiresMode {
            let soft = TitleBackdrop.picture { ctx in
                HiResView.draw(Painter(ctx: ctx), rect: CGRect(x: 0, y: 0, width: 1024, height: 768), flight: demo.flight, session: demo, flasher: &flasher)
            }
            if let soft { p.image(soft, in: g, smooth: true) }
        } else {
            demo.bbc.render(demo.flight)
            if let img = Screen.bbcImage(demo) { p.image(img, in: g) }
        }
        let phosphor: BBCRGBA? = switch session.phosphor {
        case .classic: nil
        case .green: bbcLinearColor(45 / 255, 1, 70 / 255)
        case .amber: bbcLinearColor(1, 185 / 255, 45 / 255)
        }
        PagePainter.draw(in: p.ctx, picture: g, flipped: true, hires: session.hiresMode, phosphor: phosphor) { page in
            switch session.info {
            case .none:
                let bright = Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) < 0.5
                page.draw(Screen.titlePage(session), logo: Screen.logo, bright: bright)
            case .controls: page.draw(Screen.controls)
            case .briefing: page.draw(Screen.briefing)
            }
        }
    }

    private static func titlePage(_ session: Session) -> TitlePage {
        let (r, y) = (BBCTitle.red, BBCTitle.yellow)
        return TitlePage(
            title: "AVIATOR", titleRows: [y, y, y, y, r, r, r, r],
            credit: "ACORNSOFT 1983   ·   BY GEOFF CRAMMOND",
            tagline: session.bannerMessage.isEmpty ? "TAKE THE SPITFIRE UP.  BRING IT BACK." : session.bannerMessage,
            prompt: "PRESS SPACE OR F1 TO FLY",
            rows: [.init("STATION RECORD", String(format: "%05d", session.highScore)), .init("HELD BY", String(session.bestPilot.prefix(20)))],
            numbered: false, hint: "F6 CONTROLS   ·   F8 BRIEFING   ·   F12 DISPLAY")
    }

    private static let controls = InfoPage("CONTROLS", sections: [
        .init("KEYBOARD", rows: [
            .init("NOSE UP, DOWN", "<  L,  OR ARROWS"),
            .init("BANK LEFT, RIGHT", "S  D,  OR ARROWS"),
            .init("RUDDER LEFT, RIGHT, CENTRE", "A  +  SHIFT-W"),
            .init("THROTTLE OPEN, CLOSE", "E  W"),
            .init("ENGINE,  GEAR,  FLAPS,  BRAKES", "T  U  F  B"),
            .init("FIRE GUNS", "SPACE OR RETURN"),
            .init("CHANGE VIEW,  GUNSIGHT,  CHASE VIEW", "TAB  G  C"),
            .init("PAUSE,  START AGAIN,  TITLE", "P  R  ESC"),
        ]),
        .init("CONTROLLER, CHOSEN WITH F7", rows: [
            .init("NOSE AND BANK,  RUDDER", "LEFT STICK,  RIGHT STICK"),
            .init("THROTTLE OPEN, CLOSE", "R2  L2,  OR D-PAD UP, DOWN"),
            .init("ENGINE,  GEAR", "Y / TRIANGLE,  A / CROSS"),
            .init("FLAPS,  BRAKES", "D-PAD RIGHT,  L1"),
            .init("FIRE GUNS,  CHANGE VIEW", "R1,  B / CIRCLE"),
            .init("CHASE VIEW, IN HI-RES", "D-PAD LEFT"),
            .init("PAUSE,  START AGAIN", "MENU / OPTIONS,  VIEW / SHARE"),
        ]),
    ], foot: "F6 OR ESC TO GO BACK   ·   SPACE TO FLY")

    private static let briefing = InfoPage("BRIEFING", sections: [
        .init(text: ["You are parked on Runway 36 in a Supermarine Spitfire Mk II,", "with the engine off and the brakes on."]),
        .init("TAKE-OFF", text: ["Engine on (T), brakes off (B), and open the throttle (E).", "Lift the nose at about 100 mph, then raise the gear (U)."]),
        .init("LANDING", text: ["Gear down, flaps down, throttle back. Touch down gently, level", "and on the runway."]),
        .init("POINTS", rows: [
            .init("UNDER THE SUSPENSION BRIDGE", "250"),
            .init("LOW DOWN ACORNSVILLE HIGH STREET", "200"),
            .init("LANDING ON THE RUNWAY, FROM ABOVE 512 FT", "150"),
            .init("LANDING IN A FIELD", "50"),
        ]),
        .init("THE THEME", text: ["Fire the guns while parked, or press F8 in flight. Eight aliens", "land, feed and grow, then fly at Acornsville one by one.", "Shoot them all down before one reaches the town."]),
    ], foot: "F8 OR ESC TO GO BACK   ·   SPACE TO FLY")

    private func banner(_ p: Painter, _ g: CGRect, _ s: CGFloat, _ bg: CGColor) -> CGRect {
        let r = CGRect(x: g.minX, y: g.minY + 200 * s, width: g.width, height: 200 * s)
        p.rectFilled(r, bg)
        return r
    }

    private func drawCrash(_ p: Painter, _ g: CGRect, _ s: CGFloat, _ session: Session) {
        let r = banner(p, g, s, Painter.premultiplied(40, 10, 10, 220))
        p.text(CGPoint(x: g.midX, y: r.minY + 20 * s), .centerTop, "CRASH!", 28 * s, Painter.color(255, 70, 70))
        p.text(CGPoint(x: g.midX, y: r.minY + 75 * s), .centerTop, session.flight.crashReason, 20 * s, Painter.color(255, 220, 220))
        p.text(CGPoint(x: g.midX, y: r.minY + 130 * s), .centerTop, "PRESS SPACE OR F10 TO RESTART", 18 * s, Painter.color(255, 255, 120))
    }

    private func drawGameOver(_ p: Painter, _ g: CGRect, _ s: CGFloat, _ session: Session) {
        let r = banner(p, g, s, Painter.premultiplied(50, 10, 10, 220))
        p.text(CGPoint(x: g.midX, y: r.minY + 20 * s), .centerTop, "TOO LATE!", 28 * s, Painter.color(255, 60, 60))
        p.text(CGPoint(x: g.midX, y: r.minY + 70 * s), .centerTop, "ACORNSVILLE HAS BEEN DESTROYED", 20 * s, Painter.color(255, 210, 210))
        p.text(CGPoint(x: g.midX, y: r.minY + 110 * s), .centerTop, String(format: "FINAL DEFENSE SCORE: %05d PTS", session.flight.score), 18 * s, Painter.color(255, 235, 100))
        p.text(CGPoint(x: g.midX, y: r.minY + 150 * s), .centerTop, "PRESS SPACE OR F10 TO RESTART", 18 * s, Painter.color(255, 255, 120))
    }
}

/// The clickable BBC function key strip under the screen.
enum KeyStrip {
    static let buttons = 12

    /// Where button `i` sits: twelve keys across, as in Manic Miner and Sentinel.
    static func buttonRect(_ strip: CGRect, _ i: Int) -> CGRect {
        let s = strip.width / 1024
        let margin = 8 * s, gap = 4 * s
        let bw = (strip.width - 2 * margin - gap * CGFloat(buttons - 1)) / CGFloat(buttons)
        return CGRect(x: strip.minX + margin + CGFloat(i) * (bw + gap), y: strip.minY + 6 * s, width: bw, height: strip.height - 12 * s)
    }

    static func button(at pt: CGPoint, strip: CGRect) -> Int? {
        guard strip.contains(pt) else { return nil }
        return (0 ..< buttons).first { buttonRect(strip, $0).contains(pt) }
    }

    static func specs(_ session: Session) -> [(String, String, [String])] {
        let f = session.flight
        let gfx: String
        if session.hiresMode { gfx = "Hi-Res" }
        else if session.phosphor == .green { gfx = "BBC Green" }
        else if session.phosphor == .amber { gfx = "BBC Amber" }
        else { gfx = "BBC Mode" }
        if session.screen == .title {
            return [
                ("F1", "SPC", ["Fly", "Take off"]),
                ("F2", "", []), ("F3", "", []), ("F4", "", []), ("F5", "", []),
                ("F6", "", ["Controls", session.info == .controls ? "OPEN" : ""]),
                ("F7", "", ["Fly with", session.useController ? "JOYSTICK" : "KEYS"]),
                ("F8", "", ["Briefing", session.info == .briefing ? "OPEN" : ""]),
                ("F9", "", []), ("F10", "", []),
                ("F11", "", ["Timing", session.authenticFps ? "12.5 FPS" : "60 FPS"]),
                ("F12", "", ["Display", gfx]),
            ]
        }
        return [
            ("F1", "TAB", ["View", f.viewName]),
            ("F2", "T", ["Engine", f.engineStatus == 1 ? "RUN" : "OFF"]),
            ("F3", "U", ["Gear", f.ucStatus == 1 ? "DOWN" : "UP"]),
            ("F4", "F", ["Flaps", f.flapsStatus == 1 ? "DOWN" : "UP"]),
            ("F5", "B", ["Brakes", f.brakesStatus == 1 ? "ON" : "OFF"]),
            ("F6", "RET", ["Fire Guns", ".303 Cal"]),
            ("F7", "", ["Fly with", session.useController ? "JOYSTICK" : "KEYS"]),
            ("F8", "", ["The Theme", "Defense"]),
            ("F9", "P", ["Pause", "Flight"]),
            ("F10", "R", ["Restart", "Mission"]),
            ("F11", "", ["Timing", session.authenticFps ? "12.5 FPS" : "60 FPS"]),
            ("F12", "", ["Display", gfx]),
        ]
    }

    /// The strip in the style of Manic Miner and Sentinel: red bevelled keys on a dark bar, the key
    /// name in cream, its title in white and its setting in yellow. F12 is blue in Hi-Res.
    static func draw(_ p: Painter, _ strip: CGRect, _ scale: CGFloat, _ session: Session, hover: Int?) {
        let s = max(strip.width / 1024, 0.25)
        p.rectFilled(strip, Painter.color(28, 26, 24))
        p.line(CGPoint(x: strip.minX, y: strip.minY), CGPoint(x: strip.maxX, y: strip.minY), max(2 * s, 1), Painter.color(110, 98, 82))
        for (i, (fk, nk, lines)) in specs(session).enumerated() {
            let r = buttonRect(strip, i)
            let dim = lines.isEmpty
            let hovered = hover == i && !dim
            let on = i == buttons - 1 && session.hiresMode
            let base: CGColor, top: CGColor, bottom: CGColor
            if dim {
                base = Painter.color(72, 34, 30); top = Painter.color(92, 46, 40); bottom = Painter.color(42, 18, 16)
            } else if on {
                base = hovered ? Painter.color(64, 158, 228) : Painter.color(44, 132, 200)
                top = Painter.color(110, 195, 255); bottom = Painter.color(20, 68, 115)
            } else {
                base = hovered ? Painter.color(218, 52, 34) : Painter.color(186, 36, 22)
                top = hovered ? Painter.color(248, 108, 86) : Painter.color(225, 76, 56); bottom = Painter.color(112, 16, 10)
            }
            let bevel = max(2 * s, 1)
            p.rectFilled(r.insetBy(dx: -s, dy: -s), Painter.color(12, 10, 10), radius: 4 * s)
            p.rectFilled(r, base, radius: 4 * s)
            p.line(CGPoint(x: r.minX + 2 * s, y: r.minY + s), CGPoint(x: r.maxX - 2 * s, y: r.minY + s), bevel, top)
            p.line(CGPoint(x: r.minX + 2 * s, y: r.maxY - 2 * s), CGPoint(x: r.maxX - 2 * s, y: r.maxY - 2 * s), bevel, bottom)

            let label = nk.isEmpty ? fk : "\(fk)/\(nk)"
            p.text(CGPoint(x: r.midX, y: r.minY + 4 * s), .centerTop, label, 11 * s, Painter.color(255, 240, 185, dim ? 0.5 : 1), regular: true)
            if let title = lines.first {
                p.text(CGPoint(x: r.midX, y: r.minY + 19 * s), .centerTop, title.uppercased(), 10 * s, Painter.white, regular: true)
            }
            if lines.count > 1 {
                p.text(CGPoint(x: r.midX, y: r.minY + 33 * s), .centerTop, lines[1].uppercased(), 10 * s, Painter.color(255, 228, 110), regular: true)
            }
        }
    }
}
