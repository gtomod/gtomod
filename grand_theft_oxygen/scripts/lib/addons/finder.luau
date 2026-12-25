-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: an arrow toward the nearest zombie while none is in view, so that nobody runs around looking for the last
-- one. Only in modes that say so with `finder = true`: in some of the others, finding them is the game.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/ui/look")
local Outbreak = require("@/core/joined")("outbreak")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Stage = require("@/ui/stage")
local Zombies = require("@/core/zombies")

local EVERY = 0.2 -- seconds between two looks around
local IN_VIEW, IN_VIEW_WITHIN = 0.6, 60.0 -- radians to each side of where the camera looks, and metres
local ACROSS, DOWN = 0.42, 330.0 -- how far from the middle the arrow sits: a share of the width, and units
local SIZE = 46.0
local PURPLE = { 150, 70, 200 }

Settings.switch({ tab = "Display", key = "show_finder", label = "Arrow to the nearest zombie", help = "Only when you can't see any. In Outbreak, Rounds and at bus stops.", default = true })

local cfg = Rules.values
local kit = Host.screens
local toward: { angle: number, far: number }? = nil
local next_look = 0.0

local function look(): { angle: number, far: number }?
    local mode = Outbreak.mode :: any
    if not cfg.show_finder or Outbreak.phase ~= "active" or mode == nil or not mode.finder then
        return nil
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return nil
    end
    local px, py = Game.position(player)
    local _, _, turn = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2) -- radians in this game
    if turn == nil then
        return nil
    end
    local nearest = nil
    for _, z in Zombies.list do
        if z.hidden or not Game.exists(z.ped) then
            continue
        end
        local x, y = Game.position(z.ped)
        local dx, dy = x - px, y - py
        local far = math.sqrt(dx * dx + dy * dy)
        local ahead = dy * math.cos(turn) - dx * math.sin(turn)
        local right = dx * math.cos(turn) + dy * math.sin(turn)
        local angle = math.atan2(right, ahead)
        if math.abs(angle) < IN_VIEW and far < IN_VIEW_WITHIN then
            return nil
        end
        if nearest == nil or far < nearest.far then
            nearest = { angle = angle, far = far }
        end
    end
    return nearest
end

Events.on("tick", function()
    if Game.now >= next_look or next_look > Game.now + EVERY then
        next_look = Game.now + EVERY
        toward = look()
    end
end)

if kit ~= nil then
    Stage.hud(function()
        if toward == nil or Outbreak.phase ~= "active" or kit.busy() then
            return
        end
        local width = kit.draw.width()
        local right, up = math.sin(toward.angle), math.cos(toward.angle)
        local x, y = width / 2 + right * width * ACROSS, 540 - up * DOWN
        local heading = math.deg(math.atan2(-up, right))
        local back = SIZE + 12
        kit.draw.shape("circle", x - back / 2, y - back / 2, back, back, Look.CREAM)
        kit.draw.shape("arrow", x - SIZE / 2, y - SIZE / 2, SIZE, SIZE, PURPLE, heading)
        kit.draw.text(string.format("%d m", toward.far), x, y + back / 2 + 2, { size = 20, face = "bold", color = Look.CREAM, align = "center" })
    end)
end

return true
