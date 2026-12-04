import AVFoundation
import AviatorCore

/// Plays the synthesised sounds: one looping player per engine RPM band (BBC and Hi-Res
/// sets) and a small pool of players per effect. Ported from RUST/src/sound.rs and the
/// audio half of RUST/src/macos_bridge.m.
final class Audio {
    var enabled = true
    let volume: Float = 0.70
    private(set) var hiresMode = false
    private var bbcEngine: [AVAudioPlayer?] = []
    private var hiresEngine: [AVAudioPlayer?] = []
    private var effects: [String: [AVAudioPlayer]] = [:]
    private var cursor: [String: Int] = [:]
    private var band = -1
    private var stallCooldown = 0.0
    private var gforceCooldown = 0.0
    private var fadingOut = Set<ObjectIdentifier>()

    init(enabled: Bool = true) {
        self.enabled = enabled
        guard enabled else { return }
        let n = SoundSynth.rpmBands
        for b in 0..<n {
            let pct = Double(b) / Double(n - 1), spd = pct * 350
            bbcEngine.append(Audio.player(SoundSynth.engineBBC(throttle: pct, speed: spd), loop: true))
            hiresEngine.append(Audio.player(SoundSynth.engineHiRes(throttle: pct, speed: spd), loop: true))
        }
        func fx(_ name: String, _ s: [Int16]) {
            effects[name] = (0..<3).compactMap { _ in Audio.player(s, loop: false) }
            cursor[name] = 0
        }
        fx("gunfire", SoundSynth.gunfire())
        fx("alien", SoundSynth.alienExplosion())
        fx("crash", SoundSynth.crash())
        fx("stall", SoundSynth.stall())
        fx("gforce", SoundSynth.gForce())
        fx("touchdown", SoundSynth.touchdown())
        fx("score", SoundSynth.score())
    }

    private static func player(_ samples: [Int16], loop: Bool) -> AVAudioPlayer? {
        guard let p = try? AVAudioPlayer(data: SoundSynth.wav(samples)) else { return nil }
        p.numberOfLoops = loop ? -1 : 0
        p.volume = 0.55
        p.prepareToPlay()
        return p
    }

    private func enginePlayer(_ b: Int) -> AVAudioPlayer? {
        guard b >= 0 else { return nil }
        let set = hiresMode ? hiresEngine : bbcEngine
        return b < set.count ? set[b] : nil
    }

    private func start(_ p: AVAudioPlayer?, _ vol: Float) {
        guard let p else { return }
        if p.isPlaying { p.stop() }
        p.volume = vol
        p.currentTime = 0
        p.play()
    }

    private static let fade: TimeInterval = 0.06

    /// Fades an engine loop in, so a band change doesn't click.
    private func fadeIn(_ p: AVAudioPlayer?, _ vol: Float) {
        guard let p else { return }
        fadingOut.remove(ObjectIdentifier(p))
        if !p.isPlaying {
            p.volume = 0
            p.play()
        }
        p.setVolume(vol, fadeDuration: Audio.fade)
    }

    /// Fades an engine loop out, then stops it (unless it was picked up again meanwhile).
    private func fadeOut(_ p: AVAudioPlayer?) {
        guard let p, p.isPlaying else { return }
        let id = ObjectIdentifier(p)
        fadingOut.insert(id)
        p.setVolume(0, fadeDuration: Audio.fade)
        DispatchQueue.main.asyncAfter(deadline: .now() + Audio.fade + 0.02) { [weak self, weak p] in
            guard let self, let p, self.fadingOut.contains(id) else { return }
            self.fadingOut.remove(id)
            p.stop()
        }
    }

    func setHires(_ on: Bool) {
        guard hiresMode != on else { return }
        let old = enginePlayer(band)
        hiresMode = on
        if band >= 0 {
            fadeOut(old)
            fadeIn(enginePlayer(band), volume * 0.55)
        }
    }

    func setEngine(band newBand: Int) {
        guard enabled else { stopEngine(); return }
        let b = min(max(newBand, 0), SoundSynth.rpmBands - 1)
        let vol = volume * 0.55
        if b != band {
            fadeOut(enginePlayer(band))
            band = b
            fadeIn(enginePlayer(band), vol)
        } else if let p = enginePlayer(band), !p.isPlaying || fadingOut.contains(ObjectIdentifier(p)) {
            fadeIn(p, vol)
        }
    }

    func stopEngine() {
        if band >= 0 {
            fadeOut(enginePlayer(band))
            band = -1
        }
    }

    func play(_ name: String) {
        guard enabled, let pool = effects[name], !pool.isEmpty else { return }
        let i = (cursor[name] ?? 0) % pool.count
        cursor[name] = (i + 1) % pool.count
        start(pool[i], volume)
    }

    func stall() {
        guard enabled, stallCooldown <= 0 else { return }
        play("stall")
        stallCooldown = 0.20
    }

    func gForce() {
        guard enabled, gforceCooldown <= 0 else { return }
        play("gforce")
        gforceCooldown = 0.35
    }

    func updateCooldowns(_ dt: Double) {
        stallCooldown = max(stallCooldown - dt, 0)
        gforceCooldown = max(gforceCooldown - dt, 0)
    }

    /// Silences everything (pause, losing focus): the engine resumes on the next frame it runs.
    func silence() { stopEngine() }
}
