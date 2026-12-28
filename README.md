![Grand Theft Oxygen](docs/images/banner.png)

# Grand Theft Oxygen

A zombie outbreak mod for VODKA, Vodka Continued, Tequila or LarpCity, where the air is the cure. Made by The GTO Team.

A bad batch of Vice Breeze canned air turned people into zombies. Every breath is killing them, but the ones
that last long enough evolve. Eleven modes, seven evolved zombies and one very suspicious brand of canned air.

**[Download alpha 1.5](https://github.com/gtomod/gtomod/archive/refs/heads/download.zip)** · [Release notes](RELEASE-NOTES.md) · [Patch notes](PATCH-NOTES.md) · [Bugs and ideas](https://github.com/gtomod/gtomod/issues) · [Discord](https://discord.gg/hfgmspRxZB) · [TikTok](https://www.tiktok.com/@gtomod) · [Terms](LICENSE)

![Our seven evolved zombies: Overtime Otis, Vacuum Viv, Gator Gus, Taxi Terry, Barbecue Barry, Whistle Wendy and Snorkel Sid](docs/images/zombies.png)

[![Patient Zero, a purple brute with an exposed pink brain. Watch the teaser](docs/images/teaser.png)](https://gtomod.github.io/teaser.mp4)

*These are renders of our own characters, and the teaser is animated with them. It isn't gameplay.*

**This is an alpha.** Outbreak and Rounds have been played the most. The other modes have mostly had one or two short test
runs in the real game. Expect bugs, and make a manual save before you play.

## New in alpha 1.5

- **Tequila.** The installer finds it now, next to VODKA, Vodka Continued and LarpCity
- **Better shotgun holes.** Guts come out below them, too, and up to 20 stay red inside. You can set both
- **Deep wounds on LarpCity.** They did nothing there before. Now they work with an NVIDIA card; with an AMD card we do not know yet
- **Heads keep their hair still** when they lie on the ground
- **A newer VISE.** Version 1.1.0 comes along. If yours is new enough, it stays
- **Fixes** for gray wounds on Tequila, the GTO app on the phone, also with a controller, and the settings menu
- **Better logs.** They show how fast the game runs over time, so your bug reports tell us more

## New in alpha 1.4: Sound Enhanced

- **Dozens of new zombie sounds.** Growls, bites, coughs, wheezes and screams, with different voices for men and women
- **You hear where they are.** Sounds come from the zombie, and get quieter and duller with distance
- **A horde in the distance** when several zombies are around
- **Your choice.** Pick the new sounds, khaosm0nst3r's or a mix

## New in alpha 1.3

- **Rated by the GTO.** Five levels of gore in one go, from Rated Cute to Rated WTF
- **A shotgun hole right through the chest.** The zombie stops, looks down at it and falls. Off until you switch it on
- **Blades, blasts and fast cars** take limbs off, if you have switched that on. A machete or a big knife takes the head, as often as you like, and what comes off can stay on the ground
- **Dangerous nights.** After dark, zombies are faster, see further, and more of them run
- **Gunshots draw them.** Shoot, and whoever hears it comes for you. Blades, bats and silencers stay quiet
- **Vice Breeze fog.** A light fog or thick smoke rolls in now and then, and its bad air keeps zombies alive. Subtle, heavy, both or off
- **Vodka Continued.** The installer finds it now, so there is one download for everybody

Dangerous nights and the gunshots were khaosm0nst3r's ideas, and the fog was EliParker's. Everything else is in the [release notes](RELEASE-NOTES.md).

## Install

You need to use VODKA, Vodka Continued, Tequila or LarpCity. [VISE](https://github.com/letilav0/VISE) by letilav0, which runs the mod, comes with the
download. If you already have version 0.9.5 or newer, yours stays. Tequila needs 1.1.0, so an older one is updated there. Keep about 4 GB free.

1. [Download the zip](https://github.com/gtomod/gtomod/archive/refs/heads/download.zip) (about 290 MB). Right-click it, choose **Extract All**, and open the new folder.
2. Close the game.
3. Double-click **Install or update**. It finds your game folder, counts down from 8 and starts. If it can't be sure which
   folder to use, it asks.
4. The mod is in within seconds. Our characters and the skins are then made on your own PC, from your own copy of the game. The
   first time that takes about ten minutes, longer on a slow PC. A bar shows how far it is.
5. Load your story save, find a crowd and press **HOME**. **HOME** again ends the outbreak. **END** opens the settings.

**Switch version** takes you back to a version you had before. **Remove** takes out everything, only the characters, or only the
skins. "Everything" also offers to take out VISE, but only if it came with this mod and no other mod needs it. After a game
update, run **Install or update** once more.

<details>
<summary><b>What it puts on your PC, and what to do if your antivirus complains</b></summary>

**What it changes:** it never changes the game's own files. To load the characters, it adds two small loader files to your `mods`
folder. One of them turns off the game's check that its archives are unchanged. To play without them, press a key during the
countdown and type M for only the mod. Evolved zombies then wear costumes made of things that are already in the game.

**Please don't share** the finished `.character`, `.skin`, `.zdr` and `.ztyp` files from your `mods` folder. They contain parts of the game. 

**If Windows or your antivirus stops a file:** the programs that make the characters aren't signed. The mod works without them, so
you don't have to switch any protection off.

**The four small program files:** they are in the mod's `plugins` folder. `gto-profile.asi` stops the game from counting zombies in
the Criminal Profile of Jason and Lucia. You can switch it off with **Profile stays as it is** in the police settings. `gto-limbs.asi`
lets arms and legs come off zombies you shoot, and does nothing until you switch that on. `gto-phone.asi` makes room on the phone's
screen while our app is open, and puts your icons and wallpaper back afterwards. `gto-bodies.asi` lets a limb that came off lie on
the ground and wounds go into the body, and does nothing until you switch one of those on. It keeps one digit in a small file,
`%LOCALAPPDATA%\GrandTheftOxygen\depth.txt`. The others open no files, and none of them uses the internet. They aren't signed, so a virus scanner may question them. You can close the game and delete any of them. The rest of
the mod works without them.

**About VISE:** if yours is missing or too old, its own installer puts version 1.1.0 in. It is the official release, unchanged. Our installer also switches off Live hover previews in the VISE Menu, once, because looking through the weapons with it slows the game down until a restart. You can switch it on again. It
brings a trainer of its own, the VISE Menu, which opens with **Insert**.


</details>

## What you can play

| Mode | What you do |
|---|---|
| **Outbreak** | A few people turn and it spreads through the crowd. Stop it before the city is lost |
| **Rounds** | Waves from all sides, each one tougher. Kills earn points for Bob the Dealer's shop and the Vice Breeze machine. Clear round 10 to win |
| **Play as the zombie** | You are the one running out of air. Bite people to keep going, evolve, and own 75% of a district |
| **Swarm** | They rush you and never stop. Last as long as you can |
| **Free Roam** | The air doesn't kill these. Win Leonida back place by place, or switch winning and losing off and watch the whole city fall. The other Vice City works like this, too |
| **Scavenger hunt** | Follow five clues to Patient Zero |
| **Last Breath** | The whole city has bad air. Run between pockets of fresh air |
| **Escort** | Help Dr. Gale Force make a cure, then choose how to use it |
| **Clean-Up Crew** | Blow outbreaks away with a giant fan on a van |
| **Safehouse** | Board up a store and hold it for three nights |
| **Last Bus Out** | Pick up survivors. One of them may be infected |

There is also a cartoony, a down-to-earth and a gruesome look, six zombie colors that each behave differently, five difficulty presets,
sixteen twists, a daily challenge, unlocks and photo mode. You can change or switch off almost everything.

**[See the full feature list](FEATURES.md)**, with what each part does and what has been seen working in the real game.

## Keys

| Key | What it does |
|---|---|
| **HOME** | Starts and ends the mode you picked |
| **END** | Opens and closes the settings |
| **E** / **T** | Bite, and use your power, when you are the zombie |
| **Z** | Puts up boards in Safehouse, opens the passenger list in Last Bus Out, uses what you keep in Rounds, takes you to the other Vice City at a home |
| **PAGE DOWN** | Photo mode, when you hold it for a moment |

You can change all of them under Options, Keys. On a controller, hold LB and press D-pad down for the settings, and mash Circle (B on Xbox) to shove a zombie off.

## Known problems

- The first install takes about ten minutes, because the characters and skins are made on your PC.
- After a game update, the characters stop working until you run **Install or update** again.
- An update of VODKA, Vodka Continued, Tequila or LarpCity can empty the `scripts` folder next to its .exe. Your settings and best scores are in
  it, so copy that folder to a safe place first.
- If you can't move after a grab, open VISE's own menu with **Insert** and choose Self, Animation Player, **Stop Animation**.
- The torn bellies need our characters. If you installed only the mod, they stay off.
- The game can get slower the longer it runs, over an hour or more. We saw it on VODKA with several mods at once, also with our scripts taken out, and don't know the cause yet. Starting the game again cures it.
- With VISE's own setting Live hover previews on, the game gets slower once you have looked through its list of weapons, until you restart it. The installer switches it off once. Switch it on again if you like it.
- The experimental version of Tequila (tequila-native.exe) isn't supported. Play the normal one.
- Difficulty numbers are early guesses. Tell us what is too easy or too hard.
- The mouse in our settings hasn't been checked on LarpCity yet.

There are more in the [release notes](RELEASE-NOTES.md). If the newest version gives you trouble, **Switch version** takes you back to the one you had, and older
downloads stay under [Releases](https://github.com/gtomod/gtomod/releases).

## Patch notes

Read every build so far [with pictures](https://gtomod.github.io) or [as plain text](PATCH-NOTES.md), newest first.

## Chat and help

Join us on [Discord](https://discord.gg/hfgmspRxZB) for questions, help and chat. Please report bugs here on GitHub, so that none get lost.

## Report a bug

1. Close the game. If you can, collect the logs before you start it again.
2. In the folder you installed the mod from, double-click **Collect the logs**. It puts a file called `GTO-logs-` with the
   date on your desktop.
3. Open a [new issue](https://github.com/gtomod/gtomod/issues/new/choose) and choose **Bug report**. Fill in the form and add the logs zip.

You need a free GitHub account. If someone already reported your bug, add a comment there with your logs.

**Everyone can see issues and the files in them.** The logs zip leaves out your Windows user name and computer name. It does
include your Windows version, processor, graphics card and memory, your game folder and our settings, and the names of your
other mods and some of their files. Look inside before you post it. Please don't post `vise.log` straight from the game
folder, because it can contain your Windows user name.

## Suggest an idea

Open a [new issue](https://github.com/gtomod/gtomod/issues/new/choose) and choose **Idea**. New zombies, modes and twists are all welcome.

## Please don't post

- Game files, or links to them
- Screenshots or clips of the game
- Questions about where to get the game or how to run it on a PC

We remove those posts.

## What you may do with it

Play it, stream it and make videos of it, for free. You can make add-ons and share them. Please don't upload the mod again,
sell it or present it as your own: share the link to this page instead. The full text is in our [terms](LICENSE).

This page is the only official download.

The mod's scripts are in [grand_theft_oxygen](grand_theft_oxygen) for anyone who wants to read them, under the same [terms](LICENSE). To play,
use the download button at the top: the scripts alone aren't the whole mod.

## Credits

Built on VISE by letilav0, which is included under its MIT licence. Made by The GTO Team. See [CREDITS.md](CREDITS.md).

A free, unofficial fan project for offline story mode.
