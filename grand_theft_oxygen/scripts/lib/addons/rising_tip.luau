-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: says once in every outbreak that a victim on the ground may not stay there.

local Events = require("@/core/events")
local Notices = require("@/ui/notices")

local told = false

Events.on("started", function()
    told = false
end)
Events.on("stirs", function()
    if not told then
        told = true
        Notices.say("That one is getting up again. Finish them off")
    end
end)

return true
