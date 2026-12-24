# Sounds of the VENOM season gun. All synthesised.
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
def bubbles(t, n, lo, hi):
    y = np.zeros(len(t))
    for s in np.sort(rng.uniform(0, t[-1] * .85, n)):
        a = np.maximum(0, t - s); f = rng.uniform(lo, hi); y += (t > s) * np.sin(2 * np.pi * f * a * (1 + 5 * a)) * np.exp(-a * rng.uniform(26, 60)) * rng.uniform(.3, 1)
    return u(y)
t = T(.8); save('sig_venom', u(band(N(t), 150, 1100)) * np.exp(-t * 15) + .55 * u(band(N(t), 2200, 8500)) * np.minimum(1, t * 30) * np.exp(-t * 5.5) + .6 * bubbles(t, 12, 260, 900) * np.exp(-t * 2.5), .8, .2)
t = T(1.9); save('kill_venom', np.tanh(1.8 * (u(band(N(t), 60, 700)) * np.exp(-t * 8) + .6 * u(band(N(t), 1800, 8000)) * np.minimum(1, t * 8) * np.exp(-t * 1.9) + .9 * bubbles(t, 46, 140, 760) * np.exp(-t * 1.1) + .5 * sweep(t, 420, 60, 4) * np.exp(-t * 3))), .9, .5)
# getting a reward: a rush, a hit of light, and a rising chord; the big one is deeper and longer
def chord(t, at, notes, d): return sum((np.sin(2 * np.pi * f * np.maximum(0, t - at - i * .055)) + .35 * np.sin(4 * np.pi * f * np.maximum(0, t - at - i * .055)) + .12 * np.sin(6.02 * np.pi * f * np.maximum(0, t - at - i * .055))) * (t > at + i * .055) * np.exp(-np.maximum(0, t - at - i * .055) * d) for i, f in enumerate(notes))
rush = lambda t, at: u(band(N(t), 500, 6000)) * np.clip(t / at, 0, 1) ** 3 * (t < at)
t = T(1.9); hit = np.maximum(0, t - .22); save('reveal', .5 * rush(t, .22) + .5 * (t > .22) * u(band(N(t), 900, 9000)) * np.exp(-hit * 26) + .30 * chord(t, .24, (659, 831, 988, 1319), 3.4), .75, .5)
t = T(2.8); save('reveal_big', .55 * rush(t, .22) + (t > .22) * (.9 * sweep(hit[:1].repeat(len(t)) + np.maximum(0, t - .22), 150, 42, 9) * np.exp(-np.maximum(0, t - .22) * 3.6) + .6 * u(band(N(t), 700, 10000)) * np.exp(-np.maximum(0, t - .22) * 13)) + .30 * chord(t, .26, (440, 554, 659, 880, 1109, 1319), 2.1) + .10 * u(band(N(t), 5000, 12000)) * (t > .3) * np.exp(-np.maximum(0, t - .3) * 2), .85, .8)
