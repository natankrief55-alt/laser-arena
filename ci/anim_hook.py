# Real reload, animated in 3D and rendered as a frame sequence with motion blur.
# Runs inside hand_render.py (layer 'anim'): gun, both hands, forearms and the new
# magazine already exist; the left hand + magazine are at their "seated" pose.
import math
from mathutils import Vector, Matrix, Euler, Quaternion
NF = int(os.environ.get('NF', '24')) if 'os' in dir() else 24
import os
NF = int(os.environ.get('NF', '24'))
OUTDIR = os.environ['OUTDIR']
A = P.get('anim', {})
sc.frame_start, sc.frame_end = 0, NF - 1
sc.render.fps = 30
sc.render.use_motion_blur = True
sc.render.motion_blur_shutter = 0.6

def empty(name, mw):
    e = bpy.data.objects.new(name, None)
    sc.collection.objects.link(e)
    e.matrix_world = mw
    return e

pivot_w = GW @ Vector(P.get('pivot', (0, 0, 0)))
rig = empty('RIG', Matrix.Translation(pivot_w) @ GW.to_3x3().normalized().to_4x4())
lh = empty('LH', rig.matrix_world.copy())
bpy.context.view_layer.update()

def parent(o, p):
    mw = o.matrix_world.copy()
    o.parent = p
    o.matrix_parent_inverse = p.matrix_world.inverted()
    o.matrix_world = mw

left_objs = []
fa_r = None
for side, h, arm, mesh, wrist_w, fwd in hands:
    fa = bpy.data.objects.get(f'forearm_{side}')
    if side == 'r':
        parent(arm, rig)
        # the forearm doesn't roll with the wrist: it follows the wrist position only
        if fa:
            fa_r = fa
            fa_off = fa.location - wrist_w
            fa_arm = arm
    else:
        parent(arm, lh)
        if fa: parent(fa, lh)
        left_objs += [arm, mesh] + ([fa] if fa else [])
parent(gun, rig)
parent(lh, rig)
# old magazine = copy of the new one, seated in the gun
newmag = mag_obj
oldmag = None
if newmag is not None:
    oldmag = newmag.copy(); oldmag.data = newmag.data.copy(); sc.collection.objects.link(oldmag)
    for ch in newmag.children:
        c2 = ch.copy(); sc.collection.objects.link(c2); c2.parent = oldmag
    parent(newmag, rig)
    parent(oldmag, rig)
    if A.get('shell'):
        oldmag.hide_render = True
bpy.context.view_layer.update()

rig0 = rig.matrix_world.copy()
rig_loc0, rig_q0 = rig.location.copy(), rig.rotation_euler.to_quaternion() if rig.rotation_mode != 'QUATERNION' else rig.rotation_quaternion.copy()
rig.rotation_mode = 'QUATERNION'; rig.rotation_quaternion = rig_q0
for o in (lh, newmag, oldmag):
    if o is not None:
        o.rotation_mode = 'QUATERNION'
lh_loc0, lh_q0 = lh.location.copy(), lh.rotation_quaternion.copy()
nm_loc0 = newmag.location.copy() if newmag else None
nm_q0 = newmag.rotation_quaternion.copy() if newmag else None
om_loc0 = oldmag.location.copy() if oldmag else None
om_q0 = oldmag.rotation_quaternion.copy() if oldmag else None

def ss(x):
    x = max(0.0, min(1.0, x)); return x * x * (3 - 2 * x)
def eo(x):
    x = max(0.0, min(1.0, x)); return 1 - (1 - x) ** 3
def ei(x):
    x = max(0.0, min(1.0, x)); return x ** 3

lift = A.get('lift', [-0.35, 0, 0.45])      # world move toward centre/up (gun-local axes of the camera view)
roll = math.radians(A.get('roll', 28))       # tilt the magwell toward the support hand
tilt = math.radians(A.get('tilt', 12))       # muzzle up
far = Vector(A.get('far', [-0.9, -1.6, -2.6]))   # where the support hand comes from (rig local)
cycles = A.get('cycles', 1)

def pose_at(t):
    env = ss(t / 0.16) if t < 0.16 else (1.0 if t < 0.84 else 1 - ss((t - 0.84) / 0.16))
    # small kick when the magazine is slapped home / slide racked
    kick = 0.0
    if A.get('shell'):
        out = {'env': env, 'kick': 0.0}
        # each cycle: hand comes in with a shell, pushes it into the port, leaves
        a, b = 0.16, 0.84
        lhk = None; mk = None; vis = False
        if a <= t < b:
            f = (t - a) / (b - a) * cycles; c = f - math.floor(f)
            if c < 0.45: k = 1 - eo(c / 0.45); push = 0
            elif c < 0.62: k = 0; push = ss((c - 0.45) / 0.17)
            else: k = ei((c - 0.62) / 0.38); push = 1
            vis = True
            lhk = far * k + Vector((0, 0.18 * push, 0))
            mk = (far * k + Vector((0, 0.18 * push, 0))) if c < 0.62 else None
        out.update(lh=lhk, mag=mk, magvis=vis and (mk is not None), old=None, oldvis=False)
        return out
    # magazine guns
    old = None; oldvis = True
    if t >= 0.18:
        d = (t - 0.18) / 0.3
        old = Vector((0.05 * d, -0.1 * d, -0.12 * min(1, d * 4) - 6.0 * max(0, d - 0.1) ** 2))
        if d > 1: oldvis = False
    lhk = None; mk = None; vis = False
    if 0.26 <= t < 0.56:
        k = 1 - eo((t - 0.26) / 0.30); lhk = far * k + Vector((0, 0, -0.32)) * (1 - k * 0) * 1.0; mk = lhk; vis = True
        lhk = far * k + Vector((0, 0, -0.32)); mk = lhk
    elif 0.56 <= t < 0.64:
        p = ss((t - 0.56) / 0.08); lhk = Vector((0, 0, -0.32 * (1 - p))); mk = lhk; vis = True
    elif 0.64 <= t < 0.7:
        p = (t - 0.64) / 0.06; lhk = Vector((0, 0, 0.04 * math.sin(p * math.pi))); mk = Vector((0, 0, 0)); vis = True
        kick = 0.04 * math.sin(p * math.pi)
    elif 0.7 <= t < 0.86:
        k = ei((t - 0.7) / 0.16); lhk = far * k; mk = Vector((0, 0, 0)); vis = True
    elif t >= 0.86:
        mk = Vector((0, 0, 0)); vis = False
    if 0.8 <= t < 0.86:
        kick += 0.05 * math.sin((t - 0.8) / 0.06 * math.pi)   # slide / charging handle
    return {'env': env, 'kick': kick, 'lh': lhk, 'mag': mk, 'magvis': mk is not None, 'old': old, 'oldvis': oldvis and old is not None and t < 0.5, 'lhvis': vis}

for f in range(NF):
    t = f / (NF - 1)
    sc.frame_set(f)
    st = pose_at(t)
    e = st['env']
    rig.location = rig_loc0 + rig0.to_3x3() @ Vector(lift) * e + rig0.to_3x3() @ Vector((0, -st['kick'], 0))
    rig.rotation_quaternion = rig_q0 @ Euler((tilt * e + st['kick'] * 1.5, roll * e, 0)).to_quaternion()
    rig.keyframe_insert('location', frame=f); rig.keyframe_insert('rotation_quaternion', frame=f)
    if fa_r is not None:
        bpy.context.view_layer.update()
        wr = fa_arm.matrix_world @ fa_arm.data.bones['wrist'].head_local
        fa_r.location = wr + fa_off
        fa_r.keyframe_insert('location', frame=f)
    lhv = st.get('lh') is not None
    off = st['lh'] if lhv else far * 3
    lh.location = lh_loc0 + off
    # hand turns slightly as it travels
    k = min(1.0, off.length / max(0.01, far.length))
    lh.rotation_quaternion = lh_q0 @ Euler((0.0, -0.6 * k, 0.3 * k)).to_quaternion()
    lh.keyframe_insert('location', frame=f); lh.keyframe_insert('rotation_quaternion', frame=f)
    for o in left_objs:
        o.hide_render = not lhv
        o.keyframe_insert('hide_render', frame=f)
    if newmag is not None:
        mv = st.get('mag')
        newmag.location = nm_loc0 + (mv if mv is not None else far * 3)
        if mv is not None and lhv and mv.length > 0:
            newmag.rotation_quaternion = nm_q0 @ Euler((0.0, -0.6 * k, 0.3 * k)).to_quaternion()
        else:
            newmag.rotation_quaternion = nm_q0
        newmag.hide_render = not (st.get('magvis') or t < 0.18) if not A.get('shell') else not st.get('magvis')
        # before the old one drops, the seated magazine is the old one
        if not A.get('shell') and t < 0.18:
            newmag.hide_render = True
        newmag.keyframe_insert('location', frame=f); newmag.keyframe_insert('rotation_quaternion', frame=f); newmag.keyframe_insert('hide_render', frame=f)
        for ch in newmag.children:
            ch.hide_render = newmag.hide_render; ch.keyframe_insert('hide_render', frame=f)
    if oldmag is not None and not A.get('shell'):
        ov = st.get('old')
        oldmag.location = om_loc0 + (ov if ov is not None else Vector((0, 0, 0)))
        oldmag.rotation_quaternion = om_q0 @ Euler((0.9 * max(0, t - 0.2), 0.0, 0.4 * max(0, t - 0.2))).to_quaternion()
        oldmag.hide_render = not (t < 0.18 or st.get('oldvis'))
        oldmag.keyframe_insert('location', frame=f); oldmag.keyframe_insert('rotation_quaternion', frame=f); oldmag.keyframe_insert('hide_render', frame=f)
        for ch in oldmag.children:
            ch.hide_render = oldmag.hide_render; ch.keyframe_insert('hide_render', frame=f)

# constant interpolation for visibility, linear for motion (frames are dense)
sc.render.filepath = os.path.join(OUTDIR, 'f_')
sc.render.image_settings.file_format = 'PNG'
bpy.ops.render.render(animation=True)
print('ANIM DONE')
