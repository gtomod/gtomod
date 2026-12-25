-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: red marks on the minimap, larger for evolved zombies.

local Host = require("@/host")
local Events = require("@/core/events")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local OURS = "Our own"
Settings.choice({ tab = "Display", key = "map_colors", label = "Colors of the marks", help = "Ours are red, yellow, white and pink. Try the game's if ours look wrong. For new marks.", default = OURS, options = { OURS, "The game's" } })
local function pick_colors()
    Host.own_colors = Settings.values.map_colors == OURS
end
Settings.on_change("map_colors", pick_colors)
pick_colors()

-- The game has these colors for circles and takes no others. Others, such as blip_style_cop, _enemy and _heat_vehicle, show nothing.
local PINK = "Pink"
local CIRCLES = {
    [PINK] = Host.CIRCLE,
    ["Light blue"] = "blip_style_waypoint",
    ["Pale"] = "blip_style_activity",
}
Settings.choice({ tab = "Display", key = "circle_color", label = "Circles on the map", help = "For the outbreak, your land and places to look for. For new circles.", default = PINK, options = { PINK, "Light blue", "Pale" } })
local function pick_circles()
    Host.circle_style = CIRCLES[Settings.values.circle_color] or Host.CIRCLE
    Host.log("map: circles are " .. Host.circle_style)
end
Settings.on_change("circle_color", pick_circles)
pick_circles()
Settings.switch({ tab = "Display", key = "show_blips", label = "Show zombies on the map", help = "Red marks on the minimap.", default = true })
local DOTS = "Dots"
Settings.choice({ tab = "Display", key = "zombie_marks", label = "Zombies are", help = "The kind of mark. Pick the one you see best.", default = DOTS, options = { DOTS, "Pins" } })
-- The game's own dark red, with its small picture for people.
local RED, PERSON = Host.hash("blip_style_heat_vehicle"), Host.hash("blip_npc")

local blips = Host.new_map_marks()
local marks: { [Zombies.Zombie]: number } = {}

local made, missing = 0, 0 -- in this game, for the log

local function mark(z: Zombies.Zombie)
    if Rules.values.show_blips and not z.hidden and marks[z] == nil then
        local dots = Settings.values.zombie_marks == DOTS
        marks[z] = blips:add_entity_blip(z.ped, {
            color = if dots then nil else Host.MARK_RED,
            style = if dots then RED else nil,
            sprite = if dots then PERSON else nil,
            scale = if z.evolved then 1.2 else 0.7,
        })
        if marks[z] ~= nil then
            made += 1
        else
            missing += 1
        end
    end
end

local function unmark(z: Zombies.Zombie)
    if marks[z] ~= nil then
        blips:remove_blip(marks[z])
        marks[z] = nil
    end
end

Events.on("body_ready", mark)
Events.on("body_gone", unmark)
Events.on("hides", unmark)
Events.on("shows", mark)
Events.on("tick", function()
    blips:tick()
end)
Events.on("started", function()
    made, missing = 0, 0
end)
Events.on("ended", function()
    if made + missing > 0 then
        Host.log(string.format("map: %d zombies had a mark, %d times the game made none", made, missing))
    end
end)
Events.on("unload", function()
    blips:cleanup()
end)
local function redo()
    for _, z in Zombies.list do
        if Rules.values.show_blips then
            mark(z)
        else
            unmark(z)
        end
    end
end
Settings.on_change("show_blips", redo)
Settings.on_change("zombie_marks", function()
    for _, z in Zombies.list do
        unmark(z)
    end
    redo()
end)
Rules.on_change(redo)

return true
