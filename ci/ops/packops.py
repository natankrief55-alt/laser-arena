# Packs the campaign's people, elite soldier and radio post into assets/ops. blender ... -- <frames dir> <post.png> <out dir>
import bpy, sys, os, glob, json, numpy as np
D, POST, OUT = sys.argv[-3:]; os.makedirs(OUT, exist_ok=True)
def load(f): im = bpy.data.images.load(f); w, h = im.size; p = np.empty(w * h * 4, np.float32); im.pixels.foreach_get(p); bpy.data.images.remove(im); return p.reshape(h, w, 4)[::-1].copy()
def save(A, f, q=88): h, w = A.shape[:2]; n = bpy.data.images.new('a', w, h, alpha=True); n.alpha_mode = 'STRAIGHT'; n.pixels.foreach_set(A[::-1].reshape(-1)); n.filepath_raw = f; n.file_format = 'WEBP'; n.save(quality=q); print('PACK', os.path.basename(f), w, h, os.path.getsize(f) // 1024, 'KB')
for who, name, n in (('Business_Male_01', 'man', 38), ('Business_Female_01', 'woman', 38), ('Medical_Female_01', 'medic', 38), ('elite', 'elite', 72)):
    fs = sorted(glob.glob(f'{D}/{who}/f_*.png')); assert len(fs) == n, (who, len(fs)); a = load(fs[0]); h, w = a.shape[:2]; S = np.zeros((-(-n // 8) * h, 8 * w, 4), np.float32)
    for i, f in enumerate(fs):
        p = load(f); r, c = divmod(i, 8); edge = max(p[2, :, 3].max(), p[:, 2, 3].max(), p[:, -3, 3].max()); p[:2] = p[-2:] = 0; p[:, :2] = p[:, -2:] = 0; S[r * h:(r + 1) * h, c * w:(c + 1) * w] = p
        if edge > .3: print('PACK edge', name, i, round(float(edge), 2))
    save(S, f'{OUT}/{name}.webp')
p = load(POST); h, w = p.shape[:2]; e = lambda n, m: np.clip(np.minimum(np.arange(n), np.arange(n)[::-1]) / m, 0, 1); f = e(w, 70)[None, :] * np.clip(np.arange(h)[::-1] / 16, 0, 1)[:, None]; soft = p[..., 3] < .9; p[..., 3] = np.where(soft, p[..., 3] * f, p[..., 3]); save(p, f'{OUT}/post.webp')
