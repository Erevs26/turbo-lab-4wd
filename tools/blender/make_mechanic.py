"""Mastro Volt in 3D: il meccanico che fa da guida, con scheletro e animazioni.

Uso (Blender 4.5 o 5.x, senza interfaccia):
  blender --background --factory-startup --python tools/blender/make_mechanic.py -- models/mechanic/mastro_volt.glb [cartella_foto]

Il corpo è fatto di forme (sezioni ellittiche, ellissoidi) unite con un remesh a voxel e lisciate,
poi alleggerito. I pesi dello scheletro e i materiali passano dalle forme di partenza al
corpo unito (ogni forma sa a quale osso appartiene). Ombre dei dettagli cotte nei colori dei vertici.
Coordinate di Blender: z su, il personaggio guarda -y, la sua sinistra è +x. Altezza 1,74 m.

Ossa: hips, spine, chest, neck, head, jaw, lid.L/R (palpebre), brow.L/R (sopracciglia),
shoulder.L/R, upper_arm.L/R, forearm.L/R, hand.L/R, index.L/R, fingers.L/R, thumb.L/R (dita),
thigh.L/R, shin.L/R, foot.L/R.
Le animazioni sono funzioni del tempo (respiro, peso che passa da un piede all'altro, gesti con
movimenti sfalsati) campionate fitte e chiuse ad anello; le mani raggiungono mento e testa con l'IK.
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
    "zip": (lin("9aa3ad"), 0.8, 0.35),
    "stitch": (lin("e9b54a"), 0.0, 0.8),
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
HS = 1.04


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
        parts.append(ellipsoid("kpad" + L, k + V((0, -0.05, 0.0)), [((1, 0, 0), 0.05), ((0, 1, 0), 0.016), ((0, 0, 1), 0.06)],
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
    # cerniera della tuta e cuciture: tubicini che seguono la superficie
    def seam(name, pts_xz, r, m, wd, front=True):
        secs = []
        for x, z in pts_xz:
            l2, n2 = hit(x, z, front)
            if l2:
                secs.append((l2 + n2 * r * 0.4, r, r, wd))
        if len(secs) >= 2:
            parts.append(loft(name, secs, m, seg=8))
    seam("zip", [(0.0, 1.37 - 0.03 * i) for i in range(12)], 0.0045, "zip", C)
    for sx in (-1, 1):
        seam("stitch_side%d" % sx, [(sx * 0.155, 1.35 - 0.025 * i) for i in range(13)], 0.0018, "stitch", C)
        seam("stitch_back%d" % sx, [(sx * 0.07, 1.36 - 0.03 * i) for i in range(11)], 0.0018, "stitch", C, front=False)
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

GLOVE_AXES = {}    # lato -> (giù lungo la mano, avanti, verso il palmo)
THUMB = {}         # lato -> (base, punta) del pollice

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
    GLOVE_AXES[s] = (d, f, n)
    # palmo
    parts.append(ellipsoid("palm" + L, w + d * 0.052 + n * 0.002, [(n, 0.021), (f, 0.044), (d, 0.052)], "glove", hand))
    # dita leggermente piegate verso il palmo
    offs = [0.031, 0.011, -0.009, -0.028]
    lens = [0.074, 0.082, 0.077, 0.062]
    rads = [0.0105, 0.011, 0.0105, 0.0095]
    for i in range(4):
        p = w + d * 0.088 + f * offs[i] - n * 0.002
        fb = W(("index." if i == 0 else "fingers.") + L)
        secs = [(p - d * 0.012, rads[i] * 1.05, rads[i] * 1.05, hand), (p.copy(), rads[i], rads[i], lerpw(hand, fb, 0.5))]
        dirv = d.copy()
        seg_l = lens[i] / 3.0
        for k, bend in enumerate((14, 24, 22)):
            ang = math.radians(bend)
            dirv = (dirv * math.cos(ang) + n * math.sin(ang)).normalized() if k > 0 else (d * math.cos(ang) + n * math.sin(ang)).normalized()
            dirv = (dirv + f * (offs[i] * 0.6)).normalized()
            p = p + dirv * seg_l
            r = rads[i] * (1.0 - 0.1 * (k + 1))
            secs.append((p.copy(), r, r, fb))
        parts.append(loft("fing%d%s" % (i, L), secs, "glove", seg=10))
    # pollice
    tb = w + d * 0.028 + f * 0.034 + n * 0.012
    t1 = tb + (f * 0.6 + d * 0.75 + n * 0.25).normalized() * 0.035
    t2 = t1 + (f * 0.25 + d * 0.8 + n * 0.55).normalized() * 0.03
    tw = W("thumb." + L)
    parts.append(loft("thumb" + L, [(tb, 0.014, 0.014, lerpw(hand, tw, 0.3)), (t1, 0.012, 0.012, tw), (t2, 0.0095, 0.0095, tw)], "glove", seg=10))
    THUMB[s] = (tb, t2)
    # polsino arancione
    parts.append(loft("gcuff" + L, [(w - d * 0.035, 0.035, 0.032, hand), (w - d * 0.005, 0.034, 0.031, hand), (w + d * 0.012, 0.031, 0.028, hand)],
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


def _cut(bm, co, no):
    """Toglie la parte della mesh dal lato di "no" del piano (taglio netto, senza gradini)."""
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=V(co), plane_no=V(no), clear_outer=True)


def _ell_shell(name, c, r, m, wd, cuts, thick, seg=48, rings=32):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=rings, radius=1.0)
    for v in bm.verts:
        v.co = V((v.co.x * r[0] + c[0], v.co.y * r[1] + c[1], v.co.z * r[2] + c[2]))
    for co, no in cuts:
        _cut(bm, co, no)
    ob = new_obj(name, bm, m, [wd] * 0)
    g = ob.vertex_groups.new(name=list(wd.keys())[0])
    g.add(list(range(len(ob.data.vertices))), 1.0, "REPLACE")
    md = ob.modifiers.new("so", "SOLIDIFY")
    md.thickness = thick
    md.offset = 1.0
    apply_mods(ob)
    return ob


# bordo del cappellino: più alto davanti, più basso dietro (piano inclinato)
CAP_C = V((0, 0.013, 1.70))
CAP_R = (0.0905, 0.109, 0.103)


def rim(y):
    return 1.722 - (y + 0.09) / 0.2 * 0.05


def build_hair():
    """Baffoni a manubrio, sopracciglia folte, capelli grigi corti ai lati e cappellino arancione."""
    parts = []
    hd = W("head")
    # baffi: un tubo unico che si assottiglia verso le punte, leggermente all'insù alla fine
    secs = []
    for k in range(17):
        u = (k - 8) / 8.0
        au = abs(u)
        x = u * 0.05
        y = -0.099 + 0.034 * u * u
        z = 1.623 - 0.016 * au ** 2 + 0.012 * max(0.0, au - 0.8) / 0.2 * au
        r = 0.0035 + 0.0085 * (1 - au ** 1.6)
        secs.append(((x, y, z), r * 1.15, r * 0.8, hd))
    mo = loft("mustache", secs, "mustache", seg=14, side=V((0, 0, 1)))
    md = mo.modifiers.new("sub", "SUBSURF")
    md.levels = 1
    apply_mods(mo)
    _noise(mo, 0.0006)
    parts.append(mo)
    for s in (1, -1):
        L = side(s)
        secs = []
        for k in range(7):
            u = k / 6.0
            c = (s * (0.01 + 0.05 * u), -0.091 + 0.02 * u * u, 1.704 + 0.005 * math.sin(u * math.pi) - 0.005 * u)
            r = 0.0068 - 0.003 * u
            secs.append((c, r * 1.1, r * 0.75, W("brow." + L)))
        b = loft("brow" + L, secs, "mustache", seg=10, side=V((0, 0, 1)))
        _noise(b, 0.0005)
        parts.append(b)
    # capelli corti: guscio poco sopra il cranio, tagliato netto davanti, sotto e sotto il cappellino
    hair = _ell_shell("hair", (0, 0.013, 1.695), (0.0786, 0.0985, 0.0988), "hair", hd, [
        ((0, -0.036, 0), (0, -1, 0)),                              # niente sul viso
        ((0, -0.03, 1.638), (0, -0.27, -1)),                       # basette e nuca, più basse dietro
        ((0, -0.09, rim(-0.09) + 0.012), (0, 0.25, 1)),            # sopra va sotto il cappellino
    ], 0.0035)
    _noise(hair, 0.0012)
    parts.append(hair)
    # cappellino: calotta che copre i capelli, bordo netto inclinato
    cap = _ell_shell("cap", tuple(CAP_C), CAP_R, "cap", hd, [((0, -0.09, rim(-0.09)), (0, -0.25, -1))], 0.004)
    parts.append(cap)
    # fascia più scura sul bordo
    band = _ell_shell("capband", tuple(CAP_C), (CAP_R[0] + 0.0015, CAP_R[1] + 0.0015, CAP_R[2] + 0.0015), "cap_dark", hd,
                      [((0, -0.09, rim(-0.09)), (0, -0.25, -1)), ((0, -0.09, rim(-0.09) + 0.012), (0, 0.25, 1))], 0.0015)
    parts.append(band)
    parts.append(ell("capbtn", (0, CAP_C.y, CAP_C.z + CAP_R[2] + 0.002), (0.009, 0.009, 0.004), "cap_dark", hd, 12, 6))

    # visiera: parte esattamente dal bordo della calotta e scende un po' in avanti
    def on_rim(a):
        dx, dy = math.sin(a), -math.cos(a)
        z = rim(-0.09)
        for _ in range(4):
            dz = (z - CAP_C.z) / CAP_R[2]
            k = math.sqrt(max(1e-6, 1 - dz * dz)) / math.sqrt((dx / CAP_R[0]) ** 2 + (dy / CAP_R[1]) ** 2)
            y = CAP_C.y + dy * k
            z = rim(y)
        return V((dx * k, y, z)), V((dx, dy, 0))
    bm = bmesh.new()
    rows = []
    for i in range(17):
        a = math.radians(-70 + 140 * i / 16)
        p0, out = on_rim(a)
        p0 = p0 - out * 0.002
        ln = 0.078 * (0.25 + 0.75 * math.cos(a) ** 2)
        p2 = p0 + out * ln + V((0, 0, -0.02 * (0.4 + 0.6 * math.cos(a) ** 2)))
        p1 = (p0 + p2) * 0.5 + V((0, 0, 0.004))
        rows.append((bm.verts.new(p0), bm.verts.new(p1), bm.verts.new(p2)))
    for i in range(16):
        a, b = rows[i], rows[i + 1]
        bm.faces.new((a[0], a[1], b[1], b[0]))
        bm.faces.new((a[1], a[2], b[2], b[1]))
    visor = new_obj("visor", bm, "cap_dark", [hd] * len(bm.verts))
    md = visor.modifiers.new("so", "SOLIDIFY")
    md.thickness = 0.005
    md2 = visor.modifiers.new("sub", "SUBSURF")
    md2.levels = 1
    apply_mods(visor)
    parts.append(visor)
    # fulmine sul davanti del cappellino
    dg = bpy.context.evaluated_depsgraph_get()
    bvh = BVHTree.FromObject(cap, dg)
    loc, nrm, _, _ = bvh.ray_cast(V((0, -1, 1.752)), V((0, 1, 0)))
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


NECK_Z = 1.492


def neck_line(ob):
    """Dopo il remesh il confine pelle/tuta sul collo viene seghettato: si taglia la mesh con un piano
    (bordo netto) e si colora pelle sopra, tuta sotto, solo attorno al collo."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=V((0, 0, NECK_Z)), plane_no=V((0, 0, 1)))
    ms = ob.data.materials
    sk, ov = ms.find("skin"), ms.find("overall")
    for f in bm.faces:
        c = f.calc_center_median()
        r = math.hypot(c.x, c.y - 0.011)
        if r < 0.085 and 1.40 < c.z < 1.60 and f.material_index in (sk, ov):
            f.material_index = sk if c.z > NECK_Z else ov
    bm.to_mesh(ob.data)
    bm.free()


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
        d, f, n = GLOVE_AXES[s]
        w = j["wrist"]
        k_i = w + d * 0.088 + f * 0.031
        k_f = w + d * 0.088 + f * -0.009
        tb, t2 = THUMB[s]
        b += [
            ("index." + L, tuple(k_i), tuple(k_i + d * 0.07), "hand." + L, f.cross(d)),
            ("fingers." + L, tuple(k_f), tuple(k_f + d * 0.07), "hand." + L, f.cross(d)),
            ("thumb." + L, tuple(tb), tuple(t2), "hand." + L, f.cross(t2 - tb)),
        ]
    return b


def build_armature():
    arm = bpy.data.armatures.new("rig")
    ob = bpy.data.objects.new("MastroVolt", arm)
    bpy.context.scene.collection.objects.link(ob)
    activate(ob)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.edit_bones
    for bd in bone_defs():
        name, h, t, par = bd[:4]
        e = eb.new(name)
        e.head = V(h)
        e.tail = V(t)
        y = (e.tail - e.head).normalized()
        z = V((1, 0, 0)).cross(y)
        if z.length < 0.3:      # ossa lungo x (spalle): z verso l'alto
            z = V((0, 0, 1))
        if len(bd) > 4:         # dita: z scelto perché rx le pieghi verso il palmo
            z = V(bd[4])
            z = z - y * y.dot(z)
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
#  - dita: rx + le chiude verso il palmo (CURL), pollice: rx + lo chiude sul palmo.
# Lo spostamento del bacino si scrive in coordinate del mondo (x lato, y dietro, z su).

CURL = 1.0
THUMB_CURL = 1.0


def ab(s, deg):
    """Apertura laterale del braccio s (positivo = verso l'esterno)."""
    return -s * deg


def hand_shape(L, fingers, index=None, thumb=None):
    """Chiusura delle dita in gradi: 0 = aperte, 90 = pugno."""
    index = fingers if index is None else index
    thumb = fingers * 0.4 if thumb is None else thumb
    return {"fingers." + L: (CURL * fingers, 0, 0), "index." + L: (CURL * index, 0, 0), "thumb." + L: (THUMB_CURL * thumb, 0, 0)}


def merge(*ds):
    out = {}
    for d in ds:
        out.update(d)
    return out


BASE = merge({
    "upper_arm.L": (4, 0, ab(1, -7)), "upper_arm.R": (4, 0, ab(-1, -7)),
    "forearm.L": (-14, 0, 0), "forearm.R": (-14, 0, 0),
    "hand.L": (0, 0, 0), "hand.R": (0, 0, 0),
}, hand_shape("L", 18, 12, 8), hand_shape("R", 18, 12, 8))


def apply_pose(ob, pose, loc=None):
    pb = ob.pose.bones
    full = {b.name: (0, 0, 0) for b in pb}
    full.update(BASE)
    full.update(pose)
    for name, (x, y, z) in full.items():
        p = pb[name]
        p.rotation_mode = "XYZ"
        p.rotation_euler = (math.radians(x), math.radians(y), math.radians(z))
    hp = pb["hips"]
    w = V(loc) if loc else V((0, 0, 0))
    hp.location = V((w.x, w.z, -w.y))      # l'osso del bacino punta in su: y locale = z del mondo


def pose_keys(ob, frame, pose, loc=None):
    apply_pose(ob, pose, loc)
    for p in ob.pose.bones:
        p.keyframe_insert("rotation_euler", frame=frame)
    ob.pose.bones["hips"].keyframe_insert("location", frame=frame)


def solve_arm(ob, pose, s, wrist_at, pole_at):
    """Angoli di braccio e avambraccio perché il polso arrivi in wrist_at (IK di Blender, poi tolto)."""
    L = side(s)
    apply_pose(ob, pose)
    tgt = bpy.data.objects.new("ik_t", None)
    pol = bpy.data.objects.new("ik_p", None)
    for o in (tgt, pol):
        bpy.context.scene.collection.objects.link(o)
    tgt.location = V(wrist_at)
    pol.location = V(pole_at)
    pb = ob.pose.bones["forearm." + L]
    c = pb.constraints.new("IK")
    c.target = tgt
    c.pole_target = pol
    c.chain_count = 2
    best = None
    for ang in range(-180, 180, 15):
        c.pole_angle = math.radians(ang)
        bpy.context.view_layer.update()
        elbow = ob.matrix_world @ pb.head
        d = (elbow - V(pole_at)).length
        if best is None or d < best[0]:
            best = (d, ang)
    c.pole_angle = math.radians(best[1])
    bpy.context.view_layer.update()
    out = {}
    for bn in ("upper_arm." + L, "forearm." + L):
        b = ob.pose.bones[bn]
        m = ob.convert_space(pose_bone=b, matrix=b.matrix, from_space="POSE", to_space="LOCAL")
        e = m.to_euler("XYZ")
        out[bn] = tuple(math.degrees(a) for a in e)
    got = ob.matrix_world @ ob.pose.bones["forearm." + L].tail
    pb.constraints.remove(c)
    for o in (tgt, pol):
        bpy.data.objects.remove(o)
    print("IK", L, "polso", tuple(round(x, 3) for x in got), "voluto", tuple(round(x, 3) for x in wrist_at))
    return out


def make_action(ob, name, keys):
    """keys: [(frame, pose, loc)]"""
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    if ob.animation_data is None:
        ob.animation_data_create()
    ob.animation_data.action = act
    for frame, pose, loc in keys:
        pose_keys(ob, frame, pose, loc)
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


def sampled(ob, name, T, fn, step=3, extra=()):
    """Animazione ad anello lunga T fotogrammi da una funzione del tempo t in [0, 1):
    fn(t) -> (posa, spostamento del bacino). Campioni ogni "step" più i fotogrammi in extra (battiti di ciglia)."""
    frames = set(range(0, T, step)) | {int(round(e * T)) % T for e in extra}
    keys = []
    for f in sorted(frames) + [T]:
        t = (f % T) / T
        pose, loc = fn(t)
        keys.append((f + 1, pose, loc))
    return make_action(ob, name, keys)


def sn(t, cyc=1.0, ph=0.0):
    return math.sin(2 * math.pi * (cyc * t + ph))


def bump(t, at, w):
    """Campana morbida centrata in at, larga w (con giro ad anello)."""
    d = min(abs(t - at), 1 - abs(t - at))
    return max(0.0, math.cos(min(1.0, d / w) * math.pi * 0.5)) ** 2 if d < w else 0.0


def blinks(t, times, T):
    k = 0.0
    for b in times:
        k = max(k, bump(t, b, 3.0 / T))
    return {"lid.L": (k * 62, 0, 0), "lid.R": (k * 62, 0, 0)}


def actions(ob):
    acts = []

    # ---- fermo: respira, sposta il peso da un piede all'altro, si guarda attorno, sbatte le ciglia
    T = 180

    def idle(t):
        w = sn(t)
        br = sn(t, 3)
        p = {
            "hips": (0, 1.5 * sn(t, 1, 0.25), 2.0 * w),
            "spine": (0.6 * sn(t, 2), 0, -1.3 * w),
            "chest": (-1.6 * br, 0.8 * sn(t, 1, 0.1), -0.6 * w),
            "neck": (1.0, 0, 0),
            "head": (1.2 * sn(t, 2, 0.3) - 0.6 * br, 6 * sn(t, 1, 0.55), 0.9 * w),
            "shoulder.L": (0, 0, 1.0 * br), "shoulder.R": (0, 0, -1.0 * br),
            "upper_arm.L": (4 + 1.5 * sn(t, 3, 0.1), 0, ab(1, -7) + 1.2 * w), "upper_arm.R": (4 + 1.5 * sn(t, 3, 0.15), 0, ab(-1, -7) + 1.2 * w),
            "forearm.L": (-14 - 2.5 * sn(t, 3, 0.2), 0, 0), "forearm.R": (-14 - 2.5 * sn(t, 3, 0.25), 0, 0),
        }
        for s in (1, -1):
            L = side(s)
            free = max(0.0, -w * s)          # gamba scarica: ginocchio un po' piegato
            p["thigh." + L] = (-4 * free, 0, 0)
            p["shin." + L] = (9 * free, 0, 0)
            p["foot." + L] = (-4 * free, 0, 0)
        p.update(blinks(t, (0.27, 0.71, 0.76), T))
        return p, (0.011 * w, 0, -0.003 * abs(w))
    acts.append(sampled(ob, "idle", T, idle, 4, (0.27, 0.71, 0.76)))

    # ---- parla: gesti con le due mani sfalsati, testa che annuisce, mandibola a sillabe, sopracciglia
    T = 96

    def talk(t):
        jaw = max(0.0, sn(t, 9)) ** 0.7 * (8 + 4 * sn(t, 2))
        b = 6 * max(0.0, sn(t, 2, 0.05))
        p = {
            "upper_arm.R": (-24 - 10 * sn(t, 2), 0, ab(-1, 9 + 6 * sn(t, 2, 0.1))),
            "forearm.R": (-72 - 14 * sn(t, 2, 0.08), 22 + 14 * sn(t, 2, 0.15), 0),
            "hand.R": (8 * sn(t, 2, 0.22), 0, 0),
            "upper_arm.L": (-8 - 6 * sn(t, 2, 0.4), 0, ab(1, 3)),
            "forearm.L": (-48 - 12 * sn(t, 2, 0.5), -18, 0),
            "hand.L": (6 * sn(t, 2, 0.6), 0, 0),
            "chest": (-1.5 * sn(t, 4), 4 * sn(t, 1), 0),
            "head": (3 * sn(t, 4, 0.1), 6 * sn(t, 1, 0.3), 2 * sn(t, 1, 0.6)),
            "jaw": (jaw, 0, 0),
            "brow.L": (0, -b, 0), "brow.R": (0, b, 0),
        }
        p.update(hand_shape("R", 10, 4, 4))
        p.update(hand_shape("L", 16, 10, 6))
        p.update(blinks(t, (0.42,), T))
        return p, (0.006 * sn(t, 1), 0, 0)
    acts.append(sampled(ob, "talk", T, talk, 2, (0.42,)))

    # ---- saluta: braccio alzato, l'avambraccio va avanti e indietro e la mano segue in ritardo
    T = 60

    def wave(t):
        p = {
            "upper_arm.R": (-14, 0, ab(-1, 126 + 3 * sn(t, 1))),
            "forearm.R": (-34, -10, 20 * sn(t, 3)),
            "hand.R": (0, 0, -14 * sn(t, 3, -0.12)),
            "chest": (0, 0, -3), "spine": (0, 0, -1.5),
            "head": (-2, -6, 5 + 1.5 * sn(t, 1)),
            "jaw": (5, 0, 0),
            "brow.L": (0, -5, 0), "brow.R": (0, 5, 0),
        }
        p.update(hand_shape("R", 4, 2, 0))
        return p, (-0.008, 0, 0)
    acts.append(sampled(ob, "wave", T, wave, 2))

    # ---- indica: indice teso, le altre dita chiuse, sguardo verso il punto
    T = 72

    def point(t):
        p = {
            "upper_arm.R": (-80 - 3 * sn(t, 1), 0, ab(-1, 16)),
            "forearm.R": (-8, -15, 0),
            "hand.R": (-6, 0, 0),
            "chest": (0, -8 + 1.5 * sn(t, 1, 0.2), 0),
            "head": (-3 + sn(t, 2), -12, 0),
            "upper_arm.L": (6, 0, ab(1, -6)), "forearm.L": (-16, 0, 0),
            "brow.L": (0, -3, 0), "brow.R": (0, 3, 0),
        }
        p.update(hand_shape("R", 92, -22, 55))
        p.update(blinks(t, (0.6,), T))
        return p, (-0.006, 0, 0)
    acts.append(sampled(ob, "point", T, point, 3, (0.6,)))

    # ---- "ecco!": braccia aperte, palmi in su
    T = 72

    def present(t):
        o = 4 * sn(t, 1)
        p = {
            "upper_arm.L": (-28 - 3 * sn(t, 1, 0.1), 0, ab(1, 38 + o)), "upper_arm.R": (-28 - 3 * sn(t, 1, 0.15), 0, ab(-1, 38 + o)),
            "forearm.L": (-42, -55, 0), "forearm.R": (-42, 55, 0),
            "hand.L": (-10, 0, 0), "hand.R": (-10, 0, 0),
            "chest": (-3, 0, 0), "head": (-4 + sn(t, 2), 0, 0), "jaw": (6, 0, 0),
            "brow.L": (0, -6, 0), "brow.R": (0, 6, 0),
        }
        p.update(hand_shape("L", 6, 4, 0))
        p.update(hand_shape("R", 6, 4, 0))
        p.update(blinks(t, (0.5,), T))
        return p, None
    acts.append(sampled(ob, "present", T, present, 3, (0.5,)))

    # ---- triste: spalle giù, sospiro lento, testa che dondola, sopracciglia a tetto
    T = 120

    def sad(t):
        sigh = sn(t, 1, 0.25)
        p = {
            "brow.L": (0, 18, 0), "brow.R": (0, -18, 0),
            "chest": (12 - 3 * sigh, 0, 0), "neck": (8, 0, 0), "head": (14 + 2 * sn(t, 2), 8 * sn(t, 1), 0),
            "shoulder.L": (0, 0, -4 + 1.5 * sigh), "shoulder.R": (0, 0, 4 - 1.5 * sigh),
            "upper_arm.L": (8, 0, ab(1, -9)), "upper_arm.R": (8, 0, ab(-1, -9)),
            "forearm.L": (-8, 0, 0), "forearm.R": (-8, 0, 0),
            "thigh.L": (-3, 0, 0), "thigh.R": (-3, 0, 0), "shin.L": (6, 0, 0), "shin.R": (6, 0, 0), "foot.L": (-3, 0, 0), "foot.R": (-3, 0, 0),
        }
        p.update(hand_shape("L", 28, 22, 10))
        p.update(hand_shape("R", 28, 22, 10))
        p.update(blinks(t, (0.35,), T))
        return p, (0, 0, -0.012 - 0.004 * sigh)
    acts.append(sampled(ob, "sad", T, sad, 4, (0.35,)))

    # ---- contento: si accuccia, salta con i pugni in alto, atterra piegando le ginocchia
    T = 36

    def happy(t):
        air = math.sin(math.pi * (t - 0.34) / 0.42) if 0.34 < t < 0.76 else 0.0
        crouch = bump(t, 0.14, 0.16)
        land = bump(t, 0.84, 0.12)
        knee = 38 * crouch + 12 * air + 32 * land
        p = {
            "thigh.L": (-knee * 0.55, 0, 0), "thigh.R": (-knee * 0.55, 0, 0),
            "shin.L": (knee, 0, 0), "shin.R": (knee, 0, 0),
            "foot.L": (-knee * 0.45 + 10 * air, 0, 0), "foot.R": (-knee * 0.45 + 10 * air, 0, 0),
            "spine": (6 * crouch + 4 * land, 0, 0), "chest": (-6 * air, 0, 0),
            "upper_arm.L": (-4 + 25 * crouch, 0, ab(1, 150 + 10 * air - 70 * crouch)), "upper_arm.R": (-4 + 25 * crouch, 0, ab(-1, 150 + 10 * air - 70 * crouch)),
            "forearm.L": (-35 + 15 * air, 0, 0), "forearm.R": (-35 + 15 * air, 0, 0),
            "head": (-10 - 4 * air, 0, 0), "jaw": (14 + 4 * air, 0, 0),
            "brow.L": (0, -7, 0), "brow.R": (0, 7, 0),
        }
        p.update(hand_shape("L", 95, 95, 45))
        p.update(hand_shape("R", 95, 95, 45))
        return p, (0, 0, -0.05 * crouch + 0.085 * air - 0.045 * land)
    acts.append(sampled(ob, "happy", T, happy, 1))

    # ---- pensa: mano sotto il mento (IK), l'altro braccio regge il gomito, indice che tamburella
    T = 120
    base_th = {"head": (6, -4, -8), "neck": (3, 0, 0), "chest": (2, 0, 0)}
    chin = hs((0, -0.07, 1.575))
    arm_r = solve_arm(ob, base_th, -1, (chin.x - 0.03, chin.y - 0.035, chin.z - 0.115), (-0.12, -0.25, 1.0))
    arm_l = solve_arm(ob, merge(base_th, arm_r), 1, (-0.09, -0.16, 1.17), (0.3, -0.1, 1.0))

    def think(t):
        p = merge(arm_r, arm_l, {
            "hand.R": (35, 0, 0), "hand.L": (20, 0, 0),
            "head": (6 + 1.5 * sn(t, 1), -4 + 3 * sn(t, 1, 0.3), -8 - 2 * sn(t, 1, 0.1)), "neck": (3, 0, 0), "chest": (2, 0, 0),
            "brow.L": (0, -8, 0), "brow.R": (0, -2 - 4 * max(0.0, sn(t, 1)), 0),
            "jaw": (1, 0, 0),
        })
        tap = max(0.0, sn(t, 4)) ** 2
        p.update(hand_shape("R", 80, 55 + 25 * tap, 30))
        p.update(hand_shape("L", 30, 25, 15))
        p.update(blinks(t, (0.2, 0.66), T))
        return p, (0.004 * sn(t, 1), 0, 0)
    acts.append(sampled(ob, "think", T, think, 3, (0.2, 0.66)))

    # ---- pollice in su: pugno chiuso davanti, il pollice in alto
    T = 60

    def thumbs(t):
        p = {
            "upper_arm.R": (-22 - 4 * sn(t, 1), 0, ab(-1, 12)),
            "forearm.R": (-82, 0, 0),
            "hand.R": (0, 0, 0),
            "chest": (0, -5, 0),
            "head": (0, -6 + 2 * sn(t, 1), 4), "jaw": (9, 0, 0),
            "brow.L": (0, -6, 0), "brow.R": (0, 6, 0),
        }
        p.update(hand_shape("R", 100, 100, -50))
        p.update(blinks(t, (0.5,), T))
        return p, (-0.005, 0, 0)
    acts.append(sampled(ob, "thumbs", T, thumbs, 2, (0.5,)))

    # ---- cammina sul posto (il gioco sposta il nodo): appoggio di tallone, ginocchio che si piega
    # nella fase in volo, bacino che sale e scende due volte, braccia opposte alle gambe
    T = 32

    def walk(t):
        ph = 2 * math.pi * t
        p = {}
        for s, off in ((1, 0.0), (-1, math.pi)):
            L = side(s)
            a = ph + off
            fwd = math.sin(a)                              # 1 = gamba avanti (tallone a terra)
            swing = max(0.0, math.cos(a))                   # in volo: la gamba passa sotto il corpo
            load = bump(((a / (2 * math.pi)) % 1.0), 0.3, 0.12)
            p["thigh." + L] = (-24 * fwd - 6 * swing, 0, 0)
            p["shin." + L] = (6 + 46 * swing ** 1.5 + 10 * load, 0, 0)
            p["foot." + L] = (-14 * fwd * (1 if fwd > 0 else 0.5) - 6 * swing, 0, 0)
            p["upper_arm." + L] = (20 * fwd, 0, ab(s, -6))
            p["forearm." + L] = (-18 - 14 * max(0.0, -fwd), 0, 0)
        p["hips"] = (0, -5 * math.sin(ph), 3 * math.sin(2 * ph))
        p["spine"] = (2, 3 * math.sin(ph), 0)
        p["chest"] = (2, -7 * math.sin(ph), 0)
        p["head"] = (-1, 4 * math.sin(ph), 0)
        return p, (0.012 * math.sin(ph), 0, 0.013 * math.cos(2 * ph))
    acts.append(sampled(ob, "walk", T, walk, 2))
    ob.animation_data.action = None
    apply_pose(ob, {})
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
    for act in bpy.data.actions:
        rig.animation_data.action = act
        try:
            if hasattr(rig.animation_data, "action_slot") and act.slots:
                rig.animation_data.action_slot = act.slots[0]
        except Exception:
            pass
        f0, f1 = act.frame_range
        mid = {"happy": 17, "wave": 8, "walk": 9}.get(act.name, int((f0 + f1) * 0.5) if act.name != "idle" else 50)
        sc.frame_set(mid)
        look((1.6, -3.8, 1.3), (0, 0, 0.92), 50)
        sc.render.filepath = os.path.join(folder, "anim_" + act.name + ".png")
        bpy.ops.render.render(write_still=True)
        if act.name in ("thumbs", "point", "think", "wave", "present", "happy"):
            hp = rig.matrix_world @ rig.pose.bones["hand.R"].head
            look(hp + V((0.35, -0.75, 0.15)), hp, 60)
            sc.render.filepath = os.path.join(folder, "hand_" + act.name + ".png")
            bpy.ops.render.render(write_still=True)
    # sequenza della camminata e del saltello (controllo dei piedi)
    for act_name, frames in (("walk", (1, 5, 9, 13, 17)), ("happy", (1, 6, 13, 17, 29))):
        rig.animation_data.action = bpy.data.actions[act_name]
        try:
            rig.animation_data.action_slot = bpy.data.actions[act_name].slots[0]
        except Exception:
            pass
        for fr in frames:
            sc.frame_set(fr)
            look((3.6, -1.0, 1.0), (0, 0, 0.85), 50)
            sc.render.filepath = os.path.join(folder, "seq_%s_%02d.png" % (act_name, fr))
            bpy.ops.render.render(write_still=True)
    rig.animation_data.action = None


def main():
    reset()
    # corpo
    body_parts = build_body()
    tmp = join([p.copy() for p in body_parts] if False else body_parts, "body_src_all")
    # dettagli presi dalla superficie del busto
    det = build_details(tmp)
    body = fuse([tmp], "body", 0.005, 16000, smooth=3)
    neck_line(body)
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
    if not os.environ.get("MV_FAST"):
        bake_ao(mesh)
    actions(rig)
    print("triangoli totali", tris(mesh))
    export(OUT, rig, mesh)
    if SHOTS:
        shots(rig, mesh, SHOTS)
    print("FATTO")


main()
