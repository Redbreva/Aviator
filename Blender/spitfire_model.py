"""Supermarine Spitfire Mk IIa — muscular, in-flight 3D model for Aviator.

Built in real-world metres with Aviator's axis convention:
    +X = east / starboard (right wing)
    +Y = north / forward (nose)
    +Z = up

Aviator game-unit conversion: 1 metre = 4 / 0.3048 = 13.1234 game units.

All aircraft parts are parented under `Spitfire_Root`. Zeroing its rotation
places the aircraft in exact level-flight attitude along +Y (with the thrust
axis at local Z = 0). By default `Spitfire_Root` is posed in a gentle,
dynamic in-flight bank (clean gear-up silhouette with subtle spinning prop disc).

Run inside Blender (on screen, not headless):
    /Applications/Blender.app/Contents/MacOS/Blender --python Blender/spitfire_model.py
"""

import math
import os
import bpy
import bmesh
import numpy as np
from mathutils import Vector, Matrix, Euler

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
TEX_DIR = os.path.join(SCRIPT_DIR, "spitfire_textures")
RENDER_DIR = os.path.join(SCRIPT_DIR, "spitfire_renders")
BLEND_PATH = os.path.join(SCRIPT_DIR, "Spitfire.blend")

# Conversion constant for future Aviator export
GAME_UNITS_PER_METRE = 4.0 / 0.3048

# In-flight display attitude (set Spitfire_Root.rotation_euler = (0, 0, 0) for level flight along +Y)
FLIGHT_PITCH_DEG = 4.5
FLIGHT_ROLL_DEG = -13.5   # Gentle graceful left bank toward viewer
FLIGHT_YAW_DEG = 0.0

# -----------------------------------------------------------------------------
# Colour palette (realistic RAF 1940-41 Battle of Britain satin-eggshell tones)
# -----------------------------------------------------------------------------
def srgb_to_linear(rgb):
    out = []
    for c in rgb:
        if c <= 0.04045:
            out.append(c / 12.92)
        else:
            out.append(((c + 0.055) / 1.055) ** 2.4)
    return tuple(out)


# sRGB values (0..1) — slightly desaturated realistic wartime finish like EP120 reference
SRGB_DARK_GREEN   = np.array([0.27, 0.31, 0.24], dtype=np.float32)  # BS 241 Dark Green
SRGB_DARK_EARTH   = np.array([0.42, 0.36, 0.27], dtype=np.float32)  # BS 450 Dark Earth
SRGB_SKY          = np.array([0.66, 0.74, 0.66], dtype=np.float32)  # Sky Type S (duck-egg green)
SRGB_MSG          = np.array([0.62, 0.65, 0.63], dtype=np.float32)  # Medium Sea Grey (codes)
SRGB_ROUNDEL_BL   = np.array([0.09, 0.14, 0.30], dtype=np.float32)  # Identification Blue
SRGB_ROUNDEL_RD   = np.array([0.59, 0.14, 0.12], dtype=np.float32)  # Identification Red
SRGB_ROUNDEL_WH   = np.array([0.89, 0.88, 0.85], dtype=np.float32)  # Off-white
SRGB_ROUNDEL_YL   = np.array([0.86, 0.68, 0.12], dtype=np.float32)  # Identification Yellow
SRGB_GUN_PATCH    = np.array([0.64, 0.14, 0.12], dtype=np.float32)  # Red doped gun-port fabric
SRGB_PANEL_DARK   = np.array([0.11, 0.11, 0.10], dtype=np.float32)
SRGB_EXHAUST_SOOT = np.array([0.11, 0.095, 0.08], dtype=np.float32)

LIN_SKY = srgb_to_linear(SRGB_SKY)
LIN_DARK_GREEN = srgb_to_linear(SRGB_DARK_GREEN)
LIN_YELLOW = srgb_to_linear(SRGB_ROUNDEL_YL)
LIN_RED = srgb_to_linear(SRGB_GUN_PATCH)


# -----------------------------------------------------------------------------
# Shared camouflage function (ensures seamless camo across wings/fuselage/tail)
# -----------------------------------------------------------------------------
def camo_green_mask(x, y, z):
    """Returns float array in [0, 1] where 1 = Dark Green, 0 = Dark Earth."""
    p = (
        np.sin(x * 0.56 + y * 0.60 + z * 0.32 + 0.35) * 0.52
        + np.cos(x * 0.82 - y * 0.46 + 0.92) * 0.36
        + np.sin(y * 1.12 - x * 0.30 + z * 0.42 - 0.55) * 0.28
        + np.cos(x * 1.58 + y * 1.18 + 0.20) * 0.13
    )
    t = np.clip((p + 0.05) / 0.08, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


# -----------------------------------------------------------------------------
# Vector glyph renderer for RAF squadron codes (AV - A) & serial (P1983)
# -----------------------------------------------------------------------------
GLYPHS = {
    "A": [((0.08, 0.0), (0.50, 1.0)), ((0.50, 1.0), (0.92, 0.0)), ((0.24, 0.35), (0.76, 0.35))],
    "V": [((0.08, 1.0), (0.50, 0.0)), ((0.50, 0.0), (0.92, 1.0))],
    "P": [((0.15, 0.0), (0.15, 1.0)), ((0.15, 1.0), (0.72, 1.0)), ((0.72, 1.0), (0.86, 0.84)),
          ((0.86, 0.84), (0.86, 0.64)), ((0.86, 0.64), (0.72, 0.50)), ((0.72, 0.50), (0.15, 0.50))],
    "1": [((0.28, 0.82), (0.52, 1.0)), ((0.52, 1.0), (0.52, 0.0)), ((0.28, 0.0), (0.76, 0.0))],
    "9": [((0.84, 0.52), (0.28, 0.52)), ((0.28, 0.52), (0.15, 0.66)), ((0.15, 0.66), (0.15, 0.86)),
          ((0.15, 0.86), (0.28, 1.0)), ((0.28, 1.0), (0.72, 1.0)), ((0.72, 1.0), (0.84, 0.86)),
          ((0.84, 0.86), (0.84, 0.14)), ((0.84, 0.14), (0.70, 0.0)), ((0.70, 0.0), (0.24, 0.0))],
    "8": [((0.28, 0.52), (0.72, 0.52)), ((0.28, 1.0), (0.72, 1.0)), ((0.28, 0.0), (0.72, 0.0)),
          ((0.16, 0.86), (0.16, 0.64)), ((0.84, 0.86), (0.84, 0.64)),
          ((0.16, 0.38), (0.16, 0.14)), ((0.84, 0.38), (0.84, 0.14)),
          ((0.16, 0.86), (0.28, 1.0)), ((0.72, 1.0), (0.84, 0.86)),
          ((0.16, 0.64), (0.28, 0.52)), ((0.72, 0.52), (0.84, 0.64)),
          ((0.28, 0.52), (0.16, 0.38)), ((0.72, 0.52), (0.84, 0.38)),
          ((0.16, 0.14), (0.28, 0.0)), ((0.72, 0.0), (0.84, 0.14))],
    "3": [((0.18, 0.90), (0.30, 1.0)), ((0.30, 1.0), (0.72, 1.0)), ((0.72, 1.0), (0.85, 0.85)),
          ((0.85, 0.85), (0.85, 0.64)), ((0.85, 0.64), (0.70, 0.52)), ((0.70, 0.52), (0.36, 0.52)),
          ((0.70, 0.52), (0.86, 0.38)), ((0.86, 0.38), (0.86, 0.15)), ((0.86, 0.15), (0.72, 0.0)),
          ((0.72, 0.0), (0.28, 0.0)), ((0.28, 0.0), (0.16, 0.12))],
}


def dist_to_segment(px, py, x0, y0, x1, y1):
    dx, dy = x1 - x0, y1 - y0
    denom = dx * dx + dy * dy + 1e-12
    t = np.clip(((px - x0) * dx + (py - y0) * dy) / denom, 0.0, 1.0)
    proj_x = x0 + t * dx
    proj_y = y0 + t * dy
    return np.hypot(px - proj_x, py - proj_y)


def draw_text(img, U, V, text, u_center, v_bottom, char_w, char_h, spacing, thickness, color, mirror_u=False):
    total_w = len(text) * char_w + (len(text) - 1) * spacing
    u_start = u_center - total_w * 0.5
    mask = np.zeros(U.shape, dtype=np.float32)
    for i, ch in enumerate(text):
        segs = GLYPHS.get(ch, [])
        if not segs:
            continue
        ci = (len(text) - 1 - i) if mirror_u else i
        u0 = u_start + ci * (char_w + spacing)
        for (ax, ay), (bx, by) in segs:
            if mirror_u:
                ax, bx = 1.0 - ax, 1.0 - bx
            x0 = u0 + ax * char_w
            y0 = v_bottom + ay * char_h
            x1 = u0 + bx * char_w
            y1 = v_bottom + by * char_h
            d = dist_to_segment(U, V, x0, y0, x1, y1)
            m = np.clip((thickness * 0.5 + 0.008 - d) / 0.012, 0.0, 1.0)
            mask = np.maximum(mask, m)
    img[:] = img * (1.0 - mask[..., None]) + color[None, None, :] * mask[..., None]


def draw_roundel(img, X, Y, cx, cy, radii_colors):
    r = np.hypot(X - cx, Y - cy)
    for rad, col in radii_colors:
        m = np.clip((rad + 0.006 - r) / 0.010, 0.0, 1.0)
        img[:] = img * (1.0 - m[..., None]) + col[None, None, :] * m[..., None]


def add_noise_grain(img, rng, strength=0.014):
    """Silky-smooth bilinear multi-octave weathering grain."""
    h, w, _ = img.shape

    def smooth_field(gh, gw):
        g = rng.normal(0.0, 1.0, (gh + 1, gw + 1)).astype(np.float32)
        ys = np.linspace(0, gh, h, endpoint=False, dtype=np.float32)
        xs = np.linspace(0, gw, w, endpoint=False, dtype=np.float32)
        yi = ys.astype(np.int32)
        xi = xs.astype(np.int32)
        yf = (ys - yi)[:, None]
        xf = (xs - xi)[None, :]
        top = g[yi[:, None], xi[None, :]] * (1.0 - xf) + g[yi[:, None], xi[None, :] + 1] * xf
        bot = g[yi[:, None] + 1, xi[None, :]] * (1.0 - xf) + g[yi[:, None] + 1, xi[None, :] + 1] * xf
        return top * (1.0 - yf) + bot * yf

    broad = smooth_field(max(4, h // 128), max(4, w // 128))
    mid = smooth_field(max(8, h // 32), max(8, w // 32))
    fine = rng.normal(0.0, 0.22, (h, w)).astype(np.float32)
    delta = (broad * 0.65 + mid * 0.45 + fine * 0.30) * strength
    img[:] = np.clip(img + delta[..., None], 0.0, 1.0)


def save_png(arr_srgb, path):
    h, w, _ = arr_srgb.shape
    old = bpy.data.images.get(os.path.basename(path))
    if old:
        bpy.data.images.remove(old)
    img = bpy.data.images.new(os.path.basename(path), width=w, height=h, alpha=False, float_buffer=False)
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[..., :3] = np.clip(arr_srgb, 0.0, 1.0)
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    return img


# -----------------------------------------------------------------------------
# Wing & Tailplane analytic planforms (classic muscular Spitfire Mk IIa)
# -----------------------------------------------------------------------------
WING_SPAN_HALF = 5.615
WING_DIHEDRAL_DEG = 6.0
WING_DIHEDRAL_START = 0.72
WING_BASE_Z = -0.48          # True low-wing position flush with deep fuselage belly!
WING_INCIDENCE_DEG = 2.6     # Authentic positive wing incidence (LE higher, TE sweeps down into keel)


def wing_planform(abs_x):
    """True Spitfire Shenstone double-ellipse planform (matched to 3-view blueprint!).
    The leading edge runs nearly straight with a gentle ~2° aft sweep out to ~70% span,
    then curves cleanly into the tight rounded tip; the trailing edge carries most of the
    sweeping elliptical curvature.
    """
    u = min(max(abs_x / WING_SPAN_HALF, 0.0), 1.0)
    # Super-elliptical straight-ish leading edge + classic sweeping elliptical trailing edge
    le_term = max(0.0, 1.0 - (u ** 3.0)) ** (1.0 / 3.0)
    te_term = max(0.0, 1.0 - (u ** 2.02)) ** (1.0 / 2.02)
    sweep = -0.16 * u
    y_tip = 0.78
    y_le = y_tip + 1.08 * le_term + sweep
    y_te = y_tip - 1.48 * te_term + sweep
    return y_le, y_te, max(y_le - y_te, 0.04)


def wing_z_center(abs_x):
    if abs_x <= WING_DIHEDRAL_START:
        return WING_BASE_Z
    return WING_BASE_Z + (abs_x - WING_DIHEDRAL_START) * math.tan(math.radians(WING_DIHEDRAL_DEG))


def airfoil_coords(t_chord, thickness_ratio, camber=0.022):
    t = max(0.0, min(1.0, t_chord))
    yt = 5.0 * thickness_ratio * (
        0.2969 * math.sqrt(t)
        - 0.1260 * t
        - 0.3516 * t * t
        + 0.2843 * t * t * t
        - 0.1036 * t * t * t * t
    )
    p = 0.36
    if t < p:
        yc = camber / (p * p) * (2.0 * p * t - t * t)
    else:
        yc = camber / ((1.0 - p) ** 2) * ((1.0 - 2.0 * p) + 2.0 * p * t - t * t)
    return yc + yt, yc - yt


def tailplane_planform(abs_x):
    span = 1.68
    u = min(max(abs_x / span, 0.0), 1.0)
    e = math.sqrt(max(0.0, 1.0 - u * u))
    chord = max(1.16 * e, 0.03)
    y_hinge = -3.90
    y_le = y_hinge + 0.64 * chord + 0.03 * (1.0 - u)
    y_te = y_hinge - 0.36 * chord
    return y_le, y_te, max(y_le - y_te, 0.03)


# -----------------------------------------------------------------------------
# Livery texture generation
# -----------------------------------------------------------------------------
TOP_BOUNDS = (-6.0, 6.0, -5.2, 5.0)
BOT_BOUNDS = (-6.0, 6.0, -5.2, 5.0)
SIDE_BOUNDS = (-5.0, 4.6, -1.2, 2.6)


def generate_textures():
    os.makedirs(TEX_DIR, exist_ok=True)
    rng = np.random.default_rng(1983)

    # --- 1. TOP LIVERY ---
    N = 1536
    xs = np.linspace(TOP_BOUNDS[0], TOP_BOUNDS[1], N, dtype=np.float32)
    ys = np.linspace(TOP_BOUNDS[2], TOP_BOUNDS[3], N, dtype=np.float32)
    X, Y = np.meshgrid(xs, ys)
    gm = camo_green_mask(X, Y, np.zeros_like(X))
    top = SRGB_DARK_EARTH[None, None, :] * (1.0 - gm[..., None]) + SRGB_DARK_GREEN[None, None, :] * gm[..., None]

    # Yellow IFF leading-edge stripes (outer wing leading edge)
    le_band = np.zeros((N, N), dtype=np.float32)
    for j in range(N):
        ax = abs(xs[j])
        if 2.30 <= ax <= 5.56:
            yle, _, _ = wing_planform(ax)
            m = np.clip((ys - (yle - 0.17)) / 0.025, 0.0, 1.0) * np.clip(((yle + 0.10) - ys) / 0.025, 0.0, 1.0)
            le_band[:, j] = m
    top = top * (1.0 - le_band[..., None]) + SRGB_ROUNDEL_YL[None, None, :] * le_band[..., None]

    # Red doped gun-port patches (4 per wing LE)
    for side in (-1.0, 1.0):
        for gx in (1.76, 1.97, 2.54, 2.76):
            yle, _, _ = wing_planform(gx)
            draw_roundel(top, X, Y, side * gx, yle - 0.03, [(0.058, SRGB_GUN_PATCH)])

    # Upper wing Type B Roundels (Blue + Red, centered on the straighter-LE outer wing!)
    for side in (-1.0, 1.0):
        draw_roundel(top, X, Y, side * 3.84, 0.62, [(0.62, SRGB_ROUNDEL_BL), (0.26, SRGB_ROUNDEL_RD)])

    # Subtle panel lines (spars, ribs, aileron/flap seams)
    panel = np.zeros((N, N), dtype=np.float32)
    for xp in (0.76, 1.50, 2.28, 3.12, 4.06, 4.96):
        for s in (-1.0, 1.0):
            panel = np.maximum(panel, np.clip(1.0 - np.abs(X - s * xp) / 0.013, 0.0, 1.0) * ((Y > -0.75) & (Y < 2.2)))
    for yp in (0.04, 0.88, 1.50):
        panel = np.maximum(panel, np.clip(1.0 - np.abs(Y - yp) / 0.013, 0.0, 1.0) * (np.abs(X) > 0.58) * (np.abs(X) < 5.5))
    walk = np.zeros((N, N), dtype=np.float32)
    for s in (-1.0, 1.0):
        walk = np.maximum(walk, np.clip(1.0 - np.abs(X - s * 1.04) / 0.016, 0.0, 1.0) * ((Y > -0.40) & (Y < 0.75)))
    top = top * (1.0 - walk[..., None] * 0.65) + SRGB_GUN_PATCH[None, None, :] * (walk[..., None] * 0.65)
    top = top * (1.0 - panel[..., None] * 0.22) + SRGB_PANEL_DARK[None, None, :] * (panel[..., None] * 0.22)
    add_noise_grain(top, rng, strength=0.014)
    img_top = save_png(top, os.path.join(TEX_DIR, "spitfire_top.png"))

    # --- 2. BOTTOM LIVERY (inboard leg-door seams + realistic shaded open circular wheel-well recesses!) ---
    bot = np.broadcast_to(SRGB_SKY[None, None, :], (N, N, 3)).copy()
    bot = bot * (1.0 - le_band[..., None]) + SRGB_ROUNDEL_YL[None, None, :] * le_band[..., None]
    for side in (-1.0, 1.0):
        draw_roundel(
            bot, X, Y, side * 3.84, 0.62,
            [(0.60, SRGB_ROUNDEL_BL), (0.39, SRGB_ROUNDEL_WH), (0.18, SRGB_ROUNDEL_RD)],
        )
        # Flush retracted leg-door panel seams running inboard from each open circular wheel well (X=±1.38, Y=1.08)
        lx0, lx1 = sorted((side * 0.50, side * 1.04))
        door_h = (
            np.clip(1.0 - np.abs(Y - 0.96) / 0.012, 0.0, 1.0)
            + np.clip(1.0 - np.abs(Y - 1.22) / 0.012, 0.0, 1.0)
        ) * ((X >= lx0) & (X <= lx1))
        door_v = np.clip(1.0 - np.abs(X - side * 0.50) / 0.012, 0.0, 1.0) * ((Y >= 0.96) & (Y <= 1.22))
        seam = np.clip(np.maximum(door_h, door_v), 0.0, 1.0)
        bot = bot * (1.0 - seam[..., None] * 0.52) + SRGB_PANEL_DARK[None, None, :] * (seam[..., None] * 0.52)

        # Recessed circular open wheel well painted flush with deep bay shadow, rubber tyre & alloy hub!
        wx_c, wy_c = side * 1.38, 1.08
        rr = np.hypot(X - wx_c, Y - wy_c)
        # Subtle inner bay shadow ring + dark recessed interior
        well_m = np.clip((0.345 - rr) / 0.014, 0.0, 1.0)
        well_col = np.broadcast_to(np.array([0.045, 0.048, 0.050], dtype=np.float32)[None, None, :], bot.shape).copy()
        # Rubber tyre ring (shifted slightly toward outboard well edge, realistic Spitfire offset)
        rt = np.hypot(X - (wx_c + side * 0.015), Y - (wy_c + 0.01))
        tyre_m = np.clip((0.285 - rt) / 0.012, 0.0, 1.0) * np.clip((rt - 0.135) / 0.012, 0.0, 1.0)
        tyre_shade = 0.72 + 0.28 * np.clip((0.285 - rt) / 0.09, 0.0, 1.0)
        tyre_col = np.array([0.085, 0.087, 0.092], dtype=np.float32)[None, None, :] * tyre_shade[..., None]
        # Inner dark wheel brake shadow + alloy rim + dark central nut
        rim_m = np.clip((0.140 - rt) / 0.008, 0.0, 1.0) * np.clip((rt - 0.075) / 0.008, 0.0, 1.0)
        nut_m = np.clip((0.050 - rt) / 0.008, 0.0, 1.0)
        well_col = well_col * (1.0 - tyre_m[..., None]) + tyre_col * tyre_m[..., None]
        well_col = well_col * (1.0 - rim_m[..., None]) + np.array([0.52, 0.54, 0.56], dtype=np.float32)[None, None, :] * rim_m[..., None]
        well_col = well_col * (1.0 - nut_m[..., None]) + np.array([0.16, 0.17, 0.18], dtype=np.float32)[None, None, :] * nut_m[..., None]
        # Crisp narrow shadow lip on the forward/outer rim
        rim_lip = np.clip(1.0 - np.abs(rr - 0.345) / 0.014, 0.0, 1.0)
        bot = bot * (1.0 - well_m[..., None]) + well_col * well_m[..., None]
        bot = bot * (1.0 - rim_lip[..., None] * 0.65) + SRGB_PANEL_DARK[None, None, :] * (rim_lip[..., None] * 0.65)

    bot = bot * (1.0 - panel[..., None] * 0.22) + SRGB_PANEL_DARK[None, None, :] * (panel[..., None] * 0.22)
    streak = np.exp(-((X / 0.30) ** 2)) * np.clip((1.9 - Y) / 2.2, 0.0, 1.0) * np.clip((Y + 3.0) / 3.2, 0.0, 1.0)
    bot = bot * (1.0 - streak[..., None] * 0.14) + SRGB_EXHAUST_SOOT[None, None, :] * (streak[..., None] * 0.14)
    add_noise_grain(bot, rng, strength=0.013)
    img_bot = save_png(bot, os.path.join(TEX_DIR, "spitfire_bottom.png"))

    # --- 3. SIDE LIVERIES (Port & Starboard) ---
    W, H = 1536, 768
    sy = np.linspace(SIDE_BOUNDS[0], SIDE_BOUNDS[1], W, dtype=np.float32)
    sz = np.linspace(SIDE_BOUNDS[2], SIDE_BOUNDS[3], H, dtype=np.float32)
    SY, SZ = np.meshgrid(sy, sz)

    side_imgs = {}
    for side_name, x_sign in (("port", -1.0), ("starboard", 1.0)):
        sx = np.full_like(SY, x_sign * 0.44)
        gm_s = camo_green_mask(sx, SY, SZ)
        s_img = SRGB_DARK_EARTH[None, None, :] * (1.0 - gm_s[..., None]) + SRGB_DARK_GREEN[None, None, :] * gm_s[..., None]

        # Authentic Spitfire lower Sky demarcation curve matching fuller belly
        demarc_z = -0.34 + 0.03 * np.clip((SY - 2.0) / 2.0, -0.5, 1.0) - 0.14 * np.clip((-SY - 0.8) / 2.5, 0.0, 1.0)
        sky_m = np.clip((demarc_z - SZ + 0.012) / 0.024, 0.0, 1.0)
        s_img = s_img * (1.0 - sky_m[..., None]) + SRGB_SKY[None, None, :] * sky_m[..., None]

        # Sky rear fuselage ID band (18 in wide, cleanly ahead of tailplane, like EP120 reference)
        band_m = np.clip(1.0 - np.abs(SY - (-2.94)) / 0.23, 0.0, 1.0)
        band_m = np.clip((band_m - 0.02) / 0.04, 0.0, 1.0)
        s_img = s_img * (1.0 - band_m[..., None]) + SRGB_SKY[None, None, :] * band_m[..., None]

        # Bold Type A1 Fuselage Roundel filling the deeper fuselage flank!
        draw_roundel(
            s_img, SY, SZ, -1.70, 0.09,
            [
                (0.45, SRGB_ROUNDEL_YL),
                (0.39, SRGB_ROUNDEL_BL),
                (0.24, SRGB_ROUNDEL_WH),
                (0.11, SRGB_ROUNDEL_RD),
            ],
        )

        # Squadron codes "AV - A" + serial "P1983" reading left-to-right on BOTH sides!
        if side_name == "port":
            draw_text(s_img, SY, SZ, "AV", -0.88, -0.14, 0.21, 0.44, 0.045, 0.064, SRGB_MSG, mirror_u=True)
            draw_text(s_img, SY, SZ, "A", -2.42, -0.14, 0.24, 0.44, 0.045, 0.064, SRGB_MSG, mirror_u=True)
            draw_text(s_img, SY, SZ, "P1983", -2.94, -0.02, 0.058, 0.13, 0.016, 0.019, SRGB_PANEL_DARK, mirror_u=True)
        else:
            draw_text(s_img, SY, SZ, "A", -0.88, -0.14, 0.24, 0.44, 0.045, 0.064, SRGB_MSG, mirror_u=False)
            draw_text(s_img, SY, SZ, "AV", -2.42, -0.14, 0.21, 0.44, 0.045, 0.064, SRGB_MSG, mirror_u=False)
            draw_text(s_img, SY, SZ, "P1983", -2.94, -0.02, 0.058, 0.13, 0.016, 0.019, SRGB_PANEL_DARK, mirror_u=False)

        # Tall crisp Vertical Fin Flash (Red fwd, White mid, Blue aft)
        in_z = (SZ > 0.42) & (SZ < 1.32)
        f_red = ((SY >= -3.92) & (SY < -3.70) & in_z).astype(np.float32)
        f_wh  = ((SY >= -4.14) & (SY < -3.92) & in_z).astype(np.float32)
        f_bl  = ((SY >= -4.38) & (SY < -4.14) & in_z).astype(np.float32)
        s_img = s_img * (1.0 - f_red[..., None]) + SRGB_ROUNDEL_RD[None, None, :] * f_red[..., None]
        s_img = s_img * (1.0 - f_wh[..., None]) + SRGB_ROUNDEL_WH[None, None, :] * f_wh[..., None]
        s_img = s_img * (1.0 - f_bl[..., None]) + SRGB_ROUNDEL_BL[None, None, :] * f_bl[..., None]

        # Subtle warm exhaust soot plume aft of Merlin stubs
        soot = (
            np.exp(-(((SZ - 0.19) / 0.18) ** 2))
            * np.clip((2.75 - SY) / 0.35, 0.0, 1.0)
            * np.clip((SY - 0.45) / 2.20, 0.0, 1.0)
        )
        s_img = s_img * (1.0 - soot[..., None] * 0.48) + SRGB_EXHAUST_SOOT[None, None, :] * (soot[..., None] * 0.48)

        # Crisp cowling & fuselage former panel lines
        pl = np.zeros((H, W), dtype=np.float32)
        for yp in (3.46, 2.22, 1.48, 0.65, -0.45, -1.25, -2.05, -2.95, -3.55):
            pl = np.maximum(pl, np.clip(1.0 - np.abs(SY - yp) / 0.011, 0.0, 1.0))
        s_img = s_img * (1.0 - pl[..., None] * 0.24) + SRGB_PANEL_DARK[None, None, :] * (pl[..., None] * 0.24)

        add_noise_grain(s_img, rng, strength=0.014)
        side_imgs[side_name] = save_png(s_img, os.path.join(TEX_DIR, f"spitfire_side_{side_name}.png"))

    return {"top": img_top, "bottom": img_bot, "port": side_imgs["port"], "starboard": side_imgs["starboard"]}


# -----------------------------------------------------------------------------
# Materials (satin wartime aluminium skin sheen inspired by EP120 reference)
# -----------------------------------------------------------------------------
def make_bsdf_mat(name, base_color=(0.5, 0.5, 0.5, 1.0), rough=0.45, metal=0.0, spec=0.5):
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    if not mat.node_tree:
        mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    bsdf.inputs["Base Color"].default_value = base_color
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = spec
    mat.diffuse_color = base_color
    return mat, nt, bsdf


def build_materials(tex):
    mats = {}

    # 1. Wing / Tailplane camo
    m, nt, b = make_bsdf_mat("Spitfire_Wing_Camo", rough=0.42, metal=0.08, spec=0.52)
    tc = nt.nodes.new("ShaderNodeTexCoord")
    uv = nt.nodes.new("ShaderNodeUVMap")
    uv.uv_map = "uv_top"
    t_top = nt.nodes.new("ShaderNodeTexImage")
    t_top.image = tex["top"]
    t_top.extension = "EXTEND"
    t_bot = nt.nodes.new("ShaderNodeTexImage")
    t_bot.image = tex["bottom"]
    t_bot.extension = "EXTEND"
    nt.links.new(uv.outputs["UV"], t_top.inputs["Vector"])
    nt.links.new(uv.outputs["UV"], t_bot.inputs["Vector"])
    sep_onrm = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(tc.outputs["Normal"], sep_onrm.inputs["Vector"])
    gt = nt.nodes.new("ShaderNodeMapRange")
    gt.inputs["From Min"].default_value = -0.10
    gt.inputs["From Max"].default_value = 0.08
    nt.links.new(sep_onrm.outputs["Z"], gt.inputs["Value"])
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    nt.links.new(gt.outputs["Result"], mix.inputs["Factor"])
    nt.links.new(t_bot.outputs["Color"], mix.inputs["A"])
    nt.links.new(t_top.outputs["Color"], mix.inputs["B"])
    nt.links.new(mix.outputs["Result"], b.inputs["Base Color"])
    if "Coat Weight" in b.inputs:
        b.inputs["Coat Weight"].default_value = 0.22
        b.inputs["Coat Roughness"].default_value = 0.34
    mats["wing"] = m

    # 2. Fuselage / Fin / Rudder material (port/stbd + smooth dorsal camo crown)
    m, nt, b = make_bsdf_mat("Spitfire_Fuselage_Camo", rough=0.40, metal=0.10, spec=0.55)
    tc = nt.nodes.new("ShaderNodeTexCoord")
    uv_side = nt.nodes.new("ShaderNodeUVMap")
    uv_side.uv_map = "uv_side"
    uv_top = nt.nodes.new("ShaderNodeUVMap")
    uv_top.uv_map = "uv_top"
    t_port = nt.nodes.new("ShaderNodeTexImage")
    t_port.image = tex["port"]
    t_port.extension = "EXTEND"
    t_stbd = nt.nodes.new("ShaderNodeTexImage")
    t_stbd.image = tex["starboard"]
    t_stbd.extension = "EXTEND"
    t_ftop = nt.nodes.new("ShaderNodeTexImage")
    t_ftop.image = tex["top"]
    t_ftop.extension = "EXTEND"
    nt.links.new(uv_side.outputs["UV"], t_port.inputs["Vector"])
    nt.links.new(uv_side.outputs["UV"], t_stbd.inputs["Vector"])
    nt.links.new(uv_top.outputs["UV"], t_ftop.inputs["Vector"])
    sep_p = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(tc.outputs["Object"], sep_p.inputs["Vector"])
    mr = nt.nodes.new("ShaderNodeMapRange")
    mr.inputs["From Min"].default_value = -0.02
    mr.inputs["From Max"].default_value = 0.02
    nt.links.new(sep_p.outputs["X"], mr.inputs["Value"])
    mix_s = nt.nodes.new("ShaderNodeMix")
    mix_s.data_type = "RGBA"
    nt.links.new(mr.outputs["Result"], mix_s.inputs["Factor"])
    nt.links.new(t_port.outputs["Color"], mix_s.inputs["A"])
    nt.links.new(t_stbd.outputs["Color"], mix_s.inputs["B"])

    sep_fn = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(tc.outputs["Normal"], sep_fn.inputs["Vector"])
    mr_up = nt.nodes.new("ShaderNodeMapRange")
    mr_up.inputs["From Min"].default_value = 0.45
    mr_up.inputs["From Max"].default_value = 0.72
    nt.links.new(sep_fn.outputs["Z"], mr_up.inputs["Value"])
    mr_y = nt.nodes.new("ShaderNodeMapRange")
    mr_y.inputs["From Min"].default_value = -2.68
    mr_y.inputs["From Max"].default_value = -2.42
    nt.links.new(sep_p.outputs["Y"], mr_y.inputs["Value"])
    mul_top = nt.nodes.new("ShaderNodeMath")
    mul_top.operation = "MULTIPLY"
    nt.links.new(mr_up.outputs["Result"], mul_top.inputs[0])
    nt.links.new(mr_y.outputs["Result"], mul_top.inputs[1])
    mix_top = nt.nodes.new("ShaderNodeMix")
    mix_top.data_type = "RGBA"
    nt.links.new(mul_top.outputs["Value"], mix_top.inputs["Factor"])
    nt.links.new(mix_s.outputs["Result"], mix_top.inputs["A"])
    nt.links.new(t_ftop.outputs["Color"], mix_top.inputs["B"])
    nt.links.new(mix_top.outputs["Result"], b.inputs["Base Color"])
    if "Coat Weight" in b.inputs:
        b.inputs["Coat Weight"].default_value = 0.24
        b.inputs["Coat Roughness"].default_value = 0.32
    mats["fuselage"] = m

    # Dedicated top-camo material for upper Karman fillets (never leaks Sky belly onto vertical fillet wall!)
    mf, ntf, bf = make_bsdf_mat("Spitfire_Fillet_Camo", rough=0.41, metal=0.09, spec=0.53)
    uvf = ntf.nodes.new("ShaderNodeUVMap")
    uvf.uv_map = "uv_top"
    tf_img = ntf.nodes.new("ShaderNodeTexImage")
    tf_img.image = tex["top"]
    tf_img.extension = "EXTEND"
    ntf.links.new(uvf.outputs["UV"], tf_img.inputs["Vector"])
    ntf.links.new(tf_img.outputs["Color"], bf.inputs["Base Color"])
    if "Coat Weight" in bf.inputs:
        bf.inputs["Coat Weight"].default_value = 0.23
        bf.inputs["Coat Roughness"].default_value = 0.33
    mats["fillet_top"] = mf

    # 3. Solid aircraft materials
    mats["sky"], _, _ = make_bsdf_mat("Spitfire_Sky", (*LIN_SKY, 1.0), rough=0.40, metal=0.06)
    mats["dark_green"], _, _ = make_bsdf_mat("Spitfire_DarkGreen", (*LIN_DARK_GREEN, 1.0), rough=0.42, metal=0.08)
    mats["prop_black"], _, _ = make_bsdf_mat("Spitfire_PropBlack", (0.018, 0.019, 0.021, 1.0), rough=0.34, metal=0.14)
    mats["prop_yellow"], _, _ = make_bsdf_mat("Spitfire_PropYellow", (*LIN_YELLOW, 1.0), rough=0.38, metal=0.06)
    mats["exhaust"], _, _ = make_bsdf_mat("Spitfire_Exhaust", (0.11, 0.065, 0.044, 1.0), rough=0.58, metal=0.76)
    mats["metal_dark"], _, _ = make_bsdf_mat("Spitfire_DarkMetal", (0.12, 0.13, 0.14, 1.0), rough=0.38, metal=0.84)
    mats["metal_bare"], _, _ = make_bsdf_mat("Spitfire_BareMetal", (0.62, 0.64, 0.66, 1.0), rough=0.30, metal=0.90)
    mats["rubber"], _, _ = make_bsdf_mat("Spitfire_Rubber", (0.025, 0.025, 0.028, 1.0), rough=0.82, metal=0.0)
    mats["interior"], _, _ = make_bsdf_mat("Spitfire_CockpitGreen", (0.13, 0.18, 0.12, 1.0), rough=0.62, metal=0.05)
    mats["leather"], _, _ = make_bsdf_mat("Spitfire_Leather", (0.12, 0.06, 0.03, 1.0), rough=0.62, metal=0.0)
    mats["radiator_core"], _, _ = make_bsdf_mat("Spitfire_RadiatorCore", (0.026, 0.028, 0.032, 1.0), rough=0.55, metal=0.65)
    mats["wire"], _, _ = make_bsdf_mat("Spitfire_AerialWire", (0.03, 0.03, 0.035, 1.0), rough=0.4, metal=0.8)

    # Crystal-clear real-time Perspex canopy (BLENDED avoids EEVEE dithered speckle!)
    mg, nt, b = make_bsdf_mat("Spitfire_Glass", (0.76, 0.87, 0.90, 1.0), rough=0.03, metal=0.0, spec=0.92)
    if "Coat Weight" in b.inputs:
        b.inputs["Coat Weight"].default_value = 1.0
        b.inputs["Coat Roughness"].default_value = 0.02
    b.inputs["IOR"].default_value = 1.49
    b.inputs["Alpha"].default_value = 0.22
    try:
        mg.surface_render_method = "BLENDED"
    except AttributeError:
        pass
    mats["glass"] = mg

    # Subtle spinning propeller motion-blur disc
    mpb, nt, bpb = make_bsdf_mat("Spitfire_PropBlur", (0.06, 0.06, 0.06, 1.0), rough=0.5, metal=0.0, spec=0.1)
    tc = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(tc.outputs["Object"], sep.inputs["Vector"])
    # Radial distance in local XZ plane
    x2 = nt.nodes.new("ShaderNodeMath"); x2.operation = "POWER"; x2.inputs[1].default_value = 2.0
    z2 = nt.nodes.new("ShaderNodeMath"); z2.operation = "POWER"; z2.inputs[1].default_value = 2.0
    add = nt.nodes.new("ShaderNodeMath"); add.operation = "ADD"
    sq = nt.nodes.new("ShaderNodeMath"); sq.operation = "SQRT"
    nt.links.new(sep.outputs["X"], x2.inputs[0])
    nt.links.new(sep.outputs["Z"], z2.inputs[0])
    nt.links.new(x2.outputs["Value"], add.inputs[0])
    nt.links.new(z2.outputs["Value"], add.inputs[1])
    nt.links.new(add.outputs["Value"], sq.inputs[0])
    # Colour ramp: translucent charcoal body with crisp yellow outer tip ring!
    cr_c = nt.nodes.new("ShaderNodeValToRGB")
    cr_c.color_ramp.elements[0].position = 0.0
    cr_c.color_ramp.elements[0].color = (0.02, 0.02, 0.02, 1.0)
    e1 = cr_c.color_ramp.elements.new(0.88)
    e1.color = (0.03, 0.03, 0.03, 1.0)
    e2 = cr_c.color_ramp.elements.new(0.91)
    e2.color = (*LIN_YELLOW, 1.0)
    cr_c.color_ramp.elements[1].position = 1.0
    cr_c.color_ramp.elements[1].color = (*LIN_YELLOW, 1.0)
    mr_r = nt.nodes.new("ShaderNodeMapRange")
    mr_r.inputs["From Min"].default_value = 0.0
    mr_r.inputs["From Max"].default_value = 1.67
    nt.links.new(sq.outputs["Value"], mr_r.inputs["Value"])
    nt.links.new(mr_r.outputs["Result"], cr_c.inputs["Fac"])
    nt.links.new(cr_c.outputs["Color"], bpb.inputs["Base Color"])
    # Alpha ramp (silky motion blur fading smoothly at spinner & outer tip)
    cr_a = nt.nodes.new("ShaderNodeValToRGB")
    cr_a.color_ramp.elements[0].position = 0.19
    cr_a.color_ramp.elements[0].color = (0.0, 0.0, 0.0, 1.0)
    ea1 = cr_a.color_ramp.elements.new(0.32)
    ea1.color = (0.08, 0.08, 0.08, 1.0)
    ea2 = cr_a.color_ramp.elements.new(0.89)
    ea2.color = (0.14, 0.14, 0.14, 1.0)
    ea3 = cr_a.color_ramp.elements.new(0.94)
    ea3.color = (0.20, 0.20, 0.20, 1.0)
    cr_a.color_ramp.elements[1].position = 0.998
    cr_a.color_ramp.elements[1].color = (0.0, 0.0, 0.0, 1.0)
    nt.links.new(mr_r.outputs["Result"], cr_a.inputs["Fac"])
    nt.links.new(cr_a.outputs["Color"], bpb.inputs["Alpha"])
    try:
        mpb.surface_render_method = "BLENDED"
    except AttributeError:
        pass
    mats["prop_blur"] = mpb

    # Navigation lights
    mr_nav, _, br = make_bsdf_mat("Spitfire_NavRed", (0.85, 0.05, 0.03, 1.0), rough=0.12)
    br.inputs["Emission Color"].default_value = (1.0, 0.08, 0.03, 1.0)
    br.inputs["Emission Strength"].default_value = 2.6
    mats["nav_red"] = mr_nav

    mg_nav, _, bg = make_bsdf_mat("Spitfire_NavGreen", (0.05, 0.80, 0.14, 1.0), rough=0.12)
    bg.inputs["Emission Color"].default_value = (0.08, 1.0, 0.18, 1.0)
    bg.inputs["Emission Strength"].default_value = 2.6
    mats["nav_green"] = mg_nav

    mw_nav, _, bw = make_bsdf_mat("Spitfire_NavWhite", (0.95, 0.95, 0.88, 1.0), rough=0.12)
    bw.inputs["Emission Color"].default_value = (1.0, 0.98, 0.88, 1.0)
    bw.inputs["Emission Strength"].default_value = 2.0
    mats["nav_white"] = mw_nav

    return mats


# -----------------------------------------------------------------------------
# Mesh helper utilities
# -----------------------------------------------------------------------------
def link_obj(obj, col, parent=None):
    col.objects.link(obj)
    if parent is not None:
        obj.parent = parent
    return obj


def set_smooth(mesh):
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    mesh.update()


def assign_planar_uv(mesh, layer_name, bounds, axes=(0, 1)):
    uv_layer = mesh.uv_layers.get(layer_name) or mesh.uv_layers.new(name=layer_name)
    a0, a1 = axes
    lo0, hi0, lo1, hi1 = bounds
    span0 = hi0 - lo0
    span1 = hi1 - lo1
    data = uv_layer.data
    verts = mesh.vertices
    for poly in mesh.polygons:
        for li in poly.loop_indices:
            co = verts[mesh.loops[li].vertex_index].co
            data[li].uv = ((co[a0] - lo0) / span0, (co[a1] - lo1) / span1)


def new_mesh_obj(name, bm, mat, col, parent=None, smooth=True):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    if mat is not None:
        mesh.materials.append(mat)
    if smooth:
        set_smooth(mesh)
    obj = bpy.data.objects.new(name, mesh)
    return link_obj(obj, col, parent)


def loft_rings(bm, rings, close_u=True, close_v=False, cap_start=False, cap_end=False):
    bm_rings = [[bm.verts.new(p) for p in ring] for ring in rings]
    n = len(bm_rings[0])
    m = len(bm_rings)
    for i in range(m if close_v else m - 1):
        r0, r1 = bm_rings[i], bm_rings[(i + 1) % m]
        for j in range(n if close_u else n - 1):
            jn = (j + 1) % n
            bm.faces.new((r0[j], r0[jn], r1[jn], r1[j]))
    if cap_start and not close_v:
        bm.faces.new(list(reversed(bm_rings[0])))
    if cap_end and not close_v:
        bm.faces.new(bm_rings[-1])
    return bm_rings


# -----------------------------------------------------------------------------
# Component builders (re-proportioned to match EP120 reference photo!)
# -----------------------------------------------------------------------------
FUSELAGE_STATIONS = [
    (3.92, 0.355,  0.355, -0.355, 1.00, 1.00, 0.00),  # Bold circular spinner backplate
    (3.74, 0.398,  0.425, -0.472, 0.96, 0.92, 0.01),  # Steep rounded brow & chin immediately aft of spinner!
    (3.48, 0.436,  0.488, -0.582, 0.92, 0.88, 0.01),  # Full muscular forward Merlin chin (like photo!)
    (3.10, 0.468,  0.542, -0.658, 0.88, 0.84, 0.01),  # Deep rounded V12 belly curve
    (2.62, 0.488,  0.592, -0.682, 0.84, 0.80, 0.01),  # Broad aft engine bay meeting tucked carb scoop
    (2.05, 0.502,  0.632, -0.662, 0.80, 0.78, 0.00),  # Firewall blending seamlessly into wing LE
    (1.40, 0.508,  0.665, -0.642, 0.76, 0.76, 0.00),  # Proud fuel tank hump ahead of windscreen
    (0.75, 0.500,  0.672, -0.624, 0.72, 0.76, 0.00),  # Windscreen sill
    (0.20, 0.484,  0.654, -0.602, 0.70, 0.78, 0.00),  # Cockpit mid
    (-0.32, 0.456, 0.715, -0.576, 0.66, 0.80, 0.00),  # High curved turtledeck behind headrest
    (-0.88, 0.410, 0.680, -0.525, 0.64, 0.82, 0.00),  # Crisp keel transition right behind wing TE
    (-1.45, 0.352, 0.615, -0.456, 0.62, 0.82, 0.00),  # Straight-tapered rear belly
    (-2.05, 0.292, 0.548, -0.392, 0.62, 0.84, 0.00),  # Fuselage roundel station
    (-2.75, 0.228, 0.472, -0.325, 0.60, 0.84, 0.00),  # Sky ID band
    (-3.30, 0.172, 0.422, -0.275, 0.58, 0.84, 0.00),  # Tailplane root
    (-3.72, 0.125, 0.390, -0.238, 0.56, 0.84, 0.00),  # Fin fillet
    (-4.04, 0.068, 0.340, -0.200, 0.55, 0.85, 0.00),  # Rudder post
]


def _interp_fuselage_station(y):
    st = FUSELAGE_STATIONS
    if y >= st[0][0]:
        return st[0]
    if y <= st[-1][0]:
        return st[-1]
    for i in range(len(st) - 1):
        y0, y1 = st[i][0], st[i + 1][0]
        if y0 >= y >= y1:
            t = (y0 - y) / (y0 - y1)
            return tuple(st[i][k] * (1.0 - t) + st[i + 1][k] * t for k in range(len(st[i])))
    return st[-1]


def fuselage_point_at_z(y, z):
    """Exact fuselage half-width |x| at (y, z) on the outer skin."""
    _, hw, zt, zb, tr, br, pinch = _interp_fuselage_station(y)
    zc = 0.5 * (zt + zb)
    hz = max(0.5 * (zt - zb), 1e-4)
    dz = max(-0.999, min(0.999, (z - zc) / hz))
    if dz >= 0:
        p_exp = 0.72 + 0.38 * tr
        sa = dz ** (1.0 / p_exp)
        ca = math.sqrt(max(0.0, 1.0 - sa * sa))
        return hw * (ca ** p_exp)
    else:
        p_exp = 0.70 + 0.34 * br
        sa = (-dz) ** (1.0 / p_exp)
        ca = math.sqrt(max(0.0, 1.0 - sa * sa))
        return hw * (1.0 - pinch * sa) * (ca ** p_exp)


def fuselage_belly_z(y):
    _, _, _, zb, _, _, _ = _interp_fuselage_station(y)
    return zb


def wing_upper_z(abs_x, y):
    """Exact wing upper surface Z at (abs_x, y) matching build_wings() with true low-wing incidence."""
    y_le, y_te, chord = wing_planform(abs_x)
    zc = wing_z_center(abs_x)
    u = min(max(abs_x / WING_SPAN_HALF, 0.0), 1.0)
    th = 0.142 * (1.0 - u) + 0.056 * u
    inc = math.radians(WING_INCIDENCE_DEG - 2.0 * (u ** 1.4))
    t = max(0.0, min(1.0, (y_le - y) / max(chord, 1e-4)))
    zu, _ = airfoil_coords(t, th, camber=0.024 * (1.0 - 0.5 * u))
    ly = (0.30 - t) * chord
    z = zc + zu * chord * math.cos(inc) + ly * math.sin(inc)
    if abs_x < 0.88 and t > 0.42:
        f = (1.0 - abs_x / 0.88) ** 1.45 * ((t - 0.42) / 0.58) ** 1.25
        z += 0.22 * f
    return z


def wing_lower_z(abs_x, y):
    y_le, y_te, chord = wing_planform(abs_x)
    zc = wing_z_center(abs_x)
    u = min(max(abs_x / WING_SPAN_HALF, 0.0), 1.0)
    th = 0.142 * (1.0 - u) + 0.056 * u
    inc = math.radians(WING_INCIDENCE_DEG - 2.0 * (u ** 1.4))
    t = max(0.0, min(1.0, (y_le - y) / max(chord, 1e-4)))
    _, zl = airfoil_coords(t, th, camber=0.024 * (1.0 - 0.5 * u))
    ly = (0.30 - t) * chord
    return zc + zl * chord * math.cos(inc) + ly * math.sin(inc)


def build_fuselage(col, parent, mats):
    """Deep, muscular, full-bodied Spitfire fuselage matching real Mk II/V proportions."""
    stations = FUSELAGE_STATIONS
    n_seg = 40
    rings = []
    for y, hw, zt, zb, tr, br, pinch in stations:
        ring = []
        zc = 0.5 * (zt + zb)
        hz = 0.5 * (zt - zb)
        for j in range(n_seg):
            ang = math.tau * j / n_seg
            ca, sa = math.cos(ang), math.sin(ang)
            if sa >= 0:
                p_exp = 0.72 + 0.38 * tr
                z = zc + hz * (abs(sa) ** p_exp)
                x = hw * math.copysign(abs(ca) ** p_exp, ca)
                # Slightly flattened cockpit side sills so canopy seats cleanly
                if -0.25 <= y <= 0.80 and sa > 0.74:
                    z = min(z, 0.47 + 0.14 * (1.0 - max(0.0, 1.0 - abs(y - 0.28) / 0.58)))
                # Subtle Merlin V12 rocker-cover shoulder bulges along forward nose
                if 2.15 <= y <= 3.72 and 0.22 <= sa <= 0.78:
                    wy = math.sin(math.pi * (y - 2.15) / 1.57)
                    wb = math.sin(math.pi * (sa - 0.22) / 0.56)
                    x += math.copysign(0.028 * wy * wb, ca)
                    z += 0.015 * wy * wb
            else:
                p_exp = 0.70 + 0.34 * br
                z = zc - hz * (abs(sa) ** p_exp)
                x = hw * (1.0 - pinch * (-sa)) * math.copysign(abs(ca) ** p_exp, ca)
            ring.append((x, y, z))
        rings.append(ring)

    bm = bmesh.new()
    loft_rings(bm, rings, close_u=True, cap_start=True, cap_end=True)

    # Classic Spitfire carburettor scoop tucked neatly back beneath aft engine bay, broad & flat-bottomed
    scoop_stations = [
        (2.74, 0.155, -0.57, -0.74),
        (2.54, 0.172, -0.58, -0.82),
        (2.18, 0.174, -0.58, -0.83),
        (1.88, 0.148, -0.57, -0.77),
        (1.58, 0.098, -0.56, -0.66),
    ]
    sc_rings = []
    for y, hw, zt, zb in scoop_stations:
        zc = 0.5 * (zt + zb)
        hz = 0.5 * (zt - zb)
        pts = []
        for j in range(18):
            a = math.tau * j / 18
            ca, sa = math.cos(a), math.sin(a)
            px = hw * math.copysign(abs(ca) ** 0.78, ca)
            pz = zc + hz * math.copysign(abs(sa) ** 0.72, sa)
            pts.append((px, y, pz))
        sc_rings.append(pts)
    loft_rings(bm, sc_rings, close_u=True, cap_start=False, cap_end=True)

    # Subtle starboard Mk II Coffman starter fairing blister
    coff = bmesh.ops.create_uvsphere(bm, u_segments=14, v_segments=8, radius=1.0)
    for v in coff["verts"]:
        v.co = Vector((0.46 + v.co.x * 0.055, 3.04 + v.co.y * 0.22, -0.02 + v.co.z * 0.072))

    obj = new_mesh_obj("Spitfire_Fuselage", bm, mats["fuselage"], col, parent)
    assign_planar_uv(obj.data, "uv_side", SIDE_BOUNDS, axes=(1, 2))
    assign_planar_uv(obj.data, "uv_top", TOP_BOUNDS, axes=(0, 1))
    obj.data.uv_layers.active = obj.data.uv_layers["uv_side"]

    # Dark recessed core inside tucked-back chin carburettor scoop
    bm_m = bmesh.new()
    m_ring = [(0.125 * math.cos(math.tau * j / 16), 2.66, -0.68 + 0.082 * math.sin(math.tau * j / 16)) for j in range(16)]
    bm_m.faces.new([bm_m.verts.new(p) for p in m_ring])
    new_mesh_obj("Spitfire_CarbIntakeCore", bm_m, mats["radiator_core"], col, parent)
    return obj


def build_propeller_and_spinner(col, parent, mats):
    """Bold 0.71m Sky ogive spinner + 3 wide sculpted Rotol blades + subtle spin blur disc."""
    prop_root = bpy.data.objects.new("Spitfire_Propeller", None)
    prop_root.location = (0.0, 3.92, 0.0)
    link_obj(prop_root, col, parent)

    bm_sp = bmesh.new()
    n_u, n_v = 36, 16
    rings = []
    for i in range(n_v):
        t = i / (n_v - 1)
        y = t * 0.78
        r = max(0.010, 0.355 * ((1.0 - t) ** 0.60))
        rings.append([(r * math.cos(math.tau * j / n_u), y, r * math.sin(math.tau * j / n_u)) for j in range(n_u)])
    loft_rings(bm_sp, rings, close_u=True, cap_start=True, cap_end=True)
    new_mesh_obj("Spitfire_Spinner", bm_sp, mats["sky"], col, prop_root)

    bm_bp = bmesh.new()
    bmesh.ops.create_cone(bm_bp, cap_ends=True, cap_tris=False, segments=36, radius1=0.358, radius2=0.358, depth=0.025,
                          matrix=Matrix.Translation((0.0, 0.004, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"))
    new_mesh_obj("Spitfire_SpinnerBackplate", bm_bp, mats["metal_dark"], col, prop_root)

    # 3 muscular wide-chord blades (diameter 3.34 m -> radius 1.67 m)
    bm_bl = bmesh.new()
    bm_tip = bmesh.new()
    for b_idx in range(3):
        ang_b = math.tau * b_idx / 3.0 + math.radians(28.0)
        rot_b = Matrix.Rotation(ang_b, 4, "Y")
        r_stations = [
            (0.28, 0.135, 0.048, 48.0),
            (0.50, 0.215, 0.042, 42.0),
            (0.82, 0.258, 0.032, 35.0),
            (1.16, 0.242, 0.024, 29.0),
            (1.46, 0.185, 0.016, 25.0),
            (1.56, 0.150, 0.013, 23.0),
            (1.67, 0.092, 0.009, 21.0),
        ]
        n_af = 12
        black_rings = []
        tip_rings = []
        for rad, chord, thick, pitch_deg in r_stations:
            pitch = math.radians(pitch_deg)
            cp, sp = math.cos(pitch), math.sin(pitch)
            ring = []
            for j in range(n_af):
                phi = math.tau * j / n_af
                lx = 0.5 * chord * math.cos(phi)
                ly = 0.5 * thick * math.sin(phi)
                rx = lx * cp - ly * sp
                ry = lx * sp + ly * cp + 0.17
                p = rot_b @ Vector((rx, ry, rad))
                ring.append((p.x, p.y, p.z))
            if rad <= 1.56:
                black_rings.append(ring)
            if rad >= 1.46:
                tip_rings.append(ring)
        loft_rings(bm_bl, black_rings, close_u=True, cap_start=True, cap_end=False)
        loft_rings(bm_tip, tip_rings, close_u=True, cap_start=False, cap_end=True)

    new_mesh_obj("Spitfire_PropBlades", bm_bl, mats["prop_black"], col, prop_root)
    new_mesh_obj("Spitfire_PropTips", bm_tip, mats["prop_yellow"], col, prop_root)

    # Subtle translucent spinning blur disc reading cleanly as in-flight motion
    bm_pd = bmesh.new()
    bmesh.ops.create_circle(bm_pd, cap_ends=True, cap_tris=False, segments=48, radius=1.67,
                            matrix=Matrix.Translation((0.0, 0.18, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"))
    new_mesh_obj("Spitfire_PropBlur", bm_pd, mats["prop_blur"], col, prop_root)
    return prop_root


def build_exhausts(col, parent, mats):
    """6 closely-grouped stub exhausts emerging cleanly along the upper nose curve (like EP120)."""
    for side_name, s in (("L", -1.0), ("R", 1.0)):
        bm = bmesh.new()
        for i in range(6):
            y0 = 3.46 - i * 0.175
            x0 = s * (0.405 + i * 0.014)
            z0 = 0.225 + i * 0.008
            rings = []
            for dy, dx, dz, rx, rz in [
                (0.00, 0.00, 0.00, 0.024, 0.030),
                (-0.045, 0.056, 0.002, 0.022, 0.032),
                (-0.135, 0.082, 0.000, 0.018, 0.034),
            ]:
                ring = []
                for j in range(10):
                    a = math.tau * j / 10
                    ring.append((x0 + s * (dx + rx * math.cos(a)), y0 + dy, z0 + dz + rz * math.sin(a)))
                rings.append(ring)
            loft_rings(bm, rings, close_u=True, cap_start=True, cap_end=True)
        new_mesh_obj(f"Spitfire_Exhaust_{side_name}", bm, mats["exhaust"], col, parent)


def build_wings(col, parent, mats):
    """Beefier elliptical Spitfire Mk IIa wings with generous karman root fillets."""
    bm = bmesh.new()
    us = [
        0.00, 0.06, 0.12, 0.18, 0.26, 0.34, 0.42, 0.50,
        0.58, 0.66, 0.74, 0.81, 0.87, 0.92, 0.955, 0.978, 0.992, 0.998,
    ]
    xs_all = [-u * WING_SPAN_HALF for u in reversed(us[1:])] + [u * WING_SPAN_HALF for u in us]
    n_c = 24
    rings = []
    for x in xs_all:
        ax = abs(x)
        u = ax / WING_SPAN_HALF
        y_le, y_te, chord = wing_planform(ax)
        zc = wing_z_center(ax)
        th = 0.142 * (1.0 - u) + 0.056 * u
        inc = math.radians(WING_INCIDENCE_DEG - 2.0 * (u ** 1.4))
        cw, sw = math.cos(inc), math.sin(inc)
        ring = []
        for j in range(n_c):
            ang = math.tau * j / n_c
            t = 0.5 * (1.0 + math.cos(ang))
            zu, zl = airfoil_coords(t, th, camber=0.024 * (1.0 - 0.5 * u))
            lz = (zu if math.sin(ang) >= 0 else zl) * chord
            ly = (0.30 - t) * chord
            rz = lz * cw + ly * sw
            y = y_le - t * chord
            z = zc + rz
            if ax < 0.88 and t > 0.42:
                f = (1.0 - ax / 0.88) ** 1.45 * ((t - 0.42) / 0.58) ** 1.25
                z += 0.22 * f
            ring.append((x, y, z))
        rings.append(ring)

    loft_rings(bm, rings, close_u=True, cap_start=True, cap_end=True)

    obj = new_mesh_obj("Spitfire_Wings", bm, mats["wing"], col, parent)
    assign_planar_uv(obj.data, "uv_top", TOP_BOUNDS, axes=(0, 1))
    obj.data.uv_layers.active = obj.data.uv_layers["uv_top"]

    # Seamless concave Spitfire Karman wing-root fillets + smooth belly fairing
    build_wing_root_fillets(col, parent, mats)

    # Flush .303 Browning gun-port openings
    bm_gp = bmesh.new()
    for s in (-1.0, 1.0):
        for gx in (1.76, 1.97, 2.54, 2.76):
            yle, _, _ = wing_planform(gx)
            gz = wing_z_center(gx) + 0.020
            bmesh.ops.create_cone(bm_gp, cap_ends=True, cap_tris=False, segments=10, radius1=0.017, radius2=0.017, depth=0.022,
                                  matrix=Matrix.Translation((s * gx, yle - 0.004, gz)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"))
    new_mesh_obj("Spitfire_GunPorts", bm_gp, mats["radiator_core"], col, parent)
    return obj


def _fillet_envelope(y):
    """Returns (flare_width_outward, climb_height_up_fuselage) for the Spitfire Karman saddle.
    Sweeps from a slim fairing at the leading edge into a broad sculpted saddle across the
    trailing edge, tapering smoothly back into the aft fuselage flank.
    """
    # Authentic low-wing Karman fairing height & sweeping rear saddle
    if y >= 2.02 or y <= -1.48:
        return 0.0, 0.0
    if y > -0.60:
        t = (2.02 - y) / (2.02 - (-0.60))
        w = 0.16 * math.sin(min(1.0, t * 1.45) * math.pi * 0.5) + 0.34 * (t ** 1.65)
        h = 0.18 * math.sin(min(1.0, t * 1.35) * math.pi * 0.5) + 0.28 * (t ** 1.45)
        return w, h
    else:
        t = (y - (-1.48)) / (-0.60 - (-1.48))
        s = t * t * (3.0 - 2.0 * t)
        return 0.50 * (s ** 1.15), 0.46 * (s ** 1.05)


def build_wing_root_fillets(col, parent, mats):
    """Sculpts tangent-continuous concave Spitfire Karman wing-root fillets & belly saddle.
    Uses exact fuselage/wing skin intersection queries + custom cubic Bezier concavity so
    there is zero floating edge, zero abrupt 90-deg crease, and seamless paint wrap.
    """
    bm_f = bmesh.new()
    # Dense smooth Y stations spanning from well ahead of LE to tail taper
    ys = [1.96 - i * (3.42 / 34.0) for i in range(35)]
    n_u = 14

    def bezier(p0, c1, c2, p1, u):
        om = 1.0 - u
        return (
            p0 * (om * om * om)
            + c1 * (3.0 * om * om * u)
            + c2 * (3.0 * om * u * u)
            + p1 * (u * u * u)
        )

    for s in (-1.0, 1.0):
        # Store exact (top_ring, bot_check) so each station forms a seamless concave ribbon
        rings = []
        for y in ys:
            w, h = _fillet_envelope(y)
            # Wing root reference surface Z at approximate fuselage flank
            x_approx = fuselage_point_at_z(y, WING_BASE_Z)
            y_le_w, y_te_w, _ = wing_planform(min(x_approx, 0.85))
            if y_te_w <= y <= y_le_w:
                z_wing_edge = wing_upper_z(x_approx, y)
            elif y > y_le_w:
                # Forward fairing tapers down onto the fuselage flank cleanly ahead of LE
                z_wing_edge = WING_BASE_Z - 0.04
            else:
                # Behind TE, saddle tapers gracefully downward/inward to lower fuselage flank
                t_aft = min(1.0, (y_te_w - y) / 0.72)
                z_te_root = wing_upper_z(x_approx, y_te_w)
                z_wing_edge = z_te_root * (1.0 - t_aft) + (fuselage_belly_z(y) + 0.14) * t_aft

            # Upper fuselage attachment point (slightly tucked inside skin for watertightness)
            z_top = z_wing_edge + h
            x_fus_top = fuselage_point_at_z(y, z_top)
            p0 = Vector((s * max(0.02, x_fus_top - 0.022), y, z_top))

            # Outer wing attachment point (lands smoothly on the wing upper surface!)
            x_out = max(x_fus_top + w, fuselage_point_at_z(y, z_wing_edge) + w)
            if y_te_w <= y <= y_le_w:
                z_out = wing_upper_z(x_out, y) - 0.008
            else:
                # Behind TE or ahead of LE, tuck edge cleanly onto fuselage contour (zero sliver!)
                z_out = z_wing_edge - 0.022
                x_out = fuselage_point_at_z(y, z_out) - 0.015

            p1 = Vector((s * x_out, y, z_out))
            dx = p1.x - p0.x
            dz = p0.z - p1.z
            # True concave Karman arc: leaves fuselage nearly vertically, lands on wing nearly tangentially!
            c1 = Vector((p0.x + dx * 0.06, y, p0.z - dz * 0.64))
            c2 = Vector((p0.x + dx * 0.46, y, p1.z + dz * 0.05))

            pts = []
            for j in range(n_u):
                u = j / (n_u - 1)
                pts.append(bezier(p0, c1, c2, p1, u))
            # Keep winding consistent outward-facing (+Z / +/-X)
            rings.append(pts if s > 0 else list(reversed(pts)))
        loft_rings(bm_f, rings, close_u=False, cap_start=False, cap_end=False)

    obj = new_mesh_obj("Spitfire_WingFillets", bm_f, mats["fillet_top"], col, parent)
    assign_planar_uv(obj.data, "uv_top", TOP_BOUNDS, axes=(0, 1))
    obj.data.uv_layers.active = obj.data.uv_layers["uv_top"]
    sub = obj.modifiers.new("FilletSmooth", type="SUBSURF")
    sub.levels = 1
    sub.render_levels = 2

    # Sleek low-wing centre-section belly skin (Sky Type S, completely flush — no hanging canoe!)
    bm_b = bmesh.new()
    b_ys = [1.98 - i * (2.82 / 22.0) for i in range(23)]
    b_rings = []
    for y in b_ys:
        t = (y - (-0.84)) / (1.98 - (-0.84))
        env = math.sin(max(0.0, min(1.0, t)) * math.pi) ** 0.75
        hw_b = 0.16 + 0.32 * env
        z_wing_c = wing_lower_z(min(hw_b, 0.54), y) if (-0.79 <= y <= 1.91) else fuselage_belly_z(y)
        z_top_b = min(z_wing_c + 0.08, fuselage_belly_z(y) + 0.10)
        z_bot_b = min(fuselage_belly_z(y), z_wing_c) - 0.006 * env
        pts = []
        for j in range(15):
            a = math.pi * j / 14.0
            px = hw_b * math.cos(a)
            pz = z_top_b - (z_top_b - z_bot_b) * (math.sin(a) ** 0.42)
            pts.append((px, y, pz))
        b_rings.append(pts)
    loft_rings(bm_b, b_rings, close_u=False, cap_start=False, cap_end=False)
    obj_b = new_mesh_obj("Spitfire_BellyFairing", bm_b, mats["sky"], col, parent)
    sub_b = obj_b.modifiers.new("BellySmooth", type="SUBSURF")
    sub_b.levels = 1
    sub_b.render_levels = 2
    return obj


def build_underwing_radiators(col, parent, mats):
    """Authentic aft-positioned Spitfire Mk IIa under-wing radiator housings + open circular wheel wells!
    Unlike BS410 (a Mk IX with twin symmetrical radiators), the Mk IIa carries a large deep
    glycol radiator bath under the starboard wing and a compact oil cooler under the port wing,
    both positioned aft near mid-to-trailing chord directly behind the open circular wheel wells.
    """
    # --- 1. Starboard glycol radiator bath (Y = +0.68 -> -0.68, X = +1.04, chamfered flat-bottom duct!) ---
    xc_r = 1.04
    bm_r = bmesh.new()
    rad_stations = [
        (0.66,  0.34, wing_lower_z(xc_r, 0.66) + 0.02, wing_lower_z(xc_r, 0.66) - 0.30),
        (0.46,  0.36, wing_lower_z(xc_r, 0.46) + 0.02, wing_lower_z(xc_r, 0.46) - 0.34),
        (-0.10, 0.36, wing_lower_z(xc_r, -0.10) + 0.02, wing_lower_z(xc_r, -0.10) - 0.35),
        (-0.42, 0.34, wing_lower_z(xc_r, -0.42) + 0.01, wing_lower_z(xc_r, -0.42) - 0.28),
        (-0.58, 0.31, wing_lower_z(xc_r, -0.58) - 0.01, wing_lower_z(xc_r, -0.58) - 0.16),
    ]
    rings = []
    for y, hw, zt, zb in rad_stations:
        rings.append([
            (xc_r - hw, y, zt),
            (xc_r + hw, y, zt),
            (xc_r + hw * 0.96, y, zb + 0.065),
            (xc_r + hw * 0.78, y, zb),
            (xc_r - hw * 0.78, y, zb),
            (xc_r - hw * 0.96, y, zb + 0.065),
        ])
    loft_rings(bm_r, rings, close_u=True, cap_start=False, cap_end=True)
    obj_r = new_mesh_obj("Spitfire_Radiator", bm_r, mats["sky"], col, parent)

    z_rc = wing_lower_z(xc_r, 0.60) - 0.145
    bm_rc = bmesh.new()
    bmesh.ops.create_cube(bm_rc, size=1.0, matrix=Matrix.Translation((xc_r, 0.60, z_rc)) @ Matrix.Diagonal((0.56, 0.04, 0.26, 1.0)))
    new_mesh_obj("Spitfire_RadiatorCore", bm_rc, mats["radiator_core"], col, parent, smooth=False)

    # --- 2. Port oil cooler scoop (Y = +0.62 -> -0.34, X = -1.00, aft behind port wheel well!) ---
    xc_o = -1.00
    bm_o = bmesh.new()
    oc_stations = [
        (0.62,  0.165, wing_lower_z(abs(xc_o), 0.62) + 0.03, wing_lower_z(abs(xc_o), 0.62) - 0.21),
        (0.38,  0.180, wing_lower_z(abs(xc_o), 0.38) + 0.03, wing_lower_z(abs(xc_o), 0.38) - 0.23),
        (-0.08, 0.165, wing_lower_z(abs(xc_o), -0.08) + 0.03, wing_lower_z(abs(xc_o), -0.08) - 0.19),
        (-0.34, 0.115, wing_lower_z(abs(xc_o), -0.34) + 0.03, wing_lower_z(abs(xc_o), -0.34) - 0.11),
    ]
    o_rings = []
    for y, hw, zt, zb in oc_stations:
        h_s = zt - zb
        o_rings.append([(xc_o + hw * math.cos(math.pi * j / 12), y, zt - h_s * math.sin(math.pi * j / 12)) for j in range(13)])
    loft_rings(bm_o, o_rings, close_u=True, cap_start=False, cap_end=True)
    new_mesh_obj("Spitfire_OilCooler", bm_o, mats["sky"], col, parent)

    z_oc = wing_lower_z(abs(xc_o), 0.56) - 0.095
    bm_oc = bmesh.new()
    bmesh.ops.create_uvsphere(bm_oc, u_segments=12, v_segments=6, radius=0.12,
                              matrix=Matrix.Translation((xc_o, 0.57, z_oc)) @ Matrix.Diagonal((1.0, 0.3, 0.78, 1.0)))
    new_mesh_obj("Spitfire_OilCoolerCore", bm_oc, mats["radiator_core"], col, parent)

    # --- 3. Subtle flush rim rings for the open circular wheel wells (zero protruding pancake!) ---
    # Wheel bay recess, rubber tyre sidewall, and alloy hub are painted flush into spitfire_bottom.png;
    # these ultra-thin bevelled rim rings match both wing dihedral AND local chord incidence so they sit dead flush!
    dihed = math.radians(WING_DIHEDRAL_DEG)
    for side_name, s in (("L", -1.0), ("R", 1.0)):
        wx = s * 1.38
        wy = 1.08
        wz = wing_lower_z(abs(wx), wy)
        u_w = abs(wx) / WING_SPAN_HALF
        inc_rad = math.radians(WING_INCIDENCE_DEG - 2.0 * (u_w ** 1.4))
        # Exact tangent frame: match dihedral around Y AND incidence around X!
        tilt = Matrix.Rotation(-s * dihed, 4, "Y") @ Matrix.Rotation(inc_rad, 4, "X")
        well_origin = Vector((wx, wy, wz))

        bm_ring = bmesh.new()
        r_maj, r_min = 0.345, 0.011
        rings_t = []
        for i in range(28):
            a = math.tau * i / 28
            ring = []
            for j in range(10):
                b = math.tau * j / 10
                r = r_maj + r_min * math.cos(b)
                lp = Vector((r * math.cos(a), r * math.sin(a), -0.004 + 0.007 * math.sin(b)))
                wp = well_origin + (tilt @ lp)
                ring.append((wp.x, wp.y, wp.z))
            rings_t.append(ring)
        loft_rings(bm_ring, rings_t, close_u=True, close_v=True)
        new_mesh_obj(f"Spitfire_WheelWellRim_{side_name}", bm_ring, mats["sky"], col, parent)

    return obj_r


def build_tail_unit(col, parent, mats):
    """Broad, full, iconic rounded Spitfire vertical fin/rudder (with lower skirt) & elliptical tailplane."""
    z_levels = [
        (-0.28, -3.96, -4.42, 0.055),  # Lower rudder skirt sweeping cleanly below tailcone!
        (-0.10, -3.72, -4.56, 0.075),
        (0.22,  -3.12, -4.64, 0.105),
        (0.55,  -3.32, -4.68, 0.098),
        (0.92,  -3.48, -4.68, 0.088),
        (1.28,  -3.62, -4.64, 0.076),
        (1.60,  -3.73, -4.55, 0.062),
        (1.85,  -3.83, -4.42, 0.048),
        (2.00,  -3.92, -4.28, 0.032),
        (2.09,  -3.99, -4.16, 0.018),
        (2.12,  -4.04, -4.10, 0.008),
    ]
    n_af = 22
    fin_rings = []
    for z, y_le, y_te, half_t in z_levels:
        chord = max(y_le - y_te, 0.06)
        ring = []
        for j in range(n_af):
            ang = math.tau * j / n_af
            t = 0.5 * (1.0 + math.cos(ang))
            zu, _ = airfoil_coords(t, (2.0 * half_t) / chord, camber=0.0)
            x = math.copysign(zu * chord, math.sin(ang))
            y = y_le - t * chord
            ring.append((x, y, z))
        fin_rings.append(ring)

    bm_fin = bmesh.new()
    loft_rings(bm_fin, fin_rings, close_u=True, cap_start=True, cap_end=True)
    obj_fin = new_mesh_obj("Spitfire_FinAndRudder", bm_fin, mats["fuselage"], col, parent)
    assign_planar_uv(obj_fin.data, "uv_side", SIDE_BOUNDS, axes=(1, 2))
    assign_planar_uv(obj_fin.data, "uv_top", TOP_BOUNDS, axes=(0, 1))
    obj_fin.data.uv_layers.active = obj_fin.data.uv_layers["uv_side"]

    us = [0.0, 0.15, 0.30, 0.45, 0.60, 0.74, 0.85, 0.93, 0.985]
    xs_all = [-u * 1.68 for u in reversed(us[1:])] + [u * 1.68 for u in us]
    tp_rings = []
    for x in xs_all:
        ax = abs(x)
        u = ax / 1.68
        y_le, y_te, chord = tailplane_planform(ax)
        th = 0.115 * (1.0 - 0.32 * u)
        ring = []
        for j in range(18):
            ang = math.tau * j / 18
            t = 0.5 * (1.0 + math.cos(ang))
            zu, _ = airfoil_coords(t, th, camber=0.0)
            z = 0.24 + math.copysign(zu * chord, math.sin(ang))
            y = y_le - t * chord
            ring.append((x, y, z))
        tp_rings.append(ring)

    bm_tp = bmesh.new()
    loft_rings(bm_tp, tp_rings, close_u=True, cap_start=True, cap_end=True)
    obj_tp = new_mesh_obj("Spitfire_Tailplane", bm_tp, mats["wing"], col, parent)
    assign_planar_uv(obj_tp.data, "uv_top", TOP_BOUNDS, axes=(0, 1))
    obj_tp.data.uv_layers.active = obj_tp.data.uv_layers["uv_top"]
    return obj_fin, obj_tp


def build_cockpit_and_canopy(col, parent, mats):
    """Interior cockpit tub + sturdy framed blown-top Mk II canopy seated cleanly on deep sill."""
    bm_ck = bmesh.new()
    bmesh.ops.create_cube(bm_ck, size=1.0, matrix=Matrix.Translation((0.0, -0.10, 0.67)) @ Matrix.Diagonal((0.40, 0.055, 0.36, 1.0)))
    bmesh.ops.create_cube(bm_ck, size=1.0, matrix=Matrix.Translation((0.0, -0.04, 0.81)) @ Matrix.Diagonal((0.20, 0.065, 0.18, 1.0)))
    bmesh.ops.create_cube(bm_ck, size=1.0, matrix=Matrix.Translation((0.0, 0.04, 0.44)) @ Matrix.Diagonal((0.44, 0.045, 0.44, 1.0)))
    bmesh.ops.create_cube(bm_ck, size=1.0, matrix=Matrix.Translation((0.0, 0.24, 0.24)) @ Matrix.Diagonal((0.44, 0.38, 0.045, 1.0)))
    bmesh.ops.create_cube(bm_ck, size=1.0, matrix=Matrix.Translation((0.0, 0.72, 0.56)) @ Matrix.Diagonal((0.64, 0.08, 0.30, 1.0)))
    # Side consoles tucked cleanly inside the fuselage walls (never poke outside canopy rail!)
    for s in (-1.0, 1.0):
        bmesh.ops.create_cube(bm_ck, size=1.0, matrix=Matrix.Translation((s * 0.25, 0.36, 0.34)) @ Matrix.Diagonal((0.06, 0.64, 0.20, 1.0)))
    bmesh.ops.create_cone(bm_ck, cap_ends=True, cap_tris=False, segments=8, radius1=0.020, radius2=0.015, depth=0.38,
                          matrix=Matrix.Translation((0.0, 0.46, 0.44)) @ Matrix.Rotation(math.radians(-10), 4, "X"))
    new_mesh_obj("Spitfire_CockpitInterior", bm_ck, mats["interior"], col, parent, smooth=False)

    bm_hd = bmesh.new()
    bmesh.ops.create_cube(bm_hd, size=1.0, matrix=Matrix.Translation((0.0, -0.005, 0.82)) @ Matrix.Diagonal((0.18, 0.048, 0.14, 1.0)))
    new_mesh_obj("Spitfire_Headrest", bm_hd, mats["leather"], col, parent, smooth=True)

    bm_gs = bmesh.new()
    bmesh.ops.create_cube(bm_gs, size=1.0, matrix=Matrix.Translation((0.0, 0.70, 0.74)) @ Matrix.Diagonal((0.08, 0.10, 0.075, 1.0)))
    new_mesh_obj("Spitfire_Gunsight", bm_gs, mats["metal_dark"], col, parent, smooth=False)

    # Full, proud, domed Spitfire canopy seated cleanly on higher fuselage sill
    canopy_stations = [
        (0.96, 0.38, 0.56, 0.62),  # Windscreen front base
        (0.64, 0.36, 0.56, 0.92),  # Armoured windscreen top bow
        (0.28, 0.35, 0.55, 1.03),  # Domed sliding hood crown
        (-0.14, 0.33, 0.56, 0.97), # Hood rear bow
        (-0.52, 0.30, 0.58, 0.82), # Rear fixed glazing
        (-0.88, 0.25, 0.60, 0.68), # Blend smoothly into tall turtledeck
    ]
    c_rings = []
    for y, hw, zb, zt in canopy_stations:
        pts = []
        for j in range(17):
            a = math.pi * j / 16.0
            ca, sa = math.cos(a), math.sin(a)
            pts.append((hw * ca, y, zb + (zt - zb) * (sa ** 0.76)))
        c_rings.append(pts)

    bm_gl = bmesh.new()
    loft_rings(bm_gl, c_rings, close_u=False, cap_start=False, cap_end=False)
    new_mesh_obj("Spitfire_CanopyGlass", bm_gl, mats["glass"], col, parent)

    bm_fr = bmesh.new()
    for y, hw, zb, zt in canopy_stations:
        ring_a = [Vector((hw * math.cos(math.pi * j / 16.0), y, zb + (zt - zb) * (math.sin(math.pi * j / 16.0) ** 0.76))) for j in range(17)]
        for j in range(len(ring_a) - 1):
            p0, p1 = ring_a[j], ring_a[j + 1]
            vec = p1 - p0
            if vec.length < 1e-4:
                continue
            q = Vector((0, 0, 1)).rotation_difference(vec.normalized()).to_matrix().to_4x4()
            bmesh.ops.create_cube(bm_fr, size=1.0,
                                  matrix=Matrix.Translation(0.5 * (p0 + p1)) @ q @ Matrix.Diagonal((0.026, 0.036, vec.length + 0.012, 1.0)))
    for s in (-1.0, 1.0):
        bmesh.ops.create_cube(bm_fr, size=1.0,
                              matrix=Matrix.Translation((s * 0.34, 0.04, 0.565)) @ Matrix.Diagonal((0.034, 1.84, 0.038, 1.0)))
    # Streamlined rear-view mirror housing atop windscreen frame
    bmesh.ops.create_cube(bm_fr, size=1.0,
                          matrix=Matrix.Translation((0.0, 0.62, 0.955)) @ Matrix.Diagonal((0.072, 0.14, 0.056, 1.0)))
    new_mesh_obj("Spitfire_CanopyFrame", bm_fr, mats["dark_green"], col, parent, smooth=False)


def build_retracted_tailwheel(col, parent, mats):
    """Compact sleek streamlined tailwheel tucked cleanly beneath the tailcone (authentic Mk IIa in-flight silhouette)."""
    # Streamlined teardrop fork fairing
    bm_st = bmesh.new()
    top = Vector((0.0, -3.55, -0.22))
    pos = Vector((0.0, -3.76, -0.39))
    vec = pos - top
    q = Vector((0, 0, 1)).rotation_difference(vec.normalized()).to_matrix().to_4x4()
    bmesh.ops.create_cone(bm_st, cap_ends=True, cap_tris=False, segments=12, radius1=0.022, radius2=0.042, depth=vec.length,
                          matrix=Matrix.Translation(0.5 * (top + pos)) @ q)
    new_mesh_obj("Spitfire_TailStrut", bm_st, mats["metal_dark"], col, parent)

    # Tiny solid rubber tailwheel tucked snugly into the fork
    bm_tw = bmesh.new()
    r_maj, r_min = 0.064, 0.034
    tw_rings = []
    for i in range(18):
        a = math.tau * i / 18
        tw_rings.append([(r_min * math.sin(math.tau * j / 10), pos.y + (r_maj + r_min * math.cos(math.tau * j / 10)) * math.cos(a), pos.z + (r_maj + r_min * math.cos(math.tau * j / 10)) * math.sin(a)) for j in range(10)])
    loft_rings(bm_tw, tw_rings, close_u=True, close_v=True)
    new_mesh_obj("Spitfire_TailWheel", bm_tw, mats["rubber"], col, parent)


def build_details(col, parent, mats):
    """Tapered blade aerial mast, taut aerial wire, pitot tube, and flush navigation lights."""
    bm_mast = bmesh.new()
    mast_rings = [
        [(-0.013, -0.88, 0.62), (0.013, -0.88, 0.62), (0.013, -1.03, 0.62), (-0.013, -1.03, 0.62)],
        [(-0.008, -1.04, 1.48), (0.008, -1.04, 1.48), (0.008, -1.11, 1.48), (-0.008, -1.11, 1.48)],
    ]
    loft_rings(bm_mast, mast_rings, close_u=True, cap_start=True, cap_end=True)
    new_mesh_obj("Spitfire_AerialMast", bm_mast, mats["dark_green"], col, parent, smooth=False)

    mast_top = Vector((0.0, -1.08, 1.46))
    fin_top = Vector((0.0, -3.96, 2.02))
    wv = fin_top - mast_top
    wq = Vector((0, 0, 1)).rotation_difference(wv.normalized()).to_matrix().to_4x4()
    bm_w = bmesh.new()
    bmesh.ops.create_cone(bm_w, cap_ends=True, cap_tris=False, segments=6, radius1=0.004, radius2=0.004, depth=wv.length,
                          matrix=Matrix.Translation(0.5 * (mast_top + fin_top)) @ wq)
    new_mesh_obj("Spitfire_AerialWire", bm_w, mats["wire"], col, parent)

    # Under-port-wing L-shaped pitot tube
    px = -3.15
    yle, _, _ = wing_planform(abs(px))
    pz = wing_z_center(abs(px)) - 0.14
    bm_p = bmesh.new()
    bmesh.ops.create_cube(bm_p, size=1.0, matrix=Matrix.Translation((px, yle - 0.42, pz + 0.07)) @ Matrix.Diagonal((0.018, 0.032, 0.16, 1.0)))
    bmesh.ops.create_cone(bm_p, cap_ends=True, cap_tris=False, segments=8, radius1=0.010, radius2=0.008, depth=0.34,
                          matrix=Matrix.Translation((px, yle - 0.27, pz)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"))
    new_mesh_obj("Spitfire_Pitot", bm_p, mats["metal_dark"], col, parent)

    for name, x_s, mat_k in (("Port", -1.0, "nav_red"), ("Starboard", 1.0, "nav_green")):
        yle, yte, _ = wing_planform(5.58)
        lz = wing_z_center(5.58)
        bm_n = bmesh.new()
        bmesh.ops.create_uvsphere(bm_n, u_segments=10, v_segments=6, radius=0.025,
                                  matrix=Matrix.Translation((x_s * 5.605, 0.5 * (yle + yte) + 0.03, lz)) @ Matrix.Diagonal((0.8, 1.6, 0.65, 1.0)))
        new_mesh_obj(f"Spitfire_NavLight_{name}", bm_n, mats[mat_k], col, parent)

    bm_twl = bmesh.new()
    bmesh.ops.create_uvsphere(bm_twl, u_segments=10, v_segments=6, radius=0.020,
                              matrix=Matrix.Translation((0.0, -4.66, 0.72)))
    new_mesh_obj("Spitfire_NavLight_Tail", bm_twl, mats["nav_white"], col, parent)


# -----------------------------------------------------------------------------
# Clean atmospheric in-flight environment (English summer sky & soft cloud fill)
# -----------------------------------------------------------------------------
def build_environment(env_col):
    # Warm English summer sun from upper south-east
    sun_dir = Vector((0.58, -0.42, 0.70)).normalized()
    sun_data = bpy.data.lights.new("Sun_Key", type="SUN")
    sun_data.energy = 4.6
    sun_data.angle = math.radians(1.6)
    sun_data.color = (1.0, 0.95, 0.87)
    sun_obj = bpy.data.objects.new("Sun_Key", sun_data)
    sun_obj.rotation_euler = sun_dir.to_track_quat("Z", "Y").to_euler()
    sun_obj.location = sun_dir * 25.0
    env_col.objects.link(sun_obj)

    # Cool blue sky fill from opposite upper quadrant
    fill_data = bpy.data.lights.new("Area_SkyFill", type="AREA")
    fill_data.energy = 240.0
    fill_data.size = 16.0
    fill_data.color = (0.72, 0.85, 1.0)
    fill_obj = bpy.data.objects.new("Area_SkyFill", fill_data)
    fill_obj.location = (-13.0, 9.0, 6.0)
    fill_obj.rotation_euler = (Vector((0, 0, 0)) - fill_obj.location).to_track_quat("-Z", "Y").to_euler()
    env_col.objects.link(fill_obj)

    # Gentle green-cream ground bounce from below so the Sky Type S belly & radiator shine!
    bnc_data = bpy.data.lights.new("Area_GroundBounce", type="AREA")
    bnc_data.energy = 150.0
    bnc_data.size = 18.0
    bnc_data.color = (0.74, 0.84, 0.70)
    bnc_obj = bpy.data.objects.new("Area_GroundBounce", bnc_data)
    bnc_obj.location = (2.0, -2.0, -9.0)
    bnc_obj.rotation_euler = (Vector((0, 0, 0)) - bnc_obj.location).to_track_quat("-Z", "Y").to_euler()
    env_col.objects.link(bnc_obj)

    # Crisp summer sky world gradient (rich cerulean overhead, warm cloud-bright horizon)
    world = bpy.context.scene.world or bpy.data.worlds.new("Aviator_Sky")
    bpy.context.scene.world = world
    if not world.node_tree:
        world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    tc = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.0
    ramp.color_ramp.elements[0].color = (0.34, 0.44, 0.36, 1.0)  # Soft hazy distant countryside glow below horizon
    eh = ramp.color_ramp.elements.new(0.49)
    eh.color = (0.76, 0.83, 0.90, 1.0)  # Warm cloud-bright horizon
    ramp.color_ramp.elements[1].position = 0.86
    ramp.color_ramp.elements[1].color = (0.16, 0.39, 0.78, 1.0)  # Summer sky blue
    mr = nt.nodes.new("ShaderNodeMapRange")
    mr.inputs["From Min"].default_value = -0.5
    mr.inputs["From Max"].default_value = 0.65
    nt.links.new(tc.outputs["Generated"], sep.inputs["Vector"])
    nt.links.new(sep.outputs["Z"], mr.inputs["Value"])
    nt.links.new(mr.outputs["Result"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = 1.0
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])


def make_camera(name, loc, target, lens=50.0, col=None):
    cam_data = bpy.data.cameras.new(name)
    cam_data.lens = lens
    cam_data.clip_end = 2500.0
    cam_obj = bpy.data.objects.new(name, cam_data)
    cam_obj.location = loc
    cam_obj.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    col.objects.link(cam_obj)
    return cam_obj


def configure_render(scene):
    scene.render.engine = "BLENDER_EEVEE"
    scene.view_settings.view_transform = "AgX"
    try:
        scene.view_settings.look = "AgX - Medium High Contrast"
    except TypeError:
        pass
    scene.render.resolution_x = 1280
    scene.render.resolution_y = 720
    scene.render.resolution_percentage = 100
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0


def reset_scene():
    scene = bpy.context.scene
    scene.name = "Spitfire"
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    for col in list(bpy.data.collections):
        bpy.data.collections.remove(col, do_unlink=True)
    for me in list(bpy.data.meshes):
        bpy.data.meshes.remove(me, do_unlink=True)
    for mat in list(bpy.data.materials):
        bpy.data.materials.remove(mat, do_unlink=True)
    for cam in list(bpy.data.cameras):
        bpy.data.cameras.remove(cam, do_unlink=True)
    for lt in list(bpy.data.lights):
        bpy.data.lights.remove(lt, do_unlink=True)
    for im in list(bpy.data.images):
        if im.name != "Render Result":
            bpy.data.images.remove(im, do_unlink=True)
    return scene


def focus_on_screen_viewport():
    for wm in bpy.data.window_managers:
        for win in wm.windows:
            for area in win.screen.areas:
                if area.type == "VIEW_3D":
                    for space in area.spaces:
                        if space.type == "VIEW_3D":
                            space.shading.type = "MATERIAL"
                            space.shading.use_scene_lights = True
                            space.shading.use_scene_world = True
                            space.lens = 50.0
                            space.clip_end = 2500.0
                            r3d = space.region_3d
                            r3d.view_location = Vector((0.0, 0.1, 0.05))
                            r3d.view_distance = 12.2
                            r3d.view_rotation = Euler((math.radians(82), 0.0, math.radians(144)), "XYZ").to_quaternion()
                            r3d.view_perspective = "PERSP"


def render_previews(scene, env_col):
    os.makedirs(RENDER_DIR, exist_ok=True)
    views = [
        ("01_hero_front_34.png", (9.2, 8.2, 1.4), (0.0, 0.2, 0.0), 50.0),
        ("02_side_port.png",     (-12.6, 0.0, 0.2), (0.0, -0.1, 0.0), 55.0),
        ("03_side_stbd.png",     (12.6, 0.0, 0.2), (0.0, -0.1, 0.0), 55.0),
        ("04_top_plan.png",      (0.0, 0.15, 14.8), (0.0, 0.15, 0.0), 50.0),
        ("05_rear_34.png",       (-8.8, -7.8, 1.8), (0.0, -0.15, 0.0), 50.0),
        ("06_belly_34.png",      (-7.2, 6.2, -3.4), (0.0, 0.2, -0.2), 50.0),
    ]
    prev_cam = scene.camera
    for fname, loc, target, lens in views:
        cam = make_camera("PreviewCam", loc, target, lens, env_col)
        scene.camera = cam
        scene.render.filepath = os.path.join(RENDER_DIR, fname)
        bpy.ops.render.render(write_still=True)
        bpy.data.objects.remove(cam, do_unlink=True)
    scene.camera = prev_cam


def build_all(render_previews_flag=None):
    scene = reset_scene()
    configure_render(scene)

    spit_col = bpy.data.collections.new("Spitfire")
    env_col = bpy.data.collections.new("Environment")
    scene.collection.children.link(spit_col)
    scene.collection.children.link(env_col)

    print("Generating Spitfire Mk IIa textures...")
    tex = generate_textures()
    mats = build_materials(tex)

    root = bpy.data.objects.new("Spitfire_Root", None)
    root.empty_display_type = "ARROWS"
    root.empty_display_size = 1.0
    link_obj(root, spit_col)

    print("Building muscular in-flight Spitfire Mk IIa geometry...")
    build_fuselage(spit_col, root, mats)
    build_propeller_and_spinner(spit_col, root, mats)
    build_exhausts(spit_col, root, mats)
    build_wings(spit_col, root, mats)
    build_underwing_radiators(spit_col, root, mats)
    build_tail_unit(spit_col, root, mats)
    build_cockpit_and_canopy(spit_col, root, mats)
    build_retracted_tailwheel(spit_col, root, mats)
    build_details(spit_col, root, mats)

    # Gentle dynamic in-flight bank (zero rotation_euler for exact level flight along +Y)
    root.rotation_euler = (
        math.radians(FLIGHT_PITCH_DEG),
        math.radians(FLIGHT_ROLL_DEG),
        math.radians(FLIGHT_YAW_DEG),
    )
    root.location = (0.0, 0.0, 0.0)

    build_environment(env_col)
    hero_cam = make_camera("Camera", (9.2, 8.2, 1.4), (0.0, 0.2, 0.0), 50.0, env_col)
    scene.camera = hero_cam

    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    print(f"Saved {BLEND_PATH}")

    do_render = (os.environ.get("SPITFIRE_RENDER_PREVIEWS", "1") == "1") if render_previews_flag is None else render_previews_flag
    if do_render:
        print("Rendering preview angles...")
        render_previews(scene, env_col)

    focus_on_screen_viewport()
    print("In-flight Spitfire Mk IIa ready on screen!")


if __name__ == "__main__":
    build_all()
