-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The medium ending: fly a crop duster low over the outbreak and spray every circle before the tank is empty.

local Companion = require("@/core/joined")("companion")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/ui/look")
local Notices = require("@/ui/notices")
local Places = require("@/escort/places")
local Puffs = require("@/ui/puffs")
local Settings = require("@/core/settings")
local Spots = require("@/core/joined")("spots")
local Vehicles = require("@/core/joined")("vehicles")

local PLANE = "duster"
local APPEARS_AT = 120.0 -- metres
local ANOTHER_AFTER = 40.0 -- seconds without one before there is a new one
local STANDS_WITHIN = 15.0 -- metres from where it was put
local ON_THE_GROUND = 8.0 -- metres
local START_HEIGHT = 170.0 -- metres above the airfield; higher than what stands around it
local START_SPEED = 45.0 -- metres a second
local START_FOR = 1.5 -- seconds it is held on course, until the engine has it
local FARTHEST = 9000.0
local FIELDS = 5
local FIELD = 220.0 -- metres around the middle of each
local SPREAD = 650.0 -- metres from the lab to the outer ones
local LOW = 130.0 -- metres above the ground at which the spray still works
local SPRAY_FROM = 1300.0 -- metres from the lab
local SPRAY_FOR = 2.5 -- seconds over a field
local WARN_EVERY = 8.0
local FLIES_AT = 12.0 -- metres a second; slower than that it is stuck somewhere
local MOST_LOST = 2 -- planes

local cfg = Settings.values
local marks = Host.new_map_marks()

local CropDuster = {
    name = "Spray it from a crop duster",
    level = "Medium",
    bonus = 2500,
    open_field = true, -- no street goes there
    help = "Get to the airfield, then fly low over every circle before the tank is empty. If that fails, there is enough left for the roof.",
}

local lab: any = nil
local airfield: any = nil
local plane_mark: number? = nil
local fields: { any } = {}
local tank = 0.0 -- seconds of spray left
local at = 0.0
local flying = false
local next_plane = 0.0
local waiting = false
local refused = 0
local warn_at = 0.0
local plane_made = false -- one is or was there
local went_away = false -- and you have been out of sight of it since
local start_until = 0.0
local lost: string? = nil -- the last one that was wrecked
local planes_lost = 0

Settings.switch({ tab = "Escort", key = "escort_flying_start", label = "Plane: start in the air", help = "Few airfields have a clear runway. Off lets you take off by yourself.", default = true })

local function mark_plane(shown: boolean)
    if shown and plane_mark == nil then
        plane_mark = marks:add_coord_blip(airfield.x, airfield.y, airfield.z, { color = Host.MARK_YELLOW, scale = 1.3 })
    elseif not shown and plane_mark ~= nil then
        marks:remove_blip(plane_mark)
        plane_mark = nil
    end
end

function CropDuster.start(from: any, player: string): boolean
    lab = from
    local place = Spots.closest(Places.airfields, lab.x, lab.y, 0, FARTHEST)
    if place == nil then
        return false
    end
    airfield = { x = place[1], y = place[2], z = place[3] }
    plane_made, went_away, start_until = false, false, 0.0
    tank = cfg.escort_tank
    lost, planes_lost = nil, 0
    at = Game.now
    flying, waiting, refused, next_plane = false, false, 0, Game.now
    table.clear(fields)
    for i = 1, FIELDS do
        local turn = i / (FIELDS - 1) * math.pi * 2
        local away = if i == FIELDS then 0 else SPREAD
        local field: any = { x = lab.x + math.cos(turn) * away, y = lab.y + math.sin(turn) * away, over = 0.0 }
        field.mark = marks:add_radius_blip(field.x, field.y, lab.z, FIELD)
        table.insert(fields, field)
    end
    mark_plane(true)
    Companion.follow()
    Notices.say("A biplane is on your map. Walk up to it and get in, and it takes off by itself")
    return true
end

local function to_the_lab(): (number, number)
    local dx, dy = lab.x - airfield.x, lab.y - airfield.y
    local far = math.max(1, math.sqrt(dx * dx + dy * dy))
    return dx / far, dy / far
end

-- Up it goes, on its way to the lab.
local function launch(vehicle: string)
    start_until = Game.now + START_FOR
    Game.call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", vehicle, true, true, false)
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", vehicle, airfield.x, airfield.y, airfield.z + START_HEIGHT, false, false, false, 0.0)
    Host.log("the crop duster starts in the air")
end

local function hold_course(vehicle: string)
    local dx, dy = to_the_lab()
    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", vehicle, math.atan2(-dx, dy))
    Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", vehicle, dx * START_SPEED, dy * START_SPEED, 2.0)
end

local function bring_plane()
    waiting = true
    plane_made, went_away = true, false
    next_plane = Game.now + ANOTHER_AFTER
    Vehicles.create(PLANE, airfield.x, airfield.y, airfield.z + 1, math.atan2(-(lab.x - airfield.x), lab.y - airfield.y), function(made)
        waiting = false
        if not made then
            refused += 1
        end
    end)
end

local function spray(vehicle: string, step: number, x: number, y: number)
    local height = Game.call("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", "h,b->f32", vehicle, false)
    local speed = Game.call("ENTITY::GET_ENTITY_SPEED", "h->f32", vehicle)
    if type(speed) == "number" and speed < FLIES_AT then
        return
    end
    if type(height) ~= "number" or height < 3 or Game.distance(x, y, 0, lab.x, lab.y, 0) > SPRAY_FROM then
        return
    end
    if height > LOW then
        if Game.now >= warn_at then
            warn_at = Game.now + WARN_EVERY
            Notices.say("Too high. Fly lower to spray")
        end
        return
    end
    tank -= step
    local _, _, z = Game.position(vehicle)
    Puffs.add({ x = x, y = y, z = z - 1, vz = -2, life = 2.5, size = 2.5, thick = 0.8, color = Look.FRESH })
    for i = #fields, 1, -1 do
        local field = fields[i]
        if Game.distance(x, y, 0, field.x, field.y, 0) <= FIELD then
            field.over += step
            if field.over >= SPRAY_FOR then
                marks:remove_blip(field.mark)
                table.remove(fields, i)
                Events.fire("gain", string.format("%d of %d sprayed", FIELDS - #fields, FIELDS))
            end
        end
    end
end

function CropDuster.tick(player: string): string?
    local step = Game.now - at
    at = Game.now
    local x, y = Game.position(player)
    if x == nil then
        return nil
    end
    local vehicle = Vehicles.aircraft(player)
    if vehicle ~= nil and vehicle ~= lost and Game.call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", vehicle, false, false) == false then
        lost = vehicle
        planes_lost += 1
        Host.log("the crop duster is wrecked")
        if planes_lost < MOST_LOST then
            Notices.say("The plane is done for. There will be another one at the airfield")
        end
    end
    if vehicle == lost then
        vehicle = nil
    end
    if (vehicle ~= nil) ~= flying then
        flying = vehicle ~= nil
        mark_plane(not flying)
        next_plane = Game.now + ANOTHER_AFTER
        if flying then
            Companion.say("release")
            Companion.stay(airfield.x + 4, airfield.y, airfield.z, true) -- there is one seat
            plane_made = false -- that place is free again
            local up = Game.call("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", "h,b->f32", vehicle, false)
            if cfg.escort_flying_start and type(up) == "number" and up < ON_THE_GROUND then
                launch(vehicle :: string)
            end
            Notices.say("Fly low over every circle. You spray whenever you are low enough")
        end
    end
    local away = Game.distance(x, y, 0, airfield.x, airfield.y, 0)
    went_away = went_away or away > APPEARS_AT
    if vehicle ~= nil then
        spray(vehicle, step, x, y)
    elseif not waiting and Game.now >= next_plane and away < APPEARS_AT and (not plane_made or went_away or refused > 0) then
        -- Never a second one inside the first.
        if Vehicles.find(PLANE, airfield.x, airfield.y, airfield.z, STANDS_WITHIN) == nil then
            bring_plane()
        else
            plane_made, went_away = true, false
        end
    end
    if #fields == 0 then
        return "done"
    elseif tank <= 0 then
        Notices.say("The tank is empty. There is just enough left for the roof of the lab")
        return "failed"
    elseif planes_lost >= MOST_LOST then
        Notices.say("That was the last plane. It has to be the roof of the lab")
        return "failed"
    elseif refused >= 2 then
        Notices.say("The plane will not start. It has to be the roof of the lab")
        return "failed"
    end
    return nil
end

-- Where you have to go for it.
function CropDuster.where(): any
    return airfield
end

function CropDuster.stop()
    mark_plane(false)
    for _, field in fields do
        marks:remove_blip(field.mark)
    end
    table.clear(fields)
    flying = false
end

function CropDuster.todo(): string
    return if flying then "Spray the circles" else "Get to the plane"
end

function CropDuster.stat(): { any }
    return if flying then { "Tank", string.format("%d%%, %d to go", math.max(0, math.ceil(tank / cfg.escort_tank * 100)), #fields) } else { "Circles", #fields }
end

Events.on("tick", function()
    marks:tick()
    if flying and Game.now < start_until then
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        local vehicle = if Game.exists(player) then Vehicles.aircraft(player) else nil
        if vehicle ~= nil then
            hold_course(vehicle)
        end
    end
end)
Events.on("unload", function()
    marks:cleanup()
end)

return CropDuster
