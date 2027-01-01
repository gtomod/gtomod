-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The Holdout mode. This file is read when it starts.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["base/kept"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: what the mode remembers about your base, and how it is written down. It is kept between games and does not go
-- with a save of the story. A test run gets a base of its own, which is never saved.

local Host = require("@/host")

local KEY = "holdout"
local VERSION = 3 -- before it, boards could hang anywhere, so those come back to you
local PREFIX = "prop_am_" -- of nearly every object, so it is left out
local LONGEST = 2500 -- characters in one text; VISE has a limit for them

type Room = { kind: string, level: number, broken: boolean, x: number, y: number, z: number, heading: number, sx: number, sy: number, sz: number }
type Plank = { model: string, turn: { number }, x: number, y: number, z: number }
type Wall = { x: number, y: number, z: number, holds: number, planks: { Plank } }
type Person = { name: string, body: number, skill: string, trait: string, hurt: number, sick: number, nights: number }
type Spot = { x: number, y: number, z: number, kind: string, size: number, done: boolean }

type Base = {
    name: string,
    x: number, -- where you stood when you claimed it, which is a place somebody can stand
    y: number,
    z: number,
    sx: number, -- the stash
    sy: number,
    sz: number,
    chapter: number,
    day: number,
    left: number, -- seconds of this day
    cred: number,
    mood: number, -- 0 to 100
    sick: number, -- you: 0 to 100
    boards: number, -- the ones you carry
    kills: number,
    held: number, -- nights
    won: number, -- chapters
    warned: boolean, -- somebody has said that they want to leave
    guided: boolean?, -- the page that explains it was shown
    open: boolean, -- no walls and no roof, so nothing to seal
    rv: boolean?, -- a base on wheels
    road: boolean?, -- it is packed up; the rooms are then counted from the RV and the way it points
    vx: number, -- where the RV stands, and the way it points
    vy: number,
    vz: number,
    vh: number,
    ys: number, -- metres that the yard goes past each end of the RV
    yard: number, -- how deep the fenced yard is, below 0 on the left of the RV, 0 for none; and half of the RV's size
    yw: number,
    yl: number,
    stays: number, -- nights at this place with the RV
    driven: number, -- metres since the last fuel
    stash: { [string]: number },
    rooms: { Room },
    deco: { any }, -- furniture, see base/furnish
    in_hand: any, -- the piece you are moving
    walls: { Wall },
    people: { Person },
    nests: { Spot },
    tanks: { Spot },
    posts: { string }, -- outposts, by what they bring
    mends: number?, -- boards that mend themselves this morning; not kept
    armed: boolean?, -- the lookout has ammo tonight; not kept
}

local Kept = {}

Kept.GOODS = { "food", "meds", "wood", "ammo", "fuel", "scrap" }

-- What a base has use for: scrap metal is for the fence at an RV.
function Kept.goods(b: any): { string }
    return if b.rv then Kept.GOODS else { "food", "meds", "wood", "ammo", "fuel" }
end

function Kept.new(name: string, x: number, y: number, z: number, sx: number, sy: number, sz: number): Base
    return {
        name = name, x = x, y = y, z = z, sx = sx, sy = sy, sz = sz,
        chapter = 1, day = 1, left = -1, cred = 100, mood = 60, sick = 0, boards = 3, kills = 0, held = 0, won = 0, warned = false, open = false,
        stash = { food = 4, meds = 1, wood = 4, ammo = 1, fuel = 1, scrap = 2 },
        rooms = {}, deco = {}, walls = {}, people = {}, nests = {}, tanks = {}, posts = {},
        rv = false, road = false, vx = 0, vy = 0, vz = 0, vh = 0, stays = 0, driven = 0, yard = 0, yw = 1.3, yl = 3.9, ys = 0,
    }
end

local NUMBERS = { "x", "y", "z", "sx", "sy", "sz", "chapter", "day", "left", "cred", "mood", "sick", "boards", "kills", "held", "won" }
local WHEELS = { "vx", "vy", "vz", "vh", "stays", "driven", "yard", "yw", "yl", "ys" } -- only written down for a base on wheels

local function n(value: number): string
    local text = string.gsub(string.format("%.3f", value), "%.?0+$", "")
    return if string.find(string.format("%.3f", value), "%.000$") ~= nil then string.format("%.0f", value) else text -- VISE keeps 64 KB for the whole mod
end

local function clean(text: string): string
    return (string.gsub(text, "[|\n]", " "))
end

function Kept.write(b: Base): { string }
    local lines = { "v|" .. VERSION, "name|" .. clean(b.name), "warned|" .. (if b.warned then "1" else "0"), "open|" .. (if b.open then "1" else "0"), "guided|" .. (if b.guided then "1" else "0") }
    for _, key in NUMBERS do
        table.insert(lines, key .. "|" .. n((b :: any)[key]))
    end
    if b.rv then
        table.insert(lines, "rv|1")
        table.insert(lines, "road|" .. (if b.road then "1" else "0"))
        for _, key in WHEELS do
            table.insert(lines, key .. "|" .. n((b :: any)[key]))
        end
    end
    for _, good in Kept.GOODS do
        table.insert(lines, "stash|" .. good .. "|" .. n(b.stash[good]))
    end
    for _, r in b.rooms do
        table.insert(lines, table.concat({ "room", r.kind, n(r.level), if r.broken then "1" else "0", n(r.x), n(r.y), n(r.z), n(r.heading), n(r.sx), n(r.sy), n(r.sz) }, "|"))
    end
    for _, list in { b.deco, { b.in_hand } } do
        for _, p in list do
            table.insert(lines, table.concat({ "deco", (string.gsub(p.model, "^" .. PREFIX, "~")), n(p.x), n(p.y), n(p.z), n(p.heading), n(p.up) }, "|"))
        end
    end
    for _, w in b.walls do
        table.insert(lines, table.concat({ "wall", n(w.x), n(w.y), n(w.z), n(w.holds) }, "|"))
        for _, p in w.planks do
            table.insert(lines, table.concat({ "plank", (string.gsub(p.model, "^" .. PREFIX, "~")), n(p.turn[1]), n(p.turn[2]), n(p.turn[3]), n(p.x - w.x), n(p.y - w.y), n(p.z - w.z) }, "|"))
        end
    end
    for _, p in b.people do
        table.insert(lines, table.concat({ "person", clean(p.name), n(p.body), p.skill, p.trait, n(p.hurt), n(p.sick), n(p.nights) }, "|"))
    end
    for _, list in { { "nest", b.nests }, { "tank", b.tanks } } :: { { any } } do
        for _, s in list[2] do
            table.insert(lines, table.concat({ list[1], n(s.x), n(s.y), n(s.z), clean(s.kind), n(s.size), if s.done then "1" else "0" }, "|"))
        end
    end
    for _, post in b.posts do
        table.insert(lines, "post|" .. post)
    end
    local texts, text = {}, ""
    for _, line in lines do
        if #text + #line + 1 > LONGEST then
            table.insert(texts, text)
            text = ""
        end
        text = if text == "" then line else text .. "\n" .. line
    end
    table.insert(texts, text)
    return texts
end

-- Nil when there is nothing in it that can be read. A line that makes no sense is left out.
function Kept.read(texts: any): Base?
    if type(texts) ~= "table" then
        return nil
    end
    local b = Kept.new("", 0, 0, 0, 0, 0, 0)
    local version, placed = 0, false
    for _, text in texts do
        for _, line in string.split(tostring(text), "\n") do
            local p = string.split(line, "|")
            local function num(i: number): number
                local value = tonumber(p[i])
                assert(value ~= nil and value == value and math.abs(value) < 1e9, "not a number")
                return value :: number
            end
            pcall(function()
                local what = p[1]
                if what == "v" then
                    version = num(2)
                elseif what == "name" then
                    b.name = p[2]
                elseif what == "warned" or what == "open" or what == "guided" or what == "rv" or what == "road" then
                    (b :: any)[what] = p[2] == "1"
                elseif what == "stash" then
                    if b.stash[p[2]] ~= nil then
                        b.stash[p[2]] = math.max(0, num(3))
                    end
                elseif what == "room" then
                    table.insert(b.rooms, { kind = p[2], level = num(3), broken = p[4] == "1", x = num(5), y = num(6), z = num(7), heading = num(8), sx = num(9), sy = num(10), sz = num(11) })
                elseif what == "deco" then
                    table.insert(b.deco, { model = (string.gsub(p[2], "^~", PREFIX)), x = num(3), y = num(4), z = num(5), heading = num(6), up = num(7) })
                elseif what == "wall" then
                    table.insert(b.walls, { x = num(2), y = num(3), z = num(4), holds = num(5), planks = {} })
                elseif what == "plank" then
                    local wall = b.walls[#b.walls]
                    table.insert(wall.planks, { model = (string.gsub(p[2], "^~", PREFIX)), turn = { num(3), num(4), num(5) }, x = wall.x + num(6), y = wall.y + num(7), z = wall.z + num(8) })
                elseif what == "person" then
                    table.insert(b.people, { name = p[2], body = num(3), skill = p[4], trait = p[5], hurt = num(6), sick = num(7), nights = num(8) })
                elseif what == "nest" or what == "tank" then
                    table.insert(if what == "nest" then b.nests else b.tanks, { x = num(2), y = num(3), z = num(4), kind = p[5], size = num(6), done = p[7] == "1" })
                elseif what == "post" then
                    if b.stash[p[2]] ~= nil then
                        table.insert(b.posts, p[2])
                    end
                elseif table.find(NUMBERS, what) ~= nil or table.find(WHEELS, what) ~= nil then
                    (b :: any)[what] = num(2)
                    placed = placed or what == "sx"
                end
            end)
        end
    end
    if version < VERSION then
        b.boards += #b.walls
        b.walls = {}
    end
    return if version >= 1 and version <= VERSION and placed and b.name ~= "" then b else nil
end

function Kept.load(): Base?
    local saved = Host.load(KEY)
    local b = Kept.read(saved)
    if b == nil and saved ~= nil then
        Host.problem("holdout: the saved base could not be read")
    end
    return b
end

function Kept.save(b: Base): boolean
    return Host.save(KEY, Kept.write(b))
end

function Kept.forget()
    Host.save(KEY, nil)
end

return Kept
end

parts["base/rooms"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: what you can build in your base. One entry adds a room; it shows up in the list of the base by itself.
--
--   name, help   for the list; `more` says what the next level brings
--   costs        wood for each level; as many levels as there are numbers
--   models       objects of the game to show it, the first one that this game has
--   noise        how much it adds to the next attack, for each level
--
-- What each does is in base/days.luau (once a day) and modes/holdout.luau (at night).

return {
    { kind = "beds", name = "Beds", help = "Room for 2 people. Those who are hurt get better in the night", more = "Room for 2 more people", costs = { 4, 6, 8 }, models = { "prop_am_mattress_double_02a", "prop_am_rub_mattress_01a", "prop_am_camping_tent_s_01a" }, noise = 0 },
    { kind = "garden", name = "Rooftop veggies", help = "2 food every morning", more = "2 more food every morning", costs = { 5, 8, 10 }, models = { "prop_am_farm_pallet_stackedpots_01b", "prop_am_garden_shelves_01a", "prop_am_produce_sack_potato_01a" }, noise = 0 },
    { kind = "clinic", name = "Sick bay", help = "One sick or hurt person gets better every morning, for 1 meds. Your own germs go faster too", more = "One more person every morning", costs = { 5, 8 }, models = { "prop_am_gurney_01a", "prop_am_con_firstaid_01a", "prop_am_box_cardboard_medical_01a" }, noise = 0 },
    { kind = "shop", name = "Workbench", help = "Your boards hold half as long again, and 1 wood makes 3 of them", more = "Boards hold twice as long, and 1 board mends itself every morning", costs = { 5, 8 }, models = { "prop_am_tool_bench_01a", "prop_am_workbench_metal_01a", "prop_am_toolbox_01a" }, noise = 1 },
    { kind = "fan", name = "Big fan", help = "Fresh air all night for 1 fuel: it is never stale in here, and zombies close to it wither", more = "It blows harder and further", costs = { 6, 9 }, models = { "prop_am_fan_stand_01a", "prop_am_fan_floor_01a" }, noise = 1 },
    { kind = "tower", name = "Lookout", help = "Your people hit twice as hard at night, for 1 ammo. You also see where the attack comes from", more = "They hit three times as hard", costs = { 6, 9 }, models = { "prop_am_floodlight_01b", "prop_am_tool_generator_01a", "prop_am_garden_light_01a" }, noise = 1 },
    { kind = "radio", name = "Radio", help = "Order supplies from Bob, and hear about more places and people", more = "Bob is cheaper, and you can keep one more outpost", costs = { 4, 7 }, models = { "prop_am_radio_comms_01a", "prop_am_radio_01a", "prop_am_speaker_portable_01a" }, noise = 1 },
    { kind = "lounge", name = "Lounge", help = "Mood goes up every morning. There may be karaoke", more = "Mood goes up faster", costs = { 3, 6 }, models = { "prop_am_chair_arm_06a", "prop_am_chair_plastic_01a", "prop_am_racing_speaker_01a" }, noise = 1 },
    { kind = "fire", name = "Campfire", help = "Outside only. Warm meals save 1 food a day, the mood goes up, and it heals you. It burns 1 wood a night", more = "Bigger: saves 2 food a day, better mood, and it burns zombies that come close", costs = { 2, 4 }, models = { "prop_am_beach_fire_03a", "prop_am_firewood_pile_01a", "prop_am_firepit_03a" }, noise = 1, outside = true },
}
end

parts["base/folk"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: who can live in your base. Names, what they are good at and what they are like. One entry adds one.
-- What a skill does every morning is in base/days.luau. `night` multiplies how hard they hit.

local Folk = {}

Folk.SKILLS = {
    { key = "cook", name = "Cook", help = "Saves 1 food a day" },
    { key = "medic", name = "Medic", help = "Treats people without using meds" },
    { key = "builder", name = "Builder", help = "Mends your boards every morning" },
    { key = "shooter", name = "Good shot", help = "Hits twice as hard at night", night = 2 },
    { key = "finder", name = "Scavenger", help = "Brings something home every morning" },
    { key = "gardener", name = "Gardener", help = "Finds 1 food a day, 2 with veggies" },
    { key = "vent", name = "Vent tech", help = "Air goes stale more slowly, and the big fan runs without fuel" },
}

-- `mood` is what they do to everybody's every morning, `eats` how much food, and `night` as above.
Folk.TRAITS = {
    { key = "jokes", name = "tells jokes", mood = 3 },
    { key = "snores", name = "snores like a chainsaw", mood = -2 },
    { key = "hungry", name = "eats for two", eats = 2 },
    { key = "light", name = "lives on gum", eats = 0 },
    { key = "brave", name = "fears nothing", night = 1.5 },
    { key = "scared", name = "hides under the bed", night = 0, mood = 1 },
    { key = "sings", name = "sings in the shower", mood = 2 },
    { key = "expert", name = "knows everything better", mood = -1, night = 1.3 },
}

-- Whole people: a body of the game with names that go with it.
Folk.BODIES = {
    { model = "a_f_x_aa_tourist_casual_xxl_low_00", names = { "Darlene", "Peggy", "Rhonda" } },
    { model = "a_m_x_aa_sportsfan_casual_mixed_mid_00", names = { "Duke", "Randall", "Big Phil" } },
    { model = "a_f_x_aa_golfer_sport_mixed_mid_00", names = { "Tiffany", "Blair", "Joan" } },
    { model = "a_m_x_aa_tourist_casual_xxl_low_00", names = { "Norm", "Gary", "Uncle Stan" } },
    { model = "a_f_x_aa_sportsfan_casual_mixed_mid_00", names = { "Roxy", "Marisol", "Coach Kim" } },
    { model = "a_m_x_aa_golfer_sport_mixed_mid_00", names = { "Chip", "Preston", "Walt" } },
}

Folk.SAYS = {
    found = { "You smell alive. I'm in", "Is there a bathroom where you live?" },
    idle = { "How far is it? My feet are on strike", "I used to complain about traffic. Good times", "If I get bitten, you can have my hat" },
    ride = { "Can we get air conditioning? Fresh air, I mean", "No drive-through on the way, I guess" },
    bitten = { "Hey! Get off!", "Not the good arm!" },
    down = { "A little help here?", "I'll just lie down for a second" },
    up = { "I owe you a burrito", "Back on my feet. Sort of" },
}

local function by_key(list: { any }, key: string): any
    for _, one in list do
        if one.key == key then
            return one
        end
    end
    return list[1]
end

function Folk.skill(p: any): any
    return by_key(Folk.SKILLS, p.skill)
end

function Folk.trait(p: any): any
    return by_key(Folk.TRAITS, p.trait)
end

function Folk.body(p: any): any
    return Folk.BODIES[math.clamp(math.floor(p.body), 1, #Folk.BODIES)]
end

-- Somebody new. `others` keeps names and, where it can be done, skills from coming up twice.
function Folk.make(others: { any }, no_vents: boolean?): any
    local taken, known = {}, {}
    for _, p in others do
        taken[p.name], known[p.skill] = true, true
    end
    local person: any = nil
    for try = 1, 40 do
        local body = math.random(#Folk.BODIES)
        local names = Folk.BODIES[body].names
        person = { name = names[math.random(#names)], body = body, skill = Folk.SKILLS[math.random(#Folk.SKILLS)].key, trait = Folk.TRAITS[math.random(#Folk.TRAITS)].key, hurt = 0, sick = 0, nights = 0 }
        if not (no_vents and person.skill == "vent") and not taken[person.name] and (try > 20 or not known[person.skill]) then
            return person
        end
    end
    if no_vents and person.skill == "vent" then
        person.skill = Folk.SKILLS[1].key
    end
    return person
end

-- After three nights they are twice as good at what they do.
function Folk.is_hero(p: any): boolean
    return p.nights >= 3
end

function Folk.about(p: any): string
    local skill = Folk.skill(p)
    return string.format("%s, %s. %s%s.", skill.name, Folk.trait(p).name, skill.help, if Folk.is_hero(p) then ", and twice as well as at first" else "")
end

function Folk.state(p: any): string
    return if p.sick > 0 then string.format("sick, %d %s left", p.sick, if p.sick == 1 then "day" else "days") elseif p.hurt > 0 then "hurt" else "fine"
end

return Folk
end

parts["base/days"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: what happens to a base from one day to the next, and how big an attack is. Only numbers: nothing in here asks
-- the game for anything.

local Folk = require("@/core/joined_base")("base/folk")
local Kept = require("@/core/joined_base")("base/kept")
local Rooms = require("@/core/joined_base")("base/rooms")

local Days = {}

local BEDS_AT_FIRST, BEDS_EACH = 2, 2 -- people who can sleep here
local FIRST, EACH_DAY, EACH_NEST, EACH_NOISE = 3, 1.5, 1.5, 0.5 -- zombies in an attack
local HARDER_CHAPTER = 0.25
local BIGGEST = 45
local QUIET = { 0.65, 0.85 } -- of an attack, on the first and second night at a new place
local NEST_MOST, NESTS_MOST = 4, 3
local LOW, HUNGRY, FED = 25, -12, 2 -- mood
local TURNS_AFTER = 3 -- days without meds
local FEVER_GOES = 15

Days.TURNS_AFTER = TURNS_AFTER

function Days.about(kind: string): any
    for _, room in Rooms do
        if room.kind == kind then
            return room
        end
    end
    return nil
end

-- 0 when it is not there or broken.
function Days.level(b: any, kind: string): number
    for _, room in b.rooms do
        if room.kind == kind and not room.broken then
            return room.level
        end
    end
    return 0
end

function Days.beds(b: any): number
    return BEDS_AT_FIRST + BEDS_EACH * Days.level(b, "beds")
end

-- How many outposts you can keep.
function Days.posts(b: any): number
    return 1 + Days.level(b, "radio")
end

function Days.gain(b: any, good: string, many: number)
    b.stash[good] = math.max(0, b.stash[good] + many)
end

function Days.cheer(b: any, much: number)
    b.mood = math.clamp(b.mood + much, 0, 100)
end

-- What everybody together eats in a day.
function Days.eats(b: any): number
    local need = 1 -- you
    for _, p in b.people do
        need += Folk.trait(p).eats or 1
        if p.skill == "cook" then
            need -= if Folk.is_hero(p) then 2 else 1
        end
    end
    return math.max(0, need - Days.level(b, "fire"))
end

-- Somebody who can stand at a window at night.
function Days.can_fight(p: any): boolean
    return p.sick == 0 and p.hurt == 0
end

-- How hard one of them hits; 1 is normal.
function Days.punch(b: any, p: any): number
    if not Days.can_fight(p) then
        return 0
    end
    local skill = Folk.skill(p).night or 1
    return skill * (Folk.trait(p).night or 1) * (if p.skill == "shooter" and Folk.is_hero(p) then 2 else 1) * (0.7 + b.mood / 200)
end

function Days.noise(b: any): number
    local noise = 0
    for _, room in b.rooms do
        noise += Days.about(room.kind).noise * room.level
    end
    return noise
end

-- How many come tonight. `hard` is the level of the mode, 1 for the normal one.
function Days.attack(b: any, hard: number): number
    local many = FIRST + EACH_DAY * b.day + EACH_NOISE * Days.noise(b)
    for _, nest in b.nests do
        many += EACH_NEST * nest.size
    end
    local found = if b.rv then QUIET[b.stays + 1] or 1 else 1 -- it takes them a while to find a camp that moves
    return math.clamp(math.floor(many * found * (1 + HARDER_CHAPTER * (b.chapter - 1)) * hard + 0.5), 1, BIGGEST)
end

-- How far you are: every tank shut off means that this night decides it.
function Days.tanks_left(b: any): number
    local left = 0
    for _, tank in b.tanks do
        left += if tank.done then 0 else 1
    end
    return left
end

function Days.is_last(b: any): boolean
    return #b.tanks > 0 and Days.tanks_left(b) == 0
end

-- What those do who know about air: 0 is nobody, 1 somebody, 2 somebody who has been here for long.
function Days.vents(b: any): number
    local all = 0
    for _, p in b.people do
        if p.skill == "vent" and p.sick == 0 then
            all += if Folk.is_hero(p) then 2 else 1
        end
    end
    return all
end

-- How many boards one wood makes.
function Days.boards_in_wood(b: any): number
    return if Days.level(b, "shop") > 0 then 3 else 2
end

function Days.board_factor(b: any): number
    return ({ 1.5, 2 })[Days.level(b, "shop")] or 1
end

-- An attack that you were not there for. It takes something, but never the base. Returns what to tell you.
function Days.away(b: any, many: number, holds: number): { string }
    local strong = 2 + #b.walls * 1.5 * math.min(1, holds / 15) + Days.level(b, "fan") * 3
    for _, p in b.people do
        strong += 2.5 * Days.punch(b, p) * (1 + Days.level(b, "tower"))
    end
    local through = many - strong
    if through <= 0 then
        Days.cheer(b, 2)
        return { "They came in the night, and nobody got in without you" }
    end
    local lines = { "They got in while you were out" }
    for _ = 1, math.min(#b.walls, math.ceil(through / 3)) do
        table.remove(b.walls, math.random(#b.walls))
    end
    local goods = Kept.goods(b)
    local good = goods[math.random(#goods)]
    local lost = math.min(b.stash[good], math.ceil(through / 4))
    if lost > 0 then
        Days.gain(b, good, -lost)
        table.insert(lines, string.format("%d %s gone", lost, good))
    end
    local whole = {}
    for _, room in b.rooms do
        if not room.broken then
            table.insert(whole, room)
        end
    end
    if through > 5 and #whole > 0 then
        local room = whole[math.random(#whole)]
        room.broken = true
        table.insert(lines, Days.about(room.kind).name .. " is broken")
    end
    if through > 3 and #b.people > 0 then
        local p = b.people[math.random(#b.people)]
        p.hurt = 1
        table.insert(lines, p.name .. " is hurt")
    end
    Days.cheer(b, -6)
    return lines
end

local LITTLE_THINGS = {
    { says = "A raccoon got into the stash. 1 food gone. It looked happy", good = "food", many = -1 },
    { says = "Somebody left 2 food at the door. The note says: sorry about the lawn", good = "food", many = 2 },
    { says = "There was meds behind the fridge. 1 more for you", good = "meds", many = 1 },
    { says = "The shelf nobody liked is firewood now. 2 more wood", good = "wood", many = 2 },
    { says = "Everybody argued about who snores. The mood is a little worse", mood = -4 },
    { says = "Somebody found a pack of cards. The mood is better", mood = 5 },
    { says = "It rained all night, and it was nice", mood = 3 },
}

-- A new day. `rules`: can_die, sickness. Returns what to tell you, and the names of those you lost.
function Days.morning(b: any, rules: any): ({ string }, { string })
    local lines, lost = {}, {}
    b.day += 1
    b.held += 1
    b.stays += 1
    for _, p in b.people do
        p.nights += 1
        if p.nights == 3 then
            table.insert(lines, p.name .. " has seen it all now, and is twice as good")
        end
    end

    -- What comes in.
    local garden = Days.level(b, "garden")
    Days.gain(b, "food", garden * 2)
    for _, p in b.people do
        local twice = if Folk.is_hero(p) then 2 else 1
        if p.sick > 0 then
            continue
        elseif p.skill == "gardener" then
            Days.gain(b, "food", (if garden > 0 then 2 else 1) * twice)
        elseif p.skill == "finder" and p.hurt == 0 then
            local goods = Kept.goods(b)
            local good = goods[math.random(#goods)]
            Days.gain(b, good, twice)
            table.insert(lines, string.format("%s brought %d %s", p.name, twice, good))
        end
    end
    for _, good in b.posts do
        Days.gain(b, good, 2)
    end
    if #b.posts > 0 then
        table.insert(lines, if #b.posts == 1 then "Your outpost sent 2 " .. b.posts[1] else string.format("Your %d outposts sent supplies", #b.posts))
    end

    -- What goes.
    local need = Days.eats(b)
    if b.stash.food >= need then
        Days.gain(b, "food", -need)
        Days.cheer(b, FED)
    else
        b.stash.food = 0
        Days.cheer(b, HUNGRY)
        table.insert(lines, 1, "Not enough food, and everybody is hungry")
    end
    if b.stash.food < need then
        table.insert(lines, "Food is nearly out")
    end

    -- The sick and the hurt.
    local medic = 0
    for _, p in b.people do
        if p.skill == "medic" and p.sick == 0 then
            medic += if Folk.is_hero(p) then 2 else 1
        end
    end
    local beds = Days.level(b, "clinic")
    for _, state in { "sick", "hurt" } do
        for _, p in b.people do
            if (p :: any)[state] > 0 then
                if medic > 0 then
                    medic -= 1
                elseif beds > 0 and b.stash.meds > 0 then
                    beds -= 1
                    Days.gain(b, "meds", -1)
                else
                    continue
                end
                (p :: any)[state] = 0
                table.insert(lines, p.name .. " is better")
            end
        end
    end
    if Days.level(b, "beds") > 0 then
        for _, p in b.people do
            p.hurt = 0
        end
    end
    for i = #b.people, 1, -1 do
        local p = b.people[i]
        if p.sick > 1 then
            p.sick -= 1
            table.insert(lines, 1, string.format("%s is sick. Meds, or it ends badly", p.name))
        elseif p.sick == 1 then
            if rules.can_die then
                table.remove(b.people, i)
                table.insert(lost, p.name)
                table.insert(lines, 1, p.name .. " turned in the night, and is gone")
                Days.cheer(b, -15)
            else
                p.sick, p.hurt = 0, 1
            end
        end
    end
    b.sick = math.max(0, b.sick - FEVER_GOES - 25 * Days.level(b, "clinic"))

    -- Boards.
    local mends = if Days.level(b, "shop") >= 2 then 1 else 0
    for _, p in b.people do
        if p.skill == "builder" and Days.can_fight(p) then
            mends += if Folk.is_hero(p) then 4 else 2
        end
    end
    b.mends = mends -- the walls get it from modes/holdout.luau, which knows how much one holds

    -- How everybody feels.
    local mood = 4 * Days.level(b, "lounge") + 2 * Days.level(b, "fire")
    for _, p in b.people do
        mood += Folk.trait(p).mood or 0
    end
    if #b.people > Days.beds(b) then
        mood -= 6
        table.insert(lines, "Too few beds. Somebody slept in the bath tub")
    end
    Days.cheer(b, mood)
    if math.random() < 0.35 then
        local thing = LITTLE_THINGS[math.random(#LITTLE_THINGS)]
        if thing.good ~= nil then
            Days.gain(b, thing.good, thing.many or 0)
        else
            Days.cheer(b, thing.mood or 0)
        end
        table.insert(lines, thing.says)
    end
    if b.mood < LOW and #b.people > 0 then
        if b.warned then
            local p = table.remove(b.people, math.random(#b.people))
            table.insert(lost, p.name)
            table.insert(lines, 1, p.name .. " had enough, and left")
            b.warned = false
            Days.cheer(b, 10)
        else
            b.warned = true
            table.insert(lines, 1, "The mood is so bad that somebody wants to leave. Food and a lounge help")
        end
    elseif b.mood >= LOW then
        b.warned = false
    end

    -- The infested places grow, and there are more of them later on.
    for _, nest in b.nests do
        nest.size = math.min(NEST_MOST, nest.size + 1)
    end
    return lines, lost
end

-- How many infested places there should be by now.
function Days.nests(b: any): number
    return math.min(NESTS_MOST, 1 + math.floor(b.day / 3) + (b.chapter - 1))
end

return Days
end

parts["base/walls"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: what stands in your base. The boards and the rooms are only in the world while you are close to them, because
-- the game forgets objects that are far away; the base itself is kept in base/kept.luau.

local Boards = require("@/core/joined_quests")("quests/boards")
local Days = require("@/core/joined_base")("base/days")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Objects = require("@/core/joined_2")("core/objects")
local Planks = require("@/core/joined_2")("core/planks")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Yard = require("@/core/joined_holdout")("base/yard")
local Zombies = require("@/core/zombies")

local APPEARS, GOES = 35.0, 70.0 -- metres
local AHEAD, APART, TAKE_WITHIN = 1.3, 1.1, 2.0
local ASIDE = 0.6 -- metres a board may be to the side of where you look for you to mean that one
local Pounding = require("@/core/joined_rare")("core/pounding")
local BANGS_EVERY = 2.5 -- seconds
local ON_THE_POSTS = 0.15 -- metres back from the last bit of a doorway

local SEALS_WITHIN = 25.0 -- metres from the middle: all of what counts as home, as you may have claimed it from its back room
local STOPS_WITHIN = 2.2 -- metres from a board at which a zombie has to deal with it first
local HOLDS_THEM = 0.5
local OUTSIDE_WITHIN = 3.2 -- the same as STOPS_WITHIN for one that is still outside, while you are in
local IN_FRONT = { 1.1, 0.6, 0.35, 1.5 } -- metres from a door to where one could stand who boards it up
local WALL_WITHIN = 2.2
local TURNS = { 0, 0.35, -0.35, 0.7, -0.7 } -- radians to the side of where you look, to find a doorway
local STEPS, STEP = 16, 0.2 -- how far ahead it looks for one, and metres
local JAMB_WITHIN = 1.8 -- metres to each side of a doorway
local NARROW, WIDE = 0.7, 3.2
local SURE_FOR = 4.0 -- seconds in which a second press takes a board down
local ONE_MORE = 0.25 -- of the harm the first one does to a board, for each of the others at it
local AT_ONCE = 3 -- so many of them count
local ROOM_APART = 1.2
local ROOM_WITHIN = 2.0 -- metres from a room at which one breaks it
local ROOM_TAKES = 12.0 -- seconds for one zombie
local STASH = "prop_am_crate_wood_01a"
local BOARDS = { "prop_am_con_crate_pallet_01a", "prop_am_crate_wood_01a", "prop_am_box_cardboard_flat_01a" }

local Walls = {}

Walls.full = nil :: number? -- how much a new one holds

-- Whether what goes up here is tin and not boards.
function Walls.tin(b: any): boolean
    return Yard.active(b) and require("@/core/joined_base")("core/settings").values.holdout_gap ~= "Boards"
end

-- What comes back from those that are up, when all is packed up.
function Walls.take_back(b: any)
    for _, wall in b.walls do
        if wall.tin then
            Days.gain(b, "scrap", 1)
        else
            b.boards += 1
        end
    end
end

local shown = false
function Walls.up(): boolean
    return shown
end
local built: { [any]: any } = {} -- by wall: its planks as they stand in the world, or one object
local rooms: { [any]: Objects.Object } = {}
local wear: { [any]: number } = {} -- seconds that zombies have been at a room
local stash: Objects.Object? = nil
local banged: { [any]: number } = setmetatable({}, { __mode = "k" }) :: any -- by zombie: when it next hits the board it is at
local asked: { wall: any, till: number }? = nil -- the board you may want to take down
local anyway_till = 0.0 -- until then a press puts one up where no door was found

local function first_valid(models: { string }): string?
    for _, model in models do
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
            return model
        end
    end
    return nil
end

local function show_wall(wall: any)
    if wall.tin then
        built[wall] = { tin = true, planks = {} }
        return
    end
    local planks = {}
    for _, p in wall.planks do
        table.insert(planks, { object = Objects.create(p.model, p.x, p.y, p.z), turn = p.turn, x = p.x, y = p.y, z = p.z })
    end
    if #planks > 0 then
        built[wall] = { planks = planks }
        local way = wall.heading or 0
        if wall.gap then
            return
        end
        require("@/core/joined_rare")("core/doors").hold(planks, wall.x, wall.y, wall.z, -math.sin(way), math.cos(way))
        return
    end
    local model = first_valid(BOARDS)
    built[wall] = { object = if model ~= nil then Objects.create(model, wall.x, wall.y, wall.z) else nil }
end

local function hide_wall(wall: any)
    local there = built[wall]
    built[wall] = nil
    if there == nil then
        return
    elseif there.tin then
        Yard.drop(wall)
    elseif there.planks ~= nil then
        Planks.take_down(there.planks)
    elseif there.object ~= nil then
        Objects.remove(there.object)
    end
end

local function show_room(room: any)
    local model = first_valid(Days.about(room.kind).models)
    if model ~= nil then
        rooms[room] = Objects.create(model, room.x, room.y, room.z)
    end
end

function Walls.shows(room: any): boolean
    return rooms[room] ~= nil
end

function Walls.hide_room(room: any)
    if rooms[room] ~= nil then
        Objects.remove(rooms[room])
        rooms[room], wear[room] = nil, nil
    end
end

function Walls.hide(b: any)
    shown = false
    Yard.hide()
    for wall in table.clone(built) do
        hide_wall(wall)
    end
    for room in table.clone(rooms) do
        Walls.hide_room(room)
    end
    if stash ~= nil then
        Objects.remove(stash)
        stash = nil
    end
end

-- Metres to the closest boards.
function Walls.closest(b: any, x: number, y: number, z: number): number
    local away = math.huge
    for _, wall in b.walls do
        away = math.min(away, Game.distance(x, y, z, wall.x, wall.y, wall.z))
    end
    return away
end

local function show_stash(b: any)
    local model = first_valid({ STASH, "prop_am_box_cardboard_flat_01a" })
    if model ~= nil then
        stash = Objects.create(model, b.sx, b.sy, b.sz)
    end
end

function Walls.move_stash(b: any, x: number, y: number, z: number)
    b.sx, b.sy, b.sz = x, y, z
    if stash ~= nil then
        Objects.remove(stash)
        stash = nil
    end
    if shown then
        show_stash(b)
    end
end

-- Every frame, with how far you are from the base.
function Walls.tick(b: any, away: number)
    if shown and away > (if b.open then 85.0 else GOES) then
        Walls.hide(b)
    elseif not shown and away < (if b.open then 65.0 else APPEARS) then
        shown = true
        show_stash(b)
        for _, wall in b.walls do
            if Yard.active(b) and (Walls.tin(b) or #wall.planks == 0) then -- kept from before there was tin, or by a panel
                wall.tin, wall.planks = true, {}
            end
            wall.gap = Yard.active(b) -- what is up in the yard has no door to hold, also after loading
            if #wall.planks > 0 then
                Planks.look_around(wall.planks, wall.planks[1].model)
            end
        end
        for _, wall in b.walls do
            show_wall(wall)
        end
        for _, room in b.rooms do
            if not room.broken then
                show_room(room)
            end
        end
        Host.log(string.format("holdout: the base appears, %d boards, %d rooms", #b.walls, #b.rooms))
    end
    if not shown then
        return
    end
    -- What was lost while nobody looked, such as in an attack that you were not there for.
    for wall in table.clone(built) do
        if table.find(b.walls, wall) == nil then
            hide_wall(wall)
        end
    end
    for wall, there in built do
        if there.tin then
            local piece = Yard.hold(b, wall, wall.holds / math.max(Walls.full or wall.holds, 0.1))
            if there.planks[1] ~= piece then
                there.planks[1] = piece
            end
        elseif there.planks ~= nil then
            Planks.fix(there.planks)
            Planks.keep(there.planks)
        elseif there.object ~= nil then
            Objects.settle_upright(there.object, wall.heading or 0)
        end
    end
    for _, room in b.rooms do -- a broken one is gone until you repair it
        if room.broken and rooms[room] ~= nil then
            Walls.hide_room(room)
        elseif room.mended then
            room.mended = nil
            show_room(room)
        end
    end
    for room, object in rooms do
        Objects.settle_upright(object, room.heading)
    end
    if stash ~= nil then
        Objects.settle_upright(stash, 0)
    end
end

-- Puts a room where you look.
function Walls.place(b: any, room: any, player: string): boolean
    local x, y, z = Game.position(player)
    if x == nil then
        return false
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
    local rx, ry = x - math.sin(heading) * AHEAD, y + math.cos(heading) * AHEAD
    local close = Game.distance(rx, ry, 0, b.sx, b.sy, 0) < ROOM_APART
    for _, other in b.rooms do
        close = close or Game.distance(rx, ry, z, other.x, other.y, other.z) < ROOM_APART
    end
    if b.rv and not b.road then
        local dx, dy = rx - b.vx, ry - b.vy
        local aside, along = dx * math.cos(b.vh) + dy * math.sin(b.vh), dy * math.cos(b.vh) - dx * math.sin(b.vh)
        if math.abs(along) < 5.5 and math.abs(aside) < (if room.kind == "fire" then 3.5 else 2.4) then
            Notices.say("Too close to the RV. Take a few steps away from it")
            return false
        end
    end
    if Yard.active(b) and not Yard.free(b, rx, ry) then
        Notices.say(if Yard.has(b, rx, ry, 0.7) then "That is in the way between the RV and the gap" else "Inside the fence, and not right at it")
        return false
    end
    if close then
        Notices.say("Something stands there already. Turn a bit or take a step aside")
        return false
    end
    room.sx, room.sy, room.sz = x, y, z
    room.x, room.y, room.z = rx, ry, z
    room.heading = heading
    show_room(room)
    return true
end

local function room_of(ped: string): number
    local room = Game.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped)
    return if type(room) == "number" then room else 0
end

local function boarded(b: any, x: number, y: number, z: number): boolean
    for _, wall in b.walls do
        if Game.distance(x, y, z, wall.x, wall.y, wall.z) < APART then
            return true
        end
    end
    return false
end

-- What there is to board up where you look: something solid such as a window or a shut door, or a doorway, which is the last
-- place on the way out with something close on both sides, so shelves on the way to it do not count. Returns where it is and
-- the way it is looked at, or nil. It can miss some, so it is never the last word.
local function something_there(player: string, x: number, y: number, z: number, heading: number): (any, string)
    local fx, fy = -math.sin(heading), math.cos(heading)
    local far = Planks.feel(player, x, y, z, fx, fy, WALL_WITHIN)
    if far ~= nil then
        local px, py = x + fx * far, y + fy * far
        local door = Planks.door_at(player, x, y, z, px, py, fx, fy)
        if door ~= nil then
            return door, door.how
        end
        return { x = px, y = py, nx = fx, ny = fy }, "at something solid"
    end
    for _, turn in TURNS do
        local way = heading + turn
        fx, fy = -math.sin(way), math.cos(way)
        local last = nil
        local free = Planks.feel(player, x, y, z, fx, fy, STEPS * STEP) or STEPS * STEP
        for i = 1, math.floor(free / STEP) do
            local px, py = x + fx * i * STEP, y + fy * i * STEP
            local right = Planks.feel(player, px, py, z, fy, -fx, JAMB_WITHIN)
            local left = if right ~= nil then Planks.feel(player, px, py, z, -fy, fx, JAMB_WITHIN) else nil
            if right ~= nil and left ~= nil and right + left >= NARROW and right + left <= WIDE then
                local aside = (right - left) / 2
                last = { x = px + fy * aside - fx * ON_THE_POSTS, y = py - fx * aside - fy * ON_THE_POSTS, nx = fx, ny = fy }
            end
        end
        if last ~= nil then
            return last, "in a doorway"
        end
    end
    return nil, "where you asked for it"
end

-- The boards that you stand at and look at.
local function faced(b: any, player: string, x: number, y: number, z: number, fx: number, fy: number): number?
    local eye_x, eye_y = Planks.aim(player, x, y, z, fx, fy) -- what is in the middle of the screen counts
    for i, wall in b.walls do
        local dx, dy = wall.x - eye_x, wall.y - eye_y
        if Game.distance(x, y, z, wall.x, wall.y, wall.z) <= TAKE_WITHIN and dx * fx + dy * fy > 0 and math.abs(dx * fy - dy * fx) <= ASIDE then
            return i
        end
    end
    return nil
end

local function looks(player: string): number
    if player ~= Game.call("PLAYER::PLAYER_PED_ID", "->h") then -- a friend in a co-op game: the camera is yours
        return Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
    end
    local _, _, heading = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    return heading or Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
end

-- The gap in the fence, when it is open and you stand at it and look there.
local function at_gate(b: any, x: number, y: number, z: number, fx: number, fy: number): any
    local gate = Yard.gate(b)
    local dx, dy = gate.x - x, gate.y - y
    local away = math.sqrt(dx * dx + dy * dy)
    if away > 3 or Yard.closed(b) or not Yard.has(b, x, y) or dx * fx + dy * fy < 0.6 * away then
        return nil
    end
    gate.z = z
    return gate
end

-- What you look at from inside: "boards", "sure" when the next press takes them down, "door" for a door or window without
-- any, or nil, and where that is. It feels around a lot, so not for every frame.
function Walls.look(b: any, player: string): (string?, any)
    local x, y, z = Game.position(player)
    if x == nil then
        return nil
    end
    local heading = looks(player)
    local fx, fy = -math.sin(heading), math.cos(heading)
    local at = faced(b, player, x, y, z, fx, fy)
    if at ~= nil then
        return if asked ~= nil and asked.wall == b.walls[at] and Game.now <= asked.till then "sure" else "boards", b.walls[at]
    end
    if Yard.active(b) then
        local gate = at_gate(b, x, y, z, fx, fy)
        return if gate ~= nil then "door" else nil, gate
    end
    local eye_x, eye_y = Planks.aim(player, x, y, z, fx, fy)
    local far = Planks.feel(player, eye_x, eye_y, z, fx, fy, WALL_WITHIN)
    if far ~= nil then
        local px, py = eye_x + fx * far, eye_y + fy * far
        local door = Planks.door_at(player, x, y, z, px, py, fx, fy)
        if door ~= nil then
            return if boarded(b, door.x, door.y, z) then nil else "door", { x = door.x, y = door.y, z = z, nx = door.nx, ny = door.ny }
        end
        if b.open then
            return nil -- any wall of the street would do
        end
        -- No door that it knows, but with nothing but the street behind it, it is worth a board.
        local behind = Game.call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", px + fx, py + fy, z)
        return if behind == 0 and not boarded(b, px, py, z) then "door" else nil, { x = px, y = py, z = z, nx = fx, ny = fy }
    end
    for _, o in Boards.openings(player) do
        if o.away <= WALL_WITHIN and (o.x - x) * fx + (o.y - y) * fy > 0.5 * o.away and not boarded(b, o.x, o.y, z) then
            return "door", { x = o.x, y = o.y, z = z, nx = o.nx, ny = o.ny }
        end
    end
    return nil
end

-- A panel that has taken blows, while there is scrap metal to mend it with.
function Walls.bent(b: any, wall: any, holds: number): boolean
    return wall.tin == true and wall.holds < 0.98 * holds and b.stash.scrap >= 1
end

-- Mends or takes down the one you stand at and face, or puts one up in front of you. Says whether anything changed.
function Walls.use(b: any, player: string, holds: number): boolean
    local x, y, z = Game.position(player)
    if x == nil or Game.in_vehicle(player) or Game.distance(x, y, 0, b.x, b.y, 0) > SEALS_WITHIN then
        return false
    end
    -- Where you look, and not where the body happens to point.
    local heading = looks(player)
    local fx, fy = -math.sin(heading), math.cos(heading)
    local eye_x, eye_y = Planks.aim(player, x, y, z, fx, fy) -- what is in the middle of the screen counts
    local i = faced(b, player, x, y, z, fx, fy)
    if i ~= nil then
        local wall = b.walls[i]
        do
            if Walls.bent(b, wall, holds) then
                Days.gain(b, "scrap", -1)
                wall.holds = holds
                Notices.say("Good as new")
                Host.log(string.format("holdout: you mend the panel, %d scrap left", b.stash.scrap))
                return true
            end
            if asked == nil or asked.wall ~= wall or Game.now > asked.till then
                asked = { wall = wall, till = Game.now + SURE_FOR }
                Notices.say(if wall.tin then "The gap is shut. Press again to take the panel down" else "Boarded up. Press again to take it down")
                return false
            end
            asked = nil
            table.remove(b.walls, i)
            hide_wall(wall)
            if wall.tin then
                local good = wall.holds >= 0.66 * holds
                if good then
                    Days.gain(b, "scrap", 1)
                end
                Notices.say(if good then "Taken down. The scrap metal is in the stash" else "Taken down. It is too bent to use again")
                return true
            end
            b.boards += 1
            Notices.say("Taken down. You have it back")
            return true
        end
    end
    local gate = if Yard.active(b) then at_gate(b, x, y, z, fx, fy) else nil
    if gate == nil and Yard.active(b) then
        return false
    end
    if gate ~= nil and Walls.tin(b) then
        if b.stash.scrap < 1 then
            Notices.say("No scrap metal left. Look for bags of it on your map")
            return false
        elseif not Yard.has(b, x, y, 0.75) then
            Notices.say("Step back from the gap first")
            return false
        end
        Days.gain(b, "scrap", -1)
        local wall: any = { x = gate.x, y = gate.y, z = z, holds = holds, planks = {}, heading = math.atan2(-gate.nx, gate.ny), gap = true, tin = true }
        show_wall(wall)
        table.insert(b.walls, wall)
        Events.fire("gain", "The gap is shut")
        Host.log(string.format("holdout: a panel is in the gap, %.1f m from you, %d scrap left", Game.distance(wall.x, wall.y, 0, x, y, 0), b.stash.scrap))
        return true
    end
    if b.boards < 1 then
        if b.stash.wood < 1 then
            Notices.say("No boards and no wood left. Look for bags of wood on your map")
            return false
        end
        b.stash.wood -= 1
        b.boards += Days.boards_in_wood(b)
        Notices.say(string.format("You sawed %d boards. %d wood left in the stash", b.boards, b.stash.wood))
    end
    -- The door you look at, then a window or anything else solid there, then the closest door. What it feels in the real world is
    -- not always right, so a second press puts one up where you look, whatever it feels.
    local from_x, from_y = x, y
    local facing, closest = gate, nil
    for _, o in if gate ~= nil then {} else Boards.openings(player) do
        if not boarded(b, o.x, o.y, z) then
            closest = closest or o
            facing = facing or (if (o.x - x) * fx + (o.y - y) * fy > 0.5 * o.away then o else nil)
        end
    end
    local seen, how = nil, "at an opening"
    if b.open then
        closest = nil -- a pillar or a parked car is no door
    elseif facing == nil then
        seen, how = something_there(player, eye_x, eye_y, z, heading)
    end
    local pick = facing or seen or closest
    if b.open and pick == nil then
        local kind, spot = Walls.look(b, player)
        pick = if kind == "door" then spot else nil
    end
    if pick ~= nil then
        how = if pick == seen then how else "at an opening"
        heading = math.atan2(-pick.nx, pick.ny)
    elseif b.open then
        Notices.say("Nothing to board up here")
        return false
    elseif Game.now > anyway_till then
        anyway_till = Game.now + SURE_FOR
        Host.log(string.format("holdout: no door found at %.1f %.1f %.1f, looking %.2f", x, y, z, heading))
        Notices.say("No door or window found here. Press again to put it up anyway")
        return false
    end
    anyway_till = 0
    -- Planks go where something is in the way first, and that can be a shelf in front of the door. So it asks from a few places
    -- before it makes any, because taking some down again can take others along.
    local fx2, fy2 = -math.sin(heading), math.cos(heading)
    local bx, by = Planks.opening(player, from_x, from_y, z, fx2, fy2)
    if gate ~= nil then
        bx, by, from_x, from_y = gate.x, gate.y, gate.x - fx2 * 1.1, gate.y - fy2 * 1.1
    elseif pick ~= nil then
        local best = math.huge
        for _, back in IN_FRONT do
            local ax, ay = pick.x - fx2 * back, pick.y - fy2 * back
            local ox, oy = Planks.opening(player, ax, ay, z, fx2, fy2)
            local off = Game.distance(ox, oy, 0, pick.x, pick.y, 0)
            if off < best - 0.02 then
                best, from_x, from_y, bx, by = off, ax, ay, ox, oy
            end
        end
    end
    if boarded(b, bx, by, z) then
        Notices.say("That one is boarded up already")
        return false
    end
    local Doors = require("@/core/joined_rare")("core/doors")
    Doors.none = gate ~= nil
    local planks, wx, wy = Planks.put_up(player, from_x, from_y, z, heading, gate)
    Doors.none = false
    local wall: any = { x = bx, y = by, z = z, holds = holds, planks = {}, heading = heading, gap = gate ~= nil or nil }
    if planks ~= nil then
        wall.x, wall.y = wx, wy
        for _, p in planks do
            table.insert(wall.planks, { model = p.object.model, turn = p.turn, x = p.x, y = p.y, z = p.z })
        end
        built[wall] = { planks = planks }
    else
        show_wall(wall)
    end
    b.boards -= 1
    table.insert(b.walls, wall)
    Events.fire("gain", "Boarded up")
    Host.log(string.format("holdout: a board is up %.1f m from you, %s, %.1f m from what was found, you at %.1f %.1f %.1f looking %.2f", Game.distance(wall.x, wall.y, 0, x, y, 0), how, if pick ~= nil then Game.distance(wall.x, wall.y, 0, pick.x, pick.y, 0) else 0, x, y, z, heading))
    return true
end

-- Zombies that come to a board on their way in have to get through it, and those that got in take the place apart.
-- Returns the names of what broke.
function Walls.batter(b: any, player: string, step: number): { string }
    local broke = {}
    local at_it: { [any]: number } = {}
    local inside = room_of(player) ~= 0
    local px, py = Game.position(player)
    if px == nil then
        return broke
    end
    local fenced = Yard.active(b)
    local in_yard = fenced and Yard.has(b, px, py)
    for _, zombie in Zombies.list do
        local x, y, z = nil, 0.0, 0.0
        if Game.exists(zombie.ped) and not Game.dead(zombie.ped) then
            x, y, z = Game.position(zombie.ped)
        end
        if x == nil then
            continue
        end
        local yours = Game.distance(x, y, 0, px, py, 0)
        local busy = false
        local kept_out = fenced and not Yard.has(b, x, y)
        for _, wall in b.walls do
            local off = Game.distance(x, y, z, wall.x, wall.y, wall.z)
            if (off <= STOPS_WITHIN and Game.distance(wall.x, wall.y, 0, px, py, 0) < yours) or (off <= OUTSIDE_WITHIN and inside and room_of(zombie.ped) == 0) or (off <= STOPS_WITHIN and in_yard and kept_out) then
                local before = at_it[wall] or 0
                local harm = if before >= AT_ONCE then 0 elseif before > 0 then step * ONE_MORE else step
                at_it[wall] = before + 1
                busy = true
                if Pounding.on() then
                    wall.up = built[wall]
                    Pounding.at(zombie, wall, harm, x, y)
                    break
                end
                Zombies.hold(zombie, HOLDS_THEM)
                wall.holds -= harm
                if Game.now >= (banged[zombie] or 0) then -- so that you see and hear that it is at it, and not just standing there
                    banged[zombie] = Game.now + BANGS_EVERY * (0.7 + 0.6 * math.random())
                    Host.play_at("@/assets/sounds/knock.wav", wall.x, wall.y, wall.z, 6, 40, 0.8)
                end
                if math.random() < 0.15 then
                    Puffs.add({ x = wall.x, y = wall.y, z = wall.z + 0.3, size = 0.6, thick = 0.6, color = Look.DUST })
                end
                break
            end
        end
        if busy or kept_out then
            continue
        end
        for _, room in b.rooms do
            if not room.broken and Game.distance(x, y, z, room.x, room.y, room.z) <= ROOM_WITHIN then
                wear[room] = (wear[room] or 0) + step
                if wear[room] >= ROOM_TAKES then
                    wear[room] = nil
                    room.broken = true
                    table.insert(broke, Days.about(room.kind).name)
                end
                break
            end
        end
    end
    for i = #b.walls, 1, -1 do
        if b.walls[i].holds <= 0 then
            local wall: any = table.remove(b.walls, i)
            hide_wall(wall)
            Notices.warn(if wall.tin then "They tore the panel out of the gap" else "They broke through a board")
        end
    end
    return broke
end

return Walls
end

parts["base/crew"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: the people of your base, as you see them there. A few of them stand about; at night they shoot at what comes
-- in, and zombies go for them too. How well they do comes from base/days.luau, and not from the game's own aim.

local Days = require("@/core/joined_base")("base/days")
local Events = require("@/core/joined_base")("core/events")
local Folk = require("@/core/joined_base")("base/folk")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Peace = require("@/core/joined_missions")("core/peace")
local Notices = require("@/core/joined_base")("ui/notices")
local Zombies = require("@/core/zombies")

local APPEARS, GOES = 35.0, 70.0 -- metres from the base
local TRY_EVERY = 6.0
local SHOOTS_EVERY = 1.6
local SEES = 28.0
local HARM = 30 -- health a shot takes
local BITES = 3 -- until one is hurt
local STRAYS = 4.0
local INSIDE_WITHIN = 6.0 -- metres from the middle, for a house that the game does not call an inside

local Crew = {}

Crew.on_hurt = nil :: ((any) -> ())?
Crew.on_lost = nil :: ((any) -> ())?

type Body = { p: any, ped: string, bites: number, next_shot: number, next_task: number, x: number, y: number, z: number, target: string? }
local bodies: { Body } = {}
local coming: { [any]: boolean } = {}
local next_try = 0.0
local game = 0
local spawner = Host.new_spawner()

local function remove(index: number)
    local body = table.remove(bodies, index) :: Body
    Zombies.remove_target(body.ped)
    Game.delete_ped(body.ped)
end

function Crew.clear()
    game += 1
    table.clear(coming)
    for i = #bodies, 1, -1 do
        remove(i)
    end
    spawner:cleanup("delete")
end

-- Somebody comes with you or is gone, so their body in the base goes too.
function Crew.drop(p: any)
    for i = #bodies, 1, -1 do
        if bodies[i].p == p then
            remove(i)
        end
    end
end

function Crew.has(ped: string): boolean
    for _, body in bodies do
        if body.ped == ped then
            return true
        end
    end
    return false
end

function Crew.count(): number
    return #bodies
end

local function bitten(body: Body)
    return function(z: any)
        z.target = nil
        body.bites += 1
        if body.bites < BITES then
            return
        end
        body.bites = 0
        Zombies.remove_target(body.ped)
        if body.p.hurt == 0 then
            body.p.hurt = 1
            if Crew.on_hurt ~= nil then
                Crew.on_hurt(body.p)
            end
        elseif Crew.on_lost ~= nil then
            Crew.on_lost(body.p)
        end
    end
end

-- Where the next one stands: at a room, where you stood when you placed it, or next to the stash.
local function place(b: any, number: number): (number, number, number)
    local room = b.rooms[number]
    if room ~= nil then
        return room.sx, room.sy, room.sz
    end
    return b.x + (number % 2) * 0.8 - 0.4, b.y + (number // 2) * 0.8 - 0.4, b.z
end

local function bring(b: any, p: any, number: number)
    local x, y, z = place(b, number)
    coming[p] = true
    local this_game = game
    spawner:spawn_async({ model = Folk.body(p).model, x = x, y = y, z = z, behavior = "none", loadout = Host.POLICE_WEAPONS, timeout_ms = 8000 }, function(ped: string?, problem: string?)
        if ped ~= nil then
            spawner:untrack(ped)
        end
        if this_game ~= game or coming[p] == nil then
            if ped ~= nil then
                Game.delete_ped(ped)
            end
            return
        end
        coming[p] = nil
        if ped == nil then
            Host.problem("somebody of the base could not appear: " .. tostring(problem))
            return
        end
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true) -- only our own bites count
        Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
        Game.call("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", ped, 0, false)
        Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, x, y, z, false, false, false, 0.0)
        Peace.keep(ped)
        Host.log(string.format("holdout: %s is in the base, at %.1f %.1f %.1f", p.name, x, y, z))
        table.insert(bodies, { p = p, ped = ped, bites = 0, next_shot = 0, next_task = 0, x = x, y = y, z = z, target = nil })
    end)
end

local function nearest(body: Body): any
    local best, best_away = nil, SEES
    for _, zombie in Zombies.list do
        if Game.exists(zombie.ped) and not Game.dead(zombie.ped) then
            local x, y, z = Game.position(zombie.ped)
            local away = if x ~= nil then Game.distance(x, y, z, body.x, body.y, body.z) else math.huge
            if away < best_away then
                best, best_away = zombie, away
            end
        end
    end
    return best
end

local function room_of(ped: string): number
    local room = Game.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped)
    return if type(room) == "number" then room else 0
end

-- A few times a second. `most` is how many of them to show, `with_you` is the one who is out with you.
function Crew.think(b: any, player: string, away: number, night: boolean, most: number, with_you: any)
    local room = room_of(player)
    if away > GOES then
        if #bodies > 0 then
            Crew.clear()
        end
        return
    end
    for i = #bodies, 1, -1 do
        local body = bodies[i]
        if table.find(b.people, body.p) == nil or body.p == with_you or not Game.exists(body.ped) then
            remove(i)
        end
    end
    -- A store has no floor to stand on until you are in it, so nobody appears there before.
    if away < APPEARS and (b.open or room ~= 0 or away < INSIDE_WITHIN) and Game.now >= next_try then
        next_try = Game.now + TRY_EVERY
        local many = #bodies
        for _ in coming do
            many += 1
        end
        for _, p in b.people do
            local there = coming[p] ~= nil
            for _, body in bodies do
                there = there or body.p == p
            end
            if not there and p ~= with_you and many < most then
                many += 1
                bring(b, p, many)
            end
        end
    end
    for _, body in table.clone(bodies) do
        local fights = night and Days.can_fight(body.p)
        if fights then
            Zombies.add_target(body.ped, bitten(body))
        else
            Zombies.remove_target(body.ped)
        end
        local zombie = if fights then nearest(body) else nil
        local punch = Days.punch(b, body.p)
        if zombie ~= nil and punch > 0 then
            if body.target ~= zombie.ped then
                body.target = zombie.ped
                Game.fight(body.ped, zombie.ped)
            end
            if Game.now >= body.next_shot then
                body.next_shot = Game.now + SHOOTS_EVERY * (0.8 + 0.4 * math.random())
                Zombies.stagger(zombie, false)
                Game.damage(zombie.ped, HARM * punch * (1 + if b.armed then Days.level(b, "tower") else 0), body.ped)
            end
        elseif Game.now >= body.next_task then
            body.next_task = Game.now + 4
            body.target = nil
            Game.call("TASK::CLEAR_PED_TASKS", "h,b->", body.ped, false)
            local x, y, z = Game.position(body.ped)
            if x == nil or Game.distance(x, y, z, body.x, body.y, body.z) > STRAYS or (room ~= 0 and room_of(body.ped) ~= room) then
                Host.log(string.format("holdout: %s was %.1f m from their place, and is put back", body.p.name, if x ~= nil then Game.distance(x, y, z, body.x, body.y, body.z) else -1))
                Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", body.ped, body.x, body.y, body.z, false, false, false, 0.0)
            end
            Game.call("TASK::TASK_STAND_STILL", "h,i32->", body.ped, -1)
        end
    end
end

Events.on("tick", function(step)
    spawner:tick(step)
end)
Events.on("ended", Crew.clear)
Events.on("unload", Crew.clear)
Events.on("calmed", function(ped: string)
    for _, body in bodies do
        if body.ped == ped then
            body.next_task, body.target = 0, nil -- back to what they were at
        end
    end
end)

return Crew
end

parts["base/places"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: where there is something to do around your base. Real stores first, because you can walk into them, and streets
-- when there are not enough of those.

local Game = require("@/core/joined_base")("core/game")
local Kept = require("@/core/joined_base")("base/kept")
local Spots = require("@/core/joined_2")("core/spots")
local Stores = require("@/core/joined_2")("core/stores")

local Places = {}

local LEAST, MOST = 120.0, 1100.0 -- metres from the base for supplies
local APART = 60.0
local BESIDE = 14.0 -- metres from the street
local LEVEL = 3.0 -- metres up or down that still belong to it

-- True when none of these is that close to it.
function Places.free(x: number, y: number, taken: { any }, apart: number?): boolean
    for _, one in taken do
        if Game.distance(x, y, 0, one.x, one.y, 0) < (apart or APART) then
            return false
        end
    end
    return true
end

function Places.stores(b: any, taken: { any }, most: number): { { any } }
    local near = {}
    for _, store in Stores :: any do
        local away = Game.distance(store[1], store[2], 0, b.x, b.y, 0)
        if away >= LEAST and away <= most and Places.free(store[1], store[2], taken) then
            table.insert(near, store)
        end
    end
    table.sort(near, function(p, q)
        return Game.distance(p[1], p[2], 0, b.x, b.y, 0) < Game.distance(q[1], q[2], 0, b.x, b.y, 0)
    end)
    return near
end

-- Next to a street and not on it, where people can walk. Bridges and ramps have no such place.
local function beside(x: number, y: number, z: number): (number?, number, number)
    for _ = 1, 4 do
        local ax, ay, az = Spots.around(x, y, z, BESIDE)
        if ax ~= nil and math.abs(az - z) < LEVEL and Game.call("PATH::IS_POINT_ON_ROAD", "v3->b", ax, ay, az) ~= true then
            return ax, ay, az
        end
    end
    return nil, 0, 0
end

-- A street about so far from the base with nothing else close to it.
function Places.street(b: any, taken: { any }, from: number, to: number): { x: number, y: number, z: number }?
    local spare = nil
    for _ = 1, 6 do
        local x, y, z, _, fast = Spots.street_away(b.x, b.y, b.z, from + math.random() * (to - from))
        if x ~= nil and Places.free(x, y, taken) and Game.distance(x, y, 0, b.x, b.y, 0) > from * 0.4 then
            local ax, ay, az = beside(x, y, z)
            if ax ~= nil and not fast then
                return { x = ax, y = ay, z = az }
            elseif spare == nil or not fast then
                spare = { x = x, y = y, z = z }
            end
        end
    end
    return spare
end

-- What you have the least of comes up most.
function Places.good(b: any): string
    local list, all = {}, 0.0
    for _, good in Kept.goods(b) do
        local weight = 1 / (1.5 + b.stash[good])
        all += weight
        table.insert(list, { good, weight })
    end
    local at = math.random() * all
    for _, one in list :: { any } do
        at -= one[2]
        if at <= 0 then
            return one[1]
        end
    end
    return "food"
end

-- A spot with supplies: a store when `number` is even and there is one, else a street.
function Places.supplies(b: any, taken: { any }, number: number): any
    local spot: any = nil
    if number % 2 == 0 then
        local near = Places.stores(b, taken, MOST)
        local store = near[math.random(math.max(1, math.min(4, #near)))]
        if store ~= nil then
            spot = { x = store[1], y = store[2], z = store[3], name = store[4] }
        end
    end
    spot = spot or Places.street(b, taken, 160, 480)
    if spot == nil then
        return nil
    end
    spot.good = Places.good(b)
    return spot
end

return Places
end

parts["base/fire"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: fires that burn, in your base and wherever you light one. They give light, zombies that walk into one get hurt, and
-- you get your health back next to one while nobody is after you. When the game gives no flames, there is glow and smoke.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Zombies = require("@/core/zombies")

local EFFECTS_IN, FLAME = "core", "ent_amb_fire_torch"
local SEEN_FROM, GOES = 70.0, 90.0 -- metres
local SMOKE_EVERY, SMOKE_FASTER = 0.9, 0.18 -- seconds; the second one without the game's flames
local BURNS_EVERY, HARM = 0.5, 12.0 -- seconds, and health each time
local WARM_WITHIN, ALONE_WITHIN = 3.5, 14.0 -- metres
local FAILS = 3

type Burning = { x: number, y: number, z: number, big: number, handle: number?, till: number }

local Fire = {}

local fires: { [any]: Burning } = {}
local no_flames, in_vain, told = false, 0, false
local next_smoke, next_burn = 0.0, 0.0

local ends: { { x: number, y: number, z: number, till: number } } = {} -- where one went out a moment ago
local ENDS_FOR, ENDS_WIDE = 2.0, 1.6 -- seconds, and metres

local function flames_off(f: Burning)
    if f.handle ~= nil then
        Game.call("GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32,b->", f.handle, false)
        f.handle = nil
    end
end

local function flames_on(f: Burning)
    if no_flames or f.handle ~= nil then
        return
    elseif Game.call("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "u32->b", Host.hash(EFFECTS_IN)) ~= true then
        Game.call("STREAMING::REQUEST_NAMED_PTFX_ASSET", "u32->", Host.hash(EFFECTS_IN))
        return
    end
    Game.call("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", Host.hash(EFFECTS_IN))
    local new = Game.call("GRAPHICS::_START_PTFX_LOOPED_AT_COORD", "u32,v3,v3,f32,b,b,b,b,i32->i32", Host.hash(FLAME), f.x, f.y, f.z + 0.15, 0.0, 0.0, 0.0, 1.2 + 0.6 * f.big, false, false, false, false, 0)
    if type(new) == "number" and new > 0 then
        f.handle = new
        if not told then
            told = true
            Host.log(string.format("holdout: a fire burns, number %d", new))
        end
        return
    end
    in_vain += 1
    no_flames = new == nil or in_vain >= FAILS
    if no_flames then
        Host.log("holdout: the game gives no flames for a fire, so it gets glow and smoke")
    end
end

-- `key` is anything that stands for this fire. `big` is 1 or 2, and `seconds` how long it burns, or nil for until it is put out.
function Fire.light(key: any, x: number, y: number, z: number, big: number, seconds: number?)
    local f = fires[key]
    if f ~= nil and f.big == big and Game.distance(f.x, f.y, f.z, x, y, z) < 0.1 then
        f.till = if seconds ~= nil then Game.now + seconds else math.huge
        return
    end
    Fire.out(key)
    fires[key] = { x = x, y = y, z = z, big = big, handle = nil, till = if seconds ~= nil then Game.now + seconds else math.huge }
end

function Fire.out(key: any)
    if fires[key] ~= nil then
        local f = fires[key]
        flames_off(f)
        fires[key] = nil
        table.insert(ends, { x = f.x, y = f.y, z = f.z, till = Game.now + ENDS_FOR })
    end
end

-- Puts out what belongs to a room that is no longer there.
function Fire.only(rooms: { any })
    for key in table.clone(fires) do
        if type(key) == "table" and table.find(rooms, key) == nil then
            Fire.out(key)
        end
    end
end

Events.on("tick", function()
    for i = #ends, 1, -1 do
        local e = ends[i]
        local again = false
        for _, f in fires do
            again = again or Game.distance(e.x, e.y, e.z, f.x, f.y, f.z) < 2 * ENDS_WIDE
        end
        if not again then
            Game.call("GRAPHICS::REMOVE_PARTICLE_FX_IN_RANGE", "v3,f32->", e.x, e.y, e.z + 0.3, ENDS_WIDE)
        end
        if again or Game.now >= e.till then
            table.remove(ends, i)
        end
    end
end)

function Fire.burns(key: any): boolean
    return fires[key] ~= nil
end

function Fire.clear()
    for key in table.clone(fires) do
        Fire.out(key)
    end
end

-- Whether you sit at one with nobody after you.
function Fire.warms(x: number, y: number, z: number): boolean
    for _, f in fires do
        if Game.distance(x, y, z, f.x, f.y, f.z) <= WARM_WITHIN then
            for _, zombie in Zombies.list do
                local zx, zy, zz = nil, 0.0, 0.0
                if Game.exists(zombie.ped) and not Game.dead(zombie.ped) then
                    zx, zy, zz = Game.position(zombie.ped)
                end
                if zx ~= nil and Game.distance(x, y, z, zx, zy, zz) <= ALONE_WITHIN then
                    return false
                end
            end
            return true
        end
    end
    return false
end

local function burn(player: string)
    for _, zombie in table.clone(Zombies.list) do
        local x, y, z = nil, 0.0, 0.0
        if Game.exists(zombie.ped) and not Game.dead(zombie.ped) then
            x, y, z = Game.position(zombie.ped)
        end
        if x == nil then
            continue
        end
        for _, f in fires do
            if Game.distance(x, y, z, f.x, f.y, f.z) <= 1.2 + 0.5 * f.big then
                Zombies.stagger(zombie, false)
                Hits.splash(zombie, HARM * f.big, player)
                break
            end
        end
    end
end

-- Every frame.
function Fire.tick(player: string)
    if next(fires) == nil then
        return
    end
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local smoke = Game.now >= next_smoke
    if smoke then
        next_smoke = Game.now + (if no_flames then SMOKE_FASTER else SMOKE_EVERY)
    end
    for key, f in table.clone(fires) do
        local away = Game.distance(x, y, z, f.x, f.y, f.z)
        if Game.now >= f.till then
            Fire.out(key)
        elseif away > GOES then
            flames_off(f)
        elseif away <= SEEN_FROM then
            flames_on(f)
            Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", f.x, f.y, f.z + 0.9, 255, 130, 40, 6.0 + 3.0 * f.big, 6.0 + 1.5 * math.sin(Game.now * 9) + math.sin(Game.now * 23))
            if smoke then
                Puffs.add({ x = f.x, y = f.y, z = f.z + 0.4, vz = 0.9, life = 1.6, size = 0.4 + 0.15 * f.big, thick = 0.4, color = if no_flames then Look.FIRE else Look.DUST })
            end
        end
    end
    if Game.now >= next_burn then
        next_burn = Game.now + BURNS_EVERY
        burn(player)
    end
end

Events.on("ended", Fire.clear)
Events.on("unload", Fire.clear)

return Fire
end

parts["base/rv"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: the RV itself, for a base on wheels. This knows where it is and keeps one in the world while you are near; what it
-- means for the base is in modes/holdout.luau. Where it stands is kept with the base, as vx, vy, vz and vh.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Vehicles = require("@/core/joined_rare")("core/vehicles")

local MODELS = { "journey", "boxville", "taco" } -- the first one that this game has
local APPEARS, FAR = 90.0, 220.0 -- metres
local FOUND_WITHIN, LOOKS_WITHIN = 5.0, 9.0 -- seconds, metres
local LOST_WITHIN = 40.0 -- metres around its place in which one that rolled away is looked for
local TRY_EVERY = 3.0
local TRIES = 6
local WAITS_FOR_YOU = 2 -- times that it waits for its own place to be free, with the camp up, before it takes one close by
local BROKEN_FOR = 3.0 -- seconds, so that one odd answer does not count

local Rv = {}

local vehicle: string? = nil
local model: string? = nil
local asked_at: number? = nil
local next_try, tries = 0.0, 0
local broken_since: number? = nil
local in_the_way = 0
local sheltered: string? = nil -- you, while nobody can pull you out
local put_at: any = nil -- where the one that was asked for came to stand, when something was in the way

local function the_model(): string?
    for _, name in MODELS do
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(name)) == true then
            return name
        end
    end
    return nil
end

function Rv.model(): string?
    return model
end

function Rv.in_water(): boolean
    return vehicle ~= nil and Game.exists(vehicle) and Game.call("ENTITY::IS_ENTITY_IN_WATER", "h->b", vehicle) == true
end

function Rv.handle(): string?
    return vehicle
end

function Rv.exists(): boolean
    return vehicle ~= nil and Game.exists(vehicle)
end

-- Whether you sit in it.
function Rv.inside(player: string): boolean
    return vehicle ~= nil and Game.in_vehicle(player) and Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) == vehicle
end

-- Where it is now and the way it points, in radians, or nil while there is none in the world.
function Rv.where(): (number?, number, number, number)
    if vehicle == nil or not Game.exists(vehicle) then
        return nil, 0, 0, 0
    end
    local x, y, z = Game.position(vehicle)
    return x, y, z, Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", vehicle) or 0.0
end

-- One that was made and was not where it should be. The game keeps places for only 400 such things, so none may be forgotten.
local function lost(): string?
    local by = put_at
    local found = if by ~= nil and model ~= nil then Vehicles.find(model, by.x, by.y, by.z, LOST_WITHIN) else nil
    return if found ~= nil and Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", found) == true then found else nil
end

local function let_go(delete: boolean)
    if vehicle == nil and asked_at ~= nil then
        vehicle = lost()
    end
    if vehicle ~= nil and Game.exists(vehicle) then
        if delete then
            local out = buffer.create(16)
            buffer.writestring(out, 0, vehicle, 16)
            Game.gone[vehicle] = true
            Game.call("VEHICLE::DELETE_VEHICLE", "buf->", out)
        else
            Game.release(vehicle)
        end
    end
    vehicle, asked_at, put_at, broken_since, tries, next_try, in_the_way = nil, nil, nil, nil, 0, 0, 0
    if sheltered ~= nil then
        Rv.shelter(sheltered)
    end
end

local STAYS_IN = 215 -- the game's number for a ped nobody can pull out of a vehicle
local got_in: number? = nil

-- For a few seconds after you got in nobody pulls you out, so that you get it going. A few times a second.
function Rv.shelter(player: string)
    got_in = if Rv.inside(player) then got_in or Game.now else nil
    local peace = require("@/core/joined_base")("core/settings").values.holdout_rv_peace
    local now = if got_in ~= nil and Game.now - got_in < peace then player else nil
    if now == sheltered then
        return
    end
    local ped = now or sheltered :: string
    sheltered = now
    require("@/core/joined_extras_2")("core/grab").sheltered = now
    if Game.exists(ped) then
        Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, STAYS_IN, now ~= nil)
        Game.call("PED::_SET_PED_CAN_BE_PULLED_OUT_OF_VEHICLE", "h,b->", ped, now == nil)
    end
    Host.log(if now ~= nil then string.format("holdout: you are in the RV, and nobody pulls you out for %d s", peace) else "holdout: the peace in the RV is over")
end

-- With you in it, it stays in the world and is only not ours any more.
function Rv.remove(player: string?)
    let_go(not (player ~= nil and Rv.inside(player)))
end

-- A wreck stays where it is.
function Rv.abandon()
    let_go(false)
end

function Rv.fix(): boolean
    if not Rv.exists() then
        return false
    end
    Game.call("VEHICLE::SET_VEHICLE_FIXED", "h->", vehicle)
    Game.call("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", vehicle, 1000.0)
    broken_since = nil
    return true
end

-- Burnt out or beyond driving, and not just for a moment.
function Rv.is_wreck(): boolean
    if not Rv.exists() then
        broken_since = nil
        return false
    end
    if Game.dead(vehicle :: string) or Game.call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", vehicle, false, false) == false then
        broken_since = broken_since or Game.now
        return Game.now - (broken_since :: number) >= BROKEN_FOR
    end
    broken_since = nil
    return false
end

-- A few times a second: puts it where the base says it stands, once you are near and it is not there.
function Rv.think(b: any, x: number, y: number)
    local away = Game.distance(x, y, 0, b.vx, b.vy, 0)
    if vehicle ~= nil then
        if not Game.exists(vehicle) then
            Host.log("holdout: the game took the RV away")
            vehicle, broken_since = nil, nil
        elseif away > FAR then
            let_go(true) -- it is made again when you come back
        end
        return
    elseif away > APPEARS or Game.now < next_try or tries >= TRIES then
        return
    end
    if asked_at == nil then
        model = model or the_model()
        if model == nil then
            tries = TRIES
            Host.problem("holdout: this game has no RV")
            return
        end
        asked_at, put_at = Game.now, nil
        tries += 1
        Vehicles.create(model, b.vx, b.vy, b.vz + 0.5, math.atan2(math.sin(b.vh), math.cos(b.vh)), function(made, now)
            asked_at = Game.now
            if made and now ~= nil then
                put_at = { x = now.x, y = now.y, z = now.z - 0.5 }
            elseif not made then
                asked_at, next_try = nil, Game.now + TRY_EVERY
                if now ~= nil and now.blocked then
                    tries -= 1 -- the way gets free again
                    in_the_way += 1
                    if in_the_way == 1 and not b.road then
                        require("@/core/joined_base")("ui/notices").say("Something is in the way of your RV. Step back a little")
                    end
                end
            end
        end, { within = if b.road or in_the_way >= WAITS_FOR_YOU then 24 else 0, clear = true, must = false })
        return
    end
    local by = put_at or { x = b.vx, y = b.vy, z = b.vz }
    local found = Vehicles.find(model :: string, by.x, by.y, by.z, LOOKS_WITHIN)
    local late = Game.now - (asked_at :: number) > FOUND_WITHIN + 25
    if found == nil and late then
        found = lost()
        if found ~= nil then
            Host.log("holdout: the RV was not at its place, but close by")
        end
    end
    if found ~= nil then
        vehicle, asked_at, tries, in_the_way = found, nil, 0, 0
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", found, true, true)
        Game.call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", found, true, 0, true)
        Host.log(string.format("holdout: the RV stands at %.0f %.0f %.0f, a %s", by.x, by.y, by.z, model :: string))
    elseif late then
        asked_at, next_try = nil, Game.now + TRY_EVERY
    end
end

return Rv
end

parts["base/yard"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: the yard of a camp with the RV. A fence runs from one end of the RV around to the other, on the side of its door,
-- with one gap that is boarded up like a door. The stash, the rooms and your people are inside, and you get in and out of the
-- RV there. Past the ends of the RV a wide one goes on in line with its side. Kept with the base: `ys` is how far, `yard` how deep
-- it is, below 0 on the left and above on the right, 0 for none; `yw` and
-- `yl` are half of the RV's width and length.
--
-- A place in it is given by two numbers: metres from the middle of the RV out into the yard, and metres toward its front.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Objects = require("@/core/joined_2")("core/objects")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")

-- The first that this game has and that is the size of a fence, best looking first.
local MODELS = {
    "prop_am_fence_metal_scrap_01a", "prop_am_fence_metal_scrap_01b", "prop_am_fence_metal_construction_01a", "prop_am_fence_metal_construction_01b",
    "prop_am_fence_metal_corg_01a", "prop_am_fence_metal_corg_01b", "prop_am_fence_metal_corg_02a", "prop_am_fence_metal_mesh_01a", "prop_am_fence_metal_mesh_01b",
    "prop_am_fence_chainlink_01a", "prop_am_fence_chainlink_02a", "prop_am_fence_chainlink_04a", "prop_am_fence_chainlink_08a", "prop_am_fence_chainlink_09a", "prop_am_fence_bamboo_01a",
}
local LONG, TALL, THIN = { 1.7, 4.6 }, { 1.4, 3.0 }, 0.8 -- metres
local GIVES_UP = 15.0 -- seconds after which it does without the models that have not come
local GAP = 1.7 -- metres
-- How deep it is from the side of the RV and how far it goes past each of its ends, in metres. Without room for the picked size
-- there is no camp, and none of another size. Small is as it always was: a little less deep where it must be.
local SIZES = { Wide = { { 9, 3.5 } }, Medium = { { 7.5, 2 } }, Small = { { 6, 0 }, { 5, 0 } } }
local TREES, TRUNK = 256, 2.2 -- what grows, and how high above the ground it is looked for: over the bushes
local ALONG = 0.6 -- metres of the RV's side that the fence overlaps where it goes on past it
local WIDE, FAR_END = 1.3, 3.9 -- half of an RV, when the game does not say
local BACK_IN = 0.35 -- metres that the fence begins from the ends of the RV
local FIND_FOR, FOUND_WITHIN = 5.0, 0.7
local LOOKS_EVERY = 1.0
local AGAIN = 3 -- times one that is gone is made again
local AT_GATE = 2.0 -- metres
local MINDS_WITHIN = 25.0 -- metres from its middle at which they look for the gate
local WALKS_EVERY, KEEPS = 1.2, 0.8 -- seconds
local LOST_AFTER = 15.0 -- seconds

local LEANS = { 0, math.rad(5), math.rad(14) } -- into the yard, whole, bent and nearly down
local SAGS = { 0, math.rad(2.5), math.rad(7) } -- to one side
local COMES_IN = 0.06 -- metres further in with each step; less than 3 cm and friends in a co-op game are not told

type Fence = { model: string, long: number, thin: number, turned: boolean, low: number, mx: number, my: number }
type Piece = { turn: { number }?, stage: number?, object: Objects.Object?, x: number, y: number, z: number, heading: number, a: number, l: number, looked: number, again: number }

local Yard = {}

Yard.you_in = false -- you are inside the RV, on foot

local fence: Fence? = nil
local asked_at: number? = nil
local given_up = false
local pieces: { Piece } = {}
local panels: { [any]: Piece } = {} -- by wall: what closes the gap
local taken: { [string]: boolean } = {}
local shown_for: string? = nil
local outside: { [any]: { number } } = setmetatable({}, { __mode = "k" }) :: any -- by zombie: where it last was outside of the fence
local inside: { [any]: boolean } = setmetatable({}, { __mode = "k" }) :: any -- those that got in by the gap
local walk: { [any]: number } = setmetatable({}, { __mode = "k" }) :: any
local wants: { [any]: number } = setmetatable({}, { __mode = "k" }) :: any -- by zombie: since when it looks for the gap
local thrown = 0
local guarded_at = -math.huge

local function size_of(model: string): ({ number }?, { number }?)
    local low, high = buffer.create(16), buffer.create(16)
    Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", Host.model_hash(model), low, high)
    local a, b = {}, {}
    for i = 1, 3 do
        a[i], b[i] = buffer.readf32(low, i * 4 - 4), buffer.readf32(high, i * 4 - 4)
    end
    return a, b
end

-- Whether there is something to build a fence of. Asks for it early, as its size is only known once it is loaded; nil while
-- that is not known yet.
function Yard.ready(): boolean?
    if fence ~= nil then
        return true
    elseif given_up then
        return false
    end
    local first = asked_at == nil
    asked_at = asked_at or Game.now
    local late = Game.now - (asked_at :: number) > GIVES_UP
    for _, model in MODELS do
        local hash = Host.model_hash(model)
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", hash) ~= true then
            continue
        elseif Game.call("STREAMING::HAS_MODEL_LOADED", "u64->b", hash) ~= true then
            if first then
                Game.call("STREAMING::REQUEST_MODEL", "u64->", hash)
            end
            if not late then
                return nil
            end
            continue
        end
        local a, b = size_of(model)
        local dx, dy, dz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
        local long, thin = math.max(dx, dy), math.min(dx, dy)
        if long >= LONG[1] and long <= LONG[2] and dz >= TALL[1] and dz <= TALL[2] and thin <= THIN then
            fence = { model = model, long = long, thin = thin, turned = dy > dx, low = a[3], mx = (a[1] + b[1]) / 2, my = (a[2] + b[2]) / 2 }
            Host.log(string.format("holdout: the yard's fence is %s, %.2f m long, %.2f m high and %.2f m thick, its zero at %.2f %.2f %.2f", model, long, dz, thin, -a[1], -a[2], -a[3]))
            break
        end
    end
    if fence == nil then
        given_up = true
        Host.log("holdout: this game has no fence that fits, so the RV gets no yard")
    end
    Yard.let_go()
    return fence ~= nil
end

-- The ones that were only asked for to know their size.
function Yard.let_go()
    for _, model in MODELS do
        if fence == nil or model ~= fence.model then
            Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Host.model_hash(model))
        end
    end
end

function Yard.active(b: any): boolean
    return b ~= nil and b.rv == true and not b.road and (b.yard or 0) ~= 0
end

local function side(b: any): number
    return if b.yard < 0 then -1 else 1
end

-- From the world to the yard's own two numbers, and back.
local function from(b: any, x: number, y: number): (number, number)
    local dx, dy = x - b.vx, y - b.vy
    local c, s = math.cos(b.vh), math.sin(b.vh)
    return (dx * c + dy * s) * side(b), dy * c - dx * s
end

function Yard.at(b: any, a: number, l: number): (number, number)
    local c, s = math.cos(b.vh), math.sin(b.vh)
    local aside = a * side(b)
    return b.vx + aside * c - l * s, b.vy + aside * s + l * c
end

local function edge(b: any): number
    return b.yw + math.abs(b.yard)
end

local function half(b: any): number
    return b.yl - BACK_IN + (b.ys or 0)
end
Yard.half = half

-- Whether a place is inside of the fence, `by` metres or more.
function Yard.has(b: any, x: number, y: number, by: number?): boolean
    local a, l = from(b, x, y)
    local off = by or 0
    return a > b.yw - 0.3 + off and a < edge(b) - off and math.abs(l) < half(b) - off
end

-- Metres from the fence for somebody outside of it.
function Yard.off(b: any, x: number, y: number): number
    local a, l = from(b, x, y)
    local da, dl = math.max(a - edge(b), b.yw - a, 0), math.max(math.abs(l) - half(b), 0)
    return math.sqrt(da * da + dl * dl)
end

-- The gap: its middle, and the way out through it.
function Yard.gate(b: any): any
    local x, y = Yard.at(b, edge(b), 0)
    local ox, oy = Yard.at(b, edge(b) + 1, 0)
    return { x = x, y = y, nx = ox - x, ny = oy - y, gate = true }
end

function Yard.closed(b: any): boolean
    local gate = Yard.gate(b)
    for _, wall in b.walls do
        if Game.distance(wall.x, wall.y, 0, gate.x, gate.y, 0) < 1.0 then
            return true
        end
    end
    return false
end

-- Where you step out of the RV, a step from its door, or with `out` in front of the gap.
function Yard.door(b: any, out: boolean?): (number, number)
    if out then
        return Yard.at(b, edge(b) + 1.6, 0)
    end
    return Yard.at(b, b.yw + 0.9, math.min(1.6, half(b) - 1))
end

function Yard.middle(b: any): (number, number)
    return Yard.at(b, (b.yw + edge(b)) / 2 + 0.3, 0)
end

local function ground(x: number, y: number, z: number): number?
    local floor = Spots.under(x, y, z + 1.2)
    return if floor ~= nil and math.abs(floor - z) < 2.5 then floor else nil
end

-- Whether there is traffic: a parking lot or a driveway is a road to the game too, but none of its streets goes through there.
local LANES, STREET_WITHIN = 10.0, 60.0 -- metres from the middle of a street, and how far off its closest point may be
function Yard.in_traffic(x: number, y: number, z: number): boolean
    if Game.call("PATH::IS_POINT_ON_ROAD", "v3->b", x, y, z) ~= true then
        return false
    end
    local out, heading = buffer.create(16), buffer.create(16)
    if Game.call("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING", "v3,buf,buf,i32->b", x, y, z, out, heading, 0) ~= true then
        return true
    end
    local dx, dy, way = x - buffer.readf32(out, 0), y - buffer.readf32(out, 4), buffer.readf32(heading, 0)
    return dx * dx + dy * dy < STREET_WITHIN ^ 2 and math.abs(dx * math.cos(way) + dy * math.sin(way)) < LANES
end

local STREET, UNEVEN, SOLID = "a street is too close", "the ground is not level", "something solid is in the way"
local TREE = "a tree is in the way"
local STANDS_IN_WAY = 1 + 2 + 16 -- the city, vehicles and things; no people and no bushes
Yard.why = SOLID -- why the last one had no room

-- Half of the RV's width and length.
local function rv_size(model: string?): (number, number)
    if model ~= nil then
        local low, high = size_of(model)
        local w, h = (high[1] - low[1]) / 2, (high[2] - low[2]) / 2
        if w >= 0.9 and w <= 1.8 and h >= 2.6 and h <= 6 then
            return w, h
        end
    end
    return WIDE, FAR_END
end

-- Why there is no room for this one, or nil when there is.
local function in_its_way(trial: any, floor: number): string?
    local out, ends = edge(trial), half(trial)
    local places = { -ends, 0, ends }
    local rows = { trial.yw + 0.8, trial.yw + math.abs(trial.yard) / 2, out }
    if trial.ys > 0 then -- closer together than a car is long
        places = { -ends, -ends * 2 / 3, -ends / 3, 0, ends / 3, ends * 2 / 3, ends }
        rows = { rows[1], (rows[1] * 2 + rows[2]) / 3, (rows[1] + rows[2] * 2) / 3, rows[2], (rows[2] * 2 + out) / 3, (rows[2] + out * 2) / 3, out }
    end
    local at: { { { number } } } = {}
    for i, a in rows do
        at[i] = {}
        for k, l in places do
            local x, y = Yard.at(trial, a, l)
            local here = ground(x, y, floor)
            if here == nil or math.abs(here - floor) > 0.85 then
                return UNEVEN
            elseif Yard.in_traffic(x, y, here) then
                return STREET
            end
            at[i][k] = { x, y, here + 0.8 }
        end
    end
    local function shut(p: { number }, q: { number }): boolean
        return Spots.between(p[1], p[2], p[3], q[1], q[2], q[3], STANDS_IN_WAY) ~= nil
    end
    for k = 1, #places do
        for i = 1, #rows do
            if (k > 1 and shut(at[i][k - 1], at[i][k])) or (i > 1 and shut(at[i - 1][k], at[i][k])) then
                return SOLID
            end
        end
    end
    -- Where the fence goes there can't be a tree either.
    local up = TRUNK - 0.8
    local function tree(p: { number }, q: { number }): boolean
        return Spots.between(p[1], p[2], p[3] + up, q[1], q[2], q[3] + up, TREES) ~= nil
    end
    local last = #rows
    for k = 2, #places do
        if tree(at[last][k - 1], at[last][k]) then
            return TREE
        end
    end
    for i = 2, last do
        if tree(at[i - 1][1], at[i][1]) or tree(at[i - 1][#places], at[i][#places]) then
            return TREE
        end
    end
    return nil
end

-- How deep a yard fits next to the RV at its place, on this side, 1 or -1, or else on the other one, and half of the RV's width
-- and length, and how far it goes past the ends. 0 when there is no room, and `why` says what is wrong with the side that was
-- asked for.
function Yard.fits(b: any, way: number, model: string?): (number, number, number, number)
    local wide, long = rv_size(model)
    local floor = ground(b.vx, b.vy, b.vz)
    if floor == nil then
        Yard.why = UNEVEN
        return 0, wide, long, 0
    end
    local trial: any = { vx = b.vx, vy = b.vy, vh = b.vh, yw = wide, yl = long, ys = 0 }
    local why: string? = nil
    local sizes = SIZES[require("@/core/joined_base")("core/settings").values.holdout_yard_size] or SIZES.Wide
    for _, side in { way, -way } do
        for _, size in sizes do
            trial.yard, trial.ys = size[1] * side, size[2]
            local wrong = in_its_way(trial, floor)
            if wrong == nil then
                return trial.yard, wide, long, trial.ys
            end
            why = why or wrong
        end
    end
    Yard.why = why or SOLID
    return 0, wide, long, 0
end

-- Whether a room may stand there: inside, and not on the way from the gap to the RV's door.
function Yard.free(b: any, x: number, y: number): boolean
    local a, l = from(b, x, y)
    return Yard.has(b, x, y, 0.7) and math.abs(l) > 1.2 and not (l > 0 and a < b.yw + 2)
end

-- The same for furniture, which may stand closer.
function Yard.spare(b: any, x: number, y: number, by: number): boolean
    local a, l = from(b, x, y)
    return math.abs(l) > 0.7 + by and not (l > 0 and l < 2 + by and a < b.yw + 1 + by)
end

-- The stash and the rooms go where there is a place for them inside. What stands well already stays.
-- `floor` is how high you stand there.
function Yard.arrange(b: any, floor: number)
    local out, ends = edge(b), half(b)
    local function put(a: number, l: number): (number, number, number)
        local x, y = Yard.at(b, a, l)
        return x, y, ground(x, y, floor - 1) or floor
    end
    b.sx, b.sy = put(b.yw + 0.9, -(b.yl - BACK_IN - 0.8)) -- next to the RV, however wide it is
    b.sz = floor
    b.x, b.y = Yard.middle(b)
    b.z = floor
    local slots = { { out - 1.1, ends - 1.1 }, { out - 1.1, -(ends - 1.0) }, { b.yw + 2.9, -(ends - 0.9) }, { out - 2.6, ends - 1.0 }, { out - 1.0, 1.4 }, { out - 1.0, -1.4 } }
    local rooms = table.clone(b.rooms)
    table.sort(rooms, function(p, q)
        return (if p.kind == "fire" then 0 else 1) < (if q.kind == "fire" then 0 else 1)
    end)
    local stand = { { b.sx, b.sy } }
    local function clear(x: number, y: number): boolean
        for _, one in stand do
            if Game.distance(x, y, 0, one[1], one[2], 0) < 1.3 then
                return false
            end
        end
        return true
    end
    for _, room in rooms do
        local fire = room.kind == "fire"
        local a = from(b, room.x, room.y)
        if not (Yard.free(b, room.x, room.y) and clear(room.x, room.y) and (not fire or a > b.yw + 2.6)) then
            for _, slot in slots do
                local x, y, z = put(slot[1], slot[2])
                if clear(x, y) then
                    room.x, room.y, room.z = x, y, z
                    break
                end
            end
        end
        table.insert(stand, { room.x, room.y })
        -- Whoever stays there stands on the side of the yard's middle.
        local dx, dy = b.x - room.x, b.y - room.y
        local off = math.max(math.sqrt(dx * dx + dy * dy), 0.1)
        room.sx, room.sy, room.sz = room.x + dx / off * 1.1, room.y + dy / off * 1.1, floor
    end
end

local function plan(b: any): { Piece }
    local f = fence :: Fence
    local list: { Piece } = {}
    local dx, dy = Yard.at(b, 0, 1)
    dx, dy = dx - b.vx, dy - b.vy -- toward the front of the RV
    local ox, oy = Yard.at(b, 1, 0)
    ox, oy = ox - b.vx, oy - b.vy -- out into the yard
    -- As many as it takes from one place on, side by side or a bit over each other.
    local function run(a: number, l: number, to_a: number, to_l: number, long: number)
        local many = math.max(1, math.ceil(long / f.long - 0.03))
        local step = if many > 1 then (long - f.long) / (many - 1) else 0
        local wx, wy = dx * to_l + ox * to_a, dy * to_l + oy * to_a
        for i = 1, many do
            local far = f.long / 2 + step * (i - 1)
            local pa, pl = a + to_a * far, l + to_l * far
            local x, y = Yard.at(b, pa, pl)
            local heading = if f.turned then math.atan2(-wx, wy) else math.atan2(wy, wx)
            local c, s = math.cos(heading), math.sin(heading)
            local floor = ground(x, y, b.z - 1) or b.z - 1
            table.insert(list, { object = nil, x = x - f.mx * c + f.my * s, y = y - f.mx * s - f.my * c, z = floor - f.low, heading = heading, a = pa, l = pl, looked = 0, again = 0 })
        end
    end
    local out, ends = edge(b), half(b)
    for _, way in { 1, -1 } do
        run(out, way * GAP / 2, 0, way, ends - GAP / 2)
        if (b.ys or 0) > 0 then -- on from the end of the RV, in line with its side
            run(b.yw - 0.1, way * (b.yl - ALONG), 0, way, ends - b.yl + ALONG)
        end
        run(b.yw, way * ends, 1, 0, out - b.yw)
    end
    return list
end

local function put_away(piece: Piece)
    local object = piece.object
    if object ~= nil then
        object.handle = object.handle or Objects.find(object, FOUND_WITHIN)
        if object.handle ~= nil then
            taken[object.handle] = nil
            Objects.remove(object)
        end
    end
end

function Yard.hide()
    for _, piece in pieces do
        put_away(piece)
    end
    for _, piece in panels do
        put_away(piece)
    end
    table.clear(panels)
    table.clear(pieces)
    table.clear(taken)
    shown_for = nil
end

local function set_up(piece: Piece, handle: string)
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", handle, piece.x, piece.y, piece.z, false, false, false, 0.0)
    Game.call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", handle, if piece.turn ~= nil then piece.turn[1] else 0, if piece.turn ~= nil then piece.turn[2] else 0, piece.heading, 2, true)
    Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", handle, true)
end

-- Finds it once it has appeared, and keeps it where it belongs.
local function look_after(piece: Piece)
    local object = piece.object :: Objects.Object
    if object.handle == nil then
        if Game.now - object.since < FIND_FOR then
            local handle = Objects.find(object, FOUND_WITHIN)
            if handle ~= nil and not taken[handle] then
                local x, y = Game.position(handle)
                if x ~= nil and Game.distance(x, y, 0, piece.x, piece.y, 0) <= FOUND_WITHIN + 0.1 then
                    object.handle = handle
                    taken[handle] = true
                    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", handle, true, true)
                    set_up(piece, handle)
                end
            end
        elseif piece.again < AGAIN then
            piece.again += 1
            piece.object = Objects.create(object.model, piece.x, piece.y, piece.z)
        end
    elseif Game.now >= piece.looked then
        piece.looked = Game.now + LOOKS_EVERY * (0.8 + 0.4 * math.random())
        local handle = object.handle :: string
        if Game.exists(handle) then
            local x, y, z = Game.position(handle)
            if x ~= nil and Game.distance(x, y, z, piece.x, piece.y, piece.z) > 0.08 then
                set_up(piece, handle)
            end
        elseif piece.again < AGAIN then
            piece.again += 1
            taken[handle] = nil
            piece.object = Objects.create(object.model, piece.x, piece.y, piece.z)
        end
    end
end

-- Every frame, with how far you are from the base.
function Yard.tick(b: any, away: number)
    if not Yard.active(b) or away > 85 then
        if shown_for ~= nil then
            Yard.hide()
        end
        return
    end
    local now = string.format("%.1f %.1f %.2f %.1f %.1f", b.vx, b.vy, b.vh, b.yard, b.ys or 0)
    if shown_for ~= nil and shown_for ~= now then
        Yard.hide()
    end
    if shown_for == nil then
        if away > 65 or not Yard.ready() or not Game.room("extra") then
            return
        end
        shown_for = now
        pieces = plan(b)
        for _, piece in pieces do
            piece.object = Objects.create((fence :: Fence).model, piece.x, piece.y, piece.z)
        end
        Host.log(string.format("holdout: the yard stands, %.1f m deep and %.1f m wide on the %s, %d pieces of fence", math.abs(b.yard), half(b) * 2, if b.yard < 0 then "left" else "right", #pieces))
    end
    for _, piece in pieces do
        look_after(piece)
    end
end

-- Where the panel in the gap stands: one more piece of the same fence, right behind the two at its sides and as high as they
-- are, so that it reads as one wall. `stage` is 1 for a whole one, 2 for a bent one, 3 for one that is nearly down.
local function panel_at(b: any, stage: number): Piece
    local f = fence :: Fence
    local out = edge(b) - math.clamp(f.thin + 0.01, 0.05, 0.3) - COMES_IN * (stage - 1)
    local px, py = Yard.at(b, out, 0)
    local fx, fy = Yard.at(b, out, 1)
    local ox, oy = Yard.at(b, out + 1, 0)
    fx, fy, ox, oy = fx - px, fy - py, ox - px, oy - py
    local heading = if f.turned then math.atan2(-fx, fy) else math.atan2(fy, fx)
    -- On a slope the two beside it stand higher and lower, and it goes in the middle.
    local floor, near = 0.0, { math.huge, math.huge }
    local at = { 0.0, 0.0 }
    for _, piece in pieces do
        local i = if piece.l < 0 then 1 else 2
        if math.abs(piece.a - edge(b)) < 0.1 and math.abs(piece.l) < near[i] then
            near[i], at[i] = math.abs(piece.l), piece.z + f.low
        end
    end
    floor = if near[1] < math.huge and near[2] < math.huge then (at[1] + at[2]) / 2 else ground(px, py, b.z - 1) or b.z - 1
    -- The game turns about y first, then x, then z. It turns about its own foot, in the middle, wherever its zero point is.
    local c, s = math.cos(heading), math.sin(heading)
    local rx, ry = 0.0, 0.0
    if f.turned then
        rx = SAGS[stage]
        ry = LEANS[stage] * (if c * ox + s * oy > 0 then -1 else 1)
    else
        ry = SAGS[stage]
        rx = LEANS[stage] * (if -s * ox + c * oy > 0 then 1 else -1)
    end
    local x1, z1 = f.mx * math.cos(ry) + f.low * math.sin(ry), f.low * math.cos(ry) - f.mx * math.sin(ry)
    local y2, z2 = f.my * math.cos(rx) - z1 * math.sin(rx), f.my * math.sin(rx) + z1 * math.cos(rx)
    return { object = nil, x = px - x1 * c + y2 * s, y = py - x1 * s - y2 * c, z = floor - z2, heading = heading, turn = { rx, ry }, stage = stage, a = out, l = 0, looked = 0, again = 0 }
end

-- Every frame for a wall that is a panel: puts it up, keeps it, and bends it as it gives way. Nil until the fence stands.
function Yard.hold(b: any, wall: any, left: number): any
    if fence == nil or shown_for == nil then
        return nil
    end
    local stage = if left > 0.66 then 1 elseif left > 0.33 then 2 else 3
    local piece = panels[wall]
    if piece == nil or piece.stage ~= stage then
        local new = panel_at(b, stage)
        if piece == nil then
            piece = new
            piece.object = Objects.create((fence :: Fence).model, new.x, new.y, new.z)
            panels[wall] = piece
        else
            Host.log(string.format("holdout: the panel in the gap is %s, %.0f%%", if stage == 1 then "whole again" elseif stage == 2 then "bent" else "nearly down", left * 100))
            piece.x, piece.y, piece.z, piece.turn, piece.stage = new.x, new.y, new.z, new.turn, stage
            local handle = (piece.object :: any).handle
            if handle ~= nil and Game.exists(handle) then
                set_up(piece, handle)
            end
        end
    end
    look_after(piece)
    return piece
end

function Yard.drop(wall: any)
    if panels[wall] ~= nil then
        put_away(panels[wall])
        panels[wall] = nil
    end
end

-- The piece of the fence that they walk up to: the one closest to a place.
local function closest_piece(a: number, l: number): string?
    local best, off = nil, math.huge
    for _, piece in pieces do
        local handle = if piece.object ~= nil then piece.object.handle else nil
        local far = math.abs(piece.a - a) + math.abs(piece.l - l)
        if handle ~= nil and far < off and Game.exists(handle) then
            best, off = handle, far
        end
    end
    return best
end

-- A few times a second: nobody gets through the fence, and those who are after somebody inside go around to the gap.
function Yard.guard(b: any, player: string)
    if shown_for == nil or #pieces == 0 then
        return
    end
    local closed = Yard.closed(b)
    local px, py = Game.position(player)
    local out, ends = edge(b), half(b)
    local seen_out = Game.now - guarded_at < 1
    guarded_at = Game.now
    for _, zombie in table.clone(Zombies.list) do
        local x, y, z = nil, 0.0, 0.0
        if Game.exists(zombie.ped) and not Game.dead(zombie.ped) and zombie ~= Zombies.you then
            x, y, z = Game.position(zombie.ped)
        end
        if x == nil then
            continue
        end
        local a, l = from(b, x, y)
        if Yard.has(b, x, y, 0.15) and math.abs(z - b.z) < 3 then
            local was = outside[zombie]
            local wa, wl = 0, 0
            if was ~= nil then
                wa, wl = from(b, was[1], was[2])
            end
            if inside[zombie] or was == nil or not seen_out or (not closed and wa > out - 0.3 and math.abs(wl) < 2.5) then
                inside[zombie] = true -- it came in by the gap, or turned in here
            else
                thrown += 1
                if thrown <= 10 then
                    Host.log(string.format("holdout: one came through the fence, and is put back out: %.1f %.1f", a, l))
                end
                Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", zombie.ped, was[1], was[2], was[3], false, false, false, 0.0)
            end
            continue
        end
        if Yard.off(b, x, y) > 0.35 then
            outside[zombie], inside[zombie] = { x, y, z }, nil
        end
        if inside[zombie] or Game.distance(x, y, 0, b.x, b.y, 0) > MINDS_WITHIN then
            wants[zombie] = nil
            continue
        end
        local tx, ty = px, py
        if zombie.target ~= nil and zombie.target ~= player and Game.exists(zombie.target) then
            tx, ty = Game.position(zombie.target)
        end
        if tx == nil or not (Yard.has(b, tx, ty) or (tx == px and (Yard.you_in or Game.in_vehicle(player)) and Yard.off(b, tx, ty) < 3)) then
            wants[zombie] = nil
            continue
        end
        local gate = Yard.gate(b)
        if Game.distance(x, y, 0, gate.x, gate.y, 0) <= (if closed then AT_GATE else 1.6) then
            wants[zombie] = nil
            continue -- it is at the boards, or can walk in
        end
        -- One that doesn't find the way around is helped along, best while you don't look, so that a night can end.
        wants[zombie] = wants[zombie] or Game.now
        local since = Game.now - wants[zombie]
        if since > LOST_AFTER * 3 or (since > LOST_AFTER and Game.call("ENTITY::IS_ENTITY_ON_SCREEN", "h->b", zombie.ped) ~= true) then
            wants[zombie] = nil
            local gx, gy = Yard.at(b, out + 2.2, (if l < 0 then -1 else 1) * (0.5 + 1.5 * math.random()))
            local floor = ground(gx, gy, b.z - 1)
            if floor ~= nil and not Zombies.is_grabbing(zombie) then
                Host.log(string.format("holdout: one didn't find the way to the gap in %.0f s, and is put there", since))
                Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", zombie.ped, gx, gy, floor + 1, false, false, false, 0.0)
                continue
            end
        end
        if Game.now >= (walk[zombie] or 0) and not Zombies.is_grabbing(zombie) then
            walk[zombie] = Game.now + WALKS_EVERY
            local to: string? = nil
            if a < out - 0.3 then -- beside it or behind the RV: first around the corner
                to = closest_piece(out, (if l < 0 then -1 else 1) * ends)
            else
                to = closest_piece(out, (if l < 0 then -1 else 1) * GAP / 2)
            end
            if to ~= nil then
                zombie.still_until = math.max(zombie.still_until, Game.now + WALKS_EVERY + KEEPS) -- no other plans meanwhile
                Game.call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", zombie.ped, to, -1, 1.2, 2.0)
            end
        end
    end
end

Events.on("ended", function()
    Yard.hide()
    fence, asked_at, given_up = nil, nil, false -- a slow start is no reason to do without it in the next game
end)
Events.on("unload", Yard.hide)

return Yard
end

parts["base/guide"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: one page that says how the mode works, with what to do right now on top. It comes up by itself the first time, and
-- again from the phone, from the list at the stash and from the one out in the city.

local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Shop = require("@/core/joined_screens")("ui/shop")
local UseKey = require("@/core/joined_2")("core/use_key")

local W, H = 1180, 850
local TOP = (1080 - H) / 2
local ROW = 96
-- The game shows 360 pieces a frame, and each letter is one, so the text of the page is a picture (phone/guide_page.js) and
-- only what changes is written. Without the picture there are a few words for each step.
local PAGE = "@/assets/holdout_guide.png"
local STEPS = {
    "Clear a building, then set your stash",
    "Board up doors and windows from inside",
    "Bring bags home by day",
    "Build rooms at your stash",
    "Kill all who come at night",
    "Shut off the red tanks and hold one last night",
}

local Guide = {}

local kit = Host.screens
local open = false

local function draw_page(now: () -> string)
    local draw = kit.draw
    local left = draw.width() / 2 - W / 2
    local function words(text: string, x: number, y: number, size: number, face: string, color: { number }, more: any?)
        local options = more or {}
        options.size, options.face, options.color = size, face, color
        draw.text(text, x, y, options)
    end
    local page = draw.picture(PAGE)
    if page ~= nil then
        draw.image(page, left, TOP, W, H)
    else
        draw.rect(left, TOP, W, H, Look.INK)
        draw.rect(left + 8, TOP + 160, W - 16, H - 160 - 62, Look.CREAM)
        for i, step in STEPS do
            words(tostring(i) .. "  " .. step, left + 40, TOP + 190 + (i - 1) * ROW, 34, "heavy", Look.INK)
        end
    end
    words("Now: " .. now(), left + 34, TOP + 108, 28, "bold", Look.YELLOW)
    require("@/core/joined_extras")("ui/keys").line(draw, kit.input, { { "accept", "got it" } }, left + 34, TOP + H - 31, 24, Look.CREAM, Look.INK)
    words("Do it = " .. UseKey.name(), left + W - 34, TOP + H - 46, 26, "heavy", Look.YELLOW, { align = "right" })
end

-- `now` says in a few words what to do next. False when this VISE cannot show it.
function Guide.open(now: () -> string): boolean
    if kit == nil then
        return false
    end
    open = Shop.open({
        title = "How Holdout works",
        fresh = true,
        items = { { name = "Got it", help = "" } },
        price = function()
            return ""
        end,
        buy = function()
            Shop.close()
            return ""
        end,
        draw = function()
            draw_page(now)
        end,
    })
    if open then
        Host.log("holdout: the page that explains it is open")
    end
    return open
end

function Guide.is_open(): boolean
    open = open and Shop.is_open()
    return open
end

return Guide
end

parts["modes/holdout"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: a base of your own that stays. By day you go out for food, meds, wood, ammo and fuel, bring people home and
-- clear infested places; at night they come for the base. Shut off the big tanks that make the air bad, hold the night
-- after that, and the chapter is won. The base is kept between games, apart from the saves of the story.
--
--   base/kept.luau    what is remembered            base/days.luau    what a day and a night away do
--   base/rooms.luau   what you can build            base/folk.luau    who can live there
--   base/walls.luau   what stands in the base       base/crew.luau    the people in it
--   base/places.luau  where there is something to do   base/guide.luau   the page that explains it

local Companion = require("@/core/joined")("core/companion")
local Crew = require("@/core/joined_base")("base/crew")
local Cue = require("@/core/joined_base")("ui/cue")
local Days = require("@/core/joined_base")("base/days")
local Events = require("@/core/joined_base")("core/events")
local Folk = require("@/core/joined_base")("base/folk")
local Fire = require("@/core/joined_base")("base/fire")
local FreshAir = require("@/core/joined")("core/fresh_air")
local Game = require("@/core/joined_base")("core/game")
local Gear = require("@/core/joined")("core/gear")
local Goal = require("@/core/joined")("core/goal")
local Guide = require("@/core/joined_base")("base/guide")
local Hints = require("@/core/joined_base")("base/hints")
local Host = require("@/host")
local Furnish = require("@/core/shared_city")("base/furnish")
local Indoors = require("@/core/joined_rare")("base/indoors")
local Kept = require("@/core/joined_base")("base/kept")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Objects = require("@/core/joined_2")("core/objects")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Places = require("@/core/joined_base")("base/places")
local Planks = require("@/core/joined_2")("core/planks")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Rooms = require("@/core/joined_base")("base/rooms")
local Route = require("@/core/joined_2")("core/route")
local Rv = require("@/core/joined_base")("base/rv")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Spots = require("@/core/joined_2")("core/spots")
local Stage = require("@/core/joined_base")("ui/stage")
local Stores = require("@/core/joined_2")("core/stores")
local Travel = require("@/core/joined_2")("core/travel")
local UseKey = require("@/core/joined_2")("core/use_key")
local Walls = require("@/core/joined_base")("base/walls")
local Yard = require("@/core/joined_holdout")("base/yard")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local TAKE_ME, SHOW_ME, MY_OWN = "Take me there", "Show the way", "I'll pick my own"
local CLOSE_MARKS, ALL_MARKS = "What is close", "Everything"
local MARKED_WITHIN = 220.0 -- metres
local MARKS_EVERY = 1.0
local CLOCK_EVERY = 1.0
local EASY, NORMAL, HARD = "Relaxed", "Normal", "Rough"
local BITES = { [EASY] = 0.7, [NORMAL] = 1, [HARD] = 1.4 }
local BADLY_HURT = 0.4 -- part of your health
local LEVELS = { [EASY] = 0.65, [NORMAL] = 1, [HARD] = 1.45 }
local BUILDING_WITHIN = 2500.0 -- metres
local CLOSE_TO_IT = 40.0
local LANDS = 12.0
local HOUSE = 25.0 -- metres around the middle that count as home
local ON_THE_ROOF = 2.5 -- metres above the floor of the base
local PLANKS_AGAIN = 5.0 -- seconds; a mode that ended just now can leave us without them
local FIRST_AFTER = 12.0 -- seconds of the night before the first one is sent
local GERMS_LEFT = 30 -- at most, after they got you
local HURT = 0.7 -- part of your health, below which you are told at dusk
local MACHETE = 0xED6E6008
local ATTACK_NEAR = 45.0 -- closer than this to the base at night, they come one by one; further off it is worked out
local AT_STASH = 2.6
local ON_THE_STASH = 0.8 -- so close that it does not matter where you look
local EXPLAINS_FOR = 2 -- days on which it says what comes next
local AT_BOARDS = 2.5
local INVITES_FROM = 12.0 -- metres from which you can ask somebody along
local JOINS, JOINS_AFTER = 5.0, 3.0 -- metres and seconds; whoever you stay next to comes along anyway
local LOOKS_EVERY, LOOKS_ANYWAY = 0.35, 1.5 -- seconds between two looks at what the key does here, and when nothing moved
local GETS_IN = 1.5 -- seconds after which it checks that you are in
local FLOOR = 3.0 -- metres up or down that are still the same floor
local STORE_FLOOR = 8.0 -- the same for a store, whose height on the map is a guess
local INSIDE_FOR = 1.0
local AGAIN_WITHIN = 8.0
local TO_CLEAR = 3
local MORNING_HOUR, NIGHT_HOUR, LAST_HOUR = 9, 21.5, 23.9
local DUSK_AT = 60.0 -- seconds before the night
local SPOT_WITHIN = 3.0
local STORE_WITHIN = 6.0 -- in a store the bag can be behind the counter
local SEARCH_FOR = 6.0
local NOISE_CHANCE = 0.4
local OBJECT_FROM = 60.0
local TROUBLE_WITHIN = 60.0 -- metres around a nest or a tank in which it fights back
local COUNTS_WITHIN = 45.0 -- metres from it at which a kill counts
local TANK_TAKES = 8
local BOSS_HEALTH = 4
local SAVE_EVERY = 30.0
local TELL_EVERY = 5.5
local ROOMS_MOST, ROOMS_ON_WHEELS = 5, 3
local A_BUILDING, AN_RV = "A building", "An RV"
local BREAKS_COST = 2 -- wood to repair a room
local FEVER_WARNS, FEVER = 60, 100
local HEALS_AFTER = 10.0 -- seconds since the last bite
local FEVER_METERED = 75 -- with the infection meter, where a full one is the end
local FEVER_EVERY = 3.0
local TIGHT = 4 -- boards that let no air in at all
local AIRS_IN = 45.0
local STALE_SPEED, STALE_BITE, STALE_LIFE = 0.4, 0.8, 1.5
local COSTS = { spots = 30, bob = 60, move = 300 }
local FOR_A_KILL, FOR_A_NIGHT, FOR_A_NEST, FOR_A_TANK, FOR_SOMEBODY = 2, 60, 60, 120, 50 -- cred
local POINTS = { night = 500, kill = 25, nest = 400, tank = 1000, bag = 50, win = 3000 }

local GOOD = {
    food = { name = "Food", model = "prop_am_con_bag_player_grocery_01a", other = "prop_am_produce_sack_potato_01a" },
    meds = { name = "Meds", model = "prop_am_box_cardboard_medical_01a", other = "prop_am_con_firstaid_01a" },
    wood = { name = "Wood", model = "prop_am_wood_planks_01a", other = "prop_am_crate_wood_01a" },
    ammo = { name = "Ammo", model = "prop_am_pu_ammo_bag_01a", other = "prop_am_crate_wood_01a" },
    fuel = { name = "Fuel", model = "prop_am_jerrycan_01a", other = "prop_am_crate_wood_01a" },
    scrap = { name = "Scrap metal", model = "prop_am_rub_scrap_01a", other = "prop_am_crate_wood_01a" },
}
local NEST_MODELS = { "prop_am_barrel_biohazard_02a", "prop_am_crate_wood_01a" }
local TANK_MODELS = { "prop_am_tank_gas_cage_01a", "prop_am_barrel_biohazard_02a", "prop_am_crate_wood_01a" }

local cfg = Settings.values
local kit = Host.screens
local marks = Host.new_map_marks()

local Mode: any = { alone = true }
local rules: { [string]: any } = { hunt_you = true, limit_on = false, stale_air = false, police_come = false, lose_radius = 130 }
Mode.rules = rules

local base: any = nil
local practice = false
local part = "choosing" -- "choosing" a building or coming back to one, then "day" and "night" in turn
local moving = false
local store: { any }? = nil
local landing = false
local dark = 0.0
local shows_way = false
local target: any = nil -- where the way on the map goes
local inside_since: number? = nil
local interior = 0
local cleared = 0
local asked_at = -math.huge
local thought_at, next_save = 0.0, 0.0
local clock_before: { hour: number, minute: number }? = nil
local dusk = false
local lost, won = false, false

local bags: { string } = {} -- what each one you carry holds
local sites: { any } = {} -- today's: supplies, and people to bring home
local searching: { site: any, till: number }? = nil
local with_you: any = nil -- the person who is out with you, new or from the base
local is_new = false
local to_place: any = nil
local moves_stash = false
local wants_guide = false
local told_next, told_boards = "", false
local close_since: number? = nil -- next to somebody who waits
local way_out: { number }? = nil -- where you last stood outside of your base
local went_in: number? = nil
local hinted: any = nil -- what the last hint was about
local air = 100.0
local told_stale, told_fever = false, false
local next_fever, next_puff = 0.0, 0.0
local Wheels: any = { -- a base on wheels, and the fires
    seen_at = nil, -- where the RV was a moment ago
    next_rv = 0.0,
    next_warm = 0.0,
    told_warm = false,
    told_hides = false,
    new_places_on = 0, -- the day on which a new camp last had new supplies around it
    field_fire = nil, -- the object of a fire away from home
    field_until = 0.0,
}
local loose = 0.0 -- germs from before there is a base

local function metered(): boolean
    return require("@/core/joined_rare")("core/infection").metered()
end

-- The infection meter shows the germs, and what raises it raises them. Meds, mornings and the sick bay take them off again.
local Germs = { rose_at = -math.huge }

function Germs.get(): number
    if base == nil then
        return loose
    end
    base.sick, loose = math.max(base.sick, loose), 0
    return math.min(base.sick, 100)
end

function Germs.add(amount: number)
    local now = math.clamp(Germs.get() + amount, 0, 100)
    if amount > 0 then
        Germs.rose_at = Game.now
    end
    if base == nil then
        loose = now
    else
        base.sick = now
    end
end


local attack, sent = 0, 0
local night_since = 0.0
local next_marks, next_clock = 0.0, 0.0
local planks_at = math.huge -- when to ask for the planks again
local told_roof = false
local fight: any = nil -- the nest or tank you are at
local worn: { [any]: number } = {} -- kills so far at each of them
local boss: any = nil
local boss_of: any = nil

local tally = { nights = 0, bags = 0, nests = 0, tanks = 0, people = 0 }
local queue: { string } = {} -- things to say, one after the other
local next_tell = 0.0
local report = "Nothing yet"

local function tell(text: string)
    table.insert(queue, text)
end

local function set_clock(hour: number, minute: number)
    Game.call("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", hour, minute, 0, false)
end

-- The sun goes with the day of this mode, so that dusk comes slowly. Never past midnight: a new date is not ours to begin.
local function run_clock()
    if Game.now < next_clock then
        return
    end
    next_clock = Game.now + CLOCK_EVERY
    local from, to, whole = MORNING_HOUR, NIGHT_HOUR, cfg.holdout_day
    if part == "night" then
        from, to, whole = NIGHT_HOUR, LAST_HOUR, cfg.holdout_night
    end
    local gone = 1 - math.clamp(base.left / math.max(whole, 1), 0, 1)
    local minutes = math.floor((from + (to - from) * gone) * 60)
    local at = Wheels.clock or minutes
    if math.abs(minutes - at) > 20 then
        if at >= 1260 and minutes < at then
            at = 270 -- the way back from the evening leads past noon, which is a white flash. This early it is just as dark
        end
        local dawn = at >= 240 and at < 540 -- slowly, so that your eyes get used to it
        minutes = at + math.clamp(minutes - at, -16, if dawn then 3 else 16)
        next_clock = Game.now + (if dawn then 0.1 else 0.05)
    end
    Wheels.clock = minutes
    set_clock(minutes // 60, minutes % 60)
end

local function many(count: number, one: string, more: string): string
    return string.format("%d %s", count, if count == 1 then one else more)
end

local function save()
    next_save = Game.now + SAVE_EVERY
    if base ~= nil and not practice then
        Kept.save(base)
    end
end

function Wheels.rooms_most(): number
    return if base.rv then ROOMS_ON_WHEELS else ROOMS_MOST
end

local function hard(): number
    return (LEVELS[cfg.holdout_level] or 1) * cfg.holdout_zombies / 100 * Zombies.many
end

local function holds(): number
    return cfg.holdout_boards * Days.board_factor(base)
end

-- Metres to the middle of the base, as seen from above.
local function from_base(player: string): number
    local x, y = Game.position(player)
    return if x == nil or base == nil then math.huge else Game.distance(x, y, 0, base.x, base.y, 0)
end

local function set_rules()
    local stale = 1 - air / 100
    rules.speed_percent = cfg.speed_percent * (1 + STALE_SPEED * stale)
    rules.bite_damage = cfg.bite_damage * (cfg.holdout_bite / 100) * (BITES[cfg.holdout_level] or 1) * (1 + STALE_BITE * stale) * (if base == nil then cfg.holdout_first / 100 else 1)
    rules.hold_rest = cfg.holdout_rest
    rules.air_seconds = if fight ~= nil then math.huge else cfg.air_seconds * (1 + STALE_LIFE * stale)
end

-- Places on the map -------------------------------------------------------------------------------------

local function unmark(spot: any)
    if spot.mark ~= nil then
        marks:remove_blip(spot.mark)
        spot.mark = nil
    end
    if spot.object ~= nil then
        Objects.remove(spot.object)
        spot.object = nil
    end
    if target == spot then
        target = nil
    end
end

-- Nests and tanks are kept, so what only counts for this game stands beside them.
local shown: { [any]: any } = {}

local function trouble(): { any }
    local list = {}
    for _, nest in base.nests do
        table.insert(list, nest)
    end
    for _, tank in base.tanks do
        if not tank.done then
            table.insert(list, tank)
        end
    end
    return list
end

-- Everything at once would pile up at the edge of the small map, so only what is close to you or picked has a mark.
local function show_mark(spot: any, place: any, look: any)
    local x, y = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    local wanted = cfg.holdout_marks == ALL_MARKS or target == place or (x ~= nil and Game.distance(x, y, 0, spot.x, spot.y, 0) <= MARKED_WITHIN)
    if wanted and spot.mark == nil then
        spot.mark = marks:add_coord_blip(spot.x, spot.y, spot.z, look)
    elseif not wanted and spot.mark ~= nil then
        marks:remove_blip(spot.mark)
        spot.mark = nil
    end
end

-- `who` is the picture on the map, in builds that have our own ones for it; the others go by the color.
local function mark_all()
    for _, site in sites do
        show_mark(site, site, { color = if site.person ~= nil then Host.MARK_GOAL else Host.MARK_YELLOW, scale = 0.9, who = if site.person ~= nil then "Survivor" else "Supplies" })
    end
    local list = trouble()
    for _, place in list do
        if shown[place] == nil then
            shown[place] = { x = place.x, y = place.y, z = place.z, place = place }
        end
        show_mark(shown[place], place, { color = Host.MARK_RED, scale = if place.kind == "tank" then 1.3 else 1.0, who = "Infested" })
    end
    for place, spot in table.clone(shown) do
        if table.find(list, place) == nil then
            unmark(spot)
            shown[place] = nil
        end
    end
end

local home_mark: { mark: number, ring: number }? = nil
local function mark_home(on: boolean)
    if home_mark ~= nil then
        marks:remove_blip(home_mark.mark)
        marks:remove_blip(home_mark.ring)
        home_mark = nil
    end
    if on and base ~= nil then
        home_mark = { mark = marks:add_coord_blip(base.x, base.y, base.z, { color = Host.MARK_WHITE, scale = 1.2, who = "Base" }), ring = marks:add_radius_blip(base.x, base.y, base.z, HOUSE) }
    end
end

local function taken(): { any }
    local list = { { x = base.x, y = base.y } }
    for _, site in sites do
        table.insert(list, site)
    end
    for _, place in trouble() do
        table.insert(list, place)
    end
    return list
end

local function add_supplies(): boolean
    local site = Places.supplies(base, taken(), #sites)
    if site == nil then
        return false
    end
    table.insert(sites, site)
    return true
end

local function add_person(): boolean
    if #base.people + (if with_you ~= nil and is_new then 1 else 0) >= math.min(cfg.holdout_folk, Days.beds(base)) then
        return false
    end
    local spot: any = Places.street(base, taken(), 150, 420)
    if spot == nil then
        return false
    end
    spot.person = Folk.make(base.people, not cfg.holdout_vents)
    table.insert(sites, spot)
    return true
end

local function clear_sites()
    for _, site in sites do
        unmark(site)
    end
    table.clear(sites)
    searching = nil
end

local function add_trouble()
    while #base.nests < Days.nests(base) do
        local spot = Places.street(base, taken(), 220, 600)
        if spot == nil then
            break
        end
        table.insert(base.nests, { x = spot.x, y = spot.y, z = spot.z, kind = "nest", size = 1, done = false })
    end
    if #base.tanks > 0 then
        return
    end
    for i = 1, cfg.holdout_tanks do
        local spot = Places.street(base, taken(), 350 + 150 * i, 600 + 200 * i)
        if spot ~= nil then
            table.insert(base.tanks, { x = spot.x, y = spot.y, z = spot.z, kind = "tank", size = i, done = false })
        end
    end
end

-- A day begins with new places to look at.
local function new_places()
    clear_sites()
    for _ = 1, 3 do
        add_supplies()
    end
    if base.sick >= 25 and base.stash.meds < 1 and #sites > 0 then
        sites[1].good = "meds" -- a fever with no way to cure it would be the end of you
        tell("You need meds, and there is a bag of them on the map")
    end
    if base.day % 2 == 1 or #base.people == 0 or Days.level(base, "radio") > 0 then
        add_person()
    end
    if #base.nests < Days.nests(base) or #base.tanks < 1 then
        add_trouble()
    end
    mark_all()
    Host.log(string.format("holdout: day %d, %d places, %d nests, %d tanks left", base.day, #sites, #base.nests, Days.tanks_left(base)))
end

-- Days and nights --------------------------------------------------------------------------------------

local function start_day(seconds: number)
    part, base.left, dusk = "day", seconds, seconds <= DUSK_AT
    base.armed, base.fire_on = false, true
    next_clock = 0
    run_clock()
    new_places()
    save()
end

local function start_night()
    part, base.left, dusk = "night", cfg.holdout_night, false
    attack, sent = Days.attack(base, hard()), 0
    if Days.is_last(base) then
        attack = math.ceil(attack * 1.4)
        Cue.show("THE LAST NIGHT", "Hold it, and this chapter is yours", true, nil)
    else
        Cue.show(string.format("NIGHT %d", base.day), string.format("About %d of them are on their way", attack), true, nil)
    end
    next_clock = 0
    run_clock()
    night_since, told_roof, Wheels.told_hides = Game.now, false, false
    Wave.reset()
    if Days.level(base, "tower") > 0 and base.stash.ammo > 0 and #base.people > 0 then
        Days.gain(base, "ammo", -1)
        base.armed = true
    end
    if Days.level(base, "fire") > 0 then
        base.fire_on = base.stash.wood > 0
        if base.fire_on then
            Days.gain(base, "wood", -1)
        else
            tell("No wood for the fire tonight")
        end
    end
    local fan = if base.road then 0 else Days.level(base, "fan")
    local vents = Days.vents(base)
    if fan > 0 and (base.stash.fuel > 0 or vents > 0) then
        if vents == 0 then
            Days.gain(base, "fuel", -1)
        end
        fan += if vents >= 2 then 1 else 0
        for _, room in base.rooms do
            if room.kind == "fan" then
                FreshAir.open(room.x, room.y, room.z, 5 + 2 * fan, cfg.holdout_night, nil, 0.3 * fan)
            end
        end
        tell(if vents > 0 then "The fan is on, and your vent tech keeps it going without fuel" else "The fan is on. The air stays fresh tonight")
        base.fan_on = true
    else
        base.fan_on = false
    end
    save()
end

local function lose_person(p: any, how: string)
    local at = table.find(base.people, p)
    if at == nil then
        return
    end
    if cfg.holdout_die then
        table.remove(base.people, at)
        Days.cheer(base, -15)
        tell(string.format("%s %s", p.name, how))
    else
        p.hurt = 1
        tell(p.name .. " is hurt, and needs a day in bed")
    end
end

local function set_say(lines: { string })
    report = if #lines == 0 then "A quiet morning" else table.concat(lines, ". ", 1, math.min(3, #lines))
    for i = 1, math.min(4, #lines) do
        tell(lines[i])
    end
end

-- Bob's full pantry, for who has it.
local function fill_pantry()
    local level = require("@/core/joined_tricks")("core/upgrades").level("pantry")
    if level > 0 then
        for good, more in { food = 2, wood = 2, meds = 1, ammo = 1, fuel = 1 } do
            Days.gain(base, good, more * level)
        end
        tell("Bob filled your pantry")
    end
end

local FOR_A_CHAPTER = 300 -- Bob Bucks: it takes hours
local function chapter_won()
    base.won += 1
    base.chapter += 1
    table.clear(base.tanks)
    base.cred += 300
    won = true
    fill_pantry()
end

local function score(): number
    return Score.extra + tally.nights * POINTS.night + Score.kills * POINTS.kill + tally.nests * POINTS.nest + tally.tanks * POINTS.tank + tally.bags * POINTS.bag + (if won then POINTS.win else 0)
end

local comes_home: () -> () -- see below
local function morning()
    Events.fire("morning")
    local lines = {}
    local missed = attack - sent
    if base.road then
        Days.cheer(base, -8)
        lines = { "A night on the road. Nobody slept, and it shows" }
    elseif cfg.holdout_away and missed > 0 and sent == 0 then
        lines = Days.away(base, math.ceil(missed), holds())
    end
    for _, zombie in Zombies.list do
        zombie.breathed = math.huge -- the morning air is as fresh as it gets
    end
    Wave.reset()
    FreshAir.clear()
    local last = Days.is_last(base)
    local before = table.clone(base.people)
    local more = Days.morning(base, { can_die = cfg.holdout_die })
    Days.cheer(base, if cfg.holdout_furnish ~= "Off" then Furnish.cheer(base) else 0)
    for _, line in more do
        table.insert(lines, line)
    end
    if with_you ~= nil and not is_new and table.find(before, with_you) ~= nil and table.find(base.people, with_you) == nil then
        comes_home()
    end
    local full = holds()
    for _, wall in base.walls do
        if (base.mends or 0) <= 0 then
            break
        elseif wall.holds < full then
            wall.holds = full
            base.mends -= 1
        end
    end
    tally.nights += 1
    base.cred += FOR_A_NIGHT
    air = 100
    if last then
        chapter_won()
    end
    if base.day == 3 and not base.rv then
        table.insert(lines, "Bob has an RV to spare. It is on the list at your stash")
    end
    start_day(cfg.holdout_day)
    Cue.show(string.format("DAY %d", base.day), if last then "The air is clean again" else string.format("+%d cred", FOR_A_NIGHT), true, nil)
    set_say(lines)
    if last then
        if Goal.won then
            tell("Another chapter won, and Bob pays you for it. New tanks are on the map")
            Events.fire("bonus", FOR_A_CHAPTER)
        else
            Events.fire("bonus", FOR_A_CHAPTER - 50) -- the rest is what every win pays
            Goal.win("won_holdout", string.format("Chapter %d won", base.chapter - 1), function()
                Outbreak.finish("The tanks are off, and your base still stands")
            end)
        end
    end
end

-- Getting a base ---------------------------------------------------------------------------------------

local function look_inside(player: string)
    local now = Game.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", player)
    now = if type(now) == "number" then now else 0
    if now ~= interior then
        interior = now
        Host.log(if now ~= 0 then string.format("holdout: inside, %d", now) else "holdout: outside")
    end
    inside_since = if now ~= 0 then inside_since or Game.now else nil
end

local function under_a_roof(x: number, y: number, z: number): boolean
    local top = Spots.under(x, y, z + 8)
    return top ~= nil and top - z > 1.5
end

-- They cannot get at you up there, so it is no way to sit out a night.
local function on_the_roof(x: number, y: number, z: number): boolean
    return not base.open and z > base.z + ON_THE_ROOF and not under_a_roof(x, y, z)
end

-- What to do next, in a few words.
local function next_step(): string
    if base == nil or part == "choosing" then
        local left = if store ~= nil then TO_CLEAR - cleared else 0
        return if left > 0 then string.format("take down %d of them at the store, then go in", left) else UseKey.fill("go into the building and press {do it} where your stash should be")
    elseif part == "night" then
        return "keep them out until all of them are dead"
    elseif with_you ~= nil and is_new and Companion.state == "following" then
        return string.format("take %s home, the white mark on your map", with_you.name)
    elseif #bags > 0 then
        return "bring your bags to your stash"
    elseif base.road then
        return UseKey.fill("stop somewhere you like, get out and press {do it} at the RV to make camp")
    elseif not base.open and #base.walls == 0 then
        return UseKey.fill("go inside, look at a door and press {there} to board it up")
    elseif Yard.active(base) and not Yard.closed(base) then
        return UseKey.fill((if Walls.tin(base) then "shut" else "board up") .. " the gap in the fence: look at it from inside and press {there}")
    elseif dusk and base.open then
        return UseKey.fill("stay at your camp. Ready early? Press {there} at your stash and start the night")
    elseif dusk then
        return UseKey.fill("board up every door. Ready early? Press {there} at your stash and start the night")
    elseif Days.is_last(base) then
        return "get ready for the last night"
    elseif #base.rooms == 0 then
        for _, about in Rooms :: { any } do
            if base.stash.wood >= about.costs[1] then
                return UseKey.fill("press {there} at your stash and build a room")
            end
        end
    end
    if base.sick >= FEVER_WARNS and base.stash.meds > 0 then
        return "take meds at your stash, against the infection"
    elseif base.sick >= FEVER_WARNS then
        for _, site in sites do
            if site.good == "meds" then
                return "get a bag of meds against the infection, it is on your map"
            end
        end
    end
    if base.day <= EXPLAINS_FOR and tally.bags > 0 then
        return UseKey.fill("get more bags, or press {there} at your stash and start the night")
    end
    return if base.day <= EXPLAINS_FOR then "get a bag, one of the yellow marks on your map" else "shut off a tank of bad air, a big red mark on your map"
end

local function explain(x: number, y: number, z: number)
    if not cfg.holdout_explain or part == "choosing" then
        return
    end
    if not told_boards and part == "day" and interior == 0 and not base.open and Walls.closest(base, x, y, z) <= AT_BOARDS and not under_a_roof(x, y, z) then
        told_boards = true
        Notices.say(UseKey.fill("Your door is boarded up. Press {do it} out here to go in"))
    end
    if base.day <= EXPLAINS_FOR and #queue == 0 and Game.now >= next_tell then
        local now = next_step()
        if now ~= told_next then
            told_next = now
            tell("Next: " .. now)
        end
    end
end

local function begin_day(seconds: number)
    store = nil
    mark_home(true)
    start_day(seconds)
end

-- No traffic there, with some room to all sides.
function Wheels.no_cars(x: number, y: number, z: number): boolean
    for _, d in { { 0, 0 }, { 0.9, 0 }, { -0.9, 0 }, { 0, 0.9 }, { 0, -0.9 } } do
        if Wheels.on_street(x + d[1], y + d[2], z) then
            return false
        end
    end
    return true
end

function Wheels.under_the_rv(x: number, y: number): boolean
    if not base or not base.rv or base.road then
        return false
    end
    local dx, dy = x - base.vx, y - base.vy
    local aside, along = dx * math.cos(base.vh) + dy * math.sin(base.vh), dy * math.cos(base.vh) - dx * math.sin(base.vh)
    return math.abs(along) < 5.0 and math.abs(aside) < 2.0
end

-- The closest place to stand something, off the road. Where it was meant to be when there is none.
function Wheels.off_the_road(x: number, y: number, z: number): (number, number, number, boolean)
    if Wheels.no_cars(x, y, z) and not Wheels.under_the_rv(x, y) then
        return x, y, z, false
    end
    for far = 1, 16 do
        for i = 0, 15 do
            local way = i * math.pi / 8
            local px, py = x + math.cos(way) * far, y + math.sin(way) * far
            if Wheels.no_cars(px, py, z) and not Wheels.under_the_rv(px, py) then
                local floor = Spots.under(px, py, z + 1.0)
                if floor ~= nil and math.abs(floor - z) < 1.6 and not Spots.is_perch(px, py, floor) and Spots.is_open_way(x, y, px, py, z) then
                    Host.log(string.format("holdout: off the road, %d m from where it would have been", far))
                    return px, py, z, true
                end
            end
        end
    end
    Host.log(string.format("holdout: no place off the road at %.0f %.0f %.0f", x, y, z))
    return x, y, z, false
end

-- Where the crate goes for somebody who looks along `heading`: ahead of them, and in a building not out through its door.
function Wheels.stash_spot(player: string, x: number, y: number, z: number, heading: number): (number, number, number)
    local sx, sy = x - math.sin(heading) * 1.1, y + math.cos(heading) * 1.1
    if interior == 0 then
        local px, py, pz = Wheels.off_the_road(sx, sy, z)
        return px, py, pz
    end
    for _, turn in { 0, 0.8, -0.8, 1.6, -1.6, 2.4, -2.4, math.pi } do
        local fx, fy = -math.sin(heading + turn), math.cos(heading + turn)
        local there = Game.call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", x + fx * 1.4, y + fy * 1.4, z)
        if there == interior and Planks.feel(player, x, y, z, fx, fy, 1.5) == nil then
            return x + fx * 1.1, y + fy * 1.1, z
        end
    end
    return sx, sy, z
end

-- A base from before, whose stash was put on the road.
function Wheels.check_stash()
    Wheels.stash_ok = base
    if base.road or Wheels.no_cars(base.sx, base.sy, base.sz) then
        return
    end
    local x, y, z, moved = Wheels.off_the_road(base.sx, base.sy, base.sz)
    if moved then
        Walls.move_stash(base, x, y, z)
        Notices.say("Your stash moved off the road")
    end
end

function Wheels.move_in(player: string)
    local x, y, z = Game.position(player)
    local place = Spots.closest(Stores :: any, x, y, 0, HOUSE)
    if place == nil or place[4] ~= base.name or #base.walls > 0 and Walls.closest(base, x, y, z) > HOUSE then
        return
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
    base.open, base.x, base.y, base.z = false, x, y, z
    Walls.move_stash(base, Wheels.stash_spot(player, x, y, z, heading))
    mark_home(false)
    mark_home(true)
    save()
    Notices.say(string.format("Your base is in %s now, and the stash too", base.name))
    Host.log(string.format("holdout: the base moves inside, to %.1f %.1f %.1f", x, y, z))
end

local function claim(player: string, open: boolean)
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
    local sx, sy, sz = Wheels.stash_spot(player, x, y, z, heading)
    local name = if store ~= nil and Game.distance(x, y, 0, store[1], store[2], 0) <= HOUSE then store[4] elseif open then "The camp" else "The house"
    if moving and base ~= nil then
        moving = false
        Walls.hide(base)
        Crew.clear()
        local back = Furnish.give_back(base)
        for _, room in base.rooms do
            back += math.floor(Days.about(room.kind).costs[1] / 2) * room.level
        end
        base.name, base.x, base.y, base.z, base.sx, base.sy, base.sz, base.open = name, x, y, z, sx, sy, sz, open
        if base.rv then
            base.rv, base.road = false, false
            Rv.remove(player)
        end
        base.boards += #base.walls
        base.rooms, base.walls = {}, {}
        Days.gain(base, "wood", back)
        tell(string.format("Moved in. You took your boards and %d wood along", back))
        begin_day(math.max(120, base.left))
    else
        base = Kept.new(name, x, y, z, sx, sy, sz)
        base.open, base.guided = open, not wants_guide
        fill_pantry()
        tell("This is home now, and it stays. The crate is your stash")
        if not open then -- a camp has no doors
            tell(UseKey.fill("Look at the door and press {there} to shut it and board it up. Back doors and windows too"))
            tell(UseKey.fill("Press {there} twice on boards to take them down, so you can get out"))
        end
        tell(UseKey.fill("Press {there} at the stash to build. Out in the city, {do it} shows where to go"))
        begin_day(cfg.holdout_day)
        Cue.show("HOME SWEET HOME", "Get supplies in before it gets dark", true, nil)
    end
    Host.log(string.format("holdout: the base is %s at %.0f %.0f %.0f%s", name, x, y, z, if open then ", in the open" else ""))
end

-- The key while you have no base yet.
local function pick(player: string)
    local x, y, z = Game.position(player)
    if x == nil then
        return
    elseif base ~= nil and not moving then
        Notices.say(string.format("Your base is %s. The white mark shows the way", base.name))
        return
    end
    local inside = interior ~= 0 or (store ~= nil and Game.distance(x, y, 0, store[1], store[2], 0) <= HOUSE and under_a_roof(x, y, z))
    if inside and cleared < TO_CLEAR and #Zombies.list > 0 then
        Notices.say("Not while they are still about. Deal with them first")
    elseif inside then
        claim(player, false)
    elseif store ~= nil and Game.distance(x, y, 0, store[1], store[2], 0) <= HOUSE * 1.5 then
        Notices.say(string.format("Go into %s first. A camp needs more room, away from it", store[4]))
    elseif Game.now - asked_at <= AGAIN_WITHIN then
        claim(player, true)
    else
        asked_at = Game.now
        Notices.say(string.format("You are still outside. Go in, or press %s again to camp out here", UseKey.name()))
    end
end

local function go_to_store(player: string, place: { any }, take: boolean)
    store = place
    local x, y = Game.position(player)
    local far = if x ~= nil then Game.distance(x, y, 0, place[1], place[2], 0) else 0
    Host.log(string.format("holdout: to %s, %.0f m away", place[4], far))
    if take and far > CLOSE_TO_IT then
        landing = true
        Travel.beside(player, place[1], place[2], place[3], LANDS)
    end
    return far
end

local function look_for_a_base(player: string)
    part, cleared, asked_at = "choosing", 0, -math.huge
    local x, y = Game.position(player)
    local places = {}
    for _, one in Stores :: any do
        if base == nil or Game.distance(one[1], one[2], 0, base.x, base.y, 0) > 100 then
            table.insert(places, one)
        end
    end
    local place: any = if x ~= nil and cfg.holdout_way ~= MY_OWN then Spots.closest(places, x, y, 0, BUILDING_WITHIN) else nil
    if place == nil then
        Notices.say(string.format("Go into a building you like and press %s there to make it your base", UseKey.name()))
        return
    end
    target = { x = place[1], y = place[2], z = place[3] }
    if go_to_store(player, place, cfg.holdout_way == TAKE_ME) <= CLOSE_TO_IT or cfg.holdout_way ~= TAKE_ME then
        Notices.say(string.format("Go into %s. Clear it, and it is yours", place[4]))
    end
end

-- Bare hands are no way to start this.
local function arm(player: string)
    if not cfg.holdout_blade or Game.call("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,b->b", player, MACHETE, 0, false) == true then
        return
    end
    if Gear.give({ weapon = MACHETE }, player) then
        Game.call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", player, MACHETE, true, 0, false, false, 0)
        tell("There is a machete on your belt. They do not like it")
    end
end

function Mode.goal(): string
    local count = if base ~= nil and #base.tanks > 0 then math.max(1, Days.tanks_left(base)) else cfg.holdout_tanks
    return string.format("Shut off %s of bad air, then hold one last night", many(count, "tank", "tanks"))
end

function Mode.start(player: string)
    practice = Score.practice
    base = if practice then nil else Kept.load()
    moving, store, landing, target, lost, won, dusk = false, nil, false, nil, false, false, false
    inside_since, interior, cleared, asked_at = nil, 0, 0, -math.huge
    table.clear(bags)
    table.clear(queue)
    table.clear(worn)
    with_you, is_new, to_place, searching, fight, boss, boss_of = nil, false, nil, nil, nil, nil, nil
    air, told_stale, told_fever = 100, false, false
    loose = 0
    require("@/core/joined_rare")("core/infection").keeper = Germs
    attack, sent = 0, 0
    tally = { nights = 0, bags = 0, nests = 0, tanks = 0, people = 0 }
    report, next_tell, thought_at, clock_before = "Nothing yet", 0, Game.now, nil
    local hour = Game.call("CLOCK::GET_CLOCK_HOURS", "->i32")
    if type(hour) == "number" then
        clock_before = { hour = hour, minute = Game.call("CLOCK::GET_CLOCK_MINUTES", "->i32") or 0 }
        Wheels.clock = clock_before.hour * 60 + clock_before.minute
    end
    set_rules()
    Wave.reset()
    arm(player)
    planks_at = Game.now + PLANKS_AGAIN
    Planks.load()
    moves_stash, told_next, told_boards = false, "", false
    close_since, way_out, went_in, hinted = nil, nil, nil, nil
    wants_guide = cfg.holdout_explain and not practice and (base == nil or not base.guided)
    look_inside(player)
    Wheels.leaving, Wheels.told_closed = {}, false
    Wheels.told_warm, Wheels.told_hides, Wheels.seen_at, Wheels.new_places_on, Wheels.field_fire = false, false, nil, 0, nil
    if base == nil and cfg.holdout_home == AN_RV and not practice and Wheels.start_on_wheels(player) then
        part = "day"
        begin_day(cfg.holdout_day)
        return
    end
    if base == nil then
        look_for_a_base(player)
        return
    end
    Host.log(string.format("holdout: back at %s, day %d, %d people, %d rooms", base.name, base.day, #base.people, #base.rooms))
    base.left = if base.left < 0 then cfg.holdout_day else math.min(math.max(base.left, cfg.holdout_back), cfg.holdout_day)
    base.sick = math.min(base.sick, 35) -- time to get meds before it is a fever
    go_to_store(player, { base.x, base.y, base.z, base.name }, cfg.holdout_way == TAKE_ME and from_base(player) > HOUSE)
    if #base.tanks == 0 then
        add_trouble()
    end
    begin_day(base.left)
    if base.road then
        mark_home(true)
        target = { x = base.x, y = base.y, z = base.z }
    end
    tell(string.format("Welcome back. Day %d, %s", base.day, if #base.people == 0 then "and nobody else here yet" else many(#base.people, "person", "people") .. " at home"))
end

-- A base on wheels -------------------------------------------------------------------------------------

do
local ROLLS_FROM = 12.0 -- metres it moves before the camp counts as packed
local ROLLS_IN_YARD = 1.5
local JUMPS = 80.0 -- metres in one look that were no driving
local NEW_PLACE = 500.0 -- metres from the last camp for new supplies
local TOO_FAR = 1500.0 -- metres at which an infested place is somebody else's trouble
local OUT_THERE = 120.0 -- seconds that a fire away from home burns

-- The rooms, seen from the RV: to its right, ahead of it and up. That way they stand around it the same way at the next place.
local function turned(x: number, y: number, by: number): (number, number)
    return x * math.cos(by) - y * math.sin(by), x * math.sin(by) + y * math.cos(by)
end

function Wheels.pack_rooms()
    for _, room in base.rooms do
        for _, k in { { "x", "y", "z" }, { "sx", "sy", "sz" } } do
            local dx, dy = turned(room[k[1]] - base.vx, room[k[2]] - base.vy, -base.vh)
            room[k[1]], room[k[2]], room[k[3]] = dx, dy, room[k[3]] - base.vz
        end
        room.heading -= base.vh
    end
end

function Wheels.unpack_rooms(floor: number)
    for _, room in base.rooms do
        for _, k in { { "x", "y", "z" }, { "sx", "sy", "sz" } } do
            local dx, dy = turned(room[k[1]], room[k[2]], base.vh)
            local x, y = base.vx + dx, base.vy + dy
            local ground = Spots.under(x, y, floor + 1.5)
            room[k[1]], room[k[2]], room[k[3]] = x, y, if ground ~= nil and math.abs(ground - floor) < 1.5 then ground else floor
        end
        Wheels.clear_of_it(room)
        room.heading += base.vh
    end
end

-- Nothing of yours stands under it.
function Wheels.clear_of_it(room: any)
    local aside, along = turned(room.x - base.vx, room.y - base.vy, -base.vh)
    local least = if room.kind == "fire" then 4.0 else 2.8
    local yours = turned(base.x - base.vx, base.y - base.vy, -base.vh)
    if room.kind == "fire" and aside * yours < 0 then
        aside = -aside -- on your side of it, where you see it
        room.moved = true
    end
    if math.abs(along) < 5.5 and math.abs(aside) < least then
        aside = if aside < 0 then -least else least
        room.moved = true
    end
    if room.moved then
        room.moved = nil
        local dx, dy = turned(aside, along, base.vh)
        if Game.distance(base.vx + dx, base.vy + dy, 0, base.sx, base.sy, 0) < 2 then -- and not in the crate
            dx, dy = turned(aside, along + (if along > 0 then -3 else 3), base.vh)
        end
        room.x, room.y = base.vx + dx, base.vy + dy
    end
end

-- The base is where the RV is.
function Wheels.follow(x: number, y: number, z: number, heading: number)
    base.vx, base.vy, base.vz, base.vh = x, y, z, heading
    if base.road then
        base.x, base.y, base.z = x, y, z
        base.sx, base.sy, base.sz = x, y, z
    end
end

function Wheels.pack_up()
    Walls.hide(base)
    Crew.clear()
    FreshAir.clear()
    Fire.clear()
    mark_home(false)
    Walls.take_back(base)
    base.walls = {}
    Wheels.pack_rooms() -- from where it stood, as it only now rolls off
    Furnish.pack(base, if cfg.holdout_yard == "Other side" then 1 else -1)
    base.road, base.fan_on = true, false
    tell(string.format("On the road, and everybody is on board. Stop, get out and press %s at the RV to make camp", UseKey.name()))
    Host.log("holdout: the camp is packed")
end

function Wheels.burn_fuel(metres: number)
    if cfg.holdout_rv_km <= 0 then
        return
    end
    base.driven += metres
    if base.driven < cfg.holdout_rv_km * 1000 then
        return
    end
    base.driven = 0
    if base.stash.fuel > 0 then
        Days.gain(base, "fuel", -1)
        if base.stash.fuel == 0 then
            Notices.say("That was the last fuel. Next it runs on your food")
        end
    elseif base.stash.food > 0 then
        Days.gain(base, "food", -1)
        Notices.say("No fuel. It runs on cooking oil now: 1 food gone")
    else
        Days.cheer(base, -5)
        Notices.say("No fuel and no food. Everybody pushes, and nobody likes it")
    end
end

-- How deep a yard there would be here and half of the RV's size, or nil when none is wanted or the game has no fence for it.
function Wheels.yard_here(): (number?, number, number, number)
    if cfg.holdout_yard == "Off" or Yard.ready() ~= true then
        return nil, 0, 0
    end
    return Yard.fits(base, if cfg.holdout_yard == "Other side" then 1 else -1, Rv.model())
end

-- Whether the yard you want does not fit here, and says so. With the yard switched off any place will do.
function Wheels.no_space(): boolean
    if cfg.holdout_yard == "Off" or Yard.ready() == false then
        return false
    elseif Yard.ready() == nil then
        Notices.say("One moment, the fence is still being fetched")
        return true
    end
    local why = if Rv.in_water() then "the RV stands in the water" else nil
    if why == nil and Wheels.yard_here() == 0 then
        why = Yard.why
    end
    if why == nil then
        return false
    end
    Host.log("holdout: no room for the yard: " .. why)
    Notices.say(string.format("There isn't enough space to set up camp here: %s. Drive somewhere more open%s", why, if cfg.holdout_yard_size == "Small" then "" else ", or pick a smaller yard in the settings"))
    return true
end

-- Puts the fence up around your side of the camp, and everything in it. False when there is no room.
function Wheels.fence_in(player: string): boolean
    local yard, wide, long, past = Wheels.yard_here()
    local x, y, z = Game.position(player)
    if yard == nil or yard == 0 or x == nil then
        return false
    end
    base.yard, base.yw, base.yl, base.ys = yard, wide, long, past
    local mx, my = Yard.middle(base)
    local floor, there = Spots.under(x, y, z + 0.3), Spots.under(mx, my, z + 1)
    Yard.arrange(base, if floor ~= nil and there ~= nil and math.abs(there - floor) < 1.5 then z + there - floor else z)
    Wheels.into_yard(player, "you are in the yard")
    tell(UseKey.fill("Your yard is up. The gap in the fence is the only way in: look at it and press {there} to " .. (if Walls.tin(base) then "put a tin panel in" else "board it up")))
    return true
end

-- Boards, rooms and people are put away and stand anew, with the yard or without.
function Wheels.change_yard(player: string, up: boolean): boolean
    if up and (Wheels.yard_here() or 0) == 0 then
        return false
    end
    Walls.hide(base)
    Crew.clear()
    FreshAir.clear()
    Fire.clear()
    base.fan_on = false
    Walls.take_back(base)
    base.walls, base.yard = {}, 0
    if up then
        -- It can come to stand on the other side of the RV, and the furniture goes with it.
        local side = if (base.sx - base.vx) * math.cos(base.vh) + (base.sy - base.vy) * math.sin(base.vh) < 0 then -1 else 1
        Furnish.pack(base, side)
        Wheels.fence_in(player)
        Furnish.unpack(base, side, base.z)
        Furnish.clear()
    end
    save()
    return true
end

function Wheels.swims(player: string): boolean
    return Game.call("ENTITY::IS_ENTITY_IN_WATER", "h->b", player) == true or Game.call("PED::IS_PED_SWIMMING", "h->b", player) == true
end

-- With `bare` there is no yard, whatever room there is.
function Wheels.make_camp(player: string, bare: boolean?)
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local far = if base.camp_x ~= nil then Game.distance(base.vx, base.vy, 0, base.camp_x, base.camp_y, 0) else math.huge
    base.x, base.y, base.z = x, y, z
    -- The stash goes on your side of the RV, a step away from it.
    local dx, dy = x - base.vx, y - base.vy
    local off = math.max(math.sqrt(dx * dx + dy * dy), 0.1)
    base.road = false
    base.sx, base.sy, base.sz = Wheels.off_the_road(x + dx / off * 1.1, y + dy / off * 1.1, z)
    Wheels.stash_ok = base
    base.yard = 0
    Wheels.unpack_rooms(z)
    if not bare then
        Wheels.fence_in(player)
    end
    Furnish.unpack(base, if cfg.holdout_yard == "Other side" then 1 else -1, z)
    if far > NEW_PLACE then
        base.stays = 0
    end
    base.camp_x, base.camp_y = base.vx, base.vy
    for i = #base.nests, 1, -1 do
        if Game.distance(base.nests[i].x, base.nests[i].y, 0, x, y, 0) > TOO_FAR then
            table.remove(base.nests, i)
        end
    end
    if far > NEW_PLACE and part == "day" and Wheels.new_places_on ~= base.day then
        Wheels.new_places_on = base.day
        new_places()
    end
    mark_home(true)
    Cue.show("CAMP IS UP", if part == "night" then "They will find it" elseif far > NEW_PLACE then "They do not know this place yet" else "Home, for now", true, nil)
    if Days.level(base, "fire") > 0 and base.stash.wood < 1 then
        tell("The campfire burns 1 wood a night, and you have none. Look for a bag of it before dark")
    end
    Host.log(string.format("holdout: camp at %.0f %.0f %.0f, day %d", x, y, z, base.day))
    save()
end

local HALF_LONG, HALF_WIDE = 4.5, 1.6 -- metres of an RV, with a bit to spare
local OFF_THE_STREET = { 3, 5, 7, 9, 12, 15, 19 } -- metres to the side of where a street would have it park
local AROUND_HERE = { { 0, 0 }, { 40, 0 }, { -40, 0 }, { 0, 40 }, { 0, -40 } }

function Wheels.on_street(x: number, y: number, z: number): boolean
    return Game.call("PATH::IS_POINT_ON_ROAD", "v3->b", x, y, z) == true
end

-- The ground there when an RV has room: no traffic at any corner, level, and nothing in the way.
function Wheels.fits(x: number, y: number, z: number, heading: number): number?
    local floor = Spots.under(x, y, z + 2.5)
    if floor == nil or math.abs(floor - z) > 2 then
        return nil
    end
    local fx, fy = -math.sin(heading), math.cos(heading)
    for _, along in { -HALF_LONG, 0, HALF_LONG } do
        for _, side in { -HALF_WIDE, HALF_WIDE } do
            local cx, cy = x + fx * along + fy * side, y + fy * along - fx * side
            local ground = Spots.under(cx, cy, floor + 1.5)
            if ground == nil or math.abs(ground - floor) > 0.6 or Wheels.on_street(cx, cy, floor) then
                return nil
            end
        end
    end
    for _, side in { -HALF_WIDE, 0, HALF_WIDE } do
        local ax, ay = x + fy * side - fx * HALF_LONG, y - fx * side - fy * HALF_LONG
        if not Spots.is_open_way(ax, ay, ax + fx * HALF_LONG * 2, ay + fy * HALF_LONG * 2, floor + 1.3) then
            return nil
        end
    end
    return floor
end

-- Whether you get there on foot: about as high as you are, and not between the walls of a ramp.
local CLIMB, OPEN_FOR = 5.0, 14.0 -- metres
function Wheels.in_reach(x: number, y: number, floor: number, heading: number, z: number): boolean
    if math.abs(floor - z) > CLIMB then
        return false
    end
    for _, way in { 1, -1 } do
        local dx, dy = math.cos(heading) * way, math.sin(heading) * way
        if Spots.open_for(x + dx * 2, y + dy * 2, floor + 1.5, dx, dy, OPEN_FOR) >= OPEN_FOR then
            return true
        end
    end
    return false
end

function Wheels.parking(x: number, y: number, z: number): (number?, number, number, number)
    local bx, by, bz, bh = nil, 0.0, 0.0, 0.0
    local spare: { number }? = nil
    local worst: { number }? = nil -- hard to get to
    for _, from in AROUND_HERE do
        local px, py, pz, heading = Spots.parking(x + from[1], y + from[2], z, 40)
        if px ~= nil then
            if bx == nil or (math.abs(bz - z) > CLIMB and math.abs(pz - z) <= CLIMB) then
                bx, by, bz, bh = px, py, pz, heading
            end
            for _, off in OFF_THE_STREET do
                for _, way in { 1, -1 } do
                    local sx, sy = px + math.cos(heading) * off * way, py + math.sin(heading) * off * way
                    local floor = Wheels.fits(sx, sy, pz, heading)
                    if floor ~= nil and not Wheels.in_reach(sx, sy, floor, heading, z) then
                        worst = worst or { sx, sy, floor, heading }
                    elseif floor ~= nil then
                        -- Best where its yard has room too.
                        local yard = if cfg.holdout_yard == "Off" then nil else Yard.fits({ vx = sx, vy = sy, vz = floor + 1, vh = heading }, if cfg.holdout_yard == "Other side" then 1 else -1, nil)
                        if yard ~= 0 then
                            Host.log(string.format("holdout: the RV parks %.0f m off the street%s", off, if yard ~= nil then ", with room for its yard" else ""))
                            return sx, sy, floor, heading
                        end
                        spare = spare or { sx, sy, floor, heading }
                    end
                end
            end
        end
    end
    if spare ~= nil then
        Host.log("holdout: the RV parks off the street, without room for a yard")
        return spare[1], spare[2], spare[3], spare[4]
    elseif worst ~= nil and (math.abs(worst[3] - z) <= CLIMB or math.abs(bz - z) > CLIMB) then
        Host.log("holdout: the RV parks where it is hard to get to on foot")
        return worst[1], worst[2], worst[3], worst[4]
    end
    Host.log("holdout: no room off the street, the RV parks at the side of it")
    return bx, by, bz, bh
end

-- The one that you get stands beside a street near you, packed, so that you decide where the first camp is.
function Wheels.put_rv(x: number, y: number, z: number): boolean
    local vx, vy, vz, heading = Wheels.parking(x, y, z)
    if vx == nil then
        return false
    end
    base.name, base.rv, base.road, base.open, base.stays, base.driven = "The RV", true, true, true, 0, 0
    Wheels.follow(vx, vy, vz, heading)
    target = { x = vx, y = vy, z = vz }
    Wheels.seen_at = nil
    return true
end

function Wheels.get_rv(player: string): boolean
    local x, y, z = Game.position(player)
    local walls, rooms = #base.walls, table.clone(base.rooms)
    if x == nil then
        return false
    end
    Walls.hide(base)
    if not Wheels.put_rv(x, y, z) then
        return false
    end
    Crew.clear()
    FreshAir.clear()
    Fire.clear()
    mark_home(false)
    local back = Furnish.give_back(base)
    for _, room in rooms do
        back += math.floor(Days.about(room.kind).costs[1] / 2) * room.level
    end
    base.boards += walls
    base.rooms, base.walls, base.camp_x = {}, {}, nil
    Days.gain(base, "wood", back)
    Cue.show("ON WHEELS", "Your RV is parked close by, with everything in it", true, nil)
    tell(string.format("You took your boards and %d wood along", back))
    tell(string.format("Drive it where you like, or press %s next to it to camp right there", UseKey.name()))
    tell(string.format("Your stash rides along: press %s in the seat to open it", UseKey.name()))
    save()
    return true
end

-- For the test runs: puts the RV and you where its yard has room, the closest such place, and makes camp.
local RINGS, SPOTS, AT_ONCE = 9, 16, 12 -- rings of so many spots around you, and how many of them it looks at in one go
function Wheels.try_yard(player: string, try: number): (boolean, string?)
    if try == 1 then
        Wheels.looked, Wheels.found = 0, nil
    end
    if Yard.ready() == nil then
        return false
    elseif Yard.ready() == false or cfg.holdout_yard == "Off" then
        return false, "There is no fence for it, or the yard is switched off"
    end
    local x, y, z = Game.position(player)
    local way = if cfg.holdout_yard == "Other side" then 1 else -1
    if x == nil then
        return false
    end
    Wheels.looks_from = if try == 1 or Wheels.looks_from == nil then { x, y, z } else Wheels.looks_from
    if Wheels.found ~= nil then
        local vx, vy, vz, vh = Rv.where()
        if vx == nil or Game.now - Wheels.found < 1.5 then
            return false -- it is still on its way
        end
        Wheels.follow(vx, vy, vz, vh)
        if Yard.fits(base, way, Rv.model()) ~= 0 then
            Wheels.make_camp(player)
            return true
        end
        Wheels.found = nil -- something stood there, so it came to stand where there is no room: on to the next place
        Host.log("holdout: no room for the yard where the RV came to stand: " .. Yard.why)
        return false
    end
    x, y, z = Wheels.looks_from[1], Wheels.looks_from[2], Wheels.looks_from[3]
    for _ = 1, AT_ONCE do
        local n = Wheels.looked
        if n >= RINGS * SPOTS then
            return false, "No open place within 130 m. Go to a lawn, a lot or a beach and try again"
        end
        Wheels.looked = n + 1
        local far, turn = 15 + n // SPOTS * 14, n % SPOTS * math.pi * 2 / SPOTS
        local sx, sy = x + math.cos(turn) * far, y + math.sin(turn) * far
        for i = 0, 3 do
            local heading = i * math.pi / 4
            local floor = Wheels.fits(sx, sy, z - 1, heading)
            local yard = if floor ~= nil then Yard.fits({ vx = sx, vy = sy, vz = floor + 1, vh = heading }, way, Rv.model()) else 0
            if floor ~= nil and yard ~= 0 then
                Walls.hide(base)
                Crew.clear()
                FreshAir.clear()
                Fire.clear()
                Rv.remove(player)
                Furnish.give_back(base)
                base.rooms, base.walls, base.camp_x, base.yard = {}, {}, nil, 0
                base.name, base.rv, base.road, base.open, base.stays, base.driven = "The RV", true, true, true, 0, 0
                base.boards, base.stash.wood, base.stash.scrap = math.max(base.boards, 8), math.max(base.stash.wood, 40), math.max(base.stash.scrap, 10)
                Wheels.follow(sx, sy, floor, heading)
                Wheels.seen_at, Wheels.found = nil, Game.now
                local side = if yard < 0 then -1 else 1
                Travel.to(player, sx + math.cos(heading) * 5 * side, sy + math.sin(heading) * 5 * side, floor, nil)
                return false
            end
        end
    end
    return false
end

function Wheels.start_on_wheels(player: string): boolean
    local x, y, z = Game.position(player)
    if x == nil then
        return false
    end
    base = Kept.new("The RV", x, y, z, x, y, z)
    base.guided = not wants_guide
    if not Wheels.put_rv(x, y, z) then
        base = nil
        return false
    end
    fill_pantry()
    Wheels.quiet_until = Game.now + 90
    tell("The RV over there is your home now. The white mark shows you where")
    tell(string.format("Drive it where you like, get out and press %s next to it to make camp", UseKey.name()))
    return true
end

-- What moved, what burns and what broke. A few times a second.
function Wheels.look_after_rv(player: string, x: number, y: number, z: number)
    if not base.rv or Game.now < Wheels.next_rv then
        return
    end
    Wheels.next_rv = Game.now + 0.25
    Rv.think(base, x, y)
    Rv.shelter(player)
    local vx, vy, vz, heading = Rv.where()
    if vx == nil then
        Wheels.seen_at = nil
        return
    end
    if Rv.is_wreck() then
        if base.road and Game.in_vehicle(player) then
            return -- first you have to get out
        elseif base.road and Wheels.swims(player) then
            if Wheels.told_ashore ~= base then
                Wheels.told_ashore = base
                Host.log("holdout: the RV is done for, and the camp waits until you are out of the water")
                Notices.warn("The RV is done for. Get out of the water, and your camp goes up there")
            end
            return
        elseif base.road then
            Wheels.told_ashore = nil
            Wheels.follow(vx, vy, vz, heading)
            Wheels.make_camp(player, true)
        end
        if Yard.active(base) then
            Walls.take_back(base) -- without the RV the fence has a side too few
            base.walls, base.yard = {}, 0
            Yard.hide()
        end
        base.rv, base.name = false, "The camp"
        Rv.abandon()
        Notices.warn("The RV is done for. The camp stays where it is. You can get another one at the stash")
        save()
        return
    end
    local in_it = Rv.inside(player)
    local last = Wheels.seen_at
    Wheels.seen_at = { vx, vy }
    if cfg.holdout_yard ~= "Off" then
        Yard.ready() -- so that it knows its fence before you make camp
    end
    -- Out of the RV is into the yard, whichever side the game let you out on.
    if in_it then
        Wheels.was_in = true
    elseif Wheels.was_in and not Game.in_vehicle(player) then
        Wheels.was_in = false
        if Yard.active(base) and not Yard.has(base, x, y) and Yard.off(base, x, y) < 5 then
            Wheels.into_yard(player, "out of the RV into the yard")
        end
    end
    if not base.road then
        if in_it and Game.distance(vx, vy, 0, base.vx, base.vy, 0) > (if Yard.active(base) then ROLLS_IN_YARD else ROLLS_FROM) then
            Wheels.pack_up()
            Wheels.follow(vx, vy, vz, heading)
            save()
        end
        return
    end
    Wheels.follow(vx, vy, vz, heading)
    if last ~= nil and in_it then
        local moved = Game.distance(vx, vy, 0, last[1], last[2], 0)
        if moved < JUMPS then
            Wheels.burn_fuel(moved)
        end
    end
    if in_it and home_mark ~= nil then
        mark_home(false)
    elseif not in_it and home_mark == nil then
        mark_home(true)
    end
end

-- The fires, and you next to one.
function Wheels.look_after_fires(player: string, x: number, y: number, z: number)
    for _, room in base.rooms do
        if room.kind == "fire" then
            if base.road or room.broken or base.fire_on == false or not Walls.shows(room) then
                Fire.out(room)
            else
                Fire.light(room, room.x, room.y, room.z, room.level)
            end
        end
    end
    Fire.only(base.rooms)
    if Wheels.field_fire ~= nil and Game.now >= Wheels.field_until then
        Objects.remove(Wheels.field_fire)
        Wheels.field_fire = nil
        Fire.out("field")
    end
    if cfg.holdout_warm <= 0 or Game.now < Wheels.next_warm or Game.in_vehicle(player) then
        return
    end
    Wheels.next_warm = Game.now + 1
    if not Fire.warms(x, y, z) then
        return
    end
    local health = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    if type(health) == "number" and type(most) == "number" and health > 0 and health < most then
        Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, math.min(most, math.ceil(health + most * cfg.holdout_warm / 100)), Game.NOBODY, false, false)
        if not Wheels.told_warm then
            Wheels.told_warm = true
            Notices.say("The fire does you good. Stay as long as nobody comes")
        end
    end
end

-- Those who shopped or worked in what is your base now run out. With the doors boarded they can't, so they are let go of as
-- soon as you look away, or after a while. The same for those who queue at a board.
Wheels.leaving = {}
Wheels.next_look = 0.0

local STORY = { string.upper(tostring(Host.model_hash("player_story000_00"))), string.upper(tostring(Host.model_hash("player_story000_01"))) }
-- Staff and customers that the game's own script holds on to. They want out like the others, and stood at the boards all night.
function Wheels.is_staff(ped: string, player: string): boolean
    return ped ~= player
        and Game.exists(ped)
        and not Game.dead(ped)
        and not Game.is_nobody(ped)
        and not Zombies.is_cast(ped)
        and ped ~= Companion.body()
        and not Crew.has(ped)
        and Game.call("PED::IS_PED_HUMAN", "h->b", ped) == true
        and Game.call("PED::IS_PED_A_PLAYER", "h->b", ped) ~= true
        and not Game.in_vehicle(ped)
        and table.find(STORY, string.upper(tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)))) == nil
end

function Wheels.close_shop(player: string, away: number)
    if not cfg.holdout_closed or base.open or base.road or away > 15 or Game.now < Wheels.next_look then
        return
    end
    Wheels.next_look = Game.now + 1.5
    local near: { [string]: boolean } = {}
    Game.add_people_near(player, near)
    for ped in Wheels.leaving do
        near[ped] = true
    end
    for ped in near do
        local x, y, z = Game.position(ped)
        local far = if x ~= nil then Game.distance(x, y, z, base.x, base.y, base.z) else math.huge
        local room = if far <= 20 then Game.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped) else 0
        local inside = interior ~= 0 and room == interior
        if far > 20 or not (inside or Walls.closest(base, x :: number, y, z) <= 2) or Zombies.is_zombie(ped) or Game.is_cop(ped) or not (Game.is_bystander(ped, player) or Wheels.is_staff(ped, player)) then
            Wheels.leaving[ped] = nil
        elseif Wheels.leaving[ped] == nil then
            Wheels.leaving[ped] = Game.now
            Host.log(string.format("holdout: somebody has to leave your base, %s, %s", if Game.is_bystander(ped, player) then "of the street" else "of the game's own", if inside then "inside" else "at the boards"))
            Game.scare_up(ped, player, false)
            if inside and not Wheels.told_closed then
                Wheels.told_closed = true
                Notices.say("Sorry, we're closed. The customers are leaving")
            end
        elseif Game.now - Wheels.leaving[ped] > 12 or (Game.now - Wheels.leaving[ped] > 3 and Game.call("ENTITY::IS_ENTITY_ON_SCREEN", "h->b", ped) ~= true) then
            Wheels.leaving[ped] = nil
            Game.delete_ped(ped)
        end
    end
end

-- A fire away from home, for 1 wood.
function Wheels.light_here(player: string): string
    local x, y, z = Game.position(player)
    if x == nil or Game.in_vehicle(player) then
        return "Get out first"
    elseif interior ~= 0 then
        return "Not in here. You want the air, not the smoke"
    elseif base.stash.wood < 1 then
        return "No wood"
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
    local fx, fy = nil, 0.0
    for _, turn in { 0, 0.6, -0.6, 1.2, -1.2, 2, -2, math.pi } do -- in front of you first, and nothing within a step of it
        local dx, dy = -math.sin(heading + turn), math.cos(heading + turn)
        if Spots.is_open_way(x, y, x + dx * 2.4, y + dy * 2.4, z) and Spots.is_open_way(x + dx * 1.5 - dy * 0.8, y + dy * 1.5 + dx * 0.8, x + dx * 1.5 + dy * 0.8, y + dy * 1.5 - dx * 0.8, z) then
            fx, fy = x + dx * 1.5, y + dy * 1.5
            break
        end
    end
    if fx == nil then
        return "No room for a fire here. Take a few steps"
    end
    Days.gain(base, "wood", -1)
    if Wheels.field_fire ~= nil then
        Objects.remove(Wheels.field_fire)
    end
    local ground = Spots.under(fx, fy, z + 1) or z
    for _, model in Days.about("fire").models do
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
            Wheels.field_fire = Objects.create(model, fx, fy, ground)
            break
        end
    end
    Wheels.field_until = Game.now + OUT_THERE
    Fire.light("field", fx, fy, ground, 1, OUT_THERE)
    Shop.close()
    Notices.say("It burns for two minutes. They can see it, too")
    return ""
end
end

-- Out in the city --------------------------------------------------------------------------------------

local function room_for_bags(): number
    return cfg.holdout_carry + (if with_you ~= nil then 1 else 0) - #bags
end

local function drop_off()
    if #bags == 0 then
        return
    end
    for _, good in bags do
        Days.gain(base, good, cfg.holdout_bag)
        Events.fire("gain", string.format("+%d  %s", cfg.holdout_bag, good))
    end
    tally.bags += #bags
    base.cred += 5 * #bags
    Notices.say(string.format("%s in the stash", many(#bags, "bag", "bags")))
    table.clear(bags)
    save()
end

local function remove_site(site: any)
    unmark(site)
    local at = table.find(sites, site)
    if at ~= nil then
        table.remove(sites, at)
    end
end

local function site_here(x: number, y: number, z: number): any
    for _, site in sites do
        if site.person == nil and Game.distance(x, y, 0, site.x, site.y, 0) <= (if site.name ~= nil then STORE_WITHIN else SPOT_WITHIN) and math.abs(z - site.z) <= (if site.name ~= nil then STORE_FLOOR else FLOOR) then
            return site
        end
    end
    return nil
end

local function take_bag(site: any)
    searching = nil
    table.insert(bags, site.good)
    remove_site(site)
    Events.fire("gain", "+1  bag of " .. site.good)
    if room_for_bags() <= 0 then
        target = { x = base.x, y = base.y, z = base.z }
        Notices.say("Your hands are full. Take it home")
    else
        Notices.say(string.format("%s. Room for %s", GOOD[site.good].name, many(room_for_bags(), "more bag", "more bags")))
    end
end

local function search(player: string, site: any)
    if searching ~= nil then
        take_bag(site)
        if math.random() < NOISE_CHANCE then
            Notices.say("That was loud. Something heard it")
            for _ = 1, 2 do
                local x, y, z = Spots.near(player, 22, true)
                if x ~= nil and #Zombies.list < cfg.max_zombies then
                    Zombies.spawn(x, y, z, function() end)
                end
            end
        end
        return
    elseif room_for_bags() <= 0 then
        Notices.say("Your hands are full. Take it home first")
        return
    end
    searching = { site = site, till = Game.now + SEARCH_FOR }
    Notices.say(string.format("Searching quietly. Stay close, or press %s again to grab it and make noise", UseKey.name()))
end

local function open_companion(p: any, x: number, y: number, z: number, new: boolean)
    with_you, is_new = p, new
    Companion.open({ name = p.name, stand_ins = { Folk.body(p).model }, says = Folk.SAYS, bites = 7, rest = 4, down_for = 40, talks = true }, x, y, z)
end

-- They are home, so the one who followed you goes, and base/crew.luau shows them there.
function comes_home()
    local body = Companion.body()
    Companion.close()
    if body ~= nil then
        Game.delete_ped(body)
    end
    with_you, is_new = nil, false
end

-- Whoever waits at a mark, when you are close enough to ask them along.
local function waits_here(x: number, y: number, z: number): any
    return if with_you ~= nil and Companion.state == "waiting" and Companion.is_here() and Companion.distance(x, y, z) <= INVITES_FROM then with_you else nil
end

local function invite()
    local p = with_you
    close_since = nil
    Companion.follow()
    Companion.say("found")
    for _, site in table.clone(sites) do
        if site.person == p then
            remove_site(site)
        end
    end
    if is_new then
        target = { x = base.x, y = base.y, z = base.z }
        Notices.say(string.format("%s, %s, is coming with you. Lead the way home", p.name, string.lower(Folk.trait(p).name)))
    end
end

-- People to bring home, and the one who is out with you.
local function look_after_people(player: string, x: number, y: number, z: number)
    if with_you == nil then
        for _, site in sites do
            if site.person ~= nil and Game.distance(x, y, 0, site.x, site.y, 0) < 85 then
                open_companion(site.person, site.x, site.y, site.z, true)
                site.waits = true
                break
            end
        end
        return
    end
    local p = with_you
    if Companion.state == "gone" or Companion.state == "off" then
        with_you = nil
        for _, site in table.clone(sites) do
            if site.person == p then
                remove_site(site)
            end
        end
        if not is_new then
            lose_person(p, "did not make it back")
            save()
        else
            tell(p.name .. " did not make it")
        end
        Companion.close()
        return
    elseif Companion.state == "waiting" then
        if Companion.is_here() and Companion.distance(x, y, z) < JOINS then
            close_since = close_since or Game.now
            if Game.now - (close_since :: number) >= JOINS_AFTER then
                invite()
            end
        elseif is_new then
            close_since = nil
            for _, site in sites do
                if site.person == p and Game.distance(x, y, 0, site.x, site.y, 0) > 140 then
                    Companion.close()
                    with_you = nil
                    return
                end
            end
        end
        return
    end
    if is_new and from_base(player) <= HOUSE and Companion.is_near(x, y, z, 20) then
        comes_home()
        table.insert(base.people, p)
        base.cred += FOR_SOMEBODY
        tally.people += 1
        Days.cheer(base, 5)
        Notices.say(string.format("%s lives here now. %s", p.name, Folk.skill(p).help))
        save()
    end
end

local function needs(place: any): number
    return if place.kind == "tank" then TANK_TAKES + 2 * (base.chapter - 1) else 3 + 2 * place.size
end

local function done_with(place: any)
    worn[place] = nil
    if fight == place then
        fight = nil
    end
    boss, boss_of = nil, nil
    if place.kind == "tank" then
        place.done = true
        tally.tanks += 1
        base.cred += FOR_A_TANK
        local left = Days.tanks_left(base)
        Cue.show("TANK SHUT OFF", if left == 0 then "All of them. Now hold one last night" else string.format("%d to go", left), true, nil)
        tell(if left == 0 then "They know it, too. Get ready: tonight they all come" else "You can smell the difference already")
    else
        tally.nests += 1
        base.cred += FOR_A_NEST
        local at = table.find(base.nests, place)
        if at ~= nil then
            table.remove(base.nests, at)
        end
        local good = Places.good(base)
        if #base.posts < Days.posts(base) then
            table.insert(base.posts, good)
            Cue.show("CLEARED", string.format("An outpost now: 2 %s every morning", good), true, nil)
        else
            Days.gain(base, good, cfg.holdout_bag)
            Cue.show("CLEARED", string.format("Your people fetch %d %s from here", cfg.holdout_bag, good), true, nil)
        end
        Days.cheer(base, 4)
    end
    Zombies.gasp()
    mark_all()
    save()
end

local function send_boss(place: any)
    if boss_of == place then
        return
    end
    boss_of = place
    local x, y, z = Spots.around(place.x, place.y, place.z, 14)
    if x == nil then
        x, y, z = place.x, place.y, place.z
    end
    Notices.warn("Something big climbs out from behind the tank")
    Zombies.spawn(x :: number, y, z, function(zombie)
        if zombie == nil or boss_of ~= place then
            boss_of = if boss_of == place then nil else boss_of
            return
        end
        Zombies.crown(zombie, BOSS_HEALTH)
        Zombies.evolve(zombie)
        boss = zombie
    end)
end

-- Whether you have less than this part of your health.
local function health_below(player: string, part_of: number): boolean
    local health = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    return type(health) == "number" and type(most) == "number" and health < most * part_of
end

-- True while you should be left alone for a moment.
local function needs_a_break(player: string): boolean
    return cfg.holdout_mercy and health_below(player, BADLY_HURT)
end

-- Sends for more, unless you need a break.
local function send(player: string, most: number, every: number, on_ready: any?, where: any?)
    if not needs_a_break(player) then
        Wave.tick(player, most, every, on_ready, where)
    end
end

-- The infested place or the tank you are close to.
local function look_for_trouble(player: string, x: number, y: number)
    local closest, away = nil, TROUBLE_WITHIN
    for _, place in trouble() do
        local d = Game.distance(x, y, 0, place.x, place.y, 0)
        if d < away then
            closest, away = place, d
        end
    end
    if closest ~= fight then
        if closest ~= nil then
            Notices.say(if closest.kind == "tank" then "A tank of bad air. In here they never run out of breath. Clear it" else "This place is infested. Clear it, and fewer come at night")
        end
        fight = closest
        set_rules()
    end
    if fight == nil then
        return
    end
    local place = fight
    local done = worn[place] or 0
    if done >= needs(place) then
        if place.kind ~= "tank" then
            done_with(place)
            return
        end
        if boss ~= nil and table.find(Zombies.list, boss) == nil then
            boss, boss_of = nil, nil -- the game took it away, so it comes again
        end
        send_boss(place)
    end
    local most = math.min(cfg.max_zombies, math.ceil((2 + place.size) * math.clamp(hard(), 0.5, 2)))
    send(player, most, 2.5, nil, function()
        return Spots.around(place.x, place.y, place.z, 22)
    end)
end

local function one_down(z: any)
    if base == nil or Outbreak.phase == "off" or Outbreak.mode ~= Mode then
        return
    end
    base.kills += 1
    base.cred += FOR_A_KILL
    if fight ~= nil and z ~= boss then
        local x, y = Game.position(z.ped)
        if x ~= nil and Game.distance(x, y, 0, fight.x, fight.y, 0) <= COUNTS_WITHIN then
            worn[fight] = (worn[fight] or 0) + 1
        end
    end
end
Events.on("killed", one_down)
Events.on("team_killed", one_down)

Events.on("died", function(z, cause)
    if Outbreak.phase == "off" or Outbreak.mode ~= Mode then
        return
    end
    cleared += 1
    if boss ~= nil and z == boss then
        local place = boss_of
        boss, boss_of = nil, nil
        local x, y = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        local away = if x ~= nil and place ~= nil then Game.distance(x, y, 0, place.x, place.y, 0) else math.huge
        Host.log(string.format("holdout: the big one is dead, cause %s, you are %.0f m from the tank", tostring(cause), away))
        if place ~= nil and not place.done and away <= TROUBLE_WITHIN + 20 then
            done_with(place) -- one that died without you is replaced when you are back there
        end
    end
end)

Events.on("infected_you", function(answer)
    if base ~= nil and Outbreak.phase ~= "off" and Outbreak.mode == Mode and base.sick < FEVER and not metered() then
        base.sick, told_fever = FEVER, true
        answer.handled, answer.words = true, "Take meds at your stash. Once more like this and you turn"
    end
end)

Events.on("bites_you", function()
    if base ~= nil and Outbreak.phase ~= "off" and Outbreak.mode == Mode and not metered() then
        base.sick, Germs.rose_at = math.min(120, base.sick + cfg.holdout_germs), Game.now
    end
end)

Crew.on_hurt = function(p)
    tell(p.name .. " is hurt and out for tonight")
end
Crew.on_lost = function(p)
    lose_person(p, "is gone. They got to them")
end

-- The list of the base ---------------------------------------------------------------------------------

local open_list: (string, boolean) -> ()

local function way_to(spot: any, name: string): string
    target = spot
    Shop.close()
    Notices.say("The way is on your map: " .. name)
    return ""
end

local function map_items(items: { any }, player: string)
    local x, y = Game.position(player)
    local function add(group: string, name: string, help: string, spot: any)
        table.insert(items, {
            group = group,
            name = name,
            help = help,
            price = if x ~= nil then string.format("%d m", Game.distance(x, y, 0, spot.x, spot.y, 0)) else "",
            run = function()
                return way_to(spot, name)
            end,
        })
    end
    add("Loot", "Home", string.format("%s. %d food, %d meds, %d wood, %d ammo and %d fuel%s in the stash", base.name, base.stash.food, base.stash.meds, base.stash.wood, base.stash.ammo, base.stash.fuel, if base.rv then string.format(", and %d scrap,", base.stash.scrap) else ""), { x = base.x, y = base.y, z = base.z })
    for _, site in sites do
        if site.person ~= nil then
            add("Loot", "Somebody who needs help", string.format("%s. They can live with you", Folk.about(site.person)), site)
        else
            add("Loot", "Bag of " .. site.good, string.format("%d of it%s", cfg.holdout_bag, if site.name ~= nil then ", in " .. site.name else ", out on the street"), site)
        end
    end
    for _, place in trouble() do
        if place.kind == "tank" then
            add("Trouble", "Tank of bad air", string.format("Take down %d of them there, then the big one. All tanks off, and one last night wins the chapter", math.max(0, needs(place) - (worn[place] or 0))), place)
        else
            add("Trouble", string.format("Infested place, size %d", place.size), string.format("Take down %d of them there. It grows every day and sends more at night", math.max(0, needs(place) - (worn[place] or 0))), place)
        end
    end
end

-- The game locks a store when there was a crime near it, and boards are in the way too. It is your home, so you always get in
-- and out.
local function put(player: string, x: number, y: number, z: number, why: string)
    dark = 0.9
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", player, x, y, z, false, false, false, 0.0)
    Host.log(string.format("holdout: %s, to %.1f %.1f %.1f", why, x, y, z))
    if with_you ~= nil and Companion.state == "following" then
        Companion.place(x, y, z)
    end
end

-- Next to the door of the RV, inside of the fence, or with `out` in front of the gap.
function Wheels.into_yard(player: string, why: string, out: boolean?)
    local x, y, z = Game.position(player)
    if x ~= nil and Yard.has(base, x, y) == (out == true) then
        x, y = Yard.door(base, out)
        local floor = Spots.under(x, y, base.z + 0.5)
        put(player, x, y, if floor ~= nil and math.abs(floor + 1 - base.z) < 1.5 then floor + 1 else base.z, why)
    end
end

local function go_in(player: string)
    if Yard.active(base) then
        Wheels.into_yard(player, "you go into the yard")
        return
    end
    local x, y, z = Game.position(player)
    if x ~= nil then
        way_out = { x, y, z }
        went_in = Game.now + GETS_IN
        put(player, base.x, base.y, base.z, "you go in")
    end
end

local function go_out(player: string)
    if Yard.active(base) then
        Wheels.into_yard(player, "you step out of the yard", true)
        return
    end
    local out: any = way_out
    if out == nil then
        out = Spots.closest(Stores :: any, base.x, base.y, 0, CLOSE_TO_IT)
    end
    if out == nil or base.open then
        Notices.say("Take the boards off a door and walk out")
        return
    end
    put(player, out[1], out[2], out[3], "you step outside")
end

local function pay(good: string, count: number): boolean
    if base.stash[good] < count then
        return false
    end
    Days.gain(base, good, -count)
    return true
end

-- What something costs, and what is there.
local function price_of(good: string): string
    return string.format("1 %s, you have %d", good, base.stash[good])
end

local function stash_items(items: { any }, player: string)
    local s = base.stash
    local function add(name: string, price: string, help: string, run: () -> string)
        table.insert(items, { group = "Stash", name = name, price = price, help = help, run = run })
    end
    local boards = Days.boards_in_wood(base)
    if not Walls.tin(base) then
    add(string.format("Saw %d strong boards", boards), price_of("wood"), string.format("You carry %d. Put them up at doors and windows. One holds four times as long as in Safehouse", base.boards), function()
        if not pay("wood", 1) then
            return "No wood"
        end
        base.boards += boards
        return string.format("You carry %d now", base.boards)
    end)
    end
    add(if part == "day" then "Start the night now" else "It is night", "", string.format("About %d would come tonight. %s", Days.attack(base, hard()), report), function()
        if part ~= "day" then
            return "They are on their way already"
        elseif base.road then
            return "Make camp first"
        end
        Shop.close()
        start_night()
        return ""
    end)
    add("Take meds", price_of("meds"), string.format("Health back, most germs gone. You have %d of 100", math.floor(base.sick)), function()
        if not pay("meds", 1) then
            return "No meds"
        end
        Gear.give({ does = "medicine" }, player)
        base.sick, told_fever = math.max(0, base.sick - 60), false
        return "Better"
    end)
    add("Eat something", price_of("food"), string.format("Some health back. Everybody eats %d a day", Days.eats(base)), function()
        if s.food < 1 then
            return "No food"
        end
        local ate, says = Gear.give({ does = "food" }, player)
        if ate then
            pay("food", 1)
        end
        return if ate then "Not bad" else says
    end)
    add("Fill your guns", price_of("ammo"), "All of them, to the top", function()
        if s.ammo < 1 then
            return "No ammo"
        end
        local filled, says = Gear.refill(player)
        if filled then
            pay("ammo", 1)
        end
        return says
    end)
    local worst_one = 100
    for _, wall in base.walls do
        worst_one = math.min(worst_one, math.clamp(math.ceil(wall.holds / math.max(holds(), 0.1) * 100), 1, 100))
    end
    local tin = #base.walls > 0 and (base.walls[1] :: any).tin or Walls.tin(base)
    add(if tin then "Mend the panel" else "Mend the boards", price_of(if tin then "scrap" else "wood"), if tin then (if #base.walls == 0 then "There is none in the gap" elseif worst_one >= 100 then "As good as new" else string.format("It is at %d%%. This makes it as good as new", worst_one)) elseif #base.walls == 0 then "None are up" elseif worst_one >= 100 then string.format("%s up, all as good as new", many(#base.walls, "board", "boards")) else string.format("%s up, the worst at %d%%. This makes all as good as new", many(#base.walls, "board", "boards"), worst_one), function()
        local full, worst = holds(), false
        for _, wall in base.walls do
            worst = worst or wall.holds < full
        end
        if not worst then
            return "Nothing to mend"
        elseif not pay(if tin then "scrap" else "wood", 1) then
            return if tin then "No scrap metal" else "No wood"
        end
        for _, wall in base.walls do
            wall.holds = full
        end
        return "Good as new"
    end)
    add("Put the stash elsewhere", "", "Then press the key where it should be", function()
        if to_place ~= nil then
            return "Put down what you have first"
        elseif base.road then
            return "Make camp first"
        end
        moves_stash = true
        Shop.close()
        Notices.say(UseKey.fill("Look where the stash should be and press {do it}"))
        return ""
    end)
    if base.rv and not base.road and (base.yard ~= 0 or (cfg.holdout_yard ~= "Off" and Yard.ready() == true)) then
        local up = base.yard == 0
        add(if up then "Fence in a yard" else "Take the fence down", "", if up then "At the side of the RV, with one gap to shut" else "The camp stays, and you get back what is in the gap", function()
            if to_place ~= nil or moves_stash then
                return "Put down what you have first"
            elseif part == "night" then
                return "Not at night"
            elseif not Wheels.change_yard(player, up) then
                return "There isn't enough space beside the RV. Park it somewhere more open, or pick a smaller yard in the settings"
            end
            Shop.close()
            return ""
        end)
    end
    if not base.open or Yard.active(base) then
        add("Step outside", "", if Walls.tin(base) then "The fence stays shut" else "The boards stay up", function()
            Shop.close()
            go_out(player)
            return ""
        end)
    end
end

local function build_items(items: { any })
    if cfg.holdout_furnish ~= "Off" then
        table.insert(items, { group = "Build", name = "Furnish your base", price = string.format("%d of %d", #base.deco, Furnish.most), help = "Sofas, lamps, tables, signs: 1 wood each, and you put them where you like. They cheer everybody up", run = function()
            if to_place ~= nil or moves_stash then
                return "Put down what you have first"
            elseif base.road then
                return "Make camp first"
            elseif part ~= "day" then
                return "Not at night"
            end
            open_list("furnish", false)
            return ""
        end })
    end
    for _, about in Rooms :: { any } do
        local here: any = nil
        for _, room in base.rooms do
            here = if room.kind == about.kind then room else here
        end
        local item: any = { group = "Build", name = about.name, help = about.help, price = "" }
        if here == nil then
            item.price = string.format("%d wood", about.costs[1])
            item.run = function()
                if #base.rooms >= Wheels.rooms_most() then
                    return string.format("Only %d fit in here. Take one down first, on its own line", Wheels.rooms_most())
                elseif to_place ~= nil then
                    return "Put down the last one first"
                elseif base.road then
                    return "Make camp first"
                elseif not pay("wood", about.costs[1]) then
                    return string.format("You have %d wood", base.stash.wood)
                end
                to_place = { kind = about.kind, level = 1, broken = false, paid = about.costs[1] }
                Shop.close()
                Notices.say(string.format("Look where it should go and press %s", UseKey.name()))
                return ""
            end
        elseif here.broken then
            item.name, item.price = about.name .. ", broken", string.format("%d wood", BREAKS_COST)
            item.help = "They took it apart. Fix it, and it works again"
            item.run = function()
                if not pay("wood", BREAKS_COST) then
                    return string.format("You have %d wood", base.stash.wood)
                end
                here.broken, here.mended = false, true
                open_list("base", true)
                return "Works again"
            end
        elseif about.costs[here.level + 1] ~= nil then
            local cost = about.costs[here.level + 1]
            item.name, item.price, item.help = string.format("%s, level %d", about.name, here.level), string.format("%d wood", cost), "Next: " .. about.more
            item.run = function()
                if not pay("wood", cost) then
                    return string.format("You have %d wood", base.stash.wood)
                end
                here.level += 1
                open_list("base", true)
                return "Bigger and better"
            end
        else
            item.name, item.price, item.help = about.name .. ", done", "Take down", "As good as it gets. Pick it twice to take it down and get half of the wood back"
            item.run = function()
                if here.sure == nil then
                    here.sure = true
                    return "Once more, and it is gone"
                end
                Walls.hide_room(here)
                local at = table.find(base.rooms, here)
                if at ~= nil then
                    table.remove(base.rooms, at)
                end
                Days.gain(base, "wood", math.floor(about.costs[1] / 2) * here.level)
                open_list("base", true)
                return "Gone"
            end
        end
        table.insert(items, item)
    end
end

-- With all the slots full, this makes one free again without having to finish it first.
local function free_a_slot(items: { any })
    if #base.rooms < Wheels.rooms_most() then
        return
    end
    for _, about in Rooms :: { any } do
        for _, room in base.rooms do
            if room.kind == about.kind and not room.broken and about.costs[room.level + 1] ~= nil then
                table.insert(items, {
                    group = "Radio",
                    name = "Take down: " .. about.name,
                    help = "Makes room for something else. Half of the wood comes back",
                    price = string.format("+%d wood", math.floor(about.costs[1] / 2) * room.level),
                    run = function()
                        Walls.hide_room(room)
                        local at = table.find(base.rooms, room)
                        if at ~= nil then
                            table.remove(base.rooms, at)
                            Days.gain(base, "wood", math.floor(about.costs[1] / 2) * room.level)
                        end
                        open_list("base", true)
                        return "Gone"
                    end,
                })
            end
        end
    end
end

local function people_items(items: { any }, player: string)
    if #base.people == 0 then
        table.insert(items, { group = "People", name = "Nobody but you", help = "The pink marks on your map are people who need help. There are beds for " .. tostring(Days.beds(base)), price = "", run = function()
            return "Go and find somebody"
        end })
        return
    end
    for _, p in base.people do
        local out = p == with_you
        local item: any = { group = "People", name = p.name, help = Folk.about(p), price = if out then "with you" else Folk.state(p) }
        item.run = function()
            if out then
                comes_home()
                open_list("base", true)
                return "Stays here"
            elseif p.sick > 0 or p.hurt > 0 then
                local medic = false
                for _, other in base.people do
                    medic = medic or (other.skill == "medic" and other.sick == 0 and other ~= p)
                end
                if not medic and not pay("meds", 1) then
                    return "No meds"
                end
                p.sick, p.hurt = 0, 0
                Days.cheer(base, 2)
                open_list("base", true)
                return "Better"
            elseif with_you ~= nil then
                return "Somebody comes with you already"
            end
            local x, y, z = Game.position(player)
            if x == nil then
                return ""
            elseif base.road and Game.in_vehicle(player) then
                return "Everybody is on board already"
            end
            Crew.drop(p)
            open_companion(p, x + 1, y, z, false)
            Companion.follow()
            Shop.close()
            Notices.say(p.name .. " comes with you, and carries a bag")
            return ""
        end
        table.insert(items, item)
    end
    table.insert(items, { group = "People", name = "How is everybody?", help = string.format("Mood %d of 100. %d beds, %s, and they eat %d food a day. Pick somebody to take them along or to treat them", base.mood, Days.beds(base), many(#base.people, "person", "people"), Days.eats(base)), price = string.format("%d", base.mood), run = function()
        return if base.mood >= 60 then "Pretty good" elseif base.mood >= 30 then "It could be better" else "Bad. Food, a lounge and a cleared place help"
    end })
end

local function radio_items(items: { any }, player: string)
    local cheap = if Days.level(base, "radio") >= 2 then 0.7 else 1
    local function spend(cost: number): boolean
        if base.cred < cost then
            return false
        end
        base.cred -= cost
        return true
    end
    table.insert(items, { group = "Radio", name = "Ask around for supplies", price = string.format("%d cred", COSTS.spots), help = string.format("One more place on your map today. You have %d cred, from kills, nights and places you clear", base.cred), run = function()
        if #sites >= 7 then
            return "There is enough on your map"
        elseif base.cred < COSTS.spots then
            return string.format("You have %d cred", base.cred)
        elseif not add_supplies() then
            return "Nobody knows anything"
        end
        spend(COSTS.spots)
        mark_all()
        return "It is on your map"
    end })
    if Days.level(base, "radio") > 0 then
        for _, good in Kept.goods(base) do
            local cost = math.floor(COSTS.bob * cheap)
            table.insert(items, { group = "Radio", name = "Bob brings " .. good, price = string.format("%d cred", cost), help = string.format("%d of it, straight into the stash. You have %d cred", cfg.holdout_bag, base.cred), run = function()
                if not spend(cost) then
                    return string.format("You have %d cred", base.cred)
                end
                Days.gain(base, good, cfg.holdout_bag)
                return "Bob says hi"
            end })
        end
    end
    if base.rv then
        table.insert(items, { group = "Radio", name = "Fix the RV", price = "2 wood", help = string.format("Dents, tires and engine. At most %d rooms fit around it, and the longer you camp in one place, the more of them find it", ROOMS_ON_WHEELS), run = function()
            if not Rv.exists() then
                return "It is not here"
            elseif not pay("wood", 2) then
                return string.format("You have %d wood", base.stash.wood)
            end
            Rv.fix()
            return "Good as new. Nearly"
        end })
    else
        table.insert(items, { group = "Radio", name = "Get an RV", price = string.format("%d cred", cfg.holdout_rv_price), help = string.format("Your base on wheels: camp anywhere, and fewer find you. %d rooms fit. Everybody and the stash come along", ROOMS_ON_WHEELS), run = function()
            if part ~= "day" then
                return "Not at night"
            elseif with_you ~= nil then
                return "Send the one who is with you home first"
            elseif base.cred < cfg.holdout_rv_price then
                return string.format("You have %d cred", base.cred)
            elseif not Wheels.get_rv(player) then
                return "No street near here to put it"
            end
            spend(cfg.holdout_rv_price)
            Shop.close()
            return ""
        end })
    end
    table.insert(items, { group = "Radio", name = "Move to another place", price = string.format("%d cred", COSTS.move), help = "Everybody and the stash come along. Rooms give half of their wood back", run = function()
        if part ~= "day" then
            return "Not at night"
        elseif with_you ~= nil then
            return "Send the one who is with you home first"
        elseif not spend(COSTS.move) then
            return string.format("You have %d cred", base.cred)
        end
        Shop.close()
        clear_sites()
        moving = true
        look_for_a_base(player)
        return ""
    end })
end

open_list = function(where: string, again: boolean)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    local items: { any } = {}
    if where == "base" then
        stash_items(items, player)
        build_items(items)
        people_items(items, player)
        radio_items(items, player)
        free_a_slot(items)
    end
    if where == "furnish" then
        items = Furnish.items(base)
    else
        map_items(items, player)
    end
    if where == "field" and not base.road then
        table.insert(items, { group = "Loot", name = "Light a campfire here", price = price_of("wood"), help = "Next to it you get your health back while no zombie is close. They can see it", run = function()
            return Wheels.light_here(player)
        end })
    end
    table.insert(items, { group = if where == "base" then "Stash" elseif where == "furnish" then "Yours" else "Loot", name = "How Holdout works", price = "", help = "What to do now, and how it all goes together", run = function()
        Shop.close()
        wants_guide = true
        return ""
    end })
    Shop.open({
        title = if where == "base" then string.format("%s, day %d", base.name, base.day) elseif where == "furnish" then "Furnish your base" else "Where to?",
        items = items,
        price = function(item)
            return item.price
        end,
        buy = function(item)
            local says = item.run()
            if says ~= "" and where == "base" and Shop.is_open() then
                save()
                open_list(where, true) -- the numbers have changed
            end
            return says
        end,
    })
end

-- Next to the stash and looking at it. Turned away from it you can still board up the door beside it.
local function at_stash(player: string, x: number, y: number, z: number, near: number?): boolean
    local dx, dy = base.sx - x, base.sy - y
    local away = math.sqrt(dx * dx + dy * dy)
    if away > AT_STASH or math.abs(z - base.sz) > FLOOR then
        return false
    end
    -- Where you look, as for the boards: with the stash next to a door, only that says which of the two you mean.
    local _, _, heading = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    heading = heading or Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
    return (-math.sin(heading) * dx + math.cos(heading) * dy) / math.max(away, 0.01) > (near or if away < 1 then 0.3 else 0.6)
end

local function is_outside(x: number, y: number, z: number): boolean
    return not base.open and interior == 0 and not under_a_roof(x, y, z)
end

-- What the key does where you are: `kind` for `use`, and the words for the hint. `key` is false when there is nothing to press.
-- Metres from the outside of the RV, which is far longer than wide.
function Wheels.away_from_it(x: number, y: number, z: number): number
    local dx, dy = x - base.vx, y - base.vy
    local aside, along = dx * math.cos(base.vh) + dy * math.sin(base.vh), dy * math.cos(base.vh) - dx * math.sin(base.vh)
    aside, along = math.max(math.abs(aside) - 1.4, 0), math.max(math.abs(along) - 4.5, 0)
    return if math.abs(z - base.vz) > 4 then math.huge else math.sqrt(aside * aside + along * along)
end

-- In its seat the line about the stash shows for a while, the first few times, and then you know.
function Wheels.shows_stash(): boolean
    if Wheels.sat_at == nil then
        Wheels.sat_at = Game.now
        Wheels.sat = (Wheels.sat or 0) + 1
    end
    return Wheels.sat <= 4 and Game.now - Wheels.sat_at < 12
end

local NAP = 60 -- seconds of the day that a rest in the RV takes

-- The RV's door when you are at it and look there: on the side of the yard, wherever the real one is.
function Wheels.at_door(player: string, x: number, y: number, z: number): any
    local dx, dy, dz = Indoors.door()
    if dx == nil then
        return nil
    end
    if Yard.active(base) then
        dx, dy = Yard.at(base, base.yw, 0.02)
    end
    local ox, oy = dx - x, dy - y
    local away = math.sqrt(ox * ox + oy * oy)
    if away > 2.0 or math.abs(z - dz) > 2 then
        return nil
    end
    local _, _, heading = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    heading = heading or 0
    -- Right beside it the way to it says little, so there it is enough not to look away from it.
    return if (-math.sin(heading) * ox + math.cos(heading) * oy) / math.max(away, 0.01) > (if away < 1.2 then 0.1 else 0.5) then { x = dx, y = dy, z = dz } else nil
end

local function what_here(player: string): any
    local x, y, z = Game.position(player)
    if x == nil or Game.dead(player) then
        return nil
    end
    local on_foot = not Game.in_vehicle(player)
    if part == "choosing" then
        local ready = interior ~= 0 and on_foot and (base == nil or moving) and (cleared >= TO_CLEAR or #Zombies.list == 0)
        return if ready then { kind = "pick", key = true, text = "Make this your home", more = "Your stash goes where you look" } else nil
    end
    if base.rv and base.road then
        if not on_foot and Rv.inside(player) then
            return { kind = "stash", key = true, quiet = not Wheels.shows_stash(), rides = true, text = "Open your stash", more = "It rides along. The crate is back when you make camp" }
        end
        Wheels.sat_at = nil
        local far = if on_foot and Rv.exists() then Wheels.away_from_it(x, y, z) else math.huge
        if far <= 3.5 then
            return { kind = "camp", key = true, text = "Make camp here", more = "Your stash and your rooms go up around the RV" }
        elseif far <= 12 then
            return { kind = "field", key = true, text = "Where to? Bags, people, home", more = "Go up to the RV to make camp, or get in and drive" }
        end
    end
    if Indoors.is_in() then
        local what, at = Indoors.look(player)
        if what == "wheel" then
            return { kind = "rv_wheel", key = true, spot = at, text = "Take the wheel", more = "Rolling off packs up the camp" }
        elseif what == "leave" then
            return { kind = "rv_out", key = true, spot = at, text = if Yard.active(base) then "Step out into your yard" else "Step outside" }
        elseif what == "stash" then
            return { kind = "stash", key = true, spot = at, text = "Open your stash" }
        elseif what == "rest" then
            if part ~= "day" then
                return { kind = "rv_rest", key = false, spot = at, text = "No sleep with them outside" }
            elseif health_below(player, 0.98) then
                return { kind = "rv_rest", key = true, spot = at, text = "Rest", more = if cfg.holdout_rv_in == "On" then "All your health back, for a part of the day" else "All your health back" }
            end
            return { kind = "rv_sleep", key = true, spot = at, text = "Sleep until they come", more = "Starts the night" }
        end
        return nil
    end
    local home = from_base(player) <= HOUSE and on_foot and not base.road
    local fenced = home and Yard.active(base)
    home = home and (not fenced or Yard.has(base, x, y))
    if moves_stash then
        return { kind = "move", key = home, home = home, text = if home then "Put your stash here" else "Your stash goes in your base" }
    elseif to_place ~= nil then
        local name = string.lower(Days.about(to_place.kind).name)
        return { kind = "place", key = home, home = home, text = if home then string.format("Put it here: %s", name) else string.format("Take it home: %s", name) }
    end
    local site = if on_foot then site_here(x, y, z) else nil
    if site ~= nil then
        if searching ~= nil then
            return { kind = "search", key = true, site = site, text = "Grab it now, but loud", more = "Or stay close and wait" }
        elseif room_for_bags() <= 0 then
            return { kind = "search", key = false, site = site, text = "Your hands are full. Take it home first" }
        end
        return { kind = "search", key = true, site = site, text = "Search this bag of " .. site.good }
    end
    local friend = waits_here(x, y, z)
    if friend ~= nil then
        return { kind = "invite", key = true, text = string.format("Invite %s to your base", friend.name), more = "They follow you home and live there" }
    end
    if fenced and not home and math.min(Yard.off(base, x, y), Wheels.away_from_it(x, y, z)) <= 2.5 then
        return { kind = "in", key = true, text = "Go into your yard", more = "The fence stays as it is" }
    elseif not home then
        local calm = base.day <= EXPLAINS_FOR and on_foot and fight == nil and part == "day"
        return { kind = "field", key = true, quiet = not calm, text = "Where to? Bags, people, home" }
    elseif is_outside(x, y, z) then
        return { kind = "in", key = true, text = "Go into your base", more = "Also when it is locked or boarded up" }
    end
    local stash = { kind = "stash", key = true, text = "Open your stash", more = if part == "day" then "Build, boards, meds, or start the night" else "Build, boards, meds" }
    if at_stash(player, x, y, z) then
        return stash
    end
    local door = Wheels.at_door(player, x, y, z)
    if door ~= nil then
        return { kind = "rv_in", key = true, spot = door, text = "Go inside" }
    end
    local seen, spot = Walls.look(base, player)
    if (seen == "boards" or seen == "sure") and Walls.bent(base, spot, holds()) then
        local left = math.clamp(math.ceil(spot.holds / math.max(holds(), 0.1) * 100), 1, 100)
        return { kind = "wall", key = true, spot = spot, text = "Mend this panel", more = string.format("It is at %d%%. For 1 of %d scrap metal", left, base.stash.scrap) }
    elseif seen == "boards" then
        return { kind = "wall", key = true, spot = spot, text = if spot.tin then "Take this panel down" else "Take these boards down" }
    elseif seen == "sure" then
        return { kind = "wall", key = true, spot = spot, text = if spot.tin then "Press again to take it down" else "Press again to take them down" }
    elseif seen == "door" then
        local wood = base.stash.wood
        if Walls.tin(base) then
            if base.stash.scrap < 1 then
                return { kind = "wall", key = false, text = "No scrap metal left. Bring some home" }
            end
            return { kind = "wall", key = true, spot = spot, text = "Shut the gap", more = string.format("A tin panel, for 1 of %d scrap metal", base.stash.scrap) }
        end
        if base.boards < 1 and wood < 1 then
            return { kind = "wall", key = false, text = "No boards left. Bring wood home" }
        end
        return { kind = "wall", key = true, spot = spot, text = "Board this up", more = if base.boards > 0 then string.format("%d strong boards on you", base.boards) else string.format("Saws 1 of %d wood", wood) }
    end
    local to_stash = if math.abs(z - base.sz) <= FLOOR then Game.distance(x, y, 0, base.sx, base.sy, 0) else math.huge
    if to_stash <= ON_THE_STASH or (base.open and at_stash(player, x, y, z, 0.2)) then -- a camp has nothing else there that you could mean
        return stash
    elseif to_stash <= AT_STASH + 1 then
        return { kind = "wall", key = false, quiet = part == "night", text = "Look at your stash to open it" }
    end
    local bare = #base.walls == 0 and not base.open
    return { kind = "wall", key = false, quiet = not bare, text = if Walls.tin(base) then "Look at the gap in the fence to shut it" else "Look at a door or window to board it up" }
end

local function use(player: string)
    if Furnish.on then
        if Furnish.press() then
            save()
        end
        return
    end
    local here = what_here(player)
    if here == nil then
        return
    end
    local kind = here.kind
    if kind == "move" then
        if here.home then
            moves_stash = false
            local x, y, z = Game.position(player)
            local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
            local sx, sy, sz = Wheels.stash_spot(player, x, y, z, heading)
            if Yard.active(base) and not Yard.free(base, sx, sy) then
                moves_stash = true
                Notices.say("Inside the fence, and not in the way of the gap or the RV's door")
                return
            end
            Walls.move_stash(base, sx, sy, sz)
            Wheels.stash_ok = base
            Notices.say("Your stash is here now")
            save()
        else
            Notices.say("It goes in your base")
        end
    elseif kind == "place" then
        if not here.home then
            Notices.say("It goes in your base. Take it home")
        elseif Days.about(to_place.kind).outside and interior ~= 0 then
            Notices.say("A fire goes outside. In here it would eat your air")
        elseif Walls.place(base, to_place, player) then
            table.insert(base.rooms, to_place)
            Notices.say(Days.about(to_place.kind).name .. ", ready to use")
            to_place = nil
            save()
        end
    elseif kind == "search" then
        search(player, here.site)
    elseif kind == "invite" then
        invite()
    elseif kind == "camp" then
        if Wheels.swims(player) then
            Notices.say("Not in the water. Your camp needs dry ground")
        elseif Wheels.no_space() then
            return
        elseif Rv.in_water() then
            if Game.now > (Wheels.wet_till or 0) then
                Wheels.wet_till = Game.now + 12
                Notices.say("The RV stands in the water. Take it ashore, or press again to camp here without a yard")
            else
                Wheels.make_camp(player, true)
            end
        elseif Yard.in_traffic(base.vx, base.vy, base.vz) and Game.now > (Wheels.anyway_till or 0) then
            Wheels.anyway_till = Game.now + 12
            Notices.say("Here the traffic would run you over. Park it beside the street, or press again to camp anyway")
        else
            Wheels.make_camp(player)
        end
    elseif kind == "rv_in" then
        if Indoors.enter(player) then
            dark = 0.9
        end
    elseif kind == "rv_out" then
        dark = 0.9
        Indoors.leave("by the door", true)
        if Yard.active(base) then
            Wheels.into_yard(player, "out of the RV into the yard")
        end
    elseif kind == "rv_wheel" then
        dark = 0.9
        if not Indoors.drive() then
            Notices.say("Somebody sits there")
        end
    elseif kind == "rv_rest" and here.key then
        local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
        if #Zombies.list > 0 then
            Notices.say("Not with them around")
        elseif type(most) == "number" then
            dark = 1.6
            Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, most, Game.NOBODY, false, false)
            base.left = math.max(base.left - (if cfg.holdout_rv_in == "On" then NAP else 0), 0)
            Host.log(string.format("holdout: you rest in the RV, %.0f s of the day are left", base.left))
            Notices.say("Better")
        end
    elseif kind == "rv_sleep" then
        dark = 1.6
        start_night()
    elseif kind == "in" then
        go_in(player)
    elseif kind == "stash" then
        open_list("base", false)
    elseif kind == "wall" then
        if Walls.use(base, player, holds()) then
            save()
        end
    else
        open_list("field", false)
    end
    hinted = nil
end

-- Friends in a co-op game live in your base too: they fetch bags, bring people along, and board up what they stand at.
Mode.job = "Fetch the bags on your map and take them home. {key} takes one, and it shuts the doors and windows of the base, or the gap in the fence of an RV"
local carries: { [number]: boolean } = {}
function Mode.friend(m: any)
    if carries[m.slot] and base ~= nil and m.ped ~= nil and from_base(m.ped) <= HOUSE then
        carries[m.slot] = nil
        drop_off()
    end
end
function Mode.friend_does(m: any)
    local Roles = require("@/core/shared_city")("core/roles")
    if base == nil or part == "choosing" or landing then
        Roles.say(m.slot, "The host picks the base first")
        return
    elseif m.ped == nil then
        return
    end
    local site = site_here(m.x, m.y, m.z)
    if site ~= nil and room_for_bags() <= 0 then
        Roles.say(m.slot, "All of you carry as much as you can. Take it home first")
    elseif site ~= nil then
        carries[m.slot] = true
        take_bag(site)
        Roles.say(m.slot, "A bag of " .. site.good .. ". Take it to the base")
    elseif waits_here(m.x, m.y, m.z) ~= nil then
        Roles.say(m.slot, waits_here(m.x, m.y, m.z).name .. " is coming with you")
        invite()
    elseif from_base(m.ped) <= HOUSE and not base.road then
        local say = Notices.say
        Notices.say = function(text: string) -- what comes of it is for them
            Roles.say(m.slot, text)
        end
        local ok, changed = pcall(Walls.use, base, m.ped, holds())
        Notices.say = say
        assert(ok, changed)
        if changed then
            Events.fire("gain", m.name .. (if Walls.tin(base) then " worked on the gap" else " did the boards"))
            save()
        end
    else
        Roles.say(m.slot, "Nothing to do here. Bags are on your map")
    end
end

-- Where the game's own prompt for it goes: on the body or the thing, a little on your side of it, or in front of you when it is
-- about the place that you look at. Nil when it is about nothing in particular, and then there is only our line.
local TOWARD_YOU, IN_FRONT = 0.25, 1.1 -- metres
local function prompt_for(here: any, x: number, y: number, z: number, heading: number): any
    local kind = here.kind
    if not here.key or kind == "field" or kind == "camp" or here.rides then
        return nil
    elseif kind == "invite" then
        local body = Companion.body()
        return if body ~= nil then { text = here.text, ped = body } else nil
    end
    local at = if kind == "search" then here.site elseif kind == "stash" and here.spot == nil then { x = base.sx, y = base.sy, z = base.sz } else here.spot
    if at == nil then
        return { text = here.text, x = x - math.sin(heading) * IN_FRONT, y = y + math.cos(heading) * IN_FRONT, z = z }
    end
    local dx, dy = x - at.x, y - at.y
    local share = math.min(1, TOWARD_YOU / math.max(math.sqrt(dx * dx + dy * dy), 0.01))
    return { text = here.text, x = at.x + dx * share, y = at.y + dy * share, z = at.z }
end

-- Looks again only when you moved, turned or did something, because it feels for doors all around.
local function hint(player: string)
    local x, y, z = Game.position(player)
    if not cfg.holdout_hints or x == nil or landing or Goal.holding() or Travel.busy() then
        Hints.set(nil)
        return
    end
    if Furnish.on then
        hinted = nil
        Hints.set(Furnish.says())
        return
    end
    local _, _, heading = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    local last = hinted
    if last ~= nil then
        local since = Game.now - last.at
        local same = Game.distance(x, y, z, last.x, last.y, last.z) < 0.15 and math.abs((heading or 0) - last.heading) < 0.04
        if since < LOOKS_EVERY or (same and since < LOOKS_ANYWAY) then
            return
        end
    end
    hinted = { x = x, y = y, z = z, heading = heading or 0, at = Game.now }
    local here = what_here(player)
    if here ~= nil then
        here.prompt = prompt_for(here, x, y, z, heading or 0)
    end
    Hints.set(if here ~= nil and not here.quiet then here else nil)
end

-- All the time -----------------------------------------------------------------------------------------

local function breathe(step: number, home: boolean)
    if not cfg.holdout_stale or base.open or base.fan_on then
        air = 100
    else
        local shut = math.min(1, #base.walls / TIGHT)
        air = math.clamp(air + step * ((1 - shut) * 100 / AIRS_IN - (if part == "night" then shut * 100 / 90 / (1 + Days.vents(base)) else -100 / AIRS_IN)), 0, 100)
    end
    set_rules()
    if home and air <= 35 and not told_stale then
        told_stale = true
        Notices.warn("The air in here is stale, and that makes them stronger. Take a board down, or build a fan")
    elseif air > 60 then
        told_stale = false
    end
    if home and air < 60 and Game.now >= next_puff then
        next_puff = Game.now + 0.5 + air / 40
        Puffs.add({ x = base.x + (math.random() - 0.5) * 6, y = base.y + (math.random() - 0.5) * 6, z = base.z + 0.3, size = 1.2, thick = 0.35, life = 2.5, color = Look.BREATH_DEEP })
    end
end

-- What is only a scratch heals by itself, while nothing gets at you and the air is good. From FEVER_WARNS on it takes meds.
function Germs.heal(step: number, stale: boolean)
    if cfg.holdout_heals > 0 and base.sick > 0 and base.sick < FEVER_WARNS and not stale and Game.now - Germs.rose_at >= HEALS_AFTER then
        base.sick = math.max(0, base.sick - cfg.holdout_heals / 60 * step)
    end
end

local function fever(player: string)
    if base.sick >= FEVER_WARNS and not told_fever then
        told_fever = true
        table.insert(queue, 1, string.format(if metered() then "Infected: %d%%. Take meds at your stash, a full meter is the end" else "The bites get to you: %d of 100 germs. Take meds at your stash", math.floor(base.sick)))
    elseif base.sick < FEVER_WARNS - 20 then
        told_fever = false
    end
    if base.sick >= (if metered() then FEVER_METERED else FEVER) and Game.now >= next_fever then
        next_fever = Game.now + FEVER_EVERY
        local health = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
        local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
        if type(health) == "number" and type(most) == "number" and health > most * 0.35 then
            Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, math.floor(health - most * 0.03), Game.NOBODY, false, false)
        end
    end
end

local function choose(player: string, step: number)
    if Travel.busy() then
        return
    elseif landing then
        landing = false
        local x, y = Game.position(player)
        if store ~= nil and x ~= nil and not Game.in_vehicle(player) then
            Travel.face(player, math.atan2(-(store[1] - x), store[2] - y))
        end
        if store ~= nil then
            Notices.say(string.format("This is %s. Clear it, go in, and press %s where your stash should be", store[4], UseKey.name()))
        end
    end
    if wants_guide then
        return
    end
    local x, y = Game.position(player)
    local most = if base == nil and cfg.holdout_first < 100 then 1 else 2
    if store ~= nil and x ~= nil and Game.distance(x, y, 0, store[1], store[2], 0) <= CLOSE_TO_IT and cleared + #Zombies.list + Wave.on_the_way() < TO_CLEAR then
        send(player, most, 3)
    end
end

function Mode.thought(player: string)
    local step = math.min(Game.now - thought_at, 1)
    thought_at = Game.now
    if Game.dead(player) then
        lost = true
        if base ~= nil then
            Days.cheer(base, -5)
            base.sick = math.min(base.sick, GERMS_LEFT)
        end
        wants_guide = false
        Outbreak.finish(if base == nil then "They got you before you had a home" elseif #bags > 0 then "They got you, and your bags. The base is still there" else "They got you. The base is still there")
        return
    end
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    if Guide.is_open() and part ~= "night" then
        return -- the day waits while you read
    end
    if wants_guide and not landing and not Travel.busy() and not Host.phone_is_out() and not Shop.is_open() and not (kit ~= nil and kit.busy()) then
        wants_guide = false
        if base ~= nil then
            base.guided = true
        end
        if Guide.open(next_step) and part ~= "night" then
            return
        end
    end
    if #queue > 0 and Game.now >= next_tell and not Shop.is_open() then
        next_tell = Game.now + TELL_EVERY
        Notices.say(table.remove(queue, 1) :: string)
    end
    if Game.now >= planks_at then
        planks_at = math.huge
        if Planks.ready ~= nil and not Planks.ready() then
            planks_at = Game.now + PLANKS_AGAIN
            Planks.load()
        end
    end
    look_inside(player)
    if part == "choosing" then
        choose(player, step)
        return
    elseif Goal.holding() then
        return
    elseif landing and not Travel.busy() then
        landing = false
        Travel.face(player, math.atan2(-(base.x - x), base.y - y))
    end
    local away = from_base(player)
    local up_there = away <= HOUSE and on_the_roof(x, y, z)
    local home = away <= HOUSE and not up_there
    if landing then
        return
    end
    if part == "night" and base.rv and ((base.road and Days.is_last(base)) or (not base.road and (Rv.inside(player) or Indoors.is_in()))) then
        if not Wheels.told_hides then
            Wheels.told_hides = true
            Notices.say(if base.road then "The last night is only won in a camp. Stop and make one" else "It stays night as long as you hide in the RV. Get out and defend your camp")
        end
    elseif part == "night" and up_there then
        if not told_roof then
            told_roof = true
            Notices.say("It stays night as long as you hide on the roof. Go down and defend your home")
        end
    else
        base.left -= step
    end
    run_clock()
    if Game.now >= next_marks then
        next_marks = Game.now + MARKS_EVERY
        mark_all()
    end
    if home and is_outside(x, y, z) then
        way_out = { x, y, z }
        if went_in ~= nil and Game.now >= went_in then
            Host.log("holdout: still outside after going in")
            Notices.say("The game keeps you out. Try again from the door")
        end
    end
    if went_in ~= nil and Game.now >= went_in then
        went_in = nil
    end
    explain(x, y, z)
    breathe(step, home)
    Germs.heal(step, home and air < 60)
    fever(player)
    Wheels.look_after_rv(player, x, y, z)
    Wheels.look_after_fires(player, x, y, z)
    Wheels.close_shop(player, away)
    look_after_people(player, x, y, z)
    if Yard.active(base) then
        Yard.guard(base, player)
    end
    if not base.road then
        Crew.think(base, player, away, part == "night", cfg.holdout_seen, with_you)
    end
    if home and #bags > 0 and Game.distance(x, y, 0, base.sx, base.sy, 0) < 8 then
        drop_off()
    end
    if searching ~= nil then
        local s = searching :: any
        if Game.distance(x, y, 0, s.site.x, s.site.y, 0) > STORE_WITHIN + 1.5 then
            searching = nil
            Notices.say("You left it there")
        elseif Game.now >= s.till then
            take_bag(s.site)
        end
    end
    if Game.now >= next_save and part == "day" then
        save()
    end
    if part == "day" then
        look_for_trouble(player, x, y)
        if Yard.active(base) and away <= ATTACK_NEAR then -- by day it keeps them out just the same
            for _, name in Walls.batter(base, player, step) do
                tell("They broke the " .. string.lower(name))
            end
        end
        if not dusk and base.left <= DUSK_AT then
            dusk = true
            Notices.warn(if base.road then "It gets dark in a minute. A camp would be good" elseif not home then "It gets dark in a minute. Time to go home" elseif base.open then "It gets dark in a minute. Is everybody at the fire?" else "It gets dark in a minute. Is everything boarded up?")
            if health_below(player, HURT) then
                tell("You are hurt. Eat something or take meds at your stash before they come")
            end
            if not home and #bags > 0 then
                target = { x = base.x, y = base.y, z = base.z }
            end
        end
        if fight == nil and away > ATTACK_NEAR and Game.now >= (Wheels.quiet_until or 0) then
            send(player, (if Wheels.field_fire ~= nil then 2 else 0) + math.min(cfg.max_zombies, math.ceil((1 + base.day / 4) * math.clamp(hard(), 0.5, 2))), 12)
        end
        if base.left <= 0 then
            fight = nil
            start_night()
        end
        return
    end
    for _, name in Walls.batter(base, player, step) do
        tell("They broke the " .. string.lower(name))
    end
    if away <= ATTACK_NEAR and not base.road then
        if Game.now - night_since < FIRST_AFTER then
            return
        elseif sent < attack then
            local most = math.min(2 + math.ceil(base.day / 2), 10, cfg.max_zombies, #Zombies.list + Wave.on_the_way() + attack - sent)
            send(player, most, math.max(1, 3 - base.day * 0.1), function(zombie)
                sent += 1
                if math.random() < math.min(0.05 * (base.day - 1), 0.3) then
                    Zombies.evolve(zombie)
                end
            end)
        elseif #Zombies.list == 0 then
            base.left = 0
        end
    else
        send(player, math.min(cfg.max_zombies, 2 + math.floor(base.day / 3)), 10)
    end
    if base.left <= 0 then
        morning()
    end
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode
end

local function object_for(spot: any, models: { string }, away: number)
    if spot.object == nil and away < OBJECT_FROM then
        for _, model in models do
            if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
                spot.object = Objects.create(model, spot.x, spot.y, spot.z)
                return
            end
        end
    elseif spot.object ~= nil then
        Objects.settle(spot.object)
    end
end

local next_smoke = 0.0

Events.on("tick", function(step)
    marks:tick()
    if landing and running() then
        dark = 1
    elseif dark > 0 then
        dark = math.max(0, dark - step)
    end
    local way = if running() and not landing then target else nil
    if way ~= nil then
        shows_way = true
        Route.to(way.x, way.y, way.z)
    elseif shows_way then
        shows_way = false
        Route.clear()
    end
    if not running() then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    local x, y = Game.position(player)
    if base ~= nil and part ~= "choosing" and x ~= nil then
        if not base.road then
            if not base.road then
                Walls.full = holds()
                require("@/core/joined_rare")("core/pounding").show(base.walls, holds())
            end
            if Wheels.stash_ok ~= base and Game.distance(x, y, 0, base.sx, base.sy, 0) < 30 then
                Wheels.check_stash() -- close by, where the game knows its streets
            end
            if base.open and not base.rv and interior ~= 0 and x ~= nil and Game.distance(x, y, 0, base.x, base.y, 0) < HOUSE then
                Wheels.move_in(player)
            end
            Walls.tick(base, if base.rv and not Yard.active(base) and Rv.inside(player) then math.huge else Game.distance(x, y, 0, base.x, base.y, 0))
        end
        Yard.tick(base, Game.distance(x, y, 0, base.x, base.y, 0))
        Indoors.tick(player, base.rv == true and not base.road and cfg.holdout_rv_in ~= "Off", x, y)
        Yard.you_in = Indoors.is_in()
        Furnish.most = if cfg.holdout_furnish == "Up to 12" then 12 else 24
        if Furnish.tick(base, player, Walls.up() and not base.road and cfg.holdout_furnish ~= "Off", part == "day" and not Indoors.is_in() and not Game.in_vehicle(player) and not Game.dead(player) and from_base(player) <= HOUSE) then
            save()
        end
        local o = Wheels.for_friends
        if o == nil then
            o = { pay = pay, save = save, gain = function(good: string, many: number)
                Days.gain(base, good, many)
            end }
            Wheels.for_friends = o
        end
        o.b, o.part, o.most = base, part, Furnish.most
        require("@/core/zombies").part("base/camp_host").tick(o)
        Fire.tick(player)
        for _, site in sites do
            if site.person == nil then
                object_for(site, { GOOD[site.good].model, GOOD[site.good].other }, Game.distance(x, y, 0, site.x, site.y, 0))
            end
        end
        local smoke = Game.now >= next_smoke
        next_smoke = if smoke then Game.now + 0.35 else next_smoke
        for place, spot in shown do
            local away = Game.distance(x, y, 0, spot.x, spot.y, 0)
            object_for(spot, if place.kind == "tank" then TANK_MODELS else NEST_MODELS, away)
            if smoke and away < TROUBLE_WITHIN then
                Puffs.add({ x = spot.x, y = spot.y, z = spot.z + 1, size = 1.6, thick = 0.6, life = 2.5, color = Look.BREATH_DEEP })
            end
        end
        if way ~= nil and Game.distance(x, y, 0, way.x, way.y, 0) < 8 then
            target = nil
        end
    end
    if base ~= nil and part ~= "choosing" and not cfg.holdout_shoppers and from_base(player) <= HOUSE then
        Game.call("PED::SET_PED_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
        Game.call("PED::SET_SCENARIO_PED_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
    end
    hint(player)
    if UseKey.pressed() then
        if part == "choosing" then
            if not landing then
                pick(player)
            end
        elseif not Goal.holding() and not landing then
            use(player)
        end
    end
end)

function Mode.stop()
    Hints.set(nil)
    Indoors.clear()
    Furnish.clear()
    Yard.you_in = false
    require("@/core/joined_rare")("core/infection").keeper = nil
    if base ~= nil then
        if to_place ~= nil then
            Days.gain(base, "wood", to_place.paid)
            to_place = nil
        end
        if part == "night" then
            base.left = 45 -- it is late in the day when you come back, not the middle of the night
        end
        save()
        Walls.hide(base)
    end
    clear_sites()
    for place, spot in table.clone(shown) do
        unmark(spot)
        shown[place] = nil
    end
    mark_home(false)
    Crew.clear()
    Fire.clear()
    if Wheels.field_fire ~= nil then
        Objects.remove(Wheels.field_fire)
        Wheels.field_fire = nil
    end
    Rv.remove(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    Companion.close()
    FreshAir.clear()
    Planks.unload()
    Wave.reset()
    with_you, store, landing, target, fight, boss, boss_of, searching = nil, nil, false, nil, nil, nil, nil, nil
    if shows_way then
        shows_way = false
        Route.clear()
    end
    if clock_before ~= nil then
        set_clock(clock_before.hour, clock_before.minute)
        clock_before = nil
    end
end
Events.on("unload", function()
    if clock_before ~= nil or shows_way then
        Mode.stop()
    end
    marks:cleanup()
end)

local sure_until = -math.huge
function Mode.start_over()
    if running() then
        Notices.say("End the game first")
    elseif Game.now > sure_until then
        sure_until = Game.now + 10
        Notices.say("Your base will be gone for good. Press it once more if you mean it")
    else
        sure_until = -math.huge
        Kept.forget()
        Notices.say("Forgotten. Next time you start with a new base")
    end
end

-- From the phone, which has to be put away first.
function Mode.explain()
    wants_guide = true
    if Host.phone_is_out() then
        Notices.say("Put your phone away, then it opens")
    end
end

function Mode.status(): string
    if base == nil then
        return "Looking for a base"
    end
    return string.format("%s, day %d, %s, %s left", base.name, base.day, many(#base.people, "person", "people"), many(Days.tanks_left(base), "tank", "tanks"))
end

local function clock(seconds: number): string
    local left = math.max(0, math.ceil(seconds))
    return string.format("%d:%02d", left // 60, left % 60)
end

function Mode.card(): any
    if part == "choosing" or base == nil then
        local x, y = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        local stats = { { "Zombies to clear", math.max(0, if #Zombies.list == 0 then 0 else TO_CLEAR - cleared) } }
        if store ~= nil and x ~= nil then
            table.insert(stats, 1, { "The store", string.format("%d m", Game.distance(x, y, 0, store[1], store[2], 0)) })
        end
        return { title = if moving then "Find a new base" else "Find a base", stats = stats }
    elseif part == "night" then
        return {
            title = if Days.is_last(base) then "The last night" else string.format("Night %d", base.day),
            stats = { { "Morning in", clock(base.left) }, { "Zombies left", math.max(0, attack - sent) + #Zombies.list }, if Walls.tin(base) then { "Gap", if #base.walls > 0 then "Shut" else "Open" } else { "Boards up", #base.walls }, { "Fresh air", if base.open then "Outdoors" else string.format("%d%%", math.ceil(air)) } },
        }
    elseif fight ~= nil then
        local left = math.max(0, needs(fight) - (worn[fight] or 0))
        return {
            title = if fight.kind == "tank" then "Tank of bad air" else "Infested place",
            stats = { { "Night in", clock(base.left) }, { "To take down", if left == 0 then "The big one" else left }, { "Bags", string.format("%d of %d", #bags, cfg.holdout_carry + (if with_you ~= nil then 1 else 0)) } },
        }
    end
    return {
        title = if base.road then "On the road" else string.format("Day %d", base.day),
        stats = {
            { "Night in", clock(base.left) },
            { "Bags", string.format("%d of %d", #bags, cfg.holdout_carry + (if with_you ~= nil then 1 else 0)) },
            if searching ~= nil then { "Searching", clock((searching :: any).till - Game.now) } elseif Walls.tin(base) then { "Scrap metal", base.stash.scrap } else { "Boards on you", base.boards },
            { "Tanks left", Days.tanks_left(base) },
        },
    }
end

function Mode.result(): any
    if base == nil then
        return { title = "No home yet", line = "Go into a building, and make it yours", stats = { { "Your kills", Score.kills }, { "Time", Score.time() } }, best = "-", new_best = false }
    end
    local best, beaten = Score.best("best_holdout", score())
    return {
        title = if won then "The air is yours" elseif lost then "Dragged home" else "See you tomorrow",
        line = if won then string.format("Chapter %d is won. There is more to do", base.chapter - 1) elseif practice then "That was a test run. This base is not kept" elseif lost then "Your base is saved. What you carried is not" else "Your base is saved and waits for you",
        stats = {
            { "Score", score() },
            { "Day", base.day },
            { "Nights held now", tally.nights },
            { "People", #base.people },
            { "Bags brought home", tally.bags },
            { "Places cleared", tally.nests + tally.tanks },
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

-- What the test runs can jump to; see core/trial.luau. A test run has a base of its own, which is not kept.
local function has_base(): boolean
    return part ~= "choosing"
end

Mode.trial = {
    settings = { holdout_way = MY_OWN, holdout_day = 180, holdout_night = 60, holdout_boards = 10, holdout_tanks = 1 },
    steps = {
        {
            name = "The closest store",
            run = function(player, try)
                local x, y = Game.position(player)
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
            name = "A base with a full stash",
            have = has_base,
            run = function(player, try)
                if part == "choosing" then
                    local x, y = Game.position(player)
                    local place = if x ~= nil and interior == 0 and try ~= nil and try <= 3 then Spots.closest(Stores :: any, x, y, 0, 60) else nil
                    if place ~= nil then
                        if try == 1 then
                            require("@/core/joined_2")("core/travel").to(player, place[1], place[2], place[3])
                        end
                        return false
                    end
                    claim(player, interior == 0)
                end
                for _, good in Kept.GOODS do
                    base.stash[good] = math.max(base.stash[good], 20)
                end
                base.boards, base.cred = math.max(base.boards, 8), math.max(base.cred, 1000)
                return true
            end,
        },
        {
            name = "Three people move in",
            needs = "A base with a full stash",
            run = function()
                while #base.people < 3 do
                    table.insert(base.people, Folk.make(base.people, not cfg.holdout_vents))
                end
                return true
            end,
        },
        {
            name = "Night",
            needs = "A base with a full stash",
            run = function()
                if part == "day" then
                    start_night()
                end
                return true
            end,
        },
        {
            name = "Morning",
            needs = "Night",
            run = function()
                if part == "night" then
                    sent = attack
                    base.left = 0
                end
                return part == "day"
            end,
        },
        {
            name = "The RV's yard",
            needs = "A base with a full stash",
            run = function(player, try)
                return Wheels.try_yard(player, try)
            end,
        },
        {
            name = "At an infested place",
            needs = "A base with a full stash",
            run = function(player, try)
                local nest = base.nests[1]
                if nest == nil then
                    return false, "There is none on the map"
                elseif try == 1 then
                    Travel.beside(player, nest.x, nest.y, nest.z, 25)
                end
                return try > 1
            end,
        },
        {
            name = "At a tank",
            needs = "A base with a full stash",
            run = function(player, try)
                local tank = base.tanks[1]
                if tank == nil then
                    return false, "There is none on the map"
                elseif try == 1 then
                    Travel.beside(player, tank.x, tank.y, tank.z, 25)
                end
                return try > 1
            end,
        },
    },
    win = function(player)
        if base == nil then
            claim(player, interior == 0)
        end
        chapter_won()
        Outbreak.finish("The tanks are off, and your base still stands")
    end,
    lose = function()
        lost = true
        Outbreak.finish("They got you. The base is still there")
    end,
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
