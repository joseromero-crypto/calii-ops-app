"""Soft, semi-futuristic 'elevator' loop synthesized from scratch (no samples).
Usage: python3 jingle.py <seconds> out.wav"""
import sys, numpy as np, wave

SR = 44100
DUR = float(sys.argv[1]); OUT = sys.argv[2]
BPM = 96; BEAT = 60 / BPM; BAR = 4 * BEAT
N = int(SR * (DUR + 1))
rng = np.random.default_rng(7)
mix = np.zeros((N, 2))

def midi(n): return 440 * 2 ** ((n - 69) / 12)
def env_adsr(n, a, d, s, r, total):
    t = np.arange(n) / SR; e = np.ones(n) * s
    e[t < a] = t[t < a] / a
    m = (t >= a) & (t < a + d); e[m] = 1 - (1 - s) * (t[m] - a) / d
    rel = t > total - r; e[rel] *= np.clip((total - t[rel]) / r, 0, 1)
    return e
def add(sig, start, pan=0.0, gain=1.0):
    i = int(start * SR); j = min(N, i + len(sig))
    if i >= N: return
    l, r = np.cos((pan + 1) * np.pi / 4), np.sin((pan + 1) * np.pi / 4)
    mix[i:j, 0] += sig[: j - i] * l * gain; mix[i:j, 1] += sig[: j - i] * r * gain

# Cmaj9 – Am9 – Fmaj9 – G6/9 (2 bars each)
CHORDS = [[48, 55, 59, 62, 64], [45, 52, 55, 59, 60], [41, 48, 52, 55, 57], [43, 50, 52, 57, 59]]
ARP = [[60, 64, 67, 71, 74, 71, 67, 64], [57, 60, 64, 67, 71, 67, 64, 60], [53, 57, 60, 64, 67, 64, 60, 57], [55, 59, 62, 64, 69, 64, 62, 59]]

def pad(notes, dur):
    n = int(dur * SR); t = np.arange(n) / SR; s = np.zeros(n)
    for note in notes:
        for det in (-0.07, 0.0, 0.07):
            f = midi(note + 12) * 2 ** (det / 12)
            for h, a in ((1, 1), (2, 0.35), (3, 0.12), (4, 0.05)):
                s += a * np.sin(2 * np.pi * f * h * t + rng.uniform(0, 6.28))
    s *= env_adsr(n, 1.2, 0.5, 0.85, 1.4, dur) * (1 + 0.08 * np.sin(2 * np.pi * 0.25 * t))
    return s / (len(notes) * 3 * 1.5)

def epiano(note, dur=0.9):
    n = int(dur * SR); t = np.arange(n) / SR; f = midi(note + 12)
    s = np.sin(2 * np.pi * f * t + 0.6 * np.sin(2 * np.pi * f * 2 * t) * np.exp(-t * 6))
    s += 0.25 * np.sin(2 * np.pi * f * 4 * t) * np.exp(-t * 12)
    return s * np.exp(-t * 3.2) * np.minimum(1, t / 0.004)

def bass(note, dur):
    n = int(dur * SR); t = np.arange(n) / SR; f = midi(note - 12)
    return (np.sin(2 * np.pi * f * t) + 0.2 * np.sin(4 * np.pi * f * t)) * env_adsr(n, 0.01, 0.2, 0.7, 0.12, dur)

def kick():
    n = int(0.35 * SR); t = np.arange(n) / SR
    f = 50 + 90 * np.exp(-t * 30)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 9)

def hat():
    n = int(0.08 * SR); t = np.arange(n) / SR
    s = rng.standard_normal(n); s = np.diff(np.concatenate([[0], s]))  # crude high-pass
    return s * np.exp(-t * 60) * 0.5

def snap():
    n = int(0.18 * SR); t = np.arange(n) / SR
    return rng.standard_normal(n) * np.exp(-t * 28) * 0.35 + np.sin(2 * np.pi * 220 * t) * np.exp(-t * 30) * 0.2

def bell(note):
    n = int(2.5 * SR); t = np.arange(n) / SR; f = midi(note + 24)
    return (np.sin(2 * np.pi * f * t) + 0.4 * np.sin(2 * np.pi * f * 2.76 * t) * np.exp(-t * 2)) * np.exp(-t * 1.6) * 0.5

bars = int(DUR / BAR) + 2
for b in range(bars):
    ci = (b // 2) % 4; t0 = b * BAR
    if b % 2 == 0:
        add(pad(CHORDS[ci], 2 * BAR + 1.0), t0, gain=0.55)
        add(pad(CHORDS[ci][1:], 2 * BAR + 1.0), t0, pan=0.5, gain=0.18)
    for k, note in enumerate(ARP[ci]):
        if b < 1 and k < 4: continue
        p = 0.45 if k % 2 else -0.45
        add(epiano(note), t0 + k * BEAT / 2, pan=p, gain=0.17)
    if b >= 2:
        for k in (0, 2.5): add(bass(CHORDS[ci][0], BEAT * 1.4), t0 + k * BEAT, gain=0.32)
    if b >= 4:
        for k in (0, 2): add(kick(), t0 + k * BEAT, gain=0.45)
        for k in (1, 3): add(snap(), t0 + k * BEAT, pan=0.1, gain=0.5)
        for k in range(8): add(hat(), t0 + k * BEAT / 2 + 0.005, pan=0.3, gain=0.18 if k % 2 else 0.1)
    if b % 8 == 0: add(bell(CHORDS[ci][3]), t0, pan=-0.3, gain=0.22)

# ping-pong delay + soft room
d = int(BEAT * 0.75 * SR); out = mix.copy()
for k in range(1, 5):
    g = 0.32 ** k
    out[d * k:, k % 2] += mix[:-d * k, 0] * g * 0.5 + mix[:-d * k, 1] * g * 0.5
for dl, g in ((int(0.031 * SR), 0.18), (int(0.047 * SR), 0.14), (int(0.089 * SR), 0.1)):
    out[dl:] += out[:-dl][:, ::-1] * g
out = out[: int(DUR * SR)]
t = np.arange(len(out)) / SR
out *= np.minimum(1, t / 1.2)[:, None] * np.clip((DUR - t) / 3.5, 0, 1)[:, None]
out = np.tanh(out / np.max(np.abs(out)) * 1.2) * 0.72
pcm = (out * 32767).astype(np.int16)
with wave.open(OUT, 'wb') as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
print('ok', OUT, round(DUR, 1), 's')
