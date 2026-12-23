"""The drawings of the other app icons, as SVG on a 1024 x 1024 canvas.

Every one is the app's own mark, the round button with the soft triangle, at
the size and place it has in the main icon (the Christmas ornament is a touch
smaller). Only what it is made of changes. All original: none copies a company's logo, and none may.
"""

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


ART = {"Midnight": midnight, "Ember": ember, "Studio": studio, "Photocopy": photocopy, "Velvet": velvet, "Glass": glass, "Disc": disc,
       "Neon": neon, "Christmas": christmas}


def page(name):
    defs, body = ART[name]()
    return ('<!doctype html><meta charset="utf-8"><style>html,body{margin:0;background:#000}svg{display:block}</style>'
            f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024"><defs>{defs}</defs>{body}</svg>')
