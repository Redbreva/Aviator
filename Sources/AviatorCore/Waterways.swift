// The lake and river as the Hi-Res view draws them: smooth banks through the places where the BBC's
// map has corners. The BBC display keeps the map's own straight lines.

import Foundation

public enum Waterways {
    public typealias Point = SIMD2<Double>

    /// Round the lake from the west side of the bridge to the east side, where it opens into the river.
    public static let lake: [Point] = makeLake()
    /// The river's two banks from the bridge to its source, level with each other all the way.
    public static let river: [(left: Point, right: Point)] = makeRiver()

    /// Between these the water runs straight, along the bridge's stone banks.
    static let straight = (from: 34300.0, to: 34576.0)
    /// About how far apart the points along a bank are
    private static let step = 120.0

    private static func corners(_ ids: [Int]) -> [Point] {
        let world = Projection.worldPoints(legacy: false)
        return ids.compactMap { world[$0].map { Point(Double($0.0), Double($0.2)) } }
    }

    private static func length(_ p: Point) -> Double { (p.x * p.x + p.y * p.y).squareRoot() }

    /// A curve through all the points but the first and last, which only give it its direction at each end.
    /// Each point comes with how far along it is: 1.5 is half way from the second to the third.
    private static func curve(_ p: [Point]) -> [(at: Point, along: Double)] {
        var out: [(at: Point, along: Double)] = []
        for i in 1 ..< p.count - 2 {
            let (a, b, c, d) = (p[i - 1], p[i], p[i + 1], p[i + 2])
            // Spaced by the root of the distance, so that short stretches beside long ones make no loops
            let t1 = length(b - a).squareRoot(), t2 = t1 + length(c - b).squareRoot(), t3 = t2 + length(d - c).squareRoot()
            let n = max(1, Int((length(c - b) / step).rounded(.up)))
            for k in 0 ..< n {
                let t = t1 + (t2 - t1) * Double(k) / Double(n)
                func mix(_ u: Point, _ v: Point, _ tu: Double, _ tv: Double) -> Point { u * ((tv - t) / (tv - tu)) + v * ((t - tu) / (tv - tu)) }
                let ab = mix(a, b, 0, t1), bc = mix(b, c, t1, t2), cd = mix(c, d, t2, t3)
                out.append((mix(mix(ab, bc, 0, t2), mix(bc, cd, t1, t3), t1, t2), Double(i - 1) + Double(k) / Double(n)))
            }
        }
        out.append((p[p.count - 2], Double(p.count - 3)))
        return out
    }

    /// How far to the side the water strays from the plain curve, this far along it: nothing near the bridge.
    private static func wander(_ along: Double, _ size: Double, _ start: Double) -> Double {
        let ease = min(1, max(0, (start - 500) / 2200))
        return size * ease * ease * (3 - 2 * ease) * (0.62 * sin(along / 410) + 0.38 * sin(along / 173 + 1.9))
    }

    private static func sideways(_ line: [Point], _ i: Int, _ span: Int = 1) -> Point {
        let d = line[min(i + span, line.count - 1)] - line[max(i - span, 0)]
        return Point(-d.y, d.x) / max(length(d), 1e-9)
    }

    private static func makeLake() -> [Point] {
        let shore = corners([57, 58, 59, 114, 115, 116, 113, 112, 111, 61, 60])
        let west = Double(FlightModel.bridgeCenterX - 352), east = Double(FlightModel.bridgeCenterX + 352)
        let line = curve([Point(west, straight.to), Point(west, straight.from)] + shore + [Point(east, straight.from), Point(east, straight.to)]).map(\.at)
        var far = [0.0]
        for (a, b) in zip(line, line.dropFirst()) { far.append(far.last! + length(b - a)) }
        return line.indices.map { line[$0] + sideways(line, $0) * wander(far[$0], 75, min(far[$0], far.last! - far[$0])) }
    }

    private static func makeRiver() -> [(left: Point, right: Point)] {
        let middle = Double(FlightModel.bridgeCenterX)
        // The middle of the stream and half its width at each pair of the map's corners
        var course: [(at: Point, half: Double)] = [(Point(middle, straight.from), 352), (Point(middle, straight.to), 352)]
        let left = corners([62, 64, 66, 119, 68, 70, 117, 72, 74, 76, 78, 101, 102, 105, 107])
        let right = corners([63, 65, 67, 120, 69, 71, 118, 73, 75, 77, 79, 100, 103, 104, 106])
        for (l, r) in zip(left, right) { course.append(((l + r) / 2, length(r - l) / 2)) }
        // Beyond them the map has the one line, which is a brook that comes to nothing
        for (p, half) in zip(corners([109, 110]), [24.0, 5.0]) { course.append((p, half)) }

        let points = course.map(\.at), end = points[points.count - 1]
        let line = curve([Point(middle, straight.from - 300)] + points + [end + (end - points[points.count - 2])])
        let curved = line.map(\.at)
        var far: [Double] = [], plain: [Point] = [], halves: [Double] = []
        for (i, p) in line.enumerated() {
            far.append(i == 0 ? 0 : far[i - 1] + length(p.at - line[i - 1].at))
            let k = min(Int(p.along), course.count - 2), t = p.along - Double(k)
            halves.append(course[k].half + (course[k + 1].half - course[k].half) * t * t * (3 - 2 * t))
            plain.append(p.along <= 1 ? Point(middle, p.at.y) : p.at + sideways(curved, i) * wander(far[i], 80, far[i]))
        }

        // The stream bends round any tree it would have run into, leaving dry ground about the roots
        for object in [6, 7] {
            for place in Projection.places(of: object) {
                let tree = Point(Double(place.x + 30), Double(place.z + 30))
                let near = plain.indices.min { length(plain[$0] - tree) < length(plain[$1] - tree) }!
                let away = plain[near] - tree, short = halves[near] + 90 - length(away)
                guard short > 0 else { continue }
                for i in plain.indices where line[i].along > 1 {
                    let t = max(0, 1 - abs(far[i] - far[near]) / 1400)
                    plain[i] += away / length(away) * short * t * t * (3 - 2 * t)
                }
            }
        }

        var banks: [(left: Point, right: Point)] = []
        for i in plain.indices {
            let s = line[i].along <= 1 ? Point(-1, 0) : sideways(plain, i, 2)
            var b = (left: plain[i] + s * halves[i], right: plain[i] - s * halves[i])
            // On the inside of a tight bend the bank waits rather than doubling back
            if let last = banks.last {
                let on = plain[i] - plain[i - 1]
                if ((b.left - last.left) * on).sum() < 0 { b.left = last.left }
                if ((b.right - last.right) * on).sum() < 0 { b.right = last.right }
            }
            banks.append(b)
        }
        return banks
    }
}
