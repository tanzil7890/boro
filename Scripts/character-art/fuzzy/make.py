#!/usr/bin/env python3
"""Renders the fuzzy character options (round 5) to look at them. Nothing in the app uses these yet.

  python3 Scripts/character-art/fuzzy/make.py OUT [only] [size] [set]

OUT gets one PNG per still (OUT/<id>/<name>.png) and a sheet per character on a dark ground.
only: "wisp", "wisp/idle,bit/idle", ... ("" = everything). set: smooth (default) or fuzzy.
Needs Google Chrome and Pillow.
"""
import base64, io, os, shutil, subprocess, sys, tempfile
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
CHROME = os.environ.get("CHROME", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")


def render(only, size, kind):
    profile = tempfile.mkdtemp(prefix="boro-fuzzy-")
    url = "file://" + os.path.join(HERE, "render.html") + f"?set={kind}&only={only}&size={size}"
    try:
        dom = subprocess.run([CHROME, "--headless=new", "--use-angle=metal", "--enable-gpu", "--ignore-gpu-blocklist", "--no-first-run",
                              "--disable-gpu-watchdog", "--allow-file-access-from-files", "--user-data-dir=" + profile, "--timeout=600000",
                              "--dump-dom", url], capture_output=True, text=True, timeout=900).stdout
    finally:
        shutil.rmtree(profile, ignore_errors=True)
    if '<pre id="o">' not in dom:
        sys.exit("Chrome returned no page.")
    text = dom[dom.index('<pre id="o">') + 12:dom.index("</pre>")]
    if text.startswith("ERR") or not text.strip():
        sys.exit("Rendering failed: " + (text or "nothing was drawn"))
    out = {}
    for line in text.strip().split("\n"):
        name, data = line.split(" ", 1)
        if name == "TIME":
            print("render time:", data, "ms")
            continue
        out[name] = Image.open(io.BytesIO(base64.b64decode(data))).convert("RGBA")
    return out


def sheet(images, ground, cell=372, cols=6):
    rows = (len(images) + cols - 1) // cols
    page = Image.new("RGBA", (cols * cell, rows * cell), ground)
    for i, (_, image) in enumerate(images):
        tile = image.resize((cell, cell), Image.LANCZOS) if image.size != (cell, cell) else image
        page.alpha_composite(tile, ((i % cols) * cell, (i // cols) * cell))
    return page.convert("RGB")


def main():
    out = sys.argv[1]
    only = sys.argv[2] if len(sys.argv) > 2 else ""
    size = sys.argv[3] if len(sys.argv) > 3 else "372"
    kind = sys.argv[4] if len(sys.argv) > 4 else "smooth"
    stills = render(only, size, kind)
    by = {}
    for name, image in stills.items():
        pack, still = name.split("/")
        os.makedirs(os.path.join(out, pack), exist_ok=True)
        image.save(os.path.join(out, pack, still + ".png"), optimize=True)
        by.setdefault(pack, []).append((still, image))
    for pack, images in by.items():
        sheet(images, (10, 11, 16, 255)).save(os.path.join(out, pack + "-dark.png"))
    print(len(stills), "stills written to", out)


if __name__ == "__main__":
    main()
