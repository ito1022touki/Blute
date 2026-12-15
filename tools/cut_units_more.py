"""Cut the era and culture unit sheets (4x3 each) into assets/units/<id>.png.

  python3 tools/cut_units_more.py ERA_SHEET.png CULTURE_SHEET.png

Each sheet is scaled so its first foot soldier stands as tall as the
swordsman already in the game, so old and new figures match on the map.
Figures painted facing left are mirrored: the map faces them by movement.
"""
import sys
import numpy as np
from PIL import Image
import cut_units as cu

ERA = ["heavy_inf2", "heavy_inf3", "crossbowman", "comp_archer",
       "lancer", "cataphract", "armored_ha", "ballista",
       "trebuchet", "quinquereme", "dromon", "transport"]
CULTURE = ["legionary", "phalangite", "gallic_warrior", "germanic_warrior",
           "han_crossbow", "xiongnu_ha", "goguryeo_cav", "gojoseon_warrior",
           "parthian_ha", "savaran", "numidian_cav", "mauryan_bowman"]
FLIP = {"armored_ha", "dromon"}


def run(path, order):
    rgb_img = Image.open(path).convert("RGB")
    arr = np.asarray(rgb_img).copy()
    h, w = arr.shape[:2]
    arr[int(h * 0.93):, int(w * 0.93):] = [0, 255, 0]   # the generator's sparkle mark
    tmp = "/tmp/_sheet_clean.png"
    Image.fromarray(arr).save(tmp)
    cu.ORDER = order
    figs = cu.sheet(tmp)
    ref = Image.open(f"{cu.OUT}/swordsman.png")
    k = ref.size[1] / figs[order[0]].size[1]
    for uid, im in figs.items():
        if uid in FLIP:
            im = im.transpose(Image.FLIP_LEFT_RIGHT)
        size = (max(1, round(im.size[0] * k)), max(1, round(im.size[1] * k)))
        if max(size) > 320:
            s = 320 / max(size)
            size = (round(size[0] * s), round(size[1] * s))
        im.resize(size, Image.LANCZOS).save(f"{cu.OUT}/{uid}.png", optimize=True)
        print(uid, im.size, "->", size)
    missing = [u for u in order if u not in figs]
    if missing:
        print("MISSING", missing)


if __name__ == "__main__":
    run(sys.argv[1], ERA)
    run(sys.argv[2], CULTURE)
