-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Gray: nothing gives it away until it is close to you or to the one it is after. Then it goes for them.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Zombies = require("@/core/zombies")

local WAKES = 5.0 -- metres
local RUSH = 1.9 -- times as fast from then on

local Trick = {}

function Trick.start(z: Zombies.Zombie)
    z.hidden = true
    Events.fire("hides", z)
end

local function wake(z: Zombies.Zombie)
    z.hidden = false
    local traits = table.clone(z.traits :: Zombies.Traits)
    traits.speed *= RUSH
    Zombies.set_traits(z, traits)
    Events.fire("shows", z)
end

local function near(ped: string?, x: number, y: number, z: number): boolean
    if ped == nil or not Game.exists(ped) then
        return false
    end
    local px, py, pz = Game.position(ped)
    return px ~= nil and Game.distance(x, y, z, px, py, pz) < WAKES
end

function Trick.frame(z: Zombies.Zombie)
    if not z.hidden then
        return
    end
    local x, y, height = Game.position(z.ped)
    if x ~= nil and (near(Game.call("PLAYER::PLAYER_PED_ID", "->h"), x, y, height) or near(z.target, x, y, height)) then
        wake(z)
    end
end

Trick.hit = function(z: Zombies.Zombie)
    if z.hidden then
        wake(z)
    end
end

return Trick
