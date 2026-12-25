-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Puts one of the game's vehicles in the world.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")

local LOADS_WITHIN = 10.0 -- seconds
local WHEELS = 0.4 -- metres that the middle of a vehicle may be up without a lift
local KEEP_FOR = 3.0 -- the model stays loaded this long after the game took the request

type Order = { model: string, x: number, y: number, z: number, heading: number, since: number, made_at: number?, on_done: (boolean) -> () }

local Vehicles = {}

local orders: { Order } = {}

-- `on_done` hears whether the game took the request. It appears a moment later, and the game does not say
-- which vehicle it is. The heading is in radians.
function Vehicles.create(model: string, x: number, y: number, z: number, heading: number, on_done: (boolean) -> ())
    if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) ~= true then
        on_done(false)
        return
    end
    Game.call("STREAMING::REQUEST_MODEL", "u64->", Host.model_hash(model))
    table.insert(orders, { model = model, x = x, y = y, z = z, heading = heading, since = Game.now, on_done = on_done })
end

local function release(index: number)
    local o = table.remove(orders, index) :: Order
    Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Host.model_hash(o.model))
end

-- True for the last look at this one.
local function step(o: Order): boolean
    if o.made_at ~= nil then
        return Game.now - o.made_at > KEEP_FOR
    end
    local hash = Host.model_hash(o.model)
    if Game.call("STREAMING::HAS_MODEL_LOADED", "u64->b", hash) == true then
        local low, high = buffer.create(16), buffer.create(16)
        Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", hash, low, high)
        local z = o.z + math.clamp(-buffer.readf32(low, 8) - WHEELS, 0, 3) -- so that a tall one is not made in the road
        local taken = Game.call("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", hash, o.x, o.y, z, o.heading)
        if taken == 1 then
            o.made_at = Game.now
            o.on_done(true)
            return false
        elseif taken ~= 0 then -- 0 means its queue is full, so ask again
            o.on_done(false)
            return true
        end
    end
    if Game.now - o.since > LOADS_WITHIN then
        o.on_done(false)
        return true
    end
    return false
end

-- The game wants to be told what to look for, and what each number stands for is not written down.
local LOOKS = { 70, 127, 0, 16386, 23 }
local known_look: number? = nil

-- One of this model that stands within so many metres of a place, or nil when the game names none.
function Vehicles.find(model: string, x: number, y: number, z: number, within: number): string?
    for _, look in if known_look ~= nil then { known_look } else LOOKS do
        local vehicle = Game.call("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", x, y, z, within, Host.model_hash(model), look)
        if Game.exists(vehicle) then
            if known_look == nil then
                known_look = look
                Host.log(string.format("vehicles are found with %d", look))
            end
            return vehicle
        end
    end
    return nil
end

-- The plane or helicopter this ped is in, or nil.
function Vehicles.aircraft(ped: string): string?
    if not Game.in_vehicle(ped) then
        return nil
    end
    local vehicle = Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
    if not Game.valid(vehicle) then
        return nil
    end
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", vehicle)
    local flies = Game.call("VEHICLE::IS_THIS_MODEL_A_PLANE", "u64->b", model) == true or Game.call("VEHICLE::IS_THIS_MODEL_A_HELI", "u64->b", model) == true
    return if flies then vehicle else nil
end

-- Seats -----------------------------------------------------------------------------------------------

local SEATS_WITHIN = 4.0 -- seconds
type Question = { models: { string }, seats: { [string]: number }, since: number, on_done: ({ string }) -> () }
local questions: { Question } = {}

-- Puts these models in order, the one with the most seats first. Those the game does not have or does not load in time
-- come last, in the order they had.
function Vehicles.by_seats(models: { string }, on_done: ({ string }) -> ())
    for _, model in models do
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
            Game.call("STREAMING::REQUEST_MODEL", "u64->", Host.model_hash(model))
        end
    end
    table.insert(questions, { models = models, seats = {}, since = Game.now, on_done = on_done })
end

local function let_seats_go(q: Question)
    for _, model in q.models do
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
            Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Host.model_hash(model))
        end
    end
end

-- True once it is answered.
local function count_seats(q: Question): boolean
    local open = 0
    for _, model in q.models do
        local hash = Host.model_hash(model)
        if q.seats[model] == nil and Game.call("STREAMING::IS_MODEL_VALID", "u64->b", hash) == true then
            if Game.call("STREAMING::HAS_MODEL_LOADED", "u64->b", hash) == true then -- the game reads it from the model
                local seats = Game.call("VEHICLE::GET_VEHICLE_MODEL_NUMBER_OF_SEATS", "u64->i32", hash)
                q.seats[model] = if type(seats) == "number" and seats >= 0 and seats < 200 then seats else 0
            else
                open += 1
            end
        end
    end
    if open > 0 and Game.now - q.since < SEATS_WITHIN then
        return false
    end
    local sorted, words, place = table.clone(q.models), {}, {}
    for i, model in q.models do
        place[model] = i
        table.insert(words, model .. " " .. tostring(q.seats[model] or "not known"))
    end
    table.sort(sorted, function(a, b)
        local x, y = q.seats[a] or -1, q.seats[b] or -1
        return if x ~= y then x > y else place[a] < place[b]
    end)
    Host.log("seats: " .. table.concat(words, ", "))
    q.on_done(sorted)
    return true
end

Events.on("tick", function()
    for i = #questions, 1, -1 do
        local q = questions[i]
        if count_seats(q) then
            table.remove(questions, i)
            let_seats_go(q)
        end
    end
    for i = #orders, 1, -1 do
        if step(orders[i]) then
            release(i)
        end
    end
end)
local function drop_all()
    for i = #orders, 1, -1 do
        release(i)
    end
    for _, q in questions do
        let_seats_go(q)
    end
    table.clear(questions)
end
Events.on("ended", drop_all)
Events.on("unload", drop_all)

return Vehicles
