# Boots and cover hits, synthesised from scratch.
import sys, wave, numpy as np
OUT = sys.argv[-1]; SR = 44100; rng = np.random.default_rng(5); T = lambda s: np.arange(int(s * SR)) / SR
def band(x, lo, hi): f = np.fft.rfft(x); q = np.fft.rfftfreq(len(x), 1 / SR); f *= 1 / (1 + (lo / np.maximum(q, 1)) ** 4) / (1 + (q / hi) ** 4); y = np.fft.irfft(f, len(x)); return y / abs(y).max()
def save(n, y, peak):
    y = y / abs(y).max() * peak; k = int(.02 * SR); y[-k:] *= np.linspace(1, 0, k)
    with wave.open(f'{OUT}/{n}.wav', 'wb') as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((y * 32767).astype('<i2').tobytes())
    print('WAV', n)
t = T(.24); N = lambda: rng.standard_normal(len(t))
save('boot', np.sin(2 * np.pi * np.cumsum(62 + 70 * np.exp(-t * 60)) / SR) * np.exp(-t * 34) + .45 * band(N(), 250, 2200) * np.exp(-t * 48) + .22 * band(N(), 1500, 6000) * np.exp(-abs(t - .05) * 70) + .1 * band(N(), 2500, 9000) * np.exp(-abs(t - .11) * 45), .8)
t = T(.35); save('cover_hit', band(N(), 500, 7000) * np.exp(-t * 60) + .7 * np.sin(2 * np.pi * 190 * t) * np.exp(-t * 55) + .18 * band(N(), 1800, 8000) * np.exp(-t * 14) * (rng.random(len(t)) > .6), .8)
