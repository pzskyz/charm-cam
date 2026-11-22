#!/usr/bin/env python3
"""Generate the synthetic sample scenes used by the app's look preview.
    python3 tools/gen_samples.py   (needs Pillow)
They are drawings, not photos: a landscape, a portrait, a night street and a colour chart,
chosen to expose colour / contrast / skin-tone behaviour of a preset."""
import random, math, pathlib
from PIL import Image, ImageDraw, ImageFilter
out = pathlib.Path(__file__).resolve().parent.parent / "app/assets/samples"
W, H = 640, 480
rnd = random.Random(7)

def grad(d, y0, y1, c0, c1):
    for y in range(y0, y1):
        t = (y - y0) / max(1, y1 - y0 - 1)
        d.line([(0, y), (W, y)], fill=tuple(int(c0[i] + (c1[i] - c0[i]) * t) for i in range(3)))

def finish(im, name, blur=1.2, noise=6):
    im = im.filter(ImageFilter.GaussianBlur(blur))
    px = im.load()
    for y in range(H):
        for x in range(W):
            n = rnd.randint(-noise, noise)
            r, g, b = px[x, y]
            px[x, y] = (max(0, min(255, r + n)), max(0, min(255, g + n)), max(0, min(255, b + n)))
    im.save(out / f"{name}.jpg", quality=90)

# 1 landscape
im = Image.new("RGB", (W, H)); d = ImageDraw.Draw(im)
grad(d, 0, 300, (70, 130, 215), (250, 215, 170))
d.ellipse([440, 190, 520, 270], fill=(255, 245, 200))
for pts, col in [([(0, 300), (120, 190), (230, 280), (340, 170), (470, 290), (560, 210), (640, 300), (640, 330), (0, 330)], (92, 104, 128)),
                 ([(0, 330), (150, 255), (300, 330), (450, 250), (640, 335), (640, 360), (0, 360)], (58, 84, 70))]:
    d.polygon(pts, fill=col)
grad(d, 340, H, (78, 150, 60), (34, 90, 36))
for x in range(30, 640, 90):
    d.rectangle([x, 330, x + 8, 380], fill=(80, 54, 34)); d.ellipse([x - 28, 280, x + 36, 345], fill=(40, 110, 48))
d.rectangle([250, 400, 390, 470], fill=(200, 60, 50)); d.polygon([(240, 400), (320, 350), (400, 400)], fill=(120, 50, 40))
d.rectangle([300, 420, 340, 470], fill=(250, 230, 180))
finish(im, "landscape")

# 2 portrait
im = Image.new("RGB", (W, H)); d = ImageDraw.Draw(im)
grad(d, 0, H, (190, 160, 130), (120, 100, 90))
d.rectangle([0, 330, W, H], fill=(60, 80, 110))
d.polygon([(150, H), (190, 330), (450, 330), (490, H)], fill=(170, 40, 60))   # red top
d.rectangle([285, 270, 355, 345], fill=(224, 172, 140))                       # neck
d.ellipse([220, 90, 420, 300], fill=(236, 188, 154))                          # face
d.pieslice([205, 70, 435, 260], 180, 360, fill=(70, 40, 24))                  # hair
d.ellipse([268, 170, 292, 188], fill=(255, 255, 255)); d.ellipse([348, 170, 372, 188], fill=(255, 255, 255))
d.ellipse([276, 174, 288, 186], fill=(60, 40, 30)); d.ellipse([356, 174, 368, 186], fill=(60, 40, 30))
d.arc([280, 210, 360, 262], 20, 160, fill=(150, 50, 50), width=5)
d.ellipse([230, 215, 262, 240], fill=(232, 150, 140)); d.ellipse([378, 215, 410, 240], fill=(232, 150, 140))
finish(im, "portrait", blur=1.6)

# 3 night street
im = Image.new("RGB", (W, H)); d = ImageDraw.Draw(im)
grad(d, 0, H, (8, 10, 28), (30, 22, 40))
for bx in range(0, W, 110):
    h = rnd.randint(150, 330)
    d.rectangle([bx, H - 90 - h, bx + 100, H - 90], fill=(18, 20, 34))
    for wy in range(H - 80 - h, H - 100, 26):
        for wx in range(bx + 10, bx + 90, 24):
            if rnd.random() < 0.55:
                d.rectangle([wx, wy, wx + 12, wy + 14], fill=rnd.choice([(255, 210, 120), (255, 180, 90), (180, 220, 255)]))
d.rectangle([0, H - 90, W, H], fill=(36, 36, 44))
d.rectangle([40, 120, 190, 160], fill=(230, 40, 150)); d.rectangle([450, 90, 600, 130], fill=(30, 220, 230))
for lx in (100, 320, 540):
    d.line([lx, H - 90, lx, 200], fill=(70, 70, 80), width=5); d.ellipse([lx - 22, 180, lx + 22, 224], fill=(255, 225, 150))
d.rounded_rectangle([200, H - 70, 330, H - 25], 12, fill=(200, 30, 30)); d.ellipse([215, H - 40, 245, H - 10], fill=(10, 10, 10)); d.ellipse([290, H - 40, 320, H - 10], fill=(10, 10, 10))
finish(im, "night", blur=1.4, noise=9)

# 4 colour chart + grey ramp
im = Image.new("RGB", (W, H), (40, 40, 40)); d = ImageDraw.Draw(im)
cols = [(115, 82, 68), (194, 150, 130), (98, 122, 157), (87, 108, 67), (133, 128, 177), (103, 189, 170),
        (214, 126, 44), (80, 91, 166), (193, 90, 99), (94, 60, 108), (157, 188, 64), (224, 163, 46),
        (56, 61, 150), (70, 148, 73), (175, 54, 60), (231, 199, 31), (187, 86, 149), (8, 133, 161),
        (243, 243, 242), (200, 200, 200), (160, 160, 160), (122, 122, 121), (85, 85, 85), (52, 52, 52)]
for i, c in enumerate(cols):
    x, y = 20 + (i % 6) * 100, 20 + (i // 6) * 100
    d.rectangle([x, y, x + 90, y + 90], fill=c)
for i in range(16):
    v = int(255 * i / 15); d.rectangle([20 + i * 37, 425, 20 + i * 37 + 36, 465], fill=(v, v, v))
finish(im, "chart", blur=0.4, noise=2)
print("samples written to", out)
