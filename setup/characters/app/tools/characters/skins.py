"""Makes the .skin files: copies of two of the game's people, a man and a woman, whose head, hands and legs have skin of
another colour. Everything is made from the player's own game. The mod takes the coloured skin off them and puts it on
ordinary people. loader/src/skin.rs says how a file is laid out.

    make_all(folder, report)     needs the same settings as make.py (see add_characters.make_one)

To change how strong the colours are, change STRENGTHS or COLOURS and raise RECIPE. The rotten skin is in rot.py.
"""
import hashlib
import json
import os
import re
import shutil
import struct

import make
import store
from hashes import joaat, name64
from make import BUILD, GAME, KITS, Stop, UI, at, say

RECIPE = 8
# (subtle, bright). The bright ones are those of designs/skin-colors.png, and gray a little cooler. The subtle ones there
# looked like ordinary skin in the game's sunlight, so these are about half way to the bright ones.
COLOURS = {"green": ("7eab50", "6ec02e"), "purple": ("8958ac", "8a3fd0"), "blue": ("5690c4", "2f8fe6"),
           "red": ("c04e44", "e0342a"), "gray": ("979a9c", "84909c"), "gold": ("d8ac3a", "f2bc1c")}
ROT = "rot"  # not one colour but dead skin, for the Gruesome look
STRENGTHS = {"subtle": 0.12, "bright": 0.08}  # how much of the skin's own colours shines through
DEPTH = 0.8  # how deep the skin's own shadows stay: 1 as they were, 0 none
PEOPLE = {"man": ("cs_lance_the_dancer", "mr1"), "woman": ("cs_alicia", "fr1")}  # who is copied, unless they lack the skin
EYES = "EA24B45E"  # the slot of the eyes. Only the rotten skin changes them
PARTS = {"head": "head_{}_base_000_m_full", "hands": "hand_{}_000_nude_cull", "legs": "feet_{}_000_nude_cull"}
# Pictures of plain skin in the game's stores. Most people's hands and legs name one that the game makes while it runs.
PICTURES = {("man", "head"): ["5e197d13024e65ec"], ("woman", "head"): ["7ec438da6456db8e"],
            ("man", "hands"): ["eb34b46f094570c1", "9ead7ff62ff8818e", "8188396aca10e957"], ("woman", "hands"): ["79680f22630a2161"],
            ("man", "legs"): ["8c48c3fb1231eac1", "6a7395ea81ef6639", "8b8c5d4c548ab9e7"], ("woman", "legs"): ["3cddf9aabd844768"]}
RECORD = re.compile(r'^        <Item type="_0x(F795E8BA|A9D57751)">\s*?$.*?^        </Item>', re.S | re.M)
IDS = re.compile(r"(<_0x(?:65121749|080EEC39)>0x)([0-9A-F]{8})<")


def hexed(number):
    return number.to_bytes(8, "little").hex()


def field(record, name):
    m = re.search(rf"<_0x{name}[^>]*>([^<]*)<", record)
    return m[1] if m else ""


def pieces_of(record):
    return set(re.findall(r'<_0x41ACF8EB hex="1">([0-9a-f]{16})<', record))


def kits_as_text(names, what, to):
    make.run(["convert", "-o", to, what], names)
    return sorted(os.path.join(d, f) for d, _, fs in os.walk(to) for f in fs)


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def find_person(names, who, wanted):
    """(the name of a person's file, its text) of someone whose own file lists all of the WANTED skin."""
    has_all = lambda text: all(w in text for w in wanted)
    text = read(kits_as_text(names, f"{KITS}/{who}.zkit", os.path.join(BUILD, f"like_{who}"))[0])
    if has_all(text):
        return who, text
    folder, best = os.path.join(BUILD, "everyone"), None
    for path in kits_as_text(names, KITS, folder) if not os.path.isdir(folder) else [os.path.join(d, f) for d, _, fs in os.walk(folder) for f in fs]:
        if re.fullmatch("[0-9a-f]{16}", os.path.basename(path).split(".")[0]):
            continue  # the archive tool takes files by name, and this one's isn't known
        text = read(path)
        if has_all(text) and "A9D57751" in text and (best is None or len(text) < len(best[1])):
            best = os.path.basename(path).split(".")[0], text
    if best is None:
        raise Stop("Nobody in the game has the skin this needs.")
    return best


def eye_picture(text):
    """The key of the picture of a person's own eyes, or None. They hang on plainer ones that everybody has."""
    for m in RECORD.finditer(text):
        r = m[0]
        if m[1] == "F795E8BA" and field(r, "B53667BE")[2:].upper() == EYES and field(r, "080EEC39") != "0x00000000" and pieces_of(r):
            key = re.search(r'<_0xEAD733FC hex="1">((?!0{16})[0-9a-f]{16})<', r)
            if key:
                return key[1]
    return None


def recolour(text, ped, skin, images, eye=None):
    """The person's file with new numbers and the coloured pictures. SKIN is {piece: part}, IMAGES {part: hex}.
    EYE is the picture that images["eyes"] takes the place of.
    Returns (text, {old outfit: new}, notes for the report)."""
    records = [m[0] for m in RECORD.finditer(text)]
    ids = [field(r, "65121749")[2:] for r in records]
    new = {i: "%08X" % joaat(f"{ped}_{i}") for i in ids}
    if len(set(ids)) != len(ids) or len(set(new.values()) | set(ids)) != 2 * len(ids):
        raise Stop("A person's file isn't as expected.")
    parent = {i: field(r, "080EEC39")[2:] for i, r in zip(ids, records)}
    part = {i: next((skin[p] for p in pieces_of(r) if p in skin), None) for i, r in zip(ids, records)}

    def part_of(i):  # an item without pieces draws those of the one it hangs on
        for _ in range(8):
            if part.get(i) or i not in parent:
                return part.get(i)
            i = parent[i]
        return None
    notes = []

    def change(m):
        r, i = m[0], field(m[0], "65121749")[2:]
        what = part_of(i)
        kind = "outfit" if m[1] == "A9D57751" else "kit" if pieces_of(r) else "item"
        notes.append(f"  {kind} {i} -> {new[i]} on {parent[i]}, look {field(r, 'E13EBAF8')}, slot {field(r, 'B53667BE')}, {what or '-'}, "
                     f"pictures {re.findall('hex=.1.>([0-9a-f]{16})<', r)[:4]}, tags {re.findall('<Item>(0x[0-9A-F]{8})</Item>', r)[:12]}")
        if what and kind == "kit":
            r = re.sub(r'(<_0xEAD733FC hex="1">)(?!0{16})[0-9a-f]{16}<', rf"\g<1>{images[what]}<", r)
        if eye and "eyes" in images:
            r = r.replace(f'<_0xEAD733FC hex="1">{eye}<', f'<_0xEAD733FC hex="1">{images["eyes"]}<')
        if what and kind == "item":
            r = re.sub(r"(<_0xE13EBAF8>)0x[0-9A-F]{8}", r"\g<1>0x00000000", r)
        return r
    text = RECORD.sub(change, text)
    text = IDS.sub(lambda m: m[1] + new.get(m[2], m[2]) + "<", text)
    return text, {i: new[i] for i, r in zip(ids, records) if 'type="_0xA9D57751"' in r}, notes


def tint(im, colour, own):
    """The picture IM in COLOUR, with its own light and shadow and a little of its own colours."""
    from PIL import Image
    rgb, grey = im.convert("RGB"), im.convert("L")
    h = grey.histogram()
    h[:16] = [0] * 16  # the empty parts of the picture
    total, seen, middle = sum(h) or 1, 0, 128
    for v, n in enumerate(h):
        seen += n
        if seen * 2 >= total:
            middle = max(v, 16)
            break
    want = [int(colour[i:i + 2], 16) for i in (0, 2, 4)]
    flat = Image.merge("RGB", [grey.point([min(255, round(w * (v / middle) ** DEPTH)) for v in range(256)]) for w in want])
    out = Image.blend(flat, rgb, own)
    if im.mode == "RGBA":
        out.putalpha(im.getchannel("A"))
    return out


def pictures_in_stores():
    """{key: the store that holds it} for the pictures people wear"""
    folder, where = os.path.join(GAME, "data", "ttdb", "peds"), {}
    for path in [os.path.join(folder, f) for f in sorted(os.listdir(folder)) if f.endswith(".ttpf")]:
        try:
            opened = store.read(path)
        except (AssertionError, OSError, struct.error):
            continue
        opened[0].close()
        for key in opened[4]:
            where.setdefault(key, path)
    return where


def key_of(text):
    return int.from_bytes(bytes.fromhex(text), "little")


def get_picture(names, what, path, key):
    from PIL import Image
    to = os.path.join(BUILD, "skin_" + "_".join(what))
    make.run(["convert", "-o", to, f"data/ttdb/peds/{os.path.basename(path)}/{key:016x}"], names)
    with Image.open(next(os.path.join(d, f) for d, _, fs in os.walk(to) for f in fs)) as im:
        return path, key, im.copy()


def find_pictures(names):
    """{(person, part): (store, key, the picture)}"""
    where, out = pictures_in_stores(), {}
    for what, options in PICTURES.items():
        key = next((k for k in map(key_of, options) if k in where), None)
        if key is None:
            raise Stop(f"The game's picture of the {what[0]}'s {what[1]} isn't where it was expected.")
        out[what] = get_picture(names, what, where[key], key)
    return out


def find_eyes(names, people, notes):
    """The same for the eyes of PEOPLE, {person: (name, text, skin)}. Who has none that can be found keeps theirs."""
    where, out = pictures_in_stores(), {}
    for person, (_, text, _) in people.items():
        eye = eye_picture(text)
        try:
            if eye is None or key_of(eye) not in where:
                raise Stop(f"their picture {eye} isn't in the stores")
            out[person, "eyes"] = get_picture(names, (person, "eyes"), where[key_of(eye)], key_of(eye))
        except Exception as e:
            notes.append(f"{person}'s eyes were left as they are: {type(e).__name__}: {e}")
    return out


def find_places(names, people, notes):
    """Tell rot.py where the lips are: by their bones, or else by the shape of the face. When neither says, it looks for
    their red. The report has both answers. And which part of the hands' picture is hand and forearm, for the blood."""
    import rot
    rot.MOUTH.clear()
    rot.ARMS.clear()
    for person in people:
        places = []
        try:
            import lips
            place, said = lips.find(names, person, PARTS["head"].format(PEOPLE[person][1]))
            places.append(place)
        except Exception as e:
            said = f"not found: {type(e).__name__}: {e}"
        notes.append(f"{person}'s mouth by the bones: {said}, place {[round(x, 3) for x in places[0]] if places else None}")
        try:
            import mouth
            place, said = mouth.find(names, person)
            places += [place] if place else []
        except Exception as e:
            said = f"{person}'s mouth on the shape: {type(e).__name__}: {e}"
        notes.append(said)
        if places:
            rot.MOUTH[person] = places[0]
        try:
            picture, said = mouth.arms(names, person)
            if picture:
                rot.ARMS[person] = picture
        except Exception as e:
            said = f"{person}'s forearms: {type(e).__name__}: {e}"
        notes.append(said)


def look(im, person, part, colour, strength):
    if colour == ROT:
        import rot
        return rot.rot(im, person, part, strength)
    return tint(im, COLOURS[colour][strength == "bright"], STRENGTHS[strength])


def plan(kinds):
    """(file title, id, colour, strength, person)"""
    return [(f"{c} {s} {p}", f"{c}_{s}_{p}", c, s, p) for c in kinds for s in STRENGTHS for p in PEOPLE]


def make_all(folder, report):
    """All the skins. The colours don't depend on the rotten skin, nor that on its eyes: what can't be made is left out."""
    faults = []
    for kinds, eyes in (([*COLOURS, ROT], True), ([*COLOURS, ROT], False), ([*COLOURS], False)):
        try:
            files = make_kinds(kinds, folder, report, eyes)
        except Exception as e:
            if ROT not in kinds:
                raise
            faults.append(f"{'the rotten eyes were' if eyes else 'the rotten skin was'} left out: {type(e).__name__}: {e}")
            for name in os.listdir(folder):
                os.remove(os.path.join(folder, name))
            continue
        if faults:
            with open(report, "a", encoding="utf-8", newline="\n") as f:
                f.write("".join(f"{x}\n" for x in faults))
        return files


def make_kinds(kinds, folder, report, eyes):
    install = make.install
    os.makedirs(install.WORK, exist_ok=True)
    install.clear(BUILD)
    os.makedirs(BUILD)
    try:
        names = os.path.join(BUILD, "names.txt")
        shutil.copy(install.NAMES, names)
        with open(names, "a", encoding="utf-8") as f:
            f.write("\n".join(["", *(p[0] for p in PEOPLE.values()), *(f"gto_skin_{p[1]}" for p in plan(kinds)), ""]))
        say(step="pictures", text="Colouring the skin")
        people, lines, files = {}, [], []
        for person, (who, sex) in PEOPLE.items():
            skin = {hexed(name64(n.format(sex))): part for part, n in PARTS.items()}
            who, text = find_person(names, who, skin)
            people[person] = who, text, skin
            lines.append(f"{person}: {who}, {len(RECORD.findall(text))} records")
        if ROT in kinds:
            find_places(names, people, lines)
        pictures, looks, adds = find_pictures(names), {}, []
        if eyes:
            pictures.update(find_eyes(names, people, lines))

        def parts(colour, person):
            return [*PARTS, "eyes"] if colour == ROT and (person, "eyes") in pictures else [*PARTS]
        for _, _, colour, strength, person in plan(kinds):
            for part in parts(colour, person):
                name = f"gto_skin_{colour}_{strength}_{person}_{part}"
                if name not in looks:
                    path, key, im = pictures[person, part]
                    looks[name] = look(im, person, part, colour, strength)
                    adds.append((path, key, name64(name)))
        st, mods, done = (os.path.join(BUILD, f"images_{k}") for k in ("game", "mod", "out"))
        os.makedirs(os.path.dirname(at(st, UI)))
        os.makedirs(at(mods, UI))
        store.grow(at(GAME, UI), at(st, UI), adds)
        for name, im in looks.items():
            im.save(os.path.join(at(mods, UI), f"{name64(name):016x}.png"))
        make.run(["mod", "pack", st, mods, "-o", done], names)

        if ROT in kinds:
            import rot
            lines += dict.fromkeys(rot.NOTES)
        from PIL import Image
        for title, sid, colour, strength, person in plan(kinds):
            who, text, skin = people[person]
            ped = f"gto_skin_{sid}"
            image_names = {part: f"gto_skin_{colour}_{strength}_{person}_{part}" for part in parts(colour, person)}
            xml, outfits, notes = recolour(text, ped, skin, {k: hexed(name64(n)) for k, n in image_names.items()}, eye_picture(text))
            lines += [f"{ped}: outfits {outfits}", *notes]
            if not outfits:
                raise Stop("The person who is copied has no outfit.")
            blob = make.pack(names, "outfit", KITS, [(f"{who}.zkit", f"{ped}.zkit")], {f"{ped}.zkit.xml": xml.encode()})
            shutil.rmtree(os.path.join(BUILD, "outfit_game"))
            shutil.rmtree(os.path.join(BUILD, "outfit_mod"))
            shutil.rmtree(os.path.join(BUILD, "outfit_out"))
            data = bytearray()

            def add(b):
                data.extend(bytes(-len(data) % 16))
                spot = [len(data), len(b), hashlib.sha256(b).hexdigest()]
                data.extend(b)
                return spot
            about = {"id": sid, "like": f"{name64(who):016x}", "outfits": [[int(a, 16), int(b, 16)] for a, b in outfits.items()], "outfit": add(blob), "images": []}
            for n in dict.fromkeys(image_names.values()):
                mean = looks[n].convert("RGB").resize((1, 1), Image.BOX).getpixel((0, 0))
                about["images"].append({"name": n, "mean": mean, "part": add(make.image(at(done, UI), name64(n)))})
            head = json.dumps(about).encode()
            head = b"GTA6SKIN" + struct.pack("<II", 1, len(head)) + head
            path = os.path.join(folder, title + ".skin")
            with open(path + ".new", "wb") as f:
                f.write(head + bytes(-len(head) % 16) + data)
            os.replace(path + ".new", path)
            files.append(path)
        with open(report, "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join([f"skin colours, recipe {RECIPE}", *(f"{'/'.join(k)}: {v[1]:016x} in {os.path.basename(v[0])}, {v[2].size}, {v[2].mode}" for k, v in pictures.items()), *lines, ""]))
        return files
    finally:
        try:
            install.clear(BUILD)
        except OSError:
            pass
