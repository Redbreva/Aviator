import AppKit
import AviatorCore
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

        // On the runway, ready for take-off
        var s = Session(recordsURL: nil)
        s.flight.random = { 0.5 }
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
        s.screen = .title
        shoot(s, "00_title")

        // A crash
        s = Session(recordsURL: nil)
        s.flight.random = { 0.5 }
        fly(s, 1) { _ in FlightControls() }
        s.flight.triggerCrash("BELLY LANDING - GEAR UP")
        s.screen = .crashed
        s.hiresMode = true
        shoot(s, "08_crash")
    }
}

/// Draws the app icon (`AviatorApp --icon <file.png>`): an artificial horizon and the wings.
enum IconRenderer {
    static func write(to path: String) {
        let n = 1024
        guard let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        let size = CGFloat(n)
        // Rounded square background
        let inset: CGFloat = 100
        let bg = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
        ctx.addPath(CGPath(roundedRect: bg, cornerWidth: 185, cornerHeight: 185, transform: nil))
        ctx.setFillColor(Painter.color(14, 16, 22))
        ctx.fillPath()

        // The horizon dial, banked
        let c = CGPoint(x: size / 2, y: size / 2 + 20)
        let r: CGFloat = 300
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        ctx.clip()
        ctx.translateBy(x: c.x, y: c.y)
        ctx.rotate(by: -0.32)
        ctx.setFillColor(Painter.color(40, 110, 200))
        ctx.fill(CGRect(x: -2 * r, y: 0, width: 4 * r, height: 2 * r))
        ctx.setFillColor(Painter.color(120, 80, 40))
        ctx.fill(CGRect(x: -2 * r, y: -2 * r, width: 4 * r, height: 2 * r))
        ctx.setStrokeColor(Painter.color(245, 245, 245))
        ctx.setLineWidth(10)
        ctx.move(to: CGPoint(x: -2 * r, y: 0)); ctx.addLine(to: CGPoint(x: 2 * r, y: 0)); ctx.strokePath()
        ctx.setLineWidth(6)
        for k in [-2.0, -1.0, 1.0, 2.0] {
            let y = CGFloat(k) * 70, half: CGFloat = k.magnitude == 1 ? 90 : 55
            ctx.move(to: CGPoint(x: -half, y: y)); ctx.addLine(to: CGPoint(x: half, y: y)); ctx.strokePath()
        }
        ctx.restoreGState()

        // Bezel
        ctx.setStrokeColor(Painter.color(245, 245, 245))
        ctx.setLineWidth(18)
        ctx.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))

        // The fixed aircraft symbol
        ctx.setStrokeColor(Painter.color(252, 242, 32))
        ctx.setLineWidth(26)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: c.x - 190, y: c.y)); ctx.addLine(to: CGPoint(x: c.x - 60, y: c.y)); ctx.strokePath()
        ctx.move(to: CGPoint(x: c.x + 60, y: c.y)); ctx.addLine(to: CGPoint(x: c.x + 190, y: c.y)); ctx.strokePath()
        ctx.setFillColor(Painter.color(252, 242, 32))
        ctx.fillEllipse(in: CGRect(x: c.x - 22, y: c.y - 22, width: 44, height: 44))

        // The BBC red key accent
        ctx.setFillColor(Painter.color(215, 75, 75))
        ctx.fill(CGRect(x: bg.minX + 120, y: bg.minY + 70, width: bg.width - 240, height: 26))

        guard let img = ctx.makeImage() else { return }
        Snapshot.write(img, URL(fileURLWithPath: path))
    }
}
