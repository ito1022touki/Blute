#!/usr/bin/env python3
"""Build data/map/sea_routes.json: a harbor point on the water for every coastal
province and a water-only polyline for every naval pair (coastal neighbours +
sea_links). Ships are drawn on these so they never cross land.
Needs numpy, scipy and PIL. Run from the repo root: python3 tools/build_sea_routes.py
"""
import json, math, sys
import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.sparse import csr_matrix
from scipy.sparse.csgraph import dijkstra

C = 4  # grid cell size in pixels
Image.MAX_IMAGE_PIXELS = None
prov = json.load(open("data/map/provinces.json"))
W = prov["map"]["width"]; H = prov["map"]["height"]
WRAP = prov["map"].get("wrap_x", True)
P = {p["id"]: p for p in prov["provinces"]}
rgb = np.asarray(Image.open("data/map/province_ids.png").convert("RGB")).astype(np.int32)
ids = rgb[:, :, 0] + rgb[:, :, 1] * 256 + rgb[:, :, 2] * 65536
del rgb
water = ids == 0
print("map", W, H, "water", water.mean())


def is_water(x, y):
    x = np.asarray(x); y = np.asarray(y)
    xi = np.mod(np.round(x).astype(np.int64), W)
    yi = np.clip(np.round(y).astype(np.int64), 0, H - 1)
    return water[yi, xi]


def seg_water(a, b, step=1.0):
    d = math.hypot(b[0] - a[0], b[1] - a[1])
    n = max(2, int(d / step) + 1)
    t = np.linspace(0, 1, n)
    return bool(is_water(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t).all())


# ---- coarse grid: a cell is a node when its centre-most water pixel exists and it is mostly water
GW = W // C; GH = H // C
wc = water[:GH * C, :GW * C].reshape(GH, C, GW, C)
frac = wc.mean(axis=(1, 3))
# representative point: the cell centre if water, else the first water pixel nearest centre
yy, xx = np.mgrid[0:C, 0:C]
order = np.argsort(((yy - (C - 1) / 2) ** 2 + (xx - (C - 1) / 2) ** 2).ravel())
cells = wc.transpose(0, 2, 1, 3).reshape(GH, GW, C * C)[:, :, order]
first = np.argmax(cells, axis=2)
ok = (frac >= 0.5) & cells.any(axis=2)
ry = (first // C) if False else None
sel = order[first]
rep_y = (np.arange(GH)[:, None] * C + sel // C).astype(np.float64)
rep_x = (np.arange(GW)[None, :] * C + sel % C).astype(np.float64)
N = GH * GW
print("nodes", int(ok.sum()))

rows = []; cols = []; wts = []
for dy, dx in ((0, 1), (1, 0), (1, 1), (1, -1)):
    y0 = np.arange(GH - dy) if dy else np.arange(GH)
    a_ok = ok[: GH - dy, :] if dy else ok
    b_ok = np.roll(ok, -dx, axis=1)[dy:, :] if dy else np.roll(ok, -dx, axis=1)
    good = a_ok & b_ok
    if not WRAP:
        if dx == 1: good[:, -1] = False
        if dx == -1: good[:, 0] = False
    ay, ax = np.nonzero(good)
    by = ay + dy; bx = (ax + dx) % GW
    pax = rep_x[ay, ax]; pay = rep_y[ay, ax]
    pbx = rep_x[by, bx]; pby = rep_y[by, bx]
    # unwrap
    pbx = np.where(pbx - pax > W / 2, pbx - W, np.where(pax - pbx > W / 2, pbx + W, pbx))
    fine = np.ones(len(ay), bool)
    for t in np.linspace(0, 1, 9)[1:-1]:
        fine &= is_water(pax + (pbx - pax) * t, pay + (pby - pay) * t)
    d = np.hypot(pbx - pax, pby - pay)
    ia = ay[fine] * GW + ax[fine]; ib = by[fine] * GW + bx[fine]
    rows += [ia, ib]; cols += [ib, ia]; wts += [d[fine], d[fine]]
G = csr_matrix((np.concatenate(wts), (np.concatenate(rows), np.concatenate(cols))), shape=(N, N))
print("edges", G.nnz)

# ---- harbors
land_dist = ndimage.distance_transform_edt(water)  # distance to land for water pixels
lab, _ = ndimage.label(ok)  # connected water bodies on the grid (approx.)
coastal = [pid for pid, p in P.items() if p.get("coastal")]
# coast pixels: land pixels touching water
coast_mask = (~water) & ndimage.binary_dilation(water)
cy, cx = np.nonzero(coast_mask)
cid = ids[cy, cx]
srt = np.argsort(cid, kind="stable")
cy, cx, cid = cy[srt], cx[srt], cid[srt]
starts = np.searchsorted(cid, np.array(coastal))
ends = np.searchsorted(cid, np.array(coastal), side="right")
okidx = np.nonzero(ok.ravel())[0]
harbor = {}; harbor_node = {}
R = 22
for k, pid in enumerate(coastal):
    s, e = starts[k], ends[k]
    if e <= s:
        continue
    px = cx[s:e].astype(np.float64); py = cy[s:e].astype(np.float64)
    c = P[pid]["center"]
    dx = px - c[0]
    dx = np.where(dx > W / 2, dx - W, np.where(dx < -W / 2, dx + W, dx))
    d2 = dx * dx + (py - c[1]) ** 2
    # several coast candidates nearest the centre; prefer ones on a big body of water
    best = None
    for i in np.argsort(d2)[:40:4]:
        bx0, by0 = int(px[i]), int(py[i])
        gx0, gy0 = bx0 // C, by0 // C
        for r in (3, 6, 10):
            ys = np.arange(max(gy0 - r, 0), min(gy0 + r + 1, GH))
            xs = np.arange(gx0 - r, gx0 + r + 1) % GW
            sub = ok[np.ix_(ys, xs)]
            if not sub.any():
                continue
            sy, sx = np.nonzero(sub)
            gy = ys[sy]; gx = xs[sx]
            hx = rep_x[gy, gx]; hy = rep_y[gy, gx]
            ddx = hx - bx0
            ddx = np.where(ddx > W / 2, ddx - W, np.where(ddx < -W / 2, ddx + W, ddx))
            dist = np.hypot(ddx, hy - by0)
            depth = np.minimum(land_dist[hy.astype(int), hx.astype(int)], 8.0)
            score = dist - 2.5 * depth + 0.02 * math.sqrt(d2[i])
            score = np.where(dist <= R + 4, score, 1e9)
            j = int(np.argmin(score))
            if score[j] < 1e8:
                body = int(lab[gy[j], gx[j]])
                cand = (score[j] - 0.0, float(hx[j]), float(hy[j]), int(gy[j] * GW + gx[j]), body)
                if best is None or cand[0] < best[0]:
                    best = cand
                break
    if best is not None:
        harbor[pid] = [round(best[1], 1), round(best[2], 1)]
        harbor_node[pid] = best[3]
print("harbors", len(harbor), "of", len(coastal))

# ---- naval pairs
pairs = set()
for pid in coastal:
    for q in P[pid].get("neighbors", []):
        if P.get(q, {}).get("coastal"):
            pairs.add((min(pid, q), max(pid, q)))
for a, b in json.load(open("data/map/sea_links.json"))["links"]:
    pairs.add((min(a, b), max(a, b)))
print("pairs", len(pairs))


def unwrap_from(prev_x, x):
    if x - prev_x > W / 2: return x - W
    if prev_x - x > W / 2: return x + W
    return x


def simplify(pts):
    out = [pts[0]]; i = 0
    while i < len(pts) - 1:
        j = len(pts) - 1
        # binary-ish search for the farthest visible point
        lo, hi = i + 1, j
        best = i + 1
        while lo <= hi:
            m = (lo + hi) // 2
            if seg_water(pts[i], pts[m]):
                best = m; lo = m + 1
            else:
                hi = m - 1
        out.append(pts[best]); i = best
    return out


by_src = {}
for a, b in pairs:
    by_src.setdefault(a, []).append(b)
routes = {}
dropped = 0
for a, bs in by_src.items():
    if a not in harbor_node:
        dropped += len(bs); continue
    tgts = [b for b in bs if b in harbor_node]
    dropped += len(bs) - len(tgts)
    if not tgts:
        continue
    ha = harbor[a]
    lims = []
    for b in tgts:
        hb = harbor[b]
        dx = abs(unwrap_from(ha[0], hb[0]) - ha[0])
        lims.append(3.0 * math.hypot(dx, hb[1] - ha[1]) + 160.0)
    dist, pred = dijkstra(G, indices=harbor_node[a], limit=max(lims), return_predecessors=True)
    for b, lim in zip(tgts, lims):
        nb = harbor_node[b]
        if not np.isfinite(dist[nb]) or dist[nb] > lim:
            dropped += 1; continue
        path = []
        n = nb
        while n >= 0 and n != harbor_node[a]:
            path.append(n); n = pred[n]
        path.append(harbor_node[a]); path.reverse()
        pts = [list(ha)]
        for n in path[1:-1]:
            gy, gx = divmod(int(n), GW)
            pts.append([float(rep_x[gy, gx]), float(rep_y[gy, gx])])
        pts.append(list(harbor[b]))
        for i in range(1, len(pts)):
            pts[i][0] = unwrap_from(pts[i - 1][0], pts[i][0])
        if not all(seg_water(pts[i], pts[i + 1]) for i in range(len(pts) - 1)):
            # harbor-to-node hops can clip a cape: try without them
            dropped += 1; continue
        sp = simplify(pts)
        routes["%d,%d" % (a, b)] = [[round(p[0], 1), round(p[1], 1)] for p in sp]
print("routes", len(routes), "dropped", dropped)
json.dump({"version": 1, "cell": C, "harbors": {str(k): v for k, v in sorted(harbor.items())},
           "routes": routes}, open("data/map/sea_routes.json", "w"), separators=(",", ":"))
