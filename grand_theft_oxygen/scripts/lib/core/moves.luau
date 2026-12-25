-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The game's own wrestling moves, for the grab. The game has them for scenes in which somebody crazed gets hold of you
-- and bites. Each has a clip for both of the two, and one set for a man and one for a woman who is held. Only names are
-- used here: the movements themselves are the game's and stay in it.
--
-- The two are put together at the start, at the distance the clips were made for. After that the clips move them, so
-- nothing else may push or turn them while they play.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")

local CHECK_AFTER, CHECK_EVERY = 0.4, 0.3 -- seconds until a clip has to be playing, and from one look at that to the next
local AGAIN = 3 -- times a clip is played again in one grab, when something else took its place
local CHANCES = 3 -- as many failed grabs in a row, and it is not tried again in this game
local STEP = 0.4 -- metres of difference in height at which there is no room for this
local LOOSE_FOR, YOU_LOOSE_FOR = 1.5, 20 -- seconds in which a clip that begins after the end is stopped again
local LOOK_LOOSE = 0.1 -- from one look at that to the next
local LATE_LINES = 6 -- in the log; after that every fiftieth with the count
local late_told = 0
local BLEND, OUT = 0.15, 0.2 -- seconds from one movement into the next, and out of the last
local PLACING = 0.15 -- seconds they are put in place for; the game takes a moment to turn somebody
local GONE_AFTER = 0.3 -- seconds after the cut at which nothing of the bite may be left

export type Set = {
    name: string,
    file: string,
    ahead: number, -- metres from the one it holds to the zombie; they face each other
    halves: { [boolean]: { string } }, -- by whether a woman is held: what comes behind the name for the held one, and for the zombie
    hold: string,
    bite: string,
    teeth: { number }, -- seconds into the bite
    cut: number, -- seconds after which the bite HAS to end
    free: string,
    lets_go: number, -- seconds until it is off
    ends: number, -- and until the held one has its arms back
}

-- Measured in the game. The bite of this one kills whoever is held after 3.3 seconds, whatever their health and with
-- god mode on, so it is cut long before that. How much a bite hurts is up to the mod.
local CRAZED: Set = {
    name = "Crazed",
    file = "scripted@interactive_events@ie_vrbow@ig2_crazed_ped_grapple_attack",
    ahead = 0.6,
    halves = { [false] = { "_jason", "_male" }, [true] = { "_lucia_lucia", "_lucia_female" } },
    hold = "stage_01", -- 8.8 seconds
    bite = "bite_01",
    teeth = { 1.9, 2.3 },
    cut = 2.4,
    free = "push_from_stage_01",
    lets_go = 0.9,
    ends = 1.3,
}
local cfg = Rules.values
Settings.number({ tab = "Grabs", key = "moves_apart", label = "The game's own: room", help = "More when bodies go into each other, less when their hands do not touch.", unit = " cm", default = 15, was = 0, min = -40, max = 40, step = 5, presets = { 0, 10, 15, 20, 30 } })

export type Pair = {
    ped: string,
    target: string,
    set: Set,
    halves: { string },
    heading: number, -- which way the held one looks
    doing: string, -- "placing", "hold", "bite", "bitten" or "free"
    since: number, -- when it began to do that
    teeth: number, -- of this bite, how many have landed
    bite: { string }?, -- the clips of a bite that may still be going
    bit_at: number, -- when that began, by the real clock
    cut_at: number?, -- when something else took its place, by the real clock
    clips: { string }?, -- what the two are playing: the held one, the zombie
    played_at: number,
    look_at: number, -- when to see next whether they do
    again: number, -- how often a clip had to be played again
    stuck: boolean, -- somebody of the street who would not follow
}

local Moves = {}
Moves.STYLE = "The game's own" -- what the setting calls it

local failed = 0
local missing: { [string]: boolean } = {}
local look_at = 0.0
local loaded: { [string]: boolean } = {}
local told: { [string]: boolean } = {}
local biting: { Pair } = {} -- everybody whose bite has to be cut

-- There is one so far. The game has more, but none whose bite has been measured.
local function chosen(): Set
    return CRAZED
end

local function give_up(what: string)
    failed += 1
    Host.log(string.format("moves: %s%s", what, if failed >= CHANCES then ". No more of these in this game, the mod's own instead" else ""))
end

-- Loads the clips. True when they are there.
function Moves.ready(): boolean
    local set = chosen()
    if failed >= CHANCES or missing[set.file] then
        return false
    end
    local there = Host.clips_ready(set.file)
    if there == nil then
        missing[set.file] = true
        Host.log("moves: this game or this VISE does not have \"" .. set.name .. "\", so the mod's own")
        return false
    end
    loaded[set.file] = there or nil
    return there
end

-- The clock the bite is cut by. The mod's own stands still while the settings are open, and counts too little when the
-- game stutters. This one never runs behind the game, so the bite can only end early.
local function clock(): number
    return Host.seconds() or Game.now
end

-- A clip that was asked for only just before the end can start after it: a player who had been bitten stood there and could
-- not walk. So whoever is let go is looked after for a while, you for longer than others.
type Loose = { ped: string, file: string, clips: { string }, from: number, until_: number, look_at: number, tries: number }
local loose: { Loose } = {}

local function not_loose(ped: string)
    for i = #loose, 1, -1 do
        if loose[i].ped == ped then
            table.remove(loose, i)
        end
    end
end

local function look_after(ped: string, file: string, clips: { string })
    not_loose(ped)
    local lasts = if ped == Game.call("PLAYER::PLAYER_PED_ID", "->h") then YOU_LOOSE_FOR else LOOSE_FOR
    table.insert(loose, { ped = ped, file = file, clips = clips, from = clock(), until_ = clock() + lasts, look_at = 0, tries = 0 })
end

local function free_loose()
    local now = clock()
    for i = #loose, 1, -1 do
        local one = loose[i]
        if now < one.look_at then
            continue
        elseif not Game.exists(one.ped) or Game.dead(one.ped) then
            table.remove(loose, i)
            continue
        end
        one.look_at = now + LOOK_LOOSE
        local plays = false
        for _, clip in one.clips do
            if Host.clip_plays(one.ped, one.file, clip) then
                plays = true
                Host.stop_clip(one.ped, one.file, clip, OUT)
                late_told += 1
                if late_told <= LATE_LINES or late_told % 50 == 0 then
                    Host.log(string.format("moves: %s began after the end, so it is stopped again (%.1f s after it, try %d, number %d)", clip, now - one.from, one.tries + 1, late_told))
                end
            end
        end
        if plays then
            one.tries += 1
            one.look_at = now + OUT + LOOK_LOOSE -- it takes that long to fade out
            one.until_ = math.max(one.until_, now + LOOSE_FOR)
            if one.tries > 1 and not Game.in_vehicle(one.ped) then -- asking nicely was not enough
                Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", one.ped, false, false)
            else
                Game.call("TASK::CLEAR_PED_TASKS", "h,b->", one.ped, false)
            end
        elseif now >= one.until_ then
            table.remove(loose, i)
        end
    end
end

-- What somebody is up to who does not follow, for the log.
local function up_to(ped: string): string
    local you = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if ped == you then
        return "it is you"
    end
    local x, y, z = Game.position(ped)
    local px, py, pz = Game.position(you)
    local words = { if x ~= nil and px ~= nil then string.format("%.0f m from you", Game.distance(x, y, z, px, py, pz)) else "nowhere" }
    for name, is in { ["on screen"] = "ENTITY::IS_ENTITY_ON_SCREEN", fleeing = "PED::IS_PED_FLEEING", ["getting up"] = "TASK::IS_PED_GETTING_UP", ["in a scenario"] = "PED::IS_PED_USING_ANY_SCENARIO", falling = "PED::IS_PED_FALLING" } do
        if Game.call(is, "h->b", ped) == true then
            table.insert(words, name)
        end
    end
    if Game.is_cop(ped) then
        table.insert(words, "police")
    end
    return table.concat(words, ", ")
end

local function play(pair: Pair, name: string): boolean
    local names = { name .. pair.halves[1], name .. pair.halves[2] }
    if name == pair.set.bite then
        pair.bite, pair.bit_at, pair.cut_at = names, clock(), nil
        if table.find(biting, pair) == nil then
            table.insert(biting, pair)
        end
    elseif pair.bite ~= nil and pair.cut_at == nil then
        pair.cut_at = clock()
    end
    local first, why = Host.play_clip(pair.target, pair.set.file, names[1], BLEND, OUT)
    local second, why_not = Host.play_clip(pair.ped, pair.set.file, names[2], BLEND, OUT)
    pair.clips, pair.played_at, pair.look_at = names, Game.now, Game.now + CHECK_AFTER
    if not first or not second then
        give_up(string.format("%s did not start: %s, %s", names[1], tostring(why), tostring(why_not)))
        return false
    end
    if not told[names[1]] then
        told[names[1]] = true
        Host.log("moves: " .. names[1] .. " and " .. names[2])
    end
    return true
end

local function apart()
    return cfg.moves_apart / 100
end

-- How close the zombie has to be before this can begin.
function Moves.reach(): number
    return chosen().ahead + apart()
end

local function put(pair: Pair)
    local tx, ty, tz = Game.position(pair.target)
    if tx == nil then
        return
    end
    local ahead, heading = pair.set.ahead + apart(), pair.heading
    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", pair.target, heading)
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", pair.ped, tx - math.sin(heading) * ahead, ty + math.cos(heading) * ahead, tz, false, false, false, 0.0)
    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", pair.ped, math.atan2(-math.sin(heading), -math.cos(heading)))
end

-- Puts the two together, with the held one looking this way. Nothing when it cannot be done here: use another way.
function Moves.begin(ped: string, target: string, heading: number): Pair?
    local set = chosen()
    if not loaded[set.file] then
        return nil
    end
    local _, _, z = Game.position(ped)
    local _, _, tz = Game.position(target)
    if z == nil or tz == nil or math.abs(z - tz) > STEP or Game.call("PED::IS_PED_RAGDOLL", "h->b", target) == true then
        return nil
    end
    local woman = Game.call("PED::IS_PED_MALE", "h->b", target) == false
    local pair: Pair = { ped = ped, target = target, set = set, halves = set.halves[woman], heading = heading, doing = "placing", since = Game.now, teeth = 0, bite = nil, bit_at = 0, cut_at = nil, clips = nil, played_at = 0, look_at = 0, again = 0, stuck = false }
    for _, one in { ped, target } do -- a jump that has just begun would end the clip
        not_loose(one)
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", one, false, false)
    end
    put(pair)
    return pair
end

local function now_do(pair: Pair, what: string, name: string): boolean
    pair.doing, pair.since = what, Game.now
    return play(pair, name)
end

-- Holds on, from the start. False when it did not work.
function Moves.hold(pair: Pair): boolean
    return now_do(pair, "hold", pair.set.hold)
end

-- The held one breaks free. False when it did not work.
function Moves.break_free(pair: Pair): boolean
    if pair.doing == "bitten" and pair.clips ~= nil then -- that is playing already
        pair.doing, pair.since = "free", pair.played_at
        return true
    end
    return now_do(pair, "free", pair.set.free)
end

-- Seconds a bite takes.
function Moves.bite_takes(pair: Pair): number
    return pair.set.cut
end

-- Goes on with whatever the two are doing, and has to be called in every frame. `hold_for` is how long it holds on
-- before it bites; the end of the bite is up to Moves.watch. Says what has just happened: "teeth" for each time they land, "bitten" when the bite is over, "off"
-- when the zombie is off, "free" when the held one can go, or "failed". After "bitten" call hold, break_free or stop.
function Moves.run(pair: Pair, hold_for: number): string?
    Game.call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", pair.ped, pair.target, true)
    Game.call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", pair.target, pair.ped, true)
    local set, t = pair.set, Game.now - pair.since
    if pair.doing == "placing" then
        put(pair)
        return if t >= PLACING and not Moves.hold(pair) then "failed" else nil
    end
    local clips = pair.clips
    if clips == nil then
        return "failed"
    elseif Game.now >= pair.look_at then
        pair.look_at = Game.now + CHECK_EVERY
        local one, other = Host.clip_plays(pair.target, set.file, clips[1]), Host.clip_plays(pair.ped, set.file, clips[2])
        if one and other then
            failed = 0
        elseif one and pair.doing == "bite" then
            -- Never start a bite over while the victim is still in one: only the first start says when it kills.
            pair.look_at = Game.now + 60
        else
            for _, ped in { pair.target, pair.ped } do
                if Game.dead(ped) or Game.call("PED::IS_PED_RAGDOLL", "h->b", ped) == true then
                    return "failed" -- somebody hit them or they fell; the moves are fine
                end
            end
            local what = string.format("%s: held one %s, zombie %s", clips[1], if one then "moves" else "does nothing", if other then "moves" else "does nothing")
            local yours = pair.target == Game.call("PLAYER::PLAYER_PED_ID", "->h")
            if pair.again >= AGAIN then
                what ..= " (" .. up_to(if one then pair.ped else pair.target) .. ")"
                pair.stuck = other and not one and not yours
                if pair.stuck then
                    Host.log("moves: " .. what) -- it is this one, not the moves
                else
                    give_up(what)
                end
                return "failed"
            end
            pair.again += 1
            Host.log(string.format("moves: %s. Again, %d of %d", what, pair.again, AGAIN))
            if not one and not yours then
                -- Something else keeps this one busy. Asking again alone never helped in the game.
                Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", pair.target, false, false)
            end
            if pair.doing ~= "hold" then -- the hold takes no longer for it
                pair.since = Game.now
            end
            return if play(pair, string.sub(clips[1], 1, #clips[1] - #pair.halves[1])) then nil else "failed"
        end
    end
    if pair.doing == "hold" then
        if t >= hold_for then
            pair.teeth = 0
            return if now_do(pair, "bite", set.bite) then nil else "failed"
        end
    elseif pair.doing == "bite" or pair.doing == "bitten" then
        local at = set.teeth[pair.teeth + 1]
        if at ~= nil and (t >= at or pair.doing == "bitten") then
            pair.teeth += 1
            return "teeth"
        end
        return if pair.doing == "bitten" then "bitten" else nil
    elseif t >= set.ends then
        return "free"
    elseif t >= set.lets_go then
        return "off"
    end
    return nil
end

-- Ends the movements of both, so that they can walk again.
function Moves.stop(pair: Pair)
    local clips, bite = pair.clips, pair.bite
    pair.clips, pair.bite = nil, nil
    local at = table.find(biting, pair)
    if at ~= nil then
        table.remove(biting, at)
    end
    if clips == nil then
        return
    end
    for i, ped in { pair.target, pair.ped } do
        if Game.exists(ped) then
            Host.stop_clip(ped, pair.set.file, clips[i], OUT)
            if bite ~= nil and bite[i] ~= clips[i] then -- it may still be there when the next one never began
                Host.stop_clip(ped, pair.set.file, bite[i], OUT)
            end
            local half = pair.halves[i]
            look_after(ped, pair.set.file, { pair.set.hold .. half, pair.set.bite .. half, pair.set.free .. half })
            if not Game.dead(ped) then
                Game.call("TASK::CLEAR_PED_TASKS", "h,b->", ped, false)
            end
        end
    end
end


-- Cuts every bite in time, and makes sure that it is gone. Both parts of the mod call this in every frame, also while
-- the settings or the photo mode are open: whoever is held dies when a bite plays on.
function Moves.watch()
    free_loose()
    for i = #biting, 1, -1 do
        local pair = biting[i]
        local now, bite = clock(), pair.bite
        if bite == nil then
            table.remove(biting, i)
        elseif pair.cut_at == nil then
            if now - pair.bit_at >= pair.set.cut then
                pair.doing, pair.since = "bitten", Game.now
                if not play(pair, pair.set.free) then
                    Moves.stop(pair)
                end
            end
        elseif now - pair.cut_at >= GONE_AFTER then
            if Host.clip_plays(pair.target, pair.set.file, bite[1]) then
                Host.log("moves: the bite did not make room for the next one, so everything stops")
                Moves.stop(pair)
            else
                pair.bite, pair.cut_at = nil, nil
                table.remove(biting, i)
            end
        end
    end
end

local function drop()
    for file in loaded do
        Host.drop_clips(file)
    end
    table.clear(loaded)
end

Events.on("starting", function() -- another try with every game
    failed, look_at = 0, 0
    table.clear(missing)
end)
-- So that the first grab has them already.
Events.on("tick", function()
    if cfg.grab_style == Moves.STYLE and Game.now >= look_at then
        look_at = Game.now + (if Moves.ready() then 1 else 0.1)
    end
end)
Events.on("unload", drop) -- not after every game: whoever was held may still need them

return Moves
