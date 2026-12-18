# Vacuum For Animals - Blender creature kit.
# Builds sculpted creature meshes from a spec: overlapping forms per part are
# fused with a voxel remesh, smoothed into soft fillets, coloured per vertex
# from their source forms plus paint layers, decimated to a game budget and
# baked (colour x ambient occlusion) into one texture atlas per creature.
# Spec coordinates use Roblox axes in studs: x right, y up from the floor,
# -z forward. Blender uses (x, -z, y).

import bpy, bmesh, math, json, os
import numpy as np
from mathutils import Vector, Matrix

OUT = r"C:\Users\renee\Claude Code\blender\out"

M = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))
MT = M.transposed()


def V(x, y, z):
    return Vector((x, -z, y))


def rotm(rot):
    if not rot:
        return Matrix.Identity(3)
    rx, ry, rz = (math.radians(a) for a in rot)
    r = Matrix.Rotation(rx, 3, 'X') @ Matrix.Rotation(ry, 3, 'Y') @ Matrix.Rotation(rz, 3, 'Z')
    return M @ r @ MT


def hexc(c):
    if isinstance(c, str):
        c = c.lstrip('#')
        return tuple(int(c[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return tuple(x / 255 for x in c)


def srgb_to_lin(c):
    return tuple((x / 12.92) if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


# ---------------------------------------------------------------- primitives
# ell(center, size, color, rot)   ellipsoid, size = full dimensions
# box(center, size, color, rot, p) rounded box (superellipsoid, p = squareness)
# chain(points, color)             fused spheres along [(x,y,z,r), ...]
# All positions/sizes in Roblox-axis studs.

def upm(up):
    u = V(*up).normalized()
    return Vector((0, 0, 1)).rotation_difference(u).to_matrix()


def ell(c, s, col=None, rot=None, up=None):
    return {"k": "ell", "c": V(*c), "h": Vector((s[0] / 2, s[2] / 2, s[1] / 2)), "r": upm(up) if up else rotm(rot), "col": col}


def box(c, s, col=None, rot=None, p=4.0, up=None):
    return {"k": "box", "c": V(*c), "h": Vector((s[0] / 2, s[2] / 2, s[1] / 2)), "r": upm(up) if up else rotm(rot), "col": col, "p": p}


def line(pts, r=0.02, gate=0.2):
    """Front-projected stroke (mouths, brows): distance measured in the x/y
    plane of the face; applies only to surfaces within `gate` studs of the
    stroke's depth."""
    q = chain([(x, y, z, r) for x, y, z in pts])
    q["proj"] = True
    q["gate"] = gate
    return q


def chain(pts, col=None, step=0.35):
    out = []
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        pa, pb = V(*a[:3]), V(*b[:3])
        n = max(1, int((pb - pa).length / (min(a[3], b[3]) * step)) + 1)
        for j in range(n):
            t = j / n
            out.append((pa.lerp(pb, t), a[3] + (b[3] - a[3]) * t))
    out.append((V(*pts[-1][:3]), pts[-1][3]))
    return {"k": "chain", "s": out, "col": col}


def mirror(prim):
    q = dict(prim)
    S = Matrix(((-1, 0, 0), (0, 1, 0), (0, 0, 1)))
    if prim["k"] == "chain":
        q["s"] = [(Vector((-p.x, p.y, p.z)), r) for p, r in prim["s"]]
    else:
        q["c"] = Vector((-prim["c"].x, prim["c"].y, prim["c"].z))
        q["r"] = S @ prim["r"] @ S
    return q


def sym(*prims):
    out = []
    for p in prims:
        out.append(p)
        out.append(mirror(p))
    return out


def _pnorm(v, p):
    return (abs(v.x) ** p + abs(v.y) ** p + abs(v.z) ** p) ** (1 / p)


def prim_geom(bm, prim, detail=3):
    """Adds the primitive's surface to bm."""
    b2 = bmesh.new()
    if prim["k"] == "chain":
        for p, r in prim["s"]:
            g = bmesh.ops.create_icosphere(b2, subdivisions=2, radius=r)
            bmesh.ops.translate(b2, verts=g["verts"], vec=p)
    else:
        if prim["k"] == "ell":
            bmesh.ops.create_icosphere(b2, subdivisions=detail, radius=1.0)
        else:
            bmesh.ops.create_cube(b2, size=2.0)
            bmesh.ops.subdivide_edges(b2, edges=list(b2.edges), cuts=10, use_grid_fill=True)
            for v in b2.verts:
                n = _pnorm(v.co, prim["p"])
                if n > 0:
                    v.co = v.co / n
        h, R, c = prim["h"], prim["r"], prim["c"]
        for v in b2.verts:
            v.co = R @ Vector((v.co.x * h.x, v.co.y * h.y, v.co.z * h.z)) + c
    tmp = bpy.data.meshes.new("_tmp")
    b2.to_mesh(tmp)
    b2.free()
    bm.from_mesh(tmp)
    bpy.data.meshes.remove(tmp)


def prim_sdf(prim, P):
    """Approximate signed distance for an (N,3) array of Blender-space points."""
    if prim["k"] == "chain":
        d = None
        proj = prim.get("proj")
        for p, r in prim["s"]:
            if proj:
                dx = P[:, 0] - p[0]
                dz = P[:, 2] - p[2]
                dd = np.sqrt(dx * dx + dz * dz) - r
                dd = np.where(np.abs(P[:, 1] - p[1]) <= prim["gate"], dd, 1e3)
            else:
                dd = np.linalg.norm(P - np.array(p), axis=1) - r
            d = dd if d is None else np.minimum(d, dd)
        return d
    R = np.array(prim["r"])
    q = (P - np.array(prim["c"])) @ R  # rotate into local frame (R orthonormal)
    h = np.array(prim["h"])
    u = q / h
    if prim["k"] == "ell":
        n = np.linalg.norm(u, axis=1)
    else:
        pp = prim["p"]
        n = (np.abs(u) ** pp).sum(axis=1) ** (1 / pp)
    return (n - 1.0) * h.min()


# ------------------------------------------------------------------ helpers

def reset():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.images, bpy.data.curves, bpy.data.cameras, bpy.data.lights):
        for d in list(coll):
            try:
                coll.remove(d)
            except Exception:
                pass


def link(obj):
    bpy.context.scene.collection.objects.link(obj)
    return obj


def bm_to_obj(bm, name):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    return link(bpy.data.objects.new(name, me))


def apply_mods(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    me = bpy.data.meshes.new_from_object(ev)
    old = obj.data
    obj.modifiers.clear()
    obj.data = me
    bpy.data.meshes.remove(old)
    return obj


def mesh_points(obj):
    me = obj.data
    n = len(me.vertices)
    co = np.empty(n * 3, dtype=np.float64)
    me.vertices.foreach_get("co", co)
    return co.reshape(n, 3)


def set_smooth(obj):
    me = obj.data
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))


def tri_count(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def color_vertices(obj, prims, paints, part, base_col, shade=True):
    P = mesh_points(obj)
    n = len(P)
    cols = [p for p in prims if p.get("col") is not None]
    if cols:
        D = np.stack([prim_sdf(p, P) for p in cols], axis=1)
        dmin = D.min(axis=1, keepdims=True)
        W = np.exp(-(D - dmin) / 0.025)
        W /= W.sum(axis=1, keepdims=True)
        C = np.array([hexc(p["col"]) for p in cols])
        out = W @ C
    else:
        out = np.tile(np.array(hexc(base_col)), (n, 1))
    for pt in paints:
        if pt.get("parts") and part not in pt["parts"]:
            continue
        d = prim_sdf(pt["shape"], P)
        soft = pt.get("soft", 0.04)
        a = np.clip(0.5 - d / (2 * soft), 0, 1) * pt.get("alpha", 1.0)
        out = out * (1 - a[:, None]) + np.array(hexc(pt["col"]))[None, :] * a[:, None]
    if shade:
        # gentle form shading toward the floor plus soft fur/grain variation
        z = P[:, 2]
        sh = np.clip(0.88 + 0.12 * np.clip(z / 1.2, 0, 1), 0, 1)
        f = 23.0
        nz = (np.sin(P[:, 0] * f * 1.7 + np.sin(P[:, 2] * f)) * np.sin(P[:, 1] * f * 1.3 + np.cos(P[:, 0] * f * 0.7))
              + 0.5 * np.sin(P[:, 2] * f * 2.9 + P[:, 1] * f * 2.1))
        out = out * (sh * (1 + 0.012 * nz))[:, None]
        out = np.clip(out, 0, 1)
    lin = np.where(out <= 0.04045, out / 12.92, ((out + 0.055) / 1.055) ** 2.4)
    me = obj.data
    if "Col" in me.color_attributes:
        me.color_attributes.remove(me.color_attributes["Col"])
    ca = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    rgba = np.ones((n, 4))
    rgba[:, :3] = lin
    ca.data.foreach_set("color", rgba.ravel())


def build_part(cid, name, part, paints):
    """Returns (high, low) objects for one part."""
    blob = part.get("blob", [])
    shells = part.get("shells", [])
    voxel = part.get("voxel", 0.03)
    hi = None
    col_default = part.get("col", "#ffffff")
    if blob:
        bm = bmesh.new()
        for p in blob:
            prim_geom(bm, p)
        hi = bm_to_obj(bm, f"{cid}_{name}_hi")
        rm = hi.modifiers.new("rm", "REMESH")
        rm.mode = "VOXEL"
        rm.voxel_size = voxel
        rm.adaptivity = 0.0
        apply_mods(hi)
        it = part.get("smooth", 10)
        if it > 0:
            sm = hi.modifiers.new("sm", "SMOOTH")
            sm.factor = 0.6
            sm.iterations = it
            apply_mods(hi)
        color_vertices(hi, blob, paints, name, col_default)
    if shells:
        bm = bmesh.new()
        for p in shells:
            prim_geom(bm, p, detail=4)
        sh = bm_to_obj(bm, f"{cid}_{name}_sh")
        color_vertices(sh, shells, paints, name, col_default, shade=False)
        if hi is None:
            hi = sh
            hi.name = f"{cid}_{name}_hi"
        else:
            bm = bmesh.new()
            bm.from_mesh(hi.data)
            bm.from_mesh(sh.data)
            bm.to_mesh(hi.data)
            bm.free()
            bpy.data.objects.remove(sh, do_unlink=True)
    set_smooth(hi)
    lo = hi.copy()
    lo.data = hi.data.copy()
    lo.name = name
    lo.data.name = f"{cid}_{name}"
    link(lo)
    tris = tri_count(lo)
    target = part.get("tris", 1500)
    if tris > target:
        dm = lo.modifiers.new("dm", "DECIMATE")
        dm.decimate_type = "COLLAPSE"
        dm.ratio = target / tris
        dm.use_symmetry = part.get("symmetric", True)
        dm.symmetry_axis = "X"
        apply_mods(lo)
    set_smooth(lo)
    if "Col" in lo.data.color_attributes:
        lo.data.color_attributes.remove(lo.data.color_attributes["Col"])
    return hi, lo


def view3d_override():
    for w in bpy.context.window_manager.windows:
        for a in w.screen.areas:
            if a.type == "VIEW_3D":
                for r in a.regions:
                    if r.type == "WINDOW":
                        return {"window": w, "screen": w.screen, "area": a, "region": r}
    return {}


def select_only(objs, active):
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = active


def unwrap(lows):
    ov = view3d_override()
    with bpy.context.temp_override(**ov):
        select_only(lows, lows[0])
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.004, area_weight=0.0, scale_to_bounds=False)
        bpy.ops.object.mode_set(mode="OBJECT")


def gpu_setup():
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "OPTIX"
        prefs.refresh_devices()
        for d in prefs.devices:
            d.use = d.type == "OPTIX"
        sc.cycles.device = "GPU"
    except Exception:
        sc.cycles.device = "CPU"


def bake_atlas(cid, pairs, size):
    gpu_setup()
    sc = bpy.context.scene
    img_c = bpy.data.images.new(f"{cid}_col", size, size, alpha=False, float_buffer=False)
    img_a = bpy.data.images.new(f"{cid}_ao", size, size, alpha=False, float_buffer=False)
    # high materials: vertex colour as emission
    mh = bpy.data.materials.new(f"{cid}_hi_mat")
    mh.use_nodes = True
    nt = mh.node_tree
    nt.nodes.clear()
    ca = nt.nodes.new("ShaderNodeVertexColor")
    ca.layer_name = "Col"
    em = nt.nodes.new("ShaderNodeEmission")
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(ca.outputs["Color"], em.inputs["Color"])
    nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
    for hi, lo in pairs:
        hi.data.materials.clear()
        hi.data.materials.append(mh)
    # low material with target image node
    ml = bpy.data.materials.new(f"{cid}_mat")
    ml.use_nodes = True
    nt = ml.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    tex = nt.nodes.new("ShaderNodeTexImage")
    bsdf.inputs["Roughness"].default_value = 0.75
    for hi, lo in pairs:
        lo.data.materials.clear()
        lo.data.materials.append(ml)
    sc.render.bake.use_selected_to_active = True
    sc.render.bake.cage_extrusion = 0.04
    sc.render.bake.max_ray_distance = 0.12
    sc.render.bake.margin = 6
    for img, btype, samples in ((img_c, "EMIT", 1), (img_a, "AO", 48)):
        tex.image = img
        nt.nodes.active = tex
        sc.cycles.samples = samples
        first = True
        for hi, lo in pairs:
            # Each part is baked on its own so moving parts (tails, ears, legs)
            # never leave occlusion shadows on the body.
            for oh, ol in pairs:
                keep = oh is hi or ol is lo
                oh.hide_render = not keep
                ol.hide_render = not keep
            select_only([hi, lo], lo)
            bpy.ops.object.bake(type=btype, use_clear=first, use_selected_to_active=True,
                                cage_extrusion=0.04, max_ray_distance=0.12, margin=6)
            first = False
        for oh, ol in pairs:
            oh.hide_render = False
            ol.hide_render = False
    # combine colour x soft AO
    c = np.empty(size * size * 4, dtype=np.float32)
    a = np.empty(size * size * 4, dtype=np.float32)
    img_c.pixels.foreach_get(c)
    img_a.pixels.foreach_get(a)
    c = c.reshape(-1, 4)
    a = a.reshape(-1, 4)
    ao = a[:, 0:1]
    c[:, :3] = c[:, :3] * (0.62 + 0.38 * ao) * 0.94
    img_c.pixels.foreach_set(c.ravel())
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, f"{cid}_color.png")
    img_c.filepath_raw = path
    img_c.file_format = "PNG"
    img_c.save()
    tex.image = img_c
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bpy.data.images.remove(img_a)
    return path


def creature(spec, export=True, bake=True):
    cid = spec["id"]
    reset()
    paints = spec.get("paint", [])
    pairs = []
    manifest = {"id": cid, "parts": {}}
    for name, part in spec["parts"].items():
        hi, lo = build_part(cid, name, part, paints)
        pairs.append((hi, lo))
        # origin at bounds centre
        pts = mesh_points(lo)
        mn, mx = pts.min(axis=0), pts.max(axis=0)
        ctr = (mn + mx) / 2
        lo.data.transform(Matrix.Translation(Vector(-ctr)))
        lo.location = Vector(ctr)
        hi.data.transform(Matrix.Translation(Vector(-ctr)))
        hi.location = Vector(ctr)
        size = mx - mn
        entry = {
            "center": [float(ctr[0]), float(ctr[2]), float(-ctr[1])],
            "size": [float(size[0]), float(size[2]), float(size[1])],
            "tris": tri_count(lo),
        }
        if part.get("weld"):
            entry["weld"] = part["weld"]
        if part.get("joint"):
            entry["joint"] = list(part["joint"])
        manifest["parts"][name] = entry
    lows = [lo for _, lo in pairs]
    unwrap(lows)
    if bake:
        manifest["texture"] = bake_atlas(cid, pairs, spec.get("tex", 1024))
    allp = np.vstack([mesh_points(lo) + np.array(lo.location) for lo in lows])
    mn, mx = allp.min(axis=0), allp.max(axis=0)
    manifest["bounds"] = {"min": [float(mn[0]), float(mn[2]), float(-mx[1])], "max": [float(mx[0]), float(mx[2]), float(-mn[1])]}
    manifest["tris"] = sum(tri_count(lo) for lo in lows)
    for hi, _ in pairs:
        hi.hide_set(True)
        hi.hide_render = True
    if export:
        os.makedirs(OUT, exist_ok=True)
        select_only(lows, lows[0])
        path = os.path.join(OUT, f"{cid}.glb")
        bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True,
                                  export_apply=False, export_materials="EXPORT", export_cameras=False,
                                  export_lights=False, export_vertex_color="NONE")
        manifest["glb"] = path
        with open(os.path.join(OUT, f"{cid}.json"), "w") as f:
            json.dump(manifest, f, indent=1)
    return manifest


def preview(cid, views=((35, 22), (215, 18)), res=(760, 640)):
    """Renders the low-poly creature from a few angles into OUT/<id>_view<n>.png."""
    sc = bpy.context.scene
    lows = [o for o in sc.objects if o.type == "MESH" and not o.hide_render]
    allp = np.vstack([mesh_points(o) + np.array(o.location) for o in lows])
    mn, mx = allp.min(axis=0), allp.max(axis=0)
    ctr = Vector(((mn + mx) / 2).tolist())
    rad = float(np.linalg.norm(mx - mn)) / 2
    for o in list(sc.objects):
        if o.type in ("CAMERA", "LIGHT"):
            bpy.data.objects.remove(o, do_unlink=True)
    camd = bpy.data.cameras.new("cam")
    camd.lens = 60
    cam = link(bpy.data.objects.new("cam", camd))
    sc.camera = cam
    ld = bpy.data.lights.new("sun", "SUN")
    ld.energy = 3.2
    ld.angle = math.radians(8)
    sun = link(bpy.data.objects.new("sun", ld))
    sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(-35))
    w = sc.world or bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    bg = w.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (0.78, 0.82, 0.9, 1)
    bg.inputs[1].default_value = 0.9
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.film_transparent = False
    sc.view_settings.view_transform = "Standard"
    paths = []
    for i, (yaw, pitch) in enumerate(views):
        dist = rad / math.tan(math.radians(14)) * 1.05
        # yaw measured from the creature's front (+Y in Blender)
        d = Vector((math.sin(math.radians(yaw)) * math.cos(math.radians(pitch)), math.cos(math.radians(yaw)) * math.cos(math.radians(pitch)), math.sin(math.radians(pitch))))
        cam.location = ctr + d * dist
        cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
        p = os.path.join(OUT, f"{cid}_view{i}.png")
        sc.render.filepath = p
        bpy.ops.render.render(write_still=True)
        paths.append(p)
    return paths
