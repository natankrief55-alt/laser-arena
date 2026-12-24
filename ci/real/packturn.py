# Turntable pictures to webp: blender ... --python packturn.py -- <dir of png dirs> <project> [guns...]
import bpy, sys, os, glob, numpy as np
A = sys.argv[sys.argv.index("--") + 1:]
for w in A[2:] or sorted(os.listdir(A[0])):
    fs = sorted(glob.glob(f'{A[0]}/{w}/*.png')); o = f'{A[1]}/assets/turn/{w}'
    if len(fs) != 72: print('PACK', w, 'has', len(fs), 'of 72, skipped'); continue
    os.makedirs(o, exist_ok=True); half = 0
    # empty rows above and below cost memory: cut the same from both, for all sides of the gun
    for f in fs:
        im = bpy.data.images.load(os.path.abspath(f)); x, y = im.size; px = np.empty(x * y * 4, np.float32); im.pixels.foreach_get(px); r = np.nonzero(px.reshape(y, x, 4)[:, :, 3].max(1) > .02)[0]; half = max(half, y // 2 - r[0], r[-1] + 1 - y // 2); bpy.data.images.remove(im)
    half = min(half + 4, y // 2)
    for f in fs:
        im = bpy.data.images.load(os.path.abspath(f)); x, y = im.size; px = np.empty(x * y * 4, np.float32); im.pixels.foreach_get(px); q = px.reshape(-1, 4); c = np.clip(q[:, :3] * 1.08, 0, 1); q[:, :3] = c * .45 + c * c * (3 - 2 * c) * .55; px = px.reshape(y, x, 4)[y // 2 - half:y // 2 + half].reshape(-1); n = bpy.data.images.new('c', x, half * 2, alpha=True); n.alpha_mode = 'STRAIGHT'; n.pixels.foreach_set(px); n.filepath_raw = f'{o}/{os.path.basename(f)[:-4]}.webp'; n.file_format = 'WEBP'; n.save(quality=84); bpy.data.images.remove(im); bpy.data.images.remove(n)
    print('PACK', w, x, half * 2, round(half * 2 / x, 3), sum(os.path.getsize(x) for x in glob.glob(o + '/*.webp')) // 1024, 'KB')
