-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- People who wait at a stop and get on your vehicle. Zombies leave them alone; what goes wrong with them is up
-- to the mode.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Ride = require("@/core/joined_2")("core/ride")
local Settings = require("@/core/settings")
local Spots = require("@/core/joined_2")("core/spots")

local GETS_IN_WITHIN = 9.0 -- seconds to walk to the door, then they are simply in
local AT_THE_SIDE = 1.3 -- metres from the bus that count as being there
local RUNS = 2.0
local LOOK_EVERY = 0.5
local TRY_EVERY = 4.0
local NEVER_IN = 4.0 -- seconds of putting somebody in a seat without the game doing it
local STANDING = 10 -- how many can stand in the aisle, behind each other
local FLOOR = 0.3 -- how far up in a bus its floor is, as part of the whole height
local FRONT, BACK = 2.8, 1.2 -- metres kept free at both ends
local FROM_WALL = 0.55 -- metres from the side of the bus to the middle of somebody who sits
-- People sitting on a bench or a chair, for men and women, as the game plays them in the street. The next one is tried
-- when the game doesn't take one.
local SITTING = { 0xD764A948, 0x3168E410, 0xCE2530B4 }
local SITS_AFTER = 0.3 -- seconds from letting go of what they did until the pose
local LOOKS_AFTER = 1.5 -- seconds until it must be on
local LOOKS_AGAIN = 3.0
local SLIPS_AFTER = 0.8 -- seconds
local SLIPS = 1.0 -- metres from the place at which somebody is not held any more
local SIT_TRIES = 6 -- then they stand

local MODELS = {
    "a_f_x_aa_tourist_casual_xxl_low_00",
    "a_m_x_aa_sportsfan_casual_mixed_mid_00",
    "a_f_x_aa_golfer_sport_mixed_mid_00",
    "a_m_x_aa_tourist_casual_xxl_low_00",
    "a_f_x_aa_sportsfan_casual_mixed_mid_00",
    "a_m_x_aa_golfer_sport_mixed_mid_00",
    "a_f_x_aa_hospitalpatients_mixed_mixed_mid_00",
    "a_m_x_aa_hospitalpatients_mixed_mixed_mid_00",
}

export type Passenger = {
    name: string,
    state: string, -- "coming" (not in the world yet), "waiting", "boarding" or "aboard"
    x: number,
    y: number,
    z: number,
    ped: string?,
    seat: number?,
    stands: number?, -- in the aisle, counted from the front, when the game had no seat
    since: number, -- when the state began
    sits: boolean?, -- on a place next to the aisle instead of in it
    sit_at: number?, -- when to ask for the pose
    look_at: number?, -- when to see whether it is on
    sit_tries: number?,
    sat: boolean?, -- the pose has been on
}

local Passengers = {}

local cfg = Settings.values

Passengers.list = {} :: { Passenger }

local spawner = Host.new_spawner()
local game = 0
local next_look = 0.0

local function ready(p: Passenger, ped: string)
    p.ped, p.state, p.since = ped, "waiting", Game.now
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
    Game.call("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", ped, 0, false)
    Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, 634, true) -- no chatting
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
end

local function bring(p: Passenger, x: number, y: number, z: number, tries: number)
    local this_game = game
    spawner:spawn_async({ model = MODELS[math.random(#MODELS)], x = x, y = y, z = z, behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
        if ped ~= nil then
            spawner:untrack(ped)
        end
        if this_game ~= game or table.find(Passengers.list, p) == nil then
            if ped ~= nil then
                Game.delete_ped(ped)
            end
        elseif ped ~= nil then
            ready(p, ped)
        elseif tries > 1 then
            bring(p, x, y, z, tries - 1)
        else
            Host.problem(p.name .. " could not appear: " .. tostring(problem))
            table.remove(Passengers.list, table.find(Passengers.list, p))
        end
    end)
end

-- Somebody waiting at a place. They get on by themselves once Passengers.board is called.
function Passengers.add(name: string, x: number, y: number, z: number): Passenger
    local px, py, pz = Spots.around(x, y, z, 5)
    if px == nil then
        px, py, pz = x, y, z
    end
    local p: Passenger = { name = name, state = "coming", x = px, y = py, z = pz, ped = nil, seat = nil, stands = nil, since = Game.now }
    table.insert(Passengers.list, p)
    bring(p, px, py, pz, 3)
    return p
end

-- Where on the bus: 0 is the very front and 1 the back.
function Passengers.part(p: Passenger): number
    return if p.stands ~= nil then p.stands / STANDING else (p.seat or 0) / Passengers.seats()
end

function Passengers.aboard(): { Passenger }
    local list = {}
    for _, p in Passengers.list do
        if p.state == "aboard" then
            table.insert(list, p)
        end
    end
    table.sort(list, function(a, b)
        return Passengers.part(a) < Passengers.part(b)
    end)
    return list
end

function Passengers.seats(): number
    local seats = if Ride.vehicle ~= nil then Game.call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", Ride.vehicle) else nil
    return if type(seats) == "number" and seats > 0 then seats else 3
end

-- "in the front", "in the middle" or "in the back".
function Passengers.where(p: Passenger): string
    local part = Passengers.part(p)
    return if part < 0.34 then "in the front" elseif part < 0.67 then "in the middle" else "in the back"
end

local told: string? = nil -- the vehicle whose seats are in the log

local function tell_seats()
    if told == Ride.vehicle then
        return
    end
    told = Ride.vehicle
    local words = {}
    for seat = -1, Passengers.seats() - 1 do
        table.insert(words, string.format("%d %s", seat, tostring(Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", Ride.vehicle, seat))))
    end
    Host.log(string.format("seats for passengers: %s; free: %s", tostring(Game.call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", Ride.vehicle)), table.concat(words, ", ")))
end

local function free_standing(): number?
    local taken: { [number]: boolean } = {}
    for _, p in Passengers.list do
        if p.stands ~= nil then
            taken[p.stands] = true
        end
    end
    local free = {}
    for i = 1, STANDING do
        if not taken[i] then
            table.insert(free, i)
        end
    end
    return if #free > 0 then free[math.random(#free)] else nil
end

-- Where somebody without a seat of the game goes, seen from the middle of the bus: in the aisle behind each other, or in
-- rows of two along the sides.
local function place(spot: number, sits: boolean): (number, number, number)
    local low, high = buffer.create(16), buffer.create(16)
    Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", Ride.vehicle), low, high)
    local back, bottom = buffer.readf32(low, 4) + BACK, buffer.readf32(low, 8)
    local front, top = buffer.readf32(high, 4) - FRONT, buffer.readf32(high, 8)
    if front < back then
        front, back = 0, 0
    end
    local z = bottom + (top - bottom) * FLOOR + 1 -- the middle of a body is a metre above its feet
    if not sits then
        return 0, front - (front - back) * (spot - 1) / (STANDING - 1), z
    end
    local rows = STANDING / 2
    local row = math.floor((spot - 1) / 2)
    local x = math.max(0, buffer.readf32(high, 0) - FROM_WALL - cfg.bus_sit_in / 100)
    return if spot % 2 == 1 then -x else x, front - (front - back) * row / (rows - 1) + cfg.bus_sit_on / 100, z + cfg.bus_sit_up / 100
end

local function hold(p: Passenger): (number, number)
    local x, y, z = place(p.stands :: number, p.sits == true)
    Game.call("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", p.ped, Ride.vehicle, -1, x, y, z, 0, 0, 0, false, false, false, false, 2)
    return y, z
end

-- The game's buses have few seats that people can use, so the others sit along the sides or stand, held to the bus.
local function stand(p: Passenger): boolean
    local spot = p.stands or free_standing()
    if spot == nil or p.ped == nil then
        return false
    end
    p.seat, p.stands, p.state, p.since = nil, spot, "aboard", Game.now
    p.sits, p.sat, p.sit_tries, p.look_at = cfg.bus_sit, false, 0, nil
    p.sit_at = if p.sits then Game.now + SITS_AFTER else nil
    Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", p.ped, false, false)
    if not p.sits then
        Game.call("TASK::TASK_STAND_STILL", "h,i32->", p.ped, -1)
    end
    local y, z = hold(p)
    Host.log(string.format("%s %s, %.1f m along and %.1f m up", p.name, if p.sits then "gets a place at the side" else "stands in the aisle", y, z))
    Events.fire("got_on", p)
    return true
end

-- Whether they are where they belong. In the real game a sitting pose let go of the bus, and they stayed hanging outside.
local function slipped(p: Passenger): boolean
    local x, y = Game.position(p.ped)
    local bx, by = Game.position(Ride.vehicle)
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", Ride.vehicle)
    if x == nil or bx == nil or type(heading) ~= "number" then
        return false
    end
    local side, ahead = place(p.stands :: number, true)
    local wx = bx + side * math.cos(heading) - ahead * math.sin(heading)
    local wy = by + side * math.sin(heading) + ahead * math.cos(heading)
    return Game.distance(x, y, 0, wx, wy, 0) > SLIPS + Ride.speed() * 0.1
end

local function stand_up(p: Passenger, why: string)
    p.sits, p.look_at, p.sit_at = false, nil, nil
    Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", p.ped, false, false)
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", p.ped, -1)
    hold(p)
    Host.log(p.name .. " " .. why .. ", so they stand")
end

-- Gets somebody to sit, and sees to it that they stay that way.
local function keep_sitting(p: Passenger)
    if p.look_at ~= nil and Game.now - p.since > SLIPS_AFTER and slipped(p) then
        stand_up(p, "was no longer held by the bus")
        return
    end
    if p.sit_at ~= nil and Game.now >= p.sit_at then
        local tries = (p.sit_tries or 0) + 1
        p.sit_tries, p.sit_at, p.look_at = tries, nil, Game.now + LOOKS_AFTER
        -- how long (until told otherwise), whether to play sitting down, and what the game uses when left alone
        Game.call("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", p.ped, SITTING[(tries - 1) % #SITTING + 1], -1, false, 0, -1.0, false)
    elseif p.look_at ~= nil and Game.now >= p.look_at then
        local tries = p.sit_tries or 0
        if Game.call("TASK::PED_HAS_USE_SCENARIO_TASK", "h->b", p.ped) == true then
            if not p.sat then
                Host.log(string.format("%s sits, pose %d", p.name, (tries - 1) % #SITTING + 1))
            end
            p.sat = true
            p.look_at = Game.now + LOOKS_AGAIN
            return
        end
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", p.ped, false, false)
        if tries < SIT_TRIES then
            p.look_at, p.sit_at = nil, Game.now + SITS_AFTER
            return
        end
        stand_up(p, "would not sit")
    end
end

-- Whether somebody has reached the side of the bus.
local function is_beside(ped: string): boolean
    local bus = Ride.vehicle
    local x, y = Game.position(ped)
    local bx, by = Game.position(bus)
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", bus)
    if x == nil or bx == nil or type(heading) ~= "number" then
        return false
    end
    local low, high = buffer.create(16), buffer.create(16)
    Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", bus), low, high)
    local dx, dy = x - bx, y - by
    local aside, along = dx * math.cos(heading) + dy * math.sin(heading), dy * math.cos(heading) - dx * math.sin(heading)
    local off_x = math.max(buffer.readf32(low, 0) - aside, aside - buffer.readf32(high, 0), 0)
    local off_y = math.max(buffer.readf32(low, 4) - along, along - buffer.readf32(high, 4), 0)
    return math.sqrt(off_x ^ 2 + off_y ^ 2) < AT_THE_SIDE
end

-- No seat for this one: they run to the bus, and only then stand in the aisle.
local function run_to_it(p: Passenger): boolean
    local spot = free_standing()
    if spot == nil then
        return false
    end
    p.stands, p.state, p.since = spot, "boarding", Game.now
    Game.call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", p.ped, Ride.vehicle, -1, 1.0, RUNS)
    return true
end

-- The seats a player and the game's own people have left, spread over the whole vehicle.
local function free_seat(): number?
    local taken: { [number]: boolean } = {}
    for _, p in Passengers.list do
        if p.seat ~= nil then
            taken[p.seat] = true
        end
    end
    local free = {}
    for seat = 0, Passengers.seats() - 1 do
        if not taken[seat] and Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", Ride.vehicle, seat) == true then
            table.insert(free, seat)
        end
    end
    return if #free > 0 then free[math.random(#free)] else nil
end

-- Everyone who waits gets on. Returns how many are not in yet, and how many there was no seat for.
function Passengers.board(): (number, number)
    local busy, no_seat = 0, 0
    tell_seats()
    for _, p in Passengers.list do
        if p.state == "waiting" then
            local seat = free_seat()
            if seat == nil then
                no_seat += if run_to_it(p) then 0 else 1
            else
                p.seat, p.state, p.since = seat, "boarding", Game.now
                Game.call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", p.ped, Ride.vehicle, 6000, seat, 2.0, 0)
            end
        end
        if p.state == "boarding" or p.state == "coming" then
            busy += 1
        end
    end
    return busy, no_seat
end

-- Out of the vehicle, on their feet next to it. They are no longer on the list; returns their ped.
function Passengers.put_off(p: Passenger): string?
    local at = table.find(Passengers.list, p)
    if at ~= nil then
        table.remove(Passengers.list, at)
    end
    local ped = p.ped
    if ped == nil or not Game.exists(ped) then
        return nil
    end
    if p.stands ~= nil and p.state == "aboard" then
        Game.call("ENTITY::DETACH_ENTITY", "h,b,b->", ped, true, false)
    end
    local x, y, z = Game.position(ped)
    if Game.in_vehicle(ped) or p.sits then
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
    end
    if x ~= nil then
        local sx, sy, sz = Spots.around(x, y, z, 6)
        if sx ~= nil then
            Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, sx, sy, sz + 1, false, false, false, 0.0)
        end
    end
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, false)
    return ped
end

-- Gives everyone back to the game: they get off and go about their day.
function Passengers.clear()
    game += 1
    for _, p in table.clone(Passengers.list) do
        local ped = Passengers.put_off(p)
        if ped ~= nil then
            Game.release(ped)
        end
    end
    table.clear(Passengers.list)
    spawner:cleanup("delete")
end

Events.on("tick", function(step)
    spawner:tick(step)
    if #Passengers.list == 0 or Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    for _, p in table.clone(Passengers.list) do
        if p.ped ~= nil and not Game.exists(p.ped) then
            if p.state ~= "coming" and Game.now - p.since > TRY_EVERY then -- the game took them away
                p.ped, p.state, p.seat, p.stands, p.since = nil, "coming", nil, nil, Game.now
                local vehicle = Ride.vehicle
                local x, y, z = if vehicle ~= nil and Game.exists(vehicle) then Game.position(vehicle) else p.x, p.y, p.z
                bring(p, x or p.x, y, z, 3)
            end
        elseif p.state == "boarding" and Ride.vehicle ~= nil and p.ped ~= nil then
            if p.seat == nil then
                local arrived = is_beside(p.ped)
                if arrived or Game.now - p.since > GETS_IN_WITHIN then
                    if not arrived then
                        Host.log(p.name .. " did not reach the bus in time, so they are put in it")
                    end
                    stand(p)
                end
            elseif Game.in_vehicle(p.ped) then
                p.state, p.since = "aboard", Game.now
                Events.fire("got_on", p)
            elseif Game.now - p.since > GETS_IN_WITHIN + NEVER_IN and stand(p) then
                continue
            elseif Game.now - p.since > GETS_IN_WITHIN then
                Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p.ped, Ride.vehicle, p.seat)
            end
        elseif p.state == "aboard" and p.sits and p.ped ~= nil and Ride.vehicle ~= nil then
            keep_sitting(p)
        end
    end
end)

-- So that you can see what a change does.
for _, key in { "bus_sit_up", "bus_sit_in", "bus_sit_on" } do
    Settings.on_change(key, function()
        if Ride.vehicle == nil or not Game.exists(Ride.vehicle) then
            return
        end
        for _, p in Passengers.list do
            if p.sits and p.state == "aboard" and p.ped ~= nil and Game.exists(p.ped) then
                hold(p)
            end
        end
    end)
end
Events.on("ended", Passengers.clear)
Events.on("unload", Passengers.clear)

return Passengers
