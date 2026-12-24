# Soldier with a rifle: aims at the camera, ducks, fires, runs, gets hit, falls. People: Microsoft Rocketbox (MIT), rifle: CC0.
# blender -b --factory-startup --python soldier3d.py -- <W> <outdir> <samples> <scale%> [frames|all] [side]
import bpy, math, sys, os, json
sys.path.insert(0, os.environ.get("REAL", os.path.dirname(os.path.abspath(__file__))))
from mathutils import Vector as V, Matrix as M, Quaternion as Q
A = sys.argv[sys.argv.index('--') + 1:]; W, OUT, SAMPLES, PCT = A[0], os.path.abspath(A[1]), int(A[2]), int(A[3]); ONLY = None if len(A) < 5 or A[4] == 'all' else [int(x) for x in A[4].split(',')]; SIDE = len(A) > 5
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
def look(p, tgt):
    e = P('Head') + Z * .1; d = (tgt - e).normalized(); f0 = (arm.matrix_world @ PB['Head'].matrix).to_3x3() @ (REST['Head'].to_3x3().transposed() @ Y)
    q = f0.rotation_difference(d); k = p['head']; turn('Neck', Q().slerp(q, .4 * k)); f0 = (arm.matrix_world @ PB['Head'].matrix).to_3x3() @ (REST['Head'].to_3x3().transposed() @ Y); turn('Head', Q().slerp(f0.rotation_difference(d), k))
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
    place(sh + u @ V((.20, .10, -.10 + bob)), u @ V((-.62, .62, -.36)), 0); gx, gz, gy = GD(X), GD(Z), GD(Y)
    ik('RightArm', 'RightForeArm', 'RightHand', G(GRIP) - gx * .075 + gz * .012 - gy * .032, u @ V((.8, -.6, -.5))); hand('Right', None, gx * .82 - gz * .45, gy, 48, 25)
    ik('LeftArm', 'LeftForeArm', 'LeftHand', G(GUARD) - gx * .075 - gz * .055 + gy * .045, u @ V((-.8, -.3, -.7))); hand('Left', None, gx * .8 - gy * .38 + gz * .28, gz * .9 - gy * .5, 42, 30)
AIM = mk(bz=-.03, gpitch=-2.5); LOW = mk(hz=.40, hy=-.14, hpitch=14, lean=46, ly=.27, ry=-.36, rp=-48, rz=.05, ryaw=-30, bz=-.20, by=.02, gpitch=4, nod=4, gyaw=30)
MID = lerp(LOW, AIM, .5); MID.update(lean=30, gpitch=-4, gyaw=24, bz=-.16)
ease = lambda t: t * t * (3 - 2 * t)
def rise(t): return lerp(LOW, MID, ease(t) * 2) if ease(t) < .5 else lerp(MID, AIM, ease(t) * 2 - 1)
HIT = mk(hyaw=-52, lean=-7, tyaw=-22, sroll=12, hy=-.10, hz=.93, gpitch=4, gyaw=42, bz=-.10, nod=-8, head=.75)
D1 = mk(hyaw=-48, lean=-10, tyaw=-14, sroll=8, hy=-.16, hz=.84, gpitch=10, gyaw=40, bz=-.12, head=.4, nod=10); D2 = mk(hyaw=-55, hpitch=-24, lean=6, hy=-.34, hz=.46, sroll=16, hroll=10, tyaw=-10, ly=.30, ry=-.10, gpitch=8, gyaw=50, bz=-.10, head=.1, rp=-14); D3 = mk(hx=.24, hyaw=-62, hpitch=-80, hroll=14, lean=-4, hy=-.42, hz=.15, ly=.38, lx=.0, ry=.26, rx=.42, rz=.02, gpitch=-4, gyaw=72, bz=.05, by=.05, head=0)
FR = [('aim', i, lambda t: pose(lerp(AIM, mk(hz=.957, lean=10.2, gpitch=-2.0, bz=-.026, hx=.008), .5 - .5 * math.cos(2 * math.pi * t))), i / 8) for i in range(8)]
FR += [('rise', i, lambda t: pose(rise(t)), i / 9) for i in range(10)]
FR += [('fire', i, lambda t: pose(lerp(AIM, mk(by=-.045, bz=-.022, gpitch=.6, lean=5, hyaw=-37, hy=-.062, nod=-2), t)), [1, .7, .38, .14][i]) for i in range(4)]
FR += [('hit', i, lambda t: pose(lerp(AIM, HIT, t)), [.55, 1, .8, .4][i]) for i in range(4)]
FR += [('die', i, lambda t: pose(lerp(AIM, D1, t / .25) if t < .25 else (lerp(D1, D2, (t - .25) / .35) if t < .6 else lerp(D2, D3, ((t - .6) / .4) ** 1.5))), (i + 1) / 14) for i in range(14)]
FR += [('side', i, lambda t: run(t, -90, None), i / 12) for i in range(12)] + [('front', i, lambda t: run(t, -28, None), i / 12) for i in range(12)]
# head and rifle just over the cover: the hard target of the later waves
PEEK = lerp(LOW, AIM, .5); PEEK.update(hz=.66, lean=17, hpitch=6, nod=0, head=1, gpitch=-1.5, gyaw=0, bz=-.02, by=.0, hyaw=-34)
FR += [('peek', i, lambda t: pose(lerp(PEEK, {**PEEK, 'hz': .652, 'gpitch': -1.0, 'hx': .008}, .5 - .5 * math.cos(2 * math.pi * t))), i / 5) for i in range(5)] + [('peekfire', i, lambda t: pose(lerp(PEEK, {**PEEK, 'by': -.045, 'gpitch': 1.4, 'lean': 14, 'nod': -2}, t)), [1, .6, .25][i]) for i in range(3)]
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
for i, (clip, k, fn, t) in enumerate(FR):
    if ONLY is not None and i not in ONLY: continue
    for o in [GUN, *GUN.children_recursive]: o.hide_render = CIV
    fn(t); m = wc(sc, cam, G(MUZ)); hd = wc(sc, cam, P('Head') + Z * .1); ch = wc(sc, cam, P('Spine2')); info.append((i, clip, k, [round(v, 4) for v in (m.x, 1 - m.y, hd.x, 1 - hd.y, ch.x, 1 - ch.y)])); sc.render.filepath = f'{OUT}/f_{i:02d}.png'; bpy.ops.render.render(write_still=True)
fl = wc(sc, cam, V((0, 0, 0))); json.dump({'frames': info, 'floor': 1 - fl.y, 'tall': TALL}, open(f'{OUT}/info_{info[0][0]:02d}.json', 'w')); print('SOLDIER DONE', len(FR), 'floor', round(1 - fl.y, 4), [(c, sum(1 for f in FR if f[0] == c)) for c in dict.fromkeys(f[0] for f in FR)])
