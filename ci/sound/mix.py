# Loud, punchy gunshots from the CC0 recordings, and a quiet suspense bed for solo.
# blender -b --factory-startup --python mix.py -- <dir with original shots> <repo>
import aud, sys, wave, os, numpy as np
IN, REPO = sys.argv[-2:]; SR = 44100
def load(p): return np.asarray(aud.Sound(p).rechannel(1).resample(SR).data(), dtype=np.float64).reshape(-1).copy()
def band(x, lo, hi, o=4): f = np.fft.rfft(x, len(x) * 2); q = np.fft.rfftfreq(len(x) * 2, 1 / SR); return np.fft.irfft(f / (1 + (lo / np.maximum(q, 1)) ** o) / (1 + (q / hi) ** o))[:len(x)]
def env(x, a, r):  # peak follower: fast up, slow down
    y = np.empty(len(x)); e = 0.; ka, kr = np.exp(-1 / (a * SR)), np.exp(-1 / (r * SR))
    for i, v in enumerate(np.abs(x)): k = ka if v > e else kr; e = k * e + (1 - k) * v; y[i] = e
    return y
def loud(x): n = SR // 10; return max(np.sqrt((x[i:i + n] ** 2).mean()) for i in range(0, max(1, len(x) - n), n // 4))
def save(f, x):
    k = int(.03 * SR); x = x.copy(); x[-k:] *= np.linspace(1, 0, k)
    with wave.open(f, 'wb') as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((np.clip(x, -1, 1) * 32767).astype('<i2').tobytes())
# thump pitch, thump length, body boost, length s, drive
G = dict(pistol=(150, 26, 1.0, .75, 2.2), rifle=(125, 22, 1.1, .62, 2.4), shotgun=(88, 13, 1.5, 1.3, 2.8), sniper=(74, 10, 1.6, 1.9, 3.0))
for g, (hz, dec, body, sec, drive) in G.items():
    for take in range(4):
        x = load(f"{IN}/{g}{'2' if take % 2 else ''}.wav"); p = [1, 1, .955, 1.045][take]; x = np.interp(np.arange(0, len(x) - 1, p), np.arange(len(x)), x)
        s = max(0, int(np.argmax(abs(x) > .25 * abs(x).max())) - 40); x = x[s:s + int(sec * SR)]; x /= abs(x).max(); t = np.arange(len(x)) / SR  # starts at once
        x = x / (env(x, .0004, .07) + .10) ** .62  # lifts the body and the tail under the crack
        x /= abs(x).max(); x = x + body * .8 * band(x, 180, 900) / (abs(band(x, 180, 900)).max() + 1e-9) * np.exp(-t * 7)
        x += .75 * np.sin(2 * np.pi * np.cumsum(hz * (1 + 1.6 * np.exp(-t * 70))) / SR) * np.exp(-t * dec); x *= np.exp(-np.maximum(0, t - .12) * (3.2 if sec < 1 else 1.7))
        x = band(x, 45, 15000); x = np.tanh(1.6 * drive * x / abs(x).max()); x = x / abs(x).max() * .985; save(f"{REPO}/assets/sfx/{g}{take + 1 if take else ''}.wav", x); print('MIX', g, take + 1, 'loudest100ms', round(loud(x), 3))
# suspense: 48 s, every part repeats a whole number of times so the loop is seamless
L = 48; n = L * SR; t = np.arange(n) / SR; rng = np.random.default_rng(8); c = lambda f: round(f * L) / L; y = np.zeros(n)
for f, a in ((55, .5), (82.5, .28), (110, .45), (110.6, .4), (164.8, .22), (220.5, .16), (233.1, .11)):  # the low dark chord with a sour top
    y += a * sum(np.sin(2 * np.pi * c(f) * h * t + h) / h ** 1.7 for h in range(1, 6)) * (.65 + .35 * np.sin(2 * np.pi * t * round(rng.uniform(1, 4)) / L + rng.uniform(0, 6)))
def ring(x, at, g):  # wraps round the end
    i = (int(at * SR) + np.arange(len(x))) % n; np.add.at(y, i, x * g)
q = np.arange(int(.5 * SR)) / SR; beat = np.sin(2 * np.pi * np.cumsum(58 + 60 * np.exp(-q * 45)) / SR) * np.exp(-q * 13) + .22 * np.sin(2 * np.pi * 172 * q) * np.exp(-q * 26)
for k in range(L // 2): ring(beat, k * 2, 1.15); ring(beat, k * 2 + .34, .75)  # heartbeat
q = np.arange(int(5 * SR)) / SR
for at, f in ((7, 311), (19, 293.7), (31, 329.6), (43, 277.2)): ring(sum(np.sin(2 * np.pi * f * m * q * (1 + .0006 * np.sin(2 * np.pi * 4 * q))) / (i + 1) for i, m in enumerate((1, 1.006, 2.41, 3.9))) * np.sin(np.pi * q / 5) ** 2, at, .13)  # far metallic swells
air = rng.standard_normal(n); f = np.fft.rfft(air); fr = np.fft.rfftfreq(n, 1 / SR); air = np.fft.irfft(f / (1 + (300 / np.maximum(fr, 1)) ** 4) / (1 + (fr / 1100) ** 4), n); y += .25 * air / air.std() * (.5 + .5 * np.sin(2 * np.pi * 3 * t / L))
q = np.arange(int(.05 * SR)) / SR; tick = np.sin(2 * np.pi * 1450 * q) * np.exp(-q * 160)
for k in range(L * 2): ring(tick, k * .5, .10 if k % 4 else .17)
y = np.tanh(y / (3.2 * y.std())); y *= .15 / np.sqrt((y ** 2).mean()); save(REPO + '/tension.tmp.wav', y)
import bpy
snd = aud.Sound(REPO + '/tension.tmp.wav'); snd.write(REPO + '/assets/music/tension.ogg', SR, aud.CHANNELS_MONO, aud.FORMAT_S16, aud.CONTAINER_OGG, aud.CODEC_VORBIS, 112000); os.remove(REPO + '/tension.tmp.wav'); print('MIX tension rms .15 seam', abs(y[0] - y[-1]).round(3), os.path.getsize(REPO + '/assets/music/tension.ogg') // 1024, 'KB')
