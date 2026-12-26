-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: shows where the outbreak is. A purple ring sweeps out over the ground when it starts, and a
-- circle on the map covers the zombies until it is over. In the Outbreak mode it is never smaller than the zone.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Stage = require("@/ui/stage")
local Zombies = require("@/core/zombies")

local SWEEP = 1.8 -- seconds the ring takes to reach full size
local FADE = 1.2
local DOTS = 72 -- the ring is a row of soft dots
local EDGE = 20.0 -- metres the map circle reaches past the outermost zombie
local REDRAW = 0.2 -- the map circle is made again when its size is off by this much
local MOVE_EVERY = 0.5

Settings.switch({ tab = "Display", key = "show_ring", label = "Ring when it starts", help = "A purple ring runs out from you to where people can turn.", default = true })
Settings.switch({ tab = "Display", key = "show_area", label = "Outbreak on the map", help = "A circle on the map that follows the zombies.", default = true })

local cfg = Rules.values
local kit = Host.screens
local marks = Host.new_map_marks()
local ring: { x: number, y: number, z: number, at: number }? = nil
local dots: { { x: number, y: number, size: number, alpha: number } } = {}
local area: { id: number, radius: number }? = nil
local next_move = 0.0

local function remove_area()
    if area ~= nil then
        marks:remove_blip(area.id)
        area = nil
    end
end

local function start_ring()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not cfg.show_ring or kit == nil or not Game.exists(player) then
        return
    end
    local x, y, z = Game.position(player)
    if x ~= nil then
        ring = { x = x, y = y, z = z - 0.9, at = Game.now }
    end
end

local function place_dots()
    table.clear(dots)
    if ring == nil or kit == nil then
        return
    end
    local age = Game.now - ring.at
    if age >= SWEEP + FADE then
        ring = nil
        return
    end
    local out = math.min(age / SWEEP, 1)
    local radius = 1.0 + ((Outbreak.zone()) - 1.0) * (1 - (1 - out) ^ 2)
    local alpha = 0.85 * math.clamp((SWEEP + FADE - age) / FADE, 0, 1)
    for i = 1, DOTS do
        local turn = i / DOTS * math.pi * 2
        local x, y = ring.x + math.cos(turn) * radius, ring.y + math.sin(turn) * radius
        local sx, sy = Game.on_screen(x, y, ring.z)
        local _, above = Game.on_screen(x, y, ring.z + 0.5)
        if sx ~= nil and above ~= 0 then
            local metre = math.abs(sy - above) * 2 * 1080
            local size = math.clamp(metre * radius * 0.2, 16, 220)
            table.insert(dots, { x = sx * kit.draw.width(), y = sy * 1080, size = size, alpha = alpha })
        end
    end
end

local function move_area()
    if not cfg.show_area or #Zombies.list == 0 then
        remove_area()
        return
    end
    local spots = {}
    local cx, cy, cz = 0.0, 0.0, 0.0
    for _, zombie in Zombies.list do
        local x, y, z = nil, 0.0, 0.0
        if Game.exists(zombie.ped) then
            x, y, z = Game.position(zombie.ped)
        end
        if x ~= nil then
            table.insert(spots, { x = x, y = y })
            cx, cy, cz = cx + x, cy + y, cz + z
        end
    end
    if #spots == 0 then
        return
    end
    cx, cy, cz = cx / #spots, cy / #spots, cz / #spots
    local radius = 0.0
    for _, spot in spots do
        radius = math.max(radius, Game.distance(spot.x, spot.y, 0, cx, cy, 0))
    end
    radius += EDGE
    local wide, zx, zy, zz = Outbreak.zone()
    if zx ~= nil then -- it covers all of where people can turn, and grows when they get out of it
        cx, cy, cz, radius = zx, zy, zz, wide
        for _, spot in spots do
            radius = math.max(radius, Game.distance(spot.x, spot.y, 0, cx, cy, 0) + EDGE)
        end
    end
    if area ~= nil and math.abs(radius - area.radius) <= area.radius * REDRAW and radius >= wide and area.radius >= (if zx ~= nil then wide else 0) then
        marks:set_blip_coords(area.id, cx, cy, cz)
        return
    end
    remove_area()
    local id = marks:add_radius_blip(cx, cy, cz, radius)
    if id ~= nil then
        area = { id = id, radius = radius }
    end
end

Events.on("started", start_ring)
Events.on("tick", function()
    marks:tick()
    place_dots()
    if Game.now >= next_move then
        next_move = Game.now + MOVE_EVERY
        move_area()
    end
end)
Settings.on_change("circle_color", remove_area) -- the next look makes it again
Events.on("ended", remove_area)
Events.on("unload", function()
    marks:cleanup()
    area = nil
end)

if kit ~= nil then
    Stage.hud(function()
        local dot = if #dots > 0 and not kit.busy() then kit.draw.picture("@/assets/puff.png") else nil
        if dot ~= nil then
            local r, g, b = Look.BREATH_DEEP[1], Look.BREATH_DEEP[2], Look.BREATH_DEEP[3]
            for _, d in dots do
                kit.draw.image(dot, d.x - d.size / 2, d.y - d.size / 4, d.size, d.size / 2, { r, g, b, d.alpha })
            end
        end
    end)
end

return true
