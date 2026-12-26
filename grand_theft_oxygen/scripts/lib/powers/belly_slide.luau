-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Snorkel Sid: throws himself on his belly and slides along on his own puddle, bowling people over.

local Game = require("@/core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")

local SPEED = 10.0 -- metres a second at the start
local SLOWS = 3.0 -- metres a second, every second
local WIDTH = 1.5 -- metres
local FLING = 5.0
local DAMAGE = 40
local TO_YOU = 15
local STUCK_AFTER = 0.4 -- seconds without getting anywhere
local LASTS = 1.8
local SPLASHES = 0.06 -- seconds from one to the next

return {
    label = "Belly Slide",
    help = "Snorkel Sid. Slides a long way and bowls people over.",
    sound = "splash.wav",
    reach = 13.0,
    warn = 1.1,
    lasts = LASTS,
    warning = function(use)
        if math.random() < 0.3 then
            Puffs.add({ x = use.x + use.dx, y = use.y + use.dy, z = use.height - 0.8, size = 0.7, thick = 0.8, color = Look.WATER, life = 1.0 })
        end
    end,
    start = function(use)
        use.moved_at, use.last_x, use.last_y, use.splash_at = 0, use.x, use.y, 0
        Game.knock_over(use.z.ped, math.floor(LASTS * 1000)) -- lying down, he slides
    end,
    frame = function(use, into)
        local speed = SPEED - SLOWS * into
        Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", use.z.ped, use.dx * speed, use.dy * speed, -0.5)
        if into >= use.splash_at then
            use.splash_at = into + SPLASHES
            local side = if math.random() < 0.5 then 1 else -1
            Puffs.add({ x = use.x, y = use.y, z = use.height - 0.6, vx = -use.dy * side * 2.5, vy = use.dx * side * 2.5, vz = 1.0, life = 0.8, size = 0.7, thick = 0.8, color = Look.WATER })
        end
        if math.sqrt((use.x - use.last_x) ^ 2 + (use.y - use.last_y) ^ 2) > 0.5 then
            use.moved_at, use.last_x, use.last_y = into, use.x, use.y
        elseif into - use.moved_at > STUCK_AFTER then
            return true -- he has run into something
        end
        for _, who in use.near(WIDTH) do
            if not use.done[who.ped] then
                use.done[who.ped] = true
                use.throw(who.ped, use.dx * FLING, use.dy * FLING, 3.0)
                use.hurt(who.ped, if who.ped == use.player then TO_YOU else DAMAGE)
            end
        end
        return nil
    end,
}
