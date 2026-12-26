-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: thin purple breath leaves the mouth of every zombie, more of it as the air gets to it, with a faint
-- glow of the same colour that shows after dark. It drifts forward, down and to one side, and is never drawn over the face. Someone who has just turned coughs out a few big ones.

local Colors = require("@/core/colors")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Heads = require("@/core/heads")
local Kinds = require("@/core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local MOUTH = 0.6 -- metres above the middle of the body, for when the game does not say where the head is
local BLOWS, SINKS, ASIDE = 0.7, 0.12, 0.34 -- metres a second: forward, down, and to the left or right
local WISPS = 20.0 -- metres; closer than this a breath is two wisps, one after the other
local GRUESOME = 0.6 -- how much of it a gruesome one breathes out
local BIG_MOUTH = 0.74 -- of a big one, whose brain takes up the top: how far up its height
local NECK = 0.5
local LYING = 0.15 -- the mouth of someone on the ground
local FAR = 70.0 -- metres; no puffs further off
local COUGHS = { 0.3, 0.7, 1.1, 1.7 } -- seconds after turning
local LOOK_EVERY = 0.5 -- seconds between checks for walls in the way
local THINNER = 0.8 -- how much of it there is in the Base look

Settings.switch({ tab = "Display", key = "show_breath", label = "Colored breath", help = "Gets thicker as the air gets to them.", default = true })

-- Where the mouth and the face are. In metres. `up` is how far the mouth is above the middle of the body; without it the
-- game is asked for the head, and the mouth is `under` that. Our own characters have it, because their heads are nowhere
-- near where the game says: a Cartoony one's reaches down to its chest. The face is `face` across, and its middle `eyes`
-- above the mouth.
type Mouth = { up: number?, under: number, out: number, face: number, eyes: number }
local PERSON: Mouth = { up = nil, under = 0.04, out = 0.14, face = 0.26, eyes = 0.05 }
local BIG: Mouth = { up = nil, under = 0, out = 0.18, face = 0.3, eyes = 0.05 } -- for each time its size

local function kind_of_mouth(z: Zombies.Zombie): Mouth
    if z.size > 1 then
        return BIG
    end
    local model = if z.own_body and z.kind ~= nil then Kinds.installed(z.kind) else nil
    if model == nil then
        return PERSON
    elseif z.gruesome or string.find(model, "_real_", 1, true) ~= nil then
        return { up = (z.kind :: Kinds.Kind).mouths.base, under = 0, out = 0.22, face = 0.34, eyes = 0.1 }
    end
    return { up = (z.kind :: Kinds.Kind).mouths.cartoony, under = 0, out = 0.42, face = 0.75, eyes = 0.22 }
end

type Breather = { next: number, coughs: number, seen: boolean, look_at: number, side: number, again: number?, ped: string, size: number, mouth: Mouth }

local cfg = Rules.values
local breathers: { [Zombies.Zombie]: Breather } = {}

-- From 0 when it has all its air to 1 when it is about to drop.
local function spent(z: Zombies.Zombie): number
    return math.clamp(z.breathed / Zombies.lifespan(z), 0, 1)
end

local function mixed(at: number, pale: { number }, deep: { number }): { number }
    local color = {}
    for i = 1, 3 do
        color[i] = math.floor(pale[i] + (deep[i] - pale[i]) * at) -- the game wants whole numbers
    end
    return color
end

-- `wisp`: thin like breath, and not a ball.
local function puff(x: number, y: number, z: number, size: number, thick: number, color: { number }, wisp: boolean?)
    Puffs.add({ x = x, y = y, z = z, size = size, thick = if Kinds.realistic() then thick * THINNER else thick, color = color, from = if wisp then "nobody" else nil })
end

-- Where the mouth is.
local function mouth_of(z: Zombies.Zombie, m: Mouth, x: number, y: number, height: number): (number, number, number)
    local mx, my, mz = x, y, height + (m.up or MOUTH)
    if z.size == 1 and m.up == nil then
        local head = Heads.at(z.ped, x, y, height)
        if head.known then
            mx, my, mz = head.x, head.y, head.z - m.under
        end
    end
    return mx, my, mz
end

-- Out of the mouth and away from the face, a little to this side.
local function blow(z: Zombies.Zombie, out: number, side: number, size: number, thick: number, color: { number }, mx: number, my: number, mz: number)
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", z.ped) or 0.0
    local fx, fy = -math.sin(heading), math.cos(heading)
    local ahead, aside = BLOWS * z.size, side * ASIDE * z.size * (0.7 + 0.6 * math.random())
    if z.gruesome then
        thick *= GRUESOME
    elseif Kinds.realistic() then
        thick *= THINNER
    end
    Puffs.add({
        x = mx + fx * out * z.size,
        y = my + fy * out * z.size,
        z = mz,
        vx = fx * ahead + fy * aside,
        vy = fy * ahead - fx * aside,
        vz = -SINKS * z.size,
        size = size * z.size,
        thick = thick,
        color = color,
        from = z,
    })
end

local function breathe(z: Zombies.Zombie, player: string, px: number, py: number, pz: number)
    local b = breathers[z]
    if b == nil then
        b = { next = 0, coughs = 0, seen = true, look_at = 0, side = if math.random() < 0.5 then -1 else 1, again = nil, ped = z.ped, size = z.size, mouth = kind_of_mouth(z) }
        breathers[z] = b
    elseif b.ped ~= z.ped or b.size ~= z.size then
        b.ped, b.size, b.mouth = z.ped, z.size, kind_of_mouth(z)
    end
    local x, y, height = Game.position(z.ped)
    if x == nil or Game.distance(x, y, height, px, py, pz) > FAR then
        return
    end
    if z.size > 1 then
        local _, _, bottom, tall = Zombies.outline(z)
        height = bottom + tall * BIG_MOUTH - MOUTH
    end
    local tired = spent(z)
    local pale, deep = Look.BREATH_PALE, Look.BREATH_DEEP
    if z.color ~= nil then
        local _, _, a, b = Colors.shown(z.color)
        pale, deep = a, b
    end
    local color = mixed(tired, pale, deep)
    if not z.gruesome then
        Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x, y, height + MOUTH + 0.3, color[1], color[2], color[3], 2.5, 1.5 + 3.0 * tired)
    end
    if Game.now >= b.look_at then
        b.look_at = Game.now + LOOK_EVERY
        b.seen = Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", player, z.ped, true, false) ~= false
    end
    if not b.seen or Zombies.is_grabbing(z) then
        return -- with its teeth in someone it does not breathe out
    end
    local mx, my, mz = mouth_of(z, b.mouth, x, y, height)
    Puffs.face(z, mx, my, mz + b.mouth.eyes * z.size, b.mouth.face * z.size)
    local cough = COUGHS[b.coughs + 1]
    if cough ~= nil and z.age >= cough then
        b.coughs += 1
        b.next = Game.now + 0.4
        b.side = -b.side
        blow(z, b.mouth.out, b.side, 0.65, 0.95, deep, mx, my, mz)
    elseif cough == nil and Game.now >= b.next then
        b.next = Game.now + 1.1 - 0.75 * tired
        b.side = -b.side
        if Game.distance(x, y, height, px, py, pz) < WISPS then
            b.again = Game.now + 0.15
        end
        blow(z, b.mouth.out, b.side, 0.34 + 0.26 * tired, 0.75 + 0.25 * tired, color, mx, my, mz)
    elseif b.again ~= nil and Game.now >= b.again then
        b.again = nil
        blow(z, b.mouth.out, b.side, 0.26 + 0.2 * tired, 0.65 + 0.25 * tired, color, mx, my, mz)
    end
end

Events.on("tick", function()
    if not cfg.show_breath or (#Zombies.list == 0 and Zombies.you == nil) then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    local px, py, pz = Game.position(player)
    if px == nil then
        return
    end
    for _, z in Zombies.everyone() do
        if Game.exists(z.ped) and not Zombies.is_lying(z) and not z.hidden then
            breathe(z, player, px, py, pz)
        end
    end
end)

-- A few purple wisps at the neck as the teeth land. Small, because you may be the one who is bitten, right before the camera.
Events.on("teeth", function(_, target)
    if not cfg.show_breath then
        return
    end
    local x, y, z = Game.position(target)
    if x ~= nil then
        for i = 1, 3 do
            puff(x, y, z + NECK + i * 0.05, 0.2 + i * 0.05, 0.8, Look.BREATH_DEEP, true)
        end
    end
end)

-- A victim that is about to get up.
Events.on("stirs", function(z)
    local x, y, height = Game.position(z.ped)
    if cfg.show_breath and x ~= nil then
        puff(x, y, height + LYING, 0.5, 0.9, Look.BREATH_DEEP)
    end
end)

Events.on("ended", function()
    table.clear(breathers)
end)
Events.on("died", function(z)
    breathers[z] = nil
    Puffs.no_face(z)
end)

return true
