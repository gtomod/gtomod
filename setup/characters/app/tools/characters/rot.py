"""Rotten skin for ordinary people: turns the game's own picture of plain skin into dead skin. Needs Pillow only.

    rot(im, person, part, strength)     person "man" or "woman", part "head", "hands", "legs" or "eyes"
                                        strength "subtle" (walkers: pale, dry, hardly any blood) or "bright" (runners: they have just fed)

Gives back a picture of the same size and mode with the same alpha, and always the same one for the same input. The skin's own
detail stays, so that they fit in with the game's people: drained of colour, mottled, with veins, sores and dried blood. Where
the mouth is comes from mouth.py, or else from the red of the lips. When neither finds it there is no blood round it.
"""
import hashlib
import random

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps

NOTES = []  # what was found, for a report
MOUTH = {}  # {person: (left, top, right, bottom)} as parts of the picture, from mouth.py. Else the lips are looked for by their red
ARMS = {}  # {person: gray picture, white on hands and forearms}, from mouth.py. Without it runners' hands get a little blood only
DEAD = {"subtle": (176, 162, 142), "bright": (150, 141, 121)}  # what the skin turns to
OWN = {"subtle": .42, "bright": .24}  # how much of its own colour stays
DEPTH = 1.15  # above 1 the skin's own shadows get deeper
# (colour, size of the patches as a part of the picture's width, how much is covered, how strong), subtle and bright.
# Weak and very soft: strong patches look like camouflage in the game's sunlight.
PATCHES = [((138, 134, 104), 1 / 5, .45, (.24, .36)),   # sallow
           ((132, 106, 116), 1 / 7, .32, (.30, .42)),   # blood that has sunk under the skin
           ((108, 92, 78), 1 / 14, .16, (.22, .42)),  # dead skin
           ((196, 186, 164), 1 / 12, .24, (.22, .26))]  # waxy skin
VEINS = {"subtle": (.26, 22), "bright": (.42, 40)}  # strength and number
SORES = {"subtle": 10, "bright": 26}
WOUNDS = {"hands": (0, 3), "legs": (0, 3), "head": (0, 0)}
BLOOD = {"hands": (.03, .04), "legs": (.01, .07), "head": (0, .015)}  # how much is covered


def cloud(rnd, size, cell, rough=.55, steps=4):
    """Soft noise from 0 to 255 that repeats at the edges, so patches run on across them."""
    w, h = size
    out, weight = None, 0
    for i in range(steps):
        c = max(cell / 2 ** i, 2)
        nx, ny = max(round(w / c), 2), max(round(h / c), 2)
        small = Image.frombytes("L", (nx, ny), bytes(rnd.randrange(256) for _ in range(nx * ny)))
        wide = Image.new("L", (nx + 4, ny + 4))
        for x in (-nx, 0, nx):
            for y in (-ny, 0, ny):
                wide.paste(small, (x + 2, y + 2))
        layer = wide.resize((w, h), Image.BICUBIC, box=(2, 2, nx + 2, ny + 2))
        k = rough ** i
        weight += k
        out = layer if out is None else Image.blend(out, layer, k / weight)
    return out


def cover(noise, part, soft=26):
    """A mask of the highest PART of the noise, with an edge SOFT steps wide."""
    if part <= 0:
        return Image.new("L", noise.size)
    left, at = noise.size[0] * noise.size[1] * part, 255
    for v, n in zip(range(255, -1, -1), reversed(noise.histogram())):
        left -= n
        if left <= 0:
            at = v
            break
    return noise.point([max(0, min(255, round((v - at + soft / 2) * 255 / soft))) for v in range(256)])


def scaled(mask, k):
    return mask.point([round(v * k) for v in range(256)])


def veins(rnd, size, number):
    w, h = size
    im = Image.new("L", size)
    d = ImageDraw.Draw(im)

    def grow(x, y, way, thick, length):
        for _ in range(length):
            way += rnd.gauss(0, .30)
            step = w / 110
            nx, ny = x + step * CS[int(way * 100) % 628][0], y + step * CS[int(way * 100) % 628][1]
            d.line((x, y, nx, ny), fill=round(120 + 110 * min(thick / 3, 1)), width=max(1, round(thick * w / 1024)))
            x, y, thick = nx, ny, thick * .97
            if rnd.random() < .10 and thick > 1:
                grow(x, y, way + rnd.choice((-.7, .7)), thick * .7, length // 2)
    for _ in range(number):
        grow(rnd.uniform(0, w), rnd.uniform(0, h), rnd.uniform(0, 6.28), rnd.uniform(1.5, 4), rnd.randint(10, 30))
    return im.filter(ImageFilter.GaussianBlur(w / 1024 * 1.1))


def share(mask):
    """How much of the picture a mask covers"""
    return sum(v * n for v, n in enumerate(mask.histogram())) / 255 / (mask.size[0] * mask.size[1])


def turn(a):
    import math
    return math.cos(a), math.sin(a)


CS = [turn(i / 100) for i in range(629)]


def mouth(im):
    """Where the lips are in a head's picture: (left, top, right, bottom), or None. They are the redder patch in the middle."""
    small = im.convert("RGB").resize((128, 128), Image.BOX).filter(ImageFilter.GaussianBlur(.8))
    px = [small.getpixel((x, y)) for y in range(128) for x in range(128)]
    red = [r * 100 // (r + g + b) if r + g + b > 90 else 0 for r, g, b in px]
    inside = [(x, y) for y in range(40, 116) for x in range(40, 88) if red[y * 128 + x]]
    if len(inside) < 1500:
        return None
    values = sorted(red[y * 128 + x] for x, y in inside)
    middle, top = values[len(values) // 2], values[-len(values) // 50]
    if top - middle < 3:
        return None  # nothing is clearly redder
    left, best = {(x, y) for x, y in inside if red[y * 128 + x] >= (middle + top + 1) // 2}, []
    while left:
        todo, blob = [left.pop()], []
        while todo:
            x, y = todo.pop()
            blob.append((x, y))
            for q in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if q in left:
                    left.remove(q)
                    todo.append(q)
        xs, ys = [x for x, _ in blob], [y for _, y in blob]
        wide, high, off = max(xs) - min(xs) + 1, max(ys) - min(ys) + 1, abs((max(xs) + min(xs)) / 2 - 63.5)
        if 6 <= wide <= 34 and 2 <= high <= 16 and wide >= 1.3 * high and off <= 7 and len(blob) > .35 * wide * high:
            best.append((len(blob), (min(xs) / 128, min(ys) / 128, (max(xs) + 1) / 128, (max(ys) + 1) / 128)))
    return max(best)[1] if best else None


def eyes(im, strength):
    """Walkers' are clouded over: the iris and the pupil fade into a dull white. Runners' are bloodshot."""
    bright = strength == "bright"
    rgb, grey = im.convert("RGB"), im.convert("L")
    dull = Image.merge("RGB", [grey.point([round(lo + v * (hi - lo) / 255) for v in range(256)]) for lo, hi in (((60, 205), (14, 118), (12, 100)) if bright else ((104, 214), (106, 208), (98, 190)))])
    out = Image.blend(rgb, dull, .72 if bright else .85)
    if im.mode == "RGBA":
        out.putalpha(im.getchannel("A"))
    return out if out.mode == im.mode else out.convert(im.mode)


def rot(im, person, part, strength):
    if part == "eyes":
        return eyes(im, strength)
    bright = strength == "bright"
    size, w = im.size, im.size[0]
    rnd = random.Random(int.from_bytes(hashlib.sha256(f"{person} {part} {strength}".encode()).digest()[:8], "little"))
    rgb, grey = im.convert("RGB"), im.convert("L")

    # its own light and shadow, on the colour of dead skin
    h = grey.histogram()
    h[:16] = [0] * 16  # the empty parts of the picture
    total, seen, middle = sum(h) or 1, 0, 128
    for v, n in enumerate(h):
        seen += n
        if seen * 2 >= total:
            middle = max(v, 16)
            break
    flat = Image.merge("RGB", [grey.point([min(255, round(c * (v / middle) ** DEPTH)) for v in range(256)]) for c in DEAD[strength]])
    out = Image.blend(flat, rgb, OWN[strength])

    def lay(colour, mask):
        """COLOUR over the picture where MASK is, darker where the skin is"""
        tone = Image.merge("RGB", [grey.point([min(255, round(c * (v / middle) ** .8)) for v in range(256)]) for c in colour])
        out.paste(tone, (0, 0), mask)

    for colour, cell, much, strong in PATCHES:
        lay(colour, scaled(cover(cloud(rnd, size, w * cell), much, 120), strong[bright]))
    k, number = VEINS[strength]
    lay((84, 82, 98), scaled(ImageChops.multiply(veins(rnd, size, number * size[1] // w), cover(cloud(rnd, size, w / 5), .60, 60)), k))
    grain = cloud(rnd, size, w / 90, .7, 3)
    out = ImageChops.multiply(out, Image.merge("RGB", [grain.point([min(255, 222 + v * 40 // 255) for v in range(256)])] * 3))

    # small open sores: raw in the middle, dark round the edge
    ring, raw = Image.new("L", size), Image.new("L", size)
    dr, dw = ImageDraw.Draw(ring), ImageDraw.Draw(raw)
    for _ in range(SORES[strength] * size[1] // w):
        x, y, r = rnd.uniform(0, w), rnd.uniform(0, size[1]), w / 1024 * rnd.choice((2, 3, 3, 4, 5, 8))
        for _ in range(4):
            a, b = x + rnd.uniform(-r, r) * .7, y + rnd.uniform(-r, r) * .7
            dr.ellipse((a - r * 1.5, b - r * 1.5, a + r * 1.5, b + r * 1.5), fill=170)
            dw.ellipse((a - r * .8, b - r * .8, a + r * .8, b + r * .8), fill=225)
    soft = ImageFilter.GaussianBlur(w / 1024 * 1.6)
    ragged = cover(cloud(rnd, size, w / 40), .62, 60)
    lay((104, 62, 54), ImageChops.multiply(ring.filter(soft), ragged))
    lay((92, 34, 28), ImageChops.multiply(raw.filter(soft), ragged))

    # torn flesh: swollen and bruised round it, a ragged edge, wet and dark inside
    number = WOUNDS[part][bright] * size[1] // w
    if number:
        near, edge, deep = (Image.new("L", size) for _ in range(3))
        dn, de, dd = map(ImageDraw.Draw, (near, edge, deep))
        for _ in range(number):
            x, y, way = rnd.uniform(.1, .9) * w, rnd.uniform(.1, .9) * size[1], rnd.uniform(0, 6.28)
            c, d = turn(way)
            for i in range(-9, 10):
                a, b = x + c * i * w / 170 + rnd.gauss(0, w / 260), y + d * i * w / 170 + rnd.gauss(0, w / 260)
                r = w / 42 * (1 - abs(i) / 11) * rnd.uniform(.7, 1.15)
                for draw, k in ((dn, 2.6), (de, 1.25), (dd, .8)):
                    draw.ellipse((a - r * k, b - r * k, a + r * k, b + r * k), fill=255)
        tear = cloud(rnd, size, w / 26, .7, 4)
        lay((116, 74, 82), scaled(near.filter(ImageFilter.GaussianBlur(w / 60)), .60))
        lay((112, 48, 40), scaled(cover(Image.blend(edge.filter(ImageFilter.GaussianBlur(w / 220)), tear, .35), .5 * share(edge), 40), .95))
        lay((62, 14, 12), scaled(cover(Image.blend(deep.filter(ImageFilter.GaussianBlur(w / 260)), tear, .30), .75 * share(deep), 30), .95))

    # dried blood
    def blood(wide, much):
        lay((112, 58, 46), scaled(cover(wide, much * 1.35, 40), .50))
        lay((82, 27, 21), scaled(cover(wide, much, 22), .85))
        lay((46, 15, 13), ImageChops.multiply(cover(wide, much, 22), scaled(cover(cloud(rnd, size, w / 12), .35, 50), .75)))
    fore = ARMS.get(person) if part == "hands" and bright else None
    if fore:  # soaked at the hands, then less and less up to the elbow: this picture also covers shoulders and chest
        near = scaled(fore.convert("L").resize(size, Image.BICUBIC), .92)
        wide = ImageOps.equalize(cloud(rnd, size, w / 3, .62, 7))
        level = ImageChops.subtract(near, wide.point([round(v * .95) for v in range(256)]))
        lay((112, 58, 46), scaled(level.point([min(255, v * 5) for v in range(256)]), .50))
        soaked = level.point([max(0, min(255, (v - 14) * 8)) for v in range(256)])
        lay((82, 27, 21), scaled(soaked, .85))
        lay((46, 15, 13), ImageChops.multiply(soaked, scaled(cover(cloud(rnd, size, w / 12), .35, 50), .75)))
    elif BLOOD[part][bright]:
        blood(cloud(rnd, size, w / (2.2 if part == "hands" and not bright else 6), .60, 7), BLOOD[part][bright])
    lips = (MOUTH.get(person) or mouth(im)) if part == "head" else None
    if part == "head":
        NOTES.append(f"{person}'s mouth: {[round(v, 3) for v in lips] if lips else 'not found'}")
    if lips and bright:  # over the lips and down the chin. Walkers get none, they look better without it
        l, t, r, b = lips[0] * w, lips[1] * size[1], lips[2] * w, lips[3] * size[1]
        near, d = Image.new("L", size), None
        d = ImageDraw.Draw(near)
        wide = r - l
        k = wide * (.42 if bright else .04)
        d.ellipse((l - k, t - k * .7, r + k, b + k * (1.5 if bright else 1)), fill=255 if bright else 190)
        for _ in range(8 if bright else 3):
            x = rnd.uniform(l - k * .5, r + k * .5)
            long, thick = wide * rnd.uniform(.3, 1.3 if bright else .5), wide * rnd.uniform(.03, .09)
            d.rounded_rectangle((x - thick / 2, (t + b) / 2, x + thick / 2, b + long), thick / 2, fill=235)
        near = near.filter(ImageFilter.GaussianBlur(wide * (.24 if bright else .07)))
        noise = ImageOps.equalize(cloud(rnd, size, wide * .40, .85, 6))
        mask = ImageChops.subtract(near, noise.point([round(20 + v * .80) for v in range(256)])).point([min(255, v * 4) for v in range(256)])
        lay((112, 50, 40), scaled(mask.filter(ImageFilter.GaussianBlur(wide * .06)), .60))
        lay((84, 26, 21), scaled(mask, .80 if bright else .60))
        lay((46, 14, 12), scaled(ImageChops.multiply(mask, cover(cloud(rnd, size, wide * .3), .40, 60)), .65))

    empty = grey.point([0 if v < 6 else 255 for v in range(256)])  # what was empty stays empty
    out = Image.composite(out, rgb, empty)
    if im.mode == "RGBA":
        out.putalpha(im.getchannel("A"))
    return out if out.mode == im.mode else out.convert(im.mode)


def made_up(part, size):
    """Plain skin to try this on, since the game's pictures stay on the player's PC. The head has lips and brows."""
    r = random.Random(1)
    shade = ImageChops.multiply(cloud(r, size, 260).point([206 + v * 36 // 255 for v in range(256)]), cloud(r, size, 5, .8, 2).point([232 + v * 23 // 255 for v in range(256)]))
    skin = Image.merge("RGB", [shade.point([round(v * k) for v in range(256)]) for k in (.96, .74, .62)])
    if part == "head":
        w, h = size
        mask = Image.new("L", size)
        ImageDraw.Draw(mask).ellipse((w * .43, h * .655, w * .57, h * .70), fill=150)
        skin.paste((176, 84, 80), (0, 0), mask.filter(ImageFilter.GaussianBlur(w / 200)))
        mask = Image.new("L", size)
        for x in (.36, .56):
            ImageDraw.Draw(mask).ellipse((w * x, h * .43, w * (x + .09), h * .455), fill=150)
        skin.paste((82, 58, 46), (0, 0), mask.filter(ImageFilter.GaussianBlur(w / 200)))
    skin.putalpha(255)
    return skin


if __name__ == "__main__":  # python rot.py out.png: skin as it was, freshly turned, long dead
    import sys
    sheet = Image.new("RGB", (3 * 700, 460), (30, 30, 34))
    for i, strength_ in enumerate((None, "subtle", "bright")):
        for j, (part_, size_) in enumerate((("head", (1024, 1024)), ("hands", (512, 1024)))):
            im_ = made_up(part_, size_)
            sheet.paste((rot(im_, "man", part_, strength_) if strength_ else im_).convert("RGB").resize((size_[0] * 440 // 1024, 440)), (10 + i * 700 + j * 450, 10))
    sheet.save(sys.argv[1])
    print(NOTES)
