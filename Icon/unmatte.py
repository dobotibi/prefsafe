# Rebuilds a transparent PNG from two renders of the same artwork: one on white, one on black.
# usage: python3 unmatte.py on_white.bmp on_black.bmp out.png   (32-bit BMPs from sips)
import sys, zlib, struct

def read_bmp(p):
    d = open(p, 'rb').read()
    off = int.from_bytes(d[10:14], 'little')
    w = int.from_bytes(d[18:22], 'little', signed=True)
    h = int.from_bytes(d[22:26], 'little', signed=True)
    bp = int.from_bytes(d[28:30], 'little') // 8
    row = ((w * bp + 3) // 4) * 4
    rows = []
    for y in range(abs(h)):
        yy = (abs(h) - 1 - y) if h > 0 else y
        s = off + yy * row
        rows.append(d[s:s + w * bp])
    return w, abs(h), bp, rows

w, h, bp, white = read_bmp(sys.argv[1])
_, _, _, black = read_bmp(sys.argv[2])
raw = bytearray()
for y in range(h):
    raw.append(0)
    rw, rb = white[y], black[y]
    for x in range(w):
        i = x * bp
        bw, gw, r_w = rw[i], rw[i + 1], rw[i + 2]      # BMP is BGR(A)
        bb, gb, r_b = rb[i], rb[i + 1], rb[i + 2]
        a = 255 - max(r_w - r_b, gw - gb, bw - bb)
        a = max(0, min(255, a))
        if a == 0:
            raw += b'\0\0\0\0'
        else:
            raw += bytes((min(255, r_b * 255 // a), min(255, gb * 255 // a), min(255, bb * 255 // a), a))

def chunk(t, data):
    c = struct.pack('>I', len(data)) + t + data
    return c + struct.pack('>I', zlib.crc32(t + data) & 0xffffffff)

png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0)) \
    + chunk(b'IDAT', zlib.compress(bytes(raw), 9)) + chunk(b'IEND', b'')
open(sys.argv[3], 'wb').write(png)
