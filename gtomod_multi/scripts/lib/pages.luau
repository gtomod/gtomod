-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Our settings. Grand Theft Oxygen shows them, keeps what the player picks, and tells us.

local Friends = require("@/friends")
local Gto = require("@/gto")
local Host = require("@/host")
local Link = require("@/link")
local Version = require("@/version")

local TAB, HELP, LOOK, FALL, SAVED, CITY, TEAM, MATE = "Co-op", "Connection help", "Friends in your game", "Going down", "Saved friends", "Shared city", "Playing together", "Pretend friend"
local TAPE, RIDE, BOTS = "Recordings and more", "Friends' vehicles", "Bots, to test alone"
local CALLS, HARD, MOVES = "Marks and shouts", "Harder with friends", "How friends move"
local GUIDE, HOSTS = "Play together, step by step", "You host: who may play"
local PADS = { "Off", "LB and D-pad right", "LB and D-pad up", "LB and X", "LB and Y" }
local WHOM: { [string]: number } = { Nobody = 0, ["New friends"] = 1, Everybody = 2 }
local KEYS_FREE = { "B", "M", "U", "MOUSE4", "MOUSE5", "NUMPAD1", "NUMPAD3" }
local BOTS_DO = { "All of it in turn", "Follow you", "Fight", "Drive laps", "Crash", "Ride with you", "Stand still", "Leave and come back", "Show every move" }
local LONGEST = 20 -- letters of a name
local LOOKS_FOR, SEEN_FOR = 20.0, 130.0 -- seconds: between two looks for a saved friend who hosts, and how long an answer counts
local NEWEST_AFTER = 30.0 -- seconds
local LINES: { [string]: { number } } = { Good = { 0, 0 }, Poor = { 5, 80 }, Bad = { 20, 200 } }
local HOW: { [string]: string } = { ["Walks, nudged along"] = "Nudge", ["Only walks"] = "Walk", ["Slides"] = "Slide" }
local LAN, ONLINE, CLOUD = "LAN", "Internet", "Cloudflare" -- the ways to host
local ONLY_HOUSE = "LAN code copied. It only works in your own house, and nothing goes over the internet"
local LOOK_EVERY = 0.2 -- seconds
local NOBODY_AFTER = 120.0 -- seconds with a code
local long = false -- the long code has been asked for
local LOOKS_AT_ONCE = 30
local AT_ONCE = 6 -- settings in one word to Grand Theft Oxygen

type Item = {
    kind: string, -- as in Grand Theft Oxygen's core/settings.luau
    tab: string,
    key: string,
    label: any, -- a text, or a function that gives it
    help: string?,
    text: (() -> string)?,
    shown: (() -> boolean)?,
    run: (() -> ())?,
    default: any,
    [string]: any,
}

local Pages = {}

local items: { Item } = {}
local by_key: { [string]: Item } = {}
local cfg: { [string]: any } = {}
local made = ONLINE -- what the code is for
local mode = "" -- "practice", "bots", "replay", "host" or "guest"
local bots = false -- they are wanted now. Never kept
local saved = Host.load("coop_name")
local name = if type(saved) == "string" and saved ~= "" then saved else "Player"

local function add(kind: string): (any) -> ()
    return function(item: any)
        item.kind = kind
        cfg[item.key] = item.default
        by_key[item.key] = item
        table.insert(items, item)
    end
end
local info, action, choice, number, switch = add("info"), add("action"), add("choice"), add("number"), add("switch")

local function off(): boolean
    return Link.state == "off"
end
local function hosting(): boolean
    return mode == "host" and Link.state == "hosting"
end

local function leave()
    Link.leave()
    mode, bots = "", false
end

-- What a friend last said of themselves: flags (1 down, 2 in a vehicle) and health. Written by Grand Theft Oxygen's core/stand_in.
local function how_is(friend: any): (number, number)
    local words = string.split(friend.newest[0] or "", " ")
    return tonumber(words[9]) or 0, tonumber(words[10]) or 100
end

-- Once, before the first game with somebody else, and then it goes on with what was asked for.
local ABOUT = "address"
local knows = Host.load("coop_knows") == true
local goes_on: (() -> ())? = nil
local function first_read(go: () -> ())
    if knows then
        go()
        return
    end
    goes_on = go
    Gto.say("ask", ABOUT, {
        title = "Before you play together",
        help = "The two PCs talk to each other directly. So whoever shares a code and whoever uses it can see the other's internet address. Only play with people you trust.",
        yes = "I have read it. Go on",
        no = "Not now",
    })
end

local newest = "" -- a newer version than this one
local seen: { [string]: number } = {} -- until when saved friends count as hosting, by id
local told_of: { [string]: boolean } = {}

local waited, warned = 0.0, false -- with a code and nobody in

info({
    tab = TAB,
    key = "coop_state",
    label = "Now",
    text = function(): string
        if off() then
            return if Link.problem ~= "" then Link.problem elseif newest ~= "" then "You play alone. Version " .. newest .. " is out" else "You play alone"
        end
        local words = {}
        if Link.doors[1] ~= nil then
            table.insert(words, Link.doors[1].name .. " wants to join")
        end
        for slot = 0, 3 do
            local friend = Link.friends[slot]
            if friend ~= nil and slot ~= Link.slot then
                local flags = how_is(friend)
                table.insert(words, string.format("%s, %s", friend.name, if flags % 2 == 1 then "down" elseif flags >= 2 then "in a vehicle" else "on foot"))
            end
        end
        if #words > 0 then
            return table.concat(words, "; ")
        elseif hosting() then
            return if Link.seeks then "Getting 7 digits" elseif Link.no_way ~= "" then Link.no_way elseif Link.replies then "Waiting for friends or their reply code. Yours is copied" elseif Link.digits ~= "" then "Waiting for friends. Your code: " .. Link.digits elseif Link.invites and made == LAN then "Waiting. The code only works in your own house" elseif Link.invites then "Waiting for friends. The code is copied. UDP port " .. cfg.coop_port .. " has to be open" else "Making your code"
        end
        return if Link.held then "The host is asked whether you may come in. Wait here" elseif Link.lost then "The connection dropped. Looking for the game again" elseif Link.reply then "Send your friend the reply code. It is copied" elseif mode == "guest" then "Looking for your friend's game" else "On the way"
    end,
})
-- Short, for somebody who does this for the first time.
for i, step in {
    { "Same version", "for all of you", "Everybody needs the same download of this mod, all of it." },
    { "One of you hosts", "Co-op page", "Host: LAN in one house. Host: Internet with an open port. Else Host: Cloudflare, with 7 digits." },
    { "Send the code", "it is copied", "Paste it into a message to your friend. Only to people you trust, it holds your internet address." },
    { "Your friend joins", "Co-op page", "They copy your message, and then pick: Join with the code you copied. Or they type your 7 digits." },
    { "Let them in", "PAGE UP", "The screen says who it is. With a controller: LB and D-pad up. Or on the Co-op page." },
    { "Start a mode", "the host does", "With the start key, as always. All of you are in it." },
    { "Somebody is down", "stand by them", "For a few seconds, then they are up. If nobody comes they turn, and hunt you." },
    { "Next time", "no code needed", "You find your friends on the Co-op page, as soon as they host." },
} do
    info({ tab = GUIDE, key = "coop_guide_" .. i, label = i .. ". " .. step[1], help = step[3], text = function(): string
        return step[2]
    end })
end

for i = 1, 3 do
    local function there(): boolean
        return Link.doors[i] ~= nil
    end
    local function its(): string
        return if Link.doors[i] ~= nil then Link.doors[i].name else "them"
    end
    action({ tab = TAB, key = "coop_let_" .. i, label = function(): string
        return "Let " .. its() .. " in"
    end, help = "They have your code, and wait. In the game PAGE UP does the same.", shown = there, run = function()
        Link.answer(i, true)
    end, closes = true })
    action({ tab = TAB, key = "coop_deny_" .. i, label = function(): string
        return "Say no to " .. its()
    end, help = "They read that you said no, and can't ask again for a minute.", shown = there, run = function()
        Link.answer(i, false)
    end, closes = true })
end
local function host(way: string)
    leave()
    mode, made = "host", way
    waited, warned = 0, false
    Host.log("hosting is asked for, by way of " .. way)
    Link.host(cfg.coop_port, name)
end
action({ tab = TAB, key = "coop_host_lan", label = "Host: LAN", help = "For friends in the same house. Copies a code that only works on your own network. Nothing goes over the internet.", shown = off, run = function()
    host(LAN)
end, closes = true })
action({
    tab = TAB,
    key = "coop_host",
    label = function(): string
        return if mode == "host" and not off() then "Stop hosting" else "Host: Internet"
    end,
    help = "Copies an invite code. Needs the open port in your router. It holds your internet address: only for people you trust.",
    run = function()
        if mode == "host" and not off() then
            leave()
        else
            first_read(function()
                host(ONLINE)
            end)
        end
    end,
    closes = true,
})
action({ tab = TAB, key = "coop_host_digits", label = "Host: Cloudflare, 7 digits", help = "No open port needed. Our meeting server at Cloudflare gives you 7 digits and tells both PCs the way to each other.", shown = function(): boolean
    return off() and Link.has_digits()
end, run = function()
    first_read(function()
        host(CLOUD)
    end)
end, closes = true })
action({
    tab = TAB,
    key = "coop_join",
    label = function(): string
        return if mode == "guest" and not off() then "Leave the game" else "Join with the code you copied"
    end,
    help = "Copy your friend's message with it first. They can see your internet address then. You need the same version.",
    run = function()
        if mode == "guest" and not off() then
            leave()
            return
        end
        first_read(function()
            leave()
            mode = "guest"
            Link.join("-", name)
        end)
    end,
    closes = true,
})
for i = 1, Friends.MOST do
    action({
        tab = TAB,
        key = "coop_join_" .. i,
        label = function(): string
            local f = Friends.list[i]
            return "Join " .. Friends.called(i) .. (if f ~= nil and f.house then ", in the same house" else "") .. if f ~= nil and (seen[f.id] or 0) > Link.now then ", hosting now" else ""
        end,
        help = "No code needed. They have to be hosting. If their internet address has changed, ask them for a new code once.",
        shown = function(): boolean
            return off() and Friends.wanted and Friends.list[i] ~= nil and Friends.list[i].code ~= ""
        end,
        run = function()
            local f = Friends.list[i]
            if f ~= nil and f.code ~= "" and Friends.wanted then
                local code, called = f.code, Friends.called(i)
                first_read(function()
                    leave()
                    mode = "guest"
                    Link.join(code, name, called)
                end)
            end
        end,
        closes = true,
    })
end
action({
    tab = TAB,
    key = "coop_type",
    label = "Type your friend's code",
    help = "The 7 digits on their screen. They can see your internet address then. You need the same version.",
    shown = function(): boolean
        return off() and Link.has_digits()
    end,
    run = function()
        Gto.say("type", "coop_type", "", 30, "The code")
    end,
})
action({ tab = TAB, key = "coop_go", label = "Go to your friend", help = "Takes you to where they are. Not while they drive.", closes = true, shown = Link.is_on, run = function()
    Gto.say("go")
end })
action({ tab = TAB, key = "coop_copy", label = function(): string
    return if Link.reply then "Copy the reply code again" else "Copy the invite code again"
end, shown = function(): boolean
    return (hosting() and Link.invites) or (Link.reply and Link.state == "joining")
end, run = function()
    Link.copy()
end })
action({
    tab = TAB,
    key = "coop_name",
    label = function(): string
        return "Your name: " .. name
    end,
    help = "What your friends see. Press this and type it, with a controller too.",
    run = function()
        Gto.say("type", "coop_name", if name == "Player" then "" else name, LONGEST)
    end,
})
action({
    tab = SAVED,
    key = "coop_name_copied",
    label = "Use a name you copied",
    help = "Another way to change your name: copy it somewhere, then press this.",
    run = function()
        Link.copied_name()
    end,
})
switch({ tab = TAPE, key = "coop_newest", label = "Say when there is a new version", help = "Asks GitHub, where the mod is published, once each time you play. Nothing about you is sent. Off: it never asks.", default = true })
info({ tab = HELP, key = "coop_open", label = "To host", text = function(): string
    return "Open UDP port " .. cfg.coop_port .. " in your router, to this PC"
end })
number({ tab = HELP, key = "coop_port", label = "Port", help = "The one to open in your router: UDP, to this PC. Another one only when this is taken.", default = 27420, min = 27400, max = 27499, step = 1, presets = { 27420, 27421, 27422 } })
action({ tab = HELP, key = "coop_by_hand", label = "Use the internet address I copied", help = "Only when the game can't find it by itself. Your router shows it as its public or WAN address.", shown = function(): boolean
    return hosting() and made == ONLINE
end, run = function()
    Link.open_by_hand()
end })
action({ tab = TAB, key = "coop_short", label = "Friend can't get in? Get 7 digits", help = "A second way in, without an open port. Our meeting server tells both PCs the way to each other.", shown = function(): boolean
    return hosting() and made == ONLINE and Link.has_digits() and Link.digits == "" and not Link.seeks
end, run = function()
    Link.short_code()
end })
action({ tab = HELP, key = "coop_long", label = "Copy the invite code again", help = "The normal one, when the 7 digits don't work for a friend. It holds your internet address, and needs an open port.", shown = function(): boolean
    return hosting() and Link.digits ~= "" and Link.code ~= ""
end, run = function()
    long = true
    Link.copy(true)
end })
action({ tab = HELP, key = "coop_around", label = "Try without the router", help = "When you can't open the port. Makes another code, and your friend sends you a reply code.", shown = function(): boolean
    return hosting() and made == ONLINE and not Link.replies
end, run = function()
    Link.around()
end })
action({ tab = TAB, key = "coop_reply", label = "Use the reply code you copied", help = "Copy your friend's message with it first. Each friend sends their own.", shown = function(): boolean
    return hosting() and Link.replies
end, run = function()
    Link.take_reply()
end, closes = true })
switch({ tab = HELP, key = "coop_digits", label = "Codes of 7 digits", help = "The second way in, for hosts without an open port. The server is only asked when you use them.", default = true })
switch({ tab = HELP, key = "coop_auto", label = "Find my address by itself", help = "Cloudflare and Google tell the game your internet address for the code. Off: only your router does.", default = true })
switch({ tab = HELP, key = "coop_again", label = "Come back after a drop", help = "When the connection to the host drops, the game looks for it again for a minute.", default = true })
switch({ tab = HELP, key = "coop_stay", label = "Stay in while paused", help = "Pause menu and photo mode: your friends stay in the game and see that you have paused. Off: they drop out after 15 seconds.", default = true })
switch({ tab = MOVES, key = "coop_starts", label = "Start next to the host", help = "When you join, and when a mode moves the host. Your car comes along. Off: use Go to your friend.", default = true })
switch({ tab = FALL, key = "coop_bars", label = "Meter over friends", help = "Fills up as they get bitten, infected or hurt. Full: they go down, and it shows how far you are with helping them up.", default = true })
switch({ tab = RIDE, key = "coop_cars", label = "Show what friends drive", help = "Their car, bike or truck, with them at the wheel. Off: only their name.", default = true })
switch({ tab = RIDE, key = "coop_air", label = "Planes and helicopters too", help = "If the game freezes when a friend takes off, try without. Off: only their name.", default = true })
switch({ tab = RIDE, key = "coop_wheels", label = "Drivers steer", help = "Front wheels turn with the bend. If a friend's car swerves or the game freezes, try without.", default = true })
switch({ tab = RIDE, key = "coop_trailers", label = "Trailers are hitched", help = "In the host's traffic they hang on their truck. If trailers jump about, turn it off.", default = true })
switch({ tab = RIDE, key = "coop_lights", label = "Headlights at night", help = "Cars have their lights on from afar too. If the game freezes at night, try without.", default = true })
switch({ tab = CITY, key = "coop_sharp", label = "Traffic in full detail", help = "Windows, paint and lights from further off. Costs video memory.", default = true })
switch({ tab = RIDE, key = "coop_damage", label = "Damage to vehicles", help = "Broken windows, lost doors, flat tires and smoke, for everybody. If the game freezes, try without.", default = true })
switch({ tab = RIDE, key = "coop_dress", label = "Paint and parts: as host", help = "Friends' cars as they really look. If the game freezes, try without.", default = true })
-- A setting of its own: a guest's game may have died of it, so an "on" from 1.8 doesn't count here.
switch({ tab = RIDE, key = "coop_dress_in", label = "Paint and parts: as guest", help = "Your game may close by itself with it. Off: plain cars, and friends see yours plain.", default = false })
switch({ tab = LOOK, key = "coop_moves", label = "Show what friends do", help = "The weapon in their hands, aiming, shooting, blows, jumps and ducking. It does no harm in your game. If the game freezes, try without.", default = true })
switch({ tab = LOOK, key = "coop_fists", label = "Punches and tackles", help = "Friends hit, tackle and wrestle in your game too. Needs Show what friends do. If the game freezes, try without.", default = true })
switch({ tab = LOOK, key = "coop_throws", label = "Show what friends throw", help = "Grenades and the like fly through your game too. A soda can stands in for them. Needs Show what friends do.", default = true })
switch({ tab = LOOK, key = "coop_reloads", label = "Show friends reload", help = "Needs Show what friends do. If the game freezes when a friend reloads, try without.", default = true })
switch({ tab = FALL, key = "coop_holds", label = "Show zombies wrestle friends", help = "When a zombie has the host or another friend, you see them wrestle. Off: it only stands there.", default = true })
switch({ tab = LOOK, key = "coop_clothes", label = "Show what friends wear", help = "Their real clothes and hair. Off: as the game dresses Lucia and Jason. The pretend friend wears yours.", default = true })
switch({ tab = LOOK, key = "coop_blasts", label = "Explosions near friends", help = "You see and hear them too. They don't hurt you or anybody in your game, but a fire can.", default = true })
switch({ tab = LOOK, key = "coop_pace", label = "Say when a friend's game is slow", help = "Below 20 frames a second for half a minute, you are told that their PC makes them lag.", default = true })
switch({ tab = CITY, key = "coop_sky", label = "The host's time and weather", help = "When you join. Your own time comes back when you leave.", default = true })
choice({ tab = MOVES, key = "coop_how", label = "Their way of moving", help = "To compare what looks best.", default = "Walks, nudged along", options = { "Walks, nudged along", "Only walks", "Slides" } })
switch({ tab = MOVES, key = "coop_often", label = "Tell those close by twice as often", help = "The host decides. Zombies and fast cars near any of you move more exactly. Off: all of them 10 times a second.", default = true })
switch({ tab = MOVES, key = "coop_now", label = "Show friends where they are now", help = "Off: a little behind, as Smoothing says. Try that when friends jitter over a poor connection.", default = true })
number({ tab = MOVES, key = "coop_behind", label = "Smoothing", help = "How far behind friends are shown when the switch above is off. More hides a poor connection.", unit = "ms", default = 120, min = 40, max = 500, step = 20, presets = { 80, 120, 200, 300 } })
switch({ tab = MOVES, key = "coop_gaits", label = "Run and climb as they do", help = "Off: guessed from how fast they go, and nobody climbs.", default = true })
switch({ tab = MOVES, key = "coop_own_gun", label = "Friends fire their own gun", help = "With its flash and kick. Off: bullets are added in front of them.", default = true })
switch({ tab = FALL, key = "coop_ammo", label = "Friends' ammo", help = "Under the meter over their heads, for the weapon in their hands.", default = true })
switch({ tab = FALL, key = "coop_down", label = "Go down instead of dying", help = "While friends are here. One of them can help you up. Nobody comes: you wake up next to a friend.", default = true })
number({ tab = FALL, key = "coop_down_for", label = "Time you lie there", help = "Until you wake up next to a friend by yourself.", unit = "s", default = 30, min = 10, max = 90, step = 5, presets = { 15, 30, 60 } })
number({ tab = FALL, key = "coop_help_for", label = "Time to help somebody up", help = "Seconds next to them.", unit = "s", default = 3, min = 1, max = 10, step = 1, presets = { 1, 3, 5 } })

switch({ tab = FALL, key = "coop_turn", label = "Nobody helps: you turn", help = "The host decides. You hunt your own team until the round is over. Off: you wake up next to a friend instead.", default = true })
number({ tab = FALL, key = "coop_turn_for", label = "Turned for at most", help = "The host decides. Then you are human again, also in the middle of a round.", unit = "s", default = 90, min = 20, max = 300, step = 10, presets = { 45, 90, 180 } })
switch({ tab = TEAM, key = "coop_friendly", label = "Friendly fire", help = "The host decides, for everybody. On: your shots, blows and explosions hurt friends too.", default = false })
number({ tab = TEAM, key = "coop_friendly_harm", label = "Friendly fire damage", help = "The host decides. How much of their health one hit takes. The head counts for more.", unit = "%", default = 10, min = 1, max = 50, step = 1, presets = { 5, 10, 20, 40 } })
switch({ tab = TEAM, key = "coop_points", label = "Points for everybody", help = "The host decides. Every kill pays all of you, with Bob Bucks too. Off: only whoever made it.", default = true })
switch({ tab = TEAM, key = "coop_cans", label = "Cans for everybody", help = "The host decides. One takes a power-up can, and all of you get what is in it.", default = true })
switch({ tab = TEAM, key = "coop_roles", label = "A part in every mode", help = "The host decides. Boards, breath, clues, the bus list: friends do what the mode is about. Off: they only fight.", default = true })
switch({ tab = TEAM, key = "coop_card", label = "The host's scorecard", help = "Shows the round and the goal of the host's game on yours. Off: only your own numbers.", default = true })
switch({ tab = TEAM, key = "coop_tally", label = "Kills of each player", help = "Everybody's kills and headshots beside the scorecard, and the MVP at the end.", default = true })
switch({ tab = TEAM, key = "coop_assists", label = "Assists", help = "The host decides. Whoever hurt a zombie that somebody else finishes gets one.", default = true })
switch({ tab = TEAM, key = "coop_marks", label = "The host's marks on your map", help = "Where the host's game wants you to go.", default = true })
switch({ tab = TEAM, key = "coop_things", label = "What the host builds", help = "Planks, walls and other things a mode puts in the world stand in your game too.", default = true })
switch({ tab = TEAM, key = "coop_powers", label = "Powers of evolved zombies", help = "You see them and they can hurt you, as they do the host. If the game freezes, try without.", default = true })
switch({ tab = CALLS, key = "coop_pings", label = "Marks", help = "Look at a zombie, a can or a place and press the key: all of you see it marked.", default = true })
choice({ tab = CALLS, key = "coop_ping_key", label = "Key to mark", help = "Pick one that you use for nothing else.", default = "B", options = KEYS_FREE })
choice({ tab = CALLS, key = "coop_ping_pad", label = "Mark, controller", help = "Hold LB and press the other one.", default = PADS[2], options = PADS })
number({ tab = CALLS, key = "coop_ping_lasts", label = "A mark stays for", help = "On a zombie it goes along with it, until it falls.", unit = "s", default = 8, min = 3, max = 30, step = 1, presets = { 5, 8, 15, 30 } })
switch({ tab = CALLS, key = "coop_shouts", label = "Quick shouts", help = "Help me, Get in, Run and more. All of you read it, also over your head.", default = true })
choice({ tab = CALLS, key = "coop_shout_key", label = "Key to shout", help = "Press it again at once for the next one. A moment later it is said.", default = "M", options = KEYS_FREE })
choice({ tab = CALLS, key = "coop_shout_pad", label = "Shout, controller", help = "Hold LB and press the other one, again for the next shout.", default = PADS[3], options = PADS })
switch({ tab = HARD, key = "coop_harder", label = "Harder with more of you", help = "The host decides. More zombies, and tougher ones, for each player from the number below on.", default = true })
number({ tab = HARD, key = "coop_harder_from", label = "From how many players", help = "With 3 the third and the fourth count, with 2 the second too.", default = 3, min = 2, max = 4, step = 1, presets = { 2, 3, 4 } })
number({ tab = HARD, key = "coop_harder_many", label = "More zombies", help = "For each of them. Not in Outbreak and Clean-Up Crew, and never above Most at once.", unit = "%", default = 25, min = 0, max = 100, step = 5, presets = { 0, 25, 50, 100 } })
number({ tab = HARD, key = "coop_harder_health", label = "Tougher zombies", help = "More health for each of them. For zombies that turn from now on, in every mode.", unit = "%", default = 20, min = 0, max = 100, step = 5, presets = { 0, 20, 50, 100 } })
switch({ tab = HARD, key = "coop_own_air", label = "Zombies have their own air", help = "The host decides. Zombies together: everybody bites for their own air. Off: friends bite for the host.", default = true })
switch({ tab = CITY, key = "coop_city", label = "Share the city", help = "Friends near the host see the host's people, cars and zombies, not their own. Both need it on.", default = true })
number({ tab = CITY, key = "coop_city_reach", label = "How far around the host", help = "The host decides. Further away a friend has a city of their own again.", unit = "m", default = 100, min = 50, max = 300, step = 10, presets = { 50, 100, 200 } })
number({ tab = CITY, key = "coop_city_zombies", label = "Zombies at most", help = "The host decides. Friends can hit them and get bitten. 0: only the host has zombies.", default = 24, min = 0, max = 40, step = 1, presets = { 0, 12, 24, 40 } })
number({ tab = CITY, key = "coop_city_people", label = "People at most", help = "The host decides. Fewer costs fewer frames.", default = 20, min = 0, max = 30, step = 1, presets = { 8, 20, 30 } })
number({ tab = CITY, key = "coop_city_cars", label = "Vehicles at most", help = "The host decides. Those that somebody drives first, then parked ones.", default = 20, min = 0, max = 30, step = 1, presets = { 6, 12, 20, 30 } })
switch({ tab = CITY, key = "coop_wounds", label = "Wounds as the host has them", help = "Blood, limbs and bellies on zombies like the host's. Not if your Blood is None or Cartoony. Off: your own settings.", default = true })
switch({ tab = CITY, key = "coop_heads", label = "Headshots take heads off", help = "Your own too, so that all of you see the same head go. Off: yours only burst.", default = true })
switch({ tab = CITY, key = "coop_city_ahead", label = "Farther ahead at speed", help = "Driving fast, friends get the traffic far ahead of you, so that it doesn't pop up. Both need it on.", default = true })
switch({ tab = CITY, key = "coop_city_mirror", label = "Test: see the copies yourself", help = "Alone, with the pretend friend here: every copy stands 12 m beside the real one.", default = false })
switch({ tab = SAVED, key = "coop_remember", label = "Remember friends", help = "So you can join each other again without a code. Both need it on. The list stays on your own PC.", default = true })
switch({ tab = SAVED, key = "coop_look", label = "See when friends host", help = "While you play alone, your game asks theirs now and then. Tells you, and then you join from the Co-op page.", default = true })
info({ tab = SAVED, key = "coop_saved", label = "Saved", text = function(): string
    local n = #Friends.list
    return if n == 0 then "Nobody yet. Play together once" elseif not Friends.wanted then n .. ", not used now" else n .. " of " .. Friends.MOST
end })

-- Pressed twice, so that nobody is gone by accident.
local sure, sure_until = "", 0.0
local function is_sure(what: string): boolean
    if sure == what and Link.now < sure_until then
        sure = ""
        return true
    end
    sure, sure_until = what, Link.now + 5
    return false
end
local function asks(what: string): boolean
    return sure == what and Link.now < sure_until
end

choice({ tab = HOSTS, key = "coop_asks", label = "Ask me before somebody joins", help = "New friends: those who come with your code for the first time. Whoever was in this game already comes back without asking.", default = "New friends", options = { "Nobody", "New friends", "Everybody" } })
choice({ tab = HOSTS, key = "coop_let_key", label = "Key to let them in", help = "While somebody waits. With a controller: LB and D-pad up.", default = "PAGEUP", options = { "PAGEUP", "INSERT", "NUMPAD9", "U" } })
for slot = 1, 3 do
    action({
        tab = HOSTS,
        key = "coop_out_" .. slot,
        label = function(): string
            local friend = Link.friends[slot]
            return (if asks("out" .. slot) then "Press again to send out " else "Send out ") .. if friend ~= nil then friend.name else ""
        end,
        help = "Out of your game at once. They come back only when you say yes, whatever is set above.",
        shown = function(): boolean
            return Link.state == "hosting" and not Link.replays and Link.friends[slot] ~= nil
        end,
        run = function()
            if is_sure("out" .. slot) then
                Link.send_out(slot)
            end
        end,
    })
end
info({ tab = HOSTS, key = "coop_outs", label = "Send somebody out", shown = function(): boolean
    return Link.state ~= "hosting" or next(Link.friends) == nil
end, text = function(): string
    return "Nobody is in your game now"
end })
action({ tab = HOSTS, key = "coop_read", label = "Show the note about addresses again", help = "What you can see of each other. It comes once, before your first game together.", run = function()
    knows = false
    first_read(function() end)
end, closes = true })

for i = 1, Friends.MOST do
    action({
        tab = SAVED,
        key = "coop_forget_" .. i,
        label = function(): string
            local f = Friends.list[i]
            return (if f ~= nil and asks(f.id) then "Press again to remove " else "Remove ") .. Friends.called(i)
        end,
        help = "Neither of you can join the other without a new code then. A game that is on goes on.",
        shown = function(): boolean
            return Friends.list[i] ~= nil
        end,
        run = function()
            local f = Friends.list[i]
            if f ~= nil and is_sure(f.id) then
                Friends.forget(f.id)
            end
        end,
    })
end
action({ tab = SAVED, key = "coop_forget_all", label = function(): string
    return if asks("all") then "Press again to remove everybody" else "Remove everybody"
end, shown = function(): boolean
    return #Friends.list > 1
end, run = function()
    if is_sure("all") then
        Friends.forget_all()
    end
end })

switch({ tab = TAPE, key = "coop_record", label = "Record you and friends", help = "At once, into gto-coop-recording.txt beside vise.log. No codes or names.", default = false })
action({
    tab = TAPE,
    key = "coop_replay",
    label = function(): string
        return if mode == "replay" and not off() then "Stop the recording" else "Play the last recording"
    end,
    help = "Friends of that game do the same again, and so do you, as a friend called You. Go to where it was.",
    run = function()
        local on = mode == "replay" and not off()
        leave()
        if not on then
            mode = "replay"
            Link.replay()
        end
    end,
    closes = true,
})
info({ tab = TAPE, key = "coop_tape", label = "Kept", text = function(): string
    return "The last 3 games. A friend's file works too, under the same name"
end })

action({
    tab = MATE,
    key = "coop_practice",
    label = function(): string
        return if mode == "practice" and not off() then "Send the pretend friend home" else "Bring the pretend friend"
    end,
    help = "Nobody real. Goes where you went 4 seconds ago, and goes down after 5 bites. Only on this PC.",
    run = function()
        local on = mode == "practice" and not off()
        leave()
        if not on then
            mode = "practice"
            Link.host(0, name)
        end
    end,
    closes = true,
})
local function mate_here(): boolean
    return mode == "practice" and Link.friends[1] ~= nil
end
choice({ tab = MATE, key = "coop_mate", label = "The pretend friend", help = "Follows you: 4 seconds behind, where zombies hardly get it. Waits: stands where it is.", default = "Follows you", options = { "Follows you", "Waits" } })
action({ tab = MATE, key = "coop_nearly", label = "Pretend friend: meter to 95%", help = "One more bite and it goes down. With Waits it stands still for that.", shown = mate_here, closes = true, run = function()
    if mate_here() then
        local _, health = how_is(Link.friends[1])
        if health > 5 then
            Link.tell(1, "bite " .. health - 5)
        end
    end
end })
action({ tab = MATE, key = "coop_drop", label = "Let the pretend friend go down", help = "At once, to try helping it up.", shown = mate_here, closes = true, run = function()
    if mate_here() then
        Link.tell(1, "bite 100")
    end
end })
choice({ tab = MATE, key = "coop_line", label = "Pretend friend's connection", help = "Poor loses 5% on the way and is 80 ms late, Bad 20% and 200 ms.", default = "Good", options = { "Good", "Poor", "Bad" } })
switch({ tab = MATE, key = "coop_echo", label = "Pretend friend copies you", help = "It aims, shoots, hits, jumps, ducks and drives as you do, to see how that looks.", default = true })
switch({ tab = MATE, key = "coop_hunted", label = "Zombies hunt the pretend friend", help = "Only the pretend one. Real friends are hunted while the city is shared.", default = true })

action({
    tab = BOTS,
    key = "coop_bots",
    label = function(): string
        return if bots then "Send the bots home" else "Bring the bots"
    end,
    help = "They join your game on this PC, without a code. Nobody else can. Also while friends play with you, if there is room.",
    run = function()
        if bots then
            bots = false
            Gto.say("bots", 0)
            if mode == "bots" then
                leave()
            end
            return
        end
        if Link.state ~= "hosting" or mode == "replay" or mode == "practice" then
            leave()
            mode = "bots"
            Link.host(0, name)
        end
        bots = true
        if Link.state == "hosting" then
            Gto.say("bots", cfg.coop_bots_many, cfg.coop_bots_do)
            Gto.say("bots drive", cfg.coop_bots_drive)
        end
    end,
    closes = true,
})
number({ tab = BOTS, key = "coop_bots_many", label = "How many", help = "With you that makes up to 4.", default = 3, min = 1, max = 3, step = 1, presets = { 1, 2, 3 } })
choice({ tab = BOTS, key = "coop_bots_do", label = "What they do", help = "Drive laps and Crash: your last drive, again and again. Drive for a minute first.", default = "All of it in turn", options = BOTS_DO })
choice({ tab = BOTS, key = "coop_bots_drive", label = "Your car drives itself", help = "While the bots are there, with you at the wheel.", default = "Off", options = { "Off", "Calmly", "Fast" } })
action({
    tab = BOTS,
    key = "coop_bots_gun",
    label = "Give me a shotgun",
    help = "To see what your friends see of heads, bellies and chests. Best with \"Rated WTF\".",
    run = function()
        Gto.say("bots gun", 1)
    end,
    closes = true,
})
action({
    tab = BOTS,
    key = "coop_bots_head",
    label = "Shoot the nearest one in the head",
    help = "As if you had hit it. To see heads come off without having to aim.",
    run = function()
        Gto.say("bots head", 1)
    end,
    closes = true,
})
action({
    tab = BOTS,
    key = "coop_replay_friend",
    label = function(): string
        return if mode == "replay" and not off() then "Stop the recording" else "Last recording, as your friend saw it"
    end,
    help = "A game you hosted, shown the way a friend's PC got it. Go to where it was, and look at your zombies and cars.",
    run = function()
        local on = mode == "replay" and not off()
        leave()
        if not on then
            mode = "replay"
            Link.replay(true)
        end
    end,
    closes = true,
})

-- Brings everything in line with the settings.
local function use()
    Link.again, Link.short = cfg.coop_again, cfg.coop_digits
    Link.stay(cfg.coop_stay)
    Link.ask_first(WHOM[cfg.coop_asks] or 1)
    Link.record(cfg.coop_record)
    if Friends.wanted ~= cfg.coop_remember then
        Friends.wanted = cfg.coop_remember
        Friends.use()
    end
    Gto.say("bodies", {
        how = HOW[cfg.coop_how] or "Nudge",
        behind = cfg.coop_behind / 1000,
        starts = cfg.coop_starts,
        hunted = cfg.coop_hunted and mode == "practice",
        help_for = cfg.coop_help_for,
        down = cfg.coop_down,
        down_for = cfg.coop_down_for,
        bars = cfg.coop_bars,
        cars = cfg.coop_cars,
        looks = if mode == "guest" then cfg.coop_dress_in else cfg.coop_dress,
        air = cfg.coop_air,
        damage = cfg.coop_damage,
        wheels = cfg.coop_wheels,
        lights = cfg.coop_lights,
        sharp = cfg.coop_sharp,
        trailers = cfg.coop_trailers,
        now = cfg.coop_now,
        fists = cfg.coop_fists,
        throws = cfg.coop_throws,
        pace = cfg.coop_pace,
        moves = cfg.coop_moves,
        gaits = cfg.coop_gaits,
        own_gun = cfg.coop_own_gun,
        echo = cfg.coop_echo and mode == "practice",
        moves_echo = cfg.coop_echo and mode == "practice",
        sky = cfg.coop_sky,
        blasts = cfg.coop_blasts,
        clothes = cfg.coop_clothes,
        city = cfg.coop_city,
        city_people = cfg.coop_city_people,
        city_cars = cfg.coop_city_cars,
        city_zombies = cfg.coop_city_zombies,
        city_reach = cfg.coop_city_reach,
        city_ahead = cfg.coop_city_ahead,
        city_often = cfg.coop_often,
        city_holds = cfg.coop_holds,
        city_mirror = cfg.coop_city_mirror and mode == "practice",
        city_real = mode == "host" or mode == "bots",
        wounds = cfg.coop_wounds,
        heads = cfg.coop_heads,
        pings = cfg.coop_pings,
        ping_key = cfg.coop_ping_key,
        ping_lasts = cfg.coop_ping_lasts,
        shouts = cfg.coop_shouts,
        shout_key = cfg.coop_shout_key,
        ping_pad = cfg.coop_ping_pad,
        shout_pad = cfg.coop_shout_pad,
        let_key = cfg.coop_let_key,
        turn = cfg.coop_turn,
        turn_for = cfg.coop_turn_for,
        assists = cfg.coop_assists,
        harder = cfg.coop_harder,
        harder_from = cfg.coop_harder_from,
        harder_many = cfg.coop_harder_many,
        harder_health = cfg.coop_harder_health,
        friendly = cfg.coop_friendly,
        friendly_harm = cfg.coop_friendly_harm,
        points_all = cfg.coop_points,
        cans_all = cfg.coop_cans,
        host_card = cfg.coop_card,
        tally = cfg.coop_tally,
        marks_all = cfg.coop_marks,
        powers = cfg.coop_powers,
        things = cfg.coop_things,
        roles = cfg.coop_roles,
        own_air = cfg.coop_own_air,
        ammo = cfg.coop_ammo,
        reloads = cfg.coop_reloads,
    })
    if Link.is_on() then
        if mode == "practice" then
            Link.mate_waits(cfg.coop_mate == "Waits")
        end
        local line = if mode == "practice" then LINES[cfg.coop_line] or LINES.Good else LINES.Good
        Link.spoil(line[1], line[2])
        if bots then
            Gto.say("bots", cfg.coop_bots_many, cfg.coop_bots_do)
            Gto.say("bots drive", cfg.coop_bots_drive)
        end
    end
end

-- How things look now. Only what has changed is sent.
local sent: { [string]: string } = {}
local next_look = 0.0
local function send_looks(all: boolean?)
    local looks, many = {}, 0
    for _, item in items do
        local label = if type(item.label) == "function" then item.label() else item.label
        local text = if item.text ~= nil then item.text() else ""
        local shown = item.shown == nil or item.shown()
        local whole = label .. "|" .. text .. "|" .. tostring(shown)
        if all or sent[item.key] ~= whole then
            sent[item.key] = whole
            looks[item.key] = { label = label, text = text, shown = shown }
            many += 1
            if many == LOOKS_AT_ONCE then -- VISE takes only so much in one go
                Gto.say("looks", looks)
                looks, many = {}, 0
            end
        end
    end
    if many > 0 then
        Gto.say("looks", looks)
    end
end

-- Whether `text`, such as "v1.8.0-alpha", is a later release than ours.
local function is_newer(text: string): boolean
    local ours, theirs = string.split(Version.public, "."), string.match(text, "^v?(%d+%.%d+[%.%d]*)")
    if theirs == nil then
        return false
    end
    for i, part in string.split(theirs :: string, ".") do
        local a, b = tonumber(part) or 0, tonumber(ours[i]) or 0
        if a ~= b then
            return a > b
        end
    end
    return false
end

local next_ask, played = 0.0, 0.0
local asked_newest, looked = false, false
local function look_around(step: number)
    if not Gto.fits then
        return
    end
    played += step
    if cfg.coop_newest and not asked_newest and played > NEWEST_AFTER then
        asked_newest = true
        Link.ask_newest()
    end
    local wanted = cfg.coop_look and Friends.wanted and off()
    if not wanted then
        if looked and off() then
            Link.look()
        end
        looked, next_ask = false, math.max(next_ask, Link.now + 5)
        return
    end
    if Link.now >= next_ask then
        next_ask = Link.now + if played > 900 then LOOKS_FOR * 3 else LOOKS_FOR
        for i, f in Friends.list do
            if f.code ~= "" then
                looked = true
                Link.look(i, f.code)
            end
        end
    end
end
Link.on("newest", function(text: string)
    Host.log(if text == "-" then "GitHub did not say which version is the newest" else "the newest version is " .. text .. ", this belongs to " .. Version.public)
    if cfg.coop_newest and is_newer(text) then
        newest = string.gsub(text, "^v", "")
        Gto.say("say", "Version " .. newest .. " of Grand Theft Oxygen is out. You find it where you got this one")
    end
end)
Link.on("hosts", function(which: number, version: string)
    local f = Friends.list[which]
    if f == nil or not cfg.coop_look then
        return
    end
    seen[f.id] = Link.now + SEEN_FOR
    if not told_of[f.id] then
        told_of[f.id] = true
        local fits = version == string.format("%d%s", Version.number, Version.letter)
        Host.log("a saved friend hosts now" .. if fits then "" else ", with version " .. version)
        Gto.say("say", Friends.called(which) .. (if fits then " is hosting. Join: END, Play, Co-op" else " is hosting, but with version " .. version .. ". You both need the same one"))
    end
end)

function Pages.tick(step: number)
    look_around(step)
    for id in told_of do
        if (seen[id] or 0) < Link.now and off() then
            told_of[id] = nil
        end
    end
    if hosting() and made ~= LAN and Link.invites and not warned then
        waited += step
        if next(Link.friends) ~= nil then
            warned = true
        elseif waited > NOBODY_AFTER then
            warned = true
            Gto.say("warn", if Link.digits ~= "" then "Nobody is in yet. Your code is " .. Link.digits .. ". If it doesn't work: END, Play, Co-op, Connection help, Copy the invite code again" elseif Link.has_digits() then "Nobody is in yet. Can't they get in? END, Play, Co-op: Get 7 digits. That needs no open port" else "Nobody is in yet. Is UDP port " .. cfg.coop_port .. " open in your router, to this PC? See END, Play, Co-op, Connection help")
        end
    end
    next_look -= step
    if Gto.fits and next_look <= 0 then
        next_look = LOOK_EVERY
        send_looks()
    end
end

Gto.on("pages", function()
    local list = {}
    for _, item in items do
        local plain = {}
        for key, value in item :: any do
            if type(value) ~= "function" then
                plain[key] = value
            end
        end
        table.insert(list, plain)
    end
    send_looks(true)
    for i = 1, #list, AT_ONCE do
        Gto.say("pages", table.move(list, i, math.min(i + AT_ONCE - 1, #list), 1, {}), i + AT_ONCE > #list)
    end
    use()
end)
Gto.on("set", function(key: string, value: any)
    if by_key[key] ~= nil and type(value) == type(by_key[key].default) then
        cfg[key] = value
        use()
    end
end)
Gto.on("press", function(key: string)
    local item = by_key[key]
    if item ~= nil and item.run ~= nil then
        item.run()
        next_look = 0
    end
end)
local function call_me(text: string)
    name = text
    Host.save("coop_name", name)
    Gto.say("say", "Your friends will see you as " .. name)
end
Gto.on("typed", function(key: string, text: any)
    if key == "coop_type" and type(text) == "string" and off() then
        local code = string.gsub(text, "[^%w%-]", "")
        if code ~= "" then
            first_read(function()
            mode = "guest"
            Link.join(if string.match(code, "^%d%d%d%-?%d%d%d%d$") ~= nil then (string.gsub(code, "-", "")) else code, name)
            end)
        end
        return
    elseif key == "coop_type" then
        Gto.say("warn", "This VISE has nothing to type with. Copy the code and pick: Join with the code you copied")
        return
    elseif key ~= "coop_name" then
        return
    elseif type(text) ~= "string" then
        Gto.say("warn", "This VISE has nothing to type with. Copy a name, then Recordings and more: Use a name you copied")
        return
    end
    local plain = string.match(string.gsub(string.gsub(text, "[^ -~]", ""), '["\\]', ""), "^%s*(.-)%s*$") :: string
    if plain ~= "" then
        call_me(string.sub(plain, 1, LONGEST))
    end
end)
Gto.on("answer", function(about: string, yes: any)
    local go = goes_on
    goes_on = nil
    if about == ABOUT and yes == true and go ~= nil then
        knows = true
        Host.save("coop_knows", true)
        go()
    end
end)
local function say_door()
    Gto.say("door", if Link.doors[1] ~= nil then Link.doors[1].name else "", math.max(0, #Link.doors - 1))
end
Link.on("waits", say_door)
Link.on("went", say_door)
Link.on("held", function()
    Gto.say("say", "The host is asked whether you may come in. Wait here")
end)
Gto.on("share", Link.share)
Gto.on("tell", function(slot: number, text: string)
    Link.tell(if slot >= 0 then slot else nil, text)
end)
Gto.on("leave", leave)
Gto.on("bot", Link.bot)
Link.on("bot", function(which: number, text: string)
    Gto.say("bot", which, text)
end)

Friends.on_saved = function(friend: string)
    Gto.say("say", friend .. " is saved. Next time you can join without a code")
end
Link.on("event", function(slot: number, text: string)
    if not Friends.hear(slot, text) then
        Gto.say("fire", "event", slot, text)
    end
end)
for _, what in { "joined", "left", "state" } do
    Link.on(what, function(...: any)
        Gto.say("fire", what, ...)
    end)
end
Link.on("ready", function()
    Gto.say("is", Link.state, Link.slot)
    use()
    if mode == "host" then
        Friends.use()
    end
    if mode == "practice" then
        Link.practice()
    elseif mode == "bots" then
        Gto.say("say", "The bots are on their way")
    elseif mode == "replay" then
        Gto.say("say", "The recording plays. Your friends of that game are on the map")
    elseif mode == "guest" then
        Gto.say("say", if cfg.coop_starts then "You are in. Taking you to the host" else "You are in. END, Play, Co-op: Go to your friend")
    elseif made == LAN then
        Link.invites = true
        Host.log("the code is for the same house only")
        Link.copy()
    elseif made == CLOUD and Link.has_digits() then
        Link.short_code()
    else
        made = ONLINE
        Link.open(cfg.coop_auto)
    end
end)
Link.on("lost", function()
    Gto.say("is", "off", 0)
    Gto.say("warn", "The connection dropped. Looking for the game again")
end)
Link.on("around", function()
    Gto.say("say", "Code copied, for friends only. If they send a reply code, copy it. Then END, Play, Co-op: Use the reply code")
end)
Link.on("reply", function()
    Gto.say("say", "Not in after some seconds? Send your friend the reply code. It is copied. Then wait here")
end)
Link.on("knocks", function()
    Gto.say("say", "Letting your friend in. This takes a few seconds")
end)
Link.on("no reply", function()
    Gto.say("warn", "What you copied has no reply code for this game in it")
end)
Link.on("copied", function()
    if long then
        long = false
        Gto.say("say", "Invite code copied. Send it only to a friend you trust")
    elseif Link.digits ~= "" then
        Gto.say("say", "Your code is " .. Link.digits .. ". It is copied too. Only for friends you trust")
    elseif made == LAN then
        Gto.say("say", ONLY_HOUSE)
    elseif made == CLOUD then
        return -- the normal code, on the way to the digits
    else
        Gto.say("say", "Invite code copied. Send it only to a friend you trust. They copy it and press Join")
    end
end)
Link.on("no digits", function()
    if made == CLOUD and hosting() and next(Link.friends) == nil then
        made = ONLINE
        Gto.say("warn", "Cloudflare gives no digits now. You get the normal invite code. It needs the open port in your router")
        Link.open(cfg.coop_auto)
        return
    end
    Gto.say("warn", "The meeting server gives no digits now. Use the invite code, and open the port")
end)
Link.on("trying", function()
    Gto.say("say", "Looking for your friend's game")
end)
Link.on("closed", function(why: string)
    Gto.say("warn", why)
end)
Link.on("named", function(text: string)
    if text == "?" or text == "" then
        Gto.say("warn", "Nothing is copied that could be a name")
        return
    end
    call_me(text)
end)
Link.on("over", function(why: string)
    mode, bots = "", false
    Gto.say("is", "off", 0)
    if why ~= "left" then
        Gto.say("warn", why)
    end
end)

return Pages
