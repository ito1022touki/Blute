"""Cut unit figures out of a green-screen sheet (or single images) into
assets/units/<id>.png with alpha.

  python3 tools/cut_units.py SHEET.png            # 4x3 sheet in ORDER
  python3 tools/cut_units.py --single ID IMG.png  # one figure per image

Pure #00FF00 background is keyed out with a soft edge, green spill on the
rim is removed, the figure is trimmed and scaled to a common height scale so
small and big units keep their relative size.
"""
import sys
import numpy as np
from PIL import Image
from scipy import ndimage

ORDER = ["spearman", "levy", "swordsman", "archer",
         "slinger", "light_cav", "cavalry", "horse_archer",
         "chariot", "elephant", "siege", "trireme"]
OUT = "assets/units"
MAX_SIDE = 256


def alpha_of(rgb):
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    # how much greener than the other two channels
    excess = g - np.maximum(r, b)
    a = 1.0 - np.clip((excess - 40.0) / 90.0, 0.0, 1.0)
    return a


def despill(rgb):
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    lim = np.maximum(r, b)
    g2 = np.where(g > lim, lim + (g - lim) * 0.15, g)
    out = rgb.copy()
    out[..., 1] = g2
    return out


def cut(rgb, mask_box):
    y0, y1, x0, x1 = mask_box
    sub = rgb[y0:y1, x0:x1]
    a = alpha_of(sub)
    col = despill(sub)
    rgba = np.dstack([col, a * 255.0]).clip(0, 255).astype(np.uint8)
    return Image.fromarray(rgba, "RGBA")


def components(rgb):
    a = alpha_of(rgb) > 0.5
    # merge thin parts (spears, strings, sling stones) with their owner
    grown = ndimage.binary_dilation(a, iterations=10)
    lab, n = ndimage.label(grown)
    return a, lab, n


def sheet(path, cols=4, rows=3):
    rgb = np.asarray(Image.open(path).convert("RGB")).astype(np.float32)
    h, w = rgb.shape[:2]
    a, lab, n = components(rgb)
    cells = {}
    for i in range(1, n + 1):
        ys, xs = np.nonzero((lab == i) & a)
        if len(ys) < 30:
            continue
        cy, cx = ys.mean(), xs.mean()
        cell = int(cy // (h / rows)) * cols + int(cx // (w / cols))
        box = cells.get(cell)
        nb = [ys.min(), ys.max() + 1, xs.min(), xs.max() + 1]
        if box is None:
            cells[cell] = nb
        else:
            cells[cell] = [min(box[0], nb[0]), max(box[1], nb[1]), min(box[2], nb[2]), max(box[3], nb[3])]
    out = {}
    for cell, box in cells.items():
        if cell < len(ORDER):
            p = 2
            box = [max(0, box[0] - p), min(h, box[1] + p), max(0, box[2] - p), min(w, box[3] + p)]
            out[ORDER[cell]] = cut(rgb, box)
    return out


def single(path):
    rgb = np.asarray(Image.open(path).convert("RGB")).astype(np.float32)
    h, w = rgb.shape[:2]
    # the generator's sparkle mark sits in the bottom-right corner
    rgb[int(h * 0.88):, int(w * 0.88):] = [0, 255, 0]
    a = alpha_of(rgb) > 0.5
    ys, xs = np.nonzero(a)
    return cut(rgb, [ys.min(), ys.max() + 1, xs.min(), xs.max() + 1])


def save(figs):
    # one scale for the whole set, so an elephant stays bigger than a spearman
    biggest = max(max(im.size) for im in figs.values())
    k = MAX_SIDE / biggest
    for uid, im in figs.items():
        size = (max(1, round(im.size[0] * k)), max(1, round(im.size[1] * k)))
        im.resize(size, Image.LANCZOS).save(f"{OUT}/{uid}.png", optimize=True)
        print(uid, im.size, "->", size)


if __name__ == "__main__":
    if sys.argv[1] == "--single":
        save({sys.argv[2]: single(sys.argv[3])})
    else:
        save(sheet(sys.argv[1]))
