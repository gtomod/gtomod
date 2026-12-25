-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: slides in once you can play, to show that the mod has loaded and which keys it uses.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/ui/look")
local Makers = require("@/makers")
local Notices = require("@/ui/notices")
local Settings = require("@/core/settings")
local Stage = require("@/ui/stage")

local WAIT = 1.0 -- seconds between the game being ready and the message
local STAY = 10.0
local SLIDE = 0.35
local W, H = 640, 226
local LEFT, SECOND = 226, 426 -- where the words start, and the second key

Settings.switch({ tab = "Display", key = "show_loaded", label = "Show a message on loading", help = "Tells you the mod is running, and its keys.", default = true })

local kit = Host.screens
local shown_for = -WAIT
local done = not Settings.values.show_loaded

local function playing(): boolean
    return Game.exists(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        and Game.call("DLC::GET_IS_LOADING_SCREEN_ACTIVE", "->b") ~= true
        and Game.call("CAMERA::IS_SCREEN_FADED_OUT", "->b") ~= true
end

local function keys(): (string, string)
    return Settings.values.start_key .. "  start", (Settings.values.panel_key or "VISE Menu") .. "  settings"
end

local function draw()
    local draw = kit.draw
    -- In from the right edge, and out the same way.
    local out = 1 - math.clamp(math.min(shown_for, STAY - shown_for) / SLIDE, 0, 1)
    local x, y = draw.width() - W - 20 + out * out * (W + 20), 30
    local card = draw.picture("@/assets/loaded.png")
    if card ~= nil then
        draw.image(card, x, y, W, H)
    else
        draw.rect(x + 10, y + 48, 612, 162, Look.INK)
        draw.rect(x + 16, y + 54, 600, 150, Look.YELLOW)
        draw.text("Grand Theft Oxygen", x + LEFT, y + 66, { size = 34, face = "heavy", color = Look.INK })
    end
    local outbreak, settings = keys()
    draw.text(string.format("Alpha 1.0, version %d", require("@/version").number), x + LEFT, y + 109, { size = 23, face = "bold", color = Look.INK })
    draw.text("(by " .. Makers .. ")", x + LEFT, y + 137, { size = 17, face = "bold", color = Look.INK })
    draw.text(outbreak, x + LEFT, y + 169, { size = 24, face = "heavy", color = Look.INK })
    draw.text(settings, x + SECOND, y + 169, { size = 24, face = "heavy", color = Look.INK })
end

Events.on("started", function() -- the keys are known by now
    done = true
end)

Events.on("tick", function(dt)
    if done or (shown_for < 0 and not playing()) then
        return
    end
    shown_for += dt
    if shown_for >= 0 and kit == nil then
        local outbreak, settings = keys()
        Notices.say("Loaded. " .. outbreak .. ", " .. settings)
        done = true
    elseif shown_for >= STAY then
        done = true
    end
end)

if kit ~= nil then
    Stage.hud(function()
        if not done and shown_for >= 0 and not kit.busy() then
            draw()
        end
    end)
end

return true
