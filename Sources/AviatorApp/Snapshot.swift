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
    }
}

/// Draws the app icon (`AviatorApp --icon <file.png>`): a lightly polished banked artificial horizon and wings.
enum IconRenderer {
    static func write(to path: String) {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        BBCIconMask.render(
            to: URL(fileURLWithPath: path),
            backgroundColor: Painter.color(14, 16, 22)
        ) { ctx, bg in
            let size = CGFloat(BBCIconMask.canvasSize)

            // 1. Subtle brushed cockpit panel radial gradient
            let panelColors = [
                Painter.color(30, 35, 48),
                Painter.color(16, 19, 27),
                Painter.color(9, 11, 16),
            ] as CFArray
            if let pg = CGGradient(colorsSpace: cs, colors: panelColors, locations: [0.0, 0.62, 1.0]) {
                ctx.drawRadialGradient(
                    pg,
                    startCenter: CGPoint(x: size * 0.5, y: size * 0.54),
                    startRadius: 20,
                    endCenter: CGPoint(x: size * 0.5, y: size * 0.5),
                    endRadius: bg.width * 0.72,
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }

            // 4 subtle corner instrument screws
            let screwOff: CGFloat = 104
            let screwCenters = [
                CGPoint(x: bg.minX + screwOff, y: bg.minY + screwOff),
                CGPoint(x: bg.maxX - screwOff, y: bg.minY + screwOff),
                CGPoint(x: bg.minX + screwOff, y: bg.maxY - screwOff),
                CGPoint(x: bg.maxX - screwOff, y: bg.maxY - screwOff),
            ]
            for sc in screwCenters {
                let sr: CGFloat = 17
                ctx.setFillColor(Painter.color(6, 7, 10, 0.8))
                ctx.fillEllipse(in: CGRect(x: sc.x - sr - 2, y: sc.y - sr - 2, width: (sr + 2) * 2, height: (sr + 2) * 2))
                let scColors = [Painter.color(92, 98, 112), Painter.color(36, 40, 50)] as CFArray
                if let sg = CGGradient(colorsSpace: cs, colors: scColors, locations: [0.0, 1.0]) {
                    ctx.saveGState()
                    ctx.addEllipse(in: CGRect(x: sc.x - sr, y: sc.y - sr, width: sr * 2, height: sr * 2))
                    ctx.clip()
                    ctx.drawLinearGradient(sg, start: CGPoint(x: sc.x - sr, y: sc.y + sr), end: CGPoint(x: sc.x + sr, y: sc.y - sr), options: [])
                    ctx.restoreGState()
                }
                ctx.setStrokeColor(Painter.color(18, 20, 26, 0.85))
                ctx.setLineWidth(3.5)
                ctx.move(to: CGPoint(x: sc.x - 9, y: sc.y - 6))
                ctx.addLine(to: CGPoint(x: sc.x + 9, y: sc.y + 6))
                ctx.strokePath()
            }

            // 2. Banked Artificial Horizon dial with smooth sky/earth gradients
            let c = CGPoint(x: size / 2, y: size / 2 + 20)
            let r: CGFloat = 300
            let dialRect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)

            ctx.saveGState()
            ctx.addEllipse(in: dialRect)
            ctx.clip()

            ctx.saveGState()
            ctx.translateBy(x: c.x, y: c.y)
            ctx.rotate(by: -0.32)

            let skyColors = [Painter.color(78, 162, 238), Painter.color(36, 118, 214), Painter.color(20, 74, 152)] as CFArray
            if let skyG = CGGradient(colorsSpace: cs, colors: skyColors, locations: [0.0, 0.45, 1.0]) {
                ctx.saveGState()
                ctx.clip(to: CGRect(x: -2 * r, y: 0, width: 4 * r, height: 2 * r))
                ctx.drawLinearGradient(skyG, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: r * 1.15), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                ctx.restoreGState()
            } else {
                ctx.setFillColor(Painter.color(40, 110, 200))
                ctx.fill(CGRect(x: -2 * r, y: 0, width: 4 * r, height: 2 * r))
            }

            let earthColors = [Painter.color(138, 88, 42), Painter.color(86, 52, 24)] as CFArray
            if let earthG = CGGradient(colorsSpace: cs, colors: earthColors, locations: [0.0, 1.0]) {
                ctx.saveGState()
                ctx.clip(to: CGRect(x: -2 * r, y: -2 * r, width: 4 * r, height: 2 * r))
                ctx.drawLinearGradient(earthG, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: -r * 1.15), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                ctx.restoreGState()
            } else {
                ctx.setFillColor(Painter.color(120, 80, 40))
                ctx.fill(CGRect(x: -2 * r, y: -2 * r, width: 4 * r, height: 2 * r))
            }

            ctx.setStrokeColor(Painter.color(248, 250, 255))
            ctx.setLineWidth(10)
            ctx.move(to: CGPoint(x: -2 * r, y: 0)); ctx.addLine(to: CGPoint(x: 2 * r, y: 0)); ctx.strokePath()
            ctx.setLineWidth(6)
            for k in [-2.0, -1.0, 1.0, 2.0] {
                let y = CGFloat(k) * 70, half: CGFloat = k.magnitude == 1 ? 90 : 55
                ctx.move(to: CGPoint(x: -half, y: y)); ctx.addLine(to: CGPoint(x: half, y: y)); ctx.strokePath()
            }
            ctx.restoreGState()

            // Subtle inner recessed shadow inside bezel
            let innerVig = [
                Painter.color(0, 0, 0, 0.0),
                Painter.color(0, 0, 0, 0.36),
            ] as CFArray
            if let ivg = CGGradient(colorsSpace: cs, colors: innerVig, locations: [0.76, 1.0]) {
                ctx.drawRadialGradient(ivg, startCenter: c, startRadius: r * 0.65, endCenter: c, endRadius: r, options: [.drawsAfterEndLocation])
            }

            // Gentle top-left glass specular sheen arc
            ctx.saveGState()
            let sheenColors = [
                Painter.color(255, 255, 255, 0.24),
                Painter.color(255, 255, 255, 0.0),
            ] as CFArray
            if let shg = CGGradient(colorsSpace: cs, colors: sheenColors, locations: [0.0, 1.0]) {
                ctx.addEllipse(in: CGRect(x: c.x - r * 0.88, y: c.y + r * 0.08, width: r * 1.65, height: r * 0.92))
                ctx.clip()
                ctx.drawLinearGradient(shg, start: CGPoint(x: c.x - r * 0.35, y: c.y + r), end: CGPoint(x: c.x, y: c.y + r * 0.08), options: [])
            }
            ctx.restoreGState()
            ctx.restoreGState()

            // 3. Brushed metallic outer bezel ring + crisp inner highlight
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 16, color: Painter.color(0, 0, 0, 0.55))
            ctx.setStrokeColor(Painter.color(206, 212, 224))
            ctx.setLineWidth(20)
            ctx.strokeEllipse(in: dialRect)
            ctx.restoreGState()

            ctx.setStrokeColor(Painter.color(248, 250, 255, 0.68))
            ctx.setLineWidth(4)
            ctx.strokeEllipse(in: dialRect.insetBy(dx: 7, dy: 7))
            ctx.setStrokeColor(Painter.color(70, 76, 90, 0.72))
            ctx.setLineWidth(3)
            ctx.strokeEllipse(in: dialRect.insetBy(dx: -10, dy: -10))

            // 4. Crisp fixed yellow aircraft symbol
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 8, color: Painter.color(0, 0, 0, 0.55))
            ctx.setStrokeColor(Painter.color(255, 240, 42))
            ctx.setLineWidth(26)
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: c.x - 190, y: c.y)); ctx.addLine(to: CGPoint(x: c.x - 60, y: c.y)); ctx.strokePath()
            ctx.move(to: CGPoint(x: c.x + 60, y: c.y)); ctx.addLine(to: CGPoint(x: c.x + 190, y: c.y)); ctx.strokePath()
            ctx.setFillColor(Painter.color(255, 240, 42))
            ctx.fillEllipse(in: CGRect(x: c.x - 22, y: c.y - 22, width: 44, height: 44))
            ctx.restoreGState()

            // 5. Rounded BBC red key accent bar
            let barRect = CGRect(x: bg.minX + 120, y: bg.minY + 70, width: bg.width - 240, height: 26)
            ctx.addPath(CGPath(roundedRect: barRect, cornerWidth: 13, cornerHeight: 13, transform: nil))
            ctx.setFillColor(Painter.color(218, 70, 68))
            ctx.fillPath()
        }
    }
}
