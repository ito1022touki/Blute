#!/usr/bin/env python3
"""Give every landmass that no sea lane reaches (islands such as Okinawa) sea lanes to
the nearest coasts of other landmasses, so armies with 항해술 and ships can get there.
Adds to data/map/sea_links.json; run tools/build_sea_routes.py afterwards.
Run from the repo root: python3 tools/add_island_links.py"""
import json, math
prov = json.load(open("data/map/provinces.json"))
W = prov["map"]["width"]
P = {p["id"]: p for p in prov["provinces"]}
L = json.load(open("data/map/sea_links.json"))
links = [tuple(l) for l in L["links"]]
have = set()
for a, b in links:
    have.add(a); have.add(b)
MAXD = 300.0      # px; the map is 8192 px around, so about 13 degrees

def dist(a, b):
    ax, ay = P[a]["center"]; bx, by = P[b]["center"]
    dx = abs(ax - bx); dx = min(dx, W - dx)
    return math.hypot(dx, ay - by)

comp = {}
for pid in P:
    if pid in comp:
        continue
    stack = [pid]; comp[pid] = pid
    while stack:
        q = stack.pop()
        for r in P[q].get("neighbors", []):
            if r in P and r not in comp:
                comp[r] = pid; stack.append(r)
groups = {}
for pid, c in comp.items():
    groups.setdefault(c, []).append(pid)
coastal = [p for p in P if P[p].get("coastal")]
added = []
pairset = set(frozenset(l) for l in links)
for c, members in groups.items():
    if any(m in have for m in members):
        continue
    mc = [m for m in members if P[m].get("coastal")] or members
    cands = []
    for a in mc:
        for b in coastal:
            if comp[b] == c:
                continue
            d = dist(a, b)
            if d <= MAXD:
                cands.append((d, a, b))
    cands.sort()
    used_comp = set()
    for d, a, b in cands:
        if comp[b] in used_comp:
            continue
        if frozenset((a, b)) in pairset:
            continue
        added.append((a, b)); pairset.add(frozenset((a, b))); used_comp.add(comp[b])
        if len(used_comp) >= 2:
            break
L["links"] = [list(l) for l in links] + [list(l) for l in added]
json.dump(L, open("data/map/sea_links.json", "w"))
print("landmasses without a lane:", sum(1 for c, m in groups.items() if not any(x in have for x in m)))
print("added", len(added), "lanes; e.g.", [(P[a]["name"], P[b]["name"], round(dist(a, b))) for a, b in added if 1768 in (a, b)])
