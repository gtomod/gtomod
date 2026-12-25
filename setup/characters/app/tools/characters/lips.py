"""Where the mouth is in the game's picture of a plain head: read from the head's own model, whose points say which spot of the
picture they show. The lips' bones say which points those are. mouth.py finds the same from the shape alone.

    find(names, person, piece)      -> ((left, top, right, bottom) as parts of the picture, a line for the report)

Raises Stop when the model isn't as expected. Needs the same settings as make.py.
"""
import json
import math
import os
import struct
import sys

import make
from make import Stop

sys.path.insert(0, os.path.join(make.ROOT, "tools", "zdd"))
import writer  # noqa: E402
import zdd  # noqa: E402

MODELS = "packs.rpf/packs/base/models/"
# The game's own bones at rest: the importer's files. (Those in our characters' files are moved to fit their bodies.)
SKELETONS = {"man": "skeleton_male.json", "woman": "skeleton_female.json"}
NEAR = .015  # a bone further than this from every point of the skin isn't in this face


def bones(person):
    """{upper or lower lip: its middle, left and right bone} in the model's own metres (x to the person's left, y to the back, z up)"""
    rest = writer.game_rest(os.path.join(make.ROOT, "importer", "data", SKELETONS[person]))
    return {lip.lower(): [writer.to_game(rest[f"FB_Retargeting_{side}_Lip{lip}"][12:15]) for side in "CLR"] for lip in ("Upper", "Lower")}


def archives(names, piece):
    """The archives of people's parts, the likely one first."""
    with open(names, encoding="utf-8") as f:
        found = {x.rsplit("/", 1)[1] for x in map(str.strip, f) if x.startswith("packs/base/models/metapeds_") and "." not in x}
    likely = f"metapeds_{piece[:7]}"
    return [likely, *sorted(found - {likely}, key=lambda a: (not a.startswith("metapeds_h"), a))]


def model(names, piece):
    """(the model's bytes, the size of their first block, where it was)"""
    for archive in archives(names, piece):
        try:
            have = {f"{e['name']}.{e['type']}": e for e in map(json.loads, make.run(["--json", "ls", f"{MODELS}{archive}.rpf"], names).splitlines())}
        except Stop:
            continue
        for f in (f"{piece}+hi.zdd", f"{piece}.zdd"):
            if f in have:
                return make.run(["cat", f"{MODELS}{archive}.rpf/{f}"], names), have[f]["virtual"], f"{archive}/{f}"
    raise Stop(f"{piece} is in none of the archives")


def points(data, virt):
    """[(place, spot in the picture)] of all the model's points"""
    r, out = zdd.Res(data, virt), []
    for _, models in r.drawables():
        for m in models:
            at = r.v(m + 8)
            for i in range(r.u16(m + 0x36)):
                g = zdd.Geometry(r, r.v(at + 8 * i))
                uv = next((s for s in g.slots if s[0] == 28 and s[2] in (4, 8)), None)
                if uv is None:
                    continue
                kind, places, extra = zdd.decode_positions(r, g)
                if kind == "packed":
                    start, step, order = extra
                    axes = {0: (2, 1, 0), 1: (2, 0, 1), 2: (0, 1, 2)}[order]
                    back = [axes.index(k) for k in range(3)]
                    places = [tuple(f[k] * step[k] + start[k] for k in back) for f in places]
                for n, p in enumerate(places):
                    spot = g.vd + uv[1] + uv[2] * n
                    u, v = struct.unpack_from("<2f", r.d, spot) if uv[2] == 8 else (x / 8192 for x in struct.unpack_from("<2h", r.d, spot))
                    out.append((p, (u, v)))
    return out


def find(names, person, piece):
    data, virt, where = model(names, piece)
    skin = points(data, virt)
    if not skin:
        raise Stop(f"{where} has no points that could be read")
    spots, far = {}, 0
    for lip, places in bones(person).items():
        for side, (x, y, z) in zip("mlr", places):
            # the outermost point near the bone is meant, not the inside of the mouth
            near = [s for s in skin if math.hypot(s[0][0] - x, s[0][2] - z) < .006 and abs(s[0][1] - y) < NEAR]
            p, spots[lip + side] = min(near, key=lambda s: s[0][1] + math.hypot(s[0][0] - x, s[0][2] - z)) if near else \
                min(skin, key=lambda s: math.dist(s[0], (x, y, z)))
            far = max(far, math.dist(p, (x, y, z)))
    about = f"{where}, {len(skin)} points, at most {far * 1000:.1f} mm off, spots " + ", ".join(f"{k} {u:.3f} {v:.3f}" for k, (u, v) in spots.items())
    if far > NEAR:
        raise Stop(f"the lips aren't where their bones are: {about}")
    whole = [math.floor(x) for x in spots["upperm"]]  # some pictures are counted from another corner
    spots = {k: (u - whole[0], v - whole[1]) for k, (u, v) in spots.items()}
    left, right = sorted(((spots["upperl"][0] + spots["lowerl"][0]) / 2, (spots["upperr"][0] + spots["lowerr"][0]) / 2))
    top, bottom = spots["upperm"][1], spots["lowerm"][1]
    wide, high = right - left, bottom - top
    if not (0 < left and right < 1 and 0 < top and bottom < 1 and .02 < wide < .4 and .005 < high < .3 and left < spots["upperm"][0] < right):
        raise Stop(f"the lips' place in the picture makes no sense: {about}")
    # the bones sit inside the corners and the edges of the lips
    return (left - wide * .15, top - high * .15, right + wide * .15, bottom + high * .15), about
