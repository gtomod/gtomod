-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The scavenger hunt: a tougher outbreak that only stops when you find the zombie that started it. Clues lead
-- there, other ones each time. Hurt it and every zombie around comes for you. Kill it and they all drop.
--
-- hunt/clues.luau has the kinds of clue, and patient_zero.luau the zombie at the end.

local BigForm = require("@/core/joined")("core/big_form")
local Clues = require("@/core/joined_modes")("hunt/clues")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Hits = require("@/core/hits")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local PatientZero = require("@/patient_zero")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Stage = require("@/ui/stage")
local Travel = require("@/core/joined_2")("core/travel")
local Zombies = require("@/core/zombies")

local SEARCH_FOR = 30.0 -- seconds to look for someone to infect before giving up
local MORE_EVERY = 15.0 -- seconds between new ones while there are few
local APPEARS_AT = 90.0 -- metres from you
local TRIES = 24
local CLUE_TRIES = 6
local CLUE_WITHIN = 150.0 -- metres a street may be away from where the clue should go
local ROOM_WITHIN = 40.0 -- metres around it to look for open sky
local RUSH_AWAY = 30.0
local RUSH_SLOWEST, RUSH_FASTEST = 5.0, 1.5 -- seconds between arrivals, at full health and at none
local RUSH_SPEED = 1.15
local EVOLVE_AT = 0.6 -- part of their air they have used by then
local CIRCLES = { 0.45, 0.06 } -- size of the first and the last map circle, as part of the way there

local FOR_A_CLUE, FOR_A_KILL, FOR_A_RESCUE, FOR_WINNING = 250, 50, 100, 2500
local IN_TIME = 1800 -- seconds; winning sooner is worth a point for each one left

local COMPASS = { "north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west" }

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = "Hunt", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

number("hunt_distance", "How far away it is", "In a straight line from where you start.", " m", 2000, 200, 4000, 100, { 500, 1000, 2000, 3000 })
number("hunt_clues", "Clues on the way", "Each one narrows down the circle on the map.", "", 5, 1, 8, 1, { 1, 3, 5, 8 })
number("hunt_health", "Its health", "Times that of an ordinary zombie.", "x", 10, 2, 50, 1, { 5, 10, 20, 40 })
number("hunt_rush", "Zombies in the rush", "How many come at you at once when it is nearly dead. Half of that at first.", "", 10, 2, 24, 1, { 5, 10, 16, 24 })
Settings.switch({ tab = "Hunt", key = "hunt_big", label = "Grows when you hit it", help = "The first hit turns it into a giant, with half as much health again.", default = true })
Settings.switch({ tab = "Hunt", key = "hunt_bullets", label = "Bullets hurt it", help = "Off leaves you with what you can swing, and its brain.", default = true })
number("hunt_first", "Zombies around you", "The outbreak never drops below this for long.", "", 5, 1, 16, 1, { 3, 5, 8, 12 })
number("hunt_air", "Air kills the others after", "Longer than in an ordinary outbreak.", " s", 240, 30, 900, 30, { 120, 240, 480, 900 })

type Place = { x: number, y: number, z: number }
type Clue = any -- a place with a `kind` from hunt/clues.luau

local cfg = Settings.values
local kit = Host.screens
local marks = Host.new_map_marks()
local rules: { [string]: any } = {}
local Mode: any = { rules = rules }

local target: Place = { x = 0, y = 0, z = 0 }
local clues: { Clue } = {}
local found = 0
local way = 0.0 -- metres from the start to the target
local clue_mark: number? = nil
local circle: number? = nil
local boss: Zombies.Zombie? = nil
local boss_left = 1.0 -- its health, from 0 to 1
local coming = 0
local boss_coming = false
local hive = false
local won = false
local lost = false
local search_until = 0.0
local next_more = 0.0
local next_rush = 0.0
local last_words = "" -- what the last clue said
local zero = Kinds.make(PatientZero)
local game = 0
local brought_to = 0 -- the clue a test run last brought you to

local function set_rules()
    rules.air_seconds = cfg.hunt_air
    rules.evolve_seconds = if cfg.evolve_seconds > 0 then cfg.hunt_air * EVOLVE_AT else 0
    rules.hunt_you = hive
    rules.speed_percent = cfg.speed_percent * (if hive then RUSH_SPEED else 1)
end

local function direction(from: Place, to: Place): string
    local turn = math.atan2(to.x - from.x, to.y - from.y) -- 0 is north, a quarter turn is east
    return COMPASS[math.floor(turn / (math.pi / 4) + 0.5) % 8 + 1]
end

-- A street about so far away, or nil.
local function pick_target(from: Place): Place?
    for try = 1, TRIES do
        local turn = math.random() * math.pi * 2
        local away = cfg.hunt_distance * (if try > TRIES / 2 then 0.6 else 1) -- the sea may be in the way
        local x, y, z = Spots.street(from.x + math.sin(turn) * away, from.y + math.cos(turn) * away, from.z, away * 0.3)
        if x ~= nil then
            return { x = x, y = y, z = z }
        end
    end
    return nil
end

local function lay_clues(from: Place)
    table.clear(clues)
    for i, kind in Clues.pick(cfg.hunt_clues) do
        local along = i / (cfg.hunt_clues + 1)
        local dx, dy = (target.x - from.x) / way, (target.y - from.y) / way
        for try = 1, CLUE_TRIES do -- there may be water, or no street, right there
            local aside = (math.random() - 0.5) * (0.2 + 0.1 * try) * way
            local x = from.x + dx * way * along - dy * aside
            local y = from.y + dy * way * along + dx * aside
            local sx, sy, sz = Spots.street(x, y, from.z + (target.z - from.z) * along, math.max(way * (0.2 + 0.1 * try), CLUE_WITHIN))
            if sx ~= nil then
                table.insert(clues, { x = sx, y = sy, z = sz, kind = kind })
                break
            end
        end
    end
    if #clues < cfg.hunt_clues then
        Host.log(string.format("room for only %d of %d clues", #clues, cfg.hunt_clues))
    end
end

local function clear_marks()
    if clue_mark ~= nil then
        marks:remove_blip(clue_mark)
        clue_mark = nil
    end
    if circle ~= nil then
        marks:remove_blip(circle)
        circle = nil
    end
end

-- The circle has the target in it, but never in the middle, and shrinks with every clue.
local function show_marks()
    clear_marks()
    local done = if #clues == 0 then 1 else found / #clues
    local radius = math.max(way * (CIRCLES[1] + (CIRCLES[2] - CIRCLES[1]) * done), 40)
    local turn, off = math.random() * math.pi * 2, radius * (0.3 + math.random() * 0.4)
    circle = marks:add_radius_blip(target.x + math.cos(turn) * off, target.y + math.sin(turn) * off, target.z, radius)
    local clue = clues[found + 1]
    if clue ~= nil then
        local area = clue.kind.area
        if area == nil then
            clue_mark = marks:add_coord_blip(clue.x, clue.y, clue.z, { color = Host.MARK_YELLOW, scale = 1.0 })
        else
            local aside = math.random() * math.pi * 2
            clue_mark = marks:add_radius_blip(clue.x + math.cos(aside) * area * 0.5, clue.y + math.sin(aside) * area * 0.5, clue.z, area)
        end
    end
end

local function begin_clue()
    local clue = clues[found + 1]
    if clue ~= nil and clue.kind.start ~= nil then
        clue.kind.start(clue)
    end
end

local function end_clue()
    local clue = clues[found + 1]
    if clue ~= nil and clue.kind.stop ~= nil then
        clue.kind.stop(clue)
    end
end

function Mode.goal(): string
    return if cfg.hunt_clues > 0 then "Follow the clues to Patient Zero and take him down" else "Find Patient Zero and take him down"
end

function Mode.start(player: string)
    game += 1
    boss, boss_left, boss_coming, coming = nil, 1, false, 0
    hive, won, found, last_words = false, false, 0, ""
    lost = false
    brought_to = 0
    set_rules()
    local x, y, z = Game.position(player)
    local from = { x = x or 0, y = y, z = z }
    local picked = if x ~= nil then pick_target(from) else nil
    if picked == nil then
        Outbreak.finish("No street far enough from here. Try somewhere else", true)
        return
    end
    target = picked
    way = math.max(Game.distance(from.x, from.y, 0, target.x, target.y, 0), 1)
    lay_clues(from)
    show_marks()
    begin_clue()
    Outbreak.phase = "searching"
    search_until = Game.now + SEARCH_FOR
    next_more = Game.now + MORE_EVERY
    Host.log(string.format("patient zero is %.0f m away, with %d clues", way, #clues))
    Notices.say(string.format(if #clues > 0 then "Find %s. The first clue is on your map" else "Find %s in the circle on your map", zero.name))
end

function Mode.scanned(player: string)
    if Outbreak.phase == "searching" then
        if Zombies.infect_near(player, cfg.hunt_first) > 0 then
            Outbreak.phase = "active"
        elseif Game.now > search_until then
            Outbreak.finish("Nobody nearby to infect. Try somewhere busier")
        end
        return
    end
    local others = #Zombies.list - (if boss ~= nil then 1 else 0)
    if not hive and others < cfg.hunt_first and Game.now >= next_more then
        next_more = Game.now + MORE_EVERY
        Zombies.infect_near(player, 1)
    end
end

local function check_clue(player: string, at: Place)
    local clue = clues[found + 1]
    if clue == nil or clue.kind.tick(clue, player, Game.distance(at.x, at.y, at.z, clue.x, clue.y, clue.z)) ~= true then
        return
    end
    end_clue()
    found += 1
    show_marks()
    begin_clue()
    last_words = string.format(clue.kind.tells[math.random(#clue.kind.tells)], direction(clue, target))
    Notices.say(last_words)
    Events.fire("gain", string.format("+%d  clue", FOR_A_CLUE))
    Events.fire("clue", found, #clues)
end

local function bring_boss()
    boss_coming = true
    local this_game = game
    local x, y, height = Spots.room(target.x, target.y, target.z, ROOM_WITHIN) -- he may grow
    if x == nil then
        x, y, height = target.x, target.y, target.z
    end
    Zombies.spawn(x, y, height, function(z)
        if this_game ~= game then
            return
        end
        boss_coming = false
        if z ~= nil then
            boss, boss_left = z, 1
            Zombies.crown(z, cfg.hunt_health, not cfg.hunt_bullets)
            Zombies.evolve(z, zero)
            Notices.say(string.format("There it is. %s", zero.name))
        end
    end)
end

local function rush(player: string)
    local most = math.ceil(cfg.hunt_rush * (1 - boss_left / 2))
    if #Zombies.list - 1 + coming >= most or Game.now < next_rush then
        return
    end
    next_rush = Game.now + RUSH_FASTEST + (RUSH_SLOWEST - RUSH_FASTEST) * boss_left
    local x, y, z = Spots.near(player, RUSH_AWAY, true)
    if x == nil then
        Zombies.infect_near(player, 1)
        return
    end
    coming += 1
    local this_game = game
    Zombies.spawn(x, y, z, function()
        if this_game == game then
            coming -= 1
        end
    end)
end

function Mode.thought(player: string)
    if won then
        Outbreak.finish(string.format("%s is dead, and so are all the others. You did it", zero.name))
        return
    elseif Game.dead(player) then
        lost = true
        Outbreak.finish(string.format("The outbreak wins. %s is still out there", zero.name))
        return
    end
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    check_clue(player, { x = x, y = y, z = z })
    if boss ~= nil and table.find(Zombies.list, boss) == nil then
        boss = nil -- too far away to keep; it comes back with you
    end
    if boss == nil then
        if hive then
            hive = false
            set_rules()
            Notices.say(string.format("%s got away. It heals until you find it again", zero.name))
        end
        if not boss_coming and Game.distance(x, y, 0, target.x, target.y, 0) < APPEARS_AT then
            bring_boss()
        end
        return
    end
    if not Game.exists(boss.ped) then
        return
    end
    boss_left = Zombies.health_left(boss)
    if hive then
        rush(player)
    end
end

function Mode.stop()
    game += 1
    boss = nil
    hive = false
    end_clue()
    Clues.clear()
    clear_marks()
    table.clear(clues)
end

function Mode.status(): string
    if hive then
        return string.format("%s: %d%% left", zero.name, math.ceil(boss_left * 100))
    end
    return if last_words ~= "" then last_words else string.format("%d of %d clues found", found, #clues)
end

function Mode.card(): any
    local clue = clues[found + 1]
    return {
        title = if boss ~= nil then "Kill " .. zero.name elseif clue ~= nil then clue.kind.todo else "Search the circle",
        stats = { { "Clues", string.format("%d of %d", found, #clues) }, { "Zombies", #Zombies.list }, { "People lost", Zombies.stats.killed }, { "Time", Score.time() } },
    }
end

local function score(): number
    local winning = if won then FOR_WINNING + math.max(0, IN_TIME - Score.seconds()) else 0
    return Score.extra + found * FOR_A_CLUE + Score.kills * FOR_A_KILL + Score.freed * FOR_A_RESCUE + winning
end

function Mode.result(): any
    local best, beaten = Score.best("best_hunt", score())
    if won then
        Score.did("won_hunt")
    end
    return {
        title = if won then "City saved" elseif lost then "It got away" else "Called off",
        line = if won then zero.name .. " is dead" elseif lost then zero.name .. " is still out there" else "You ended the hunt",
        stats = {
            { "Score", score() },
            { "Clues found", string.format("%d of %d", found, #clues) },
            { "Your kills", Score.kills },
            { "People saved", Score.saved },
            { "People lost", Zombies.stats.killed },
            { "It took", Score.time() },
        },
        best = tostring(best),
        new_best = beaten,
    }
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end

Events.on("hit", function(z)
    if running() and z == boss and not hive then
        hive = true
        set_rules()
        next_rush = Game.now
        if cfg.hunt_big then
            BigForm.grow(z)
        end
        Notices.say(if cfg.hunt_big then zero.name .. " is growing! And they all felt that" else "They all felt that. Here they come")
        Events.fire("hive")
    end
end)
Events.on("died", function(z, cause)
    local clue = clues[found + 1]
    if running() and clue ~= nil and clue.kind.died ~= nil then
        clue.kind.died(clue, z, cause)
    end
    if running() and z == boss then
        won = cause ~= "lost"
        if not won then
            local x, y, height = Game.position(z.ped)
            if x ~= nil then
                target = { x = x, y = y, z = height }
            end
        end
    end
end)

Events.on("tick", function(step)
    marks:tick()
    Clues.tick(step)
end)
Events.on("unload", function()
    marks:cleanup()
    Clues.unload()
end)

if kit ~= nil then
    Stage.hud(function()
        if not running() or boss == nil or kit.busy() then
            return
        end
        local w = 620
        local x = (kit.draw.width() - w) / 2
        kit.draw.rect(x - 6, 12, w + 12, 76, Look.INK)
        kit.draw.rect(x, 60, w, 22, Look.SAND)
        kit.draw.rect(x, 60, w * boss_left, 22, Look.BREATH_DEEP)
        kit.draw.text(string.upper(zero.name), x + w / 2, 18, { size = 28, face = "heavy", color = Look.CREAM, align = "center" })
    end)
end

-- What the test runs can jump to; see core/trial.luau.
local function solve_clue()
    end_clue()
    found += 1
    show_marks()
    begin_clue()
end

Mode.trial = {
    settings = { hunt_distance = 400, hunt_clues = 8, hunt_health = 6 },
    steps = {
        {
            name = "The next clue",
            run = function(player, try)
                if try > 1 then
                    return true
                end
                if brought_to == found + 1 then -- you could not find this one
                    solve_clue()
                end
                local clue = clues[found + 1]
                brought_to = found + 1
                if clue == nil then
                    return false, "That was the last clue"
                end
                Travel.beside(player, clue.x, clue.y, clue.z, 15)
                return false
            end,
        },
        {
            name = "Patient Zero",
            have = function()
                return boss ~= nil
            end,
            run = function(player, try)
                if try == 1 then
                    while found < #clues do
                        solve_clue()
                    end
                    Travel.beside(player, target.x, target.y, target.z, 20)
                end
                return boss ~= nil and boss.evolved
            end,
        },
        {
            name = "Patient Zero, nearly dead",
            needs = "Patient Zero",
            run = function()
                local z = boss :: Zombies.Zombie
                Zombies.set_health_left(z, Zombies.health_left(z) * 0.1)
                return true
            end,
        },
    },
    win = function()
        won = true
    end,
    lose = function()
        lost = true
        Outbreak.finish(string.format("The outbreak wins. %s is still out there", zero.name))
    end,
}

return Mode
