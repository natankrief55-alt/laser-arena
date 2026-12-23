import bpy, math, sys, os
from mathutils import Vector, Euler
act, yaw, nf, outdir, res, samp = sys.argv[1], float(sys.argv[2]), int(sys.argv[3]), sys.argv[4], int(sys.argv[5]), int(sys.argv[6])
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath='/home/claude/dl/soldier/t/examples/models/gltf/Soldier.glb')
for o in list(bpy.data.objects):
    if o.name.startswith('Icosphere'): bpy.data.objects.remove(o)
sc = bpy.context.scene
arm = [o for o in bpy.data.objects if o.type == 'ARMATURE'][0]
arm.rotation_mode = 'XYZ'
arm.rotation_euler.z += math.radians(yaw)
a = bpy.data.actions[act]
arm.animation_data.action = a
try:
    arm.animation_data.action_slot = a.slots[0]
except Exception:
    pass
f0, f1 = a.frame_range
cd = bpy.data.cameras.new('c'); cd.lens = 50
cam = bpy.data.objects.new('c', cd); sc.collection.objects.link(cam); sc.camera = cam
cam.location = (0, -3.9, 0.95)
cam.rotation_euler = Euler((math.radians(90), 0, 0))
w = bpy.data.worlds.new('w'); w.use_nodes = True
bg = w.node_tree.nodes['Background']; sky = w.node_tree.nodes.new('ShaderNodeTexSky')
try: sky.sky_type = 'NISHITA'; sky.sun_elevation = math.radians(40)
except Exception: pass
w.node_tree.links.new(sky.outputs['Color'], bg.inputs['Color']); bg.inputs['Strength'].default_value = 0.25; sc.world = w
def light(loc, e, s, c=(1,1,1)):
    d = bpy.data.lights.new('l', 'AREA'); d.energy = e; d.size = s; d.color = c
    o = bpy.data.objects.new('l', d); o.location = loc; sc.collection.objects.link(o)
    o.rotation_euler = ((Vector((0, 0, 1)) - Vector(loc)).to_track_quat('-Z', 'Y')).to_euler()
light((3, -4, 4), 900, 3, (1, .95, .9)); light((-4, -3, 2), 300, 4, (.85, .9, 1)); light((0, 4, 3), 700, 3)
sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'; sc.cycles.samples = samp; sc.cycles.use_denoising = True
sc.render.film_transparent = True; sc.render.resolution_x = int(res * 0.62); sc.render.resolution_y = res
sc.view_settings.view_transform = 'AgX'
sc.render.use_motion_blur = True; sc.render.motion_blur_shutter = 0.4
os.makedirs(outdir, exist_ok=True)
for i in range(nf):
    fr = f0 + (f1 - f0) * i / nf
    sc.frame_set(int(fr), subframe=fr - int(fr))
    # keep the character in place: cancel the hips' drift on the ground plane
    bpy.context.view_layer.update()
    h = arm.matrix_world @ arm.pose.bones['mixamorig:Hips'].head
    arm.location.x -= h.x; arm.location.y -= h.y
    bpy.context.view_layer.update()
    sc.render.filepath = os.path.join(outdir, f'{i:02d}.png')
    bpy.ops.render.render(write_still=True)
from bpy_extras.object_utils import world_to_camera_view
head = arm.matrix_world @ arm.pose.bones['mixamorig:Head'].head
print('HEAD', world_to_camera_view(sc, cam, head)[:])
