"""Gloved first-person hands (MIT WebXR hand model) holding a CC0 Quaternius gun.

python3 hand_render.py <cfg.json> <weapon> <out.png|NONE> [res] [samples] [pose] [debug]

pose: name of an entry in cfg[weapon]['poses'] (default 'idle'); each pose can
override gun/hand placement so the reload can be rendered as a sequence.
debug: 'side' / 'top' renders orthographic helper views.
"""
import json
import math
import os
import sys
sys.path.insert(0, os.environ['VM'])

import bpy
from mathutils import Euler, Matrix, Vector

A = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else sys.argv[1:]
cfg_all = json.load(open(A[0]))
wid, out = A[1], A[2]
res = int(A[3]) if len(A) > 3 else 360
samples = int(A[4]) if len(A) > 4 else 24
pose_name = A[5] if len(A) > 5 else 'idle'
debug = A[6] if len(A) > 6 else ''
layer = ''
if debug.startswith('L:'):
    layer, debug = debug[2:], ''
if layer in ('lhand', 'lhandE', 'anim'):
    pose_name = 'lhand'
W = cfg_all[wid]
P = dict(W)
P.update(W.get('poses', {}).get(pose_name, {}))
G = cfg_all['_global']

bpy.ops.wm.read_factory_settings(use_empty=True)
from real_guns import load_real, metres
gun, real_mag, GT = load_real(wid)
if W.get('cut_stock') is not None:
    # the stock sits against the shoulder, out of view: cut it off with a capped end
    bpy.context.view_layer.objects.active = gun
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.mesh.bisect(plane_co=(0, W['cut_stock'], 0), plane_no=(0, -1, 0), use_fill=True, clear_inner=False, clear_outer=True)
    bpy.ops.object.mode_set(mode='OBJECT')
gun.location = Vector(P['gun_loc'])
gun.rotation_mode = 'XYZ'
gun.rotation_euler = Euler([math.radians(a) for a in P['gun_rot']])
bpy.context.view_layer.update()
GW = gun.matrix_world.copy()
sc = bpy.context.scene


def euler_m(deg):
    return Euler([math.radians(a) for a in deg]).to_matrix().to_4x4()


# hand base frame: fingers (local -Z) -> gun +Y, back of hand (local +X) -> gun +X, thumb (local +Y) -> gun +Z
BASE = Matrix.Rotation(math.radians(90), 4, 'X')


def add_hand(side, h):
    """Import a hand, place its wrist at h['pt'] (gun space or world), curl fingers."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.environ['VM'] + f'/hand/{"right" if side == "r" else "left"}.glb')
    new = [o for o in bpy.data.objects if o not in before]
    for o in new:
        if o.name.startswith('Icosphere'):
            bpy.data.objects.remove(o)
    new = [o for o in bpy.data.objects if o not in before]
    arm = [o for o in new if o.type == 'ARMATURE'][0]
    mesh = [o for o in new if o.type == 'MESH'][0]
    s = h.get('scale', G.get('hand_scale', 8.5))
    wrist_local = arm.data.bones['wrist'].head_local.copy()
    # pivot at the wrist
    frame = GW if not h.get('world') else Matrix.Identity(4)
    base = BASE if side == 'r' else Matrix.Rotation(math.radians(90), 4, 'X') @ Matrix.Scale(-1, 4, Vector((1, 0, 0)))
    if 'fingers' in h:
        f = Vector(h['fingers']).normalized()
        b = Vector(h['back'])
        b = (b - f * b.dot(f)).normalized()
        X = b if side == 'r' else -b
        Z = -f
        Y = Z.cross(X)
        R = Matrix((X, Y, Z)).transposed().to_4x4()
        M = frame @ Matrix.Translation(Vector(h['pt'])) @ euler_m(h.get('rot', (0, 0, 0))) @ R @ Matrix.Scale(s, 4) @ Matrix.Translation(-wrist_local)
    elif side == 'r':
        M = frame @ Matrix.Translation(Vector(h['pt'])) @ euler_m(h.get('rot', (0, 0, 0))) @ BASE @ Matrix.Scale(s, 4) @ Matrix.Translation(-wrist_local)
    else:
        M = frame @ Matrix.Translation(Vector(h['pt'])) @ euler_m(h.get('rot', (0, 0, 0))) @ Matrix.Rotation(math.radians(90), 4, 'X') @ Matrix.Scale(s, 4) @ Matrix.Translation(-wrist_local)
    arm.matrix_world = M
    bpy.context.view_layer.update()
    # The WebXR joints are not parented, so do the forward kinematics here:
    # every joint rotates itself and everything after it about its own head.
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode='POSE')
    curls = h.get('curl', {})
    sgn = 1 if side == 'r' else -1

    def chain(names, steps):
        T = Matrix.Identity(4)
        for i, n in enumerate(names):
            bone = arm.data.bones[n]
            hd = bone.head_local
            if i < len(steps) and steps[i] is not None:
                R = Matrix.Identity(4)
                for axis, ang in steps[i]:
                    R = R @ Matrix.Rotation(math.radians(ang), 4, Vector(axis))
                T = T @ Matrix.Translation(hd) @ R @ Matrix.Translation(-hd)
            arm.pose.bones[n].matrix = T @ bone.matrix_local
            bpy.context.view_layer.update()

    for f in ('index', 'middle', 'ring', 'pinky'):
        a = curls.get(f, curls.get('all', [60, 70, 50]))
        spread = a[3] if len(a) > 3 else 0
        Y = (0, sgn, 0)
        names = [f'{f}-finger-phalanx-proximal', f'{f}-finger-phalanx-intermediate', f'{f}-finger-phalanx-distal', f'{f}-finger-tip']
        chain(names, [[((1, 0, 0), spread * sgn), (Y, a[0])], [(Y, a[1])], [(Y, a[2])], None])
    th = curls.get('thumb', [0, 0, 0, 0, 0])
    # thumb steps: metacarpal swings (about Z: toward palm/fingers, about X: across), then bends
    tn = ['thumb-metacarpal', 'thumb-phalanx-proximal', 'thumb-phalanx-distal', 'thumb-tip']
    chain(tn, [[((1, 0, 0), th[3] * sgn if len(th) > 3 else 0), ((0, 0, 1), th[4] * sgn if len(th) > 4 else 0), ((0, 0, 1), 0)],
               [((1, 0, 0), th[0] * sgn)], [((1, 0, 0), th[1] * sgn)], [((1, 0, 0), th[2] * sgn)]])
    wr = h.get('wrist_bend')
    if wr:
        pb = arm.pose.bones['wrist']
        pb.rotation_mode = 'XYZ'
        pb.rotation_euler = Euler([math.radians(a) for a in wr])
    bpy.ops.object.mode_set(mode='OBJECT')
    bpy.context.view_layer.update()
    wrist_w = arm.matrix_world @ arm.data.bones['wrist'].head_local
    # forearm direction: away from the fingers, configurable
    fwd = (arm.matrix_world.to_3x3() @ Vector((0, 0, -1))).normalized()
    return arm, mesh, wrist_w, fwd


hands = []
for side in ('r', 'l'):
    h = P.get(f'hand_{side}')
    if layer in ('mag', 'nomag') and side == 'l':
        h = None
    if layer == 'mag' and side == 'r':
        h = None
    if h:
        hands.append((side, h) + add_hand(side, h))


# ---------------- materials ----------------
def node(nt, t):
    return nt.nodes.new(t)


def leather(name, base, rough, grain=600, wrinkle=8.0, bump=0.35, spec=0.55, coat=0.15):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = base
    b.inputs['Roughness'].default_value = rough
    for k, v in (('Specular IOR Level', spec), ('Coat Weight', coat), ('Coat Roughness', 0.35), ('Sheen Weight', 0.0)):
        if k in b.inputs:
            b.inputs[k].default_value = v
    tc = node(nt, 'ShaderNodeTexCoord')
    g = node(nt, 'ShaderNodeTexVoronoi')
    g.inputs['Scale'].default_value = grain
    nt.links.new(tc.outputs['Object'], g.inputs['Vector'])
    w = node(nt, 'ShaderNodeTexNoise')
    w.inputs['Scale'].default_value = wrinkle
    w.inputs['Detail'].default_value = 8
    nt.links.new(tc.outputs['Object'], w.inputs['Vector'])
    mix = node(nt, 'ShaderNodeMath')
    mix.operation = 'MULTIPLY_ADD'
    mix.inputs[1].default_value = 0.25
    nt.links.new(g.outputs['Distance'], mix.inputs[0])
    nt.links.new(w.outputs['Fac'], mix.inputs[2])
    bp = node(nt, 'ShaderNodeBump')
    bp.inputs['Strength'].default_value = bump
    bp.inputs['Distance'].default_value = 0.02
    nt.links.new(mix.outputs[0], bp.inputs['Height'])
    nt.links.new(bp.outputs['Normal'], b.inputs['Normal'])
    # roughness variation
    mr = node(nt, 'ShaderNodeMapRange')
    mr.inputs['To Min'].default_value = rough - 0.12
    mr.inputs['To Max'].default_value = rough + 0.12
    nt.links.new(w.outputs['Fac'], mr.inputs['Value'])
    nt.links.new(mr.outputs['Result'], b.inputs['Roughness'])
    return m


def fabric(name, base):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = base
    b.inputs['Roughness'].default_value = 0.95
    for k, v in (('Specular IOR Level', 0.0), ('Sheen Weight', 0.0), ('Coat Weight', 0.0)):
        if k in b.inputs:
            b.inputs[k].default_value = v
    tc = node(nt, 'ShaderNodeTexCoord')
    wv = node(nt, 'ShaderNodeTexWave')
    wv.inputs['Scale'].default_value = 60
    wv.inputs['Distortion'].default_value = 2
    nt.links.new(tc.outputs['Object'], wv.inputs['Vector'])
    fold = node(nt, 'ShaderNodeTexNoise')
    fold.inputs['Scale'].default_value = 2.5
    fold.inputs['Detail'].default_value = 4
    nt.links.new(tc.outputs['Object'], fold.inputs['Vector'])
    add = node(nt, 'ShaderNodeMath')
    add.operation = 'MULTIPLY_ADD'
    add.inputs[1].default_value = 0.08
    nt.links.new(wv.outputs['Fac'], add.inputs[0])
    nt.links.new(fold.outputs['Fac'], add.inputs[2])
    bp = node(nt, 'ShaderNodeBump')
    bp.inputs['Strength'].default_value = 0.5
    nt.links.new(add.outputs[0], bp.inputs['Height'])
    nt.links.new(bp.outputs['Normal'], b.inputs['Normal'])
    # digital camouflage, the same cloth the soldiers wear
    snap = node(nt, "ShaderNodeVectorMath"); snap.operation = "SNAP"; snap.inputs[1].default_value = (0.05,) * 3
    nt.links.new(tc.outputs["Object"], snap.inputs[0])
    cn = node(nt, "ShaderNodeTexNoise"); cn.inputs["Scale"].default_value = 2.6; cn.inputs["Detail"].default_value = 5; cn.inputs["Roughness"].default_value = 0.75
    nt.links.new(snap.outputs[0], cn.inputs["Vector"])
    rp = node(nt, "ShaderNodeValToRGB"); rp.color_ramp.interpolation = "CONSTANT"; e = rp.color_ramp.elements
    e[0].position, e[0].color = 0, (0.045, 0.050, 0.036, 1); e[1].position, e[1].color = 0.45, (0.115, 0.118, 0.085, 1)
    e.new(0.56).color = (0.24, 0.225, 0.17, 1)
    nt.links.new(cn.outputs["Fac"], rp.inputs[0]); nt.links.new(rp.outputs[0], b.inputs["Base Color"])
    return m


glove = leather('glove', tuple(G.get('glove', (0.012, 0.012, 0.013))) + (1,), G.get('glove_rough', 0.36))
knuckle = leather('knuckle', (0.03, 0.032, 0.035, 1), 0.3, grain=200, wrinkle=3, bump=0.1)
sleeve_m = fabric('sleeve', tuple(G.get('sleeve', (0.03, 0.035, 0.03))) + (1,))
cuff_m = leather('cuff', (0.012, 0.012, 0.013, 1), 0.7, grain=900, wrinkle=20, bump=0.2, spec=0.15, coat=0.0)

for side, h, arm, mesh, wrist_w, fwd in hands:
    mesh.data.materials.clear()
    mesh.data.materials.append(glove)
    for p in mesh.data.polygons:
        p.use_smooth = True
    sub = mesh.modifiers.new('sub', 'SUBSURF')
    sub.levels = sub.render_levels = 2
    # forearm: tapered cylinder from the wrist back toward the camera/bottom
    back = Vector(h.get('forearm_dir', (0, -1, -0.6)))
    if not h.get('world'):
        back = GW.to_3x3() @ back
    back.normalize()
    L = h.get('forearm_len', 6.0)
    r0 = h.get('wrist_r', 0.33)
    bpy.ops.mesh.primitive_cone_add(vertices=72, radius1=r0 * 1.12, radius2=r0 * 1.42, depth=L, end_fill_type='TRIFAN')
    fa = bpy.context.object
    # cloth: rings of folds bunching up toward the wrist, plus a stitched cuff
    import bmesh
    from mathutils import noise as mnoise
    bmf = bmesh.new()
    bmf.from_mesh(fa.data)
    long_e = [e for e in bmf.edges if abs(e.verts[0].co.z - e.verts[1].co.z) > L * 0.9]
    bmesh.ops.subdivide_edges(bmf, edges=long_e, cuts=170, use_grid_fill=False)
    for v in bmf.verts:
        rr = math.hypot(v.co.x, v.co.y)
        if rr < r0 * 0.5:
            continue
        zz = v.co.z + L / 2
        ang = math.atan2(v.co.y, v.co.x)
        if zz < 0.16:
            d = 0.012 if zz > 0.02 else -0.01
        else:
            near = math.exp(-zz * 0.55)
            warp = mnoise.noise(Vector((math.cos(ang) * 1.3, math.sin(ang) * 1.3, zz * 0.9 + (7 if side == 'l' else 0))))
            fold = 1 - abs(math.sin(zz * 5.2 + warp * 4.5 + math.sin(ang) * 0.9))
            d = (0.055 * near + 0.018) * (fold ** 2 - 0.35) + 0.05 * warp
        k = 1 + d / rr
        v.co.x *= k
        v.co.y *= k
    bmf.to_mesh(fa.data)
    bmf.free()
    fa.name = f'forearm_{side}'
    q = back.to_track_quat('Z', 'Y')
    fa.rotation_mode = 'QUATERNION'
    fa.rotation_quaternion = q
    fa.location = wrist_w + back * (L / 2 + h.get('forearm_gap', -0.05))
    fa.data.materials.append(sleeve_m)
    for p in fa.data.polygons:
        p.use_smooth = True
    es = fa.modifiers.new('es', 'EDGE_SPLIT')
    es.split_angle = math.radians(50)
    # velcro strap
    if h.get('strap', False):
      pass
    else:
      continue
    bpy.ops.mesh.primitive_cylinder_add(vertices=40, radius=r0 * 1.14, depth=0.16)
    st = bpy.context.object
    st.rotation_mode = 'QUATERNION'
    st.rotation_quaternion = q
    st.location = wrist_w + back * 0.32
    st.data.materials.append(knuckle)
    bev = st.modifiers.new('bev', 'BEVEL')
    bev.width = 0.04
    bev.segments = 3

# ---------------- gun materials (same treatment as the gun-only renders) ----------------
for m in []:
    if not m or not m.use_nodes:
        continue
    nt = m.node_tree
    b = next((n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'), None)
    if not b:
        continue
    for l in list(nt.links):
        if l.to_node == b and l.to_socket.name == 'Alpha':
            nt.links.remove(l)
    b.inputs['Alpha'].default_value = 1.0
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
    bev.samples = 4
    bev.inputs['Radius'].default_value = G.get('bevel', 0.035)
    # fine machining/stipple texture on top of the rounded edges
    tx = nt.nodes.new('ShaderNodeTexNoise')
    tx.inputs['Scale'].default_value = 900
    bmp = nt.nodes.new('ShaderNodeBump')
    bmp.inputs['Strength'].default_value = 0.04
    nt.links.new(tx.outputs['Fac'], bmp.inputs['Height'])
    nt.links.new(bev.outputs['Normal'], bmp.inputs['Normal'])
    nt.links.new(bmp.outputs['Normal'], b.inputs['Normal'])
    # worn, lighter edges: blend toward bare steel where the bevel normal turns
    lw = nt.nodes.new('ShaderNodeLayerWeight')
    lw.inputs['Blend'].default_value = 0.12
    nt.links.new(bev.outputs['Normal'], lw.inputs['Normal'])
    mix = nt.nodes.new('ShaderNodeMix')
    mix.data_type = 'RGBA'
    mix.inputs['A'].default_value = base
    mix.inputs['B'].default_value = (0.32, 0.33, 0.35, 1)
    fac = nt.nodes.new('ShaderNodeMath')
    fac.operation = 'MULTIPLY'
    fac.inputs[1].default_value = G.get('edge_wear', 0.35)
    nt.links.new(lw.outputs['Fresnel'], fac.inputs[0])
    nt.links.new(fac.outputs[0], mix.inputs['Factor'])
    nt.links.new(mix.outputs['Result'], b.inputs['Base Color'])

# optional separate magazine for the reload (a box cut from the gun's magazine well)
mag_cfg = P.get('mag') if layer in ('mag', 'lhand', 'anim') else None
if layer in ('nomag', 'anim') and False:
    lo, hi = W['mag_region']
    import bmesh
    bmx = bmesh.new()
    bmx.from_mesh(gun.data)
    dead = [f for f in bmx.faces if all(lo[i] <= v.co[i] <= hi[i] for v in f.verts for i in range(3))]
    bmesh.ops.delete(bmx, geom=dead, context='FACES')
    bmx.to_mesh(gun.data)
    bmx.free()
mag_obj = None
if mag_cfg and real_mag:
    metres(real_mag, GT, GW)
    mag_obj = real_mag
elif mag_cfg:
    kind = mag_cfg.get('kind', 'box')
    sz = Vector(mag_cfg['size'])
    if kind == 'shell':
        bpy.ops.mesh.primitive_cylinder_add(vertices=32, radius=sz.x / 2, depth=sz.z)
        mg = bpy.context.object
        body = leather('shell', (0.55, 0.05, 0.04, 1), 0.35, grain=200, wrinkle=4, bump=0.03)
        mg.data.materials.append(body)
        bpy.ops.mesh.primitive_cylinder_add(vertices=32, radius=sz.x / 2 * 1.05, depth=sz.z * 0.28)
        br = bpy.context.object
        bm_ = bpy.data.materials.new('brass')
        bm_.use_nodes = True
        bb = bm_.node_tree.nodes['Principled BSDF']
        bb.inputs['Base Color'].default_value = (0.75, 0.52, 0.2, 1)
        bb.inputs['Metallic'].default_value = 1
        bb.inputs['Roughness'].default_value = 0.25
        br.data.materials.append(bm_)
        br.location = (0, 0, -sz.z * 0.36)
        br.parent = mg
    else:
        bpy.ops.mesh.primitive_cube_add(size=1)
        mg = bpy.context.object
        mg.scale = sz
        bpy.ops.object.transform_apply(scale=True)
        if kind == 'curved':
            bpy.ops.object.mode_set(mode='EDIT')
            bpy.ops.mesh.subdivide(number_cuts=8)
            bpy.ops.object.mode_set(mode='OBJECT')
            for v in mg.data.vertices:
                t = (sz.z / 2 - v.co.z) / sz.z  # 0 top .. 1 bottom
                v.co.y += mag_cfg.get('curve', 0.35) * t * t
        mm = bpy.data.materials.new('magm')
        mm.use_nodes = True
        mb = mm.node_tree.nodes['Principled BSDF']
        mb.inputs['Base Color'].default_value = (0.03, 0.031, 0.034, 1)
        mb.inputs['Metallic'].default_value = 0.7
        mb.inputs['Roughness'].default_value = 0.38
        mg.data.materials.append(mm)
        bv = mg.modifiers.new('bev', 'BEVEL')
        bv.width = min(sz) * 0.12
        bv.segments = 3
        # base plate
        bpy.ops.mesh.primitive_cube_add(size=1)
        bp_ = bpy.context.object
        bp_.scale = (sz.x * 1.25, sz.y * 1.15, sz.z * 0.07)
        bp_.location = (0, (mag_cfg.get('curve', 0) if kind == 'curved' else 0), -sz.z / 2)
        bp_.data.materials.append(mm)
        bp_.parent = mg
        bv2 = bp_.modifiers.new('bev', 'BEVEL')
        bv2.width = 0.02
        bv2.segments = 2
    frame = GW if not mag_cfg.get('world') else Matrix.Identity(4)
    mg.matrix_world = frame @ Matrix.Translation(Vector(mag_cfg['pt'])) @ euler_m(mag_cfg.get('rot', (0, 0, 0)))
    mag_obj = mg
if layer == 'mag':
    gun.hide_render = True
if layer in ('lhand', 'lhandE'):
    # everything but the left hand (and its magazine) only masks: correct occlusion at the end pose
    gun.is_holdout = True
    for side, h, arm, mesh, wrist_w, fwd in hands:
        if side == 'r':
            mesh.is_holdout = True
    for o in bpy.data.objects:
        if o.name.startswith('forearm_r'):
            o.is_holdout = True

# ---------------- camera + light ----------------
C = dict(G['camera']); C.update(P.get('camera', {}))
cd = bpy.data.cameras.new('cam')
cd.lens = C['lens']
cd.clip_start = 0.05
cam = bpy.data.objects.new('cam', cd)
cam.location = Vector(C['loc'])
cam.rotation_euler = Euler((math.radians(90 + C['pitch']), 0, math.radians(C.get('yaw', 0))))
sc.collection.objects.link(cam)
sc.camera = cam
if debug:
    cd.type = 'ORTHO'
    cd.ortho_scale = G.get("ortho", 3.4)
    c0 = GW @ Vector((0, 0, 0))
    if debug == 'side':
        cam.location = c0 + Vector((12, 0, 0))
        cam.rotation_euler = Euler((math.radians(90), 0, math.radians(90)))
    elif debug == 'left':
        cam.location = c0 + Vector((-12, 0, 0))
        cam.rotation_euler = Euler((math.radians(90), 0, math.radians(-90)))
    elif debug == 'top':
        cam.location = c0 + Vector((0, 0, 12))
        cam.rotation_euler = Euler((0, 0, 0))
    elif debug == 'front':
        cam.location = c0 + Vector((0, 12, 0))
        cam.rotation_euler = Euler((math.radians(90), 0, math.radians(180)))

world = bpy.data.worlds.new('w')
world.use_nodes = True
nt = world.node_tree
bg = nt.nodes['Background']
sky = nt.nodes.new('ShaderNodeTexSky')
try:
    sky.sky_type = 'NISHITA'
    sky.sun_elevation = math.radians(35)
    sky.sun_rotation = math.radians(60)
except Exception:
    pass
sky.sun_disc = False  # the bare sun burns out every flat top
nt.links.new(sky.outputs['Color'], bg.inputs['Color'])
bg.inputs['Strength'].default_value = G.get('sky', 0.12)
sc.world = world


def area(name, loc, energy, color, size_):
    d = bpy.data.lights.new(name, 'AREA')
    d.energy, d.color, d.size = energy, color, size_
    o = bpy.data.objects.new(name, d)
    o.location = loc
    sc.collection.objects.link(o)
    tgt = GW @ Vector((0, 0, 0))
    o.rotation_euler = (tgt - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()


for l in G['lights']:
    area(l['n'], l['loc'], l['e'], tuple(l['c']), l['s'])

sc.render.engine = 'CYCLES'
sc.cycles.device = 'CPU'
sc.cycles.samples = samples
sc.cycles.use_denoising = True
sc.render.film_transparent = True
sc.render.resolution_x = int(res * 16 / 9) if not debug else res
sc.render.resolution_y = res
PAD = float(G.get('pad', 0)) if not debug else 0.0
if PAD:
    sc.render.resolution_y = int(round(res * (1 + PAD)))
    cd.sensor_fit = 'HORIZONTAL'
    cd.shift_y = -PAD * (9 / 16) / 2
sc.view_settings.view_transform = 'AgX'
sc.view_settings.look = 'AgX - Medium High Contrast'
sc.render.image_settings.color_mode = 'RGBA'
sc.render.filepath = out
bpy.context.view_layer.update()

from bpy_extras.object_utils import world_to_camera_view
vs = [GW @ v.co for v in gun.data.vertices]
d = GW.to_3x3() @ Vector((0, 1, 0))
fwd = max(v.dot(d) for v in vs)
tip = [v for v in vs if v.dot(d) > fwd - 0.05]
c = sum(tip, Vector()) / len(tip)
uv = world_to_camera_view(sc, cam, c)
print('MUZZLE', round(uv.x, 4), round((1 - uv.y) * (1 + PAD), 4))
if P.get('magwell'):
    mw = world_to_camera_view(sc, cam, GW @ Vector(P['magwell']))
    print('MAGWELL', round(mw.x, 4), round((1 - mw.y) * (1 + PAD), 4))
gp = world_to_camera_view(sc, cam, GW @ Vector(P.get('pivot', (0, 0, 0))))
print('PIVOT', round(gp.x, 4), round((1 - gp.y) * (1 + PAD), 4))
metres(gun, GT, GW)
bpy.context.view_layer.update()
if layer == 'anim':
    exec(open('' + os.environ['VM'] + '/anim_hook.py', encoding='utf-8').read())
if out != 'NONE' and layer != 'anim':
    if debug:
        bg.inputs['Strength'].default_value = 1
        sc.render.film_transparent = False
    bpy.ops.render.render(write_still=True)
print('WROTE', out)
