-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The vehicle a mode is about, such as the van of the Clean-Up Crew. It is put on a street and marked on the
-- map, and becomes yours when you get in. When the game has none of its models, the next vehicle you get into
-- will do.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Vehicles = require("@/core/vehicles")

local APPEARS_AT = 80.0 -- metres
local CLOSE = 25.0 -- metres from where it was put; whatever you get into there is the one
local LOOK_EVERY = 0.25
local STANDS_WITHIN = 8.0 -- metres from where it was put
local STAYS_IN = 215 -- the game's number for a ped nobody can pull out of a vehicle
local DOOR_ASIDE, DOOR_AHEAD = 5.5, 3.0 -- metres
local EXIT_KEY, EXIT_BUTTON, EXIT_CONTROL = "F", "Y", "INPUT_VEH_EXIT"
local HORN_KEY, HORN_CONTROL = "N", "INPUT_VEH_HORN"
local MEANT_TO = 12.0 -- seconds between the key and being out: from the wheel of a bus it is a walk to the door
local PULLED = 3.0 -- seconds after being out in which you are put back
local BESIDE = 6.0 -- metres: next to it
local ANOTHER_AFTER = 60.0 -- seconds without anyone finding it before there is a new one

local Ride = {}

Ride.vehicle = nil :: string? -- once you have been in it
Ride.standing = nil :: string? -- it waits for you, once the game has made it

local wanted = false
local any_will_do = false
local order: { most_seats: boolean, models: { string }, x: number, y: number, z: number, heading: number }? = nil
local made_at: number? = nil
local made_model: string? = nil
local went_away = false -- you have been out of sight of where it was put
local came_in: string? = nil -- the vehicle you drove up in, which is not the one
local mark: number? = nil
local next_look = 0.0
local next_old = 0.0
local marks = Host.new_map_marks()
local inside_at, left_at = -100.0, -100.0 -- when you were last at the wheel, and last used the key to get out
local kept_out: { [string]: string } = {} -- who the doors are locked for
local pulls = 0
local horn_by: string? = nil -- what told that you use the horn

-- Those of games that are over, until you have left them. Else they pile up and block the road.
local old: { { vehicle: string, since: number, told: boolean? } } = {}
local made: { [string]: boolean } = {} -- the ones the mod put there
local OLD_FOR, OLD_AWAY = 50.0, 60.0 -- seconds and metres, both
local ours: string? = nil -- you sit in one of these already when the game starts

local function is_one_of(vehicle: any, models: { string }): boolean
    local model = string.upper(tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", vehicle)))
    for _, name in models do
        if string.upper(tostring(Host.model_hash(name))) == model then
            return true
        end
    end
    return false
end

-- The game crashes when a vehicle goes that was not made by a script, or that has people in it.
local function is_empty(vehicle: string): boolean
    for seat = -1, 7 do
        if Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", vehicle, seat) == false then
            return false
        end
    end
    return true
end

local function remove(vehicle: string)
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", vehicle, true, true)
    local handle = buffer.create(16)
    buffer.writestring(handle, 0, vehicle, 16)
    Game.gone[vehicle] = true
    Game.call("VEHICLE::DELETE_VEHICLE", "buf->", handle)
    Host.log("an old one is gone")
end

-- With `now` also those close by, but never the one you are in.
local function clear_old(player: string, now: boolean)
    local mine = if Game.in_vehicle(player) then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else nil
    local x, y = Game.position(player)
    for i = #old, 1, -1 do
        local o = old[i]
        if not Game.exists(o.vehicle) then
            made[o.vehicle] = nil
            table.remove(old, i)
        elseif o.vehicle ~= mine and x ~= nil then
            local ox, oy = Game.position(o.vehicle)
            if now or (Game.now - o.since > OLD_FOR and ox ~= nil and Game.distance(x, y, 0, ox, oy, 0) > OLD_AWAY) then
                if is_empty(o.vehicle) then
                    made[o.vehicle] = nil
                    table.remove(old, i)
                    remove(o.vehicle)
                else
                    o.since = Game.now -- looked at again later
                    if not o.told then
                        o.told = true
                        Host.log("an old one stays for now, because somebody is in it")
                    end
                end
            end
        end
    end
end

local function unmark()
    if mark ~= nil then
        marks:remove_blip(mark)
        mark = nil
    end
end

local flagged: string? = nil

local function hold_on(ped: string?)
    if flagged ~= nil and flagged ~= ped and Game.exists(flagged) then
        Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", flagged, STAYS_IN, false)
        Game.call("PED::_SET_PED_CAN_BE_PULLED_OUT_OF_VEHICLE", "h,b->", flagged, true)
    end
    flagged = ped
    if ped ~= nil then
        Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, STAYS_IN, true)
        Game.call("PED::_SET_PED_CAN_BE_PULLED_OUT_OF_VEHICLE", "h,b->", ped, false)
    end
end

-- `most_seats` takes the one of these models with the most seats for passengers, instead of the first.
function Ride.open(models: { string }, x: number, y: number, z: number, heading: number, most_seats: boolean?)
    Ride.close()
    wanted, any_will_do = true, false
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) then
        hold_on(player)
    end
    if Game.exists(player) and Game.in_vehicle(player) then
        came_in = Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false)
        if Game.valid(came_in) and is_one_of(came_in, models) then
            ours, came_in = came_in, nil
        end
    end
    if Game.exists(player) then
        clear_old(player, true)
    end
    order = { most_seats = most_seats == true, models = models, x = x, y = y, z = z, heading = math.atan2(math.sin(heading), math.cos(heading)) }
    went_away = false
    mark = marks:add_coord_blip(x, y, z, { color = Host.MARK_YELLOW, scale = 1.3 })
end

function Ride.close()
    for _, vehicle in { Ride.vehicle or false, Ride.standing or false } do
        if vehicle and made[vehicle] then
            local known = false
            for _, o in old do
                known = known or o.vehicle == vehicle
            end
            if not known then
                table.insert(old, { vehicle = vehicle, since = Game.now })
            end
        end
    end
    ours = nil
    wanted = false
    hold_on(nil)
    inside_at, left_at, pulls = -100.0, -100.0, 0
    table.clear(kept_out)
    Ride.vehicle, Ride.standing, order, made_at, made_model, came_in = nil, nil, nil, nil, nil, nil
    unmark()
end

-- Where it was put, or nil when there is none to look for.
function Ride.where(): (number?, number, number)
    if order == nil then
        return nil, 0, 0
    end
    return order.x, order.y, order.z
end

-- A place on the road next to its front door, for the test runs, or nil. Not on the street's own spot: it stands there.
-- The last value is the way to face it.
function Ride.door(): (number?, number, number, number)
    if order == nil then
        return nil, 0, 0, 0
    end
    local h = order.heading
    return order.x - math.cos(h) * DOOR_ASIDE - math.sin(h) * DOOR_AHEAD, order.y - math.sin(h) * DOOR_ASIDE + math.cos(h) * DOOR_AHEAD, order.z, h - math.pi / 2
end

-- Whether there is one to get into.
function Ride.is_there(): boolean
    local vehicle = Ride.vehicle or Ride.standing
    return vehicle ~= nil and Game.exists(vehicle)
end

-- Puts you at the wheel, for the test runs. False when there is none.
function Ride.sit(player: string): boolean
    if not Ride.is_there() then
        return false
    end
    if not Game.in_vehicle(player) then
        Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", player, Ride.vehicle or Ride.standing, -1)
    end
    return true
end

-- The way from somebody to it in radians, and how far it is, or nil when there is none.
function Ride.way_to(ped: string): (number?, number)
    local x, y = Game.position(ped)
    local vx, vy = nil, 0.0
    if Ride.is_there() then
        vx, vy = Game.position((Ride.vehicle or Ride.standing) :: string)
    end
    if x == nil or vx == nil then
        return nil, 0
    end
    return math.atan2(x - vx, vy - y), Game.distance(x, y, 0, vx, vy, 0)
end

-- You are at the wheel of it, or in one of its seats.
function Ride.is_in(ped: string): boolean
    return Ride.vehicle ~= nil and Game.in_vehicle(ped) and Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false) == Ride.vehicle
end

-- You stand next to it, or are in it.
function Ride.is_beside(ped: string): boolean
    local vehicle = Ride.vehicle or Ride.standing
    if vehicle == nil or not Game.exists(vehicle) then
        return false
    end
    local x, y, z = Game.position(ped)
    local vx, vy, vz = Game.position(vehicle)
    return x ~= nil and vx ~= nil and Game.distance(x, y, z, vx, vy, vz) < BESIDE
end

-- Locks its doors for one of them, so that the game does not let them open one.
function Ride.keep_out(ped: string)
    local vehicle = Ride.vehicle or Ride.standing
    if vehicle ~= nil and kept_out[ped] ~= vehicle and Game.exists(vehicle) then
        kept_out[ped] = vehicle
        Game.call("VEHICLE::_SET_VEHICLE_DOORS_LOCKED_FOR_PED", "h,h,b->", vehicle, ped, true)
    end
end

local function presses(key: string, control: string): boolean
    return Host.key_held(key) or Game.call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, Host.hash(control)) == true
end

-- You were at the wheel until just now, or somebody has you by the arm, and you did not get out yourself.
function Ride.was_pulled_out(player: string): boolean
    if Ride.vehicle == nil or not Game.exists(Ride.vehicle) or Game.now - inside_at > PULLED or Game.now - left_at < MEANT_TO then
        return false
    end
    return not Ride.is_in(player) or Game.call("PED::IS_PED_BEING_JACKED", "h->b", player) == true
end

function Ride.put_back(player: string)
    pulls += 1
    if pulls <= 5 then
        Host.log("pulled out of it, so you are put back at the wheel")
    end
    Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", player, Ride.vehicle, -1)
end

-- Whether you use its horn. The game does not always say so, so the key is asked too.
function Ride.honks(player: string): boolean
    local by = if Game.call("PED::_IS_PED_PRESSING_HORN", "h->b", player) == true then "the game" elseif Game.call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, Host.hash(HORN_CONTROL)) == true then "the control" elseif Host.key_held(HORN_KEY) then "the key" else nil
    if by ~= nil and horn_by ~= by then
        horn_by = by
        Host.log("the horn is known from " .. by)
    end
    return by ~= nil
end

-- Metres a second.
function Ride.speed(): number
    local speed = if Ride.vehicle ~= nil then Game.call("ENTITY::GET_ENTITY_SPEED", "h->f32", Ride.vehicle) else nil
    return if type(speed) == "number" then speed else 0
end

-- It has been yours and will not go any more.
function Ride.is_wrecked(): boolean
    local vehicle = Ride.vehicle
    return vehicle ~= nil and (not Game.exists(vehicle) or Game.call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", vehicle, false, false) == false)
end

local bring: () -> ()
function bring()
    local o = order :: any
    made_at, made_model, went_away = Game.now, nil, false
    if o.most_seats then
        Vehicles.by_seats(o.models, function(models)
            if order == o then
                o.models, o.most_seats = models, false
                bring()
            end
        end)
        return
    end
    for _, model in o.models do
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
            made_model = model
            Vehicles.create(model, o.x, o.y, o.z + 0.5, o.heading, function(made)
                if not made then
                    any_will_do = true
                end
            end)
            return
        end
    end
    Host.log("this game has none of: " .. table.concat(o.models, ", "))
    any_will_do = true
end

local function look(player: string)
    local o = order :: any
    local x, y = Game.position(player)
    if x == nil then
        return
    end
    local away = Game.distance(x, y, 0, o.x, o.y, 0)
    went_away = went_away or away > APPEARS_AT
    if ours ~= nil then
        if Game.exists(ours) and Game.in_vehicle(player) then
            Ride.vehicle, ours = ours, nil
            unmark()
            Host.log("you are in one already, so that is the one")
            Events.fire("got_ride", Ride.vehicle)
            return
        end
        ours = nil
    end
    if Ride.standing == nil and made_model ~= nil then
        Ride.standing = Vehicles.find(made_model, o.x, o.y, o.z, STANDS_WITHIN)
        if Ride.standing ~= nil then
            made[Ride.standing] = true
        end
    elseif Ride.standing ~= nil and not Game.exists(Ride.standing) then
        Ride.standing = nil
    end
    -- Another one only when the first is gone, or it would be made inside it.
    if away < APPEARS_AT and (made_at == nil or (went_away and Ride.standing == nil and Game.now - made_at > ANOTHER_AFTER)) then
        bring()
    end
    if Ride.vehicle == nil and Game.in_vehicle(player) then
        local vehicle = Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false)
        if made_at == nil or away >= CLOSE then
            came_in = vehicle
        end
        if Game.valid(vehicle) and (any_will_do or (away < CLOSE and vehicle ~= came_in)) then
            Ride.vehicle = vehicle
            unmark()
            Events.fire("got_ride", vehicle)
        end
    end
end

-- A few words for the player who does not have it yet.
function Ride.todo(what: string): string
    return if any_will_do then "Take any car or van" else "Get in " .. what
end

Events.on("tick", function()
    marks:tick()
    if #old > 0 and Game.now >= next_old then
        next_old = Game.now + 2
        local you = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(you) then
            clear_old(you, false)
        end
    end
    if wanted and Ride.vehicle ~= nil then
        local driver = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(driver) and Ride.is_in(driver) then
            inside_at = Game.now
            if presses(EXIT_KEY, EXIT_CONTROL) or Host.button_held(EXIT_BUTTON) then
                left_at = Game.now
            end
        end
        return
    end
    if not wanted or Ride.vehicle ~= nil or Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) then
        look(player)
    end
end)
Events.on("ended", Ride.close)
Events.on("unload", function()
    Ride.close()
    marks:cleanup()
end)

return Ride
