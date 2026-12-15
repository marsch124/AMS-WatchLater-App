#!/usr/bin/env python3
"""Makes the pictures of Settings > How it works (AMS WatchLater 0.10; the recipe of AMS Packing 0.131).

The screen test `testGuidePictures` walks the app with the invented seed list (-uiTesting -seed) and writes, for
each picture, the whole screen (<name>.png) and where the guide cuts it and puts its numbered circles
(<name>.json, in points). Run it twice on one simulator — light, then dark — and give the two folders
to this script:

    xcrun simctl ui <device> appearance light   # then the test with TEST_RUNNER_GUIDE_SHOTS=<day folder>
    xcrun simctl ui <device> appearance dark    # then again with TEST_RUNNER_GUIDE_SHOTS=<night folder>
    python3 tools/guide-pictures.py <day folder> <night folder>

It writes App/Resources/Guide.xcassets/guide-<name>.imageset (day, and night for the dark look) and
App/Resources/guide-marks.json (each picture's size and its circles, in the picture's own points). No real data: the test
only knows the invented seed list.
"""
import json, os, shutil, sys
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
RES = os.path.join(HERE, "..", "App", "Resources")
CATALOG = os.path.join(RES, "Guide.xcassets")
MARKS = os.path.join(RES, "guide-marks.json")


def save(image, path):
    # Screens are flat colour: 256 colours keep them sharp at a third of the size.
    image.quantize(colors=256, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).save(path, optimize=True)


# 0.132: a two-part picture (<name> and <name>~2, the lower part after scrolling) is stacked with a torn
# edge between them, in the page's own colours (Theme.bg and Theme.faint), day and night.
GAP = 16
PAGE = {"day": (0xF4, 0xF1, 0xEA), "night": (0x16, 0x16, 0x14)}
TEAR = {"day": (0xA9, 0xB5, 0xBA), "night": (0x5A, 0x6A, 0x71)}


def cut(folder, name, info, scale):
    x, y, w, h = info["crop"]
    image = Image.open(os.path.join(folder, name + ".png")).convert("RGB")
    return image.crop(tuple(int(round(v * scale)) for v in (x, y, x + w, y + h)))


def stack(top, low, scale, look):
    band = GAP * scale
    out = Image.new("RGB", (top.width, top.height + band + low.height), PAGE[look])
    out.paste(top, (0, 0))
    out.paste(low, (0, top.height + band))
    draw = ImageDraw.Draw(out)
    mid, step, rise = top.height + band // 2, 6 * scale, 3 * scale
    points = [(i * step, mid + (rise if i % 2 else -rise)) for i in range(top.width // step + 2)]
    draw.line(points, fill=TEAR[look], width=int(1.5 * scale), joint="curve")
    return out


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    day_dir, night_dir = sys.argv[1], sys.argv[2]
    names = sorted(f[:-5] for f in os.listdir(day_dir) if f.endswith(".json") and "~" not in f)
    if not names:
        sys.exit(f"no pictures in {day_dir}")
    if os.path.isdir(CATALOG):
        shutil.rmtree(CATALOG)
    os.makedirs(CATALOG)
    with open(os.path.join(CATALOG, "Contents.json"), "w") as f:
        json.dump({"info": {"author": "xcode", "version": 1}}, f, indent=2)
    marks, total = {}, 0
    for name in names:
        with open(os.path.join(day_dir, name + ".json")) as f:
            info = json.load(f)
        first = Image.open(os.path.join(day_dir, name + ".png"))
        scale = round(first.width / (info["crop"][0] * 2 + info["crop"][2])) or 3
        x, y, w, h = info["crop"]
        circles = [[int(n), round(mx - x, 1), round(my - y, 1)] for n, mx, my in info["marks"]]
        lower = None
        if os.path.exists(os.path.join(day_dir, name + "~2.json")):
            with open(os.path.join(day_dir, name + "~2.json")) as f:
                lower = json.load(f)
            lx, ly, lw, lh = lower["crop"]
            circles += [[int(n), round(mx - lx, 1), round(my - ly + h + GAP, 1)] for n, mx, my in lower["marks"]]
            h = h + GAP + lh
        folder = os.path.join(CATALOG, f"guide-{name}.imageset")
        os.makedirs(folder)
        images = []
        for look, src in (("day", day_dir), ("night", night_dir)):
            if not os.path.exists(os.path.join(src, name + ".png")):
                print(f"  {name}: no {look} picture")
                continue
            picture = cut(src, name, info, scale)
            if lower:
                picture = stack(picture, cut(src, name + "~2", lower, scale), scale, look)
            save(picture, os.path.join(folder, f"{look}.png"))
            # 2x on purpose: macOS drops 3x images from the catalog (0.10 — the Mac showed no pictures);
            # the guide sizes each picture from guide-marks.json, so the scale only picks the file.
            entry = {"filename": f"{look}.png", "idiom": "universal", "scale": "2x"}
            if look == "night":
                entry = {"appearances": [{"appearance": "luminosity", "value": "dark"}], **entry}
            images.append(entry)
        with open(os.path.join(folder, "Contents.json"), "w") as f:
            json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, f, indent=2)
        marks[name] = {"size": [round(w, 1), round(h, 1)], "marks": circles}
        size = sum(os.path.getsize(os.path.join(folder, p)) for p in os.listdir(folder) if p.endswith(".png"))
        total += size
        print(f"guide-{name}  {int(w)} x {int(h)} points{' (two parts)' if lower else ''} · {len(circles)} circles · {size // 1024} KB")
    with open(MARKS, "w") as f:
        json.dump(marks, f, indent=1, sort_keys=True)
    print(f"{len(names)} pictures, {total // 1024} KB in all")


if __name__ == "__main__":
    main()
