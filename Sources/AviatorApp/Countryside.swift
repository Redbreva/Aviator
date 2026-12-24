import AviatorCore
import Foundation
import simd

/// The hills and lone trees of the Hi-Res view, shaped here over the BBC's outlines: a hill stands on
/// the three feet and rises to the point of the original's, and a tree fills its trunk and branches.
/// SceneryRenderer draws them along with the bridge and the town.
struct Countryside {
    /// Laid out as SceneryVertex in the shaders. The colour's last byte is how solid it is, up to 127.
    struct Vertex {
        var x: Float, y: Float, z: Float
        var place: UInt32 = 0
        var colour: SIMD4<UInt8>
    }

    /// One kind of hill or tree, about its own middle. What lies flat on the ground comes first in the indices.
    struct Shape {
        /// Everywhere one like it stands
        var places: [SIMD2<Double>] = []
        /// How far off it can still be made out
        var farthest: Double
        var vertices: [Vertex] = []
        var flat: [UInt32] = [], solid: [UInt32] = []
    }

    static func shapes() -> [Shape] {
        let world = Projection.worldPoints(legacy: false)
        func at(_ p: Int) -> SIMD3<Double>? { world[p].map { SIMD3(Double($0.0), Double($0.1), Double($0.2)) } }
        var all: [Shape] = []
        /// The points above are those of the first of each kind; the rest stand the same way in their own places.
        func everywhere(_ object: Int, _ middle: SIMD3<Double>) -> [SIMD2<Double>] {
            let places = Projection.places(of: object)
            return places.map { SIMD2(middle.x + Double($0.x - places[0].x), middle.z + Double($0.z - places[0].z)) }
        }
        for (object, feet, peak) in [(8, [35, 212, 36], 211), (9, [213, 108, 214], 215)] {
            let f = feet.compactMap(at)
            if f.count == 3, let p = at(peak) {
                all.append(hill(feet: f, peak: p))
                all[all.count - 1].places = everywhere(object, p)
            }
        }
        for (object, foot, top) in [(6, 89, 90), (7, 80, 81)] {
            if let f = at(foot), let t = at(top) {
                all.append(tree(height: t.y - f.y, seed: UInt64(foot)))
                all[all.count - 1].places = everywhere(object, f)
            }
        }
        return all
    }

    // MARK: Light and chance

    /// Where the sun stands, as it does over the town and bridge.
    private static let sun = simd_normalize(SIMD3(0.62, 0.66, -0.52))

    private static func colour(_ c: SIMD3<Double>, _ solid: Double = 1) -> SIMD4<UInt8> {
        func byte(_ v: Double) -> UInt8 { UInt8(max(0, min(255, v * 255 + 0.5))) }
        return SIMD4(byte(c.x), byte(c.y), byte(c.z), UInt8(max(1, min(127, solid * 127))))
    }

    private static func mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ t: Double) -> SIMD3<Double> { a + (b - a) * max(0, min(1, t)) }
    private static func smooth(_ a: Double, _ b: Double, _ v: Double) -> Double {
        let t = max(0, min(1, (v - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    private static func chance(_ x: Int, _ z: Int) -> Double {
        var h = UInt64(bitPattern: Int64(x &* 374_761_393 &+ z &* 668_265_263))
        h = (h ^ (h >> 13)) &* 1_274_126_177
        return Double((h ^ (h >> 16)) & 0xFFFF) / 65535
    }

    /// Soft lumps from 0 to 1, one to each unit across.
    private static func lumps(_ x: Double, _ z: Double) -> Double {
        let ix = Int(x.rounded(.down)), iz = Int(z.rounded(.down))
        let fx = x - Double(ix), fz = z - Double(iz), ux = fx * fx * (3 - 2 * fx), uz = fz * fz * (3 - 2 * fz)
        let a = chance(ix, iz), b = chance(ix + 1, iz), c = chance(ix, iz + 1), d = chance(ix + 1, iz + 1)
        return a + (b - a) * ux + (c - a) * uz + (a - b - c + d) * ux * uz
    }

    private static func rough(_ x: Double, _ z: Double) -> Double {
        (lumps(x, z) * 8 + lumps(x * 2.1 + 9, z * 2.1) * 4 + lumps(x * 4.3, z * 4.3 + 5) * 2 + lumps(x * 8.7 + 3, z * 8.7)) / 15
    }

    // MARK: Hills

    private static func hill(feet: [SIMD3<Double>], peak: SIMD3<Double>) -> Shape {
        let rings = 130, spokes = 288
        let legs = feet.map { (angle: atan2($0.z - peak.z, $0.x - peak.x), length: hypot($0.x - peak.x, $0.z - peak.z)) }
        let least = legs.map(\.length).min()!
        /// How far out the hill goes this way: as far as a foot where there is one, and drawn in between them.
        func reach(_ a: Double) -> Double {
            var r = least * 0.86
            for l in legs {
                let away = acos(max(-1, min(1, cos(a - l.angle))))
                r = max(r, least * 0.86 + (l.length - least * 0.86) * pow(max(0, cos(min(away, .pi / 2))), 2))
            }
            return r
        }
        func height(_ x: Double, _ z: Double) -> Double {
            let d = hypot(x, z)
            let t = d / reach(atan2(z, x))
            guard t < 1 else { return 0 }
            let rise = 0.55 * (1 - t) * (1 - t) * (1 + 2 * t) + 0.45 * pow(1 - t, 1.35)
            // Spurs and gullies down the sides, none at the very top or along the bottom
            let sides = smooth(0, 0.22, t) * smooth(1, 0.7, t)
            let cut = (rough(x / 210 + 40, z / 210 + 17) - 0.5) * 0.42 * sides
            return peak.y * max(0, rise * (1 + cut * 1.5) + cut * 0.10)
        }

        var s = Shape(farthest: 46000)
        for i in 0 ... rings {
            for k in 0 ..< spokes {
                let a = Double(k) / Double(spokes) * 2 * .pi, t = Double(i) / Double(rings), d = t * reach(a)
                let x = cos(a) * d, z = sin(a) * d, y = height(x, z), e = 3.0
                let n = simd_normalize(SIMD3(height(x - e, z) - height(x + e, z), 2 * e, height(x, z - e) - height(x, z + e)))
                let high = y / peak.y, steep = 1 - n.y
                let patch = rough(x / 95 + 3, z / 95 + 61), fine = rough(x / 17 + 8, z / 17)
                var c = mix(SIMD3(0.27, 0.47, 0.19), SIMD3(0.40, 0.52, 0.24), patch * 1.5 - 0.25)
                c = mix(c, SIMD3(0.45, 0.46, 0.27), smooth(0.35, 0.85, high + (patch - 0.5) * 0.5))       // dry upland grass
                c = mix(c, SIMD3(0.38, 0.31, 0.27), smooth(0.56, 0.70, rough(x / 130 + 70, z / 130)) * smooth(0.15, 0.4, high) * 0.7)  // heather
                c = mix(c, SIMD3(0.20, 0.34, 0.15), smooth(0.60, 0.68, rough(x / 60 + 21, z / 60 + 33)) * smooth(0.5, 0.2, high) * 0.8)  // gorse and scrub
                c = mix(c, SIMD3(0.52, 0.50, 0.46), smooth(0.14, 0.24, steep + (fine - 0.5) * 0.16) * smooth(0.25, 0.6, high) * 0.8)  // bare rock
                let light = 0.52 + 0.66 * max(0, simd_dot(simd_normalize(SIMD3(n.x * 1.5, n.y, n.z * 1.5)), sun))
                let tufts = rough(x / 5.5 + 31, z / 5.5 + 12)
                c *= light * (0.76 + 0.24 * fine + 0.26 * tufts)
                s.vertices.append(Vertex(x: Float(x), y: Float(y), z: Float(z), colour: colour(c, smooth(1, 0.80, t))))
            }
        }
        for i in 0 ..< rings {
            for k in 0 ..< spokes {
                let a = UInt32(i * spokes + k), b = UInt32(i * spokes + (k + 1) % spokes), r = UInt32(spokes)
                s.solid += [a, b, a + r, b, b + r, a + r]
            }
        }
        return s
    }

    // MARK: Trees

    private static func tree(height: Double, seed: UInt64) -> Shape {
        var rng = SeededNumbers(seed), s = Shape(farthest: 16000)
        func add(_ p: SIMD3<Double>, _ c: SIMD3<Double>, _ solid: Double = 1) -> UInt32 {
            s.vertices.append(Vertex(x: Float(p.x), y: Float(p.y), z: Float(p.z), colour: colour(c, solid)))
            return UInt32(s.vertices.count - 1)
        }

        // Its shadow, thrown away from the sun
        let across = height * 0.62, away = SIMD3(-sun.x, 0, -sun.z) / sun.y * height * 0.5
        let middle = add(SIMD3(away.x, 0, away.z), SIMD3(0.03, 0.07, 0.03), 0.62)
        var rims: [[UInt32]] = []
        for (r, dark) in [(0.6, 0.55), (1.0, 0.0)] {
            rims.append((0 ..< 28).map { k in
                let a = Double(k) / 28 * 2 * .pi, w = r * (0.9 + 0.2 * lumps(Double(k) * 0.7, Double(seed)))
                let along = simd_normalize(away), side = SIMD3(-along.z, 0, along.x)
                return add(SIMD3(away.x, 0, away.z) + along * cos(a) * across * 1.15 * w + side * sin(a) * across * w, SIMD3(0.03, 0.07, 0.03), dark)
            })
        }
        for k in 0 ..< 28 {
            let n = (k + 1) % 28
            s.flat += [middle, rims[0][k], rims[0][n], rims[0][k], rims[1][k], rims[1][n], rims[0][k], rims[1][n], rims[0][n]]
        }

        // The trunk and three boughs, where the BBC has them
        func limb(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ ra: Double, _ rb: Double) {
            let along = simd_normalize(b - a), u = simd_normalize(simd_cross(along, SIMD3(0.3, 0.2, 0.9))), v = simd_cross(along, u)
            var rows: [[UInt32]] = []
            for (p, r) in [(a, ra), (b, rb)] {
                rows.append((0 ..< 9).map { k in
                    let g = Double(k) / 9 * 2 * .pi, n = u * cos(g) + v * sin(g)
                    return add(p + n * r, SIMD3(0.34, 0.27, 0.20) * (0.5 + 0.7 * max(0, simd_dot(n, sun))))
                })
            }
            for k in 0 ..< 9 { let n = (k + 1) % 9; s.solid += [rows[0][k], rows[0][n], rows[1][k], rows[0][n], rows[1][n], rows[1][k]] }
        }
        let spread = height * 0.40
        limb(.zero, SIMD3(0, height * 0.62, 0), height * 0.050, height * 0.025)
        var clumps: [(SIMD3<Double>, Double)] = [(SIMD3(0, height * 0.70, 0), height * 0.30), (SIMD3(0, height * 0.52, 0), height * 0.30)]
        for k in 0 ..< 6 {
            let a = Double(k) / 6 * 2 * .pi + rng.next() * 0.6, y = height * (0.42 + 0.20 * rng.next())
            let tip = SIMD3(cos(a) * spread * 0.72, y, sin(a) * spread * 0.72)
            if k % 2 == 0 { limb(SIMD3(0, height * 0.25, 0), tip, height * 0.026, height * 0.010) }
            clumps.append((tip, height * (0.17 + 0.05 * rng.next())))
        }

        // Leaves over dark clumps
        func lit(_ p: SIMD3<Double>, _ n: SIMD3<Double>) -> Double {
            (0.42 + 0.30 * p.y / height) + 0.62 * max(0, simd_dot(n, sun))
        }
        for (c, r) in clumps {
            for _ in 0 ..< 850 {
                let y = rng.next() * 2 - 1, g = rng.next() * 2 * .pi, w = (1 - y * y).squareRoot()
                let n = SIMD3(w * cos(g), y, w * sin(g))
                let p = c + n * r * (0.80 + 0.26 * rng.next())
                if clumps.contains(where: { $0.1 != r && simd_distance($0.0, p) < $0.1 * 0.72 }) { continue }
                let u = simd_normalize(simd_cross(n, SIMD3(rng.next() - 0.5, rng.next() - 0.5, rng.next() - 0.5) + SIMD3(0.01, 0, 0)))
                let v = simd_normalize(simd_cross(n, u) + n * (rng.next() - 0.5)), size = height * (0.022 + 0.018 * rng.next())
                let green = mix(SIMD3(0.22, 0.38, 0.13), SIMD3(0.42, 0.55, 0.20), rng.next()) * lit(p, n)
                let i = add(p + u * size, green), j = add(p + v * size, green), k = add(p - u * size, green), l = add(p - v * size, green)
                s.solid += [i, j, k, i, k, l]
            }
            let first = UInt32(s.vertices.count)
            for i in 0 ... 8 { for k in 0 ..< 14 {
                let a = Double(i) / 8 * .pi, g = Double(k) / 14 * 2 * .pi, n = SIMD3(sin(a) * cos(g), cos(a), sin(a) * sin(g))
                _ = add(c + n * r * 0.82, SIMD3(0.16, 0.28, 0.10) * lit(c, n))
            } }
            for i in 0 ..< 8 { for k in 0 ..< 14 {
                let a = first + UInt32(i * 14 + k), b = first + UInt32(i * 14 + (k + 1) % 14)
                s.solid += [a, b, a + 14, b, b + 14, a + 14]
            } }
        }
        return s
    }
}

/// The same run of numbers from 0 to 1 every time.
private struct SeededNumbers {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 40) / Double(1 << 24)
    }
}
