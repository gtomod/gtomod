-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: the sign in the middle of the screen while a zombie has you, with a bar for how far you are with breaking
-- free, and a short warning when one is about to leap.

local Events = require("@/core/events")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Stage = require("@/ui/stage")
local Tackles = require("@/addons/tackles")
local Zombies = require("@/core/zombies")

local WIDE, HIGH = 540, 96
local TOP = 690 -- from the top of a screen that is 1080 high
local BAR = 360

local kit = Host.screens

local function is_gruesome(ped: string?): boolean
    for _, z in Zombies.list do
        if z.ped == ped then
            return z.gruesome
        end
    end
    return false
end

local function words(): (string?, string, number)
    local done, ped = Grab.on_you()
    if done ~= nil then
        return if is_gruesome(ped) then "FIGHT IT OFF!" else "PERSONAL SPACE!", Grab.how() .. " to break free", done
    elseif Tackles.warns() then
        return "LOOK OUT!", "Step aside", -1
    end
    return nil, "", 0
end

if kit ~= nil then
    Stage.hud(function()
        local title, help, done = words()
        if title == nil or kit.busy() then
            return
        end
        local middle = kit.draw.width() / 2
        kit.draw.rect(middle - WIDE / 2, TOP, WIDE, HIGH, Look.INK)
        kit.draw.text(title, middle, TOP + 8, { size = 30, face = "heavy", color = if done < 0 then Look.YELLOW else Look.CREAM, align = "center" })
        kit.draw.text(help, middle, TOP + 42, { size = 22, face = "bold", color = Look.YELLOW, align = "center" })
        if done >= 0 then
            kit.draw.rect(middle - BAR / 2, TOP + 74, BAR, 12, Look.SAND)
            if done > 0 then
                kit.draw.rect(middle - BAR / 2, TOP + 74, BAR * done, 12, Look.RED)
            end
        end
    end)
else
    Events.on("draw", function()
        local title, help = words()
        if title ~= nil then
            Host.box(24, 120, 640, 42, Look.INK, 8)
            Host.text(38, 129, title .. " " .. help, Look.YELLOW, 22)
        end
    end)
end

return true
