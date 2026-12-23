"""First-person viewmodel render: CC0 arms (WRAD) holding a CC0 Quaternius gun.

python3 pose_render.py <config.json> <weapon> <out.png> [res] [samples]
"""
import json
import math
import sys

import bpy
from mathutils import Euler, Matrix, Vector

sys.path.insert(0, '/home/claude/assets-src')
cfg_all = json.load(open(sys.argv[1]))
wid = sys.argv[2]
out = sys.argv[3]
res = int(sys.argv[4]) if len(sys.argv) > 4 else 360
samples = int(sys.argv[5]) if len(sys.argv) > 5 else 24
cfg = cfg_all[wid]
phase = float(sys.argv[6]) if len(sys.argv) > 6 else 0.0
import math as _m
ramp = _m.sin(_m.pi * phase) ** 0.8 if phase > 0 else 0.0
cam_cfg = cfg_all['_camera']

bpy.ops.wm.open_mainfile(filepath='/home/claude/assets-src/arms/arms.blend')
exec(open('/home/claude/assets-src/gun_profile.py').read().split('if __name__')[0])
gun = load_gun(cfg['glb'], cfg['length'])
arm = [o for o in bpy.data.objects if o.type == 'ARMATURE'][0]
body = [o for o in bpy.data.objects if o.type == 'MESH' and o.name.startswith('arms')][0]

# ---- gun placement ----
gun.location = Vector(cfg['gun_loc']) + Vector((-0.25 * ramp, -0.3 * ramp, -0.55 * ramp))
gun.rotation_mode = 'XYZ'
_r = list(cfg['gun_rot'])
_r[0] += 12 * ramp   # muzzle up
_r[1] += 38 * ramp   # roll the gun onto its side, like checking the mag
_r[2] += 10 * ramp
gun.rotation_euler = Euler([math.radians(a) for a in _r])
bpy.context.view_layer.update()
GW = gun.matrix_world


def place_hand(side, local_pt, rot_deg, offset):
    """Move the IK wrist target so the hand sits on a point of the gun."""
    pb = arm.pose.bones[f'wrist_ik.{side}']
    target = GW @ Vector(local_pt) + Vector(offset)
    r = Euler([math.radians(a) for a in rot_deg]).to_matrix().to_4x4()
    gun_rot = GW.to_3x3().normalized().to_4x4()
    mw = Matrix.Translation(target) @ gun_rot @ r
    pb.matrix = arm.matrix_world.inverted() @ mw


def curl(side, finger, a1, a2, a3, spread=0.0):
    for i, a in enumerate((a1, a2, a3), start=1):
        pb = arm.pose.bones.get(f'finger_{finger}{i}.{side}')
        if not pb:
            continue
        pb.rotation_mode = 'XYZ'
        pb.rotation_euler = Euler((math.radians(a), 0, math.radians(spread if i == 1 else 0)))


for side in ('r', 'l'):
    h = cfg.get(f'hand_{side}')
    if h is None:
        # hide the arm: drop it far below the view
        pb = arm.pose.bones[f'wrist_ik.{side}']
        pb.location = Vector((0, -6, -6))
        continue
    off = Vector(h.get('off', (0, 0, 0)))
    if side == 'l' and phase > 0:
        drop = _m.sin(_m.pi * min(1.0, phase * 1.25)) ** 0.6 if phase < 0.8 else 0.0
        off = off + Vector((-0.6, -0.8, -3.2)) * drop
    place_hand(side, h['pt'], h['rot'], off)
    for f, angs in h['curl'].items():
        curl(side, f, *angs)
    if 'pole' in h:
        arm.pose.bones[f'arm_target.{side}'].location = Vector(h['pole'])
bpy.context.view_layer.update()

if cfg_all.get('_no_arms'):
    body.hide_render = True

# ---- materials ----
def principled(name, color, rough, metal=0.0, sss=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = color
    b.inputs['Roughness'].default_value = rough
    b.inputs['Metallic'].default_value = metal
    nt = m.node_tree
    noise = nt.nodes.new('ShaderNodeTexNoise')
    noise.inputs['Scale'].default_value = 40
    bump = nt.nodes.new('ShaderNodeBump')
    bump.inputs['Strength'].default_value = 0.08
    nt.links.new(noise.outputs['Fac'], bump.inputs['Height'])
    nt.links.new(bump.outputs['Normal'], b.inputs['Normal'])
    return m


glove = principled('glove', (0.025, 0.025, 0.028, 1), 0.62)
sleeve = principled('sleeve', tuple(cfg_all['_sleeve']) + (1,), 0.9)
for _m2 in (sleeve, glove):
    _b = _m2.node_tree.nodes['Principled BSDF']
    for _k in ('Specular IOR Level', 'Specular'):
        if _k in _b.inputs:
            _b.inputs[_k].default_value = 0.0 if _m2 is sleeve else 0.15
    for _k in ('Sheen Weight', 'Coat Weight'):
        if _k in _b.inputs:
            _b.inputs[_k].default_value = 0.0
if cfg_all.get('_skin'):
    skin = principled('skin', tuple(cfg_all['_skin']) + (1,), 0.5)
    b = skin.node_tree.nodes['Principled BSDF']
    try:
        b.inputs['Subsurface Weight'].default_value = 0.25
        b.inputs['Subsurface Radius'].default_value = (1.0, 0.35, 0.2)
        b.inputs['Subsurface Scale'].default_value = 0.08
    except Exception:
        pass
    glove = skin
    if cfg_all.get('_bare_arms'):
        sleeve = skin
body.data.materials.clear()
body.data.materials.append(sleeve)
body.data.materials.append(glove)
hand_groups = {g.index for g in body.vertex_groups if g.name.startswith(('wrist', 'finger', 'socket'))}
for poly in body.data.polygons:
    w_hand = 0.0
    for vi in poly.vertices:
        for ge in body.data.vertices[vi].groups:
            if ge.group in hand_groups:
                w_hand += ge.weight
    poly.material_index = 1 if w_hand / len(poly.vertices) > 0.4 else 0
    poly.use_smooth = True
mod = body.modifiers.new('sub', 'SUBSURF')
mod.levels = 1
mod.render_levels = 1
# keep subsurf after armature
while body.modifiers[0].name == 'sub' and len(body.modifiers) > 1:
    bpy.ops.object.modifier_move_down({'object': body}, modifier='sub') if False else None
    break

for m in gun.data.materials:
    if not m or not m.use_nodes:
        continue
    nt = m.node_tree
    b = next((n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'), None)
    if not b:
        continue
    c = list(b.inputs['Base Color'].default_value)
    wood = c[0] > c[2] * 1.4 and c[0] > 0.03
    bright = max(c[:3])
    if wood:
        base, metal, rough = (0.035, 0.02, 0.012, 1), 0.0, 0.55
    elif bright > 0.04:
        base, metal, rough = (0.10, 0.10, 0.105, 1), 1.0, 0.28
    else:
        base, metal, rough = (0.018, 0.019, 0.022, 1), 0.55, 0.42
    b.inputs['Base Color'].default_value = base
    b.inputs['Metallic'].default_value = metal
    noise = nt.nodes.new('ShaderNodeTexNoise')
    noise.inputs['Scale'].default_value = 180
    noise.inputs['Detail'].default_value = 6
    mr = nt.nodes.new('ShaderNodeMapRange')
    mr.inputs['To Min'].default_value = rough - 0.08
    mr.inputs['To Max'].default_value = rough + 0.1
    nt.links.new(noise.outputs['Fac'], mr.inputs['Value'])
    nt.links.new(mr.outputs['Result'], b.inputs['Roughness'])
    bev = nt.nodes.new('ShaderNodeBevel')
    bev.samples = 6
    bev.inputs['Radius'].default_value = 0.02
    nt.links.new(bev.outputs['Normal'], b.inputs['Normal'])
for poly in gun.data.polygons:
    poly.use_smooth = False

# ---- camera + light ----
sc = bpy.context.scene
for o in [o for o in bpy.data.objects if o.type in ('CAMERA', 'LIGHT')]:
    bpy.data.objects.remove(o)
cd = bpy.data.cameras.new('cam')
cd.lens = cam_cfg['lens']
cd.clip_start = 0.05
cam = bpy.data.objects.new('cam', cd)
cam.location = Vector(cam_cfg['loc'])
cam.rotation_euler = Euler((math.radians(90 + cam_cfg['pitch']), 0, 0))
sc.collection.objects.link(cam)
sc.camera = cam

world = bpy.data.worlds.new('w')
world.use_nodes = True
hdr = cfg_all.get('_hdr')
nt = world.node_tree
bg = nt.nodes['Background']
if hdr:
    env = nt.nodes.new('ShaderNodeTexEnvironment')
    env.image = bpy.data.images.load(hdr)
    nt.links.new(env.outputs['Color'], bg.inputs['Color'])
    bg.inputs['Strength'].default_value = 1.0
else:
    sky = nt.nodes.new('ShaderNodeTexSky')
    try:
        sky.sky_type = 'NISHITA'
        sky.sun_elevation = math.radians(35)
        sky.sun_rotation = math.radians(60)
    except Exception:
        pass
    nt.links.new(sky.outputs['Color'], bg.inputs['Color'])
    bg.inputs['Strength'].default_value = 0.12
sc.world = world


def area(name, loc, energy, color, size_):
    d = bpy.data.lights.new(name, 'AREA')
    d.energy, d.color, d.size = energy, color, size_
    o = bpy.data.objects.new(name, d)
    o.location = loc
    sc.collection.objects.link(o)
    tgt = GW @ Vector((0, 0, 0))
    o.rotation_euler = (tgt - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()


area('key', (4, 0, 6), cfg_all.get('_key_e', 500), (1.0, 0.95, 0.88), 4)
area('rim', (-3, 9, 3), 350, (0.8, 0.88, 1.0), 3)
area('fill', tuple(cfg_all.get('_fill_loc', (-4, -1, 0))), cfg_all.get('_fill_e', 120), (0.9, 0.95, 1.0), 5)

sc.render.engine = 'CYCLES'
sc.cycles.device = 'CPU'
sc.cycles.samples = samples
sc.cycles.use_denoising = True
sc.render.film_transparent = True
sc.render.resolution_x = int(res * 16 / 9)
sc.render.resolution_y = res
sc.view_settings.view_transform = 'AgX'
sc.view_settings.look = 'AgX - Medium High Contrast'
sc.render.image_settings.color_mode = 'RGBA'
sc.render.filepath = out

# muzzle position in the frame
bpy.context.view_layer.update()
from bpy_extras.object_utils import world_to_camera_view
vs = [GW @ v.co for v in gun.data.vertices]
fwd = max(v.y for v in vs)
tip = [v for v in vs if v.y > fwd - 0.05]
c = sum(tip, Vector()) / len(tip)
uv = world_to_camera_view(sc, cam, c)
print('MUZZLE', round(uv.x, 4), round(1 - uv.y, 4))
if out != 'NONE':
    bpy.ops.render.render(write_still=True)
print('WROTE', out)
