"""Render first-person weapon sprites from CC0 Quaternius models with Blender (bpy).

Usage: python3 render_guns.py <glb> <out.png> [yaw_deg] [scale] [res]
The gun is laid with its barrel pointing away from the camera, placed in the
lower-right of the frame, as in a first-person shooter.
"""
import math
import sys

import bpy
from mathutils import Vector

glb, out = sys.argv[1], sys.argv[2]
yaw = float(sys.argv[3]) if len(sys.argv) > 3 else 8.0
size = float(sys.argv[4]) if len(sys.argv) > 4 else 1.0
res = int(sys.argv[5]) if len(sys.argv) > 5 else 900
xoff = float(sys.argv[6]) if len(sys.argv) > 6 else -0.27
zoff = float(sys.argv[7]) if len(sys.argv) > 7 else -0.25

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=glb)
meshes = [o for o in bpy.data.objects if o.type == 'MESH']
# flatten hierarchy into one mesh with applied transforms
bpy.ops.object.select_all(action='DESELECT')
for o in meshes:
    o.select_set(True)
bpy.context.view_layer.objects.active = meshes[0]
bpy.ops.object.parent_clear(type='CLEAR_KEEP_TRANSFORM')
bpy.ops.object.join()
gun = bpy.context.view_layer.objects.active
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
for o in [o for o in bpy.data.objects if o.type != 'MESH']:
    bpy.data.objects.remove(o)
meshes = [gun]

# ---- gather world-space verts, find long axis + muzzle end ----
bpy.context.view_layer.update()
pts = [o.matrix_world @ v.co for o in meshes for v in o.data.vertices]
mn = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
mx = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
dims = mx - mn
axis = max(range(3), key=lambda i: dims[i])
up = 2 if axis != 2 else 1
length = dims[axis]


def band_height(lo, hi):
    zs = [p[up] for p in pts if lo <= p[axis] <= hi]
    return (max(zs) - min(zs)) if zs else 1e9


h_min_end = band_height(mn[axis], mn[axis] + length * 0.08)
h_max_end = band_height(mx[axis] - length * 0.08, mx[axis])
muzzle_positive = h_max_end < h_min_end

# parent everything to an empty we can orient
root = bpy.data.objects.new('root', None)
bpy.context.scene.collection.objects.link(root)
center = (mn + mx) / 2
gun.location = -center
gun.parent = root
bpy.context.view_layer.update()

# rotate so that: muzzle -> -Y (away from camera), up -> +Z
rot = [0.0, 0.0, 0.0]
if axis == 0:
    rot[2] = math.radians(-90 if muzzle_positive else 90)
elif axis == 1:
    rot[2] = math.radians(180 if not muzzle_positive else 0)
if up == 1:  # model was Y-up and long along Z
    rot[0] = math.radians(90)
root.rotation_euler = rot
s = 1.0 / length * size
root.scale = (s, s, s)
bpy.context.view_layer.update()

# first-person pose: lower right, slight yaw toward screen centre, slight cant
pose = bpy.data.objects.new('pose', None)
bpy.context.scene.collection.objects.link(pose)
root.parent = pose
pose.location = (xoff, -0.80, zoff)
pose.rotation_euler = (math.radians(3), math.radians(-9), math.radians(yaw))

# ---- materials: realistic gunmetal / polymer / wood ----
for m in bpy.data.materials:
    if not m.use_nodes:
        continue
    nt = m.node_tree
    bsdf = next((n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'), None)
    if not bsdf:
        continue
    c = list(bsdf.inputs['Base Color'].default_value)
    wood = c[0] > c[2] * 1.4 and c[0] > 0.03
    bright = max(c[:3])
    if wood:
        base = (0.035, 0.02, 0.012, 1)
        metallic, rough = 0.0, 0.55
    elif bright > 0.04:
        base = (0.10, 0.10, 0.105, 1)  # bare steel parts
        metallic, rough = 1.0, 0.28
    else:
        base = (0.018, 0.019, 0.022, 1)  # black polymer / parkerised
        metallic, rough = 0.55, 0.42
    bsdf.inputs['Base Color'].default_value = base
    bsdf.inputs['Metallic'].default_value = metallic
    # roughness variation (subtle wear)
    noise = nt.nodes.new('ShaderNodeTexNoise')
    noise.inputs['Scale'].default_value = 180
    noise.inputs['Detail'].default_value = 6
    ramp = nt.nodes.new('ShaderNodeMapRange')
    ramp.inputs['To Min'].default_value = rough - 0.08
    ramp.inputs['To Max'].default_value = rough + 0.1
    nt.links.new(noise.outputs['Fac'], ramp.inputs['Value'])
    nt.links.new(ramp.outputs['Result'], bsdf.inputs['Roughness'])
    # rounded edges catch highlights like real machined metal
    bev = nt.nodes.new('ShaderNodeBevel')
    bev.samples = 6
    bev.inputs['Radius'].default_value = 0.012 * length
    nt.links.new(bev.outputs['Normal'], bsdf.inputs['Normal'])

# ---- lights ----
def area(name, loc, energy, color, size_):
    d = bpy.data.lights.new(name, 'AREA')
    d.energy = energy
    d.color = color
    d.size = size_
    o = bpy.data.objects.new(name, d)
    o.location = loc
    bpy.context.scene.collection.objects.link(o)
    tgt = Vector((-0.2, -0.7, -0.17))
    o.rotation_euler = (tgt - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()

area('key', (-1.2, 0.3, 1.2), 140, (1.0, 0.93, 0.85), 1.2)
area('rim', (-0.6, -2.0, 0.6), 90, (0.75, 0.85, 1.0), 0.8)
area('fill', (0.8, 0.6, -0.2), 25, (0.9, 0.95, 1.0), 1.5)
area('top', (0.2, -0.6, 1.5), 60, (1, 1, 1), 2.0)

world = bpy.data.worlds.new('w')
world.use_nodes = True
bg = world.node_tree.nodes['Background']
bg.inputs['Color'].default_value = (0.18, 0.2, 0.22, 1)
bg.inputs['Strength'].default_value = 0.6
bpy.context.scene.world = world

# ---- camera ----
cam_d = bpy.data.cameras.new('cam')
cam_d.lens = 28
cam = bpy.data.objects.new('cam', cam_d)
cam.location = (0, 0, 0)
cam.rotation_euler = (math.radians(90), 0, math.radians(180))  # look along -Y
bpy.context.scene.collection.objects.link(cam)
sc = bpy.context.scene
sc.camera = cam

sc.render.engine = 'CYCLES'
sc.cycles.device = 'CPU'
sc.cycles.samples = 96
sc.cycles.use_denoising = True
try:
    sc.cycles.denoiser = 'OPENIMAGEDENOISE'
except Exception:
    pass
sc.render.film_transparent = True
sc.render.resolution_x = int(res * 16 / 9)
sc.render.resolution_y = res
sc.render.image_settings.file_format = 'PNG'
sc.render.image_settings.color_mode = 'RGBA'
sc.view_settings.view_transform = 'AgX'
sc.view_settings.look = 'AgX - Medium High Contrast'
sc.render.filepath = out
bpy.context.view_layer.update()
for o in meshes:
    ws=[o.matrix_world @ Vector(c) for c in o.bound_box]
    print('BB',o.name,[round(min(w[i] for w in ws),2) for i in range(3)],[round(max(w[i] for w in ws),2) for i in range(3)])
from bpy_extras.object_utils import world_to_camera_view
mw = gun.matrix_world
vs = [mw @ v.co for v in gun.data.vertices]
fwd = min(v.y for v in vs)
tip = [v for v in vs if v.y < fwd + 0.01]
c = sum(tip, Vector()) / len(tip)
uv = world_to_camera_view(bpy.context.scene, cam, c)
print('MUZZLE', round(uv.x, 4), round(1 - uv.y, 4))
bpy.ops.render.render(write_still=True)
print('WROTE', out)
