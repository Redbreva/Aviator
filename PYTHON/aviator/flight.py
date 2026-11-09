"""
Flight Dynamics and World Simulation for Acornsoft AVIATOR (Model B).
Accurately replicates Geoff Crammond's 6DOF aerodynamic physics engine,
undercarriage spring simulation, stall dynamics, engine throttle,
twin machine guns, The Theme (alien invasion), skill zones, and landing logic.
"""

from __future__ import annotations
import math
import random
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Tuple

from .cpu6502_math import (
    RotationMatrices,
    u8, s8, u16, s16,
    adc8, sbc8, add16_carry, sub16_borrow,
    multiply_8x8, multiply_8x16, sine_16bit,
)
from .world_data import (
    X_OBJECT_LO, X_OBJECT_HI,
    Y_OBJECT_LO, Y_OBJECT_HI,
    Z_OBJECT_LO, Z_OBJECT_HI,
    SKILL_ZONE_LO, SKILL_ZONE_HI, SKILL_ZONE_SIZE,
)


@dataclass
class Bullet:
    """Twin .303 machine gun bullet tracer."""
    x: int
    y: int
    z: int
    dx: int
    dy: int
    dz: int
    life: int = 16  # Maximum flight frames


@dataclass
class Alien:
    """Alien entity in The Theme."""
    object_id: int          # Object slot 16..29
    state: int = 0          # 0: dormant, 1..22: feeding, 23..24: flying
    slot: int = 0           # 30: dormant, 31..32: feeding, 33: flying
    scale: int = 1          # Size multiplier (doubles at feeding stages)
    is_alive: bool = True
    x: int = 0
    y: int = 0
    z: int = 0
    dx: int = 0
    dy: int = 0
    dz: int = 0


class FlightModel:
    """
    Supermarine Spitfire Mk II 6-Degrees-of-Freedom aerodynamic flight simulation.
    All state variables, matrices, force equations and limits faithfully reproduce
    the 1983 Acornsoft Aviator 6502 assembly codebase.
    """

    # Ground altitude datum (sea level runway)
    GROUND_Y = 0

    # Runway boundaries (Anchor at object 0 SW corner)
    RUNWAY_WIDTH = 256
    RUNWAY_LENGTH = 24 * 256  # 6144 units

    # Maximum fuel capacity
    MAX_FUEL = 65

    # Acornsville High Street and Bridge coordinates
    ACORNSVILLE_X = 20 * 256
    ACORNSVILLE_Z = 30 * 256

    def __init__(self) -> None:
        self.matrices = RotationMatrices()
        self.reset()

    def reset(self) -> None:
        """Reset flight state to stationary on runway heading North (Runway 36)."""
        # World position of Spitfire (16-bit)
        # Runway anchor is object 1: (X_OBJECT[1], Y_OBJECT[1], Z_OBJECT[1])
        rwy_x = (X_OBJECT_HI[1] << 8) | X_OBJECT_LO[1]
        rwy_y = (Y_OBJECT_HI[1] << 8) | Y_OBJECT_LO[1]
        rwy_z = (Z_OBJECT_HI[1] << 8) | Z_OBJECT_LO[1]

        self.x_plane: int = rwy_x + 127   # Center of runway (&C6E5)
        self.y_plane: int = rwy_y + 10    # Ground level + undercarriage (&000A)
        self.z_plane: int = rwy_z + 1024  # Runway position (&485C)
        self.x_plane_accum: float = float(self.x_plane)
        self.y_plane_accum: float = float(self.y_plane)
        self.z_plane_accum: float = float(self.z_plane)
        self.authentic_fps: bool = False

        # Linear world velocity (dx, dy, dz)
        self.x_velocity: int = 0
        self.y_velocity: int = 0
        self.z_velocity: int = 0
        self.x_velocity_accum: float = 0.0
        self.y_velocity_accum: float = 0.0
        self.z_velocity_accum: float = 0.0

        # Plane-relative velocity (airspeed along body axes)
        self.x_velocity_p: int = 0
        self.y_velocity_p: int = 0
        self.z_velocity_p: int = 0

        # Acceleration vectors
        self.dx_velocity: int = 0
        self.dy_velocity: int = 0
        self.dz_velocity: int = 0

        # Angular orientation (16-bit angles: 0..65535, 65536 = 360 deg)
        self.x_plane_angle: int = 0     # Pitch angle (level on runway at reset)
        self.y_plane_angle: int = 0     # Yaw / Compass heading (0 = North)
        self.z_plane_angle: int = 0     # Roll / Bank angle (0 = Level)
        self.x_angle_accum: float = 0.0
        self.y_angle_accum: float = 0.0
        self.z_angle_accum: float = 0.0

        # Angular turn rates (rotational velocities)
        self.x_turn: int = 0  # Pitch rate
        self.y_turn: int = 0  # Yaw rate
        self.z_turn: int = 0  # Roll rate
        self.x_turn_accum: float = 0.0
        self.y_turn_accum: float = 0.0
        self.z_turn_accum: float = 0.0

        self.dx_turn: int = 0
        self.dy_turn: int = 0
        self.dz_turn: int = 0

        # Control surface positions (-128 .. +127)
        self.elevator_pos: int = 0   # Pitch stick
        self.rudder_pos: int = 0     # Rudder pedals
        self.aileron_pos: int = 0    # Roll stick

        # Engine & Aircraft systems
        self.engine_status: int = 0     # 0: Off, 1: Running
        self.throttle: int = 0          # 0 .. 1280 (max thrust)
        self.engine_rpm: int = 0        # 0 .. 32 sound loop index
        self.fuel: int = self.MAX_FUEL  # 65 units (0..65)
        self.fuel_accumulator: float = 0.0    # Fractional fuel consumption accumulator
        self.refuel_accumulator: float = 0.0  # Fractional runway refuel accumulator
        self.uc_status: int = 1         # Undercarriage: 1 = Down, 0 = Up
        self.flaps_status: int = 0      # Flaps: 0 = Up, 1 = Down
        self.brakes_status: int = 1     # Wheel brakes: 1 = On, 0 = Off

        # Flight conditions & flags
        self.on_ground: int = 1         # 1: On ground, 0: Airborne
        self.stalling: bool = False     # True if wing airflow separated
        self.g_force_high: bool = False # Excessive G loading
        self.crashed: bool = False      # Plane destroyed
        self.crash_reason: str = ""
        self.reached_512ft: bool = False # Qualified for landing score
        self.landing_status: int = 0x40 # %01000000 = stationary on ground
        self.touchdown_squeal: bool = False

        # Cockpit view direction: 0: Ahead, 1: Left, 2: Right, 3: Rear
        self.view_direction: int = 0

        # Turbulence from nearby alien explosions
        self.turbulence: int = 0

        # Machine guns & Bullets
        self.bullets: List[Bullet] = []
        self.gun_timer: int = 0

        # The Theme (Alien Invasion)
        self.theme_active: bool = False
        self.alien_wave: int = 1
        self.alien_speed: int = 12
        self.aliens: List[Alien] = []
        self.alien_spawn_timer: int = 0
        self.alien_update_timer: int = 0
        self.alien_destroyed_count: int = 0
        self.too_late: bool = False     # Alien captured Acornsville

        # Score & Achievements
        self.score: int = 0
        self.high_score: int = 0
        self.score_display_timer: int = 0
        self.score_banner: str = ""

        # Update initial rotation matrices
        self.update_matrices()

    def update_matrices(self) -> None:
        """Compute the four 3D coordinate transformation matrices."""
        self.matrices.compute(
            pitch=self.x_plane_angle,
            yaw=self.y_plane_angle,
            roll=self.z_plane_angle,
        )

    # -------------------------------------------------------------------------
    # Cockpit Controls & Pilot Inputs
    # -------------------------------------------------------------------------
    def set_elevator(self, val: int) -> None:
        """Set elevator position (-128 nose down to +127 nose up)."""
        self.elevator_pos = max(-128, min(127, val))

    def set_ailerons(self, val: int) -> None:
        """Set aileron position (-128 roll left to +127 roll right)."""
        self.aileron_pos = max(-128, min(127, val))

    def set_rudder(self, val: int) -> None:
        """Set rudder position (-128 yaw left to +127 yaw right)."""
        self.rudder_pos = max(-128, min(127, val))

    def center_rudder(self) -> None:
        """Center rudder (W key)."""
        self.rudder_pos = 0

    def adjust_throttle(self, delta: int) -> None:
        """Adjust engine throttle setting."""
        if self.engine_status == 0:
            return
        self.throttle = max(0, min(1280, self.throttle + delta))
        self.engine_rpm = min(31, int(self.throttle / 40))

    def toggle_engine(self) -> bool:
        """Start or stop Rolls-Royce Merlin engine."""
        if self.fuel <= 0:
            self.engine_status = 0
            self.throttle = 0
            self.engine_rpm = 0
            return False

        if self.engine_status == 0:
            self.engine_status = 1
            if self.throttle == 0:
                self.throttle = 200  # Idle setting
            self.engine_rpm = min(31, int(self.throttle / 40))
        else:
            self.engine_status = 0
            self.throttle = 0
            self.engine_rpm = 0
        return bool(self.engine_status)

    def toggle_undercarriage(self) -> bool:
        """Raise or lower landing gear (U key)."""
        if self.on_ground and self.uc_status == 1:
            # Cannot raise gear while bearing weight on ground
            return True
        self.uc_status = 1 - self.uc_status
        return bool(self.uc_status)

    def toggle_flaps(self) -> bool:
        """Deploy or retract split flaps (F key)."""
        self.flaps_status = 1 - self.flaps_status
        return bool(self.flaps_status)

    def toggle_brakes(self) -> bool:
        """Engage or disengage pneumatic wheel brakes (B key)."""
        self.brakes_status = 1 - self.brakes_status
        return bool(self.brakes_status)

    def cycle_view(self) -> int:
        """Cycle cockpit view direction: Ahead -> Left -> Right -> Rear (TAB)."""
        self.view_direction = (self.view_direction + 1) % 4
        return self.view_direction

    def get_view_name(self) -> str:
        """Get textual label for active canopy view."""
        names = ["Forward", "Left", "Right", "Rear"]
        return names[self.view_direction]

    # -------------------------------------------------------------------------
    # Weapons & The Theme (Alien Invasion)
    # -------------------------------------------------------------------------
    def trigger_guns(self) -> bool:
        """Fire twin Browning .303 machine guns from wings."""
        if self.gun_timer > 0:
            return False

        # If stationary on runway with engine off and brakes on, firing starts The Theme!
        if (self.on_ground and self.brakes_status == 1 and
            self.engine_status == 0 and not self.theme_active):
            self.start_theme()
            return True

        # Spawn twin bullets (left wing and right wing tracers)
        # Bullets travel forward relative to Spitfire nose at high speed
        # Speed vector transformed by Matrix 2 (plane body to world)
        bullet_speed = 3200  # Forward muzzle velocity
        bx, by, bz = self.matrices.body_to_world(0, 0, bullet_speed)

        # Left wing gun offset
        lx, ly, lz = self.matrices.body_to_world(-40, -10, 20)
        self.bullets.append(Bullet(
            x=self.x_plane + lx,
            y=self.y_plane + ly,
            z=self.z_plane + lz,
            dx=self.x_velocity + bx,
            dy=self.y_velocity + by,
            dz=self.z_velocity + bz,
            life=18,
        ))

        # Right wing gun offset
        rx, ry, rz = self.matrices.body_to_world(40, -10, 20)
        self.bullets.append(Bullet(
            x=self.x_plane + rx,
            y=self.y_plane + ry,
            z=self.z_plane + rz,
            dx=self.x_velocity + bx,
            dy=self.y_velocity + by,
            dz=self.z_velocity + bz,
            life=18,
        ))

        self.gun_timer = 3  # Rate of fire interval
        return True

    def start_theme(self) -> None:
        """Initiate The Theme: Alien Invasion defense mission."""
        self.theme_active = True
        self.aliens.clear()
        self.alien_destroyed_count = 0
        self.too_late = False
        self.show_score_banner("THE THEME: DEFEND ACORNSVILLE!")

        # Spawn initial dormant aliens in objects 16..29
        available_slots = list(range(16, 30))
        random.shuffle(available_slots)
        for i in range(8):
            obj_id = available_slots[i]
            ox = (X_OBJECT_HI[obj_id] << 8) | X_OBJECT_LO[obj_id]
            oy = (Y_OBJECT_HI[obj_id] << 8) | Y_OBJECT_LO[obj_id]
            oz = (Z_OBJECT_HI[obj_id] << 8) | Z_OBJECT_LO[obj_id]
            self.aliens.append(Alien(
                object_id=obj_id,
                state=0,
                slot=30,
                scale=1,
                is_alive=True,
                x=ox,
                y=oy,
                z=oz,
            ))

    def update_bullets(self) -> None:
        """Advance bullets and test collisions against active aliens."""
        active_bullets: List[Bullet] = []
        for b in self.bullets:
            b.x += b.dx >> 8
            b.y += b.dy >> 8
            b.z += b.dz >> 8
            b.life -= 1

            # Hit ground
            if b.y <= self.GROUND_Y:
                continue

            # Check collision against aliens
            hit = False
            if self.theme_active:
                for alien in self.aliens:
                    if not alien.is_alive:
                        continue
                    # Bounding sphere check around alien center
                    dist_sq = (b.x - alien.x)**2 + (b.y - alien.y)**2 + (b.z - alien.z)**2
                    hit_radius = 120 * alien.scale
                    if dist_sq < hit_radius * hit_radius:
                        hit = True
                        self.explode_alien(alien)
                        break

            if not hit and b.life > 0:
                active_bullets.append(b)

        self.bullets = active_bullets

    def explode_alien(self, alien: Alien) -> None:
        """Alien hit by gunfire: award points, shockwave turbulence, and sound."""
        alien.is_alive = False
        self.alien_destroyed_count += 1

        # Calculate score based on stage
        pts = 100
        if alien.state == 0:
            pts = 100
        elif 1 <= alien.state < 22:
            pts = 200 * min(4, alien.scale)
        else:
            pts = 1000  # Flying alien

        self.add_score(pts, f"ALIEN DESTROYED +{pts}")

        # Turbulence shockwave inverse to distance from Spitfire
        dist = math.hypot(self.x_plane - alien.x, self.y_plane - alien.y, self.z_plane - alien.z)
        if dist < 4000:
            self.turbulence = max(self.turbulence, int(1920 * (1.0 - dist / 4000)))

        # Check if wave cleared
        if self.alien_destroyed_count >= 8:
            self.add_score(500, "WAVE CLEARED! BONUS +500")
            self.alien_wave += 1
            self.alien_speed += 4
            self.start_theme()

    def update_theme(self) -> None:
        """Alien state machine: feeding on crops, growing, and attacking Acornsville."""
        if not self.theme_active or self.crashed or self.too_late:
            return

        self.alien_update_timer += 1
        if self.alien_update_timer < 4:
            return
        self.alien_update_timer = 0

        # Progress feeding and flying aliens
        feeding_count = 0
        has_flying = False

        for alien in self.aliens:
            if not alien.is_alive:
                continue

            if alien.slot in (31, 32):
                feeding_count += 1
                alien.state += 1
                # Doubling size at growth thresholds
                if alien.state in (6, 12, 18):
                    alien.scale = min(8, alien.scale * 2)

                # Ready to take off
                if alien.state >= 22 and not has_flying:
                    alien.slot = 33
                    alien.state = 23
                    has_flying = True

            elif alien.slot == 33:
                has_flying = True
                alien.state += 1

                # Flying alien accelerates toward Acornsville
                dx = self.ACORNSVILLE_X - alien.x
                dz = self.ACORNSVILLE_Z - alien.z
                dist = math.hypot(dx, dz)

                if dist < 300:
                    # Alien arrived at Acornsville: Mission Failed!
                    self.too_late = True
                    self.show_score_banner("TOO LATE! ACORNSVILLE DESTROYED")
                    return

                # Fly towards Acornsville at alien_speed
                speed = self.alien_speed * 16
                alien.dx = int((dx / max(1.0, dist)) * speed)
                alien.dz = int((dz / max(1.0, dist)) * speed)
                alien.dy = 10 if alien.y < 1200 else 0

                alien.x += alien.dx
                alien.y += alien.dy
                alien.z += alien.dz

        # Promote dormant aliens into feeding slots 31 and 32
        for alien in self.aliens:
            if alien.is_alive and alien.state == 0 and feeding_count < 2:
                alien.slot = 31 if feeding_count == 0 else 32
                alien.state = 1
                feeding_count += 1

    # -------------------------------------------------------------------------
    # Aerodynamic Physics Engine (Geoff Crammond 6DOF Formulation)
    # -------------------------------------------------------------------------
    def update_physics(self) -> None:
        """
        Execute one aerodynamic simulation tick.
        Called once per frame (12.5 Hz in authentic mode, or sub-stepped at 60 Hz).
        """
        if self.crashed:
            return

        if self.gun_timer > 0:
            self.gun_timer -= 1

        self.update_bullets()
        self.update_theme()
        self.check_flying_skills()

        # Altitude calculation and dynamic air density
        # airDensity = ~yPlaneHi * 2 (decreases with altitude)
        y_plane_hi = max(0, min(127, self.y_plane >> 8))
        air_density = max(16, (255 - y_plane_hi) * 2)

        # ---------------------------------------------------------------------
        # Part 1: Gravity vector and Undercarriage Springs
        # ---------------------------------------------------------------------
        # Gravity vector in world coordinates is normally (0, -512, 0)
        # When touching down with undercarriage down, springs resist downward acceleration
        y_gravity = -512
        if self.on_ground and self.uc_status == 1 and self.dy_velocity < 0:
            y_gravity = -512 - (self.dy_velocity // 2 + 1)

        # Rotate gravity vector into plane's body axes using Matrix 4 (pitch & roll only)
        gx, gy, gz = self.matrices.pitch_roll_rotate(0, y_gravity, 0)

        # ---------------------------------------------------------------------
        # Part 2: Body Relative Velocity (xVelocityP, yVelocityP, zVelocityP)
        # ---------------------------------------------------------------------
        # Transform world velocity to body frame using Matrix 1 (pitch, yaw, roll)
        self.x_velocity_p, self.y_velocity_p, self.z_velocity_p = (
            self.matrices.world_to_body(self.x_velocity, self.y_velocity, self.z_velocity)
        )

        forward_speed = self.z_velocity_p
        vertical_speed_p = self.y_velocity_p
        side_speed_p = self.x_velocity_p

        # Check for high altitude (reached 512 ft)
        if self.y_plane >= 512 * 8:
            self.reached_512ft = True

        # ---------------------------------------------------------------------
        # Part 2b: Stall Detection and Asymmetric Wing Drop
        # ---------------------------------------------------------------------
        ground_level = 10 if self.uc_status == 1 else 5
        # Stall occurs when zVelocityP <= |yVelocityP| * 4
        stall_threshold = abs(vertical_speed_p) * 4
        was_stalling = self.stalling

        if self.on_ground or self.y_plane <= ground_level:
            self.stalling = False
        elif self.stalling:
            # Can only pull out of stall if forward speed is high enough
            if (forward_speed >> 8) >= 11 and forward_speed > stall_threshold:
                self.stalling = False
        else:
            if forward_speed <= stall_threshold and self.y_plane > ground_level:
                self.stalling = True

        # Wing drop induced on stall inception if clear of ground
        if self.stalling and not was_stalling and self.y_plane > 160:
            wing_drop = 320 if self.y_turn >= 0 else -320
            self.z_turn += wing_drop

        # ---------------------------------------------------------------------
        # Part 2c: Aerodynamic Moments & Forces
        # ---------------------------------------------------------------------
        max_v = max(abs(side_speed_p), abs(vertical_speed_p), abs(forward_speed))
        dynamic_q = max_v * air_density >> 8

        # Unscaled moments
        x_moments = (vertical_speed_p * 2 - (self.x_turn * 250 >> 8))
        y_moments = (side_speed_p * 2 - (self.y_turn * 250 >> 8))
        z_moments = (-self.z_turn * 2)

        # Lift and Drag
        x_lift_drag = (side_speed_p * 8)
        y_lift_drag = (vertical_speed_p * 8)
        z_lift_drag = (forward_speed * 2)

        z_slip_moment = x_lift_drag

        # Pitching moment from lift / flaps
        y_flaps_lift = 0
        if z_lift_drag > 0:
            if self.flaps_status == 0:
                x_moments += (z_lift_drag * 8) >> 8
            else:
                x_moments -= (z_lift_drag * 4) >> 8
                y_flaps_lift = z_lift_drag

        # ---------------------------------------------------------------------
        # Primary Flight Controls (Elevator, Rudder, Ailerons)
        # ---------------------------------------------------------------------
        # Effectiveness scales with airflow dynamic pressure (zLiftDrag)
        x_controls = (z_lift_drag * self.elevator_pos) >> 8
        y_controls = (z_lift_drag * self.rudder_pos) >> 8
        z_controls = (z_lift_drag * self.aileron_pos) >> 8

        # ---------------------------------------------------------------------
        # Scaling Forces by Force Factors and Scale Factors
        # ---------------------------------------------------------------------
        # yLiftDrag force factor: 156 normally, 39 when stalling
        y_lift_factor = 39 if self.stalling else 156

        # zLiftDrag drag factor: base 52, gear down (+10), flaps down (+200), engine (+20)
        z_drag_factor = 22
        if self.uc_status == 1:
            z_drag_factor += 10
        if self.flaps_status == 1:
            z_drag_factor += 200
        if self.engine_status == 1:
            z_drag_factor += 20

        # High G-force warning detection
        g_limit = 53 if self.stalling else 13
        self.g_force_high = (abs(y_lift_drag >> 8) >= g_limit)

        # Apply scaling
        x_moments_sc = (x_moments * 212) >> 8
        y_moments_sc = (y_moments * 201) >> 10
        z_moments_sc = (z_moments * 204) >> 9

        x_lift_sc = (x_lift_drag * 176) >> 7
        y_lift_sc = (y_lift_drag * y_lift_factor) >> 4
        z_drag_sc = (z_lift_drag * z_drag_factor) >> 8

        z_slip_sc = (z_slip_moment * 40) >> 13
        y_flaps_sc = (y_flaps_lift * 152) >> 6 if self.flaps_status else 0

        x_ctrl_sc = (x_controls * 255) >> 9
        y_ctrl_sc = (y_controls * 141) >> 10
        z_ctrl_sc = (z_controls * 190) >> 10

        # Turbulence injection
        if self.turbulence > 0:
            turb_half = self.turbulence // 2
            x_ctrl_sc += random.randint(-turb_half, turb_half)
            y_ctrl_sc += random.randint(-turb_half, turb_half)
            z_ctrl_sc += random.randint(-turb_half, turb_half)
            self.turbulence = max(0, self.turbulence - 40)

        # ---------------------------------------------------------------------
        # Angular Turning Rates (dxTurn, dyTurn, dzTurn)
        # ---------------------------------------------------------------------
        self.dx_turn = x_moments_sc + x_ctrl_sc + (gy >> 4)
        self.dy_turn = y_moments_sc + y_ctrl_sc
        self.dz_turn = z_moments_sc + z_ctrl_sc - z_slip_sc

        # ---------------------------------------------------------------------
        # Linear Body Forces & Engine Thrust (xLinear, yLinear, zLinear)
        # ---------------------------------------------------------------------
        # Engine thrust: throttle value scaled by air density (doubled when throttle >= 1024)
        throt_sc = self.throttle * 2 if self.throttle >= 1024 else self.throttle
        thrust = (throt_sc * air_density) >> 8 if self.engine_status else 0

        x_linear = -x_lift_sc
        y_linear = y_flaps_sc - y_lift_sc
        z_linear = thrust - z_drag_sc

        # ---------------------------------------------------------------------
        # Ground Handling & Taxiing Forces
        # ---------------------------------------------------------------------
        if self.on_ground:
            # Rudder provides direct tailwheel steering on the runway
            if abs(forward_speed) >= 20:
                self.y_turn += (self.rudder_pos * 4)

            # Prevent rolling while wheels are on the ground
            self.dz_turn = 0
            self.z_turn = 0
            self.z_plane_angle = 0  # Level wings
            self.z_angle_accum = 0.0

            # Ground friction & Wheel brakes
            if self.brakes_status == 1:
                z_linear -= 400  # Heavy braking deceleration
            else:
                z_linear -= 20   # Light rolling friction on runway

            # Pitch constraints on ground
            if self.uc_status == 1:
                # Nose cannot penetrate tarmac; tailwheel limits max pitch up to 1792 (+9.84 deg)
                if abs(forward_speed) < 500 and self.elevator_pos <= 0:
                    self.x_plane_angle = 0
                    self.x_turn = 0
                    self.dx_turn = 0
                    self.x_angle_accum = 0.0
                else:
                    if self.x_plane_angle < 0 or (self.x_plane_angle > 32768):
                        self.x_plane_angle = 0
                        self.x_turn = 0
                        self.x_angle_accum = 0.0
                    elif self.x_plane_angle > 1792:
                        self.x_plane_angle = 1792
                        self.x_turn = 0
                        self.x_angle_accum = 1792.0
            else:
                # Belly on ground: prevent diving below zero
                if self.x_plane_angle < 0 or (self.x_plane_angle > 32768):
                    self.x_plane_angle = 0
                    self.x_turn = 0
                    self.x_angle_accum = 0.0

            # Stationary stop logic
            if forward_speed <= 10 and thrust == 0:
                self.z_velocity = 0
                self.z_velocity_accum = 0.0
                self.x_velocity = 0
                self.x_velocity_accum = 0.0
                self.landing_status = 0x40  # Stationary
                # Refuelling when parked on runway with engine off & brakes on (FillUpFuelTank)
                if self.engine_status == 0 and self.brakes_status == 1 and self.is_on_runway():
                    if self.fuel < self.MAX_FUEL:
                        # Authentic 6502 FillUpFuelTank: fills 1 unit every 4 main-loop steps (~0.32s at 12.5 Hz).
                        # At 60 FPS: 1.0 / (4.0 * (60.0 / 12.5)) = 1.0 / 19.2 per frame (~3.1 units/sec).
                        self.refuel_accumulator += 1.0 / 19.2
                        if self.refuel_accumulator >= 1.0:
                            inc = int(self.refuel_accumulator)
                            self.fuel = min(self.MAX_FUEL, self.fuel + inc)
                            self.refuel_accumulator -= inc

        # ---------------------------------------------------------------------
        # Rotate Linear Forces to World Frame (Matrix 2)
        # ---------------------------------------------------------------------
        world_fx, world_fy, world_fz = self.matrices.body_to_world(x_linear, y_linear, z_linear)

        # Subtract world gravity constant (-4096) and scale by 2 to produce authentic dxVelocity vector
        world_fy -= 4096

        self.dx_velocity = world_fx * 2
        self.dy_velocity = world_fy * 2
        self.dz_velocity = world_fz * 2

        # ---------------------------------------------------------------------
        # Integrate Linear and Angular Velocities
        # ---------------------------------------------------------------------
        dt_scale = (12.5 / 60.0) if not self.authentic_fps else 1.0

        self.x_velocity_accum += (self.dx_velocity * dt_scale) / 256.0
        self.y_velocity_accum += (self.dy_velocity * dt_scale) / 256.0
        self.z_velocity_accum += (self.dz_velocity * dt_scale) / 256.0
        self.x_velocity = int(round(self.x_velocity_accum))
        self.y_velocity = int(round(self.y_velocity_accum))
        self.z_velocity = int(round(self.z_velocity_accum))

        self.x_turn_accum += self.dx_turn * dt_scale
        self.y_turn_accum += self.dy_turn * dt_scale
        self.z_turn_accum += self.dz_turn * dt_scale
        self.x_turn = int(round(self.x_turn_accum))
        self.y_turn = int(round(self.y_turn_accum))
        self.z_turn = int(round(self.z_turn_accum))

        # Rotate turn rates by current roll angle (Matrix 3)
        rx, ry, rz = self.matrices.roll_rotate(self.x_turn, self.y_turn, self.z_turn)

        # Update aircraft orientation angles with continuous float precision
        self.x_angle_accum += (rx * 0.25) * dt_scale
        self.y_angle_accum += (ry * 0.50) * dt_scale
        self.z_angle_accum += (rz * 1.50) * dt_scale
        self.x_plane_angle = int(round(self.x_angle_accum)) & 0xFFFF
        self.y_plane_angle = int(round(self.y_angle_accum)) & 0xFFFF
        self.z_plane_angle = int(round(self.z_angle_accum)) & 0xFFFF

        # Update aircraft position in the world
        self.x_plane_accum += (self.x_velocity * dt_scale) / 256.0
        self.y_plane_accum += (self.y_velocity * dt_scale) / 256.0
        self.z_plane_accum += (self.z_velocity * dt_scale) / 256.0

        self.x_plane = int(round(self.x_plane_accum))
        self.y_plane = int(round(self.y_plane_accum))
        self.z_plane = int(round(self.z_plane_accum))

        # ---------------------------------------------------------------------
        # Ground Contact, Landing & Crash Processing
        # ---------------------------------------------------------------------
        self.touchdown_squeal = False
        ground_level = 10 if self.uc_status == 1 else 5
        if self.y_plane_accum <= ground_level:
            self.y_plane = ground_level
            self.y_plane_accum = float(ground_level)
            if not self.on_ground:
                # Initial touchdown event!
                self.process_touchdown()
            if self.y_velocity < 0:
                self.y_velocity = 0
                self.y_velocity_accum = 0.0
            self.on_ground = 1
            self.stalling = False
        else:
            self.on_ground = 0

        # Automatic flap retraction at high airspeed (> 160 mph)
        if forward_speed > 160 * 32 and self.flaps_status == 1:
            self.flaps_status = 0

        # Fuel consumption (ApplyFlightModel Part 7 of 7: Calculate fuel usage)
        if self.engine_status == 1 and self.throttle > 0:
            # In 6502 assembly: (thrust >> 4) is added to 16-bit accumulator (fuelUsedHi, fuelUsedLo)
            # each 12.5 Hz flight model iteration. Rollover occurs every 65,536 units, decrementing fuelLevel.
            # At 60 FPS: fraction per frame is (thrust / 16.0 / 65536.0) * (12.5 / 60.0).
            # This yields:
            # - At idle (throttle=200): ~7.5 hours endurance (~419 seconds per fuel unit).
            # - At max throttle (throttle=1280): ~71 minutes endurance (~65.5 seconds per fuel unit).
            fuel_delta = (max(1, self.throttle) / (16.0 * 65536.0)) * (12.5 / 60.0)
            self.fuel_accumulator += fuel_delta
            if self.fuel_accumulator >= 1.0:
                drain = int(self.fuel_accumulator)
                self.fuel = max(0, self.fuel - drain)
                self.fuel_accumulator -= drain
                if self.fuel == 0:
                    # Fuel exhaustion: engine cuts out immediately
                    self.engine_status = 0
                    self.throttle = 0
                    self.engine_rpm = 0

        # Recompute transformation matrices for next frame
        self.update_matrices()

    def process_touchdown(self) -> None:
        """Evaluate landing speed, descent rate, gear state, and scoring."""
        descent_rate = abs(self.y_velocity)
        forward_spd = abs(self.z_velocity_p)
        roll_angle = abs(self.z_plane_angle)
        if roll_angle > 32768:
            roll_angle = 65536 - roll_angle

        # Crash conditions:
        # 1. Gear up landing (belly slide crash)
        if self.uc_status == 0:
            self.trigger_crash("BELLY LANDING - GEAR UP")
            return

        # 2. Hard impact (excessive descent rate > 1200)
        if descent_rate > 1200:
            self.trigger_crash("HARD IMPACT - DESCENT RATE TOO HIGH")
            return

        # 3. Cartwheel / excessive bank angle (> 25 degrees)
        if roll_angle > 4500:
            self.trigger_crash("WINGTIP GROUND CONTACT - CARTWHEEL")
            return

        # 4. Overspeed touchdown (> 240 mph)
        if forward_spd > 240 * 32:
            self.trigger_crash("LANDED TOO FAST")
            return

        # Safe touchdown!
        self.on_ground = 1
        self.touchdown_squeal = True
        self.y_velocity = 0

        # Check if landing on the designated runway
        if self.is_on_runway():
            if self.reached_512ft:
                self.add_score(150, "PERFECT RUNWAY LANDING +150")
                self.reached_512ft = False
        else:
            # Field landing
            if self.reached_512ft:
                self.add_score(50, "FIELD LANDING +50")
                self.reached_512ft = False

    def is_on_runway(self) -> bool:
        """Test if aircraft coordinates are within runway rectangle."""
        rwy_x = (X_OBJECT_HI[1] << 8) | X_OBJECT_LO[1]
        rwy_z = (Z_OBJECT_HI[1] << 8) | Z_OBJECT_LO[1]

        dx = self.x_plane - rwy_x
        dz = self.z_plane - rwy_z
        return (0 <= dx <= self.RUNWAY_WIDTH) and (0 <= dz <= self.RUNWAY_LENGTH)

    def trigger_crash(self, reason: str) -> None:
        """Trigger aircraft crash sequence."""
        self.crashed = True
        self.crash_reason = reason
        self.engine_status = 0
        self.throttle = 0
        self.engine_rpm = 0
        self.show_score_banner(f"CRASH: {reason}")

    # -------------------------------------------------------------------------
    # Flying Skills & Stunt Zones (Suspension Bridge & Acornsville)
    # -------------------------------------------------------------------------
    def check_flying_skills(self) -> None:
        """Detect flying under Suspension Bridge or down Acornsville High Street."""
        if self.on_ground or self.crashed:
            return

        # Zone 0: Suspension Bridge
        # Flying underneath the bridge span below deck altitude
        b_x = (SKILL_ZONE_HI[0] << 8) | SKILL_ZONE_LO[0]
        b_z = (SKILL_ZONE_HI[2] << 8) | SKILL_ZONE_LO[2]
        b_size = SKILL_ZONE_SIZE[0] << 8

        if abs(self.x_plane - b_x) < b_size and abs(self.z_plane - b_z) < b_size:
            if 40 < self.y_plane < 320:
                if self.score_display_timer == 0:
                    self.add_score(250, "SKILL: UNDER SUSPENSION BRIDGE +250")

        # Zone 1: Acornsville High Street
        # Flying low down the main street between buildings
        h_x = (SKILL_ZONE_HI[1] << 8) | SKILL_ZONE_LO[1]
        h_z = (SKILL_ZONE_HI[3] << 8) | SKILL_ZONE_LO[3]
        h_size = SKILL_ZONE_SIZE[1] << 8

        if abs(self.x_plane - h_x) < h_size and abs(self.z_plane - h_z) < h_size:
            if 40 < self.y_plane < 250:
                if self.score_display_timer == 0:
                    self.add_score(200, "SKILL: ACORNSVILLE HIGH STREET +200")

    # -------------------------------------------------------------------------
    # Score & High Score Management
    # -------------------------------------------------------------------------
    def add_score(self, points: int, banner: str = "") -> None:
        """Add points to score and update high score."""
        self.score += points
        if self.score > self.high_score:
            self.high_score = self.score
        if banner:
            self.show_score_banner(banner)

    def show_score_banner(self, msg: str, duration: int = 40) -> None:
        """Display momentary HUD announcement banner."""
        self.score_banner = msg
        self.score_display_timer = duration

    def tick_score_timer(self) -> None:
        """Tick down HUD banner display timer."""
        if self.score_display_timer > 0:
            self.score_display_timer -= 1
            if self.score_display_timer == 0:
                self.score_banner = ""
