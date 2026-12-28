"""Adds Grand Theft Oxygen's own characters to the game, or takes them out again.

The game's files are only read. From them and our models this makes one .character file each, on this computer, because
the finished files hold parts of the game and can't be handed out. They go into the runner's mods folder together with
two small loader files, and the game has them from its next start.

    add_characters.py add    [--game FOLDER] [--runner FOLDER] [--only "Overtime Otis,..."] [--test FOLDER]
    add_characters.py add --no-skin     the same without the coloured skin, which it takes out when it is there
    add_characters.py add --no-clothes  the same without the worn clothes of the Gruesome look
    add_characters.py add --no-player   the same without the dead skin for Lucia and Jason ("Play as the zombie")
    add_characters.py add --no-test     with the skin, but without the script that shows it on keys
    add_characters.py remove [--runner FOLDER]

--test makes the files in FOLDER and changes nothing else.
"""
import argparse
import concurrent.futures
import ctypes
import glob
import hashlib
import json
import lzma
import os
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from progress import Bar  # noqa: E402

APP = os.path.join(HERE, "app")
MODELS = os.path.join(HERE, "characters")
HOME = os.path.join(os.environ.get("LOCALAPPDATA") or HERE, "GrandTheftOxygen")
MADE = os.path.join(HOME, "characters")  # finished files, kept so that a second run is quick
NOTE = os.path.join(HOME, "characters.json")
QUIET = getattr(subprocess, "CREATE_NO_WINDOW", 0)
RUNNERS = ("vodka.exe", "vodka-continued.exe", "larp.exe", "larpcity.exe", "tequila.exe")
EXES = "vodka.exe, vodka-continued.exe, larp.exe or tequila.exe"
GAME_EXE = "game_scarlett_master.exe"
OURS = (".character", ".skin", ".luau")  # what is always taken out again
RECIPE = 1  # raise when the way characters are built changes, so that all are made again


class Stop(Exception):
    """A reason to stop that the player can read."""


def title(slug):
    """Dr Gale Force Real from dr_gale_force_real. The mod looks characters up by these names (scripts/lib/kinds.luau)."""
    return " ".join(w.capitalize() for w in slug.split("_"))


def read_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def write_json(path, what):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".new", "w", encoding="utf-8") as f:
        json.dump(what, f, indent=1)
    os.replace(path + ".new", path)


def digest(path):
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


# ---------- finding things ----------

def is_game(folder):
    return bool(folder) and all(os.path.isfile(os.path.join(folder, f)) for f in (GAME_EXE, "packs.rpf", "common.rpf"))


def is_runner(folder):
    return bool(folder) and any(os.path.isfile(os.path.join(folder, r)) for r in RUNNERS)


def runner_in(folder):
    """The folder with the runner's program: FOLDER, or for LarpCity the bin folder in it. Tequila keeps its experimental
    version in a folder of its own, with a tequila.exe in it that isn't the one to use."""
    if folder and os.path.isfile(os.path.join(folder, "tequila-native.exe")):
        folder = os.path.dirname(os.path.abspath(folder))
    return next((f for f in (folder, *(os.path.join(folder, *sub) for sub in (("bin",), ("Larp", "bin")))) if is_runner(f)), None) if folder else None


def mods_of(runner):
    """The mods folder to use. LarpCity loads the one beside its bin folder first, then the one in it. Two copies of the
    loader files would get in each other's way, so when the first one has them already, ours go there too."""
    before = note_for(runner).get("mods")
    if before:
        return before
    beside = os.path.join(os.path.dirname(runner), "mods")
    if os.path.basename(runner).lower() == "bin" and any(os.path.exists(os.path.join(beside, f)) for f in ("vicerpf_mods.dll", "CustomCharacters.dll")):
        return beside
    return os.path.join(runner, "mods")


def note_for(runner):
    """What this added to RUNNER before."""
    note = read_json(NOTE)
    if note.get("runner") == runner:  # as the first version of this setup wrote it
        return {"files": note.get("files", []), "game": note.get("game")}
    return note.get("runners", {}).get(runner, {})


def write_note(runner, what):
    note = read_json(NOTE)
    runners = note.get("runners", {})
    if note.get("runner"):
        runners.setdefault(note["runner"], {"files": note.get("files", []), "game": note.get("game")})
    runners.pop(runner, None)
    if what:
        runners[runner] = what
    write_json(NOTE, {"last": runner, "game": (what or {}).get("game") or note.get("game"), "runners": runners})


def launchers(runner=None):
    """Every folder that VODKA's launcher, Tequila's or Americas Launcher has in its settings. Vodka Continued uses VODKA's file, or
    in its portable mode one in RUNNER."""
    out = []

    def look(what):
        if isinstance(what, str):
            if os.path.isabs(what):
                out.extend([what, os.path.dirname(what)])
        elif isinstance(what, (dict, list)):
            for w in what.values() if isinstance(what, dict) else what:
                look(w)
    for base in ("APPDATA", "LOCALAPPDATA"):
        for rel in (r"app.skuza.vodka\launcher-config.json", r"app.tequila.launcher\launcher-config.json", r"AmericasLauncher\config.json"):
            look(read_json(os.path.join(os.environ.get(base, ""), rel)))
    if runner:
        look(read_json(os.path.join(runner, "launcher-config.json")))
    return out


def usual():
    """Where VODKA is installed, and where Americas Launcher builds it."""
    local = os.environ.get("LOCALAPPDATA", "")
    return [os.path.join(local, "vodka"), os.path.join(local, "Vodka Continued"), os.path.join(local, "larp-more-better"), os.path.join(local, "Tequila"), *glob.glob(os.path.join(local, "AmericasLauncher", "sources", "*", "target", "release"))]


def above():
    """This folder and the ones it is in: the runner's is among them when the mod is unzipped there."""
    at = HERE
    while True:
        yield at
        up = os.path.dirname(at)
        if up == at:
            return
        at = up


def ask(what, good, wrong):
    """A folder from the player, typed, pasted or dragged into the window. An .exe in it will do too."""
    print()
    while True:
        try:
            said = input(f"{what}\nDrag it into this window and press Enter: ").strip().strip('"')
        except EOFError:
            raise Stop(wrong) from None
        if not said:
            raise Stop("Nothing was changed.")
        for folder in (said, os.path.dirname(said)):
            if good(folder):
                return os.path.abspath(good(folder) if isinstance(good(folder), str) else folder)
        print(wrong)


def find(given, known, good, what, wrong):
    if given:
        if not good(given):
            raise Stop(f"{wrong} ({given})")
        known = [given]
    for k in known:
        found = good(k)
        if found:
            return os.path.abspath(found if isinstance(found, str) else k)
    return ask(what, good, wrong)


def different(folders):
    """The runner folders among FOLDERS, each of them once."""
    out = {}
    for f in folders:
        found = runner_in(f)
        if found:
            found = os.path.abspath(found)
            out.setdefault(os.path.normcase(os.path.realpath(found)), found)
    return list(out.values())


def built(runner):
    return max(os.path.getmtime(os.path.join(runner, r)) for r in RUNNERS if os.path.isfile(os.path.join(runner, r)))


def choose(runners):
    """Which of several the player means."""
    runners = sorted(runners, key=built, reverse=True)
    print("\nThere is more than one VODKA, Vodka Continued, Tequila or LarpCity on this computer:\n")
    for n, r in enumerate(runners, 1):
        ours = "   (has our characters)" if note_for(r).get("files") else ""
        print(f"  {n}. {r}\n     from {time.strftime('%Y-%m-%d %H:%M', time.localtime(built(r)))}{ours}")
    print()
    while True:
        try:
            said = input("Type the number of the one you play with and press Enter: ").strip()
        except EOFError:
            raise Stop("Nothing was changed.") from None
        if not said:
            raise Stop("Nothing was changed.")
        if said.isdecimal() and 1 <= int(said) <= len(runners):
            return runners[int(said) - 1]
        print(f"Please type a number from 1 to {len(runners)}.")


def find_runner(given, only_ours=False):
    """The runner's folder. This asks when it could be more than one. ONLY_OURS looks where our characters are first."""
    question = (f"Where is your VODKA, Vodka Continued, Tequila or LarpCity folder, the one with {EXES} in it?",
                f"There is no {EXES} in that folder.")
    if given:
        return find(given, [], runner_in, *question)
    note = read_json(NOTE)
    before = different([note.get("runner"), note.get("last"), *note.get("runners", {})])
    around = different(above())[:1]  # whoever unzips this in the runner's folder means that one
    if around:  # as it is written in the note
        around = [r for r in before if len(different([r, *around])) == 1] or around
    ours = [r for r in before if note_for(r).get("files")]
    if only_ours and ours:
        found = around if around and around[0] in ours else ours
    else:
        found = around or different([*before, *usual(), *launchers()])
    return choose(found) if len(found) > 1 else found[0] if found else ask(question[0], runner_in, question[1])


def find_game(given, runner):
    return find(given, [read_json(NOTE).get("game"), *launchers(runner), runner, os.path.join(runner, "game")], is_game,
                f"Where is your copy of the game, the folder with {GAME_EXE} in it?", f"{GAME_EXE} and packs.rpf aren't in that folder.")


def running():
    out = subprocess.run(["tasklist", "/fo", "csv", "/nh"], capture_output=True, creationflags=QUIET).stdout.decode(errors="replace").lower()
    if '"' not in out:
        raise Stop("Couldn't check whether the game is open, so nothing was changed.")
    return any(f'"{p}"' in out for p in (*RUNNERS, GAME_EXE))


# ---------- making ----------

def unpack_names():
    """The list of the game's file names is large, so it comes packed."""
    names = os.path.join(APP, "tools", "data", "names.txt")
    if not os.path.isfile(names):
        with lzma.open(names + ".xz") as f, open(names + ".new", "wb") as g:
            shutil.copyfileobj(f, g)
        os.replace(names + ".new", names)


def make_one(slug, game, runner, out):
    """Runs in a process of its own (see worker): the build tools keep one work folder each."""
    work = os.path.join(HOME, "work", slug)
    env = {**os.environ, "CHARACTERSWAP_WORK": work, "CHARACTERSWAP_GAME": game, "CHARACTERSWAP_VODKA": os.path.dirname(mods_of(runner)),
           "PATH": os.path.dirname(sys.executable) + os.pathsep + os.environ.get("PATH", "")}  # the archive tool needs Python's vcruntime140.dll
    p = subprocess.run([sys.executable, "-X", "utf8", __file__, "worker", os.path.join(MODELS, slug + ".glb"), title(slug), out],
                       capture_output=True, creationflags=QUIET, env=env)
    lines = p.stdout.decode(errors="replace").strip().splitlines()
    try:
        said = json.loads(lines[-1])
    except (IndexError, ValueError):
        said = {"error": p.stderr.decode(errors="replace").strip()[-600:] or "it stopped without saying why"}
    if p.returncode == 0 and os.path.isfile(out):
        shutil.rmtree(work, ignore_errors=True)
        return None
    log = os.path.join(HOME, "error.txt")
    with open(log, "a", encoding="utf-8") as f:
        f.write(f"== {time.strftime('%Y-%m-%d %H:%M')} {title(slug)}\n{said.get('error')}\n{p.stderr.decode(errors='replace')}\n")
        for part in ("last_error.txt", "last_build.txt"):
            if os.path.isfile(os.path.join(work, part)):
                with open(os.path.join(work, part), encoding="utf-8", errors="replace") as g:
                    f.write(f"-- {part}\n{g.read()[-6000:]}\n")
    return said.get("error") or "it stopped without saying why"


SKINS, CLOTHES, PLAYER = "skin colours", "worn clothes", "player's skin"
# what the worker is called with, what the bar and the text say, and about how many seconds it takes
KINDS = {SKINS: ("skins", "Skins", "coloured skin", 120), CLOTHES: ("clothes", "Worn clothes", "worn clothes", 60),
         PLAYER: ("player", "Lucia and Jason", "dead skin for Lucia and Jason", 60)}
SKIN_TEST = "gto_skin_test.luau"


def make_kind(what, sources, folder, report, game, runner, to):
    """The .skin files of one kind, made in one go in FOLDER by a process of its own. Returns (its files, why there are none).
    Those made before by the same SOURCES from the same game are used again."""
    tools, stamps = os.path.join(APP, "tools", "characters"), read_json(os.path.join(to, "made.json"))
    exe = os.stat(os.path.join(game, GAME_EXE))
    want = [*sources(tools), exe.st_size, exe.st_mtime_ns]
    there = lambda: sorted(glob.glob(os.path.join(folder, "*.skin")))
    if stamps.get(what) == want and there():
        return there(), None
    unpack_names()
    order, bar, text, seconds = KINDS[what]
    print(f"\nMaking the {text}. This takes a few minutes.\n", flush=True)
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder)
    work = os.path.join(HOME, "work", "skins")
    env = {**os.environ, "CHARACTERSWAP_WORK": work, "CHARACTERSWAP_GAME": game, "CHARACTERSWAP_VODKA": runner,
           "PATH": os.path.dirname(sys.executable) + os.pathsep + os.environ.get("PATH", "")}
    with Bar(bar, seconds=seconds, work=work):
        p = subprocess.run([sys.executable, "-X", "utf8", __file__, order, folder, report],
                           capture_output=True, creationflags=QUIET, env=env)
    if p.returncode or not there():
        shutil.rmtree(folder, ignore_errors=True)
        why = p.stderr.decode(errors="replace").strip()
        with open(os.path.join(HOME, "error.txt"), "a", encoding="utf-8") as f:
            f.write(f"== {time.strftime('%Y-%m-%d %H:%M')} {what}\n{p.stdout.decode(errors='replace')}\n{why}\n")
        with open(report, "w" if what == SKINS else "a", encoding="utf-8") as f:
            f.write(f"not made\n{why[-6000:]}\n")
        return [], (why.splitlines() or ["it stopped without saying why"])[-1]
    shutil.rmtree(work, ignore_errors=True)
    stamps[what] = want
    write_json(os.path.join(to, "made.json"), stamps)
    return there(), None


def make_skins(game, runner, to):
    """The coloured and the rotten skin for ordinary zombies."""
    def recipe(tools):
        with open(os.path.join(tools, "skins.py"), encoding="utf-8") as f:
            return [next(int(line.split("=")[1]) for line in f if line.startswith("RECIPE ="))]
    return make_kind(SKINS, recipe, os.path.join(to, "skins"), os.path.join(os.path.dirname(HERE), "skin-colors.txt"), game, runner, to)


def make_clothes(game, runner, to):
    """The worn clothes of the Gruesome look. On their own, so that nothing that goes wrong here costs the skins."""
    report = os.path.join(os.path.dirname(HERE), "worn-clothes.txt")
    return make_kind(CLOTHES, lambda tools: [digest(os.path.join(tools, f)) for f in ("clothes.py", "worn.py", "rot.py")],
                     os.path.join(to, "clothes"), report, game, runner, to)


def make_player(game, runner, to):
    """Dead skin with Lucia's and Jason's own heads. On its own too: another version of the game may have other heads."""
    report = os.path.join(os.path.dirname(HERE), "player-skins.txt")
    return make_kind(PLAYER, lambda tools: [digest(os.path.join(tools, f)) for f in ("own.py", "rot.py", "mouth.py", "lips.py", "skins.py")],
                     os.path.join(to, "player"), report, game, runner, to)


def skins_worker(what, folder, report):
    sys.path.insert(0, os.path.join(APP, "tools", "characters"))
    if what == "skins":
        import skins
        skins.make_all(folder, report)
    elif what == "player":
        import own
        if not own.make_all(folder, report):  # each has its reason in the report
            print("neither could be made, see player-skins.txt", file=sys.stderr)
            return 1
    else:
        import clothes
        with open(report, "w", encoding="utf-8"):
            pass  # clothes.py adds to it
        clothes.make_all(folder, report)
    return 0


def worker(glb, name, out):
    sys.path.insert(0, os.path.join(APP, "tools", "characters"))
    import make
    os.makedirs(make.install.WORK, exist_ok=True)
    try:
        make.make(glb, name, out)
    except make.Stop as e:
        print(json.dumps({"error": str(e)}))
        return 1
    return 0


def memory_gb():
    class Status(ctypes.Structure):
        _fields_ = [("length", ctypes.c_uint32), ("load", ctypes.c_uint32)] + [(n, ctypes.c_uint64) for n in
                    ("total", "free", "total_page", "free_page", "total_virtual", "free_virtual", "extended")]
    s = Status(length=ctypes.sizeof(Status))
    return s.free / 2 ** 30 if ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(s)) else 4


def make_all(slugs, game, runner, to):
    """The .character files of SLUGS in TO. Those made before from the same model and game are used again."""
    os.makedirs(to, exist_ok=True)
    stamps = read_json(os.path.join(to, "made.json"))
    exe = os.stat(os.path.join(game, GAME_EXE))
    want = {s: [RECIPE, digest(os.path.join(MODELS, s + ".glb")), exe.st_size, exe.st_mtime_ns] for s in slugs}
    todo = [s for s in slugs if stamps.get(s) != want[s] or not os.path.isfile(os.path.join(to, title(s) + ".character"))]
    if todo:
        unpack_names()
        at_once = max(1, min(4, (os.cpu_count() or 2) // 2, int(memory_gb() // 2)))
        print(f"\nMaking {count(len(todo))}, {at_once} at a time. This can take several minutes.\n", flush=True)
    failed = {}
    if not todo:
        return failed
    # 20 seconds each is what it took on the first computer, with four at a time
    with Bar("Characters", len(todo), 20, at_once, os.path.join(HOME, "work")) as bar, concurrent.futures.ThreadPoolExecutor(at_once) as pool:
        jobs = {pool.submit(make_one, s, game, runner, os.path.join(to, title(s) + ".character")): s for s in todo}
        for job in concurrent.futures.as_completed(jobs):
            slug, why = jobs[job], job.result()
            if why:
                failed[slug] = why
            else:
                stamps[slug] = want[slug]
                write_json(os.path.join(to, "made.json"), stamps)
            bar.done(title(slug) + (": " + why if why else ""))
    return failed


# ---------- putting in and taking out ----------

def count(n):
    return "1 character" if n == 1 else f"{n} characters"


def put(src, dst):
    """A copy of SRC at DST, swapped in when it is whole. True when DST wasn't there before."""
    new = not os.path.exists(dst)
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    shutil.copyfile(src, dst + ".new")
    os.replace(dst + ".new", dst)
    return new


def is_ours(path):
    """Whether the file at PATH, still there when the notes are gone or the runner's folder has another name, is from this setup:
    a character of ours by its name, a loader file by what is in it."""
    if not os.path.exists(path):
        return False
    if path.endswith(OURS):
        return True
    with open(path, "rb") as f:
        what = f.read()
    if "Grand Theft Oxygen, build".encode("utf-16-le") in what:
        return True
    with open(os.path.join(HERE, "our-loaders.txt"), encoding="utf-8") as f:
        return hashlib.sha256(what).hexdigest() in {line.split()[0] for line in f if line.strip() and line[0] != "#"}


def load(mods, game):
    """Has the loader merge the characters now, so that a problem shows here and not when the game starts."""
    exe = os.path.join(mods, "Custom Characters", "loader", "CustomCharacters.exe")
    subprocess.run([exe, "load", "--mods", mods, "--game", game], capture_output=True, creationflags=QUIET)
    try:
        with open(os.path.join(mods, "Custom Characters", "loader", "list.txt"), encoding="utf-8") as f:
            lines = [line.rstrip("\n").split("\t") for line in f if line.strip()]
    except OSError:
        return set(), ["the loader didn't run"]
    return {x[3] for x in lines if x[0] != "!" and len(x) > 3}, [": ".join(p for p in x[1:] if p) for x in lines if x[0] == "!"]


def add(a):
    runner = find_runner(a.runner, only_ours=a.no_skin)
    game = find_game(a.game, runner)
    print(f"Game:   {game}\nRunner: {runner}")
    slugs = sorted(f[:-4] for f in os.listdir(MODELS) if f.endswith(".glb"))
    if a.only:
        names = {n.strip().lower() for n in a.only.split(",")}
        slugs = [s for s in slugs if title(s).lower() in names]
        if not slugs:
            raise Stop("There is no character with that name.")
    if a.test:
        failed = make_all(slugs, game, runner, os.path.abspath(a.test))
        if not a.no_skin:
            skins, no_skins = make_skins(game, runner, os.path.abspath(a.test))
            print(f"\nColoured skin: {no_skins or len(skins)}")
            if not a.no_clothes:
                clothes, no_clothes = make_clothes(game, runner, os.path.abspath(a.test))
                print(f"Worn clothes: {no_clothes or len(clothes)}")
            if not a.no_player:
                player, no_player = make_player(game, runner, os.path.abspath(a.test))
                print(f"Dead skin for Lucia and Jason: {no_player or len(player)}")
        print(f"\n{len(slugs) - len(failed)} of {len(slugs)} characters were made in {os.path.abspath(a.test)}. Nothing else was changed.")
        return 1 if failed else 0
    if running():
        raise Stop("Close the game first, then run this again.")
    if shutil.disk_usage(runner).free < 3 * 2 ** 30:
        raise Stop("There is less than 3 GB free on the runner's drive.")
    mods = mods_of(runner)
    os.makedirs(mods, exist_ok=True)
    ours = note_for(runner).get("files", [])
    failed = make_all(slugs, game, runner, MADE)
    good = [s for s in slugs if s not in failed]
    skins, no_skins = make_skins(game, runner, MADE) if good and not a.no_skin else ([], None)
    clothes, no_clothes = make_clothes(game, runner, MADE) if good and not (a.no_skin or a.no_clothes) else ([], None)
    player, no_player = make_player(game, runner, MADE) if good and not (a.no_skin or a.no_player) else ([], None)
    if not good:
        raise Stop(f"No character could be made, so nothing was changed. The details are in {os.path.join(HOME, 'error.txt')}")
    if running():
        raise Stop("The game was opened in the meantime. Close it and run this again; the finished characters are kept.")
    files = [(os.path.join(MADE, title(s) + ".character"), os.path.join("Custom Characters", title(s) + ".character")) for s in good]
    files += [(f, os.path.join("Custom Characters", os.path.basename(f))) for f in skins + clothes + player]
    if skins and not a.no_test:  # VISE reads scripts beside the runner's program, which for LarpCity isn't where the mods folder has to be
        test = os.path.join(runner, "scripts", SKIN_TEST)
        files.append((os.path.join(HERE, "skin_test", SKIN_TEST), os.path.relpath(test, mods)))
    for rel in [r for r in ours if r.endswith((".skin", ".luau")) and r not in [f[1] for f in files]]:
        if os.path.exists(os.path.join(mods, rel)):
            os.remove(os.path.join(mods, rel))
        ours.remove(rel)
    built = os.path.join(APP, "tools", "characters", "loader", "target", "release", "CustomCharacters.exe")
    files += [(built, os.path.join("Custom Characters", "loader", "CustomCharacters.exe")),
              (os.path.join(APP, "build", "Release", "CustomCharacters.dll"), "CustomCharacters.dll")]
    for src, rel in files:
        before = is_ours(os.path.join(mods, rel))
        if (put(src, os.path.join(mods, rel)) or before) and rel not in ours:
            ours.append(rel)
    # one that is there already may be another mod's: it stays, unless it is an old one that this game can't use
    sys.path.insert(0, os.path.join(APP, "tools", "zdd"))
    import install
    loader = os.path.join(mods, "vicerpf_mods.dll")
    if (not os.path.exists(loader) or is_ours(loader)) and "vicerpf_mods.dll" not in ours:
        ours.append("vicerpf_mods.dll")
    install.place_mod_loader(mods)
    with open(os.path.join(mods, "Custom Characters", "loader", "game.txt"), "w", encoding="utf-8") as f:
        f.write(game + "\n")
    write_note(runner, {"game": game, "mods": mods, "files": ours})
    loaded, problems = load(mods, game)
    missing = [title(s) for s in good if title(s) + ".character" not in loaded]
    print()
    for p in problems:
        print("  " + p)
    if missing:
        raise Stop("These were made, but the loader left them out: " + ", ".join(missing) +
                   f".\nThe details are in {os.path.join(mods, 'Custom Characters', 'loader', 'log.txt')}")
    print(f"Done: {count(len(good))} added to {mods}.\nStart the game as usual.")
    torn = [p for p in problems if p.startswith(("worn ", "the worn clothes"))]
    faces = [p for p in problems if p.startswith("the player's skin") or p.split(".skin")[0].endswith((" lucia", " jason"))]
    refused = [p for p in problems if p not in torn + faces and (".skin" in p or "skin colours" in p)]
    if skins and not refused:
        print("The coloured skin is in too." + ("" if a.no_test else " In the game, Delete shows a coloured person and the backslash key (\\) colours someone nearby."))
        if not any(os.path.basename(f).startswith("rot ") for f in skins):
            print("The rotten skin for the Gruesome look could not be made. The reason is at the end of skin-colors.txt.")
    elif no_skins or refused:
        print(f"The coloured skin could not be added: {no_skins or refused[0]}\nThe characters are not affected.")
    elif a.no_skin:
        print("The coloured skin and its test are out.")
    if no_clothes or torn:
        print(f"The worn clothes for the Gruesome look could not be added: {no_clothes or torn[0]}\nEverything else is not affected. Details: worn-clothes.txt.")
    elif clothes:
        print("The worn clothes for the Gruesome look are in.")
    if no_player or faces:
        print(f"The dead skin for Lucia and Jason could not be added: {no_player or faces[0]}\nEverything else is not affected. Details: player-skins.txt.")
    elif player:
        who = [n for n in ("Lucia", "Jason") if any(f.endswith(f" {n.lower()}.skin") for f in player)]
        print(f"The dead skin for {' and '.join(who)} is in." + ("" if len(who) == 2 else " The other one could not be made, player-skins.txt says why."))
    if any(os.path.isfile(os.path.join(runner, r)) for r in ("larp.exe", "larpcity.exe")):
        print("If the characters are missing, close the game normally and start it again: after a crash LarpCity starts once\nin Safe Mode, without mods.")
    if failed:
        print(f"{len(failed)} could not be made. The details are in {os.path.join(HOME, 'error.txt')}")
    return 1 if failed else 0


def remove(a):
    runner = find_runner(a.runner, only_ours=True)
    print(f"Runner: {runner}")
    note = note_for(runner)
    if not note.get("files"):
        raise Stop("This hasn't added any characters there, so there is nothing to take out.")
    if running():
        raise Stop("Close the game first, then run this again.")
    mods = mods_of(runner)
    folder = os.path.join(mods, "Custom Characters")
    for rel in [r for r in note["files"] if r.endswith(OURS)]:
        if os.path.exists(os.path.join(mods, rel)):
            os.remove(os.path.join(mods, rel))
    if os.path.isfile(os.path.join(folder, "loader", "CustomCharacters.exe")):
        load(mods, note["game"])  # takes our characters out of the merged files, and puts another mod's files back
    others = os.path.isdir(folder) and any(f.lower().endswith(".character") for f in os.listdir(folder))
    changed = os.path.isdir(os.path.join(mods, "rpf")) and any(fs for _, _, fs in os.walk(os.path.join(mods, "rpf")))
    for rel in [r for r in note["files"] if not r.endswith(OURS)]:
        # other characters still need the loader, and other changed archives need vicerpf_mods.dll
        if not (others or (changed and rel == "vicerpf_mods.dll")) and os.path.exists(os.path.join(mods, rel)):
            os.remove(os.path.join(mods, rel))
    write_note(runner, None)
    print("Our characters are out of the game." + (" The loader stays, because you have other characters." if others else ""))
    return 0


def main():
    if sys.argv[1:2] == ["worker"]:
        return worker(*sys.argv[2:5])
    if sys.argv[1:2] in (["skins"], ["clothes"], ["player"]):
        return skins_worker(*sys.argv[1:4])
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("what", choices=("add", "remove"))
    for option in ("--game", "--runner", "--only", "--test"):
        ap.add_argument(option)
    ap.add_argument("--no-skin", action="store_true")
    ap.add_argument("--no-clothes", action="store_true")
    ap.add_argument("--no-player", action="store_true")
    ap.add_argument("--no-test", action="store_true")
    a = ap.parse_args()
    try:
        return add(a) if a.what == "add" else remove(a)
    except Stop as e:
        print(f"\n{e}")
    except PermissionError as e:
        print(f"\nWindows didn't allow a change to {e.filename}. Is the game or its launcher still open?")
    except KeyboardInterrupt:
        print("\nStopped. The finished characters are kept for the next time.")
    return 1


if __name__ == "__main__":
    sys.exit(main())
