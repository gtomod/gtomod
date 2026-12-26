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
local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Places = require("@/core/joined_modes")("escort/places")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Settings = require("@/core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Vehicles = require("@/core/joined_2")("core/vehicles")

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
local Events = require("@/core/events")
local Game = require("@/core/game")
local Hold = require("@/core/joined")("core/hold")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Objects = require("@/core/joined_2")("core/objects")
local Places = require("@/core/joined_modes")("escort/places")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Settings = require("@/core/settings")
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

local Game = require("@/core/game")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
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
                Notices.say(string.format("The dry ice is melting. You have %d seconds", MELTS_IN))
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
local Game = require("@/core/game")
local Hold = require("@/core/joined")("core/hold")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Objects = require("@/core/joined_2")("core/objects")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Settings = require("@/core/settings")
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

local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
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

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Settings = require("@/core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Vehicles = require("@/core/joined_2")("core/vehicles")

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
end

parts["roam/haven"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The place survivors are sent to when most of the land is gone. The radio names a district, it is on the map, and the air
-- is good there for a while. Then it falls too, and there is another call.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Land = require("@/core/land")
local Map = require("@/core/land_map")
local Notices = require("@/ui/notices")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local NEAREST, FURTHEST = 600.0, 4500.0 -- metres
local THERE = 80.0 -- metres at which you have made it
local SAFE = 170.0 -- metres around it without new zombies
local NEXT_CALL = 60.0 -- seconds after one has fallen
local DROPS_EVERY = 4.0 -- seconds
local AMONG = 3 -- one of the closest so many

type Place = { name: string, x: number, y: number, z: number, mark: number?, reached: number? }

local cfg = Settings.values
local marks = Host.new_map_marks()
local Haven = {}
Haven.place = nil :: Place?
Haven.reached = 0 -- how many you have made it to

local next_call, next_drop = 0.0, 0.0
local before: string? = nil

local function unmark()
    local place = Haven.place
    if place ~= nil and place.mark ~= nil then
        marks:remove_blip(place.mark)
    end
    Haven.place = nil
end

function Haven.stop()
    unmark()
    next_drop = 0.0
    next_call, before, Haven.reached = 0.0, nil, 0
end

-- One of the closest districts that is not zombie land yet, else any.
local function choose(x: number, y: number): Place?
    local free, all = {}, {}
    for _, d in Map.districts :: any do
        local away = math.sqrt((d.meet[1] - x) ^ 2 + (d.meet[2] - y) ^ 2)
        if away >= NEAREST and away <= FURTHEST and d.name ~= before then
            local one = { d = d, away = away }
            table.insert(all, one)
            if not Land.owns(d.meet[1], d.meet[2]) then
                table.insert(free, one)
            end
        end
    end
    local list = if #free > 0 then free else all
    if #list == 0 then
        return nil
    end
    table.sort(list, function(a, b)
        return a.away < b.away
    end)
    local d = list[math.random(math.min(AMONG, #list))].d
    return { name = d.name, x = d.meet[1], y = d.meet[2], z = d.meet[3], mark = nil, reached = nil }
end

-- Whether the air is good here.
function Haven.at(x: number, y: number): boolean
    local place = Haven.place
    return place ~= nil and (place.x - x) ^ 2 + (place.y - y) ^ 2 < SAFE * SAFE
end

local function heal(player: string)
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    if type(most) == "number" and most > 0 then
        Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, most, Game.NOBODY, false, false)
    end
end

-- A few times a second. `calls` is whether it has come to that.
function Haven.tick(player: string, calls: boolean)
    local x, y = Game.position(player)
    if x == nil then
        return
    end
    local place = Haven.place
    if place == nil then
        if calls and Game.now >= next_call then
            place = choose(x, y)
            next_call = Game.now + NEXT_CALL
            if place ~= nil then
                place.mark = marks:add_coord_blip(place.x, place.y, place.z, { color = Host.MARK_GOAL, scale = 1.2 })
                Haven.place, before = place, place.name
                Events.fire("survivors", place.name)
                Notices.say(string.format("Survivors are asked to come to %s. It is on your map", place.name))
            end
        end
        return
    elseif not calls and place.reached == nil then -- you took back enough of the land
        unmark()
        return
    end
    if place.reached == nil then
        if (place.x - x) ^ 2 + (place.y - y) ^ 2 < THERE * THERE then
            place.reached = Game.now
            Haven.reached += 1
            next_drop = 0.0
            heal(player)
            Notices.say("You made it. The air is good here, so catch your breath")
        elseif Game.now >= next_call then
            next_call = Game.now + math.max(NEXT_CALL, cfg.roam_radio)
            Events.fire("survivors", place.name)
        end
    elseif #Zombies.list > 0 and Haven.at(x, y) and Game.now >= next_drop then -- those who came along
        next_drop = Game.now + DROPS_EVERY
        Zombies.clear()
    elseif Game.now - (place.reached :: number) >= cfg.roam_haven_for * 60 then
        Notices.say(place.name .. " has fallen too. Listen to the radio")
        unmark()
        next_call = Game.now + NEXT_CALL
    end
end

Events.on("tick", function()
    marks:tick()
end)
Events.on("unload", function()
    marks:cleanup()
end)

return Haven
end

return function(name: string): any
    local part = made[name]
    if part == nil then
        part = parts[name]()
        made[name] = part
    end
    return part
end
