#!/usr/bin/env python3
"""Build data/map/sea_zones.json: a few dozen large named seas grown over the
water from hand-placed seeds (geodesic distance through water, so straits and
capes split the seas), every coastal province's harbor in one sea, which seas
touch, border segments and a label point for the map, and the river lanes that
let ships go up the big rivers (Nile, Yangtze, Danube...).
Needs numpy, scipy and PIL. Run from the repo root: python3 tools/build_sea_zones.py
"""
import base64, gzip, json, math
import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.sparse import csr_matrix
from scipy.sparse.csgraph import dijkstra

C = 8  # grid cell in pixels
Image.MAX_IMAGE_PIXELS = None
prov = json.load(open("data/map/provinces.json"))
M = prov["map"]; W = M["width"]; H = M["height"]; DPP = M["deg_per_px"]; LAT0 = M["lat_top"]
P = {p["id"]: p for p in prov["provinces"]}
rgb = np.asarray(Image.open("data/map/province_ids.png").convert("RGB")).astype(np.int32)
ids = rgb[:, :, 0] + rgb[:, :, 1] * 256 + rgb[:, :, 2] * 65536
del rgb
water = ids == 0

# name, english, lon, lat, open sea (storms), reach weight (bigger grows further)
SEEDS = [
    ("동해", "Sea of Japan", 134.5, 40.5, False, 1.0),
    ("황해", "Yellow Sea", 123.5, 35.5, False, 1.0),
    ("발해", "Bohai Sea", 120.0, 39.0, False, 1.0),
    ("동중국해", "East China Sea", 125.5, 29.0, False, 1.0),
    ("남중국해", "South China Sea", 114.0, 14.0, False, 1.1),
    ("타이만", "Gulf of Thailand", 101.5, 10.0, False, 1.0),
    ("자바해", "Java Sea", 110.0, -5.0, False, 1.0),
    ("술루·셀레베스해", "Celebes Sea", 122.0, 4.5, False, 1.0),
    ("반다해", "Banda Sea", 127.0, -6.0, False, 1.0),
    ("아라푸라해", "Arafura Sea", 135.0, -10.0, False, 1.0),
    ("필리핀해", "Philippine Sea", 132.0, 20.0, True, 1.3),
    ("오호츠크해", "Sea of Okhotsk", 149.0, 54.0, False, 1.0),
    ("베링해", "Bering Sea", 180.0, 58.0, True, 1.0),
    ("북태평양", "North Pacific", -165.0, 35.0, True, 1.8),
    ("서태평양", "West Pacific", 160.0, 25.0, True, 1.6),
    ("동태평양", "East Pacific", -120.0, 10.0, True, 1.8),
    ("남태평양", "South Pacific", -130.0, -30.0, True, 1.8),
    ("멜라네시아 바다", "Melanesian Sea", 165.0, -10.0, True, 1.4),
    ("산호해", "Coral Sea", 155.0, -18.0, True, 1.0),
    ("태즈먼해", "Tasman Sea", 160.0, -38.0, True, 1.1),
    ("남극해", "Southern Ocean", 60.0, -55.0, True, 1.8),
    ("캘리포니아 앞바다", "California Coast", -122.0, 30.0, True, 1.0),
    ("알래스카만", "Gulf of Alaska", -145.0, 56.0, True, 1.0),
    ("벵골만", "Bay of Bengal", 88.5, 15.0, False, 1.0),
    ("안다만해", "Andaman Sea", 96.5, 10.0, False, 1.0),
    ("아라비아해", "Arabian Sea", 64.0, 16.0, True, 1.1),
    ("페르시아만", "Persian Gulf", 51.5, 27.0, False, 1.0),
    ("오만만", "Gulf of Oman", 58.5, 24.5, False, 1.0),
    ("홍해", "Red Sea", 38.5, 20.0, False, 1.0),
    ("아덴만", "Gulf of Aden", 48.0, 12.5, False, 1.0),
    ("인도양", "Indian Ocean", 75.0, -10.0, True, 1.8),
    ("남인도양", "South Indian Ocean", 95.0, -35.0, True, 1.6),
    ("모잠비크 해협", "Mozambique Channel", 41.0, -19.0, False, 1.0),
    ("동아프리카 앞바다", "Swahili Coast", 48.0, -3.0, True, 1.0),
    ("서오스트레일리아 앞바다", "West Australian Sea", 108.0, -25.0, True, 1.1),
    ("카스피해", "Caspian Sea", 50.5, 42.0, False, 1.0),
    ("흑해", "Black Sea", 34.5, 43.6, False, 1.0),
    ("에게해", "Aegean Sea", 25.4, 38.2, False, 1.0),
    ("지중해 동부", "Eastern Mediterranean", 30.0, 34.0, False, 1.0),
    ("이오니아해", "Ionian Sea", 19.0, 37.0, False, 1.0),
    ("아드리아해", "Adriatic Sea", 16.0, 43.0, False, 1.0),
    ("티레니아해", "Tyrrhenian Sea", 12.0, 40.0, False, 1.0),
    ("리비아해", "Libyan Sea", 20.0, 33.5, False, 1.0),
    ("지중해 서부", "Western Mediterranean", 4.5, 39.5, False, 1.0),
    ("알보란해", "Alboran Sea", -3.5, 36.0, False, 1.0),
    ("비스케이만", "Bay of Biscay", -5.0, 45.5, True, 1.0),
    ("북해", "North Sea", 3.5, 56.0, False, 1.0),
    ("발트해", "Baltic Sea", 19.5, 57.0, False, 1.0),
    ("보트니아만", "Gulf of Bothnia", 20.5, 63.0, False, 1.0),
    ("영국 해협", "English Channel", -2.0, 50.0, False, 1.0),
    ("아일랜드해", "Irish Sea", -5.0, 53.5, False, 1.0),
    ("노르웨이해", "Norwegian Sea", 5.0, 67.0, True, 1.2),
    ("바렌츠해", "Barents Sea", 40.0, 73.0, True, 1.1),
    ("북극해", "Arctic Ocean", 100.0, 78.0, True, 1.6),
    ("대서양 동부", "Eastern Atlantic", -18.0, 33.0, True, 1.2),
    ("북대서양", "North Atlantic", -35.0, 48.0, True, 1.8),
    ("대서양 서부", "Western Atlantic", -62.0, 30.0, True, 1.3),
    ("기니만", "Gulf of Guinea", 2.0, 1.0, True, 1.1),
    ("중앙대서양", "Central Atlantic", -30.0, 8.0, True, 1.7),
    ("남대서양", "South Atlantic", -15.0, -30.0, True, 1.8),
    ("브라질 앞바다", "Brazilian Coast", -36.0, -12.0, True, 1.1),
    ("아르헨티나 앞바다", "Argentine Sea", -58.0, -45.0, True, 1.1),
    ("카리브해", "Caribbean Sea", -75.0, 15.0, False, 1.0),
    ("멕시코만", "Gulf of Mexico", -90.0, 25.0, False, 1.0),
    ("허드슨만", "Hudson Bay", -85.0, 59.0, False, 1.0),
    ("래브라도해", "Labrador Sea", -55.0, 58.0, True, 1.1),
    ("그린란드해", "Greenland Sea", -10.0, 75.0, True, 1.1),
    ("페루 앞바다", "Peruvian Sea", -82.0, -15.0, True, 1.1),
    ("칠레 앞바다", "Chilean Sea", -78.0, -40.0, True, 1.1),
    ("오대호", "Great Lakes", -83.0, 45.0, False, 1.0),
]


def to_px(lon, lat):
    return ((lon + 180.0) / DPP) % W, (LAT0 - lat) / DPP


# ---- grid of water cells
GW = W // C; GH = H // C
wc = water[:GH * C, :GW * C].reshape(GH, C, GW, C)
frac = wc.mean(axis=(1, 3))
ok = frac >= 0.3
N = GH * GW
rows = []; cols = []; wts = []
for dy, dx in ((0, 1), (1, 0), (1, 1), (1, -1)):
    a_ok = ok[: GH - dy, :]
    b_ok = np.roll(ok, -dx, axis=1)[dy:, :]
    ay, ax = np.nonzero(a_ok & b_ok)
    by = ay + dy; bx = (ax + dx) % GW
    d = math.hypot(dx, dy)
    ia = ay * GW + ax; ib = by * GW + bx
    rows += [ia, ib]; cols += [ib, ia]; wts += [np.full(len(ia), d), np.full(len(ia), d)]
G = csr_matrix((np.concatenate(wts), (np.concatenate(rows), np.concatenate(cols))), shape=(N, N))

# nearest water cell for any cell (to snap seeds / harbors)
_, (niy, nix) = ndimage.distance_transform_edt(~ok, return_indices=True)

best = np.full(N, np.inf)
lab = np.full(N, -1, np.int32)
seed_cells = []
for z, s in enumerate(SEEDS):
    x, y = to_px(s[2], s[3])
    gx = int(x // C) % GW; gy = min(max(int(y // C), 0), GH - 1)
    gy, gx = int(niy[gy, gx]), int(nix[gy, gx])
    seed_cells.append((gy, gx))
    d = dijkstra(G, indices=gy * GW + gx) / s[5]
    m = d < best
    best[m] = d[m]; lab[m] = z
lab = lab.reshape(GH, GW)
# water cells no seed reaches (closed lakes): the nearest zone across land
reached = lab >= 0
_, (ry, rx) = ndimage.distance_transform_edt(~reached, return_indices=True)
lab = np.where(ok, lab[ry, rx], -1)

Z = len(SEEDS)
# ---- adjacency + border segments (cell edges between two zones)
adj = set(); segs = []
for dy, dx in ((0, 1), (1, 0)):
    a = lab[: GH - dy, :]
    b = np.roll(lab, -dx, axis=1)[dy:, :]
    m = (a >= 0) & (b >= 0) & (a != b)
    ys, xs = np.nonzero(m)
    for y, x in zip(ys.tolist(), xs.tolist()):
        za, zb = int(a[y, x]), int(b[y, x])
        adj.add((min(za, zb), max(za, zb)))
        if dx:  # vertical edge at x+1
            ex = (x + 1) * C
            segs.append([ex, y * C, ex, (y + 1) * C])
        else:
            ey = (y + 1) * C
            segs.append([x * C, ey, (x + 1) * C, ey])

# ---- chain the cell-edge segments into lines and round off the grid's steps
def chain(segs):
    nb = {}
    for x0, y0, x1, y1 in segs:
        a, b = (x0, y0), (x1, y1)
        nb.setdefault(a, []).append(b); nb.setdefault(b, []).append(a)
    used = set(); lines = []
    def walk(a, b):
        line = [a, b]; used.add((min(a, b), max(a, b)))
        while len(nb[b]) == 2:
            nxt = nb[b][0] if nb[b][1] == line[-2] else nb[b][1]
            e = (min(b, nxt), max(b, nxt))
            if e in used:
                break
            used.add(e); line.append(nxt); b = nxt
        return line
    for a in nb:
        if len(nb[a]) != 2:
            for b in nb[a]:
                if (min(a, b), max(a, b)) not in used:
                    lines.append(walk(a, b))
    for a in nb:  # closed loops
        for b in nb[a]:
            if (min(a, b), max(a, b)) not in used:
                lines.append(walk(a, b))
    return lines


def chaikin(pts, n=3):
    for _ in range(n):
        if len(pts) < 3:
            return pts
        out = [pts[0]]
        for i in range(len(pts) - 1):
            (ax, ay), (bx, by) = pts[i], pts[i + 1]
            out.append((0.75 * ax + 0.25 * bx, 0.75 * ay + 0.25 * by))
            out.append((0.25 * ax + 0.75 * bx, 0.25 * ay + 0.75 * by))
        out.append(pts[-1])
        pts = out
    # thin out: keep every other point (lines stay smooth at map scale)
    return pts[::2] + ([pts[-1]] if (len(pts) - 1) % 2 else [])


border_lines = []
for line in chain(segs):
    sm = chaikin(line)
    if len(sm) >= 2:
        border_lines.append([[round(x, 1), round(y, 1)] for x, y in sm])

# zone of every grid cell (255: land), for hovering the water
grid = np.where(lab >= 0, lab, 255).astype(np.uint8)
grid_b64 = base64.b64encode(gzip.compress(grid.tobytes(), 9)).decode()

# ---- harbors
sr = json.load(open("data/map/sea_routes.json"))
harbor_zone = {}
for k, (hx, hy) in sr["harbors"].items():
    gx = int(hx // C) % GW; gy = min(max(int(hy // C), 0), GH - 1)
    gy2, gx2 = int(niy[gy, gx]), int(nix[gy, gx])
    harbor_zone[int(k)] = int(lab[gy2, gx2])
# a naval lane that runs from one zone into another also makes them neighbours
for key in sr["routes"]:
    a, b = (int(v) for v in key.split(","))
    za, zb = harbor_zone.get(a, -1), harbor_zone.get(b, -1)
    if za >= 0 and zb >= 0 and za != zb:
        adj.add((min(za, zb), max(za, zb)))

# ---- label points: the deepest cell of each zone (far from land and other seas)
zones = []
for z, s in enumerate(SEEDS):
    mask = lab == z
    cells = int(mask.sum())
    if cells:
        # wrap-safe enough: zones that straddle the date line pick the deeper side
        dist = ndimage.distance_transform_edt(np.pad(mask, 1))[1:-1, 1:-1]
        sy, sx = seed_cells[z]
        yy, xx = np.nonzero(mask)
        ddx = np.abs(xx - sx); ddx = np.minimum(ddx, GW - ddx)
        near = np.hypot(ddx, yy - sy)
        score = np.minimum(dist[yy, xx], 6.0) * 4.0 - near * 0.15
        i = int(np.argmax(score))
        lx, ly = (xx[i] + 0.5) * C, (yy[i] + 0.5) * C
        # the hand-placed seed is the best spot for the name when it lies on open water
        if dist[sy, sx] >= 2.5:
            lx, ly = to_px(s[2], s[3])
    else:
        lx, ly = to_px(s[2], s[3])
    zones.append({"id": z, "name": s[0], "name_en": s[1], "open": s[4], "cells": cells,
                  "label": [round(lx, 1), round(ly, 1)],
                  "harbors": sorted(p for p, zz in harbor_zone.items() if zz == z)})

# ---- river lanes for ships on the big rivers
rv = json.load(open("data/map/rivers.json"))
river_lanes = {}; river_ports = {}
for r in rv["rivers"]:
    if r.get("size") != "big":
        continue
    pts = np.array(r["pts"], np.float64)
    samp = [pts[0]]
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        n = max(1, int(math.hypot(*(b - a))))
        for t in range(1, n + 1):
            samp.append(a + (b - a) * t / n)
    samp = np.array(samp)
    sx = np.mod(np.round(samp[:, 0]).astype(int), W); sy = np.clip(np.round(samp[:, 1]).astype(int), 0, H - 1)
    pid = ids[sy, sx]
    runs = []  # [pid, start, end]
    for i, p in enumerate(pid):
        p = int(p)
        if runs and runs[-1][0] == p:
            runs[-1][2] = i
        else:
            runs.append([p, i, i])
    runs = [ru for ru in runs if ru[0] > 0 and ru[0] in P and ru[2] - ru[1] >= 3]
    anchor = {}
    for p, s0, e0 in runs:
        if p not in anchor or (e0 - s0) > anchor[p][1]:
            anchor[p] = ((s0 + e0) // 2, e0 - s0)
    for p, (i, _) in anchor.items():
        river_ports.setdefault(p, [round(float(samp[i][0]), 1), round(float(samp[i][1]), 1)])
    for k in range(len(runs) - 1):
        a, b = runs[k][0], runs[k + 1][0]
        if a == b:
            continue
        key = (min(a, b), max(a, b))
        if key in river_lanes:
            continue
        ia, ib = anchor[a][0], anchor[b][0]
        lo, hi = min(ia, ib), max(ia, ib)
        idx = list(range(lo, hi + 1, 4))
        if idx[-1] != hi:
            idx.append(hi)
        lane = [[round(float(samp[j][0]), 1), round(float(samp[j][1]), 1)] for j in idx]
        # stored from the smaller id to the larger
        if anchor[key[0]][0] != lo:
            lane.reverse()
        river_lanes["%d,%d" % key] = lane

out = {
    "version": 1, "cell": C,
    "_comment": "Made by tools/build_sea_zones.py. zones: big named seas; harbor_zone: coastal province -> zone; "
                "adjacent: zone pairs that touch; borders: smoothed lines between seas (map pixels); grid: zone per cell (255 land), gzip+base64; "
                "river_lanes/river_ports: where ships go up the big rivers.",
    "zones": zones,
    "adjacent": sorted([list(p) for p in adj]),
    "harbor_zone": {str(k): v for k, v in sorted(harbor_zone.items())},
    "borders": border_lines,
    "grid": {"w": GW, "h": GH, "cell": C, "gzip_b64": grid_b64},
    "river_lanes": river_lanes,
    "river_ports": {str(k): v for k, v in sorted(river_ports.items())},
}
json.dump(out, open("data/map/sea_zones.json", "w"), ensure_ascii=False, separators=(",", ":"))
print("zones", Z, "harbors", len(harbor_zone), "adjacent", len(adj), "border segs", len(segs), "lines", len(border_lines), "pts", sum(len(l) for l in border_lines), "grid kb", len(grid_b64) // 1024,
      "river lanes", len(river_lanes), "ports", len(river_ports))
for z in zones:
    print(z["id"], z["name"], z["cells"], len(z["harbors"]), z["label"])
