# The badges as small pictures. blender -b --python packmedals.py -- <renders> <repo>
import bpy, sys, os, glob, numpy as np
D, REPO = sys.argv[-2:]
for f in glob.glob(D + '/*.png'):
    im = bpy.data.images.load(f); w, h = im.size; p = np.empty(w * h * 4, np.float32); im.pixels.foreach_get(p); p = p.reshape(h, w, 4); ys, xs = np.where(p[..., 3] > .02); p = p[ys.min():ys.max() + 1, xs.min():xs.max() + 1].copy(); h, w = p.shape[:2]
    p[..., :3] = np.clip(p[..., :3] * 1.12, 0, 1); H = 300; o = bpy.data.images.new('t', w, h, alpha=True); o.alpha_mode = 'STRAIGHT'; o.pixels.foreach_set(p.reshape(-1)); o.scale(round(w * H / h), H); o.filepath_raw = f"{REPO}/assets/ranks/{os.path.basename(f)[:-4]}.webp"; o.file_format = 'WEBP'; o.save(quality=88); print('PACKED', os.path.basename(f), os.path.getsize(o.filepath_raw) // 1024, 'KB')
