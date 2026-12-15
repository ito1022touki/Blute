"""Import generated art sheets (see assets/art/ART_PROMPTS.md) into the game.

  python3 tools/import_art.py SHEET_NAME IMAGE      # one sheet
  python3 tools/import_art.py --inbox DIR           # every DIR/<sheet_name>.png|jpg|webp

Sheet names are the ones in ART_PROMPTS.md: ui_kit, icons_res, icons_bld,
icons_dip, icons_mil, tex_<terrain>, faces_<culture>, towns_<culture>,
fx_battle, fx_siege, or an event scene name (court, drought ...).

What it does: finds the background key (pure green or magenta, read from the
corners), keys it out with a soft edge and removes the colour spill, cuts every
cell or element by where its pixels are rather than by exact grid lines (the
generator never draws a perfect grid), trims, centres on a square and writes a
few pre-scaled sizes so small icons stay crisp without mipmaps. Terrain
textures are made seamless. Anything missing keeps the code-drawn art in game.
"""
import json
import os
import sys

import numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage

ROOT = "assets/art"

ICON_SHEETS = {
    "icons_res": ["gold", "food", "production", "research", "prestige",
                  "population", "manpower", "legitimacy", "stability", "trade",
                  "horses", "iron", "elephants", "stone", "wood",
                  "amphora", "salt", "murex", "archery", "navy",
                  "war", "peace", "supply", "fortification", "time"],
    "icons_bld": ["farm", "market", "barracks", "walls", "temple",
                  "library", "aqueduct", "harbor", "road", "fortress",
                  "palace", "mine", "workshop", "stable", "theatre",
                  "w_pharos", "w_library", "w_colosseum", "w_pantheon", "w_great_wall",
                  "w_terracotta", "w_stupa", "w_royal_road", "granary", "shipyard"],
    "icons_dip": ["alliance", "treaty", "declare_war", "gift", "break",
                  "envoy", "tribute", "vassal", "revolt", "coup",
                  "civil_war", "plague", "famine", "battle", "siege",
                  "captured", "new_ruler", "omen", "research_done", "building_done",
                  "army_trained", "alert", "notice", "unrest", "golden_age"],
    "icons_mil": ["spear", "sword", "levy", "bow", "sling",
                  "light_cav", "cavalry", "horse_archer", "chariot", "elephant",
                  "catapult", "ship", "general", "ram", "wagon",
                  "stance_offensive", "stance_balanced", "stance_defensive", "rest", "march",
                  "tech_military", "tech_economy", "tech_culture", "tech_statecraft", "tech_science"],
}
ICON_SIZES = [32, 64, 128]

FACES = ["king_young", "king_old", "queen_young", "queen_old",
         "general_young", "general_old", "priest", "scholar"]
TOWNS = ["hamlet", "village", "town", "city"]
FX = {
    "fx_battle": ["dust", "clash", "arrows", "shields", "banner_fall", "rout"],
    "fx_siege": ["smoke_wall", "tower", "catapult", "burning_gate", "surrender", "camp"],
}
# ui_kit rows, top to bottom, left to right, as the prompt orders them
UI_ROWS = [["frame_l", "frame_m", "frame_s"],
           ["topbar", "minimap"],
           ["btn_normal", "btn_hover", "btn_pressed", "iconbtn_normal", "iconbtn_hover", "iconbtn_pressed"],
           ["tab_active", "tab_inactive", "scroll", "divider"]]


# ---------------------------------------------------------------- keying

def load_rgb(path):
    return np.asarray(Image.open(path).convert("RGB")).astype(np.float32)


def detect_key(rgb):
    h, w = rgb.shape[:2]
    k = max(4, min(h, w) // 40)
    corners = np.concatenate([rgb[:k, :k].reshape(-1, 3), rgb[:k, -k:].reshape(-1, 3),
                              rgb[-k:, :k].reshape(-1, 3), rgb[-k:, -k:].reshape(-1, 3)])
    r, g, b = np.median(corners, axis=0)
    if g - max(r, b) > 60:
        return "green"
    if min(r, b) - g > 60:
        return "magenta"
    return None


def alpha_of(rgb, key):
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    if key == "green":
        excess = g - np.maximum(r, b)
    elif key == "magenta":
        excess = np.minimum(r, b) - g
    else:
        return np.ones(rgb.shape[:2], np.float32)
    return 1.0 - np.clip((excess - 40.0) / 90.0, 0.0, 1.0)


def despill(rgb, key):
    out = rgb.copy()
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    if key == "green":
        lim = np.maximum(r, b)
        out[..., 1] = np.where(g > lim, lim + (g - lim) * 0.15, g)
    elif key == "magenta":
        lim = g + 30
        out[..., 0] = np.where(r > lim, lim + (r - lim) * 0.25, r)
        out[..., 2] = np.where(b > lim, lim + (b - lim) * 0.25, b)
    return out


def rgba(rgb, key):
    a = alpha_of(rgb, key)
    col = despill(rgb, key)
    return np.dstack([col, a * 255.0]).clip(0, 255).astype(np.uint8)


def hide_mark(rgb, key):
    """The generator's sparkle sits in the bottom-right corner; paint it over."""
    if key is None:
        return
    h, w = rgb.shape[:2]
    fill = [0, 255, 0] if key == "green" else [255, 0, 255]
    rgb[int(h * 0.94):, int(w * 0.94):] = fill


# ---------------------------------------------------------------- cutting

def blobs(rgb, key, grow):
    a = alpha_of(rgb, key) > 0.5
    lab, n = ndimage.label(ndimage.binary_dilation(a, iterations=grow))
    out = []
    for i, sl in enumerate(ndimage.find_objects(lab), start=1):
        if sl is None:
            continue
        m = (lab[sl] == i) & a[sl]
        cnt = int(m.sum())
        if cnt < 60:
            continue
        ys, xs = np.nonzero(m)
        out.append({"box": [sl[0].start + ys.min(), sl[0].start + ys.max() + 1,
                            sl[1].start + xs.min(), sl[1].start + xs.max() + 1],
                    "cy": sl[0].start + ys.mean(), "cx": sl[1].start + xs.mean(), "n": cnt})
    return out


def grid_cut(rgb, key, cols, rows, grow=8):
    """Boxes per cell, from the pixels whose blob centre falls in that cell."""
    h, w = rgb.shape[:2]
    cells = {}
    for b in blobs(rgb, key, grow):
        c = int(min(rows - 1, b["cy"] // (h / rows))) * cols + int(min(cols - 1, b["cx"] // (w / cols)))
        y0, y1, x0, x1 = b["box"]
        if c in cells:
            o = cells[c]
            cells[c] = [min(o[0], y0), max(o[1], y1), min(o[2], x0), max(o[3], x1)]
        else:
            cells[c] = [y0, y1, x0, x1]
    return cells


def crop(rgb, key, box, pad=3):
    h, w = rgb.shape[:2]
    y0, y1, x0, x1 = box
    y0, y1, x0, x1 = max(0, y0 - pad), min(h, y1 + pad), max(0, x0 - pad), min(w, x1 + pad)
    return Image.fromarray(rgba(rgb[y0:y1, x0:x1], key), "RGBA")


def square(im, margin=0.04):
    side = int(max(im.size) * (1 + margin * 2))
    can = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    can.paste(im, ((side - im.size[0]) // 2, (side - im.size[1]) // 2), im)
    return can


def save_sizes(im, folder, name, sizes):
    os.makedirs(folder, exist_ok=True)
    for s in sizes:
        im.resize((s, s), Image.LANCZOS).save(f"{folder}/{name}_{s}.png", optimize=True)


# ---------------------------------------------------------------- sheet kinds

def do_icons(sheet, rgb, key, report):
    names = ICON_SHEETS[sheet]
    cells = grid_cut(rgb, key, 5, 5)
    for i, name in enumerate(names):
        if i not in cells:
            report["missing"].append(name)
            continue
        save_sizes(square(crop(rgb, key, cells[i])), f"{ROOT}/icons", name, ICON_SIZES)
        report["made"].append(name)


def do_grid(rgb, key, cols, rows, names, folder, sizes, prefix=""):
    cells = grid_cut(rgb, key, cols, rows, grow=14)
    made, missing = [], []
    for i, name in enumerate(names):
        if i not in cells:
            missing.append(name)
            continue
        save_sizes(square(crop(rgb, key, cells[i]), 0.02), folder, prefix + name, sizes)
        made.append(name)
    return made, missing


def do_faces(sheet, rgb, report):
    """Portraits sit on a painted backdrop, so cut the plain grid, a little inset."""
    culture = sheet[len("faces_"):]
    h, w = rgb.shape[:2]
    ch, cw = h / 2, w / 4
    folder = f"{ROOT}/faces/{culture}"
    os.makedirs(folder, exist_ok=True)
    for i, name in enumerate(FACES):
        r, c = divmod(i, 4)
        inset = 0.04
        y0, y1 = int(r * ch + ch * inset), int((r + 1) * ch - ch * inset)
        x0, x1 = int(c * cw + cw * inset), int((c + 1) * cw - cw * inset)
        im = Image.fromarray(rgb[y0:y1, x0:x1].clip(0, 255).astype(np.uint8), "RGB")
        side = min(im.size)
        im = im.crop(((im.size[0] - side) // 2, 0, (im.size[0] + side) // 2, side))
        for s in (128, 256):
            im.resize((s, s), Image.LANCZOS).save(f"{folder}/{name}_{s}.png", optimize=True)
        report["made"].append(f"{culture}/{name}")


def do_texture(sheet, path, report):
    terrain = sheet[len("tex_"):]
    im = Image.open(path).convert("RGB")
    side = min(im.size)
    im = im.crop(((im.size[0] - side) // 2, (im.size[1] - side) // 2,
                  (im.size[0] + side) // 2, (im.size[1] + side) // 2)).resize((512, 512), Image.LANCZOS)
    a = np.asarray(im).astype(np.float32)
    # blend with a half-offset copy whose weight is zero on the edges, so the
    # edges come from the copy's continuous middle and the tile wraps cleanly
    rolled = np.roll(np.roll(a, 256, 0), 256, 1)
    t = np.sin(np.linspace(0, np.pi, 512)) ** 0.6
    wgt = (t[:, None] * t[None, :])[..., None]
    out = a * wgt + rolled * (1 - wgt)
    os.makedirs(f"{ROOT}/terrain", exist_ok=True)
    Image.fromarray(out.clip(0, 255).astype(np.uint8)).save(f"{ROOT}/terrain/{terrain}.png", optimize=True)
    mean = out.reshape(-1, 3).mean(0)
    report["made"].append(terrain)
    report["mean"] = "#%02x%02x%02x" % tuple(int(v) for v in mean)


def do_ui_kit(rgb, key, report):
    parts = [b for b in blobs(rgb, key, 6) if b["n"] > 400]
    parts.sort(key=lambda b: b["cy"])
    rows, cur = [], []
    for b in parts:
        # a new row starts when this blob's top is below the current row's centre band
        if cur and b["box"][0] > np.mean([p["cy"] for p in cur]) and \
                b["cy"] > max(p["box"][1] for p in cur) - 4:
            rows.append(cur)
            cur = []
        cur.append(b)
    if cur:
        rows.append(cur)
    folder = f"{ROOT}/ui"
    os.makedirs(folder, exist_ok=True)
    expect = [len(r) for r in UI_ROWS]
    got = [len(r) for r in rows]
    if got != expect:
        report["note"] = f"rows found {got}, expected {expect}; saved as part_NN for a manual look"
        k = 0
        for r in rows:
            for b in sorted(r, key=lambda b: b["cx"]):
                crop(rgb, key, b["box"]).save(f"{folder}/part_{k:02d}.png", optimize=True)
                k += 1
        return
    for r, names in zip(rows, UI_ROWS):
        for b, name in zip(sorted(r, key=lambda b: b["cx"]), names):
            im = crop(rgb, key, b["box"], pad=1)
            # keep it big enough for 9-slice stretching but not wasteful
            k = min(1.0, 512 / max(im.size))
            if k < 1.0:
                im = im.resize((round(im.size[0] * k), round(im.size[1] * k)), Image.LANCZOS)
            im.save(f"{folder}/{name}.png", optimize=True)
            report["made"].append(name)


def do_event(scene, path, report):
    im = Image.open(path).convert("RGB")
    # the scroll shows 520x210; keep 2x for sharp moments on big screens
    tw, th = 1040, 420
    k = max(tw / im.size[0], th / im.size[1])
    im = im.resize((round(im.size[0] * k), round(im.size[1] * k)), Image.LANCZOS)
    x0, y0 = (im.size[0] - tw) // 2, int((im.size[1] - th) * 0.4)
    im = im.crop((x0, y0, x0 + tw, y0 + th))
    os.makedirs(f"{ROOT}/events", exist_ok=True)
    im.save(f"{ROOT}/events/{scene}.jpg", quality=88)
    report["made"].append(scene)


# ---------------------------------------------------------------- driver

def import_sheet(sheet, path):
    report = {"sheet": sheet, "made": [], "missing": []}
    if sheet.startswith("tex_"):
        do_texture(sheet, path, report)
        return report
    if sheet.startswith("faces_"):
        do_faces(sheet, load_rgb(path), report)
        return report
    rgb = load_rgb(path)
    key = detect_key(rgb)
    report["key"] = key
    if sheet in ICON_SHEETS or sheet.startswith("towns_") or sheet in FX or sheet == "ui_kit":
        if key is None:
            report["note"] = "no green or magenta background found in the corners"
            return report
        hide_mark(rgb, key)
    if sheet in ICON_SHEETS:
        do_icons(sheet, rgb, key, report)
    elif sheet.startswith("towns_"):
        culture = sheet[len("towns_"):]
        report["made"], report["missing"] = do_grid(rgb, key, 4, 1, TOWNS, f"{ROOT}/towns/{culture}", [64, 128, 256])
    elif sheet in FX:
        report["made"], report["missing"] = do_grid(rgb, key, 3, 2, FX[sheet], f"{ROOT}/fx", [64, 128])
    elif sheet == "ui_kit":
        do_ui_kit(rgb, key, report)
    else:
        do_event(sheet, path, report)
    return report


def main(argv):
    jobs = []
    if argv[1] == "--inbox":
        for f in sorted(os.listdir(argv[2])):
            stem, ext = os.path.splitext(f)
            if ext.lower() in (".png", ".jpg", ".jpeg", ".webp"):
                jobs.append((stem, os.path.join(argv[2], f)))
    else:
        jobs.append((argv[1], argv[2]))
    for sheet, path in jobs:
        print(json.dumps(import_sheet(sheet, path), ensure_ascii=False))


if __name__ == "__main__":
    main(sys.argv)
