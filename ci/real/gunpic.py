import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from kit import *
A = sys.argv[sys.argv.index("--") + 1:]; name, out, w, n = A[:4]; w, n = int(w), int(n); sk = A[4] if len(A) > 4 else ""
bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene
parts = {'rifle': m4, 'shotgun': s870, 'sniper': bolt, 'pistol': pistol, 'akm': akm}[name](); g = group(parts); bpy.context.view_layer.update()
if sk:
    from skin import skin; skin({m for o in parts.values() for m in o.data.materials if m}, sk)
P = [o.matrix_world @ V(c) for o in parts.values() for c in o.bound_box]; mn = V([min(p[i] for p in P) for i in range(3)]); mx = V([max(p[i] for p in P) for i in range(3)]); c, d = (mn + mx) / 2, mx - mn; L = d.x
for o in parts.values(): o.data.transform(M.Translation(-c))
g.rotation_euler = (rad(4), rad(5), rad(-14)); k = L
# product lighting: long strip lights rake along the metal, a cool rim behind
area((-.3 * k, -1.6 * k, 1.5 * k), (0, 0, 0), 52 * k * k, 1.6 * k, (1, .96, .9), .35 * k); area((.9 * k, -1.2 * k, -.5 * k), (0, 0, 0), 16 * k * k, 1.2 * k, (.75, .85, 1), .3 * k); area((0, 1.3 * k, 1.1 * k), (0, 0, 0), 34 * k * k, 1.9 * k, (.72, .86, 1), .25 * k); area((-1.6 * k, .3 * k, .2 * k), (0, 0, 0), 14 * k * k, .7 * k, (1, .8, .6))
hdri(R + '/h/garage.hdr', .9, 40)
cd = bpy.data.cameras.new('c'); cam = bpy.data.objects.new('c', cd); sc.collection.objects.link(cam); sc.camera = cam; cam.location = (0, -3.2 * k, .35 * k); cam.rotation_euler = (-cam.location).to_track_quat('-Z', 'Y').to_euler(); cd.lens = 36 * 3.2 / 1.06; cd.sensor_width = 36
h = int(w * max(.34, d.z / L * 1.12 + .1)); cycles(sc, n, w, h, True); sc.render.filepath = os.path.abspath(out); bpy.ops.render.render(write_still=True); print('GUN', name, w, h, [round(x, 3) for x in d])
