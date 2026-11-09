"""
Display and Graphics Renderer for Acornsoft AVIATOR (Model B).

Supports:
1. Authentic 1983 BBC Model B Mode 5 (160x256, 4-colour double-buffered) CRT scanline emulation:
   - DASHBD.bin cockpit ROM unpacking with live analog gauges, needles, artificial horizon,
     25-mile radar display, status lamps, and joystick crosshair.
   - CRT scanlines and selectable phosphor tints (CLASSIC full-colour, GREEN P31, AMBER P20).
2. Native High-Resolution Anti-Aliased Vector Mode (1024x768):
   - Crisp anti-aliased 3D wireframe canopy with sub-pixel precision.
   - Dedicated high-precision vector cockpit dashboard (1024x288) featuring precision bezels,
     dual-hand altimeter, smooth rolling artificial horizon with pitch ladder, cardinal compass,
     ASI, VSI, turn/slip coordinator, center stick console, 25-mile radar scope, and status lamps.
   - TrueType monospace typography for all HUD alerts, warnings, banners, and gauge legends.
"""

from __future__ import annotations
import math
import os
from typing import Dict, List, Optional, Tuple
import pygame

from .font import BbcFont
from .flight import FlightModel, Bullet, Alien
from .world_data import (
    LINES, POINTS, OBJECT_POINTS, MAX_OBJ_DISTANCE,
    X_OBJECT_LO, X_OBJECT_HI,
    Y_OBJECT_LO, Y_OBJECT_HI,
    Z_OBJECT_LO, Z_OBJECT_HI,
    X_GROUP_OBJECT_HI, Z_GROUP_OBJECT_HI,
)


class AviatorRenderer:
    """Dual-mode graphics renderer for Acornsoft Aviator (Model B)."""

    # Resolution constants
    LOGICAL_W = 160
    LOGICAL_H = 256
    CANOPY_H_BBC = 160
    DASH_H_BBC = 96

    HI_W = 1024
    HI_H = 768
    CANOPY_H_HI = 480
    DASH_H_HI = 288

    # Scaling ratios between BBC logical mode 5 and Native Hi-Res
    HI_SCALE_X = HI_W / LOGICAL_W        # 6.4
    HI_SCALE_Y = HI_H / LOGICAL_H        # 3.0

    # Authentic BBC Micro & Modern Hi-Res Palettes
    COLOR_BLACK = (0, 0, 0)
    COLOR_WHITE = (245, 245, 245)
    COLOR_AMBER = (255, 176, 0)
    COLOR_GREEN = (32, 232, 40)
    COLOR_RED = (235, 45, 40)
    COLOR_BLUE = (40, 80, 248)
    COLOR_CYAN = (40, 235, 235)
    COLOR_MAGENTA = (240, 40, 240)
    COLOR_YELLOW = (252, 242, 32)
    COLOR_DIM_WHITE = (165, 170, 180)
    COLOR_DARK_GRAY = (35, 38, 48)
    COLOR_PANEL_BG = (14, 16, 22)
    COLOR_HORIZON = (215, 215, 225)

    # 2D Cohen-Sutherland outcode flags
    INSIDE = 0
    LEFT = 1
    RIGHT = 2
    BOTTOM = 4
    TOP = 8

    # BBC Mode 5 Dashboard Instrument Coordinates (x, y)
    POS_COMPASS_BBC = (54, 232)
    POS_AIRSPEED_BBC = (21, 183)
    POS_ALTIMETER_BBC = (22, 228)
    POS_VSI_BBC = (106, 184)
    POS_TURN_SLIP_BBC = (106, 230)
    POS_HORIZON_BBC = (54, 185)
    POS_JOYSTICK_BBC = (80, 216)
    POS_RADAR_BBC = (140, 200)

    POS_LAMP_THEME_BBC = (4, 242)
    POS_LAMP_GEAR_BBC = (128, 242)
    POS_LAMP_FLAPS_BBC = (138, 242)
    POS_LAMP_BRAKES_BBC = (148, 242)

    def __init__(self, hires_mode: bool = False, scanlines: bool = True) -> None:
        self.hires_mode: bool = hires_mode
        self.scanlines: bool = scanlines
        self.scanlines_enabled: bool = scanlines
        self.phosphor_mode: str = "CLASSIC"  # "CLASSIC", "GREEN", "AMBER"
        self.font = BbcFont()

        # Framebuffers
        self.fb = pygame.Surface((self.LOGICAL_W, self.LOGICAL_H), depth=32)
        self.hi_fb = pygame.Surface((self.HI_W, self.HI_H), depth=32)
        self.composite_fb = pygame.Surface((self.HI_W, self.HI_H + 64), depth=32)

        # Legacy alias for test backwards compatibility
        self.native_surf = self.fb

        # Dashboard background image decoded from DASHBD.bin (160x96)
        self.dash_surf = pygame.Surface((self.LOGICAL_W, self.DASH_H_BBC), depth=32)
        self._load_dashboard_rom()

        # Gunsight display toggle
        self.show_gunsights: bool = True

        # Flashing counters
        self.upside_down_flasher: int = 0
        self.radar_sweep: float = 0.0

    def _load_dashboard_rom(self) -> None:
        """Decode 3,840 bytes of DASHBD.bin (Rows 20..31 of BBC Mode 5)."""
        data_path = os.path.join(os.path.dirname(__file__), "data", "DASHBD.bin")
        if not os.path.exists(data_path):
            self.dash_surf.fill(self.COLOR_BLACK)
            return

        with open(data_path, "rb") as f:
            data = f.read()

        self.dash_surf.fill(self.COLOR_BLACK)
        idx = 0
        for char_row in range(12):
            for char_col in range(40):
                for line in range(8):
                    if idx >= len(data):
                        break
                    b = data[idx]
                    idx += 1
                    # 4 pixels per byte in Mode 5
                    p0 = ((b >> 7) & 1) | (((b >> 3) & 1) << 1)
                    p1 = ((b >> 6) & 1) | (((b >> 2) & 1) << 1)
                    p2 = ((b >> 5) & 1) | (((b >> 1) & 1) << 1)
                    p3 = ((b >> 4) & 1) | ((b & 1) << 1)

                    palette = [self.COLOR_BLACK, self.COLOR_RED, self.COLOR_YELLOW, self.COLOR_WHITE]
                    base_x = char_col * 4
                    base_y = char_row * 8 + line

                    self.dash_surf.set_at((base_x + 0, base_y), palette[p0])
                    self.dash_surf.set_at((base_x + 1, base_y), palette[p1])
                    self.dash_surf.set_at((base_x + 2, base_y), palette[p2])
                    self.dash_surf.set_at((base_x + 3, base_y), palette[p3])

    def active_surface(self) -> pygame.Surface:
        """Return currently active target framebuffer."""
        return self.hi_fb if self.hires_mode else self.fb

    # -------------------------------------------------------------------------
    # 2D Cohen-Sutherland Line Clipping
    # -------------------------------------------------------------------------
    def _compute_outcode(self, x: float, y: float, xmin: float, ymin: float, xmax: float, ymax: float) -> int:
        code = self.INSIDE
        if x < xmin:
            code |= self.LEFT
        elif x > xmax:
            code |= self.RIGHT
        if y < ymin:
            code |= self.TOP
        elif y > ymax:
            code |= self.BOTTOM
        return code

    def clip_line(
        self,
        x0: float, y0: float,
        x1: float, y1: float,
        xmin: float, ymin: float,
        xmax: float, ymax: float,
    ) -> Optional[Tuple[float, float, float, float]]:
        """Clip a 2D line segment against the rectangular bounding box."""
        code0 = self._compute_outcode(x0, y0, xmin, ymin, xmax, ymax)
        code1 = self._compute_outcode(x1, y1, xmin, ymin, xmax, ymax)

        while True:
            if not (code0 | code1):
                return (x0, y0, x1, y1)
            elif code0 & code1:
                return None
            else:
                code_out = code0 if code0 else code1
                if code_out & self.TOP:
                    x = x0 + (x1 - x0) * (ymin - y0) / (y1 - y0)
                    y = ymin
                elif code_out & self.BOTTOM:
                    x = x0 + (x1 - x0) * (ymax - y0) / (y1 - y0)
                    y = ymax
                elif code_out & self.RIGHT:
                    y = y0 + (y1 - y0) * (xmax - x0) / (x1 - x0)
                    x = xmax
                elif code_out & self.LEFT:
                    y = y0 + (y1 - y0) * (xmin - x0) / (x1 - x0)
                    x = xmin

                if code_out == code0:
                    x0, y0 = x, y
                    code0 = self._compute_outcode(x0, y0, xmin, ymin, xmax, ymax)
                else:
                    x1, y1 = x, y
                    code1 = self._compute_outcode(x1, y1, xmin, ymin, xmax, ymax)

    # -------------------------------------------------------------------------
    # Canopy View 3D World Transformation & Rendering
    # -------------------------------------------------------------------------
    def _resolve_obj(self, pt_id: int) -> int:
        """Traverse objectPoints linked list in 6502 assembly to find owning object ID."""
        curr = OBJECT_POINTS[pt_id]
        visited = set()
        while curr >= 40 and curr not in visited:
            visited.add(curr)
            nxt = curr - 40
            if nxt < len(OBJECT_POINTS):
                curr = OBJECT_POINTS[nxt]
            else:
                break
        return curr if curr < 40 else 0

    def _compute_transformed_points(self, flight: FlightModel) -> Dict[int, Tuple[float, float, float]]:
        """Compute camera body coordinates for all world points."""
        view_offsets = [0, 49152, 16384, 32768]
        view_yaw_offset = view_offsets[flight.view_direction]

        ox1 = (X_OBJECT_HI[1] << 8) | X_OBJECT_LO[1]
        oy1 = (Y_OBJECT_HI[1] << 8) | Y_OBJECT_LO[1]
        oz1 = (Z_OBJECT_HI[1] << 8) | Z_OBJECT_LO[1]

        world_pts: Dict[int, Tuple[int, int, int]] = {}

        # Runway outline and dashes (Object 1)
        world_pts[1] = (ox1, oy1, oz1)
        world_pts[2] = (ox1, oy1, oz1 + 6144)
        world_pts[3] = (ox1 + 256, oy1, oz1 + 6144)
        world_pts[4] = (ox1 + 256, oy1, oz1)
        world_pts[5] = (ox1 + 128, oy1, oz1)
        for i in range(14):
            world_pts[6 + i] = (ox1 + 128, oy1, oz1 + (i + 1) * 384)

        # Other 3D points in the world
        for pt_id in range(len(POINTS)):
            if pt_id in world_pts:
                continue
            obj_id = self._resolve_obj(pt_id)
            if obj_id < 40:
                if 6 <= obj_id <= 9:
                    # Group objects (trees / ground scenery instances)
                    ox = X_GROUP_OBJECT_HI[(obj_id - 6) * 8] << 8
                    oy = 0
                    oz = Z_GROUP_OBJECT_HI[(obj_id - 6) * 8] << 8
                else:
                    ox = (X_OBJECT_HI[obj_id] << 8) | X_OBJECT_LO[obj_id]
                    oy = (Y_OBJECT_HI[obj_id] << 8) | Y_OBJECT_LO[obj_id]
                    oz = (Z_OBJECT_HI[obj_id] << 8) | Z_OBJECT_LO[obj_id]
                px, py, pz, scale = POINTS[pt_id]
                world_pts[pt_id] = (ox + (px << scale), oy + (py << scale), oz + (pz << scale))

        body_pts: Dict[int, Tuple[float, float, float]] = {}
        for pid, (wx, wy, wz) in world_pts.items():
            rx = wx - flight.x_plane
            ry = wy - flight.y_plane
            rz = wz - flight.z_plane

            bx, by, bz = flight.matrices.world_to_body(rx, ry, rz)

            if view_yaw_offset != 0:
                ang = (view_yaw_offset * 2.0 * math.pi) / 65536.0
                cos_a = math.cos(ang)
                sin_a = math.sin(ang)
                nx = bx * cos_a + bz * sin_a
                nz = -bx * sin_a + bz * cos_a
                bx, bz = nx, nz

            body_pts[pid] = (float(bx), float(by), float(bz))

        return body_pts

    # -------------------------------------------------------------------------
    # BBC MODE 5 CANOPY RENDERING (160x160)
    # -------------------------------------------------------------------------
    def _render_canopy_bbc(self, surf: pygame.Surface, flight: FlightModel) -> None:
        surf.fill(self.COLOR_BLACK, rect=pygame.Rect(0, 0, self.LOGICAL_W, self.CANOPY_H_BBC))

        # Ground horizon line
        roll = (flight.z_plane_angle * 2.0 * math.pi) / 65536.0
        pitch = flight.x_plane_angle
        if pitch > 32768:
            pitch = pitch - 65536
        pitch_rad = (pitch * 2.0 * math.pi) / 65536.0
        horizon_y = 96.0 + 512.0 * math.tan(pitch_rad)

        dx = 100.0 * math.cos(roll)
        dy = 100.0 * math.sin(roll)
        clipped_h = self.clip_line(80.0 - dx, horizon_y + dy, 80.0 + dx, horizon_y - dy, 0, 0, 159, 159)
        if clipped_h:
            pygame.draw.line(
                surf, self.COLOR_HORIZON,
                (int(round(clipped_h[0])), int(round(clipped_h[1]))),
                (int(round(clipped_h[2])), int(round(clipped_h[3]))), 1
            )

        body_pts = self._compute_transformed_points(flight)
        z_near = 15.0

        for line_id, (p_start, p_end) in enumerate(LINES):
            if line_id == 0 or p_start not in body_pts or p_end not in body_pts:
                continue
            b0 = list(body_pts[p_start])
            b1 = list(body_pts[p_end])

            if b0[2] <= z_near and b1[2] <= z_near:
                continue

            if b0[2] < z_near:
                t = (z_near - b0[2]) / (b1[2] - b0[2])
                b0[0] += t * (b1[0] - b0[0])
                b0[1] += t * (b1[1] - b0[1])
                b0[2] = z_near
            elif b1[2] < z_near:
                t = (z_near - b1[2]) / (b0[2] - b1[2])
                b1[0] += t * (b0[0] - b1[0])
                b1[1] += t * (b0[1] - b1[1])
                b1[2] = z_near

            sx0 = 80.0 + 256.0 * (b0[0] / b0[2])
            sy0 = 96.0 - 512.0 * (b0[1] / b0[2])
            sx1 = 80.0 + 256.0 * (b1[0] / b1[2])
            sy1 = 96.0 - 512.0 * (b1[1] / b1[2])

            clipped = self.clip_line(sx0, sy0, sx1, sy1, 0, 0, 159, 159)
            if clipped:
                pygame.draw.line(
                    surf, self.COLOR_WHITE,
                    (int(round(clipped[0])), int(round(clipped[1]))),
                    (int(round(clipped[2])), int(round(clipped[3]))), 1
                )

        # Bullets
        for bullet in flight.bullets:
            bx, by, bz = flight.matrices.world_to_body(
                bullet.x - flight.x_plane, bullet.y - flight.y_plane, bullet.z - flight.z_plane
            )
            if bz > 10:
                sx = 80.0 + 256.0 * (bx / bz)
                sy = 96.0 - 512.0 * (by / bz)
                if 0 <= sx < 160 and 0 <= sy < 160:
                    pygame.draw.circle(surf, self.COLOR_AMBER, (int(sx), int(sy)), 1)

        # Aliens in The Theme
        if flight.theme_active:
            for alien in flight.aliens:
                if not alien.is_alive:
                    continue
                ax, ay, az = flight.matrices.world_to_body(
                    alien.x - flight.x_plane, alien.y - flight.y_plane, alien.z - flight.z_plane
                )
                if az > 20:
                    asx = 80.0 + 256.0 * (ax / az)
                    asy = 96.0 - 512.0 * (ay / az)
                    if -50 <= asx < 210 and -50 <= asy < 210:
                        size = max(2, int((160 * alien.scale * 16) / az))
                        alien_pts = [
                            (asx, asy - size), (asx + size, asy),
                            (asx, asy + size), (asx - size, asy)
                        ]
                        for i in range(4):
                            p1, p2 = alien_pts[i], alien_pts[(i + 1) % 4]
                            clipped = self.clip_line(p1[0], p1[1], p2[0], p2[1], 0, 0, 159, 159)
                            if clipped:
                                pygame.draw.line(
                                    surf, self.COLOR_GREEN,
                                    (int(clipped[0]), int(clipped[1])),
                                    (int(clipped[2]), int(clipped[3])), 1
                                )

        # Canopy arch rivets
        for rx, ry in [(2, 2), (157, 2), (2, 157), (157, 157), (40, 0), (120, 0), (0, 40), (159, 40), (0, 120), (159, 120)]:
            surf.set_at((rx, ry), self.COLOR_WHITE)
        pygame.draw.line(surf, self.COLOR_WHITE, (0, 159), (159, 159), 1)

        # Reflector gunsight
        if self.show_gunsights and flight.view_direction == 0:
            cx, cy = 80, 56
            surf.set_at((cx, cy), self.COLOR_AMBER)
            for dx, dy in [(-1, 0), (1, 0), (0, -1), (0, 1)]:
                surf.set_at((cx + dx, cy + dy), self.COLOR_AMBER)
            for deg in range(0, 360, 45):
                rad = math.radians(deg)
                surf.set_at((int(cx + 14 * math.cos(rad)), int(cy + 14 * math.sin(rad))), self.COLOR_AMBER)

        # HUD Alerts
        if flight.stalling:
            self.font.render_text(surf, "STALL", 60, 20, color=self.COLOR_RED)
        if flight.g_force_high:
            self.font.render_text(surf, "G", 76, 32, color=self.COLOR_AMBER)
        if flight.score_banner:
            self.font.render_text(surf, flight.score_banner, 10, 6, color=self.COLOR_WHITE)

    # -------------------------------------------------------------------------
    # NATIVE HI-RES VECTOR CANOPY RENDERING (1024x480)
    # -------------------------------------------------------------------------
    def _render_canopy_hires(self, surf: pygame.Surface, flight: FlightModel) -> None:
        canopy_rect = pygame.Rect(0, 0, self.HI_W, self.CANOPY_H_HI)
        surf.fill(self.COLOR_BLACK, rect=canopy_rect)

        # Canopy Center: (512, 288), Field of View Scale: (1638.4, 1536.0)
        cx_hi = 512.0
        cy_hi = 288.0
        fov_x = 1638.4
        fov_y = 1536.0

        # Ground horizon line spanning full viewport
        roll = (flight.z_plane_angle * 2.0 * math.pi) / 65536.0
        pitch = flight.x_plane_angle
        if pitch > 32768:
            pitch = pitch - 65536
        pitch_rad = (pitch * 2.0 * math.pi) / 65536.0
        horizon_y = cy_hi + fov_y * math.tan(pitch_rad)

        h_len = 1200.0
        dx = h_len * math.cos(roll)
        dy = h_len * math.sin(roll)
        clipped_h = self.clip_line(
            cx_hi - dx, horizon_y + dy,
            cx_hi + dx, horizon_y - dy,
            0, 0, self.HI_W - 1, self.CANOPY_H_HI - 1
        )
        if clipped_h:
            pygame.draw.aaline(
                surf, self.COLOR_HORIZON,
                (clipped_h[0], clipped_h[1]),
                (clipped_h[2], clipped_h[3])
            )

        body_pts = self._compute_transformed_points(flight)
        z_near = 15.0

        # Draw anti-aliased 3D wireframe vectors
        for line_id, (p_start, p_end) in enumerate(LINES):
            if line_id == 0 or p_start not in body_pts or p_end not in body_pts:
                continue
            b0 = list(body_pts[p_start])
            b1 = list(body_pts[p_end])

            if b0[2] <= z_near and b1[2] <= z_near:
                continue

            if b0[2] < z_near:
                t = (z_near - b0[2]) / (b1[2] - b0[2])
                b0[0] += t * (b1[0] - b0[0])
                b0[1] += t * (b1[1] - b0[1])
                b0[2] = z_near
            elif b1[2] < z_near:
                t = (z_near - b1[2]) / (b0[2] - b1[2])
                b1[0] += t * (b0[0] - b1[0])
                b1[1] += t * (b0[1] - b1[1])
                b1[2] = z_near

            sx0 = cx_hi + fov_x * (b0[0] / b0[2])
            sy0 = cy_hi - fov_y * (b0[1] / b0[2])
            sx1 = cx_hi + fov_x * (b1[0] / b1[2])
            sy1 = cy_hi - fov_y * (b1[1] / b1[2])

            clipped = self.clip_line(sx0, sy0, sx1, sy1, 0, 0, self.HI_W - 1, self.CANOPY_H_HI - 1)
            if clipped:
                pygame.draw.aaline(
                    surf, self.COLOR_WHITE,
                    (clipped[0], clipped[1]),
                    (clipped[2], clipped[3])
                )

        # Bullets with glowing tracers
        for bullet in flight.bullets:
            bx, by, bz = flight.matrices.world_to_body(
                bullet.x - flight.x_plane, bullet.y - flight.y_plane, bullet.z - flight.z_plane
            )
            if bz > 10:
                sx = cx_hi + fov_x * (bx / bz)
                sy = cy_hi - fov_y * (by / bz)
                if 0 <= sx < self.HI_W and 0 <= sy < self.CANOPY_H_HI:
                    pygame.draw.circle(surf, self.COLOR_AMBER, (int(sx), int(sy)), 3)
                    pygame.draw.circle(surf, self.COLOR_WHITE, (int(sx), int(sy)), 1)

        # Aliens in The Theme with anti-aliased geometry
        if flight.theme_active:
            for alien in flight.aliens:
                if not alien.is_alive:
                    continue
                ax, ay, az = flight.matrices.world_to_body(
                    alien.x - flight.x_plane, alien.y - flight.y_plane, alien.z - flight.z_plane
                )
                if az > 20:
                    asx = cx_hi + fov_x * (ax / az)
                    asy = cy_hi - fov_y * (ay / az)
                    if -100 <= asx < self.HI_W + 100 and -100 <= asy < self.CANOPY_H_HI + 100:
                        size = max(6.0, (1024.0 * alien.scale * 16.0) / az)
                        alien_pts = [
                            (asx, asy - size), (asx + size, asy),
                            (asx, asy + size), (asx - size, asy)
                        ]
                        for i in range(4):
                            p1, p2 = alien_pts[i], alien_pts[(i + 1) % 4]
                            clipped = self.clip_line(p1[0], p1[1], p2[0], p2[1], 0, 0, self.HI_W - 1, self.CANOPY_H_HI - 1)
                            if clipped:
                                pygame.draw.aaline(
                                    surf, self.COLOR_GREEN,
                                    (clipped[0], clipped[1]),
                                    (clipped[2], clipped[3])
                                )
                        # Inner cross
                        pygame.draw.circle(surf, self.COLOR_YELLOW, (int(asx), int(asy)), max(2, int(size * 0.2)))

        # Canopy boundary & arch
        pygame.draw.line(surf, self.COLOR_WHITE, (0, self.CANOPY_H_HI - 1), (self.HI_W - 1, self.CANOPY_H_HI - 1), 2)
        # Canopy corner rivets
        for rx, ry in [
            (8, 8), (self.HI_W - 8, 8), (8, self.CANOPY_H_HI - 8), (self.HI_W - 8, self.CANOPY_H_HI - 8),
            (256, 4), (768, 4), (4, 160), (self.HI_W - 4, 160), (4, 320), (self.HI_W - 4, 320)
        ]:
            pygame.draw.circle(surf, self.COLOR_DIM_WHITE, (rx, ry), 3)
            pygame.draw.circle(surf, self.COLOR_WHITE, (rx, ry), 1)

        # High-Resolution Reflector Gunsight
        if self.show_gunsights and flight.view_direction == 0:
            gx, gy = 512, 175
            # Center luminous pip
            pygame.draw.circle(surf, self.COLOR_AMBER, (gx, gy), 4)
            pygame.draw.circle(surf, self.COLOR_WHITE, (gx, gy), 1)
            # Concentric reticle rings
            for r_rad in (32, 70):
                circle_pts = []
                for deg in range(64):
                    rad = math.radians(deg * 360.0 / 64.0)
                    circle_pts.append((gx + r_rad * math.cos(rad), gy + r_rad * math.sin(rad)))
                for i in range(len(circle_pts)):
                    pygame.draw.aaline(surf, self.COLOR_AMBER, circle_pts[i], circle_pts[(i + 1) % len(circle_pts)])
            # Radial cross tick marks
            for deg in (0, 45, 90, 135, 180, 225, 270, 315):
                rad = math.radians(deg)
                x0 = gx + 60 * math.cos(rad)
                y0 = gy + 60 * math.sin(rad)
                x1 = gx + 82 * math.cos(rad)
                y1 = gy + 82 * math.sin(rad)
                pygame.draw.aaline(surf, self.COLOR_AMBER, (x0, y0), (x1, y1))

        # TrueType HUD Alerts & Warnings
        if flight.stalling:
            self.font.draw_text_hi(surf, "STALL", 512, 40, color=self.COLOR_RED, size="lg", center_x=True)
        if flight.g_force_high:
            self.font.draw_text_hi(surf, "HIGH G", 512, 85, color=self.COLOR_AMBER, size="med", center_x=True)
        if flight.score_banner:
            self.font.draw_text_hi(surf, flight.score_banner, 512, 12, color=self.COLOR_WHITE, size="med", center_x=True)

        # View indicator in top-left
        view_names = ["FORWARD", "LEFT", "RIGHT", "REAR"]
        self.font.draw_text_hi(surf, f"VIEW: {view_names[flight.view_direction]}", 24, 16, color=self.COLOR_CYAN, size="sm")

    # -------------------------------------------------------------------------
    # BBC MODE 5 DASHBOARD RENDERING (160x96)
    # -------------------------------------------------------------------------
    def _draw_dial_needle(
        self, surf: pygame.Surface, center: Tuple[int, int], angle_rad: float, length: int, color: Tuple[int, int, int] = (245, 245, 245)
    ) -> None:
        cx, cy = center
        nx = cx + int(round(length * math.cos(angle_rad)))
        ny = cy - int(round(length * math.sin(angle_rad)))
        pygame.draw.line(surf, color, (cx, cy), (nx, ny), 1)

    def _render_dashboard_bbc(self, surf: pygame.Surface, flight: FlightModel) -> None:
        surf.blit(self.dash_surf, (0, self.CANOPY_H_BBC))

        # 1. Compass
        heading_rad = (flight.y_plane_angle * 2.0 * math.pi) / 65536.0
        self._draw_dial_needle(surf, self.POS_COMPASS_BBC, heading_rad, length=7)

        # 2. Airspeed Indicator
        airspeed = max(0.0, (flight.z_velocity_p * 125.0) / 3072.0)
        spd_fraction = min(1.0, airspeed / 400.0)
        spd_angle = math.radians(225.0 - spd_fraction * 270.0)
        self._draw_dial_needle(surf, self.POS_AIRSPEED_BBC, spd_angle, length=8)

        # 3. Altimeter (Dual hands)
        alt_feet = max(0, flight.y_plane // 4)
        hundreds_angle = math.radians((alt_feet % 1000) * 360.0 / 1000.0 - 90)
        thousands_angle = math.radians((alt_feet % 10000) * 360.0 / 10000.0 - 90)
        self._draw_dial_needle(surf, self.POS_ALTIMETER_BBC, thousands_angle, length=5)
        self._draw_dial_needle(surf, self.POS_ALTIMETER_BBC, hundreds_angle, length=8)

        # 4. Vertical Speed Indicator
        vsi = max(-2000, min(2000, flight.y_velocity * 4))
        vsi_angle = math.radians(-90 + (vsi / 2000.0) * 80)
        self._draw_dial_needle(surf, self.POS_VSI_BBC, vsi_angle, length=8)

        # 5. Turn & Slip
        turn_deflection = max(-8, min(8, flight.y_turn >> 5))
        slip_deflection = max(-8, min(8, flight.x_turn >> 6))
        cx, cy = self.POS_TURN_SLIP_BBC
        pygame.draw.line(surf, self.COLOR_WHITE, (cx, cy), (cx + turn_deflection, cy - 8), 1)
        pygame.draw.line(surf, self.COLOR_WHITE, (cx + slip_deflection - 1, cy + 6), (cx + slip_deflection + 1, cy + 6), 1)

        # 6. Artificial Horizon
        cx, cy = self.POS_HORIZON_BBC
        roll = (flight.z_plane_angle * 2.0 * math.pi) / 65536.0
        pitch = flight.x_plane_angle
        if pitch > 32768:
            pitch = pitch - 65536
        offset_y = pitch / 128.0
        h_len = 8.0
        hx0 = cx - h_len * math.cos(roll)
        hy0 = cy + offset_y + h_len * math.sin(roll)
        hx1 = cx + h_len * math.cos(roll)
        hy1 = cy + offset_y - h_len * math.sin(roll)
        clipped_h = self.clip_line(hx0, hy0, hx1, hy1, cx - 11, cy - 11, cx + 11, cy + 11)
        if clipped_h:
            pygame.draw.line(surf, self.COLOR_WHITE, (int(round(clipped_h[0])), int(round(clipped_h[1]))), (int(round(clipped_h[2])), int(round(clipped_h[3]))), 1)

        # 7. Joystick & Rudder Bar
        j_cx, j_cy = self.POS_JOYSTICK_BBC
        stick_x = j_cx + (flight.aileron_pos >> 4)
        stick_y = j_cy + (flight.elevator_pos >> 4)
        pygame.draw.line(surf, self.COLOR_WHITE, (j_cx - 5, stick_y), (j_cx + 5, stick_y), 1)
        pygame.draw.line(surf, self.COLOR_WHITE, (stick_x, j_cy - 8), (stick_x, j_cy + 8), 1)

        # Rudder indicator bar below joystick crosshair (x=80, y=232)
        rudder_deflection = max(-8, min(8, flight.rudder_pos >> 4))
        rx = j_cx + rudder_deflection
        pygame.draw.line(surf, self.COLOR_WHITE, (rx, 230), (rx, 234), 2)

        # 8. Fuel Level Gauge (Column at x=2..3, y=166..231)
        if flight.fuel > 0:
            fuel_h = max(0, min(65, flight.fuel))
            fuel_top = 231 - fuel_h
            f_col = self.COLOR_YELLOW if flight.fuel > 15 else self.COLOR_RED
            pygame.draw.line(surf, f_col, (2, 231), (2, fuel_top), 1)
            pygame.draw.line(surf, f_col, (3, 231), (3, fuel_top), 1)

        # 9. Engine Thrust / Throttle Indicator (Bar above radar at x=124..154, y=166..172)
        thrust_frac = max(0.0, min(1.0, flight.throttle / 1280.0))
        thrust_x = 124 + int(thrust_frac * 30.0)
        pygame.draw.line(surf, self.COLOR_WHITE, (thrust_x, 166), (thrust_x, 172), 2)

        # 10. Status Lamps
        if flight.theme_active:
            surf.set_at(self.POS_LAMP_THEME_BBC, self.COLOR_RED)
        if flight.uc_status == 1:
            surf.set_at(self.POS_LAMP_GEAR_BBC, self.COLOR_GREEN)
        if flight.flaps_status == 1:
            surf.set_at(self.POS_LAMP_FLAPS_BBC, self.COLOR_AMBER)
        if flight.brakes_status == 1:
            surf.set_at(self.POS_LAMP_BRAKES_BBC, self.COLOR_AMBER)

        # 11. Radar
        rcx, rcy = self.POS_RADAR_BBC
        surf.set_at((rcx, rcy), self.COLOR_WHITE)
        radar_scale = 14.0 / 65536.0
        rwy_x = (X_OBJECT_HI[1] << 8) | X_OBJECT_LO[1]
        rwy_z = (Z_OBJECT_HI[1] << 8) | Z_OBJECT_LO[1]
        rx = rcx + int((rwy_x - flight.x_plane) * radar_scale)
        ry = rcy - int((rwy_z - flight.z_plane) * radar_scale)
        if (rx - rcx)**2 + (ry - rcy)**2 <= 196:
            surf.set_at((rx, ry), self.COLOR_WHITE)
        if flight.theme_active:
            for alien in flight.aliens:
                if not alien.is_alive:
                    continue
                ax = rcx + int((alien.x - flight.x_plane) * radar_scale)
                ay = rcy - int((alien.z - flight.z_plane) * radar_scale)
                if (ax - rcx)**2 + (ay - rcy)**2 <= 196:
                    surf.set_at((ax, ay), self.COLOR_RED)

    # -------------------------------------------------------------------------
    # NATIVE HI-RES VECTOR COCKPIT DASHBOARD (1024x288 at y0=480)
    # -------------------------------------------------------------------------
    def _draw_vector_dial_bezel(
        self, surf: pygame.Surface, cx: int, cy: int, r: int, label: str = ""
    ) -> None:
        """Draw circular anti-aliased double bezels with cardinal tick marks."""
        # Outer dark ring & inner crisp white bezel
        pygame.draw.circle(surf, self.COLOR_DARK_GRAY, (cx, cy), r + 4, 3)
        pygame.draw.circle(surf, self.COLOR_BLACK, (cx, cy), r)
        circle_pts = []
        for deg in range(48):
            rad = math.radians(deg * 360.0 / 48.0)
            circle_pts.append((cx + r * math.cos(rad), cy + r * math.sin(rad)))
        for i in range(len(circle_pts)):
            pygame.draw.aaline(surf, self.COLOR_WHITE, circle_pts[i], circle_pts[(i + 1) % len(circle_pts)])

        # Dial label
        if label:
            self.font.draw_text_hi(surf, label, cx, cy + r - 22, color=self.COLOR_CYAN, size="sm", center_x=True)

    def _draw_vector_needle(
        self, surf: pygame.Surface, cx: int, cy: int, angle_rad: float, length: int,
        width: int = 2, color: Tuple[int, int, int] = (255, 255, 255), tip_color: Optional[Tuple[int, int, int]] = None
    ) -> None:
        """Draw smooth tapered sub-pixel analog needle with center hub."""
        cos_a = math.cos(angle_rad)
        sin_a = math.sin(angle_rad)
        nx = cx + length * cos_a
        ny = cy - length * sin_a

        # Needle body
        pygame.draw.line(surf, color, (cx, cy), (int(round(nx)), int(round(ny))), width)
        if tip_color:
            tx = cx + int(round(length * 0.7 * cos_a))
            ty = cy - int(round(length * 0.7 * sin_a))
            pygame.draw.line(surf, tip_color, (tx, ty), (int(round(nx)), int(round(ny))), width)

        # Center hub
        pygame.draw.circle(surf, self.COLOR_DARK_GRAY, (cx, cy), 5)
        pygame.draw.circle(surf, self.COLOR_WHITE, (cx, cy), 2)

    def _render_dashboard_hires(self, surf: pygame.Surface, flight: FlightModel) -> None:
        y0 = self.CANOPY_H_HI  # 480
        w = self.HI_W          # 1024
        h = self.DASH_H_HI     # 288

        # 1. Cockpit Binnacle Background & Dividing Separators
        pygame.draw.rect(surf, self.COLOR_PANEL_BG, (0, y0, w, h))
        pygame.draw.line(surf, self.COLOR_WHITE, (0, y0), (w, y0), 2)

        # Subtle vertical dividers separating instrument clusters
        pygame.draw.line(surf, self.COLOR_DARK_GRAY, (52, y0), (52, y0 + h), 1)
        pygame.draw.line(surf, self.COLOR_DARK_GRAY, (244, y0), (244, y0 + h), 1)
        pygame.draw.line(surf, self.COLOR_DARK_GRAY, (436, y0), (436, y0 + h), 1)
        pygame.draw.line(surf, self.COLOR_DARK_GRAY, (588, y0), (588, y0 + h), 1)
        pygame.draw.line(surf, self.COLOR_DARK_GRAY, (768, y0), (768, y0 + h), 1)

        # ---------------------------------------------------------------------
        # GAUGES CLUSTER 1 (Left): Throttle Lever & Power Scale
        # ---------------------------------------------------------------------
        throt_r = pygame.Rect(14, y0 + 18, 24, h - 36)
        pygame.draw.rect(surf, self.COLOR_BLACK, throt_r)
        pygame.draw.rect(surf, self.COLOR_WHITE, throt_r, 1)
        throt_frac = max(0.0, min(1.0, flight.throttle / 1280.0))
        fill_h = int(throt_frac * (throt_r.height - 4))
        if fill_h > 0:
            fill_col = self.COLOR_GREEN if throt_frac > 0.75 else self.COLOR_AMBER
            pygame.draw.rect(surf, fill_col, (throt_r.x + 2, throt_r.bottom - 2 - fill_h, throt_r.width - 4, fill_h))
        # Throttle graduation ticks
        for i in range(5):
            ty = throt_r.bottom - int(i * (throt_r.height / 4))
            pygame.draw.line(surf, self.COLOR_DIM_WHITE, (throt_r.right, ty), (throt_r.right + 4, ty), 1)
        self.font.draw_text_hi(surf, "THR", 26, y0 + h - 16, color=self.COLOR_CYAN, size="sm", center_x=True)

        # ---------------------------------------------------------------------
        # GAUGES CLUSTER 2: Airspeed Indicator (ASI) & Altimeter
        # ---------------------------------------------------------------------
        # Airspeed Indicator (top dial at cx=148, cy=y0 + 72, r=54)
        asi_cx, asi_cy, asi_r = 148, y0 + 72, 54
        self._draw_vector_dial_bezel(surf, asi_cx, asi_cy, asi_r, label="")
        self.font.draw_text_hi(surf, "ASI", asi_cx, asi_cy + 18, color=self.COLOR_CYAN, size="sm", center_x=True)
        # ASI Ticks and Numerals: 0..400 mph
        for spd in range(0, 401, 40):
            frac = spd / 400.0
            ang = math.radians(225 - frac * 270)
            tx0 = asi_cx + int(round((asi_r - 6) * math.cos(ang)))
            ty0 = asi_cy - int(round((asi_r - 6) * math.sin(ang)))
            tx1 = asi_cx + int(round((asi_r - 2) * math.cos(ang)))
            ty1 = asi_cy - int(round((asi_r - 2) * math.sin(ang)))
            pygame.draw.line(surf, self.COLOR_WHITE, (tx0, ty0), (tx1, ty1), 1)
            if spd in (80, 160, 240, 320, 400):
                lbl_x = asi_cx + int(round((asi_r - 15) * math.cos(ang)))
                lbl_y = asi_cy - int(round((asi_r - 15) * math.sin(ang)))
                self.font.draw_text_hi(surf, str(spd // 10), lbl_x, lbl_y - 6, color=self.COLOR_WHITE, size="sm", center_x=True)

        airspeed = max(0.0, (flight.z_velocity_p * 125.0) / 3072.0)
        spd_fraction = min(1.0, airspeed / 400.0)
        spd_angle = math.radians(225.0 - spd_fraction * 270.0)
        self._draw_vector_needle(surf, asi_cx, asi_cy, spd_angle, length=44, width=2, color=self.COLOR_WHITE, tip_color=self.COLOR_YELLOW)

        # Altimeter (bottom dial at cx=148, cy=y0 + 204, r=54)
        alt_cx, alt_cy, alt_r = 148, y0 + 204, 54
        self._draw_vector_dial_bezel(surf, alt_cx, alt_cy, alt_r, label="")
        self.font.draw_text_hi(surf, "ALT", alt_cx, alt_cy - 24, color=self.COLOR_CYAN, size="sm", center_x=True)
        for num in range(10):
            ang = math.radians(90 - num * 36.0)
            tx0 = alt_cx + int(round((alt_r - 6) * math.cos(ang)))
            ty0 = alt_cy - int(round((alt_r - 6) * math.sin(ang)))
            tx1 = alt_cx + int(round((alt_r - 2) * math.cos(ang)))
            ty1 = alt_cy - int(round((alt_r - 2) * math.sin(ang)))
            pygame.draw.line(surf, self.COLOR_WHITE, (tx0, ty0), (tx1, ty1), 1)
            lbl_x = alt_cx + int(round((alt_r - 15) * math.cos(ang)))
            lbl_y = alt_cy - int(round((alt_r - 15) * math.sin(ang)))
            self.font.draw_text_hi(surf, str(num), lbl_x, lbl_y - 6, color=self.COLOR_WHITE, size="sm", center_x=True)

        alt_feet = max(0, flight.y_plane // 4)
        thousands_angle = math.radians(90 - (alt_feet % 10000) * 360.0 / 10000.0)
        hundreds_angle = math.radians(90 - (alt_feet % 1000) * 360.0 / 1000.0)
        # Short broad needle (thousands)
        self._draw_vector_needle(surf, alt_cx, alt_cy, thousands_angle, length=28, width=4, color=self.COLOR_DIM_WHITE)
        # Long slender needle (hundreds)
        self._draw_vector_needle(surf, alt_cx, alt_cy, hundreds_angle, length=44, width=2, color=self.COLOR_WHITE, tip_color=self.COLOR_AMBER)

        # ---------------------------------------------------------------------
        # GAUGES CLUSTER 3: Artificial Horizon & Compass
        # ---------------------------------------------------------------------
        # Artificial Horizon (top dial at cx=340, cy=y0 + 72, r=54)
        ah_cx, ah_cy, ah_r = 340, y0 + 72, 54
        self._draw_vector_dial_bezel(surf, ah_cx, ah_cy, ah_r, label="")
        roll = (flight.z_plane_angle * 2.0 * math.pi) / 65536.0
        pitch = flight.x_plane_angle
        if pitch > 32768:
            pitch = pitch - 65536
        offset_y = (pitch / 64.0) * 1.5

        # Moving horizon bar clipped inside circle
        cos_r = math.cos(roll)
        sin_r = math.sin(roll)
        hx0 = ah_cx - 45 * cos_r
        hy0 = ah_cy + offset_y + 45 * sin_r
        hx1 = ah_cx + 45 * cos_r
        hy1 = ah_cy + offset_y - 45 * sin_r
        clipped_ah = self.clip_line(hx0, hy0, hx1, hy1, ah_cx - 44, ah_cy - 44, ah_cx + 44, ah_cy + 44)
        if clipped_ah:
            pygame.draw.line(surf, self.COLOR_WHITE, (int(clipped_ah[0]), int(clipped_ah[1])), (int(clipped_ah[2]), int(clipped_ah[3])), 2)

        # Fixed aircraft miniature symbol (wings & center pip)
        pygame.draw.line(surf, self.COLOR_YELLOW, (ah_cx - 24, ah_cy), (ah_cx - 8, ah_cy), 2)
        pygame.draw.line(surf, self.COLOR_YELLOW, (ah_cx + 8, ah_cy), (ah_cx + 24, ah_cy), 2)
        pygame.draw.circle(surf, self.COLOR_YELLOW, (ah_cx, ah_cy), 3)

        # Flashing inverted flight alert
        if abs(flight.z_plane_angle) > 16384:
            self.upside_down_flasher = (self.upside_down_flasher + 1) % 8
            if self.upside_down_flasher < 4:
                pygame.draw.line(surf, self.COLOR_RED, (ah_cx - 20, ah_cy - 36), (ah_cx + 20, ah_cy - 36), 2)

        # Compass (bottom dial at cx=340, cy=y0 + 204, r=54)
        comp_cx, comp_cy, comp_r = 340, y0 + 204, 54
        self._draw_vector_dial_bezel(surf, comp_cx, comp_cy, comp_r, label="")
        cardinals = [(0, "N", self.COLOR_RED), (90, "E", self.COLOR_YELLOW), (180, "S", self.COLOR_WHITE), (270, "W", self.COLOR_YELLOW)]
        for deg, card, col in cardinals:
            ang = math.radians(90 - deg)
            lx = comp_cx + int(round((comp_r - 16) * math.cos(ang)))
            ly = comp_cy - int(round((comp_r - 16) * math.sin(ang)))
            self.font.draw_text_hi(surf, card, lx, ly - 6, color=col, size="sm", center_x=True)

        heading_angle = math.radians(90 - (flight.y_plane_angle * 360.0 / 65536.0))
        self._draw_vector_needle(surf, comp_cx, comp_cy, heading_angle, length=44, width=3, color=self.COLOR_RED, tip_color=self.COLOR_WHITE)

        # ---------------------------------------------------------------------
        # GAUGES CLUSTER 4 (Center): Joystick & Flight Controls Console
        # ---------------------------------------------------------------------
        jbox_r = pygame.Rect(452, y0 + 16, 120, h - 32)
        pygame.draw.rect(surf, self.COLOR_BLACK, jbox_r)
        pygame.draw.rect(surf, self.COLOR_WHITE, jbox_r, 1)

        # Stick Crosshair Box
        grid_r = pygame.Rect(jbox_r.x + 10, jbox_r.y + 10, jbox_r.width - 20, 160)
        pygame.draw.rect(surf, self.COLOR_DARK_GRAY, grid_r, 1)
        gcx, gcy = grid_r.centerx, grid_r.centery
        pygame.draw.line(surf, self.COLOR_DARK_GRAY, (gcx, grid_r.top), (gcx, grid_r.bottom), 1)
        pygame.draw.line(surf, self.COLOR_DARK_GRAY, (grid_r.left, gcy), (grid_r.right, gcy), 1)

        # Deflection indicator
        stick_px = gcx + int((flight.aileron_pos / 128.0) * (grid_r.width // 2 - 4))
        stick_py = gcy + int((flight.elevator_pos / 128.0) * (grid_r.height // 2 - 4))
        pygame.draw.circle(surf, self.COLOR_YELLOW, (stick_px, stick_py), 5)
        pygame.draw.line(surf, self.COLOR_WHITE, (stick_px - 8, stick_py), (stick_px + 8, stick_py), 1)
        pygame.draw.line(surf, self.COLOR_WHITE, (stick_px, stick_py - 8), (stick_px, stick_py + 8), 1)

        # Rudder Pedals Bar at bottom
        rud_y = grid_r.bottom + 24
        pygame.draw.line(surf, self.COLOR_DIM_WHITE, (grid_r.left, rud_y), (grid_r.right, rud_y), 1)
        rud_x = gcx + int((flight.rudder_pos / 128.0) * (grid_r.width // 2 - 4))
        pygame.draw.rect(surf, self.COLOR_CYAN, (rud_x - 4, rud_y - 6, 8, 12))
        self.font.draw_text_hi(surf, "CONTROLS", jbox_r.centerx, jbox_r.bottom - 18, color=self.COLOR_CYAN, size="sm", center_x=True)

        # ---------------------------------------------------------------------
        # GAUGES CLUSTER 5: Vertical Speed Indicator (VSI) & Turn/Slip
        # ---------------------------------------------------------------------
        # VSI (top dial at cx=676, cy=y0 + 72, r=54)
        vsi_cx, vsi_cy, vsi_r = 676, y0 + 72, 54
        self._draw_vector_dial_bezel(surf, vsi_cx, vsi_cy, vsi_r, label="")
        self.font.draw_text_hi(surf, "VSI", vsi_cx + 18, vsi_cy - 6, color=self.COLOR_CYAN, size="sm", center_x=True)
        # Scale ticks: Level flight is at 9 o'clock (180 deg)
        for tick_idx in range(-3, 4):
            t_ang = math.radians(180 + tick_idx * 25.0)
            tx0 = vsi_cx + int(round((vsi_r - 6) * math.cos(t_ang)))
            ty0 = vsi_cy - int(round((vsi_r - 6) * math.sin(t_ang)))
            tx1 = vsi_cx + int(round((vsi_r - 2) * math.cos(t_ang)))
            ty1 = vsi_cy - int(round((vsi_r - 2) * math.sin(t_ang)))
            pygame.draw.line(surf, self.COLOR_WHITE, (tx0, ty0), (tx1, ty1), 1)

        vsi = max(-2000, min(2000, flight.y_velocity * 4))
        vsi_angle = math.radians(180 + (vsi / 2000.0) * 75)
        self._draw_vector_needle(surf, vsi_cx, vsi_cy, vsi_angle, length=44, width=2, color=self.COLOR_WHITE, tip_color=self.COLOR_CYAN)

        # Turn & Slip Indicator (bottom dial at cx=676, cy=y0 + 204, r=54)
        ts_cx, ts_cy, ts_r = 676, y0 + 204, 54
        self._draw_vector_dial_bezel(surf, ts_cx, ts_cy, ts_r, label="")
        self.font.draw_text_hi(surf, "L", ts_cx - 32, ts_cy - 12, color=self.COLOR_WHITE, size="sm")
        self.font.draw_text_hi(surf, "R", ts_cx + 24, ts_cy - 12, color=self.COLOR_WHITE, size="sm")

        # Turn needle
        turn_deflection = max(-32.0, min(32.0, (flight.y_turn / 32.0)))
        pygame.draw.line(surf, self.COLOR_WHITE, (ts_cx, ts_cy), (int(ts_cx + turn_deflection), ts_cy - 38), 2)
        # Slip ball / tube
        slip_deflection = max(-24.0, min(24.0, (flight.x_turn / 64.0)))
        pygame.draw.rect(surf, self.COLOR_DARK_GRAY, (ts_cx - 28, ts_cy + 18, 56, 14), 1)
        pygame.draw.circle(surf, self.COLOR_WHITE, (int(ts_cx + slip_deflection), ts_cy + 25), 5)

        # ---------------------------------------------------------------------
        # GAUGES CLUSTER 6 (Right): Fuel Bar, 25-Mile Radar & Status Lamps
        # ---------------------------------------------------------------------
        # Fuel Capacity Gauge (horizontal bar at top)
        fuel_r = pygame.Rect(788, y0 + 16, 216, 20)
        pygame.draw.rect(surf, self.COLOR_BLACK, fuel_r)
        pygame.draw.rect(surf, self.COLOR_WHITE, fuel_r, 1)
        fuel_frac = max(0.0, min(1.0, flight.fuel / 65.0))
        fuel_w = int(fuel_frac * (fuel_r.width - 4))
        if fuel_w > 0:
            f_col = self.COLOR_GREEN if fuel_frac > 0.35 else (self.COLOR_AMBER if fuel_frac > 0.15 else self.COLOR_RED)
            pygame.draw.rect(surf, f_col, (fuel_r.x + 2, fuel_r.y + 2, fuel_w, fuel_r.height - 4))
        self.font.draw_text_hi(surf, f"FUEL: {flight.fuel} GAL", fuel_r.centerx, fuel_r.y + 2, color=self.COLOR_WHITE, size="sm", center_x=True)

        # 25-Mile Top-Down Radar Display
        radar_cx, radar_cy, radar_r = 896, y0 + 145, 68
        # CRT scope surround
        pygame.draw.rect(surf, self.COLOR_BLACK, (radar_cx - radar_r - 8, radar_cy - radar_r - 8, (radar_r + 8) * 2, (radar_r + 8) * 2))
        pygame.draw.rect(surf, self.COLOR_WHITE, (radar_cx - radar_r - 8, radar_cy - radar_r - 8, (radar_r + 8) * 2, (radar_r + 8) * 2), 1)
        pygame.draw.circle(surf, (8, 24, 16), (radar_cx, radar_cy), radar_r)
        pygame.draw.circle(surf, self.COLOR_GREEN, (radar_cx, radar_cy), radar_r, 1)
        pygame.draw.circle(surf, (20, 60, 35), (radar_cx, radar_cy), radar_r // 2, 1)
        pygame.draw.line(surf, (20, 60, 35), (radar_cx - radar_r, radar_cy), (radar_cx + radar_r, radar_cy), 1)
        pygame.draw.line(surf, (20, 60, 35), (radar_cx, radar_cy - radar_r), (radar_cx, radar_cy + radar_r), 1)

        # Center Spitfire symbol
        pygame.draw.line(surf, self.COLOR_WHITE, (radar_cx - 5, radar_cy), (radar_cx + 5, radar_cy), 1)
        pygame.draw.line(surf, self.COLOR_WHITE, (radar_cx, radar_cy - 5), (radar_cx, radar_cy + 5), 1)

        # Runway blip
        radar_scale = radar_r / 65536.0
        rwy_x = (X_OBJECT_HI[1] << 8) | X_OBJECT_LO[1]
        rwy_z = (Z_OBJECT_HI[1] << 8) | Z_OBJECT_LO[1]
        rx = radar_cx + int((rwy_x - flight.x_plane) * radar_scale)
        ry = radar_cy - int((rwy_z - flight.z_plane) * radar_scale)
        if (rx - radar_cx)**2 + (ry - radar_cy)**2 <= radar_r * radar_r:
            pygame.draw.circle(surf, self.COLOR_WHITE, (rx, ry), 3)

        # Alien blips in The Theme
        if flight.theme_active:
            for alien in flight.aliens:
                if not alien.is_alive:
                    continue
                ax = radar_cx + int((alien.x - flight.x_plane) * radar_scale)
                ay = radar_cy - int((alien.z - flight.z_plane) * radar_scale)
                if (ax - radar_cx)**2 + (ay - radar_cy)**2 <= radar_r * radar_r:
                    pygame.draw.circle(surf, self.COLOR_RED, (ax, ay), 4)
                    pygame.draw.circle(surf, self.COLOR_YELLOW, (ax, ay), 2)

        self.font.draw_text_hi(surf, "RADAR 25 MI", radar_cx, radar_cy + radar_r + 10, color=self.COLOR_GREEN, size="sm", center_x=True)

        # Status Lamps (U: Gear, F: Flaps, B: Brakes, T: Theme)
        lamp_specs = [
            ("U", 788, flight.uc_status == 1, self.COLOR_GREEN, "GEAR"),
            ("F", 836, flight.flaps_status == 1, self.COLOR_AMBER, "FLAPS"),
            ("B", 884, flight.brakes_status == 1, self.COLOR_AMBER, "BRAKES"),
            ("T", 932, flight.theme_active, self.COLOR_RED, "THEME"),
        ]
        for tag, lx, is_on, on_col, desc in lamp_specs:
            lr = pygame.Rect(lx, y0 + h - 34, 40, 24)
            pygame.draw.rect(surf, on_col if is_on else self.COLOR_DARK_GRAY, lr)
            pygame.draw.rect(surf, self.COLOR_WHITE, lr, 1)
            t_col = self.COLOR_BLACK if is_on else self.COLOR_DIM_WHITE
            self.font.draw_text_hi(surf, tag, lr.centerx, lr.y + 4, color=t_col, size="sm", center_x=True)

    # -------------------------------------------------------------------------
    # Master Render & Presentation Pipeline
    # -------------------------------------------------------------------------
    def render_canopy(self, surf: pygame.Surface, flight: FlightModel) -> None:
        if self.hires_mode:
            self._render_canopy_hires(surf, flight)
        else:
            self._render_canopy_bbc(surf, flight)

    def render_dashboard(self, surf: pygame.Surface, flight: FlightModel) -> None:
        if self.hires_mode:
            self._render_dashboard_hires(surf, flight)
        else:
            self._render_dashboard_bbc(surf, flight)

    def render_frame(self, flight: FlightModel) -> None:
        """Render complete flight viewport onto active buffer."""
        target = self.hi_fb if self.hires_mode else self.fb
        self.render_canopy(target, flight)
        self.render_dashboard(target, flight)

    def render(self, target_surf: pygame.Surface, target_rect: pygame.Rect, flight: FlightModel) -> None:
        """Render complete frame into destination surface with scaling and scanlines."""
        self.render_frame(flight)
        src = self.hi_fb if self.hires_mode else pygame.transform.scale(self.fb, (self.HI_W, self.HI_H))

        if self.scanlines_enabled and not self.hires_mode:
            for y in range(0, self.HI_H, 4):
                pygame.draw.line(src, (0, 0, 0), (0, y + 3), (self.HI_W, y + 3), 1)

        if self.phosphor_mode == "GREEN":
            src.fill((45, 255, 70), special_flags=pygame.BLEND_RGB_MULT)
        elif self.phosphor_mode == "AMBER":
            src.fill((255, 185, 45), special_flags=pygame.BLEND_RGB_MULT)

        scaled = pygame.transform.smoothscale(src, (target_rect.width, target_rect.height)) if self.hires_mode else pygame.transform.scale(src, (target_rect.width, target_rect.height))
        target_surf.blit(scaled, target_rect)

    def present_to_window(
        self,
        window: pygame.Surface,
        strip_surf: Optional[pygame.Surface] = None,
    ) -> Tuple[int, int, int, int]:
        """Composite flight display and Function Key Strip, maintain 4:3 CRT aspect ratio."""
        src = self.hi_fb if self.hires_mode else pygame.transform.scale(self.fb, (self.HI_W, self.HI_H))

        if self.scanlines_enabled and not self.hires_mode:
            for y in range(0, self.HI_H, 4):
                pygame.draw.line(src, (0, 0, 0), (0, y + 3), (self.HI_W, y + 3), 1)

        if self.phosphor_mode == "GREEN":
            src.fill((45, 255, 70), special_flags=pygame.BLEND_RGB_MULT)
        elif self.phosphor_mode == "AMBER":
            src.fill((255, 185, 45), special_flags=pygame.BLEND_RGB_MULT)

        win_w, win_h = window.get_size()
        total_src_h = self.HI_H + (strip_surf.get_height() if strip_surf is not None else 0)

        self.composite_fb.fill(self.COLOR_BLACK)
        self.composite_fb.blit(src, (0, 0))
        if strip_surf is not None:
            self.composite_fb.blit(strip_surf, (0, self.HI_H))

        scale_factor = min(win_w / self.HI_W, win_h / total_src_h)
        dst_w = max(1, int(round(self.HI_W * scale_factor)))
        dst_h = max(1, int(round(total_src_h * scale_factor)))
        dst_x = (win_w - dst_w) // 2
        dst_y = (win_h - dst_h) // 2

        window.fill((10, 11, 14))
        scaled = pygame.transform.smoothscale(self.composite_fb, (dst_w, dst_h)) if self.hires_mode else pygame.transform.scale(self.composite_fb, (dst_w, dst_h))
        window.blit(scaled, (dst_x, dst_y))
        if pygame.display.get_init() and pygame.display.get_surface() is not None:
            pygame.display.flip()
        return dst_x, dst_y, dst_w, dst_h
