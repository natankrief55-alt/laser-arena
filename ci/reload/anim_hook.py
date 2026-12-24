# Reload choreography, rendered as a frame sequence. Runs inside hand_render.py
# (layer 'anim'). One left hand really does the work: it grabs the old magazine,
# pulls it out, brings a new one, seats it and works the action.
import json, math, os
from mathutils import Vector, Matrix, Euler

NF = int(os.environ.get('NF', '44'))
OUTDIR = os.environ['OUTDIR']
ONLY = [int(x) for x in os.environ.get('ONLY', '').split(',') if x]
A = P['anim']
sc.render.use_motion_blur = True
sc.render.motion_blur_shutter = float(os.environ.get('SHUTTER', '0.35'))


def smooth(x):
    return x * x * x * (x * (6 * x - 15) + 10)


def track(keys, t):
    """keys: [t, [x,y,z]] or [t, value]; eases between them."""
    if t <= keys[0][0]:
        v = keys[0][1]
        return Vector(v) if isinstance(v, list) else v
    for (a, va), (b, vb) in zip(keys, keys[1:]):
        if t <= b:
            k = smooth((t - a) / (b - a))
            if isinstance(va, list):
                return Vector(va).lerp(Vector(vb), k)
            return va + (vb - va) * k
    v = keys[-1][1]
    return Vector(v) if isinstance(v, list) else v


def empty(name, mw):
    e = bpy.data.objects.new(name, None)
    sc.collection.objects.link(e)
    e.matrix_world = mw
    e.rotation_mode = 'QUATERNION'
    return e


def parent(o, p):
    mw = o.matrix_world.copy()
    o.parent = p
    o.matrix_parent_inverse = p.matrix_world.inverted()
    o.matrix_world = mw


pivot_w = GW @ Vector(P.get('pivot', (0, 0, 0)))
RIG0 = Matrix.Translation(pivot_w) @ GW.to_3x3().normalized().to_4x4()
rig = empty('RIG', RIG0)
# the left hand turns about the palm, i.e. about the seated magazine
palm = Matrix.Translation(GW @ Vector(P['mag']['pt'])) @ GW.to_3x3().normalized().to_4x4()
lh = empty('LH', palm)
rh = empty('RH', RIG0)
bpy.context.view_layer.update()
fa_r = None
for side, h, arm, mesh, wrist_w, fwd_ in hands:
    fa = bpy.data.objects.get(f'forearm_{side}')
    if side == 'r':
        parent(arm, rh)
        fa_r, fa_arm, fa_off = fa, arm, fa.location - wrist_w
    else:
        parent(arm, lh)
        parent(fa, lh)
parent(gun, rig)
SHELL = bool(A.get('shell'))
mag = mag_obj
MAG_LH = palm.inverted() @ mag.matrix_world      # magazine relative to the hand
MAG_RIG = RIG0.inverted() @ mag.matrix_world     # magazine relative to the gun
LH_RIG = RIG0.inverted() @ palm
mag.rotation_mode = 'QUATERNION'

lift, roll, tilt = Vector(A['lift']), math.radians(A['roll']), math.radians(A['tilt'])
env_keys = A['env']


def state(t):
    e = track(env_keys, t)
    # every hit on the gun rings down like a real mass, instead of a single bump
    kz = kr = 0.0
    for ev in A['hits']:
        d = (t - ev[0]) * A['ms'] / 1000
        if d >= 0:
            w = math.exp(-d * 15) * math.sin(d * 34)
            kz += ev[1] * w
            kr += ev[2] * w
    # slow drift: arms are never perfectly still
    drift = Vector((math.sin(t * 9.0) * 0.012, 0, math.sin(t * 13.0 + 1) * 0.012)) * e
    rigm = RIG0 @ Matrix.Translation(lift * e + drift + Vector((0, 0, kz))) @ Euler((tilt * e + kr, roll * e + math.sin(t * 11) * 0.012 * e, 0)).to_matrix().to_4x4()
    off, rot = track(A['hand'], t), track(A['hand_rot'], t)
    lhm = rigm @ LH_RIG @ Matrix.Translation(off) @ Euler([math.radians(a) for a in rot]).to_matrix().to_4x4()
    in_hand = any(a <= t < b for a, b in A['carry'])
    if in_hand:
        magm, vis = lhm @ MAG_LH, True
    else:
        magm, vis = rigm @ MAG_RIG, not SHELL
    r = track(A['right'], t) if A.get('right') else Vector((0, 0, 0))
    return rigm, lhm, magm, vis, rigm @ Matrix.Translation(r)


# put more frames where things move fast, fewer where they hold
N = 1500
cum = [0.0]
prev = state(0)
for i in range(1, N + 1):
    cur = state(i / N)
    d = (cur[1].translation - prev[1].translation).length + 1.6 * (cur[0].translation - prev[0].translation).length + (cur[4].translation - prev[4].translation).length
    hidden = cur[1].translation.z < A.get('off_z', -99)
    cum.append(cum[-1] + min(d, 0.012) * (0.25 if hidden else 1) + A.get('base', 0.0022))
    prev = cur
times, j = [], 0
for f in range(NF):
    want = cum[-1] * f / (NF - 1)
    while j < N and cum[j] < want:
        j += 1
    times.append(j / N)
times[0], times[-1] = 0.0, 1.0

for f, t in enumerate(times):
    rigm, lhm, magm, vis, rhm = state(t)
    for o, m in ((rig, rigm), (lh, lhm), (mag, magm), (rh, rhm)):
        o.matrix_world = m
        o.keyframe_insert('location', frame=f)
        o.keyframe_insert('rotation_quaternion', frame=f)
    bpy.context.view_layer.update()
    fa_r.location = fa_arm.matrix_world @ fa_arm.data.bones['wrist'].head_local + fa_off
    fa_r.keyframe_insert('location', frame=f)
    for o in [mag] + list(mag.children):
        o.hide_render = not vis
        o.keyframe_insert('hide_render', frame=f)
# straight lines between frames, so the blur doesn't overshoot
for o in (rig, lh, mag, rh, fa_r):
    act = o.animation_data.action
    for layer_ in act.layers:
        for strip in layer_.strips:
            for bag in strip.channelbags:
                for fc in bag.fcurves:
                    for kp in fc.keyframe_points:
                        kp.interpolation = 'CONSTANT' if 'hide' in fc.data_path else 'LINEAR'

json.dump({'times': [round(t, 4) for t in times]}, open(os.path.join(OUTDIR, 'times.json'), 'w'))
sc.frame_start, sc.frame_end = 0, NF - 1
sc.render.image_settings.file_format = 'PNG'
sc.render.use_persistent_data = True
sc.render.use_border = True  # nothing ever shows at the far sides
sc.render.border_min_x, sc.render.border_max_x, sc.render.border_min_y, sc.render.border_max_y = 0.08, 0.92, 0.0, 0.75
for f in (ONLY or range(NF)):
    sc.frame_set(f)
    sc.render.filepath = os.path.join(OUTDIR, f'f_{f:02d}.png')
    bpy.ops.render.render(write_still=True)
print('ANIM DONE', len(times))
