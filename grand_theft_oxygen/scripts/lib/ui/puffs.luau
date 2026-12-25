-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Soft clouds drawn in the world: breath, bites and special powers. They all share one limit, because the
-- game draws only so many pieces a frame. Drops and splashes, for blood and goo, have a limit of their own.

local Game = require("@/core/game")
local Host = require("@/host")

local MOST = 60
local SMALLEST = 20 -- so a puff still shows from a distance
local SMALLEST_BREATH = 6
local LARGEST = 400
local FADES_IN = 5 -- breath is all there after a fifth of its life

export type Puff = {
    x: number,
    y: number,
    z: number,
    vx: number, -- metres a second
    vy: number,
    vz: number,
    born: number,
    life: number, -- seconds
    size: number, -- metres
    thick: number, -- 0 to 1
    color: { number },
    from: any, -- whose breath it is, or nil
}

-- Something wet that flies and falls, or stays where it landed.
type Drop = {
    x: number,
    y: number,
    z: number,
    vx: number,
    vy: number,
    vz: number,
    born: number,
    life: number,
    size: number,
    thick: number,
    color: { number },
    splash: boolean, -- a splash instead of a drop
    flat: boolean, -- it lies on the ground
    edge: { number }?, -- the color of a line around it, as in a cartoon
}

local MOST_GLOWS = 40
local MOST_DROPS = 40
local SMALLEST_DROP = 3
local FALLS = 9.8 -- metres a second, faster every second
local LYING = 0.4 -- how high something flat on the ground looks, next to how wide
local EDGE = 1.22 -- how much bigger the shape behind it is that makes the line
local GOES = 0.35 -- the last part of its life, in which it fades
local YOUR_HEAD, YOUR_FEET, YOUR_WIDTH = 0.95, 1.0, 0.75 -- metres above and below the middle of your body, and across
local THROUGH_YOUR_EYES = 0.9 -- metres: a camera this close does not show you
local CORE = 0.4 -- how much of a cloud's size, from its middle, is thick enough to see

local kit = Host.screens
local glows: { { x: number, y: number, z: number, size: number, thick: number, color: { number } } } = {}
local puffs: { Puff } = {}
local drops: { Drop } = {}
local shown: { { x: number, y: number, size: number, high: number, color: { number }, picture: string } } = {}

-- The faces of those who breathe. Breath fades out where it would be drawn over the face it came from.
type Face = { x: number, y: number, z: number, size: number, frame: number, sx: number?, sy: number, wide: number }
local faces: { [any]: Face } = {}
local frame = 0

local Puffs = {}

-- Needs x, y, z, size, thick and color. The rest is optional: life (1.5) and vx, vy, vz (it rises slowly).
-- `from` makes it breath, which is drawn as a wisp and stays off the face given for the same one with Puffs.face.
function Puffs.add(spec: any)
    if #puffs >= MOST then
        table.remove(puffs, 1)
    end
    local shift = if spec.from ~= nil then 0 else 0.2
    table.insert(puffs, {
        x = spec.x + (math.random() - 0.5) * shift,
        y = spec.y + (math.random() - 0.5) * shift,
        z = spec.z,
        vx = spec.vx or 0,
        vy = spec.vy or 0,
        vz = spec.vz or 0.55,
        born = Game.now,
        life = spec.life or 1.5,
        size = spec.size,
        thick = spec.thick,
        color = spec.color,
        from = spec.from,
    })
end

-- A soft cloud that stays where it is put, over whatever is there, until Puffs.no_glows. For something that moves,
-- clear them and add them again every frame.
function Puffs.glow(x: number, y: number, z: number, size: number, thick: number, color: { number })
    if #glows < MOST_GLOWS then
        table.insert(glows, { x = x, y = y, z = z, size = size, thick = thick, color = color })
    end
end

-- Needs x, y, z, size, thick, color and life. The rest is optional.
function Puffs.drop(spec: any)
    if #drops >= MOST_DROPS then
        table.remove(drops, 1)
    end
    table.insert(drops, {
        x = spec.x,
        y = spec.y,
        z = spec.z,
        vx = spec.vx or 0,
        vy = spec.vy or 0,
        vz = spec.vz or 0,
        born = Game.now,
        life = spec.life,
        size = spec.size,
        thick = spec.thick,
        color = spec.color,
        splash = spec.splash == true,
        flat = spec.flat == true,
        edge = spec.edge,
    })
end

function Puffs.no_glows()
    table.clear(glows)
end

-- Where someone's face is now, and how wide it is in metres. Again every frame while they breathe.
function Puffs.face(from: any, x: number, y: number, z: number, size: number)
    local f = faces[from]
    if f == nil then
        faces[from] = { x = x, y = y, z = z, size = size, frame = -1, sx = nil, sy = 0, wide = 0 }
    else
        f.x, f.y, f.z, f.size = x, y, z, size
    end
end

function Puffs.no_face(from: any)
    faces[from] = nil
end

function Puffs.clear()
    table.clear(faces)
    table.clear(glows)
    table.clear(puffs)
    table.clear(drops)
    table.clear(shown)
end

-- Where you are on the screen, and how far from the camera. The clouds are drawn over the picture, so what is behind
-- you has to be left out here.
local you: { x: number, y: number, high: number, wide: number, away: number }? = nil
local cx, cy, cz = nil :: number?, 0.0, 0.0

local function find_you(width: number)
    you = nil
    cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if cx == nil or not Game.exists(player) then
        return
    end
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local away = Game.distance(x, y, z, cx :: number, cy, cz)
    if away < THROUGH_YOUR_EYES then
        return
    end
    local sx, top = Game.on_screen(x, y, z + YOUR_HEAD)
    local bx, bottom = Game.on_screen(x, y, z - YOUR_FEET)
    if bx == nil and sx ~= nil then
        bottom = 1 -- your feet are below the picture
    elseif sx == nil then
        return
    end
    local high = math.abs(bottom - top) * 1080
    local _, middle = Game.on_screen(x, y, z)
    local metre = math.abs(middle - top) / YOUR_HEAD * 1080
    you = { x = (sx :: number) * width, y = (top + bottom) / 2 * 1080, high = high, wide = metre * YOUR_WIDTH, away = away }
end

-- 0 for a cloud that you stand in front of, 1 for one that is clear of you, and in between at your edges.
local function clear_of_you(sx: number, sy: number, size: number, x: number, y: number, z: number): number
    if you == nil or Game.distance(x, y, z, cx :: number, cy, cz) < you.away + 0.3 then
        return 1
    end
    local reach = size * CORE
    local aside = math.max((math.abs(sx - you.x) - you.wide / 2) / reach, (math.abs(sy - you.y) - you.high / 2) / reach)
    return math.clamp(aside, 0, 1)
end

-- 0 for breath over the face it came from, 1 for breath that is clear of it. It only looks at the screen: seen from
-- the front, what has left the mouth is still right before the face.
local function clear_of_face(from: any, sx: number, sy: number, size: number, width: number): number
    local f = faces[from]
    if f == nil then
        return 1
    end
    if f.frame ~= frame then
        f.frame = frame
        local x, y = Game.on_screen(f.x, f.y, f.z)
        local _, above = Game.on_screen(f.x, f.y, f.z + 0.5)
        f.sx = if x ~= nil and above ~= 0 then x * width else nil
        f.sy = y * 1080
        f.wide = math.abs(y - above) * 2 * 1080 * f.size
    end
    if f.sx == nil then
        return 1
    end
    local away = math.sqrt((sx - f.sx) ^ 2 + (sy - f.sy) ^ 2) - f.wide / 2
    return math.clamp(away / (size * CORE), 0, 1)
end

local function show(x: number, y: number, z: number, wide: number, color: { number }, width: number, from: any)
    local sx, sy = Game.on_screen(x, y, z)
    local _, above = Game.on_screen(x, y, z + 0.5)
    if sx ~= nil and above ~= 0 then
        local metre = math.abs(sy - above) * 2 * 1080
        local size = math.min(math.max(metre * wide, if from ~= nil then SMALLEST_BREATH else SMALLEST), LARGEST)
        local clear = clear_of_you(sx * width, sy * 1080, size, x, y, z)
        if from ~= nil and clear > 0 then
            clear *= clear_of_face(from, sx * width, sy * 1080, size, width)
        end
        if clear > 0.02 then
            color[4] *= clear
            table.insert(shown, { x = sx * width, y = sy * 1080, size = size, high = size, color = color, picture = if from ~= nil then "breath" else "puff" })
        end
    end
end

local function show_drop(d: Drop, lived: number, width: number)
    local x, y = d.x + d.vx * lived, d.y + d.vy * lived
    local z = if d.splash then d.z else d.z + d.vz * lived - FALLS * lived * lived / 2
    local sx, sy = Game.on_screen(x, y, z)
    local _, above = Game.on_screen(x, y, z + 0.5)
    if sx == nil or above == 0 then
        return
    end
    local size = math.min(math.max(math.abs(sy - above) * 2 * 1080 * d.size, SMALLEST_DROP), LARGEST)
    local left = 1 - lived / d.life
    local seen = d.thick * math.min(1, left / GOES) * clear_of_you(sx * width, sy * 1080, size, x, y, z)
    if seen <= 0.02 then
        return
    end
    local flat, picture = if d.flat then LYING else 1, if d.splash then "splash" else "drop"
    if d.edge ~= nil then
        table.insert(shown, { x = sx * width, y = sy * 1080, size = size * EDGE, high = size * EDGE * flat, color = { d.edge[1], d.edge[2], d.edge[3], seen }, picture = picture })
    end
    table.insert(shown, { x = sx * width, y = sy * 1080, size = size, high = size * flat, color = { d.color[1], d.color[2], d.color[3], seen }, picture = picture })
end

-- Works out where each one is on the screen. Once a frame.
function Puffs.tick()
    table.clear(shown)
    frame += 1
    if kit == nil or (#puffs == 0 and #glows == 0 and #drops == 0) then
        return
    end
    local width = kit.draw.width()
    find_you(width)
    for i = #drops, 1, -1 do
        if Game.now - drops[i].born >= drops[i].life then
            table.remove(drops, i)
        end
    end
    for _, d in drops do
        show_drop(d, Game.now - d.born, width)
    end
    for _, g in glows do
        show(g.x, g.y, g.z, g.size, { g.color[1], g.color[2], g.color[3], g.thick }, width)
    end
    for i = #puffs, 1, -1 do
        local p = puffs[i]
        local lived = Game.now - p.born
        local age = lived / p.life
        if age >= 1 then
            table.remove(puffs, i)
            continue
        end
        local grown, there = 0.6 + 0.8 * age, 1 - age
        if p.from ~= nil then
            grown, there = 0.4 + age, (1 - age * age) * math.min(1, age * FADES_IN)
        end
        local color = { p.color[1], p.color[2], p.color[3], p.thick * there }
        show(p.x + p.vx * lived, p.y + p.vy * lived, p.z + p.vz * lived, p.size * grown, color, width, p.from)
    end
end

if kit ~= nil then
    kit.hud(function()
        local open = #shown > 0 and not kit.busy()
        local pictures: { [string]: any } = {}
        for _, s in if open then shown else {} do
            if pictures[s.picture] == nil then
                pictures[s.picture] = kit.draw.picture("@/assets/" .. s.picture .. ".png") or kit.draw.picture("@/assets/puff.png") or false
            end
            if pictures[s.picture] then
                kit.draw.image(pictures[s.picture], s.x - s.size / 2, s.y - s.high / 2, s.size, s.high, s.color)
            end
        end
    end)
end

return Puffs
