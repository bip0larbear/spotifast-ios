"""The drawings of the other app icons, as SVG on a 1024 x 1024 canvas.

All original. Some play on the look of a kind of app or a holiday; none copies
a company's logo, and none may.
"""
import math, random


def play(x, y, r, fill, extra=""):
    pts = f"{x - r * .5:.1f},{y - r * .866:.1f} {x - r * .5:.1f},{y + r * .866:.1f} {x + r:.1f},{y:.1f}"
    return f'<polygon points="{pts}" fill="{fill}" stroke="{fill}" stroke-width="{r * .32:.1f}" stroke-linejoin="round" {extra}/>'


def grad(name, *stops, way="0 0 0 1", kind="linear"):
    at = "".join(f'<stop offset="{o}" stop-color="{c}" stop-opacity="{a}"/>' for o, c, a in [(s + (1,))[:3] for s in stops])
    if kind == "radial":
        cx, cy, r = way.split()
        return f'<radialGradient id="{name}" cx="{cx}" cy="{cy}" r="{r}">{at}</radialGradient>'
    x1, y1, x2, y2 = way.split()
    return f'<linearGradient id="{name}" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}">{at}</linearGradient>'


SHADOW = '<filter id="shadow" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="14" stdDeviation="18" flood-opacity=".4"/></filter>'
GLOW = '<filter id="glow" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="22"/></filter>'
BLUR = '<filter id="blur" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="70"/></filter>'


def full(fill):
    return f'<rect width="1024" height="1024" fill="{fill}"/>'


def dots(count, seed, fill="#fff", low=3, high=8, top=1024):
    rnd = random.Random(seed)
    return "".join(f'<circle cx="{rnd.uniform(20, 1004):.0f}" cy="{rnd.uniform(20, top):.0f}" r="{rnd.uniform(low, high):.1f}" fill="{fill}" opacity="{rnd.uniform(.35, 1):.2f}"/>'
                   for _ in range(count))


def midnight():
    # A crescent drawn as one shape, the play button resting in its hollow.
    stars = "".join(f'<path d="M{x} {y - r} Q{x} {y} {x + r} {y} Q{x} {y} {x} {y + r} Q{x} {y} {x - r} {y} Q{x} {y} {x} {y - r} Z" fill="#fff6cf"/>' for x, y, r in [(830, 190, 66), (900, 420, 38), (170, 150, 40), (880, 880, 46)])
    return (grad("bg", (0, "#3a4aa0"), (.6, "#18215a"), (1, "#0a0e2c")) + grad("moon", (0, "#fffbe6"), (1, "#f3d67e")) + SHADOW,
            full("url(#bg)") + stars
            + '<path d="M560 130 A390 390 0 1 0 890 590 A310 310 0 1 1 560 130 Z" fill="url(#moon)" stroke="url(#moon)" stroke-width="24" stroke-linejoin="round" filter="url(#shadow)"/>'
            + play(600, 420, 130, "#fff"))


def ember():
    # A mirrored waveform that burns like a flame.
    up, down = [90, 190, 310, 440, 540, 420, 330, 200, 110], [50, 90, 130, 170, 190, 170, 130, 90, 50]
    bars = "".join(f'<rect x="{137 + i * 84}" y="{690 - u}" width="58" height="{u + d}" rx="29" fill="url(#fire)"/>' for i, (u, d) in enumerate(zip(up, down)))
    return ('<linearGradient id="fire" gradientUnits="userSpaceOnUse" x1="0" y1="150" x2="0" y2="880"><stop offset="0" stop-color="#ffe27a"/><stop offset=".45" stop-color="#ff8a1f"/><stop offset="1" stop-color="#e0350b"/></linearGradient>'
            + grad("bg", (0, "#5a1d05"), (1, "#120503"), way=".5 .7 .75", kind="radial") + GLOW,
            full("url(#bg)") + f'<g filter="url(#glow)" opacity=".65">{bars}</g>{bars}')


def studio():
    # An old desktop player: a pale display over round metal buttons.
    bars = "".join(f'<rect x="{212 + i * 62}" y="{410 - h}" width="42" height="{h}" fill="#39452c"/>' for i, h in enumerate([90, 150, 210, 130, 230, 180, 110, 200, 140, 80]))
    def button(x, r):
        return f'<circle cx="{x}" cy="690" r="{r}" fill="url(#metal)" stroke="#6d7179" stroke-width="8" filter="url(#shadow)"/>'
    def skip(x, way):
        one = f'<polygon points="0,-38 0,38 54,0" fill="#2b2d33"/>'
        return f'<g transform="translate({x} 690) scale({way} 1)"><g transform="translate(-54 0)">{one}</g>{one}</g>'
    return (grad("bg", (0, "#d9dbe0"), (.5, "#a9adb5"), (1, "#7e828b")) + grad("metal", (0, "#ffffff"), (.5, "#d5d7dc"), (1, "#a4a8b0")) + grad("face", (0, "#f3f6dc"), (1, "#cfdab0")) + SHADOW,
            full("url(#bg)") + '<rect x="112" y="122" width="800" height="340" rx="56" fill="url(#face)" stroke="#5c6068" stroke-width="16"/>' + bars
            + button(220, 112) + button(804, 112) + button(512, 188) + skip(216, -1) + skip(808, 1) + play(494, 690, 88, "#1e6fd9"))


def photocopy():
    # Cut-and-paste print: one bold play button, its shadow in whole coarse dots.
    def inside(x, y):
        x, y = x + 96, y - 110
        return x > 318 and y > 190 + (x - 300) * .55 and y < 806 - (x - 300) * .55
    ink = "".join(f'<circle cx="{x}" cy="{y}" r="30"/>' for r in range(18) for c in range(16)
                  for x, y in [(c * 84 + (42 if r % 2 else 0) + 30, r * 73)] if inside(x, y))
    shape = "M300 175 Q300 100 372 138 L842 422 Q905 465 842 510 L372 796 Q300 836 300 756 Z"
    return ("", full("#f4f2ec") + f'<g fill="#111">{ink}</g><path d="{shape}" fill="#0c0c0c" stroke="#f4f2ec" stroke-width="22" paint-order="stroke"/>')


def velvet():
    def curtain(flip):
        folds = "".join(f'<path d="M{i * 78} -10 H{i * 78 + 80} L{(i * 78 + 80) * .72 + 0:.0f} 1034 H{i * 78 * .72:.0f} Z" fill="url(#fold)"/>' for i in range(5))
        return f'<g transform="translate(1024 0) scale(-1 1)">{folds}</g>' if flip else folds
    return (grad("fold", (0, "#5d0710"), (.45, "#e02637"), (.6, "#b8121f"), (1, "#40040a"), way="0 0 1 0") + grad("beam", (0, "#fff3cf", .75), (1, "#fff3cf", .05))
            + grad("gold", (0, "#ffe9a8"), (1, "#d99a2b")) + grad("top", (0, "#7d0c17"), (1, "#c91b2b")) + SHADOW,
            full("#0a0505") + '<path d="M470 0 H554 L820 1024 H204 Z" fill="url(#beam)"/><ellipse cx="512" cy="900" rx="270" ry="62" fill="#fff3cf" opacity=".55"/>'
            + curtain(False) + curtain(True) + '<g filter="url(#shadow)">' + "".join(f'<path d="M{i * 171 - 2} -20 H{i * 171 + 173} V120 Q{i * 171 + 85} 240 {i * 171 - 2} 120 Z" fill="url(#top)" stroke="url(#gold)" stroke-width="12"/>' for i in range(6)) + "</g>"
            + play(490, 580, 165, "url(#gold)", 'filter="url(#shadow)"'))


def glass():
    # One clear bubble over two colours.
    return (grad("bg", (0, "#ff5ea8"), (.5, "#8a5cff"), (1, "#2fb6ff"), way="0 0 1 1") + grad("pane", (0, "#fff", .62), (.55, "#fff", .22), (1, "#fff", .42), way=".2 0 .8 1")
            + grad("rim", (0, "#fff", 1), (.5, "#fff", .35), (1, "#fff", .85), way="0 0 1 1") + SHADOW,
            full("url(#bg)") + '<circle cx="512" cy="512" r="372" fill="url(#pane)" stroke="url(#rim)" stroke-width="20" filter="url(#shadow)"/>' + play(480, 512, 190, "#fff"))


def disc():
    stops = "#ff9ad5,#ffd98a,#c8ff9e,#8af0ff,#a9a2ff,#ff9ad5,#ffd98a,#c8ff9e,#8af0ff,#a9a2ff,#ff9ad5"
    return (grad("bg", (0, "#2a2a38"), (1, "#0c0c11"), way=".5 .4 .8", kind="radial") + SHADOW,
            full("url(#bg)") + '<circle cx="512" cy="512" r="420" fill="#ddd" filter="url(#shadow)"/>'
            + f'<foreignObject x="92" y="92" width="840" height="840"><div style="width:840px;height:840px;border-radius:50%;background:conic-gradient(from 20deg,{stops})"></div></foreignObject>'
            + '<circle cx="512" cy="512" r="420" fill="#eef0f6" opacity=".45"/>'
            + "".join(f'<circle cx="512" cy="512" r="{r}" fill="none" stroke="#fff" stroke-width="3" opacity=".35"/>' for r in range(230, 415, 26))
            + '<circle cx="512" cy="512" r="414" fill="none" stroke="#fff" stroke-width="10" opacity=".8"/><circle cx="512" cy="512" r="178" fill="#f6f6fb" opacity=".85"/><circle cx="512" cy="512" r="150" fill="#14141b"/>' + play(500, 512, 66, "#fff"))


def streaks(items, color="#fff"):
    return "".join(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{h / 2}" fill="{color}"/>' for x, y, w, h in items)


def puff():
    # A cloud off at speed, the play button cut into it.
    return (grad("bg", (0, "#ffb02e"), (.55, "#ff6a13"), (1, "#f23c0a")) + SHADOW,
            full("url(#bg)") + '<g filter="url(#shadow)" fill="#fff"><circle cx="560" cy="430" r="225"/><circle cx="375" cy="550" r="160"/><circle cx="760" cy="560" r="150"/><rect x="375" y="500" width="385" height="210"/></g>'
            + streaks([(300, 775, 460, 46), (400, 865, 260, 46)]) + play(545, 520, 125, "#ff5a0d"))


def fastnote():
    # A pair of notes leaning into the wind.
    return (grad("bg", (0, "#ff8a5c"), (.5, "#f0467f"), (1, "#7a35d8"), way="0 0 1 1") + SHADOW,
            full("url(#bg)") + streaks([(80, 330, 210, 46), (50, 470, 190, 46), (90, 610, 110, 46)])
            + '<g transform="translate(150 0) skewX(-10)" filter="url(#shadow)" fill="#fff"><path d="M400 250 L800 165 V330 L400 415 Z" stroke="#fff" stroke-width="30" stroke-linejoin="round"/>'
            + '<rect x="385" y="250" width="74" height="500" rx="20"/><rect x="741" y="180" width="74" height="490" rx="20"/>'
            + '<ellipse cx="345" cy="760" rx="124" ry="96" transform="rotate(-16 345 760)"/><ellipse cx="701" cy="680" rx="124" ry="96" transform="rotate(-16 701 680)"/></g>')


def streak():
    # The app's own play button with the wind behind it.
    return (grad("bg", (0, "#ffffff"), (1, "#d3f3de")) + grad("ball", (0, "#3fe07a"), (1, "#0b9343")) + SHADOW,
            full("url(#bg)") + streaks([(150, 330, 300, 60), (70, 482, 300, 60), (150, 634, 300, 60)], "#0b9343")
            + '<circle cx="610" cy="512" r="318" fill="url(#ball)" filter="url(#shadow)"/>' + play(580, 512, 160, "#fff"))


def cassette():
    def reel(x):
        teeth = "".join(f'<rect x="{x - 9}" y="446" width="18" height="34" rx="6" fill="#f7efdc" transform="rotate({i * 60} {x} 512)"/>' for i in range(6))
        return f'<circle cx="{x}" cy="512" r="86" fill="#f7efdc"/><circle cx="{x}" cy="512" r="66" fill="#26323f"/>{teeth}'
    return (grad("bg", (0, "#2ec4b6"), (1, "#127a86")) + SHADOW,
            full("url(#bg)") + '<rect x="112" y="232" width="800" height="560" rx="60" fill="#26323f" filter="url(#shadow)"/><rect x="168" y="286" width="688" height="372" rx="30" fill="#f7efdc"/>'
            + "".join(f'<rect x="168" y="{y}" width="688" height="34" fill="{c}"/>' for y, c in [(556, "#ff6b5e"), (590, "#ffb84d"), (624, "#2ec4b6")])
            + '<rect x="196" y="312" width="632" height="52" rx="10" fill="#fff"/>' + '<rect x="270" y="404" width="484" height="216" rx="108" fill="#26323f"/>' + reel(384) + reel(640) + play(505, 512, 40, "#ffb84d")
            + '<path d="M290 792 L330 690 H694 L734 792 Z" fill="#3b4a5a"/><circle cx="400" cy="745" r="17" fill="#17202a"/><circle cx="624" cy="745" r="17" fill="#17202a"/>')


def pixel():
    # Two notes from an old game, joined by a beam, on a calm sky.
    art = ["...########..", "...########..", "...##....##..", "...##....##..", "...##....##..", "...##....##..", ".####..####..", "#####.#####..", "#####.#####..", ".###...###..."]
    def draw(dx, dy, c):
        return "".join(f'<rect x="{x * 72 + 90 + dx}" y="{y * 72 + 152 + dy}" width="73" height="73" fill="{c}"/>' for y, row in enumerate(art) for x, k in enumerate(row) if k == "#")
    sky = "".join(f'<rect x="{x}" y="{y}" width="36" height="36" fill="#a99bff"/>' for x, y in [(144, 144), (864, 252), (828, 828), (108, 576)])
    return ("", full("#4326a8") + sky + draw(36, 36, "#1c0d5c") + draw(0, 0, "#54f08c"))


def neon():
    tri = '<polygon points="425,335 425,689 735,512" fill="none" stroke="{c}" stroke-width="{w}" stroke-linejoin="round"/>'
    ring = '<circle cx="512" cy="512" r="345" fill="none" stroke="{c}" stroke-width="{w}"/>'
    bricks = "".join(f'<rect x="{x * 256 - (128 if y % 2 else 0) + 6}" y="{y * 128 + 6}" width="244" height="116" rx="10" fill="#2a1b47"/>' for y in range(8) for x in range(5))
    return (GLOW, full("#120a22") + bricks + '<g filter="url(#glow)">' + ring.format(c="#ff2fa8", w=80) + tri.format(c="#21e6ff", w=74) + "</g>"
            + ring.format(c="#ff2fa8", w=46) + ring.format(c="#ffd9ef", w=16) + tri.format(c="#21e6ff", w=46) + tri.format(c="#e6fdff", w=16))


def christmas():
    return (grad("bg", (0, "#1f7a4d"), (1, "#07301d"), way=".5 .4 .8", kind="radial") + grad("ball", (0, "#ff7a70"), (.45, "#e0262f"), (1, "#7d0712"), way=".35 .3 .8", kind="radial")
            + grad("gold", (0, "#ffeaa3"), (1, "#d79a22")) + SHADOW,
            full("url(#bg)") + dots(60, 12, low=5, high=14) + '<rect x="507" y="-10" width="10" height="164" fill="#ffeaa3"/><circle cx="512" cy="190" r="36" fill="none" stroke="url(#gold)" stroke-width="16"/>'
            + '<circle cx="512" cy="590" r="340" fill="url(#ball)" filter="url(#shadow)"/><rect x="432" y="212" width="160" height="70" rx="16" fill="url(#gold)"/>'
            + '<ellipse cx="365" cy="425" rx="95" ry="52" fill="#fff" opacity=".35" transform="rotate(-42 365 425)"/>' + play(492, 600, 145, "#fff"))


def newyear():
    def burst(x, y, r, c, n):
        out = ""
        for i in range(n):
            a = 2 * math.pi * i / n
            out += f'<line x1="{x + r * .42 * math.cos(a):.0f}" y1="{y + r * .42 * math.sin(a):.0f}" x2="{x + r * .86 * math.cos(a):.0f}" y2="{y + r * .86 * math.sin(a):.0f}" stroke="{c}" stroke-width="{r * .075:.0f}" stroke-linecap="round"/><circle cx="{x + r * math.cos(a):.0f}" cy="{y + r * math.sin(a):.0f}" r="{r * .065:.0f}" fill="{c}"/>'
        return out
    art = burst(440, 590, 340, "#ffd35c", 12) + burst(825, 215, 165, "#ff6fae", 9) + burst(870, 830, 110, "#6fe0ff", 9)
    return (grad("bg", (0, "#17184a"), (1, "#06061a")) + GLOW, full("url(#bg)") + dots(30, 9, high=5) + f'<g filter="url(#glow)" opacity=".6">{art}</g>{art}' + play(424, 590, 115, "#fff"))


def valentine():
    heart = "M512 860 C250 680 120 540 120 385 C120 250 220 165 335 165 C415 165 480 210 512 275 C544 210 609 165 689 165 C804 165 904 250 904 385 C904 540 774 680 512 860 Z"
    return (grad("bg", (0, "#ffd3e2"), (1, "#ff9dbf")) + grad("heart", (0, "#ff5a86"), (1, "#d3164f")) + SHADOW,
            full("url(#bg)") + f'<path d="{heart}" fill="url(#heart)" filter="url(#shadow)"/><path d="M215 370 Q220 262 330 250" fill="none" stroke="#fff" stroke-width="38" stroke-linecap="round" opacity=".55"/>' + play(490, 490, 140, "#fff"))


def lunar():
    ribs = "".join(f'<ellipse cx="512" cy="480" rx="{r}" ry="265" fill="none" stroke="#ffd36b" stroke-width="10" opacity=".8"/>' for r in (120, 235))
    return (grad("bg", (0, "#8d0f14"), (1, "#3f0508"), way=".5 .45 .8", kind="radial") + grad("lamp", (0, "#ff8a4c"), (.5, "#ea2b22"), (1, "#a80f14"), way=".5 .5 .6", kind="radial") + grad("gold", (0, "#ffeaa3"), (1, "#d9992a")) + GLOW,
            full("url(#bg)") + '<ellipse cx="512" cy="480" rx="380" ry="300" fill="#ff7a2c" opacity=".5" filter="url(#glow)"/><rect x="505" y="-10" width="14" height="190" fill="#ffd36b"/>'
            + '<ellipse cx="512" cy="480" rx="345" ry="265" fill="url(#lamp)"/>' + ribs + '<rect x="382" y="178" width="260" height="56" rx="18" fill="url(#gold)"/><rect x="382" y="726" width="260" height="56" rx="18" fill="url(#gold)"/>'
            + "".join(f'<rect x="{x}" y="782" width="14" height="{h}" rx="7" fill="#ffd36b"/>' for x, h in [(425, 120), (457, 150), (489, 170), (521, 170), (553, 150), (585, 120)])
            + '<circle cx="512" cy="480" r="150" fill="url(#gold)"/>' + play(500, 480, 72, "#b3141a"))


def clover():
    leaf = '<path d="M512 505 C400 430 330 370 330 285 C330 215 385 172 440 172 C478 172 502 196 512 222 C522 196 546 172 584 172 C639 172 694 215 694 285 C694 370 624 430 512 505 Z" fill="url(#leaf)" stroke="#0d6b35" stroke-width="10" transform="rotate({a} 512 505)"/>'
    return (grad("bg", (0, "#fbf3cf"), (1, "#f0d980")) + grad("leaf", (0, "#4fd17a"), (1, "#138a45")) + SHADOW,
            full("url(#bg)") + '<path d="M512 520 Q600 760 505 960" fill="none" stroke="#138a45" stroke-width="46" stroke-linecap="round"/><g filter="url(#shadow)">' + "".join(leaf.format(a=a) for a in (45, 135, 225, 315))
            + '</g><circle cx="512" cy="505" r="160" fill="#fbf3cf"/>' + play(496, 505, 84, "#138a45"))


def easter():
    # An egg painted with a sound wave between two bands.
    wave = "".join(f'<rect x="{232 + i * 82}" y="{560 - h // 2}" width="50" height="{h}" rx="25" fill="#fff"/>' for i, h in enumerate([110, 200, 130, 250, 160, 210, 100]))
    egg = "M512 92 C710 92 856 400 856 608 C856 816 706 936 512 936 C318 936 168 816 168 608 C168 400 314 92 512 92 Z"
    return (grad("bg", (0, "#c9f0ff"), (1, "#bfeeb0")) + grad("egg", (0, "#b583ff"), (1, "#7c50e6")) + SHADOW + f'<clipPath id="egg-shape"><path d="{egg}"/></clipPath>',
            full("url(#bg)") + f'<path d="{egg}" fill="url(#egg)" filter="url(#shadow)"/><g clip-path="url(#egg-shape)">'
            + '<rect x="100" y="290" width="824" height="84" fill="#ffd84d"/><rect x="100" y="748" width="824" height="84" fill="#ff7fb2"/>' + wave + "</g>")


def halloween():
    # Back lobes first, each a shade lighter towards the middle: ridges without outlines.
    lobes = "".join(f'<ellipse cx="{x}" cy="590" rx="{rx}" ry="{ry}" fill="{c}"/>' for x, rx, ry, c in
                    [(262, 180, 280, "#c94f08"), (762, 180, 280, "#c94f08"), (362, 190, 312, "#e56a10"), (662, 190, 312, "#e56a10"), (512, 170, 325, "#ff8a1f")])
    light = 'fill="url(#light)" stroke="url(#light)" stroke-width="30" stroke-linejoin="round"'
    face = f'<polygon points="300,420 300,560 420,490" {light}/><polygon points="610,420 610,560 730,490" {light}/><path d="M262 670 L362 700 L412 662 L462 712 L512 668 L562 712 L612 662 L662 700 L762 670 Q700 830 512 836 Q324 830 262 670 Z" {light}/>'
    return (grad("bg", (0, "#6a35b0"), (1, "#1d0b38")) + '<linearGradient id="light" gradientUnits="userSpaceOnUse" x1="0" y1="400" x2="0" y2="840"><stop offset="0" stop-color="#fff6b0"/><stop offset="1" stop-color="#ffc21f"/></linearGradient>' + GLOW,
            full("url(#bg)") + '<path d="M448 300 C462 220 440 160 392 128 L486 84 C560 130 580 210 572 300 Z" fill="#4c9a3a"/>' + lobes + f'<g filter="url(#glow)" opacity=".6">{face}</g>{face}')


ART = {"Midnight": midnight, "Ember": ember, "Studio": studio, "Photocopy": photocopy, "Velvet": velvet, "Glass": glass, "Disc": disc,
       "Streak": streak, "Puff": puff, "FastNote": fastnote, "Cassette": cassette, "Pixel": pixel, "Neon": neon,
       "Christmas": christmas, "NewYear": newyear, "Valentine": valentine, "Lunar": lunar, "Clover": clover, "Easter": easter, "Halloween": halloween}


def page(name):
    defs, body = ART[name]()
    return ('<!doctype html><meta charset="utf-8"><style>html,body{margin:0;background:#000}svg{display:block}</style>'
            f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024"><defs>{defs}</defs>{body}</svg>')
