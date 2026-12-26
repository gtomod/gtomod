-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Gator Gus: flops forward and sends everyone around the landing flying.

local Game = require("@/core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")

local FORWARD = 5.0 -- metres a second
local UP = 4.0
local PUSHES_FOR = 0.25
local LANDS_AT = 0.9
local AROUND = 3.5 -- metres
local FLING = 6.0
local DAMAGE = 35
local TO_YOU = 15

return {
    label = "Belly Bounce",
    help = "Gator Gus. Sends people flying where he lands.",
    sound = "boing.wav",
    reach = 4.5,
    warn = 1.0,
    lasts = 1.4,
    frame = function(use, into)
        if into < PUSHES_FOR then
            Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", use.z.ped, use.dx * FORWARD, use.dy * FORWARD, UP)
        elseif into >= LANDS_AT and not use.landed then
            use.landed = true
            for i = 0, 9 do
                local turn = i / 10 * math.pi * 2
                Puffs.add({ x = use.x, y = use.y, z = use.height - 0.7, vx = math.cos(turn) * 5, vy = math.sin(turn) * 5, vz = 0.3, life = 0.8, size = 1.0, thick = 0.8, color = Look.DUST })
            end
            for _, who in use.near(AROUND) do
                use.throw(who.ped, who.dx * FLING, who.dy * FLING, 5.0)
                use.hurt(who.ped, if who.ped == use.player then TO_YOU else DAMAGE)
            end
        end
        return nil
    end,
}
