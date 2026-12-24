# Menu pictures: posed soldiers and props inside photographed places.
import sys, os; HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
A_ = sys.argv[sys.argv.index('--') + 1:]; WHAT, OUTF, PW, N_ = A_[0], os.path.abspath(A_[1]), int(A_[2]), int(A_[3])
sys.argv = ['x', '--', os.path.dirname(HERE), OUTF, '1', '100']
os.environ.setdefault('REAL', HERE)
src = open(HERE + '/../soldier/soldier3d.py', encoding='utf8').read().split('# ---- look')[0]
MEN = {}
for who in ('03', '01', '04') if WHAT not in ('home', 'drones') else ('03',):
    os.environ['WHO'] = who; ns = {'__name__': 'x', '__file__': HERE + '/../soldier/soldier3d.py'}; exec(src.replace("bpy.ops.wm.read_factory_settings(use_empty=True)", "pass" if MEN else "bpy.ops.wm.read_factory_settings(use_empty=True)"), ns); MEN[who] = ns
import bpy, math; sc = bpy.context.scene; AIM, mk, V, M, Q = (MEN['03'][k] for k in ('AIM', 'mk', 'V', 'M', 'Q'))
def pose(p, who='03'): global CUR; CUR = MEN[who]; CUR['pose'](p)
CUR = MEN['03']; upd = CUR['upd']
import kit
from kit import *
KR = kit.R
rad = math.radians
def stamp(at, yaw=0):
    """Freezes the current pose and stands it at [at], turned by [yaw]."""
    upd(); dg = bpy.context.evaluated_depsgraph_get(); T = M.Translation(V(at)) @ M.Rotation(rad(yaw), 4, 'Z'); out = []
    for o in CUR['skin'] + list(CUR['GUN'].children):
        me = bpy.data.meshes.new_from_object(o.evaluated_get(dg)); n = bpy.data.objects.new('s', me); n.matrix_world = T @ o.matrix_world; sc.collection.objects.link(n); out.append(n)
    return out
def done():
    for m in MEN.values():
        for o in m['skin'] + list(m['GUN'].children): o.hide_render = True
def camera(loc, at, lens, fstop=0, focus=None, w=900, h=700):
    c = bpy.data.cameras.new('c'); o = bpy.data.objects.new('c', c); sc.collection.objects.link(o); sc.camera = o; o.location = loc; o.rotation_euler = (V(at) - V(loc)).to_track_quat('-Z', 'Y').to_euler(); c.lens = lens
    if fstop: c.dof.use_dof = True; c.dof.aperture_fstop = fstop; c.dof.focus_distance = focus or (V(at) - V(loc)).length
    cycles(sc, N_, PW, int(PW * h / w), False)
def floor(): bpy.ops.mesh.primitive_plane_add(size=40); bpy.context.object.is_shadow_catcher = True
def props(name, loc, yaw=0, k=1):
    ob = prop(name); lo = min((o.matrix_world @ V(c)).z for o in ob for c in o.bound_box); cx = sum((V(c)).x for o in ob for c in o.bound_box) / (8 * len(ob)); cy = sum((V(c)).y for o in ob for c in o.bound_box) / (8 * len(ob)); g = group(ob)
    for o in ob: o.data.transform(M.Translation((-cx, -cy, -lo)))
    g.location = loc; g.rotation_euler.z = rad(yaw); g.scale = (k,) * 3; return g
def haze(d, col=(.7, .8, 1), size=30):  # dust in the air makes light visible
    bpy.ops.mesh.primitive_cube_add(size=size); o = bpy.context.object; m = bpy.data.materials.new('h'); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear(); a = nt.nodes.new('ShaderNodeOutputMaterial'); v = nt.nodes.new('ShaderNodeVolumePrincipled'); v.inputs['Density'].default_value = d; v.inputs['Color'].default_value = (*col, 1); nt.links.new(v.outputs[0], a.inputs['Volume']); o.data.materials.append(m); return o
READY = mk(gpitch=-24, bz=-.16, lean=5, nod=0, hyaw=-24)
if WHAT == 'solo':
    pose(AIM); stamp((0, 0, 0)); done(); floor(); props('concrete_road_barrier', (.05, .75, 0), 4); props('wooden_military_crate', (-1.5, .3, 0), 24)
    hdri(KR + '/h/burnt.hdr', 1.1, 200); area((-2.5, -2.5, 3), (0, 0, 1.2), 260, 1, (1, .55, .25)); area((2.6, 2.2, 2.6), (0, 0, 1.3), 90, 1.4, (.8, .9, 1)); camera((.4, 3.5, 1.35), (-.05, 0, 1.2), 42, 2.4, 3.4)
elif WHAT == 'ffa':
    pose(AIM, '01'); stamp((0, 0, 0)); done(); floor(); hdri(KR + '/h/garage.hdr', .5, 90); area((1.6, -2.2, 2.6), (0, 0, 1.4), 330, .8, (1, .25, .18)); area((-2.2, 1.8, 2.2), (0, 0, 1.4), 70, 1.2, (.85, .92, 1)); camera((-.3, 2.6, 1.5), (-.06, 0, 1.38), 42, 2.0, 2.3)
elif WHAT == 'teams':
    for i, (x, y, yaw, p, who) in enumerate(((-.80, .3, 26, READY, '03'), (-1.62, -.7, 14, AIM, '01'), (.80, .3, -30, READY, '04'), (1.62, -.7, -12, AIM, '03'))): pose(p, who); stamp((x, y, 0), yaw)
    done(); floor(); hdri(KR + '/h/depot.hdr', .55, 20); area((-3.6, -1.4, 2.8), (-1.3, 0, 1.2), 420, 1, (.12, .4, 1)); area((3.6, -1.4, 2.8), (1.3, 0, 1.2), 420, 1, (1, .13, .1)); area((0, 4.5, 3), (0, 0, 1.2), 160, 2, (.95, .97, 1)); camera((0, 4.9, 1.4), (0, 0, 1.12), 42, 2.8, 4.8)
elif WHAT == 'splash':
    pose(READY); stamp((.0, 0, 0)); pose(AIM, '01'); stamp((-1.5, -1.3, 0), 10); pose(READY, '04'); stamp((1.5, -1.5, 0), -16); done(); floor(); hdri(KR + '/h/depot.hdr', .35, 20); area((-2.5, -3.5, 3.4), (0, 0, 1.2), 700, 1, (.55, .75, 1)); area((3, -3, 3), (0, 0, 1.2), 380, 1, (1, .6, .3)); area((-1.5, 4, 2.6), (0, 0, 1.3), 60, 2, (.9, .95, 1)); camera((0, 4.4, 1.2), (0, 0, 1.2), 40, 2.8, 4.3, 2400, 1080)
elif WHAT == 'drones':
    done(); floor(); ds = open(os.environ['DRONES'], encoding='utf8').read().split("w = bpy.data.worlds.new")[0].replace("bpy.ops.wm.read_factory_settings(use_empty=True)", "pass")
    for kind, at, yaw, k in (('quad', (-.05, .2, 1.75), 158, .52), ('quad', (1.5, -2.6, 2.3), 200, .52)):
        sys.argv = ['x', '--', kind, OUTF, '1']; ns = {}; exec(ds, ns); ns['root'].location = at; ns['root'].rotation_euler = (.06, 0, rad(yaw)); ns['root'].scale = (k,) * 3
    hdri(KR + '/h/burnt.hdr', .9, 200); area((-2.5, 1.5, 3.4), (0, 0, 1.7), 240, 1, (1, .85, .7)); area((2, -2.5, 3.2), (0, 0, 1.7), 320, 1, (.7, .85, 1)); camera((0, 3.4, 1.35), (0, 0, 1.66), 40, 2.8, 3.2)
elif WHAT == 'icon':  # two real players, red against blue; icon.py adds the beams
    import json; mz = {}
    for n, who, at, yaw in (('r', '03', (.47, .1, 0), 34), ('b', '01', (-.50, -.05, 0), -50)):
        pose(AIM, who); stamp(at, yaw); T = M.Translation(V(at)) @ M.Rotation(rad(yaw), 4, 'Z'); mz[n] = [T @ CUR['G'](CUR['MUZ']), (T.to_3x3() @ CUR['GD'](CUR['X']))]
    done(); hdri(KR + '/h/garage.hdr', .05, 90)
    area((2.6, .9, 2.0), (.6, 0, 1.5), 210, .7, (1, .05, .03)); area((-2.6, .9, 2.0), (-.6, 0, 1.5), 260, .7, (.03, .22, 1)); area((0, 3.4, 2.7), (0, 0, 1.45), 105, 1.2, (1, .97, .93))
    area((1.5, -1.8, 2.5), (.6, 0, 1.5), 620, .5, (1, .10, .05)); area((-1.5, -1.8, 2.5), (-.6, 0, 1.5), 700, .5, (.06, .3, 1))
    camera((.02, 3.6, 1.5), (.02, 0, 1.44), 66, 0, None, 700, 700); upd()
    from bpy_extras.object_utils import world_to_camera_view as wc
    json.dump({k: [list(wc(sc, sc.camera, a)), list(wc(sc, sc.camera, a + d * 1.2))] for k, (a, d) in mz.items()}, open(OUTF[:-4] + '.json', 'w'))
elif WHAT.startswith('podium'):  # podium1..3: how many stand on it; the names go over the steps in the app
    import json; from bpy_extras.object_utils import world_to_camera_view as wc
    CNT = int(WHAT[-1]); WIN = mk(gpitch=34, bz=-.20, by=.05, lean=-3, nod=-3, hyaw=-18, gyaw=38); STEP = ((0, .60, WIN, '03', -8, (1, .62, .16)), (1.12, .36, READY, '01', -10, (.55, .72, 1)), (-1.12, .22, READY, '04', 12, (1, .36, .14))); tops = []
    def metal(col, rough, em=0):
        m = bpy.data.materials.new('p'); m.use_nodes = True; b = m.node_tree.nodes['Principled BSDF']; b.inputs['Base Color'].default_value = (*col, 1); b.inputs['Metallic'].default_value = 0 if em else .85; b.inputs['Roughness'].default_value = rough; b.inputs['Emission Color'].default_value = (*col, 1); b.inputs['Emission Strength'].default_value = em; return m
    def box(at, size, m, bev=.012): bpy.ops.mesh.primitive_cube_add(size=1, location=at); o = bpy.context.object; o.scale = size; bpy.ops.object.transform_apply(location=False, rotation=False); d = o.modifiers.new('b', 'BEVEL'); d.width = bev; d.segments = 3; o.data.materials.append(m)
    steel = metal((.045, .055, .07), .38); dark = metal((.02, .024, .03), .5)
    for i, (x, h, p, who, yaw, col) in enumerate(STEP):
        box((x, 0, h / 2), (1.1, 1.0, h), steel); box((x, 0, h + .012), (1.06, .96, .024), dark); box((x, .505, h - .045), (1.0, .012, .022), metal(col, .4, 3.5), .002)
        bpy.ops.object.text_add(location=(x, .507, h * .42), rotation=(rad(90), 0, rad(180))); o = bpy.context.object; o.data.body = str(i + 1); o.data.size = min(.46, h * .8); o.data.extrude = .012; o.data.align_x = 'CENTER'; o.data.align_y = 'CENTER'; o.data.materials.append(metal(col, .35, 1.3)); tops.append((x, .5, h))
        if i < CNT: pose(p, who); stamp((x, -.05, h + .024), yaw)
    done(); floor(); hdri(KR + '/h/depot.hdr', .13, 20); area((-1.2, -3.2, 4.2), (0, 0, 1.8), 620, .9, (1, .72, .34)); area((2.8, -2.4, 3), (.9, 0, 1.4), 380, .8, (.25, .5, 1)); area((-3.4, -2, 3), (-1, 0, 1.2), 300, .8, (1, .25, .12)); area((1.0, 4.2, 3.4), (0, 0, 1.7), 230, 1.6, (1, .95, .88)); haze(.012)
    camera((-1.15, 6.1, 1.45), (-1.15, 0, 1.17), 36, 3.2, 6.0, 2400, 1080); upd(); json.dump([list(wc(sc, sc.camera, V(t)))[:2] for t in tops], open(OUTF[:-4] + '.json', 'w'))
elif WHAT == 'home':
    done(); floor(); props('concrete_road_barrier_02', (-3.1, -1.4, 0), 24); props('old_military_crate', (2.9, -.9, 0), -28); props('wooden_military_crate', (3.0, -1.9, 0), 12); props('metal_jerrycan_green' if os.path.exists(KR + '/m/metal_jerrycan_green') else 'ammo_box', (2.05, -.3, 0), 30)
    hdri(KR + '/h/depot.hdr', .5, 20); area((-1.5, -5, 4.5), (0, 0, 0), 500, 2, (.6, .78, 1)); camera((0, 5.2, 1.5), (0, 0, 1.25), 30, 1.8, 3.6, 2400, 1080)
sc.render.filepath = OUTF; sc.render.image_settings.file_format = 'PNG'; bpy.ops.render.render(write_still=True); print('SCENE', WHAT)
