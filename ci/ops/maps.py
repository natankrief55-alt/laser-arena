# Satellite pictures for the chapters: relief from fractal noise, real ground photos (Poly Haven, CC0), roads, rivers, sea.
import bpy, sys, os, numpy as np
D, OUT = sys.argv[-2:]; W, H = 1200, 600; os.makedirs(OUT, exist_ok=True)
def tex(n):
    im = bpy.data.images.load(f'{D}/{n}.jpg'); w, h = im.size; p = np.empty(w * h * 4, np.float32); im.pixels.foreach_get(p); bpy.data.images.remove(im); p = p.reshape(h, w, 4)[..., :3]; k = max(1, w // 512); p = p[:h // k * k, :w // k * k].reshape(h // k, k, w // k, k, 3).mean((1, 3)); l = p @ np.array((.3, .59, .11)); l = l / l.mean(); return (p / p.mean((0, 1))) * .3 + l[..., None] * .7
def noise(rng, base, octs=7, gain=.52, ridge=False):
    out = np.zeros((H, W)); amp = 1; tot = 0
    for o in range(octs):
        n = base * 2 ** o; gy, gx = n + 2, 2 * n + 2; g = rng.random((64, 64)); an = rng.random() * 6.28; Y, X = np.mgrid[0:H, 0:W] * (n / H); y = X * np.sin(an) + Y * np.cos(an) + 40; x = X * np.cos(an) - Y * np.sin(an) + 40; yi, xi = np.floor(y).astype(int), np.floor(x).astype(int); fy, fx = y - yi, x - xi; fy, fx = (f * f * (3 - 2 * f) for f in (fy, fx)); G = lambda a, b: g[a % 64, b % 64]
        v = (G(yi, xi) * (1 - fx) + G(yi, xi + 1) * fx) * (1 - fy) + (G(yi + 1, xi) * (1 - fx) + G(yi + 1, xi + 1) * fx) * fy
        if ridge: v = 1 - np.abs(v * 2 - 1)
        out += v * amp; tot += amp; amp *= gain
    out /= tot; return (out - out.min()) / (out.max() - out.min())
def blur(a, n):
    for ax in (0, 1):
        k = np.ones(n) / n; a = np.apply_along_axis(lambda r: np.convolve(np.pad(r, n // 2, 'edge'), k, 'valid')[:r.size], ax, a)
    return a
# name, ground, second ground, low colour, high colour, relief, sea level, snow line, ridge
CH = [('c1', 'aerial_grass_rock', 'rocky_terrain_02', (.17, .20, .09), (.34, .31, .19), 3.0, 0, 2, 0), ('c2', 'aerial_sand', 'aerial_sand', (.47, .36, .23), (.62, .50, .35), 3.6, 0, 2, 1), ('c3', 'coast_sand_rocks_02', 'aerial_beach_01', (.42, .37, .27), (.22, .25, .14), 3.6, .42, 2, 0),
      ('c4', 'aerial_rocks_02', 'aerial_rocks_04', (.20, .19, .13), (.36, .33, .29), 6.5, 0, 2, 1), ('c5', 'aerial_rocks_04', 'snow_field_aerial', (.34, .35, .36), (.78, .82, .88), 5.0, 0, .33, 0), ('c6', 'aerial_asphalt_01', 'aerial_mud_1', (.23, .23, .23), (.31, .29, .26), 1.4, .36, 2, 0),
      ('c7', 'rocky_terrain_02', 'aerial_grass_rock', (.06, .10, .05), (.13, .17, .08), 4.4, .16, 2, 0), ('c8', 'aerial_sand', 'aerial_rocks_02', (.42, .20, .11), (.58, .33, .20), 6.0, 0, 2, 1), ('c9', 'aerial_rocks_02', 'snow_field_aerial', (.17, .18, .19), (.74, .79, .87), 9.0, 0, .46, 1), ('c10', 'aerial_mud_1', 'aerial_rocks_04', (.07, .065, .065), (.20, .16, .14), 8.0, 0, 2, 1)]
for s, (name, a, b, lo, hi, relief, sea, snow, ridge) in enumerate(CH):
    rng = np.random.default_rng(40 + s); h = noise(rng, 2, ridge=bool(ridge)); h = h ** (1.25 if ridge else 1); ta, tb = tex(a), tex(b); fine = noise(rng, 24, 4)
    def tile(t, k=1.0): yy, xx = np.mgrid[0:H, 0:W]; return t[(yy * k).astype(int) % t.shape[0], (xx * k).astype(int) % t.shape[1]]
    mix = np.clip((h + (fine - .5) * .3 - .45) * 5 + .5, 0, 1)[..., None]; col = np.array(lo) * (1 - mix) + np.array(hi) * mix; g = tile(ta, 1.6) * (1 - mix) + tile(tb, 1.6) * mix; col = col * (g * .75 + .25)
    if snow < 2: sn = np.clip((h + (fine - .5) * .25 - snow) * 9, 0, 1)[..., None]; col = col * (1 - sn) + np.array((.80, .85, .92)) * (tile(tb, 1.6) * .5 + .5) * sn
    gy, gx = np.gradient(h * relief * 60); nz = 1 / np.sqrt(gx ** 2 + gy ** 2 + 1); light = np.clip((-gx * -.62 + -gy * .55 * -1 + .75) * nz, .12, 1.7); shade = blur(light, 3); wet = np.zeros((H, W))
    if sea: wet = np.clip((sea - h) * 26, 0, 1); shore = np.clip(1 - np.abs(h - sea) * 30, 0, 1); depth = np.clip((sea - h) * 5, 0, 1)[..., None]
    col = col * (shade * (1 - wet) + wet)[..., None]
    if sea: water = np.array((.10, .25, .27)) * (1 - depth) + np.array((.012, .055, .085)) * depth; col = col * (1 - wet[..., None]) + water * (1 + (fine - .5)[..., None] * .18) * wet[..., None]; col += (shore * wet * np.clip(noise(rng, 40, 3) - .45, 0, 1) * 1.4)[..., None]
    # roads follow the flatter ground
    yy, xx = np.mgrid[0:H, 0:W]
    for r in range(2):
        x = np.arange(W); y = H * (.3 + .42 * r) + np.cumsum(np.convolve(rng.normal(0, 1, W + 80), np.ones(81) / 81, 'valid')) * 3.2 + 26 * np.sin(x / 120 + r * 2); d = np.abs(yy - y[None]); w = 2.6 - r; road = np.clip(w + .8 - d, 0, 1) * (1 - wet); tone = np.array((.40, .38, .34)) if name not in ('c5', 'c9') else np.array((.30, .30, .31)); col = col * (1 - road[..., None] * .8) + tone * road[..., None] * .8
    # compounds: roofs and yards beside the roads
    for k in range(16):
        cx, cy = rng.integers(60, W - 60), rng.integers(60, H - 60)
        if wet[cy, cx] > 0 or abs(gx[cy, cx]) + abs(gy[cy, cx]) > .75: continue
        an = rng.random() * 3.14; c_, s_ = np.cos(an), np.sin(an)
        for q in range(rng.integers(2, 6)):
            ox, oy = cx + rng.normal(0, 17), cy + rng.normal(0, 17); l, m = rng.uniform(5, 13), rng.uniform(3.5, 7); u = (xx - ox) * c_ + (yy - oy) * s_; v = -(xx - ox) * s_ + (yy - oy) * c_
            sh = (np.abs(u - 2) < l) & (np.abs(v + 2) < m); col[sh] *= .5; rf = (np.abs(u) < l) & (np.abs(v) < m); col[rf] = np.array((.36, .35, .33)) * rng.uniform(.7, 1.35) * np.where(v[rf] > 0, 1.12, .88)[:, None]
    cl = np.clip((noise(rng, 2, 6) - .70) * 2.6, 0, .4)[..., None]; col = col * (1 - np.roll(cl, (18, 14), (0, 1)) * .55); col = col * (1 - cl) + np.array((.85, .87, .9)) * cl
    vg = 1 - .42 * (((xx / W - .5) * 1.7) ** 2 + ((yy / H - .5) * 1.7) ** 2); col = np.clip(col * vg[..., None], 0, 1); rgb = np.dstack([np.where(col < .0031, col * 12.92, 1.055 * np.maximum(col, 1e-6) ** (1 / 2.4) - .055), np.ones((H, W))]).astype(np.float32)
    n = bpy.data.images.new(name, W, H); n.pixels.foreach_set(rgb[::-1].ravel()); n.filepath_raw = f'{OUT}/{name}.webp'; n.file_format = 'WEBP'; n.save(quality=82); print('MAP', name, os.path.getsize(f'{OUT}/{name}.webp') // 1024, 'KB', flush=True)
