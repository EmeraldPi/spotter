#!/usr/bin/env python3
"""Audit `idb ui describe-all` JSON (stdin) for unlabeled, zero-size and off-screen interactive elements.

usage: ax-audit.py [--bounds] [--strict] [--top-band <pt, default 120>] < describe-all.json

Prints UNLABELED / ZEROSIZE / OFFSCREEN lines (exit 1 if any) and informational ACTIONS lines.
"""
import json
import sys

EPS = 0.5
INTERACTIVE_TYPES = {"Button", "Link", "Toggle", "Slider", "TextField", "SearchField"}
BAR_LABELS = {"Games", "Multiview", "Sources", "Settings", "Search", "Today", "Tomorrow",
              "Grid", "Focus", "Stop All", "Back"}


def frame_of(el):
    f = el.get("frame") or {}
    return (float(f.get("x", 0)), float(f.get("y", 0)), float(f.get("width", 0)), float(f.get("height", 0)))


def fmt(fr):
    return "{%g,%g,%g,%g}" % fr


def inside(fr, app):
    ax, ay, aw, ah = app
    x, y, w, h = fr
    return (x >= ax - EPS and y >= ay - EPS and x + w <= ax + aw + EPS and y + h <= ay + ah + EPS)


def main(argv):
    bounds = "--bounds" in argv
    strict = "--strict" in argv
    top_band = 120.0
    if "--top-band" in argv:
        top_band = float(argv[argv.index("--top-band") + 1])
    elements = json.load(sys.stdin)
    app = next((frame_of(e) for e in elements if e.get("type") == "Application"), (0, 0, 402, 874))
    problems = []
    content = []
    for el in elements:
        kind = el.get("type") or ""
        actions = el.get("custom_actions") or []
        if kind == "Application":
            continue
        if kind not in INTERACTIVE_TYPES and not actions:
            continue
        label = (el.get("AXLabel") or "").strip()
        fr = frame_of(el)
        if not label:
            problems.append("UNLABELED %s %s" % (kind, fmt(fr)))
        if actions:
            print("ACTIONS %s: %s" % (label or "<none>", ", ".join(actions)))
        if not bounds and not strict:
            continue
        if fr[2] <= 0 or fr[3] <= 0:
            problems.append("ZEROSIZE %s %s" % (label, fmt(fr)))
            continue
        in_top = fr[1] >= app[1] - EPS and fr[1] + fr[3] <= app[1] + top_band + EPS
        if strict or label in BAR_LABELS or in_top:
            if not inside(fr, app):
                problems.append("OFFSCREEN bar %s %s" % (label, fmt(fr)))
        else:
            content.append((label, fr))
    # Content: vertical overflow is scrolling; only left overflow and row starts are checked.
    rows = []
    for label, fr in sorted(content, key=lambda c: (c[1][1], c[1][0])):
        if fr[0] < app[0] - EPS:
            problems.append("OFFSCREEN left %s %s" % (label, fmt(fr)))
            continue
        for row in rows:
            if fr[1] < row["maxy"] - EPS and fr[1] + fr[3] > row["miny"] + EPS:
                row["items"].append((label, fr))
                row["miny"] = min(row["miny"], fr[1])
                row["maxy"] = max(row["maxy"], fr[1] + fr[3])
                break
        else:
            rows.append({"miny": fr[1], "maxy": fr[1] + fr[3], "items": [(label, fr)]})
    for row in rows:
        label, fr = min(row["items"], key=lambda c: c[1][0])
        if fr[0] + fr[2] > app[0] + app[2] + EPS:
            problems.append("OFFSCREEN row-start %s %s" % (label, fmt(fr)))
    for line in problems:
        print(line)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
