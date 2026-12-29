"""Crowd reactions and chimes. The crowd is synthesized; chimes use the same CC0 samples as the score.
Usage: python tools/gen_fx.py <dir with the sample .wav files>"""
import numpy as np

import gen_audio as A

SR, rng = A.SR, np.random.default_rng(21)


def clock(seconds):
    return np.arange(int(SR * seconds)) / SR


def place(out, sound, at, pan):
    i = int(at * SR)
    n = min(len(sound), len(out) - i)
    if n > 0:
        out[i:i + n] += sound[:n, None] * np.array([min(1.0, 1.0 - pan), min(1.0, 1.0 + pan)])


def voice(f0, seconds, formants, rise=0.1):
    """One shouting person: a glottal buzz shaped by two vowel formants."""
    t = clock(seconds)
    k = t / seconds
    pitch = f0 * (1.0 + rise * np.sin(np.pi * k) + 0.015 * np.sin(2 * np.pi * rng.uniform(4, 7) * t + rng.uniform(0, 6)))
    phase = 2 * np.pi * np.cumsum(pitch) / SR
    out = np.zeros(len(t))
    for h in range(1, 14):
        gain = sum(np.exp(-((h * f0 - f) / (f * 0.22)) ** 2) for f in formants) + 0.04
        out += np.sin(phase * h) * gain / h ** 0.35
    return out * np.sin(np.pi * np.clip(k, 0, 1) ** 0.6) ** 0.8


AH, OH, AY, OO = (800, 1200), (500, 900), (560, 1800), (350, 800)


def shouts(out, count, start, spread, length, vowels, vol, rise=0.1):
    for _ in range(count):
        v = voice(rng.uniform(170, 520), rng.uniform(*length), vowels[rng.integers(len(vowels))], rise * rng.uniform(0.4, 1.6))
        place(out, v / np.abs(v).max() * vol * rng.uniform(0.4, 1.0), start + rng.uniform(0, spread), rng.uniform(-0.9, 0.9))


def clap():
    n = int(SR * 0.03)
    return A.band(n, rng.uniform(700, 1300), rng.uniform(2500, 5000)) * np.exp(-np.arange(n) / SR * 220)


def claps(out, count, start, spread, vol):
    for _ in range(count):
        at = start + spread * rng.beta(1.6, 2.2)
        place(out, clap() * vol * rng.uniform(0.3, 1.0), at, rng.uniform(-1, 1))


def whistle(out, at, vol, pan):
    seconds = rng.uniform(0.35, 0.8)
    t = clock(seconds)
    k = t / seconds
    base = rng.uniform(1900, 2900)
    pitch = base * (1.0 + 0.25 * np.sin(np.pi * k * rng.choice([1, 2]))) + 40 * np.sin(2 * np.pi * 28 * t)
    place(out, np.sin(2 * np.pi * np.cumsum(pitch) / SR) * np.sin(np.pi * k) ** 0.4 * vol, at, pan)


def bed(out, lo, hi, vol, shape):
    n = len(out)
    for c in range(2):
        out[:, c] += A.band(n, lo, hi) * shape * vol


def swell(seconds, attack, power=1.3):
    t = clock(seconds)
    return np.minimum(1, t / attack) * np.clip(1 - t / seconds, 0, 1) ** power


def save(name, out, peak, wet=0.25):
    A.Song.save(type("Mix", (), {"mix": out, "loop": False})(), name, wet, peak)


def crowd():
    for i, vowels in enumerate(((AH, AY), (AY, OH), (AH, OH))):
        out = np.zeros((int(SR * 2.6), 2))
        bed(out, 400, 2600, 0.22, swell(2.6, 0.18))
        shouts(out, 45, 0.0, 0.7, (0.6, 1.7), vowels, 0.11, 0.16)
        claps(out, 180, 0.15, 2.0, 0.16)
        save("cheer_%d" % (i + 1), out, 0.8)
    for i in range(2):
        out = np.zeros((int(SR * 2.0), 2))
        claps(out, 520, 0.0, 1.7, 0.3)
        bed(out, 500, 2000, 0.05, swell(2.0, 0.2))
        save("applause_%d" % (i + 1), out, 0.6)
    for i in range(2):
        out = np.zeros((int(SR * 1.6), 2))
        for k in range(4 + i * 2):
            whistle(out, rng.uniform(0, 0.7), rng.uniform(0.12, 0.3), rng.uniform(-0.8, 0.8))
        claps(out, 150, 0.0, 1.3, 0.22)
        shouts(out, 12, 0.0, 0.3, (0.4, 0.9), (AY, AH), 0.07)
        save("whistle_%d" % (i + 1), out, 0.6)
    for i, vowel in enumerate((OO, OH)):
        out = np.zeros((int(SR * 1.6), 2))
        shouts(out, 40, 0.0, 0.12, (0.8, 1.2), (vowel,), 0.1, 0.35 if i == 0 else -0.2)
        bed(out, 300, 1500, 0.12, swell(1.6, 0.25, 2.0))
        save("gasp_%d" % (i + 1), out, 0.65, 0.3)
    out = np.zeros((int(SR * 4.2), 2))
    beat = 0.46
    for bar in range(2):
        for k, (at, length, vowel) in enumerate(((0, 0.7, OH), (1, 0.7, OH), (2, 0.35, AY), (2.5, 0.35, AY), (3, 0.8, OH))):
            start = (bar * 4 + at) * beat
            for _ in range(22):
                v = voice(220 * [1.0, 1.0, 1.335, 1.335, 1.19][k] * rng.choice([1, 2]) * rng.uniform(0.985, 1.015), length * beat * 1.3, vowel, 0.02)
                place(out, v / np.abs(v).max() * 0.08, start + rng.uniform(0, 0.05), rng.uniform(-0.8, 0.8))
            claps(out, 40, start, 0.04, 0.22)
    save("chant", out, 0.6, 0.3)
    out = np.zeros((int(SR * 6.5), 2))
    bed(out, 350, 2800, 0.3, swell(6.5, 0.35, 0.8))
    for k in range(3):
        shouts(out, 40, k * 1.3, 1.0, (0.9, 2.2), (AH, AY, OH), 0.1, 0.2)
    claps(out, 900, 0.3, 5.4, 0.16)
    for k in range(10):
        whistle(out, rng.uniform(0.2, 4.5), rng.uniform(0.08, 0.18), rng.uniform(-0.9, 0.9))
    save("roar", out, 0.92)


def chimes():
    s = A.Song(2.2, False)
    for k, n in enumerate(["G5", "B5", "D6", "G6"]):
        s.add(A.play("glock", n, 0.3, 0.45, release=1.2), k * 0.09, 0.2)
        s.add(A.play("harp", n, 0.5, 0.3, release=0.9), k * 0.09, -0.2)
    s.add(A.play("horn", "G3", 1.0, 0.2, 0.08, 0.6), 0.25)
    s.save("achievement", 0.35, 0.7)
    s = A.Song(3.0, False)
    for k, n in enumerate(["D4", "A4", "D5", "F#5", "A5", "D6"]):
        s.add(A.play("harp", n, 0.6, 0.4, release=1.4), k * 0.11, -0.3 + k * 0.12)
    for k, n in enumerate(["A5", "D6", "F#6"]):
        s.add(A.play("glock", n, 0.4, 0.3, release=1.6), 0.7 + k * 0.16, 0.25)
    for n, pan in (("D3", -0.3), ("A3", 0.0), ("F#3", 0.3)):
        s.add(A.play("horn", n, 1.4, 0.22, 0.45, 0.8), 0.35, pan)
    A.pad(s, "D", 0.5, 1.6, 0.09)
    s.save("chime", 0.45, 0.75)


crowd()
chimes()
