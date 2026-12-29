import AviatorCore
import Foundation
import simd

/// The camera that flies behind the Spitfire, for the picture in the corner of the Hi-Res view. It keeps its distance, comes round after
/// the aircraft a little late, so that a turn or a climb shows, and stays level where it can, so that a bank does.
final class ChaseCamera {
    struct Axes { var right: SIMD3<Double>, up: SIMD3<Double>, ahead: SIMD3<Double> }

    /// The Spitfire, as SceneryRenderer is to draw it.
    struct Aircraft {
        /// The middle of its propeller's axis, in the world
        var origin: SIMD3<Double>, axes: Axes
        /// 0 with the wheels up, to 1 with them down
        var wheels: Double
        var engineOn: Bool
    }

    /// Game units to a metre, as in the model.
    private static let metre = 4 / 0.3048
    /// Where a wheel meets the ground, from the aircraft's origin, and how far its nose is up with the tail wheel down as well.
    private static let contact = SIMD3(0, -1.734, 1.30) * metre, sitting = 0.241
    /// The pilot's height above the ground when parked, in the game.
    private static let parked = 10.0
    private static let behind = 258.0, above = 70.0, lowest = 14.0

    private let eye = FlightModel()
    private var ahead = SIMD3(0.0, 0, 1), up = SIMD3(0.0, 1, 0)
    private var wheels = 1.0, tail = 0.0, lift = 0.0
    private var last: SIMD3<Double>?

    private static func axes(_ f: FlightModel) -> Axes {
        let m = f.matrices.m1
        return Axes(right: SIMD3(m[0], m[1], m[2]), up: SIMD3(m[3], m[4], m[5]), ahead: SIMD3(m[6], m[7], m[8]))
    }
    private static func place(_ f: FlightModel) -> SIMD3<Double> { SIMD3(Double(f.xPlane), Double(f.yPlane), Double(f.zPlane)) }

    /// Keeps up with the flight, this many seconds on. After a jump, such as a new flight, it is behind the aircraft at once.
    func follow(_ f: FlightModel, _ dt: Double) {
        let here = Self.place(f), body = Self.axes(f)
        let jumped = last.map { simd_distance($0, here) > 300 } ?? true
        last = here
        func part(_ rate: Double) -> Double { jumped ? 1 : 1 - exp(-dt * rate) }

        // Round towards where the aircraft points, and then level, unless that is nearly straight up or down, or the aircraft is on
        // its back: so it goes right round a loop with it
        let to = ahead + (body.ahead - ahead) * part(3.2)
        if jumped || simd_length(to) < 0.05 { ahead = body.ahead } else { ahead = simd_normalize(to) }
        up -= ahead * simd_dot(up, ahead)
        up = simd_length(up) > 0.01 ? simd_normalize(up) : body.up
        let level = SIMD3(0.0, 1, 0) - ahead * ahead.y, flat = simd_length(level)
        if flat > 0.05 {
            let want = level / flat, angle = atan2(simd_dot(simd_cross(up, want), ahead), simd_dot(up, want)), turn = angle * part(2.2 * flat * max(0, min(1, body.up.y * 2 + 0.2)))
            up = up * cos(turn) + simd_cross(ahead, up) * sin(turn)
        }

        let down = f.ucStatus == 1 ? 1.0 : 0.0
        wheels = jumped ? down : wheels + max(-dt / 1.6, min(dt / 1.6, down - wheels))
        // Slow on the ground it sits on its tail wheel, though the pilot's view stays level
        let slow = max(0, min(1, (65 - Projection.airspeed(f)) / 35))
        tail += ((f.onGround != 0 && f.ucStatus == 1 ? Self.sitting * slow * slow * (3 - 2 * slow) : 0) - tail) * part(2.5)
        let sat = Self.seated(body, tail)
        let bottom = sat.up.y * Self.contact.y + sat.ahead.y * Self.contact.z
        if f.onGround != 0 { lift = -bottom - here.y } else { lift += (-Self.contact.y - Self.parked - lift) * part(4) }
    }

    /// The aircraft's axes with its nose at least this far up.
    private static func seated(_ a: Axes, _ least: Double) -> Axes {
        let more = max(0, least - asin(max(-1, min(1, a.ahead.y))))
        return least < 0.001 ? a : Axes(right: a.right, up: a.up * cos(more) - a.ahead * sin(more), ahead: a.ahead * cos(more) + a.up * sin(more))
    }

    /// A flight as the camera sees it, looked at from the camera's place, and the Spitfire in it.
    func shot(of f: FlightModel) -> (FlightModel, Aircraft) {
        if last == nil { follow(f, 0) }
        var origin = Self.place(f)
        origin.y += lift
        var from = origin - ahead * Self.behind + up * Self.above
        from.y = max(from.y, Self.lowest)
        let look = simd_normalize(origin + up * 34 - from), top = simd_normalize(up - look * simd_dot(up, look)), right = simd_cross(top, look)

        // The game keeps places in whole units, so the aircraft moves by what is left over, and stays steady in the picture
        let whole = SIMD3(from.x.rounded(), from.y.rounded(), from.z.rounded())
        (eye.xPlane, eye.yPlane, eye.zPlane) = (Int(whole.x), Int(whole.y), Int(whole.z))
        eye.matrices.m1 = [right.x, right.y, right.z, top.x, top.y, top.z, look.x, look.y, look.z]
        eye.yPlaneAngle = Int((atan2(look.x, look.z) / (2 * .pi) * 65536).rounded()) & 0xFFFF
        (eye.bullets, eye.aliens, eye.themeActive) = (f.bullets, f.aliens, f.themeActive)
        return (eye, Aircraft(origin: origin + whole - from, axes: Self.seated(Self.axes(f), tail), wheels: wheels, engineOn: f.engineStatus == 1))
    }
}
