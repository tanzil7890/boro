#!/usr/bin/env python3
"""Renders the art of Boro's built-in characters (Wisp, Bud, Bloom, Tot and Pip).

The poses are drawn with WebGL in headless Google Chrome, then saved as PNGs. For Bud and Bloom
shader.js has the shapes and the light and packs.js the poses. The figures (Wisp, Tot and Pip) are
drawn by figure-shader.js; their shapes and poses are in wisp.js, tot.js and pip.js. The handset and
the headset of Bud and Bloom (on a call, in a meeting) are in props.js and are laid over their
stills here. Each character has the stills of the notch's states, small ones for the Touch Bar, and
"desk-" stills for when it is out on the desktop. Needs Google Chrome and Pillow.

  python3 Scripts/character-art/make.py             write the stills into Resources/Characters/<id>/art
                                                    (a still that is already there and looks the same is left alone)
  python3 Scripts/character-art/make.py --out DIR   write them into DIR instead, to look at them first
  python3 Scripts/character-art/make.py --check     change nothing; list stills that differ from Resources

The manifests in Resources/Characters are written by hand and are not touched.
"""
import base64, io, os, shutil, subprocess, sys, tempfile
from PIL import Image, ImageChops

HERE = os.path.dirname(os.path.abspath(__file__))
PACKS = os.path.normpath(os.path.join(HERE, "..", "..", "Resources", "Characters"))
CHROME = os.environ.get("CHROME", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
IDS = ("wisp", "bud", "bloom", "tot", "pip")
# The pages that draw them: figures.html has Wisp, Tot and Pip, render.html has Bud and Bloom.
PAGES = ("figures.html", "render.html")
# The puff when a movie starts: where the balls sit around the body (x, y, size; in body widths).
PUFF = [(-.30, -.10, .20), (.33, -.16, .17), (-.16, -.36, .13), (.20, .12, .15), (-.36, .20, .11), (.40, .24, .09), (.02, -.30, .10)]


def drawn(page):
    """What one page drew: lines of "<id>/<name> <the PNG in base64>"."""
    profile = tempfile.mkdtemp(prefix="boro-art-")
    try:
        dom = subprocess.run([CHROME, "--headless=new", "--use-angle=metal", "--enable-gpu", "--ignore-gpu-blocklist", "--no-first-run",
                              "--allow-file-access-from-files", "--user-data-dir=" + profile, "--timeout=60000", "--dump-dom",
                              "file://" + os.path.join(HERE, page)], capture_output=True, text=True, timeout=180).stdout
    finally:
        shutil.rmtree(profile, ignore_errors=True)
    if '<pre id="o">' not in dom:
        sys.exit("Chrome returned no page. Is Google Chrome installed? (set CHROME to its binary)")
    text = dom[dom.index('<pre id="o">') + 12:dom.index("</pre>")]
    if text.startswith("ERR") or not text.strip():
        sys.exit(f"Rendering failed ({page}): " + (text or "nothing was drawn"))
    return text.strip().split("\n")


def render():
    """All stills as {"<id>/<name>": RGBA image}."""
    out = {}
    for page in PAGES:
        for line in drawn(page):
            name, b64 = line.split(" ", 1)
            out[name] = Image.open(io.BytesIO(base64.b64decode(b64))).convert("RGBA")
    # Bud and Bloom on a call and in a meeting: their props are drawn apart (props.js) and laid over the still.
    for name in [n for n in out if "/+" in n]:
        out[name.replace("/+", "/")].alpha_composite(out.pop(name))
    # Movie: the idle pose fading out, with a few balls of the same material drifting off.
    for pack in IDS:
        idle, ball = out[pack + "/idle"], out.pop(pack + "/_ball")
        ghost = idle.copy()
        ghost.putalpha(ghost.getchannel("A").point(lambda v: int(v * .34)))
        box = idle.getchannel("A").point(lambda v: 255 if v > 40 else 0).getbbox()
        width = box[2] - box[0]
        cx, cy = (box[0] + box[2]) / 2, box[3] - width * .5
        for dx, dy, size in PUFF:
            z = max(8, int(width * size * 1.9))
            b = ball.resize((z, z), Image.LANCZOS)
            b.putalpha(b.getchannel("A").point(lambda v: int(v * .92)))
            ghost.alpha_composite(b, (int(cx + dx * width - z / 2), int(cy + dy * width - z / 2)))
        out[pack + "/movie"] = ghost
    return out


def outline_box(image):
    return image.getchannel("A").point(lambda v: 255 if v > 24 else 0).getbbox()


def outside_idle(stills, leeway=15):
    """Poses that leave the idle pose's outline box by more than `leeway` pixels (5 pt): [(name, how)].
    On Home the idle pose fills the character's column, so those would be cut off or cover the cards."""
    bad = []
    for pack in IDS:
        left, top, right, _ = outline_box(stills[pack + "/idle"])
        for name, image in sorted(stills.items()):
            if not name.startswith(pack + "/") or "/tb-" in name or "/desk-" in name or name.endswith("/movie"):
                continue
            l, t, r, _ = outline_box(image)
            over = {"left": left - l, "right": r - right, "top": top - t}
            worst = {k: v for k, v in over.items() if v > leeway}
            if worst:
                bad.append((name, ", ".join(f"{v} px past the {k}" for k, v in worst.items())))
    return bad


def same(path, image):
    """The still at `path` looks like `image`. The graphics card may round a channel a step differently from run to
    run, and a sample on an outline may fall on the other side: so a few values may be off, and most by 2 at most."""
    if not os.path.exists(path):
        return False
    old = Image.open(path).convert("RGBA")
    if old.size != image.size:
        return False
    off = [v for v in ImageChops.difference(old, image).tobytes() if v > 2]
    return len(off) <= 12 and max(off, default=0) <= 24


def main():
    args = sys.argv[1:]
    check = "--check" in args
    dest = args[args.index("--out") + 1] if "--out" in args else PACKS
    stills = render()
    wide = outside_idle(stills)
    for name, how in wide:
        print(f"leaves the idle outline: {name} ({how})")
    if wide and not check:
        sys.exit("Nothing written: keep every pose inside the idle pose's outline box (see packs.js).")
    differ = 0
    for name, image in sorted(stills.items()):
        pack, still = name.split("/")
        path = os.path.join(dest, pack, "art", still + ".png")
        if not same(path, image):
            differ += 1
            if check:
                print("differs:", os.path.relpath(path, os.path.join(HERE, "..", "..")))
            else:
                os.makedirs(os.path.dirname(path), exist_ok=True)
                image.save(path, optimize=True)
    if check:
        print(f"{len(stills)} stills rendered, {differ} differ from Resources/Characters, {len(wide)} leave the idle outline")
        sys.exit(1 if differ or wide else 0)
    print(f"{len(stills)} stills rendered, {differ} written to {dest}")


if __name__ == "__main__":
    main()
