-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The Holdout mode, and four more modes, in one file, because VISE takes 256 files at most.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["roam/far"] = function()
-- Take Back Leonida for a friend who is too far off to share the host's city. Their own game makes the zombies there, in the land
-- that the host tells them about, and tells the host what they clear. The map of who holds what is always the host's.
--
-- As events, which arrive once and in order:
--   host to a friend  "fland <kills to clear> <zombies> <air is good for them, 0 or 1> <x> <y> <radius>;...", "fland -" when it is over
--   a friend to host  "fclear <x> <y>", "fbite <x> <y>", in metres

local City = require("@/core/shared_city")("core/shared_city")
local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Score = require("@/core/joined_2")("core/score")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local Far = {}
Far.SEES = 400.0 -- metres around a friend from which they hear of land
Far.MOST = 12 -- circles
Far.TRUSTS = 250.0 -- metres between where a friend is and what they say they did
Far.on_clear = nil :: ((number, number, number) -> ())?
Far.on_bite = nil :: ((number, number, number) -> ())?

local AGAIN_EVERY = 5.0 -- seconds: the same once more, so that the friend knows that it still holds
local EVERY = 1.0
local OLD = 15.0 -- seconds without a word, and it is over
local LEAVES = 20.0 -- seconds outside zombie land
local JUST_OUTSIDE = 40.0 -- metres at which a kill still counts
local COMES_EVERY = 1.5
local LEFT_BEHIND = 130.0
local REST = 60.0 -- seconds after you have ended it yourself
local MORE = 40.0 -- metres: as in core/shared_city, where somebody who is in keeps in for so much longer

-- The host's side -------------------------------------------------------------------------------------------

local said: { [number]: { text: string, at: number, next: number } } = {}

function Far.is_apart(away: number): boolean
    return not City.on or away > City.reach + MORE
end

function Far.tell(slot: number, apart: boolean, circles: { any }, clear: number, zombies: number, air: boolean)
    local was = said[slot]
    if was ~= nil and Game.now < was.next or was == nil and not apart then
        return
    end
    local text = "fland -"
    if apart then
        local words = {}
        for _, c in circles do
            table.insert(words, string.format("%.0f %.0f %.0f", c.x, c.y, c.r))
        end
        text = string.format("fland %d %d %d %s", clear, zombies, if air then 1 else 0, table.concat(words, ";"))
    end
    if was == nil or was.text ~= text or Game.now - was.at >= AGAIN_EVERY and apart then
        Coop.tell(slot, text)
        said[slot] = { text = text, at = Game.now, next = Game.now + EVERY }
    else
        was.next = Game.now + EVERY
    end
end

function Far.over()
    for slot in said do
        Coop.tell(slot, "fland -")
    end
    table.clear(said)
end

-- The friend's side -----------------------------------------------------------------------------------------

type Circle = { x: number, y: number, r: number }
local land: { Circle } = {}
local heard_at = -math.huge
local clear_at, most = 8, 8
local kills, inside, in_at, rests_until = 0, false, 0.0, 0.0
local plays = false
local next_look = 0.0

local rules: { [string]: any } = { limit_on = false, police_come = false, lose_radius = LEFT_BEHIND }
local NAME = "On your own"
local Mode: any = { silent = true, finder = true, apart = true, rules = rules }

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode
end

local function edge(x: number, y: number): number
    local best = math.huge
    for _, c in land do
        best = math.min(best, math.sqrt((c.x - x) ^ 2 + (c.y - y) ^ 2) - c.r)
    end
    return best
end

function Mode.start()
    kills, in_at = 0, Game.now
    Wave.reset()
    Notices.say(string.format("This is zombie land. Kill %d of them to clear it for all of you", clear_at))
end
function Mode.thought(player: string)
    if Game.dead(player) then
        Outbreak.finish("They got you. That place is still theirs", true)
    elseif inside then
        Wave.tick(player, math.min(most, Zombies.limit), COMES_EVERY)
    elseif Game.now - in_at > LEAVES then
        plays = false
        Outbreak.finish("You have left zombie land", true)
    end
end
function Mode.stop()
    Wave.reset()
end
function Mode.status(): string
    return "Clearing zombie land for your friends, too"
end
function Mode.card(): any
    return { title = "Take Back Leonida", stats = { { "Kills to clear it", if inside then math.max(0, clear_at - kills) else "-" }, { "Zombies here", #Zombies.list }, { "Your kills", Score.kills } } }
end
Outbreak.add(NAME, Mode)

Coop.on("event", function(slot: number, text: string)
    if Coop.state == "hosting" then
        local what, x, y = string.match(text, "^f(%l+) (%-?%d+) (%-?%d+)$")
        local fn = if what == "clear" then Far.on_clear elseif what == "bite" then Far.on_bite else nil
        if fn ~= nil then
            Host.log(string.format("far: slot %d, %s at %s %s", slot, what :: string, x :: string, y :: string))
            fn(slot, tonumber(x) :: number, tonumber(y) :: number)
        end
        return
    elseif slot ~= 0 or Coop.state ~= "guest" or string.sub(text, 1, 6) ~= "fland " then
        return
    end
    local clears, zombies, air, places = string.match(text, "^fland (%d+) (%d+) ([01]) (.*)$")
    table.clear(land)
    heard_at = -math.huge
    if clears ~= nil then
        heard_at = Game.now
        clear_at, most = math.clamp(tonumber(clears) :: number, 1, 200), math.clamp(tonumber(zombies) :: number, 1, 150)
        rules.air_seconds = if air == "1" then math.huge else nil
        rules.max_zombies = if most > require("@/core/joined_base")("core/settings").values.max_zombies then most else nil
        for x, y, r in string.gmatch(places :: string, "(%-?%d+) (%-?%d+) (%d+)") do
            if #land < Far.MOST then
                table.insert(land, { x = tonumber(x) :: number, y = tonumber(y) :: number, r = tonumber(r) :: number })
            end
        end
    end
end)

Events.on("killed", function(z)
    local x, y = nil, 0.0
    if running() and not z.remote then
        x, y = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    end
    if x == nil or edge(x, y) > JUST_OUTSIDE then
        return
    end
    kills += 1
    if kills < clear_at then
        return
    end
    kills = 0
    local cx, cy, away = x, y, math.huge
    for _, c in land do -- just outside, it is the closest one
        local d = math.sqrt((c.x - x) ^ 2 + (c.y - y) ^ 2) - c.r
        if d < away then
            cx, cy, away = c.x, c.y, d
        end
    end
    if away < 0 then
        cx, cy = x, y
    end
    Coop.tell(0, string.format("fclear %.0f %.0f", cx, cy))
    for i = #land, 1, -1 do -- the host's word on it follows
        if (land[i].x - cx) ^ 2 + (land[i].y - cy) ^ 2 < land[i].r ^ 2 then
            table.remove(land, i)
        end
    end
end)
Events.on("bitten", function(_, victim)
    if running() and Game.exists(victim) then
        local x, y = Game.position(victim)
        if x ~= nil then
            Coop.tell(0, string.format("fbite %.0f %.0f", x, y))
        end
    end
end)

Events.on("tick", function()
    if Coop.state ~= "guest" and not plays or Game.now < next_look then
        return
    end
    next_look = Game.now + 0.5
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y = nil, 0.0
    if Game.exists(player) then
        x, y = Game.position(player)
    end
    if plays and not running() then
        plays = false -- it ended without us: the start key, or you went down
        rests_until = Game.now + REST
    end
    local holds = x ~= nil and Coop.state == "guest" and Game.now - heard_at < OLD and City.apart(x, y)
    inside = holds and edge(x :: number, y) < 0
    if inside then
        in_at = Game.now
    end
    if plays and not holds then
        plays = false
        Outbreak.finish("You are back with the others", true)
    elseif not plays and inside and Outbreak.phase == "off" and Game.now >= rests_until and not Game.dead(player) and not (Zombies.on_quest ~= nil and Zombies.on_quest()) then
        plays = true
        Outbreak.play(NAME)
        next_look = Game.now + 1.0 -- it starts on the next frame
    end
end)
Coop.on("over", function()
    table.clear(land)
    heard_at = -math.huge
    table.clear(said)
end)

return Far
end

parts["modes/cleanup"] = function()
-- Clean-Up Crew: you drive a van with a giant fan on its nose. Outbreaks pop up around town and grow by
-- themselves; blow each one out before it is big enough to spread.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Objects = require("@/core/joined_2")("core/objects")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Ride = require("@/core/joined_2")("core/ride")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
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

Settings.switch({ tab = "Clean-Up Crew", key = "crew_aside", label = "Van stands beside the road", help = "Off: at the side of the road, but on it.", default = true })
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
        if vx ~= nil and cfg.crew_aside then
            local bx, by, bz = Spots.beside_road(vx, vy, vz, heading)
            Host.log(if bx ~= nil then string.format("the van goes %.0f m off that, beside the road", Game.distance(bx, by, 0, vx, vy, 0)) else "no room beside the road, so the van stands at its side")
            if bx ~= nil then
                vx, vy, vz = bx, by, bz
            end
        end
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
local function in_front(vehicle: string?, reach: number, from_friend: any?): ({ any }, number, number, number, number, number)
    local x, y, z, fx, fy
    if from_friend ~= nil then
        x, y, z, fx, fy = from_friend.x, from_friend.y, from_friend.z, -math.sin(from_friend.heading), math.cos(from_friend.heading)
    else
        x, y, z = Game.position(vehicle :: string)
        fx, fy = Game.call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", vehicle)
    end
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

-- Each friend has a fan of their own in the hand: one gust, and then it has to rest as the van's does.
Mode.job = "Press {key} for a gust from your own fan. On foot or in the van, it blows them away in front of you"
local friend_gust: { [number]: number } = {}
function Mode.friend_does(m: any)
    local Roles = require("@/core/shared_city")("core/roles")
    local rest = (friend_gust[m.slot] or 0) - Game.now
    if rest > 0 and rest <= cfg.crew_gust then
        Roles.say(m.slot, string.format("Your fan is back in %d s", math.ceil(rest)))
        return
    end
    friend_gust[m.slot] = Game.now + cfg.crew_gust
    local thrown = in_front(nil, cfg.crew_reach, m)
    for _, h in thrown do
        h.zombie.breathed += GUST_AIR
        blown[h.zombie] = Game.now
        Throws.throw(h.zombie.ped, h.dx * GUST_PUSH, h.dy * GUST_PUSH, GUST_UP)
    end
    if m.ped ~= nil then
        Sounds.at("gust", m.ped)
    end
    Roles.gust(m)
    Roles.say(m.slot, if #thrown > 0 then string.format("Gust! %d sent flying", #thrown) else "Nobody in front of you")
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
                Notices.warn(string.format("An outbreak got too big and spread. %d more and the city is lost", cfg.crew_lives + 1 - spread))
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
-- Safehouse: pick a building, board it up by day and hold it at night. Boards keep zombies out, but they keep
-- the fresh air out too, and stale air makes zombies stronger. Sealed tight is not safe.
--
-- Most buildings of the game have no inside. So you are taken to the closest store that has one, and once you are in, it
-- is your house. A spot outside is only a camp: nothing to seal, and no bonus for it.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Objects = require("@/core/joined_2")("core/objects")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Pickups = require("@/core/joined_2")("core/pickups")
local Planks = require("@/core/joined_2")("core/planks")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Route = require("@/core/joined_2")("core/route")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Stage = require("@/core/joined_base")("ui/stage")
local Stores = require("@/core/joined_2")("core/stores")
local Travel = require("@/core/joined_2")("core/travel")
local UseKey = require("@/core/joined_2")("core/use_key")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local Pounding = require("@/core/joined_rare")("core/pounding")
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
number("house_strength", "A board holds for", "Against one zombie. Two break it twice as fast. Holdout has stronger ones.", " s", 15, 3, 120, 1, { 8, 15, 30, 60 })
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

local for_friend: any = nil -- the one who is doing it now
local function tell(text: string)
    if for_friend ~= nil then
        require("@/core/shared_city")("core/roles").say(for_friend.slot, text)
    else
        Notices.say(text)
    end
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
            tell("Taken down. Fresh air comes in, and so can they")
            return
        end
    end
    if Game.in_vehicle(player) or Game.distance(x, y, 0, home.x, home.y, 0) > SEALS_WITHIN then
        tell("Too far from your safehouse")
        return
    elseif spare <= 0 then
        tell("No boards left. By day there are some on your map")
        return
    end
    local bx, by = x + fx * AHEAD, y + fy * AHEAD
    for _, board in boards do
        if Game.distance(bx, by, z, board.x, board.y, board.z) < APART then
            tell("That one is boarded up already")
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
        tell("This game has nothing to board it up with")
        return
    end
    spare -= 1
    put_up += 1
    table.insert(boards, { x = bx, y = by, z = z, heading = heading, holds = cfg.house_strength, object = if model ~= nil then Objects.create(model, bx, by, z) else nil, planks = planks })
    if model ~= nil then
        Host.log("safehouse: boarded up with " .. model)
    end
    Events.fire("gain", "Boarded up")
    if for_friend ~= nil then
        tell(string.format("Boarded up. %d left", spare))
    end
end

-- Friends share your boards, and the night passes too while one of them is at home.
Mode.job = "Find boards by day. Stand at a door or window and press {key} to board it up, or to take a board down"
function Mode.friend_does(m: any)
    if part == "choosing" or house == nil then
        require("@/core/shared_city")("core/roles").say(m.slot, "The host picks the place first")
    elseif m.ped ~= nil then
        for_friend = m
        local ok, problem = pcall(use, m.ped)
        for_friend = nil
        assert(ok, problem)
    end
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
    local us = { { x = px, y = py } }
    for _, m in require("@/core/shared_city")("core/roles").others() do
        table.insert(us, m)
    end
    for _, zombie in Zombies.list do
        local x, y, z = nil, 0.0, 0.0
        if Game.exists(zombie.ped) and not Game.dead(zombie.ped) then
            x, y, z = Game.position(zombie.ped)
        end
        if x == nil then
            continue
        end
        local px, py, yours = px, py, math.huge
        for _, one in us do -- it comes for the closest of you
            local d = Game.distance(x, y, 0, one.x, one.y, 0)
            if d < yours then
                px, py, yours = one.x, one.y, d
            end
        end
        for _, board in boards do
            local away = Game.distance(x, y, z, board.x, board.y, board.z)
            if away <= STOPS_WITHIN and Game.distance(board.x, board.y, 0, px, py, 0) < yours then
                if Pounding.on() then
                    Pounding.at(zombie, board, step, x, y)
                    break
                end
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
            Notices.warn("They broke through a board")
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
        Notices.warn("The air in here is stale, and that makes them stronger. Take a board down for a while")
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
    if at_home(x, y) or require("@/core/shared_city")("core/roles").near((house :: any).x, (house :: any).y, (house :: any).z, HOUSE) ~= nil then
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
    Wave.tick(player, math.min(Zombies.crowd(many), cfg.max_zombies), 2.5)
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
    Pounding.show(boards, cfg.house_strength)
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
-- The scavenger hunt: a tougher outbreak that only stops when you find the zombie that started it. Clues lead
-- there, other ones each time. Hurt it and every zombie around comes for you. Kill it and they all drop.
--
-- hunt/clues.luau has the kinds of clue, and patient_zero.luau the zombie at the end.

local BigForm = require("@/core/joined")("core/big_form")
local Clues = require("@/core/joined_modes")("hunt/clues")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local PatientZero = require("@/core/joined_base")("patient_zero")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Stage = require("@/core/joined_base")("ui/stage")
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
        if #Zombies.list > 0 or Zombies.infect_near(player, cfg.hunt_first) > 0 then
            Outbreak.phase = "active"
        elseif Game.now > search_until - SEARCH_FOR + 3 and Game.now <= search_until then -- nobody about, so one comes
            local x, y, z = Spots.near(player, RUSH_AWAY, true)
            if x ~= nil and not Zombies.no_room() then
                Zombies.spawn(x, y, z, function() end)
            end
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

Mode.job = "Look for the clues as well. Whoever finds one finds it for all of you. Then take Patient Zero down together"

local function check_clue(player: string, at: Place)
    local clue = clues[found + 1]
    if clue == nil then
        return
    end
    local Roles = require("@/core/shared_city")("core/roles")
    local who, least = player, Game.distance(at.x, at.y, at.z, clue.x, clue.y, clue.z)
    for _, m in Roles.others() do -- whoever is closest looks for it
        local away = Game.distance(m.x, m.y, m.z, clue.x, clue.y, clue.z)
        if away < least and m.ped ~= nil then
            who, least = m.ped, away
        end
    end
    if clue.kind.tick(clue, who, least) ~= true then
        return
    end
    end_clue()
    found += 1
    show_marks()
    begin_clue()
    last_words = string.format(clue.kind.tells[math.random(#clue.kind.tells)], direction(clue, target))
    Notices.say(last_words)
    Roles.say(nil, last_words)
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
return require("@/core/shared_city")("modes/last_breath")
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

parts["base/fire"] = function()
return require("@/core/joined_holdout")("base/fire")
end

parts["base/rv"] = function()
return require("@/core/joined_holdout")("base/rv")
end

parts["base/guide"] = function()
return require("@/core/joined_holdout")("base/guide")
end

parts["base/hints"] = function()
-- Holdout: one line at the bottom of the screen that says what the "Do it" key does where you stand, with a picture of the
-- key or of the D-pad. modes/holdout.luau says what it is.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Settings = require("@/core/joined_base")("core/settings")
local Stage = require("@/core/joined_base")("ui/stage")
local UseKey = require("@/core/joined_2")("core/use_key")

local SIZE, SMALL = 28, 21
local HIGH, PAD = 58, 20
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
        if hint.kind == "stash" or hint.kind == "rv_in" then
            Game.call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, Host.hash("INPUT_ENTER"), true) -- or the same key takes you to the wheel of the RV beside it
        end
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
            require("@/core/joined_extras")("ui/keys").round(draw, x, y, wide, HIGH, HIGH / 2, { Look.INK[1], Look.INK[2], Look.INK[3], 0.8 })
        end
        if covered then
            y -= HIGH + 4
        elseif h.key and picture then
            UseKey.picture(name, Host.box, x + PAD - 4, y + 6, HIGH - 12, Look.INK, Look.CREAM, Look.YELLOW)
        elseif h.key then
            require("@/core/joined_extras")("ui/keys").round(draw, x + PAD - 4, y + 9, key_w, HIGH - 18, 9, Look.YELLOW)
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
-- Holdout's settings. The mode itself is big, and is read when it starts; see modes/holdout.luau.

require("@/core/joined_quests")("quests/boards")
require("@/core/joined")("core/companion")
require("@/core/joined_base")("ui/cue")
require("@/core/joined_base")("core/events")
require("@/core/joined")("core/fresh_air")
require("@/core/joined_base")("core/game")
require("@/core/joined")("core/gear")
require("@/core/joined")("core/goal")
require("@/core/joined_base")("base/hints")
require("@/host")
require("@/core/joined_screens")("ui/look")
require("@/core/joined_base")("ui/notices")
require("@/core/joined_2")("core/objects")
require("@/core/joined_2")("core/outbreak")
require("@/core/joined_2")("core/planks")
require("@/core/joined_screens")("ui/puffs")
require("@/core/joined_2")("core/route")
require("@/core/joined_2")("core/score")
require("@/core/joined_base")("core/settings")
require("@/core/joined_screens")("ui/shop")
require("@/core/joined_2")("core/spots")
require("@/core/joined_base")("ui/stage")
require("@/core/joined_2")("core/stores")
require("@/core/joined_2")("core/travel")
require("@/core/joined_2")("core/use_key")
require("@/core/joined_2")("core/wave")
require("@/core/zombies")

local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/joined_base")("core/settings")

local TAKE_ME, SHOW_ME, MY_OWN = "Take me there", "Show the way", "I'll pick my own"
local CLOSE_MARKS, ALL_MARKS = "What is close", "Everything"
local EASY, NORMAL, HARD = "Relaxed", "Normal", "Rough"
local DRIVERS, OTHER_SIDE, NO_YARD = "Driver's side", "Other side", "Off"
local A_BUILDING, AN_RV = "A building", "An RV"

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = if string.find(key, "^holdout_rv_") then "Camp" else "Holdout", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

Settings.choice({ tab = "Holdout", key = "holdout_way", label = "Getting to your base", help = "The first time, this is about the closest store that you can walk into.", default = TAKE_ME, options = { TAKE_ME, SHOW_ME, MY_OWN } })
Settings.choice({ tab = "Holdout", key = "holdout_home", everyday = true, label = "Your first base", help = "With the RV you can camp anywhere. You can also get one later, at the stash, and move back into a building.", default = A_BUILDING, options = { A_BUILDING, AN_RV } })
Settings.choice({ tab = "Holdout", key = "holdout_level", label = "How rough", help = "How many come at night and how much they take. Change it whenever you like.", default = NORMAL, options = { EASY, NORMAL, HARD } })
number("holdout_day", "A day lasts", "Time to go out. You can start the night early at the stash.", " s", 420, 60, 1800, 30, { 240, 420, 600, 900 })
number("holdout_night", "A night lasts", "At most. It is over once all of them are dead.", " s", 150, 30, 600, 10, { 90, 150, 240, 360 })
number("holdout_zombies", "Zombies", "", "%", 100, 25, 300, 25, { 50, 100, 150, 200 })
number("holdout_back", "Day left when you come back", "At least this much.", " s", 180, 30, 600, 30, { 60, 120, 180, 300 })
Settings.switch({ tab = "Holdout", key = "holdout_explain", label = "Explain what to do", help = "", default = true })
Settings.switch({ tab = "Holdout", key = "holdout_blade", label = "A machete to start with", help = "You get one if you have none. It stays yours.", default = true })
number("holdout_boards", "A board holds for", "Against one zombie. Strong ones, unlike in Safehouse. A workbench helps.", " s", 60, 3, 240, 1, { 15, 30, 60, 120 })
number("holdout_carry", "Bags you can carry", "Somebody who comes along carries one more.", "", 2, 1, 6, 1, { 1, 2, 3, 6 })
number("holdout_bag", "In each bag", "", "", 4, 1, 10, 1, { 2, 4, 6, 8 })
number("holdout_folk", "Most people", "How many can live with you, if there are beds.", "", 6, 0, 10, 1, { 2, 4, 6, 10 })
Settings.choice({ tab = "Holdout", key = "holdout_marks", label = "Marks on the map", help = "Home and what you picked are always there.", default = CLOSE_MARKS, options = { CLOSE_MARKS, ALL_MARKS } })
Settings.switch({ tab = "Holdout", key = "holdout_shoppers", label = "Passers-by in your base", help = "Off, nobody new walks in while you are home.", default = false })
number("holdout_seen", "People you see there", "Fewer is easier on the game. The others still help.", "", 3, 0, 6, 1, { 0, 2, 3, 6 })
Settings.switch({ tab = "Holdout", key = "holdout_die", label = "People can die", help = "Off, they only get hurt, and the sick get better by themselves.", default = true })
number("holdout_germs", "Germs in a bite", "Only without the infection meter. At 100 you have a fever until you take meds.", "", 5, 0, 50, 5, { 0, 5, 10, 20 })
number("holdout_heals", "Infection heals", "A minute, while nothing gets at you. From 60% on it takes meds.", "%", 15, 0, 60, 5, { 0, 5, 15, 30 })
number("holdout_bite", "Bites hurt", "Compared with the other modes. How rough it is changes this too.", "%", 60, 0, 200, 10, { 30, 60, 100, 150 })
number("holdout_first", "Bites before you have a base", "Compared with later. Below 100 they also come one at a time.", "%", 40, 0, 200, 10, { 20, 40, 70, 100 })
number("holdout_rest", "Rest between holds", "How long nothing can grab you after one let go.", " s", 9, 1, 30, 1, { 4, 9, 14, 20 })
number("holdout_rv_price", "Price of an RV", "In cred, on the list at your stash.", "", 250, 0, 1000, 50, { 0, 100, 250, 500 })
number("holdout_rv_km", "RV: km for 1 fuel", "Without fuel it runs on food, and then on nerves. 0 is free.", " km", 2, 0, 20, 1, { 0, 1, 2, 5 })
Settings.choice({ tab = "Camp", key = "holdout_yard", label = "Fenced yard at the RV", help = "", default = DRIVERS, options = { DRIVERS, OTHER_SIDE, NO_YARD } })
Settings.choice({ tab = "Camp", key = "holdout_yard_size", label = "Size of the yard", help = "From your next camp on. Wide has nearly 3 times the room of Small, and needs a more open place.", default = "Wide", options = { "Wide", "Medium", "Small" } })
Settings.choice({ tab = "Camp", key = "holdout_gap", label = "Gap in the RV's fence", help = "", default = "Tin", options = { "Tin", "Boards" } })
number("holdout_rv_peace", "RV: peace after getting in", "Nobody pulls you out for so long.", " s", 6, 0, 30, 1, { 0, 3, 6, 15 })
Settings.choice({ tab = "Camp", key = "holdout_rv_in", label = "Walk around inside the RV", help = "A rest in there takes a part of the day.", default = "On", options = { "On", "On, rest is free", "Off" } })
Settings.choice({ tab = "Camp", key = "holdout_furnish", label = "Furniture in your base", help = "At your stash: Furnish your base. Off, what stands is hidden and kept.", default = "Up to 24", options = { "Up to 24", "Up to 12", "Off" } })
require("@/core/zombies").part("base/camp_host")
require("@/core/zombies").part("base/camp_guest")
Settings.switch({ tab = "Camp", key = "holdout_vents", label = "Vent techs", help = "New people can be one: the air goes stale more slowly, and the big fan needs no fuel.", default = true })
number("holdout_warm", "Campfires heal", "Health a second next to one, while no zombie is close. 0 is off.", "%", 2, 0, 20, 1, { 0, 1, 2, 5 })
Settings.switch({ tab = "Holdout", key = "holdout_closed", label = "Customers leave your base", help = "Whoever shops or works in a store you claimed goes home.", default = true })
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

    { group = "Take Back Leonida", mode = "Take Back Leonida", stage = "Zombie land", ask = "Are there circles of zombie land on your map, and zombies around you?" },
    { group = "Take Back Leonida", mode = "Take Back Leonida", stage = "One kill from clearing it", ask = "Kill one. Does it say that this place is clean, and is its circle gone?" },
    { group = "Take Back Leonida", mode = "Take Back Leonida", stage = "The city falls", ask = "Wait a minute. Are there fewer drivers, and does the radio send you to a place that is on your map?" },
    { group = "Take Back Leonida", mode = "Take Back Leonida", stage = "The last piece of land", ask = "Kill two. Does it say YOU WIN, and ask if you want to play on?" },
    { group = "Take Back Leonida", mode = "Take Back Leonida", stage = "Lose it", ask = "Is there a big scorecard that says City lost?" },

    { group = "Extras", ask = "Press End. Does the settings screen open and close, and can you change something?" },
    { group = "Extras", ask = "Hold PAGE DOWN. Can you fly and turn the camera, and get back with PAGE DOWN?" },
    { group = "Extras", mode = "Outbreak", stage = "Zombies around you", ask = "Open Extras, Goofy twists and switch on Big heads. Do the zombies get big heads?" },
    { group = "Extras", ask = "Does Extras, Daily challenge show a challenge for today?" },
    { group = "Extras", ask = "Did the game run smoothly during all of this?" },
}
end

parts["ui/cue"] = function()
-- What to do now, large in the upper middle of the screen for a few seconds, and said out loud. A cue without a
-- recording in assets/cues still shows its words.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Settings = require("@/core/joined_base")("core/settings")
local Stage = require("@/core/joined_base")("ui/stage")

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
        Events.fire("cue", big, small) -- friends in a co-op game read it too, core/team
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
        Stage.reaches(TOP + HIGH)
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

parts["patient_zero"] = function()
-- The zombie that started it all, for the scavenger hunt. Its name and everything else about it is changed here.
--
-- It takes the same words as a kind in kinds.luau, and uses the characters saved in VicePeds under its name
-- (" Real" after it for the Base look). Until those are installed it wears the can in
-- `wears`.

return {
    name = "Patient Zero",
    mouths = { cartoony = 0.11, base = 0.78 },
    power = "belly_bounce",
    speed = 0.95,
    bite = 1.5,
    -- What he turns into on the first hit. The numbers multiply his own.
    big = { name = "Patient Zero Big", power = "stomp", health = 1.5, speed = 1.3, bite = 1.3 },
    -- Its characters, by how many times the size of a person they are. Each needs a second one with " Real" after
    -- it. Until one is installed he keeps his body, with a head far too big for it.
    big_sizes = { [3] = "Patient Zero Big 3", [4] = "Patient Zero Big", [5] = "Patient Zero Big 5" },
    wears = {
        body = { { model = "prop_am_barrel_metal_01a", bottom = -0.4 }, { model = "prop_am_barrel_plastic_01a", bottom = -0.4 }, { model = "prop_am_barrel_plastic_02a", bottom = -0.4 } },
        head = { { model = "prop_am_energy_blackdragon_can_01a", bottom = 0.79 }, { model = "prop_am_beer_logger_can_01a", bottom = 0.79 } },
    },
}
end

parts["scientist"] = function()
-- The scientist you look after in the Escort mode: the name, the stand-ins and what gets said. All of it is
-- changed here.
--
-- Uses the character saved in VicePeds as "Dr Gale Force" ("Dr Gale Force Real" for the Base look).
-- Until that is installed, one of the game's own people stands in.
--
-- Each list below is for one moment; one line is picked at random.

return {
    name = "Dr. Gale Force",
    stand_ins = { "g_m_m_cmp_grlab_00", "a_m_x_aa_golfer_sport_mixed_mid_00" },

    says = {
        found = { "Finally. Somebody who still breathes properly", "You're not here to eat me? Excellent start" },
        idle = {
            "I told them canned air was a bad idea. I told them twice",
            "Don't worry about the smell. That one is me",
            "In through the nose, out through the mouth. It really annoys them",
            "I left the gas on at home. The good gas, luckily",
            "Statistically, one of us makes it. I like my odds",
        },
        ride = { "Shotgun! The seat, not the weapon", "I get carsick. Just so you know" },
        ingredient = { "Perfect. Don't lick your fingers", "That goes in last. Or first. I'll remember", "Beautiful. Smells like victory and feet" },
        bitten = { "Ow! I have a doctorate!", "It bit my good arm!", "Get it off, get it off!" },
        down = { "I'll just lie here for a bit", "Tell my fan I loved it" },
        up = { "I saw a light. It was a vending machine", "Never better. Which way is up?" },
        mixing = { "Shaken, not stirred. No, wait. Stirred", "Nobody sneeze" },
        ready = { "It works! Now, how do we get this into the air?" },
        release = { "Hold them off. Science takes a minute", "Open wide, Leonida" },
        won = { "Breathe in, everybody. That's the good stuff" },
    },
}
end

parts["ui/stage"] = function()
-- Everything the mod draws over the game goes through here, so that photo mode can clear it all away.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")

local Stage = {}

local LEFT, MIDDLE, RIGHT = "Left", "Middle", "Right"
Settings.choice({ tab = "Display", key = "menu_side", label = "Menu and messages", help = "Pick another side when your runner shows its own numbers there.", default = LEFT, options = { LEFT, MIDDLE, RIGHT }, everyday = true })

-- Where something this wide starts that has its place so far from the left edge.
function Stage.side(wide: number, from: number, screen: number): number
    local side = Settings.values.menu_side
    return if side == MIDDLE then math.max(from, (screen - wide) / 2) elseif side == RIGHT then math.max(from, screen - wide - from) else from
end

-- What is at the top in the middle says how far down it reaches, every frame. The game may draw the messages more
-- often than the rest, so what was said counts a moment longer. Otherwise a message hops up and down (bug 293).
local HOLDS = 0.5 -- seconds
local reached: { [number]: number } = {} -- how far down, and until when that counts
function Stage.reaches(bottom: number)
    reached[bottom] = Game.now + HOLDS
end

local function below(): number
    local lowest = 0
    for bottom, till in reached do
        if Game.now >= till then
            reached[bottom] = nil
        else
            lowest = math.max(lowest, bottom)
        end
    end
    return lowest
end

-- How far down a message goes: `from`, or below what is there. `under` is what other messages above it take.
function Stage.down(from: number, under: number): number
    local taken = if Settings.values.menu_side == LEFT then 0 else below()
    return if taken == 0 then from else math.max(from, taken + 8 + under)
end

-- The same for a message drawn with Host.box: never at the right, where the cards of missions are.
function Stage.message(wide: number, from: number): number
    return if Settings.values.menu_side == LEFT then from else math.max(from, (Host.screen_width() - wide) / 2)
end

Stage.clear = false -- true: nothing but the game itself, and what is part of the scene
Stage.off = false -- true: the mod is switched off, see core/power.luau
Stage.card_ends = 0 -- how far down a card at the top left reaches, so that others stay below it. 0: there is none

-- Runs every frame while there is something to draw on. Only when Host.screens is there.
function Stage.hud(draw: () -> ())
    Host.screens.hud(function()
        if not Stage.clear and not Stage.off then
            draw()
        end
    end)
end

return Stage
end

parts["ui/notices"] = function()
-- The one-line message at the top, such as "3 infected. Run". One at a time: the next one waits until you could read
-- the one that is up. A warning goes first, and comes right away. So does the answer to a key you pressed.

local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Stage = require("@/core/joined_base")("ui/stage")
local UseKey = require("@/core/joined_2")("core/use_key")

local Notices = {}

local SIZE = 24 -- as large as a question of the guided test
local STAYS = 6.0 -- seconds, when nothing else waits
local READ_LEAST, READ_MOST, READ_LETTER = 1.8, 5.0, 0.045 -- seconds until you have read one: at least, at most, for each letter
local WARNS = 1.0 -- seconds more for a warning
local MOST_WAIT = 4 -- messages
local STALE, STALE_WARNING = 10.0, 25.0 -- seconds of waiting, after which it is no news any more
local ANSWERS = 0.5 -- seconds after a key in which a message is the answer to it
local UNSEEN = 20.0 -- seconds that one may be up while something hides it

type Message = {
    text: string,
    about: string, -- a newer one about the same takes its place, such as "3 to go" that of "4 to go"
    warning: boolean,
    answer: boolean?,
    seen: (() -> ())?, -- once you could read it
    shown: number, -- seconds on the screen
    age: number, -- seconds since it was said, or since it is up
}

local now: Message? = nil
local waiting: { Message } = {}
local drawn = false -- since the last tick
local asked = 0.0 -- seconds in which a message still counts as an answer

local function time_to_read(m: Message): number
    return math.clamp(READ_LETTER * #m.text, READ_LEAST, READ_MOST) + (if m.warning then WARNS else 0)
end

local function was_read(m: Message): boolean
    return m.shown >= time_to_read(m)
end

local function put_up(m: Message?)
    if m ~= nil then
        m.age = 0
    end
    now = m
end

local function is_over(m: Message): boolean
    return m.shown >= (if #waiting > 0 then time_to_read(m) else math.max(STAYS, time_to_read(m))) or m.age >= UNSEEN
end

local function add(m: Message)
    local answer = asked > 0 or Host.asked
    m.answer = answer
    if now == nil or is_over(now) then
        put_up(m)
        return
    elseif now.about == m.about and now.warning == m.warning then
        put_up(m)
        return
    end
    for i, other in waiting do
        if other.about == m.about and other.warning == m.warning then
            table.remove(waiting, i)
            break
        end
    end
    if (m.warning or answer) and not (now.warning and not was_read(now)) then
        if not was_read(now) and not now.answer then
            now.age = 0
            table.insert(waiting, 1, now) -- it comes back afterwards
        end
        put_up(m)
    else
        local at = #waiting + 1
        if m.warning or answer then
            at = 1
            while waiting[at] ~= nil and waiting[at].warning do
                at += 1
            end
        end
        table.insert(waiting, at, m)
    end
    if #waiting > MOST_WAIT then
        for i, other in waiting do
            if not other.warning then
                table.remove(waiting, i)
                return
            end
        end
        table.remove(waiting, 1)
    end
end

local function message(text: string, about: string?, warning: boolean, seen: (() -> ())?)
    Host.log(text)
    add({ text = text, about = about or string.gsub(text, "%d+", "#"), warning = warning, seen = seen, shown = 0.0, age = 0.0 })
end

-- With the same `about`, a newer message takes the place of an older one that waits or is up.
function Notices.say(text: string, about: string?)
    message(text, about, false, nil)
end

-- For what you have to know now. Nothing but another warning takes it away before you could read it. `seen` runs once it
-- was up that long, so whoever says something only once knows that it was read.
function Notices.warn(text: string, seen: (() -> ())?)
    message(text, nil, true, seen)
end

-- Takes away what is up and what waits, such as at the end of a game.
function Notices.clear()
    now = nil
    table.clear(waiting)
end

-- The next message is the answer to something you did on a screen.
function Notices.answer()
    asked = ANSWERS
end

function Notices.tick(step: number)
    asked = if Host.asked then ANSWERS else math.max(0, asked - step)
    Host.asked = false
    local up = now
    if up ~= nil then
        up.age += step
        if drawn then
            up.shown += step
        end
        if up.seen ~= nil and was_read(up) then
            local seen = up.seen
            up.seen = nil
            seen()
        end
    end
    drawn = false
    for i = #waiting, 1, -1 do
        local m = waiting[i]
        m.age += step
        if m.age > (if m.warning then STALE_WARNING else STALE) then
            table.remove(waiting, i)
        end
    end
    if up ~= nil and is_over(up) then
        put_up(table.remove(waiting, 1))
    end
end

function Notices.draw()
    if now == nil then
        return
    end
    drawn = true
    local text = now.text
    local wide = Host.text_width(text, SIZE) + 28
    local x, y = Stage.message(wide + 6, 24), Stage.down(68, 0)
    Host.box(x, y, wide + 6, 46, Look.INK, 8)
    Host.box(x + 3, y + 3, wide, 40, Look.YELLOW, 6)
    Host.text(x + 17, y + 8, text, Look.INK, SIZE)
    UseKey.picture(text, Host.box, x + wide + 14, y, 46, Look.INK, Look.CREAM, Look.YELLOW)
end

return Notices
end

parts["core/mutators"] = function()
-- Runs the mutators listed in mutators.luau: a switch in the panel for each, and only while a mode is on.

local Events = require("@/core/joined_base")("core/events")
local Host = require("@/host")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/joined_base")("core/rules")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")

type Mutator = {
    key: string,
    name: string,
    set: string,
    help: string,
    easy: boolean?,
    daily_in: { string }?,
    not_with: string?,
    options: (() -> { string })?,
    picks: string?, -- with options: the setting that the pick stands in for
    rules: { [string]: (any) -> any }?,
    load: (() -> any)?,
    does: any?, -- what its file returned
}

local Mutators = {}

Mutators.list = {} :: { Mutator }

local PREFIX = "mut_"
local on: { [Mutator]: boolean } = {}

function Mutators.setting(m: Mutator): string
    return PREFIX .. m.key
end

local function first_option(m: Mutator): string
    return (m.options :: () -> { string })()[1]
end

-- Whether it is switched on, for the next game or this one.
function Mutators.wanted(m: Mutator): boolean
    local value = Settings.values[Mutators.setting(m)]
    return if m.options ~= nil then value ~= first_option(m) else value == true
end

-- "Big heads", or "Everyone is Gator Gus".
function Mutators.title(m: Mutator): string
    return if m.options ~= nil then m.name .. " " .. Settings.values[Mutators.setting(m)] else m.name
end

-- What is on right now, or picked for the next game.
function Mutators.titles(): { string }
    local names = {}
    for _, m in Mutators.list do
        if Mutators.wanted(m) then
            table.insert(names, Mutators.title(m))
        end
    end
    return names
end

local function run(m: Mutator, what: string, ...: any)
    local fn = if m.does ~= nil then m.does[what] else nil
    if fn ~= nil then
        local ran, problem = pcall(fn, ...)
        if not ran then
            Host.problem(string.format("the mutator '%s' failed: %s", m.name, tostring(problem)))
            if what == "tick" then
                m.does.tick = nil
            end
        end
    end
end

-- Brings what is on in line with the switches. All of it is off when no mode is running.
local function sync(running: boolean)
    local twists = {}
    for _, m in Mutators.list do
        local want = running and Mutators.wanted(m)
        if want ~= (on[m] == true) then
            on[m] = want
            Host.log(string.format("mutator: %s %s", Mutators.title(m), if want then "on" else "off"))
            run(m, if want then "start" else "stop")
        end
        if want then
            if m.easy then
                Score.easy = true
            end
            if m.rules ~= nil then
                table.insert(twists, m.rules)
            end
            if m.picks ~= nil then
                local pick = Settings.values[Mutators.setting(m)]
                table.insert(twists, {
                    [m.picks] = function()
                        return pick
                    end,
                })
            end
        end
    end
    Rules.twist(twists)
end

local ok, listed = pcall(require, "@/mutators")
if not ok or type(listed) ~= "table" then
    Host.problem("mutators.luau is broken, so there are none: " .. tostring(listed))
    listed = {}
end
for _, entry in listed :: any do
    local m = table.clone(entry) :: Mutator
    if m.load ~= nil then
        local loaded, does = pcall(m.load)
        if not loaded or type(does) ~= "table" then
            Host.problem(string.format("the mutator '%s' did not load: %s", m.name, tostring(does)))
            continue
        end
        m.does = does
    end
    local spec = { tab = m.set .. " twists", key = Mutators.setting(m), label = m.name, help = m.help } :: any
    if m.options ~= nil then
        spec.options = m.options()
        spec.default = spec.options[1]
        Settings.choice(spec)
    else
        spec.default = false
        Settings.switch(spec)
    end
    table.insert(Mutators.list, m)
    Settings.on_change(spec.key, function()
        if Outbreak.phase ~= "off" then
            sync(true)
        end
    end)
end

Events.on("starting", function()
    sync(true)
end)
Events.on("ended", function()
    sync(false)
end)
Events.on("unload", function()
    sync(false)
end)
Events.on("tick", function(step)
    if Outbreak.phase == "off" then
        return
    end
    for _, m in Mutators.list do
        if on[m] then
            run(m, "tick", step)
        end
    end
end)
Events.on("result", function(result)
    if Score.easy or Score.practice then
        result.uncounted = true
        result.new_best = false
    end
end)

return Mutators
end

parts["core/colors"] = function()
-- Gives whoever turns one of the colors in colors.luau, with traits of its own, until it evolves. The setting "How
-- they stand out" picks between things on their heads, colors, or both.

local Events = require("@/core/joined_base")("core/events")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Notices = require("@/core/joined_base")("ui/notices")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Zombies = require("@/core/zombies")

local PROPS, SKIN, BOTH = "Props", "Skin colors", "Both"
local FOLLOW, SUBTLE, BRIGHT = "By the Look", "Subtle", "Bright"
local TAB = "Colors"
local PALLID = { 150, 148, 150 } -- what a subtle color is mixed with, and how much of it
local WASHED_OUT = 0.5
local SUBTLE_LIGHT = 0.45 -- times as strong as a bright one
local LOOK_EVERY = 0.2
local WEAKEST = 0.3 -- no trait goes below this, whatever the setting says

type Color = {
    name: string,
    title: string,
    tip: string,
    share: number,
    skin: { number },
    pale: { number },
    deep: { number },
    traits: { [string]: number }?,
    worth: number?,
    trick: any?,
}

local Colors = {}

Colors.list = {} :: { Color }

Settings.choice({ tab = "Play", key = "marks", label = "How they stand out", help = "Things on their heads, skin colors, or both. Gruesome ones always have rotten skin instead.", default = PROPS, options = { PROPS, SKIN, BOTH } })
Settings.number({ tab = TAB, key = "color_power", label = "How different they are", help = "0 makes the colors only a look. Colors are switched on under Looks, How they stand out.", unit = "%", default = 100, min = 0, max = 200, step = 25, presets = { 0, 50, 100, 150, 200 } })

Settings.choice({ tab = TAB, key = "color_look", label = "How strong they look", help = "Bright like a comic, or subtle like a bruise. By the Look: Cartoony is bright, Base is subtle.", default = FOLLOW, options = { FOLLOW, SUBTLE, BRIGHT } })

local cfg = Rules.values
local subtle: { [any]: { { number } } } = {}

local function key_of(color: Color): string
    return "color_" .. string.lower(color.name)
end

local ok, listed = pcall(require, "@/colors")
if not ok or type(listed) ~= "table" then
    Host.problem("colors.luau is broken, so there are no colors: " .. tostring(listed))
    listed = {}
end
for i, entry in ipairs(listed :: any) do
    if type(entry) ~= "table" or type(entry.name) ~= "string" or type(entry.skin) ~= "table" then
        Host.problem(string.format("skipped color %d in colors.luau: it needs a name and a skin", i))
        continue
    end
    local color = table.clone(entry)
    color.pale, color.deep = color.pale or color.skin, color.deep or color.skin
    if color.load ~= nil then
        local loaded, trick = pcall(color.load)
        if loaded and type(trick) == "table" then
            color.trick = trick
        else
            Host.problem(string.format("the trick of '%s' did not load: %s", color.name, tostring(trick)))
        end
    end
    table.insert(Colors.list, color)
    Settings.number({ tab = TAB, key = key_of(color), label = color.title or color.name, help = (color.help or "") .. " 0 is none.", default = color.share or 10, min = 0, max = 100, step = 5, presets = { 0, 5, 10, 25, 50, 100 } })
end

-- For the rotten skin of gruesome ones, which is always the strong one unless subtle was picked.
function Colors.is_subtle(): boolean
    return cfg.color_look == SUBTLE
end

function Colors.is_bright(): boolean
    return cfg.color_look == BRIGHT or (cfg.color_look == FOLLOW and not Kinds.realistic())
end

-- The color as it is shown now: the light on the skin, how strong that is, and the breath, fresh and nearly spent.
-- Subtle is washed out, like a bruise.
function Colors.shown(color: Color): ({ number }, number, { number }, { number })
    if Colors.is_bright() then
        return color.skin, 1, color.pale, color.deep
    end
    if subtle[color] == nil then
        local all = {}
        for i, one in { color.skin, color.pale, color.deep } do
            all[i] = {}
            for c = 1, 3 do
                all[i][c] = math.floor(one[c] + (PALLID[c] - one[c]) * WASHED_OUT)
            end
        end
        subtle[color] = all
    end
    return subtle[color][1], SUBTLE_LIGHT, subtle[color][2], subtle[color][3]
end

-- Whether zombies get things on their heads and backs.
function Colors.props(): boolean
    return cfg.marks ~= SKIN
end

function Colors.on(): boolean
    return cfg.marks ~= PROPS
end

local function run(z: Zombies.Zombie, what: string)
    local color = z.color :: Color
    local fn = if color.trick ~= nil then color.trick[what] else nil
    if fn == nil or cfg.color_power <= 0 then
        return
    end
    local fine, problem = pcall(fn, z)
    if not fine then
        Host.problem(string.format("the trick of '%s' failed: %s", color.name, tostring(problem)))
        color.trick[what] = nil
    end
end

function Colors.give(z: Zombies.Zombie, color: Color)
    local power = cfg.color_power / 100
    local traits: Zombies.Traits = { speed = 1, health = 1, bite = 1, spread = 1, lasts = 1 }
    for name, times in color.traits or {} do
        (traits :: any)[name] = math.max(WEAKEST, 1 + (times - 1) * power)
    end
    z.hidden, z.flees = false, false
    Zombies.set_traits(z, traits)
    z.color = color
    z.worth = if power > 0 then color.worth or 0 else 0
    run(z, "start")
end

local function pick(): Color?
    local all = 0
    for _, color in Colors.list do
        all += cfg[key_of(color)]
    end
    local at = math.random() * all
    for _, color in Colors.list do
        at -= cfg[key_of(color)]
        if at < 0 then
            return color
        end
    end
    return nil
end

local told: { [string]: boolean } = {}
local tell: { Color } = {}
local next_tell = 0.0
local next_look = 0.0
local TELL_EVERY = 8.0 -- seconds between tips, so that each can be read

Events.on("turned", function(z)
    if not Colors.on() or z.gruesome or z == Zombies.you or z.evolved or z.boss then
        return
    end
    local color = pick()
    if color == nil then
        return
    end
    Colors.give(z, color)
    if not told[color.name] and color.tip ~= nil and cfg.color_power > 0 then
        told[color.name] = true
        table.insert(tell, color)
    end
end)

Events.on("hit", function(z)
    if z.color ~= nil then
        run(z, "hit")
    end
end)

Events.on("tick", function(step)
    next_look -= step
    if next_look > 0 or #Zombies.list == 0 then
        return
    end
    next_look = LOOK_EVERY
    next_tell -= LOOK_EVERY
    if #tell > 0 and next_tell <= 0 then
        next_tell = TELL_EVERY
        Notices.say((table.remove(tell, 1) :: Color).tip)
    end
    for _, z in Zombies.list do
        if z.color ~= nil and not Zombies.is_lying(z) then
            run(z, "frame")
        end
    end
end)

Events.on("ended", function()
    for _, color in tell do
        told[color.name] = nil -- next time, then
    end
    table.clear(tell)
    next_tell = 6.0 -- after the first words of the mode
end)
next_tell = 6.0

return Colors
end

parts["core/rules"] = function()
-- The numbers the zombies live by: the player's settings, with whatever the running mode puts in their
-- place. Read Rules.values where a mode may want a say, and Settings.values everywhere else.
--
-- Some rules have no setting:
--   hunt_you     every zombie comes for you, and only stops for people right in its way
--   scan_zombies  how many zombies to look for people around at a time (1)
--   look_far      they notice people from far away, whatever the setting says
--   lose_radius  a zombie this many metres from you is lost (220)
--   head_only    a bullet through the head kills, and any other only slows them
--   harmless     special powers do not hurt you, and bites do not count for whoever is with you
--   car_is_safe  nobody pulls you out of a vehicle, or grabs you next to the one the mode is about
--   prices       multiplies what things cost

local Settings = require("@/core/joined_base")("core/settings")

local Rules = {}

local changed: { [string]: any } = {}
local forced: { [string]: any } = {}
local twists: { { [string]: (any) -> any } } = {}
local listeners: { () -> () } = {}
local more: { [string]: (any) -> any } = {}

Rules.values = setmetatable({}, {
    __index = function(_, key)
        if forced[key] ~= nil then
            return forced[key]
        end
        local value = changed[key]
        if value == nil then
            value = Settings.values[key]
        end
        for _, twist in twists do
            if twist[key] ~= nil then
                value = twist[key](value)
            end
        end
        if more[key] ~= nil then
            value = more[key](value)
        end
        return value
    end,
}) :: any

local function tell()
    for _, fn in listeners do
        fn()
    end
end

-- Puts these in place of the settings of the same name. An empty table gives the settings back.
function Rules.use(rules: { [string]: any })
    changed = rules
    tell()
end

-- Changes values on top of the settings and of the mode, in this order. Each entry has functions by key that
-- get the value and return the new one. Mutators use this.
function Rules.twist(list: { { [string]: (any) -> any } })
    twists = list
    tell()
end

-- One more change to a value, on top of the mutators and for good. An add-on that has its own reasons uses this, such as
-- the night; its function returns the value as it is when it has none.
function Rules.also(key: string, fn: (any) -> any)
    local first = more[key]
    more[key] = if first ~= nil then function(value)
        return fn(first(value))
    end else fn
end

-- Holds these, whatever the settings, the mode and the mutators say, until it gets an empty table. For test runs.
function Rules.force(rules: { [string]: any })
    forced = rules
    tell()
end

function Rules.on_change(fn: () -> ())
    table.insert(listeners, fn)
end

return Rules
end

parts["core/kinds"] = function()
-- Reads the list of zombie kinds in kinds.luau and picks from it.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")

local cfg = Settings.values

type Kind = {
    name: string,
    model: string, -- the Cartoony one
    realistic: string,
    rotten: string?, -- the one for the Gruesome looks
    rots: boolean?, -- with mixed looks: this one is to be the rotten one
    power: string?,
    gruesome: boolean, -- one of the runners
    mouths: { cartoony: number, base: number }, -- metres above the middle of the body
    woman: boolean, -- which runner the testing mode shows for it
    chance: number,
    speed: number,
    health: number,
    bite: number,
    extra_air: number,
    wears: { [string]: { any } }?,
}

local Kinds = {}

Kinds.ANY = "Any kind"

-- Base was called Realistic up to version 23, which is why its characters are still named " Real".
local CARTOONY, BASE, GRUESOME, MIXED = "Cartoony", "Base", "Gruesome", "Mixed"
local MINI = "Gruesome + Mini-bosses" -- everyone is gruesome, and some evolve into a Base character instead of a runner
local GRUESOME_PART = 1 / 3 -- of the zombies, with mixed looks
local MOUTHS = { cartoony = 0.05, base = 0.6 }
local coin = false -- with mixed looks: which one this game has where there can be only one, such as the fan on the van

-- VicePeds names a character's model after the name it was saved under: "Overtime Otis" becomes
-- csw_overtime_otis_10.
function Kinds.model_for(name: string): string
    local id = string.gsub(string.lower(name), "[^a-z0-9]+", "_")
    id = string.gsub(string.gsub(id, "^_+", ""), "_+$", "")
    return "csw_" .. id .. "_10"
end

local function text(value: any, default: string): string
    return if type(value) == "string" and value ~= "" then value else default
end

-- Fills in what an entry in kinds.luau or patient_zero.luau leaves out.
function Kinds.make(entry: any): Kind
    local function number(key: string, default: number, least: number): number
        local value = entry[key]
        return if type(value) == "number" and value >= least then value else default
    end
    return {
        name = entry.name,
        model = text(entry.model, Kinds.model_for(entry.name)),
        realistic = text(entry.realistic, Kinds.model_for(entry.name .. " Real")),
        rotten = if type(entry.realistic) == "string" then nil else Kinds.model_for(entry.name .. " Gruesome"),
        gruesome = false,
        woman = entry.woman == true,
        mouths = if type(entry.mouths) == "table" then { cartoony = entry.mouths.cartoony or MOUTHS.cartoony, base = entry.mouths.base or MOUTHS.base } else MOUTHS,
        power = if type(entry.power) == "string" then entry.power else nil,
        chance = number("chance", 1, 0),
        speed = number("speed", 1, 0.1),
        health = number("health", 1, 0.1),
        bite = number("bite", 1, 0),
        extra_air = number("extra_air", 0, -math.huge),
        wears = if type(entry.wears) == "table" then entry.wears else nil,
    }
end

local function load_kinds(): { Kind }
    local ok, list = pcall(require, "@/kinds")
    if not ok or type(list) ~= "table" then
        Host.problem("kinds.luau is missing or broken, so evolved zombies have no kinds: " .. tostring(list))
        return {}
    end
    local kinds: { Kind } = {}
    local seen: { [string]: boolean } = { [Kinds.ANY] = true }
    for i, entry in ipairs(list :: any) do
        local name = if type(entry) == "table" then entry.name else nil
        if type(name) ~= "string" or name == "" or seen[name] then
            Host.log(string.format("skipped kind %d in kinds.luau: it needs a name of its own", i))
            continue
        end
        seen[name] = true
        table.insert(kinds, Kinds.make(entry))
    end
    return kinds
end

Kinds.list = load_kinds()

-- What the Gruesome look evolves into, a man first and then a woman.
Kinds.runners = {} :: { Kind }
do
    local ok, list = pcall(require, "@/runners")
    if not ok then -- a file of that name in lib would count instead
        ok, list = true, require("@/core/shared_city")("runners")
    end
    if not ok or type(list) ~= "table" then
        Host.problem("runners.luau is missing or broken, so gruesome zombies stay what they are: " .. tostring(list))
        list = {}
    end
    for _, woman in { false, true } do
        for _, entry in ipairs(list :: any) do
            if type(entry) == "table" and type(entry.name) == "string" and entry.woman == woman then
                local kind = Kinds.make(entry)
                kind.realistic, kind.gruesome, kind.rotten = kind.model, true, nil
                table.insert(Kinds.runners, kind)
                break
            end
        end
    end
end

function Kinds.runner(woman: boolean): Kind?
    return Kinds.runners[if woman then 2 else 1] or Kinds.runners[1]
end

-- Kinds that are only about when their function says so, such as one that has to be unlocked.
Kinds.guests = {} :: { { kind: Kind, about: () -> boolean } }

-- For a setting that picks one.
function Kinds.names(): { string }
    local names = { Kinds.ANY }
    for _, kind in Kinds.list do
        table.insert(names, kind.name)
    end
    return names
end

Settings.choice({
    tab = "Zombies",
    key = "next_kind",
    label = "Evolves into",
    help = "Pick one to see it every time. In the Gruesome looks most turn into runners.",
    default = Kinds.ANY,
    options = Kinds.names(),
})

Settings.choice({
    tab = "Play",
    key = "look",
    label = "Look",
    help = "Silly, down-to-earth, rotten, mini-bosses, or a mix.",
    default = CARTOONY,
    options = { CARTOONY, BASE, GRUESOME, MINI, MIXED },
    renamed = { Realistic = BASE, Both = MIXED },
})
Settings.info({
    tab = "Play",
    key = "look_has",
    label = "Characters for it",
    help = "If some are missing, get the All-In-One download. It adds them.",
    has_help = true,
    text = function(): string
        return Kinds.missing() or "all in the game"
    end,
})
Settings.number({ tab = "Zombies", key = "shamble_speed", label = "Gruesome ones walk at", help = "Only the Gruesome look. 100% is as fast as the game lets them walk.", unit = "%", default = 90, min = 50, max = 200, step = 5, presets = { 70, 90, 110, 150 } })
Settings.number({ tab = "Zombies", key = "runner_speed", label = "Runners run at", help = "What gruesome ones evolve into. 100% is as fast as the game lets them run.", unit = "%", default = 115, min = 50, max = 200, step = 5, presets = { 90, 115, 135, 160 } })

Settings.number({ tab = "Zombies", key = "mini_share", label = "Mini-bosses", help = "Only the Gruesome looks: how many of those that evolve become one of the gang. The rest are runners.", unit = "%", default = 33, min = 0, max = 100, step = 1, presets = { 10, 33, 50, 100 } })
Settings.switch({ tab = "Zombies", key = "mini_unique", label = "One of each mini-boss", help = "The same one only comes back after it has died.", default = true })

Settings.switch({
    tab = "Zombies",
    key = "gruesome_gang",
    label = "Gruesome gang",
    help = "Otis, Viv and the others rotten and lifelike in the Gruesome looks. Off: as they were before.",
    default = true,
})

Settings.info({
    tab = "Zombies",
    key = "gang_has",
    label = "Characters for the gang",
    help = "If some are missing, get the All-In-One download. It adds them.",
    has_help = true,
    text = function(): string
        return Kinds.gang_missing()
    end,
})

local LIFELIKE, BASE_TOO, NEVER = "Gruesome looks", "Base too", "Never"
Settings.choice({
    tab = "Zombies",
    key = "lifelike_people",
    label = "Lifelike Bob and Gale",
    help = "Which looks have the lifelike Bob and Dr. Gale Force. Never: as they were before.",
    default = LIFELIKE,
    options = { LIFELIKE, BASE_TOO, NEVER },
})

Settings.switch({ tab = "Zombies", key = "sculpted_runners", label = "Sculpted runners", help = "Off: ordinary people with bloody skin.", default = false })

-- Whether this kind changes only the skin and the way someone moves, and not the body.
function Kinds.keeps_body(kind: Kind): boolean
    return kind.gruesome and not cfg.sculpted_runners
end

-- Whether to use the Base characters and things. Gruesome has none of its own for Bob, Patient Zero and the like.
function Kinds.realistic(): boolean
    return cfg.look == BASE or Kinds.gruesome() or (cfg.look == MIXED and coin)
end

-- Whether everyone who turns is a gruesome one.
function Kinds.gruesome(): boolean
    return cfg.look == GRUESOME or cfg.look == MINI
end

-- Whether the next one to turn is a gruesome one.
function Kinds.turns_gruesome(): boolean
    return Kinds.gruesome() or (cfg.look == MIXED and math.random() < GRUESOME_PART)
end

function Kinds.mixed_looks(): boolean
    return cfg.look == MIXED
end

Events.on("starting", function()
    coin = math.random() < 0.5
end)

-- With mixed looks: the same kind, with one of its two characters at random as the first choice.
function Kinds.in_a_look(kind: Kind): Kind
    if cfg.look ~= MIXED or kind.rots or kind.model == kind.realistic or math.random() < 0.5 then
        return kind
    end
    local other = table.clone(kind)
    other.model, other.realistic = kind.realistic, kind.model
    return other
end

local function valid(model: string): boolean
    return Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true
end

-- The rotten character of a kind, or nil when it has none, the game does not have it, or it is switched off.
function Kinds.rotten(kind: Kind): string?
    local model = kind.rotten
    return if model ~= nil and cfg.gruesome_gang and valid(model) then model else nil
end

-- The models a kind can use, best first: the look that was picked, then the other one. Gruesome has nothing cartoony.
function Kinds.models(kind: Kind): { string }
    if kind.rotten ~= nil and cfg.gruesome_gang and (Kinds.gruesome() or kind.rots) then
        return { kind.rotten, kind.realistic }
    end
    if Kinds.gruesome() then
        return { kind.realistic }
    end
    return if Kinds.realistic() then { kind.realistic, kind.model } else { kind.model, kind.realistic }
end

local own_cast = table.clone(Kinds.list) -- without what add-ons bring
local ours: { [string]: boolean } = {} -- the models of our own characters

local function is_model_of_ours(model: string)
    ours[string.upper(tostring(Host.model_hash(model)))] = true
end
for _, kind in Kinds.list do
    is_model_of_ours(kind.model)
    is_model_of_ours(kind.realistic)
    if kind.rotten ~= nil then
        is_model_of_ours(kind.rotten)
    end
end

-- For a kind that is in none of the lists.
function Kinds.own(kind: Kind)
    is_model_of_ours(kind.model)
    is_model_of_ours(kind.realistic)
end

-- Whether this body is one of our own characters, whoever it is now: once a mode is over, the scientist or Bob are
-- people like any other.
function Kinds.is_ours(ped: string): boolean
    return ours[string.upper(tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)))] == true
end

local function count_missing(models: { string }): number
    local n = 0
    for _, model in models do
        n += if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then 0 else 1
    end
    return n
end

local GRUESOME_SKINS = { "gto_skin_rot_subtle_man", "gto_skin_rot_subtle_woman", "gto_skin_rot_bright_man", "gto_skin_rot_bright_woman" }
local TORN_CLOTHES = {}
for _, set in { "a", "b", "c" } do
    table.insert(TORN_CLOTHES, "gto_skin_worn_" .. set .. "_man")
    table.insert(TORN_CLOTHES, "gto_skin_worn_" .. set .. "_woman")
end

-- What the picked look needs and this game does not have, in a few words, or nil. The mod alone comes without any of it:
-- the characters setup, which is part of the All-In-One download, adds it.
function Kinds.missing(): string?
    if Kinds.gruesome() or cfg.look == MIXED then
        if count_missing(GRUESOME_SKINS) > 0 then
            return "Gruesome skins missing"
        elseif count_missing(TORN_CLOTHES) > 0 then
            return "torn clothes missing"
        elseif cfg.look == GRUESOME then
            return nil
        end
    end
    local models = {}
    for _, kind in own_cast do
        if cfg.look ~= BASE and cfg.look ~= MINI then
            table.insert(models, kind.model)
        end
        if cfg.look ~= CARTOONY then
            table.insert(models, kind.realistic)
        end
    end
    local n = count_missing(models)
    return if n == 0 then nil elseif n == #models then "not in the game" else string.format("%d of %d missing", n, #models)
end

-- The same for the gruesome gang alone.
function Kinds.gang_missing(): string
    local gang = {}
    for _, kind in own_cast do
        if kind.rotten ~= nil then
            table.insert(gang, kind.rotten)
        end
    end
    local n = count_missing(gang)
    return if n == 0 then "all in the game" elseif n == #gang then "not in the game" else string.format("%d of %d missing", n, #gang)
end

-- The best of them that this game has, or nil when neither character is installed.
function Kinds.installed(kind: Kind): string?
    for _, model in Kinds.models(kind) do
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
            return model
        end
    end
    return nil
end

-- The model of a character with this name: the look that was picked, then the other one, then the first
-- stand-in the game has.
function Kinds.character(name: string, stand_ins: { string }): string?
    local cartoony, realistic = Kinds.model_for(name), Kinds.model_for(name .. " Real")
    local wanted = if Kinds.realistic() then { realistic, cartoony } else { cartoony, realistic }
    -- Bob and Dr. Gale Force have a lifelike one too. With mixed looks it comes whenever the Base one would.
    local lifelike = Kinds.model_for(name .. " Gruesome")
    is_model_of_ours(lifelike)
    if Kinds.realistic() and (cfg.lifelike_people == BASE_TOO or cfg.lifelike_people == LIFELIKE and cfg.look ~= BASE) then
        table.insert(wanted, 1, lifelike)
    end
    is_model_of_ours(cartoony)
    is_model_of_ours(realistic)
    for _, model in stand_ins do
        table.insert(wanted, model)
    end
    for _, model in wanted do
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
            return model
        end
    end
    return nil
end

-- Another player's game names a character of ours that this one may not have. Then it is the same one in another look, or
-- one of the stand-ins. The model itself when it is here, and nil when nothing is known about it.
function Kinds.instead(model: string, others: { { name: string, stand_ins: { string }? } }): string?
    local function valid(one: string): boolean
        return Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(one)) == true
    end
    if valid(model) then
        return model
    end
    local wanted = string.upper(tostring(Host.model_hash(model)))
    local function from(looks: { string }, stand_ins: { string }?): string?
        for _, look in looks do
            if string.upper(tostring(Host.model_hash(look))) == wanted then
                for _, list in { looks, stand_ins or {} } do
                    for _, one in list do
                        if valid(one) then
                            return one
                        end
                    end
                end
            end
        end
        return nil
    end
    for _, who in others do
        local found = from({ Kinds.model_for(who.name .. " Gruesome"), Kinds.model_for(who.name .. " Real"), Kinds.model_for(who.name) }, who.stand_ins)
        if found ~= nil then
            return found
        end
    end
    for _, kind in Kinds.list do
        local looks = { kind.realistic, kind.model }
        if kind.rotten ~= nil then
            table.insert(looks, 1, kind.rotten)
        end
        local found = from(looks)
        if found ~= nil then
            return found
        end
    end
    return nil
end

-- Every kind there is right now, guests included.
local function about(): { Kind }
    local list = table.clone(Kinds.list)
    for _, guest in Kinds.guests do
        if guest.about() then
            table.insert(list, guest.kind)
        end
    end
    return list
end

-- The kind with this name, when it is about.
function Kinds.called(name: string): Kind?
    for _, kind in about() do
        if kind.name == name then
            return kind
        end
    end
    return nil
end

local function one_of(list: { Kind }): Kind?
    local total = 0.0
    for _, kind in list do
        total += kind.chance
    end
    local roll = math.random() * total
    for _, kind in list do
        roll -= kind.chance
        if roll < 0 then
            return kind
        end
    end
    return nil
end

-- The kind picked in the settings, or a random one.
function Kinds.pick(): Kind?
    return Kinds.called(Rules.values.next_kind) or one_of(about())
end

-- Whether this is the look in which some gruesome ones evolve into a Base character.
function Kinds.mini_bosses(): boolean
    return cfg.look == MINI
end

-- What a gruesome one evolves into in place of a runner, or nil for a runner. `alive` has the names of those that are
-- there already. Only characters that the game has: one of our people in a costume would not fit in.
-- The Gruesome and the Mixed look have only rotten ones for this.
function Kinds.mini_boss(alive: { [string]: boolean }): Kind?
    if (cfg.look ~= MINI and not cfg.gruesome_gang) or math.random() * 100 >= cfg.mini_share then
        return nil
    end
    local picked = Kinds.called(Rules.values.next_kind)
    local free = {}
    for _, kind in if picked ~= nil then { picked } else about() do
        if cfg.mini_unique and alive[kind.name] then
            continue
        end
        if Kinds.rotten(kind) ~= nil then
            local one = table.clone(kind)
            one.rots = true
            table.insert(free, one)
        elseif cfg.look == MINI and Kinds.installed(kind) == kind.realistic then
            table.insert(free, kind)
        end
    end
    return one_of(free)
end

return Kinds
end

parts["ui/pages"] = function()
-- How the settings are spread over the panel: a few pages, and on them the groups that settings name as their `tab`.
-- A group that is not in here, such as one of a new add-on, gets a place under Extras by itself.

local Settings = require("@/core/joined_base")("core/settings")
local modes = require("@/modes")

-- One line on a page. An "item" is a setting; a "group" opens the settings that name it as their tab.
type Row = {
    kind: string, -- "item", "group", "heading" or "reset"
    label: string,
    help: string,
    item: Settings.Item?,
    tab: string?,
    count: number?,
}
type Group = { tab: string, label: string, help: string, there: (() -> boolean)? }
type Page = { name: string, about: string?, groups: { Group }, tools: boolean? } -- `about` stands above its groups

local PLAY = { "toggle", "mode", "choose_page", "preset", "gore", "sounds_on" } -- keys; the picked mode's own settings come after them
-- What a line says on top of its help.
local ALSO = { toggle = "status", look = "look_has", gore = "gore_has", gruesome_gang = "gang_has" }
-- Modes whose settings go by another name.
local TAB_OF_MODE = { ["Play as the zombie"] = "Your zombie", ["Scavenger hunt"] = "Hunt" }
-- Settings that are shown in another group than the one they name, in this order and before that group's own. So what only
-- changes the look is never among what makes it harder, whichever file it is in.
local MOVED: { [string]: { string } } = {
    Zombies = { "color_power" },
    Style = { "look", "blood", "real_hits", "blood_spray", "heads_burst", "sick_skin", "show_breath", "silly_heads", "silly_backs", "costumes", "gruesome_gang", "lifelike_people", "sculpted_runners", "runner_lean" },
    Colors = { "marks" },
    ["Fog looks"] = { "fog_clouds", "fog_ring", "fog_car", "fog_road", "fog_dark", "fog_haze" },
    Sounds = { "sounds_on", "sound_volume", "sound_set", "zombie_voices", "voices_volume", "breathing", "bite_volume", "horde_volume", "sound_walls", "heart_volume", "heart_below" },
    Radio = { "radio_text", "radio_voice", "radio_volume", "radio_often" },
    Map = { "show_blips", "zombie_marks", "show_area", "show_ring", "map_colors", "circle_color", "show_finder" },
}
local TESTING = "Testing" -- the mode, and its page

local PAGES: { Page } = {
    { name = "Play", groups = {} },
    {
        name = "Difficulty",
        about = "Changes the game: how hard it is",
        groups = {
            { tab = "Presets", label = "My own presets", help = "Save all your settings under a name of yours, up to 8 times, and switch between them." },
            { tab = "Zombies", label = "Speed, health and bites", help = "How fast and tough they are, how they bite, and what bullets do to them." },
            { tab = "Combat", label = "Combat and infection", help = "The infection meter: what fills it, what drains it. Or a chance for each hit, or Classic: they grab and bite." },
            { tab = "Grabs", label = "Grabs", help = "How they get hold of you and of others, for how long, and how you break free." },
            { tab = "Air", label = "Air and evolving", help = "How long they last in our air, and when they evolve." },
            { tab = "Victims", label = "Victims and how many", help = "How many of the people they catch turn, and how many zombies there can be." },
            { tab = "Powers", label = "Special powers", help = "What evolved zombies can do." },
            { tab = "Nights", label = "Nights, gunshots and fog", help = "What darkness, noise and Vice Breeze fog do to them. How thick the fog looks is under Looks." },
            { tab = "Police", label = "Police", help = "Who comes to help, and when they come for you." },
        },
    },
    {
        name = "Looks",
        about = "Changes what you see",
        groups = {
            { tab = "Style", label = "Style, blood and costumes", help = "Cartoony or gruesome, how much blood, and what they wear." },
            { tab = "Colors", label = "How they stand out", help = "Things on their heads or skin colors, and what each color means." },
            { tab = "Limbs", label = "Losing limbs and heads", help = "Shots, blades, explosions and cars take them off. It also counts in the fight: without a leg they go down." },
            { tab = "Guts", label = "Torn bellies and chest holes", help = "Shots, blades and explosions open them up. It also counts in the fight: how it goes on is set here." },
            { tab = "Fog looks", label = "How the fog looks", help = "How thick and dark it is. When it comes is under Difficulty." },
            { tab = "Bodies", label = "Bodies on the ground", help = "How many can lie about, and who comes to take them away." },
        },
    },
    {
        name = "Sound and screen",
        groups = {
            { tab = "Sounds", label = "Voices and sounds", help = "What you hear from them and from yourself, and how loud." },
            { tab = "Your voice", label = "Lucia's and Jason's voices", help = "What the one you play says out loud, and how often." },
            { tab = "Which sounds", label = "Pick single sounds", help = "One recording for bites, growls, screams and the rest, or none. You hear what you pick." },
            { tab = "Radio", label = "Police radio", help = "What it says, with which voice, and how often." },
            { tab = "Map", label = "Marks on the map", help = "Zombies, the outbreak, and the arrow to the nearest one." },
            { tab = "Display", label = "On the screen", help = "Scorecards, health bars and messages." },
        },
    },
    {
        name = "Extras",
        groups = {
            { tab = "Daily", label = "Daily challenge", help = "The same for everyone, new every day." },
            { tab = "Goofy twists", label = "Goofy twists", help = "Silly rules that you can add to any mode." },
            { tab = "Realistic twists", label = "Realistic twists", help = "Serious rules that you can add to any mode." },
            { tab = "Cans", label = "Power-up cans", help = "What zombies leave behind in Rounds and Swarm. How often is with the mode itself." },
            { tab = "Rare", label = "Rare zombies", help = "Hazmat, torn-up, burnt, Bloodthirsty and Gorethax: which come, how rare, fire and lost limbs." },
            { tab = "Karen", label = "Krabby Karen", help = "She has a complaint about the zombies. How often, and how it ends." },
            { tab = "Camp", label = "Holdout: RV and base", help = "Walking around in the RV, its fence, its price, and what stands in your base." },
            { tab = "Photo", label = "Photo mode", help = "Stops the world and lets you fly around it." },
            { tab = "Unlocks", label = "Unlocks", help = "What you can earn, and what you have on." },
            { tab = "Keepers", label = "Bob's keepers", help = "Upgrades that stay yours in every game, for the Bob Bucks that every mode earns." },
        },
    },
    {
        name = "Options",
        groups = {
            { tab = "Keys", label = "Keys", help = "Which key does what." },
            { tab = "About", label = "About", help = "Who made this, and where to find us." },
        },
    },
    {
        name = "Testing",
        tools = true,
        groups = {
            { tab = "Test modes", label = "Guided test and test runs", help = "The mod asks you what works, and jumps to each stage of a mode." },
            { tab = TESTING, label = "Show things", help = "Any zombie, color, power or kind of blood, in front of you." },
        },
    },
}

-- What shows without "Advanced". Everything else is there with the switch on, and works the same without it.
-- A setting can also say so itself, with `everyday = true`.
local ALL_EVERYDAY: { [string]: boolean } = { -- groups that always show all they have
    Play = true, Options = true, Presets = true, Bodies = true, Radio = true, Daily = true, ["Goofy twists"] = true, ["Realistic twists"] = true,
    Photo = true, Unlocks = true, Missions = true, Keys = true, About = true, ["Test modes"] = true, Testing = true, Keepers = true,
}
local EVERYDAY: { [string]: boolean } = {}
for _, key in string.split(string.gsub([[
first_zombies outbreak_size goal_lost play_on
round_win round_start round_first round_more breeze talk_to_bob
swarm_first swarm_more swarm_every swarm_speed
you_win you_air you_evolve you_kind you_wanted land_reset
hunt_size hunt_distance hunt_clues hunt_health
breath_seconds breath_pockets breath_open breath_zombies breath_route
escort_ending escort_distance escort_zombies escort_bites escort_talk
crew_goal crew_lives crew_distance fan_place
house_way house_with house_nights house_day house_night house_zombies
holdout_hints holdout_way holdout_level holdout_day holdout_night holdout_zombies holdout_explain holdout_over
holdout_rv_in holdout_furnish holdout_yard holdout_yard_size holdout_gap
holdout_friends_in holdout_friends_stash holdout_friends_furnish holdout_vents
bus_stops bus_people bus_infected bus_zombies bus_route bus_voice
home_door roam_stakes roam_lose roam_air roam_zombies roam_clear other_dark roam_reset
next_kind mini_share bullets speed_percent health_percent bite_damage tackles
combat inf_way inf_m_hit inf_m_scratch inf_m_bite inf_drain inf_bar inf_hit inf_bite inf_time inf_saves
grabs struggle_way hold_seconds
air_seconds evolve_seconds stale_air windows
turn_percent max_zombies people_fear limit_on kill_limit
powers power_rest power_strength
fog nights noise noise_others
zombies_no_crime police_come police_most profile_state
look blood sick_skin show_breath silly_heads silly_backs costumes
marks real_skin skin_body torn_clothes
limbs limb_stay limb_behead limbs_state
gut_depth depth_state hole hole_state guts gut_ground guts_state
fog_clouds fog_dark fog_haze
sounds_on sound_volume sound_set zombie_voices voices_volume breathing heart_volume
voice_on voice_every
show_blips zombie_marks show_area show_finder
menu_pauses show_loaded show_hud show_result health_bars
can_oxygen can_glass can_double can_refill can_wind
rare rare_has rare_show_all rare_hazmat rare_torn rare_burnt rare_blood rare_gorethax rare_fire rare_fire_you rare_away rare_limbs
karen karen_every karen_now
quest_level quest_karen detour_route detour_pointer
detour_what detour_home detour_forget choose_ask choose_scene choose_now
]], "%s+", " "), " ") do
    EVERYDAY[key] = true
end

local extras = PAGES[1] -- where a new add-on's settings go
for _, page in PAGES do
    if page.name == "Extras" then
        extras = page
    end
end

-- Everything about co-op is in one place, on the Play page, and nowhere else. It is only there with the co-op mod.
local SOLO, COOP = "Single player", "Co-op"
local COOP_PARTS: { { string } } = { -- a heading, then its groups. One that is not in here comes last
    { "First steps", "Play together, step by step", "Saved friends", "You host: who may play", "Connection help" },
    { "In the game", "Playing together", "Going down", "Marks and shouts", "Harder with friends", "Friends in Holdout" },
    { "What you see of each other", "Friends in your game", "Friends' vehicles", "How friends move", "Shared city" },
    { "To try it alone", "Pretend friend", "Bots, to test alone", "Recordings and more" },
}
local coop_tabs: { string } = {}
local coop_there: (() -> boolean)? = nil

local Pages = { is_guest = function(): boolean
    return false
end }

Settings.switch({ tab = "Options", key = "mod_on", label = "Whole mod", help = "Off: what is going on ends, and nothing of ours is left in your game until you switch it on again. Your progress stays.", default = true, everyday = true, stays = true })
Settings.switch({ tab = "Options", key = "testing_tools", label = "Testing tools", help = "Adds a Testing page with the test buttons and the guided test. For testers.", default = false })
Settings.switch({ tab = "Options", key = "advanced", label = "Advanced", help = "Shows every setting there is. Off: only the everyday ones. What you changed keeps working.", default = false })

local cfg = Settings.values
local by_tab: { [string]: { Settings.Item } } = {}
local known: { [string]: boolean } = {} -- the groups named here

-- Call once, after everything has registered its settings.
function Pages.build()
    table.clear(by_tab)
    table.clear(known)
    local placed: { [string]: boolean } = { Play = true, Options = true, ["Friends in Holdout"] = true }
    for _, page in PAGES do
        for _, group in page.groups do
            placed[group.tab] = true
        end
    end
    for _, name in Pages.modes(true) do
        placed[TAB_OF_MODE[name] or name] = true
    end
    for tab in placed do
        known[tab] = true
    end
    local moved: { [string]: string } = {}
    for tab, keys in MOVED do
        by_tab[tab] = {}
        for _, key in keys do
            local item = Settings.item(key)
            if item ~= nil then
                moved[key] = tab
                table.insert(by_tab[tab], item)
            end
        end
    end
    for _, item in Settings.items do
        local tab = item.tab
        if by_tab[tab] == nil then
            by_tab[tab] = {}
        end
        if moved[item.key] == nil then
            table.insert(by_tab[tab], item)
        end
        if not placed[tab] then
            placed[tab] = true
            table.insert(extras.groups, { tab = tab, label = tab, help = "" })
        end
    end
end

-- One of the co-op mod's, which come while the game runs and show while `there` says so.
function Pages.add(item: Settings.Item, there: () -> boolean)
    local tab = item.tab
    if by_tab[tab] == nil then
        by_tab[tab] = {}
        ALL_EVERYDAY[tab] = true
        table.insert(coop_tabs, tab)
    end
    coop_there = there
    table.insert(by_tab[tab], item)
end

local function is_off(): boolean
    return Settings.picked("mod_on") == false
end

-- The names of the pages that can be opened now.
function Pages.names(): { string }
    if is_off() then
        return { "Play" }
    end
    local names = {}
    for _, page in PAGES do
        if not page.tools or cfg.testing_tools then
            table.insert(names, page.name)
        end
    end
    return names
end

-- The modes to choose from. The one for testing is only among them with the testing tools, or when it is picked.
local GROUPS = { "Survive", "Missions", "Free play" } -- as on the phone, see addons/phone_cards.luau
local place_of: { [string]: number } = {}
local group_of: { [string]: string } = {}
for i, mode in modes do
    place_of[mode.name] = (table.find(GROUPS, mode.group) or #GROUPS + 1) * 100 + (mode.place or i)
    group_of[mode.name] = mode.group
end
function Pages.mode_group(name: string): string?
    return group_of[name]
end
function Pages.modes(all: boolean?): { string }
    local names = {}
    for _, name in (Settings.item("mode") :: any).options do
        if name ~= TESTING or all or cfg.testing_tools or cfg.mode == TESTING then
            table.insert(names, name)
        end
    end
    table.sort(names, function(a, b)
        return (place_of[a] or 0) < (place_of[b] or 0)
    end)
    return names
end

local function line(item: Settings.Item): Row
    return { kind = "item", label = "", help = item.help, item = item }
end

-- One that is there with "Advanced" on only. A group that we don't know, such as one of a new add-on, shows all it has.
local function is_advanced(tab: string, item: Settings.Item): boolean
    return known[tab] == true and not ALL_EVERYDAY[tab] and not EVERYDAY[item.key] and item.everyday ~= true
end

-- What it shows now, and how many more there are with the switch, and how many of those you have changed.
local function settings_of(tab: string): ({ Row }, number, number)
    local list, more, changed = {}, 0, 0
    for _, item in by_tab[tab] or {} do
        if item.shown == nil or item.shown() then
            local extra = is_advanced(tab, item)
            if not extra or cfg.advanced then
                table.insert(list, line(item))
            end
            if extra then
                more += 1
                changed += if item.default ~= nil and Settings.picked(item.key) ~= item.default then 1 else 0
            end
        end
    end
    return list, more, changed
end

-- The switch itself, below whatever it shows more of.
local function add_switch(list: { Row }, more: number, changed: number)
    local item = Settings.item("advanced")
    if item ~= nil and more > 0 then
        local help = if cfg.advanced
            then "Off: only the everyday settings show. The others keep working."
            else string.format("%d more here.%s They keep working while you don't see them.", more, if changed > 0 then string.format(" You changed %d of them.", changed) else "")
        table.insert(list, { kind = "item", label = "", help = help, item = item })
    end
end

local function has_coop(): boolean
    return coop_there ~= nil and coop_there()
end

local function to_group(tab: string, label: string, help: string?, count: number?): Row
    return { kind = "group", label = label, help = help or "", tab = tab, count = count or 0 }
end

local function heading(label: string): Row
    return { kind = "heading", label = label, help = "" }
end

local function coop_rows(): { Row }
    local list = settings_of(COOP)
    if not has_coop() then
        return list
    end
    if not Pages.is_guest() then
        table.insert(list, heading("What you play"))
        table.insert(list, line(Settings.item("toggle") :: any))
        table.insert(list, line(Settings.item("mode") :: any))
        local tab = TAB_OF_MODE[cfg.mode] or cfg.mode
        local own = #settings_of(tab)
        if own > 0 and cfg.mode ~= TESTING then
            table.insert(list, to_group(tab, "Settings of this mode", "The same ones as under Single player.", own))
        end
    end
    local done: { [string]: boolean } = { [COOP] = true }
    local function add(tabs: { string }, from: number)
        for i = from, #tabs do
            local tab = tabs[i]
            local own = if done[tab] then {} else settings_of(tab)
            done[tab] = true
            if #own > 0 then
                table.insert(list, to_group(tab, tab, "", if (own[1].item :: any).kind == "info" then 0 else #own))
            end
        end
    end
    for _, part in COOP_PARTS do
        table.insert(list, heading(part[1]))
        add(part, 2)
    end
    add(coop_tabs, 1)
    return list
end

local play_rows: () -> { Row }

-- What a group holds.
function Pages.group(tab: string): { Row }
    if tab == COOP then
        return coop_rows()
    elseif tab == SOLO then
        return play_rows()
    end
    local list, more, changed = settings_of(tab)
    add_switch(list, more, changed)
    return list
end

-- To pick a mode, set it up and start it.
function play_rows(): { Row }
    local list: { Row } = {}
    for _, key in PLAY do
        local item = Settings.item(key)
        if item ~= nil then
            table.insert(list, line(item))
        end
    end
    local own, more, changed = settings_of(TAB_OF_MODE[cfg.mode] or cfg.mode)
    if #own > 0 and cfg.mode ~= TESTING then
        table.insert(list, { kind = "heading", label = cfg.mode, help = "" })
        table.move(own, 1, #own, #list + 1, list)
    end
    local shown = {}
    for _, key in PLAY do
        shown[key] = true
    end
    for _, key in ALSO do
        shown[key] = true
    end
    for _, item in by_tab.Play or {} do -- a new one
        if not shown[item.key] then
            table.insert(list, #PLAY + 1, line(item))
        end
    end
    if cfg.mode ~= TESTING then
        add_switch(list, more, changed)
    end
    return list
end

-- What is on a page.
function Pages.rows(name: string): { Row }
    local list: { Row } = {}
    if is_off() then
        local item = Settings.item("mod_on") :: Settings.Item
        return { { kind = "item", label = "", help = "Grand Theft Oxygen is switched off. Switch it on to play, and all the other settings are back too.", item = item } }
    end
    if name == "Play" then
        if not has_coop() then
            return play_rows()
        end
        return {
            to_group(SOLO, SOLO, "Pick a mode, set it up and start it."),
            to_group(COOP, "Co-op (multiplayer)", "Up to 4 of you. Host a game or join a friend's. Everything about co-op is in here."),
            heading("Right away"),
            line(Settings.item("toggle") :: any),
        }
    end
    for _, page in PAGES do
        if page.name == name then
            if page.about ~= nil then
                table.insert(list, { kind = "heading", label = page.about, help = "" })
            end
            local all_more, all_changed = 0, 0
            for _, group in page.groups do
                local count = 0
                local rows, more, changed = settings_of(group.tab)
                all_more, all_changed = all_more + more, all_changed + changed
                for _, row in rows do
                    count += if (row.item :: Settings.Item).kind == "info" then 0 else 1
                end
                if by_tab[group.tab] ~= nil and (group.there == nil or group.there()) and (#rows > 0 or more == 0) then
                    table.insert(list, { kind = "group", label = group.label, help = group.help, tab = group.tab, count = count })
                end
            end
            if name ~= "Options" then -- there it has a line of its own
                add_switch(list, all_more, all_changed)
            end
        end
    end
    if name == "Options" then
        table.insert(list, 1, line(Settings.item("mod_on") :: Settings.Item))
        table.insert(list, { kind = "reset", label = "Reset everything", help = "Settings go back to the values the mod came with. Your own presets and your progress stay." })
        for _, item in by_tab.Options do
            if item.key ~= "mod_on" then
                table.insert(list, line(item))
            end
        end
    end
    return list
end

-- The label and the help of a line, as they are now.
function Pages.label(row: Row): string
    return if row.item ~= nil then Settings.label(row.item) else row.label
end

function Pages.help(row: Row): string
    local item = row.item
    if item ~= nil and item.key == "mode" then
        return Pages.about(cfg.mode)
    end
    local also = if item ~= nil and ALSO[item.key] ~= nil then Settings.item(ALSO[item.key]) else nil
    if also == nil then
        return row.help
    end
    return row.help .. "\n" .. Settings.label(also) .. ": " .. (also.text :: () -> string)()
end

-- What a mode is, in one line.
function Pages.about(name: string): string
    for _, mode in modes do
        if mode.name == name then
            local words = string.gsub(mode.about or "", "{([%w_]+)}", function(key)
                return tostring(cfg[key])
            end)
            words = string.gsub(words, "%f[%d]1 (%a+)s%f[%A]", "1 %1") -- "1 night", not "1 nights"
            if mode.length == nil then
                return words
            end
            return mode.length .. (if mode.saved ~= nil then ", " .. mode.saved else "") .. ". " .. words
        end
    end
    return ""
end

-- Every tab name and where it went, for the guides and the tests: the page, then the group unless it is under its mode.
function Pages.groups(): { { page: string, tab: string, label: string } }
    local list = {}
    for _, page in PAGES do
        for _, group in page.groups do
            table.insert(list, { page = page.name, tab = group.tab, label = group.label })
        end
    end
    table.insert(list, { page = "Play", tab = "Friends in Holdout", label = "Friends in Holdout" })
    return list
end

return Pages
end

parts["core/events"] = function()
-- What add-ons can listen for. docs/ADDONS.md lists the events.

local Host = require("@/host")

local Events = {}

local handlers: { [string]: { (...any) -> () } } = {}
local from: { [any]: string } = {} -- the file and line each one is in
local strikes: { [any]: number } = {}

local FAILS, RESTS = 4, 5 -- times until it is dropped, and seconds in between
local failed: { [any]: number } = {}
local rests: { [any]: number } = {} -- until when
local clock = 0.0

local running_name: string?, running: any = nil, nil

function Events.on(name: string, fn: (...any) -> ())
    local list = handlers[name] or {}
    handlers[name] = list
    table.insert(list, fn)
    -- VISE has no `debug`, but an error made to look like the caller's starts with its file and line.
    local _, where = pcall(error, "", 3)
    from[fn] = string.match(tostring(where), "lib/(.-%.luau:%d+)") or tostring(where)
end

-- While this is a table, every handler's time and calls into the game are added up in it, by file and line.
Events.timed = nil :: { [string]: { seconds: number, calls: number } }?
function Events.count_calls(): number
    return 0
end

-- Set by modes/testing.luau, which says it on the screen while the testing tools are on.
function Events.on_trouble() end

local function drop(name: string, fn: any)
    local at = table.find(handlers[name], fn)
    if at ~= nil then
        local rest = table.clone(handlers[name]) -- somebody may be going through the old one
        table.remove(rest, at)
        handlers[name] = rest
    end
end

-- A handler that fails is logged and rests for a while, so one broken add-on cannot stop the mod. What went wrong is often over
-- then, such as a body whose bones the game had lost. One that fails again and again is dropped.
-- In three parts, 1 to 3, when there is too much of it for one go. `whole` is what the first one gave back.
local PARTS = { 0.0, 0.227, 0.358, 1.0 } -- of the list: the dear ones stand early in it. Measured with 150 zombies
local whole_many = 0 -- those that come in between wait for the next frame
function Events.fire_tick(step: number, part: number, whole: { any }?): { any }
    local list = whole or handlers.tick or {}
    if whole == nil then
        whole_many = #list
    end
    local from_here, to_there = math.floor(whole_many * PARTS[part] + 0.5) + 1, math.floor(whole_many * PARTS[part + 1] + 0.5)
    Events.run_all("tick", list, from_here, to_there, if part == 1 then step else 0, step)
    return list
end

function Events.fire(name: string, ...: any)
    local list = handlers[name]
    if list ~= nil then
        Events.run_all(name, list, 1, #list, if name == "tick" then (...) or 0 else 0, ...)
    end
end

-- So many of them from this one on. False when there are none left. For what would be too much for one frame.
function Events.fire_some(name: string, from_here: number, many: number): boolean
    local list = handlers[name] or {}
    if from_here > #list then
        return false
    end
    Events.run_all(name, list, from_here, math.min(#list, from_here + many - 1), 0)
    return true
end

function Events.run_all(name: string, list: { any }, from_here: number, to_there: number, passed: number, ...: any)
    clock += passed
    for i = from_here, to_there do
        local fn = list[i]
        if rests[fn] ~= nil then
            if clock < rests[fn] then
                continue
            end
            rests[fn] = nil
            Host.log(string.format("%s is tried again on '%s'", from[fn] or "an add-on", name))
        end
        local outer_name, outer = running_name, running
        running_name, running = name, fn
        local timed = Events.timed
        local began, calls = if timed ~= nil then Host.seconds() or 0 else 0, if timed ~= nil then Events.count_calls() else 0
        local ok, problem = pcall(fn, ...)
        if timed ~= nil then
            local part = name .. " " .. (from[fn] or "?")
            local one = timed[part] or { seconds = 0.0, calls = 0 }
            timed[part] = one
            local took = (Host.seconds() or 0) - began
            one.seconds += took
            one.most = math.max(one.most or 0, took)
            one.calls += Events.count_calls() - calls
        end
        if not ok then
            -- When it took too many steps, the next line already fails as well, and `running` still says who it was.
            failed[fn] = (failed[fn] or 0) + 1
            local over = failed[fn] >= FAILS
            Host.problem(string.format("%s failed on '%s' and %s: %s", from[fn] or "an add-on", name, if over then "was dropped" else string.format("rests for %d seconds", RESTS), tostring(problem)))
            if over then
                drop(name, fn)
            else
                rests[fn] = clock + RESTS
            end
            Events.on_trouble()
        end
        running_name, running = outer_name, outer
    end
end

-- After VISE has stopped the mod in the middle of a frame: says which add-on was at it. The second time that is
-- the same one, it is dropped.
function Events.stopped()
    if running == nil then
        return
    end
    local name, fn = running_name :: string, running
    running_name, running = nil, nil
    strikes[fn] = (strikes[fn] or 0) + 1
    Host.problem(string.format("it was in %s, on '%s'%s", from[fn] or "an add-on", name, if strikes[fn] > 1 then ", which is now dropped" else ""))
    if strikes[fn] > 1 then
        drop(name, fn)
    end
end

return Events
end

parts["core/settings"] = function()
-- Every setting, button and live line the mod offers. The panel and the VISE Menu page are
-- both built from this list, so whatever registers here shows up in both.

type Item = {
    kind: string, -- "number", "switch", "choice", "action" or "info"
    tab: string,
    key: string,
    label: string | () -> string,
    help: string,
    default: any,
    -- number: the panel moves from `min` to `max` by `step`; the VISE Menu goes round `presets`
    unit: string?,
    min: number?,
    max: number?,
    step: number?,
    presets: { number }?,
    options: { string }?, -- choice
    was: any, -- the default in older versions, or a list of them: a saved value that is the same follows the new one, once
    unless: { string }?, -- keys that may hold the new default already, and then the saved value stays
    renamed: { [string]: string }?, -- choice: what options were called before, for values saved then
    run: (() -> ())?, -- action
    closes: boolean?, -- action: close the panel first
    shown: (() -> boolean)?, -- not there while this says no. Only in our own screen
    text: (() -> string)?, -- info
    stays: boolean?, -- true: a reset leaves it as it is
    everyday: boolean?, -- true: also shown without Advanced, see EVERYDAY in ui/pages.luau
    has_help: boolean?, -- info: can be stepped onto, to read its help
}

local Host = require("@/host")

local Settings = {}

-- The current values, by key. Read these freely, but change them with Settings.set.
local own: { [string]: any } = {}
local fixed: { [string]: any } = {}
Settings.values = setmetatable({}, {
    __index = function(_, key)
        local value = fixed[key]
        return if value == nil then own[key] else value
    end,
    __newindex = own,
}) :: any
Settings.items = {} :: { Item }

local by_key: { [string]: Item } = {}
local listeners: { [string]: { (any) -> () } } = {}

-- Whether a setting may have this value.
function Settings.fits(item: Item, value: any): boolean
    if item.kind == "number" then
        return type(value) == "number" and value >= item.min :: number and value <= item.max :: number
    elseif item.kind == "choice" then
        return table.find(item.options :: { string }, value) ~= nil
    end
    return type(value) == "boolean"
end

-- True when another setting holds the new default already, such as the same key for something else.
local function in_use(item: any): boolean
    for _, key in item.unless or {} do
        if Host.load(key) == item.default then
            return true
        end
    end
    return false
end

local function add(kind: string, spec: any)
    assert(type(spec.key) == "string" and by_key[spec.key] == nil, "a setting needs a key of its own")
    local item: Item = table.clone(spec)
    item.kind = kind
    item.help = item.help or ""
    if kind == "number" or kind == "switch" or kind == "choice" then
        assert(Settings.fits(item, item.default), spec.key .. " has a default it does not allow")
        local saved = Host.load(item.key)
        if item.renamed ~= nil and type(saved) == "string" then
            saved = item.renamed[saved] or saved
        end
        if item.was ~= nil and Host.load("moved_" .. item.key) ~= item.default then
            if (saved == item.was or (type(item.was) == "table" and table.find(item.was, saved) ~= nil)) and not in_use(item) then
                saved = item.default
                Host.save(item.key, saved)
            end
            Host.save("moved_" .. item.key, item.default)
        end
        Settings.values[item.key] = if Settings.fits(item, saved) then saved else item.default
    end
    by_key[item.key] = item
    table.insert(Settings.items, item)
end

function Settings.number(spec: any)
    add("number", spec)
end

function Settings.switch(spec: any)
    add("switch", spec)
end

function Settings.choice(spec: any)
    add("choice", spec)
end

function Settings.action(spec: any)
    add("action", spec)
end

function Settings.info(spec: any)
    add("info", spec)
end

function Settings.on_change(key: string, fn: (any) -> ())
    local list = listeners[key] or {}
    listeners[key] = list
    table.insert(list, fn)
end

local changed: { string } = {}
local quiet_for = 0.0

function Settings.set(key: string, value: any)
    if own[key] ~= value then
        quiet_for = 0
        if table.find(changed, key) == nil then
            table.insert(changed, key)
        end
    end
    own[key] = value
    Host.save(key, value)
    for _, fn in listeners[key] or {} do
        fn(value)
    end
end

-- Holds these at a value of their own, whatever the player picked, until it is called with an empty table.
-- The daily challenge uses it, so that everyone plays by the same rules.
function Settings.fix(values: { [string]: any })
    fixed = values
end

-- What the player picked, also while it is held at something else.
function Settings.picked(key: string): any
    return own[key]
end

function Settings.item(key: string): Item?
    return by_key[key]
end

-- Whether a setting is held like that now.
function Settings.is_fixed(key: string): boolean
    return fixed[key] ~= nil
end

-- Adds something to a choice, or takes it out again. A saved pick of it counts as soon as it is there.
function Settings.allow(key: string, option: string, allowed: boolean)
    local item = by_key[key]
    local options = item.options :: { string }
    local at = table.find(options, option)
    if allowed and at == nil then
        table.insert(options, option)
        if Settings.values[key] ~= option and Host.load(key) == option then
            Settings.set(key, option)
        end
    elseif not allowed and at ~= nil then
        table.remove(options, at)
        if Settings.values[key] == option then
            Settings.set(key, item.default)
        end
    end
end

function Settings.reset()
    for _, item in Settings.items do
        if item.default ~= nil and own[item.key] ~= item.default and not item.stays then
            Settings.set(item.key, item.default)
        end
    end
end

-- Every frame. Writes to the log what was changed, once the player has settled on a value.
function Settings.tick(dt: number)
    quiet_for += dt
    if #changed > 0 and quiet_for >= 1.5 then
        local words = {}
        for _, key in changed do
            table.insert(words, key .. "=" .. tostring(own[key]))
        end
        table.clear(changed)
        Host.log("settings changed: " .. table.concat(words, ", "))
    end
end

-- Every setting that is not at its default now, for the log.
function Settings.summary(): string
    local words = {}
    for _, item in Settings.items do
        if item.default ~= nil and Settings.values[item.key] ~= item.default then
            table.insert(words, item.key .. "=" .. tostring(Settings.values[item.key]))
        end
    end
    return if #words == 0 then "settings: all at their defaults" else "settings that are not at their default: " .. table.concat(words, ", ")
end

function Settings.label(item: Item): string
    local label = item.label
    return (if type(label) == "function" then label() else label) or ""
end

return Settings
end

parts["core/game"] = function()
-- Calls into the game. A call that fails is logged once and then treated as "no answer".
-- Only use these from events, rules and menu rows; the game refuses calls made while a script loads.

local Events = require("@/core/joined_base")("core/events")
local Host = require("@/host")

local Game = {}

Game.now = 0.0 -- seconds the mod has been running
Game.NOBODY = string.rep("\0", 16)

local POPULATION_MISSION = 7
local GROUP_COP = 0xA49E591C
local WEAPON_UNARMED = 0xA2719263
local BODY_KIND = 0x4349E22B -- the game's "relax" way of falling over

-- How often these were asked for, for addons/counts.luau: what we take of the game has to be given back.
Game.tally = {
    ["MISC::_REQUEST_OUTFIT_COLLECTION"] = 0,
    ["MISC::_RELEASE_OUTFIT_COLLECTION"] = 0,
    ["MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION"] = 0,
    ["VISE::_REQUEST_MODEL_OUTFIT"] = 0,
    ["MISC::_RELEASE_OUTFIT_REQUEST"] = 0,
    ["VISE::_CREATE_OBJECT"] = 0,
    ["VISE::_CREATE_VEHICLE"] = 0,
    ["OBJECT::DELETE_OBJECT"] = 0,
    ["VEHICLE::DELETE_VEHICLE"] = 0,
    ["ENTITY::SET_ENTITY_AS_MISSION_ENTITY"] = 0,
} :: { [string]: number }
-- addons/reserved.luau puts its own here: whether the game can hold more for us.
function Game.room(_what: string): boolean
    return true
end
Game.calls = 0 -- all of them
Game.calls_now = 0
Events.count_calls = function(): number
    return Game.calls
end

local reported: { [string]: boolean } = {}
local gone: { [string]: boolean } = {} -- everybody we deleted
Game.gone = gone

-- Many parts ask the same about the same people in one frame, and the game's world stands still while a script runs. So these
-- answers are good until the frame is over, or until something is done to that person. Off outside of VISE's ticks, and with
-- the setting "Ask the game less" off.
type Kept = { at: { [any]: number }, a: { [any]: any }, b: { [any]: any }?, c: { [any]: any }? }
local function kept(three: boolean?): Kept
    return { at = {}, a = {}, b = if three then {} else nil, c = if three then {} else nil }
end
local KEPT: { [string]: Kept } = {
    ["PLAYER::PLAYER_PED_ID"] = kept(),
    ["ENTITY::DOES_ENTITY_EXIST"] = kept(),
    ["ENTITY::IS_ENTITY_DEAD"] = kept(),
    ["ENTITY::GET_ENTITY_COORDS"] = kept(true),
    ["ENTITY::GET_ENTITY_HEADING"] = kept(),
    ["ENTITY::GET_ENTITY_HEALTH"] = kept(),
    ["ENTITY::GET_ENTITY_MODEL"] = kept(),
    ["PED::IS_PED_SHOOTING"] = kept(),
    ["PED::IS_PED_RAGDOLL"] = kept(),
    ["PED::IS_PED_IN_ANY_VEHICLE"] = kept(),
    ["PED::GET_PED_RELATIONSHIP_GROUP_HASH"] = kept(),
    ["WEAPON::GET_SELECTED_PED_WEAPON"] = kept(),
    ["CAMERA::GET_FINAL_RENDERED_CAM_COORD"] = kept(true),
    ["CAMERA::GET_FINAL_RENDERED_CAM_ROT"] = kept(true),
}
local MOST_KEPT = 600 -- people, before the lists are emptied
-- These change nothing of the above. Neither does anything that only asks, which its name says.
local HARMLESS: { [string]: boolean } = {
    ["PED::SET_PED_MOVE_RATE_OVERRIDE"] = true,
    ["PED::SET_IK_TARGET"] = true,
    ["PED::SET_PED_SWEAT"] = true,
    ["PED::_SET_OUTFIT_DIRT_LEVEL"] = true,
    ["ENTITY::SET_ENTITY_NO_COLLISION_ENTITY"] = true,
    ["GRAPHICS::DRAW_LIGHT_WITH_RANGE"] = true,
    ["GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD"] = true,
    ["TASK::TASK_GO_TO_ENTITY"] = true,
}
-- And these can move others along as well.
local MOVES = { "COORDS", "ATTACH", "DETACH", "VEHICLE", "EXPLO" }
local moment = 0 -- goes up with every frame
local keeping = false
local touched: { [string]: number } = {} -- by person: the moment in which something was done to them
local all_touched: { [string]: boolean } = {} -- by name of a call: whether it can change others too

Game.saves_work = true -- the setting
Game.frame = 0 -- goes up with every part of a frame of ours

local function forget(name: string, first: any)
    local harmless = HARMLESS[name]
    if harmless == nil then
        local what = string.match(name, "::_?(%u+)_")
        harmless = what == "GET" or what == "IS" or what == "HAS" or what == "DOES"
        HARMLESS[name] = harmless
        for _, word in MOVES do
            all_touched[name] = all_touched[name] or string.find(name, word, 1, true) ~= nil
        end
    end
    if harmless then
        return
    elseif type(first) == "string" and #first == 16 and not all_touched[name] then
        touched[first] = moment
    else
        moment += 1
    end
end

-- A frame begins, or something of VISE's has changed who is there. `on` is false once our part of the frame is over.
function Game.new_moment(on: boolean?)
    moment += 1
    if on ~= nil then
        keeping = on and Game.saves_work
        Game.frame += 1
    end
end
Host.moment = Game.new_moment

local function answer(name: string, ok: boolean, ...: any): ...any
    if ok then
        return ...
    end
    if not reported[name] then
        reported[name] = true
        Host.problem("" .. name .. " failed: " .. tostring((...)))
    end
    return nil
end

local many_kept = 0

function Game.call(name: string, signature: string, ...: any): ...any
    -- In this version of the game the handle of someone deleted still leads to where they were in memory. Asking
    -- anything about them, even whether they exist, can crash it.
    local first = ...
    if first ~= nil and gone[first] then
        return nil
    end
    if keeping then
        local known = KEPT[name]
        if known == nil then
            forget(name, first)
        else
            local who = if first == nil then "" else first
            local at = known.at[who]
            if at == moment and touched[who] ~= moment then
                if known.b ~= nil then
                    return known.a[who], known.b[who], (known.c :: any)[who]
                end
                return known.a[who]
            end
            Game.calls += 1
            local ok, a, b, c = pcall(Host.call_native, name, signature, ...)
            if not ok then
                return answer(name, false, a)
            end
            if at == nil then
                many_kept += 1
                if many_kept > MOST_KEPT * 4 then
                    many_kept = 0
                    table.clear(touched)
                    for _, one in KEPT do
                        table.clear(one.at)
                        table.clear(one.a)
                        if one.b ~= nil then
                            table.clear(one.b)
                            table.clear(one.c :: any)
                        end
                    end
                end
            end
            known.at[who], known.a[who] = moment, a
            if known.b ~= nil then
                known.b[who], (known.c :: any)[who] = b, c
                return a, b, c
            end
            return a
        end
    end
    Game.calls += 1
    local times = Game.tally[name]
    if times ~= nil then
        Game.tally[name] = times + 1
        if Game.marked ~= nil and name == "ENTITY::SET_ENTITY_AS_MISSION_ENTITY" then
            Game.marked(first)
        end
    end
    return answer(name, pcall(Host.call_native, name, signature, ...))
end

function Game.valid(ped: any): boolean
    return type(ped) == "string" and #ped == 16 and ped ~= Game.NOBODY
end

function Game.exists(ped: any): boolean
    return Game.valid(ped) and Game.call("ENTITY::DOES_ENTITY_EXIST", "h->b", ped) == true
end

function Game.dead(ped: string): boolean
    return Game.call("ENTITY::IS_ENTITY_DEAD", "h->b", ped) == true
end

-- From where you look, and which way.
function Game.line_of_sight(): (number?, number, number, number, number, number)
    local cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local pitch, _, heading = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    if cx == nil or pitch == nil then
        return nil, 0, 0, 0, 0, 0
    end
    return cx, cy, cz, -math.sin(heading) * math.cos(pitch), math.cos(heading) * math.cos(pitch), math.sin(pitch)
end

-- Whether other players share this game. Then nothing of ours may hold up its time: everybody would wait.
function Game.together(): boolean
    return false -- core/coop puts its own here
end
function Game.waits(wanted: boolean): boolean
    return wanted and not Game.together()
end

function Game.in_vehicle(ped: string): boolean
    return Game.call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false) == true
end

function Game.position(ped: string): (number?, number, number)
    local x, y, z = Game.call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    return x, y or 0.0, z or 0.0
end

function Game.distance(ax: number, ay: number, az: number, bx: number, by: number, bz: number): number
    return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2)
end

function Game.kill(ped: string, killer: string)
    Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", ped, 0, killer, false, false)
end

-- Takes health from someone, with `by` as the one who did it.
function Game.damage(ped: string, amount: number, by: string)
    Game.call("PED::APPLY_DAMAGE_TO_PED", "h,i32,i32,h,b,u32->", ped, math.floor(amount), 0, by, false, WEAPON_UNARMED)
end

-- Off their feet for a moment.
function Game.knock_over(ped: string, ms: number)
    local request = buffer.create(128)
    buffer.writeu32(request, 0, BODY_KIND)
    buffer.writei32(request, 4, ms)
    buffer.writei32(request, 8, ms + 700)
    Game.call("PED::_REQUEST_RAGDOLL_FOR_PED", "h,buf->b", ped, request)
end

-- Never you. The game wouldn't do it, but from then on nothing here would ask about you any more, as if you weren't there.
local spared = 0
-- A taser stays fastened to whom it has hit. In a co-op game a friend's crashed as such a body was taken away. So while you or a
-- friend hold one, bodies wait until it is over.
local TASER, SHOCKS_FOR, WAITS_MOST = 0xF591E1D5, 5.0, 30.0 -- seconds
local STUNNED = "PED::IS_PED_BEING_STUNNED"
local shocks_until, shocks_at = -math.huge, 0.0
local waiting: { { ped: string, handle: buffer, since: number } } = {}
local leaving: { [string]: boolean } = {} -- nobody finds them any more
function Game.holds(weapon: any)
    if weapon == TASER then
        shocks_until = Game.now + SHOCKS_FOR
    end
end
local function shocked(ped: string): boolean
    return Host.has_native(STUNNED) and Game.call(STUNNED, "h,i32->b", ped, 0) == true
end

function Game.delete_ped(ped: string)
    Game.kept[ped] = nil
    if ped == Game.call("PLAYER::PLAYER_PED_ID", "->h") then
        spared += 1
        if spared <= 5 then
            local traced, trace = pcall(function()
                return debug.traceback()
            end)
            Host.log("coop: something wanted to take you away, and didn't: " .. string.sub(string.gsub(if traced then trace else "no trace", "%s+", " "), 1, 300))
        end
        return
    end
    if Game.exists(ped) then
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        local handle = buffer.create(16)
        buffer.writestring(handle, 0, ped, 16)
        if Game.now < shocks_until or shocked(ped) then
            if not leaving[ped] then
                leaving[ped] = true
                table.insert(waiting, { ped = ped, handle = handle, since = Game.now })
                Host.step("step: a body waits, somebody holds a taser")
            end
            return
        end
        gone[ped] = true
        Game.call("PED::DELETE_PED", "buf->", handle)
    end
end
Events.on("tick", function()
    if Game.now >= shocks_at or shocks_at - Game.now > 1 then
        shocks_at = Game.now + 0.2
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(player) then
            Game.holds(Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", player))
        end
    end
    for i = #waiting, 1, -1 do
        local one = waiting[i]
        if not Game.exists(one.ped) then
            table.remove(waiting, i)
            leaving[one.ped] = nil
        elseif not shocked(one.ped) and (Game.now >= shocks_until or Game.now - one.since > WAITS_MOST) then
            table.remove(waiting, i)
            leaving[one.ped], gone[one.ped] = nil, true
            Game.call("PED::DELETE_PED", "buf->", one.handle)
            return -- one a frame
        end
    end
end)

-- People of the street who are ours for as long as something has hold of them. The game tells its own people what to do and
-- updates those further away less often, and then they do not follow a movement they are asked for.
local borrowed: { [string]: boolean } = {}

function Game.borrow(ped: string)
    if Game.exists(ped) and Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", ped) ~= true then
        borrowed[ped] = true
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
    end
end

-- Somebody has become ours for good.
function Game.keep_borrowed(ped: string)
    borrowed[ped] = nil
end

-- Bodies that stay ours, so that nobody else gives them back while the bodies add-on still asks about them.
Game.kept = {} :: { [string]: boolean }

-- Gives a body back to the game to clean up.
function Game.release(ped: string)
    if not Game.kept[ped] and Game.exists(ped) then
        if Game.car_waits ~= nil and Game.car_waits(ped) then
            return
        end
        local handle = buffer.create(16)
        buffer.writestring(handle, 0, ped, 16)
        Game.call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle)
        if Game.given ~= nil then
            Game.given(ped)
        end
    end
end

-- Nothing for anybody who was not borrowed.
function Game.give_back(ped: string)
    if borrowed[ped] then
        borrowed[ped] = nil
        Game.release(ped)
    end
end

function Game.give_all_back()
    for ped in table.clone(borrowed) do
        Game.give_back(ped)
    end
end

-- Where a point in the world is on the screen, from 0 to 1, or nil when it is off screen.
--
-- Clouds of breath need this over a hundred times a frame. After a few the camera is measured instead: the game is asked for one
-- point far off, which gives how wide and high the picture is, and for one close by, which has to come out the same as our own
-- sum. If it doesn't, the game is asked for every point, as before.
local ASKS_FIRST = 4
local FAR_OFF, CLOSE_BY = 20.0, 2.0 -- metres
local OFF = 0.0015 -- of the picture: about 3 pixels in 1920
local FAILS_MOST, FAILS_REST = 30, 20.0 -- frames in a row, and seconds until it is tried again
local lens = { at = -1, asked = 0, asked_in = -1, good = false, fails = 0, rests = -1.0, told = 0, wide = 1.0, high = 1.0, x = 0.0, y = 0.0, z = 0.0, fx = 0.0, fy = 0.0, fz = 0.0, rx = 0.0, ry = 0.0, rz = 0.0, ux = 0.0, uy = 0.0, uz = 0.0 }

local ask_screen: (number, number, number) -> (number?, number)

local function out_there(ahead: number, right: number, up: number): (number, number, number)
    return lens.x + lens.fx * ahead + lens.rx * right + lens.ux * up, lens.y + lens.fy * ahead + lens.ry * right + lens.uy * up, lens.z + lens.fz * ahead + lens.rz * right + lens.uz * up
end

local function lens_works(): (boolean, string)
    local cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local pitch, roll, heading = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    if type(cx) ~= "number" or type(pitch) ~= "number" or type(roll) ~= "number" or type(heading) ~= "number" then
        return false, "no camera"
    end
    local sp, cp, sh, ch, sr, cr = math.sin(pitch), math.cos(pitch), math.sin(heading), math.cos(heading), math.sin(roll), math.cos(roll)
    lens.x, lens.y, lens.z = cx, cy, cz
    lens.fx, lens.fy, lens.fz = -sh * cp, ch * cp, sp
    local ux, uy, uz = sh * sp, -ch * sp, cp
    lens.rx, lens.ry, lens.rz = ch * cr - ux * sr, sh * cr - uy * sr, -uz * sr
    lens.ux, lens.uy, lens.uz = ch * sr + ux * cr, sh * sr + uy * cr, uz * cr
    local right, up = 0.3 * FAR_OFF / lens.wide, 0.3 * FAR_OFF / lens.high -- as wide as the picture was before
    local sx, sy = ask_screen(out_there(FAR_OFF, right, up))
    if sx == nil or sx <= 0.5 or sy >= 0.5 or sy <= 0 then
        lens.wide, lens.high = math.min(lens.wide * 2, 16), math.min(lens.high * 2, 16) -- it may be zoomed in; closer to the middle next time
        return false, "the far point is not in the picture"
    end
    lens.wide, lens.high = (sx - 0.5) * FAR_OFF / right, (0.5 - sy) * FAR_OFF / up
    right, up = -0.2 * CLOSE_BY / lens.wide, -0.25 * CLOSE_BY / lens.high
    sx, sy = ask_screen(out_there(CLOSE_BY, right, up))
    if sx == nil then
        return false, "the close point is not in the picture"
    end
    local off = math.max(math.abs(sx - 0.3), math.abs(sy - 0.75))
    return off < OFF, string.format("off by %.4f of the picture", off)
end

-- Measures the camera, once a frame.
local function look_through(): boolean
    if not keeping or Game.now < lens.rests then
        return false
    elseif lens.at == Game.frame then
        return lens.good
    end
    lens.at = Game.frame
    local good, why = lens_works()
    lens.good = good
    if good then
        lens.fails = 0
        if lens.told == 0 then
            lens.told = 1
            Host.log("screen: our own sums are right, " .. why)
        end
    else
        lens.fails += 1
        if lens.fails >= FAILS_MOST then
            lens.fails, lens.rests, lens.wide, lens.high = 0, Game.now + FAILS_REST, 1.0, 1.0
            if lens.told < 4 then
                lens.told += 2
                Host.log("screen: our own sums do not fit, so the game is asked: " .. why)
            end
        end
    end
    return lens.good
end

-- False when nothing within `range` metres of this place can be in the picture. True when that isn't known.
function Game.may_see(x: number, y: number, z: number, range: number): boolean
    if not look_through() then
        return true
    end
    local dx, dy, dz = x - lens.x, y - lens.y, z - lens.z
    local ahead = dx * lens.fx + dy * lens.fy + dz * lens.fz
    if ahead < -range then
        return false
    end
    -- How far past the sides of the picture, straight out from them.
    local side, top = 0.5 / lens.wide, 0.5 / lens.high
    local aside = math.abs(dx * lens.rx + dy * lens.ry + dz * lens.rz)
    local above = math.abs(dx * lens.ux + dy * lens.uy + dz * lens.uz)
    return (aside - ahead * side) / math.sqrt(1 + side * side) < range and (above - ahead * top) / math.sqrt(1 + top * top) < range
end

function Game.on_screen(x: number, y: number, z: number): (number?, number)
    if keeping then
        if lens.asked_in ~= Game.frame then
            lens.asked, lens.asked_in = 0, Game.frame
        end
        lens.asked += 1
        if (lens.at == Game.frame or lens.asked > ASKS_FIRST) and look_through() then
            local dx, dy, dz = x - lens.x, y - lens.y, z - lens.z
            local ahead = dx * lens.fx + dy * lens.fy + dz * lens.fz
            if ahead < 0.05 then
                return nil, 0
            end
            local sx = 0.5 + (dx * lens.rx + dy * lens.ry + dz * lens.rz) / ahead * lens.wide
            local sy = 0.5 - (dx * lens.ux + dy * lens.uy + dz * lens.uz) / ahead * lens.high
            if sx < 0 or sx > 1 or sy < 0 or sy > 1 then
                return nil, 0
            end
            return sx, sy
        end
    end
    return ask_screen(x, y, z)
end

local across, down = buffer.create(8), buffer.create(8)
ask_screen = function(x: number, y: number, z: number): (number?, number)
    if Game.call("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b", x, y, z, across, down) ~= true then
        return nil, 0
    end
    return buffer.readf32(across, 0), buffer.readf32(down, 0)
end

-- Sitting, leaning or otherwise busy with something the game gave them to do on the spot.
function Game.is_settled(ped: string): boolean
    return Game.call("PED::IS_PED_USING_ANY_SCENARIO", "h,b->b", ped, true) == true
end

function Game.is_cop(ped: string): boolean
    return Game.call("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", ped) == GROUP_COP
end

function Game.make_cop(ped: string)
    Game.call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", ped, GROUP_COP)
end

-- Takes every gun away, those in a holster too.
function Game.disarm(ped: string)
    Game.call("PED::_REMOVE_PED_ACTIVE_ITEM", "h,b,b->", ped, true, true)
    for carried = 1, 3 do -- the game's three kinds: special, small and long
        Game.call("WEAPON::_REMOVE_ALL_PED_WEAPONS_OF_CATEGORY", "h,i32,u32->", ped, carried, 0)
    end
    Game.call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", ped, WEAPON_UNARMED, true, 0, false, false, 0)
end

function Game.fight(ped: string, target: string)
    Game.call("TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", ped, target, 0, 16, 0, 0)
    Game.call("PED::SET_PED_KEEP_TASK", "h,b->", ped, true)
end

-- Gets someone who is_settled up and running from a threat. `now` skips getting up properly.
function Game.scare_up(ped: string, threat: string, now: boolean)
    if now then
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
    else
        local x, y, z = Game.position(threat)
        if x ~= nil then
            Game.call("PED::SET_PED_SHOULD_PLAY_FLEE_SCENARIO_EXIT", "h,v3,i32->b", ped, x, y, z, 0)
        end
    end
    Game.call("TASK::TASK_FLEE_PED", "h,h,i32,u64->", ped, threat, 0, 0)
end

-- Bodies that are only there for something of theirs to be seen, such as an arm on the ground. They are nobody: not to be
-- bitten or turned, whoever they look like. That they are ours isn't enough, for police of the game's script are that too.
local nobodies: { [string]: boolean } = {}
-- For the game each of them is still a living person, and the police shot at the place where one was. So they are in a group that
-- nobody has anything against, and their hands are empty: what a policeman carries hung in the air beside his arm.
local GROUP_NOBODY = Host.hash("GTO_NOBODY")
local RESPECT = 1
local NOBODIES_EVERY = 1.0 -- seconds; clothes can bring a gun along
local spare: () -> ()
local nobody_group, nobodies_at, nobodies_told = false, 0.0, 0

local function tell_of_nobody(text: string)
    nobodies_told += 1
    if nobodies_told <= 20 then
        Host.log("nobody: " .. text)
    end
end

local function leave_alone(ped: string)
    if not nobody_group then
        nobody_group = true
        Game.call("PED::ADD_RELATIONSHIP_GROUP", "u32,buf->b", GROUP_NOBODY, buffer.create(16))
        Game.call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "u32,u32,u32->", RESPECT, GROUP_NOBODY, GROUP_COP)
        Game.call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "u32,u32,u32->", RESPECT, GROUP_COP, GROUP_NOBODY)
    end
    if Game.call("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", ped) ~= GROUP_NOBODY then
        Game.call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", ped, GROUP_NOBODY)
    end
    local gun = Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", ped)
    if type(gun) == "number" and gun ~= 0 and gun ~= WEAPON_UNARMED then
        tell_of_nobody(string.format("one of our hidden bodies had 0x%08X in its hand, it is taken away", gun))
        Game.disarm(ped)
    end
end

function Game.make_nobody(ped: string)
    nobodies[ped] = true
    Game.disarm(ped) -- also what it carries without having it in its hand
    leave_alone(ped)
    Events.fire("nobody", ped)
end

Events.on("tick", function()
    if Game.now < nobodies_at then
        return
    end
    nobodies_at = Game.now + NOBODIES_EVERY
    for ped in nobodies do
        if Game.exists(ped) then
            leave_alone(ped)
        else
            nobodies[ped] = nil
        end
    end
    if next(nobodies) ~= nil then
        spare()
    end
end)

function Game.is_nobody(ped: string): boolean
    return nobodies[ped] == true
end

-- An ordinary living person on foot. Story characters and anyone another script owns are left alone,
-- except police, who often belong to the game's own police script.
function Game.is_bystander(ped: string, player: string): boolean
    return ped ~= player
        and not nobodies[ped]
        and Game.exists(ped)
        and not Game.dead(ped)
        and Game.call("PED::IS_PED_HUMAN", "h->b", ped) == true
        and Game.call("PED::IS_PED_A_PLAYER", "h->b", ped) ~= true
        and (borrowed[ped] or Game.call("ENTITY::GET_ENTITY_POPULATION_TYPE", "h->u32", ped) ~= POPULATION_MISSION)
        and (borrowed[ped] or Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", ped) ~= true or Game.is_cop(ped))
        and not Game.in_vehicle(ped)
end

-- The game answers with a pointer to a list it owns: a u32 count at +0x08 and 16-byte handles
-- from +0x28. The list is only good until the next frame, so it is copied straight away.
local out = buffer.create(16) -- the same one each time
function Game.add_people_near(ped: string, into: { [string]: boolean })
    buffer.fill(out, 0, 0)
    Game.call("PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", ped, out, -1)
    local address = buffer.readu32(out, 4) * 4294967296 + buffer.readu32(out, 0)
    if address < 0x10000 then
        return
    end
    -- In a co-op game by our own plugin: VISE's way can take 17 ms, twice for each of those we ask from.
    local all = if Game.saves_work and not Host.coop_log then Host.read_memory(address, 0x28 + 64 * 16) else nil
    local head = all or Host.peek(address, 0x28)
    if head == nil then
        return
    end
    local count = math.min(buffer.readu32(head, 0x08), 64)
    if count == 0 or buffer.readu32(head, 0x10) ~= 16 then
        return
    end
    local list = all or Host.peek(address + 0x28, count * 16)
    if list == nil then
        return
    end
    local from = if all ~= nil then 0x28 else 0
    for i = 0, count - 1 do
        local handle = buffer.readstring(list, from + i * 16, 16)
        if Game.valid(handle) and not nobodies[handle] and not leaving[handle] then
            into[handle] = true
        end
    end
end

-- Whoever near you is after one of our hidden bodies is told to stop.
spare = function()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    local near: { [string]: boolean } = {}
    Game.add_people_near(player, near)
    for officer in near do
        if Game.exists(officer) and not Game.dead(officer) and Game.is_cop(officer) then
            for ped in nobodies do
                if Game.call("PED::IS_PED_IN_COMBAT", "h,h->b", officer, ped) == true then
                    Game.call("TASK::CLEAR_PED_TASKS", "h,b->", officer, false)
                    tell_of_nobody("an officer was after one of our hidden bodies, and is told to stop")
                    break
                end
            end
        end
    end
end

local hidden, hidden_until = false, -1.0
-- Whether the game shows a loading screen or a black one, looked at twice a second.
function Game.screen_hidden(): boolean
    if Game.now >= hidden_until or Game.now < hidden_until - 1 then
        hidden_until = Game.now + 0.5
        hidden = Game.call("DLC::GET_IS_LOADING_SCREEN_ACTIVE", "->b") == true or Game.call("CAMERA::IS_SCREEN_FADED_OUT", "->b") == true
    end
    return hidden
end

return Game
end

parts["ui/panel"] = function()
-- The mod's own settings screen, built from the settings list. What is on which page is in pages.luau. A page has
-- settings and groups; a group opens in place of the page. It covers one side of the screen only.
--
-- The card, the lettering and Otis are one picture, assets/panel.png, made from art/panel.svg. The
-- game shows about 400 pieces a frame, shared by every mod, and each letter is one piece.

local Events = require("@/core/joined_base")("core/events")
local Fit = require("@/core/joined_screens")("ui/fit")
local Gore = require("@/core/joined")("core/gore")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Mouse = require("@/core/joined_screens")("ui/mouse")
local Makers = require("@/makers")
local Notices = require("@/core/joined_base")("ui/notices")
local Pages = require("@/core/joined_base")("ui/pages")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Stage = require("@/core/joined_base")("ui/stage")
local UseKey = require("@/core/joined_2")("core/use_key")

local UI = Host.screens

local OPEN_PAD = { "LB", "DPAD_DOWN" }
local SHOWN = 8 -- rows on screen at once; more than that scroll
local SURE_FOR = 3.0 -- seconds to press again before a reset is forgotten

-- Layout on a screen 1080 high.
local CARD_X, CARD_Y, CARD_W, CARD_H = 30, 20, 840, 1000
local LEFT, RIGHT = CARD_X + 48, CARD_X + 792
local TABS_Y = CARD_Y + 262
local ROWS_Y = CARD_Y + 326
local ROW_H = 62
local PICK_H = 39 -- a line in the list of modes, or less when there are many of them
local PICK_W = 470
local HELP_Y = CARD_Y + 856
local HINTS_Y = CARD_Y + 938
local SLIDER_W = 190
local SCROLLS_EVERY = 0.22 -- seconds, while the pointer rests on one of the small triangles
local BAR_X, BAR_W = RIGHT + 18, 14 -- shows where you are in a long list, and can be dragged
local BAR_TOP, BAR_H = ROWS_Y + 4, SHOWN * ROW_H - 8
local SIGN_X, SIGN_Y, SIGN_W, SIGN_H = CARD_X + CARD_W + 6, CARD_Y + 326, 270, 236 -- what it is rated, beside the card

-- The side it is on can be changed while it is open.
local function take_side()
    local wide = UI.draw.width()
    CARD_X = Stage.side(CARD_W, 30, wide)
    LEFT, RIGHT = CARD_X + 48, CARD_X + 792
    BAR_X = RIGHT + 18
    SIGN_X = if CARD_X + CARD_W + 6 + SIGN_W <= wide then CARD_X + CARD_W + 6 else CARD_X - 6 - SIGN_W
end
local GAP = 24 -- between a label and its value
local VALUE_ROOM = 520 -- the most a value may take, so that its label can still be read

local Panel = {}

if UI ~= nil then
    Settings.choice({ tab = "Keys", key = "panel_key", label = "Open this panel", help = "On a pad, hold LB and press D-pad down.", default = "END", options = { "END", "PAGEDOWN", "PAUSE", "NUMPAD1", "NUMPAD2", "F9" } })
    Settings.switch({ tab = "Keys", key = "mods_page", label = "List of all mods", help = "VISE's own page, on F7 or LB and RB. It gets in the way of your items. From the next start on.", default = false })
end

local page = "Play" -- the open page
local group: { tab: string, label: string }? = nil -- the group open on it
local list: { Pages.Row } = {} -- what is on it now
local selected = 1
local first = 1 -- the row at the top of the list
local above: { any } = {} -- where you were on the page, and in a group that holds the open one
local picking: number? = nil -- the line the list of modes is on, while it is open
local TAB_KEYS = { Q = -1, E = 1 }
local KEYS_REST = 0.25 -- seconds
local keys_rest = 0.0
local sure_left = 0.0
local tabs_at: { { x: number, w: number, name: string? } } = {} -- where the names of the pages were drawn; no name is the arrow back
local values_at: { [number]: number } = {} -- where the value of each line starts
local scroll_wait = 0.0
local went_there = false -- it was the mouse that brought the pointer onto one of them: one that lies there from before scrolls nothing
local sliding: Settings.Item? = nil -- the slider you hold

local dragging = false -- you hold the scroll bar

local screen: any = { is_open = false }
local open = false

-- How high a line in the list of modes is, so that all of them end above the help.
local function pick_height(top: number, count: number): number
    return math.min(PICK_H, math.floor((HELP_Y - 12 - top) / count))
end

-- The lines of that list: the modes, by where they stand in Pages.modes(), under the names of their groups.
type PickLine = { name: string, at: number? }
local function pick_lines(): { PickLine }
    local lines, last = {}, nil
    for i, name in Pages.modes() do
        local group_name = Pages.mode_group(name)
        if group_name ~= nil and group_name ~= last then
            table.insert(lines, { name = group_name })
        end
        last = group_name
        table.insert(lines, { name = name, at = i })
    end
    return lines
end

local function can_select(row: Pages.Row): boolean
    local item = row.item
    return row.kind ~= "heading" and (item == nil or item.kind ~= "info" or item.has_help == true)
end

-- Picking a mode, or switching the testing tools, changes what there is.
local function refresh()
    if table.find(Pages.names(), page) == nil then -- the testing tools were switched off in the VISE Menu
        page, group, picking = "Play", nil, nil
        table.clear(above)
        selected, first = 1, 1
    end
    list = if group ~= nil then Pages.group(group.tab) else Pages.rows(page)
    selected = math.clamp(selected, 1, math.max(1, #list))
end

local function move(by: number)
    for _ = 1, #list do
        selected = (selected - 1 + by) % #list + 1
        if can_select(list[selected]) then
            break
        end
    end
    first = math.clamp(first, math.max(1, selected - SHOWN + 1), selected)
    -- A line that can't be picked, such as a heading, shows with the one below it.
    if first == selected and first > 1 and not can_select(list[first - 1]) then
        first -= 1
    end
end

local function to_top()
    refresh()
    selected, first = 0, 1
    move(1)
end

local function open_page(by: number)
    local names = Pages.names()
    page = names[((table.find(names, page) or 1) - 1 + by) % #names + 1]
    group, picking = nil, nil
    table.clear(above)
    to_top()
end

local function open_group(row: Pages.Row)
    table.insert(above, { group = group, selected = selected, first = first })
    group = { tab = row.tab :: string, label = row.label }
    to_top()
end

local function close_group()
    local last = table.remove(above) or { selected = 1, first = 1 }
    group, selected, first = last.group, last.selected, last.first
    refresh()
end

local function change(item: Settings.Item, by: number)
    local value = Settings.values[item.key]
    if item.kind == "number" then
        local min, step = item.min :: number, item.step :: number
        -- Lands on whole steps, also from a preset that is between two.
        local moved = min + math.round((value + by * step - min) / step) * step
        Settings.set(item.key, math.clamp(moved, min, item.max :: number))
    elseif item.kind == "switch" then
        Settings.set(item.key, not value)
    elseif item.kind == "choice" then
        local options = if item.key == "mode" then Pages.modes() else item.options :: { string }
        Settings.set(item.key, options[((table.find(options, value) or 1) - 1 + by) % #options + 1])
    end
end

-- Q and E, straight from the keyboard. VODKA can also have them as buttons of a controller: E as the D-pad's right and
-- Q as RB, say, a frame or so late. That would change a setting, or undo the tab change. So while one of them is down,
-- and shortly after, everything sideways that does not come from the keyboard is left alone.
local function tab_keys(dt: number): (number, boolean)
    keys_rest = math.max(0, keys_rest - dt)
    local by = 0
    for key, way in TAB_KEYS do
        if Host.key_pressed(key) then
            by = way
        end
        if by == way or Host.key_held(key) then
            keys_rest = KEYS_REST
        end
    end
    return by, keys_rest > 0
end

-- The list of modes, while it is open.
local function pick_mode(input: any)
    local modes = Pages.modes()
    local at = math.min(picking :: number, #modes)
    if input.pressed("back") then
        picking = nil
    elseif input.pressed("up") then
        picking = (at - 2) % #modes + 1
    elseif input.pressed("down") then
        picking = at % #modes + 1
    elseif input.pressed("accept") then
        Settings.set("mode", modes[at])
        picking = nil
    end
end

-- Enter on a line. Returning false closes the screen.
local function accept(row: Pages.Row): boolean
    local item = row.item
    if row.kind == "group" then
        open_group(row)
    elseif row.kind == "reset" then
        if sure_left > 0 then
            sure_left = 0
            Settings.reset()
        else
            sure_left = SURE_FOR
        end
    elseif item == nil then
        return true
    elseif item.kind == "action" then
        Notices.answer()
        local run = item.run :: () -> ()
        run()
        return not item.closes
    elseif item.key == "mode" then
        picking = table.find(Pages.modes(), Settings.values.mode) or 1
        first = math.max(first, selected - 2) -- so that all of them fit below it
    elseif item.key == "mod_on" then
        local on = not Settings.values.mod_on
        Settings.set("mod_on", on)
        if on then
            to_top()
        end
        return on
    elseif item.kind ~= "number" then
        change(item, 1)
    end
    return true
end

local function go_back(): boolean
    if picking ~= nil then
        picking = nil
    elseif group ~= nil then
        close_group()
    else
        return false
    end
    return true
end

local function slide_to(item: Settings.Item, x: number)
    local min, max, step = item.min :: number, item.max :: number, item.step :: number
    local part = math.clamp((x - (RIGHT - 130 - SLIDER_W) - 3) / (SLIDER_W - 6), 0, 1)
    local value = math.clamp(min + math.round(part * (max - min) / step) * step, min, max)
    if value ~= Settings.values[item.key] then
        Settings.set(item.key, value)
    end
end

-- The rows move by one, and the pointer stays where it is.
local function scroll(by: number)
    local to = math.clamp(first + by, 1, math.max(1, #list - SHOWN + 1))
    if to ~= first then
        first = to
        selected = math.clamp(selected, first, math.min(#list, first + SHOWN - 1))
        if not can_select(list[selected]) then
            selected = if selected < first + SHOWN - 1 and selected < #list then selected + 1 else selected - 1
        end
    end
end

-- Where the block on the scroll bar is, and how high.
local function bar(): (number, number)
    local high = math.max(40, BAR_H * SHOWN / #list)
    return BAR_TOP + (BAR_H - high) * (first - 1) / math.max(1, #list - SHOWN), high
end

local function drag()
    local _, high = bar()
    local part = math.clamp((Mouse.y - BAR_TOP - high / 2) / (BAR_H - high), 0, 1)
    scroll(1 + math.round(part * (#list - SHOWN)) - first)
end

-- What the pointer is on and does. The first answer is whether that was all for this frame, the second stays false
-- only when the screen has to close.
local function point(dt: number): (boolean, boolean)
    if not Mouse.held() then
        sliding, dragging = nil, false
    end
    if Mouse.wheel() ~= 0 then
        if picking ~= nil then
            picking = math.clamp(picking + Mouse.wheel(), 1, #Pages.modes())
        else
            scroll(Mouse.wheel() * Settings.values.menu_wheel)
        end
    end
    if Mouse.went_back() then
        return true, go_back()
    elseif not Mouse.shown() then
        return false, true
    end
    local clicked = Mouse.clicked()
    if sliding ~= nil then
        slide_to(sliding, Mouse.x)
        return true, true
    end
    if dragging and #list > SHOWN then
        drag()
        return true, true
    end
    if clicked and Mouse.is_in(LEFT - 14, HINTS_Y - 12, RIGHT - LEFT + 28, 46) then
        if Mouse.x > (LEFT + RIGHT) / 2 or group ~= nil or picking ~= nil then
            return true, go_back()
        end
    end
    if clicked and picking == nil then
        for _, tab in tabs_at do
            if Mouse.is_in(tab.x, TABS_Y - 8, tab.w, 50) then
                if tab.name == nil then
                    close_group()
                elseif tab.name ~= page then
                    page = tab.name :: string
                    to_top()
                end
                return true, true
            end
        end
    end
    if picking ~= nil then
        local lines = pick_lines()
        local top = ROWS_Y + (selected - first + 1) * ROW_H + 4
        local high = pick_height(top, #lines)
        if Mouse.is_in(RIGHT - PICK_W, top, PICK_W, #lines * high) then
            local line = lines[math.clamp(math.floor((Mouse.y - top) / high) + 1, 1, #lines)]
            if line.at ~= nil and (Mouse.moved or clicked) then
                picking = line.at
            end
            if line.at ~= nil and clicked then
                Settings.set("mode", line.name)
                picking = nil
            end
        elseif clicked then
            picking = nil
        end
        return clicked, true
    end
    if clicked and #list > SHOWN and Mouse.is_in(BAR_X - 12, BAR_TOP, BAR_W + 24, BAR_H) then
        dragging = true
        drag()
        return true, true
    end
    scroll_wait = math.max(0, scroll_wait - dt)
    local by = if Mouse.is_in(CARD_X + 340, ROWS_Y - 24, 160, 24) then -1 elseif Mouse.is_in(CARD_X + 340, ROWS_Y + SHOWN * ROW_H, 160, 28) then 1 else 0
    went_there = by ~= 0 and (went_there or Mouse.moved)
    if by ~= 0 then
        if clicked or (went_there and scroll_wait <= 0) then
            scroll_wait = SCROLLS_EVERY
            scroll(by)
        end
        return clicked, true
    end
    if not Mouse.is_in(LEFT - 14, ROWS_Y, RIGHT - LEFT + 28, SHOWN * ROW_H) then
        return false, true
    end
    local i = first + math.floor((Mouse.y - ROWS_Y) / ROW_H)
    local row = list[i]
    if row == nil or not can_select(row) or not (Mouse.moved or clicked) then
        return false, true
    end
    if selected ~= i then
        selected = i
        sure_left = 0
    end
    if not clicked then
        return false, true
    end
    local item = row.item
    if item ~= nil and item.kind == "number" then
        if Mouse.x >= RIGHT - 142 - SLIDER_W and Mouse.x <= RIGHT - 118 then
            sliding = item
            slide_to(item, Mouse.x)
        end
    elseif item ~= nil and item.kind == "choice" and item.key ~= "mode" and Mouse.x < (values_at[i] or 0) + 34 and Mouse.x >= (values_at[i] or 0) - 12 then
        change(item, -1)
    else
        return true, accept(row)
    end
    return true, true
end

local mouse_broke = false

-- The same, but a fault in it costs only the mouse.
local function pointer(dt: number): (boolean, boolean)
    if mouse_broke then
        return false, true
    end
    local worked, all, stay = pcall(function(): (boolean, boolean)
        Mouse.tick(dt, UI.draw.width())
        return point(dt)
    end)
    if not worked then
        mouse_broke = true
        Mouse.hide()
        went_there = false
        Host.problem("the mouse is off in the settings: " .. tostring(all))
        return false, true
    end
    return all :: boolean, stay :: boolean
end

-- One frame of input. Returning false closes the screen.
function screen:update(dt: number): boolean
    local input = UI.input
    take_side()
    refresh()
    local all, on_screen = pointer(dt)
    if all then
        refresh()
        return on_screen
    end
    if Mouse.has_the_say() then
        input.pressed("accept")
        input.pressed("back")
        return true
    end
    sure_left = math.max(0, sure_left - dt)
    local by, only_keys = tab_keys(dt)
    refresh()
    if by == -1 or (not only_keys and input.pressed("tab_left")) then
        if picking ~= nil then
            picking = nil
        elseif group ~= nil then -- a second way back: other tools on a PC use Backspace too
            close_group()
        else
            open_page(-1)
        end
        return true
    elseif by == 1 or (not only_keys and input.pressed("tab_right")) then
        open_page(1)
        return true
    elseif picking ~= nil then
        pick_mode(input)
        refresh()
        return true
    elseif input.pressed("back") then
        if group == nil then
            return false
        end
        close_group()
        return true
    elseif input.pressed("up") then
        move(-1)
        sure_left, went_there = 0, false
    elseif input.pressed("down") then
        move(1)
        sure_left, went_there = 0, false
    end
    local row = list[selected]
    if row == nil then
        return true
    end
    local stay = true
    if input.pressed("left") and not only_keys then
        if row.item ~= nil and row.item.key ~= "mod_on" then
            change(row.item, -1)
        end
    elseif input.pressed("right") and not only_keys then
        if row.item ~= nil and row.item.key ~= "mod_on" then
            change(row.item, 1)
        end
    elseif input.pressed("accept") then
        stay = accept(row)
    end
    refresh()
    return stay
end

-- Drawing -----------------------------------------------------------------------------------------

local function words(text: string, x: number, y: number, size: number, face: string, color: { number }, more: any?)
    local options = more or {}
    options.size, options.face, options.color = size, face, color
    UI.draw.text(text, x, y, options)
end

-- Who made it. Not with the testing tools: its letters go to their tab, because the game shows only so many.
local function draw_makers(x: number, y: number)
    if not Settings.values.testing_tools then
        words("(by " .. Makers .. ")", x, y, 18, "bold", Look.INK)
    end
end

local function draw_card()
    local draw = UI.draw
    local card = draw.picture("@/assets/panel.png")
    if card ~= nil then
        draw.image(card, CARD_X, CARD_Y, CARD_W, CARD_H)
        draw_makers(LEFT + 312, CARD_Y + 192)
        return
    end
    draw.rect(CARD_X + 16, CARD_Y + 92, 808, 892, Look.INK)
    draw.rect(CARD_X + 24, CARD_Y + 100, 792, 146, Look.YELLOW)
    draw.rect(CARD_X + 24, CARD_Y + 252, 792, 724, Look.CREAM)
    words("GRAND THEFT OXYGEN", LEFT, CARD_Y + 146, 58, "heavy", Look.INK)
    draw_makers(LEFT + 4, CARD_Y + 212)
end

-- The names of the pages, or that of the open group with an arrow back.
local function draw_tabs()
    table.clear(tabs_at)
    if group ~= nil then
        UI.draw.shape("chevron_left", LEFT, TABS_Y + 5, 20, 24, Look.INK)
        local w = UI.draw.measure(group.label, 26, "heavy")
        UI.draw.rect(LEFT + 32, TABS_Y - 4, w + 24, 42, Look.INK)
        words(group.label, LEFT + 44, TABS_Y, 26, "heavy", Look.YELLOW)
        table.insert(tabs_at, { x = LEFT - 12, w = w + 68 })
        return
    end
    local names = Pages.names()
    local apart = if #names > 5 then 26 else 44
    local size = Fit.size(table.concat(names, ""), 26, "heavy", RIGHT - LEFT - apart * (#names - 1))
    local x = LEFT
    for _, name in names do
        local w = UI.draw.measure(name, size, "heavy")
        if name == page then
            UI.draw.rect(x - 12, TABS_Y - 4, w + 24, 42, Look.INK)
        end
        words(name, x, TABS_Y + (26 - size) / 2, size, "heavy", if name == page then Look.YELLOW else Look.INK)
        table.insert(tabs_at, { x = x - apart / 2, w = w + apart, name = name })
        x += w + apart
    end
end

-- Words that end at x, made smaller when they are too wide. Returns how wide they came out.
local function ending_at(text: string, x: number, mid: number, room: number, color: { number }): number
    local size, wide = Fit.size(text, 28, "heavy", room)
    words(text, x, mid - 17 * size / 28, size, "heavy", color, { align = "right" })
    return wide
end

-- Returns where it starts, seen from the left; the label has the room up to there.
local function draw_value(item: Settings.Item, mid: number): number
    local draw = UI.draw
    local value = Settings.values[item.key]
    if item.kind == "number" then
        local min, max = item.min :: number, item.max :: number
        local text = string.format(if value % 1 == 0 then "%d%s" else "%g%s", value, item.unit or "")
        ending_at(text, RIGHT - 12, mid, 106, Look.INK)
        local x = RIGHT - 130 - SLIDER_W
        local filled = (SLIDER_W - 6) * (value - min) / (max - min)
        draw.rect(x, mid - 11, SLIDER_W, 22, Look.INK)
        draw.rect(x + 3, mid - 8, SLIDER_W - 6, 16, Look.SAND)
        draw.rect(x + 3, mid - 8, filled, 16, Look.RED)
        return x
    elseif item.kind == "switch" then
        local x = RIGHT - 82
        draw.rect(x, mid - 17, 70, 34, Look.INK)
        draw.rect(x + 3, mid - 14, 64, 28, if value then Look.TEAL else Look.SAND)
        draw.rect(if value then x + 39 else x + 3, mid - 14, 28, 28, Look.INK)
        draw.rect(if value then x + 42 else x + 3, mid - 14, 25, 28, Look.CREAM)
        return x - 14 - ending_at(if value then "On" else "Off", x - 14, mid, 60, Look.INK)
    elseif item.key == "mode" then
        local w = ending_at(value, RIGHT - 44, mid, VALUE_ROOM - 80, Look.INK)
        draw.shape("tri_down", RIGHT - 36, mid - 8, 26, 16, Look.INK)
        return RIGHT - 44 - w
    elseif item.kind == "choice" then
        local w = ending_at(value, RIGHT - 44, mid, VALUE_ROOM - 80, Look.INK)
        draw.shape("chevron_right", RIGHT - 34, mid - 12, 24, 24, Look.INK)
        draw.shape("chevron_left", RIGHT - 54 - w - 24, mid - 12, 24, 24, Look.INK)
        return RIGHT - 78 - w
    elseif item.kind == "info" then
        return RIGHT - 12 - ending_at((item.text :: () -> string)(), RIGHT - 12, mid, VALUE_ROOM, Look.BLUE)
    end
    return RIGHT
end

local function draw_row(row: Pages.Row, y: number, chosen: boolean, at: number?)
    local draw = UI.draw
    local mid = y + ROW_H / 2
    if row.kind == "heading" then
        words(row.label, LEFT + 4, mid - 10, 26, "heavy", Look.BLUE)
        draw.rect(LEFT, y + ROW_H - 8, RIGHT - LEFT, 3, Look.BLUE)
        return
    end
    if chosen then
        draw.rect(LEFT - 14, y, RIGHT - LEFT + 28, ROW_H, Look.INK)
        draw.rect(LEFT - 10, y + 4, RIGHT - LEFT + 20, ROW_H - 8, Look.YELLOW)
    end
    local label = Pages.label(row)
    local ends = RIGHT
    if row.item ~= nil then
        ends = draw_value(row.item, mid)
        if at ~= nil then
            values_at[at] = ends
        end
    elseif row.kind == "group" then
        draw.shape("chevron_right", RIGHT - 34, mid - 12, 24, 24, Look.INK)
        ends = RIGHT - 44 - ending_at(if row.count == 0 then "" else tostring(row.count), RIGHT - 44, mid, 80, Look.INK)
    elseif sure_left > 0 then
        ends = RIGHT - 12 - ending_at("Press again", RIGHT - 12, mid, 300, Look.RED)
    end
    local size = Fit.size(label, 28, "bold", ends - GAP - LEFT - 4)
    words(label, LEFT + 4, mid - 17 * size / 28, size, "bold", Look.INK)
end

local function draw_rows()
    local draw = UI.draw
    for i = first, math.min(#list, first + SHOWN - 1) do
        draw_row(list[i], ROWS_Y + (i - first) * ROW_H, i == selected, i)
    end
    if first > 1 then
        draw.shape("tri_down", CARD_X + 408, ROWS_Y - 16, 24, 14, Look.INK, 180)
    end
    if first + SHOWN - 1 < #list then
        draw.shape("tri_down", CARD_X + 408, ROWS_Y + SHOWN * ROW_H + 2, 24, 14, Look.INK)
    end
    if #list > SHOWN then
        local y, high = bar()
        draw.rect(BAR_X, BAR_TOP, BAR_W, BAR_H, Look.SAND)
        draw.rect(BAR_X, y, BAR_W, high, if dragging then Look.RED else Look.INK)
    end
end

-- The list of modes hangs below its line. The lines it would cover are left out: the game shows only so many letters.
local function draw_modes(at: number)
    local draw = UI.draw
    local y = ROWS_Y
    for i = first, selected do
        draw_row(list[i], y, i == selected)
        y += ROW_H
    end
    local lines = pick_lines()
    local x = RIGHT - PICK_W
    local high = pick_height(y + 4, #lines)
    draw.rect(x - 4, y, PICK_W + 8, #lines * high + 8, Look.INK)
    draw.rect(x, y + 4, PICK_W, #lines * high, Look.CREAM)
    for i, line in lines do
        local top = y + 4 + (i - 1) * high
        if line.at == at then
            draw.rect(x, top, PICK_W, high, Look.YELLOW)
        end
        if line.at == nil then
            words(line.name, x + 20, top + (high - 22) / 2, 20, "heavy", Look.RED)
        else
            words(line.name, x + 38, top + (high - 27) / 2, 25, "bold", Look.INK)
        end
    end
end

local SIGNS = { Look.TEAL, Look.BLUE, Look.YELLOW, Look.FIRE, Look.RED }

-- Our own sign for how bloody it is, while that line is picked.
local function draw_sign()
    local level, word = Gore.level()
    if level == nil then
        return
    end
    local draw, middle = UI.draw, SIGN_X + SIGN_W / 2
    draw.rect(SIGN_X, SIGN_Y, SIGN_W, SIGN_H, Look.INK)
    draw.rect(SIGN_X + 7, SIGN_Y + 7, SIGN_W - 14, SIGN_H - 14, Look.CREAM)
    draw.rect(SIGN_X + 7, SIGN_Y + 58, SIGN_W - 14, 88, SIGNS[level])
    words("RATED", middle, SIGN_Y + 18, 28, "heavy", Look.INK, { align = "center" })
    words(string.upper(word), middle, SIGN_Y + 70, 60, "heavy", if SIGNS[level] == Look.YELLOW then Look.INK else Look.CREAM, { align = "center" })
    words("by the GTO", middle, SIGN_Y + 154, 24, "bold", Look.INK, { align = "center" })
    for i = 1, #SIGNS do
        draw.rect(middle - 92 + (i - 1) * 38, SIGN_Y + 194, 32, 14, if i <= level then SIGNS[level] else Look.SAND)
    end
end

function screen:draw(on_top: boolean)
    take_side()
    draw_card()
    draw_tabs()
    local row = list[selected]
    local help = if row ~= nil then Pages.help(row) else ""
    if picking ~= nil then
        draw_modes(picking)
        help = Pages.about(Pages.modes()[picking] or "")
    else
        draw_rows()
        if row ~= nil and row.item ~= nil and row.item.key == "gore" then
            draw_sign()
        end
    end
    words(help, LEFT, HELP_Y, if #help > 100 then 22 else 25, "plain", Look.INK, { wrap = RIGHT - LEFT }) -- three lines of 25 reach the keys
    if on_top then
        local input = UI.input
        UseKey.settle(input)
        local left, right = input.name("tab_left"), input.name("tab_right")
        local inside = picking ~= nil or group ~= nil
        if input.device ~= nil and input.device() == "pad" then
            local Keys = require("@/core/joined_extras")("ui/keys")
            Keys.line(UI.draw, input, { { if inside then "tab_left" else { "tab_left", "tab_right" }, if inside then "back" else "pages" } }, LEFT, HINTS_Y + 13, 21, Look.INK, Look.CREAM, "left", true)
            Keys.line(UI.draw, input, { { "back", "close" } }, RIGHT, HINTS_Y + 13, 21, Look.INK, Look.CREAM, "right", true)
        else
            words(if inside then left .. "  back" else left .. " / " .. right .. "  pages", LEFT, HINTS_Y, 22, "heavy", Look.INK)
            words(UseKey.closes(input) .. "  close", RIGHT, HINTS_Y, 22, "heavy", Look.INK, { align = "right" })
        end
        if not mouse_broke then
            Mouse.draw(UI.draw)
        end
    end
end

function screen:_opened()
    self.is_open = true
    sure_left = 0
    picking, sliding, dragging = nil, nil, false
    Mouse.reset()
    take_side()
    if Mouse.x < CARD_X or Mouse.x > CARD_X + CARD_W then
        Mouse.x = CARD_X + CARD_W / 2
    end
    went_there = false
    refresh()
end

function screen:_closed()
    self.is_open = false
end

function screen:open()
    UI.focus(self)
end

-- Call once, after everything has registered its settings.
function Panel.build()
    if UI == nil then
        return
    end
    Pages.build()
    to_top()
    UI.open_with(screen, { pad = OPEN_PAD })
    -- This also takes F7 and LB + RB for the page with all mods, over the first-person view of the runners and the game's own
    -- items (226). Without it other mods still have that page.
    if Settings.values.mods_page then
        UI.register("Grand Theft Oxygen", screen, { desc = "Zombie outbreak that dies out in our air." })
    end
end

-- True while the settings are open, also when something they opened, such as a keyboard, lies over them.
function Panel.is_open(): boolean
    open = UI ~= nil and UI.busy() and (open or UI.is_open(screen))
    return open
end

-- True while the panel, or anything else drawn with the kit, is on screen.
function Panel.busy(): boolean
    return UI ~= nil and UI.busy()
end

-- For add-ons, such as the app on the phone: opens the panel as soon as nothing else is on the screen.
local asked = false
local asked_modes = false
Events.on("open_settings", function(modes_first: boolean?)
    asked, asked_modes = true, modes_first == true
end)
local function open_modes()
    page, group = "Play", nil
    table.clear(above)
    to_top()
    if list[1] ~= nil and list[1].kind == "group" then -- with co-op there, the modes are one further in
        open_group(list[1])
    end
    for i, row in list do
        if row.item ~= nil and row.item.key == "mode" then
            selected = i
            picking = table.find(Pages.modes(), Settings.values.mode) or 1
        end
    end
end

function Panel.tick(dt: number)
    if UI == nil then
        return
    end
    if Host.key_pressed(Settings.values.panel_key) then
        if Shop.is_open() and UI.busy() and not UI.is_open(screen) then
            Shop.close()
        else
            UI.toggle_open(screen)
        end
        asked = false
    elseif asked and not UI.busy() and not Host.phone_is_out() then -- the list it was asked for in has closed
        asked = false
        UI.toggle_open(screen)
        if asked_modes and screen.is_open then
            open_modes()
        end
        asked_modes = false
    end
    UI.tick(dt)
end

-- Only what is drawn over the game, without the key that opens the panel.
function Panel.draw(dt: number)
    if UI ~= nil then
        UI.tick(dt)
    end
end

return Panel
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
