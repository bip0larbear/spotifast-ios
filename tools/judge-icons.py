"""Unnamed pictures of the app icons for a blind check, at Home Screen size.

    python tools/judge-icons.py OUT [seed] [Name...]

Writes OUT/sheet-1.png and on (12 icons each, numbered, in a random order) and
OUT/names.txt, which a judge opens only after writing down what they saw.
Every icon needs at least two judges, and passes only if all of them pass it:

1. Told in one look, about a second, at this size. "Probably a..." is a fail.
2. Nothing muddy, tiny, cramped, cut off, crooked or stray at this size.
3. It matches its name once the name is shown.
4. A picky person scrolling the list would be glad to have it.
5. It can't be taken for a company's logo.
"""
import base64, pathlib, random, re, subprocess, sys, tempfile

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import importlib
ASSETS = pathlib.Path("Sources/Assets.xcassets")


def main():
    out = pathlib.Path(sys.argv[1]).absolute()
    seed = sys.argv[2] if len(sys.argv) > 2 else "1"
    browser = importlib.import_module("make-icons").browser()
    label = {}
    source = pathlib.Path("Sources/AppIconView.swift").read_text(encoding="utf-8")
    for case, raw in re.findall(r'(\w+) = "(\w+)"', source.split("var id:")[0]): label[case] = raw
    shown = {label[c]: n for c, n in re.findall(r'case \.(\w+): "([^"]+)"', source.split("var file:")[0]) if c in label}
    names = sys.argv[3:] or sorted(p.name[12:-9] for p in ASSETS.glob("IconPreview-*.imageset"))
    random.Random(seed).shuffle(names)
    out.mkdir(parents=True, exist_ok=True)
    for k in range(0, len(names), 12):
        cells = "".join(f'<div><img src="data:image/png;base64,{base64.b64encode((ASSETS / f"IconPreview-{n}.imageset/preview.png").read_bytes()).decode()}">{i}</div>'
                        for i, n in enumerate(names[k:k + 12], k + 1))
        html = ('<meta charset="utf-8"><style>body{margin:24px;display:grid;grid-template-columns:repeat(4,120px);gap:18px 40px;background:#8f98a8;'
                f'font:15px sans-serif;text-align:center}}img{{display:block;width:120px;height:120px;border-radius:27px;margin-bottom:3px}}</style>{cells}')
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder:
            page = pathlib.Path(folder, "sheet.html")
            page.write_text(html, encoding="utf-8")
            subprocess.run([browser, "--headless", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1", f"--user-data-dir={folder}/profile",
                            "--window-size=650,540", f"--screenshot={out / f'sheet-{k // 12 + 1}.png'}", page.as_uri()], check=True, capture_output=True, timeout=60)
    (out / "names.txt").write_text("\n".join(f"{i} {shown.get(n, n)}" for i, n in enumerate(names, 1)) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
