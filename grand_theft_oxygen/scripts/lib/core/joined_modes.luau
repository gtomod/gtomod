-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What only one mode needs in one file, because VISE takes 256 files at most.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["escort/crop_duster"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The medium ending: fly a crop duster low over the outbreak and spray every circle before the tank is empty.

local Companion = require("@/core/joined")("core/companion")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Places = require("@/core/joined_modes")("escort/places")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Settings = require("@/core/joined_base")("core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Vehicles = require("@/core/joined_rare")("core/vehicles")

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
end

parts["escort/endings"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The ways to get the cure into the air, easiest first. Each one is a file in this folder.
--
-- To add one, put its file here and give it a line. The file returns a table:
--
--   name, help  for the list you pick from
--   level       "Easy" and so on
--   bonus       points for pulling it off
--   start       (lab, player): when it is picked; `lab` has x, y and z. Return false when it cannot be done here
--   tick        (player), four times a second; return "done", or "failed" to fall back on the first one
--   died        (zombie, cause) (optional)
--   stop        however it ended (optional)
--   todo        () a few words for the scorecard
--   stat        () a line for it: { "Tank", "40%" }

return {
    require("@/core/joined_modes")("escort/rooftop"),
    require("@/core/joined_modes")("escort/crop_duster"),
    require("@/core/joined_modes")("escort/factory"),
}
end

parts["escort/factory"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The hard ending: clear the Vice Breeze factory, then hold it while the cure goes into every can on the line.
-- The whole hive comes to stop you.

local Companion = require("@/core/joined")("core/companion")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Hold = require("@/core/joined")("core/hold")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Objects = require("@/core/joined_2")("core/objects")
local Places = require("@/core/joined_modes")("escort/places")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Settings = require("@/core/joined_base")("core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local TANK = "prop_am_tank_gas_cage_01a"
local LEAST, MOST = 400.0, 9000.0 -- metres from the lab
local STARTS_AT = 60.0
local ONE_BY_ONE = 1.5 -- seconds between two of them
local WORKS_WITHIN = 18.0
local EVOLVES_EVERY = 6 -- one in so many has evolved
local BIG_ONE_AT = 0.5 -- part of the way through
local BIG_ONE_HEALTH = 6

local cfg = Settings.values
local marks = Host.new_map_marks()

local Factory = {
    name = "Fill the Vice Breeze cans",
    level = "Hard",
    bonus = 4000,
    help = "Fight your way into the factory and hold off the whole hive while the cure goes into the cans. The biggest bonus.",
}

local place: any = nil
local mark: number? = nil
local hold: Hold.Hold? = nil
local tank: Objects.Object? = nil
local inside = false -- you have got there
local left = 0 -- still to kill before it is yours
local sent = 0
local big_one = false

function Factory.start(lab: any, _: string): boolean
    local closest = Spots.closest(Places.factories, lab.x, lab.y, LEAST, MOST)
    if closest == nil then
        return false
    end
    local x, y, z = Spots.street(closest[1], closest[2], closest[3], 100)
    place = if x ~= nil then { x = x, y = y, z = z } else { x = closest[1], y = closest[2], z = closest[3] }
    mark = marks:add_coord_blip(place.x, place.y, place.z, { color = Host.MARK_YELLOW, scale = 1.3 })
    hold, inside, big_one = nil, false, false
    left, sent = cfg.escort_guards, 0
    Wave.reset()
    Companion.follow()
    Notices.say("The Vice Breeze factory is on your map. They know you are coming")
    return true
end

local function came_in(z: Zombies.Zombie)
    sent += 1
    if sent % EVOLVES_EVERY == 0 then
        Zombies.evolve(z)
    end
end

function Factory.tick(player: string): string?
    local x, y, z = Game.position(player)
    if x == nil then
        return nil
    end
    local away = Game.distance(x, y, 0, place.x, place.y, 0)
    if hold == nil then
        if away > STARTS_AT then
            return nil
        elseif not inside then
            inside = true
            Notices.say(string.format("Clear the factory. %d of them to go", left))
        end
        if left > 0 then
            Wave.tick(player, math.min(left, 8, cfg.max_zombies), ONE_BY_ONE, came_in)
        elseif away <= WORKS_WITHIN and Companion.is_near(x, y, z, WORKS_WITHIN) then
            hold = Hold.new(place.x, place.y, place.z, WORKS_WITHIN, cfg.escort_fill)
            tank = Objects.create(TANK, place.x, place.y, place.z)
            Companion.stay(place.x + 1.5, place.y, place.z)
            Companion.say("release")
            Notices.say("The cans are filling up. Do not let them through")
        end
        return nil
    end
    if tank ~= nil then
        Objects.settle(tank)
    end
    Puffs.add({ x = place.x, y = place.y, z = place.z + 1, vz = 1.5, life = 1.5, size = 1.2, thick = 0.7, color = Look.FRESH })
    if Hold.tick(hold, player) then
        return "done"
    end
    Wave.tick(player, math.min(math.floor(7 + 6 * Hold.part(hold)), cfg.max_zombies), 2.0, function(zombie)
        if Hold.part(hold :: Hold.Hold) >= BIG_ONE_AT and not big_one then
            big_one = true
            Zombies.crown(zombie, BIG_ONE_HEALTH)
            Zombies.evolve(zombie)
            Notices.say("The hive has sent its biggest one")
        else
            came_in(zombie)
        end
    end)
    return nil
end

function Factory.died(_: Zombies.Zombie, cause: string)
    if inside and hold == nil and left > 0 and cause ~= "lost" then
        left -= 1
        if left == 0 then
            Notices.say("The factory is yours. Bring your scientist to the line")
        end
    end
end

-- Where you have to go for it.
function Factory.where(): any
    return place
end

function Factory.stop()
    if mark ~= nil then
        marks:remove_blip(mark)
        mark = nil
    end
    if tank ~= nil then
        Objects.remove(tank)
        tank = nil
    end
    hold = nil
    inside = false
end

function Factory.todo(): string
    if hold ~= nil then
        return "Hold the factory"
    end
    return if not inside then "Go to the factory" elseif left > 0 then "Clear the factory" else "Go to the line"
end

function Factory.stat(): { any }
    return if hold ~= nil then { "Cans filled", Hold.words(hold) } else { "Left to kill", left }
end

Events.on("tick", function()
    marks:tick()
end)
Events.on("unload", function()
    marks:cleanup()
end)

return Factory
end

parts["escort/ingredients"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The three things the cure is made of. Each one is a different kind of trouble.
--
-- To change one, or to add one that can take another's place, each needs:
--
--   name    what it is called
--   todo    a few words for the scorecard while you are close to it
--   model   one of the game's objects
--   place   (x, y, z): where it goes this time, some way from there; returns x, y, z or nil (optional)
--   tick    (c, player, distance), four times a second while you do not have it yet
--   died    (c, zombie, cause) (optional)
--   stop    (c): take away whatever else it put in the world (optional)
--
-- `c` has the place (x, y, z) and is yours to keep things in. `c.offer()` puts the thing there to be picked up.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Places = require("@/core/joined_modes")("escort/places")
local Pickups = require("@/core/joined_2")("core/pickups")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")

local NEARBY = 80.0 -- metres at which the trouble starts
local TRY_EVERY = 5.0

local STALE_ZOMBIES = 4
local STALE_REACH = 14.0
local OUT_OF_REACH = 45.0 -- seconds next to a shop you cannot get into before it is brought outside
local SHOP_WITHIN = 2500.0

local GUARD = "Gator Gus" -- a name from kinds.luau; any evolved zombie does when there is none
local GUARD_HEALTH = 4

local MELTS_IN = 40.0 -- seconds from when you get near
local MELTS_FROM = 70.0 -- metres
local NEXT_BLOCK = 120.0 -- metres to the next one

-- In a shop, where the air is stale: zombies last longer in there.
local stale = {
    name = "Unopened can of Vice Breeze",
    todo = "Search the shop",
    model = "prop_am_beer_logger_can_01a",
    place = function(x: number, y: number): (number?, number, number)
        local shop = Spots.closest(Places.shops, x, y, 150, SHOP_WITHIN)
        if shop == nil then
            return nil, 0, 0
        end
        return shop[1], shop[2], shop[3]
    end,
    tick = function(c: any, _: string, distance: number)
        if distance > NEARBY then
            return
        end
        c.offer()
        c.sent = c.sent or 0
        if c.sent < STALE_ZOMBIES and Game.now >= (c.next_at or 0) then
            c.next_at = Game.now + 1.5
            c.sent += 1
            local turn = c.sent / STALE_ZOMBIES * math.pi * 2
            Zombies.spawn(c.x + math.cos(turn) * 4, c.y + math.sin(turn) * 4, c.z, function() end)
        end
        Puffs.add({ x = c.x + (math.random() - 0.5) * 8, y = c.y + (math.random() - 0.5) * 8, z = c.z, size = 1.4, thick = 0.5, color = Look.BREATH_DEEP })
        if distance > STALE_REACH * 2 then
            return
        end
        c.near_since = c.near_since or Game.now
        if Game.now - c.near_since > OUT_OF_REACH and not c.outside then
            c.outside = true
            local x, y, z = Spots.street(c.x, c.y, c.z, 80)
            if x ~= nil then
                c.move(x, y, z)
                Notices.say("The can has rolled out of the door. It is on the street")
            end
        end
    end,
}

-- An evolved zombie has it, and wants to keep it.
local guarded = {
    name = "Fresh swamp mint",
    todo = "Beat the mint thief",
    model = "prop_am_crate_plastic_01a",
    tick = function(c: any, _: string, distance: number)
        if c.beaten then
            c.offer()
            return
        end
        if c.guard ~= nil and table.find(Zombies.list, c.guard) == nil then
            c.guard = nil -- left behind; another one turns up
        end
        if c.guard == nil and distance < NEARBY and not c.coming and Game.now >= (c.try_at or 0) then
            c.coming, c.try_at = true, Game.now + TRY_EVERY
            Zombies.spawn(c.x, c.y, c.z, function(z)
                c.coming = false
                if z == nil or c.over then
                    return
                end
                c.guard = z
                Zombies.crown(z, GUARD_HEALTH)
                Zombies.evolve(z, Kinds.called(GUARD))
            end)
        end
    end,
    died = function(c: any, z: any, cause: string)
        if z ~= c.guard then
            return
        end
        c.guard = nil
        if cause ~= "lost" then
            c.beaten = true
            local x, y, height = Game.position(z.ped)
            if x ~= nil then
                c.move(x, y, height - 1)
            end
            Notices.say("The mint is yours. Pick it up")
        end
    end,
}

-- It melts once you are close. Too slow, and there is another block further on.
local melting = {
    name = "Block of dry ice",
    todo = "Save the dry ice",
    model = "prop_am_crate_plastic_02a",
    tick = function(c: any, _: string, distance: number)
        if c.melts_at == nil then
            if distance < MELTS_FROM then
                c.melts_at = Game.now + MELTS_IN
                c.offer()
                Notices.warn(string.format("The dry ice is melting. You have %d seconds", MELTS_IN))
            end
            return
        end
        Puffs.add({ x = c.x, y = c.y, z = c.z + 0.2, vz = 0.9, size = 1.0, thick = 0.8, color = Look.CREAM })
        if Game.now >= c.melts_at then
            c.melts_at = nil
            local x, y, z = Spots.street_away(c.x, c.y, c.z, NEXT_BLOCK)
            if x == nil then
                x, y, z = c.x, c.y, c.z
            end
            c.move(x, y, z)
            Notices.say("Too late, it has melted. There is another block further on")
        end
    end,
    words = function(c: any): string?
        return if c.melts_at ~= nil then string.format("%d s", math.max(0, math.ceil(c.melts_at - Game.now))) else nil
    end,
}

local Ingredients = {}

Ingredients.kinds = { stale, guarded, melting } :: { any }

local marks = Host.new_map_marks()

-- Puts one on the map, about `away` metres from here. `can_take` says whether you may have it yet, and
-- `on_take` runs once you do. Nil when there is no place for it.
function Ingredients.lay(kind: any, x: number, y: number, z: number, away: number, can_take: () -> boolean, on_take: (any) -> ()): any?
    local px, py, pz = nil, 0.0, 0.0
    if kind.place ~= nil then
        px, py, pz = kind.place(x, y, z)
    end
    if px == nil then
        px, py, pz = Spots.street_away(x, y, z, away)
    end
    if px == nil then
        return nil
    end
    local c: any = { kind = kind, x = px, y = py, z = pz, taken = false }
    local function show()
        c.mark = marks:add_coord_blip(c.x, c.y, c.z, { color = Host.MARK_YELLOW, scale = 1.2 })
    end
    local function hide()
        if c.mark ~= nil then
            marks:remove_blip(c.mark)
            c.mark = nil
        end
        if c.pickup ~= nil then
            Pickups.remove(c.pickup)
            c.pickup = nil
        end
    end
    function c.offer()
        if c.pickup ~= nil or c.taken then
            return
        end
        c.pickup = Pickups.add({
            x = c.x,
            y = c.y,
            z = c.z,
            model = kind.model,
            color = Look.FRESH,
            on_take = function(): boolean
                if not can_take() then
                    return false
                end
                c.taken = true
                hide()
                on_take(c)
                return true
            end,
        })
    end
    function c.move(nx: number, ny: number, nz: number)
        hide()
        c.x, c.y, c.z = nx, ny, nz
        show()
    end
    function c.stop()
        c.over = true
        hide()
        if kind.stop ~= nil then
            kind.stop(c)
        end
    end
    show()
    return c
end

function Ingredients.tick()
    marks:tick()
end

function Ingredients.unload()
    marks:cleanup()
end

return Ingredients
end

parts["escort/places"] = function()
-- Places in Leonida for the escort mode, as { x, y, z }. The mode takes the one that suits, and a street nearby.
--
-- They come from the map points in VISE (MIT License, Copyright (c) 2026 letilav0), which got them from
-- shyncf-source/gta6-runtime-hashes.

return {
    -- Shops you can walk into, for the ingredient in stale air.
    shops = {
        { -419.9, 1620.9, 4.7 }, { -1798.2, 2701.9, 19.4 }, { -896.9, 105.8, 12.8 }, { -2000.4, -5352.8, 8.9 },
        { -1426.3, 6359.4, 98.9 }, { 1801.1, 310.7, 4.6 }, { -305.4, 4236.7, 6.2 }, { 936.6, 2906.2, 6.6 },
        { -4486.6, 223.7, 11.4 }, { -2223.0, -3187.8, 10.9 }, { -6361.9, 3532.1, 7.7 }, { -3371.4, 2815.5, 12.8 },
        { -4038.9, 7182.9, 65.6 }, { -1283.0, 803.1, 6.5 }, { -1300.2, -403.2, 4.1 }, { -5281.9, 3577.0, 64.9 },
        { -1987.6, -2160.9, 5.8 }, { 1776.4, 1394.0, 4.1 }, { -752.7, 1783.2, 5.3 }, { -819.8, -973.2, 2.5 },
        { -3224.3, 4261.9, 29.9 }, { -797.6, 2942.1, 7.6 }, { -676.8, 1231.5, 2.9 }, { -4931.3, -3426.8, 1.2 },
    },
    labs = {
        { -2679.7, 540.3, 3.7 }, { -1980.5, 838.8, 3.7 }, { -1849.3, 518.6, 3.5 }, { -1684.6, -30.3, 3.8 },
        { -1518.9, -704.9, 4.2 }, { -1454.3, -1306.4, 7.0 }, { -1432.0, 803.1, 7.4 }, { -1248.2, 991.1, 6.3 },
        { -1178.5, 1343.9, 5.5 }, { -1104.6, -971.0, 6.0 }, { -1087.5, 796.2, 5.5 }, { -1060.7, 1138.7, 6.0 },
        { -1034.3, 95.5, 2.7 }, { -909.7, 912.7, 5.1 }, { -763.8, 1246.8, 6.7 }, { -733.8, 946.3, 3.4 },
        { -688.9, 1558.0, 4.3 }, { -648.7, 1112.6, 6.6 }, { -606.1, 1053.7, 3.8 }, { -421.5, 2110.5, 3.5 },
        { 1804.2, 601.2, 4.5 }, { -1200.6, 3728.3, 35.4 },
    },
    -- The big airport is left out: the police do not like visitors on its runways.
    airfields = {
        { -2707.4, -56.4, 4.1 }, { -5918.5, -2384.3, 2.7 }, { -2749.3, -4258.4, 2.2 }, { -7241.5, 3421.1, 7.5 },
    },
    factories = {
        { 533.0, -1406.3, 5.7 }, { -2595.9, 1396.5, 8.7 }, { -2994.9, 3407.5, 15.9 }, { -3149.6, 2675.3, 10.1 },
        { -3524.7, -2004.6, 5.3 }, { -2484.6, -3407.4, 9.3 }, { -1642.1, -1645.8, 7.4 }, { -1542.8, -1072.3, 3.9 },
        { -1303.1, 1251.1, 4.9 }, { -447.5, 1814.6, 3.8 }, { 1282.1, -574.1, 5.4 }, { 1653.7, 443.7, 3.1 },
        { -6499.6, 3560.6, 4.3 }, { -7501.5, 5389.5, 6.3 }, { -5449.1, 3593.9, 68.1 }, { -4049.7, 6901.4, 98.9 },
        { -5379.0, -3148.0, 3.2 }, { -1622.4, 441.4, 4.5 },
    },
}
end

parts["escort/rooftop"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The easy ending: open the tank on the roof of the lab and hold out until the wind has spread it. Where there
-- is no roof to stand on, it is done on the street in front.

local Companion = require("@/core/joined")("core/companion")
local Game = require("@/core/joined_base")("core/game")
local Hold = require("@/core/joined")("core/hold")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Objects = require("@/core/joined_2")("core/objects")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Settings = require("@/core/joined_base")("core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Wave = require("@/core/joined_2")("core/wave")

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
end

parts["hunt/clues"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The kinds of clue in the scavenger hunt. Each hunt picks some of these and puts them in a new order.
--
-- To add one, give it a line in the list at the end:
--
--   todo    a few words for the scorecard and the message when it is next
--   tells   what you learn, one of these at random; %s is a direction such as "north"
--   area    metres: the map shows a circle of this size instead of the exact place (optional)
--   start   (c): when it becomes the next one (optional)
--   tick    (c, player, distance), four times a second; return true once you have it
--   stop    (c): take away whatever it put in the world (optional)
--
-- `c` has the place (x, y, z) and is yours to keep things in.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Zombies = require("@/core/zombies")

local FOUND_AT = 6.0 -- metres
local APPEARS_AT = 80.0 -- metres at which people and zombies are put there
local SEEN_FROM = 80.0
local TALK_AT = 3.0
local TALKS_FOR = 3.0 -- seconds next to a witness that do instead of the button
local TRY_EVERY = 5.0
local FEEL_EVERY = 4.0 -- seconds between "warmer" and "colder"
local CARRIER_HEALTH = 2

local WITNESSES = { "a_f_x_aa_tourist_casual_xxl_low_00", "a_m_x_aa_golfer_sport_mixed_mid_00", "a_m_x_aa_tourist_casual_xxl_low_00" }

local spawner = Host.new_spawner()
local marks = Host.new_map_marks()

local function cloud(c: any)
    Puffs.add({ x = c.x, y = c.y, z = c.z + 0.3, vz = 1.6, life = 2.0, size = 1.0, thick = 0.9, color = if math.random() < 0.5 then Look.BREATH_DEEP else Look.FRESH })
end

-- A marked spot with a cloud over it. Walk up to it.
local trail = {
    todo = "Follow the trail",
    tells = {
        "A trail of Vice Breeze cans. It leads %s",
        "Purple stains on the road, heading %s",
        "A torn hospital wristband. The rest of it went %s",
    },
    tick = function(c, _, distance): boolean
        if distance < SEEN_FROM then
            cloud(c)
        end
        return distance <= FOUND_AT
    end,
}

-- Only the area is known. You are told whether you are getting closer.
local buried = {
    todo = "Search the area",
    area = 60,
    tells = {
        "A phone, still recording. The coughing fades away %s",
        "A delivery note for one can of Vice Breeze. The address is %s",
        "A shoe with teeth marks. The other prints go %s",
    },
    tick = function(c, _, distance): boolean
        if distance <= 12 then
            cloud(c)
        elseif distance <= 90 and Game.now >= (c.feel_at or 0) then
            c.feel_at = Game.now + FEEL_EVERY
            local before = c.felt
            c.felt = distance
            if before ~= nil and math.abs(before - distance) > 2 then
                Notices.say(if distance < before then "Warmer" else "Colder")
            end
        end
        return distance <= FOUND_AT
    end,
}

-- Somebody who saw it all and will only tell you in person.
local witness = {
    todo = "Find the witness",
    tells = {
        "\"It bit my sandwich. Then it ran %s\"",
        "\"It asked me for a glass of water and went %s\"",
        "\"I sold it that can. Please don't tell. It went %s\"",
    },
    tick = function(c, player, distance): boolean
        if c.ped ~= nil and (not Game.exists(c.ped) or Game.dead(c.ped)) then
            c.ped = nil
        end
        if c.ped == nil then
            if c.prompt ~= nil then
                Host.remove_prompt(c.prompt)
                c.prompt = nil
            end
            if distance < APPEARS_AT and not c.coming and Game.now >= (c.try_at or 0) then
                c.coming, c.try_at = true, Game.now + TRY_EVERY
                spawner:spawn_async({ model = WITNESSES[math.random(#WITNESSES)], x = c.x, y = c.y, z = c.z, behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
                    c.coming = false
                    if ped == nil then
                        Host.problem("the witness could not appear: " .. tostring(problem))
                        return
                    end
                    spawner:untrack(ped)
                    if c.over then
                        Game.delete_ped(ped)
                        return
                    end
                    c.ped = ped
                    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true) -- zombies leave them alone
                    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
                    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
                    Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
                    c.prompt = Host.new_prompt(ped, "WHAT HAPPENED?")
                end)
            end
            return false
        end
        if c.prompt ~= nil and Host.prompt_pressed(c.prompt) then
            return true
        end
        local x, y, z = Game.position(player)
        local wx, wy, wz = Game.position(c.ped)
        if x == nil or wx == nil or Game.distance(x, y, z, wx, wy, wz) > TALK_AT then
            c.near_since = nil
            return false
        end
        c.near_since = c.near_since or Game.now
        return Game.now - c.near_since >= TALKS_FOR
    end,
    stop = function(c)
        c.over = true
        if c.prompt ~= nil then
            Host.remove_prompt(c.prompt)
            c.prompt = nil
        end
        if c.ped ~= nil and Game.exists(c.ped) then
            Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", c.ped, false)
            Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", c.ped, false)
            Game.call("TASK::CLEAR_PED_TASKS", "h,b->", c.ped, false)
            Game.release(c.ped)
        end
        c.ped = nil
    end,
}

local function mark_carrier(c: any, ped: string?)
    if c.mark ~= nil then
        marks:remove_blip(c.mark)
        c.mark = nil
    end
    c.marked = ped
    if ped ~= nil then
        c.mark = marks:add_entity_blip(ped, { color = Host.MARK_YELLOW, scale = 1.1 })
    end
end

-- A tough zombie has swallowed the clue.
local carrier = {
    todo = "Kill the clue eater",
    tells = {
        "It had swallowed a map. The cross on it is %s",
        "It had a hospital badge in its pocket. The way back is %s",
        "It had eaten a postcard from a place %s of here",
    },
    tick = function(c, _, distance): boolean
        if c.killed then
            return true
        end
        if c.zombie ~= nil and table.find(Zombies.list, c.zombie) == nil then
            c.zombie = nil -- left behind; another one turns up
        elseif c.zombie ~= nil and c.zombie.ped ~= c.marked then
            mark_carrier(c, c.zombie.ped) -- it has evolved into another body
        end
        if c.zombie == nil and distance < APPEARS_AT and not c.coming and Game.now >= (c.try_at or 0) then
            c.coming, c.try_at = true, Game.now + TRY_EVERY
            Zombies.spawn(c.x, c.y, c.z, function(z)
                c.coming = false
                if z == nil or c.over then
                    return
                end
                c.zombie = z
                Zombies.crown(z, CARRIER_HEALTH)
                mark_carrier(c, z.ped)
            end)
        end
        return false
    end,
    died = function(c, z, cause)
        if z == c.zombie then
            c.killed = cause ~= "lost"
            mark_carrier(c, nil)
        end
    end,
    stop = function(c)
        c.over = true
        mark_carrier(c, nil)
    end,
}

local Clues = {}

Clues.kinds = { trail, buried, witness, carrier } :: { any }

-- So many kinds in a new order, never the same one twice in a row. The first is always an easy one.
function Clues.pick(count: number): { any }
    local picked = { trail :: any }
    local left: { any } = {}
    while #picked < count do
        if #left == 0 then
            left = table.clone(Clues.kinds)
        end
        local kind = table.remove(left, math.random(#left))
        if kind ~= picked[#picked] then
            table.insert(picked, kind)
        elseif #left > 0 then
            table.insert(left, kind)
        end
    end
    return picked
end

function Clues.tick(step: number)
    spawner:tick(step)
    marks:tick()
end

function Clues.clear()
    spawner:cleanup("delete")
end

function Clues.unload()
    Clues.clear()
    marks:cleanup()
end

return Clues
end

parts["roam/city"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A city that empties: the more land the zombies hold, the fewer people drive and walk about, and the more cars stand
-- where somebody left them. The game takes how much traffic there is anew in every frame, so nothing has to be undone.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Vehicles = require("@/core/joined_rare")("core/vehicles")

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

type Car = { model: string, x: number, y: number, z: number, since: number, made: boolean, vehicle: string?, tries: number, both: boolean, known: any? }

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
    for _, car in (Game.cars or {}) :: any do -- and those of earlier
        if Game.distance(sx, sy, 0, car.x, car.y, 0) < APART then
            return
        end
    end
    next_model = next_model % #MODELS + 1
    local car: Car = { model = MODELS[next_model], x = sx, y = sy, z = sz, since = Game.now, made = false, vehicle = nil, tries = 0, both = math.random() < 0.4 }
    table.insert(cars, car)
    local turned = if math.random() < 0.7 then (math.random() - 0.5) * 0.6 else (math.random() - 0.5) * 2.6
    Vehicles.create(car.model, sx, sy, sz + 0.5, heading + turned, function(taken, order)
        car.made, car.since = taken, Game.now
        car.known = if order ~= nil then order.car else nil
        if order ~= nil and order.blocked then
            car.made = false
        end
        if not taken then
            local at = table.find(cars, car)
            if at ~= nil then
                table.remove(cars, at)
            end
            if not no_cars and not (order ~= nil and order.blocked) then
                no_cars = true
                Host.log("city: the game did not make a " .. car.model)
            end
        end
    end, { within = 0, clear = false, must = false })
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
            local vehicle = Vehicles.find(car.model, car.x, car.y, car.z, STANDS_WITHIN) or (car.known and car.known.vehicle)
            if vehicle ~= nil then
                leave(car, vehicle)
            elseif Game.now - car.since > FOUND_WITHIN and (car.known == nil or car.known.waits) then
                table.remove(cars, i) -- addons/reserved.luau goes on looking for it, and counts it until then
            end
        end
    end
    local there = #cars + (if Game.cars_waiting ~= nil then Game.cars_waiting(x, y, GONE_AT) else 0)
    if there < math.floor(cfg.roam_cars * math.min(1, level * 1.4) + 0.5) and Game.room("extra") then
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
end

parts["roam/haven"] = function()
return require("@/core/joined_rare")("roam/haven")
end

parts["modes/swarm"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Swarm: a crowd of zombies rushes you at once, and they keep coming, more, faster and tougher by the minute. Nobody
-- ever wins the fight itself; it is about how long you last. 3, 5 and 10 minutes are the marks to reach.

local Cue = require("@/core/joined_base")("ui/cue")
local Drops = require("@/core/joined")("core/drops")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Gear = require("@/core/joined")("core/gear")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/joined_base")("core/rules")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local READY = 6.0 -- seconds before the rush
local RUSH_EVERY = 0.5 -- seconds between two of the first ones; finding a place for one is a lot of work
local RUSH_FOR = 12.0 -- seconds; by then the first ones are all sent, unless they are a crowd
local CROWD = 24 -- a rush of more than this goes on until it is complete, and twice as fast
local USUAL = 16 -- as many as a difficulty sets at most; whoever picks more means it
local MOST = 150 -- as many as there can be zombies
local FASTEST = 160 -- percent of the speed setting
local SOONEST = 0.5 -- seconds
local EVOLVED_EVERY = 45.0 -- seconds between two evolved ones, from the second minute on
local LEFT_BEHIND = 80.0 -- metres; one this far off is dropped, and another comes from closer by
local MARKS = { 3, 5, 10 } -- minutes
local PAYS = { 50, 100, 200 } -- Bob Bucks for each medal
local MEDALS = { [0] = "None yet", "Bronze", "Silver", "Gold" }

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = "Swarm", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

number("swarm_first", "Zombies in the first rush", "They all come at once. More than 16 count here even if \"Most at once\" is lower.", "", 8, 2, 150, 1, { 5, 8, 12, 20, 50, 150 })
number("swarm_more", "More every minute", "Added to how many are after you.", "", 3, 0, 15, 1, { 0, 2, 3, 5, 10 })
number("swarm_every", "The next one comes after", "When you kill one. It gets shorter every minute.", " s", 2, 0.5, 15, 0.5, { 0.5, 1, 2, 4 })
number("swarm_speed", "How fast they run", "On top of the speed under Difficulty.", "%", 110, 50, 200, 5, { 80, 100, 110, 130, 150 })
number("swarm_faster", "Faster every minute", "", "%", 4, 0, 25, 1, { 0, 4, 8, 15 })
number("swarm_tougher", "Tougher every minute", "Health added every minute.", "%", 10, 0, 50, 1, { 0, 5, 10, 20 })
Settings.switch({ tab = "Swarm", key = "swarm_ammo", label = "Ammo every minute", help = "Fills up the guns you have used, for every minute you last.", default = true })
number("swarm_cans", "Power-up cans", "How many of your kills leave one. What each does is under Extras.", "%", 10, 0, 100, 1, { 0, 5, 10, 20, 40 })

local cfg = Settings.values
local rules: { [string]: any } = {}
local Mode: any = { rules = rules }

local began = 0.0 -- when the rush came
local minute = 0
local rushing = false
local complete = false -- the first ones were all there or on their way
local next_evolved = 0.0
local best_before = 0

local function lasted(): number
    return math.max(0, math.floor(Game.now - began))
end

local function clock(seconds: number): string
    return string.format("%d:%02d", seconds // 60, seconds % 60)
end

-- How many of the marks a time reaches.
local function reached(seconds: number): number
    local n = 0
    for _, mark in MARKS do
        n += if seconds >= mark * 60 then 1 else 0
    end
    return n
end

-- As many as you picked here come, also when "Most at once" is lower. Then that does not stop them growing in number either.
local function own_number(): boolean
    return cfg.swarm_first > math.max(USUAL, cfg.max_zombies)
end

local function set_rules()
    rules.limit_on = false
    rules.police_come = false
    rules.bulletproof = false
    rules.hunt_you = true
    rules.max_zombies = if own_number() then math.min(Zombies.crowd(cfg.swarm_first + minute * cfg.swarm_more), MOST) else nil
    rules.turn_percent = 0
    rules.evolve_seconds = 0
    rules.air_seconds = math.huge
    rules.lose_radius = LEFT_BEHIND
    rules.health_percent = cfg.health_percent * (1 + minute * cfg.swarm_tougher / 100)
    rules.speed_percent = cfg.speed_percent * math.min(cfg.swarm_speed + minute * cfg.swarm_faster, math.max(FASTEST, cfg.swarm_speed)) / 100
end
set_rules()

-- How many should be after you now.
local function most(): number
    return math.min(Zombies.crowd(cfg.swarm_first + minute * cfg.swarm_more), if own_number() then MOST else cfg.max_zombies)
end

function Mode.goal(): string
    return "Stay alive for 3, 5 and 10 minutes"
end
Mode.job = "Stay together and stay alive. Help each other up. Every kill counts for all of you"

function Mode.start()
    began, minute, rushing, complete, next_evolved = Game.now + READY, 0, false, false, 0.0
    best_before = 0
    Wave.reset()
    Gear.clear()
    Drops.open({ can_double = true }) -- there are no points here
    set_rules()
    Host.log(string.format("swarm: %d in the first rush, %d more every minute, picked %d, \"Most at once\" is %d", most(), cfg.swarm_more, cfg.swarm_first, cfg.max_zombies))
    Notices.say("They know where you are. Find a good spot, now")
end

local function over()
    Host.log(string.format("swarm: lasted %s, %d kills, %d after you at the end", clock(lasted()), Score.kills, #Zombies.list))
    Outbreak.finish(string.format("The swarm got you after %s", clock(lasted())))
end

local function next_minute(player: string)
    local before = most()
    minute += 1
    set_rules()
    local more = if most() > before then ". More of them now" elseif cfg.swarm_faster + cfg.swarm_tougher > 0 then ". They get worse" else ""
    local mark = table.find(MARKS, minute)
    if mark ~= nil then
        Cue.show(string.format("%d MINUTES!", minute), if MARKS[mark + 1] ~= nil then string.format("%s, and Bob pays you. Next: %d minutes", MEDALS[mark], MARKS[mark + 1]) else "Gold, and Bob pays you. Now see how far you get", true, nil)
        Events.fire("bonus", PAYS[mark])
        if mark == #MARKS then
            Score.beat_it()
        end
    end
    Host.log(string.format("swarm: minute %d, %d wanted, %d there, %d kills", minute, most(), #Zombies.list, Score.kills))
    local filled = cfg.swarm_ammo and Gear.refill(player)
    if cfg.swarm_ammo then
        require("@/core/shared_city")("core/roles").fill(nil)
    end
    if mark == nil then
        Notices.say(string.format("%s%s%s", if minute == 1 then "1 minute" else minute .. " minutes", more, if filled then ". Your guns are full again" else ""))
    end
end

function Mode.thought(player: string)
    if Game.dead(player) then
        over()
        return
    elseif Game.now < began then
        return
    end
    if not rushing then
        rushing = true
        Notices.say("Here they come. They won't stop")
    end
    if lasted() >= (minute + 1) * 60 then
        next_minute(player)
    end
    local rush = most()
    complete = complete or #Zombies.list + Wave.on_the_way() >= rush or lasted() >= RUSH_FOR + rush -- some may never make it
    local every = if rush > CROWD and not complete then RUSH_EVERY / 2 elseif lasted() < RUSH_FOR then RUSH_EVERY else math.max(SOONEST, cfg.swarm_every * 0.9 ^ minute)
    Wave.tick(player, most(), every, function(zombie)
        if minute >= 1 and Game.now >= next_evolved then
            next_evolved = Game.now + EVOLVED_EVERY / (1 + minute / 5)
            Zombies.evolve(zombie)
        end
    end)
end

function Mode.stop()
    Wave.reset()
    Gear.clear()
    Drops.clear()
end

function Mode.status(): string
    return if Game.now < began then "Starting" else "You have lasted " .. clock(lasted())
end

function Mode.card(): any
    local seconds = lasted()
    local mark = MARKS[reached(seconds) + 1]
    return {
        title = if Game.now < began then "Get ready" else "Swarm",
        stats = {
            if Game.now < began then { "They come in", math.ceil(began - Game.now) } else { "You lasted", clock(seconds) },
            { if mark ~= nil then "Next mark" else "Medal", if mark ~= nil then clock(mark * 60) else MEDALS[#MARKS] },
            { "Kills", Score.kills },
            { "After you", #Zombies.list },
        },
    }
end

function Mode.result(): any
    local seconds = lasted()
    local best, beaten = Score.best("best_swarm", seconds)
    local medal = reached(seconds)
    return {
        title = clock(seconds),
        keeps_title = medal > 0,
        reached = "You ended it yourself after " .. clock(seconds),
        line = if medal > 0 then string.format("%s: you lasted %d minutes", MEDALS[medal], MARKS[medal]) else "Last 3 minutes for bronze",
        stats = {
            { "You lasted", clock(seconds) },
            { "Medal", MEDALS[medal] },
            { "Kills", Score.kills },
            { "Headshots", Score.headshots },
            { "Melee kills", Score.melee },
            { "Zombies evolved", Zombies.stats.evolved },
        },
        best = clock(best),
        new_best = beaten,
    }
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end
for _, what in { "killed", "team_killed" } do
    Events.on(what, function(z)
        if running() then
            Drops.roll(z.ped, cfg.swarm_cans)
        end
    end)
end

local function jump(minutes: number): () -> boolean
    return function()
        began = Game.now - minutes * 60
        minute = minutes - 1
        return true
    end
end

-- What the test runs can jump to; see core/trial.luau.
Mode.trial = {
    steps = {
        {
            name = "The rush",
            run = function()
                began = math.min(began, Game.now)
                return #Zombies.list >= 3
            end,
        },
        { name = "3 minutes", run = jump(3) },
        { name = "5 minutes", run = jump(5) },
        { name = "10 minutes", run = jump(10) },
    },
    lose = over,
}

return Mode
end

parts["modes/outbreak"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The open-world outbreak: a few people near you turn, and it runs until the air has had them all. The
-- goal is to lose as few people as you can until then.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local FOR_A_KILL, FOR_A_RESCUE = 100, 250 -- what counts for the score, won or lost
local FOR_THE_CITY = 1000 -- only when you save it
local FOR_THE_REST = 1500 -- and this times the share of "People you can lose" that you did not lose
local SEARCH_FOR = 30.0 -- seconds to look for someone to infect before giving up
local BRING_AFTER, BRING_EVERY = 3.0, 0.7 -- seconds without anyone about until some are brought in, and between two

Settings.number({ tab = "Outbreak", key = "first_zombies", label = "First zombies", help = "How many turn at the start.", default = 8, was = 3, min = 1, max = 15, step = 1, presets = { 1, 3, 5, 8, 11, 15 } })
Settings.number({ tab = "Outbreak", key = "outbreak_size", label = "Outbreak size", help = "How far from you people can turn. Larger lasts longer.", unit = " m", default = 80, min = 30, max = 150, step = 10, presets = { 50, 80, 110, 150 } })

Settings.number({ tab = "Outbreak", key = "goal_lost", label = "People you can lose", help = "One more, and the city is lost.", unit = " lost", default = 40, was = 30, min = 5, max = 200, step = 5, presets = { 10, 20, 30, 50, 100 } })
Settings.switch({ tab = "Outbreak", key = "play_on", label = "Keep playing after that", help = "The city is lost, but the outbreak goes on to its end.", default = false })

Settings.switch({ tab = "Outbreak", key = "fit_crowd", label = "Fit the crowd", help = "In a crowd you can lose more people. In an empty street, fewer.", default = true })

Settings.number({ tab = "Outbreak", key = "last_few", label = "Last few look further", help = "When only this many are left, they find people far away, and you. 0 is off.", default = 3, min = 0, max = 10, step = 1, presets = { 0, 1, 3, 5, 10 } })

local LAST_AFTER = 60.0 -- seconds before that can begin, as an outbreak may start with that few
local USUAL_CROWD = 20 -- people around at the start for which the settings are as they are
local CROWD_WITHIN = 45.0 -- metres
local LEAST, MOST = 0.65, 2.0 -- how far a crowd can change things
local QUIET = 0.75 -- with fewer than this part of the usual crowd some more zombies come
local COME_FOR, COME_EVERY, COME = 60.0, 12.0, 3 -- seconds in which they come, seconds between two, and how many

-- A zone larger than this, as far as the game lists people, has more than the first ones in it: they turn later, when
-- there are few left.
local OLD_SIZE = 50
local ONE_MORE_PER = 10 -- metres on top of that
local LATE_FOR, LATE_EVERY, LATE_SOON = 120.0, 10.0, 3.0 -- seconds in which they turn, between two, and when none are left
local ROOM = 24 -- as far as the first ones may push "Most at once" up

local search_until = 0.0
local bring = 0 -- how many are still to be brought in, because nobody was about
local place: { x: number, y: number, z: number }? = nil -- where it started
local late, next_late = 0, 0.0
local last_gone, waits_until = 0.0, 0.0
local ARRIVES_IN = 8.0 -- seconds for one who has to be brought in
local crowd = 1.0 -- times the usual one
local began, came = 0.0, 0
local you_died = false
local told_last = false

local rules: { [string]: any } = {}
local Mode: any = { finder = true, rules = rules }
local last_cause = "" -- what killed the last zombie

function Mode.start()
    Outbreak.phase = "searching"
    table.clear(rules)
    crowd, came, you_died, told_last = 1.0, 0, false, false
    place, late, next_late, last_gone, waits_until = nil, 0, 0.0, 0.0, 0.0
    -- With many first ones there has to be room for those they turn.
    rules.max_zombies = math.min(math.max(ROOM, Settings.values.max_zombies), math.max(Settings.values.max_zombies, Settings.values.first_zombies + math.floor(Settings.values.max_zombies / 2)))
    rules.scan_zombies = if Settings.values.outbreak_size > OLD_SIZE then 2 else 1 -- they are further apart
    Wave.reset()
    search_until, bring = Game.now + SEARCH_FOR, 0
    Notices.say("Somebody opened a bad can of Vice Breeze", "start")
end

-- How large it is, and where; see Outbreak.zone.
function Mode.zone(): (number, number?, number, number)
    if place == nil then
        return Settings.values.outbreak_size, nil, 0, 0
    end
    return Settings.values.outbreak_size, place.x, place.y, place.z
end

-- Whether some of the people in the zone have yet to turn.
local function more_to_come(): boolean
    return late < (Settings.values.outbreak_size - OLD_SIZE) / ONE_MORE_PER and Game.now - began < LATE_FOR and not Score.practice
end

local function turn_late(player: string)
    if place == nil or not more_to_come() or #Zombies.list >= Settings.values.first_zombies then
        next_late = math.max(next_late, Game.now + LATE_SOON)
        return
    elseif Game.now < (if #Zombies.list == 0 then math.min(next_late, last_gone + LATE_SOON) else next_late) then
        return
    end
    next_late = Game.now + LATE_EVERY
    late += 1
    if Zombies.infect_around(player, place.x, place.y, place.z, Settings.values.outbreak_size) then
        if #Zombies.list == 1 then
            Notices.say("Somebody else in the zone has it")
        end
    else
        Wave.tick(player, #Zombies.list + 1, 0)
        waits_until = Game.now + ARRIVES_IN
    end
end

-- How many people the city can lose this time.
local function limit(): number
    return if crowd == 1 then Settings.values.goal_lost else math.max(5, math.floor(Settings.values.goal_lost * crowd / 5 + 0.5) * 5)
end

Mode.job = "Stop them all before too many people are lost. Every kill of yours counts for all of you"
function Mode.goal(): string
    return string.format("Stop them all before more than %d people are lost", limit())
end

local function look_around(player: string)
    if not Settings.values.fit_crowd or Score.practice then
        return
    end
    local x, y, z = Game.position(player)
    local first = Zombies.list[1] -- where they begin counts too, and that can be down the street
    local fx, fy, fz = nil, 0.0, 0.0
    if first ~= nil and Game.exists(first.ped) then
        fx, fy, fz = Game.position(first.ped)
    end
    local count = #Zombies.list
    for _, ped in Zombies.people() do
        local px, py, pz = nil, 0.0, 0.0
        if Game.exists(ped) and not Zombies.is_zombie(ped) then
            px, py, pz = Game.position(ped)
        end
        if px ~= nil and x ~= nil and (Game.distance(x, y, z, px, py, pz) < CROWD_WITHIN or (fx ~= nil and Game.distance(fx, fy, fz, px, py, pz) < CROWD_WITHIN)) then
            count += 1
        end
    end
    crowd = math.clamp(count / USUAL_CROWD, LEAST, MOST)
    rules.turn_percent = math.min(100, math.floor(Settings.values.turn_percent / math.sqrt(math.max(1, crowd)) + 0.5)) -- never more of them: new people keep coming
    rules.feed_seconds = math.floor(Settings.values.feed_seconds * math.max(1, crowd) + 0.5)
    Host.log(string.format("%d people around: you can lose %d, %d%% turn, a zombie is busy for %d s", count, limit(), rules.turn_percent, rules.feed_seconds))
end

function Mode.scanned(player: string)
    if Outbreak.phase ~= "searching" then
        return
    end
    local brought = bring > 0 and #Zombies.list > 0
    if brought or Zombies.infect_near(player, Settings.values.first_zombies, if Settings.values.outbreak_size > OLD_SIZE then Settings.values.outbreak_size else nil) > 0 then
        bring = if brought then Settings.values.first_zombies else 0
        Outbreak.phase = "active"
        began = Game.now
        next_late = Game.now + LATE_EVERY
        local x, y, z = Game.position(player)
        if x ~= nil then
            place = { x = x, y = y, z = z }
        end
        look_around(player)
        Notices.say(if brought then "Nobody lives here, so they come to you. Run" else string.format("%d infected. Run", #Zombies.list), "start")
    elseif bring == 0 and Game.now > search_until - SEARCH_FOR + BRING_AFTER then
        bring = Settings.values.first_zombies
        Host.log(string.format("nobody about after %.0f s, so %d are brought in", BRING_AFTER, bring))
    elseif Game.now > search_until then
        Outbreak.finish("Nobody nearby to infect. Try somewhere busier")
    end
end

function Mode.thought(player: string)
    if Outbreak.phase == "active" and Game.dead(player) then
        you_died = true
        Outbreak.finish("They got you. The city is on its own now")
        return
    end
    if bring > 0 then
        if Outbreak.phase == "active" and (Zombies.stats.turned >= bring or Game.now - began > SEARCH_FOR) then
            bring = 0
        else
            Wave.tick(player, math.min(#Zombies.list + bring - Zombies.stats.turned, rules.max_zombies), BRING_EVERY)
        end
    end
    if Outbreak.phase == "active" and bring == 0 and crowd < QUIET and came < COME and Game.now - began < COME_FOR and #Zombies.list > 0 then
        Wave.tick(player, #Zombies.list + 1, COME_EVERY, function()
            came += 1
        end)
    end
    if Outbreak.phase == "active" and not Settings.values.play_on and Zombies.stats.killed > limit() then
        Outbreak.finish("Too many people died. The city is lost")
        return
    end
    if Outbreak.phase == "active" then
        turn_late(player)
        rules.look_far = Settings.values.last_few > 0 and #Zombies.list <= Settings.values.last_few and Game.now - began > LAST_AFTER and not more_to_come()
        if rules.look_far and not told_last and #Zombies.list > 0 then
            told_last = true
            Host.log(string.format("the last %d look further for people now", #Zombies.list))
        end
    end
    if Outbreak.phase == "active" and #Zombies.list == 0 and Zombies.stats.turned > 0 and not more_to_come() and Game.now >= waits_until then
        Outbreak.finish(string.format("The outbreak has burned out: %d turned, %d people lost", Zombies.stats.turned, Zombies.stats.killed))
    end
end

Events.on("died", function(_, cause)
    last_cause = cause
    last_gone = Game.now
end)

-- Says how the last of them went.
local function last_words(): string
    local dropped = 0
    for _, count in Zombies.stats.deaths do
        dropped += count
    end
    if last_cause == "air" then
        return "The air got the last of them"
    elseif Score.kills > 0 and Score.kills >= dropped then
        return "You got every single one of them"
    end
    return "The last of them is down"
end

local function score(): number
    local points = Score.extra + Score.kills * FOR_A_KILL + Score.freed * FOR_A_RESCUE
    local spare = 1 - Zombies.stats.killed / limit()
    if spare >= 0 and not you_died then
        points += FOR_THE_CITY + math.floor(FOR_THE_REST * spare / 10 + 0.5) * 10
    end
    return points
end

function Mode.card(): any
    return {
        title = "Outbreak",
        stats = {
            { "People lost", string.format("%d of %d", Zombies.stats.killed, limit()) },
            { "Zombies", #Zombies.list },
            { "People saved", Score.saved },
            { "Your kills", Score.kills },
        },
    }
end

function Mode.result(): any
    local stats = Zombies.stats
    local won = stats.killed <= limit() and not you_died
    local over = you_died or #Zombies.list == 0 or not (won or Settings.values.play_on) -- not when you ended it yourself
    local best, beaten = Score.best("best_outbreak", if over then score() else 0)
    if over and won then
        Score.did("won_outbreak")
    end
    return {
        title = if not over then "Called off" elseif won then "City saved" elseif you_died then "They got you" else "City lost",
        line = if not over then "Ended early, so it does not count" elseif won then last_words() elseif you_died then "The city is on its own now" else string.format("More than %d people died", limit()),
        stats = {
            { "Score", if over then score() else 0 },
            { "People saved", Score.saved },
            { "People lost", stats.killed },
            { "Your kills", Score.kills },
            { "Killed by the air", stats.deaths.air or 0 },
            { "People turned", stats.turned },
            { "Zombies evolved", stats.evolved },
            { "It lasted", Score.time() },
        },
        best = tostring(best),
        new_best = beaten,
    }
end

function Mode.status(): string
    if Outbreak.phase == "searching" then
        return "Looking for someone to infect"
    end
    return string.format("%d zombies, %d people lost", #Zombies.list, Zombies.stats.killed)
end

-- What the test runs can jump to; see core/trial.luau.
Mode.trial = {
    settings = { first_zombies = 5, air_seconds = 90, evolve_seconds = 0 },
    steps = {
        {
            name = "Zombies around you",
            have = function()
                return #Zombies.list > 0
            end,
            run = function(player, try)
                if try > 12 and Outbreak.phase == "searching" then -- nobody lives here, so bring some
                    Outbreak.phase = "active"
                end
                if try > 12 then
                    Wave.tick(player, 4, 1)
                    return #Zombies.list >= 3
                end
                return #Zombies.list > 0
            end,
        },
        {
            name = "One of them evolves",
            needs = "Zombies around you",
            run = function(_, try)
                if try == 1 then
                    Zombies.evolve_one()
                end
                return Zombies.stats.evolved > 0
            end,
        },
    },
    win = function()
        local none = #Zombies.list == 0
        Zombies.stats.killed = math.min(Zombies.stats.killed, limit())
        Zombies.gasp()
        if none then
            Outbreak.finish("The outbreak has burned out")
        end
    end,
    lose = function()
        local none = #Zombies.list == 0
        Zombies.stats.killed = limit() + 1
        Zombies.gasp()
        if none then
            Outbreak.finish("The outbreak has burned out")
        end
    end,
}

return Mode
end

parts["modes/rounds"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Rounds: zombies come at you from all sides, more and tougher every round. Clear round 10 and you win, and from
-- there on you can see how far you get. Kills
-- earn points and Bob the Dealer takes points for his goods. Guns kill here. The air does not, but
-- outdoors it weakens them, so a fight inside is a harder one.

local Bob = require("@/bob")
local Breeze = require("@/core/joined")("core/breeze")
local Dealer = require("@/core/joined")("core/dealer")
local Drops = require("@/core/joined")("core/drops")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Gear = require("@/core/joined")("core/gear")
local Goal = require("@/core/joined")("core/goal")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Pantry = require("@/core/joined_2")("core/pantry")
local Pocket = require("@/core/joined_2")("core/pocket")
local Rules = require("@/core/joined_base")("core/rules")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Spots = require("@/core/joined_2")("core/spots")
local Upgrades = require("@/core/joined_tricks")("core/upgrades")
local Zombies = require("@/core/zombies")

local AWAY = 35.0 -- metres from you, out of sight where possible
local FIRST_AFTER = 8.0 -- seconds before the first round
local SPAWN_EVERY = 1.5
local HASTIER = 0.04 -- that much less rest between two holds with every round
local LEFT_BEHIND = 90.0 -- a zombie this far off comes back in somewhere closer
local STUCK_AFTER = 25.0 -- so does one that has got no closer for this long
local NO_ROOM = 20.0 -- seconds between hints when there is nowhere for them to come from
local FASTER = 3 -- percent a round
local FASTEST = 150 -- percent of the speed setting
local EVOLVED_FROM = 3 -- from this round on, some have evolved
local EVOLVED_WORTH = 3 -- times the points
local WEAKEN_EVERY = 1.0
local WEAKEN = 0.02 -- part of its health a zombie loses each time it is outdoors
local WEAKEST = 0.4 -- and what the air leaves it

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = "Rounds", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

local START_POINTS = 0.8 -- of what plain kills in the rounds you skip would have earned
local DEARER_AFTER = 5 -- the last round at the plain price

number("round_win", "Win after round", "Clear this round to win. After that you can play on. 0 is never.", "", 10, 0, 50, 1, { 0, 5, 10, 15, 20 })
number("round_start", "Start on round", "You get points for the rounds you skip. Best scores only count from round 1.", "", 1, 1, 20, 1, { 1, 5, 10, 15 })
Settings.number({ tab = "Rounds", key = "round_first", label = "Zombies in round 1", help = "How many come at you to start with.", unit = "", default = 4, was = 6, min = 1, max = 30, step = 1, presets = { 2, 4, 8, 15 } })
number("round_more", "More each round", "Added to the count every round.", "", 3, 0, 15, 1, { 0, 2, 3, 5, 10 })
number("round_tougher", "Tougher each round", "Health added every round.", "%", 12, 0, 50, 1, { 0, 6, 12, 25, 50 })
number("round_break", "Break between rounds", "Time to shop. The clock stops while you do.", " s", 20, 5, 90, 5, { 10, 20, 30, 60 })
Settings.switch({ tab = "Rounds", key = "round_air", label = "Outdoor air weakens them", help = "They lose up to 60% of their health out in the open, and none inside.", default = true })
Settings.number({ tab = "Rounds", key = "round_bites", label = "Bites get worse", help = "How much more a bite hurts you, for every round that is over.", unit = "%", default = 0, was = 3, min = 0, max = 25, step = 1, presets = { 0, 3, 5, 10 } })
number("price_growth", "Food and water cost more", "How much their price goes up every round. So you cannot live on them.", "%", 15, 0, 100, 5, { 0, 15, 30, 50 })
number("price_late", "Bob's prices after round 5", "Added every round. Food and water rise by themselves.", "%", 10, 0, 50, 5, { 0, 10, 20, 30 })
number("points_kill", "Points for a kill", "Evolved zombies are worth three times as much.", "", 100, 0, 1000, 10, { 50, 100, 200, 500 })
number("points_melee", "Points for a melee kill", "For anything you swing, fists too.", "", 200, 0, 1000, 10, { 100, 200, 400, 1000 })
number("points_headshot", "Extra for a headshot", "On top of the points for the kill.", "", 100, 0, 1000, 10, { 0, 50, 100, 200 })
number("points_growth", "Points grow each round", "Every kill is worth this much more per round.", "%", 10, 0, 100, 5, { 0, 10, 25, 50 })

local cfg = Settings.values

local round = 0
local points = 0
local earned_all = 0 -- spent ones too
local to_come = 0 -- still to appear this round
local evolved_to_come = 0
local coming = 0
local fighting = false
local taken = false -- you ended it as a win
local lost = false -- they got you, so it was not you who ended it
local next_round = 0.0
local next_spawn = 0.0
local next_hint = 0.0
local next_weaken = 0.0
local seen: { [Zombies.Zombie]: { distance: number, at: number } } = {}
local game = 0 -- so a zombie that arrives late does not land in the next game

local rules: { [string]: any } = {}
local Mode: any = { rules = rules }

local function set_rules()
    local past = round - 1
    rules.limit_on = false
    rules.police_come = false
    rules.bulletproof = false
    rules.hunt_you = true
    rules.turn_percent = 0
    rules.evolve_seconds = 0
    rules.air_seconds = math.huge
    rules.lose_radius = LEFT_BEHIND
    rules.health_percent = cfg.health_percent * (1 + math.max(past, 0) * cfg.round_tougher / 100)
    rules.speed_percent = cfg.speed_percent * math.min(100 + math.max(past, 0) * FASTER, FASTEST) / 100
    rules.bite_damage = cfg.bite_damage * (1 + math.max(past, 0) * cfg.round_bites / 100) * (if Gear.plugs then 0.5 else 1)
    rules.hold_rest = math.max(1, cfg.hold_rest * (1 - math.max(past, 0) * HASTIER))
end
set_rules()

local function rest(seconds: number)
    fighting = false
    next_round = Game.now + seconds
end

local function begin_round()
    round += 1
    set_rules()
    fighting = true
    to_come = Zombies.crowd(cfg.round_first + (round - 1) * cfg.round_more)
    evolved_to_come = if round >= EVOLVED_FROM then math.floor(round / EVOLVED_FROM) else 0
    next_spawn = Game.now
    Pantry.restock()
    Notices.say(string.format("Round %d: %d zombies", round, to_come))
    Events.fire("round", round)
end

local function came_in(z: Zombies.Zombie)
    if evolved_to_come > 0 and to_come + coming < evolved_to_come * 2 then -- towards the end of the round
        evolved_to_come -= 1
        Zombies.evolve(z)
    end
end

local function send_one(player: string)
    local x, y, z = Spots.near(player, AWAY, true)
    if x == nil then
        -- Nowhere to put one, so somebody here will have to do.
        if Zombies.infect_near(player, 1) > 0 then
            to_come -= 1
            came_in(Zombies.list[#Zombies.list])
        elseif Game.now >= next_hint then
            next_hint = Game.now + NO_ROOM
            Notices.say("They cannot get to you here. Try outside")
        end
        return
    end
    to_come -= 1
    coming += 1
    local this_game = game
    Zombies.spawn(x, y, z, function(zombie)
        if this_game ~= game then
            return
        end
        coming -= 1
        if zombie == nil then
            to_come += 1
            next_spawn = Game.now + SPAWN_EVERY * 2
        else
            came_in(zombie)
        end
    end)
end

-- True for one that has been getting no closer, such as behind a fence.
local function is_stuck(z: Zombies.Zombie, player: string): boolean
    local x, y, height = Game.position(z.ped)
    local px, py, pz = Game.position(player)
    if x == nil or px == nil then
        return false
    end
    local away = Game.distance(x, y, height, px, py, pz)
    local last = seen[z]
    if last == nil or away < last.distance - 3 or away < 12 then
        seen[z] = { distance = away, at = Game.now }
        return false
    end
    return Game.now - last.at > STUCK_AFTER
end

local function price(item: any): number
    local more = if item.rises then math.max(round - 1, 0) * cfg.price_growth / 100 else math.max(round - DEARER_AFTER, 0) * cfg.price_late / 100
    return math.floor(item.price * (1 + more) * (Rules.values.prices or 1) * Upgrades.leaves("discount") / 10 + 0.5) * 10
end

local function buy(item: any): (boolean, string)
    local cost = price(item)
    if points < cost then
        return false, string.format("You are %d points short", cost - points)
    end
    local sold, words = Pocket.give(item, Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if sold then
        points -= cost
        set_rules()
        Host.log("sold: " .. item.name)
    end
    return sold, words
end

-- What Bob asks for the same thing.
local function item_that(does: string): any
    for _, item in Bob.sells do
        if item.does == does then
            return item
        end
    end
    return { name = does, price = 200, does = does, rises = true }
end

local function machine_price(does: string): number
    return price(item_that(does))
end

local function buy_from_machine(does: string): boolean
    local sold, words = buy(item_that(does))
    Notices.say(words)
    return sold
end

local function points_now(): number
    return points
end

local function spend(amount: number)
    points -= amount
end

local function weaken()
    for _, z in Zombies.list do
        local inside = z.air_use < 1 -- set by the stale air add-on
        if inside or not Game.exists(z.ped) or Game.dead(z.ped) then
            continue
        end
        local full = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", z.ped)
        local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped)
        if type(full) == "number" and type(now) == "number" and now > full * WEAKEST then
            Hits.wither(z, math.max(1, math.min(full * WEAKEN, now - full * WEAKEST)))
        end
    end
end

-- What you have when you start later on.
local function points_for_skipping(rounds: number): number
    local sum = 0
    for i = 1, rounds do
        sum += (cfg.round_first + (i - 1) * cfg.round_more) * cfg.points_kill * (1 + (i - 1) * cfg.points_growth / 100)
    end
    return math.floor(sum * START_POINTS / 50 + 0.5) * 50
end

Mode.job = "Clear the rounds together. Your kills earn points for all of you, and Bob sells to you as well"
function Mode.start()
    game += 1
    round, points, earned_all, to_come, evolved_to_come, coming = 0, 0, 0, 0, 0, 0
    taken, lost = false, false
    table.clear(seen)
    Gear.clear()
    Pocket.clear()
    Drops.open()
    Breeze.open()
    set_rules()
    local skips = if Score.practice then 0 else cfg.round_start - 1
    if skips > 0 then
        round = skips
        points = points_for_skipping(skips)
        Score.easy = true -- so no best score
        rest(cfg.round_break + FIRST_AFTER)
        Notices.say(string.format("Round %d comes next. You have %d points for Bob", skips + 1, points))
    else
        rest(FIRST_AFTER)
        Notices.say("They are coming for you. Get ready")
    end
    points += Upgrades.sum("credit")
    Dealer.open(Mode.offer())
end

-- Bob's shop. In a friend's game (core/team) `round` and `points` are what the host's game says.
function Mode.offer(): any
    return {
        title = Bob.name,
        items = Upgrades.beside(Bob.sells),
        points = function(group)
            return if group == Upgrades.GROUP then Upgrades.bucks() else points
        end,
        unit = Upgrades.unit,
        price = function(item)
            return if item.keeper ~= nil then Upgrades.price(item) else price(item)
        end,
        buy = function(item)
            if item.keeper ~= nil then
                return Upgrades.buy(item)
            end
            local _, words = buy(item)
            return words
        end,
    }
end
function Mode.vending(player: string) -- for a friend
    Pantry.tick(player, machine_price, buy_from_machine)
end
function Mode.points_now(): number
    return points
end
function Mode.round_now(): number
    return round
end
function Mode.as_friend(new_round: number, more: number, least: number?): number
    round = new_round
    points = math.max(points + more, least or 0)
    return points
end

function Mode.goal(): string
    return if cfg.round_win > 0 then string.format("Clear round %d. Kills earn points for Bob's shop", cfg.round_win) else "Nobody wins this. See how many rounds you last"
end

local function left_now(): number
    return to_come + coming + #Zombies.list
end

local function take_the_win()
    taken = true
    Outbreak.finish(string.format("You cleared round %d. The city owes you one", round))
end

function Mode.thought(player: string)
    if Game.dead(player) then
        Host.log(string.format("lost in round %d: %d points earned, %d left, %d kills, %d still to beat", round, earned_all, points, Score.kills, left_now()))
        lost = true
        Outbreak.finish(string.format("They got you in round %d", round))
        return
    elseif Goal.holding() then
        next_round = math.max(next_round, Game.now + 3) -- time to pick, and to get ready
        return
    end
    if cfg.round_air and Game.now >= next_weaken then
        next_weaken = Game.now + WEAKEN_EVERY
        weaken()
    end
    if not fighting then
        if Shop.is_open() then
            next_round = math.max(next_round, Game.now + 3)
        elseif Game.now >= next_round then
            begin_round()
        end
        return
    end
    if to_come > 0 and #Zombies.list + coming < cfg.max_zombies and Game.now >= next_spawn and not Zombies.no_room() then
        next_spawn = Game.now + SPAWN_EVERY
        send_one(player)
    end
    if to_come == 0 and coming == 0 and #Zombies.list == 0 then
        Host.log(string.format("round %d over: %d points earned so far, %d left, %d kills", round, earned_all, points, Score.kills))
        Notices.say(string.format("Round %d survived. Next in %d seconds", round, cfg.round_break))
        rest(cfg.round_break)
        if cfg.round_win > 0 and round >= cfg.round_win then
            Goal.win("won_rounds", string.format("Round %d cleared", round), take_the_win)
        end
    end
end

function Mode.stop()
    game += 1
    table.clear(seen)
    Dealer.close()
    Pantry.restock()
    Gear.clear()
    Pocket.clear()
    Drops.clear()
    Breeze.close()
end

function Mode.status(): string
    return if round == 0 then "Starting" else string.format("Round %d, %d points", round, points)
end

function Mode.card(): any
    local next_stat = if fighting then { "Zombies left", left_now() } else { "Next round in", math.max(0, math.ceil(next_round - Game.now)) }
    return {
        title = if round == 0 then "Get ready" elseif cfg.round_win > 0 and not Goal.won then string.format("Round %d of %d", round, cfg.round_win) else string.format("Round %d", round),
        stats = { { "Points", points }, next_stat, { "Kills", Score.kills }, if Gear.armor > 0 then { "Armor", math.ceil(Gear.armor) } else { "Headshots", Score.headshots } },
    }
end

local AS_GOOD_AS_WON = 10 -- the round that counts as beating a preset, also when you don't clear it

function Mode.result(): any
    local best, beaten = Score.best("best_round", round)
    local most, more = Score.best("best_points", earned_all)
    if round >= AS_GOOD_AS_WON then
        Score.beat_it()
    end
    return {
        title = if taken then "You win!" else string.format("Round %d", round),
        reached = string.format("You ended it yourself in round %d", round),
        line = if taken then string.format("You cleared round %d", round) elseif Goal.won then "You had won already" elseif lost then "The zombies got you in the end" else "You ended it yourself",
        stats = {
            { "Points earned", earned_all },
            { "Points left", points },
            { "Kills", Score.kills },
            { "Headshots", Score.headshots },
            { "Melee kills", Score.melee },
            { "People lost", Zombies.stats.killed },
            { "People saved", Score.saved },
            { "Time survived", Score.time() },
        },
        best = string.format("round %d, %d points", best, most),
        new_best = beaten or more,
        why_uncounted = if cfg.round_start > 1 then "You did not start at round 1, so no best score" else nil,
    }
end

-- What a kill is worth, and the words for it.
local function worth(z: Zombies.Zombie, kill: Hits.Kill): (number, string)
    local earned = if kill.melee then cfg.points_melee else cfg.points_kill
    local words = if kill.melee then "melee" elseif kill.splash then "splash" else "kill"
    if kill.headshot then
        earned += cfg.points_headshot
        words = "headshot"
    end
    if z.worth > 0 then
        earned += z.worth
        words = "jackpot"
    end
    if z.evolved then
        earned *= EVOLVED_WORTH
        words ..= ", evolved"
    end
    return math.floor(earned * (1 + (round - 1) * cfg.points_growth / 100) + 0.5), words
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end

Events.on("died", function(z, cause)
    seen[z] = nil
    if running() and cause == "lost" then
        to_come += 1
        if z.evolved then
            evolved_to_come += 1
        end
    end
end)
Mode.all_earn = true -- in a co-op game: what somebody earns, everybody gets
local function pay_for(z: any, kill: any, slot: number?, who: string?)
    if running() then
        local earned, words = worth(z, kill)
        if Drops.points_times() > 1 then
            earned *= Drops.points_times()
            words ..= ", double"
        end
        if slot == nil or Mode.all_earn then
            points += earned
            earned_all += earned
            Events.fire("gain", string.format("+%d  %s%s", earned, words, if who ~= nil then ", " .. who else ""))
        end
        Events.fire("earned", earned, words, slot)
        Drops.roll(z.ped)
    end
end
Events.on("killed", function(z, kill)
    pay_for(z, kill)
end)
Events.on("team_killed", pay_for)
Events.on("tick", function(step)
    Dealer.tick(step)
    if running() then
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(player) and not Game.dead(player) then
            Pantry.tick(player, machine_price, buy_from_machine)
            if not Breeze.tick(player, points_now, spend) then
                Pocket.tick()
            end
        end
    end
end)
Events.on("unload", Dealer.unload)

Zombies.add_rule(function(z)
    if running() and is_stuck(z, Game.call("PLAYER::PLAYER_PED_ID", "->h")) then
        return "lost"
    end
    return nil
end)

Settings.action({
    tab = "Rounds",
    key = "talk_to_bob",
    label = "Shop with " .. Bob.name,
    help = "The same as his button in the game. Stand next to him first.",
    run = Dealer.ask,
    closes = true,
})

-- What the test runs can jump to; see core/trial.luau.
local function jump_to(wanted_round: number): () -> boolean
    return function()
        game += 1 -- those on their way are for the round before
        coming = 0
        for _, z in table.clone(Zombies.list) do
            Zombies.remove(z)
        end
        table.clear(seen)
        round = wanted_round - 1
        begin_round()
        return true
    end
end

Mode.trial = {
    settings = { round_first = 4, round_more = 1, round_break = 30 },
    steps = {
        { name = "Round 1", run = jump_to(1) },
        {
            name = "Bob's shop, with 10,000 points",
            run = function(_, try)
                if try == 1 then
                    jump_to(math.max(round, 1))()
                    to_come = 0
                    points += 10000
                    rest(120)
                end
                return Dealer.is_here()
            end,
        },
        {
            name = "The power-up cans",
            run = function(player, try)
                if try == 1 then
                    jump_to(math.max(round, 1))()
                    Drops.put_all(player)
                end
                return Drops.count() > 0
            end,
        },
        {
            name = "The Vice Breeze machine, with 10,000 points",
            run = function(_, try)
                if try == 1 then
                    jump_to(math.max(round, 1))()
                    to_come = 0
                    points += 10000
                    rest(120)
                    Breeze.now()
                end
                return Breeze.ready()
            end,
        },
        { name = "Round 5", run = jump_to(5) },
        { name = "Round 10", run = jump_to(10) },
        {
            name = "The last round before the win",
            run = function()
                jump_to(math.max(cfg.round_win, 1))()
                to_come, evolved_to_come = 1, 0
                return true
            end,
        },
        { name = "Round 20", run = jump_to(20) },
    },
    win = function()
        round = math.max(round, cfg.round_win, 1)
        take_the_win()
    end,
    lose = function()
        lost = true
        Outbreak.finish(string.format("They got you in round %d", round))
    end,
}

return Mode
end

parts["modes/escort"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Escort: find the scientist, keep him alive while you fetch three ingredients together, let him mix the cure
-- at a lab, and then pick how to get it into the air.
--
-- scientist.luau has his name and his lines, escort/ingredients.luau the ingredients, and escort/endings.luau
-- the ways it can end.

local Companion = require("@/core/joined")("core/companion")
local Endings = require("@/core/joined_modes")("escort/endings")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Hold = require("@/core/joined")("core/hold")
local Host = require("@/host")
local Ingredients = require("@/core/joined_modes")("escort/ingredients")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Places = require("@/core/joined_modes")("escort/places")
local Scientist = require("@/core/joined_base")("scientist")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Spots = require("@/core/joined_2")("core/spots")
local Travel = require("@/core/joined_2")("core/travel")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local FOUND_AT = 5.0 -- metres
local WITH_YOU = 25.0 -- how close he has to be for you to pick something up
local AT_THE_LAB = 12.0
local MIX_WITHIN = 25.0
local LAB_WITHIN = 2500.0
local MIXING_MORE = 3 -- zombies on top while he mixes
local WAVE_EVERY = 4.0
local WAVE_AT_THE_LAB = 1.5 -- or he is done before they are there
local LEFT_BEHIND = 130.0
local AIR = 2 -- times as long as in an ordinary outbreak
local EVOLVE_AT = 150
local ASK_EVERY = 6.0 -- seconds until the list comes back after you close it
local ASK_TIMES = 3 -- then it is the easy one
local HINT_EVERY = 5.0
local ASK_ME = "Ask me"

local FOR_FINDING, FOR_AN_INGREDIENT, FOR_THE_CURE, FOR_A_KILL = 250, 500, 750, 50
local IN_TIME = 1800 -- seconds; finishing sooner is worth a point for each one left

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = "Escort", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

local ways = { ASK_ME }
for _, ending in Endings do
    table.insert(ways, ending.name)
end

number("escort_distance", "How far apart it all is", "From you to the scientist, and from there to each ingredient.", " m", 700, 150, 3000, 50, { 300, 700, 1200, 2000 })
number("escort_zombies", "Zombies at first", "How many are after you two at once.", "", 4, 0, 16, 1, { 2, 4, 6, 10 })
number("escort_more", "More after each ingredient", "", "", 2, 0, 8, 1, { 0, 1, 2, 4 })
number("escort_bites", "Bites he survives", "After that he goes down. He gets over one bite every 25 seconds.", "", 4, 1, 20, 1, { 2, 4, 6, 10 })
number("escort_down", "Time to help him up", "Stand next to him for three seconds.", " s", 30, 5, 180, 5, { 15, 30, 60, 120 })
number("escort_mix", "Mixing takes", "Only while you are both at the lab.", " s", 60, 10, 300, 10, { 30, 60, 90, 120 })
Settings.choice({ tab = "Escort", key = "escort_ending", label = "How it ends", help = "Pick one here to skip the question.", default = ASK_ME, options = ways })
number("escort_release", "Roof: hold it for", "The easy ending.", " s", 75, 10, 300, 5, { 30, 75, 120, 180 })
number("escort_tank", "Plane: spray in the tank", "It only runs while you fly low over the outbreak.", " s", 150, 30, 600, 10, { 60, 100, 150, 300 })
number("escort_guards", "Factory: zombies to clear", "", "", 15, 1, 60, 1, { 5, 10, 15, 30 })
number("escort_fill", "Factory: hold it for", "The hard ending.", " s", 120, 10, 400, 10, { 60, 120, 180, 240 })
Settings.switch({ tab = "Escort", key = "escort_talk", label = "The scientist talks", help = "He has opinions.", default = true })

local cfg = Settings.values
local marks = Host.new_map_marks()

local rules: { [string]: any } = {}
local Mode: any = { rules = rules, alone = true }

local function set_rules()
    rules.hunt_you = true
    rules.bulletproof = false
    rules.limit_on = false
    rules.air_seconds = cfg.air_seconds * AIR
    rules.evolve_seconds = if cfg.evolve_seconds > 0 then EVOLVE_AT else 0
    rules.lose_radius = LEFT_BEHIND
end
set_rules()

local stage = "off" -- "find", "collect", "lab", "mix", "pick" or "release"
local home = { x = 0.0, y = 0.0, z = 0.0 } -- where he was
local lab = { x = 0.0, y = 0.0, z = 0.0 }
local mark: number? = nil
local things: { any } = {}
local got = 0
local wanted = 0
local mix: Hold.Hold? = nil
local ending: any = nil
local pulled_off: any = nil -- the ending that worked
local asked = 0
local ask_at = 0.0
local hint_at = 0.0
local found = false
local mixed = false
local won, he_died = false, false

local function clear_mark()
    if mark ~= nil then
        marks:remove_blip(mark)
        mark = nil
    end
end

local function show(at: any)
    clear_mark()
    mark = marks:add_coord_blip(at.x, at.y, at.z, { color = Host.MARK_YELLOW, scale = 1.3 })
end

function Mode.goal(): string
    return "Get the cure made and into the air. Keep him alive"
end

function Mode.start(player: string)
    set_rules()
    table.clear(things)
    stage, got, wanted, asked, hint_at = "find", 0, 0, 0, 0
    mix, ending, pulled_off = nil, nil, nil
    found, mixed, won, he_died = false, false, false, false
    Wave.reset()
    local x, y, z = Game.position(player)
    if x == nil then
        Outbreak.finish("Something went wrong. Try again", true)
        return
    end
    local hx, hy, hz = Spots.street_away(x, y, z, cfg.escort_distance)
    if hx == nil then
        Outbreak.finish("No street far enough from here. Try somewhere else", true)
        return
    end
    home = { x = hx, y = hy, z = hz }
    show(home)
    Companion.open({
        name = Scientist.name,
        stand_ins = Scientist.stand_ins,
        says = Scientist.says,
        bites = cfg.escort_bites,
        down_for = cfg.escort_down,
        talks = cfg.escort_talk,
    }, hx, hy, hz)
    Notices.say(string.format("Find %s. He knows how to stop this", Scientist.name))
end

local function hint(words: string)
    if Game.now >= hint_at then
        hint_at = Game.now + HINT_EVERY
        Notices.say(words)
    end
end

-- He has to see an ingredient for himself.
local function can_take(): boolean
    local x, y, z = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    local by = require("@/core/shared_city")("core/team").taker -- a friend picks it up
    if by ~= nil then
        x, y, z = by.x, by.y, by.z
    end
    if x ~= nil and Companion.is_near(x, y, z, WITH_YOU) then
        return true
    end
    hint(if Companion.state == "down" then "Help " .. Scientist.name .. " up first" else Scientist.name .. " has to see it. Wait for him")
    return false
end

local function to_the_lab()
    stage = "lab"
    local x, y, z = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if x == nil then
        x, y, z = home.x, home.y, home.z
    end
    local known = Spots.closest(Places.labs, x, y, 100, LAB_WITHIN)
    local lx, ly, lz = nil, 0.0, 0.0
    if known ~= nil then
        lx, ly, lz = Spots.street(known[1], known[2], known[3], 100)
    end
    if lx == nil then
        lx, ly, lz = Spots.street_away(x, y, z, cfg.escort_distance)
    end
    lab = if lx ~= nil then { x = lx, y = ly, z = lz } else { x = x, y = y, z = z }
    show(lab)
end

-- All of them until he has been found; from then on, those the game had a place for.
local function needed(): number
    return if wanted > 0 then wanted else #Ingredients.kinds
end

local function took(thing: any)
    got += 1
    Events.fire("gain", string.format("+%d  %s", FOR_AN_INGREDIENT, string.lower(thing.kind.name)))
    Companion.say("ingredient")
    if got >= wanted then
        to_the_lab()
        Notices.say("That is everything. Take him to the lab on your map")
    end
end

-- Like the distance from you, but a friend who is closer counts.
local function closest_of_us(x: number?, y: number, z: number, at: any): number
    local least = if x == nil then math.huge else Game.distance(x, y, z, at.x, at.y, at.z)
    for _, m in require("@/core/shared_city")("core/roles").others() do
        least = math.min(least, Game.distance(m.x, m.y, m.z, at.x, at.y, at.z))
    end
    return least
end
Mode.job = "Help the doctor up when he is down, fetch what he needs, and hold the lab. You count as much as the host"

local function find(player: string, x: number, y: number, z: number)
    if Companion.distance(x, y, z) > FOUND_AT and closest_of_us(x, y, z, home) > FOUND_AT then
        return
    end
    found = true
    stage = "collect"
    clear_mark()
    Companion.follow()
    Events.fire("gain", string.format("+%d  found him", FOR_FINDING))
    for _, kind in Ingredients.kinds do
        local thing = Ingredients.lay(kind, home.x, home.y, home.z, cfg.escort_distance, can_take, took)
        if thing ~= nil then
            table.insert(things, thing)
        end
    end
    wanted = #things
    Companion.say("found")
    if wanted == 0 then
        to_the_lab()
    end
end

local function release(way: any, player: string)
    if ending ~= nil and ending.stop ~= nil then
        ending.stop()
    end
    ending = nil
    stage = "release"
    Shop.close()
    clear_mark()
    Wave.reset()
    if way.start(lab, player) == false then
        Notices.say("That cannot be done from here. It has to be the roof")
        way = Endings[1]
        way.start(lab, player)
    end
    ending = way
    Host.log("ending: " .. way.name)
end

local picked: any = nil

local function ask()
    asked += 1
    ask_at = Game.now + ASK_EVERY
    local open = Shop.open({
        title = "Release the cure",
        items = Endings :: any,
        price = function(way)
            return way.level
        end,
        buy = function(way)
            picked = way
            Shop.close()
            return way.help
        end,
    })
    if not open then
        picked = Endings[1]
    end
end

local function pick(player: string)
    if picked == nil and cfg.escort_ending ~= ASK_ME and Game.now >= ask_at then
        for _, way in Endings do
            if way.name == cfg.escort_ending then
                picked = way
            end
        end
    end
    if picked ~= nil then
        local way = picked
        picked = nil
        release(way, player)
    elseif Shop.is_open() then
        ask_at = Game.now + ASK_EVERY
    elseif Game.now >= ask_at then
        if asked >= ASK_TIMES then
            release(Endings[1], player)
        else
            ask()
        end
    end
end

local function finish_mixing()
    mixed = true
    stage = "pick"
    picked = nil
    asked, ask_at = 0, Game.now + 2.5
    Events.fire("gain", string.format("+%d  the cure", FOR_THE_CURE))
    for _, z in Zombies.list do -- the first whiff of it
        if Game.exists(z.ped) then
            Game.kill(z.ped, Game.NOBODY)
        end
    end
    Companion.say("ready")
end

function Mode.thought(player: string)
    if Game.dead(player) then
        Outbreak.finish(string.format("They got you. %s is on his own now", Scientist.name))
        return
    elseif Companion.state == "gone" then
        he_died = true
        Outbreak.finish(string.format("%s did not make it, and neither did the cure", Scientist.name))
        return
    end
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local after_you = cfg.escort_zombies + got * cfg.escort_more
    if stage == "find" then
        find(player, x, y, z)
    elseif stage == "collect" then
        for _, thing in things do
            if not thing.taken then
                thing.kind.tick(thing, player, closest_of_us(x, y, z, thing))
            end
        end
    elseif stage == "lab" then
        if Game.distance(x, y, 0, lab.x, lab.y, 0) <= AT_THE_LAB and not Game.in_vehicle(player) then
            if Companion.is_near(lab.x, lab.y, lab.z, WITH_YOU) then
                stage = "mix"
                mix = Hold.new(lab.x, lab.y, lab.z, MIX_WITHIN, cfg.escort_mix)
                Companion.stay(lab.x, lab.y, lab.z)
                Companion.say("mixing")
            else
                hint("Wait for " .. Scientist.name)
            end
        end
    elseif stage == "mix" then
        after_you += MIXING_MORE
        if Hold.tick(mix :: Hold.Hold, player, closest_of_us(nil, 0, 0, lab) <= MIX_WITHIN) then
            finish_mixing()
        end
    elseif stage == "pick" then
        pick(player)
        return
    elseif stage == "release" then
        local answer = ending.tick(player)
        if answer == "done" then
            won, pulled_off = true, ending
            Companion.say("won")
            Outbreak.finish("The cure is in the air. Every zombie in the city drops")
        elseif answer == "failed" then
            ending.stop()
            ending = nil
            stage = "back"
            show(lab)
            Companion.follow()
        end
        return
    elseif stage == "back" then
        if Game.distance(x, y, 0, lab.x, lab.y, 0) <= AT_THE_LAB and not Game.in_vehicle(player) then
            release(Endings[1], player)
        end
    end
    if stage ~= "find" or cfg.escort_zombies > 0 then
        Wave.tick(player, math.min(Zombies.crowd(after_you), cfg.max_zombies), if stage == "mix" then WAVE_AT_THE_LAB else WAVE_EVERY)
    end
end

function Mode.stop()
    for _, thing in things do
        thing.stop()
    end
    table.clear(things)
    if ending ~= nil and ending.stop ~= nil then
        ending.stop()
    end
    ending = nil
    picked = nil
    clear_mark()
    Shop.close()
    Wave.reset()
    Companion.close()
    stage = "off"
end

-- What to do now, and a number to go with it.
local function next_step(): (string, { any })
    if stage == "release" and ending ~= nil then
        return ending.todo(), ending.stat()
    elseif stage == "mix" then
        return "Hold the lab", { "Mixed", Hold.words(mix :: Hold.Hold) }
    elseif stage == "pick" then
        return "Pick a way", { "Cure", "ready" }
    end
    local x, y, z = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    local function away(at: any): string
        return if x == nil then "-" else string.format("%d m", Game.distance(x, y, 0, at.x, at.y, 0))
    end
    if stage == "find" then
        return "Find the scientist", { "He is", away(home) }
    elseif stage == "lab" or stage == "back" then
        return "Go to the lab", { "The lab is", away(lab) }
    end
    local closest, least = nil, math.huge
    for _, thing in things do
        local d = if x == nil or thing.taken then math.huge else Game.distance(x, y, z, thing.x, thing.y, thing.z)
        if d < least then
            closest, least = thing, d
        end
    end
    if closest == nil then
        return "Get the ingredients", { "Next one", "-" }
    end
    local words = if closest.kind.words ~= nil then closest.kind.words(closest) else nil
    return if least < 100 then closest.kind.todo else "Get the ingredients", if words ~= nil then { "It melts in", words } else { "Next one in", away(closest) }
end

function Mode.card(): any
    local title, stat = next_step()
    if Companion.state == "down" then
        title = "Help him up"
    end
    return {
        title = title,
        stats = { stat, { "Scientist", Companion.health() }, { "Ingredients", string.format("%d of %d", got, needed()) }, { "Time", Score.time() } },
    }
end

function Mode.status(): string
    local title, stat = next_step()
    return string.format("%s. %s: %s", title, stat[1], tostring(stat[2]))
end

local function score(): number
    local points = Score.extra + got * FOR_AN_INGREDIENT + Score.kills * FOR_A_KILL
    points += (if found then FOR_FINDING else 0) + (if mixed then FOR_THE_CURE else 0)
    if won then
        points += pulled_off.bonus + math.max(0, IN_TIME - Score.seconds())
    end
    return points
end

function Mode.result(): any
    local best, beaten = Score.best("best_escort", score())
    if won then
        Score.did("escort_won_" .. string.lower(pulled_off.level))
    end
    return {
        title = if won then "City cured" elseif he_died then "He is gone" else "Not this time",
        line = if won then "Thanks to you and " .. Scientist.name elseif he_died then "And the recipe with him" else "The cure never got out",
        stats = {
            { "Score", score() },
            { "Ingredients", string.format("%d of %d", got, needed()) },
            { "The cure", if won then string.lower(pulled_off.level) .. " way out" elseif mixed then "mixed" else "not mixed" },
            { "Your kills", Score.kills },
            { "People lost", Zombies.stats.killed },
            { "It took", Score.time() },
        },
        best = tostring(best),
        new_best = beaten,
    }
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end

Events.on("died", function(z, cause)
    if not running() then
        return
    end
    if stage == "release" and ending ~= nil and ending.died ~= nil then
        ending.died(z, cause)
    end
    for _, thing in things do
        if not thing.taken and thing.kind.died ~= nil then
            thing.kind.died(thing, z, cause)
        end
    end
end)
Events.on("companion_down", function()
    if running() then
        Notices.warn(string.format("%s is down. Get to him within %d seconds", Scientist.name, cfg.escort_down))
    end
end)
Events.on("tick", function()
    marks:tick()
    Ingredients.tick()
end)
Events.on("unload", function()
    marks:cleanup()
    Ingredients.unload()
end)

-- What the test runs can jump to; see core/trial.luau.
local function bring_him(player: string)
    local x, y, z = Game.position(player)
    if x ~= nil then
        Companion.place(x + 1.5, y, z)
    end
end

-- Picks an ending, and takes you both to where it goes on.
local trips = 0

local function end_with(number: number): (string, number) -> boolean
    return function(player, try)
        if try == 1 then
            trips = 0
            picked = nil
            Shop.close()
            release(Endings[number], player)
        elseif stage == "release" and ending ~= nil then
            if ending.where == nil then
                return true
            end
            local at = ending.where()
            local x, y = Game.position(player)
            if x ~= nil and Game.distance(x, y, 0, at.x, at.y, 0) < 45 then
                bring_him(player)
                return true
            end
            if trips > 0 then
                bring_him(player) -- as close as the streets go
                return true
            elseif ending.open_field then
                Travel.to(player, at.x + 15, at.y, at.z)
            else
                Travel.beside(player, at.x, at.y, at.z, 15)
            end
            trips += 1
        end
        return false
    end
end

Mode.trial = {
    settings = { escort_distance = 300, escort_zombies = 2, escort_more = 1, escort_mix = 20, escort_release = 30, escort_guards = 5, escort_fill = 30, escort_ending = ASK_ME },
    steps = {
        {
            name = "Find the scientist",
            have = function()
                return stage ~= "find"
            end,
            run = function(player, try)
                if try == 1 and stage == "find" then
                    Travel.to(player, home.x + 2, home.y, home.z)
                end
                return stage ~= "find"
            end,
        },
        {
            name = "The next ingredient",
            needs = "Find the scientist",
            run = function(player, try)
                if stage ~= "collect" then
                    return false, "He has all the ingredients already"
                end
                local x, y = Game.position(player)
                local closest, least = nil, math.huge
                for _, thing in things do
                    local d = if x == nil or thing.taken then math.huge else Game.distance(x, y, 0, thing.x, thing.y, 0)
                    if d < least then
                        closest, least = thing, d
                    end
                end
                if try > 1 or closest == nil then
                    bring_him(player)
                    return true
                end
                if least < 45 then -- done with this one
                    closest.taken = true
                    closest.stop()
                    took(closest)
                    closest = nil
                    for _, thing in things do
                        closest = if thing.taken then closest else thing
                    end
                end
                if closest == nil then
                    return true
                end
                Travel.beside(player, closest.x, closest.y, closest.z, 20)
                return false
            end,
        },
        {
            name = "Hold the lab",
            needs = "Find the scientist",
            have = function()
                return stage == "mix" or stage == "pick" or stage == "release"
            end,
            run = function(player, try)
                if try == 1 and stage ~= "mix" then
                    for _, thing in things do
                        if not thing.taken then
                            thing.taken = true
                            thing.stop()
                        end
                    end
                    got = wanted
                    to_the_lab()
                    Travel.to(player, lab.x + 2, lab.y, lab.z)
                elseif stage == "lab" then
                    bring_him(player)
                end
                return stage == "mix"
            end,
        },
        {
            name = "Pick an ending",
            needs = "Hold the lab",
            have = function()
                return stage == "pick" or stage == "release"
            end,
            run = function()
                if stage == "mix" then
                    finish_mixing()
                end
                return stage == "pick"
            end,
        },
        { name = "Ending: the roof", needs = "Pick an ending", run = end_with(1) },
        { name = "Ending: the crop duster", needs = "Pick an ending", run = end_with(2) },
        { name = "Ending: the factory", needs = "Pick an ending", run = end_with(3) },
    },
    win = function()
        found, mixed, won = true, true, true
        got, pulled_off = wanted, ending or Endings[1]
        Outbreak.finish("The cure is in the air. Every zombie in the city drops")
    end,
    lose = function()
        he_died = true
        Outbreak.finish(string.format("%s did not make it, and neither did the cure", Scientist.name))
    end,
}

return Mode
end

parts["modes/last_bus"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Last Bus Out: drive a bus from stop to stop, pick up survivors and get them out of the city. One of them may
-- be infected. A cough from somewhere in the bus is the only clue; put the right one off before they turn.

local Cue = require("@/core/joined_base")("ui/cue")
local LINES = require("@/core/joined")("core/bus_lines")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Passengers = require("@/core/joined_tricks")("core/passengers")
local Ride = require("@/core/joined_2")("core/ride")
local Route = require("@/core/joined_2")("core/route")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Spots = require("@/core/joined_2")("core/spots")
local Travel = require("@/core/joined_2")("core/travel")
local UseKey = require("@/core/joined_2")("core/use_key")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local BUSES = { "bus2", "airbus", "rentalbus" }
local BUS_AWAY = 25.0 -- metres
local NEAR = 90.0 -- metres from a stop at which people and zombies are there
local AT_STOP = 16.0
local SLOW = 1.5 -- metres a second that counts as standing
local GIVE_UP_WAITING = 25.0 -- seconds at a stop, for when somebody cannot get in
local COUGH_FIRST, COUGH_LAST = 26.0, 8.0 -- seconds between coughs, at first and just before they turn
local QUIET_AT_FIRST = 12.0
local TAKES_WITH = 2 -- people the infected one gets when they turn on the bus
local FIGHT_FOR = 60.0 -- seconds without a zombie less, after which they get on all the same
local OFF_TURNS_AFTER = 3.0
local RING = 25.0
local FOR_A_SURVIVOR, FOR_A_KILL, FOR_THE_ONE, FOR_WINNING, WRONG = 300, 50, 500, 1000, 150

local NAMES = {
    cartoony = { "Sunburnt Steve", "Coupon Carol", "Flip Flop Phil", "Aunt Marge", "Bingo Bev", "Karaoke Ken", "Lotion Lou", "Selfie Sue", "Crab Leg Craig", "Yoga Yvonne", "Discount Dan", "Poodle Pam", "Hot Tub Hank", "Smoothie Jo", "Metal Detector Mel", "Barefoot Bill" },
    realistic = { "Steve", "Carol", "Phil", "Marge", "Bev", "Ken", "Lou", "Sue", "Craig", "Yvonne", "Dan", "Pam", "Hank", "Jo", "Mel", "Bill" },
}

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = "Last Bus Out", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

number("bus_stops", "Stops", "After the last one you head for the way out.", "", 4, 1, 8, 1, { 2, 4, 6, 8 })
number("bus_people", "People at each stop", "As long as there are seats.", "", 2, 1, 4, 1, { 1, 2, 3, 4 })
number("bus_distance", "From stop to stop", "", " m", 450, 150, 2500, 50, { 250, 450, 800, 1500 })
number("bus_infected", "Chance that one is infected", "", "%", 75, 0, 100, 5, { 0, 50, 75, 100 })
number("bus_turns", "They turn after", "Counted from when they get on.", " s", 150, 30, 900, 10, { 60, 150, 300, 600 })
number("bus_zombies", "Zombies at a stop", "One more at every next stop.", "", 3, 0, 16, 1, { 0, 3, 6, 10 })
Settings.switch({ tab = "Last Bus Out", key = "bus_route", label = "Show the way", help = "The next stop becomes your destination, by itself. Your own mark comes back after.", default = true })
Settings.switch({ tab = "Last Bus Out", key = "bus_seats", label = "Bus with the most seats", help = "Asks the game which bus that is. Off: always the city bus.", default = true })
Settings.switch({ tab = "Last Bus Out", key = "bus_sit", label = "Passengers sit", help = "On the seats, as the game's own people do in a bus. Off: they stand in the aisle.", default = true, was = false })
Settings.number({ tab = "Last Bus Out", key = "bus_sit_up", label = "Sitting height", help = "Move the people who sit up or down, if they float or sink into the seats.", default = 0, min = -100, max = 100, step = 5, unit = " cm", presets = { -30, -15, 0, 15, 30 } })
Settings.number({ tab = "Last Bus Out", key = "bus_sit_in", label = "Sitting inward", help = "Move the people who sit away from the windows, or closer to them.", default = 0, min = -50, max = 50, step = 5, unit = " cm", presets = { -20, -10, 0, 10, 20 } })
Settings.number({ tab = "Last Bus Out", key = "bus_sit_on", label = "Sitting forward", help = "Move the people who sit to the front or the back, until they fit the seats.", default = 0, min = -100, max = 100, step = 5, unit = " cm", presets = { -40, -20, 0, 20, 40 } })
Settings.switch({ tab = "Last Bus Out", key = "bus_clear", label = "Clear the stop first", help = "People only get on once the zombies at the stop are down.", default = true })
number("bus_clear_range", "Zombies that count", "How far from the bus they still belong to the stop.", " m", 60, 10, 90, 5, { 15, 30, 60, 90 })
Settings.switch({ tab = "Last Bus Out", key = "bus_count", label = "Count the zombies left", help = "On the card at a stop, with an arrow when none is in view.", default = true })
Settings.switch({ tab = "Last Bus Out", key = "bus_words", label = "Cues on screen", help = "Large words: when to fight, when to get back in.", default = true })
Settings.switch({ tab = "Last Bus Out", key = "bus_voice", label = "Spoken cues", help = "The dispatcher says them. As loud as the police radio.", default = true })

local cfg = Settings.values
local marks = Host.new_map_marks()

type Place = { x: number, y: number, z: number, heading: number, mark: number?, ring: number? }

local stop: Place? = nil -- where to go now; the way out when `reached` is all of them
local reached = 0 -- stops you are done with
local called = false -- the people of this stop have been sent for
local boarding_since: number? = nil
local names: { string } = {}
local total = 0 -- people who have been on
local lost, left_behind = 0, 0
local bad: any = nil -- the infected passenger, until they are off
local bad_is = 0 -- which one of all it will be; 0 is nobody
local found_out = "" -- "", "caught" or "turned"
local next_cough = 0.0
local coughs = 0
local wrong = 0
local delivered = 0
local won, spread_out = false, false
local shows_way = false
local stood_since: number? = nil -- at this stop
local left = 0 -- zombies at this stop
local fewest = math.huge -- and the fewest so far, and since when
local fewest_at = 0.0
local said: { [string]: boolean } = {} -- the cues of this stop
local turning: { { ped: string, at: number } } = {}

local rules: { [string]: any } = { hunt_you = true, limit_on = false, lose_radius = 160, car_is_safe = true }
local Mode: any = { rules = rules }

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end

local function unmark()
    if stop ~= nil then
        for _, key in { "mark", "ring" } do
            local id = (stop :: any)[key]
            if id ~= nil then
                marks:remove_blip(id)
            end
        end
        stop = nil
    end
end

local function next_stop(player: string): boolean
    unmark()
    local x, y, z = Game.position(player)
    if x == nil then
        return false
    end
    local last = reached >= cfg.bus_stops
    local sx, sy, sz, heading = Spots.street_away(x, y, z, cfg.bus_distance * (if last then 1.5 else 1))
    if sx == nil then
        return false
    end
    local color = if last then Host.MARK_GOAL else Host.MARK_YELLOW
    stop = { x = sx, y = sy, z = sz, heading = heading, mark = marks:add_coord_blip(sx, sy, sz, { color = color, scale = 1.2 }), ring = marks:add_radius_blip(sx, sy, sz, RING) }
    called, boarding_since, stood_since = false, nil, nil
    left, fewest = 0, math.huge
    Mode.finder = false
    table.clear(said)
    return true
end

-- One of the lines for this moment, once at each stop. What to do is its first sentence.
local function cue(moment: string)
    if said[moment] then
        return
    end
    said[moment] = true
    local line = LINES[moment][math.random(#LINES[moment])]
    local order, rest = string.match(line[2], "^(.-)[.!] (.*)$")
    Cue.show(string.upper(order), rest, cfg.bus_words, if cfg.bus_voice then line[1] else nil)
end

function Mode.goal(): string
    return string.format("%d %s, then drive the people out of the city", cfg.bus_stops, if cfg.bus_stops == 1 then "stop" else "stops")
end

function Mode.start(player: string)
    unmark()
    reached, total, lost, left_behind, wrong, delivered, coughs = 0, 0, 0, 0, 0, 0, 0
    bad, found_out, won, spread_out = nil, "", false, false
    called, boarding_since = false, nil
    table.clear(turning)
    Wave.reset()
    names = table.clone(if Kinds.realistic() then NAMES.realistic else NAMES.cartoony)
    for i = #names, 2, -1 do
        local j = math.random(i)
        names[i], names[j] = names[j], names[i]
    end
    -- Never one of the last to get on: there has to be time to find out.
    local everyone = cfg.bus_stops * cfg.bus_people
    bad_is = if math.random() * 100 < cfg.bus_infected then math.random(math.max(1, everyone - cfg.bus_people)) else 0
    local x, y, z = Game.position(player)
    local bx, by, bz, heading = nil, 0.0, 0.0, 0.0
    if x ~= nil then
        bx, by, bz, heading = Spots.parking(x + BUS_AWAY, y, z, 150)
    end
    if bx == nil or not next_stop(player) then
        Host.log(string.format("no street: at %.0f %.0f %.0f, for %s", x or 0, y, z, if bx == nil then "the bus" else "a stop"))
        Outbreak.finish("No street around here. Try somewhere else", true)
        return
    end
    Ride.open(BUSES, bx, by, bz, heading, cfg.bus_seats)
    Notices.say("Get to the bus on your map. It is the last one out of the city")
end

-- The infected one ------------------------------------------------------------------------------------

local function friends(): any -- in a co-op game; core/roles says how
    return require("@/core/shared_city")("core/roles")
end

local function turn_soon(ped: string)
    table.insert(turning, { ped = ped, at = Game.now + OFF_TURNS_AFTER })
end

-- They turn in their seat.
local function turn_aboard()
    local name = bad.name
    local others = {}
    for _, p in Passengers.aboard() do
        if p ~= bad then
            table.insert(others, p)
        end
    end
    local ped = Passengers.put_off(bad)
    bad, found_out = nil, "turned"
    for _ = 1, math.min(TAKES_WITH, #others) do
        local victim = Passengers.put_off(table.remove(others, math.random(#others)) :: any)
        lost += 1
        if victim ~= nil then
            turn_soon(victim)
        end
    end
    lost += 1
    if ped ~= nil then
        turning[#turning + 1] = { ped = ped, at = Game.now }
    end
    Notices.say(name .. " turned on the bus and took others along")
end

local function cough()
    if bad == nil or bad.state ~= "aboard" then
        return
    end
    local had = (Game.now - bad.since) / cfg.bus_turns
    if had >= 1 then
        turn_aboard()
    elseif Game.now >= next_cough then
        next_cough = Game.now + COUGH_FIRST + (COUGH_LAST - COUGH_FIRST) * had
        coughs += 1
        if bad.ped ~= nil then
            Sounds.at("cough", bad.ped)
        end
        Notices.say(string.format("Somebody coughed %s. %s for the passenger list", Passengers.where(bad), UseKey.name()))
        friends().say(nil, "Somebody coughed " .. Passengers.where(bad))
    end
end

-- Puts someone off the bus. Returns what the list says about it.
local function put_off(p: any): string
    if table.find(Passengers.list, p) == nil then
        return "They are off already"
    elseif Ride.speed() > SLOW then
        return "Stop the bus first"
    end
    local ped = Passengers.put_off(p)
    Shop.close()
    if p == bad then
        bad, found_out = nil, "caught"
        if ped ~= nil then
            turn_soon(ped)
        end
        Events.fire("gain", string.format("+%d  that was the one", FOR_THE_ONE))
        Notices.say(p.name .. " was the infected one. Drive")
    else
        wrong += 1
        if ped ~= nil then
            Game.release(ped)
        end
        Events.fire("gain", string.format("-%d  healthy", WRONG))
        Notices.say(p.name .. " was fine, and is not happy with you")
    end
    return ""
end

-- Friends are the conductors.
Mode.job = "You are the conductor. Listen for coughs. {key} opens the passenger list, and you put the infected one off"
function Mode.friend_does(m: any)
    local items = {}
    for _, p in Passengers.aboard() do
        table.insert(items, { p.name, Passengers.where(p) })
    end
    if #items == 0 then
        friends().say(m.slot, "There is nobody on the bus yet")
    else
        friends().list(m.slot, "Who gets off?", items)
    end
end
function Mode.friend_picks(m: any, _: number, name: string)
    for _, p in Passengers.aboard() do
        if string.gsub(p.name, "[^%w ]", "") == string.gsub(name, "[^%w ]", "") then
            local was_bad = p == bad
            local problem = put_off(p)
            friends().say(nil, if problem ~= "" then problem else string.format("%s put %s off the bus. %s", m.name, p.name, if was_bad then "That was the infected one" else "They were fine"))
            return
        end
    end
    friends().say(m.slot, "They are off already")
end

local function open_list()
    local items = {}
    for _, p in Passengers.aboard() do
        table.insert(items, { name = p.name, help = "Put them off the bus. They sit " .. Passengers.where(p) .. ". You only get to be right once.", passenger = p })
    end
    if #items == 0 then
        Notices.say("There is nobody on the bus yet")
        return
    end
    local shown = Shop.open({
        title = "Who gets off?",
        items = items,
        price = function(item)
            return Passengers.where(item.passenger)
        end,
        buy = function(item)
            return put_off(item.passenger)
        end,
    })
    if not shown then
        Notices.say("This VISE cannot show the list")
    end
end

-- The way there ----------------------------------------------------------------------------------------

local function call_people()
    called = true
    local at = stop :: Place
    for i = 1, cfg.bus_people do
        local which = reached * cfg.bus_people + i
        local p = Passengers.add(names[(which - 1) % #names + 1], at.x, at.y, at.z)
        if which == bad_is then
            bad = p
        end
    end
end

local function leave_stop(player: string)
    for _, p in table.clone(Passengers.list) do -- whoever is still outside
        if p.state ~= "aboard" then
            if p == bad then
                bad = nil
            end
            left_behind += 1
            local ped = Passengers.put_off(p)
            if ped ~= nil then
                Game.release(ped)
            end
        end
    end
    reached += 1
    if not next_stop(player) then
        reached -= 1
        Outbreak.finish("There is no road from here", true)
        return
    end
    if reached >= cfg.bus_stops then
        cue("last")
    elseif not Ride.is_in(player) then
        cue("go")
    end
    if reached >= cfg.bus_stops then
        Notices.say("That was the last stop. Get everybody out of the city")
    else
        Notices.say(string.format("%s. %d %s to go", if #Passengers.aboard() > 0 then "All aboard" else "Nobody got on", cfg.bus_stops - reached, if cfg.bus_stops - reached == 1 then "stop" else "stops"))
    end
end

local function arrive()
    delivered = #Passengers.aboard()
    if bad ~= nil and bad.state == "aboard" then
        spread_out = true
        Outbreak.finish(bad.name .. " was infected, and now the next city has it too")
    elseif delivered == 0 then
        Outbreak.finish("You made it out, with an empty bus")
    else
        won = true
        Outbreak.finish(string.format("You got %d of them out", delivered))
    end
end

-- The living ones around the bus, and those on their way. People get on by this number, and the card shows it.
local function zombies_left(x: number, y: number): number
    local n = Wave.on_the_way()
    for _, z in Zombies.list do
        local zx, zy = Game.position(z.ped)
        if zx ~= nil and not Game.dead(z.ped) and Game.distance(zx, zy, 0, x, y, 0) < cfg.bus_clear_range then
            n += 1
        end
    end
    return n
end

function Mode.thought(player: string)
    if Game.dead(player) then
        Outbreak.finish("Nobody else can drive this thing")
        return
    elseif Ride.is_wrecked() then
        Outbreak.finish("The bus is done for, and there is no other")
        return
    end
    for i = #turning, 1, -1 do
        local t = turning[i]
        if Game.now >= t.at then
            table.remove(turning, i)
            if Game.exists(t.ped) and not Game.dead(t.ped) and not Zombies.is_zombie(t.ped) then
                Zombies.turn(t.ped)
            end
        end
    end
    cough()
    local at = stop
    local x, y = Game.position(player)
    if at == nil or x == nil then
        return
    end
    local away = Game.distance(x, y, 0, at.x, at.y, 0)
    local bus = Ride.vehicle
    local bx, by = nil, 0.0
    if bus ~= nil and Game.exists(bus) then
        bx, by = Game.position(bus)
    end
    local stands = bx ~= nil and Game.distance(bx, by, 0, at.x, at.y, 0) <= AT_STOP and Ride.speed() <= SLOW
    local last = reached >= cfg.bus_stops
    if away > NEAR then
        return
    end
    if not last then
        if not called then
            call_people()
        end
        if Ride.is_in(player) and not stands then
            cue("ahead")
        end
        if cfg.bus_zombies > 0 and not (stands and cfg.bus_clear) then -- no new ones while you clear it
            Wave.tick(player, math.min(Zombies.crowd(cfg.bus_zombies + reached), cfg.max_zombies), 3.0)
        end
    end
    if not stands then
        return
    end
    if last then
        if Ride.is_in(player) then
            arrive()
        end
        return
    end
    -- You can be next to the bus here: they get on by themselves.
    stood_since = stood_since or Game.now
    left = zombies_left(bx :: number, by)
    Mode.finder = cfg.bus_count and left > 0
    if left < fewest then
        if left == 1 and fewest ~= math.huge and boarding_since == nil and cfg.bus_count then
            Notices.say("One zombie left at this stop")
        end
        fewest, fewest_at = left, Game.now
        Host.log(string.format("stop %d: %d zombies left", reached + 1, left))
    end
    if left > 0 then
        cue("fight")
        if cfg.bus_clear and boarding_since == nil then
            if Game.now - fewest_at < FIGHT_FOR then
                return
            end
            Host.log("stop: they get on all the same")
        end
    end
    if boarding_since == nil then
        cue(if left == 0 and said.fight then "clear" else "board")
    end
    boarding_since = boarding_since or Game.now
    local busy, no_seat = Passengers.board()
    if busy == 0 or Game.now - (boarding_since :: number) > GIVE_UP_WAITING then
        if no_seat > 0 then
            Notices.say("The bus is full")
        end
        leave_stop(player)
    end
end

Events.on("got_on", function(p)
    if not running() then
        return
    end
    total += 1
    Events.fire("gain", p.name .. " got on")
    if p == bad then
        next_cough = Game.now + QUIET_AT_FIRST
    end
end)
Events.on("got_ride", function()
    if running() then
        Notices.say("Drive to the stop on your map and wait there. Listen for coughs")
    end
end)
Events.on("tick", function()
    marks:tick()
    local at = stop
    if running() and cfg.bus_route and at ~= nil and Ride.vehicle ~= nil then
        Route.to(at.x, at.y, at.z)
    elseif shows_way then
        Route.clear()
    end
    shows_way = running() and at ~= nil
    if running() and UseKey.pressed() then
        open_list()
    end
end)
Events.on("unload", function()
    Route.clear()
    marks:cleanup()
end)

function Mode.stop()
    unmark()
    Route.clear()
    Shop.close()
    Cue.clear()
    bad = nil
    table.clear(turning)
    Wave.reset()
end

function Mode.status(): string
    return string.format("%d of %d stops, %d on board", reached, cfg.bus_stops, #Passengers.aboard())
end

-- Which way the stop is, seen from the way you or the bus are facing. For when the map does not show it.
local function side(player: string, dx: number, dy: number): string
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", if Ride.is_in(player) then Ride.vehicle else player)
    if type(heading) ~= "number" then
        return ""
    end
    local ahead = dy * math.cos(heading) - dx * math.sin(heading)
    local right = dx * math.cos(heading) + dy * math.sin(heading)
    if math.abs(right) <= math.abs(ahead) then
        return if ahead >= 0 then " ahead" else " behind"
    end
    return if right > 0 then " right" else " left"
end

function Mode.card(): any
    local at = stop
    local where = "-"
    if at ~= nil then
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        local x, y = Game.position(player)
        if x ~= nil then
            local away = Game.distance(x, y, 0, at.x, at.y, 0)
            where = string.format("%d m%s", away, if away > NEAR then side(player, at.x - x, at.y - y) else "")
        end
    end
    if Ride.vehicle == nil then -- first to the bus
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        local x, y = Game.position(player)
        local bx, by = Ride.where()
        where = if x ~= nil and bx ~= nil then string.format("%d m", Game.distance(x, y, 0, bx, by, 0)) else "-"
    end
    local last = reached >= cfg.bus_stops
    local counts = cfg.bus_count and stood_since ~= nil and not last
    return {
        title = if Ride.vehicle == nil then Ride.todo("the bus") elseif boarding_since ~= nil then "Wait for them" elseif stood_since ~= nil and said.fight then "Clear the stop" elseif last then "Get them out" else "Next stop",
        stats = {
            if counts then { "Zombies left", left } else { if Ride.vehicle == nil then "To the bus" elseif last then "Way out" else "Next stop", where },
            { "On board", #Passengers.aboard() },
            { "Stops", string.format("%d of %d", reached, cfg.bus_stops) },
            { "Coughs", coughs },
        },
    }
end

local function score(): number
    local points = Score.extra + delivered * FOR_A_SURVIVOR * (if spread_out then 0 else 1) + Score.kills * FOR_A_KILL - wrong * WRONG
    return math.max(0, points + (if found_out == "caught" then FOR_THE_ONE else 0) + (if won then FOR_WINNING else 0))
end

function Mode.result(): any
    local best, beaten = Score.best("best_last_bus", score())
    if won then
        Score.did("won_last_bus")
    end
    local infected = if found_out == "caught" then "you got them" elseif found_out == "turned" then "turned on board" elseif spread_out then "got through" elseif won then "nobody" else "never found out"
    return {
        title = if won then "Last bus out" elseif spread_out then "So close" else "End of the line",
        line = if won then "Next stop: fresh air" elseif spread_out then "You brought it along" else "The bus stops here",
        stats = {
            { "Score", score() },
            { "Got out", delivered },
            { "Picked up", string.format("%d of %d", total, total + left_behind) },
            { "Lost on the way", lost },
            { "The infected one", infected },
            { "Put off by mistake", wrong },
            { "Your kills", Score.kills },
            { "Time", Score.time() },
        },
        best = tostring(best),
        new_best = beaten,
    }
end

-- What the test runs can jump to; see core/trial.luau.
local GET_IN = 80 -- tries, so 20 seconds, for the people at the stop to get on

-- Makes sure that somebody on the bus is infected. Returns why that cannot be, once it is no use to wait.
local function someone_bad(try: number): (boolean, string?)
    if bad == nil or bad.state ~= "aboard" then
        local aboard = Passengers.aboard()
        if #aboard == 0 then
            return false, if try > GET_IN then "Nobody is on the bus yet. Do the next stop first" else nil
        end
        bad = aboard[math.random(#aboard)]
        bad.since = Game.now
    end
    return true, nil
end

local function drive_there(player: string)
    local at = stop :: Place
    Travel.to(player, at.x, at.y, at.z, at.heading)
end

Mode.trial = {
    settings = { bus_stops = 3, bus_people = 3, bus_distance = 250, bus_infected = 100, bus_turns = 300, bus_zombies = 1 },
    steps = {
        {
            name = "The bus",
            have = function()
                return Ride.vehicle ~= nil
            end,
            run = function(player, try)
                local x, y, z, heading = Ride.door()
                if try == 1 and x ~= nil then
                    Travel.to(player, x, y, z, heading)
                end
                return try > 1 or x == nil
            end,
        },
        {
            name = "The next stop",
            run = function(player, try)
                if not Ride.is_in(player) then
                    return false, "Get in the bus first"
                elseif reached >= cfg.bus_stops then
                    return false, "That was the last stop"
                elseif try == 1 then
                    drive_there(player)
                    return false
                end
                return called
            end,
        },
        {
            name = "Somebody coughs",
            run = function(_, try)
                local ready, problem = someone_bad(try)
                if ready then
                    next_cough = Game.now
                end
                return ready, problem
            end,
        },
        {
            name = "The infected one turns",
            run = function(_, try)
                local ready, problem = someone_bad(try)
                if ready then
                    bad.since = Game.now - cfg.bus_turns
                end
                return ready, problem
            end,
        },
        {
            name = "The way out of the city",
            run = function(player, try)
                if not Ride.is_in(player) then
                    return false, "Get in the bus first"
                elseif try == 1 then
                    reached = cfg.bus_stops
                    if not next_stop(player) then
                        return false, "There is no road from here"
                    end
                    drive_there(player)
                    return false
                end
                return true
            end,
        },
    },
    win = function()
        won, delivered = true, math.max(1, #Passengers.aboard())
        Outbreak.finish(string.format("You got %d of them out", delivered))
    end,
    lose = function()
        Outbreak.finish("The bus is done for, and there is no other")
    end,
}

return Mode
end

parts["modes/zombie"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- You are the zombie. The air is killing you, a little faster every minute, and only biting people and cans
-- of Vice Breeze keep you going. Last long enough and you evolve: a second wind, and a power of your own. Your horde
-- wins when it owns most of a district.

local Events = require("@/core/joined_base")("core/events")
local Fear = require("@/core/joined")("core/fear")
local Game = require("@/core/joined_base")("core/game")
local Goal = require("@/core/joined")("core/goal")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Land = require("@/core/joined_screens")("core/land")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Kinds = require("@/core/joined_base")("core/kinds")
local Pickups = require("@/core/joined_2")("core/pickups")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")

local KEEPS = 0.8 -- metres further than your reach, at which the button moves on to somebody else
local EAGER = 0.7 -- seconds a press still counts for, while you or they are only just too far away
local LOOK_EVERY = 0.2
local LAND_EVERY = 0.5
local REST = 0.4 -- seconds from one bite to the next
local WARN_AT = 10.0 -- seconds of air left
local WIND_EVERY = 60.0
local CANS = 3 -- lying about at once
local CAN_NEAR, CAN_FAR = 45.0, 110.0
local CAN_IN_TEST = 15.0
local CAN_LOST = 200.0 -- metres; one left this far behind turns up somewhere nearer
local CAN_AFTER = 8.0 -- seconds before another one turns up
local CAN = "prop_am_energy_blackdragon_can_01a"
local SETTLED = 3 -- seconds in another district until that is the one to win
local FASTER = 1.15 -- how much quicker you are once you have evolved
local DRESS_AT = 2.5 -- seconds; by then the hats have loaded
local DOWN_MS = 2500
local FOR_A_BITE, FOR_THE_HORDE, FOR_A_CAN, FOR_EVOLVING, FOR_A_SECOND, FOR_LAND = 100, 50, 50, 500, 2, 5

local STOPPED = 1.0 -- metres a second; by then you can get out
local ASK_EVERY = 3.0 -- seconds between tries to get you out
local JOKE_EVERY = 5.0
local GET_IN_KEY, GET_IN_BUTTON = "F", "Y"
local NO_DOORS = { "You forgot how doors work", "Brains, yes. Driving licence, no", "The handle defeats you", "Zombies walk" }

local TAB = "Your zombie"

local function seconds(key: string, label: string, help: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = TAB, key = key, label = label, help = help, unit = " s", default = default, min = min, max = max, step = step, presets = presets })
end
local function percent(key: string, label: string, help: string, default: number, presets: { number }, from: number?, to: number?)
    Settings.number({ tab = TAB, key = key, label = label, help = help, unit = "%", default = default, min = from or 0, max = to or 100, step = 5, presets = presets })
end

percent("you_win", "Win with", "How much of a district your horde has to own. After that you can play on. 0 is never.", 75, { 0, 25, 50, 75, 100 })
seconds("you_air", "Your air", "What you start with, and the most you can hold.", 60, 20, 300, 5, { 30, 45, 60, 90, 120 })
seconds("you_bite_air", "Air from a bite", "What biting somebody gives you.", 12, 0, 60, 1, { 5, 8, 12, 20, 30 })
seconds("you_horde_air", "Air from your horde", "What you get when a zombie you made bites somebody, or your power kills.", 4, 0, 30, 1, { 0, 2, 4, 8 })
seconds("you_can_air", "Air from a can", "Vice Breeze cans have a mark on the map.", 30, 5, 120, 5, { 15, 30, 60 })
percent("you_wind", "Wind picks up", "How much faster you run out, added every minute.", 20, { 0, 10, 20, 30, 50 })
percent("you_heal", "Health from a bite", "How much of your health it gives back.", 30, { 0, 15, 30, 50, 100 })
percent("you_turn", "Chance your victims turn", "Those who do hunt for you.", 60, { 0, 20, 40, 60, 100 })
seconds("you_evolve", "You evolve after", "0 means never.", 120, 0, 600, 10, { 0, 60, 120, 180, 300 })
seconds("you_power_rest", "Rest between your powers", "", 10, 0, 60, 5, { 0, 5, 10, 20, 30 })
Settings.choice({ tab = TAB, key = "you_kind", label = "You evolve into", help = "It decides which power you get.", default = Kinds.ANY, options = Kinds.names() })
Settings.switch({ tab = TAB, key = "you_wanted", label = "Police hunt you", help = "Off keeps your wanted level at nothing in this mode.", default = true })

percent("you_speed", "How fast you run", "Compared with normal. People run too once they see you.", 110, { 100, 110, 125, 150 }, 80, 150)
Settings.number({ tab = TAB, key = "you_reach", label = "How far you can reach", help = "How close you have to be to bite somebody.", unit = " m", default = 3, min = 1.5, max = 5, step = 0.5, presets = { 2, 2.5, 3, 4 } })
Settings.switch({ tab = TAB, key = "you_drive", label = "Zombies can drive", help = "Off keeps you out of cars, bikes and everything else while you are one.", default = false })

Settings.choice({ tab = "Keys", key = "bite_key", label = "Bite", help = "When you are the zombie. The button that shows on people does the same.", default = "E", options = { "E", "F", "G", "Q", "LMB", "MOUSE4", "NUMPAD4" } })
Settings.choice({ tab = "Keys", key = "power_key", label = "Your power", help = "When you are the zombie and have evolved.", default = "T", options = { "T", "B", "X", "Z", "CAPSLOCK", "MOUSE5", "NUMPAD6" } })
Settings.choice({ tab = "Keys", key = "power_button", label = "Your power, controller", help = "When you are the zombie and have evolved.", default = "DPAD_LEFT", options = { "DPAD_LEFT", "DPAD_RIGHT", "DPAD_UP", "DPAD_DOWN", "LB", "RB" } })

local cfg = Settings.values

local you: Zombies.Zombie? = nil
local had_stars = false -- before this game
local save: number? = nil -- the story save it began in
local began = 0.0
local winds = 0 -- how often it has picked up
local bitten, fed, cans = 0, 0, 0
local squares = 0 -- of land won in this game
local on_own_land = false
local next_land = 0.0
local power: string? = nil -- what yours is called
local power_at = 0.0
local target: string? = nil
local wants_until = 0.0 -- you pressed the button and nobody was close enough yet
local prompt: number? = nil
local biting: string? = nil
local own_bite = false -- the "bitten" that is about to come is from your own teeth
local next_look = 0.0
local bite_at = 0.0
local can_at = 0.0
local warned = false
local ask_at, joke_at = 0.0, 0.0
local jokes = 0
local lying: { Pickups.Pickup } = {}
local dressed = false -- the silly hat has been asked for
local ending, ending_line = "", ""
local marks = Host.new_map_marks()
local aim: { name: string, x: number, y: number, inside: boolean, mark: number? }? = nil -- the district to win
local won_name = ""
local next_aim = 0.0
local elsewhere = 0 -- looks in a row in which you were in another district

local Mode: any = { alone = true, guest = nil } -- `guest`: a quest has started it for its own ends

local function air_left(z: Zombies.Zombie): number
    return math.max(0, Zombies.lifespan(z) - z.breathed)
end

local function breathe_in(z: Zombies.Zombie, air: number, why: string)
    z.breathed = math.max(0, z.breathed - air)
    if air > 0 then
        Events.fire("gain", string.format("+%d s  %s", air, why))
    end
end

local function forget_target()
    if prompt ~= nil then
        Host.remove_prompt(prompt)
        prompt = nil
    end
    target = nil
end

-- Biting ------------------------------------------------------------------------------------------

local function friends(): any -- in a co-op game; core/roles says how
    return require("@/core/shared_city")("core/roles")
end

local function can_bite(ped: string, player: string): boolean
    return Game.exists(ped) and not Game.dead(ped) and not Zombies.is_zombie(ped) and not Game.in_vehicle(ped) and Grab.can_hold(ped, player)
end

local function look_for_target(player: string)
    local x, y, z = Game.position(player)
    if x == nil or Game.in_vehicle(player) then
        forget_target()
        return
    end
    local best, best_distance = nil, cfg.you_reach
    for _, ped in Zombies.people() do
        if can_bite(ped, player) then
            local tx, ty, tz = Game.position(ped)
            if tx ~= nil then
                local d = Game.distance(x, y, z, tx, ty, tz)
                if ped == target and d <= cfg.you_reach + KEEPS then
                    best = ped
                    break
                elseif d < best_distance then
                    best, best_distance = ped, d
                end
            end
        end
    end
    if best == target and (best == nil or prompt == nil or Host.prompt_exists(prompt)) then
        return
    end
    forget_target()
    target = best
    if best ~= nil then
        prompt = Host.new_prompt(best, "BITE")
    end
end

local function heal(player: string)
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
    if type(most) == "number" and type(now) == "number" and now > 0 and now < most then
        Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, math.min(most, now + math.ceil(most * cfg.you_heal / 100)), Game.NOBODY, false, false)
    end
end

local function bite(z: Zombies.Zombie)
    local ped = target :: string
    forget_target()
    if not can_bite(ped, z.ped) then
        return
    end
    biting = ped
    Grab.start(z.ped, ped, false, 1, function()
        Sounds.at("bite", z.ped)
        Events.fire("teeth", z, ped)
        Fear.saw_a_bite(z.ped)
    end, function()
        if you ~= z or not Game.exists(ped) then
            return
        end
        bitten += 1
        breathe_in(z, cfg.you_bite_air, "bite")
        Events.fire("team_bit", 0)
        heal(z.ped)
        own_bite = true
        Zombies.finish_off(z, ped, if Mode.guest then 100 else cfg.you_turn)
        own_bite = false
    end, true)
    Events.fire("grabbed", z, ped)
end

-- Friends are of your horde: they bite for it, and its zombies leave them alone.
Mode.job, Mode.friend_calm = "You are of the horde, and the air kills you too. Press {key} next to somebody to bite: air for you, land for all", true
local friend_bit: { [number]: number } = {}
local function horde(): any
    return require("@/core/joined_missions")("core/horde")
end
function Mode.friend(m: any)
    local z = you
    if z ~= nil and not Mode.guest then
        horde().friend(m, if Goal.holding() then 0 else z.air_use * (1 + winds * cfg.you_wind / 100) * (if Land.owns(m.x, m.y) then 1 - cfg.land_air / 100 else 1), false)
    end
end
function Mode.friend_does(m: any)
    local z = you
    if z == nil or not Game.exists(z.ped) or Game.now < (friend_bit[m.slot] or 0) then
        return
    end
    local best, least = nil, cfg.you_reach + 1
    for _, ped in Zombies.people() do
        local x, y, height = nil, 0.0, 0.0
        if Game.exists(ped) and not Game.dead(ped) and not Zombies.is_zombie(ped) and not Game.in_vehicle(ped) and ped ~= target and ped ~= biting then
            x, y, height = Game.position(ped)
        end
        local away = if x == nil then math.huge else Game.distance(x, y, height, m.x, m.y, m.z)
        if away < least then
            best, least = ped, away
        end
    end
    if best == nil then
        friends().say(m.slot, "Nobody is close enough to bite")
        return
    end
    friend_bit[m.slot] = Game.now + REST + 1
    Sounds.at("bite", best)
    bitten += 1
    if horde().on then
        horde().feed(m.slot, cfg.you_bite_air)
        friends().say(m.slot, string.format("+%d s of air", cfg.you_bite_air))
    else
        breathe_in(z, cfg.you_bite_air, "bite, " .. m.name)
    end
    Events.fire("team_bit", m.slot)
    own_bite = true
    Zombies.finish_off(z, best, cfg.you_turn)
    own_bite = false
end

local function drop_aim()
    if aim ~= nil and aim.mark ~= nil then
        marks:remove_blip(aim.mark)
    end
    aim = nil
end

-- For a card: whole numbers, and never the goal before it is reached.
local function percent_of(name: string): string
    return Land.words(Land.percent(name))
end

local function take_the_win()
    ending, ending_line = "You win!", string.format("%s of %s is yours", percent_of(won_name), won_name)
    Outbreak.finish(string.format("Your horde rules %s", won_name))
end

local function win(name: string)
    if Goal.won or cfg.you_win <= 0 then
        return
    end
    won_name = name
    drop_aim()
    local won, all = Land.districts(cfg.you_win)
    Goal.win("won_zombie", string.format("%s is yours. That is %d of %d districts", name, won, all), take_the_win)
end

-- Which district it is about: the one you are in, or the closest one that is not won yet.
local function look_for_aim(player: string)
    if Goal.won or cfg.you_win <= 0 or not Land.on() or not Land.ready() then
        return
    end
    local x, y, height = Game.position(player)
    if x == nil then
        return
    end
    if aim ~= nil and Land.percent(aim.name) >= cfg.you_win then
        win(aim.name) -- bites next door reached into it
        return
    end
    local name, _, ax, ay, inside = Land.aim(x, y, cfg.you_win)
    if aim ~= nil and (not inside or (name ~= aim.name and elsewhere < SETTLED)) then
        elsewhere = if inside then elsewhere + 1 else 0
        name, ax, ay, inside = aim.name, aim.x, aim.y, false -- you are only passing through
    end
    if name == nil then
        drop_aim()
        return
    elseif aim ~= nil and aim.name == name and aim.inside == inside then
        if inside then
            elsewhere = 0
        end
        return
    end
    local new = aim == nil or aim.name ~= name
    drop_aim()
    aim = { name = name, x = ax, y = ay, inside = inside, mark = if inside then nil else marks:add_coord_blip(ax, ay, height, { color = Host.MARK_YELLOW, scale = 1.2 }) }
    if new then
        Host.log(string.format("goal: %s, %.0f%% of it is yours, %s", name, Land.percent(name), if inside then "you are in it" else "it is marked"))
        Notices.say(if inside then string.format("Own %d%% of %s to win. Every bite claims land", cfg.you_win, name) else string.format("The closest district to win is %s. It is on your map", name))
    end
end

local function claim(victim: string)
    local x, y = nil, 0.0
    if Game.exists(victim) then
        x, y = Game.position(victim)
    end
    if x == nil then
        return
    end
    local here, before = Land.district(x, y)
    local new = Land.claim(x, y)
    if here ~= nil and before < cfg.you_win and Land.percent(here) >= cfg.you_win then
        win(here)
    end
    if new > 0 then
        squares += new
        Events.fire("gain", string.format("+%d  land", new * FOR_LAND))
    end
end

Events.on("bitten", function(_, victim)
    local z = you
    if z ~= nil and Land.on() then
        claim(victim)
    end
    if z ~= nil and not own_bite then
        fed += 1
        breathe_in(z, cfg.you_horde_air, "horde")
        horde().feed_all(cfg.you_horde_air)
    end
end)

-- Vice Breeze ---------------------------------------------------------------------------------------

local function take_can(can: Pickups.Pickup): boolean
    local z = you
    if z == nil then
        return false
    end
    table.remove(lying, table.find(lying, can))
    cans += 1
    can_at = Game.now + CAN_AFTER
    breathe_in(z, cfg.you_can_air, "Vice Breeze")
    horde().feed_all(cfg.you_can_air)
    Sounds.at("glug", z.ped)
    return true
end

local function lay_can(x: number, y: number, z: number)
    table.insert(lying, Pickups.add({ x = x, y = y, z = z, model = CAN, color = Look.BREATH_DEEP, on_take = take_can }))
end

local function put_cans(player: string)
    local x, y = Game.position(player)
    if x == nil then
        return
    end
    for i = #lying, 1, -1 do
        if Game.distance(x, y, 0, lying[i].x, lying[i].y, 0) > CAN_LOST then
            Pickups.remove(table.remove(lying, i) :: Pickups.Pickup)
        end
    end
    if #lying >= CANS or Game.now < can_at then
        return
    end
    can_at = Game.now + 1.0
    local cx, cy, cz = Spots.near(player, CAN_NEAR + math.random() * (CAN_FAR - CAN_NEAR), false)
    if cx ~= nil then
        lay_can(cx, cy, cz)
    end
end

-- Evolving -------------------------------------------------------------------------------------------

local function evolve(z: Zombies.Zombie)
    z.evolved = true
    z.kind = Kinds.called(cfg.you_kind) or Kinds.pick()
    z.breathed = 0
    horde().feed_all(cfg.you_air)
    z.speed = FASTER * (if z.kind ~= nil then z.kind.speed else 1)
    warned = false
    Zombies.stats.evolved += 1
    Score.did("evolved_yourself")
    power_at = Game.now
    power = if z.kind ~= nil then z.kind.power else nil
    Events.fire("no_body", z) -- you keep your own
    local x, y, height = Game.position(z.ped)
    if x ~= nil then
        for i = 1, 12 do
            local turn = i / 12 * math.pi * 2
            Puffs.add({ x = x, y = y, z = height + 0.3, vx = math.cos(turn) * 4, vy = math.sin(turn) * 4, vz = 0.5, life = 1.2, size = 1.1, thick = 0.9, color = Look.BREATH_DEEP })
        end
    end
    local who = if z.kind == nil then "You have evolved" else string.format("You are %s now", z.kind.name)
    Notices.say(string.format("Second wind! %s%s", who, if power ~= nil then string.format(". Press %s for your power", if require("@/core/joined_2")("core/use_key").on_pad() then require("@/core/joined_2")("core/use_key").button(cfg.power_button) else cfg.power_key) else ""))
end

local function use_power(z: Zombies.Zombie)
    if power == nil or Grab.is_holding(z.ped) or Game.in_vehicle(z.ped) then
        return
    end
    if Game.now < power_at then
        Notices.say(string.format("Your power is back in %d s", math.ceil(power_at - Game.now)))
        return
    end
    power_at = Game.now + cfg.you_power_rest
    Events.fire("use_power", z)
end

-- Cars ----------------------------------------------------------------------------------------------------

-- Zombies do not drive. This lasts for one frame at a time, so you can get in again the moment you are not one any more.
local function keep_out_of_cars(z: Zombies.Zombie)
    if Game.in_vehicle(z.ped) then
        local vehicle = Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", z.ped, false)
        if Game.now < ask_at or type(vehicle) ~= "string" or not Game.exists(vehicle) then
            return
        end
        local speed = Game.call("ENTITY::GET_ENTITY_SPEED", "h->f32", vehicle)
        if type(speed) == "number" and speed < STOPPED and Game.call("ENTITY::IS_ENTITY_IN_AIR", "h->b", vehicle) ~= true then
            ask_at = Game.now + ASK_EVERY
            Game.call("TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", z.ped, 0, 0)
        elseif Game.now >= joke_at then
            joke_at = Game.now + JOKE_EVERY * 2
            Notices.say("Zombies can't drive. Stop, and you get out")
        end
        return
    end
    Game.call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, Host.hash("INPUT_ENTER"), true)
    if (Host.key_pressed(GET_IN_KEY) or Host.button_pressed(GET_IN_BUTTON)) and Game.now >= joke_at and cfg.bite_key ~= GET_IN_KEY then
        joke_at = Game.now + JOKE_EVERY
        jokes = jokes % #NO_DOORS + 1
        Notices.say(NO_DOORS[jokes])
    end
end

-- The mode ---------------------------------------------------------------------------------------------

local function stars(player: string): number
    return Game.call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", player) or 0
end

function Mode.start(player: string)
    had_stars, save = stars(player) > 0, Host.save_number()
    you = Zombies.become(player, cfg.you_air)
    began = Game.now
    Fear.start()
    ask_at, joke_at, jokes = 0.0, 0.0, 0
    winds = 0
    bitten, fed, cans, squares = 0, 0, 0, 0
    on_own_land, next_land = false, 0.0
    if not Mode.guest then
        Land.start(Score.practice)
        horde().begin(cfg.you_air)
    end
    power = nil
    biting = nil
    warned = false
    wants_until, next_look, bite_at, can_at = 0.0, 0.0, 0.0, Game.now + 2.0
    dressed = false
    ending, ending_line = "You gave up", "You ended it yourself"
    drop_aim()
    won_name, next_aim = "", Game.now + 7.0
    Notices.say("The air is killing you. Bite people to stay alive")
end

local function over(title: string, line: string, reason: string)
    ending, ending_line = title, line
    Outbreak.finish(reason)
end

function Mode.scanned(player: string)
    if not dressed and you ~= nil and you.age >= DRESS_AT then
        dressed = true
        Events.fire("became", you)
    end
    put_cans(player)
end

function Mode.goal(): string
    return if cfg.land and cfg.you_win > 0 then string.format("Own %d%% of a district. Every bite claims land", cfg.you_win) else "Nobody wins this. See how long you last"
end

function Mode.thought(player: string)
    local z = you
    if z == nil then
        return
    end
    if player ~= z.ped then
        over("Out of your body", "Somebody else has it now", "You are somebody else now")
        return
    elseif Game.dead(player) then
        over("They got you", "Zombies are not popular", string.format("They got you after %s", Score.time()))
        return
    elseif not Mode.guest and (air_left(z) <= 0 or horde().rests()) and horde().catches(player, z) then
        return
    elseif air_left(z) <= 0 then
        local ped = z.ped
        over("The air got you", "Fresh air is bad for you", string.format("You ran out of air after %s", Score.time()))
        Game.knock_over(ped, DOWN_MS)
        return
    end
    if Game.now >= next_aim then
        next_aim = Game.now + 1.0
        look_for_aim(player)
    end
    local minutes = math.floor((Game.now - began) / WIND_EVERY)
    if minutes > winds then
        winds = minutes
        if cfg.you_wind > 0 then
            Notices.say("The wind picks up. You run out of air faster")
        end
    end
    local low = air_left(z) <= WARN_AT
    if low and not warned then
        Notices.say("You can hardly breathe. Bite somebody!")
    end
    warned = low
    if not z.evolved and cfg.you_evolve > 0 and Game.now - began >= cfg.you_evolve then
        evolve(z)
    end
    if not cfg.you_wanted and (Game.call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", player) or 0) > 0 then
        Game.call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", player)
    end
end

Events.on("tick", function(step)
    local z = you
    if z == nil or not Game.exists(z.ped) or Game.dead(z.ped) then
        return
    end
    marks:tick()
    z.age += step
    Land.tick(z.ped)
    if Game.now >= next_land then
        next_land = Game.now + LAND_EVERY
        local x, y = Game.position(z.ped)
        on_own_land = x ~= nil and Land.owns(x, y)
    end
    local lies = horde().rests()
    z.breathed += (if lies or Goal.holding() then 0 else step) * z.air_use * (1 + winds * cfg.you_wind / 100) * (if on_own_land then 1 - cfg.land_air / 100 else 1)
    local speed = (if z.evolved then z.speed else 1) * cfg.you_speed / 100
    if speed ~= 1 and not Game.in_vehicle(z.ped) then
        Game.call("PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", z.ped, speed) -- the game forgets this every frame
    end
    Fear.tick(z.ped)
    if lies then
        forget_target()
        return
    end
    if not cfg.you_drive then
        keep_out_of_cars(z)
    end
    if biting ~= nil then
        if Grab.is_holding(z.ped) then
            return
        end
        biting = nil
        bite_at = Game.now + REST
        next_look = bite_at
        Game.call("TASK::CLEAR_PED_TASKS", "h,b->", z.ped, false) -- you can walk again
    end
    if Game.now < z.still_until then -- busy with your power
        forget_target()
        return
    end
    if Host.key_pressed(cfg.bite_key) then
        wants_until = Game.now + EAGER
    end
    local eager = Game.now < wants_until
    if Game.now >= next_look or (eager and target == nil) then
        next_look = Game.now + LOOK_EVERY
        look_for_target(z.ped)
    end
    local pressed = prompt ~= nil and Host.prompt_pressed(prompt)
    if (eager or pressed) and target ~= nil and Game.now >= bite_at then
        wants_until = 0.0
        bite(z)
    elseif Host.key_pressed(cfg.power_key) or Host.button_pressed(cfg.power_button) then
        use_power(z)
    end
end)

function Mode.stop()
    -- The police were after a zombie, and that is not you any more.
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if you ~= nil and not had_stars and Host.save_number() == save and Game.exists(player) and stars(player) > 0 then
        Game.call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", player)
        Host.log("the police forget what you did as a zombie")
    end
    forget_target()
    if biting ~= nil and you ~= nil and Game.exists(you.ped) then
        Game.call("TASK::CLEAR_PED_TASKS", "h,b->", you.ped, false)
    end
    biting = nil
    you = nil
    Fear.clear()
    if not Mode.guest then
        horde().stop()
        Land.stop()
    end
    drop_aim()
    table.clear(lying) -- the pickups clear themselves away
end
Events.on("unload", function()
    Mode.stop()
    marks:cleanup()
end)

local function score(): number
    local evolved = if you ~= nil and you.evolved then FOR_EVOLVING else 0
    return bitten * FOR_A_BITE + fed * FOR_THE_HORDE + cans * FOR_A_CAN + evolved + squares * FOR_LAND + math.floor(Game.now - began) * FOR_A_SECOND
end

-- The district to win and how much of it is yours. After that the one you are in, or all of Leonida out in the wild.
local function land_line(): any
    if aim ~= nil then
        return { aim.name, string.format("%s of %d%%", percent_of(aim.name), cfg.you_win), if on_own_land then Look.GOOD_ON_CARD else nil }
    end
    local x, y = nil, 0.0
    if you ~= nil and Game.exists(you.ped) then
        x, y = Game.position(you.ped)
    end
    local name, percent = nil, 0
    if x ~= nil then
        name, percent = Land.district(x, y)
    end
    if name == nil then
        return { "Leonida", Land.words(Land.share()) }
    end
    return { name, Land.words(percent), if on_own_land then Look.GOOD_ON_CARD else nil }
end

function Mode.card(): any
    local z = you
    return {
        title = if z ~= nil and z.kind ~= nil then z.kind.name else "Zombie you",
        stats = {
            { "Air left", if z ~= nil then string.format("%d s", math.ceil(air_left(z))) else "0 s" },
            { "Your horde", #Zombies.list },
            if Land.on() then land_line() else { "Bitten", bitten },
            if power ~= nil then { "Power", if Game.now >= power_at then "Ready" else string.format("%d s", math.ceil(power_at - Game.now)) } else { "Lasted", Score.time() },
        },
    }
end

function Mode.result(): any
    local best, beaten = Score.best("best_zombie", score())
    local stats: { any } = { { "Score", score() } }
    if Land.on() then -- at most seven lines in all, or the letters of a second card next to this one are more than the game draws
        local line = land_line()
        table.insert(stats, { "You + horde bit", string.format("%d + %d", bitten, fed) })
        table.insert(stats, { "People turned", Zombies.stats.turned })
        table.insert(stats, if line[1] == "Leonida" then { "Cans of Vice Breeze", cans } else { "Your " .. line[1], line[2] })
        table.insert(stats, { "Your Leonida", Land.words(Land.share()) })
    else
        table.insert(stats, { "People you bit", bitten })
        table.insert(stats, { "Bitten by your horde", fed })
        table.insert(stats, { "People turned", Zombies.stats.turned })
        table.insert(stats, { "Cans of Vice Breeze", cans })
    end
    table.insert(stats, { "Evolved", if you ~= nil and you.evolved then (if you.kind ~= nil then you.kind.name else "Yes") else "No" })
    table.insert(stats, { "It lasted", Score.time() })
    return {
        title = ending,
        line = if Goal.won and ending ~= "You win!" then string.format("But you had won %s", won_name) else ending_line,
        stats = stats,
        best = tostring(best),
        new_best = beaten,
    }
end

function Mode.status(): string
    return string.format("You have %d s of air left", if you ~= nil then math.ceil(air_left(you)) else 0)
end

-- What the test runs can jump to; see core/trial.luau.
Mode.trial = {
    settings = { you_evolve = 0, you_air = 90, you_power_rest = 3 },
    steps = {
        {
            name = "You evolve",
            run = function()
                if you ~= nil and not you.evolved then
                    evolve(you)
                end
                return true
            end,
        },
        {
            name = "Nearly out of air",
            run = function(player)
                if you ~= nil then
                    local x, y, z = Spots.near(player, CAN_IN_TEST, false)
                    if x ~= nil then
                        lay_can(x, y, z)
                    end
                    you.breathed = Zombies.lifespan(you) - WARN_AT - 5
                end
                return true
            end,
        },
        {
            name = "One bite from winning",
            run = function()
                Settings.fix({ you_win = 1, you_air = 90, you_evolve = 0, you_power_rest = 3 })
                return aim ~= nil
            end,
        },
        {
            name = "The wind picks up",
            run = function()
                began -= WIND_EVERY
                return true
            end,
        },
    },
    win = function()
        won_name = if aim ~= nil then aim.name else "Downtown"
        take_the_win()
    end,
    lose = function()
        if you ~= nil then
            you.breathed = Zombies.lifespan(you)
        end
    end,
}

return Mode
end

parts["modes/free_roam"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Take Back Leonida: the air is good for zombies here, so they stay until somebody stops them. Every bite of theirs claims the land
-- around it, and it is on the map. It also spreads by itself where you are not, only on the map: people and zombies are only
-- there around you, so when you come to zombie land, zombies are waiting in it. Kill enough of them and that piece is clean.
-- All of it clean wins. When they hold too much of Leonida, they win. With `roam_stakes` off, nobody does: it can go on until
-- all of Leonida is theirs, and the city falls with it. See roam/city.luau and roam/haven.luau.
--
-- The other Vice City is the same without a winner, but much of it is theirs when you arrive, it stays dark, and its land is
-- kept apart. You get there from a home, see addons/home.luau, or from the phone.

local Events = require("@/core/joined_base")("core/events")
local City = require("@/core/joined_modes")("roam/city")
local Game = require("@/core/joined_base")("core/game")
local Goal = require("@/core/joined")("core/goal")
local Haven = require("@/core/joined_modes")("roam/haven")
local Host = require("@/host")
local Land = require("@/core/joined_screens")("core/land")
local Look = require("@/core/joined_screens")("ui/look")
local Night = require("@/core/joined_tricks")("mutators/night_shift")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")
local Coop = require("@/core/joined_extras_2")("core/coop")
local Far = require("@/core/joined_base")("roam/far")
local Spots = require("@/core/joined_2")("core/spots")

local TAB = "Take Back Leonida"
local KEY, KEY_FREE = "roam_land", "roam_land_free" -- where the land is saved, with win and lose and without
local KEY_OTHER = "roam_land_other" -- and that of the other Vice City
local LOOK_EVERY = 0.5
local SEEDS = 3 -- places that are theirs when a new one starts
local SEED_AWAY = 350.0 -- metres
local NOT_NEAR = 220.0 -- metres from you, within which land only changes by bites and kills
local LEFT_BEHIND = 130.0 -- metres; zombies this far off stay behind as land
local COMES_EVERY = 1.5
local COUNTS_NEAR = 40.0 -- metres outside zombie land at which a kill still counts for it
local AGAIN_AFTER = 45.0 -- seconds of a clean city before they are back, once you have won or nobody can
local SAYS_EVERY = 20.0
local WARN_AT = 0.75 -- of what they may hold
local TRIES = 2 -- to take a piece of land in one look, while the city falls
local FILL_WIDE, FILL_FAR = 900.0, 9000.0 -- metres: one piece of land there when you arrive, and how far they go
local FILL_TRIES = 400
local FILL_FREE = 1200.0 -- metres around where you arrive that are left alone
local OWED_MOST = 40.0 -- squares it may be behind
local FALLEN = 97 -- percent of Leonida that count as all of it; from there on nowhere is left out
local TELLS_EVERY = 1.0

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = TAB, key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

Settings.switch({ tab = TAB, key = "roam_stakes", label = "Win and lose", help = "Off: just roam. The land still changes hands, and nobody wins.", default = true })
number("roam_lose", "They win with", "How much of Leonida they may hold.", "%", 3, 1, 50, 1, { 2, 3, 5, 10, 25 })
Settings.switch({ tab = TAB, key = "roam_air", label = "Air doesn't hurt them", help = "Off: they burn out in the open air, as in the other modes.", default = true })
number("roam_first", "Zombies at first", "Around you, when it starts.", "", 4, 0, 20, 1, { 0, 2, 4, 8 })
number("roam_zombies", "Zombies in their land", "How many are around you in it. More than 16 count here even if \"Most at once\" is lower.", "", 8, 1, 150, 1, { 4, 8, 12, 16, 50, 150 })
number("roam_clear", "Kills to clear a place", "Then that piece of land is clean.", "", 8, 1, 50, 1, { 4, 8, 12, 20 })
number("roam_radius", "A bite claims", "In every direction.", " m", 150, 100, 500, 50, { 100, 150, 200, 300 })
number("roam_spread", "It spreads every", "By itself, away from you. 0 is never.", " s", 20, 0, 300, 5, { 0, 10, 20, 40, 90 })
number("roam_clean", "Stays clean for", "Bites claim nothing there until then.", " s", 60, 0, 600, 10, { 0, 30, 60, 120, 300 })
Settings.switch({ tab = TAB, key = "roam_keep", label = "Keep it between games", help = "Off starts every game with a new outbreak.", default = true })
number("roam_full", "All of Leonida falls in", "With Win and lose off. 0: it only spreads as set above, to about a quarter.", " min", 90, 0, 480, 10, { 0, 30, 60, 90, 180 })
Settings.switch({ tab = TAB, key = "roam_empties", label = "The city empties", help = "With Win and lose off: fewer drivers and people the more land they hold.", default = true })
number("roam_drivers", "Drivers at the end", "How much of the traffic is left when they hold everything.", "%", 3, 0, 100, 1, { 0, 3, 10, 25, 50 })
number("roam_people", "People at the end", "How many still walk about when they hold everything.", "%", 15, 0, 100, 5, { 0, 5, 15, 30, 50 })
Settings.number({ tab = TAB, key = "roam_cars", label = "Cars left behind", help = "Around you at most, once the city has fallen. 0 is none.", unit = "", default = 20, was = 8, min = 0, max = 40, step = 1, presets = { 0, 8, 20, 30, 40 } })
number("roam_radio", "Radio calls at the end", "The time between two when they hold everything.", " s", 240, 15, 900, 15, { 15, 60, 120, 240, 600 })
number("roam_haven", "Survivors are called at", "How much they hold when the radio sends you somewhere. 0 is never.", "%", 50, 0, 95, 5, { 0, 25, 50, 75 })
number("roam_haven_for", "That place is safe for", "Then it falls, and there is another.", " min", 5, 1, 60, 1, { 2, 5, 10, 20 })
number("roam_marks", "How many on the map", "Circles of zombie land, the closest ones. 0 is none.", "", 40, 0, 100, 10, { 0, 20, 40, 100 })

number("other_held", "Theirs in the other city", "How much of the other Vice City is zombie land when you first get there.", "%", 40, 0, 95, 5, { 0, 20, 40, 60, 80 })
number("other_near", "Zombies on arrival", "In the other Vice City. 0: you have to look for them.", "", 4, 0, 20, 1, { 0, 2, 4, 8, 12 })
number("other_quiet", "They come after", "A moment to look around there first.", " s", 12, 0, 120, 2, { 0, 6, 12, 30, 60 })
Settings.switch({ tab = TAB, key = "other_dark", label = "Night in the other city", help = "It stays night in the other Vice City until you go home.", default = true })

local cfg = Settings.values
local marks = Host.new_map_marks()
local rules: { [string]: any } = {}
local Mode: any = { rules = rules, finder = true }
Mode.to_other = false -- the next start is in the other Vice City
Mode.other = false -- you are there
Mode.quest = nil -- while a quest of ours goes on: `card` instead of ours, `hello`, and `quiet` for no word of zombie land

-- Whether somebody can win.
local function stakes(): boolean
    return cfg.roam_stakes and not Mode.other
end

local function quiet(): boolean
    return Mode.quest ~= nil and Mode.quest.quiet == true
end

local cleared = 0 -- pieces of land
local kills_here = 0
local cleaning: { x: number, y: number, count: number, by: any? }? = nil -- the place that is being taken back
local to_clean: { { x: number, y: number, count: number, by: any? } } = {} -- and those after it
-- Friends in a co-op game, by slot. Each can fight for a place of their own.
type Mate = { slot: number, name: string, x: number, y: number, z: number, at: number, kills: number, inside: boolean, apart: boolean, told: string, next_word: number }
local mates: { [number]: Mate } = {}
local SIDE_BY_SIDE = 60.0 -- metres: a kill counts for everybody this close to who made it
local SILENT = 3.0 -- seconds without a word, and they are not in any place
local inside = false -- in zombie land
local clean_places: { { x: number, y: number, until_at: number } } = {} -- where bites claim nothing for now
local where: { x: number, y: number, away: number, mark: number? }? = nil -- the closest zombie land
local next_look, next_spread, next_word = 0.0, 0.0, 0.0
local clean_since: number? = nil
local began = false -- the first land is there
local warned = false
local ending, ending_line = "", ""
local fallen = false -- it was said that all of it is theirs
local owed = 0.0 -- squares that should have fallen by now
local thought_at, next_tell = 0.0, 0.0
local floods = 0
local filling = 0 -- pieces of land still to be tried, before you have arrived
local finds_you_at: number? = nil -- in the other Vice City, for those who stay where they arrive
local dark = false
local shown = false -- a test run looks at the falling city, whatever the settings are

-- How far the city has fallen, from 0 to 1.
local function level(): number
    return if Mode.quest ~= nil and Mode.quest.empty then 1 elseif (shown or not stakes()) and cfg.roam_empties then Land.share() / 100 else 0
end

local function calls(): boolean
    return Mode.quest == nil and (shown or not stakes()) and cfg.roam_haven > 0 and Land.share() >= cfg.roam_haven
end

local way: Land.Way = {
    key = KEY,
    on = true,
    keep = true,
    radius = function()
        return cfg.roam_radius
    end,
    fades = function()
        return 0
    end,
    marks = function()
        return if quiet() then 0 else cfg.roam_marks
    end,
    says = function(name, percent)
        return if percent >= 100 then string.format("Zombies hold all of %s", name) else string.format("Zombies hold %d%% of %s", percent, name)
    end,
}

-- As many as you picked here, also when "Most at once" is lower. A difficulty sets 16 at most.
local function in_land(): number
    return if cfg.roam_zombies > 16 then Zombies.crowd(cfg.roam_zombies) else math.min(Zombies.crowd(cfg.roam_zombies), cfg.max_zombies)
end

local function set_rules()
    rules.limit_on = false
    rules.max_zombies = if in_land() > cfg.max_zombies then in_land() else nil
    rules.lose_radius = LEFT_BEHIND
    rules.air_seconds = if cfg.roam_air then math.huge else nil
end
set_rules()

local function unmark()
    if where ~= nil and where.mark ~= nil then
        marks:remove_blip(where.mark)
    end
    where = nil
end

function Mode.goal(): string?
    return if stakes() then string.format("Clear all zombie land before they hold %d%% of Leonida", cfg.roam_lose) else nil
end

function Mode.start(player: string)
    Mode.other, Mode.to_other = Mode.to_other, false
    filling = 0
    cleared, kills_here, inside, began, warned = 0, 0, false, false, false
    clean_since, cleaning = nil, nil
    table.clear(to_clean)
    table.clear(mates)
    table.clear(clean_places)
    next_look, next_spread, next_word = 0.0, Game.now + cfg.roam_spread, 0.0
    ending, ending_line = "You called it a day", "Zombie land stays where it is"
    fallen, owed, thought_at, next_tell, shown, floods = false, 0, Game.now, 0, false, 0
    set_rules()
    way.keep = cfg.roam_keep
    way.key = if Mode.other then KEY_OTHER elseif stakes() then KEY else KEY_FREE
    if way.key == KEY_FREE and Host.load(KEY_FREE) == nil then -- from before the two were apart
        local old = Host.load(KEY)
        if type(old) == "string" then
            Host.save(KEY_FREE, old)
        end
    end
    unmark()
    Wave.reset()
    Land.start(Score.practice, way)
    finds_you_at = if Mode.other and cfg.other_near > 0 and not (Mode.quest ~= nil and Mode.quest.calm) then Game.now + cfg.other_quiet else nil
    dark = Mode.other and cfg.other_dark
    if dark then
        Night.start()
    end
    if Mode.quest ~= nil and Mode.quest.card == nil then
        Mode.quest = nil -- left from a quest that is over, only there to keep your home quiet
    end
    if Mode.quest ~= nil then
        Notices.say(Mode.quest.hello)
    elseif Mode.other then
        Notices.say("This is the other Vice City. Here the zombies are winning")
    elseif Land.circles() == 0 then
        Notices.say("The air is good for them today. Stop them before they spread")
    else
        Notices.say("The zombies still hold land from last time. It is on your map")
    end
end

-- A new outbreak: a few of them around you, and a few places not far off.
local function seed(player: string)
    local x, y = Game.position(player)
    if x == nil then
        return
    end
    if not Mode.other then -- there, you get a moment to look around; see find_you
        Zombies.infect_near(player, cfg.roam_first)
        Land.claim(x, y)
    end
    local turn = math.random() * math.pi * 2
    for i = 1, SEEDS - 1 do
        for try = 0, 5 do
            local a = turn + (i / SEEDS + try / 7) * math.pi * 2
            local sx, sy = x + math.cos(a) * SEED_AWAY, y + math.sin(a) * SEED_AWAY
            if Land.district(sx, sy) ~= nil then
                Land.claim(sx, sy)
                break
            end
        end
    end
    Host.log(string.format("roam: a new outbreak, %d places", Land.circles()))
end

-- The land that is theirs can be far from where you arrive. So the place where you are becomes theirs too, with the first of
-- them near you; more keep coming, as anywhere in zombie land.
local function find_you(player: string)
    local x, y = Game.position(player)
    if x == nil or Haven.at(x, y) then
        return
    end
    finds_you_at = nil
    if not Land.owns(x, y) then
        Land.claim(x, y)
        next_look = 0.0
    end
    local some = Zombies.infect_near(player, math.max(0, cfg.other_near - #Zombies.list))
    Host.log(string.format("roam: they find you, %d turned near you, %d about", some, #Zombies.list))
    if not quiet() then
        Notices.say("They know that you are here")
    end
end

-- Pieces all over, so that much of the other city is theirs from the start. A few at a time, for they cost time to count.
local function fill(player: string)
    filling -= 1
    local x, y = Game.position(player)
    if x == nil or Land.share() >= cfg.other_held then
        filling = 0
        return
    end
    local turn, away = math.random() * math.pi * 2, FILL_FAR * math.sqrt(math.random())
    local fx, fy = -3000 + math.cos(turn) * away, math.sin(turn) * away
    if (fx - x) ^ 2 + (fy - y) ^ 2 > FILL_FREE ^ 2 and Land.district(fx, fy) ~= nil then
        Land.flood(fx, fy, FILL_WIDE)
    end
end

local function take_the_win()
    ending, ending_line = "Clean city!", "Not one piece of land is theirs"
    Outbreak.finish("All of Leonida is clean. You did it")
end

local function lost()
    ending, ending_line = "City lost", string.format("They hold %s of Leonida", Land.words(Land.share()))
    local reason = string.format("The zombies hold %s of Leonida. They win", Land.words(Land.share()))
    Outbreak.finish(reason)
    Land.lose_all() -- so the next game is a new one
end

local function clean(x: number, y: number, is_in: boolean, by: any?)
    if not is_in then -- the fight ended just outside
        local cx, cy, away = Land.closest(x, y)
        if cx == nil or away > COUNTS_NEAR then
            return
        end
        x, y = cx, cy
    end
    table.insert(to_clean, { x = x, y = y, count = 0, by = by })
end

-- Who plays along and is there right now, close enough to share your city or not.
local function others(): { Mate }
    local all = {}
    for slot, m in mates do
        if Coop.friends[slot] == nil then
            mates[slot] = nil
        elseif Game.now - m.at < SILENT then
            table.insert(all, m)
        end
    end
    return all
end

-- A kill of yours (no mate) or of a friend's. It counts in the place where that one is, for everybody who is there too.
local function count_kill(by: Mate?)
    local x, y = nil, 0.0
    if by ~= nil then
        x, y = by.x, by.y
    else
        x, y = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    end
    if x == nil then
        return
    end
    local here: { Mate } = {}
    for _, m in others() do
        if m == by or not m.apart and Game.distance(m.x, m.y, 0, x, y, 0) <= SIDE_BY_SIDE then
            table.insert(here, m)
        end
    end
    local hx, hy = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    local you = by == nil or hx ~= nil and Game.distance(hx, hy, 0, x, y, 0) <= SIDE_BY_SIDE
    local most, is_in = 0, false
    for _, m in here do
        m.kills += 1
        most, is_in = math.max(most, m.kills), is_in or m.inside
    end
    if you then
        kills_here += 1
        most, is_in = math.max(most, kills_here), is_in or inside
    end
    if most < cfg.roam_clear then
        return
    end
    for _, m in here do
        m.kills = 0
    end
    if you then
        kills_here = 0
    end
    clean(x :: number, y, is_in, by)
end

-- A few circles a frame, because each has a lot of squares to count.
local function go_on_cleaning()
    local at = cleaning :: { x: number, y: number, count: number }
    local some = Land.take_back(at.x, at.y)
    at.count += some
    if some > 0 then
        return
    end
    cleaning = nil
    local n = at.count
    if n == 0 then
        return
    end
    for _, m in others() do -- where they are now may not be theirs any more
        m.told = ""
    end
    cleared += n
    if cfg.roam_clean > 0 then
        table.insert(clean_places, { x = at.x, y = at.y, until_at = Game.now + cfg.roam_clean })
    end
    next_look = 0.0
    Events.fire("gain", string.format("+%d  land", n))
    Host.log(string.format("roam: cleared %d, %d circles left, %.2f%% of Leonida", n, Land.circles(), Land.share()))
    if at.by ~= nil then
        Notices.say(at.by.name .. " cleared a place")
        require("@/core/shared_city")("core/roles").say(at.by.slot, "This place is clean, and it counts for all of you")
    elseif Land.circles() > 0 and not quiet() then
        Notices.say("This place is clean. The next one is on your map")
    end
end

Mode.job = "Clear zombie land. You can split up: every place you clear counts for all of you, wherever you are"

-- Four times a second for each friend. Close to you they fight the zombies of your game; far off their own game makes them, and
-- roam/far.luau tells it what is zombie land there.
function Mode.friend(m: any)
    local one: Mate = mates[m.slot] or { slot = m.slot, name = m.name, x = 0, y = 0, z = 0, at = 0, kills = 0, inside = false, apart = false, told = "", next_word = 0 }
    mates[m.slot] = one
    one.name, one.x, one.y, one.z, one.at = m.name, m.x, m.y, m.z, Game.now
    if not Land.ready() then
        return
    end
    local x, y = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    one.apart = x == nil or Far.is_apart(Game.distance(x, y, 0, m.x, m.y, 0))
    local cx, _, away = Land.closest(m.x, m.y)
    local was = one.inside
    one.inside = cx ~= nil and away < 0 and not Haven.at(m.x, m.y)
    local Roles = require("@/core/shared_city")("core/roles")
    if one.inside and not was then
        one.kills = 0
        if Game.now >= one.next_word and not one.apart and not quiet() then
            one.next_word = Game.now + SAYS_EVERY
            Roles.say(m.slot, string.format("This is zombie land. Kill %d of them to clear it", cfg.roam_clear))
        end
    end
    if one.apart or Mode.quest ~= nil then
        one.told = ""
    else
        local line = if one.inside then tostring(math.max(0, cfg.roam_clear - one.kills)) else "Not in zombie land"
        if line ~= one.told then
            one.told = line
            Roles.mine(m.slot, "Kills to clear it", line, 0)
        end
    end
    if Mode.quest == nil then
        Far.tell(m.slot, one.apart, Land.around(m.x, m.y, Far.SEES, Far.MOST), cfg.roam_clear, in_land(), cfg.roam_air)
    end
end

local function look(player: string)
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local cx, cy, away = Land.closest(x, y)
    local was = inside
    inside = cx ~= nil and away < 0 and not Haven.at(x, y)
    if cx == nil then
        unmark()
        return
    end
    local mark = if where ~= nil then where.mark else nil
    if mark ~= nil and (inside or where == nil or where.x ~= cx or where.y ~= cy) then
        marks:remove_blip(mark)
        mark = nil
    end
    if mark == nil and not inside and not quiet() then
        mark = marks:add_coord_blip(cx, cy, z, { color = Host.MARK_YELLOW, scale = 1.1 })
    end
    where = { x = cx, y = cy, away = away, mark = mark }
    if inside and not was then
        kills_here = 0
        if Game.now >= next_word and not quiet() then
            next_word = Game.now + SAYS_EVERY
            Notices.say(string.format("This is zombie land. Kill %d of them to clear it", cfg.roam_clear))
        end
    end
end

-- Land falls at a steady pace, so what you clear is won time.
local function fall(player: string)
    local x, y = Game.position(player)
    if x == nil or Land.circles() == 0 then
        return
    end
    owed = math.min(OWED_MOST, owed + (Game.now - thought_at) * Land.squares() / (cfg.roam_full * 60))
    local share = Land.share()
    for _ = 1, TRIES do
        if owed <= 0 then
            break
        end
        owed -= Land.overrun(x, y, if share >= FALLEN then 0 else NOT_NEAR)
    end
    if share >= FALLEN and not fallen then
        fallen = true
        Notices.say("All of Leonida is theirs. You are one of the last")
    elseif share < FALLEN / 2 then
        fallen = false
    end
end

local turn = 0 -- whose place the next zombie is for
local AROUND = 32.0 -- metres from a friend at which they come

local function tell(player: string)
    if Game.now < next_tell then
        return
    end
    next_tell = Game.now + TELLS_EVERY
    local x, y = Game.position(player)
    City.set(level(), x ~= nil and Haven.at(x, y))
    Events.fire("city", level(), cfg.roam_radio, calls())
end

function Mode.thought(player: string)
    if Game.dead(player) and Mode.quest ~= nil then
        Outbreak.finish("You are down", true) -- the quest goes on from there
        return
    elseif Game.dead(player) then
        ending, ending_line = "They got you", "Zombie land stays where it is"
        Outbreak.finish(string.format("They got you after %s", Score.time()))
        return
    elseif not Land.ready() or cleaning ~= nil or #to_clean > 0 then
        return
    elseif Goal.holding() then
        clean_since = Game.now -- they are not back before you have picked
        return
    end
    if not began then
        began = true
        if Land.circles() == 0 then
            seed(player)
            filling = if Mode.other then FILL_TRIES else 0
        end
    end
    if finds_you_at ~= nil and Game.now >= finds_you_at then
        find_you(player)
    end
    if Game.now >= next_look then
        next_look = Game.now + LOOK_EVERY
        look(player)
    end
    if not stakes() and cfg.roam_full > 0 then
        fall(player)
    elseif cfg.roam_spread > 0 and Game.now >= next_spread then
        local x, y = Game.position(player)
        -- Where there is no room for more, it tries again a moment later.
        next_spread = Game.now + (if x ~= nil and Land.grow(x, y, NOT_NEAR) then cfg.roam_spread else 1.0)
    end
    thought_at = Game.now
    tell(player)
    Haven.tick(player, calls())
    local fights: { Mate } = {} -- friends in a place of their own, but in your city
    table.clear(Zombies.also_at)
    table.clear(Land.others)
    for _, m in others() do
        table.insert(Land.others, { x = m.x, y = m.y })
        if not m.apart then
            table.insert(Zombies.also_at, { x = m.x, y = m.y })
            local x, y = Game.position(player)
            if m.inside and not (inside and x ~= nil and Game.distance(x, y, 0, m.x, m.y, 0) <= SIDE_BY_SIDE) then
                table.insert(fights, m)
            end
        end
    end
    if #fights > 0 then
        local places = #fights + if inside then 1 else 0
        local most = math.max(in_land(), math.min(in_land() + math.ceil(in_land() / 2) * (places - 1), cfg.max_zombies))
        turn = turn % places + 1 -- one after the other
        local m = fights[turn]
        Wave.tick(player, most, COMES_EVERY / places, nil, if m ~= nil then function()
            return Spots.around(m.x, m.y, m.z, AROUND)
        end else nil)
    elseif inside then
        Wave.tick(player, in_land(), COMES_EVERY)
    end
    if Land.circles() == 0 then
        if clean_since == nil then
            clean_since = Game.now
            Notices.say("Every piece of land is clean again")
            if stakes() and not Goal.won then
                Goal.win("won_roam", "Leonida is clean again", take_the_win)
                Wave.reset()
                Zombies.clear() -- those still about drop, so that nobody bites you while you pick
            end
        elseif Game.now - (clean_since :: number) >= AGAIN_AFTER then
            clean_since = nil
            seed(player)
            Notices.say("Somebody opened another can. They are back")
        end
        return
    end
    clean_since = nil
    if stakes() and not shown then
        local share = Land.share()
        if share >= cfg.roam_lose then
            lost()
        elseif share >= cfg.roam_lose * WARN_AT then
            if not warned then
                warned = true
                Notices.say(string.format("They hold %s of Leonida. At %d%% it is theirs", Land.words(share), cfg.roam_lose))
            end
        else
            warned = false
        end
    end
end

function Mode.stop()
    if dark then
        dark = false
        Night.stop()
    end
    if Mode.other then
        Events.fire("left_other") -- its police are not ours
    end
    Mode.other, Mode.quest, filling = false, nil, 0
    City.stop()
    Haven.stop()
    Events.fire("city", 0, 0, false)
    unmark()
    Wave.reset()
    Land.stop()
    Far.over()
    table.clear(mates)
    table.clear(to_clean)
    table.clear(Zombies.also_at)
    table.clear(Land.others)
end

function Mode.status(): string
    return string.format("Zombies hold %s of Leonida", Land.words(Land.share()))
end

function Mode.card(): any
    if Mode.quest ~= nil then
        return Mode.quest.card()
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y = nil, 0.0
    if Game.exists(player) then
        x, y = Game.position(player)
    end
    local name, percent = nil, 0
    if x ~= nil then
        name, percent = Land.district(x, y)
    end
    local held = Land.words(Land.share())
    return {
        title = if Mode.other then "The other city" else "Take Back Leonida",
        stats = {
            { "Zombie land", if stakes() and not Goal.won then string.format("%s of %d%%", held, cfg.roam_lose) else held },
            if name ~= nil then { name, Land.words(percent), if percent == 0 then Look.GOOD_ON_CARD else nil } else { "Cleared", cleared },
            if Haven.place ~= nil and x ~= nil and Haven.place.reached == nil then { Haven.place.name, string.format("%d m", Game.distance(x, y, 0, Haven.place.x, Haven.place.y, 0)) } elseif inside then { "Kills to clear it", math.max(0, cfg.roam_clear - kills_here) } elseif where ~= nil then { "Closest", string.format("%d m", math.max(0, where.away)) } else { "Closest", "None" },
            { "Kills", Score.kills },
        },
    }
end

function Mode.result(): any
    local best, beaten = Score.best("best_roam", cleared)
    return {
        title = ending,
        line = if Goal.won and ending ~= "Clean city!" then "But you had won" else ending_line,
        stats = {
            { "Places cleared", cleared },
            { "Zombie land left", Land.words(Land.share()) },
            { "Kills", Score.kills },
            { "Headshots", Score.headshots },
            { "People lost", Zombies.stats.killed },
            { "People saved", Score.saved },
            { "It lasted", Score.time() },
        },
        best = string.format("%d cleared", best),
        new_best = beaten,
    }
end

-- Whether this was cleared a moment ago. Those still about there would claim it again at once.
local function still_clean(x: number, y: number): boolean
    for i = #clean_places, 1, -1 do
        local place = clean_places[i]
        if Game.now >= place.until_at then
            table.remove(clean_places, i)
        elseif (place.x - x) ^ 2 + (place.y - y) ^ 2 < cfg.roam_radius ^ 2 then
            return true
        end
    end
    return false
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end

Events.on("bitten", function(_, victim)
    if running() and Game.exists(victim) then
        local x, y = Game.position(victim)
        if x ~= nil and not still_clean(x, y) then
            Land.claim(x, y)
        end
    end
end)
Events.on("killed", function()
    if running() then
        count_kill(nil)
    end
end)
Events.on("team_killed", function(_, _, slot: number)
    if running() then
        count_kill(mates[slot])
    end
end)
-- What a friend far off did: their own game counts the kills there.
Far.on_clear = function(slot: number, x: number, y: number)
    local m = mates[slot]
    if running() and m ~= nil and Mode.quest == nil and Game.distance(m.x, m.y, 0, x, y, 0) <= Far.TRUSTS then
        clean(x, y, Land.owns(x, y), m)
    end
end
Far.on_bite = function(slot: number, x: number, y: number)
    local m = mates[slot]
    if running() and m ~= nil and Mode.quest == nil and Game.distance(m.x, m.y, 0, x, y, 0) <= Far.TRUSTS and not still_clean(x, y) then
        Land.claim(x, y)
    end
end
Events.on("tick", function()
    marks:tick()
    if running() then
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(player) then
            Land.tick(player)
            City.tick(player)
            if dark then
                Night.tick()
            end
            if filling > 0 then
                fill(player)
            end
            if cleaning == nil and #to_clean > 0 then
                cleaning = table.remove(to_clean, 1)
            end
            if cleaning ~= nil then
                go_on_cleaning()
            end
        end
    end
end)
Events.on("unload", function()
    marks:cleanup()
end)

local sure_until = -1.0
local clock = 0.0 -- also goes on while the settings are open
Events.on("tick", function(step)
    clock += step
end)
Settings.action({
    tab = TAB,
    key = "roam_reset",
    label = "Take all land back",
    help = "Starts a new outbreak, at once or in your next game. Press it twice.",
    run = function()
        if clock > sure_until then
            sure_until = clock + 5
            Notices.say("Press again to take all zombie land back")
            return
        end
        sure_until = -1.0
        Host.save(KEY, "")
        Host.save(KEY_FREE, "")
        Host.save(KEY_OTHER, "")
        if running() then
            Land.lose_all()
            unmark()
            -- A new outbreak starts, because land that is given away is no win.
            began, inside, cleaning, clean_since, kills_here = false, false, nil, nil, 0
        end
        Notices.say("The zombies hold nothing now")
    end,
})

-- What the test runs can jump to; see core/trial.luau.
Mode.trial = {
    settings = { roam_clear = 2, roam_spread = 5 },
    steps = {
        {
            name = "Zombie land",
            run = function()
                return began and Land.circles() > 0
            end,
        },
        {
            name = "One kill from clearing it",
            run = function(player)
                if not inside and next_look > Game.now then -- the land from last time can be far away
                    local x, y = Game.position(player)
                    if x ~= nil and not Land.owns(x, y) then
                        Land.claim(x, y)
                    end
                end
                kills_here = cfg.roam_clear - 1
                return inside and #Zombies.list > 0
            end,
        },
        {
            name = "The city falls",
            run = function()
                shown = true
                if Land.share() >= 70 then
                    next_tell = 0.0
                    return true
                end
                for _ = 1, 2 do -- in a spiral over all of it
                    floods += 1
                    local turn, away = floods * 2.4, 400 * math.sqrt(floods)
                    Land.flood(-3000 + math.cos(turn) * away, math.sin(turn) * away, 900)
                end
                return false
            end,
        },
        {
            name = "The last piece of land",
            run = function(player)
                local x, y = Game.position(player)
                if x == nil then
                    return false
                end
                shown = false
                Land.lose_all()
                Land.claim(x, y)
                next_look, next_spread = 0.0, Game.now + 60
                kills_here = 0
                return true
            end,
        },
    },
    win = take_the_win,
    lose = lost,
}

return Mode
end

parts["modes/testing"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Testing: pick an evolved zombie, or any other character of ours, and it appears in front of you. See each of
-- them in all three looks, try every power on people or zombies, and find out whether its character is really in the
-- game. Nothing in here counts for scores.

local Blood = require("@/core/joined_screens")("core/blood")
local BigForm = require("@/core/joined")("core/big_form")
local Bob = require("@/bob")
local Colors = require("@/core/joined_base")("core/colors")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local PatientZero = require("@/core/joined_base")("patient_zero") :: any
local Scientist = require("@/core/joined_base")("scientist")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Skins = require("@/core/joined_tricks")("core/skins")
local Spots = require("@/core/joined_2")("core/spots")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Stage = require("@/core/joined_base")("ui/stage")
local UseKey = require("@/core/joined_2")("core/use_key")
local Wear = require("@/core/joined_2")("core/wear")
local Zombies = require("@/core/zombies")

local TAB = "Testing"
local ALL = "All of them"
local OWN = "Its own"
local CARTOONY, BASE, GRUESOME, EVERY_LOOK = "Cartoony", "Base", "Gruesome", "All three"
local COLORS_AHEAD, COLORS_BESIDE = 6.0, 1.4 -- metres: how far the colored ones are from you, and from each other
local COLORS_STAY = 120.0 -- seconds they stand still
local AHEAD = 5.0 -- metres in front of you
local BESIDE = 1.7 -- metres between two in a row
local ROW = 5 -- in one row
local BEHIND = 2.5 -- metres between rows
local BIG_ONE = PatientZero.big.name -- needs more room than the others
local BIG_AHEAD, BIG_BESIDE = 16.0, 7.0
local EVERY = 0.7 -- seconds between two arrivals
local GIVES_UP = 10.0 -- seconds for one to arrive
local TRIES = 3
local SKIN_COMES, SKIN_IS_ON = "no skin yet", "bloody skin" -- for a runner who keeps their own body
local MOST_AT_ONCE = 8 -- with more, the game had no room for some of them
local HELPERS = 4 -- people or zombies brought in to use a power on
local PEOPLE_AT = 2.5 -- metres in front of the zombie
local ZOMBIES_AT = 5.0
local HELPER_AIR = 60.0 -- seconds; so that you can see Viv's dust stop the count
local WAITS_FOR_HELPERS = 8.0
local BUSY = 5.0 -- seconds a power takes at most
local HOLD_EVERY = 3.0
local FOREVER = 1e7
local LABELS = 6 -- the closest ones, because the game draws only so many letters
local LABEL_FROM = 30.0 -- metres
local PEOPLE = { "a_m_x_aa_tourist_casual_xxl_low_00", "a_f_x_aa_tourist_casual_xxl_low_00", "a_m_x_aa_golfer_sport_mixed_mid_00", "a_f_x_aa_golfer_sport_mixed_mid_00" }

local cfg = Settings.values
local kit = Host.screens

-- Who there is to look at: the kinds, and the characters that are otherwise only met in a mode.
local cast: { Kinds.Kind } = table.clone(Kinds.list)
for _, entry in { PatientZero, PatientZero.big, { name = Bob.name }, { name = Scientist.name } } :: { any } do
    table.insert(cast, Kinds.make(entry))
end
for _, runner in Kinds.runners do
    table.insert(cast, runner)
end
local names = {}
for _, kind in cast do
    table.insert(names, kind.name)
end
table.insert(names, ALL)

local powers: { [string]: { name: string, needs: string } } = {} -- by label
local label_of: { [string]: string } = {}
local power_names = { OWN }
do
    local fine, list = pcall(require, "@/powers")
    for _, entry in if fine and type(list) == "table" then list :: any else {} do
        local loaded, power = pcall(entry.load)
        if loaded and type(power) == "table" and type(power.label) == "string" then
            powers[power.label] = { name = entry.name, needs = power.needs or "people" }
            label_of[entry.name] = power.label
            table.insert(power_names, power.label)
        end
    end
end

type Shown = {
    kind: Kinds.Kind, -- a copy that knows only the one look
    look: string,
    x: number,
    y: number,
    z: number,
    heading: number,
    zombie: Zombies.Zombie?,
    state: string, -- "coming", "changing", "our model", "costume", "no skin yet", "bloody skin" or "failed"
    sent_at: number,
    tries: number,
    held_at: number,
    held_ped: string?,
    before: string?, -- the body it had when it started to grow
    fight: boolean, -- loose, and as tough as in the hunt
}

local shown: { Shown } = {}
local queue: { Shown } = {}
local people: { string } = {}
local others: { [Zombies.Zombie]: boolean } = {} -- the plain ones a power is tried on
local next_at = 0.0
local round = 0 -- goes up when everything is cleared, so that late arrivals are sent away
local next_one = 1
local busy_until = 0.0
local pending: { shown: Shown, needs: string, wanted: number, at: number }? = nil
local want_show, want_next, want_clear, want_power, want_boss, want_colors, want_bats, want_rot, want_blood, want_parts, want_grabs = false, false, false, false, false, false, false, false, false, false, false
local want_these: { Kinds.Kind }? = nil -- see Outbreak.show_these
local OVERHEAD = 1.05 -- metres from the middle of a body to its name
local LABEL_TOP = 78 -- names stay this far below the top of the screen
local bats: { [Zombies.Zombie]: string } = {} -- those with a name of their own, as in "Try melee on them"
local PARTS_AFTER = 2.0 -- seconds
local parts: { { zombie: Zombies.Zombie, part: any, at: number } } = {} -- of the blood, still to be shown
type Pair = { name: string, how: string, close: boolean, zombie: Zombies.Zombie?, ped: string?, x: number, y: number, z: number, fx: number, fy: number, next: number }
local pairs_shown: { Pair } = {} -- "Show the grabs"
local PAIRS_AHEAD, PAIRS_BESIDE = 5.0, 2.2 -- metres
local PAIR_APART = 1.3 -- metres between the two before it grabs
local PAIR_RESTS = 1.5 -- seconds from one grab to the next
local PAIR_BITES = 2
local GROUP_PEOPLE = 0x02B8FA80 -- the game's CIVMALE
local labels: { { x: number, y: number, name: string, about: string, good: boolean } } = {}
local spawner = Host.new_spawner()

local rules: { [string]: any } = {}
local Mode: any = { rules = rules, alone = true }

local function set_rules()
    rules.limit_on = false
    rules.police_come = false
    rules.turn_percent = if cfg.test_turn then 100 else 0
    rules.evolve_seconds = 0
    rules.air_seconds = if cfg.test_no_air then FOREVER else nil
    rules.bite_damage = if cfg.test_harmless then 0 else nil
    rules.harmless = cfg.test_harmless
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end

-- Does something in here, after starting the mode if it is not on.
local function ask(what: () -> ()): () -> ()
    return function()
        what()
        if not running() then
            Outbreak.play("Testing")
        end
    end
end

Settings.choice({ tab = TAB, key = "test_who", label = "Zombie", help = "Who appears. All of them come eight at a time: Show it again brings the next ones.", default = names[1], options = names })
Settings.choice({ tab = TAB, key = "test_look", label = "In which look", help = "Gruesome shows the rotten gang, and a runner of each. Bob and Dr. Gale Force are lifelike there.", default = EVERY_LOOK, options = { EVERY_LOOK, CARTOONY, BASE, GRUESOME }, renamed = { Realistic = BASE, Both = EVERY_LOOK } })
Settings.action({
    tab = TAB,
    key = "test_show",
    label = "Show it",
    help = "It appears in front of you. What was there before goes away.",
    run = ask(function()
        want_show = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_next",
    label = "Show the next one",
    help = "Goes through all of them, one after the other. The key for Do it, under Keys, does the same.",
    run = ask(function()
        want_next = true
    end),
    closes = true,
})
Settings.choice({ tab = TAB, key = "test_power", label = "Power", help = "Its own, or any other one.", default = OWN, options = power_names })
Settings.action({
    tab = TAB,
    key = "test_use_power",
    label = "Test the power",
    help = "The closest one uses it. People or zombies to use it on come first. The key for Your power, under Keys, does the same.",
    run = ask(function()
        want_power = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_boss",
    label = "Fight Patient Zero",
    help = "He comes alone. Your first hit makes him grow, as at the end of the hunt. How tough he is, is under Hunt.",
    run = ask(function()
        want_boss = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_colors",
    label = "Show the colors",
    help = "One of each, side by side. Keep them still off lets them show their tricks.",
    run = ask(function()
        want_colors = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_rot",
    label = "Show rotten skin",
    help = "Four pale ones that walk. Their skin takes a few seconds. The bloody runners are under Zombie.",
    run = ask(function()
        want_rot = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_bats",
    label = "Try melee on them",
    help = "Four that stand still, with a name each. Swing at every one of them and say which ones you can hit.",
    run = ask(function()
        want_bats = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_blood",
    label = "Show the blood",
    help = "Four that stand still, one for each amount. Shoot them, hit them, and say which you like.",
    run = ask(function()
        want_blood = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_blood_parts",
    label = "Show its parts",
    help = "Six that stand still, each with one thing the game can do. Say which numbers look bloody.",
    run = ask(function()
        want_parts = true
    end),
    closes = true,
})
Settings.action({
    tab = TAB,
    key = "test_grabs",
    label = "Show the grabs",
    help = "Five pairs, each with its own way to grab. Say which you like, then pick it under Difficulty, Grabs.",
    run = ask(function()
        want_grabs = true
    end),
    closes = true,
})
Settings.number({ tab = TAB, key = "test_size", label = "How big he gets", help = "The same as under Hunt. Times the size of a normal zombie.", unit = "x", default = 4, min = 3, max = 5, step = 1, presets = { 3, 4, 5 } })
for from, to in { test_size = "hunt_size", hunt_size = "test_size" } do
    Settings.on_change(from, function(size)
        if cfg[to] ~= size then
            Settings.set(to, size)
        end
    end)
end
Settings.switch({ tab = TAB, key = "test_helpers", label = "Bring someone to use it on", help = "People, or plain zombies for Viv and Wendy. Off aims it at you.", default = true })
Settings.switch({ tab = TAB, key = "test_freeze", label = "Keep them still", help = "For a good look, or a screenshot. Off lets them loose.", default = true })
Settings.switch({ tab = TAB, key = "test_no_air", label = "Air does not kill them", help = "", default = true })
Settings.switch({ tab = TAB, key = "test_harmless", label = "They can't hurt you", help = "Bites and powers do no damage to you. Being knocked over still can.", default = true })
Settings.switch({ tab = TAB, key = "test_turn", label = "Victims can turn", help = "Whoever they bite to death becomes a zombie. Switch off Keep them still for this.", default = false })
Settings.switch({ tab = TAB, key = "test_labels", label = "Names over their heads", help = "Green means our own character, yellow the costume.", default = true })
Settings.action({
    tab = TAB,
    key = "test_clear",
    label = "Clear everything",
    help = "Takes them all away and stays in the testing mode.",
    run = function()
        want_clear = true
    end,
    closes = true,
})

-- For add-ons with characters of their own: puts these in front of you, still and harmless, with their names.
function Outbreak.show_these(these: { Kinds.Kind })
    ask(function()
        want_these = these
    end)()
end

local function in_game(model: string): boolean
    return Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true
end

for i, kind in cast do
    Settings.info({
        tab = TAB,
        key = "test_has_" .. i,
        label = kind.name,
        help = "Whether this character is in your game. The characters setup adds them.",
        has_help = true,
        text = function(): string
            if Kinds.keeps_body(kind) then -- an ordinary person, who only needs the skin
                return if in_game("gto_skin_rot_bright_" .. (if kind.woman then "woman" else "man")) then "skin in the game" else "skin not added"
            end
            local cartoony, realistic = in_game(kind.model), in_game(kind.realistic)
            local rotten = kind.rotten ~= nil and in_game(kind.rotten)
            return if cartoony and realistic then (if rotten then "in the game, Gruesome too" else "in the game") elseif cartoony then "only Cartoony" elseif realistic then "only Base" else "not added"
        end,
    })
end

-- Coming and going ---------------------------------------------------------------------------------------

local function remove_helpers()
    for zombie in table.clone(others) do
        Zombies.remove(zombie)
    end
    table.clear(others)
    for _, ped in people do
        Zombies.remove_target(ped)
        Game.delete_ped(ped)
    end
    table.clear(people)
    table.clear(pairs_shown)
end

local function clear()
    round += 1
    remove_helpers()
    for _, s in shown do
        if s.zombie ~= nil then
            Zombies.remove(s.zombie)
        end
    end
    for _, zombie in table.clone(Zombies.list) do
        Zombies.remove(zombie)
    end
    table.clear(shown)
    table.clear(queue)
    table.clear(labels)
    table.clear(bats)
    table.clear(parts)
    pending, busy_until = nil, 0.0
    spawner:cleanup("delete")
end

-- Only the one look, so that a missing character is not covered up by the other one.
local function in_look(kind: Kinds.Kind, look: string): Kinds.Kind
    local one = table.clone(kind)
    one.model = if look == CARTOONY then kind.model elseif look == GRUESOME then Kinds.rotten(kind) or kind.realistic else kind.realistic
    one.realistic, one.rotten = one.model, nil
    return one
end

local function height_at(x: number, y: number, z: number): number
    local ground = Spots.under(x, y, z + 1.5)
    return if ground ~= nil and math.abs(ground - z) < 4 then ground + 1 else z
end

function Events.on_trouble()
    if Settings.values.testing_tools then
        Notices.say("Something in the mod failed. Look for PROBLEM in vise.log")
    end
end

local page = 1 -- which eight of a long line-up come next

-- What to line up for these. In the Gruesome look the kinds have no model of their own, but become a runner, and each
-- runner is there once. The special ones have no gruesome form at all.
local function looks_of(who: { Kinds.Kind }, look: string): { { kind: Kinds.Kind, look: string } }
    local list = {}
    local runners: { [string]: boolean } = {}
    for _, kind in who do
        local evolves = table.find(Kinds.list, kind) ~= nil
        if not kind.gruesome then
            local rotten = Kinds.rotten(kind) ~= nil
            for _, one in if look == EVERY_LOOK then (if rotten then { CARTOONY, BASE, GRUESOME } else { CARTOONY, BASE }) elseif look ~= GRUESOME or rotten then { look } elseif evolves then {} else { BASE } do
                table.insert(list, { kind = in_look(kind, one), look = one })
            end
        end
        local runner = if kind.gruesome then kind elseif evolves and (look == EVERY_LOOK or look == GRUESOME) then Kinds.runner(kind.woman) else nil
        if runner ~= nil and not runners[runner.name] then
            runners[runner.name] = true
            table.insert(list, { kind = in_look(runner, GRUESOME), look = GRUESOME })
        end
    end
    return list
end

-- Lines up these in front of you, facing you.
local function show(player: string, who: { Kinds.Kind }, look: string, fight: boolean?)
    clear()
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
    local fx, fy = -math.sin(heading), math.cos(heading)
    local list = looks_of(who, look)
    if #list > MOST_AT_ONCE then
        local first = if (page - 1) * MOST_AT_ONCE < #list then (page - 1) * MOST_AT_ONCE + 1 else 1
        local last = math.min(#list, first + MOST_AT_ONCE - 1)
        page = first // MOST_AT_ONCE + 2
        Notices.say(string.format("%d to %d of %d. Show it again for the next ones", first, last, #list))
        list = table.move(list, first, last, 1, {})
    end
    for i, entry in list do
        local row, place = (i - 1) // ROW, (i - 1) % ROW
        local in_row = math.min(ROW, #list - row * ROW)
        local room = (entry.kind :: any).room or 1 -- times the usual, for wide ones
        local ahead = AHEAD * room + row * BEHIND
        local side = (place - (in_row - 1) / 2) * BESIDE * room + (if row % 2 == 1 then BESIDE / 2 else 0)
        if entry.kind.name == BIG_ONE then
            ahead = BIG_AHEAD
            if entry.look == GRUESOME and look == EVERY_LOOK then
                ahead += BIG_BESIDE
            end
            side = if look ~= EVERY_LOOK or entry.look == GRUESOME then 0 elseif entry.look == CARTOONY then -BIG_BESIDE / 2 else BIG_BESIDE / 2
        end
        local sx, sy = x + fx * ahead + fy * side, y + fy * ahead - fx * side
        local s: Shown = {
            kind = entry.kind,
            look = entry.look,
            x = sx,
            y = sy,
            z = height_at(sx, sy, z),
            heading = math.atan2(-(x - sx), y - sy),
            zombie = nil,
            state = "coming",
            sent_at = 0,
            tries = 0,
            held_at = -100,
            held_ped = nil,
            before = nil,
            fight = fight == true,
        }
        table.insert(shown, s)
        table.insert(queue, s)
    end
    next_at = Game.now
end

local function find_kind(name: string): (Kinds.Kind?, number)
    for i, kind in cast do
        if kind.name == name then
            return kind, i
        end
    end
    return nil, 0
end

local function show_picked(player: string)
    local kind, at = find_kind(cfg.test_who)
    if kind ~= nil then
        next_one = at % #cast + 1
        page = 1
        show(player, { kind }, cfg.test_look)
        Notices.say(kind.name .. " is on the way")
    else
        show(player, cast, cfg.test_look)
    end
end

local function show_next(player: string)
    local kind = cast[next_one]
    Notices.say(string.format("%d of %d: %s", next_one, #cast, kind.name))
    next_one = next_one % #cast + 1
    show(player, { kind }, cfg.test_look)
end

-- One of him only: the picked look, or Cartoony when it says all three.
local function show_boss(player: string)
    local zero = find_kind(PatientZero.name) :: Kinds.Kind
    show(player, { zero }, if cfg.test_look == EVERY_LOOK then CARTOONY else cfg.test_look, true)
    Notices.say("Patient Zero is on the way. Hit him")
end

-- Zombies side by side, each made different by its `change`.
local function line_up(player: string, all: { { name: string, change: (Zombies.Zombie) -> () } }, still: boolean, gruesome: boolean?)
    clear()
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
    local fx, fy = -math.sin(heading), math.cos(heading)
    local this_round = round
    for i, one in all do
        local side = (i - (#all + 1) / 2) * COLORS_BESIDE
        local sx, sy = x + fx * COLORS_AHEAD + fy * side, y + fy * COLORS_AHEAD - fx * side
        Zombies.spawn(sx, sy, height_at(sx, sy, z), function(zombie)
            if zombie == nil then
                Host.problem("test: the one for " .. one.name .. " could not appear")
            elseif this_round ~= round or not running() then
                Zombies.remove(zombie)
            else
                others[zombie] = true
                one.change(zombie)
                Host.log("test: " .. one.name)
                if still then
                    Zombies.hold(zombie, COLORS_STAY)
                    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", zombie.ped, math.atan2(-(x - sx), y - sy))
                end
            end
        end, gruesome == true)
    end
    local names = {}
    for _, one in all do
        table.insert(names, one.name)
    end
    Notices.say("From the left: " .. table.concat(names, ", "))
end

local function show_colors(player: string)
    local all = {}
    for _, color in Colors.list do
        table.insert(all, {
            name = color.name,
            change = function(zombie)
                Colors.give(zombie, color)
                if cfg.test_freeze then
                    zombie.hidden = false -- or there would be nothing to see
                end
            end,
        })
    end
    line_up(player, all, cfg.test_freeze)
end

local function show_rot(player: string)
    local one = { name = "rotten", change = Zombies.make_gruesome }
    line_up(player, { one, one, one, one }, cfg.test_freeze, true)
end

-- Why you can or can't swing at a zombie: each of these differs in one thing from what zombies are now.
local function show_bats(player: string)
    local function named(name: string, change: (Zombies.Zombie) -> ()): any
        return {
            name = name,
            change = function(zombie)
                bats[zombie] = name
                change(zombie)
            end,
        }
    end
    line_up(player, {
        named("1 as now", function() end),
        named("2 as in 19", function(zombie)
            Zombies.can_melee(zombie.ped, false)
        end),
        named("3 not hated", function(zombie)
            Game.call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", zombie.ped, GROUP_PEOPLE)
        end),
        named("4 no shield", function(zombie)
            Game.call("ENTITY::SET_ENTITY_PROOFS", "h,u32,b->", zombie.ped, 0, false)
        end),
    }, true)
end

-- One for each amount of blood, to shoot at.
local function show_blood(player: string)
    local all = {}
    for _, level in Blood.levels do
        table.insert(all, {
            name = level,
            change = function(zombie)
                bats[zombie] = level
                Blood.show_as(zombie, level)
            end,
        })
    end
    line_up(player, all, true)
end

-- One for each thing that makes it up. They get it a moment later, when their clothes are on.
local function show_parts(player: string)
    local all = {}
    for _, part in Blood.parts do
        table.insert(all, {
            name = part.name,
            change = function(zombie)
                bats[zombie] = part.name
                table.insert(parts, { zombie = zombie, part = part, at = Game.now + PARTS_AFTER })
            end,
        })
    end
    line_up(player, all, true)
end

-- Every way to grab, over and over, seen from the side. Nobody dies of it.
local function show_grabs(player: string)
    clear()
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
    local fx, fy = -math.sin(heading), math.cos(heading)
    local this_round = round
    local ways = { { "1 wrestle", "Wrestle", false }, { "2 from behind", "From behind", false }, { "3 arms out", "Arms out", false }, { "4 wrestle, closer", "Wrestle", true }, { "5 the game's own", "The game's own", false } }
    for i, way in ways do
        local side = (i - (#ways + 1) / 2) * PAIRS_BESIDE
        local sx, sy = x + fx * PAIRS_AHEAD + fy * side, y + fy * PAIRS_AHEAD - fx * side
        local ground = height_at(sx, sy, z)
        local pair: Pair = { name = way[1] :: string, how = way[2] :: string, close = way[3] :: boolean, zombie = nil, ped = nil, x = sx, y = sy, z = ground, fx = fy, fy = -fx, next = 0 }
        table.insert(pairs_shown, pair)
        Zombies.spawn(sx - pair.fx * PAIR_APART / 2, sy - pair.fy * PAIR_APART / 2, ground, function(zombie)
            if zombie == nil then
                Host.problem("test: the one for " .. pair.name .. " could not appear")
            elseif this_round ~= round or not running() then
                Zombies.remove(zombie)
            else
                others[zombie] = true
                bats[zombie] = pair.name
                pair.zombie = zombie
                pair.next = Game.now + PAIR_RESTS * 2
                Zombies.hold(zombie, COLORS_STAY * 10)
            end
        end)
        spawner:spawn_async({ model = PEOPLE[(i - 1) % #PEOPLE + 1], x = sx + pair.fx * PAIR_APART / 2, y = sy + pair.fy * PAIR_APART / 2, z = ground, behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
            if ped == nil then
                Host.log("test: nobody came to be grabbed: " .. tostring(problem))
                return
            end
            spawner:untrack(ped)
            if this_round ~= round or not running() then
                Game.delete_ped(ped)
                return
            end
            table.insert(people, ped)
            Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
            pair.ped = ped
        end)
    end
    Notices.say("From the left: 1 wrestle, 2 from behind, 3 arms out, 4 closer, 5 the game's own")
end

local function keep_grabbing(pair: Pair)
    local zombie, ped = pair.zombie, pair.ped
    if zombie == nil or ped == nil or Grab.is_holding(zombie.ped) or not Game.exists(zombie.ped) or not Game.exists(ped) or Game.dead(ped) or Game.dead(zombie.ped) then
        return
    end
    local before = pair.next - Game.now
    if before > 0 then
        return
    elseif pair.next > 0 then -- back to where they began, and a moment to see them apart
        pair.next = 0
        for _, one in { { zombie.ped, -1 }, { ped, 1 } } do
            local who, way = one[1] :: string, one[2] :: number
            local _, _, now_z = Game.position(who)
            Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", who, true)
            Game.call("TASK::TASK_STAND_STILL", "h,i32->", who, -1)
            Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", who, pair.x + pair.fx * way * PAIR_APART / 2, pair.y + pair.fy * way * PAIR_APART / 2, now_z, false, false, false, 0.0)
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", who, math.atan2(pair.fx * way, -pair.fy * way))
        end
        pair.next = -(Game.now + PAIR_RESTS)
        return
    elseif Game.now < -pair.next then
        return
    end
    pair.next = Game.now + 0.1
    Grab.start(zombie.ped, ped, false, PAIR_BITES, function()
        Sounds.at("bite", zombie.ped)
        Events.fire("teeth", zombie, ped)
    end, function()
        pair.next = Game.now + PAIR_RESTS
    end, true, false, pair.how, pair.close)
end

Events.on("hit", function(zombie, lost, weapon)
    if bats[zombie] ~= nil then
        Host.log(string.format("melee test: %s lost %d health, weapon 0x%08X", bats[zombie], lost, weapon))
    end
end)

local function report(s: Shown)
    Host.log(string.format("test: %s, %s: %s (%s, %s)", s.kind.name, s.look, s.state, s.kind.model, if in_game(s.kind.model) then "in the game" else "not in the game"))
end

local function send(s: Shown)
    local this_round = round
    s.sent_at = Game.now
    s.tries += 1
    Zombies.spawn(s.x, s.y, s.z, function(zombie)
        if this_round ~= round or not running() then
            if zombie ~= nil then
                Zombies.remove(zombie)
            end
            return
        elseif zombie == nil then
            if s.tries < TRIES then
                table.insert(queue, s)
            else
                s.state = "failed"
                report(s)
            end
            return
        end
        s.zombie = zombie
        s.state = "changing"
        if s.kind.name == PatientZero.name then
            Zombies.crown(zombie, cfg.hunt_health, not cfg.hunt_bullets)
        end
        local become = (s.kind :: any).become -- for those that do it their own way
        if become ~= nil then
            become(zombie)
        else
            Zombies.evolve(zombie, s.kind)
        end
    end, s.kind.gruesome, if s.kind.gruesome then s.kind.woman else nil)
end

-- The first hit, as in the hunt.
Events.on("hit", function(zombie)
    if not running() then
        return
    end
    for _, s in shown do
        if s.zombie == zombie and zombie.boss and (zombie :: any).rare == nil and not BigForm.done(zombie) then
            s.fight = true
            s.before = zombie.ped
            s.kind = in_look((BigForm.pick()), s.look)
            s.state = if in_game(s.kind.model) then "changing" else "big head"
            BigForm.grow(zombie, s.kind)
            Notices.say("Patient Zero is growing!")
            report(s)
        end
    end
end)

Events.on("no_body", function(zombie)
    for _, s in shown do
        if s.zombie == zombie or (s.zombie == nil and zombie.kind == s.kind) then
            s.state = if Kinds.keeps_body(s.kind) then SKIN_COMES else "costume"
            report(s)
        end
    end
end)

-- Powers --------------------------------------------------------------------------------------------------

-- The runners have no power of their own, so with all three looks they are passed over.
local function closest(player: string): Shown?
    local own = cfg.test_power == OWN and cfg.test_look == EVERY_LOOK and #shown > 1
    local x, y, z = Game.position(player)
    local best, away = nil, math.huge
    for _, s in shown do
        if x ~= nil and s.zombie ~= nil and s.state ~= "changing" and not (own and s.kind.gruesome) and Game.exists(s.zombie.ped) and not Game.dead(s.zombie.ped) then
            local sx, sy, sz = Game.position(s.zombie.ped)
            local d = if sx ~= nil then Game.distance(x, y, z, sx, sy, sz) else math.huge
            if d < away then
                best, away = s, d
            end
        end
    end
    return best
end

local function bring_person(x: number, y: number, z: number, i: number)
    local this_round = round
    spawner:spawn_async({ model = PEOPLE[(i - 1) % #PEOPLE + 1], x = x, y = y, z = z, behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
        if ped == nil then
            Host.log("test: nobody came to use the power on: " .. tostring(problem))
            return
        end
        spawner:untrack(ped)
        if this_round ~= round or not running() then
            Game.delete_ped(ped)
            return
        end
        table.insert(people, ped)
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
        Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
        Zombies.add_target(ped)
    end)
end

local function bring_other(x: number, y: number, z: number)
    local this_round = round
    Zombies.spawn(x, y, z, function(zombie)
        if zombie == nil then
            return
        elseif this_round ~= round or not running() then
            Zombies.remove(zombie)
            return
        end
        zombie.most_air = HELPER_AIR
        others[zombie] = true
        Zombies.hold(zombie, WAITS_FOR_HELPERS)
    end)
end

local function count_helpers(): number
    local n = #people
    for _ in others do
        n += 1
    end
    return n
end

local function test_power(player: string)
    if pending ~= nil or Game.now < busy_until then
        Notices.say("One moment, it is still busy")
        return
    end
    local s = closest(player)
    if s == nil then
        Notices.say(if #shown > 0 then "Wait until it is there" else "Show a zombie first")
        return
    end
    local zombie = s.zombie :: Zombies.Zombie
    local picked = powers[cfg.test_power]
    local _, at = find_kind(s.kind.name)
    s.kind.power = if picked ~= nil then picked.name elseif cast[at] ~= nil then cast[at].power else s.kind.power
    if s.kind.power == nil or label_of[s.kind.power] == nil then
        Notices.say(s.kind.name .. " has no power of their own. Pick one under Power")
        return
    end
    local needs = powers[label_of[s.kind.power]].needs
    remove_helpers()
    pending = { shown = s, needs = needs, wanted = 0, at = Game.now }
    if not cfg.test_helpers then
        return
    end
    local x, y, z = Game.position(zombie.ped)
    local px, py = Game.position(player)
    if x == nil or px == nil then
        return
    end
    local flat = math.max(0.1, Game.distance(x, y, 0, px, py, 0))
    local fx, fy = (px - x) / flat, (py - y) / flat;
    (pending :: any).wanted = HELPERS
    for i = 1, HELPERS do
        local side = (i - (HELPERS + 1) / 2) * 1.0
        if needs == "zombies" then
            bring_other(x - fx * ZOMBIES_AT + fy * side * 2, y - fy * ZOMBIES_AT - fx * side * 2, z)
        else
            bring_person(x + fx * PEOPLE_AT + fy * side, y + fy * PEOPLE_AT - fx * side, z, i)
        end
    end
end

-- Once the others are there.
local function fire_power(player: string)
    local p = pending :: any
    if count_helpers() < p.wanted and Game.now - p.at < WAITS_FOR_HELPERS then
        return
    end
    pending = nil
    local zombie = p.shown.zombie
    if zombie == nil or not Game.exists(zombie.ped) or Game.dead(zombie.ped) then
        return
    end
    local target = player
    if #people > 0 and Game.exists(people[1]) then
        target = people[math.ceil(#people / 2)]
    end
    busy_until = Game.now + BUSY
    for other in others do
        other.still_until = math.min(other.still_until, Game.now)
    end
    Host.log(string.format("test: %s uses %s on %d %s", p.shown.kind.name, p.shown.kind.power, count_helpers(), p.needs))
    Events.fire("use_power", zombie, target, player)
end

-- Every few moments ----------------------------------------------------------------------------------------

function Mode.start(_: string)
    Score.easy = true
    clear()
    set_rules()
    if not Score.practice and not want_next and not want_power and not want_boss and not want_colors and not want_bats and not want_rot and not want_blood and not want_parts and not want_grabs and want_these == nil then
        want_show = true
    end
end

local function keep_still(s: Shown)
    local zombie = s.zombie :: Zombies.Zombie
    if not cfg.test_freeze or s.fight or Game.now < busy_until then
        if s.held_ped ~= nil then
            s.held_ped = nil
            zombie.still_until = math.min(zombie.still_until, Game.now)
        end
        return
    end
    local new = s.held_ped ~= zombie.ped
    if new or Game.now - s.held_at > HOLD_EVERY then
        s.held_ped, s.held_at = zombie.ped, Game.now
        Zombies.hold(zombie, HOLD_EVERY * 2)
        if new then
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", zombie.ped, s.heading)
        end
    end
end

function Mode.thought(player: string)
    set_rules()
    for i = #shown, 1, -1 do
        local s = shown[i]
        local zombie = s.zombie
        if zombie ~= nil then
            if table.find(Zombies.list, zombie) == nil then
                table.remove(shown, i) -- killed
            else
                if s.kind.name == BIG_ONE and zombie.own_body and zombie.size == 1 and not BigForm.done(zombie) then
                    zombie.size = 4
                end
                if zombie.own_body and s.state ~= "our model" and s.state ~= "big head" and zombie.ped ~= s.before then
                    s.state = "our model"
                    report(s)
                end
                if s.state == SKIN_COMES and Skins.has(zombie) then
                    s.state = SKIN_IS_ON
                    report(s)
                end
                keep_still(s)
            end
        end
    end
    for zombie in table.clone(others) do
        if table.find(Zombies.list, zombie) == nil then
            others[zombie] = nil
        end
    end
    if #queue > 0 and Game.now >= next_at then
        next_at = Game.now + EVERY
        send(table.remove(queue, 1) :: Shown)
    end
    for _, s in shown do
        if s.state == "coming" and s.tries > 0 and Game.now - s.sent_at > GIVES_UP and not table.find(queue, s) then
            s.state = "failed"
            report(s)
        end
    end
    if pending ~= nil then
        fire_power(player)
    end
end

Events.on("tick", function(step)
    spawner:tick(step)
    if not running() then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) or Game.dead(player) then
        return
    end
    local free = kit == nil or not kit.busy()
    if want_clear then
        want_clear = false
        clear()
        Notices.say("All gone")
    elseif want_these ~= nil then
        local these = want_these
        want_these, want_show = nil, false
        show(player, these, GRUESOME)
    elseif want_show then
        want_show = false
        show_picked(player)
    elseif want_rot then
        want_rot = false
        show_rot(player)
    elseif want_colors then
        want_colors = false
        show_colors(player)
    elseif want_bats then
        want_bats = false
        show_bats(player)
    elseif want_blood then
        want_blood = false
        show_blood(player)
    elseif want_parts then
        want_parts = false
        show_parts(player)
    elseif want_grabs then
        want_grabs = false
        show_grabs(player)
    elseif want_boss then
        want_boss = false
        show_boss(player)
    elseif want_next or UseKey.pressed() then
        want_next = false
        show_next(player)
    elseif want_power or (free and Host.key_pressed(cfg.power_key)) then
        want_power = false
        test_power(player)
    end
    for _, pair in pairs_shown do
        keep_grabbing(pair)
    end
    for i = #parts, 1, -1 do
        local p = parts[i]
        if Game.now >= p.at then
            table.remove(parts, i)
            if Game.exists(p.zombie.ped) then
                p.part.show(p.zombie.ped)
                Host.log(string.format("blood part %s: bloody %s", p.part.name, tostring((Game.call("PED::_IS_BLOODY", "h->b", p.zombie.ped)))))
            end
        end
    end
    -- Where the names go.
    table.clear(labels)
    if not cfg.test_labels or kit == nil then
        return
    end
    local px, py, pz = Game.position(player)
    local function add(ped: string, name: string, about: string, good: boolean, taller: number)
        local x, y, z = nil, 0.0, 0.0
        if Game.exists(ped) then
            x, y, z = Game.position(ped)
        end
        if x == nil or px == nil then
            return
        end
        local away = Game.distance(x, y, z, px, py, pz)
        local sx, sy = Game.on_screen(x, y, z + math.max(OVERHEAD + taller, (Wear.tops[ped] or 0) + 0.05))
        if sx == nil then -- its head is above the screen, so the name goes along the top edge
            sx, sy = Game.on_screen(x, y, z)
            sy = 0
        end
        if sx ~= nil and away < LABEL_FROM then
            table.insert(labels, { x = sx * kit.draw.width(), y = math.max(sy * 1080, LABEL_TOP), name = name, about = about, good = good, away = away } :: any)
        end
    end
    for _, s in shown do
        if s.zombie ~= nil then
            add(s.zombie.ped, s.kind.name, string.format("%s: %s", s.look, s.state) .. (if s.zombie.boss then string.format(", %d%%", math.ceil(Zombies.health_left(s.zombie) * 100)) else ""), s.state == "our model" or s.state == SKIN_IS_ON, Zombies.taller(s.zombie))
        end
    end
    for zombie in others do
        local left = math.max(0, math.ceil(Zombies.lifespan(zombie) - zombie.breathed))
        local what = if zombie.gruesome then "Rotten" elseif zombie.color ~= nil then zombie.color.name else ""
        add(zombie.ped, bats[zombie] or what, if left < FOREVER / 100 then string.format("air %d s", left) else "", false, 0)
    end
    table.sort(labels, function(a: any, b: any)
        return a.away < b.away
    end)
    for i = #labels, LABELS + 1, -1 do
        labels[i] = nil
    end
end)

if kit ~= nil then
    Stage.hud(function()
        if not running() or kit.busy() then
            return
        end
        for _, l in labels do
            kit.draw.text(l.name, l.x, l.y - 54, { size = 24, face = "bold", color = Look.CREAM, align = "center" })
            kit.draw.text(l.about, l.x, l.y - 28, { size = 20, face = "bold", color = if l.good then Look.GOOD else Look.YELLOW, align = "center" })
        end
    end)
end

function Mode.stop()
    clear()
    want_these = nil
    want_show, want_next, want_clear, want_power, want_boss, want_colors, want_bats, want_rot, want_blood, want_parts, want_grabs = false, false, false, false, false, false, false, false, false, false, false
end
Events.on("unload", function()
    clear()
end)

function Mode.status(): string
    if #shown > 0 and #shown <= 3 then -- one zombie in each of its looks at most
        local words = {}
        for _, s in shown do
            table.insert(words, string.format("%s, %s: %s", s.kind.name, s.look, s.state))
        end
        return table.concat(words, "; ")
    end
    return string.format("%d here, %d on the way", #Zombies.list, #queue)
end

function Mode.card(): any
    local ours, costumes, failed = 0, 0, 0
    for _, s in shown do
        ours += if s.state == "our model" or s.state == SKIN_IS_ON then 1 else 0
        costumes += if s.state == "costume" then 1 else 0
        failed += if s.state == "failed" then 1 else 0
    end
    return {
        title = "Testing",
        stats = {
            { "Our models", string.format("%d of %d", ours, #shown), if #shown > 0 and ours == #shown then Look.TEAL else Look.INK },
            { "In a costume", costumes },
            { "Did not come", failed },
            { UseKey.name() .. " next, " .. cfg.power_key .. " power", "" },
        },
    }
end

-- For the guided test; see core/trial.luau ------------------------------------------------------------------

-- Everyone who was asked for is there, as far as they are going to be.
local function settled(): boolean
    for _, s in shown do
        if s.state == "coming" or s.state == "changing" then
            return false
        end
    end
    return #shown > 0
end

local steps, checks = {}, {}

local function add(name: string, ask: string, run: (string, number) -> boolean?)
    table.insert(steps, { name = name, run = run })
    table.insert(checks, { group = "Zombies", mode = "Testing", stage = name, ask = ask })
end

for _, kind in cast do
    add(kind.name, if kind.gruesome then kind.name .. ", for the Gruesome look. Bloody mouth and hands, with a green label?" else string.format(if table.find(Kinds.list, kind) then "%s, from the left: Cartoony, Base, Gruesome, and a runner. Do all look right, with green labels?" else "%s, Cartoony on the left and Base on the right. Do both look right, with green labels?", kind.name), function(player, try)
        if try == 1 then
            show(player, { kind }, EVERY_LOOK)
        end
        return settled()
    end)
    if kind.power ~= nil and label_of[kind.power] ~= nil and table.find(Kinds.list, kind) then
        local used = false
        add(kind.name .. "'s power", string.format("%s: %s. Did it work? Press %s to see it again.", kind.name, label_of[kind.power], cfg.power_key), function(player, try)
            if try == 1 then
                used = false
                show(player, { kind }, CARTOONY)
            elseif not used and settled() then
                used = true
                test_power(player)
            end
            return used and pending == nil
        end)
    end
end
add("Rotten skin", "Four gruesome ones. Give them 20 seconds. Is their skin pale and rotten, and do they wear nothing silly?", function(player, try)
    if try == 1 then
        show_rot(player)
    end
    return #Zombies.list > 0 and #queue == 0
end)
add("Patient Zero grows", "Hit Patient Zero. Does he turn into something much bigger, with more health?", function(player, try)
    if try == 1 then
        show_boss(player)
    end
    return settled()
end)

local characters = {}
for _, kind in cast do
    table.insert(characters, kind.name)
end

Mode.trial = {
    settings = { test_power = OWN, test_helpers = true, test_freeze = true, test_no_air = true, test_harmless = true, test_turn = false, test_labels = true },
    steps = steps,
    checks = checks,
    characters = characters,
}

return Mode
end

return function(name: string): any
    local part = made[name]
    if part == nil then
        part = parts[name]()
        made[name] = part
        parts[name] = nil -- it ran, so what only that needed can go
    end
    return part
end
