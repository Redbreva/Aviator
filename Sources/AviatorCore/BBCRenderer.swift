// The authentic BBC Micro Mode 5 display (160x256): the 3D wireframe canopy view and the
// DASHBD.bin cockpit with its dials, plus the line clipping and 3D projection shared with
// the Hi-Res view. A line-for-line port of the BBC half of RUST/src/renderer.rs.

import Foundation

/// A colour as 0xRRGGBB.
public typealias RGB = UInt32

public enum Palette {
    public static let black: RGB = 0x000000
    public static let white: RGB = 0xF5F5F5
    public static let amber: RGB = 0xFFB000
    public static let green: RGB = 0x20E828
    public static let red: RGB = 0xEB2D28
    public static let blue: RGB = 0x2850F8
    public static let cyan: RGB = 0x28EBEB
    public static let yellow: RGB = 0xFCF220
    public static let dimWhite: RGB = 0xA5AAB4
    public static let darkGray: RGB = 0x232630
    public static let panelBg: RGB = 0x0E1016
    public static let horizon: RGB = 0xD7D7E1

    public static func r(_ c: RGB) -> Int { Int((c >> 16) & 0xFF) }
    public static func g(_ c: RGB) -> Int { Int((c >> 8) & 0xFF) }
    public static func b(_ c: RGB) -> Int { Int(c & 0xFF) }
}

public enum Phosphor: String, CaseIterable {
    case classic = "CLASSIC", green = "GREEN", amber = "AMBER"

    public var next: Phosphor {
        let all = Phosphor.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    /// The colour as the chosen monitor shows it.
    public func tint(_ c: RGB) -> RGB {
        switch self {
        case .classic:
            return c
        case .green, .amber:
            let lum = (0.299 * Double(Palette.r(c)) + 0.587 * Double(Palette.g(c)) + 0.114 * Double(Palette.b(c))) / 255.0
            func byte(_ v: Double) -> UInt32 { UInt32(min(max(trunc64(v), 0), 255)) }
            if self == .green { return (byte(lum * 45) << 16) | (byte(lum * 255) << 8) | byte(lum * 70) }
            return (byte(lum * 255) << 16) | (byte(lum * 185) << 8) | byte(lum * 45)
        }
    }
}

public struct PixelBuffer {
    public let width: Int
    public let height: Int
    public var pixels: [RGB]

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
        pixels = [RGB](repeating: Palette.black, count: width * height)
    }

    @inline(__always)
    public mutating func set(_ x: Int, _ y: Int, _ c: RGB) {
        if x < 0 || x >= width || y < 0 || y >= height { return }
        pixels[y * width + x] = c
    }

    @inline(__always)
    public func get(_ x: Int, _ y: Int) -> RGB {
        if x < 0 || x >= width || y < 0 || y >= height { return Palette.black }
        return pixels[y * width + x]
    }

    public mutating func fillRect(_ x0: Int, _ y0: Int, _ w: Int, _ h: Int, _ c: RGB) {
        let xs = max(x0, 0), ys = max(y0, 0)
        let xe = min(x0 + w, width), ye = min(y0 + h, height)
        if xs >= xe || ys >= ye { return }
        for y in ys..<ye {
            let row = y * width
            for x in xs..<xe { pixels[row + x] = c }
        }
    }

    public mutating func drawLine(_ x0In: Int, _ y0In: Int, _ x1: Int, _ y1: Int, _ c: RGB) {
        var x0 = x0In, y0 = y0In
        let dx = abs(x1 - x0), dy = -abs(y1 - y0)
        let sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1
        var err = dx + dy
        while true {
            set(x0, y0, c)
            if x0 == x1 && y0 == y1 { break }
            let e2 = 2 * err
            if e2 >= dy { err += dy; x0 += sx }
            if e2 <= dx { err += dx; y0 += sy }
        }
    }

    public mutating func drawText(_ text: String, _ xIn: Int, _ y: Int, _ c: RGB, centerX: Bool) {
        let pitch = 7
        var x = xIn
        if centerX { x -= (text.count * pitch) / 2 }
        var cx = x
        for ch in text {
            if ch != " " {
                for (ry, row) in BBCFont.glyph(ch).enumerated() where row != 0 {
                    let shifted = Int(row) << 1
                    for rx in 0..<8 where (shifted & (0x80 >> rx)) != 0 {
                        set(cx + rx, y + ry, c)
                    }
                }
            }
            cx += pitch
        }
    }

    public static func wrapLines(_ text: String, maxChars: Int = 21) -> [String] {
        guard maxChars > 0 else { return [text] }
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return [] }
        var lines: [String] = []
        var cur = ""
        for w in words {
            if w.count > maxChars {
                if !cur.isEmpty { lines.append(cur); cur = "" }
                var rest = w[...]
                while !rest.isEmpty {
                    let take = String(rest.prefix(maxChars))
                    rest = rest.dropFirst(maxChars)
                    if rest.isEmpty { cur = take } else { lines.append(take) }
                }
                continue
            }
            if cur.isEmpty {
                cur = w
            } else if cur.count + 1 + w.count <= maxChars {
                cur += " " + w
            } else {
                lines.append(cur)
                cur = w
            }
        }
        if !cur.isEmpty { lines.append(cur) }
        return lines
    }

    public mutating func drawTextWrapped(_ text: String, centerX: Int, topY: Int, maxChars: Int = 21, lineHeight: Int = 10, color: RGB) {
        let lines = Self.wrapLines(text, maxChars: maxChars)
        for (i, line) in lines.enumerated() {
            drawText(line, centerX, topY + i * lineHeight, color, centerX: true)
        }
    }
}

/// Cohen-Sutherland clipping and the wireframe projection, shared by both views.
public enum Projection {
    private static let left = 1, right = 2, bottom = 4, top = 8

    /// How far the world is turned for the view looked through, 65536 to a full turn. The Rust version
    /// had left and right the wrong way round, which is kept for Trace parity.
    public static func viewTurn(_ f: FlightModel) -> Int {
        (f.legacyFlightModel ? [0, 49152, 16384, 32768] : [0, 16384, 49152, 32768])[f.viewDirection]
    }

    private static func outcode(_ x: Double, _ y: Double, _ xmin: Double, _ ymin: Double, _ xmax: Double, _ ymax: Double) -> Int {
        var code = 0
        if x < xmin { code |= left } else if x > xmax { code |= right }
        if y < ymin { code |= top } else if y > ymax { code |= bottom }
        return code
    }

    public static func clipLine(_ x0In: Double, _ y0In: Double, _ x1In: Double, _ y1In: Double,
                                _ xmin: Double, _ ymin: Double, _ xmax: Double, _ ymax: Double) -> (Double, Double, Double, Double)? {
        var x0 = x0In, y0 = y0In, x1 = x1In, y1 = y1In
        var c0 = outcode(x0, y0, xmin, ymin, xmax, ymax)
        var c1 = outcode(x1, y1, xmin, ymin, xmax, ymax)
        while true {
            if (c0 | c1) == 0 { return (x0, y0, x1, y1) }
            if (c0 & c1) != 0 { return nil }
            let out = c0 != 0 ? c0 : c1
            let x: Double, y: Double
            if (out & top) != 0 {
                x = x0 + (x1 - x0) * (ymin - y0) / (y1 - y0); y = ymin
            } else if (out & bottom) != 0 {
                x = x0 + (x1 - x0) * (ymax - y0) / (y1 - y0); y = ymax
            } else if (out & right) != 0 {
                y = y0 + (y1 - y0) * (xmax - x0) / (x1 - x0); x = xmax
            } else {
                y = y0 + (y1 - y0) * (xmin - x0) / (x1 - x0); x = xmin
            }
            if out == c0 {
                x0 = x; y0 = y; c0 = outcode(x0, y0, xmin, ymin, xmax, ymax)
            } else {
                x1 = x; y1 = y; c1 = outcode(x1, y1, xmin, ymin, xmax, ymax)
            }
        }
    }

    private static func resolveObject(_ pointId: Int) -> Int {
        var curr = WorldData.objectPoints[pointId]
        var visited = Set<Int>()
        while curr >= 40 && !visited.contains(curr) {
            visited.insert(curr)
            let next = curr - 40
            if next < WorldData.objectPoints.count { curr = WorldData.objectPoints[next] } else { break }
        }
        return curr < 40 ? curr : 0
    }

    /// Decodes all 216 world-space points. When `legacy == false`, resolves parent-relative
    /// point hierarchies (`objectPoints[pid] >= 40`) accurately and omits unplaced template meshes (`12...15`, `30...33`).
    public static func worldPoints(legacy: Bool = false) -> [(Int, Int, Int)?] {
        let ox1 = WorldData.objectX(1), oy1 = WorldData.objectY(1), oz1 = WorldData.objectZ(1)
        let n = WorldData.points.count
        var world = [(Int, Int, Int)?](repeating: nil, count: n)
        world[1] = (ox1, oy1, oz1)
        world[2] = (ox1, oy1, oz1 + 6144)
        world[3] = (ox1 + 256, oy1, oz1 + 6144)
        world[4] = (ox1 + 256, oy1, oz1)
        world[5] = (ox1 + 128, oy1, oz1)
        for i in 0..<14 { world[6 + i] = (ox1 + 128, oy1, oz1 + (i + 1) * 384) }

        if legacy {
            for pid in 0..<n where world[pid] == nil {
                let obj = resolveObject(pid)
                if obj < 40 {
                    let ox: Int, oy: Int, oz: Int
                    if (6...9).contains(obj) {
                        ox = WorldData.xGroupObjectHi[(obj - 6) * 8] << 8
                        oy = 0
                        oz = WorldData.zGroupObjectHi[(obj - 6) * 8] << 8
                    } else {
                        ox = WorldData.objectX(obj); oy = WorldData.objectY(obj); oz = WorldData.objectZ(obj)
                    }
                    let (px, py, pz, s) = WorldData.points[pid]
                    world[pid] = (ox + (px << s), oy + (py << s), oz + (pz << s))
                }
            }
            return world
        }

        var done = [Bool](repeating: false, count: n)
        for i in 1...19 { done[i] = true }

        func resolve(_ pid: Int, _ visiting: inout Set<Int>) -> (Int, Int, Int)? {
            if pid < 0 || pid >= n { return nil }
            if done[pid] { return world[pid] }
            if visiting.contains(pid) { return nil }
            visiting.insert(pid)
            defer { visiting.remove(pid) }

            let ref = WorldData.objectPoints[pid]
            let (px, py, pz, s) = WorldData.points[pid]
            let dx = px << s, dy = py << s, dz = pz << s
            let result: (Int, Int, Int)?
            if ref < 40 {
                if (12...15).contains(ref) || (30...33).contains(ref) {
                    result = nil
                } else {
                    let ox: Int, oy: Int, oz: Int
                    if (6...9).contains(ref) {
                        ox = WorldData.xGroupObjectHi[(ref - 6) * 8] << 8
                        oy = 0
                        oz = WorldData.zGroupObjectHi[(ref - 6) * 8] << 8
                    } else {
                        ox = WorldData.objectX(ref); oy = WorldData.objectY(ref); oz = WorldData.objectZ(ref)
                    }
                    result = (ox + dx, oy + dy, oz + dz)
                }
            } else {
                let parent = ref - 40
                if let (bx, by, bz) = resolve(parent, &visiting) {
                    result = (bx + dx, by + dy, bz + dz)
                } else {
                    result = nil
                }
            }
            world[pid] = result
            done[pid] = true
            return result
        }

        var visiting = Set<Int>()
        for pid in 0..<n where !done[pid] { _ = resolve(pid, &visiting) }
        return world
    }

    /// Every world point, in the plane's frame, turned for the chosen view direction.
    public static func transformedPoints(_ f: FlightModel) -> [(Double, Double, Double)?] {
        let yawOffset = viewTurn(f)
        let world = worldPoints(legacy: f.legacyFlightModel)
        let n = WorldData.points.count

        var body = [(Double, Double, Double)?](repeating: nil, count: n)
        let ang = Double(yawOffset) * 2.0 * Double.pi / 65536.0
        let cosA = cos(ang), sinA = sin(ang)
        for pid in 0..<n {
            guard let (wx, wy, wz) = world[pid] else { continue }
            let (bx, by, bz) = f.matrices.worldToBody(Double(wx - f.xPlane), Double(wy - f.yPlane), Double(wz - f.zPlane))
            var fbx = Double(bx)
            let fby = Double(by)
            var fbz = Double(bz)
            if yawOffset != 0 {
                let nx = fbx * cosA + fbz * sinA
                let nz = -fbx * sinA + fbz * cosA
                fbx = nx; fbz = nz
            }
            body[pid] = (fbx, fby, fbz)
        }
        return body
    }

    /// One line of a tree or hill, where it stands in the world.
    private struct Standing {
        let line: Int, object: Int
        let a: SIMD3<Double>, b: SIMD3<Double>
        /// How far off the original stops drawing it
        let reach: Double
    }

    /// Where each tree (objects 6 and 7) and hill (8 and 9) stands. The map gives eight places to each,
    /// some of them more than once.
    public static func places(of object: Int) -> [(x: Int, z: Int)] {
        var all: [(x: Int, z: Int)] = []
        for i in (object - 6) * 8 ..< (object - 5) * 8 {
            let x = WorldData.xGroupObjectHi[i] << 8, z = WorldData.zGroupObjectHi[i] << 8
            if !all.contains(where: { $0.x == x && $0.z == z }) { all.append((x, z)) }
        }
        return all
    }

    /// worldPoints puts one of each in its first place; these are the lines of them all.
    private static let treesAndHills: [Standing] = {
        let world = worldPoints(legacy: false)
        var out: [Standing] = []
        for (line, (ps, pe)) in WorldData.lines.enumerated() where line != 0 && ps > 19 {
            let object = resolveObject(ps)
            guard (6...9).contains(object), let a = world[ps], let b = world[pe] else { continue }
            let all = places(of: object), reach = Double(WorldData.maxObjDistance[object] << 8)
            for p in all {
                let dx = p.x - all[0].x, dz = p.z - all[0].z
                out.append(Standing(line: line, object: object, a: SIMD3(Double(a.0 + dx), Double(a.1), Double(a.2 + dz)),
                                    b: SIMD3(Double(b.0 + dx), Double(b.1), Double(b.2 + dz)), reach: reach))
            }
        }
        return out
    }()

    private static func treesAndHills(near f: FlightModel) -> [Standing] {
        treesAndHills.filter { abs($0.a.x - Double(f.xPlane)) < $0.reach && abs($0.a.z - Double(f.zPlane)) < $0.reach }
    }

    /// The wireframe lines in screen space, clipped to the view, for a camera at (cx, cy)
    /// with the given field of view scales.
    public static func wireframe(_ f: FlightModel, cx: Double, cy: Double, fovX: Double, fovY: Double,
                                 xmax: Double, ymax: Double) -> [(Double, Double, Double, Double)] {
        let body = transformedPoints(f)
        let zNear = 15.0
        var out: [(Double, Double, Double, Double)] = []
        for (lineId, (ps, pe)) in WorldData.lines.enumerated() where lineId != 0 {
            if !f.legacyFlightModel && ps > 19 && (6...9).contains(resolveObject(ps)) { continue }
            guard var b0 = body[ps], var b1 = body[pe] else { continue }
            if b0.2 <= zNear && b1.2 <= zNear { continue }
            if b0.2 < zNear {
                let t = (zNear - b0.2) / (b1.2 - b0.2)
                b0.0 += t * (b1.0 - b0.0); b0.1 += t * (b1.1 - b0.1); b0.2 = zNear
            } else if b1.2 < zNear {
                let t = (zNear - b1.2) / (b0.2 - b1.2)
                b1.0 += t * (b0.0 - b1.0); b1.1 += t * (b0.1 - b1.1); b1.2 = zNear
            }
            let sx0 = cx + fovX * (b0.0 / b0.2), sy0 = cy - fovY * (b0.1 / b0.2)
            let sx1 = cx + fovX * (b1.0 / b1.2), sy1 = cy - fovY * (b1.1 / b1.2)
            if let c = clipLine(sx0, sy0, sx1, sy1, 0, 0, xmax, ymax) { out.append(c) }
        }
        if !f.legacyFlightModel {
            for s in treesAndHills(near: f) {
                if let c = projectLine3D((s.a.x, s.a.y, s.a.z), (s.b.x, s.b.y, s.b.z), flight: f, cx: cx, cy: cy, fovX: fovX, fovY: fovY,
                                         xmax: xmax, ymax: ymax) { out.append(c) }
            }
        }
        return out
    }

    public static func objectId(forPoint pid: Int) -> Int { resolveObject(pid) }

    /// Line geometry tagged by world object ID for colored Hi-Res rendering.
    public static func wireframeByObject(_ f: FlightModel, cx: Double, cy: Double, fovX: Double, fovY: Double,
                                         xmax: Double, ymax: Double) -> [(x0: Double, y0: Double, x1: Double, y1: Double, obj: Int, lineId: Int)] {
        let body = transformedPoints(f)
        let zNear = 15.0
        var out: [(x0: Double, y0: Double, x1: Double, y1: Double, obj: Int, lineId: Int)] = []
        for (lineId, (ps, pe)) in WorldData.lines.enumerated() where lineId != 0 {
            if !f.legacyFlightModel && ps > 19 && (6...9).contains(resolveObject(ps)) { continue }
            guard var b0 = body[ps], var b1 = body[pe] else { continue }
            if b0.2 <= zNear && b1.2 <= zNear { continue }
            if b0.2 < zNear {
                let t = (zNear - b0.2) / (b1.2 - b0.2)
                b0.0 += t * (b1.0 - b0.0); b0.1 += t * (b1.1 - b0.1); b0.2 = zNear
            } else if b1.2 < zNear {
                let t = (zNear - b1.2) / (b0.2 - b1.2)
                b1.0 += t * (b0.0 - b1.0); b1.1 += t * (b0.1 - b1.1); b1.2 = zNear
            }
            let sx0 = cx + fovX * (b0.0 / b0.2), sy0 = cy - fovY * (b0.1 / b0.2)
            let sx1 = cx + fovX * (b1.0 / b1.2), sy1 = cy - fovY * (b1.1 / b1.2)
            if let c = clipLine(sx0, sy0, sx1, sy1, 0, 0, xmax, ymax) {
                let obj = ps <= 19 ? 1 : resolveObject(ps)
                out.append((c.0, c.1, c.2, c.3, obj, lineId))
            }
        }
        if !f.legacyFlightModel {
            for s in treesAndHills(near: f) {
                if let c = projectLine3D((s.a.x, s.a.y, s.a.z), (s.b.x, s.b.y, s.b.z), flight: f, cx: cx, cy: cy, fovX: fovX, fovY: fovY,
                                         xmax: xmax, ymax: ymax) { out.append((c.0, c.1, c.2, c.3, s.object, s.line)) }
            }
        }
        return out
    }

    /// World-space polygon clipped cleanly against `zNear = 15.0` and projected to canopy pixels.
    public static func projectWorldPolygon(_ pts: [(Double, Double, Double)], flight f: FlightModel,
                                           cx: Double, cy: Double, fovX: Double, fovY: Double) -> [(Double, Double)]? {
        let ang = Double(viewTurn(f)) * 2.0 * Double.pi / 65536.0
        let cosA = cos(ang), sinA = sin(ang)

        let camPts: [(Double, Double, Double)] = pts.map { (wx, wy, wz) in
            let (bx, by, bz) = f.matrices.worldToBody(wx - Double(f.xPlane), wy - Double(f.yPlane), wz - Double(f.zPlane))
            let fbx = Double(bx), fby = Double(by), fbz = Double(bz)
            if ang == 0 { return (fbx, fby, fbz) }
            return (fbx * cosA + fbz * sinA, fby, -fbx * sinA + fbz * cosA)
        }

        let zNear = 15.0
        var clipped: [(Double, Double, Double)] = []
        guard !camPts.isEmpty else { return nil }
        for i in 0..<camPts.count {
            let cur = camPts[i]
            let nxt = camPts[(i + 1) % camPts.count]
            let curIn = cur.2 >= zNear
            let nxtIn = nxt.2 >= zNear
            if curIn { clipped.append(cur) }
            if curIn != nxtIn {
                let t = (zNear - cur.2) / (nxt.2 - cur.2)
                clipped.append((cur.0 + t * (nxt.0 - cur.0), cur.1 + t * (nxt.1 - cur.1), zNear))
            }
        }
        guard clipped.count >= 3 else { return nil }
        return clipped.map { (cx + fovX * ($0.0 / $0.2), cy - fovY * ($0.1 / $0.2)) }
    }

    /// Projects and clips a 3D world-space segment against `zNear = 15.0` and the canopy bounds.
    public static func projectLine3D(_ p0: (Double, Double, Double), _ p1: (Double, Double, Double),
                                     flight f: FlightModel, cx: Double, cy: Double, fovX: Double, fovY: Double,
                                     xmax: Double, ymax: Double) -> (Double, Double, Double, Double)? {
        let ang = Double(viewTurn(f)) * 2.0 * Double.pi / 65536.0
        let cosA = cos(ang), sinA = sin(ang)
        func toCam(_ p: (Double, Double, Double)) -> (Double, Double, Double) {
            let (bx, by, bz) = f.matrices.worldToBody(p.0 - Double(f.xPlane), p.1 - Double(f.yPlane), p.2 - Double(f.zPlane))
            let fbx = Double(bx), fby = Double(by), fbz = Double(bz)
            if ang == 0 { return (fbx, fby, fbz) }
            return (fbx * cosA + fbz * sinA, fby, -fbx * sinA + fbz * cosA)
        }
        var b0 = toCam(p0), b1 = toCam(p1)
        let zNear = 15.0
        if b0.2 <= zNear && b1.2 <= zNear { return nil }
        if b0.2 < zNear {
            let t = (zNear - b0.2) / (b1.2 - b0.2)
            b0 = (b0.0 + t * (b1.0 - b0.0), b0.1 + t * (b1.1 - b0.1), zNear)
        } else if b1.2 < zNear {
            let t = (zNear - b1.2) / (b0.2 - b1.2)
            b1 = (b1.0 + t * (b0.0 - b1.0), b1.1 + t * (b0.1 - b1.1), zNear)
        }
        return clipLine(cx + fovX * (b0.0 / b0.2), cy - fovY * (b0.1 / b0.2),
                        cx + fovX * (b1.0 / b1.2), cy - fovY * (b1.1 / b1.2), 0, 0, xmax, ymax)
    }

    /// World up `(0, 1, 0)` in active camera space across all 4 cockpit views.
    public static func cameraUpVector(_ f: FlightModel) -> (Double, Double, Double) {
        let ang = Double(viewTurn(f)) * 2.0 * Double.pi / 65536.0
        let cosA = cos(ang), sinA = sin(ang)
        let m = f.matrices.m1
        let ux = m[1], uy = m[4], uz = m[7]
        let rux = ang == 0 ? ux : (ux * cosA + uz * sinA)
        let ruz = ang == 0 ? uz : (-ux * sinA + uz * cosA)
        let len = max(sqrt(rux * rux + uy * uy + ruz * ruz), 1e-9)
        return (rux / len, uy / len, ruz / len)
    }

    /// The signed pitch angle (-32768..32768) and roll in radians, as both views use them.
    public static func pitchAndRoll(_ f: FlightModel) -> (pitch: Int, pitchRad: Double, roll: Double) {
        let roll = Double(f.zPlaneAngle) * 2.0 * Double.pi / 65536.0
        var pitch = f.xPlaneAngle
        if pitch > 32768 { pitch -= 65536 }
        return (pitch, Double(pitch) * 2.0 * Double.pi / 65536.0, roll)
    }

    /// Indicated airspeed in mph, as the dials show it.
    public static func airspeed(_ f: FlightModel) -> Double { max(Double(f.zVelocityP) * 125.0 / 3072.0, 0) }

    /// World offset `(dx, dz)` rotated into heading-up radar coordinates:
    /// `+right` is off the right wing (3 o'clock), `+ahead` is straight ahead of the nose (12 o'clock).
    public static func radarRelative(dx: Double, dz: Double, heading: Double) -> (right: Double, ahead: Double) {
        let c = cos(heading), s = sin(heading)
        return (dx * c - dz * s, dx * s + dz * c)
    }
}

public final class BBCRenderer {
    public static let width = 160, height = 256
    public static let canopyH = 160, dashH = 96

    static let posCompass = (54, 232)
    static let posAirspeed = (21, 183)
    static let posAltimeter = (22, 228)
    static let posVSI = (106, 184)
    static let posTurnSlip = (106, 230)
    static let posHorizon = (54, 185)
    static let posJoystick = (80, 216)
    static let posRadar = (140, 200)
    static let posLampTheme = (4, 242)
    static let posLampGear = (128, 242)
    static let posLampFlaps = (138, 242)
    static let posLampBrakes = (148, 242)

    public var fb = PixelBuffer(width: BBCRenderer.width, height: BBCRenderer.height)
    public private(set) var dashPixels = [RGB](repeating: Palette.black, count: BBCRenderer.width * BBCRenderer.dashH)
    public var showGunsights = true
    /// Wraps status banners cleanly inside 160 px; kept `false` in `Trace.run()` for v1.0 Rust trace parity.
    public var wrapBanners = false
    /// Rotates the radar display relative to aircraft heading and centers on the ROM cross; kept `false` in `Trace.run()`.
    public var headingUpRadar = false

    public init() { decodeDashboard() }

    private func decodeDashboard() {
        let palette = [Palette.black, Palette.red, Palette.yellow, Palette.white]
        let rom = DashboardROM.bytes
        var idx = 0
        for charRow in 0..<12 {
            for charCol in 0..<40 {
                for line in 0..<8 {
                    if idx >= rom.count { break }
                    let b = Int(rom[idx]); idx += 1
                    let p0 = ((b >> 7) & 1) | (((b >> 3) & 1) << 1)
                    let p1 = ((b >> 6) & 1) | (((b >> 2) & 1) << 1)
                    let p2 = ((b >> 5) & 1) | (((b >> 1) & 1) << 1)
                    let p3 = ((b >> 4) & 1) | ((b & 1) << 1)
                    let row = (charRow * 8 + line) * BBCRenderer.width + charCol * 4
                    dashPixels[row] = palette[p0]
                    dashPixels[row + 1] = palette[p1]
                    dashPixels[row + 2] = palette[p2]
                    dashPixels[row + 3] = palette[p3]
                }
            }
        }
    }

    private func needle(_ c: (Int, Int), _ angle: Double, _ length: Int, _ col: RGB) {
        let nx = c.0 + round64(Double(length) * cos(angle))
        let ny = c.1 - round64(Double(length) * sin(angle))
        fb.drawLine(c.0, c.1, nx, ny, col)
    }

    private func clippedLine(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double,
                             _ xmin: Double, _ ymin: Double, _ xmax: Double, _ ymax: Double, _ col: RGB) {
        if let (a, b, c, d) = Projection.clipLine(x0, y0, x1, y1, xmin, ymin, xmax, ymax) {
            fb.drawLine(round64(a), round64(b), round64(c), round64(d), col)
        }
    }

    private static func rad(_ deg: Double) -> Double { deg * Double.pi / 180.0 }

    public func render(_ f: FlightModel) {
        let W = BBCRenderer.width
        fb.fillRect(0, 0, W, BBCRenderer.canopyH, Palette.black)

        // Horizon line
        let (pitch, pitchRad, roll) = Projection.pitchAndRoll(f)
        let horizonY = 96.0 + 512.0 * tan(pitchRad)
        let dx = 100.0 * cos(roll), dy = 100.0 * sin(roll)
        clippedLine(80 - dx, horizonY + dy, 80 + dx, horizonY - dy, 0, 0, 159, 159, Palette.horizon)

        // The wireframe world
        for (a, b, c, d) in Projection.wireframe(f, cx: 80, cy: 96, fovX: 256, fovY: 512, xmax: 159, ymax: 159) {
            fb.drawLine(round64(a), round64(b), round64(c), round64(d), Palette.white)
        }

        // Bullets
        for b in f.bullets {
            let (bx, by, bz) = f.matrices.worldToBody(Double(b.x - f.xPlane), Double(b.y - f.yPlane), Double(b.z - f.zPlane))
            if bz > 10 {
                let sx = 80.0 + 256.0 * (Double(bx) / Double(bz))
                let sy = 96.0 - 512.0 * (Double(by) / Double(bz))
                if sx >= 0 && sx < 160 && sy >= 0 && sy < 160 { fb.set(trunc64(sx), trunc64(sy), Palette.amber) }
            }
        }

        // Aliens
        if f.themeActive {
            for a in f.aliens where a.isAlive {
                let (ax, ay, az) = f.matrices.worldToBody(Double(a.x - f.xPlane), Double(a.y - f.yPlane), Double(a.z - f.zPlane))
                if az > 20 {
                    let asx = 80.0 + 256.0 * (Double(ax) / Double(az))
                    let asy = 96.0 - 512.0 * (Double(ay) / Double(az))
                    if asx >= -50 && asx < 210 && asy >= -50 && asy < 210 {
                        let size = Double(max(Int32(truncatingIfNeeded: 160 * a.scale * 16) / Int32(truncatingIfNeeded: az), 2))
                        let pts = [(asx, asy - size), (asx + size, asy), (asx, asy + size), (asx - size, asy)]
                        for i in 0..<4 {
                            let p1 = pts[i], p2 = pts[(i + 1) % 4]
                            clippedLine(p1.0, p1.1, p2.0, p2.1, 0, 0, 159, 159, Palette.green)
                        }
                    }
                }
            }
        }

        // Canopy rivets and frame
        for (rx, ry) in [(2, 2), (157, 2), (2, 157), (157, 157), (40, 0), (120, 0), (0, 40), (159, 40), (0, 120), (159, 120)] {
            fb.set(rx, ry, Palette.white)
        }
        fb.drawLine(0, 159, 159, 159, Palette.white)

        // Reflector gunsight
        if showGunsights && f.viewDirection == 0 {
            let cx = 80, cy = 56
            fb.set(cx, cy, Palette.amber)
            for (ddx, ddy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] { fb.set(cx + ddx, cy + ddy, Palette.amber) }
            for deg in stride(from: 0, to: 360, by: 45) {
                let r = BBCRenderer.rad(Double(deg))
                fb.set(cx + round64(14 * cos(r)), cy + round64(14 * sin(r)), Palette.amber)
            }
        }

        // Alerts
        if f.stalling { fb.drawText("STALL", 80, 20, Palette.red, centerX: true) }
        if f.gForceHigh { fb.drawText("G", 80, 32, Palette.amber, centerX: true) }
        if !f.scoreBanner.isEmpty {
            if wrapBanners {
                fb.drawTextWrapped(f.scoreBanner, centerX: 80, topY: 6, maxChars: 21, lineHeight: 10, color: Palette.white)
            } else {
                fb.drawText(f.scoreBanner, 80, 6, Palette.white, centerX: true)
            }
        }

        // The dashboard bitmap
        let start = BBCRenderer.canopyH * W
        fb.pixels.replaceSubrange(start..<(start + dashPixels.count), with: dashPixels)

        // Compass
        needle(BBCRenderer.posCompass, Double(f.yPlaneAngle) * 2.0 * Double.pi / 65536.0, 7, Palette.white)

        // Airspeed
        let spdFrac = min(Projection.airspeed(f) / 400.0, 1.0)
        needle(BBCRenderer.posAirspeed, BBCRenderer.rad(225.0 - spdFrac * 270.0), 8, Palette.white)

        // Altimeter
        let altFeet = max(f.yPlane / 4, 0)
        let hundreds = BBCRenderer.rad(Double(altFeet % 1000) * 360.0 / 1000.0 - 90.0)
        let thousands = BBCRenderer.rad(Double(altFeet % 10000) * 360.0 / 10000.0 - 90.0)
        needle(BBCRenderer.posAltimeter, thousands, 5, Palette.white)
        needle(BBCRenderer.posAltimeter, hundreds, 8, Palette.white)

        // VSI
        let vsi = min(max(f.yVelocity * 4, -2000), 2000)
        needle(BBCRenderer.posVSI, BBCRenderer.rad(-90.0 + (Double(vsi) / 2000.0) * 80.0), 8, Palette.white)

        // Turn and slip
        let turnDef = min(max(f.yTurn >> 5, -8), 8)
        let slipDef = min(max(f.xTurn >> 6, -8), 8)
        let (tcx, tcy) = BBCRenderer.posTurnSlip
        fb.drawLine(tcx, tcy, tcx + turnDef, tcy - 8, Palette.white)
        fb.drawLine(tcx + slipDef - 1, tcy + 6, tcx + slipDef + 1, tcy + 6, Palette.white)

        // Artificial horizon
        let (acx, acy) = BBCRenderer.posHorizon
        let offY = Double(pitch) / 128.0
        let hLen = 8.0
        clippedLine(Double(acx) - hLen * cos(roll), Double(acy) + offY + hLen * sin(roll),
                    Double(acx) + hLen * cos(roll), Double(acy) + offY - hLen * sin(roll),
                    Double(acx) - 11, Double(acy) - 11, Double(acx) + 11, Double(acy) + 11, Palette.white)

        // Joystick crosshair and rudder bar
        let (jcx, jcy) = BBCRenderer.posJoystick
        let stickX = jcx + (f.aileronPos >> 4)
        let stickY = jcy + (f.elevatorPos >> 4)
        fb.drawLine(jcx - 5, stickY, jcx + 5, stickY, Palette.white)
        fb.drawLine(stickX, jcy - 8, stickX, jcy + 8, Palette.white)
        let rudX = jcx + min(max(f.rudderPos >> 4, -8), 8)
        fb.drawLine(rudX, 230, rudX, 234, Palette.white)

        // Fuel column
        if f.fuel > 0 {
            let top = 231 - min(max(f.fuel, 0), 65)
            let col = f.fuel > 15 ? Palette.yellow : Palette.red
            fb.drawLine(2, 231, 2, top, col)
            fb.drawLine(3, 231, 3, top, col)
        }

        // Throttle
        let throtFrac = min(max(Double(f.throttle) / 1280.0, 0), 1)
        let throtX = 124 + round64(throtFrac * 30.0)
        fb.drawLine(throtX, 166, throtX, 172, Palette.white)

        // Lamps
        if f.themeActive { fb.set(BBCRenderer.posLampTheme.0, BBCRenderer.posLampTheme.1, Palette.red) }
        if f.ucStatus == 1 { fb.set(BBCRenderer.posLampGear.0, BBCRenderer.posLampGear.1, Palette.green) }
        if f.flapsStatus == 1 { fb.set(BBCRenderer.posLampFlaps.0, BBCRenderer.posLampFlaps.1, Palette.amber) }
        if f.brakesStatus == 1 { fb.set(BBCRenderer.posLampBrakes.0, BBCRenderer.posLampBrakes.1, Palette.amber) }

        // Radar
        if headingUpRadar {
            let rcx = 140, rcy = 207 // Actual aircraft cross baked into DashboardROM
            let hdg = Double(f.yPlaneAngle) * 2.0 * Double.pi / 65536.0
            let scale = 13.0 / 36000.0
            func plotBlip(wx: Int, wz: Int, col: RGB) {
                let (relR, relA) = Projection.radarRelative(dx: Double(wx - f.xPlane), dz: Double(wz - f.zPlane), heading: hdg)
                let px = min(max(rcx + round64(relR * scale), 127), 153)
                let py = min(max(rcy - round64(relA * scale), 179), 224)
                fb.set(px, py, col)
            }
            plotBlip(wx: WorldData.objectX(1) + 128, wz: WorldData.objectZ(1) + 3072, col: Palette.white)
            if f.themeActive {
                for a in f.aliens where a.isAlive { plotBlip(wx: a.x, wz: a.z, col: Palette.red) }
            }
        } else {
            let (rcx, rcy) = BBCRenderer.posRadar
            fb.set(rcx, rcy, Palette.white)
            let scale = 14.0 / 65536.0
            let rdx = round64(Double(WorldData.objectX(1) - f.xPlane) * scale)
            let rdy = round64(Double(WorldData.objectZ(1) - f.zPlane) * scale)
            if rdx * rdx + rdy * rdy <= 196 { fb.set(rcx + rdx, rcy - rdy, Palette.white) }
            if f.themeActive {
                for a in f.aliens where a.isAlive {
                    let adx = round64(Double(a.x - f.xPlane) * scale)
                    let ady = round64(Double(a.z - f.zPlane) * scale)
                    if adx * adx + ady * ady <= 196 { fb.set(rcx + adx, rcy - ady, Palette.red) }
                }
            }
        }
    }

    /// Scales the 160x256 screen up to 1024x768 with CRT scanlines and the phosphor tint, as
    /// 32-bit pixels in 0xAARRGGBB order (little-endian BGRA in memory).
    public func present(scanlines: Bool, phosphor: Phosphor) -> [UInt32] {
        let w = 1024, h = 768
        var out = [UInt32](repeating: 0xFF00_0000, count: w * h)
        let scan: UInt32 = 0xFF0C_0C0C
        var tintCache: [RGB: UInt32] = [:]
        for hy in 0..<h {
            let ly = (hy * BBCRenderer.height) / h
            let off = hy * w
            if scanlines && hy % 3 == 0 {
                for hx in 0..<w { out[off + hx] = scan }
                continue
            }
            for hx in 0..<w {
                let lx = (hx * BBCRenderer.width) / w
                let raw = fb.get(lx, ly)
                if let t = tintCache[raw] {
                    out[off + hx] = t
                } else {
                    let t = 0xFF00_0000 | phosphor.tint(raw)
                    tintCache[raw] = t
                    out[off + hx] = t
                }
            }
        }
        return out
    }
}
