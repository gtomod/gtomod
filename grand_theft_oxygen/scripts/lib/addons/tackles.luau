-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: the tackle. A zombie a few metres off stops, crouches and growls, and then leaps at the place where you
-- stood. Step aside, or shoot it while it crouches, and it lands on its face. If it hits you, you go down with it on top.
-- One at a time, with a rest before the next one, whoever it comes from.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Rules = require("@/core/rules")
local Ride = require("@/core/joined_2")("core/ride")
local Settings = require("@/core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Throws = require("@/core/joined_2")("core/throws")
local Zombies = require("@/core/zombies")

local NEAREST, FURTHEST = 3.2, 6.5 -- metres it tackles from
local LEVEL = 1.2 -- metres it may stand above or below you
local CROUCHES = 0.8 -- seconds of warning
local AIMS_UNTIL = 0.55 -- seconds; after that it leaps at where you were
local LEAPS = 0.75 -- seconds in the air at most
local SPEED, UP, FALLS = 9.0, 2.4, 7.0 -- metres a second, the last one every second
local HITS_WITHIN = 1.15 -- metres
local FLINGS, FLINGS_UP = 3.5, 1.2 -- metres a second you go backward
local ON_ITS_FACE_MS = 1300
local FIRST_AFTER = 12.0 -- seconds into an outbreak
local PLAIN_PERCENT = 30 -- how many of those that have not evolved try it when they can
local THINKS_AGAIN = 6.0 -- seconds until such a one may try after all
local TELL_TIMES = 2

Settings.switch({ tab = "Zombies", key = "tackles", label = "Tackles", help = "They leap at you and knock you down. Step aside when one crouches.", default = true })
Settings.number({ tab = "Zombies", key = "tackle_rest", label = "Time between tackles", help = "From one tackle to the next, whichever zombie does it.", unit = " s", default = 20, min = 5, max = 120, step = 1, presets = { 10, 20, 40, 60 } })

type Tackle = { z: Zombies.Zombie, player: string, since: number, health: number, dx: number, dy: number, leaps: boolean, from: number, nearest: number }

local cfg = Rules.values
local now_on: Tackle? = nil
local next_at = 0.0
local told = 0
local thinks: { [Zombies.Zombie]: number } = {}

local Tackles = {}

-- True while one crouches to leap at you.
function Tackles.warns(): boolean
    return now_on ~= nil and not now_on.leaps
end

local function health(ped: string): number
    return Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped) or 0
end

local function toward(z: Zombies.Zombie, player: string): (number?, number, number, number)
    local x, y, height = Game.position(z.ped)
    local px, py, pz = Game.position(player)
    if x == nil or px == nil then
        return nil, 0, 0, 0
    end
    local dx, dy = px - x, py - y
    local flat = math.max(math.sqrt(dx * dx + dy * dy), 0.01)
    return flat, dx / flat, dy / flat, math.abs(pz - height)
end

local function face(ped: string, dx: number, dy: number)
    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, math.atan2(-dx, dy))
end

local function over(t: Tackle, how: string)
    now_on = nil
    next_at = Game.now + cfg.tackle_rest
    t.z.still_until = math.min(t.z.still_until, Game.now)
    t.z.tasked_at = -100.0
    Host.log(string.format("tackle from %.1f m: %s", t.from, how))
end

Zombies.add_habit(function(z, target, distance): boolean
    if not cfg.tackles or not cfg.grabs or now_on ~= nil or Game.now < next_at then
        return false
    end
    if distance < NEAREST or distance > FURTHEST or z.size > 1 or z.boss or z.headless or Game.now < z.bite_at then
        return false
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if target ~= player or not Grab.can_hold(player, player) or Game.in_vehicle(player) or (cfg.car_is_safe and Ride.is_beside(player)) then
        return false
    end
    if not z.evolved then
        if Game.now < (thinks[z] or 0) then
            return false
        end
        thinks[z] = Game.now + THINKS_AGAIN
        if math.random() * 100 >= PLAIN_PERCENT then
            return false
        end
    end
    local flat, dx, dy, steps = toward(z, player)
    if flat == nil or steps > LEVEL or Game.call("PED::IS_PED_RAGDOLL", "h->b", player) == true or Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", z.ped, player, true, false) == false then
        return false
    end
    now_on = { z = z, player = player, since = Game.now, health = health(z.ped), dx = dx, dy = dy, leaps = false, from = flat, nearest = flat }
    Zombies.hold(z, CROUCHES + LEAPS)
    Sounds.at("wheeze.wav", z.ped)
    if told < TELL_TIMES then
        told += 1
        Notices.say("That one is about to leap at you! Step aside")
    end
    return true
end)

local function carry_on(t: Tackle)
    local ped = t.z.ped
    if not Game.exists(ped) or Game.dead(ped) or not Game.exists(t.player) or Game.dead(t.player) then
        over(t, "somebody died")
        return
    end
    local flat, dx, dy, steps = toward(t.z, t.player)
    if flat == nil or Game.in_vehicle(t.player) or not Grab.can_hold(t.player, t.player) then
        over(t, "it could not go on")
        return
    end
    local into = Game.now - t.since
    if not t.leaps then
        if health(ped) < t.health or Game.call("PED::IS_PED_RAGDOLL", "h->b", ped) == true then
            over(t, "you stopped it")
            return
        end
        if into < AIMS_UNTIL then
            t.dx, t.dy = dx, dy
        end
        face(ped, t.dx, t.dy)
        if into < CROUCHES then
            return
        end
        t.leaps = true
        t.since, into = Game.now, 0
    end
    t.nearest = math.min(t.nearest, flat)
    if flat <= HITS_WITHIN and steps <= LEVEL then
        Throws.throw(t.player, t.dx * FLINGS, t.dy * FLINGS, FLINGS_UP)
        Sounds.at("stomp.wav", ped)
        over(t, "hit you")
        Zombies.tackled(t.z, t.player)
        return
    end
    if into >= LEAPS then
        Game.knock_over(ped, ON_ITS_FACE_MS)
        over(t, string.format("missed you by %.1f m", t.nearest))
        return
    end
    face(ped, t.dx, t.dy)
    Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", ped, t.dx * SPEED, t.dy * SPEED, UP - FALLS * into)
end

Events.on("tick", function()
    if now_on ~= nil then
        carry_on(now_on)
    end
end)
Events.on("started", function()
    now_on, told = nil, 0
    next_at = Game.now + math.min(FIRST_AFTER, cfg.tackle_rest)
    table.clear(thinks)
end)
Events.on("removed", function(z)
    thinks[z] = nil
end)
Events.on("died", function(z)
    thinks[z] = nil
end)
Events.on("ended", function()
    now_on = nil
    table.clear(thinks)
end)

return Tackles
