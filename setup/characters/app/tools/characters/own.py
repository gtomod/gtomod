"""Dead skin for the player: a copy of one of the game's people with Lucia's or Jason's own head, turned pale, with blood
round the mouth and on the forearms like the Gruesome runners. For "Play as the zombie". Uses the tools of skins.py.

    make_all(folder, report)     adds "rot bright lucia.skin" and "rot bright jason.skin" to FOLDER, writes REPORT. Returns the files

The person is an ordinary one (skins.PEOPLE), so the loader and the mod take it as any other coloured one. Only its head is
the player's: the piece, the pictures and all. Arms and legs are the ones every man or woman in the game shares.
What can't be made is left out and the report says why, with all that the player's own file says about heads and skin.
"""
import hashlib
import json
import os
import re
import shutil
import struct

import lips
import make
import mouth
import rot
import skins
import store
from hashes import name64
from make import BUILD, GAME, KITS, Stop, UI, at, say

PLAYERS = {"lucia": ("player_story000_00", "player_story000_00_head_fr1_lat_000_m", "woman"),
           "jason": ("player_story000_01", "player_story000_01_head_mr1_cau_000_m", "man")}
STRENGTHS = ("bright",)  # the runners'; "subtle" is the walkers'
HEADS, SKINS = "378AD10C", {"3817131D": "hands", "44925BFD": "legs"}
PIECE, COLOUR, *OTHERS = FIELDS = ("41ACF8EB", "EAD733FC", "D689B17F", "9D1000D8")
NONE = "0" * 16


# Seen in the game on Lucia's bare thigh: one large spot of rot.py's blood on the legs became a solid red band. The runners in
# the setup have it too, under their trousers.
rot.BLOOD["legs"] = (rot.BLOOD["legs"][0], .006)


def values(record, name):
    return [v for v in re.findall(rf'<_0x{name} hex="1">([0-9a-f]{{16}})<', record) if v != NONE]


def slot_of(record):
    return skins.field(record, "B53667BE")[2:].upper()


def own_head(text, head):
    """({field: value} of the head in a player's file, notes). What a record leaves out comes from the one it hangs on."""
    records = {skins.field(m[0], "65121749")[2:]: m[0] for m in skins.RECORD.finditer(text) if m[1] == "F795E8BA"}
    parent = {i: skins.field(r, "080EEC39")[2:] for i, r in records.items()}
    wanted = {skins.hexed(name64(n)) for n in (head, f"{head}_full")}
    notes = [f"  {i} on {parent[i]}, slot {slot_of(r)}, " + ", ".join(f"{f} {list(dict.fromkeys(values(r, f)))[:4]}" for f in FIELDS)
             for i, r in records.items() if slot_of(r) in (HEADS, *SKINS) or wanted & set(values(r, PIECE))]
    found = []
    for i, r in records.items():
        if slot_of(r) != HEADS and not wanted & set(values(r, PIECE)):
            continue
        got, far, at_ = {}, 0, i
        while at_ in records and far < 8:
            for f in FIELDS:
                if f not in got and values(records[at_], f):
                    got[f] = values(records[at_], f)[0]
            at_, far = parent[at_], far + 1
        if PIECE in got and COLOUR in got:
            found.append((got[PIECE] in wanted, far, got))
    if not found:
        raise Stop(f"no head with a picture among {len(records)} records\n" + "\n".join(notes))
    return max(found, key=lambda x: x[:2])[2], notes


def with_head(text, plain, head):
    """The person's file with the player's HEAD on every record that draws the PLAIN one or hangs on one that does."""
    records = {skins.field(m[0], "65121749")[2:]: m[0] for m in skins.RECORD.finditer(text)}

    def is_head(i):
        for _ in range(8):
            r = records.get(i)
            if r is None:
                return False
            if values(r, PIECE):
                return plain in values(r, PIECE)
            i = skins.field(r, "080EEC39")[2:]
        return False
    changed = 0

    def change(m):
        nonlocal changed
        r = m[0]
        if m[1] != "F795E8BA" or not is_head(skins.field(r, "65121749")[2:]):
            return r
        changed += 1
        for f in FIELDS:
            if f in head:
                r = re.sub(rf'(<_0x{f} hex="1">)(?!0{{16}})[0-9a-f]{{16}}<', rf"\g<1>{head[f]}<", r)
        return r
    text = skins.RECORD.sub(change, text)
    if not changed:
        raise Stop("The person who is copied has no head that can be changed.")
    return text


def stores_with(key):
    """All of the game's picture stores that hold this one"""
    top, found = os.path.join(GAME, "data", "ttdb"), []
    for folder, _, files in os.walk(top):
        for name in sorted(files):
            if name.endswith(".ttpf"):
                try:
                    opened = store.read(os.path.join(folder, name))
                    opened[0].close()
                    if key in opened[4]:
                        found.append(os.path.relpath(os.path.join(folder, name), top))
                except (AssertionError, OSError, struct.error):
                    continue
    return found


def picture_from(names, player, found, key):
    """As skins.get_picture, for a store in another folder"""
    from PIL import Image
    to = os.path.join(BUILD, f"skin_{player}_head")
    make.run(["convert", "-o", to, f"data/ttdb/{found.replace(os.sep, '/')}/{key:016x}"], names)
    with Image.open(next(os.path.join(d, f) for d, _, fs in os.walk(to) for f in fs)) as im:
        return os.path.join(GAME, "data", "ttdb", found), key, im.copy()


def find_places(names, player, lines):
    """Tells rot.py where this player's mouth and forearms are, so that the blood goes there as on the runners."""
    _, head, person = PLAYERS[player]
    rot.MOUTH.clear()
    rot.ARMS.clear()
    for piece in (head, f"{head}_full"):
        try:
            rot.MOUTH[person], said = lips.find(names, person, piece)
            lines.append(f"{player}'s mouth: {said}")
            break
        except Exception as e:  # then rot.py looks for it in the picture
            lines.append(f"{player}'s mouth by the bones of {piece}: {type(e).__name__}: {e}")
    try:
        picture, said = mouth.arms(names, person)
        if picture:
            rot.ARMS[person] = picture
    except Exception as e:
        said = f"{player}'s forearms: {type(e).__name__}: {e}"
    lines.append(said)


def both(names, player, where, plain, lines):
    """Everything of one player's skins: [(title, data of the file)]"""
    who, head_name, person = PLAYERS[player]
    own = skins.read(skins.kits_as_text(names, f"{KITS}/{who}.zkit", os.path.join(BUILD, f"own_{player}"))[0])
    lines.append(f"{player}: {len(skins.RECORD.findall(own))} records in {who}")
    head, notes = own_head(own, head_name)
    lines += [f"{player}'s head: {head}", *notes]
    key = skins.key_of(head[COLOUR])
    if key in where:
        own_picture = skins.get_picture(names, (player, "head"), where[key], key)
    else:
        found = stores_with(key)
        lines.append(f"the picture of {player}'s head, {head[COLOUR]}, isn't in the stores of people, but in {found or 'none that can be read'}")
        if not found:
            raise Stop("no picture of the head")
        own_picture = picture_from(names, player, found[0], key)
    pictures = {"head": own_picture, **{p: plain[person, p] for p in ("hands", "legs")}}
    lines += [f"{player}/{p}: {k:016x} in {os.path.basename(s)}, {im.size}, {im.mode}" for p, (s, k, im) in pictures.items()]

    base, sex = skins.PEOPLE[person]
    skin = {skins.hexed(name64(n.format(sex))): part for part, n in skins.PARTS.items()}
    base, text = skins.find_person(names, base, skin)
    plain_head = next(p for p, part in skin.items() if part == "head")
    text = with_head(text, plain_head, head)
    pictures.update(("eyes", p) for p in skins.find_eyes(names, {person: (base, text, skin)}, lines).values())
    skin = {(head[PIECE] if part == "head" else p): part for p, part in skin.items()}

    find_places(names, player, lines)
    return [one(names, player, strength, base, text, skin, pictures, lines) for strength in STRENGTHS]


def one(names, player, strength, base, text, skin, pictures, lines):
    """(title, data of the file)"""
    person = PLAYERS[player][2]
    ped = f"gto_skin_rot_{strength}_{player}"
    before = len(rot.NOTES)
    looks = {p: rot.rot(im, person, p, strength) for p, (_, _, im) in pictures.items()}
    lines += rot.NOTES[before:]
    image = {p: f"{ped}_{p}" for p in pictures}
    st, mods, done = (os.path.join(BUILD, f"{player}_{strength}_{k}") for k in ("game", "mod", "out"))
    os.makedirs(os.path.dirname(at(st, UI)))
    os.makedirs(at(mods, UI))
    store.grow(at(GAME, UI), at(st, UI), [(s, k, name64(image[p])) for p, (s, k, _) in pictures.items()])
    for p, im in looks.items():
        im.save(os.path.join(at(mods, UI), f"{name64(image[p]):016x}.png"))
    make.run(["mod", "pack", st, mods, "-o", done], names)

    xml, outfits, notes = skins.recolour(text, ped, skin, {p: skins.hexed(name64(n)) for p, n in image.items()}, skins.eye_picture(text))
    lines += [f"{ped}: like {base}, outfits {outfits}", *notes]
    if not outfits:
        raise Stop("The person who is copied has no outfit.")
    try:
        blob = make.pack(names, "outfit", KITS, [(f"{base}.zkit", f"{ped}.zkit")], {f"{ped}.zkit.xml": xml.encode()})
    finally:
        for d in ("game", "mod", "out"):
            shutil.rmtree(os.path.join(BUILD, f"outfit_{d}"), ignore_errors=True)
    data = bytearray()

    def add(b):
        data.extend(bytes(-len(data) % 16))
        spot = [len(data), len(b), hashlib.sha256(b).hexdigest()]
        data.extend(b)
        return spot
    from PIL import Image
    about = {"id": ped[len("gto_skin_"):], "like": f"{name64(base):016x}", "outfits": [[int(a, 16), int(b, 16)] for a, b in outfits.items()], "outfit": add(blob), "images": []}
    for p, n in image.items():
        mean = looks[p].convert("RGB").resize((1, 1), Image.BOX).getpixel((0, 0))
        about["images"].append({"name": n, "mean": mean, "part": add(make.image(at(done, UI), name64(n)))})
    about = json.dumps(about).encode()
    about = b"GTA6SKIN" + struct.pack("<II", 1, len(about)) + about
    return f"rot {strength} {player}", about + bytes(-len(about) % 16) + data


def make_all(folder, report):
    lines, files = ["dead skin for the player"], []
    try:
        os.makedirs(make.install.WORK, exist_ok=True)
        make.install.clear(BUILD)
        os.makedirs(BUILD)
        names = os.path.join(BUILD, "names.txt")
        shutil.copy(make.install.NAMES, names)
        with open(names, "a", encoding="utf-8") as f:
            f.write("\n".join(["", *(p[0] for p in PLAYERS.values()), *(p[0] for p in skins.PEOPLE.values()), *(f"gto_skin_rot_{s}_{p}" for p in PLAYERS for s in STRENGTHS), ""]))
        say(step="pictures", text="Making the player's dead skin")
        where, plain = skins.pictures_in_stores(), skins.find_pictures(names)
        for player in PLAYERS:
            try:
                for title, data in both(names, player, where, plain, lines):
                    path = os.path.join(folder, title + ".skin")
                    with open(path + ".new", "wb") as f:
                        f.write(data)
                    os.replace(path + ".new", path)
                    files.append(path)
            except Exception as e:  # the other one may do
                lines.append(f"{player} left out: {type(e).__name__}: {e}")
        lines.append(f"{len(files)} of {len(PLAYERS) * len(STRENGTHS)} made")
        return files
    finally:
        with open(report, "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join([*lines, ""]))
        try:
            make.install.clear(BUILD)
        except OSError:
            pass
