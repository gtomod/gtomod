-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The one-line message at the top left, such as "3 infected. Run".

local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local UseKey = require("@/core/joined_2")("core/use_key")

local Notices = {}

local SIZE = 24 -- as large as a question of the guided test

local message = ""
local left = 0.0 -- seconds it stays up

function Notices.say(text: string)
    message = text
    left = 6.0
    Host.log("" .. text)
end

function Notices.tick(step: number)
    left -= step
end

function Notices.draw()
    if left > 0 then
        local wide = Host.text_width(message, SIZE) + 28
        Host.box(24, 68, wide + 6, 46, Look.INK, 8)
        Host.box(27, 71, wide, 40, Look.YELLOW, 6)
        Host.text(41, 76, message, Look.INK, SIZE)
        UseKey.picture(message, Host.box, 24 + wide + 14, 68, 46, Look.INK, Look.CREAM, Look.YELLOW)
    end
end

return Notices
