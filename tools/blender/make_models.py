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
# Superficie unica scolpita per linee longitudinali, come nei prototipi da gara:
#   dorso -> spalla dell'abitacolo -> valle -> cresta del parafango -> fianco -> fondo.
# Ogni linea è una curva lungo z; le sezioni si uniscono in una gabbia di quadrilateri che poi
# si suddivide, con spigoli vivi solo dove servono. Passaruota, prese e feritoie sono scavati.
# Coordinate Godot relative al piano del telaio; muso a z = -HALF.

HALF = 0.735
BOTTOM = 0.03      # la scocca appoggia sul telaio: i fianchi della vasca restano in vista
WX = 0.45
WZ = 0.41
WY = 0.035

# stazioni (zn): muso, ..., ruota anteriore a -0.56, centro, ruota posteriore a 0.56, coda
ZN = [-1.0, -0.95, -0.84, -0.7, -0.56, -0.4, -0.2, 0.0, 0.2, 0.4, 0.56, 0.72, 0.88, 1.0]

# spine: altezza del dorso; pod: mezza larghezza dell'abitacolo; ps: altezza della spalla;
# val: altezza della valle; fen: altezza della cresta; out: mezza larghezza esterna; fw: larghezza del parafango
DESIGNS = {
    "bo_wedge": {   # prototipo a cuneo: creste tese, coda alta e tronca
        "spine": [.058, .068, .085, .105, .125, .15, .185, .205, .212, .208, .202, .196, .19, .184],
        "pod":   [.10, .11, .12, .13, .135, .14, .15, .155, .15, .14, .13, .12, .12, .12],
        "ps":    [.055, .064, .08, .098, .116, .138, .166, .184, .19, .187, .182, .178, .174, .168],
        "val":   [.05, .057, .068, .08, .09, .096, .1, .108, .12, .135, .148, .156, .16, .158],
        "fen":   [.055, .075, .135, .195, .218, .2, .15, .126, .15, .205, .226, .218, .198, .18],
        "out":   [.36, .42, .475, .498, .503, .498, .45, .415, .43, .492, .505, .505, .498, .48],
        "fw":    [.12, .13, .14, .145, .145, .14, .13, .12, .13, .145, .15, .15, .145, .14],
        "crease": [.55, .75], "canopy": [-.02, .30, .125, .062], "skirt": True, "style": "proto", "number": True, "scoop": True, "fins": False, "strakes": 4, "lip": True,
    },
    "bo_classic": {   # GT tonda anni '70: fianchi morbidi, codino rialzato
        "spine": [.075, .095, .12, .138, .15, .172, .215, .228, .222, .205, .188, .176, .18, .198],
        "pod":   [.16, .17, .175, .175, .17, .17, .18, .185, .18, .17, .165, .165, .17, .17],
        "ps":    [.07, .088, .11, .126, .136, .15, .18, .192, .188, .176, .168, .165, .172, .192],
        "val":   [.066, .082, .1, .112, .12, .124, .132, .138, .142, .148, .152, .155, .166, .188],
        "fen":   [.07, .1, .155, .2, .216, .205, .172, .158, .172, .208, .224, .214, .196, .192],
        "out":   [.34, .4, .46, .492, .5, .495, .465, .452, .465, .498, .508, .5, .47, .43],
        "fw":    [.13, .14, .15, .155, .155, .15, .145, .14, .145, .155, .16, .155, .15, .14],
        "crease": [.0, .12], "canopy": [.0, .34, .155, .07], "skirt": False, "style": "gt", "number": True, "scoop": False, "fins": False, "strakes": 0, "lip": False,
    },
    "bo_drop": {   # goccia da record: coda lunga che si chiude, parafanghi raccordati
        "spine": [.065, .09, .13, .165, .195, .225, .242, .238, .222, .2, .178, .152, .122, .098],
        "pod":   [.12, .14, .16, .175, .185, .19, .19, .18, .165, .15, .135, .12, .1, .08],
        "ps":    [.062, .083, .115, .143, .168, .19, .203, .2, .187, .17, .152, .132, .108, .09],
        "val":   [.06, .076, .098, .116, .13, .14, .146, .146, .144, .14, .134, .12, .102, .086],
        "fen":   [.062, .09, .15, .195, .213, .203, .176, .164, .176, .205, .216, .192, .14, .095],
        "out":   [.27, .35, .44, .486, .498, .495, .47, .46, .47, .495, .5, .478, .4, .3],
        "fw":    [.1, .12, .145, .155, .155, .15, .145, .14, .145, .155, .155, .15, .13, .1],
        "crease": [.0, .05], "canopy": [-.18, .36, .14, .062], "skirt": False, "style": "record", "number": True, "scoop": False, "fins": True, "strakes": 0, "lip": False,
    },
    "bo_formula": {   # monoposto: muso ad ago, ruote anteriori scoperte, pance e cofano motore stretto
        "spine": [.05, .06, .078, .095, .112, .14, .18, .215, .25, .24, .222, .2, .18, .165],
        "pod":   [.045, .05, .06, .07, .08, .095, .11, .11, .085, .075, .07, .07, .07, .07],
        "ps":    [.044, .052, .066, .08, .094, .115, .142, .155, .165, .165, .16, .152, .145, .138],
        "val":   [.04, .045, .052, .06, .066, .076, .094, .104, .112, .12, .128, .132, .13, .126],
        "fen":   [.038, .042, .048, .054, .06, .085, .13, .138, .142, .19, .218, .212, .19, .17],
        "out":   [.075, .085, .1, .118, .135, .22, .385, .41, .43, .49, .502, .502, .49, .46],
        "fw":    [.018, .02, .024, .028, .032, .08, .17, .17, .17, .16, .15, .15, .15, .14],
        "crease": [.4, .7], "canopy": [-.12, .2, .078, .05], "skirt": True, "style": "formula", "number": True, "scoop": False, "fins": True, "strakes": 4, "lip": False,
        "front_wing": True,
    },
    "bo_shield": {   # fuoristrada corazzato: volumi piatti, parafanghi squadrati
        "spine": [.13, .142, .155, .165, .172, .19, .255, .272, .274, .272, .262, .225, .216, .208],
        "pod":   [.2, .21, .215, .215, .215, .215, .215, .22, .22, .22, .215, .21, .21, .21],
        "ps":    [.128, .14, .152, .162, .168, .182, .236, .256, .258, .256, .247, .216, .21, .202],
        "val":   [.122, .13, .138, .142, .145, .15, .155, .16, .162, .164, .168, .176, .182, .182],
        "fen":   [.13, .155, .195, .222, .228, .222, .19, .184, .19, .224, .232, .23, .22, .208],
        "out":   [.44, .475, .502, .51, .51, .51, .485, .478, .485, .51, .512, .512, .505, .49],
        "fw":    [.16, .165, .17, .17, .17, .17, .15, .145, .15, .17, .17, .17, .17, .165],
        "crease": [.85, .9], "canopy": None, "skirt": True, "style": "rally", "number": True, "scoop": True, "fins": False, "strakes": 0, "lip": True,
    },
    "bo_diffuser": {   # prototipo rasoterra: abitacolo a bolla, fianchi scavati, pinna centrale
        "spine": [.045, .052, .064, .078, .094, .12, .155, .172, .178, .17, .158, .146, .136, .128],
        "pod":   [.08, .085, .09, .1, .11, .12, .125, .125, .115, .1, .085, .075, .07, .07],
        "ps":    [.043, .05, .06, .072, .086, .106, .134, .148, .15, .142, .134, .126, .12, .114],
        "val":   [.04, .044, .05, .056, .06, .064, .068, .074, .082, .092, .1, .106, .108, .106],
        "fen":   [.046, .066, .13, .19, .212, .19, .126, .096, .12, .195, .218, .21, .186, .16],
        "out":   [.43, .468, .495, .505, .507, .498, .42, .365, .4, .49, .508, .51, .51, .505],
        "fw":    [.13, .14, .145, .148, .148, .14, .12, .105, .12, .145, .15, .15, .15, .145],
        "crease": [.5, .85], "canopy": [-.04, .27, .112, .056], "skirt": True, "style": "proto", "number": True, "scoop": False, "fins": True, "strakes": 6, "lip": True,
        "sharkfin": True,
    },
}


def _hermite(ys, zn):
    """Curva morbida per i valori ys sulle stazioni ZN, senza sbalzi (pendenze limitate)."""
    k = 0
    while k < len(ZN) - 2 and zn > ZN[k + 1]:
        k += 1

    def slope(i):
        if i == 0 or i == len(ZN) - 1:
            return 0.0 if i else (ys[1] - ys[0]) / (ZN[1] - ZN[0])
        a = (ys[i] - ys[i - 1]) / (ZN[i] - ZN[i - 1])
        b = (ys[i + 1] - ys[i]) / (ZN[i + 1] - ZN[i])
        return 0.0 if a * b <= 0 else 2 * a * b / (a + b)
    h = ZN[k + 1] - ZN[k]
    t = (zn - ZN[k]) / h
    return ((2 * t ** 3 - 3 * t * t + 1) * ys[k] + (t ** 3 - 2 * t * t + t) * h * slope(k)
            + (-2 * t ** 3 + 3 * t * t) * ys[k + 1] + (t ** 3 - t * t) * h * slope(k + 1))


def sculpt(d, nz=18):
    """Solido chiuso della carrozzeria dalle linee del disegno."""
    bm = bmesh.new()
    cl = bm.edges.layers.float.new("crease_edge")
    rings = []
    for s in range(nz + 1):
        zn = -1 + 2 * s / nz
        v = {k: _hermite(d[k], zn) for k in ("spine", "pod", "ps", "val", "fen", "out", "fw")}
        z = zn * HALF
        fo = v["out"] - 0.032
        fi = v["out"] - v["fw"]
        pw = min(v["pod"], fi - 0.02)
        half = [(0.0, v["spine"]), (pw * 0.6, v["spine"] - (v["spine"] - v["ps"]) * 0.3), (pw, v["ps"]),
                ((pw + fi) / 2, v["val"]), (fi, max(v["val"], v["fen"] - 0.022)), ((fi + fo) / 2, v["fen"]),
                (fo, v["fen"] - 0.014), (v["out"], BOTTOM + (v["fen"] - BOTTOM) * 0.52), (v["out"] * 0.985, BOTTOM)]
        pts = [(-x, y) for x, y in reversed(half[1:])] + half
        rings.append([bm.verts.new(G(x, y, z)) for x, y in pts])
    n = len(rings[0])
    mid = n // 2
    for s in range(nz):
        a, b = rings[s], rings[s + 1]
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    caps = [bm.faces.new(list(reversed(rings[0]))), bm.faces.new(rings[-1])]
    c_pod, c_fen = d["crease"]
    for s in range(nz):
        for off, c in ((2, c_pod), (6, c_fen), (8, 1.0)):
            for i in (mid - off, mid + off):
                bm.edges.get((rings[s][i], rings[s + 1][i]))[cl] = c
    for f in caps:
        for e in f.edges:
            e[cl] = 0.8
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = new_obj("shell", bm, ["paint"])
    md = ob.modifiers.new("sub", "SUBSURF")
    md.levels = 2
    apply_mods(ob)
    outward(ob)
    return ob


def _bvh(ob):
    return BVHTree.FromObject(ob, bpy.context.evaluated_depsgraph_get())


def surface_at(ob, x, z, from_side=0.0, y=None):
    """Punto e normale della scocca (Godot) sotto (x, z) dall'alto, o dal fianco se from_side != 0."""
    tree = _bvh(ob)
    if from_side == 0.0:
        hit = tree.ray_cast(G(x, 1.0, z), G(0, -1, 0))
    else:
        hit = tree.ray_cast(G(from_side * 2.0, y, z), G(-from_side, 0, 0))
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
    yb = (hint - n * hint.dot(n)).normalized()
    xb = yb.cross(n)
    ob.matrix_world = Matrix.Translation(G(*pos) - n * sink) @ Matrix((xb, yb, n)).transposed().to_4x4()
    activate(ob)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return ob


def cut_on(shell, size, x, z, m="trim"):
    h = surface_at(shell, x, z)
    if h and h[1][1] > 0.3:
        boolean(shell, oriented_box("cut", size, h[0], h[1], m))


def dome(name, center, r, m, e=1.0, rear=1.0, seg=20, rings=12):
    """Mezza bolla (solo la parte sopra il centro)."""
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=rings, radius=1.0)
    for v in bm.verts:
        x, y, z = v.co.x, max(v.co.z, -0.15), -v.co.y
        z *= rear if z > 0 else 1.0
        # parabrezza inclinato: davanti la bolla sale più piano
        y *= 1.0 - 0.18 * max(0.0, -z)
        v.co = G(center[0] + x * r[0], center[1] + y * r[1], center[2] + z * r[2])
    ob = new_obj(name, bm, [m])
    outward(ob)
    return ob


def body(spec):
    reset()
    bid = spec["id"]
    d = DESIGNS[bid]
    shell = sculpt(d)
    ex = []
    # passaruota: il taglio entra solo fino alla vasca
    for sz in (-1, 1):
        for sx in (-1, 1):
            boolean(shell, cyl("arch", 0.16, 0.4, (sx * 0.57, WY, sz * WZ), "trim", axis="x", seg=40))
    # fessure dei pannelli (cofano, abitacolo, cofano motore)
    for zn in (-0.36, 0.34):
        z = zn * HALF
        pts = [surface_at(shell, x * 0.02, z) for x in range(-20, 21)]
        # una lama sottile che segue il profilo: si taglia con un nastro
        bm = bmesh.new()
        rows = []
        for a in pts:
            if a is None:
                continue
            (x, y, _), _n = a
            rows.append([bm.verts.new(G(x, y + dy, z + dz)) for dy, dz in ((-0.005, -0.0016), (0.03, -0.0016), (0.03, 0.0016), (-0.005, 0.0016))])
        for a, b in zip(rows, rows[1:]):
            for i in range(4):
                bm.faces.new((a[i], a[(i + 1) % 4], b[(i + 1) % 4], b[i]))
        bm.faces.new(rows[0]); bm.faces.new(list(reversed(rows[-1])))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        boolean(shell, new_obj("seam", bm, ["trim"]))
    st = d["style"]
    # sfoghi sopra i passaruota e griglie
    if st in ("proto", "rally"):
        for sx in (-1, 1):
            for k in range(4):
                cut_on(shell, (0.075, 0.03, 0.011), sx * 0.425, (-0.56 * HALF) - 0.035 + k * 0.023)
    n_l = {"proto": 6, "gt": 7, "record": 4, "formula": 0, "rally": 5}[st]
    for k in range(n_l):
        cut_on(shell, (0.2 - k * 0.008, 0.026, 0.01), 0.0, HALF * 0.46 + k * 0.026)
    if st in ("gt", "rally"):
        for sx in (-1, 1):
            cut_on(shell, (0.07, 0.03, 0.022), sx * 0.19, -HALF * 0.5)
    # prese d'aria sui fianchi, con lamelle
    for sx in (-1, 1):
        z = -0.02 if st != "formula" else -0.16
        h = surface_at(shell, 0, z, from_side=sx, y=0.085)
        if h:
            (px, py, pz), _n = h
            boolean(shell, box("intake", (0.07, 0.042, 0.15), (px, 0.085, pz), "trim", rot=(0, 0, 0), bevel=0.008))
            for k in range(3):
                ex.append(box("slat", (0.004, 0.038, 0.012), (px - sx * 0.016, 0.085, pz - 0.045 + k * 0.045), "paint_dark", rot=(0, sx * 35, 0)))
    # muso: bocca con griglia
    yn = d["spine"][0]
    if st != "formula":
        wn = d["out"][0]
        hh = max(0.016, (yn - BOTTOM) * 0.5)
        boolean(shell, box("mouth", (wn * 1.15, hh, 0.07), (0, BOTTOM + (yn - BOTTOM) * 0.46, -HALF), "trim", bevel=0.004))
        for k in range(9):
            ex.append(box("bar", (0.004, hh, 0.006), ((k - 4) * wn * 0.125, BOTTOM + (yn - BOTTOM) * 0.46, -HALF + 0.018), "chrome"))
    # gruppi ottici: nicchia nera, anello cromato e lente
    lx = {"proto": 0.40, "gt": 0.36, "record": 0.36, "rally": 0.40}.get(st)
    if lx:
        for sx in (-1, 1):
            lz = -HALF * 0.885
            h = surface_at(shell, sx * lx, lz)
            if h:
                p, nn = h
                boolean(shell, oriented_box("hole", (0.088, 0.03, 0.06), p, nn, "trim"))
                for k in (-1, 1):
                    q = (p[0] + k * 0.021, p[1], p[2])
                    for r, t, m, sk in ((0.0185, 0.012, "chrome", 0.009), (0.0145, 0.014, "light_head", 0.007)):
                        c = cyl("lamp", r, t, (0, 0, 0), m, seg=20)
                        nb = Vector(G(*nn)).normalized()
                        c.matrix_world = Matrix.Translation(G(*q) - nb * sk) @ nb.to_track_quat("Z", "Y").to_matrix().to_4x4()
                        activate(c)
                        bpy.ops.object.transform_apply(location=True, rotation=True)
                        ex.append(c)
    # coda: pannello nero con fanali tondi e rete
    yt = min(d["fen"][-1], d["spine"][-1], d["val"][-1], d["ps"][-1])
    wt = d["out"][-1]
    ym = BOTTOM + (yt - BOTTOM) * 0.56
    hr = (yt - BOTTOM) * 0.52
    boolean(shell, box("rear", (wt * 1.72, hr, 0.03), (0, ym, HALF), "trim", bevel=0.004))
    for k in range(13):
        ex.append(box("mesh", (0.003, hr, 0.004), ((k - 6) * wt * 0.08, ym, HALF - 0.011), "frp"))
    for sx in (-1, 1):
        for k in (0, 1):
            r = min(0.021, hr * 0.42)
            x = sx * (wt * 0.74 - k * r * 2.5)
            ex.append(cyl("ring", r, 0.014, (x, ym, HALF - 0.006), "chrome", axis="z", seg=20))
            ex.append(cyl("tail", r * 0.8, 0.018, (x, ym, HALF - 0.005), "light_tail", axis="z", seg=20))
    smooth(shell, 32)
    objs = [shell]
    # abitacolo
    if d["canopy"]:
        cz, cl, cw, ch = d["canopy"]
        h = surface_at(shell, 0, cz * HALF)
        base = h[0][1] - 0.03
        ex.append(dome("frame", (0, base, cz * HALF), (cw * 1.07, ch + 0.022, cl * HALF * 1.05), "trim", rear=1.35))
        can = dome("canopy", (0, base, cz * HALF), (cw, ch + 0.034, cl * HALF), "glass", rear=1.35, seg=28, rings=16)
        smooth(can, 80)
        objs.append(can)
        for sx in (-1, 1):   # montante centrale e specchi
            ex.append(box("mir_arm", (0.05, 0.005, 0.008), (sx * (cw + 0.03), base + 0.045, cz * HALF - cl * HALF * 0.55), "trim"))
            ex.append(box("mirror", (0.034, 0.018, 0.014), (sx * (cw + 0.06), base + 0.05, cz * HALF - cl * HALF * 0.55), "paint", bevel=0.004))
        ex.append(box("wiper", (0.004, 0.003, cl * HALF * 0.5), (0.0, base + (ch + 0.03) * 0.83, cz * HALF - cl * HALF * 0.62), "trim", rot=(-24, 14, 0)))
    else:
        # cabina squadrata: parabrezza, lunotto e finestrini piatti incassati
        for zz, sz, tilt in ((-0.30, 0.10, 52), (0.63, 0.09, -38)):
            h = surface_at(shell, 0, zz * HALF)
            if h:
                ex.append(oriented_box("win", (0.34, 0.008, sz), h[0], h[1], "glass", sink=0.0))
        for sx in (-1, 1):
            for zz, ln in ((-0.02, 0.17), (0.3, 0.17)):
                h = surface_at(shell, 0, zz * HALF, from_side=sx, y=0.225)
                if h:
                    ex.append(oriented_box("win", (ln, 0.006, 0.04), h[0], h[1], "glass", up_hint=(0, 1, 0)))
        # barra fari sul tetto
        ex.append(box("bar", (0.34, 0.01, 0.012), (0, 0.283, -0.11), "trim"))
        for k in range(4):
            ex.append(cyl("roof", 0.02, 0.022, (-0.12 + k * 0.08, 0.298, -0.12), "trim", axis="z", seg=18))
            ex.append(cyl("roofl", 0.016, 0.024, (-0.12 + k * 0.08, 0.298, -0.122), "light_head", axis="z", seg=18))
    # fermi del cofano, presa d'aria a periscopio, perno della carrozzeria
    for sx in (-1, 1):
        for zn in (-0.42, 0.4):
            h = surface_at(shell, sx * 0.2, zn * HALF)
            if h:
                ex.append(cyl("pin", 0.007, 0.01, h[0], "chrome", seg=12))
    if d["scoop"]:
        h = surface_at(shell, 0, HALF * 0.33)
        y = h[0][1]
        ex.append(box("scoop", (0.11, 0.045, 0.17), (0, y + 0.012, HALF * 0.35), "paint", rot=(-7, 0, 0), bevel=0.012))
        ex.append(box("scoop_in", (0.086, 0.026, 0.01), (0, y + 0.02, HALF * 0.35 - 0.083), "trim", rot=(-7, 0, 0), bevel=0.003))
    if d["fins"]:
        for sx in (-1, 1):
            h = surface_at(shell, sx * 0.4, HALF * 0.78)
            if h:
                ex.append(box("fin", (0.008, 0.07, 0.2), (sx * 0.4, h[0][1] + 0.02, HALF * 0.8), "paint", rot=(-9, 0, 0), bevel=0.003))
    if d.get("sharkfin"):
        ex.append(box("shark", (0.008, 0.075, 0.3), (0, 0.185, HALF * 0.6), "paint", rot=(10, 0, 0), bevel=0.003))
    if d.get("front_wing"):
        for k, (y, z, c) in enumerate(((-0.0 + 0.036, -HALF * 0.97, 0.1), (0.058, -HALF * 0.9, 0.06))):
            w = airfoil_mesh("fw", 0.94, c, c * 0.12, "paint" if k == 0 else "paint_dark")
            w.location = G(0, y, z)
            activate(w); bpy.ops.object.transform_apply(location=True)
            ex.append(w)
        for sx in (-1, 1):
            ex.append(box("ep", (0.008, 0.06, 0.16), (sx * 0.475, 0.05, -HALF * 0.94), "paint_dark", bevel=0.003))
            ex.append(box("susp", (0.2, 0.007, 0.012), (sx * 0.24, 0.07, -WZ), "chrome", rot=(0, 0, sx * -6)))
    if d["lip"]:
        ex.append(box("splitter", (d["out"][0] * 2.02, 0.008, 0.1), (0, BOTTOM - 0.003, -HALF + 0.022), "frp", bevel=0.003))
    if d["skirt"]:
        for sx in (-1, 1):
            ex.append(box("skirt", (0.012, 0.014, 0.4), (sx * (min(d["out"][6:9]) - 0.004), BOTTOM + 0.004, 0.0), "frp", bevel=0.003))
    for k in range(d["strakes"]):
        x = -0.26 + 0.52 * (k + 0.5) / d["strakes"]
        ex.append(box("strake", (0.006, 0.032, 0.13), (x, BOTTOM + 0.012, HALF - 0.045), "frp"))
    trim = join(ex, "trim")
    smooth(trim, 35)
    objs.append(trim)
    bake_ao(objs)
    export(os.path.join(OUT, "bodies", bid + ".glb"), objs)
    meta_path = os.path.join(OUT, "bodies", "meta.json")
    meta = json.load(open(meta_path)) if os.path.exists(meta_path) else {}
    tails = {}
    for zn in (0.75, 0.8, 0.85, 0.9):
        h = surface_at(shell, 0.14, zn * HALF)
        tails[str(zn)] = round(h[0][1], 4) if h else 0.15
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
        sweep = 0.0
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
        parts.append(box("bumper", (rx * 1.5, 0.026, 0.03), (0, -0.035, s * (hl - 0.03)), "chassis", bevel=0.01))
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
    """Ponte a forbice incassato nel pavimento: due pedane a filo, niente colonne né bracci
    che urtino la macchina. Accanto, la colonnina dei comandi."""
    reset()
    p = []
    for sx in (-1, 1):
        x = sx * 1.29
        p.append(B((0.72, 0.012, 4.9), (x, 0.004, 0), "metal_dark", bevel=0.0))
        p.append(B((0.62, 0.016, 4.8), (x, 0.006, 0), "metal_gray", bevel=0.0))
        for k in range(24):
            p.append(B((0.56, 0.006, 0.03), (x, 0.016, -2.3 + k * 0.2), "metal_dark", bevel=0.0))
        for sz in (-1, 1):
            for k in range(6):
                p.append(B((0.1, 0.007, 0.12), (x - 0.26 + k * 0.104, 0.0165, sz * 2.36), "yellow" if k % 2 else "metal_dark", bevel=0.0))
    p.append(B((0.34, 1.15, 0.26), (6.2, 0.575, -5.4), "metal_blue", bevel=0.02))
    p.append(B((0.26, 0.3, 0.02), (6.2, 0.95, -5.265), "metal_dark", bevel=0.005))
    for k, m in enumerate(("green", "metal_red", "yellow")):
        p.append(C(0.025, 0.03, (6.12 + k * 0.08, 0.98, -5.25), m, axis="z", seg=12))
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
    """Cabina di verniciatura 4,5 x 7,2 m senza tetto. Ogni lato è un oggetto a parte:
    il gioco nasconde quelli che stanno davanti alla telecamera."""
    reset()
    w, d, h = 4.5, 7.2, 2.8
    objs = []
    for sx, nm in ((-1, "side_l"), (1, "side_r")):
        p = [B((0.12, h, 0.12), (sx * w / 2, h / 2, sz * d / 2), "white") for sz in (-1, 0, 1)]
        p.append(B((0.14, 0.14, d), (sx * w / 2, h, 0), "white"))
        p.append(B((0.1, 0.35, d), (sx * w / 2, 0.18, 0), "white"))
        for sz in (-1, 0, 1):
            p.append(B((0.1, 1.5, 0.62), (sx * (w / 2 - 0.02), 1.6, sz * 2.3), "metal_gray"))
            p.append(B((0.04, 1.36, 0.5), (sx * (w / 2 - 0.08), 1.6, sz * 2.3), "lamp", bevel=0.005))
        p.append(B((0.02, h - 0.4, d - 0.2), (sx * w / 2, h / 2 + 0.15, 0), "glass", bevel=0.0))
        objs.append(_finish_prop(nm, p))
    objs.append(_finish_prop("front", [B((w, 0.14, 0.14), (0, h, d / 2), "white")]))
    p = [B((w, 0.14, 0.14), (0, h, -d / 2), "white"), B((w - 0.1, h - 0.1, 0.08), (0, h / 2, -d / 2 + 0.02), "metal_gray")]
    for i in range(3):
        for j in range(2):
            x, y = -1.4 + i * 1.4, 0.7 + j * 1.1
            p.append(B((1.2, 0.9, 0.04), (x, y, -d / 2 + 0.08), "metal_dark"))
            for k in range(6):
                p.append(B((1.1, 0.03, 0.03), (x, y - 0.36 + k * 0.145, -d / 2 + 0.11), "metal_gray", rot=(35, 0, 0), bevel=0.0))
    p.append(B((1.0, 0.6, 1.2), (0, h + 0.25, -d / 2 - 0.4), "metal_gray", bevel=0.02))
    objs.append(_finish_prop("back", p))
    save_prop("booth", objs)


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


# ---------------------------------------------------------------- banco dell'officina
# Attrezzi in scala con la macchinina vera (1 unità = 100 mm), origine sul piano del tavolo.

def _bench_save(name, parts):
    ob = join(parts, name)
    smooth(ob, 35)
    bake_ao([ob])
    export(os.path.join(OUT, "bench", name + ".glb"), [ob])


def t_multimeter():
    reset()
    p = [B((0.95, 0.42, 1.9), (0, 0.22, 0), "yellow", bevel=0.09), B((0.8, 0.43, 1.72), (0, 0.235, 0), "metal_dark", bevel=0.06)]
    p.append(B((0.66, 0.02, 0.42), (0, 0.455, -0.55), "lcd", bevel=0.01))
    segs = {"7": "abc", "4": "bcfg", "0": "abcdef"}
    pos = {"a": (0, -0.1, 1), "b": (0.05, -0.05, 0), "c": (0.05, 0.05, 0), "d": (0, 0.1, 1), "e": (-0.05, 0.05, 0), "f": (-0.05, -0.05, 0), "g": (0, 0, 1)}
    for i, ch in enumerate("740"):
        for s in segs[ch]:
            x, z, hor = pos[s]
            p.append(B((0.075, 0.004, 0.014) if hor else (0.014, 0.004, 0.075), (-0.17 + i * 0.17 + x, 0.467, -0.55 + z), "trim", bevel=0.0))
    p.append(C(0.27, 0.07, (0, 0.47, 0.12), "metal_dark", seg=40))
    p.append(B((0.07, 0.06, 0.48), (0, 0.52, 0.12), "metal_gray", rot=(0, 35, 0), bevel=0.02))
    for k in range(14):
        a = k * math.tau / 14
        p.append(B((0.012, 0.004, 0.04), (math.sin(a) * 0.33, 0.452, 0.12 + math.cos(a) * 0.33), "white", rot=(0, math.degrees(a), 0), bevel=0.0))
    for x, m in ((-0.24, "trim"), (0, "trim"), (0.24, "metal_red")):
        p.append(C(0.075, 0.05, (x, 0.46, 0.68), m, seg=20))
        p.append(C(0.04, 0.052, (x, 0.462, 0.68), "chrome", seg=16))
    _bench_save("multimeter", p)


def t_solder():
    reset()
    p = [B((1.35, 1.05, 1.5), (0, 0.55, 0), "metal_dark", bevel=0.06), B((1.22, 0.9, 0.03), (0, 0.56, 0.75), "metal_gray", bevel=0.02)]
    p.append(B((0.6, 0.26, 0.02), (-0.2, 0.76, 0.775), "screen", bevel=0.01))
    p.append(C(0.15, 0.12, (0.36, 0.45, 0.8), "trim", axis="z", seg=30))
    p.append(B((0.02, 0.1, 0.02), (0.36, 0.52, 0.865), "white", bevel=0.0))
    p.append(C(0.06, 0.06, (-0.35, 0.32, 0.78), "chrome", axis="z", seg=16))
    for k in range(6):
        p.append(B((0.9, 0.01, 0.03), (0, 1.08, -0.45 + k * 0.14), "trim", bevel=0.0))
    # supporto a molla con lo stilo e spugna
    p.append(B((0.8, 0.12, 1.25), (1.35, 0.06, 0.1), "metal_dark", bevel=0.03))
    p.append(B((0.5, 0.06, 0.4), (1.35, 0.13, 0.45), "sponge", bevel=0.02))
    for k in range(11):
        t = k / 10
        ob = lathe("coil", [(0.16, 0.0, "steel"), (0.175, 0.012, "steel"), (0.16, 0.024, "steel"), (0.145, 0.012, "steel")], 20, None, axis="y")
        ob.rotation_euler = (math.radians(-35), 0, 0)
        ob.location = G(1.35, 0.35 + t * 0.4, -0.3 + t * 0.28)
        activate(ob); bpy.ops.object.transform_apply(location=True, rotation=True)
        p.append(ob)
    iron = [C(0.085, 0.75, (0, 0.95, 0), "metal_blue", seg=20), C(0.1, 0.06, (0, 0.6, 0), "trim", seg=20), C(0.035, 0.5, (0, 0.32, 0), "steel", seg=14), C(0.015, 0.12, (0, 0.04, 0), "chrome", seg=10)]
    i = join(iron, "iron")
    i.rotation_euler = (math.radians(-35), 0, 0)
    i.location = G(1.35, 0.18, -0.42)
    activate(i); bpy.ops.object.transform_apply(location=True, rotation=True)
    p.append(i)
    _bench_save("solder", p)


def t_organizer():
    reset()
    p = [B((3.0, 2.2, 1.1), (0, 1.1, -0.02), "metal_dark", bevel=0.03)]
    cols = ["clear", "clear", "clear", "metal_blue", "clear", "metal_red"]
    for r in range(5):
        for c in range(6):
            x, y = -1.22 + c * 0.488, 0.28 + r * 0.42
            p.append(B((0.455, 0.385, 0.06), (x, y, 0.54), cols[(r * 5 + c * 3) % 6], bevel=0.012))
            p.append(B((0.16, 0.035, 0.07), (x, y - 0.1, 0.59), "white", bevel=0.01))
            p.append(B((0.24, 0.075, 0.005), (x, y + 0.08, 0.573), "white", bevel=0.0))
    _bench_save("organizer", p)


def t_tools():
    """Tappetino con cacciaviti, pinze, taglierino, calibro."""
    reset()
    p = []
    for k, m in enumerate(("metal_red", "yellow", "metal_blue", "green")):
        x = -1.1 + k * 0.28
        p.append(lathe("grip", [(0.0, 0.0, m), (0.06, 0.01, m), (0.075, 0.12, m), (0.055, 0.3, m), (0.075, 0.5, m), (0.06, 0.64, m), (0.03, 0.68, m), (0.0, 0.68, m)], 12, None, axis="y"))
        p[-1].rotation_euler = (math.radians(90), 0, 0)
        p[-1].location = G(x, 0.075, 0.75)
        activate(p[-1]); bpy.ops.object.transform_apply(location=True, rotation=True)
        p.append(C(0.018, 0.85, (x, 0.075, -0.35), "chrome", axis="z", seg=10))
    for sx in (-1, 1):   # pinze
        p.append(B((0.085, 0.09, 0.95), (0.35 + sx * 0.14, 0.07, 0.45), "metal_red", rot=(0, sx * 10, 0), bevel=0.035))
        p.append(B((0.07, 0.07, 0.5), (0.35 + sx * 0.04, 0.07, -0.28), "steel", rot=(0, sx * -5, 0), bevel=0.015))
    p.append(C(0.1, 0.11, (0.35, 0.07, -0.04), "steel", seg=20))
    # calibro
    p.append(B((0.16, 0.035, 2.0), (0.95, 0.03, 0), "steel", bevel=0.006))
    p.append(B((0.3, 0.06, 0.5), (0.99, 0.05, -0.25), "metal_dark", bevel=0.015))
    p.append(B((0.2, 0.01, 0.26), (0.99, 0.085, -0.25), "lcd", bevel=0.0))
    for z in (-0.98, -0.5):
        p.append(B((0.5, 0.03, 0.1), (1.1, 0.03, z), "steel", bevel=0.01))
    # taglierino
    p.append(C(0.045, 0.85, (1.5, 0.05, 0.3), "steel", axis="z", seg=8))
    p.append(B((0.05, 0.008, 0.3), (1.5, 0.05, -0.26), "chrome", bevel=0.0))
    _bench_save("tools", p)


def t_lamp():
    reset()
    p = [C(0.5, 0.09, (0, 0.045, 0), "metal_dark", seg=40), C(0.07, 0.12, (0, 0.14, 0), "steel", seg=16)]
    p.append(B((0.07, 2.2, 0.07), (0, 1.2, -0.28), "metal_gray", rot=(-14, 0, 0), bevel=0.02))
    p.append(C(0.09, 0.16, (0, 2.28, -0.55), "metal_dark", axis="x", seg=20))
    p.append(B((0.07, 0.07, 1.7), (0, 2.5, 0.28), "metal_gray", rot=(-15, 0, 0), bevel=0.02))
    p.append(B((1.5, 0.09, 0.3), (0, 2.68, 1.15), "metal_dark", bevel=0.035))
    p.append(B((1.38, 0.02, 0.2), (0, 2.63, 1.15), "lamp", bevel=0.005))
    _bench_save("lamp", p)


def t_wall():
    """Parete dietro il banco: pannello forato con attrezzi, mensola con scatole, piano di legno."""
    reset()
    import random
    rnd = random.Random(8)
    p = [B((11.6, 3.5, 0.08), (0, 2.1, 0), "metal_gray", bevel=0.01)]
    for x in (-5.8, 5.8):
        p.append(B((0.14, 3.6, 0.16), (x, 2.1, 0), "metal_dark", bevel=0.02))
    for y in (0.35, 3.9):
        p.append(B((11.7, 0.12, 0.16), (0, y, 0), "metal_dark", bevel=0.02))
    for r in range(12):
        for c in range(44):
            p.append(B((0.05, 0.09, 0.004), (-5.6 + c * 0.26, 0.65 + r * 0.27, 0.041), "trim", bevel=0.0))
    for k in range(8):      # chiavi
        L = 0.75 + k * 0.1
        x = -5.1 + k * 0.32
        p.append(B((0.075, L, 0.03), (x, 2.75 - L / 2, 0.1), "steel", bevel=0.01))
        p.append(C(0.095, 0.035, (x, 2.75, 0.1), "steel", axis="z", seg=12))
        p.append(C(0.095, 0.035, (x, 2.75 - L, 0.1), "steel", axis="z", seg=12))
        p.append(C(0.045, 0.04, (x, 2.75, 0.1), "trim", axis="z", seg=6))
    for k in range(6):      # cacciaviti
        x = -2.2 + k * 0.28
        p.append(C(0.07, 0.5, (x, 2.5, 0.13), ["metal_red", "yellow", "metal_blue"][k % 3], seg=10))
        p.append(C(0.02, 0.7, (x, 1.9, 0.13), "chrome", seg=8))
    p.append(B((0.1, 1.3, 0.07), (0.1, 1.95, 0.12), "wood", bevel=0.03)); p.append(B((0.6, 0.2, 0.18), (0.1, 2.6, 0.12), "steel", bevel=0.03))
    for k, r in enumerate((0.32, 0.26)):
        p.append(tire_m((1.1 + k * 0.75, 2.4, 0.18), r, 0.2, rot_axis="z", rim=("yellow", "steel")[k]))
    p.append(B((4.2, 0.07, 0.75), (3.5, 2.0, 0.4), "wood", bevel=0.015))
    x = 1.6
    while x < 5.2:
        w, h = rnd.uniform(0.45, 0.8), rnd.uniform(0.4, 0.95)
        p.append(B((w, h, 0.55), (x + w / 2, 2.04 + h / 2, 0.38), rnd.choice(["cardboard", "cardboard", "metal_blue", "white", "metal_red"]), bevel=0.015))
        p.append(B((w * 0.6, h * 0.3, 0.005), (x + w / 2, 2.04 + h * 0.5, 0.657), "white", bevel=0.0))
        x += w + 0.06
    _bench_save("wall", p)


MATS["lcd"] = ((0.35, 0.42, 0.33, 1), 0.0, 0.25, 0.0)
MATS["clear"] = ((0.55, 0.66, 0.72, 1), 0.0, 0.12, 0.0)
BENCH = [t_multimeter, t_solder, t_organizer, t_tools, t_lamp, t_wall]


# ---------------------------------------------------------------- avvio

def want(i):
    return (ONLY == "" or ONLY in i) and not ONLY.startswith(("garage", "banco"))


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
if ONLY == "" or ONLY.startswith("garage"):
    for fn in GARAGE:
        if ONLY in ("", "garage") or ONLY[7:] in fn.__name__:
            fn()
if ONLY == "" or ONLY.startswith("banco"):
    for fn in BENCH:
        if ONLY in ("", "banco") or ONLY[6:] in fn.__name__:
            fn()
print("FATTO")
