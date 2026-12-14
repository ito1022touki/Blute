#!/usr/bin/env python3
"""Blüte map generator: Natural Earth -> game provinces.

Reads Natural Earth 10m layers (public domain) and writes:
  data/map/province_ids.png   province ID texture (RGB, id = R + G*256, 0 = water)
  data/map/provinces.json     province data (name, terrain, neighbours, ...)
  data/scenarios/stage1_test.json  test ownership using modern countries

Usage:
  python tools/mapgen/build_map.py                 # downloads data once into tools/mapgen/.cache
  python tools/mapgen/build_map.py --data-dir DIR  # use already downloaded .geojson files
  python tools/mapgen/build_map.py --preview       # also write preview PNGs to tools/mapgen/out

Requires: numpy, scipy, pillow (see requirements.txt).
"""
from __future__ import annotations

import argparse
import colorsys
import csv
import hashlib
import heapq
import json
import math
import os
import sys
import time
import urllib.request

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage
from scipy.spatial import cKDTree

NE_BASE = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/"
LAYERS = {
    "admin1": "ne_10m_admin_1_states_provinces.geojson",
    "admin0": "ne_10m_admin_0_countries.geojson",
    "geo": "ne_10m_geography_regions_polys.geojson",
    "glacier": "ne_10m_glaciated_areas.geojson",
    "lakes": "ne_10m_lakes.geojson",
    "places": "ne_10m_populated_places.geojson",
}
EARTH_R = 6371.0088
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))


def log(msg: str) -> None:
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", flush=True)


# ---------------------------------------------------------------- data loading

def fetch_layers(data_dir: str | None) -> dict:
    cache = data_dir or os.path.join(HERE, ".cache")
    os.makedirs(cache, exist_ok=True)
    out = {}
    for key, name in LAYERS.items():
        path = os.path.join(cache, name)
        if not os.path.exists(path):
            if data_dir:
                sys.exit(f"missing {path}")
            log(f"downloading {name}")
            tmp = path + ".part"
            urllib.request.urlretrieve(NE_BASE + name, tmp)
            os.replace(tmp, path)
        with open(path, encoding="utf-8") as fh:
            out[key] = json.load(fh)["features"]
    return out


def polygons_of(geom):
    """Yield polygons as lists of rings (first ring = exterior)."""
    if geom is None:
        return
    if geom["type"] == "Polygon":
        yield geom["coordinates"]
    elif geom["type"] == "MultiPolygon":
        yield from geom["coordinates"]


# ---------------------------------------------------------------- grid

class Grid:
    def __init__(self, width: int, lat_top: float, lat_bottom: float):
        self.w = width
        self.dpp = 360.0 / width
        self.lat_top = lat_top
        self.lat_bottom = lat_bottom
        self.h = int(round((lat_top - lat_bottom) / self.dpp))
        rows = np.arange(self.h)
        self.row_lat = lat_top - (rows + 0.5) * self.dpp
        lat1 = np.radians(lat_top - rows * self.dpp)
        lat2 = np.radians(lat_top - (rows + 1) * self.dpp)
        self.row_area = EARTH_R ** 2 * math.radians(self.dpp) * (np.sin(lat1) - np.sin(lat2))

    def to_px(self, ring):
        a = np.asarray(ring, dtype=np.float64)
        x = (a[:, 0] + 180.0) / self.dpp
        y = (self.lat_top - a[:, 1]) / self.dpp
        return x, y

    def xyz(self, xs, ys):
        lon = np.radians((xs + 0.5) * self.dpp - 180.0)
        lat = np.radians(self.lat_top - (ys + 0.5) * self.dpp)
        c = np.cos(lat)
        return np.stack([c * np.cos(lon), c * np.sin(lon), np.sin(lat)], axis=1)


def rasterize(features, grid: Grid, values, out: np.ndarray) -> None:
    """Burn each feature's polygons (holes respected) into `out`. values[i] None = skip."""
    for feat, val in zip(features, values):
        if val is None:
            continue
        for rings in polygons_of(feat["geometry"]):
            ex, ey = grid.to_px(rings[0])
            x0, x1 = int(math.floor(ex.min())), int(math.ceil(ex.max())) + 1
            y0, y1 = int(math.floor(ey.min())), int(math.ceil(ey.max())) + 1
            cx0, cx1 = max(x0, 0), min(x1, grid.w)
            cy0, cy1 = max(y0, 0), min(y1, grid.h)
            if cx0 >= cx1 or cy0 >= cy1:
                continue
            img = Image.new("1", (cx1 - cx0, cy1 - cy0), 0)
            draw = ImageDraw.Draw(img)
            for i, ring in enumerate(rings):
                rx, ry = grid.to_px(ring)
                pts = list(zip((rx - cx0 - 0.5).tolist(), (ry - cy0 - 0.5).tolist()))
                if len(pts) >= 3:
                    draw.polygon(pts, fill=1 if i == 0 else 0)
            m = np.asarray(img, dtype=bool)
            out[cy0:cy1, cx0:cx1][m] = val


def fill_from_neighbors(labels: np.ndarray, holes: np.ndarray, max_iter: int = 50) -> None:
    """Fill `holes` pixels with a neighbouring non-zero label (in place)."""
    holes = holes.copy()
    labels[holes] = 0
    for _ in range(max_iter):
        if not holes.any():
            return
        grown = ndimage.maximum_filter(labels, size=3, mode="wrap")
        take = holes & (grown > 0)
        labels[take] = grown[take]
        holes &= ~take


def adjacency(lab: np.ndarray):
    """Return dict (a,b)->shared edge count for 4-neighbour contact, x wraps."""
    pairs = []
    for a, b in ((lab[:, :-1], lab[:, 1:]), (lab[:-1, :], lab[1:, :]), (lab[:, -1:], lab[:, :1])):
        m = (a != b) & (a > 0) & (b > 0)
        aa, bb = a[m].astype(np.int64), b[m].astype(np.int64)
        lo, hi = np.minimum(aa, bb), np.maximum(aa, bb)
        pairs.append(lo * 1_000_000 + hi)
    codes, counts = np.unique(np.concatenate(pairs), return_counts=True)
    return {(int(c // 1_000_000), int(c % 1_000_000)): int(n) for c, n in zip(codes, counts)}


# ---------------------------------------------------------------- grouping

def plan_groups(eff, country, adj, T, min_frac):
    """Merge small regions with same-country neighbours. Returns (root array, group eff dict)."""
    n = len(eff)
    parent = list(range(n))
    geff = {i: eff[i] for i in range(n) if eff[i] > 0}
    nbr = {i: {} for i in geff}
    for (a, b), c in adj.items():
        if a in nbr and b in nbr and country[a] == country[b]:
            nbr[a][b] = nbr[a].get(b, 0) + c
            nbr[b][a] = nbr[b].get(a, 0) + c
    heap = [(e, i) for i, e in geff.items()]
    heapq.heapify(heap)
    limit = min_frac * T
    while heap:
        e, g = heapq.heappop(heap)
        if g not in geff or geff[g] != e or e >= limit or not nbr[g]:
            continue
        tgt = min(nbr[g], key=lambda o: geff[o])
        # merge g into tgt
        parent[g] = tgt
        geff[tgt] += geff.pop(g)
        for o, c in nbr.pop(g).items():
            if o == tgt:
                continue
            nbr[o].pop(g, None)
            nbr[o][tgt] = nbr[o].get(tgt, 0) + c
            nbr[tgt][o] = nbr[tgt].get(o, 0) + c
        nbr[tgt].pop(g, None)
        heapq.heappush(heap, (geff[tgt], tgt))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    roots = np.array([find(i) for i in range(n)])
    return roots, geff


def count_for(T, eff, country, adj, min_frac):
    _, geff = plan_groups(eff, country, adj, T, min_frac)
    return sum(max(1, int(round(e / T))) for e in geff.values()), geff


def kmeans_sphere(pts, k, rng, iters):
    """Plain k-means on unit vectors with k-means++ init."""
    n = len(pts)
    centers = [pts[rng.integers(n)]]
    d2 = np.sum((pts - centers[0]) ** 2, axis=1)
    for _ in range(1, k):
        p = d2 / d2.sum() if d2.sum() > 0 else None
        c = pts[rng.choice(n, p=p)]
        centers.append(c)
        d2 = np.minimum(d2, np.sum((pts - c) ** 2, axis=1))
    centers = np.array(centers)
    for _ in range(iters):
        _, lab = cKDTree(centers).query(pts)
        sums = np.zeros_like(centers)
        np.add.at(sums, lab, pts)
        cnt = np.bincount(lab, minlength=k)
        empty = cnt == 0
        sums[~empty] /= cnt[~empty, None]
        if empty.any():
            far = np.argsort(-cKDTree(centers).query(pts)[0])[: empty.sum()]
            sums[empty] = pts[far]
        norm = np.linalg.norm(sums, axis=1, keepdims=True)
        new = sums / np.maximum(norm, 1e-12)
        if np.allclose(new, centers, atol=1e-7):
            centers = new
            break
        centers = new
    return centers


def historical_ratios(hc: dict | None, here: str) -> dict:
    """Per-country ratio of historical to modern population share (see make_historical.py)."""
    if not hc:
        return {}
    path = os.path.join(here, hc["table"])
    lo, hi, alpha = hc["ratio_min"], hc["ratio_max"], hc["alpha"]
    out = {}
    with open(path, newline="", encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            out[r["adm0_a3"]] = min(max(float(r["ratio"]), lo), hi) ** alpha
    return out


def population_factor(places, grid: Grid, water: np.ndarray, pc: dict,
                      ratios: dict | None = None) -> np.ndarray:
    """Smoothed population density from populated places, as a per-pixel multiplier.

    With ratios, each place's population is scaled by its country's historical
    ratio, so the density reflects how populous the area was in history rather
    than today.
    """
    ratios = ratios or {}
    gw = pc["grid_width"]
    scale = grid.w // gw
    gh = int(math.ceil(grid.h / scale))
    pop = np.zeros((gh, gw))
    for f in places:
        lon, lat = f["geometry"]["coordinates"][:2]
        x = int((lon + 180.0) / grid.dpp) % grid.w // scale
        y = int((grid.lat_top - lat) / grid.dpp) // scale
        if 0 <= y < gh:
            pr = f["properties"]
            pop[y, x] += (pr.get("POP_MAX") or 0) * ratios.get(pr.get("ADM0_A3"), 1.0)
    cell_km = grid.dpp * scale * 111.32
    sigma = pc["smooth_km"] / cell_km
    pop = ndimage.gaussian_filter(pop, sigma=(sigma, sigma), mode=("nearest", "wrap"))
    lat = grid.lat_top - (np.arange(gh) + 0.5) * grid.dpp * scale
    area = (cell_km ** 2) * np.maximum(np.cos(np.radians(lat)), 0.05)
    dens = pop / area[:, None]
    land = ~water[::scale, ::scale][:gh, :gw]
    ref = dens[land].mean()
    fac = np.clip((dens / ref) ** pc["gamma"], pc["min_factor"], pc["max_factor"])
    full = np.repeat(np.repeat(fac, scale, axis=0), scale, axis=1)[: grid.h, : grid.w]
    return full


def core_factor(grid: Grid, cores: list) -> np.ndarray:
    """Extra density in historically populous regions (soft-edged boxes)."""
    out = np.ones((grid.h, grid.w))
    lon = (np.arange(grid.w) + 0.5) * grid.dpp - 180.0
    lat = grid.row_lat
    for c in cores:
        x0, y0, x1, y1 = c["box"]
        fx = np.clip(np.minimum(lon - x0, x1 - lon) / 3.0, 0, 1)
        fy = np.clip(np.minimum(lat - y0, y1 - lat) / 3.0, 0, 1)
        m = fy[:, None] * fx[None, :]
        out = np.maximum(out, 1.0 + (c["weight"] - 1.0) * m)
    return out


# ---------------------------------------------------------------- helpers

def nation_palette():
    """Muted, painting-like colours; neighbours get the most different ones."""
    cols = []
    for v in (0.80, 0.66):
        for i in range(12):
            hue = (i / 12.0 + (0.04 if v < 0.7 else 0.0)) % 1.0
            r, g, b = colorsys.hsv_to_rgb(hue, 0.42 if v > 0.7 else 0.48, v)
            cols.append((r, g, b))
    return cols


def assign_nation_colors(tags, sizes, nadj):
    pal = nation_palette()
    out = {}
    for tag in sorted(tags, key=lambda t: -sizes[t]):
        used = [out[o] for o in nadj.get(tag, ()) if o in out]
        h = int(hashlib.md5(tag.encode()).hexdigest()[:8], 16)

        def score(i):
            c = pal[i]
            near = min((sum((a - b) ** 2 for a, b in zip(c, pal[u])) for u in used), default=9.0)
            return (round(near, 3), (i * 7 + h) % len(pal))
        out[tag] = max(range(len(pal)), key=score)
    return {t: "#%02x%02x%02x" % tuple(int(x * 255) for x in pal[i]) for t, i in out.items()}


DIRS = {(0, -1): "북부", (0, 1): "남부", (1, 0): "동부", (-1, 0): "서부"}


def direction_name(dx, dy):
    if abs(dx) < 1e-9 and abs(dy) < 1e-9:
        return "중부"
    if abs(dx) > abs(dy):
        return DIRS[(1 if dx > 0 else -1, 0)]
    return DIRS[(0, 1 if dy > 0 else -1)]


# ---------------------------------------------------------------- main

def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--config", default=os.path.join(HERE, "config.json"))
    ap.add_argument("--data-dir", default=None, help="folder with the Natural Earth .geojson files")
    ap.add_argument("--out", default=ROOT, help="project root to write data/ into")
    ap.add_argument("--target", type=int, default=None, help="override target province count")
    ap.add_argument("--preview", action="store_true", help="write preview images to tools/mapgen/out")
    args = ap.parse_args()

    with open(args.config, encoding="utf-8") as fh:
        cfg = json.load(fh)
    N = args.target or cfg["target_provinces"]
    rng = np.random.default_rng(cfg["seed"])
    layers = fetch_layers(args.data_dir)
    grid = Grid(cfg["map_width_px"], cfg["lat_top"], cfg["lat_bottom"])
    W, H = grid.w, grid.h
    log(f"grid {W}x{H}, target {N} provinces")

    # --- admin-1 regions
    a1 = layers["admin1"]
    region = np.zeros((H, W), dtype=np.int32)
    rasterize(a1, grid, list(range(1, len(a1) + 1)), region)
    log("admin-1 rasterized")

    lakes = np.zeros((H, W), dtype=np.uint8)
    rasterize(layers["lakes"], grid, [1] * len(layers["lakes"]), lakes)
    lab, n = ndimage.label(lakes > 0)
    sizes = np.bincount(lab.ravel())
    big = sizes >= cfg["small_lake_px"]
    big[0] = False
    region[big[lab]] = 0

    water = region == 0
    wlab, wn = ndimage.label(water)
    wsize = np.bincount(wlab.ravel())
    small = (wsize < cfg["small_water_hole_px"])
    small[0] = False
    holes = small[wlab]
    fill_from_neighbors(region, holes)
    water = region == 0
    land_px = int((~water).sum())
    log(f"land pixels {land_px}, lakes kept {int(big.sum())}, holes filled {int(holes.sum())}")

    # --- terrain
    tkeys = [t["key"] for t in cfg["terrain"]]
    tindex = {k: i for i, k in enumerate(tkeys)}
    terrain = np.full((H, W), tindex["plains"], dtype=np.uint8)
    geo = layers["geo"]
    classes = cfg["geography_classes"]
    for key in cfg["geography_draw_order"]:
        sel = [f for f in geo if classes.get(f["properties"].get("FEATURECLA")) == key]
        rasterize(sel, grid, [tindex[key]] * len(sel), terrain)
    polar = np.abs(grid.row_lat) >= cfg["polar_tundra_lat"]
    tp = terrain[polar]
    tp[tp == tindex["plains"]] = tindex["tundra"]
    terrain[polar] = tp
    gl = layers["glacier"]
    rasterize(gl, grid, [tindex["ice"]] * len(gl), terrain)
    log("terrain rasterized")

    # --- weights
    density = np.array([t["density"] for t in cfg["terrain"]])
    row_w = grid.row_area * np.where(np.abs(grid.row_lat) >= cfg["high_lat_threshold"], cfg["high_lat_weight"], 1.0)
    weight = row_w[:, None] * density[terrain]
    ratios = historical_ratios(cfg.get("historical"), os.path.dirname(os.path.abspath(args.config)))
    weight *= population_factor(layers["places"], grid, water, cfg["population"], ratios)
    weight *= core_factor(grid, cfg.get("historical_cores", []))
    weight[water] = 0.0
    area = np.broadcast_to(grid.row_area[:, None], (H, W))

    nreg = len(a1) + 1
    eff = np.bincount(region.ravel(), weights=weight.ravel(), minlength=nreg)
    eff[0] = 0
    country = [""] + [f["properties"]["adm0_a3"] for f in a1]
    adj = adjacency(region)

    # --- choose T so the planned count hits N
    total_eff = eff.sum()
    lo, hi = total_eff / (N * 4), total_eff / (N / 4)
    best = None
    for _ in range(40):
        mid = math.sqrt(lo * hi)
        c, _g = count_for(mid, eff, country, adj, cfg["min_merge_fraction"])
        if best is None or abs(c - N) < abs(best[1] - N):
            best = (mid, c)
        if c > N:
            lo = mid
        else:
            hi = mid
        if c == N:
            break
    T = best[0]
    roots, geff = plan_groups(eff, country, adj, T, cfg["min_merge_fraction"])
    log(f"T={T:.1f}, planned {best[1]} provinces from {len(geff)} groups")

    # --- split groups into provinces
    group = np.where(region > 0, roots[region], -1)
    land_idx = np.flatnonzero(group.ravel() >= 0)
    gvals = group.ravel()[land_idx]
    order = np.argsort(gvals, kind="stable")
    land_idx, gvals = land_idx[order], gvals[order]
    starts = np.flatnonzero(np.r_[True, gvals[1:] != gvals[:-1]])
    ends = np.r_[starts[1:], len(gvals)]
    prov = np.zeros(H * W, dtype=np.int32)
    prov_group = [-1]
    flat_w = weight.ravel()
    next_id = 1
    for s, e in zip(starts, ends):
        g = int(gvals[s])
        idx = land_idx[s:e]
        k = max(1, int(round(geff.get(g, 0) / T)))
        k = min(k, len(idx))
        if k == 1:
            prov[idx] = next_id
            prov_group.append(g)
            next_id += 1
            continue
        ys, xs = np.divmod(idx, W)
        pts = grid.xyz(xs, ys)
        w = flat_w[idx]
        p = w / w.sum() if w.sum() > 0 else None
        samp = rng.choice(len(idx), size=min(cfg["kmeans_sample"], max(k * 40, 2000)), p=p)
        centers = kmeans_sphere(pts[samp], k, rng, cfg["kmeans_iterations"])
        _, lab = cKDTree(centers).query(pts)
        prov[idx] = next_id + lab
        prov_group.extend([g] * k)
        next_id += k
    prov = prov.reshape(H, W)
    prov_group = np.array(prov_group)
    log(f"split into {next_id - 1} raw provinces")

    region_country = np.array(country)

    def prov_country(pid):
        g = prov_group[pid]
        return country[g] if g >= 0 else ""

    # --- connectivity cleanup
    struct = ndimage.generate_binary_structure(2, 1)
    island_min = 0.35 * T
    for pass_no in range(2):
        moved = 0
        objs = ndimage.find_objects(prov)
        for pid0, sl in enumerate(objs):
            pid = pid0 + 1
            if sl is None:
                continue
            ys0, ys1 = max(sl[0].start - 1, 0), min(sl[0].stop + 1, H)
            xs0, xs1 = max(sl[1].start - 1, 0), min(sl[1].stop + 1, W)
            sub = prov[ys0:ys1, xs0:xs1]
            m = sub == pid
            cl, cn = ndimage.label(m, structure=struct)
            if cn <= 1:
                continue
            csize = np.bincount(cl.ravel())
            csize[0] = 0
            # components touching both map edges belong together (antimeridian)
            if xs0 == 0 and xs1 == W:
                left = set(np.unique(cl[:, 0])) - {0}
                right = set(np.unique(cl[:, -1])) - {0}
                if left and right:
                    for c in left | right:
                        cl[cl == c] = min(left | right)
                    csize = np.bincount(cl.ravel(), minlength=cn + 1)
                    csize[0] = 0
            keep = int(np.argmax(csize))
            for c in range(1, len(csize)):
                if c == keep or csize[c] == 0:
                    continue
                cm = cl == c
                ring = ndimage.binary_dilation(cm, structure=struct) & ~cm
                nb = sub[ring]
                nb = nb[(nb > 0) & (nb != pid)]
                if len(nb) == 0:
                    ceff = float(weight[ys0:ys1, xs0:xs1][cm].sum())
                    if ceff >= island_min:
                        sub[cm] = next_id
                        prov_group = np.append(prov_group, prov_group[pid])
                        next_id += 1
                        moved += 1
                    continue
                ids, cnts = np.unique(nb, return_counts=True)
                same_g = np.array([prov_group[i] == prov_group[pid] for i in ids])
                same_c = np.array([prov_country(i) == prov_country(pid) for i in ids])
                score = cnts + same_g * 1_000_000 + same_c * 1_000
                sub[cm] = ids[int(np.argmax(score))]
                moved += 1
        log(f"cleanup pass {pass_no + 1}: {moved} pieces moved")
        if moved == 0:
            break

    # --- merge tiny provinces into a same-country neighbour
    min_eff = cfg["min_province_fraction"] * T
    for _ in range(3):
        peff = np.bincount(prov.ravel(), weights=weight.ravel(), minlength=next_id)
        padj = adjacency(prov)
        nbrs: dict[int, dict[int, int]] = {}
        for (a, b), c in padj.items():
            nbrs.setdefault(a, {})[b] = c
            nbrs.setdefault(b, {})[a] = c
        remap = np.arange(next_id)
        merged = 0
        for pid in np.argsort(peff):
            if pid == 0 or peff[pid] == 0 or peff[pid] >= min_eff or remap[pid] != pid:
                continue
            cands = [(c, o) for o, c in nbrs.get(int(pid), {}).items()
                     if prov_country(o) == prov_country(pid) and remap[o] == o]
            if not cands:
                continue
            _, tgt = max(cands)
            remap[pid] = tgt
            peff[tgt] += peff[pid]
            merged += 1
        prov = remap[prov]
        log(f"merged {merged} tiny provinces")
        if merged == 0:
            break

    # --- renumber
    used = np.unique(prov)
    used = used[used > 0]
    objs = ndimage.find_objects(prov)
    info = []
    for pid in used:
        sl = objs[pid - 1]
        sub = prov[sl]
        m = sub == pid
        ys, xs = np.nonzero(m)
        ys = ys + sl[0].start
        xs = xs + sl[1].start
        v = grid.xyz(xs, ys)
        w = area[ys, xs]
        c = (v * w[:, None]).sum(axis=0)
        c /= max(np.linalg.norm(c), 1e-12)
        best_i = int(np.argmax(v @ c))
        info.append({
            "old": int(pid),
            "cx": int(xs[best_i]),
            "cy": int(ys[best_i]),
            "country": prov_country(pid),
        })
    info.sort(key=lambda d: (d["country"], d["cy"], d["cx"]))
    remap = np.zeros(prov.max() + 1, dtype=np.int32)
    for new_id, d in enumerate(info, start=1):
        remap[d["old"]] = new_id
        d["id"] = new_id
    prov = remap[prov]
    P = len(info)
    log(f"final province count: {P}")

    # --- attributes
    flat_p = prov.ravel()
    parea = np.bincount(flat_p, weights=area.ravel(), minlength=P + 1)
    tcount = np.zeros((P + 1, len(tkeys)))
    np.add.at(tcount, (flat_p, terrain.ravel()), area.ravel())
    # dominant admin-1 region per province
    pair = flat_p.astype(np.int64) * nreg + region.ravel()
    pc, pn = np.unique(pair[flat_p > 0], return_counts=True)
    dom_region = {}
    for code, cnt in zip(pc, pn):
        p_, r_ = divmod(int(code), nreg)
        if cnt > dom_region.get(p_, (0, 0))[0]:
            dom_region[p_] = (cnt, r_)
    # coast: next to water components of decent size
    wlab, _ = ndimage.label(prov == 0)
    wsize = np.bincount(wlab.ravel())
    sea = (wsize >= 2000)[wlab] & (prov == 0)
    near_sea = ndimage.binary_dilation(sea, structure=struct)
    coastal_ids = set(np.unique(prov[near_sea & (prov > 0)]).tolist())
    padj = adjacency(prov)
    neighbors = {i: [] for i in range(1, P + 1)}
    for (a, b) in padj:
        neighbors[a].append(b)
        neighbors[b].append(a)

    # names from populated places
    best_place = {}
    for f in layers["places"]:
        pr = f["properties"]
        lon, lat = f["geometry"]["coordinates"][:2]
        x = int((lon + 180.0) / grid.dpp) % W
        y = int((grid.lat_top - lat) / grid.dpp)
        if not (0 <= y < H):
            continue
        pid = int(prov[y, x])
        if pid == 0:
            continue
        if pr.get("ADM0_A3") and pr.get("ADM0_A3") != info[pid - 1]["country"]:
            continue  # a border city that falls just inside a neighbour's province
        pop = pr.get("POP_MAX") or 0
        if pid not in best_place or pop > best_place[pid][0]:
            best_place[pid] = (pop, pr.get("NAME_KO") or pr.get("NAME"), pr.get("NAME"))

    def reg_names(r):
        p_ = a1[r - 1]["properties"]
        return (p_.get("name_ko") or p_.get("name") or "?"), (p_.get("name_en") or p_.get("name") or "?")

    # region centroid (pixel) for direction suffix
    reg_prov_count = {}
    for d in info:
        r = dom_region[d["id"]][1]
        reg_prov_count[r] = reg_prov_count.get(r, 0) + 1
    reg_cx = {}
    for d in info:
        r = dom_region[d["id"]][1]
        sx, sy, n_ = reg_cx.get(r, (0.0, 0.0, 0))
        reg_cx[r] = (sx + d["cx"], sy + d["cy"], n_ + 1)

    countries = {}
    for f in layers["admin0"]:
        pr = f["properties"]
        countries[pr["ADM0_A3"]] = (pr.get("NAME_KO") or pr.get("NAME"), pr.get("NAME"))
    for f in a1:  # fall back to admin-1 country names
        pr = f["properties"]
        countries.setdefault(pr["adm0_a3"], (pr.get("admin"), pr.get("admin")))

    provinces = []
    used_names = {}
    for d in info:
        pid = d["id"]
        r = dom_region[pid][1]
        rk, re_ = reg_names(r)
        if pid in best_place:
            name, name_en = best_place[pid][1], best_place[pid][2]
        elif reg_prov_count[r] == 1:
            name, name_en = rk, re_
        else:
            sx, sy, n_ = reg_cx[r]
            dn = direction_name(d["cx"] - sx / n_, d["cy"] - sy / n_)
            name, name_en = f"{rk} {dn}", re_
        cnt = used_names.get(name, 0) + 1
        used_names[name] = cnt
        if cnt > 1:
            name = f"{name} {cnt}"
        provinces.append({
            "id": pid,
            "name": name,
            "name_en": name_en,
            "country": d["country"],
            "region": rk,
            "terrain": tkeys[int(np.argmax(tcount[pid]))],
            "center": [d["cx"], d["cy"]],
            "area_km2": int(round(parea[pid])),
            "coastal": pid in coastal_ids,
            "neighbors": sorted(neighbors[pid]),
        })

    # --- write outputs
    os.makedirs(os.path.join(args.out, "data", "map"), exist_ok=True)
    os.makedirs(os.path.join(args.out, "data", "scenarios"), exist_ok=True)
    rgb = np.zeros((H, W, 3), dtype=np.uint8)
    rgb[..., 0] = prov & 255
    rgb[..., 1] = (prov >> 8) & 255
    rgb[..., 2] = (prov >> 16) & 255
    Image.fromarray(rgb, "RGB").save(os.path.join(args.out, "data", "map", "province_ids.png"), optimize=True)

    meta = {
        "version": 1,
        "source": "Natural Earth 10m (public domain), generated by tools/mapgen/build_map.py",
        "map": {"width": W, "height": H, "lat_top": grid.lat_top, "lat_bottom": grid.lat_bottom,
                "deg_per_px": grid.dpp, "wrap_x": True},
        "terrain": [{"key": t["key"], "name": t["name"], "color": t["color"]} for t in cfg["terrain"]],
        "provinces": provinces,
    }
    with open(os.path.join(args.out, "data", "map", "provinces.json"), "w", encoding="utf-8") as fh:
        json.dump(meta, fh, ensure_ascii=False, separators=(",", ":"))

    owners: dict[str, list[int]] = {}
    for p in provinces:
        owners.setdefault(p["country"], []).append(p["id"])
    pcountry = {p["id"]: p["country"] for p in provinces}
    nadj: dict[str, set] = {}
    for (a, b) in padj:
        ca, cb = pcountry[a], pcountry[b]
        if ca != cb:
            nadj.setdefault(ca, set()).add(cb)
            nadj.setdefault(cb, set()).add(ca)
    ncolor = assign_nation_colors(list(owners), {t: len(v) for t, v in owners.items()}, nadj)
    scen = {
        "version": 1,
        "name": "1단계 시험용 (현대 국경)",
        "note": "Placeholder ownership from modern countries, only for testing the map engine. "
                "Real starting nations come in a later stage.",
        "nations": [
            {"tag": tag, "name": countries.get(tag, (tag, tag))[0], "name_en": countries.get(tag, (tag, tag))[1],
             "color": ncolor[tag], "provinces": ids}
            for tag, ids in sorted(owners.items())
        ],
    }
    with open(os.path.join(args.out, "data", "scenarios", "stage1_test.json"), "w", encoding="utf-8") as fh:
        json.dump(scen, fh, ensure_ascii=False, indent=1)

    areas = np.array([p["area_km2"] for p in provinces])
    log(f"wrote {P} provinces, {len(scen['nations'])} test nations; "
        f"area km2 median {int(np.median(areas))}, p10 {int(np.percentile(areas, 10))}, "
        f"p90 {int(np.percentile(areas, 90))}")

    if args.preview:
        outd = os.path.join(HERE, "out")
        os.makedirs(outd, exist_ok=True)
        pal = rng.integers(60, 230, size=(P + 1, 3), dtype=np.uint8)
        pal[0] = (40, 60, 90)
        img = pal[prov]
        edge = np.zeros((H, W), dtype=bool)
        edge[:, 1:] |= prov[:, 1:] != prov[:, :-1]
        edge[1:, :] |= prov[1:, :] != prov[:-1, :]
        img[edge] = (20, 20, 20)
        Image.fromarray(img).save(os.path.join(outd, "preview_provinces.png"))
        tcol = np.array([[int(t["color"][i:i + 2], 16) for i in (1, 3, 5)] for t in cfg["terrain"]], dtype=np.uint8)
        timg = tcol[terrain]
        timg[water] = (40, 60, 90)
        Image.fromarray(timg).save(os.path.join(outd, "preview_terrain.png"))
        log(f"previews in {outd}")


if __name__ == "__main__":
    main()
