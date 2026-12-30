# Source of the four plugins

[Back to the front page](../README.md)

The mod comes with four small program files, in its `plugins` folder. This is all of their source, in C. Each file says at its top what it does, what it changes and what it leaves alone. All of them compare the game's code with what they expect first. If something doesn't fit, for example after a game update, they do nothing.

| Plugin | Source | What it does |
| --- | --- | --- |
| `gto-phone.asi` | `gto-phone.c` | Makes room on the phone's screen while our app is open, and puts your icons and wallpaper back afterwards |
| `gto-profile.asi` | `gto-profile.c` | Stops the game from counting our zombies in the Criminal Profile of Jason and Lucia |
| `gto-limbs.asi` | `gto-limbs.c` | Asks the game to take an arm, a leg or the head off a zombie |
| `gto-bodies.asi` | `gto-bodies.c`, with `gto-pieces.c`, `gto-arms.c`, `gto-leans.c`, `gto-cuts.c`, `gto-depth.c`, `gto-hair.c` | Limbs that lie on the ground, wounds that go into the body, and how zombies hold themselves |

None of them changes a file of the game or uses the internet. Only `gto-bodies.asi` writes a file: one digit in `%LOCALAPPDATA%\GrandTheftOxygen\depth.txt`, so that wounds with depth stay off if the game didn't start with them on.

## Build them yourself

You need `clang`, `lld-link` and `llvm-dlltool`, version 18, on Linux:

```
bash build.sh out
```

That makes the four files in the download, byte for byte. The script prints their SHA256 at the end:

```
174ef33de3f6ee714ae71921c236c1268aec8dcb2bbc2dd63d948c29972bd044  gto-bodies.asi
78406eec14be99f2e84ff3ce480d9b9fb301c34723f5963919375fa8911aa012  gto-limbs.asi
a681f01465f2725fd1cff2277e60f20db686b54b1e7c547e23a414dd5ac1db7d  gto-phone.asi
728e98ddec205dbfffcb4850e607ad6d68fca025844cfc24372f2ad138daec9b  gto-profile.asi
```

`depth_programs.h` holds the instructions for the graphics card that let a body give way at a wound. The four `make_*.py` files are the steps that added our parts to them. You don't need those to build.

## Credits

The plugins are ours, under the same [terms](../LICENSE) as the mod, and build on work by others, all under the MIT licence:

- `vise.h` is from VISE by letilav0 ([licence](vise.h.LICENSE.txt)). How a script's handle leads to a person, and how the phone's home screen works, is from VISE too.
- Taking off limbs, drawing only a limb, and the wounds with depth, with the first version of `depth_programs.h` and of the code in `depth_container.h`, are from Enhanced Gore by HowardTW, based on Kerosene ([licence](../licenses/Enhanced-Gore.txt)).
- The spot that `gto-profile.c` uses was found by the authors of Fair Profile ([licence](../licenses/Fair-Profile.txt)).
- How the game moves hair and loose clothes, in `gto-hair.c`, was found with the help of vise-skate by xdyujx and the notes of VISE.
