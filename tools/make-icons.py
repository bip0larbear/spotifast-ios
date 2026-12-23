"""Makes the other app icons: the main one in other colors, and the drawings
in icon_art.py, which Edge or Chrome turns into pictures. Otherwise only
Python's own library. Run from the repo's folder:

    python tools/make-icons.py            all of them
    python tools/make-icons.py Halloween  just some
"""
import colorsys, json, os, pathlib, shutil, struct, subprocess, sys, tempfile, zlib

from icon_art import ART, page

ASSETS = "Sources/Assets.xcassets"
# name: (hue to turn green into, how much colour is left, brightness)
ICONS = {
    "Blue": (0.60, 0.95, 1.0),
    "Purple": (0.74, 0.75, 1.0),
    "Pink": (0.92, 0.80, 1.05),
    "Red": (0.995, 0.88, 1.0),
    "Orange": (0.075, 0.95, 1.08),
    "Gold": (0.13, 0.85, 1.05),
    "Silver": (0.60, 0.05, 1.3),
}
GREEN = 0.39


def read(path):
    data, at, body = open(path, "rb").read(), 8, b""
    while at < len(data):
        size, kind = struct.unpack(">I4s", data[at:at + 8])
        chunk = data[at + 8:at + 8 + size]
        if kind == b"IHDR":
            w, h, depth, colour, _, _, laced = struct.unpack(">IIBBBBB", chunk)
            assert depth == 8 and colour in (2, 6) and laced == 0, "expects a plain RGB or RGBA picture"
            n = 3 if colour == 2 else 4
        elif kind == b"IDAT":
            body += chunk
        at += 12 + size
    raw, row, rows = zlib.decompress(body), bytearray(w * n), []
    for y in range(h):
        start = y * (w * n + 1)
        how, line = raw[start], bytearray(raw[start + 1:start + 1 + w * n])
        for x in range(w * n):
            a = line[x - n] if x >= n else 0
            b, c = row[x], row[x - n] if x >= n else 0
            if how == 1: add = a
            elif how == 2: add = b
            elif how == 3: add = (a + b) // 2
            elif how == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                add = a if pa <= pb and pa <= pc else b if pb <= pc else c
            else: add = 0
            line[x] = (line[x] + add) & 255
        # Icons can't be see-through: the picture covers it all, so drop that part.
        rows.append(line if n == 3 else bytearray(v for i, v in enumerate(line) if i % 4 != 3))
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


def browser():
    found = [shutil.which(n) for n in ("msedge", "google-chrome", "chromium", "chrome")]
    found += [r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe", r"C:\Program Files\Google\Chrome\Application\chrome.exe",
              "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"]
    return next(f for f in found if f and os.path.exists(f))


def drawn(name):
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder:
        source, out = pathlib.Path(folder, "icon.html"), pathlib.Path(folder, "icon.png")
        source.write_text(page(name), encoding="utf-8")
        # Taller than needed: some versions count their own bars in.
        subprocess.run([browser(), "--headless", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1", f"--user-data-dir={folder}/profile",
                        "--window-size=1024,1200", f"--screenshot={out}", source.as_uri()], check=True, capture_output=True, timeout=60)
        w, h, rows = read(out)
    assert w == 1024 and h >= 1024, (w, h)
    return w, rows[:1024]


def save(name, w, rows):
    write(folder(f"AppIcon-{name}", "appiconset", "icon-1024.png", {"idiom": "universal", "platform": "ios", "size": "1024x1024"}), w, rows)
    write(folder(f"IconPreview-{name}", "imageset", "preview.png", {"idiom": "universal"}), *smaller(w, rows, 4))


def main():
    wanted = sys.argv[1:]
    for name in ART:
        if not wanted or name in wanted: save(name, *drawn(name))
    w, h, rows = read(f"{ASSETS}/AppIcon.appiconset/icon-1024.png")
    write(folder("IconPreview-Green", "imageset", "preview.png", {"idiom": "universal"}), *smaller(w, rows, 4))
    for name, (hue, colour, light) in ICONS.items():
        if wanted and name not in wanted: continue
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
        save(name, w, out)


if __name__ == "__main__":
    main()
