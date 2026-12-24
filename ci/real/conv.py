# Puts the menu pictures and gun portraits into assets/.
import bpy, sys, os, numpy as np
REPO = sys.argv[-1]
def load(f): im = bpy.data.images.load(os.path.abspath(f)); w, h = im.size; p = np.empty(w * h * 4, np.float32); im.pixels.foreach_get(p); return p.reshape(h, w, 4)[::-1].copy()
def save(p, f, fmt, q=86, alpha=False): h, w = p.shape[:2]; n = bpy.data.images.new('o', w, h, alpha=alpha); n.alpha_mode = 'STRAIGHT' if alpha else 'NONE'; n.pixels.foreach_set(p[::-1].reshape(-1)); n.filepath_raw = f; n.file_format = fmt; n.save(quality=q); print('CONV', os.path.basename(f), w, h, os.path.getsize(f) // 1024)
def grade(p, sat, tint, gain):  # one cool, slightly washed film look over every picture
    c = p[..., :3]; g = c.mean(2, keepdims=True); c = (g + (c - g) * sat) * np.array(tint) * gain; p[..., :3] = np.clip(c, 0, 1); p[..., 3] = 1; return p
for k, s, t, g in (('home', .55, (.92, 1, 1.08), .72), ('splash', .75, (.96, 1, 1.04), .92), ('solo', .85, (1, 1, 1), .95), ('ffa', .9, (1, 1, 1), 1.15), ('teams', .85, (1, 1, 1.02), .95), ('drones', .85, (1, 1, 1), 1)): save(grade(load(f's3/{k}.png'), s, t, g), f'{REPO}/assets/menu/{k}.webp', 'WEBP')
for w in ('rifle', 'pistol', 'shotgun', 'sniper'):
    p = load(f'gf/{w}.png'); p[..., :3] = np.clip(p[..., :3] * {'rifle': 1.45, 'shotgun': 1.4}.get(w, 1.05), 0, 1); ys, xs = np.where(p[..., 3] > .02); p = p[max(0, ys.min() - 4):ys.max() + 5, max(0, xs.min() - 4):xs.max() + 5]; k = p.shape[1] / 1100; p = p[:int(p.shape[0] / k) * 10000]  # box filter down to 1100 wide
    H = int(p.shape[0] / k); im = bpy.data.images.new('t', p.shape[1], p.shape[0], alpha=True); im.alpha_mode = 'STRAIGHT'; im.pixels.foreach_set(p[::-1].reshape(-1)); im.scale(1100, H); q = np.empty(1100 * H * 4, np.float32); im.pixels.foreach_get(q); save(q.reshape(H, 1100, 4)[::-1].copy(), f'{REPO}/assets/weapons/thumb_{w}.png', 'PNG', 100, True)
