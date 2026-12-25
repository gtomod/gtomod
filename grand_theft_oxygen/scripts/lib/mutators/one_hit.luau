-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Whatever you do to a zombie finishes it. Bosses only feel it more.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Hits = require("@/core/hits")

local BOSS_HARM = 100

local on = false

Events.on("hit", function(z)
    if on and not Game.dead(z.ped) then
        Hits.bonus(z, if z.boss then BOSS_HARM else 100000, Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    end
end)

return {
    start = function()
        on = true
    end,
    stop = function()
        on = false
    end,
}
