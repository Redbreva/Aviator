import AppKit
import AviatorCore

/// Draws one whole frame into a window-sized flipped context: the letterboxed 1024x768 game,
/// the title page or overlays, and the function key strip. Ported from the drawing half of
/// RUST/src/game.rs and RUST/src/key_strip.rs.
final class Screen {
    static let logicalW: CGFloat = 1024, canopyAndDash: CGFloat = 768, stripH: CGFloat = 64

    var hover: Int? = nil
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
        p.rectFilled(CGRect(origin: .zero, size: size), Painter.color(10, 11, 14))
        let l = Screen.layout(size, showStrip: session.showKeyStrip)
        ctx.saveGState()
        ctx.clip(to: l.game)
        if session.screen == .title {
            drawTitle(p, l.game, l.scale, session)
        } else {
            if session.hiresMode {
                HiResView.draw(p, rect: l.game, flight: session.flight, session: session, flasher: &flasher)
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

    private func drawTitle(_ p: Painter, _ g: CGRect, _ s: CGFloat, _ session: Session) {
        p.rectFilled(g, Painter.color(8, 10, 15))
        let cx = g.midX, top = g.minY
        let fTitle = 32 * s, fHead = 22 * s, fMed = 18 * s, fSm = 14 * s
        func t(_ y: CGFloat, _ str: String, _ size: CGFloat, _ c: CGColor) { p.text(CGPoint(x: cx, y: top + y * s), .centerTop, str, size, c) }
        func rule(_ y: CGFloat) { p.line(CGPoint(x: cx - 300 * s, y: top + y * s), CGPoint(x: cx + 300 * s, y: top + y * s), 1 * s, Painter.color(45, 50, 65)) }

        t(40, "ACORNSOFT", fHead, Painter.color(255, 60, 60))
        t(80, "AVIATOR", fTitle, Painter.color(255, 230, 80))
        t(130, "BY GEOFF CRAMMOND", fMed, Painter.color(160, 200, 255))
        t(160, "(C) ACORNSOFT 1983", fSm, Painter.color(180, 180, 180))
        rule(195)
        t(210, "SUPERMARINE SPITFIRE MK II", fMed, Painter.color(100, 230, 120))
        t(240, "ROLLS-ROYCE MERLIN XII", fMed, Painter.color(100, 230, 120))
        rule(275)
        t(295, "PRIMARY FLIGHT CONTROLS", fMed, Painter.color(255, 200, 50))
        let controls = [
            ("PITCH (ELEVATOR)", "L (UP) / < (DOWN) or LEFT STICK Y"),
            ("ROLL (AILERONS)", "S (LEFT) / D (RIGHT) or LEFT STICK X"),
            ("RUDDER (YAW)", "A (LEFT) / + (RIGHT) / SHIFT-W (CTR)"),
            ("THROTTLE", "E (OPEN) / W (CLOSE) · R2/L2 or D-PAD"),
            ("ENGINE / GEAR / FLAPS / BRAKES", "T (ENG) | U (GEAR) | F (FLAPS) | B (BRK)"),
            ("MACHINE GUNS", "RETURN / SPACE or R1 / RB"),
        ]
        var y = top + 335 * s
        for (title, desc) in controls {
            p.text(CGPoint(x: cx - 320 * s, y: y), .leftTop, title, fSm, Painter.color(200, 205, 220))
            p.text(CGPoint(x: cx + 10 * s, y: y), .leftTop, desc, fSm, Painter.color(240, 240, 250))
            y += 24 * s
        }
        rule(490)
        t(505, "THE THEME: DEFEND ACORNSVILLE", fMed, Painter.color(255, 80, 80))
        t(535, "FIRE MACHINE GUNS AT REST ON RUNWAY TO COMMENCE INVASION DEFENSE", fSm, Painter.color(210, 215, 225))
        rule(570)
        t(600, String(format: "STATION RECORD: %05d PTS  |  PILOT: %@", session.highScore, session.bestPilot), fMed, Painter.color(255, 235, 100))
        t(670, "PRESS SPACE OR RETURN TO FLY", fMed, Painter.white)
    }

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
        return [
            ("F1", "TAB", ["View", f.viewName]),
            ("F2", "T", ["Engine", f.engineStatus == 1 ? "RUN" : "OFF"]),
            ("F3", "U", ["Gear", f.ucStatus == 1 ? "DOWN" : "UP"]),
            ("F4", "F", ["Flaps", f.flapsStatus == 1 ? "DOWN" : "UP"]),
            ("F5", "B", ["Brakes", f.brakesStatus == 1 ? "ON" : "OFF"]),
            ("F6", "RET", ["Fire Guns", ".303 Cal"]),
            ("F7", "", ["Controls", session.useController ? "JOYSTICK" : "KEYS"]),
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
            let hovered = hover == i
            let on = i == buttons - 1 && session.hiresMode
            let base: CGColor, top: CGColor, bottom: CGColor
            if on {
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
            p.text(CGPoint(x: r.midX, y: r.minY + 4 * s), .centerTop, label, 11 * s, Painter.color(255, 240, 185), regular: true)
            if let title = lines.first {
                p.text(CGPoint(x: r.midX, y: r.minY + 19 * s), .centerTop, title.uppercased(), 10 * s, Painter.white, regular: true)
            }
            if lines.count > 1 {
                p.text(CGPoint(x: r.midX, y: r.minY + 33 * s), .centerTop, lines[1].uppercased(), 10 * s, Painter.color(255, 228, 110), regular: true)
            }
        }
    }
}
