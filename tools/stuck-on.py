"""The main thread's own path in a `sample` report: what the app is stuck on.
python3 tools/stuck-on.py REPORT  (says nothing when it's only resting)."""
import re
import sys

lines, on = [], False
for line in open(sys.argv[1], errors="replace"):
    if re.match(r"\s+\d+ Thread_", line):
        if on: break
        on = "main-thread" in line or "Main Thread" in line
    if on and (m := re.match(r"([\s+!:|]*)(\d+) (.+)", line)):
        lines.append((len(m[1]), int(m[2]), re.sub(r"\s+\[0x.*|\s+\+ \d+(?=\s|$)", "", m[3]).strip()))
if lines:
    path, at = [lines[0]], 0
    while True:
        deep, best = path[-1][0], None
        for i in range(at + 1, len(lines)):
            if lines[i][0] <= deep: break
            if best is None or lines[i][0] < lines[best][0] or lines[i][0] == lines[best][0] and lines[i][1] > lines[best][1]: best = i
        if best is None: break
        path.append(lines[best]); at = best
    if not any("CFRunLoopServiceMachPort" in p[2] for p in path):
        print(f"STUCK main thread, {path[-1][1]} of {path[0][1]} looks:")
        for _, n, what in path[-70:]: print("STUCK ", n, what[:170])
