#!/usr/bin/env python3
"""Move each country's people into its known cities.

build_scenarios.py spreads a country's population over its provinces by area and
terrain. That puts millions in Tibet and almost nobody in Tokyo. This step keeps
every country's total, takes the recorded city populations out of it first, and
spreads the rest over the provinces. The province map was already cut finer where
people lived (tools/mapgen), so each province gets a roughly equal share, adjusted
for terrain and coast and only weakly for size (area^0.25):

  modern : Natural Earth POP_MAX (metro figures, counted at 70% because metros
           spill over province lines), at most 60% of the country
  ancient: the curated city estimates in ancient_cities.csv, at most 35%

The area-based figures are kept as `province_pop_area`, so running this again
gives the same result. Run after build_scenarios.py and build_cities.py.
"""
import json
import os
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))

SPREAD = {"plains": 1.0, "hills": 0.8, "marsh": 0.6, "mountains": 0.5, "desert": 0.15,
          "tundra": 0.1, "ice": 0.0}

RULES = {
    "modern": {"sources": {"ne"}, "factor": 0.7, "cap": 0.6},
    "ancient": {"sources": {"curated"}, "factor": 1.0, "cap": 0.35},
}


def settle(scen: dict, cities: list, provinces: list) -> None:
    rule = RULES[scen["era"]]
    base = scen.get("province_pop_area") or list(scen["province_pop"])
    scen["province_pop_area"] = base
    country = {p["id"]: p["country"] for p in provinces}
    weight = defaultdict(float)
    for p in provinces:
        w = SPREAD.get(p["terrain"], 0.5) * max(p["area_km2"], 1.0) ** 0.25
        weight[p["id"]] = w * (1.25 if p["coastal"] else 1.0)
    wsum = defaultdict(float)
    for pid, w in weight.items():
        wsum[country.get(pid)] += w
    city_k = defaultdict(float)
    for c in cities:
        if c.get("source") in rule["sources"] and c.get("pop_k", 0) > 0:
            city_k[c["pid"]] += c["pop_k"] * rule["factor"]
    total = defaultdict(float)
    in_cities = defaultdict(float)
    for pid in range(1, len(base)):
        total[country.get(pid)] += base[pid]
        in_cities[country.get(pid)] += city_k.get(pid, 0.0)
    scale = {}
    for k, t in total.items():
        c = in_cities[k]
        scale[k] = min(1.0, rule["cap"] * t / c) if c > 0 else 0.0
    out = [0.0] * len(base)
    for pid in range(1, len(base)):
        k = country.get(pid)
        t = total[k]
        if t <= 0:
            continue
        rest = t - in_cities[k] * scale[k]
        share = weight[pid] / wsum[k] if wsum[k] > 0 else base[pid] / t
        out[pid] = round(rest * share + city_k.get(pid, 0.0) * scale[k], 1)
    scen["province_pop"] = out
    if scen["era"] == "modern":
        # The capital is the province of the country's real capital city when the
        # data has one, instead of its most populous province.
        caps = defaultdict(list)
        for c in cities:
            if c.get("capital"):
                caps[country.get(c["pid"])].append(c)
        for n in scen["nations"]:
            mine = set(n["provinces"])
            pick = [c for c in caps.get(n["tag"], []) if c["pid"] in mine]
            pick = pick or [c for k in caps for c in caps[k] if c["pid"] in mine]
            if pick:
                n["capital"] = max(pick, key=lambda c: c.get("pop_k", 0))["pid"]


def main() -> None:
    with open(os.path.join(ROOT, "data", "map", "provinces.json"), encoding="utf-8") as fh:
        provinces = json.load(fh)["provinces"]
    for era in ("ancient", "modern"):
        sp = os.path.join(ROOT, "data", "scenarios", f"{era}.json")
        with open(sp, encoding="utf-8") as fh:
            scen = json.load(fh)
        with open(os.path.join(ROOT, "data", "cities", f"{era}.json"), encoding="utf-8") as fh:
            cities = json.load(fh)["cities"]
        before = sum(scen["province_pop"])
        settle(scen, cities, provinces)
        with open(sp, "w", encoding="utf-8") as fh:
            json.dump(scen, fh, ensure_ascii=False, separators=(",", ":"))
        print(f"{era}: population {before / 1000:.0f} M -> {sum(scen['province_pop']) / 1000:.0f} M")


if __name__ == "__main__":
    main()
