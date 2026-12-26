-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Escort: find the scientist, keep him alive while you fetch three ingredients together, let him mix the cure
-- at a lab, and then pick how to get it into the air.
--
-- scientist.luau has his name and his lines, escort/ingredients.luau the ingredients, and escort/endings.luau
-- the ways it can end.

local Companion = require("@/core/joined")("core/companion")
local Endings = require("@/core/joined_modes")("escort/endings")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Hold = require("@/core/joined")("core/hold")
local Host = require("@/host")
local Ingredients = require("@/core/joined_modes")("escort/ingredients")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Places = require("@/core/joined_modes")("escort/places")
local Scientist = require("@/scientist")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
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

local function find(player: string, x: number, y: number, z: number)
    if Companion.distance(x, y, z) > FOUND_AT then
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
                thing.kind.tick(thing, player, Game.distance(x, y, z, thing.x, thing.y, thing.z))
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
        if Hold.tick(mix :: Hold.Hold, player) then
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
        Wave.tick(player, math.min(after_you, cfg.max_zombies), if stage == "mix" then WAVE_AT_THE_LAB else WAVE_EVERY)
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
        Notices.say(string.format("%s is down. Get to him within %d seconds", Scientist.name, cfg.escort_down))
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
