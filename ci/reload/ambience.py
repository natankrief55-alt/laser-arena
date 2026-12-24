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
mix = np.zeros((N, 2), np.float32)
def norm(x): return x[:, 0] / abs(x).max()
G = {n: norm(load(f'{SFX}/{n}.wav')) for n in ('rifle', 'rifle2', 'sniper', 'shotgun', 'explosion')}; G['boom'] = norm(load(DL + '/boom.wav'))
def layer(events, fc, gain):  # events: (time s, name, gain, pan)
    dry = np.zeros((N, 2), np.float32)
    for t, n, g, p in events:
        x = G[n]; i = (int(t * SR) + np.arange(len(x))) % N; dry[i, 0] += x * g * np.sqrt((1 - p) / 2); dry[i, 1] += x * g * np.sqrt((1 + p) / 2)
    for c in (0, 1): mix[:, c] += np.fft.irfft(np.fft.rfft(dry[:, c]) * lp(fc) * IR[c], N).astype(np.float32) * gain
def firefight(k, near):  # bursts of 2-7 rounds, sometimes answered from the other side
    e = []
    for _ in range(k):
        t, p, g = rng.uniform(0, 64), rng.uniform(-.9, .9), rng.uniform(.4, 1); gun = rng.choice(['rifle', 'rifle2']); gap = rng.uniform(.085, .13)
        for i in range(rng.integers(2, 8)): e.append((t + i * gap * rng.uniform(.95, 1.05), gun, g * rng.uniform(.85, 1), p))
        if rng.random() < .5:
            t += rng.uniform(.9, 2)
            for i in range(rng.integers(1, 5)): e.append((t + i * rng.uniform(.18, .4), 'sniper' if near else 'rifle2', g * .8, -p))
    return e
layer(firefight(17, False), 650, .5)
layer(firefight(7, True), 1500, .34)
layer([(rng.uniform(0, 64), rng.choice(['sniper', 'shotgun']), rng.uniform(.5, 1), rng.uniform(-1, 1)) for _ in range(9)], 900, .5)
layer([(t + rng.uniform(-2, 2), rng.choice(['explosion', 'boom']), rng.uniform(.6, 1), rng.uniform(-.8, .8)) for t in (5, 14, 25, 33, 44, 56)], 330, .6)
for c in (0, 1):  # wind and the low rumble of a far front
    w = np.fft.rfft(rng.standard_normal(N)); t = np.arange(N) / N * 2 * np.pi
    wind = np.fft.irfft(w * lp(420, 1) * hp(120), N); rum = np.fft.irfft(w * lp(70) * hp(28), N)
    mix[:, c] += (wind / wind.std() * .012 * (1 + .5 * np.sin(3 * t + c)) + rum / rum.std() * .022 * (1 + .4 * np.sin(5 * t))).astype(np.float32)
mix = np.tanh(mix / np.percentile(abs(mix), 99.9) * 1.1) * .8
def write(x, name, q):
    s = aud.Sound.buffer(np.ascontiguousarray(x, np.float32), SR); s.write(f'{OUT}/{name}.ogg', SR, 2, aud.FORMAT_S16, aud.CONTAINER_OGG, aud.CODEC_VORBIS, q)
    y = load(f'{OUT}/{name}.ogg', 2); L = [20 * np.log10(np.sqrt((y[int(a * SR):int((a + 4) * SR)] ** 2).mean()) + 1e-9) for a in range(0, len(y) // SR - 3, 4)]
    print('OGG', name, 'in', len(x), 'out', len(y), 'seam jump', abs(y[-1] - y[0]).max().round(3), 'typical step', np.percentile(abs(np.diff(y[:, 0])), 99.9).round(3), 'peak', abs(y).max().round(2), 'rms dB/4s', [int(v) for v in L])
write(mix, 'battle', 128000)
for n in ('pursuit', 'menu'):
    m = load(f'{DL}/{n}.wav', 2); write(m / abs(m).max() * .85, 'music_' + n, 144000)
