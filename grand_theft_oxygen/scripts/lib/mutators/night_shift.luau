-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Night for as long as the mode lasts. Your own time of day comes back afterwards.

local Game = require("@/core/game")

local DARK_FROM, DARK_TO = 22, 4 -- hours
local EVERY = 5.0

local next_at = 0.0
local before: { hour: number, minute: number }? = nil

local function set(hour: number, minute: number)
    Game.call("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", hour, minute, 0, false)
end

return {
    start = function()
        next_at, before = 0.0, nil
    end,
    tick = function()
        if Game.now < next_at then
            return
        end
        next_at = Game.now + EVERY
        local hour = Game.call("CLOCK::GET_CLOCK_HOURS", "->i32")
        if type(hour) == "number" and hour < DARK_FROM and hour >= DARK_TO then
            if before == nil then
                before = { hour = hour, minute = Game.call("CLOCK::GET_CLOCK_MINUTES", "->i32") or 0 }
            end
            set(DARK_FROM, 30)
        end
    end,
    stop = function()
        if before ~= nil then
            set(before.hour, before.minute)
            before = nil
        end
    end,
}
