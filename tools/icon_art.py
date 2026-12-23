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
    return (grad("bg", (0, "#2b3a7a"), (.6, "#121a3f"), (1, "#070a1c")) + grad("moon", (0, "#fffbe6"), (1, "#f0d98c")) + GLOW
            + '<mask id="cut"><rect width="1024" height="1024" fill="#fff"/><circle cx="590" cy="440" r="290" fill="#000"/></mask>',
            full("url(#bg)") + dots(46, 4)
            + '<circle cx="490" cy="530" r="350" fill="#f0d98c" opacity=".35" mask="url(#cut)" filter="url(#glow)"/>'
            + '<circle cx="490" cy="530" r="350" fill="url(#moon)" mask="url(#cut)"/>' + play(610, 440, 135, "#1ed760"))


def ember():
    # A mirrored waveform that burns like a flame.
    up, down = [90, 190, 310, 440, 540, 420, 330, 200, 110], [50, 90, 130, 170, 190, 170, 130, 90, 50]
    bars = "".join(f'<rect x="{137 + i * 84}" y="{690 - u}" width="58" height="{u + d}" rx="29" fill="url(#fire)"/>' for i, (u, d) in enumerate(zip(up, down)))
    return ('<linearGradient id="fire" gradientUnits="userSpaceOnUse" x1="0" y1="150" x2="0" y2="880"><stop offset="0" stop-color="#ffe27a"/><stop offset=".45" stop-color="#ff8a1f"/><stop offset="1" stop-color="#e0350b"/></linearGradient>'
            + grad("bg", (0, "#5a1d05"), (1, "#120503"), way=".5 .7 .75", kind="radial") + GLOW,
            full("url(#bg)") + f'<g filter="url(#glow)" opacity=".65">{bars}</g>{bars}')


def studio():
    ticks = ""
    for i in range(11):
        a = math.radians(-140 + i * 10)
        a = math.radians(-145 + i * 11)
        r1, r2 = 400, 450 if i % 5 else 475
        color = "#c8352b" if i > 7 else "#2b2d33"
        ticks += f'<line x1="{512 + r1 * math.cos(a):.0f}" y1="{800 + r1 * math.sin(a):.0f}" x2="{512 + r2 * math.cos(a):.0f}" y2="{800 + r2 * math.sin(a):.0f}" stroke="{color}" stroke-width="16" stroke-linecap="round"/>'
    def arc(a, b, color, w):
        p = [f"{512 + 400 * math.cos(math.radians(x)):.0f} {800 + 400 * math.sin(math.radians(x)):.0f}" for x in (a, b)]
        return f'<path d="M{p[0]} A400 400 0 0 1 {p[1]}" fill="none" stroke="{color}" stroke-width="{w}"/>'
    a = math.radians(-62)
    return (grad("bg", (0, "#f3f4f6"), (.5, "#c9ccd2"), (1, "#9a9ea7")) + grad("face", (0, "#fff8e2"), (1, "#f0dfae")) + SHADOW
            + '<clipPath id="win"><rect x="112" y="212" width="800" height="600" rx="70"/></clipPath>',
            full("url(#bg)") + '<rect x="84" y="184" width="856" height="656" rx="96" fill="#2b2d33" filter="url(#shadow)"/><rect x="112" y="212" width="800" height="600" rx="70" fill="url(#face)"/>'
            + '<g clip-path="url(#win)">' + arc(-145, -68, "#2b2d33", 12) + arc(-68, -35, "#c8352b", 26) + ticks
            + f'<line x1="512" y1="830" x2="{512 + 455 * math.cos(a):.0f}" y2="{830 + 455 * math.sin(a):.0f}" stroke="#15161a" stroke-width="18" stroke-linecap="round"/>'
            + '<circle cx="512" cy="840" r="110" fill="#2b2d33"/></g>' + play(505, 655, 58, "#2b2d33"))


def photocopy():
    ink = ""
    for row in range(26):
        for col in range(26):
            x, y = col * 42 + (21 if row % 2 else 0), row * 42
            r = max(0, 23 * (y / 1024) ** 1.4)
            if r > 1.5: ink += f'<circle cx="{x}" cy="{y}" r="{r:.1f}"/>'
    return ("", full("#f4f2ec") + f'<g fill="#111">{ink}</g>'
            + '<g transform="rotate(-7 512 500)"><path d="M170 215 L402 196 L640 214 L858 190 L872 470 L852 806 L600 790 L380 816 L158 796 L176 500 Z" fill="#0c0c0c"/>'
            + play(480, 505, 205, "#f4f2ec") + '</g><g transform="rotate(5 512 180)"><rect x="352" y="120" width="320" height="104" fill="#fff" stroke="#111" stroke-width="8"/>'
            + "".join(f'<rect x="{382 + i * 30}" y="{172 - h // 2}" width="16" height="{h}" fill="#111"/>' for i, h in enumerate([24, 52, 70, 38, 62, 28, 56, 34, 18])) + "</g>")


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
    return (grad("bg", (0, "#3a1c71"), (1, "#0b486b"), way="0 0 1 1") + grad("pane", (0, "#fff", .5), (.5, "#fff", .16), (1, "#fff", .3), way="0 0 1 1")
            + grad("rim", (0, "#fff", .95), (.5, "#fff", .15), (1, "#fff", .7), way="0 0 1 1") + BLUR + SHADOW,
            full("url(#bg)") + '<g filter="url(#blur)"><circle cx="230" cy="250" r="240" fill="#ff5ea8"/><circle cx="830" cy="300" r="230" fill="#4fd3ff"/><circle cx="760" cy="850" r="260" fill="#7c5cff"/><circle cx="210" cy="850" r="230" fill="#ffb347"/></g>'
            + '<rect x="172" y="172" width="680" height="680" rx="230" fill="url(#pane)" stroke="url(#rim)" stroke-width="14" filter="url(#shadow)"/>'
            + '<path d="M250 420 Q270 250 440 235 Q620 225 700 245 Q420 270 250 420 Z" fill="#fff" opacity=".35"/>' + play(490, 520, 165, "#fff"))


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
    # A play button off so fast that it leaves a cloud of dust.
    cloud = [(300, 690, 120), (190, 735, 86), (420, 735, 92), (112, 778, 52), (505, 780, 50)]
    return (grad("bg", (0, "#ffb02e"), (.55, "#ff6a13"), (1, "#f23c0a")) + SHADOW + grad("ball", (0, "#fff"), (1, "#ffe3cc")),
            full("url(#bg)") + '<g opacity=".95">' + "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="#fff"/>' for x, y, r in cloud) + '<rect x="112" y="730" width="393" height="100" fill="#fff"/></g>'
            + streaks([(80, 330, 230, 40), (150, 430, 150, 40), (60, 530, 220, 40)])
            + '<g filter="url(#shadow)"><circle cx="630" cy="440" r="280" fill="url(#ball)"/></g>' + play(612, 440, 135, "#ff5a0d"))


def fastnote():
    # A pair of notes on wheels, leaning into the corner.
    return (grad("bg", (0, "#ff7eb0"), (.5, "#fb3f6c"), (1, "#c81e4e")) + SHADOW,
            full("url(#bg)") + streaks([(70, 400, 170, 36), (110, 500, 130, 36), (50, 600, 150, 36)])
            + '<g transform="translate(70 0) skewX(-12) translate(130 0)" filter="url(#shadow)"><path d="M370 300 L760 215 V330 L370 415 Z" fill="#fff" stroke="#fff" stroke-width="30" stroke-linejoin="round"/>'
            + '<rect x="355" y="300" width="62" height="430" rx="20" fill="#fff"/><rect x="713" y="230" width="62" height="430" rx="20" fill="#fff"/></g>'
            + "".join(f'<g filter="url(#shadow)"><circle cx="{x}" cy="{y}" r="122" fill="#fff"/></g><circle cx="{x}" cy="{y}" r="68" fill="#c81e4e"/>' + play(x - 4, y, 32, "#fff") for x, y in [(370, 750), (730, 680)]))


def streak():
    return (grad("bg", (0, "#ffffff"), (1, "#dff5e6")) + grad("ball", (0, "#43e97b"), (1, "#0fa94c")) + SHADOW,
            full("url(#bg)") + '<g transform="rotate(-14 512 512)">' + streaks([(-60, 330, 420, 58), (40, 440, 320, 58), (-40, 550, 380, 58), (110, 660, 330, 58)], "url(#ball)")
            + '<circle cx="620" cy="520" r="300" fill="url(#ball)" filter="url(#shadow)"/>' + play(600, 520, 145, "#fff") + "</g>")


def cassette():
    def reel(x):
        teeth = "".join(f'<rect x="{x - 9}" y="446" width="18" height="34" rx="6" fill="#f7efdc" transform="rotate({i * 60} {x} 512)"/>' for i in range(6))
        return f'<circle cx="{x}" cy="512" r="86" fill="#f7efdc"/><circle cx="{x}" cy="512" r="66" fill="#26323f"/>{teeth}'
    return (grad("bg", (0, "#2ec4b6"), (1, "#127a86")) + SHADOW,
            full("url(#bg)") + '<rect x="112" y="232" width="800" height="560" rx="60" fill="#26323f" filter="url(#shadow)"/><rect x="168" y="286" width="688" height="372" rx="30" fill="#f7efdc"/>'
            + "".join(f'<rect x="168" y="{y}" width="688" height="34" fill="{c}"/>' for y, c in [(556, "#ff6b5e"), (590, "#ffb84d"), (624, "#2ec4b6")])
            + '<rect x="196" y="312" width="632" height="52" rx="10" fill="#fff"/>' + '<rect x="270" y="404" width="484" height="216" rx="108" fill="#26323f"/>' + reel(384) + reel(640) + play(507, 512, 34, "#ffb84d")
            + '<path d="M290 792 L330 690 H694 L734 792 Z" fill="#3b4a5a"/><circle cx="400" cy="745" r="17" fill="#17202a"/><circle cx="624" cy="745" r="17" fill="#17202a"/>')


def pixel():
    art = ["................", "....########....", "..##++++++++##..", "..#++++++++++#..", ".#++++o+++++++#.", ".#++++ooo+++++#.", ".#++++ooooo+++#.", ".#++++oooooo++#.", ".#++++oooooo++#.", ".#++++ooooo+++#.", ".#++++ooo+++++#.", ".#++++o+++++++#.", "..#----------#..", "..##--------##..", "....########....", "................"]
    color = {"#": "#0b3d2a", "+": "#2be07a", "-": "#17a957", "o": "#ffffff"}
    out = "".join(f'<rect x="{x * 64}" y="{y * 64}" width="64" height="64" fill="{color[c]}"/>' for y, row in enumerate(art) for x, c in enumerate(row) if c != ".")
    return ("", full("#1b1440") + "".join(f'<rect x="{x * 64}" y="{y * 64}" width="64" height="64" fill="{c}"/>' for x, y, c in [(1, 1, "#ffd84d"), (14, 2, "#ff5ea8"), (1, 13, "#ff5ea8"), (14, 14, "#ffd84d"), (13, 0, "#6fd3ff"), (0, 6, "#6fd3ff")]) + out)


def neon():
    tri = '<polygon points="430,352 430,672 706,512" fill="none" stroke="{c}" stroke-width="{w}" stroke-linejoin="round"/>'
    ring = '<circle cx="512" cy="512" r="330" fill="none" stroke="{c}" stroke-width="{w}" stroke-dasharray="1930 143" stroke-dashoffset="-60" stroke-linecap="round"/>'
    bricks = "".join(f'<rect x="{x * 176 - (88 if y % 2 else 0) + 4}" y="{y * 86 + 4}" width="168" height="78" rx="6" fill="#1c1230"/>' for y in range(12) for x in range(7))
    return (GLOW, full("#0e0819") + bricks + '<g filter="url(#glow)">' + ring.format(c="#ff2fa8", w=54) + tri.format(c="#21e6ff", w=50) + "</g>"
            + ring.format(c="#ff2fa8", w=30) + ring.format(c="#ffd9ef", w=11) + tri.format(c="#21e6ff", w=28) + tri.format(c="#dcfbff", w=10))


def christmas():
    return (grad("bg", (0, "#1f7a4d"), (1, "#07301d"), way=".5 .4 .8", kind="radial") + grad("ball", (0, "#ff7a70"), (.45, "#e0262f"), (1, "#7d0712"), way=".35 .3 .8", kind="radial")
            + grad("gold", (0, "#ffeaa3"), (1, "#d79a22")) + SHADOW,
            full("url(#bg)") + dots(60, 12, low=5, high=14) + '<rect x="507" y="-10" width="10" height="190" fill="#ffeaa3"/><circle cx="512" cy="190" r="36" fill="none" stroke="url(#gold)" stroke-width="16"/>'
            + '<circle cx="512" cy="590" r="340" fill="url(#ball)" filter="url(#shadow)"/><rect x="432" y="212" width="160" height="70" rx="16" fill="url(#gold)"/>'
            + '<ellipse cx="365" cy="425" rx="95" ry="52" fill="#fff" opacity=".35" transform="rotate(-42 365 425)"/>' + play(492, 600, 145, "#fff"))


def newyear():
    def burst(x, y, r, c, n):
        out = ""
        for i in range(n):
            a = 2 * math.pi * i / n
            out += f'<line x1="{x + r * .42 * math.cos(a):.0f}" y1="{y + r * .42 * math.sin(a):.0f}" x2="{x + r * .86 * math.cos(a):.0f}" y2="{y + r * .86 * math.sin(a):.0f}" stroke="{c}" stroke-width="{r * .055:.0f}" stroke-linecap="round"/><circle cx="{x + r * math.cos(a):.0f}" cy="{y + r * math.sin(a):.0f}" r="{r * .05:.0f}" fill="{c}"/>'
        return out
    art = burst(512, 500, 340, "#ffd35c", 14) + burst(170, 180, 125, "#ff6fae", 10) + burst(866, 190, 120, "#6fe0ff", 10) + burst(858, 850, 125, "#b78bff", 10) + burst(165, 852, 120, "#7dffa8", 10)
    return (grad("bg", (0, "#17184a"), (1, "#06061a")) + GLOW, full("url(#bg)") + dots(30, 9, high=5) + f'<g filter="url(#glow)" opacity=".6">{art}</g>{art}' + play(498, 500, 105, "#fff"))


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
            + '</g><circle cx="512" cy="505" r="118" fill="#fbf3cf"/>' + play(502, 505, 56, "#138a45"))


def easter():
    wave = "".join(f'<rect x="{212 + i * 50}" y="{530 - h // 2}" width="30" height="{h}" rx="15" fill="#fff"/>' for i, h in enumerate([60, 120, 190, 110, 210, 260, 170, 230, 130, 190, 90, 60]))
    zig = lambda y, c: f'<polyline points="{" ".join(f"{150 + i * 60},{y + (28 if i % 2 else -28)}" for i in range(14))}" fill="none" stroke="{c}" stroke-width="26" stroke-linejoin="round"/>'
    egg = "M512 108 C700 108 842 400 842 600 C842 800 700 924 512 924 C324 924 182 800 182 600 C182 400 324 108 512 108 Z"
    return (grad("bg", (0, "#c9f0ff"), (1, "#d9f7c8")) + grad("egg", (0, "#c69bff"), (1, "#8f6bf0")) + SHADOW + f'<clipPath id="egg-shape"><path d="{egg}"/></clipPath>',
            full("url(#bg)") + f'<path d="{egg}" fill="url(#egg)" filter="url(#shadow)"/><g clip-path="url(#egg-shape)">' + zig(330, "#ffe27a") + zig(740, "#8df0c8")
            + "".join(f'<circle cx="{x}" cy="{y}" r="22" fill="#ff9ec7"/>' for x, y in [(440, 230), (512, 215), (584, 230), (330, 840), (430, 850), (512, 855), (594, 850), (694, 840)]) + wave + "</g>")


def halloween():
    lobes = "".join(f'<ellipse cx="{x}" cy="570" rx="{rx}" ry="330" fill="url(#skin)" stroke="#a63d05" stroke-width="10"/>' for x, rx in [(270, 190), (754, 190), (385, 190), (639, 190), (512, 190)])
    light = 'fill="url(#light)" stroke="url(#light)" stroke-width="26" stroke-linejoin="round"'
    face = f'<polygon points="312,410 312,540 424,475" {light}/><polygon points="600,410 600,540 712,475" {light}/><path d="M270 640 L360 675 L400 640 L450 690 L512 650 L574 690 L624 640 L664 675 L754 640 Q700 810 512 815 Q324 810 270 640 Z" {light}/>'
    return (grad("bg", (0, "#4a2380"), (1, "#140826")) + grad("skin", (0, "#ffa13d"), (1, "#e05a0a")) + '<linearGradient id="light" gradientUnits="userSpaceOnUse" x1="0" y1="400" x2="0" y2="820"><stop offset="0" stop-color="#fff3a0"/><stop offset="1" stop-color="#ffc21f"/></linearGradient>' + GLOW,
            full("url(#bg)") + '<circle cx="790" cy="200" r="120" fill="#fff0b8" opacity=".9"/><path d="M490 270 Q480 150 590 110 L630 170 Q555 200 560 280 Z" fill="#3f8a34"/>' + lobes + f'<g filter="url(#glow)" opacity=".7">{face}</g>{face}')


ART = {"Midnight": midnight, "Ember": ember, "Studio": studio, "Photocopy": photocopy, "Velvet": velvet, "Glass": glass, "Disc": disc,
       "Streak": streak, "Puff": puff, "FastNote": fastnote, "Cassette": cassette, "Pixel": pixel, "Neon": neon,
       "Christmas": christmas, "NewYear": newyear, "Valentine": valentine, "Lunar": lunar, "Clover": clover, "Easter": easter, "Halloween": halloween}


def page(name):
    defs, body = ART[name]()
    return ('<!doctype html><meta charset="utf-8"><style>html,body{margin:0;background:#000}svg{display:block}</style>'
            f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024"><defs>{defs}</defs>{body}</svg>')
