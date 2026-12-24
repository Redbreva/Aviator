"""Works out the light on the bridge and the town and writes the game's files.

    Blender -b Blender/Scenery.blend --python Blender/export_scenery.py

builds both afresh from scenery_models.py and writes, into Sources/AviatorApp/Resources, a picture
of each one's lit surfaces (Town.jpg, Bridge.jpg) and Scenery.mesh, little-endian: "AVS1", the number
of models, then for each its x and z in the game's world as floats and its counts of vertices,
shadow indices and solid indices; then each model's vertices and indices. A vertex is 20 bytes:
position (3 floats: east, up, north), its place in the picture (2 x 16 bits), and a colour, whose
fourth byte is 0 for a surface in the picture, 128 for a shadow on the ground, 255 for the colour itself.
"""

import bpy, math, os, struct, sys, time
import numpy as np

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
sys.dont_write_bytecode = True
import scenery_models as sm

SIZES = {"Bridge": 3072, "Town": 4096}
PAD = 3


def pack(obs, size):
    """Lays every flat patch in the picture as large as will fit, at one scale."""
    rects = []
    for ob in obs:
        me = ob.data
        flat = np.empty(len(me.loops) * 2, np.float32); me.uv_layers["flat"].data.foreach_get("uv", flat); flat = flat.reshape(-1, 2)
        patch = np.empty(len(me.loops), np.int64)
        fine = {}
        for poly, p, f in zip(me.polygons, me["patch"], me["fine"]):
            patch[poly.loop_start: poly.loop_start + poly.loop_total] = p; fine[p] = f
        order = np.argsort(patch, kind="stable")
        cuts = np.flatnonzero(np.diff(patch[order])) + 1
        for loops in np.split(order, cuts):
            lo, hi = flat[loops].min(0), flat[loops].max(0)
            rects.append((ob, loops, flat[loops] - lo, hi - lo, fine[int(patch[loops[0]])]))

    def lay(scale):
        items = []
        for i, (_, _, _, span, f) in enumerate(rects):
            w, h = (max(2, math.ceil(v * scale * f)) + 2 * PAD for v in span)
            turned = h > w
            items.append((min(w, h), max(w, h), i, turned))
        items.sort(reverse=True)
        x = y = shelf = 0
        out = {}
        for h, w, i, turned in items:
            if w > size: return None
            if x + w > size: x, y, shelf = 0, y + shelf, 0
            shelf = max(shelf, h)
            if y + shelf > size: return None
            out[i] = (x, y, turned); x += w
        return out
    lo, hi = 0.05, 8.0
    while hi - lo > 0.005:
        mid = (lo + hi) / 2
        if lay(mid): lo = mid
        else: hi = mid
    places = lay(lo)
    maps = {}
    for i, (ob, loops, at, span, f) in enumerate(rects):
        x, y, turned = places[i]
        k = lo * f
        m = maps.setdefault(ob.name, np.zeros((len(ob.data.loops), 2), np.float32))
        q = at[:, ::-1] if turned else at
        m[loops] = (q * k + (x + PAD, y + PAD)) / size
    for ob in obs:
        layer = ob.data.uv_layers.get("atlas") or ob.data.uv_layers.new(name="atlas")
        layer.data.foreach_set("uv", maps[ob.name].ravel())
        ob.data.uv_layers.active = layer
    print("%d patches, %.2f points of the picture to a unit" % (len(rects), lo))


def only(ob):
    bpy.context.view_layer.update()
    for o in bpy.context.scene.objects: o.select_set(False)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob


def cycles(scene, samples):
    scene.render.engine = "CYCLES"
    pr = bpy.context.preferences.addons["cycles"].preferences
    try:
        pr.compute_device_type = "METAL"; pr.get_devices()
        for d in pr.devices: d.use = d.type == "METAL"
        scene.cycles.device = "GPU"
    except TypeError:
        scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False
    b = scene.render.bake
    b.use_pass_glossy = b.use_pass_transmission = False
    b.use_pass_direct = b.use_pass_indirect = b.use_pass_diffuse = b.use_pass_emit = True


def onto(ob, image):
    for m in ob.data.materials:
        nt = m.node_tree
        n = next((n for n in nt.nodes if n.type == "TEX_IMAGE"), None) or nt.nodes.new("ShaderNodeTexImage")
        n.image = image
        for o in nt.nodes: o.select = False
        n.select = True; nt.nodes.active = n


def shown(c):
    """Linear light as a screen shows it, its brightest parts eased in rather than cut off."""
    c = np.maximum(c, 0)
    c = np.where(c > 0.75, 0.75 + 0.25 * (1 - np.exp(-(c - 0.75) / 0.25)), c)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(np.maximum(c, 1e-6), 1 / 2.4) - 0.055)


def bake(name, obs, samples):
    scene = bpy.data.scenes[name]
    bpy.context.window.scene = scene
    cycles(scene, samples)
    ground, solid, detail, green = obs
    size = SIZES[name]
    pack([ground, solid], size)
    if name + " light" in bpy.data.images: bpy.data.images.remove(bpy.data.images[name + " light"])
    image = bpy.data.images.new(name + " light", size, size, alpha=False, float_buffer=True)
    image.colorspace_settings.name = "Non-Color"
    b = scene.render.bake
    b.margin, b.margin_type = 16, "EXTEND"
    # Grass under everything while the buildings are lit, then a white floor to catch the shadows
    white, grass = bpy.data.materials["catcher"], bpy.data.materials["lawn"]
    ground.data.materials.clear(); ground.data.materials.append(grass)
    onto(solid, image); only(solid); t = time.time()
    bpy.ops.object.bake(type="COMBINED", use_clear=True, margin=2, margin_type="EXTEND")
    print(name, "surfaces %.0f s" % (time.time() - t)); t = time.time()
    for ob in (detail, green):
        me = ob.data
        a = me.color_attributes.get("light") or me.color_attributes.new("light", "FLOAT_COLOR", "CORNER")
        me.color_attributes.active_color = a
        # Many bars end inside others, where no light reaches: measure each face a little in from its corners
        true = np.empty(len(me.vertices) * 3, np.float32); me.vertices.foreach_get("co", true)
        if ob is detail:
            drawn, k = true.reshape(-1, 3).copy(), 0
            for poly in me.polygons:
                n = poly.loop_total
                drawn[k:k + n] += (drawn[k:k + n].mean(0) - drawn[k:k + n]) * 0.4; k += n
            me.vertices.foreach_set("co", drawn.ravel()); me.update()
        only(ob)
        bpy.ops.object.bake(type="COMBINED", target="VERTEX_COLORS", use_clear=True)
        me.vertices.foreach_set("co", true); me.update()
    print(name, "details %.0f s" % (time.time() - t)); t = time.time()
    ground.data.materials.clear(); ground.data.materials.append(white)
    onto(ground, image); only(ground)
    bpy.ops.object.bake(type="COMBINED", use_clear=False, margin=2, margin_type="EXTEND")
    print(name, "shadows %.0f s" % (time.time() - t))
    px = np.empty(size * size * 4, np.float32); image.pixels.foreach_get(px)
    px = px.reshape(size, size, 4)
    # Nothing on the ground is 1, whatever the light
    uv = np.empty(len(ground.data.loops) * 2, np.float32); ground.data.uv_layers["atlas"].data.foreach_get("uv", uv)
    x0, y0, x1, y1 = (np.array([*uv.reshape(-1, 2).min(0), *uv.reshape(-1, 2).max(0)]) * size).round().astype(int)
    part = px[y0 - 2: y1 + 2, x0 - 2: x1 + 2, :3]
    open_sky = np.median(np.concatenate([part[3:9].reshape(-1, 3), part[-9:-3].reshape(-1, 3)]), 0)
    light = np.clip((part / open_sky).mean(2) * 1.02, 0, 1)
    px[..., :3] = shown(px[..., :3])
    px[y0 - 2: y1 + 2, x0 - 2: x1 + 2, :3] = shown(light)[..., None] / shown(np.float32(1.0))
    px[..., 3] = 1
    out = bpy.data.images.new("out", size, size, alpha=False)
    out.pixels.foreach_set(px.ravel()); out.file_format = "JPEG"
    path = os.path.join(here, "..", "Sources", "AviatorApp", "Resources", name + ".jpg")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    out.save(filepath=path, quality=92); bpy.data.images.remove(out)
    print("wrote", os.path.normpath(path), os.path.getsize(path), "bytes")
    return [part_of(ground, 128), part_of(solid, 0), part_of(detail, 255), part_of(green, 255)]


def part_of(ob, kind):
    """One object's vertices, each kept once, and its triangles."""
    me = ob.data
    me.calc_loop_triangles()
    n = len(me.loops)
    at = np.empty(n, np.int32); me.loops.foreach_get("vertex_index", at)
    co = np.empty(len(me.vertices) * 3, np.float32); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)[at]
    v = np.zeros(n, np.dtype([("p", "<f4", 3), ("uv", "<u2", 2), ("c", "u1", 4)]))
    v["p"] = co[:, (0, 2, 1)]
    if kind == 255:
        c = np.empty(n * 4, np.float32); me.color_attributes["light"].data.foreach_get("color", c); c = c.reshape(-1, 4)[:, :3]
        # A corner buried in something else is black: keep it near the rest of its face
        starts = np.empty(len(me.polygons), np.int32); me.polygons.foreach_get("loop_start", starts)
        totals = np.empty(len(me.polygons), np.int32); me.polygons.foreach_get("loop_total", totals)
        order = np.repeat(np.arange(len(totals)), totals)
        best = np.maximum.reduceat(c, starts)
        c = np.maximum(c, best[order] * 0.55)
        v["c"][:, :3] = np.clip(shown(c) * 255 + 0.5, 0, 255)
    else:
        uv = np.empty(n * 2, np.float32); me.uv_layers["atlas"].data.foreach_get("uv", uv)
        uv = uv.reshape(-1, 2); uv[:, 1] = 1 - uv[:, 1]
        v["uv"] = np.clip(uv * 65535 + 0.5, 0, 65535)
    v["c"][:, 3] = kind
    tri = np.empty(len(me.loop_triangles) * 3, np.int32); me.loop_triangles.foreach_get("loops", tri)
    one, back = np.unique(v, return_inverse=True)
    return one, back.ravel()[tri].astype("<u4")


def export(samples=160, models=None, made=None):
    made = made or sm.build()
    head, body = [], []
    for name, origin in (("Bridge", sm.BRIDGE), ("Town", sm.TOWN)):
        parts = bake(name, made[name], samples)
        verts, faces, base = [], [], 0
        for v, i in parts:
            verts.append(v); faces.append(i + base); base += len(v)
        shadow = len(faces[0])
        faces = np.concatenate(faces).astype("<u4")
        head.append(struct.pack("<2f3I", *origin, base, shadow, len(faces) - shadow))
        body.append(np.concatenate(verts).tobytes() + faces.tobytes())
        print(name, base, "vertices,", len(faces) // 3, "triangles")
    path = os.path.join(here, "..", "Sources", "AviatorApp", "Resources", "Scenery.mesh")
    with open(path, "wb") as f:
        f.write(b"AVS1" + struct.pack("<I", len(head)) + b"".join(head) + b"".join(body))
    print("wrote", os.path.normpath(path), os.path.getsize(path), "bytes")


if __name__ == "__main__":
    export()
