import AppKit
import AviatorCore
import BBCIconMask
import ImageIO
import UniformTypeIdentifiers

/// Renders scripted moments of a flight to PNG files without opening a window
/// (`AviatorApp --snapshot <dir>`), for the README and the user guide.
enum Snapshot {
    static func render(_ session: Session, _ screen: Screen, scale: CGFloat = 2) -> CGImage? {
        let w = Int(1024 * scale), h = Int(832 * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: scale, y: -scale)
        screen.draw(session, in: ctx, size: CGSize(width: 1024, height: 832))
        return ctx.makeImage()
    }

    static func write(_ img: CGImage, _ url: URL) {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
        print("wrote \(url.path)")
    }

    /// Flies the session for `frames` frames with the given controls for each frame.
    static func fly(_ s: Session, _ frames: Int, _ controls: (Int) -> FlightControls) {
        for n in 0..<frames {
            s.step(controls(n), dt: 1.0 / 60)
            _ = s.drainEvents()
        }
    }

    static func run(outputDirectory: String) {
        let dir = URL(fileURLWithPath: outputDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let screen = Screen()
        func shoot(_ s: Session, _ name: String) {
            if let img = render(s, screen) { write(img, dir.appendingPathComponent(name + ".png")) }
        }

        // On the runway, ready for take-off (first capture startup banner cleanly wrapped in BBC Mode)
        var s = Session(recordsURL: nil)
        s.flight.random = { 0.5 }
        shoot(s, "01b_bbc_banner")
        fly(s, 200) { _ in FlightControls() }  // after the opening banner
        shoot(s, "01_bbc_runway")
        s.hiresMode = true
        shoot(s, "02_hires_runway")

        // Take-off and climb
        s = Session(recordsURL: nil)
        s.flight.random = { 0.5 }
        fly(s, 760) { n in
            var c = FlightControls()
            if n == 3 { c.toggleEngine = true }
            if n == 6 { c.toggleBrakes = true }
            if n >= 10 && n < 200 { c.throttleUp = 1 }
            if n >= 250 && n < 300 { c.elevator = 0.6 }
            if n == 420 { c.toggleGear = true }
            if n >= 600 && n < 640 { c.aileron = 0.5 }
            return c
        }
        s.hiresMode = true
        shoot(s, "03_hires_climb")
        s.hiresMode = false
        shoot(s, "04_bbc_climb")
        s.phosphor = .green
        shoot(s, "05_bbc_green")
        s.phosphor = .amber
        shoot(s, "06_bbc_amber")
        s.phosphor = .classic

        // The Theme: aliens on the radar and in view
        s = Session(recordsURL: nil)
        s.flight.random = { 0.5 }
        fly(s, 2) { n in var c = FlightControls(); c.fireGuns = n == 0; return c }
        fly(s, 400) { n in
            var c = FlightControls()
            if n == 3 { c.toggleEngine = true }
            if n == 6 { c.toggleBrakes = true }
            if n >= 10 && n < 200 { c.throttleUp = 1 }
            if n >= 250 && n < 275 { c.elevator = 0.6 }
            if n >= 330 && n < 345 { c.elevator = -0.6 }
            return c
        }
        s.hiresMode = true
        shoot(s, "07_hires_theme")

        // Title page
        s = Session(recordsURL: nil)
        s.openTitle()
        screen.titleFlight.jump(leg: 0, time: 9)
        shoot(s, "00_title")
        s.hiresMode = true
        shoot(s, "11_hires_title")
        screen.titleFlight.jump(leg: 1, time: 9)
        shoot(s, "12_title_bridge")
        s.functionKey(6)
        shoot(s, "13_controls")
        s.functionKey(8)
        shoot(s, "14_briefing")

        // A crash
        s = Session(recordsURL: nil)
        s.flight.random = { 0.5 }
        fly(s, 1) { _ in FlightControls() }
        s.flight.triggerCrash("BELLY LANDING - GEAR UP")
        s.screen = .crashed
        s.hiresMode = true
        shoot(s, "08_crash")

        // Low-level flypast of Acornsville (Town Hall, Clock Tower, Shops, High Street)
        s = Session(recordsURL: nil)
        s.hiresMode = true
        s.flight.xPlane = 2750
        s.flight.yPlane = 420
        s.flight.zPlane = 2750
        s.flight.yPlaneAngle = 39321 // ~216 deg SW framing entire village + Clock Tower spire
        s.flight.xPlaneAngle = 65536 - 1100
        s.flight.engineStatus = 1
        s.flight.throttle = 920
        s.flight.engineRpm = 23
        s.flight.ucStatus = 0
        s.flight.brakesStatus = 0
        s.flight.onGround = 0
        s.flight.xVelocityP = 0
        s.flight.zVelocityP = 3800
        s.flight.showScoreBanner("ACORNSVILLE APPROACH", 60)
        s.flight.updateMatrices()
        shoot(s, "09_hires_acornsville")

        // Low approach north across the Lake toward the Suspension Bridge
        s = Session(recordsURL: nil)
        s.hiresMode = true
        s.flight.xPlane = 19960
        s.flight.yPlane = 135
        s.flight.zPlane = 33050
        s.flight.yPlaneAngle = 0
        s.flight.xPlaneAngle = 65536 - 360
        s.flight.engineStatus = 1
        s.flight.throttle = 960
        s.flight.engineRpm = 24
        s.flight.ucStatus = 0
        s.flight.brakesStatus = 0
        s.flight.onGround = 0
        s.flight.xVelocityP = 0
        s.flight.zVelocityP = 4200
        s.flight.showScoreBanner("SUSPENSION BRIDGE APPROACH", 60)
        s.flight.updateMatrices()
        shoot(s, "10_hires_bridge")

        // The chase view: parked, and turning away after take-off
        s = Session(recordsURL: nil)
        s.flight.random = { 0.5 }
        (s.hiresMode, s.chaseView) = (true, true)
        func chased(_ frames: Int, _ controls: (Int) -> FlightControls) {
            fly(s, frames) { n in
                screen.chase.follow(s.flight, 1.0 / 60)
                return controls(n)
            }
        }
        chased(200) { _ in FlightControls() }
        shoot(s, "15_chase_runway")
        chased(790) { n in
            var c = FlightControls()
            if n == 3 { c.toggleEngine = true }
            if n == 6 { c.toggleBrakes = true }
            if n >= 10 && n < 200 { c.throttleUp = 1 }
            if n >= 250 && n < 300 { c.elevator = 0.6 }
            if n == 420 { c.toggleGear = true }
            if n >= 700 && n < 740 { c.aileron = 0.6 }
            return c
        }
        shoot(s, "16_chase_turn")
    }
}

/// Draws the app icon (`AviatorApp --icon <file.png>`): a banked artificial horizon let into a cockpit panel.
enum IconRenderer {
    static func write(to path: String) {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        BBCIconMask.render(to: URL(fileURLWithPath: path), backgroundColor: Painter.color(60, 66, 80)) { ctx, bg in
            func sq(_ i: CGFloat) -> CGPath {
                CGPath(roundedRect: bg.insetBy(dx: i, dy: i), cornerWidth: BBCIconMask.standardCornerRadius - i,
                       cornerHeight: BBCIconMask.standardCornerRadius - i, transform: nil)
            }
            func grad(_ c: [CGColor], _ l: [CGFloat]) -> CGGradient { CGGradient(colorsSpace: cs, colors: c as CFArray, locations: l)! }
            let both: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            func ring(_ outer: CGPath, _ inner: CGPath, _ g: CGGradient, _ a: CGPoint, _ b: CGPoint) {
                ctx.saveGState(); ctx.addPath(outer); ctx.addPath(inner); ctx.clip(using: .evenOdd); ctx.drawLinearGradient(g, start: a, end: b, options: both); ctx.restoreGState()
            }
            func innerShadow(_ p: CGPath, _ blur: CGFloat, _ alpha: CGFloat, _ dy: CGFloat) {
                ctx.saveGState(); ctx.addPath(p); ctx.clip()
                ctx.setShadow(offset: CGSize(width: 0, height: dy), blur: blur, color: Painter.color(0, 0, 0, alpha))
                ctx.addRect(bg.insetBy(dx: -300, dy: -300)); ctx.addPath(p); ctx.setFillColor(Painter.color(0, 0, 0)); ctx.fillPath(using: .evenOdd); ctx.restoreGState()
            }
            func horizon(_ clip: CGPath, _ c: CGPoint, _ r: CGFloat, _ k: CGFloat) {
                ctx.saveGState(); ctx.addPath(clip); ctx.clip()
                ctx.translateBy(x: c.x, y: c.y); ctx.saveGState(); ctx.rotate(by: -0.32)
                ctx.saveGState(); ctx.clip(to: CGRect(x: -900, y: 0, width: 1800, height: 900))
                ctx.drawLinearGradient(grad([Painter.color(128, 200, 252), Painter.color(52, 140, 232), Painter.color(24, 86, 176)], [0, 0.45, 1]), start: .zero, end: CGPoint(x: 0, y: r * 1.3), options: both); ctx.restoreGState()
                ctx.saveGState(); ctx.clip(to: CGRect(x: -900, y: -900, width: 1800, height: 900))
                ctx.drawLinearGradient(grad([Painter.color(166, 108, 54), Painter.color(98, 60, 28)], [0, 1]), start: .zero, end: CGPoint(x: 0, y: -r * 1.3), options: both); ctx.restoreGState()
                ctx.setStrokeColor(Painter.color(250, 252, 255)); ctx.setLineWidth(11 * k)
                ctx.move(to: CGPoint(x: -900, y: 0)); ctx.addLine(to: CGPoint(x: 900, y: 0)); ctx.strokePath()
                ctx.setLineWidth(7 * k); ctx.setLineCap(.round)
                for i in [-2.0, -1.0, 1.0, 2.0] { let y = CGFloat(i) * 74 * k, h: CGFloat = (abs(i) == 1 ? 92 : 56) * k
                    ctx.move(to: CGPoint(x: -h, y: y)); ctx.addLine(to: CGPoint(x: h, y: y)); ctx.strokePath() }
                // the bank pointer turns with the horizon
                ctx.setFillColor(Painter.color(250, 252, 255)); ctx.move(to: CGPoint(x: 0, y: r - 40 * k)); ctx.addLine(to: CGPoint(x: -19 * k, y: r - 74 * k)); ctx.addLine(to: CGPoint(x: 19 * k, y: r - 74 * k)); ctx.fillPath()
                ctx.restoreGState()
                // the bank scale stays with the case
                ctx.setStrokeColor(Painter.color(250, 252, 255))
                for d in [-60.0, -45, -30, -20, -10, 0, 10, 20, 30, 45, 60] { let big = Int(d) % 30 == 0, a = CGFloat(90 - d) * .pi / 180, l: CGFloat = (big ? 30 : 18) * k
                    ctx.setLineWidth((big ? 8 : 5) * k); ctx.move(to: CGPoint(x: cos(a) * (r - 6 * k), y: sin(a) * (r - 6 * k))); ctx.addLine(to: CGPoint(x: cos(a) * (r - 6 * k - l), y: sin(a) * (r - 6 * k - l))); ctx.strokePath() }
                ctx.restoreGState()
            }
            func wings(_ c: CGPoint, _ k: CGFloat) {
                ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: Painter.color(0, 0, 0, 0.6)); ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                ctx.setLineCap(.round); ctx.setLineJoin(.round)
                for (w, cc) in [(CGFloat(34), Painter.color(120, 84, 0)), (26, Painter.color(255, 214, 24))] { ctx.setStrokeColor(cc); ctx.setLineWidth(w * k)
                    for s in [CGFloat(-1), 1] { ctx.move(to: CGPoint(x: c.x + s * 200 * k, y: c.y)); ctx.addLine(to: CGPoint(x: c.x + s * 78 * k, y: c.y)); ctx.addLine(to: CGPoint(x: c.x + s * 50 * k, y: c.y - 34 * k)); ctx.strokePath() }
                    ctx.setFillColor(cc); let q = (w + 16) * k / 2; ctx.fillEllipse(in: CGRect(x: c.x - q, y: c.y - q, width: 2 * q, height: 2 * q)) }
                ctx.endTransparencyLayer(); ctx.restoreGState()
            }
            func gloss(_ p: CGPath, _ a: CGFloat) {
                ctx.saveGState(); ctx.addPath(p); ctx.clip(); ctx.addEllipse(in: CGRect(x: -120, y: 560, width: 1130, height: 700)); ctx.clip()
                ctx.drawLinearGradient(grad([Painter.color(255, 255, 255, a), Painter.color(255, 255, 255, 0.02)], [0, 1]), start: CGPoint(x: 400, y: 924), end: CGPoint(x: 470, y: 560), options: both); ctx.restoreGState()
            }
            let steel = grad([Painter.color(236, 240, 247), Painter.color(150, 158, 174), Painter.color(92, 100, 116), Painter.color(176, 184, 198)], [0, 0.42, 0.7, 1])
            let steelR = grad([Painter.color(70, 76, 90), Painter.color(150, 158, 172), Painter.color(232, 236, 244)], [0, 0.5, 1])
            let T = CGPoint(x: 330, y: 924), B = CGPoint(x: 694, y: 100)

            // a round dial let into a grey cockpit panel that is lit like the squircle itself
            ctx.saveGState(); ctx.addPath(sq(0)); ctx.clip(); ctx.drawLinearGradient(grad([Painter.color(126, 136, 154), Painter.color(84, 92, 110), Painter.color(54, 60, 76)], [0, 0.5, 1]), start: T, end: B, options: both); ctx.restoreGState()
            ring(sq(0), sq(7), grad([Painter.color(200, 208, 222), Painter.color(96, 104, 122), Painter.color(40, 44, 56)], [0, 0.5, 1]), T, B)
            let c = CGPoint(x: 512, y: 512); func circ(_ r: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil) }
            for (sx, sy) in [(CGFloat(-1), CGFloat(-1)), (1, -1), (-1, 1), (1, 1)] { let p = CGPoint(x: c.x + sx * 303, y: c.y + sy * 303), q = CGRect(x: p.x - 21, y: p.y - 21, width: 42, height: 42)
                ring(CGPath(ellipseIn: q.insetBy(dx: -5, dy: -5), transform: nil), CGPath(ellipseIn: q, transform: nil), steelR, CGPoint(x: p.x, y: p.y + 26), CGPoint(x: p.x, y: p.y - 26))
                ctx.saveGState(); ctx.addEllipse(in: q); ctx.clip(); ctx.drawLinearGradient(steel, start: CGPoint(x: p.x - 14, y: p.y + 21), end: CGPoint(x: p.x + 14, y: p.y - 21), options: both); ctx.restoreGState()
                ctx.setStrokeColor(Painter.color(40, 44, 54)); ctx.setLineWidth(6); ctx.setLineCap(.round); ctx.move(to: CGPoint(x: p.x - 11, y: p.y - 8 * sx * sy)); ctx.addLine(to: CGPoint(x: p.x + 11, y: p.y + 8 * sx * sy)); ctx.strokePath() }
            ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: Painter.color(0, 0, 0, 0.6)); ctx.addPath(circ(372)); ctx.setFillColor(Painter.color(90, 98, 114)); ctx.fillPath(); ctx.restoreGState()
            ring(circ(372), circ(342), steel, T, B); ring(circ(342), circ(330), steelR, T, B)
            horizon(circ(330), c, 326, 1.07); innerShadow(circ(330), 40, 0.75, -12); wings(c, 1.1); gloss(circ(330), 0.24)
        }
    }
}
