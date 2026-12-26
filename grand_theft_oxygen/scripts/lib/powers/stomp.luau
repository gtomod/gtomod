-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Patient Zero, once he is big: one foot down, and everybody around it goes flying. The bigger he is, the further
-- it reaches.

local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Settings = require("@/core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")

local AROUND = 1.3 -- metres for every person he is tall
local LEAST = 3.5
local FLING, UP = 8.0, 6.0
local DAMAGE = 60
local TO_YOU = 30
local PIECES = 14

Settings.number({ tab = "Powers", key = "stomp_rest", label = "Rest after he stomps on you", help = "Patient Zero, once he is big. Time for you to get up and get away, or hit back.", unit = " s", default = 9, min = 3, max = 30, step = 1, presets = { 3, 6, 9, 15 } })

return {
    label = "Stomp",
    help = "Patient Zero, once he is big. Everybody around his foot goes flying.",
    sound = "gust.wav",
    reach = 5.5,
    warn = 0.9,
    lasts = 0.8,
    rest = 3.0,
    start = function(use)
        local reach = math.max(LEAST, AROUND * use.z.size)
        Sounds.at("stomp.wav", use.z.ped)
        for i = 1, PIECES do
            local turn = i / PIECES * math.pi * 2
            local speed = reach / 0.8
            Puffs.add({ x = use.x, y = use.y, z = use.height - 0.7, vx = math.cos(turn) * speed, vy = math.sin(turn) * speed, vz = 0.4, life = 0.9, size = 0.8 + 0.3 * use.z.size, thick = 0.85, color = Look.DUST })
        end
        for _, who in use.near(reach) do
            use.throw(who.ped, who.dx * FLING, who.dy * FLING, UP)
            use.hurt(who.ped, if who.ped == use.player then TO_YOU else DAMAGE)
            if who.ped == use.player then
                use.rest(Settings.values.stomp_rest)
            end
        end
    end,
}
