-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: the Unlocks group, and a word on the scorecard when you have earned something. What there is to
-- earn is in unlocks.luau.

local Events = require("@/core/events")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined")("outbreak")
local Settings = require("@/core/settings")
local Unlocks = require("@/core/joined")("unlocks")

local TAB = "Unlocks"

for i, unlock in Unlocks.list do
    Settings.info({
        tab = TAB,
        key = "unlock_" .. i,
        label = unlock.name,
        help = unlock.how,
        has_help = true,
        text = function()
            if Unlocks.open(unlock) then
                return "Yours"
            end
            local have, need = Unlocks.progress(unlock)
            return if need == 1 then "Locked" else string.format("%d of %d", have, need)
        end,
    })
end

for _, unlock in Unlocks.list do
    if unlock.kind ~= nil then
        table.insert(Kinds.guests, {
            kind = Kinds.make(unlock.kind),
            about = function()
                local mode = if Outbreak.phase == "off" then nil else Outbreak.mode
                return Unlocks.open(unlock) and (mode == nil or table.find(unlock.not_in or {}, mode.name) == nil)
            end,
        })
    end
end

Unlocks.each(function(unlock, open)
    if unlock.kind ~= nil then
        Settings.allow("next_kind", unlock.kind.name, open)
        if Settings.values.you_kind ~= nil then
            Settings.allow("you_kind", unlock.kind.name, open)
        end
    end
end)

-- What you had when the mode began.
local earned: { [string]: boolean } = {}
Events.on("starting", function()
    for _, unlock in Unlocks.list do
        earned[unlock.name] = Unlocks.earned(unlock)
    end
end)

Events.on("result", function(result)
    local new = {}
    for _, unlock in Unlocks.list do
        if not earned[unlock.name] and Unlocks.earned(unlock) then
            earned[unlock.name] = true
            table.insert(new, unlock.name)
            Host.log("unlocked: " .. unlock.name)
        end
    end
    if #new == 0 then
        return
    end
    Unlocks.refresh()
    result.unlocked = if #new == 1 then "UNLOCKED: " .. new[1] else string.format("%d THINGS UNLOCKED", #new)
    Notices.say("Unlocked: " .. table.concat(new, ", ") .. ". Look under Unlocks")
end)

return true
