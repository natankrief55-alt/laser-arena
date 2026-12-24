# Turntable of a gun: the gun turns, camera and lights stay, so reflections run along the metal.
# blender ... --python turn.py -- <gun> <out dir> <width> <samples> <frames> [skin] [first] [step]
import sys, os, time; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from kit import *
A = sys.argv[sys.argv.index("--") + 1:]; name, out, w, n, F = A[0], A[1], int(A[2]), int(A[3]), int(A[4]); sk = A[5] if len(A) > 5 and A[5] != '-' else ''; first, step = int(A[6]) if len(A) > 6 else 0, int(A[7]) if len(A) > 7 else 1
bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene
parts = {'rifle': m4, 'shotgun': s870, 'sniper': bolt, 'pistol': pistol}[name](); g = group(parts); bpy.context.view_layer.update()
if sk:
    from skin import skin; skin({m for o in parts.values() for m in o.data.materials if m}, sk)
P = [o.matrix_world @ V(c) for o in parts.values() for c in o.bound_box]; mn = V([min(p[i] for p in P) for i in range(3)]); mx = V([max(p[i] for p in P) for i in range(3)]); c, d = (mn + mx) / 2, mx - mn; k = d.x
for o in parts.values(): o.data.transform(M.Translation(-c))
area((-.3 * k, -1.6 * k, 1.5 * k), (0, 0, 0), 52 * k * k, 1.6 * k, (1, .96, .9), .35 * k); area((.9 * k, -1.2 * k, -.5 * k), (0, 0, 0), 16 * k * k, 1.2 * k, (.75, .85, 1), .3 * k); area((0, 1.3 * k, 1.1 * k), (0, 0, 0), 34 * k * k, 1.9 * k, (.72, .86, 1), .25 * k); area((-1.6 * k, .3 * k, .2 * k), (0, 0, 0), 14 * k * k, .7 * k, (1, .8, .6))
hdri(R + '/h/garage.hdr', .9, 40)
cd = bpy.data.cameras.new('c'); cam = bpy.data.objects.new('c', cd); sc.collection.objects.link(cam); sc.camera = cam; cam.location = (0, -4.2 * k, .62 * k); cam.rotation_euler = (-cam.location).to_track_quat('-Z', 'Y').to_euler(); cd.sensor_width = 36; cd.lens = 36 * 4.2 / 1.08
h = int(w * max(.36, d.z / k * 1.1 + .1)) // 2 * 2; cycles(sc, n, w, h, True); sc.render.use_persistent_data = True; sc.view_settings.exposure = .55
os.makedirs(out, exist_ok=True)
for i in range(first, F, step):
    f = os.path.abspath(f'{out}/{i:02d}.png')
    if os.path.exists(f): continue
    t = time.time(); g.rotation_euler = (0, 0, rad(-14 + 360 * i / F)); sc.render.filepath = f; bpy.ops.render.render(write_still=True); print('TURN', name, i, w, h, round(time.time() - t, 1), flush=True)
