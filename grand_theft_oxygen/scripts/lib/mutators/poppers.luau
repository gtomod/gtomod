-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A dying zombie goes off like a party popper.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Sounds = require("@/core/joined_screens")("ui/sounds")

local COLORS = { Look.YELLOW, Look.RED, Look.TEAL, Look.BLUE, Look.BREATH_DEEP }
local PIECES = 14

local on = false

Events.on("died", function(z)
    if not on or not Game.exists(z.ped) then
        return
    end
    local x, y, height = Game.position(z.ped)
    if x == nil then
        return
    end
    for i = 1, PIECES do
        local turn = i / PIECES * math.pi * 2
        local speed = 1.5 + math.random() * 2
        Puffs.add({ x = x, y = y, z = height + 0.4, vx = math.cos(turn) * speed, vy = math.sin(turn) * speed, vz = 0.5 + math.random() * 2.5, life = 1.3, size = 0.35, thick = 0.95, color = COLORS[i % #COLORS + 1] })
    end
    Sounds.at("pop.wav", z.ped)
end)

return {
    start = function()
        on = true
    end,
    stop = function()
        on = false
    end,
}
