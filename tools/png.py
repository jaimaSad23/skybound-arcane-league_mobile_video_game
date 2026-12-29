"""Minimal 8/16-bit RGBA PNG read and RGB(A) write on numpy, shared by the art tools."""
import struct
import zlib

import numpy as np


def read(path):
    d = open(path, "rb").read()
    i, idat = 8, b""
    while i < len(d):
        n = struct.unpack(">I", d[i:i + 4])[0]
        tag, body = d[i + 4:i + 8], d[i + 8:i + 8 + n]
        i += 12 + n
        if tag == b"IHDR":
            w, h, depth, kind = struct.unpack(">IIBB", body[:10])
        if tag == b"IDAT":
            idat += body
    ch = {2: 3, 6: 4}[kind]
    bpp = ch * depth // 8
    stride = w * bpp
    raw = zlib.decompress(idat)
    out = np.zeros((h, stride), np.uint8)
    prev = np.zeros(stride, np.int32)
    k = 0
    for y in range(h):
        f = raw[k]
        line = np.frombuffer(raw[k + 1:k + 1 + stride], np.uint8).astype(np.int32).copy()
        k += 1 + stride
        if f == 2:
            line = (line + prev) & 255
        elif f:
            for x in range(stride):
                a = line[x - bpp] if x >= bpp else 0
                b = prev[x]
                c = prev[x - bpp] if x >= bpp else 0
                if f == 1:
                    p = a
                elif f == 3:
                    p = (a + b) // 2
                else:
                    q = a + b - c
                    pa, pb, pc = abs(q - a), abs(q - b), abs(q - c)
                    p = a if pa <= pb and pa <= pc else b if pb <= pc else c
                line[x] = (line[x] + p) & 255
        out[y] = line
        prev = line
    return out.reshape(h, w, ch, depth // 8)[:, :, :, 0]


def write(path, a):
    a = np.clip(a, 0, 255).astype(np.uint8)
    h, w, ch = a.shape
    raw = b"".join(b"\0" + a[y].tobytes() for y in range(h))

    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))

    head = struct.pack(">IIBBBBB", w, h, 8, 6 if ch == 4 else 2, 0, 0, 0)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))
