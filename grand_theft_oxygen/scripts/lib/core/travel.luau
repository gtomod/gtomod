-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Takes you somewhere at once, with the vehicle you are in. The place is loaded first, so that you do not fall
-- through the ground. Only the test runs use it.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Spots = require("@/core/spots")

local LEAST, MOST = 0.75, 10.0 -- seconds to wait for the place to load
local LOOK_EVERY = 0.25
local AROUND = 55.0 -- metres around it that are loaded first
local SETTLES = 0.75
local SANK = 1.2 -- metres
local LANDINGS = 3
local OVER = 0.15 -- metres above the ground that it is let go

local Travel = {}

type Trip = { x: number, y: number, z: number, thing: string, in_car: boolean, since: number, scene: boolean, heading: number?, landed_at: number?, rests: number?, landings: number }
local trip: Trip? = nil
local next_look = 0.0

function Travel.busy(): boolean
    return trip ~= nil
end

local function finish()
    local t = trip
    if t == nil then
        return
    end
    trip = nil
    if t.scene then
        Game.call("STREAMING::LOAD_SCENE_STOP", "->")
    end
    Game.call("STREAMING::CLEAR_FOCUS", "->")
    if Game.exists(t.thing) then
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", t.thing, false)
    end
end

-- Turns you, or what you are in, and what you see, which the game would leave as it was.
function Travel.face(thing: string, heading: number)
    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", thing, math.atan2(math.sin(heading), math.cos(heading)))
    Game.call("CAMERA::_CUT_GAMEPLAY_CAM_TO_RELATIVE_HEADING_AND_PITCH", "f32,f32->", 0.0, 0.0)
end

-- `heading` is the way to face there, in radians.
function Travel.to(player: string, x: number, y: number, z: number, heading: number?)
    finish()
    local in_car = Game.in_vehicle(player)
    local thing = if in_car then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else player
    if not Game.valid(thing) then
        thing, in_car = player, false
    end
    Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", thing, true)
    Game.call("STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", x, y, z, 0.0, 0.0, 0.0)
    if Game.call("STREAMING::IS_LOAD_SCENE_ACTIVE", "->b") == true then
        Game.call("STREAMING::LOAD_SCENE_STOP", "->")
    end
    local scene = Game.call("STREAMING::LOAD_SCENE_START_SPHERE", "v3,f32,i32->b", x, y, z, AROUND, 0) == true
    trip = { x = x, y = y, z = z, thing = thing, in_car = in_car, since = Game.now, scene = scene, heading = heading, landed_at = nil, rests = nil, landings = 0 }
    next_look = 0.0
end

-- To a street about so far from a place, or further off when there is none so close: the place itself can be a room that
-- the game only draws once you walk in, or have something as big as a van standing on it. A
-- motorway only when there is nothing else.
function Travel.beside(player: string, x: number, y: number, z: number, away: number)
    local fast: { number }? = nil
    for _, reach in { away, away + 30, away + 80 } do
        for i = 0, 3 do
            local turn = i * math.pi / 2
            local sx, sy, sz, heading, motorway = Spots.street(x + math.cos(turn) * reach, y + math.sin(turn) * reach, z, reach)
            if sx ~= nil and Game.distance(sx, sy, 0, x, y, 0) >= away * 0.6 then
                if not motorway then
                    Travel.to(player, sx, sy, sz, if Game.in_vehicle(player) then heading else nil)
                    return
                end
                fast = fast or { sx, sy, sz, heading }
            end
        end
    end
    if fast ~= nil then
        Travel.to(player, fast[1], fast[2], fast[3], if Game.in_vehicle(player) then fast[4] else nil)
        return
    end
    Travel.to(player, x + away, y, z)
end

-- From the middle of a vehicle down to its wheels. A bus let go at the height of a person is halfway in the road.
local function height_of(thing: string): number
    local low, high = buffer.create(16), buffer.create(16)
    Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", thing), low, high)
    return math.clamp(-buffer.readf32(low, 8), 0, 4)
end

local function land(t: Trip)
    t.landed_at = Game.now
    t.landings += 1
    local z = t.z + 1
    if t.in_car then
        local ground = Spots.under(t.x, t.y, t.z + 2.5)
        z = (if ground ~= nil and math.abs(ground - t.z) < 2 then ground else t.z) + math.max(1, height_of(t.thing) + OVER)
    end
    t.rests = z
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", t.thing, t.x, t.y, z, false, false, false, 0.0)
    if t.heading ~= nil then
        Travel.face(t.thing, if t.in_car then (Spots.along(t.x, t.y, t.z, t.heading, false)) else t.heading)
    end
    if t.in_car then
        Game.call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", t.thing, true, 0, true)
    else
        Game.call("ENTITY::PLACE_ENTITY_ON_GROUND_PROPERLY", "h,b->b", t.thing, false)
    end
    Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", t.thing, false)
end

Events.on("tick", function()
    local t = trip
    if t == nil or Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    if not Game.exists(t.thing) then
        finish()
        return
    elseif t.landed_at ~= nil then
        if Game.now - t.landed_at >= SETTLES then
            local _, _, z = Game.position(t.thing)
            if t.in_car and z ~= nil and t.rests ~= nil and z < t.rests - SANK - 1 and t.landings < LANDINGS then
                Host.log(string.format("travel: it sank %.1f m, so it is put down again", t.rests - z))
                land(t)
                return
            end
            finish()
        end
        return
    end
    Game.call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", t.x, t.y, t.z)
    local waited = Game.now - t.since
    local loaded = not t.scene or Game.call("STREAMING::IS_LOAD_SCENE_LOADED", "->b") == true
    loaded = loaded and Game.call("ENTITY::HAS_COLLISION_LOADED_AROUND_POSITION", "v3->b", t.x, t.y, t.z) == true
    if (loaded and waited >= LEAST) or waited >= MOST then
        land(t)
    end
end)
Events.on("unload", finish)

return Travel
