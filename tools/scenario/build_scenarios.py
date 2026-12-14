#!/usr/bin/env python3
"""Build the playable scenarios and sea links from the generated map.

Reads data/map/provinces.json (from tools/mapgen/build_map.py) and writes:
  data/scenarios/ancient.json  - about 200 BC, nations from ancient_nations.json
  data/scenarios/modern.json   - present-day sovereign states
  data/map/sea_links.json      - short sea crossings between coastal provinces

Province population (thousands) comes from tools/mapgen/historical_population.csv
(year 1 for the ancient start) and Natural Earth POP_EST (modern start), spread
over each country's provinces by area and terrain.

Usage: python tools/scenario/build_scenarios.py [--data-dir DIR_WITH_NE_GEOJSON]
"""
from __future__ import annotations

import argparse
import csv
import json
import math
import os
import sys
import urllib.request
from collections import defaultdict, deque

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
NE_ADMIN0 = ("https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/"
             "geojson/ne_10m_admin_0_countries.geojson")

ANCIENT_IDEOLOGIES = ["monarchy", "republic", "theocracy", "tribal"]
MODERN_IDEOLOGIES = ["democracy", "communism", "fascism", "authoritarian"]
TERRAIN_DENSITY = {"plains": 1.0, "hills": 0.7, "mountains": 0.3, "desert": 0.08,
                   "tundra": 0.05, "marsh": 0.5, "ice": 0.0}

# Rough regime types for the modern start. Everything not listed is "authoritarian".
DEMOCRACIES = set("""
USA CAN MEX BRA ARG CHL URY PER COL ECU BOL PRY PAN CRI GTM HND SLV DOM JAM TTO BLZ GUY SUR
AUT BEL BGR HRV CYP CZE DNK EST FIN FRA DEU GRC HUN IRL ITA LVA LTU LUX MLT NLD POL PRT ROU SVK SVN ESP SWE
GBR NOR ISL CHE UKR MDA GEO ARM SRB MNE MKD ALB BIH KOS ISR IND LKA NPL BTN IDN PHL MYS MNG KOR JPN TWN
AUS NZL ZAF BWA NAM GHA SEN KEN NGA TUN CPV MUS MWI ZMB LBR SLE BEN MDG TLS PNG FJI KGZ IRQ LBN
""".split())
COMMUNIST = {"CHN", "VNM", "LAO", "CUB", "PRK"}


def load_admin0(data_dir: str | None) -> list:
    if data_dir:
        path = os.path.join(data_dir, "ne_10m_admin_0_countries.geojson")
    else:
        path = os.path.join(ROOT, "tools", "mapgen", ".cache", "ne_10m_admin_0_countries.geojson")
        if not os.path.exists(path):
            os.makedirs(os.path.dirname(path), exist_ok=True)
            urllib.request.urlretrieve(NE_ADMIN0, path)
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)["features"]


def point_in_poly(x: float, y: float, poly: list) -> bool:
    inside = False
    j = len(poly) - 1
    for i in range(len(poly)):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            inside = not inside
        j = i
    return inside


def poly_area(poly: list) -> float:
    a = 0.0
    for i in range(len(poly)):
        x1, y1 = poly[i]
        x2, y2 = poly[(i + 1) % len(poly)]
        a += x1 * y2 - x2 * y1
    return abs(a) / 2.0


def lonlat(p: dict, m: dict) -> tuple[float, float]:
    x, y = p["center"]
    return x * m["deg_per_px"] - 180.0, m["lat_top"] - y * m["deg_per_px"]


def xyz(lon: float, lat: float) -> tuple[float, float, float]:
    lo, la = math.radians(lon), math.radians(lat)
    return math.cos(la) * math.cos(lo), math.cos(la) * math.sin(lo), math.sin(la)


def km_between(a, b) -> float:
    d = math.dist(a, b)
    return 2 * 6371.0 * math.asin(min(1.0, d / 2))


def support_for(ruling: str, ideologies: list, ruling_share: float) -> dict:
    rest = [i for i in ideologies if i != ruling]
    out = {ruling: ruling_share}
    left = 100.0 - ruling_share
    weights = [0.5, 0.3, 0.2][: len(rest)]
    for i, w in zip(rest, weights):
        out[i] = round(left * w / sum(weights), 1)
    return out


def spread_population(provinces, by_country_total: dict) -> dict:
    weights = defaultdict(float)
    w_of = {}
    for p in provinces:
        w = p["area_km2"] * TERRAIN_DENSITY.get(p["terrain"], 0.3) + p["area_km2"] * 0.02
        if p["coastal"]:
            w *= 1.3
        w_of[p["id"]] = w
        weights[p["country"]] += w
    pop = {}
    for p in provinces:
        total = by_country_total.get(p["country"], 0.0)
        pop[p["id"]] = round(total * w_of[p["id"]] / max(weights[p["country"]], 1e-9) / 1000.0, 1)
    return pop


def sea_links(provinces, m) -> list:
    coastal = [p for p in provinces if p["coastal"]]
    pts = {p["id"]: xyz(*lonlat(p, m)) for p in coastal}
    neigh = {p["id"]: set(p["neighbors"]) for p in provinces}

    def land_hops(a: int, b: int, limit: int) -> int:
        seen = {a}
        q = deque([(a, 0)])
        while q:
            n, d = q.popleft()
            if n == b:
                return d
            if d >= limit:
                continue
            for x in neigh[n]:
                if x not in seen:
                    seen.add(x)
                    q.append((x, d + 1))
        return limit + 1

    links = set()
    ids = [p["id"] for p in coastal]
    for i, a in enumerate(ids):
        cand = []
        for b in ids:
            if b == a or b in neigh[a]:
                continue
            d = km_between(pts[a], pts[b])
            if d <= 420.0:
                cand.append((d, b))
        cand.sort()
        kept = 0
        for d, b in cand:
            if kept >= 3:
                break
            if land_hops(a, b, 6) > 6:
                links.add((min(a, b), max(a, b)))
                kept += 1
    return sorted(links)


def build_ancient(provinces, m, hist, ancient) -> dict:
    nations = ancient["nations"]
    polys = []
    for idx, n in enumerate(nations):
        for poly in n["polys"]:
            polys.append((poly_area(poly), idx, poly))
    polys.sort()
    owner = {}
    for p in provinces:
        lon, lat = lonlat(p, m)
        for _, idx, poly in polys:
            if point_in_poly(lon, lat, poly):
                owner[p["id"]] = idx
                break
    totals = {c: float(r["pop_1"]) for c, r in hist.items()}
    pop = spread_population(provinces, totals)
    out = []
    pts = {p["id"]: lonlat(p, m) for p in provinces}
    for idx, n in enumerate(nations):
        mine = sorted(pid for pid, o in owner.items() if o == idx)
        if not mine:
            print(f"warning: {n['tag']} has no provinces", file=sys.stderr)
            continue
        cx, cy = n["capital"]
        cap = min(mine, key=lambda pid: (pts[pid][0] - cx) ** 2 + (pts[pid][1] - cy) ** 2)
        out.append({
            "tag": n["tag"], "name": n["name"], "name_en": n["name_en"], "color": n["color"],
            "gov": n["gov"], "culture": n["culture"], "capital": cap, "provinces": mine,
            "support": support_for(n["gov"], ANCIENT_IDEOLOGIES, 55.0),
        })
    max_id = max(p["id"] for p in provinces)
    return {
        "version": 2, "id": "ancient", "name": "고대 (기원전 200년)", "era": "ancient",
        "start_year": ancient["year"], "nations": out,
        "province_pop": [pop.get(i, 0.0) for i in range(max_id + 1)],
    }


def build_modern(provinces, m, admin0) -> dict:
    info = {}
    for f in admin0:
        pr = f["properties"]
        info[pr["ADM0_A3"]] = pr
    groups = defaultdict(list)
    for p in provinces:
        pr = info.get(p["country"])
        sov = pr["SOV_A3"] if pr else p["country"]
        # Natural Earth gives a few sovereigns odd codes; map them back to the main country.
        sov = {"US1": "USA", "GB1": "GBR", "FR1": "FRA", "AU1": "AUS", "DN1": "DNK", "FI1": "FIN",
               "NL1": "NLD", "NZ1": "NZL", "CH1": "CHN", "IS1": "ISR", "KA1": "KAZ", "CU1": "CUB",
               "SDS": "SDS"}.get(sov, sov)
        groups[sov].append(p["id"])
    totals = {}
    for code, pr in info.items():
        totals[code] = float(pr.get("POP_EST") or 0.0)
    pop = spread_population(provinces, totals)
    pts = {p["id"]: lonlat(p, m) for p in provinces}
    by_id = {p["id"]: p for p in provinces}
    out = []
    for sov, ids in sorted(groups.items()):
        pr = info.get(sov) or info.get(by_id[ids[0]]["country"]) or {}
        name = pr.get("NAME_KO") or pr.get("NAME") or sov
        if sov in COMMUNIST:
            gov = "communism"
        elif sov in DEMOCRACIES:
            gov = "democracy"
        else:
            gov = "authoritarian"
        main = [i for i in ids if by_id[i]["country"] == sov] or ids
        cap = max(main, key=lambda pid: pop[pid])  # most populous home province
        color = "#%02x%02x%02x" % tuple(int(c) for c in _color_for(sov))
        out.append({
            "tag": sov, "name": name, "name_en": pr.get("NAME", sov), "color": color,
            "gov": gov, "culture": _modern_culture(pr.get("CONTINENT", ""), pr.get("SUBREGION", "")),
            "capital": cap, "provinces": sorted(ids),
            "support": support_for(gov, MODERN_IDEOLOGIES, 52.0),
        })
    max_id = max(p["id"] for p in provinces)
    return {
        "version": 2, "id": "modern", "name": "현대 (현재 국경)", "era": "modern",
        "start_year": 2026, "nations": out,
        "province_pop": [pop.get(i, 0.0) for i in range(max_id + 1)],
    }


def _modern_culture(continent: str, subregion: str) -> str:
    if subregion in ("Eastern Asia", "South-Eastern Asia"):
        return "east_asia"
    if subregion == "Southern Asia":
        return "south_asia"
    if subregion in ("Western Asia", "Northern Africa"):
        return "middle_east"
    if subregion == "Central Asia":
        return "steppe"
    if continent == "Europe":
        return "mediterranean" if subregion == "Southern Europe" else "european_tribal"
    if continent == "Africa":
        return "african"
    if continent in ("North America", "South America"):
        return "american"
    return "generic"


def _color_for(code: str):
    import colorsys
    h = (sum(ord(c) * (i + 7) for i, c in enumerate(code)) * 0.6180339) % 1.0
    r, g, b = colorsys.hsv_to_rgb(h, 0.42, 0.72)
    return r * 255, g * 255, b * 255


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--data-dir", default=None)
    a = ap.parse_args()
    with open(os.path.join(ROOT, "data", "map", "provinces.json"), encoding="utf-8") as fh:
        pj = json.load(fh)
    provinces, m = pj["provinces"], pj["map"]
    with open(os.path.join(ROOT, "tools", "mapgen", "historical_population.csv"), encoding="utf-8") as fh:
        hist = {r["adm0_a3"]: r for r in csv.DictReader(fh)}
    with open(os.path.join(HERE, "ancient_nations.json"), encoding="utf-8") as fh:
        ancient = json.load(fh)
    admin0 = load_admin0(a.data_dir)

    os.makedirs(os.path.join(ROOT, "data", "scenarios"), exist_ok=True)
    anc = build_ancient(provinces, m, hist, ancient)
    mod = build_modern(provinces, m, admin0)
    from recolor import recolor
    recolor(anc["nations"], provinces, curated=True)
    recolor(mod["nations"], provinces, curated=False)
    # Move people into recorded cities (needs data/cities from build_cities.py).
    from settle_cities import settle
    for era, obj in (("ancient", anc), ("modern", mod)):
        cp = os.path.join(ROOT, "data", "cities", f"{era}.json")
        if os.path.exists(cp):
            with open(cp, encoding="utf-8") as fh:
                settle(obj, json.load(fh)["cities"], provinces)
    links = sea_links(provinces, m)
    for name, obj in (("ancient", anc), ("modern", mod)):
        with open(os.path.join(ROOT, "data", "scenarios", f"{name}.json"), "w", encoding="utf-8") as fh:
            json.dump(obj, fh, ensure_ascii=False, separators=(",", ":"))
        owned = sum(len(n["provinces"]) for n in obj["nations"])
        print(f"{name}: {len(obj['nations'])} nations, {owned}/{len(provinces)} provinces owned, "
              f"population {sum(obj['province_pop']) / 1000:.0f} M")
    with open(os.path.join(ROOT, "data", "map", "sea_links.json"), "w", encoding="utf-8") as fh:
        json.dump({"links": links}, fh, separators=(",", ":"))
    print(f"sea links: {len(links)}")


if __name__ == "__main__":
    main()
