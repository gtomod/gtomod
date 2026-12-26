-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Barbecue Barry: a short burst of fire out of his mouth. Rain puts it out.

local Game = require("@/core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Rules = require("@/core/rules")

local REACH = 7.0
local WIDTH = 0.8 -- how squarely in front of him you have to be; 1 is dead ahead
local BURNS_FOR = 2.5 -- seconds
local DAMAGE = 30
local TO_YOU = 20
local MOUTH = 0.65
local TOO_WET = 0.15

return {
    label = "Fire Burp",
    help = "Barbecue Barry. Rain puts it out.",
    sound = "burp.wav",
    reach = 6.0,
    warn = 1.2,
    lasts = 4.0,
    stopped = function(): string?
        local rain = Game.call("MISC::GET_RAIN_LEVEL", "->f32")
        return if type(rain) == "number" and rain > TOO_WET then "The rain put Barry's fire out" else nil
    end,
    warning = function(use)
        Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", use.x + use.dx * 0.4, use.y + use.dy * 0.4, use.height + MOUTH, 255, 120, 20, 3.0, 6.0)
        if math.random() < 0.2 then
            Puffs.add({ x = use.x + use.dx * 0.3, y = use.y + use.dy * 0.3, z = use.height + MOUTH, size = 0.4, thick = 0.7, color = Look.SMOKE })
        end
    end,
    -- The fire comes out for the first 1.2 seconds. After that it only puts out whoever is still alight.
    frame = function(use, into)
        if into < 1.2 then
            local swing = math.sin(into * 6) * 0.15
            for _, color in { Look.FIRE, Look.FLAME } do
                Puffs.add({
                    x = use.x + use.dx * 0.5,
                    y = use.y + use.dy * 0.5,
                    z = use.height + MOUTH,
                    vx = (use.dx - use.dy * swing) * 9,
                    vy = (use.dy + use.dx * swing) * 9,
                    vz = 0.3 + math.random() * 0.6,
                    life = 0.7,
                    size = 0.9,
                    thick = 0.95,
                    color = color,
                })
            end
            Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", use.x + use.dx * 2.5, use.y + use.dy * 2.5, use.height + 0.8, 255, 130, 30, 8.0, 14.0)
            for _, who in use.near(REACH) do
                local ahead = who.dx * use.dx + who.dy * use.dy
                if not use.done[who.ped] and ahead > WIDTH and who.distance < into * 9 then
                    use.done[who.ped] = Game.now
                    if who.ped ~= use.player or not Rules.values.harmless then
                        Game.call("FIRE::START_ENTITY_FIRE", "h,f32,i32,i32->", who.ped, 0.0, 0, 0)
                    end
                    use.hurt(who.ped, if who.ped == use.player then TO_YOU else DAMAGE)
                end
            end
        else
            use.z.still_until = math.min(use.z.still_until, Game.now)
        end
        for ped, at in use.done do
            if at ~= 0 and Game.now - at > BURNS_FOR then
                use.done[ped] = 0
                if Game.exists(ped) then
                    Game.call("FIRE::STOP_ENTITY_FIRE", "h,b,b->", ped, true, true)
                end
            end
        end
        return nil
    end,
}
