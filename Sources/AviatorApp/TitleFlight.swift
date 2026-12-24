import AviatorCore
import Foundation

/// The flight behind the title page: the Spitfire passes over the runway, the town and the lake in turn, on fixed
/// courses, so it can't crash, score or save anything.
final class TitleFlight {
    private struct Leg {
        var x: Double, y: Double, z: Double
        /// Heading and pitch in the game's angles, 65536 to a full turn
        var heading: Double, pitch: Double
        /// World units a second, along the heading and up
        var speed: Double, climb: Double
        var seconds: Double
    }

    private static let legs = [
        // Acornsville, from the north-east
        Leg(x: 4100, y: 640, z: 4610, heading: 39321, pitch: -800, speed: 115, climb: -11, seconds: 20),
        // Up the lake to the suspension bridge
        Leg(x: 19960, y: 175, z: 31700, heading: 0, pitch: -360, speed: 110, climb: -2, seconds: 20),
    ]

    let session = Session(recordsURL: nil)
    private var leg = 0
    private(set) var time = 0.0

    init() {
        session.bannerMessage = ""
        session.bannerTimer = 0
        session.flight.scoreBanner = ""
        session.flight.scoreDisplayTimer = 0
        place()
    }

    func step(_ dt: Double) {
        time += dt
        if time > Self.legs[leg].seconds {
            time = 0
            leg = (leg + 1) % Self.legs.count
        }
        place()
    }

    /// Moves to a moment of a leg, for the pictures.
    func jump(leg: Int, time: Double) {
        self.leg = leg
        self.time = time
        place()
    }

    private func place() {
        let l = Self.legs[leg], f = session.flight, turn = l.heading / 65536 * 2 * .pi
        f.xPlane = Int(l.x + sin(turn) * l.speed * time)
        f.yPlane = Int(l.y + l.climb * time)
        f.zPlane = Int(l.z + cos(turn) * l.speed * time)
        func angle(_ a: Double) -> Int { Int(a.rounded()) & 0xFFFF }
        f.yPlaneAngle = angle(l.heading)
        f.xPlaneAngle = angle(l.pitch + 90 * sin(time * 0.9))
        f.zPlaneAngle = angle(420 * sin(time * 0.55))
        f.engineStatus = 1
        f.throttle = 920
        f.engineRpm = 23
        f.ucStatus = 0
        f.brakesStatus = 0
        f.onGround = 0
        (f.xVelocityP, f.yVelocityP, f.zVelocityP) = (0, Int(l.climb * 8), 3800)
        f.updateMatrices()
    }
}
