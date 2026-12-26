-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: indoors the air is stale, so zombies there last longer and more of their victims turn.
-- "Indoors" is whatever the game itself counts as an interior.

local Events = require("@/core/events")
local Fog = require("@/core/joined_extras")("addons/fog")
local Game = require("@/core/game")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local CHECK_EVERY = 1.0 -- seconds

Settings.switch({ tab = "Air", key = "stale_air", label = "Stale air indoors", help = "Zombies last longer and spread more inside buildings.", default = true })
Settings.number({ tab = "Air", key = "stale_life", label = "Indoor lifetime", help = "How long they last on indoor air. 100 is the same as outdoors.", unit = "%", default = 200, min = 100, max = 500, step = 25, presets = { 100, 150, 200, 300, 500 } })
Settings.number({ tab = "Air", key = "stale_spread", label = "Indoor chance to turn", help = "Multiplies the chance that a victim turns. 100 is the same as outdoors.", unit = "%", default = 200, min = 100, max = 500, step = 25, presets = { 100, 150, 200, 300, 500 } })

local cfg = Rules.values
local next_check = 0.0

local function indoors(ped: string): boolean
    local interior = Game.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped)
    return type(interior) == "number" and interior ~= 0 and Game.call("INTERIOR::IS_VALID_INTERIOR", "i32->b", interior) == true
end

Events.on("tick", function()
    if Game.now < next_check then
        return
    end
    next_check = Game.now + CHECK_EVERY
    local fog_life, fog_spread = Fog.life(), Fog.spread()
    for _, z in Zombies.everyone() do
        local stale = cfg.stale_air and Game.exists(z.ped) and indoors(z.ped)
        z.air_use = 1 / (if stale then math.max(cfg.stale_life / 100, fog_life) else fog_life) -- fog comes in too, but it does not add up
        z.spread = (if stale then math.max(cfg.stale_spread / 100, fog_spread) else fog_spread) * (if z.traits ~= nil then z.traits.spread else 1)
    end
end)

return true
