-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Vacuum Viv: empties the bag. For a few seconds the zombies inside the cloud use up no air.

local Game = require("@/core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Zombies = require("@/core/zombies")

local ACROSS = 5.0 -- metres from its middle to its edge
local MOST_SAVED = 8.0 -- seconds of air one zombie can save in its whole life, so outbreaks still burn out
local SMOKE_GRENADE = 13 -- the game's own grey smoke

local saved: { [any]: number } = setmetatable({}, { __mode = "k" }) :: any

return {
    needs = "zombies",
    label = "Dust Cloud",
    help = "Vacuum Viv. Zombies inside use up no air.",
    sound = "vacuum.wav",
    reach = 12.0,
    warn = 1.0,
    lasts = 6.0,
    start = function(use)
        use.at = { use.x, use.y, use.height }
        use.z.still_until = Game.now -- she carries on while it hangs there
        use.z.tasked_at = -100.0
        Game.call("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", use.x, use.y, use.height - 0.8, SMOKE_GRENADE, 0.0, false, false, 0.0)
    end,
    frame = function(use, into, dt)
        local x, y, height = use.at[1], use.at[2], use.at[3]
        use.next = use.next or 0
        if into >= use.next then
            use.next = into + 0.16
            local turn, out = math.random() * math.pi * 2, math.sqrt(math.random()) * ACROSS * 0.8
            Puffs.add({ x = x + math.cos(turn) * out, y = y + math.sin(turn) * out, z = height + math.random() * 1.2 - 0.6, vz = 0.15, life = 2.5, size = 2.6, thick = 0.75, color = Look.DUST })
        end
        for _, z in Zombies.everyone() do
            if Game.exists(z.ped) then
                local zx, zy, zz = Game.position(z.ped)
                if zx ~= nil and Game.distance(zx, zy, zz, x, y, height) < ACROSS then
                    local breath = dt * z.air_use
                    local so_far = (saved[z] or 0) + breath
                    if so_far <= MOST_SAVED then
                        saved[z] = so_far
                        z.breathed = math.max(0, z.breathed - breath) -- gives back this frame's breath
                    end
                end
            end
        end
        return nil
    end,
}
