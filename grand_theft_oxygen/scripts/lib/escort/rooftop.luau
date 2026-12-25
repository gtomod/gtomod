-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The easy ending: open the tank on the roof of the lab and hold out until the wind has spread it. Where there
-- is no roof to stand on, it is done on the street in front.

local Companion = require("@/core/joined")("companion")
local Game = require("@/core/game")
local Hold = require("@/core/joined")("hold")
local Look = require("@/ui/look")
local Notices = require("@/ui/notices")
local Objects = require("@/core/joined")("objects")
local Puffs = require("@/ui/puffs")
local Settings = require("@/core/settings")
local Spots = require("@/core/joined")("spots")
local Wave = require("@/core/joined")("wave")

local TANK = "prop_am_tank_gas_03a"
local LOW, HIGH = 4.0, 45.0 -- metres above the street that a roof may be
local RINGS = { 12, 18, 26, 36, 48 } -- metres from the lab to look for one
local FLAT = 0.6 -- metres it may slope
local EDGE = 7.0 -- metres of flat roof there has to be on all sides
local WIDEST = 16.0
local BACK_UP_AT = 5.0 -- metres from the way in
local ZOMBIES_FIRST, ZOMBIES_LAST = 5, 10

local cfg = Settings.values

local Rooftop = {
    name = "Release it from the roof",
    level = "Easy",
    bonus = 1000,
    help = "Hold the roof of the lab until the wind has spread it. The smallest bonus.",
}

local hold: Hold.Hold? = nil
local tank: Objects.Object? = nil
local door: any = nil -- the street in front of the lab
local on_roof = false
local wide = 0.0

-- How far a flat roof goes on all sides of a point, in metres.
local function flat_around(x: number, y: number, z: number): number
    local reach = 0.0
    for away = EDGE, WIDEST, 3 do
        for i = 1, 4 do
            local turn = i * math.pi / 2
            local h = Spots.under(x + math.cos(turn) * away, y + math.sin(turn) * away, z + 2)
            if h == nil or math.abs(h - z) > FLAT then
                return reach
            end
        end
        reach = away
    end
    return reach
end

-- The widest flat roof around the lab, or nil.
local function find_roof(lab: any): (any, number)
    local best, best_wide = nil, 0.0
    for _, ring in RINGS do
        for i = 1, 8 do
            local turn = (i + ring / 48) * math.pi / 4
            local x, y = lab.x + math.cos(turn) * ring, lab.y + math.sin(turn) * ring
            local h = Spots.under(x, y, lab.z + HIGH + 10)
            if h ~= nil and h - lab.z >= LOW and h - lab.z <= HIGH then
                local reach = flat_around(x, y, h)
                if reach > best_wide then
                    best, best_wide = { x = x, y = y, z = h }, reach
                end
            end
        end
        if best_wide >= 10 then
            break -- big enough, and closer is better
        end
    end
    return best, best_wide
end

local function put(player: string, x: number, y: number, z: number)
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", player, x, y, z + 1, false, false, false, 0.0)
end

local function go_up(player: string)
    local h = hold :: Hold.Hold
    put(player, h.x + 2, h.y, h.z)
    Companion.place(h.x - 2, h.y, h.z + 1)
end

function Rooftop.start(lab: any, player: string): boolean
    door = lab
    local roof, reach = find_roof(lab)
    on_roof = roof ~= nil and not Game.in_vehicle(player)
    local at = if on_roof then roof else lab
    wide = if on_roof then reach else 20.0
    hold = Hold.new(at.x, at.y, at.z, math.max(wide, 12), cfg.escort_release)
    tank = Objects.create(TANK, at.x, at.y, at.z)
    Companion.stay(at.x - 2, at.y, at.z)
    if on_roof then
        go_up(player)
    end
    Companion.say("release")
    Notices.say(if on_roof then "Hold the roof until the tank is empty" else "No way up here. Hold the street until the tank is empty")
    return true
end

-- Zombies come over the edge of the roof.
local function over_the_edge(): (number?, number, number)
    local h = hold :: Hold.Hold
    for _ = 1, 6 do
        local turn = math.random() * math.pi * 2
        local x, y = h.x + math.cos(turn) * wide, h.y + math.sin(turn) * wide
        local z = Spots.under(x, y, h.z + 2)
        if z ~= nil and math.abs(z - h.z) <= FLAT * 2 then
            return x, y, z
        end
    end
    return nil, 0, 0
end

function Rooftop.tick(player: string): string?
    local h = hold :: Hold.Hold
    if tank ~= nil then
        Objects.settle(tank)
    end
    if on_roof then
        local x, y, z = Game.position(player)
        if x ~= nil and z < h.z - 3 and not Game.in_vehicle(player) and Game.distance(x, y, 0, door.x, door.y, 0) <= BACK_UP_AT then
            go_up(player)
        end
    end
    for _ = 1, 2 do
        local turn = math.random() * math.pi * 2
        Puffs.add({ x = h.x, y = h.y, z = h.z + 1.2, vx = math.cos(turn) * 3, vy = math.sin(turn) * 3, vz = 1.5, life = 2, size = 1.3, thick = 0.7, color = Look.FRESH })
    end
    if Hold.tick(h, player) then
        return "done"
    end
    local most = ZOMBIES_FIRST + (ZOMBIES_LAST - ZOMBIES_FIRST) * Hold.part(h)
    Wave.tick(player, math.min(math.floor(most), cfg.max_zombies), 2.5, nil, if on_roof then over_the_edge else nil)
    return nil
end

function Rooftop.stop()
    if tank ~= nil then
        Objects.remove(tank)
        tank = nil
    end
    -- There may be no other way down.
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if on_roof and hold ~= nil and Game.exists(player) and not Game.dead(player) then
        local _, _, z = Game.position(player)
        if math.abs(z - hold.z) < 5 then
            put(player, door.x, door.y, door.z)
        end
    end
    hold = nil
    on_roof = false
end

function Rooftop.todo(): string
    return if on_roof then "Hold the roof" else "Hold the street"
end

function Rooftop.stat(): { any }
    return { "Released", if hold ~= nil then Hold.words(hold) else "0%" }
end

return Rooftop
