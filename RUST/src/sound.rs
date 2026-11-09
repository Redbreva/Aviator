//! Procedural 1983 BBC Micro SN76489 Sound Chip Synthesiser & Hi-Res Merlin V12 Engine Audio for Aviator.
//!
//! Synthesises authentic audio in memory matching the BBC Model B Aviator disassembly:
//! - Merlin XII V12 Engine Sound across 32 RPM bands (Authentic BBC SN76489 square/LFSR
//!   in BBC mode, and deep multi-harmonic acoustic V12 in Hi-Res mode).
//! - Twin Browning .303 Machine Gun bursts (Envelope 2 pitch-decay staccato).
//! - Alien Explosion / Disintegration (Sound #2, Envelope 2 at pitch 220).
//! - High G-Force Wing Strain Audio Warning (Sound #3).
//! - Aerodynamic Stall Warning Horn (Sound #4).
//! - Crash / Ground Impact Crunch (Sound #5).
//! - Touchdown Wheel Scrub Chime & Score notifications.

#![allow(dead_code)]

use std::collections::HashMap;
use std::f64::consts::PI;

#[cfg(target_os = "macos")]
extern "C" {
    fn bbc_audio_register(sound_id: i32, wav_data: *const u8, wav_len: i32, looping: i32);
    fn bbc_audio_play(sound_id: i32, volume: f32);
    fn bbc_audio_set_volume(sound_id: i32, volume: f32);
    fn bbc_audio_is_playing(sound_id: i32) -> i32;
    fn bbc_audio_stop(sound_id: i32);
}

pub struct AviatorSoundSystem {
    pub enabled: bool,
    pub volume: f32,
    pub hires_mode: bool,
    sound_ids: HashMap<&'static str, i32>,
    current_band_idx: i32,
    stall_cooldown: f64,
    gforce_cooldown: f64,
}

impl AviatorSoundSystem {
    pub const SAMPLE_RATE: u32 = 22050;
    pub const NUM_RPM_BANDS: usize = 32;
    pub const HIRES_RPM_OFFSET: i32 = 32;

    pub fn new(enabled: bool) -> Self {
        let mut sys = Self {
            enabled,
            volume: 0.70,
            hires_mode: false,
            sound_ids: HashMap::new(),
            current_band_idx: -1,
            stall_cooldown: 0.0,
            gforce_cooldown: 0.0,
        };
        if enabled {
            sys.build_all_sounds();
        }
        sys
    }

    fn register(&mut self, name: &'static str, id: i32, wav_bytes: &[u8], looping: bool) {
        self.sound_ids.insert(name, id);
        #[cfg(target_os = "macos")]
        unsafe {
            bbc_audio_register(
                id,
                wav_bytes.as_ptr(),
                wav_bytes.len() as i32,
                if looping { 1 } else { 0 },
            );
        }
    }

    fn build_all_sounds(&mut self) {
        // 1. Pre-render 32 Engine RPM bands for BBC Mode (IDs 0..31)
        for b in 0..Self::NUM_RPM_BANDS {
            let pct = b as f64 / (Self::NUM_RPM_BANDS - 1) as f64;
            let spd = pct * 350.0;
            let wav_bbc = Self::synth_engine_loop_bbc(pct, spd);
            let id = b as i32;
            #[cfg(target_os = "macos")]
            unsafe {
                bbc_audio_register(id, wav_bbc.as_ptr(), wav_bbc.len() as i32, 1);
            }
        }

        // 2. Pre-render 32 Engine RPM bands for Hi-Res Mode (IDs 32..63)
        for b in 0..Self::NUM_RPM_BANDS {
            let pct = b as f64 / (Self::NUM_RPM_BANDS - 1) as f64;
            let spd = pct * 350.0;
            let wav_hires = Self::synth_engine_loop_hires(pct, spd);
            let id = Self::HIRES_RPM_OFFSET + b as i32;
            #[cfg(target_os = "macos")]
            unsafe {
                bbc_audio_register(id, wav_hires.as_ptr(), wav_hires.len() as i32, 1);
            }
        }

        // 3. Sound Effects (IDs 64..70)
        let sfx_gunfire = Self::synth_gunfire();
        self.register("gunfire", 64, &sfx_gunfire, false);

        let sfx_alien_exp = Self::synth_alien_explosion();
        self.register("alien_explosion", 65, &sfx_alien_exp, false);

        let sfx_crash = Self::synth_crash();
        self.register("crash", 66, &sfx_crash, false);

        let sfx_stall = Self::synth_beep(220.0, 0.08, 0.35);
        self.register("stall", 67, &sfx_stall, false);

        let sfx_gforce = Self::synth_beep(440.0, 0.18, 0.40);
        self.register("gforce", 68, &sfx_gforce, false);

        let sfx_touchdown = Self::synth_beep(140.0, 0.06, 0.30);
        self.register("touchdown", 69, &sfx_touchdown, false);

        let sfx_score = Self::synth_beep(880.0, 0.12, 0.30);
        self.register("score", 70, &sfx_score, false);
    }

    #[inline]
    fn active_engine_sound_id(&self) -> i32 {
        if self.current_band_idx < 0 {
            -1
        } else if self.hires_mode {
            Self::HIRES_RPM_OFFSET + self.current_band_idx
        } else {
            self.current_band_idx
        }
    }

    pub fn set_hires_mode(&mut self, enabled: bool) {
        if self.hires_mode != enabled {
            let old_id = self.active_engine_sound_id();
            self.hires_mode = enabled;
            #[cfg(target_os = "macos")]
            unsafe {
                if self.current_band_idx >= 0 {
                    if old_id >= 0 {
                        bbc_audio_stop(old_id);
                    }
                    let new_id = self.active_engine_sound_id();
                    bbc_audio_play(new_id, self.volume * 0.55);
                }
            }
        }
    }

    pub fn toggle_sound(&mut self) -> bool {
        self.enabled = !self.enabled;
        if !self.enabled {
            self.stop_engine();
        }
        self.enabled
    }

    pub fn toggle_engine_sound(&mut self, running: bool) {
        if !running {
            self.stop_engine();
        }
    }

    pub fn set_engine_rpm(&mut self, rpm_band: i32, running: bool) {
        if !self.enabled || !running {
            self.stop_engine();
            return;
        }

        let band_idx = rpm_band.clamp(0, (Self::NUM_RPM_BANDS - 1) as i32);
        let vol = self.volume * 0.55;

        #[cfg(target_os = "macos")]
        unsafe {
            if band_idx != self.current_band_idx {
                let old_id = self.active_engine_sound_id();
                if old_id >= 0 {
                    bbc_audio_stop(old_id);
                }
                self.current_band_idx = band_idx;
                let new_id = self.active_engine_sound_id();
                bbc_audio_play(new_id, vol);
            } else {
                let id = self.active_engine_sound_id();
                if bbc_audio_is_playing(id) == 0 {
                    bbc_audio_play(id, vol);
                } else {
                    bbc_audio_set_volume(id, vol);
                }
            }
        }
    }

    pub fn stop_engine(&mut self) {
        let id = self.active_engine_sound_id();
        if id >= 0 {
            #[cfg(target_os = "macos")]
            unsafe {
                bbc_audio_stop(id);
            }
            self.current_band_idx = -1;
        }
    }

    pub fn play(&mut self, name: &str) {
        if !self.enabled {
            return;
        }
        if let Some(&id) = self.sound_ids.get(name) {
            #[cfg(target_os = "macos")]
            unsafe {
                bbc_audio_play(id, self.volume);
            }
        }
    }

    pub fn play_gunfire(&mut self) {
        self.play("gunfire");
    }

    pub fn play_alien_explosion(&mut self) {
        self.play("alien_explosion");
    }

    pub fn play_crash(&mut self) {
        self.play("crash");
    }

    pub fn play_stall_warning(&mut self) {
        if !self.enabled {
            return;
        }
        if self.stall_cooldown <= 0.0 {
            self.play("stall");
            self.stall_cooldown = 0.20;
        }
    }

    pub fn play_g_force_beep(&mut self) {
        if !self.enabled {
            return;
        }
        if self.gforce_cooldown <= 0.0 {
            self.play("gforce");
            self.gforce_cooldown = 0.35;
        }
    }

    pub fn play_touchdown(&mut self) {
        self.play("touchdown");
    }

    pub fn play_score_chime(&mut self) {
        self.play("score");
    }

    pub fn update_cooldowns(&mut self, dt: f64) {
        self.stall_cooldown = (self.stall_cooldown - dt).max(0.0);
        self.gforce_cooldown = (self.gforce_cooldown - dt).max(0.0);
    }

    // -------------------------------------------------------------------------
    // Sound Synthesis Helpers
    // -------------------------------------------------------------------------
    fn pcm_to_wav(samples: &[i16]) -> Vec<u8> {
        let data_size = (samples.len() * 2) as u32;
        let file_size = 36 + data_size;
        let mut buf = Vec::with_capacity(44 + samples.len() * 2);
        buf.extend_from_slice(b"RIFF");
        buf.extend_from_slice(&file_size.to_le_bytes());
        buf.extend_from_slice(b"WAVE");
        buf.extend_from_slice(b"fmt ");
        buf.extend_from_slice(&16u32.to_le_bytes());
        buf.extend_from_slice(&1u16.to_le_bytes()); // PCM
        buf.extend_from_slice(&1u16.to_le_bytes()); // 1 channel (mono)
        buf.extend_from_slice(&Self::SAMPLE_RATE.to_le_bytes());
        buf.extend_from_slice(&(Self::SAMPLE_RATE * 2).to_le_bytes());
        buf.extend_from_slice(&2u16.to_le_bytes()); // block align
        buf.extend_from_slice(&16u16.to_le_bytes()); // 16-bit
        buf.extend_from_slice(b"data");
        buf.extend_from_slice(&data_size.to_le_bytes());
        for &s in samples {
            buf.extend_from_slice(&s.to_le_bytes());
        }
        buf
    }

    fn synth_engine_loop_bbc(throttle_pct: f64, speed_mph: f64) -> Vec<u8> {
        let base_freq = 42.0 + (throttle_pct * 70.0) + (speed_mph.min(400.0) * 0.12);
        let cycles = 4.max((base_freq * 0.16).round() as i32);
        let num_samples = 256.max(((cycles as f64 / base_freq) * Self::SAMPLE_RATE as f64).round() as usize);
        let mut samples = Vec::with_capacity(num_samples);

        let duty = 0.40 + (0.15 * throttle_pct);
        let mut rng_state: u64 = (base_freq * 100.0) as u64;
        let mut noise_val = 1.0_f64;

        for i in 0..num_samples {
            let phase = (i as f64 * cycles as f64) / num_samples as f64;
            let p1 = phase % 1.0;
            let sq1 = if p1 < duty { 1.0 } else { -1.0 };
            let p2 = (phase * 2.0) % 1.0;
            let sq2 = if p2 < 0.5 { 1.0 } else { -1.0 };
            let p_sub = (phase * 0.5) % 1.0;
            let sq_sub = if p_sub < 0.35 { 1.0 } else { -1.0 };

            if i % 7 == 0 {
                rng_state = rng_state.wrapping_mul(6364136223846793005).wrapping_add(1);
                noise_val = if (rng_state >> 32) & 1 == 1 { 1.0 } else { -1.0 };
            }

            let sig = sq1 * 0.50 + sq2 * 0.28 + sq_sub * 0.14 + noise_val * 0.08;
            let s = (sig * 0.25 * 32767.0).clamp(-32767.0, 32767.0) as i16;
            samples.push(s);
        }
        Self::pcm_to_wav(&samples)
    }

    fn synth_engine_loop_hires(throttle_pct: f64, speed_mph: f64) -> Vec<u8> {
        // Rolls-Royce Merlin XII 27L V12 Supercharged aero engine
        // 6 firing pulses per crankshaft revolution
        // Idle (800 RPM) -> 80 Hz firing pulses
        // Max takeoff (3000 RPM) -> 300 Hz firing pulses
        let rpm = 800.0 + throttle_pct * (3000.0 - 800.0);
        let fire_freq = (rpm / 60.0) * 6.0;
        let cycles = 6.max((fire_freq * 0.16).round() as i32);
        let num_samples = 256.max(((cycles as f64 / fire_freq) * Self::SAMPLE_RATE as f64).round() as usize);
        let mut samples = Vec::with_capacity(num_samples);
        let dt = 1.0 / Self::SAMPLE_RATE as f64;

        let mut rng_state: u64 = (rpm as u64).wrapping_mul(6364136223846793005).wrapping_add(19830501);

        for i in 0..num_samples {
            let t = i as f64 * dt;
            let phase = (i as f64 * cycles as f64) / num_samples as f64;
            let p_rad = 2.0 * PI * phase;

            // V12 staggered firing pulses: bank A (0 deg) and bank B (60 deg offset)
            let tau1 = p_rad % PI;
            let tau2 = (p_rad + (PI / 3.0)) % PI;
            let pulse1 = (-2.0 * tau1).exp() * tau1.sin();
            let pulse2 = (-2.0 * tau2).exp() * tau2.sin() * 0.95;

            // Deep V12 acoustic harmonics
            let h1 = p_rad.sin() * 0.60;
            let h2 = (p_rad * 2.0 + 0.3).sin() * 0.38;
            let h3 = (p_rad * 3.0 + 0.7).sin() * 0.22;
            let h4 = (p_rad * 4.0 + 1.1).sin() * 0.14;

            // Faint supercharger centrifugal whine proportional to throttle
            let sc_freq = fire_freq * 8.5;
            let sc_whine = (2.0 * PI * sc_freq * t).sin() * (0.04 + 0.08 * throttle_pct);

            // Propeller blade pass wash (3-blade de Havilland propeller)
            let prop_freq = (rpm / 60.0) * 3.0;
            let prop_wash = (2.0 * PI * prop_freq * t).sin() * (0.08 + (speed_mph.min(400.0) / 400.0) * 0.10);

            // Air turbulence
            rng_state = rng_state.wrapping_mul(6364136223846793005).wrapping_add(1);
            let n_u = (rng_state >> 32) as f64 / 4294967296.0;
            let turb = (n_u - 0.5) * 0.08;

            let raw = (pulse1 + pulse2) * 0.65 + h1 + h2 + h3 + h4 + sc_whine + prop_wash + turb;
            // Warm analog saturation (tanh)
            let sat = (raw * 1.4).tanh();

            let s = (sat * 0.50 * 32767.0).clamp(-32767.0, 32767.0) as i16;
            samples.push(s);
        }
        Self::pcm_to_wav(&samples)
    }

    fn synth_gunfire() -> Vec<u8> {
        let duration = 0.09;
        let num = (Self::SAMPLE_RATE as f64 * duration) as usize;
        let mut samples = Vec::with_capacity(num);
        let mut rng_state: u64 = 42u64;

        for i in 0..num {
            let t = i as f64 / Self::SAMPLE_RATE as f64;
            let f = 480.0 * (0.2_f64).max(1.0 - t / duration);
            let phase = (t * f) % 1.0;
            let sq = if phase < 0.5 { 1.0 } else { -1.0 };

            rng_state = rng_state.wrapping_mul(6364136223846793005).wrapping_add(1);
            let noise = ((rng_state >> 32) as f64 / 4294967296.0) * 2.0 - 1.0;

            let env = 0.0_f64.max(1.0 - (t / duration).powf(1.5));
            let sig = (sq * 0.6 + noise * 0.4) * env;
            let s = (sig * 0.45 * 32767.0).clamp(-32767.0, 32767.0) as i16;
            samples.push(s);
        }
        Self::pcm_to_wav(&samples)
    }

    fn synth_alien_explosion() -> Vec<u8> {
        let duration = 0.28;
        let num = (Self::SAMPLE_RATE as f64 * duration) as usize;
        let mut samples = Vec::with_capacity(num);
        let mut rng_state: u64 = 1234u64;

        for i in 0..num {
            let t = i as f64 / Self::SAMPLE_RATE as f64;
            let f = 600.0 + (1200.0 * (1.0 - t / duration));
            let phase = (t * f) % 1.0;
            let sq = if phase < 0.5 { 1.0 } else { -1.0 };

            rng_state = rng_state.wrapping_mul(6364136223846793005).wrapping_add(1);
            let noise = ((rng_state >> 32) as f64 / 4294967296.0) * 2.0 - 1.0;

            let env = 0.0_f64.max(1.0 - (t / duration));
            let sig = (sq * 0.45 + noise * 0.55) * env;
            let s = (sig * 0.50 * 32767.0).clamp(-32767.0, 32767.0) as i16;
            samples.push(s);
        }
        Self::pcm_to_wav(&samples)
    }

    fn synth_crash() -> Vec<u8> {
        let duration = 0.65;
        let num = (Self::SAMPLE_RATE as f64 * duration) as usize;
        let mut samples = Vec::with_capacity(num);
        let mut rng_state: u64 = 999u64;

        for i in 0..num {
            let t = i as f64 / Self::SAMPLE_RATE as f64;
            rng_state = rng_state.wrapping_mul(6364136223846793005).wrapping_add(1);
            let noise = ((rng_state >> 32) as f64 / 4294967296.0) * 2.0 - 1.0;
            let low_pulse = (2.0 * PI * 55.0 * t).sin();
            let env = 0.0_f64.max((1.0 - t / duration).powf(0.8));
            let sig = (noise * 0.75 + low_pulse * 0.25) * env;
            let s = (sig * 0.65 * 32767.0).clamp(-32767.0, 32767.0) as i16;
            samples.push(s);
        }
        Self::pcm_to_wav(&samples)
    }

    fn synth_beep(freq: f64, duration: f64, volume: f64) -> Vec<u8> {
        let num = (Self::SAMPLE_RATE as f64 * duration) as usize;
        let mut samples = Vec::with_capacity(num);

        for i in 0..num {
            let t = i as f64 / Self::SAMPLE_RATE as f64;
            let sq = if ((t * freq) % 1.0) < 0.5 { 1.0 } else { -1.0 };
            let env = if t < (duration - 0.01) {
                1.0
            } else {
                0.0_f64.max((duration - t) / 0.01)
            };
            let s = (sq * env * volume * 32767.0).clamp(-32767.0, 32767.0) as i16;
            samples.push(s);
        }
        Self::pcm_to_wav(&samples)
    }
}
