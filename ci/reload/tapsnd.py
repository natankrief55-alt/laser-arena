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
cl = load(O + 'clipload1.wav'); hg = load(O + 'reload.wav')
tick = pitch(cut(cl, 80, 125, fade=25), 1.25)
save('ui_tap', mix((tick, 0, .8), (pitch(cut(hg, 110, 135, fade=20), 1.4), 6, .35), (thump(210, 45), 0, .45)), .7)
