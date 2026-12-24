# Battle ambience (seamless, 64 s stereo) from the game's own CC0 recordings, plus lobby music.
import sys, numpy as np, aud
SFX, DL, OUT = sys.argv[-3:]; SR = 44100; N = 64 * SR; rng = np.random.default_rng(11)
def load(p, ch=1): return np.asarray(aud.Sound(p).rechannel(ch).resample(SR).data(), np.float32).reshape(-1, ch).copy()
F = np.fft.rfftfreq(N, 1 / SR)
def spec(x): return np.fft.rfft(x, N)
def lp(fc, o=2): return 1 / np.sqrt(1 + (F / fc) ** (2 * o))
def hp(fc, o=2): return 1 - 1 / np.sqrt(1 + (F / fc) ** (2 * o))
def ir(sec, decay, seed):  # open-air echo: sparse reflections over a diffuse tail
    r = np.random.default_rng(seed); n = int(sec * SR); t = np.arange(n) / SR; h = r.standard_normal(n) * np.exp(-t * decay) * .02 * np.minimum(1, t / .06); h[0] = 1
    for k in range(7): h[int(r.uniform(.12, .9) * SR)] += .4 * np.exp(-k * .35) * r.choice([-1, 1])
    return spec(h)
IR = [ir(2.6, 2.2, 1), ir(2.6, 2.2, 2)]
import wave
def lowpass(x, fc): f = np.fft.rfftfreq(len(x), 1 / SR); return np.fft.irfft(np.fft.rfft(x) / np.sqrt(1 + (f / fc) ** 4), len(x))
m = load(DL + '/boss.wav', 2); m = m / abs(m).max() * .8
aud.Sound.buffer(np.ascontiguousarray(m, np.float32), SR).write(f'{OUT}/training.ogg', SR, 2, aud.FORMAT_S16, aud.CONTAINER_OGG, aud.CODEC_VORBIS, 128000)
print('OGG training sec', len(m) / SR, 'seam', abs(m[-1] - m[0]).max().round(3))
# drones shoot energy, not bullets: a short falling zap with a soft body
n = int(.26 * SR); t = np.arange(n) / SR; f = 260 + 1500 * np.exp(-t * 26); ph = 2 * np.pi * np.cumsum(f) / SR
y = (np.sin(ph) + .35 * np.sin(2 * ph) + .25 * np.sin(ph * 1.012)) * np.exp(-t * 15) + .5 * np.sin(2 * np.pi * 95 * t) * np.exp(-t * 22) + .12 * rng.standard_normal(n) * np.exp(-t * 60)
y = lowpass(y, 5200); y[:40] *= np.linspace(0, 1, 40); y[-400:] *= np.linspace(1, 0, 400); y = y / abs(y).max() * .75
with wave.open(f'{SFX}/enemy_laser.wav', 'wb') as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((y * 32767).astype('<i2').tobytes())
