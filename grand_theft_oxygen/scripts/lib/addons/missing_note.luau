-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: says once per session that the Gruesome look cannot show, when the skins for it are not in the game. Without
-- them those zombies look like anybody else, and it seems as if the look does nothing.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Kinds = require("@/core/kinds")
local Notices = require("@/ui/notices")

local AFTER = 8.0 -- seconds; the start has a message of its own

local at: number? = nil
local told = false

Events.on("started", function()
    if not told and Kinds.gruesome() then
        at = Game.now + AFTER
    end
end)

Events.on("ended", function()
    at = nil
end)

Events.on("tick", function()
    if at == nil or Game.now < at then
        return
    end
    at = nil
    told = true
    local missing = Kinds.missing()
    if missing ~= nil then
        Notices.say(missing .. ". The All-In-One download adds them")
    end
end)
