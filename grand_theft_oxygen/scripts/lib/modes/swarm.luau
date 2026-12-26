-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Swarm: a crowd of zombies rushes you at once, and they keep coming, more, faster and tougher by the minute. Nobody
-- ever wins the fight itself; it is about how long you last. 3, 5 and 10 minutes are the marks to reach.

local Cue = require("@/ui/cue")
local Drops = require("@/core/joined")("core/drops")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Gear = require("@/core/joined")("core/gear")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/rules")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local READY = 6.0 -- seconds before the rush
local RUSH_EVERY = 0.5 -- seconds between two of the first ones; finding a place for one is a lot of work
local RUSH_FOR = 12.0 -- seconds; by then the first ones are all sent
local FASTEST = 160 -- percent of the speed setting
local SOONEST = 0.5 -- seconds
local EVOLVED_EVERY = 45.0 -- seconds between two evolved ones, from the second minute on
local LEFT_BEHIND = 80.0 -- metres; one this far off is dropped, and another comes from closer by
local MARKS = { 3, 5, 10 } -- minutes
local MEDALS = { [0] = "None yet", "Bronze", "Silver", "Gold" }

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = "Swarm", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

number("swarm_first", "Zombies in the first rush", "They all come at once. \"Most at once\" under Difficulty is the limit.", "", 8, 2, 30, 1, { 5, 8, 12, 20 })
number("swarm_more", "More every minute", "Added to how many are after you.", "", 3, 0, 15, 1, { 0, 2, 3, 5, 10 })
number("swarm_every", "The next one comes after", "When you kill one. It gets shorter every minute.", " s", 2, 0.5, 15, 0.5, { 0.5, 1, 2, 4 })
number("swarm_speed", "How fast they run", "On top of the speed under Difficulty.", "%", 110, 50, 200, 5, { 80, 100, 110, 130, 150 })
number("swarm_faster", "Faster every minute", "", "%", 4, 0, 25, 1, { 0, 4, 8, 15 })
number("swarm_tougher", "Tougher every minute", "Health added every minute.", "%", 10, 0, 50, 1, { 0, 5, 10, 20 })
Settings.switch({ tab = "Swarm", key = "swarm_ammo", label = "Ammo every minute", help = "Fills up the guns you have used, for every minute you last.", default = true })
number("swarm_cans", "Power-up cans", "How many of your kills leave one. What each does is under Extras.", "%", 10, 0, 100, 1, { 0, 5, 10, 20, 40 })

local cfg = Settings.values
local rules: { [string]: any } = {}
local Mode: any = { rules = rules }

local began = 0.0 -- when the rush came
local minute = 0
local rushing = false
local next_evolved = 0.0
local best_before = 0

local function lasted(): number
    return math.max(0, math.floor(Game.now - began))
end

local function clock(seconds: number): string
    return string.format("%d:%02d", seconds // 60, seconds % 60)
end

-- How many of the marks a time reaches.
local function reached(seconds: number): number
    local n = 0
    for _, mark in MARKS do
        n += if seconds >= mark * 60 then 1 else 0
    end
    return n
end

local function set_rules()
    rules.limit_on = false
    rules.police_come = false
    rules.bulletproof = false
    rules.hunt_you = true
    rules.turn_percent = 0
    rules.evolve_seconds = 0
    rules.air_seconds = math.huge
    rules.lose_radius = LEFT_BEHIND
    rules.health_percent = cfg.health_percent * (1 + minute * cfg.swarm_tougher / 100)
    rules.speed_percent = cfg.speed_percent * math.min(cfg.swarm_speed + minute * cfg.swarm_faster, math.max(FASTEST, cfg.swarm_speed)) / 100
end
set_rules()

-- How many should be after you now.
local function most(): number
    return math.min(cfg.swarm_first + minute * cfg.swarm_more, cfg.max_zombies)
end

function Mode.goal(): string
    return "Stay alive for 3, 5 and 10 minutes"
end

function Mode.start()
    began, minute, rushing, next_evolved = Game.now + READY, 0, false, 0.0
    best_before = 0
    Wave.reset()
    Gear.clear()
    Drops.open({ can_double = true }) -- there are no points here
    set_rules()
    Notices.say("They know where you are. Find a good spot, now")
end

local function over()
    Host.log(string.format("swarm: lasted %s, %d kills, %d after you at the end", clock(lasted()), Score.kills, #Zombies.list))
    Outbreak.finish(string.format("The swarm got you after %s", clock(lasted())))
end

local function next_minute(player: string)
    local before = most()
    minute += 1
    set_rules()
    local more = if most() > before then ". More of them now" elseif cfg.swarm_faster + cfg.swarm_tougher > 0 then ". They get worse" else ""
    local mark = table.find(MARKS, minute)
    if mark ~= nil then
        Cue.show(string.format("%d MINUTES!", minute), if MARKS[mark + 1] ~= nil then string.format("%s. Next: %d minutes", MEDALS[mark], MARKS[mark + 1]) else "Gold. Now see how far you get", true, nil)
        if mark == #MARKS then
            Score.beat_it()
        end
    end
    Host.log(string.format("swarm: minute %d, %d wanted, %d there, %d kills", minute, most(), #Zombies.list, Score.kills))
    local filled = cfg.swarm_ammo and Gear.refill(player)
    if mark == nil then
        Notices.say(string.format("%s%s%s", if minute == 1 then "1 minute" else minute .. " minutes", more, if filled then ". Your guns are full again" else ""))
    end
end

function Mode.thought(player: string)
    if Game.dead(player) then
        over()
        return
    elseif Game.now < began then
        return
    end
    if not rushing then
        rushing = true
        Notices.say("Here they come. They won't stop")
    end
    if lasted() >= (minute + 1) * 60 then
        next_minute(player)
    end
    local every = if lasted() < RUSH_FOR then RUSH_EVERY else math.max(SOONEST, cfg.swarm_every * 0.9 ^ minute)
    Wave.tick(player, most(), every, function(zombie)
        if minute >= 1 and Game.now >= next_evolved then
            next_evolved = Game.now + EVOLVED_EVERY / (1 + minute / 5)
            Zombies.evolve(zombie)
        end
    end)
end

function Mode.stop()
    Wave.reset()
    Gear.clear()
    Drops.clear()
end

function Mode.status(): string
    return if Game.now < began then "Starting" else "You have lasted " .. clock(lasted())
end

function Mode.card(): any
    local seconds = lasted()
    local mark = MARKS[reached(seconds) + 1]
    return {
        title = if Game.now < began then "Get ready" else "Swarm",
        stats = {
            if Game.now < began then { "They come in", math.ceil(began - Game.now) } else { "You lasted", clock(seconds) },
            { if mark ~= nil then "Next mark" else "Medal", if mark ~= nil then clock(mark * 60) else MEDALS[#MARKS] },
            { "Kills", Score.kills },
            { "After you", #Zombies.list },
        },
    }
end

function Mode.result(): any
    local seconds = lasted()
    local best, beaten = Score.best("best_swarm", seconds)
    local medal = reached(seconds)
    return {
        title = clock(seconds),
        line = if medal > 0 then string.format("%s: you lasted %d minutes", MEDALS[medal], MARKS[medal]) else "Last 3 minutes for bronze",
        stats = {
            { "You lasted", clock(seconds) },
            { "Medal", MEDALS[medal] },
            { "Kills", Score.kills },
            { "Headshots", Score.headshots },
            { "Melee kills", Score.melee },
            { "Zombies evolved", Zombies.stats.evolved },
        },
        best = clock(best),
        new_best = beaten,
    }
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end
Events.on("killed", function(z)
    if running() then
        Drops.roll(z.ped, cfg.swarm_cans)
    end
end)

local function jump(minutes: number): () -> boolean
    return function()
        began = Game.now - minutes * 60
        minute = minutes - 1
        return true
    end
end

-- What the test runs can jump to; see core/trial.luau.
Mode.trial = {
    steps = {
        {
            name = "The rush",
            run = function()
                began = math.min(began, Game.now)
                return #Zombies.list >= 3
            end,
        },
        { name = "3 minutes", run = jump(3) },
        { name = "5 minutes", run = jump(5) },
        { name = "10 minutes", run = jump(10) },
    },
    lose = over,
}

return Mode
