-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Finds places in the world: where someone can stand near you, and streets further off.

local Game = require("@/core/game")
local Host = require("@/host")

local Spots = {}

-- A place to stand about `away` metres from a ped. With `hidden` it is out of your sight if any of the
-- tries is.
function Spots.near(ped: string, away: number, hidden: boolean): (number?, number, number)
    local px, py, pz = Game.position(ped)
    if px == nil then
        return nil, 0, 0
    end
    local fx, fy, fz = nil, 0.0, 0.0
    local from = math.random() * math.pi * 2
    for i = 1, 8 do
        local turn = from + i * math.pi / 4
        local x, y = px + math.cos(turn) * away, py + math.sin(turn) * away
        local out = buffer.create(16)
        if Game.call("PATH::GET_SAFE_COORD_FOR_PED", "v3,b,buf,i32->b", x, y, pz, true, out, 0) == true then
            local sx, sy, sz = buffer.readf32(out, 0), buffer.readf32(out, 4), buffer.readf32(out, 8)
            local d = Game.distance(sx, sy, sz, px, py, pz)
            if d > away * 0.5 and d < away * 1.5 then
                fx, fy, fz = sx, sy, sz
                if not hidden or Game.call("CAMERA::IS_SPHERE_VISIBLE", "v3,f32->b", sx, sy, sz, 1.5) ~= true then
                    break
                end
            end
        end
    end
    return fx, fy, fz
end

-- A place to stand up to `away` metres from a point.
function Spots.around(x: number, y: number, z: number, away: number): (number?, number, number)
    local turn, far = math.random() * math.pi * 2, away * (0.4 + 0.6 * math.random())
    local out = buffer.create(16)
    if Game.call("PATH::GET_SAFE_COORD_FOR_PED", "v3,b,buf,i32->b", x + math.cos(turn) * far, y + math.sin(turn) * far, z, true, out, 0) ~= true then
        return nil, 0, 0
    end
    local sx, sy, sz = buffer.readf32(out, 0), buffer.readf32(out, 4), buffer.readf32(out, 8)
    if Game.distance(sx, sy, 0, x, y, 0) > away * 2 then
        return nil, 0, 0
    end
    return sx, sy, sz
end

local MOTORWAY = 1 -- in the properties of a road
local FAST = 52.0 -- miles an hour from which nobody should stand on it: motorways and their ramps

-- Where the closest street is, which way it goes in radians, and whether its traffic is too fast for people on foot.
local function street_at(x: number, y: number, z: number): (number?, number, number, number, boolean)
    local out, heading = buffer.create(16), buffer.create(16)
    if Game.call("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING", "v3,buf,buf,i32->b", x, y, z, out, heading, 1) ~= true then
        return nil, 0, 0, 0, false
    end
    local sx, sy, sz = buffer.readf32(out, 0), buffer.readf32(out, 4), buffer.readf32(out, 8)
    if sx == 0 and sy == 0 then
        return nil, 0, 0, 0, false
    end
    local density, flags = buffer.create(16), buffer.create(16)
    local fast = Game.call("PATH::GET_VEHICLE_NODE_PROPERTIES", "v3,buf,buf->b", sx, sy, sz, density, flags) == true and bit32.btest(buffer.readu32(flags, 0), MOTORWAY)
    if not fast then
        local node = Game.call("PATH::GET_NTH_CLOSEST_VEHICLE_NODE_ID_WITH_HEADING", "v3,i32,buf,buf,i32->i32", sx, sy, sz, 1, buffer.create(16), buffer.create(16), 1)
        local limit = if type(node) == "number" and node ~= -1 then Game.call("PATH::_GET_ROAD_NODE_SPEED_LIMIT", "i32,b->f32", node, true) else nil
        fast = type(limit) == "number" and limit >= FAST
    end
    return sx, sy, sz, buffer.readf32(heading, 0), fast
end

local STEPS_ASIDE = { 0, 15, 35, 70 } -- metres; the game can say no at one place and know the street a few steps on

-- The street closest to a point and which way it goes, or nil when there is none within `within` metres of it. It asks up
-- to `most` metres aside. A motorway only when there is nothing else, and then the last value is true.
function Spots.street(x: number, y: number, z: number, within: number, most: number?): (number?, number, number, number, boolean)
    local fx, fy, fz, fh = nil, 0.0, 0.0, 0.0
    for _, aside in STEPS_ASIDE do
        for i = 1, if aside == 0 then 1 elseif aside <= math.min(within, most or math.huge) then 4 else 0 do
            local turn = i * math.pi / 2
            local sx, sy, sz, heading, fast = street_at(x + math.cos(turn) * aside, y + math.sin(turn) * aside, z)
            if sx ~= nil and math.sqrt((sx - x) ^ 2 + (sy - y) ^ 2) <= within then
                if not fast then
                    return sx, sy, sz, heading, false
                elseif fx == nil then
                    fx, fy, fz, fh = sx, sy, sz, heading
                end
            end
        end
    end
    return fx, fy, fz, fh, fx ~= nil
end

-- A street about `away` metres off in any direction, or nil when all the tries end up in the sea.
function Spots.street_away(x: number, y: number, z: number, away: number): (number?, number, number, number, boolean)
    local from = math.random() * math.pi * 2
    local fx, fy, fz, fh = nil, 0.0, 0.0, 0.0
    for i = 1, 16 do
        local turn = from + i * 2.4 -- goes round in big steps, so the tries are well spread
        local reach = away * (if i > 8 then 0.6 else 1)
        local sx, sy, sz, heading, fast = Spots.street(x + math.cos(turn) * reach, y + math.sin(turn) * reach, z, away * (if i > 12 then 0.5 else 0.3), if i % 4 == 0 then 15 else 0)
        if sx ~= nil and not fast then
            return sx, sy, sz, heading, false
        elseif sx ~= nil and fx == nil then
            fx, fy, fz, fh = sx, sy, sz, heading
        end
    end
    if fx ~= nil then
        Host.log("only a motorway was found")
    end
    return fx, fy, fz, fh, fx ~= nil
end

local FROM_THE_EDGE = 2.0 -- metres, for half a van
local WIDEST = 16.0
local ASIDE = 3.5 -- metres to the right of a street's own spot, when the game does not know the side of it

local HALF = 6.0 -- metres from the middle of a bus to its ends
local HALF_WIDE = 1.2
local ACROSS = 9.0 -- metres to the side at which a street has ended
local STEEP = 1.5 -- metres the ground may differ under the ends
local LINE_UP = 1.3 -- metres above the ground
local GOOD = 4 -- the most points a place can get
local AROUND = { 0, 25, 50, 80 } -- metres

local function on_road(x: number, y: number, z: number): boolean
    return Game.call("PATH::IS_POINT_ON_ROAD", "v3->b", x, y, z) == true
end

-- Whether anything stands between two points: a car, a wall, a tree.
local function blocked(ax: number, ay: number, bx: number, by: number, z: number): boolean
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", ax, ay, z, bx, by, z, -1, player or Game.NOBODY, 7)
    if type(test) ~= "number" or test == 0 then
        return false
    end
    local hit, at, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    return Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, at, normal, entity, false) == 2 and buffer.readi32(hit, 0) ~= 0
end

-- How well something as long as a bus stands here: road under both ends, none far to the sides (or it is a crossing or a
-- driveway), and nothing in the way.
local function judge(x: number, y: number, z: number, heading: number, room: boolean): number
    local fx, fy = -math.sin(heading), math.cos(heading)
    local points = 0
    for _, way in { 1, -1 } do
        points += if on_road(x + fx * HALF * way, y + fy * HALF * way, z) then 2 else 0
        points -= if on_road(x + fy * ACROSS * way, y - fx * ACROSS * way, z) then 1 else 0
    end
    if not room then
        return points
    end
    for _, way in { 1, -1 } do
        local ground = Spots.under(x + fx * HALF * way, y + fy * HALF * way, z + 3)
        if ground ~= nil and math.abs(ground - z) > STEEP then
            points -= 3
        end
    end
    for _, side in { -1, 0, 1 } do
        local ox, oy = x + fy * HALF_WIDE * side, y - fx * HALF_WIDE * side
        if blocked(ox - fx * HALF, oy - fy * HALF, ox + fx * HALF, oy + fy * HALF, z + LINE_UP) then
            return points - 3
        end
    end
    return points
end

-- The way a street really goes at a point. Near a crossing or a driveway the game can name the way of that one, and then
-- a bus would stand across the street. Also how good the place is; the most is 4.
function Spots.along(x: number, y: number, z: number, heading: number, room: boolean): (number, number)
    local as_told, across = judge(x, y, z, heading, room), judge(x, y, z, heading + math.pi / 2, room)
    if across > as_told + 1 then
        return heading + math.pi / 2, across
    end
    return heading, as_told
end

local function side_of(sx: number, sy: number, sz: number, heading: number): (number, number, number)
    local out = buffer.create(16)
    if Game.call("PATH::GET_POSITION_BY_SIDE_OF_ROAD", "v3,i32,buf->b", sx, sy, sz, 0, out) == true then
        local dx, dy = buffer.readf32(out, 0) - sx, buffer.readf32(out, 4) - sy
        local far = math.sqrt(dx * dx + dy * dy)
        local right = dx * math.cos(heading) + dy * math.sin(heading)
        if far > FROM_THE_EDGE and far < WIDEST and math.abs(right) > far * 0.8 then
            local to = (far - FROM_THE_EDGE) / far
            if right < 0 then
                heading += math.pi -- that is the left side, so it faces the other way
            end
            return sx + dx * to, sy + dy * to, heading
        end
    end
    return sx + math.cos(heading) * ASIDE, sy + math.sin(heading) * ASIDE, heading
end

-- A place to leave a vehicle: at the side of a street close to a point, along it, with room for a bus. Returns its
-- heading too. When no place is good it is the best there is.
function Spots.parking(x: number, y: number, z: number, within: number): (number?, number, number, number)
    local bx, by, bz, bh, best = nil, 0.0, 0.0, 0.0, -math.huge
    local told, tries = 0.0, 0
    for _, aside in AROUND do
        for i = 1, if aside == 0 then 1 else 4 do
            local turn = i * math.pi / 2
            local sx, sy, sz, node = Spots.street(x + math.cos(turn) * aside, y + math.sin(turn) * aside, z, within, 15)
            if sx == nil then
                continue
            end
            tries += 1
            local heading = Spots.along(sx, sy, sz, node, false)
            local px, py, way = side_of(sx, sy, sz, heading)
            local points = judge(px, py, sz, way, true)
            if points > best then
                bx, by, bz, bh, best, told = px, py, sz, way, points, node
            end
            if points >= GOOD then
                break
            end
        end
        if best >= GOOD then
            break
        end
    end
    if bx == nil then
        bx, by, bz, bh = Spots.street(x, y, z, within) -- it asks further around
        if bx == nil then
            return nil, 0, 0, 0
        end
        told = bh
        bx, by, bh = side_of(bx :: number, by, bz, bh)
    end
    Host.log(string.format("parking: %.0f %.0f %.0f, the street is said to go %.2f, it stands %.2f, %.0f points after %d places", bx, by, bz, told, bh, best, tries))
    return bx, by, bz, bh
end

-- The one of these { x, y, z } places closest to a point, but no closer than `least`. Nil when none is
-- within `most` metres.
function Spots.closest(places: { { number } }, x: number, y: number, least: number, most: number): { number }?
    local best, best_away = nil, most
    for _, p in places do
        local away = Game.distance(p[1], p[2], 0, x, y, 0)
        if away >= least and away < best_away then
            best, best_away = p, away
        end
    end
    return best
end

-- How high the first thing under a point is: the ground, a floor or a roof. Nil when nothing is loaded there.
function Spots.under(x: number, y: number, z: number): number?
    local height, normal = buffer.create(16), buffer.create(16)
    if Game.call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, z, height, normal) ~= true then
        return nil
    end
    return buffer.readf32(height, 0)
end

local CLEAR = 9.0 -- metres of open air above
local WIDE = 5.0 -- and to all sides

-- Whether something as big as a house has room to stand at a point: open sky, and nothing tall next to it. Also
-- true when nothing is loaded there to tell by.
function Spots.has_room(x: number, y: number, z: number): boolean
    local floor = Spots.under(x, y, z + 1) or z
    for i = 0, 8 do
        local turn = i * math.pi / 4
        local away = if i == 0 then 0 else WIDE
        local top = Spots.under(x + math.cos(turn) * away, y + math.sin(turn) * away, z + CLEAR)
        if top ~= nil and math.abs(top - floor) > 2 then
            return false
        end
    end
    return true
end

-- The closest place with that much room within `most` metres, this one included, or nil.
function Spots.room(x: number, y: number, z: number, most: number): (number?, number, number)
    if Spots.has_room(x, y, z) then
        return x, y, z
    end
    for away = 6, most, 6 do
        for i = 1, 8 do
            local turn = i * math.pi / 4
            local cx, cy = x + math.cos(turn) * away, y + math.sin(turn) * away
            local floor = Spots.under(cx, cy, z + CLEAR)
            if floor ~= nil and math.abs(floor - z) < 4 and Spots.has_room(cx, cy, floor + 1) then
                return cx, cy, floor + 1
            end
        end
    end
    return nil, 0, 0
end

return Spots
