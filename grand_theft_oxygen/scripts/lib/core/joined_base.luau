-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The Holdout mode, and four more modes, in one file, because VISE takes 256 files at most.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["modes/cleanup"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Clean-Up Crew: you drive a van with a giant fan on its nose. Outbreaks pop up around town and grow by
-- themselves; blow each one out before it is big enough to spread.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Objects = require("@/core/joined_2")("core/objects")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Ride = require("@/core/joined_2")("core/ride")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Spots = require("@/core/joined_2")("core/spots")
local Throws = require("@/core/joined_2")("core/throws")
local Travel = require("@/core/joined_2")("core/travel")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local VANS = { "speedo", "rumpo", "burrito", "boxville", "taco", "minivan", "slamvan" }
local FANS = {
    cartoony = { "prop_am_propeller_01a", "prop_am_fan_misting_01a", "prop_am_fan_floor_01a", "prop_am_fan_03a", "prop_am_fan_stand_01a" },
    realistic = { "prop_am_aircon_tunnel_blades_01a", "prop_am_fan_misting_01a", "prop_am_fan_wall_01a", "prop_am_fan_wall_03a", "prop_am_fan_floor_01a" },
}
local FANS_LOAD = 1.5 -- seconds
local BIGGEST_FAN = 3.5 -- metres
local SMALL_FAN = 0.9 -- metres across; three of those go next to each other
local FLAT_FAN = 0.6
local INTO_THE_ROOF = 0.04
local FRONT_WHEEL = 1.2 -- metres across at most in front, so that you can see over it
local BUMPER = 0.35 -- metres from the ground to the lower edge of one in front
local WIDER = 0.15 -- metres a row in front may be wider than the van
local INTO_THE_NOSE = 0.05
local FEELS_FROM, FEELS_TO = 1.2, 0.9 -- metres outside and inside the box around the van between which its metal is looked for
local ANYTHING = -1 -- what the line that looks for it stops at
local AT_FRONT, ON_ROOF = "In front", "On the roof"
local SPINS = 2.5 -- times a second
local VAN_AWAY = 25.0 -- metres
local AT_ONCE = 3 -- outbreaks
local NEAR = 90.0 -- metres at which its zombies are there
local LEAVE = 140.0
local RING = 45.0
local AROUND = 14.0 -- metres around the middle where they turn up
local FIRST_SIZE = 4
local WIDE = 0.7 -- how far to the side the fan reaches: 0 is a half circle, 1 a line
local BLOW_EVERY = 0.25
local BLOWS_AWAY = 75.0 -- seconds of a zombie's air, every second
local PUSH = 3.0 -- metres a second
local GUST_REACH = 1.6 -- times as far as the fan
local GUST_PUSH, GUST_UP = 12.0, 5.0
local GUST_AIR = 90.0
local BLOWN_FOR = 3.0 -- seconds in which one that dies of the air counts as yours
local ZOMBIES_LAST = 2.5 -- times as long as in an ordinary outbreak, so the fan has to do it
local FOR_AN_OUTBREAK, FOR_A_ZOMBIE, FOR_WINNING = 400, 50, 1500

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = "Clean-Up Crew", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

number("crew_goal", "Outbreaks to clear", "", "", 6, 1, 30, 1, { 3, 6, 10, 20 })
number("crew_lives", "Outbreaks that may spread", "One more than this and the city is lost.", "", 2, 0, 10, 1, { 0, 1, 2, 5 })
number("crew_distance", "How far away they are", "", " m", 280, 100, 1500, 10, { 150, 280, 500, 1000 })
number("crew_grows", "One more zombie every", "While you are not there.", " s", 20, 5, 120, 5, { 10, 20, 40, 60 })
number("crew_spreads", "It spreads with", "This many zombies and it is too big to stop.", " zombies", 12, 6, 24, 1, { 8, 12, 16, 24 })
number("crew_reach", "The fan reaches", "", " m", 15, 5, 40, 1, { 10, 15, 20, 30 })
number("crew_gust", "Rest between gusts", "Hold the horn for one big gust that sends them flying.", " s", 6, 2, 60, 1, { 3, 6, 12, 30 })

Settings.choice({ tab = "Clean-Up Crew", key = "fan_place", label = "Where the fan sits", help = "", default = AT_FRONT, options = { AT_FRONT, ON_ROOF } })
number("fan_up", "Fan higher or lower", "If it floats or hides something. Moves while you watch.", " cm", 0, -100, 100, 5, { -30, -10, 0, 10, 30 })
number("fan_ahead", "Fan forward or back", "", " cm", 0, -100, 100, 5, { -30, -10, 0, 10, 30 })

number("fan_turn", "Turn the fan round", "If it blows at the van or to the side.", " degrees", 0, 0, 270, 90, { 0, 90, 180, 270 })

local cfg = Settings.values
local marks = Host.new_map_marks()

local EMPTY_FOR = 6.0 -- seconds you are there and no zombie is, until the outbreak moves
local MOVES = 3 -- times, and then there is another one somewhere else
local MOVE_TO = { 25, 40, 60 } -- metres from you

type Nest = { empty_since: number?, moves: number, x: number, y: number, z: number, size: number, grows_at: number, ring: number?, mark: number? }

local nests: { Nest } = {}
local from: { [any]: Nest } = {} -- which outbreak a zombie belongs to
local blown: { [any]: number } = {} -- when the fan last had it
local cleared, spread, swept = 0, 0, 0
local won = false
local next_nest, next_blow, next_gust = 0.0, 0.0, 0.0
local fans: { Objects.Object } = {}
local bank: any = nil -- which fan, how many and how they are turned
local fans_since: number? = nil
local roof = 1.2 -- metres from the middle of the van to where a fan stands, or to its lower edge in front
local nose = 0.0 -- and ahead to its back; 0 on the roof
local spun = 0.0
local fan_on = false
local fan_tries = 0

local rules: { [string]: any } = {
    limit_on = false,
    lose_radius = LEAVE,
    car_is_safe = true,
}
local Mode: any = { rules = rules }

local function unmark(nest: Nest)
    for _, key in { "mark", "ring" } do
        local id = (nest :: any)[key]
        if id ~= nil then
            marks:remove_blip(id);
            (nest :: any)[key] = nil
        end
    end
end

local function mark_it(nest: Nest)
    unmark(nest)
    nest.ring = marks:add_radius_blip(nest.x, nest.y, nest.z, RING)
    nest.mark = marks:add_coord_blip(nest.x, nest.y, nest.z, { color = Host.MARK_RED, scale = 1.1 })
end

-- Whether people can stand there. A ramp of a motorway has nowhere to walk.
local function can_stand(x: number, y: number, z: number): boolean
    for _ = 1, 4 do
        if Spots.around(x, y, z, AROUND) ~= nil then
            return true
        end
    end
    return false
end

local function add_nest(player: string): boolean
    local x, y, z = Game.position(player)
    if x == nil then
        return false
    end
    for try = 1, 8 do
        local nx, ny, nz = Spots.street_away(x, y, z, cfg.crew_distance)
        local crowded = false
        for _, nest in nests do
            crowded = crowded or (nx ~= nil and Game.distance(nx, ny, 0, nest.x, nest.y, 0) < LEAVE)
        end
        if nx ~= nil and not crowded and (try > 6 or can_stand(nx, ny, nz)) then
            local nest: Nest = { x = nx, y = ny, z = nz, size = FIRST_SIZE, grows_at = Game.now + cfg.crew_grows, ring = nil, mark = nil, empty_since = nil, moves = 0 }
            mark_it(nest)
            table.insert(nests, nest)
            return true
        end
    end
    return false
end

local function ask_for_fans(wanted: boolean)
    for _, list in FANS do
        for _, model in list do
            if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
                Game.call(if wanted then "STREAMING::REQUEST_MODEL" else "STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Host.model_hash(model))
            end
        end
    end
end

function Mode.goal(): string
    return string.format("Blow out %s. %s may spread",
        if cfg.crew_goal == 1 then "1 outbreak" else string.format("%d outbreaks", cfg.crew_goal),
        if cfg.crew_lives == 0 then "None" else string.format("No more than %d", cfg.crew_lives))
end

function Mode.start(player: string)
    rules.air_seconds = cfg.air_seconds * ZOMBIES_LAST
    table.clear(nests)
    table.clear(from)
    table.clear(blown)
    cleared, spread, swept, won = 0, 0, 0, false
    next_nest, next_blow, next_gust = Game.now + cfg.crew_grows, 0.0, 0.0
    table.clear(fans)
    bank, fans_since, fan_on, fan_tries = nil, nil, false, 0
    ask_for_fans(true)
    Wave.reset()
    local x, y, z = Game.position(player)
    local vx, vy, vz, heading = nil, 0.0, 0.0, 0.0
    if x ~= nil then
        vx, vy, vz, heading = Spots.parking(x + VAN_AWAY, y, z, 150)
    end
    if vx == nil or not add_nest(player) then
        Host.log(string.format("no street: at %.0f %.0f %.0f, for %s", x or 0, y, z, if vx == nil then "the van" else "an outbreak"))
        Outbreak.finish("No street around here. Try somewhere else", true)
        return
    end
    Ride.open(VANS, vx, vy, vz, heading)
    Notices.say(if Kinds.realistic() then "Get to the van on your map. It has a big fan on it" else "Get to the van on your map. Yes, those are fans on it")
end

-- The fan --------------------------------------------------------------------------------------------

type Bank = { model: string, many: number, side: number, tall: number, middle: { number }, pitch: number, yaw: number, spins: boolean, wheel: number, deep: number }

-- The lowest and the highest point of a model along its three axes, from its middle.
local function size_of(model: any): ({ number }, { number })
    local low, high = buffer.create(16), buffer.create(16)
    Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, low, high)
    local least, most = {}, {}
    for axis = 1, 3 do
        least[axis] = buffer.readf32(low, axis * 4 - 4)
        most[axis] = buffer.readf32(high, axis * 4 - 4)
    end
    return least, most
end

-- The one with the biggest wheel of those that have loaded, how many of them go next to each other, and how one is
-- turned so that the wheel faces ahead. In front there is less room: `wide` is the width of the van.
local function choose_fans(wide: number?): Bank?
    local best: Bank? = nil
    local best_wheel = 0.0
    for _, model in if Kinds.realistic() then FANS.realistic else FANS.cartoony do
        local hash = Host.model_hash(model)
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", hash) ~= true or Game.call("STREAMING::HAS_MODEL_LOADED", "u64->b", hash) ~= true then
            continue
        end
        local least, most = size_of(hash)
        local size, middle = {}, {}
        for axis = 1, 3 do
            size[axis], middle[axis] = most[axis] - least[axis], (most[axis] + least[axis]) / 2
        end
        local sorted = table.clone(size)
        table.sort(sorted)
        local wheel = sorted[2]
        Host.log(string.format("%s is %.2f by %.2f by %.2f m", model, size[1], size[2], size[3]))
        if wheel <= best_wheel or sorted[3] > (if wide ~= nil then FRONT_WHEEL else BIGGEST_FAN) then
            continue
        end
        best_wheel = wheel
        local bank: Bank = { model = model, many = if wheel < SMALL_FAN then 3 elseif wheel < SMALL_FAN * 1.5 then 2 else 1, side = size[1], tall = size[3], middle = middle, pitch = 0, yaw = 2, spins = false, wheel = wheel, deep = size[2] }
        if size[3] == sorted[1] and size[3] < sorted[2] * FLAT_FAN then -- it lies flat, so it is stood up
            bank.pitch, bank.tall, bank.deep = 1, size[2], size[3]
        elseif size[1] == sorted[1] and size[1] < sorted[2] * FLAT_FAN then -- it looks to the side
            bank.yaw, bank.side, bank.deep = 1, size[2], size[1]
        else
            bank.spins = string.find(model, "blades", 1, true) ~= nil or string.find(model, "propeller", 1, true) ~= nil
        end
        if wide ~= nil then
            bank.many = math.clamp(math.floor((wide + WIDER) / (bank.side + 0.04)), 1, bank.many)
        end
        best = bank
    end
    return best
end

local FANS_STAY = 45.0 -- seconds after the end
local fans_until: number? = nil

local function pin(fan: Objects.Object, number: number, vehicle: string)
    local b, unit = bank :: Bank, Host.attach_unit()
    local aside = (number - (b.many + 1) / 2) * (b.side + 0.04)
    local turn = if b.spins then spun else 0
    -- The front of the game's things is where their y axis comes from, so a fan is turned half round to blow ahead.
    local pitch, yaw = b.pitch * math.pi / 2, (b.yaw * math.pi / 2 + math.rad(cfg.fan_turn)) % (math.pi * 2)
    local mx, my, mz = b.middle[1], b.middle[2] * math.cos(pitch) - b.middle[3] * math.sin(pitch), b.middle[2] * math.sin(pitch) + b.middle[3] * math.cos(pitch)
    local up = roof + b.tall / 2 - mz - INTO_THE_ROOF + cfg.fan_up / 100
    local ahead = (if nose ~= 0 then nose + b.deep / 2 - INTO_THE_NOSE else 0) - (mx * math.sin(yaw) + my * math.cos(yaw)) + cfg.fan_ahead / 100
    aside -= mx * math.cos(yaw) - my * math.sin(yaw)
    Game.call("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", fan.handle, vehicle, -1, aside, ahead, up, pitch * unit, turn * unit, yaw * unit, false, false, false, false, 2)
end

local function unmount()
    for _, fan in fans do
        Objects.remove(fan)
    end
    table.clear(fans)
    bank = nil
end

local function take_fans()
    fans_until = nil
    unmount()
    ask_for_fans(false)
end

-- The box that the game gives for a van can be bigger than its metal, and then a fan floats. This looks along a line
-- toward the van and says where it meets the metal. Nothing when the line hits something else, or nothing.
local function feel(vehicle: string, from_x: number, from_y: number, from_z: number, to_x: number, to_y: number, to_z: number): (number?, number, number)
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", from_x, from_y, from_z, to_x, to_y, to_z, ANYTHING, Game.NOBODY, 7)
    if type(test) ~= "number" or test == 0 then
        return nil, 0, 0
    end
    local hit, at, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    if Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, at, normal, entity, false) ~= 2 or buffer.readi32(hit, 0) == 0 or buffer.readstring(entity, 0, 16) ~= vehicle then
        return nil, 0, 0
    end
    return buffer.readf32(at, 0), buffer.readf32(at, 4), buffer.readf32(at, 8)
end

-- Works out where a fan goes on this van.
local function measure(vehicle: string)
    local low, high = size_of(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", vehicle))
    local front = cfg.fan_place == AT_FRONT and high[2] > 0.5 and high[2] < 8
    nose = 0
    bank = choose_fans(if front then high[1] - low[1] else nil) or (if front then choose_fans(nil) else nil)
    if bank == nil then
        return
    end
    local b = bank :: Bank
    local x, y, z = Game.position(vehicle)
    local fx, fy, fz = Game.call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", vehicle)
    local felt = 0
    if type(fx) ~= "number" or type(fy) ~= "number" or type(fz) ~= "number" then
        fx, fy, fz = 0, 0, 0
    end
    if front then
        roof = math.max(low[3], -1.5) + BUMPER + INTO_THE_ROOF
        local furthest = 0.0
        for i = 0, 3 do -- a bumper sticks out further than the grille above it
            local up = roof + b.wheel * i / 3
            local ax, ay, az = x + fx * (high[2] + FEELS_FROM), y + fy * (high[2] + FEELS_FROM), z + fz * (high[2] + FEELS_FROM) + up
            local hx, hy, hz = feel(vehicle, ax, ay, az, x + fx * (high[2] - FEELS_TO), y + fy * (high[2] - FEELS_TO), z + fz * (high[2] - FEELS_TO) + up)
            if hx ~= nil then
                felt += 1
                furthest = math.max(furthest, (hx - x) * fx + (hy - y) * fy + (hz - z) * fz)
            end
        end
        nose = if furthest > 0.5 then math.min(furthest, high[2]) else high[2]
    else
        roof = if high[3] <= 0.3 or high[3] > 5 then 1.2 else high[3]
        local found, _, hz = feel(vehicle, x, y, z + roof + FEELS_FROM, x, y, z + roof - FEELS_TO)
        if found ~= nil then
            felt = 1
            roof = hz - z
        end
    end
    Host.log(string.format("the van is %.2f wide, %.2f to the front, %.2f up and %.2f down; the fan goes %.2f ahead and %.2f up, felt %d times", high[1] - low[1], high[2], high[3], low[3], nose, roof, felt))
end

-- Makes the fans above the van and fixes them to it, one after the other. Without any the van still blows.
local function mount(vehicle: string)
    if fan_tries >= 3 then
        return
    end
    if bank == nil then
        fans_since = fans_since or Game.now
        if Game.now - fans_since < FANS_LOAD then
            return -- so that the biggest is there to be picked
        end
        measure(vehicle)
        if bank == nil then
            if Game.now - fans_since > FANS_LOAD * 4 then
                fan_tries = 3
                Host.log("this game has none of the fans, so the van blows without one")
            end
            return
        end
    end
    local b = bank :: Bank
    local last = fans[#fans]
    if last ~= nil and last.handle ~= nil and not Game.exists(last.handle) then
        unmount()
        fan_tries += 1
        return
    elseif last ~= nil and last.handle == nil then
        local handle = Objects.find(last, 3)
        for _, fan in fans do
            handle = if fan.handle == handle then nil else handle
        end
        last.handle = handle
        if last.handle ~= nil then
            pin(last, #fans, vehicle)
            Host.log(string.format("fan %d of %d, %s, %s", #fans, b.many, b.model, if nose ~= 0 then "in front" else "on the roof"))
        elseif Game.now - last.since > 8 then
            unmount()
            fan_tries += 1
        end
        return
    end
    local x, y, z = Game.position(vehicle)
    if #fans < b.many and x ~= nil then
        -- Each at a height of its own, so that none is taken for another.
        table.insert(fans, Objects.create(b.model, x, y, z + 4 + #fans * 4))
    end
end

-- After a change on the settings page.
local function pin_again()
    local vehicle = Ride.vehicle or Ride.standing
    if bank == nil or vehicle == nil or not Game.exists(vehicle) then
        return
    end
    for i, fan in fans do
        if fan.handle ~= nil and Game.exists(fan.handle) then
            pin(fan, i, vehicle)
        end
    end
end
Settings.on_change("fan_up", pin_again)
Settings.on_change("fan_ahead", pin_again)
Settings.on_change("fan_turn", pin_again)
Settings.on_change("fan_place", function()
    if #fans > 0 and fans_until == nil then
        unmount() -- and the next look puts them where they go now
        fan_tries = 0
    end
end)

-- The blades go round while it blows.
local function spin(step: number, vehicle: string)
    if bank == nil or not (bank :: Bank).spins or not fan_on then
        return
    end
    spun = (spun + step * SPINS * math.pi * 2) % (math.pi * 2)
    for i, fan in fans do
        if fan.handle ~= nil and Game.exists(fan.handle) then
            pin(fan, i, vehicle)
        end
    end
end

-- The zombies in front of the van within so many metres: { zombie, dx, dy }, away from the van.
local function in_front(vehicle: string, reach: number): ({ any }, number, number, number, number, number)
    local x, y, z = Game.position(vehicle)
    local fx, fy = Game.call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", vehicle)
    local found = {}
    if x == nil or type(fx) ~= "number" then
        return found, 0, 0, 0, 0, 0
    end
    for _, zombie in Zombies.list do
        local zx, zy, zz = nil, 0.0, 0.0
        if Game.exists(zombie.ped) and not Game.dead(zombie.ped) then
            zx, zy, zz = Game.position(zombie.ped)
        end
        if zx ~= nil then
            local dx, dy = zx - x, zy - y
            local flat = math.max(0.1, math.sqrt(dx * dx + dy * dy))
            if flat <= reach and math.abs(zz - z) < 6 and (dx * fx + dy * fy) / flat > WIDE then
                table.insert(found, { zombie = zombie, dx = dx / flat, dy = dy / flat })
            end
        end
    end
    return found, x, y, z, fx, fy
end

local function blow(player: string, vehicle: string)
    local reach = cfg.crew_reach + nose -- it counts from the fan
    local mouth = if nose ~= 0 then nose + 0.4 else 2.5
    local up = if nose ~= 0 then roof + 0.5 else 1.2
    local hit, x, y, z, fx, fy = in_front(vehicle, reach)
    for _ = 1, 2 do
        local side = (math.random() - 0.5) * 0.9
        local life = 0.7
        local speed = reach / life / 1.2
        Puffs.add({ x = x + fx * mouth, y = y + fy * mouth, z = z + up, vx = (fx - fy * side) * speed, vy = (fy + fx * side) * speed, vz = -0.6, life = life, size = 0.9, thick = 0.5, color = Look.FRESH })
    end
    for _, h in hit do
        h.zombie.breathed += BLOWS_AWAY * BLOW_EVERY
        blown[h.zombie] = Game.now
        Zombies.stagger(h.zombie, true)
        Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h.zombie.ped, h.dx * PUSH, h.dy * PUSH, -0.2)
    end
    if Game.now >= next_gust and Ride.honks(player) then
        next_gust = Game.now + cfg.crew_gust
        Sounds.at("gust", vehicle)
        local thrown = in_front(vehicle, reach * GUST_REACH)
        for _, h in thrown do
            h.zombie.breathed += GUST_AIR
            blown[h.zombie] = Game.now
            Throws.throw(h.zombie.ped, h.dx * GUST_PUSH, h.dy * GUST_PUSH, GUST_UP)
        end
        for i = -3, 3 do
            Puffs.add({ x = x + fx * mouth, y = y + fy * mouth, z = z + up, vx = (fx - fy * i * 0.2) * 18, vy = (fy + fx * i * 0.2) * 18, vz = 0.3, life = 1.0, size = 1.6, thick = 0.8, color = Look.FRESH })
        end
        if #thrown > 0 then
            Events.fire("gain", string.format("Gust! %d sent flying", #thrown))
        end
    end
end

-- The outbreaks --------------------------------------------------------------------------------------

-- The closest outbreak and how far it is.
local function closest(x: number, y: number): (Nest?, number)
    local best, away = nil, math.huge
    for _, nest in nests do
        local d = Game.distance(x, y, 0, nest.x, nest.y, 0)
        if d < away then
            best, away = nest, d
        end
    end
    return best, away
end

local function about(nest: Nest): number
    local n = 0
    for _, zombie in Zombies.list do
        if from[zombie] == nest then
            n += 1
        end
    end
    return n
end

local function remove(nest: Nest)
    unmark(nest)
    table.remove(nests, table.find(nests, nest))
    for zombie, its in from do
        if its == nest then
            from[zombie] = nil
        end
    end
    next_nest = math.min(next_nest, Game.now + 6)
end

-- You are at an outbreak and nobody is there: the game has no place for them, so it goes to where there is one.
local function look_after(player: string, nest: Nest)
    if about(nest) > 0 then
        nest.empty_since = nil
        return
    end
    nest.empty_since = nest.empty_since or Game.now
    if Game.now - (nest.empty_since :: number) < EMPTY_FOR then
        return
    end
    nest.empty_since = nil
    nest.moves += 1
    local x, y, z = Spots.near(player, MOVE_TO[math.min(nest.moves, #MOVE_TO)], false)
    if x ~= nil and nest.moves <= MOVES then
        Host.log(string.format("nobody can stand at the outbreak at %.0f %.0f %.0f, so it moves to %.0f %.0f %.0f", nest.x, nest.y, nest.z, x, y, z))
        nest.x, nest.y, nest.z = x, y, z
        mark_it(nest)
    elseif nest.moves >= MOVES then
        Host.log(string.format("no place for the outbreak at %.0f %.0f %.0f, so it is dropped", nest.x, nest.y, nest.z))
        remove(nest)
        next_nest = Game.now
    end
end

local function grow(here: Nest?)
    for _, nest in table.clone(nests) do
        if nest == here or Score.practice then -- in a test run they wait for you
            nest.grows_at = Game.now + cfg.crew_grows
        elseif Game.now >= nest.grows_at then
            nest.grows_at = Game.now + cfg.crew_grows
            nest.size += 1
            if nest.size >= cfg.crew_spreads then
                remove(nest)
                spread += 1
                if spread > cfg.crew_lives then
                    Outbreak.finish("Too many outbreaks got away. The city is lost")
                    return
                end
                Notices.say(string.format("An outbreak got too big and spread. %d more and the city is lost", cfg.crew_lives + 1 - spread))
            end
        end
    end
end

function Mode.thought(player: string)
    if Game.dead(player) then
        Outbreak.finish(string.format("You cleared %d of %d", cleared, cfg.crew_goal))
        return
    end
    local x, y = Game.position(player)
    if x == nil then
        return
    end
    if Ride.is_wrecked() then -- there is always another van
        local vx, vy, vz = Spots.near(player, VAN_AWAY, true)
        if vx ~= nil then
            unmount()
            fan_tries, fans_since = 0, nil
            local sx, sy, sz, heading = Spots.parking(vx, vy, vz, 150)
            Ride.open(VANS, sx or vx, if sx ~= nil then sy else vy, if sx ~= nil then sz else vz, heading)
            Notices.say("The van is done for. There is another one on your map")
        end
    end
    local nest, away = closest(x, y)
    local here = if away <= NEAR then nest else nil
    grow(here)
    if Outbreak.phase == "off" then
        return
    end
    if here ~= nil then
        local missing = here.size - about(here)
        if missing > 0 then
            look_after(player, here)
            if table.find(nests, here) == nil then
                return
            end
        end
        if missing > 0 then
            Wave.tick(player, math.min(#Zombies.list + missing, cfg.max_zombies), 0.6, function(zombie)
                if table.find(nests, here) then
                    from[zombie] = here
                end
            end, function()
                return Spots.around(here.x, here.y, here.z, AROUND)
            end)
        elseif here.size <= 0 then
            remove(here)
            cleared += 1
            Events.fire("gain", string.format("+%d  outbreak cleared", FOR_AN_OUTBREAK))
            if cleared >= cfg.crew_goal then
                won = true
                Outbreak.finish("Every outbreak is blown out. The city can breathe")
                return
            end
            Notices.say(string.format("Blown out. %d to go", cfg.crew_goal - cleared))
        end
    end
    if #nests < math.min(AT_ONCE, cfg.crew_goal - cleared) and Game.now >= next_nest then
        next_nest = Game.now + cfg.crew_grows
        if add_nest(player) then
            Notices.say("Another outbreak. It is on your map")
        end
    end
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end

-- Somebody they bit makes the outbreak bigger.
Events.on("turned", function(zombie)
    if not running() or from[zombie] ~= nil then
        return
    end
    local x, y = Game.position(zombie.ped)
    local nest, away = nil, 0.0
    if x ~= nil then
        nest, away = closest(x, y)
    end
    if nest ~= nil and away < LEAVE and about(nest) >= nest.size then
        from[zombie] = nest
        nest.size += 1
    end
end)
Events.on("died", function(zombie, cause)
    local nest = from[zombie]
    from[zombie] = nil
    if running() then
        if nest ~= nil and cause ~= "lost" then
            nest.size -= 1
        end
        if cause == "air" and blown[zombie] ~= nil and Game.now - blown[zombie] < BLOWN_FOR then
            swept += 1
            Events.fire("gain", string.format("+%d  blown away", FOR_A_ZOMBIE))
        end
    end
    blown[zombie] = nil
end)
Events.on("got_ride", function()
    if running() then
        Notices.say("The fan is on. Drive at them, and hold the horn for a gust")
    end
end)
Events.on("starting", function()
    if fans_until ~= nil then
        take_fans() -- those of the game before
    end
end)
Events.on("tick", function(step)
    marks:tick()
    if fans_until ~= nil and Game.now >= fans_until then
        take_fans()
    end
    local vehicle = Ride.vehicle or Ride.standing
    if not running() or vehicle == nil then
        return
    end
    if Game.exists(vehicle) then
        spin(step, vehicle)
    end
    if Game.now < next_blow then
        return
    end
    next_blow = Game.now + BLOW_EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(vehicle) or not Game.exists(player) then
        return
    end
    mount(vehicle)
    fan_on = Ride.is_in(player)
    if fan_on then
        blow(player, vehicle)
    end
end)
Events.on("unload", function()
    unmount()
    marks:cleanup()
end)

function Mode.stop()
    for _, nest in nests do
        unmark(nest)
    end
    table.clear(nests)
    table.clear(from)
    table.clear(blown)
    if #fans > 0 then
        fans_until = Game.now + FANS_STAY -- a bare van behind the scorecard looks as if there had been none
    else
        take_fans()
    end
    Wave.reset()
end

function Mode.status(): string
    return string.format("%d of %d outbreaks cleared, %d got away", cleared, cfg.crew_goal, spread)
end

function Mode.card(): any
    local x, y = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    local nest, away = nil, 0.0
    if x ~= nil then
        nest, away = closest(x, y)
    end
    return {
        title = if Ride.vehicle == nil then Ride.todo("the van") elseif fan_on then "Blow them out" else "Back in the van",
        stats = {
            { "Next outbreak", if nest == nil then "-" elseif away <= NEAR then "right here" else string.format("%d m", away) },
            { "Its size", if nest == nil then "-" else string.format("%d of %d", nest.size, cfg.crew_spreads) },
            { "Cleared", string.format("%d of %d", cleared, cfg.crew_goal) },
            { "Got away", string.format("%d of %d", spread, cfg.crew_lives + 1) },
        },
    }
end

local function score(): number
    return Score.extra + cleared * FOR_AN_OUTBREAK + (swept + Score.kills) * FOR_A_ZOMBIE + (if won then FOR_WINNING else 0)
end

function Mode.result(): any
    local best, beaten = Score.best("best_cleanup", score())
    if won then
        Score.did("won_cleanup")
    end
    return {
        title = if won then "Spotless" else "It got away",
        line = if won then "Every outbreak is blown out" else "The crew did what it could",
        stats = {
            { "Score", score() },
            { "Outbreaks cleared", string.format("%d of %d", cleared, cfg.crew_goal) },
            { "Got away", spread },
            { "Blown away", swept },
            { "Other kills", Score.kills },
            { "People lost", Zombies.stats.killed },
            { "Time", Score.time() },
        },
        best = tostring(best),
        new_best = beaten,
    }
end

-- What the test runs can jump to; see core/trial.luau.
Mode.trial = {
    settings = { crew_goal = 3, crew_distance = 180, crew_gust = 3 },
    steps = {
        {
            name = "The van",
            have = Ride.is_there,
            run = function(player, try)
                local x, y, z, heading = Ride.door()
                if try == 1 and x ~= nil then
                    Travel.to(player, x, y, z, heading)
                    return false
                end
                local way, away = Ride.way_to(player)
                if way == nil then
                    return try > 20 or x == nil -- the game takes its time to make one
                elseif away > 15 and try < 20 then
                    local vx, vy, vz = Game.position((Ride.vehicle or Ride.standing) :: string)
                    Travel.to(player, vx + 5.5, vy, vz, math.pi / 2)
                    return false
                elseif not Game.in_vehicle(player) then
                    Travel.face(player, way)
                end
                return true
            end,
        },
        {
            name = "The closest outbreak",
            needs = "The van",
            run = function(player, try)
                if try == 1 and not Ride.sit(player) then
                    return false, "Get in the van first"
                elseif try < 5 then
                    return false -- until the van is yours
                end
                local x, y = Game.position(player)
                local nest, away = nil, 0.0
                if x ~= nil then
                    nest, away = closest(x, y)
                end
                if nest == nil then
                    next_nest = 0
                    return false
                elseif away > NEAR and try % 8 == 5 then
                    Travel.beside(player, nest.x, nest.y, nest.z, 45)
                    return false
                end
                return about(nest) > 0
            end,
        },
        {
            name = "This outbreak is cleared",
            needs = "The closest outbreak",
            have = function()
                return false
            end,
            run = function(player)
                local x, y = Game.position(player)
                local nest = if x ~= nil then closest(x, y) else nil
                if nest ~= nil then
                    for zombie, its in from do
                        if its == nest then
                            zombie.breathed = math.huge
                        end
                    end
                    nest.size = 0
                end
                return true
            end,
        },
    },
    win = function()
        cleared = cfg.crew_goal
        won = true
        Outbreak.finish("Every outbreak is blown out. The city can breathe")
    end,
    lose = function()
        spread = cfg.crew_lives + 1
        Outbreak.finish("Too many outbreaks got away. The city is lost")
    end,
}

return Mode
end

parts["modes/safehouse"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Safehouse: pick a building, board it up by day and hold it at night. Boards keep zombies out, but they keep
-- the fresh air out too, and stale air makes zombies stronger. Sealed tight is not safe.
--
-- Most buildings of the game have no inside. So you are taken to the closest store that has one, and once you are in, it
-- is your house. A spot outside is only a camp: nothing to seal, and no bonus for it.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Objects = require("@/core/joined_2")("core/objects")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Pickups = require("@/core/joined_2")("core/pickups")
local Planks = require("@/core/joined_2")("core/planks")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Route = require("@/core/joined_2")("core/route")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Stage = require("@/ui/stage")
local Stores = require("@/core/joined_2")("core/stores")
local Travel = require("@/core/joined_2")("core/travel")
local UseKey = require("@/core/joined_2")("core/use_key")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local BOARDS = {
    cartoony = { "prop_am_box_cardboard_flat_01a", "prop_am_con_crate_pallet_01a", "prop_am_crate_wood_01a" },
    realistic = { "prop_am_con_crate_pallet_01a", "prop_am_crate_wood_01a", "prop_am_box_cardboard_flat_01a" },
}
local SUPPLY = "prop_am_wood_planks_01a"
local PLANKS, CRATES = "Wooden planks", "Crates and boxes"
local BUILDING_WITHIN = 2500.0 -- metres
local AHEAD = 1.3 -- metres in front of you that a board goes
local APART = 1.5 -- metres between two boards
local TAKE_WITHIN = 2.0
local HOUSE = 25.0 -- metres around the middle that count as there
local SEALS_WITHIN = 18.0
local STOPS_WITHIN = 2.2 -- metres from a board at which a zombie has to deal with it first
local HOLDS_THEM = 0.5 -- seconds; renewed while they are at it
local TIGHT = 4 -- standing boards that let no air in at all
local AIRS_IN = 45.0 -- seconds for all of the air to be fresh again with nothing boarded up
local STALE_SPEED, STALE_BITE, STALE_LIFE = 0.5, 1.0, 2.0 -- added at the worst, as parts of the normal
local STALE_AT = 35 -- percent of fresh air at which you are told
local DAY_HOUR, NIGHT_HOUR = 17, 22
local SUPPLIES = 3
local SUPPLY_NEAR, SUPPLY_FAR = 20.0, 55.0
local CHOOSE_FOR = 90.0
local FIRST_ZOMBIES, MORE_EACH_NIGHT = 4, 2
local CLOSE_TO_IT = 40.0 -- metres from the store; no need to take you there from here
local LANDS = 12.0 -- metres from the middle of the store
local INSIDE_FOR = 1.0 -- seconds inside until it is your house
local OUT_FOR = 2.0 -- seconds outside before the night stops
local NO_WAY_IN = 45.0 -- seconds at the store before you are told what else you can do
local AGAIN_WITHIN = 8.0 -- seconds to press the key once more
local ROOF = 1.5 -- metres above you from which something counts as a roof
local WALKS = 3.0 -- metres a second, for the time to get there
local FOR_A_HOUSE = 1000
local TAKE_ME, SHOW_ME, MY_OWN = "Take me there", "Show the way", "I'll pick my own"
local FOR_A_NIGHT, FOR_A_KILL, FOR_A_BOARD, FOR_WINNING = 500, 50, 50, 1500

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = "Safehouse", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

Settings.choice({ tab = "Safehouse", key = "house_way", label = "Getting a house", help = "Only some buildings can be entered. This is about the closest store that can.", default = TAKE_ME, options = { TAKE_ME, SHOW_ME, MY_OWN } })
Settings.choice({ tab = "Safehouse", key = "house_with", label = "What you board it up with", help = "Planks go across the door or window. Crates stand in the way, as before.", default = PLANKS, options = { PLANKS, CRATES } })
number("house_planks", "Planks on each door", "", "", 4, 1, 6, 1, { 2, 3, 4, 6 })
number("house_nights", "Nights to hold", "", "", 3, 1, 15, 1, { 1, 3, 5, 10 })
number("house_day", "A day lasts", "Time to find boards and put them up.", " s", 60, 15, 300, 5, { 30, 60, 90, 120 })
number("house_night", "A night lasts", "Only counts while you are in your safehouse.", " s", 90, 15, 600, 5, { 60, 90, 120, 180 })
number("house_boards", "Boards to start with", "", "", 3, 0, 20, 1, { 0, 3, 6, 10 })
number("house_strength", "A board holds for", "Against one zombie. Two break it twice as fast.", " s", 15, 3, 120, 1, { 8, 15, 30, 60 })
number("house_stale", "Air goes stale in", "With everything boarded up.", " s", 60, 15, 600, 5, { 30, 60, 120, 300 })
number("house_zombies", "Zombies", "", "%", 100, 25, 300, 25, { 50, 100, 150, 200 })

local cfg = Settings.values
local kit = Host.screens
local marks = Host.new_map_marks()

type Board = { x: number, y: number, z: number, heading: number, holds: number, object: Objects.Object?, planks: { Planks.Plank }? }

-- "choosing" the building, then "day" and "night" in turn
local part = "choosing"
local house: { x: number, y: number, z: number }? = nil
local kind = "house" -- "house", "roof" when only the roof tells that it is one, or "camp"
local store: { any }? = nil -- the one we send you to: x, y, z and its name
local inside_since: number? = nil
local inside_at = -math.huge -- when you were last inside
local interior = 0
local there_since: number? = nil -- at the store, still outside
local told_locked = false
local asked_at = -math.huge -- when you asked for a camp once
local landing = false
local dark = 0.0 -- 1 while the screen is covered
local shows_way = false
local ring: number? = nil
local hint: number? = nil -- the building we suggest
local boards: { Board } = {}
local spare = 0
local air = 100.0 -- percent that is fresh
local night = 1
local survived = 0
local put_up = 0
local won = false
local lost = false -- they got you, so it was not you who ended it
local left = 0.0 -- seconds of this day or night
local told_stale, told_away = false, 0.0
local next_puff = 0.0
local thought_at = 0.0
local clock_before: { hour: number, minute: number }? = nil

local rules: { [string]: any } = { hunt_you = true, limit_on = false, stale_air = false }
local Mode: any = { rules = rules }

local function set_clock(hour: number, minute: number)
    Game.call("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", hour, minute, 0, false)
end

-- How the air changes the zombies.
local function set_rules()
    local stale = 1 - air / 100
    rules.speed_percent = cfg.speed_percent * (1 + STALE_SPEED * stale)
    rules.bite_damage = cfg.bite_damage * (1 + STALE_BITE * stale)
    rules.air_seconds = cfg.air_seconds * (1 + STALE_LIFE * stale)
end

local function drop_board(index: number)
    local board = table.remove(boards, index) :: Board
    if board.planks ~= nil then
        Planks.take_down(board.planks)
    elseif board.object ~= nil then
        Objects.remove(board.object)
    end
end

local function supplies(player: string)
    Pickups.clear()
    for _ = 1, SUPPLIES do
        local x, y, z = Spots.near(player, SUPPLY_NEAR + math.random() * (SUPPLY_FAR - SUPPLY_NEAR), false)
        if x ~= nil then
            Pickups.add({
                x = x,
                y = y,
                z = z,
                model = SUPPLY,
                color = Look.YELLOW,
                on_take = function(): boolean
                    spare += 1
                    Events.fire("gain", "+1  board")
                    return true
                end,
            })
        end
    end
end

local function start_day(player: string)
    part, left = "day", cfg.house_day
    set_clock(DAY_HOUR, 0)
    supplies(player)
end

local function start_night()
    part, left = "night", cfg.house_night
    set_clock(NIGHT_HOUR, 0)
    Pickups.clear()
    Notices.say(string.format("Night %d. Stay in your safehouse. Here they come", night))
end

-- Whether you are in a building, as the game sees it. It is looked at with every thought.
local function look_inside(player: string)
    local now = Game.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", player)
    now = if type(now) == "number" then now else 0
    if now ~= interior then
        interior = now
        Host.log(if now ~= 0 then string.format("safehouse: inside, %d", now) else "safehouse: outside")
    end
    if now ~= 0 then
        inside_since = inside_since or Game.now
        inside_at = Game.now
    else
        inside_since = nil
    end
end

-- For a store that the game does not call an inside.
local function under_a_roof(x: number, y: number, z: number): boolean
    local top = Spots.under(x, y, z + 8)
    return top ~= nil and top - z > ROOF
end

local function settle(player: string, as: string)
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    house, kind = { x = x, y = y, z = z }, as
    Host.log(string.format("safehouse: a %s at %.0f %.0f %.0f", as, x, y, z))
    if hint ~= nil then
        marks:remove_blip(hint)
        hint = nil
    end
    ring = marks:add_radius_blip(x, y, z, HOUSE)
    start_day(player)
    if as == "camp" then
        Notices.say(string.format("This is your camp. No walls, so put boards between you and them with %s. Night is coming", UseKey.name()))
    else
        Notices.say(string.format("Home sweet home. Stand at a door or window and press %s to board it up. Night is coming", UseKey.name()))
    end
end

-- The key while you have no place yet: once inside for a house, and outside twice for a camp.
local function pick(player: string)
    local x, y, z = Game.position(player)
    if x == nil then
        return
    elseif interior ~= 0 then
        settle(player, "house")
    elseif store ~= nil and Game.distance(x, y, 0, store[1], store[2], 0) <= HOUSE and under_a_roof(x, y, z) then
        settle(player, "roof")
    elseif Game.now - asked_at <= AGAIN_WITHIN then
        settle(player, "camp")
    else
        asked_at = Game.now
        Notices.say(string.format("You are still outside. Go in, or press %s again to make a camp here", UseKey.name()))
    end
end

-- Whether the night passes for you here.
local function at_home(x: number, y: number): boolean
    local home = house :: any
    if Game.distance(x, y, 0, home.x, home.y, 0) > HOUSE then
        return false
    end
    return kind ~= "house" or Game.now - inside_at <= OUT_FOR
end

-- Turns you to the store once you stand in front of it.
local function face_it(player: string)
    local x, y = Game.position(player)
    if store ~= nil and x ~= nil and not Game.in_vehicle(player) then
        Travel.face(player, math.atan2(-(store[1] - x), store[2] - y))
    end
end

function Mode.goal(): string
    return string.format("Hold your safehouse for %d %s", cfg.house_nights, if cfg.house_nights == 1 then "night" else "nights")
end

function Mode.start(player: string)
    lost = false
    part, left, house = "choosing", CHOOSE_FOR, nil
    table.clear(boards)
    spare, air, night, survived, put_up, won = cfg.house_boards, 100, 1, 0, 0, false
    told_stale, told_away = false, 0.0
    clock_before, thought_at = nil, Game.now
    local hour = Game.call("CLOCK::GET_CLOCK_HOURS", "->i32")
    if type(hour) == "number" then
        clock_before = { hour = hour, minute = Game.call("CLOCK::GET_CLOCK_MINUTES", "->i32") or 0 }
    end
    set_rules()
    Wave.reset()
    Planks.load()
    store, inside_since, there_since, told_locked, landing, kind = nil, nil, nil, false, false, "house"
    asked_at, inside_at, interior = -math.huge, -math.huge, 0
    look_inside(player)
    local x, y = Game.position(player)
    local place: { any }? = if x ~= nil then Spots.closest(Stores :: any, x, y, 0, BUILDING_WITHIN) else nil
    if place ~= nil then
        hint = marks:add_coord_blip(place[1], place[2], place[3], { color = Host.MARK_YELLOW, scale = 1.1 })
    end
    if place == nil or cfg.house_way == MY_OWN then
        Notices.say(string.format("%s. Go into a building and press %s to make it your safehouse", if place == nil then "No store that you can enter is close" else "Pick a place", UseKey.name()))
        return
    end
    store = place
    local far = Game.distance(x :: number, y, 0, place[1], place[2], 0)
    Host.log(string.format("safehouse: the closest store is %s, %.0f m away", place[4], far))
    if interior ~= 0 then
        return -- in a building already, which will do
    elseif cfg.house_way == TAKE_ME and far > CLOSE_TO_IT then
        landing = true
        Travel.beside(player, place[1], place[2], place[3], LANDS)
        return
    end
    left += far / WALKS
    Notices.say(string.format("Go into %s, the yellow mark on your map. That is your safehouse", place[4]))
end

-- Boards --------------------------------------------------------------------------------------------

local function board_model(): string?
    for _, model in if Kinds.realistic() then BOARDS.realistic else BOARDS.cartoony do
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
            return model
        end
    end
    return nil
end

-- Takes down the one you stand at and face, or puts one up in front of you.
local function use(player: string)
    local x, y, z = Game.position(player)
    local home = house :: any
    if x == nil or Game.dead(player) then
        return
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
    local fx, fy = -math.sin(heading), math.cos(heading)
    for i, board in boards do
        local dx, dy = board.x - x, board.y - y
        if Game.distance(x, y, z, board.x, board.y, board.z) <= TAKE_WITHIN and dx * fx + dy * fy > 0.7 * math.sqrt(dx * dx + dy * dy) then
            drop_board(i)
            spare += 1
            Notices.say("Taken down. Fresh air comes in, and so can they")
            return
        end
    end
    if Game.in_vehicle(player) or Game.distance(x, y, 0, home.x, home.y, 0) > SEALS_WITHIN then
        Notices.say("Too far from your safehouse")
        return
    elseif spare <= 0 then
        Notices.say("No boards left. By day there are some on your map")
        return
    end
    local bx, by = x + fx * AHEAD, y + fy * AHEAD
    for _, board in boards do
        if Game.distance(bx, by, z, board.x, board.y, board.z) < APART then
            Notices.say("That one is boarded up already")
            return
        end
    end
    local planks, wx, wy = nil, 0, 0
    if cfg.house_with == PLANKS then
        planks, wx, wy = Planks.put_up(player, x, y, z, heading)
    end
    local model = if planks == nil then board_model() else nil
    if planks ~= nil then
        bx, by = wx, wy
    elseif model == nil then
        Notices.say("This game has nothing to board it up with")
        return
    end
    spare -= 1
    put_up += 1
    table.insert(boards, { x = bx, y = by, z = z, heading = heading, holds = cfg.house_strength, object = if model ~= nil then Objects.create(model, bx, by, z) else nil, planks = planks })
    if model ~= nil then
        Host.log("safehouse: boarded up with " .. model)
    end
    Events.fire("gain", "Boarded up")
end

-- Stands a new board up straight, the way you were facing, and keeps it there.
local function fix(board: Board)
    if board.planks ~= nil then
        Planks.fix(board.planks)
        return
    end
    local object = board.object
    if object ~= nil and object.handle == nil then
        Objects.settle(object)
        if object.handle ~= nil then
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", object.handle, board.heading)
            Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", object.handle, true)
        end
    end
end

-- Zombies that come to a board on their way to you have to get through it.
local function batter(player: string, step: number)
    local px, py = Game.position(player)
    if px == nil then
        return
    end
    for _, zombie in Zombies.list do
        local x, y, z = nil, 0.0, 0.0
        if Game.exists(zombie.ped) and not Game.dead(zombie.ped) then
            x, y, z = Game.position(zombie.ped)
        end
        if x == nil then
            continue
        end
        local yours = Game.distance(x, y, 0, px, py, 0)
        for _, board in boards do
            local away = Game.distance(x, y, z, board.x, board.y, board.z)
            if away <= STOPS_WITHIN and Game.distance(board.x, board.y, 0, px, py, 0) < yours then
                Zombies.hold(zombie, HOLDS_THEM)
                board.holds -= step
                if math.random() < 0.15 then
                    Puffs.add({ x = board.x, y = board.y, z = board.z + 0.3, size = 0.6, thick = 0.6, color = Look.DUST })
                end
                break
            end
        end
    end
    for i = #boards, 1, -1 do
        if boards[i].holds <= 0 then
            drop_board(i)
            Notices.say("They broke through a board")
        end
    end
end

-- The air --------------------------------------------------------------------------------------------

local function sealed(): number
    return math.min(1, #boards / TIGHT)
end

local function breathe(step: number)
    if kind == "camp" then
        return -- nothing out here to seal
    end
    local shut = sealed()
    air = math.clamp(air + step * ((1 - shut) * 100 / AIRS_IN - shut * 100 / cfg.house_stale), 0, 100)
    set_rules()
    if air <= STALE_AT and not told_stale then
        told_stale = true
        Notices.say("The air in here is stale, and that makes them stronger. Take a board down for a while")
    elseif air > STALE_AT + 20 then
        told_stale = false
    end
    local home = house :: any
    if Game.now >= next_puff and air < 60 then
        next_puff = Game.now + 0.5 + air / 40
        Puffs.add({ x = home.x + (math.random() - 0.5) * 6, y = home.y + (math.random() - 0.5) * 6, z = home.z + 0.3, size = 1.2, thick = 0.35, life = 2.5, color = Look.BREATH_DEEP })
    end
end

local function held(): string
    return if kind == "camp" then "You held your camp" else "You held the house"
end

function Mode.thought(player: string)
    local step = math.min(Game.now - thought_at, 1)
    thought_at = Game.now
    if Game.dead(player) then
        lost = true
        Outbreak.finish(string.format("You held it for %d %s", survived, if survived == 1 then "night" else "nights"))
        return
    end
    local x, y = Game.position(player)
    if x == nil then
        return
    end
    look_inside(player)
    if part == "choosing" then
        if Travel.busy() then
            return
        elseif landing then
            landing = false
            face_it(player)
            if store ~= nil then
                Notices.say(string.format("This is %s. Go in, and it is your safehouse", store[4]))
            end
        end
        left -= step
        if store ~= nil and inside_since ~= nil and Game.now - inside_since >= INSIDE_FOR then
            settle(player, "house")
            return
        elseif left <= 0 then
            settle(player, if interior ~= 0 then "house" else "camp")
            return
        end
        if store ~= nil and Game.distance(x, y, 0, store[1], store[2], 0) <= CLOSE_TO_IT then
            there_since = there_since or Game.now
            if not told_locked and Game.now - (there_since :: number) >= NO_WAY_IN then
                told_locked = true
                Notices.say(string.format("Doors open when you walk into them. No way in? Any other building will do, or press %s twice to make a camp", UseKey.name()))
            end
        end
        return
    end
    breathe(step)
    if part == "day" then
        left -= step
        if left <= 0 then
            start_night()
        end
        return
    end
    batter(player, step)
    if at_home(x, y) then
        left -= step
    elseif Game.now >= told_away then
        told_away = Game.now + 10
        Notices.say(if kind == "camp" then "The night only passes while you are at your camp. Go back" else "The night only passes while you are inside your safehouse. Go back in")
    end
    if left <= 0 then
        survived += 1
        for _, zombie in Zombies.list do
            zombie.breathed = math.huge -- the morning air is as fresh as it gets
        end
        Wave.reset()
        Events.fire("gain", string.format("+%d  night %d", FOR_A_NIGHT, night))
        if survived >= cfg.house_nights then
            won = true
            Outbreak.finish("The sun is up and they are all dust. " .. held())
            return
        end
        night += 1
        air = 100
        start_day(player)
        Notices.say(string.format("Morning, and fresh air. %d to go. Find more boards", cfg.house_nights - survived))
        return
    end
    local many = math.max(1, math.floor((FIRST_ZOMBIES + (night - 1) * MORE_EACH_NIGHT) * cfg.house_zombies / 100))
    Wave.tick(player, math.min(many, cfg.max_zombies), 2.5)
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end

Events.on("tick", function(step)
    marks:tick()
    if landing and running() then
        dark = 1
    elseif dark > 0 then
        dark = math.max(0, dark - step)
    end
    if running() and part == "choosing" and store ~= nil and cfg.house_way == SHOW_ME then
        shows_way = true
        Route.to(store[1], store[2], store[3])
    elseif shows_way then
        shows_way = false
        Route.clear()
    end
    if not running() then
        return
    end
    for _, board in boards do
        fix(board)
    end
    if UseKey.pressed() then
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if not Game.exists(player) then
            return
        elseif part == "choosing" then
            if not landing then
                pick(player)
            end
        else
            use(player)
        end
    end
end)

function Mode.stop()
    for i = #boards, 1, -1 do
        drop_board(i)
    end
    for _, mark in { ring or false, hint or false } do
        if mark then
            marks:remove_blip(mark)
        end
    end
    ring, hint = nil, nil
    Planks.unload()
    store, landing = nil, false
    if shows_way then
        shows_way = false
        Route.clear()
    end
    Wave.reset()
    if clock_before ~= nil then
        set_clock(clock_before.hour, clock_before.minute)
        clock_before = nil
    end
end
Events.on("unload", function()
    if clock_before ~= nil or #boards > 0 or shows_way then
        Mode.stop()
    end
    marks:cleanup()
end)

function Mode.status(): string
    return string.format("%d of %d nights, %d%% fresh air", survived, cfg.house_nights, math.ceil(air))
end

function Mode.card(): any
    if part == "choosing" then
        local what: { any }? = nil
        local x, y = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        if store ~= nil and x ~= nil then
            what = { "The store", string.format("%d m", Game.distance(x, y, 0, store[1], store[2], 0)) }
        end
        if what ~= nil then
            return { title = "Go in", stats = { what, { "Boards", spare }, { "Time left", string.format("%d s", math.max(0, math.ceil(left))) } } }
        end
        return { title = "Pick a building", stats = { { "Boards", spare }, { "Time to pick", string.format("%d s", math.max(0, math.ceil(left))) } } }
    end
    return {
        title = if part == "day" then "Board it up" else string.format("Night %d of %d", night, cfg.house_nights),
        stats = {
            { if part == "day" then "Night falls in" else "Morning in", string.format("%d s", math.max(0, math.ceil(left))) },
            { "Fresh air", if kind == "camp" then "Outdoors" else string.format("%d%%", math.ceil(air)) },
            { "Boarded up", #boards },
            { "Spare boards", spare },
        },
    }
end

local function score(): number
    return Score.extra + survived * FOR_A_NIGHT + Score.kills * FOR_A_KILL + #boards * FOR_A_BOARD + (if won then FOR_WINNING else 0) + (if won and kind ~= "camp" then FOR_A_HOUSE else 0)
end

function Mode.result(): any
    local best, beaten = Score.best("best_safehouse", score())
    if won then
        Score.did("won_safehouse")
    end
    return {
        title = if won then "Still standing" elseif lost then "They got in" else "Called off",
        line = if won and kind == "camp" then "Out in the open, too" elseif won then "And the air is fresh again" elseif lost then "It was a nice place while it lasted" else "You ended it yourself",
        stats = {
            { "Score", score() },
            { "Nights held", string.format("%d of %d", survived, cfg.house_nights) },
            { "Boards put up", put_up },
            { "Still up at the end", #boards },
            { "Your kills", Score.kills },
            { "Time", Score.time() },
        },
        best = tostring(best),
        new_best = beaten,
    }
end

-- The screen is covered while the place loads, by us and not by the game: ours is gone with the mod.
if kit ~= nil then
    Stage.hud(function()
        if dark <= 0 then
            return
        end
        local w = kit.draw.width()
        kit.draw.rect(0, 0, w, 1080, { Look.INK[1], Look.INK[2], Look.INK[3], dark })
        if dark >= 1 and store ~= nil then
            kit.draw.text(string.format("On your way to %s", store[4]), w / 2, 500, { size = 40, face = "bold", color = Look.CREAM, align = "center" })
        end
    end)
end

-- What the test runs can jump to; see core/trial.luau.
Mode.trial = {
    settings = { house_way = MY_OWN, house_nights = 5, house_day = 60, house_night = 45, house_boards = 8, house_strength = 8 },
    steps = {
        {
            name = "The closest store",
            run = function(player, try)
                local x, y, z = Game.position(player)
                local place = if x ~= nil then Spots.closest(Stores :: any, x, y, 0, BUILDING_WITHIN) else nil
                if place == nil then
                    return false, "There is no store near here"
                elseif try == 1 then
                    Travel.beside(player, place[1], place[2], place[3], 12)
                end
                return try > 1
            end,
        },
        {
            name = "Day, with 8 boards",
            have = function()
                return part ~= "choosing"
            end,
            run = function(player)
                if part == "choosing" then
                    settle(player, if interior ~= 0 then "house" else "roof")
                elseif part == "night" then
                    start_day(player)
                end
                spare = math.max(spare, 8)
                return part == "day"
            end,
        },
        {
            name = "Night",
            needs = "Day, with 8 boards",
            have = function()
                return part == "night"
            end,
            run = function()
                if part == "day" then
                    start_night()
                end
                return true
            end,
        },
        {
            name = "Stale air",
            needs = "Day, with 8 boards",
            run = function()
                air = 15
                return true
            end,
        },
        {
            name = "Morning",
            needs = "Night",
            run = function(player, try)
                local home = house :: any
                if try == 1 then
                    local x, y = Game.position(player)
                    if x ~= nil and Game.distance(x, y, 0, home.x, home.y, 0) > HOUSE then
                        Travel.to(player, home.x, home.y, home.z)
                    end
                    return false
                end
                if part == "night" then
                    left = 0
                end
                return part == "day"
            end,
        },
    },
    win = function()
        survived = cfg.house_nights
        won = true
        Outbreak.finish("The sun is up and they are all dust. " .. held())
    end,
    lose = function()
        lost = true
        Outbreak.finish(string.format("You held it for %d %s", survived, if survived == 1 then "night" else "nights"))
    end,
}

return Mode
end

parts["modes/hunt"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The scavenger hunt: a tougher outbreak that only stops when you find the zombie that started it. Clues lead
-- there, other ones each time. Hurt it and every zombie around comes for you. Kill it and they all drop.
--
-- hunt/clues.luau has the kinds of clue, and patient_zero.luau the zombie at the end.

local BigForm = require("@/core/joined")("core/big_form")
local Clues = require("@/core/joined_modes")("hunt/clues")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local PatientZero = require("@/patient_zero")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Stage = require("@/ui/stage")
local Travel = require("@/core/joined_2")("core/travel")
local Zombies = require("@/core/zombies")

local SEARCH_FOR = 30.0 -- seconds to look for someone to infect before giving up
local MORE_EVERY = 15.0 -- seconds between new ones while there are few
local APPEARS_AT = 90.0 -- metres from you
local TRIES = 24
local CLUE_TRIES = 6
local CLUE_WITHIN = 150.0 -- metres a street may be away from where the clue should go
local ROOM_WITHIN = 40.0 -- metres around it to look for open sky
local RUSH_AWAY = 30.0
local RUSH_SLOWEST, RUSH_FASTEST = 5.0, 1.5 -- seconds between arrivals, at full health and at none
local RUSH_SPEED = 1.15
local EVOLVE_AT = 0.6 -- part of their air they have used by then
local CIRCLES = { 0.45, 0.06 } -- size of the first and the last map circle, as part of the way there

local FOR_A_CLUE, FOR_A_KILL, FOR_A_RESCUE, FOR_WINNING = 250, 50, 100, 2500
local IN_TIME = 1800 -- seconds; winning sooner is worth a point for each one left

local COMPASS = { "north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west" }

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = "Hunt", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

number("hunt_distance", "How far away it is", "In a straight line from where you start.", " m", 2000, 200, 4000, 100, { 500, 1000, 2000, 3000 })
number("hunt_clues", "Clues on the way", "Each one narrows down the circle on the map.", "", 5, 1, 8, 1, { 1, 3, 5, 8 })
number("hunt_health", "Its health", "Times that of an ordinary zombie.", "x", 10, 2, 50, 1, { 5, 10, 20, 40 })
number("hunt_rush", "Zombies in the rush", "How many come at you at once when it is nearly dead. Half of that at first.", "", 10, 2, 24, 1, { 5, 10, 16, 24 })
Settings.switch({ tab = "Hunt", key = "hunt_big", label = "Grows when you hit it", help = "The first hit turns it into a giant, with half as much health again.", default = true })
Settings.switch({ tab = "Hunt", key = "hunt_bullets", label = "Bullets hurt it", help = "Off leaves you with what you can swing, and its brain.", default = true })
number("hunt_first", "Zombies around you", "The outbreak never drops below this for long.", "", 5, 1, 16, 1, { 3, 5, 8, 12 })
number("hunt_air", "Air kills the others after", "Longer than in an ordinary outbreak.", " s", 240, 30, 900, 30, { 120, 240, 480, 900 })

type Place = { x: number, y: number, z: number }
type Clue = any -- a place with a `kind` from hunt/clues.luau

local cfg = Settings.values
local kit = Host.screens
local marks = Host.new_map_marks()
local rules: { [string]: any } = {}
local Mode: any = { rules = rules }

local target: Place = { x = 0, y = 0, z = 0 }
local clues: { Clue } = {}
local found = 0
local way = 0.0 -- metres from the start to the target
local clue_mark: number? = nil
local circle: number? = nil
local boss: Zombies.Zombie? = nil
local boss_left = 1.0 -- its health, from 0 to 1
local coming = 0
local boss_coming = false
local hive = false
local won = false
local lost = false
local search_until = 0.0
local next_more = 0.0
local next_rush = 0.0
local last_words = "" -- what the last clue said
local zero = Kinds.make(PatientZero)
local game = 0
local brought_to = 0 -- the clue a test run last brought you to

local function set_rules()
    rules.air_seconds = cfg.hunt_air
    rules.evolve_seconds = if cfg.evolve_seconds > 0 then cfg.hunt_air * EVOLVE_AT else 0
    rules.hunt_you = hive
    rules.speed_percent = cfg.speed_percent * (if hive then RUSH_SPEED else 1)
end

local function direction(from: Place, to: Place): string
    local turn = math.atan2(to.x - from.x, to.y - from.y) -- 0 is north, a quarter turn is east
    return COMPASS[math.floor(turn / (math.pi / 4) + 0.5) % 8 + 1]
end

-- A street about so far away, or nil.
local function pick_target(from: Place): Place?
    for try = 1, TRIES do
        local turn = math.random() * math.pi * 2
        local away = cfg.hunt_distance * (if try > TRIES / 2 then 0.6 else 1) -- the sea may be in the way
        local x, y, z = Spots.street(from.x + math.sin(turn) * away, from.y + math.cos(turn) * away, from.z, away * 0.3)
        if x ~= nil then
            return { x = x, y = y, z = z }
        end
    end
    return nil
end

local function lay_clues(from: Place)
    table.clear(clues)
    for i, kind in Clues.pick(cfg.hunt_clues) do
        local along = i / (cfg.hunt_clues + 1)
        local dx, dy = (target.x - from.x) / way, (target.y - from.y) / way
        for try = 1, CLUE_TRIES do -- there may be water, or no street, right there
            local aside = (math.random() - 0.5) * (0.2 + 0.1 * try) * way
            local x = from.x + dx * way * along - dy * aside
            local y = from.y + dy * way * along + dx * aside
            local sx, sy, sz = Spots.street(x, y, from.z + (target.z - from.z) * along, math.max(way * (0.2 + 0.1 * try), CLUE_WITHIN))
            if sx ~= nil then
                table.insert(clues, { x = sx, y = sy, z = sz, kind = kind })
                break
            end
        end
    end
    if #clues < cfg.hunt_clues then
        Host.log(string.format("room for only %d of %d clues", #clues, cfg.hunt_clues))
    end
end

local function clear_marks()
    if clue_mark ~= nil then
        marks:remove_blip(clue_mark)
        clue_mark = nil
    end
    if circle ~= nil then
        marks:remove_blip(circle)
        circle = nil
    end
end

-- The circle has the target in it, but never in the middle, and shrinks with every clue.
local function show_marks()
    clear_marks()
    local done = if #clues == 0 then 1 else found / #clues
    local radius = math.max(way * (CIRCLES[1] + (CIRCLES[2] - CIRCLES[1]) * done), 40)
    local turn, off = math.random() * math.pi * 2, radius * (0.3 + math.random() * 0.4)
    circle = marks:add_radius_blip(target.x + math.cos(turn) * off, target.y + math.sin(turn) * off, target.z, radius)
    local clue = clues[found + 1]
    if clue ~= nil then
        local area = clue.kind.area
        if area == nil then
            clue_mark = marks:add_coord_blip(clue.x, clue.y, clue.z, { color = Host.MARK_YELLOW, scale = 1.0 })
        else
            local aside = math.random() * math.pi * 2
            clue_mark = marks:add_radius_blip(clue.x + math.cos(aside) * area * 0.5, clue.y + math.sin(aside) * area * 0.5, clue.z, area)
        end
    end
end

local function begin_clue()
    local clue = clues[found + 1]
    if clue ~= nil and clue.kind.start ~= nil then
        clue.kind.start(clue)
    end
end

local function end_clue()
    local clue = clues[found + 1]
    if clue ~= nil and clue.kind.stop ~= nil then
        clue.kind.stop(clue)
    end
end

function Mode.goal(): string
    return if cfg.hunt_clues > 0 then "Follow the clues to Patient Zero and take him down" else "Find Patient Zero and take him down"
end

function Mode.start(player: string)
    game += 1
    boss, boss_left, boss_coming, coming = nil, 1, false, 0
    hive, won, found, last_words = false, false, 0, ""
    lost = false
    brought_to = 0
    set_rules()
    local x, y, z = Game.position(player)
    local from = { x = x or 0, y = y, z = z }
    local picked = if x ~= nil then pick_target(from) else nil
    if picked == nil then
        Outbreak.finish("No street far enough from here. Try somewhere else", true)
        return
    end
    target = picked
    way = math.max(Game.distance(from.x, from.y, 0, target.x, target.y, 0), 1)
    lay_clues(from)
    show_marks()
    begin_clue()
    Outbreak.phase = "searching"
    search_until = Game.now + SEARCH_FOR
    next_more = Game.now + MORE_EVERY
    Host.log(string.format("patient zero is %.0f m away, with %d clues", way, #clues))
    Notices.say(string.format(if #clues > 0 then "Find %s. The first clue is on your map" else "Find %s in the circle on your map", zero.name))
end

function Mode.scanned(player: string)
    if Outbreak.phase == "searching" then
        if Zombies.infect_near(player, cfg.hunt_first) > 0 then
            Outbreak.phase = "active"
        elseif Game.now > search_until then
            Outbreak.finish("Nobody nearby to infect. Try somewhere busier")
        end
        return
    end
    local others = #Zombies.list - (if boss ~= nil then 1 else 0)
    if not hive and others < cfg.hunt_first and Game.now >= next_more then
        next_more = Game.now + MORE_EVERY
        Zombies.infect_near(player, 1)
    end
end

local function check_clue(player: string, at: Place)
    local clue = clues[found + 1]
    if clue == nil or clue.kind.tick(clue, player, Game.distance(at.x, at.y, at.z, clue.x, clue.y, clue.z)) ~= true then
        return
    end
    end_clue()
    found += 1
    show_marks()
    begin_clue()
    last_words = string.format(clue.kind.tells[math.random(#clue.kind.tells)], direction(clue, target))
    Notices.say(last_words)
    Events.fire("gain", string.format("+%d  clue", FOR_A_CLUE))
    Events.fire("clue", found, #clues)
end

local function bring_boss()
    boss_coming = true
    local this_game = game
    local x, y, height = Spots.room(target.x, target.y, target.z, ROOM_WITHIN) -- he may grow
    if x == nil then
        x, y, height = target.x, target.y, target.z
    end
    Zombies.spawn(x, y, height, function(z)
        if this_game ~= game then
            return
        end
        boss_coming = false
        if z ~= nil then
            boss, boss_left = z, 1
            Zombies.crown(z, cfg.hunt_health, not cfg.hunt_bullets)
            Zombies.evolve(z, zero)
            Notices.say(string.format("There it is. %s", zero.name))
        end
    end)
end

local function rush(player: string)
    local most = math.ceil(cfg.hunt_rush * (1 - boss_left / 2))
    if #Zombies.list - 1 + coming >= most or Game.now < next_rush then
        return
    end
    next_rush = Game.now + RUSH_FASTEST + (RUSH_SLOWEST - RUSH_FASTEST) * boss_left
    local x, y, z = Spots.near(player, RUSH_AWAY, true)
    if x == nil then
        Zombies.infect_near(player, 1)
        return
    end
    coming += 1
    local this_game = game
    Zombies.spawn(x, y, z, function()
        if this_game == game then
            coming -= 1
        end
    end)
end

function Mode.thought(player: string)
    if won then
        Outbreak.finish(string.format("%s is dead, and so are all the others. You did it", zero.name))
        return
    elseif Game.dead(player) then
        lost = true
        Outbreak.finish(string.format("The outbreak wins. %s is still out there", zero.name))
        return
    end
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    check_clue(player, { x = x, y = y, z = z })
    if boss ~= nil and table.find(Zombies.list, boss) == nil then
        boss = nil -- too far away to keep; it comes back with you
    end
    if boss == nil then
        if hive then
            hive = false
            set_rules()
            Notices.say(string.format("%s got away. It heals until you find it again", zero.name))
        end
        if not boss_coming and Game.distance(x, y, 0, target.x, target.y, 0) < APPEARS_AT then
            bring_boss()
        end
        return
    end
    if not Game.exists(boss.ped) then
        return
    end
    boss_left = Zombies.health_left(boss)
    if hive then
        rush(player)
    end
end

function Mode.stop()
    game += 1
    boss = nil
    hive = false
    end_clue()
    Clues.clear()
    clear_marks()
    table.clear(clues)
end

function Mode.status(): string
    if hive then
        return string.format("%s: %d%% left", zero.name, math.ceil(boss_left * 100))
    end
    return if last_words ~= "" then last_words else string.format("%d of %d clues found", found, #clues)
end

function Mode.card(): any
    local clue = clues[found + 1]
    return {
        title = if boss ~= nil then "Kill " .. zero.name elseif clue ~= nil then clue.kind.todo else "Search the circle",
        stats = { { "Clues", string.format("%d of %d", found, #clues) }, { "Zombies", #Zombies.list }, { "People lost", Zombies.stats.killed }, { "Time", Score.time() } },
    }
end

local function score(): number
    local winning = if won then FOR_WINNING + math.max(0, IN_TIME - Score.seconds()) else 0
    return Score.extra + found * FOR_A_CLUE + Score.kills * FOR_A_KILL + Score.freed * FOR_A_RESCUE + winning
end

function Mode.result(): any
    local best, beaten = Score.best("best_hunt", score())
    if won then
        Score.did("won_hunt")
    end
    return {
        title = if won then "City saved" elseif lost then "It got away" else "Called off",
        line = if won then zero.name .. " is dead" elseif lost then zero.name .. " is still out there" else "You ended the hunt",
        stats = {
            { "Score", score() },
            { "Clues found", string.format("%d of %d", found, #clues) },
            { "Your kills", Score.kills },
            { "People saved", Score.saved },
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

Events.on("hit", function(z)
    if running() and z == boss and not hive then
        hive = true
        set_rules()
        next_rush = Game.now
        if cfg.hunt_big then
            BigForm.grow(z)
        end
        Notices.say(if cfg.hunt_big then zero.name .. " is growing! And they all felt that" else "They all felt that. Here they come")
        Events.fire("hive")
    end
end)
Events.on("died", function(z, cause)
    local clue = clues[found + 1]
    if running() and clue ~= nil and clue.kind.died ~= nil then
        clue.kind.died(clue, z, cause)
    end
    if running() and z == boss then
        won = cause ~= "lost"
        if not won then
            local x, y, height = Game.position(z.ped)
            if x ~= nil then
                target = { x = x, y = y, z = height }
            end
        end
    end
end)

Events.on("tick", function(step)
    marks:tick()
    Clues.tick(step)
end)
Events.on("unload", function()
    marks:cleanup()
    Clues.unload()
end)

if kit ~= nil then
    Stage.hud(function()
        if not running() or boss == nil or kit.busy() then
            return
        end
        local w = 620
        local x = (kit.draw.width() - w) / 2
        kit.draw.rect(x - 6, 12, w + 12, 76, Look.INK)
        kit.draw.rect(x, 60, w, 22, Look.SAND)
        kit.draw.rect(x, 60, w * boss_left, 22, Look.BREATH_DEEP)
        kit.draw.text(string.upper(zero.name), x + w / 2, 18, { size = 28, face = "heavy", color = Look.CREAM, align = "center" })
    end)
end

-- What the test runs can jump to; see core/trial.luau.
local function solve_clue()
    end_clue()
    found += 1
    show_marks()
    begin_clue()
end

Mode.trial = {
    settings = { hunt_distance = 400, hunt_clues = 8, hunt_health = 6 },
    steps = {
        {
            name = "The next clue",
            run = function(player, try)
                if try > 1 then
                    return true
                end
                if brought_to == found + 1 then -- you could not find this one
                    solve_clue()
                end
                local clue = clues[found + 1]
                brought_to = found + 1
                if clue == nil then
                    return false, "That was the last clue"
                end
                Travel.beside(player, clue.x, clue.y, clue.z, 15)
                return false
            end,
        },
        {
            name = "Patient Zero",
            have = function()
                return boss ~= nil
            end,
            run = function(player, try)
                if try == 1 then
                    while found < #clues do
                        solve_clue()
                    end
                    Travel.beside(player, target.x, target.y, target.z, 20)
                end
                return boss ~= nil and boss.evolved
            end,
        },
        {
            name = "Patient Zero, nearly dead",
            needs = "Patient Zero",
            run = function()
                local z = boss :: Zombies.Zombie
                Zombies.set_health_left(z, Zombies.health_left(z) * 0.1)
                return true
            end,
        },
    },
    win = function()
        won = true
    end,
    lose = function()
        lost = true
        Outbreak.finish(string.format("The outbreak wins. %s is still out there", zero.name))
    end,
}

return Mode
end

parts["modes/last_breath"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Last Breath: the whole city has bad air, so now you are the one who cannot breathe and the zombies can. Run
-- from one pocket of fresh air to the next. None of them lasts, and each one is further away.

local Events = require("@/core/events")
local FreshAir = require("@/core/joined")("core/fresh_air")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Pickups = require("@/core/joined_2")("core/pickups")
local Route = require("@/core/joined_2")("core/route")
local Rules = require("@/core/rules")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Travel = require("@/core/joined_2")("core/travel")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local REACH = 9.0 -- metres around the middle of a pocket
local KILLS_FAST = 5.0 -- how much stronger its air is than a fan's
local BREATHE_IN = 4.0 -- times as fast as you run out
local TANK = "prop_am_tank_scuba_01a"
local TANK_NEAR, TANK_FAR = 25.0, 60.0
local TANK_OFF = 12.0 -- metres to the side of the way there
local CHOKE_EVERY = 1.0
local GIVE_UP_AT = 0.06 -- part of your health at which the bad air has won
local DOWN_MS = 2500
local WARN_AT = 15.0
local TRIES = 16
local ZOMBIES_LAST = 900 -- seconds; the bad air suits them
local LEFT_BEHIND = 130.0
local FOR_A_POCKET, FOR_A_KILL, FOR_A_TANK, FOR_WINNING = 300, 50, 50, 1500

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = "Last Breath", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

number("breath_seconds", "Your breath", "How long you last in the bad air before it hurts you.", " s", 60, 15, 300, 5, { 30, 45, 60, 90, 120 })
number("breath_pockets", "Pockets to reach", "The last one saves the city.", "", 8, 1, 30, 1, { 4, 8, 12, 20 })
number("breath_distance", "First pocket", "How far away it is. Twice as far when you are driving.", " m", 160, 50, 1000, 10, { 100, 160, 250, 500 })
number("breath_further", "Each next one is further by", "", " m", 25, 0, 300, 5, { 0, 25, 50, 100 })
number("breath_open", "A pocket lasts", "Counted from when you get there.", " s", 25, 5, 120, 5, { 10, 15, 25, 40, 60 })
number("breath_tank", "Breath from an air tank", "There is one on the way to each pocket.", " s", 20, 0, 120, 5, { 0, 10, 20, 40 })
number("breath_hurt", "The bad air does", "Health you lose every second once you are out of breath.", "%", 5, 1, 50, 1, { 2, 5, 10, 20 })
number("breath_zombies", "Zombies at first", "One more comes with every pocket.", "", 4, 0, 16, 1, { 2, 4, 6, 10 })
number("breath_haze", "Purple haze", "How thick the bad air looks. 0 is off.", "%", 50, 0, 100, 10, { 0, 30, 50, 80, 100 })

Settings.switch({ tab = "Last Breath", key = "breath_route", label = "Show the way", help = "The next pocket becomes your destination, by itself. Your own mark comes back after.", default = true })
Settings.switch({ tab = "Last Breath", key = "breath_marks", label = "Air tanks on the map", help = "A small white mark. The big mark is always the fresh air.", default = true })

local cfg = Settings.values
local kit = Host.screens

local function tank_breath(): number
    return Rules.values.breath_tank
end

local marks = Host.new_map_marks()

type Pocket = { x: number, y: number, z: number, closes: number?, mark: number?, ring: number? }

local breath = 0.0
local pocket: Pocket? = nil -- the one to go to, or the one you are in
local tank: Pickups.Pickup? = nil -- the one on the way there; there is never more than one
local shows_way = false
local reached = 0
local tanks = 0
local inside = false
local next_choke = 0.0
local warned = false
local won, choked = false, false

local rules: { [string]: any } = {}
local Mode: any = { rules = rules }

local function set_rules()
    rules.hunt_you = true
    rules.bulletproof = false
    rules.limit_on = false
    rules.stale_air = false
    rules.air_seconds = ZOMBIES_LAST
    rules.lose_radius = LEFT_BEHIND
end
set_rules()

local function unmark(p: Pocket)
    for _, key in { "mark", "ring" } do
        local id = (p :: any)[key]
        if id ~= nil then
            marks:remove_blip(id);
            (p :: any)[key] = nil
        end
    end
end

-- A place for a tank on the way to a pocket, or anywhere near you when there is none.
local function tank_place(player: string, x: number, y: number, z: number, p: Pocket): (number?, number, number)
    local away = TANK_NEAR + math.random() * (TANK_FAR - TANK_NEAR)
    local far = Game.distance(x, y, 0, p.x, p.y, 0)
    if far > away then
        local part = away / far
        local tx, ty, tz = Spots.around(x + (p.x - x) * part, y + (p.y - y) * part, z + (p.z - z) * part, TANK_OFF)
        if tx ~= nil then
            return tx, ty, tz
        end
    end
    return Spots.near(player, away, false)
end

local function forget_tank()
    if tank ~= nil then
        Pickups.remove(tank)
        tank = nil
    end
end

-- Puts the next pocket about so far away, and an air tank on the way. False when there is no street to put it on.
local function next_pocket(player: string): boolean
    local x, y, z = Game.position(player)
    if x == nil then
        return false
    end
    local away = (cfg.breath_distance + reached * cfg.breath_further) * (if Game.in_vehicle(player) then 2 else 1)
    local best, best_off = nil, math.huge
    local from = math.random() * math.pi * 2
    for i = 1, TRIES do
        local turn = from + i * 2.4 -- goes round in big steps, so the tries are well spread
        local sx, sy, sz = Spots.street(x + math.cos(turn) * away, y + math.sin(turn) * away, z, away * 0.5)
        if sx ~= nil then
            local off = math.abs(Game.distance(sx, sy, 0, x, y, 0) - away)
            if off < best_off then
                best, best_off = { x = sx, y = sy, z = sz }, off
            end
            if off < away * 0.2 then
                break
            end
        end
    end
    if best == nil then
        return false
    end
    local p: Pocket = { x = best.x, y = best.y, z = best.z, closes = nil, mark = nil, ring = nil }
    p.mark = marks:add_coord_blip(p.x, p.y, p.z, { color = Host.MARK_YELLOW, scale = 1.2 })
    p.ring = marks:add_radius_blip(p.x, p.y, p.z, math.max(REACH * 2, 25))
    pocket = p
    forget_tank() -- the one from before, or its mark would stay
    if tank_breath() > 0 then
        local tx, ty, tz = tank_place(player, x, y, z, p)
        if tx ~= nil then
            tank = Pickups.add({
                x = tx,
                y = ty,
                z = tz,
                model = TANK,
                color = Look.FRESH,
                on_map = { color = Host.MARK_WHITE, scale = 0.7 },
                unmarked = not cfg.breath_marks,
                on_take = function(): boolean
                    if breath > cfg.breath_seconds - math.min(tank_breath(), cfg.breath_seconds) / 2 then
                        return false -- most of it would be wasted
                    end
                    breath = math.min(cfg.breath_seconds, breath + tank_breath())
                    tanks += 1
                    tank = nil
                    Events.fire("gain", string.format("+%d s  air tank", tank_breath()))
                    return true
                end,
            })
        end
    end
    return true
end

function Mode.goal(): string
    return if cfg.breath_pockets == 1 then "Reach a pocket of fresh air" else string.format("Reach %d pockets of fresh air, one after the other", cfg.breath_pockets)
end

function Mode.start(player: string)
    breath = cfg.breath_seconds
    pocket, tank, reached, tanks = nil, nil, 0, 0
    inside, warned, won, choked = false, false, false, false
    next_choke = 0.0
    Wave.reset()
    if not next_pocket(player) then
        Outbreak.finish("No street around here. Try somewhere else", true)
        return
    end
    local mark = if cfg.breath_route then "end of the route on your map" else "yellow mark on your map" -- the route's pin covers ours
    Notices.say(if tank ~= nil and cfg.breath_marks then "The whole city has bad air. Run to the " .. mark .. ", that is fresh air. The small white one is an air tank" else "The whole city has bad air. Run to the " .. mark .. ", that is fresh air")
end

local function arrive(p: Pocket)
    reached += 1
    p.closes = Game.now + cfg.breath_open
    FreshAir.open(p.x, p.y, p.z, REACH, cfg.breath_open, nil, KILLS_FAST)
    Events.fire("gain", string.format("+%d  pocket %d", FOR_A_POCKET, reached))
    if reached >= cfg.breath_pockets then
        won = true
        Outbreak.finish("The wind turns and blows the bad air out to sea. You made it")
        return
    end
    Notices.say(string.format("Breathe in. This one lasts %d seconds", cfg.breath_open))
end

local function choke(player: string): boolean
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
    if type(most) ~= "number" or type(now) ~= "number" or most <= 0 then
        return false
    end
    local after = now - math.max(1, math.floor(most * cfg.breath_hurt / 100))
    if after <= most * GIVE_UP_AT then
        return true
    end
    Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, after, Game.NOBODY, false, false)
    return false
end

function Mode.thought(player: string)
    if Game.dead(player) then
        Outbreak.finish(string.format("You made it to %d of %d", reached, cfg.breath_pockets))
        return
    end
    local p = pocket
    local x, y, z = Game.position(player)
    if p == nil or x == nil then
        return
    end
    inside = Game.distance(x, y, 0, p.x, p.y, 0) <= REACH and math.abs(z - p.z) < 8
    if inside and p.closes == nil then
        arrive(p)
        if won then
            return
        end
    elseif p.closes ~= nil and Game.now >= p.closes then
        unmark(p)
        inside = false
        if next_pocket(player) then
            Notices.say("This air is used up. On to the next one")
        else
            p.closes = Game.now + 1 -- try again in a moment
            return
        end
    end
    if breath <= 0 and Game.now >= next_choke then
        next_choke = Game.now + CHOKE_EVERY
        if choke(player) then
            choked = true
            Outbreak.finish(string.format("You ran out of breath. You made it to %d of %d", reached, cfg.breath_pockets))
            Game.knock_over(player, DOWN_MS)
            return
        end
    end
    local low = breath <= WARN_AT
    if low and not warned then
        Notices.say("You are running out of breath")
    end
    warned = low
    Wave.tick(player, math.min(cfg.breath_zombies + reached, cfg.max_zombies), 3.0)
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end

Events.on("tick", function(step)
    marks:tick()
    local p = pocket
    if running() and cfg.breath_route and p ~= nil and p.closes == nil then
        Route.to(p.x, p.y, p.z)
        shows_way = true
    elseif shows_way then
        shows_way = false
        Route.clear()
    end
    if running() then
        breath = if inside then math.min(cfg.breath_seconds, breath + step * BREATHE_IN) else math.max(0, breath - step)
    end
end)
Events.on("unload", function()
    if shows_way then
        Route.clear()
    end
    marks:cleanup()
end)

function Mode.stop()
    if pocket ~= nil then
        unmark(pocket)
        pocket = nil
    end
    forget_tank()
    if shows_way then
        shows_way = false
        Route.clear()
    end
    inside = false
    Wave.reset()
end

function Mode.status(): string
    return string.format("%d of %d pockets, %d s of breath left", reached, cfg.breath_pockets, math.ceil(breath))
end

function Mode.card(): any
    local p = pocket
    local where: { any } = { "Fresh air", "-" }
    if p ~= nil and p.closes ~= nil then
        where = { "It lasts", string.format("%d s", math.max(0, math.ceil(p.closes - Game.now))) }
    elseif p ~= nil then
        local x, y = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        if x ~= nil then
            where = { "Fresh air in", string.format("%d m", Game.distance(x, y, 0, p.x, p.y, 0)) }
        end
    end
    return {
        title = if inside then "Breathe in" else "Hold your breath",
        stats = { { "Breath", string.format("%d s", math.ceil(breath)) }, where, { "Pockets", string.format("%d of %d", reached, cfg.breath_pockets) }, { "Zombies", #Zombies.list } },
    }
end

local function score(): number
    return Score.extra + reached * FOR_A_POCKET + Score.kills * FOR_A_KILL + tanks * FOR_A_TANK + (if won then FOR_WINNING else 0)
end

function Mode.result(): any
    local best, beaten = Score.best("best_last_breath", score())
    if won then
        Score.did("won_last_breath")
    end
    return {
        title = if won then "You can breathe" elseif choked then "Out of breath" else "Not this time",
        line = if won then "The wind has turned" else "The bad air is still there",
        stats = {
            { "Score", score() },
            { "Pockets reached", string.format("%d of %d", reached, cfg.breath_pockets) },
            { "Air tanks", tanks },
            { "Your kills", Score.kills },
            { "People lost", Zombies.stats.killed },
            { "You lasted", Score.time() },
        },
        best = tostring(best),
        new_best = beaten,
    }
end

-- The haze: one see-through sheet over everything, thicker as you run out.
if kit ~= nil then
    kit.hud(function()
        if not running() or inside or cfg.breath_haze == 0 or kit.busy() then
            return
        end
        local short = 1 - breath / cfg.breath_seconds
        local thick = (0.12 + 0.4 * short * short) * cfg.breath_haze / 100
        kit.draw.rect(0, 0, kit.draw.width(), 1080, { Look.BREATH_DEEP[1], Look.BREATH_DEEP[2], Look.BREATH_DEEP[3], thick })
    end)
end

-- What the test runs can jump to; see core/trial.luau.
local going_to: Pocket? = nil

local function leave_with(seconds: number): (string, number) -> boolean
    return function(player, try)
        local p = pocket
        if try == 1 and p ~= nil and inside then
            p.closes = Game.now -- or you would breathe in again
        end
        breath = seconds
        return not inside
    end
end

Mode.trial = {
    settings = { breath_distance = 120, breath_further = 10, breath_pockets = 4, breath_seconds = 45, breath_open = 20 },
    steps = {
        {
            name = "The next pocket of fresh air",
            run = function(player, try)
                local p = pocket
                if try == 1 then
                    going_to = nil
                end
                if p == nil then
                    return false
                elseif p.closes == nil and going_to ~= p then
                    going_to = p
                    Travel.to(player, p.x, p.y, p.z)
                elseif p.closes ~= nil then
                    if going_to == p then
                        return true
                    end
                    p.closes = Game.now
                end
                return false
            end,
        },
        { name = "Nearly out of breath", run = leave_with(12) },
        { name = "Out of breath", run = leave_with(0) },
    },
    win = function()
        reached = cfg.breath_pockets
        won = true
        Outbreak.finish("The wind turns and blows the bad air out to sea. You made it")
    end,
    lose = function(player)
        choked = true
        Outbreak.finish(string.format("You ran out of breath. You made it to %d of %d", reached, cfg.breath_pockets))
        Game.knock_over(player, DOWN_MS)
    end,
}

return Mode
end

parts["base/kept"] = function()
return require("@/core/joined_holdout")("base/kept")
end

parts["base/rooms"] = function()
return require("@/core/joined_holdout")("base/rooms")
end

parts["base/folk"] = function()
return require("@/core/joined_holdout")("base/folk")
end

parts["base/days"] = function()
return require("@/core/joined_holdout")("base/days")
end

parts["base/walls"] = function()
return require("@/core/joined_holdout")("base/walls")
end

parts["base/crew"] = function()
return require("@/core/joined_holdout")("base/crew")
end

parts["base/places"] = function()
return require("@/core/joined_holdout")("base/places")
end

parts["base/guide"] = function()
return require("@/core/joined_holdout")("base/guide")
end

parts["base/hints"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: one line at the bottom of the screen that says what the "Do it" key does where you stand, with a picture of the
-- key or of the D-pad. modes/holdout.luau says what it is.

local Events = require("@/core/events")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Settings = require("@/core/settings")
local Stage = require("@/ui/stage")
local UseKey = require("@/core/joined_2")("core/use_key")

local SIZE, SMALL = 28, 21
local HIGH, PAD = 58, 16
local BOTTOM = 200 -- from the bottom of the screen

Settings.switch({ tab = "Holdout", key = "holdout_hints", label = "What the key does here", help = "At the bottom of the screen.", default = true })

local OwnPrompt = require("@/core/joined_rare")("core/own_prompt")

local Hints = {}

local kit = Host.screens
local hint: any = nil

-- `now` has the words in `text`, and in `key` whether the key does it. More about it in `more`, and in `prompt` where the
-- game's own prompt for it goes. Nil: nothing to say.
function Hints.set(now: any)
    hint = now
end

function Hints.now(): any
    return if Settings.values.holdout_hints then hint else nil
end

Events.on("tick", function()
    if hint ~= nil and hint.prompt ~= nil then
        OwnPrompt.offer(hint.prompt)
    end
end)

if kit ~= nil then
    Stage.hud(function()
        local h = Hints.now()
        if h == nil or kit.busy() or Host.phone_is_out() then
            return
        end
        local draw = kit.draw
        local name = UseKey.name()
        local picture = UseKey.on_pad() and Settings.values.pad_picture
        local key_w = if not h.key then 0 elseif picture then HIGH - 12 else draw.measure(name, SIZE, "heavy") + 24
        local wide = draw.measure(h.text, SIZE, "bold") + key_w + PAD * (if h.key then 3 else 2)
        local x, y = (draw.width() - wide) / 2, 1080 - BOTTOM
        local covered = h.prompt ~= nil and OwnPrompt.covers("here") -- the game's own is there instead
        if not covered then
            draw.rect(x, y, wide, HIGH, Look.INK)
        end
        if covered then
            y -= HIGH + 4
        elseif h.key and picture then
            UseKey.picture(name, Host.box, x + PAD - 4, y + 6, HIGH - 12, Look.INK, Look.CREAM, Look.YELLOW)
        elseif h.key then
            draw.rect(x + PAD - 4, y + 9, key_w, HIGH - 18, Look.YELLOW)
            draw.text(name, x + PAD - 4 + key_w / 2, y + 13, { size = SIZE, face = "heavy", color = Look.INK, align = "center" })
        end
        if not covered then
            draw.text(h.text, x + wide - PAD, y + 13, { size = SIZE, face = "bold", color = Look.CREAM, align = "right" })
        end
        if h.more ~= nil then
            local more = draw.measure(h.more, SMALL, "bold") + 24
            draw.rect((draw.width() - more) / 2, y + HIGH + 4, more, 34, Look.INK)
            draw.text(h.more, draw.width() / 2, y + HIGH + 8, { size = SMALL, face = "bold", color = Look.YELLOW, align = "center" })
        end
    end)
end

return Hints
end

parts["modes/holdout_rows"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout's settings. The mode itself is big, and is read when it starts; see modes/holdout.luau.

require("@/core/joined_quests")("quests/boards")
require("@/core/joined")("core/companion")
require("@/core/joined_base")("ui/cue")
require("@/core/events")
require("@/core/joined")("core/fresh_air")
require("@/core/game")
require("@/core/joined")("core/gear")
require("@/core/joined")("core/goal")
require("@/core/joined_base")("base/hints")
require("@/host")
require("@/core/joined_screens")("ui/look")
require("@/ui/notices")
require("@/core/joined_2")("core/objects")
require("@/core/joined_2")("core/outbreak")
require("@/core/joined_2")("core/planks")
require("@/core/joined_screens")("ui/puffs")
require("@/core/joined_2")("core/route")
require("@/core/joined_2")("core/score")
require("@/core/settings")
require("@/core/joined_screens")("ui/shop")
require("@/core/joined_2")("core/spots")
require("@/ui/stage")
require("@/core/joined_2")("core/stores")
require("@/core/joined_2")("core/travel")
require("@/core/joined_2")("core/use_key")
require("@/core/joined_2")("core/wave")
require("@/core/zombies")

local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/settings")

local TAKE_ME, SHOW_ME, MY_OWN = "Take me there", "Show the way", "I'll pick my own"
local CLOSE_MARKS, ALL_MARKS = "What is close", "Everything"
local EASY, NORMAL, HARD = "Relaxed", "Normal", "Rough"

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = "Holdout", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

Settings.choice({ tab = "Holdout", key = "holdout_way", label = "Getting to your base", help = "The first time, this is about the closest store that you can walk into.", default = TAKE_ME, options = { TAKE_ME, SHOW_ME, MY_OWN } })
Settings.choice({ tab = "Holdout", key = "holdout_level", label = "How rough", help = "How many come at night and how much they take. Change it whenever you like.", default = NORMAL, options = { EASY, NORMAL, HARD } })
number("holdout_day", "A day lasts", "Time to go out. You can start the night early at the stash.", " s", 420, 60, 1800, 30, { 240, 420, 600, 900 })
number("holdout_night", "A night lasts", "At most. It is over once all of them are dead.", " s", 150, 30, 600, 10, { 90, 150, 240, 360 })
number("holdout_zombies", "Zombies", "", "%", 100, 25, 300, 25, { 50, 100, 150, 200 })
number("holdout_back", "Day left when you come back", "At least this much.", " s", 180, 30, 600, 30, { 60, 120, 180, 300 })
Settings.switch({ tab = "Holdout", key = "holdout_explain", label = "Explain what to do", help = "", default = true })
Settings.switch({ tab = "Holdout", key = "holdout_blade", label = "A machete to start with", help = "You get one if you have none. It stays yours.", default = true })
number("holdout_boards", "A board holds for", "Against one zombie. A workbench makes them stronger.", " s", 30, 3, 120, 1, { 15, 30, 45, 60 })
number("holdout_carry", "Bags you can carry", "Somebody who comes along carries one more.", "", 2, 1, 6, 1, { 1, 2, 3, 6 })
number("holdout_bag", "In each bag", "", "", 4, 1, 10, 1, { 2, 4, 6, 8 })
number("holdout_folk", "Most people", "How many can live with you, if there are beds.", "", 6, 0, 10, 1, { 2, 4, 6, 10 })
Settings.choice({ tab = "Holdout", key = "holdout_marks", label = "Marks on the map", help = "Home and what you picked are always there.", default = CLOSE_MARKS, options = { CLOSE_MARKS, ALL_MARKS } })
Settings.switch({ tab = "Holdout", key = "holdout_shoppers", label = "Passers-by in your base", help = "Off, nobody new walks in while you are home.", default = false })
number("holdout_seen", "People you see there", "Fewer is easier on the game. The others still help.", "", 3, 0, 6, 1, { 0, 2, 3, 6 })
Settings.switch({ tab = "Holdout", key = "holdout_die", label = "People can die", help = "Off, they only get hurt, and the sick get better by themselves.", default = true })
number("holdout_germs", "Germs in a bite", "At 100 you have a fever and lose health until you take meds. 0 is off.", "", 5, 0, 50, 5, { 0, 5, 10, 20 })
number("holdout_bite", "Bites hurt", "Compared with the other modes. How rough it is changes this too.", "%", 60, 0, 200, 10, { 30, 60, 100, 150 })
number("holdout_first", "Bites before you have a base", "Compared with later. Below 100 they also come one at a time.", "%", 40, 0, 200, 10, { 20, 40, 70, 100 })
number("holdout_rest", "Rest between holds", "How long nothing can grab you after one let go.", " s", 9, 1, 30, 1, { 4, 9, 14, 20 })
Settings.switch({ tab = "Holdout", key = "holdout_mercy", label = "A break when badly hurt", help = "No new ones come while you have little health left.", default = true })
Settings.switch({ tab = "Holdout", key = "holdout_stale", label = "Stale air", help = "Boarded up tight with no fan, the air goes bad and makes zombies stronger.", default = true })
number("holdout_tanks", "Tanks in a chapter", "Big tanks of bad air to shut off. From the next chapter on.", "", 3, 1, 6, 1, { 1, 2, 3, 5 })
Settings.switch({ tab = "Holdout", key = "holdout_away", label = "Attacks while you are out", help = "Off, nothing happens to the base in a night that you are not there.", default = true })

Settings.action({
    tab = "Holdout",
    key = "holdout_over",
    label = "Start over",
    help = "Forgets your base for good. Press it twice.",
    run = function()
        Outbreak.called("Holdout").start_over()
    end,
})

return {
    trial = true, -- it has a test run
    open = function(): any
        return require("@/core/joined_base")("modes/holdout")
    end,
}
end

parts["modes/holdout"] = function()
return require("@/core/joined_holdout")("modes/holdout")
end

parts["trial_checks"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The questions of the guided test, in the order they are asked. The ones about each zombie come first and are
-- made in modes/testing.luau.
--
--   group  what it is about; one of them can be tested by itself
--   mode   the mode to be in, or nil when it does not matter (optional)
--   stage  a step of that mode, "Win it" or "Lose it"; none is from the start (optional)
--   ask    a question where yes means that it works, short enough for three lines

return {
    { group = "Outbreak", mode = "Outbreak", stage = "Zombies around you", ask = "Did a few people turn, with purple breath, silly hats and a colored circle on the ground?" },
    { group = "Outbreak", mode = "Outbreak", ask = "Do the zombies grab people and bite them, with no guns and no punching?" },
    { group = "Outbreak", mode = "Outbreak", ask = "Shoot one in the body, then in the head. Does the first only slow it and the second kill it?" },
    { group = "Outbreak", mode = "Outbreak", ask = "Is the outbreak on your map, with a circle around it?" },
    { group = "Outbreak", mode = "Outbreak", stage = "One of them evolves", ask = "Did one of them turn into one of our characters?" },
    { group = "Outbreak", mode = "Outbreak", stage = "Win it", ask = "Did they all drop, and does a big card say City saved?" },
    { group = "Outbreak", mode = "Outbreak", stage = "Lose it", ask = "Is there a big scorecard that says City lost?" },

    { group = "Rounds", mode = "Rounds", stage = "Round 1", ask = "Do zombies come at you from all sides, and do you get points for killing them?" },
    { group = "Rounds", mode = "Rounds", stage = "Bob's shop, with 10,000 points", ask = "Is Bob on your map in his yellow raincoat, and does his shop open when you walk up to him?" },
    { group = "Rounds", mode = "Rounds", ask = "Buy a weapon, a water and some food. Do you get all three?" },
    { group = "Rounds", mode = "Rounds", stage = "The power-up cans", ask = "Are there five colored cans, and does each one work?" },
    { group = "Rounds", mode = "Rounds", stage = "The Vice Breeze machine, with 10,000 points", ask = "Is there a machine with purple smoke on your map, and does something fall out when you put points in?" },
    { group = "Rounds", mode = "Rounds", stage = "Round 10", ask = "Are there clearly more of them now, tougher and with evolved ones?" },
    { group = "Rounds", mode = "Rounds", stage = "The last round before the win", ask = "Kill the last one. Does it say YOU WIN, and ask if you want to play on?" },
    { group = "Rounds", mode = "Rounds", stage = "Lose it", ask = "Is there a big scorecard that says Round 10?" },

    { group = "Swarm", mode = "Swarm", stage = "The rush", ask = "Do a lot of them run at you at once, and do more keep coming?" },
    { group = "Swarm", mode = "Swarm", stage = "3 minutes", ask = "Does it say 3 MINUTES, and are there more of them now?" },
    { group = "Swarm", mode = "Swarm", stage = "Lose it", ask = "Is there a big scorecard that says how long you lasted?" },

    { group = "Play as the zombie", mode = "Play as the zombie", ask = "Walk up to somebody and bite them. Does it work, and does it give you air?" },
    { group = "Play as the zombie", mode = "Play as the zombie", ask = "Do the people you bite turn, and hunt others for you?" },
    { group = "Play as the zombie", mode = "Play as the zombie", stage = "You evolve", ask = "Did you evolve, and does the key for your power do something?" },
    { group = "Play as the zombie", mode = "Play as the zombie", stage = "Nearly out of air", ask = "Is there a warning, and a can on your map that gives you air?" },
    { group = "Play as the zombie", mode = "Play as the zombie", stage = "One bite from winning", ask = "Bite somebody. Does it say YOU WIN, and ask if you want to play on?" },
    { group = "Play as the zombie", mode = "Play as the zombie", stage = "Lose it", ask = "Did you fall over? Does a big card say The air got you?" },

    { group = "Scavenger hunt", mode = "Scavenger hunt", stage = "The next clue", ask = "You are close to a clue. Can you find it, and does it tell you which way to go?" },
    { group = "Scavenger hunt", mode = "Scavenger hunt", stage = "The next clue", ask = "The next clue. Can you do this one too?" },
    { group = "Scavenger hunt", mode = "Scavenger hunt", stage = "The next clue", ask = "One more clue. Does the circle on the map get smaller?" },
    { group = "Scavenger hunt", mode = "Scavenger hunt", stage = "Patient Zero", ask = "Is Patient Zero here? Hit him. Does he grow, and do the others rush you?" },
    { group = "Scavenger hunt", mode = "Scavenger hunt", stage = "Patient Zero, nearly dead", ask = "Kill him now. Do all the others drop, with a card that says City saved?" },

    { group = "Last Breath", mode = "Last Breath", ask = "Is the air purple, and is there a pocket of fresh air on your map?" },
    { group = "Last Breath", mode = "Last Breath", stage = "The next pocket of fresh air", ask = "You are in the pocket. Do you breathe in again, and is the purple gone in here?" },
    { group = "Last Breath", mode = "Last Breath", stage = "Out of breath", ask = "Do you slowly lose health?" },
    { group = "Last Breath", mode = "Last Breath", stage = "Win it", ask = "Is there a scorecard that says You can breathe?" },
    { group = "Last Breath", mode = "Last Breath", stage = "Lose it", ask = "Did you fall over without dying, with a card that says Out of breath?" },

    { group = "Escort", mode = "Escort", stage = "Find the scientist", ask = "Is Dr. Gale Force here, and does he follow you and talk?" },
    { group = "Escort", mode = "Escort", stage = "Find the scientist", ask = "Get in a car. Does he get in with you, and out again?" },
    { group = "Escort", mode = "Escort", stage = "The next ingredient", ask = "An ingredient is close. Can you get it, with him next to you?" },
    { group = "Escort", mode = "Escort", stage = "The next ingredient", ask = "The next ingredient. Can you get this one too?" },
    { group = "Escort", mode = "Escort", stage = "Hold the lab", ask = "Does he mix the cure while zombies come for you both?" },
    { group = "Escort", mode = "Escort", stage = "Pick an ending", ask = "Is there a list of three endings to pick from? Close it to answer." },
    { group = "Escort", mode = "Escort", stage = "Ending: the roof", ask = "Are you both on a roof, or on the street in front of the lab, with a tank that sprays?" },
    { group = "Escort", mode = "Escort", stage = "Ending: the crop duster", ask = "Get in the plane. Are you in the air, and does it spray a circle when you fly low? It is fine to skip this one." },
    { group = "Escort", mode = "Escort", stage = "Ending: the factory", ask = "Are you at the factory, with zombies to clear?" },
    { group = "Escort", mode = "Escort", stage = "Win it", ask = "Is there a scorecard that says City cured?" },

    { group = "Clean-Up Crew", mode = "Clean-Up Crew", stage = "The van", ask = "Get in the van. Is there a big fan, or a row of fans, on its roof?" },
    { group = "Clean-Up Crew", mode = "Clean-Up Crew", stage = "The closest outbreak", ask = "Drive at the zombies. Does the fan blow them away, and does the horn send them flying?" },
    { group = "Clean-Up Crew", mode = "Clean-Up Crew", stage = "This outbreak is cleared", ask = "Did it say that the outbreak is blown out, and is there another one on your map?" },
    { group = "Clean-Up Crew", mode = "Clean-Up Crew", stage = "Win it", ask = "Is there a scorecard that says Spotless?" },

    { group = "Safehouse", mode = "Safehouse", stage = "The closest store", ask = "Can you go into this store? Go in now if you can." },
    { group = "Safehouse", mode = "Safehouse", stage = "Day, with 8 boards", ask = "Face a door or window and press {do it}. Do planks go up across it?" },
    { group = "Safehouse", mode = "Safehouse", stage = "Night", ask = "Is it dark, and do zombies stop at your boards and break them?" },
    { group = "Safehouse", mode = "Safehouse", stage = "Stale air", ask = "Is there a warning about stale air, with purple puffs around you?" },
    { group = "Safehouse", mode = "Safehouse", stage = "Morning", ask = "Is it light again, with all the zombies gone and new boards on your map?" },
    { group = "Safehouse", mode = "Safehouse", stage = "Win it", ask = "Is there a scorecard that says Still standing, and are the boards gone?" },

    { group = "Holdout", mode = "Holdout", stage = "A base with a full stash", ask = "Is there a crate for the stash, a white mark for home on your map, and a card that says Day 1?" },
    { group = "Holdout", mode = "Holdout", stage = "A base with a full stash", ask = "Look at the crate and press {do it}. Can you buy a room, put it down and see it standing there?" },
    { group = "Holdout", mode = "Holdout", stage = "A base with a full stash", ask = "Turn to a door or window and press {do it}. Do boards go up?" },
    { group = "Holdout", mode = "Holdout", stage = "Three people move in", ask = "Are there people in your base after a few seconds?" },
    { group = "Holdout", mode = "Holdout", stage = "Night", ask = "Do they come for the base? Do your people shoot, and does it say DAY 2 once all are dead?" },
    { group = "Holdout", mode = "Holdout", stage = "At an infested place", ask = "Is there a barrel with purple smoke? Take some down: does the number on the card go down?" },
    { group = "Holdout", mode = "Holdout", stage = "At a tank", ask = "Is there a big tank with purple smoke, and a big one at the end?" },
    { group = "Holdout", mode = "Holdout", stage = "Win it", ask = "Is there a big card that says The air is yours?" },
    { group = "Holdout", mode = "Holdout", stage = "Lose it", ask = "Is there a big card that says Dragged home?" },

    { group = "Last Bus Out", mode = "Last Bus Out", stage = "The bus", ask = "Is there a bus? Get in and drive. Does it go?" },
    { group = "Last Bus Out", mode = "Last Bus Out", stage = "The next stop", ask = "Wait here. Do people walk to the bus and stand inside it?" },
    { group = "Last Bus Out", mode = "Last Bus Out", stage = "Somebody coughs", ask = "Did you hear a cough, and does {do it} open a list of who is on the bus? Close it to answer." },
    { group = "Last Bus Out", mode = "Last Bus Out", stage = "The infected one turns", ask = "Did somebody on the bus turn into a zombie?" },
    { group = "Last Bus Out", mode = "Last Bus Out", stage = "Win it", ask = "Is there a scorecard that says Last bus out?" },

    { group = "Free Roam", mode = "Free Roam", stage = "Zombie land", ask = "Are there circles of zombie land on your map, and zombies around you?" },
    { group = "Free Roam", mode = "Free Roam", stage = "One kill from clearing it", ask = "Kill one. Does it say that this place is clean, and is its circle gone?" },
    { group = "Free Roam", mode = "Free Roam", stage = "The city falls", ask = "Wait a minute. Are there fewer drivers, and does the radio send you to a place that is on your map?" },
    { group = "Free Roam", mode = "Free Roam", stage = "The last piece of land", ask = "Kill two. Does it say YOU WIN, and ask if you want to play on?" },
    { group = "Free Roam", mode = "Free Roam", stage = "Lose it", ask = "Is there a big scorecard that says City lost?" },

    { group = "Extras", ask = "Press End. Does the settings screen open and close, and can you change something?" },
    { group = "Extras", ask = "Hold PAGE DOWN. Can you fly and turn the camera, and get back with PAGE DOWN?" },
    { group = "Extras", mode = "Outbreak", stage = "Zombies around you", ask = "Open Extras, Goofy twists and switch on Big heads. Do the zombies get big heads?" },
    { group = "Extras", ask = "Does Extras, Daily challenge show a challenge for today?" },
    { group = "Extras", ask = "Did the game run smoothly during all of this?" },
}
end

parts["ui/cue"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What to do now, large in the upper middle of the screen for a few seconds, and said out loud. A cue without a
-- recording in assets/cues still shows its words.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Settings = require("@/core/settings")
local Stage = require("@/ui/stage")

local WIDE, HIGH = 620, 92
local TOP = 150 -- from the top of a screen that is 1080 high
local STAYS = 4.5 -- seconds

local Cue = {}

local kit = Host.screens
local title, help = "", ""
local until_at = -math.huge
local no_sound = false

-- `voice` is a file in assets/cues, or nil to say nothing.
function Cue.show(big: string, small: string, on_screen: boolean, voice: string?)
    if on_screen then
        title, help, until_at = big, small, Game.now + STAYS
    end
    Host.log(string.format("cue: %s %s", big, small))
    if voice ~= nil and not Host.play_sound("@/assets/cues/" .. voice .. ".wav", Settings.values.radio_volume / 100) and not no_sound then
        no_sound = true
        Host.log("cue: the voice could not play, so it is words only")
    end
end

-- With words, only when those are the ones on the screen.
function Cue.clear(big: string?)
    if big ~= nil and big ~= title then
        return
    end
    until_at = -math.huge
end

if kit ~= nil then
    local last = 0.0
    Stage.hud(function()
        local since = Game.now - last
        last = Game.now
        if Game.now >= until_at or kit.busy() then
            return
        elseif Host.phone_is_out() then -- it would lie over the phone, so it waits
            until_at += since
            return
        end
        local middle = kit.draw.width() / 2
        kit.draw.rect(middle - WIDE / 2, TOP, WIDE, HIGH, Look.INK)
        kit.draw.text(title, middle, TOP + 8, { size = 38, face = "heavy", color = Look.YELLOW, align = "center" })
        kit.draw.text(help, middle, TOP + 54, { size = 24, face = "bold", color = Look.CREAM, align = "center" })
    end)
else
    Events.on("draw", function()
        if Game.now < until_at then
            Host.box(24, 120, 640, 42, Look.INK, 8)
            Host.text(38, 129, title .. " " .. help, Look.YELLOW, 22)
        end
    end)
end

return Cue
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
