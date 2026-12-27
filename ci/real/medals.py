# The seven rank badges: machined metal, real light. blender -b --python medals.py -- <outdir> <width> <samples> [only]
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from kit import *
a = sys.argv[sys.argv.index('--') + 1:]; out, w, n = a[0], int(a[1]), int(a[2]); only = a[3:] or None
# name: plate, trim, enamel, chevrons, star, gem, wings
RANKS = {
 'bronze':   ((.42, .20, .09), (.55, .30, .15), (.05, .022, .012), 1, 0, 0, 0),
 'silver':   ((.55, .57, .60), (.80, .82, .85), (.03, .04, .055), 2, 0, 0, 0),
 'gold':     ((.80, .50, .13), (1.0, .72, .26), (.07, .035, .006), 3, 0, 0, 0),
 'platinum': ((.45, .68, .70), (.78, .92, .92), (.008, .06, .07), 1, 1, 0, 0),
 'diamond':  ((.35, .48, .75), (.72, .82, 1.0), (.01, .03, .12), 0, 0, 1, 1),
 'master':   ((.40, .22, .62), (.86, .70, 1.0), (.045, .008, .09), 0, 1, 0, 2),
 'legend':   ((.95, .62, .16), (1.0, .80, .36), (.30, .008, .006), 0, 1, 1, 3),
}
def metal(name, c, rough=.24, brushed=.12):
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; b = _pb(m)
    b.inputs['Base Color'].default_value = (*c, 1); b.inputs['Metallic'].default_value = 1
    tc = nt.nodes.new('ShaderNodeTexCoord'); no = nt.nodes.new('ShaderNodeTexNoise'); no.inputs['Scale'].default_value = 7; no.inputs['Detail'].default_value = 9; nt.links.new(tc.outputs['Object'], no.inputs['Vector'])
    mr = nt.nodes.new('ShaderNodeMapRange'); mr.inputs[1].default_value = .3; mr.inputs[2].default_value = .7; mr.inputs[3].default_value = rough - .08; mr.inputs[4].default_value = rough + .14; nt.links.new(no.outputs[0], mr.inputs[0]); nt.links.new(mr.outputs[0], b.inputs['Roughness'])
    f = nt.nodes.new('ShaderNodeTexNoise'); f.inputs['Scale'].default_value = 160; mp = nt.nodes.new('ShaderNodeMapping'); mp.inputs['Scale'].default_value = (1, .04, 1); nt.links.new(tc.outputs['Object'], mp.inputs[0]); nt.links.new(mp.outputs[0], f.inputs['Vector'])
    bp = nt.nodes.new('ShaderNodeBump'); bp.inputs['Strength'].default_value = brushed; bp.inputs['Distance'].default_value = .01; nt.links.new(f.outputs[0], bp.inputs['Height']); nt.links.new(bp.outputs[0], b.inputs['Normal']); return m
def _pb(m): return next(x for x in m.node_tree.nodes if x.type == 'BSDF_PRINCIPLED')
def enamel(name, c):
    m = bpy.data.materials.new(name); m.use_nodes = True; b = _pb(m); b.inputs['Base Color'].default_value = (*c, 1); b.inputs['Roughness'].default_value = .38; b.inputs['Coat Weight'].default_value = 1; b.inputs['Coat Roughness'].default_value = .05; return m
def gemmat(c):
    m = bpy.data.materials.new('gem'); m.use_nodes = True; b = _pb(m); b.inputs['Base Color'].default_value = (*c, 1); b.inputs['Roughness'].default_value = .02; b.inputs['Metallic'].default_value = .55; b.inputs['Coat Weight'].default_value = 1; b.inputs['Coat Roughness'].default_value = .0
    b.inputs['Emission Color'].default_value = (*c, 1); b.inputs['Emission Strength'].default_value = .35; return m
def slab(pts, z0, h, mat, bev=.03):
    """A flat outline (x right, y up) raised by h, with rounded edges."""
    me = bpy.data.meshes.new('s'); k = len(pts); me.from_pydata([(x, y, z0) for x, y in pts] + [(x, y, z0 + h) for x, y in pts], [], [tuple(range(k))[::-1], tuple(range(k, 2 * k))] + [(i, (i + 1) % k, (i + 1) % k + k, i + k) for i in range(k)])
    o = bpy.data.objects.new('s', me); bpy.context.scene.collection.objects.link(o); me.materials.append(mat); me.validate()
    import bmesh; bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(me); bm.free()
    b = o.modifiers.new('b', 'BEVEL'); b.width = bev; b.segments = 4; b.limit_method = 'ANGLE'; b.angle_limit = rad(25); b.harden_normals = False; return o
def shield(s):  # flat top with a peak, straight sides, pointed foot
    p = [(0, 1.06), (.42, .93), (.88, .93)]; p += [(.88 * (1 - (i / 9) ** 2.3), .93 - 1.98 * (.32 + .68 * i / 9)) for i in range(0, 9)] + [(0, -1.12)]
    p += [(-x, y) for x, y in p[-2:0:-1]]; return [(x * s, y * s) for x, y in p]
def star(r, r2, cx=0, cy=0): return [(cx + (r if i % 2 == 0 else r2) * math.sin(i * math.pi / 5), cy + (r if i % 2 == 0 else r2) * math.cos(i * math.pi / 5)) for i in range(10)]
def facet_star(r, r2, z, h, mat, cy=0):
    q = star(r, r2, 0, cy); me = bpy.data.meshes.new('f'); me.from_pydata([(x, y, z) for x, y in q] + [(0, cy, z + h)], [], [(i, (i + 1) % 10, 10) for i in range(10)][::1]); o = bpy.data.objects.new('f', me); bpy.context.scene.collection.objects.link(o); me.materials.append(mat)
    import bmesh; bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); 
    if sum(f.normal.z for f in bm.faces) < 0: bmesh.ops.reverse_faces(bm, faces=bm.faces)
    bm.to_mesh(me); bm.free(); return o
def gem(r, z, mat, cy=0):
    k = 8; v = [(r * math.cos(i * math.tau / k + .3927), cy + r * 1.12 * math.sin(i * math.tau / k + .3927), z) for i in range(k)] + [(r * .82 * math.cos(i * math.tau / k + .3927), cy + r * .92 * math.sin(i * math.tau / k + .3927), z + r * .3) for i in range(k)] + [(r * .5 * math.cos(i * math.tau / k), cy + r * .56 * math.sin(i * math.tau / k), z + r * .5) for i in range(k)]
    f = [(i, (i + 1) % k, (i + 1) % k + k, i + k) for i in range(k)] + [(i + k, (i + 1) % k + k, (i + 1) % k + 2 * k) for i in range(k)] + [(i + k, (i + 1) % k + 2 * k, i + 2 * k) for i in range(k)] + [tuple(range(2 * k, 3 * k))]
    me = bpy.data.meshes.new('g'); me.from_pydata(v, [], f); o = bpy.data.objects.new('g', me); bpy.context.scene.collection.objects.link(o); me.materials.append(mat); return o
def chevron(cy, w, t, z, h, mat): return slab([(-w, cy), (0, cy + w * .52), (w, cy), (w, cy - t), (0, cy + w * .52 - t), (-w, cy - t)], z, h, mat, .022)
def wing(side, rows, trim):
    for r in range(rows + 2):
        L = 1.02 - r * .13; y = .62 - r * .235; ang = rad(24 - r * 13)
        q = [(0, .115), (L * .55, .125), (L, .02), (L * .86, -.07), (L * .4, -.115), (0, -.115)]; c, s = math.cos(ang), math.sin(ang)
        slab([(side * (.60 + x * c - yy * s), y + x * s + yy * c) for x, yy in (q if side > 0 else q[::-1])], -.10 - .035 * r, .09, trim, .025)
for name, (pc, tc_, ec, chev, st, gm, wings) in RANKS.items():
    if only and name not in only: continue
    bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene
    plate, trim, en = metal('plate', pc, .30), metal('trim', tc_, .17, .05), enamel('en', ec)
    slab(shield(1.0), 0, .16, trim, .05); slab(shield(.90), .10, .09, plate, .03); slab(shield(.80), .13, .075, trim, .02); slab(shield(.755), .16, .06, en, .012)
    if wings: wing(1, wings, trim); wing(-1, wings, trim)
    z = .215
    if chev:
        gap = .34; top = .02 + (chev - 1) * gap / 2 - (.36 if st else .06)
        for i in range(chev): chevron(top - i * gap, .47, .19, z, .085, trim)
    if st: facet_star(.50 if gm or not chev else .40, .20 if gm or not chev else .16, z, .17, trim, .16 if gm else (.28 if chev else -.02))
    if gm: gem(.19 if st else .40, z + (.10 if st else 0), gemmat((1.0, .06, .03) if name == 'legend' else (.16, .5, 1.0)), .16 if st else -.02)
    if name == 'legend':
        for sx in (-1, 0, 1): facet_star(.13, .055, z, .06, trim, -.52) .location.x = sx * .27
    if name == 'master': chevron(-.62, .30, .12, z, .07, trim)
    # stands facing the camera, turned a little so the light runs over the edges
    g = bpy.data.objects.new('g', None); sc.collection.objects.link(g)
    for o in [o for o in sc.objects if o.type == 'MESH']: o.parent = g
    g.rotation_euler = (rad(82), 0, rad(-9))
    area((-2.6, -3.4, 3.2), (0, 0, 0), 330, 2.2, (1, .95, .87), 1.2); area((3.2, -2.4, .4), (0, 0, 0), 120, .9, (.75, .86, 1), 2.4); area((0, 2.2, 3.4), (0, 0, .4), 260, 2.6, (1, .96, .9), .7)
    hdri(os.environ['REAL'] + '/h/garage.hdr', .75, 60)
    cd = bpy.data.cameras.new('c'); cam = bpy.data.objects.new('c', cd); sc.collection.objects.link(cam); sc.camera = cam; cam.location = (0, -9, .0); cam.rotation_euler = (rad(90), 0, 0); cd.sensor_width = 36; span = 3.5 if wings else 2.45; cd.lens = 36 * 9 / span
    cycles(sc, n, w, int(w * 2.45 / span), True); sc.render.filepath = os.path.abspath(out + '/' + name + '.png'); bpy.ops.render.render(write_still=True); print('MEDAL', name)
