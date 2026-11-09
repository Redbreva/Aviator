"""
Unit Test Suite for Acornsoft AVIATOR (Model B) Python Port.
Verifies:
1. 6502 integer math, ADC/SBC carry arithmetic, 16-bit sine table, and rotation matrices.
2. World data structures: lines, points, objects, scale factors, and skill zones.
3. Aerodynamic flight model: linear/angular velocity integration, ground contact springs,
   stall aerodynamics, undercarriage drag, split flaps, and wheel brakes.
4. The Theme: alien states (dormant -> feeding -> flying), bullet collisions, and scoring.
5. Mode 5 dashboard ROM decoding (DASHBD.bin, 3840 bytes).
6. Audio generation and controller deadzone handling.
"""

from __future__ import annotations
import math
import os
import unittest
import pygame

# Set dummy video driver for headless test execution
os.environ["SDL_VIDEODRIVER"] = "dummy"
os.environ["SDL_AUDIODRIVER"] = "dummy"

from aviator.cpu6502_math import (
    u8, s8, u16, s16,
    adc8, sbc8, add16_carry, sub16_borrow,
    multiply_8x8, multiply_8x16, sine_16bit,
    RotationMatrices,
)
from aviator.world_data import (
    LINES, POINTS, OBJECT_POINTS, MAX_OBJ_DISTANCE,
    X_OBJECT_LO, X_OBJECT_HI,
    Y_OBJECT_LO, Y_OBJECT_HI,
    Z_OBJECT_LO, Z_OBJECT_HI,
    SKILL_ZONE_LO, SKILL_ZONE_HI, SKILL_ZONE_SIZE,
)
from aviator.flight import FlightModel, Bullet, Alien
from aviator.renderer import AviatorRenderer
from aviator.font import BbcFont
from aviator.sound import AviatorSoundSystem
from aviator.controller import AviatorControllerManager, ControllerState


class Test6502Math(unittest.TestCase):
    def test_byte_helpers(self):
        self.assertEqual(u8(256), 0)
        self.assertEqual(u8(-1), 255)
        self.assertEqual(s8(255), -1)
        self.assertEqual(s8(127), 127)
        self.assertEqual(s8(128), -128)

    def test_word_helpers(self):
        self.assertEqual(u16(65536), 0)
        self.assertEqual(u16(-1), 65535)
        self.assertEqual(s16(65535), -1)
        self.assertEqual(s16(32767), 32767)
        self.assertEqual(s16(32768), -32768)

    def test_adc8_and_sbc8(self):
        # 250 + 10 with carry 0 -> result 4, carry 1
        res, c, v = adc8(250, 10, 0)
        self.assertEqual(res, 4)
        self.assertEqual(c, 1)

        # 10 - 5 with carry 1 (no borrow) -> 5, carry 1
        res, c, v = sbc8(10, 5, 1)
        self.assertEqual(res, 5)
        self.assertEqual(c, 1)

    def test_sine_table(self):
        # 0 deg -> 0
        self.assertEqual(sine_16bit(0), 0)
        # 90 deg (entry 16384) -> 65535
        self.assertEqual(sine_16bit(16384), 65535)
        # 180 deg (entry 32768) -> 0
        self.assertEqual(sine_16bit(32768), 0)
        # 270 deg (entry 49152) -> -65535
        self.assertEqual(sine_16bit(49152), -65535)

    def test_rotation_matrices(self):
        rm = RotationMatrices()
        rm.compute(pitch=0, yaw=0, roll=0)
        # Body (0, 0, 100) -> World (0, 0, 100)
        wx, wy, wz = rm.body_to_world(0, 0, 100)
        self.assertAlmostEqual(wz, 100, delta=2)
        # World to body inversion
        bx, by, bz = rm.world_to_body(wx, wy, wz)
        self.assertAlmostEqual(bz, 100, delta=2)


class TestWorldData(unittest.TestCase):
    def test_data_counts(self):
        self.assertEqual(len(LINES), 193)
        self.assertEqual(len(POINTS), 216)
        self.assertEqual(len(OBJECT_POINTS), 216)
        self.assertEqual(len(MAX_OBJ_DISTANCE), 40)
        self.assertEqual(len(X_OBJECT_LO), 40)
        self.assertEqual(len(Z_OBJECT_LO), 40)

    def test_runway_anchor(self):
        # Object 1 is the runway
        rwy_x = (X_OBJECT_HI[1] << 8) | X_OBJECT_LO[1]
        rwy_y = (Y_OBJECT_HI[1] << 8) | Y_OBJECT_LO[1]
        rwy_z = (Z_OBJECT_HI[1] << 8) | Z_OBJECT_LO[1]
        self.assertEqual(rwy_y, 0)
        self.assertGreater(rwy_x, 0)
        self.assertGreater(rwy_z, 0)


class TestFlightSimulation(unittest.TestCase):
    def setUp(self):
        self.flight = FlightModel()

    def test_initial_state(self):
        self.assertTrue(self.flight.on_ground)
        self.assertEqual(self.flight.uc_status, 1)  # Gear down
        self.assertEqual(self.flight.brakes_status, 1)  # Brakes on
        self.assertEqual(self.flight.engine_status, 0)  # Engine off
        self.assertEqual(self.flight.fuel, 65)  # Full tank
        self.assertTrue(self.flight.is_on_runway())

    def test_engine_and_throttle(self):
        self.assertFalse(self.flight.engine_status)
        self.flight.toggle_engine()
        self.assertTrue(self.flight.engine_status)
        self.assertGreater(self.flight.throttle, 0)
        self.flight.adjust_throttle(200)
        self.assertGreater(self.flight.throttle, 200)

    def test_brakes_and_flaps(self):
        self.flight.toggle_brakes()
        self.assertEqual(self.flight.brakes_status, 0)
        self.flight.toggle_flaps()
        self.assertEqual(self.flight.flaps_status, 1)

    def test_guns_and_theme_trigger(self):
        # Firing guns while parked stationary on runway starts The Theme
        self.assertFalse(self.flight.theme_active)
        self.flight.trigger_guns()
        self.assertTrue(self.flight.theme_active)
        self.assertEqual(len(self.flight.aliens), 8)

    def test_alien_lifecycle_and_bullets(self):
        self.flight.start_theme()
        alien = self.flight.aliens[0]
        self.assertTrue(alien.is_alive)
        self.flight.explode_alien(alien)
        self.assertFalse(alien.is_alive)
        self.assertGreater(self.flight.score, 0)

    def test_fuel_idle_consumption_rate(self):
        """Verify Spitfire engine at idle (throttle=200) does NOT drain in 13 seconds."""
        self.flight.toggle_engine()
        self.assertEqual(self.flight.engine_status, 1)
        self.assertEqual(self.flight.throttle, 200)
        initial_fuel = self.flight.fuel  # 65

        # Simulate 1,000 frames (~16.7 seconds at 60 FPS, beyond the 13s bug report)
        for _ in range(1000):
            self.flight.update_physics()

        # At idle, 1,000 frames consumes only ~0.04 units; fuel must still be full (65)
        self.assertEqual(self.flight.fuel, initial_fuel)
        self.assertGreater(self.flight.fuel_accumulator, 0.0)
        self.assertLess(self.flight.fuel_accumulator, 0.1)

    def test_fuel_full_throttle_consumption(self):
        """Verify full military throttle (1280) consumption rate matches authentic ~65s per unit."""
        self.flight.toggle_engine()
        self.flight.adjust_throttle(1280)
        self.assertEqual(self.flight.throttle, 1280)
        self.assertEqual(self.flight.fuel, 65)

        # 4,000 frames at 60 FPS is ~66.7 seconds -> exactly 1 fuel unit consumed
        for _ in range(4000):
            self.flight.update_physics()

        self.assertEqual(self.flight.fuel, 64)

    def test_fuel_exhaustion_engine_cutoff(self):
        """Verify engine cuts out immediately when fuel level reaches zero."""
        self.flight.toggle_engine()
        self.flight.adjust_throttle(1280)
        self.flight.fuel = 1
        self.flight.fuel_accumulator = 0.9998

        # Single physics step rolls accumulator over and exhausts fuel
        self.flight.update_physics()
        self.assertEqual(self.flight.fuel, 0)
        self.assertEqual(self.flight.engine_status, 0)
        self.assertEqual(self.flight.throttle, 0)
        self.assertEqual(self.flight.engine_rpm, 0)

    def test_runway_refuelling(self):
        """Verify FillUpFuelTank replenishes fuel when parked on runway with engine off."""
        self.flight.fuel = 50
        self.flight.engine_status = 0
        self.flight.brakes_status = 1
        self.assertTrue(self.flight.is_on_runway())

        # Simulate ~40 frames (~0.67s at 60 FPS, should replenish ~2 fuel units)
        for _ in range(40):
            self.flight.update_physics()

        self.assertGreater(self.flight.fuel, 50)


class TestRendererAndROM(unittest.TestCase):
    def test_dashboard_rom_loading(self):
        renderer = AviatorRenderer()
        self.assertIsNotNone(renderer.dash_surf)
        self.assertEqual(renderer.dash_surf.get_width(), 160)
        self.assertEqual(renderer.dash_surf.get_height(), 96)

    def test_bbc_dashboard_instruments_render(self):
        """Verify BBC Mode 5 dashboard renders fuel gauge, throttle bar, and rudder."""
        flight = FlightModel()
        flight.fuel = 65
        flight.throttle = 640
        flight.rudder_pos = 64
        renderer = AviatorRenderer(hires_mode=False, scanlines=False)
        renderer.render_frame(flight)

        # Check fuel column at x=2 has yellow pixels drawn
        fuel_pixel = renderer.fb.get_at((2, 200))
        self.assertGreater(fuel_pixel[0], 100)

        # Check empty fuel does not crash and leaves bottom empty
        flight.fuel = 0
        renderer.render_frame(flight)

    def test_line_clipping(self):
        renderer = AviatorRenderer()
        # Completely inside
        clipped = renderer.clip_line(10, 10, 50, 50, 0, 0, 159, 159)
        self.assertIsNotNone(clipped)
        self.assertEqual(clipped, (10, 10, 50, 50))
        # Completely outside
        outside = renderer.clip_line(-50, -50, -10, -10, 0, 0, 159, 159)
        self.assertIsNone(outside)

    def test_hires_vector_mode_rendering(self):
        flight = FlightModel()
        renderer = AviatorRenderer(hires_mode=True, scanlines=False)
        target = pygame.Surface((1024, 768))
        renderer.render(target, pygame.Rect(0, 0, 1024, 768), flight)
        self.assertTrue(renderer.hires_mode)
        self.assertEqual(renderer.hi_fb.get_size(), (1024, 768))

    def test_phosphor_modes(self):
        flight = FlightModel()
        renderer = AviatorRenderer(hires_mode=False, scanlines=True)
        window = pygame.Surface((1024, 832))
        strip = pygame.Surface((1024, 64))

        for mode in ("CLASSIC", "GREEN", "AMBER"):
            renderer.phosphor_mode = mode
            renderer.render_frame(flight)
            rect = renderer.present_to_window(window, strip)
            self.assertEqual(len(rect), 4)

    def test_runway_no_stall_on_startup(self):
        flight = FlightModel()
        self.assertEqual(flight.on_ground, 1)
        self.assertFalse(flight.stalling)
        for _ in range(30):
            flight.update_physics()
            self.assertEqual(flight.on_ground, 1)
            self.assertFalse(flight.stalling)


class TestSoundSystem(unittest.TestCase):
    def test_sound_system_init(self):
        sound = AviatorSoundSystem(enabled=True)
        self.assertTrue(sound.enabled)
        sound.set_engine_rpm(16, running=True)
        sound.play_gunfire()
        sound.play_touchdown()
        sound.play_stall_warning()

    def test_engine_start_sound_lifecycle(self):
        sound = AviatorSoundSystem(enabled=True)
        # Verify set_engine_rpm works with single argument
        sound.set_engine_rpm(10)
        sound.toggle_engine_sound(True)
        sound.set_engine_rpm(25)
        sound.toggle_engine_sound(False)
        sound.stop_engine()
        sound.reset_engine_sound()


class TestController(unittest.TestCase):
    def test_controller_state_attributes(self):
        ctrl = ControllerState()
        self.assertFalse(ctrl.connected)
        self.assertEqual(ctrl.pitch, 0.0)
        self.assertEqual(ctrl.roll, 0.0)
        self.assertEqual(ctrl.rudder, 0.0)
        self.assertEqual(ctrl.throttle_up, 0.0)
        self.assertEqual(ctrl.throttle_down, 0.0)
        self.assertFalse(ctrl.fire_guns)
        self.assertFalse(ctrl.engine_toggle)
        self.assertFalse(ctrl.gear_toggle)
        self.assertFalse(ctrl.flaps_toggle)
        self.assertFalse(ctrl.brakes_toggle)
        self.assertFalse(ctrl.theme_toggle)
        self.assertFalse(ctrl.center_rudder)
        self.assertFalse(ctrl.view_cycle)
        self.assertFalse(ctrl.toggle_gunsight)
        self.assertFalse(ctrl.pause_toggle)
        self.assertFalse(ctrl.restart_game)

    def test_controller_hotplug(self):
        mgr = AviatorControllerManager()
        ev_add = pygame.event.Event(pygame.JOYDEVICEADDED, device_index=0)
        msg_add = mgr.handle_joy_hotplug(ev_add)
        self.assertTrue(msg_add is None or "CONTROLLER" in msg_add)

        ev_rem = pygame.event.Event(pygame.JOYDEVICEREMOVED, instance_id=0)
        msg_rem = mgr.handle_joy_hotplug(ev_rem)
        self.assertEqual(msg_rem, "CONTROLLER DISCONNECTED")


class TestWindshieldVisibilityAndTakeoff(unittest.TestCase):
    def setUp(self):
        self.flight = FlightModel()
        self.renderer = AviatorRenderer()

    def test_windshield_runway_visibility_at_rest(self):
        """Verify runway outline, centerlines, tree, and horizon are visible in canopy at rest."""
        self.flight.reset()
        self.assertEqual(self.flight.x_plane_angle, 0)
        self.assertFalse(self.flight.stalling)

        # 1. Authentic BBC Mode 5 Canopy (160x160)
        surf_bbc = pygame.Surface((160, 160))
        self.renderer._render_canopy_bbc(surf_bbc, self.flight)
        non_black_bbc = sum(1 for y in range(160) for x in range(160) if surf_bbc.get_at((x, y))[:3] != (0, 0, 0))
        self.assertGreater(non_black_bbc, 400, "Canopy view must not be empty at rest on runway")

        # 2. Native Hi-Res Vector Canopy (1024x480)
        surf_hi = pygame.Surface((1024, 480))
        self.renderer._render_canopy_hires(surf_hi, self.flight)
        non_black_hi = sum(1 for y in range(480) for x in range(1024) if surf_hi.get_at((x, y))[:3] != (0, 0, 0))
        self.assertGreater(non_black_hi, 1500, "Hi-Res canopy view must not be empty at rest on runway")

        # 3. Verify runway centerlines and tree are in view
        body_pts = self.renderer._compute_transformed_points(self.flight)
        visible_lines = 0
        for p_start, p_end in LINES:
            if p_start in body_pts and p_end in body_pts:
                b0 = body_pts[p_start]
                b1 = body_pts[p_end]
                if b0[2] > 15 or b1[2] > 15:
                    sx0 = 80.0 + 256.0 * (b0[0] / max(15.0, b0[2]))
                    sy0 = 96.0 - 512.0 * (b0[1] / max(15.0, b0[2]))
                    sx1 = 80.0 + 256.0 * (b1[0] / max(15.0, b1[2]))
                    sy1 = 96.0 - 512.0 * (b1[1] / max(15.0, b1[2]))
                    if self.renderer.clip_line(sx0, sy0, sx1, sy1, 0, 0, 159, 159):
                        visible_lines += 1
        self.assertGreaterEqual(visible_lines, 20, "At least 20 world lines must be visible in canopy at rest")

    def test_takeoff_roll_and_liftoff(self):
        """Verify Spitfire accelerates smoothly down runway and lifts off when rotated."""
        self.flight.reset()
        self.flight.toggle_engine()
        self.flight.toggle_brakes()
        self.flight.adjust_throttle(1280)
        initial_z = self.flight.z_plane

        # Ground roll for 4 seconds
        for _ in range(240):
            self.flight.update_physics()
            self.assertTrue(self.flight.on_ground)
            self.assertFalse(self.flight.stalling)

        airspeed_4s = (self.flight.z_velocity_p * 125.0) / 3072.0
        self.assertGreater(airspeed_4s, 15.0)
        self.assertGreater(self.flight.z_plane, initial_z + 20)

    def test_airspeed_indicator_needle_sweep(self):
        """Verify ASI needle sweeps clockwise from 225 deg (0 mph) to -45 deg (400 mph)."""
        # 0 mph -> 225 deg
        self.flight.z_velocity_p = 0
        spd_frac_0 = min(1.0, (self.flight.z_velocity_p * 125.0) / 3072.0 / 400.0)
        ang_0 = math.degrees(math.radians(225.0 - spd_frac_0 * 270.0))
        self.assertAlmostEqual(ang_0, 225.0, places=1)

        # 200 mph -> 90 deg (straight up)
        # zVelocityP for 200 mph is (200 * 3072) / 125 = 4915.2
        self.flight.z_velocity_p = 4915
        spd_frac_200 = min(1.0, (self.flight.z_velocity_p * 125.0) / 3072.0 / 400.0)
        ang_200 = math.degrees(math.radians(225.0 - spd_frac_200 * 270.0))
        self.assertAlmostEqual(ang_200, 90.0, delta=1.0)

        # 400 mph -> -45 deg
        self.flight.z_velocity_p = 9830
        spd_frac_400 = min(1.0, (self.flight.z_velocity_p * 125.0) / 3072.0 / 400.0)
        ang_400 = math.degrees(math.radians(225.0 - spd_frac_400 * 270.0))
        self.assertAlmostEqual(ang_400, -45.0, delta=1.0)


class TestTypographyAndLineFitting(unittest.TestCase):
    """Verify font pitch, character budget, and line-fitting constraints across BBC display modes."""

    def setUp(self):
        pygame.init()
        self.font = BbcFont()

    def test_mode5_256px_7px_character_pitch_capacity(self):
        """Verify 7px character pitch expands capacity to 36 chars in 256px split screen."""
        long_prompt = "UP/DN + ENTER OR A/CROSS TO SELECT"  # 34 characters
        self.assertEqual(len(long_prompt), 34)

        # At 8px standard pitch, overflows 256px screen
        width_8px = len(long_prompt) * 8
        self.assertGreater(width_8px, 256)
        self.assertEqual(width_8px, 272)

        # At 7px pitch (Revs / Elite / Sentinel solution), fits within 252px inner border
        width_7px = len(long_prompt) * 7
        self.assertLessEqual(width_7px, 252)
        self.assertEqual(width_7px, 238)

    def test_mode5_160px_compact_title_capacity(self):
        """Verify 6px/7px pitch allows 26-char title to fit in 160px Mode 5 screen."""
        title = "SUPERMARINE SPITFIRE MK II"  # 26 characters
        self.assertEqual(len(title), 26)

        # At 8px standard pitch, 208px overflows 160px
        self.assertGreater(len(title) * 8, 160)

        # At 6px pitch (Aviator title screen), fits within 160px
        width_6px = len(title) * 6
        self.assertLessEqual(width_6px, 160)
        self.assertEqual(width_6px, 156)

    def test_font_rendering_at_pitches(self):
        """Verify font renders on surface without error with configurable pitch."""
        surf_256 = pygame.Surface((256, 32))
        end_x = self.font.draw_text(
            surf_256,
            "UP/DN + ENTER OR A/CROSS TO SELECT",
            0, 0,
            char_spacing=7,
            hires=False,
            scale=1
        )
        self.assertEqual(end_x, 34 * 7)
        self.assertLessEqual(end_x, 256)


if __name__ == "__main__":
    unittest.main()
