# The tactical items of the store, modelled here and lit like the gun portraits.
import sys, os; sys.path.insert(0, os.environ['REAL']); sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from kit import *
import bmesh
name, out, w, n = sys.argv[sys.argv.index('--') + 1:]; w, n = int(w), int(n)
bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene; ALL = []
def add(me, mat, loc=(0, 0, 0), rot=(0, 0, 0), bev=0, name='o'):
    o = bpy.data.objects.new(name, me); sc.collection.objects.link(o); o.location = loc; o.rotation_euler = [rad(a) for a in rot]; me.materials.append(mat); ALL.append(o)
    if bev: b = o.modifiers.new('b', 'BEVEL'); b.width = bev; b.segments = 3; b.limit_method = 'ANGLE'; b.angle_limit = rad(35)
    smooth([o], 38); return o
def lathe(prof, mat, seg=72, **k):  # prof: (radius, z) from the bottom up
    me = bpy.data.meshes.new('l'); bm = bmesh.new(); rings = [[bm.verts.new((r * math.cos(2 * math.pi * i / seg), r * math.sin(2 * math.pi * i / seg), z)) for i in range(seg)] for r, z in prof]
    for a, b in zip(rings, rings[1:]):
        for i in range(seg): bm.faces.new((a[i], a[(i + 1) % seg], b[(i + 1) % seg], b[i]))
    bm.faces.new(rings[0][::-1]); bm.faces.new(rings[-1]); bm.to_mesh(me); bm.free(); return add(me, mat, **k)
def box(sx, sy, sz, mat, bev=.002, **k):
    me = bpy.data.meshes.new('b'); bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1); bmesh.ops.scale(bm, vec=(sx, sy, sz), verts=bm.verts); bm.to_mesh(me); bm.free(); return add(me, mat, bev=bev, **k)
def wire(pts, r, mat, closed=False):
    cu = bpy.data.curves.new('c', 'CURVE'); cu.dimensions = '3D'; cu.bevel_depth = r; cu.bevel_resolution = 5; cu.resolution_u = 10; s = cu.splines.new('NURBS'); s.points.add(len(pts) - 1); s.use_cyclic_u = closed; s.use_endpoint_u = True; s.order_u = 3
    for p, q in zip(s.points, pts): p.co = (*q, 1)
    o = bpy.data.objects.new('w', cu); sc.collection.objects.link(o); cu.materials.append(mat); ALL.append(o); return o
def ring(c, R, r, mat, tilt=0): return wire([(c[0] + R * math.cos(a * math.pi / 8), c[1] + R * math.sin(a * math.pi / 8) * math.sin(rad(tilt)), c[2] + R * math.sin(a * math.pi / 8) * math.cos(rad(tilt))) for a in range(16)], r, mat, True)
def glow(name, col, power):
    m = bpy.data.materials.new(name); m.use_nodes = True; b = m.node_tree.nodes['Principled BSDF']; b.inputs['Base Color'].default_value = (*col, 1); b.inputs['Emission Color'].default_value = (*col, 1); b.inputs['Emission Strength'].default_value = power; return m
def text(s, size, mat, loc, rot, ext=.0002):
    cu = bpy.data.curves.new('t', 'FONT'); cu.body = s; cu.size = size; cu.extrude = ext; cu.align_x = 'CENTER'; cu.align_y = 'CENTER'; o = bpy.data.objects.new('t', cu); sc.collection.objects.link(o); o.location = loc; o.rotation_euler = [rad(a) for a in rot]; cu.materials.append(mat); ALL.append(o)
steel = procedural('steel', (.30, .30, .31), 1, .34, 700, .2, .2); dark = procedural('dark', (.022, .023, .026), .4, .46, 900, .3, .3); olive = procedural('olive', (.070, .080, .036), .1, .55, 700, .35, .35); cloth = procedural('cloth', (.075, .070, .045), 0, .92, 420, 1, .3, .2); white = procedural('white', (.62, .62, .60), 0, .5, 900, .1, .08)
def fuse(z, r, lever):  # striker head, safety lever and pull ring
    lathe([(r * .62, z), (r * .62, z + .010), (r * .44, z + .013), (r * .44, z + .026), (r * .30, z + .030)], steel)
    box(r * .9, r * 1.2, .010, steel, .0015, loc=(r * .28, 0, z + .025)); pts = [(r * .5, 0, z + .031), (r * 1.02, 0, z + .028), (r * 1.22, 0, z + .008), (r * 1.20, 0, z - lever)]
    for y in (-.0032, 0, .0032): wire([(x, y, q) for x, _, q in pts], .0019, steel)
    wire([(-r * .5, -r * .7, z + .020), (r * .5, -r * .3, z + .020)], .0011, steel); ring((-r * .95, -r * .75, z + .010), .0125, .0011, steel, 25)
if name == 'smoke':
    lathe([(.0300, 0), (.0315, .0015), (.0315, .004), (.0305, .005), (.0305, .110), (.0315, .111), (.0315, .1135), (.029, .115), (.016, .117)], olive)
    band = procedural('band', (.42, .46, .47), 0, .5, 800, .2, .15); lathe([(.0307, .080), (.0308, .0805), (.0308, .0975), (.0307, .098)], band); text('SMOKE', .0125, white, (0, -.0309, .052), (90, 0, 0)); fuse(.116, .030, .070)
elif name == 'flash':
    tube = procedural('tube', (.045, .046, .050), .7, .4, 900, .25, .3); lathe([(.024, .008), (.024, .100)], glow('in', (.9, .95, 1), .25)); cage = lathe([(.0285, .006), (.0285, .104), (.0262, .104), (.0262, .006)], tube, 96)
    for k in range(4):
        for i in range(8):
            a = 2 * math.pi * (i + .5 * (k % 2)) / 8; me = bpy.data.meshes.new('h'); bm = bmesh.new(); bmesh.ops.create_cone(bm, cap_ends=True, segments=24, radius1=.0062, radius2=.0062, depth=.02); bm.to_mesh(me); bm.free(); h = bpy.data.objects.new('h', me); sc.collection.objects.link(h); h.location = (.028 * math.cos(a), .028 * math.sin(a), .024 + k * .0205); h.rotation_euler = (0, rad(90), a); h.hide_render = True; m = cage.modifiers.new('x', 'BOOLEAN'); m.object = h; m.solver = 'EXACT'
    for z in (0, .104): lathe([(.0335, z), (.0345, z + .001), (.0345, z + .010), (.0335, z + .011)], tube, 6, bev=.0015)
    fuse(.115, .030, .068)
elif name == 'frag':
    pr = [(.0318 * math.sin(math.pi * i / 40) if 0 < i < 40 else .004, .0318 - .0335 * math.cos(math.pi * i / 40)) for i in range(41)]; lathe(pr, olive); lathe([(.0322, .0305), (.0326, .031), (.0326, .0335), (.0322, .034)], olive); lathe([(.0145, .060), (.0145, .068), (.012, .070)], steel); text('FRAG', .0085, procedural('yel', (.62, .40, .03), 0, .5), (0, -.0318, .040), (84, 0, 0)); fuse(.068, .024, .046)
elif name == 'emp':
    core = glow('core', (.05, .42, 1), 7); cu = procedural('copper', (.55, .20, .08), 1, .28, 900, .1, .15); lathe([(.017, .014), (.017, .096)], core)
    wire([(.0215 * math.cos(i * math.pi / 5), .0215 * math.sin(i * math.pi / 5), .020 + i * .0011) for i in range(66)], .0017, cu)
    for z in (0, .092): lathe([(.029, z), (.031, z + .002), (.031, z + .014), (.029, z + .016)], dark); lathe([(.0312, z + .006), (.0314, z + .0065), (.0314, z + .0095), (.0312, z + .010)], core)
    for i in range(4): a = math.pi / 4 + i * math.pi / 2; lathe([(.0032, .010), (.0032, .098)], steel, 20, loc=(.0268 * math.cos(a), .0268 * math.sin(a), 0))
    fuse(.107, .026, .060)
elif name == 'shield':
    me = bpy.data.meshes.new('p'); bm = bmesh.new(); W, H, NX, NZ = .125, .16, 40, 48; g = {}
    for i in range(NX + 1):
        for j in range(NZ + 1):
            u, v = i / NX * 2 - 1, j / NZ * 2 - 1; cut = 1 - .42 * max(0, (v - .35) / .65) ** 1.1; x = u * W * cut; g[i, j] = bm.verts.new((x, .30 * x * x / W + .12 * (v * H) ** 2 / H, v * H))
    for i in range(NX):
        for j in range(NZ): bm.faces.new((g[i, j], g[i + 1, j], g[i + 1, j + 1], g[i, j + 1]))
    bm.to_mesh(me); bm.free(); plate = procedural('plate', (.085, .092, .072), .15, .6, 520, .7, .3); o = add(me, plate); s = o.modifiers.new('s', 'SOLIDIFY'); s.thickness = .022; s.offset = 1; b = o.modifiers.new('b', 'BEVEL'); b.width = .005; b.segments = 4; b.angle_limit = rad(50); b.limit_method = 'ANGLE'
    text('LEVEL IV', .022, white, (0, -.0245, .035), (90, 0, 0)); text('STRIKE FACE', .0125, white, (0, -.0245, .008), (90, 0, 0)); box(.09, .004, .0035, glow('g', (.10, .75, 1), 5), .001, loc=(0, -.024, -.040))
    for i in (-1, 1): box(.030, .006, .15, cloth, .002, loc=(i * .078, -.019, -.06))
elif name == 'medkit':
    red = procedural('red', (.30, .018, .014), 0, .62, 500, .6, .2); box(.20, .085, .15, red, .016); box(.206, .090, .006, dark, .002, loc=(0, 0, .030)); box(.05, .004, .085, white, .001, loc=(0, -.0435, -.028)); box(.085, .0042, .050, white, .001, loc=(0, -.0433, -.028)); box(.046, .0044, .013, procedural('gr', (.02, .30, .10), 0, .5), .0005, loc=(0, -.0438, -.028)); box(.013, .0044, .046, bpy.data.materials['gr'], .0005, loc=(0, -.0438, -.028))
    wire([(-.045, 0, .075), (-.043, 0, .098), (0, 0, .106), (.043, 0, .098), (.045, 0, .075)], .0065, dark)
    for i in (-1, 1): box(.020, .010, .030, dark, .002, loc=(i * .070, -.046, .030)); box(.026, .090, .152, cloth, .004, loc=(i * .070, 0, -.001))
elif name == 'radar':
    box(.105, .028, .17, dark, .009); box(.088, .003, .088, glow('scr', (.002, .012, .008), .4), .001, loc=(0, -.0142, .024)); G = glow('g', (.08, 1, .42), 5)
    for R in (.012, .024, .036): ring((0, -.0162, .024), R, .00045, G)
    wire([(-.038, -.0162, .024), (.038, -.0162, .024)], .0003, G); wire([(0, -.0162, -.014), (0, -.0162, .062)], .0003, G); E = glow('e', (1, .06, .03), 9)
    for x, z in ((.018, .046), (-.022, .036), (.008, .004)): lathe([(.0024, 0), (.0024, .001)], E, 20, loc=(x, -.0160, z), rot=(90, 0, 0))
    for i in range(3): box(.022, .005, .012, procedural(f'k{i}', (.10, .105, .11), 0, .5), .002, loc=((i - 1) * .029, -.015, -.048))
    lathe([(.0065, .085), (.0065, .100), (.0045, .104), (.0040, .170), (.0055, .172), (.0055, .182)], dark, 32, loc=(.036, 0, 0)); box(.112, .034, .020, cloth, .004, loc=(0, 0, -.076))
bpy.context.view_layer.update(); dg = bpy.context.evaluated_depsgraph_get(); P = [o.matrix_world @ V(c) for o in ALL if o.type == 'MESH' for c in o.evaluated_get(dg).bound_box]; mn = V([min(p[i] for p in P) for i in range(3)]); mx = V([max(p[i] for p in P) for i in range(3)]); c, d = (mn + mx) / 2, mx - mn; k = max(d.x, d.z)
g = bpy.data.objects.new('g', None); sc.collection.objects.link(g)
for o in ALL: o.parent = g; o.matrix_parent_inverse = M.Translation(-c)
g.rotation_euler = (rad(6), rad(-9), rad({'shield': 24, 'medkit': 24, 'radar': 20}.get(name, -22)))
area((-1.1 * k, -1.7 * k, 1.5 * k), (0, 0, 0), 46 * k * k, 1.3 * k, (1, .95, .88), .5 * k); area((1.3 * k, -1.2 * k, -.2 * k), (0, 0, 0), 14 * k * k, 1.1 * k, (.72, .84, 1), .4 * k); area((.3 * k, 1.5 * k, 1.1 * k), (0, 0, 0), 60 * k * k, 1.7 * k, (.70, .85, 1), .35 * k); area((-1.5 * k, .7 * k, .3 * k), (0, 0, 0), 26 * k * k, .8 * k, (1, .75, .5))
hdri(os.environ['REAL'] + '/h/garage.hdr', .8, 40); cd = bpy.data.cameras.new('c'); cam = bpy.data.objects.new('c', cd); sc.collection.objects.link(cam); sc.camera = cam; cam.location = (0, -4 * k, .9 * k); cam.rotation_euler = (-cam.location).to_track_quat('-Z', 'Y').to_euler(); cd.sensor_width = 36; cd.lens = 36 * 4.1 / 1.32; cd.clip_start = .01
cycles(sc, n, w, w, True); sc.render.filepath = os.path.abspath(out); bpy.ops.render.render(write_still=True); print('GEAR', name, [round(x, 3) for x in d])
