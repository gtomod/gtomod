-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The quests and the page to choose them, in one file, because VISE takes 256 files at most.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["quests/icons"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A round picture for everybody with a name, all in one style: on the map, beside what they say, and over their heads. Marks
-- get one with `who`, as in marks:add_coord_blip(x, y, z, { who = "Bob" }). To add somebody: art/icons.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Pictures = require("@/core/joined_extras")("quests/icon_pictures")
local Settings = require("@/core/joined_base")("core/settings")

local SIDE = 64 -- dots
local SHEET = "@/assets/choose.png" -- the large ones are below the page to choose from
local CELLS, SHEET_TOP = 17, 1440 / 1560
local SIZE = 1.5 -- on the map
local HEAD, NEAR, FAR = 1.35, 3.5, 45.0 -- metres: over their middle, and between which distances it is shown

-- `cell` is its place on the sheet, `stock` the game's own picture for a VISE that takes none of ours.
local ICONS: { [string]: { cell: number, name: string, stock: string } } = {
    bob = { cell = 0, name = "Bob the Dealer", stock = "blip_store_gun" },
    merle = { cell = 1, name = "Merle", stock = "blip_mission_unknown" },
    force = { cell = 2, name = "Dr. Gale Force", stock = "blip_secret" },
    dot = { cell = 3, name = "Dot", stock = "blip_ambient_bus_stop" },
    dale = { cell = 4, name = "Dale Pruitt", stock = "blip_ambient_store_food" },
    zero = { cell = 5, name = "Dale Pruitt, first one", stock = "blip_mission_hunter" },
    mirror = { cell = 6, name = "You?", stock = "blip_ambient_wardrobe" },
    karen = { cell = 7, name = "Krabby Karen", stock = "blip_store_ice_cream" },
    otis = { cell = 8, name = "Overtime Otis", stock = "blip_store_bar" },
    breezy = { cell = 9, name = "Captain Breezy", stock = "blip_car" },
    driver = { cell = 10, name = "The delivery", stock = "blip_car" },
    seller = { cell = 11, name = "Shop", stock = "blip_store_convenience" },
    guard = { cell = 12, name = "Guard", stock = "blip_mission_hunter" },
    base = { cell = 13, name = "Base", stock = "blip_house" },
    survivor = { cell = 14, name = "Survivor", stock = "blip_mission_unknown" },
    infested = { cell = 15, name = "Infested", stock = "blip_mission_hunter" },
    supplies = { cell = 16, name = "Supplies", stock = "blip_store_convenience" },
}
local CALLED: { [string]: string } = {
    ["bob the dealer"] = "bob",
    ["dr. gale force"] = "force",
    ["dr. force"] = "force",
    ["dale pruitt"] = "dale",
    ["krabby karen"] = "karen",
    ["overtime otis"] = "otis",
    ["captain breezy"] = "breezy",
    ["bobby"] = "bob",
}

local cfg = Settings.values
local Icons = {}

-- Which picture belongs to a name, or nil.
function Icons.of(who: any): string?
    if type(who) ~= "string" then
        return nil
    end
    local name = string.lower(who)
    name = CALLED[name] or name
    return if ICONS[name] ~= nil then name else nil
end

local function dots(name: string): string
    local picture = Pictures[name]
    local colors: { [string]: string } = {}
    for i = 0, #picture[1] // 8 - 1 do
        local rgba = {}
        for k = 0, 3 do
            rgba[k + 1] = string.char(tonumber(string.sub(picture[1], i * 8 + k * 2 + 1, i * 8 + k * 2 + 2), 16) :: number)
        end
        colors[string.char(if i < 26 then 65 + i else 71 + i)] = table.concat(rgba)
    end
    local out = {}
    for color, many in string.gmatch(picture[2], "(%a)(%d*)") do
        table.insert(out, string.rep(colors[color], if many == "" then 1 else tonumber(many) :: number))
    end
    return table.concat(out)
end

local styles: { [string]: number | boolean } = {} -- false: this VISE does not take it
local texts: { [string]: number } = {}

local function style_of(name: string): number?
    local known = styles[name]
    if known == nil then
        local ok, why = pcall(function()
            local map = (vise :: any).gameui.map
            local sprite, no = map.sprite_add("gto_icon_" .. name, { rgba = dots(name), width = SIDE, height = SIDE })
            assert(type(sprite) == "number" and sprite ~= 0, no)
            local style, neither = map.style_add("gto_icon_" .. name, { parent = vise.joaat(Host.PIN), sprite = sprite, sprite_color = 0xFFFFFF, frame_color = 0xFFFFFF, size = SIZE })
            assert(type(style) == "number" and style ~= 0, neither)
            styles[name] = style
        end)
        if not ok then
            styles[name] = false
        end
        Host.log(string.sub("icons: " .. name .. " for the map: " .. (if ok then "made" else "not made, the game's own instead: " .. tostring(why)), 1, 230))
        known = styles[name]
    end
    return if type(known) == "number" then known else nil
end

-- Called for every mark that has `who`: what it looks like, and then what the map says when you point at it.
function Host.sign(who: string, opts: any): any
    local name = Icons.of(who)
    if name == nil or not cfg.detour_name then
        return opts
    end
    local style = style_of(name)
    if style ~= nil then
        return { style = style, who = who }
    end
    local with = table.clone(opts)
    with.sprite = vise.joaat(ICONS[name].stock)
    return with
end

function Host.name_mark(id: number, who: string)
    local name = Icons.of(who)
    if name == nil then
        return
    end
    pcall(function()
        texts[name] = texts[name] or (vise :: any).gameui.text_key(ICONS[name].name)
        assert(type(texts[name]) == "number", "no text")
        Host.call_native("MAP::_BLIP_SET_TEXT_BY_HASH", "i32,u32->", id, texts[name])
    end)
end

-- On the screen. False when there is none for that name.
function Icons.draw(draw: any, who: any, x: number, y: number, size: number): boolean
    local name = Icons.of(who)
    local sheet = if name ~= nil then draw.picture(SHEET) else nil
    if name == nil or sheet == nil then
        return false
    end
    local cell = ICONS[name].cell
    draw.image(sheet, x, y, size, size, nil, { cell / CELLS, SHEET_TOP, (cell + 1) / CELLS, 1 })
    return true
end

-- Over somebody's head, `away` metres from you.
function Icons.over(draw: any, who: any, x: number, y: number, z: number, away: number)
    if away < NEAR or away > FAR or not cfg.detour_name then
        return
    end
    local sx, sy = Game.on_screen(x, y, z + HEAD)
    if sx ~= nil then
        local size = 64 - 28 * away / FAR
        Icons.draw(draw, who, sx * draw.width() - size / 2, sy * 1080 - size, size)
    end
end

return Icons
end

parts["quests/city"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The city our quests take place in: a mode that is not in the list to pick from. A mission says with City.prepare how empty
-- it is and what the zombies live by; the rest is up to the mission.

local Empty = require("@/core/joined_modes")("roam/city")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Zombies = require("@/core/zombies")

local EASY, NORMAL, HARD = "Easy", "Normal", "Hard"
local LEVELS = { -- how many come, how hard they bite, how fast they are, and seconds between two holds
    [EASY] = { many = 0.6, bite = 0.6, speed = 0.9, rest = 9, presses = 4 },
    [NORMAL] = { many = 1.0, bite = 0.8, speed = 1.0, rest = 6, presses = 6 },
    [HARD] = { many = 1.5, bite = 1.2, speed = 1.1, rest = 3, presses = 10 },
}

Settings.choice({ tab = "Quests", key = "quest_level", label = "How hard quests are", help = "How many zombies come, how fast they are and how hard they bite.", default = NORMAL, options = { EASY, NORMAL, HARD } })

local ROWS = 4 -- on the small card

local cfg = Settings.values
local rules: { [string]: any } = {}
local Mode: any = { rules = rules, alone = true, silent = true } -- no friend from the unlocks, and nobody on the police radio

local City = { NAME = "Quest" }
local spec: any = {}
local title = ""
local stats: () -> { any } = function()
    return {}
end

function City.level(): any
    return LEVELS[cfg.quest_level] or LEVELS[NORMAL]
end

-- This many zombies, for how hard it is set.
function City.many(n: number): number
    return math.max(1, math.floor(n * City.level().many * Zombies.many + 0.5))
end

-- Changes one of the numbers in core/rules.luau from here on, or gives it back with nil.
function City.rule(key: string, value: any)
    rules[key] = value
end

-- Before Outbreak.play(City.NAME). `empty` is how empty the streets are, from 0 to 1.
function City.prepare(name: string, new: any, card: () -> { any })
    title, spec, stats = name, new, card
    table.clear(rules)
    rules.limit_on = false
    rules.lose_radius = 140
    rules.police_come = false
    rules.stale_air = false
    rules.evolve_seconds = 0
    rules.hold_rest = City.level().rest
    rules.struggle_presses = math.min(cfg.struggle_presses, City.level().presses)
    rules.air_seconds = 150 -- so that one that got stuck somewhere does not hold you up
    rules.speed_percent = cfg.speed_percent * City.level().speed
    rules.bite_damage = cfg.bite_damage * City.level().bite
    for key, value in new.rules or {} do
        rules[key] = value
    end
end

function City.running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode
end

function Mode.start()
    Empty.set(spec.empty or 0.9, false)
end

function Mode.thought(player: string)
    if Game.dead(player) then
        Outbreak.finish("You are down", true) -- the quest goes on from there
    end
end

function Mode.stop()
    Empty.stop()
end

function Mode.status(): string
    return title
end

function Mode.card(): any
    local list = stats()
    if #list > ROWS then
        table.remove(list, 1) -- which mission it is
    end
    for _, row in { { "Kills", Score.kills }, { "Time", Score.time() } } do
        if #list < ROWS then
            table.insert(list, row)
        end
    end
    return { title = title, stats = list }
end

Events.on("tick", function()
    if City.running() then
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(player) then
            Empty.tick(player)
            if (spec.empty or 0.9) < 0.5 then
                return
            end
            local few = 0.18 * (1 - (spec.empty or 0.9)) -- quests are emptier than Take Back Leonida is
            Game.call("VEHICLE::SET_RANDOM_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", few)
            Game.call("VEHICLE::_SET_VEHICLE_DENSITY_MULTIPLIER_ON_ROADS_THIS_FRAME", "f32->", few)
        end
    end
end)

function City.zombies(): number
    return #Zombies.list
end

Outbreak.add(City.NAME, Mode)
Host.log("quest: the city is ready")

return City
end

parts["quests/ways"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Places that you can walk to. A street 600 metres off can be on the other side of a bay, so this goes along the streets
-- from where you are, from one spot the game names to the next, and counts the metres.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Spots = require("@/core/joined_2")("core/spots")

type Place = { x: number, y: number, z: number, heading: number }
type Spot = Place & { walked: number, away: number, lead: number }

local STEP = 45.0 -- metres
local SHORT, LONG = 15.0, 80.0 -- metres between two spots that can belong together
local SAMPLE = 8.0
local ON_ROAD = 0.7 -- this much of the way between two spots has to be road
local MOST = 140 -- spots; it happens in one frame, while the screen is black or a line is said
local CELL = 18.0
local GOOD, ENOUGH = 0.85, 0.5 -- of the metres asked for: along the streets, and as the crow flies
local CLOSE = 70.0 -- metres from a place to the street it is at
local LEAST = 0.4 -- shorter ways than that are no use

local Ways = {}

local function cell(x: number, y: number): string
    return string.format("%d %d", x // CELL, y // CELL)
end

local function is_road(a: Place, b: Place, far: number): boolean
    local all = math.max(2, math.ceil(far / SAMPLE))
    local on = 0
    for i = 1, all do
        local part = (i - 0.5) / all
        if Game.call("PATH::IS_POINT_ON_ROAD", "v3->b", a.x + (b.x - a.x) * part, a.y + (b.y - a.y) * part, a.z + (b.z - a.z) * part) == true then
            on += 1
        end
    end
    return on >= all * ON_ROAD
end

-- With `goal` it goes there instead, and only comes back with a spot close to it.
local function follow(from: Place, away: number, turn: number, goal: any?): (Spot?, number)
    local dx, dy = math.cos(turn), math.sin(turn)
    local seen = { [cell(from.x, from.y)] = true }
    local open: { Spot } = { { x = from.x, y = from.y, z = from.z, heading = from.heading, walked = 0, away = 0, lead = -math.huge } }
    local best: Spot? = nil
    local looked = 0
    while #open > 0 and looked < MOST do
        local at = 1
        for i, spot in open do
            if spot.lead > open[at].lead then
                at = i
            end
        end
        local here = table.remove(open, at) :: Spot
        looked += 1
        if goal ~= nil then
            if Game.distance(here.x, here.y, 0, goal.x, goal.y, 0) <= CLOSE then
                return here, looked
            end
        elseif here.walked >= away * GOOD and here.away >= away * ENOUGH then
            return here, looked
        end
        if best == nil or here.away > best.away then
            best = here
        end
        if here.walked < away * 1.3 then
            for i = 0, 7 do
                local way = turn + i * math.pi / 4
                local x, y, z, heading, fast = Spots.street(here.x + math.cos(way) * STEP, here.y + math.sin(way) * STEP, here.z, STEP * 0.7, 0)
                if x == nil or fast then
                    continue
                end
                local far = Game.distance(here.x, here.y, 0, x, y, 0)
                local key = cell(x, y)
                if seen[key] or far < SHORT or far > LONG then
                    continue
                end
                local new = { x = x, y = y, z = z, heading = heading, walked = here.walked + far, away = Game.distance(from.x, from.y, 0, x, y, 0), lead = if goal ~= nil then -Game.distance(x, y, 0, goal.x, goal.y, 0) else (x - from.x) * dx + (y - from.y) * dy }
                if is_road(here, new, far) then
                    seen[key] = true
                    table.insert(open, new)
                end
            end
        end
    end
    return if goal == nil then best else nil, looked
end

-- A street about `away` metres off on foot, or nil when the streets can't be followed here.
function Ways.street(x: number, y: number, z: number, away: number): Place?
    local sx, sy, sz, heading = Spots.street(x, y, z, 120)
    if sx == nil then
        return nil
    end
    local from = { x = sx, y = sy, z = sz, heading = heading }
    local first = math.random() * math.pi * 2
    local best: Spot? = nil
    local looked = 0
    for i = 0, 2 do -- three directions, or a dead end is the end of it
        local found, n = follow(from, away, first + i * math.pi * 2 / 3)
        looked += n
        if found ~= nil and (best == nil or found.away > best.away) then
            best = found
        end
        if best ~= nil and best.walked >= away * GOOD and best.away >= away * ENOUGH then
            break
        end
    end
    if best == nil or best.away < away * LEAST then
        Host.log(string.format("ways: no way of %.0f m along the streets here, %d spots looked at", away, looked))
        return nil
    end
    Host.log(string.format("ways: %.0f m asked, %.0f m along the streets, %.0f m straight, %d spots", away, best.walked, best.away, looked))
    return best
end

-- How far a place is along the streets, or nil when there is no way of up to `most` metres.
function Ways.length(from: any, to: any, most: number): number?
    local sx, sy, sz, heading = Spots.street(from.x, from.y, from.z, 120)
    if sx == nil then
        return nil
    end
    local found = follow({ x = sx, y = sy, z = sz, heading = heading }, most, math.atan2(to.y - sy, to.x - sx), to)
    return if found ~= nil then found.walked else nil
end

return Ways
end

parts["quests/kit"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What our missions are made of: people, things, lamps, fights, questions and the clock. Everything a mission puts somewhere is
-- on a list in here and goes away with Kit.stop, however the mission ends.

local City = require("@/core/joined_quests")("quests/city")
local Companion = require("@/core/joined")("core/companion")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Icons = require("@/core/joined_quests")("quests/icons")
local Kinds = require("@/core/joined_base")("core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Objects = require("@/core/joined_2")("core/objects")
local Pickups = require("@/core/joined_2")("core/pickups")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Spots = require("@/core/joined_2")("core/spots")
local Ways = require("@/core/joined_quests")("quests/ways")
local UseKey = require("@/core/joined_2")("core/use_key")
local Vehicles = require("@/core/joined_rare")("core/vehicles")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local PERSON_FROM, THING_FROM, LAMP_FROM = 62.0, 60.0, 130.0 -- metres
local TRY_EVERY = 5.0
local OWNERSHIP = 8000
local ANSWER_AFTER = 0.6 -- seconds after the list was closed without a pick
local LATE = 10 -- minutes that the clock may be off before it is set
local MIST_EVERY = 0.35
local DAY = 1440
local DRIVES = 0x104083 -- how somebody drives, from VISE's helpers
local FAR_SHARE = 0.75
local HOP, HOP_EVERY, HOPS_UP_TO, SEEN_WITHIN = 28.0, 4.0, 16.0, 70.0 -- metres, seconds, metres, metres
local MARK_MOVES = 6.0
local OTHER_WAY_AFTER = 5.0 -- seconds that a driver may stand before the other task has its turn
local drives_with = 2 -- the one in VISE's own helpers
local ORDER_EVERY, STUCK_AFTER = 4.0, 14.0 -- seconds
local PISTOL, BAT = 0x5875B5DC, 0xA856495A -- as in bob.luau

Settings.switch({ tab = "Missions", key = "quest_loan", label = "Weapons on loan", help = "Without a gun of your own you get a pistol and a bat for a quest. You keep them.", default = true })

export type Place = { x: number, y: number, z: number, heading: number?, name: string? }

local Kit = {}

local cfg = Settings.values
local spawner = Host.new_spawner()
local marks = Host.new_map_marks()
local people: { [string]: any } = {}
local things: { any } = {}
local lamps: { any } = {}
local mists: { any } = {}
local cars: { any } = {}
local picks: { any } = {} -- what lies there to pick up
local drivers: { any } = {}
local mine: { [number]: boolean } = {} -- marks on the map
local game = 0
local wave: any = nil
local question: any = nil
local clock: any = nil
local next_clock, next_mist = 0.0, 0.0
local PRESS_COUNTS = 0.4 -- seconds
local ONE_PRESS = 0.25 -- seconds in which it is still the same press
local pressed_until, deaf_until = 0.0, 0.0

local function now_player(): string?
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    return if Game.exists(player) then player else nil
end

-- Where you are, or nil.
function Kit.you(): Place?
    local player = now_player()
    if player == nil then
        return nil
    end
    local x, y, z = Game.position(player)
    return if x ~= nil then { x = x, y = y, z = z } else nil
end

function Kit.away(to: Place?): number
    local you = Kit.you()
    return if you == nil or to == nil then math.huge else Game.distance(you.x, you.y, 0, to.x, to.y, 0)
end

function Kit.between(a: Place, b: Place): number
    return Game.distance(a.x, a.y, 0, b.x, b.y, 0)
end

-- The way from one place to another, as the game turns people.
function Kit.way(from: Place, to: Place): number
    return math.atan2(-(to.x - from.x), to.y - from.y)
end

-- Places --------------------------------------------------------------------------------------------

local WIDEST, HALF_A_STREET, PAST_THE_CURB = 20.0, 7.5, 1.5 -- metres
local SAME_LEVEL = 2.5
local UNDER_A_ROAD, BRIDGE_FROM = 1.5, 4.0

-- Whether a street goes over something here: the ground is far below it.
function Kit.on_a_bridge(at: Place): boolean
    local below = Spots.under(at.x, at.y, at.z - UNDER_A_ROAD)
    return below ~= nil and below < at.z - BRIDGE_FROM
end

local function street(from: Place, away: number): Place
    local near = Ways.street(from.x, from.y, from.z, away)
    if near ~= nil then
        return near
    end
    local x, y, z, heading = Spots.street_away(from.x, from.y, from.z, away)
    if x == nil then
        return { x = from.x + away, y = from.y, z = from.z, heading = 0 }
    end
    return { x = x, y = y, z = z, heading = heading }
end

-- A street about so far from here on foot, and no bridge if there is any other. Always something: where the streets can't be
-- followed it is one that far off as the crow flies, and with no street around a point that far off.
function Kit.street(from: Place, away: number): Place
    local first = street(from, away)
    if not Kit.on_a_bridge(first) then
        return first
    end
    for _, part in { 0.8, 1.2, 0.6, 1.4 } do
        local other = street(from, away * part)
        if not Kit.on_a_bridge(other) then
            return other
        end
    end
    Host.log("quest: nothing but bridges here")
    return first
end

-- The street closest to a place, or the place itself.
function Kit.at_street(at: Place, within: number): Place
    local x, y, z, heading = Spots.street(at.x, at.y, at.z, within)
    local first = if x ~= nil then { x = x, y = y, z = z, heading = heading } else at
    if x == nil or not Kit.on_a_bridge(first) then
        return first
    end
    for i = 0, 7 do
        local turn = i * math.pi / 4
        x, y, z, heading = Spots.street(at.x + math.cos(turn) * within * 0.7, at.y + math.sin(turn) * within * 0.7, at.z, within * 0.6)
        if x ~= nil then
            local other = { x = x, y = y, z = z, heading = heading }
            if not Kit.on_a_bridge(other) then
                return other
            end
        end
    end
    return first
end

local ROOFS = { 12.0, 30.0, 80.0 }
local CHECKED_FROM = 75.0

local function has_a_roof(x: number, y: number, z: number): boolean
    for _, up in ROOFS do -- from inside of a tall building it finds only a floor
        local top = Spots.under(x, y, z + up)
        if top ~= nil and top > z + 1.8 then
            return true
        end
    end
    return false
end

local function on_the_road(x: number, y: number, z: number): boolean
    return Game.call("PATH::IS_POINT_ON_ROAD", "v3->b", x, y, z) == true
end

-- Places for people on foot are looked at again when you come close, and once more closer up: far away the game knows no
-- roofs, no lanes and no fences.
local CLOSER = 40.0 -- metres
local on_foot: { [any]: number } = setmetatable({}, { __mode = "k" }) :: any -- how close you have to be for the next look
local next_check = 0.0

local function for_feet(at: Place): Place
    on_foot[at] = CHECKED_FROM
    return at
end

local CELL, CELLS = 3.0, 24 -- metres, and how many spots it looks at
local ENOUGH = 8 -- spots, when the game knows only a part of what is around
local BARRIER = 1.0 -- metres: what is lower you climb over
local STEP_UP = 1.6 -- metres from one spot to the next
local CITY = 1 + 16 -- of what a line can hit: the city and things, no cars and no people
local ALSO_GLASS_AND_MESH = 4 -- the usual 7 looks through a wire fence
local LEVEL = 0.8

local function walled(a: Place, b: Place): boolean
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", a.x, a.y, a.z + BARRIER, b.x, b.y, b.z + BARRIER, CITY, Game.NOBODY, ALSO_GLASS_AND_MESH)
    if type(test) ~= "number" or test == 0 then
        return false
    end
    local hit, at, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    return Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, at, normal, entity, false) == 2 and buffer.readi32(hit, 0) ~= 0
end

-- Whether there is no way on foot from here to the street: it feels its way there, round fences and walls. False too when
-- the game doesn't know the ground or the street here yet.
local function cut_off(from: Place): boolean
    local sx, sy, _, _, fast = Spots.street(from.x, from.y, from.z, 60)
    if sx == nil or fast then
        return false
    end
    local open: { any } = { { x = from.x, y = from.y, z = from.z, left = Game.distance(from.x, from.y, 0, sx, sy, 0) } }
    local seen = { ["0 0"] = true }
    open[1].i, open[1].j = 0, 0
    local dark = false -- some of it isn't loaded
    for looked = 1, CELLS do
        local best = 1
        for n, spot in open do
            if spot.left < open[best].left then
                best = n
            end
        end
        local here = table.remove(open, best)
        if here == nil then
            return not dark or looked > ENOUGH -- shut in
        elseif here.left <= CELL + 0.5 or on_the_road(here.x, here.y, here.z) then
            return false
        end
        for i = -1, 1 do
            for j = -1, 1 do
                local key = string.format("%d %d", here.i + i, here.j + j)
                if not seen[key] then
                    local x, y = here.x + i * CELL, here.y + j * CELL
                    local floor = Spots.under(x, y, here.z + STEP_UP + 0.2)
                    if floor == nil then
                        dark = true
                        continue
                    end
                    local there = { x = x, y = y, z = floor, i = here.i + i, j = here.j + j, left = Game.distance(x, y, 0, sx, sy, 0) }
                    if math.abs(floor - here.z) <= STEP_UP and not walled(here, there) then
                        seen[key] = true
                        table.insert(open, there)
                    end
                end
            end
        end
    end
    return true
end

-- What is wrong with a place for somebody on foot, or nil. Nil too when the game doesn't know the ground there yet.
local function trouble(at: Place): string?
    local floor = Spots.under(at.x, at.y, at.z + 1.2)
    if floor == nil then
        return nil
    elseif on_the_road(at.x, at.y, at.z) then
        return "on a lane"
    elseif has_a_roof(at.x, at.y, at.z) then
        return "in a building"
    elseif at.z - floor > SAME_LEVEL then
        return "above the ground"
    elseif Spots.is_perch(at.x, at.y, floor) then
        return "on a wall"
    elseif Spots.level(at.x, at.y, at.z + 1.2) < LEVEL then
        return "on a slope"
    elseif cut_off({ x = at.x, y = at.y, z = floor }) then
        return "behind a fence"
    end
    return nil
end

-- What stands beside a place goes along when the place moves.
local function goes_with(at: any, moved: () -> ())
    at.tied = at.tied or {}
    table.insert(at.tied, moved)
end

-- Whether it is only a strip between two halves of a road: further out in the same direction (dx, dy) cars go again.
local STRIP = 16.0
local function on_a_strip(x: number, y: number, z: number, dx: number, dy: number): boolean
    for more = 2, STRIP, 2 do
        if on_the_road(x + dx * more, y + dy * more, z) then
            return true
        end
    end
    return false
end

-- The side of the street closest to a place, out of the way of what drives there, and not the strip in the middle if there is
-- any other.
function Kit.roadside(at: Place): Place
    local x, y, z, heading = Spots.street(at.x, at.y, at.z, 60)
    if x == nil then
        return at
    end
    local strip: Place?, poor: Place? = nil, nil
    local function out_there(dx: number, dy: number, from: number): Place?
        for more = 0, 3 do -- a crossing is wider
            local far = from + more * 2.5
            local sx, sy = x + dx * far, y + dy * far
            if not on_the_road(sx, sy, z) then
                local found = { x = sx, y = sy, z = z, heading = heading }
                if on_a_strip(sx, sy, z, dx, dy) then
                    strip = strip or found
                elseif trouble(found) == nil then
                    return found
                else
                    poor = poor or found
                end
                return nil
            end
        end
        return nil
    end
    local side_x, side_y, curb = math.cos(heading), math.sin(heading), HALF_A_STREET
    local out = buffer.create(16)
    if Game.call("PATH::GET_POSITION_BY_SIDE_OF_ROAD", "v3,i32,buf->b", x, y, z, 0, out) == true then
        local dx, dy = buffer.readf32(out, 0) - x, buffer.readf32(out, 4) - y
        local far = math.sqrt(dx * dx + dy * dy)
        if far > 1 and far < WIDEST then
            side_x, side_y, curb = dx / far, dy / far, far + PAST_THE_CURB
        end
    end
    local found = out_there(side_x, side_y, curb) or out_there(-side_x, -side_y, curb) or out_there(-side_x, -side_y, curb + STRIP * 0.5)
    if found == nil and poor == nil and strip ~= nil then
        Host.log("quest: only the middle of a road here")
    end
    return for_feet(found or poor or strip or { x = x + side_x * HALF_A_STREET, y = y + side_y * HALF_A_STREET, z = z, heading = heading })
end

local ROOM, ROOM_FOR_A_CAN = 1.6, 0.6 -- metres between the middle of one and the next

-- Whether nobody and nothing of ours stands there yet, so that nobody ends up on top of a fan. `but` doesn't count.
local function is_free(x: number, y: number, z: number, but: any?): boolean
    local function near(at: Place, room: number): boolean
        return math.abs(at.z - z) < 4 and Game.distance(x, y, 0, at.x, at.y, 0) < room
    end
    for _, p in people do
        if p ~= but and near(p.at, ROOM) then
            return false
        end
    end
    for _, t in things do
        if t ~= but and near(t.at, if string.find(t.models[1], "_can_", 1, true) ~= nil then ROOM_FOR_A_CAN else ROOM) then
            return false
        end
    end
    return true
end

-- A step or two aside when somebody or something already stands there. The table stays the same, so whoever uses it goes along.
local function step_aside(at: Place, but: any?)
    if is_free(at.x, at.y, at.z, but) then
        return
    end
    for _, far in { ROOM + 0.2, ROOM * 2 } do
        for i = 0, 7 do
            local turn = i * math.pi / 4
            local x, y = at.x + math.cos(turn) * far, at.y + math.sin(turn) * far
            if is_free(x, y, at.z, but) and not on_the_road(x, y, at.z) and Spots.is_open_way(at.x, at.y, x, y, at.z + 1) then
                Host.log(string.format("quest: %.1f m aside, something stood there", far))
                at.x, at.y = x, y;
                (at :: any).moves = "once" -- its mark goes along
                return
            end
        end
    end
end

local LOOKS = 4 -- so many bad ones, and it takes the side of the street

local function somewhere_near(at: Place, away: number): Place
    local roof = has_a_roof(at.x, at.y, at.z)
    local bad = 0
    for _ = 1, 12 do
        local x, y, z = Spots.around(at.x, at.y, at.z, away)
        if x ~= nil and math.abs(z - at.z) <= SAME_LEVEL and (roof or not has_a_roof(x, y, z)) and not on_the_road(x, y, z) and Game.distance(x, y, 0, at.x, at.y, 0) > 1 and is_free(x, y, z) then
            local found = { x = x, y = y, z = z }
            if roof then
                return found
            elseif trouble(found) == nil then
                return for_feet(found)
            end
            bad += 1
            if bad >= LOOKS then
                break
            end
        end
    end
    if not roof then
        local side = Kit.roadside(at)
        on_foot[side] = nil
        if side ~= at and is_free(side.x, side.y, side.z) and Game.distance(side.x, side.y, 0, at.x, at.y, 0) <= away + WIDEST then
            return for_feet({ x = side.x, y = side.y, z = side.z })
        end
    end
    local turn = math.random() * math.pi * 2 -- never the very same spot, or two people stand on each other
    local aside = math.min(away, 3)
    for _ = 1, 7 do
        if is_free(at.x + math.cos(turn) * aside, at.y + math.sin(turn) * aside, at.z) then
            break
        end
        turn += math.pi / 4
    end
    local last = { x = at.x + math.cos(turn) * aside, y = at.y + math.sin(turn) * aside, z = at.z }
    return if roof then last else for_feet(last)
end

local put: (at: Place, new: Place, why: string) -> ()

-- Somewhere near a place where you can get to: on the same level, and in the open unless the place itself has a roof. It
-- goes along when that place moves. When `at` is only a point near one, `with` is the place it belongs to.
function Kit.beside(at: Place, away: number, with: Place?): Place
    local found = somewhere_near(at, away)
    local to = with or at
    local dx, dy = at.x - to.x, at.y - to.y
    goes_with(to, function()
        local new = somewhere_near({ x = to.x + dx, y = to.y + dy, z = to.z }, away)
        on_foot[new] = nil
        put(found, new, "with what it stands beside")
    end)
    return found
end

-- A place that you see right now, up to so many metres before your eyes, where nothing stands between. Indoors too.
function Kit.in_view(away: number): Place?
    local you = Kit.you()
    local cx, _, _, dx, dy = Game.line_of_sight()
    if you == nil or cx == nil then
        return nil
    end
    local long = math.sqrt(dx * dx + dy * dy)
    if long < 0.05 then
        return nil
    end
    dx, dy = dx / long, dy / long
    for _, far in { away, away * 0.75, away * 0.5 } do
        for _, turn in { 0, 0.25, -0.25, 0.5, -0.5 } do
            local ox, oy = dx * math.cos(turn) - dy * math.sin(turn), dx * math.sin(turn) + dy * math.cos(turn)
            local x, y = you.x + ox * far, you.y + oy * far
            if Spots.is_open_way(you.x, you.y, x, y, you.z) and Spots.open_for(you.x, you.y, you.z, ox, oy, far + 0.6) > far + 0.5 then
                return { x = x, y = y, z = Spots.under(x, y, you.z + 0.5) or you.z - 1 }
            end
        end
    end
    return nil
end

-- Moves a place. The table stays the same, so whoever uses it goes along, and so does what is there already.
function put(at: Place, new: Place, why: string)
    Host.log(string.format("quest: a place moves %.0f m, it was %s", Kit.between(new, at), why))
    at.x, at.y, at.z = new.x, new.y, new.z;
    (at :: any).moves = "once" -- its mark goes along
    for _, t in things do
        if t.at == at and t.object ~= nil then
            Objects.remove(t.object)
            t.object = nil -- made again at the new place
        end
    end
    for _, p in people do
        if p.at == at and p.ped ~= nil and Game.exists(p.ped) then
            Game.delete_ped(p.ped)
            p.ped, p.next_try = nil, 0.0
        end
    end
    for _, pick in picks do
        if pick.at == at and not pick.taken then
            Pickups.remove(pick.lies)
            pick.lie()
        end
    end
    for _, moved in (at :: any).tied or {} do
        moved()
    end
end

local FURTHEST = 45.0 -- metres that a place may move
local ALONG = { 0, 14, -14, 28, -28 }

-- The closest good side of the street, a bit up or down the road too.
local function better(at: Place): Place?
    local x, y, z, heading = Spots.street(at.x, at.y, at.z, 60)
    if x == nil then
        return nil
    end
    for _, along in ALONG do
        local new = Kit.roadside({ x = x - math.sin(heading) * along, y = y + math.cos(heading) * along, z = z })
        on_foot[new] = nil
        if Kit.between(new, at) < FURTHEST and is_free(new.x, new.y, new.z) and trouble(new) == nil then
            return new
        end
    end
    return nil
end

local function check_places(you: Place)
    if Game.now < next_check then
        return
    end
    next_check = Game.now + 0.25
    for at, within in on_foot do
        local far = Kit.between(you, at)
        if far >= within or (far > 12 and Spots.under(at.x, at.y, at.z + 1.2) == nil) then
            continue -- another time
        end
        on_foot[at] = if within > CLOSER then CLOSER else nil
        local why = if far > 12 then trouble(at) else nil -- never under your feet
        if why ~= nil then
            local new = better(at)
            if new ~= nil then
                put(at, new, why)
            else
                Host.log(string.format("quest: a place is %s, and there is no better one within %d m", why, FURTHEST))
            end
        end
        return -- one at a time
    end
end

-- So many metres from a place, for a thing that must not stand on the spot itself.
function Kit.next_to(at: Place, away: number): Place
    local turn = at.heading or 0 -- along the street, not onto it
    local found = { x = at.x - math.sin(turn) * away, y = at.y + math.cos(turn) * away, z = at.z, heading = at.heading }
    goes_with(at, function()
        put(found, { x = at.x - math.sin(turn) * away, y = at.y + math.cos(turn) * away, z = at.z }, "with what it stands beside")
    end)
    return found
end

-- The closest one of a list of { x, y, z, name }, no closer than `least`, or nil.
function Kit.closest(list: any, from: Place, least: number, most: number): Place?
    local place = Spots.closest(list, from.x, from.y, least, most)
    return if place ~= nil then { x = place[1], y = place[2], z = place[3], name = (place :: any)[4] } else nil
end

-- A place on the straight line between two, `share` of the way, moved to a street.
function Kit.on_the_way(a: Place, b: Place, share: number): Place
    return Kit.at_street({ x = a.x + (b.x - a.x) * share, y = a.y + (b.y - a.y) * share, z = a.z + (b.z - a.z) * share }, 60)
end

-- Where you stand when a mission begins: beside the street, if the place is on it.
function Kit.off_the_road(at: Place): Place
    if not on_the_road(at.x, at.y, at.z) then
        return at
    end
    local side = Kit.roadside(at)
    on_foot[side] = nil
    if Kit.between(side, at) > 30 or trouble(side) ~= nil then
        return at
    end
    return { x = side.x, y = side.y, z = side.z, heading = at.heading }
end

function Kit.mark(at: Place, color: number?, scale: number?, who: string?): number?
    local id = marks:add_coord_blip(at.x, at.y, at.z, { color = color or Host.MARK_YELLOW, scale = scale or 1.0, who = who })
    if id ~= nil then
        mine[id] = true
    end
    return id
end

function Kit.ring(at: Place, radius: number): number?
    local id = marks:add_radius_blip(at.x, at.y, at.z, radius)
    if id ~= nil then
        mine[id] = true
    end
    return id
end

function Kit.unmark(id: number?)
    if id ~= nil and mine[id] then
        mine[id] = nil
        marks:remove_blip(id)
    end
end

-- People --------------------------------------------------------------------------------------------

-- `looks` gives the game's own people to use instead of our character of that name, or nil.
function Kit.model_of(who: any): string?
    local looks = if who.looks ~= nil then who.looks() else nil
    return if looks ~= nil then Kinds.character(who.name .. ", as one of the game's people", looks) else Kinds.character(who.name, who.stand_ins)
end

-- Somebody of the story at a place. They appear when you come close, stand there, and nothing happens to them. `who` has
-- a name and stand_ins, as in bob.luau.
function Kit.person(id: string, who: any, at: Place)
    Kit.off(id)
    people[id] = { who = who, at = at, heading = at.heading, ped = nil, coming = false, next_try = 0.0, looks = true, plain = who.plain }
    if at.who == nil then
        at.who = who.name -- also when it is where you are to go
    end
end

local function bring(p: any)
    local model = Kit.model_of(p.who)
    if model == nil then
        return
    end
    p.coming, p.next_try = true, Game.now + TRY_EVERY
    step_aside(p.at, p) -- places can have moved since they were picked
    local this_game = game
    spawner:spawn_async({ model = model, x = p.at.x, y = p.at.y, z = p.at.z, behavior = "none", timeout_ms = OWNERSHIP }, function(ped: string?, problem: string?)
        p.coming = false
        if ped == nil then
            Host.problem(p.who.name .. " could not appear: " .. tostring(problem))
            return
        end
        spawner:untrack(ped)
        if this_game ~= game or p.gone then
            Game.delete_ped(ped)
            return
        end
        p.ped = ped
        if not p.plain then
            Game.make_nobody(ped) -- zombies leave them alone
            Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
        else
            Zombies.add_target(ped) -- one that a script made is nobody to bite otherwise
        end
        Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
        Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, 634, true) -- no chatting
        Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
        if p.heading ~= nil then
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, math.atan2(math.sin(p.heading), math.cos(p.heading)))
        else
            Kit.look(p)
        end
        Host.log("quest: " .. p.who.name .. " is there")
    end)
end

function Kit.is_there(id: string): boolean
    local p = people[id]
    return p ~= nil and p.ped ~= nil and Game.exists(p.ped)
end

function Kit.ped(id: string): string?
    return if Kit.is_there(id) then people[id].ped else nil
end

-- Where they stand, or where they are going to.
function Kit.at(id: string): Place?
    local p = people[id]
    if p == nil then
        return nil
    elseif p.ped ~= nil and Game.exists(p.ped) then
        local x, y, z = Game.position(p.ped)
        if x ~= nil then
            return { x = x, y = y, z = z, who = p.who.name }
        end
    end
    return p.at
end

-- Whether you have them before your eyes: close by, on the screen, and nothing in between.
function Kit.sees(id: string, within: number): boolean
    local ped, player, you = Kit.ped(id), now_player(), Kit.you()
    if ped == nil or player == nil or you == nil then
        return false
    end
    local x, y, z = Game.position(ped)
    if x == nil or Game.distance(x, y, z, you.x, you.y, you.z) > within then
        return false
    end
    local sx, sy = Game.on_screen(x, y, z + 0.5)
    return sx ~= nil and sx > 0.08 and sx < 0.92 and sy > 0.05 and sy < 0.95
        and Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", player, ped, true, false) ~= false
end

-- Everybody's picture over their head.
function Kit.signs(draw: any)
    local you = Kit.you()
    for _, p in people do
        if you ~= nil and p.ped ~= nil and Game.exists(p.ped) then
            local x, y, z = Game.position(p.ped)
            if x ~= nil then
                Icons.over(draw, p.who.name, x, y, z, Game.distance(x, y, z, you.x, you.y, you.z))
            end
        end
    end
end

-- Turns somebody to you.
function Kit.look(who: any)
    local p = if type(who) == "string" then people[who] else who
    local you = Kit.you()
    if p ~= nil and you ~= nil and p.ped ~= nil and Game.exists(p.ped) then
        local x, y = Game.position(p.ped)
        if x ~= nil then
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", p.ped, math.atan2(-(you.x - x), you.y - y))
        end
    end
end

-- They come after you from now on, or stand still again.
function Kit.walks(id: string, on: boolean)
    local ped, player = Kit.ped(id), now_player()
    if ped ~= nil and player ~= nil then
        if on then
            Game.call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", ped, player, -1, 2.0, 1.0)
        else
            Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
        end
    end
end

function Kit.off(id: string)
    local p = people[id]
    if p ~= nil then
        people[id] = nil
        p.gone = true
        if p.ped ~= nil and Game.exists(p.ped) then
            Game.delete_ped(p.ped)
        end
    end
end

-- They stay in the city but no longer belong to the story: it gets their ped.
function Kit.let_go(id: string): string?
    local p = people[id]
    people[id] = nil
    if p == nil or p.ped == nil or not Game.exists(p.ped) then
        return nil
    end
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", p.ped, false)
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", p.ped, false)
    return p.ped
end

-- Things --------------------------------------------------------------------------------------------

-- Puts one of the game's objects somewhere, the first of these it has. With `heading` it stands straight. It is only made
-- once you are close, because further off the ground may not be there.
function Kit.thing(models: any, at: Place, heading: number?): any
    local t = { models = if type(models) == "string" then { models } else models, at = at, heading = heading, object = nil }
    table.insert(things, t)
    return t
end

function Kit.take_away(t: any)
    local at = table.find(things, t)
    if at ~= nil then
        table.remove(things, at)
    end
    if t.object ~= nil then
        Objects.remove(t.object)
        t.object = nil
    end
end

local function first_of(models: { string }): string
    for _, model in models do
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
            return model
        end
    end
    return models[1]
end

local SHELTERS = { "prop_am_busstop_02a", "prop_am_busstop_03a", "prop_am_busstop_04a" }
local SIGN = "prop_am_sign_busstop_02a"

-- A bus stop to see from the wheel: a shelter behind those who wait at `at`, and a sign beside them.
function Kit.bus_stop(at: Place, road: Place, kind: number)
    local function where(): (Place?, Place, number)
        local x, y = road.x, road.y
        local sx, sy = Spots.street(at.x, at.y, at.z, 30) -- it can have moved up the road
        if sx ~= nil and Game.distance(at.x, at.y, 0, x, y, 0) > WIDEST then
            x, y = sx, sy
        end
        local dx, dy = at.x - x, at.y - y
        local far = math.sqrt(dx * dx + dy * dy)
        if far <= 1 then
            return nil, at, 0
        end
        dx, dy = dx / far, dy / far
        return { x = at.x + dx * 3, y = at.y + dy * 3, z = at.z }, { x = at.x - dy * 4, y = at.y + dx * 4, z = at.z }, math.atan2(dx, -dy)
    end
    local shelter_at, sign_at, turn = where()
    if shelter_at ~= nil then
        local shelter = Kit.thing(SHELTERS[(kind - 1) % #SHELTERS + 1], shelter_at, turn)
        local sign = Kit.thing(SIGN, sign_at, turn)
        Kit.lamp(at, { 255, 220, 150 }, 12)
        goes_with(at, function()
            local new, new_sign, new_turn = where()
            if new ~= nil then
                shelter.heading, sign.heading = new_turn, new_turn
                put(shelter_at, new, "with its bus stop")
                put(sign_at, new_sign, "with its bus stop")
            end
        end)
    end
end

function Kit.lamp(at: Place, color: { number }, reach: number?): any
    local lamp = { at = at, color = color, reach = reach or 14.0, on = true }
    table.insert(lamps, lamp)
    return lamp
end

-- Bad air that hangs about a place.
function Kit.mist(at: Place, reach: number, color: { number }?): any
    local mist = { at = at, reach = reach, color = color or Look.BREATH_DEEP, on = true }
    table.insert(mists, mist)
    return mist
end

-- Something to walk over. `taken` runs once.
function Kit.pick_up(at: Place, model: string, taken: () -> (), color: { number }?)
    local pick: any = { at = at, taken = false }
    function pick.lie()
        pick.lies = Pickups.add({
            x = at.x,
            y = at.y,
            z = at.z,
            model = model,
            color = color or Look.YELLOW,
            on_take = function(): boolean
                pick.taken = true
                taken()
                return true
            end,
        })
    end
    pick.lie()
    table.insert(picks, pick)
end

-- A vehicle that stands at a place, for you to take or to look at. The first of these models the game has.
-- It goes up to `within` metres aside when something stands there, and `at` goes along.
function Kit.car(models: { string }, at: Place, within: number?): any
    local model = first_of(models)
    local car: any = { model = model, at = at, within = within or 30, vehicle = nil, next_look = 0.0, asked = false }
    table.insert(cars, car)
    return car
end

-- One that you stand in without a seat holds on to you, so that you cannot be brought away. Only while it is dark.
function Kit.out_of_the_bus(player: string)
    local you = Kit.you()
    if you == nil or Game.in_vehicle(player) then
        return
    end
    for i = #cars, 1, -1 do
        local vehicle = cars[i].vehicle
        if vehicle ~= nil and Game.exists(vehicle) then
            local x, y, z = Game.position(vehicle)
            if x ~= nil and Game.distance(x, y, z, you.x, you.y, you.z) < 9 then
                Host.log("quest: the parked one that you stand at is taken away")
                Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", vehicle, true, true)
                local handle = buffer.create(16)
                buffer.writestring(handle, 0, vehicle, 16)
                Game.gone[vehicle] = true
                Game.call("VEHICLE::DELETE_VEHICLE", "buf->", handle)
                table.remove(cars, i)
            end
        end
    end
end

-- On its wheels, in case it came down on an edge. Only while nobody has used it.
local function stand_up(car: any)
    if Game.now > (car.watched_till or 0) or Game.now < car.next_look or not Game.exists(car.vehicle) then
        return
    end
    car.next_look = Game.now + 0.5
    if Kit.tipped(car.vehicle) then
        Host.log("quest: the " .. car.model .. " lay on its side, so it is put on its wheels")
        Game.call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", car.vehicle, true, 0, true)
    end
end

local function look_after(car: any, you: Place)
    if car.vehicle ~= nil then
        stand_up(car)
    end
    if car.vehicle ~= nil or Game.now < car.next_look then
        return
    end
    car.next_look = Game.now + 0.5
    if not car.asked then
        if Kit.between(you, car.at) < 110 then
            car.asked = true
            local heading = car.at.heading or 0
            Vehicles.create(car.model, car.at.x, car.at.y, car.at.z + 0.5, math.atan2(math.sin(heading), math.cos(heading)), function(made: boolean, now: any?)
                if made and now ~= nil then
                    if Game.distance(car.at.x, car.at.y, 0, now.x, now.y, 0) > 0.5 then
                        car.at.x, car.at.y, car.at.z, car.at.heading = now.x, now.y, now.z - 0.5, now.heading
                        car.at.moves = car.at.moves or "once" -- its mark goes along
                    end
                elseif now ~= nil and now.blocked then
                    car.asked, car.next_look = false, Game.now + 2 -- something will drive away, or you will
                elseif not made then
                    Host.log("quest: the game did not make a " .. car.model)
                    car.tries = (car.tries or 0) + 1
                    car.asked, car.next_look = car.tries >= 4, Game.now + 3 -- once more in a moment
                end
            end, { within = car.within, clear = true, must = false })
        end
        return
    end
    local vehicle = Vehicles.find(car.model, car.at.x, car.at.y, car.at.z, 8)
    if vehicle ~= nil then
        car.vehicle, car.watched_till = vehicle, Game.now + 8
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", vehicle, true, true)
    end
end

-- Somebody who drives, from a place to wherever `to` says. `at` is a table that moves along with the vehicle, so it can be
-- where you are to go. When the game does not get them moving, `stuck` says so after a while, and they simply stand there.
function Kit.driver(models: { string }, at: Place, who: any, speed: number): any
    local car = Kit.car(models, at)
    local d: any = { car = car, who = who, ped = nil, coming = false, next_try = 0.0, at = { x = at.x, y = at.y, z = at.z, who = who.sign or who.name, moves = true }, to = nil, speed = speed, next_order = 0.0, going = nil, still_since = nil, stuck = false, seated = false }
    table.insert(drivers, d)
    return d
end

-- The game has two tasks for this, and which one moves a driver of ours is not written down. So the one that gets them moving
-- is kept, and the other one has its turn when they stand.
local function order(d: any, vehicle: string, to: Place, speed: number)
    if drives_with == 1 then
        Game.call("TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->", d.ped, vehicle, to.x, to.y, to.z, speed, 0, Host.model_hash(d.car.model), DRIVES, 6.0, 8.0)
        return
    end
    Game.call("TASK::_TASK_VEHICLE_DRIVE_TO_COORD_2", "h,v3,f32,i32,i32,f32,f32->", vehicle, to.x, to.y, to.z, speed, 0, DRIVES, 6.0, 8.0)
end

-- Whether it lies on its side or its roof.
function Kit.tipped(vehicle: string): boolean
    local up = if Host.has_native("ENTITY::GET_ENTITY_UPRIGHT_VALUE") then Game.call("ENTITY::GET_ENTITY_UPRIGHT_VALUE", "h->f32", vehicle) else nil
    return type(up) == "number" and up < 0.35
end

function Kit.speed(vehicle: string?): number
    local speed = if vehicle ~= nil and Game.exists(vehicle) then Game.call("ENTITY::GET_ENTITY_SPEED", "h->f32", vehicle) else nil
    return if type(speed) == "number" then speed else 0
end

-- Nobody sees it yet, so there is none: only the place where it would be goes along the streets.
local function far_drive(d: any)
    if Game.now < (d.next_step or 0) then
        return
    end
    if d.next_step == nil then
        d.next_step = Game.now + 2
        return
    end
    d.next_step = Game.now + 2
    local far = Kit.between(d.at, d.to)
    if far < 12 then
        return
    end
    d.gone = (d.gone or 0) + d.speed * 2 * FAR_SHARE -- streets have corners
    local from = d.from or { x = d.at.x, y = d.at.y, z = d.at.z }
    d.from = from
    local share = math.min(1, d.gone / math.max(1, Kit.between(from, d.to)))
    local x, y, z, heading = Spots.street(from.x + (d.to.x - from.x) * share, from.y + (d.to.y - from.y) * share, from.z + (d.to.z - from.z) * share, 60)
    if x ~= nil then
        local way = Kit.way({ x = x, y = y, z = z }, d.to)
        if math.cos(heading - way) < 0 then
            heading += math.pi
        end
        d.at.x, d.at.y, d.at.z = x, y, z
        d.car.at = { x = x, y = y, z = z, heading = heading }
    end
end

-- For a driver whom the game does not get moving: a street further on, whenever you don't look.
local function hop(d: any, vehicle: string)
    local you = Kit.you()
    if you == nil or Game.now < (d.next_hop or 0) or Kit.between(d.at, d.to) < HOPS_UP_TO then
        return
    end
    if Game.call("ENTITY::IS_ENTITY_ON_SCREEN", "h->b", vehicle) == true and Kit.between(you, d.at) < SEEN_WITHIN then
        return
    end
    d.next_hop = Game.now + HOP_EVERY
    local x, y, z, heading = Spots.street(d.at.x + (d.to.x - d.at.x) * HOP / Kit.between(d.at, d.to), d.at.y + (d.to.y - d.at.y) * HOP / Kit.between(d.at, d.to), d.to.z, HOP)
    if x == nil or Kit.between({ x = x, y = y, z = z }, you) < HOPS_UP_TO / 2 then
        return
    end
    if math.cos(heading - Kit.way({ x = x, y = y, z = z }, d.to)) < 0 then
        heading += math.pi
    end
    local what = require("@/core/joined_extras")("core/room").look(x, y, z, heading, 6.5, 2.4, vehicle)
    if what == "busy" or what == "both" then
        d.next_hop = Game.now + 1
        return
    end
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", vehicle, x, y, z + 1, false, false, false, 0.0)
    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", vehicle, math.atan2(math.sin(heading), math.cos(heading)))
    Host.log(string.format("quest: %s is put %.0f m from you", d.who.name, Kit.between(you, { x = x, y = y, z = z })))
end

-- Its picture on the map goes along.
local function mark_driver(d: any)
    if d.marked ~= true or (d.mark ~= nil and Kit.between(d.at, d.mark_at) < MARK_MOVES) then
        return
    end
    Kit.unmark(d.mark)
    d.mark_at = { x = d.at.x, y = d.at.y, z = d.at.z }
    d.mark = Kit.mark(d.mark_at, nil, nil, d.who.name)
end

local function look_after_driver(d: any)
    mark_driver(d)
    local vehicle = d.car.vehicle
    if vehicle == nil and not d.car.asked and d.to ~= nil then
        far_drive(d)
    end
    if vehicle == nil or not Game.exists(vehicle) then
        return
    end
    local x, y, z = Game.position(vehicle)
    if x ~= nil then
        d.at.x, d.at.y, d.at.z = x, y, z
    end
    if d.ped == nil and not d.coming and Game.now >= d.next_try then
        local model = Kinds.character(d.who.name, d.who.stand_ins)
        if model == nil then
            return
        end
        d.coming, d.next_try = true, Game.now + TRY_EVERY
        local this_game = game
        spawner:spawn_async({ model = model, x = d.at.x + 3, y = d.at.y, z = d.at.z, behavior = "none", timeout_ms = OWNERSHIP }, function(ped: string?)
            d.coming = false
            if ped == nil then
                return
            end
            spawner:untrack(ped)
            if this_game ~= game or not Game.exists(d.car.vehicle) then
                Game.delete_ped(ped)
                return
            end
            d.ped = ped
            Game.make_nobody(ped)
            Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
            Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
            Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, d.car.vehicle, -1)
            Host.log("quest: " .. d.who.name .. " is at the wheel")
        end)
        return
    end
    if d.ped == nil or Game.now < d.next_order then
        return
    end
    d.next_order = Game.now + ORDER_EVERY
    if d.to ~= nil then
        if Game.call("PED::IS_PED_IN_VEHICLE", "h,h,b->b", d.ped, vehicle, false) == false then
            Host.log("quest: " .. d.who.name .. " sat beside the wheel, so once more")
            Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", d.ped, vehicle, -1)
        end
        local moves = Kit.speed(vehicle) >= 0.8
        if moves and not d.told then
            d.told = true
            Host.log(string.format("quest: %s drives, with task %d", d.who.name, drives_with))
        end
        -- The same order again would begin the drive anew, so only when they stand or the goal is another one.
        local there = Kit.between(d.at, d.to) < HOPS_UP_TO
        if not moves or d.going ~= d.to then
            if not moves and not there and d.still_since ~= nil and Game.now - d.still_since > OTHER_WAY_AFTER and Game.now >= (d.next_way or 0) then
                d.next_way = Game.now + OTHER_WAY_AFTER
                drives_with = 3 - drives_with
                Host.log(string.format("quest: %s stands, now with task %d", d.who.name, drives_with))
            end
            Game.call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", vehicle, true, true, false)
            order(d, vehicle, d.to, d.speed)
        end
        d.going = d.to
        if Kit.speed(vehicle) < 0.8 and not there then
            d.still_since = d.still_since or Game.now
            if not d.stuck and Game.now - d.still_since > STUCK_AFTER then
                d.stuck = true
                Host.log("quest: " .. d.who.name .. " does not get moving")
            end
            if d.stuck and d.hops then
                hop(d, vehicle)
            end
        else
            d.still_since = nil
        end
    elseif d.going ~= nil then
        d.going = nil
        order(d, vehicle, d.at, 1.0) -- stop where you are
    end
end

-- Sounds --------------------------------------------------------------------------------------------

function Kit.sound(name: string, at: Place?, far: number?, loud: number?)
    local path = "@/assets/sounds/" .. name .. ".wav"
    if at == nil then
        Host.play_sound(path, loud or 0.8)
    else
        Host.play_at(path, at.x, at.y, at.z, math.max(3, (far or 40) * 0.15), far or 40, loud or 0.9)
    end
end

-- Fights --------------------------------------------------------------------------------------------

-- `count` zombies, at most `most` at once, one every so many seconds. The fight is over when all of them are down, or after
-- `seconds`: then the last ones lose interest. `where` finds a place for one, `on_ready` gets each.
function Kit.fight(spec: any)
    Wave.reset()
    wave = { count = City.many(spec.count), most = City.many(spec.most), every = spec.every or 3.0, seconds = spec.seconds or 120, where = spec.where, on_ready = spec.on_ready, sent = 0, since = Game.now, over = false }
    City.rule("hunt_you", spec.hunt ~= false)
end

-- How many of the fight are still to come or to be put down.
function Kit.left(): number
    return if wave == nil then 0 else math.max(0, wave.count - wave.sent) + #Zombies.list
end

-- Seconds until it is over at the latest.
function Kit.fight_left(): string
    return if wave == nil then "0 s" else string.format("%d s", math.max(0, math.ceil(wave.seconds - (Game.now - wave.since))))
end

function Kit.fighting(): boolean
    return wave ~= nil
end

function Kit.end_fight()
    wave = nil
    Wave.reset()
    City.rule("hunt_you", nil)
end

-- Call with every thought. True once it is over.
function Kit.fought(player: string): boolean
    local w = wave
    if w == nil then
        return true
    end
    local waits = w.count - w.sent - Wave.on_the_way()
    if waits > 0 and Game.now - w.since < w.seconds then
        Wave.tick(player, math.min(w.most, Rules.values.max_zombies, #Zombies.list + Wave.on_the_way() + waits), w.every, function(z)
            if wave == w then
                w.sent += 1
                if w.on_ready ~= nil then
                    w.on_ready(z, w.sent)
                end
            end
        end, w.where)
    end
    if (w.sent >= w.count and #Zombies.list == 0) or Game.now - w.since >= w.seconds then
        Kit.end_fight()
        return true
    end
    return false
end

-- A few that hang about, without an end. With every thought.
function Kit.some(player: string, most: number, every: number, where: (() -> (number?, number, number))?)
    Wave.tick(player, math.min(City.many(most), Rules.values.max_zombies), every, nil, where)
end

-- A place finder for fights: around a point.
function Kit.around(at: Place, away: number): () -> (number?, number, number)
    return function()
        for _ = 1, 3 do
            local x, y, z = Spots.around(at.x, at.y, at.z, away)
            if x ~= nil and math.abs(z - at.z) < 6 then -- not on a roof or below a bridge
                return x, y, z
            end
        end
        local turn = math.random() * math.pi * 2
        local x, y, z = Spots.street(at.x + math.cos(turn) * away, at.y + math.sin(turn) * away, at.z, 60)
        if x ~= nil then
            return x, y, z
        end
        return Spots.around(at.x, at.y, at.z, away)
    end
end

-- Nobody bites you while somebody talks.
function Kit.calm()
    Kit.end_fight()
    Zombies.clear()
end

-- Questions ----------------------------------------------------------------------------------------

-- For a story that has hardly begun: something to defend yourself with.
function Kit.loan(m: any, from: string)
    local player = now_player()
    if player ~= nil and cfg.quest_loan and not m.trip.has_guns() and not m.facts.loan then
        m.facts.loan = "1"
        Host.give_weapon(player, PISTOL)
        Host.give_weapon(player, BAT)
        Host.log("quest: a pistol and a bat on loan")
        Notices.say(from .. " lends you a pistol and a bat")
    end
end

-- Whether the game says that you are in a building.
function Kit.inside(player: string): boolean
    local now = Game.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", player)
    return type(now) == "number" and now ~= 0
end

-- Warmer or colder, for something you have to look for. `memory` is a table of the caller's.
function Kit.warmer(memory: any, at: Place)
    local away = Kit.away(at)
    if Game.now < (memory.next or 0) then
        return
    end
    memory.next = Game.now + 3
    local before = memory.away
    memory.away = away
    if before ~= nil and math.abs(before - away) > 3 then
        memory.word = if away < before then (if away < 40 then "Hot" else "Warmer") else "Colder"
    end
end

-- One of the zombies has another body, such as one with your face. `on_ready` gets it, or nil.
function Kit.zombie_as(model: string, at: Place, on_ready: (any) -> ())
    local this_game = game
    spawner:spawn_async({ model = model, x = at.x, y = at.y, z = at.z, behavior = "none", timeout_ms = OWNERSHIP }, function(ped: string?, problem: string?)
        if ped ~= nil then
            spawner:untrack(ped)
        end
        if this_game ~= game then
            if ped ~= nil then
                Game.delete_ped(ped)
            end
        elseif ped == nil then
            Host.log("quest: no zombie as " .. model .. ": " .. tostring(problem))
            Zombies.spawn(at.x, at.y, at.z, function(z)
                if this_game == game then
                    on_ready(z)
                end
            end)
        else
            on_ready(Zombies.turn(ped, false, nil, true))
        end
    end)
end

-- A list to pick from. `picked` gets the number of the line; without a pick it is `usual`.
function Kit.ask(title: string, answers: { { string } }, picked: (number) -> (), usual: number)
    local items = {}
    for i, answer in answers do
        table.insert(items, { name = answer[1], help = answer[2], number = i })
    end
    question = { picked = picked, usual = usual, closed = 0.0 }
    local this = question
    local open = Shop.open({
        title = title,
        fresh = true,
        items = items,
        price = function()
            return ""
        end,
        buy = function(item): string
            if question == this then
                question = nil
                Shop.close()
                picked(item.number)
            end
            return ""
        end,
    })
    if not open then
        question = nil
        picked(usual)
    end
end

function Kit.asking(): boolean
    return question ~= nil
end

-- The key for whatever there is to do here.
-- A press only counts for one frame, and a mission does not think every frame, so it is kept until somebody asks.
function Kit.used(): boolean
    local was = Game.now < pressed_until or (Game.now >= deaf_until and UseKey.pressed())
    pressed_until = 0.0
    if was then
        deaf_until = Game.now + ONE_PRESS
    end
    return was
end

-- What to press, for a task: "Knock: Z".
function Kit.key(words: string): string
    return words .. ": {do it}" -- filled in when it is shown, so it changes with what you play with
end

-- The clock ----------------------------------------------------------------------------------------

local function minutes(): number?
    local h, m = Game.call("CLOCK::GET_CLOCK_HOURS", "->i32"), Game.call("CLOCK::GET_CLOCK_MINUTES", "->i32")
    return if type(h) == "number" and type(m) == "number" then h * 60 + m else nil
end

local function set_clock(to: number)
    local at = math.floor(to) % DAY
    if at >= DAY - 2 then
        at = 0 -- the game must never go over midnight by itself, or the date changes
    end
    Game.call("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", at // 60, at % 60, 0, false)
end

-- It stays this time of day, give or take a few minutes.
function Kit.stays(hour: number)
    clock = { from = hour * 60, to = hour * 60, seconds = 1, since = Game.now }
    set_clock(hour * 60)
end

-- From one hour to another in so many seconds. After midnight counts on: 30 is 6 in the morning.
function Kit.passes(from: number, to: number, seconds: number)
    clock = { from = from * 60, to = to * 60, seconds = seconds, since = Game.now }
    set_clock(from * 60)
end

-- The hour that it should be now, with minutes as a part of it. 25 is one at night.
function Kit.hour(): number
    local c = clock
    if c == nil then
        return (minutes() or 0) / 60
    end
    return (c.from + (c.to - c.from) * math.clamp((Game.now - c.since) / c.seconds, 0, 1)) / 60
end

function Kit.clock_words(): string
    local at = math.floor(Kit.hour() * 60) % DAY
    local h = at // 60
    return string.format("%d:%02d %s", (h + 11) % 12 + 1, at % 60, if h < 12 then "AM" else "PM")
end

-- So close to midnight it is made midnight, because the date only changes when the clock runs over it by itself.
function Kit.keep_day(before: number)
    local is = minutes()
    if is ~= nil and is >= DAY - before then
        set_clock(DAY)
    end
end

local function keep_time()
    if Game.now < next_clock then
        return
    end
    next_clock = Game.now + 0.5
    if clock == nil then
        Kit.keep_day(2)
        return
    end
    local want, is = Kit.hour() * 60 % DAY, minutes()
    if is ~= nil then
        local off = math.abs(want - is)
        off = math.min(off, DAY - off)
        if off >= (if clock.from == clock.to then LATE else 2) or is >= DAY - 2 then
            set_clock(want)
        end
    end
end

-- Every frame --------------------------------------------------------------------------------------

local function mist_rises(you: Place)
    if Game.now < next_mist then
        return
    end
    next_mist = Game.now + MIST_EVERY
    for _, mist in mists do
        if mist.on and Kit.between(you, mist.at) < 60 then
            local turn, off = math.random() * math.pi * 2, math.sqrt(math.random()) * mist.reach
            Puffs.add({ x = mist.at.x + math.cos(turn) * off, y = mist.at.y + math.sin(turn) * off, z = mist.at.z + 0.4, size = 1.3, thick = 0.4, life = 2.6, color = mist.color })
        end
    end
end

function Kit.frame()
    keep_time()
    if Game.now >= deaf_until and UseKey.pressed() then
        pressed_until = Game.now + PRESS_COUNTS
        Host.log("quest: your key was pressed")
    elseif Host.key_pressed(cfg.use_key) then
        Host.log("quest: your key was pressed, but a list or the panel is open")
    end
    local you = Kit.you()
    if you == nil then
        return
    end
    check_places(you)
    for _, p in people do
        if p.ped ~= nil and not Game.exists(p.ped) then
            p.ped = nil
        end
        if p.ped == nil and not p.coming and Game.now >= p.next_try and Kit.between(you, p.at) < PERSON_FROM then
            bring(p)
        end
    end
    for _, t in things do
        if t.object == nil then
            if Kit.between(you, t.at) < THING_FROM then
                t.object = Objects.create(first_of(t.models), t.at.x, t.at.y, t.at.z)
            end
        elseif t.heading ~= nil then
            Objects.settle_upright(t.object, t.heading)
        else
            Objects.settle(t.object)
        end
    end
    for _, car in cars do
        look_after(car, you)
    end
    for _, d in drivers do
        look_after_driver(d)
    end
    for _, lamp in lamps do
        if lamp.on and Kit.between(you, lamp.at) < LAMP_FROM then
            Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", lamp.at.x, lamp.at.y, lamp.at.z + 3.2, lamp.color[1], lamp.color[2], lamp.color[3], lamp.reach, 9.0)
        end
    end
    mist_rises(you)
    local q = question
    if q ~= nil then
        if Shop.is_open() then
            q.closed = 0.0
        else
            q.closed = if q.closed == 0 then Game.now else q.closed
            if Game.now - q.closed > ANSWER_AFTER then
                question = nil
                q.picked(q.usual)
            end
        end
    end
end

function Kit.stop()
    game += 1
    pressed_until = 0.0
    Kit.keep_day(45) -- nobody looks after the clock from here until the next mission has begun
    if question ~= nil then
        question = nil
        Shop.close()
    end
    for id in table.clone(people) do
        Kit.off(id)
    end
    while #things > 0 do
        Kit.take_away(things[1])
    end
    table.clear(lamps)
    table.clear(mists)
    for _, car in cars do
        if car.vehicle ~= nil and Game.exists(car.vehicle) then
            Game.release(car.vehicle)
        end
    end
    table.clear(cars)
    for _, d in drivers do
        if d.ped ~= nil and Game.exists(d.ped) then
            Game.delete_ped(d.ped)
        end
    end
    table.clear(drivers)
    for id in table.clone(mine) do
        Kit.unmark(id)
    end
    table.clear(picks)
    Pickups.clear()
    Kit.end_fight()
    Companion.close()
    clock = nil
end

Events.on("tick", function(dt: number)
    spawner:tick(dt)
    marks:tick()
end)
Events.on("unload", function()
    Kit.stop()
    spawner:cleanup("delete")
    marks:cleanup()
end)

Kit.many = City.many
Kit.rule = City.rule
Kit.level = City.level
Kit.cfg = cfg

return Kit
end

parts["quests/run"] = function()
return require("@/core/joined_missions")("quests/run")
end

parts["quests/boards"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Boards on doors and windows, for a mission: you put one up in front of you or take it down, and zombies on their way to you
-- have to get through it. The Safehouse mode does the same with more to it.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Planks = require("@/core/joined_2")("core/planks")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")
local Voice = require("@/core/joined_extras")("quests/voice")

local APART = 1.2 -- metres between two
local TAKE_WITHIN = 2.0
local FEELERS, FEELS = 48, 3.6 -- how many ways it feels, and metres
local NARROW, WIDE = 0.7, 2.8 -- metres between two ends of wall
local IN_FRONT, WALL_WITHIN = 1.1, 1.7
local Pounding = require("@/core/joined_rare")("core/pounding")
local AT_ONCE = 2 -- so many wear a board down, the others wait behind them
local OUTSIDE_WITHIN = 3.2 -- the same as STOPS_WITHIN for one that is still outside
local TOO_CLOSE, STEPS_BACK = 1.0, 1.2 -- metres, and metres a second
local BEYOND = { 1.3, 2.4, 3.6, 5.0, 7.0 } -- metres behind an opening at which it can be outside
local SHORT = 0.8 -- metres before and behind the narrowest spot of a doorway, where it has to be wider
local STOPS_WITHIN = 2.4 -- metres from a board at which a zombie has to deal with it first
local ASK_EVERY = 2.0 -- seconds, until the game has the boards
local HOLDS_THEM = 0.5 -- seconds; renewed while they are at it

local SIDES = 1.5 -- metres to the side of a doorway
local SURE_FOR = 4.0 -- seconds in which a second press puts it up where none was found

local Boards = {}

local sure_until = 0.0
local known: { any } = {} -- openings that were found once, for a spot from which they can't be felt
local KNOWN_WITHIN = 4.2 -- metres
local STEPS_IN = 1.25 -- metres behind a board that you end up at
local CLIMBS_WITHIN = 2.6 -- metres from a board outside, at which you get back in

Boards.spare = 0
Boards.holds = 20.0 -- seconds against one zombie
local list: { any } = {}
local is_open, asks_at = false, 0.0

local function clear()
    for _, board in list do
        Planks.take_down(board.planks)
    end
    table.clear(list)
end

function Boards.open(spare: number, holds: number)
    clear() -- without letting go of the models, or the game drops them although they are asked for again at once
    is_open, asks_at = true, 0.0
    table.clear(known)
    Boards.spare, Boards.holds = spare, holds
end

function Boards.close()
    clear()
    if is_open then
        is_open = false
        Planks.unload()
    end
end

function Boards.count(): number
    return #list
end

-- The room behind a point: 0 is outside, nil when the game does not say.
local function room_at(x: number, y: number, z: number): number?
    local room = Game.call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", x, y, z)
    return if type(room) == "number" then room else nil
end

local function room_of(ped: string): number
    local room = Game.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped)
    return if type(room) == "number" then room else 0
end

-- Whether a gap this wide, along dx and dy, is narrow only right there.
local function is_short(player: string, x: number, y: number, z: number, dx: number, dy: number, wide: number): boolean
    for _, side in { SHORT, -SHORT } do
        local px, py = x - dy * side, y + dx * side
        if Planks.feel(player, px, py, z, dx, dy, wide / 2 + 0.3) ~= nil and Planks.feel(player, px, py, z, -dx, -dy, wide / 2 + 0.3) ~= nil then
            return false
        end
    end
    return true
end

-- No roof above it. False too when the game does not say.
local function under_the_sky(x: number, y: number, z: number): boolean
    local known_there = false
    for _, up in { 12.0, 30.0 } do -- from inside of a tall building it finds only a floor
        local top = Spots.under(x, y, z + up)
        if top ~= nil and top > z + 1.2 then
            return false
        end
        known_there = known_there or top ~= nil
    end
    return known_there
end

-- Whether it goes outside there: nothing in the way, and another room or none behind it, also when the store goes on under
-- its awning for a bit, as long as it is a doorway of this width and not the end of an aisle.
local function leads_out(player: string, x: number, y: number, z: number, nx: number, ny: number, yours: number, wide: number): boolean
    local free = Planks.feel(player, x, y, z, nx, ny, BEYOND[#BEYOND]) or math.huge
    for _, far in BEYOND do
        if far > free then
            return false
        end
        local room = room_at(x + nx * far, y + ny * far, z)
        if room == nil or room ~= yours or (far > BEYOND[1] and under_the_sky(x + nx * far, y + ny * far, z)) then
            return far == BEYOND[1] or is_short(player, x, y, z, ny, -nx, wide)
        end
    end
    return false
end

local function boarded(x: number, y: number, z: number): boolean
    for _, board in list do
        if Game.distance(x, y, z, board.x, board.y, board.z) < APART then
            return true
        end
    end
    return false
end

-- The doorway that you stand in: something solid close on two sides, and only there, so it is no aisle between shelves.
local function around_you(player: string, x: number, y: number, z: number, felt: { [number]: number }): any
    local best, least = nil, NARROW + 1.5
    for i = 0, FEELERS / 2 - 1 do
        local a, b = felt[i], felt[i + FEELERS / 2]
        if a ~= nil and b ~= nil and a + b >= NARROW and a + b < least then
            local turn = i * math.pi * 2 / FEELERS
            local dx, dy = math.cos(turn), math.sin(turn)
            local mx, my = x + dx * (a - b) / 2, y + dy * (a - b) / 2
            if is_short(player, mx, my, z, dx, dy, a + b) then
                best, least = { x = mx, y = my, z = z, nx = -dy, ny = dx, away = Game.distance(mx, my, 0, x, y, 0), wide = a + b }, a + b
            end
        end
    end
    return best
end

-- The openings around you that lead outside, the closest first: it feels for the walls all around, and where two ends of
-- wall have a door's width between them, there is one.
function Boards.openings(player: string): { any }
    local x, y, z = Game.position(player)
    local found: { any } = {}
    if x == nil or room_of(player) == 0 then
        return found
    end
    local ends, felt, yours = {}, {}, room_of(player)
    for i = 0, FEELERS - 1 do
        local turn = i * math.pi * 2 / FEELERS
        local dx, dy = math.cos(turn), math.sin(turn)
        local far = Planks.feel(player, x, y, z, dx, dy, FEELS)
        if far ~= nil then
            felt[i] = far
            table.insert(ends, { i = i, x = x + dx * far, y = y + dy * far })
        end
    end
    for n, a in ends do
        local b = ends[n % #ends + 1]
        local between = (b.i - a.i) % FEELERS
        local wide = Game.distance(a.x, a.y, 0, b.x, b.y, 0)
        if between >= 2 and between <= FEELERS * 0.7 and wide >= NARROW and wide <= WIDE then
            local mx, my = (a.x + b.x) / 2, (a.y + b.y) / 2
            local nx, ny = (b.y - a.y) / wide, -(b.x - a.x) / wide
            local turn = (a.i + between / 2) * math.pi * 2 / FEELERS -- the middle of the gap, also when you stand right in it
            if math.cos(turn) * nx + math.sin(turn) * ny < 0 then
                nx, ny = -nx, -ny
            end
            if leads_out(player, mx, my, z, nx, ny, yours, wide) then
                table.insert(found, { x = mx, y = my, z = z, nx = nx, ny = ny, away = Game.distance(mx, my, 0, x, y, 0) })
            end
        end
    end
    if #found == 0 then
        local here = around_you(player, x, y, z, felt)
        if here ~= nil then
            for _, side in { 1, -1 } do
                if leads_out(player, here.x, here.y, z, here.nx * side, here.ny * side, yours, here.wide) then
                    here.nx, here.ny = here.nx * side, here.ny * side
                    table.insert(found, here)
                    break
                end
            end
        end
    end
    table.sort(found, function(a, b)
        return a.away < b.away
    end)
    for _, o in found do
        local new = true
        for _, k in known do
            new = new and Game.distance(o.x, o.y, o.z, k.x, k.y, k.z) > APART
        end
        if new then
            table.insert(known, { x = o.x, y = o.y, z = o.z, nx = o.nx, ny = o.ny })
        end
    end
    return found
end

-- The middle between the two sides of an open doorway. Nil when it is shut, or a side cannot be felt.
local function middle_of(player: string, z: number, o: any): any
    if Planks.feel(player, o.x - o.nx * 0.5, o.y - o.ny * 0.5, z, o.nx, o.ny, 1.0) ~= nil then
        return nil
    end
    for _, deep in { 0.05, 0.12, 0.2, 0.3, 0.0, -0.1 } do
        local px, py = o.x + o.nx * deep, o.y + o.ny * deep
        local right = Planks.feel(player, px, py, z, o.ny, -o.nx, SIDES)
        local left = if right ~= nil then Planks.feel(player, px, py, z, -o.ny, o.nx, SIDES) else nil
        if right ~= nil and left ~= nil and right + left >= NARROW then
            local aside = (right - left) / 2
            return { x = px + o.ny * aside, y = py - o.nx * aside }
        end
    end
    return nil
end

-- How far outside of a board a point is, below 0 inside, and how far to its side.
local function beyond(board: any, x: number, y: number): (number, number)
    local dx, dy = x - board.x, y - board.y
    return dx * board.nx + dy * board.ny, math.abs(dx * board.ny - dy * board.nx)
end

-- The board that has this point on its outer side. What the game calls the inside goes on under an awning, so that alone
-- does not tell.
local function outside_of(x: number, y: number, z: number, within: number): any
    for _, board in list do
        if board.nx ~= nil and math.abs(z - board.z) < 2.5 then
            local out, aside = beyond(board, x, y)
            if out > 0.1 and out <= within and aside <= within then
                return board
            end
        end
    end
    return nil
end

-- Which way is out at a board: where the building ends sooner. The way you looked when the game says nothing.
local function way_out(x: number, y: number, z: number, nx: number, ny: number, yours: number): (number, number)
    local ahead, behind = 0, 0
    for _, far in { 2.0, 3.5, 5.0, 6.5, 8.0 } do
        ahead += if room_at(x + nx * far, y + ny * far, z) == yours and not under_the_sky(x + nx * far, y + ny * far, z) then 1 else 0
        behind += if room_at(x - nx * far, y - ny * far, z) == yours and not under_the_sky(x - nx * far, y - ny * far, z) then 1 else 0
    end
    if yours ~= 0 and ahead > behind + 1 then
        return -nx, -ny
    end
    return nx, ny
end

-- Whether somebody is out there while you are in a building, or behind the board that you are inside of.
function Boards.shut_out(player: string, ped: string): boolean
    local yours = room_of(player)
    if yours == 0 then
        return false
    end
    local px, py, pz = Game.position(ped)
    local x, y, z = Game.position(player)
    if px ~= nil and x ~= nil and outside_of(px, py, pz, 12) ~= nil and outside_of(x, y, z, 12) == nil then
        return true
    end
    return room_of(ped) ~= yours
end

-- You were on the wrong side of a board, so you step in. True when you did.
local function step_in(player: string, board: any): boolean
    local ix, iy = -board.nx, -board.ny
    local x, y = board.x + ix * 0.6, board.y + iy * 0.6 -- past the planks, which hang up to 0.35 m inside
    local free = Planks.feel(player, x, y, board.z, ix, iy, STEPS_IN + 0.4)
    local far = math.min(STEPS_IN, (free or math.huge) - 0.4)
    if far < 0.3 then
        Host.log("quest: no room behind the board to step in")
        return false
    end
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", player, x + ix * far, y + iy * far, board.z, false, false, false, 0.0)
    Host.log(string.format("quest: you step in behind the board, %.1f m", far + 0.6))
    return true
end

-- At a board from outside, the key brings you in.
function Boards.let_in(player: string): boolean
    local x, y, z = Game.position(player)
    local board = if x ~= nil then outside_of(x, y, z, CLIMBS_WITHIN) else nil
    return board ~= nil and step_in(player, board)
end

-- The board that would let you in, when you are outside and close to it.
function Boards.way_in(player: string): any
    local x, y, z = Game.position(player)
    return if x ~= nil then outside_of(x, y, z, CLIMBS_WITHIN) else nil
end

-- One that was found before and is still open: close by, on the side you look at or with you just outside of it, and nothing
-- solid between.
local function known_ahead(player: string, x: number, y: number, z: number, fx: number, fy: number): any
    local best, least = nil, KNOWN_WITHIN
    for _, o in known do
        local dx, dy = o.x - x, o.y - y
        local away = math.sqrt(dx * dx + dy * dy)
        if away < least and math.abs(o.z - z) < 1.5 and not boarded(o.x, o.y, o.z) and (away < 0.6 or dx * fx + dy * fy > 0.5 * away or (away < CLIMBS_WITHIN and dx * o.nx + dy * o.ny < -0.2)) then
            if away < 0.6 or Planks.feel(player, x, y, z, dx / away, dy / away, math.max(away - 0.4, 0.1)) == nil then
                best, least = o, away
            end
        end
    end
    return best
end

-- A free spot next to you in the same building, with no wall, board or shelf between.
function Boards.next_to(player: string): (number?, number, number)
    local x, y, z = Game.position(player)
    if x == nil then
        return nil, 0, 0
    end
    local yours = room_of(player)
    for _, far in { 1.8, 1.2, 0.8 } do
        for i = 0, 7 do
            local dx, dy = math.cos(i * math.pi / 4), math.sin(i * math.pi / 4)
            local px, py = x + dx * far, y + dy * far
            if Planks.feel(player, x, y, z, dx, dy, far + 0.4) == nil and outside_of(px, py, z, 4) == nil and (yours == 0 or room_at(px, py, z) == yours) then
                return px, py, z
            end
        end
    end
    return x, y, z
end

-- The closest one without a board, for the pointer on the screen.
function Boards.next_opening(player: string): any
    for _, o in Boards.openings(player) do
        if not boarded(o.x, o.y, o.z) then
            return o
        end
    end
    return nil
end

-- How far ahead a doorway is: the last spot with something solid close on both sides, so not the shelves before it. An open
-- door leaf or somebody in the door hides the gap from the other way to look for it.
local function doorway_ahead(player: string, x: number, y: number, z: number, fx: number, fy: number): number?
    local last = nil
    for i = 0, 9 do
        local away = i * 0.3
        local px, py = x + fx * away, y + fy * away
        local right = Planks.feel(player, px, py, z, fy, -fx, SIDES)
        local left = if right ~= nil then Planks.feel(player, px, py, z, -fy, fx, SIDES) else nil
        if right ~= nil and left ~= nil then
            last = away
        end
    end
    return last
end

local function take_down(player: string, x: number, y: number, z: number, fx: number, fy: number): boolean
    for i, board in list do
        local dx, dy = board.x - x, board.y - y
        if Game.distance(x, y, z, board.x, board.y, board.z) <= TAKE_WITHIN and dx * fx + dy * fy > 0.7 * math.sqrt(dx * dx + dy * dy) then
            Planks.take_down(board.planks)
            table.remove(list, i)
            Boards.spare += 1
            Host.log("quest: a board is taken down")
            Events.fire("gain", "Taken down")
            return true
        end
    end
    return false
end

-- The key was pressed: puts a board up at the door or window you face, or the closest one. With `may_take` it takes down the
-- one you face instead. "up", "down" or nil, and then you are told why.
function Boards.use(player: string, may_take: boolean?): string?
    local x, y, z = Game.position(player)
    if x == nil or Game.dead(player) or Game.in_vehicle(player) then
        Notices.say("Not from in here")
        return nil
    end
    local _, _, looks = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2) -- where you look, not where the body points
    local heading = looks or Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
    local fx, fy = -math.sin(heading), math.cos(heading)
    if Boards.let_in(player) then
        return "in"
    end
    if may_take and take_down(player, x, y, z, fx, fy) then
        return "down"
    end
    if Boards.spare <= 0 then
        Notices.say("No boards left")
        return nil
    end
    local sx, sy, where = x, y, heading
    local right_there: any = nil
    if room_of(player) ~= 0 then
        local ax, ay = Planks.aim(player, x, y, z, fx, fy) -- what is in the middle of the screen
        local wall = Planks.feel(player, ax, ay, z, fx, fy, WALL_WITHIN)
        local pick, any_there, felt = nil, false, false
        for _, o in Boards.openings(player) do
            any_there = true
            if not boarded(o.x, o.y, o.z) and (pick == nil or (o.x - x) * fx + (o.y - y) * fy > 0.5 * o.away) then
                pick, felt = o, true -- the one you face wins from a closer one
            end
        end
        if pick == nil and wall ~= nil then
            local px, py = ax + fx * wall, ay + fy * wall
            pick = Planks.door_at(player, x, y, z, px, py, fx, fy) or { x = px, y = py, nx = fx, ny = fy }
        end
        if pick == nil then
            pick = known_ahead(player, x, y, z, fx, fy)
            felt = pick ~= nil
        end
        local found = pick ~= nil
        if pick ~= nil then
            sx, sy, where = pick.x - pick.nx * IN_FRONT, pick.y - pick.ny * IN_FRONT, math.atan2(-pick.nx, pick.ny)
            right_there = if felt then middle_of(player, z, pick) else nil
        elseif wall == nil then
            local ahead = doorway_ahead(player, x, y, z, fx, fy)
            if ahead ~= nil then
                sx, sy = x + fx * (ahead - IN_FRONT), y + fy * (ahead - IN_FRONT) -- right in it, not a step inside
            end
            found = ahead ~= nil
        else
            found = true
        end
        if not found and #list > 0 and Game.now < sure_until then
            for _, board in list do
                if Game.distance(x, y, z, board.x, board.y, board.z) < 5 then -- or it would hang in the air in front of it
                    sure_until = 0.0
                end
            end
        end
        if not found and Game.now >= sure_until then
            -- It does not know every building, so whoever is sure gets the board anyway.
            sure_until = Game.now + SURE_FOR
            Host.log(string.format("quest: no door, window or wall here for a board, at %.1f %.1f %.1f, looking %.0f degrees", x, y, z, math.deg(heading)))
            Notices.say(if any_there then "The doors here are boarded up. Press again for one more" else "I see no door here. Press again to board it up anyway")
            return nil
        end
    end
    -- Looked up before anything is made: planks of a second set would be taken for those that are there.
    local bx, by = Planks.opening(player, sx, sy, z, -math.sin(where), math.cos(where))
    if right_there ~= nil then
        bx, by = right_there.x, right_there.y
    end
    if boarded(bx, by, z) then
        Notices.say("That one is boarded up already")
        return nil
    end
    local planks, wx, wy = Planks.put_up(player, sx, sy, z, where, right_there)
    if planks == nil then
        Notices.say("The boards are not here yet. Try again in a moment")
        return nil
    end
    sure_until = 0.0
    Boards.spare -= 1
    table.insert(list, { x = wx, y = wy, z = z, holds = Boards.holds, planks = planks })
    local put = list[#list]
    if right_there ~= nil then
        put.nx, put.ny = -math.sin(where), math.cos(where)
    else
        put.nx, put.ny = way_out(wx, wy, z, -math.sin(where), math.cos(where), room_of(player))
    end
    local out, aside = beyond(put, x, y)
    if room_of(player) ~= 0 and out > -0.45 and out < 2.5 and aside < 2 then
        step_in(player, put) -- you stood in the doorway, or before it
    end
    Voice.say("effort")
    Host.log(string.format("quest: board %d is up, %.1f m from you", #list, Game.distance(wx, wy, 0, x, y, 0)))
    Events.fire("gain", "Boarded up")
    return "up"
end

function Boards.frame()
    if is_open and Game.now >= asks_at and not Planks.ready() then
        asks_at = Game.now + ASK_EVERY
        Planks.load()
    end
    if is_open then
        Pounding.show(list, Boards.holds)
    end
    for _, board in list do
        Planks.fix(board.planks)
        Planks.keep(board.planks)
    end
end

-- With every thought: whoever comes to a board on the way to you has to get through it.
function Boards.batter(player: string, dt: number)
    local px, py = Game.position(player)
    if px == nil then
        return
    end
    local inside = room_of(player) ~= 0
    local at_it: { [any]: number } = {}
    for _, zombie in Zombies.list do
        local x, y, z = nil, 0.0, 0.0
        if Game.exists(zombie.ped) and not Game.dead(zombie.ped) then
            x, y, z = Game.position(zombie.ped)
        end
        if x == nil then
            continue
        end
        local yours = Game.distance(x, y, 0, px, py, 0)
        for _, board in list do
            local away = Game.distance(x, y, z, board.x, board.y, board.z)
            if (away <= STOPS_WITHIN and Game.distance(board.x, board.y, 0, px, py, 0) < yours) or (away <= OUTSIDE_WITHIN and inside and room_of(zombie.ped) == 0) then
                if not Pounding.on() then
                    Zombies.hold(zombie, HOLDS_THEM)
                end
                if away < (if Pounding.on() then 0.55 else TOO_CLOSE) and yours > 0.1 then
                    Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", zombie.ped, (x - px) / yours * STEPS_BACK, (y - py) / yours * STEPS_BACK, 0.0)
                end
                at_it[board] = (at_it[board] or 0) + 1
                local harm = if at_it[board] <= AT_ONCE then dt else 0
                if Pounding.on() then
                    Pounding.at(zombie, board, harm, x, y)
                    break
                end
                board.holds -= harm
                if math.random() < 0.06 then
                    Puffs.add({ x = board.x, y = board.y, z = board.z + 0.3, size = 0.6, thick = 0.6, color = Look.DUST })
                end
                break
            end
        end
    end
    for i = #list, 1, -1 do
        if list[i].holds <= 0 then
            Planks.take_down(list[i].planks)
            table.remove(list, i)
            Notices.warn("They broke through a board")
        end
    end
end

return Boards
end

parts["quests/wrong_city"] = function()
return require("@/core/joined_missions")("quests/wrong_city")
end

parts["quests/one_night"] = function()
return require("@/core/joined_missions")("quests/one_night")
end

parts["quests/last_seat"] = function()
return require("@/core/joined_missions")("quests/last_seat")
end

parts["quests/second_opinion"] = function()
return require("@/core/joined_missions")("quests/second_opinion")
end

parts["quests/who_coughed"] = function()
return require("@/core/joined_missions")("quests/who_coughed")
end

parts["quests/infected"] = function()
return require("@/core/joined_missions")("quests/infected")
end

parts["quests/all"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Our quests and their missions, in the order they are played. `key` is what your progress is saved under.

-- What the missions need, in this order: the pages of the settings go by it.
require("@/core/joined_base")("core/game")
require("@/host")
require("@/core/joined")("core/fresh_air")
require("@/core/joined_screens")("ui/look")
require("@/core/joined_quests")("quests/kit")
require("@/core/joined_extras")("quests/voice")
require("@/core/joined_2")("core/objects")
require("@/core/joined_screens")("ui/puffs")
require("@/core/joined_2")("core/use_key")
require("@/core/zombies")
require("@/core/joined_rare")("core/own_prompt")
require("@/core/joined_quests")("quests/boards")
require("@/bob")
require("@/core/joined_quests")("quests/city")
require("@/core/joined")("core/companion")
require("@/core/joined_base")("core/kinds")
require("@/core/joined")("core/gear")
require("@/core/joined_base")("ui/notices")
require("@/core/joined_2")("core/spots")
require("@/core/joined_2")("core/stores")
require("@/core/joined_base")("core/events")
require("@/core/joined_tricks")("core/passengers")
require("@/core/joined_2")("core/ride")
require("@/core/joined")("core/hold")
require("@/core/joined_quests")("quests/ways")
require("@/core/joined_modes")("escort/places")
require("@/core/joined_base")("scientist")
require("@/core/joined")("core/big_form")
require("@/core/joined_base")("patient_zero")
require("@/karen")
require("@/core/joined_base")("core/settings")
require("@/core/joined_extras_2")("quests/karens_looks")
require("@/core/joined_modes")("modes/zombie")

local Quests = {}

-- A mission is read when something is asked of it that is not here: when it starts, that is. All of them together are big.
local function later(name: string, number: number, of: number, get: () -> any): any
    return setmetatable({ name = name, number = number, of = of }, {
        __index = function(_, key)
            return get()[key]
        end,
        __newindex = function(_, key, value)
            get()[key] = value
        end,
    })
end

local function all_later(part: string, names: { string }): { any }
    local list = {}
    for i, name in names do
        list[i] = later(name, i, #names, function()
            return require("@/core/joined_missions")(part)[i]
        end)
    end
    return list
end

Quests.list = {
    {
        name = "The Bad Can",
        key = "bad_can",
        about = "Find Bob in a city that already lost.",
        missions = {
            later("Wrong Vice City", 1, 6, function()
                return require("@/core/joined_missions")("quests/wrong_city")
            end),
            later("One night", 2, 6, function()
                return require("@/core/joined_missions")("quests/one_night")
            end),
            later("Last seat", 3, 6, function()
                return require("@/core/joined_missions")("quests/last_seat")
            end),
            later("Second opinion", 4, 6, function()
                return require("@/core/joined_missions")("quests/second_opinion")
            end),
            later("Who coughed first?", 5, 6, function()
                return require("@/core/joined_missions")("quests/who_coughed")
            end),
            later("Ground zero", 6, 6, function()
                return require("@/core/joined_missions")("quests/ground_zero")
            end),
        },
    },
    {
        name = "The Loop",
        key = "loop",
        about = "The same day, until nobody coughs at six.",
        missions = all_later("quests/loop", { "Day one", "The first cough", "The delivery", "The factory", "The perfect day" }),
    },
    {
        name = "The Other Side",
        key = "other_side",
        about = "This time you are the infected one.",
        missions = all_later("quests/other_side", { "Last gasp", "Stay inside", "Friends for dinner", "Fresh air fanatics", "One dose" }),
    },
} :: { any }

Quests.most = 0 -- missions that the longest one has
for _, q in Quests.list do
    Quests.most = math.max(Quests.most, #q.missions)
end

function Quests.called(key: string): any
    for _, q in Quests.list do
        if q.key == key then
            return q
        end
    end
    return Quests.list[1]
end

return Quests
end

parts["addons/detour"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: leaves the story for one of our missions and comes back to it unchanged. Drink the can, play the mission in the other
-- Vice City, and you are back where you drank. The mission itself is in quests/, and gets what it needs in `trip` below. What you had is written down before, put back
-- after, and compared; the result is in vise.log, in the lines that start with "detour:".
--
-- Nothing in here runs until the row "Put the can here" is picked. It never starts, passes or skips a mission of the story;
-- it only asks whether one is running. The one who sends the can is the same as in the full story, see the design notes.

local OwnPrompt = require("@/core/joined_rare")("core/own_prompt")
local Bob = require("@/bob")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Objects = require("@/core/joined_2")("core/objects")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Route = require("@/core/joined_2")("core/route")
local Score = require("@/core/joined_2")("core/score")
local Ride = require("@/core/joined_2")("core/ride")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Spots = require("@/core/joined_2")("core/spots")
local Stage = require("@/core/joined_base")("ui/stage")
local Travel = require("@/core/joined_2")("core/travel")
local UseKey = require("@/core/joined_2")("core/use_key")
local Zombies = require("@/core/zombies")
local City = require("@/core/joined_quests")("quests/city")
local Voice = require("@/core/joined_extras")("quests/voice")
local Gear = require("@/core/joined")("core/gear")
local Icons = require("@/core/joined_quests")("quests/icons")
local Kit = require("@/core/joined_quests")("quests/kit")
local Quests = require("@/core/joined_quests")("quests/all")

local TAB = "Detour"
local QUESTS = "Quests"
local MISSIONS = "Missions"
local VERSION = "detour 5"
local MODE = "Take Back Leonida"
local OPEN = "detour_open" -- where the notes are kept while you are away, for when the game is closed halfway
local CAN = "prop_am_beer_logger_can_01a"
local CAN_AWAY, CAN_REACH = 3.0, 2.0 -- metres
local FADE, BLACK = 0.7, 0.6 -- seconds
local BOB_FROM = 90.0 -- metres: when he appears
local BOB_EVERY = 6.0
local TEXT_FIRST, TEXT_EVERY, TEXTS_STAY = 1.0, 4.0, 12.0 -- seconds: until the first message, between two, and after the last
local WAKE_LEAST, WAKE_MOST = 4.5, 16.0 -- seconds of black until you wake up, the least to read what it says
local HOME_STREET = 120.0 -- metres from a home to its street
local HOMES = { -- as in addons/home.luau
    { name = "Jason's house", x = -2350.0, y = -5536.6 },
    { name = "The motel in Port Gellhorn", x = -5362.8, y = 3483.1 },
    { name = "The Bayside apartment", x = -466.6, y = 1231.9 },
    { name = "Pegassi Residences", x = -28.6, y = -939.3 },
    { name = "The Watson Bay safehouse", x = -4582.7, y = -2945.8 },
}
local FAR = 250.0 -- metres from which you are first brought near a place
local PEOPLE = { Lucia = "player_story000_00", Jason = "player_story000_01" }
local END_BLACK = 2.0 -- seconds of black on the way home, to read how it ended
local END_FOR = 7.0
local WEAPONS_A_FRAME = 8
local MOST_WEAPONS = 600 -- in the game's list
local MOST_STEPS = 4000
local UP_FOR = 10.0 -- seconds on your feet after the hospital, so that its bill has been paid back by then
local SETTLES = 4.0 -- seconds between putting things back and comparing
local LONGEST_TRIP = 15.0
local WALLET, BANK = 0x96F2DE61, 0x545AA73A
local PICKED_UP = 0xE5191663 -- the game's reason for getting ammo
local NIGHT_LATE, NIGHT_AT = 23, 22 -- it goes back to half past ten, so that the date never changes
local MESSAGE_SOUND = 0x175D347A -- the phone's own, as in VISE's phone_comms.luau
local ASK_ME, STRAIGHT_ON, GO_HOME = "Ask me", "Go straight on", "Go home"
local WHERE_I_WAS = "Where I left off"

Settings.info({ tab = TAB, key = "detour_what", label = "Before you go", text = function()
    return "save the game yourself first"
end })
Settings.number({ tab = TAB, key = "detour_way", label = "How far Bob is", help = "From where you wake up in the other Vice City.", unit = " m", default = 600, min = 100, max = 1500, step = 50, presets = { 100, 300, 600, 1000 } })
Settings.switch({ tab = QUESTS, key = "detour_home_first", label = "Wake up at home", help = "The Bad Can begins at the home closest to you. Off: where you drank it.", default = true })
Settings.switch({ tab = QUESTS, key = "detour_task", label = "Task on the screen", help = "What to do and how far it is, at the top during a quest.", default = true })
Settings.switch({ tab = QUESTS, key = "detour_objective", label = "Also as the game's own task", help = "Shows it a second time, the way the game shows its missions' tasks.", default = false })
Settings.switch({ tab = QUESTS, key = "detour_route", label = "Set the way for you", help = "Puts your destination on the map where the quest goes on. Your own comes back after.", default = true })
Settings.switch({ tab = QUESTS, key = "detour_name", label = "Pictures of people", help = "On the map, over their heads and beside what they say. Off: plain marks.", default = true })
Settings.switch({ tab = QUESTS, key = "detour_pointer", label = "Pointer to the task", help = "Shows on the screen where to go. An arrow at the side means: turn that way.", default = true })
Settings.choice({ tab = MISSIONS, key = "quest_after", label = "After a mission", help = "On to the next one, or back to your story and on another time.", default = ASK_ME, options = { ASK_ME, STRAIGHT_ON, GO_HOME } })
local FROM = { WHERE_I_WAS }
for i = 1, Quests.most do
    table.insert(FROM, "Mission " .. i)
end
Settings.choice({ tab = MISSIONS, key = "quest_from", label = "Quests start at", help = "For trying out one mission. A finished quest starts at its first one again.", default = WHERE_I_WAS, options = FROM })
Settings.switch({ tab = TAB, key = "detour_fade", label = "Fade to black", help = "On the way there and back.", default = true })
Settings.switch({ tab = TAB, key = "detour_back", label = "Put everything back", help = "Off: you are only brought back to the place, and the log says what has changed by itself.", default = true })

Host.log("detour: this is " .. VERSION .. ". Nothing starts by itself")

local cfg = Settings.values
local kit = Host.screens
local marks = Host.new_map_marks()
local spawner = Host.new_spawner()

type Notes = { [string]: any }
type Reader = { notes: Notes, index: number, count: number, player: string, done: (Notes) -> () }

-- "off", "can" (it stands there), "reading", "leaving", "there", "down" (you died there), "back" (on the way home),
-- "settling" or "comparing". "waking" is the black before "there".
local phase = "off"
local since = 0.0 -- in this phase
local before: Notes? = nil
local reader: Reader? = nil
local can: Objects.Object? = nil
local place: { x: number, y: number, z: number, ped: string?, coming: boolean, next_try: number, heading: number }? = nil -- Bob's
local goal: { x: number, y: number, z: number }? = nil -- where to go now
local goal_mark: number? = nil
local task = "" -- what to do now
local inbox: { { string } }? = nil -- messages that are on the screen
local inbox_from, inbox_age, inbox_seen = "", 0.0, 0
local speech: { who: string, lines: { string }, each: number, age: number }? = nil
local away_now: number? = nil -- metres to there
local current: any = Quests.list[1] -- the quest you are in
local Mission: any = Quests.list[1].missions[1] -- and its mission
local facts: { [string]: string } = {} -- what this quest remembers of you
local asked_on = false -- whether you want to go on
local try_again = false -- the mission was lost, not you
local fails = { "", "" }
local quest: any = nil -- what Take Back Leonida shows instead of its own things, see modes/free_roam.luau
local tries = 0 -- how often you have woken up there
local door: { x: number, y: number, z: number }? = nil
local home_name = ""
local objective: number? = nil -- the game's own line
local end_title, end_help, end_until = "", "", -math.huge
local saves_there = 0 -- how often the game saved while you were away
local dark = 0.0 -- 0 to 1
local outcome = "" -- how the mission ended
local up_for = 0.0
local can_mark: number? = nil
local checked_open = false
local next_think = 0.0
local travelled, restored = false, false -- on the way home
local afterwards: string? = nil -- the mode you started before you were back
local WINDS_UP = { between = true, back = true, settling = true, comparing = true }

-- Whether a mode has to wait until you are back: it would run in the other city, and the way home would end it. `name` is nil
-- for the one that is picked in the settings.
function Outbreak.waits(name: string?): boolean
    if not WINDS_UP[phase] or (name == nil and Outbreak.phase ~= "off") then
        return false -- with no name and a game on, it is the quest that you end
    end
    afterwards = name or cfg.mode
    Host.log(string.format("detour: %s waits until you are back", afterwards :: string))
    Notices.say(string.format("%s starts when you are back", afterwards :: string))
    return true
end

local function go(to: string)
    phase, since = to, 0.0
    if to == "leaving" or to == "can" then
        afterwards = nil -- another trip
    end
    if to == "off" then
        Events.fire("trying", false)
    end
end

local function player_now(): string?
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    return if Game.exists(player) then player else nil
end

local function whole(value: any): number?
    return if type(value) == "number" and value == value then value else nil
end

local function in_story(): boolean?
    if not Host.has_native("VISE::_IS_MISSION_ACTIVE") then
        return nil
    end
    local active = Game.call("VISE::_IS_MISSION_ACTIVE", "->b")
    return if type(active) == "boolean" then active else nil
end

-- What of the story is going on: how many of its steps, and one number made of all of theirs. Nil while the game has not
-- filled the list yet, which takes a while after a load. The second is the list itself.
local function story_steps(): (string?, { [string]: boolean }?)
    local ok, text, list = pcall(function(): (string?, any)
        local story = (vise :: any).story
        local count = story.flow_active_count()
        if type(count) ~= "number" or count < 1 then
            return nil, nil
        end
        local nodes, all = {}, {}
        for i = 0, math.min(count, MOST_STEPS) - 1 do
            local node = story.flow_active_node(i)
            if type(node) == "number" then
                table.insert(nodes, node)
                all[string.format("%X", node)] = true
            end
        end
        table.sort(nodes)
        local sum = 0
        for _, node in nodes do
            sum = (sum * 31 + node) % 4294967296
        end
        return string.format("%d, %08X", count, sum), all
    end)
    if not ok then
        return nil, nil
    end
    return text, list
end

local function story_saves(): number?
    if not Host.has_native("VISE::_STORY_SAVE_WRITE_COUNT") then
        return nil
    end
    return whole(Game.call("VISE::_STORY_SAVE_WRITE_COUNT", "->u32"))
end

local function money(key: number): number?
    return whole(Game.call("VISE::_ADD_CASH", "u32,i64->i64", key, 0))
end

-- The notes ----------------------------------------------------------------------------------------

-- Writes down what you have. The weapons take a few frames, because there are a lot of kinds to ask about.
local function read(player: string, done: (Notes) -> ())
    local x, y, z = Game.position(player)
    local notes: Notes = {
        x = x,
        y = y,
        z = z,
        heading = whole(Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player)),
        who = tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", player)),
        health = whole(Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)),
        stars = whole(Game.call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", player)),
        hour = whole(Game.call("CLOCK::GET_CLOCK_HOURS", "->i32")),
        minute = whole(Game.call("CLOCK::GET_CLOCK_MINUTES", "->i32")),
        day = whole(Game.call("CLOCK::GET_CLOCK_DAY_OF_MONTH", "->i32")),
        weather = whole(Game.call("MISC::GET_PREV_WEATHER_TYPE_HASH_NAME", "->u32")),
        wallet = money(WALLET),
        bank = money(BANK),
        hands = whole(Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", player)),
        load = Host.save_number(),
        saves = story_saves(),
        weapons = {}, -- by number, as text: which kind of ammo it takes
        ammo = {}, -- by kind of ammo, as text: how much
    }
    notes.steps, notes.step_list = story_steps()
    local count = if Host.has_native("VISE::_WEAPON_INFO_COUNT") then whole(Game.call("VISE::_WEAPON_INFO_COUNT", "->i32")) else nil
    notes.listed = count ~= nil and count > 0
    reader = { notes = notes, index = 0, count = math.clamp(count or 0, 0, MOST_WEAPONS), player = player, done = done }
end

local function go_on_reading()
    local r = reader
    if r == nil then
        return
    end
    for _ = 1, WEAPONS_A_FRAME do
        if r.index >= r.count then
            reader = nil
            r.done(r.notes)
            return
        end
        local weapon = whole(Game.call("VISE::_WEAPON_INFO_HASH_AT", "i32->u32", r.index))
        r.index += 1
        if weapon ~= nil and weapon ~= 0 and Game.call("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,b->b", r.player, weapon, 0, false) == true then
            local ammo = whole(Game.call("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", r.player, weapon)) or 0
            r.notes.weapons[tostring(weapon)] = ammo
            if ammo ~= 0 and r.notes.ammo[tostring(ammo)] == nil then
                r.notes.ammo[tostring(ammo)] = whole(Game.call("WEAPON::GET_PED_AMMO_BY_TYPE", "h,u32->i32", r.player, ammo))
            end
        end
    end
end

local PLAIN = { "x", "y", "z", "heading", "health", "stars", "hour", "minute", "day", "weather", "wallet", "bank", "hands", "load", "saves" }

-- As one text without line breaks or tabs, for Host.save.
local function to_text(notes: Notes): string
    local parts = {}
    for _, key in PLAIN do
        if notes[key] ~= nil then
            table.insert(parts, key .. "=" .. string.format("%.14g", notes[key]))
        end
    end
    table.insert(parts, "who=" .. notes.who)
    table.insert(parts, "listed=" .. (if notes.listed then "1" else "0"))
    if notes.steps ~= nil then
        table.insert(parts, "steps=" .. notes.steps)
    end
    for weapon, ammo in notes.weapons do
        table.insert(parts, string.format("w%s=%.0f", weapon, ammo))
    end
    for ammo, count in notes.ammo do
        table.insert(parts, string.format("a%s=%.0f", ammo, count))
    end
    return table.concat(parts, ";")
end

local function from_text(text: any): Notes?
    if type(text) ~= "string" or text == "" then
        return nil
    end
    local notes: Notes = { weapons = {}, ammo = {} }
    for _, part in string.split(text, ";") do
        local key, value = string.match(part, "^(%w+)=(.*)$")
        if key ~= nil and value ~= nil then
            local of = string.match(key, "^[wa](%d+)$")
            if of ~= nil then
                local into = if string.sub(key, 1, 1) == "w" then notes.weapons else notes.ammo
                into[of] = tonumber(value)
            elseif key == "who" or key == "steps" then
                notes[key] = value
            elseif key == "listed" then
                notes.listed = value == "1"
            else
                notes[key] = tonumber(value)
            end
        end
    end
    return if notes.x ~= nil and notes.y ~= nil and notes.z ~= nil then notes else nil
end

-- How far you are in a quest --------------------------------------------------------------------------

local function remember(q: any, kept: { [string]: string })
    local parts = {}
    for key, value in kept do
        table.insert(parts, key .. "=" .. value)
    end
    table.sort(parts)
    Host.save("quest_" .. q.key, table.concat(parts, ";"))
end

local function recall(q: any): { [string]: string }
    local kept, text = {}, Host.load("quest_" .. q.key)
    for _, part in string.split(if type(text) == "string" then text else "", ";") do
        local key, value = string.match(part, "^([%w_]+)=(.*)$")
        if key ~= nil and value ~= nil then
            kept[key] = value
        end
    end
    return kept
end

-- The mission it goes on with, and whether all of them are done.
local function next_of(q: any): (number, boolean)
    local number = tonumber(recall(q).next or "1") or 1
    if number > #q.missions then
        return 1, true
    end
    return math.max(1, math.floor(number)), false
end

-- Putting it back ----------------------------------------------------------------------------------

local function put_money_back(notes: Notes)
    local wallet, bank = money(WALLET), money(BANK)
    if notes.wallet ~= nil and wallet ~= nil and wallet < notes.wallet then
        Game.call("VISE::_ADD_CASH", "u32,i64->i64", WALLET, notes.wallet - wallet)
        Host.log(string.format("detour: $%.0f put back in the wallet", notes.wallet - wallet))
    end
    -- Only through the game's own way of paying in, see addons/hospital_bill.luau.
    if notes.bank ~= nil and bank ~= nil and bank < notes.bank and Host.has_native("VISE::_BANK_CREDIT") then
        Game.call("VISE::_BANK_CREDIT", "i64->i64", notes.bank - bank)
        Host.log(string.format("detour: $%.0f put back in the bank", notes.bank - bank))
    end
end

local function put_weapons_back(player: string, notes: Notes)
    for weapon in notes.weapons do
        local number = tonumber(weapon) :: number
        if Game.call("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,b->b", player, number, 0, false) ~= true then
            Host.log(string.format("detour: weapon 0x%08X was gone, %s", number, if Host.give_weapon(player, number) then "given back" else "the game refused it"))
        end
    end
end

-- Once the weapons have arrived, because a new one brings ammo of its own and ends up in your hands.
local function put_ammo_back(player: string, notes: Notes)
    for ammo, count in notes.ammo do
        local number = tonumber(ammo) :: number
        local now = whole(Game.call("WEAPON::GET_PED_AMMO_BY_TYPE", "h,u32->i32", player, number))
        if now ~= nil and now < count then
            Game.call("WEAPON::SET_PED_AMMO_BY_TYPE", "h,u32,i32,u32->", player, number, count, PICKED_UP)
        end
    end
    if notes.hands ~= nil and notes.hands ~= Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", player) then
        Game.call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", player, notes.hands, true, 0, false, false, 0)
    end
end

local function put_clock_back(notes: Notes)
    if notes.hour ~= nil and notes.minute ~= nil then
        Game.call("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", notes.hour, notes.minute, 0, false)
    end
end

local function put_back(player: string, notes: Notes)
    if notes.health ~= nil and notes.health > 0 then
        Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, notes.health, Game.NOBODY, false, false)
    end
    if notes.stars == 0 and (whole(Game.call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", player)) or 0) > 0 then
        Game.call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", player)
    end
    put_clock_back(notes)
    put_money_back(notes)
    put_weapons_back(player, notes)
end

-- Comparing ----------------------------------------------------------------------------------------

type Line = { what: string, was: string, is: string, same: boolean?, note: string? } -- same is nil when it cannot be told

local function words(value: any): string
    return if value == nil then "unknown" elseif type(value) == "number" then string.format("%.14g", value) else tostring(value)
end

local function count_of(list: { [string]: any }): number
    local n = 0
    for _ in list do
        n += 1
    end
    return n
end

local found = 0 -- weapons you came back with
local function compare(was: Notes, is: Notes): { Line }
    local lines: { Line } = {}
    local function line(what: string, a: any, b: any, same: boolean?)
        if a == nil or b == nil then
            same = nil
        end
        table.insert(lines, { what = what, was = words(a), is = words(b), same = same })
    end
    local function near(a: any, b: any, by: number): boolean
        return a ~= nil and b ~= nil and math.abs(a - b) <= by
    end
    local away = if is.x ~= nil then Game.distance(was.x, was.y, was.z, is.x, is.y, is.z) else nil
    line("place, metres off", 0, away and math.floor(away * 10 + 0.5) / 10, near(0, away, 3))
    if was.heading ~= nil and is.heading ~= nil then
        local turned = math.deg(math.abs(math.atan2(math.sin(is.heading - was.heading), math.cos(is.heading - was.heading))))
        line("facing, degrees off", 0, math.floor(turned + 0.5), turned <= 20)
    end
    line("character", was.who, is.who, was.who == is.who)
    line("health", was.health, is.health, near(was.health, is.health, 5))
    line("stars", was.stars, is.stars, was.stars == is.stars)
    line("day", was.day, is.day, was.day == is.day)
    if was.hour ~= nil and was.minute ~= nil and is.hour ~= nil and is.minute ~= nil then
        local later = is.hour * 60 + is.minute - was.hour * 60 - was.minute
        line("time", string.format("%02d:%02d", was.hour, was.minute), string.format("%02d:%02d", is.hour, is.minute), later >= -1 and later <= 5)
    else
        line("time", nil, nil)
    end
    if was.weather ~= is.weather then
        Host.log("detour: the weather has moved on by itself, which does not count")
    end
    line("wallet", was.wallet, is.wallet, was.wallet == is.wallet)
    line("bank", was.bank, is.bank, was.bank == is.bank)
    if was.listed and is.listed then
        local lost, gained, less, more = 0, 0, 0, 0
        for weapon in was.weapons do
            if is.weapons[weapon] == nil then
                lost += 1
            end
        end
        for weapon in is.weapons do
            if was.weapons[weapon] == nil then
                gained += 1
                Host.log("detour: a new weapon, " .. tostring(weapon))
            end
        end
        for ammo, count in was.ammo do
            local now = is.ammo[ammo] or 0
            less += if now < count then 1 else 0
            more += if now > count then 1 else 0
        end
        local others = 0
        for ammo in is.ammo do
            others += if was.ammo[ammo] == nil then 1 else 0
        end
        line("weapons", count_of(was.weapons), string.format("%d, %d lost, %d new", count_of(is.weapons), lost, gained), lost == 0) -- what you found there is yours to keep
        found = gained
        line("ammo, kinds of it", count_of(was.ammo), string.format("%d, %d with less, %d with more, %d new", count_of(is.ammo), less, more, others), less == 0 and more == 0)
    else
        line("weapons", nil, nil)
    end
    line("weapon in hand", was.hands, is.hands, was.hands == is.hands)
    line("steps of the story", was.steps, is.steps, was.steps == is.steps)
    return lines
end

-- Into the log, one line for each thing, and the sum at the end. Returns how many have changed.
local function report(was: Notes, is: Notes, how: string): (number, number)
    local changed, unknown = {}, {}
    Host.log("detour: report, " .. how)
    for _, l in compare(was, is) do
        local verdict = if l.same == nil then "UNKNOWN" elseif l.same then "same" else "CHANGED"
        if l.same == nil then
            table.insert(unknown, l.what)
        elseif not l.same then
            table.insert(changed, l.what)
        end
        Host.log(string.sub(string.format("detour: %s: %s, was %s, is %s", l.what, verdict, l.was, l.is), 1, 230))
    end
    if was.steps ~= is.steps and was.step_list ~= nil and is.step_list ~= nil then
        for word, pair in { ["no longer"] = { was.step_list, is.step_list }, ["new"] = { is.step_list, was.step_list } } do
            local some = {}
            for node in pair[1] do
                if not pair[2][node] then
                    table.insert(some, node)
                end
            end
            Host.log(string.sub(string.format("detour: steps of the story, %d %s: %s", #some, word, table.concat(some, " ")), 1, 230))
        end
    end
    saves_there = 0
    if was.saves ~= nil and is.saves ~= nil then
        saves_there = math.max(is.saves - was.saves, 0)
        Host.log(if is.saves < was.saves then "detour: an older save is loaded now" else string.format("detour: the game saved the story %d times in between", saves_there))
    end
    Host.log("detour: a story mission is running: " .. words(in_story()))
    Host.log(string.sub(string.format("detour: result: %d changed (%s), %d unknown (%s)", #changed, table.concat(changed, ", "), #unknown, table.concat(unknown, ", ")), 1, 230))
    return #changed, #unknown
end

-- The can ------------------------------------------------------------------------------------------

local function remove_can()
    if can ~= nil then
        Objects.remove(can)
        can = nil
    end
    if can_mark ~= nil then
        marks:remove_blip(can_mark)
        can_mark = nil
    end
end

local function mark_goal(where: any, who: string?): number?
    local id = marks:add_coord_blip(where.x, where.y, where.z, { color = Host.MARK_YELLOW, scale = 1.6, who = who })
    Host.log(string.format("detour: the mark for the task is number %s at %.0f %.0f%s", tostring(id), where.x, where.y, if who ~= nil then ", " .. who else ""))
    return id
end

local function clear_objective()
    if objective ~= nil then
        Game.call("VISE::_CLEAR_OBJECTIVE", "u32->b", objective)
        objective = nil
    end
end

local function show_objective()
    clear_objective()
    if not cfg.detour_objective or task == "" or not Host.has_native("VISE::_SHOW_OBJECTIVE") then
        return
    end
    local words = UseKey.fill(task)
    local text = buffer.create(#words + 1)
    buffer.writestring(text, 0, words)
    local id = Game.call("VISE::_SHOW_OBJECTIVE", "buf,i32->u32", text, 0)
    objective = if type(id) == "number" and id > 0 then id else nil
    Host.log("detour: the game's own task line: " .. (if objective ~= nil then "shown" else "not shown"))
end

-- What to do now, and where: with a mark and the way there. Without a place only the words.
local function set_task(what: string, where: { x: number, y: number, z: number }?)
    if what == task and where == goal then
        return
    end
    if where ~= goal then
        if goal_mark ~= nil then
            marks:remove_blip(goal_mark)
            goal_mark = nil
        end
        goal, away_now = where, nil
        if where ~= nil then
            goal_mark = mark_goal(where, if where == place then "Bob" else (where :: any).who)
        end
    end
    if what ~= task then
        task = what
        Host.log("detour: task: " .. what)
        show_objective()
    end
end

local also: { any } = {}

-- Everything that says where to go.
local function clear_task()
    set_task("", nil)
    also = {}
    Route.clear()
    inbox, speech = nil, nil
end

local HOMES_AFTER = 8.0 -- seconds in which "You are back" can be read, before your home has something to say
local homes_at = 0.0

local function leave_quest()
    quest = nil
    local roam = Outbreak.called(MODE)
    if roam ~= nil then
        roam.quest = nil
    end
end

local function remove_bob()
    Mission.stop()
    local p = place
    place = nil
    if p == nil then
        return
    end
    if p.ped ~= nil then
        Game.delete_ped(p.ped)
    end
end

-- Why you cannot leave right now, or nil.
local function refuses(player: string): string?
    if Game.dead(player) then
        return "Not while you are down"
    elseif Game.in_vehicle(player) then
        return "Get out of the vehicle first"
    elseif Outbreak.phase ~= "off" then
        return "End the game that is running first"
    elseif in_story() == true then
        return "Not during a story mission"
    elseif (whole(Game.call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", player)) or 0) > 0 then
        return "Lose the police first"
    elseif Game.screen_hidden() then
        return "Not yet"
    end
    return nil
end

local function put_can()
    local player = player_now()
    if player == nil then
        return
    end
    if phase ~= "off" and phase ~= "can" then
        Notices.say("You are on a detour already")
        return
    end
    local why = refuses(player)
    if why ~= nil then
        Notices.say(why)
        return
    end
    local x, y, z = Spots.near(player, CAN_AWAY, false)
    if x == nil then
        x, y, z = Game.position(player)
        if x == nil then
            return
        end
    end
    remove_can()
    can = Objects.create(CAN, x :: number, y, z)
    can_mark = marks:add_coord_blip(x, y, z, { color = Host.MARK_GOAL, scale = 1.1 })
    go("can")
    Notices.say(string.format("Save your game first. Then walk to the can and press %s", UseKey.name()))
end

-- You have drunk it: what you have is written down, and off you go.
local function set_off(player: string, q: any)
    remove_can()
    current, facts = q, recall(q)
    Events.fire("trying", false)
    local number = next_of(q)
    local wanted = tonumber(string.match(cfg.quest_from, "%d+") or "")
    if wanted ~= nil then
        number = math.clamp(wanted, 1, #q.missions)
    end
    Mission = q.missions[number]
    Host.log(string.format("quest: %s, mission %d: %s", q.name, number, Mission.name))
    go("reading")
    Host.log("detour: drinking, " .. VERSION)
    read(player, function(notes)
        before, outcome, tries = notes, "", 0
        if not Host.save(OPEN, to_text(notes)) then
            Host.problem("detour: the notes could not be saved, so a forced quit cannot be compared")
        end
        Host.log(string.format("detour: noted %d weapons, %s kinds of ammo, wallet %s, bank %s", count_of(notes.weapons), count_of(notes.ammo), words(notes.wallet), words(notes.bank)))
        go("leaving")
    end)
end

-- There --------------------------------------------------------------------------------------------

local head_back: (how: string) -> ()

-- Before the last bite kills you: you go down without dying, so no hospital, no bill and no waiting.
local LAST = 0.12 -- of your health
local fell = false
Zombies.spare = function(ped: string, damage: number): number
    if fell then
        return 0
    elseif phase ~= "there" or ped ~= player_now() then
        return damage
    end
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    if type(most) ~= "number" or type(now) ~= "number" or now <= 0 or now - damage > most * LAST then
        return damage
    end
    fell = true
    Host.log("detour: down, without dying")
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
    Game.knock_over(ped, 4000)
    return 0
end

Zombies.on_quest = function(): boolean
    return phase ~= "off" and phase ~= "can"
end

local function up_again(player: string)
    if fell then
        fell = false
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", player, false)
        Gear.second_wind(player)
    end
end

-- What a mission can do.
local trip: any = {}
trip.task = set_task

-- More places to keep an eye on beside the task, each { at = a place that can move, name = "Beach van", state = "leaves in 1:20" }.
-- The list is kept as it is, so whoever made it can change what it says. Nil for none.
function trip.also(list: { any }?)
    also = list or {}
end
function trip.messages(from: string, list: { { string } })
    inbox, inbox_from, inbox_age, inbox_seen = list, from, 0.0, 0
end
function trip.say(who: string, lines: { string }, each: number)
    speech = { who = who, lines = lines, each = each, age = 0.0 }
    for _, line in lines do
        Host.log(string.format("detour: %s: %s", if who == "" then "words" else who, line))
        if kit == nil then
            Notices.say(line)
        end
    end
end
function trip.saying(): boolean
    return speech ~= nil
end
function trip.quiet() -- no more messages or words
    inbox, speech = nil, nil
end
function trip.away_from(at: { x: number, y: number, z: number }?): number
    local player = player_now()
    if at == nil or player == nil then
        return math.huge
    end
    local x, y = Game.position(player)
    return if x ~= nil then Game.distance(x, y, 0, at.x, at.y, 0) else math.huge
end
function trip.bob_is_there(): boolean
    return place ~= nil and place.ped ~= nil and Game.exists(place.ped)
end
function trip.bob_stands(): { x: number, y: number, z: number }?
    local p = place
    if p == nil or p.ped == nil or not Game.exists(p.ped) then
        return nil
    end
    local x, y, z = Game.position(p.ped)
    return if x ~= nil then { x = x, y = y, z = z } else nil
end
function trip.away_from_bob(): number
    return trip.away_from(trip.bob_stands() or place)
end
function trip.bob_looks() -- at you
    local at, player = trip.bob_stands(), player_now()
    if at ~= nil and player ~= nil then
        local x, y = Game.position(player)
        if x ~= nil then
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", (place :: any).ped, math.atan2(-(x - at.x), y - at.y))
        end
    end
end

-- Lost, but you are on your feet: a moment of black, and on from the last safe point.
function trip.fail(title: string, help: string)
    if phase == "there" then
        Host.log("quest: lost: " .. title)
        fails, try_again = { title, help }, true
        Voice.say("angry")
        clear_task()
        go("leaving")
    end
end
function trip.jump(player: string, to: any) -- for test runs
    if to ~= nil then
        Travel.to(player, to.x, to.y, to.z, to.heading)
    end
end
function trip.moving(): boolean
    return Travel.busy()
end
function trip.fact(key: string, value: string)
    facts[key] = value
    remember(current, facts)
end
function trip.did(key: string)
    Score.did(key)
end
function trip.has_guns(): boolean
    local notes = before
    return notes == nil or count_of(notes.ammo) > 0
end

-- The home closest to where you are, and a place in front of it. Nothing when the game does not know its street.
local to_find: any = nil -- the place you are brought near to, before the street to wake up in is looked for
local brought = false -- near to where you wake up, but not there yet
local function find_home(x: number, y: number, z: number): (number?, number, number)
    local best, least = HOMES[1], math.huge
    for _, home in HOMES do
        local away = Game.distance(x, y, 0, home.x, home.y, 0)
        if away < least then
            best, least = home, away
        end
    end
    door, home_name = nil, best.name
    if least > FAR and not brought then -- the game only knows the streets around you
        return best.x, best.y, z
    end
    local sx, sy, sz = Spots.street(best.x, best.y, z, HOME_STREET)
    if sx == nil then
        sx, sy, sz = Spots.around(best.x, best.y, z, 25)
    end
    if sx == nil then
        Host.log("detour: no street known at " .. best.name .. ", you wake up where you drank")
        return nil, 0, 0
    end
    door = { x = best.x, y = best.y, z = sz }
    local wx, wy, wz = sx, sy, sz
    for _ = 1, 6 do -- far enough from the door to see it
        local tx, ty, tz = Spots.around(best.x, best.y, sz, 20)
        if tx ~= nil and Game.distance(tx, ty, 0, best.x, best.y, 0) >= 9 then
            wx, wy, wz = tx, ty, tz
            break
        end
    end
    Host.log(string.format("detour: home is %s, %.0f m from here, you wake up %.0f m from its door", best.name, least, Game.distance(wx :: number, wy, 0, best.x, best.y, 0)))
    return wx, wy, wz
end

-- Travel.to takes along whatever you sit in, and a bus of ours has no business in your story.
local function get_out(player: string)
    if Game.in_vehicle(player) then
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", player, false, false)
        Host.log("detour: out of the vehicle first")
    end
end

-- It is dark: off to where you wake up.
local function fall_asleep(player: string)
    local notes = before :: Notes
    tries += 1
    get_out(player)
    remove_bob()
    leave_quest()
    if Outbreak.phase ~= "off" then
        Outbreak.finish("On to the next try", true)
    end
    if Mission.wake ~= nil then
        local roam = Outbreak.called(MODE)
        if roam ~= nil then
            roam.quest = { quiet = true }
        end
        door = nil
        if tries == 1 then
            end_title, end_help = Mission.opening[1], Mission.opening[2]
        elseif try_again then
            end_title, end_help = fails[1], fails[2]
        else
            end_title, end_help = Mission.again[1], Mission.again[2]
        end
        try_again = false
        local x, y, z = Game.position(player)
        local from = if x ~= nil and tries == 1 then { x = x, y = y, z = z } else { x = notes.x, y = notes.y, z = notes.z }
        local near = if tries == 1 then Mission.anchor(from) else nil
        if near ~= nil and Game.distance(near.x, near.y, 0, from.x, from.y, 0) > FAR then
            to_find = near
            Travel.to(player, near.x, near.y, near.z)
        else
            local at = Mission.wake(from, tries == 1)
            Travel.to(player, at.x, at.y, at.z, at.heading)
        end
        end_until = Game.now + WAKE_LEAST + 1.5
        go("waking")
        return
    end
    if tries == 1 then
        end_title, end_help = "SIX WEEKS LATER", "You wake up at home. It is very quiet"
    else
        end_title, end_help = "YOU WAKE UP AT HOME", "Again"
    end
    door = nil
    local roam = Outbreak.called(MODE)
    if roam ~= nil then
        roam.quest = { quiet = true } -- so that your home does not offer the other city now
    end
    if cfg.detour_home_first then
        brought = false
        local x, y, z = find_home(notes.x, notes.y, notes.z)
        if x ~= nil and door == nil then
            to_find = notes
            Travel.to(player, x, y, z)
            end_until = Game.now + WAKE_LEAST + 1.5
            go("waking")
            return
        elseif x ~= nil then
            Travel.to(player, x, y, z, math.atan2(-((door :: any).x - x), (door :: any).y - y))
        end
    end
    if door == nil then
        end_help = if tries == 1 then "The same street. It is very quiet" else "Again"
        if tries > 1 then
            Travel.to(player, notes.x, notes.y, notes.z - 1, notes.heading)
        end
    end
    end_until = Game.now + WAKE_LEAST + 1.5
    go("waking")
end

-- You are near it now, so the streets are known: on to where you wake up.
local function find_the_street(player: string)
    local near = to_find
    to_find = nil
    if Mission.wake ~= nil then
        local at = Mission.wake(near, true)
        Travel.to(player, at.x, at.y, at.z, at.heading)
    else
        brought = true
        local x, y, z = find_home(near.x, near.y, near.z)
        if x ~= nil and door ~= nil then
            Travel.to(player, x, y, z, math.atan2(-((door :: any).x - x), (door :: any).y - y))
        else
            Travel.to(player, near.x, near.y, near.z - 1, near.heading)
        end
    end
    end_until = Game.now + WAKE_LEAST
    since = 0.0
end

local function who_you_are(player: string): string
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", player)
    for name, of in PEOPLE do
        if tostring(model) == tostring(Host.model_hash(of)) then
            return name
        end
    end
    return "You"
end

local function wake_up(player: string)
    local roam = Outbreak.called(MODE)
    local x, y, z = Game.position(player)
    if roam == nil or x == nil then
        Notices.say("Take Back Leonida did not load. See vise.log")
        end_title, end_help = "YOU ARE BACK", current.name .. " did not work this time"
        head_back("it could not start")
        return
    end
    outcome, up_for = "", 0.0
    up_again(player)
    trip.tries, trip.facts, trip.woke = tries, facts, { x = x, y = y, z = z }
    trip.door, trip.bob, trip.name = nil, nil, who_you_are(player)
    if Mission.wake ~= nil then
        roam.quest = { quiet = true } -- your homes do not offer anything meanwhile
        Mission.prepare(function(): any
            return { { "Mission", string.format("%d of %d", Mission.number, Mission.of) } }
        end)
        Outbreak.play(Mission.mode)
        Host.log(string.format("detour: there, try %d", tries))
        go("there")
        Mission.start(trip)
        return
    end
    local at = Kit.street({ x = x, y = y, z = z }, cfg.detour_way)
    local bx, by, bz = at.x, at.y, at.z
    place = { x = bx :: number, y = by, z = bz, ped = nil, coming = false, next_try = 0.0, heading = 0.0 }
    roam.quest = { quiet = true }
    City.prepare(Mission.name, { empty = 1 }, function(): any
        return { { "Mission", string.format("%d of %d", Mission.number, Mission.of) } }
    end)
    Outbreak.play(City.NAME)
    trip.bob, trip.door = place, door
    if door ~= nil and trip.away_from(door) > 60 then
        trip.door = nil -- something went wrong on the way there
    end
    Host.log(string.format("detour: there, try %d, Bob is %.0f m away", tries, trip.away_from_bob()))
    Mission.start(trip)
    go("there")
end

local function bring_bob(p: any)
    local model = Kinds.character(Bob.name, Bob.stand_ins)
    if model == nil then
        return
    end
    local spot = Kit.beside({ x = p.x, y = p.y, z = p.z }, 5)
    local x, y, z = spot.x, spot.y, spot.z
    p.coming, p.next_try = true, Game.now + BOB_EVERY
    spawner:spawn_async({ model = model, x = x, y = y, z = z, behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
        p.coming = false
        if ped == nil then
            Host.problem("detour: Bob could not appear: " .. tostring(problem))
            return
        end
        spawner:untrack(ped)
        if place ~= p then
            Game.delete_ped(ped)
            return
        end
        p.ped = ped
        p.heading = whole(Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)) or 0.0
        local player = player_now()
        if player ~= nil then
            trip.bob_looks()
            p.heading = whole(Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)) or p.heading
        end
        local at = trip.bob_stands()
        if at ~= nil then
            p.x, p.y, p.z = at.x, at.y, at.z -- the mark goes to where he stands
            if goal == p and goal_mark ~= nil then
                marks:set_blip_coords(goal_mark, at.x, at.y, at.z)
            end
            Mission.bob_came(at.x, at.y, at.z, p.heading)
        end
        Game.make_nobody(ped) -- zombies leave Bob alone, he has to be there when you come
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
        Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
        Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
        Host.log("detour: Bob is there")
    end)
end

-- The date must not change while you are away, so half past eleven becomes half past ten again.
local function hold_night()
    local hour = Game.call("CLOCK::GET_CLOCK_HOURS", "->i32")
    local minute = Game.call("CLOCK::GET_CLOCK_MINUTES", "->i32")
    if hour == NIGHT_LATE and type(minute) == "number" and minute >= 30 then
        Game.call("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", NIGHT_AT, 30, 0, false)
    end
end

function head_back(how: string)
    outcome, travelled, to_find = how, false, nil
    Host.log("detour: the mission is over: " .. how)
    clear_task() -- Bob himself stays until it is dark
    if how ~= "done" then
        end_title, end_help = "YOU ARE BACK", current.name .. " lets you go. For now"
    end
    end_until = -math.huge
    go("back")
end

-- Away from it all without touching anything: the story has taken over, or this is another save.
local function drop(why: string, forget: boolean)
    Host.log("detour: called off, nothing is put back: " .. why)
    local player = player_now()
    if player ~= nil then
        up_again(player)
    end
    remove_can()
    clear_task()
    remove_bob()
    leave_quest()
    reader, dark, to_find = nil, 0.0, nil
    end_until = -math.huge
    if Outbreak.phase ~= "off" then
        Outbreak.finish("The detour is called off: " .. why, true)
    end
    if forget then
        Host.save(OPEN, "")
        before = nil
    end
    afterwards = nil
    go("off")
end

-- The mission is done. The next one waits, now or another time.
function trip.done(title: string, help: string)
    end_title, end_help = title, help
    facts.next = tostring(Mission.number + 1)
    remember(current, facts)
    if current.missions[Mission.number + 1] == nil and current.key ~= "other_side" then -- that one says so itself
        Score.did("won_" .. current.key)
    end
    if current.missions[Mission.number + 1] == nil or cfg.quest_after == GO_HOME then
        head_back("done")
        return
    end
    Host.log("quest: mission done")
    clear_task()
    end_until, asked_on = -math.huge, false
    go("between")
end

-- Back to the story without having finished: the mission waits for you.
function trip.leave(title: string, help: string)
    end_title, end_help = title, help
    head_back("done")
end

local function go_on()
    Mission = current.missions[Mission.number + 1]
    tries, end_until = 0, -math.huge
    go("leaving")
end

-- It is dark after a mission: do you want to go on?
local function think_between(player: string)
    local fade = if cfg.detour_fade then FADE else 0
    if since < fade then
        return
    elseif Outbreak.phase ~= "off" then
        Kit.out_of_the_bus(player)
        end_until = Game.now + END_BLACK + 1
        remove_bob()
        leave_quest()
        Outbreak.finish("Mission done", true)
        local roam = Outbreak.called(MODE)
        if roam ~= nil then
            roam.quest = { quiet = true }
        end
        return
    elseif afterwards ~= nil then -- that is an answer too
        if asked_on then
            Shop.close()
        end
        head_back("done")
        return
    elseif since < fade + END_BLACK + 0.5 or asked_on then
        if asked_on and not Shop.is_open() and since > fade + END_BLACK + 1.5 then
            head_back("done") -- closed without a pick
        end
        return
    elseif cfg.quest_after == STRAIGHT_ON then
        go_on()
        return
    end
    asked_on = true
    local next_one = current.missions[Mission.number + 1]
    local open = Shop.open({
        title = "What now?",
        fresh = true,
        items = {
            { name = string.format("On to mission %d", next_one.number), help = next_one.name .. ". It starts right away.", on = true },
            { name = "Back to your story", help = "Everything as you left it. The quest waits for you." },
        },
        price = function()
            return ""
        end,
        buy = function(item): string
            Shop.close()
            if phase == "between" then
                if item.on then
                    go_on()
                else
                    head_back("done")
                end
            end
            return ""
        end,
    })
    if not open then
        go_on()
    end
end

local function think_there(player: string)
    local p = place
    if Game.dead(player) then
        fell = false
        clear_task()
        go("down")
        return
    elseif fell then
        clear_task()
        go("leaving")
        return
    elseif (p == nil and Mission.wake == nil) or (since > 5 and Outbreak.phase == "off") then
        head_back("the other city was ended")
        return
    end
    if Mission.wake == nil then
        hold_night()
    end
    if p ~= nil and not trip.bob_is_there() and trip.away_from(p) <= BOB_FROM and not p.coming and Game.now >= p.next_try then
        bring_bob(p)
    end
    local to = goal
    away_now = if to == nil then nil elseif p ~= nil and to == p then trip.away_from_bob() else trip.away_from(to)
    if to ~= nil and (to :: any).moves then -- it drives about, so the mark follows it and there is no way drawn
        if goal_mark ~= nil then
            marks:set_blip_coords(goal_mark, to.x, to.y, to.z)
        end
        Route.clear()
        if (to :: any).moves == "once" then
            (to :: any).moves = nil -- it stands still now, so there is a way to it again
        end
    elseif to ~= nil and cfg.detour_route then
        Route.to(to.x, to.y, to.z) -- as often as you like, and it leaves a mark of your own alone
    else
        Route.clear()
    end
end

-- In case the list of the story's steps was still empty when you drank. Nothing in the other city moves the story.
local function note_steps_late()
    local notes = before
    if notes ~= nil and notes.steps == nil then
        notes.steps, notes.step_list = story_steps()
        if notes.steps ~= nil then
            Host.log(string.format("detour: the steps of the story came later: %s", notes.steps))
            Host.save(OPEN, to_text(notes))
        end
    end
end

-- Home ---------------------------------------------------------------------------------------------

local GETS_OUT_WITHIN = 10.0 -- seconds, with the fade
local next_get_out = 0.0
local TRIPS_BACK, NOT_THERE = 2, 15.0 -- so many more tries, and metres
local trips_back = 0

local function come_back(player: string)
    local notes = before :: Notes
    if not travelled and Game.in_vehicle(player) and since < GETS_OUT_WITHIN then
        Ride.close() -- it no longer holds you in your seat
        if Game.now >= next_get_out then -- the game needs a moment for it, and until then the vehicle would come along
            next_get_out = Game.now + 0.5
            get_out(player)
        end
        return
    end
    if not travelled then
        travelled, trips_back = true, 0
        up_again(player)
        get_out(player)
        Kit.out_of_the_bus(player)
        remove_bob()
        leave_quest()
        if Outbreak.phase ~= "off" then
            Outbreak.finish("You are back where you drank the can", true)
        end
        local roam = Outbreak.called(MODE)
        if roam ~= nil then
            roam.quest = { quiet = true } -- until you are out of reach of your home, or it offers the other city
        end
        Travel.to(player, notes.x, notes.y, notes.z - 1, notes.heading) -- it lands a metre above, and notes say where your middle was
        return
    elseif Travel.busy() and since < LONGEST_TRIP then
        return
    end
    local x, y = Game.position(player)
    if x ~= nil and trips_back < TRIPS_BACK and Game.distance(x, y, 0, notes.x, notes.y, 0) > NOT_THERE then
        trips_back += 1
        Host.log(string.format("detour: still %.0f m away, so once more", Game.distance(x, y, 0, notes.x, notes.y, 0)))
        since = 0.0
        Game.call("ENTITY::DETACH_ENTITY", "h,b,b->", player, false, false)
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", player, false, false)
        Travel.to(player, notes.x, notes.y, notes.z - 1, notes.heading)
        return
    end
    if cfg.detour_back then
        put_back(player, notes)
    end
    quest = nil
    restored = false
    go("settling")
end

local function finish(is: Notes)
    local was = before
    homes_at = Game.now + HOMES_AFTER
    before = nil
    Host.save(OPEN, "")
    go("off")
    local next_mode = afterwards
    afterwards = nil
    if next_mode ~= nil then
        Outbreak.play(next_mode)
    end
    if was == nil then
        return
    end
    local changed = report(was, is, outcome .. (if cfg.detour_back then ", put back" else ", not put back"))
    if saves_there > 0 then -- that save has you in the other city
        Notices.say("The game saved while you were away. Best to save once more now")
    else
        Notices.say(if changed > 0 then "You are back" elseif found > 0 then "You are back, and what you found is yours to keep" else "You are back, and everything is as you left it")
    end
end

-- After a forced quit ------------------------------------------------------------------------------

-- The notes are still there, so the last detour never came to its end. This says how the save looks compared to them, and
-- the row on the page can put it right.
local function look_for_open(player: string)
    local notes = from_text(Host.load(OPEN))
    if notes == nil then
        return
    end
    Host.log("detour: the last one was cut short, its notes are still here")
    read(player, function(is)
        report(notes, is, "after a load or a quit halfway, nothing put back yet")
        Notices.say("Your last detour was cut short. Settings, Detour, can take you back")
    end)
end

Settings.action({ tab = TAB, key = "detour_can", label = "Put the can here", help = "Next to you. Walk to it and drink it with the Do it key. Not during a mission, in a vehicle or with stars.", run = put_can, closes = true })
Settings.action({
    tab = TAB,
    key = "detour_home",
    label = "Take me back now",
    help = "Ends the detour, also one that was cut short because the game was closed. Before you drink, it takes the can away.",
    closes = true,
    run = function()
        if phase == "down" and Game.dead(player_now() or "") then
            Notices.say("Get up first")
        elseif phase == "there" or phase == "waking" or phase == "down" or phase == "between" then
            head_back("you asked to go back")
        elseif phase == "can" then
            remove_can()
            go("off")
            Notices.say("The can is gone")
        elseif phase == "off" and reader == nil then
            local player = player_now()
            local notes = from_text(Host.load(OPEN))
            if notes == nil or player == nil then
                Notices.say("There is no detour to come back from")
                return
            end
            local why = refuses(player)
            if why ~= nil then
                Notices.say(why)
                return
            end
            before, outcome, travelled = notes, "cut short, then taken back", false
            go("back")
        end
    end,
})
Settings.action({ tab = MISSIONS, key = "quest_skip", label = "Skip this part", help = "For trying things out. First it brings you to where the mission goes on, the second time it does it for you.", closes = true, run = function()
    local player = player_now()
    if phase ~= "there" or player == nil or Mission.skip == nil then
        Notices.say(if phase == "there" then "Not in this mission" else "You are not in a mission")
        return
    end
    Events.fire("trying", true)
    Mission.skip(player)
end })
for _, q in Quests.list do
    Settings.action({ tab = MISSIONS, key = "quest_reset_" .. q.key, label = "Start over: " .. q.name, help = "Forgets how far you are in it.", run = function()
        Host.save("quest_" .. q.key, "")
        Notices.say(q.name .. " starts from the beginning")
    end })
end
Settings.action({
    tab = TAB,
    key = "detour_forget",
    label = "Forget a cut short one",
    help = "Throws the notes of it away. Nothing in your game changes.",
    run = function()
        if phase == "off" then
            Host.save(OPEN, "")
            Notices.say("Forgotten")
        end
    end,
})

-- Voices, a first look -----------------------------------------------------------------------------

-- Which of their own lines the game has people say, by number: to find out whether we could ask for one. Only numbers go into
-- the log, never a sound. Off, because these have not been tried in the game yet.
Settings.switch({ tab = TAB, key = "detour_listen", shown = function() return Settings.values.testing_tools == true end, label = "Note what people say", help = "Writes the numbers of the game's own voice lines into vise.log. A test of its own: leave it off for the detour.", default = false })
Settings.action({
    tab = TAB,
    key = "detour_pain",
    shown = function() return Settings.values.testing_tools == true end, 
    label = "Sound of pain",
    help = "Asks the game for one from you. A test of its own.",
    closes = true,
    run = function()
        local player = player_now()
        if player == nil or not Host.has_native("AUDIO::PLAY_PAIN") then
            Notices.say("This VISE cannot do that")
            return
        end
        Host.log("detour: voice, asked for a sound of pain")
        Game.call("AUDIO::PLAY_PAIN", "h,i32,f32,b->", player, 6, 0.0, false)
    end,
})
local LISTEN_EVERY, MOST_LINES = 0.5, 150
local next_listen, noted = 0.0, 0
local said: { [string]: number } = {}

local function listen(player: string)
    if not cfg.detour_listen or Game.now < next_listen or noted >= MOST_LINES or not Host.has_native("AUDIO::_GET_LAST_PLAYED_SPEECH_FOR_PED") then
        return
    end
    next_listen = Game.now + LISTEN_EVERY
    local about = { [player] = true }
    Game.add_people_near(player, about)
    local asked = 0
    for ped in about do
        asked += 1
        if asked > 12 then
            break
        end
        if Game.exists(ped) and not Game.dead(ped) then
            local line = whole(Game.call("AUDIO::_GET_LAST_PLAYED_SPEECH_FOR_PED", "h->u32", ped))
            if line ~= nil and line ~= 0 and said[ped] ~= line then
                said[ped] = line
                noted += 1
                -- What kind of line it is, and whose voice: with these two one could be asked for.
                local kind = if Host.has_native("AUDIO::_GET_PLAYING_SPEECH_CONTEXT") then whole(Game.call("AUDIO::_GET_PLAYING_SPEECH_CONTEXT", "h->u32", ped)) else nil
                local voice = if Host.has_native("AUDIO::GET_AMBIENT_VOICE_NAME_HASH") then whole(Game.call("AUDIO::GET_AMBIENT_VOICE_NAME_HASH", "h->u32", ped)) else nil
                Host.log(string.format("detour: voice, %s said 0x%08X, kind 0x%08X, voice 0x%08X", if ped == player then "you" else "somebody", line, kind or 0, voice or 0))
            end
        end
    end
end

-- Every frame --------------------------------------------------------------------------------------

local function another_save(): boolean
    local now = Host.save_number()
    return before ~= nil and before.load ~= nil and now ~= nil and now ~= before.load
end

local AWAY = { reading = true, leaving = true, waking = true, there = true, down = true, between = true, back = true, settling = true, comparing = true }

Events.on("tick", function(dt: number)
    marks:tick()
    spawner:tick(dt)
    Voice.quest = phase == "there"
    if phase == "off" and checked_open and reader == nil and not cfg.detour_listen then
        return
    end
    since += dt
    local busy = kit ~= nil and kit.busy()
    if inbox ~= nil and dark == 0 and not busy then
        inbox_age += dt
        local seen = math.clamp(math.floor((inbox_age - TEXT_FIRST) / TEXT_EVERY) + 1, 0, #inbox)
        if seen > inbox_seen then
            inbox_seen = seen
            local text = inbox[seen]
            Host.log(string.format("detour: message, %s: %s", text[1], text[2]))
            if kit == nil then
                Notices.say(text[1] .. ": " .. text[2])
            elseif text[1] ~= "You" and Host.has_native("VISE::_PHONE_PLAY_SOUND") then
                Game.call("VISE::_PHONE_PLAY_SOUND", "u32->b", MESSAGE_SOUND)
            end
        end
        if inbox_age > TEXT_FIRST + TEXT_EVERY * (#inbox - 1) + TEXTS_STAY then
            inbox = nil
        end
    end
    if speech ~= nil and not busy then
        speech.age += dt
        if speech.age >= speech.each * #speech.lines then
            speech = nil
        end
    end
    local want = if phase == "leaving" or phase == "waking" or phase == "between" or phase == "back" or (phase == "settling" and since < 1.0) then 1 else 0
    dark = if cfg.detour_fade then math.clamp(dark + (if want == 1 then dt else -dt) / FADE, 0, 1) else 0
    local player = player_now()
    if player == nil then
        return
    end
    go_on_reading()
    listen(player)
    if not checked_open and not Game.screen_hidden() then
        checked_open = true
        look_for_open(player)
    end
    if can ~= nil then
        Objects.settle(can)
    end
    if AWAY[phase] and Game.now >= next_think then
        next_think = Game.now + 0.25
        if outcome ~= "cut short, then taken back" and another_save() then
            drop("another save was loaded", false) -- the notes stay: this save may have been made while you were away
            before, checked_open = nil, false
            return
        elseif phase ~= "reading" and in_story() == true then
            drop("a story mission has started", true)
            return
        end
        if phase == "there" then
            note_steps_late()
        end
    end
    if phase == "can" then
        local x, y, z = Game.position(player)
        local c = can
        local close = c ~= nil and x ~= nil and Game.distance(x, y, z, c.x, c.y, c.z) <= CAN_REACH + 1
        if close then
            OwnPrompt.offer({ text = "Drink it", x = c.x, y = c.y, z = c.z })
        end
        if close and UseKey.pressed() then
            local why = refuses(player)
            if why ~= nil then
                Notices.say(why)
                return
            end
            set_off(player, Quests.list[1])
        end
    elseif phase == "leaving" then
        if since >= (if cfg.detour_fade then FADE + BLACK else 0) then
            fall_asleep(player)
        end
    elseif phase == "waking" then
        Puffs.clear() -- those from before would stand in a row across the screen
        if to_find ~= nil then
            if not Travel.busy() or since >= WAKE_MOST then
                find_the_street(player)
            end
        elseif (since >= WAKE_LEAST and not Travel.busy()) or since >= WAKE_MOST then
            wake_up(player)
        end
    elseif phase == "there" then
        think_there(player)
        if phase == "there" then
            Mission.think(player, dt)
        end
        if phase == "there" then
            Mission.frame()
        end
    elseif phase == "down" then
        up_for = if Game.dead(player) or Game.screen_hidden() then 0 else up_for + dt
        if up_for >= UP_FOR then
            remove_bob() -- you wake up at home once more
            leave_quest()
            go("leaving")
        end
    elseif phase == "between" then
        if Outbreak.phase ~= "off" then
            Mission.frame()
        end
        think_between(player)
    elseif phase == "back" then
        if place ~= nil or (Mission.wake ~= nil and Outbreak.phase ~= "off") then
            Mission.frame()
        end
        if outcome ~= "cut short, then taken back" and end_until < Game.now and not travelled and since >= (if cfg.detour_fade then FADE else 0) then
            end_until = Game.now + END_FOR
        end
        if since >= (if cfg.detour_fade then FADE + END_BLACK else 0) then
            come_back(player)
        end
    elseif phase == "off" then
        if homes_at > 0 and Game.now >= homes_at then
            homes_at = 0.0
            leave_quest()
        end
    elseif phase == "settling" then
        if not restored and since >= SETTLES / 2 then
            restored = true
            if cfg.detour_back then
                put_ammo_back(player, before :: Notes)
                put_clock_back(before :: Notes) -- again, because the other city gives back its own idea of the time
            end
        elseif since >= SETTLES then
            go("comparing")
            read(player, finish)
        end
    end
end)

-- In lines no wider than that.
local function in_lines(text: string, size: number, room: number): { string }
    local lines, line = {}, ""
    for _, word in string.split(text, " ") do
        local longer = if line == "" then word else line .. " " .. word
        if line ~= "" and Host.text_width(longer, size) > room then
            table.insert(lines, line)
            line = word
        else
            line = longer
        end
    end
    table.insert(lines, line)
    return lines
end

if kit ~= nil then
    local PHONE_W, PHONE_TOP, SIZE = 480, 250, 24
    local bubbles: { { lines: { string }, wide: number } } = {}
    local bubbles_of: any = nil

    -- Like messages on a phone: they stay, and the next one comes below.
    local function draw_texts()
        local draw, list = kit.draw, inbox :: { { string } }
        if bubbles_of ~= list then
            bubbles_of = list
            table.clear(bubbles)
            for i, text in list do
                local lines, wide = in_lines(text[2], SIZE, PHONE_W - 76), 0
                for _, line in lines do
                    wide = math.max(wide, Host.text_width(line, SIZE))
                end
                bubbles[i] = { lines = lines, wide = wide + 32 }
            end
        end
        local x, y = draw.width() - PHONE_W - 30, PHONE_TOP
        local high = 66
        for i = 1, inbox_seen do
            high += #bubbles[i].lines * 30 + 32
        end
        draw.rect(x, y, PHONE_W, high, Look.INK)
        draw.text("NEW MESSAGE FROM " .. inbox_from, x + (if cfg.detour_name then 44 else 20), y + 14, { size = 28, face = "heavy", color = Look.YELLOW })
        if cfg.detour_name then
            Icons.draw(draw, inbox_from, x - 36, y - 26, 72)
        end
        y += 58
        for i = 1, inbox_seen do
            local bubble, mine = bubbles[i], list[i][1] == "You"
            local left = if mine then x + PHONE_W - 20 - bubble.wide else x + 20
            draw.rect(left, y, bubble.wide, #bubble.lines * 30 + 20, if mine then Look.YELLOW else Look.CREAM)
            for n, line in bubble.lines do
                draw.text(line, left + 16, y + 8 + (n - 1) * 30, { size = SIZE, face = "bold", color = Look.INK })
            end
            y += #bubble.lines * 30 + 32
        end
    end

    local function draw_task()
        local draw = kit.draw
        local far = if away_now ~= nil then string.format("%d m", away_now) else ""
        local title = UseKey.fill(task)
        local a, b = Host.text_width(title, 34) + 8, if far ~= "" then Host.text_width(far, 34) + 8 else -24
        local who = if goal ~= nil and cfg.detour_name then (if goal == place then "Bob" else (goal :: any).who) else nil
        local wide = a + b + 72
        local x = (draw.width() - wide) / 2
        draw.rect(x, 24, wide, 60, Look.INK)
        draw.rect(x, 24, 10, 60, Look.YELLOW)
        draw.text(title, x + 28, 33, { size = 34, face = "heavy", color = Look.YELLOW })
        draw.text(far, x + wide - 20, 33, { size = 34, face = "heavy", color = Look.CREAM, align = "right" })
        if who ~= nil then
            Icons.draw(draw, who, x - 78, 18, 72)
        end
        UseKey.picture(title, draw.rect, x + wide + 8, 24, 60, Look.INK, Look.CREAM, Look.YELLOW)
    end

    -- Where to go: a pin over the place, or an arrow at the side when it is not ahead of you.
    local PIN, NO_PIN_AT = 16, 7.0
    local function draw_pointer(who: string?)
        local draw, player = kit.draw, player_now()
        local at = goal
        if at == nil or player == nil or away_now == nil or away_now < NO_PIN_AT then
            return
        end
        local px, py = Game.position(player)
        local cx, _, _, dx, dy = Game.line_of_sight()
        if px == nil or cx == nil then
            return
        end
        local tx, ty = at.x - px, at.y - py
        local sx, sy = nil, 0.0
        if dx * tx + dy * ty > 0 then
            sx, sy = Game.on_screen(at.x, at.y, (at.z or 0) + 2)
        end
        local wide = draw.width()
        if sx ~= nil and sx > 0.03 and sx < 0.97 then
            local x, y = sx * wide, math.clamp(sy * 1080, 130, 860)
            if who == nil or away_now > 45 then -- closer, somebody's picture is over their head
                if who == nil or not Icons.draw(draw, who, x - 24, y - 48, 48) then
                    draw.rect(x - PIN / 2 - 4, y - PIN - 4, PIN + 8, PIN + 8, Look.INK)
                    draw.rect(x - PIN / 2, y - PIN, PIN, PIN, Look.YELLOW)
                end
                draw.text(string.format("%d m", away_now), x, y + 8, { size = 22, face = "heavy", color = Look.CREAM, align = "center" })
            end
        else
            local left = dx * ty - dy * tx > 0
            local x = if left then 40 else wide - 96
            draw.rect(x, 500, 56, 64, Look.INK)
            draw.text(if left then "<" else ">", x + 28, 505, { size = 46, face = "heavy", color = Look.YELLOW, align = "center" })
        end
    end

    -- Under the task: which way each of them is, what it is doing, and how far from you. Those before your eyes get a pin too.
    local ROW, ROW_FROM = 40, 92
    local function draw_also()
        local draw, player = kit.draw, player_now()
        local px, py, pz = nil, 0.0, 0.0
        if player ~= nil then
            px, py, pz = Game.position(player)
        end
        local cx, _, _, dx, dy = Game.line_of_sight()
        if px == nil or cx == nil then
            return
        end
        local wide = draw.width()
        for i, one in also do
            local tx, ty = one.at.x - px, one.at.y - py
            local away, ahead, aside = Game.distance(px, py, pz, one.at.x, one.at.y, one.at.z or pz), dx * tx + dy * ty, dx * ty - dy * tx
            local arrow = if one.over then "" elseif ahead > math.abs(aside) then "^" elseif aside > 0 then "<" else ">"
            local words = string.format("%s: %s", one.name, one.state) .. (if one.over then "" else string.format("  (%d m from you)", away))
            local long = Host.text_width(words, 24) + 80
            local x, y = (wide - long) / 2, ROW_FROM + (i - 1) * ROW
            draw.rect(x, y, long, ROW - 4, Look.INK)
            draw.text(arrow, x + 24, y + 4, { size = 24, face = "heavy", color = Look.YELLOW, align = "center" })
            draw.text(words, x + 48, y + 4, { size = 24, face = "bold", color = if one.over then Look.YELLOW else Look.CREAM })
            if cfg.detour_pointer and not one.over and one.at ~= goal and ahead > 0 and away > NO_PIN_AT then
                local sx, sy = Game.on_screen(one.at.x, one.at.y, (one.at.z or 0) + 2)
                if sx ~= nil and sx > 0.03 and sx < 0.97 then
                    local at_y = math.clamp(sy * 1080, 230, 860)
                    draw.rect(sx * wide - PIN / 2 - 4, at_y - PIN - 4, PIN + 8, PIN + 8, Look.INK)
                    draw.rect(sx * wide - PIN / 2, at_y - PIN, PIN, PIN, Look.CREAM)
                    draw.text(string.format("%s, %d m", one.name, away), sx * wide, at_y + 8, { size = 20, face = "heavy", color = Look.CREAM, align = "center" })
                end
            end
        end
    end

    Stage.hud(function()
        local draw = kit.draw
        if dark > 0 then
            draw.rect(0, 0, draw.width(), 1080, { 0, 0, 0, dark })
        end
        if end_until > Game.now then
            local middle = draw.width() / 2
            local wide = math.max(Host.text_width(end_title, 46), Host.text_width(end_help, 26)) + 80
            Stage.reaches(266)
            draw.rect(middle - wide / 2, 150, wide, 116, Look.INK)
            draw.text(end_title, middle, 162, { size = 46, face = "heavy", color = Look.YELLOW, align = "center" })
            draw.text(end_help, middle, 222, { size = 26, face = "bold", color = Look.CREAM, align = "center" })
        end
        if kit.busy() or Host.phone_is_out() then
            return
        end
        if phase ~= "there" then
            return
        end
        Mission.draw(draw)
        if cfg.detour_name then
            Kit.signs(draw)
            if place ~= nil and place.ped ~= nil and Game.exists(place.ped) then
                local x, y, z = Game.position(place.ped)
                local you = Kit.you()
                if x ~= nil and you ~= nil then
                    Icons.over(draw, "Bob", x, y, z, Game.distance(x, y, z, you.x, you.y, you.z))
                end
            end
        end
        if task ~= "" and cfg.detour_task then
            Stage.reaches(if #also > 0 then 88 + #also * 40 else 84)
            draw_task()
            draw_also()
        end
        if cfg.detour_pointer and goal ~= nil then
            draw_pointer(if not cfg.detour_name then nil elseif goal == place then "Bob" else (goal :: any).who)
        end
        if inbox ~= nil and inbox_seen > 0 then
            draw_texts()
        end
        if speech ~= nil then
            local line = speech.lines[math.min(#speech.lines, math.floor(speech.age / speech.each) + 1)]
            if speech.who ~= "" then
                line = speech.who .. ": " .. line
            end
            local lines, wide = in_lines(line, 30, 1000), 0
            for _, one in lines do
                wide = math.max(wide, Host.text_width(one, 30))
            end
            local high = #lines * 38 + 24
            draw.rect(draw.width() / 2 - wide / 2 - 30, 940 - high, wide + 60, high, Look.INK)
            if cfg.detour_name then
                Icons.draw(draw, speech.who, draw.width() / 2 - wide / 2 - 122, 940 - high / 2 - 42, 84)
            end
            for i, one in lines do
                draw.text(one, draw.width() / 2, 940 - high + 10 + (i - 1) * 38, { size = 30, face = "bold", color = if speech.who == "" then Look.CREAM else Look.YELLOW, align = "center" })
            end
        end
    end)
end

Events.on("unload", function()
    remove_can()
    clear_task()
    remove_bob()
    spawner:cleanup("delete")
    marks:cleanup()
end)

return {
    phase = function(): string
        return phase
    end,
    refuses = refuses,
    in_story = in_story,
    cut_short = function(): boolean -- one that was never finished: its notes are still there
        return from_text(Host.load(OPEN)) ~= nil
    end,
    start = function(player: string, key: string?): string? -- without a can on the ground. Returns why not
        if phase ~= "off" and phase ~= "can" then
            return "You are on a detour already"
        end
        local why = refuses(player)
        if why == nil then
            set_off(player, Quests.called(key or "bad_can"))
        end
        return why
    end,
    goal = function(): (number?, number) -- where to go now, for the checks
        if goal == nil then
            return nil, 0
        end
        return goal.x, goal.y
    end,
    mission = function(): string -- which step it is at
        return Mission.step()
    end,
    playing = function(): (string, number) -- which quest and mission
        return current.key, Mission.number
    end,
    skip = function(player: string)
        Mission.skip(player)
    end,
    next_of = next_of,
}
end

parts["addons/choose"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: once a save has loaded, a page asks where you want to go: on with the story, or into one of the quests. It comes
-- once for each save that is loaded, only while nothing is going on, and closes by itself when something starts.
--
-- The page is pictures, assets/choose*.png. Only what changes is written on it, because each letter counts as a piece.

local Detour = require("@/core/joined_quests")("addons/detour")
local Voice = require("@/core/joined_extras")("quests/voice")
local Keys = require("@/core/joined_extras")("ui/keys")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Quests = require("@/core/joined_quests")("quests/all")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local UseKey = require("@/core/joined_2")("core/use_key")

local CALM = 2.0 -- seconds in which nothing may be in the way
local GIVES_UP = 60.0 -- seconds after which you are playing and it leaves you alone
local RIDES = 600.0 -- the most seconds in a vehicle that don't count for that
local IN_VEHICLE = "Get out of the vehicle first"
local LOOKS_EVERY = 0.25
local W, H, TOP = 1360, 560, 120 -- the picture, on a screen 1080 high
local CARD_X, CARD_Y, CARD_W, CARD_H, CARD_STEP = 110, 150, 264, 360, 292 -- as in the picture
local EDGE = 14 -- how far the frame around the chosen one stands out
local SHADE = { Look.INK[1], Look.INK[2], Look.INK[3], 0.86 } -- over the game
local BACK_W, BACK_H = 3840, 1080 -- the backdrops, our own: as wide as two screens, the middle shows on one
local SHEET_H = 1040 -- under the page, in the same picture, are the frame and the icons of quests/icons.luau
local FRAME: { number } = { 0, 566 / SHEET_H, 292 / W, 954 / SHEET_H }
-- VISE takes no picture that is more than 2048 wide or high, so large ones come in parts of 1920 pixels, each with a margin
-- of its neighbour's pixels. Our two have both halves in one file, the right one below.
local PART_W, PART_H, MARGIN, LAP = 1920, 1080, 4, 2
local HALF_H, SHEET = 1016, 2048
local GAME, DUSK, NIGHT, MINE = "The game itself", "The beach at dusk", "The beach at night", "My own picture"
local RIM, RIM_COLOR = 3, { 255, 255, 255, 0.4 } -- at night every card gets a thin edge, else the dark ones get lost
local FAINT = { 181, 171, 214 }

-- A picture of the player's own instead. "Use my own backdrop.cmd" puts it in VISE's scripts folder, where an update of the
-- mod leaves it alone: gto_backdrop_1, _2 and so on. Nobody tells us how large a picture is, so its name says what shape
-- it has.
type Backdrop = { parts: { string }, w: number, h: number }
local OWN: { Backdrop } = {
    { parts = { "_part1.png", "_part2.png", "_part3.png", "_part4.png" }, w = 3840, h = 2160 },
    { parts = { "_wide1.png", "_wide2.png" }, w = 3840, h = 1080 },
    { parts = { ".png" }, w = 1920, h = 1080 },
    { parts = { ".jpg" }, w = 1920, h = 1080 },
}
local LARGE, LOW = "Large", "Small and low" -- low ones leave the middle of it free, for faces
local SMALL = 0.7
local SMALL_TOP = 690 -- where the low ones start
local CUT = 125 -- of our picture, above this is only the title
local DARK_FROM, DARK_STEPS = 540, 36 -- with low ones it gets darker towards the bottom

type Way = { name: string, help: string, pick: (() -> ())?, quest: any? } -- without a pick it is not built yet

Settings.switch({ tab = "Detour", key = "choose_ask", label = "Ask where to go after loading", help = "A page comes up once a save has loaded: the story, one of our quests or the game modes. Off: you just play.", default = true })
Settings.choice({ tab = "Detour", key = "choose_scene", label = "What is behind that page", help = "\"Use my own backdrop\" in our download adds a picture of yours. Without one you see the game.", default = DUSK, options = { GAME, DUSK, NIGHT, MINE } })
Settings.number({ tab = "Detour", key = "choose_which", label = "Which of my pictures", help = "If you put more than one there. They are numbered in the order you added them.", unit = "", default = 1, min = 1, max = 4, step = 1, presets = { 1, 2, 3, 4 } })
Settings.choice({ tab = "Detour", key = "choose_fit", label = "How my picture fits", help = "Fill the screen cuts off what is too much. Whole picture shows all of it, with a dark copy at the sides.", default = "Fill the screen", options = { "Fill the screen", "Whole picture" } })
Settings.number({ tab = "Detour", key = "choose_part", label = "Which part of my picture shows", help = "When it has to be cut on a wide screen. 0 is its top, 100 its bottom.", unit = "%", default = 60, min = 0, max = 100, step = 5, presets = { 0, 20, 40, 60, 80, 100 } })
Settings.number({ tab = "Detour", key = "choose_dark", label = "How dark my picture gets", help = "So that you can read the words.", unit = "%", default = 25, min = 0, max = 90, step = 5, presets = { 0, 15, 25, 40, 60 } })
Settings.choice({ tab = "Detour", key = "choose_cards", label = "Cards over my picture", help = "Small and low leaves the middle of your picture free, for faces.", default = LARGE, options = { LARGE, LOW } })

local cfg = Settings.values
local kit = Host.screens

local save: number? = nil -- the load it was last asked for
local started = false
local waited, calm = 0.0, 0.0
local rode = 0.0
local asked = false -- for this load
local cut_short = false
local wanted = false -- from the settings
local showing = false
local next_look = 0.0
local last_why = ""
local logged_why = ""
local HOLDS = { "MOVE_LR", "MOVE_UD", "JUMP", "SPRINT", "ENTER" } -- while it is open you stay where you are

local function player_now(): string?
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    return if Game.exists(player) then player else nil
end

local WAYS: { Way } = {
    { name = "The story", help = "Carry on where you left off.", pick = function()
        Host.log("choose: the story")
        Events.fire("chose_story")
    end },
}
local QUESTS = { "bad_can", "loop", "other_side" } -- in the order of the pictures
local NAMES = { "The Bad Can", "The Loop", "The Other Side" }
for i, key in QUESTS do
    local quest = Quests.called(key)
    if quest.key ~= key then
        table.insert(WAYS, { name = NAMES[i], help = "Coming later." })
        continue
    end
    table.insert(WAYS, { name = quest.name, help = quest.about, quest = quest, pick = function()
        local player = player_now()
        local why = if player == nil then "Not yet" else Detour.start(player, key)
        Host.log("choose: " .. quest.name .. (if why ~= nil then ", but: " .. why else ""))
        if why ~= nil then
            Notices.say(why)
        end
    end })
end

table.insert(WAYS, { name = "Game modes", help = "Outbreak, Rounds, Holdout and nine more. Pick one in the menu that opens, and start it there.", pick = function()
    Host.log("choose: the game modes")
    Events.fire("open_settings", true)
end })

-- How far you are goes into the line below the pictures.
local function tell_progress()
    for _, way in WAYS do
        local quest = way.quest
        if quest ~= nil then
            local number, finished = Detour.next_of(quest)
            local wanted = tonumber(string.match(Settings.values.quest_from, "%d+") or "")
            if wanted ~= nil then
                number, finished = math.clamp(wanted, 1, #quest.missions), false
            end
            way.help = if finished then quest.about .. " Finished. It starts over." elseif number > 1 then string.format("Mission %d of %d: %s", number, #quest.missions, quest.missions[number].name) else quest.about
        end
    end
end

local function words(text: string, x: number, y: number, size: number, color: { number }, more: any?)
    local options = more or {}
    options.size, options.face, options.color = size, options.face or "bold", color
    kit.draw.text(text, x, y, options)
end

type Tile = { picture: any, uv: { number }?, x: number, y: number, w: number, h: number } -- where, in a picture of w by h

-- One part with a bit of its margin, so that it lies over its neighbours and no line shows between them.
local function tile(picture: any, column: number, row: number, top: number, high: number, sheet_h: number): Tile
    local sheet_w, tall = PART_W + 2 * MARGIN, PART_H / high
    return {
        picture = picture,
        uv = { (MARGIN - LAP) / sheet_w, (top + MARGIN - LAP) / sheet_h, (MARGIN + PART_W + LAP) / sheet_w, (top + MARGIN + high + LAP) / sheet_h },
        x = column * PART_W - LAP,
        y = row * PART_H - LAP * tall,
        w = PART_W + 2 * LAP,
        h = PART_H + 2 * LAP * tall,
    }
end

local function lay(tiles: { Tile }, x: number, y: number, scale: number)
    for _, t in tiles do
        kit.draw.image(t.picture, x + t.x * scale, y + t.y * scale, t.w * scale, t.h * scale, nil, t.uv)
    end
end

-- Fills the screen whatever its shape. What is too much hangs over the edges, "part" of it over the top one.
local function fill(tiles: { Tile }, w: number, h: number, part: number)
    local wide = kit.draw.width()
    local scale = math.max(wide / w, 1080 / h)
    lay(tiles, (wide - w * scale) / 2, (1080 - h * scale) * part, scale)
end

local function own_tiles(own: Backdrop): { Tile }?
    local tiles = {}
    for i, part in own.parts do
        local picture = kit.draw.picture("gto_backdrop_" .. cfg.choose_which .. part)
        if picture == nil then
            return nil
        elseif #own.parts == 1 then
            return { { picture = picture, x = 0, y = 0, w = own.w, h = own.h } }
        end
        table.insert(tiles, tile(picture, (i - 1) % 2, (i - 1) // 2, 0, PART_H, PART_H + 2 * MARGIN))
    end
    return tiles
end

local function own_backdrop(): boolean
    if cfg.choose_scene ~= MINE then
        return false
    end
    local draw = kit.draw
    for _, own in OWN do
        local tiles = own_tiles(own)
        if tiles ~= nil then
            fill(tiles, own.w, own.h, cfg.choose_part / 100)
            local wide = own.w * 1080 / own.h
            if cfg.choose_fit == "Whole picture" and math.abs(wide - draw.width()) > 1 then
                draw.rect(0, 0, draw.width(), 1080, { Look.INK[1], Look.INK[2], Look.INK[3], 0.7 })
                local scale = math.min(draw.width() / own.w, 1080 / own.h)
                lay(tiles, (draw.width() - own.w * scale) / 2, (1080 - own.h * scale) / 2, scale)
            end
            draw.rect(0, 0, draw.width(), 1080, { Look.INK[1], Look.INK[2], Look.INK[3], cfg.choose_dark / 100 })
            if cfg.choose_cards == LOW then
                local step = (1080 - DARK_FROM) / DARK_STEPS
                for i = 1, DARK_STEPS do
                    local t = i / DARK_STEPS
                    draw.rect(0, DARK_FROM + (i - 1) * step, draw.width(), step, { Look.INK[1], Look.INK[2], Look.INK[3], 0.7 * t * t * (3 - 2 * t) })
                end
            end
            return true
        end
    end
    return false
end

-- The picture has the title and four cards side by side. The fifth, the game modes, lies below them in the same file, and
-- what is above moves over for it.
local MODES_CARD: { number } = { 320 / W, 580 / SHEET_H, (320 + CARD_W) / W, (580 + CARD_H) / SHEET_H }
local MOVES = CARD_STEP / 2

local function draw_page(selected: number)
    local draw = kit.draw
    local middle = draw.width() / 2
    local own = own_backdrop()
    if not own then
        local scene = cfg.choose_scene
        local back = if scene == NIGHT then draw.picture("@/assets/choose_night.png") elseif scene == DUSK then draw.picture("@/assets/choose_back.png") else nil
        if back ~= nil then
            local half = SHEET / 2
            fill({ tile(back, 0, 0, 0, HALF_H, SHEET), tile(back, 1, 0, half, HALF_H, SHEET) }, BACK_W, BACK_H, 0.5)
        else
            draw.rect(0, 0, draw.width(), 1080, SHADE)
        end
    end
    local low = own and cfg.choose_cards == LOW
    local size = if low then SMALL else 1
    local left, top = middle - (W / 2 + MOVES) * size, if low then SMALL_TOP - CARD_Y * SMALL else TOP
    local picture = draw.picture("@/assets/choose.png")
    if picture ~= nil and low then
        draw.image(picture, left, top + CUT * size, W * size, (H - CUT) * size, nil, { 0, CUT / SHEET_H, 1, H / SHEET_H })
    elseif picture ~= nil then
        draw.image(picture, middle - W / 2, top, W, CUT, nil, { 0, 0, 1, CUT / SHEET_H })
        draw.image(picture, left, top + CUT, W, H - CUT, nil, { 0, CUT / SHEET_H, 1, H / SHEET_H })
    end
    if picture ~= nil then
        draw.image(picture, left + (CARD_X + 4 * CARD_STEP) * size, top + CARD_Y * size, CARD_W * size, CARD_H * size, nil, MODES_CARD)
    end
    for i, way in WAYS do
        local x, y = left + (CARD_X + (i - 1) * CARD_STEP) * size, top + CARD_Y * size
        local w, h, edge = CARD_W * size, CARD_H * size, EDGE * size
        if i == selected then
            if picture ~= nil then
                draw.image(picture, x - edge, y - edge, w + 2 * edge, h + 2 * edge, nil, FRAME)
            else
                draw.rect(x, y + h + 6, w, 8, Look.CREAM)
            end
        elseif picture ~= nil and cfg.choose_scene == NIGHT then
            draw.image(picture, x - RIM, y - RIM, w + 2 * RIM, h + 2 * RIM, RIM_COLOR, FRAME)
        end
        if picture == nil then
            words(way.name, x + w / 2, y + h - 56 * size, 28 * size, if way.pick ~= nil then Look.CREAM else FAINT, { align = "center", face = "heavy" })
        end
    end
    -- Nobody knows how light the picture is there, so the line has a dark copy under it, and the buttons a box.
    local help = WAYS[selected].help
    local help_y, keys_y = if low then 952 else 905, if low then 1030 else 988 -- the middle of the buttons
    for _, by in { 2, 0 } do
        words(help, middle + by, help_y + by, 28, if by > 0 then Look.INK else Look.CREAM, { align = "center" })
    end
    UseKey.settle(kit.input)
    Keys.boxed(draw, kit.input, { { "accept", "Pick" }, { "back", "Close" } }, middle, keys_y, 22)
end

local function open(): boolean
    tell_progress()
    return Shop.open({
        title = "Where to?",
        fresh = true, -- on the story, so a key you happen to press changes nothing
        items = WAYS,
        price = function()
            return ""
        end,
        draw = draw_page,
        buy = function(way: Way): string
            if way.pick ~= nil then -- else it stays open, and its line says that it comes later
                Shop.close()
                showing = false
                way.pick()
            end
            return ""
        end,
    })
end

-- Why it can't come up now, or nil. Everything that is in the way of a detour is in the way of this page too.
local IN_SCENE = "a scene is playing"

local function in_the_way(player: string): string?
    if Detour.phase() ~= "off" then
        return "a detour is on"
    elseif Detour.in_story() == nil then
        return "this VISE does not say whether a mission is running"
    elseif not showing and (kit.busy() or Host.phone_is_out()) then
        return "another screen is open"
    elseif not showing and not wanted and Game.call("ANIMSCENE::_IS_CUTSCENE_PLAYING", "->b") == true then
        -- Not PLAYER::IS_PLAYER_CONTROL_ON: under that name this game says whether an "interaction" is there, so always false.
        return IN_SCENE
    end
    return Detour.refuses(player)
end

local function on_a_quest(): boolean
    if Detour.phase() == "off" then
        return false
    end
    Notices.say("You are on a quest. \"Take me back now\" is in Extras, Detour")
    return true
end

local function ask_again()
    if on_a_quest() then
        return
    end
    wanted, waited, calm = true, 0.0, 0.0
end

Settings.action({ tab = "Detour", key = "choose_now", label = "Open that page now", help = "Where to go: the story, one of our quests or the game modes.", closes = true, run = ask_again })
Settings.action({ tab = "Play", key = "choose_page", label = "Where to?", help = "The page you see after loading: the story, The Bad Can, The Loop, The Other Side or the game modes.", closes = true, run = ask_again })
Events.on("where_to", ask_again) -- from the app on the phone
Events.on("start_quest", function(key: string) -- from its card there
    local number = table.find(QUESTS, key)
    local way = if number ~= nil then WAYS[number + 1] else nil -- the story is the first way
    if way == nil or on_a_quest() then
        return
    elseif way.pick == nil then
        Notices.say(way.help)
        return
    end
    way.pick()
end)

-- So that nobody has to look for the page once it is closed.
local function tell_the_way_back()
    Notices.say(UseKey.fill("Changed your mind? Phone, GTO, \"Where to?\". Or {settings}, Play, \"Where to?\""))
end
Events.on("started", function() -- you know where you want to go, so it doesn't come when that is over
    asked = true
end)
Events.on("chose_story", function()
    tell_the_way_back()
end)

local function give_up(why: string)
    Host.log("choose: the page did not come up: " .. why)
    if wanted then
        Notices.say(why)
    end
    asked, wanted = true, false
end

Events.on("tick", function(dt: number)
    if kit == nil then
        return
    end
    if showing and not Shop.is_open() then -- closed without a pick
        showing = false
        tell_the_way_back()
    end
    if asked and not wanted and not showing and Game.now < next_look then
        return
    end
    if Game.now >= next_look then
        next_look = Game.now + LOOKS_EVERY
        local number = Host.save_number()
        if not started or number ~= save then
            started, save, asked, waited, calm, rode = true, number, false, 0.0, 0.0, 0.0
            logged_why = "?"
            cut_short = Detour.cut_short()
        end
    end
    if not wanted and not showing and (asked or not cfg.choose_ask) then
        return
    end
    if Game.together() and not showing and not wanted then -- never while you play with friends, it asks later
        calm = 0
        return
    end
    local player = player_now()
    if player == nil or Game.screen_hidden() or (Voice.trying() and not showing and not wanted) then -- it would cover what is being said
        calm = 0
        return
    end
    local why = in_the_way(player)
    if showing then
        if why ~= nil then
            Host.log("choose: the page closes: " .. why)
            showing = false
            Shop.close()
            return
        end
        for _, action in HOLDS do
            Game.call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, Host.hash("INPUT_" .. action), true)
        end
        return
    end
    if why == IN_VEHICLE and not wanted and rode < RIDES then
        rode += dt
    elseif not (wanted and Host.phone_is_out()) and why ~= IN_SCENE then -- opened from the phone: it waits until that is put away
        waited += dt
    end
    if (why or "") ~= logged_why then
        logged_why = why or ""
        Host.log(string.format("choose: after %.0f s: %s", waited, if why ~= nil then "waits, " .. why else "nothing is in the way"))
    end
    if cut_short and not wanted then
        give_up("the last detour was cut short") -- its own message says what to do
        return
    end
    if why ~= nil then
        calm, last_why = 0, why
    else
        calm += dt
    end
    if calm >= (if wanted then 0.3 else CALM) then
        asked, wanted = true, false
        showing = open()
        Host.log("choose: the page " .. (if showing then "is open" else "could not open"))
    elseif waited >= (if wanted then 3 else GIVES_UP) then
        if last_why == IN_VEHICLE and not wanted then -- a long drive
            Notices.say("Our quests are on your phone: GTO, \"Where to?\"")
        end
        give_up(last_why)
    end
end)

Events.on("unload", function()
    if showing then
        Shop.close()
    end
end)

return {
    showing = function(): boolean
        return showing
    end,
    -- Whether it is still to come by itself for this load.
    coming = function(): boolean
        return kit ~= nil and cfg.choose_ask and not asked and not cut_short
    end,
}
end

parts["core/stand_in"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The other players in your world. Each has a body that goes where they go in theirs, a little behind, a name on the map, and
-- zombies that hunt it. Everybody keeps their own health: a bite here is only told to the one it was for, and their game says
-- when they are down. Whoever stands next to them long enough tells them to get up.
--
-- What a player says of themselves, on channel 0, 20 times a second:
--   <ms> <x> <y> <z> <heading> <vx> <vy> <vz> <flags> <health>
-- Centimetres, thousandths of a radian, flags 1: down, 2: in a vehicle. Whole numbers, so that the plugin can read them too.
-- In a vehicle it is all about that one, and <pitch> <roll> follow. In water one more, a 1. On channel 1, what they drive: "<model> <dirt> <its parts>", or
-- "none" for nothing. Their car here is moved along with theirs. It is only a picture of it: what it hits, or what
-- hits it, stays in this game.
-- And events: "bite <harm>", "up".

local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Infection = require("@/core/joined_rare")("core/infection")
local Kinds = require("@/core/joined_base")("core/kinds")
local Looks = require("@/core/joined")("core/car_looks")
local Look = require("@/core/joined_screens")("ui/look")
local Moves = require("@/core/joined_extras")("core/moves")
local Notices = require("@/core/joined_base")("ui/notices")
local Rules = require("@/core/joined_base")("core/rules")
local Spots = require("@/core/joined_2")("core/spots")
local Stage = require("@/core/joined_base")("ui/stage")
local Travel = require("@/core/joined_2")("core/travel")
local Vehicles = require("@/core/joined_rare")("core/vehicles")
local Zombies = require("@/core/zombies")

local WHERE, DRIVES = 0, 1 -- the channels
local SAYS_EVERY = 0.05
local DOWN, RIDES = 1, 2 -- flags
local HARM = 20 -- of 100, a bite
local BITE_RESTS = 1.0 -- seconds in which a second one doesn't count
local KEEPS = 40 -- of what they said: 2 s
local WAITS_MOST = 0.25 -- seconds behind, when the connection is uneven
local WAITS_UP, WAITS_DOWN = 0.03, 0.004 -- how much that changes in a second, so that nobody sees it
local STALE = 3.0 -- seconds without a word, and they stand still where they were
local AHEAD_MOST = 0.25 -- seconds that a gap is filled with the way they were going
local LAGS_AT, LAGS_FOR = 3.0, 0.8 -- metres off for so many seconds: the same
-- How a body is brought back to where it should be follows LuzLink's reconcile.h (MIT, its notice is in core/car_looks): close by
-- it is only pushed, further off what is over DRAWS_AT melts away, and only from afar it is put in its place. The faster they
-- are, the later that is.
local JUMPS_AT, JUMPS_LATER, FASTEST = 6.0, 0.75, 8.0 -- metres off, more of them for each metre a second, up to that speed
local DRAWS_AT, DRAWS = 0.8, 5.0 -- metres, and how fast it melts
local AIMING_AT, AIMING = 0.5, 8.0 -- the same while they aim or fight: then their legs don't carry them, and a push does little
local TURNS = 4.0 -- radians a second, on the spot
local SHOWS_AT, HIDES_AT = 140.0, 170.0 -- metres
local PULL = 4.0 -- how fast it closes a gap: metres a second for each metre
local PULL_LEAST, PULL_MOST = 3.0, 8.0 -- metres a second: the least of these and one more for each metre off, the most
local CLOSE = 0.25 -- metres that don't matter
local TASK_EVERY = 0.5
local TRY_EVERY = 4.0
local MARK_EVERY = 0.2
local FALLS_EVERY, FALL_MS = 1.5, 2500
local HELPS_AT = 2.5 -- metres
local ASKS_AGAIN = 2.0 -- seconds after helping somebody up
local HURRIES, HURRIES_MOST, WAITS = 0.2, 1.45, 0.9 -- how much faster its legs go for each metre behind, and when it is ahead
local OVERHEAD, OVER_LYING = 0.95, 0.5 -- metres above the middle of the body
local TELLS_EVERY = 6.0 -- seconds between two words about bites
local WALKS, RUNS = 2.2, 4.6 -- metres a second up to which it walks, and jogs

type Ride = { model: string, words: string, dress: number, next_dress: number, said: number?, car: any, asked_at: number, tries: number, vehicle: string?, ready: boolean, next_seat: number, since: number, given: boolean?, keeps: boolean?, flies: string?, next_blades: number?, wrecked: boolean?, wheel: any }
type Place = { e: number?, pitch: number?, roll: number?, at: number, x: number, y: number, z: number, h: number, vx: number, vy: number, vz: number }
type Body = {
    slot: number,
    name: string,
    places: { Place },
    early: number?, -- our clock minus theirs, for the quickest of their words
    late: number, -- seconds until the next one came, and how uneven that is
    uneven: number,
    behind: number, -- seconds that we show them late, never less than the setting
    heard_at: number,
    flags: number,
    inside: boolean?, held: string?, -- in an RV, and the body that is held for it
    swims: boolean?,
    turned: boolean?, floored: boolean?, -- core/turned
    health: number,
    ped: string?,
    coming: boolean,
    next_try: number,
    mark: number?,
    next_mark: number,
    next_task: number,
    next_fall: number,
    pace: number,
    hunted: boolean,
    bitten_at: number,
    helped: number, -- seconds so far
    asked_at: number,
    told_at: number,
    bites: number,
    drives: string, -- what they said of it
    ride: Ride?,
    seated: boolean,
    lags_since: number, since: number,
    why: string, -- there is no body to see. "": there is one
}

local StandIn = {}

StandIn.how = "Nudge" -- "Nudge": walks, and is pushed a little. "Walk": only walks. "Slide": put in its place every frame
StandIn.behind = 0.12 -- seconds
StandIn.hunted = true
StandIn.calm = false -- the mode has them on the zombies' side
StandIn.shared = {} :: { [number]: boolean } -- their game shows our zombies, and a bite is up to that
StandIn.help_for = 3.0
StandIn.cars = true -- show what they drive
StandIn.air = true -- what they fly too
StandIn.bars = true -- names and how they are, over their heads
StandIn.list = {} :: { [number]: Body }
StandIn.steer, StandIn.ahead = nil :: any, nil :: any -- turns the wheels of a copy; where they are by now: core/shared_city
StandIn.now = true
StandIn.hand_over = nil :: ((string, number, number, number, number) -> (string?, boolean?))? -- the shared city's copy of a vehicle that a friend has just got into
StandIn.echo = false -- the pretend friend drives what you drive, to see how that looks
StandIn.my_car = nil :: string? -- the one you drive, or drove last: friends have a copy of it

-- For whoever wants to know how well it goes: metres off, and how often it had to be put in its place.
StandIn.off_by, StandIn.worst, StandIn.jumps = 0.0, 0.0, 0

local kit = Host.screens
local WIDE, HIGH = 90, 9 -- on a screen of 1080
local spawner = Host.new_spawner()
local marks = Host.new_map_marks(true)
local game = 0
local next_say, next_log = 0.0, 0.0
local sum, many = 0.0, 0
local yours = nil :: { [string]: number }? -- "down" and health that somebody else decides, such as a mode

local function turn(from: number, to: number, t: number): number
    return from + math.atan2(math.sin(to - from), math.cos(to - from)) * t
end

-- You, for the others ------------------------------------------------------------------------------

-- A mode with its own way of going down says so here: 0 is down. nil: the game's own health counts.
function StandIn.set_health(percent: number?)
    yours = if percent ~= nil then { health = percent } else nil
end

local function whole(value: number): number
    return math.floor(value + 0.5)
end

-- Riding along. A friend's vehicle here is only a copy of theirs, so at its wheel there would be two of them in one place.
-- So you only ever get one of its other seats, and the others hear whose vehicle it is, and which seat.
local RIDE_KEY, RIDE_CONTROL = "F", "INPUT_ENTER"
local RIDE_FROM, RIDE_WAITS, RIDE_REST = 4.5, 4.0, 1.5 -- metres; seconds to walk to the door; seconds after getting out
local OVERLAPS = 3.0 -- metres
local my_car: string? = nil -- the one you drive, or drove last
local boards: { body: Body, seat: number, till: number }? = nil
local held, sat_at, told_ride = false, -math.huge, false
local let_ride_go: (Body) -> ()

local function vehicle_of(ped: string): string?
    local vehicle = if Game.in_vehicle(ped) then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false) else nil
    return if Game.exists(vehicle) then vehicle else nil
end

local function owner_of(vehicle: string?): Body?
    if vehicle ~= nil then
        for _, body in StandIn.list do
            if body.ride ~= nil and body.ride.vehicle == vehicle then
                return body
            end
        end
    end
    return nil
end

local Seats = require("@/core/joined_missions")("core/seats")
local seat_in, free_seat = Seats.of, Seats.free

local function sit(player: string, vehicle: string, seat: number, body: Body)
    Host.step(string.format("step: you sit in seat %d of slot %d's vehicle", seat, body.slot))
    Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", player, vehicle, seat)
end

-- Each frame: you want to get into a friend's vehicle, or are in it already.
local function ride_along(player: string)
    local vehicle = vehicle_of(player)
    local pressed = Host.key_held(RIDE_KEY) or Game.call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, Host.hash(RIDE_CONTROL)) == true
    local again = pressed and not held
    held = pressed
    if vehicle ~= nil then
        boards = nil
        local body = owner_of(vehicle)
        if body ~= nil then
            sat_at = Game.now
            if seat_in(vehicle, player) == -1 and body.flags < RIDES then
                let_ride_go(body) -- they have left it, so it is yours to drive
            elseif seat_in(vehicle, player) == -1 then
                local seat = free_seat(vehicle)
                if seat ~= nil then
                    sit(player, vehicle, seat, body)
                else
                    Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", player, false, false)
                    Notices.warn(body.name .. "'s vehicle has no seat for you")
                end
            end
        end
        return
    elseif Game.dead(player) or Travel.busy() then
        boards = nil
        return
    end
    local b = boards
    if b ~= nil then
        local car = if b.body.ride ~= nil then b.body.ride.vehicle else nil
        if car == nil or not Game.exists(car) then
            boards = nil
        elseif Game.now >= b.till then
            boards = nil
            local seat = free_seat(car, b.seat)
            local x, y, z = Game.position(player)
            local cx, cy, cz = Game.position(car)
            if seat ~= nil and x ~= nil and cx ~= nil and Game.distance(x, y, z, cx, cy, cz) < RIDE_FROM * 2 then
                sit(player, car, seat, b.body)
            end
        end
        return
    elseif not again or Game.now - sat_at < RIDE_REST then
        return
    end
    local x, y, z = Game.position(player)
    local best, most = nil, RIDE_FROM
    for _, body in StandIn.list do
        local car = if body.ride ~= nil then body.ride.vehicle else nil
        if car ~= nil and x ~= nil and Game.exists(car) and not Game.dead(car) then
            local cx, cy, cz = Game.position(car)
            local far = if cx ~= nil then Game.distance(x, y, z, cx, cy, cz) else math.huge
            if far < most then
                best, most = body, far
            end
        end
    end
    if best ~= nil then
        for _, car in Vehicles.around(player) do -- another one is closer: then you mean that one
            local cx, cy, cz = Game.position(car)
            if car ~= best.ride.vehicle and cx ~= nil and Game.distance(x, y, z, cx, cy, cz) < most then
                return
            end
        end
        if best.flags < RIDES then
            return -- nobody drives it, so the game lets you in at the wheel
        end
        local car = best.ride.vehicle
        local seat = free_seat(car)
        if seat == nil then
            Notices.warn(best.name .. "'s vehicle has no seat for you")
            return
        end
        Host.step(string.format("step: you get into seat %d of slot %d's vehicle", seat, best.slot))
        boards = { body = best, seat = seat, till = Game.now + RIDE_WAITS }
        Game.call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", player, car, 5000, seat, 2.0, 0)
    end
end

local function say_where(player: string)
    local flags = 0
    local tilt = ""
    local vehicle = vehicle_of(player)
    local whose = owner_of(vehicle)
    if whose ~= nil then
        flags += RIDES
        Looks.say(nil, DRIVES)
        Coop.share(DRIVES, string.format("with %d %d", whose.slot, seat_in(vehicle :: string, player) or 0))
        if not told_ride then
            Host.log(string.format("coop: you ride along with slot %d", whose.slot))
        end
        told_ride = true
    else
        if vehicle ~= nil then
            flags += RIDES
            my_car = vehicle
            Looks.say(vehicle, DRIVES)
        else
            Looks.say(nil, DRIVES)
            if told_ride then
                Coop.share(DRIVES, "none")
            end
        end
        told_ride = false
    end
    if StandIn.echo and vehicle ~= nil and whose == nil then
        for _, body in StandIn.list do
            body.drives = Coop.said[DRIVES] or body.drives
        end
    end
    local thing = vehicle or player
    local x, y, z = Game.position(thing)
    if x == nil then
        return
    end
    local vx, vy, vz = Game.call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", thing, -1)
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", thing) or 0.0
    if vehicle ~= nil then
        local pitch, roll, yaw = Game.call("ENTITY::GET_ENTITY_ROTATION", "h,i32->v3", vehicle, 2)
        if type(pitch) == "number" and math.abs(turn(0, (yaw or 9) - heading, 1)) < 0.2 then -- else it is something else than we think
            tilt = string.format(" %d %d", whole(pitch * 1000), whole((roll or 0) * 1000))
        end
    end
    if Game.call(if vehicle ~= nil then "ENTITY::IS_ENTITY_IN_WATER" else "PED::IS_PED_SWIMMING", "h->b", thing) == true then
        tilt ..= " 1"
    end
    local health = 100
    if yours ~= nil then
        health = yours.health
    elseif Game.dead(player) then
        health = 0
    else
        local now, most = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player), Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
        if type(now) == "number" and type(most) == "number" and most > 0 then
            health = 100 * now / most
        end
        if Infection.on() then
            health = math.min(health, 100 - Infection.level()) -- whichever is closer to its end
        end
        health = math.clamp(health, 1, 100)
    end
    if health <= 0 then
        flags += DOWN
    end
    Coop.share(WHERE, string.format("%d %d %d %d %d %d %d %d %d %d%s", whole(Game.now * 1000), whole(x * 100), whole(y * 100), whole(z * 100),
        whole(heading * 1000), whole((vx or 0) * 100), whole((vy or 0) * 100), whole((vz or 0) * 100), flags, whole(health), tilt))
end

-- Them ----------------------------------------------------------------------------------------------

local moved: { x: number, y: number, z: number, since: number }? = nil -- where the host was, when a mode has just put them elsewhere
local function hear_where(slot: number, text: string)
    local body = StandIn.list[slot]
    local v = {}
    for word in string.gmatch(text, "%-?%d+") do
        table.insert(v, tonumber(word) :: number)
    end
    if body == nil or #v < 10 or #v > 13 then
        return
    end
    local at = v[1] / 1000
    local last = body.places[#body.places]
    if last ~= nil and at <= last.at then
        if last.at - at < 5 then
            return -- an old one
        end
        table.clear(body.places) -- their clock began anew
        body.early = nil
    end
    -- The quickest word so far tells how far apart the clocks are. It slowly forgets, so that they can drift.
    local early = Game.now - at
    local least = early -- of the last second. When their game stood still, their clock fell back, and it catches up
    for i = math.max(1, #body.places - 20), #body.places do
        least = math.min(least, (body.places[i] :: any).e)
    end
    local gap = least - (body.early or least)
    body.early = if body.early == nil then early else math.min(early, body.early + (if gap > 0.3 then gap elseif gap > 0.03 then 0.01 else 0.0005))
    -- So late they would have to be shown for the last one to do until now, whether this one was slow or some got lost.
    local late = if last ~= nil then math.clamp(Game.now - (body.early :: number) - last.at, 0, 0.5) else body.late
    body.late += (late - body.late) * 0.05
    body.uneven += (math.abs(late - body.late) - body.uneven) * 0.05
    body.heard_at = Game.now
    if slot == 0 and last ~= nil and at > last.at and body.flags % 2 ~= DOWN and v[9] % 2 ~= DOWN and Game.distance(last.x, last.y, last.z, v[2] / 100, v[3] / 100, v[4] / 100) > 60 + 130 * (at - last.at) then
        moved = { x = last.x, y = last.y, z = last.z, since = Game.now } -- nobody drives or flies that fast
    end
    body.flags, body.health, body.swims = v[9], v[10], #v % 2 == 1
    table.insert(body.places, { e = early, at = at, x = v[2] / 100, y = v[3] / 100, z = v[4] / 100, h = v[5] / 1000, vx = v[6] / 100, vy = v[7] / 100, vz = v[8] / 100, pitch = (v[11] or 0) / 1000, roll = (v[12] or 0) / 1000 })
    if #body.places > KEEPS then
        table.remove(body.places, 1)
    end
end

-- As late as the setting says, or later while words come unevenly: then there is nearly always one from before and one from after
-- the moment shown. After LuzLink's Playout, interp.h.
local function wait_for(body: Body, step: number)
    local wants = math.clamp(body.late + 2 * body.uneven, StandIn.behind, math.max(StandIn.behind, WAITS_MOST))
    if body.behind < StandIn.behind then
        body.behind = StandIn.behind
    elseif wants > body.behind then
        body.behind = math.min(wants, body.behind + WAITS_UP * step)
    else
        body.behind = math.max(wants, body.behind - (if StandIn.behind < WAITS_MOST then WAITS_DOWN else 1) * step)
    end
end

-- What they are in flies: "heli" or "plane". It is seen from further off, and nothing but us holds it up.
local kinds_of: { [string]: string } = {}
function StandIn.flies(body: Body): string?
    if body.flags < RIDES then
        return nil
    end
    local model = string.match(body.drives, "^0[xX]%x+")
    if model == nil then
        return nil
    end
    local kind = kinds_of[model]
    if kind == nil then
        kind = if Game.call("VEHICLE::IS_THIS_MODEL_A_HELI", "u64->b", model) == true then "heli" elseif Game.call("VEHICLE::IS_THIS_MODEL_A_PLANE", "u64->b", model) == true then "plane" else ""
        kinds_of[model] = kind
    end
    return if kind ~= "" then kind else nil
end

-- Where they were a moment ago: between two of the places they told, or a little on from the last.
local function place_now(body: Body): Place?
    local list = body.places
    if #list == 0 or body.early == nil then
        return nil
    elseif StandIn.now and StandIn.ahead ~= nil then
        return StandIn.ahead(body)
    end
    local at = Game.now - body.early - body.behind
    for i = #list, 2, -1 do
        local a, b = list[i - 1], list[i]
        if at >= b.at then
            break
        elseif at >= a.at then
            local t = (at - a.at) / (b.at - a.at)
            local function mix(p: number, q: number): number
                return p + (q - p) * t
            end
            if Game.distance(a.x, a.y, a.z, b.x, b.y, b.z) > JUMPS_AT * 2 then
                return b -- a leap, not a way
            end
            return { at = at, x = mix(a.x, b.x), y = mix(a.y, b.y), z = mix(a.z, b.z), h = turn(a.h, b.h, t), vx = mix(a.vx, b.vx), vy = mix(a.vy, b.vy), vz = mix(a.vz, b.vz), pitch = turn(a.pitch or 0, b.pitch or 0, t), roll = turn(a.roll or 0, b.roll or 0, t) }
        end
    end
    local last = list[#list]
    if at < last.at then
        return list[1]
    end
    local on = math.min(at - last.at, AHEAD_MOST)
    local gone = Game.now - body.heard_at > AHEAD_MOST * 2 -- nothing more came: they stand
    return { at = at, x = last.x + last.vx * on, y = last.y + last.vy * on, z = last.z + (if StandIn.flies(body) and not gone then last.vz * on else 0), h = last.h, vx = if gone then 0 else last.vx, vy = if gone then 0 else last.vy, vz = 0, pitch = last.pitch, roll = last.roll }
end

local function set_hunted(body: Body, on: boolean)
    local ped = body.ped
    if ped == nil then
        return
    end
    if not on then
        if body.hunted then
            Zombies.remove_target(ped)
        end
        body.hunted = false
        return
    end
    body.hunted = true
    Zombies.add_target(ped, function(z)
        z.target = nil
        if StandIn.shared[body.slot] or Rules.values.harmless or Game.now - body.bitten_at < BITE_RESTS or body.flags % 2 == DOWN then
            return
        end
        body.bitten_at = Game.now
        body.bites += 1
        Coop.tell(body.slot, "bite " .. HARM)
        Host.log(string.format("coop: slot %d is bitten, number %d, had %d%%", body.slot, body.bites, body.health))
        if Game.now - body.told_at > TELLS_EVERY and body.health > HARM then
            body.told_at = Game.now
            Notices.say(string.format("%s was bitten, the meter is at %d%%", body.name, math.min(100, 100 - body.health + HARM)))
        end
    end, StandIn.shared[body.slot])
end

local function take_away(body: Body)
    set_hunted(body, false)
    body.seated = false
    if body.ped ~= nil then
        Game.delete_ped(body.ped)
        body.ped = nil
    end
end
function StandIn.remake(slot: number) -- a new body, as the game dresses it
    local body = StandIn.list[slot]
    if body ~= nil then
        take_away(body)
    end
end

-- The other one of the two. With both in use it doesn't matter, everybody has a name on the map.
StandIn.plays = {} :: { [number]: string } -- by slot: the model of whom they play, once they have told
local function looks(player: string, slot: number): { string }
    local lucia, jason = "player_story000_00", "player_story000_01"
    for _, name in { lucia, jason } do
        if StandIn.plays[slot] ~= nil and string.lower(StandIn.plays[slot]) == string.lower(Host.model_hash(name)) then
            return { name, if name == lucia then jason else lucia }
        end
    end
    local yours_is = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", player)
    return if yours_is == Host.model_hash(lucia) then { jason, lucia } else { lucia, jason }
end

local TELLS_WHO = 0.5 -- seconds
local function bring(body: Body, player: string, place: Place)
    if StandIn.plays[body.slot] == nil and Game.now - body.since < TELLS_WHO then
        return -- they are about to say whom they play, and a body made before that is thrown away again
    end
    body.next_try = Game.now + TRY_EVERY
    local model = Kinds.character("Co-op friend", looks(player, body.slot))
    if model == nil then
        Host.problem("coop: there is no model for a friend's body")
        return
    end
    body.coming = true
    local this_game = game
    Host.step("step: make slot " .. body.slot .. "'s body")
    spawner:spawn_async({ model = model, x = place.x, y = place.y, z = place.z, behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
        if ped ~= nil then
            spawner:untrack(ped)
        end
        if this_game ~= game or StandIn.list[body.slot] ~= body then
            if ped ~= nil then
                Game.delete_ped(ped)
            end
            return
        end
        body.coming = false
        if ped == nil then
            Host.problem("coop: a friend's body did not come: " .. tostring(problem))
            return
        end
        body.ped, body.next_task, body.next_fall, body.pace, body.lags_since = ped, 0.0, 0.0, -1, Game.now
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true) -- their own game says how they are
        Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
        Game.call("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", ped, 0, false)
        Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, 634, true) -- no chatting
        Host.log(string.format("coop: slot %d has a body, %s", body.slot, model))
    end)
end

local function put(ped: string, place: Place)
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, place.x, place.y, place.z, false, false, false, 0.0)
    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, math.atan2(math.sin(place.h), math.cos(place.h)))
end

-- They walk about inside an RV, as base/indoors tells it. Ours is solid, so their body isn't meanwhile, and it is held in its place.
local function inside(body: Body, ped: string, place: Place): boolean
    local on = body.inside == true and body.flags < RIDES
    if on ~= (body.held == ped) then
        body.held, body.pace, body.next_task = if on then ped else nil, -1, 0.0
        Game.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ped, not on, not on, false)
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, on)
        put(ped, place)
    elseif on then
        put(ped, place)
    end
    if on and Game.now >= body.next_task then
        body.next_task, body.lags_since = Game.now + TASK_EVERY, Game.now
        if place.vx * place.vx + place.vy * place.vy > 0.1 then
            Game.call("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", ped, place.x + place.vx * 1.5, place.y + place.vy * 1.5, place.z, 1, Game.NOBODY, false, 0, 0.0)
        else
            Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
        end
    end
    return on
end
Coop.on("event", function(slot: number, text: string)
    local on = string.match(text, "^rvin ([01])$")
    if on ~= nil and StandIn.list[slot] ~= nil then
        StandIn.list[slot].inside = on == "1"
    end
end)

local function move(body: Body, ped: string, place: Place, step: number)
    local x, y, z = Game.position(ped)
    if x == nil then
        return
    end
    local dx, dy = place.x - x, place.y - y
    local off = math.sqrt(dx * dx + dy * dy)
    sum += off
    many += 1
    StandIn.worst = math.max(StandIn.worst, off)
    if StandIn.how == "Slide" then
        put(ped, place)
        return
    end
    if off < LAGS_AT then
        body.lags_since = Game.now
    end
    -- Also when something holds it up, such as a fire that it won't walk through.
    local speed = math.sqrt(place.vx * place.vx + place.vy * place.vy)
    if off > JUMPS_AT + JUMPS_LATER * math.min(speed, FASTEST) or math.abs(place.z - z) > JUMPS_AT / 2 or Game.now - body.lags_since > LAGS_FOR then
        StandIn.jumps += 1
        body.lags_since = Game.now
        put(ped, place)
        body.next_task = 0
        return
    end
    local draws_at, draws = DRAWS_AT, DRAWS
    if body.pace == -2 then
        draws_at, draws = AIMING_AT, AIMING
    end
    if StandIn.how == "Nudge" and off > draws_at then
        local part = (1 - math.exp(-draws * math.clamp(step, 0, 0.1))) * (off - draws_at) / off
        Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, x + dx * part, y + dy * part, z + math.max(0, place.z - z) * part, true, true, false, 0.0)
        dx, dy, off = dx * (1 - part), dy * (1 - part), off * (1 - part)
    end
    local how, up = Moves.gait(body.slot)
    local pace = if speed < 0.3 then (if off > CLOSE * 2 then 1 else 0) elseif speed <= WALKS then 1 elseif speed <= RUNS then 2 else 3
    if how ~= nil and pace > 0 and math.abs(how - pace) < 2 then
        pace = how
    end
    local busy = Moves.show(body.slot, ped, place)
    if busy then
        body.pace, body.next_task = -2, 0.0
    elseif pace == 0 then
        if body.pace ~= 0 then
            Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
        end
        local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or place.h
        local left = turn(0, place.h - heading, 1)
        if math.abs(left) > 0.05 then -- they turn on the spot
            local now = heading + math.clamp(left, -TURNS * math.min(step, 0.1), TURNS * math.min(step, 0.1))
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, math.atan2(math.sin(now), math.cos(now)))
        end
        body.pace = 0
        return
    end
    if not busy and (pace ~= body.pace or Game.now >= body.next_task) then
        body.pace, body.next_task = pace, Game.now + TASK_EVERY
        -- Always somewhat further than they are, or it would slow down at every step.
        local gx, gy = place.x + place.vx * 1.5, place.y + place.vy * 1.5
        Game.call("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", ped, gx, gy, place.z, pace, Game.NOBODY, false, 0, 0.0)
    end
    if speed > 0.3 then -- the game forgets this every frame
        local behind = (dx * place.vx + dy * place.vy) / speed
        local rate = if behind > CLOSE then math.min(1 + behind * HURRIES, HURRIES_MOST) elseif behind < -CLOSE then WAITS else 1
        Game.call("PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", ped, rate)
    end
    -- In water up and down counts as well.
    local swims = math.abs(place.z - z) > CLOSE and (up or Game.call("PED::IS_PED_SWIMMING", "h->b", ped) == true)
    if StandIn.how == "Nudge" and (off > CLOSE or swims) then
        off = math.max(off, 0.01)
        local pull = math.min(off * PULL, PULL_LEAST + off, PULL_MOST) / off
        local _, _, vz = Game.call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", ped, -1)
        Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", ped, place.vx + dx * pull, place.vy + dy * pull, if swims then place.vz + math.clamp((place.z - z) * PULL, -PULL_LEAST, PULL_LEAST) elseif math.abs(place.vz) > 1.5 then place.vz else vz or 0)
    end
end

-- What they drive --------------------------------------------------------------------------------

local CAR_JUMPS_AT, CAR_PULL, CAR_PULL_MOST = 10.0, 5.0, 12.0 -- metres off; metres a second for each metre off, and at most
-- Fast, both grow: so much for each metre a second. A bump may leave it off its place or its height for so long, then it is put there.
local FAST_JUMPS, FAST_PULLS, CAR_OFF, CAR_HIGH, CAR_OFF_FOR = 0.12, 0.15, 3.0, 0.8, 0.4
local CAR_LEVEL, CAR_LEANS = 0.12, 0.05 -- metres and radians that are left to its wheels
local AIR_JUMPS_AT, AIR_SHOWS, AIR_TILTS, BLADES_EVERY = 30.0, 3.0, 0.004, 1.0 -- metres; times as far as a car; radians; seconds
local CAR_COMES_IN, CAR_REFUSED, CAR_TRIES = 15.0, 4.0, 6 -- seconds

-- We don't need it any more. It stays where it is until you are far off, as any car of ours does.
let_ride_go = function(body: Body)
    if body.ride == nil then
        return
    end
    Host.step("step: let go of slot " .. body.slot .. "'s vehicle")
    local ride = body.ride
    body.ride = nil
    if ride ~= nil and ride.vehicle ~= nil and Game.exists(ride.vehicle) then
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ride.vehicle, false)
        if not ride.keeps then -- your own car stays yours
            Game.release(ride.vehicle)
        end
    elseif ride ~= nil and ride.car ~= nil then
        ride.car.waits = true
    end
end

local function get_out(body: Body, place: Place)
    if body.seated then
        Host.step("step: slot " .. body.slot .. " gets out")
        body.seated, body.pace, body.next_task = false, -1, 0.0
        if body.ped ~= nil and Game.exists(body.ped) then
            Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", body.ped, false, false)
            Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", body.ped, true)
            put(body.ped, place)
        end
        if body.ride ~= nil and body.ride.vehicle ~= nil and Game.exists(body.ride.vehicle) then
            Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", body.ride.vehicle, 0.0, 0.0, 0.0)
        end
    end
end

-- They ride along in somebody's vehicle: yours, or the copy of another friend's.
local function ride_with(body: Body, player: string, place: Place, slot: number, wanted: number?): boolean
    let_ride_go(body)
    local owner = StandIn.list[slot]
    local vehicle = if slot == Coop.slot then my_car elseif owner ~= nil and owner ~= body and owner.ride ~= nil then owner.ride.vehicle else nil
    if not Game.exists(vehicle) then
        return false
    elseif body.ped == nil then
        if not body.coming and Game.now >= body.next_try then
            bring(body, player, place)
        end
    elseif Game.now >= body.next_task then
        body.next_task = Game.now + 1
        if Seats.put(body.ped, vehicle, wanted, string.format("slot %d in seat %%d of slot %d's vehicle", body.slot, slot)) then
            Game.call("PED::_SET_PED_CAN_BE_PULLED_OUT_OF_VEHICLE", "h,b->", body.ped, false)
            body.seated = true
        end
    end
    return true
end

-- True when there is a vehicle here that goes where theirs goes. False: only a mark and a sign, for now or for good.
local function drive(body: Body, player: string, place: Place): boolean
    local words = string.split(body.drives, " ")
    local model = words[1]
    if model == "with" then
        return ride_with(body, player, place, tonumber(words[2]) or -1, tonumber(words[3]))
    end
    if not StandIn.cars or string.find(model, "^0[xX]%x+$") == nil then
        return false
    end
    local flies = StandIn.flies(body)
    if flies ~= nil and not StandIn.air then
        return false
    end
    local ride = body.ride
    if ride ~= nil and (ride.model ~= model or (ride.vehicle ~= nil and (not Game.exists(ride.vehicle) or (Game.dead(ride.vehicle) and not ride.wrecked)))) then
        get_out(body, place)
        let_ride_go(body)
        ride = nil
    end
    if ride == nil then
        ride = { model = model, words = "", dress = 0, next_dress = 0, car = nil, asked_at = -math.huge, tries = 0, vehicle = nil, ready = false, next_seat = 0.0, since = Game.now }
        body.ride = ride
    end
    local r = ride :: Ride
    if r.wrecked then -- it blew up in their game too, and lies here
        return true
    end
    if r.vehicle == nil and r.car == nil and StandIn.hand_over ~= nil then
        local at = body.places[#body.places]
        r.vehicle, r.keeps = StandIn.hand_over(model, at.x, at.y, at.z, body.slot) -- it stands here already
        if r.vehicle ~= nil then
            r.given = r.keeps ~= nil
            r.asked_at = Game.now
            Host.log(string.format("coop: slot %d takes the one that stands here", body.slot))
        end
    end
    if r.vehicle == nil then
        if Coop.state == "hosting" and Game.now - r.since < 0.5 then
            return false -- word that it is one of yours may still be on its way
        end
        if r.car ~= nil and r.car.vehicle == nil and r.car.request == nil and Game.now - r.asked_at > (if Host.can_track() then CAR_REFUSED else CAR_REFUSED * 2) and Game.now - r.asked_at < CAR_COMES_IN then
            r.asked_at = -math.huge
            Host.log(string.format("coop: slot %d's vehicle didn't come, try %d of %d", body.slot, r.tries, CAR_TRIES))
        end
        if r.car ~= nil and r.car.vehicle ~= nil and Game.exists(r.car.vehicle) then
            r.vehicle, r.car.taken, r.car.waits = r.car.vehicle, true, false
        elseif Game.now - r.asked_at > CAR_COMES_IN and r.tries < CAR_TRIES then
            local mx, my, mz = nil, 0.0, 0.0
            if Game.exists(my_car) then
                mx, my, mz = Game.position(my_car :: string)
            end
            if mx ~= nil and Game.distance(mx, my, mz, place.x, place.y, place.z) < OVERLAPS then
                return false -- never one inside your own: they would throw each other about
            end
            if r.car ~= nil then
                r.car.waits = true
            end
            r.car, r.asked_at = nil, Game.now
            r.tries += 1
            Host.step("step: make slot " .. body.slot .. "'s vehicle " .. model)
            Vehicles.create(model, place.x, place.y, place.z + (if r.tries > 1 then 4 else 0.3), math.atan2(math.sin(place.h), math.cos(place.h)), function(made, order)
                if made and order ~= nil then
                    if body.ride == r then
                        r.car = order.car
                    elseif order.car ~= nil then
                        order.car.waits = true
                    end
                else
                    Host.problem("coop: the game did not make a friend's vehicle, " .. model)
                end
            end, { at_once = true })
        end
        return false
    end
    local vehicle = r.vehicle :: string
    if not r.ready then
        r.ready = true
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", vehicle, true, true)
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", vehicle, true)
        Game.call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", vehicle, true, true, false)
        Host.log(string.format("coop: slot %d has a vehicle, %s%s, after %.1f s", body.slot, model, if flies ~= nil then ", a " .. flies else "", Game.now - r.asked_at))
    end
    if not r.given then -- one of yours looks right already
        Looks.dress(r, vehicle, body.drives, "slot " .. body.slot .. "'s vehicle")
    end
    -- At the wheel, whoever drives in their game.
    if body.ped == nil then
        if not body.coming and Game.now >= body.next_try then
            bring(body, player, place)
        end
    elseif not Game.in_vehicle(body.ped) and Game.now >= r.next_seat and Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", vehicle, -1) ~= false then
        r.next_seat = Game.now + 1
        Host.step("step: seat slot " .. body.slot)
        Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", body.ped, vehicle, -1)
        Game.call("PED::_SET_PED_CAN_BE_PULLED_OUT_OF_VEHICLE", "h,b->", body.ped, false)
        body.seated = true
    end
    local x, y, z = Game.position(vehicle)
    if x == nil then
        return true
    end
    local dx, dy, dz = place.x - x, place.y - y, place.z - z
    local off = math.sqrt(dx * dx + dy * dy)
    sum += off
    many += 1
    StandIn.worst = math.max(StandIn.worst, off)
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", vehicle) or place.h
    local turned = turn(0, place.h - heading, 1)
    if flies ~= nil then
        if math.sqrt(off * off + dz * dz) > AIR_JUMPS_AT then
            StandIn.jumps += 1
            put(vehicle, place)
            dx, dy, dz, off = 0, 0, 0, 0
        end
        if flies == "heli" and Game.now >= (r.next_blades or 0) then
            if r.next_blades == nil then
                Host.step("step: the blades of slot " .. body.slot .. "'s helicopter turn")
            end
            r.next_blades = Game.now + BLADES_EVERY
            Game.call("VEHICLE::SET_HELI_BLADES_SPEED", "h,f32->", vehicle, 1.0)
        end
        local far = math.sqrt(off * off + dz * dz)
        local pull = if far > 0.01 then math.min(far * CAR_PULL, CAR_PULL_MOST) / far else 0
        Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", vehicle, place.vx + dx * pull, place.vy + dy * pull, place.vz + dz * pull)
        local pitch, roll = Game.call("ENTITY::GET_ENTITY_ROTATION", "h,i32->v3", vehicle, 2)
        if math.abs(turned) > AIR_TILTS or type(pitch) ~= "number" or math.abs(turn(0, (place.pitch or 0) - pitch, 1)) > AIR_TILTS or math.abs(turn(0, (place.roll or 0) - (roll or 0), 1)) > AIR_TILTS then
            Game.call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", vehicle, place.pitch or 0, place.roll or 0, math.atan2(math.sin(place.h), math.cos(place.h)), 2, true)
        end
        return true
    end
    local speed = math.sqrt(place.vx * place.vx + place.vy * place.vy)
    local jumps_at = CAR_JUMPS_AT + speed * FAST_JUMPS
    local stuck = off > CAR_OFF + speed * FAST_JUMPS or math.abs(dz) > CAR_HIGH
    r.off_since = if stuck then r.off_since or Game.now else nil
    if off > jumps_at or math.abs(dz) > CAR_JUMPS_AT / 2 or stuck and Game.now - r.off_since > CAR_OFF_FOR then
        StandIn.jumps += 1
        if StandIn.leapt ~= nil then
            StandIn.leapt(vehicle, off, dz, speed)
        end
        put(vehicle, place)
        dx, dy, dz, off, turned, r.off_since = 0, 0, 0, 0, 1, nil
    end
    local _, _, vz = Game.call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", vehicle, -1)
    local pitch, roll = Game.call("ENTITY::GET_ENTITY_ROTATION", "h,i32->v3", vehicle, 2)
    local leans = type(pitch) == "number" and (math.abs(turn(0, (place.pitch or 0) - pitch, 1)) > CAR_LEANS or math.abs(turn(0, (place.roll or 0) - (roll or 0), 1)) > CAR_LEANS)
    if (leans or StandIn.bends == nil or not StandIn.bends(vehicle, place, turned, pitch, roll)) and (math.abs(turned) > 0.03 or leans) then -- the wheels keep it on the ground
        if leans then -- hit by something here, and it would go on turning over
            Game.call("ENTITY::SET_ENTITY_ANGULAR_VELOCITY", "h,v3->", vehicle, 0.0, 0.0, 0.0)
        end
        Game.call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", vehicle, place.pitch or 0, place.roll or 0, math.atan2(math.sin(place.h), math.cos(place.h)), 2, true)
    end
    local moving = place.vx * place.vx + place.vy * place.vy > 0.1 -- a turn stops it, so its speed comes after
    if moving or off > 0.3 or math.abs(dz) > CAR_LEVEL * 2 then
        local pull = if off > 0.01 then math.min(off * CAR_PULL, CAR_PULL_MOST + speed * FAST_PULLS) / off else 0
        Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", vehicle, place.vx + dx * pull, place.vy + dy * pull, if math.abs(dz) > CAR_LEVEL then place.vz + math.clamp(dz * 5, -8, 8) else vz or 0)
    end
    if StandIn.steer ~= nil then
        StandIn.steer(r, body.ped, vehicle, place)
    end
    return true
end

local function lie(body: Body, ped: string, player: string, step: number)
    if Game.now >= body.next_fall then
        body.next_fall = Game.now + FALLS_EVERY
        Game.knock_over(ped, FALL_MS)
    end
    local x, y, z = Game.position(player)
    local bx, by, bz = Game.position(ped)
    if yours ~= nil and yours.health == 0 or x == nil or bx == nil or Game.dead(player) or Game.in_vehicle(player) or Game.distance(x, y, z, bx, by, bz) > HELPS_AT then
        body.helped = 0
        return
    end
    if Game.now - body.asked_at < ASKS_AGAIN then
        return
    end
    if body.helped == 0 then
        Notices.say(string.format("Stay close. You are helping %s up", body.name))
    end
    body.helped += step
    if body.helped >= StandIn.help_for then
        body.helped, body.asked_at = 0, Game.now
        Host.log(string.format("coop: slot %d is helped up", body.slot))
        Coop.tell(body.slot, "up")
    end
end

local function show_mark(body: Body, place: Place)
    if Game.now < body.next_mark then
        return
    end
    body.next_mark = Game.now + MARK_EVERY
    if body.mark == nil then
        body.mark = marks:add_coord_blip(place.x, place.y, place.z, { color = Host.MARK_GOAL, scale = 1.1, who = body.name })
        body.next_mark = Game.now + if body.mark == nil then TRY_EVERY else 0
    else
        marks:set_blip_coords(body.mark, place.x, place.y, place.z)
    end
end

-- Into the log, so that somebody who doesn't see a friend can find out why.
local function say_why(body: Body, why: string, more: string?)
    if body.why ~= why then
        body.why = why
        if why ~= "" then
            Host.log(string.format("coop: slot %d has no body now: %s%s", body.slot, why, more or ""))
        end
    end
end

local function think(body: Body, player: string, step: number)
    wait_for(body, step)
    local place = place_now(body)
    if place == nil then
        say_why(body, "nothing heard of where they are")
        return
    end
    show_mark(body, place)
    if body.ped ~= nil and (not Game.exists(body.ped) or Game.dead(body.ped)) then
        set_hunted(body, false)
        body.ped = nil -- the game took it; another one comes
    end
    local x, y, z = Game.position(player)
    local away = if x == nil then math.huge else Game.distance(x, y, z, place.x, place.y, place.z)
    local further = if StandIn.air and StandIn.flies(body) ~= nil then AIR_SHOWS else 1
    if body.flags >= RIDES and body.ped ~= nil and body.held == body.ped then
        inside(body, body.ped, place) -- from in there to the wheel
    end
    if body.flags >= RIDES and away <= HIDES_AT * further and (body.ride ~= nil or away < SHOWS_AT * further) then
        set_hunted(body, false)
        if drive(body, player, place) then
            say_why(body, if body.ped ~= nil then "" else "on its way into a vehicle")
            return
        end
    elseif body.flags < RIDES then
        get_out(body, place)
        local r = body.ride
        if r ~= nil and r.vehicle ~= nil and r.words ~= "" and not r.given and Game.exists(r.vehicle) then
            Looks.dress(r, r.vehicle, r.words, "slot " .. body.slot .. "'s vehicle") -- to the end, also when they have got out
        end
    end
    if away > HIDES_AT * further then
        get_out(body, place)
        let_ride_go(body)
    end
    if body.flags >= RIDES or away > HIDES_AT then
        get_out(body, place)
        take_away(body) -- the mark and the sign are left
        say_why(body, if body.flags >= RIDES then "in a vehicle" else "far away", string.format(", %.0f m", math.min(away, 99999)))
        return
    end
    local ped = body.ped
    if ped == nil then
        if not body.coming and away < SHOWS_AT and Game.now >= body.next_try then
            bring(body, player, place)
        end
        say_why(body, if away >= SHOWS_AT then "far away" else "on its way", string.format(", %.0f m", math.min(away, 99999)))
        return
    end
    say_why(body, "")
    local down = body.flags % 2 == DOWN
    local held = inside(body, ped, place)
    set_hunted(body, (StandIn.hunted or StandIn.shared[body.slot]) and not StandIn.calm and not down and not body.turned and Game.now - body.heard_at < STALE)
    if down then
        body.pace, body.lags_since = -1, Game.now
        lie(body, ped, player, step)
    elseif body.floored then -- turned, and knocked down by you all
        body.pace, body.lags_since = -1, Game.now
        if Game.now >= body.next_fall then
            body.next_fall = Game.now + FALLS_EVERY
            Game.knock_over(ped, FALL_MS)
        end
    elseif held then
        set_hunted(body, false)
    elseif not Grab.is_held(ped) then
        if body.pace == -1 then
            Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true) -- a grab switches it off
        end
        move(body, ped, place, step)
    else
        body.pace = -1
    end
end

local was_here: { [string]: number } = {} -- when somebody was last in the game with us
local function forget(body: Body)
    was_here[body.name] = Game.now
    local place = body.places[#body.places]
    if place ~= nil then
        get_out(body, place)
    end
    let_ride_go(body)
    take_away(body)
    if body.mark ~= nil then
        marks:remove_blip(body.mark)
        body.mark = nil
    end
    StandIn.list[body.slot] = nil
end

-- A free place beside somebody, with the way they face: as close as it goes, further off when one of you is in a vehicle.
local function beside(body: Body, in_car: boolean): (number?, number, number, number)
    local place = body.places[#body.places]
    if place == nil then
        return nil, 0, 0, 0
    end
    local rides = body.flags >= RIDES
    local right_x, right_y, ahead_x, ahead_y = math.cos(place.h), math.sin(place.h), -math.sin(place.h), math.cos(place.h)
    local away = if in_car then 5 elseif rides then 3.5 else 1.5
    local x, y, open = place.x, place.y, -1.0
    for _, way in { { right_x, right_y, 1 }, { -right_x, -right_y, 1 }, { -ahead_x, -ahead_y, if in_car or rides then 1.6 else 1 }, { ahead_x, ahead_y, if in_car or rides then 1.6 else 1 } } do
        local far = away * way[3]
        local free = Spots.open_for(place.x, place.y, place.z + 0.5, way[1], way[2], far + 1)
        if free > open + 0.1 and open < away + 0.9 then
            far = math.min(far, math.max(free - 0.5, 0.5))
            local wx, wy = place.x + way[1] * far, place.y + way[2] * far
            local floor = if body.swims then nil else Spots.under(wx, wy, place.z + 0.5)
            if floor == nil or floor > place.z - 2.5 then -- else off a bridge
                open, x, y = free, wx, wy
            end
        end
    end
    return x, y, place.z, place.h
end

local function go_beside(player: string, body: Body): boolean
    local in_car = Game.in_vehicle(player)
    local function where(): (number?, number, number, number)
        return beside(body, in_car)
    end
    local x, y, z, heading = where()
    if x == nil then
        return false
    end
    Host.step("step: go to slot " .. body.slot .. (if in_car then ", with the vehicle" else ", on foot") .. if body.swims then ", who is in the water" else "")
    Travel.to(player, x, y, z, heading, where)
    return true
end

-- The closest on dry land first, whoever you stand next to last. `wakes`: only to dry land.
function StandIn.go_to(wakes: boolean?): string?
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) or Game.dead(player) or Travel.busy() then
        return "Not now. You have to be up and about yourself"
    end
    local why = "Nobody else is here"
    local px, py, pz = Game.position(player)
    local order, rank = {}, {}
    for _, body in StandIn.list do
        local place = body.places[#body.places]
        local far = if place ~= nil then Game.distance(px, py, pz, place.x, place.y, place.z) else 1e6
        if not (wakes and body.swims) then
            rank[body] = far + (if body.swims then 1e7 else 0) + (if far < 6 and not wakes then 1e8 else 0)
            table.insert(order, body)
        end
    end
    table.sort(order, function(a, b)
        return rank[a] < rank[b]
    end)
    for _, body in order do
        local place = body.places[#body.places]
        if place == nil then
            why = "Nothing has come from " .. body.name .. " yet. Try again in a moment"
        elseif body.flags >= RIDES and place.vx * place.vx + place.vy * place.vy > 9 then
            why = body.name .. " is driving. Go to them when they stop"
        elseif go_beside(player, body) then
            if not wakes then
                Notices.say("You go to " .. body.name .. if body.swims then ", who is in the water" else "")
            end
            return nil
        end
    end
    return why
end

-- Whoever joins starts next to the host. When the host is driving, once more when they stop. Whoever was near when a mode
-- took the host somewhere else, such as to the building of Safehouse, comes along.
StandIn.starts = true -- the setting
local THERE, LEFT_BEHIND, ARRIVES_FOR, SAME_GAME = 12.0, 60.0, 300.0, 120.0 -- metres, metres, seconds, seconds
local NEAR, MOVES_FOR = 200.0, 1.0 -- metres, seconds
local arrives: { since: number, trips: number }? = nil
local function come_along(player: string)
    local m = moved
    if m == nil or Game.now - m.since < MOVES_FOR then
        return
    end
    moved = nil
    local x, y, z = Game.position(player)
    if x == nil or Coop.state ~= "guest" or not StandIn.starts or Game.distance(x, y, z, m.x, m.y, m.z) > NEAR then
        return
    end
    local vehicle = vehicle_of(player)
    if vehicle ~= nil and owner_of(vehicle) ~= nil then -- it stays behind, or has gone with them and you in it
        local body = StandIn.list[0]
        local place = if body ~= nil then body.places[#body.places] else nil
        if place == nil or Game.distance(x, y, z, place.x, place.y, place.z) < LEFT_BEHIND then
            return
        end
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", player, false, false)
    end
    Notices.say("The host is somewhere else now. You come along")
    arrives = { since = Game.now, trips = 0 }
end
local function arrive(player: string)
    local a, body = arrives, StandIn.list[0]
    if a == nil then
        return
    elseif body == nil or not StandIn.starts or Coop.state ~= "guest" or Game.now - a.since > ARRIVES_FOR then
        arrives = nil
        return
    end
    local place, x, y, z = body.places[#body.places], Game.position(player)
    if place == nil or x == nil or Travel.busy() or Game.dead(player) then
        return
    end
    local drives = body.flags >= RIDES and place.vx * place.vx + place.vy * place.vy > 9
    local far = Game.distance(x, y, z, place.x, place.y, place.z)
    if a.trips == 0 and far > THERE or a.trips == 1 and not drives and far > LEFT_BEHIND then
        a.trips += 1
        Host.log(string.format("coop: you go to the host, %.0f m, %s", far, if drives then "who is driving" else "who isn't driving"))
        go_beside(player, body)
    elseif not drives then
        arrives = nil
    end
end

-- What a script has to draw: name, how they are, and how far you are with helping them up.
local signs: { { x: number, y: number, name: string, away: boolean, full: number, down: boolean, helped: number, ammo: number } } = {}
StandIn.ammo = true -- under it, for the weapon they hold
local function look_at_them(player: string)
    table.clear(signs)
    if not StandIn.bars or kit == nil then
        return
    end
    local player_x, player_y, player_z = Game.position(player)
    if player_x == nil then
        return
    end
    for _, body in StandIn.list do
        if body.ped ~= nil and Game.exists(body.ped) then
            local down = body.flags % 2 == DOWN
            local x, y, z = Game.position(body.ped)
            local sx, sy = nil, 0.0
            if x ~= nil then
                sx, sy = Game.on_screen(x, y, z + if down then OVER_LYING else OVERHEAD)
            end
            if sx ~= nil then
                table.insert(signs, { x = sx * kit.draw.width(), y = sy * 1080, name = if body.paused then body.name .. ", paused" elseif body.turned then body.name .. ", turned" else body.name, away = false, full = math.clamp(1 - body.health / 100, 0, 1), down = down, helped = math.clamp(body.helped / StandIn.help_for, 0, 1), ammo = if StandIn.ammo and not down and Moves.of[body.slot] ~= nil then Moves.of[body.slot].ammo else -1 })
            end
        elseif body.flags >= RIDES then
            -- A vehicle that isn't here, or can't be shown.
            local place = place_now(body)
            local sx, sy = nil, 0.0
            if place ~= nil and Game.distance(player_x, player_y, player_z, place.x, place.y, place.z) < HIDES_AT then
                sx, sy = Game.on_screen(place.x, place.y, place.z + OVERHEAD)
            end
            if sx ~= nil then
                table.insert(signs, { x = sx * kit.draw.width(), y = sy * 1080, name = body.name .. if body.paused then ", paused" else ", in a vehicle", away = true, full = 0, down = false, helped = 0, ammo = -1 })
            end
        end
    end
end
if kit ~= nil then
    Stage.hud(function()
        if kit.busy() then
            return
        end
        for _, s in signs do
            local words = if s.helped > 0 then "Helping " .. s.name .. " up" elseif s.down then s.name .. " is down. Stand here" else s.name
            local full, color = s.full, if s.full < 0.75 then Look.BREATH_PALE else Look.RED
            if s.down then
                full, color = s.helped, Look.FRESH
            end
            kit.draw.text(words, s.x, s.y - 34, { size = 20, face = "bold", color = if s.down then Look.RED else Look.CREAM, align = "center" })
            if s.away then
                continue
            end
            if full < 0.01 and not s.down then -- they are fine: an empty bar would look like the opposite
                if s.ammo >= 0 then
                    kit.draw.text(if s.ammo == 0 then "NO AMMO" else "AMMO " .. s.ammo, s.x, s.y - 8, { size = 16, face = "bold", color = if s.ammo == 0 then Look.RED else Look.CREAM, align = "center" })
                end
                continue
            end
            kit.draw.rect(s.x - WIDE / 2 - 3, s.y - 3, WIDE + 6, HIGH + 6, Look.INK)
            kit.draw.rect(s.x - WIDE / 2, s.y, WIDE * full, HIGH, color)
            local below = HIGH + 5
            if not s.down then
                kit.draw.text((if Infection.on() then "INFECTED " else "HURT ") .. math.floor(s.full * 100 + 0.5) .. "%", s.x, s.y + below, { size = 16, face = "bold", color = color, align = "center" })
                below += 20
            end
            if s.ammo >= 0 then
                kit.draw.text(if s.ammo == 0 then "NO AMMO" else "AMMO " .. s.ammo, s.x, s.y + below, { size = 16, face = "bold", color = if s.ammo == 0 then Look.RED else Look.CREAM, align = "center" })
            end
        end
    end)
end

Coop.on("joined", function(slot: number, name: string)
    if slot == Coop.slot then
        return
    end
    if StandIn.list[slot] ~= nil then
        forget(StandIn.list[slot])
    end
    StandIn.list[slot] = {
        slot = slot, name = name, places = {}, early = nil, late = 0.0, uneven = 0.0, behind = StandIn.behind, heard_at = Game.now, flags = 0, health = 100, ped = nil, coming = false, next_try = 0.0,
        mark = nil, next_mark = 0.0, next_task = 0.0, next_fall = 0.0, pace = -1, hunted = false, bitten_at = -math.huge, helped = 0, asked_at = -math.huge, told_at = -math.huge, bites = 0, drives = "", ride = nil, seated = false, lags_since = Game.now, since = Game.now, why = "",
    }
    if slot == 0 and Coop.state == "guest" and Game.now - (was_here[name] or -math.huge) > SAME_GAME then -- not after a dropped connection
        arrives = { since = Game.now, trips = 0 }
    end
    Notices.say(name .. " is here")
end)
Coop.on("left", function(slot: number)
    local body = StandIn.list[slot]
    if body ~= nil then
        Notices.say(body.name .. " has left")
        forget(body)
    end
end)
Coop.on("state", function(slot: number, channel: number, text: string)
    if channel == DRIVES then
        if StandIn.list[slot] ~= nil then
            StandIn.list[slot].drives = text
        end
    elseif channel == WHERE then
        local body = StandIn.list[slot]
        local was = if body ~= nil then body.flags % 2 else 0
        hear_where(slot, text)
        if body ~= nil and body.flags % 2 ~= was then
            if was == DOWN then
                Notices.say(body.name .. " is back up")
            else
                Notices.warn(body.name .. " is down. Stand next to them to help")
            end
        end
    end
end)

Events.on("tick", function(step: number)
    if not Coop.is_on() and next(StandIn.list) == nil then
        table.clear(signs)
        return
    end
    spawner:tick(step)
    marks:tick()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    if my_car ~= nil and not Game.exists(my_car) then
        my_car = nil
    end
    StandIn.my_car = my_car
    ride_along(player)
    if Coop.is_on() and Game.now >= next_say then
        next_say = Game.now + SAYS_EVERY
        say_where(player)
    end
    for _, body in table.clone(StandIn.list) do
        think(body, player, step)
    end
    come_along(player)
    arrive(player)
    look_at_them(player)
    if Game.now >= next_log and many > 0 then
        next_log = Game.now + 30
        StandIn.off_by = sum / many
        local behind = 0.0
        for _, body in StandIn.list do
            behind = math.max(behind, body.behind)
        end
        Host.log(string.format("coop: %s, off by %.2f m, at worst %.1f m, put in place %d times, shown %.0f ms late", StandIn.how, StandIn.off_by, StandIn.worst, StandIn.jumps, if StandIn.now then 0 else behind * 1000))
        sum, many, StandIn.worst, StandIn.jumps = 0.0, 0, 0.0, 0
    end
end)
Events.on("unload", function()
    game += 1
    for _, body in table.clone(StandIn.list) do
        forget(body)
    end
    spawner:cleanup("delete")
    marks:cleanup()
end)

return StandIn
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
