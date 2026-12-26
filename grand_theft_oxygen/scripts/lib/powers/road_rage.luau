-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Taxi Terry: honks, then charges in a straight line and knocks over whatever is in the way.

local Game = require("@/core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")

local SPEED = 9.0 -- metres a second
local WIDTH = 1.4 -- metres
local FLING = 8.0
local DAMAGE = 60
local TO_YOU = 25
local STUCK_AFTER = 0.4 -- seconds without getting anywhere

return {
    label = "Road Rage",
    help = "Taxi Terry. Honks, then charges in a straight line.",
    sound = "horn.wav",
    reach = 14.0,
    warn = 1.3,
    lasts = 1.8,
    start = function(use)
        use.moved_at, use.last_x, use.last_y = 0, use.x, use.y
    end,
    frame = function(use, into)
        Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", use.z.ped, math.atan2(-use.dx, use.dy))
        Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", use.z.ped, use.dx * SPEED, use.dy * SPEED, -0.5)
        if math.sqrt((use.x - use.last_x) ^ 2 + (use.y - use.last_y) ^ 2) > 0.5 then
            use.moved_at, use.last_x, use.last_y = into, use.x, use.y
            Puffs.add({ x = use.x, y = use.y, z = use.height - 0.8, size = 0.8, thick = 0.7, color = Look.DUST })
        elseif into - use.moved_at > STUCK_AFTER then
            return true -- he has run into something
        end
        for _, who in use.near(WIDTH) do
            if not use.done[who.ped] then
                use.done[who.ped] = true
                use.throw(who.ped, use.dx * FLING, use.dy * FLING, 3.5)
                use.hurt(who.ped, if who.ped == use.player then TO_YOU else DAMAGE)
            end
        end
        return nil
    end,
}
