"""Build the city lists for both scenarios.

    python3 tools/scenario/build_cities.py --ne ne_10m_populated_places.geojson \
        --pleiades DIR_WITH_places.csv_names.csv_places_place_types.csv

Modern (2026): Natural Earth 1:10m populated places (public domain). The largest
place in each province is its main city; places of a million or more and national
capitals are kept as extra notable cities. A province with no Natural Earth place
gets a main city named after the province itself (province names are city names).

Ancient (200 BC): two sources.
  * ancient_cities.csv, hand-picked major cities of c. 200 BC with rounded
    population estimates in the spirit of Chandler (1987) / Modelski (2003).
    Coordinates and figures are approximate; see the note column.
  * Pleiades (CC BY 3.0, pleiades.stoa.org): settlements whose Latin or Greek
    name is attested in a window around 200 BC give each remaining province of the
    Mediterranean and Near East a historical town name.
Pleiades covers the Greco-Roman world far better than China, India or the
Americas. So the economy never depends on whether a province has a named city:
every province has an urban core for the simulation, and the names here only
decide what is lettered on the map and which cities count as great ones.
"""
import argparse
import csv
import json
import math
import os
import unicodedata

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
LAT_TOP = 84.0


# ---------------------------------------------------------------- map lookup

class IdMap:
    def __init__(self):
        img = Image.open(os.path.join(ROOT, "data", "map", "province_ids.png")).convert("RGB")
        self.w, self.h = img.size
        self.px = img.load()
        self.dpp = 360.0 / self.w

    def xy(self, lat, lon):
        return (lon + 180.0) / self.dpp, (LAT_TOP - lat) / self.dpp

    def pid_at(self, x, y):
        xi, yi = int(x) % self.w, int(y)
        if yi < 0 or yi >= self.h:
            return 0
        r, g, b = self.px[xi, yi]
        return r + g * 256 + b * 65536

    def find(self, lat, lon, radius=5):
        """Province under the point, or the nearest one within a few pixels (coasts)."""
        x, y = self.xy(lat, lon)
        pid = self.pid_at(x, y)
        if pid:
            return pid, x, y
        best = None
        for r in range(1, radius + 1):
            for dx in range(-r, r + 1):
                for dy in (-r, r) if abs(dx) != r else range(-r, r + 1):
                    p = self.pid_at(x + dx, y + dy)
                    if p:
                        d = dx * dx + dy * dy
                        if best is None or d < best[0]:
                            best = (d, p)
            if best:
                return best[1], x, y
        return 0, x, y


# ---------------------------------------------------------------- Latin/Greek -> Hangul

_ONSET = {"g": 0, "n": 2, "d": 3, "l": 5, "r": 5, "m": 6, "b": 7, "v": 7, "s": 9, "": 11,
          "z": 12, "j": 12, "k": 15, "c": 15, "t": 16, "p": 17, "f": 17, "h": 18}
_VOWEL = {"a": 0, "e": 5, "i": 20, "o": 8, "u": 13, "eu": 18, "ya": 2, "ye": 7, "yo": 12, "yu": 17,
          "wa": 9, "we": 15, "wi": 16, "wo": 14}
_CODA = {"": 0, "k": 1, "n": 4, "l": 8, "m": 16, "p": 17, "ng": 21}
VOWELS = set("aeiou")


def _syl(onset, vowel, coda=""):
    return chr(0xAC00 + (_ONSET[onset] * 21 + _VOWEL[vowel]) * 28 + _CODA[coda])


def hangul(name: str) -> str:
    """Rough Korean transcription of a romanised Latin or Greek place name,
    following the spirit of the Korean loanword rules (Mediolanum -> 메디올라눔)."""
    s = unicodedata.normalize("NFKD", name.lower())
    s = "".join(c for c in s if not unicodedata.combining(c))
    words = []
    for w in s.replace("-", " ").split():
        w = "".join(c for c in w if c.isalpha())
        if not w:
            continue
        for a, b in (("ph", "f"), ("th", "t"), ("kh", "k"), ("ch", "k"), ("rh", "r"), ("ae", "e"),
                     ("oe", "e"), ("ou", "u"), ("qu", "kw"), ("x", "ks"), ("y", "i"), ("w", "v"),
                     ("c", "k")):
            w = w.replace(a, b)
        if w.startswith("j") or (w.startswith("i") and len(w) > 1 and w[1] in VOWELS):
            w = "y" + w[1:]
        words.append(_word(w))
    return " ".join(words)


def _word(w: str) -> str:
    out = []
    i, n = 0, len(w)
    pending = None   # syllable waiting for a possible coda: [onset, vowel]
    while i < n:
        c = w[i]
        if c in VOWELS or c == "y":
            onset = ""
            if c == "y" and i + 1 < n and w[i + 1] in "aeou":
                v = "y" + w[i + 1]
                i += 2
            else:
                v = c if c != "y" else "i"
                i += 1
            if pending:
                out.append(_syl(*pending))
            pending = [onset, v]
            continue
        # consonant
        nxt = w[i + 1] if i + 1 < n else ""
        if c == "k" and nxt == "v" and i + 2 < n and w[i + 2] in "aeio":   # qu-
            v = "w" + w[i + 2]
            if pending:
                out.append(_syl(*pending))
            pending = ["k", v]
            i += 3
            continue
        if c == nxt and c not in "lmn":
            i += 1
            continue
        if nxt in VOWELS or nxt == "y":
            # onset of the next syllable; an l between vowels doubles (Pella -> 펠라)
            if pending and c == "l":
                out.append(_syl(pending[0], pending[1], "l"))
                pending = None
            elif pending:
                out.append(_syl(*pending))
                pending = None
            if nxt == "y" and i + 2 < n and w[i + 2] in "aeou":
                pending = [c if c in _ONSET else "", "y" + w[i + 2]]
                i += 3
            else:
                pending = [c if c in _ONSET else "", nxt if nxt != "y" else "i"]
                i += 2
            continue
        # consonant before another consonant or at the end
        coda = ""
        if c in "lmn":
            coda = c
            if c == "n" and nxt in ("g", "k"):
                coda = "ng"
        if pending and coda:
            out.append(_syl(pending[0], pending[1], coda))
            pending = None
            i += 1
            continue
        if pending:
            out.append(_syl(*pending))
            pending = None
        if c in _ONSET:
            out.append(_syl(c, "eu" if c != "j" else "i"))
        i += 1
    if pending:
        out.append(_syl(*pending))
    return "".join(out)


# ---------------------------------------------------------------- modern

def build_modern(ne_path, idmap, provinces):
    with open(ne_path, encoding="utf-8") as fh:
        feats = json.load(fh)["features"]
    by_pid = {}
    for f in feats:
        p = f["properties"]
        pid, x, y = idmap.find(float(p["LATITUDE"]), float(p["LONGITUDE"]))
        if not pid:
            continue
        name = (p.get("NAME_KO") or "").strip() or hangul(p.get("NAMEASCII") or p["NAME"])
        by_pid.setdefault(pid, []).append({
            "name": name, "name_en": p.get("NAME_EN") or p["NAME"], "pid": pid,
            "x": round(x, 1), "y": round(y, 1), "pop_k": round(max(float(p.get("POP_MAX") or 0), 0) / 1000.0, 1),
            "capital": int(p.get("ADM0CAP") or 0) == 1, "source": "ne",
        })
    cities = []
    for pr in provinces:
        pid = pr["id"]
        places = sorted(by_pid.get(pid, []), key=lambda c: -c["pop_k"])
        if not places:
            cx, cy = pr["center"]
            cities.append({"name": pr["name"], "name_en": pr["name_en"], "pid": pid, "x": cx, "y": cy,
                           "pop_k": 0, "capital": False, "source": "province", "main": True})
            continue
        main = dict(places[0], main=True)
        cities.append(main)
        extras = [c for c in places[1:] if c["pop_k"] >= 1000 or c["capital"]][:2]
        for c in extras:
            cities.append(dict(c, main=False))
    return cities


# ---------------------------------------------------------------- ancient

def build_ancient(pleiades_dir, idmap, provinces):
    cities = []
    taken = set()
    with open(os.path.join(HERE, "ancient_cities.csv"), encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            pid, x, y = idmap.find(float(r["lat"]), float(r["lon"]), 8)
            if not pid:
                print("  no province for", r["name_en"])
                continue
            cities.append({"name": r["name_ko"], "name_en": r["name_en"], "pid": pid, "x": round(x, 1),
                           "y": round(y, 1), "pop_k": float(r["pop_k"]), "capital": False,
                           "source": "curated", "main": pid not in taken})
            taken.add(pid)
    if pleiades_dir:
        def rows(name):
            with open(os.path.join(pleiades_dir, name), encoding="utf-8-sig") as fh:
                return list(csv.DictReader(fh))
        types = {}
        for r in rows("places_place_types.csv"):
            types.setdefault(r["place_id"], set()).add(r["place_type"])
        names = {}
        for r in rows("names.csv"):
            if r["language_tag"] not in ("la", "grc"):
                continue
            a, b = r["year_after_which"], r["year_before_which"]
            if not a and not b:
                continue          # undated names are often Roman imperial or later
            try:
                lo = int(a) if a else -3000
                hi = int(b) if b else 3000
            except ValueError:
                continue
            if lo > -150 or hi < -250:
                continue
            form = (r["romanized_form_1"] or "").split(",")[0].strip()
            late = ("Castra", "Col.", "Colonia", "Municipium", "Flavi", "Augusta", "Iulia", "Claudi",
                    "Forum Iulii", "Traian", "Hadrian", "Aureli", "Septimi", "Constant")
            if form and not form[0].islower() and not form.startswith(late):
                names.setdefault(r["place_id"], []).append((r["language_tag"], form))
        best = {}
        for r in rows("places.csv"):
            pid_s = r["id"]
            t = types.get(pid_s, set())
            if "settlement" not in t or r["location_precision"] != "precise" or pid_s not in names:
                continue
            try:
                lat, lon = float(r["representative_latitude"]), float(r["representative_longitude"])
            except ValueError:
                continue
            pid, x, y = idmap.find(lat, lon, 3)
            if not pid or pid in taken:
                continue
            forms = names[pid_s]
            la = [f for lang, f in forms if lang == "la"]
            form = la[0] if la else forms[0][1]
            # more attested names and more kinds of remains = better known place
            score = len(forms) * 2 + len(t) + (3 if "port" in t else 0)
            if pid not in best or score > best[pid][0]:
                best[pid] = (score, {"name": hangul(form), "name_en": form, "pid": pid, "x": round(x, 1),
                                     "y": round(y, 1), "pop_k": 0, "capital": False,
                                     "source": "pleiades:" + pid_s, "main": True})
        for pid in sorted(best):
            cities.append(best[pid][1])
    return cities


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ne", required=True)
    ap.add_argument("--pleiades", default=None)
    a = ap.parse_args()
    with open(os.path.join(ROOT, "data", "map", "provinces.json"), encoding="utf-8") as fh:
        provinces = json.load(fh)["provinces"]
    idmap = IdMap()
    os.makedirs(os.path.join(ROOT, "data", "cities"), exist_ok=True)
    for era, cities in (("modern", build_modern(a.ne, idmap, provinces)),
                        ("ancient", build_ancient(a.pleiades, idmap, provinces))):
        for i, c in enumerate(cities):
            c["id"] = i + 1
        with open(os.path.join(ROOT, "data", "cities", f"{era}.json"), "w", encoding="utf-8") as fh:
            json.dump({"era": era, "cities": cities}, fh, ensure_ascii=False, separators=(",", ":"))
        mains = sum(1 for c in cities if c["main"])
        print(f"{era}: {len(cities)} cities, {mains} provinces with a main city")


if __name__ == "__main__":
    main()
