#!/usr/bin/env python3
"""Where a character's thread ends in its thread poses: the hand that holds it (or the scruff of a neck).

On its thread a character is hung by that point (DeskCharacter.swift), so the thread is drawn right up to its hand.
The point is measured in each still of Resources/Characters/<id>/art (desk-reach, desk-swing, desk-swingB, desk-lower)
by a rule for that character (RULES), and kept in the pack's manifest as "desktop": { "grips": { pose: [x, y] } },
from 0 to 1 from the top left of the still. Run this after make.py when the art of a thread pose has changed.
Needs Pillow, numpy and scipy.

  python3 Scripts/character-art/grips.py                 list the grips, and say which differ from the manifests
  python3 Scripts/character-art/grips.py --write         write them into the manifests
  python3 Scripts/character-art/grips.py --sheet F.png   also draw every thread pose with its grip marked, to look at
"""
import json, math, os, sys
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
PACKS = os.path.normpath(os.path.join(HERE, "..", "..", "Resources", "Characters"))
POSES = ("reach", "swing", "swingB", "lower")
# How the hand is found in a still, on the figure itself (not on a spark that floats beside it):
#   ("dir", degrees)   the point of the outline that is furthest that way (90 = straight up, 0 = to the right)
#   ("lefttop", part)  the highest point in the leftmost part of the figure's width (an arm held up at its left)
#   ("col", x)         the top of the outline in the column at x (0 to 1 across the still)
ARM = {"reach": ("dir", 110), "swing": ("dir", 90), "lower": ("dir", 90)}        # one long arm up, the highest thing there is
LEFT = {"reach": ("lefttop", .14), "swing": ("lefttop", .14), "lower": ("lefttop", .14)}   # the arm is up at its left; something else is higher
RULES = {"wisp": ARM, "tot": ARM, "dot": LEFT, "bloom": LEFT,
         # By the scruff of the neck: between the ears from the front, behind the head from the side.
         "pip": {"reach": ("col", .5323), "swing": ("col", .47), "swingB": ("col", .47), "lower": ("dir", 90)},
         "kit": {"reach": ("col", .5), "swing": ("col", .5), "swingB": ("col", .5), "lower": ("col", .5)}}
IN = 6   # the grip is this many pixels in from the outline, so that the thread ends on the hand


def grip(image, rule):
    solid = np.array(image.getchannel("A")) > 40
    parts, n = ndimage.label(solid)
    body = parts == 1 + int(np.argmax(ndimage.sum(solid, parts, range(1, n + 1))))
    ys, xs = np.nonzero(body)
    kind, v = rule
    if kind == "dir":
        t = math.radians(v)
        i = int(np.argmax(xs * math.cos(t) - ys * math.sin(t)))
        return xs[i] - IN * math.cos(t), ys[i] + IN * math.sin(t)
    if kind == "lefttop":
        left = xs.min()
        near = xs <= left + v * (xs.max() - left)
        i = int(np.argmin(np.where(near, ys, 10 ** 6)))
        return float(xs[i]), ys[i] + IN
    x = int(v * image.width)
    return float(x), float(np.nonzero(body[:, x])[0][0]) + IN + 1


def main():
    args = sys.argv[1:]
    sheet = args[args.index("--sheet") + 1] if "--sheet" in args else None
    found, tiles, differ = {}, [], 0
    for pack, rules in RULES.items():
        found[pack] = {}
        for pose in POSES:
            path = os.path.join(PACKS, pack, "art", f"desk-{pose}.png")
            if pose not in rules or not os.path.exists(path):
                continue
            image = Image.open(path).convert("RGBA")
            x, y = grip(image, rules[pose])
            found[pack][pose] = [round(x / image.width, 4), round(y / image.height, 4)]
            if sheet:
                d = ImageDraw.Draw(image)
                d.line([(x, 0), (x, y)], fill=(120, 120, 120, 255), width=3)
                d.ellipse([x - 5, y - 5, x + 5, y + 5], outline=(255, 0, 0, 255), width=2)
                tiles.append((pack, pose, image))
    for pack, grips in found.items():
        path = os.path.join(PACKS, pack, "manifest.json")
        manifest = json.load(open(path))
        same = manifest.get("desktop", {}).get("grips") == grips
        differ += not same
        print(pack, json.dumps(grips), "" if same else "(differs from the manifest)")
        if "--write" in args and not same:
            desktop = manifest["desktop"]
            desktop.pop("grips", None)
            desktop["grips"] = grips
            with open(path, "w") as f:
                json.dump(manifest, f, indent=2, ensure_ascii=False)
                f.write("\n")
    if sheet:
        w, h = 496, 480
        page = Image.new("RGB", (w * len(POSES), h * len(RULES)), (230, 230, 230))
        for pack, pose, image in tiles:
            x, y = POSES.index(pose) * w, list(RULES).index(pack) * h
            page.paste(image, (x + (w - image.width) // 2, y + (h - image.height) // 2), image)
        page.resize((page.width * 3 // 8, page.height * 3 // 8), Image.LANCZOS).save(sheet)
    if "--write" not in args and differ:
        sys.exit(1)


if __name__ == "__main__":
    main()
