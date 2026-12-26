-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Last Breath: the whole city has bad air, so now you are the one who cannot breathe and the zombies can. Run
-- from one pocket of fresh air to the next. None of them lasts, and each one is further away.

local Events = require("@/core/events")
local FreshAir = require("@/core/joined")("core/fresh_air")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Pickups = require("@/core/joined_2")("core/pickups")
local Route = require("@/core/joined_2")("core/route")
local Rules = require("@/core/rules")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Travel = require("@/core/joined_2")("core/travel")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local REACH = 9.0 -- metres around the middle of a pocket
local KILLS_FAST = 5.0 -- how much stronger its air is than a fan's
local BREATHE_IN = 4.0 -- times as fast as you run out
local TANK = "prop_am_tank_scuba_01a"
local TANK_NEAR, TANK_FAR = 25.0, 60.0
local TANK_OFF = 12.0 -- metres to the side of the way there
local CHOKE_EVERY = 1.0
local GIVE_UP_AT = 0.06 -- part of your health at which the bad air has won
local DOWN_MS = 2500
local WARN_AT = 15.0
local TRIES = 16
local ZOMBIES_LAST = 900 -- seconds; the bad air suits them
local LEFT_BEHIND = 130.0
local FOR_A_POCKET, FOR_A_KILL, FOR_A_TANK, FOR_WINNING = 300, 50, 50, 1500

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = "Last Breath", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

number("breath_seconds", "Your breath", "How long you last in the bad air before it hurts you.", " s", 60, 15, 300, 5, { 30, 45, 60, 90, 120 })
number("breath_pockets", "Pockets to reach", "The last one saves the city.", "", 8, 1, 30, 1, { 4, 8, 12, 20 })
number("breath_distance", "First pocket", "How far away it is. Twice as far when you are driving.", " m", 160, 50, 1000, 10, { 100, 160, 250, 500 })
number("breath_further", "Each next one is further by", "", " m", 25, 0, 300, 5, { 0, 25, 50, 100 })
number("breath_open", "A pocket lasts", "Counted from when you get there.", " s", 25, 5, 120, 5, { 10, 15, 25, 40, 60 })
number("breath_tank", "Breath from an air tank", "There is one on the way to each pocket.", " s", 20, 0, 120, 5, { 0, 10, 20, 40 })
number("breath_hurt", "The bad air does", "Health you lose every second once you are out of breath.", "%", 5, 1, 50, 1, { 2, 5, 10, 20 })
number("breath_zombies", "Zombies at first", "One more comes with every pocket.", "", 4, 0, 16, 1, { 2, 4, 6, 10 })
number("breath_haze", "Purple haze", "How thick the bad air looks. 0 is off.", "%", 50, 0, 100, 10, { 0, 30, 50, 80, 100 })

Settings.switch({ tab = "Last Breath", key = "breath_route", label = "Show the way", help = "The next pocket becomes your destination, by itself. Your own mark comes back after.", default = true })
Settings.switch({ tab = "Last Breath", key = "breath_marks", label = "Air tanks on the map", help = "A small white mark. The big mark is always the fresh air.", default = true })

local cfg = Settings.values
local kit = Host.screens

local function tank_breath(): number
    return Rules.values.breath_tank
end

local marks = Host.new_map_marks()

type Pocket = { x: number, y: number, z: number, closes: number?, mark: number?, ring: number? }

local breath = 0.0
local pocket: Pocket? = nil -- the one to go to, or the one you are in
local tank: Pickups.Pickup? = nil -- the one on the way there; there is never more than one
local shows_way = false
local reached = 0
local tanks = 0
local inside = false
local next_choke = 0.0
local warned = false
local won, choked = false, false

local rules: { [string]: any } = {}
local Mode: any = { rules = rules }

local function set_rules()
    rules.hunt_you = true
    rules.bulletproof = false
    rules.limit_on = false
    rules.stale_air = false
    rules.air_seconds = ZOMBIES_LAST
    rules.lose_radius = LEFT_BEHIND
end
set_rules()

local function unmark(p: Pocket)
    for _, key in { "mark", "ring" } do
        local id = (p :: any)[key]
        if id ~= nil then
            marks:remove_blip(id);
            (p :: any)[key] = nil
        end
    end
end

-- A place for a tank on the way to a pocket, or anywhere near you when there is none.
local function tank_place(player: string, x: number, y: number, z: number, p: Pocket): (number?, number, number)
    local away = TANK_NEAR + math.random() * (TANK_FAR - TANK_NEAR)
    local far = Game.distance(x, y, 0, p.x, p.y, 0)
    if far > away then
        local part = away / far
        local tx, ty, tz = Spots.around(x + (p.x - x) * part, y + (p.y - y) * part, z + (p.z - z) * part, TANK_OFF)
        if tx ~= nil then
            return tx, ty, tz
        end
    end
    return Spots.near(player, away, false)
end

local function forget_tank()
    if tank ~= nil then
        Pickups.remove(tank)
        tank = nil
    end
end

-- Puts the next pocket about so far away, and an air tank on the way. False when there is no street to put it on.
local function next_pocket(player: string): boolean
    local x, y, z = Game.position(player)
    if x == nil then
        return false
    end
    local away = (cfg.breath_distance + reached * cfg.breath_further) * (if Game.in_vehicle(player) then 2 else 1)
    local best, best_off = nil, math.huge
    local from = math.random() * math.pi * 2
    for i = 1, TRIES do
        local turn = from + i * 2.4 -- goes round in big steps, so the tries are well spread
        local sx, sy, sz = Spots.street(x + math.cos(turn) * away, y + math.sin(turn) * away, z, away * 0.5)
        if sx ~= nil then
            local off = math.abs(Game.distance(sx, sy, 0, x, y, 0) - away)
            if off < best_off then
                best, best_off = { x = sx, y = sy, z = sz }, off
            end
            if off < away * 0.2 then
                break
            end
        end
    end
    if best == nil then
        return false
    end
    local p: Pocket = { x = best.x, y = best.y, z = best.z, closes = nil, mark = nil, ring = nil }
    p.mark = marks:add_coord_blip(p.x, p.y, p.z, { color = Host.MARK_YELLOW, scale = 1.2 })
    p.ring = marks:add_radius_blip(p.x, p.y, p.z, math.max(REACH * 2, 25))
    pocket = p
    forget_tank() -- the one from before, or its mark would stay
    if tank_breath() > 0 then
        local tx, ty, tz = tank_place(player, x, y, z, p)
        if tx ~= nil then
            tank = Pickups.add({
                x = tx,
                y = ty,
                z = tz,
                model = TANK,
                color = Look.FRESH,
                on_map = { color = Host.MARK_WHITE, scale = 0.7 },
                unmarked = not cfg.breath_marks,
                on_take = function(): boolean
                    if breath > cfg.breath_seconds - math.min(tank_breath(), cfg.breath_seconds) / 2 then
                        return false -- most of it would be wasted
                    end
                    breath = math.min(cfg.breath_seconds, breath + tank_breath())
                    tanks += 1
                    tank = nil
                    Events.fire("gain", string.format("+%d s  air tank", tank_breath()))
                    return true
                end,
            })
        end
    end
    return true
end

function Mode.goal(): string
    return if cfg.breath_pockets == 1 then "Reach a pocket of fresh air" else string.format("Reach %d pockets of fresh air, one after the other", cfg.breath_pockets)
end

function Mode.start(player: string)
    breath = cfg.breath_seconds
    pocket, tank, reached, tanks = nil, nil, 0, 0
    inside, warned, won, choked = false, false, false, false
    next_choke = 0.0
    Wave.reset()
    if not next_pocket(player) then
        Outbreak.finish("No street around here. Try somewhere else", true)
        return
    end
    local mark = if cfg.breath_route then "end of the route on your map" else "yellow mark on your map" -- the route's pin covers ours
    Notices.say(if tank ~= nil and cfg.breath_marks then "The whole city has bad air. Run to the " .. mark .. ", that is fresh air. The small white one is an air tank" else "The whole city has bad air. Run to the " .. mark .. ", that is fresh air")
end

local function arrive(p: Pocket)
    reached += 1
    p.closes = Game.now + cfg.breath_open
    FreshAir.open(p.x, p.y, p.z, REACH, cfg.breath_open, nil, KILLS_FAST)
    Events.fire("gain", string.format("+%d  pocket %d", FOR_A_POCKET, reached))
    if reached >= cfg.breath_pockets then
        won = true
        Outbreak.finish("The wind turns and blows the bad air out to sea. You made it")
        return
    end
    Notices.say(string.format("Breathe in. This one lasts %d seconds", cfg.breath_open))
end

local function choke(player: string): boolean
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
    if type(most) ~= "number" or type(now) ~= "number" or most <= 0 then
        return false
    end
    local after = now - math.max(1, math.floor(most * cfg.breath_hurt / 100))
    if after <= most * GIVE_UP_AT then
        return true
    end
    Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, after, Game.NOBODY, false, false)
    return false
end

function Mode.thought(player: string)
    if Game.dead(player) then
        Outbreak.finish(string.format("You made it to %d of %d", reached, cfg.breath_pockets))
        return
    end
    local p = pocket
    local x, y, z = Game.position(player)
    if p == nil or x == nil then
        return
    end
    inside = Game.distance(x, y, 0, p.x, p.y, 0) <= REACH and math.abs(z - p.z) < 8
    if inside and p.closes == nil then
        arrive(p)
        if won then
            return
        end
    elseif p.closes ~= nil and Game.now >= p.closes then
        unmark(p)
        inside = false
        if next_pocket(player) then
            Notices.say("This air is used up. On to the next one")
        else
            p.closes = Game.now + 1 -- try again in a moment
            return
        end
    end
    if breath <= 0 and Game.now >= next_choke then
        next_choke = Game.now + CHOKE_EVERY
        if choke(player) then
            choked = true
            Outbreak.finish(string.format("You ran out of breath. You made it to %d of %d", reached, cfg.breath_pockets))
            Game.knock_over(player, DOWN_MS)
            return
        end
    end
    local low = breath <= WARN_AT
    if low and not warned then
        Notices.say("You are running out of breath")
    end
    warned = low
    Wave.tick(player, math.min(cfg.breath_zombies + reached, cfg.max_zombies), 3.0)
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end

Events.on("tick", function(step)
    marks:tick()
    local p = pocket
    if running() and cfg.breath_route and p ~= nil and p.closes == nil then
        Route.to(p.x, p.y, p.z)
        shows_way = true
    elseif shows_way then
        shows_way = false
        Route.clear()
    end
    if running() then
        breath = if inside then math.min(cfg.breath_seconds, breath + step * BREATHE_IN) else math.max(0, breath - step)
    end
end)
Events.on("unload", function()
    if shows_way then
        Route.clear()
    end
    marks:cleanup()
end)

function Mode.stop()
    if pocket ~= nil then
        unmark(pocket)
        pocket = nil
    end
    forget_tank()
    if shows_way then
        shows_way = false
        Route.clear()
    end
    inside = false
    Wave.reset()
end

function Mode.status(): string
    return string.format("%d of %d pockets, %d s of breath left", reached, cfg.breath_pockets, math.ceil(breath))
end

function Mode.card(): any
    local p = pocket
    local where: { any } = { "Fresh air", "-" }
    if p ~= nil and p.closes ~= nil then
        where = { "It lasts", string.format("%d s", math.max(0, math.ceil(p.closes - Game.now))) }
    elseif p ~= nil then
        local x, y = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        if x ~= nil then
            where = { "Fresh air in", string.format("%d m", Game.distance(x, y, 0, p.x, p.y, 0)) }
        end
    end
    return {
        title = if inside then "Breathe in" else "Hold your breath",
        stats = { { "Breath", string.format("%d s", math.ceil(breath)) }, where, { "Pockets", string.format("%d of %d", reached, cfg.breath_pockets) }, { "Zombies", #Zombies.list } },
    }
end

local function score(): number
    return Score.extra + reached * FOR_A_POCKET + Score.kills * FOR_A_KILL + tanks * FOR_A_TANK + (if won then FOR_WINNING else 0)
end

function Mode.result(): any
    local best, beaten = Score.best("best_last_breath", score())
    if won then
        Score.did("won_last_breath")
    end
    return {
        title = if won then "You can breathe" elseif choked then "Out of breath" else "Not this time",
        line = if won then "The wind has turned" else "The bad air is still there",
        stats = {
            { "Score", score() },
            { "Pockets reached", string.format("%d of %d", reached, cfg.breath_pockets) },
            { "Air tanks", tanks },
            { "Your kills", Score.kills },
            { "People lost", Zombies.stats.killed },
            { "You lasted", Score.time() },
        },
        best = tostring(best),
        new_best = beaten,
    }
end

-- The haze: one see-through sheet over everything, thicker as you run out.
if kit ~= nil then
    kit.hud(function()
        if not running() or inside or cfg.breath_haze == 0 or kit.busy() then
            return
        end
        local short = 1 - breath / cfg.breath_seconds
        local thick = (0.12 + 0.4 * short * short) * cfg.breath_haze / 100
        kit.draw.rect(0, 0, kit.draw.width(), 1080, { Look.BREATH_DEEP[1], Look.BREATH_DEEP[2], Look.BREATH_DEEP[3], thick })
    end)
end

-- What the test runs can jump to; see core/trial.luau.
local going_to: Pocket? = nil

local function leave_with(seconds: number): (string, number) -> boolean
    return function(player, try)
        local p = pocket
        if try == 1 and p ~= nil and inside then
            p.closes = Game.now -- or you would breathe in again
        end
        breath = seconds
        return not inside
    end
end

Mode.trial = {
    settings = { breath_distance = 120, breath_further = 10, breath_pockets = 4, breath_seconds = 45, breath_open = 20 },
    steps = {
        {
            name = "The next pocket of fresh air",
            run = function(player, try)
                local p = pocket
                if try == 1 then
                    going_to = nil
                end
                if p == nil then
                    return false
                elseif p.closes == nil and going_to ~= p then
                    going_to = p
                    Travel.to(player, p.x, p.y, p.z)
                elseif p.closes ~= nil then
                    if going_to == p then
                        return true
                    end
                    p.closes = Game.now
                end
                return false
            end,
        },
        { name = "Nearly out of breath", run = leave_with(12) },
        { name = "Out of breath", run = leave_with(0) },
    },
    win = function()
        reached = cfg.breath_pockets
        won = true
        Outbreak.finish("The wind turns and blows the bad air out to sea. You made it")
    end,
    lose = function(player)
        choked = true
        Outbreak.finish(string.format("You ran out of breath. You made it to %d of %d", reached, cfg.breath_pockets))
        Game.knock_over(player, DOWN_MS)
    end,
}

return Mode
