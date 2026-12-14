#!/usr/bin/env python3
"""Build tools/mapgen/historical_population.csv: a per-country historical weight.

For each Natural Earth country (ADM0_A3) it estimates the population in three
eras (year 1, 1000 and 1500), turns each into a share of the world total, and
averages the three shares. build_map.py divides that by the country's modern
share to get a ratio that rescales modern city populations, so that places
which were populous in history get small provinces and places that grew only
recently (USA, West Africa) get larger ones.

Sources (Our World in Data's dataset mirror on GitHub, pinned to one commit):
  - Maddison Project Database 2020 (Bolt & van Zanden): country populations
    for years 1, 1000, 1500.
  - Clio Infra (2016): country populations for 1500, used where Maddison has
    no figure for that country.
  - HYDE 3.2 (Klein Goldewijk et al.): continental totals for years 0, 1000,
    1500. Whatever a continent's total leaves after the countries above is
    shared among its remaining countries in proportion to modern population.

The result is a rough signal for map density, not a demographic estimate.

Usage:
  python make_historical.py --data-dir ~/ne_raw   # NE admin_0 geojson dir
"""
from __future__ import annotations

import argparse
import csv
import io
import json
import os
import urllib.parse
import urllib.request

OWID_COMMIT = "6155d4ca1ea14ef30e753010a25521eeb416e8a2"
OWID_BASE = f"https://raw.githubusercontent.com/owid/owid-datasets/{OWID_COMMIT}/datasets/"
MADDISON = "Maddison Project Database 2020 (Bolt and van Zanden (2020))"
CLIO = "Population (Clio-infra (2016)), with Island of Ireland (Rep. + Northern)"
HYDE = "Global Population by Region with projections - HYDE (2016) & UN (2017)"
NE_ADMIN0 = ("https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/"
             "geojson/ne_10m_admin_0_countries.geojson")

ERAS = ("1", "1000", "1500")
HYDE_YEAR = {"1": "0", "1000": "1000", "1500": "1500"}
CONTINENT = {
    "Africa": "Africa", "Asia": "Asia", "Europe": "Europe",
    "North America": "North and Central America", "South America": "South America",
    "Oceania": "Oceania", "Seven seas (open ocean)": "Asia",
}
# Historical entities that cover several modern countries (split by modern population).
AGGREGATES = {
    "Former USSR": ["RUS", "UKR", "BLR", "MDA", "EST", "LVA", "LTU", "GEO", "ARM", "AZE",
                    "KAZ", "UZB", "TKM", "KGZ", "TJK"],
    "Former Yugoslavia": ["SRB", "HRV", "SVN", "BIH", "MKD", "MNE", "KOS"],
    "Czechoslovakia": ["CZE", "SVK"],
    "India": ["IND", "PAK", "BGD"],       # pre-1947 India in Maddison's long series
    "Sudan": ["SDN", "SDS"],
    "Somalia": ["SOM", "SOL"],
    "Cyprus": ["CYP", "CYN"],
    "Morocco": ["MAR", "SAH"],
    "Serbia": ["SRB", "KOS"],
}


def fetch(url: str, cache_dir: str) -> bytes:
    os.makedirs(cache_dir, exist_ok=True)
    path = os.path.join(cache_dir, urllib.parse.quote(url, safe="")[-120:])
    if os.path.exists(path):
        with open(path, "rb") as fh:
            return fh.read()
    with urllib.request.urlopen(url, timeout=120) as r:
        data = r.read()
    with open(path, "wb") as fh:
        fh.write(data)
    return data


def owid_csv(name: str, cache_dir: str) -> list[dict]:
    url = OWID_BASE + urllib.parse.quote(f"{name}/{name}.csv")
    return list(csv.DictReader(io.StringIO(fetch(url, cache_dir).decode("utf-8"))))


def main() -> None:
    here = os.path.dirname(os.path.abspath(__file__))
    ap = argparse.ArgumentParser()
    ap.add_argument("--data-dir", help="directory holding ne_10m_admin_0_countries.geojson")
    ap.add_argument("--cache", default=os.path.join(here, ".cache"))
    ap.add_argument("--out", default=os.path.join(here, "historical_population.csv"))
    a = ap.parse_args()

    local = a.data_dir and os.path.join(a.data_dir, "ne_10m_admin_0_countries.geojson")
    if local and os.path.exists(local):
        with open(local, encoding="utf-8") as fh:
            ne = json.load(fh)["features"]
    else:
        ne = json.loads(fetch(NE_ADMIN0, a.cache))["features"]

    countries = {}
    by_name = {}
    for f in ne:
        p = f["properties"]
        if p["CONTINENT"] == "Antarctica":
            continue
        code = p["ADM0_A3"]
        countries[code] = {
            "name": p["ADMIN"],
            "pop": float(p.get("POP_EST") or 0.0),
            "continent": CONTINENT[p["CONTINENT"]],
        }

    # Own names first, so "United Kingdom" means GBR and not a territory whose
    # sovereign field also says "United Kingdom".
    for keys in (("ADMIN", "NAME", "NAME_LONG", "GEOUNIT", "BRK_NAME", "FORMAL_EN"), ("SOVEREIGNT",)):
        for f in ne:
            p = f["properties"]
            if p["CONTINENT"] == "Antarctica":
                continue
            for k in keys:
                if p.get(k):
                    by_name.setdefault(p[k].lower(), p["ADM0_A3"])

    def members(entity: str) -> list[str]:
        if entity in AGGREGATES:
            return [c for c in AGGREGATES[entity] if c in countries]
        code = by_name.get(entity.lower())
        return [code] if code else []

    def spread(entity: str, value: float, into: dict, src: str, srcmap: dict) -> None:
        mem = members(entity)
        total = sum(countries[c]["pop"] for c in mem) or 1.0
        for c in mem:
            into[c] = into.get(c, 0.0) + value * countries[c]["pop"] / total
            srcmap[c] = src

    madd = owid_csv(MADDISON, a.cache)
    clio = owid_csv(CLIO, a.cache)
    hyde = owid_csv(HYDE, a.cache)
    clio_col = [k for k in clio[0] if k not in ("Entity", "Year")][0]
    hyde_col = "Global Population by Region (HYDE (2016) and UN (2017))"

    pops = {e: {} for e in ERAS}
    srcs = {e: {} for e in ERAS}
    for r in madd:
        if r["Year"] in ERAS and r["Population"]:
            spread(r["Entity"], float(r["Population"]), pops[r["Year"]], "Maddison", srcs[r["Year"]])
    for r in clio:
        if r["Year"] == "1500" and r[clio_col]:
            if all(c not in pops["1500"] for c in members(r["Entity"])):
                tmp = {}
                spread(r["Entity"], float(r[clio_col]), tmp, "Clio", srcs["1500"])
                pops["1500"].update(tmp)

    cont_total = {e: {} for e in ERAS}
    for r in hyde:
        for e in ERAS:
            if r["Year"] == HYDE_YEAR[e] and r[hyde_col]:
                cont_total[e][r["Entity"]] = float(r[hyde_col])

    shares = {c: [] for c in countries}
    for e in ERAS:
        covered = pops[e]
        for cont, total in cont_total[e].items():
            inside = [c for c in countries if countries[c]["continent"] == cont]
            left = [c for c in inside if c not in covered]
            used = sum(covered[c] for c in inside if c in covered)
            remainder = max(total - used, 0.05 * total)
            mpop = sum(countries[c]["pop"] for c in left) or 1.0
            for c in left:
                covered[c] = remainder * countries[c]["pop"] / mpop
                srcs[e][c] = "HYDE remainder"
        world = sum(cont_total[e].values())
        for c in countries:
            shares[c].append(covered.get(c, 0.0) / world)

    world_now = sum(v["pop"] for v in countries.values())
    rows = []
    for c, v in sorted(countries.items()):
        hist = sum(shares[c]) / len(shares[c])
        modern = v["pop"] / world_now
        ratio = hist / modern if modern > 0 else 1.0
        rows.append([c, v["name"]] + [round(pops[e].get(c, 0.0)) for e in ERAS]
                    + [srcs[e].get(c, "") for e in ERAS]
                    + [f"{hist:.6f}", f"{modern:.6f}", f"{ratio:.4f}"])
    with open(a.out, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["adm0_a3", "name", "pop_1", "pop_1000", "pop_1500",
                    "source_1", "source_1000", "source_1500",
                    "historical_share", "modern_share", "ratio"])
        w.writerows(rows)
    print(f"wrote {len(rows)} countries to {a.out}")


if __name__ == "__main__":
    main()
