"""Makes the "worn" .skin files: copies of a few of the game's people whose clothes are filthy, bloody and torn, for the
Gruesome look. The mod takes the clothes off them and puts them on someone who turns. Lives beside skins.py, whose tools it
uses, and never touches its files.

    make_all(folder, report)     adds "worn a man.skin" and so on to FOLDER and its notes to the end of REPORT. Returns the files

Ordinary cloth has no colour picture: the game mixes it from a list. A garment shows a picture when its records name one and
use the slot for plain pictures (seen in the game on trousers: tools/zdd/NOTES.md of VicePeds, "The model's own textures").
Seen in the game, by the numbers of what they wore: with the surface picture of a glove, garments whose records list
the slot of cloth show our picture (six kinds, men's and women's), those that list none stay black (three of four). With a
garment's own surface, or the empty one, everything was dark. So all use the glove's, and what lists no slot is swapped for
another garment of the same person that does.
"""
import hashlib
import json
import os
import re
import shutil
import struct

import make
import skins
import store
import worn
from hashes import joaat, name64
from make import BUILD, GAME, KITS, Stop, UI, at, say

# who is copied, in the order they are tried. Lance wears a worn-out tank top and trousers, and is known to work
PEOPLE = {"man": ("cs_lance_the_dancer", "cs_doug", "a_m_x_aa_vagrant_mixed_mixed_low_00"),
          "woman": ("a_f_x_aa_vagrant_mixed_mixed_low_00", "a_f_x_aa_tweaker_mixed_mixed_low_00", "a_f_x_aa_junkie_mixed_mixed_low_00")}
FIRST = {("b", "man"): "cs_doug"}  # who a kind starts with, so that not everybody wears the same
TOPS = ("tshirts", "shirts", "tanktops", "sweatshirts", "hoodies", "jackets", "basetops", "gilets", "vests", "dress", "fullbody")
BOTTOMS = ("pants", "shorts", "skirts", "basebottoms")
SLOTS = {"%08X" % joaat(w): part for part, words in (("top", TOPS), ("bottom", BOTTOMS))
         for s in words for w in {s, s.rstrip("s"), s.rstrip("s") + "s"}}
SURFACE = "f912ffb0fec5ccd3"  # a glove's, a plain picture of the game's
SHINE, WEAR = "535e13f28ae835fe", "b46fb7c500240862"  # plain cloth's and plain boots'
CLOTH, PLAIN = "0x1A271DE4", "0x1D543995"  # the slots of mixed cloth and of plain pictures


def stored(key):
    """A picture's number as the records hold it, low byte first"""
    return bytes.fromhex(key)[::-1].hex()


def dress(text, ped, pictures, surface, known):
    """The person's file with new numbers and our PICTURES {part: hex} on the clothes.
    Returns (text, {old outfit: new}, the parts that were changed, notes)."""
    records = [m[0] for m in skins.RECORD.finditer(text)]
    ids = [skins.field(r, "65121749")[2:] for r in records]
    new = {i: "%08X" % joaat(f"{ped}_{i}") for i in ids}
    if len(set(ids)) != len(ids) or len(set(new.values()) | set(ids)) != 2 * len(ids):
        raise Stop("A person's file isn't as expected.")
    changed, notes = set(), []
    parent = {i: skins.field(r, "080EEC39")[2:] for i, r in zip(ids, records)}
    slot_of = {i: skins.field(r, "B53667BE")[2:].upper() for i, r in zip(ids, records)}
    garments = {i: CLOTH in r or PLAIN in r for i, r in zip(ids, records)
                if slot_of[i] in SLOTS and parent[i].strip("0") and skins.pieces_of(r) - {"0" * 16}}
    order = ["%08X" % joaat(w) for w in (*TOPS, *BOTTOMS)]
    instead = {}  # {thing: the one worn in its place}
    for i in ids:
        if garments.get(parent[i], True):
            continue
        slot = slot_of[parent[i]]
        others = [k for k in ids if garments.get(parent[k]) and SLOTS[slot_of[parent[k]]] == SLOTS[slot]]
        others.sort(key=lambda k: (slot_of[parent[k]] != slot, order.index(slot_of[parent[k]]) if slot_of[parent[k]] in order else 99))
        others = [k for k in others if slot_of[parent[k]] == slot_of[parent[others[0]]]]
        if others:
            instead[i] = others[len(instead) % len(others)]

    def change(m):
        r, i = m[0], skins.field(m[0], "65121749")[2:]
        if m[1] == "A9D57751":
            r, n = skins.IDS.subn(lambda k: k[1] + instead.get(k[2], k[2]) + "<", r)
            swapped = sum(k in instead for _, k in skins.IDS.findall(m[0]))
            notes.append(f"  outfit {i}: {n} numbers, {swapped} things swapped for others")
            return r
        slot = skins.field(r, "B53667BE")[2:].upper()
        part, pieces = SLOTS.get(slot), skins.pieces_of(r) - {"0" * 16}
        cloth, plain = r.count(CLOTH), r.count(PLAIN)
        notes.append(f"  {i} -> {new[i]} on {skins.field(r, '080EEC39')[2:]}, slot {slot}, {part or '-'}, look {skins.field(r, 'E13EBAF8')}, "
                     f"cloth {cloth} plain {plain}, pieces {sorted(known.get(p, p) for p in pieces)[:3]}, "
                     f"pictures {re.findall('hex=.1.>([0-9a-f]{16})<', r)[:4]}")
        if not part:
            return r
        r = re.sub(r"(<_0xE13EBAF8>)0x[0-9A-F]{8}", r"\g<1>0x00000000", r)
        if pieces:
            for name, value in (("EAD733FC", pictures[part]), ("D689B17F", surface and stored(surface)), ("9D1000D8", stored(SHINE)), ("7DEBA6F8", stored(WEAR))):
                if value:
                    r = re.sub(rf'(<_0x{name} hex="1">)(?!0{{16}})[0-9a-f]{{16}}<', rf"\g<1>{value}<", r)
            r = r.replace(CLOTH, PLAIN)
            changed.add(part)
        return r
    text = skins.RECORD.sub(change, text)
    text = skins.IDS.sub(lambda m: m[1] + new.get(m[2], m[2]) + "<", text)
    return text, {i: new[i] for i, r in zip(ids, records) if 'type="_0xA9D57751"' in r}, changed, notes


def make_all(folder, report):
    lines = ["", "== dead people's clothes"]
    try:
        return make_files(folder, lines)
    finally:
        with open(report, "a", encoding="utf-8", newline="\n") as f:
            f.write("\n".join([*lines, ""]))
        try:
            make.install.clear(BUILD)
        except OSError:
            pass


def make_files(folder, lines):
    from PIL import Image
    make.install.clear(BUILD)
    os.makedirs(BUILD)
    plan = [(k, p, f"gto_skin_worn_{k}_{p}") for k in worn.KINDS for p in PEOPLE]
    names = os.path.join(BUILD, "names.txt")
    shutil.copy(make.install.NAMES, names)
    everyone = {who for who in [*sum(PEOPLE.values(), ()), *FIRST.values()]}
    with open(names, "a", encoding="utf-8") as f:
        f.write("\n".join(["", *sorted(everyone), *(ped for _, _, ped in plan), ""]))
    known = {}
    with open(os.path.join(make.ROOT, "tools", "data", "kits.json"), encoding="utf-8") as f:
        for kit in json.load(f):
            for v in kit["variants"]:
                known.update({skins.hexed(name64(n)): n for key, n in v["refs"] if key == "_0x41ACF8EB" and not n.startswith("0x")})

    say(step="pictures", text="Tearing the clothes")
    path, key, like = skins.find_pictures(names)["man", "head"]  # our pictures take the size and kind of this one
    looks = {f"{ped}_{part}": worn.worn(k, part, like.size[0]).resize(like.size).convert(like.mode) for k, _, ped in plan for part in ("top", "bottom")}
    st, mods, done = (os.path.join(BUILD, f"images_{k}") for k in ("game", "mod", "out"))
    os.makedirs(os.path.dirname(at(st, UI)))
    os.makedirs(at(mods, UI))
    store.grow(at(GAME, UI), at(st, UI), [(path, key, name64(n)) for n in looks])
    for n, im in looks.items():
        im.save(os.path.join(at(mods, UI), f"{name64(n):016x}.png"))
    make.run(["mod", "pack", st, mods, "-o", done], names)

    texts, files = {}, []
    for kind, person, ped in plan:
        blob = None
        for who in dict.fromkeys([FIRST.get((kind, person)), *PEOPLE[person]]):
            if who is None:
                continue
            try:
                if who not in texts:
                    texts[who] = skins.read(skins.kits_as_text(names, f"{KITS}/{who}.zkit", os.path.join(BUILD, f"like_{who}"))[0])
                xml, outfits, changed, notes = dress(texts[who], ped, {p: skins.hexed(name64(f"{ped}_{p}")) for p in ("top", "bottom")}, SURFACE, known)
                lines += [f"{ped}: like {who}, {len(notes)} records, changed {sorted(changed)}, outfits {outfits}", *notes]
                if not outfits or changed != {"top", "bottom"}:
                    lines.append("  not used: it needs an outfit, a top and a bottom")
                    continue
                blob = make.pack(names, "outfit", KITS, [(f"{who}.zkit", f"{ped}.zkit")], {f"{ped}.zkit.xml": xml.encode()})
                break
            except Exception as e:  # the next one may do
                lines.append(f"  {who} for {ped}: {type(e).__name__}: {e}")
            finally:
                for d in ("game", "mod", "out"):
                    shutil.rmtree(os.path.join(BUILD, f"outfit_{d}"), ignore_errors=True)
        if blob is None:
            continue
        data = bytearray()

        def add(b):
            data.extend(bytes(-len(data) % 16))
            spot = [len(data), len(b), hashlib.sha256(b).hexdigest()]
            data.extend(b)
            return spot
        about = {"id": ped[len("gto_skin_"):], "like": f"{name64(who):016x}", "outfits": [[int(a, 16), int(b, 16)] for a, b in outfits.items()], "outfit": add(blob), "images": []}
        for part in ("top", "bottom"):
            n = f"{ped}_{part}"
            mean = looks[n].convert("RGB").resize((1, 1), Image.BOX).getpixel((0, 0))
            about["images"].append({"name": n, "mean": mean, "part": add(make.image(at(done, UI), name64(n)))})
        head = json.dumps(about).encode()
        head = b"GTA6SKIN" + struct.pack("<II", 1, len(head)) + head
        to = os.path.join(folder, f"worn {kind} {person}.skin")
        with open(to + ".new", "wb") as f:
            f.write(head + bytes(-len(head) % 16) + data)
        os.replace(to + ".new", to)
        files.append(to)
    lines.append(f"{len(files)} of {len(plan)} made")
    return files
