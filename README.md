![Grand Theft Oxygen](docs/images/banner.png)

# Grand Theft Oxygen

A zombie outbreak mod for Vodka/Larpcity+VISE, where the air is the cure. Made by The GTO Team.

A bad batch of Vice Breeze canned air turned people into zombies. Every breath is killing them, but the ones
that last long enough evolve. Eleven modes, seven evolved zombies and one very suspicious brand of canned air.

**[Download alpha 1.0](https://github.com/gtomod/gtomod/archive/refs/heads/download.zip)** · [Release notes](RELEASE-NOTES.md) · [Patch notes](PATCH-NOTES.md) · [Bugs and ideas](https://github.com/gtomod/gtomod/issues) · [Discord](https://discord.gg/hfgmspRxZB) · [TikTok](https://www.tiktok.com/@gtomod) · [Terms](LICENSE)

**This is an alpha.** Outbreak and Rounds have been played the most. The other modes have mostly had one or two short test
runs in the real game. Expect bugs, and make a manual save before you play.

## Install

You need to use VODKA or LarpCity. [VISE](https://github.com/letilav0/VISE) by letilav0, which runs the mod, comes with the
download. If you already have version 0.9.5 or newer, yours stays. Keep about 4 GB free.

1. [Download the zip](https://github.com/gtomod/gtomod/archive/refs/heads/download.zip) (about 270 MB). Right-click it, choose **Extract All**, and open the new folder.
2. Close the game.
3. Double-click **Install or update**. It finds your game folder, counts down from 8 and starts. If it can't be sure which
   folder to use, it asks.
4. The mod is in within seconds. Our characters and the skins are then made on your own PC, from your own copy of the game. The
   first time that takes about ten minutes, longer on a slow PC. A bar shows how far it is.
5. Load your story save, find a crowd and press **HOME**. **HOME** again ends the outbreak. **END** opens the settings.

**What it changes:** it never changes the game's own files. To load the characters, it adds two small loader files to your `mods`
folder. One of them turns off the game's check that its archives are unchanged. To play without them, press a key during the
countdown and type M for only the mod. Evolved zombies then wear costumes made of things that are already in the game.

**Please don't share** the finished `.character` and `.skin` files from your `mods` folder. 

**If Windows or your antivirus stops a file:** the programs that make the characters aren't signed. The mod works without them, so
you don't have to switch any protection off.

**The two small program files:** they are in the mod's `plugins` folder. `gto-profile.asi` stops the game from counting zombies in
the Criminal Profile of Jason and Lucia. You can switch it off with **Profile stays as it is** in the police settings. `gto-limbs.asi`
lets arms and legs come off zombies you shoot, and does nothing until you switch that on. They open no files and don't use the
internet. They aren't signed, so a virus scanner may question them. You can close the game and delete one or both. The rest of
the mod works without them.

**Switch version** takes you back to a version you had before. **Remove** takes out everything, only the characters, or only the
skins. "Everything" also offers to take out VISE, but only if it came with this mod and no other mod needs it. After a game
update, run **Install or update** once more.

**About VISE:** if yours is missing or older than 0.9.5, its own installer puts version 0.9.8 in. It is the official release, unchanged. It
brings a trainer of its own, the VISE Menu, which opens with **Insert**.

## Features

What you can expect from each part so far:

- 🟢 seen working in the real game, mostly in short test runs
- 🟡 built, but we have no record of anyone seeing it work in the real game yet

Nothing here is finished. Outbreak has been played the most. The numbers below are the defaults, and you can change nearly all of them.

### The idea: air kills them

The germ behind the outbreak can't stand oxygen.

- **Outdoors**, the air kills them. 🟢 That takes about two minutes, give or take 30%, and longer on harder presets.
- **Indoors**, the air is stale. Zombies last twice as long and twice as many of their victims turn. 🟡
- **Break a window** from inside and fresh air pours in. Zombies near it weaken fast. 🟡
- **Last 70 seconds** and an ordinary zombie evolves into something worse, with 30 more seconds to live. 🟢
- **They spread it.** Zombies grab and bite people. Some of the victims lie still, twitch, cough and get up again as zombies. 🟢 On Mid the chance is 30%.
- **They really grab you.** Zombies use the game's own wrestling moves: they take hold of you, bite your neck, and you push them off. They do the same to people and police, and so do you as the zombie. 🟢 Our own way of wrestling is still a setting. 🟢
- **They hold on.** One that grabs you keeps you in place and bites twice. Mash Space to break free 🟢, or Circle (B on Xbox) on a controller 🟡. Or shoot it, or it lets go after 3 seconds. 🟢
- **None stay stuck on the ground.** One that is down for 6 seconds gets up again, or drops dead. 🟢
- **They tackle.** From 3 to 6.5 m away one crouches, then leaps at where you stood. Step aside or shoot it, or you are pinned for 2 seconds. 🟢
- **Your headshots kill.** Body shots only slow them down. Fists and bats work too, but take several hits. 🟢 Evolved zombies need two headshots, and on Hardcore ordinary ones do too. One that doesn't kill knocks them down. 🟢
- **Shots land where the body really is**, also on a zombie that runs bent forward or lies on the ground. 🟢

### Eleven modes

| | Mode | What you do | How it ends |
|---|---|---|---|
| 🟢 | **Outbreak** | Eight people within 80 m of you turn, and it spreads through the crowd. Fight, run, or keep your distance and let the air work. | Once the last zombie drops, the city is saved. Lose more than 40 people and it isn't. The limit adjusts to the size of the crowd. |
| 🟢 | **Rounds** | Four zombies come at you from all sides, then three more every round, each round tougher. Guns kill here. Kills earn points for Bob's shop. You can pick the round you start on. | Clear round 10 to win, then play on for a higher round if you like. 🟢 |
| 🟢 | **Play as the zombie** | You are the one running out of air: 60 seconds of it. Bites and cans of Vice Breeze buy more. Your victims can join your horde. After two minutes you evolve and get a power. People who see you run, crouch down or fight back. 🟢 Every bite claims the land around it, and you see how much of Leonida is yours. 🟢 Lucia and Jason get dead skin. 🟢 | Own 75% of a district to win, then play on if you like. 🟢 You lose when your air runs out or the police get you. |
| 🟢 | **Scavenger hunt** | Follow trails, search areas, find a witness and beat a clue eater. Five clues lead to Patient Zero, about 2 km away. Your first hit makes him a giant, and the hive comes running. | Kill Patient Zero and every zombie drops dead. |
| 🟢 | **Last Breath** | The whole city has bad air, and now you can't breathe. Run between pockets of fresh air. Each is further away and closes 25 seconds after you reach it. Air tanks lie on the way. The map shows the way. 🟡 | Reach the eighth pocket. |
| 🟢 | **Escort** | Find Dr. Gale Force, who made a cure and has opinions. Fetch an unopened can, swamp mint and dry ice that melts, then guard the lab while the cure is mixed. | You pick: hold the roof (easy), spray it from a crop duster (medium), or take the Vice Breeze factory (hard). |
| 🟢 | **Clean-Up Crew** | Drive a van with a giant fan and blow outbreaks away before they grow. Hold the horn for one big gust. | Clear six. If more than two spread, the city is lost. |
| 🟢 | **Safehouse** | You start next to a store you can walk into. 🟢 Board it up by day, with planks 🟢, and hold it at night. Seal it too tightly and the air goes stale, which makes zombies stronger. | Survive three nights. |
| 🟢 | **Last Bus Out** | Drive a bus to four stops and pick up survivors. One may be infected. A cough is your only clue, and you decide who gets off. The map shows the way to the next stop, and large words and a voice tell you what to do. 🟢 The card counts the zombies left at a stop. 🟡 | Get the bus out of the city. |
| 🟢 | **Swarm** | They rush you and never stop: eight at once, then more, faster and tougher ones every minute. Guns you use are filled up every minute, and some kills leave a power-up can. 🟢 | Last as long as you can. Medals at 3, 5 and 10 minutes. |
| 🟢 | **Free Roam** | The air doesn't kill these zombies. Every bite claims land, and it spreads by itself where you aren't. Go there and kill eight of them to clear a place. The land stays between games. 🟢 | Clear all of it. If they hold 3% of Leonida, you lose. You can switch winning and losing off and just roam. |

### Zombies that evolve

Seven kinds, each with a power it warns you about first. All seven have been seen in the game. 🟢

| Zombie | Power | What it does |
|---|---|---|
| **Overtime Otis**, stuck in a water cooler bottle | Water Cooler Burst | A blast from his jug knocks people down |
| **Vacuum Viv** | Dust Cloud | Zombies inside the cloud stop using up their air |
| **Gator Gus** | Belly Bounce | Flops down and sends everyone around him flying |
| **Taxi Terry** | Road Rage | Honks, then charges in a straight line |
| **Barbecue Barry** | Fire Burp | Breathes fire. Rain puts it out |
| **Whistle Wendy** | Everybody In | Every zombie that hears her whistle runs at her target |
| **Snorkel Sid** | Belly Slide | Slides a long way on his own puddle and bowls people over |

**Patient Zero** waits at the end of the Scavenger hunt. He grows to four times the size of a person, and killing him ends the outbreak. 🟢 His stomp works too. 🟢 His weak spot, the brain, hasn't been checked in the real game yet. 🟡

### Looks

- **Cartoony:** goofy characters, and ordinary zombies with pineapples, buckets and lobster traps on their heads. 🟢
- **Base:** the same characters, more down-to-earth. 🟢
- **Gruesome:** rotting skin, clouded eyes and torn clothes. They shamble, then evolve into runners that stop, scream and sprint at you. No props and no powers. 🟢 Seen on VODKA and LarpCity.
- **Gruesome + Mini-bosses:** everyone who turns is gruesome. About one in three of those that evolve becomes a Base character with its power, and the rest become runners. Only one of each at a time, unless you change that. 🟡

**Mixed** gives you Cartoony, Base and Gruesome at once. Our own characters, the Gruesome look and real skin colors come with the installer. If you install only the mod, evolved zombies wear costumes made of things that are already in the game, and colored ones glow.

### Blood

Pick **None**, **Cartoony**, **Normal** (default), **Realistic** or **Gory** on the Play page. In Gory, ordinary people's heads can burst, unless you switch that off. **Blood spray**, under Options, sets what flies from a hit in Realistic and Gory: Big, Small or None. All but Cartoony use the game's own blood. 🟡

**Losing limbs:** arms and legs come off zombies where you aim. One without an arm keeps coming, and one without a leg goes down and doesn't last long. Heads can come off too, and then the zombie keeps coming, but it can only hit you. It's all off until you switch on **Limbs come off** under Zombies, Losing limbs, and it needs the Gruesome look and Blood on Gory. Never from children, bosses or our own characters. 🟢

### Six zombie colors

Switch them on under **How they stand out** on the Zombies page. Each color behaves differently. All six skin colors have been seen in the game. 🟢

| Color | What to expect |
|---|---|
| **Green** runner | Fast, and turns more of its victims. Weak, and the air gets it soon |
| **Purple** brute | Slow and tough, bites hard, and lasts longer in the air |
| **Blue** breath holder | The air hardly touches it, so somebody has to kill it |
| **Red** hothead | Gets faster every time you hit it |
| **Gray** sleeper | Looks like anybody until it is right next to you |
| **Gold** jackpot | Rare, and it runs away. Worth 500 points |

### Bob the Dealer

In Rounds, Bob turns your points into things you need. Food and water get dearer every round. 🟢 Rounds and the shop have been played on both VODKA and LarpCity. The newest things in it, such as body armor and the rifles, haven't been tried in the real game yet. 🟡 From round 6 on, everything else gets 10% dearer each round too.

- **Guns:** ammo, Slightly Used Pistol, Grandpa's Revolver, The Loud One, Spray and Pray SMG, Brain Freeze SMG, Bullet Blender SMG, Deep Breath Shotgun, Neighborhood Watch Rifle, and Long Distance Breakup, a sniper rifle. Guns come fully loaded
- **Health:** water for your focus, a gas station burrito, medication that gives all your health back, and adrenaline: for 30 seconds you never tire, no zombie can hold you, and bites do half the damage. Adrenaline, the beach fan and Big Breath wait in your pocket until you press Z. 🟢
- **Gear:** body armor, which takes three quarters of the damage from zombies until it wears out, nose plugs that halve the damage from bites, Dirt Nap Shovel, Mint Condition Bat, a beach fan that blows clean air for 45 seconds, and Big Breath, which drops every zombie near you

### Power-up cans

In Rounds, some of the zombies you kill leave a can behind, about 4 in 100. Walk over it to use it. After 20 seconds it is gone. 🟡

| Can | What it does |
|---|---|
| **Pure Oxygen** | A blast of clean air drops every zombie near you, for no points |
| **Glass Lungs** | Any hit of yours kills for 30 seconds. Bosses only feel it more |
| **Double Bubble** | Kills are worth twice the points for 60 seconds |
| **Refill** | Tops up the ammo of the guns you have used, and those from Bob |
| **Second Wind** | All your health back, and a full focus meter |

You can switch off each kind, and set how often they appear and how long they last.

### The city reacts

- **Police** come for the zombies, not for you. Officers can be bitten and turn. 🟢 Killing zombies is legal and leaves the criminal profile of Jason and Lucia alone. 🟡 A small program file in the mod is meant to keep the game from counting zombies in it, but a small purple face can still show up. 🟡
- **Police radio** reports on the outbreak, as text on screen 🟢 and with two computer voices 🟡.
- **Bodies** don't pile up: above 10, the oldest vanish while you look elsewhere, and paramedics come when a game is over. 🟢
- **Krabby Karen** walks up to the zombies now and then and tells them that they are too close. They disagree, all at once. She never turns. 🟢
- **People run** when they see a bite. You can set how scared they are. 🟡
- **Health bars** over evolved zombies and Patient Zero show how much more they can take. Set them to Always, Once hurt or Off. 🟢
- **Signs to watch for:** purple breath and marks on the map 🟢, and an arrow to the nearest zombie when you can't see any 🟡.

### Difficulty

Five presets change every mode. The numbers are early guesses. Hardcore has been played the most. 🟢 For the others we have no record with these numbers yet. 🟡

For Outbreak you can also set how far from you people can turn, from 30 to 150 m. 🟡

| Preset | First zombies | People you can lose | Victims that turn | Zombies last |
|---|---|---|---|---|
| **Too Ez** | 4 | 60 | 20% | 120 s |
| **Mid** (default) | 8 | 40 | 30% | 120 s |
| **Getting Warm** | 10 | 40 | 40% | 150 s |
| **Hardcore** | 12 | 40 | 50% | 180 s |
| **Have Fun Dyin** | 15 | 40 | 60% | 240 s |

You can save up to eight presets of your own and share them with friends as a short code. 🟡

### Twists and the daily challenge

Add any of 15 twists to a game. Highly contagious has been played with; we have no record of the others. 🟡

- **Goofy:** Big heads, Moon gravity, Everyone is (a zombie you pick), One-hit kills, Slapstick, Too much coffee, Party poppers
- **Realistic:** Night shift, Thunderstorm, Runners, Hard to kill, Aim for the head, Highly contagious, No warning, Short supplies

🟡 The **daily challenge** is one mode with one goofy and one realistic twist, the same for everyone in the world. You get a score card to screenshot, and a streak to keep. A new one starts at midnight UTC.

### Unlocks, scores and photos

- **24 unlocks** from winning modes and beating scores. Twenty-one are things to wear, such as a Pet Alligator, a Flamingo Float and Patient Zero's Can. Bob and Dr. Gale Force can come along as friends, and Patient Zero can join the zombies others evolve into. Unlocking the first hat has been seen in the game; the rest hasn't. 🟡
- **Scorecards** while you play and at the end of every mode, with your best scores. 🟢
- **Full health** at the start of every mode, unless you switch that off under Options. 🟢
- **Photo mode** on Delete: time nearly stops and you fly the camera. Frames: Postcard, Vice Breeze ad, Wide screen and Body camera. 🟢

### Settings and testing

- **Our own settings screen** on END. Four simple pages, and time nearly stops while you are in it. 🟢 There is a mouse pointer too. 🟢 It hasn't been checked on LarpCity yet. 🟡
- **Testing tools** you switch on under Options: a mode that puts any character in front of you, in any look, with any power. 🟢
- **A guided test** that sets things up, asks whether they work and writes a report. 🟢
- **An installer** that adds or updates the mod and collects the logs for a bug report. 🟢 It can also take you back to an older version, and put your settings and scores back if an update of VODKA or LarpCity removed them. 🟡
- **Made to be added to:** a new zombie, mode, twist, color or thing for Bob to sell is one entry in a list, plus a file if it does something new.

### Keys

| Key | What it does |
|---|---|
| **HOME** | Starts and ends the mode you picked |
| **END** | Opens and closes the settings |
| **E** / **T** | Bite, and use your power, when you are the zombie |
| **Z** | Puts up boards in Safehouse, opens the passenger list in Last Bus Out, uses what you keep in Rounds |
| **DELETE** | Photo mode |

You can change all of them under Options, Keys. On a controller, hold LB and press D-pad down for the settings, and mash Circle (B on Xbox) to shove a zombie off.

### You need

- VODKA or LarpCity

Nothing else. VISE, which runs the mod, comes with the download. Everything runs in offline story mode.

**Before you update VODKA or LarpCity, copy the `scripts` folder next to `vodka.exe` or `larp.exe` to a safe place.** An update can empty it, and your settings and best scores are in it.

## Patch notes

[Every build so far](PATCH-NOTES.md), newest first. There is also a [version with pictures](docs/patch-notes.html): GitHub shows it as code, so
click **Download raw file** at the top right there and open the file in your browser.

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

## Credits

Built on VISE by letilav0, which is included under its MIT licence. Made by The GTO Team. See [CREDITS.md](CREDITS.md).

A free, unofficial fan project for offline story mode.
