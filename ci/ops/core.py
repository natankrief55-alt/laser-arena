# A field radio post to defend: scanned generator, crates and radio (Poly Haven, CC0) with a mast. blender ... -- <out.png> <samples> <scale%>
import bpy, math, sys, os
sys.path.insert(0, os.environ['REAL'])
from mathutils import Vector as V, Matrix as M
import kit
OUT, N, PCT = os.path.abspath(sys.argv[-3]), int(sys.argv[-2]), int(sys.argv[-1]); CW, CH, DIST, EYE, TALL = 720, 560, 6.5, 1.45, 2.16; rad = math.radians
bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene
def scan(name, at, size, yaw=0, pre=0):
    ob = kit.prop(name)
    for o in ob: o.data.transform(M.Rotation(rad(pre), 4, 'Z'))
    pts = [v.co for o in ob for v in o.data.vertices]; lo, hi = (V([f(p[i] for p in pts) for i in range(3)]) for f in (min, max)); d = hi - lo; print('SCAN', name, [round(x, 2) for x in d]); k = size / d.x
    T = M.Translation(V(at)) @ M.Rotation(rad(yaw), 4, 'Z') @ M.Scale(k, 4) @ M.Translation(V((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z)))
    for o in ob: o.data.transform(T)
    return d.z * k
top = scan('wooden_military_crate', (-.36, 0, 0), .92, 184); scan('wooden_military_crate', (-.40, -.02, top), .86, 176)
scan('vintage_radio_transceiver', (-.34, .06, top * 1.93), .50, 180)
scan('portable_generator', (.46, .06, 0), .74, 188)
steel = kit.procedural('mast', (.10, .11, .10), .8, .45); black = kit.procedural('cable', (.012, .012, .013), 0, .6)
def rod(a, b, r, m, n=16):
    a, b = V(a), V(b); bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=(b - a).length, vertices=n, location=(a + b) / 2, rotation=(b - a).to_track_quat('Z', 'Y').to_euler()); o = bpy.context.object; o.data.materials.append(m); kit.smooth([o])
X, Y = .02, -.32  # the mast stands behind
rod((X, Y, 0), (X, Y, 1.25), .022, steel); rod((X, Y, 1.2), (X, Y, 1.92), .014, steel)
for a in (90, 210, 330): rod((X, Y, .62), (X + .34 * math.cos(rad(a)), Y + .34 * math.sin(rad(a)), 0), .011, steel)
for i, z in enumerate((1.42, 1.56, 1.70, 1.84)): w = .30 - i * .035; rod((X - w, Y, z), (X + w, Y, z), .0065, steel)
rod((X, Y, 1.24), (X, Y, 1.30), .034, black)
def cable(pts, r=.009):
    c = bpy.data.curves.new('c', 'CURVE'); c.dimensions = '3D'; c.bevel_depth = r; s = c.splines.new('BEZIER'); s.bezier_points.add(len(pts) - 1)
    for p, q in zip(s.bezier_points, pts): p.co = q; p.handle_left_type = p.handle_right_type = 'AUTO'
    o = bpy.data.objects.new('c', c); sc.collection.objects.link(o); c.materials.append(black)
cable([(X + .02, Y + .02, 1.26), (X + .05, Y + .1, .8), (-.1, .0, top * 2 + .1)]); cable([(-.02, .34, .012), (.16, .42, .012), (.3, .36, .05), (.34, .2, .25)]); cable([(-.12, .1, top * 2 + .06), (.0, .3, .5), (.02, .36, .02), (.18, .44, .012)])
lamp = bpy.data.materials.new('lamp'); lamp.use_nodes = True; b = lamp.node_tree.nodes['Principled BSDF']; b.inputs['Emission Color'].default_value = (.25, 1, .35, 1); b.inputs['Emission Strength'].default_value = 6
bpy.ops.mesh.primitive_uv_sphere_add(radius=.022, location=(X, Y, 1.945)); bpy.context.object.data.materials.append(lamp)
w = bpy.data.worlds.new('w'); w.use_nodes = True; sc.world = w; w.node_tree.nodes['Background'].inputs[0].default_value = (.55, .58, .62, 1); w.node_tree.nodes['Background'].inputs[1].default_value = .8
def area(loc, en, size, col): d = bpy.data.lights.new('l', 'AREA'); d.energy, d.size, d.color = en, size, col; o = bpy.data.objects.new('l', d); o.location = loc; o.rotation_euler = (V((0, 0, .6)) - V(loc)).to_track_quat('-Z', 'Y').to_euler(); sc.collection.objects.link(o)
area((-2.5, 3.5, 4.5), 400, 2, (1, .96, .9)); area((4, 2, 2.2), 110, 3, (.85, .92, 1)); area((1, -3, 4), 240, 2, (.9, .95, 1))
bpy.ops.mesh.primitive_plane_add(size=14); bpy.context.object.is_shadow_catcher = True
cd = bpy.data.cameras.new('c'); cam = bpy.data.objects.new('c', cd); sc.collection.objects.link(cam); sc.camera = cam; cam.location = (0, DIST, EYE); cam.rotation_euler = (rad(90), 0, rad(180)); cd.sensor_fit = 'VERTICAL'; cd.sensor_height = 24; cd.lens = 24 * DIST / TALL; cd.shift_y = (.98 - EYE) / TALL
kit.cycles(sc, N, CW, CH, True); sc.render.resolution_percentage = PCT; sc.render.filepath = OUT; bpy.ops.render.render(write_still=True); print('CORE DONE')
