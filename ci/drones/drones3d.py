# Realistic enemy drones, rendered from many angles so the game can turn them in space.
# blender -b --factory-startup --python drones3d.py -- <quad|heavy> <outdir> <samples> [i,j,...]
import bpy, bmesh, math, sys, json, os
from mathutils import Vector
from bpy_extras.object_utils import world_to_camera_view
A = sys.argv[sys.argv.index('--') + 1:]; KIND, OUT, SAMPLES = A[0], A[1], int(A[2]); ONLY = [int(x) for x in A[3].split(',')] if len(A) > 3 else None
YAWS = [i * 6 - 48 for i in range(17)]; PITCHES = [-27, -18, -9, 0, 9]
bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene
root = bpy.data.objects.new('root', None); sc.collection.objects.link(root)
def mat(name, col, metal=0., rough=.4, emit=None, es=0., wear=0., carbon=False, alpha=1, coat=0.):
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; b = nt.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (*col, 1); b.inputs['Metallic'].default_value = metal; b.inputs['Roughness'].default_value = rough; b.inputs['Coat Weight'].default_value = coat
    if emit: b.inputs['Emission Color'].default_value = (*emit, 1); b.inputs['Emission Strength'].default_value = es
    if alpha < 1: b.inputs['Alpha'].default_value = alpha
    if carbon or wear:
        tc = nt.nodes.new('ShaderNodeTexCoord')
        if carbon:
            c = nt.nodes.new('ShaderNodeTexChecker'); c.inputs['Scale'].default_value = 34; c.inputs[1].default_value = (*[x * .55 for x in col], 1); c.inputs[2].default_value = (*[x * 1.7 for x in col], 1)
            nt.links.new(tc.outputs['Object'], c.inputs['Vector']); nt.links.new(c.outputs['Color'], b.inputs['Base Color'])
        else:  # bare metal on worn edges, grime in between
            g = nt.nodes.new('ShaderNodeNewGeometry'); r = nt.nodes.new('ShaderNodeValToRGB'); r.color_ramp.elements[0].position = .53; r.color_ramp.elements[1].position = .62
            n = nt.nodes.new('ShaderNodeTexNoise'); n.inputs['Scale'].default_value = 9; n.inputs['Detail'].default_value = 8
            mul = nt.nodes.new('ShaderNodeMath'); mul.operation = 'MULTIPLY'; mx = nt.nodes.new('ShaderNodeMix'); mx.data_type = 'RGBA'
            nt.links.new(g.outputs['Pointiness'], r.inputs[0]); nt.links.new(tc.outputs['Object'], n.inputs['Vector']); nt.links.new(r.outputs[0], mul.inputs[0]); nt.links.new(n.outputs[0], mul.inputs[1])
            nt.links.new(mul.outputs[0], mx.inputs['Factor']); mx.inputs[6].default_value = (*col, 1); mx.inputs[7].default_value = (.5, .52, .55, 1); nt.links.new(mx.outputs[2], b.inputs['Base Color'])
            rr = nt.nodes.new('ShaderNodeMapRange'); rr.inputs[3].default_value = rough - .1; rr.inputs[4].default_value = rough + .18; nt.links.new(n.outputs[0], rr.inputs[0]); nt.links.new(rr.outputs[0], b.inputs['Roughness'])
    return m
shell = mat('shell', (.115, .15, .20) if KIND == 'quad' else (.075, .095, .14), .35, .34, wear=1, coat=.25)
light_m = mat('plate', (.42, .45, .48), .5, .38, wear=1); carbon = mat('carbon', (.018, .019, .021), .1, .32, carbon=True, coat=.5)
black = mat('black', (.012, .012, .014), .1, .5); steel = mat('steel', (.45, .46, .48), 1, .24); rubber = mat('rubber', (.01, .01, .01), 0, .8)
glass = mat('glass', (.02, .0, .0), 0, .04, coat=1); red = mat('red', (1, .03, .02), 0, .2, (1, .02, .008), 4); teal = mat('teal', (.05, .8, .9), 0, .3, (.1, .85, 1), 3.2); violet = mat('violet', (.6, .4, 1), 0, .3, (.62, .42, 1), 3)
blur = mat('blur', (.03, .03, .035), 0, .4, alpha=.20); tip = mat('tip', (.8, .8, .82), 0, .4, alpha=.28)
def fin(o, m, bevel=.02, seg=3, smooth=True):
    o.data.materials.append(m); o.parent = root
    if bevel: b = o.modifiers.new('b', 'BEVEL'); b.width = bevel; b.segments = seg; b.limit_method = 'ANGLE'
    if smooth: bpy.ops.object.shade_auto_smooth(angle=math.radians(35))
    return o
def cube(s, l, m, r=(0, 0, 0), bevel=.03): bpy.ops.mesh.primitive_cube_add(size=1, location=l, rotation=r); o = bpy.context.object; o.scale = s; bpy.ops.object.transform_apply(location=False, rotation=False); return fin(o, m, bevel)
def cyl(r, d, l, m, rot=(0, 0, 0), r2=None, v=48, bevel=.012): bpy.ops.mesh.primitive_cone_add(radius1=r, radius2=r if r2 is None else r2, depth=d, location=l, rotation=rot, vertices=v); return fin(bpy.context.object, m, bevel)
def ball(s, l, m): bpy.ops.mesh.primitive_uv_sphere_add(radius=1, location=l, segments=56, ring_count=28); o = bpy.context.object; o.scale = s; bpy.ops.object.transform_apply(location=False, rotation=False); return fin(o, m, 0)
def torus(R, r, l, m, rot=(0, 0, 0), sq=1): bpy.ops.mesh.primitive_torus_add(major_radius=R, minor_radius=r, location=l, rotation=rot, major_segments=72, minor_segments=14); o = bpy.context.object; o.scale.z = sq; return fin(o, m, 0)
def hull(sections, m, sub=2):  # lofted body: list of (y, half width, bottom, top)
    bm = bmesh.new(); rings = []
    for y, w, b, t in sections:
        rings.append([bm.verts.new(p) for p in ((-w, y, (b + t) / 2), (-w * .72, y, t * .86 + b * .14), (0, y, t), (w * .72, y, t * .86 + b * .14), (w, y, (b + t) / 2), (w * .66, y, b * .9 + t * .1), (0, y, b), (-w * .66, y, b * .9 + t * .1))])
    for a, b in zip(rings, rings[1:]):
        for i in range(8): bm.faces.new((a[i], a[(i + 1) % 8], b[(i + 1) % 8], b[i]))
    bm.faces.new(rings[0]); bm.faces.new(rings[-1][::-1]); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); me = bpy.data.meshes.new('hull'); bm.to_mesh(me); o = bpy.data.objects.new('hull', me); sc.collection.objects.link(o); bpy.context.view_layer.objects.active = o; o.select_set(True)
    s = o.modifiers.new('s', 'SUBSURF'); s.levels = s.render_levels = sub; fin(o, m, 0); o.select_set(False); return o
def rotor(x, y, z, R):
    cyl(R, .008, (x, y, z), blur, bevel=0); torus(R * .97, .006, (x, y, z), tip, sq=.5)
    for k in range(5): cube((R * 1.9, .05, .008), (x, y, z), blur, (0, 0, k * .16 + x), 0)
X = math.pi / 2
if KIND == 'quad':
    hull([(-.62, .13, -.10, .06), (-.5, .23, -.17, .14), (-.15, .29, -.2, .21), (.3, .25, -.17, .2), (.62, .13, -.09, .11)], shell)
    hull([(-.34, .10, .16, .235), (-.1, .16, .17, .285), (.3, .12, .15, .26), (.45, .05, .14, .2)], light_m); cube((.2, .34, .05), (0, .05, .29), black, bevel=.02)
    for i in range(4): cube((.13, .02, .02), (0, .0 + i * .06, .318), steel, bevel=.004)
    for s in (-1, 1):
        cube((.02, .4, .05), (s * .285, -.03, .03), teal, (0, 0, s * .05), .006); cube((.07, .3, .16), (s * .27, .1, -.06), light_m, (0, s * .2, 0), .03); cyl(.045, .2, (s * .17, -.6, -.05), black, (X, 0, 0)); cyl(.03, .02, (s * .17, -.705, -.05), teal, (X, 0, 0), bevel=0)
        for fy, ty in ((-.25, -.62), (.3, .72)):
            p, q = Vector((s * .2, fy, .04)), Vector((s * 1.42, ty, .1)); d = q - p; cube((d.length, .1, .06), (p + q) / 2, carbon, (0, -math.asin(d.z / d.length) if s > 0 else math.asin(d.z / d.length), math.atan2(d.y, d.x)), .018); cyl(.018, d.length * .9, (p + q) / 2 + Vector((0, 0, .045)), black, (0, X, math.atan2(d.y, d.x)), bevel=0)
            cyl(.125, .17, (*q.xy, .13), steel); cyl(.135, .07, (*q.xy, .1), shell); cyl(.07, .07, (*q.xy, .245), black, r2=.03); cyl(.09, .1, (*q.xy, .0), black, r2=.12); cyl(.03, .014, (q.x, q.y - .13, .05), red if ty < 0 else teal, (X, 0, 0), bevel=0); rotor(q.x, q.y, .27, .66)
        for y in (-.22, .28): cyl(.018, .34, (s * .24, y, -.3), carbon, (0, s * .35, 0), bevel=0)
        cyl(.024, .8, (s * .3, .02, -.46), rubber, (X, 0, 0))
    ball((.17, .17, .17), (0, -.6, -.05), black); torus(.15, .028, (0, -.7, -.05), steel, (X, 0, 0)); cyl(.115, .1, (0, -.74, -.05), black, (X, 0, 0)); ball((.10, .05, .10), (0, -.79, -.05), glass); ball((.062, .04, .062), (0, -.815, -.05), red); torus(.088, .009, (0, -.80, -.05), red, (X, 0, 0))
    cube((.12, .3, .09), (0, -.42, -.26), black, bevel=.02); cyl(.035, .5, (0, -.68, -.28), steel, (X, 0, 0)); cyl(.055, .16, (0, -.9, -.28), black, (X, 0, 0)); cyl(.028, .01, (0, -.985, -.28), red, (X, 0, 0), bevel=0)
    cyl(.008, .4, (.12, .45, .32), black, (-.3, 0, 0), bevel=0); MUZ = Vector((0, -1.0, -.28)); DIST, LENS = 11.5, 88
else:
    hull([(-.72, .16, -.12, .10), (-.55, .33, -.24, .24), (-.1, .42, -.3, .33), (.4, .36, -.24, .3), (.8, .17, -.1, .17)], shell); hull([(-.5, .15, .2, .285), (-.2, .23, .26, .385), (.35, .18, .24, .36), (.6, .06, .18, .27)], black)
    for s in (-1, 1):
        cube((.03, .42, .3), (s * .2, .42, .44), shell, (-.35, s * .35, 0), .012); cube((.012, .3, .03), (s * .262, .42, .56), violet, (-.35, s * .35, 0), .003); cube((.018, .5, .035), (s * .40, -.08, .06), violet, (0, 0, s * .06), .006); cube((.12, .36, .2), (s * .36, .12, -.08), light_m, (0, s * .25, 0), .035)
        for y in (-.14, .16): cyl(.05, .95, (s * .78, y, .05), steel, (0, X, 0)); cyl(.066, .3, (s * .6, y, .05), black, (0, X, 0))
        c = (s * 1.72, .02, .06); torus(.66, .075, c, black, sq=1.9); torus(.665, .083, c, shell, sq=1.15); torus(.742, .013, c, violet); torus(.60, .012, (c[0], c[1], .17), steel); cyl(.15, .24, c, shell, r2=.11); cyl(.07, .1, (c[0], c[1], .23), steel, r2=.03); rotor(c[0], c[1], .15, .57)
        for k in range(3): cube((1.2, .045, .07), (c[0], c[1], -.05), black, (0, 0, k * math.pi / 3 + .3), .01)
        cube((.1, .22, .1), (s * 1.72, -.72, .04), light_m, bevel=.02); cyl(.028, .02, (s * 1.72, -.84, .04), violet, (X, 0, 0), bevel=0)
    cyl(.15, .2, (0, -.1, -.36), steel); ball((.23, .23, .21), (0, -.14, -.52), shell); torus(.2, .03, (0, -.14, -.52), black, (0, X, 0)); cyl(.165, .62, (0, -.52, -.58), shell, (X, 0, 0)); cyl(.175, .1, (0, -.42, -.58), black, (X, 0, 0)); cyl(.18, .16, (0, -.84, -.58), black, (X, 0, 0)); torus(.145, .022, (0, -.925, -.58), steel, (X, 0, 0)); cyl(.12, .02, (0, -.922, -.58), glass, (X, 0, 0), bevel=0); ball((.078, .03, .078), (0, -.93, -.58), red); torus(.112, .009, (0, -.935, -.58), red, (X, 0, 0))
    for s in (-1, 1): cyl(.03, .5, (s * .19, -.6, -.52), steel, (X, 0, 0)); cyl(.055, .05, (s * .15, -.71, .02), black, (X, 0, 0)); cyl(.035, .02, (s * .15, -.742, .02), violet, (X, 0, 0), bevel=0)
    MUZ = Vector((0, -.96, -.58)); DIST, LENS = 13.5, 88
w = bpy.data.worlds.new('w'); w.use_nodes = True; sc.world = w; nt = w.node_tree; bg = nt.nodes['Background']  # indoor-like: bright ceiling, darker floor
tc = nt.nodes.new('ShaderNodeTexCoord'); sp = nt.nodes.new('ShaderNodeSeparateXYZ'); rp = nt.nodes.new('ShaderNodeValToRGB'); nt.links.new(tc.outputs['Generated'], sp.inputs[0]); mr = nt.nodes.new('ShaderNodeMapRange'); mr.inputs[1].default_value = -1; nt.links.new(sp.outputs['Z'], mr.inputs[0]); nt.links.new(mr.outputs[0], rp.inputs[0]); e = rp.color_ramp.elements; e[0].color = (.10, .09, .08, 1); e[1].color = (1.1, 1.15, 1.25, 1); e.new(.52).color = (.38, .4, .43, 1); nt.links.new(rp.outputs[0], bg.inputs['Color']); bg.inputs['Strength'].default_value = .75
def area(loc, en, size, col): d = bpy.data.lights.new('l', 'AREA'); d.energy, d.size, d.color = en, size, col; o = bpy.data.objects.new('l', d); o.location = loc; o.rotation_euler = (-Vector(loc)).to_track_quat('-Z', 'Y').to_euler(); sc.collection.objects.link(o)
area((3, -4, 6), 700, 2.5, (1, .96, .9)); area((-5, -2, 2), 180, 4, (.8, .9, 1)); area((-1, 6, 4), 600, 2, (.85, .93, 1))
cd = bpy.data.cameras.new('c'); cd.lens = LENS; cam = bpy.data.objects.new('c', cd); sc.collection.objects.link(cam); sc.camera = cam
sc.render.engine = 'CYCLES'; sc.cycles.samples = SAMPLES; sc.cycles.use_denoising = True; sc.cycles.max_bounces = 6; sc.render.film_transparent = True; sc.render.resolution_x, sc.render.resolution_y = 480, 300; sc.render.use_persistent_data = True; sc.view_settings.view_transform = 'AgX'; sc.view_settings.look = 'AgX - Medium High Contrast'; sc.render.image_settings.color_mode = 'RGBA'
os.makedirs(OUT, exist_ok=True); info = []; i = 0
for p in PITCHES:
    for y in YAWS:  # yaw > 0: the drone's nose points to screen right; pitch > 0: seen from above
        root.rotation_euler = (0, 0, math.radians(y)); a = math.radians(p); cam.location = (0, -DIST * math.cos(a), DIST * math.sin(a)); cam.rotation_euler = (-cam.location).to_track_quat('-Z', 'Y').to_euler(); bpy.context.view_layer.update()
        u = world_to_camera_view(sc, cam, root.matrix_world @ MUZ); info.append([round(u.x, 4), round(1 - u.y, 4)])
        if ONLY is None or i in ONLY: sc.render.filepath = f'{OUT}/v_{i:02d}.png'; bpy.ops.render.render(write_still=True)
        i += 1
view_w = 2 * DIST * math.tan(cd.angle / 2); json.dump({'muzzle': info, 'metersWide': view_w}, open(f'{OUT}/info.json', 'w')); print('DRONE DONE', KIND, 'frame width units', round(view_w, 3))
