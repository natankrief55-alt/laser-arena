# Drone and wave sounds, synthesised from scratch (no third-party recordings).
import sys, wave, numpy as np
OUT = sys.argv[-1]; SR = 44100; rng = np.random.default_rng(11); T = lambda s: np.arange(int(s * SR)) / SR
def band(x, lo, hi): f = np.fft.rfft(x); q = np.fft.rfftfreq(len(x), 1 / SR); f *= 1 / (1 + (lo / np.maximum(q, 1)) ** 4) / (1 + (q / hi) ** 4); return np.fft.irfft(f, len(x))
def save(n, y, peak=.85, fade=.01):
    y = y / abs(y).max() * peak
    if fade: k = int(fade * SR); y[-k:] *= np.linspace(1, 0, k); y[:40] *= np.linspace(0, 1, 40)
    with wave.open(f'{OUT}/{n}.wav', 'wb') as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((y * 32767).astype('<i2').tobytes())
    print('WAV', n, round(len(y) / SR, 2), 's rms', round(float(np.sqrt((y ** 2).mean())), 3))
def rotor(bases, blades, sec, air):  # whole number of cycles, so the loop has no seam
    t = T(sec); y = np.zeros(len(t))
    for i, b in enumerate(bases):
        wob = 2 * np.pi * b * t + 1.3 * np.sin(2 * np.pi * (1 + i % 2) * t / sec + i)
        for h in range(1, 13): y += np.sin(h * blades * wob + i * h * 1.7) / h ** 1.15 * (1.25 if h % 2 else .8)
        for h in (1, 3): y += .35 * np.sin(h * wob + i) / h
    nz = band(rng.standard_normal(len(t)), 700, 6500); nz /= nz.std(); return y / y.std() + air * nz * (1 + .5 * np.sin(2 * np.pi * bases[0] * blades * t))
save('drone_quad', rotor([88, 90.5, 93, 95.5], 2, 2.0, .35), .7, 0)
save('drone_heavy', rotor([38, 40.5], 3, 2.0, .5), .8, 0)
t = T(.75); f = 240 * (9 ** (t / .75)); ph = 2 * np.pi * np.cumsum(f) / SR; save('drone_charge', (np.sin(ph) + .5 * np.sin(2.01 * ph) + .3 * np.sin(ph * 3.02)) * (t / .75) ** 1.6 * (1 + .4 * np.sin(2 * np.pi * 34 * t)), .7)
t = T(.3); z = np.repeat(rng.standard_normal(len(t) // 40 + 1), 40)[:len(t)] * (np.repeat(rng.random(len(t) // 500 + 1), 500)[:len(t)] > .35); save('drone_zap', (band(z, 900, 9000) + .5 * np.sign(np.sin(2 * np.pi * 118 * t)) * abs(z) * .3 + .6 * band(rng.standard_normal(len(t)), 2000, 7000) * np.exp(-t * 90)) * np.exp(-t * 11), .8)
t = T(1.5); boom = np.sin(2 * np.pi * np.cumsum(46 + 95 * np.exp(-t * 14)) / SR) * np.exp(-t * 5); crack = band(rng.standard_normal(len(t)), 300, 8000) * np.exp(-t * 26); rum = band(rng.standard_normal(len(t)), 40, 480) * np.exp(-t * 3.6); deb = np.zeros(len(t))
for _ in range(16):
    s = int((.12 + rng.random() * .9) * SR); m = min(len(t) - s, 5000); q = np.arange(m) / SR; fr = 900 + rng.random() * 3200; deb[s:s + m] += np.sin(2 * np.pi * fr * q) * np.exp(-q * (60 + 80 * rng.random())) * rng.random()
save('drone_down', np.tanh(1.8 * (1.1 * boom + 1.2 * crack / abs(crack).max() + .9 * rum / abs(rum).max() + .16 * deb)), .92, .1)
t = T(.5); save('coin_get', sum(np.sin(2 * np.pi * f * np.maximum(0, t - d)) * np.exp(-np.maximum(0, t - d) * 9) * (t >= d) for f, d in ((1318, 0), (1976, .07), (3952, .07))), .5)
t = T(1.4); save('wave_start', np.tanh(1.5 * sum(np.sin(2 * np.pi * f * t + .4 * np.sin(2 * np.pi * 5 * t)) / (i + 1) for i, f in enumerate((73.4, 110, 146.8, 220))) * np.minimum(1, t * 12) * np.exp(-t * 2.4) + .5 * np.sin(2 * np.pi * np.cumsum(38 + 60 * np.exp(-t * 20)) / SR) * np.exp(-t * 4)), .8, .2)
