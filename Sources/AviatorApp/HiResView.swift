import AppKit
import AviatorCore

/// Next-gen Hi-Res Spitfire Mk.II 3D Canopy & Cockpit Dashboard (1024×768 logical).
/// Preserves exact 6502/Rust 3D projection geometry while rendering a graduated sky,
/// sunlit countryside grass, asphalt Runway 36, color-coded landmarks, and a
/// machined photorealistic Spitfire instrument panel.
enum HiResView {
    static let hiW: CGFloat = 1024, canopyH: CGFloat = 480, dashH: CGFloat = 288
    private static let rgbSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    // Pre-rendered 2x Retina (2048x576) static cockpit fascia (leather coaming, brushed
    // aluminum panel, raised riveted Six-Pack sub-panel, recessed bezels, and screws).
    private static let cachedDashBG: CGImage? = renderStaticDashboardFascia()

    private static func rad(_ d: Double) -> Double { d * Double.pi / 180 }

    private static func col(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1.0) -> CGColor {
        CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
    }

    private static func tintCol(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1.0, phosphor: Phosphor) -> CGColor {
        if phosphor == .classic { return col(r, g, b, a) }
        let lum = (0.299 * Double(r) + 0.587 * Double(g) + 0.114 * Double(b)) / 255.0
        if phosphor == .green {
            return CGColor(srgbRed: CGFloat(lum * 0.18), green: CGFloat(min(lum * 1.02, 1)), blue: CGFloat(lum * 0.28), alpha: a)
        }
        return CGColor(srgbRed: CGFloat(min(lum * 1.05, 1)), green: CGFloat(lum * 0.72), blue: CGFloat(lum * 0.16), alpha: a)
    }

    private static func gradient(_ ctx: CGContext, from: CGPoint, to: CGPoint, stops: [(CGFloat, CGColor)]) {
        let cols = stops.map(\.1) as CFArray
        let locs = stops.map(\.0)
        guard let g = CGGradient(colorsSpace: rgbSpace, colors: cols, locations: locs) else { return }
        ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func radial(_ ctx: CGContext, center: CGPoint, r0: CGFloat, r1: CGFloat, stops: [(CGFloat, CGColor)]) {
        let cols = stops.map(\.1) as CFArray
        let locs = stops.map(\.0)
        guard let g = CGGradient(colorsSpace: rgbSpace, colors: cols, locations: locs) else { return }
        ctx.drawRadialGradient(g, startCenter: center, startRadius: r0, endCenter: center, endRadius: r1,
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func drawImageFlipped(_ ctx: CGContext, _ img: CGImage, in r: CGRect, smooth: Bool = true) {
        ctx.saveGState()
        ctx.interpolationQuality = smooth ? .high : .none
        ctx.translateBy(x: r.minX, y: r.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: CGRect(origin: .zero, size: r.size))
        ctx.restoreGState()
    }

    // MARK: - Main Entry

    static func draw(_ p: Painter, rect game: CGRect, flight f: FlightModel, session: Session, flasher: inout Int) {
        flasher = (flasher + 1) % 3600
        let s = game.width / hiW
        let ctx = p.ctx
        let ph = session.phosphor
        func map(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: game.minX + CGFloat(x) * s, y: game.minY + CGFloat(y) * s) }
        func mapPt(_ pt: (Double, Double)) -> CGPoint { map(pt.0, pt.1) }
        func tint(_ c: RGB) -> CGColor { Painter.color(ph.tint(c)) }
        let mid = max(1.6 * s, 1)

        // ==== 1. OUTSIDE CANOPY (y = 0..480) ====
        let canopyRect = CGRect(x: game.minX, y: game.minY, width: game.width, height: canopyH * s)
        ctx.saveGState()
        ctx.clip(to: canopyRect)

        drawSkyAndCountryside(ctx, p: p, game: game, s: s, flight: f, phosphor: ph)
        draw3DGroundPatchwork(ctx, flight: f, mapPt: mapPt, phosphor: ph)
        drawRiverAndLake(ctx, s: s, flight: f, mapPt: mapPt, phosphor: ph)
        drawRunwayTarmacAndMarkings(ctx, p: p, s: s, flight: f, mapPt: mapPt, phosphor: ph)

        // Horizon atmospheric haze hairline (drawn behind 3D buildings & terrain structures)
        let cx = 512.0, cy = 288.0, fovX = 1638.4, fovY = 1536.0
        let (_, pitch, roll) = (Projection.pitchAndRoll(f).pitchRad, Projection.pitchAndRoll(f).pitch, Projection.pitchAndRoll(f).roll)
        let (ux, uy, uz) = Projection.cameraUpVector(f)
        let hA = ux / fovX, hB = -uy / fovY, hC = uz
        let hLen = hypot(hA, hB)
        if hLen > 1e-6 {
            let nuX = hA / hLen, nuY = hB / hLen
            let tx = -nuY, ty = nuX
            let hOff = -hC / hLen
            let hx = cx + nuX * hOff, hy = cy + nuY * hOff
            if let (x0, y0, x1, y1) = Projection.clipLine(hx - 1400 * tx, hy - 1400 * ty,
                                                             hx + 1400 * tx, hy + 1400 * ty,
                                                             0, 0, 1023, 479) {
                p.line(map(x0, y0), map(x1, y1), max(1.4 * s, 1), tintCol(215, 232, 245, 0.72, phosphor: ph))
            }
        }

        drawColoredWorldObjects(ctx, p: p, s: s, flight: f, mapPt: mapPt, phosphor: ph)
        drawSuspensionBridge3D(ctx, p: p, s: s, flight: f, mapPt: mapPt, phosphor: ph)
        drawAcornsville3D(ctx, p: p, s: s, flight: f, mapPt: mapPt, phosphor: ph)

        // Tracer Bullets (.303 glowing incandescent slugs)
        for b in f.bullets {
            let (bx, by, bz) = f.matrices.worldToBody(Double(b.x - f.xPlane), Double(b.y - f.yPlane), Double(b.z - f.zPlane))
            if bz > 10 {
                let sx = cx + fovX * (Double(bx) / Double(bz)), sy = cy - fovY * (Double(by) / Double(bz))
                if sx >= 0 && sx < 1024 && sy >= 0 && sy < 480 {
                    let pt = map(sx, sy)
                    p.circleFilled(pt, 5.5 * s, tintCol(255, 160, 40, 0.35, phosphor: ph))
                    p.circleFilled(pt, 2.8 * s, tintCol(255, 200, 60, 0.95, phosphor: ph))
                    p.circleFilled(pt, 1.3 * s, tintCol(255, 250, 230, 1.0, phosphor: ph))
                }
            }
        }

        // Aliens (The Theme — shaded metallic emerald plasma craft)
        if f.themeActive {
            for a in f.aliens where a.isAlive {
                let viewOffsets = [0, 49152, 16384, 32768]
                let yawAng = Double(viewOffsets[f.viewDirection]) * 2.0 * Double.pi / 65536.0
                let (bx0, by0, bz0) = f.matrices.worldToBody(Double(a.x - f.xPlane), Double(a.y - f.yPlane), Double(a.z - f.zPlane))
                let ax = yawAng == 0 ? Double(bx0) : Double(bx0) * cos(yawAng) + Double(bz0) * sin(yawAng)
                let az = yawAng == 0 ? Double(bz0) : -Double(bx0) * sin(yawAng) + Double(bz0) * cos(yawAng)
                let ay = Double(by0)
                if az > 20 {
                    let asx = cx + fovX * (ax / az), asy = cy - fovY * (ay / az)
                    if asx >= -120 && asx < 1144 && asy >= -120 && asy < 600 {
                        let size = max((1024.0 * Double(a.scale) * 16.0) / az, 7.0)
                        let pts = [map(asx, asy - size * 0.72), map(asx + size * 1.15, asy),
                                   map(asx, asy + size * 0.72), map(asx - size * 1.15, asy)]
                        ctx.saveGState()
                        ctx.beginPath()
                        ctx.move(to: pts[0]); pts.dropFirst().forEach { ctx.addLine(to: $0) }; ctx.closePath()
                        ctx.setFillColor(tintCol(24, 145, 76, 0.55, phosphor: ph))
                        ctx.fillPath()
                        ctx.beginPath()
                        ctx.move(to: pts[0]); pts.dropFirst().forEach { ctx.addLine(to: $0) }; ctx.closePath()
                        ctx.setStrokeColor(tintCol(90, 255, 140, 0.98, phosphor: ph))
                        ctx.setLineWidth(mid)
                        ctx.strokePath()
                        // Upper glowing cockpit dome & warm amber core
                        p.circleFilled(map(asx, asy), max(CGFloat(size * 0.24) * s, 2 * s), tintCol(255, 220, 75, 0.9, phosphor: ph))
                        ctx.restoreGState()
                    }
                }
            }
        }

        // Spitfire canopy metallic framing, glass sheen & reflector gunsight
        drawCanopyFrame(ctx, p: p, game: game, s: s, phosphor: ph)
        if session.bbc.showGunsights && f.viewDirection == 0 {
            drawReflectorGunsight(ctx, p: p, s: s, map: map, phosphor: ph)
        }

        // Non-overlapping sleek translucent HUD badges
        drawCanopyHUD(ctx, p: p, s: s, flight: f, flasher: flasher, map: map, tint: tint, phosphor: ph)

        ctx.restoreGState() // End canopy clip

        // ==== 2. PS5-GRADE SPITFIRE MK.II DASHBOARD (y = 480..768) ====
        let dashY = Double(canopyH)
        let dashRect = CGRect(origin: map(0, dashY), size: CGSize(width: game.width, height: dashH * s))
        ctx.saveGState()
        ctx.clip(to: dashRect)

        if let bg = cachedDashBG {
            drawImageFlipped(ctx, bg, in: dashRect, smooth: true)
        } else {
            p.rectFilled(dashRect, col(22, 24, 30))
        }

        // Dynamic Cockpit Controls & Instruments
        drawThrottleLever(ctx, p: p, s: s, y0: dashY, flight: f, map: map, phosphor: ph)
        drawSixPackInstruments(ctx, p: p, s: s, y0: dashY, flight: f, pitch: pitch, roll: roll,
                               flasher: flasher, map: map, phosphor: ph)
        drawFlightControlsAndEngineBay(ctx, p: p, s: s, y0: dashY, flight: f, flasher: flasher, map: map, phosphor: ph)
        drawRadarAndAnnunciators(ctx, p: p, s: s, y0: dashY, flight: f, flasher: flasher, map: map, phosphor: ph)

        // Subtle green/amber phosphor screen filter on instruments when monochrome phosphor chosen
        if ph != .classic {
            ctx.setFillColor(ph == .green ? CGColor(srgbRed: 0.08, green: 0.45, blue: 0.12, alpha: 0.22)
                                          : CGColor(srgbRed: 0.50, green: 0.32, blue: 0.04, alpha: 0.22))
            ctx.fill(dashRect)
        }
        ctx.restoreGState()
    }

    // MARK: - 3D Canopy Sky, Clouds, Ground & Runway

    private static func drawSkyAndCountryside(_ ctx: CGContext, p: Painter, game: CGRect, s: CGFloat,
                                              flight f: FlightModel, phosphor ph: Phosphor) {
        let cx = 512.0, cy = 288.0, fovX = 1638.4, fovY = 1536.0
        let (ux, uy, uz) = Projection.cameraUpVector(f)
        let hA = ux / fovX, hB = -uy / fovY, hC = uz
        let hLen = hypot(hA, hB)

        // Pure vertical climb/dive fallback
        if hLen < 1e-5 {
            let skyTop = uz >= 0
            p.rectFilled(CGRect(x: game.minX, y: game.minY, width: game.width, height: canopyH * s),
                         skyTop ? tintCol(14, 42, 108, 1, phosphor: ph) : tintCol(46, 94, 38, 1, phosphor: ph))
            return
        }

        let nuX = hA / hLen, nuY = hB / hLen
        let hOff = -hC / hLen
        let hx = cx + nuX * hOff, hy = cy + nuY * hOff
        let exactAngle = atan2(nuX, -nuY)

        let hScreen = CGPoint(x: game.minX + CGFloat(hx) * s, y: game.minY + CGFloat(hy) * s)
        ctx.saveGState()
        ctx.translateBy(x: hScreen.x, y: hScreen.y)
        ctx.rotate(by: CGFloat(exactAngle))

        let extent: CGFloat = 3400 * s
        let skyGradH: CGFloat = 1280 * s
        let gndGradH: CGFloat = 1150 * s

        // Rich atmospheric sky gradient (y < 0) so climbs/dives shift tones dramatically!
        let skyBox = CGRect(x: -extent, y: -extent, width: 2 * extent, height: extent + 2 * s)
        ctx.saveGState()
        ctx.clip(to: skyBox)
        gradient(ctx, from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0, y: -skyGradH), stops: [
            (0.00, tintCol(202, 228, 246, 1, phosphor: ph)), // Horizon bright pale-blue haze
            (0.14, tintCol(132, 188, 236, 1, phosphor: ph)), // Lower sunlit azure
            (0.38, tintCol(62, 132, 212, 1, phosphor: ph)),  // Mid Battle-of-Britain sky
            (0.70, tintCol(26, 74, 156, 1, phosphor: ph)),   // High climb royal cobalt
            (1.00, tintCol(10, 28, 78, 1, phosphor: ph)),    // Stratospheric zenith
        ])

        // Soft parallax cumulus cloud layers just above horizon, scrolling cleanly with heading
        let yawFrac = Double((f.yPlaneAngle + f.viewDirection * 16384) & 0xFFFF) / 65536.0
        for cIdx in 0..<8 {
            let phase = (Double(cIdx) / 8.0 - yawFrac).truncatingRemainder(dividingBy: 1.0)
            let wrapped = phase < -0.5 ? phase + 1.0 : (phase > 0.5 ? phase - 1.0 : phase)
            let clX = CGFloat(wrapped * 2200.0) * s
            let clY = -CGFloat(42 + (cIdx % 3) * 38) * s
            let clW = CGFloat(240 + (cIdx % 4) * 55) * s
            let clH = CGFloat(24 + (cIdx % 3) * 10) * s
            let clRect = CGRect(x: clX - clW * 0.5, y: clY - clH * 0.5, width: clW, height: clH)
            ctx.setFillColor(tintCol(240, 247, 255, 0.28, phosphor: ph))
            ctx.fillEllipse(in: clRect)
            ctx.setFillColor(tintCol(252, 254, 255, 0.18, phosphor: ph))
            ctx.fillEllipse(in: clRect.insetBy(dx: clW * 0.18, dy: clH * 0.22).offsetBy(dx: -clW * 0.08, dy: -clH * 0.12))
        }
        ctx.restoreGState()

        // Sunlit rolling English countryside pasture gradient (y > 0)
        let gndBox = CGRect(x: -extent, y: 0, width: 2 * extent, height: extent)
        ctx.saveGState()
        ctx.clip(to: gndBox)
        gradient(ctx, from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0, y: gndGradH), stops: [
            (0.00, tintCol(146, 178, 146, 1, phosphor: ph)), // Distant aerial perspective sage mist
            (0.08, tintCol(92, 142, 74, 1, phosphor: ph)),   // Rolling distant hills green
            (0.28, tintCol(58, 114, 46, 1, phosphor: ph)),   // English summer meadow
            (0.65, tintCol(40, 88, 34, 1, phosphor: ph)),    // Mid pasture
            (1.00, tintCol(24, 60, 22, 1, phosphor: ph)),    // Deep foreground turf
        ])
        ctx.restoreGState()

        // Luminous horizon scattering glow bridging sky & pasture
        gradient(ctx, from: CGPoint(x: 0, y: -22 * s), to: CGPoint(x: 0, y: 20 * s), stops: [
            (0.00, tintCol(215, 236, 250, 0.00, phosphor: ph)),
            (0.52, tintCol(228, 240, 248, 0.38, phosphor: ph)),
            (1.00, tintCol(180, 210, 178, 0.00, phosphor: ph)),
        ])

        ctx.restoreGState()
    }

    /// Subtle 3D world-locked pasture patchwork on y = 0 so low-altitude ground speed and altitude read immediately.
    private static func draw3DGroundPatchwork(_ ctx: CGContext, flight f: FlightModel,
                                              mapPt: ((Double, Double)) -> CGPoint, phosphor ph: Phosphor) {
        let step = 2048.0
        let snapX = floor(Double(f.xPlane) / step) * step
        let snapZ = floor(Double(f.zPlane) / step) * step
        let cx = 512.0, cy = 288.0, fovX = 1638.4, fovY = 1536.0
        for gx in -5...5 {
            for gz in -5...5 {
                let ix = Int(round((snapX / step))) + gx
                let iz = Int(round((snapZ / step))) + gz
                if ((ix + iz) & 1) != 0 { continue }
                let x0 = snapX + Double(gx) * step
                let z0 = snapZ + Double(gz) * step
                let quad = [(x0, 0.0, z0), (x0 + step, 0.0, z0), (x0 + step, 0.0, z0 + step), (x0, 0.0, z0 + step)]
                guard let proj = Projection.projectWorldPolygon(quad, flight: f, cx: cx, cy: cy, fovX: fovX, fovY: fovY) else { continue }
                let d2 = Double(gx * gx + gz * gz)
                let a = CGFloat(max(0.04, 0.14 - d2 * 0.004))
                let warm = ((ix * 3 + iz * 5) & 3) == 0
                ctx.setFillColor(warm ? tintCol(98, 126, 52, a, phosphor: ph) : tintCol(32, 74, 28, a, phosphor: ph))
                ctx.beginPath()
                ctx.move(to: mapPt(proj[0]))
                for pt in proj.dropFirst() { ctx.addLine(to: mapPt(pt)) }
                ctx.closePath()
                ctx.fillPath()
            }
        }
    }

    /// Draws filled charcoal tarmac for Runway 36 (Object 1) plus threshold & verge markings.
    private static func drawRunwayTarmacAndMarkings(_ ctx: CGContext, p: Painter, s: CGFloat, flight f: FlightModel,
                                                    mapPt: ((Double, Double)) -> CGPoint, phosphor ph: Phosphor) {
        let cx = 512.0, cy = 288.0, fovX = 1638.4, fovY = 1536.0
        let ox = Double(WorldData.objectX(1)), oy = Double(WorldData.objectY(1)), oz = Double(WorldData.objectZ(1))

        // Gravel shoulder verge around Runway 36
        let shoulder = [(ox - 24, oy, oz - 32), (ox + 280, oy, oz - 32), (ox + 280, oy, oz + 6176), (ox - 24, oy, oz + 6176)]
        if let sProj = Projection.projectWorldPolygon(shoulder, flight: f, cx: cx, cy: cy, fovX: fovX, fovY: fovY) {
            ctx.setFillColor(tintCol(88, 86, 68, 0.85, phosphor: ph))
            ctx.beginPath()
            ctx.move(to: mapPt(sProj[0])); sProj.dropFirst().forEach { ctx.addLine(to: mapPt($0)) }; ctx.closePath()
            ctx.fillPath()
        }

        // Weathered dark charcoal asphalt surface
        let tarmac = [(ox, oy, oz), (ox + 256, oy, oz), (ox + 256, oy, oz + 6144), (ox, oy, oz + 6144)]
        if let tProj = Projection.projectWorldPolygon(tarmac, flight: f, cx: cx, cy: cy, fovX: fovX, fovY: fovY) {
            ctx.setFillColor(tintCol(42, 46, 54, 1.0, phosphor: ph))
            ctx.beginPath()
            ctx.move(to: mapPt(tProj[0])); tProj.dropFirst().forEach { ctx.addLine(to: mapPt($0)) }; ctx.closePath()
            ctx.fillPath()
        }

        // Painted white piano-key thresholds at south and north runway ends
        for tzBase in [oz + 96.0, oz + 5680.0] {
            for barX in [18.0, 66.0, 156.0, 204.0] {
                let bar = [(ox + barX, oy, tzBase), (ox + barX + 34, oy, tzBase),
                           (ox + barX + 34, oy, tzBase + 280), (ox + barX, oy, tzBase + 280)]
                if let bProj = Projection.projectWorldPolygon(bar, flight: f, cx: cx, cy: cy, fovX: fovX, fovY: fovY) {
                    ctx.setFillColor(tintCol(240, 244, 248, 0.92, phosphor: ph))
                    ctx.beginPath()
                    ctx.move(to: mapPt(bProj[0])); bProj.dropFirst().forEach { ctx.addLine(to: mapPt($0)) }; ctx.closePath()
                    ctx.fillPath()
                }
            }
        }
    }

    private static func drawColoredWorldObjects(_ ctx: CGContext, p: Painter, s: CGFloat, flight f: FlightModel,
                                                mapPt: ((Double, Double)) -> CGPoint, phosphor ph: Phosphor) {
        let cx = 512.0, cy = 288.0, fovX = 1638.4, fovY = 1536.0
        let segs = Projection.wireframeByObject(f, cx: cx, cy: cy, fovX: fovX, fovY: fovY, xmax: 1023, ymax: 479)
        let thinW = max(1.3 * s, 1), boldW = max(2.1 * s, 1.2)

        for seg in segs {
            // Skip raw wireframe where solid 3D architecture is drawn
            if seg.obj == 34 { continue }
            if seg.obj == 2 && (14...23).contains(seg.lineId) { continue }
            let color: CGColor
            let width: CGFloat
            switch seg.obj {
            case 1:
                color = tintCol(246, 248, 250, 0.96, phosphor: ph) // Bright runway edges & centerline
                width = boldW
            case 2:
                color = tintCol(125, 200, 245, 0.75, phosphor: ph) // River edge shimmer
                width = thinW
            case 3, 4, 5:
                color = tintCol(95, 195, 252, 0.72, phosphor: ph) // River & lake bank highlight
                width = thinW
            case 6...15:
                color = tintCol(36, 120, 44, 0.95, phosphor: ph) // Woodland trees & hedgerows
                width = thinW
            case 16...29:
                color = tintCol(182, 166, 86, 0.85, phosphor: ph) // Farmland field boundaries
                width = thinW
            default:
                color = tintCol(234, 206, 168, 0.95, phosphor: ph) // Distant hills & peaks
                width = boldW
            }
            p.line(mapPt((seg.x0, seg.y0)), mapPt((seg.x1, seg.y1)), width, color)
        }
    }

    // MARK: - Filled Lake, River, 3D Suspension Bridge & 3D Acornsville

    private struct SortedFace {
        let dist2: Double
        let pts: [(Double, Double, Double)]
        let fill: CGColor
        let stroke: CGColor
        let width: CGFloat
        let decals: [(pts: [(Double, Double, Double)], fill: CGColor)]
    }

    private static func appendSortedFaces(_ faces: [SortedFace], to ctx: CGContext, flight f: FlightModel,
                                          mapPt: ((Double, Double)) -> CGPoint) {
        let cx = 512.0, cy = 288.0, fovX = 1638.4, fovY = 1536.0
        for face in faces.sorted(by: { $0.dist2 > $1.dist2 }) {
            guard let proj = Projection.projectWorldPolygon(face.pts, flight: f, cx: cx, cy: cy, fovX: fovX, fovY: fovY) else { continue }
            ctx.setFillColor(face.fill)
            ctx.beginPath()
            ctx.move(to: mapPt(proj[0])); proj.dropFirst().forEach { ctx.addLine(to: mapPt($0)) }; ctx.closePath()
            ctx.fillPath()
            ctx.setStrokeColor(face.stroke)
            ctx.setLineWidth(face.width)
            ctx.beginPath()
            ctx.move(to: mapPt(proj[0])); proj.dropFirst().forEach { ctx.addLine(to: mapPt($0)) }; ctx.closePath()
            ctx.strokePath()
            for decal in face.decals {
                guard let dp = Projection.projectWorldPolygon(decal.pts, flight: f, cx: cx, cy: cy, fovX: fovX, fovY: fovY) else { continue }
                ctx.setFillColor(decal.fill)
                ctx.beginPath()
                ctx.move(to: mapPt(dp[0])); dp.dropFirst().forEach { ctx.addLine(to: mapPt($0)) }; ctx.closePath()
                ctx.fillPath()
            }
        }
    }

    private static func avgDist2(_ pts: [(Double, Double, Double)], flight f: FlightModel) -> Double {
        var mx = 0.0, my = 0.0, mz = 0.0
        for p in pts { mx += p.0; my += p.1; mz += p.2 }
        let n = Double(max(pts.count, 1))
        let dx = mx / n - Double(f.xPlane), dy = my / n - Double(f.yPlane), dz = mz / n - Double(f.zPlane)
        return dx * dx + dy * dy + dz * dz
    }

    private static func drawRiverAndLake(_ ctx: CGContext, s: CGFloat, flight f: FlightModel,
                                         mapPt: ((Double, Double)) -> CGPoint, phosphor ph: Phosphor) {
        let cx = 512.0, cy = 288.0, fovX = 1638.4, fovY = 1536.0
        let wp = Projection.worldPoints(legacy: false)
        func pt(_ id: Int) -> (Double, Double, Double)? {
            guard let (x, _, z) = wp[id] else { return nil }
            return (Double(x), 0.0, Double(z))
        }
        let waterFill = tintCol(32, 108, 182, 0.90, phosphor: ph)
        let bankStroke = tintCol(110, 192, 242, 0.65, phosphor: ph)

        func fillWater(_ worldPts: [(Double, Double, Double)]) {
            guard let proj = Projection.projectWorldPolygon(worldPts, flight: f, cx: cx, cy: cy, fovX: fovX, fovY: fovY) else { return }
            ctx.setFillColor(waterFill)
            ctx.beginPath()
            ctx.move(to: mapPt(proj[0])); proj.dropFirst().forEach { ctx.addLine(to: mapPt($0)) }; ctx.closePath()
            ctx.fillPath()
            ctx.setStrokeColor(bankStroke)
            ctx.setLineWidth(max(1.1 * s, 0.8))
            ctx.beginPath()
            ctx.move(to: mapPt(proj[0])); proj.dropFirst().forEach { ctx.addLine(to: mapPt($0)) }; ctx.closePath()
            ctx.strokePath()
        }

        // Lake basin just south of the Suspension Bridge
        let lakeIds = [115, 116, 113, 112, 111, 61, 60, 52, 51, 57, 58, 59, 114]
        let lakePts = lakeIds.compactMap { pt($0) }
        if lakePts.count == lakeIds.count { fillWater(lakePts) }

        // Channel under the Suspension Bridge linking Lake to winding River
        if let p51 = pt(51), let p52 = pt(52), let p50 = pt(50), let p49 = pt(49) {
            fillWater([p51, p52, p50, p49])
        }

        // Winding River flowing NE to North edge
        let bankPairs = [(49, 50), (62, 63), (64, 65), (66, 67), (119, 120), (68, 69),
                         (70, 71), (117, 118), (72, 73), (74, 75), (76, 77), (78, 79),
                         (101, 100), (102, 103), (105, 104), (107, 106)]
        for i in 0..<(bankPairs.count - 1) {
            let (l0, r0) = bankPairs[i], (l1, r1) = bankPairs[i + 1]
            if let a = pt(l0), let b = pt(r0), let c = pt(r1), let d = pt(l1) {
                fillWater([a, b, c, d])
            }
        }
        if let lEnd = pt(107), let rEnd = pt(106), let tip = pt(109) {
            fillWater([lEnd, rEnd, tip])
        }
    }

    private static func addBoxFaces(into faces: inout [SortedFace], flight f: FlightModel,
                                    x0: Double, x1: Double, y0: Double, y1: Double, z0: Double, z1: Double,
                                    southCol: CGColor, northCol: CGColor, eastCol: CGColor, westCol: CGColor,
                                    topCol: CGColor, stroke: CGColor, width: CGFloat,
                                    decals: [Int: [(pts: [(Double, Double, Double)], fill: CGColor)]] = [:]) {
        let sideQuads: [(Int, [(Double, Double, Double)], CGColor)] = [
            (0, [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0)], southCol), // South (facing Runway/Acornsville)
            (1, [(x1, y0, z1), (x0, y0, z1), (x0, y1, z1), (x1, y1, z1)], northCol), // North
            (2, [(x1, y0, z0), (x1, y0, z1), (x1, y1, z1), (x1, y1, z0)], eastCol),  // East (sunlit)
            (3, [(x0, y0, z1), (x0, y0, z0), (x0, y1, z0), (x0, y1, z1)], westCol),  // West
            (4, [(x0, y1, z0), (x1, y1, z0), (x1, y1, z1), (x0, y1, z1)], topCol),   // Top
        ]
        for (idx, q, c) in sideQuads {
            faces.append(SortedFace(dist2: avgDist2(q, flight: f), pts: q, fill: c, stroke: stroke, width: width, decals: decals[idx] ?? []))
        }
    }

    private static func drawSuspensionBridge3D(_ ctx: CGContext, p: Painter, s: CGFloat, flight f: FlightModel,
                                               mapPt: ((Double, Double)) -> CGPoint, phosphor ph: Phosphor) {
        guard hypot(Double(f.xPlane - FlightModel.bridgeCenterX), Double(f.zPlane - FlightModel.bridgeCenterZ)) < 46000 else { return }
        let cx = 512.0, cy = 288.0, fovX = 1638.4, fovY = 1536.0
        let z0 = 34400.0, z1 = 34476.0, zMid = (z0 + z1) * 0.5
        let deckY = 80.0
        var faces: [SortedFace] = []
        let roadCol = tintCol(58, 64, 74, 1, phosphor: ph)
        let roadEdge = tintCol(185, 195, 210, 0.9, phosphor: ph)
        let steelLit = tintCol(208, 216, 228, 1, phosphor: ph)
        let steelMid = tintCol(156, 166, 182, 1, phosphor: ph)
        let steelDark = tintCol(104, 114, 130, 1, phosphor: ph)
        let steelEdge = tintCol(65, 74, 88, 0.9, phosphor: ph)

        // Ramps & elevated center deck (open clear airspace beneath y = 80 for flying under!)
        let westRamp = [(19224.0, 0.0, z0), (19608.0, deckY, z0), (19608.0, deckY, z1), (19224.0, 0.0, z1)]
        let midDeck = [(19608.0, deckY, z0), (20312.0, deckY, z0), (20312.0, deckY, z1), (19608.0, deckY, z1)]
        let eastRamp = [(20312.0, deckY, z0), (20696.0, 0.0, z0), (20696.0, 0.0, z1), (20312.0, deckY, z1)]
        for slab in [westRamp, midDeck, eastRamp] {
            faces.append(SortedFace(dist2: avgDist2(slab, flight: f), pts: slab, fill: roadCol, stroke: roadEdge, width: max(1.4 * s, 1), decals: []))
        }

        // 4 Steel Pylon Towers + Top Portal Crossbeams
        let tw = 16.0
        for px in [19608.0, 20312.0] {
            addBoxFaces(into: &faces, flight: f, x0: px - tw * 0.5, x1: px + tw * 0.5, y0: 0, y1: 160, z0: z0 - tw, z1: z0,
                        southCol: steelMid, northCol: steelMid, eastCol: steelLit, westCol: steelDark, topCol: steelLit,
                        stroke: steelEdge, width: max(1.0 * s, 0.8))
            addBoxFaces(into: &faces, flight: f, x0: px - tw * 0.5, x1: px + tw * 0.5, y0: 0, y1: 160, z0: z1, z1: z1 + tw,
                        southCol: steelMid, northCol: steelMid, eastCol: steelLit, westCol: steelDark, topCol: steelLit,
                        stroke: steelEdge, width: max(1.0 * s, 0.8))
            addBoxFaces(into: &faces, flight: f, x0: px - tw * 0.5, x1: px + tw * 0.5, y0: 146, y1: 160, z0: z0, z1: z1,
                        southCol: steelDark, northCol: steelDark, eastCol: steelLit, westCol: steelMid, topCol: steelLit,
                        stroke: steelEdge, width: max(1.0 * s, 0.8))
        }
        appendSortedFaces(faces, to: ctx, flight: f, mapPt: mapPt)

        // Road centerline markings, parabolic main cables & vertical suspender hangers
        func drawSeg(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ col: CGColor, _ w: CGFloat) {
            guard let (sx0, sy0, sx1, sy1) = Projection.projectLine3D(a, b, flight: f, cx: cx, cy: cy, fovX: fovX, fovY: fovY, xmax: 1023, ymax: 479) else { return }
            p.line(mapPt((sx0, sy0)), mapPt((sx1, sy1)), w, col)
        }
        let stripeCol = tintCol(248, 232, 128, 0.9, phosphor: ph)
        let cableCol = tintCol(228, 236, 248, 0.95, phosphor: ph)
        let hangerCol = tintCol(185, 200, 220, 0.72, phosphor: ph)
        for i in stride(from: 19640.0, to: 20290.0, by: 90.0) {
            drawSeg((i, deckY + 0.5, zMid), (i + 45.0, deckY + 0.5, zMid), stripeCol, max(1.4 * s, 1))
        }
        for cz in [z0 - tw * 0.5, z1 + tw * 0.5] {
            // West anchor cable (19224, 0) -> (19608, 160)
            var prev = (19224.0, 0.0, cz)
            for k in 1...6 {
                let t = Double(k) / 6.0
                let cur = (19224.0 + 384.0 * t, 160.0 * pow(t, 1.3), cz)
                drawSeg(prev, cur, cableCol, max(1.8 * s, 1.1)); prev = cur
            }
            // Main catenary span (19608, 160) -> sag (19960, 88) -> (20312, 160) + vertical hangers
            prev = (19608.0, 160.0, cz)
            for k in 1...8 {
                let t = Double(k) / 8.0
                let u = (t - 0.5) * 2.0
                let x = 19608.0 + 704.0 * t
                let y = 88.0 + 72.0 * u * u
                let cur = (x, y, cz)
                drawSeg(prev, cur, cableCol, max(1.8 * s, 1.1))
                if k < 8 { drawSeg(cur, (x, deckY, cz), hangerCol, max(1.0 * s, 0.7)) }
                prev = cur
            }
            // East anchor cable (20312, 160) -> (20696, 0)
            prev = (20312.0, 160.0, cz)
            for k in 1...6 {
                let t = Double(k) / 6.0
                let cur = (20312.0 + 384.0 * t, 160.0 * pow(1.0 - t, 1.3), cz)
                drawSeg(prev, cur, cableCol, max(1.8 * s, 1.1)); prev = cur
            }
        }
    }

    private static func drawAcornsville3D(_ ctx: CGContext, p: Painter, s: CGFloat, flight f: FlightModel,
                                          mapPt: ((Double, Double)) -> CGPoint, phosphor ph: Phosphor) {
        guard hypot(Double(f.xPlane - FlightModel.townCenterX), Double(f.zPlane - FlightModel.townCenterZ)) < 46000 else { return }
        let cx = 512.0, cy = 288.0, fovX = 1638.4, fovY = 1536.0
        let roadDark = tintCol(52, 56, 66, 1, phosphor: ph)
        let curbCol = tintCol(190, 186, 168, 0.88, phosphor: ph)
        let laneCol = tintCol(242, 224, 128, 0.85, phosphor: ph)

        // High Street (E-W: X=1050..2130, Z=960..1152) and North Avenue (N-S: X=1376..1568, Z=1152..1690)
        for road in [
            [(1050.0, 0.0, 960.0), (2130.0, 0.0, 960.0), (2130.0, 0.0, 1152.0), (1050.0, 0.0, 1152.0)],
            [(1376.0, 0.0, 1152.0), (1568.0, 0.0, 1152.0), (1568.0, 0.0, 1690.0), (1376.0, 0.0, 1690.0)],
        ] {
            if let proj = Projection.projectWorldPolygon(road, flight: f, cx: cx, cy: cy, fovX: fovX, fovY: fovY) {
                ctx.setFillColor(roadDark)
                ctx.beginPath()
                ctx.move(to: mapPt(proj[0])); proj.dropFirst().forEach { ctx.addLine(to: mapPt($0)) }; ctx.closePath()
                ctx.fillPath()
                ctx.setStrokeColor(curbCol); ctx.setLineWidth(max(1.2 * s, 0.9))
                ctx.beginPath()
                ctx.move(to: mapPt(proj[0])); proj.dropFirst().forEach { ctx.addLine(to: mapPt($0)) }; ctx.closePath()
                ctx.strokePath()
            }
        }
        for x in stride(from: 1090.0, to: 2070.0, by: 140.0) {
            if let seg = Projection.projectLine3D((x, 0.5, 1056), (x + 70, 0.5, 1056), flight: f, cx: cx, cy: cy, fovX: fovX, fovY: fovY, xmax: 1023, ymax: 479) {
                p.line(mapPt((seg.0, seg.1)), mapPt((seg.2, seg.3)), max(1.2 * s, 0.8), laneCol)
            }
        }

        var faces: [SortedFace] = []
        let outline = tintCol(38, 34, 30, 0.72, phosphor: ph)
        let winLit = tintCol(252, 224, 148, 0.85, phosphor: ph)
        let winCool = tintCol(140, 185, 215, 0.78, phosphor: ph)

        func addPitchedRoof(x0: Double, x1: Double, yBase: Double, yPeak: Double, z0: Double, z1: Double,
                            slopeLight: CGColor, slopeDark: CGColor, gableCol: CGColor) {
            let xm = (x0 + x1) * 0.5, zm = (z0 + z1) * 0.5
            let ew = (x1 - x0) >= (z1 - z0)
            let polys: [([(Double, Double, Double)], CGColor)]
            if ew {
                polys = [
                    ([(x0, yBase, z0), (x1, yBase, z0), (x1, yPeak, zm), (x0, yPeak, zm)], slopeDark),
                    ([(x1, yBase, z1), (x0, yBase, z1), (x0, yPeak, zm), (x1, yPeak, zm)], slopeLight),
                    ([(x0, yBase, z1), (x0, yBase, z0), (x0, yPeak, zm)], gableCol),
                    ([(x1, yBase, z0), (x1, yBase, z1), (x1, yPeak, zm)], slopeLight),
                ]
            } else {
                polys = [
                    ([(x1, yBase, z0), (x1, yBase, z1), (xm, yPeak, z1), (xm, yPeak, z0)], slopeLight),
                    ([(x0, yBase, z1), (x0, yBase, z0), (xm, yPeak, z0), (xm, yPeak, z1)], slopeDark),
                    ([(x0, yBase, z0), (x1, yBase, z0), (xm, yPeak, z0)], gableCol),
                    ([(x1, yBase, z1), (x0, yBase, z1), (xm, yPeak, z1)], gableCol),
                ]
            }
            for (q, c) in polys {
                faces.append(SortedFace(dist2: avgDist2(q, flight: f), pts: q, fill: c, stroke: outline, width: max(1.0 * s, 0.8), decals: []))
            }
        }

        // Helper for cottages & civic buildings
        func addBuilding(x0: Double, x1: Double, h: Double, z0: Double, z1: Double, peakH: Double,
                         stoneLit: CGColor, stoneMid: CGColor, stoneDark: CGColor,
                         roofLit: CGColor, roofDark: CGColor, rows: Int, cols: Int, winColor: CGColor) {
            var decals: [Int: [(pts: [(Double, Double, Double)], fill: CGColor)]] = [:]
            for r in 0..<rows {
                let wy0 = h * (0.20 + Double(r) * 0.42), wy1 = wy0 + h * 0.22
                for c in 0..<cols {
                    let t0 = (Double(c) + 0.28) / Double(cols), t1 = (Double(c) + 0.72) / Double(cols)
                    let sx0 = x0 + (x1 - x0) * t0, sx1 = x0 + (x1 - x0) * t1
                    let sz0 = z0 + (z1 - z0) * t0, sz1 = z0 + (z1 - z0) * t1
                    decals[0, default: []].append(([(sx0, wy0, z0), (sx1, wy0, z0), (sx1, wy1, z0), (sx0, wy1, z0)], winColor))
                    decals[1, default: []].append(([(sx1, wy0, z1), (sx0, wy0, z1), (sx0, wy1, z1), (sx1, wy1, z1)], winColor))
                    decals[2, default: []].append(([(x1, wy0, sz0), (x1, wy0, sz1), (x1, wy1, sz1), (x1, wy1, sz0)], winColor))
                    decals[3, default: []].append(([(x0, wy0, sz1), (x0, wy0, sz0), (x0, wy1, sz0), (x0, wy1, sz1)], winColor))
                }
            }
            addBoxFaces(into: &faces, flight: f, x0: x0, x1: x1, y0: 0, y1: h, z0: z0, z1: z1,
                        southCol: stoneMid, northCol: stoneDark, eastCol: stoneLit, westCol: stoneDark, topCol: roofDark,
                        stroke: outline, width: max(1.1 * s, 0.9), decals: decals)
            addPitchedRoof(x0: x0, x1: x1, yBase: h, yPeak: h + peakH, z0: z0, z1: z1,
                           slopeLight: roofLit, slopeDark: roofDark, gableCol: stoneMid)
        }

        // 1. Town Hall (Object 34 South Wing: X=1088..1728, Z=832..960, Y=0..256)
        addBuilding(x0: 1088, x1: 1728, h: 256, z0: 832, z1: 960, peakH: 52,
                    stoneLit: tintCol(238, 224, 192, 1, phosphor: ph),
                    stoneMid: tintCol(208, 192, 162, 1, phosphor: ph),
                    stoneDark: tintCol(162, 148, 124, 1, phosphor: ph),
                    roofLit: tintCol(98, 108, 124, 1, phosphor: ph),
                    roofDark: tintCol(68, 76, 90, 1, phosphor: ph),
                    rows: 2, cols: 4, winColor: winCool)

        // 2. High Street Brick Arcade (Object 34 East Wing: X=1568..1920, Z=1152..1344, Y=0..128)
        addBuilding(x0: 1568, x1: 1920, h: 128, z0: 1152, z1: 1344, peakH: 42,
                    stoneLit: tintCol(204, 120, 96, 1, phosphor: ph),
                    stoneMid: tintCol(174, 98, 78, 1, phosphor: ph),
                    stoneDark: tintCol(136, 74, 58, 1, phosphor: ph),
                    roofLit: tintCol(192, 92, 62, 1, phosphor: ph),
                    roofDark: tintCol(148, 66, 44, 1, phosphor: ph),
                    rows: 1, cols: 3, winColor: winLit)

        // 3. Village Cottages lining High Street & North Avenue
        addBuilding(x0: 1770, x1: 2070, h: 110, z0: 832, z1: 940, peakH: 36,
                    stoneLit: tintCol(244, 236, 218, 1, phosphor: ph),
                    stoneMid: tintCol(216, 206, 186, 1, phosphor: ph),
                    stoneDark: tintCol(174, 165, 148, 1, phosphor: ph),
                    roofLit: tintCol(186, 88, 58, 1, phosphor: ph),
                    roofDark: tintCol(138, 62, 40, 1, phosphor: ph),
                    rows: 1, cols: 2, winColor: winLit)
        addBuilding(x0: 1088, x1: 1218, h: 118, z0: 1175, z1: 1380, peakH: 34,
                    stoneLit: tintCol(228, 212, 184, 1, phosphor: ph),
                    stoneMid: tintCol(198, 182, 156, 1, phosphor: ph),
                    stoneDark: tintCol(156, 142, 120, 1, phosphor: ph),
                    roofLit: tintCol(92, 102, 118, 1, phosphor: ph),
                    roofDark: tintCol(64, 72, 86, 1, phosphor: ph),
                    rows: 1, cols: 2, winColor: winLit)
        addBuilding(x0: 1130, x1: 1340, h: 105, z0: 1450, z1: 1620, peakH: 34,
                    stoneLit: tintCol(208, 126, 98, 1, phosphor: ph),
                    stoneMid: tintCol(178, 104, 80, 1, phosphor: ph),
                    stoneDark: tintCol(138, 78, 60, 1, phosphor: ph),
                    roofLit: tintCol(94, 104, 120, 1, phosphor: ph),
                    roofDark: tintCol(66, 74, 88, 1, phosphor: ph),
                    rows: 1, cols: 2, winColor: winLit)
        addBuilding(x0: 1600, x1: 1850, h: 112, z0: 1400, z1: 1580, peakH: 36,
                    stoneLit: tintCol(240, 232, 212, 1, phosphor: ph),
                    stoneMid: tintCol(212, 202, 182, 1, phosphor: ph),
                    stoneDark: tintCol(168, 158, 140, 1, phosphor: ph),
                    roofLit: tintCol(186, 90, 60, 1, phosphor: ph),
                    roofDark: tintCol(142, 66, 44, 1, phosphor: ph),
                    rows: 1, cols: 2, winColor: winLit)

        // 4. Acornsville Clock Tower (Object 34 landmark: X=1248..1376, Z=1152..1408, Y=0..512 + verdigris spire to 612)
        let dialCol = tintCol(252, 240, 188, 0.95, phosphor: ph)
        let clockDecals: [Int: [(pts: [(Double, Double, Double)], fill: CGColor)]] = [
            0: [([(1282, 412, 1152), (1342, 412, 1152), (1342, 472, 1152), (1282, 472, 1152)], dialCol)],
            1: [([(1342, 412, 1408), (1282, 412, 1408), (1282, 472, 1408), (1342, 472, 1408)], dialCol)],
            2: [([(1376, 412, 1244), (1376, 412, 1316), (1376, 472, 1316), (1376, 472, 1244)], dialCol)],
            3: [([(1248, 412, 1316), (1248, 412, 1244), (1248, 472, 1244), (1248, 472, 1316)], dialCol)],
        ]
        addBoxFaces(into: &faces, flight: f, x0: 1248, x1: 1376, y0: 0, y1: 512, z0: 1152, z1: 1408,
                    southCol: tintCol(214, 196, 166, 1, phosphor: ph),
                    northCol: tintCol(168, 154, 130, 1, phosphor: ph),
                    eastCol: tintCol(240, 224, 194, 1, phosphor: ph),
                    westCol: tintCol(168, 154, 130, 1, phosphor: ph),
                    topCol: tintCol(72, 138, 120, 1, phosphor: ph),
                    stroke: outline, width: max(1.2 * s, 1), decals: clockDecals)
        let spireApex = (1312.0, 616.0, 1280.0)
        for (q, c) in [
            ([(1248.0, 512.0, 1152.0), (1376.0, 512.0, 1152.0), spireApex], tintCol(86, 158, 136, 1, phosphor: ph)),
            ([(1376.0, 512.0, 1152.0), (1376.0, 512.0, 1408.0), spireApex], tintCol(108, 182, 156, 1, phosphor: ph)),
            ([(1376.0, 512.0, 1408.0), (1248.0, 512.0, 1408.0), spireApex], tintCol(68, 128, 110, 1, phosphor: ph)),
            ([(1248.0, 512.0, 1408.0), (1248.0, 512.0, 1152.0), spireApex], tintCol(64, 120, 104, 1, phosphor: ph)),
        ] {
            faces.append(SortedFace(dist2: avgDist2(q, flight: f), pts: q, fill: c, stroke: outline, width: max(1.1 * s, 0.9), decals: []))
        }

        appendSortedFaces(faces, to: ctx, flight: f, mapPt: mapPt)
    }

    // MARK: - Canopy Frame, Reflector Gunsight & Banners

    private static func drawCanopyFrame(_ ctx: CGContext, p: Painter, game: CGRect, s: CGFloat, phosphor ph: Phosphor) {
        let bottomY = game.minY + canopyH * s
        // Machined gunmetal Spitfire windscreen surround + riveted lower sill
        let frameCol = tintCol(46, 52, 64, 0.95, phosphor: ph)
        let hiCol = tintCol(118, 126, 142, 0.85, phosphor: ph)
        p.line(CGPoint(x: game.minX, y: game.minY + 2 * s), CGPoint(x: game.maxX, y: game.minY + 2 * s), 4 * s, frameCol)
        p.line(CGPoint(x: game.minX + 2 * s, y: game.minY), CGPoint(x: game.minX + 2 * s, y: bottomY), 4 * s, frameCol)
        p.line(CGPoint(x: game.maxX - 2 * s, y: game.minY), CGPoint(x: game.maxX - 2 * s, y: bottomY), 4 * s, frameCol)
        p.line(CGPoint(x: game.minX, y: bottomY - 2 * s), CGPoint(x: game.maxX, y: bottomY - 2 * s), 4 * s, frameCol)
        p.line(CGPoint(x: game.minX, y: bottomY - 4 * s), CGPoint(x: game.maxX, y: bottomY - 4 * s), max(1 * s, 1), hiCol)

        for (rx, ry) in [(10.0, 10.0), (1014, 10), (10, 470), (1014, 470), (256, 6), (768, 6), (6, 160), (1018, 160), (6, 320), (1018, 320)] {
            let pt = CGPoint(x: game.minX + CGFloat(rx) * s, y: game.minY + CGFloat(ry) * s)
            p.circleFilled(pt, 3.2 * s, tintCol(28, 32, 40, 1, phosphor: ph))
            p.circleFilled(pt, 2.2 * s, tintCol(168, 176, 190, 1, phosphor: ph))
            p.circleFilled(CGPoint(x: pt.x - 0.5 * s, y: pt.y - 0.5 * s), 0.9 * s, tintCol(235, 240, 248, 1, phosphor: ph))
        }
    }

    private static func drawReflectorGunsight(_ ctx: CGContext, p: Painter, s: CGFloat,
                                              map: (Double, Double) -> CGPoint, phosphor ph: Phosphor) {
        let gx = 512.0, gy = 175.0
        let g = map(gx, gy)
        // Subtle optical combiner glass plate & twin side brackets
        let glassRect = CGRect(x: g.x - 86 * s, y: g.y - 84 * s, width: 172 * s, height: 168 * s)
        p.rectFilled(glassRect, tintCol(180, 225, 255, 0.05, phosphor: ph), radius: 12 * s)
        p.rectStroke(glassRect, max(1 * s, 1), tintCol(140, 185, 220, 0.20, phosphor: ph), radius: 12 * s)

        let amber = tintCol(255, 168, 32, 0.92, phosphor: ph)
        let glowAmber = tintCol(255, 145, 20, 0.24, phosphor: ph)
        let glowW = max(4.2 * s, 2), coreW = max(1.7 * s, 1)
        for r in [32.0, 70.0] {
            p.circleStroke(g, CGFloat(r) * s, glowW, glowAmber)
            p.circleStroke(g, CGFloat(r) * s, coreW, amber)
        }
        for deg in stride(from: 0, to: 360, by: 45) {
            let a = rad(Double(deg))
            p.line(map(gx + 60 * cos(a), gy + 60 * sin(a)), map(gx + 82 * cos(a), gy + 82 * sin(a)), glowW, glowAmber)
            p.line(map(gx + 60 * cos(a), gy + 60 * sin(a)), map(gx + 82 * cos(a), gy + 82 * sin(a)), coreW, amber)
        }
        p.circleFilled(g, 5 * s, glowAmber)
        p.circleFilled(g, 2.5 * s, tintCol(255, 236, 170, 1, phosphor: ph))
    }

    private static func drawCanopyHUD(_ ctx: CGContext, p: Painter, s: CGFloat, flight f: FlightModel, flasher: Int,
                                      map: (Double, Double) -> CGPoint, tint: (RGB) -> CGColor, phosphor ph: Phosphor) {
        let fTitle = 26 * s, fMed = 17 * s, fSm = 13 * s
        let views = ["FORWARD", "LEFT", "RIGHT", "REAR"]

        // Sleek dark translucent top-left view badge
        let viewBox = CGRect(origin: map(14, 12), size: CGSize(width: 132 * s, height: 26 * s))
        p.rectFilled(viewBox, col(12, 16, 24, 0.65), radius: 5 * s)
        p.rectStroke(viewBox, max(1 * s, 1), tintCol(80, 150, 185, 0.45, phosphor: ph), radius: 5 * s)
        p.text(CGPoint(x: viewBox.midX, y: viewBox.midY), .centerCenter, "VIEW: \(views[f.viewDirection])", fSm, tint(Palette.cyan))

        // Top-right landmark navigation aid (bearing & miles to Runway 36, Bridge, Acornsville)
        let navBox = CGRect(origin: map(854, 12), size: CGSize(width: 156 * s, height: 54 * s))
        p.rectFilled(navBox, col(12, 16, 24, 0.68), radius: 5 * s)
        p.rectStroke(navBox, max(1 * s, 1), tintCol(80, 150, 185, 0.45, phosphor: ph), radius: 5 * s)
        func navStr(_ code: String, _ wx: Int, _ wz: Int) -> String {
            let dx = Double(wx - f.xPlane), dz = Double(wz - f.zPlane)
            var deg = Int((atan2(dx, dz) * 180.0 / .pi).rounded()) % 360
            if deg < 0 { deg += 360 }
            let mi = hypot(dx, dz) / (65536.0 / 25.0)
            return String(format: "%@ %03d° %4.1fM", code, deg, mi)
        }
        let navRows: [(String, CGColor)] = [
            (navStr("RWY", WorldData.objectX(1) + 128, WorldData.objectZ(1) + 3072), tintCol(145, 240, 255, 0.96, phosphor: ph)),
            (navStr("BRG", FlightModel.bridgeCenterX, FlightModel.bridgeCenterZ), tintCol(230, 238, 250, 0.95, phosphor: ph)),
            (navStr("TWN", FlightModel.townCenterX, FlightModel.townCenterZ), tintCol(248, 198, 72, 0.96, phosphor: ph)),
        ]
        for (i, (txt, cCol)) in navRows.enumerated() {
            p.text(CGPoint(x: navBox.midX, y: navBox.minY + (11 + Double(i) * 16) * s), .centerCenter, txt, 11.5 * s, cCol)
        }

        // Top-center message banner with clean auto-fit so long controller/status text never overflows or collides
        let bannerStr = f.scoreBanner.isEmpty ? "SPITFIRE MK II  ·  HI-RES COCKPIT" : f.scoreBanner
        let lines = PixelBuffer.wrapLines(bannerStr, maxChars: 44)
        let boxH = CGFloat(max(1, lines.count)) * 22 * s + 8 * s
        let boxW: CGFloat = min(680 * s, max(360 * s, CGFloat(lines.map(\.count).max() ?? 20) * 11.2 * s + 34 * s))
        let bPt = map(512, 12)
        let bRect = CGRect(x: bPt.x - boxW * 0.5, y: bPt.y, width: boxW, height: boxH)
        p.rectFilled(bRect, col(12, 16, 24, 0.68), radius: 6 * s)
        p.rectStroke(bRect, max(1 * s, 1), tintCol(145, 165, 195, 0.38, phosphor: ph), radius: 6 * s)
        for (i, line) in lines.enumerated() {
            let cy = bRect.minY + 15 * s + CGFloat(i) * 20 * s
            p.text(CGPoint(x: bRect.midX, y: cy), .centerCenter, line, f.scoreBanner.isEmpty ? fSm : fMed,
                   f.scoreBanner.isEmpty ? tintCol(220, 232, 245, 0.92, phosphor: ph) : tint(Palette.white))
        }

        // Critical Stall & High-G pills
        if f.stalling && ((flasher / 10) % 2 == 0 || true) {
            let sr = CGRect(x: bPt.x - 74 * s, y: bRect.maxY + 10 * s, width: 148 * s, height: 32 * s)
            p.rectFilled(sr, tintCol(175, 20, 20, 0.85, phosphor: ph), radius: 6 * s)
            p.rectStroke(sr, max(1.5 * s, 1), tintCol(255, 95, 95, 1, phosphor: ph), radius: 6 * s)
            p.text(CGPoint(x: sr.midX, y: sr.midY), .centerCenter, "STALL", fTitle, tintCol(255, 235, 235, 1, phosphor: ph))
        }
        if f.gForceHigh {
            let gy = bRect.maxY + (f.stalling ? 48 * s : 10 * s)
            let gr = CGRect(x: bPt.x - 68 * s, y: gy, width: 136 * s, height: 26 * s)
            p.rectFilled(gr, tintCol(140, 82, 8, 0.82, phosphor: ph), radius: 5 * s)
            p.rectStroke(gr, max(1 * s, 1), tint(Palette.amber), radius: 5 * s)
            p.text(CGPoint(x: gr.midX, y: gr.midY), .centerCenter, "HIGH G", fMed, tint(Palette.yellow))
        }
    }

    // MARK: - Cached 2x Retina Photorealistic Spitfire Fascia

    private static func renderStaticDashboardFascia() -> CGImage? {
        let W = 2048, H = 576
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                                  space: rgbSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(H))
        ctx.scaleBy(x: 2.0, y: -2.0) // Logical coordinates: (0..1024) x (0..288) relative to y0=480

        // 1. Brushed anodized gunmetal aluminum base panel
        gradient(ctx, from: CGPoint(x: 0, y: 0), to: CGPoint(x: 1024, y: 288), stops: [
            (0.00, col(54, 58, 68)),
            (0.45, col(40, 44, 52)),
            (1.00, col(26, 29, 36)),
        ])

        // Fine deterministic brushed-metal grain lines
        for row in stride(from: 18.0, to: 286.0, by: 2.0) {
            let h = (Int(row * 13) % 7) - 3
            let bright = h >= 0
            ctx.setFillColor(bright ? col(255, 255, 255, 0.018) : col(0, 0, 0, 0.025))
            ctx.fill(CGRect(x: 0, y: row, width: 1024, height: 1))
        }

        // Panel bay seam grooves (left quadrant | Six-Pack | flight bay | radar bay)
        for sx in [90.0, 524.0, 690.0] {
            ctx.setFillColor(col(12, 14, 18, 0.85))
            ctx.fill(CGRect(x: sx, y: 14, width: 2, height: 274))
            ctx.setFillColor(col(95, 102, 118, 0.45))
            ctx.fill(CGRect(x: sx + 2, y: 14, width: 1, height: 274))
        }

        // 2. Padded dark leather glare-shield coaming along top sill (y = 0..15)
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: 0, width: 1024, height: 15))
        gradient(ctx, from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0, y: 15), stops: [
            (0.00, col(52, 54, 62)),
            (0.35, col(32, 34, 40)),
            (1.00, col(16, 17, 21)),
        ])
        ctx.restoreGState()
        ctx.setFillColor(col(130, 138, 154, 0.55))
        ctx.fill(CGRect(x: 0, y: 1.5, width: 1024, height: 1))
        // Stitched leather highlight ticks & deep soft overhang shadow
        ctx.setFillColor(col(110, 96, 80, 0.42))
        for x in stride(from: 10.0, to: 1018.0, by: 14.0) {
            ctx.fill(CGRect(x: x, y: 10.5, width: 6, height: 1.2))
        }
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: 15, width: 1024, height: 20))
        gradient(ctx, from: CGPoint(x: 0, y: 15), to: CGPoint(x: 0, y: 34), stops: [
            (0.0, col(0, 0, 0, 0.68)),
            (1.0, col(0, 0, 0, 0.00)),
        ])
        ctx.restoreGState()

        // 3. Raised RAF Blind-Flying Six-Pack crinkle-black sub-panel (x = 98..516, y = 18..278)
        let sixRect = CGRect(x: 98, y: 18, width: 418, height: 260)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 2, height: -4), blur: 10, color: col(0, 0, 0, 0.78))
        ctx.addPath(CGPath(roundedRect: sixRect, cornerWidth: 10, cornerHeight: 10, transform: nil))
        ctx.setFillColor(col(26, 28, 34))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: sixRect, cornerWidth: 10, cornerHeight: 10, transform: nil))
        ctx.clip()
        gradient(ctx, from: CGPoint(x: sixRect.minX, y: sixRect.minY), to: CGPoint(x: sixRect.maxX, y: sixRect.maxY), stops: [
            (0.00, col(36, 38, 46)),
            (0.50, col(24, 26, 32)),
            (1.00, col(17, 19, 24)),
        ])
        // Fine crinkle matte stipple on RAF plate
        for py in stride(from: 20.0, to: 276.0, by: 3.0) {
            ctx.setFillColor(((Int(py) & 1) == 0) ? col(255, 255, 255, 0.015) : col(0, 0, 0, 0.02))
            ctx.fill(CGRect(x: 98, y: py, width: 418, height: 1.5))
        }
        ctx.restoreGState()

        ctx.setStrokeColor(col(84, 92, 108, 0.75))
        ctx.setLineWidth(1.5)
        ctx.addPath(CGPath(roundedRect: sixRect.insetBy(dx: 0.75, dy: 0.75), cornerWidth: 9.5, cornerHeight: 9.5, transform: nil))
        ctx.strokePath()

        // Anti-vibration panel mount bolts + engraved Spitfire placard
        for (mx, my) in [(110.0, 30.0), (504.0, 30.0), (110.0, 266.0), (504.0, 266.0)] {
            drawScrew(ctx, CGPoint(x: mx, y: my), r: 5.5, angle: 0.6)
        }
        drawLabelText(ctx, "SPITFIRE MK II  ·  MERLIN XII", at: CGPoint(x: 307, y: 143), size: 8.5, color: col(165, 175, 192, 0.85))

        // Static Six-Pack Instrument Bezels, Recessed Faces, Ticks & Corner Mounting Screws
        let dialCenters: [(CGFloat, CGFloat)] = [
            (168, 78), (168, 208),
            (307, 78), (307, 208),
            (446, 78), (446, 208),
        ]
        for (cx, cy) in dialCenters {
            drawMachinedBezel(ctx, center: CGPoint(x: cx, y: cy), radius: 54, withCornerScrews: true)
        }
        drawASIFaceStatic(ctx, c: CGPoint(x: 168, y: 78), r: 54)
        drawAltFaceStatic(ctx, c: CGPoint(x: 168, y: 208), r: 54)
        drawHorizonStaticFrame(ctx, c: CGPoint(x: 307, y: 78), r: 54)
        drawCompassStaticFrame(ctx, c: CGPoint(x: 307, y: 208), r: 54)
        drawVSIFaceStatic(ctx, c: CGPoint(x: 446, y: 78), r: 54)
        drawTurnSlipFaceStatic(ctx, c: CGPoint(x: 446, y: 208), r: 54)

        // Left Bay Static Throttle Quadrant Plate
        let thrPlate = CGRect(x: 12, y: 22, width: 68, height: 252)
        drawRecessedBay(ctx, rect: thrPlate, radius: 7)
        drawLabelText(ctx, "THROTTLE", at: CGPoint(x: 46, y: 31), size: 8.5, color: col(175, 185, 200))
        for (idx, lbl) in [(0, "IDLE"), (1, "25"), (2, "50"), (3, "75"), (4, "WEP")] {
            let ty = 232.0 - Double(idx) * 46.0
            ctx.setFillColor(col(150, 160, 176, 0.7))
            ctx.fill(CGRect(x: 20, y: ty - 0.5, width: 10, height: 1.2))
            drawLabelText(ctx, lbl, at: CGPoint(x: 68, y: ty), size: 7.5, color: idx == 4 ? col(255, 150, 75) : col(160, 170, 186))
        }

        // Mid-Right Bay: Recessed Controls CRT & Engine/Fuel Gauges
        let ctlPlate = CGRect(x: 536, y: 22, width: 142, height: 148)
        drawRecessedBay(ctx, rect: ctlPlate, radius: 7)
        drawScrew(ctx, CGPoint(x: 544, y: 30), r: 3.5, angle: 0.3)
        drawScrew(ctx, CGPoint(x: 670, y: 30), r: 3.5, angle: 1.2)
        drawScrew(ctx, CGPoint(x: 544, y: 162), r: 3.5, angle: 2.1)
        drawScrew(ctx, CGPoint(x: 670, y: 162), r: 3.5, angle: 0.9)
        drawLabelText(ctx, "CONTROLS", at: CGPoint(x: 607, y: 160), size: 8.5, color: col(130, 210, 225))

        drawRecessedBay(ctx, rect: CGRect(x: 536, y: 178, width: 142, height: 42), radius: 5)
        drawLabelText(ctx, "MERLIN XII RPM", at: CGPoint(x: 607, y: 187), size: 8.0, color: col(170, 180, 198))

        drawRecessedBay(ctx, rect: CGRect(x: 536, y: 228, width: 142, height: 46), radius: 5)
        drawLabelText(ctx, "FUEL TANK", at: CGPoint(x: 607, y: 237), size: 8.0, color: col(170, 180, 198))

        // Far-Right Tactical Bay: Circular Radar Hood & 4 Switch Bezels
        let radarCenter = CGPoint(x: 856, y: 112)
        drawMachinedBezel(ctx, center: radarCenter, radius: 84, withCornerScrews: true)
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: radarCenter.x - 84, y: radarCenter.y - 84, width: 168, height: 168))
        ctx.clip()
        radial(ctx, center: radarCenter, r0: 4, r1: 84, stops: [
            (0.0, col(12, 42, 24)),
            (0.75, col(7, 24, 14)),
            (1.0, col(3, 10, 6)),
        ])
        ctx.restoreGState()
        // Engraved static phosphor radar grid
        ctx.setStrokeColor(col(45, 165, 85, 0.35))
        ctx.setLineWidth(1)
        for rr in [28.0, 56.0, 82.0] {
            ctx.strokeEllipse(in: CGRect(x: radarCenter.x - rr, y: radarCenter.y - rr, width: 2 * rr, height: 2 * rr))
        }
        ctx.move(to: CGPoint(x: radarCenter.x - 82, y: radarCenter.y)); ctx.addLine(to: CGPoint(x: radarCenter.x + 82, y: radarCenter.y)); ctx.strokePath()
        ctx.move(to: CGPoint(x: radarCenter.x, y: radarCenter.y - 82)); ctx.addLine(to: CGPoint(x: radarCenter.x, y: radarCenter.y + 82)); ctx.strokePath()
        drawLabelText(ctx, "TACTICAL RADAR  ·  HDG UP", at: CGPoint(x: 856, y: 210), size: 8.5, color: col(90, 225, 120))

        // Outer corner panel rivets on main cockpit
        for (rx, ry) in [(8.0, 22.0), (1016.0, 22.0), (8.0, 280.0), (1016.0, 280.0)] {
            drawScrew(ctx, CGPoint(x: rx, y: ry), r: 4.5, angle: 0.8)
        }

        return ctx.makeImage()
    }

    private static func drawScrew(_ ctx: CGContext, _ c: CGPoint, r: CGFloat, angle: CGFloat) {
        ctx.setFillColor(col(10, 12, 16, 0.9))
        ctx.fillEllipse(in: CGRect(x: c.x - r - 0.6, y: c.y - r - 0.6, width: 2 * (r + 0.6), height: 2 * (r + 0.6)))
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        ctx.clip()
        gradient(ctx, from: CGPoint(x: c.x - r, y: c.y - r), to: CGPoint(x: c.x + r, y: c.y + r), stops: [
            (0, col(185, 192, 206)),
            (0.5, col(110, 118, 132)),
            (1, col(55, 60, 70)),
        ])
        ctx.fill(CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        ctx.setStrokeColor(col(20, 22, 28, 0.9))
        ctx.setLineWidth(max(1.2, r * 0.28))
        let dx = cos(angle) * r * 0.72, dy = sin(angle) * r * 0.72
        ctx.move(to: CGPoint(x: c.x - dx, y: c.y - dy))
        ctx.addLine(to: CGPoint(x: c.x + dx, y: c.y + dy))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func drawMachinedBezel(_ ctx: CGContext, center c: CGPoint, radius r: CGFloat, withCornerScrews: Bool) {
        if withCornerScrews {
            let off = r * 0.88
            for (dx, dy, ang) in [(-off, -off, 0.4), (off, -off, 1.3), (-off, off, 2.0), (off, off, 0.8)] {
                drawScrew(ctx, CGPoint(x: c.x + dx, y: c.y + dy), r: 3.4, angle: CGFloat(ang))
            }
        }
        // Outer cast shadow
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 1.5, height: -2.5), blur: 6, color: col(0, 0, 0, 0.85))
        ctx.setFillColor(col(40, 44, 54))
        ctx.fillEllipse(in: CGRect(x: c.x - r - 6, y: c.y - r - 6, width: 2 * (r + 6), height: 2 * (r + 6)))
        ctx.restoreGState()

        // Outer metallic bevel ring
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: c.x - r - 6, y: c.y - r - 6, width: 2 * (r + 6), height: 2 * (r + 6)))
        ctx.clip()
        gradient(ctx, from: CGPoint(x: c.x - r, y: c.y - r), to: CGPoint(x: c.x + r, y: c.y + r), stops: [
            (0.0, col(120, 128, 144)),
            (0.35, col(58, 63, 75)),
            (0.75, col(30, 34, 42)),
            (1.0, col(75, 82, 96)),
        ])
        ctx.restoreGState()

        // Inner recessed shadow lip
        ctx.setStrokeColor(col(10, 11, 15))
        ctx.setLineWidth(3.5)
        ctx.strokeEllipse(in: CGRect(x: c.x - r - 1.5, y: c.y - r - 1.5, width: 2 * (r + 1.5), height: 2 * (r + 1.5)))

        // Matte charcoal instrument face
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        ctx.clip()
        radial(ctx, center: CGPoint(x: c.x, y: c.y - r * 0.2), r0: 4, r1: r, stops: [
            (0.0, col(24, 27, 34)),
            (0.85, col(14, 16, 20)),
            (1.0, col(6, 7, 10)),
        ])
        ctx.restoreGState()
    }

    private static func drawRecessedBay(_ ctx: CGContext, rect r: CGRect, radius: CGFloat) {
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.clip()
        gradient(ctx, from: CGPoint(x: r.minX, y: r.minY), to: CGPoint(x: r.minX, y: r.maxY), stops: [
            (0, col(11, 13, 18)),
            (0.15, col(15, 18, 24)),
            (1, col(19, 22, 30)),
        ])
        ctx.restoreGState()
        ctx.setStrokeColor(col(10, 12, 16))
        ctx.setLineWidth(1.5)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.strokePath()
        ctx.setStrokeColor(col(100, 108, 124, 0.35))
        ctx.setLineWidth(1)
        ctx.addPath(CGPath(roundedRect: r.insetBy(dx: -0.75, dy: -0.75), cornerWidth: radius + 0.5, cornerHeight: radius + 0.5, transform: nil))
        ctx.strokePath()
    }

    private static func drawLabelText(_ ctx: CGContext, _ s: String, at p: CGPoint, size: CGFloat, color c: CGColor) {
        let f = Painter.mono(size)
        let str = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: NSColor(cgColor: c) ?? .white])
        let sz = str.size()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        str.draw(at: CGPoint(x: p.x - sz.width * 0.5, y: p.y - sz.height * 0.5))
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func onDial(_ c: CGPoint, _ r: CGFloat, _ ang: Double) -> CGPoint {
        CGPoint(x: c.x + r * CGFloat(cos(ang)), y: c.y - r * CGFloat(sin(ang)))
    }

    private static func drawASIFaceStatic(_ ctx: CGContext, c: CGPoint, r: CGFloat) {
        // Color-coded aviation speed arcs (white flap range, green cruise, amber caution, red Vne)
        let arcR = r - 3.5
        func arc(_ sSpd: Double, _ eSpd: Double, _ color: CGColor, w: CGFloat = 3.2) {
            // Note: in CGContext flipped coords, standard CG angle has +Y down! Map math `ang` via `-ang`!
            let a0 = -rad(225 - sSpd / 400 * 270)
            let a1 = -rad(225 - eSpd / 400 * 270)
            ctx.setStrokeColor(color)
            ctx.setLineWidth(w)
            ctx.addArc(center: c, radius: arcR, startAngle: CGFloat(a0), endAngle: CGFloat(a1), clockwise: false)
            ctx.strokePath()
        }
        arc(40, 120, col(225, 232, 240, 0.85))
        arc(80, 260, col(42, 198, 86, 0.85))
        arc(260, 340, col(245, 185, 32, 0.90))
        arc(340, 400, col(232, 46, 42, 0.95), w: 4.0)

        for spd in stride(from: 0, through: 400, by: 20) {
            let ang = rad(225 - Double(spd) / 400 * 270)
            let major = (spd % 40) == 0
            ctx.setStrokeColor(major ? col(245, 248, 250) : col(155, 165, 180))
            ctx.setLineWidth(major ? 1.6 : 1.0)
            ctx.move(to: onDial(c, r - (major ? 11 : 7), ang))
            ctx.addLine(to: onDial(c, r - 3, ang))
            ctx.strokePath()
            if spd > 0 && (spd % 80) == 0 {
                drawLabelText(ctx, "\(spd)", at: onDial(c, r - 20, ang), size: 8.5, color: col(236, 242, 248))
            }
        }
        drawLabelText(ctx, "AIRSPEED", at: CGPoint(x: c.x, y: c.y - 16), size: 7.5, color: col(140, 215, 235))
        drawLabelText(ctx, "MPH", at: CGPoint(x: c.x, y: c.y + 18), size: 7.5, color: col(175, 185, 200))
    }

    private static func drawAltFaceStatic(_ ctx: CGContext, c: CGPoint, r: CGFloat) {
        for tick in 0..<50 {
            let ang = rad(90 - Double(tick) * 7.2)
            let major = (tick % 5) == 0
            ctx.setStrokeColor(major ? col(245, 248, 250) : col(145, 155, 170))
            ctx.setLineWidth(major ? 1.6 : 0.9)
            ctx.move(to: onDial(c, r - (major ? 10 : 6), ang))
            ctx.addLine(to: onDial(c, r - 2.5, ang))
            ctx.strokePath()
            if major {
                drawLabelText(ctx, "\(tick / 5)", at: onDial(c, r - 18, ang), size: 9.5, color: col(240, 245, 250))
            }
        }
        // Kollsman baro window
        let baro = CGRect(x: c.x + 11, y: c.y - 6, width: 28, height: 12)
        ctx.setFillColor(col(8, 10, 14))
        ctx.fill(baro)
        ctx.setStrokeColor(col(90, 98, 115))
        ctx.setLineWidth(0.8)
        ctx.stroke(baro)
        drawLabelText(ctx, "29.9", at: CGPoint(x: baro.midX, y: baro.midY), size: 7.0, color: col(210, 220, 230))
        drawLabelText(ctx, "ALT  100FT", at: CGPoint(x: c.x, y: c.y - 17), size: 7.2, color: col(140, 215, 235))
    }

    private static func drawHorizonStaticFrame(_ ctx: CGContext, c: CGPoint, r: CGFloat) {
        // Upper white bank index arc (0, ±15, ±30, ±60 deg)
        for deg in [-60.0, -30, -15, 0, 15, 30, 60] {
            let ang = rad(90 - deg)
            let len: CGFloat = deg == 0 ? 7 : 5
            ctx.setStrokeColor(deg == 0 ? col(255, 215, 60) : col(235, 240, 248))
            ctx.setLineWidth(deg == 0 ? 2.0 : 1.2)
            ctx.move(to: onDial(c, r - len, ang))
            ctx.addLine(to: onDial(c, r - 1.5, ang))
            ctx.strokePath()
        }
    }

    private static func drawCompassStaticFrame(_ ctx: CGContext, c: CGPoint, r: CGFloat) {
        drawLabelText(ctx, "COMPASS", at: CGPoint(x: c.x, y: c.y + 20), size: 6.8, color: col(140, 210, 230, 0.85))
    }

    private static func drawVSIFaceStatic(_ ctx: CGContext, c: CGPoint, r: CGFloat) {
        for tick in -6...6 {
            let ang = rad(180 - Double(tick) * 23)
            let major = (tick % 2) == 0
            ctx.setStrokeColor(major ? col(245, 248, 250) : col(145, 155, 170))
            ctx.setLineWidth(major ? 1.5 : 0.9)
            ctx.move(to: onDial(c, r - (major ? 10 : 6), ang))
            ctx.addLine(to: onDial(c, r - 2.5, ang))
            ctx.strokePath()
        }
        drawLabelText(ctx, "0", at: onDial(c, r - 18, rad(180)), size: 9, color: col(245, 245, 250))
        drawLabelText(ctx, "1", at: onDial(c, r - 18, rad(134)), size: 8.5, color: col(230, 238, 245))
        drawLabelText(ctx, "2", at: onDial(c, r - 18, rad(88)), size: 8.5, color: col(230, 238, 245))
        drawLabelText(ctx, "1", at: onDial(c, r - 18, rad(226)), size: 8.5, color: col(230, 238, 245))
        drawLabelText(ctx, "2", at: onDial(c, r - 18, rad(272)), size: 8.5, color: col(230, 238, 245))
        drawLabelText(ctx, "VSI", at: CGPoint(x: c.x + 15, y: c.y - 6), size: 8.5, color: col(140, 215, 235))
        drawLabelText(ctx, "UP", at: CGPoint(x: c.x + 15, y: c.y - 18), size: 7.0, color: col(110, 225, 145))
        drawLabelText(ctx, "DN", at: CGPoint(x: c.x + 15, y: c.y + 8), size: 7.0, color: col(245, 175, 85))
    }

    private static func drawTurnSlipFaceStatic(_ ctx: CGContext, c: CGPoint, r: CGFloat) {
        for xOff: CGFloat in [-20, 0, 20] {
            ctx.setStrokeColor(col(230, 236, 245))
            ctx.setLineWidth(1.8)
            ctx.move(to: CGPoint(x: c.x + xOff, y: c.y - 44))
            ctx.addLine(to: CGPoint(x: c.x + xOff, y: c.y - 35))
            ctx.strokePath()
        }
        drawLabelText(ctx, "L", at: CGPoint(x: c.x - 32, y: c.y - 24), size: 10, color: col(240, 245, 250))
        drawLabelText(ctx, "R", at: CGPoint(x: c.x + 32, y: c.y - 24), size: 10, color: col(240, 245, 250))
        drawLabelText(ctx, "TURN & SLIP", at: CGPoint(x: c.x, y: c.y + 6), size: 7.0, color: col(140, 215, 235))
    }

    // MARK: - Live Cockpit Bays & Gauges

    private static func drawThrottleLever(_ ctx: CGContext, p: Painter, s: CGFloat, y0: Double, flight f: FlightModel,
                                          map: (Double, Double) -> CGPoint, phosphor ph: Phosphor) {
        let slotTop = map(32, y0 + 44), slotBot = map(44, y0 + 236)
        let slotRect = rect(slotTop, slotBot)
        p.rectFilled(slotRect, col(6, 8, 11), radius: 3 * s)
        p.rectStroke(slotRect, max(1 * s, 1), col(78, 86, 102), radius: 3 * s)

        let thrFrac = CGFloat(min(max(Double(f.throttle) / 1280.0, 0), 1))
        let fillH = thrFrac * (slotRect.height - 4 * s)
        if fillH > 0 {
            let glowCol = thrFrac > 0.78 ? tintCol(52, 232, 95, 0.9, phosphor: ph) : tintCol(255, 180, 42, 0.9, phosphor: ph)
            p.rectFilled(CGRect(x: slotRect.minX + 2.5 * s, y: slotRect.maxY - 2 * s - fillH,
                                width: slotRect.width - 5 * s, height: fillH), glowCol, radius: 1.5 * s)
        }

        // Physical 3D lever arm + knurled horizontal grip cylinder
        let handleY = slotRect.maxY - 6 * s - thrFrac * (slotRect.height - 12 * s)
        let handleCx = slotRect.midX
        let knob = CGRect(x: handleCx - 16 * s, y: handleY - 7 * s, width: 32 * s, height: 14 * s)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 2 * s, height: -4 * s), blur: 5 * s, color: col(0, 0, 0, 0.85))
        ctx.addPath(CGPath(roundedRect: knob, cornerWidth: 4 * s, cornerHeight: 4 * s, transform: nil))
        ctx.setFillColor(col(48, 52, 62))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: knob, cornerWidth: 4 * s, cornerHeight: 4 * s, transform: nil))
        ctx.clip()
        gradient(ctx, from: CGPoint(x: knob.minX, y: knob.minY), to: CGPoint(x: knob.minX, y: knob.maxY), stops: [
            (0.0, col(145, 152, 168)),
            (0.28, col(78, 82, 94)),
            (0.85, col(24, 26, 32)),
            (1.0, col(55, 60, 72)),
        ])
        // Red center grip band
        ctx.setFillColor(tintCol(205, 42, 42, 0.95, phosphor: ph))
        ctx.fill(CGRect(x: knob.midX - 6 * s, y: knob.minY, width: 12 * s, height: knob.height))
        ctx.restoreGState()

        let pct = Int((thrFrac * 100).rounded())
        p.text(map(46, y0 + 258), .centerCenter, "\(pct)%", 11 * s,
               f.engineStatus == 1 ? tintCol(110, 235, 145, 1, phosphor: ph) : col(155, 165, 180))
    }

    private static func drawSixPackInstruments(_ ctx: CGContext, p: Painter, s: CGFloat, y0: Double, flight f: FlightModel,
                                                 pitch: Int, roll: Double, flasher: Int,
                                                 map: (Double, Double) -> CGPoint, phosphor ph: Phosphor) {
        let dialR = 54 * s
        let yellow = tintCol(252, 236, 48, 1, phosphor: ph)
        let red = tintCol(245, 56, 52, 1, phosphor: ph)
        let cyan = tintCol(72, 225, 240, 1, phosphor: ph)
        let white = tintCol(245, 248, 252, 1, phosphor: ph)

        // 1. ASI
        let asiC = map(168, y0 + 78)
        let spdFrac = min(Projection.airspeed(f) / 400, 1)
        drawNeedle(ctx, center: asiC, ang: rad(225 - spdFrac * 270), length: 42 * s, tail: 10 * s, width: 2.3 * s,
                   color: white, tipColor: yellow, s: s)

        // 2. ALT
        let altC = map(168, y0 + 208)
        let altFeet = max(f.yPlane / 4, 0)
        p.text(CGPoint(x: altC.x, y: altC.y + 18 * s), .centerCenter, "\(altFeet) FT", 8.5 * s, tintCol(195, 228, 242, 0.9, phosphor: ph))
        drawNeedle(ctx, center: altC, ang: rad(90 - Double(altFeet % 10000) * 360 / 10000), length: 28 * s, tail: 8 * s, width: 3.6 * s,
                   color: tintCol(185, 195, 210, 1, phosphor: ph), tipColor: nil, s: s)
        drawNeedle(ctx, center: altC, ang: rad(90 - Double(altFeet % 1000) * 360 / 1000), length: 43 * s, tail: 11 * s, width: 2.0 * s,
                   color: white, tipColor: tintCol(255, 180, 40, 1, phosphor: ph), s: s)

        // 3. Artificial Horizon (Real Sky/Earth Attitude Sphere)
        let ahC = map(307, y0 + 78)
        let sphereR = 45 * s
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: ahC.x - sphereR, y: ahC.y - sphereR, width: 2 * sphereR, height: 2 * sphereR))
        ctx.clip()

        ctx.saveGState()
        ctx.translateBy(x: ahC.x, y: ahC.y)
        ctx.rotate(by: CGFloat(-roll))
        let pitchPx = CGFloat(Double(pitch) / 32768.0 * 115.0) * s

        // Sky & Earth halves moving with pitch & roll
        ctx.saveGState()
        ctx.clip(to: CGRect(x: -80 * s, y: pitchPx - 140 * s, width: 160 * s, height: 140 * s))
        gradient(ctx, from: CGPoint(x: 0, y: pitchPx - 90 * s), to: CGPoint(x: 0, y: pitchPx), stops: [
            (0.0, tintCol(24, 78, 168, 1, phosphor: ph)),
            (1.0, tintCol(115, 180, 238, 1, phosphor: ph)),
        ])
        ctx.restoreGState()

        ctx.saveGState()
        ctx.clip(to: CGRect(x: -80 * s, y: pitchPx, width: 160 * s, height: 140 * s))
        gradient(ctx, from: CGPoint(x: 0, y: pitchPx), to: CGPoint(x: 0, y: pitchPx + 85 * s), stops: [
            (0.0, tintCol(138, 88, 42, 1, phosphor: ph)),
            (1.0, tintCol(66, 40, 18, 1, phosphor: ph)),
        ])
        ctx.restoreGState()

        // Horizon line & calibrated ±10/±20° pitch ladder
        ctx.setStrokeColor(white)
        ctx.setLineWidth(max(1.8 * s, 1))
        ctx.move(to: CGPoint(x: -70 * s, y: pitchPx)); ctx.addLine(to: CGPoint(x: 70 * s, y: pitchPx)); ctx.strokePath()
        ctx.setLineWidth(max(1.1 * s, 1))
        for (pOff, halfW) in [(-14.0, 12.0), (-28.0, 20.0), (14.0, 12.0), (28.0, 20.0)] {
            let py = pitchPx + CGFloat(pOff) * s
            ctx.move(to: CGPoint(x: -CGFloat(halfW) * s, y: py)); ctx.addLine(to: CGPoint(x: CGFloat(halfW) * s, y: py)); ctx.strokePath()
        }
        // Rotating yellow bank triangle at top edge
        ctx.setFillColor(yellow)
        ctx.move(to: CGPoint(x: 0, y: -sphereR + 2 * s))
        ctx.addLine(to: CGPoint(x: -4 * s, y: -sphereR + 9 * s))
        ctx.addLine(to: CGPoint(x: 4 * s, y: -sphereR + 9 * s))
        ctx.closePath(); ctx.fillPath()
        ctx.restoreGState()

        // Inner aperture ring shadow
        ctx.setStrokeColor(col(8, 10, 14, 0.85))
        ctx.setLineWidth(3 * s)
        ctx.strokeEllipse(in: CGRect(x: ahC.x - sphereR, y: ahC.y - sphereR, width: 2 * sphereR, height: 2 * sphereR))
        ctx.restoreGState()

        // Fixed Spitfire golden-yellow gull-wing airplane symbol
        ctx.setStrokeColor(yellow)
        ctx.setLineWidth(max(2.4 * s, 1.5))
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: ahC.x - 24 * s, y: ahC.y)); ctx.addLine(to: CGPoint(x: ahC.x - 8 * s, y: ahC.y))
        ctx.addLine(to: CGPoint(x: ahC.x - 4 * s, y: ahC.y + 4 * s)); ctx.strokePath()
        ctx.move(to: CGPoint(x: ahC.x + 24 * s, y: ahC.y)); ctx.addLine(to: CGPoint(x: ahC.x + 8 * s, y: ahC.y))
        ctx.addLine(to: CGPoint(x: ahC.x + 4 * s, y: ahC.y + 4 * s)); ctx.strokePath()
        p.circleFilled(ahC, 3 * s, yellow)

        // Steep bank warning flag
        let signedRoll = f.zPlaneAngle > 32768 ? f.zPlaneAngle - 65536 : f.zPlaneAngle
        if abs(signedRoll) > 10922 && (flasher % 16) < 10 {
            p.rectFilled(CGRect(x: ahC.x - 18 * s, y: ahC.y - 34 * s, width: 36 * s, height: 10 * s), red, radius: 2 * s)
            p.text(CGPoint(x: ahC.x, y: ahC.y - 29 * s), .centerCenter, "BANK", 7 * s, white)
        }

        // 4. Rotating Compass Card
        let compC = map(307, y0 + 208)
        let hdgRad = Double(f.yPlaneAngle) * 2.0 * Double.pi / 65536.0
        ctx.saveGState()
        ctx.translateBy(x: compC.x, y: compC.y)
        ctx.rotate(by: CGFloat(-hdgRad))
        for deg in stride(from: 0, to: 360, by: 15) {
            let a = rad(90 - Double(deg))
            let major = (deg % 30) == 0
            ctx.setStrokeColor(major ? white : col(150, 160, 178))
            ctx.setLineWidth(major ? 1.5 * s : 0.9 * s)
            let p0 = CGPoint(x: (dialR - (major ? 10 : 6) * s) * CGFloat(cos(a)),
                             y: -(dialR - (major ? 10 : 6) * s) * CGFloat(sin(a)))
            let p1 = CGPoint(x: (dialR - 3 * s) * CGFloat(cos(a)), y: -(dialR - 3 * s) * CGFloat(sin(a)))
            ctx.move(to: p0); ctx.addLine(to: p1); ctx.strokePath()
        }
        for (deg, lbl, cCol) in [(0.0, "N", red), (90, "E", yellow), (180, "S", white), (270, "W", yellow)] {
            let a = rad(90 - deg)
            let pt = CGPoint(x: (dialR - 18 * s) * CGFloat(cos(a)), y: -(dialR - 18 * s) * CGFloat(sin(a)))
            p.text(pt, .centerCenter, lbl, 11 * s, cCol)
        }
        ctx.restoreGState()
        // Fixed lubber triangle at 12 o'clock + center Spitfire silhouette
        ctx.setFillColor(tintCol(255, 160, 32, 1, phosphor: ph))
        ctx.move(to: CGPoint(x: compC.x, y: compC.y - dialR + 10 * s))
        ctx.addLine(to: CGPoint(x: compC.x - 4 * s, y: compC.y - dialR + 2 * s))
        ctx.addLine(to: CGPoint(x: compC.x + 4 * s, y: compC.y - dialR + 2 * s))
        ctx.closePath(); ctx.fillPath()
        ctx.setStrokeColor(col(210, 220, 232, 0.75))
        ctx.setLineWidth(max(1.5 * s, 1))
        ctx.move(to: CGPoint(x: compC.x, y: compC.y - 12 * s)); ctx.addLine(to: CGPoint(x: compC.x, y: compC.y + 10 * s))
        ctx.move(to: CGPoint(x: compC.x - 13 * s, y: compC.y - 2 * s)); ctx.addLine(to: CGPoint(x: compC.x + 13 * s, y: compC.y - 2 * s))
        ctx.move(to: CGPoint(x: compC.x - 5 * s, y: compC.y + 8 * s)); ctx.addLine(to: CGPoint(x: compC.x + 5 * s, y: compC.y + 8 * s))
        ctx.strokePath()

        // 5. VSI
        let vsiC = map(446, y0 + 78)
        let vsi = min(max(f.yVelocity * 4, -2000), 2000)
        drawNeedle(ctx, center: vsiC, ang: rad(180 - Double(vsi) / 2000 * 138), length: 43 * s, tail: 10 * s, width: 2.2 * s,
                   color: white, tipColor: cyan, s: s)

        // 6. Turn & Slip Coordinator
        let tsC = map(446, y0 + 208)
        let turnDef = CGFloat(min(max(Double(f.yTurn) / 32, -30), 30)) * s
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 1, height: -2), blur: 3, color: col(0, 0, 0, 0.75))
        p.line(CGPoint(x: tsC.x, y: tsC.y + 4 * s), CGPoint(x: tsC.x + turnDef, y: tsC.y - 38 * s), 3.0 * s, white)
        ctx.restoreGState()
        p.circleFilled(CGPoint(x: tsC.x, y: tsC.y + 4 * s), 4 * s, col(70, 76, 88))
        // Tinted liquid slip tube + twin center wires + 3D shaded ball
        let tube = CGRect(x: tsC.x - 30 * s, y: tsC.y + 18 * s, width: 60 * s, height: 14 * s)
        p.rectFilled(tube, tintCol(210, 232, 224, 0.22, phosphor: ph), radius: 7 * s)
        p.rectStroke(tube, max(1 * s, 1), col(135, 148, 162, 0.75), radius: 7 * s)
        let slipDef = CGFloat(min(max(Double(f.xVelocityP) / 14, -23), 23)) * s
        let ballC = CGPoint(x: tsC.x + slipDef, y: tube.midY)
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: ballC.x - 5.5 * s, y: ballC.y - 5.5 * s, width: 11 * s, height: 11 * s))
        ctx.clip()
        radial(ctx, center: CGPoint(x: ballC.x - 1.5 * s, y: ballC.y - 1.5 * s), r0: 0.5 * s, r1: 5.5 * s, stops: [
            (0.0, tintCol(255, 255, 250, 1, phosphor: ph)),
            (0.65, tintCol(190, 196, 204, 1, phosphor: ph)),
            (1.0, col(70, 74, 82)),
        ])
        ctx.restoreGState()
        for wx: CGFloat in [-6, 6] {
            p.line(CGPoint(x: tsC.x + wx * s, y: tube.minY), CGPoint(x: tsC.x + wx * s, y: tube.maxY), max(1 * s, 1), col(12, 14, 18))
        }

        // Convex instrument glass specular glint across all 6 dials
        for (gx, gy) in [(168.0, 78.0), (168, 208), (307, 78), (307, 208), (446, 78), (446, 208)] {
            drawGlassGlint(ctx, center: map(gx, y0 + gy), radius: dialR)
        }
    }

    private static func drawNeedle(_ ctx: CGContext, center c: CGPoint, ang: Double, length: CGFloat, tail: CGFloat,
                                   width: CGFloat, color: CGColor, tipColor: CGColor?, s: CGFloat) {
        let ca = CGFloat(cos(ang)), sa = CGFloat(sin(ang))
        let nx = -sa, ny = -ca
        let tipPt = CGPoint(x: c.x + length * ca, y: c.y - length * sa)
        let tailPt = CGPoint(x: c.x - tail * ca, y: c.y + tail * sa)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 1.5 * s, height: -2.5 * s), blur: 3 * s, color: col(0, 0, 0, 0.85))
        // Tapered aviation needle body
        ctx.beginPath()
        ctx.move(to: CGPoint(x: tailPt.x + nx * width * 0.7, y: tailPt.y + ny * width * 0.7))
        ctx.addLine(to: CGPoint(x: tailPt.x - nx * width * 0.7, y: tailPt.y - ny * width * 0.7))
        ctx.addLine(to: CGPoint(x: tipPt.x - nx * 0.6 * s, y: tipPt.y - ny * 0.6 * s))
        ctx.addLine(to: CGPoint(x: tipPt.x + nx * 0.6 * s, y: tipPt.y + ny * 0.6 * s))
        ctx.closePath()
        ctx.setFillColor(color)
        ctx.fillPath()
        ctx.restoreGState()

        if let tipColor {
            let midPt = CGPoint(x: c.x + length * 0.68 * ca, y: c.y - length * 0.68 * sa)
            ctx.setStrokeColor(tipColor)
            ctx.setLineWidth(max(width * 0.85, 1))
            ctx.move(to: midPt); ctx.addLine(to: tipPt); ctx.strokePath()
        }

        // Machined brass/gunmetal center cap
        ctx.setFillColor(col(20, 22, 28))
        ctx.fillEllipse(in: CGRect(x: c.x - 5.5 * s, y: c.y - 5.5 * s, width: 11 * s, height: 11 * s))
        ctx.setFillColor(col(145, 152, 168))
        ctx.fillEllipse(in: CGRect(x: c.x - 3.2 * s, y: c.y - 3.2 * s, width: 6.4 * s, height: 6.4 * s))
    }

    private static func drawGlassGlint(_ ctx: CGContext, center c: CGPoint, radius r: CGFloat) {
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        ctx.clip()
        gradient(ctx, from: CGPoint(x: c.x - r * 0.75, y: c.y - r * 0.85),
                 to: CGPoint(x: c.x + r * 0.1, y: c.y + r * 0.05), stops: [
            (0.0, col(255, 255, 255, 0.14)),
            (0.5, col(255, 255, 255, 0.04)),
            (1.0, col(255, 255, 255, 0.00)),
        ])
        ctx.restoreGState()
    }

    private static func drawFlightControlsAndEngineBay(_ ctx: CGContext, p: Painter, s: CGFloat, y0: Double, flight f: FlightModel,
                                                        flasher: Int, map: (Double, Double) -> CGPoint, phosphor ph: Phosphor) {
        let scx = map(607, y0 + 78)
        let boxR = rect(map(546, y0 + 30), map(668, y0 + 126))
        // Calibrated fine green grid
        let gridCol = tintCol(48, 92, 68, 0.45, phosphor: ph)
        for frac: CGFloat in [-0.66, -0.33, 0, 0.33, 0.66] {
            p.line(CGPoint(x: scx.x + frac * (boxR.width * 0.5), y: boxR.minY),
                   CGPoint(x: scx.x + frac * (boxR.width * 0.5), y: boxR.maxY), max(0.8 * s, 0.8), gridCol)
            p.line(CGPoint(x: boxR.minX, y: scx.y + frac * (boxR.height * 0.5)),
                   CGPoint(x: boxR.maxX, y: scx.y + frac * (boxR.height * 0.5)), max(0.8 * s, 0.8), gridCol)
        }
        p.line(CGPoint(x: scx.x - boxR.width * 0.45, y: scx.y), CGPoint(x: scx.x + boxR.width * 0.45, y: scx.y),
               max(1 * s, 1), tintCol(80, 145, 110, 0.7, phosphor: ph))
        p.line(CGPoint(x: scx.x, y: scx.y - boxR.height * 0.45), CGPoint(x: scx.x, y: scx.y + boxR.height * 0.45),
               max(1 * s, 1), tintCol(80, 145, 110, 0.7, phosphor: ph))

        let stick = CGPoint(x: scx.x + CGFloat(f.aileronPos) / 128 * 54 * s, y: scx.y + CGFloat(f.elevatorPos) / 128 * 42 * s)
        p.circleFilled(stick, 9 * s, tintCol(252, 225, 45, 0.25, phosphor: ph))
        p.circleFilled(stick, 4.5 * s, tintCol(252, 236, 48, 1, phosphor: ph))
        p.circleFilled(stick, 1.8 * s, col(255, 255, 255))

        // Rudder horizontal track
        let rudTrack = CGRect(x: boxR.minX + 8 * s, y: boxR.maxY + 12 * s, width: boxR.width - 16 * s, height: 6 * s)
        p.rectFilled(rudTrack, col(28, 34, 44), radius: 3 * s)
        let rudX = rudTrack.midX + CGFloat(f.rudderPos) / 128 * (rudTrack.width * 0.44)
        p.rectFilled(CGRect(x: rudX - 5 * s, y: rudTrack.minY - 3 * s, width: 10 * s, height: 12 * s),
                     tintCol(40, 232, 240, 1, phosphor: ph), radius: 2 * s)

        // Merlin XII RPM segmented LED bar
        let rpmSlot = rect(map(546, y0 + 196), map(668, y0 + 212))
        p.rectFilled(rpmSlot, col(8, 10, 14), radius: 3 * s)
        let activeSegs = f.engineStatus == 1 ? Int((Double(f.engineRpm) / 31.0 * 14.0).rounded()) : 0
        let segW = (rpmSlot.width - 6 * s) / 14.0
        for i in 0..<14 {
            let sr = CGRect(x: rpmSlot.minX + 3 * s + CGFloat(i) * segW + 0.8 * s, y: rpmSlot.minY + 3 * s,
                            width: segW - 1.6 * s, height: rpmSlot.height - 6 * s)
            let on = i < activeSegs
            let cCol = i >= 12 ? tintCol(240, 52, 48, 1, phosphor: ph) : (i >= 9 ? tintCol(248, 185, 36, 1, phosphor: ph) : tintCol(48, 224, 92, 1, phosphor: ph))
            p.rectFilled(sr, on ? cCol : col(28, 32, 38), radius: 1 * s)
        }

        // Fuel calibrated bar + crisp gallon readout
        let fuelBar = rect(map(546, y0 + 246), map(668, y0 + 266))
        p.rectFilled(fuelBar, col(8, 10, 14), radius: 3 * s)
        let fFrac = CGFloat(min(max(Double(f.fuel) / 65.0, 0), 1))
        let fW = fFrac * (fuelBar.width - 4 * s)
        if fW > 0 {
            let fCol: CGColor
            if fFrac > 0.35 { fCol = tintCol(42, 202, 72, 1, phosphor: ph) }
            else if fFrac > 0.15 { fCol = tintCol(248, 175, 28, 1, phosphor: ph) }
            else { fCol = (flasher % 14) < 8 ? tintCol(236, 48, 42, 1, phosphor: ph) : tintCol(140, 24, 24, 1, phosphor: ph) }
            p.rectFilled(CGRect(x: fuelBar.minX + 2 * s, y: fuelBar.minY + 2 * s, width: fW, height: fuelBar.height - 4 * s),
                         fCol, radius: 2 * s)
        }
        p.text(CGPoint(x: fuelBar.midX, y: fuelBar.midY), .centerCenter, "\(f.fuel) GAL", 11 * s, col(250, 252, 255))
    }

    private static func drawRadarAndAnnunciators(_ ctx: CGContext, p: Painter, s: CGFloat, y0: Double, flight f: FlightModel,
                                                 flasher: Int, map: (Double, Double) -> CGPoint, phosphor ph: Phosphor) {
        let rc = map(856, y0 + 112)
        let rr = 80 * s
        let hdg = Double(f.yPlaneAngle) * 2.0 * Double.pi / 65536.0

        // Rotating tactical phosphor sweep beam inside radar CRT (Heading-Up: 12 o'clock = ahead)
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: rc.x - rr, y: rc.y - rr, width: 2 * rr, height: 2 * rr))
        ctx.clip()
        let sweepAng = Double(flasher) * 0.045
        for k in 0..<10 {
            let a0 = sweepAng - Double(k) * 0.048
            let a1 = sweepAng - Double(k + 1) * 0.048
            let alpha = CGFloat(max(0.0, 0.22 - Double(k) * 0.022))
            ctx.setFillColor(tintCol(60, 245, 110, alpha, phosphor: ph))
            ctx.beginPath()
            ctx.move(to: rc)
            ctx.addArc(center: rc, radius: rr, startAngle: CGFloat(a0), endAngle: CGFloat(a1), clockwise: true)
            ctx.closePath()
            ctx.fillPath()
        }

        // Rotating N/E/S/W cardinal ring so North always tracks true North relative to your nose
        let ringR = rr - 9 * s
        for (deg, lbl) in [(0.0, "N"), (90.0, "E"), (180.0, "S"), (270.0, "W")] {
            let a = rad(90 - deg) + hdg
            let tx = rc.x + ringR * CGFloat(cos(a))
            let ty = rc.y - ringR * CGFloat(sin(a))
            let tickCol = lbl == "N" ? tintCol(95, 235, 255, 0.95, phosphor: ph) : tintCol(75, 200, 115, 0.72, phosphor: ph)
            p.text(CGPoint(x: tx, y: ty), .centerCenter, lbl, 8.5 * s, tickCol)
        }

        // Forward lubber triangle at 12 o'clock
        ctx.setFillColor(tintCol(255, 175, 45, 0.95, phosphor: ph))
        ctx.move(to: CGPoint(x: rc.x, y: rc.y - rr + 7 * s))
        ctx.addLine(to: CGPoint(x: rc.x - 3.5 * s, y: rc.y - rr + 1.5 * s))
        ctx.addLine(to: CGPoint(x: rc.x + 3.5 * s, y: rc.y - rr + 1.5 * s))
        ctx.closePath()
        ctx.fillPath()

        let radarRange = 36000.0
        let rs = rr / CGFloat(radarRange)
        func radarPoint(wx: Int, wz: Int) -> (pt: CGPoint, clamped: Bool) {
            let (relR, relA) = Projection.radarRelative(dx: Double(wx - f.xPlane), dz: Double(wz - f.zPlane), heading: hdg)
            var ox = CGFloat(relR) * rs
            var oy = -CGFloat(relA) * rs
            let dist = hypot(ox, oy)
            let maxR = rr - 5 * s
            let clamped = dist > maxR
            if clamped {
                let k = maxR / max(dist, 1e-4)
                ox *= k; oy *= k
            }
            return (CGPoint(x: rc.x + ox, y: rc.y + oy), clamped)
        }

        func tagPos(_ pt: CGPoint) -> CGPoint {
            let dx = rc.x - pt.x, dy = rc.y - pt.y
            let d = max(hypot(dx, dy), 1e-4)
            return CGPoint(x: pt.x + (dx / d) * 13 * s, y: pt.y + (dy / d) * 11 * s)
        }

        // Runway 36: oriented strip + midpoint beacon (or directional perimeter chevron + RWY tag when out of range)
        let ox1 = WorldData.objectX(1) + 128, oz1 = WorldData.objectZ(1)
        let rwMid = radarPoint(wx: ox1, wz: oz1 + 3072)
        if !rwMid.clamped {
            let rwS = radarPoint(wx: ox1, wz: oz1).pt
            let rwN = radarPoint(wx: ox1, wz: oz1 + 6144).pt
            p.line(rwS, rwN, max(2.8 * s, 1.5), tintCol(145, 240, 255, 0.85, phosphor: ph))
            p.circleFilled(rwMid.pt, 6 * s, tintCol(140, 240, 255, 0.35, phosphor: ph))
            p.circleFilled(rwMid.pt, 3.0 * s, col(245, 252, 255))
        } else {
            let ux = (rwMid.pt.x - rc.x) / max(rr - 5 * s, 1)
            let uy = (rwMid.pt.y - rc.y) / max(rr - 5 * s, 1)
            let tip = CGPoint(x: rc.x + ux * (rr - 2 * s), y: rc.y + uy * (rr - 2 * s))
            let base = CGPoint(x: rc.x + ux * (rr - 9 * s), y: rc.y + uy * (rr - 9 * s))
            let px = -uy * 4 * s, py = ux * 4 * s
            ctx.setFillColor(tintCol(145, 245, 255, 0.95, phosphor: ph))
            ctx.move(to: tip)
            ctx.addLine(to: CGPoint(x: base.x + px, y: base.y + py))
            ctx.addLine(to: CGPoint(x: base.x - px, y: base.y - py))
            ctx.closePath(); ctx.fillPath()
            p.text(tagPos(rwMid.pt), .centerCenter, "RWY", 7 * s, tintCol(145, 245, 255, 0.92, phosphor: ph))
        }

        // Suspension Bridge landmark (silver-white H glyph + BRG label)
        let brg = radarPoint(wx: FlightModel.bridgeCenterX, wz: FlightModel.bridgeCenterZ)
        let brgCol = tintCol(228, 236, 248, brg.clamped ? 0.82 : 0.96, phosphor: ph)
        if !brg.clamped {
            let bw = 3.5 * s
            p.circleFilled(brg.pt, 6 * s, tintCol(215, 228, 248, 0.25, phosphor: ph))
            p.line(CGPoint(x: brg.pt.x - bw, y: brg.pt.y - bw), CGPoint(x: brg.pt.x - bw, y: brg.pt.y + bw), max(1.4 * s, 1), brgCol)
            p.line(CGPoint(x: brg.pt.x + bw, y: brg.pt.y - bw), CGPoint(x: brg.pt.x + bw, y: brg.pt.y + bw), max(1.4 * s, 1), brgCol)
            p.line(CGPoint(x: brg.pt.x - bw, y: brg.pt.y), CGPoint(x: brg.pt.x + bw, y: brg.pt.y), max(1.4 * s, 1), brgCol)
        } else {
            p.circleFilled(brg.pt, 3.2 * s, brgCol)
        }
        p.text(tagPos(brg.pt), .centerCenter, "BRG", 7 * s, brgCol)

        // Acornsville landmark diamond (true town center 1580, 1150 + TWN label)
        let town = radarPoint(wx: FlightModel.townCenterX, wz: FlightModel.townCenterZ)
        let td: CGFloat = town.clamped ? 3.2 * s : 4.2 * s
        let twnCol = tintCol(248, 196, 68, town.clamped ? 0.82 : 0.96, phosphor: ph)
        ctx.setFillColor(twnCol)
        ctx.move(to: CGPoint(x: town.pt.x, y: town.pt.y - td))
        ctx.addLine(to: CGPoint(x: town.pt.x + td, y: town.pt.y))
        ctx.addLine(to: CGPoint(x: town.pt.x, y: town.pt.y + td))
        ctx.addLine(to: CGPoint(x: town.pt.x - td, y: town.pt.y))
        ctx.closePath(); ctx.fillPath()
        p.text(tagPos(town.pt), .centerCenter, "TWN", 7 * s, twnCol)

        // Aliens (glowing red blips inside range, pulsing rim pips when clamped)
        if f.themeActive {
            let pulse = (flasher % 16) < 10
            for a in f.aliens where a.isAlive {
                let ap = radarPoint(wx: a.x, wz: a.z)
                if !ap.clamped {
                    p.circleFilled(ap.pt, 8 * s, tintCol(255, 65, 55, 0.35, phosphor: ph))
                    p.circleFilled(ap.pt, 3.8 * s, tintCol(255, 70, 60, 1, phosphor: ph))
                } else {
                    p.circleFilled(ap.pt, 5.5 * s, tintCol(255, 65, 55, pulse ? 0.40 : 0.18, phosphor: ph))
                    p.circleFilled(ap.pt, 3.2 * s, tintCol(255, 80, 70, pulse ? 0.98 : 0.55, phosphor: ph))
                }
            }
        }

        // Nose-up Spitfire silhouette fixed at radar center (heading 12 o'clock)
        ctx.setStrokeColor(col(230, 255, 240, 0.92))
        ctx.setLineWidth(max(1.6 * s, 1.1))
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: rc.x, y: rc.y - 7 * s)); ctx.addLine(to: CGPoint(x: rc.x, y: rc.y + 6 * s))
        ctx.move(to: CGPoint(x: rc.x - 8 * s, y: rc.y - 1 * s)); ctx.addLine(to: CGPoint(x: rc.x + 8 * s, y: rc.y - 1 * s))
        ctx.move(to: CGPoint(x: rc.x - 3.2 * s, y: rc.y + 4.5 * s)); ctx.addLine(to: CGPoint(x: rc.x + 3.2 * s, y: rc.y + 4.5 * s))
        ctx.strokePath()
        ctx.restoreGState()
        drawGlassGlint(ctx, center: rc, radius: rr)

        // 4 Backlit Aerospace Annunciator Lamps (GEAR, FLAPS, BRAKE, THEME)
        let lamps: [(String, Bool, CGColor, CGColor)] = [
            ("GEAR",  f.ucStatus == 1,     tintCol(36, 218, 84, 1, phosphor: ph),  tintCol(72, 245, 118, 0.42, phosphor: ph)),
            ("FLAPS", f.flapsStatus == 1,  tintCol(248, 178, 28, 1, phosphor: ph), tintCol(255, 205, 68, 0.42, phosphor: ph)),
            ("BRAKE", f.brakesStatus == 1, tintCol(248, 178, 28, 1, phosphor: ph), tintCol(255, 205, 68, 0.42, phosphor: ph)),
            ("THEME", f.themeActive,       tintCol(238, 48, 44, 1, phosphor: ph),  tintCol(255, 85, 80, 0.48, phosphor: ph)),
        ]
        for (i, (lbl, on, onCol, halo)) in lamps.enumerated() {
            let lx = 708.0 + Double(i) * 76
            let lr = rect(map(lx, y0 + 230), map(lx + 68, y0 + 266))
            if on {
                p.rectFilled(lr.insetBy(dx: -3 * s, dy: -3 * s), halo, radius: 6 * s)
            }
            p.rectFilled(lr, on ? onCol : col(20, 23, 29), radius: 4 * s)
            p.rectStroke(lr, max(1.2 * s, 1), on ? col(245, 250, 255, 0.85) : col(58, 64, 78), radius: 4 * s)
            // Subtle glossy top lens reflection
            p.rectFilled(CGRect(x: lr.minX + 2 * s, y: lr.minY + 2 * s, width: lr.width - 4 * s, height: lr.height * 0.35),
                         col(255, 255, 255, on ? 0.24 : 0.06), radius: 2 * s)
            p.text(CGPoint(x: lr.midX, y: lr.midY), .centerCenter, lbl, 11.5 * s,
                   on ? col(12, 14, 18) : col(102, 108, 122))
        }
    }

    static func rect(_ a: CGPoint, _ b: CGPoint) -> CGRect { CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y) }
}
