-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: a zombie that fell and stays down is put back on its feet. If that does not help after some tries it drops
-- dead, so that an outbreak can always end.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Hits = require("@/core/hits")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local LOOK_EVERY = 0.5
local AGAIN_AFTER = 3.0 -- seconds to get going before the next try
local TRIES = 3
local STANDS = 15.0 -- seconds on its feet until a fall is over: down again before that, and the tries go on where they were
local LIFT = 0.6 -- metres, from the second try on: it may be stuck in something

Settings.number({ tab = "Zombies", key = "get_up", label = "Fallen ones get up within", help = "One that stays down longer is put on its feet. 0 leaves them.", unit = " s", default = 6, min = 0, max = 30, step = 1, presets = { 0, 4, 6, 10, 20 } })

Settings.switch({ tab = "Zombies", key = "wounds_no_stop", label = "Wounds don't stop them", help = "The game keeps badly hurt people on the ground. Zombies get up all the same.", default = true })

local YOURS_FOR = 10.0 -- seconds before it went down: whoever hurt it then has killed it, when it never gets up again
local ALL = 10000 -- harm that is meant to kill

type Fall = { since: number, tries: number, next_at: number, yours: boolean?, up_at: number? }

local cfg = Rules.values
local falls: { [any]: Fall } = {}
local next_look = 0.0

local function is_down(ped: string): boolean
    return Game.call("PED::IS_PED_RAGDOLL", "h->b", ped) == true or Game.call("PED::_IS_PED_LYING_DOWN", "h->b", ped) == true
end

local function help_up(z: Zombies.Zombie, fall: Fall)
    fall.tries += 1
    fall.next_at = Game.now + AGAIN_AFTER
    if fall.tries > 1 and cfg.wounds_no_stop then
        local health = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped)
        Game.call("PED::REVIVE_INJURED_PED", "h->", z.ped)
        Zombies.no_wounds(z.ped)
        if type(health) == "number" and health > 0 then -- it gets up, but no healthier
            Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", z.ped, health, Game.NOBODY, false, false)
        end
    end
    if fall.tries > 1 then
        local x, y, height = Game.position(z.ped)
        if x ~= nil then
            Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", z.ped, x, y, height + LIFT, false, false, false, 0.0)
        end
    end
    Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", z.ped, false, false)
    z.target, z.tasked_at = nil, -100.0
    local _, _, height = Game.position(z.ped)
    Host.log(string.format("get up: one was down for %.0f s, try %d, evolved %s, health %d%%, height %.1f, badly hurt %s", Game.now - fall.since, fall.tries, tostring(z.evolved), math.floor(Zombies.health_left(z) * 100), height, tostring(Game.call("PED::IS_PED_INCAPACITATED", "h->b", z.ped) == true)))
end

Events.on("tick", function()
    if Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    if Zombies.is_ending() then
        return
    end
    for _, z in Zombies.list do
        if Zombies.is_lying(z) or z.hidden or z.lame or not Game.exists(z.ped) or Game.dead(z.ped) then
            falls[z] = nil
            continue
        end
        local fall = falls[z]
        if Game.now < z.busy_until or not is_down(z.ped) then
            if fall ~= nil then
                fall.up_at = fall.up_at or Game.now
                if fall.tries == 0 or Game.now - (fall.up_at :: number) >= STANDS then
                    falls[z] = nil
                end
            end
            continue
        end
        if fall ~= nil and fall.up_at ~= nil then
            fall.since, fall.next_at, fall.yours, fall.up_at = Game.now, 0.0, nil, nil
        end
        if fall == nil then
            falls[z] = { since = Game.now, tries = 0, next_at = 0.0, yours = nil }
        elseif cfg.get_up > 0 and Game.now - fall.since >= cfg.get_up and Game.now >= fall.next_at and fall.tries < TRIES then
            help_up(z, fall)
        end
    end
end)

Zombies.add_rule(function(z)
    local fall = falls[z]
    if fall == nil or cfg.get_up <= 0 or z.boss or fall.up_at ~= nil or fall.tries < TRIES or Game.now < fall.next_at or Game.now - fall.since < cfg.get_up then
        return nil
    elseif fall.yours == nil and Hits.lately(z, Game.now - fall.since + YOURS_FOR) then -- it went down because of you
        fall.yours, fall.next_at = true, Game.now + 1
        Hits.bonus(z, ALL, Game.call("PLAYER::PLAYER_PED_ID", "->h") :: any)
        return nil
    end
    return "a fall"
end)

local function forget(z)
    falls[z] = nil
end
Events.on("died", forget)
Events.on("removed", forget)
Events.on("ended", function()
    table.clear(falls)
end)

return true
