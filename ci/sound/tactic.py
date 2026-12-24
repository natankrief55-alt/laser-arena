# Sounds of the tactical items and the rare guns, plus the smoke texture. All synthesised.
import sys, wave, bpy, numpy as np
REPO = sys.argv[-1]; OUT = REPO + '/assets/sfx'; SR = 44100; rng = np.random.default_rng(26); T = lambda s: np.arange(int(s * SR)) / SR; N = lambda t: rng.standard_normal(len(t))
def band(x, lo, hi): f = np.fft.rfft(x); q = np.fft.rfftfreq(len(x), 1 / SR); f *= 1 / (1 + (lo / np.maximum(q, 1)) ** 4) / (1 + (q / hi) ** 4); return np.fft.irfft(f, len(x))
u = lambda y: y / abs(y).max()
def save(n, y, peak=.85, fade=.05):
    y = u(y) * peak; k = int(fade * SR); y[-k:] *= np.linspace(1, 0, k); y[:40] *= np.linspace(0, 1, 40)
    with wave.open(f'{OUT}/{n}.wav', 'wb') as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((y * 32767).astype('<i2').tobytes())
    print('WAV', n, round(len(y) / SR, 2))
sweep = lambda t, a, b, k: np.sin(2 * np.pi * np.cumsum(b + (a - b) * np.exp(-t * k)) / SR)
def crackle(t, rate, lo, hi): y = np.zeros(len(t)); i = rng.integers(0, len(t), int(rate * t[-1])); y[i] = rng.standard_normal(len(i)); return u(band(y, lo, hi))
t = T(1.9); save('gear_smoke', u(band(N(t), 90, 900)) * np.exp(-t * 9) * 1.2 + u(band(N(t), 1800, 9000)) * .55 * np.minimum(1, t * 14) * np.exp(-t * 1.1), .7, .5)
t = T(2.2); save('gear_flash', np.tanh(3 * (u(band(N(t), 200, 9000)) * np.exp(-t * 22) + sweep(t, 220, 45, 20) * np.exp(-t * 9))) + .20 * np.sin(2 * np.pi * 3950 * t) * np.exp(-t * 1.5) * np.minimum(1, t * 20), .9, .5)
t = T(1.3); save('gear_emp', sweep(t, 1900, 60, 7) * np.exp(-t * 2.5) + .7 * np.sign(np.sin(2 * np.pi * 61 * t)) * abs(u(band(N(t), 400, 6000))) * np.exp(-t * 3.2) + .8 * crackle(t, 260, 900, 9000) * np.exp(-t * 2), .85, .2)
t = T(.8); save('gear_shield', sum(np.sin(2 * np.pi * f * t * (1 + .02 * t)) * np.exp(-t * d) for f, d in ((310, 4), (623, 5), (1244, 7), (2510, 11))) + .5 * u(band(N(t), 500, 3000)) * np.exp(-t * 26), .7, .2)
t = T(.9); save('gear_medkit', .8 * u(band(N(t), 1500, 7000)) * (np.exp(-((t - .06) / .03) ** 2) + np.exp(-((t - .2) / .035) ** 2)) + .6 * sum(np.sin(2 * np.pi * f * np.maximum(0, t - s)) * (t > s) * np.exp(-np.maximum(0, t - s) * 7) for f, s in ((523, .28), (659, .38), (784, .48))), .7, .1)
t = T(1.0); save('gear_radar', sum(np.sin(2 * np.pi * 1480 * np.maximum(0, t - s)) * (t > s) * np.exp(-np.maximum(0, t - s) * 9) * g for s, g in ((0, 1), (.28, .45), (.52, .2))), .55, .2)
t = T(1.2); f = 60 + 120 * np.minimum(1, t / .8); ph = 2 * np.pi * np.cumsum(f) / SR; save('gear_drone', (sum(np.sin(h * 2 * ph + h) / h for h in range(1, 10)) + .5 * u(band(N(t), 800, 6000))) * np.minimum(1, t * 2), .6, .3)
t = T(.5); save('sig_phoenix', u(band(N(t), 160, 1600)) * np.minimum(1, t * 40) * np.exp(-t * 8) + .5 * crackle(t, 300, 1200, 7000) * np.exp(-t * 6), .7, .15)
t = T(1.0); save('sig_storm', u(band(N(t), 900, 12000)) * np.exp(-t * 30) + .8 * crackle(t, 420, 1500, 11000) * np.exp(-t * 5) + .7 * u(band(N(t), 40, 260)) * np.exp(-t * 3.4), .8, .3)
t = T(.6); save('sig_void', sweep(t, 620, 38, 13) * np.exp(-t * 5) + .4 * u(band(N(t), 100, 700)) * (t / .6) ** 2 * np.exp(-t * 3), .8, .15)
t = T(1.8); save('kill_phoenix', u(band(N(t), 70, 1300)) * np.minimum(1, t * 9) * np.exp(-t * 2.4) + .5 * crackle(t, 160, 900, 6000) * np.exp(-t * 2) + .35 * sweep(t, 900, 2300, 5) * np.exp(-((t - .28) / .16) ** 2), .9, .5)
t = T(2.2); rum = u(band(N(t), 28, 190)); save('kill_storm', np.tanh(2.4 * (u(band(N(t), 700, 13000)) * np.exp(-t * 20) + 1.1 * rum * np.exp(-t * 1.7) + .5 * crackle(t, 300, 1200, 9000) * np.exp(-t * 6))), .92, .6)
t = T(1.5); g = (t / .92) ** 2 * (t < .92); a = np.maximum(0, t - .92); save('kill_void', .8 * sweep(t, 40, 300, .9) * g + .5 * u(band(N(t), 120, 1600)) * g + 1.3 * (t >= .92) * (sweep(a, 200, 32, 9) * np.exp(-a * 5) + .4 * u(band(N(t), 200, 5000)) * np.exp(-a * 26)), .92, .2)
# smoke: a seamless cloud, light on its upper left
S = 512; q = np.fft.fftfreq(S) * S; r = np.hypot(*np.meshgrid(q, q)); r[0, 0] = 1
def cloud(p, lo): f = np.fft.fft2(rng.standard_normal((S, S))) * np.maximum(r, lo) ** -p; f[0, 0] = 0; y = np.fft.ifft2(f).real; y = (y - y.mean()) / y.std(); return np.clip(.5 + y * .21, 0, 1)
c = cloud(2.35, 3); f2 = cloud(1.9, 9); g = c * .8 + f2 * .2; gx = np.roll(g, 9, 0) + np.roll(g, 9, 1) - 2 * g; shade = np.clip(.80 + gx * .55, .5, 1); al = np.clip((g - .22) / .5, 0, 1); al = al * al * (3 - 2 * al)
px = np.stack([shade, shade, shade, al], -1).astype(np.float32); im = bpy.data.images.new('s', S, S, alpha=True); im.alpha_mode = 'STRAIGHT'; im.pixels.foreach_set(px.reshape(-1)); im.filepath_raw = REPO + '/assets/fx/smoke.webp'; im.file_format = 'WEBP'; im.save(quality=80); print('SMOKE', round(float(al.mean()), 2))
