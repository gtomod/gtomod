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
