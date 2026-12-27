# The supply crate of the daily gifts, a real scanned crate lit like the other items. blender ... -- <out.png> <width> <samples>
import sys, os; sys.path.insert(0, os.environ['REAL']); sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from kit import *
import glob
out, w, n = sys.argv[sys.argv.index('--') + 1:]; w, n = int(w), int(n)
bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene
f = [x for x in glob.glob(os.environ['REAL'] + '/m/wooden_military_crate/**/*', recursive=True) if x.endswith(('.gltf', '.glb', '.blend'))][0]
if f.endswith('.blend'):
    with bpy.data.libraries.load(f) as (a, b): b.objects = a.objects
    for o in b.objects: sc.collection.objects.link(o)
else: bpy.ops.import_scene.gltf(filepath=f)
bpy.context.view_layer.update(); O = [o for o in sc.objects if o.type == 'MESH']; P = [o.matrix_world @ V(c) for o in O for c in o.bound_box]; mn = V([min(p[i] for p in P) for i in range(3)]); mx = V([max(p[i] for p in P) for i in range(3)]); c, d = (mn + mx) / 2, mx - mn; k = max(d) * 1.02
g = bpy.data.objects.new('g', None); sc.collection.objects.link(g)
for o in [o for o in sc.objects if o.parent is None and o is not g]: m = o.matrix_world.copy(); o.parent = g; o.matrix_parent_inverse = M.Translation(-c)
g.rotation_euler = (rad(20), 0, rad(-28))
area((-1.1 * k, -1.7 * k, 1.5 * k), (0, 0, 0), 60 * k * k, 1.3 * k, (1, .93, .82), .5 * k); area((1.3 * k, -1.2 * k, -.2 * k), (0, 0, 0), 16 * k * k, 1.1 * k, (.72, .84, 1), .4 * k); area((.3 * k, 1.5 * k, 1.1 * k), (0, 0, 0), 70 * k * k, 1.7 * k, (1, .78, .45), .35 * k)
hdri(os.environ['REAL'] + '/h/garage.hdr', .8, 40); cd = bpy.data.cameras.new('c'); cam = bpy.data.objects.new('c', cd); sc.collection.objects.link(cam); sc.camera = cam; cam.location = (0, -4 * k, .3 * k); cam.rotation_euler = (-cam.location).to_track_quat('-Z', 'Y').to_euler(); cd.sensor_width = 36; cd.lens = 36 * 4.0 / 1.12; cd.clip_start = .01
cycles(sc, n, w, int(w * .8), True); sc.render.filepath = os.path.abspath(out); bpy.ops.render.render(write_still=True); print('CHEST', [round(x, 3) for x in d])
