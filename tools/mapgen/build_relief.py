#!/usr/bin/env python3
"""Paint the terrain picture that sits under the province map.

Writes assets/map/terrain.webp (same size and projection as data/map/province_ids.png).

No elevation data is available here, so relief is made up from the Natural Earth
geography regions the province builder already uses: mountain ranges, plateaus,
deserts, wetlands and glaciers. Their outlines are roughened with noise, turned into
a height field (ridged noise inside ranges) and lit from the north-west, then
coloured by latitude and dryness. Water depth comes from the distance to land.
Rivers are hand-traced approximations (rivers_ancient.json).

Run:  python3 tools/mapgen/build_relief.py --data-dir ~/ne_raw
Everything is public domain or made here, and the result is deterministic.
"""
from __future__ import annotations

import argparse
import json
import math
import os
import sys
import time

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
from build_map import Grid, rasterize  # noqa: E402

T0 = time.time()


def log(msg: str) -> None:
    print(f"[{time.time() - T0:6.1f}s] {msg}", flush=True)


def hexc(s: str) -> np.ndarray:
    s = s.lstrip("#")
    return np.array([int(s[i:i + 2], 16) / 255.0 for i in (0, 2, 4)], dtype=np.float32)


class Noise:
    def __init__(self, shape, seed):
        self.h, self.w = shape
        self.rng = np.random.default_rng(seed)

    def value(self, cell: float) -> np.ndarray:
        gh = int(math.ceil(self.h / cell)) + 3
        gw = int(math.ceil(self.w / cell)) + 3
        g = self.rng.random((gh, gw), dtype=np.float32)
        g[:, -3:] = g[:, :3]  # wrap east-west
        z = ndimage.zoom(g, cell, order=3, prefilter=False)
        return np.clip(z[: self.h, : self.w], 0.0, 1.0)

    def fbm(self, cell: float, octaves: int, gain=0.5) -> np.ndarray:
        out = np.zeros((self.h, self.w), np.float32)
        amp, tot = 1.0, 0.0
        for _ in range(octaves):
            out += self.value(max(cell, 1.5)) * amp
            tot += amp
            amp *= gain
            cell /= 2.0
        return out / tot

    def ridged(self, cell: float, octaves: int) -> np.ndarray:
        out = np.zeros((self.h, self.w), np.float32)
        amp, tot, prev = 1.0, 0.0, 1.0
        for _ in range(octaves):
            n = 1.0 - np.abs(self.value(max(cell, 1.5)) * 2.0 - 1.0)
            n = n * n
            out += n * amp * (0.5 + 0.5 * prev)
            prev = n
            tot += amp
            amp *= 0.55
            cell /= 2.0
        return out / tot


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def lerp(a, b, t):
    t = t[..., None] if np.ndim(t) == 2 else t
    return a + (b - a) * t


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--data-dir", default=os.path.join(HERE, ".cache"))
    ap.add_argument("--out", default=os.path.join(ROOT, "assets", "map", "terrain.webp"))
    ap.add_argument("--scale", type=int, default=1, help="1 = full size, 2 = half (quick look)")
    args = ap.parse_args()

    cfg = json.load(open(os.path.join(HERE, "config.json"), encoding="utf-8"))
    grid = Grid(cfg["map_width_px"] // args.scale, cfg["lat_top"], cfg["lat_bottom"])
    W, H = grid.w, grid.h
    S = 1.0 / args.scale
    log(f"grid {W}x{H}")

    # --- land, from the province map itself so coasts line up exactly
    ids = Image.open(os.path.join(ROOT, "data", "map", "province_ids.png")).convert("RGB")
    if args.scale != 1:
        ids = ids.resize((W, H), Image.NEAREST)
    a = np.asarray(ids)
    land = (a.sum(axis=2) > 0)
    del a
    log(f"land {land.mean():.3f}")

    def layer(name):
        with open(os.path.join(args.data_dir, name), encoding="utf-8") as fh:
            return json.load(fh)["features"]

    geo = layer("ne_10m_geography_regions_polys.geojson")
    classes = cfg["geography_classes"]
    masks = {}
    for key in ("mountains", "hills", "desert", "marsh", "tundra"):
        m = np.zeros((H, W), np.uint8)
        sel = [f for f in geo if classes.get(f["properties"].get("FEATURECLA")) == key]
        rasterize(sel, grid, [1] * len(sel), m)
        masks[key] = m.astype(np.float32)
    ice = np.zeros((H, W), np.uint8)
    gl = layer("ne_10m_glaciated_areas.geojson")
    rasterize(gl, grid, [1] * len(gl), ice)
    masks["ice"] = ice.astype(np.float32)
    log("regions rasterized")

    nz = Noise((H, W), 20261214)
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    # roughen the smooth region outlines so they read as land, not stickers
    wx = (nz.fbm(160 * S, 4) - 0.5) * 70 * S
    wy = (nz.fbm(160 * S, 4) - 0.5) * 70 * S
    coords = [np.clip(yy + wy, 0, H - 1), (xx + wx) % W]
    for k in list(masks):
        masks[k] = ndimage.map_coordinates(masks[k], coords, order=1, mode="nearest").astype(np.float32)
    del coords, wx, wy
    log("outlines roughened")

    mtn = ndimage.gaussian_filter(masks["mountains"], 9 * S)
    mtn_wide = ndimage.gaussian_filter(masks["mountains"], 30 * S)
    hil = ndimage.gaussian_filter(masks["hills"], 22 * S)
    des = ndimage.gaussian_filter(masks["desert"], 14 * S)
    mar = ndimage.gaussian_filter(masks["marsh"], 5 * S)
    tun = ndimage.gaussian_filter(masks["tundra"], 10 * S)
    icem = ndimage.gaussian_filter(masks["ice"], 2 * S)
    arid = np.clip(ndimage.gaussian_filter(masks["desert"], 55 * S) * 1.6, 0, 1)
    del masks
    # broad climate: the dry belt from the Sahara to the Indus, and the steppe
    lon = ((np.arange(W, dtype=np.float32) + 0.5) * grid.dpp - 180.0)[None, :]
    la = grid.row_lat.astype(np.float32)[:, None]

    def box(lo0, lo1, la0, la1, soft=6.0):
        fx = np.clip(np.minimum(lon - lo0, lo1 - lon) / soft, 0, 1)
        fy = np.clip(np.minimum(la - la0, la1 - la) / soft, 0, 1)
        return fx * fy
    climate = np.maximum.reduce([
        box(-18, 75, 14, 37) * 0.75,      # Sahara, Arabia, Iran, Indus
        box(45, 120, 36, 50) * 0.55,      # Central Asian steppe and deserts
        box(115, 150, -32, -18) * 0.7,    # inner Australia
        box(-120, -100, 25, 42) * 0.45,   # North American south-west
        box(-75, -68, -30, -15) * 0.6,    # Atacama
        box(12, 28, -28, -18) * 0.6,      # Kalahari and Namib
    ])
    arid = np.clip(np.maximum(arid, climate), 0, 1)

    # green river valleys, so the Nile and the Two Rivers read as farmland
    rv = json.load(open(os.path.join(HERE, "rivers_ancient.json"), encoding="utf-8"))["rivers"]
    rimg = Image.new("L", (W, H), 0)
    rd = ImageDraw.Draw(rimg)
    for pts in rv.values():
        rd.line([((lo + 180.0) / grid.dpp, (grid.lat_top - la_) / grid.dpp) for lo, la_ in pts], fill=255, width=max(int(10 * S), 2))
    valley = ndimage.gaussian_filter(np.asarray(rimg, np.float32) / 255.0, 9 * S)
    valley = np.clip(valley * 2.2, 0, 1)
    del rimg

    ridge = nz.ridged(70 * S, 6)
    hillnoise = nz.fbm(50 * S, 5)
    low = nz.fbm(220 * S, 4)
    # ranges break up into clusters of ridges instead of one solid block
    breakup = 0.35 + 0.65 * smoothstep(0.30, 0.65, nz.fbm(120 * S, 4))
    peaks = mtn * ridge * breakup
    elev = (0.04 * low
            + hil * 0.16 * hillnoise
            + mtn_wide * 0.22 * hillnoise
            + peaks * 0.75
            + icem * 0.20
            + 0.03 * nz.fbm(20 * S, 3)
            + 0.05 * hillnoise * (1.0 - hil))
    elev *= land
    log("height field done")

    # --- light from the north-west
    z = 55.0 * S
    gy, gx = np.gradient(elev * z * (1.0 / S))
    nlen = np.sqrt(gx * gx + gy * gy + 1.0)
    lx, ly, lz = -0.62, -0.62, 0.48
    shade = (-gx * lx - gy * ly + lz) / nlen / lz  # 1 on flat ground
    shade = np.clip(shade, 0.15, 1.7)
    del gx, gy, nlen

    # --- colour by latitude and dryness
    lat = np.abs(grid.row_lat.astype(np.float32))[:, None] * np.ones((1, W), np.float32)
    stops = [(0, "3d6630"), (10, "4c7234"), (22, "6a8840"), (35, "6f8d47"), (48, "5f8443"),
             (56, "4a6a40"), (63, "5e7351"), (70, "8a907a"), (90, "a7aa9c")]
    green = np.zeros((H, W, 3), np.float32)
    for (l0, c0), (l1, c1) in zip(stops, stops[1:]):
        t = np.clip((lat - l0) / (l1 - l0), 0, 1)
        sel = (lat >= l0) & (lat <= l1)
        green[sel] = hexc(c0) + (hexc(c1) - hexc(c0)) * t[sel][:, None]
    patches = nz.fbm(140 * S, 5)
    green = lerp(green, green * np.array([1.12, 1.06, 0.82], np.float32), smoothstep(0.45, 0.75, patches))
    green = lerp(green, green * np.array([0.82, 0.90, 0.86], np.float32), smoothstep(0.55, 0.25, patches))

    dry = lerp(hexc("a9a065"), hexc("c6b27a"), nz.fbm(90 * S, 4))
    col = lerp(green, dry, smoothstep(0.12, 0.75, arid))
    sand_n = nz.fbm(110 * S, 5)
    sand = lerp(hexc("e2c68c"), hexc("d4a463"), smoothstep(0.35, 0.75, sand_n))
    sand = lerp(sand, hexc("efdcaa"), smoothstep(0.55, 0.30, sand_n) * 0.7)
    col = lerp(col, sand, np.maximum(smoothstep(0.25, 0.65, des), smoothstep(0.55, 0.95, arid) * 0.8))
    col = lerp(col, hexc("587a36"), valley * smoothstep(0.2, 0.6, arid) * 0.85)
    col = lerp(col, hexc("5d7556"), smoothstep(0.2, 0.7, mar) * 0.7)
    col = lerp(col, hexc("8d9178"), smoothstep(0.2, 0.7, tun) * 0.75)
    # uplands go browner, ranges go to bare rock
    col = lerp(col, col * np.array([1.06, 0.95, 0.78], np.float32), np.clip(hil * 0.45, 0, 1))
    rock = lerp(hexc("7a6a57"), hexc("968a78"), nz.fbm(40 * S, 4))
    col = lerp(col, rock, np.clip(mtn_wide * 0.25 + peaks * 1.1, 0, 1) * 0.8)
    snowline = 0.70 - 0.32 * smoothstep(25, 65, lat)
    snow = smoothstep(snowline, snowline + 0.10, peaks) * 0.9 * smoothstep(0.55, 0.85, mtn_wide)
    col = lerp(col, hexc("e9ebe8"), np.clip(snow + icem, 0, 1))
    del green, dry, sand, rock, patches

    col *= (0.42 + 0.58 * shade)[..., None]
    # valleys sit a little darker than ridges
    ao = np.clip(1.0 + (elev - ndimage.gaussian_filter(elev, 12 * S)) * 1.8, 0.8, 1.15)
    col *= ao[..., None]
    del shade, ao
    log("land coloured")

    # --- water: shallow by the coast, deep far out
    # small islands do not raise a shelf around them
    lab, n = ndimage.label(land)
    size = np.bincount(lab.ravel())
    shelf_land = (size >= 3000 * S * S)[lab] & land
    dist = ndimage.distance_transform_edt(~shelf_land).astype(np.float32) / S
    island = ndimage.distance_transform_edt(~land).astype(np.float32) / S
    depth = smoothstep(0, 55, dist) * 0.55 + smoothstep(40, 500, dist) * 0.45
    depth = np.minimum(depth, 0.25 + smoothstep(0, 18, island) * 0.75)
    sea = lerp(hexc("3d7186"), hexc("24506f"), smoothstep(0.0, 0.5, depth))
    sea = lerp(sea, hexc("1a3756"), smoothstep(0.5, 1.0, depth))
    sea *= (0.95 + 0.08 * nz.fbm(220 * S, 4))[..., None]
    col = np.where(land[..., None], col, sea)
    del sea, dist
    log("water coloured")

    img = Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8), "RGB")
    del col

    # --- rivers, wider toward the mouth
    rv = json.load(open(os.path.join(HERE, "rivers_ancient.json"), encoding="utf-8"))["rivers"]
    over = Image.new("RGBA", (W * 2, H * 2), (0, 0, 0, 0))  # drawn 2x, scaled down = smooth
    d = ImageDraw.Draw(over)
    rng = np.random.default_rng(7)
    for name, pts in rv.items():
        p = np.array([[(lo + 180.0) / grid.dpp * 2, (grid.lat_top - la) / grid.dpp * 2] for lo, la in pts])
        # Catmull-Rom with small meanders
        dense = []
        for i in range(len(p) - 1):
            p0 = p[max(i - 1, 0)]; p1 = p[i]; p2 = p[i + 1]; p3 = p[min(i + 2, len(p) - 1)]
            seg = max(int(np.linalg.norm(p2 - p1) / 3), 2)
            for t in np.linspace(0, 1, seg, endpoint=False):
                t2, t3 = t * t, t * t * t
                q = 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
                dense.append(q)
        dense.append(p[-1])
        dense = np.array(dense)
        tang = np.gradient(dense, axis=0)
        nrm = np.stack([-tang[:, 1], tang[:, 0]], 1)
        nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-6)
        wig = ndimage.gaussian_filter1d(rng.normal(0, 1, len(dense)), 6) * 9 * S
        dense = dense + nrm * wig[:, None]
        n = len(dense)
        for i in range(n - 1):
            f = 1.0 - i / n  # 1 at the mouth
            w = (1.4 + 3.6 * f) * S * 2
            d.line([tuple(dense[i]), tuple(dense[i + 1])], fill=(48, 98, 120, 235), width=max(int(round(w)), 1))
    over = over.resize((W, H), Image.LANCZOS)
    shadow = over.split()[3].filter(ImageFilter.GaussianBlur(1.2))
    dark = Image.new("RGBA", (W, H), (30, 40, 30, 0))
    dark.putalpha(shadow.point(lambda v: int(v * 0.35)))
    img = img.convert("RGBA")
    img.alpha_composite(dark)
    img.alpha_composite(over)
    img = img.convert("RGB")
    log(f"{len(rv)} rivers drawn")

    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    img.save(args.out, "WEBP", quality=86, method=4)
    log(f"wrote {args.out} ({os.path.getsize(args.out) / 1e6:.1f} MB)")


if __name__ == "__main__":
    main()
