"""Writes the Spitfire that the chase view flies, from the finished model.

    Blender -b Blender/Spitfire.blend --python Blender/export_spitfire.py

writes, into Sources/AviatorApp/Resources, one picture of all its paint (Spitfire.jpg) and Spitfire.mesh,
little-endian: "AVP1", the numbers of vertices and of parts, each part's number of indices, then the vertices
and the indices. The parts are, in order: its outline from above, for its shadow; the airframe; the left and
right wheels and legs, about the hinge each swings on; the propeller, still; the disc it makes when turning;
and the canopy's glass. A vertex is 20 bytes, as in Scenery.mesh: position (3 floats: right, up, ahead, in the
game's units from the middle of the propeller's axis), its place in the picture (2 x 16 bits), and four bytes.
The fourth is 129 for a surface in the picture, and then the others are which way it faces, from -1 to 1; or
1 to 127 for how solid it is, and then they are its colour.

The model has its wheels up, so the wheels and legs are made here.
"""

import math, os, struct, sys
import bpy
import numpy as np

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
sys.dont_write_bytecode = True
import spitfire_model as sp

OUT = os.path.join(here, "..", "Sources", "AviatorApp", "Resources")
UNITS = sp.GAME_UNITS_PER_METRE
SIZE = (1184, 1024)
DOTS = 64                                   # of the picture to a metre
GAP = 8
KIND = 129

# Where each of the model's four pictures goes: its name, the part of the aircraft kept (in metres), where that
# starts in the picture, and whether it is turned on its side.
SHEETS = {
    "top": ("spitfire_top.png", sp.TOP_BOUNDS, (-5.72, 5.72, -4.75, 4.05), (GAP, GAP), False),
    "bottom": ("spitfire_bottom.png", sp.BOT_BOUNDS, (-5.72, 5.72, -4.50, 2.05), (GAP, 584), False),
    "port": ("spitfire_side_port.png", sp.SIDE_BOUNDS, (-4.75, 4.05, -0.90, 2.20), (758, GAP), True),
    "starboard": ("spitfire_side_starboard.png", sp.SIDE_BOUNDS, (-4.75, 4.05, -0.90, 2.20), (970, GAP), True),
}
#: Where the plain colours go, a square of 16 dots each
PLAIN = (756, 600)
WHEEL, HUB, LEG = "wheel", "hub", "leg"
EXTRA = {WHEEL: (0.022, 0.022, 0.025), HUB: (0.40, 0.42, 0.44), LEG: (0.33, 0.35, 0.37)}


def shown(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(np.maximum(c, 1e-6), 1 / 2.4) - 0.055)


def sheet_size(kept, turned):
    w, h = (int(round((kept[i + 1] - kept[i]) * DOTS)) for i in (0, 2))
    return (h, w) if turned else (w, h)


def paint(plain):
    """The one picture, first row at the top, as shown."""
    out = np.full((SIZE[1], SIZE[0], 3), 0.35, np.float32)
    for name, bounds, kept, (x, y), turned in SHEETS.values():
        image = bpy.data.images.get(name) or bpy.data.images.load(os.path.join(here, "spitfire_textures", name))
        w, h = image.size
        px = np.empty(w * h * 4, np.float32); image.pixels.foreach_get(px)
        px = px.reshape(h, w, 4)[..., :3]                                    # first row at the bottom
        m = GAP - 2                                                          # some to spare all round
        nw, nh = (int(round((kept[i + 1] - kept[i]) * DOTS)) + 2 * m for i in (0, 2))
        total = np.zeros((nh, nw, 3), np.float32)
        for a in (0.125, 0.375, 0.625, 0.875):
            for b in (0.125, 0.375, 0.625, 0.875):
                u = kept[0] + (np.arange(nw) - m + a) / DOTS; v = kept[2] + (np.arange(nh) - m + b) / DOTS
                i = np.clip(((u - bounds[0]) / (bounds[1] - bounds[0]) * w).astype(int), 0, w - 1)
                j = np.clip(((v - bounds[2]) / (bounds[3] - bounds[2]) * h).astype(int), 0, h - 1)
                total += px[j[:, None], i[None, :]]
        part = (total / 16)
        part = part.transpose(1, 0, 2) if turned else part[::-1]
        assert y - m + part.shape[0] <= SIZE[1] and x - m + part.shape[1] <= SIZE[0], name
        out[y - m: y - m + part.shape[0], x - m: x - m + part.shape[1]] = part
    for c, (x, y) in plain.values():
        out[y: y + 16, x: x + 16] = shown(np.array(c, np.float32))
    return out


def place(sheet, a, b):
    """Where a point of one of the model's pictures is in the one picture, from 0 to 1 and down from the top."""
    _, _, kept, (x, y), turned = SHEETS[sheet]
    u, v = (a - kept[0]) * DOTS, (b - kept[2]) * DOTS
    w, h = sheet_size(kept, turned)
    return ((x + v) / SIZE[0], (y + u) / SIZE[1]) if turned else ((x + u) / SIZE[0], (y + h - v) / SIZE[1])


class Part:
    def __init__(self): self.v, self.i = [], []

    def add(self, points, normals, places, corners, kind=KIND, colour=None):
        """Points and normals in the model's own axes, in metres."""
        n = len(points)
        a = np.zeros(n, np.dtype([("p", "<f4", 3), ("uv", "<u2", 2), ("c", "u1", 4)]))
        a["p"] = np.round(np.asarray(points, np.float64)[:, (0, 2, 1)] * UNITS * 256) / 256
        if colour is None:
            a["uv"] = np.clip(np.asarray(places) * 65535 + 0.5, 0, 65535)
            a["c"][:, :3] = np.clip(np.round(np.asarray(normals)[:, (0, 2, 1)] * 127 + 128), 1, 255)
        else:
            a["c"][:, :3] = np.clip(np.asarray(colour) * 255 + 0.5, 0, 255)
        a["c"][:, 3] = kind
        self.i.append(np.asarray(corners, np.int64).ravel() + sum(len(x) for x in self.v)); self.v.append(a)

    def finished(self):
        v, i = np.concatenate(self.v), np.concatenate(self.i)
        one, back = np.unique(v, return_inverse=True)
        return one, back.ravel()[i]


def mesh_of(ob, graph):
    """An object's corners as they are drawn: points, which way each faces, triangles, and each triangle's paint."""
    e = ob.evaluated_get(graph); me = e.to_mesh(); me.calc_loop_triangles()
    turn = np.array(ob.matrix_world)
    co = np.empty(len(me.vertices) * 3, np.float32); me.vertices.foreach_get("co", co)
    at = np.empty(len(me.loops), np.int32); me.loops.foreach_get("vertex_index", at)
    no = np.empty(len(me.loops) * 3, np.float32); me.corner_normals.foreach_get("vector", no)
    tri = np.empty(len(me.loop_triangles) * 3, np.int32); me.loop_triangles.foreach_get("loops", tri)
    p = co.reshape(-1, 3)[at] @ turn[:3, :3].T + turn[:3, 3]
    n = no.reshape(-1, 3) @ np.linalg.inv(turn[:3, :3])
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
    return p, n, tri.reshape(-1, 3), me.materials[0].name


def export():
    scene = bpy.context.scene
    root = bpy.data.objects["Spitfire_Root"]
    root.rotation_euler = (0, 0, 0)
    bpy.context.view_layer.update()
    graph = bpy.context.evaluated_depsgraph_get()
    col = bpy.data.collections["Spitfire"]

    plain = dict()
    def colour(name, c):
        k = len(plain)
        return plain.setdefault(name, (tuple(c)[:3], (PLAIN[0] + (k % 16) * 20, PLAIN[1] + k // 16 * 20)))
    def swatch(name, n):
        x, y = plain[name][1]
        return np.tile([(x + 8) / SIZE[0], (y + 8) / SIZE[1]], (n, 1))
    for name, c in EXTRA.items(): colour(name, c)

    airframe, still, glass, disc = Part(), Part(), Part(), Part()
    for ob in col.all_objects:
        if ob.type != "MESH" or ob.name in ("Spitfire_PropBlur", "Spitfire_AerialWire"): continue
        p, n, tri, mat = mesh_of(ob, graph)
        if ob.name == "Spitfire_CanopyGlass":
            glass.add(p, None, None, tri, 30, (0.80, 0.90, 0.95)); continue
        to = still if ob.name in ("Spitfire_PropBlades", "Spitfire_PropTips") else airframe
        # Each triangle takes its paint from one of the pictures, whichever faces it
        corners = tri.ravel(); P, N = p[corners], n[corners]
        face = N.reshape(-1, 3, 3).mean(1)
        if mat in ("Spitfire_Wing_Camo", "Spitfire_Fuselage_Camo", "Spitfire_Fillet_Camo"):
            mid = P.reshape(-1, 3, 3).mean(1)
            if mat == "Spitfire_Wing_Camo": pick = np.where(face[:, 2] > -0.01, "top", "bottom")
            elif mat == "Spitfire_Fillet_Camo": pick = np.full(len(face), "top")
            else:
                pick = np.where(mid[:, 0] < 0, "port", "starboard").astype(object)
                pick[(face[:, 2] > 0.585) & (mid[:, 1] > -2.55)] = "top"
            for sheet in SHEETS:
                these = np.repeat(pick == sheet, 3)
                if not these.any(): continue
                q = P[these]
                a, b = (q[:, 0], q[:, 1]) if sheet in ("top", "bottom") else (q[:, 1], q[:, 2])
                to.add(q, N[these], np.stack(place(sheet, a, b), 1), np.arange(len(q)))
        else:
            b = next(x for x in bpy.data.materials[mat].node_tree.nodes if x.type == "BSDF_PRINCIPLED")
            c = np.array(b.inputs["Base Color"].default_value[:3])
            # Bare metal shows what is round it, so it is lighter here than its paint
            c = c * (1 + b.inputs["Metallic"].default_value) if mat != "Spitfire_RadiatorCore" else c * 0.5
            colour(mat, c)
            to.add(P, N, swatch(mat, len(P)), np.arange(len(P)))

    # The disc: dark, with the tips' yellow round the edge
    rings = [(0.33, 0.05, (0.10, 0.10, 0.10)), (0.60, 0.13, (0.10, 0.10, 0.10)), (1.46, 0.17, (0.12, 0.12, 0.12)),
             (1.50, 0.24, (0.80, 0.64, 0.14)), (1.63, 0.24, (0.80, 0.64, 0.14)), (1.68, 0.01, (0.80, 0.64, 0.14))]
    around = 64
    base = 0
    pts, cols, kinds = [], [], []
    for r, solid, c in rings:
        for k in range(around):
            a = 2 * math.pi * k / around
            pts.append((r * math.cos(a), 4.10, r * math.sin(a))); cols.append(c); kinds.append(max(1, round(solid * 127)))
    faces = [(i * around + k, i * around + (k + 1) % around, (i + 1) * around + k) for i in range(len(rings) - 1) for k in range(around)]
    faces += [(i * around + (k + 1) % around, (i + 1) * around + (k + 1) % around, (i + 1) * around + k) for i in range(len(rings) - 1) for k in range(around)]
    disc.add(pts, None, None, faces, np.array(kinds, np.uint8), np.array(cols))

    # The wheels and legs, down, about the hinge
    def leg(side):
        part = Part()
        def tube(a, b, ra, rb, name, n=14, ends=False):
            a, b = np.array(a, float), np.array(b, float)
            along = (b - a) / np.linalg.norm(b - a)
            u = np.cross(along, (0.0, 1.0, 0.0) if abs(along[1]) < 0.8 else (0.0, 0.0, 1.0)); u /= np.linalg.norm(u); v = np.cross(along, u)
            ring = [math.cos(2 * math.pi * k / n) * u + math.sin(2 * math.pi * k / n) * v for k in range(n)]
            p = [a + r * ra for r in ring] + [b + r * rb for r in ring]
            part.add(p, ring + ring, swatch(name, 2 * n), [(k, (k + 1) % n, n + k) for k in range(n)] + [((k + 1) % n, n + (k + 1) % n, n + k) for k in range(n)])
            if ends:
                for c, w, r in ((a, -along, ra), (b, along, rb)):
                    part.add([c] + [c + q * r for q in ring], [w] * (n + 1), swatch(name, n + 1), [(0, 1 + k, 1 + (k + 1) % n) for k in range(n)])
        foot = (side * 0.24, 0.20, -0.95)
        tube((0, 0, 0.05), foot, 0.062, 0.050, LEG)
        out = np.array((side, 0.0, 0.0))
        c = np.array(foot) + out * 0.10
        # The tyre is round at its shoulders
        shape = [(-0.085, 0.20), (-0.075, 0.262), (-0.03, 0.284), (0.03, 0.284), (0.075, 0.262), (0.085, 0.20)]
        for (x0, r0), (x1, r1) in zip(shape, shape[1:]): tube(c + out * x0, c + out * x1, r0, r1, WHEEL, 28)
        tube(c - out * 0.080, c + out * 0.080, 0.205, 0.205, HUB, 28, True)
        # The door, on the leg's outer side
        k = np.array(((0.06, 0.03, -0.08), (0.27, 0.22, -0.80))) * (side, 1, 1)
        q = []
        for (x, y, z), w in ((k[0], 0.17), (k[1], 0.13)):
            for t in (-1, 1): q.append((x + side * 0.03, y + t * w, z))
        for facing, name in ((side, "Spitfire_Sky"), (-side, "Spitfire_Sky")):
            part.add([(x + facing * 0.012, y, z) for x, y, z in q], [(facing * 0.96, 0, 0.28 * facing * side)] * 4, swatch(name, 4), [(0, 1, 2), (1, 3, 2)])
        return part

    # Its outline from above, in strips that never lie over one another, so that its shadow is even
    outline = Part()
    p = np.concatenate([mesh_of(bpy.data.objects[n], graph)[0] for n in ("Spitfire_Fuselage", "Spitfire_Spinner")])
    def strips(rows, along_x):
        pts = [((m, e) if along_x else (e, m)) + (0.0,) for m, lo, hi in rows for e in (lo, hi)]
        t = [c for k in range(0, len(pts) - 2, 2) for c in ((k, k + 1, k + 2), (k + 1, k + 3, k + 2))]
        outline.add(pts, None, None, t, 60, (0.02, 0.05, 0.02))
    widths = body_widths(p); rows = []
    for y in np.linspace(-4.62, 4.68, 48):
        w = float(max(np.interp(y, *widths, left=0.05), 0.05))
        rows.append((float(y), -w, w))
    strips(rows, False)
    wide = max(r[2] for r in rows)
    for side in (-1, 1):
        rows = []
        for x in wide + (sp.WING_SPAN_HALF - 0.01 - wide) * np.sin(np.linspace(0, math.pi / 2, 26)):
            le, te, _ = sp.wing_planform(x); rows.append((side * float(x), te, le))
        strips(rows, True)
        rows = []
        for x in 0.22 + (1.67 - 0.22) * np.sin(np.linspace(0, math.pi / 2, 14)):
            le, te, _ = sp.tailplane_planform(x); rows.append((side * float(x), te, le))
        strips(rows, True)

    parts = [x.finished() for x in (outline, airframe, leg(-1), leg(1), still, disc, glass)]
    os.makedirs(OUT, exist_ok=True)
    head = b"AVP1" + struct.pack("<2I", sum(len(v) for v, _ in parts), len(parts)) + struct.pack("<%dI" % len(parts), *(len(i) for _, i in parts))
    verts, faces, base = b"", b"", 0
    for v, i in parts:
        verts += v.tobytes(); faces += (i + base).astype("<u4").tobytes(); base += len(v)
    path = os.path.normpath(os.path.join(OUT, "Spitfire.mesh"))
    with open(path, "wb") as f: f.write(head + verts + faces)
    print("wrote", path, os.path.getsize(path), "bytes,", base, "vertices,", [len(i) // 3 for _, i in parts], "triangles")

    px = np.ones((SIZE[1], SIZE[0], 4), np.float32); px[..., :3] = paint(plain)[::-1]
    out = bpy.data.images.new("out", SIZE[0], SIZE[1], alpha=False)
    out.pixels.foreach_set(px.ravel()); out.file_format = "JPEG"
    path = os.path.normpath(os.path.join(OUT, "Spitfire.jpg"))
    out.save(filepath=path, quality=88)
    print("wrote", path, os.path.getsize(path), "bytes")


def body_widths(p):
    """How far the fuselage goes to each side, along its length, from the rings of points it is made of."""
    at = np.round(p[:, 1] / 0.05).astype(int)
    rings = [(k * 0.05, np.abs(p[at == k][:, 0]).max()) for k in np.unique(at)]
    # A few points by themselves are not a whole ring, and are narrower than what is either side
    kept = [r for i, r in enumerate(rings) if r[1] >= 0.8 * min(max([w for _, w in rings[:i + 1]]), max([w for _, w in rings[i:]]))]
    return [y for y, _ in kept], [w for _, w in kept]


if __name__ == "__main__":
    export()
