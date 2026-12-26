-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What to do now, large in the upper middle of the screen for a few seconds, and said out loud. A cue without a
-- recording in assets/cues still shows its words.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Settings = require("@/core/settings")
local Stage = require("@/ui/stage")

local WIDE, HIGH = 620, 92
local TOP = 150 -- from the top of a screen that is 1080 high
local STAYS = 4.5 -- seconds

local Cue = {}

local kit = Host.screens
local title, help = "", ""
local until_at = -math.huge
local no_sound = false

-- `voice` is a file in assets/cues, or nil to say nothing.
function Cue.show(big: string, small: string, on_screen: boolean, voice: string?)
    if on_screen then
        title, help, until_at = big, small, Game.now + STAYS
    end
    Host.log(string.format("cue: %s %s", big, small))
    if voice ~= nil and not Host.play_sound("@/assets/cues/" .. voice .. ".wav", Settings.values.radio_volume / 100) and not no_sound then
        no_sound = true
        Host.log("cue: the voice could not play, so it is words only")
    end
end

-- With words, only when those are the ones on the screen.
function Cue.clear(big: string?)
    if big ~= nil and big ~= title then
        return
    end
    until_at = -math.huge
end

if kit ~= nil then
    local last = 0.0
    Stage.hud(function()
        local since = Game.now - last
        last = Game.now
        if Game.now >= until_at or kit.busy() then
            return
        elseif Host.phone_is_out() then -- it would lie over the phone, so it waits
            until_at += since
            return
        end
        local middle = kit.draw.width() / 2
        kit.draw.rect(middle - WIDE / 2, TOP, WIDE, HIGH, Look.INK)
        kit.draw.text(title, middle, TOP + 8, { size = 38, face = "heavy", color = Look.YELLOW, align = "center" })
        kit.draw.text(help, middle, TOP + 54, { size = 24, face = "bold", color = Look.CREAM, align = "center" })
    end)
else
    Events.on("draw", function()
        if Game.now < until_at then
            Host.box(24, 120, 640, 42, Look.INK, 8)
            Host.text(38, 129, title .. " " .. help, Look.YELLOW, 22)
        end
    end)
end

return Cue
