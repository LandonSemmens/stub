"""Draws the Stub app icon: a torn receipt stub, blue up to the share that counts.
Run: python tools/make_icon.py"""
import json, os
from PIL import Image, ImageDraw

S, K = 1024, 3
OUT = os.path.join(os.path.dirname(__file__), "..", "Stub", "Assets.xcassets", "AppIcon.appiconset")
GROUND, BLUE, REST = (0x14, 0x1B, 0x23), (0x5A, 0xA5, 0xFF), (0x3A, 0x49, 0x58)

def stub_mask():
    m = Image.new("L", (S * K, S * K), 0)
    d = ImageDraw.Draw(m)
    l, r, t, b, teeth = 292, 732, 212, 772, 5
    step = (r - l) / teeth
    pts = [(l, t + 40), (l, b)]
    for i in range(teeth):
        pts += [(l + step * (i + .5), b + 58), (l + step * (i + 1), b)]
    pts += [(r, t + 40)]
    d.polygon([(x * K, y * K) for x, y in pts], fill=255)
    d.rounded_rectangle([l * K, t * K, r * K, (t + 200) * K], 44 * K, fill=255)
    for y, w in ((372, 250), (472, 250), (592, 130)):
        d.rounded_rectangle([(l + 70) * K, y * K, (l + 70 + w) * K, (y + 40) * K], 20 * K, fill=0)
    return m

def icon(ground, blue, rest):
    big = Image.new("RGB", (S * K, S * K), ground)
    fill = Image.new("RGB", big.size, rest)
    ImageDraw.Draw(fill).rectangle([0, 0, 578 * K, S * K], fill=blue)
    big.paste(fill, (0, 0), stub_mask())
    return big.resize((S, S), Image.LANCZOS)

icon(GROUND, BLUE, REST).save(os.path.join(OUT, "icon.png"))
icon((0, 0, 0), (235, 235, 235), (105, 105, 105)).convert("L").save(os.path.join(OUT, "icon-tinted.png"))
im = lambda f, **k: {"filename": f, "idiom": "universal", "platform": "ios", "size": "1024x1024", **k}
json.dump({"images": [im("icon.png"), im("icon.png", appearances=[{"appearance": "luminosity", "value": "dark"}]),
  im("icon-tinted.png", appearances=[{"appearance": "luminosity", "value": "tinted"}])],
  "info": {"author": "xcode", "version": 1}}, open(os.path.join(OUT, "Contents.json"), "w"), indent=1)
