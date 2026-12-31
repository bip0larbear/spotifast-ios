"""The drawings of the other app icons, as SVG on a 1024 x 1024 canvas.

Every one is the app's own mark, the round button with the soft triangle, at
the size and place it has in the main icon (the Christmas ornament is a touch
smaller). Only what it is made of changes. All original: none copies a company's logo, and none may.
"""
import math

# Measured from the main icon.
OUTER, INNER = 407, 361


def mark(fill, extra=""):
    return f'<polygon points="414,377 414,647 658,512" fill="{fill}" stroke="{fill}" stroke-width="64" stroke-linejoin="round" {extra}/>'


def grad(name, *stops, way="0 0 0 1", kind="linear"):
    at = "".join(f'<stop offset="{o}" stop-color="{c}" stop-opacity="{a}"/>' for o, c, a in [(s + (1,))[:3] for s in stops])
    if kind == "radial":
        cx, cy, r = way.split()
        return f'<radialGradient id="{name}" cx="{cx}" cy="{cy}" r="{r}">{at}</radialGradient>'
    x1, y1, x2, y2 = way.split()
    return f'<linearGradient id="{name}" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}">{at}</linearGradient>'


SHADOW = '<filter id="shadow" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="16" stdDeviation="20" flood-opacity=".45"/></filter>'
SOFT = '<filter id="soft" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="8" stdDeviation="9" flood-opacity=".4"/></filter>'
GLOW = '<filter id="glow" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="34"/></filter>'


def full(fill):
    return f'<rect width="1024" height="1024" fill="{fill}"/>'


def circle(r, fill="none", line="none", width=0, extra=""):
    return f'<circle cx="512" cy="512" r="{r}" fill="{fill}" stroke="{line}" stroke-width="{width}" {extra}/>'


def fan(r, colors):
    """A circle whose colors turn around its middle."""
    return (f'<foreignObject x="{512 - r}" y="{512 - r}" width="{r * 2}" height="{r * 2}"><div xmlns="http://www.w3.org/1999/xhtml" '
            f'style="width:100%;height:100%;border-radius:50%;background:conic-gradient(from 0deg,{colors})"></div></foreignObject>')


def around(degrees, r):
    a = math.radians(degrees)
    return 512 + r * math.sin(a), 512 - r * math.cos(a)


def shape(points, fill, extra=""):
    return '<polygon points="' + " ".join(f"{x:.1f},{y:.1f}" for x, y in points) + f'" fill="{fill}" {extra}/>'


def button(rim, face, line="#fff", seen=.4, cast=.3):
    """The two-step button: a rim, a face, and one thin line between them.
    The rim stays darker than the face all the way round and changes little
    from top to bottom, and the line is the same everywhere: anything else
    makes an even circle look lopsided."""
    return (grad("rim", *rim) + grad("face", *face) + SOFT + f'<filter id="shadow" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="10" stdDeviation="22" flood-opacity="{cast}"/></filter>',
            circle(OUTER, "url(#rim)", extra='filter="url(#shadow)"') + circle(INNER, "url(#face)") + circle(INNER, line=line, width=8, extra=f'opacity="{seen}"'))


def midnight():
    # The button is a full moon, its craters clear of the triangle.
    defs, body = button([(0, "#c9cbd6"), (1, "#a9acbd")], [(0, "#fffef8"), (1, "#e6e3d6")], seen=.8, cast=0)
    craters = "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="#c9c7c0" opacity=".75"/>' for x, y, r in
                      [(620, 262, 60), (735, 372, 34), (300, 330, 40), (268, 560, 54), (690, 700, 66), (505, 790, 40), (375, 752, 26), (480, 215, 24)])
    return (defs + grad("bg", (0, "#1f2a6e"), (1, "#070b26")) + GLOW,
            full("url(#bg)") + circle(OUTER, "#dfe6ff", extra='filter="url(#glow)" opacity=".5"') + body + craters + mark("#141b4a"))


def ember():
    # Hot metal in the dark.
    defs, body = button([(0, "#d2440c"), (1, "#b5300a")], [(0, "#ffc24a"), (.5, "#ff8a22"), (1, "#f6521a")], line="#ffe0a8", seen=.55, cast=0)
    return (defs + grad("bg", (0, "#4a1a0a"), (1, "#0f0504"), way=".5 .5 .72", kind="radial") + GLOW,
            full("url(#bg)") + circle(OUTER, "#ff5a12", extra='filter="url(#glow)" opacity=".35"') + body + mark("#1c0803"))


def studio():
    # Turned metal: the light falls in bands around the middle, the same on both sides.
    face = fan(INNER, "#fff 0deg,#c3c8d0 28deg,#eef0f3 52deg,#9fa5b0 90deg,#eef0f3 128deg,#c3c8d0 152deg,#fff 180deg,#c3c8d0 208deg,#eef0f3 232deg,#9fa5b0 270deg,#eef0f3 308deg,#c3c8d0 332deg,#fff 360deg")
    defs, _ = button([(0, "#6d737e"), (1, "#525863")], [(0, "#fff"), (1, "#fff")])
    return (defs + grad("bg", (0, "#4a4f5a"), (1, "#22252c")),
            full("url(#bg)") + circle(OUTER, "url(#rim)", extra='filter="url(#shadow)"') + face + circle(INNER, line="#fff", width=8, extra='opacity=".8"') + mark("#1d2027"))


def photocopy():
    # Black ink on paper: flat, no shading at all.
    return "", full("#f3f0e8") + circle(OUTER, "#0d0d0d") + circle(INNER, line="#f3f0e8", width=14) + mark("#f3f0e8")


def velvet():
    # Deep red with gold trim.
    defs, body = button([(0, "#f7cf6a"), (1, "#d39a30")], [(0, "#c8142e"), (1, "#8a0a20")], line="#5a0413", seen=.6)
    return (defs + grad("bg", (0, "#3a0710"), (1, "#120204")) + grad("gold", (0, "#ffe08a"), (1, "#eab54a")),
            full("url(#bg)") + body + mark("url(#gold)"))


def glass():
    # A clear button: the colors behind it show through.
    blobs = '<g filter="url(#haze)"><circle cx="190" cy="200" r="400" fill="#e5307f"/><circle cx="880" cy="230" r="360" fill="#f0703a"/><circle cx="180" cy="880" r="380" fill="#4b3be0"/><circle cx="860" cy="860" r="400" fill="#1590e8"/></g>'
    return ('<filter id="haze" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="110"/></filter>' + SOFT
            + grad("pane", (0, "#fff", .5), (1, "#fff", .12)),
            full("#8a45d8") + blobs + circle(OUTER, "#fff", extra='opacity=".16"') + circle(INNER, "url(#pane)") + circle(OUTER - 12, line="#fff", width=24, extra='opacity=".9"') + mark("#fff", 'filter="url(#soft)"'))


def disc():
    # A compact disc: colors fanned evenly, a silver hub around the mark.
    hub = 248
    return (grad("bg", (0, "#2c2e38"), (1, "#0a0a0e")) + grad("hub", (0, "#ffffff"), (1, "#d5d8e2")) + SOFT,
            full("url(#bg)") + circle(OUTER, "#d9dbe6", extra='filter="url(#soft)"')
            + fan(OUTER, "#ff9fcc,#a9b0ff,#8fe4ff,#a3f7b0,#ffea85,#ff9fcc,#a9b0ff,#8fe4ff,#a3f7b0,#ffea85,#ff9fcc")
            + circle(OUTER - 6, line="#fff", width=12) + circle(hub + 34, line="#fff", width=10, extra='opacity=".75"') + circle(hub, "url(#hub)", "#9aa0b4", 10) + mark("#14151c"))


def neon():
    # The mark as two glass tubes, their outsides where the button's and the triangle's edges are.
    def tubes(ring, tri, width):
        return circle(OUTER - 27, line=ring, width=width) + f'<polygon points="409,372 409,652 663,512" fill="none" stroke="{tri}" stroke-width="{width}" stroke-linejoin="round"/>'
    return (grad("bg", (0, "#2a1150"), (1, "#0c0420")) + GLOW,
            full("url(#bg)") + f'<g filter="url(#glow)">{tubes("#ff2fa8", "#21e6ff", 76)}</g>' + tubes("#ff2fa8", "#21e6ff", 54) + tubes("#ffe3f3", "#ecfeff", 20))


def christmas():
    # An ornament on a string. The one that is a little smaller, to leave room for its cap.
    defs, body = button([(0, "#b30d26"), (1, "#8f0a1e")], [(0, "#f23a46"), (1, "#c50f2b")], line="#ffd9a0", seen=.45)
    cap = '<path d="M512 -140 V10" stroke="#ffe08a" stroke-width="24"/><circle cx="512" cy="26" r="34" fill="none" stroke="#f2c14e" stroke-width="18"/><rect x="424" y="54" width="176" height="84" rx="20" fill="url(#gold)"/>'
    return (defs + grad("bg", (0, "#1f7a4a"), (1, "#0b4029")) + grad("gold", (0, "#c98a1c"), (.4, "#ffe89a"), (1, "#c98a1c"), way="0 0 1 0"),
            full("url(#bg)") + f'<g transform="translate(512 540) scale(.86) translate(-512 -512)">{cap}{body}{mark("#fff")}</g>')


def plain(top, bottom):
    return grad("bg", (0, top), (1, bottom)) + SOFT + '<filter id="shadow" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="10" stdDeviation="22" flood-opacity=".35"/></filter>'


def inside(r, body):
    return f'<clipPath id="in"><circle cx="512" cy="512" r="{r}"/></clipPath><g clip-path="url(#in)">{body}</g>'


def base(color):
    return circle(OUTER, color, extra='filter="url(#shadow)"')


def vinyl():
    # A record; the label carries the mark.
    grooves = "".join(circle(r, line="#33333c", width=7) for r in (296, 326, 356, 384))
    shine = '<g opacity=".16"><polygon points="512,512 330,60 470,60" fill="#fff"/><polygon points="512,512 694,964 554,964" fill="#fff"/></g>'
    return (plain("#ffc94d", "#f2971c") + grad("label", (0, "#ff6a4d"), (1, "#e23a2a")),
            full("url(#bg)") + base("#141418") + grooves + inside(OUTER, shine) + circle(252, "url(#label)") + circle(252, line="#141418", width=10) + mark("#fff6e3"))


def gold():
    # Turned metal like the silver one.
    face = fan(INNER, "#fff6c9 0deg,#e0ac35 28deg,#ffe58a 52deg,#b97d12 90deg,#ffe58a 128deg,#e0ac35 152deg,#fff6c9 180deg,#e0ac35 208deg,#ffe58a 232deg,#b97d12 270deg,#ffe58a 308deg,#e0ac35 332deg,#fff6c9 360deg")
    return (plain("#3a2c12", "#120c03") + grad("rim", (0, "#c18a1e"), (1, "#9a6810")),
            full("url(#bg)") + base("url(#rim)") + face + circle(INNER, line="#fff3bf", width=8, extra='opacity=".9"') + mark("#2a1a02"))


def eclipse():
    # The sun hidden, its light all around.
    return (plain("#10131f", "#05060a") + GLOW + '<filter id="wide" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="60"/></filter>',
            full("url(#bg)") + circle(OUTER + 6, "#ff9d3c", extra='filter="url(#wide)" opacity=".8"') + circle(OUTER, "#fff1d0", extra='filter="url(#glow)"')
            + circle(OUTER, "#fff8e6") + circle(OUTER - 22, "#07080d") + mark("#fff8e6"))


def sunset():
    # The striped sun of an eighties poster.
    lines = "".join(f'<rect x="60" y="{y}" width="904" height="{h}" fill="#2b0f57"/>' for y, h in ((702, 18), (752, 26), (804, 34), (858, 44)))
    return (plain("#2b0f57", "#2b0f57") + grad("sun", (0, "#ffe45c"), (.5, "#ff8a3d"), (1, "#ff2f92")),
            full("url(#bg)") + inside(OUTER, circle(OUTER, "url(#sun)") + lines) + mark("#2b0f57"))


def earth():
    land = "#3fc46b"
    shapes = (f'<path d="M80 330 Q160 170 330 130 Q440 120 450 180 Q400 230 330 240 Q340 300 280 320 Q250 380 200 370 Q150 430 90 440 Z" fill="{land}"/>'
              f'<path d="M190 560 Q270 540 330 610 Q390 690 330 760 Q320 860 260 860 Q200 780 200 690 Q160 620 190 560 Z" fill="{land}"/>'
              f'<path d="M620 130 Q760 130 860 260 Q960 400 940 560 Q880 520 860 440 Q800 420 790 340 Q700 330 680 260 Q600 220 620 130 Z" fill="{land}"/>'
              f'<path d="M560 800 Q650 740 730 770 Q800 700 850 720 Q820 850 690 910 Q590 910 560 800 Z" fill="{land}"/>')
    return (plain("#1a2358", "#060a20") + GLOW + grad("sea", (0, "#3fa8ff"), (1, "#1566d6")),
            full("url(#bg)") + circle(OUTER, "#6fc3ff", extra='filter="url(#glow)" opacity=".5"') + circle(OUTER, "url(#sea)") + inside(OUTER, shapes) + circle(OUTER - 5, line="#bfe6ff", width=10, extra='opacity=".7"') + mark("#fff", 'filter="url(#soft)"'))


def mirrorball():
    # Mirrors on a real ball: rows and columns narrow towards the edge.
    picks = {(2, 2): "#ff9be0", (4, 6): "#8fe9ff", (6, 3): "#ff9be0", (1, 5): "#8fe9ff", (5, 1): "#8fe9ff", (3, 7): "#ff9be0"}
    def at(lat, lon):
        return 512 + OUTER * math.cos(lat) * math.sin(lon), 512 + OUTER * math.sin(lat)
    tiles = ""
    for r in range(8):
        for c in range(9):
            a, b = [-math.pi / 2 + math.pi * (r + k) / 8 for k in (0, 1)]
            d, e = [-math.pi / 2 + math.pi * (c + k) / 9 for k in (0, 1)]
            v = max(0, .5 - .38 * math.sin((a + b) / 2) - .3 * math.sin((d + e) / 2) + (.14 if (r * 3 + c * 5) % 4 == 0 else 0))
            color = picks.get((r, c)) or "#%02x%02x%02x" % tuple(min(255, round(lo + (hi - lo) * v)) for lo, hi in ((112, 250), (108, 246), (190, 255)))
            tiles += shape([at(a, d), at(a, e), at((a + b) / 2, e), at(b, e), at(b, d), at((a + b) / 2, d)], color, 'stroke="#3a2a78" stroke-width="7"')
    return (plain("#6a1fb0", "#22094d"), full("url(#bg)") + base("#3a2a78") + tiles + mark("#1b0a40"))


def wood():
    rings = "".join(circle(r, line="#b5753a", width=w) for r, w in ((335, 10), (300, 7), (262, 12), (224, 7)))
    return (plain("#5d7d4a", "#2f4a2b") + grad("cut", (0, "#efc48a"), (1, "#dba463")),
            full("url(#bg)") + base("#6b3d1c") + circle(INNER, "url(#cut)") + rings + mark("#4a2810"))


def diamond():
    # A round cut stone from above: facets in pairs, light at the top left.
    line = 'stroke="#fff" stroke-width="8" stroke-linejoin="round"'
    light = lambda a: (1 + math.cos(math.radians(a + 45))) / 2
    tone = lambda v: "#%02x%02x%02x" % tuple(round(lo + (hi - lo) * v) for lo, hi in ((74, 246), (150, 252), (222, 255)))
    out = ""
    for i in range(8):
        a = i * 45
        out += shape([around(a - 22.5, OUTER), around(a, OUTER), around(a, 330)], tone(light(a - 11)), line) + shape([around(a + 22.5, OUTER), around(a, OUTER), around(a, 330)], tone(light(a + 11) * .8), line)
        out += shape([around(a, 330), around(a + 22.5, OUTER), around(a + 45, 330), around(a + 22.5, 262)], tone(light(a + 22) * .9 + .1), line)
        out += shape([around(a, 330), around(a - 22.5, 262), around(a + 22.5, 262)], tone(light(a) * .7), line)
    return (plain("#2b3a8c", "#0d1440") + grad("top", (0, "#ffffff"), (1, "#cdeafc")),
            full("url(#bg)") + base("#fff") + inside(OUTER, out) + shape([around(i * 45 + 22.5, 262) for i in range(8)], "url(#top)", line) + circle(OUTER - 5, line="#fff", width=10) + mark("#13205c"))


def pixel():
    # A coin from an old game, in 24 by 24 blocks. Widths by row, so the steps are even all round.
    n = 1024 / 24
    def rows(start, widths, color, left=None):
        return "".join(f'<rect x="{(12 - w if left is None else left) * n:.2f}" y="{(start + i) * n:.2f}" width="{(2 * w if left is None else w) * n + 1:.2f}" height="{n + 1:.2f}" fill="{color}"/>' for i, w in enumerate(widths))
    rim = rows(3, [4, 6, 7, 8, 8, 9, 9, 9, 9, 9, 9, 9, 9, 8, 8, 7, 6, 4], "#c2780c")
    face = rows(4, [4, 6, 7, 7, 8, 8, 8, 8, 8, 8, 8, 8, 7, 7, 6, 4], "#ffc933")
    shine = rows(5, [4], "#fff3bd", 8) + rows(6, [1], "#fff3bd", 7) + rows(7, [1], "#fff3bd", 6)
    tri = rows(7, [2, 4, 6, 8, 9, 9, 8, 6, 4, 2], "#1c2050", 9)
    return "", full("#2f3aa0") + f'<g shape-rendering="crispEdges">{rim}{face}{shine}{tri}</g>'


def pumpkin():
    ribs = "".join(f'<ellipse cx="512" cy="512" rx="{rx}" ry="{OUTER}" fill="{c}"/>' for rx, c in ((407, "#d9560a"), (300, "#ee6f12"), (165, "#ff8c26")))
    stem = '<path d="M452 128 Q470 60 436 20 L540 4 Q572 60 574 128 Z" fill="#4d8f3a"/>'
    return (plain("#4a2388", "#160728"), full("url(#bg)") + f'<g transform="translate(512 540) scale(.9) translate(-512 -512)">{stem}{ribs}'
            + mark("#2b0f05") + "</g>")


def watermelon():
    seeds = "".join(f'<ellipse cx="{512 + 285 * math.cos(math.radians(a)):.0f}" cy="{512 + 285 * math.sin(math.radians(a)):.0f}" rx="15" ry="27" fill="#2a1016" transform="rotate({a + 90} {512 + 285 * math.cos(math.radians(a)):.0f} {512 + 285 * math.sin(math.radians(a)):.0f})"/>' for a in range(18, 378, 36))
    return (plain("#ffe58a", "#ffc93d") + grad("flesh", (0, "#ff6470"), (1, "#f0384c")),
            full("url(#bg)") + base("#1f8a45") + circle(OUTER - 44, "#d9f7b8") + circle(OUTER - 74, "url(#flesh)") + seeds + mark("#2a1016"))


def donut():
    icing = shape([around(a, 366 + 9 * math.cos(math.radians(a * 12))) for a in range(0, 360, 3)], "url(#icing)")
    colors = ["#fff", "#ffe14d", "#59d0ff", "#7a5cff"]
    bits = ""
    for i in range(14):
        x, y = around(i * 360 / 14 + 8, 292 if i % 2 else 330)
        bits += f'<rect x="{x - 32:.0f}" y="{y - 12:.0f}" width="64" height="24" rx="12" fill="{colors[i % 4]}" transform="rotate({i * 67} {x:.0f} {y:.0f})"/>'
    return (plain("#9ff0e0", "#45c4bb") + grad("icing", (0, "#ff8cc4"), (1, "#fb5aa3")), full("url(#bg)") + base("#d98a3d") + icing + bits + mark("#5a2413"))


def citrus():
    wedges = "".join(shape([around(i * 45 + 5, 90), around(i * 45 + 4, 322), around(i * 45 + 22.5, 340), around(i * 45 + 41, 322), around(i * 45 + 40, 90)], "url(#flesh)", 'stroke="#ff9a1f" stroke-width="20" stroke-linejoin="round"') for i in range(8))
    return (plain("#2fb8a6", "#0f7a78") + '<radialGradient id="flesh" gradientUnits="userSpaceOnUse" cx="512" cy="512" r="350"><stop offset="0" stop-color="#ffc04a"/><stop offset="1" stop-color="#ff9a1f"/></radialGradient>',
            full("url(#bg)") + base("#ff8310") + circle(OUTER - 32, "#fff3d6") + wedges + mark("#5a2400"))


def galaxy():
    arms = "".join('<path d="' + "M" + " L".join(f"{x:.0f} {y:.0f}" for x, y in (around(t * 2.1 + k * 120, 120 + t * 2.1) for t in range(0, 150, 4))) + f'" fill="none" stroke="{c}" stroke-width="84" stroke-linecap="round"/>' for k, c in enumerate(("#ff6fd0", "#8f7bff", "#4fd0ff")))
    stars = "".join(f'<circle cx="{around(a, r)[0]:.0f}" cy="{around(a, r)[1]:.0f}" r="{z}" fill="#fff"/>' for a, r, z in ((20, 330, 9), (75, 280, 7), (110, 360, 10), (165, 310, 8), (215, 350, 9), (250, 270, 7), (300, 350, 10), (340, 290, 7)))
    return (plain("#141033", "#05030f") + GLOW + '<filter id="mist"><feGaussianBlur stdDeviation="26"/></filter>',
            full("url(#bg)") + circle(OUTER, "#7a5cff", extra='filter="url(#glow)" opacity=".5"') + circle(OUTER, "#1c1250") + inside(OUTER, f'<g filter="url(#mist)">{arms}</g>' + stars) + circle(OUTER - 5, line="#cdbcff", width=10, extra='opacity=".7"') + mark("#fff"))


def rainbow():
    bands = "".join(circle(r, c) for r, c in ((OUTER, "#ff4d4d"), (377, "#ff9a1f"), (347, "#ffe14d"), (317, "#35d07a"), (287, "#3d9bff"), (257, "#7a4cf5")))
    return plain("#ffffff", "#e9ecf4"), full("url(#bg)") + base("#ff4d4d") + bands + mark("#fff")


def cookie():
    # Broken chunks of chocolate, big and small, thrown on rather than placed.
    def chunk(x, y, r, a):
        pts = [(x + r * k * math.cos(math.radians(a + i * 60)), y + r * k * math.sin(math.radians(a + i * 60))) for i, k in enumerate((1, .8, 1.05, .9, 1, .75))]
        return shape(pts, "#4a2411", 'stroke="#4a2411" stroke-width="16" stroke-linejoin="round"')
    chips = "".join(chunk(*c) for c in ((330, 250, 62, 10), (560, 215, 44, 40), (745, 330, 64, 75), (800, 590, 42, 20), (640, 735, 68, 50), (415, 810, 46, 0), (245, 640, 60, 30), (215, 430, 36, 60)))
    edge = shape([around(a, OUTER - 5 + 5 * math.cos(math.radians(a * 16))) for a in range(0, 360, 2)], "#b8742f", 'filter="url(#shadow)"')
    return (plain("#7fc4ff", "#3a8ae0") + grad("dough", (0, "#f0bf7a"), (1, "#d99a4c")), full("url(#bg)") + edge + circle(INNER + 14, "url(#dough)") + chips + mark("#2f1408"))


def basketball():
    seams = '<g fill="none" stroke="#2b1208" stroke-width="20"><path d="M512 80 V944 M80 512 H944"/><path d="M210 190 Q440 512 210 834 M814 190 Q584 512 814 834"/></g>'
    return (plain("#3b2a7d", "#150d38") + '<radialGradient id="ball" cx=".38" cy=".3" r=".8"><stop offset="0" stop-color="#ffa552"/><stop offset="1" stop-color="#d95c12"/></radialGradient>',
            full("url(#bg)") + base("url(#ball)") + inside(OUTER, seams) + circle(OUTER - 9, line="#2b1208", width=18) + mark("#ff8a35").replace('width="64"', 'width="112"') + mark("#fff"))


def pokerchip():
    edge = "".join(f'<path d="M{around(i * 60 - 13, OUTER)[0]:.0f} {around(i * 60 - 13, OUTER)[1]:.0f} A{OUTER} {OUTER} 0 0 1 {around(i * 60 + 13, OUTER)[0]:.0f} {around(i * 60 + 13, OUTER)[1]:.0f} L{around(i * 60 + 13, 305)[0]:.0f} {around(i * 60 + 13, 305)[1]:.0f} A305 305 0 0 0 {around(i * 60 - 13, 305)[0]:.0f} {around(i * 60 - 13, 305)[1]:.0f} Z" fill="#fff"/>' for i in range(6))
    return (plain("#1f8a55", "#0a4429") + grad("face", (0, "#2b3350"), (1, "#161b30")), full("url(#bg)") + base("#161b30") + edge + circle(305, "#fff") + circle(288, "url(#face)")
            + circle(262, line="#fff", width=9, extra='stroke-dasharray="34 34.6"') + mark("#fff"))


def kiwi():
    seeds = "".join(f'<ellipse cx="{x:.0f}" cy="{y:.0f}" rx="11" ry="24" fill="#1d1a10" transform="rotate({i * 18} {x:.0f} {y:.0f})"/>' for i in range(20) for x, y in [around(i * 18, 286 if i % 2 else 256)])
    return (plain("#ff9fb0", "#f2607a") + '<radialGradient id="flesh" gradientUnits="userSpaceOnUse" cx="512" cy="512" r="370"><stop offset="0" stop-color="#f6ffd0"/><stop offset=".55" stop-color="#d9f58a"/><stop offset=".68" stop-color="#8fd13a"/><stop offset="1" stop-color="#6fb825"/></radialGradient>',
            full("url(#bg)") + base("#7a5630") + circle(OUTER - 34, "url(#flesh)") + seeds + mark("#22401a"))


def lantern():
    ribs = "".join(f'<ellipse cx="512" cy="512" rx="{rx}" ry="{OUTER}" fill="none" stroke="#ffb648" stroke-width="9"/>' for rx in (140, 285))
    caps = '<rect x="392" y="86" width="240" height="56" rx="20" fill="url(#gold)"/><rect x="392" y="882" width="240" height="56" rx="20" fill="url(#gold)"/><path d="M512 -90 V90" stroke="#f2c14e" stroke-width="22"/>'
    tail = "".join(f'<path d="M{x} 938 V1040" stroke="#f2c14e" stroke-width="15" stroke-linecap="round"/>' for x in (452, 482, 512, 542, 572))
    return (plain("#5c0d14", "#1c0307") + GLOW + '<radialGradient id="paper" cx=".5" cy=".5" r=".6"><stop offset="0" stop-color="#ff6a3d"/><stop offset="1" stop-color="#d9141f"/></radialGradient>' + grad("gold", (0, "#c98a1c"), (.5, "#ffe08a"), (1, "#c98a1c"), way="0 0 1 0"),
            full("url(#bg)") + f'<g transform="translate(512 490) scale(.84) translate(-512 -512)">' + circle(OUTER, "#ff4a2a", extra='filter="url(#glow)" opacity=".5"') + tail + circle(OUTER, "url(#paper)") + ribs + caps + mark("#ffe08a") + "</g>")


def logo(light, face, low, rim, foot, sign="#0b0e0c", ground=("#121413", "#0a0b0a")):
    """The main icon itself in another color: face from top to bottom, then rim."""
    def draw():
        defs, body = button([(0, rim), (1, foot)], [(0, light), (.55, face), (1, low)], seen=.35)
        return defs + grad("bg", (0, ground[0]), (1, ground[1])), full("url(#bg)") + body + mark(sign, 'filter="url(#soft)"')
    return draw


LOGOS = {"LogoTeal": logo("#6ff0e2", "#1fd0be", "#17b3a4", "#17a899", "#0c7d72"),
         "LogoBlue": logo("#7cc0ff", "#2f8fff", "#1f78ea", "#1f6fd6", "#154fa3", ground=("#10141c", "#080a0f")),
         "LogoPurple": logo("#c9a6ff", "#9a63ff", "#8449ee", "#7a45d8", "#562ca6", ground=("#15111d", "#0a080f")),
         "LogoPink": logo("#ffa6d2", "#ff5fac", "#ee4397", "#dc3f8b", "#a62765", ground=("#1b1016", "#0e080b")),
         "LogoRed": logo("#ff8c82", "#f8443c", "#e02c28", "#c92a26", "#941917", ground=("#1a1010", "#0d0808")),
         "LogoOrange": logo("#ffbf7d", "#ff8f24", "#f27a0c", "#d9700f", "#a35008", ground=("#1a130d", "#0d0906")),
         "LogoYellow": logo("#ffeb8f", "#ffd12e", "#f2bd12", "#d9a713", "#a67c08", ground=("#181509", "#0c0a05")),
         "LogoWhite": logo("#ffffff", "#f1f3f2", "#dfe3e1", "#c3c8c5", "#9ba19e"),
         "LogoBlack": logo("#4a4d4c", "#2b2d2c", "#202221", "#181a19", "#0e0f0f", sign="#ffffff", ground=("#fbfbfa", "#dfe1e0"))}


ART = {"Midnight": midnight, "Ember": ember, "Studio": studio, "Photocopy": photocopy, "Velvet": velvet, "Glass": glass, "Disc": disc,
       "Neon": neon, "Christmas": christmas,
       "Vinyl": vinyl, "Gold": gold, "Eclipse": eclipse, "Sunset": sunset, "Earth": earth, "MirrorBall": mirrorball, "Wood": wood, "Diamond": diamond,
       "Pixel": pixel, "Pumpkin": pumpkin, "Watermelon": watermelon,
       "Donut": donut, "Citrus": citrus, "Galaxy": galaxy, "Rainbow": rainbow, "Cookie": cookie,
       "Basketball": basketball, "PokerChip": pokerchip, "Kiwi": kiwi, "Lantern": lantern, **LOGOS}


def page(name):
    defs, body = ART[name]()
    return ('<!doctype html><meta charset="utf-8"><style>html,body{margin:0;background:#000}svg{display:block}</style>'
            f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024"><defs>{defs}</defs>{body}</svg>')
