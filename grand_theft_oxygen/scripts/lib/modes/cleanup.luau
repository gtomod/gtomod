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
        Sounds.at("gust.wav", vehicle)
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
