# Store pictures: items as 320 px squares, rare guns like the other portraits.
import bpy, sys, os, numpy as np
D, REPO = sys.argv[-2], sys.argv[-1]
def load(f): im = bpy.data.images.load(f); w, h = im.size; p = np.empty(w * h * 4, np.float32); im.pixels.foreach_get(p); return p.reshape(h, w, 4)
def fit(p, W, H, f, fmt, q):
    h, w = p.shape[:2]; im = bpy.data.images.new('t', w, h, alpha=True); im.alpha_mode = 'STRAIGHT'; im.pixels.foreach_set(p.reshape(-1).astype(np.float32)); im.scale(W, H); im.filepath_raw = f; im.file_format = fmt; im.save(quality=q); print('PACKED', os.path.basename(f), W, H, os.path.getsize(f) // 1024, 'KB')
def crop(p, m=4): ys, xs = np.where(p[..., 3] > .02); return p[max(0, ys.min() - m):ys.max() + m + 1, max(0, xs.min() - m):xs.max() + m + 1]
for g in ('smoke', 'flash', 'frag', 'emp', 'shield', 'medkit', 'radar'):
    p = crop(load(f'{D}/{g}.png')); h, w = p.shape[:2]; s = max(h, w); q = np.zeros((s, s, 4), np.float32); q[(s - h) // 2:(s - h) // 2 + h, (s - w) // 2:(s - w) // 2 + w] = p; q[..., :3] = np.clip(q[..., :3] * 1.12, 0, 1); fit(q, 320, 320, f'{REPO}/assets/gear/{g}.webp', 'WEBP', 88)
# the drone is the one that flies in the game
p = load(f'{REPO}/assets/drones/quad.webp'); H = p.shape[0]; c = 1 * 17 + 5; x, y = c % 8 * 480, c // 8 * 300; q = crop(p[H - y - 300:H - y, x:x + 480].copy()); h, w = q.shape[:2]; s = max(h, w); z = np.zeros((s, s, 4), np.float32); z[(s - h) // 2:(s - h) // 2 + h, (s - w) // 2:(s - w) // 2 + w] = q; fit(z, 320, 320, f'{REPO}/assets/gear/drone.webp', 'WEBP', 88)
for g in ('phoenix', 'storm', 'void'):
    p = crop(load(f'{D}/{g}.png')); p[..., :3] = np.clip(p[..., :3] * 1.15, 0, 1); fit(p, 1100, int(p.shape[0] * 1100 / p.shape[1]), f'{REPO}/assets/weapons/thumb_{g}.png', 'PNG', 100)
