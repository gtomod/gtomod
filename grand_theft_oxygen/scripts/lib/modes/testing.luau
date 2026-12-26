-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Testing: pick an evolved zombie, or any other character of ours, and it appears in front of you. See each of
-- them in all three looks, try every power on people or zombies, and find out whether its character is really in the
-- game. Nothing in here counts for scores.

local Blood = require("@/core/blood")
local BigForm = require("@/core/joined")("core/big_form")
local Bob = require("@/bob")
local Colors = require("@/core/colors")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local PatientZero = require("@/patient_zero") :: any
local Scientist = require("@/scientist")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
local Skins = require("@/core/skins")
local Spots = require("@/core/joined_2")("core/spots")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Stage = require("@/ui/stage")
local UseKey = require("@/core/joined_2")("core/use_key")
local Wear = require("@/core/joined_2")("core/wear")
local Zombies = require("@/core/zombies")

local TAB = "Testing"
local ALL = "All of them"
local OWN = "Its own"
local CARTOONY, BASE, GRUESOME, EVERY_LOOK = "Cartoony", "Base", "Gruesome", "All three"
local COLORS_AHEAD, COLORS_BESIDE = 6.0, 1.4 -- metres: how far the colored ones are from you, and from each other
local COLORS_STAY = 120.0 -- seconds they stand still
local AHEAD = 5.0 -- metres in front of you
local BESIDE = 1.7 -- metres between two in a row
local ROW = 5 -- in one row
local BEHIND = 2.5 -- metres between rows
local BIG_ONE = PatientZero.big.name -- needs more room than the others
local BIG_AHEAD, BIG_BESIDE = 16.0, 7.0
local EVERY = 0.7 -- seconds between two arrivals
local GIVES_UP = 10.0 -- seconds for one to arrive
local TRIES = 3
local SKIN_COMES, SKIN_IS_ON = "no skin yet", "bloody skin" -- for a runner who keeps their own body
local MOST_AT_ONCE = 8 -- with more, the game had no room for some of them
local HELPERS = 4 -- people or zombies brought in to use a power on
local PEOPLE_AT = 2.5 -- metres in front of the zombie
local ZOMBIES_AT = 5.0
local HELPER_AIR = 60.0 -- seconds; so that you can see Viv's dust stop the count
local WAITS_FOR_HELPERS = 8.0
local BUSY = 5.0 -- seconds a power takes at most
local HOLD_EVERY = 3.0
local FOREVER = 1e7
local LABELS = 6 -- the closest ones, because the game draws only so many letters
local LABEL_FROM = 30.0 -- metres
local PEOPLE = { "a_m_x_aa_tourist_casual_xxl_low_00", "a_f_x_aa_tourist_casual_xxl_low_00", "a_m_x_aa_golfer_sport_mixed_mid_00", "a_f_x_aa_golfer_sport_mixed_mid_00" }

local cfg = Settings.values
local kit = Host.screens

-- Who there is to look at: the kinds, and the characters that are otherwise only met in a mode.
local cast: { Kinds.Kind } = table.clone(Kinds.list)
for _, entry in { PatientZero, PatientZero.big, { name = Bob.name }, { name = Scientist.name } } :: { any } do
    table.insert(cast, Kinds.make(entry))
end
for _, runner in Kinds.runners do
    table.insert(cast, runner)
end
local names = {}
for _, kind in cast do
    table.insert(names, kind.name)
end
table.insert(names, ALL)

local powers: { [string]: { name: string, needs: string } } = {} -- by label
local label_of: { [string]: string } = {}
local power_names = { OWN }
do
    local fine, list = pcall(require, "@/powers")
    for _, entry in if fine and type(list) == "table" then list :: any else {} do
        local loaded, power = pcall(entry.load)
        if loaded and type(power) == "table" and type(power.label) == "string" then
            powers[power.label] = { name = entry.name, needs = power.needs or "people" }
            label_of[entry.name] = power.label
            table.insert(power_names, power.label)
        end
    end
end

type Shown = {
    kind: Kinds.Kind, -- a copy that knows only the one look
    look: string,
    x: number,
    y: number,
    z: number,
    heading: number,
    zombie: Zombies.Zombie?,
    state: string, -- "coming", "changing", "our model", "costume", "no skin yet", "bloody skin" or "failed"
    sent_at: number,
    tries: number,
    held_at: number,
    held_ped: string?,
    before: string?, -- the body it had when it started to grow
    fight: boolean, -- loose, and as tough as in the hunt
}

local shown: { Shown } = {}
local queue: { Shown } = {}
local people: { string } = {}
local others: { [Zombies.Zombie]: boolean } = {} -- the plain ones a power is tried on
local next_at = 0.0
local round = 0 -- goes up when everything is cleared, so that late arrivals are sent away
local next_one = 1
local busy_until = 0.0
local pending: { shown: Shown, needs: string, wanted: number, at: number }? = nil
local want_show, want_next, want_clear, want_power, want_boss, want_colors, want_bats, want_rot, want_blood, want_parts, want_grabs = false, false, false, false, false, false, false, false, false, false, false
local OVERHEAD = 1.05 -- metres from the middle of a body to its name
local LABEL_TOP = 78 -- names stay this far below the top of the screen
local bats: { [Zombies.Zombie]: string } = {} -- those with a name of their own, as in "Try melee on them"
local PARTS_AFTER = 2.0 -- seconds
local parts: { { zombie: Zombies.Zombie, part: any, at: number } } = {} -- of the blood, still to be shown
type Pair = { name: string, how: string, close: boolean, zombie: Zombies.Zombie?, ped: string?, x: number, y: number, z: number, fx: number, fy: number, next: number }
local pairs_shown: { Pair } = {} -- "Show the grabs"
local PAIRS_AHEAD, PAIRS_BESIDE = 5.0, 2.2 -- metres
local PAIR_APART = 1.3 -- metres between the two before it grabs
local PAIR_RESTS = 1.5 -- seconds from one grab to the next
local PAIR_BITES = 2
local GROUP_PEOPLE = 0x02B8FA80 -- the game's CIVMALE
local labels: { { x: number, y: number, name: string, about: string, good: boolean } } = {}
local spawner = Host.new_spawner()

local rules: { [string]: any } = {}
local Mode: any = { rules = rules, alone = true }

local function set_rules()
    rules.limit_on = false
    rules.police_come = false
    rules.turn_percent = if cfg.test_turn then 100 else 0
    rules.evolve_seconds = 0
    rules.air_seconds = if cfg.test_no_air then FOREVER else nil
    rules.bite_damage = if cfg.test_harmless then 0 else nil
    rules.harmless = cfg.test_harmless
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end

-- Does something in here, after starting the mode if it is not on.
local function ask(what: () -> ()): () -> ()
    return function()
        what()
        if not running() then
            Outbreak.play("Testing")
        end
    end
end

Settings.choice({ tab = TAB, key = "test_who", label = "Zombie", help = "Who appears. All of them come eight at a time: Show it again brings the next ones.", default = names[1], options = names })
Settings.choice({ tab = TAB, key = "test_look", label = "In which look", help = "In Gruesome they all become runners. Bob, Dr. Gale Force and Patient Zero stay as in Base.", default = EVERY_LOOK, options = { EVERY_LOOK, CARTOONY, BASE, GRUESOME }, renamed = { Realistic = BASE, Both = EVERY_LOOK } })
Settings.action({
    tab = TAB,
    key = "test_show",
    label = "Show it",
    help = "It appears in front of you. What was there before goes away.",
    run = ask(function()
        want_show = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_next",
    label = "Show the next one",
    help = "Goes through all of them, one after the other. The key for Do it, under Keys, does the same.",
    run = ask(function()
        want_next = true
    end),
    closes = true,
})
Settings.choice({ tab = TAB, key = "test_power", label = "Power", help = "Its own, or any other one.", default = OWN, options = power_names })
Settings.action({
    tab = TAB,
    key = "test_use_power",
    label = "Test the power",
    help = "The closest one uses it. People or zombies to use it on come first. The key for Your power, under Keys, does the same.",
    run = ask(function()
        want_power = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_boss",
    label = "Fight Patient Zero",
    help = "He comes alone. Your first hit makes him grow, as at the end of the hunt. How tough he is, is under Hunt.",
    run = ask(function()
        want_boss = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_colors",
    label = "Show the colors",
    help = "One of each, side by side. Keep them still off lets them show their tricks.",
    run = ask(function()
        want_colors = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_rot",
    label = "Show rotten skin",
    help = "Four pale ones that walk. Their skin takes a few seconds. The bloody runners are under Zombie.",
    run = ask(function()
        want_rot = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_bats",
    label = "Try melee on them",
    help = "Four that stand still, with a name each. Swing at every one of them and say which ones you can hit.",
    run = ask(function()
        want_bats = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_blood",
    label = "Show the blood",
    help = "Four that stand still, one for each amount. Shoot them, hit them, and say which you like.",
    run = ask(function()
        want_blood = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_blood_parts",
    label = "Show its parts",
    help = "Six that stand still, each with one thing the game can do. Say which numbers look bloody.",
    run = ask(function()
        want_parts = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_grabs",
    label = "Show the grabs",
    help = "Five pairs, each with its own way to grab. Say which you like, then pick it under Difficulty, Grabs.",
    run = ask(function()
        want_grabs = true
    end),
    closes = true,
})
Settings.number({ tab = TAB, key = "test_size", label = "How big he gets", help = "The same as under Hunt. Times the size of a normal zombie.", unit = "x", default = 4, min = 3, max = 5, step = 1, presets = { 3, 4, 5 } })
for from, to in { test_size = "hunt_size", hunt_size = "test_size" } do
    Settings.on_change(from, function(size)
        if cfg[to] ~= size then
            Settings.set(to, size)
        end
    end)
end
Settings.switch({ tab = TAB, key = "test_helpers", label = "Bring someone to use it on", help = "People, or plain zombies for Viv and Wendy. Off aims it at you.", default = true })
Settings.switch({ tab = TAB, key = "test_freeze", label = "Keep them still", help = "For a good look, or a screenshot. Off lets them loose.", default = true })
Settings.switch({ tab = TAB, key = "test_no_air", label = "Air does not kill them", help = "", default = true })
Settings.switch({ tab = TAB, key = "test_harmless", label = "They can't hurt you", help = "Bites and powers do no damage to you. Being knocked over still can.", default = true })
Settings.switch({ tab = TAB, key = "test_turn", label = "Victims can turn", help = "Whoever they bite to death becomes a zombie. Switch off Keep them still for this.", default = false })
Settings.switch({ tab = TAB, key = "test_labels", label = "Names over their heads", help = "Green means our own character, yellow the costume.", default = true })
Settings.action({
    tab = TAB,
    key = "test_clear",
    label = "Clear everything",
    help = "Takes them all away and stays in the testing mode.",
    run = function()
        want_clear = true
    end,
    closes = true,
})

local function in_game(model: string): boolean
    return Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true
end

for i, kind in cast do
    Settings.info({
        tab = TAB,
        key = "test_has_" .. i,
        label = kind.name,
        help = "Whether this character is in your game. The characters setup adds them.",
        has_help = true,
        text = function(): string
            if Kinds.keeps_body(kind) then -- an ordinary person, who only needs the skin
                return if in_game("gto_skin_rot_bright_" .. (if kind.woman then "woman" else "man")) then "skin in the game" else "skin not added"
            end
            local cartoony, realistic = in_game(kind.model), in_game(kind.realistic)
            return if cartoony and realistic then "in the game" elseif cartoony then "only Cartoony" elseif realistic then "only Base" else "not added"
        end,
    })
end

-- Coming and going ---------------------------------------------------------------------------------------

local function remove_helpers()
    for zombie in table.clone(others) do
        Zombies.remove(zombie)
    end
    table.clear(others)
    for _, ped in people do
        Zombies.remove_target(ped)
        Game.delete_ped(ped)
    end
    table.clear(people)
    table.clear(pairs_shown)
end

local function clear()
    round += 1
    remove_helpers()
    for _, s in shown do
        if s.zombie ~= nil then
            Zombies.remove(s.zombie)
        end
    end
    for _, zombie in table.clone(Zombies.list) do
        Zombies.remove(zombie)
    end
    table.clear(shown)
    table.clear(queue)
    table.clear(labels)
    table.clear(bats)
    table.clear(parts)
    pending, busy_until = nil, 0.0
    spawner:cleanup("delete")
end

-- Only the one look, so that a missing character is not covered up by the other one.
local function in_look(kind: Kinds.Kind, look: string): Kinds.Kind
    local one = table.clone(kind)
    one.model = if look == BASE then kind.realistic else kind.model
    one.realistic = one.model
    return one
end

local function height_at(x: number, y: number, z: number): number
    local ground = Spots.under(x, y, z + 1.5)
    return if ground ~= nil and math.abs(ground - z) < 4 then ground + 1 else z
end

function Events.on_trouble()
    if Settings.values.testing_tools then
        Notices.say("Something in the mod failed. Look for PROBLEM in vise.log")
    end
end

local page = 1 -- which eight of a long line-up come next

-- What to line up for these. In the Gruesome look the kinds have no model of their own, but become a runner, and each
-- runner is there once. The special ones have no gruesome form at all.
local function looks_of(who: { Kinds.Kind }, look: string): { { kind: Kinds.Kind, look: string } }
    local list = {}
    local runners: { [string]: boolean } = {}
    for _, kind in who do
        local evolves = table.find(Kinds.list, kind) ~= nil
        if not kind.gruesome then
            for _, one in if look == EVERY_LOOK then { CARTOONY, BASE } elseif look ~= GRUESOME then { look } elseif evolves then {} else { BASE } do
                table.insert(list, { kind = in_look(kind, one), look = one })
            end
        end
        local runner = if kind.gruesome then kind elseif evolves and (look == EVERY_LOOK or look == GRUESOME) then Kinds.runner(kind.woman) else nil
        if runner ~= nil and not runners[runner.name] then
            runners[runner.name] = true
            table.insert(list, { kind = in_look(runner, GRUESOME), look = GRUESOME })
        end
    end
    return list
end

-- Lines up these in front of you, facing you.
local function show(player: string, who: { Kinds.Kind }, look: string, fight: boolean?)
    clear()
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
    local fx, fy = -math.sin(heading), math.cos(heading)
    local list = looks_of(who, look)
    if #list > MOST_AT_ONCE then
        local first = if (page - 1) * MOST_AT_ONCE < #list then (page - 1) * MOST_AT_ONCE + 1 else 1
        local last = math.min(#list, first + MOST_AT_ONCE - 1)
        page = first // MOST_AT_ONCE + 2
        Notices.say(string.format("%d to %d of %d. Show it again for the next ones", first, last, #list))
        list = table.move(list, first, last, 1, {})
    end
    for i, entry in list do
        local row, place = (i - 1) // ROW, (i - 1) % ROW
        local in_row = math.min(ROW, #list - row * ROW)
        local ahead = AHEAD + row * BEHIND
        local side = (place - (in_row - 1) / 2) * BESIDE + (if row % 2 == 1 then BESIDE / 2 else 0)
        if entry.kind.name == BIG_ONE then
            ahead = BIG_AHEAD
            side = if look ~= EVERY_LOOK then 0 elseif entry.look == CARTOONY then -BIG_BESIDE / 2 else BIG_BESIDE / 2
        end
        local sx, sy = x + fx * ahead + fy * side, y + fy * ahead - fx * side
        local s: Shown = {
            kind = entry.kind,
            look = entry.look,
            x = sx,
            y = sy,
            z = height_at(sx, sy, z),
            heading = math.atan2(-(x - sx), y - sy),
            zombie = nil,
            state = "coming",
            sent_at = 0,
            tries = 0,
            held_at = -100,
            held_ped = nil,
            before = nil,
            fight = fight == true,
        }
        table.insert(shown, s)
        table.insert(queue, s)
    end
    next_at = Game.now
end

local function find_kind(name: string): (Kinds.Kind?, number)
    for i, kind in cast do
        if kind.name == name then
            return kind, i
        end
    end
    return nil, 0
end

local function show_picked(player: string)
    local kind, at = find_kind(cfg.test_who)
    if kind ~= nil then
        next_one = at % #cast + 1
        page = 1
        show(player, { kind }, cfg.test_look)
        Notices.say(kind.name .. " is on the way")
    else
        show(player, cast, cfg.test_look)
    end
end

local function show_next(player: string)
    local kind = cast[next_one]
    Notices.say(string.format("%d of %d: %s", next_one, #cast, kind.name))
    next_one = next_one % #cast + 1
    show(player, { kind }, cfg.test_look)
end

-- One of him only: the picked look, or Cartoony when it says all three.
local function show_boss(player: string)
    local zero = find_kind(PatientZero.name) :: Kinds.Kind
    show(player, { zero }, if cfg.test_look == BASE then BASE else CARTOONY, true)
    Notices.say("Patient Zero is on the way. Hit him")
end

-- Zombies side by side, each made different by its `change`.
local function line_up(player: string, all: { { name: string, change: (Zombies.Zombie) -> () } }, still: boolean, gruesome: boolean?)
    clear()
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
    local fx, fy = -math.sin(heading), math.cos(heading)
    local this_round = round
    for i, one in all do
        local side = (i - (#all + 1) / 2) * COLORS_BESIDE
        local sx, sy = x + fx * COLORS_AHEAD + fy * side, y + fy * COLORS_AHEAD - fx * side
        Zombies.spawn(sx, sy, height_at(sx, sy, z), function(zombie)
            if zombie == nil then
                Host.problem("test: the one for " .. one.name .. " could not appear")
            elseif this_round ~= round or not running() then
                Zombies.remove(zombie)
            else
                others[zombie] = true
                one.change(zombie)
                Host.log("test: " .. one.name)
                if still then
                    Zombies.hold(zombie, COLORS_STAY)
                    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", zombie.ped, math.atan2(-(x - sx), y - sy))
                end
            end
        end, gruesome == true)
    end
    local names = {}
    for _, one in all do
        table.insert(names, one.name)
    end
    Notices.say("From the left: " .. table.concat(names, ", "))
end

local function show_colors(player: string)
    local all = {}
    for _, color in Colors.list do
        table.insert(all, {
            name = color.name,
            change = function(zombie)
                Colors.give(zombie, color)
                if cfg.test_freeze then
                    zombie.hidden = false -- or there would be nothing to see
                end
            end,
        })
    end
    line_up(player, all, cfg.test_freeze)
end

local function show_rot(player: string)
    local one = { name = "rotten", change = Zombies.make_gruesome }
    line_up(player, { one, one, one, one }, cfg.test_freeze, true)
end

-- Why you can or can't swing at a zombie: each of these differs in one thing from what zombies are now.
local function show_bats(player: string)
    local function named(name: string, change: (Zombies.Zombie) -> ()): any
        return {
            name = name,
            change = function(zombie)
                bats[zombie] = name
                change(zombie)
            end,
        }
    end
    line_up(player, {
        named("1 as now", function() end),
        named("2 as in 19", function(zombie)
            Zombies.can_melee(zombie.ped, false)
        end),
        named("3 not hated", function(zombie)
            Game.call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", zombie.ped, GROUP_PEOPLE)
        end),
        named("4 no shield", function(zombie)
            Game.call("ENTITY::SET_ENTITY_PROOFS", "h,u32,b->", zombie.ped, 0, false)
        end),
    }, true)
end

-- One for each amount of blood, to shoot at.
local function show_blood(player: string)
    local all = {}
    for _, level in Blood.levels do
        table.insert(all, {
            name = level,
            change = function(zombie)
                bats[zombie] = level
                Blood.show_as(zombie, level)
            end,
        })
    end
    line_up(player, all, true)
end

-- One for each thing that makes it up. They get it a moment later, when their clothes are on.
local function show_parts(player: string)
    local all = {}
    for _, part in Blood.parts do
        table.insert(all, {
            name = part.name,
            change = function(zombie)
                bats[zombie] = part.name
                table.insert(parts, { zombie = zombie, part = part, at = Game.now + PARTS_AFTER })
            end,
        })
    end
    line_up(player, all, true)
end

-- Every way to grab, over and over, seen from the side. Nobody dies of it.
local function show_grabs(player: string)
    clear()
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
    local fx, fy = -math.sin(heading), math.cos(heading)
    local this_round = round
    local ways = { { "1 wrestle", "Wrestle", false }, { "2 from behind", "From behind", false }, { "3 arms out", "Arms out", false }, { "4 wrestle, closer", "Wrestle", true }, { "5 the game's own", "The game's own", false } }
    for i, way in ways do
        local side = (i - (#ways + 1) / 2) * PAIRS_BESIDE
        local sx, sy = x + fx * PAIRS_AHEAD + fy * side, y + fy * PAIRS_AHEAD - fx * side
        local ground = height_at(sx, sy, z)
        local pair: Pair = { name = way[1] :: string, how = way[2] :: string, close = way[3] :: boolean, zombie = nil, ped = nil, x = sx, y = sy, z = ground, fx = fy, fy = -fx, next = 0 }
        table.insert(pairs_shown, pair)
        Zombies.spawn(sx - pair.fx * PAIR_APART / 2, sy - pair.fy * PAIR_APART / 2, ground, function(zombie)
            if zombie == nil then
                Host.problem("test: the one for " .. pair.name .. " could not appear")
            elseif this_round ~= round or not running() then
                Zombies.remove(zombie)
            else
                others[zombie] = true
                bats[zombie] = pair.name
                pair.zombie = zombie
                pair.next = Game.now + PAIR_RESTS * 2
                Zombies.hold(zombie, COLORS_STAY * 10)
            end
        end)
        spawner:spawn_async({ model = PEOPLE[(i - 1) % #PEOPLE + 1], x = sx + pair.fx * PAIR_APART / 2, y = sy + pair.fy * PAIR_APART / 2, z = ground, behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
            if ped == nil then
                Host.log("test: nobody came to be grabbed: " .. tostring(problem))
                return
            end
            spawner:untrack(ped)
            if this_round ~= round or not running() then
                Game.delete_ped(ped)
                return
            end
            table.insert(people, ped)
            Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
            pair.ped = ped
        end)
    end
    Notices.say("From the left: 1 wrestle, 2 from behind, 3 arms out, 4 closer, 5 the game's own")
end

local function keep_grabbing(pair: Pair)
    local zombie, ped = pair.zombie, pair.ped
    if zombie == nil or ped == nil or Grab.is_holding(zombie.ped) or not Game.exists(zombie.ped) or not Game.exists(ped) or Game.dead(ped) or Game.dead(zombie.ped) then
        return
    end
    local before = pair.next - Game.now
    if before > 0 then
        return
    elseif pair.next > 0 then -- back to where they began, and a moment to see them apart
        pair.next = 0
        for _, one in { { zombie.ped, -1 }, { ped, 1 } } do
            local who, way = one[1] :: string, one[2] :: number
            local _, _, now_z = Game.position(who)
            Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", who, true)
            Game.call("TASK::TASK_STAND_STILL", "h,i32->", who, -1)
            Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", who, pair.x + pair.fx * way * PAIR_APART / 2, pair.y + pair.fy * way * PAIR_APART / 2, now_z, false, false, false, 0.0)
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", who, math.atan2(pair.fx * way, -pair.fy * way))
        end
        pair.next = -(Game.now + PAIR_RESTS)
        return
    elseif Game.now < -pair.next then
        return
    end
    pair.next = Game.now + 0.1
    Grab.start(zombie.ped, ped, false, PAIR_BITES, function()
        Sounds.at("chomp.wav", zombie.ped)
        Events.fire("teeth", zombie, ped)
    end, function()
        pair.next = Game.now + PAIR_RESTS
    end, true, false, pair.how, pair.close)
end

Events.on("hit", function(zombie, lost, weapon)
    if bats[zombie] ~= nil then
        Host.log(string.format("melee test: %s lost %d health, weapon 0x%08X", bats[zombie], lost, weapon))
    end
end)

local function report(s: Shown)
    Host.log(string.format("test: %s, %s: %s (%s, %s)", s.kind.name, s.look, s.state, s.kind.model, if in_game(s.kind.model) then "in the game" else "not in the game"))
end

local function send(s: Shown)
    local this_round = round
    s.sent_at = Game.now
    s.tries += 1
    Zombies.spawn(s.x, s.y, s.z, function(zombie)
        if this_round ~= round or not running() then
            if zombie ~= nil then
                Zombies.remove(zombie)
            end
            return
        elseif zombie == nil then
            if s.tries < TRIES then
                table.insert(queue, s)
            else
                s.state = "failed"
                report(s)
            end
            return
        end
        s.zombie = zombie
        s.state = "changing"
        if s.kind.name == PatientZero.name then
            Zombies.crown(zombie, cfg.hunt_health, not cfg.hunt_bullets)
        end
        Zombies.evolve(zombie, s.kind)
    end, s.kind.gruesome, if s.kind.gruesome then s.kind.woman else nil)
end

-- The first hit, as in the hunt.
Events.on("hit", function(zombie)
    if not running() then
        return
    end
    for _, s in shown do
        if s.zombie == zombie and zombie.boss and not BigForm.done(zombie) then
            s.fight = true
            s.before = zombie.ped
            s.kind = in_look((BigForm.pick()), s.look)
            s.state = if in_game(s.kind.model) then "changing" else "big head"
            BigForm.grow(zombie, s.kind)
            Notices.say("Patient Zero is growing!")
            report(s)
        end
    end
end)

Events.on("no_body", function(zombie)
    for _, s in shown do
        if s.zombie == zombie or (s.zombie == nil and zombie.kind == s.kind) then
            s.state = if Kinds.keeps_body(s.kind) then SKIN_COMES else "costume"
            report(s)
        end
    end
end)

-- Powers --------------------------------------------------------------------------------------------------

-- The runners have no power of their own, so with all three looks they are passed over.
local function closest(player: string): Shown?
    local own = cfg.test_power == OWN and cfg.test_look == EVERY_LOOK and #shown > 1
    local x, y, z = Game.position(player)
    local best, away = nil, math.huge
    for _, s in shown do
        if x ~= nil and s.zombie ~= nil and s.state ~= "changing" and not (own and s.look == GRUESOME) and Game.exists(s.zombie.ped) and not Game.dead(s.zombie.ped) then
            local sx, sy, sz = Game.position(s.zombie.ped)
            local d = if sx ~= nil then Game.distance(x, y, z, sx, sy, sz) else math.huge
            if d < away then
                best, away = s, d
            end
        end
    end
    return best
end

local function bring_person(x: number, y: number, z: number, i: number)
    local this_round = round
    spawner:spawn_async({ model = PEOPLE[(i - 1) % #PEOPLE + 1], x = x, y = y, z = z, behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
        if ped == nil then
            Host.log("test: nobody came to use the power on: " .. tostring(problem))
            return
        end
        spawner:untrack(ped)
        if this_round ~= round or not running() then
            Game.delete_ped(ped)
            return
        end
        table.insert(people, ped)
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
        Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
        Zombies.add_target(ped)
    end)
end

local function bring_other(x: number, y: number, z: number)
    local this_round = round
    Zombies.spawn(x, y, z, function(zombie)
        if zombie == nil then
            return
        elseif this_round ~= round or not running() then
            Zombies.remove(zombie)
            return
        end
        zombie.most_air = HELPER_AIR
        others[zombie] = true
        Zombies.hold(zombie, WAITS_FOR_HELPERS)
    end)
end

local function count_helpers(): number
    local n = #people
    for _ in others do
        n += 1
    end
    return n
end

local function test_power(player: string)
    if pending ~= nil or Game.now < busy_until then
        Notices.say("One moment, it is still busy")
        return
    end
    local s = closest(player)
    if s == nil then
        Notices.say(if #shown > 0 then "Wait until it is there" else "Show a zombie first")
        return
    end
    local zombie = s.zombie :: Zombies.Zombie
    local picked = powers[cfg.test_power]
    local _, at = find_kind(s.kind.name)
    s.kind.power = if picked ~= nil then picked.name elseif cast[at] ~= nil then cast[at].power else s.kind.power
    if s.kind.power == nil or label_of[s.kind.power] == nil then
        Notices.say(s.kind.name .. " has no power of their own. Pick one under Power")
        return
    end
    local needs = powers[label_of[s.kind.power]].needs
    remove_helpers()
    pending = { shown = s, needs = needs, wanted = 0, at = Game.now }
    if not cfg.test_helpers then
        return
    end
    local x, y, z = Game.position(zombie.ped)
    local px, py = Game.position(player)
    if x == nil or px == nil then
        return
    end
    local flat = math.max(0.1, Game.distance(x, y, 0, px, py, 0))
    local fx, fy = (px - x) / flat, (py - y) / flat;
    (pending :: any).wanted = HELPERS
    for i = 1, HELPERS do
        local side = (i - (HELPERS + 1) / 2) * 1.0
        if needs == "zombies" then
            bring_other(x - fx * ZOMBIES_AT + fy * side * 2, y - fy * ZOMBIES_AT - fx * side * 2, z)
        else
            bring_person(x + fx * PEOPLE_AT + fy * side, y + fy * PEOPLE_AT - fx * side, z, i)
        end
    end
end

-- Once the others are there.
local function fire_power(player: string)
    local p = pending :: any
    if count_helpers() < p.wanted and Game.now - p.at < WAITS_FOR_HELPERS then
        return
    end
    pending = nil
    local zombie = p.shown.zombie
    if zombie == nil or not Game.exists(zombie.ped) or Game.dead(zombie.ped) then
        return
    end
    local target = player
    if #people > 0 and Game.exists(people[1]) then
        target = people[math.ceil(#people / 2)]
    end
    busy_until = Game.now + BUSY
    for other in others do
        other.still_until = math.min(other.still_until, Game.now)
    end
    Host.log(string.format("test: %s uses %s on %d %s", p.shown.kind.name, p.shown.kind.power, count_helpers(), p.needs))
    Events.fire("use_power", zombie, target, player)
end

-- Every few moments ----------------------------------------------------------------------------------------

function Mode.start(_: string)
    Score.easy = true
    clear()
    set_rules()
    if not Score.practice and not want_next and not want_power and not want_boss and not want_colors and not want_bats and not want_rot and not want_blood and not want_parts and not want_grabs then
        want_show = true
    end
end

local function keep_still(s: Shown)
    local zombie = s.zombie :: Zombies.Zombie
    if not cfg.test_freeze or s.fight or Game.now < busy_until then
        if s.held_ped ~= nil then
            s.held_ped = nil
            zombie.still_until = math.min(zombie.still_until, Game.now)
        end
        return
    end
    local new = s.held_ped ~= zombie.ped
    if new or Game.now - s.held_at > HOLD_EVERY then
        s.held_ped, s.held_at = zombie.ped, Game.now
        Zombies.hold(zombie, HOLD_EVERY * 2)
        if new then
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", zombie.ped, s.heading)
        end
    end
end

function Mode.thought(player: string)
    set_rules()
    for i = #shown, 1, -1 do
        local s = shown[i]
        local zombie = s.zombie
        if zombie ~= nil then
            if table.find(Zombies.list, zombie) == nil then
                table.remove(shown, i) -- killed
            else
                if s.kind.name == BIG_ONE and zombie.own_body and zombie.size == 1 and not BigForm.done(zombie) then
                    zombie.size = 4
                end
                if zombie.own_body and s.state ~= "our model" and s.state ~= "big head" and zombie.ped ~= s.before then
                    s.state = "our model"
                    report(s)
                end
                if s.state == SKIN_COMES and Skins.has(zombie) then
                    s.state = SKIN_IS_ON
                    report(s)
                end
                keep_still(s)
            end
        end
    end
    for zombie in table.clone(others) do
        if table.find(Zombies.list, zombie) == nil then
            others[zombie] = nil
        end
    end
    if #queue > 0 and Game.now >= next_at then
        next_at = Game.now + EVERY
        send(table.remove(queue, 1) :: Shown)
    end
    for _, s in shown do
        if s.state == "coming" and s.tries > 0 and Game.now - s.sent_at > GIVES_UP and not table.find(queue, s) then
            s.state = "failed"
            report(s)
        end
    end
    if pending ~= nil then
        fire_power(player)
    end
end

Events.on("tick", function(step)
    spawner:tick(step)
    if not running() then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) or Game.dead(player) then
        return
    end
    local free = kit == nil or not kit.busy()
    if want_clear then
        want_clear = false
        clear()
        Notices.say("All gone")
    elseif want_show then
        want_show = false
        show_picked(player)
    elseif want_rot then
        want_rot = false
        show_rot(player)
    elseif want_colors then
        want_colors = false
        show_colors(player)
    elseif want_bats then
        want_bats = false
        show_bats(player)
    elseif want_blood then
        want_blood = false
        show_blood(player)
    elseif want_parts then
        want_parts = false
        show_parts(player)
    elseif want_grabs then
        want_grabs = false
        show_grabs(player)
    elseif want_boss then
        want_boss = false
        show_boss(player)
    elseif want_next or UseKey.pressed() then
        want_next = false
        show_next(player)
    elseif want_power or (free and Host.key_pressed(cfg.power_key)) then
        want_power = false
        test_power(player)
    end
    for _, pair in pairs_shown do
        keep_grabbing(pair)
    end
    for i = #parts, 1, -1 do
        local p = parts[i]
        if Game.now >= p.at then
            table.remove(parts, i)
            if Game.exists(p.zombie.ped) then
                p.part.show(p.zombie.ped)
                Host.log(string.format("blood part %s: bloody %s", p.part.name, tostring((Game.call("PED::_IS_BLOODY", "h->b", p.zombie.ped)))))
            end
        end
    end
    -- Where the names go.
    table.clear(labels)
    if not cfg.test_labels or kit == nil then
        return
    end
    local px, py, pz = Game.position(player)
    local function add(ped: string, name: string, about: string, good: boolean, taller: number)
        local x, y, z = nil, 0.0, 0.0
        if Game.exists(ped) then
            x, y, z = Game.position(ped)
        end
        if x == nil or px == nil then
            return
        end
        local away = Game.distance(x, y, z, px, py, pz)
        local sx, sy = Game.on_screen(x, y, z + math.max(OVERHEAD + taller, (Wear.tops[ped] or 0) + 0.05))
        if sx == nil then -- its head is above the screen, so the name goes along the top edge
            sx, sy = Game.on_screen(x, y, z)
            sy = 0
        end
        if sx ~= nil and away < LABEL_FROM then
            table.insert(labels, { x = sx * kit.draw.width(), y = math.max(sy * 1080, LABEL_TOP), name = name, about = about, good = good, away = away } :: any)
        end
    end
    for _, s in shown do
        if s.zombie ~= nil then
            add(s.zombie.ped, s.kind.name, string.format("%s: %s", s.look, s.state) .. (if s.zombie.boss then string.format(", %d%%", math.ceil(Zombies.health_left(s.zombie) * 100)) else ""), s.state == "our model" or s.state == SKIN_IS_ON, Zombies.taller(s.zombie))
        end
    end
    for zombie in others do
        local left = math.max(0, math.ceil(Zombies.lifespan(zombie) - zombie.breathed))
        local what = if zombie.gruesome then "Rotten" elseif zombie.color ~= nil then zombie.color.name else ""
        add(zombie.ped, bats[zombie] or what, if left < FOREVER / 100 then string.format("air %d s", left) else "", false, 0)
    end
    table.sort(labels, function(a: any, b: any)
        return a.away < b.away
    end)
    for i = #labels, LABELS + 1, -1 do
        labels[i] = nil
    end
end)

if kit ~= nil then
    Stage.hud(function()
        if not running() or kit.busy() then
            return
        end
        for _, l in labels do
            kit.draw.text(l.name, l.x, l.y - 54, { size = 24, face = "bold", color = Look.CREAM, align = "center" })
            kit.draw.text(l.about, l.x, l.y - 28, { size = 20, face = "bold", color = if l.good then Look.GOOD else Look.YELLOW, align = "center" })
        end
    end)
end

function Mode.stop()
    clear()
    want_show, want_next, want_clear, want_power, want_boss, want_colors, want_bats, want_rot, want_blood, want_parts, want_grabs = false, false, false, false, false, false, false, false, false, false, false
end
Events.on("unload", function()
    clear()
end)

function Mode.status(): string
    if #shown > 0 and #shown <= 3 then -- one zombie in each of its looks at most
        local words = {}
        for _, s in shown do
            table.insert(words, string.format("%s, %s: %s", s.kind.name, s.look, s.state))
        end
        return table.concat(words, "; ")
    end
    return string.format("%d here, %d on the way", #Zombies.list, #queue)
end

function Mode.card(): any
    local ours, costumes, failed = 0, 0, 0
    for _, s in shown do
        ours += if s.state == "our model" or s.state == SKIN_IS_ON then 1 else 0
        costumes += if s.state == "costume" then 1 else 0
        failed += if s.state == "failed" then 1 else 0
    end
    return {
        title = "Testing",
        stats = {
            { "Our models", string.format("%d of %d", ours, #shown), if #shown > 0 and ours == #shown then Look.TEAL else Look.INK },
            { "In a costume", costumes },
            { "Did not come", failed },
            { UseKey.name() .. " next, " .. cfg.power_key .. " power", "" },
        },
    }
end

-- For the guided test; see core/trial.luau ------------------------------------------------------------------

-- Everyone who was asked for is there, as far as they are going to be.
local function settled(): boolean
    for _, s in shown do
        if s.state == "coming" or s.state == "changing" then
            return false
        end
    end
    return #shown > 0
end

local steps, checks = {}, {}

local function add(name: string, ask: string, run: (string, number) -> boolean?)
    table.insert(steps, { name = name, run = run })
    table.insert(checks, { group = "Zombies", mode = "Testing", stage = name, ask = ask })
end

for _, kind in cast do
    add(kind.name, if kind.gruesome then kind.name .. ", for the Gruesome look. Bloody mouth and hands, with a green label?" else string.format(if table.find(Kinds.list, kind) then "%s, from the left: Cartoony, Base, and a runner for Gruesome. Do all look right, with green labels?" else "%s, Cartoony on the left and Base on the right. Do both look right, with green labels?", kind.name), function(player, try)
        if try == 1 then
            show(player, { kind }, EVERY_LOOK)
        end
        return settled()
    end)
    if kind.power ~= nil and label_of[kind.power] ~= nil and table.find(Kinds.list, kind) then
        local used = false
        add(kind.name .. "'s power", string.format("%s: %s. Did it work? Press %s to see it again.", kind.name, label_of[kind.power], cfg.power_key), function(player, try)
            if try == 1 then
                used = false
                show(player, { kind }, CARTOONY)
            elseif not used and settled() then
                used = true
                test_power(player)
            end
            return used and pending == nil
        end)
    end
end
add("Rotten skin", "Four gruesome ones. Give them 20 seconds. Is their skin pale and rotten, and do they wear nothing silly?", function(player, try)
    if try == 1 then
        show_rot(player)
    end
    return #Zombies.list > 0 and #queue == 0
end)
add("Patient Zero grows", "Hit Patient Zero. Does he turn into something much bigger, with more health?", function(player, try)
    if try == 1 then
        show_boss(player)
    end
    return settled()
end)

local characters = {}
for _, kind in cast do
    table.insert(characters, kind.name)
end

Mode.trial = {
    settings = { test_power = OWN, test_helpers = true, test_freeze = true, test_no_air = true, test_harmless = true, test_turn = false, test_labels = true },
    steps = steps,
    checks = checks,
    characters = characters,
}

return Mode
