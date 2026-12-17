"""Forest battle-arena background — painted/soft-shaded raster art, replacing
the old realtime Canvas.drawCircle/drawPath approach in battle_fx.dart, which
hit a hard ceiling: flat vector primitives can't produce the layered, soft-
edged foliage and gradient shading of the reference screenshot no matter how
many are stacked. Same general technique already used elsewhere in this
project for the enemy portrait art (PIL + numpy, supersampled, saved once as
a PNG) instead of continuing to fight that ceiling in realtime.

Baked into this single image: sky, sun glow, horizon haze, both tree rows,
ground gradient + grass texture + flowers, bushes, and 4 static clouds.
Left OUT (stay as separate live Flame components on top): the 2 clouds that
actually drift/wrap, and falling leaves — the things that are genuinely
animated, not the static backdrop.

World is 640x360 game units; ground line at y=260 (fraction 0.7222). Exported
at exactly 3x (1920x1080) so Flutter's default asset scaling has no seams,
rendered at 2x supersample internally (3840x2160) for clean anti-aliasing,
then Lanczos-downsampled once at the very end.

Usage: `pip install pillow numpy` if you don't already have them, then run
`python3 tool/art/gen_bg.py` from the repo root. It writes straight to
assets/battle/background/forest_bg.png (see OUT_NAME below), and is
deterministically seeded (random.seed / np.random.seed at the top), so an
unmodified run reproduces the shipped PNG byte-for-byte — change something
below and re-run to regenerate it with that change.
"""

import math
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

random.seed(7)
np.random.seed(7)

W, H = 640, 360
GROUND_Y = 260
OUT_SCALE = 3  # final PNG is exactly 3x game units -> 1920x1080
SS = 2  # internal supersample on top of that -> 3840x2160
S = OUT_SCALE * SS  # pixels per game unit while drawing
CW, CH = W * S, H * S
GY = int(GROUND_Y * S)


def rgba(hexcolor, a=255):
    h = hexcolor.lstrip("#")
    r, g, b = (int(h[i : i + 2], 16) for i in (0, 2, 4))
    return (r, g, b, a)


def lerp_color(c1, c2, t):
    return tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(4))


def vertical_gradient(size, top, bottom):
    w, h = size
    col = np.linspace(0, 1, h)[:, None]
    arr = np.zeros((h, w, 4), dtype=np.uint8)
    for i in range(4):
        arr[..., i] = (top[i] + (bottom[i] - top[i]) * col).astype(np.uint8)
    return Image.fromarray(arr, "RGBA")


def new_layer():
    return Image.new("RGBA", (CW, CH), (0, 0, 0, 0))


def soft_blob_cluster(size, blobs, blur):
    """blobs: list of (cx, cy, r, rgba). Draws each on its own full-size
    transparent layer at high res, blurs, composites — this (not a single
    hard-edged drawCircle) is what gives foliage/clouds a soft painted edge
    instead of a paper-cutout one."""
    layer = Image.new("RGBA", size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for cx, cy, r, col in blobs:
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col)
    if blur:
        layer = layer.filter(ImageFilter.GaussianBlur(blur))
    return layer


# ---------------------------------------------------------------- sky ----
sky = vertical_gradient((CW, CH), rgba("#4FA0D8"), rgba("#BFE8F5"))

# Warm horizon band low in the sky, screened in softly — the single flat
# blue the old gradient used had no sense of atmosphere/distance.
horizon_warm = vertical_gradient((CW, GY), (0, 0, 0, 0), rgba("#FFE9B8", 70))
sky.alpha_composite(horizon_warm, (0, GY - int(90 * S)))

canvas = sky.copy()

# ---------------------------------------------------------------- sun ---
sun_layer = new_layer()
sx, sy, sr = CW - 90 * S, 46 * S, 95 * S
yy, xx = np.ogrid[0:CH, 0:CW]
dist = np.sqrt((xx - sx) ** 2 + (yy - sy) ** 2) / sr
alpha = np.clip(1 - dist, 0, 1) ** 1.6 * 170
sun_arr = np.zeros((CH, CW, 4), dtype=np.uint8)
sun_arr[..., 0] = 255
sun_arr[..., 1] = 255
sun_arr[..., 2] = 240
sun_arr[..., 3] = alpha.astype(np.uint8)
canvas.alpha_composite(Image.fromarray(sun_arr, "RGBA"))

# core disc, soft-edged
core = new_layer()
d = ImageDraw.Draw(core)
d.ellipse(
    [sx - 20 * S, sy - 20 * S, sx + 20 * S, sy + 20 * S], fill=(255, 255, 245, 210)
)
core = core.filter(ImageFilter.GaussianBlur(6 * S))
canvas.alpha_composite(core)

print("sky+sun done")


# ------------------------------------------------------------- clouds ---
def draw_cloud(canvas, cx, cy, scale, alpha_mult=1.0):
    """Soft cumulus: a warm-white lit top layer over a cool-grey shaded
    underside, each its own blurred blob cluster — not a flat white shape."""
    shade_blobs = [
        (
            -14 * scale * S,
            7 * scale * S,
            15 * scale * S,
            rgba("#B9D2E0", int(200 * alpha_mult)),
        ),
        (
            10 * scale * S,
            4 * scale * S,
            18 * scale * S,
            rgba("#B9D2E0", int(200 * alpha_mult)),
        ),
        (
            30 * scale * S,
            7 * scale * S,
            13 * scale * S,
            rgba("#B9D2E0", int(200 * alpha_mult)),
        ),
    ]
    lit_blobs = [
        (
            -17 * scale * S,
            -2 * scale * S,
            14 * scale * S,
            rgba("#FFFFFF", int(235 * alpha_mult)),
        ),
        (
            -2 * scale * S,
            -11 * scale * S,
            17 * scale * S,
            rgba("#FFFFFF", int(235 * alpha_mult)),
        ),
        (
            15 * scale * S,
            -5 * scale * S,
            16 * scale * S,
            rgba("#FFFFFF", int(235 * alpha_mult)),
        ),
        (
            30 * scale * S,
            -1 * scale * S,
            12 * scale * S,
            rgba("#FFFFFF", int(235 * alpha_mult)),
        ),
        (
            5 * scale * S,
            2 * scale * S,
            14 * scale * S,
            rgba("#FFFFFF", int(235 * alpha_mult)),
        ),
    ]
    layer = new_layer()
    shaded = soft_blob_cluster(
        (CW, CH),
        [(cx + bx, cy + by, br, c) for bx, by, br, c in shade_blobs],
        blur=3 * S,
    )
    lit = soft_blob_cluster(
        (CW, CH), [(cx + bx, cy + by, br, c) for bx, by, br, c in lit_blobs], blur=3 * S
    )
    layer.alpha_composite(shaded)
    layer.alpha_composite(lit)
    canvas.alpha_composite(layer)


for cx, cy, sc in [
    (90, 50, 0.85),
    (150, 66, 0.75),
    (520, 40, 0.95),
    (585, 60, 0.75),
]:
    draw_cloud(canvas, cx * S, cy * S, sc)

print("clouds done")

# ---------------------------------------------------------- horizon haze
# A soft warm-grey band right along the back tree line, between it and the
# sky, for atmospheric depth — distant tree line should never sit at full
# sky contrast.
haze = new_layer()
d = ImageDraw.Draw(haze)
d.rectangle([0, GY - 150 * S, CW, GY - 30 * S], fill=rgba("#CFE9F5", 0))
haze = vertical_gradient((CW, 120 * S), (0xCF, 0xE9, 0xF5, 0), (0xCF, 0xE9, 0xF5, 70))
canvas.alpha_composite(haze, (0, GY - 150 * S))

# ---------------------------------------------------------------- trees -
# Shared by both rows. `depth` 0 = foreground (full color/detail, closer to
# camera) .. 1 = background (desaturated, blue-shifted, blurrier — cheap
# atmospheric perspective so the two rows read as two different distances
# instead of two different tree species).
_SHADOW = np.array([0x22, 0x54, 0x33])
_MID = np.array([0x3C, 0x8B, 0x4E])
_LIGHT = np.array([0x74, 0xBE, 0x6E])
_HAZE = np.array([0xA9, 0xC7, 0xC9])  # what far things fade toward


def _depth_tone(base, depth):
    rgb = base * (1 - depth * 0.55) + _HAZE * (depth * 0.55)
    return tuple(int(c) for c in rgb)


def draw_canopy(canvas, cx, cy, radius, depth, seed):
    rng = random.Random(seed)
    shadow = rgba_tuple(_depth_tone(_SHADOW, depth), 235)
    mid = rgba_tuple(_depth_tone(_MID, depth), 235)
    light = rgba_tuple(_depth_tone(_LIGHT, depth), 235)

    # Silhouette lobes scattered around a ring at random angle/distance/size
    # (not hand-placed at fixed symmetric offsets) so the OUTER outline
    # itself is lumpy/cauliflower-like — a handful of same-size blobs
    # placed near-concentrically just melts into one smooth circle under
    # blur, which is the failure mode this replaces.
    n_sil = 6 if depth < 0.5 else 4
    silhouette = []
    for i in range(n_sil):
        a = (i / n_sil) * 2 * math.pi + rng.uniform(-0.35, 0.35)
        dist = radius * rng.uniform(0.32, 0.58)
        br = radius * rng.uniform(0.55, 0.8)
        silhouette.append(
            (math.cos(a) * dist * 1.25, math.sin(a) * dist * 0.7, br, shadow)
        )
    # Anchor lobe at center so the middle never thins out between the ring.
    silhouette.append((0, radius * 0.1, radius * 0.7, shadow))

    n_mid = 4 if depth < 0.5 else 3
    mid_lobes = []
    for i in range(n_mid):
        a = rng.uniform(0, 2 * math.pi)
        dist = radius * rng.uniform(0.05, 0.35)
        br = radius * rng.uniform(0.4, 0.6)
        mid_lobes.append((math.cos(a) * dist * 1.25, math.sin(a) * dist * 0.7, br, mid))

    n_light = 2 if depth > 0.5 else 4
    light_lobes = [
        (
            -radius * 0.15 + (rng.random() - 0.55) * radius * 0.95,
            -radius * 0.25 - rng.random() * radius * 0.35,
            radius * (0.2 + rng.random() * 0.15),
            light,
        )
        for _ in range(n_light)
    ]

    # Front row stays crisp enough to show the lobing; back row blurs
    # harder so it reads as hazier/farther away.
    blur = (1.3 + depth * 2.6) * S
    layer = soft_blob_cluster(
        (CW, CH),
        [
            (cx + bx, cy + by, br, c)
            for bx, by, br, c in silhouette + mid_lobes + light_lobes
        ],
        blur=blur,
    )

    if depth < 0.5:
        # A fine scatter of small flecks inside the canopy silhouette reads
        # as individual leaf clumps at a glance — kept small/numerous/faint
        # on purpose; a first pass with fewer, bigger, more opaque dots
        # read as polka dots instead of foliage grain. Skipped for the back
        # row, where it would just be noise at that size.
        mask = layer.split()[3]
        speck = new_layer()
        ds = ImageDraw.Draw(speck)
        for _ in range(70):
            a = rng.random() * 2 * math.pi
            rr = rng.random() ** 0.5 * radius * 0.9
            px, py = cx + math.cos(a) * rr, cy + math.sin(a) * rr * 0.85
            pr = (1.0 + rng.random() * 1.4) * S
            tone = shadow if rng.random() < 0.5 else light
            ds.ellipse([px - pr, py - pr, px + pr, py + pr], fill=(*tone[:3], 60))
        speck = speck.filter(ImageFilter.GaussianBlur(0.6 * S))
        speck.putalpha(
            Image.composite(speck.split()[3], Image.new("L", speck.size, 0), mask)
        )
        layer.alpha_composite(speck)

    canvas.alpha_composite(layer)


def draw_trunk(canvas, cx, ground_y, height, width, depth, seed=0):
    if depth > 0.6:
        return  # distant trunks are lost in the foliage at this scale
    rng = random.Random(seed)
    h = height * S
    w = width * S
    gy = ground_y * S
    top_w = w * 0.5
    poly_layer = new_layer()
    d = ImageDraw.Draw(poly_layer)
    # Warmer, redder bark than a plain flat brown — the reference trunk
    # reads almost terracotta in the lit half, not a generic "wood" hue.
    dark = rgba_tuple(_depth_tone(np.array([0x4A, 0x28, 0x18]), depth), 255)
    light = rgba_tuple(_depth_tone(np.array([0x9C, 0x53, 0x30]), depth), 255)
    d.polygon(
        [
            (cx - w / 2, gy),
            (cx - top_w / 2, gy - h),
            (cx + top_w / 2, gy - h),
            (cx + w / 2, gy),
        ],
        fill=light,
    )
    d.polygon(
        [
            (cx - w / 2, gy),
            (cx - top_w / 2, gy - h),
            (cx - top_w * 0.1, gy - h),
            (cx - w * 0.2, gy),
        ],
        fill=dark,
    )

    # Three branches fanning out wide and TALL enough that their tips clear
    # a typical canopy lobe's edge — the reference tree reads as branches
    # first, leaf clumps second; a trunk that stops right where the
    # canopy starts (this component's previous version) reads as a
    # lollipop, not a tree, however good the foliage itself looks.
    fork_y = gy - h * 0.7
    branch_defs = [(-1.0, 1.55, 0.85), (1.0, 1.85, 1.0), (0.35, 2.1, 0.6)]
    for bx, bh, bw in branch_defs:
        jx = rng.uniform(-6, 6) * S
        tip = (cx + bx * 30 * S + jx, fork_y - 34 * S * bh)
        mid = (
            cx + bx * 14 * S + jx * 0.4,
            fork_y - 16 * S * bh,
        )
        base_l = (cx - 4 * S * bw, fork_y + 4 * S)
        base_r = (cx + 4 * S * bw, fork_y - 4 * S)
        d.polygon([base_l, base_r, mid], fill=light)
        d.line([mid, tip], fill=light, width=max(1, int(4 * S * (1 - depth))))
    canvas.alpha_composite(poly_layer)


def rgba_tuple(rgb, a):
    return (rgb[0], rgb[1], rgb[2], a)


back_xs = [25, 105, 190, 280, 370, 460, 550, 615]
for i, x in enumerate(back_xs):
    cy = (GROUND_Y - 132 + (i % 3) * 5) * S
    r = (40 + (i % 3) * 6) * S
    draw_canopy(canvas, x * S, cy, r, depth=0.85, seed=x + 1000)
    draw_trunk(canvas, x * S, GROUND_Y - 90, 40, 10, depth=0.85)

print("back trees done")

# ------------------------------------------------------ front tree row --
front_xs = [15, 100, 190, 295, 395, 490, 585, 625]
for i, x in enumerate(front_xs):
    scale = 0.92 + (i % 3) * 0.09
    r = 54 * scale
    draw_trunk(
        canvas, x * S, GROUND_Y, 78 * scale, 17 * scale, depth=0.0, seed=x + 2000
    )
    draw_canopy(canvas, x * S, (GROUND_Y - 108 * scale) * S, r * S, depth=0.0, seed=x)

print("front trees done")

# --------------------------------------------------------------- ground -
ground_h = (H - GROUND_Y) * S
ground = vertical_gradient((CW, ground_h), rgba("#7CB851"), rgba("#4A8036"))

# Fine noise texture broken into patches (not per-pixel static, which
# reads as sensor grain, not grass) — a handful of soft blurred blotches
# of slightly darker/lighter green, then a scatter of small tuft strokes
# and flower flecks on top. A flat 2-stop gradient with nothing else is
# exactly what read as a painted rectangle instead of a grass field.
rng = random.Random(42)
blotches = Image.new("RGBA", (CW, ground_h), (0, 0, 0, 0))
db = ImageDraw.Draw(blotches)
for _ in range(90):
    bx = rng.uniform(0, CW)
    by = rng.uniform(0, ground_h)
    br = rng.uniform(10, 34) * S
    dark = rng.random() < 0.5
    tone = (0x3E, 0x74, 0x2C, 40) if dark else (0x9C, 0xD1, 0x6E, 35)
    db.ellipse([bx - br, by - br, bx + br, by + br], fill=tone)
blotches = blotches.filter(ImageFilter.GaussianBlur(6 * S))
ground.alpha_composite(blotches)

tufts = Image.new("RGBA", (CW, ground_h), (0, 0, 0, 0))
dt = ImageDraw.Draw(tufts)
for _ in range(int(W / 8)):
    tx = rng.uniform(0, CW)
    ty = rng.uniform(0, ground_h)
    tlen = rng.uniform(5, 11) * S
    dark = rng.random() < 0.5
    col = (0x2F, 0x5E, 0x22, 150) if dark else (0x9C, 0xD1, 0x6E, 150)
    for dx in (-2.2 * S, 0, 2.2 * S):
        dt.line(
            [(tx + dx, ty), (tx + dx * 1.4, ty - tlen)],
            fill=col,
            width=max(1, int(1.4 * S)),
        )
ground.alpha_composite(tufts)

flowers = Image.new("RGBA", (CW, ground_h), (0, 0, 0, 0))
df = ImageDraw.Draw(flowers)
for _ in range(int(W / 26)):
    fx = rng.uniform(0, CW)
    fy = rng.uniform(0, ground_h * 0.66)
    fr = rng.uniform(1.6, 2.6) * S
    col = rng.choice(
        [(0xF5, 0xEE, 0xC8, 235), (0xF3, 0xC9, 0xD8, 220), (0xFF, 0xFF, 0xFF, 200)]
    )
    df.ellipse([fx - fr, fy - fr, fx + fr, fy + fr], fill=col)
ground.alpha_composite(flowers)

# A soft dark contact band right under the tree/bush line so the ground
# doesn't just start abruptly at a hard color-swap edge — wide and low-
# opacity on purpose. An earlier version paired this with a separate thin
# bright "rim" line right at the seam; together those read as a hard step/
# stripe across the join instead of a gradual transition, so the rim was
# dropped and this shadow alone (already a smooth gradient) carries it.
contact = vertical_gradient((CW, 46 * S), rgba("#1E3A16", 55), rgba("#1E3A16", 0))
ground.alpha_composite(contact)

canvas.alpha_composite(ground, (0, GY))

print("ground done")

# ------------------------------------------------------------ undergrowth
# A continuous dense shrub band along the whole tree line, not a handful of
# isolated bush clumps — this is what actually hides the trunk/ground
# join in the reference art, and it reads as much denser/richer than a few
# separate circles ever could at this width.
#
# Every blob fill is fully opaque (alpha 255) — a first pass used
# translucent fills (~190-235) and got a hard seam right along the ground
# line, because a translucent green blob blends to a DIFFERENT resulting
# color over the blue sky above the line than over the green ground below
# it, even though the blob itself is continuous across that line. Full
# opacity in the interior sidesteps that entirely; GaussianBlur below still
# gives it a soft falloff at the outer edge, which is the only place
# partial alpha is actually wanted.
rng = random.Random(11)
und_blobs = []
x = -12.0
while x < W + 12:
    cy = GROUND_Y + rng.uniform(0, 9)
    r = rng.uniform(13, 21)
    tone = rng.choice(
        [
            rgba("#1E4A2A", 255),
            rgba("#2E6B3C", 255),
            rgba("#3C8B4E", 255),
            rgba("#5CAB63", 255),
        ]
    )
    und_blobs.append((x * S, cy * S, r * S, tone))
    x += rng.uniform(8, 14)
undergrowth = soft_blob_cluster((CW, CH), und_blobs, blur=1.4 * S)
canvas.alpha_composite(undergrowth)

# A few brighter fleck highlights scattered along the top edge, same idea
# as the canopy speckle pass — breaks up what would otherwise be a smooth
# blurred edge into something closer to individual leaf clusters. Masked
# to the undergrowth's own alpha so flecks never spill onto open sky/grass.
mask = undergrowth.split()[3]
speck = new_layer()
ds = ImageDraw.Draw(speck)
for _ in range(140):
    px = rng.uniform(0, CW)
    py = rng.uniform((GROUND_Y - 12) * S, (GROUND_Y + 12) * S)
    pr = rng.uniform(1.2, 2.4) * S
    tone = rgba("#7FC26E", 130) if rng.random() < 0.6 else rgba("#173A20", 110)
    ds.ellipse([px - pr, py - pr, px + pr, py + pr], fill=tone)
speck = speck.filter(ImageFilter.GaussianBlur(0.7 * S))
speck.putalpha(Image.composite(speck.split()[3], Image.new("L", speck.size, 0), mask))
canvas.alpha_composite(speck)

print("undergrowth done")

final = canvas.resize((W * OUT_SCALE, H * OUT_SCALE), Image.LANCZOS)

# The composite above never draws onto raw transparency — every layer is
# alpha_composite'd onto an already fully-opaque base (the sky gradient,
# which covers the whole canvas at alpha 255) — so nothing here is ever
# meant to show through to "nothing." Checking that before dropping the
# alpha channel catches a regression (e.g. a future layer added before the
# sky, or a resize/crop that clips outside the canvas) instead of silently
# shipping a background with a transparent hole in it. The shipped asset
# itself has no alpha channel at all — Flame paints it as an opaque
# SpriteComponent behind everything else, so there's nothing for
# transparency to do there but bloat the file.
alpha_range = final.split()[3].getextrema()
assert alpha_range == (255, 255), f"background has non-opaque pixels: {alpha_range}"

# Relative to the repo root — matches the pubspec asset path directly, so
# running this script from the root (see the module docstring) regenerates
# the shipped file in place with no separate "now move it into assets"
# step to forget.
OUT_NAME = "assets/battle/background/forest_bg.png"
final.convert("RGB").save(OUT_NAME, optimize=True)
print("saved", OUT_NAME, final.size)
