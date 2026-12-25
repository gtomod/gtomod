-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- One key for whatever a mode has for you to do, such as putting up a board.

local Host = require("@/host")
local Settings = require("@/core/settings")

Settings.choice({ tab = "Keys", key = "use_key", label = "Do it", help = "Boards in Safehouse, the list in Last Bus Out, what you keep in Rounds. D-pad left on a controller.", default = "Z", was = { "B", "X" }, unless = { "power_key" }, options = { "Z", "B", "G", "X", "MOUSE4", "NUMPAD4" } })

local UseKey = {}

function UseKey.pressed(): boolean
    if Host.screens ~= nil and Host.screens.busy() then
        return false -- the key is for the panel or a list
    end
    return Host.key_pressed(Settings.values.use_key) or Host.button_pressed("DPAD_LEFT")
end

function UseKey.name(): string
    return Settings.values.use_key
end

return UseKey
