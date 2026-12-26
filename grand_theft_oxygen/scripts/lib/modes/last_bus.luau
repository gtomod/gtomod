-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Last Bus Out: drive a bus from stop to stop, pick up survivors and get them out of the city. One of them may
-- be infected. A cough from somewhere in the bus is the only clue; put the right one off before they turn.

local Cue = require("@/ui/cue")
local LINES = require("@/core/joined")("core/bus_lines")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Passengers = require("@/core/passengers")
local Ride = require("@/core/joined_2")("core/ride")
local Route = require("@/core/joined_2")("core/route")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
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
Settings.switch({ tab = "Last Bus Out", key = "bus_sit", label = "Passengers sit", help = "Try-out. Off: they stand in the aisle.", default = false })
Settings.number({ tab = "Last Bus Out", key = "bus_sit_up", label = "Sitting height", help = "Move the people who sit up or down, if they float or sink into the seats.", default = 0, min = -100, max = 100, step = 5, unit = " cm", presets = { -30, -15, 0, 15, 30 } })
Settings.number({ tab = "Last Bus Out", key = "bus_sit_in", label = "Sitting inward", help = "Move the people who sit away from the windows, or closer to them.", default = 0, min = -50, max = 50, step = 5, unit = " cm", presets = { -20, -10, 0, 10, 20 } })
Settings.number({ tab = "Last Bus Out", key = "bus_sit_on", label = "Sitting forward", help = "Move the people who sit to the front or the back, until they fit the seats.", default = 0, min = -100, max = 100, step = 5, unit = " cm", presets = { -40, -20, 0, 20, 40 } })
Settings.switch({ tab = "Last Bus Out", key = "bus_clear", label = "Clear the stop first", help = "People only get on once the zombies at the stop are down.", default = true })
number("bus_clear_range", "Zombies that count", "How far from the bus they still belong to the stop.", " m", 60, 10, 90, 5, { 15, 30, 60, 90 })
Settings.switch({ tab = "Last Bus Out", key = "bus_count", label = "Count the zombies left", help = "On the card at a stop, with an arrow when none is in view.", default = true })
Settings.switch({ tab = "Last Bus Out", key = "bus_words", label = "Cues on screen", help = "Large words: when to fight, when to get back in.", default = true })
Settings.switch({ tab = "Last Bus Out", key = "bus_voice", label = "Spoken cues", help = "The dispatcher says them. As loud as the radio volume under Police.", default = true })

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
            Sounds.at("cough.wav", bad.ped)
        end
        Notices.say(string.format("Somebody coughed %s. %s for the passenger list", Passengers.where(bad), UseKey.name()))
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
            Wave.tick(player, math.min(cfg.bus_zombies + reached, cfg.max_zombies), 3.0)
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
