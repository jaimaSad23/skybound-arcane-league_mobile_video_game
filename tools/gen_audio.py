"""Original score played on CC0 VSCO 2 CE orchestral samples, plus synthesized ambience.
Usage: python tools/gen_audio.py <dir with the sample .wav files>"""
import glob
import os
import re
import struct
import sys
import wave

import numpy as np

SRC = sys.argv[1]
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "audio")
os.makedirs(OUT, exist_ok=True)
SR = 32000
rng = np.random.default_rng(8)
NAMES = {"C": 0, "C#": 1, "D": 2, "Eb": 3, "E": 4, "F": 5, "F#": 6, "G": 7, "G#": 8, "A": 9, "Bb": 10, "B": 11, "A#": 10, "Bb": 10, "D#": 3}


def freq(note):
    m = re.match(r"([A-G][#b]?)(\d)", note)
    return 440.0 * 2 ** ((NAMES[m[1]] + 12 * int(m[2]) - 57) / 12)


def load(path):
    d = open(path, "rb").read()
    i, fmt, data = 12, None, None
    while i + 8 <= len(d):
        tag, n = d[i:i + 4], struct.unpack("<I", d[i + 4:i + 8])[0]
        if tag == b"fmt ":
            fmt = struct.unpack("<HHIIHH", d[i + 8:i + 24])
        elif tag == b"data":
            data = d[i + 8:i + 8 + n]
        i += 8 + n + (n & 1)
    ch, sr, bits = fmt[1], fmt[2], fmt[5]
    step = bits // 8
    raw = np.frombuffer(data[:len(data) // (step * ch) * step * ch], np.uint8).reshape(-1, ch, step)
    val = sum(raw[..., k].astype(np.int64) << (8 * k) for k in range(step))
    val = np.where(val >= 1 << (bits - 1), val - (1 << bits), val) / float(1 << (bits - 1))
    mono = val.mean(axis=1)
    mono = np.interp(np.arange(0, len(mono), sr / SR), np.arange(len(mono)), mono)
    start = np.argmax(np.abs(mono) > np.abs(mono).max() * 0.04)
    mono = mono[start:start + SR * 7]
    return mono / np.abs(mono).max()


def measured(sample, named):
    """Sample libraries disagree about octave numbering, so pick the octave the audio actually has."""
    seg = sample[int(SR * 0.15):int(SR * 0.15) + 8192]
    seg = seg - seg.mean()
    ac = np.fft.irfft(np.abs(np.fft.rfft(seg, 16384)) ** 2)
    scores = {}
    for mult in (0.5, 1.0, 2.0, 4.0):
        lag = SR / (named * mult)
        if 4 < lag < 4000:
            lo, hi = int(lag * 0.97), int(np.ceil(lag * 1.03)) + 1
            scores[mult] = ac[lo:hi].max() / ac[0]
    best = max(scores.values())
    return named * max(m for m, s in scores.items() if s > best * 0.85)


BANK = {}
for key, pattern in (("harp", "KSHarp_*"), ("cello", "susvib_*"), ("violin", "VlnEns_*"), ("flute", "LDFlute_*"),
                     ("glock", "glock_*"), ("horn", "MOHorn_*")):
    BANK[key] = []
    for f in glob.glob(os.path.join(SRC, pattern + ".wav")):
        note = re.search(r"_([A-G]#?\d)[_.]", os.path.basename(f))[1]
        s = load(f)
        BANK[key].append((measured(s, freq(note)), s))
TIMP = load(glob.glob(os.path.join(SRC, "Timpani*.wav"))[0])
SNARE = load(glob.glob(os.path.join(SRC, "Snare*.wav"))[0])
DRUM = load(glob.glob(os.path.join(SRC, "BDrum*.wav"))[0])


def play(inst, note, dur, vol, attack=0.005, release=0.25):
    f = freq(note)
    base, s = min(BANK[inst], key=lambda b: abs(np.log2(f / b[0])))
    idx = np.arange(0, len(s) - 1, f / base)
    out = np.interp(idx, np.arange(len(s)), s)
    n = int((dur + release) * SR)
    if len(out) < n:  # crossfade-loop sustained samples that are too short
        fade = SR // 3
        body = out[len(out) // 3:]
        while len(out) < n:
            ramp = np.linspace(0, 1, fade)
            out = np.concatenate([out[:-fade], out[-fade:] * (1 - ramp) + body[:fade] * ramp, body[fade:]])
    out = out[:n].copy()
    a, r = max(int(attack * SR), 1), int(release * SR)
    out[:a] *= np.linspace(0, 1, a)
    out[-r:] *= np.linspace(1, 0, r) ** 1.5
    return out * vol


class Song:
    def __init__(self, seconds, loop):
        self.mix = np.zeros((int(seconds * SR), 2))
        self.loop = loop

    def add(self, sound, at, pan=0.0):
        i = int(at * SR)
        lr = np.array([min(1, 1 - pan), min(1, 1 + pan)])
        n = len(self.mix)
        for k in range(0, len(sound)):
            pass
        idx = np.arange(i, i + len(sound))
        if self.loop:
            np.add.at(self.mix, idx % n, sound[:, None] * lr)
        else:
            keep = idx < n
            self.mix[idx[keep]] += sound[keep, None] * lr

    def save(self, name, wet=0.3, peak=0.8):
        n = len(self.mix)
        size = n if self.loop else n + SR * 3
        t = np.arange(int(SR * 2.4)) / SR
        out = np.zeros((n, 2))
        for c in range(2):
            ir = rng.standard_normal(len(t)) * np.exp(-t * 2.6)
            ir = np.convolve(ir, np.ones(6) / 6, "same")
            ir /= np.sqrt((ir ** 2).sum())
            tail = np.fft.irfft(np.fft.rfft(self.mix[:, c], size) * np.fft.rfft(ir, size), size)
            out[:, c] = self.mix[:, c] + tail[:n] * wet
        out *= peak / np.abs(out).max()
        with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
            w.setnchannels(2)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes((out * 32767).astype("<i2").tobytes())
        print(name, round(n / SR, 1), "s")


CHORDS = {"Dm": ("D2", ["D3", "F3", "A3"]), "C": ("C2", ["C3", "E3", "G3"]), "G": ("G1", ["G2", "B2", "D3"]),
          "F": ("F2", ["F3", "A3", "C4"]), "Am": ("A1", ["A2", "C3", "E3"]), "Bb": ("Bb1", ["Bb2", "D3", "F3"]),
          "D": ("D2", ["D3", "F#3", "A3"]), "A": ("A1", ["A2", "C#3", "E3"]), "Gm": ("G1", ["G2", "Bb2", "D3"])}


def up(note, octaves=1):
    return note[:-1] + str(int(note[-1]) + octaves)


def melody(song, inst, bars, bar_len, unit, vol, offset=0, pan=0.0, **kw):
    for b, line in enumerate(bars):
        t = (b + offset) * bar_len
        for note, length in line:
            if note != "-":
                song.add(play(inst, note, length * unit, vol, **kw), t, pan)
            t += length * unit


CHORDS.update({"Em": ("E2", ["E3", "G3", "B3"]), "Bm": ("B1", ["B2", "D3", "F#3"])})

# The league theme (original), in beats, four to a bar.
THEME = [
    [("A4", 1), ("D5", 1.5), ("E5", .5), ("F#5", 1)], [("A5", 2), ("F#5", 1), ("E5", 1)],
    [("G5", 1.5), ("F#5", .5), ("E5", 1), ("B4", 1)], [("E5", 3), ("A4", 1)],
    [("A4", 1), ("D5", 1.5), ("E5", .5), ("F#5", 1)], [("B5", 2), ("A5", 1), ("F#5", 1)],
    [("G5", 1), ("E5", 1), ("F#5", .5), ("E5", .5), ("C#5", 1)], [("D5", 4)],
]
HARMONY = ["D", "D", "Em", "A", "D", "Bm", "Em", "D"]


def down(note, n=1):
    return up(note, -n)


def pad(s, name, t, dur, vol):
    tri = CHORDS[name][1]
    for k, n in enumerate(tri):
        s.add(play("violin", up(n), dur, vol, 0.35, 0.5), t, 0.4 - 0.35 * k)


def harp_bar(s, name, t, beat, vol):
    tri = CHORDS[name][1]
    for k, n in enumerate([tri[0], tri[1], tri[2], up(tri[0]), up(tri[1]), up(tri[0]), tri[2], tri[1]]):
        s.add(play("harp", up(n), beat, vol, release=0.9), t + k * beat / 2, -0.35)


def menu():
    """Gentle, nostalgic: bells, then flute, then horns and strings."""
    beat = 60 / 84
    bar = beat * 4
    s = Song(bar * 24, True)
    for i in range(24):
        name = HARMONY[i % 8]
        t = i * bar
        harp_bar(s, name, t, beat, 0.2 if i < 16 else 0.26)
        s.add(play("cello", CHORDS[name][0], bar * 0.95, 0.24 if i < 16 else 0.34, 0.5, 0.8), t, -0.1)
        if i >= 8:
            pad(s, name, t, bar * 0.95, 0.07 if i < 16 else 0.11)
        if i >= 16:
            s.add(play("horn", CHORDS[name][1][0], bar * 0.9, 0.12, 0.25, 0.6), t, -0.3)
        if i % 8 == 0 and i:
            s.add(TIMP * 0.25, t)
    melody(s, "glock", THEME, bar, beat, 0.17, offset=0, pan=0.2, release=1.4)
    melody(s, "flute", THEME, bar, beat, 0.27, offset=8, pan=0.1, attack=0.06, release=0.3)
    low = [[(down(n), d) for n, d in line] for line in THEME]
    melody(s, "horn", low, bar, beat, 0.34, offset=16, pan=-0.15, attack=0.08, release=0.35)
    melody(s, "violin", THEME, bar, beat, 0.2, offset=16, pan=0.2, attack=0.12, release=0.3)
    melody(s, "glock", THEME, bar, beat, 0.08, offset=16, pan=0.3, release=1.0)
    s.save("menu", 0.42, 0.72)


def match():
    """The theme at a gallop: horns lead, cellos drive, snare and timpani."""
    beat = 60 / 126
    bar = beat * 4
    s = Song(bar * 16, True)
    for i in range(16):
        name = HARMONY[i % 8]
        root, tri = CHORDS[name]
        t = i * bar
        for k in range(8):
            n = up(root) if k % 4 != 3 else tri[2]
            s.add(play("cello", n, beat * 0.3, 0.33 if k % 4 == 0 else 0.2, 0.01, 0.1), t + k * beat / 2, -0.25)
        pad(s, name, t, bar * 0.92, 0.065)
        s.add(TIMP * 0.38, t)
        s.add(DRUM * 0.22, t + beat * 2)
        for k in (1, 3):
            s.add(SNARE * 0.12, t + beat * k, 0.2)
            s.add(SNARE * 0.05, t + beat * (k + 0.5), 0.2)
        if i % 4 == 3:
            for k in range(8):
                s.add(SNARE * (0.04 + 0.018 * k), t + beat * (3 + k * 0.125), 0.2)
        if i >= 8:
            harp_bar(s, name, t, beat, 0.13)
    low = [[(down(n), d) for n, d in line] for line in THEME]
    melody(s, "horn", low, bar, beat, 0.4, offset=0, pan=-0.1, attack=0.03, release=0.15)
    melody(s, "violin", THEME, bar, beat, 0.24, offset=8, pan=0.2, attack=0.04, release=0.18)
    melody(s, "flute", THEME, bar, beat, 0.2, offset=8, pan=0.3, attack=0.04, release=0.18)
    melody(s, "horn", low, bar, beat, 0.22, offset=8, pan=-0.3, attack=0.03, release=0.15)
    s.save("match", 0.27, 0.74)


def snitch():
    """Pursuit: the theme's opening leap in D minor over restless strings."""
    beat = 60 / 160
    bar = beat * 4
    prog = ["Dm", "Dm", "Bb", "A", "Dm", "F", "Gm", "A"]
    s = Song(bar * 8, True)
    cells = [[("A4", .5), ("D5", .5), ("E5", .5), ("F5", .5)], [("A5", 1), ("-", 1)]]
    lead = [cells[0] + [("A5", 1), ("-", 1)], [("F5", .5), ("E5", .5), ("D5", .5), ("E5", .5), ("F5", 2)],
            [("A#4", .5), ("D5", .5), ("F5", .5), ("G5", .5), ("A#5", 1), ("-", 1)], [("A5", 1.5), ("G5", .5), ("E5", 1), ("C#5", 1)]]
    for i in range(8):
        root, tri = CHORDS[prog[i]]
        t = i * bar
        for k in range(8):
            s.add(play("cello", up(root) if k % 2 == 0 else tri[2], beat * 0.25, 0.3, 0.008, 0.08), t + k * beat / 2, -0.3)
        for k in range(16):
            s.add(play("violin", up(tri[[0, 1, 2, 1][k % 4]]), beat * 0.2, 0.09, 0.008, 0.06), t + k * beat / 4, 0.35)
        s.add(TIMP * 0.4, t)
        s.add(TIMP * 0.2, t + beat * 2.5)
        if i % 4 == 3:
            for k in range(12):
                s.add(SNARE * (0.04 + 0.014 * k), t + beat * (2.5 + k * 0.125), 0.2)
    melody(s, "flute", lead, bar, beat, 0.3, offset=0, pan=0.2, attack=0.02, release=0.1)
    melody(s, "glock", lead, bar, beat, 0.12, offset=0, pan=0.3, release=0.5)
    melody(s, "horn", [[(down(n), d) if n != "-" else (n, d) for n, d in line] for line in lead], bar, beat, 0.34, offset=4, pan=-0.15, attack=0.03, release=0.12)
    s.save("snitch", 0.22, 0.74)


def cue(name, beat, lines, chords, total, lead_vol, drums=True, wet=0.4):
    """One-shot: theme bars on horns, flute and bells over held chords."""
    bar = beat * 4
    s = Song(total, False)
    for i, ch in enumerate(chords):
        t = i * bar
        root, tri = CHORDS[ch]
        s.add(play("cello", up(root), bar, 0.34, 0.08, 0.7), t)
        pad(s, ch, t, bar, 0.1)
        for k, n in enumerate(tri + [up(tri[0]), up(tri[1])]):
            s.add(play("harp", up(n), 0.8, 0.2, release=1.0), t + k * 0.05, -0.3)
        if drums:
            s.add(TIMP * 0.45, t)
    low = [[(down(n), d) for n, d in line] for line in lines]
    melody(s, "horn", low, bar, beat, lead_vol, attack=0.05, release=0.4)
    if drums:
        melody(s, "flute", lines, bar, beat, lead_vol * 0.6, pan=0.2, attack=0.04, release=0.3)
        melody(s, "glock", lines, bar, beat, lead_vol * 0.3, pan=-0.2, release=1.2)
        for k in range(10):
            s.add(SNARE * (0.02 + 0.012 * k), k * 0.05)
    s.save(name, wet, 0.8)


def effects():
    def one(name, parts, total, peak, wet=0.12):
        s = Song(total, False)
        for sound, at, pan in parts:
            s.add(sound, at, pan)
        s.save(name, wet, peak)

    def thud(f0, f1, dur, click):
        n = int(SR * dur)
        t = np.arange(n) / SR
        body = np.sin(2 * np.pi * np.cumsum(f1 + (f0 - f1) * np.exp(-t * 40)) / SR) * np.exp(-t * 22)
        return body + band(n, 300, 3500) * np.exp(-t * 90) * click

    one("catch", [(thud(220, 90, 0.25, 0.9), 0, 0)], 0.35, 0.6)
    one("shoot", [(thud(160, 70, 0.2, 0.6), 0, 0), (band(int(SR * .4), 250, 2200) * np.sin(np.linspace(0, np.pi, int(SR * .4))) ** 2 * 0.7, 0.02, 0)], 0.5, 0.65)
    one("pass", [(thud(180, 90, 0.15, 0.5), 0, 0), (band(int(SR * .25), 400, 2600) * np.sin(np.linspace(0, np.pi, int(SR * .25))) ** 2 * 0.5, 0.02, 0)], 0.35, 0.5)
    one("hit", [(thud(130, 45, 0.45, 1.0), 0, 0), (DRUM * 0.5, 0, 0)], 0.8, 0.85)
    one("bump", [(thud(150, 80, 0.2, 0.7), 0, 0)], 0.3, 0.45)
    one("click", [(thud(900, 500, 0.06, 0.4), 0, 0)], 0.1, 0.3, 0.0)
    one("goal", [(play("glock", n, 0.4, 0.5, release=1.4), k * 0.07, 0) for k, n in enumerate(["D5", "F#5", "A5", "D6"])]
        + [(play("horn", n, 0.9, 0.35, 0.05, 0.5), 0.1, 0) for n in ["D3", "F#3", "A3"]] + [(TIMP * 0.6, 0.05, 0)], 2.2, 0.8, 0.3)
    one("wisp", [(play("glock", n, 0.2, 0.35, release=1.0), k * 0.06, (k % 3 - 1) * 0.5) for k, n in enumerate(["A5", "D6", "E6", "F#6", "A6", "F#6", "A6"])], 1.8, 0.6, 0.45)
    one("count", [(play("harp", "D4", 0.3, 0.8, release=0.5), 0, 0)], 0.8, 0.5, 0.2)


def write_noise(name, sig, peak):
    s = Song(len(sig) / SR, False)
    s.mix = sig
    s.save(name, 0.15, peak)


def band(n, lo, hi):
    spec = np.fft.rfft(rng.standard_normal(n))
    f = np.fft.rfftfreq(n, 1 / SR)
    spec *= 1 / (1 + (lo / np.maximum(f, 1)) ** 4) / (1 + (f / hi) ** 4)
    out = np.fft.irfft(spec, n)
    return out / np.abs(out).max()


def ambience():
    n = SR * 10
    t = np.arange(n) / SR
    wind = np.stack([band(n, 90, 500) * (0.7 + 0.3 * np.sin(2 * np.pi * t * k / 10 + p)) for k, p in ((1, 0), (2, 2))], 1)
    write_noise("wind", wind, 0.5)

    def voices(n, count, loud):
        out = np.zeros((n, 2))
        t = np.arange(n) / SR
        for _ in range(count):
            lo = rng.uniform(220, 700)
            v = band(n, lo, lo * rng.uniform(1.4, 2.2))
            env = np.clip(np.sin(2 * np.pi * t * rng.integers(1, 7) / (n / SR) + rng.uniform(0, 6)), 0, 1) ** 2
            out += (v * (env + loud))[:, None] * np.array([rng.uniform(0.2, 1), rng.uniform(0.2, 1)])
        return out

    write_noise("crowd", voices(SR * 10, 40, 0.25), 0.5)
    cheer = voices(SR * 3, 50, 0.6)
    env = np.minimum(1, np.arange(SR * 3) / (SR * 0.25)) * np.linspace(1, 0, SR * 3) ** 1.2
    write_noise("cheer", cheer * env[:, None], 0.85)
    m = int(SR * 0.9)
    k = np.arange(m) / m
    whoosh = band(m, 150, 1400) * np.sin(np.pi * k) ** 2
    write_noise("whoosh", np.stack([whoosh * (1 - k * 0.6), whoosh * (0.4 + k * 0.6)], 1), 0.7)


def main():
    menu()
    match()
    snitch()
    cue("opening", 60 / 126, THEME[:2], ["D", "D"], 6.0, 0.45)
    cue("victory", 60 / 100, THEME[4:8], ["D", "Bm", "Em", "D"], 12.0, 0.45)
    cue("defeat", 60 / 66, [[("A4", 1), ("D5", 1.5), ("E5", .5), ("F5", 1)], [("E5", 2), ("C#5", 2)], [("D5", 4)]], ["Dm", "A", "Dm"], 13.0, 0.4, drums=False, wet=0.55)
    effects()
    ambience()


if __name__ == "__main__":
    main()
