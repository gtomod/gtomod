-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A city that empties: the more land the zombies hold, the fewer people drive and walk about, and the more cars stand
-- where somebody left them. The game takes how much traffic there is anew in every frame, so nothing has to be undone.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Settings = require("@/core/settings")
local Spots = require("@/core/joined")("spots")
local Vehicles = require("@/core/joined")("vehicles")

local MODELS = { "primo", "stanier", "emperor", "intruder", "willard", "minivan", "granger", "futo" }
local LOOK_EVERY = 1.5 -- seconds
local NEAREST, FURTHEST = 70.0, 170.0 -- metres from you at which one is put there, never where you see it
local GONE_AT = 260.0
local APART = 14.0
local STANDS_WITHIN = 6.0 -- metres from where it was put
local FOUND_WITHIN = 8.0 -- seconds
local ASIDE = 2.0 -- metres from the middle of the lane
local DRIVERS_DOOR, OTHER_DOOR = 0, 1
local OPEN = 0.3 -- of all the way
local DOOR_TRIES = 4 -- a vehicle that was made a moment ago may not listen yet
local CARS_TOLD = 12 -- lines in the log
local SAYS_EVERY = 30.0 -- in the log

type Car = { model: string, x: number, y: number, z: number, since: number, made: boolean, vehicle: string?, tries: number, both: boolean }

local cfg = Settings.values
local City = {}

local level = 0.0 -- how far the city has fallen, from 0 to 1
local with_people = false -- around the place survivors are sent to
local cars: { Car } = {}
local next_look, next_word = 0.0, 0.0
local next_model = 0
local no_cars = false
local cars_told = 0

-- What is left of it at this level, when `percent` is left at the end. It falls faster at first.
local function left(percent: number): number
    local last = percent / 100
    return last + (1 - last) * (1 - level) ^ 2
end

function City.drivers(): number
    return left(cfg.roam_drivers)
end

function City.people(): number
    return if with_people then 1 else left(cfg.roam_people)
end

function City.set(now: number, safe_place: boolean)
    level, with_people = math.clamp(now, 0, 1), safe_place
end

local function let_go(i: number)
    local car = table.remove(cars, i) :: Car
    if car.vehicle ~= nil and Game.exists(car.vehicle) then
        Game.release(car.vehicle)
    end
end

local function leave(car: Car, vehicle: string)
    car.vehicle = vehicle
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", vehicle, true, true)
    Game.call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", vehicle, false, true, false)
end

-- Again and again until the driver's door stands open, and then one line in the log about where to look.
local function open_doors(car: Car, vehicle: string)
    local angle = Game.call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO", "h,i32->f32", vehicle, DRIVERS_DOOR)
    local open = type(angle) == "number" and angle >= OPEN
    if not open and car.tries < DOOR_TRIES then
        car.tries += 1
        Game.call("VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", vehicle, DRIVERS_DOOR, false, car.tries % 2 == 0)
        if car.both then
            Game.call("VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", vehicle, OTHER_DOOR, false, car.tries % 2 == 0)
        end
        return
    end
    if cars_told < CARS_TOLD then
        cars_told += 1
        Host.log(string.format("city: a %s left behind at %.0f %.0f %.0f, its door %s after %d tries", car.model, car.x, car.y, car.z, if open then "open" else "shut (" .. tostring(angle) .. ")", car.tries))
    end
    car.tries = DOOR_TRIES + 1
end

local function put_one(x: number, y: number, z: number)
    local sx, sy, sz, heading, fast = Spots.street_away(x, y, z, NEAREST + math.random() * (FURTHEST - NEAREST))
    if sx == nil or fast then
        return
    end
    local aside = (math.random() * 2 - 1) * ASIDE
    sx, sy = sx + math.cos(heading) * aside, sy + math.sin(heading) * aside
    local far = Game.distance(sx, sy, 0, x, y, 0)
    if far < NEAREST or far > GONE_AT or Game.on_screen(sx, sy, sz + 1) ~= nil then
        return
    end
    for _, car in cars do
        if Game.distance(sx, sy, 0, car.x, car.y, 0) < APART then
            return
        end
    end
    next_model = next_model % #MODELS + 1
    local car: Car = { model = MODELS[next_model], x = sx, y = sy, z = sz, since = Game.now, made = false, vehicle = nil, tries = 0, both = math.random() < 0.4 }
    table.insert(cars, car)
    local turned = if math.random() < 0.7 then (math.random() - 0.5) * 0.6 else (math.random() - 0.5) * 2.6
    Vehicles.create(car.model, sx, sy, sz + 0.5, heading + turned, function(taken)
        car.made, car.since = taken, Game.now
        if not taken then
            local at = table.find(cars, car)
            if at ~= nil then
                table.remove(cars, at)
            end
            if not no_cars then
                no_cars = true
                Host.log("city: the game did not make a " .. car.model)
            end
        end
    end)
end

local function look(player: string)
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    for i = #cars, 1, -1 do
        local car = cars[i]
        if car.vehicle ~= nil then
            local cx, cy = nil, 0.0
            if Game.exists(car.vehicle) then
                cx, cy = Game.position(car.vehicle)
            end
            if cx == nil or Game.distance(x, y, 0, cx, cy, 0) > GONE_AT then
                let_go(i)
            else
                car.x, car.y = cx, cy
                if car.tries <= DOOR_TRIES then
                    open_doors(car, car.vehicle)
                end
            end
        elseif car.made then
            local vehicle = Vehicles.find(car.model, car.x, car.y, car.z, STANDS_WITHIN)
            if vehicle ~= nil then
                leave(car, vehicle)
            elseif Game.now - car.since > FOUND_WITHIN then
                table.remove(cars, i)
            end
        end
    end
    if #cars < math.floor(cfg.roam_cars * math.min(1, level * 1.4) + 0.5) then
        put_one(x, y, z)
    end
end

function City.cars(): number
    local there = 0
    for _, car in cars do
        there += if car.vehicle ~= nil then 1 else 0
    end
    return there
end

-- In every frame while the mode runs.
function City.tick(player: string)
    if level <= 0 then
        return
    end
    local drivers, people = City.drivers(), City.people()
    Game.call("VEHICLE::SET_RANDOM_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", drivers)
    Game.call("VEHICLE::_SET_VEHICLE_DENSITY_MULTIPLIER_ON_ROADS_THIS_FRAME", "f32->", drivers)
    Game.call("PED::SET_PED_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", people)
    Game.call("PED::SET_SCENARIO_PED_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", people)
    if Game.now >= next_look then
        next_look = Game.now + LOOK_EVERY
        look(player)
    end
    if Game.now >= next_word then
        next_word = Game.now + SAYS_EVERY
        local all, driven = Vehicles.near(player)
        Host.log(string.format("city: %.0f%% fallen, drivers at %.0f%%, people at %.0f%%, %d vehicles near you, %d with a driver, %d left behind", level * 100, drivers * 100, people * 100, all, driven, City.cars()))
    end
end

function City.stop()
    level, with_people, next_look, next_word, no_cars, cars_told = 0, false, 0, 0, false, 0
    for i = #cars, 1, -1 do
        let_go(i)
    end
end
Events.on("unload", City.stop)

return City
