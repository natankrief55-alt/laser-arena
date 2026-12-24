# Android icons (legacy + adaptive) and the 512 store picture from the finished art. blender -b --python iconset.py -- art.png <repo>
import bpy, sys, os, numpy as np
a = sys.argv[sys.argv.index('--') + 1:]; im = bpy.data.images.load(os.path.abspath(a[0])); n = im.size[0]; p = np.empty(n * n * 4, np.float32); im.pixels.foreach_get(p); p = p.reshape(n, n, 4)[::-1]; REPO = a[1]
def small(q, s):  # area average
    m = q.shape[0]; e = np.linspace(0, m, s + 1); c = np.concatenate([np.zeros((1, m, 4)), np.cumsum(q.astype(np.float64), 0)]); f = lambda c, e: c[np.floor(e).astype(int)] + (e % 1)[:, None, None] * (c[np.minimum(np.floor(e).astype(int) + 1, m)] - c[np.floor(e).astype(int)])
    r = np.diff(f(c, e), axis=0).transpose(1, 0, 2); c = np.concatenate([np.zeros((1, s, 4)), np.cumsum(r, 0)]); return (np.diff(f(c, e), axis=0).transpose(1, 0, 2) / (m / s) ** 2).astype(np.float32)
def save(q, f): os.makedirs(os.path.dirname(f), exist_ok=True); h, w = q.shape[:2]; o = bpy.data.images.new('o', w, h, alpha=True); o.alpha_mode = 'STRAIGHT'; o.pixels.foreach_set(q[::-1].astype(np.float32).reshape(-1)); o.filepath_raw = f; o.file_format = 'PNG'; o.save()
def mask(q, r): s = q.shape[0]; y, x = np.abs(np.mgrid[0:s, 0:s] + .5 - s / 2) / (s / 2); d = (x ** r + y ** r) ** (1 / r); q = q.copy(); q[..., 3] = np.clip((1 - d) * s / 2 + .5, 0, 1); return q
k = int(n * .16); mid = p[k:n - k, k:n - k]; res = REPO + '/ci/android/res'
for d, s in (('mdpi', 1), ('hdpi', 1.5), ('xhdpi', 2), ('xxhdpi', 3), ('xxxhdpi', 4)):
    save(small(p, int(108 * s)), f'{res}/mipmap-{d}/ic_launcher_art.png'); save(mask(small(mid, int(48 * s)), 5), f'{res}/mipmap-{d}/ic_launcher.png')
save(small(mid, 512), REPO + '/ci/android/store_icon_512.png'); W = np.full((560, 1160, 4), .22, np.float32); W[..., 3] = 1
def put(q, x, y): s = q.shape[0]; W[y:y + s, x:x + s, :3] = W[y:y + s, x:x + s, :3] * (1 - q[..., 3:]) + q[..., :3] * q[..., 3:]
put(mask(small(mid, 500), 5), 20, 30); put(mask(small(mid, 240), 2), 560, 30); put(mask(small(mid, 144), 5), 840, 30); put(mask(small(mid, 96), 5), 1020, 30); put(mask(small(mid, 48), 5), 1020, 160); save(W, os.path.abspath('ic2/preview.png')); print('ICONSET')
