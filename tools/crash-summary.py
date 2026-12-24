"""Prints what an .ips crash report says: why, and where the crashing thread was."""
import json, sys

for path in sys.argv[1:]:
    text = open(path, encoding="utf-8", errors="replace").read()
    head, _, body = text.partition("\n")
    try:
        report = json.loads(body)
    except ValueError:
        print(path, "isn't a crash report this can read"); continue
    print("==", path, json.loads(head).get("timestamp", ""))
    for key in ("exception", "termination", "vmRegionInfo", "asi", "faultingThread"):
        if key in report: print(f"{key}: {str(report[key])[:700]}")
    images = report.get("usedImages", [])
    def show(frames):
        # A thread that ran out of stack has hundreds of the same few frames.
        for n, f in enumerate(frames):
            if 45 <= n < len(frames) - 25: continue
            name = images[f["imageIndex"]].get("name", "?") if f.get("imageIndex", -1) < len(images) else "?"
            print(f"  {n:3} {name} {f.get('symbol', hex(f.get('imageOffset', 0)))} +{f.get('symbolLocation', 0)} {f.get('sourceFile', '')}:{f.get('sourceLine', '')}")
    for i, t in enumerate(report.get("threads", [])):
        if t.get("triggered") or i == report.get("faultingThread"):
            print(f"thread {i} {t.get('name', t.get('queue', ''))}, {len(t['frames'])} frames"); show(t["frames"])
    if report.get("lastExceptionBacktrace"):
        print("last exception:"); show(report["lastExceptionBacktrace"])
