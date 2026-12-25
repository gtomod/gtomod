-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Short sounds from assets/sounds, quieter the further off they are.

local Game = require("@/core/game")
local Host = require("@/host")
local Settings = require("@/core/settings")

local HEARD = 45.0 -- metres

Settings.number({ tab = "Display", key = "sound_volume", label = "Sound effects", help = "Bites and special powers. 0 is off.", unit = "%", default = 80, min = 0, max = 200, step = 10, presets = { 0, 40, 80, 120, 200 } })

local Sounds = {}

-- `loud` makes one quieter than the rest, 1 when left out.
function Sounds.at(file: string, ped: string, loud: number?)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Settings.values.sound_volume <= 0 or not Game.exists(player) or not Game.exists(ped) then
        return
    end
    local x, y, z = Game.position(ped)
    local px, py, pz = Game.position(player)
    if x == nil or px == nil then
        return
    end
    local volume = (1 - Game.distance(x, y, z, px, py, pz) / HEARD) * Settings.values.sound_volume / 100 * (loud or 1)
    if volume > 0 then
        Host.play_sound("@/assets/sounds/" .. file, volume)
    end
end

return Sounds
