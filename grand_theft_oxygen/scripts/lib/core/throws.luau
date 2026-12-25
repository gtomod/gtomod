-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Sends people flying: off their feet, with a push for a moment.

local Events = require("@/core/events")
local Game = require("@/core/game")

local PUSHED_FOR = 0.2 -- seconds
local DOWN_MS = 1800 -- how long they stay down

type Thrown = { ped: string, x: number, y: number, up: number, until_when: number }

local thrown: { Thrown } = {}

local Throws = {}

-- x, y and up are metres a second.
function Throws.throw(ped: string, x: number, y: number, up: number)
    Game.knock_over(ped, DOWN_MS)
    table.insert(thrown, { ped = ped, x = x, y = y, up = up, until_when = Game.now + PUSHED_FOR })
end

Events.on("tick", function()
    for i = #thrown, 1, -1 do
        local t = thrown[i]
        if Game.now >= t.until_when or not Game.exists(t.ped) then
            table.remove(thrown, i)
        else
            Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", t.ped, t.x, t.y, t.up)
        end
    end
end)
Events.on("ended", function()
    table.clear(thrown)
end)

return Throws
