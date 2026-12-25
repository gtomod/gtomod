"""Dead people's clothes: paints pictures of filthy, bloody, torn cloth. Needs Pillow and rot.py only.

    worn(kind, part, size=2048)      kind a key of KINDS, part "top" or "bottom": the colour picture (RGBA)

The game's ordinary cloth has no colour picture to paint on: it mixes its colour from a list while it runs. So these are whole
pictures of cloth, for garments that are told to show a plain picture instead. Nobody knows here how the picture lies on a
garment, so everything repeats at the edges and nothing has a set place. Always the same picture for the same input.
"""
import hashlib
import math
import random

from PIL import Image, ImageChops, ImageDraw, ImageFilter

from rot import cloud, cover, scaled

# the cloth's colour: (top, bottom)
KINDS = {"a": ((158, 152, 138), (62, 74, 92)),    # a white shirt gone gray, blue jeans
         "b": ((98, 96, 72), (112, 98, 76)),      # olive and khaki
         "c": ((178, 170, 152), (92, 92, 96))}      # a pale shirt, so that the blood shows, and faded black
# how much blood covers. a and b are for walkers, old and dry; c is for runners, who have just fed
BLOOD = {"a": {"top": .05, "bottom": .03}, "b": {"top": .07, "bottom": .03}, "c": {"top": .27, "bottom": .14}}
DROPS = {"a": 110, "b": 130, "c": 420}
DIRT = {"top": .38, "bottom": .50}
RIPS = {"top": 15, "bottom": 11}
SKIN = (92, 82, 66)  # what shows through a rip


def seeded(*what):
    return random.Random(int.from_bytes(hashlib.sha256(" ".join(what).encode()).digest()[:8], "little"))


def around(size, draw):
    """Calls DRAW(dx, dy) nine times, so that a shape over one edge goes on at the other."""
    for dx in (-size, 0, size):
        for dy in (-size, 0, size):
            draw(dx, dy)


def weave(size, bottom):
    """Threads, 0 to 255 round 128: a plain knit, or the slant of denim"""
    n = 16
    tile = Image.new("L", (n, n))
    for y in range(n):
        for x in range(n):
            v = math.sin((x + y) * math.pi / 2) if bottom else math.sin(x * math.pi / 2) * math.cos(y * math.pi / 4)
            tile.putpixel((x, y), round(128 + 60 * v))
    out = Image.new("L", (size, size))
    out.paste(tile, (0, 0))
    done = n
    while done < size:  # doubling is quick
        out.paste(out.crop((0, 0, done, done)), (done, 0))
        out.paste(out.crop((0, 0, 2 * done, done)), (0, done))
        done *= 2
    return out


def rips(rnd, size, number):
    """(the holes, their frayed edges)"""
    hole, edge = Image.new("L", (size, size)), Image.new("L", (size, size))
    dh, de = ImageDraw.Draw(hole), ImageDraw.Draw(edge)
    k = size / 1024
    for _ in range(number):
        x, y, way = rnd.uniform(0, size), rnd.uniform(0, size), rnd.uniform(0, math.pi)
        long, wide = k * rnd.choice((14, 20, 28, 46)), k * rnd.uniform(5, 11)
        c, s = math.cos(way), math.sin(way)
        up, down = [], []
        steps = 12
        for i in range(steps + 1):
            t = i / steps * 2 - 1
            w = wide * (1 - t * t) ** .6
            for side, line in ((w * rnd.uniform(.6, 1.2), up), (-w * rnd.uniform(.6, 1.2), down)):
                line.append((x + c * t * long - s * side, y + s * t * long + c * side))
        shape = up + down[::-1]
        threads = [(*rnd.choice(up), *rnd.choice(down)) for _ in range(5)]
        frays = [(px, py, px + rnd.uniform(-9, 9) * k, py + rnd.uniform(-9, 9) * k) for px, py in shape for _ in range(3)]

        def draw(dx, dy):
            pts = [(px + dx, py + dy) for px, py in shape]
            dh.polygon(pts, fill=255)
            de.line(pts + pts[:1], fill=230, width=max(2, round(3 * k)))
            for a, b, e, f in frays + threads:
                de.line((a + dx, b + dy, e + dx, f + dy), fill=190, width=max(1, round(k)))
        around(size, draw)
    return hole.filter(ImageFilter.GaussianBlur(k)), edge.filter(ImageFilter.GaussianBlur(k * .7))


def drops(rnd, size, number):
    im = Image.new("L", (size, size))
    d = ImageDraw.Draw(im)
    for _ in range(number):
        x, y, r = rnd.uniform(0, size), rnd.uniform(0, size), size / 1024 * rnd.choice((1, 1.5, 2, 2, 3, 4, 7))
        long = rnd.uniform(1, 1.8)
        around(size, lambda dx, dy: d.ellipse((x + dx - r, y + dy - r * long, x + dx + r, y + dy + r * long), fill=235))
    return im.filter(ImageFilter.GaussianBlur(size / 1024 * .8))


def worn(kind, part, size=2048):
    rnd, bottom, full = seeded("worn", kind, part), part == "bottom", (size, size)
    base = KINDS[kind][bottom]
    soft = cloud(rnd, full, size / 4, .6, 5)  # washed out in places
    shade = soft.point([round(160 + v * 95 / 255) for v in range(256)])
    out = Image.merge("RGB", [shade.point([min(255, round(v * c / 208)) for v in range(256)]) for c in base])

    def lay(colour, mask):
        out.paste(tuple(colour), (0, 0), mask)
    lay([min(255, c + 46) for c in base], scaled(cover(cloud(rnd, full, size / 9, .6, 5), .25, 90), .5))  # worn thin
    lay((84, 70, 48), scaled(cover(cloud(rnd, full, size / 3, .65, 6), DIRT[part], 90), .72))  # mud and sweat
    lay((44, 38, 28), scaled(cover(cloud(rnd, full, size / 8, .7, 6), .22, 60), .70))  # grime
    lay((66, 74, 44), scaled(cover(cloud(rnd, full, size / 10, .7, 5), .10, 50), .45))  # mould

    hole, edge = rips(rnd, size, RIPS[part])
    lay((40, 32, 27), scaled(hole.filter(ImageFilter.GaussianBlur(size / 1024 * 6)), .75))
    lay([min(255, round(c * .75 + 40)) for c in base], scaled(edge, .60))
    lay(SKIN, hole)  # in the shadow of the cloth, but for its middle
    lay((30, 22, 18), ImageChops.subtract(hole, scaled(hole.filter(ImageFilter.GaussianBlur(size / 1024 * 4)), .95)))
    lay((74, 22, 17), ImageChops.multiply(hole, cover(cloud(rnd, full, size / 30), .45, 50)))

    wide, fine = cloud(rnd, full, size / 4, .62, 7), cloud(rnd, full, size / 10, .6, 4)
    much = BLOOD[kind][part]
    lay((104, 46, 32), scaled(cover(wide, much * 1.45, 22), .60))  # soaked into the cloth
    lay((80, 17, 12), scaled(cover(wide, much, 14), .88))
    lay((40, 9, 8), ImageChops.multiply(cover(wide, much * .8, 20), scaled(cover(fine, .40, 40), .80)))
    lay((80, 17, 12), scaled(ImageChops.multiply(drops(rnd, size, DROPS[kind]), cover(cloud(rnd, full, size / 4), .45, 50)), .92))

    threads = ImageChops.multiply(weave(size, bottom).point([round(188 + v * 67 / 255) for v in range(256)]),
                                  cloud(rnd, full, size / 160, .7, 2).point([round(212 + v * 43 / 255) for v in range(256)]))
    out = ImageChops.multiply(out, Image.merge("RGB", [threads] * 3))
    out.putalpha(255)
    return out


if __name__ == "__main__":  # python worn.py out.png [size]
    import sys
    import time
    n = int(sys.argv[2]) if len(sys.argv) > 2 else 2048
    sheet = Image.new("RGB", (3 * 460, 2 * 460), (30, 30, 34))
    for i, name in enumerate(KINDS):
        for j, what in enumerate(("top", "bottom")):
            t = time.time()
            im = worn(name, what, n)
            print(name, what, round(time.time() - t, 1), "s")
            sheet.paste(im.convert("RGB").resize((450, 450)), (i * 460 + 5, j * 460 + 5))
    sheet.save(sys.argv[1])
