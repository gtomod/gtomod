-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Places where clean air comes in: a fan, or a window somebody has broken. Zombies in it slow down and
-- weaken fast. Where the air can kill, it uses up theirs; in a mode where it cannot, it hurts them.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Hits = require("@/core/hits")
local Look = require("@/ui/look")
local Objects = require("@/core/objects")
local Puffs = require("@/ui/puffs")
local Zombies = require("@/core/zombies")

local MOST = 4 -- at once; the oldest goes first
local EVERY = 0.5 -- seconds between doses
local BREATHS = 8.0 -- times as fast as they use up their air
local HARM = 30.0 -- health a second, where the air does not kill
local PUFF_EVERY = 0.3
local SEEN_FROM = 50.0

type Source = {
    x: number,
    y: number,
    z: number,
    reach: number,
    until_when: number,
    strength: number,
    object: Objects.Object?,
}

local FreshAir = {}

local sources: { Source } = {}
local next_dose = 0.0
local next_puff = 0.0

local function shut(index: number)
    local s = table.remove(sources, index) :: Source
    if s.object ~= nil then
        Objects.remove(s.object)
    end
end

-- Lets clean air in at a place for some seconds. `model` also puts one of the game's objects there, and
-- `strength` makes it work that many times as fast.
function FreshAir.open(x: number, y: number, z: number, reach: number, seconds: number, model: string?, strength: number?)
    while #sources >= MOST do
        shut(1)
    end
    table.insert(sources, { x = x, y = y, z = z, reach = reach, until_when = Game.now + seconds, strength = strength or 1, object = if model ~= nil then Objects.create(model, x, y, z) else nil })
end

function FreshAir.count(): number
    return #sources
end

function FreshAir.clear()
    for i = #sources, 1, -1 do
        shut(i)
    end
end

local function dose(player: string)
    for _, zombie in table.clone(Zombies.list) do
        local x, y, z = nil, 0.0, 0.0
        if Game.exists(zombie.ped) and not Game.dead(zombie.ped) then
            x, y, z = Game.position(zombie.ped)
        end
        if x == nil then
            continue
        end
        for _, s in sources do
            if Game.distance(x, y, z, s.x, s.y, s.z) <= s.reach then
                Zombies.stagger(zombie, false)
                if Zombies.lifespan(zombie) < math.huge then
                    zombie.breathed += EVERY * BREATHS * s.strength
                else
                    Hits.splash(zombie, HARM * EVERY * s.strength, player)
                end
                break
            end
        end
    end
end

Events.on("tick", function()
    if #sources == 0 then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    for i = #sources, 1, -1 do
        local s = sources[i]
        if Game.now >= s.until_when then
            shut(i)
        elseif s.object ~= nil then
            Objects.settle(s.object)
        end
    end
    if not Game.exists(player) then
        return
    end
    if Game.now >= next_dose then
        next_dose = Game.now + EVERY
        dose(player)
    end
    if Game.now >= next_puff then
        next_puff = Game.now + PUFF_EVERY
        local px, py, pz = Game.position(player)
        for _, s in sources do
            if px ~= nil and Game.distance(px, py, pz, s.x, s.y, s.z) < SEEN_FROM then
                local turn = math.random() * math.pi * 2
                local speed = s.reach / 1.2
                Puffs.add({ x = s.x, y = s.y, z = s.z + 0.6, vx = math.cos(turn) * speed, vy = math.sin(turn) * speed, vz = 0.2, life = 1.2, size = 0.8, thick = 0.55, color = Look.FRESH })
            end
        end
    end
end)
Events.on("ended", FreshAir.clear)
Events.on("unload", FreshAir.clear)

return FreshAir
