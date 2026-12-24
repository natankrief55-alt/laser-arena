# Covers the flag and unit badges on the sleeves with plain cloth from the trousers.
import bpy, numpy as np, os
for who, sm in (('01', 'sm002'), ('03', 'sm004'), ('04', 'sm005')):
    f = os.path.abspath(f'rb/Military_Male_{who}/Textures/{sm}_body_color_acu.tga'); i = bpy.data.images.load(f); n = 2048; p = np.empty(n * n * 4, np.float32); i.pixels.foreach_get(p); p = p.reshape(n, n, 4)[::-1].copy(); k = n / 858.7
    for x0, sx in ((104, 24), (668, 668)):
        y0, y1 = (424, 520) if who == '03' else (446, 552); w, h = int(86 * k), int((y1 - y0) * k); X, Y = int(x0 * k), int(y0 * k); src = p[int(50 * k):int(50 * k) + h, int(sx * k):int(sx * k) + w, :3].copy()
        r = lambda m: np.clip(np.minimum(np.arange(m), np.arange(m)[::-1]) / 22, 0, 1); a = (r(h)[:, None] * r(w)[None])[..., None]; d = p[Y:Y + h, X:X + w, :3]; src *= d.mean() / src.mean(); d[:] = d * (1 - a) + src * a
    p[..., 3] = 1; o = bpy.data.images.new('o', n, n); o.pixels.foreach_set(p[::-1].reshape(-1)); o.filepath_raw = os.path.abspath(f'rb/{sm}_body_plain.png'); o.file_format = 'PNG'; o.save(); print('PATCHED', who)
