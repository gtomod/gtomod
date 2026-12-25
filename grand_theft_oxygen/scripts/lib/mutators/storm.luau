-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A thunderstorm for as long as the mode lasts. The game picks its own weather again afterwards.

local Game = require("@/core/game")
local Host = require("@/host")

local AGAIN_EVERY = 10.0 -- seconds; story scripts may change it
local FLASH_FROM, FLASH_TO = 6.0, 16.0

local thunder = Host.hash("thunder")
local next_at, flash_at = 0.0, 0.0

return {
    start = function()
        next_at, flash_at = 0.0, Game.now + FLASH_FROM
    end,
    tick = function()
        if Game.now >= next_at then
            next_at = Game.now + AGAIN_EVERY
            Game.call("MISC::SET_CURR_WEATHER_STATE", "u32,u32,f32,b->", thunder, thunder, 1.0, true)
        end
        if Game.now >= flash_at then
            flash_at = Game.now + FLASH_FROM + math.random() * (FLASH_TO - FLASH_FROM)
            Game.call("MISC::FORCE_LIGHTNING_FLASH", "->")
        end
    end,
    stop = function()
        Game.call("MISC::CLEAR_OVERRIDE_WEATHER", "->")
        Game.call("MISC::CLEAR_WEATHER_TYPE_PERSIST", "->")
        Game.call("MISC::_SET_WEATHER_TYPE_FROZEN", "b->", false)
    end,
}
