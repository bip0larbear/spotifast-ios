"""Makes the other app icons from the main one, by turning its green into
another colour. Only Python's own library. Run from the repo's folder:

    python tools/make-icons.py
"""
import colorsys, json, os, struct, zlib

ASSETS = "Sources/Assets.xcassets"
# name: (hue to turn green into, how much colour is left, brightness)
ICONS = {
    "Blue": (0.60, 0.95, 1.0),
    "Purple": (0.74, 0.75, 1.0),
    "Pink": (0.92, 0.80, 1.05),
    "Red": (0.995, 0.88, 1.0),
    "Orange": (0.075, 0.95, 1.08),
    "Gold": (0.13, 0.85, 1.05),
    "Silver": (0.60, 0.04, 1.0),
}
GREEN = 0.39


def read(path):
    data, at, body = open(path, "rb").read(), 8, b""
    while at < len(data):
        size, kind = struct.unpack(">I4s", data[at:at + 8])
        chunk = data[at + 8:at + 8 + size]
        if kind == b"IHDR":
            w, h, depth, colour, _, _, laced = struct.unpack(">IIBBBBB", chunk)
            assert (depth, colour, laced) == (8, 2, 0), "expects a plain RGB picture"
        elif kind == b"IDAT":
            body += chunk
        at += 12 + size
    raw, row, rows = zlib.decompress(body), bytearray(w * 3), []
    for y in range(h):
        start = y * (w * 3 + 1)
        how, line = raw[start], bytearray(raw[start + 1:start + 1 + w * 3])
        for x in range(w * 3):
            a = line[x - 3] if x >= 3 else 0
            b, c = row[x], row[x - 3] if x >= 3 else 0
            if how == 1: add = a
            elif how == 2: add = b
            elif how == 3: add = (a + b) // 2
            elif how == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                add = a if pa <= pb and pa <= pc else b if pb <= pc else c
            else: add = 0
            line[x] = (line[x] + add) & 255
        rows.append(line)
        row = line
    return w, h, rows


def write(path, w, rows):
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
    raw, before = bytearray(), bytearray(w * 3)
    for line in rows:
        raw.append(2)
        raw += bytes((a - b) & 255 for a, b in zip(line, before))
        before = line
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, len(rows), 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b""))


def smaller(w, rows, by):
    size = w // by
    out = []
    for y in range(size):
        line = bytearray()
        for x in range(size):
            for c in range(3):
                line.append(sum(rows[y * by + j][(x * by + i) * 3 + c] for j in range(by) for i in range(by)) // (by * by))
        out.append(line)
    return size, out


def folder(name, kind, image, info):
    path = f"{ASSETS}/{name}.{kind}"
    os.makedirs(path, exist_ok=True)
    with open(f"{path}/Contents.json", "w", newline="\n") as f:
        json.dump({"images": [{"filename": image, **info}], "info": {"author": "xcode", "version": 1}}, f, indent=2)
        f.write("\n")
    return f"{path}/{image}"


def main():
    w, h, rows = read(f"{ASSETS}/AppIcon.appiconset/icon-1024.png")
    preview = {"idiom": "universal"}
    write(folder("IconPreview-Green", "imageset", "preview.png", preview), *smaller(w, rows, 4))
    for name, (hue, colour, light) in ICONS.items():
        seen = {}

        def turn(r, g, b):
            h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
            # Near-black and white stay; the few in-between shades keep their distance.
            new = colorsys.hsv_to_rgb((hue + (h - GREEN if s > 0.05 else 0)) % 1, min(1, s * colour), min(1, v * light))
            return bytes(round(c * 255) for c in new)

        out = []
        for line in rows:
            fresh = bytearray()
            for x in range(0, w * 3, 3):
                key = bytes(line[x:x + 3])
                if key not in seen: seen[key] = turn(*key)
                fresh += seen[key]
            out.append(fresh)
        write(folder(f"AppIcon-{name}", "appiconset", "icon-1024.png", {"idiom": "universal", "platform": "ios", "size": "1024x1024"}), w, out)
        write(folder(f"IconPreview-{name}", "imageset", "preview.png", preview), *smaller(w, out, 4))


main()
