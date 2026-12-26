-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Every hit sends a zombie flying, bullets too.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Throws = require("@/core/joined_2")("core/throws")

local AWAY = 9.0 -- metres a second
local UP = 5.0
local REST = 1.0 -- seconds before the same one can fly again

local on = false
local flew: { [string]: number } = {}

local function launch(z)
    if not on or z.boss or not Game.exists(z.ped) or Game.now < (flew[z.ped] or 0) then
        return
    end
    local x, y = Game.position(z.ped)
    local px, py = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if x == nil or px == nil then
        return
    end
    flew[z.ped] = Game.now + REST
    local dx, dy = x - px, y - py
    local far = math.max(math.sqrt(dx * dx + dy * dy), 0.1)
    Throws.throw(z.ped, dx / far * AWAY, dy / far * AWAY, UP)
    Sounds.at("boing.wav", z.ped)
end

Events.on("hit", launch)
Events.on("reeled", launch)

return {
    start = function()
        on = true
    end,
    stop = function()
        on = false
        table.clear(flew)
    end,
}
