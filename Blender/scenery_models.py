"""Aviator's Hi-Res scenery: the town of Acornsville and the suspension bridge.

Run in Blender (Scripting tab, or exec from a session). One Blender unit is one of the game's
units, and four of those are a foot. X is east, Y is north (the game's z) and Z is up. The BBC's
outlines are kept: every footprint and height below that has a # BBC beside it is the original's.
export_scenery.py works out the light and turns the result into the game's files.
"""

import bpy, math, random
from mathutils import Vector, noise
from mathutils.geometry import normal as face_normal

TAU = math.tau
TOWN, BRIDGE = (1580, 1150), (19960, 34438)


# --- Materials --------------------------------------------------------------------------

def nodes(name, rough=0.8, metal=0.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out, b = nt.nodes.new("ShaderNodeOutputMaterial"), nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(b.outputs[0], out.inputs[0])
    b.inputs["Roughness"].default_value, b.inputs["Metallic"].default_value = rough, metal
    b.inputs["Specular IOR Level"].default_value = 0.15
    return m, nt, b


def plain(name, colour, rough=0.8, vary=0.12, size=0.03, metal=0.0, streak=1.0):
    """One colour, a little lighter and darker from place to place."""
    m, nt, b = nodes(name, rough, metal)
    n = nt.nodes.new("ShaderNodeTexNoise")
    n.inputs["Scale"].default_value, n.inputs["Detail"].default_value = size, 5
    co, mp = nt.nodes.new("ShaderNodeTexCoord"), nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (1, 1, streak)
    nt.links.new(co.outputs["Object"], mp.inputs[0]); nt.links.new(mp.outputs[0], n.inputs["Vector"])
    r = nt.nodes.new("ShaderNodeValToRGB")
    r.color_ramp.elements[0].position, r.color_ramp.elements[1].position = 0.3, 0.7
    r.color_ramp.elements[0].color = (*(c * (1 - vary) for c in colour), 1)
    r.color_ramp.elements[1].color = (*(min(1, c * (1 + vary)) for c in colour), 1)
    nt.links.new(n.outputs[0], r.inputs[0]); nt.links.new(r.outputs[0], b.inputs["Base Color"])
    m.diffuse_color = (*colour, 1)
    return m


def coursed(name, one, two, joint, width, height, gap, rough=0.85, vary=0.25, offset=0.5):
    """Bricks, tiles, slabs or blocks, laid along the face's own flat map."""
    m, nt, b = nodes(name, rough)
    uv = nt.nodes.new("ShaderNodeUVMap"); uv.uv_map = "flat"
    t = nt.nodes.new("ShaderNodeTexBrick")
    t.offset = offset
    for k, v in (("Color1", (*one, 1)), ("Color2", (*two, 1)), ("Mortar", (*joint, 1)), ("Scale", 1.0), ("Mortar Size", gap),
                 ("Mortar Smooth", 0.3), ("Bias", 0.0), ("Brick Width", width), ("Row Height", height)):
        t.inputs[k].default_value = v
    nt.links.new(uv.outputs[0], t.inputs["Vector"])
    co, n = nt.nodes.new("ShaderNodeTexCoord"), nt.nodes.new("ShaderNodeTexNoise")
    n.inputs["Scale"].default_value, n.inputs["Detail"].default_value = 0.022, 6
    nt.links.new(co.outputs["Object"], n.inputs["Vector"])
    r = nt.nodes.new("ShaderNodeMapRange")
    for k, v in (("From Min", 0.3), ("From Max", 0.7), ("To Min", 1 - vary), ("To Max", 1 + vary)):
        r.inputs[k].default_value = v
    s = nt.nodes.new("ShaderNodeVectorMath"); s.operation = "SCALE"
    nt.links.new(n.outputs[0], r.inputs[0]); nt.links.new(t.outputs["Color"], s.inputs[0])
    nt.links.new(r.outputs[0], s.inputs["Scale"]); nt.links.new(s.outputs[0], b.inputs["Base Color"])
    m.diffuse_color = (*one, 1)
    return m


def glass(name="glass"):
    """Dark panes with the sky in the upper part of some of them."""
    m, nt, b = nodes(name, 0.25)
    co, n = nt.nodes.new("ShaderNodeTexCoord"), nt.nodes.new("ShaderNodeTexNoise")
    n.inputs["Scale"].default_value, n.inputs["Detail"].default_value = 0.045, 1
    r = nt.nodes.new("ShaderNodeValToRGB")
    r.color_ramp.elements[0].position, r.color_ramp.elements[0].color = 0.40, (0.030, 0.040, 0.050, 1)
    r.color_ramp.elements[1].position, r.color_ramp.elements[1].color = 0.66, (0.20, 0.29, 0.37, 1)
    nt.links.new(co.outputs["Object"], n.inputs["Vector"]); nt.links.new(n.outputs[0], r.inputs[0])
    nt.links.new(r.outputs[0], b.inputs["Base Color"])
    m.diffuse_color = (0.08, 0.11, 0.14, 1)
    return m


def materials():
    return {m.name: m for m in (
        coursed("stone", (0.56, 0.47, 0.33), (0.47, 0.39, 0.27), (0.30, 0.25, 0.18), 24, 11, 0.55, vary=0.14),
        coursed("rustic", (0.42, 0.36, 0.26), (0.36, 0.30, 0.22), (0.17, 0.14, 0.10), 30, 13, 1.3, vary=0.15),
        coursed("rubble", (0.40, 0.35, 0.27), (0.27, 0.24, 0.19), (0.18, 0.16, 0.13), 10, 5, 0.7, vary=0.25),
        coursed("masonry", (0.40, 0.37, 0.31), (0.32, 0.295, 0.25), (0.23, 0.21, 0.18), 13, 6, 0.45, vary=0.25),
        coursed("brick", (0.34, 0.105, 0.055), (0.24, 0.070, 0.042), (0.30, 0.23, 0.17), 7, 2.5, 0.32),
        coursed("brick_plum", (0.25, 0.085, 0.060), (0.17, 0.055, 0.045), (0.24, 0.19, 0.15), 7, 2.5, 0.32),
        coursed("tile", (0.36, 0.115, 0.050), (0.25, 0.075, 0.036), (0.090, 0.030, 0.018), 5, 4.6, 0.55, vary=0.30),
        coursed("slate", (0.115, 0.130, 0.160), (0.080, 0.092, 0.115), (0.028, 0.032, 0.040), 7, 5.5, 0.5, rough=0.6, vary=0.25),
        coursed("slabs", (0.42, 0.39, 0.34), (0.35, 0.33, 0.29), (0.20, 0.19, 0.16), 13, 9, 0.45, vary=0.15),
        plain("plaster", (0.74, 0.67, 0.52), vary=0.10, size=0.02), plain("whitewash", (0.80, 0.78, 0.71), vary=0.08, size=0.02),
        plain("trim", (0.66, 0.59, 0.45), vary=0.10), plain("timber", (0.035, 0.022, 0.014), vary=0.3, size=0.1),
        plain("copper", (0.17, 0.40, 0.32), 0.55, 0.30, 0.05, streak=0.25), plain("paint", (0.80, 0.79, 0.74), 0.5, 0.03),
        plain("asphalt", (0.085, 0.088, 0.095), vary=0.22, size=0.012), plain("line", (0.72, 0.68, 0.52), vary=0.2, size=0.1),
        plain("lawn", (0.105, 0.205, 0.040), vary=0.25, size=0.02), plain("hedge", (0.040, 0.095, 0.022), vary=0.45, size=0.12),
        plain("soil", (0.13, 0.080, 0.045), vary=0.3, size=0.08), plain("gravel", (0.44, 0.37, 0.26), vary=0.15, size=0.08),
        plain("leaf", (0.062, 0.140, 0.026), vary=0.45, size=0.055), plain("leaf_pale", (0.115, 0.190, 0.036), vary=0.40, size=0.055),
        plain("leaf_dark", (0.028, 0.080, 0.024), vary=0.40, size=0.06), plain("bark", (0.10, 0.070, 0.045), vary=0.3, size=0.1),
        plain("iron", (0.022, 0.026, 0.026), 0.5, 0.1), plain("steel", (0.25, 0.325, 0.345), 0.45, 0.14, 0.03, streak=0.4),
        plain("steel_dark", (0.15, 0.20, 0.215), 0.5, 0.14, 0.03), plain("cable", (0.60, 0.64, 0.68), 0.4, 0.05),
        plain("concrete", (0.46, 0.44, 0.39), vary=0.18, size=0.025, streak=0.3), plain("red", (0.52, 0.018, 0.014), 0.35, 0.05),
        plain("navy", (0.018, 0.035, 0.16), 0.5, 0.05), plain("green", (0.018, 0.090, 0.050), 0.4, 0.05),
        plain("maroon", (0.16, 0.014, 0.022), 0.4, 0.05), plain("black", (0.012, 0.012, 0.013), 0.4, 0.05),
        plain("gold", (0.78, 0.50, 0.12), 0.35, 0.05), plain("flag_red", (0.62, 0.012, 0.022), 0.8, 0.03),
        plain("flag_blue", (0.010, 0.030, 0.24), 0.8, 0.03), plain("canvas", (0.72, 0.68, 0.58), 0.9, 0.05),
        plain("catcher", (0.8, 0.8, 0.8), 1.0, 0.0), glass())}


# --- Shapes -----------------------------------------------------------------------------

class Shape:
    """Faces in the game's world coordinates. Those of one 'patch' stay together in the picture that holds their light."""

    def __init__(self, origin):
        self.o = Vector((*origin, 0))
        self.points, self.faces, self.mats, self.patch, self.fine, self.last = [], [], [], [], [], 0

    def new_patch(self):
        self.last += 1
        return self.last

    def face(self, pts, mat, out=None, patch=None, fine=1.0):
        pts = [Vector(p) for p in pts]
        if out is not None and face_normal(pts[:4] if len(pts) > 3 else pts).dot(Vector(out)) < 0:
            pts.reverse()
        k = len(self.points)
        self.points += [p - self.o for p in pts]
        self.faces.append(tuple(range(k, k + len(pts))))
        self.mats.append(mat)
        self.patch.append(patch or self.new_patch())
        self.fine.append(fine)

    def box(self, x0, x1, y0, y1, z0, z1, mat, top=None, base=False, fine=1.0):
        a = lambda x, y, z: (x, y, z)
        for pts, out, m in (
                ([a(x0, y0, z0), a(x1, y0, z0), a(x1, y0, z1), a(x0, y0, z1)], (0, -1, 0), mat),
                ([a(x0, y1, z0), a(x1, y1, z0), a(x1, y1, z1), a(x0, y1, z1)], (0, 1, 0), mat),
                ([a(x0, y0, z0), a(x0, y1, z0), a(x0, y1, z1), a(x0, y0, z1)], (-1, 0, 0), mat),
                ([a(x1, y0, z0), a(x1, y1, z0), a(x1, y1, z1), a(x1, y0, z1)], (1, 0, 0), mat),
                ([a(x0, y0, z1), a(x1, y0, z1), a(x1, y1, z1), a(x0, y1, z1)], (0, 0, 1), top or mat),
                ([a(x0, y0, z0), a(x1, y0, z0), a(x1, y1, z0), a(x0, y1, z0)], (0, 0, -1), mat)):
            if out[2] >= 0 or base:
                self.face(pts, m, out, fine=fine)

    def beam(self, p, q, w, h, mat, ends=False, side=None):
        """A bar from p to q, w across and h deep."""
        p, q = Vector(p), Vector(q)
        d = (q - p).normalized()
        s = Vector(side) if side else d.cross(Vector((0, 0, 1)))
        if s.length < 1e-4:
            s = Vector((1, 0, 0))
        s.normalize()
        u = s.cross(d).normalized()
        s, u = s * w / 2, u * h / 2
        c = [s + u, -s + u, -s - u, s - u]
        for i in range(4):
            a, b = c[i], c[(i + 1) % 4]
            self.face([p + a, p + b, q + b, q + a], mat, a + b)
        if ends:
            self.face([p + x for x in c], mat, -d)
            self.face([q + x for x in c], mat, d)

    def drum(self, x, y, z0, z1, r0, r1, n, mat, top=None, turn=0.0):
        ring = lambda r, z: [(x + r * math.cos(turn + TAU * i / n), y + r * math.sin(turn + TAU * i / n), z) for i in range(n)]
        a, b = ring(r0, z0), ring(r1, z1)
        for i in range(n):
            j, t = (i + 1) % n, turn + TAU * (i + 0.5) / n
            pts = [a[i], a[j], b[j], b[i]] if r1 > 0 else [a[i], a[j], (x, y, z1)]
            self.face(pts, mat, (math.cos(t), math.sin(t), 0.01))
        if r1 > 0 and top is not False:
            self.face(b, top or mat, (0, 0, 1))

    # Walls run anticlockwise round a building, so that their outside is on the right.
    def wall(self, p, q, z0, z1, mat, holes=(), deep=3.0, trim="trim", fine=1.0):
        """A wall with real openings: each hole is (from, to, bottom, top, kind)."""
        p, q = Vector((*p, 0)), Vector((*q, 0))
        d, long = (q - p).normalized(), (q - p).length
        n = Vector((d.y, -d.x, 0))
        at = lambda u, v, back=0.0: p + d * u + Vector((0, 0, v)) - n * back
        us = sorted({0.0, long, *(round(e, 3) for h in holes for e in h[:2])})
        vs = sorted({z0, z1, *(round(e, 3) for h in holes for e in h[2:4])})
        patch = self.new_patch()
        for v0, v1 in zip(vs, vs[1:]):
            run = None
            for u0, u1 in zip(us, us[1:]):
                inside = any(h[0] - 0.01 < u0 and u1 < h[1] + 0.01 and h[2] - 0.01 < v0 and v1 < h[3] + 0.01 for h in holes)
                if inside:
                    if run: self.face([at(run[0], v0), at(run[1], v0), at(run[1], v1), at(run[0], v1)], mat, n, patch, fine)
                    run = None
                else:
                    run = (run[0], u1) if run else (u0, u1)
            if run: self.face([at(run[0], v0), at(run[1], v0), at(run[1], v1), at(run[0], v1)], mat, n, patch, fine)
        for u0, u1, v0, v1, kind in holes:
            back = {"glass": "glass", "louvre": "timber", "none": None}.get(kind, kind)
            for a, b, out in ((at(u0, v0), at(u0, v1), d), (at(u1, v0), at(u1, v1), -d), (at(u0, v1), at(u1, v1), Vector((0, 0, -1))), (at(u0, v0), at(u1, v0), Vector((0, 0, 1)))):
                self.face([a, b, b - n * deep, a - n * deep], trim, out)
            if not back:
                continue
            self.face([at(u0, v0, deep), at(u1, v0, deep), at(u1, v1, deep), at(u0, v1, deep)], back, n)

            def bar(a, b, c, e, m="paint", out=0.8):
                self.face([at(a, c, deep - out), at(b, c, deep - out), at(b, e, deep - out), at(a, e, deep - out)], m, n)
            w, h = u1 - u0, v1 - v0
            if kind == "glass":
                f = min(1.7, w * 0.10)
                bar(u0, u0 + f, v0, v1); bar(u1 - f, u1, v0, v1); bar(u0, u1, v0, v0 + f); bar(u0, u1, v1 - f, v1)
                across = 2 if w < 24 else 3
                for i in range(1, across): bar(u0 + w * i / across - 0.45, u0 + w * i / across + 0.45, v0 + f, v1 - f, out=0.6)
                bar(u0 + f, u1 - f, v0 + h * 0.5 - 0.8, v0 + h * 0.5 + 0.8, out=1.1)
                if h > 26:
                    for k in (0.25, 0.75): bar(u0 + f, u1 - f, v0 + h * k - 0.4, v0 + h * k + 0.4, out=0.6)
                a, b = at(u0 - 1.5, v0 - 2.2, -2.0), at(u1 + 1.5, v0, 0.4)
                self.box(min(a.x, b.x), max(a.x, b.x), min(a.y, b.y), max(a.y, b.y), v0 - 2.2, v0, trim, base=True)
            elif kind == "louvre":
                for i in range(int(h / 6)):
                    z = v0 + 3 + i * 6
                    self.face([at(u0, z, deep - 0.4), at(u1, z, deep - 0.4), at(u1, z + 4, deep - 2.4), at(u0, z + 4, deep - 2.4)], "slate", n + Vector((0, 0, 0.5)))
        return at, n

    def gable(self, x0, x1, y0, y1, z0, peak, mat, end, along="x", over=5.0, thick=2.5):
        """A pitched roof with its two gable walls."""
        if along == "x":
            P = lambda a, b, z: (a, b, z); a0, a1, b0, b1 = x0, x1, y0, y1
        else:
            P = lambda a, b, z: (b, a, z); a0, a1, b0, b1 = y0, y1, x0, x1
        mid, rise = (b0 + b1) / 2, peak - z0
        drop = over * rise / (mid - b0)
        for a, out in ((a0, -1), (a1, 1)):
            self.face([P(a, b0, z0), P(a, b1, z0), P(a, mid, peak)], end, P(out, 0, 0))
        for b, s in ((b0, -1), (b1, 1)):
            e, ez = b + s * over, z0 - drop
            up = Vector(P(0, s * rise, mid - b0)).normalized() * thick
            A, B, C, D = (Vector(P(a0 - over, e, ez)), Vector(P(a1 + over, e, ez)), Vector(P(a1 + over, mid, peak)), Vector(P(a0 - over, mid, peak)))
            self.face([A + up, B + up, C + up, D + up], mat, up)
            self.face([A, B, C, D], "timber", -up)
            self.face([A, B, B + up, A + up], "paint", P(0, s, -0.2))
            self.face([A, D, D + up, A + up], "paint", P(-1, 0, 0)); self.face([B, C, C + up, B + up], "paint", P(1, 0, 0))
        top = peak + thick * math.hypot(1, rise / (mid - b0)) * 0.98
        self.beam(P(a0 - over, mid, top), P(a1 + over, mid, top), 4, 2.4, mat, True)

    def hip(self, x0, x1, y0, y1, z0, peak, mat, over=0.0):
        x0, x1, y0, y1 = x0 - over, x1 + over, y0 - over, y1 + over
        r, m = (y1 - y0) / 2, (y0 + y1) / 2
        a, b = (x0 + r, m, peak), (x1 - r, m, peak)
        self.face([(x0, y0, z0), (x1, y0, z0), b, a], mat, (0, -1, 1)); self.face([(x0, y1, z0), (x1, y1, z0), b, a], mat, (0, 1, 1))
        self.face([(x0, y0, z0), (x0, y1, z0), a], mat, (-1, 0, 1)); self.face([(x1, y0, z0), (x1, y1, z0), b], mat, (1, 0, 1))
        self.beam(a, b, 4, 3, mat, True)

    def chimney(self, x, y, z0, z1, w=16, d=12, mat="brick", pots=2):
        self.box(x - w / 2, x + w / 2, y - d / 2, y + d / 2, z0, z1, mat)
        self.box(x - w / 2 - 1.5, x + w / 2 + 1.5, y - d / 2 - 1.5, y + d / 2 + 1.5, z1 - 4, z1 - 1, mat, base=True)
        for i in range(pots):
            px = x + (i - (pots - 1) / 2) * w / max(pots, 1) * (1 if w >= d else 0)
            py = y + (i - (pots - 1) / 2) * d / max(pots, 1) * (0 if w >= d else 1)
            self.drum(px, py, z1, z1 + 8, 2.6, 2.1, 6, "tile", "black")

    def text(self, words, x, y, z, size, mat, facing="S"):
        """Lettering centred on a point, readable from the side it faces."""
        c = bpy.data.curves.new("words", "FONT")
        c.body, c.size, c.align_x, c.align_y, c.resolution_u = words, size, "CENTER", "CENTER", 2
        ob = bpy.data.objects.new("words", c)
        me = ob.to_mesh()
        ax, out = {"S": ((1, 0), (0, -1, 0)), "N": ((-1, 0), (0, 1, 0)), "E": ((0, 1), (1, 0, 0)), "W": ((0, -1), (-1, 0, 0))}[facing]
        for f in me.polygons:
            pts = [me.vertices[i].co for i in f.vertices]
            self.face([(x + p.x * ax[0], y + p.x * ax[1], z + p.y) for p in pts], mat, out)
        ob.to_mesh_clear(); bpy.data.objects.remove(ob); bpy.data.curves.remove(c)

    def mesh(self, name, scene, smooth=False):
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(p) for p in self.points], [], self.faces)
        names = sorted(set(self.mats))
        for n in names: me.materials.append(bpy.data.materials[n])
        flat = me.uv_layers.new(name="flat")
        for i, poly in enumerate(me.polygons):
            poly.material_index, poly.use_smooth = names.index(self.mats[i]), smooth
            n = poly.normal
            if abs(n.z) > 0.96: u, v = Vector((1, 0, 0)), Vector((0, 1, 0))
            else:
                u = Vector((-n.y, n.x, 0)).normalized(); v = n.cross(u)
            for l in poly.loop_indices:
                p = me.vertices[me.loops[l].vertex_index].co
                flat.data[l].uv = (p.dot(u), p.dot(v))
        me["patch"], me["fine"] = self.patch, self.fine
        ob = bpy.data.objects.new(name, me)
        scene.collection.objects.link(ob)
        return ob


class Greenery:
    """Trees and bushes: smooth lumpy crowns on trunks."""

    def __init__(self, origin, seed):
        self.o, self.rnd = Vector((*origin, 0)), random.Random(seed)
        self.points, self.faces, self.mats, self.facing = [], [], [], {}

    def leaves(self, c, r, tall, mat, size=5.2, thick=1.0):
        """Sprays of leaves over a crown, lit as if they were part of its round surface."""
        for i in range(int(thick * 0.42 * TAU * 2 * r * r * (0.5 + tall / 2) / size ** 2)):
            z = self.rnd.uniform(-0.75, 1)
            a, w = self.rnd.uniform(0, TAU), math.sqrt(1 - z * z)
            n = Vector((w * math.cos(a), w * math.sin(a), z))
            lump = self.rnd.uniform(0.93, 1.10) + 0.22 * noise.noise(n * 2.6 + Vector((c[0], c[1], 0)) * 0.13)
            p = Vector(c) - self.o + Vector((n.x * r, n.y * r, n.z * r * tall)) * lump
            t = Vector((self.rnd.gauss(0, 1), self.rnd.gauss(0, 1), self.rnd.gauss(0, 0.6))).normalized()
            s = t.cross(n + Vector((self.rnd.gauss(0, 0.5), self.rnd.gauss(0, 0.5), self.rnd.gauss(0, 0.5)))).normalized()
            k, long, wide = len(self.points), size * self.rnd.uniform(0.7, 1.25), size * self.rnd.uniform(0.35, 0.6)
            self.points += [p - t * long, p + s * wide, p + t * long, p - s * wide]
            shade = (Vector((n.x, n.y, n.z / tall)) + Vector([self.rnd.gauss(0, 0.28) for _ in range(3)])).normalized()
            self.facing[len(self.faces)] = shade
            self.faces.append((k, k + 1, k + 2, k + 3) if t.cross(s).dot(shade) < 0 else (k + 3, k + 2, k + 1, k)); self.mats.append(mat)

    def ball(self, c, r, tall, mat, detail=3, rough=0.30, leafy=1.0):
        if leafy:
            self.leaves(c, r, tall, mat, thick=leafy, size=max(2.6, min(5.2, r * 0.16)))
            r, detail = r * 0.93, detail - 1
        import bmesh
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=detail, radius=1)
        k, shift = len(self.points), Vector((self.rnd.random() * 90, self.rnd.random() * 90, 0))
        for v in bm.verts:
            d = v.co.normalized()
            lump = 1 + rough * noise.noise(d * 2.1 + shift) + rough * 0.75 * noise.noise(d * 5.2 + shift) + rough * 0.45 * noise.noise(d * 11 + shift)
            self.points.append(Vector(c) - self.o + Vector((d.x * r, d.y * r, d.z * r * tall)) * lump)
        self.faces += [tuple(k + v.index for v in f.verts) for f in bm.faces]
        self.mats += [mat] * len(bm.faces)
        bm.free()

    def trunk(self, x, y, h, r, mat="bark"):
        k, n = len(self.points), 7
        for z, s in ((-2, 1.5), (h * 0.2, 1), (h, 0.6)):
            self.points += [Vector((x + r * s * math.cos(TAU * i / n), y + r * s * math.sin(TAU * i / n), z)) - self.o for i in range(n)]
        for j in range(2):
            for i in range(n):
                a, b = k + j * n + i, k + j * n + (i + 1) % n
                self.faces.append((a, b, b + n, a + n)); self.mats.append(mat)

    def oak(self, x, y, h, mat="leaf"):
        r = h * 0.36
        self.trunk(x, y, h * 0.55, h * 0.035)
        self.ball((x, y, h * 0.66), r, 0.86, mat, 4, leafy=0.8)
        for i in range(5):
            a = TAU * (i + self.rnd.random() * 0.6) / 5
            s = r * self.rnd.uniform(0.50, 0.68)
            self.ball((x + math.cos(a) * r * 0.68, y + math.sin(a) * r * 0.68, h * self.rnd.uniform(0.46, 0.70)), s, 0.85, mat, 3)

    def poplar(self, x, y, h, mat="leaf_dark"):
        self.trunk(x, y, h * 0.3, h * 0.022)
        self.ball((x, y, h * 0.55), h * 0.12, 3.8, mat, 4, 0.24, leafy=0.7)

    def bush(self, x, y, r, mat="hedge"):
        self.ball((x, y, r * 0.55), r, 0.85, mat, 2, 0.3)

    def mesh(self, name, scene):
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(p) for p in self.points], [], self.faces)
        names = sorted(set(self.mats))
        for n in names: me.materials.append(bpy.data.materials[n])
        me.uv_layers.new(name="flat")
        for i, poly in enumerate(me.polygons):
            poly.material_index, poly.use_smooth = names.index(self.mats[i]), True
        bent = [tuple(self.facing.get(poly.index, (0, 0, 0))) for poly in me.polygons for _ in poly.loop_indices]
        me.normals_split_custom_set(bent)                              # Nought keeps a face's own
        ob = bpy.data.objects.new(name, me)
        scene.collection.objects.link(ob)
        return ob


def row(long, count, w, z0, z1, kind="glass", start=0.0):
    """Evenly spaced openings along a wall."""
    step = long / count
    return [(start + step * (i + 0.5) - w / 2, start + step * (i + 0.5) + w / 2, z0, z1, kind) for i in range(count)]


# --- Acornsville ------------------------------------------------------------------------

def town_hall(s, d):
    x0, x1, y0, y1, h = 1088, 1728, 832, 960, 256        # BBC
    base, cornice = 34, 240
    ends = {"S": ((x0, y0), (x1, y0)), "E": ((x1, y0), (x1, y1)), "N": ((x1, y1), (x0, y1)), "W": ((x0, y1), (x0, y0))}
    for side, (p, q) in ends.items():
        long, n = (640, 16) if side in "SN" else (128, 3)
        doors = [(long / 2 - 11, long / 2 + 11, 0, base, "green")] if side in "SN" else []
        s.wall(p, q, 0, base, "rustic", doors + [w for w in row(long, n, 11, 10, 26) if abs((w[0] + w[1]) / 2 - long / 2) > 70 or side in "EW"])
        s.wall(p, q, base, cornice, "stone", row(long, n, 18, 50, 88) + row(long, n, 19, 112, 166) + row(long, n, 17, 190, 220))
        # Heads over the tall windows
        a, b = Vector((*p, 0)), Vector((*q, 0)); t = (b - a).normalized(); o = Vector((t.y, -t.x, 0))
        for w in row(long, n, 25, 0, 0):
            m = a + t * (w[0] + w[1]) / 2 + o * 1.8
            s.beam(m - t * 12.5 + Vector((0, 0, 170)), m + t * 12.5 + Vector((0, 0, 170)), 3.6, 3, "trim", True)
        for i in range(n + 1):
            m = a + t * (long * i / n) + o * 0.9
            s.beam(m + Vector((0, 0, base)), m + Vector((0, 0, cornice - 8)), 7, 1.8, "trim", side=t)
    s.box(x0 - 3, x1 + 3, y0 - 3, y1 + 3, base - 3, base + 1, "trim", base=True)
    s.box(x0 - 2, x1 + 2, y0 - 2, y1 + 2, 98, 102, "trim", base=True)
    s.box(x0 - 3, x1 + 3, y0 - 3, y1 + 3, cornice - 8, cornice, "trim", base=True)
    s.box(x0 - 8, x1 + 8, y0 - 8, y1 + 8, cornice, cornice + 6, "trim", base=True)
    # A balustrade round the roof, to the BBC's 256
    for (p, q) in ends.values():
        p, q = Vector((*p, 0)), Vector((*q, 0)); t = (q - p).normalized(); long = (q - p).length
        s.beam(p + Vector((0, 0, h - 1.5)), q + Vector((0, 0, h - 1.5)), 5, 3, "trim", True)
        k = int(long / 40)
        for i in range(k + 1):
            m = p + t * (long * i / k)
            s.box(m.x - 4, m.x + 4, m.y - 4, m.y + 4, cornice + 6, h + 3, "trim")
        k = int(long / 6)
        for i in range(k):
            m = p + t * (long * (i + 0.5) / k)
            d.box(m.x - 1.1, m.x + 1.1, m.y - 1.1, m.y + 1.1, cornice + 6, h - 3, "trim")
    s.hip(x0, x1, y0, y1, cornice + 6, h + 52, "slate", -5)
    for x in (1200, 1300, 1516, 1616):
        s.chimney(x, 896, h + 30, h + 78, 26, 14, "stone", 4)
    # Porticoes to the High Street and to the gardens
    for y, o in ((y1, 1), (y0, -1)):
        cx, front = (x0 + x1) / 2, y + o * 26
        lo, hi = sorted((y, front))
        for i in range(3):
            a, b = sorted((y, front + o * (12 - i * 4)))
            s.box(cx - 92 + i * 3, cx + 92 - i * 3, a, b, 0, 4 + i * 4, "trim")
        for i in range(6):
            x = cx - 75 + i * 30
            s.box(x - 7, x + 7, front - 7 - o * 7, front + 7 - o * 7, 12, 17, "trim")
            s.drum(x, front - o * 7, 17, 182, 5.8, 4.9, 12, "trim", False)
            s.box(x - 7, x + 7, front - 7 - o * 7, front + 7 - o * 7, 182, 188, "trim", base=True)
        s.box(cx - 86, cx + 86, lo - (2 if o < 0 else 0), hi + (2 if o > 0 else 0), 188, 206, "stone", base=True)
        s.box(cx - 90, cx + 90, lo - (6 if o < 0 else 0), hi + (6 if o > 0 else 0), 206, 210, "trim", base=True)
        s.gable(cx - 88, cx + 88, lo, hi, 210, 246, "slate", "trim", "y", 3)
        d.text("TOWN HALL", cx, front + o * 2.4, 197, 14, "black", "N" if o > 0 else "S")
    # The flag
    fx, fy, fz = 1408, 896, 372
    d.drum(fx, fy, h + 48, fz + 38, 1.7, 1.0, 8, "paint"); d.drum(fx, fy, fz + 38, fz + 42, 2.4, 1.2, 8, "gold")
    flag(d, fx + 2, fy, fz, 68, 34)


def clip(poly, w, h):
    for axis, limit, sign in ((0, 0, 1), (0, w, -1), (1, 0, 1), (1, h, -1)):
        out = []
        for a, b in zip(poly, poly[1:] + poly[:1]):
            ia, ib = (a[axis] - limit) * sign >= 0, (b[axis] - limit) * sign >= 0
            if ia: out.append(a)
            if ia != ib:
                t = (limit - a[axis]) / (b[axis] - a[axis])
                out.append((a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])))
        poly = out
    return poly


def flag(d, x, y, z, w, h):
    """The Union Flag, the same on both sides."""
    long = math.hypot(w, h)
    def stripe(sign, half, shift):
        dx, dy = w / long, sign * h / long
        nx, ny = -dy, dx
        c = (w / 2 + nx * shift, h / 2 + ny * shift)
        return clip([(c[0] + dx * k * w + nx * e, c[1] + dy * k * w + ny * e) for k, e in ((-1, -half), (1, -half), (1, half), (-1, half))], w, h)
    layers = [([(0, 0), (w, 0), (w, h), (0, h)], "flag_blue")]
    layers += [(stripe(s, h * 0.10, 0), "paint") for s in (1, -1)] + [(stripe(s, h * 0.034, h * 0.034 * s), "flag_red") for s in (1, -1)]
    layers += [([(a, b), (c, b), (c, e), (a, e)], m) for a, b, c, e, m in (
        (0, h / 3, w, h * 2 / 3, "paint"), (w / 2 - h / 6, 0, w / 2 + h / 6, h, "paint"),
        (0, h * 0.4, w, h * 0.6, "flag_red"), (w / 2 - h / 10, 0, w / 2 + h / 10, h, "flag_red"))]
    wave = lambda u: 3.0 * math.sin(u / w * 5.2) * (u / w) ** 0.5
    for i, (poly, mat) in enumerate(layers):
        for k in range(12):
            part = clip([(a - w * k / 12, b) for a, b in poly], w / 12, h)
            part = [(a + w * k / 12, b) for a, b in part]
            if len(part) > 2:
                for o in (1, -1):
                    d.face([(x + a, y + wave(a) + o * (0.25 + i * 0.12), z + b) for a, b in part], mat, (0, o, 0))


def clock(d, x, y, z, r, facing):
    ax, out = {"S": ((1, 0), (0, -1)), "N": ((-1, 0), (0, 1)), "E": ((0, 1), (1, 0)), "W": ((0, -1), (-1, 0))}[facing]
    P = lambda a, b, o: (x + a * ax[0] + out[0] * o, y + a * ax[1] + out[1] * o, z + b)
    n = (*out, 0)
    def disc(r0, o, mat):
        d.face([P(r0 * math.cos(TAU * i / 32), r0 * math.sin(TAU * i / 32), o) for i in range(32)], mat, n)
    def hand(turn, a, b, w, o, mat):
        s, c = math.sin(turn), math.cos(turn)
        d.face([P(s * k + c * e, c * k - s * e, o) for k, e in ((a, -w), (a, w), (b, w * 0.7), (b, -w * 0.7))], mat, n)
    disc(r + 3, 0.6, "gold"); disc(r + 1.4, 0.9, "black"); disc(r, 1.2, "paint")
    for i in range(12): hand(TAU * i / 12, r * 0.76, r * 0.95, 1.5 if i % 3 == 0 else 0.9, 1.5, "black")
    hand(TAU * (2 + 50 / 60) / 12, -4, r * 0.55, 1.7, 1.9, "black")      # Ten to three
    hand(TAU * 50 / 60, -5, r * 0.84, 1.2, 2.2, "black")


def church(s, d):
    x0, x1, y0, y1, h, ym = 1248, 1376, 1152, 1408, 512, 1280        # BBC: the clock tower's outline and height
    ends = {"S": ((x0, y0), (x1, y0)), "E": ((x1, y0), (x1, ym)), "N": ((x1, ym), (x0, ym)), "W": ((x0, ym), (x0, y0))}
    for side, (p, q) in ends.items():
        door = [(44, 84, 0, 62, "timber")] if side == "S" else []
        low = [] if side == "N" else [(54, 74, 92, 168, "glass")]
        s.wall(p, q, 0, 200, "stone", door + low, 6)
        s.wall(p, q, 200, 392, "stone", [(57, 71, 226, 276, "glass")] + [(24, 54, 310, 374, "louvre"), (74, 104, 310, 374, "louvre")], 6)
        s.wall(p, q, 392, h - 14, "stone")
        mx, my = (p[0] + q[0]) / 2, (p[1] + q[1]) / 2
        clock(d, mx + (1 if side == "E" else -1 if side == "W" else 0) * 0.2, my + (1 if side == "N" else -1 if side == "S" else 0) * 0.2, 444, 34, side)
    for z, o in ((0, 7), (196, 3), (296, 3), (388, 4), (h - 18, 5)):
        s.box(x0 - o, x1 + o, y0 - o, ym + o, z, z + (14 if z == 0 else 6), "trim", base=z > 0)
    # Corner buttresses that step in as they climb
    for x, sx in ((x0, -1), (x1, 1)):
        for y, sy in ((y0, -1), (ym, 1)):
            for z0, z1, o, w in ((0, 196, 11, 22), (196, 296, 8, 19), (296, 388, 5, 16)):
                a, b = sorted((x - sx * w, x + sx * o)); c, e = sorted((y - sy * w, y + sy * o))
                s.box(a, b, c, e, z0, z1, "stone", "trim")
            s.box(x - 7, x + 7, y - 7, y + 7, h - 14, h + 16, "stone")
            s.drum(x, y, h + 16, h + 46, 9, 0, 4, "trim", turn=TAU / 8)
    # Battlements
    for (p, q) in ends.values():
        p, q = Vector((*p, 0)), Vector((*q, 0)); t = (q - p) / 128
        for i in range(9):
            m = p + t * (8 + 14 * i)
            z = h + 8 if i % 2 else h - 2
            s.beam(m + Vector((0, 0, (h - 14 + z) / 2)), m + t * 14 + Vector((0, 0, (h - 14 + z) / 2)), 5, z - h + 14, "stone", True)
    s.face([(x0, y0, h - 8), (x1, y0, h - 8), (x1, ym, h - 8), (x0, ym, h - 8)], "slate", (0, 0, 1))
    cx, cy = (x0 + x1) / 2, (y0 + ym) / 2
    s.drum(cx, cy, h - 8, h + 14, 52, 45, 8, "copper", False, TAU / 16)
    s.drum(cx, cy, h + 14, 616, 45, 0, 8, "copper", turn=TAU / 16)        # BBC view's spire
    d.drum(cx, cy, 612, 640, 1.2, 0.8, 6, "gold"); d.beam((cx - 9, cy, 630), (cx + 9, cy, 630), 1.4, 1.4, "gold", True); d.drum(cx, cy, 636, 642, 2.6, 0.6, 6, "gold")
    # The nave
    lights = [(12 + 40 * i, 30 + 40 * i, 38, 104, "glass") for i in range(3)]
    s.wall((x1 - 6, ym), (x1 - 6, y1), 0, 138, "stone", lights, 5); s.wall((x0 + 6, y1), (x0 + 6, ym), 0, 138, "stone", lights, 5)
    s.wall((x1 - 6, y1), (x0 + 6, y1), 0, 138, "stone", [(38, 78, 40, 126, "glass")], 5)
    s.gable(x0 + 6, x1 - 6, ym, y1, 138, 214, "slate", "stone", "y", 4)
    for y in (1284, 1323, 1363, 1403):
        for x, o in ((x0 + 6, -1), (x1 - 6, 1)):
            a, b = sorted((x, x + o * 12))
            s.box(a, b, y - 5, y + 5, 0, 84, "stone", "trim")


SHOPS = [("BAKER", "maroon", "canvas"), ("GROCER", "green", "red"), ("CHEMIST", "navy", "canvas"), ("BUTCHER", "red", "navy"), ("POST OFFICE", "black", "red")]


def arcade(s, d):
    x0, x1, y0, y1, h = 1568, 1920, 1152, 1344, 128        # BBC
    each = (x1 - x0) / 5
    fronts = []
    for i in range(5):
        a = i * each
        fronts += [(a + 6, a + 44, 10, 42, "glass"), (a + 48, a + 62, 0, 42, ["green", "timber", "navy", "maroon", "red"][i])]
    s.wall((x0, y0), (x1, y0), 0, 58, "trim", fronts, 4)
    up = [(i * each + k - 8, i * each + k + 8, 72, 108, "glass") for i in range(5) for k in (20, 50)]
    s.wall((x0, y0), (x1, y0), 58, h, "brick", up)
    s.wall((x1, y1), (x0, y1), 0, h, "brick", row(352, 10, 14, 76, 104) + row(352, 10, 15, 22, 50))
    for p, q in (((x1, y0), (x1, y1)), ((x0, y1), (x0, y0))):
        s.wall(p, q, 0, h, "brick", row(192, 5, 14, 74, 106) + row(192, 5, 15, 20, 50))
    s.gable(x0, x1, y0, y1, h, h + 48, "tile", "brick", "x", 5)
    s.box(x0 - 2, x1 + 2, y0 - 3, y0, h - 8, h - 3, "trim", base=True)
    for i, (name, board, blind) in enumerate(SHOPS):
        a = x0 + i * each
        d.box(a + 3, a + each - 3, y0 - 3, y0, 45, 57, board, base=True)
        d.text(name, a + each / 2, y0 - 3.4, 51, 8.5 if len(name) < 9 else 7.4, "gold")
        for k in range(8):                                             # Striped blinds
            u0, u1 = a + 5 + k * (each - 10) / 8, a + 5 + (k + 1) * (each - 10) / 8
            m = "canvas" if k % 2 else (blind if blind != "canvas" else "green")
            d.face([(u0, y0 - 1, 44), (u1, y0 - 1, 44), (u1, y0 - 21, 34), (u0, y0 - 21, 34)], m, (0, -0.4, 1))
            d.face([(u0, y0 - 1, 43.6), (u1, y0 - 1, 43.6), (u1, y0 - 21, 33.6), (u0, y0 - 21, 33.6)], m, (0, 0.4, -1))
            d.face([(u0, y0 - 21, 30), (u1, y0 - 21, 30), (u1, y0 - 21, 34), (u0, y0 - 21, 34)], m, (0, -1, 0))
        s.box(a - 3 + (3 if i == 0 else 0), a + 3, y0 - 2, y0, 0, 58, "trim")
        s.chimney(a + (8 if i == 0 else 0), 1248, h + 36, h + 76, 14, 34, "brick", 4)
    s.chimney(x1 - 8, 1248, h + 36, h + 76, 14, 34, "brick", 4)


def houses(s, d, x0, x1, y0, y1, h, peak, wall, roof, front, homes, stacks="brick", door="green", along=None):
    """A row of two-storey homes with their doors on one side."""
    ends = {"S": ((x0, y0), (x1, y0)), "E": ((x1, y0), (x1, y1)), "N": ((x1, y1), (x0, y1)), "W": ((x0, y1), (x0, y0))}
    along = along or ("x" if x1 - x0 >= y1 - y0 else "y")
    back = {"S": "N", "N": "S", "E": "W", "W": "E"}[front]
    colours = [door, "red", "navy", "maroon", "green"]
    for side, (p, q) in ends.items():
        long = math.dist(p, q)
        if side in (front, back):
            each, holes = long / homes, []
            for i in range(homes):
                a = i * each
                holes += [(a + each * 0.17 - 1, a + each * 0.17 + 15, h * 0.60, h * 0.60 + 28, "glass"), (a + each * 0.66 - 1, a + each * 0.66 + 15, h * 0.60, h * 0.60 + 28, "glass")]
                holes += [(a + each * 0.62, a + each * 0.62 + 20, h * 0.16, h * 0.16 + 30, "glass"), (a + each * 0.17 + 1, a + each * 0.17 + 13, 0, 31, colours[i % 5])]
            s.wall(p, q, 0, h, wall, holes)
            t = (Vector((*q, 0)) - Vector((*p, 0))).normalized(); o = Vector((t.y, -t.x, 0))
            for i in range(homes):                                     # Porches
                m = Vector((*p, 36)) + t * (i * each + each * 0.17 + 7) + o * 5
                s.beam(m - t * 11, m + t * 11, 11, 2.6, roof, True)
                m = Vector((*p, 1.5)) + t * (i * each + each * 0.17 + 7) + o * 5
                s.beam(m - t * 9, m + t * 9, 10, 3, "trim", True)
        else:
            s.wall(p, q, 0, h, wall, row(long, 2, 14, h * 0.60, h * 0.60 + 26) + row(long, 2, 16, h * 0.16, h * 0.16 + 28))
    s.gable(x0, x1, y0, y1, h, peak, roof, wall, along)
    mx, my = (x0 + x1) / 2, (y0 + y1) / 2
    for i in range(homes + 1):
        k = i / homes
        if along == "x": s.chimney(min(max(x0 + (x1 - x0) * k, x0 + 9), x1 - 9), my, peak - 14, peak + 24, 14, 22, stacks, 3)
        else: s.chimney(mx, min(max(y0 + (y1 - y0) * k, y0 + 9), y1 - 9), peak - 14, peak + 24, 22, 14, stacks, 3)


def inn(s, d):
    """The Acorn: whitewash and black beams."""
    x0, x1, y0, y1, h, peak = 1770, 1902, 832, 940, 110, 158
    ends = {"S": ((x0, y0), (x1, y0)), "E": ((x1, y0), (x1, y1)), "N": ((x1, y1), (x0, y1)), "W": ((x0, y1), (x0, y0))}
    for side, (p, q) in ends.items():
        long = math.dist(p, q)
        door = [(long / 2 - 8, long / 2 + 8, 0, 34, "timber")] if side in "SN" else []
        s.wall(p, q, 0, 48, "brick_plum", door + row(long / 2 - 14, 1, 26, 14, 38) + row(long / 2 - 14, 1, 26, 14, 38, start=long / 2 + 14))
        s.wall(p, q, 48, h, "whitewash", row(long, 3, 16, 66, 94))
        a, b = Vector((*p, 0)), Vector((*q, 0)); t = (b - a).normalized(); o = Vector((t.y, -t.x, 0)) * 0.8
        for z in (49, 60, h - 3): d.beam(a + o + Vector((0, 0, z)), b + o + Vector((0, 0, z)), 1.6, 3.4, "timber")
        k = round(long / 11)
        for i in range(k + 1):
            u = long * i / k
            if all(abs(u - (w[0] + w[1]) / 2) > 9 for w in row(long, 3, 16, 0, 0)):
                d.beam(a + t * u + o + Vector((0, 0, 60)), a + t * u + o + Vector((0, 0, h - 3)), 2.6, 1.6, "timber", side=t)
    s.gable(x0, x1, y0, y1, h, peak, "tile", "whitewash", "x", 7)
    for x, o in ((x0, -1), (x1, 1)):
        for k in range(-4, 5):
            y = 886 + k * 11
            d.beam((x + o * 0.8, y, h), (x + o * 0.8, y, h + 48 * (1 - abs(k * 11) / 54) - 1), 2.6, 1.6, "timber", side=(0, 1, 0))
    s.chimney(x0 + 12, 886, peak - 14, peak + 28, 16, 26, "brick_plum", 3); s.chimney(x1 - 12, 886, peak - 14, peak + 28, 16, 26, "brick_plum", 3)
    d.text("THE ACORN", (x0 + x1) / 2, y1 + 1.2, 54.5, 8.5, "gold", "N"); d.text("THE ACORN", (x0 + x1) / 2, y0 - 1.2, 54.5, 8.5, "gold", "S")
    d.box(1758, 1760, 950, 952, 0, 62, "timber"); d.beam((1759, 951, 60), (1777, 951, 60), 1.4, 1.4, "timber", True)
    d.box(1762, 1776, 950.2, 951.8, 38, 57, "green", base=True)
    for o, y in (("N", 952.2), ("S", 949.8)): d.text("O", 1769, y, 47, 16, "gold", o)


def vehicle(d, x, y, along, kind):
    """A bus or a car, its nose towards 'along'."""
    c, s = {"E": (1, 0), "W": (-1, 0), "N": (0, 1), "S": (0, -1)}[along]
    P = lambda a, b, z: (x + a * c - b * s, y + a * s + b * c, z)
    def block(a0, a1, w0, w1, z0, z1, mat, t0=0.0, t1=0.0):
        lo = [P(a0, -w0, z0), P(a1, -w0, z0), P(a1, w0, z0), P(a0, w0, z0)]
        hi = [P(a0 + t0, -w1, z1), P(a1 - t1, -w1, z1), P(a1 - t1, w1, z1), P(a0 + t0, w1, z1)]
        mid = sum((Vector(p) for p in lo + hi), Vector()) / 8
        for q in ([lo[0], lo[1], hi[1], hi[0]], [lo[1], lo[2], hi[2], hi[1]], [lo[2], lo[3], hi[3], hi[2]], [lo[3], lo[0], hi[0], hi[3]], hi):
            d.face(q, mat, sum((Vector(p) for p in q), Vector()) / 4 - mid)
    def wheel(a, b, r):
        n = 12
        for o in (-1, 1):
            d.face([P(a + r * math.cos(TAU * i / n), b + o * 2.5, r + r * math.sin(TAU * i / n)) for i in range(n)], "black", Vector(P(0, o, 0)) - Vector(P(0, 0, 0)))
            d.face([P(a + r * 0.5 * math.cos(TAU * i / n), b + o * 2.8, r + r * 0.5 * math.sin(TAU * i / n)) for i in range(n)], "paint", Vector(P(0, o, 0)) - Vector(P(0, 0, 0)))
        for i in range(n):
            t, u = TAU * i / n, TAU * (i + 1) / n
            d.face([P(a + r * math.cos(t), b - 2.5, r + r * math.sin(t)), P(a + r * math.cos(u), b - 2.5, r + r * math.sin(u)), P(a + r * math.cos(u), b + 2.5, r + r * math.sin(u)), P(a + r * math.cos(t), b + 2.5, r + r * math.sin(t))], "black",
                   Vector(P(math.cos((t + u) / 2), 0, math.sin((t + u) / 2))) - Vector(P(0, 0, 0)))
    if kind == "bus":
        block(-52, 36, 14, 14, 5, 56, "red", 1, 1); block(36, 52, 13, 12, 5, 26, "red", 0, 2)
        block(-52.4, 36.4, 14.3, 14.3, 29, 32, "canvas"); block(-50, 34, 13, 11, 56, 59, "canvas", 3, 3)
        for z0, z1 in ((17, 27), (37, 48)):
            block(-53, 36.8, 14.5, 14.5, z0, z1, "glass", 0.2, 0.2)
            for i in range(7): block(-51 + i * 14, -49 + i * 14, 14.8, 14.8, z0, z1, "red")
        for a in (-34, 34):
            for b in (-12.5, 12.5): wheel(a, b, 6.5)
    else:
        block(-28, 28, 11, 11, 5, 13, kind, 1, 0.5); block(-24, 8, 10.6, 9, 13, 22, "glass", 4, 6); block(-19, 3, 9.3, 8.6, 21.6, 23, kind, 1, 1)
        block(8, 27, 7, 6, 13, 16.5, kind, 0, 1); block(27.6, 28.6, 3, 3, 7, 14.5, "cable")
        for a in (-17, 18):
            for b in (-10.6, 10.6): wheel(a, b, 5)


def lamp(d, x, y, tall=62, arm=0):
    d.drum(x, y, 0, 8, 2.6, 1.8, 8, "iron", False); d.drum(x, y, 8, tall, 1.2, 0.8, 6, "iron", False)
    d.drum(x, y, tall, tall + 7, 2.0, 3.4, 6, "canvas", False); d.drum(x, y, tall + 7, tall + 11, 4.2, 0, 6, "iron")


def ground(s, x0, x1, y0, y1, z, mat, fine=1.0, faded=""):
    s.face([(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)], mat, (0, 0, 1), fine=fine)


def streets(s, d):
    """The High Street and North Avenue, where the BBC's lines put them."""
    ground(s, 990, 2190, 990, 1122, 0.5, "asphalt", 0.7)
    ground(s, 1404, 1540, 1122, 1730, 0.5, "asphalt", 0.7)
    for x0, x1, y0, y1 in ((1020, 2160, 960, 990), (1020, 1404, 1122, 1152), (1540, 2160, 1122, 1152), (1376, 1404, 1152, 1700), (1540, 1568, 1152, 1700)):
        s.box(x0, x1, y0, y1, 0, 2, "slabs")
    for x in range(1040, 2150, 56):
        if not 1396 < x < 1548: ground(d, x, x + 28, 1054.6, 1057.4, 0.8, "line")
    for y in range(1170, 1690, 56): ground(d, 1470.6, 1473.4, y, y + 28, 0.8, "line")
    for x in (1060, 1180, 1330, 1640, 1760, 1880, 2000, 2120): lamp(d, x, 985); 
    for x in (1110, 1230, 1600, 1720, 1840, 1960, 2080): lamp(d, x, 1128)
    for y in (1230, 1360, 1490, 1620): lamp(d, 1398, y); lamp(d, 1546, y + 60)


def phone_box(d, x, y):
    d.box(x - 6, x + 6, y - 6, y + 6, 2, 35, "red"); d.box(x - 7, x + 7, y - 7, y + 7, 33, 36, "red", base=True); d.box(x - 5, x + 5, y - 5, y + 5, 36, 38, "red")
    for a, b, c, e in ((x - 4.4, x + 4.4, y - 6.4, y + 6.4), (x - 6.4, x + 6.4, y - 4.4, y + 4.4)):
        d.box(a, b, c, e, 9, 30, "glass")
        for k in range(1, 5): d.box(a - 0.1, b + 0.1, c - 0.15, e + 0.15, 9 + k * 4.2 - 0.5, 9 + k * 4.2 + 0.5, "red")


def hedge(s, x0, x1, y0, y1, h=16):
    s.box(x0, x1, y0, y1, 0, h, "hedge")


def gardens(s, d, g):
    # The Town Hall's grounds to the south
    ground(s, 1070, 1746, 690, 826, 0.35, "lawn", 0.45)
    ground(s, 1388, 1428, 690, 808, 0.7, "gravel", 0.7); ground(s, 1080, 1736, 800, 822, 0.65, "gravel", 0.6)
    for x in (1150, 1290, 1526, 1666):
        ground(s, x - 40, x + 40, 726, 760, 0.7, "soil", 0.8)
        for i in range(9): g.bush(x - 34 + i * 8.5, 743 + (i % 2) * 8 - 4, 5.5, "leaf_pale")
    for a in ((1066, 1384), (1432, 1750)): hedge(s, a[0], a[1], 682, 690)
    hedge(s, 1062, 1070, 682, 828); hedge(s, 1746, 1754, 682, 828)
    for x in (1384, 1432): s.box(x - 7, x + 7, 679, 693, 0, 32, "stone", "trim"); s.drum(x, 686, 32, 42, 5, 4, 8, "trim")
    # Cottage gardens: lawns, hedges and paths
    for x0, x1, y0, y1 in ((1764, 2076, 748, 830), (1084, 1236, 1384, 1440), (1126, 1372, 1444, 1690), (1572, 1908, 1348, 1392), (1572, 1880, 1396, 1690), (1936, 2110, 1156, 1360)):
        ground(s, x0, x1, y0, y1, 0.35, "lawn", 0.45)
    for a in ((1764, 2076, 742, 749), (1758, 1765, 742, 830), (2076, 2083, 742, 940), (1120, 1127, 1444, 1690), (1120, 1372, 1690, 1697), (1572, 1886, 1690, 1697), (1880, 1887, 1396, 1690),
              (1080, 1086, 1170, 1444), (2104, 2110, 1160, 1360), (1934, 2110, 1360, 1367), (1572, 1597, 1384, 1391)):
        hedge(s, *a)
    for a in ((1800, 1880, 762, 790), (1960, 2040, 762, 790), (1150, 1230, 1640, 1676), (1700, 1840, 1620, 1668)):
        ground(s, *a, 0.7, "soil", 0.7)
        for i in range(int((a[1] - a[0]) / 9)):
            for j in range(int((a[3] - a[2]) / 11)): g.bush(a[0] + 5 + i * 9, a[2] + 6 + j * 11, 3.6, "leaf_pale" if j % 2 else "leaf")
    # The churchyard
    ground(s, 1090, 1246, 1386, 1442, 0.6, "lawn", 0.45); ground(s, 1290, 1334, 1408, 1444, 0.7, "gravel", 0.6)
    rnd = random.Random(1983)
    for i in range(18):
        x, y = 1100 + (i % 6) * 23 + rnd.uniform(-3, 3), 1394 + (i // 6) * 16
        d.box(x - 3, x + 3, y - 1, y + 1, 0, rnd.uniform(8, 12), "concrete")


def war_memorial(s, d, x, y):
    for i in range(3): s.box(x - 20 + i * 5, x + 20 - i * 5, y - 20 + i * 5, y + 20 - i * 5, i * 4, 4 + i * 4, "trim")
    s.box(x - 5, x + 5, y - 5, y + 5, 12, 30, "stone"); s.drum(x, y, 30, 76, 4.2, 2.8, 8, "trim")
    s.box(x - 13, x + 13, y - 2, y + 2, 62, 67, "trim", base=True); s.box(x - 2.4, x + 2.4, y - 2, y + 2, 67, 84, "trim")


def build_town(scene):
    s, d, g = Shape(TOWN), Shape(TOWN), Greenery(TOWN, 1983)
    streets(s, d)
    town_hall(s, d); church(s, d); arcade(s, d); inn(s, d)
    houses(s, d, 1916, 2070, 832, 940, 110, 146, "plaster", "tile", "N", 2)                          # BBC view's cottages
    houses(s, d, 1088, 1218, 1175, 1380, 118, 160, "rubble", "slate", "E", 2, "rubble", "navy")
    houses(s, d, 1130, 1340, 1450, 1620, 105, 150, "brick_plum", "slate", "E", 2, "brick_plum", "green", "x")
    houses(s, d, 1600, 1850, 1400, 1580, 112, 158, "plaster", "tile", "S", 3, "brick", "red")
    houses(s, d, 1956, 2096, 1176, 1290, 106, 148, "brick", "tile", "S", 2, "brick", "navy")
    gardens(s, d, g)
    war_memorial(s, d, 1472, 1752)
    phone_box(d, 1932, 1138); d.drum(1948, 1138, 2, 20, 3.4, 3.4, 10, "red"); d.drum(1948, 1138, 20, 23, 4.2, 2.6, 10, "red")
    vehicle(d, 1690, 1090, "W", "bus")
    for x, y, a, k in ((1290, 1006, "E", "black"), (1590, 1006, "E", "maroon"), (1840, 1008, "E", "green"), (1800, 1106, "W", "black"), (1524, 1420, "S", "navy"), (1420, 1560, "N", "black"), (1230, 1104, "W", "green")):
        vehicle(d, x, y, a, k)
    for x, y, h, m in ((1040, 720, 190, "leaf"), (1100, 640, 165, "leaf_pale"), (1230, 640, 205, "leaf"), (1590, 636, 200, "leaf"), (1720, 648, 170, "leaf_pale"), (1800, 700, 150, "leaf"),
                       (2140, 760, 170, "leaf"), (2160, 1330, 130, "leaf"), (2060, 1430, 100, "leaf_pale"), (1950, 1600, 135, "leaf"),
                       (1820, 1740, 175, "leaf_pale"), (1650, 1750, 160, "leaf"), (1330, 1740, 180, "leaf"), (1190, 1750, 150, "leaf_pale"), (1070, 1640, 190, "leaf"), (1050, 1500, 165, "leaf"),
                       (1020, 1330, 180, "leaf"), (1020, 800, 150, "leaf"), (1160, 1424, 110, "leaf_dark")):
        g.oak(x, y, h, m)
    for i in range(6): g.poplar(960, 1240 + i * 62, 210 + (i * 37) % 40)
    for i in range(5): g.poplar(1230 + i * 88, 1800, 200 + (i * 29) % 40)
    for i in range(26):
        g.bush(g.rnd.uniform(1000, 2180), g.rnd.choice((g.rnd.uniform(600, 670), g.rnd.uniform(1705, 1790))), g.rnd.uniform(9, 18), g.rnd.choice(("hedge", "leaf", "leaf_dark")))
    c = Shape(TOWN)
    c.face([(780, 440, 0), (2420, 440, 0), (2420, 2000, 0), (780, 2000, 0)], "catcher", (0, 0, 1), fine=0.42)
    return [c.mesh("Town ground", scene), s.mesh("Town", scene), d.mesh("Town details", scene), g.mesh("Town greenery", scene)]


# --- The suspension bridge --------------------------------------------------------------

def deck_height(x):
    a, b, c, e = 19224, 19608, 20312, 20696        # BBC: the ramps and the span
    return 80 * max(0, min(1, (x - a) / (b - a), (e - x) / (e - c)))


def build_bridge(scene):
    s, d, g = Shape(BRIDGE), Shape(BRIDGE), Greenery(BRIDGE, 1982)
    x0, x1, z0, z1, y0, y1 = 19608, 20312, 80, 160, 34402, 34474        # BBC: towers, deck and tower tops
    cables = (34392, 34484)
    # Road and footways over the span
    s.face([(x0, y0 + 9, z0), (x1, y0 + 9, z0), (x1, y1 - 9, z0), (x0, y1 - 9, z0)], "asphalt", (0, 0, 1))
    s.face([(x0, y0, z0 - 7), (x1, y0, z0 - 7), (x1, y1, z0 - 7), (x0, y1, z0 - 7)], "steel_dark", (0, 0, -1))
    for y, o in ((y0, 1), (y1, -1)):
        a, b = sorted((y, y + o * 9))
        s.face([(x0, a, z0 + 1.5), (x1, a, z0 + 1.5), (x1, b, z0 + 1.5), (x0, b, z0 + 1.5)], "slabs", (0, 0, 1))
        s.face([(x0, y + o * 9, z0), (x1, y + o * 9, z0), (x1, y + o * 9, z0 + 1.5), (x0, y + o * 9, z0 + 1.5)], "trim", (0, o, 0))
        # The stiffening girder, a lattice along each side
        Y = y - o * 1.5
        for z, h in ((z0 - 8.5, 3), (z0 + 10.5, 2.4)):
            s.box(x0, x1, Y - 1.5, Y + 1.5, z - h / 2, z + h / 2, "steel", base=True)
        s.box(x0, x1, Y - 0.6, Y + 0.6, z0 - 7, z0 + 1.5, "steel_dark")
        n = 44
        for i in range(n):
            a, b = x0 + 704 * i / n, x0 + 704 * (i + 1) / n
            d.beam((a, Y, z0 - 7), (a, Y, z0 + 9.5), 1.6, 1.6, "steel")
            d.beam((a, Y, z0 + 1), (b, Y, z0 + 9.5), 1.0, 1.1, "steel"); d.beam((b, Y, z0 + 1), (a, Y, z0 + 9.5), 1.0, 1.1, "steel")
    for i in range(23):                                                # Cross girders under the road
        x = x0 + 704 * i / 22
        s.box(x - 1.5, x + 1.5, y0, y1, z0 - 13, z0 - 7, "steel_dark", base=True)
    for i in range(22): ground(d, x0 + 6 + i * 32, x0 + 22 + i * 32, BRIDGE[1] - 0.9, BRIDGE[1] + 0.9, z0 + 0.4, "line")
    # The towers
    for x in (x0, x1):
        for y in cables:
            for a, b, w, l in ((0, 16, 34, 34), (16, 24, 29, 29)): s.box(x - w / 2, x + w / 2, y - l / 2, y + l / 2, a, b, "masonry", "trim")
            for a, b, w in ((24, 72, 17), (72, 122, 15), (122, z1 - 6, 13)):
                s.box(x - w / 2, x + w / 2, y - 7, y + 7, a, b, "steel")
                for o in (-1, 1):                                      # Raised edges
                    s.box(x + o * w / 2 - 1.6, x + o * w / 2 + 1.6, y - 8, y + 8, a, b, "steel_dark")
                s.box(x - w / 2 - 2.4, x + w / 2 + 2.4, y - 9, y + 9, b - 3, b, "steel", base=True)
            s.box(x - 10, x + 10, y - 9, y + 9, z1 - 6, z1 - 1, "steel", base=True); s.drum(x, y, z1 - 1, z1 + 5, 6, 4, 10, "steel")
            d.drum(x, y, z1 + 5, z1 + 14, 0.8, 0.5, 6, "steel"); d.drum(x, y, z1 + 13, z1 + 17, 1.8, 1.2, 8, "red")
        a, b = cables[0] + 7, cables[1] - 7
        s.box(x - 13, x + 13, cables[0] - 17, cables[1] + 17, 0, 10, "masonry", "trim")
        s.box(x - 5, x + 5, a, b, z1 - 16, z1 - 6, "steel", base=True); s.box(x - 5.6, x + 5.6, a, b, z1 - 20, z1 - 16, "steel_dark", base=True)
        s.box(x - 5, x + 5, a, b, z0 - 20, z0 - 12, "steel", base=True); s.box(x - 5, x + 5, a, b, 28, 35, "steel", base=True)
        for lo, hi in ((35, z0 - 20),):
            d.beam((x, a, lo), (x, b, hi), 3.4, 3.4, "steel"); d.beam((x, b, lo), (x, a, hi), 3.4, 3.4, "steel")
        for (ya, yb) in ((a, a + 14), (b, b - 14)): d.beam((x, ya, z1 - 34), (x, yb, z1 - 20), 3.4, 3.4, "steel")
    # The cables, their hangers and the great blocks that hold them
    sag = lambda x: z0 + 14 + (z1 - 2 - z0 - 14) * ((x - 19960) / 352) ** 2
    for y in cables:
        k = 44
        for i in range(k):
            a, b = x0 + 704 * i / k, x0 + 704 * (i + 1) / k
            d.beam((a, y, sag(a)), (b, y, sag(b)), 3.0, 3.0, "cable")
            if i:
                inner = y0 + 0.5 if y < BRIDGE[1] else y1 - 0.5
                d.beam((a, y, sag(a)), (a, y, z0 - 5), 0.95, 0.95, "cable")
                if i % 2 == 0: d.drum(a, y, sag(a) - 3, sag(a) + 2.4, 2.4, 2.4, 6, "steel")
        for x, end, o in ((x0, 19262, -1), (x1, 20658, 1)):
            for i in range(10):
                p = [(x + (end - x) * t, y, z1 - 2 - (z1 - 2 - 34) * t - 9 * math.sin(math.pi * t)) for t in (i / 10, (i + 1) / 10)]
                d.beam(*p, 3.0, 3.0, "cable")
            s.box(end - 26, end + 26, y - 13, y + 13, 0, 26, "concrete"); s.box(end - 17, end + 17, y - 10, y + 10, 26, 40, "concrete")
        for i in range(1, 22):                                         # Outriggers from the deck to the hangers
            a = x0 + 32 * i
            q = y0 - 3 if y < BRIDGE[1] else y1 + 3
            d.beam((a, q, z0 - 5), (a, y, z0 - 5), 2, 2.4, "steel_dark")
    # Stone approaches on arches
    for a, b in ((19224, x0), (x1, 20696)):
        up = 1 if a < 19960 else -1
        low = a if up > 0 else b
        arches = [(70, 54), (136, 58), (206, 62), (280, 66)]           # From the low end: middle, width
        def under(u):
            for c, w in arches:
                t = abs(u - c) / (w / 2)
                if t < 1:
                    crown = 80 * c / 384 - 9
                    spring = max(0.0, crown - w * 0.42)
                    return spring + (crown - spring) * math.sqrt(1 - t * t)
            return 0.0
        us = sorted({*range(0, 385, 8), *(round(c + w / 2 * math.cos(math.pi * k / 14), 2) for c, w in arches for k in range(15))})
        X = lambda u: low + up * u
        top = lambda u: 80 * u / 384
        for y, o in ((y0 - 2, -1), (y1 + 2, 1)):
            patch = s.new_patch()
            for u, v in zip(us, us[1:]):
                e = 1e-3
                s.face([(X(u), y, under(u + e)), (X(v), y, under(v - e)), (X(v), y, top(v) + 11), (X(u), y, top(u) + 11)], "masonry", (0, o, 0), patch)
            for lift, w, h, m in ((11, 6, 2.6, "trim"), (-2, 5, 2.4, "trim")):
                s.beam((X(0), y - o * 1.0, lift), (X(384), y - o * 1.0, 80 + lift), w, h, m, True)
            s.face([(X(0), y - o * 4, 0), (X(384), y - o * 4, 80), (X(384), y - o * 4, 91), (X(0), y - o * 4, 11)], "masonry", (0, -o, 0))
            for c, w in arches:                                        # Rings of cut stone
                crown = 80 * c / 384 - 9; spring = max(0.0, crown - w * 0.42)
                ring = [(c + (w / 2 + r) * math.cos(math.pi * k / 14), spring + (crown - spring + r) * math.sin(math.pi * k / 14)) for r in (0, 4) for k in range(15)]
                for k in range(14):
                    q = [ring[k], ring[k + 1], ring[k + 16], ring[k + 15]]
                    d.face([(X(u), y + o * 0.6, z) for u, z in q], "trim", (0, o, 0))
        for u, v in zip(us, us[1:]):
            if under(u + 1e-3) > 0 or under(v - 1e-3) > 0:
                s.face([(X(u), y0 - 2, under(u + 1e-3)), (X(v), y0 - 2, under(v - 1e-3)), (X(v), y1 + 2, under(v - 1e-3)), (X(u), y1 + 2, under(u + 1e-3))], "masonry", (0, 0, -1), fine=0.6)
        for c, w in arches:
            for e, o in ((c - w / 2, 1), (c + w / 2, -1)):
                crown = 80 * c / 384 - 9; spring = max(0.0, crown - w * 0.42)
                if spring > 0: s.face([(X(e), y0 - 2, 0), (X(e), y1 + 2, 0), (X(e), y1 + 2, spring), (X(e), y0 - 2, spring)], "masonry", (o * up, 0, 0), fine=0.6)
        s.face([(X(0), y0, 0.4), (X(384), y0, 80), (X(384), y1, 80), (X(0), y1, 0.4)], "asphalt", (0, 0, 1))
        s.face([(X(384), y0 - 2, 0), (X(384), y1 + 2, 0), (X(384), y1 + 2, 80), (X(384), y0 - 2, 80)], "masonry", (up, 0, 0))
        for i in range(12):
            u = 10 + i * 32
            d.face([(X(u + k), BRIDGE[1] + e, 80 * (u + k) / 384 + 0.6) for k, e in ((0, -0.9), (16, -0.9), (16, 0.9), (0, 0.9))], "line", (0, 0, 1))
        ground(s, *sorted((X(0), X(-190))), y0, y1, 0.4, "asphalt", 0.6)
        for y in (y0 - 2, y1 + 2): s.box(X(0) - 6, X(0) + 6, y - 6, y + 6, 0, 20, "masonry", "trim")
    for i in range(9):                                                 # Lamps over the span
        x = x0 + 40 + i * 78
        for y in (y0 + 4, y1 - 4):
            d.drum(x, y, z0 + 1.5, z0 + 34, 0.9, 0.6, 6, "steel", False); d.drum(x, y, z0 + 34, z0 + 38, 1.4, 2.2, 6, "canvas")
    # Stone banks at the water's edge, then trees
    for x, o in ((x0, -1), (x1, 1)):
        a, b = sorted((x - o * 16, x + o * 10))
        s.box(a, b, 34330, 34546, 0, 5, "masonry", "trim")
    for x, y, h, m in ((19170, 34300, 130, "leaf"), (19090, 34360, 165, "leaf_pale"), (19040, 34560, 150, "leaf"), (19200, 34600, 175, "leaf"), (19340, 34660, 140, "leaf_pale"), (19430, 34600, 110, "leaf"),
                       (19380, 34260, 120, "leaf"), (20560, 34620, 170, "leaf"), (20680, 34580, 140, "leaf_pale"), (20820, 34540, 175, "leaf"), (20860, 34340, 150, "leaf"), (20740, 34290, 165, "leaf_pale"), (20480, 34660, 120, "leaf")):
        g.oak(x, y, h, m)
    for x, y in ((19130, 34520), (19300, 34580), (19480, 34560), (19500, 34310), (20430, 34570), (20600, 34300), (20780, 34500), (19250, 34320), (20500, 34330)):
        g.bush(x, y, g.rnd.uniform(12, 20), g.rnd.choice(("hedge", "leaf", "leaf_dark")))
    c = Shape(BRIDGE)
    c.face([(18860, 34040, 0), (21060, 34040, 0), (21060, 34900, 0), (18860, 34900, 0)], "catcher", (0, 0, 1), fine=0.5)
    return [c.mesh("Bridge ground", scene), s.mesh("Bridge", scene), d.mesh("Bridge details", scene), g.mesh("Bridge greenery", scene)]


# --- The scenes -------------------------------------------------------------------------

SUN = Vector((0.62, -0.52, 0.66)).normalized()        # From the south-east, as the runway and dials are lit


def light(scene):
    world = bpy.data.worlds.get("Sky") or bpy.data.worlds.new("Sky")
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value, bg.inputs["Strength"].default_value = (0.50, 0.68, 1.0, 1), 0.95
    scene.world = world
    data = bpy.data.lights.get("Sun") or bpy.data.lights.new("Sun", "SUN")
    data.energy, data.angle, data.color = 4.3, math.radians(1.2), (1.0, 0.93, 0.80)
    ob = bpy.data.objects.new("Sun", data)
    ob.rotation_euler = SUN.to_track_quat("Z", "Y").to_euler()
    ob.location = SUN * 1500
    scene.collection.objects.link(ob)


def build():
    materials()
    made = {}
    for name, maker in (("Bridge", build_bridge), ("Town", build_town)):
        scene = bpy.data.scenes.get(name) or bpy.data.scenes.new(name)
        for ob in list(scene.collection.all_objects): bpy.data.objects.remove(ob)
        light(scene)
        made[name] = maker(scene)
    for me in [m for m in bpy.data.meshes if m.users == 0]: bpy.data.meshes.remove(me)
    return made
