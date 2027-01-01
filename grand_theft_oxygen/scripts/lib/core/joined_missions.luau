-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The missions of our quests, and the city that friends share in co-op. A part runs when it is first asked for.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["base/furnish_place"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: where the furniture in your hands goes. See base/furnish.

local Furniture = require("@/core/joined_tricks")("base/furniture")
local Game = require("@/core/joined_base")("core/game")
local Yard = require("@/core/joined_holdout")("base/yard")

local CITY, VEHICLES, THINGS = 1, 2, 16 -- of what a line can hit
local FROM_THE_STASH, FROM_A_BOARD, FROM_THE_RV, CAMP = 0.9, 1.0, 1.7, 12.0 -- metres
local REACH = 5.0 -- metres from you

local Place = {}

-- The first thing on a line: where it is and which way it faces. `not_this` does not count: it is in your hands.
function Place.probe(ax: number, ay: number, az: number, bx: number, by: number, bz: number, kinds: number, not_this: string?): any
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", ax, ay, az, bx, by, bz, kinds, not_this or Game.NOBODY, 7)
    if type(test) ~= "number" or test == 0 then
        return nil
    end
    local hit, at, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    if Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, at, normal, entity, false) ~= 2 or buffer.readi32(hit, 0) == 0 then
        return nil
    end
    local function three(b: buffer): (number, number, number)
        return buffer.readf32(b, 0), buffer.readf32(b, 4), buffer.readf32(b, 8)
    end
    local x, y, z = three(at)
    local nx, ny, nz = three(normal)
    if nx * nx + ny * ny + nz * nz < 0.5 then -- it was not told: down on the floor, or against something upright
        local dx, dy = ax - bx, ay - by
        local flat = math.sqrt(dx * dx + dy * dy)
        nx, ny, nz = 0, 0, 1
        if az - bz < flat * 0.7 then
            nx, ny, nz = dx / flat, dy / flat, 0
        end
    end
    return { x = x, y = y, z = z, nx = nx, ny = ny, nz = nz }
end

-- From next to you along the way the camera looks.
function Place.view(x: number, y: number, z: number): (number?, number, number, number, number, number, number)
    local cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local pitch, _, heading = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    if type(cx) ~= "number" or type(pitch) ~= "number" or type(heading) ~= "number" then
        return nil, 0, 0, 0, 0, 0, 0
    end
    local dx, dy, dz = -math.sin(heading) * math.cos(pitch), math.cos(heading) * math.cos(pitch), math.sin(pitch)
    local on = math.max(0, (x - cx) * dx + (y - cy) * dy + (z - cz) * dz)
    return cx + dx * on, cy + dy * on, cz + dz * on, dx, dy, dz, heading
end

-- Whether all four corners of it are on this side of the fence, the way it is turned.
function Place.fits(base: any, p: any, size: { number }): boolean
    local c, s = math.cos(p.heading), math.sin(p.heading)
    for _, a in { size[1], size[4] } do
        for _, b in { size[2], size[5] } do
            if not Yard.has(base, p.x + a * c - b * s, p.y + a * s + b * c, 0) then
                return false
            end
        end
    end
    return true
end

function Place.wrong(base: any, p: any, wall: boolean, x: number, y: number, z: number): string?
    local size = Furniture.size(p.model)
    local wide = math.max(size[4] - size[1], size[5] - size[2]) / 2
    if Game.distance(p.x, p.y, 0, base.sx, base.sy, 0) < FROM_THE_STASH and not wall then
        return "Not on top of your stash"
    end
    for _, one in base.walls do
        if Game.distance(p.x, p.y, 0, one.x, one.y, 0) < FROM_A_BOARD then
            return "Not at a boarded up door"
        end
    end
    if Yard.active(base) then
        if not Yard.has(base, p.x, p.y, if wall then -0.25 else 0.25) or not wall and not Place.fits(base, p, size) then
            return "Inside your fence"
        elseif not wall and not Yard.spare(base, p.x, p.y, math.clamp(wide, 0.2, 0.9)) then
            return "That is in the way between the RV and the gap"
        end
    elseif base.rv then
        local dx, dy = p.x - base.vx, p.y - base.vy
        local aside, along = dx * math.cos(base.vh) + dy * math.sin(base.vh), dy * math.cos(base.vh) - dx * math.sin(base.vh)
        if math.abs(aside) < FROM_THE_RV and math.abs(along) < 5 and not wall then
            return "Too close to the RV"
        elseif Game.distance(p.x, p.y, 0, base.vx, base.vy, 0) > CAMP then
            return "Too far from your RV"
        end
    end
    if not wall and p.up < 1.2 and Game.distance(x, y, 0, p.x, p.y, 0) < math.min(wide, 1.2) + 0.3 then
        return "Step back a bit"
    end
    return nil
end

-- The place for what you hold: on the floor or whatever else is under it, or flat on a wall.
function Place.for_it(base: any, h: any, model: string, x: number, y: number, z: number): (any, string?)
    local ghost = h.ghost.handle
    local ax, ay, az, dx, dy, dz = Place.view(x, y, z)
    if ax == nil then
        return nil, "Look where it should go"
    end
    local size = Furniture.size(model)
    local hit = Place.probe(ax, ay, az, ax + dx * REACH, ay + dy * REACH, az + dz * REACH, CITY + VEHICLES + THINGS, ghost)
    local p: any
    if h.kind.wall then
        if hit == nil or math.abs(hit.nz) > 0.5 then
            return nil, "Look at a wall, a fence or the side of the RV"
        end
        local heading = math.atan2(hit.nx, -hit.ny) + h.turn
        local c, s = math.cos(heading), math.sin(heading)
        local deep = 0.0 -- so far its furthest corner would be in the wall
        for _, a in { size[1], size[4] } do
            for _, b in { size[2], size[5] } do
                deep = math.max(deep, -((a * c - b * s) * hit.nx + (a * s + b * c) * hit.ny))
            end
        end
        p = { model = model, x = hit.x + hit.nx * (deep + 0.01), y = hit.y + hit.ny * (deep + 0.01), z = hit.z - (size[3] + size[6]) / 2 + h.lift, heading = heading, up = 1 }
    else
        local px, py = ax + dx * REACH, ay + dy * REACH
        local floor = hit
        if hit == nil or hit.nz < 0.6 then
            if hit ~= nil then -- at the foot of what you look at
                local off = math.max(size[4] - size[1], size[5] - size[2]) / 2 + 0.05
                px, py = hit.x + hit.nx * off, hit.y + hit.ny * off
            end
            local over = math.max(z + 0.4, if hit ~= nil and hit.z < z + 1.2 then hit.z + 0.1 else 0)
            floor = Place.probe(px, py, over, px, py, z - 3.5, CITY + VEHICLES + THINGS, ghost)
        end
        if floor == nil or floor.nz < 0.5 then
            return nil, "Look at the floor"
        end
        p = { model = model, x = floor.x, y = floor.y, z = floor.z - size[3] + h.lift, heading = h.heading + h.turn, up = 0 }
    end
    local ground = Place.probe(p.x, p.y, p.z + math.max(0.3, size[3] + 0.3), p.x, p.y, p.z - 4, CITY, ghost)
    p.up = if ground ~= nil then math.clamp(p.z - ground.z, -3, 6) else if h.kind.wall then 1 else 0
    return p, Place.wrong(base, p, h.kind.wall == true, x, y, z)
end

-- The ground there, from a place a bit over it.
function Place.ground(x: number, y: number, z: number): number?
    local hit = Place.probe(x, y, z + 1.3, x, y, z - 2.5, CITY)
    return if hit ~= nil then hit.z else nil
end

return Place
end

parts["core/peace"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The people on your side: those of your base, Bob, and whoever comes along with you. A punch or a bullet of yours that lands on
-- one by accident takes no health from them, and does not turn them against you or a friend. The game makes anybody fight back
-- who was hit, also those that it is told to leave alone, so it is looked at a few times a second.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")

local EVERY = 0.2
local STILL_ANGRY = 1.0 -- seconds after which one who goes on is stopped at once
local GONE = 3.0 -- seconds without a body before it is forgotten


type Own = { ped: string, health: number?, angry: number?, seen: number, group: any, noted: boolean? }

local cfg = Settings.values
local Peace = { calmed = 0 }
local own: { [string]: Own } = {}
local next_look = 0.0

function Peace.keep(ped: string)
    own[ped] = { ped = ped, health = nil, angry = nil, seen = Game.now, group = nil }
end

-- You, and the bodies that stand for your friends.
local function players(player: string): { string }
    local all = { player }
    for _, body in require("@/core/joined_quests")("core/stand_in").list do
        if body.ped ~= nil and Game.exists(body.ped) then
            table.insert(all, body.ped)
        end
    end
    return all
end

local function look(o: Own, all: { string })
    local ped = o.ped
    local group = Game.call("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", all[1])
    if type(group) == "number" and group ~= 0 and o.group ~= group then
        o.group = group -- the game asks this before it lets one shoot at another
        Game.call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", ped, group)
    end
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    local hit, angry = o.noted == true, false
    o.noted = nil
    for _, one in all do
        hit = hit or Game.call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", ped, one, true, true) == true
        angry = angry or Game.call("PED::IS_PED_IN_COMBAT", "h,h->b", ped, one) == true
    end
    if hit then
        Game.call("ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", ped)
        if type(now) == "number" and o.health ~= nil and now < o.health then
            now = o.health
            Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", ped, now, Game.NOBODY, false, false)
        end
    end
    o.health = if type(now) == "number" then now else nil
    if not angry then
        o.angry = nil
        return
    end
    if o.angry == nil then
        o.angry = Game.now
        Peace.calmed += 1
        Host.log("peace: one of your own people went for a player, and is calmed down")
        Game.call("TASK::CLEAR_PED_TASKS", "h,b->", ped, false)
    elseif Game.now - o.angry >= STILL_ANGRY then
        o.angry = Game.now
        Host.log("peace: they went on, so they are stopped at once")
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
    end
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
    Events.fire("calmed", ped)
end

Events.on("tick", function()
    if next(own) == nil or not cfg.own_people or Game.now < next_look then
        return
    end
    next_look = Game.now + EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    local all = players(player)
    for ped, o in own do
        if not Game.exists(ped) or Game.dead(ped) then
            if Game.now - o.seen > GONE then
                own[ped] = nil
            end
        else
            o.seen = Game.now
            look(o, all)
        end
    end
end)
Events.on("you_hurt", function(ped: string) -- core/conduct looked first, and wiped the game's note
    local o = own[ped]
    if o ~= nil then
        o.noted = true
    end
end)
Events.on("unload", function()
    table.clear(own)
end)

return Peace
end

parts["quests/run"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Plays a mission that is written down as a list of steps. A step is a table:
--
--   name     what it is called in the log
--   save     true: when you go down later on, you start again from here
--   enter    runs once when it begins, with m
--   think    runs every frame, with m, your ped and the seconds since the last frame. True goes on to the next step, and a name
--            to that one
--   skip     for test runs: brings you to where the step can be done, or does it. Without one the step is just passed over
--   leave    runs when it is over, however that happened
--
-- m holds what a mission knows: m.since (seconds in this step), m.data (for the mission, new with every try), m.facts (kept
-- for the whole quest, only text), m.trip (words, tasks, messages; see addons/detour.luau) and m.again (you have been down).

local City = require("@/core/joined_quests")("quests/city")
local Voice = require("@/core/joined_extras")("quests/voice")
local Companion = require("@/core/joined")("core/companion")
local Game = require("@/core/joined_base")("core/game")
local Gear = require("@/core/joined")("core/gear")
local Host = require("@/host")
local Kit = require("@/core/joined_quests")("quests/kit")
local Notices = require("@/core/joined_base")("ui/notices")

local THINK_EVERY = 0.1
local CALLS_EVERY = 8.0 -- seconds between two calls that somebody needs help
local friend, call_at = "off", 0.0

local Run = {}

function Run.new(spec: any): any
    local Mission: any = { name = spec.name, number = spec.number, of = spec.of, hour = spec.hour, opening = spec.opening, again = spec.again, mode = City.NAME }
    local m: any = { since = 0.0, data = {}, facts = {}, again = false }
    local current = 0
    local saved, saved_at = 1, nil :: any
    local next_think, stepped = 0.0, 0.0
    local skipped = false

    local function find(name: string): number
        for i, s in spec.steps do
            if s.name == name then
                return i
            end
        end
        error("no step is called " .. name)
    end

    local function go(to: number)
        local old = spec.steps[current]
        if old ~= nil and old.leave ~= nil then
            old.leave(m)
        end
        current, m.since, skipped = to, 0.0, false
        local s = spec.steps[to]
        if s == nil then
            return
        end
        Host.log(string.format("quest: %s, %s", spec.name, s.name))
        if s.save then
            saved, saved_at = to, Kit.you()
            if saved_at ~= nil then
                saved_at.z -= 1 -- your middle, and it is the ground that counts
            end
            local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
            if Game.exists(player) then
                Gear.second_wind(player) -- whole again, so that you never start from here badly hurt
            end
        end
        if s.enter ~= nil then
            s.enter(m)
        end
        Voice.step(spec.name, s.name)
    end

    -- Where you wake up: `from` is where you are, or where the last mission ended.
    -- The city only knows its streets around you, so you are brought near it first, with `anchor`.
    function Mission.anchor(from: any): any
        saved, saved_at, m.places = 1, nil, {}
        return if spec.anchor ~= nil then spec.anchor(m, from) else nil
    end

    function Mission.wake(from: any, first: boolean): any
        if first then
            m.first_at = Kit.off_the_road(spec.wake(m, from))
        end
        local s = spec.steps[saved]
        local at = if s.wake ~= nil then s.wake(m) else nil
        return at or saved_at or m.first_at
    end

    function Mission.start(trip: any)
        m.trip, m.facts, m.data, m.again = trip, trip.facts, {}, trip.tries > 1
        next_think, stepped, current = 0.0, 0.0, 0
        if spec.hour ~= nil then
            Kit.stays(spec.hour)
        end
        if spec.start ~= nil then
            spec.start(m)
        end
        Voice.step(spec.name, "wake", 1.5)
        go(saved)
    end

    function Mission.prepare(card: () -> { any })
        City.prepare(spec.name, { empty = spec.empty, rules = spec.rules }, function()
            local list = card()
            if spec.card ~= nil then
                for _, row in spec.card(m) do
                    table.insert(list, row)
                end
            end
            return list
        end)
    end

    function Mission.think(player: string, dt: number)
        m.since += dt
        stepped += dt
        if Game.now < next_think or spec.steps[current] == nil then
            return
        end
        next_think = Game.now + THINK_EVERY
        local step = stepped
        stepped = 0.0
        if Companion.state ~= friend then
            if Companion.state == "down" or friend == "down" then
                Host.log(string.format("quest: %s is %s", Companion.name(), if Companion.state == "down" then "down" else Companion.state))
            end
            friend, call_at = Companion.state, 0.0
        end
        if friend == "down" and Game.now >= call_at then
            call_at = Game.now + CALLS_EVERY
            Notices.warn(string.format("%s is down! Stand next to them for 3 seconds", Companion.name()))
        end
        if spec.think ~= nil and spec.think(m, player, step) == true then
            return -- it is over
        end
        local s = spec.steps[current]
        local answer = if s.think ~= nil then s.think(m, player, step) else true
        if spec.steps[current] ~= s or m.trip == nil then
            return
        elseif answer == true then
            go(current + 1)
        elseif type(answer) == "string" then
            go(find(answer))
        end
    end

    function Mission.frame()
        Kit.frame()
        if spec.frame ~= nil and m.trip ~= nil then
            spec.frame(m)
        end
    end

    function Mission.draw(draw: any)
        if spec.draw ~= nil and m.trip ~= nil then
            spec.draw(m, draw)
        end
        local s = spec.steps[current]
        if s ~= nil and s.draw ~= nil then
            s.draw(m, draw)
        end
    end

    function Mission.stop()
        local s = spec.steps[current]
        if s ~= nil and s.leave ~= nil then
            s.leave(m)
        end
        if spec.stop ~= nil and m.trip ~= nil then
            spec.stop(m)
        end
        current = 0
        Companion.close(true) -- whoever came with you, or there would be two of them the next time
        Kit.stop()
        m.trip = nil
    end

    -- For test runs: the first press brings you to where it goes on, the next one passes the step over.
    function Mission.skip(player: string)
        local s = spec.steps[current]
        if s == nil then
            return
        end
        m.trip.quiet()
        if s.skip ~= nil and not skipped then
            skipped = s.skip(m, player) ~= "more" -- a step with several parts is passed over part by part
        elseif current < #spec.steps then
            Host.log("quest: passed over " .. s.name)
            go(current + 1)
        end
    end

    function Mission.go(name: string) -- for the mission itself, out of a question
        go(find(name))
    end
    m.go = Mission.go

    function Mission.step(): string
        local s = spec.steps[current]
        return if s ~= nil then s.name else ""
    end

    Mission.bob_came = function() end
    Mission.steps = #spec.steps
    return Mission
end

-- Steps that many missions have --------------------------------------------------------------------

-- Somebody says something, and it goes on when they are done.
function Run.talk(name: string, who: string, lines: { string }, each: number?, before: ((any) -> ())?): any
    return {
        name = name,
        enter = function(m)
            if before ~= nil then
                before(m)
            end
            m.trip.say(who, lines, each or 4.5)
        end,
        think = function(m)
            return not m.trip.saying()
        end,
    }
end

-- Go somewhere. `where` gives the place, `reach` in metres.
function Run.reach(name: string, words: string, where: (any) -> any, reach: number, more: any?): any
    local s = more or {}
    local enter, think = s.enter, s.think
    s.name = name
    s.enter = function(m)
        m.trip.task(words, where(m))
        if enter ~= nil then
            enter(m)
        end
    end
    s.think = function(m, player, dt)
        if think ~= nil then
            local answer = think(m, player, dt)
            if answer ~= nil then
                return answer
            end
        end
        return Kit.away(where(m)) <= reach and (s.on_foot ~= true or not Game.in_vehicle(player))
    end
    s.skip = s.skip or function(m, player)
        m.trip.jump(player, where(m))
    end
    return s
end

return Run
end

parts["core/seats"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Who sits where in a vehicle, and putting a friend's body in the very seat that the friend has in their own game.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")

local WARPS = "VEHICLE::IS_SEAT_WARP_ONLY" -- a seat that nobody can get into through a door, such as one in the trunk
local MOVES_MOST = 3 -- times that a body is moved from a wrong seat to the right one

local Seats = {}
local told: { [string]: boolean } = {} -- vehicles whose seats are in the log
local placed: { [string]: { moves: number, said: boolean } } = {} -- by body

-- The last seat that it has. The one beside the wheel is 0, the wheel is -1.
function Seats.last(vehicle: string): number
    local most = Game.call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", vehicle)
    return if type(most) == "number" and most >= 0 and most <= 15 then most - 1 else -1
end

-- The seat somebody has there, with -1 for the wheel.
function Seats.of(vehicle: string, ped: string): number?
    for seat = -1, Seats.last(vehicle) do
        if Game.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", vehicle, seat) == ped then
            return seat
        end
    end
    return nil
end

local function is_free(vehicle: string, seat: number): boolean
    return Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", vehicle, seat) == true
end

local function has_door(vehicle: string, seat: number): boolean
    return not Host.has_native(WARPS) or Game.call(WARPS, "h,i32->b", vehicle, seat) ~= true
end

local function tell(vehicle: string)
    if told[vehicle] then
        return
    end
    told[vehicle] = true
    local words = {}
    for seat = 0, Seats.last(vehicle) do
        table.insert(words, seat .. (if has_door(vehicle, seat) then "" else " without a door") .. (if is_free(vehicle, seat) then "" else " taken"))
    end
    Host.log("coop: its seats beside the wheel: " .. (if #words > 0 then table.concat(words, ", ") else "none"))
end

-- The first one, if it is free, or the next that is. Never one without a door: some cars count one in the trunk, and legs stuck
-- out of it.
function Seats.free(vehicle: string, first: number?): number?
    local last = Seats.last(vehicle)
    if first ~= nil and first >= 0 and first <= last and is_free(vehicle, first) then
        return first
    end
    for seat = 0, last do
        if is_free(vehicle, seat) and has_door(vehicle, seat) then
            return seat
        end
    end
    return nil
end

-- Puts a body where the friend sits. Their own game knows the seat, so it counts also when this one doesn't call it free, as it
-- does for a moment after somebody has been put there. Who ended up in a wrong one is moved. True: it sits, or is about to.
function Seats.put(ped: string, vehicle: string, wanted: number?, name: string): boolean
    local now = Seats.of(vehicle, ped)
    local p = placed[ped]
    if p == nil then
        p = { moves = 0, said = false }
        placed[ped] = p
    end
    if now == nil and Game.in_vehicle(ped) then
        return true -- the game doesn't say which, so it is left alone
    elseif now ~= nil and (now == wanted or wanted == nil or p.moves >= MOVES_MOST) then
        if not p.said then
            p.said = true
            local x, y, z = Game.position(ped)
            local cx, cy, cz = Game.position(vehicle)
            local h = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", vehicle)
            if x ~= nil and cx ~= nil and type(h) == "number" then
                local dx, dy = x - cx, y - cy
                Host.log(string.format("coop: %s sits there, %.1f m to the right, %.1f m ahead and %.1f m up of its middle", string.format(name, now), dx * math.cos(h) + dy * math.sin(h), dy * math.cos(h) - dx * math.sin(h), z - cz))
            end
        end
        return true
    end
    tell(vehicle)
    local seat = nil
    if wanted ~= nil and wanted >= 0 and wanted <= Seats.last(vehicle) then
        local other = Game.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", vehicle, wanted)
        seat = if is_free(vehicle, wanted) or not Game.exists(other) then wanted else nil
    end
    if seat == nil and now == nil then
        seat = Seats.free(vehicle)
    end
    if seat == nil then
        return now ~= nil
    elseif now ~= nil then
        p.moves += 1
        Host.log(string.format("coop: %s, it was in seat %d", string.format(name, seat), now))
    else
        p.moves, p.said = 0, false
    end
    Host.step("step: seat " .. string.format(name, seat))
    Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, vehicle, seat)
    return true
end

require("@/core/joined_base")("core/events").on("unload", function()
    table.clear(told)
    table.clear(placed)
end)
require("@/core/joined_extras_2")("core/coop").on("over", function()
    table.clear(told)
    table.clear(placed)
end)
return Seats
end

parts["core/close_look"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The vehicles that stand in for the host's traffic, and those of friends, in full detail before you meet them. The game keeps
-- what a script has made in its far-away shape for long: white, without windows and without any light, until you are beside it.
-- So it is asked for the full one early. The engine runs too, a vehicle whose driver hasn't come yet has no lights otherwise.

local City = require("@/core/shared_city")("core/shared_city")
local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Looks = require("@/core/joined")("core/car_looks")
local StandIn = require("@/core/joined_quests")("core/stand_in")

local ASK, IS, FURTHER = "VEHICLE::REQUEST_VEHICLE_HIGH_DETAIL_MODEL", "VEHICLE::IS_VEHICLE_HIGH_DETAIL", "VEHICLE::SET_VEHICLE_LOD_MULTIPLIER"
local RUNS, START = "VEHICLE::GET_IS_VEHICLE_ENGINE_RUNNING", "VEHICLE::SET_VEHICLE_ENGINE_ON"
local WITHIN, TIMES = 150.0, 2.5 -- metres; so many times as far as the game would
local EVERY, AT_ONCE, LOG_EVERY = 1.0, 4, 60.0 -- seconds; vehicles a frame; seconds

local Close = { on = true }
local seen: { [string]: { next: number, further: boolean } } = {}
local count = { full = 0, far = 0, nearest = math.huge, started = 0 }
local next_log = 0.0

local function look_after(vehicle: string, drives: boolean, x: number, y: number, z: number): boolean
    local one = seen[vehicle]
    if one ~= nil and Game.now < one.next then
        return false
    end
    one = one or { next = 0.0, further = false }
    seen[vehicle] = one
    one.next = Game.now + EVERY
    local vx, vy, vz = Game.position(vehicle)
    local away = if vx ~= nil then Game.distance(x, y, z, vx, vy, vz) else math.huge
    if away > WITHIN or not Looks.whole(vehicle) then
        return true
    end
    if drives and Host.has_native(RUNS) and Game.call(RUNS, "h->b", vehicle) == false then
        count.started += 1
        Game.call(START, "h,b,b,b->", vehicle, true, true, false)
    end
    if not one.further then
        one.further = true
        if Host.has_native(FURTHER) then
            Game.call(FURTHER, "h,f32->", vehicle, TIMES)
        end
    end
    if Host.has_native(IS) and Game.call(IS, "h->b", vehicle) == true then
        count.full += 1
        return true
    end
    count.far += 1
    count.nearest = math.min(count.nearest, away)
    Game.call(ASK, "h->", vehicle)
    return true
end

Events.on("tick", function()
    if not Close.on or not Coop.is_on() or not Host.has_native(ASK) then
        return
    end
    local x, y, z = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if x == nil then
        return
    end
    local done = 0
    for _, copy in City.copies do
        if done >= AT_ONCE then
            break
        elseif copy.vehicle ~= nil and Game.exists(copy.vehicle) and look_after(copy.vehicle, copy.driver ~= nil, x, y, z) then
            done += 1
        end
    end
    for _, body in StandIn.list do
        local ride = body.ride
        if ride ~= nil and ride.ready and ride.vehicle ~= nil and Game.exists(ride.vehicle) then
            look_after(ride.vehicle, false, x, y, z)
        end
    end
    if Game.now >= next_log then
        next_log = Game.now + LOG_EVERY
        for vehicle in seen do
            if not Game.exists(vehicle) then
                seen[vehicle] = nil
            end
        end
        if count.full + count.far > 0 then
            Host.log(string.format("coop: vehicles looked at in full detail %d times, in their far-away shape %d times%s, engines started %d", count.full, count.far, if count.far > 0 then string.format(", the nearest at %.0f m", count.nearest) else "", count.started))
        end
        count.full, count.far, count.nearest, count.started = 0, 0, math.huge, 0
    end
end)
Coop.on("bodies", function(options: any)
    if type(options.sharp) == "boolean" then
        Close.on = options.sharp
    end
end)
local function forget()
    table.clear(seen)
end
Coop.on("over", forget)
Events.on("unload", forget)
return Close
end

parts["core/aim"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A friend's body points its gun where the friend does. The game only lets a body aim while it walks somewhere, and takes 1.5 s to
-- raise the weapon. So it gets a goal some way off and is left alone with it. That is found by, and after, LuzLink's aim.cpp (MIT,
-- notice in core/car_looks). People move their aim all the time, and a new order for each move let the gun hang down. So the body
-- is told to aim at a thing that nobody sees, and that thing goes where the friend looks.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Objects = require("@/core/joined_2")("core/objects")

local AT_IT, AT_PLACE = "TASK::TASK_GO_TO_COORD_WHILE_AIMING_AT_ENTITY", "TASK::TASK_GO_TO_COORD_WHILE_AIMING_AT_COORD"
local THING = "prop_am_soda_ecola_can_01a"
local FULL_AUTO = 0xC6EE6B4C -- a firing pattern of the game
local AHEAD, LEAST = 1.6, 1.5 -- seconds of their way, and metres
local KEEPS, LASTS, RAISES = 0.5, 4.0, 2.5 -- seconds: never a new order sooner, always after, and when the gun isn't up by then
local ARRIVES = 0.6 -- metres
local SWINGS, SWINGS_FAR = math.cos(0.35), math.cos(1.2) -- with the gun up, and while it is still on its way up
local OFF = 8.0 -- metres from the body to the thing
local FAILS = 3 -- orders in a row without the gun up, and the thing is given up
local FINDS = 3.0 -- seconds for the thing to come
local SAYS = 30.0

local Aim = { things = true }
type Mark = { object: any, since: number, ready: boolean, gone: boolean? }
local marks: { [number]: Mark } = {}
local fails = 0
local said: { [number]: { aims: number, up: number, orders: number, next: number } } = {}

-- The thing for this friend, once it is there. Frozen, unseen, and nothing touches it.
local function thing(slot: number, x: number, y: number, z: number): string?
    if not Aim.things or not Host.has_native(AT_IT) then
        return nil
    end
    local m = marks[slot]
    if m == nil then
        m = { object = Objects.create(THING, x, y, z - 4), since = Game.now, ready = false }
        m.object.hidden = true
        marks[slot] = m
    end
    local object = m.object
    if object.handle == nil and Game.now - m.since < FINDS then
        object.handle = Objects.find(object) or Objects.find(object, 5.0)
    end
    if object.handle == nil or not Game.exists(object.handle) then
        if Game.now - m.since > 20 then -- taken away by the game: another one
            Objects.remove(object)
            marks[slot] = nil
        end
        return nil
    end
    if not m.ready then
        m.ready = true
        Game.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", object.handle, false)
        Game.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", object.handle, false, false, false)
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", object.handle, true)
    end
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", object.handle, x, y, z, false, false, false, 0.0)
    return object.handle
end

-- Each frame while they aim. `s` is what core/moves knows of the body, `s.order` the last one it got.
function Aim.at(slot: number, s: any, place: any, doing: any)
    local x, y, z = Game.position(s.ped)
    if x == nil then
        return
    end
    local ax, ay, az = doing.x - x, doing.y - y, doing.z - z - 0.45 -- from its chest
    local far = math.max(math.sqrt(ax * ax + ay * ay + az * az), 0.01)
    ax, ay, az = ax / far, ay / far, az / far
    local off = math.min(far, OFF)
    local mark = thing(slot, x + ax * off, y + ay * off, z + 0.45 + az * off)
    local up = Game.call("PED::_IS_PED_AIMING", "h->b", s.ped) == true
    local t = said[slot]
    if t == nil then
        t = { aims = 0, up = 0, orders = 0, next = Game.now + SAYS }
        said[slot] = t
    end
    t.aims += 1
    t.up += if up then 1 else 0
    if Game.now >= t.next then
        Host.log(string.format("coop: slot %d aims, its gun was up in %d of 100 looks, %d orders, %s", slot, math.floor(t.up * 100 / t.aims + 0.5), t.orders, if mark ~= nil then "at a thing" else "at a place"))
        said[slot] = nil
    end
    local o = s.order
    if o ~= nil then
        local age = Game.now - o.at
        if up and not o.up then
            o.up = true
            fails = if o.mark ~= nil then 0 else fails
        end
        if age < KEEPS then
            return
        end
        local arrives = Game.distance(o.x, o.y, 0, x, y, 0) < ARRIVES
        local late = not up and age >= RAISES
        local swung = o.mark == nil and o.ax * ax + o.ay * ay + o.az * az < (if up then SWINGS else SWINGS_FAR)
        local better = o.mark ~= mark and mark ~= nil and not up
        if not arrives and not late and not swung and not better and (age < LASTS or up and o.mark ~= nil) then
            return
        elseif late and o.mark ~= nil and not o.up then
            fails += 1
            if fails >= FAILS then
                Aim.things = false
                Host.log("coop: a friend's gun doesn't come up for the unseen thing, so it is aimed at places again")
                mark = nil
            end
        end
    end
    local gx, gy = place.x + place.vx * AHEAD, place.y + place.vy * AHEAD
    if Game.distance(gx, gy, 0, x, y, 0) < LEAST then
        local flat = math.max(math.sqrt(ax * ax + ay * ay), 0.01)
        gx, gy = x + ax / flat * LEAST, y + ay / flat * LEAST
    end
    s.order = { x = gx, y = gy, ax = ax, ay = ay, az = az, at = Game.now, mark = mark }
    t.orders += 1
    local speed = if math.sqrt(place.vx * place.vx + place.vy * place.vy) > 2.2 then 2.0 else 1.0
    if mark ~= nil then
        Game.call(AT_IT, "h,v3,h,f32,f32,i32,i32,u32,h->", s.ped, gx, gy, place.z, mark, speed, 0.3, 0, 0, FULL_AUTO, Game.NOBODY)
    else
        Game.call(AT_PLACE, "h,v3,v3,f32,f32,i32,i32,u32,h->", s.ped, gx, gy, place.z, doing.x, doing.y, doing.z, speed, 0.3, 0, 0, FULL_AUTO, Game.NOBODY)
    end
end

local function clear()
    for slot, m in table.clone(marks) do
        Objects.remove(m.object)
        marks[slot] = nil
    end
    table.clear(said)
    Aim.things, fails = true, 0
end
Aim.clear = clear
Events.on("unload", clear)
local Coop = require("@/core/joined_extras_2")("core/coop")
Coop.on("over", clear)
Coop.on("left", function(slot: number)
    if marks[slot] ~= nil then
        Objects.remove(marks[slot].object)
        marks[slot] = nil
    end
end)
return Aim
end

parts["core/horde"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Friends who are zombies together, in "Play as the zombie" and in the quests where you are one. The host's game keeps the air of
-- each friend, as modes/last_breath does with their breath: everybody has their own, a bite fills that of whoever bit, and cans,
-- the horde and bad air are good for all. Out of air you go down and a friend can help you up, the host too. And bites are counted
-- for each player, in the place of kills.
--
--   host to all  "hmist <x> <y> <z> <reach>|..."   in metres: where the air is bad, which is good for you. Said again and again.

local Coop = require("@/core/joined_extras_2")("core/coop")
local City = require("@/core/shared_city")("core/shared_city")
local Down = require("@/core/shared_city")("core/down")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Roles = require("@/core/shared_city")("core/roles")
local Stage = require("@/core/joined_base")("ui/stage")
local UseKey = require("@/core/joined_2")("core/use_key")
local Zombies = require("@/core/zombies")

local BACK = 0.35 -- of your air, once you are up again
local WARN_AT = 10.0 -- seconds of air
local FILLS = 12.0 -- seconds of air for every second in bad air
local FALLS_EVERY, TELLS_EVERY, MIST_EVERY, MIST_LASTS = 3.0, 1.0, 3.0, 8.0 -- seconds
local GONE = 1.5 -- seconds without a word from them: they were down
local HAZE = 45 -- percent, without any air
local REACH = 3.0 -- metres at which a friend reads that they can bite
local MISTS = 6

type Breath = { left: number, at: number, tell_at: number, falls_at: number, warned: boolean }

local Horde = { on = true } -- the host's setting
local most = 60.0
local breaths: { [number]: Breath } = {}
local begun = false
local fell_at = -math.huge
local mist_at = 0.0

function Horde.begin(seconds: number)
    table.clear(breaths)
    most, begun, fell_at = math.max(seconds, 5), true, -math.huge
    Down.horde = Horde.on
    Events.fire("bites_begin")
end
function Horde.begun(): boolean
    return begun
end
function Horde.stop()
    if begun then
        begun = false
        Down.horde = false
        table.clear(breaths)
        Coop.tell(nil, "hmist ")
    end
end

local function breath_of(slot: number): Breath
    local b = breaths[slot]
    if b == nil then
        b = { left = most, at = Game.now, tell_at = 0.0, falls_at = 0.0, warned = false }
        breaths[slot] = b
    end
    return b
end

-- Four times a second for each friend on their feet. `uses`: seconds of air for each second; `mist`: they stand in bad air.
function Horde.friend(m: any, uses: number, mist: boolean)
    if not Horde.on then
        return
    end
    local b = breath_of(m.slot)
    local since = Game.now - b.at
    b.at = Game.now
    if since > GONE then
        b.left = math.max(b.left, most * BACK)
    end
    since = math.min(since, 1)
    b.left = math.clamp(b.left + since * (if mist then FILLS else -uses), 0, most)
    if b.left <= 0 and Game.now >= b.falls_at then
        b.falls_at, b.tell_at = Game.now + FALLS_EVERY, 0.0
        Host.log(string.format("horde: %s has no air left", m.name))
        Roles.say(m.slot, "The air got you. Somebody of your horde can help you up")
        Roles.hurt(m.slot, 100)
    end
    local low = b.left <= WARN_AT
    if low and not b.warned and b.left > 0 then
        Roles.say(m.slot, "You can hardly breathe. Bite somebody!")
    end
    b.warned = low
    if Game.now >= b.tell_at then
        b.tell_at = Game.now + TELLS_EVERY
        local short = 1 - b.left / most
        Roles.mine(m.slot, "Air left", string.format("%d s", math.ceil(b.left)), if b.left <= 0 then 0 else HAZE * short * short * short) -- you can see while you lie there
    end
end

function Horde.left(slot: number): number? -- in seconds
    local b = breaths[slot]
    return if b ~= nil then b.left else nil
end
function Horde.feed(slot: number, seconds: number)
    local b = breath_of(slot)
    b.left = math.min(most, b.left + seconds)
    b.tell_at = 0.0
end
function Horde.feed_all(seconds: number)
    for slot in breaths do
        Horde.feed(slot, seconds)
    end
end

-- The host's own air is gone, or they lie there. True: that is not the end, for a friend can help them up.
function Horde.catches(player: string, z: any): boolean
    if Down.since == nil and Game.now - fell_at > FALLS_EVERY then
        if not (Horde.on and Down.on) or #Roles.others() == 0 or Game.in_vehicle(player) then
            return false
        end
        fell_at = Game.now
        Host.log("horde: you have no air left, and friends are there")
        Notices.say("The air got you. Somebody of your horde can help you up")
        local full = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
        if type(full) == "number" and full > 0 then -- core/down sees it, and you go down
            Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, math.max(1, math.floor(full * 0.05)), Game.NOBODY, false, false)
        end
    end
    z.breathed = math.min(z.breathed, Zombies.lifespan(z) * (1 - BACK))
    return true
end
function Horde.rests(): boolean -- you lie there: no air is used, and nobody is bitten
    return Down.since ~= nil
end

-- Where the air is bad, for friends to see: the nearest ones to you that still are.
function Horde.mists(patches: { any })
    if not Horde.on or Game.now < mist_at or #Roles.others() == 0 then
        return
    end
    mist_at = Game.now + MIST_EVERY
    local words = {}
    for _, patch in patches do
        local at = patch.at
        if patch.on and #words < MISTS and at ~= nil and at.x ~= nil then
            table.insert(words, string.format("%.1f %.1f %.1f %.0f", at.x, at.y, at.z, patch.reach))
        end
    end
    Coop.tell(nil, "hmist " .. table.concat(words, "|"))
end

Coop.on("left", function(slot: number)
    breaths[slot] = nil
end)
Coop.on("bodies", function(options: any)
    if type(options.own_air) == "boolean" then
        Horde.on = options.own_air
        Down.horde = begun and Horde.on
    end
end)

-- What a friend sees ------------------------------------------------------------------------------------

local seen: { { x: number, y: number, z: number, reach: number, mark: number } } = {}
local seen_till, next_puff, next_look = 0.0, 0.0, 0.0
local marks = Host.new_map_marks()
local air: string? = nil
local prey = false -- somebody to bite is close enough

local function unsee()
    for _, one in seen do
        marks:remove_blip(one.mark)
    end
    table.clear(seen)
end
local function see(text: string)
    local new = {}
    for x, y, z, reach in string.gmatch(text, "(%-?[%d%.]+) (%-?[%d%.]+) (%-?[%d%.]+) (%d+)") do
        local ax, ay, az, far = tonumber(x), tonumber(y), tonumber(z), tonumber(reach)
        if ax ~= nil and ay ~= nil and az ~= nil and far ~= nil and #new < MISTS then
            table.insert(new, { x = ax, y = ay, z = az, reach = math.clamp(far, 1, 50) })
        end
    end
    seen_till = Game.now + MIST_LASTS
    local same = #new == #seen
    for i, one in new do
        same = same and math.abs(one.x - seen[i].x) + math.abs(one.y - seen[i].y) < 1
    end
    if same then
        return
    end
    unsee()
    for _, one in new do
        (one :: any).mark = marks:add_coord_blip(one.x, one.y, one.z, { color = Host.MARK_YELLOW, scale = 0.8 })
        table.insert(seen, one :: any)
    end
end
local function forget()
    unsee()
    air, prey = nil, false
end

Coop.on("event", function(slot: number, text: string)
    if slot ~= 0 or Coop.state ~= "guest" then
        return
    elseif string.sub(text, 1, 6) == "hmist " then
        see(string.sub(text, 7))
    elseif string.sub(text, 1, 15) == "rmine Air left=" then
        air = string.match(text, "=([^=]*)=")
    elseif text == "rend" then
        forget()
    end
end)
Coop.on("ready", forget)
Coop.on("over", function()
    forget()
    Horde.stop()
end)

-- Anybody alive within reach, who isn't one of us.
local function look()
    prey = false
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y, z = nil, 0.0, 0.0
    if Game.exists(player) and not Game.dead(player) and not Game.in_vehicle(player) then
        x, y, z = Game.position(player)
    end
    if x == nil then
        return
    end
    for _, copy in City.copies do
        if copy.kind == "p" and copy.ped ~= nil and not copy.down and Game.exists(copy.ped) and not Game.dead(copy.ped) then
            local px, py, pz = Game.position(copy.ped)
            if px ~= nil and Game.distance(x, y, z, px, py, pz) <= REACH then
                prey = true
                return
            end
        end
    end
end

Events.on("tick", function()
    if Coop.state ~= "guest" then
        return
    end
    marks:tick()
    if #seen > 0 and Game.now > seen_till then
        unsee()
    end
    if Game.now >= next_look then
        next_look = Game.now + 0.25
        if Down.calm and Down.since == nil then
            look()
        else
            prey = false
        end
    end
    if #seen > 0 and Game.now >= next_puff then
        next_puff = Game.now + 0.12
        local one = seen[math.random(#seen)]
        local turned, off = math.random() * math.pi * 2, math.sqrt(math.random()) * one.reach
        Puffs.add({ x = one.x + math.cos(turned) * off, y = one.y + math.sin(turned) * off, z = one.z + 0.3, vz = 0.4, life = 2.2, size = 1.3, thick = 0.7, color = Look.BREATH_DEEP })
    end
end)
Events.on("unload", function()
    marks:cleanup()
end)

if Host.screens ~= nil then
    local kit = Host.screens
    Stage.hud(function()
        if Coop.state ~= "guest" or not Down.calm or kit.busy() then
            return
        end
        if prey then
            kit.draw.text(UseKey.name() .. "  BITE", kit.draw.width() / 2, 760, { size = 28, face = "heavy", color = Look.YELLOW, align = "center" })
        end
        if air ~= nil and Down.since == nil then
            kit.draw.rect(kit.draw.width() / 2 - 120, 968, 240, 44, Look.INK)
            kit.draw.text("AIR: " .. air, kit.draw.width() / 2, 974, { size = 26, face = "heavy", color = Look.CREAM, align = "center" })
        end
    end)
end

return Horde
end

parts["core/bots"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Bots: up to three players who aren't real, to try a full game of four alone. Each has a connection of its own to your game, over
-- the network of this PC only and without a code (native/coop_bots.h), and says on it what a real friend's game would say. So
-- everything here treats them as friends. They are for testing, and only there when you ask for them.
--
-- What each does: goes where you went, drives your last drive again and again, crashes, fights the zombies near you, rides along
-- with you, stands still, leaves and comes back.

local Coop = require("@/core/joined_extras_2")("core/coop")
local City = require("@/core/shared_city")("core/shared_city")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Down = require("@/core/shared_city")("core/down")
local StandIn = require("@/core/joined_quests")("core/stand_in")
local Turned = require("@/core/zombies").part("core/turned")

local TURN = "All of it in turn"
local JOBS = { "Follow you", "Fight", "Drive laps", "Crash", "Ride with you", "Stand still", "Leave and come back", "Show every move" }
local TURNS = 40.0 -- seconds for each
local SAYS_EVERY = 0.05
local KEEPS = 180.0 -- seconds of your way
local BEHIND_CAR, BEHIND_FOOT = 2.5, 1.2 -- seconds, for each place in the row
local GAP_CAR, GAP_FOOT = 9.0, 1.8 -- metres
local LAP_LEAST = 8.0 -- seconds of driving, for a lap
local CRASH_EVERY, CRASH_TAKES = 14.0, 2.6
local SHOT_EVERY, SHOTS_FOR_ONE = 0.8, 3
local FIGHTS_WITHIN = 9.0 -- close, or a shotgun leaves no hole, and nobody sees what it does
local BLAST_EVERY, BLAST_KIND = 25.0, 38
local MARKS_EVERY = 4 -- zombies, for each bot
local FULL, LIES, HEALS_AFTER = 100, 45.0, 25.0
local AWAY = 8.0 -- seconds
local COMES_IN = 12.0 -- seconds for the way in, before it tries again
local SHOTGUN = 0x73C0E6BD -- they all have one, for its wounds
local HOLE = "o %.0f %.0f" -- through the chest, the way the shot goes
local CARS = { "0x98616824B640027A -1.0 587b20f4", "0xFC18EF4CCE88602D -1.0 587b20f4", "0x98616824B640027A -1.0 28231e82" }
local WOUNDS = { { "b 0 0 9 12", "k 1" }, { "b 0 3 24 33", "t 0", "g 2" }, { "b 1 9 -14 56", "l 4 13 -95 30 1" }, { "b 0 2 10 42", HOLE, "t 1", "g 2" } }

type Step = { at: number, v: { number }, drives: string }
type Bot = {
    n: number, name: string, slot: number, asked: number, away: number, job: string, since: number,
    v: { number }, said: { [number]: string }, health: number, hurt: number, down_at: number,
    at: number, lap: { Step }?, next_shot: number, shots: number, foe: number?, foe_shots: number, kills: number, next_blast: number,
    asks: { [string]: boolean }, next_ask: number, next_bite: number, own_car: string?,
    blows: number?, jumps: number?, part: string?, next_move: number?, helps: number?, turned: any?, low: number?, bang: { at: number, x: number, y: number, z: number }?,
}

local Bots = { wanted = 0, does = TURN, jobs = JOBS, turn = TURN }
Bots.list = {} :: { [number]: Bot }
local trail: { Step } = {}
local next_say, turns_from = 0.0, 0.0

local function say(b: Bot, text: string)
    Coop.ask("bot", string.format("%d %s", b.n, text))
end
local function share(b: Bot, channel: number, text: string)
    if b.said[channel] ~= text then
        b.said[channel] = text
        say(b, string.format("state %d %s", channel, text))
    end
end
local function tell(b: Bot, text: string)
    say(b, "event 0 " .. text)
end
local function tell_all(b: Bot, text: string)
    say(b, "event 255 " .. text)
end

local function numbers(text: string): { number }
    local v = {}
    for word in string.gmatch(text, "%-?%d+") do
        table.insert(v, tonumber(word) :: number)
    end
    return v
end
local function in_car(s: Step): boolean
    return s.v[9] % 4 >= 2 and string.sub(s.drives, 1, 2) == "0x"
end
local function apart(a: { number }, b: { number }): number
    return Game.distance(a[2] / 100, a[3] / 100, a[4] / 100, b[2] / 100, b[3] / 100, b[4] / 100)
end

-- Your way, as you told it to the others.
local function look_at_you()
    local text = Coop.said[0]
    local v = if text ~= nil then numbers(text) else {}
    if #v < 10 then
        return
    end
    local last = trail[#trail]
    if last ~= nil and last.v[1] == v[1] then
        return
    end
    table.insert(trail, { at = Game.now, v = v, drives = Coop.said[1] or "none" })
    if #trail > KEEPS / SAYS_EVERY + 200 then
        trail = table.move(trail, 201, #trail, 1, {})
    end
end

-- Your last drive, without the standing about at its ends.
local function last_drive(): { Step }?
    local to = #trail
    while to > 0 and not (in_car(trail[to]) and apart(trail[to].v, trail[math.max(1, to - 10)].v) > 1) do
        to -= 1
    end
    local from = to
    while from > 1 and in_car(trail[from - 1]) and trail[from].at - trail[from - 1].at < 1 do
        from -= 1
    end
    if to < 1 or trail[to].at - trail[from].at < LAP_LEAST then
        return nil
    end
    return table.move(trail, from, to, 1, {})
end

local function find(list: { Step }, at: number): Step
    local low, high = 1, #list
    while low < high do
        local mid = (low + high + 1) // 2
        if list[mid].at <= at then
            low = mid
        else
            high = mid - 1
        end
    end
    return list[low]
end

-- A place around you that is this one's own.
local function beside(b: Bot, v: { number }, far: number): { number }
    local angle = b.n * 2.1 + 0.6
    local p = table.clone(v)
    p[2] += math.cos(angle) * far * 100
    p[3] += math.sin(angle) * far * 100
    return p
end

local function stand(b: Bot)
    b.v[6], b.v[7], b.v[8] = 0, 0, 0
end

local works: { [string]: (b: Bot, you: Step) -> () } = {}

works["Stand still"] = function(b)
    stand(b)
end

works["Follow you"] = function(b, you)
    local behind = if in_car(you) then BEHIND_CAR else BEHIND_FOOT
    local gap = if in_car(you) then GAP_CAR else GAP_FOOT
    local newest = Game.now - behind * b.n
    if b.at < trail[1].at or newest - b.at > 20 then
        b.at = newest
    end
    -- Never into your back: it waits until there is room.
    local try = math.min(newest, b.at + SAYS_EVERY * 1.6)
    local s = find(trail, try)
    if in_car(s) and not in_car(you) and apart(s.v, you.v) < GAP_CAR * b.n then -- you got out: no car on yours
        b.at = math.max(b.at, try)
        return stand(b)
    end
    if (in_car(you) or try > b.at and in_car(s)) and apart(s.v, you.v) < gap * b.n then
        stand(b)
        if in_car(you) and apart(b.v, you.v) < 3 then -- not inside your car: behind it
            local turned = you.v[5] / 1000
            b.v[2] = you.v[2] + math.sin(turned) * gap * b.n * 100
            b.v[3] = you.v[3] - math.cos(turned) * gap * b.n * 100
        end
        return
    end
    b.at = math.max(b.at, try)
    if in_car(s) then
        b.v = table.clone(s.v)
        share(b, 1, b.own_car or CARS[b.n])
    elseif string.sub(s.drives, 1, 4) == "with" then -- you sit in somebody's
        stand(b)
    else
        b.v = beside(b, s.v, GAP_FOOT)
        b.v[9] = 0
        share(b, 1, "none")
    end
end

works["Drive laps"] = function(b, you)
    if b.lap == nil then
        b.lap = last_drive()
        b.at = 0
        if b.lap == nil then
            works["Follow you"](b, you)
            return
        end
    end
    local lap = b.lap :: { Step }
    local long = lap[#lap].at - lap[1].at
    -- One after the other, and a moment at the end of each lap.
    local t = (Game.now - b.since - b.n * 4) % (long + 3)
    local s = find(lap, lap[1].at + t)
    b.v = table.clone(s.v)
    if t > long then
        stand(b)
    end
    share(b, 1, b.own_car or CARS[b.n])
end

works["Crash"] = function(b, you)
    works["Drive laps"](b, you)
    local t = (Game.now - b.since) % CRASH_EVERY
    if b.v[9] % 4 < 2 or t > CRASH_TAKES then
        return
    end
    local part = t / CRASH_TAKES -- up, once over, and down again
    b.v[4] += math.sin(part * math.pi) * 350
    b.v[8] = math.floor(math.cos(part * math.pi) * 500)
    b.v[11] = math.floor((b.v[11] or 0) + math.sin(part * math.pi) * 700)
    b.v[12] = math.floor((b.v[12] or 0) + (if part < 0.5 then part else part - 1) * 2 * math.pi * 1000)
end

works["Ride with you"] = function(b, you)
    if not in_car(you) then
        works["Follow you"](b, you)
        return
    end
    share(b, 1, string.format("with %d %d", Coop.slot, b.n - 1))
    b.v = table.clone(you.v)
end

-- You are down: it stands next to you until you are up, as a friend would.
local HELPS_FOR = 5.0 -- seconds
local function helps(b: Bot, you: Step): boolean
    if Down.since == nil then
        b.helps = nil
        return false
    end
    if b.helps == nil or apart(b.v, you.v) > 3 then
        b.helps = b.helps or Game.now
        b.v = beside(b, you.v, 1)
        b.v[9] = 0
    end
    stand(b)
    share(b, 1, "none")
    if Game.now - b.helps > HELPS_FOR then
        b.helps = nil
        tell(b, "up")
        Host.log("bots: " .. b.name .. " helps you up")
    end
    return true
end

-- You are zombies together: it goes up to the nearest person and bites them, as a friend does with the key.
local BITES_WITHIN, GOES_FOR, RUNS, BITE_AGAIN = 1.6, 40.0, 4.0, 3.0 -- metres, metres, metres a second, seconds
local function bites(b: Bot, you: Step)
    if apart(b.v, you.v) > GOES_FOR or b.v[9] % 4 >= 2 then
        b.v = beside(b, you.v, 3)
        b.v[9] = 0
    end
    stand(b)
    share(b, 1, "none")
    local best, far, bx, by, bz = nil, GOES_FOR, 0.0, 0.0, 0.0
    for _, one in City.shared do
        if one.kind == "p" and Game.exists(one.handle) and not Game.dead(one.handle) and not Game.in_vehicle(one.handle) then
            local x, y, z = Game.position(one.handle)
            local d = if x ~= nil then Game.distance(x, y, z, b.v[2] / 100, b.v[3] / 100, b.v[4] / 100) + (one.id + b.n) % 3 * 2 else math.huge
            if d < far then
                best, far, bx, by, bz = one.id, d, x, y, z
            end
        end
    end
    if best == nil then
        return
    end
    local dx, dy = bx - b.v[2] / 100, by - b.v[3] / 100
    local off = math.sqrt(dx * dx + dy * dy)
    b.v[5] = math.floor(math.atan2(-dx, dy) * 1000 + 0.5)
    if off > BITES_WITHIN then
        b.v[6], b.v[7] = dx / off * RUNS * 100, dy / off * RUNS * 100
        b.v[2] += b.v[6] * SAYS_EVERY
        b.v[3] += b.v[7] * SAYS_EVERY
        b.v[4] += (bz * 100 - b.v[4]) * 0.1
    elseif Game.now >= b.next_shot then
        b.next_shot = Game.now + BITE_AGAIN
        b.blows = ((b.blows or 0) + 1) % 1000
        tell(b, "rdo")
        Host.log(string.format("bots: %s bites person %d", b.name, best))
    end
    share(b, 12, string.format("%x 0 %d %d %d 0 0 0 -1", 0xA2719263, b.shots, b.blows or 0, b.jumps or 0))
end

local function nearest(b: Bot): (number?, number, number, number)
    local best, far = nil, FIGHTS_WITHIN
    local bx, by, bz = 0, 0, 0
    for _, one in City.shared do
        if one.kind == "z" and one.z ~= nil and Game.exists(one.handle) and not Game.dead(one.handle) then
            local taken = false
            for _, other in Bots.list do
                taken = taken or (other ~= b and other.foe == one.id)
            end
            local x, y, z = Game.position(one.handle)
            local d = if x ~= nil and not taken then Game.distance(x, y, z, b.v[2] / 100, b.v[3] / 100, b.v[4] / 100) else math.huge
            if d < far then
                best, far, bx, by, bz = one.id, d, x, y, z
            end
        end
    end
    return best, bx, by, bz
end

works["Fight"] = function(b, you)
    if in_car(you) or string.sub(you.drives, 1, 4) == "with" then
        works["Follow you"](b, you)
        return
    end
    if helps(b, you) then
        return
    elseif StandIn.calm then
        bites(b, you)
        return
    end
    local goes = apart(b.v, you.v)
    if goes > 25 or b.v[9] % 4 >= 2 then
        b.v = beside(b, you.v, 3)
        b.v[9] = 0
    end
    stand(b)
    share(b, 1, "none")
    local id, x, y, z = nearest(b)
    if id == nil then
        share(b, 12, string.format("%x 0 %d %d %d 0 0 0 100", SHOTGUN, b.shots, b.blows or 0, b.jumps or 0))
        return
    end
    if id ~= b.foe then
        b.foe, b.foe_shots, b.next_shot = id, 0, Game.now + 1.5 -- they have to raise the weapon
        if (b.kills + b.n) % MARKS_EVERY == 0 then
            tell_all(b, string.format("ping z %d %d %d %d", id, math.round(x * 100), math.round(y * 100), math.round(z * 100)))
        end
    end
    local dx, dy = x - b.v[2] / 100, y - b.v[3] / 100
    b.v[5] = math.floor(math.atan2(-dx, dy) * 1000 + 0.5)
    if Game.now >= b.next_shot then
        b.next_shot = Game.now + SHOT_EVERY
        b.shots = (b.shots + 1) % 1000
        b.foe_shots += 1
        local wounds = WOUNDS[(b.kills + b.n) % #WOUNDS + 1]
        if b.foe_shots < SHOTS_FOR_ONE then
            tell_all(b, string.format("zgore %d %s", id, wounds[1]))
            tell(b, string.format("zhit %d 25", id))
        else
            for i = 2, #wounds do
                local far = math.max(math.sqrt(dx * dx + dy * dy), 0.01)
                tell_all(b, string.format("zgore %d %s", id, if wounds[i] == HOLE then string.format(HOLE, dx / far * 100, dy / far * 100) else wounds[i]))
            end
            local head = string.sub(wounds[2], 1, 1) == "k"
            tell(b, string.format("tkill %d 0%d0", id, if head then 1 else 0))
            tell(b, string.format("zdead %d", id))
            b.kills += 1
            Host.log("bots: " .. b.name .. " has killed zombie " .. id .. ", " .. string.sub(wounds[2], 1, 1))
            b.foe = nil
        end
        if b.n == 3 and Game.now >= b.next_blast and Game.distance(x, y, z, you.v[2] / 100, you.v[3] / 100, you.v[4] / 100) > 12 then
            b.next_blast = Game.now + BLAST_EVERY
            tell_all(b, string.format("boom %d %.0f %.0f %.0f", BLAST_KIND, x * 100, y * 100, z * 100))
        end
    end
    share(b, 12, string.format("%x 1 %d %d %d %.0f %.0f %.0f 100", SHOTGUN, b.shots, b.blows or 0, b.jumps or 0, x * 100, y * 100, z * 100 + 40))
end

-- One move after another, to look at how each of them comes across.
local MOVES: { { name: string, lasts: number, marks: number, every: number?, runs: number? } } = {
    { name = "sprints", lasts = 6, marks = 32, runs = 6.5 }, { name = "tackles", lasts = 2, marks = 8 }, { name = "punches", lasts = 6, marks = 0, every = 1.0 },
    { name = "jogs", lasts = 5, marks = 16, runs = 3.6 }, { name = "jumps", lasts = 5, marks = 0, every = 1.6 }, { name = "climbs", lasts = 2, marks = 64 },
    { name = "walks", lasts = 5, marks = 0, runs = 1.5 }, { name = "ducks", lasts = 4, marks = 2 }, { name = "throws", lasts = 9, marks = 1, every = 4.0 },
    { name = "aims and shoots on foot", lasts = 6, marks = 1, every = 0.4, runs = 1.5 },
}
local THROWN, PISTOL, BARE, FLIES_FOR, CIRCLE = 0xC24E18BF, 0x9FCAD864, 0xA2719263, 1.6, 4.0
works["Show every move"] = function(b, you)
    if in_car(you) then
        works["Follow you"](b, you)
        return
    end
    local all = 0
    for _, m in MOVES do
        all += m.lasts
    end
    local t, m = (Game.now - b.since) % all, MOVES[1]
    for _, one in MOVES do
        m = one
        if t < one.lasts then
            break
        end
        t -= one.lasts
    end
    if b.part ~= m.name then
        b.part, b.next_move = m.name, Game.now + 0.6
        Host.log(string.format("bots: %s %s", b.name, m.name))
    end
    share(b, 1, "none")
    stand(b)
    b.v[9] = 0
    if apart(b.v, you.v) > 25 then
        b.v = beside(b, you.v, 5)
    end
    if m.runs ~= nil then -- round in a circle, to its left
        local h = b.v[5] / 1000 + m.runs / CIRCLE * SAYS_EVERY
        local vx, vy = -math.sin(h) * m.runs, math.cos(h) * m.runs
        b.v[5] = math.floor(math.atan2(math.sin(h), math.cos(h)) * 1000)
        b.v[2] += vx * SAYS_EVERY * 100
        b.v[3] += vy * SAYS_EVERY * 100
        b.v[6], b.v[7] = vx * 100, vy * 100
    end
    local h = b.v[5] / 1000
    local x, y, z = b.v[2] / 100 - math.sin(h) * 12, b.v[3] / 100 + math.cos(h) * 12, b.v[4] / 100
    if m.every ~= nil and Game.now >= (b.next_move or 0) then
        b.next_move = Game.now + m.every
        if m.name == "punches" then
            b.blows = ((b.blows or 0) + 1) % 1000
        elseif m.name == "jumps" then
            b.jumps = ((b.jumps or 0) + 1) % 1000
        else
            b.shots = (b.shots + 1) % 1000
            if m.name == "throws" then
                b.bang = { at = Game.now + FLIES_FOR, x = x, y = y, z = z }
            end
        end
    end
    if b.bang ~= nil and Game.now >= b.bang.at then
        tell_all(b, string.format("boom %d %.0f %.0f %.0f", BLAST_KIND, b.bang.x * 100, b.bang.y * 100, b.bang.z * 100))
        b.bang = nil
    end
    local weapon = if m.name == "throws" then THROWN elseif m.marks % 2 == 1 then PISTOL else BARE
    share(b, 12, string.format("%x %d %d %d %d %.0f %.0f %.0f %d", weapon, m.marks, b.shots, b.blows or 0, b.jumps or 0, x * 100, y * 100, z * 100, if weapon == BARE then -1 else 100))
end

local function goes(b: Bot, seconds: number)
    say(b, "go")
    b.slot, b.away = 0, Game.now + seconds
    b.asked = 0
    table.clear(b.said)
end
local function come(b: Bot)
    b.away, b.asked = 0, Game.now
    say(b, "come " .. b.name)
end

works["Leave and come back"] = function(b)
    stand(b)
    if Game.now - b.since > 6 and Game.now - b.since < 6 + SAYS_EVERY * 4 then
        Host.log("bots: " .. b.name .. " leaves for a while")
        goes(b, AWAY)
    end
end

-- As a friend's game asks for the looks and wounds of what it has made.
local function ask(b: Bot)
    if Game.now < b.next_ask then
        return
    end
    b.next_ask = Game.now + 0.3
    for _, one in City.shared do
        local key = one.kind .. one.id
        if not b.asks[key] then
            b.asks[key] = true
            if one.kind == "c" then
                tell(b, "zlook " .. one.id)
                tell(b, "zdam " .. one.id)
                return
            elseif one.kind == "z" then
                tell(b, "zask " .. one.id)
                return
            end
        end
    end
end

-- Nobody came in time: it turns, as a friend would, and goes for you and the other bots until its time is over.
local TBITE, TURNED_AGAIN, FLOORED = 25, 3.0, 8.0 -- percent, seconds, seconds
local function loses(b: Bot, percent: number)
    b.health = math.max(0, b.health - math.clamp(percent, 0, FULL))
    b.hurt = Game.now
    if b.health == 0 then
        b.down_at = Game.now
        Host.log("bots: " .. b.name .. " is down")
        tell_all(b, "shout 1")
    end
end
local function turned(b: Bot, you: Step)
    local t = b.turned :: any
    if Game.now >= t.till or not Turned.may() then
        b.turned, b.health = nil, FULL
        Host.log("bots: " .. b.name .. " is human again")
        tell_all(b, "turned 0")
        return
    end
    stand(b)
    if t.floored ~= nil then
        if Game.now >= t.floored then
            t.floored, t.life = nil, FULL
            tell_all(b, "turned 1")
        end
        return
    end
    share(b, 1, "none")
    local best, far, prey = nil :: { number }?, math.huge, nil :: Bot?
    if Down.since == nil and not Down.turned then
        best, far = you.v, apart(b.v, you.v)
    end
    for _, other in Bots.list do
        if other ~= b and other.turned == nil and other.health > 0 and other.v[1] ~= nil and apart(b.v, other.v) < far then
            best, far, prey = other.v, apart(b.v, other.v), other
        end
    end
    if best == nil then
        return
    elseif far > 60 then
        b.v = beside(b, best, 12)
        b.v[9] = 0
    end
    local dx, dy = (best[2] - b.v[2]) / 100, (best[3] - b.v[3]) / 100
    local off = math.max(math.sqrt(dx * dx + dy * dy), 0.01)
    b.v[5] = math.floor(math.atan2(-dx, dy) * 1000 + 0.5)
    if off > BITES_WITHIN then
        b.v[6], b.v[7] = dx / off * RUNS * 100, dy / off * RUNS * 100
        b.v[2] += b.v[6] * SAYS_EVERY
        b.v[3] += b.v[7] * SAYS_EVERY
        b.v[4] += (best[4] - b.v[4]) * 0.1
    elseif Game.now >= t.bites then
        t.bites = Game.now + TURNED_AGAIN
        b.blows = ((b.blows or 0) + 1) % 1000
        if prey ~= nil then
            loses(prey, TBITE)
        else
            tell(b, "tbite")
        end
    end
    share(b, 12, string.format("%x 0 %d %d %d 0 0 0 -1", 0xA2719263, b.shots, b.blows or 0, b.jumps or 0))
end

-- In the shared city a friend's own game says when a zombie bites them. So a bot has to say it too.
local REACH, BITES_EVERY, BITE = 1.5, 5.0, 20 -- metres, seconds, percent
local function bitten(b: Bot)
    if StandIn.calm or b.turned ~= nil or b.health <= 0 or Game.now - b.hurt < BITES_EVERY or Game.now < b.next_bite or b.v[9] % 4 >= 2 then
        return
    end
    b.next_bite = Game.now + 0.5
    for _, one in City.shared do
        if one.kind == "z" and Game.exists(one.handle) and not Game.dead(one.handle) then
            local x, y, z = Game.position(one.handle)
            if x ~= nil and Game.distance(x, y, z, b.v[2] / 100, b.v[3] / 100, b.v[4] / 100) < REACH then
                loses(b, BITE)
                return
            end
        end
    end
end

local function lives(b: Bot)
    bitten(b)
    if b.health <= 0 then
        stand(b)
        if Turned.may() and Game.now - b.down_at > Down.time then
            b.health, b.turned = FULL, { till = Game.now + Turned.time, life = FULL, bites = Game.now + 2, floored = nil }
            Host.log("bots: " .. b.name .. " has turned")
            tell_all(b, "turned 1")
        elseif Game.now - b.down_at > LIES then
            b.health = FULL
        end
    elseif b.health < FULL and Game.now - b.hurt > HEALS_AFTER then
        b.health = math.min(FULL, b.health + 10)
        b.hurt = Game.now - HEALS_AFTER + 3
    end
end

local function job_of(b: Bot): string
    if Bots.does ~= TURN then
        return Bots.does
    end
    return JOBS[(math.floor((Game.now - turns_from) / TURNS) + b.n * 2 - 2) % (#JOBS - 1) + 1] -- the last one only when it is asked for
end

local function run(b: Bot, you: Step)
    local job = job_of(b)
    if job ~= b.job then
        Host.log(string.format("bots: %s, %s", b.name, job))
        b.job, b.since, b.lap, b.foe = job, Game.now, nil, nil
    end
    if b.v[1] == nil then
        b.v = beside(b, you.v, 3)
        b.v[9] = 0
    end
    lives(b)
    if b.turned ~= nil then
        turned(b, you)
    elseif b.health > 0 then
        works[job](b, you)
        if b.v[9] % 4 < 2 and not in_car(you) and apart(b.v, you.v) < 12 and math.abs(b.v[4] - you.v[4]) > 100 then -- it took its place while you still fell or stood lower
            b.low = b.low or Game.now
            if Game.now - b.low > 1.5 then
                b.v[4] = you.v[4]
            end
        else
            b.low = nil
        end
    end
    if b.slot == 0 then
        return
    end
    ask(b)
    local v = b.v
    v[1] = math.floor(Game.now * 1000)
    v[9] = (v[9] // 2) * 2 + (if b.health <= 0 then 1 else 0)
    v[10] = math.floor(b.health)
    local words = {}
    for i = 1, if v[9] >= 2 and #v >= 12 then 12 else 10 do
        table.insert(words, string.format("%.0f", v[i]))
    end
    share(b, 0, table.concat(words, " "))
    share(b, 15, "1")
end

local function new(n: number): Bot
    return {
        n = n, name = "Bot " .. n, slot = 0, asked = 0, away = 0, job = "", since = 0, v = {}, said = {}, health = FULL, hurt = 0, down_at = 0, at = 0,
        next_shot = 0, shots = 0, foe_shots = 0, kills = 0, next_blast = 0, asks = {}, next_bite = 0, next_ask = 0,
    }
end

Events.on("tick", function()
    if Bots.wanted == 0 or Coop.state ~= "hosting" or Game.now < next_say then
        return
    end
    next_say = Game.now + SAYS_EVERY
    look_at_you()
    local you = trail[#trail]
    if you == nil then
        return
    end
    for n = 1, Bots.wanted do
        local b = Bots.list[n]
        if b == nil then
            b = new(n)
            Bots.list[n] = b
        end
        if b.slot ~= 0 then
            run(b, you)
        elseif Game.now >= b.away and (b.asked == 0 or Game.now - b.asked > COMES_IN) then
            come(b)
        end
    end
end)

Coop.on("bot", function(n: any, text: any)
    local b = Bots.list[tonumber(n) or 0]
    if b == nil or type(text) ~= "string" then
        return
    end
    local slot = string.match(text, "^in (%d+)$")
    if slot ~= nil then
        b.slot = tonumber(slot) :: number
        b.v, b.health, b.turned = {}, FULL, nil
        b.job = ""
        table.clear(b.said)
        table.clear(b.asks)
        Host.log(string.format("bots: %s is in, slot %d", b.name, b.slot))
        return
    elseif text == "gone" then
        if b.slot ~= 0 then
            Host.log("bots: " .. b.name .. " has lost its place")
        end
        b.slot, b.asked, b.away = 0, 0, Game.now + 5
        return
    end
    local from, what, rest = string.match(text, "^event (%d+) (%a+) ?(.*)$")
    if from ~= "0" then
        return
    elseif (what == "bite" or what == "rhurt") and b.health > 0 then
        loses(b, tonumber(rest) or 0)
    elseif what == "thurt" and b.turned ~= nil then
        local t = b.turned :: any
        t.life -= tonumber(rest) or 0
        if t.life <= 0 and t.floored == nil then
            t.floored = Game.now + FLOORED
            Host.log("bots: " .. b.name .. " is knocked down")
            tell_all(b, "turned 2")
        end
    elseif what == "turover" and b.turned ~= nil then
        (b.turned :: any).till = 0
    elseif what == "tbite" and b.turned == nil and b.health > 0 then
        loses(b, TBITE)
    elseif what == "up" and b.health == 0 then
        b.health, b.hurt = FULL / 2, Game.now
        Host.log("bots: " .. b.name .. " was helped up")
    elseif what == "wears" or what == "dead" then -- they dress like you, and have your dead skin
        tell_all(b, what .. " " .. rest)
    end
end)

Events.on("started", function() -- a new game begins with everybody on their feet, like you
    for _, b in Bots.list do
        if b.health <= 0 then
            b.health, b.hurt = FULL, Game.now
        end
    end
end)

function Bots.stop()
    for n, b in Bots.list do
        if Coop.is_on() then
            say(b, "go")
        end
        Bots.list[n] = nil
    end
    Bots.wanted = 0
    trail = {}
end
Coop.on("bots", function(many: any, does: any)
    local n = math.clamp(tonumber(many) or 0, 0, 3)
    if type(does) == "string" and (does == TURN or works[does] ~= nil) then
        if does ~= Bots.does then
            turns_from = Game.now
        end
        Bots.does = does
    end
    if n == 0 then
        if Bots.wanted > 0 then
            Bots.stop()
        end
        return
    end
    if Bots.wanted == 0 then
        turns_from = Game.now
        Host.log(string.format("bots: %d of them, %s", n, Bots.does))
    end
    for at = n + 1, 3 do
        if Bots.list[at] ~= nil then
            say(Bots.list[at], "go")
            Bots.list[at] = nil
        end
    end
    Bots.wanted = n
end)
-- A shotgun for the player, to try what it does to zombies.
local function take_shotgun()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) and not Game.dead(player) then
        local Gear = require("@/core/joined")("core/gear")
        local _, answer = Gear.give({ name = "Shotgun", weapon = SHOTGUN, gun = true }, player)
        Gear.hold(SHOTGUN)
        Game.call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", player, SHOTGUN, true, 0, false, false, 0)
        Notices.say("Shotgun: " .. answer)
    end
end
Coop.on("bots gun", take_shotgun)
-- Your own headshot, without having to aim: the nearest one falls as if you had shot it in the head.
local HEADSHOT_WITHIN = 25.0
Coop.on("bots head", function()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y, height = Game.position(player)
    if x == nil or Game.dead(player) then
        return
    end
    if Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", player) ~= SHOTGUN then
        take_shotgun() -- with bare hands it would be a blow
    end
    local Kinds = require("@/core/joined_base")("core/kinds")
    local best, far = nil, HEADSHOT_WITHIN
    for _, z in require("@/core/zombies").list do
        local zx, zy, zz = Game.position(z.ped)
        if zx ~= nil and not Game.dead(z.ped) and not Kinds.is_ours(z.ped) then
            local away = Game.distance(x, y, height, zx, zy, zz)
            if away < far then
                best, far = z, away
            end
        end
    end
    if best == nil then
        Notices.say("Nobody near enough")
        return
    end
    Host.log(string.format("bots: your headshot, zombie %s, %.0f m away", tostring(best.id), far))
    require("@/core/joined_screens")("core/hits").through_head(best, 10000, player)
end)
-- While the bots are there your own car can drive by itself, on the roads, for a long try without anybody at the wheel.
local OWN_SPEEDS = { Calmly = 16.0, Fast = 55.0 } -- metres a second
local OWN_WAYS = { Calmly = 0x104083, Fast = 0x10413C } -- how the game drives: with the traffic, or around it
local OWN_LOOKS, OWN_STUCK = 1.0, 6.0 -- seconds between looks, and standing still for that long gets a new order
local own_drives = "Off"
local own_at, own_since = 0.0, nil :: number?
local own_in: string? = nil
Coop.on("bots drive", function(how: any)
    local was = own_drives
    own_drives = if OWN_SPEEDS[how] ~= nil then how else "Off"
    if own_drives ~= "Off" and own_drives ~= was then
        own_in = nil -- a new order
    end
end)
Events.on("tick", function()
    if Game.now < own_at and own_at - Game.now <= OWN_LOOKS then
        return
    end
    own_at = Game.now + OWN_LOOKS
    local wanted = Bots.wanted > 0 and own_drives ~= "Off"
    if not wanted and own_in == nil then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local vehicle = if Game.exists(player) and not Game.dead(player) and Game.in_vehicle(player) then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else nil
    if vehicle == nil or not Game.exists(vehicle) or Game.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", vehicle, -1) ~= player then
        own_in = nil
        return
    elseif not wanted then
        own_in = nil
        Game.call("TASK::CLEAR_PED_TASKS", "h->", player)
        return
    end
    local vx, vy = Game.call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", vehicle, -1)
    local stands = type(vx) == "number" and type(vy) == "number" and vx * vx + vy * vy < 1
    own_since = if stands then own_since or Game.now else nil
    if own_in == vehicle and (own_since == nil or Game.now - own_since < OWN_STUCK) then
        return
    end
    own_in, own_since = vehicle, nil
    Host.step("bots: your car drives by itself, " .. own_drives)
    Game.call("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,i32,b->", player, vehicle, OWN_SPEEDS[own_drives], OWN_WAYS[own_drives], false)
end)
Coop.on("over", function()
    table.clear(Bots.list)
    Bots.wanted = 0
    trail = {}
end)

return Bots
end

parts["quests/infected"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- You as one of them, for The Other Side. The biting, the button for it, the cars and the speed are those of modes/zombie.luau;
-- the air is counted here: open air costs you, bad air gives it back, wind takes a lot. And your thoughts get shorter with it.

local Body = require("@/core/joined_modes")("modes/zombie") :: any
local City = require("@/core/joined_quests")("quests/city")
local Voice = require("@/core/joined_extras")("quests/voice")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Kit = require("@/core/joined_quests")("quests/kit")
local Look = require("@/core/joined_screens")("ui/look")
local Zombies = require("@/core/zombies")

local FILLS = 12.0 -- seconds of air for every second in bad air
local DRESS_AT = 2.5
local THOUGHT_EVERY = 38.0

local Infected = {}

-- In a co-op game your friends are of the horde too: they look it, nobody of it hunts them, and they can bite.
local Horde = require("@/core/joined_missions")("core/horde")
local for_friends = { job = "You are one of them too. Press {key} next to somebody to bite them. It gives you air, and purple mist does as well", friend_calm = true, friend_does = Body.friend_does }

Infected.bites = 0 -- people you or your horde bit in this mission
local patches: { any } = {}
local on, dressed = false, false
local since, next_thought, last_thought = 0.0, 0.0, 0
local hits = 0.0
local counted: { [any]: boolean } = {}

-- Everybody counts once, whether you or one of your horde had them. With you it counts from the teeth on.
local held_at = -math.huge
function for_friends.friend(m: any)
    local z, mist = Zombies.you, false
    for _, patch in patches do
        mist = mist or patch.on and Game.distance(m.x, m.y, m.z, patch.at.x, patch.at.y, patch.at.z) <= patch.reach + 1
    end
    local held = Game.now - held_at < 0.3 and not Infected.in_patch() -- while you read, or hold on to somebody, nobody suffocates
    Horde.friend(m, if z ~= nil and not held then z.air_use else 0, mist)
end

local function count(ped: any)
    if on and ped ~= nil and not counted[ped] then
        counted[ped] = true
        Infected.bites += 1
        Voice.say("effort")
    end
end

Events.on("bitten", function(_, victim)
    count(victim)
end)
Events.on("teeth", function(z, victim)
    if z ~= nil and z == Zombies.you then
        count(victim)
    end
end)

function Infected.start(player: string, air: number)
    Body.guest = true -- nobody's land is won in a quest
    Body.start(player)
    City.rule("slow_rise", false) -- your friends get up at once
    require("@/core/shared_city")("core/roles").instead = for_friends
    on, dressed, since, next_thought, hits = true, false, 0.0, THOUGHT_EVERY, 0.0 -- the thoughts go on where they were
    table.clear(counted)
    Infected.bites = 0
    table.clear(patches)
    local z = Zombies.you
    if z ~= nil then
        z.most_air = air / math.max(0.5, City.level().bite) -- less of it when it is set to hard
        Horde.begin(Zombies.lifespan(z))
    end
end

function Infected.stop()
    if on then
        on = false
        require("@/core/shared_city")("core/roles").instead = nil
        Horde.stop()
        table.clear(patches)
        Body.stop()
        Body.guest = nil
        if Zombies.you ~= nil then
            Zombies.clear()
        end
    end
end

-- Bad air that you can breathe, with its purple mist.
function Infected.patch(at: any, reach: number): any
    local patch = { at = at, reach = reach, on = true }
    table.insert(patches, patch)
    Kit.mist(at, reach)
    Kit.lamp(at, { 178, 107, 255 }, reach + 6)
    return patch
end

function Infected.in_patch(): boolean
    for _, patch in patches do
        if patch.on and Kit.away(patch.at) <= patch.reach + 1 then
            return true
        end
    end
    return false
end

function Infected.left(): number -- in seconds
    local z = Zombies.you
    return if z ~= nil then math.max(0, Zombies.lifespan(z) - z.breathed) else 0
end

function Infected.share(): number
    local z = Zombies.you
    return if z ~= nil then math.clamp(Infected.left() / Zombies.lifespan(z), 0, 1) else 0
end

function Infected.breathe(seconds: number) -- in, or out when it is less than nothing
    local z = Zombies.you
    if seconds >= 5 then -- a can, a feast: for all of you
        Horde.feed_all(seconds)
    elseif seconds > 0 then
        held_at = Game.now
    end
    if z ~= nil then
        z.breathed = math.clamp(z.breathed - seconds, 0, Zombies.lifespan(z))
        hits = if seconds < 0 then Game.now + 0.3 else hits
    end
end

-- One thought in four versions, from all your air to nearly none.
function Infected.pick(versions: { string }): string
    local share = Infected.share()
    return versions[if share > 0.7 then 1 elseif share > 0.4 then 2 elseif share > 0.15 then 3 else 4]
end

-- With every thought of the mission. True once your air is gone.
function Infected.think(m: any, player: string, dt: number, thoughts: { { string } }?): boolean
    since += dt
    if not dressed and since >= DRESS_AT and Zombies.you ~= nil then
        dressed = true
        Events.fire("became", Zombies.you)
    end
    if (Game.call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", player) or 0) > 0 then
        Game.call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", player)
    end
    if Infected.in_patch() then
        Infected.breathe(dt * FILLS)
    end
    Horde.mists(patches)
    if thoughts ~= nil and #thoughts > 0 and since >= next_thought and not m.trip.saying() then
        next_thought = since + THOUGHT_EVERY
        last_thought = last_thought % #thoughts + 1
        m.trip.say("", { "(" .. Infected.pick(thoughts[last_thought]) .. ")" }, 3.5)
    end
    if on and Zombies.you ~= nil and since > 3 and (Infected.left() <= 0 or Horde.rests()) and not Horde.catches(player, Zombies.you) then
        Game.knock_over(player, 2500)
        m.trip.fail("THE AIR GOT YOU", "Fresh air is bad for you")
        return true
    end
    return false
end

function Infected.draw(draw: any)
    if Zombies.you == nil then
        return
    end
    local w, share = 460, Infected.share()
    local x, y = (draw.width() - w) / 2, 1010
    draw.rect(x - 6, y - 34, w + 12, 62, Look.INK)
    draw.rect(x, y, w, 20, Look.SAND)
    draw.rect(x, y, w * share, 20, if hits > Game.now or share < 0.2 then Look.RED else Look.BREATH_DEEP)
    draw.text(if Infected.in_patch() then "BAD AIR. BREATHE IN" else string.format("AIR: %d s", math.ceil(Infected.left())), x + w / 2, y - 30, { size = 22, face = "heavy", color = Look.CREAM, align = "center" })
end

return Infected
end

parts["quests/wrong_city"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The Bad Can, mission 1: Wrong Vice City. You wake up at home in a Vice City that lost to the germ weeks ago. Your name is
-- on the front door, with a cross. Bob the Dealer has your number and says that you are dead. Find him, and prove that you
-- breathe. addons/detour.luau takes you there and back, and hands over `trip`: what it says there is all this can do.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local FreshAir = require("@/core/joined")("core/fresh_air")
local Look = require("@/core/joined_screens")("ui/look")
local Kit = require("@/core/joined_quests")("quests/kit")
local Voice = require("@/core/joined_extras")("quests/voice")
local Objects = require("@/core/joined_2")("core/objects")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local UseKey = require("@/core/joined_2")("core/use_key")
local Zombies = require("@/core/zombies")

local DOOR_REACH, DOOR_FAR, DOOR_WAITS = 8.0, 25.0, 40.0 -- metres; further away it is only looked at; and seconds after which the story goes on anyway
local SIGN_SHOWS = 30.0 -- metres from which your name on the door can be read
local BOB_REACH, BOB_LEAVE = 5.0, 14.0
local TOO_FAR, TOO_FAR_EVERY = 1500.0, 60.0
local QUIET_FOR = 12.0 -- seconds until the first zombie
local FIRST, LATER, EVERY = 3, 5, 6.0 -- zombies at once on the first half of the way and on the second, and seconds between two
local FREE_AROUND_BOB = 45.0 -- metres: nobody new comes that close to him
local FAN_REACH = 13.0 -- metres of clean air around him
local CLEAR_EVERY = 2.0
local LAMP_HIGH, LAMP_RANGE = 3.2, 14.0
local LINE = 5.0 -- seconds for each thing Bob says
local COUNTER, CAN, FAN = "prop_am_icebox_01a", "prop_am_beer_logger_can_01a", "prop_am_fan_stand_01a"

local FIRST_TEXTS = {
    { "Bob", "You're dead. Stop texting me." },
    { "You", "I never texted you." },
    { "Bob", "You text me every night. Same three words. It's bad for sales." },
    { "You", "What words" },
    { "Bob", "\"Don't drink it.\" I sell drinks!!" },
}
local AGAIN = { "Twice now. Show-off.", "Three times. Now it's a hobby.", "Still dead? Still open." }
local HOUSES = { -- by how much of the way is left
    { 0.78, "Voices behind a boarded-up door. They stop when you come close.", false },
    { 0.55, "Somebody knocks on the inside of a door. Twice.", true },
    { 0.32, "A note on a door: \"We're not home. Please be loud somewhere else.\"", true },
}
local MIRROR = { "Stop there. Mirror. Breathe.", "I'm not being rude, I'm being alive." }
local PROOF = {
    "Well, look at that. Fog. You're the first dead customer who does that.",
    "I went to your funeral. There wasn't one, but I'd have gone.",
    "I know a doctor. He talks about other cities. Nobody listens to him.",
    "Tomorrow. I don't travel in the dark. The ones who do come back purple.",
}
local DARK = { "That's enough light for one day. Go home." }

local Mission = { name = "Wrong Vice City", number = 1, of = 6 }

local trip: any = nil
local step = ""
local since = 0.0
local first_away = 0.0
local houses = 0
local next_far, next_clear, next_knock = 0.0, 0.0, 0.0
local knocks = 0
local things: { any } = {}
local lamp = false
local props_out = false

local function go(to: string)
    step, since = to, 0.0
    Host.log("quest: wrong city, " .. to)
end

-- What stands around Bob: an ice box as his counter, cans on the ground beside it, and the fan that keeps them off.
local function put_things(x: number, y: number, z: number, heading: number)
    local ahead_x, ahead_y = -math.sin(heading), math.cos(heading)
    for _, one in { { COUNTER, 1.3, 0.0 }, { CAN, 1.2, 0.9 }, { CAN, 1.4, 1.1 }, { FAN, -0.6, -1.6 } } do
        local model, ahead, right = one[1] :: string, one[2] :: number, one[3] :: number
        table.insert(things, { object = Objects.create(model, x + ahead_x * ahead + ahead_y * right, y + ahead_y * ahead - ahead_x * right, z), tall = model ~= CAN, heading = heading })
    end
end

local function knock(player: string)
    local x, y, z = Game.position(player)
    if x ~= nil then
        local turn = math.random() * math.pi * 2
        Host.play_at("@/assets/sounds/knock.wav", x + math.cos(turn) * 9, y + math.sin(turn) * 9, z, 6, 40, 0.9)
    end
end

-- `with` is the trip. It says where you woke up, how often you have been here, and does the rest.
function Mission.start(with: any)
    trip = with
    houses, lamp, props_out, knocks = 0, false, false, 0
    Kit.stays(22.5)
    next_far, next_clear = 0.0, 0.0
    Voice.say("confused", 1.5)
    if trip.tries > 1 then
        trip.messages("BOB", { { "Bob", AGAIN[math.min(trip.tries - 1, #AGAIN)] } })
        trip.task("Find Bob", trip.bob)
        go("way")
    elseif trip.door ~= nil then
        trip.task("Look at your front door", trip.door)
        go("door")
    else -- too far from any home of yours
        trip.messages("BOB", FIRST_TEXTS)
        trip.task("Find Bob", trip.bob)
        go("way")
    end
    first_away = trip.away_from_bob()
end

local function to_bob()
    trip.messages("BOB", FIRST_TEXTS)
    trip.task("Find Bob", trip.bob)
    first_away = trip.away_from_bob()
    go("way")
end

function Mission.think(player: string, dt: number)
    since += dt
    local away = trip.away_from_bob()
    if step == "door" then
        local there = trip.away_from(trip.door)
        if there <= DOOR_REACH and since > 2 then
            trip.say("", { "That is your door. That is your name.", "And somebody put a cross behind it." }, 3.5)
            trip.task("Look at your front door", nil)
            go("read")
        elseif since >= DOOR_WAITS or (there > DOOR_FAR and since > 2) then -- a fence or a house can be in the way
            trip.say("", { "Your house is back there. No lights on.", "Somebody wrote your name on the wall here. And put a cross behind it." }, 3.5)
            trip.task("You are home, more or less", nil)
            go("read")
        end
    elseif step == "read" then
        if not trip.saying() then
            to_bob()
        end
    elseif step == "way" then
        if since > QUIET_FOR and away > FREE_AROUND_BOB then
            Kit.some(player, if away > first_away * 0.5 then FIRST else LATER, EVERY)
        end
        local next_house = HOUSES[houses + 1]
        if next_house ~= nil and away <= first_away * (next_house[1] :: number) and away > 40 then
            houses += 1
            trip.say("", { next_house[2] }, 5)
            knocks, next_knock = if next_house[3] then 2 else 1, Game.now + 0.3
        end
        if away > math.max(TOO_FAR, first_away * 1.6) and Game.now >= next_far then
            next_far = Game.now + TOO_FAR_EVERY
            trip.messages("BOB", { { "Bob", "Wrong way. I'm the one with the light on." } })
        end
        if away <= BOB_REACH and trip.bob_is_there() then
            trip.quiet()
            trip.task("Talk to Bob", nil)
            trip.bob_looks()
            trip.say("Bob", MIRROR, LINE - 1)
            Voice.say("greet", 0.8)
            go("mirror")
        end
    elseif step == "mirror" then
        if away > BOB_LEAVE then
            trip.quiet()
            trip.task("Find Bob", trip.bob)
            go("way")
        elseif not trip.saying() then
            trip.task("Breathe on the mirror: {do it}", nil)
            if UseKey.pressed() then
                local x, y, z = Game.position(player)
                if x ~= nil then
                    local bx, by = trip.bob.x - x, trip.bob.y - y
                    local far = math.max(0.1, math.sqrt(bx * bx + by * by))
                    for i = 1, 5 do
                        Puffs.add({ x = x + bx / far * 0.4, y = y + by / far * 0.4, z = z + 0.62, size = 0.22 + i * 0.05, thick = 0.5, vx = bx / far * 0.5, vy = by / far * 0.5, vz = 0.05, color = Look.CREAM })
                    end
                end
                trip.task("Listen to Bob", nil)
                trip.bob_looks()
                trip.say("Bob", PROOF, LINE)
                Voice.say("annoyed", 1.0)
                go("proof")
            end
        end
    elseif step == "proof" then
        if not trip.saying() then
            lamp = false
            trip.say("Bob", DARK, 3)
            go("dark")
        end
    elseif step == "dark" then
        if not trip.saying() then
            go("over")
            trip.done("MISSION 1 DONE", "Wrong Vice City. Next time: One night")
        end
    end
    if step == "mirror" or step == "proof" or step == "dark" then
        if Game.now >= next_clear then -- nobody bites you while he talks
            next_clear = Game.now + CLEAR_EVERY
            Zombies.clear()
        end
    end
    if knocks > 0 and Game.now >= next_knock then
        knocks -= 1
        next_knock = Game.now + 1.1
        knock(player)
    end
end

-- Bob has just come: his corner is put up around him.
function Mission.bob_came(x: number, y: number, z: number, heading: number)
    lamp = step ~= "dark"
    if not props_out then
        props_out = true
        FreshAir.open(x, y, z, FAN_REACH, 3600, nil, 2) -- his fan
        put_things(x, y, z, heading)
    end
end

-- Every frame, also while a menu is open.
function Mission.frame()
    Kit.frame()
    for _, one in things do
        if one.tall then
            Objects.settle_upright(one.object, one.heading)
        else
            Objects.settle(one.object)
        end
    end
    local at = if lamp and trip ~= nil then trip.bob_stands() else nil
    if at ~= nil then
        Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", at.x, at.y, at.z + LAMP_HIGH, 255, 214, 150, LAMP_RANGE, 9.0)
    end
end

-- Your name on the door, as large as it would be there.
function Mission.draw(draw: any)
    if (step ~= "door" and step ~= "read") or trip.door == nil then
        return
    end
    local away = trip.away_from(trip.door)
    if away == nil or away > SIGN_SHOWS then
        return
    end
    local z = trip.door.z + 1.2
    local sx, sy = Game.on_screen(trip.door.x, trip.door.y, z)
    local _, above = Game.on_screen(trip.door.x, trip.door.y, z + 0.5)
    if sx == nil or above == 0 then
        return
    end
    local metre = math.clamp(math.abs(sy - above) * 2 * 1080, 24, 260)
    local x, y = sx * draw.width(), sy * 1080
    local size = math.floor(metre * 0.55)
    local shown = math.clamp((SIGN_SHOWS - away) / 6, 0, 1)
    local red = { Look.RED[1], Look.RED[2], Look.RED[3], shown }
    draw.text(string.upper(trip.name), x, y - size, { size = size, face = "heavy", color = red, align = "center" })
    draw.rect(x - metre * 0.05, y + metre * 0.12, metre * 0.1, metre * 0.8, red)
    draw.rect(x - metre * 0.25, y + metre * 0.3, metre * 0.5, metre * 0.1, red)
end

function Mission.stop()
    for _, one in things do
        Objects.remove(one.object)
    end
    table.clear(things)
    FreshAir.clear()
    Kit.stop()
    lamp, step, knocks, trip = false, "", 0, nil
end

-- For test runs: to the door, and then to Bob.
function Mission.skip(player: string)
    if step == "door" or step == "read" then
        since = DOOR_WAITS
        trip.quiet()
    elseif step == "way" then
        local at = trip.bob_stands() or trip.bob
        trip.jump(player, { x = at.x + 3, y = at.y, z = at.z })
    else
        trip.quiet()
    end
end

function Mission.step(): string
    return step
end

return Mission
end

parts["quests/one_night"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The Bad Can, mission 2: One night. Bob knows a store. Board it up together and hold it until six in the morning. Boards keep
-- them out and the fresh air too, so for a while one has to come down.

local OwnPrompt = require("@/core/joined_rare")("core/own_prompt")
local Boards = require("@/core/joined_quests")("quests/boards")
local Bob = require("@/bob")
local City = require("@/core/joined_quests")("quests/city")
local Companion = require("@/core/joined")("core/companion")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Infection = require("@/core/joined_rare")("core/infection")
local Kinds = require("@/core/joined_base")("core/kinds")
local Kit = require("@/core/joined_quests")("quests/kit")
local Run = require("@/core/joined_quests")("quests/run")
local Spots = require("@/core/joined_2")("core/spots")
local Stores = require("@/core/joined_2")("core/stores")
local Zombies = require("@/core/zombies")

local STORE_WITHIN = 9000.0 -- metres
local HOLDS = 60 -- seconds against one zombie
local PLANKS, PLANK = 3, "prop_am_wood_planks_01a"
local WORKS_WITHIN = 20.0 -- metres from the store
local GIVE_UP_DOOR = 35.0 -- seconds at a store that cannot be entered
local BUSES = { "bus2", "airbus", "rentalbus" }

local function bob_comes(m: any, at: any)
    if Companion.state == "off" or Companion.state == "gone" then
        Companion.open({ name = Bob.name, stand_ins = Bob.stand_ins, says = Bob.says, bites = 6, rest = 8, down_for = 40, talks = true }, at.x, at.y, at.z)
        Companion.follow()
    end
    Companion.spare(true) -- until the night begins
end

-- He has to be in there with you before you nail it shut.
local function bob_in_here()
    local you, player = Kit.you(), Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local bob = Companion.body()
    if you == nil or bob == nil or not Companion.is_here() then
        return
    end
    local out = Boards.shut_out(player, bob)
    if out or Companion.distance(you.x, you.y, you.z) > 9 then
        local x, y, z = nil, 0.0, 0.0
        if Kit.inside(player) then
            x, y, z = Boards.next_to(player)
        end
        if x ~= nil then
            Companion.place(x, y, z + 0.1)
        else
            local at = Kit.beside(you, 2.5)
            Companion.place(at.x, at.y, at.z + 0.2)
        end
        Host.log("quest: Bob is brought in" .. (if out then ", he was outside" else ""))
    end
end

local SHUT_OUT = 3.0 -- seconds that he may be on the other side of a board

-- He can't get through a board, wherever he was when it went up.
local function keep_bob_in(m: any, player: string, dt: number)
    local bob = Companion.body()
    local out = Boards.count() > 0 and bob ~= nil and Companion.is_here() and Companion.state == "following" and Kit.away(m.places.store) <= WORKS_WITHIN and Boards.shut_out(player, bob)
    m.data.bob_out = if out then (m.data.bob_out or 0) + dt else 0
    if m.data.bob_out >= SHUT_OUT then
        m.data.bob_out = -5 -- the game may need a moment to know that he is in
        bob_in_here()
    end
end

local function store(m: any): any
    return m.places.store
end

-- The boards that you still have, or a few new ones when you start from here.
local function ready_boards(m: any)
    if not m.data.boards_ready then -- once with every try, so that a second one is no harder than the first
        m.data.boards_ready = true
        if Boards.count() + Boards.spare < PLANKS + 1 then
            Boards.open(PLANKS + 1, HOLDS)
        end
    end
    bob_comes(m, Kit.beside(store(m), 4))
end

local function use_board(m: any, player: string, may_take: boolean?)
    local at = if may_take then nil else m.data.shown
    local board = Boards.way_in(player)
    if board ~= nil then
        OwnPrompt.offer({ text = "Climb in", x = board.x, y = board.y, z = board.z })
    elseif at ~= nil and Kit.away(at) <= 2.5 then
        OwnPrompt.offer({ text = "Board it up", x = at.x, y = at.y, z = at.z })
    end
    if Kit.used() then
        if Kit.away(store(m)) > WORKS_WITHIN then
            m.trip.say("", { "The store is over there." }, 2)
        else
            local what = Boards.use(player, may_take)
            if what == "down" then
                m.data.opened = true
            elseif what == "up" or what == "in" then
                bob_in_here()
            end
        end
    end
end

local function hold(name: string, spec: any): any
    return {
        name = name,
        enter = function(m)
            Kit.calm()
            ready_boards(m)
            Companion.spare(false)
            m.trip.task(spec.words, store(m))
            Kit.passes(spec.from, spec.to, spec.fight.seconds)
            local fight = table.clone(spec.fight)
            if spec.ready ~= nil then
                fight.on_ready = function(z, n)
                    spec.ready(m, z, n)
                end
            end
            Kit.fight(fight)
        end,
        think = function(m, player, dt)
            use_board(m, player)
            Boards.batter(player, dt)
            return Kit.fought(player)
        end,
        leave = Kit.end_fight,
    }
end

local function talk_calmly(name: string, who: string, lines: { string }, each: number?): any
    return Run.talk(name, who, lines, each, function(m)
        Kit.calm()
        ready_boards(m)
    end)
end

return Run.new({
    name = "One night",
    number = 2,
    of = 6,
    empty = 1.0,
    hour = 22,
    opening = { "THE NEXT EVENING", "Bob knows a store. You two have until eleven" },
    again = { "NOT TONIGHT", "Bob says that one did not count" },
    rules = { car_is_safe = false },

    anchor = function(m, from)
        m.places.store = Kit.closest(Stores, from, 0, STORE_WITHIN)
        return m.places.store
    end,
    wake = function(m, from)
        local at = m.places.store or Kit.street(from, 200)
        m.places.store = at
        local start = Kit.street(at, 95)
        m.places.start = start
        Host.log(string.format("quest: the store is %s, %.0f m from here", at.name or "just a street", Kit.between(from, at)))
        return { x = start.x, y = start.y, z = start.z, heading = Kit.way(start, at) }
    end,

    think = function(m, player, dt)
        if Companion.state == "gone" then
            m.trip.fail("BOB IS GONE", "You can't hold a store without a salesman")
            return true
        end
        keep_bob_in(m, player, dt)
        Infection.stay_in = if m.data.mist ~= nil and m.data.mist.on and not m.data.opened then "Stale air. Take a board down" else "Stale air clears it slowly" -- you are to hold the store
        return false
    end,
    frame = Boards.frame,
    stop = function()
        Infection.stay_in = nil
        Boards.close()
    end,
    card = function(m)
        return { { "It is", Kit.clock_words() }, { "Boards up", string.format("%d, %d spare", Boards.count(), Boards.spare) }, { "Bob", Companion.health() }, { "Still to come", Kit.left() } }
    end,

    steps = {
        {
            name = "planks",
            save = true,
            enter = function(m)
                Kit.calm()
                Boards.open(1, HOLDS)
                bob_comes(m, Kit.beside(m.places.start, 3))
                Kit.loan(m, "Bob")
                m.data.planks, m.data.got = {}, 0
                for i = 1, PLANKS do
                    local at = Kit.roadside(Kit.on_the_way(m.places.start, store(m), i / (PLANKS + 1))) -- on the sidewalk, not in a bush
                    m.data.planks[i] = at
                    Kit.pick_up(at, PLANK, function()
                        m.data.got += 1
                        at.taken = true
                        Boards.spare += 1
                        m.data.next = nil
                    end)
                end
                m.trip.say("Bob", { "There's a store down the road. The owner left. In pieces.", "Bring wood. I'll bring the charm." }, 4)
            end,
            think = function(m, player)
                if m.data.got >= PLANKS then
                    return true
                end
                if m.data.next == nil then
                    for _, at in m.data.planks do
                        if not at.taken and (m.data.next == nil or Kit.away(at) < Kit.away(m.data.next)) then
                            m.data.next = at
                        end
                    end
                    m.trip.task(string.format("Pick up planks: %d of %d", m.data.got + 1, PLANKS), m.data.next)
                end
                if m.since > 20 then
                    Kit.some(player, 2, 9)
                end
                return m.since > 240 -- some of them ended up where you can't get to
            end,
            skip = function(m, player)
                m.trip.jump(player, m.data.next)
            end,
        },
        Run.reach("way in", "Go into the store", store, 14, {
            think = function(m, player, dt)
                Kit.some(player, 3, 6)
                m.data.there = (m.data.there or 0) + (if Kit.away(store(m)) <= WORKS_WITHIN then dt else 0)
                if Kit.away(store(m)) <= WORKS_WITHIN + 10 and Kit.inside(player) then
                    return true
                elseif m.data.there >= GIVE_UP_DOOR then
                    m.trip.say("Bob", { "Locked. Fine. We take the front. It has character." }, 3)
                    return true
                end
                return if Kit.away(store(m)) <= 14 then false else nil
            end,
        }),
        {
            name = "boards",
            save = true,
            enter = function(m)
                Kit.calm() -- nobody comes before eleven
                ready_boards(m)
                m.trip.task(Kit.key("Face a door or window and board it up"), nil)
                m.data.time = 100
                bob_in_here()
            end,
            think = function(m, player, dt)
                use_board(m, player)
                m.data.time -= dt
                if m.since >= (m.data.look_at or 0) then -- the pointer leads to a door or window that is still open
                    m.data.look_at = m.since + 1.5
                    local next_one = Boards.next_opening(player)
                    if next_one ~= nil and (m.data.shown == nil or Kit.between(next_one, m.data.shown) > 1.5) then
                        m.data.shown = next_one
                        m.trip.task(Kit.key("Board up this door or window"), next_one)
                    end
                end
                return Boards.count() >= PLANKS or m.data.time <= 0
            end,
        },
        Run.talk("eleven", "Bob", { "Eleven. That's when they get chatty.", "Is that them or is that us?" }, 3, function()
            for i = 0, 2 do
                local you = Kit.you()
                if you ~= nil then
                    Kit.sound("knock", { x = you.x + math.cos(i * 2) * 8, y = you.y + math.sin(i * 2) * 8, z = you.z })
                end
            end
        end),
        hold("first wave", { words = "Hold the store", from = 23, to = 25, fight = { count = 8, most = 3, every = 4.5, seconds = 110 } }),
        {
            name = "stale",
            save = true,
            enter = function(m)
                ready_boards(m)
                m.data.opened = Boards.count() == 0
                m.data.mist = Kit.mist(store(m), 5)
                Kit.passes(25, 26, 60)
                m.trip.say("Bob", { "Smell that? That's no air. They love no air.", if m.data.opened then "Good thing the door is open." else "Take a board down. Just one. I'll look away." }, 4)
                m.trip.task(if m.data.opened then "Get some fresh air" else Kit.key("Take one board down"), nil)
                City.rule("speed_percent", Kit.cfg.speed_percent * City.level().speed * 1.2)
                City.rule("bite_damage", Kit.cfg.bite_damage * City.level().bite * 1.3)
            end,
            think = function(m, player, dt)
                use_board(m, player, true)
                Boards.batter(player, dt)
                Kit.some(player, 3, 5)
                return m.data.opened == true and m.since > 7 or m.since > 75
            end,
            leave = function(m)
                if m.data.mist ~= nil then
                    m.data.mist.on = false
                end
                City.rule("speed_percent", Kit.cfg.speed_percent * City.level().speed)
                City.rule("bite_damage", Kit.cfg.bite_damage * City.level().bite)
            end,
        },
        talk_calmly("quiet hour", "Bob", { "Better. Now it only smells of me.", "Quiet, isn't it. I hate quiet. Nobody buys anything." }, 4),
        {
            name = "question",
            enter = function(m)
                Kit.stays(27)
                m.trip.task("Talk to Bob", nil)
                Kit.ask("Bob: What did you do with your life?", {
                    { "Robbed places like this one", "Bob will remember that." },
                    { "Tried to get out", "Bob will remember that." },
                    { "Ask me when I'm alive", "Bob will remember that." },
                }, function(n)
                    m.data.answer = n
                    m.trip.fact("answer", ({ "robbed", "out", "alive" })[n])
                    m.trip.say("Bob", { ({ "Then you know where the good stuff is.", "How's that going?", "Fair. I'll put it on your tab." })[n] }, 4)
                end, 3)
            end,
            think = function(m)
                return m.data.answer ~= nil and not m.trip.saying()
            end,
        },
        {
            name = "before dawn",
            save = true,
            enter = function(m)
                ready_boards(m)
                bob_in_here()
                Kit.stays(27)
                m.trip.say("Bob", { "I charge extra for nights. But you're dead, so I don't know who to bill." }, 5)
                m.trip.task(Kit.key("Last chance to put a board up"), nil)
            end,
            think = function(m, player, dt)
                use_board(m, player)
                Boards.batter(player, dt)
                return m.since > (if m.again then 25 else 15)
            end,
        },
        hold("last wave", {
            words = "Hold on until six",
            from = 27,
            to = 29.9,
            fight = { count = 10, most = 4, every = 4.5, seconds = 130 },
            ready = function(m, z, n)
                local otis = Kinds.called("Overtime Otis")
                if n == Kit.many(8) and otis ~= nil then
                    Zombies.evolve(z, otis)
                    m.trip.say("Bob", { "That's Otis. He worked here. He never clocked out." }, 4)
                end
            end,
        }),
        Run.talk("six", "Bob", { "Six AM. We're open." }, 4, function(m)
            Boards.open(0, HOLDS)
            Kit.passes(6, 7.6, 25) -- at six it is still dark, so the sun hurries
            Zombies.gasp()
            Kit.sound("gust", nil)
            m.trip.task("The sun is up", nil)
            local x, y, z, heading = Spots.parking(store(m).x, store(m).y, store(m).z, 60)
            m.data.bus = if x ~= nil then { x = x, y = y, z = z, heading = heading } else Kit.at_street(store(m), 60)
            Kit.car(BUSES, m.data.bus)
        end),
        Run.reach("bus", "Look who stopped outside", function(m)
            return m.data.bus or store(m)
        end, 11, {
            enter = function(m)
                Kit.calm()
                Kit.sound("horn", m.data.bus or store(m), 90)
                m.trip.say("", { "A bus with nobody at the wheel rolls past the store and stops." }, 5)
            end,
            skip = function(m, player) -- beside it, not in it
                m.trip.jump(player, Kit.beside(m.data.bus or store(m), 7))
            end,
        }),
        Run.talk("ride", "Bob", { "That's our ride." }, 3),
        {
            name = "over",
            enter = function(m)
                m.trip.done("MISSION 2 DONE", "One night. Next: Last seat")
            end,
            think = function()
                return false
            end,
        },
    },
})
end

parts["quests/last_seat"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The Bad Can, mission 3: Last seat. You drive the bus, Bob sells snacks. Three stops, and somebody on board coughs. The one
-- who coughs is the only one who knows where the doctor lives.

local Bob = require("@/bob")
local Companion = require("@/core/joined")("core/companion")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Kit = require("@/core/joined_quests")("quests/kit")
local Passengers = require("@/core/joined_tricks")("core/passengers")
local Ride = require("@/core/joined_2")("core/ride")
local Run = require("@/core/joined_quests")("quests/run")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")

local BUSES = { "bus2", "airbus", "rentalbus" }
local BETWEEN, TO_THE_SCHOOL = 330.0, 480.0 -- metres
local THERE, SLOW = 16.0, 3.0
local CALL_FROM = 85.0
local BOARDS_WITHIN = 26.0 -- seconds, then you drive on without them
local TURNS_AFTER = 22.0 -- seconds on the road
local LOST_FOR = 6.0 -- seconds
local LEFT_BEHIND = 130.0 -- metres: then the fight on the road is over too
local WHO = { { "Merle", "Dot" }, { "Gladys", "Mr. Lopez" }, { "Coach" } }

local function bus_at(m: any): any
    local vehicle = Ride.vehicle or Ride.standing
    if vehicle ~= nil and Game.exists(vehicle) then
        local x, y, z = Game.position(vehicle)
        if x ~= nil then
            return { x = x, y = y, z = z }
        end
    end
    local x, y, z = Ride.where()
    return if x ~= nil then { x = x, y = y, z = z } else m.places.bus
end

-- A bus that will not go is mended, so only one that is really gone ends the trip.
local function bus_is_lost(m: any): boolean
    if not Ride.is_wrecked() then
        m.data.broken = nil
        return false
    end
    local bus = Ride.vehicle :: string
    if m.data.broken == nil then
        m.data.broken = Game.now
        local there = Game.exists(bus)
        Host.log(if there then "quest: the bus would not go any more, so it is mended" else "quest: the bus is gone")
        if there then
            Game.call("VEHICLE::SET_VEHICLE_FIXED", "h->", bus)
            Game.call("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", bus, 1000.0)
        end
    end
    return Game.now - m.data.broken > LOST_FOR
end

-- The bus is there with everybody who was on it, also when you start again from a stop.
local function ready_bus(m: any)
    if Ride.vehicle == nil and not m.data.ordered then
        m.data.ordered = true
        local you = if m.again then Kit.you() or m.places.bus else m.places.bus
        local x, y, z, heading = Spots.parking(you.x, you.y, you.z, 90)
        if x == nil then
            local at = Kit.at_street(you, 120)
            x, y, z, heading = at.x, at.y, at.z, at.heading or 0
        end
        m.places.bus = { x = x, y = y, z = z, heading = heading }
        Ride.open(BUSES, x :: number, y, z, heading, true)
        for _, name in m.riders do
            Passengers.add(name, x :: number, y, z)
        end
    end
    if Companion.state == "off" or Companion.state == "gone" then
        local at = Kit.beside(m.places.bus, 5)
        Companion.open({ name = Bob.name, stand_ins = Bob.stand_ins, says = Bob.says, bites = 6, rest = 8, down_for = 60, talks = false }, at.x, at.y, at.z)
        Companion.follow()
    end
end

local function waits_outside(): boolean
    for _, p in Passengers.list do
        if p.state ~= "aboard" then
            return true
        end
    end
    return false
end

-- To the wheel first, then to where the bus has to go. True once it stands there.
local function driving(m: any, player: string, words: string, to: any): boolean
    if not Ride.is_in(player) then
        if m.data.walks ~= true then
            m.data.walks = true
            m.trip.task(if Ride.vehicle == nil then "Get in the bus" else "Get back in the bus", bus_at(m))
        end
        return false
    end
    if m.data.walks ~= false then
        m.data.walks = false
        m.trip.task(words, to)
    end
    if waits_outside() and Ride.vehicle ~= nil and Game.now >= (m.data.next_board or 0) then
        m.data.next_board = Game.now + 1
        Passengers.board()
    end
    return Kit.away(to) <= THERE and Ride.speed() <= SLOW
end

local function aboard(name: string): any
    for _, p in Passengers.list do
        if p.name == name then
            return p
        end
    end
    return nil
end

-- Those who wait at a stop, and those who came for them.
local function call_stop(m: any, i: number)
    local at = m.places.stops[i]
    m.data.called = true
    for _, name in WHO[i] do
        Passengers.add(name, at.x, at.y, at.z)
    end
    Kit.fight({ count = 4 + i, most = 3 + i, every = 2.0, seconds = 75, where = Kit.around(at, 26) })
end

local function drive(i: number, words: string, says: (any) -> { any }): any
    return {
        name = "drive " .. i,
        save = true,
        enter = function(m)
            m.data.walks, m.data.called = nil, false
            m.riders = m.riders_now or {}
            m.riders = table.clone(m.riders)
            ready_bus(m)
            Kit.bus_stop(m.places.stops[i], m.places.stops[i].road, i)
            m.data.says = says(m)
        end,
        think = function(m, player)
            local to = m.places.stops[i]
            local line = m.data.says[1]
            if line ~= nil and Ride.is_in(player) and not m.trip.saying() and m.since > 4 then
                table.remove(m.data.says, 1)
                if line[1] == "*" then
                    Kit.sound("cough_" .. math.random(4), nil, nil, 0.9)
                else
                    m.trip.say(line[1], { line[2] }, line[3] or 5)
                end
            end
            if not m.data.called and Kit.away(to) < CALL_FROM and Ride.vehicle ~= nil then
                call_stop(m, i)
            end
            if m.data.called then
                Kit.fought(player)
            end
            return driving(m, player, words, to)
        end,
        skip = function(m, player)
            if not Ride.sit(player) then
                m.trip.jump(player, m.places.bus)
            else
                m.trip.jump(player, m.places.stops[i])
            end
        end,
    }
end

local function stop(i: number): any
    return {
        name = "stop " .. i,
        save = true,
        enter = function(m)
            m.trip.task("Clear the stop", nil)
            m.data.boards = nil
            if Ride.vehicle == nil then -- you start again from here
                m.riders = table.clone(m.riders_now or {})
                ready_bus(m)
                Kit.bus_stop(m.places.stops[i], m.places.stops[i].road, i)
            end
            if not m.data.called then
                call_stop(m, i)
            end
        end,
        think = function(m, player)
            if not Kit.fought(player) then
                return false
            end
            if #Zombies.list > 0 then
                Zombies.gasp() -- one that came too late, just when you let go of your gun
            end
            if m.data.boards == nil then
                m.data.boards = Game.now
                m.trip.task("Wait for them to get on", nil)
            end
            if Ride.vehicle ~= nil then
                Passengers.board()
            end
            if (waits_outside() or #Passengers.list == 0) and Game.now - m.data.boards < BOARDS_WITHIN then
                return false
            end
            m.riders_now = {}
            for _, p in table.clone(Passengers.list) do
                table.insert(m.riders_now, p.name)
            end
            return true
        end,
        leave = Kit.end_fight,
    }
end

local function lose_somebody(m: any, name: string): string?
    local p = aboard(name)
    local at = table.find(m.riders_now or {}, name)
    if at ~= nil then
        table.remove(m.riders_now, at)
    end
    return if p ~= nil then Passengers.put_off(p) else nil
end

return Run.new({
    name = "Last seat",
    number = 3,
    of = 6,
    empty = 1.0,
    hour = 7,
    opening = { "A GREY MORNING", "A bus, a road and three stops. You drive" },
    again = { "END OF THE LINE", "Back to the last stop" },
    rules = { hunt_you = true, lose_radius = 160, car_is_safe = true },

    wake = function(m, from)
        local at = Kit.at_street(Kit.street(from, 40), 90)
        m.places.bus = at
        local last = at
        m.places.stops = {}
        for i = 1, 4 do
            last = Kit.street(last, if i == 4 then TO_THE_SCHOOL else BETWEEN)
            m.places.stops[i] = Kit.roadside(last)
            m.places.stops[i].road = last
        end
        m.riders, m.riders_now = {}, {}
        return Kit.beside(at, 9)
    end,

    think = function(m)
        if bus_is_lost(m) then
            m.trip.fail("NO BUS, NO TRIP", "Bob knows where there is another one")
            return true
        elseif Companion.state == "gone" then
            m.trip.fail("BOB IS GONE", "Nobody left to sell the snacks")
            return true
        end
        return false
    end,
    stop = function()
        Passengers.clear()
        Ride.close()
    end,
    card = function(m)
        return { { "On board", #Passengers.aboard() }, { "Bob", Companion.health() }, { "Zombies left", Kit.left() } }
    end,

    steps = {
        drive(1, "Drive to the first stop", function()
            return { { "Bob", "You drive, I sell snacks. That's called a business plan." }, { "Bob", "Park at the stop and I'll do the smiling." } }
        end),
        stop(1),
        drive(2, "Drive to the second stop", function()
            return {
                { "Merle", "The doctor? Lovely man. Lived next door. Loud, though. Fans going all night." },
                { "Merle", "I gave him my ladder. If I go, nobody gets that ladder back." },
                { "Bob", "Nobody's going anywhere. We're on a bus. Wait." },
            }
        end),
        stop(2),
        drive(3, "Drive to the third stop", function()
            return {
                { "*" },
                { "", "Somebody coughs. Everybody looks out of a window." },
                { "Dot", "Last time somebody was polite on a bus, they died of it." },
                { "*" },
                { "Merle", "I know exactly where he lives, the doctor. I know exactly where he--" },
                { "*" },
                { "Merle", "Dust." },
            }
        end),
        stop(3),
        {
            name = "Merle",
            save = true,
            enter = function(m)
                m.riders = table.clone(m.riders_now or {})
                ready_bus(m)
                Kit.end_fight()
                m.trip.task("What about Merle?", nil)
                m.trip.say("Merle", { "It's the dust. It's a dusty bus." }, 3.5)
                m.data.asks = true
            end,
            think = function(m)
                if m.data.asks and not m.trip.saying() then
                    m.data.asks = false
                    m.trip.say("Bob", { "Your bus, your call. I only do refunds on sandwiches." }, 5)
                    Kit.ask("Merle is coughing", {
                        { "Keep him on the bus", "He knows where the doctor lives. He may not stay Merle for long." },
                        { "Put him off", "Safer for everyone. Then you have to find the doctor yourself." },
                    }, function(n)
                        m.data.picked = n
                    end, 1)
                elseif m.data.picked == 1 then
                    m.trip.fact("merle", "kept")
                    m.trip.say("Merle", { "Bless you. It's the white house with the fans. You can't miss it. I tried." }, 6)
                    return true
                elseif m.data.picked == 2 then
                    m.trip.fact("merle", "off")
                    local ped = lose_somebody(m, "Merle")
                    if ped ~= nil then
                        Game.make_nobody(ped)
                        Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
                        m.data.outside = ped
                    end
                    m.trip.say("Merle", { "No, no. I'd have done the same.", "I wouldn't have, but it's a nice thing to say." }, 4.5)
                    return true
                end
                return false
            end,
        },
        {
            name = "to the school",
            save = true,
            enter = function(m)
                m.riders = table.clone(m.riders_now or {})
                m.data.walks, m.data.road = nil, 0
                ready_bus(m)
                for n = 1, 3 do
                    local fan = Kit.beside(m.places.stops[4], 4 + n * 2)
                    Kit.thing("prop_am_fan_stand_01a", fan, n)
                    Kit.lamp(fan, { 170, 235, 255 }, 8)
                end
                Kit.passes(7, 8.5, 240)
            end,
            think = function(m, player, dt)
                local to = m.places.stops[4]
                if Ride.is_in(player) and Ride.speed() > SLOW then
                    m.data.road += dt
                end
                if m.facts.merle == "kept" and not m.data.turned and m.data.road > TURNS_AFTER and aboard("Merle") ~= nil then
                    m.data.turned = true
                    m.trip.say("Bob", { "That's not dust! That is not dust!" }, 4)
                    m.data.trouble = Kit.you()
                    m.data.fight = {}
                    for _, name in { "Merle", "Gladys" } do
                        local ped = lose_somebody(m, name)
                        if ped ~= nil and not Zombies.is_zombie(ped) then
                            table.insert(m.data.fight, Zombies.turn(ped))
                        end
                    end
                    Kit.fight({ count = 3, most = 3, every = 1.0, seconds = 60 })
                    m.trip.task("Merle has turned. Deal with him", nil)
                    m.data.walks = nil
                    return false
                end
                if m.data.fight ~= nil then
                    if Kit.fought(player) or Kit.away(m.data.trouble) > LEFT_BEHIND then
                        m.data.fight, m.data.walks = nil, nil
                        Kit.end_fight()
                        m.trip.say("Dot", { "Two seats free. I'm not sitting on either." }, 4)
                    end
                    return false
                end
                local arrived = driving(m, player, "Drive everybody to the school", to)
                if arrived and m.facts.merle == "kept" and not m.data.turned and aboard("Merle") ~= nil then
                    m.data.road = TURNS_AFTER + 1 -- a short way: then he turns at the door
                    return false
                end
                return arrived
            end,
            skip = function(m, player)
                Ride.sit(player)
                m.data.road = TURNS_AFTER + 1
                m.trip.jump(player, m.places.stops[4])
            end,
        },
        {
            name = "school",
            enter = function(m)
                Kit.calm()
                m.trip.task("Let them off", nil)
                Kit.sound("vacuum", Kit.you(), 60)
                m.trip.say("", { "Fans at the gate, and behind it a school full of people who are still people. Somebody waves." }, 5)
                for _, p in table.clone(Passengers.list) do
                    local ped = Passengers.put_off(p)
                    if ped ~= nil then
                        Game.release(ped)
                    end
                end
            end,
            think = function(m)
                return not m.trip.saying()
            end,
        },
        Run.talk("Dot", "", { "Dot gets off last. She looks at you a little too long.", "Then she goes in without a word." }, 4.5),
        {
            name = "over",
            enter = function(m)
                Events.fire("gain", "Everybody off")
                Host.log("quest: merle was " .. tostring(m.facts.merle))
                m.trip.done("MISSION 3 DONE", "Last seat. Next: Second opinion")
            end,
            think = function()
                return false
            end,
        },
    },
})
end

parts["quests/second_opinion"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The Bad Can, mission 4: Second opinion. Dr. Gale Force knows what is wrong with you: the address. For his sniffer he needs a
-- can that nobody has opened and a motor, and while he screws it together his fans are off.

local City = require("@/core/joined_quests")("quests/city")
local Companion = require("@/core/joined")("core/companion")
local Hold = require("@/core/joined")("core/hold")
local Kit = require("@/core/joined_quests")("quests/kit")
local Ways = require("@/core/joined_quests")("quests/ways")
local Places = require("@/core/joined_modes")("escort/places")
local Run = require("@/core/joined_quests")("quests/run")
local Scientist = require("@/core/joined_base")("scientist")

local LAB_WITHIN = 9000.0
local SHOP_LEAST, SHOP_MOST = 150.0, 900.0
local SEARCH = 140.0 -- metres around the lab that you are told to look in
local HEARS_FROM, FAN_EVERY = 150.0, 2.6
local FAN, CAN, COOLER = "prop_am_fan_stand_01a", "prop_am_beer_logger_can_01a", "prop_am_icebox_01a"
local LADDERS = { "prop_am_ladder_01a", "prop_am_con_ladder_01a", "prop_am_wood_planks_01a" }
local CARS = { "minivan", "primo", "stanier" }
local NO_WAY_IN = 45.0 -- seconds at the shop before there is a second can outside
local WORKS_FOR, WORKS_WITHIN = 100.0, 16.0

local function lab(m: any): any
    return m.places.lab
end

local function doctor_stands(m: any)
    if not Kit.is_there("doctor") then
        Kit.person("doctor", Scientist, m.places.door)
    end
end

-- From here on he comes along, and can be bitten.
local function doctor_comes(m: any)
    if Companion.state == "off" or Companion.state == "gone" then
        local at = Kit.at("doctor") or m.places.door
        Kit.off("doctor")
        Companion.open({ name = Scientist.name, stand_ins = Scientist.stand_ins, says = Scientist.says, bites = 5, rest = 8, down_for = 45, talks = true }, at.x, at.y, at.z)
        Companion.follow()
    end
end

local function fans(m: any, on: boolean)
    m.data.fans = on
    if on and Kit.away(lab(m)) < HEARS_FROM and Kit.you() ~= nil and (m.data.next_fan or 0) <= m.data.clock then
        m.data.next_fan = m.data.clock + FAN_EVERY
        Kit.sound("vacuum", lab(m), HEARS_FROM, 0.8)
    end
end

return Run.new({
    name = "Second opinion",
    number = 4,
    of = 6,
    empty = 1.0,
    hour = 9,
    opening = { "MORNING", "There is one doctor left, and he has written you down" },
    again = { "THE DOCTOR SIGHS", "He has written that down as well" },

    anchor = function(m, from)
        m.places.lab = Kit.closest(Places.labs, from, 0, LAB_WITHIN)
        return m.places.lab
    end,
    wake = function(m, from)
        local at = Kit.at_street(m.places.lab or Kit.street(from, 200), 100)
        m.places.lab = at
        m.places.door = Kit.beside(at, 7)
        local kept = m.facts.merle == "kept"
        local start = Kit.street(at, if kept then 60 else 330)
        local turn = math.random() * math.pi * 2
        m.places.search = { x = at.x + math.cos(turn) * SEARCH * 0.5, y = at.y + math.sin(turn) * SEARCH * 0.5, z = at.z }
        local shop = Kit.closest(Places.shops, at, SHOP_LEAST, SHOP_MOST)
        m.places.shop = if shop ~= nil and Ways.length(at, shop, SHOP_MOST * 1.5) ~= nil then shop else Kit.street(at, 380)
        m.places.shop = Kit.roadside(Kit.at_street(m.places.shop, 120)) -- in front of it; many have no way in
        m.places.motor = Kit.beside(Kit.street(at, 210), 6)
        return { x = start.x, y = start.y, z = start.z, heading = Kit.way(start, at) }
    end,

    start = function(m)
        m.data.clock = 0
        for i = 0, 2 do
            local turn = i * 2.1
            Kit.thing(FAN, Kit.beside({ x = lab(m).x + math.cos(turn) * 6, y = lab(m).y + math.sin(turn) * 6, z = lab(m).z }, 2), turn)
        end
        if m.facts.merle ~= "kept" then
            Kit.thing(LADDERS, Kit.beside(m.places.door, 4), 0)
        end
    end,
    think = function(m, _, dt)
        m.data.clock += dt
        if Companion.state == "gone" then
            m.trip.fail("NO DOCTOR, NO CURE", "Somebody has to look after him")
            return true
        end
        fans(m, m.data.quiet ~= true)
        return false
    end,
    card = function(m)
        return { { "Doctor", if Companion.state == "off" then "At his lab" else Companion.health() }, { "Sniffer", if m.data.hold ~= nil then Hold.words(m.data.hold) else "In pieces" } }
    end,

    steps = {
        {
            name = "find him",
            save = true,
            enter = function(m)
                Kit.loan(m, "Somebody")
                doctor_stands(m)
                if m.facts.merle == "kept" then
                    m.trip.say("", { "The white house with the fans. Merle was right." }, 4)
                    m.trip.task("Go to the doctor's door", m.places.door)
                else
                    m.data.search = { word = "" }
                    m.data.ring = Kit.ring(m.places.search, SEARCH)
                    m.trip.task("Search the circle. Listen for fans", m.places.search)
                    m.trip.messages("BOB", { { "Bob", "Merle said it's loud. So walk around and be quiet for once." } })
                end
            end,
            think = function(m, player)
                if m.since > 6 then
                    Kit.some(player, 3, 6)
                end
                local search = m.data.search
                if search ~= nil then
                    local word = search.word
                    Kit.warmer(search, lab(m))
                    if Kit.away(m.places.search) < SEARCH * 1.2 and not search.on then
                        search.on = true
                        m.trip.task("Listen for fans", nil)
                    end
                    if search.on and search.word ~= word then
                        m.trip.task(if search.word == "Colder" then "Quieter. The other way" elseif search.word == "Hot" then "Very loud now" else "Louder", nil)
                    end
                    if m.since > 200 and not search.helped then
                        search.helped = true
                        m.trip.task("There. The house with the fans", m.places.door)
                    end
                end
                return Kit.away(m.places.door) <= 5 and Kit.is_there("doctor") or (Kit.away(m.places.door) <= 5 and m.since > 30)
            end,
            leave = function(m)
                Kit.unmark(m.data.ring)
                Kit.end_fight()
            end,
            skip = function(m, player)
                m.trip.jump(player, m.places.door)
            end,
        },
        Run.talk("door", "", { "The door opens. It closes. It opens again." }, 3.5, function(m)
            Kit.calm()
            m.trip.task("Talk to the doctor", nil)
            Kit.sound("knock", m.places.door, 40)
        end),
        Run.talk("diagnosis", "Dr. Force", {
            "You're dead. I wrote it down.",
            "I wrote it down twice.",
            "You don't have a germ problem. You have an address problem.",
            "This city hangs on the first one who coughed. When he goes, it lets go of whoever doesn't belong here.",
        }, 4.6, function(m)
            Kit.look("doctor")
            if m.facts.merle ~= "kept" then
                m.data.ladder = true
            end
        end),
        Run.talk("the price", "You", { "What happens to the people here when he's gone?" }, 4),
        Run.talk("breathe out", "Dr. Force", { "They get to breathe out.", "I can build a sniffer that finds him. I need a can that nobody has opened, and a motor." }, 5),
        {
            name = "can",
            save = true,
            enter = function(m)
                doctor_stands(m)
                m.trip.task("Get an unopened can from outside the shop", m.places.shop)
                Kit.car(CARS, Kit.at_street(m.places.door, 60))
                Kit.mist(m.places.shop, 6)
                m.data.at_shop = 0
                m.data.taken = false
                Kit.pick_up(m.places.shop, CAN, function()
                    m.data.taken = true
                end)
                m.trip.say("Dr. Force", { "I told them canned air was a bad idea. I told them twice. They put it on the can.", "The air around that shop is awful. Don't enjoy it." }, 5)
            end,
            think = function(m, player, dt)
                local near = Kit.away(m.places.shop)
                if near < 45 and not m.data.guarded then
                    m.data.guarded = true
                    Kit.fight({ count = 6, most = 4, every = 2.0, seconds = 80, where = Kit.around(m.places.shop, 22) })
                end
                if m.data.guarded then
                    Kit.fought(player)
                end
                if near < 25 then
                    m.data.at_shop += dt
                    if m.data.at_shop > NO_WAY_IN and not m.data.second then
                        m.data.second = Kit.at_street(m.places.shop, 60)
                        Kit.pick_up(m.data.second, CAN, function()
                            m.data.taken = true
                        end)
                        m.trip.say("", { "There is one out here, on the street." }, 4)
                        m.trip.task("Get the can on the street", m.data.second)
                    end
                end
                return m.data.taken
            end,
            leave = Kit.end_fight,
            skip = function(m, player)
                m.trip.jump(player, m.data.second or m.places.shop)
            end,
        },
        Run.reach("back with it", "Bring the can to the doctor", function(m)
            return m.places.door
        end, 6, {
            enter = function(m)
                m.trip.say("", { "It is still cold. The can smiles at you." }, 4)
            end,
            think = function(_, player)
                Kit.some(player, 3, 7)
                return nil
            end,
        }),
        Run.talk("he comes too", "Dr. Force", { "Unopened. You have more self-control than my whole department.", "I'm coming for the motor. You'd bring me a toaster." }, 4.5, function()
            Kit.calm()
            Kit.look("doctor")
        end),
        Run.reach("motor", "Take the doctor to the cooling unit", function(m)
            return m.places.motor
        end, 6, {
            save = true,
            on_foot = true,
            enter = function(m)
                doctor_comes(m)
                if not m.data.cooler then
                    m.data.cooler = Kit.thing(COOLER, m.places.motor, 0)
                end
            end,
            think = function(m, player)
                Kit.some(player, 3, 6)
                if Kit.away(m.places.motor) <= 6 and not Companion.is_near(m.places.motor.x, m.places.motor.y, m.places.motor.z, 20) and m.since < 120 then
                    return false -- he has to get there too
                end
                return nil
            end,
        }),
        {
            name = "screws",
            enter = function(m)
                m.data.hold = Hold.new(m.places.motor.x, m.places.motor.y, m.places.motor.z, 20, 14)
                m.trip.task("Cover him while he takes the motor out", nil)
                m.trip.say("Dr. Force", { "Four screws. One of them is angry." }, 4)
                Kit.fight({ count = 6, most = 4, every = 2.5, seconds = 60 })
            end,
            think = function(m, player)
                Kit.fought(player)
                return Hold.tick(m.data.hold, player) or m.since > 90
            end,
            leave = function(m)
                Kit.end_fight()
                m.data.hold = nil
            end,
        },
        Run.reach("home", "Take him back to his lab", function(m)
            return m.places.door
        end, 9, {
            enter = function(m)
                doctor_comes(m)
                m.trip.say("Dr. Force", { "Got it. Don't tell the ice cream." }, 3.5)
            end,
            think = function(_, player)
                Kit.some(player, 3, 7)
                return nil
            end,
        }),
        {
            name = "fans off",
            save = true,
            enter = function(m)
                doctor_comes(m)
                Companion.stay(m.places.door.x, m.places.door.y, m.places.door.z)
                m.data.quiet = true
                m.data.hold = Hold.new(m.places.door.x, m.places.door.y, m.places.door.z, WORKS_WITHIN, WORKS_FOR)
                m.trip.task("The fans are off. Keep him alive", m.places.door)
                m.trip.say("Dr. Force", { "I need the power for this. All of it. The fans go off.", "Three minutes. Two if you don't talk to me." }, 4)
                Kit.passes(10, 11, WORKS_FOR)
            end,
            think = function(m, player)
                if m.since > 5 then
                    Kit.some(player, if Hold.part(m.data.hold) > 0.6 then 6 else 4, 3.2)
                end
                City.rule("hunt_you", true)
                local part = Hold.part(m.data.hold)
                if part > 0.5 and not m.data.half then
                    m.data.half = true
                    m.trip.say("Dr. Force", { "Half of it works. I don't know which half." }, 4)
                end
                return Hold.tick(m.data.hold, player) or m.since > WORKS_FOR * 2.5
            end,
            leave = function(m)
                City.rule("hunt_you", nil)
                m.data.quiet = false
            end,
        },
        Run.talk("it spins", "", { "A tray of glass falls over. It is quiet, and then the fans come back.", "The sniffer spins, waits, and points at you. Then it turns away." }, 4.5, function(m)
            Kit.calm()
            m.trip.task("Listen to the doctor", nil)
            Kit.sound("gust", m.places.door, 60)
        end),
        Run.talk("no notice", "Dr. Force", { "It does that with people who have died. Take no notice.", "It wants to go to the beach. Everything bad here started with something free." }, 5),
        {
            name = "over",
            enter = function(m)
                m.trip.done("MISSION 4 DONE", "Second opinion. Next: Who coughed first?")
            end,
            think = function()
                return false
            end,
        },
    },
})
end

parts["quests/who_coughed"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The Bad Can, mission 5: Who coughed first? A trail of cans, a tape, a costume that was torn from the inside, and a woman on a
-- bus who has seen you before.

local Host = require("@/host")
local Kit = require("@/core/joined_quests")("quests/kit")
local Run = require("@/core/joined_quests")("quests/run")
local Spots = require("@/core/joined_2")("core/spots")

local CANS = 5
local CAN, COUNTER, SUIT = "prop_am_beer_logger_can_01a", "prop_am_icebox_01a", { "prop_am_barrel_metal_01a", "prop_am_barrel_plastic_01a" }
local TAPE = { "prop_am_radio_01a", "prop_am_boombox_01a", "prop_am_box_cardboard_flat_01a" }
local BUSES = { "bus2", "airbus", "rentalbus" }
local TO_THE_STAND, SEARCH = 420.0, 70.0
local DOT = { name = "Dot", stand_ins = { "a_f_x_aa_hospitalpatients_mixed_mixed_mid_00", "a_f_x_aa_tourist_casual_xxl_low_00" } }
local FOUND = {
    "A can, opened from the inside.",
    "Another one. The footprints beside it get bigger.",
    "Three in a row. Somebody was very thirsty, or very full.",
    "This one is still warm.",
}

-- Something to look for in a circle, warmer and colder.
local function search(name: string, words: string, where: (any) -> any, more: any): any
    return {
        name = name,
        save = true,
        enter = function(m)
            local at, turn = where(m), math.random() * math.pi * 2
            m.data.middle = { x = at.x + math.cos(turn) * SEARCH * 0.6, y = at.y + math.sin(turn) * SEARCH * 0.6, z = at.z }
            m.data.ring = Kit.ring(m.data.middle, SEARCH)
            m.data.search = { word = "" }
            m.data.told = ""
            m.trip.task(words, m.data.middle)
            more.enter(m)
        end,
        think = function(m, player)
            Kit.some(player, 2, 9)
            local s, at = m.data.search, where(m)
            if Kit.away(m.data.middle) < SEARCH + 10 then
                Kit.warmer(s, at)
                local word = if s.word == "" then words else words .. ". " .. s.word
                if m.data.told ~= word then
                    m.data.told = word
                    m.trip.task(word, nil)
                end
            end
            if m.since > 110 and not m.data.shown then
                m.data.shown = true
                m.trip.task(words, at) -- long enough
                m.data.told = words
            end
            return Kit.away(at) <= 3.5
        end,
        leave = function(m)
            Kit.unmark(m.data.ring)
            m.data.shown = false
            Kit.end_fight()
        end,
        skip = function(m, player)
            m.trip.jump(player, where(m))
        end,
    }
end

return Run.new({
    name = "Who coughed first?",
    number = 5,
    of = 6,
    empty = 1.0,
    hour = 17,
    opening = { "LATE AFTERNOON", "The sniffer pulls at your hand like a dog" },
    again = { "WHERE WERE WE", "You have lost some time, but no clue" },

    wake = function(m, from)
        local stand = Kit.street(from, TO_THE_STAND)
        m.places.stand = Kit.beside(stand, 8)
        m.places.tape = Kit.beside(Kit.street(stand, 150), 10)
        m.places.suit = Kit.beside(Kit.street(m.places.tape, 150), 10)
        local x, y, z, heading = nil, 0.0, 0.0, 0.0
        local near = Kit.street(m.places.suit, 170)
        x, y, z, heading = Spots.parking(near.x, near.y, near.z, 80)
        m.places.bus = if x ~= nil then { x = x, y = y, z = z, heading = heading } else near
        local start = Kit.at_street(from, 80)
        m.places.cans = {}
        for i = 1, CANS do
            m.places.cans[i] = Kit.beside(Kit.on_the_way(start, m.places.stand, i / (CANS + 1)), 6)
        end
        return { x = start.x, y = start.y, z = start.z, heading = Kit.way(start, m.places.cans[1]) }
    end,

    start = function(m)
        for i, at in m.places.cans do
            Kit.thing(CAN, at)
            Kit.thing(CAN, Kit.beside(at, 2))
            if i == CANS then
                Kit.mist(at, 3)
            end
        end
        Kit.thing(COUNTER, m.places.stand, 0)
        Kit.thing(CAN, Kit.beside(m.places.stand, 2))
        Kit.thing(TAPE, m.places.tape)
        Kit.thing(SUIT, m.places.suit, 0)
        Kit.mist(m.places.suit, 2.5)
        Kit.car(BUSES, m.places.bus, 14)
        Kit.lamp(m.places.bus, { 255, 214, 150 }, 12)
        m.places.dot = m.places.dot or Kit.beside(m.places.bus, 6)
        Kit.person("dot", DOT, m.places.dot)
    end,
    card = function(m)
        return { { "Clues", string.format("%d of 4", m.clues or 0) } }
    end,

    steps = {
        {
            name = "trail",
            save = true,
            enter = function(m)
                m.clues, m.data.can = 0, 1
                Kit.loan(m, "The doctor")
                Kit.passes(17, 18, 200)
                m.trip.task("Follow the cans: 1 of " .. CANS, m.places.cans[1])
                m.trip.messages("DR. FORCE", { { "Dr. Force", "Find the first one who coughed. The sniffer likes cans. Follow the cans." }, { "You", "And if it points at me again?" }, { "Dr. Force", "Don't be flattered." } })
            end,
            think = function(m, player)
                if m.since > 5 then
                    Kit.some(player, 5, 3.5)
                end
                local n = m.data.can
                if Kit.away(m.places.cans[n]) <= 6 then
                    if FOUND[n] ~= nil then
                        m.trip.say("", { FOUND[n] }, 4)
                    end
                    m.data.can = n + 1
                    if n >= CANS then
                        return true
                    end
                    m.trip.task(string.format("Follow the cans: %d of %d", n + 1, CANS), m.places.cans[n + 1])
                end
                return false
            end,
            skip = function(m, player)
                m.data.can = CANS
                m.trip.jump(player, m.places.cans[CANS])
            end,
            leave = Kit.end_fight,
        },
        Run.reach("stand", "Look at the stand", function(m)
            return m.places.stand
        end, 5),
        Run.talk("banner", "", { "A stand on its side. A banner, torn in the middle.", "\"FREE! TASTE A BETTER PLACE.\"", "One hour is marked on the timetable. Somebody drew a heart next to it." }, 4, function(m)
            Kit.calm()
            m.clues = 1
            m.trip.task("Read the banner", nil)
        end),
        search("tape", "Find what is still talking", function(m)
            return m.places.tape
        end, { enter = function()
            Kit.passes(18, 18.5, 120)
        end }),
        Run.talk("hour nine", "Tape", { "Hour nine. A kid hugged me. I can't feel my feet.", "Great turnout.", "They said to look like I enjoy it. I do, kind of." }, 4.5, function(m)
            Kit.calm()
            m.clues = 2
            m.trip.task("Listen to the tape", nil)
        end),
        Run.talk("cough", "", { "A cough. Then only music." }, 4, function(m)
            Kit.sound("cough_2", m.places.tape, 30, 1)
        end),
        search("costume", "Find where the trail stops", function(m)
            return m.places.suit
        end, { enter = function()
            Kit.passes(18.5, 19, 120)
        end }),
        Run.talk("badge", "", { "A costume shaped like a can. It is split, from the inside.", "There is a badge in it: \"DALE PRUITT. Brand Friend. Trial week.\"" }, 5, function(m)
            Kit.calm()
            m.clues = 3
            m.trip.task("Read the badge", nil)
        end),
        Run.reach("bus", "Somebody left a light on", function(m)
            return m.places.dot
        end, 5, {
            save = true,
            enter = function()
                Kit.passes(19, 19.7, 90)
            end,
            think = function(m, player)
                Kit.some(player, 2, 9)
                if Kit.away(m.places.dot) <= 5 and not Kit.is_there("dot") and m.since < 60 then
                    return false
                end
                return nil
            end,
        }),
        Run.talk("Dot", "Dot", {
            "I drove this line thirty-one years.",
            "The last night, there was one seat. You had it.",
            "I got to the door and you looked at me, and you got up. You said you'd get the next one.",
            "There wasn't a next one. You knew that. You're a bad liar.",
        }, 5, function(m)
            Kit.calm()
            Kit.look("dot")
            m.clues = 4
            m.trip.task("Listen to Dot", nil)
        end),
        Run.talk("not me", "You", { "That doesn't sound like me." }, 3.5),
        Run.talk("no", "Dot", { "No. I thought that too.", "The can man went back to where they filled him. They always go back to work.", "Here. Your ticket. One person, one way. You never used it." }, 5),
        {
            name = "over",
            enter = function(m)
                Host.log("quest: the ticket is yours")
                m.trip.fact("ticket", "1")
                m.trip.done("MISSION 5 DONE", "Who coughed first? Next: Ground zero")
            end,
            think = function()
                return false
            end,
        },
    },
})
end

parts["quests/ground_zero"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The Bad Can, mission 6: Ground zero. The factory where Dale Pruitt was filled. Somebody at the bus stop has your face, and Dale
-- is still on his shift. He is the first one who coughed; when he lies down, you wake up at home.

local OwnPrompt = require("@/core/joined_rare")("core/own_prompt")
local BigForm = require("@/core/joined")("core/big_form")
local Bob = require("@/bob")
local City = require("@/core/joined_quests")("quests/city")
local Events = require("@/core/joined_base")("core/events")
local FreshAir = require("@/core/joined")("core/fresh_air")
local Game = require("@/core/joined_base")("core/game")
local Gear = require("@/core/joined")("core/gear")
local Kinds = require("@/core/joined_base")("core/kinds")
local Kit = require("@/core/joined_quests")("quests/kit")
local Look = require("@/core/joined_screens")("ui/look")
local PatientZero = require("@/core/joined_base")("patient_zero") :: any
local Places = require("@/core/joined_modes")("escort/places")
local Run = require("@/core/joined_quests")("quests/run")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")

local FACTORY_WITHIN = 12000.0
local FAN, CAN = "prop_am_fan_stand_01a", "prop_am_beer_logger_can_01a"
local PHONE = { "prop_am_phone_01a", "prop_am_cellphone_01a", "prop_am_beer_logger_can_01a" }
local CARS = { "granger", "minivan", "primo" }
local PEOPLE = { Lucia = "player_story000_00", Jason = "player_story000_01" }
local HEALTH = 6.0 -- times that of a zombie
local SITS_AT = 0.14 -- of his health
local FANS, FAN_REACH, FAN_FOR, FAN_RESTS = 3, 10.0, 16.0, 35.0
local COMES_AT, STOPS_AT = 45.0, 7.0
local STARES = 5.0 -- seconds he stands there once he is big

local zero = Kinds.make(PatientZero)
local boss: any = nil -- him, for as long as the mission lasts
local hit = false
local yard: any = nil
local gone = false -- he died before he could sit down
local you_died = false
local yours: any = nil -- the one with your face

Events.on("hit", function(z)
    if boss ~= nil and z == boss and yard ~= nil and Kit.away(yard) < 32 then -- else it was somebody else, or his landing
        hit = true
    end
end)
Events.on("died", function(z, cause)
    if boss ~= nil and z == boss then
        gone = cause ~= "lost"
        boss = nil
    elseif yours ~= nil and z == yours then
        yours, you_died = nil, true
    end
end)

local function gift(m: any): (string, string)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local answer = m.facts.answer or "alive"
    if answer == "robbed" then
        if Game.exists(player) then
            Gear.refill(player)
        end
        return "You know where the good stuff is. I brought it.", "Bob hands you ammo for everything you carry."
    elseif answer == "out" then
        Kit.car(CARS, Kit.at_street(m.places.gate, 40))
        return "You said you tried to get out. So I brought a car. It's got half a door.", "The car is yours. The fight is still over there."
    end
    if Game.exists(player) then
        Gear.second_wind(player)
        Gear.give({ name = "Body Armor", does = "armor" }, player)
    end
    return "It's on your tab. It's water. I'm not a monster.", "A bottle of water, and a vest with somebody else's name on it."
end

local function boss_left(): number
    return if boss ~= nil and Game.exists(boss.ped) then Zombies.health_left(boss) else 0
end

return Run.new({
    name = "Ground zero",
    number = 6,
    of = 6,
    empty = 1.0,
    hour = 22,
    opening = { "NIGHT", "The factory gate. The lights are still on" },
    again = { "NOT YET", "Bob pulls you back to the gate" },
    rules = { air_seconds = 90 },

    anchor = function(m, from)
        m.places.factory = Kit.closest(Places.factories, from, 0, FACTORY_WITHIN)
        return m.places.factory
    end,
    wake = function(m, from)
        local factory = m.places.factory or Kit.street(from, 250)
        local near = Kit.at_street(factory, 120)
        for i = 0, 7 do -- not up on a bridge that goes past it
            if math.abs(near.z - factory.z) <= 4 then
                break
            end
            local turn = i * math.pi / 4
            near = Kit.at_street({ x = factory.x + math.cos(turn) * 60, y = factory.y + math.sin(turn) * 60, z = factory.z }, 90)
        end
        local x, y, z = Spots.room(near.x, near.y, near.z, 60)
        m.places.yard = if x ~= nil then { x = x, y = y, z = z } else near
        m.places.gate = Kit.street(m.places.yard, 170)
        m.places.road = Kit.on_the_way(m.places.gate, m.places.yard, 0.45)
        m.places.stop = Kit.roadside(m.places.road)
        m.places.phone = Kit.beside(Kit.on_the_way(m.places.gate, m.places.yard, 0.65), 6)
        m.places.fans = {}
        for i = 1, FANS do
            local turn = i / FANS * math.pi * 2
            m.places.fans[i] = Kit.beside({ x = m.places.yard.x + math.cos(turn) * 22, y = m.places.yard.y + math.sin(turn) * 22, z = m.places.yard.z }, 5)
        end
        m.met, m.dale_left = false, nil
        yard = m.places.yard
        return { x = m.places.gate.x, y = m.places.gate.y, z = m.places.gate.z, heading = Kit.way(m.places.gate, m.places.yard) }
    end,

    start = function(m)
        boss, hit, gone, yours, you_died = nil, false, false, nil, false
        m.data.fan_at = {}
        yard = m.places.yard
        Kit.person("bob", Bob, Kit.beside(m.places.gate, 4))
        Kit.lamp(m.places.gate, { 255, 214, 150 }, 14)
        Kit.lamp(m.places.yard, { 200, 160, 255 }, 26)
        for _, at in m.places.fans do
            Kit.thing(FAN, at, 0)
            Kit.lamp(at, { 170, 235, 255 }, 7)
        end
        Kit.bus_stop(m.places.stop, m.places.road, 1)
        for i = 1, 4 do
            Kit.thing(CAN, Kit.beside(m.places.yard, 4 + i))
        end
    end,
    stop = function()
        boss, yours = nil, nil
        FreshAir.clear()
    end,
    card = function()
        return if boss ~= nil then { { "Dale", string.format("%d%%", math.ceil(boss_left() * 100)) } } else {}
    end,

    steps = {
        {
            name = "gate",
            save = true,
            enter = function(m)
                Kit.loan(m, "Bob")
                m.trip.task("Talk to Bob", Kit.at("bob"))
            end,
            think = function(m)
                return Kit.away(Kit.at("bob")) <= 5 and (Kit.is_there("bob") or m.since > 25)
            end,
            skip = function(m, player)
                m.trip.jump(player, Kit.at("bob"))
            end,
        },
        Run.talk("scared", "Bob", { "I'd come in, but I have a thing.", "The thing is that I'm scared." }, 3.5, function(m)
            Kit.look("bob")
            m.trip.task("Talk to Bob", nil)
        end),
        {
            name = "gift",
            enter = function(m)
                local says, what = gift(m)
                m.trip.say("Bob", { says }, 5)
                m.data.what = what
            end,
            think = function(m)
                if not m.trip.saying() and m.data.what ~= nil then
                    m.trip.say("", { m.data.what }, 4)
                    m.data.what = nil
                end
                return m.data.what == nil and not m.trip.saying()
            end,
        },
        {
            name = "bus stop",
            enter = function(m)
                m.trip.task("Go to the factory", m.places.yard)
            end,
            think = function(m)
                if m.met then
                    return "phone"
                end
                if not m.data.asked and Kit.away(m.places.stop) < 60 then
                    m.data.asked = true
                    Kit.zombie_as(PEOPLE[m.trip.name] or PEOPLE.Lucia, m.places.stop, function(z)
                        yours = z
                        m.data.came = true
                    end)
                end
                return Kit.away(m.places.stop) <= STOPS_AT + 9 and (m.data.came == true or m.since > 45) or Kit.away(m.places.yard) < 40
            end,
            skip = function(m, player)
                m.trip.jump(player, m.places.stop)
            end,
        },
        {
            name = "your face",
            enter = function(m)
                m.trip.task("Somebody is waiting for a bus", nil)
                Kit.sound("heartbeat", nil, nil, 1)
                m.trip.say("", { "It walks the way you walk. Under all that purple it could be anyone. It could be you.", "It lifts an arm, as if it wants you to have the seat." }, 3.5)
                m.data.beat = 0
            end,
            think = function(m, player)
                if m.trip.saying() and not m.data.angry then
                    if yours ~= nil then
                        Zombies.hold(yours, 0.6)
                    end
                    return false
                end
                if not m.data.angry then
                    m.data.angry = true
                    m.trip.say("You", { "That's my walk." }, 3)
                    m.trip.task("Put it to rest", nil)
                    City.rule("hunt_you", true)
                end
                if m.since > m.data.beat then
                    m.data.beat = m.since + 1.6
                    Kit.sound("heartbeat", nil, nil, 0.8)
                end
                -- In the wind of a fan it goes by itself.
                return you_died or yours == nil or m.since > 100 or Kit.away(m.places.stop) > 120 or Game.dead(player)
            end,
            leave = function(m)
                City.rule("hunt_you", nil)
                m.met = true
                yours = nil
            end,
        },
        Run.talk("ticket", "", { "It had a ticket in its hand. The same one as yours." }, 4, function(m)
            m.trip.task("Go to the factory", m.places.yard)
        end),
        {
            name = "phone",
            enter = function(m)
                m.trip.task("Something blinks in the grass", m.places.phone)
                if m.facts.phone == nil then
                    Kit.thing(PHONE, m.places.phone)
                    Kit.mark(m.places.phone)
                end
            end,
            think = function(m, player)
                Kit.some(player, 2, 9)
                if m.facts.phone ~= nil then
                    return true
                elseif Kit.away(m.places.phone) <= 3.5 then
                    m.trip.fact("phone", "1")
                    m.trip.say("", { "A phone with a cracked glass. Locked. One message, not sent.", "\"Don't drink it.\"" }, 4)
                    return true
                end
                return Kit.away(m.places.yard) < 25
            end,
            skip = function(m, player)
                m.trip.jump(player, m.places.phone)
            end,
            leave = Kit.end_fight,
        },
        {
            name = "to Dale",
            save = true,
            enter = function(m)
                m.met = true
                m.places.yard.who = "Dale"
                m.data.sent, m.data.again, m.data.grown = false, false, false
                hit, gone = false, false
                m.trip.task("Go to the loading bay", m.places.yard)
            end,
            think = function(m)
                if not m.data.sent and Kit.away(m.places.yard) < COMES_AT + 25 then
                    m.data.sent = true
                    Zombies.spawn(m.places.yard.x, m.places.yard.y, m.places.yard.z, function(z)
                        if z ~= nil and m.trip ~= nil then
                            boss = z
                            Zombies.crown(z, HEALTH * City.level().many, false)
                            Zombies.evolve(z, zero)
                        end
                    end)
                end
                if boss ~= nil then
                    Zombies.hold(boss, 0.6) -- he waves, he does not bite
                elseif m.data.sent and m.since > 40 and not m.data.again then
                    m.data.again, m.data.sent = true, false
                end
                return gone or boss ~= nil and (Kit.away(m.places.yard) < 24 or hit)
            end,
            skip = function(m, player)
                m.trip.jump(player, m.places.yard)
            end,
        },
        {
            name = "free sample",
            enter = function(m)
                m.trip.task("Dale is still on his shift", nil)
                m.trip.say("Dale", { "Free sample?", "Free sample?", "Free--" }, 2.6)
            end,
            think = function(m)
                if boss == nil then
                    return if gone then "Dale" else "to Dale"
                end
                Zombies.hold(boss, 0.6)
                return hit or not m.trip.saying()
            end,
        },
        {
            name = "Dale",
            enter = function(m)
                m.trip.quiet()
                m.data.closing = Game.now
                m.data.fan, m.data.next_fan = nil, 0
                m.trip.task(Kit.key("Fight Dale. Fans hurt him, switch one on"), nil)
                City.rule("bite_damage", Kit.cfg.bite_damage * City.level().bite * 0.6)
                City.rule("gentle", 0.4) -- his foot
                m.trip.say("Bob", { "The fans! He hates the fans!" }, 4)
                City.rule("hunt_you", true)
                Events.fire("hive")
            end,
            think = function(m, player)
                if boss == nil then
                    if gone then
                        return true
                    end
                    return "to Dale" -- he wandered off, and comes back to the loading bay
                end
                if not m.data.grown and (hit or m.since > 6) then
                    m.data.grown = m.since
                    BigForm.grow(boss)
                end
                if m.data.grown and m.since < m.data.grown + STARES then
                    Zombies.hold(boss, 0.6) -- time to get away from him
                elseif m.data.grown and m.data.grown_up ~= boss then
                    m.data.grown_up = boss
                    if m.dale_left ~= nil then -- you had him that far before
                        Zombies.set_health_left(boss, math.min(1, m.dale_left + 0.1))
                    end
                end
                local left = boss_left()
                if m.data.grown_up == boss then
                    m.dale_left = left
                    Kit.some(player, if left < 0.5 then 3 else 2, 6)
                end
                if m.since >= m.data.next_fan then
                    m.data.next_fan = m.since + 1.5
                    local best = nil
                    for i, at in m.places.fans do
                        if Game.now >= (m.data.fan_at[i] or 0) and (best == nil or Kit.away(at) < Kit.away(best) - 4) then
                            best = at
                        end
                    end
                    if best ~= nil and best ~= m.data.fan then
                        m.data.fan = best
                        m.trip.task(Kit.key("Fight Dale. Fans hurt him, switch one on"), best)
                    end
                end
                for i, at in m.places.fans do
                    if Kit.away(at) <= 5 and Game.now >= (m.data.fan_at[i] or 0) then
                        OwnPrompt.offer({ text = "Switch the fan on", x = at.x, y = at.y, z = at.z })
                    end
                end
                if Kit.used() then
                    for i, at in m.places.fans do
                        if Kit.away(at) <= 5 then
                            if Game.now >= (m.data.fan_at[i] or 0) then
                                m.data.fan_at[i] = Game.now + FAN_RESTS
                                FreshAir.open(at.x, at.y, at.z, FAN_REACH, FAN_FOR, nil, 1)
                                Kit.sound("vacuum", at, 60)
                                Events.fire("gain", "Fan on")
                            else
                                Events.fire("gain", "It has to cool down")
                            end
                        end
                    end
                end
                return left <= SITS_AT
            end,
            skip = function()
                if boss ~= nil then
                    hit = true
                    Zombies.set_health_left(boss, SITS_AT * 0.9)
                end
            end,
            leave = function()
                City.rule("hunt_you", nil)
                City.rule("gentle", nil)
                City.rule("bite_damage", Kit.cfg.bite_damage * City.level().bite)
            end,
            draw = function(_, draw)
                local w = 620
                local x = (draw.width() - w) / 2
                draw.rect(x - 6, 98, w + 12, 76, Look.INK)
                draw.rect(x, 146, w, 22, Look.SAND)
                draw.rect(x, 146, w * math.clamp(boss_left(), 0, 1), 22, Look.BREATH_DEEP)
                draw.text("DALE PRUITT", x + w / 2, 104, { size = 28, face = "heavy", color = Look.CREAM, align = "center" })
            end,
        },
        {
            name = "he sits",
            enter = function(m)
                Kit.end_fight()
                m.trip.task("It is over", nil)
                m.trip.say("Dale", { "Is my shift over?" }, 4)
            end,
            think = function(m)
                for _, z in Zombies.list do
                    Zombies.hold(z, 1)
                end
                return not m.trip.saying()
            end,
        },
        {
            name = "choice",
            enter = function(m)
                Kit.ask("Dale: Is my shift over?", {
                    { "Shift's over, Dale", "He lies down, and the city lets go of you. This ends The Bad Can." },
                    { "Walk away", "He stays, and so does this city. You can come back and finish it." },
                }, function(n)
                    m.data.picked = n
                end, 1)
            end,
            think = function(m)
                for _, z in Zombies.list do
                    Zombies.hold(z, 1)
                end
                if m.data.picked == 1 then
                    return "shift over"
                elseif m.data.picked == 2 then
                    return "walk away"
                end
                return false
            end,
        },
        {
            name = "shift over",
            enter = function(m)
                m.trip.say("You", { "Shift's over, Dale." }, 3.5)
                Kit.sound("gust", nil, nil, 1)
                if boss ~= nil then
                    boss.boss = false
                end
                Zombies.clear()
            end,
            think = function(m)
                if m.data.last == nil and not m.trip.saying() then
                    m.data.last = true
                    m.trip.say("", { "He lies down. All over the city, they sit down where they are.", "Then there is wind. Real wind." }, 4.5)
                end
                return m.data.last and not m.trip.saying()
            end,
        },
        {
            name = "over",
            enter = function(m)
                m.trip.did("won_bad_can")
                m.trip.done("THE BAD CAN", "You wake up next to the cooler. A phone buzzes once")
            end,
            think = function()
                return false
            end,
        },
        {
            name = "walk away",
            enter = function(m)
                Zombies.clear()
                m.trip.leave("STILL DEAD, THEN?", "Bob: Good. I ordered too many sandwiches")
            end,
            think = function()
                return false
            end,
        },
    },
})
end

parts["quests/loop"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The Loop: the day of the outbreak, over and over, until nobody coughs at six. Only Krabby Karen remembers it as well. All five
-- missions are in here, because they share the beach, the people and the timetable. A day is short: minutes, not hours.

local OwnPrompt = require("@/core/joined_rare")("core/own_prompt")
local City = require("@/core/joined_quests")("quests/city")
local Voice = require("@/core/joined_extras")("quests/voice")
local Companion = require("@/core/joined")("core/companion")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Karen = require("@/karen")
local Kinds = require("@/core/joined_base")("core/kinds")
local Kit = require("@/core/joined_quests")("quests/kit")
local Notices = require("@/core/joined_base")("ui/notices")
local Places = require("@/core/joined_modes")("escort/places")
local Run = require("@/core/joined_quests")("quests/run")
local Scientist = require("@/core/joined_base")("scientist")
local Settings = require("@/core/joined_base")("core/settings")
local UseKey = require("@/core/joined_2")("core/use_key")
local Zombies = require("@/core/zombies")

local cfg = Settings.values

local BEACH = { x = 1625, y = 133, z = 3 } -- Ocean Beach, on a road
local OF = 5
local CAN, ICEBOX, FAN = "prop_am_beer_logger_can_01a", "prop_am_icebox_01a", "prop_am_fan_stand_01a"
local BIN = "prop_am_barrel_plastic_01a"
local VANS = { "speedo", "rumpo", "burrito", "boxville", "minivan" }
local CARS = { "minivan", "primo", "stanier", "granger" }

local karens_looks = require("@/core/joined_extras_2")("quests/karens_looks")

local KAREN = { name = Karen.name, looks = karens_looks, stand_ins = Karen.stand_ins, says = { idle = { "I have opinions about this street.", "Is that how you walk?", "I had this breeze yesterday.", "That man will drop his ice cream. Wait. No. Now.", "I wrote to the mayor about that sign.", "Nobody here returns a shopping cart.", "I know how this day ends. Badly.", "You could thank me. People don't." }, up = { "I'm fine. I'll be writing a review." }, down = { "This is unacceptable!" }, ride = { "I'll sit in front. I always sit in front." } } }
local DALE = { name = "Dale", stand_ins = { "a_m_x_aa_sportsfan_casual_mixed_mid_00", "a_m_x_aa_tourist_casual_xxl_low_00" } }
local JOGGER = { name = "Jogger", stand_ins = { "a_f_x_aa_sportsfan_casual_mixed_mid_00", "a_f_x_aa_golfer_sport_mixed_mid_00" } }
local SLEEPER = { name = "Sleeper", stand_ins = { "a_m_x_aa_vagrant_mixed_mixed_low_00", "a_m_x_aa_tourist_casual_xxl_low_00" } }
local DRIVER = { name = "Driver", sign = "driver", stand_ins = { "s_m_x_aa_dockworker_00", "a_m_x_aa_tourist_casual_xxl_low_00" } }
local GUARD = { name = "Guard", stand_ins = { "s_m_x_aa_constructionworker_00", "s_m_x_aa_dockworker_00" } }
local VISITORS = {
    { name = "Visitor", stand_ins = { "a_m_x_aa_tourist_casual_xxl_low_00" } },
    { name = "Visitor", stand_ins = { "a_f_x_aa_tourist_casual_xxl_low_00" } },
    { name = "Visitor", stand_ins = { "a_f_x_aa_golfer_sport_mixed_mid_00" } },
    { name = "Visitor", stand_ins = { "a_m_x_aa_golfer_sport_mixed_mid_00" } },
}

local function beach(m: any)
    local at = Kit.at_street(BEACH, 150)
    m.places.road = at
    m.places.stand = Kit.roadside(at) -- not where the cars go
    m.places.bench = Kit.roadside(Kit.on_the_way(at, Kit.street(at, 70), 0.8))
    m.places.home = Kit.street(at, 260)
    m.places.coffee = Kit.beside(Kit.street(m.places.home, 90), 7)
end

local function anchor(): any
    return { x = BEACH.x, y = BEACH.y, z = BEACH.z }
end

-- The stand with the free cans.
local function put_stand(m: any)
    Kit.thing(ICEBOX, Kit.next_to(m.places.stand, 2.2), 0) -- not on the spot you walk to
    Kit.thing(FAN, Kit.beside(m.places.stand, 3), 0)
    for i = 1, 3 do
        Kit.thing(CAN, Kit.beside(m.places.stand, 1.5 + i * 0.5))
    end
end

local function over(title: string, help: string): any
    return {
        name = "over",
        enter = function(m)
            m.trip.done(title, help)
        end,
        think = function()
            return false
        end,
    }
end

local function face_karen(m: any)
    Kit.look("karen")
    m.trip.task("Listen to Karen", nil)
end

-- A van that brings cans. It is stopped when you talk to its driver three times, when you stand in its way, or when it can
-- not go on. `van.at` moves with it.
local PLEASE = { "Please.", "Pretty please.", "Pretty please, with ice." }
local GRUNTS = { "Hm?", "What was that?" }
local ASK_WITHIN, BLOCK_WITHIN, BLOCK_FOR, SLOW = 9.0, 7.0, 6.0, 4.0
local TIPPED_FOR = 2.0 -- seconds on its side until it counts as stopped
local PACE = 0.5 -- of its speed, as the crow flies: corners, red lights and traffic

-- `minutes` is about when it arrives. It stands and loads cans until it has to leave for that.
local function send_van(m: any, id: string, name: string, from: any, to: any, speed: number, minutes: number)
    local van = Kit.driver(VANS, from, DRIVER, speed)
    local drives = Kit.between(from, to) / (speed * PACE)
    van.to, van.asked, van.blocked, van.goal, van.on_its_side = nil, 0, 0.0, to, 0.0
    van.leaves_at = Game.now + math.max(15, minutes * 60 - drives)
    van.rests_at = van.leaves_at
    van.hops, van.marked = true, true
    van.sign = { at = van.at, name = name, state = "" }
    m.data[id] = van
    Host.log(string.format("quest: %s leaves in %.0f s, %.0f m to go", name, van.leaves_at - Game.now, Kit.between(from, to)))
    return van
end

-- What the list on the screen says about it.
local function van_state(van: any, stopped: boolean?): string
    if stopped then
        van.sign.over, van.sign.state = true, "stopped"
        van.marked = false
        Kit.unmark(van.mark)
        van.mark = nil
    elseif Game.now < van.leaves_at then
        local left = math.ceil(van.leaves_at - Game.now)
        van.sign.state = string.format("still loading, leaves in %d:%02d", left // 60, left % 60)
    else
        van.sign.state = string.format("on its way, %d m to go", Kit.between(van.at, van.goal))
    end
    if not stopped and Kit.away(van.at) <= ASK_WITHIN and Kit.speed(van.car.vehicle) < SLOW then
        van.sign.state = UseKey.fill(Kit.key("ask the driver nicely"))
    end
    return van.sign.state
end

-- With every thought. True once it stands for good.
local function stop_van(m: any, van: any, dt: number, once: boolean?): boolean
    -- It leaves when it has loaded, and stops at red lights: every half a minute for a while.
    if Game.now >= van.rests_at and van.asked == 0 then
        if van.to ~= nil then
            van.to, van.rests_at = nil, Game.now + 14
        else
            van.to, van.rests_at = van.goal, Game.now + 28
        end
    end
    local vehicle = van.car.vehicle
    if vehicle == nil or not Game.exists(vehicle) then
        return false
    end
    local away, speed = Kit.away(van.at), Kit.speed(vehicle)
    if Game.now >= (van.next_log or 0) then
        van.next_log = Game.now + 20
        Host.log(string.format("quest: the van goes %.0f m a second, %.0f m to go, %.0f m from you", speed, Kit.between(van.at, van.goal), away))
    end
    if away <= ASK_WITHIN and speed < SLOW then
        if van.asked == 0 and not van.told then
            van.told = true
            Notices.say(if require("@/core/joined_base")("core/settings").values.own_prompts then "Ask nicely" else UseKey.fill(Kit.key("Ask nicely")))
        end
        OwnPrompt.offer({ text = "Ask the driver nicely", ped = vehicle })
        if Kit.used() and not m.trip.saying() then
            van.asked += 1
            Voice.say(if van.asked == 1 then "greet" else "thanks")
            van.to = nil
            m.trip.say("You", { PLEASE[math.min(van.asked, #PLEASE)] }, 1.6)
            if van.asked >= (if once then 1 else #PLEASE) then
                van.why = "asked"
                return true
            end
            van.grunts = GRUNTS[van.asked]
        elseif van.grunts ~= nil and not m.trip.saying() then
            m.trip.say("Driver", { van.grunts }, 1.6)
            van.grunts = nil
        end
    end
    if away <= BLOCK_WITHIN and speed < 1 and van.asked == 0 and Game.now >= van.leaves_at then
        van.blocked += dt
        if van.blocked >= BLOCK_FOR then
            van.why = "blocked"
            return true
        end
    end
    van.on_its_side = if Kit.tipped(vehicle) then van.on_its_side + dt else 0.0
    if van.on_its_side >= TIPPED_FOR then
        Host.log("quest: the van lies on its side, so it is stopped")
        van.why = "broken"
        return true
    end
    if Game.call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", vehicle, false, false) == false then
        van.why = "broken"
        return true
    end
    return false
end

local function got_there(van: any): boolean
    return Kit.between(van.at, van.goal) < 14
end

local Loop = {}

-- 1. Day one -----------------------------------------------------------------------------------------

Loop[1] = Run.new({
    name = "Day one",
    number = 1,
    of = OF,
    empty = 0.0,
    hour = 17.8,
    opening = { "5:50 PM", "You wake up on a bench. The sun is still up" },
    again = { "5:50 PM", "The same bench. The same crab" },
    rules = { hunt_you = false },
    anchor = anchor,
    wake = function(m)
        beach(m)
        return { x = m.places.bench.x, y = m.places.bench.y, z = m.places.bench.z, heading = Kit.way(m.places.bench, m.places.stand) }
    end,
    start = function(m)
        m.helped = 0
        put_stand(m)
        Kit.person("dale", DALE, Kit.beside(m.places.stand, 3.5))
        Kit.person("karen", KAREN, Kit.beside(m.places.stand, 5))
        m.data.people = {}
        for i, who in VISITORS do
            local turn = i * 1.6
            local at = Kit.beside({ x = m.places.stand.x + math.cos(turn) * (14 + i * 4), y = m.places.stand.y + math.sin(turn) * (14 + i * 4), z = m.places.stand.z }, 3, m.places.stand)
            Kit.person("visitor" .. i, who, at)
            m.data.people[i] = at
        end
    end,
    card = function(m)
        return { { "Sent home", string.format("%d of %d", m.helped or 0, #VISITORS) }, { "It is", Kit.clock_words() } }
    end,
    steps = {
        Run.reach("stand", "Go to the free sample stand", function(m)
            return m.places.stand
        end, 7, {
            save = true,
            enter = function(m)
                Kit.loan(m, "Somebody")
                m.trip.say("", { "A banner over the stand: \"FREE! TASTE A BETTER PLACE.\"", "A man waves at you with both arms. He is the can today. The costume is in the icebox, it was too hot." }, 4)
            end,
        }),
        Run.talk("Karen", "Karen", { "This is the worst day of my life. Again.", "You! You're new. You weren't on this bench yesterday.", "What do you mean, what yesterday?" }, 4, face_karen),
        Run.talk("free", "Dale", { "Free sample? Free sample? Don't mind me. I've had six." }, 3.5, function()
            Kit.look("dale")
        end),
        {
            name = "six",
            enter = function(m)
                Kit.stays(18)
                m.trip.task("It is six o'clock", nil)
                Kit.sound("cough_1", Kit.at("dale"), 50, 1)
                m.trip.say("", { "Somebody coughs." }, 2.5)
            end,
            think = function(m)
                return not m.trip.saying()
            end,
        },
        {
            name = "run",
            enter = function(m)
                local ped = Kit.let_go("dale")
                if ped ~= nil then
                    Zombies.turn(ped)
                end
                Kit.passes(18, 23.9, 95)
                Kit.fight({ count = 16, most = 4, every = 4.5, seconds = 95, hunt = false, where = Kit.around(m.places.stand, 30) })
                m.trip.say("Karen", { "There it is. Every single day. RUN, you people!" }, 4)
                m.data.next = nil
            end,
            think = function(m, player)
                local near, away = nil, math.huge
                for i in m.data.people do
                    local d = Kit.away(Kit.at("visitor" .. i))
                    if d < away then
                        near, away = i, d
                    end
                end
                if near ~= nil and away <= 3.5 then
                    m.data.people[near] = nil
                    local ped = Kit.let_go("visitor" .. near)
                    if ped ~= nil then
                        Game.scare_up(ped, player, false)
                        Game.release(ped)
                    end
                    m.helped += 1
                    m.trip.say("You", { ({ "Go home!", "Not that way! The other way!", "Leave the towel!", "Run now, ask later!" })[near] }, 2)
                    near, m.data.next = nil, nil
                end
                if near ~= m.data.next or m.data.told ~= m.helped then
                    m.data.next, m.data.told = near, m.helped
                    m.trip.task(if near ~= nil then string.format("Run up to people, that sends them home: %d of %d", m.helped, #VISITORS) else "Hold out until midnight", if near ~= nil then Kit.at("visitor" .. near) else nil)
                end
                return Kit.fought(player)
            end,
            skip = function(m)
                m.trip.jump(Game.call("PLAYER::PLAYER_PED_ID", "->h"), if m.data.next ~= nil then Kit.at("visitor" .. m.data.next) else nil)
            end,
            leave = function(m)
                Kit.end_fight()
            end,
        },
        Run.talk("stubborn", "Karen", { "Hm. You're stubborn. I can work with stubborn.", "See you this morning." }, 3.5, function(m)
            Kit.calm()
            face_karen(m)
        end),
        over("IT IS THIS MORNING", "Your shoes are dry and your phone is full. Next: The first cough"),
    },
})

-- 2. The first cough ---------------------------------------------------------------------------------

local SUSPECTS_FOR = 120 -- seconds until six
local SUSPECTS = {
    { id = "jogger", who = JOGGER, words = "The jogger", says = "Can't talk. If I stop, I start thinking." },
    { id = "sleeper", who = SLEEPER, words = "The man under the newspaper", says = "Is it six yet? Wake me when it isn't." },
    { id = "dale", who = DALE, words = "The man in the can", says = "Free sample? No? That's fine. I've had six. They said to look like I enjoy it." },
}

Loop[2] = Run.new({
    name = "The first cough",
    number = 2,
    of = OF,
    empty = 0.1,
    hour = 6,
    opening = { "6:00 AM", "Next door a radio plays the same half of a song" },
    again = { "6:00 AM", "The same half of the same song" },
    anchor = anchor,
    wake = function(m)
        beach(m)
        m.tried = 0
        return { x = m.places.home.x, y = m.places.home.y, z = m.places.home.z, heading = Kit.way(m.places.home, m.places.coffee) }
    end,
    start = function(m)
        put_stand(m)
        Kit.thing(ICEBOX, Kit.next_to(m.places.coffee, 2.2), 0)
        Kit.person("karen", KAREN, Kit.beside(m.places.coffee, 3))
        Kit.car(CARS, Kit.at_street(m.places.coffee, 50))
        m.data.at = {}
        for i, s in SUSPECTS do
            local at = Kit.beside(m.places.stand, 14)
            m.data.at[i] = if s.id == "dale" then Kit.beside(m.places.stand, 3.5) else at
            Kit.person(s.id, s.who, m.data.at[i])
        end
    end,
    card = function(m)
        return { { "It is", Kit.clock_words() }, { "Karen's list", if Kit.fighting() then "Dale. It was Dale" else string.format("%d crossed out", m.tried or 0) }, if Kit.fighting() then { "Hold out", Kit.fight_left() } else nil }
    end,
    steps = {
        Run.reach("coffee", "Get a coffee", function(m)
            return m.places.coffee
        end, 6, {
            save = true,
            enter = function(m)
                Kit.passes(6, 8, 90)
                m.trip.say("", { "A man in a bathrobe drops his coffee. \"There it goes.\"", "A cyclist looks at your bathrobe too long and rides into a trash can." }, 5)
            end,
        }),
        Run.talk("yesterday", "You", { "Didn't all of this happen yesterday?" }, 3),
        Run.talk("eleven days", "Karen", {
            "Say that word again. Yesterday. You remember yesterday?",
            "Eleven days. I have had this coffee eleven times and it has been wrong eleven times.",
            "Somebody coughs at six. Find out who. I've got a list, and I'm not touching those people.",
            "And you bought that awful cooler yesterday. The real yesterday. It was the last one, and I wanted it.",
        }, 5, face_karen),
        Run.talk("cooler", "You", { "I didn't buy a cooler." }, 2.5),
        Run.talk("receipt", "Karen", { "I have the receipt number." }, 3),
        Run.reach("beach", "Be at the beach before six", function(m)
            return m.places.stand
        end, 12, {
            save = true,
            enter = function()
                Kit.passes(8, 17, 120)
            end,
        }),
        {
            name = "suspects",
            save = true,
            enter = function(m)
                Kit.passes(17, 17.98, SUSPECTS_FOR)
                m.data.asked, m.data.shown = {}, nil
                m.trip.say("Karen", { if m.tried >= 3 then "Fine. I'll say it. It's the man in the can. It's always the man in the can." else "Three of them never leave. Talk to them, and be next to the right one at six." }, 5)
            end,
            think = function(m)
                local left = nil
                for i, s in SUSPECTS do
                    if not m.data.asked[i] then
                        if Kit.away(m.data.at[i]) <= 3.5 and not m.trip.saying() then
                            m.data.asked[i] = true
                            Kit.look(s.id)
                            m.trip.say(s.words, { s.says }, 4)
                        elseif left == nil then
                            left = i
                        end
                    end
                end
                if left ~= m.data.shown then
                    m.data.shown = left
                    if left ~= nil then
                        m.trip.task("Talk to the three who never leave", m.data.at[left])
                    end
                end
                if left == nil and not m.data.pick then
                    m.data.pick = true
                    m.trip.task("Stand next to the one who will cough", if m.tried >= 3 then m.data.at[3] else nil)
                end
                return m.since > SUSPECTS_FOR or (left == nil and m.since > 20 and Kit.away(m.data.at[3]) < 4 and not m.trip.saying())
            end,
            skip = function(m, player)
                m.trip.jump(player, m.data.at[3])
            end,
            leave = function(m)
                m.data.pick = nil
            end,
        },
        {
            name = "six",
            enter = function(m)
                Kit.stays(18)
                Kit.sound("cough_3", m.data.at[3], 45, 1)
                m.trip.task("Six o'clock. Who was that?", nil)
                m.data.chose = nil
            end,
            think = function(m)
                if m.data.chose == nil then
                    local best, away = 0, 9.0
                    for i, at in m.data.at do
                        local d = Kit.away(at)
                        if d < away then
                            best, away = i, d
                        end
                    end
                    if next(m.data.asked or {}) == nil then
                        m.trip.fail("6:00 AM", "You talked to nobody. Karen has already started a new page for you")
                        return false
                    end
                    if best == 3 or m.since > 12 then
                        m.data.chose = best
                        if best ~= 3 then
                            m.tried += 1
                            m.trip.fail("6:00 AM", if best == 0 then "You were too far away to see it. Karen sighs" else SUSPECTS[best].words .. " is crossed out in Karen's notes")
                            return false
                        end
                    end
                    return false
                end
                return m.data.chose == 3
            end,
            skip = function(m, player)
                m.trip.jump(player, m.data.at[3])
            end,
        },
        Run.talk("badge", "", { "It was the can. The head of the costume rolls out of the icebox. It is still smiling.", "A badge: \"DALE PRUITT. Brand Friend. Trial week.\"" }, 4.5, function(m)
            Kit.sound("tumble", m.data.at[3], 40)
        end),
        {
            name = "Dale turns",
            enter = function(m)
                local ped = Kit.let_go("dale")
                if ped ~= nil then
                    Zombies.turn(ped)
                end
                Kit.fight({ count = 7, most = 4, every = 3, seconds = 70 })
                m.trip.task("Hold out. You know enough now", nil)
                m.trip.say("Karen", { "Dale! I never got his name. He never got mine either, the rude man." }, 4)
            end,
            think = function(_, player)
                return Kit.fought(player)
            end,
            leave = Kit.end_fight,
        },
        Run.talk("the van", "Karen", { "He doesn't bring those cans himself. A van does. Twelve past one, every day." }, 4.5, function(m)
            Kit.calm()
            face_karen(m)
        end),
        over("MISSION 2 DONE", "The first cough. Next: The delivery"),
    },
})

-- 3. The delivery ------------------------------------------------------------------------------------

Loop[3] = Run.new({
    name = "The delivery",
    number = 3,
    of = OF,
    empty = 0.2,
    hour = 11,
    opening = { "THE SAME MORNING", "The van comes at twelve past one" },
    again = { "6:00 AM", "The van got through. Again" },
    anchor = anchor,
    wake = function(m)
        beach(m)
        m.places.from = Kit.at_street(Kit.street(m.places.road, 780), 60)
        return { x = m.places.bench.x, y = m.places.bench.y, z = m.places.bench.z, heading = Kit.way(m.places.bench, m.places.stand) }
    end,
    start = function(m)
        put_stand(m)
        Kit.person("dale", DALE, Kit.beside(m.places.stand, 3.5))
        Kit.person("karen", KAREN, Kit.beside(m.places.stand, 5))
        Kit.car(CARS, Kit.at_street(m.places.bench, 60))
    end,
    card = function()
        return { { "It is", Kit.clock_words() } }
    end,
    steps = {
        Run.reach("Dale", "Talk to Dale", function(m)
            return m.places.stand
        end, 6, {
            save = true,
            enter = function(m)
                Kit.loan(m, "Karen")
                m.trip.messages("KAREN", { { "Karen", "I got your number from the receipt." }, { "Karen", "Talk to the can man. Then stop that van. I'd do it, but I'm sitting down." } })
            end,
        }),
        Run.talk("no use", "Dale", { "Stop handing them out? I can't. It's my trial week.", "No cans, no trial. Ask the van. You can't miss it, it drives like a grandmother." }, 4.5, function()
            Kit.look("dale")
        end),
        {
            name = "van",
            save = true,
            enter = function(m)
                Kit.passes(11.2, 13.2, 60 * cfg.quest_van_minutes)
                local van = send_van(m, "van", "The van", m.places.from, m.places.road, 8, cfg.quest_van_minutes * 0.7)
                m.trip.also({ van.sign })
                m.trip.task("Stop the van. Any way you like", van.at)
                m.trip.say("Karen", { "Stand in its way, chase it, shoot the tires. Or say please. Three times. Nobody ever does." }, 5)
            end,
            think = function(m, _, dt)
                local van = m.data.van
                van_state(van)
                if stop_van(m, van, dt) then
                    van_state(van, true)
                    return true
                elseif got_there(van) then
                    m.trip.fail("6:00 AM", "The van got through. At six somebody coughed")
                    return false
                end
                return false
            end,
            skip = function(m, player)
                local van = m.data.van
                van.to, van.rests_at = nil, Game.now + 60
                m.trip.jump(player, { x = van.at.x + 4, y = van.at.y, z = van.at.z })
            end,
        },
        {
            name = "the cans",
            enter = function(m)
                m.trip.also(nil)
                local van = m.data.van
                van.to = nil
                m.trip.task("Talk to the driver", nil)
                if van.why == "asked" then
                    m.trip.say("Driver", { "You want the cans? They're free. That's the whole idea.", "Nobody ever says please, though. Take them all. I'm going to the beach." }, 4.5)
                elseif van.why == "blocked" then
                    m.trip.say("Driver", { "Fine! Fine. I'm paid by the hour, not by the can.", "You could have just said please." }, 4)
                else
                    m.trip.say("Driver", { "My tires! That's coming out of somebody's trial week.", "You could have just said please." }, 4)
                end
            end,
            think = function(m)
                return not m.trip.saying()
            end,
        },
        Run.reach("back to the beach", "Be at the beach at six", function(m)
            return m.places.stand
        end, 9, {
            save = true,
            enter = function()
                Kit.passes(14, 17.9, 170)
            end,
        }),
        Run.talk("no cans", "Dale", { "No cans? Do I still get paid?" }, 3.5, function(m)
            Kit.look("dale")
            m.trip.task("Wait for six o'clock", nil)
        end),
        Run.talk("a new minute", "Karen", { "Six-oh-one. Nobody. Six-oh-two.", "Six-oh-three. That's a new minute. I've never had this minute.", "I don't care for it." }, 4, function(m)
            Kit.passes(18.02, 18.05, 12)
            face_karen(m)
        end),
        Run.talk("sirens", "", { "Six-oh-four. Far away, sirens. They are going downtown.", "There was a second van." }, 4, function(m)
            Kit.sound("horn", Kit.street(m.places.road, 60), 120, 0.7)
        end),
        over("6:00 AM", "Two vans, and one road they both come from. Next: The factory"),
    },
})

-- 4. The factory -------------------------------------------------------------------------------------

local CODE = "4192"
local SEES, SEES_FOR = 7.5, 1.4 -- metres and seconds
local WALKS = 2.2 -- metres a second: slower than that they notice you much later
local COMPLAINTS = {
    "Four times I called them. Four.",
    "One person picked up. One, for the whole company.",
    "He put me on hold for nine minutes. With that music.",
    "So I drove there, and there are two chairs in the waiting room. Both sticky.",
}

Loop[4] = Run.new({
    name = "The factory",
    number = 4,
    of = OF,
    empty = 0.3,
    hour = 7,
    opening = { "6:59 AM", "Karen has complained to this company before" },
    again = { "6:59 AM", "The guards had a good look at you. Not that they remember" },
    anchor = function(m)
        m.places.factory = Kit.closest(Places.factories, BEACH, 0, 4000)
        return m.places.factory
    end,
    wake = function(m)
        local at = Kit.at_street(m.places.factory or Kit.street(BEACH, 300), 130)
        m.places.gate = Kit.street(at, 90)
        m.places.door = Kit.roadside(at)
        m.places.room = Kit.roadside(Kit.street(at, 75))
        m.places.posts = {}
        for i = 1, 3 do
            local on = Kit.on_the_way(m.places.door, m.places.room, i / 4)
            m.places.posts[i] = Kit.beside(on, 7)
        end
        return { x = m.places.gate.x, y = m.places.gate.y, z = m.places.gate.z, heading = Kit.way(m.places.gate, m.places.door) }
    end,
    start = function(m)
        m.data.seen = 0
        Kit.person("karen", KAREN, Kit.beside(m.places.gate, 4))
        Kit.thing(BIN, Kit.next_to(m.places.room, 2), 0)
        Kit.thing(FAN, Kit.beside(m.places.room, 2), 0)
        Kit.lamp(m.places.door, { 255, 120, 110 }, 7)
        Kit.lamp(m.places.room, { 170, 235, 255 }, 12)
        for i, at in m.places.posts do
            Kit.person("guard" .. i, GUARD, at)
        end
    end,
    card = function(m)
        return { { "It is", Kit.clock_words() }, { "Guards", if (m.data.seen or 0) > 0 then "They look at you" else "Bored" } }
    end,
    steps = {
        Run.reach("Karen", "Talk to Karen", function(m)
            return Kit.at("karen") or m.places.gate
        end, 5, { save = true }),
        {
            name = "complaints",
            enter = function(m)
                Kit.look("karen")
                m.data.line, m.data.said = 0, false
                m.trip.task("Listen to every word. Really", nil)
            end,
            think = function(m)
                if Kit.away(Kit.at("karen") or m.places.gate) > 11 then
                    m.data.line = 0
                    m.trip.quiet()
                    if not m.data.said then
                        m.data.said = true
                        m.trip.task("Karen is not done. Go back", Kit.at("karen"))
                    end
                    return false
                end
                if m.data.said then
                    m.data.said = false
                    m.trip.task("Listen to every word. Really", nil)
                    m.trip.say("Karen", { "Excuse me. I'll start again." }, 2.5)
                elseif not m.trip.saying() then
                    m.data.line += 1
                    if m.data.line > #COMPLAINTS then
                        return true
                    end
                    m.trip.say("Karen", { COMPLAINTS[m.data.line] }, 4.5)
                end
                return false
            end,
        },
        Run.talk("thank you", "Karen", { "Thank you for listening. Nobody does that. It's off-putting.", "The staff door has a code. Four numbers. I'm sure I mentioned them." }, 4),
        Run.reach("staff door", "Go to the staff door", function(m)
            return m.places.door
        end, 3.5, { save = true }),
        {
            name = "code",
            enter = function(m)
                m.data.code = nil
                m.trip.task("What was it that Karen said?", nil)
                Kit.ask("STAFF ONLY. Code:", {
                    { "1 4 9 2", "The year somebody else found a beach." },
                    { "4 1 9 2", "Calls, people, minutes, chairs." },
                    { "4 9 1 2", "Nearly the same." },
                    { "2 9 1 4", "Backwards, for people who listen backwards." },
                }, function(n)
                    m.data.code = ({ "1492", CODE, "4912", "2914" })[n]
                end, 1)
            end,
            think = function(m)
                if m.data.code == nil then
                    return false
                elseif m.data.code == CODE then
                    m.trip.fact("code", CODE)
                    m.trip.say("", { "Click. It smells of lemon and lies." }, 3)
                    return true
                end
                m.data.wrong = (m.data.wrong or 0) + 1
                if m.data.wrong >= 3 then
                    m.trip.fail("6:59 AM", "Three wrong codes. The guards walk you to the gate")
                    return false
                end
                m.data.code = nil
                m.trip.say("Karen", { "Four calls. One person. Nine minutes. Two chairs. It's not hard." }, 4)
                return "code again"
            end,
        },
        {
            name = "sneak",
            save = true,
            enter = function(m)
                m.data.seen, m.data.tells = 0, 0
                m.trip.task("Get to the control room. Stay away from the guards", m.places.room)
            end,
            think = function(m, player, dt)
                local close = math.huge
                for i = 1, 3 do
                    close = math.min(close, Kit.away(Kit.at("guard" .. i)))
                end
                local reach = if Kit.speed(player) < WALKS then SEES * 0.6 else SEES
                if close < reach then
                    if m.data.seen == 0 then
                        Notices.say("A guard looks your way. Step back, and walk instead of running")
                    end
                    m.data.seen += dt
                    if m.data.seen > SEES_FOR * (if City.level().many < 1 then 2 else 1) then
                        m.trip.fail("\"HEY! VISITORS USE THE FRONT.\"", "They put you back outside the staff door")
                        return false
                    end
                else
                    m.data.seen = 0
                end
                return Kit.away(m.places.room) <= 4
            end,
            skip = function(m, player)
                m.trip.jump(player, m.places.room)
            end,
        },
        Run.talk("control room", "", {
            "A clean, bright machine. A large tank, with a sign: \"OUTSIDE AIR\".",
            "A timetable. The second van goes downtown and gets there at 3:36.",
            "A letter: Dr. Gale Force is let go, for \"a negative attitude to air\". His address is on it.",
        }, 5, function(m)
            for i = 1, 3 do
                Kit.off("guard" .. i)
            end
            m.trip.task("Look around", nil)
        end),
        {
            name = "handle",
            save = true,
            enter = function(m)
                for i = 1, 3 do
                    Kit.off("guard" .. i)
                end
                m.data.pulled = nil
                Kit.ask("A red handle. It says STOP", {
                    { "Leave it alone", "The doctor built this. He will know how to shut it down." },
                    { "Pull it", "It does say STOP." },
                }, function(n)
                    m.data.pulled = n == 2
                end, 1)
            end,
            think = function(m)
                if m.data.pulled == true and not m.data.burst then
                    m.data.burst = true
                    Kit.sound("burst", nil, nil, 1)
                    m.trip.say("", { "The machine stops. The tank does not.", "It says STOP. It does not say what." }, 3.5)
                elseif m.data.burst and not m.trip.saying() then
                    m.data.burst = nil
                    m.trip.fail("6:59 AM", "At six the tank burst, and somebody coughed here instead")
                end
                return m.data.pulled == false
            end,
        },
        Run.talk("tomorrow", "Karen", { "Your phone. It's Karen. \"I could hear you thinking from here.\"", "Two vans, one doctor, one machine. In one day.", "I'll drive. You'd be late." }, 4.5, function(m)
            m.trip.task("Listen to Karen", nil)
        end),
        over("MISSION 4 DONE", "The factory. Next: The perfect day"),
        {
            name = "code again",
            think = function(m)
                return if m.trip.saying() then false else "code"
            end,
        },
    },
})

-- 5. The perfect day ---------------------------------------------------------------------------------

local DAY_FOR = 660.0 -- seconds from seven in the morning until a minute to six, at least
local SECOND_VAN, AFTER_THE_VANS = 1.5, 150.0 -- minutes that the second one comes later, and seconds left after it
local MACHINE_FOR = 30.0

local JOBS = {
    { id = "doctor", words = "fetch Dr. Force" },
    { id = "van1", words = "stop the beach van" },
    { id = "van2", words = "stop the downtown van" },
    { id = "machine", words = "shut the machine down with the doctor" },
}

local function jobs_left(m: any): number
    local n = 0
    for _, job in JOBS do
        n += if m.data.jobs[job.id] then 0 else 1
    end
    return n
end

local function place_of(m: any, id: string): any
    if id == "doctor" then
        return m.places.doctor
    elseif id == "machine" then
        return m.places.machine
    end
    return m.data[id].at
end

-- The closest one that can be done now.
local function next_job(m: any): any
    local best, away = nil, math.huge
    for _, job in JOBS do
        if not m.data.jobs[job.id] and (job.id ~= "machine" or m.data.jobs.doctor) then
            local d = Kit.away(place_of(m, job.id))
            if d < away then
                best, away = job, d
            end
        end
    end
    return best
end

Loop[5] = Run.new({
    name = "The perfect day",
    number = 5,
    of = OF,
    empty = 0.3,
    hour = 7,
    opening = { "7:00 AM", "Somebody honks. She has been waiting" },
    again = { "7:00 AM", "Somebody honks. She has been waiting, again" },
    anchor = anchor,
    wake = function(m)
        beach(m)
        local lab = Kit.closest(Places.labs, m.places.road, 0, 1500)
        m.places.doctor = Kit.beside(if lab ~= nil then Kit.at_street(lab, 120) else Kit.street(m.places.road, 500), 6)
        m.places.doctor.who = "Dr. Force"
        m.places.crossing = Kit.street(m.places.road, 820)
        m.places.machine = Kit.beside(Kit.street(m.places.crossing, 200), 8)
        m.places.machine.who = "infested"
        m.places.downtown = Kit.street(m.places.crossing, 900)
        m.places.first_van = Kit.street(m.places.crossing, 70)
        m.places.second_van = Kit.street(m.places.crossing, 140)
        return { x = m.places.home.x, y = m.places.home.y, z = m.places.home.z, heading = Kit.way(m.places.home, m.places.road) }
    end,
    start = function(m)
        m.data.jobs, m.data.down = {}, 0
        put_stand(m)
        m.places.car = Kit.at_street(m.places.home, 40)
        Kit.car(CARS, m.places.car)
        Kit.person("dale", DALE, Kit.beside(m.places.stand, 3.5))
        Kit.person("doctor", Scientist, m.places.doctor)
        Kit.thing(BIN, Kit.next_to(m.places.machine, 2), 0)
        Kit.thing(FAN, Kit.beside(m.places.machine, 3), 0)
        Companion.open({ name = KAREN.name, looks = karens_looks, stand_ins = KAREN.stand_ins, says = KAREN.says, bites = 9, rest = 6, down_for = 90, talks = true }, m.places.car.x + 3, m.places.car.y, m.places.car.z)
        Companion.follow()
    end,
    card = function(m)
        return { { "It is", Kit.clock_words() }, { "Still to do", if m.data.jobs ~= nil then jobs_left(m) else 4 } }
    end,
    steps = {
        Run.talk("get in", "Karen", { "Get in. I've heard enough, and I said most of it.", "Doctor, two vans, one machine, and the beach before six. Any order you like, but it'll be the wrong one." }, 4.5, function(m)
            Kit.loan(m, "Karen")
            m.trip.task("Listen to Karen", nil)
        end),
        {
            name = "day",
            enter = function(m)
                m.data.day_for = math.max(DAY_FOR, (cfg.quest_van_minutes + SECOND_VAN) * 60 + AFTER_THE_VANS)
                Kit.passes(7, 17.95, m.data.day_for)
                local first = send_van(m, "van1", "Beach van", m.places.first_van, m.places.road, 6, cfg.quest_van_minutes)
                local second = send_van(m, "van2", "Downtown van", m.places.second_van, m.places.downtown, 6, cfg.quest_van_minutes + SECOND_VAN)
                m.trip.also({ first.sign, second.sign })
                m.data.job = nil
            end,
            think = function(m, player, dt)
                local jobs = m.data.jobs
                if m.since > m.data.day_for then
                    m.trip.fail("7:00 AM", "Close. Get in")
                    return false
                end
                for _, id in { "van1", "van2" } do
                    local van = m.data[id]
                    van_state(van, jobs[id])
                    if not jobs[id] then
                        if stop_van(m, van, dt, true) then
                            jobs[id] = true
                            van.to = nil
                            m.trip.say("Driver", { if id == "van1" then "You said please. I'm so tired. Take them." elseif jobs.van1 then "The beach one gave up? Then I'm giving up too. Solidarity." else "Please? Nobody says please downtown. Take them, before I wake up." }, 4)
                        elseif got_there(van) then
                            m.trip.fail("7:00 AM", string.format("The %s got through. Close. Get in", string.lower(van.sign.name)))
                            return false
                        end
                    end
                end
                if not jobs.doctor and Kit.away(m.places.doctor) <= 6 and not m.trip.saying() then
                    jobs.doctor = true
                    Kit.look("doctor")
                    m.trip.say("Dr. Force", { "Karen agrees with me? The Karen? Get my coat.", "I wrote them a letter about this. They sent me a coupon." }, 4)
                    m.data.fetch = true
                elseif m.data.fetch and not m.trip.saying() then
                    m.data.fetch = false
                    Kit.off("doctor")
                    Notices.say("The doctor comes with you")
                end
                if jobs.doctor and not jobs.machine then
                    if Kit.away(m.places.machine) <= 12 then
                        if m.data.shut == nil then
                            m.data.shut = 0
                            Kit.person("doctor", Scientist, Kit.beside(m.places.machine, 5))
                            m.trip.say("Dr. Force", { "Four, one, nine, two. They never changed it. Of course they didn't.", "Sixty seconds. Or half of that, if nobody helps me." }, 4)
                            for i = 1, 3 do
                                Kit.person("guard" .. i, GUARD, Kit.beside(m.places.machine, 14))
                            end
                        end
                        m.data.shut += dt
                        if m.data.shut > 10 and not m.data.manager then
                            m.data.manager = true
                            for i = 1, 3 do
                                Kit.walks("guard" .. i, true)
                            end
                            m.trip.say("Karen", { "You three. Stop. Who is your manager? No. HIS manager." }, 5)
                        elseif m.data.shut > 18 and not m.data.stopped then
                            m.data.stopped = true
                            for i = 1, 3 do
                                Kit.walks("guard" .. i, false)
                            end
                        end
                        if m.data.shut >= MACHINE_FOR then
                            jobs.machine = true
                            Kit.sound("gust", m.places.machine, 60)
                            m.trip.say("Dr. Force", { "Off. Really off. Listen to that. That's air, being left alone." }, 4)
                        end
                    end
                end
                if jobs_left(m) == 0 then
                    return not m.trip.saying()
                end
                local job = next_job(m)
                local words = if job == nil then "" elseif job.id == "machine" and (m.data.shut or 0) > 0 then string.format("Stay with the doctor: %d%%", math.floor(m.data.shut / MACHINE_FOR * 20) * 5) else string.format(if jobs_left(m) > 1 then "%d left, in any order. The closest: %s" else "%d left: %s", jobs_left(m), job.words)
                if job ~= nil and words ~= m.data.job then
                    m.data.job = words
                    m.trip.task(words, place_of(m, job.id))
                end
                return false
            end,
            skip = function(m, player)
                local job = next_job(m)
                if job ~= nil and m.data.jumped == job.id then -- the second time it counts as done
                    m.data.jobs[job.id] = true
                    if m.data[job.id] ~= nil then
                        m.data[job.id].to = nil
                    end
                    job = next_job(m)
                end
                if job ~= nil then
                    m.data.jumped = job.id
                    local at = place_of(m, job.id)
                    if m.data[job.id] ~= nil then
                        m.data[job.id].to, m.data[job.id].rests_at = nil, Game.now + 60
                    end
                    m.trip.jump(player, { x = at.x + 4, y = at.y, z = at.z })
                end
                return "more"
            end,
        },
        Run.reach("the beach", "Be at the beach at 5:59", function(m)
            return m.places.stand
        end, 9, {
            save = true,
            enter = function(m)
                m.trip.also(nil)
                Kit.stays(17.5)
                m.trip.say("Karen", { "I've never been early for this. Drive." }, 3)
            end,
        }),
        Run.talk("5:59", "Dale", { "You look like you're waiting for something." }, 3.5, function(m)
            Kit.stays(17.98)
            Kit.look("dale")
            m.trip.task("It is 5:59", nil)
        end),
        Run.talk("not anymore", "You", { "Not anymore." }, 3),
        Run.talk("six", "", { "Six o'clock. A gull. A car radio. Somebody laughs.", "Nobody coughs." }, 4, function()
            Kit.stays(18)
        end),
        {
            name = "over",
            enter = function(m)
                local perfect = not m.again
                if perfect then
                    m.trip.fact("perfect", "1")
                    m.trip.did("won_loop_perfect")
                end
                m.trip.did("won_loop")
                m.trip.say("Karen", { if perfect then "No notes." else "It took you long enough. It was fine. Don't tell anyone I said fine." }, 4)
                m.data.last = true
            end,
            think = function(m)
                if m.data.last and not m.trip.saying() then
                    m.data.last = false
                    m.trip.done("TOMORROW", "The radio next door plays the other half of the song")
                end
                return false
            end,
        },
    },
})

Host.log("quest: the loop is ready")

return Loop
end

parts["quests/other_side"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The Other Side: this time you are the infected one. Your air is what you live on and what you think with. All five missions are
-- in here. infected.luau has your body.

local OwnPrompt = require("@/core/joined_rare")("core/own_prompt")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Infected = require("@/core/joined_quests")("quests/infected")
local Voice = require("@/core/joined_extras")("quests/voice")
local Kinds = require("@/core/joined_base")("core/kinds")
local Kit = require("@/core/joined_quests")("quests/kit")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local PatientZero = require("@/core/joined_base")("patient_zero") :: any
local Places = require("@/core/joined_modes")("escort/places")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Run = require("@/core/joined_quests")("quests/run")
local Scientist = require("@/core/joined_base")("scientist")
local Zombies = require("@/core/zombies")

local OF = 5
local CAN, MACHINE, FAN = "prop_am_energy_blackdragon_can_01a", "prop_am_icebox_01a", "prop_am_fan_stand_01a"
local BREEZY = { name = "Captain Breezy", sign = "Captain Breezy", stand_ins = { "s_m_x_aa_constructionworker_00", "s_m_x_aa_dockworker_00" } }
local SELLER = { name = "Shop", stand_ins = { "a_m_x_aa_golfer_sport_mixed_mid_00", "a_m_x_aa_tourist_casual_xxl_low_00" } }
local GUARD = { name = "Guard", stand_ins = { "s_m_x_aa_emt_00", "s_m_x_aa_dockworker_00" } }
local VANS = { "speedo", "rumpo", "burrito", "boxville" }

-- The one of the two that you are not.
local function other(m: any): string
    return if m.trip.name == "Jason" then "Lucia" else "Jason"
end

local function thoughts(m: any): { { string } }
    if m.trip.name == "Jason" then
        return {
            { "Lucia is going to be so annoying about this.", "Lucia. Kitchen. Burnt toast.", "Toast.", "Hungry." },
            { "She still has my jacket. She says borrowed.", "Jacket. Hers now.", "Jacket.", "Cold." },
            { "It was my turn to drive. It is always my turn to drive.", "Drive. My turn.", "Drive.", "Run." },
            { "I left the stove on. No, that was last year.", "Stove. Hot. On.", "Hot.", "Hot." },
            { "She laughs at her own jokes before she tells them.", "She laughs. Then the joke.", "Laugh.", "Loud." },
            { "I had a plan for today. It was a list. It had milk on it.", "List. Milk.", "Milk.", "Thirsty." },
            { "Everybody here smells like lunch. That is new.", "Smells like lunch.", "Lunch.", "Lunch." },
        }
    end
    return {
        { "Jason is going to be so annoying about this.", "Jason. Kitchen. Bad singing.", "Singing.", "Hungry." },
        { "I never gave him that jacket back. It is a good jacket.", "Jacket. Mine now.", "Jacket.", "Cold." },
        { "He burned the toast again. He said it was a style.", "Toast. A style.", "Toast.", "Hungry." },
        { "I left the stove on. No, that was last year.", "Stove. Hot. On.", "Hot.", "Hot." },
        { "He sings in the car. Only the wrong words.", "Car. Wrong words.", "Words.", "Loud." },
        { "I had a plan for today. It was a list. It had milk on it.", "List. Milk.", "Milk.", "Thirsty." },
        { "Everybody here smells like lunch. That is new.", "Smells like lunch.", "Lunch.", "Lunch." },
    }
end

local function begin(m: any, air: number)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) then
        Infected.start(player, air)
        Infected.bites = if m.again and m.kept ~= nil then m.kept else 0
    end
    m.data.thoughts = thoughts(m)
end

local function card(m: any): { any }
    return { { "Air left", string.format("%d s", math.ceil(Infected.left())) }, { "Bitten", Infected.bites } }
end

-- What all five have in common.
local function mission(spec: any): any
    spec.of = OF
    spec.card = spec.card or card
    local start, think = spec.start, spec.think
    spec.start = function(m)
        if spec.air ~= nil then
            begin(m, spec.air)
        end
        start(m)
    end
    spec.think = function(m, player, dt)
        if Infected.think(m, player, dt, m.data.thoughts) then
            return true
        end
        return if think ~= nil then think(m, player, dt) else false
    end
    spec.stop = Infected.stop
    spec.draw = function(_, draw)
        Infected.draw(draw)
    end
    return Run.new(spec)
end

local function thought(name: string, lines: any, each: number?, before: ((any) -> ())?): any
    return {
        name = name,
        enter = function(m)
            if before ~= nil then
                before(m)
            end
            local list = {}
            for i, line in if type(lines) == "function" then lines(m) else lines do
                list[i] = "(" .. line .. ")"
            end
            m.trip.say("", list, each or 3.5)
        end,
        think = function(m)
            Infected.breathe(0.2) -- nobody suffocates while reading
            return not m.trip.saying()
        end,
    }
end

local function over(title: string, help: string): any
    return {
        name = "over",
        enter = function(m)
            m.trip.done(title, help)
        end,
        think = function()
            return false
        end,
    }
end

local Side = {}

-- 1. Last gasp ---------------------------------------------------------------------------------------

Side[1] = mission({
    name = "Last gasp",
    number = 1,
    air = 75,
    empty = 0.0,
    hour = 15,
    opening = { "A BREEZY AFTERNOON", "It tasted like purple. You cough" },
    again = { "ONE MORE BREATH", "There was still a drop in the can" },
    wake = function(m, from)
        local at = Kit.at_street(from, 100)
        m.places.machine = Kit.beside(Kit.street(at, 60), 6)
        m.places.garage = Kit.beside(Kit.street(m.places.machine, 210), 8)
        return { x = at.x, y = at.y, z = at.z, heading = Kit.way(at, m.places.machine) }
    end,
    start = function(m)
        Kit.thing(MACHINE, m.places.machine, 0)
        Infected.patch(m.places.garage, 9)
        for i = 1, 2 do
            Kit.pick_up(Kit.beside(m.places.machine, 1 + i), CAN, function()
                m.data.cans = (m.data.cans or 0) + 1
                Infected.breathe(35)
                Kit.sound("glug", nil, nil, 1)
            end)
        end
    end,
    steps = {
        thought("cough", { "OK. Don't panic. You've looked worse.", "My hands are the wrong color. Is that my hands?", "Why does the wind have teeth?" }, 3, function(m)
            m.trip.task("Something is wrong with you", nil)
            Kit.sound("cough_4", nil, nil, 1)
        end),
        {
            name = "machine",
            save = true,
            enter = function(m)
                m.trip.task("Two cans in the machine across the street", m.places.machine)
            end,
            think = function(m)
                return (m.data.cans or 0) > 0 or (Kit.away(m.places.machine) <= 2.5 and m.since > 6)
            end,
            skip = function(m, player)
                m.trip.jump(player, m.places.machine)
            end,
        },
        {
            name = "first bite",
            enter = function(m)
                m.data.had = Infected.bites
                m.trip.task("You are so hungry. Bite somebody: {bite}", nil)
                m.trip.say("", { "(It says \"a better place\" on the can. It does not say for whom.)" }, 3.5)
            end,
            think = function(m)
                if Infected.bites > m.data.had then
                    Infected.breathe(30)
                    return true
                end
                return m.since > 75
            end,
        },
        thought("sorry", function()
            return { if Infected.bites > 0 then "Sorry. Sorry! ...Is there more?" else "Nobody. Fine. I am not hungry. I am very hungry." }
        end, 3),
        {
            name = "garage",
            save = true,
            enter = function(m)
                Kit.sound("horn", Kit.street(m.places.machine, 60), 120, 0.9)
                m.trip.task("People are shouting. Get into the dark, where the air is bad", m.places.garage)
                m.trip.say("", { if Infected.bites > 0 then "\"It bit him! That one there! It BIT him!\"" else "\"Look at its hands! Look at its HANDS!\"" }, 3.5)
            end,
            think = function(m)
                return Kit.away(m.places.garage) <= 7
            end,
            skip = function(m, player)
                m.trip.jump(player, m.places.garage)
            end,
        },
        thought("a doctor", { "Here it stops hurting.", "There is a doctor. Somebody told me about a doctor.", "Who told me?" }, 3.5, function(m)
            m.trip.task("Breathe in", nil)
        end),
        over("MISSION 1 DONE", "Last gasp. Next: Stay inside"),
    },
})

-- 2. Stay inside -------------------------------------------------------------------------------------

local STOPS = {
    { id = "tunnel", words = "Go to the warm grate, the air is bad there", away = 170, says = { "The city breathes out here. I used to hold my nose." } },
    { id = "laundry", words = "Go to the vent of the laundry", away = 150, says = { "Warm. Socks. Good socks." } },
    { id = "shop", words = "Go to the back of the shop", away = 170, says = nil },
    { id = "club", words = "Go to the smokers' corner of the night club", away = 170, says = { "Everybody here moves like me. Nobody looks." } },
}

local inside_steps: { any } = {}
for i, stop in STOPS do
    table.insert(inside_steps, Run.reach(stop.id, stop.words, function(m)
        return m.places[stop.id]
    end, 6, {
        save = true,
        enter = function(m)
            Kit.passes(16.5 + i * 0.7, 17.2 + i * 0.7, 90)
            if i > 1 and m.data.fallen then
                m.data.fallen = false
            end
        end,
    }))
    if stop.says ~= nil then
        table.insert(inside_steps, thought("in the " .. stop.id, stop.says, 4, function(m)
            m.trip.task("Breathe in", nil)
        end))
    else
        table.insert(inside_steps, Run.talk("two ninety-nine", "Shop", { "Two ninety-nine.", "...", "You people never have change. Take it." }, 3, function(m)
            Kit.look("seller")
            m.trip.task("The man from the shop holds out a can", nil)
            Infected.breathe(60)
        end))
    end
end
table.insert(inside_steps, {
    name = "bridge",
    save = true,
    enter = function(m)
        m.trip.task("Two hundred metres of sea breeze. Run", m.places.far_side)
        m.trip.say("", { "(Nobody ever told me the sea was this loud.)" }, 4)
        m.data.gusts = 0
    end,
    think = function(m, _, dt)
        Infected.breathe(-dt * 0.8) -- it is the sea
        if m.since > m.data.gusts + 7 and not Infected.in_patch() then
            m.data.gusts = m.since
            Kit.sound("gust", nil, nil, 0.6)
        end
        return Kit.away(m.places.far_side) <= 7
    end,
    skip = function(m, player)
        m.trip.jump(player, m.places.far_side)
    end,
})
table.insert(inside_steps, thought("poster", function(m)
    return { "A poster. \"SEE SOMETHING? SMELL SOMETHING? CALL THE CLEAN-UP CREW.\"", "Somebody drew my face under it.", string.format("It's not even a good drawing. %s draws better. %s can't draw.", other(m), other(m)) }
end, 4, function(m)
    m.trip.task("Read the poster", nil)
end))
table.insert(inside_steps, over("MISSION 2 DONE", "Stay inside. Next: Friends for dinner"))

Side[2] = mission({
    name = "Stay inside",
    number = 2,
    air = 55,
    empty = 0.2,
    hour = 17,
    opening = { "LATE AFTERNOON", "From one patch of bad air to the next" },
    again = { "BACK INSIDE", "The last place that did not hurt" },
    wake = function(m, from)
        local at = Kit.at_street(from, 100)
        local last = at
        for _, stop in STOPS do
            last = Kit.street(last, stop.away)
            m.places[stop.id] = Kit.beside(last, 7)
        end
        m.places.far_side = Kit.beside(Kit.street(last, 230), 6)
        m.places.exhaust = Kit.roadside(Kit.on_the_way(last, m.places.far_side, 0.5)) -- not in the lane
        return { x = at.x, y = at.y, z = at.z, heading = Kit.way(at, m.places.tunnel) }
    end,
    start = function(m)
        for _, stop in STOPS do
            Infected.patch(m.places[stop.id], 8)
        end
        Infected.patch(m.places.exhaust, 5) -- a bus that nobody switched off
        Infected.patch(m.places.far_side, 8)
        Kit.person("seller", SELLER, Kit.beside(m.places.shop, 3))
    end,
    steps = inside_steps,
})

-- 3. Friends for dinner ------------------------------------------------------------------------------

local HORDE = 10
local GUESTS = 5 -- so many wait at the office at any time
local LOOKS = { "a_f_x_aa_tourist_casual_xxl_low_00", "a_m_x_aa_sportsfan_casual_mixed_mid_00", "a_f_x_aa_golfer_sport_mixed_mid_00", "a_m_x_aa_tourist_casual_xxl_low_00", "a_f_x_aa_sportsfan_casual_mixed_mid_00", "a_m_x_aa_golfer_sport_mixed_mid_00" }
local invited = 0

-- Somebody who stands about at the office, for you to win over.
local function invite(m: any, i: number)
    invited += 1
    local id = "guest" .. invited
    local looks = {} -- another one first each time, and the rest in case the game lacks it
    for j = 0, #LOOKS - 1 do
        table.insert(looks, LOOKS[(invited + j) % #LOOKS + 1])
    end
    m.data.guests[i] = { id = id }
    Kit.person(id, { name = "Guest", stand_ins = looks, plain = true }, Kit.beside(m.places.office, 13))
end

Side[3] = mission({
    name = "Friends for dinner",
    number = 3,
    air = 80,
    empty = 0.0,
    hour = 18.5,
    opening = { "A WARM EVENING", "The doctor's old office is around here somewhere" },
    again = { "ONE MORE TIME", "The evening is young. You are not" },
    wake = function(m, from)
        m.kept = 0
        local at = Kit.at_street(from, 100)
        m.places.office = Kit.beside(Kit.street(at, 190), 8)
        return { x = at.x, y = at.y, z = at.z, heading = Kit.way(at, m.places.office) }
    end,
    start = function(m)
        Infected.patch(m.places.office, 10)
        m.data.guests = {}
        for i = 1, GUESTS do
            invite(m, i)
        end
    end,
    think = function(m)
        m.kept = math.floor(Infected.bites / 2)
        for i, guest in m.data.guests do
            local ped = Kit.ped(guest.id)
            if ped ~= nil then
                guest.came = true
                if Game.dead(ped) or Zombies.is_zombie(ped) then
                    Kit.let_go(guest.id) -- one of yours now
                    guest.next = Game.now + 3
                end
            elseif guest.next ~= nil and Game.now >= guest.next then
                invite(m, i)
            end
        end
        return false
    end,
    card = function(m)
        return { { "Air left", string.format("%d s", math.ceil(Infected.left())) }, { "Your horde", #Zombies.list }, { "Still to win over", math.max(0, Kit.many(HORDE) - Infected.bites) } }
    end,
    steps = {
        {
            name = "horde",
            save = true,
            enter = function(m)
                m.data.told, m.data.shown = 0, -1
                m.trip.say("", { "(Hello. Do you know a doctor? ...Oh. Sorry. You taste like you don't.)" }, 4)
            end,
            think = function(m, player, dt)
                local n, most = Infected.bites, Kit.many(HORDE)
                Infected.breathe(dt * math.min(0.6, #Zombies.list * 0.08)) -- the more of you, the better the bad air
                if n ~= m.data.shown then
                    m.data.shown = n
                    m.trip.task(string.format("Bite the people at the office with {bite}: %d of %d", math.min(n, most), most), m.places.office)
                end
                local at = if n >= most * 0.75 then 3 elseif n >= most * 0.4 then 2 elseif n >= 1 then 1 else 0
                if at > m.data.told and not m.trip.saying() then
                    m.data.told = at
                    if at == 1 then
                        m.trip.say("", { "(Look at us. A team.)" }, 3)
                    elseif at == 2 then
                        local otis = Kinds.called("Overtime Otis")
                        local near = Kit.beside(Kit.you() or m.places.office, 14)
                        Zombies.spawn(near.x, near.y, near.z, function(z)
                            if z ~= nil and otis ~= nil and m.trip ~= nil then
                                Zombies.evolve(z, otis)
                            end
                        end)
                        m.trip.say("Overtime Otis", { "Is this the night shift? I'm still on the clock." }, 4)
                    else
                        m.trip.say("", { "(More.)", "(" .. other(m) .. ".)", "(" .. other(m) .. " would have said something funny by now.)" }, 3)
                    end
                end
                -- Without people about, some come to look at the office.
                if m.since > 30 and n == 0 and not m.data.helped then
                    m.data.helped = true
                    Notices.say("The office lights draw people. Look there")
                end
                return n >= most
            end,
            skip = function(m, player)
                if Kit.away(m.places.office) > 15 then
                    m.trip.jump(player, m.places.office)
                else
                    Infected.bites = Kit.many(HORDE)
                end
            end,
        },
        thought("still", { "They all stop. They all look the same way.", "Light. Two lights. And a very large fan." }, 4, function(m)
            m.trip.task("Something is coming", nil)
            Kit.sound("vacuum", nil, nil, 1)
        end),
        over("MISSION 3 DONE", "Friends for dinner. Next: Fresh air fanatics"),
    },
})

-- 4. Fresh air fanatics ------------------------------------------------------------------------------

local WIND_REACH, WIND_TAKES = 20.0, 5.0 -- metres, and seconds of air a second
local HIDES, HIDDEN_FOR = 3, 9.0
local SAYS = {
    "Good evening, residents! You may notice a light breeze!",
    "Please do not hug the infected, even if you used to date them!",
    "Fresh air is free, and tonight it is also mandatory!",
}

local function hide(i: number): any
    return {
        name = "hide " .. i,
        save = true,
        enter = function(m)
            m.data.hidden = 0
            m.trip.task(string.format("Hide where the air is bad: %d of %d", i, HIDES), m.places.hides[i])
            m.trip.say("Captain Breezy", { SAYS[i] }, 4)
        end,
        think = function(m, _, dt)
            if Kit.away(m.places.hides[i]) <= 7 then
                if m.data.hidden == 0 then
                    m.trip.task("Stay in the dark until the fan is gone", nil)
                end
                m.data.hidden += dt
            elseif m.data.hidden > 0 then
                m.data.hidden = 0
                m.trip.task(string.format("Hide where the air is bad: %d of %d", i, HIDES), m.places.hides[i])
            end
            return m.data.hidden >= HIDDEN_FOR or (m.data.wrecked == true and not m.trip.saying())
        end,
        skip = function(m, player)
            m.trip.jump(player, m.places.hides[i])
        end,
    }
end

Side[4] = mission({
    name = "Fresh air fanatics",
    number = 4,
    air = 70,
    empty = 0.8,
    hour = 23,
    opening = { "THE SAME NIGHT", "He has a van, a fan and a megaphone" },
    again = { "ROUND THE LAST CORNER", "You can still hear the fan" },
    wake = function(m, from)
        local at = Kit.at_street(from, 100)
        local last = at
        m.places.hides = {}
        for i = 1, HIDES do
            local best = Kit.street(last, 170)
            for _ = 1, 3 do -- not back to where you have been
                local close = false
                for _, hide_at in m.places.hides do
                    close = close or Kit.between(best, hide_at) < 100
                end
                if not close then
                    break
                end
                best = Kit.street(last, 170)
            end
            last = best
            m.places.hides[i] = Kit.beside(last, 8)
        end
        m.places.van = Kit.at_street(Kit.street(at, 110), 50)
        return { x = at.x, y = at.y, z = at.z, heading = Kit.way(at, m.places.hides[1]) }
    end,
    start = function(m)
        Kit.stays(23)
        for _, at in m.places.hides do
            Infected.patch(at, 8)
        end
        local from = if m.again then Kit.at_street(Kit.street(Kit.you() or m.places.van, 90), 50) else m.places.van
        m.data.van = Kit.driver(VANS, from, BREEZY, 11)
        m.data.van.wind = 0
        m.data.van.hops, m.data.van.marked = true, true
    end,
    think = function(m, player, dt)
        local van = m.data.van
        local vehicle = van.car.vehicle
        if m.data.wrecked then
            return false
        end
        -- He comes for you, from the first moment on, and while you are hidden he drives by and on.
        local you = Kit.you()
        van.to = if (m.data.hidden or 0) > 2 then Kit.on_the_way(van.at, m.places.van, 0.9) else you
        if vehicle == nil or not Game.exists(vehicle) then
            return false
        end
        if Kit.away(van.at) <= WIND_REACH and not Infected.in_patch() then
            Infected.breathe(-dt * WIND_TAKES * Kit.level().bite)
            van.wind -= dt
            if van.wind <= 0 and you ~= nil then
                van.wind = 2.5
                Kit.sound("gust", van.at, 60, 1)
                for i = -2, 2 do
                    local dx, dy = you.x - van.at.x, you.y - van.at.y
                    local far = math.max(1, math.sqrt(dx * dx + dy * dy))
                    Puffs.add({ x = van.at.x, y = van.at.y, z = van.at.z + 1, vx = (dx - dy * i * 0.2) / far * 16, vy = (dy + dx * i * 0.2) / far * 16, vz = 0.2, life = 1.1, size = 1.4, thick = 0.7, color = Look.FRESH })
                end
            end
        end
        if Game.call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", vehicle, false, false) == false then
            m.data.wrecked = true
            van.to = nil
            m.trip.say("Captain Breezy", { "That's a rental!" }, 4)
            Voice.say("taunt", 1.0)
        end
        return false
    end,
    steps = {
        hide(1),
        hide(2),
        hide(3),
        thought("weather", { "I used to like weather." }, 3.5),
        thought("map", { "He lost something. A map. A white house, with a cross. A doctor.", "Otis can't come. He points at his watch. He is still on the clock." }, 4.5, function(m)
            m.trip.task("Look at the map", nil)
        end),
        over("MISSION 4 DONE", "Fresh air fanatics. Next: One dose"),
    },
})

-- 5. One dose ----------------------------------------------------------------------------------------

local PLUGS, WIND_AT = 3, 9.0
local PLUG_WITHIN = 4.0 -- metres
local SEES, SEES_FOR, SPRAY = 7.0, 1.6, 14.0 -- metres, seconds, and seconds of air
local COMPANY_FOR = 50.0
local DOCTOR_WITHIN, DOCTOR_SEEN = 9.0, 0.8 -- metres, and seconds that you have to see him
local DOCTOR_AGAIN, DOCTOR_LATE = 7.0, 30.0 -- seconds until he tries another place, and until it goes on without him
local zero = Kinds.make(PatientZero)
local FOLLOW_EVERY, FOLLOWS_FROM = 3.0, 7.0

Side[5] = mission({
    name = "One dose",
    number = 5,
    air = 90,
    empty = 0.9,
    hour = 4.5,
    opening = { "JUST BEFORE SUNRISE", "A white house, with a fan in every window" },
    again = { "BEHIND THE COLD STORE", "It is dark here, and the air is bad" },
    anchor = function(m, from)
        m.places.lab = Kit.closest(Places.labs, from, 0, 9000)
        return m.places.lab
    end,
    wake = function(m, from)
        local at = Kit.at_street(m.places.lab or Kit.street(from, 200), 100)
        m.places.door = Kit.beside(at, 6)
        m.places.cold = Kit.beside(Kit.street(at, 70), 7)
        m.places.plugs = {}
        for i = 1, PLUGS do
            local turn = i / PLUGS * math.pi * 2
            m.places.plugs[i] = Kit.beside({ x = m.places.door.x + math.cos(turn) * 19, y = m.places.door.y + math.sin(turn) * 19, z = m.places.door.z }, 4, m.places.door)
        end
        return { x = m.places.cold.x, y = m.places.cold.y, z = m.places.cold.z, heading = Kit.way(m.places.cold, m.places.door) }
    end,
    start = function(m)
        m.data.fans, m.data.seen, m.data.next_wind = {}, 0, 0
        Infected.patch(m.places.cold, 9)
        for i, at in m.places.plugs do
            m.data.fans[i] = { at = at, on = true, thing = Kit.thing(FAN, at, 0) }
        end
        Kit.lamp(m.places.door, { 235, 245, 255 }, 14)
        for i = 1, 2 do
            local a, b = m.places.plugs[i], m.places.plugs[i + 1]
            Kit.person("guard" .. i, GUARD, Kit.beside({ x = (a.x + b.x) / 2, y = (a.y + b.y) / 2, z = (a.z + b.z) / 2 }, 2, m.places.door)) -- between two fans, not in the street
        end
    end,
    think = function(m, _, dt)
        if m.data.calm then
            return false
        end
        for _, fan in m.data.fans do
            if fan.on and Kit.away(fan.at) <= WIND_AT then
                Infected.breathe(-dt * 2.0)
                if m.data.next_wind <= Game.now then
                    m.data.next_wind = Game.now + 2.5
                    Kit.sound("vacuum", fan.at, 40, 0.8)
                end
            end
        end
        local close = math.huge
        for i = 1, 2 do
            close = math.min(close, Kit.away(Kit.at("guard" .. i)))
        end
        if close < SEES then
            m.data.seen += dt
            if m.data.seen > SEES_FOR then
                m.data.seen = -4
                Infected.breathe(-SPRAY)
                Kit.sound("gust", nil, nil, 1)
                Notices.say("A guard sprays fresh air at you")
            end
        else
            m.data.seen = 0
        end
        return false
    end,
    steps = {
        {
            name = "plugs",
            save = true,
            enter = function(m)
                m.data.pulled, m.data.shown = 0, 0
                m.trip.say("", { "(Three fans. Three plugs. I used to be good with plugs.)" }, 4)
            end,
            think = function(m)
                local near, away = nil, math.huge
                for _, fan in m.data.fans do
                    local d = Kit.away(fan.at)
                    if fan.on and d < away then
                        near, away = fan, d
                    end
                end
                if near == nil then
                    return true
                end
                m.data.near = near
                local there = away <= PLUG_WITHIN
                m.trip.task(if there then Kit.key("Pull the plug") else string.format("Walk right up to fan %d of %d and pull its plug", m.data.pulled + 1, PLUGS), near.at)
                if there then
                    OwnPrompt.offer({ text = "Pull the plug", x = near.at.x, y = near.at.y, z = near.at.z })
                end
                if there and Kit.used() then
                    near.on = false
                    m.data.pulled += 1
                    Kit.sound("pop", near.at, 30)
                    Voice.say("effort")
                    Infected.breathe(20)
                    Infected.patch(near.at, 4)
                end
                return false
            end,
            skip = function(m, player)
                m.trip.jump(player, if m.data.near ~= nil then m.data.near.at else nil)
            end,
        },
        Run.reach("door", "Go to the door", function(m)
            return m.places.door
        end, 4, { save = true }),
        thought("note", { "It is warm here. Somebody shut all the vents.", "A yellow note on the glass: \"Don't drink it.\"", "That is my handwriting." }, 4, function(m)
            m.data.calm = true
            for i = 1, 2 do
                Kit.off("guard" .. i)
            end
            Infected.patch(m.places.door, 9)
            m.trip.task("Look around", nil)
        end),
        {
            name = "voicemail",
            enter = function(m)
                m.trip.say(other(m), {
                    "Hey. It's day nine, I think.",
                    "He says there's one dose, and that I should give up. So I'm calling to say I'm not doing that.",
                    "Also, I burned the toast.",
                    "OK. Bye. Come home.",
                }, 4.5)
                m.trip.task("A phone, with one message", nil)
            end,
            think = function(m)
                return not m.trip.saying()
            end,
        },
        {
            name = "doctor comes",
            -- He steps out right where you look, so that nobody talks or asks before you have seen him.
            enter = function(m)
                m.data.seen_for, m.data.next_place = 0, 0
                Kit.sound("click", m.places.door, 30, 0.8)
            end,
            think = function(m, _, dt)
                if Kit.sees("doctor", DOCTOR_WITHIN) then
                    m.data.seen_for += dt
                    Kit.look("doctor")
                    if m.data.seen_for < DOCTOR_SEEN then
                        return false
                    end
                    Host.log(string.format("quest: you see Dr. Gale Force, %.1f m away", Kit.away(Kit.at("doctor"))))
                    return true
                end
                if Game.now >= m.data.next_place then
                    m.data.next_place = Game.now + DOCTOR_AGAIN
                    local at = Kit.in_view(4.5) or Kit.beside(Kit.you() or m.places.door, 3)
                    Kit.person("doctor", Scientist, at)
                    m.data.doctor_lamp = m.data.doctor_lamp or Kit.lamp(at, { 235, 245, 255 }, 9)
                    m.data.doctor_lamp.at = at
                    m.trip.task("Somebody in a white coat came out. Look at him", at)
                end
                if m.since >= DOCTOR_LATE then
                    m.data.behind_glass = not Kit.is_there("doctor")
                    if m.data.behind_glass then
                        Host.problem("Dr. Gale Force never came, so he talks through the door")
                        m.trip.say("", { "(Somebody in a white coat, behind the glass. He won't open.)" }, 4)
                    end
                    return true
                end
                return false
            end,
        },
        Run.talk("doctor", "Dr. Force", {
            "Ah. You found it. Your... friend paid for this one. Paid in driving. I've never been so frightened.",
            "You can have the dose, or you can have me. I'd think about it. If you still can.",
        }, 5, function(m)
            Kit.look("doctor")
            m.trip.task("Hear what he has to say", nil)
        end),
        {
            name = "choice",
            enter = function(m)
                Kit.ask("One dose", {
                    { "Take the dose", "You remember somebody who is waiting. This ends The Other Side." },
                    { "Bite the doctor", "You are so hungry. This ends The Other Side too, but louder." },
                }, function(n)
                    m.data.picked = n
                end, 1)
            end,
            think = function(m)
                return if m.data.picked == 1 then "cure" elseif m.data.picked == 2 then "bite" else false
            end,
        },
        thought("cure", function(m)
            return { "I remember. I remember all of it.", if m.trip.name == "Jason" then "The jacket." else "The toast.", other(m) .. " was right about the air conditioning." }
        end, 4, function(m)
            m.data.ending = "cured"
            m.trip.task("Breathe", nil)
            Kit.sound("gust", nil, nil, 0.8)
        end),
        {
            name = "over",
            enter = function(m)
                m.trip.fact("ending", m.data.ending or "cured")
                m.trip.did("won_other_side")
                if m.data.ending == "bitten" then
                    m.trip.done("SUNRISE", "It was a very good two minutes. You wake up, and somebody is singing")
                else
                    m.trip.done("THE OTHER SIDE", "You wake up. The air is just air")
                end
            end,
            think = function()
                return false
            end,
        },
        {
            name = "bite", -- you see him turn, so it is clear who it is that comes along
            enter = function(m)
                m.data.ending = "bitten"
                m.data.doctor_at = Kit.at("doctor") or m.places.door
                Kit.look("doctor")
                Kit.sound("chomp", nil, nil, 1)
                m.trip.task("You bit Dr. Force", nil)
                m.trip.say("Dr. Force", { "Ow. I had it written down that you would do that.", "Oh. Oh no. Everything smells like lunch." }, 3)
                m.data.next_puff = 0
            end,
            think = function(m)
                if Game.now >= m.data.next_puff then
                    m.data.next_puff = Game.now + 0.15
                    local at, turn = Kit.at("doctor") or m.data.doctor_at, math.random() * math.pi * 2
                    Puffs.add({ x = at.x, y = at.y, z = at.z + math.random() * 0.8, vx = math.cos(turn) * 0.6, vy = math.sin(turn) * 0.6, life = 1.2, size = 0.7, thick = 0.7, color = Look.BREATH_DEEP })
                end
                return if m.trip.saying() then false else "company"
            end,
        },
        {
            name = "company",
            enter = function(m)
                Kit.passes(5, 6.6, COMPANY_FOR)
                m.trip.task("Everybody is coming with you. Until the sun is up", nil)
                m.trip.say("", { "(Dr. Force is Patient Zero now. He seems happier.)" }, 4)
                -- The same body, at the same place and as big as before: it may be in a room with a low ceiling.
                local ped = Kit.let_go("doctor")
                if ped ~= nil then
                    local z = Zombies.turn(ped, false)
                    Zombies.crown(z, 6, true)
                    local changed = Zombies.transform(z, zero)
                    Host.log("quest: Dr. Gale Force turned" .. (if changed then ", and looks like Patient Zero" else ", and keeps his own look"))
                    return
                end
                local at = m.data.doctor_at
                Zombies.spawn(at.x, at.y, at.z, function(z)
                    if z ~= nil and m.trip ~= nil then
                        Zombies.crown(z, 6, true)
                        Zombies.transform(z, zero)
                    end
                end)
            end,
            think = function(m, player, dt)
                Infected.breathe(dt * 2)
                Kit.some(player, 9, 1.2, function()
                    local you = Kit.you()
                    if you == nil then
                        return nil, 0, 0
                    end
                    return Kit.around(you, 16)()
                end)
                if Game.now >= (m.data.next_follow or 0) then -- they all come along, wherever you go
                    m.data.next_follow = Game.now + FOLLOW_EVERY
                    local x, y, z = Game.position(player)
                    for _, one in Zombies.list do
                        if x ~= nil and one ~= Zombies.you and Game.exists(one.ped) then
                            local ox, oy, oz = Game.position(one.ped)
                            if ox ~= nil and Game.distance(x, y, z, ox, oy, oz) > FOLLOWS_FROM then
                                one.still_until = Game.now + FOLLOW_EVERY + 0.5 -- it makes no plans of its own meanwhile
                                Game.call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", one.ped, player, -1, FOLLOWS_FROM - 2, 2.0)
                            end
                        end
                    end
                end
                if m.since > COMPANY_FOR * 0.6 and not m.data.sun then
                    m.data.sun = true
                    m.trip.say("", { "(Light. The good kind. Oh no.)" }, 4)
                end
                if m.since >= COMPANY_FOR then
                    return "over"
                end
                return false
            end,
        },
    },
})

return Side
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
