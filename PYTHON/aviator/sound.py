"""
Procedural 1983 BBC Micro SN76489 Sound Chip Synthesiser for Acornsoft Aviator.

Synthesises authentic square-wave, pitch-enveloped & LFSR noise audio in memory
matching the BBC Model B Aviator disassembly:
- Merlin XII V12 Engine Sound (Envelope 1 harmonic rumble + prop-wash choppiness)
- Twin Browning .303 Machine Gun bursts (Envelope 2 pitch-decay staccato)
- Alien Explosion / Disintegration (Sound #2, Envelope 2 at pitch 220)
- High G-Force Wing Strain Audio Warning (Sound #3)
- Aerodynamic Stall Warning Horn (Sound #4)
- Crash / Ground Impact Crunch (Sound #5)
- Touchdown Wheel Scrub Chime
"""

from __future__ import annotations
import array
import math
import random
from typing import Dict, List, Optional
import pygame


class BBCSoundSystem:
    """Synthesises and plays BBC Model B SN76489 sound effects for Aviator."""

    SAMPLE_RATE = 22050
    NUM_RPM_BANDS = 32

    def __init__(self, enabled: bool = True) -> None:
        self.enabled = enabled
        self.volume: float = 0.70
        self.ready = False
        self._sounds: Dict[str, pygame.mixer.Sound] = {}
        self._engine_bands: List[pygame.mixer.Sound] = []
        self._engine_channel: Optional[pygame.mixer.Channel] = None
        self._current_band_idx: int = -1
        self._stall_cooldown: float = 0.0
        self._gforce_cooldown: float = 0.0

        try:
            if not pygame.mixer.get_init():
                pygame.mixer.init(frequency=self.SAMPLE_RATE, size=-16, channels=1, buffer=512)
            pygame.mixer.set_num_channels(8)
            self._engine_channel = pygame.mixer.Channel(0)
            self.ready = True
            self._build_all_sounds()
        except Exception:
            self.ready = False

    def _make_sound(self, samples: array.array) -> pygame.mixer.Sound:
        return pygame.mixer.Sound(buffer=samples.tobytes())

    def _synth_engine_loop(self, throttle_pct: float, speed_mph: float) -> pygame.mixer.Sound:
        """
        Synthesises a seamless looping SN76489 Merlin XII Spitfire engine sound
        combining fundamental cylinder pulses, 2nd harmonic, and propeller wash noise.
        """
        base_freq = 42.0 + (throttle_pct * 70.0) + (min(400.0, speed_mph) * 0.12)
        cycles = max(4, int(round(base_freq * 0.16)))
        num_samples = max(256, int(round((cycles / base_freq) * self.SAMPLE_RATE)))
        buf = array.array("h", [0] * num_samples)
        rng = random.Random(int(base_freq * 100))
        noise_val = 1.0

        duty = 0.40 + (0.15 * throttle_pct)
        for i in range(num_samples):
            phase = (i * cycles) / num_samples
            p1 = phase % 1.0
            sq1 = 1.0 if p1 < duty else -1.0
            p2 = (phase * 2.0) % 1.0
            sq2 = 1.0 if p2 < 0.5 else -1.0
            p_sub = (phase * 0.5) % 1.0
            sq_sub = 1.0 if p_sub < 0.35 else -1.0

            if i % 7 == 0:
                noise_val = 1.0 if rng.random() > 0.5 else -1.0

            sig = sq1 * 0.50 + sq2 * 0.28 + sq_sub * 0.14 + noise_val * 0.08
            buf[i] = int(max(-32767, min(32767, sig * 0.25 * 32767)))
        return self._make_sound(buf)

    def _synth_gunfire(self) -> pygame.mixer.Sound:
        """Synthesises authentic Aviator Machine Gun sound using Envelope 2."""
        duration = 0.09
        num = int(self.SAMPLE_RATE * duration)
        buf = array.array("h", [0] * num)
        rng = random.Random(42)

        for i in range(num):
            t = i / float(self.SAMPLE_RATE)
            # Pitch sweep down matching Envelope 2
            f = 480.0 * max(0.2, (1.0 - t / duration))
            phase = (t * f) % 1.0
            sq = 1.0 if phase < 0.5 else -1.0
            noise = (rng.random() * 2.0 - 1.0)
            env = max(0.0, 1.0 - (t / duration) ** 1.5)
            sig = (sq * 0.6 + noise * 0.4) * env
            buf[i] = int(max(-32767, min(32767, sig * 0.45 * 32767)))
        return self._make_sound(buf)

    def _synth_alien_explosion(self) -> pygame.mixer.Sound:
        """Synthesises alien disintegration sound (Sound #2, pitch 220)."""
        duration = 0.28
        num = int(self.SAMPLE_RATE * duration)
        buf = array.array("h", [0] * num)
        rng = random.Random(1234)

        for i in range(num):
            t = i / float(self.SAMPLE_RATE)
            # Upward chirp then white noise burst
            f = 600.0 + (1200.0 * (1.0 - t / duration))
            phase = (t * f) % 1.0
            sq = 1.0 if phase < 0.5 else -1.0
            noise = (rng.random() * 2.0 - 1.0)
            env = max(0.0, 1.0 - (t / duration))
            sig = (sq * 0.45 + noise * 0.55) * env
            buf[i] = int(max(-32767, min(32767, sig * 0.50 * 32767)))
        return self._make_sound(buf)

    def _synth_crash(self) -> pygame.mixer.Sound:
        """Synthesises crash impact crunch (Sound #5)."""
        duration = 0.65
        num = int(self.SAMPLE_RATE * duration)
        buf = array.array("h", [0] * num)
        rng = random.Random(999)

        for i in range(num):
            t = i / float(self.SAMPLE_RATE)
            noise = (rng.random() * 2.0 - 1.0)
            low_pulse = math.sin(2.0 * math.pi * 55.0 * t)
            env = max(0.0, (1.0 - t / duration) ** 0.8)
            sig = (noise * 0.75 + low_pulse * 0.25) * env
            buf[i] = int(max(-32767, min(32767, sig * 0.65 * 32767)))
        return self._make_sound(buf)

    def _synth_beep(self, freq: float, duration: float, volume: float = 0.35) -> pygame.mixer.Sound:
        """Synthesises crisp square-wave beep for stall / g-force / score notifications."""
        num = int(self.SAMPLE_RATE * duration)
        buf = array.array("h", [0] * num)
        for i in range(num):
            t = i / float(self.SAMPLE_RATE)
            sq = 1.0 if ((t * freq) % 1.0) < 0.5 else -1.0
            env = 1.0 if t < (duration - 0.01) else max(0.0, (duration - t) / 0.01)
            buf[i] = int(max(-32767, min(32767, sq * env * volume * 32767)))
        return self._make_sound(buf)

    def _build_all_sounds(self) -> None:
        if not self.ready:
            return
        # Pre-render 32 engine RPM bands
        for b in range(self.NUM_RPM_BANDS):
            pct = b / float(self.NUM_RPM_BANDS - 1)
            spd = pct * 350.0
            self._engine_bands.append(self._synth_engine_loop(pct, spd))

        self._sounds["gunfire"] = self._synth_gunfire()
        self._sounds["alien_explosion"] = self._synth_alien_explosion()
        self._sounds["crash"] = self._synth_crash()
        self._sounds["stall"] = self._synth_beep(220.0, 0.08, 0.35)
        self._sounds["gforce"] = self._synth_beep(440.0, 0.18, 0.40)
        self._sounds["touchdown"] = self._synth_beep(140.0, 0.06, 0.30)
        self._sounds["score"] = self._synth_beep(880.0, 0.12, 0.30)

    def update_engine(self, engine_on: bool, throttle_pct: float, speed_mph: float, dt: float) -> None:
        """Update continuous engine sound loop based on throttle and airspeed."""
        if not self.ready or not self.enabled or not engine_on:
            if self._engine_channel is not None and self._engine_channel.get_busy():
                self._engine_channel.stop()
            self._current_band_idx = -1
            return

        clamped = max(0.0, min(1.0, throttle_pct))
        band_idx = int(clamped * (self.NUM_RPM_BANDS - 1))

        if band_idx != self._current_band_idx and self._engine_channel is not None:
            self._current_band_idx = band_idx
            snd = self._engine_bands[band_idx]
            snd.set_volume(self.volume * 0.55)
            self._engine_channel.play(snd, loops=-1)

    def play_gunfire(self) -> None:
        if not self.ready or not self.enabled:
            return
        snd = self._sounds.get("gunfire")
        if snd is not None:
            snd.set_volume(self.volume * 0.70)
            snd.play()

    def play_alien_explosion(self) -> None:
        if not self.ready or not self.enabled:
            return
        snd = self._sounds.get("alien_explosion")
        if snd is not None:
            snd.set_volume(self.volume * 0.85)
            snd.play()

    def play_crash(self) -> None:
        if not self.ready or not self.enabled:
            return
        snd = self._sounds.get("crash")
        if snd is not None:
            snd.set_volume(self.volume * 0.95)
            snd.play()

    def play_stall_warning(self, dt: float = 0.016) -> None:
        if not self.ready or not self.enabled:
            return
        self._stall_cooldown -= dt
        if self._stall_cooldown <= 0.0:
            snd = self._sounds.get("stall")
            if snd is not None:
                snd.set_volume(self.volume * 0.50)
                snd.play()
            self._stall_cooldown = 0.20

    def play_gforce_warning(self, dt: float = 0.016) -> None:
        if not self.ready or not self.enabled:
            return
        self._gforce_cooldown -= dt
        if self._gforce_cooldown <= 0.0:
            snd = self._sounds.get("gforce")
            if snd is not None:
                snd.set_volume(self.volume * 0.55)
                snd.play()
            self._gforce_cooldown = 0.35

    def play_touchdown(self) -> None:
        if not self.ready or not self.enabled:
            return
        snd = self._sounds.get("touchdown")
        if snd is not None:
            snd.set_volume(self.volume * 0.45)
            snd.play()

    def play_score(self) -> None:
        if not self.ready or not self.enabled:
            return
        snd = self._sounds.get("score")
        if snd is not None:
            snd.set_volume(self.volume * 0.45)
            snd.play()

    def stop_all(self) -> None:
        if not self.ready:
            return
        pygame.mixer.stop()
        self._current_band_idx = -1

    def toggle_sound(self) -> bool:
        self.enabled = not self.enabled
        if not self.enabled:
            self.stop_all()
        return self.enabled

    def toggle_engine_sound(self, running: bool) -> None:
        if not running:
            self.stop_engine()
        else:
            self.set_engine_rpm(5, running=True)

    def stop_engine(self) -> None:
        """Stop engine sound loop."""
        if not self.ready:
            return
        if self._engine_channel is not None and self._engine_channel.get_busy():
            self._engine_channel.stop()
        self._current_band_idx = -1

    def reset_engine_sound(self) -> None:
        self.stop_engine()

    def set_engine_rpm(self, rpm: int, running: bool = True) -> None:
        throttle_pct = min(1.0, max(0.0, rpm / 31.0))
        speed_mph = throttle_pct * 300.0
        self.update_engine(running, throttle_pct, speed_mph, dt=0.016)

    def play_score_chime(self) -> None:
        self.play_score()

    def play_g_force_beep(self) -> None:
        self.play_gforce_warning(0.016)


# Class alias matching naming conventions
AviatorSoundSystem = BBCSoundSystem

