<div align="center">

<img src="docs/images/hero.png" alt="Grand Theft Oxygen. A zombie's hand holds a can with the letters GTO and a palm tree">

# Grand Theft Oxygen

**A zombie outbreak for GTA VI, where the air is the cure.**<br>
Bad canned air turned people into zombies. Every breath is killing them, but the ones that last long enough evolve.

<a href="#play-it-together"><img src="docs/images/badges/coop.svg" alt="Co-op is live in v1.8. Up to 4 players, in every mode"></a>

**Fight the same zombies in the same city, straight from PC to PC.** When you go down, a friend gets you back up.<br>
**[How to play together](#play-it-together)**

<a href="https://github.com/gtomod/gtomod/archive/refs/heads/download.zip"><img src="docs/images/badges/button.svg" alt="Download v1.8.2"></a>

<img src="docs/images/badges/game.svg" alt="GTA VI 1.0.2.1"> <a href="https://github.com/letilav0/VISE"><img src="docs/images/badges/vise.svg" alt="VISE 1.2.5 included"></a> <a href="LICENSE"><img src="docs/images/badges/terms.svg" alt="Free, see terms"></a><br>
<img src="docs/images/badges/vc.svg" alt="Vodka Continued 1.1.5"> <img src="docs/images/badges/tequila.svg" alt="Tequila 1.1.0"> <img src="docs/images/badges/vodka.svg" alt="VODKA supported"> <img src="docs/images/badges/larpcity.svg" alt="LarpCity supported"> <img src="docs/images/badges/lmb.svg" alt="LMB supported">

[Install](#install) · [Co-op](#play-it-together) · [Modes](#twelve-ways-to-play) · [Patch notes](https://gtomod.github.io) · [Report a bug](https://github.com/gtomod/gtomod/issues/new/choose) · [Discord](https://discord.gg/hfgmspRxZB) · [TikTok](https://www.tiktok.com/@gtomod)

</div>

![The gruesome gang: Overtime Otis, Vacuum Viv, Gator Gus, Taxi Terry, Barbecue Barry, Whistle Wendy, Snorkel Sid and Patient Zero, rotten and bloody](docs/images/gruesome-gang.png)

<div align="center">

**Co-op for up to 4** · **12 modes** · **3 quests with 16 missions** · **7 evolved zombies** · **1 very suspicious brand of canned air**

</div>

> [!NOTE]
> **Co-op is new and at an early stage.** We have played it with three people so far, and with pretend players as four. Outbreak and Rounds have been played the most, and some other modes have had only a few short test runs. Expect bugs, and make a manual save before you play.

## Install

**On 1.7 or newer?** Take the small Update from the [newest release](https://github.com/gtomod/gtomod/releases/latest): 48 MB, and done in seconds. Everyone else takes the full download here.

1. **[Download the zip](https://github.com/gtomod/gtomod/archive/refs/heads/download.zip)** (about 390 MB). Right-click it, choose **Extract All**, and open the new folder.
2. **Close the game**, then double-click **Install or update**. It finds your game folder by itself.
3. **Wait about ten minutes** the first time. Our characters and skins are made on your own PC, and a bar shows how far it is.
4. **Load your story save, find a crowd and press <kbd>HOME</kbd>.** Press it again to stop. <kbd>END</kbd> opens the settings.

You need VODKA, Vodka Continued, Tequila, LarpCity or LMB, and about 4 GB of free space. [VISE](https://github.com/letilav0/VISE), which runs the mod, comes with the download.

<details>
<summary><b>Updating, going back, removing, and which VISE you get</b></summary>

**After a game update,** run **Install or update** once more.

**Switch version** takes you back to a version you had before. **Remove** takes out everything, only the characters, or only the
skins. "Everything" also offers to take out VISE, but only if it came with this mod and no other mod needs it.

**VISE:** version 1.2.5 comes along. An older one is updated, because everybody who plays together should have the same one. The one you had is kept in the folder `gto-versions`. A newer one stays.

**If the installer can't be sure** which folder to use, it asks. Otherwise it counts down from 8 and starts.

</details>

<details>
<summary><b>What it puts on your PC, what uses the internet, and what to do if your antivirus complains</b></summary>

**What it changes:** it never changes the game's own files. To load the characters, it adds two small loader files to your `mods`
folder. One of them turns off the game's check that its archives are unchanged. To play without them, press a key during the
countdown and type M for only the mod. Evolved zombies then wear costumes made of things that are already in the game.

**Please don't share** the finished `.character`, `.skin`, `.zdr` and `.ztyp` files from your `mods` folder. They contain parts of the game. 

**If Windows or your antivirus stops a file:** the programs that make the characters aren't signed. The mod works without them, so
you don't have to switch any protection off.

**The five small program files:** the first four are in the mod's `plugins` folder. `gto-profile.asi` stops the game from counting zombies in
the Criminal Profile of Jason and Lucia. You can switch it off with **Profile stays as it is** in the police settings. `gto-limbs.asi`
lets arms and legs come off zombies you shoot, and does nothing until you switch that on. `gto-phone.asi` makes room on the phone's
screen while our app is open, and puts your icons and wallpaper back afterwards. `gto-bodies.asi` lets a limb that came off lie on
the ground and wounds go into the body, and does nothing until you switch one of those on. It keeps one digit in a small file,
`%LOCALAPPDATA%\GrandTheftOxygen\depth.txt`. On Tequila's Native it also reads the game's `shaders.rpf` and makes 21 changed shaders from it, in `mods\compat\gto-bodies`, where Tequila looks for them. They contain parts of the game, so please don't share them either. The others open no files, and none of these four uses the internet. The fifth, `gto-coop.asi`, is in the co-op mod, `packages\gtomod_multi`. It talks to the PCs of the people you play with and to your router. It also asks GitHub which version is the newest, two public services for your address when you host over the internet, and our own small meeting server when you pick the 7 digits. Each of these has an off switch under Play, Co-op. Their source is in [native](native), and you can build the very same files from it. They aren't signed, so a virus scanner may question them. You can close the game and delete any of them. The rest of
the mod works without them.

**About VISE:** if yours is missing or too old, its own installer puts version 1.2.5 in. It is the official release, unchanged. Our installer also switches off Live hover previews in the VISE Menu, once, because looking through the weapons with it slows the game down until a restart. You can switch it on again. It
brings a trainer of its own, the VISE Menu, which opens with **Insert**.

</details>

## Play it together

Up to four of you in the same city, each on your own PC. It has nothing to do with GTA Online. Everybody needs the same version.

**You host:** press <kbd>END</kbd>, open **Play**, then **Co-op**, and pick **Host: Internet**, or **Host: LAN** in one home. The invite code is copied. Send it in a private message, and let your friend in with <kbd>PAGE UP</kbd>. Then start any mode.

**You join:** copy the code, open the same page, and pick **Join with the code you copied**.

**It doesn't work?** The code needs UDP port 27420 to reach the host. Without it, pick **Host: Cloudflare, 7 digits**, and your friend types those. That works with most routers, not with all.

> [!IMPORTANT]
> The invite code holds the host's internet address. Play with people you trust, and never post a code in public.

Want none of it? Take out the folder `packages\gtomod_multi`, and the rest works as always. [More about co-op](RELEASE-NOTES.md)

## Twelve ways to play

| Mode | What you do |
|---|---|
| **Outbreak** | A few people turn and it spreads through the crowd. Stop it before the city is lost |
| **Holdout** | Claim a store, board it up, and bring home supplies and people. Hold it at night, and keep it |
| **Rounds** | Waves from all sides, each one tougher. Kills earn points for Bob the Dealer's shop and the Vice Breeze machine. Clear round 10 to win |
| **Play as the zombie** | You are the one running out of air. Bite people to keep going, evolve, and own 75% of a district |
| **Swarm** | They rush you and never stop. Last as long as you can |
| **Take Back Leonida** | The air doesn't kill these. Win Leonida back place by place, or switch winning and losing off and watch the whole city fall. The other Vice City works like this, too |
| **Scavenger hunt** | Follow five clues to Patient Zero |
| **Last Breath** | The whole city has bad air. Run between pockets of fresh air |
| **Escort** | Help Dr. Gale Force make a cure, then choose how to use it |
| **Clean-Up Crew** | Blow outbreaks away with a giant fan on a van |
| **Safehouse** | Board up a store and hold it for three nights |
| **Last Bus Out** | Pick up survivors. One of them may be infected |

<details>
<summary><b>The three quests</b></summary>

**The quests:** in The Bad Can you wake up in a Vice City where you are supposed to be dead. In The Loop the same day starts again until
somebody stops the outbreak. In The Other Side you are the infected one. A page asks after loading whether you want the story or a quest;
**Ask where to go after loading**, under Extras, Detour, switches it off. Save by hand before you start one.

</details>

**Make it yours.** Cartoony, down-to-earth or gruesome. Six zombie colors, five difficulty presets, sixteen twists, a daily challenge and photo mode. You can change or switch off almost everything. **[Full feature list](FEATURES.md)**

## Who you'll meet

![Our seven evolved zombies: Overtime Otis, Vacuum Viv, Gator Gus, Taxi Terry, Barbecue Barry, Whistle Wendy and Snorkel Sid](docs/images/zombies.png)

They come in two looks: cute on **Rated Cute** and **Rated Ouch**, and gruesome, as at the top of this page, from **Rated Yikes** up.

![The five rare zombies: Hazmat by LxNazarov, Torn-up by AspectStudios, Gorethax by Atahan3D, Bloodthirsty by ItsKrish7 and Burnt by CatBYTE Studio (K3NMA)](docs/images/rare-zombies.png)

*Renders of the models in the mod, not gameplay. They are by five artists on Sketchfab, licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) and changed by us: [links and credits](CREDITS.md).*

[![Patient Zero, a purple brute with an exposed pink brain. Watch the teaser](docs/images/teaser.png)](https://gtomod.github.io/teaser.mp4)

*All pictures here are renders of the characters in the mod, and the teaser is animated with them. It isn't gameplay.*

## New in v1.8.2

- **White or checkered zombies on Tequila's Native.** Our own characters and the sick skin have their colors there now
- **Wound holes and guts on Tequila's Native.** They work there now, too. **Start the game one extra time:** the first start gets them ready, and they show from the next one on. **Room in the body**, under Looks, **Torn bellies and chest holes**, says when it's ready
- **Long spikes out of zombies with a shotgun hole.** They came when **Hole: see through it up to** was set above 4.5 m. The setting stops there now
- **Everybody in a co-op game needs v1.8.2.** It doesn't connect with older versions, so update together.

## New in v1.8.1

- **Joining a co-op game should be more stable.** The paint and parts of vehicles are off for whoever joins. The host keeps them. [How to switch them back on](RELEASE-NOTES.md)
- **Everybody in a co-op game needs v1.8.1.** It doesn't connect with v1.8, so update together

## New in v1.8

- **Co-op for up to 4 players.** Every mode together, straight from PC to PC, with the same zombies, people and cars near the host. Everybody has a part of their own in each mode. [How to start](#play-it-together)
- **Going down.** What would kill you puts you on the ground, and a friend gets you up. Nobody came in time? You turn, and hunt your own team
- **Walk around inside your RV.** At the camp, go to its door and press the key it shows. Take the wheel, open the stash, rest, or sleep until they come. Zombies can't grab you in there. Friends can go in too
- **Furniture for your base.** At the stash pick **Build**, then **Furnish your base**: 45 kinds, 234 pieces, 1 wood each. The piece stands where you look. LEFT and RIGHT turn it, UP and DOWN move it, Q and E show another of its kind, and the **Do it** key puts it down. Every 5 pieces give 1 more mood in the morning, 3 at most. It moves with the RV to your next camp. Picked out by Seven for Homestead, and used with Seven's permission. Thank you!
- **A yard almost three times as big.** The fence starts at the far ends of the RV now. Medium and Small are still there, under Extras, **Holdout: RV and base**

[Everything new in v1.8](RELEASE-NOTES.md)

<details>
<summary><b>More in v1.8</b></summary>

- **It tells you when there is no room.** A street, a tree, water or uneven ground in the way? Then no camp goes up, nothing is paid, and you read why
- **A tin door for the gap in the fence.** It costs 1 scrap metal, bends as they pound on it, and gets torn out in the end. Mend it right at the gap
- **Vent techs.** A new skill for people in your base. With one of them the air goes stale at half the speed, and the big fan runs at night without fuel. They get better with time
- **Strong boards.** The boards in Holdout have their own name, as they hold 60 seconds. Those in Safehouse hold 15
- **Free Roam is now called Take Back Leonida.** Your land, scores and settings come along
- **Each mode says how long a game takes and what is saved**, in the menu and on the phone
- **Each mode tells you the rules when it starts:** how to stop a zombie there, and whether the air does. Switch it off under Options, **Tell me the rules**
- **More Bob Bucks:** 300 for each chapter of Holdout, and 50, 100 and 200 for bronze, silver and gold in Swarm
- **New to wear:** the Holdout Toolbox and the Six O'Clock Radio, for The Loop
- **Stop a mode early,** and every one of them ends with the same words: called off

**Updating?** Your settings, scores and Holdout base stay. An older VISE becomes 1.2.5, and the one you had is kept.

</details>

<details>
<summary><b>New in alpha 1.7 to 1.3</b></summary>

**Alpha 1.7**

- **An infection meter.** Hits fill it, fresh air drains it. When it is full, you turn. A bite no longer decides everything, and the difficulty you pick changes how fast it goes
- **Keepers, upgrades that last.** Every game earns Bob Bucks. Spend them on nine upgrades at Bob's that help in your next game, from Thick Skin to a Hand-Me-Down Gun
- **Holdout on wheels.** Make an RV your base, drive it where you like and set up camp there. Campfires warm your people and heal you
- **The gang got gruesome.** Overtime Otis, Vacuum Viv, Gator Gus, Taxi Terry, Barbecue Barry, Whistle Wendy, Snorkel Sid and Patient Zero have a rotten, real-looking version now. The cute ones are still there on Rated Cute and Rated Ouch
- **One switch for the whole mod.** **Whole mod**, the first line under Options and on our page in the VISE Menu, turns everything off, and on again without a restart. Your progress stays. An idea by khaosm0nst3r
- **A yard for the RV.** In Holdout, camp now comes with a fenced yard beside the RV, with one gap to board up. It needs level, free ground on one side. To switch it off, with Advanced on: Play, Holdout, Fenced yard at the RV
- **They beat on your boards.** Zombies walk up to your boards and beat on them, and you see how much each board has left. A board lasts twice as long as before
- **The right buttons.** One sign for one thing, and it shows the button you really press, on a PlayStation or Xbox controller or on the keyboard
- **Start over at 0.** A button under Options wipes your progress in the mod: Holdout, quests, land, Bob Bucks, keepers, best scores and unlocks. Your settings and the game's own saves stay
- **Nastier wounds.** Bellies open bit by bit, and guts hang out and swing. Some arms and legs are shot down to the bone, and blood soaks the clothes
- **Zombies go after whoever shoots.** A cop or a gang opens fire, and the zombies turn on them. In 1.6 only your own shots drew them
- **More to hear.** Krabby Karen has eight new complaints, and the police radio has 16 new calls
- **One look for Vice Breeze.** The can that started it all looks the same everywhere now: a sunset, a palm and a gust of wind. The bad ones have an angry face
- **A calmer settings menu.** It shows the everyday settings. Switch on **Advanced** under Options to see all of them. What you changed stays as it is
- **Messages you can read.** They come one at a time now, and warnings go first. The card with the keys shows after the first page
- **A lifelike Bob and Dr. Gale Force** from Rated Yikes up. The cartoon ones stay on Rated Cute and Rated Ouch. To switch them off, with Advanced on: Looks, Style, blood and costumes, Lifelike Bob and Gale

**Alpha 1.6**

- **Holdout, a base of your own.** Claim a store, board it up, find supplies and people by day, and hold out at night. Your base is still there the next time you play
- **Three quests, 16 missions.** The Bad Can, The Loop and The Other Side take you to another Vice City, and back to your story when you like
- **Infection.** The newly turned punch and kick, the evolved ones grab you, and a blow or a bite can infect you. Then you have 10 seconds left. Want the old way? Pick **Combat: Classic**
- **Five rare zombies:** Hazmat, Torn-up, Burnt, who is on fire, Bloodthirsty, and a boss called Gorethax. Arms, legs and heads come off, and two of them can be blown in half
- **Up to 150 zombies at once**, if your PC can take it. It starts at 20
- **No more mashing.** One press gets you free
- **The GTO app** on the phone has big cards for every mode and quest
- **Your own presets** keep every setting

**Alpha 1.5**

- **Tequila.** The installer finds it now, next to VODKA, Vodka Continued and LarpCity
- **Better shotgun holes.** Guts come out below them, too, and up to 20 stay red inside. You can set both
- **Deep wounds on LarpCity.** They did nothing there before. Now they work, with NVIDIA and AMD cards
- **Heads keep their hair still** when they lie on the ground
- **A newer VISE.** Version 1.1.0 comes along. If yours is new enough, it stays
- **Fixes** for gray wounds on Tequila, the GTO app on the phone, also with a controller, and the settings menu
- **Better logs.** They show how fast the game runs over time, so your bug reports tell us more

**Alpha 1.4: Sound Enhanced**

- **Dozens of new zombie sounds.** Growls, bites, coughs, wheezes and screams, with different voices for men and women
- **You hear where they are.** Sounds come from the zombie, and get quieter and duller with distance
- **A horde in the distance** when several zombies are around
- **Your choice.** Pick the new sounds, khaosm0nst3r's or a mix

**Alpha 1.3**

- **Rated by the GTO.** Five levels of gore in one go, from Rated Cute to Rated WTF
- **A shotgun hole right through the chest.** The zombie stops, looks down at it and falls. Off until you switch it on
- **Blades, blasts and fast cars** take limbs off, if you have switched that on. A machete or a big knife takes the head, as often as you like, and what comes off can stay on the ground
- **Dangerous nights.** After dark, zombies are faster, see further, and more of them run
- **Gunshots draw them.** Shoot, and whoever hears it comes for you. Blades, bats and silencers stay quiet
- **Vice Breeze fog.** A light fog or thick smoke rolls in now and then, and its bad air keeps zombies alive. Subtle, heavy, both or off
- **Vodka Continued.** The installer finds it now, so there is one download for everybody

Dangerous nights and the gunshots were khaosm0nst3r's ideas, and the fog was EliParker's.

</details>

Every build so far: [patch notes with pictures](https://gtomod.github.io) · [as plain text](PATCH-NOTES.md) · [release notes](RELEASE-NOTES.md)

## Keys

| Key | What it does |
|---|---|
| **HOME** | Starts and ends the mode you picked |
| **END** | Opens and closes the settings |
| **E** / **T** | Bite, and use your power, when you are the zombie |
| **Z** | Does what the screen says in Holdout and the quests, puts up boards in Safehouse, opens the passenger list in Last Bus Out, uses what you keep in Rounds, takes you to the other Vice City at a home |
| **PAGE DOWN** | Photo mode, when you hold it for a moment |

You can change all of them under Options, Keys. On a controller, hold LB and press D-pad down for the settings, press Circle (B on Xbox) to shove a zombie off, and D-pad left does what Z does.

## Known problems

- The first install takes about ten minutes, because the characters and skins are made on your PC.
- After a game update, the characters stop working until you run **Install or update** again.
- An update of VODKA, Vodka Continued, Tequila, LarpCity or LMB can empty the `scripts` folder next to its .exe. Your settings and best scores are in
  it, so copy that folder to a safe place first.
- VISE's own **Warp Into Nearest Vehicle**, under Vehicle in the VISE Menu, freezes the game, also without a mode of ours running. Get into cars the normal way.
- **Save before a quest.** If the game saves by itself in the middle of one and you load that save, you are still in the other city. **Take me back now**, under Extras, Detour, puts you back.

<details>
<summary><b>12 more, and how to get around them</b></summary>

- If you can't move after a grab, open VISE's own menu with **Insert** and choose Self, Animation Player, **Stop Animation**.
- The torn bellies need our characters. If you installed only the mod, they stay off.
- The game can get slower the longer it runs, over an hour or more. We saw it on VODKA with several mods at once, also with our scripts taken out, and don't know the cause yet. Starting the game again cures it. On Vodka Continued and Tequila, our 2 hour runs held up fine.
- With VISE's own setting Live hover previews on, the game gets slower once you have looked through its list of weapons, until you restart it. The installer switches it off once. Switch it on again if you like it.
- Tequila's Native is still the newer way to run the game, and we have played far less on it than with Native off. If something looks wrong there, try it with Native off, and tell us.
- LAN co-op doesn't work with a VPN on either PC.
- If a friend's game gets slow in co-op, take fewer people and a shorter distance under Play, Co-op, **Shared city**.
- If you can't get to a goal in a quest, **Skip this part**, under Extras, Missions, gets you on.
- More than 24 zombies at once can slow the game down, and the game may not have room for as many as you ask for.
- Holdout's nights are hard. You can make them easier on the Play page, down to Relaxed.
- Difficulty numbers are early guesses. Tell us what is too easy or too hard.
- The mouse in our settings hasn't been checked on LarpCity yet.

</details>

There are more in the [release notes](RELEASE-NOTES.md). If the newest version gives you trouble, **Switch version** takes you back to the one you had, and older
downloads stay under [Releases](https://github.com/gtomod/gtomod/releases).

## Help, bugs and ideas

**Questions and chat:** [Discord](https://discord.gg/hfgmspRxZB). **Ideas:** open a [new issue](https://github.com/gtomod/gtomod/issues/new/choose) and choose **Idea**. New zombies, modes and twists are all welcome.

**Found a bug?** Please report it here on GitHub, so that none get lost.

1. Close the game. If you can, collect the logs before you start it again.
2. In the folder you installed the mod from, double-click **Collect the logs**. It puts a file called `GTO-logs-` with the
   date on your desktop.
3. Open a [new issue](https://github.com/gtomod/gtomod/issues/new/choose) and choose **Bug report**. Fill in the form and add the logs zip.

You need a free GitHub account. If someone already reported your bug, add a comment there with your logs.

**Everyone can see issues and the files in them.** The logs zip leaves out your Windows user name and computer name. It does
include your Windows version, processor, graphics card and memory, your game folder and our settings, and the names of your
other mods and some of their files. Look inside before you post it. Please don't post `vise.log` straight from the game
folder, because it can contain your Windows user name.

<details>
<summary><b>Please don't post</b></summary>

- Game files, or links to them
- Screenshots or clips of the game
- Questions about where to get the game or how to run it on a PC

We remove those posts.

</details>

## Terms and credits

Play it, stream it and make videos of it, for free. You can make add-ons and share them. Please don't upload the mod again,
sell it or present it as your own: share the link to this page instead. The full text is in our [terms](LICENSE).

This page is the only official download.

The mod's scripts are in [grand_theft_oxygen](grand_theft_oxygen), those of co-op in [gtomod_multi](gtomod_multi), and the source of the five plugins is in [native](native), for anyone who wants
to read them, under the same [terms](LICENSE). To play, use the download button at the top: these files alone aren't the whole mod.

Built on VISE by letilav0, which is included under its MIT licence. Made by The GTO Team. See [CREDITS.md](CREDITS.md).

A free, unofficial fan project for story mode. Play solo or in co-op with up to 4 players.
