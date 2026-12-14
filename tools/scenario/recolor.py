"""Give neighbouring nations colours you can tell apart.

The modern scenario hashed each country code to a hue, so China, Russia,
Mongolia, India and North Korea all came out the same violet. This pass walks
the nations from largest to smallest and gives each the palette colour that is
furthest (in CIELAB) from every neighbour already coloured, leaning toward the
nation's old hue when the choice is close.

Usage: python3 tools/scenario/recolor.py            (rewrites data/scenarios/*.json)
       recolor(nations, provinces, curated=False)    (from build_scenarios.py)

With curated=True (the ancient scenario, whose colours were picked by hand) a
nation keeps its colour unless it sits too close to a larger neighbour.
"""
import colorsys
import json
import math
import os

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
MIN_DE = 22.0   # below this two neighbours read as one country on the painted map


def _lab(hexstr):
    r, g, b = (int(hexstr[i:i + 2], 16) / 255.0 for i in (1, 3, 5))

    def lin(c):
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = lin(r), lin(g), lin(b)
    x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047
    y = 0.2126 * r + 0.7152 * g + 0.0722 * b
    z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883

    def f(t):
        return t ** (1 / 3) if t > 0.008856 else 7.787 * t + 16 / 116
    fx, fy, fz = f(x), f(y), f(z)
    return 116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)


def _de(a, b):
    return math.dist(_lab(a), _lab(b))


def _hue(hexstr):
    r, g, b = (int(hexstr[i:i + 2], 16) / 255.0 for i in (1, 3, 5))
    return colorsys.rgb_to_hsv(r, g, b)[0]


def palette():
    out = []
    for i in range(20):
        h = i / 20.0
        for s, v in ((0.46, 0.76), (0.40, 0.60), (0.30, 0.86)):
            r, g, b = colorsys.hsv_to_rgb(h, s, v)
            out.append("#%02x%02x%02x" % (round(r * 255), round(g * 255), round(b * 255)))
    return out


def recolor(nations, provinces, curated=False):
    owner = {}
    for idx, n in enumerate(nations):
        for pid in n["provinces"]:
            owner[pid] = idx
    by_id = {p["id"]: p for p in provinces}
    nbrs = [set() for _ in nations]
    for pid, idx in owner.items():
        for q in by_id[pid].get("neighbors", []):
            o = owner.get(q)
            if o is not None and o != idx:
                nbrs[idx].add(o)
    order = sorted(range(len(nations)), key=lambda i: -len(nations[i]["provinces"]))
    done = {}
    pal = palette()
    changed = 0
    for i in order:
        old = nations[i]["color"]
        near = [done[j] for j in nbrs[i] if j in done]
        if curated and all(_de(old, c) >= MIN_DE for c in near):
            done[i] = old
            continue
        h0 = _hue(old)
        best, score = old, -1e9
        for c in pal:
            m = min((_de(c, o) for o in near), default=60.0)
            dh = abs(_hue(c) - h0)
            dh = min(dh, 1 - dh)
            s = min(m, 60.0) - dh * 25.0
            if s > score:
                best, score = c, s
        if best != old:
            changed += 1
        nations[i]["color"] = best
        done[i] = best
    return changed


def main():
    with open(os.path.join(ROOT, "data", "map", "provinces.json"), encoding="utf-8") as fh:
        provinces = json.load(fh)["provinces"]
    for name, curated in (("ancient", True), ("modern", False)):
        path = os.path.join(ROOT, "data", "scenarios", f"{name}.json")
        with open(path, encoding="utf-8") as fh:
            obj = json.load(fh)
        n = recolor(obj["nations"], provinces, curated)
        with open(path, "w", encoding="utf-8") as fh:
            json.dump(obj, fh, ensure_ascii=False, separators=(",", ":"))
        print(f"{name}: recoloured {n} of {len(obj['nations'])} nations")


if __name__ == "__main__":
    main()
