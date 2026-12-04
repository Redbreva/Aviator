import AppKit
import AviatorCore

/// The native Hi-Res vector view (1024x768 logical): anti-aliased canopy and the vector cockpit.
/// A line-for-line port of `render_frame_hires` in RUST/src/renderer.rs.
enum HiResView {
    static let hiW: CGFloat = 1024, canopyH: CGFloat = 480, dashH: CGFloat = 288

    private static func rad(_ d: Double) -> Double { d * Double.pi / 180 }

    static func draw(_ p: Painter, rect game: CGRect, flight f: FlightModel, session: Session, flasher: inout Int) {
        let s = game.width / hiW
        func map(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: game.minX + CGFloat(x) * s, y: game.minY + CGFloat(y) * s) }
        func tint(_ c: RGB) -> CGColor { Painter.color(session.phosphor.tint(c)) }
        let thin = max(1.0 * s, 1), mid = max(1.5 * s, 1), thick = max(2.0 * s, 1)
        let cyan = Painter.color(40, 235, 235), yellow = Painter.color(252, 242, 32), red = Painter.color(255, 60, 60)

        p.rectFilled(game, Painter.black)

        let cx = 512.0, cy = 288.0, fovX = 1638.4, fovY = 1536.0
        let (pitch, pitchRad, roll) = Projection.pitchAndRoll(f)
        let horizonY = cy + fovY * tan(pitchRad)
        let dx = 1200.0 * cos(roll), dy = 1200.0 * sin(roll)
        if let (x0, y0, x1, y1) = Projection.clipLine(cx - dx, horizonY + dy, cx + dx, horizonY - dy, 0, 0, 1023, 479) {
            p.line(map(x0, y0), map(x1, y1), mid, tint(Palette.horizon))
        }

        let white = tint(Palette.white)
        for (x0, y0, x1, y1) in Projection.wireframe(f, cx: cx, cy: cy, fovX: fovX, fovY: fovY, xmax: 1023, ymax: 479) {
            p.line(map(x0, y0), map(x1, y1), mid, white)
        }

        // Bullets
        for b in f.bullets {
            let (bx, by, bz) = f.matrices.worldToBody(Double(b.x - f.xPlane), Double(b.y - f.yPlane), Double(b.z - f.zPlane))
            if bz > 10 {
                let sx = cx + fovX * (Double(bx) / Double(bz)), sy = cy - fovY * (Double(by) / Double(bz))
                if sx >= 0 && sx < 1024 && sy >= 0 && sy < 480 {
                    let pt = map(sx, sy)
                    p.circleFilled(pt, 3 * s, tint(Palette.amber))
                    p.circleFilled(pt, 1.2 * s, Painter.white)
                }
            }
        }

        // Aliens
        if f.themeActive {
            for a in f.aliens where a.isAlive {
                let (ax, ay, az) = f.matrices.worldToBody(Double(a.x - f.xPlane), Double(a.y - f.yPlane), Double(a.z - f.zPlane))
                if az > 20 {
                    let asx = cx + fovX * (Double(ax) / Double(az)), asy = cy - fovY * (Double(ay) / Double(az))
                    if asx >= -100 && asx < 1124 && asy >= -100 && asy < 580 {
                        let size = max((1024.0 * Double(a.scale) * 16.0) / Double(az), 6.0)
                        let pts = [(asx, asy - size), (asx + size, asy), (asx, asy + size), (asx - size, asy)]
                        for i in 0..<4 {
                            let p1 = pts[i], p2 = pts[(i + 1) % 4]
                            if let (x0, y0, x1, y1) = Projection.clipLine(p1.0, p1.1, p2.0, p2.1, 0, 0, 1023, 479) {
                                p.line(map(x0, y0), map(x1, y1), mid, tint(Palette.green))
                            }
                        }
                    }
                }
            }
        }

        // Canopy border and rivets
        p.line(map(0, 479), map(1023, 479), thick, Painter.white)
        for (rx, ry) in [(8.0, 8.0), (1016, 8), (8, 472), (1016, 472), (256, 4), (768, 4), (4, 160), (1020, 160), (4, 320), (1020, 320)] {
            p.circleFilled(map(rx, ry), 3 * s, Painter.color(165, 170, 180))
            p.circleFilled(map(rx, ry), 1 * s, Painter.white)
        }

        // Reflector gunsight
        if session.bbc.showGunsights && f.viewDirection == 0 {
            let gx = 512.0, gy = 175.0
            let g = map(gx, gy)
            p.circleFilled(g, 4 * s, tint(Palette.amber))
            p.circleFilled(g, 1.5 * s, Painter.white)
            for r in [32.0, 70.0] { p.circleStroke(g, CGFloat(r) * s, mid, tint(Palette.amber)) }
            for deg in stride(from: 0, to: 360, by: 45) {
                let a = rad(Double(deg))
                p.line(map(gx + 60 * cos(a), gy + 60 * sin(a)), map(gx + 82 * cos(a), gy + 82 * sin(a)), mid, tint(Palette.amber))
            }
        }

        // Alerts
        let fTitle = 28 * s, fMed = 20 * s, fSm = 14 * s
        if f.stalling { p.text(map(512, 40), .centerTop, "STALL", fTitle, red) }
        if f.gForceHigh { p.text(map(512, 85), .centerTop, "HIGH G", fMed, tint(Palette.amber)) }
        if !f.scoreBanner.isEmpty { p.text(map(512, 14), .centerTop, f.scoreBanner, fMed, Painter.white) }
        let views = ["FORWARD", "LEFT", "RIGHT", "REAR"]
        p.text(map(24, 16), .leftTop, "VIEW: \(views[f.viewDirection])", fSm, cyan)
        // (The Rust version drew this under the banner too, so the two overlapped.)
        if f.scoreBanner.isEmpty {
            p.text(map(512, 16), .centerTop, "GRAPHICS: NATIVE HI-RES VECTOR MODE (1024x768)", fSm, Painter.white)
        }

        // ---- Vector cockpit (y 480..768) ----
        let y0 = Double(canopyH), h = Double(dashH), w = Double(hiW)
        p.rectFilled(CGRect(origin: map(0, y0), size: CGSize(width: CGFloat(w) * s, height: CGFloat(h) * s)), Painter.color(14, 16, 22))
        p.line(map(0, y0), map(w, y0), thick, Painter.white)
        for divX in [52.0, 244, 436, 588, 768] {
            p.line(map(divX, y0), map(divX, y0 + h), thin, Painter.color(35, 38, 48))
        }

        // Throttle lever
        let thr = rect(map(14, y0 + 18), map(38, y0 + h - 18))
        p.rectFilled(thr, Painter.black)
        p.rectStroke(thr, thin, Painter.white)
        let thrFrac = CGFloat(min(max(Double(f.throttle) / 1280.0, 0), 1))
        let fillH = thrFrac * (thr.height - 4 * s)
        if fillH > 0 {
            let col = thrFrac > 0.75 ? tint(Palette.green) : tint(Palette.amber)
            p.rectFilled(rect(CGPoint(x: thr.minX + 2 * s, y: thr.maxY - 2 * s - fillH), CGPoint(x: thr.maxX - 2 * s, y: thr.maxY - 2 * s)), col)
        }
        for i in 0..<5 {
            let ty = thr.maxY - CGFloat(i) * (thr.height / 4)
            p.line(CGPoint(x: thr.maxX, y: ty), CGPoint(x: thr.maxX + 4 * s, y: ty), thin, Painter.color(165, 170, 180))
        }
        p.text(map(26, y0 + h - 16), .centerCenter, "THR", fSm, cyan)

        let dialR = 54 * s
        func onDial(_ c: CGPoint, _ r: CGFloat, _ ang: Double) -> CGPoint {
            CGPoint(x: c.x + r * CGFloat(cos(ang)), y: c.y - r * CGFloat(sin(ang)))
        }

        // Airspeed
        let asi = map(148, y0 + 72)
        bezel(p, asi, dialR, s)
        p.text(CGPoint(x: asi.x, y: asi.y + 18 * s), .centerCenter, "ASI", fSm, cyan)
        for spd in stride(from: 0, through: 400, by: 40) {
            let ang = rad(225 - Double(spd) / 400 * 270)
            p.line(onDial(asi, dialR - 6 * s, ang), onDial(asi, dialR - 2 * s, ang), thin, Painter.white)
            if [80, 160, 240, 320, 400].contains(spd) {
                p.text(onDial(asi, dialR - 16 * s, ang), .centerCenter, String(spd / 10), 10 * s, Painter.white)
            }
        }
        let spdFrac = min(Projection.airspeed(f) / 400, 1)
        needle(p, asi, rad(225 - spdFrac * 270), 44 * s, 2 * s, Painter.white, yellow)

        // Altimeter
        let alt = map(148, y0 + 204)
        bezel(p, alt, dialR, s)
        p.text(CGPoint(x: alt.x, y: alt.y + 22 * s), .centerCenter, "ALT", fSm, cyan)
        for num in 0..<10 {
            let ang = rad(90 - Double(num) * 36)
            p.line(onDial(alt, dialR - 6 * s, ang), onDial(alt, dialR - 2 * s, ang), thin, Painter.white)
            p.text(onDial(alt, dialR - 16 * s, ang), .centerCenter, String(num), 10 * s, Painter.white)
        }
        let altFeet = max(f.yPlane / 4, 0)
        needle(p, alt, rad(90 - Double(altFeet % 10000) * 360 / 10000), 28 * s, 4 * s, Painter.color(180, 185, 195), nil)
        needle(p, alt, rad(90 - Double(altFeet % 1000) * 360 / 1000), 44 * s, 2 * s, Painter.white, tint(Palette.amber))

        // Artificial horizon
        let ah = map(340, y0 + 72)
        bezel(p, ah, dialR, s)
        let offY = (Double(pitch) / 64.0) * 1.5
        let ahY = y0 + 72
        if let (x0, yy0, x1, yy1) = Projection.clipLine(340 - 45 * cos(roll), ahY + offY + 45 * sin(roll),
                                                         340 + 45 * cos(roll), ahY + offY - 45 * sin(roll),
                                                         340 - 44, ahY - 44, 340 + 44, ahY + 44) {
            p.line(map(x0, yy0), map(x1, yy1), thick, Painter.white)
        }
        p.line(CGPoint(x: ah.x - 24 * s, y: ah.y), CGPoint(x: ah.x - 8 * s, y: ah.y), thick, yellow)
        p.line(CGPoint(x: ah.x + 8 * s, y: ah.y), CGPoint(x: ah.x + 24 * s, y: ah.y), thick, yellow)
        p.circleFilled(ah, 3 * s, yellow)
        if abs(f.zPlaneAngle) > 16384 {
            flasher = (flasher + 1) % 8
            if flasher < 4 {
                p.line(CGPoint(x: ah.x - 20 * s, y: ah.y - 36 * s), CGPoint(x: ah.x + 20 * s, y: ah.y - 36 * s), thick, red)
            }
        }

        // Compass
        let comp = map(340, y0 + 204)
        bezel(p, comp, dialR, s)
        for (deg, card, col) in [(0.0, "N", red), (90, "E", yellow), (180, "S", Painter.white), (270, "W", yellow)] {
            p.text(onDial(comp, dialR - 16 * s, rad(90 - deg)), .centerCenter, card, fSm, col)
        }
        needle(p, comp, rad(90 - Double(f.yPlaneAngle) * 360 / 65536), 42 * s, 2 * s, Painter.white, red)

        // Stick and rudder console
        let box = rect(map(452, y0 + 16), map(572, y0 + 244))
        p.rectFilled(box, Painter.black)
        p.rectStroke(box, thin, Painter.white)
        let scx = box.midX, scy = box.midY - 12 * s
        p.line(CGPoint(x: scx - 40 * s, y: scy), CGPoint(x: scx + 40 * s, y: scy), thin, Painter.color(45, 48, 56))
        p.line(CGPoint(x: scx, y: scy - 60 * s), CGPoint(x: scx, y: scy + 60 * s), thin, Painter.color(45, 48, 56))
        let stick = CGPoint(x: scx + CGFloat(f.aileronPos) / 128 * 44 * s, y: scy + CGFloat(f.elevatorPos) / 128 * 60 * s)
        p.circleFilled(stick, 5 * s, yellow)
        p.circleFilled(stick, 2 * s, Painter.white)
        p.rectFilled(rect(CGPoint(x: scx - 40 * s, y: box.maxY - 36 * s), CGPoint(x: scx + 40 * s, y: box.maxY - 34 * s)), Painter.color(80, 85, 100))
        let rudX = scx + CGFloat(f.rudderPos) / 128 * 36 * s
        p.rectFilled(rect(CGPoint(x: rudX - 5 * s, y: box.maxY - 40 * s), CGPoint(x: rudX + 5 * s, y: box.maxY - 30 * s)), cyan)
        p.text(CGPoint(x: scx, y: box.maxY - 14 * s), .centerCenter, "CONTROLS", fSm, cyan)

        // VSI
        let vsiC = map(676, y0 + 72)
        bezel(p, vsiC, dialR, s)
        p.text(CGPoint(x: vsiC.x + 18 * s, y: vsiC.y - 6 * s), .centerCenter, "VSI", fSm, cyan)
        for tick in -3...3 {
            let a = rad(180 + Double(tick) * 25)
            p.line(onDial(vsiC, dialR - 6 * s, a), onDial(vsiC, dialR - 2 * s, a), thin, Painter.white)
        }
        let vsi = min(max(f.yVelocity * 4, -2000), 2000)
        needle(p, vsiC, rad(180 + Double(vsi) / 2000 * 75), 44 * s, 2 * s, Painter.white, cyan)

        // Turn and slip
        let ts = map(676, y0 + 204)
        bezel(p, ts, dialR, s)
        p.text(CGPoint(x: ts.x - 32 * s, y: ts.y - 12 * s), .centerCenter, "L", fSm, Painter.white)
        p.text(CGPoint(x: ts.x + 24 * s, y: ts.y - 12 * s), .centerCenter, "R", fSm, Painter.white)
        let turnDef = CGFloat(min(max(Double(f.yTurn) / 32, -32), 32)) * s
        p.line(ts, CGPoint(x: ts.x + turnDef, y: ts.y - 38 * s), thick, Painter.white)
        let slipDef = CGFloat(min(max(Double(f.xTurn) / 64, -24), 24)) * s
        p.rectStroke(rect(CGPoint(x: ts.x - 28 * s, y: ts.y + 18 * s), CGPoint(x: ts.x + 28 * s, y: ts.y + 32 * s)), thin, Painter.color(45, 48, 56))
        p.circleFilled(CGPoint(x: ts.x + slipDef, y: ts.y + 25 * s), 5 * s, Painter.white)

        // Fuel
        let fuelBox = rect(map(788, y0 + 16), map(1004, y0 + 36))
        p.rectFilled(fuelBox, Painter.black)
        p.rectStroke(fuelBox, thin, Painter.white)
        let fuelFrac = CGFloat(min(max(Double(f.fuel) / 65, 0), 1))
        let fuelW = fuelFrac * (fuelBox.width - 4 * s)
        if fuelW > 0 {
            let col = fuelFrac > 0.35 ? tint(Palette.green) : (fuelFrac > 0.15 ? tint(Palette.amber) : red)
            p.rectFilled(rect(CGPoint(x: fuelBox.minX + 2 * s, y: fuelBox.minY + 2 * s), CGPoint(x: fuelBox.minX + 2 * s + fuelW, y: fuelBox.maxY - 2 * s)), col)
        }
        p.text(CGPoint(x: fuelBox.midX, y: fuelBox.midY), .centerCenter, "FUEL: \(f.fuel) GAL", fSm, Painter.white)

        // Radar
        let rc = map(896, y0 + 145)
        let rr = 68 * s
        let rbox = CGRect(x: rc.x - rr - 8 * s, y: rc.y - rr - 8 * s, width: 2 * (rr + 8 * s), height: 2 * (rr + 8 * s))
        p.rectFilled(rbox, Painter.black)
        p.rectStroke(rbox, thin, Painter.white)
        p.circleFilled(rc, rr, Painter.color(8, 24, 16))
        p.circleStroke(rc, rr, thin, tint(Palette.green))
        p.circleStroke(rc, rr * 0.5, thin, Painter.color(20, 60, 35))
        p.line(CGPoint(x: rc.x - rr, y: rc.y), CGPoint(x: rc.x + rr, y: rc.y), thin, Painter.color(20, 60, 35))
        p.line(CGPoint(x: rc.x, y: rc.y - rr), CGPoint(x: rc.x, y: rc.y + rr), thin, Painter.color(20, 60, 35))
        p.line(CGPoint(x: rc.x - 5 * s, y: rc.y), CGPoint(x: rc.x + 5 * s, y: rc.y), thin, Painter.white)
        p.line(CGPoint(x: rc.x, y: rc.y - 5 * s), CGPoint(x: rc.x, y: rc.y + 5 * s), thin, Painter.white)
        let rs = rr / 65536
        let rwx = rc.x + CGFloat(WorldData.objectX(1) - f.xPlane) * rs
        let rwy = rc.y - CGFloat(WorldData.objectZ(1) - f.zPlane) * rs
        if pow(rwx - rc.x, 2) + pow(rwy - rc.y, 2) <= rr * rr { p.circleFilled(CGPoint(x: rwx, y: rwy), 3 * s, Painter.white) }
        if f.themeActive {
            for a in f.aliens where a.isAlive {
                let ax = rc.x + CGFloat(a.x - f.xPlane) * rs
                let ay = rc.y - CGFloat(a.z - f.zPlane) * rs
                if pow(ax - rc.x, 2) + pow(ay - rc.y, 2) <= rr * rr { p.circleFilled(CGPoint(x: ax, y: ay), 4 * s, red) }
            }
        }
        p.text(CGPoint(x: rc.x, y: rbox.maxY + 10 * s), .centerCenter, "RADAR 25 MI", fSm, tint(Palette.green))

        // Lamps
        let lamps: [(String, Bool, CGColor)] = [
            ("U", f.ucStatus == 1, Painter.color(32, 232, 40)),
            ("F", f.flapsStatus == 1, tint(Palette.amber)),
            ("B", f.brakesStatus == 1, tint(Palette.amber)),
            ("T", f.themeActive, red),
        ]
        for (i, (lbl, on, col)) in lamps.enumerated() {
            let lx = 788.0 + Double(i) * 44
            let lr = rect(map(lx, y0 + 246), map(lx + 36, y0 + 270))
            p.rectFilled(lr, on ? col : Painter.color(21, 22, 29))
            p.rectStroke(lr, thin, on ? Painter.white : Painter.color(46, 49, 62))
            p.text(CGPoint(x: lr.midX, y: lr.midY), .centerCenter, lbl, fSm, on ? Painter.black : Painter.color(140, 145, 160))
        }
    }

    static func rect(_ a: CGPoint, _ b: CGPoint) -> CGRect { CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y) }

    private static func bezel(_ p: Painter, _ c: CGPoint, _ r: CGFloat, _ s: CGFloat) {
        // The Rust version used unscaled 4 px and 1.5 px here; kept the same.
        p.circleFilled(c, r + 4, Painter.color(35, 38, 48))
        p.circleFilled(c, r, Painter.black)
        p.circleStroke(c, r, 1.5, Painter.white)
    }

    private static func needle(_ p: Painter, _ c: CGPoint, _ ang: Double, _ length: CGFloat, _ width: CGFloat, _ col: CGColor, _ tip: CGColor?) {
        let ca = CGFloat(cos(ang)), sa = CGFloat(sin(ang))
        let end = CGPoint(x: c.x + length * ca, y: c.y - length * sa)
        if let tip {
            let mid = CGPoint(x: c.x + length * 0.7 * ca, y: c.y - length * 0.7 * sa)
            p.line(c, mid, width, col)
            p.line(mid, end, width, tip)
        } else {
            p.line(c, end, width, col)
        }
        p.circleFilled(c, 5, Painter.color(45, 48, 56))
        p.circleFilled(c, 2, Painter.white)
    }
}
