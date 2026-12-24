# Cuts the reload recordings (CC0, OpenGameArt) into single, tightly timed sounds.
import sys, wave, numpy as np, aud
W = sys.argv[-2]; OUT = sys.argv[-1]; SR = 44100
def load(p): return np.asarray(aud.Sound(p).rechannel(1).resample(SR).data(), dtype=np.float32).reshape(-1).copy()
O = W + '/oga/dl/'; S = W + '/oga/x-shot/ShotgunSounds/'
def cut(x, a, b, pre=4, fade=45):
    i, j = max(0, int((a - pre) * SR / 1000)), min(len(x), int((b + fade) * SR / 1000))
    y = x[i:j].copy(); n = min(len(y), int(fade * SR / 1000)); y[-n:] *= np.linspace(1, 0, n) ** 1.5
    m = int(.002 * SR); y[:m] *= np.linspace(0, 1, m); return y / (abs(y).max() + 1e-9)
def mix(*parts):  # (sound, start ms, gain)
    n = max(int(s * SR / 1000) + len(x) for x, s, g in parts); y = np.zeros(n + int(.16 * SR), np.float32)
    for x, s, g in parts: i = int(s * SR / 1000); y[i:i + len(x)] += x * g
    return y
def pitch(x, k): t = np.arange(0, len(x) - 1, k); return np.interp(t, np.arange(len(x)), x).astype(np.float32)
def thump(hz, ms, g=1.0):  # the weight of the gun behind the click
    t = np.arange(int(ms * SR / 1000)) / SR; return (np.sin(2 * np.pi * hz * t * (1 - t * 1.2)) * np.exp(-t * 38) * g).astype(np.float32)
def room(x, g=.10):  # a hint of space so it doesn't sound dry and close-miked
    rng = np.random.default_rng(3); n = int(.14 * SR); ir = rng.standard_normal(n) * np.exp(-np.arange(n) / SR * 42); ir = np.convolve(ir, np.ones(5) / 5, 'same'); ir[:int(.006 * SR)] = 0; ir /= np.sqrt((ir ** 2).sum())
    N = len(x) + n; return x + np.fft.irfft(np.fft.rfft(x, N) * np.fft.rfft(ir, N), N)[:len(x)].astype(np.float32) * g
def save(name, y, peak=.89):
    y = room(y); y = np.tanh(1.5 * y / abs(y).max()); y = y / abs(y).max() * peak
    e = np.flatnonzero(abs(y) > .004)[-1]; y = y[:e + 1]; n = min(len(y), int(.02 * SR)); y[-n:] *= np.linspace(1, 0, n)
    with wave.open(f'{OUT}/{name}.wav', 'wb') as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((y * 32767).astype('<i2').tobytes())
    print('WAV', name, f'{len(y) / SR * 1000:.0f}ms', 'first peak at', f'{np.argmax(abs(y) > .5 * abs(y).max()) / SR * 1000:.0f}ms')
hg, ar, g1, sc = load(O + 'reload.wav'), load(O + 'assaultriflereload1_0.wav'), load(O + 'gunreload1.wav'), load(O + 'shotguncock_0.wav')
cl = load(O + 'clipload1.wav'); eq = load(O + 'equipment_clicks3.wav'); sh = load(S + 'Subsequent Shells.mp3'); rk = load(S + 'Rack.mp3')
rel = cut(ar, 270, 310)
save('pistol_out', mix((cut(hg, 110, 125), 0, .55), (pitch(cut(hg, 600, 640), 1.0), 28, .6), (thump(120, 60), 28, .2)), .7)
save('pistol_in', mix((cut(hg, 600, 740), 0, 1.0), (thump(105, 90), 52, .5)))
save('pistol_rack', cut(hg, 1050, 1300, fade=80))
save('rifle_out', mix((rel, 0, .8), (pitch(cut(cl, 80, 170), .85), 45, .5), (thump(95, 70), 45, .25)), .75)
save('rifle_in', mix((cut(ar, 1040, 1150), 0, 1.0), (pitch(cut(cl, 80, 170), .8), 10, .35), (thump(82, 110), 6, .6)))
save('rifle_bolt', mix((cut(ar, 1200, 1410, fade=90), 0, 1.0), (thump(90, 90), 0, .4)))
save('sniper_out', mix((pitch(rel, .85), 0, .8), (pitch(cut(cl, 80, 170), .72), 55, .55), (thump(85, 80), 55, .3)), .75)
save('sniper_in', mix((pitch(cut(ar, 1040, 1150), .85), 0, 1.0), (thump(75, 120), 6, .65)))
save('bolt_open', mix((cut(eq, 880, 980), 0, .8), (cut(eq, 1480, 1650), 95, 1.0)))
save('bolt_close', mix((cut(eq, 2180, 2330), 0, 1.0), (cut(eq, 2800, 2940), 100, 1.0), (thump(90, 90), 100, .35)))
save('shell_in', cut(sh, 680, 1220, fade=70))
save('shotgun_pump', cut(rk, 630, 1030, fade=90))
