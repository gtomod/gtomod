-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Overtime Otis: his water jug glugs, then a blast of water knocks people down.

local Game = require("@/core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")

local REACH = 8.0
local WIDTH = 0.75
local PUSH = 7.0 -- metres a second
local DAMAGE = 8
local CHEST = 0.5

return {
    label = "Water Cooler Burst",
    help = "Overtime Otis. Knocks people down.",
    sound = "glug.wav",
    reach = 6.5,
    warn = 1.4,
    lasts = 1.0,
    warning = function(use)
        if math.random() < 0.25 then
            Puffs.add({ x = use.x, y = use.y, z = use.height + 0.9, size = 0.3, thick = 0.9, color = Look.WATER, life = 0.8 })
        end
    end,
    start = function(use)
        Game.call("FIRE::STOP_FIRE_IN_RANGE", "v3,f32->", use.x, use.y, use.height, REACH)
    end,
    frame = function(use, into)
        for _ = 1, 2 do
            Puffs.add({
                x = use.x + use.dx * 0.5,
                y = use.y + use.dy * 0.5,
                z = use.height + CHEST,
                vx = use.dx * 11 + (math.random() - 0.5) * 3,
                vy = use.dy * 11 + (math.random() - 0.5) * 3,
                vz = 0.2,
                life = 0.7,
                size = 0.9,
                thick = 0.9,
                color = Look.WATER,
            })
        end
        for _, who in use.near(REACH) do
            local ahead = who.dx * use.dx + who.dy * use.dy
            if not use.done[who.ped] and ahead > WIDTH and who.distance < into * 11 then
                use.done[who.ped] = true
                use.throw(who.ped, use.dx * PUSH, use.dy * PUSH, 2.0)
                use.hurt(who.ped, DAMAGE)
            end
        end
        return nil
    end,
}
