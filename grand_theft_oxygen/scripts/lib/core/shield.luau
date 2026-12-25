-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- How a zombie is kept from dying of bullets, so that what a bullet does is up to us.
--
-- The hard way is the game's own protection: the bullet does nothing at all, and nobody bleeds. The other way lets it
-- hit like any bullet, with the game's own blood, and takes nearly all of its harm away. If that turns out not to work
-- in a game, the hard way comes back by itself; "Bullets really hit" on the Display page switches it off by hand.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Shots = require("@/core/shots")

local PROOF_BULLET = 0x1 -- the game's bit for bullets
local TYPES = { 4, 5 } -- the game's damage types: bullets, and rubber ones
local NO_CRITICAL_HITS = 209 -- the game's flag: a shot in the head is not the end by itself
local PART = 0.01 -- of the harm; with none at all the game might not count it as a hit
local SCRATCH = 5 -- health; what a bullet may still take, and what we give back
local JUST_NOW = 0.3 -- seconds after your bullet hit
local LEAKS = 2 -- bullets that did real harm before the hard way comes back
local LOGGED = 6

local cfg = Rules.values
local soft: { [string]: boolean } = {} -- those that bullets really hit
local struck: { [string]: number } = {}
local leaks, noted = 0, 0
local listeners: { () -> () } = {}

local Shield = {}

Settings.switch({ tab = "Display", key = "real_hits", label = "Bullets really hit", help = "Brings the game's own blood. Off, zombies only stagger. They die of the same things.", default = true })

-- Whether bullets go in. Without the game's blood there is no reason for it.
function Shield.real(): boolean
    return cfg.real_hits and leaks < LEAKS and cfg.blood ~= "None" and cfg.blood ~= "Cartoony"
end

-- Protects one from bullets, or stops doing so.
function Shield.set(ped: string, on: boolean)
    local real = on and Shield.real()
    Game.call("ENTITY::SET_ENTITY_PROOFS", "h,u32,b->", ped, if on and not real then PROOF_BULLET else 0, false)
    if real or soft[ped] then
        for _, kind in TYPES do
            Game.call("PED::_SET_PED_DAMAGE_TYPE_MODIFIER", "h,i32,f32->", ped, kind, if real then PART else 1.0)
        end
        Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, NO_CRITICAL_HITS, real)
    end
    soft[ped] = if real then true else nil
end

-- Your bullet has just hit it.
function Shield.struck(ped: string)
    if soft[ped] then
        struck[ped] = Game.now
    end
end

local function changed()
    for _, fn in listeners do
        fn()
    end
end

-- Whether health it has just lost is only what is left of your bullet, which does not count.
function Shield.absorbs(ped: string, lost: number): boolean
    if not soft[ped] or struck[ped] == nil or Game.now - struck[ped] > JUST_NOW then
        return false
    elseif noted < LOGGED then
        noted += 1
        Host.log(string.format("real hit: the bullet took %d health", lost))
    end
    Game.call("ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", ped) -- or what others do to it next would count as yours
    if lost > SCRATCH then
        Shield.leaked("your bullet took " .. lost)
        return false
    end
    return true
end

-- A bullet did real harm although it should not.
function Shield.leaked(why: string)
    if not Shield.real() then
        return
    end
    leaks += 1
    Host.log("real hits: " .. why .. (if leaks < LEAKS then "" else ", so zombies are fully protected from bullets again and the game shows less blood"))
    if leaks >= LEAKS then
        changed()
    end
end

Events.on("died", function(z, cause)
    if cause ~= "shot" or not soft[z.ped] or Shots.cops_hurt() then
        return
    end
    local killer = Game.call("PED::GET_PED_SOURCE_OF_DEATH", "h->h", z.ped)
    if Game.valid(killer) and Game.exists(killer) and Game.is_cop(killer) then
        Shield.leaked("the police shot one dead")
    end
end)
Events.on("body_gone", function(z)
    soft[z.ped], struck[z.ped] = nil, nil
end)
Events.on("ended", function()
    table.clear(soft)
    table.clear(struck)
end)

-- After this, everybody's protection has to be set again.
function Shield.on_change(fn: () -> ())
    table.insert(listeners, fn)
end

Shots.on_change(changed)
Settings.on_change("real_hits", function()
    leaks = 0
    changed()
end)
Settings.on_change("blood", changed)

return Shield
