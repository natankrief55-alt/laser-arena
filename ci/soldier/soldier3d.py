# Soldier with a rifle: aims at the camera, ducks, fires, runs, gets hit, falls. People: Microsoft Rocketbox (MIT), rifle: CC0.
# blender -b --factory-startup --python soldier3d.py -- <W> <outdir> <samples> <scale%> [frames|all|part/parts] [side]
import bpy, math, sys, os, json
sys.path.insert(0, os.environ.get("REAL", os.path.dirname(os.path.abspath(__file__))))
from mathutils import Vector as V, Matrix as M, Quaternion as Q
A = sys.argv[sys.argv.index('--') + 1:]; W, OUT, SAMPLES, PCT = A[0], os.path.abspath(A[1]), int(A[2]), int(A[3]); PART = A[4] if len(A) > 4 and '/' in A[4] else None; ONLY = None if PART or len(A) < 5 or A[4] == 'all' else [int(x) for x in A[4].split(',')]; SIDE = len(A) > 5
CW, CH, DIST, EYE = 420, 560, 7.0, 1.45
rad = math.radians
bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "real")); from rocket import load, WHO
CIV = '_' in os.environ.get("WHO", ""); ELITE = bool(os.environ.get("ELITE"))
arm, PB, skin = load(os.environ.get("WHO", "03"), *([1.0, (1, 1), (1, 1, 1)] if CIV else [1.04, (.12, .20), (.8, .86, 1), .16] if ELITE else []))
upd = bpy.context.view_layer.update; AW = arm.matrix_world.copy()
def rest():
    for b in arm.pose.bones: b.matrix_basis.identity()
    arm.matrix_world = AW; upd()
rest(); REST = {k: (arm.matrix_world @ b.matrix).copy() for k, b in PB.items()}
P = lambda n: arm.matrix_world @ PB[n].head
def setw(n, m): PB[n].matrix = arm.matrix_world.inverted() @ m; upd()
def turn(n, q, about=None):  # turn a bone in world space about its own head
    m = arm.matrix_world @ PB[n].matrix; c = about or m.translation; setw(n, M.Translation(c) @ q.to_matrix().to_4x4() @ M.Translation(-c) @ m)
def aimb(n, child, to): turn(n, (P(child) - P(n)).rotation_difference(to - P(n)))
def ik(a, b, c, target, pole):  # two-bone reach, the middle joint bends toward pole
    s, l1, l2 = P(a), (P(b) - P(a)).length, (P(c) - P(b)).length; d = target - s; L = min(d.length, (l1 + l2) * .998); u = d.normalized(); x = (l1 * l1 - l2 * l2 + L * L) / (2 * L); h = math.sqrt(max(0, l1 * l1 - x * x)); p = (pole - u * pole.dot(u)).normalized()
    aimb(a, b, s + u * x + p * h); aimb(b, c, s + u * L)
X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1)); R = lambda ax, d: Q(ax, rad(d))
# ---- rifle
import kit
GUN = kit.group(kit.m4(), "gun")
GRIP, GUARD, BUTT, MUZ = V((.012, 0, -.045)), V((.31, 0, .025)), V((-.222, 0, .03)), V((.636, 0, .062))
def place(butt, direction, roll=0, up=Z):  # gun +x points along direction
    x = direction.normalized(); y = up.cross(x).normalized(); z = x.cross(y); m = M((x, y, z)).transposed(); m = m @ M.Rotation(rad(roll), 3, 'X'); m4 = m.to_4x4(); m4.translation = butt - m @ BUTT; GUN.matrix_world = m4; upd()
G = lambda p: GUN.matrix_world @ p
GD = lambda v: (GUN.matrix_world.to_3x3() @ v).normalized()
def hand(side, wrist_to, fingers, palm, curl, thumb=20):  # fingers: way the knuckles point, palm: way the palm faces
    h = side + 'Hand'; f = (P(h + 'Middle1') - P(h)).normalized(); across = (P(h + 'Index1') - P(h + 'Ring1')).normalized(); n = f.cross(across) * (-1 if side == 'Right' else 1); n = (n - f * n.dot(f)).normalized()  # palm normal
    a = M((f, n, f.cross(n))).transposed(); F = fingers.normalized(); N = (palm - F * palm.dot(F)).normalized(); b = M((F, N, F.cross(N))).transposed(); turn(h, (b @ a.transposed()).to_quaternion())
    ax = F.cross(N)
    for fg in ('Index', 'Middle', 'Ring', 'Pinky'):
        for j in (1, 2, 3):
            if h + fg + str(j) in PB: turn(h + fg + str(j), Q(ax, rad(curl if not (fg == 'Index' and side == 'Right') else curl * .45)))
    if h + 'Thumb1' in PB: turn(h + 'Thumb1', Q(F, rad(thumb if side == 'Right' else -thumb)))
# ---- pose from numbers
BASE = dict(hx=0, hy=-.05, hz=.965, hyaw=-34, hpitch=4, hroll=0, lean=9, sroll=0, tyaw=-6, lx=-.17, ly=.21, lz=0, lyaw=4, lp=0, rx=.17, ry=-.24, rz=0, ryaw=-42, rp=0, bx=0, by=.0, bz=0, gyaw=0, gpitch=-1.5, groll=0, head=1, nod=0, hold=1, wx=0)
def lerp(a, b, t): return {k: a[k] + (b[k] - a[k]) * t for k in a}
def mk(**k): d = dict(BASE); d.update(k); return d
def legs(p):
    for s, sx in (('Left', 'l'), ('Right', 'r')):
        y = p[sx + 'yaw']; f = V((-math.sin(rad(y)), math.cos(rad(y)), 0)); ank = V((p[sx + 'x'], p[sx + 'y'], .106 + p[sx + 'z']))
        ik(s + 'UpLeg', s + 'Leg', s + 'Foot', ank, f + V((-.12 if s == 'Left' else .12, 0, .15)))
        rm = REST[s + 'Foot'].to_3x3(); q = R(Z, y) @ R(X, p[sx + 'p']); t = (REST[s + 'ToeBase'].translation - REST[s + 'Foot'].translation); splay = math.degrees(math.atan2(-t.x, t.y)); m = (q @ R(Z, -splay)).to_matrix().to_4x4() @ rm.to_4x4(); m.translation = P(s + 'Foot'); setw(s + 'Foot', m)
def torso(p):
    side = R(Z, p['hyaw'] + p['tyaw'])
    ax = side @ X; fw = side @ Y
    for b in ('Spine', 'Spine1', 'Spine2'): turn(b, Q(ax, rad(-p['lean'] / 3)) @ Q(fw, rad(p['sroll'] / 3)) @ R(Z, p['tyaw'] / 3))
def arms(p):
    if p['hold'] > .5:
        d = R(Z, p['gyaw']) @ R(X, p['gpitch']) @ Y; turn('RightShoulder', R(Z, 10) @ R(Y, 4)); turn('LeftShoulder', R(Z, -14)); sh = P('RightArm'); place(sh + V((-.075 + p['bx'], .065 + p['by'], .035 + p['bz'])), d, p['groll'])
        gx, gz, gy = GD(X), GD(Z), GD(Y)
        # wrist sits behind and above the grip; the palm wraps it from the right
        ik('RightArm', 'RightForeArm', 'RightHand', G(GRIP) - gx * .075 + gz * .012 - gy * .032, V((.75, -.25, -.8))); hand('Right', None, gx * .82 - gz * .45, gy, 48, 25)
        ik('LeftArm', 'LeftForeArm', 'LeftHand', G(GUARD) - gx * .075 - gz * .055 + gy * .045, V((-.55, .1, -1))); hand('Left', None, gx * .8 - gy * .38 + gz * .28, gz * .9 - gy * .5, 42, 30)
    else:
        for s, k in (('Left', -1), ('Right', 1)):
            sh = P(s + 'Arm'); u = R(Z, p['hyaw']); ik(s + 'Arm', s + 'ForeArm', s + 'Hand', sh + u @ V((k * .28, .10, -.32 - .1 * p['hz'])), u @ V((k * .6, -1, 0)))
def grip(pr, pl, left=True, right=True):  # both hands to the rifle, elbows toward the poles
    gx, gz, gy = GD(X), GD(Z), GD(Y)
    if right: ik('RightArm', 'RightForeArm', 'RightHand', G(GRIP) - gx * .075 + gz * .012 - gy * .032, pr); hand('Right', None, gx * .82 - gz * .45, gy, 48, 25)
    if left: ik('LeftArm', 'LeftForeArm', 'LeftHand', G(GUARD) - gx * .075 - gz * .055 + gy * .045, pl); hand('Left', None, gx * .8 - gy * .38 + gz * .28, gz * .9 - gy * .5, 42, 30)
def look(p, tgt):
    e = P('Head') + Z * .1; d = (tgt - e).normalized(); f0 = (arm.matrix_world @ PB['Head'].matrix).to_3x3() @ (REST['Head'].to_3x3().transposed() @ Y)
    q = f0.rotation_difference(d); k = max(0, min(1, p['head'])); turn('Neck', Q().slerp(q, .4 * k)); f0 = (arm.matrix_world @ PB['Head'].matrix).to_3x3() @ (REST['Head'].to_3x3().transposed() @ Y); turn('Head', Q().slerp(f0.rotation_difference(d), k))
    u0 = (arm.matrix_world @ PB['Head'].matrix).to_3x3() @ (REST['Head'].to_3x3().transposed() @ Z); r = u0.cross(Z).dot(d); turn('Head', Q(d, math.asin(max(-1, min(1, r))) * k) if k else Q()); turn('Head', R(Y, 9 * k) @ R(X, -p['nod']))
CAM = V((0, DIST, EYE))
def pose(p):
    rest(); q = R(Z, p['hyaw']) @ R(X, -p['hpitch']) @ R(Y, p['hroll']); m = q.to_matrix().to_4x4() @ REST['Hips'].to_3x3().to_4x4(); m.translation = V((p['hx'], p['hy'], p["hz"] * .905)); setw("Hips", m); legs(p); torso(p); look(p, CAM); arms(p)
_o = set(bpy.data.objects); bpy.ops.import_scene.fbx(filepath=os.environ.get("REAL", os.path.dirname(os.path.abspath(__file__))) + "/run.fbx"); SRC = next(o for o in bpy.data.objects if o not in _o and o.type == "ARMATURE"); SRC.hide_render = True
for o in [o for o in bpy.data.objects if o not in _o and o.type == "MESH"]: o.hide_render = True
def run(t, yaw, p):  # body from motion capture (Rocketbox, 23 frames a cycle), rifle carried across the chest, eyes on the player
    rest(); f = 1 + 23 * t; sc.frame_set(int(f), subframe=f - int(f)); H = M.Rotation(math.pi, 4, "Z"); D = {}
    for k, b in PB.items():
        if "Hand" not in k: D[k] = (H @ SRC.matrix_world @ SRC.pose.bones[b.name].matrix).to_quaternion()
    hz = (SRC.matrix_world @ SRC.pose.bones["Bip01 Pelvis"].head).z * 1.04
    for k in ("Hips", "Spine", "Spine1", "Spine2", "Neck", "Head", *[s + j for s in ("Left", "Right") for j in ("Shoulder", "Arm", "ForeArm", "UpLeg", "Leg", "Foot", "ToeBase")]):
        m = D[k].to_matrix().to_4x4(); m.translation = V((0, 0, hz)) if k == "Hips" else P(k); setw(k, m)
    h = P("Hips"); fw = P('Head') - h; lt = P('LeftUpLeg') - P('RightUpLeg'); face = V((lt.y, -lt.x, 0)).normalized()
    spin = R(Z, yaw) @ Q(Z, math.atan2(-Y.cross(face).z * -1, Y.dot(face)) * -1); m = arm.matrix_world; arm.matrix_world = M.Translation(V((.09 * math.sin(rad(yaw)), 0, 0))) @ spin.to_matrix().to_4x4() @ M.Translation(V((-h.x, -h.y, 0))) @ m; upd()
    look(dict(head=.85, nod=0), CAM); u = R(Z, yaw); sh = (P('RightArm') + P('LeftArm')) / 2; bob = math.sin(t * 4 * math.pi) * .012
    if CIV: return
    place(sh + u @ V((.20, .10, -.10 + bob)), u @ V((-.62, .62, -.36)), 0); grip(u @ V((.8, -.6, -.5)), u @ V((-.8, -.3, -.7)))
AIM = mk(bz=-.03, gpitch=-2.5); LOW = mk(hz=.40, hy=-.14, hpitch=14, lean=46, ly=.27, ry=-.36, rp=-48, rz=.05, ryaw=-30, bz=-.20, by=.02, gpitch=4, nod=4, gyaw=30)
MID = lerp(LOW, AIM, .5); MID.update(lean=30, gpitch=-4, gyaw=24, bz=-.16)
ease = lambda t: t * t * (3 - 2 * t)
def rise(t): return lerp(LOW, MID, ease(t) * 2) if ease(t) < .5 else lerp(MID, AIM, ease(t) * 2 - 1)
HIT = mk(hyaw=-47, lean=-5, tyaw=-16, sroll=10, hy=-.10, hz=.93, gpitch=5, gyaw=20, bz=-.10, nod=-8, head=.75)
D1 = mk(hyaw=-48, lean=-10, tyaw=-14, sroll=8, hy=-.16, hz=.84, gpitch=10, gyaw=40, bz=-.12, head=.4, nod=10); D2 = mk(hyaw=-55, hpitch=-24, lean=6, hy=-.34, hz=.46, sroll=16, hroll=10, tyaw=-10, ly=.30, ry=-.10, gpitch=8, gyaw=50, bz=-.10, head=.1, rp=-14); D3 = mk(hx=-.06, hyaw=-62, hpitch=-80, hroll=14, lean=-4, hy=-.42, hz=.15, ly=.38, lx=.0, ry=.26, rx=.42, rz=.02, gpitch=-4, gyaw=72, bz=.05, by=.05, head=0)
# head and rifle just over the cover: the hard target of the later waves
PEEK = lerp(LOW, AIM, .5); PEEK.update(hz=.66, lean=17, hpitch=6, nod=0, head=1, gpitch=-1.5, gyaw=0, bz=-.02, by=.0, hyaw=-34)
def snap(): return {k: b.matrix_basis.copy() for k, b in PB.items()}, arm.matrix_world @ PB['Hips'].matrix, GUN.matrix_world.copy()
def mix(a, b, t):  # between two whole poses: joints turn, the hips travel, the hands stay on the rifle
    m = lambda x, y: M.LocRotScale(x.translation.lerp(y.translation, t), x.to_quaternion().slerp(y.to_quaternion(), t), None)
    rest(); setw('Hips', m(a[1], b[1]))
    for k, p in PB.items():
        if k != 'Hips': p.matrix_basis = m(a[0][k], b[0][k])
    upd(); low = min(min(P(s + 'Foot').z - .106, P(s + 'ToeBase').z - .03) for s in ('Left', 'Right'))
    if low < 0: h = arm.matrix_world @ PB['Hips'].matrix; h.translation.z -= low; setw('Hips', h)
    GUN.matrix_world = m(a[2], b[2]); upd(); grip(V((.78, -.4, -.65)), V((-.68, -.1, -.85)))
def halt(yaw, t):  # out of the run, down behind the cover
    run(0, yaw, None); a = snap(); pose({**LOW, 'nod': 0}); b = snap(); mix(a, b, ease(t)); look(dict(head=.9, nod=0), CAM)
def key(t, *ks):  # smooth way through poses at given times
    for (t0, a), (t1, b) in zip(ks, ks[1:]):
        if t <= t1: return lerp(a, b, ease(max(0, (t - t0) / (t1 - t0))))
    return ks[-1][1]
def walk(t):  # walks at the player, rifle up: each foot is planted 60% of the step
    def foot(u):
        u %= 1; L = .20
        if u < .6: k = u / .6; return L - 2 * L * k, 0, (12 * (1 - k * 4) if k < .25 else -26 * max(0, (k - .7) / .3))
        k = (u - .6) / .4; return -L + 2 * L * ease(k), .10 * math.sin(math.pi * k), -26 + 38 * k
    (ly, lz, lp), (ry, rz, rp) = foot(t), foot(t + .5); w = 2 * math.pi * t
    pose(mk(hz=.925 - .016 * math.cos(2 * w), hx=-.022 * math.sin(w), hyaw=-26 + 5 * math.cos(w), tyaw=-14 - 5 * math.cos(w), lx=-.12, rx=.12, ly=ly - .02, lz=lz + .02 * max(0, -lp / 26), lp=lp, ry=ry - .06, rz=rz + .02 * max(0, -rp / 26), rp=rp, lyaw=6, ryaw=-26, lean=12, bz=-.03, gpitch=-2.5))
def throw(t):  # left hand keeps the rifle low, the right arm goes back and over
    body = key(t, (0, mk(lean=8, hyaw=-34)), (.38, mk(lean=-7, hyaw=-58, tyaw=-20, hy=-.12, hz=.93, sroll=8)), (.62, mk(lean=20, hyaw=-8, tyaw=10, hy=.05, hz=.93)), (1, mk(lean=12, hyaw=-20, tyaw=0, hy=0, hz=.95)))
    pose(body); u = R(Z, body['hyaw'] * .5); sh = P('LeftArm'); place(sh + u @ V((.30, .06, -.30)), u @ V((-.55, .62, .42)), 0); grip(X, V((-.8, -.2, -.7)), right=False)
    s = P('RightArm'); pts = [(0, (.12, .22, -.42)), (.22, (.34, -.20, -.12)), (.40, (.36, -.38, .22)), (.54, (.20, .10, .52)), (.64, (.02, .48, .22)), (.80, (-.10, .42, -.28)), (1, (.02, .34, -.36))]
    for (t0, a), (t1, b) in zip(pts, pts[1:]):
        if t <= t1: o = V(a).lerp(V(b), (t - t0) / (t1 - t0)); break
    ik('RightArm', 'RightForeArm', 'RightHand', s + R(Z, -14) @ o, V((.8, -.7, -.3))); f = (P('RightHand') - P('RightForeArm')).normalized(); hand('Right', None, f, V((0, 1, -.2)), 60 if t < .56 else 18, 20)
    BALL.hide_render = t >= .56; BALL.location = P('RightHand') + f * .10 + V((0, .035, 0))
D1 = mk(hyaw=-46, lean=-8, tyaw=-16, sroll=9, hy=-.13, hz=.88, gpitch=6, gyaw=30, bz=-.12, head=.4, nod=8)
F1 = mk(hyaw=-24, lean=30, hz=.80, hy=-.02, nod=26, head=.4, gpitch=-22, bz=-.12, sroll=-6); F2 = mk(hyaw=-10, hpitch=8, lean=34, hz=.47, hy=-.02, lx=-.15, rx=.16, ly=-.28, ry=-.34, lz=.05, rz=.05, lp=-58, rp=-60, ryaw=-18, nod=34, head=.2, gpitch=-34, bz=-.16, sroll=-10); F3 = mk(hx=.17, hyaw=-16, hpitch=76, hroll=-6, lean=12, hz=.17, hy=.16, lx=-.13, rx=.20, ly=-.62, ry=-.52, lz=.02, rz=.03, lp=-70, rp=-74, lyaw=14, ryaw=-30, head=0, gpitch=-4, gyaw=-24, bz=-.02, by=.10)
S1 = {**PEEK, 'nod': -14, 'head': .4, 'lean': 4, 'sroll': 12, 'gyaw': 26, 'gpitch': 14}; S2 = {**LOW, 'hz': .30, 'hy': -.24, 'hyaw': -52, 'hpitch': -14, 'lean': 22, 'sroll': 20, 'head': .1, 'nod': 30, 'gyaw': 44, 'gpitch': -10}
fall = lambda t: 1 - math.cos(t * math.pi / 2)  # faster and faster, like a real drop
C = lambda n, k, fn, f=None: [(n, i, fn, f(i) if f else i / max(1, k - 1)) for i in range(k)]
FR = C('aim', 1, lambda t: pose(AIM)) + C('rise', 18, lambda t: pose(rise(t))) + C('lift', 10, lambda t: pose(lerp(LOW, PEEK, ease(t)))) + C('peek', 1, lambda t: pose(PEEK))
FR += C('fire', 5, lambda t: pose(lerp(AIM, mk(by=-.045, bz=-.022, gpitch=.6, lean=5, hyaw=-37, hy=-.062, nod=-2), t)), lambda i: [.8, 1, .62, .3, .1][i]) + C('peekfire', 4, lambda t: pose(lerp(PEEK, {**PEEK, 'by': -.045, 'gpitch': 1.4, 'lean': 14, 'nod': -2}, t)), lambda i: [.9, 1, .5, .15][i])
FR += C('hit', 12, lambda t: pose(lerp(AIM, HIT, t)), lambda i: [.35, .72, .94, 1, .97, .88, .75, .6, .44, .28, .14, .05][i])
FR += C('die', 26, lambda t: pose(lerp(AIM, D1, ease(t / .3)) if t < .3 else (lerp(D1, D2, (t - .3) / .38) if t < .68 else lerp(D2, D3, fall((t - .68) / .32)))), lambda i: min(1, (i + 1) / 24))
FR += C('fall', 24, lambda t: pose(lerp(AIM, F1, ease(t / .28)) if t < .28 else (lerp(F1, F2, (t - .28) / .30) if t < .58 else lerp(F2, F3, fall((t - .58) / .42)))), lambda i: min(1, (i + 1) / 22))
FR += C('slump', 14, lambda t: pose(lerp(PEEK, S1, ease(t / .35)) if t < .35 else lerp(S1, S2, ease((t - .35) / .65))), lambda i: (i + 1) / 14)
for n, y in (('left', -90), ('right', 90), ('nearleft', -30), ('nearright', 30)): FR += C(n, 20, lambda t, y=y: run(t, y, None), lambda i: i / 20) + C(n + 'stop', 10, lambda t, y=y: halt(y, t), lambda i: (i + 1) / 10)
FR += C('walk', 20, walk, lambda i: i / 20) + C('throw', 20, throw)
bpy.ops.mesh.primitive_uv_sphere_add(radius=.034, segments=20, ring_count=12); BALL = bpy.context.object; BALL.scale.z = 1.25; BALL.hide_render = True; bm_ = bpy.data.materials.new('ball'); bm_.use_nodes = True; bm_.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (.05, .07, .03, 1); bm_.node_tree.nodes['Principled BSDF'].inputs['Roughness'].default_value = .5; BALL.data.materials.append(bm_)

# ---- civilians: kneeling with the hands on the head, getting up, running for it
def civ(p, up, t):
    pose(p); k = 1 - up
    for s, d in (('Left', -1), ('Right', 1)):
        hd = P('Head'); sh = P(s + 'Arm'); on = hd + V((d * .095, -.055, .135 + .004 * math.sin(t * 6.28 + d))); off = sh + V((d * .13, .10, -.46)); ik(s + 'Arm', s + 'ForeArm', s + 'Hand', on * k + off * up, V((d * 1, .15 - .9 * up, .1))); f = V((-d * .75, -.45, .35)) * k + V((0, .2, -1)) * up; hand(s, None, f, V((0, .35, -1)) * k + V((-d, 0, 0)) * up, 16 + 12 * up, 8)
KNEEL = mk(hold=0, hyaw=-14, hz=.47, hy=.02, hpitch=-3, lean=13, tyaw=0, lx=-.13, rx=.13, ly=-.30, ry=-.33, lz=.07, rz=.07, lp=-62, rp=-62, lyaw=6, ryaw=-22, head=.55, nod=-16)
STAND = mk(hold=0, hyaw=-14, hz=1.0, hy=0, hpitch=2, lean=6, tyaw=0, lx=-.12, rx=.12, ly=.08, ry=-.10, lyaw=4, ryaw=-24, head=.9)
if CIV:
    FR = [('fear', i, lambda t: civ(lerp(KNEEL, {**KNEEL, 'lean': 18, 'nod': -22, 'hx': .012, 'sroll': 3}, .5 - .5 * math.cos(2 * math.pi * t)), 0, t), i / 8) for i in range(8)]
    HALF = {**lerp(KNEEL, STAND, .45), 'ly': .20, 'lp': 0, 'ry': -.42, 'rp': -46, 'lean': 24, 'hz': .70}
    FR += [('up', i, lambda t: civ(lerp(KNEEL, HALF, t * 2) if t < .5 else lerp(HALF, STAND, t * 2 - 1), ease(t), 0), (i + 1) / 6) for i in range(6)]
    FR += [('side', i, lambda t: run(t, -90, None), i / 12) for i in range(12)] + [('front', i, lambda t: run(t, -20, None), i / 12) for i in range(12)]
# ---- look
w = bpy.data.worlds.new('w'); w.use_nodes = True; sc.world = w; nt = w.node_tree; bg = nt.nodes['Background']; tc = nt.nodes.new('ShaderNodeTexCoord'); sp = nt.nodes.new('ShaderNodeSeparateXYZ'); rp = nt.nodes.new('ShaderNodeValToRGB'); mr = nt.nodes.new('ShaderNodeMapRange'); mr.inputs[1].default_value = -1
nt.links.new(tc.outputs['Generated'], sp.inputs[0]); nt.links.new(sp.outputs['Z'], mr.inputs[0]); nt.links.new(mr.outputs[0], rp.inputs[0]); e = rp.color_ramp.elements; e[0].color = (.12, .11, .10, 1); e[1].color = (1.1, 1.15, 1.25, 1); e.new(.52).color = (.40, .42, .45, 1); nt.links.new(rp.outputs[0], bg.inputs['Color']); bg.inputs['Strength'].default_value = .8
def area(loc, en, size, col): d = bpy.data.lights.new('l', 'AREA'); d.energy, d.size, d.color = en, size, col; o = bpy.data.objects.new('l', d); o.location = loc; o.rotation_euler = (V((0, 0, 1)) - V(loc)).to_track_quat('-Z', 'Y').to_euler(); sc.collection.objects.link(o)
area((-2.5, 3.5, 4.5), 420, 2, (1, .96, .9)); area((4, 2, 2.2), 90, 3, (.85, .92, 1)); area((1, -4, 3.5), 380, 2, (.88, .94, 1))
cd = bpy.data.cameras.new('c'); cam = bpy.data.objects.new('c', cd); sc.collection.objects.link(cam); sc.camera = cam; TALL = 2.16  # metres shown top to bottom at the soldier's distance
if SIDE: cam.location = V((-DIST, 0, 1.0)); cam.rotation_euler = (rad(90), 0, rad(-90))
else: cam.location = CAM; cam.rotation_euler = (rad(90), 0, rad(180)); cd.shift_y = (.98 - EYE) / TALL
cd.sensor_fit = 'VERTICAL'; cd.sensor_height = 24; cd.lens = 24 * DIST / TALL
sc.render.engine = 'CYCLES'; sc.cycles.samples = SAMPLES; sc.cycles.use_denoising = True; sc.cycles.max_bounces = 5; sc.render.use_persistent_data = False; sc.render.film_transparent = True; sc.render.resolution_x, sc.render.resolution_y, sc.render.resolution_percentage = CW, CH, PCT; sc.view_settings.view_transform = 'AgX'; sc.view_settings.look = 'AgX - Medium High Contrast'; sc.render.image_settings.color_mode = 'RGBA'
from bpy_extras.object_utils import world_to_camera_view as wc
os.makedirs(OUT, exist_ok=True); info = []
if PART: ONLY = list(range(int(PART.split('/')[0]), len(FR), int(PART.split('/')[1])))
for i, (clip, k, fn, t) in enumerate(FR):
    if ONLY is not None and i not in ONLY: continue
    for o in [GUN, *GUN.children_recursive]: o.hide_render = CIV
    BALL.hide_render = True; fn(t); m = wc(sc, cam, G(MUZ)); hd = wc(sc, cam, P('Head') + Z * .1); ch = wc(sc, cam, P('Spine2')); info.append((i, clip, k, [round(v, 4) for v in (m.x, 1 - m.y, hd.x, 1 - hd.y, ch.x, 1 - ch.y)])); sc.render.filepath = f'{OUT}/f_{i:03d}.png'; bpy.ops.render.render(write_still=True)
fl = wc(sc, cam, V((0, 0, 0))); json.dump({'frames': info, 'floor': 1 - fl.y, 'tall': TALL}, open(f'{OUT}/info_{info[0][0]:03d}.json', 'w')); print('SOLDIER DONE', len(FR), 'floor', round(1 - fl.y, 4), [(c, sum(1 for f in FR if f[0] == c)) for c in dict.fromkeys(f[0] for f in FR)])
