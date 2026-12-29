"""Builds our models (torn bellies, guts on the ground, holes through a chest, pieces that fly, bare bones) from a small camera of the player's own
game and puts them where VISE looks for models. The game must be closed.

    python build_guts.py add <game folder> <characters-setup folder> <folder with vodka.exe, vodka-continued.exe, larp.exe or tequila.exe> <folder for the report>
    python build_guts.py update <the same four folders>
    python build_guts.py try <the same four folders>
    python build_guts.py remove <folder with the same program>

`add` only reads the game. It writes nothing until all of them are built, and only files named gto_*. `try`
builds them and throws them away again, so the game may run meanwhile. `remove` takes away exactly
what `add` put there. `update` is for the setup: it adds them, or puts new ones over those that `add` put there, and
leaves the old ones alone when the new ones can't be built. The models hold data of the game: they stay on this computer. report.txt has only facts.
"""
import json, os, pathlib, re, struct, subprocess, sys, tempfile, traceback

HERE = os.path.dirname(os.path.abspath(__file__))
for part in ("stream-prop", "stream-texture"):
    sys.path.insert(0, os.path.join(HERE, "tool", part))
import drawable_write, map_types, mesh, rsc8, stream_prop, zdr_slots  # noqa: E402

CAMERA = stream_prop.DEFAULT_MODEL
PLACE = "levels.rpf/levels/americas/props/electronics"
MODELS = {
    "belly": "gto_torn_belly", "rib": "gto_torn_belly_rib", "pile": "gto_guts",
    "hole": "gto_chest_hole", "hole_b": "gto_chest_hole_b", "hole_big": "gto_chest_hole_big", "hole_big_b": "gto_chest_hole_big_b",
    "chunk": "gto_flesh_chunk", "strand": "gto_gut_strand",
    "gash": "gto_belly_gash", "open": "gto_belly_open", "link": "gto_gut_link",
    "arm_l": "gto_bone_arm_l", "arm_r": "gto_bone_arm_r", "leg_l": "gto_bone_leg_l", "leg_r": "gto_bone_leg_r",
}
SEEN_FROM = [5.0, 12.0, 30.0, 9998.0]  # metres up to which each of the four levels of detail is drawn
TINT = 0x2C8D7182  # the palette that this camera multiplies its colours with
LIST = "gto_guts_files.txt"
RUNNERS = ("vodka.exe", "vodka-continued.exe", "larp.exe", "larpcity.exe", "tequila.exe")
# Whose palette each one gets: the camera's own, as VISE does it, or that of the colour chart, which makes grays violet.
PALETTE = {folder: "own" for folder in MODELS}


class Game:
    def __init__(self, folder, setup, out):
        self.folder = pathlib.Path(folder)
        # the characters setup by itself has its parts in "setup", the one in the All-In-One right there
        app = next((a for a in (os.path.join(setup, "app"), os.path.join(setup, "setup", "app")) if os.path.isdir(a)), os.path.join(setup, "app"))
        self.tool = os.path.join(app, "external", "vicerpf-carve", "target", "release", "vicerpf.exe")
        self.exe = os.path.join(folder, "game_scarlett_master.exe")
        for f in (self.tool, self.exe, os.path.join(folder, "levels.rpf")):
            if not os.path.isfile(f):
                sys.exit(f"not there: {f}")
        self.names = os.path.join(out, "names.txt")
        known = [os.path.join(app, "importer", "data", "names.txt"), os.path.join(os.environ.get("LOCALAPPDATA", ""), "vicerpf", "names.txt")]
        with open(self.names, "w", encoding="utf-8", newline="\n") as f:
            for k in known:
                if os.path.isfile(k):
                    f.write(open(k, encoding="utf-8", errors="replace").read().rstrip("\n") + "\n")
            f.write("\n".join([CAMERA, "levels", "americas", "props", "electronics", "am_electronics", "am_electronics_metadata"]) + "\n")

    def run(self, *args):
        p = subprocess.run([self.tool, "--exe", self.exe, *args], cwd=self.folder, capture_output=True, env={**os.environ, "VICERPF_NAMES": self.names}, timeout=300)
        if p.returncode:
            raise RuntimeError(f"vicerpf {' '.join(args)}: {p.stderr.decode(errors='replace').strip()[-400:]}")
        return p.stdout

    def file(self, archive, name, say):
        """The one of this name in an archive, whatever its ending."""
        entries = [json.loads(line) for line in self.run("--json", "ls", archive).splitlines() if line.strip()]
        count = len(entries)
        entries = [e for e in entries if e.get("name")]  # it has no name for those that our list does not know
        e = next((e for e in entries if e["name"].lower().split("/")[-1].split(".")[0] == name), None)
        if e is None:
            raise RuntimeError(f"{name} is not among the {count} files in {archive}, known are {[x['name'] for x in entries[:5]]}")
        kind = str(e.get("type", ""))
        full = f"{archive}/{e['name']}" + ("" if not kind or e["name"].endswith("." + kind) else "." + kind)
        data = self.run("cat", full)
        say(f"{full}: {len(data)} bytes, {json.dumps(e)}")
        return data, e


def sizes_of(flags):
    return flags[0] & rsc8.SYSTEM_SIZE_MASK, flags[1] & rsc8.GRAPHICS_SIZE_MASK


def fit_bounds(typ, low, high, say):
    """The size that the game goes by to decide whether to draw it: ours instead of the camera's, which is a hand wide."""
    m = map_types.Meta(typ)
    at = m.where(map_types._archetypes(m)[1][0])
    _, fields = m.structs[map_types.meta_hash("CBaseArchetypeDef")]
    middle = [(a + b) / 2 for a, b in zip(low, high)]
    far = sum((b - c) ** 2 for b, c in zip(high, middle)) ** 0.5
    ours = {"bbMin": low, "bbMax": high, "bsCentre": middle, "bsRadius": [far]}
    was = {}
    for name, new in ours.items():
        field = fields.get(map_types.meta_hash(name))
        if field is None:
            say(f"  this game has no field {name}, the camera's size stays")
            return typ
        was[name] = struct.unpack_from(f"<{len(new)}f", m.s, at + field[0])
    say(f"  size of the camera: {was}")
    if not all(abs(x) < 0.5 for v in was.values() for x in v) or not 0.01 < was["bsRadius"][0] < 0.5:
        say("  that is no size of a camera, so it stays as it is")
        return typ
    for name, new in ours.items():
        struct.pack_into(f"<{len(new)}f", m.s, at + fields[map_types.meta_hash(name)][0], *new)
    return bytes(m.s)


def runner_state(runner, say):
    plugins = pathlib.Path(runner, "plugins")
    for f in ("vise-vfs.asi",):
        at = next(iter(sorted(plugins.rglob(f))), None) if plugins.is_dir() else None
        say(f"{f}: {'there, ' + str(at.relative_to(runner)) if at else 'not there'}")


def add(folder, setup, runner, out, keep=True, over=False):
    os.makedirs(out, exist_ok=True)
    report = open(os.path.join(out, "report.txt"), "w", encoding="utf-8")

    def say(text):
        print(text); report.write(text + "\n"); report.flush()

    if not any(os.path.isfile(os.path.join(runner, r)) for r in RUNNERS):
        sys.exit(f"no vodka.exe, vodka-continued.exe, larp.exe or tequila.exe in {runner}")
    if not over and os.path.exists(os.path.join(runner, "mods", LIST)):
        sys.exit("they are there already: remove them first")
    runner_state(runner, say)
    game = None
    try:
        game = Game(folder, setup, out)
        with tempfile.TemporaryDirectory(prefix="gto_guts_") as work:
            build(game, work, say)
            if not keep:
                say("DONE, all of them can be built, nothing was put in the game"); return 0
            files = sorted(p for p in pathlib.Path(work).rglob("*") if p.is_file())
            if over:
                remove(runner)
            os.makedirs(os.path.join(runner, "mods"), exist_ok=True)
            for p in files:
                if pathlib.Path(runner, "mods", p.relative_to(work)).exists():
                    raise RuntimeError(f"{p.name} is there already")
            with open(os.path.join(runner, "mods", LIST), "w", encoding="utf-8") as f:  # first, so that all can be removed
                f.write("".join(p.relative_to(work).as_posix() + "\n" for p in files))
            for p in files:
                to = pathlib.Path(runner, "mods", p.relative_to(work))
                to.parent.mkdir(parents=True, exist_ok=True)
                to.write_bytes(p.read_bytes())
                say(f"put in mods/{p.relative_to(work).as_posix()}, {p.stat().st_size} bytes")
        say("DONE")
        return 0
    except (Exception, SystemExit):
        say(traceback.format_exc()); say("FAILED, the reason is above")
        return 1
    finally:
        if game:
            os.remove(game.names)
        report.close()


def build(game, work, say):
    donor, _ = game.file(f"{PLACE}/am_electronics.rpf", CAMERA, say)
    typ, _ = game.file(f"{PLACE}/am_electronics_metadata.rpf", "am_electronics", say)
    dr_flags, typ_flags = stream_prop.DEFAULT_DR_FLAGS, stream_prop.DEFAULT_TYP_FLAGS
    if len(donor) != sum(sizes_of(dr_flags)):
        raise RuntimeError(f"the camera is {len(donor)} bytes, not {sum(sizes_of(dr_flags))}: another version of the game?")
    body = stream_prop.body_shader(donor, dr_flags[0])
    if body != 0:
        raise RuntimeError(f"the camera is drawn with shader {body}, and only 0 can be given the chart")
    stream = os.path.join(work, "stream", "addon")
    os.makedirs(stream)
    chart = [drawable_write.DIFFUSE_TEX, drawable_write.SPECULAR_TEX]
    for folder, name in MODELS.items():
        model = os.path.join(HERE, "model", folder)
        say(name)
        # Each corner of a model points at the middle of one of the 25 colours of the camera's chart, so no pictures of
        # ours are needed, nor VISE's part for them.
        lods = [[(body, mesh.read_obj(os.path.join(model, f"lod{i}.obj"), {}))] for i in range(3)]
        made = drawable_write.transplant(donor, dr_flags[0], dr_flags[1], lods, body, SEEN_FROM)
        made = drawable_write.share_textures(made, stream_prop.PALETTE_SHADER, body, chart)
        palette = "own"
        if PALETTE[folder] == "chart":
            try:
                made = drawable_write.share_textures(made, stream_prop.PALETTE_SHADER, body, [TINT])
                palette = "chart"
            except SystemExit as problem:
                say(f"  the palette of the chart cannot be used: {problem}")
        say(f"  palette: {palette}, slots " + ", ".join(f"{s['param']:#010x} {s['key']:#018x}" for s in zdr_slots.read_slots(made)))
        points = [p for _, m in lods[0] for p in m.pos]
        low, high = [min(p[k] for p in points) for k in range(3)], [max(p[k] for p in points) for k in range(3)]
        kind = fit_bounds(map_types.make(typ, CAMERA, name), low, high, say)
        kind = map_types.resource(kind, *typ_flags)
        pathlib.Path(stream, name + ".zdr").write_bytes(made)
        pathlib.Path(stream, name + ".ztyp").write_bytes(kind)


def remove(runner):
    listed = os.path.join(runner, "mods", LIST)
    if not os.path.isfile(listed):
        print("nothing of ours is there"); return 0
    for line in open(listed, encoding="utf-8").read().split("\n"):
        if re.fullmatch(r"(stream/addon|textures)/gto_[a-z_]+\.(zdr|ztyp|dgtex)", line):
            p = os.path.join(runner, "mods", *line.split("/"))
            if os.path.isfile(p):
                os.remove(p); print("removed", line)
    os.remove(listed)
    return 0


if __name__ == "__main__":
    if len(sys.argv) == 6 and sys.argv[1] in ("add", "update", "try"):
        sys.exit(add(*sys.argv[2:], keep=sys.argv[1] != "try", over=sys.argv[1] == "update"))
    elif len(sys.argv) == 3 and sys.argv[1] == "remove":
        sys.exit(remove(sys.argv[2]))
    sys.exit(__doc__)
