"""Mastro Volt in 3D: il meccanico che fa da guida, con scheletro e animazioni.

Uso (Blender 4.5 o 5.x, senza interfaccia):
  blender --background --factory-startup --python tools/blender/make_mechanic.py -- models/mechanic/mastro_volt.glb [cartella_foto]

Il corpo è fatto di forme (sezioni ellittiche, ellissoidi) unite con un remesh a voxel e lisciate,
poi alleggerito. I pesi dello scheletro e i materiali passano dalle forme di partenza al
corpo unito (ogni forma sa a quale osso appartiene). Ombre dei dettagli cotte nei colori dei vertici.
Coordinate di Blender: z su, il personaggio guarda -y, la sua sinistra è +x. Altezza 1,74 m.

Ossa: hips, spine, chest, neck, head, jaw, lid.L/R (palpebre), brow.L/R (sopracciglia),
shoulder.L/R, upper_arm.L/R, forearm.L/R, hand.L/R, thigh.L/R, shin.L/R, foot.L/R.
Animazioni (azioni): idle, talk, wave, point, present, sad, happy, think, walk, thumbs.
Un modello fatto a mano da un artista può prendere il posto di questo: stesso file, stesse animazioni.
"""

import bpy
import bmesh
import math
import os
import sys
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGV[0] if ARGV else "models/mechanic/mastro_volt.glb"
SHOTS = ARGV[1] if len(ARGV) > 1 else ""
V = Vector

# ---------------------------------------------------------------- scena e materiali


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 24
    sc.render.fps = 30
    sc.world = bpy.data.worlds.new("w")


def lin(hexs):
    """Colore sRGB esadecimale -> lineare (come vuole Blender)."""
    out = []
    for i in (0, 2, 4):
        c = int(hexs[i:i + 2], 16) / 255.0
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return (out[0], out[1], out[2], 1.0)


# nome: (colore, metallo, ruvidità)
MATS = {
    "skin": (lin("e0ab8b"), 0.0, 0.55),
    "lips": (lin("c27f72"), 0.0, 0.5),
    "overall": (lin("1f5bab"), 0.0, 0.8),
    "overall_dark": (lin("174580"), 0.0, 0.85),
    "shirt": (lin("ff8a1f"), 0.0, 0.75),
    "glove": (lin("3a3f47"), 0.0, 0.7),
    "glove_cuff": (lin("ff8a1f"), 0.0, 0.7),
    "boot": (lin("4a3022"), 0.0, 0.5),
    "sole": (lin("1c1a18"), 0.0, 0.9),
    "hair": (lin("b5b8bd"), 0.0, 0.9),
    "mustache": (lin("8f8a84"), 0.0, 0.9),
    "eye_white": (lin("efeae4"), 0.0, 0.15),
    "iris": (lin("3d6f9e"), 0.0, 0.1),
    "pupil": (lin("0b0b0d"), 0.0, 0.05),
    "cap": (lin("ff8a1f"), 0.0, 0.7),
    "cap_dark": (lin("d9661a"), 0.0, 0.7),
    "patch": (lin("f2f2f0"), 0.0, 0.6),
    "bolt": (lin("ffd23f"), 0.0, 0.4),
    "metal": (lin("c8ccd2"), 1.0, 0.25),
    "rag": (lin("d63a2f"), 0.0, 0.95),
}


def mat(name):
    m = bpy.data.materials.get(name)
    if m:
        return m
    col, metal, rough = MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = col
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    m.diffuse_color = col
    return m


def activate(ob):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob


def apply_mods(ob):
    activate(ob)
    for md in list(ob.modifiers):
        bpy.ops.object.modifier_apply(modifier=md.name)


def join(objs, name):
    activate(objs[0])
    for o in objs[1:]:
        o.select_set(True)
    bpy.ops.object.join()
    objs[0].name = name
    objs[0].data.name = name
    return objs[0]


def tris(ob):
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


def new_obj(name, bm, m, weights):
    """weights: lista (per vertice, nell'ordine di creazione) di {osso: peso}."""
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat(m))
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    for i, wd in enumerate(weights):
        for b, w in wd.items():
            g = ob.vertex_groups.get(b) or ob.vertex_groups.new(name=b)
            g.add([i], w, "REPLACE")
    return ob


# ---------------------------------------------------------------- forme

def _frame(t, side):
    x = side - t * t.dot(side)
    if x.length < 1e-4:
        x = V((0, 1, 0)) - t * t.y
    x.normalize()
    return x, t.cross(x)


def loft(name, secs, m, seg=20, side=V((1, 0, 0)), caps=(True, True)):
    """Tubo per sezioni ellittiche: secs = [(centro, rx, ry, {osso: peso})], estremi arrotondati."""
    bm = bmesh.new()
    n = len(secs)
    pts = [V(s[0]) for s in secs]
    ang = [2 * math.pi * k / seg for k in range(seg)]
    weights = []
    rings = []

    def tan(i):
        a = pts[max(i - 1, 0)]
        b = pts[min(i + 1, n - 1)]
        return (b - a).normalized()

    def ring(c, t, rx, ry, wd):
        x, y = _frame(t, side)
        r = []
        for a in ang:
            r.append(bm.verts.new(c + x * rx * math.cos(a) + y * ry * math.sin(a)))
            weights.append(wd)
        return r

    def pole(c, wd):
        weights.append(wd)
        return bm.verts.new(c)

    cap_rings = []
    if caps[0]:
        c, rx, ry, wd = secs[0]
        t = tan(0)
        rr = min(rx, ry)
        p0 = pole(V(c) - t * rr * 0.92, wd)
        rings.append(ring(V(c) - t * rr * 0.6, t, rx * 0.8, ry * 0.8, wd))
        cap_rings.append((p0, 0, True))
    for i, (c, rx, ry, wd) in enumerate(secs):
        rings.append(ring(V(c), tan(i), rx, ry, wd))
    if caps[1]:
        c, rx, ry, wd = secs[-1]
        t = tan(n - 1)
        rr = min(rx, ry)
        rings.append(ring(V(c) + t * rr * 0.6, t, rx * 0.8, ry * 0.8, wd))
        p1 = pole(V(c) + t * rr * 0.92, wd)
        cap_rings.append((p1, len(rings) - 1, False))
    for i in range(len(rings) - 1):
        a, b = rings[i], rings[i + 1]
        for k in range(seg):
            k2 = (k + 1) % seg
            bm.faces.new((a[k], a[k2], b[k2], b[k]))
    for p, ri, first in cap_rings:
        r = rings[ri]
        for k in range(seg):
            k2 = (k + 1) % seg
            bm.faces.new((p, r[k2], r[k]) if first else (p, r[k], r[k2]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, m, weights)


def ellipsoid(name, c, axes, m, wd, seg=24, rings=14):
    """axes: [(direzione, raggio)] x3 (anche ruotati)."""
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=rings, radius=1.0)
    (a, ra), (b, rb), (cc, rc) = axes
    M = Matrix((V(a).normalized() * ra, V(b).normalized() * rb, V(cc).normalized() * rc)).transposed()
    for v in bm.verts:
        v.co = M @ v.co + V(c)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, m, [wd] * len(bm.verts))


def ell(name, c, r, m, wd, seg=24, rings=14):
    return ellipsoid(name, c, [((1, 0, 0), r[0]), ((0, 1, 0), r[1]), ((0, 0, 1), r[2])], m, wd, seg, rings)


def flat_poly(name, pts2, c, nrm, up, scale, thick, m, wd):
    """Sagoma piatta (toppa, fulmine) appoggiata su una superficie: pts2 in [-1, 1]."""
    nrm = V(nrm).normalized()
    up = (V(up) - nrm * nrm.dot(V(up))).normalized()
    rt = up.cross(nrm)
    bm = bmesh.new()
    vs = [bm.verts.new(V(c) + rt * x * scale[0] + up * y * scale[1]) for x, y in pts2]
    f = bm.faces.new(vs)
    bmesh.ops.recalc_face_normals(bm, faces=[f])
    if f.normal.dot(nrm) < 0:
        f.normal_flip()
    ex = bmesh.ops.extrude_face_region(bm, geom=[f])
    nv = [g for g in ex["geom"] if isinstance(g, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, vec=nrm * thick, verts=nv)
    bmesh.ops.translate(bm, vec=-nrm * thick * 0.4, verts=bm.verts)
    bmesh.ops.triangulate(bm, faces=bm.faces, ngon_method="EAR_CLIP")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, m, [wd] * len(bm.verts))


def lerpw(a, b, t):
    out = {}
    for k, v in a.items():
        out[k] = out.get(k, 0.0) + v * (1 - t)
    for k, v in b.items():
        out[k] = out.get(k, 0.0) + v * t
    return {k: v for k, v in out.items() if v > 0.001}


def W(b):
    return {b: 1.0}


# ---------------------------------------------------------------- misure (metri)

# punti del corpo per lato s (+1 = sinistra del personaggio, +x)
def J(s):
    return {
        "hip": V((s * 0.095, 0.0, 0.93)),
        "knee": V((s * 0.105, -0.01, 0.51)),
        "ankle": V((s * 0.108, 0.015, 0.095)),
        "toe": V((s * 0.11, -0.135, 0.03)),
        "clav": V((s * 0.025, 0.005, 1.435)),
        "shoulder": V((s * 0.185, 0.012, 1.415)),
        "elbow": V((s * 0.255, 0.03, 1.13)),
        "wrist": V((s * 0.29, 0.0, 0.885)),
    }


EYE = {s: V((s * 0.032, -0.071, 1.676)) for s in (1, -1)}
HP = V((0, 0.008, 1.585))      # perno per ingrandire la testa
HS = 1.1


def hs(v):
    return HP + (V(v) - HP) * HS
EYE_R = 0.0122


def side(s):
    return "L" if s > 0 else "R"


# ---------------------------------------------------------------- corpo

def build_body():
    parts = []
    # busto: dal cavallo al collo, con un po' di pancia (Mastro Volt non è più un ragazzino)
    H, S, C = W("hips"), W("spine"), W("chest")
    torso = [
        ((0, 0.005, 0.83), 0.115, 0.095, H),
        ((0, 0.0, 0.90), 0.165, 0.112, H),
        ((0, -0.004, 0.98), 0.172, 0.118, H),
        ((0, -0.012, 1.06), 0.168, 0.126, lerpw(H, S, 0.5)),
        ((0, -0.016, 1.13), 0.166, 0.132, S),
        ((0, -0.012, 1.21), 0.168, 0.126, lerpw(S, C, 0.4)),
        ((0, -0.004, 1.29), 0.176, 0.116, lerpw(S, C, 0.8)),
        ((0, 0.0, 1.36), 0.182, 0.108, C),
        ((0, 0.004, 1.41), 0.172, 0.098, C),
        ((0, 0.008, 1.45), 0.125, 0.082, C),
        ((0, 0.010, 1.475), 0.07, 0.062, lerpw(C, W("neck"), 0.5)),
    ]
    parts.append(loft("torso", torso, "overall", seg=28))
    # collo: sale dentro la testa
    parts.append(loft("neck", [((0, 0.012, 1.44), 0.058, 0.055, lerpw(C, W("neck"), 0.4)),
                               ((0, 0.012, 1.50), 0.054, 0.052, W("neck")),
                               ((0, 0.010, 1.56), 0.052, 0.05, lerpw(W("neck"), W("head"), 0.6)),
                               ((0, 0.008, 1.61), 0.048, 0.046, W("head"))], "skin", seg=18))
    for s in (1, -1):
        j = J(s)
        L = side(s)
        sh, ua, fa, th, sn = "shoulder." + L, "upper_arm." + L, "forearm." + L, "thigh." + L, "shin." + L
        # spalla (deltoide) e trapezio
        parts.append(ell("delt" + L, j["shoulder"] + V((-s * 0.005, 0, 0.0)), (0.072, 0.07, 0.068), "overall", lerpw(W(sh), W(ua), 0.5)))
        parts.append(loft("trap" + L, [((s * 0.03, 0.02, 1.455), 0.05, 0.045, C), ((s * 0.11, 0.02, 1.44), 0.05, 0.05, lerpw(C, W(sh), 0.5)),
                                        (j["shoulder"] + V((0, 0.005, 0.0)), 0.05, 0.05, W(sh))], "overall", seg=16))
        # braccio con la manica arrotolata al gomito
        e, w = j["elbow"], j["wrist"]
        sh_p = j["shoulder"]
        parts.append(loft("uarm" + L, [(sh_p, 0.064, 0.064, lerpw(W(sh), W(ua), 0.6)),
                                       (sh_p.lerp(e, 0.35), 0.06, 0.058, W(ua)),
                                       (sh_p.lerp(e, 0.75), 0.051, 0.05, W(ua)),
                                       (e, 0.046, 0.046, lerpw(W(ua), W(fa), 0.5))], "overall", seg=18))
        parts.append(loft("cuff" + L, [(sh_p.lerp(e, 0.78), 0.056, 0.055, W(ua)), (sh_p.lerp(e, 0.93), 0.057, 0.056, W(ua)),
                                       (e + (e - sh_p).normalized() * 0.012, 0.052, 0.052, lerpw(W(ua), W(fa), 0.5))], "overall_dark", seg=18))
        parts.append(loft("farm" + L, [(e, 0.045, 0.045, lerpw(W(ua), W(fa), 0.5)),
                                       (e.lerp(w, 0.25), 0.048, 0.044, W(fa)),
                                       (e.lerp(w, 0.65), 0.039, 0.034, W(fa)),
                                       (w, 0.031, 0.027, W(fa))], "skin", seg=18))
        # gamba larga della tuta
        h, k, a = j["hip"], j["knee"], j["ankle"]
        parts.append(loft("thigh" + L, [(h + V((0, 0, 0.03)), 0.098, 0.1, lerpw(H, W(th), 0.5)),
                                        (h.lerp(k, 0.3), 0.092, 0.094, W(th)),
                                        (h.lerp(k, 0.7), 0.074, 0.078, W(th)),
                                        (k, 0.066, 0.07, lerpw(W(th), W(sn), 0.5))], "overall", seg=20))
        parts.append(loft("shin" + L, [(k, 0.066, 0.07, lerpw(W(th), W(sn), 0.5)),
                                       (k.lerp(a, 0.35), 0.062, 0.066, W(sn)),
                                       (k.lerp(a, 0.75), 0.06, 0.063, W(sn)),
                                       (a + V((0, 0, 0.07)), 0.064, 0.066, W(sn))], "overall", seg=20))
        # ginocchiera
        parts.append(ellipsoid("kpad" + L, k + V((0, -0.058, 0.0)), [((1, 0, 0), 0.05), ((0, 1, 0), 0.02), ((0, 0, 1), 0.065)],
                               "overall_dark", lerpw(W(th), W(sn), 0.5)))
        # scarpone da lavoro
        ft = "foot." + L
        parts.append(loft("bootup" + L, [(a + V((0, 0.005, 0.11)), 0.058, 0.062, W(sn)), (a + V((0, 0.0, 0.04)), 0.058, 0.066, lerpw(W(sn), W(ft), 0.4))],
                          "boot", seg=18))
        parts.append(ell("heel" + L, a + V((0, 0.02, -0.035)), (0.054, 0.06, 0.055), "boot", W(ft)))
        parts.append(loft("foot" + L, [(a + V((0, 0.01, -0.04)), 0.054, 0.05, W(ft)),
                                       (V((a.x + s * 0.003, -0.07, 0.045)), 0.057, 0.042, W(ft)),
                                       (V((a.x + s * 0.004, -0.13, 0.04)), 0.052, 0.034, W(ft))], "boot", seg=18, side=V((1, 0, 0))))
        parts.append(loft("sole" + L, [(V((a.x, 0.05, 0.014)), 0.056, 0.016, W(ft)), (V((a.x + s * 0.004, -0.165, 0.014)), 0.056, 0.016, W(ft))],
                          "sole", seg=16, side=V((1, 0, 0))))
    # cintura con la fibbia
    parts.append(loft("belt", [((0, -0.006, 1.005), 0.178, 0.125, H), ((0, -0.008, 1.04), 0.176, 0.128, lerpw(H, S, 0.4))], "overall_dark", seg=28))
    return parts


def build_details(body_src):
    """Toppe, tasca con la penna, fulmine, straccio: appoggiati sulla superficie del corpo."""
    dg = bpy.context.evaluated_depsgraph_get()
    bvh = BVHTree.FromObject(body_src, dg)
    parts = []

    def hit(x, z, from_front=True):
        o = V((x, -1.0 if from_front else 1.0, z))
        d = V((0, 1.0 if from_front else -1.0, 0))
        loc, nrm, _, _ = bvh.ray_cast(o, d)
        return loc, nrm

    C = W("chest")
    # tasca sul petto (sinistra) con penna, toppa col nome (destra) e fulmine
    loc, nrm = hit(0.085, 1.33)
    if loc:
        sq = [(-1, -1), (1, -1), (1, 0.85), (0, 1), (-1, 0.85)]
        parts.append(flat_poly("pocket", sq, loc, nrm, (0, 0, 1), (0.05, 0.055), 0.006, "overall_dark", C))
        parts.append(loft("pen", [(loc + V((0.02, -0.004, 0.04)), 0.005, 0.005, C), (loc + V((0.02, -0.004, 0.095)), 0.005, 0.005, C)], "metal", seg=8))
        bolt = [(-0.1, 1), (0.45, 1), (0.1, 0.15), (0.5, 0.15), (-0.3, -1), (-0.02, -0.1), (-0.42, -0.1)]
        b2, n2 = hit(0.085, 1.335)
        parts.append(flat_poly("bolt_chest", bolt, b2, n2, (0, 0, 1), (0.025, 0.035), 0.009, "bolt", C))
    loc, nrm = hit(-0.085, 1.34)
    if loc:
        ov = [(math.cos(a) * 1.0, math.sin(a) * 1.0) for a in [2 * math.pi * k / 20 for k in range(20)]]
        parts.append(flat_poly("namepatch", ov, loc, nrm, (0, 0, 1), (0.05, 0.026), 0.004, "patch", C))
        parts.append(flat_poly("namebar", [(-1, -0.25), (1, -0.25), (1, 0.25), (-1, 0.25)], loc, nrm, (0, 0, 1), (0.036, 0.02), 0.006, "overall", C))
    # fibbia
    loc, nrm = hit(0.0, 1.022)
    if loc:
        parts.append(flat_poly("buckle", [(-1, -1), (1, -1), (1, 1), (-1, 1)], loc, nrm, (0, 0, 1), (0.03, 0.022), 0.008, "metal", W("hips")))
    # straccio rosso nella tasca dietro a destra
    loc, nrm = hit(-0.08, 0.93, from_front=False)
    if loc:
        parts.append(loft("rag", [(loc + V((0, 0.006, 0.03)), 0.04, 0.01, W("hips")), (loc + V((-0.004, 0.018, -0.05)), 0.046, 0.009, W("hips")),
                                  (loc + V((-0.01, 0.024, -0.13)), 0.04, 0.008, W("hips"))], "rag", seg=12))
    return parts


# ---------------------------------------------------------------- mani (guanti da lavoro)

def build_glove(s):
    j = J(s)
    L = side(s)
    hand = W("hand." + L)
    w = j["wrist"]
    d = (w - j["elbow"]).normalized()
    f = V((0, -1, 0))
    f = (f - d * d.dot(f)).normalized()
    n = f.cross(d)
    if n.dot(V((-s, 0, 0))) < 0:
        n = -n
    parts = []
    # palmo
    parts.append(ellipsoid("palm" + L, w + d * 0.052 + n * 0.002, [(n, 0.021), (f, 0.044), (d, 0.052)], "glove", hand))
    # dita leggermente piegate verso il palmo
    offs = [0.031, 0.011, -0.009, -0.028]
    lens = [0.074, 0.082, 0.077, 0.062]
    rads = [0.0105, 0.011, 0.0105, 0.0095]
    for i in range(4):
        p = w + d * 0.088 + f * offs[i] - n * 0.002
        secs = [(p.copy(), rads[i], rads[i], hand)]
        dirv = d.copy()
        seg_l = lens[i] / 3.0
        for k, bend in enumerate((14, 24, 22)):
            ang = math.radians(bend)
            dirv = (dirv * math.cos(ang) + n * math.sin(ang)).normalized() if k > 0 else (d * math.cos(ang) + n * math.sin(ang)).normalized()
            dirv = (dirv + f * (offs[i] * 0.6)).normalized()
            p = p + dirv * seg_l
            r = rads[i] * (1.0 - 0.1 * (k + 1))
            secs.append((p.copy(), r, r, hand))
        parts.append(loft("fing%d%s" % (i, L), secs, "glove", seg=10))
    # pollice
    tb = w + d * 0.028 + f * 0.034 + n * 0.012
    t1 = tb + (f * 0.6 + d * 0.75 + n * 0.25).normalized() * 0.035
    t2 = t1 + (f * 0.25 + d * 0.8 + n * 0.55).normalized() * 0.03
    parts.append(loft("thumb" + L, [(tb, 0.014, 0.014, hand), (t1, 0.012, 0.012, hand), (t2, 0.0095, 0.0095, hand)], "glove", seg=10))
    # polsino arancione
    parts.append(loft("gcuff" + L, [(w - d * 0.04, 0.043, 0.04, hand), (w - d * 0.005, 0.04, 0.037, hand), (w + d * 0.012, 0.036, 0.032, hand)],
                      "glove_cuff", seg=16, side=n))
    return parts


# ---------------------------------------------------------------- testa

def build_head():
    hd = W("head")
    jw = W("jaw")
    parts = []
    parts.append(ell("cranium", (0, 0.012, 1.695), (0.077, 0.096, 0.097), "skin", hd, 32, 20))
    parts.append(ell("face", (0, -0.028, 1.632), (0.066, 0.068, 0.07), "skin", hd, 28, 18))
    parts.append(ell("jawbox", (0, -0.008, 1.6), (0.06, 0.06, 0.04), "skin", lerpw(hd, jw, 0.7), 24, 14))
    parts.append(ell("chin", (0, -0.064, 1.58), (0.026, 0.02, 0.019), "skin", jw, 20, 12))
    for s in (1, -1):
        L = side(s)
        parts.append(ell("cheek" + L, (s * 0.038, -0.058, 1.652), (0.017, 0.013, 0.013), "skin", hd, 18, 12))
        parts.append(ellipsoid("ear" + L, (s * 0.079, 0.012, 1.668), [((1, 0.15 * s, 0), 0.011), ((0, 1, 0), 0.024), ((0, 0.25, 1), 0.033)], "skin", hd, 18, 12))
        parts.append(loft("browr" + L, [((s * 0.012, -0.08, 1.699), 0.009, 0.009, hd), ((s * 0.04, -0.078, 1.702), 0.0095, 0.0095, hd),
                                         ((s * 0.064, -0.062, 1.695), 0.008, 0.008, hd)], "skin", seg=10))
        # palpebra inferiore
        parts.append(loft("lidlow" + L, [(EYE[s] + V((-s * 0.012, -0.003, -0.008)), 0.003, 0.003, hd), (EYE[s] + V((0, -0.0085, -0.0112)), 0.0035, 0.0035, hd),
                                          (EYE[s] + V((s * 0.012, -0.003, -0.007)), 0.003, 0.003, hd)], "skin", seg=8))
    # naso un po' grosso, da meccanico
    parts.append(loft("nose", [((0, -0.082, 1.69), 0.008, 0.008, hd), ((0, -0.093, 1.67), 0.0095, 0.01, hd), ((0, -0.1, 1.652), 0.012, 0.012, hd)], "skin", seg=14))
    for s in (1, -1):
        parts.append(ell("nostril" + side(s), (s * 0.012, -0.092, 1.647), (0.009, 0.009, 0.008), "skin", hd, 14, 10))
    # labbra (quasi nascoste dai baffi)
    parts.append(loft("lipup", [((-0.022, -0.086, 1.613), 0.005, 0.005, hd), ((0, -0.094, 1.614), 0.007, 0.006, hd), ((0.022, -0.086, 1.613), 0.005, 0.005, hd)], "lips", seg=10))
    parts.append(loft("liplow", [((-0.018, -0.084, 1.601), 0.005, 0.005, jw), ((0, -0.09, 1.6), 0.007, 0.006, jw), ((0.018, -0.084, 1.601), 0.005, 0.005, jw)], "lips", seg=10))
    return parts


def build_eyes():
    parts = []
    for s in (1, -1):
        L = side(s)
        bm = bmesh.new()
        bmesh.ops.create_uvsphere(bm, u_segments=32, v_segments=20, radius=EYE_R)
        look = V((s * 0.08, -1, 0.0)).normalized()
        me_w = []
        for v in bm.verts:
            v.co = v.co + EYE[s]
            me_w.append(W("head"))
        bm.faces.ensure_lookup_table()
        mats = []
        for fc in bm.faces:
            dirv = (fc.calc_center_median() - EYE[s]).normalized()
            a = math.degrees(dirv.angle(look))
            fc.material_index = 2 if a < 11 else (1 if a < 27 else 0)
        me = bpy.data.meshes.new("eye" + L)
        bm.to_mesh(me)
        bm.free()
        for m in ("eye_white", "iris", "pupil"):
            me.materials.append(mat(m))
        ob = bpy.data.objects.new("eye" + L, me)
        bpy.context.scene.collection.objects.link(ob)
        g = ob.vertex_groups.new(name="head")
        g.add(list(range(len(me.vertices))), 1.0, "REPLACE")
        parts.append(ob)
        # palpebra superiore: calotta sopra l'occhio, ruota giù per sbattere
        bm = bmesh.new()
        bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=14, radius=EYE_R * 1.14)
        kill = [v for v in bm.verts if v.co.z < EYE_R * 0.28 or v.co.y > EYE_R * 0.5]
        bmesh.ops.delete(bm, geom=kill, context="VERTS")
        for v in bm.verts:
            v.co = v.co + EYE[s]
        lid = new_obj("lid" + L, bm, "skin", [W("lid." + L)] * 0)
        lid.data.materials.clear()
        lid.data.materials.append(mat("skin"))
        g = lid.vertex_groups.new(name="lid." + L)
        g.add(list(range(len(lid.data.vertices))), 1.0, "REPLACE")
        md = lid.modifiers.new("so", "SOLIDIFY")
        md.thickness = 0.0015
        apply_mods(lid)
        parts.append(lid)
    return parts


def build_hair():
    """Baffoni, sopracciglia folte, capelli grigi ai lati e cappellino arancione."""
    parts = []
    hd = W("head")
    # baffi a manubrio, un po' cadenti
    must = []
    for k in range(9):
        u = (k - 4) / 4.0
        x = u * 0.043
        y = -0.1 + 0.03 * u * u
        z = 1.624 - 0.018 * u * u * abs(u)
        r = 0.013 - 0.004 * abs(u)
        must.append(ell("must%d" % k, (x, y, z), (r * 1.25, r * 0.95, r * 0.85), "mustache", hd, 14, 10))
    parts.append(fuse(must, "mustache", 0.002, 1600, smooth=4, noise=0.0008))
    for s in (1, -1):
        L = side(s)
        b = []
        for k in range(5):
            u = k / 4.0
            c = V((s * (0.012 + 0.046 * u), -0.091 + 0.019 * u * u, 1.704 + 0.004 * math.sin(u * math.pi) - 0.004 * u))
            b.append(ell("brow%d%s" % (k, L), c, (0.010, 0.0065, 0.0062 - 0.0015 * u), "mustache", W("brow." + L), 10, 8))
        parts.append(fuse(b, "brow" + L, 0.002, 400, smooth=1, noise=0.0008))
    # capelli: guscio sui lati e dietro, sotto il cappellino
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=40, v_segments=24, radius=1.0)
    for v in bm.verts:
        v.co = V((v.co.x * 0.081, v.co.y * 0.1 + 0.014, v.co.z * 0.1 + 1.697))
    kill = []
    for v in bm.verts:
        front = v.co.y < -0.045 + max(0.0, (1.66 - v.co.z)) * 0.0
        sideburn = abs(v.co.x) > 0.06 and v.co.y > -0.06 and v.co.z > 1.635
        back = v.co.y > -0.01 and v.co.z > 1.6
        if not (sideburn or back) or front or v.co.z > 1.735:
            kill.append(v)
    bmesh.ops.delete(bm, geom=kill, context="VERTS")
    hair = new_obj("hair", bm, "hair", [hd] * len(bm.verts))
    md = hair.modifiers.new("so", "SOLIDIFY")
    md.thickness = 0.006
    md.offset = 1.0
    apply_mods(hair)
    _noise(hair, 0.0018)
    parts.append(hair)
    # cappellino: calotta più bassa dietro, visiera in avanti
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=40, v_segments=24, radius=1.0)
    cz = 1.70

    def rim(y):
        return 1.726 - (y + 0.09) / 0.2 * 0.05

    for v in bm.verts:
        v.co = V((v.co.x * 0.0815, v.co.y * 0.1 + 0.013, v.co.z * 0.096 + cz))
    kill = [v for v in bm.verts if v.co.z < rim(v.co.y)]
    bmesh.ops.delete(bm, geom=kill, context="VERTS")
    cap = new_obj("cap", bm, "cap", [hd] * len(bm.verts))
    md = cap.modifiers.new("so", "SOLIDIFY")
    md.thickness = 0.005
    md.offset = 1.0
    apply_mods(cap)
    parts.append(cap)
    parts.append(ell("capbtn", (0, 0.013, cz + 0.097), (0.008, 0.008, 0.004), "cap_dark", hd, 10, 6))
    # visiera
    bm = bmesh.new()
    rows = []
    for i in range(13):
        a = math.radians(-68 + 136 * i / 12)
        x0, y0 = math.sin(a) * 0.08, -math.cos(a) * 0.097 + 0.013
        z0 = rim(y0) + 0.002
        out = 0.072 * (0.35 + 0.65 * math.cos(a) ** 2)
        x1, y1 = x0 + math.sin(a) * out * 0.8, y0 - math.cos(a) * out
        z1 = z0 - 0.012 - 0.01 * (1 - math.cos(a))
        rows.append((bm.verts.new((x0, y0, z0)), bm.verts.new(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2 + 0.003)), bm.verts.new((x1, y1, z1))))
    for i in range(12):
        a, b = rows[i], rows[i + 1]
        bm.faces.new((a[0], a[1], b[1], b[0]))
        bm.faces.new((a[1], a[2], b[2], b[1]))
    visor = new_obj("visor", bm, "cap_dark", [hd] * len(bm.verts))
    md = visor.modifiers.new("so", "SOLIDIFY")
    md.thickness = 0.006
    md2 = visor.modifiers.new("sub", "SUBSURF")
    md2.levels = 1
    apply_mods(visor)
    parts.append(visor)
    # fulmine sul davanti del cappellino
    dg = bpy.context.evaluated_depsgraph_get()
    bvh = BVHTree.FromObject(cap, dg)
    loc, nrm, _, _ = bvh.ray_cast(V((0, -1, 1.745)), V((0, 1, 0)))
    if loc:
        bolt = [(-0.1, 1), (0.45, 1), (0.1, 0.15), (0.5, 0.15), (-0.3, -1), (-0.02, -0.1), (-0.42, -0.1)]
        parts.append(flat_poly("bolt_cap", bolt, loc, nrm, (0, 0, 1), (0.018, 0.024), 0.004, "bolt", hd))
    return parts


def _noise(ob, amp):
    tx = bpy.data.textures.new("n_" + ob.name, "CLOUDS")
    tx.noise_scale = 0.004
    md = ob.modifiers.new("dp", "DISPLACE")
    md.texture = tx
    md.strength = amp
    md.mid_level = 0.5
    apply_mods(ob)


# ---------------------------------------------------------------- unione delle forme e passaggio dei pesi

def fuse(src_parts, name, voxel, target_tris, smooth=3, noise=0.0):
    """Unisce le forme in una superficie sola (remesh a voxel), liscia, alleggerisce e
    ripassa materiali e pesi dalle forme di partenza."""
    src = join(src_parts, name + "_src")
    dst = src.copy()
    dst.data = src.data.copy()
    dst.name = name
    bpy.context.scene.collection.objects.link(dst)
    for g in list(dst.vertex_groups):
        dst.vertex_groups.remove(g)
    md = dst.modifiers.new("rm", "REMESH")
    md.mode = "VOXEL"
    md.voxel_size = voxel
    md.adaptivity = 0.0
    apply_mods(dst)
    if smooth:
        md = dst.modifiers.new("ls", "LAPLACIANSMOOTH")
        md.lambda_factor = 0.6
        md.iterations = smooth
        md.use_volume_preserve = True
        apply_mods(dst)
    if noise > 0:
        _noise(dst, noise)
    t = tris(dst)
    if t > target_tris:
        md = dst.modifiers.new("dc", "DECIMATE")
        md.ratio = target_tris / t
        apply_mods(dst)
    transfer(dst, src)
    bpy.data.objects.remove(src)
    return dst


def transfer(dst, src, smooth_iter=4):
    dst.data.materials.clear()
    for m in src.data.materials:
        dst.data.materials.append(m)
    bm = bmesh.new()
    bm.from_mesh(src.data)
    bm.faces.ensure_lookup_table()
    bm.verts.ensure_lookup_table()
    bvh = BVHTree.FromBMesh(bm)
    names = [g.name for g in src.vertex_groups]
    sw = [{} for _ in src.data.vertices]
    for v in src.data.vertices:
        for g in v.groups:
            sw[v.index][names[g.group]] = g.weight
    for p in dst.data.polygons:
        loc, nrm, idx, dist = bvh.find_nearest(p.center)
        if idx is not None:
            p.material_index = bm.faces[idx].material_index
    dw = []
    for v in dst.data.vertices:
        loc, nrm, idx, dist = bvh.find_nearest(v.co)
        acc = {}
        if idx is not None:
            tot = 0.0
            for fv in bm.faces[idx].verts:
                w = 1.0 / ((fv.co - loc).length + 1e-5)
                tot += w
                for k, x in sw[fv.index].items():
                    acc[k] = acc.get(k, 0.0) + x * w
            acc = {k: x / tot for k, x in acc.items()}
        dw.append(acc)
    # lisciatura dei pesi lungo la superficie: giunture morbide
    nb = [[] for _ in dst.data.vertices]
    for e in dst.data.edges:
        a, b = e.vertices
        nb[a].append(b)
        nb[b].append(a)
    for _ in range(smooth_iter):
        new = []
        for i, acc in enumerate(dw):
            if not nb[i]:
                new.append(acc)
                continue
            avg = {}
            for j in nb[i]:
                for k, x in dw[j].items():
                    avg[k] = avg.get(k, 0.0) + x / len(nb[i])
            mix = {}
            for k in set(acc) | set(avg):
                mix[k] = acc.get(k, 0.0) * 0.5 + avg.get(k, 0.0) * 0.5
            new.append(mix)
        dw = new
    for i, acc in enumerate(dw):
        top = sorted(acc.items(), key=lambda kv: -kv[1])[:4]
        tot = sum(x for _, x in top) or 1.0
        for k, x in top:
            if x / tot < 0.01:
                continue
            g = dst.vertex_groups.get(k) or dst.vertex_groups.new(name=k)
            g.add([i], x / tot, "REPLACE")
    bm.free()


def shirt_collar(ob):
    """La tuta è aperta sul collo: si vede la maglietta arancione a V."""
    mi_over = ob.data.materials.find("overall")
    if "shirt" not in ob.data.materials:
        ob.data.materials.append(mat("shirt"))
    mi_shirt = ob.data.materials.find("shirt")
    for p in ob.data.polygons:
        c = p.center
        if p.material_index == mi_over and c.y < 0.0 and c.z > 1.405 and abs(c.x) < (c.z - 1.405) * 0.75 + 0.012:
            p.material_index = mi_shirt
        elif p.material_index == mi_over and c.z > 1.455 and abs(c.x) < 0.08:
            p.material_index = mi_shirt


# ---------------------------------------------------------------- scheletro

def bone_defs():
    b = [
        ("hips", (0, 0.0, 0.93), (0, 0.0, 1.08), None),
        ("spine", (0, 0.0, 1.08), (0, 0.0, 1.26), "hips"),
        ("chest", (0, 0.0, 1.26), (0, 0.006, 1.44), "spine"),
        ("neck", (0, 0.008, 1.44), (0, 0.006, 1.575), "chest"),
        ("head", (0, 0.006, 1.575), tuple(hs((0, 0.006, 1.79))), "neck"),
        ("jaw", tuple(hs((0, -0.01, 1.632))), tuple(hs((0, -0.07, 1.585))), "head"),
    ]
    for s in (1, -1):
        L = side(s)
        j = J(s)
        b += [
            ("lid." + L, tuple(hs(EYE[s])), tuple(hs(EYE[s] + V((0, -0.02, 0)))), "head"),
            ("brow." + L, tuple(hs((s * 0.036, -0.08, 1.705))), tuple(hs((s * 0.036, -0.1, 1.705))), "head"),
            ("shoulder." + L, tuple(j["clav"]), tuple(j["shoulder"]), "chest"),
            ("upper_arm." + L, tuple(j["shoulder"]), tuple(j["elbow"]), "shoulder." + L),
            ("forearm." + L, tuple(j["elbow"]), tuple(j["wrist"]), "upper_arm." + L),
            ("hand." + L, tuple(j["wrist"]), tuple(j["wrist"] + (j["wrist"] - j["elbow"]).normalized() * 0.16), "forearm." + L),
            ("thigh." + L, tuple(j["hip"]), tuple(j["knee"]), "hips"),
            ("shin." + L, tuple(j["knee"]), tuple(j["ankle"]), "thigh." + L),
            ("foot." + L, tuple(j["ankle"]), tuple(j["toe"]), "shin." + L),
        ]
    return b


def build_armature():
    arm = bpy.data.armatures.new("rig")
    ob = bpy.data.objects.new("MastroVolt", arm)
    bpy.context.scene.collection.objects.link(ob)
    activate(ob)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.edit_bones
    for name, h, t, par in bone_defs():
        e = eb.new(name)
        e.head = V(h)
        e.tail = V(t)
        y = (e.tail - e.head).normalized()
        z = V((1, 0, 0)).cross(y)
        if z.length < 0.3:      # ossa lungo x (spalle): z verso l'alto
            z = V((0, 0, 1))
        e.align_roll(z.normalized())
        if par:
            e.parent = eb[par]
            e.use_connect = (e.head - eb[par].tail).length < 1e-4 and name.split(".")[0] in ("forearm", "hand", "shin", "foot", "spine", "chest")
    bpy.ops.object.mode_set(mode="OBJECT")
    return ob


# ---------------------------------------------------------------- pose e animazioni
# Angoli in gradi sugli assi locali delle ossa. Con il rollio scelto sopra:
#  - rx sulle ossa verticali piega in avanti (busto, collo, testa: + = in avanti);
#    sulle braccia e gambe che puntano in giù + porta l'osso all'indietro, - in avanti;
#  - rz sulle braccia: + avvicina al corpo il braccio sinistro e allontana il destro (usare ab()).
#  - ry gira l'osso su se stesso (testa: + = guarda a sinistra... verificato con le foto).

def ab(s, deg):
    """Apertura laterale del braccio s (positivo = verso l'esterno)."""
    return -s * deg


BASE = {
    "upper_arm.L": (4, 0, ab(1, -7)), "upper_arm.R": (4, 0, ab(-1, -7)),
    "forearm.L": (-12, 0, 0), "forearm.R": (-12, 0, 0),
    "hand.L": (0, 0, 0), "hand.R": (0, 0, 0),
}


def pose_keys(ob, frame, pose, loc=None):
    pb = ob.pose.bones
    full = {b.name: (0, 0, 0) for b in pb}
    full.update(BASE)
    full.update(pose)
    for name, (x, y, z) in full.items():
        p = pb[name]
        p.rotation_mode = "XYZ"
        p.rotation_euler = (math.radians(x), math.radians(y), math.radians(z))
        p.keyframe_insert("rotation_euler", frame=frame)
    hp = pb["hips"]
    hp.location = V(loc) if loc else V((0, 0, 0))
    hp.keyframe_insert("location", frame=frame)


def blink(base, k):
    p = dict(base)
    for L in ("L", "R"):
        p["lid." + L] = (k * 62, 0, 0)
    return p


def merge(*ds):
    out = {}
    for d in ds:
        out.update(d)
    return out


def make_action(ob, name, keys, loop=True):
    """keys: [(frame, pose, loc)]"""
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    if ob.animation_data is None:
        ob.animation_data_create()
    ob.animation_data.action = act
    for frame, pose, loc in keys:
        pose_keys(ob, frame, pose, loc)
    # curve morbide
    try:
        fcs = act.fcurves
    except AttributeError:
        fcs = []
        for layer in act.layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    fcs.extend(bag.fcurves)
    for fc in fcs:
        for kp in fc.keyframe_points:
            kp.interpolation = "BEZIER"
            kp.handle_left_type = "AUTO_CLAMPED"
            kp.handle_right_type = "AUTO_CLAMPED"
    return act


def actions(ob):
    acts = []
    relax = {"chest": (0, 0, 0), "neck": (0, 0, 0), "head": (0, 0, 0)}
    # respiro, piccoli spostamenti del peso, uno sbattere d'occhi
    breathe_in = merge(relax, {"chest": (-2.5, 0, 0), "head": (1.5, 2, 0), "shoulder.L": (0, 0, 1.5), "shoulder.R": (0, 0, -1.5)})
    breathe_out = merge(relax, {"chest": (0.5, 0, 0), "head": (-0.5, -2, 0), "spine": (0, 0, 1)})
    acts.append(make_action(ob, "idle", [
        (1, breathe_out, (0, 0, 0)), (35, breathe_in, (0.004, 0, 0.004)), (48, blink(breathe_in, 0), (0.004, 0, 0.004)),
        (51, blink(breathe_in, 1), (0.004, 0, 0.004)), (54, blink(breathe_in, 0), (0.004, 0, 0.004)),
        (70, breathe_out, (0, 0, 0)), (105, breathe_in, (-0.004, 0, 0.004)), (140, breathe_out, (0, 0, 0))]))
    # parla: mandibola che si apre, testa che annuisce, mano destra che gesticola
    gest_a = {"upper_arm.R": (-28, 0, ab(-1, 6)), "forearm.R": (-72, 20, 0), "hand.R": (10, 0, 0),
              "upper_arm.L": (2, 0, ab(1, -5)), "forearm.L": (-20, 0, 0)}
    gest_b = {"upper_arm.R": (-34, 0, ab(-1, 14)), "forearm.R": (-60, 35, 0), "hand.R": (-15, 0, 0),
              "upper_arm.L": (0, 0, ab(1, -4)), "forearm.L": (-24, 0, 0)}
    brows_up = {"brow.L": (0, 0, 0), "brow.R": (0, 0, 0)}
    acts.append(make_action(ob, "talk", [
        (1, merge(gest_a, brows_up, {"jaw": (0, 0, 0), "head": (2, 3, 0)}), None),
        (6, merge(gest_a, {"jaw": (12, 0, 0), "head": (5, 2, 0)}), None),
        (11, merge(gest_a, {"jaw": (3, 0, 0), "head": (1, 0, 0)}), None),
        (16, merge(gest_b, {"jaw": (14, 0, 0), "head": (-2, -3, 2)}), None),
        (22, merge(gest_b, {"jaw": (2, 0, 0), "head": (0, -4, 2)}), None),
        (27, merge(gest_b, {"jaw": (10, 0, 0), "head": (3, -2, 0)}), None),
        (33, merge(gest_a, {"jaw": (1, 0, 0), "head": (4, 2, -1)}), None),
        (38, merge(gest_a, {"jaw": (13, 0, 0), "head": (2, 4, 0)}), None),
        (44, merge(gest_a, brows_up, {"jaw": (0, 0, 0), "head": (2, 3, 0)}), None)]))
    # saluta con la mano destra alzata
    up = {"upper_arm.R": (-10, 0, ab(-1, 140)), "forearm.R": (-25, 0, 0), "chest": (0, 0, 3), "head": (0, -6, 4), "jaw": (6, 0, 0)}
    acts.append(make_action(ob, "wave", [
        (1, merge(up, {"forearm.R": (-25, 0, 20)}), None), (8, merge(up, {"forearm.R": (-25, 0, -20)}), None),
        (15, merge(up, {"forearm.R": (-25, 0, 20)}), None), (22, merge(up, {"forearm.R": (-25, 0, -20)}), None),
        (29, merge(up, {"forearm.R": (-25, 0, 20)}), None)]))
    # indica davanti a sé, un po' a destra
    pt = {"upper_arm.R": (-82, 0, ab(-1, 18)), "forearm.R": (-4, 0, 0), "hand.R": (-6, 0, 0), "chest": (0, -8, 0),
          "head": (-3, -12, 0), "upper_arm.L": (6, 0, ab(1, -4))}
    acts.append(make_action(ob, "point", [(1, pt, None), (30, merge(pt, {"upper_arm.R": (-85, 0, ab(-1, 16)), "head": (-4, -10, 0)}), None),
                                           (60, pt, None)]))
    # "ecco!": braccia aperte
    pr = {"upper_arm.L": (-30, 0, ab(1, 42)), "upper_arm.R": (-30, 0, ab(-1, 42)), "forearm.L": (-38, -30, 0), "forearm.R": (-38, 30, 0),
          "chest": (-4, 0, 0), "head": (-5, 0, 0), "jaw": (8, 0, 0)}
    acts.append(make_action(ob, "present", [(1, pr, None), (30, merge(pr, {"upper_arm.L": (-33, 0, ab(1, 46)), "upper_arm.R": (-33, 0, ab(-1, 46))}), None), (60, pr, None)]))
    # triste: spalle giù, testa bassa che dondola, sopracciglia a tetto
    sad_b = {"brow.L": (0, 18, 0), "brow.R": (0, -18, 0)}
    sd = merge(sad_b, {"chest": (12, 0, 0), "neck": (10, 0, 0), "head": (14, 0, 0), "shoulder.L": (0, 0, -4), "shoulder.R": (0, 0, 4),
                       "upper_arm.L": (8, 0, ab(1, -9)), "upper_arm.R": (8, 0, ab(-1, -9)), "forearm.L": (-6, 0, 0), "forearm.R": (-6, 0, 0)})
    acts.append(make_action(ob, "sad", [(1, merge(sd, {"head": (14, 8, 0)}), (0, 0, -0.01)), (45, merge(sd, {"head": (16, -8, 0), "chest": (10, 0, 0)}), (0, 0, -0.012)),
                                         (90, merge(sd, {"head": (14, 8, 0)}), (0, 0, -0.01))]))
    # contento: saltello con i pugni in alto
    hp = {"upper_arm.L": (-20, 0, ab(1, 150)), "upper_arm.R": (-20, 0, ab(-1, 150)), "forearm.L": (-35, 0, 0), "forearm.R": (-35, 0, 0),
          "jaw": (14, 0, 0), "head": (-10, 0, 0), "brow.L": (0, -6, 0), "brow.R": (0, 6, 0)}
    acts.append(make_action(ob, "happy", [(1, hp, (0, 0, 0)), (8, merge(hp, {"thigh.L": (-10, 0, 0), "thigh.R": (-10, 0, 0), "shin.L": (20, 0, 0), "shin.R": (20, 0, 0)}), (0, 0, 0.07)),
                                           (15, hp, (0, 0, 0)), (22, merge(hp, {"thigh.L": (-10, 0, 0), "thigh.R": (-10, 0, 0), "shin.L": (20, 0, 0), "shin.R": (20, 0, 0)}), (0, 0, 0.07)),
                                           (29, hp, (0, 0, 0))]))
    # pensa: mano al mento, testa piegata
    th = {"upper_arm.R": (-30, 0, ab(-1, 8)), "forearm.R": (-128, 10, 0), "hand.R": (20, 0, 0), "head": (6, -4, -8), "neck": (3, 0, 0),
          "upper_arm.L": (-15, 0, ab(1, 10)), "forearm.L": (-95, -20, 0), "brow.L": (0, -8, 0), "brow.R": (0, -8, 0)}
    acts.append(make_action(ob, "think", [(1, th, None), (40, merge(th, {"head": (8, -6, -10)}), None), (80, th, None)]))
    # pollice in su
    tu = {"upper_arm.R": (-40, 0, ab(-1, 10)), "forearm.R": (-85, 40, 0), "hand.R": (0, 0, 0), "head": (0, -6, 3), "jaw": (10, 0, 0),
          "brow.L": (0, -6, 0), "brow.R": (0, 6, 0)}
    acts.append(make_action(ob, "thumbs", [(1, tu, None), (20, merge(tu, {"upper_arm.R": (-44, 0, ab(-1, 10))}), None), (40, tu, None)]))
    # cammina sul posto (il gioco sposta il nodo)
    def stride(ph):
        k = 1 if ph == 0 else -1
        return {"thigh.L": (-24 * k, 0, 0), "thigh.R": (24 * k, 0, 0), "shin.L": (8 if k > 0 else 30, 0, 0), "shin.R": (30 if k > 0 else 8, 0, 0),
                "foot.L": (-10 * k, 0, 0), "foot.R": (10 * k, 0, 0),
                "upper_arm.L": (20 * k, 0, ab(1, -6)), "upper_arm.R": (-20 * k, 0, ab(-1, -6)), "forearm.L": (-20, 0, 0), "forearm.R": (-20, 0, 0),
                "spine": (0, 5 * k, 0), "chest": (2, -7 * k, 0)}

    def passing(lead):
        return {"thigh.L": (-5 if lead == "L" else 5, 0, 0), "thigh.R": (5 if lead == "L" else -5, 0, 0),
                "shin.L": (40 if lead == "R" else 5, 0, 0), "shin.R": (40 if lead == "L" else 5, 0, 0),
                "foot.L": (-10 if lead == "R" else 0, 0, 0), "foot.R": (-10 if lead == "L" else 0, 0, 0),
                "upper_arm.L": (0, 0, ab(1, -6)), "upper_arm.R": (0, 0, ab(-1, -6)), "chest": (2, 0, 0)}
    acts.append(make_action(ob, "walk", [(1, stride(0), (0, 0, -0.012)), (9, passing("L"), (0, 0, 0.01)), (17, stride(1), (0, 0, -0.012)),
                                          (25, passing("R"), (0, 0, 0.01)), (33, stride(0), (0, 0, -0.012))]))
    ob.animation_data.action = None
    return acts


# ---------------------------------------------------------------- ombre cotte e uscita

def bake_ao(ob):
    me = ob.data
    if "Col" not in me.color_attributes:
        me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    me.color_attributes.active_color = me.color_attributes["Col"]
    me.color_attributes.render_color_index = me.color_attributes.find("Col")
    sc = bpy.context.scene
    sc.render.bake.target = "VERTEX_COLORS"
    sc.cycles.samples = 48
    activate(ob)
    try:
        bpy.ops.object.bake(type="AO", target="VERTEX_COLORS")
    except Exception as e:
        print("bake fallito", e)
    col = me.color_attributes["Col"]
    for d in col.data:
        v = d.color[0]
        v = 0.4 + 0.6 * min(1.0, v * 1.12)
        d.color = (v, v, v, 1.0)


def export(path, rig, body):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    for o in bpy.context.selected_objects:
        o.select_set(False)
    rig.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = rig
    kw = dict(filepath=os.path.abspath(path), export_format="GLB", use_selection=True, export_yup=True,
              export_texcoords=False, export_tangents=False, export_materials="EXPORT", export_cameras=False,
              export_lights=False, export_skins=True, export_animations=True, export_animation_mode="ACTIONS",
              export_force_sampling=True, export_frame_range=False, export_def_bones=False)
    try:
        bpy.ops.export_scene.gltf(export_vertex_color="ACTIVE", **kw)
    except TypeError:
        bpy.ops.export_scene.gltf(**kw)
    print("esportato", path, "triangoli", tris(body))


def shots(rig, body, folder):
    """Foto di controllo: ogni animazione a metà, di fronte e di tre quarti, e un primo piano."""
    os.makedirs(folder, exist_ok=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light = "STUDIO"
    sh.color_type = "MATERIAL"
    sh.show_cavity = True
    sh.show_shadows = True
    sc.render.resolution_x = 700
    sc.render.resolution_y = 900
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam

    def look(pos, tgt, lens):
        cam.location = V(pos)
        cam.rotation_euler = (V(tgt) - V(pos)).to_track_quat("-Z", "Y").to_euler()
        cam.data.lens = lens

    rig.animation_data.action = None
    for pb in rig.pose.bones:
        pb.rotation_euler = (0, 0, 0)
        pb.location = (0, 0, 0)
    for name, pos, tgt, lens in [("rest_front", (0, -4.2, 1.0), (0, 0, 0.9), 50), ("rest_34", (2.4, -3.4, 1.4), (0, 0, 0.9), 50),
                                 ("face", (0.25, -0.75, 1.68), (0, -0.04, 1.66), 60), ("face_side", (0.8, -0.2, 1.68), (0, 0, 1.66), 60),
                                 ("back", (0.6, 4.0, 1.3), (0, 0, 0.9), 50)]:
        look(pos, tgt, lens)
        sc.render.filepath = os.path.join(folder, name + ".png")
        bpy.ops.render.render(write_still=True)
    look((1.6, -3.8, 1.3), (0, 0, 0.92), 50)
    for act in bpy.data.actions:
        rig.animation_data.action = act
        try:
            if hasattr(rig.animation_data, "action_slot") and act.slots:
                rig.animation_data.action_slot = act.slots[0]
        except Exception:
            pass
        f0, f1 = act.frame_range
        sc.frame_set(int((f0 + f1) * 0.5) if act.name != "idle" else 50)
        sc.render.filepath = os.path.join(folder, "anim_" + act.name + ".png")
        bpy.ops.render.render(write_still=True)
    rig.animation_data.action = None


def main():
    reset()
    # corpo
    body_parts = build_body()
    tmp = join([p.copy() for p in body_parts] if False else body_parts, "body_src_all")
    # dettagli presi dalla superficie del busto
    det = build_details(tmp)
    body = fuse([tmp], "body", 0.006, 13000, smooth=3)
    shirt_collar(body)
    # i dettagli piccoli restano forme separate (bordi netti)
    gloves = []
    for s in (1, -1):
        gloves.append(fuse(build_glove(s), "glove" + side(s), 0.0026, 1800, smooth=2))
    head = fuse(build_head(), "head", 0.0022, 6500, smooth=3)
    top = [head] + build_eyes() + build_hair()
    M = Matrix.Translation(HP) @ Matrix.Scale(HS, 4) @ Matrix.Translation(-HP)
    for p in top:
        p.data.transform(M)
    pieces = [body] + top + gloves + det
    for p in pieces:
        activate(p)
        bpy.ops.object.shade_smooth()
    for p in det:
        activate(p)
        bpy.ops.object.shade_flat()
    mesh = join(pieces, "MastroVolt_mesh")
    activate(mesh)
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(50))
    rig = build_armature()
    mesh.parent = rig
    md = mesh.modifiers.new("arm", "ARMATURE")
    md.object = rig
    # ogni gruppo di vertici deve avere il suo osso
    bones = {b.name for b in rig.data.bones}
    for g in list(mesh.vertex_groups):
        if g.name not in bones:
            print("gruppo senza osso", g.name)
    bake_ao(mesh)
    actions(rig)
    print("triangoli totali", tris(mesh))
    export(OUT, rig, mesh)
    if SHOTS:
        shots(rig, mesh, SHOTS)
    print("FATTO")


main()
