"""Anteprima di uno o più modelli .glb (per controllare il risultato).
Uso: blender --background --factory-startup --python tools/blender/preview.py -- out.png file1.glb [file2.glb@x,y,z ...]
La posizione opzionale dopo @ è in coordinate Godot."""
import bpy, sys, math
from mathutils import Vector
args = sys.argv[sys.argv.index("--") + 1:]
out = args[0]
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
for a in args[1:]:
    path, _, pos = a.partition("@")
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    if pos:
        x, y, z = [float(v) for v in pos.split(",")]
        for o in set(bpy.data.objects) - before:
            if o.parent is None:
                o.location += Vector((x, -z, y))
                if x > 0 and "tire" in path:
                    o.scale.x = -1
objs = [o for o in bpy.data.objects if o.type == "MESH"]
mn = Vector((1e9,) * 3); mx = Vector((-1e9,) * 3)
for o in objs:
    for c in o.bound_box:
        w = o.matrix_world @ Vector(c)
        mn = Vector(map(min, mn, w)); mx = Vector(map(max, mx, w))
ctr = (mn + mx) / 2
size = (mx - mn).length
bpy.ops.mesh.primitive_plane_add(size=size * 6, location=(ctr.x, ctr.y, mn.z))
fl = bpy.context.object
m = bpy.data.materials.new("floor"); m.use_nodes = True
m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.5, 0.5, 0.52, 1)
m.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.35
fl.data.materials.append(m)
orange = bpy.data.materials.new("orange"); orange.use_nodes = True
pb = orange.node_tree.nodes["Principled BSDF"]
pb.inputs["Base Color"].default_value = (0.9, 0.25, 0.02, 1)
pb.inputs["Roughness"].default_value = 0.2
pb.inputs["Coat Weight"].default_value = 1.0
for o in objs:
    for sl in o.material_slots:
        if sl.material and sl.material.name.startswith("paint"):
            sl.material = orange
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
sc.collection.objects.link(cam)
import os
d = Vector((-1.0, 1.25, 0.75)) if not os.environ.get("PV_SIDE") else Vector((-1.0, 0.0, 0.08))
d = d.normalized() * size * 1.45
cam.location = ctr + d
cam.rotation_euler = (ctr - cam.location).to_track_quat("-Z", "Y").to_euler()
cam.data.lens = 50
sc.camera = cam
for loc, en in [((2, -2, 4), 600), ((-3, 2, 3), 250), ((0, 4, 2), 300)]:
    l = bpy.data.objects.new("l", bpy.data.lights.new("l", "AREA"))
    l.data.energy = en * size * size
    l.data.size = size * 2
    l.location = ctr + Vector(loc) * size
    l.rotation_euler = (ctr - l.location).to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(l)
w = bpy.data.worlds.new("w"); sc.world = w
w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.25, 0.27, 0.3, 1)
try:
    sc.render.engine = "BLENDER_EEVEE_NEXT"
except TypeError:      # Blender 5: il motore si chiama di nuovo BLENDER_EEVEE
    sc.render.engine = "BLENDER_EEVEE"
sc.render.resolution_x = 900; sc.render.resolution_y = 600
sc.render.filepath = out
bpy.ops.render.render(write_still=True)
