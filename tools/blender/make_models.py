"""Genera i modelli 3D realistici delle mini 4WD (carrozzerie, telai, ruote, rullini, alettoni).

Uso (Blender 4.5, senza interfaccia):
  blender --background --factory-startup --python tools/blender/make_models.py -- tools/blender/specs.json models [filtro]

Le misure arrivano da tools/export_specs.gd (catalogo del gioco), così i modelli combaciano
con agganci, ruote e fisica. Unità come nel gioco: 1 = 100 mm.
Coordinate: si ragiona come in Godot (x destra, y su, z indietro; il muso guarda -z) e si
converte per Blender con G(). L'esportatore glTF riporta tutto nel sistema di Godot.
Ogni modello ha le ombre dei dettagli "cotte" nei colori dei vertici (costano zero sul telefono).
Materiali con nome fisso, che il gioco riconosce e sostituisce: paint, paint_dark, glass, trim,
chrome, rubber, sponge, rim, chassis, frp, light_head, light_tail.
"""

import bpy
from mathutils.bvhtree import BVHTree
import bmesh
import json
import math
import os
import sys
from mathutils import Vector, Matrix

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SPECS = json.load(open(ARGV[0], encoding="utf-8"))
OUT = ARGV[1]
ONLY = ARGV[2] if len(ARGV) > 2 else ""


def G(x, y, z):
    """Punto in coordinate Godot -> Blender."""
    return Vector((x, -z, y))


# ---------------------------------------------------------------- scena e materiali

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 24
    sc.render.bake.use_selected_to_active = False
    sc.world = bpy.data.worlds.new("w")


MATS = {
    "paint": ((0.9, 0.9, 0.9, 1), 0.0, 0.25, 0.0),
    "paint_dark": ((0.35, 0.35, 0.35, 1), 0.2, 0.35, 0.0),
    "glass": ((0.04, 0.07, 0.1, 0.85), 0.3, 0.04, 0.0),
    "trim": ((0.03, 0.03, 0.035, 1), 0.0, 0.55, 0.0),
    "chrome": ((0.85, 0.86, 0.88, 1), 1.0, 0.12, 0.0),
    "rubber": ((0.025, 0.025, 0.025, 1), 0.0, 0.85, 0.0),
    "sponge": ((0.75, 0.3, 0.05, 1), 0.0, 0.95, 0.0),
    "rim": ((0.85, 0.85, 0.85, 1), 0.6, 0.3, 0.0),
    "chassis": ((0.12, 0.12, 0.12, 1), 0.0, 0.5, 0.0),
    "frp": ((0.08, 0.08, 0.09, 1), 0.2, 0.35, 0.0),
    "light_head": ((1.0, 0.98, 0.92, 1), 0.0, 0.1, 2.0),
    "light_tail": ((0.6, 0.02, 0.02, 1), 0.0, 0.2, 0.5),
    "bearing": ((0.6, 0.62, 0.65, 1), 0.9, 0.25, 0.0),
    "plastic_white": ((0.92, 0.92, 0.9, 1), 0.0, 0.45, 0.0),
    "plastic_blue": ((0.08, 0.3, 0.8, 1), 0.0, 0.4, 0.0),
}


def mat(name):
    m = bpy.data.materials.get(name)
    if m:
        return m
    col, metal, rough, emit = MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = col
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    if col[3] < 1.0:
        b.inputs["Alpha"].default_value = col[3]
        m.blend_method = "BLEND"
    if emit > 0.0:
        b.inputs["Emission Color"].default_value = col
        b.inputs["Emission Strength"].default_value = emit
    return m


def new_obj(name, bm, materials):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in materials:
        me.materials.append(mat(m))
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def activate(ob):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob


def apply_mods(ob):
    activate(ob)
    for md in list(ob.modifiers):
        bpy.ops.object.modifier_apply(modifier=md.name)


def boolean(ob, cutter, op="DIFFERENCE"):
    outward(cutter)
    md = ob.modifiers.new("b", "BOOLEAN")
    md.operation = op
    md.solver = os.environ.get("MM_SOLVER", "MANIFOLD")
    md.object = cutter
    md.material_mode = "TRANSFER"
    before = len(ob.data.polygons)
    apply_mods(ob)
    if os.environ.get("MM_DEBUG"):
        print("boolean", ob.name, cutter.name, before, "->", len(ob.data.polygons), "cutter dim", tuple(round(v, 3) for v in cutter.dimensions), tuple(round(v, 3) for v in cutter.location), "ob dim", tuple(round(v, 3) for v in ob.dimensions))
    bpy.data.objects.remove(cutter, do_unlink=True)


def outward(ob):
    """Normali verso l'esterno (serve ai tagli booleani sui solidi chiusi)."""
    activate(ob)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")


def smooth(ob, angle=35.0):
    activate(ob)
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(angle))


def join(objs, name):
    activate(objs[0])
    for o in objs[1:]:
        o.select_set(True)
    bpy.ops.object.join()
    objs[0].name = name
    return objs[0]


def bake_ao(objs):
    """Ombre dei dettagli nei colori dei vertici (bianco = luce piena)."""
    for ob in objs:
        me = ob.data
        if "Col" not in me.color_attributes:
            me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
        me.color_attributes.active_color = me.color_attributes["Col"]
        me.color_attributes.render_color_index = me.color_attributes.find("Col")
    sc = bpy.context.scene
    sc.render.bake.target = "VERTEX_COLORS"
    sc.cycles.samples = 32
    for ob in objs:
        activate(ob)
        try:
            bpy.ops.object.bake(type="AO", target="VERTEX_COLORS")
        except Exception as e:
            print("bake fallito", ob.name, e)
        # schiarisce: l'ombra resta solo nelle pieghe
        col = ob.data.color_attributes["Col"]
        for d in col.data:
            v = d.color[0]
            v = 0.35 + 0.65 * min(1.0, v * 1.15)
            d.color = (v, v, v, 1.0)


def export(path, objs):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    for o in bpy.context.selected_objects:
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_apply=True,
                              export_vertex_color="ACTIVE", export_yup=True, export_texcoords=False,
                              export_tangents=False, export_materials="EXPORT", export_cameras=False,
                              export_lights=False)
    tris = sum(len(p.vertices) - 2 for o in objs for p in o.data.polygons)
    print("esportato", path, "triangoli", tris)


# ---------------------------------------------------------------- primitive

def box(name, size, pos, m, rot=(0, 0, 0), bevel=0.0):
    """Scatola in coordinate Godot (size x, y, z), con spigoli smussati."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    sx, sy, sz = size
    bmesh.ops.scale(bm, vec=Vector((sx, sz, sy)), verts=bm.verts)
    ob = new_obj(name, bm, [m])
    ob.rotation_euler = (math.radians(rot[0]), math.radians(-rot[2]), math.radians(rot[1]))
    ob.location = G(*pos)
    if bevel > 0.0:
        md = ob.modifiers.new("bv", "BEVEL")
        md.width = bevel
        md.segments = 2
        md.limit_method = "ANGLE"
    apply_mods(ob)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return ob


def lathe(name, profile, seg, m_of, axis="x", center=(0, 0, 0), closed=True):
    """Solido di rotazione. profile: [(raggio, posizione lungo l'asse, materiale)], asse x o y (Godot)."""
    bm = bmesh.new()
    rings = []
    for k in range(seg):
        a = 2 * math.pi * k / seg
        ring = []
        for r, t, _ in profile:
            if axis == "x":
                p = G(center[0] + t, center[1] + r * math.cos(a), center[2] + r * math.sin(a))
            else:
                p = G(center[0] + r * math.cos(a), center[1] + t, center[2] + r * math.sin(a))
            ring.append(bm.verts.new(p))
        rings.append(ring)
    mats = []
    for _, _, mm in profile:
        if mm not in mats:
            mats.append(mm)
    n = len(profile)
    last = n if closed and n > 2 else n - 1
    for k in range(seg):
        r0 = rings[k]
        r1 = rings[(k + 1) % seg]
        for i in range(last):
            j = (i + 1) % n
            f = bm.faces.new((r0[i], r1[i], r1[j], r0[j]))
            f.material_index = mats.index(profile[i][2])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, mats)


def cyl(name, r, h, pos, m, axis="y", seg=24):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=r, radius2=r, depth=h)
    ob = new_obj(name, bm, [m])
    # il cilindro di Blender è lungo z (= y Godot)
    if axis == "x":
        ob.rotation_euler = (0, math.radians(90), 0)
    elif axis == "z":
        ob.rotation_euler = (math.radians(90), 0, 0)
    ob.location = G(*pos)
    activate(ob)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return ob


def plate(name, outline, y0, thick, m, holes=()):
    """Piastra con contorno [(x, z)] e fori [(x, z, r)]."""
    bm = bmesh.new()
    vs = [bm.verts.new(G(x, y0, z)) for x, z in outline]
    f = bm.faces.new(vs)
    bmesh.ops.recalc_face_normals(bm, faces=[f])
    if f.normal.z < 0:
        f.normal_flip()
    ext = bmesh.ops.extrude_face_region(bm, geom=[f])
    moved = [e for e in ext["geom"] if isinstance(e, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, vec=Vector((0, 0, thick)), verts=moved)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = new_obj(name, bm, [m])
    for x, z, r in holes:
        c = cyl("h", r, thick * 4, (x, y0 + thick * 0.5, z), m, seg=16)
        boolean(ob, c)
    return ob


# ---------------------------------------------------------------- carrozzerie
# Ogni carrozzeria è disegnata come le auto vere: una fusoliera centrale (sezioni lungo z)
# a cui si fondono i parafanghi sopra le ruote, le pance laterali e il cupolino.
# Dove i volumi si incontrano restano gli spigoli netti dello stampo.
# Poi: passaruota aperti, prese d'aria scavate con fondo nero, fari e fanali come lenti,
# labbro anteriore, alette del diffusore, pinne.
# Coordinate Godot relative al piano del telaio; muso a z = -HALF.

from mathutils.bvhtree import BVHTree

HALF = 0.735
BOTTOM = 0.03      # la scocca appoggia sul telaio: i fianchi della vasca restano in vista
WX = 0.45          # centro ruota (x)
WZ = 0.41          # centro ruota (z)
WY = 0.035         # centro ruota (y, sopra il piano del telaio)

# fus: [zn, mezza larghezza, altezza al centro, altezza della spalla, esponente sezione]
# fenders: [lato z (-1 davanti, 1 dietro), rx, ry (altezza sopra il centro ruota), rz, esponente, allungo dietro]
# pods: pance laterali [zn0, zn1, mezza larghezza, altezza]
DESIGNS = {
    "bo_wedge": {
        "fus": [[-1.0, 0.27, 0.03, 0.02, 3.5], [-0.86, 0.36, 0.06, 0.045, 3.5], [-0.5, 0.42, 0.1, 0.075, 3.5], [0.0, 0.42, 0.15, 0.11, 3.5],
                [0.5, 0.44, 0.19, 0.135, 3.5], [0.86, 0.44, 0.2, 0.145, 4.0], [1.0, 0.42, 0.17, 0.13, 4.0]],
        "fenders": [[-1, 0.085, 0.185, 0.25, 3.2, 1.5], [1, 0.09, 0.195, 0.26, 3.2, 1.2]],
        "pods": [],
        "canopy": [0.02, 0.28, 0.13, 0.065], "intake": True, "fins": False, "lip": True, "strakes": 3,
    },
    "bo_classic": {
        "fus": [[-1.0, 0.3, 0.06, 0.04, 2.6], [-0.85, 0.38, 0.1, 0.07, 2.6], [-0.4, 0.41, 0.14, 0.1, 2.6], [0.0, 0.4, 0.2, 0.12, 2.4],
                [0.45, 0.41, 0.19, 0.12, 2.6], [0.85, 0.4, 0.17, 0.125, 2.8], [1.0, 0.37, 0.18, 0.13, 3.0]],
        "fenders": [[-1, 0.085, 0.19, 0.27, 2.4, 1.3], [1, 0.09, 0.195, 0.28, 2.4, 1.15]],
        "pods": [],
        "canopy": [0.0, 0.3, 0.15, 0.075], "intake": True, "fins": False, "lip": False, "strakes": 0,
    },
    "bo_drop": {
        "fus": [[-1.0, 0.2, 0.05, 0.035, 2.2], [-0.8, 0.34, 0.12, 0.08, 2.2], [-0.3, 0.42, 0.21, 0.12, 2.0], [0.2, 0.42, 0.23, 0.12, 2.0],
                [0.65, 0.36, 0.18, 0.11, 2.2], [1.0, 0.18, 0.09, 0.07, 2.4]],
        "fenders": [[-1, 0.085, 0.185, 0.28, 2.2, 1.4], [1, 0.085, 0.19, 0.27, 2.2, 1.4]],
        "pods": [],
        "canopy": [-0.2, 0.32, 0.14, 0.06], "intake": False, "fins": False, "lip": False, "strakes": 0,
    },
    "bo_formula": {
        "fus": [[-1.0, 0.07, 0.03, 0.02, 2.5], [-0.75, 0.12, 0.08, 0.05, 2.5], [-0.35, 0.17, 0.14, 0.09, 2.5], [0.0, 0.2, 0.22, 0.12, 2.4],
                [0.45, 0.24, 0.2, 0.13, 2.6], [0.85, 0.27, 0.17, 0.12, 3.0], [1.0, 0.26, 0.16, 0.12, 3.0]],
        "fenders": [[1, 0.09, 0.19, 0.26, 3.0, 1.2]],
        "pods": [[-0.3, 0.45, 0.38, 0.12]],
        "canopy": [0.02, 0.2, 0.09, 0.065], "intake": True, "fins": True, "lip": False, "strakes": 4,
        "front_wing": True,
    },
    "bo_shield": {
        "fus": [[-1.0, 0.42, 0.13, 0.1, 7], [-0.85, 0.44, 0.19, 0.15, 7], [-0.3, 0.45, 0.25, 0.19, 7], [0.4, 0.45, 0.27, 0.2, 7],
                [0.9, 0.45, 0.26, 0.19, 7], [1.0, 0.44, 0.23, 0.18, 7]],
        "fenders": [[-1, 0.095, 0.2, 0.28, 7.0, 1.0], [1, 0.095, 0.2, 0.28, 7.0, 1.0]],
        "pods": [],
        "canopy": [-0.15, 0.26, 0.18, 0.05], "intake": True, "fins": False, "lip": True, "strakes": 0,
    },
    "bo_diffuser": {
        "fus": [[-1.0, 0.32, 0.02, 0.015, 5], [-0.8, 0.4, 0.05, 0.035, 5], [-0.3, 0.43, 0.09, 0.065, 5], [0.3, 0.44, 0.12, 0.085, 5],
                [0.8, 0.46, 0.13, 0.09, 5], [1.0, 0.46, 0.11, 0.085, 5]],
        "fenders": [[-1, 0.09, 0.18, 0.26, 4.0, 1.4], [1, 0.095, 0.185, 0.27, 4.0, 1.2]],
        "pods": [],
        "canopy": [0.0, 0.27, 0.13, 0.05], "intake": True, "fins": True, "lip": True, "strakes": 5,
    },
}


def _lerp_station(fus, zn):
    for k in range(len(fus) - 1):
        a = fus[k]
        b = fus[k + 1]
        if zn <= b[0] or k == len(fus) - 2:
            t = max(0.0, min(1.0, (zn - a[0]) / max(b[0] - a[0], 1e-4)))
            t = t * t * (3 - 2 * t)
            return [a[i] * (1 - t) + b[i] * t for i in range(5)]
    return fus[-1]


def _spow(v, e):
    return math.copysign(abs(v) ** (2.0 / e), v)


def loft_solid(name, fus, z0n=-1.0, z1n=1.0, nz=40, nring=28, half=HALF, x_off=0.0):
    """Volume chiuso: sezioni superellittiche sopra, fianchi dritti fino al fondo."""
    bm = bmesh.new()
    rings = []
    for s in range(nz + 1):
        zn = z0n + (z1n - z0n) * s / nz
        _, hw, yt, ys, e = _lerp_station(fus, zn)
        if hw > 0.3:
            hw *= 0.92           # fusoliera più stretta: i parafanghi sporgono come sulle vere
        z = zn * half
        pts = []
        # metà superiore: da destra (u=1) a sinistra (u=-1), poi il fondo
        for k in range(nring + 1):
            a = math.pi * k / nring
            cx = math.cos(a)
            sy = math.sin(a)
            x = hw * _spow(cx, e)
            y = ys + (yt - ys) * _spow(sy, e)
            pts.append(G(x + x_off, y, z))
        pts.append(G(-hw * 0.97 + x_off, BOTTOM, z))
        pts.append(G(hw * 0.97 + x_off, BOTTOM, z))
        rings.append([bm.verts.new(p) for p in pts])
    n = len(rings[0])
    for s in range(nz):
        a = rings[s]
        b = rings[s + 1]
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = new_obj(name, bm, ["paint"])
    outward(ob)
    return ob


def superellipsoid(name, center, radii, e, tail=1.0, m="paint", seg=28, rings=18):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=rings, radius=1.0)
    cx, cy, cz = center
    rx, ry, rz = radii
    for v in bm.verts:
        gx, gy, gz = v.co.x, v.co.z, -v.co.y           # Godot
        gx, gy, gz = _spow(gx, e) * rx, _spow(gy, e) * ry, _spow(gz, e) * rz
        if gz > 0:
            gz *= tail
        v.co = G(cx + gx, cy + gy, cz + gz)
    ob = new_obj(name, bm, [m])
    outward(ob)
    return ob


def union(ob, other):
    boolean(ob, other, "UNION")


def _bvh(ob):
    dg = bpy.context.evaluated_depsgraph_get()
    return BVHTree.FromObject(ob, dg)


def surface_at(ob, x, z, from_side=0.0, y=None):
    """Punto e normale della scocca (Godot) sotto (x, z) dall'alto, o dal fianco se from_side != 0."""
    tree = _bvh(ob)
    if from_side == 0.0:
        o = G(x, 1.0, z)
        d = G(0, -1, 0)
    else:
        o = G(from_side * 2.0, y, z)
        d = G(-from_side, 0, 0)
    hit = tree.ray_cast(o, d)
    if hit[0] is None:
        return None
    p, n = hit[0], hit[1]
    return (p.x, p.z, -p.y), (n.x, n.z, -n.y)


def surface_back(ob, x, y, from_z):
    tree = _bvh(ob)
    hit = tree.ray_cast(G(x, y, from_z), G(0, 0, -math.copysign(1, from_z)))
    if hit[0] is None:
        return None
    p, n = hit[0], hit[1]
    return (p.x, p.z, -p.y), (n.x, n.z, -n.y)


def oriented_box(name, size, pos, normal, m, up_hint=(0, 0, -1), sink=0.0):
    """Scatola appoggiata su una superficie: y lungo la normale (Godot)."""
    ob = box(name, size, (0, 0, 0), m, bevel=min(size) * 0.25)
    n = Vector(G(*normal)).normalized()
    hint = Vector(G(*up_hint)).normalized()
    if abs(n.dot(hint)) > 0.95:
        hint = Vector((1, 0, 0))
    # asse "y Godot" del pezzo = z Blender del pezzo
    zb = n
    yb = (hint - n * hint.dot(n)).normalized()
    xb = yb.cross(zb)
    rot = Matrix((xb, yb, zb)).transposed().to_4x4()
    ob.matrix_world = Matrix.Translation(G(*pos) - n * sink) @ rot
    activate(ob)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return ob


def body(spec):
    reset()
    bid = spec["id"]
    d = DESIGNS[bid]
    shell = loft_solid("shell", d["fus"])
    for side_z, rx, ry, rz, e, tail in d["fenders"]:
        top = WY + ry
        for sx in (-1, 1):
            # parafango: rigonfiamento che parte dal fondo e copre la ruota dall'alto
            # parafango aderente: esce appena oltre la gomma e la copre di poco
            top = WY + min(ry, 0.2) - 0.03
            f = superellipsoid("fender", (sx * (WX - 0.045), BOTTOM, side_z * WZ), (rx + 0.01, top - BOTTOM, rz * 1.05), e, tail)
            union(shell, f)
    for zn0, zn1, hw, h in d["pods"]:
        pod = loft_solid("pod", [[zn0, hw * 0.75, h * 0.7, h * 0.5, 4], [(zn0 + zn1) / 2, hw, h, h * 0.75, 4], [zn1, hw * 0.85, h * 0.85, h * 0.6, 4]],
                         zn0, zn1, nz=16, nring=20)
        union(shell, pod)
    if d.get("front_wing"):
        fw = loft_solid("fwing", [[-1.0, 0.48, 0.035, 0.025, 6], [-0.86, 0.48, 0.03, 0.02, 6]], -1.0, -0.86, nz=4, nring=12)
        union(shell, fw)
        for sx in (-1, 1):
            union(shell, box("endplate", (0.014, 0.08, 0.15), (sx * 0.48, 0.0, -HALF * 0.93), "paint", bevel=0.004))
    # tutto ciò che scende sotto il fondo si taglia
    union_cut = box("floorcut", (3, 1, 3), (0, BOTTOM - 0.5, 0), "paint")
    boolean(shell, union_cut)
    # passaruota aperti
    for sz in (-1, 1):
        for sx in (-1, 1):
            c = cyl("arch", 0.148, 0.34, (sx * (WX + 0.08), WY, sz * WZ), "trim", axis="x", seg=48)
            boolean(shell, c)
    # prese d'aria laterali dietro le ruote anteriori: scavate, con fondo nero
    inserts = []
    if d["intake"]:
        zi = -WZ + 0.27
        for sx in (-1, 1):
            hit = surface_at(shell, 0, zi, from_side=sx, y=0.08)
            if hit:
                (px, py, pz), _ = hit
                cut = box("intake", (0.08, 0.055, 0.15), (px, py + 0.01, pz), "trim", rot=(0, 0, 0), bevel=0.006)
                boolean(shell, cut)
                inserts.append(box("intake_in", (0.01, 0.05, 0.14), (px - sx * 0.035, py + 0.01, pz), "trim"))
    # dettagli stampati: feritoie sul cofano, griglia sul cofano motore, linee dei pannelli
    for sx in (-1, 1):
        hit = surface_at(shell, sx * 0.14, -HALF * 0.45)
        if hit:
            p, n = hit
            for k in range(3):
                pz = p[2] + (k - 1) * 0.045
                h2 = surface_at(shell, sx * 0.14, pz)
                if h2:
                    cut = oriented_box("vent", (0.13, 0.04, 0.018), h2[0], h2[1], "trim", sink=0.0)
                    boolean(shell, cut)
    for k in range(5):
        zz = HALF * 0.48 + k * 0.045
        h2 = surface_at(shell, 0, zz)
        if h2:
            cut = oriented_box("louver", (0.3, 0.03, 0.016), h2[0], h2[1], "trim")
            boolean(shell, cut)
    for zz in (-HALF * 0.62, HALF * 0.3):
        h2 = surface_at(shell, 0, zz)
        if h2:
            cut = box("panel", (1.4, 0.4, 0.006), (0, h2[0][1] + 0.196, zz), "paint")
            boolean(shell, cut)
    for sx in (-1, 1):
        cut = box("line", (0.012, 0.007, HALF * 1.1), (sx * 0.42, 0.1, 0.0), "paint")
        boolean(shell, cut)
    # fari: lenti incassate sul muso
    lenses = []
    for sx in (-1, 1):
        hit = surface_at(shell, sx * 0.2, -HALF * 0.82)
        if hit:
            p, n = hit
            lenses.append(oriented_box("head", (0.1, 0.018, 0.05), p, n, "light_head", sink=0.004))
    # fanali: sulla coda
    for sx in (-1, 1):
        for yy in (0.11, 0.08, 0.05):
            hit = surface_back(shell, sx * 0.22, yy, 2.0)
            if hit:
                p, n = hit
                lenses.append(oriented_box("tail", (0.13, 0.016, 0.03), p, n, "light_tail", up_hint=(0, 1, 0), sink=0.004))
                break
    smooth(shell, 32)
    objs = [shell]
    # cupolino in vetro scuro
    cz, cl, cw, chh = d["canopy"]
    hit = surface_at(shell, 0, cz * HALF)
    if hit:
        base = hit[0][1] - 0.015
        can = superellipsoid("canopy", (0, base, cz * HALF), (cw, chh + 0.015, cl * HALF), 2.4, 1.35, "glass", seg=32, rings=20)
        cut = box("cancut", (1, 1, 2), (0, base - 0.5, 0), "glass")
        boolean(can, cut)
        smooth(can, 60)
        objs.append(can)
    extras = inserts + lenses
    if d["fins"]:
        for sx in (-1, 1):
            hit = surface_at(shell, sx * 0.3, HALF * 0.72)
            if hit:
                y = hit[0][1]
                extras.append(box("fin", (0.016, 0.11, 0.24), (sx * 0.3, y + 0.04, HALF * 0.74), "paint", rot=(-14, 0, 0), bevel=0.005))
    if d["lip"]:
        extras.append(box("splitter", (0.6, 0.012, 0.1), (0, BOTTOM + 0.006, -HALF + 0.03), "trim", bevel=0.004))
    for k in range(d["strakes"]):
        x = -0.24 + 0.48 * (k + 0.5) / d["strakes"]
        extras.append(box("strake", (0.01, 0.05, 0.16), (x, BOTTOM + 0.03, HALF - 0.07), "trim"))
    if extras:
        trim = join(extras, "trim")
        smooth(trim, 30)
        objs.append(trim)
    bake_ao(objs)
    export(os.path.join(OUT, "bodies", bid + ".glb"), objs)
    # altezza della coda per appoggiare l'alettone
    meta_path = os.path.join(OUT, "bodies", "meta.json")
    meta = json.load(open(meta_path)) if os.path.exists(meta_path) else {}
    tails = {}
    for zn in (0.75, 0.8, 0.85, 0.9):
        hit = surface_at(shell, 0, zn * HALF)
        tails[str(zn)] = round(hit[0][1], 4) if hit else 0.15
    meta[bid] = {"tail": tails}
    json.dump(meta, open(meta_path, "w"), indent=1)


# ---------------------------------------------------------------- alettoni

def airfoil_mesh(name, span, chord, thick, m):
    bm = bmesh.new()
    prof = []
    n = 12
    for i in range(n + 1):
        t = i / n
        z = (t - 0.35) * chord
        y = thick * (0.2969 * math.sqrt(t) - 0.126 * t - 0.3516 * t * t + 0.2843 * t ** 3 - 0.1015 * t ** 4) * 5.0
        prof.append((z, y))
    for i in range(n - 1, 0, -1):
        t = i / n
        prof.append(((t - 0.35) * chord, -thick * 0.25 * math.sin(t * math.pi)))
    sections = 6
    rings = []
    for s in range(sections + 1):
        x = -span / 2 + span * s / sections
        # leggera freccia verso l'esterno
        sweep = abs(x) / (span / 2) * chord * 0.15
        rings.append([bm.verts.new(G(x, y, z + sweep)) for z, y in prof])
    for s in range(sections):
        for i in range(len(prof)):
            j = (i + 1) % len(prof)
            bm.faces.new((rings[s][i], rings[s][j], rings[s + 1][j], rings[s + 1][i]))
    for r in (rings[0], rings[-1]):
        bm.faces.new(r)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, [m])


def wing(spec):
    reset()
    span = spec["span"]
    chord = spec["chord"]
    h = spec["height"]
    parts = []
    if h > 0.0:
        blade = airfoil_mesh("blade", span, chord, chord * 0.14, "paint_dark")
        blade.rotation_euler = (math.radians(8), 0, 0)
        blade.location = G(0, h - 0.05, 0)
        activate(blade)
        bpy.ops.object.transform_apply(location=True, rotation=True)
        parts.append(blade)
        for side in (-1, 1):
            ep = [(-chord * 0.45, h - 0.085), (chord * 0.6, h - 0.085), (chord * 0.7, h - 0.01), (-chord * 0.2, h + 0.0)]
            o = plate("end", [(z, y) for z, y in ep], 0, 0.01, "paint_dark")
            # la piastra è stesa sul piano xz: la si gira in verticale sul fianco
            o.rotation_euler = (0, 0, 0)
            bm = bmesh.new()
            bm.from_mesh(o.data)
            for v in bm.verts:
                gx, gy, gz = v.co.x, v.co.z, -v.co.y      # Godot (x=z_end, y=thick, z=y_end)
                v.co = G(side * (span / 2) + (gy - 0.005), gz, gx)
            bm.to_mesh(o.data)
            bm.free()
            parts.append(o)
            # supporto a collo di cigno
            parts.append(box("strut", (0.018, h, 0.035), (side * span * 0.28, h * 0.5 - 0.05, chord * 0.1), "trim", rot=(-10, 0, 0), bevel=0.004))
    else:
        lip = airfoil_mesh("lip", span, chord, chord * 0.18, "paint_dark")
        lip.rotation_euler = (math.radians(15), 0, 0)
        lip.location = G(0, -0.05, 0)
        activate(lip)
        bpy.ops.object.transform_apply(location=True, rotation=True)
        parts.append(lip)
    ob = join(parts, "wing")
    smooth(ob, 35)
    bake_ao([ob])
    export(os.path.join(OUT, "wings", spec["id"] + ".glb"), [ob])


# ---------------------------------------------------------------- ruote

TREADS = {
    "ti_med": {"grooves": 2, "lugs": 0, "rim": "spoke5", "mat": "rubber", "profile": 0.62},
    "ti_soft": {"grooves": 1, "lugs": 0, "rim": "spoke6", "mat": "rubber", "profile": 0.62},
    "ti_hard": {"grooves": 3, "lugs": 0, "rim": "disc", "mat": "rubber", "profile": 0.66},
    "ti_big": {"grooves": 0, "lugs": 22, "rim": "spoke5", "mat": "rubber", "profile": 0.6},
    "ti_sponge": {"grooves": 0, "lugs": 0, "rim": "y5", "mat": "sponge", "profile": 0.66},
    "ti_low": {"grooves": 0, "lugs": 0, "rim": "spoke6", "mat": "rubber", "profile": 0.76},
}


def tire(spec):
    """Ruota sinistra (faccia esterna verso -x), centro nell'origine, asse x."""
    reset()
    R = spec["dia"] / 200.0
    W = spec["wid"] / 100.0
    t = TREADS.get(spec["id"], TREADS["ti_med"])
    m = t["mat"]
    Rr = R * t["profile"]
    hw = W / 2
    # sezione del pneumatico: fianco interno, battistrada con scanalature, fianco esterno, tallone
    prof = [(Rr * 0.98, hw * 0.92, m), (Rr + (R - Rr) * 0.5, hw * 1.02, m), (R - 0.008, hw * 0.98, m), (R, hw * 0.8, m)]
    g = t["grooves"]
    if g > 0:
        xs = [hw * 0.8 - (k + 1) * (1.6 * hw) / (g + 1) for k in range(g)]
        for x in xs:
            prof += [(R, x + 0.006, m), (R - 0.007, x + 0.004, m), (R - 0.007, x - 0.004, m), (R, x - 0.006, m)]
    prof += [(R, -hw * 0.8, m), (R - 0.008, -hw * 0.98, m), (Rr + (R - Rr) * 0.5, -hw * 1.02, m), (Rr * 0.98, -hw * 0.92, m)]
    ob = lathe("tire", prof, 48, None, axis="x")
    if t["lugs"] > 0:
        # tasselli trasversali: si scavano scanalature nel battistrada
        for k in range(t["lugs"]):
            a = 2 * math.pi * k / t["lugs"]
            c = box("lug", (W * 1.3, 0.012, 0.014), (0, math.cos(a) * R, math.sin(a) * R), m, rot=(math.degrees(-a), 0, 0))
            boolean(ob, c)
    smooth(ob, 50)
    # cerchio
    rim = lathe("rim", [(Rr * 0.99, hw * 0.92, "rim"), (Rr * 0.99, -hw * 0.95, "rim"), (Rr * 0.9, -hw * 0.95, "rim"),
                        (Rr * 0.88, -hw * 0.6, "rim"), (Rr * 0.3, -hw * 0.55, "rim"), (Rr * 0.22, -hw * 0.75, "chrome"),
                        (0.0, -hw * 0.78, "chrome"), (0.0, hw * 0.5, "rim"), (Rr * 0.85, hw * 0.5, "rim"), (Rr * 0.9, hw * 0.92, "rim")],
                48, None, axis="x")
    kind = t["rim"]
    if kind != "disc":
        n = 6 if kind == "spoke6" else 5
        for k in range(n):
            a = 2 * math.pi * (k + 0.5) / n
            rr = Rr * 0.6
            win = cyl("win", Rr * (0.26 if kind != "y5" else 0.2), W * 2, (-hw * 0.6, math.cos(a) * rr, math.sin(a) * rr), "trim", axis="x", seg=16)
            boolean(rim, win)
    smooth(rim, 35)
    # dado centrale
    nut = cyl("nut", Rr * 0.12, 0.02, (-hw * 0.8, 0, 0), "chrome", axis="x", seg=6)
    rim = join([rim, nut], "rim")
    bake_ao([ob, rim])
    export(os.path.join(OUT, "tires", spec["id"] + ".glb"), [ob, rim])


# ---------------------------------------------------------------- rullini

def roller(spec):
    reset()
    r = spec["size"]
    rid = spec["id"]
    parts = []
    levels = [0.03, 0.09] if spec["double"] else [0.03]
    for y in levels:
        if rid == "ro_plastic":
            prof = [(r * 0.35, y - 0.025, "plastic_white"), (r, y - 0.025, "plastic_white"), (r, y - 0.012, "plastic_white"),
                    (r * 0.93, y, "plastic_white"), (r, y + 0.012, "plastic_white"), (r, y + 0.025, "plastic_white"),
                    (r * 0.35, y + 0.025, "plastic_white")]
        elif rid == "ro_alu":
            prof = [(r * 0.3, y - 0.025, "chrome"), (r * 0.98, y - 0.025, "bearing"), (r, y - 0.02, "bearing"), (r, y + 0.02, "bearing"),
                    (r * 0.98, y + 0.025, "bearing"), (r * 0.7, y + 0.025, "chrome"), (r * 0.65, y + 0.02, "chrome"), (r * 0.3, y + 0.02, "chrome")]
        else:
            prof = [(r * 0.3, y - 0.025, "chrome"), (r * 0.5, y - 0.025, "bearing"), (r * 0.98, y - 0.025, "plastic_blue"),
                    (r, y - 0.018, "plastic_blue"), (r, y + 0.018, "plastic_blue"), (r * 0.98, y + 0.025, "plastic_blue"),
                    (r * 0.55, y + 0.025, "bearing"), (r * 0.5, y + 0.02, "chrome"), (r * 0.3, y + 0.02, "chrome")]
        parts.append(lathe("roller", prof, 32, None, axis="y"))
    # vite a testa esagonale e rondella
    top = levels[-1] + 0.025
    parts.append(cyl("washer", r * 0.42, 0.006, (0, top + 0.003, 0), "chrome", seg=20))
    parts.append(cyl("screw", r * 0.28, 0.018, (0, top + 0.015, 0), "chrome", seg=6))
    if spec["double"]:
        parts.append(cyl("spacer", r * 0.33, 0.04, (0, 0.06, 0), "chrome", seg=16))
    ob = join(parts, "roller")
    smooth(ob, 40)
    bake_ao([ob])
    export(os.path.join(OUT, "rollers", rid + ".glb"), [ob])


# ---------------------------------------------------------------- telai

def chassis(spec):
    """Vasca del telaio con nervature, assali, paraurti in vetronite e piastre dei rullini.
    Origine sul piano del telaio (y = 0), dove si montano i pezzi."""
    reset()
    L = spec["length"]
    hl = L / 2
    wx, _, wz = spec["wheel"]
    wx = abs(wx)
    wz = abs(wz)
    rx, _, rz = spec["roller"]
    rx = abs(rx)
    rz = abs(rz)
    tw = 0.36                       # mezza larghezza della vasca
    z0 = -hl + 0.13
    z1 = hl - 0.1
    parts = []
    # fondo con fori di alleggerimento
    floor = plate("floor", [(-tw, z0), (tw, z0), (tw, z1), (-tw, z1)], -0.03, 0.022, "chassis",
                  holes=[(x, z, 0.035) for x in (-0.2, 0.0, 0.2) for z in (-0.35, -0.12, 0.12) if abs(z) < hl - 0.3])
    parts.append(floor)
    # sponde con passaruota e nervature
    for side in (-1, 1):
        parts.append(box("wall", (0.022, 0.07, z1 - z0), (side * (tw - 0.011), 0.005, (z0 + z1) / 2), "chassis", bevel=0.004))
        for z in [z0 + 0.08 + k * 0.16 for k in range(int((z1 - z0) / 0.16))]:
            parts.append(box("rib", (0.035, 0.05, 0.012), (side * (tw + 0.012), -0.005, z), "chassis"))
        # supporti degli assali
        for zz in (-wz, wz):
            parts.append(box("hub", (0.07, 0.07, 0.09), (side * (tw + 0.02), 0.03, zz), "chassis", bevel=0.008))
            parts.append(cyl("bush", 0.022, 0.03, (side * (tw + 0.06), 0.035, zz), "chrome", axis="x", seg=16))
    for zz in (z0, z1):
        parts.append(box("cross", (tw * 2, 0.06, 0.022), (0, 0.0, zz), "chassis", bevel=0.004))
    # assali
    for zz in (-wz, wz):
        parts.append(cyl("axle", 0.011, wx * 2 - 0.02, (0, 0.035, zz), "chrome", axis="x", seg=10))
    # paraurti anteriore e posteriore con piastre dei rullini (vetronite)
    for s in (-1, 1):
        zb = s * rz
        zin = s * (hl - 0.16)
        outline = [(-tw, zin), (tw, zin), (rx * 0.75, zb - s * 0.04), (rx + 0.03, zb - s * 0.02), (rx + 0.03, zb + s * 0.05),
                   (-rx - 0.03, zb + s * 0.05), (-rx - 0.03, zb - s * 0.02), (-rx * 0.75, zb - s * 0.04)]
        if s > 0:
            outline = list(reversed(outline))
        parts.append(plate("stay", outline, -0.012, 0.012, "frp",
                           holes=[(x, zb + s * 0.005, 0.012) for x in (-0.25, -0.12, 0.0, 0.12, 0.25)]))
        # paraurti in plastica sotto la piastra
        parts.append(box("bumper", (rx * 1.6, 0.04, 0.04), (0, -0.035, s * (hl - 0.03)), "chassis", bevel=0.01))
        # viti della piastra
        for x in (-tw * 0.7, tw * 0.7):
            parts.append(cyl("screw", 0.014, 0.008, (x, 0.004, zin + s * 0.04), "chrome", seg=6))
    # coperchio della batteria e degli ingranaggi in plastica a nido d'ape
    ob = join(parts, "chassis")
    smooth(ob, 35)
    bake_ao([ob])
    export(os.path.join(OUT, "chassis", spec["id"] + ".glb"), [ob])


# ---------------------------------------------------------------- attrezzature del garage
# Disegnate in metri reali, poi scalate come le macchine (la mini 4WD = un'auto di 4,5 m):
# 1 unità del gioco = 3 m. Origine al centro della base, sul pavimento.

K = 1.0 / 3.0

for _n, _v in {
    "metal_red": ((0.55, 0.04, 0.03, 1), 0.3, 0.35, 0.0),
    "metal_blue": ((0.03, 0.15, 0.55, 1), 0.3, 0.35, 0.0),
    "metal_gray": ((0.35, 0.37, 0.4, 1), 0.5, 0.4, 0.0),
    "metal_dark": ((0.08, 0.085, 0.09, 1), 0.5, 0.45, 0.0),
    "steel": ((0.6, 0.62, 0.64, 1), 0.9, 0.3, 0.0),
    "yellow": ((0.85, 0.6, 0.02, 1), 0.1, 0.45, 0.0),
    "wood": ((0.45, 0.3, 0.17, 1), 0.0, 0.6, 0.0),
    "board": ((0.62, 0.5, 0.33, 1), 0.0, 0.7, 0.0),
    "cardboard": ((0.55, 0.4, 0.24, 1), 0.0, 0.85, 0.0),
    "white": ((0.85, 0.86, 0.86, 1), 0.1, 0.4, 0.0),
    "screen": ((0.1, 0.6, 0.3, 1), 0.0, 0.2, 1.5),
    "lamp": ((1.0, 0.97, 0.9, 1), 0.0, 0.2, 3.0),
    "green": ((0.05, 0.3, 0.1, 1), 0.3, 0.35, 0.0),
}.items():
    MATS[_n] = _v


def _finish_prop(name, parts, scale=K):
    ob = join(parts, name)
    ob.scale = (scale, scale, scale)
    activate(ob)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    smooth(ob, 35)
    return ob


def save_prop(name, objs):
    bake_ao(objs)
    export(os.path.join(OUT, "garage", name + ".glb"), objs)


def B(size, pos, m, rot=(0, 0, 0), bevel=0.01):
    return box("p", size, pos, m, rot=rot, bevel=bevel)


def C(r, h, pos, m, axis="y", seg=20):
    return cyl("p", r, h, pos, m, axis=axis, seg=seg)


def tire_m(pos, r=0.32, w=0.22, rot_axis="x", rim="metal_gray"):
    """Pneumatico d'auto (metri) con cerchio, asse x o z."""
    prof = [(r * 0.6, w * 0.45, "rubber"), (r * 0.85, w * 0.5, "rubber"), (r, w * 0.42, "rubber"), (r, -w * 0.42, "rubber"),
            (r * 0.85, -w * 0.5, "rubber"), (r * 0.6, -w * 0.45, "rubber")]
    t = lathe("tire", prof, 32, None, axis="x")
    rm = lathe("rim", [(r * 0.6, w * 0.44, rim), (r * 0.6, -w * 0.44, rim), (r * 0.15, -w * 0.3, rim), (0.0, -w * 0.3, rim), (0.0, w * 0.3, rim), (r * 0.55, w * 0.3, rim)], 24, None, axis="x")
    ob = join([t, rm], "tire")
    if rot_axis == "z":
        ob.rotation_euler = (0, 0, math.radians(90))
    elif rot_axis == "y":
        ob.rotation_euler = (0, math.radians(90), 0)
    ob.location = G(*pos)
    activate(ob)
    bpy.ops.object.transform_apply(location=True, rotation=True)
    return ob


def g_lift():
    reset()
    p = []
    for sx in (-1, 1):
        x = sx * 2.0
        p.append(B((0.55, 0.02, 0.6), (x, 0.01, 0), "metal_dark"))
        p.append(B((0.32, 2.9, 0.32), (x, 1.47, 0), "metal_blue", bevel=0.02))
        p.append(B((0.12, 2.6, 0.08), (x - sx * 0.17, 1.4, 0), "metal_dark"))
        p.append(C(0.05, 1.2, (x + sx * 0.12, 0.7, 0.18), "steel"))
        # carrello e bracci con tamponi
        p.append(B((0.24, 0.35, 0.3), (x - sx * 0.25, 0.42, 0), "metal_blue", bevel=0.015))
        for sz in (-1, 1):
            ang = sx * sz * 32
            ln = 1.2
            mid = (x - sx * 0.35 - sx * math.cos(math.radians(32)) * ln / 2, 0.34, sz * math.sin(math.radians(32)) * ln / 2)
            p.append(B((0.12, 0.08, ln), mid, "yellow", rot=(0, ang + sx * 90 - sx * 90 * 0, 0)))
            px = x - sx * 0.35 - sx * math.cos(math.radians(32)) * ln
            pz = sz * math.sin(math.radians(32)) * ln
            p.append(C(0.07, 0.06, (px, 0.41, pz), "rubber"))
    # pedana di collegamento a pavimento (ponte senza traversa in alto)
    p.append(B((3.6, 0.03, 0.3), (0, 0.015, -0.45), "metal_dark", bevel=0.01))
    # centralina oleodinamica
    p.append(C(0.12, 0.4, (2.35, 1.3, -0.2), "metal_dark", axis="y"))
    p.append(B((0.25, 0.35, 0.18), (2.35, 0.9, -0.2), "metal_gray"))
    p.append(B((0.12, 0.16, 0.02), (2.0, 1.2, 0.17), "white"))
    save_prop("lift", [_finish_prop("lift", p)])


def g_chest():
    reset()
    p = [B((1.0, 0.95, 0.5), (0, 0.55, 0), "metal_red", bevel=0.02)]
    hs = [0.12, 0.12, 0.12, 0.15, 0.18, 0.18]
    y = 1.0
    for h in hs:
        y -= h
        p.append(B((0.94, h - 0.015, 0.02), (0, y + h / 2, 0.255), "metal_red", bevel=0.004))
        p.append(B((0.6, 0.018, 0.03), (0, y + h - 0.035, 0.28), "steel", bevel=0.006))
    # cassettiera superiore con coperchio
    p.append(B((0.98, 0.4, 0.46), (0, 1.25, -0.01), "metal_red", bevel=0.02))
    p.append(B((1.0, 0.05, 0.48), (0, 1.47, -0.01), "metal_red", bevel=0.015))
    for k in range(3):
        p.append(B((0.92, 0.1, 0.02), (0, 1.12 + k * 0.12, 0.225), "metal_red", bevel=0.004))
        p.append(B((0.5, 0.015, 0.02), (0, 1.15 + k * 0.12, 0.24), "steel", bevel=0.005))
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.append(C(0.05, 0.04, (sx * 0.42, 0.05, sz * 0.18), "rubber", axis="x", seg=14))
        p.append(B((0.03, 0.03, 0.4), (sx * 0.52, 0.85, 0), "steel", bevel=0.008))
    save_prop("chest", [_finish_prop("chest", p)])


def g_bench():
    reset()
    p = [B((2.4, 0.06, 0.8), (0, 0.9, 0), "wood", bevel=0.01)]
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.append(B((0.06, 0.88, 0.06), (sx * 1.15, 0.44, sz * 0.35), "metal_dark", bevel=0.005))
    p.append(B((2.3, 0.03, 0.7), (0, 0.18, 0), "metal_gray"))
    # cassettiera sotto il piano
    p.append(B((0.55, 0.55, 0.7), (-0.85, 0.55, 0), "metal_gray", bevel=0.01))
    for k in range(3):
        p.append(B((0.5, 0.15, 0.02), (-0.85, 0.37 + k * 0.17, 0.36), "metal_gray", bevel=0.004))
        p.append(B((0.25, 0.015, 0.02), (-0.85, 0.42 + k * 0.17, 0.38), "steel", bevel=0.005))
    # pannello forato con attrezzi
    p.append(B((2.4, 1.1, 0.03), (0, 1.55, -0.39), "board", bevel=0.005))
    cols = ["metal_red", "metal_blue", "yellow", "green", "metal_dark"]
    for i in range(7):
        p.append(B((0.04, 0.32 + (i % 3) * 0.06, 0.03), (-1.0 + i * 0.14, 1.55, -0.36), cols[i % 5], rot=(0, 0, (i - 3) * 4), bevel=0.008))
    for i in range(5):
        p.append(B((0.05, 0.25, 0.015), (0.2 + i * 0.12, 1.6, -0.36), "steel", rot=(0, 0, 12), bevel=0.006))
    p.append(B((0.45, 0.04, 0.04), (0.95, 1.85, -0.35), "metal_dark"))
    for i in range(4):
        p.append(C(0.035, 0.03, (0.8 + i * 0.1, 1.8, -0.34), "metal_red", axis="z", seg=12))
    # morsa
    p.append(B((0.2, 0.08, 0.3), (0.95, 0.97, 0.25), "metal_blue", bevel=0.01))
    p.append(B((0.2, 0.14, 0.06), (0.95, 1.07, 0.15), "metal_blue", bevel=0.01))
    p.append(B((0.2, 0.14, 0.06), (0.95, 1.07, 0.33), "metal_blue", bevel=0.01))
    p.append(C(0.015, 0.3, (0.95, 1.05, 0.48), "steel", axis="z", seg=10))
    # lampada orientabile
    p.append(C(0.015, 0.5, (-1.05, 1.18, -0.2), "metal_dark", seg=8))
    p.append(C(0.08, 0.1, (-0.95, 1.42, -0.1), "metal_red", seg=16))
    lamp = C(0.06, 0.01, (-0.95, 1.36, -0.1), "lamp", seg=16)
    # piccoli oggetti: telaio smontato e scatola dei pezzi
    p.append(B((0.5, 0.03, 0.25), (-0.2, 0.95, 0.1), "metal_dark"))
    p.append(B((0.35, 0.1, 0.22), (0.4, 0.98, 0.12), "plastic_blue", bevel=0.01))
    save_prop("bench", [_finish_prop("bench", p + [lamp])])


def g_changer():
    reset()
    p = [B((0.85, 0.75, 0.95), (0, 0.38, 0), "metal_red", bevel=0.04)]
    p.append(C(0.32, 0.05, (0, 0.78, 0.05), "metal_gray", seg=32))
    for k in range(4):
        a = math.pi / 2 * k
        p.append(B((0.06, 0.06, 0.14), (math.cos(a) * 0.25, 0.83, 0.05 + math.sin(a) * 0.25), "steel", rot=(0, math.degrees(a), 0)))
    p.append(tire_m((0, 0.92, 0.05), 0.3, 0.2, rot_axis="y"))
    p.append(B((0.14, 1.2, 0.14), (0, 1.35, -0.42), "metal_red", bevel=0.02))
    p.append(B((0.1, 0.1, 0.5), (0, 1.9, -0.2), "metal_dark", bevel=0.01))
    p.append(B((0.08, 0.3, 0.08), (0, 1.75, 0.05), "metal_dark", bevel=0.01))
    p.append(B((0.12, 0.08, 0.16), (0, 1.58, 0.05), "steel", bevel=0.01))
    # stallonatore sul fianco
    p.append(B((0.6, 0.06, 0.06), (0.62, 0.55, 0.0), "metal_dark", rot=(0, 0, 25)))
    p.append(B((0.04, 0.2, 0.25), (0.9, 0.42, 0.0), "steel", bevel=0.01))
    for k in range(3):
        p.append(B((0.1, 0.03, 0.12), (-0.2 + k * 0.2, 0.06, 0.5), "metal_dark", bevel=0.008))
    p.append(C(0.05, 0.03, (0.35, 0.65, 0.48), "white", axis="z", seg=16))
    save_prop("changer", [_finish_prop("changer", p)])


def g_balancer():
    reset()
    p = [B((0.75, 0.85, 0.6), (0, 0.43, 0), "metal_gray", bevel=0.03)]
    p.append(B((0.7, 0.35, 0.12), (0, 1.1, -0.25), "metal_dark", rot=(-15, 0, 0), bevel=0.02))
    p.append(B((0.5, 0.22, 0.02), (0, 1.12, -0.18), "screen", rot=(-15, 0, 0)))
    p.append(C(0.035, 0.5, (-0.6, 0.65, 0), "steel", axis="x", seg=14))
    p.append(tire_m((-0.75, 0.65, 0), 0.3, 0.2))
    hood = lathe("hood", [(0.42, -0.15, "metal_red"), (0.42, 0.15, "metal_red"), (0.4, 0.15, "metal_red"), (0.4, -0.15, "metal_red")], 32, None, axis="x", center=(-0.75, 0.65, 0))
    cut = B((1, 1, 2), (-0.75, 0.25, 0), "metal_red", bevel=0)
    boolean(hood, cut)
    p.append(hood)
    save_prop("balancer", [_finish_prop("balancer", p)])


def g_compressor():
    reset()
    p = [lathe("tank", [(0.0, -0.6, "metal_red"), (0.18, -0.58, "metal_red"), (0.23, -0.5, "metal_red"), (0.23, 0.5, "metal_red"),
                         (0.18, 0.58, "metal_red"), (0.0, 0.6, "metal_red")], 28, None, axis="x", center=(0, 0.33, 0))]
    p.append(C(0.12, 0.3, (-0.15, 0.68, 0), "metal_dark", axis="x"))
    p.append(B((0.25, 0.25, 0.08), (0.2, 0.68, 0.1), "metal_red", bevel=0.02))
    p.append(C(0.05, 0.02, (0.4, 0.6, 0.15), "white", axis="z", seg=16))
    for sx in (-1, 1):
        p.append(C(0.09, 0.05, (sx * 0.35, 0.09, 0.2), "rubber", axis="z", seg=16))
        p.append(B((0.06, 0.12, 0.35), (sx * 0.35, 0.12, 0), "metal_dark"))
    p.append(B((0.03, 0.03, 0.5), (-0.62, 0.65, 0), "steel", rot=(0, 90, 0)))
    for k in range(10):
        a = k * 0.8
        p.append(C(0.012, 0.09, (0.75 + math.cos(a) * 0.12, 0.02 + k * 0.012, math.sin(a) * 0.12), "yellow", axis="x", seg=6))
    save_prop("compressor", [_finish_prop("compressor", p)])


def g_jack():
    reset()
    p = [B((0.3, 0.12, 0.8), (0, 0.11, 0), "metal_red", bevel=0.015)]
    for sx in (-1, 1):
        p.append(C(0.05, 0.04, (sx * 0.17, 0.05, -0.3), "metal_dark", axis="x", seg=14))
        p.append(C(0.06, 0.05, (sx * 0.12, 0.06, 0.32), "metal_dark", axis="x", seg=14))
    p.append(B((0.12, 0.08, 0.5), (0, 0.22, -0.2), "metal_red", rot=(15, 0, 0), bevel=0.01))
    p.append(C(0.07, 0.04, (0, 0.32, -0.42), "metal_dark", seg=16))
    p.append(C(0.02, 1.0, (0, 0.55, 0.75), "steel", axis="z", seg=8))
    jack = _finish_prop("jack", p)
    # il manico va inclinato
    save_prop("jack", [jack])


def g_cart():
    reset()
    p = []
    for y in (0.15, 0.5, 0.85):
        p.append(B((0.7, 0.03, 0.45), (0, y, 0), "metal_blue", bevel=0.005))
        for sx in (-1, 1):
            p.append(B((0.02, 0.06, 0.45), (sx * 0.35, y + 0.03, 0), "metal_blue"))
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.append(C(0.012, 0.85, (sx * 0.34, 0.47, sz * 0.21), "steel", seg=8))
            p.append(C(0.04, 0.03, (sx * 0.3, 0.04, sz * 0.18), "rubber", axis="x", seg=12))
    p.append(B((0.2, 0.08, 0.12), (0.15, 0.9, 0.05), "metal_red", bevel=0.01))
    for i in range(5):
        p.append(C(0.02, 0.06, (-0.2 + i * 0.05, 0.53, 0.0), "steel", seg=8))
    save_prop("cart", [_finish_prop("cart", p)])


def g_wrench():
    reset()
    p = [B((0.08, 0.16, 0.06), (0, 0.08, 0), "metal_dark", bevel=0.01), B((0.1, 0.07, 0.22), (0, 0.17, -0.06), "yellow", bevel=0.015)]
    p.append(C(0.025, 0.08, (0, 0.17, -0.2), "steel", axis="z", seg=10))
    save_prop("wrench", [_finish_prop("wrench", p)])


def g_rack():
    reset()
    p = []
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.append(B((0.06, 2.0, 0.06), (sx * 1.2, 1.0, sz * 0.3), "metal_blue"))
    for y in (0.15, 1.05):
        for sz in (-1, 1):
            p.append(B((2.45, 0.08, 0.05), (0, y, sz * 0.3), "yellow"))
    for lvl, y in enumerate((0.19, 1.09)):
        for k in range(6):
            p.append(tire_m((-1.0 + k * 0.4, y + 0.31, 0), 0.31, 0.21, rim="steel" if (k + lvl) % 2 else "metal_gray"))
    save_prop("rack", [_finish_prop("rack", p)])


def g_lockers():
    reset()
    p = []
    for i in range(4):
        x = -0.6 + i * 0.4
        p.append(B((0.39, 1.85, 0.5), (x, 0.93, 0), "metal_gray", bevel=0.01))
        for k in range(4):
            p.append(B((0.22, 0.015, 0.01), (x, 1.6 + k * 0.04, 0.255), "metal_dark"))
        p.append(B((0.02, 0.15, 0.03), (x + 0.13, 1.0, 0.26), "steel", bevel=0.005))
    save_prop("lockers", [_finish_prop("lockers", p)])


def g_shelf():
    reset()
    p = []
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.append(B((0.04, 2.0, 0.04), (sx * 0.9, 1.0, sz * 0.25), "metal_gray"))
    for y in (0.1, 0.6, 1.1, 1.6):
        p.append(B((1.85, 0.03, 0.54), (0, y, 0), "metal_gray"))
    import random
    rnd = random.Random(4)
    for y in (0.12, 0.62, 1.12, 1.62):
        x = -0.8
        while x < 0.7:
            w = rnd.uniform(0.25, 0.45)
            h = rnd.uniform(0.18, 0.4)
            p.append(B((w, h, 0.42), (x + w / 2, y + 0.015 + h / 2, 0), "cardboard" if rnd.random() < 0.7 else "plastic_blue", bevel=0.008))
            x += w + 0.04
    save_prop("shelf", [_finish_prop("shelf", p)])


def g_drums():
    reset()
    p = []
    mats = ["metal_blue", "green", "metal_red"]
    for i in range(3):
        x = -0.65 + i * 0.65
        m = mats[i]
        p.append(lathe("drum", [(0.0, 0.0, m), (0.29, 0.0, m), (0.3, 0.03, m), (0.3, 0.3, m), (0.31, 0.32, m), (0.3, 0.34, m), (0.3, 0.6, m),
                                 (0.31, 0.62, m), (0.3, 0.64, m), (0.3, 0.88, m), (0.28, 0.9, m), (0.0, 0.9, m)], 28, None, axis="y", center=(x, 0, 0)))
        p.append(C(0.04, 0.02, (x + 0.15, 0.905, 0.05), "metal_dark", seg=12))
    save_prop("drums", [_finish_prop("drums", p)])


def g_booth():
    """Cabina di verniciatura 4,5 x 7,2 m senza tetto (si vede dall'alto)."""
    reset()
    w, d, h = 4.5, 7.2, 2.8
    p = []
    for sx in (-1, 1):
        for sz in (-1, 0, 1):
            p.append(B((0.12, h, 0.12), (sx * w / 2, h / 2, sz * d / 2), "white", bevel=0.01))
        p.append(B((0.14, 0.14, d), (sx * w / 2, h, 0), "white", bevel=0.01))
    for sz in (-1, 1):
        p.append(B((w, 0.14, 0.14), (0, h, sz * d / 2), "white", bevel=0.01))
    # parete di fondo con i filtri di aspirazione
    p.append(B((w - 0.1, h - 0.1, 0.08), (0, h / 2, -d / 2 + 0.02), "metal_gray"))
    for i in range(3):
        for j in range(2):
            p.append(B((1.2, 0.9, 0.04), (-1.4 + i * 1.4, 0.7 + j * 1.1, -d / 2 + 0.08), "metal_dark", bevel=0.01))
    p.append(B((1.0, 0.6, 1.2), (0, h + 0.25, -d / 2 - 0.4), "metal_gray", bevel=0.02))
    # plafoniere sulle pareti
    lamps = []
    for sx in (-1, 1):
        for sz in (-1, 0, 1):
            lamps.append(B((0.06, 1.3, 0.5), (sx * (w / 2 - 0.08), 1.6, sz * 2.3), "lamp", bevel=0.005))
    frame = _finish_prop("booth", p + lamps)
    glass = []
    for sx in (-1, 1):
        glass.append(B((0.02, h - 0.2, d - 0.2), (sx * w / 2, h / 2, 0), "glass", bevel=0.0))
    gl = _finish_prop("glass", glass)
    save_prop("booth", [frame, gl])


def g_door():
    reset()
    w = 4.8
    p = []
    for sx in (-1, 1):
        p.append(B((0.15, 3.2, 0.2), (sx * (w / 2 + 0.07), 1.6, 0), "metal_dark", bevel=0.01))
    p.append(B((w + 0.5, 0.55, 0.55), (0, 3.4, 0), "metal_gray", bevel=0.03))
    save_prop("door_frame", [_finish_prop("door_frame", p)])
    reset()
    s = []
    for k in range(16):
        s.append(B((w, 0.18, 0.04), (0, 0.1 + k * 0.19, 0), "metal_gray" if k % 2 else "white", bevel=0.02))
    s.append(B((w, 0.08, 0.06), (0, 0.04, 0.0), "rubber", bevel=0.01))
    save_prop("door_slats", [_finish_prop("door_slats", s)])


GARAGE = [g_lift, g_chest, g_bench, g_changer, g_balancer, g_compressor, g_jack, g_cart, g_wrench, g_rack,
          g_lockers, g_shelf, g_drums, g_booth, g_door]


# ---------------------------------------------------------------- avvio

def want(i):
    return (ONLY == "" or ONLY in i) and not ONLY.startswith("garage")


for s in SPECS["bodies"]:
    if want(s["id"]):
        body(s)
for s in SPECS["wings"]:
    if want(s["id"]):
        wing(s)
for s in SPECS["tires"]:
    if want(s["id"]):
        tire(s)
for s in SPECS["rollers"]:
    if want(s["id"]):
        roller(s)
for s in SPECS["chassis"]:
    if want(s["id"]):
        chassis(s)
if ONLY.startswith("garage"):
    for fn in GARAGE:
        if ONLY == "garage" or ONLY[7:] in fn.__name__:
            fn()
print("FATTO")
