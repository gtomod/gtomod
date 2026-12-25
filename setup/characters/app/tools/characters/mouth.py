"""Where the mouth and the forearms are in the pictures of skin. The mouth is found on the head's shape: the lips lie about 3.5 cm below the tip of the nose.

    find(names, person)     "man" or "woman": (left, top, right, bottom) as parts of the picture, and a line for the report.
                            The place is None when anything looks wrong. Needs the same settings as make.py

    arms(names, person)     the picture of the upper body as a small gray picture: white where hands and forearms are, black at
                            the shoulders, chest and back. For rot.ARMS[person], so that a runner's blood ends below the elbow

Lives beside skins.py. It only reads the game's file of the head's shape. Set rot.MOUTH[person] to the place before rot.rot.
"""
import json
import os
import struct

ARCHIVES = {"man": "packs.rpf/packs/base/models/metapeds_head_mr.rpf", "woman": "packs.rpf/packs/base/models/metapeds_head_fr.rpf"}
OTHERS = ("packs.rpf/packs/base/models/metapeds_h.rpf",)
HEADS = {"man": "head_mr1_base_000_m_full", "woman": "head_fr1_base_000_m_full"}
HALF_WIDE, HALF_HIGH = .026, .009  # metres, of the lips


def points(data, virt):
    """[(x, y, z, u, v)] of every corner. The game's axes: x right, y back, z up, in metres."""
    from zdd import Geometry, Res, decode_positions
    r, out = Res(data, virt), []
    for _, models in r.drawables():
        for m in models:
            first, n = r.v(m + 8), r.u16(m + 0x36)
            for i in range(n):
                g = Geometry(r, r.v(first + 8 * i))
                kind, places, how = decode_positions(r, g)
                if kind == "packed":
                    start, step, order = how
                    axes = {0: (2, 1, 0), 1: (2, 0, 1), 2: (0, 1, 2)}[order]
                    real = []
                    for f in places:
                        p = [0.0] * 3
                        for k in range(3):
                            p[axes[k]] = f[k] * step[k] + start[k]
                        real.append(p)
                    places = real
                uv = next((s for s in g.slots if s[0] == 28), None)
                if uv is None:
                    continue
                _, off, size, _ = uv
                for j, p in enumerate(places):
                    at = g.vd + off + size * j
                    u, v = (c / 8192 for c in struct.unpack_from("<2h", r.d, at)) if size == 4 else struct.unpack_from("<2f", r.d, at)
                    out.append((*p, u, v))
    return out


def middle(values):
    return sorted(values)[len(values) // 2]


def locate(corners):
    """(the place or None, what was seen)"""
    if len(corners) < 500:
        return None, f"only {len(corners)} corners"
    low, high = min(c[2] for c in corners), max(c[2] for c in corners)
    left, right = min(c[0] for c in corners), max(c[0] for c in corners)
    if not .12 < high - low < .75 or not .08 < right - left < .6:
        return None, f"a head {right - left:.2f} wide and {high - low:.2f} high"
    centre = (left + right) / 2
    # the nose is what stands out most, above the lower part (a neck or chest may be there) and under the top
    nose = min((c for c in corners if abs(c[0] - centre) < .02 and high - .19 < c[2] < high - .07), key=lambda c: c[1], default=None)
    if nose is None:
        return None, "no nose"
    centre, tip = nose[0], nose[2]
    # the slit between the lips: where the outline in the middle steps back
    outline = {}
    for x, y, z, _, _ in corners:
        d = round((tip - z) / .002)
        if abs(x - centre) < .009 and 10 <= d <= 28:
            outline[d] = min(y, outline.get(d, 9))
    deep = {}
    for d, y in outline.items():
        above = [outline[k] for k in range(d - 5, d) if k in outline]
        below = [outline[k] for k in range(d + 1, d + 6) if k in outline]
        if above and below and 13 <= d <= 24:
            deep[d] = y - max(min(above), min(below))
    slit = max(deep, key=deep.get, default=18)
    if deep.get(slit, 0) < .0008:
        slit = 18
    z0 = tip - slit * .002
    front = {}
    near = [c for c in corners if abs(c[0] - centre) < HALF_WIDE and abs(c[2] - z0) < HALF_HIGH]
    for c in near:
        k = round((c[0] - centre) / .006), round((c[2] - z0) / .005)
        front[k] = min(c[1], front.get(k, 9))
    skin = [c for c in near if c[1] < front[round((c[0] - centre) / .006), round((c[2] - z0) / .005)] + .004]  # not the inside of the mouth
    said = f"nose {high - tip:.3f} under the top, slit {tip - z0:.3f} under the nose, {len(skin)} corners"
    if len(skin) < 12:
        return None, said
    mu, mv = middle([c[3] for c in skin]), middle([c[4] for c in skin])
    skin = [c for c in skin if abs(c[3] - mu) < .2 and abs(c[4] - mv) < .12]
    us, vs = sorted(c[3] for c in skin), sorted(c[4] for c in skin)
    k = len(skin) // 25
    box = us[k], vs[k], us[-1 - k], vs[-1 - k]
    whole = int(mu // 1), int(mv // 1)  # some pictures are counted from another corner
    box = box[0] - whole[0], box[1] - whole[1], box[2] - whole[0], box[3] - whole[1]
    said += f", place {[round(b, 3) for b in box]}"
    if not (.02 < box[2] - box[0] < .35 and .005 < box[3] - box[1] < .2 and box[0] >= 0 and box[1] >= 0 and box[2] <= 1 and box[3] <= 1):
        return None, said + ", which can't be a mouth"
    return box, said


def reach(corners, size=(64, 128)):
    """(the picture for ARMS or None, what was seen). How bloody a spot is goes by how far it is from the fingertips."""
    from PIL import Image, ImageFilter
    if len(corners) < 500:
        return None, f"only {len(corners)} corners"
    centre = (min(c[0] for c in corners) + max(c[0] for c in corners)) / 2
    tips = [f(corners, key=lambda c: c[0]) for f in (min, max)]
    span = tips[1][0] - tips[0][0]
    if not .7 < span < 2.2:
        return None, f"{span:.2f} from hand to hand"
    w, h = size
    cells = {}
    for x, y, z, u, v in corners:
        tip = tips[x > centre]
        far = ((x - tip[0]) ** 2 + (y - tip[1]) ** 2 + (z - tip[2]) ** 2) ** .5
        much = max(0, min(1, (.44 - far) / .20)) * max(0, min(1, (abs(x - centre) - .20) / .08))
        k = min(w - 1, int(u % 1 * w)), min(h - 1, int(v % 1 * h))
        total, n = cells.get(k, (0, 0))
        cells[k] = total + much, n + 1
    cells = {k: t / n for k, (t, n) in cells.items()}
    seen = len(cells) / (w * h)
    white = sum(v > .5 for v in cells.values()) / len(cells)
    said = f"{span:.2f} from hand to hand, {seen:.0%} of the picture seen, {white:.0%} of that is hand or forearm"
    if seen < .08 or not .08 < white < .85:
        return None, said
    edge = set(cells)
    while edge:  # the gaps take the value of what is next to them
        more = {}
        for x, y in edge:
            for q in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if q not in cells and 0 <= q[0] < w and 0 <= q[1] < h:
                    more.setdefault(q, []).append(cells[x, y])
        more = {q: sum(v) / len(v) for q, v in more.items()}
        cells.update(more)
        edge = set(more)
    im = Image.new("L", size)
    im.putdata([round(255 * cells[x, y]) for y in range(h) for x in range(w)])
    return im.filter(ImageFilter.GaussianBlur(1)), said


def arms(names, person):
    import make
    name, sex = {"man": ("hand_mr1_000_nude_cull", "mr"), "woman": ("hand_fr1_000_nude_cull", "fr")}[person]
    try:
        entry, tried = None, []
        for file in ("metapeds_hand", f"metapeds_hand_{sex}", "metapeds_hands"):  # which one holds it is not known for sure
            archive = f"packs.rpf/packs/base/models/{file}.rpf"
            try:
                entries = [json.loads(line) for line in make.run(["--json", "ls", archive], names).splitlines() if line.strip()]
            except Exception as e:
                tried.append(f"{file}: {type(e).__name__}")
                continue
            entry = next((e for e in entries if e.get("name") == name and e.get("type") == "zdd"), None)
            if entry:
                break
            tried.append(f"{file}: {len(entries)} files, such as {[e.get('name') for e in entries[:4]]}")
        if entry is None:
            return None, f"{person}'s forearms: model not found ({'; '.join(tried)})"
        picture, said = reach(points(make.run(["cat", f"{archive}/{name}.zdd"], names), entry["virtual"]))
        return picture, f"{person}'s forearms: {said}{'' if picture else ' (not used)'}"
    except Exception as e:
        return None, f"{person}'s forearms: {type(e).__name__}: {e}"


def find(names, person):
    import make
    seen = []
    for archive in (ARCHIVES[person], *OTHERS):
        try:
            entries = [json.loads(line) for line in make.run(["--json", "ls", archive], names).splitlines() if line.strip()]
            entry = next((e for e in entries if e.get("name") == HEADS[person] and e.get("type") == "zdd"), None)
            if entry is None:
                seen.append(f"{os.path.basename(archive)}: {len(entries)} files, not this head")
                continue
            place, said = locate(points(make.run(["cat", f"{archive}/{HEADS[person]}.zdd"], names), entry["virtual"]))
            return place, f"{person}'s mouth on the shape: {said}{'' if place else ' (not used)'}"
        except Exception as e:
            seen.append(f"{os.path.basename(archive)}: {type(e).__name__}: {e}")
    return None, f"{person}'s mouth on the shape: not found, " + "; ".join(seen)
