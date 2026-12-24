# Adds the laser beams to the icon picture. blender -b --python icon.py -- in.png out.png
import bpy, sys, json, os, numpy as np
a = sys.argv[sys.argv.index('--') + 1:]; im = bpy.data.images.load(os.path.abspath(a[0])); n = im.size[0]; p = np.empty(n * n * 4, np.float32); im.pixels.foreach_get(p); p = p.reshape(n, n, 4)[::-1].copy(); J = json.load(open(a[0][:-4] + '.json')); C = p[..., :3]
yy, xx = np.mgrid[0:n, 0:n] / n; C *= (1 - .55 * np.clip(np.hypot(xx - .5, yy - .45) - .25, 0, 1))[..., None]; C += np.stack([.10 * np.exp(-((xx - .12) / .28) ** 2), xx * 0 + .012, .16 * np.exp(-((xx - .88) / .28) ** 2)], -1) * np.exp(-((yy - .3) / .4) ** 2)[..., None] * (C.mean(2, keepdims=True) < .06)
def add(v, col): global C; C = 1 - (1 - np.clip(C, 0, 1)) * (1 - np.clip(v[..., None] * np.array(col), 0, 1))
for k, col in (('b', (1, .06, .05)), ('r', (.06, .38, 1))):
    (x0, y0, _), (x1, y1, _) = J[k]; A = np.array([x0, 1 - y0]); D = np.array([x1, 1 - y1]) - A; D /= np.hypot(*D); t = (xx - A[0]) * D[0] + (yy - A[1]) * D[1]; d = np.abs((xx - A[0]) * D[1] - (yy - A[1]) * D[0]); w = .0055 + .020 * np.clip(t, 0, 1); on = 1 / (1 + np.exp(-t * 260))
    add(.55 * np.exp(-(d / (w * 5)) ** 1.3) * on, col); add(1.0 * np.exp(-(d / (w * 1.5)) ** 2) * on, col); add(np.exp(-(d / (w * .62)) ** 4) * on, (1, .93, .93) if k == 'b' else (.92, .97, 1))
    r = np.hypot(xx - A[0], yy - A[1]); add(np.exp(-(r / .022) ** 1.4), (1, 1, 1)); add(.75 * np.exp(-(r / .07) ** 1.2), col)
p[..., :3] = np.clip(C, 0, 1); p[..., 3] = 1; o = bpy.data.images.new('o', n, n); o.pixels.foreach_set(p[::-1].reshape(-1)); o.filepath_raw = os.path.abspath(a[1]); o.file_format = 'PNG'; o.save(); print('ICON', J)
