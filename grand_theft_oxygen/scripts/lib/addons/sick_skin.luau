-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: people go a sickly grey-purple as they turn.
--
-- The game has no way to paint an ordinary person's skin, so this makes it look that way: sweat, dirty
-- clothes and a small cold light held close to them, which come up over a few seconds. Zombies with a body
-- of their own are left as they were made.
--
-- In the check on VODKA 0.9.1 the dirt made no difference to be seen, so nothing may depend on it.
--
-- Colored ones get the real skin of their color from core/skins.luau. One that has it only gets a little light.
-- One that does not gets a much stronger light, and a colored mist over its body that also shows in the sun.

-- You, as the zombie, get the real dead skin from core/your_skin.luau. Until it is on, or where it can't be, you get the
-- light and the mist, in a pale grey-green.

local Colors = require("@/core/colors")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Skins = require("@/core/skins")
local Zombies = require("@/core/zombies")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local YourSkin = require("@/core/your_skin")

local COMES_UP = 4.0 -- seconds
local FAR = 45.0 -- metres; nobody can tell from further off
local SWEAT_EVERY = 1.0
local FACE = 0.6 -- metres above the middle of the body
local IN_FRONT = 0.45
local RANGE = 1.3
local BRIGHTEST = 12.0
local COLORED = 2.5 -- how much brighter green and purple ones are lit
local CHEST = 0.15
local DIRTIEST = 0.7
local PAINTED = 0.8 -- the light on one that has the real skin
local MIST = { { 0.62, 0.65 }, { 0.3, 0.95 }, { -0.05, 1.0 }, { -0.45, 0.9 } } -- how far above the middle of the body, and how wide, in metres
local MIST_THICK = 0.42
local MIST_SEEN = 35.0 -- metres
local YOUR_MIST = 0.5 -- as thick as it gets on you
local EVOLVED_MIST = 1.3 -- and once you have evolved
local WALLS_EVERY = 0.4 -- seconds between checks for walls in the way

Settings.number({ tab = "Display", key = "sick_skin", label = "Sick skin", help = "How grey and purple people go when they turn. 0 is off.", unit = "%", default = 50, min = 0, max = 100, step = 10, presets = { 0, 30, 50, 70, 100 } })

Settings.number({ tab = "Your zombie", key = "you_skin", label = "Zombie skin", help = "How grey-green you look. 0 is off.", unit = "%", default = 70, min = 0, max = 100, step = 10, presets = { 0, 30, 50, 70, 100 } })

local cfg = Rules.values
local next_sweat = 0.0
local views: { [any]: { at: number, clear: boolean } } = {}

local function in_view(z: any, player: string): boolean
    local v = views[z]
    if v == nil then
        v = { at = 0, clear = false }
        views[z] = v
    end
    if Game.now >= v.at then
        v.at = Game.now + WALLS_EVERY
        v.clear = Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", player, z.ped, true, false) ~= false
    end
    return v.clear
end

local function light(x: number, y: number, z: number, color: { number }, bright: number)
    Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x, y, z, color[1], color[2], color[3], RANGE, bright)
end

local function show_you(z: any, x: number, y: number, height: number, sweat: boolean)
    local strong = cfg.you_skin / 100 * math.clamp(z.age / COMES_UP, 0, 1)
    if strong <= 0 or Game.in_vehicle(z.ped) then
        return
    end
    if sweat then
        Game.call("PED::SET_PED_SWEAT", "h,f32->", z.ped, strong)
    end
    if YourSkin.on() then
        return
    end
    local thick = YOUR_MIST * strong * (if z.evolved then EVOLVED_MIST else 1)
    for _, m in MIST do
        Puffs.glow(x, y, height + m[1], m[2], thick, Look.ROTTEN)
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", z.ped) or 0.0
    local fx, fy = -math.sin(heading) * IN_FRONT, math.cos(heading) * IN_FRONT
    local bright = BRIGHTEST * COLORED * strong
    light(x + fx, y + fy, height + FACE, Look.ROTTEN, bright)
    light(x - fx, y - fy, height + CHEST, Look.ROTTEN, bright)
end

Events.on("tick", function()
    Puffs.no_glows()
    local strength = cfg.sick_skin / 100
    if (#Zombies.list == 0 and Zombies.you == nil) then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    local px, py, pz = Game.position(player)
    local sweat = Game.now >= next_sweat
    if sweat then
        next_sweat = Game.now + SWEAT_EVERY
    end
    for _, z in Zombies.everyone() do
        if z.own_body or z.hidden or Zombies.is_lying(z) or not Game.exists(z.ped) then
            continue
        end
        local x, y, height = Game.position(z.ped)
        local away = if x ~= nil and px ~= nil then Game.distance(x, y, height, px, py, pz) else FAR + 1
        if away > FAR then
            continue
        end
        if z == Zombies.you then
            show_you(z, x :: number, y, height, sweat)
            continue
        end
        local color = z.color
        local up = math.clamp(z.age / COMES_UP, 0, 1)
        local now = strength * up
        if now <= 0 and color == nil and not z.gruesome then
            continue
        end
        if sweat then
            Game.call("PED::SET_PED_SWEAT", "h,f32->", z.ped, now)
            Game.call("PED::_SET_OUTFIT_DIRT_LEVEL", "h,f32->", z.ped, if z.gruesome then up else now * DIRTIEST)
        end
        if z.gruesome then
            continue -- as filthy as it gets, but nothing that shines
        end
        local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", z.ped) or 0.0
        local skin, strong = Look.SICK, 1
        local painted = color ~= nil and Skins.has(z)
        if color ~= nil then
            skin, strong = Colors.shown(color)
            if not painted and away < MIST_SEEN and in_view(z, player) then
                for _, m in MIST do
                    Puffs.glow(x, y, height + m[1], m[2], MIST_THICK * (0.4 + 0.6 * strong) * up, skin)
                end
            end
        end
        local fx, fy = -math.sin(heading) * IN_FRONT, math.cos(heading) * IN_FRONT
        local bright = if color ~= nil then BRIGHTEST * (if painted then PAINTED else COLORED) * strong * up else BRIGHTEST * now
        Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x + fx, y + fy, height + FACE, skin[1], skin[2], skin[3], RANGE, bright)
        if color ~= nil then -- from behind as well, lower down
            Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x - fx, y - fy, height + CHEST, skin[1], skin[2], skin[3], RANGE, bright)
        end
    end
end)

Events.on("body_gone", function(z)
    views[z] = nil
end)
Events.on("ended", function()
    table.clear(views)
    Puffs.no_glows()
end)

return true
