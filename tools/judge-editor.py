"""The judges' kit for the theme editor (see judge-editor.md).

    python tools/judge-editor.py OUT PICTURES

Copies the editor's pictures and writes options.txt: every option by tray, in
the words the app uses, read from the source so it can't go stale.
"""
import pathlib, re, shutil, sys

SOURCE = "\n".join(p.read_text(encoding="utf-8") for p in sorted(pathlib.Path("Sources").glob("*.swift")))


def names(enum):
    """The choices of a Swift enum, as shown."""
    start = SOURCE.index(f"enum {enum}:")
    body = SOURCE[start:start + 2500]
    body = body[:body.find("\n}") if "\n}" in body else None]
    body = re.split(r"var (?:icon|symbol|file|scale)", body)[0]
    found = re.findall(r'case (?:\.\w+(?:, )?)+: (?:return )?"([^"]+)"', body)
    # A one-line switch also names the symbols: those aren't shown as words.
    return [n for n in found or re.findall(r'"([^"]+)"', body) if n[0].isupper()]


def options(block):
    out = []
    pattern = (r'choices\("([^"]+)", (\w+)\.self|(?:extras|switches)\("([^"]+)"|rare\("([^"]+)"|(?:toggle|pageToggle)\("([^"]+)", "([^"]+)"|SwatchRow\(label: "([^"]+)"'
               r'|(?:label: |layoutChip\()"([^"]+)", (?:id:|")|ForEach\((\w+)\.allCases\)|Label\("([^"]+)"|slider\("([^"]+)", "[^"]+", "[^"]+"|Button\("([^"]+)", role')
    for m in re.finditer(pattern, block):
        title, enum, group, rare, toggle, note, swatch, chip, every, label, spoken, button = m.groups()
        if title: out.append(f"{title}, one of: {', '.join(names(enum))}")
        elif group: out.append(f"({group}:)")
        elif rare: out.append(f"--- behind this tray's \"More options\" row: {rare}:")
        elif toggle: out.append(f"{toggle}: {note} (on or off)")
        elif swatch: out.append(f"{swatch}: a row of ready colours and a colour picker")
        elif every: out.append(f"One of: {', '.join(names(every))}")
        elif chip or label or button: out.append(f"{chip or label or button} (on or off)" if chip else (label or button))
        elif spoken and spoken not in ("More",): out.append(f"{spoken} (a control of its own)")
    return list(dict.fromkeys(out))


def main():
    out, pictures = map(pathlib.Path, sys.argv[1:3])
    out.mkdir(parents=True, exist_ok=True)
    text = pathlib.Path("Sources/ThemeEditor.swift").read_text(encoding="utf-8")
    titles = dict(re.findall(r'case \.(\w+): "([^"]+)"', text[text.index("enum EditorTool"):].split("var icon")[0]))
    tray = text[text.index("private var tray:"):text.index("    /// An option kept as a name")]
    lines = ["Every option in the theme editor, by tray (the row of icons under the picture).", "",
             "Touch a part of the picture and its tray opens, with the steps for that part first, always in the same row right under the icons:",
             "  - Cover: Size - +, Tilt left/right",
             "  - Title: Size - +, Tilt left/right, then ways to jump to Place, All text",
             "  - Timeline: Move up/down, Hide",
             "  - Buttons: Size - +, Move up/down",
             "  - A sticker: Size - +, Tilt left/right, Remove",
             "Undo and Redo, up to 60 steps.", ""]
    for part in re.split(r"\n        case \.", tray)[1:]:
        tool = part.split(":")[0]
        found = options(part)
        if tool == "start": found = ["Two big buttons side by side: Your photo, and Surprise me (a whole new look with every tap, for any theme, with or without a photo)", "Once you have mixed: the last five mixes in a row to go back to; and locks for Colours, Letters, Cover, Timeline, Buttons, Stickers: what is locked stays as you have it in the next mix", "Your photo: a theme made from a photo of yours; the next screen shows the player with it: drag or pinch it, pick a mood, slide Darker (it dims the room round whoever is in the photo and behind the words, never them: in Cosy night the room gets the lamp's light and they keep their own colours, in Soft only the room is out of focus), then Use this; or Change more for everything here. A face or a pet in the photo is kept in view", "With a photo, moods made of it: " + ", ".join(re.findall(r'PhotoMood\(id: "\w+", name: "([^"]+)"', SOURCE)),
                                       "In that step, one tap each: Surprise me (a new tasteful mix of print, colours, letters, timeline, buttons and shapes, the photo in another place each time (whole screen, a taped print, cut out on a flat page, the top half, a circle), in prints and colours that go with the mood you picked, no shape over the face; the last four stay in the row to choose from), the song's cover, shown if you want it, a lamp's light (it brightens the room, black stays black), a shining moon with stars, Paws, Hearts; with the lamp on, a slider turns it down or up; the lamp's light, the moon and each star, paw or heart can be dragged where you want it", "With a photo: a Darker slider, Move and zoom, Hide the cover, Remove, Another photo every day (up to seven photos of yours take turns, each in its own place), and How it lies: Whole screen, Taped print, Cut out (whoever is in it on a flat page with a big circle behind), Top half, Circle",
                                       "A finished look, then change its colours, cover or letters: " + ", ".join(re.findall(r'StarterLook\(id: "\w+", name: "([^"]+)"', SOURCE)), "Any ready theme"]
        if tool == "colours":
            start = SOURCE.index("enum ColourPart")
            named = [re.findall(r'case \.\w+: "([^"]+)"', half) for half in SOURCE[start:].split("var key:")[0].split("var paints")]
            found = [f"{n} ({p}): from the cover, any colour, or a row of ready ones" for n, p in zip(*named)]
            found.append("Ready sets: " + ", ".join(re.findall(r'Palette\(name: "([^"]+)", background: "', SOURCE)))
        if tool == "background": found.insert(1, "Your photo: the same step as in Start; with a photo on, Another photo keeps your colours; a Darker slider, Move and zoom (with Put it back), Remove")
        if tool == "title":
            at = next(i for i, f in enumerate(found) if "Letters everywhere else" in f)
            found[at] = "Letters everywhere else, one of: Plain, Rounded, Book, Code, Narrow, Wide"
            # The same choices as the titles', so they were taken for a repeat.
            at = next(i for i, f in enumerate(found) if "Letters of the artist" in f)
            found[at] = "Letters of the artist's name, one of: the same as for titles"
        if tool == "layers":
            shapes = SOURCE[SOURCE.index("enum LayerShape"):].split("/// How high")[0]
            found = ["Add up to 12: " + ", ".join(re.findall(r'case \.\w+: "([^"]+)"', shapes)),
                     "Song title, Artist: what's playing, set like a poster in one to four lines that fill a block; drag, turn, stretch, any size from tiny to past the edges, in letters of its own; it takes the place of the usual title",
                     "Song title, Artist, their lettering: straight or bent in an Arch, Bulge, Wave or Uphill; Outline; 3D block (the letters stand off the page, its side to the right or left and in any colour); sliders for the room Between letters and Between lines", "Glow: soft light, as from a lamp", "Each: Overprint, mixes with what's under it like ink; a cut-out also in One colour", "Cut-out: pick a photo of yours, and the person, pet or thing in it is laid on the theme without the rest of the photo",
                     "Each: its tools in tabs of their own: Letters, Bend 3D, Size and turn, Colour, More; drag it in the picture; Size, Turn, Strength and (bars, blocks, circles) Height sliders; a colour of the theme or any other; what the words say and in which letters; a white edge like a sticker",
                     "Each: On top (over the cover and the buttons, which still work), On every page; Forward, Back, Copy, Remove",
                     "Ready sets: " + ", ".join(re.findall(r'LayerSet\(id: "\w+", name: "([^"]+)"', SOURCE))]
        if tool == "buttons": found += ["Drag the buttons up or down in the picture, even over the cover", "Drag them sideways, or pick Left, Middle, Right: Play sits at that side of its row, back and next beside it, shuffle and repeat at the other"]
        if tool == "seek": found.append("Drag the timeline up or down in the picture, even over the cover")
        if tool in ("colours", "cover", "title", "seek", "buttons"): found.insert(0, "At the top: four ideas for this part alone, shown on your own theme (other colours, covers, letters, timelines or buttons), and More for the next four")
        if tool == "title": found.insert(4, "Bend the title, right here: Straight, Arch, Bulge, Wave, Uphill; then 3D block (its side in any colour, to the right or left), Outline, Between letters, Between lines")
        if tool == "title": found.insert(3, "Whole page (beside those sizes): the title as big as the page, opens it in Stickers")
        if tool == "title": found = [f for f in found if f != "Whole page (on or off)"]
        found = ["Play button, one of: White circle, Big circle, Symbol only, Square, Ring, Words (BACK, PLAY and NEXT in the letters of the titles), Record (a small record with a coloured label)" if f == "(Play button:)" else f.replace(", Chrome", "") for f in found]
        if tool == "cover": found += ["Size goes from small to past the edges of the screen", "Printed in, one of: " + ", ".join(n for n in names("CoverInk") if "ords" not in n)]
        if tool in ("title", "cover"): found.append("Drag the title, or a cover made smaller, in the picture to move it")
        lines += [titles[tool].upper()] + [f"  - {o}" for o in found] + [""]
    maker = pathlib.Path("Sources/ThemeMaker.swift").read_text(encoding="utf-8")
    first = ["THE SIMPLE MAKER (what New theme opens; pictures maker-1 to maker-9)",
             "  One question at a time. A phone in the middle changes at every touch; below it big pictures to tap, then Back, Surprise me and Next.",
             "  A row of small round buttons shows the steps and jumps to any of them. Undo on the left, All tools on the right.",
             "  - Pick a look to start: Your photo (you, a pet, a place), then finished looks (" + ", ".join(re.findall(r'StarterLook\(id: "\w+", name: "([^"]+)"', SOURCE)) + "), then any ready theme",
             "  - Which colours? Your own (any colour you pick), then ready sets as big swatches; with a photo, its own colours first",
             "  - Which cover? " + ", ".join(re.findall(r'cover\("\w+", "([^"]+)"\)', maker)) + " (with a photo behind, the step asks which shape the photo takes instead, and Add photo there gives up to seven photos that take turns, one a day)",
             "  - Which letters? Plain and twelve kinds, each written out in its own letters; above them smaller, bigger, and Straight, 3D (big block letters over a smaller cover), Arch, Bulge, Wave, Uphill",
             "  - Add some stickers? None, or a ready set of stickers: " + ", ".join(re.findall(r'LayerSet\(id: "\w+", name: "([^"]+)"', SOURCE)),
             "             a picked set can be dragged on the phone; smaller, bigger, turn and remove sit above the choices; also there: Your words (type a name or a joke, it becomes a sticker), Lamp, Moon, Paws, Hearts; your words, these and a bent or 3D title stay when you take another set",
             "  - Which timeline? Line, Waveform, Mirrored wave, Blocks, Beads (Round the disc, with a record or CD)",
             "  - Which buttons? White circle, Big circle, Symbol only, Square, Ring, Words, Record",
             "  - Name and Save. The phone shows the theme on Playing, Library, Album or Home first; or Try it in the app",
             "  - Surprise me: a whole new look on the first step; on the others, another choice for that step alone",
             "  - Your photo opens a step of its own (pictures maker-p1 to p4, photo-step-*). In the maker its big button says Next; opened from All tools the same step says Use this and has Change more",
             "  - As it was: the first picture whenever a step found something finer than its own choices",
             "", "ALL TOOLS (behind the button of that name, on the same theme; Simple goes back; it opens where you left off; pictures editor-*)", ""]
    lines = first + lines
    (out / "options.txt").write_text("\n".join(lines), encoding="utf-8")
    copied = 0
    for picture in sorted(pictures.rglob("*.png")):
        name = re.search(r"(maker-p?\d-[\w-]+|editor-\w[\w-]*|theme-list|full-size|copy-to-edit|mood-\w+|photo-theme|photo-no-cover|photo-form-\w+|photo-with-cover|photo-soul|photo-full|look-\w+|title-arch|photo-days|title-poster|photo-place|photo-step-[\w-]+|photo-move|title-on-cover|made-[\w-]+)\.png$", picture.name)
        if name:
            shutil.copyfile(picture, out / f"{name.group(1)}.png")
            copied += 1
    print(f"{copied} pictures, {sum(l.startswith('  -') for l in lines)} options in {out}")


if __name__ == "__main__":
    main()
