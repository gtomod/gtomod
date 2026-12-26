-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The open-world outbreak: a few people near you turn, and it runs until the air has had them all. The
-- goal is to lose as few people as you can until then.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local FOR_A_KILL, FOR_A_RESCUE = 100, 250 -- what counts for the score, won or lost
local FOR_THE_CITY = 1000 -- only when you save it
local FOR_THE_REST = 1500 -- and this times the share of "People you can lose" that you did not lose
local SEARCH_FOR = 30.0 -- seconds to look for someone to infect before giving up

Settings.number({ tab = "Outbreak", key = "first_zombies", label = "First zombies", help = "How many turn at the start.", default = 8, was = 3, min = 1, max = 15, step = 1, presets = { 1, 3, 5, 8, 11, 15 } })
Settings.number({ tab = "Outbreak", key = "outbreak_size", label = "Outbreak size", help = "How far from you people can turn. Larger lasts longer.", unit = " m", default = 80, min = 30, max = 150, step = 10, presets = { 50, 80, 110, 150 } })

Settings.number({ tab = "Outbreak", key = "goal_lost", label = "People you can lose", help = "One more, and the city is lost.", unit = " lost", default = 40, was = 30, min = 5, max = 200, step = 5, presets = { 10, 20, 30, 50, 100 } })
Settings.switch({ tab = "Outbreak", key = "play_on", label = "Keep playing after that", help = "The city is lost, but the outbreak goes on to its end.", default = false })

Settings.switch({ tab = "Outbreak", key = "fit_crowd", label = "Fit the crowd", help = "In a crowd you can lose more people. In an empty street, fewer.", default = true })

Settings.number({ tab = "Outbreak", key = "last_few", label = "Last few look further", help = "When only this many are left, they find people far away, and you. 0 is off.", default = 3, min = 0, max = 10, step = 1, presets = { 0, 1, 3, 5, 10 } })

local LAST_AFTER = 60.0 -- seconds before that can begin, as an outbreak may start with that few
local USUAL_CROWD = 20 -- people around at the start for which the settings are as they are
local CROWD_WITHIN = 45.0 -- metres
local LEAST, MOST = 0.65, 2.0 -- how far a crowd can change things
local QUIET = 0.75 -- with fewer than this part of the usual crowd some more zombies come
local COME_FOR, COME_EVERY, COME = 60.0, 12.0, 3 -- seconds in which they come, seconds between two, and how many

-- A zone larger than this, as far as the game lists people, has more than the first ones in it: they turn later, when
-- there are few left.
local OLD_SIZE = 50
local ONE_MORE_PER = 10 -- metres on top of that
local LATE_FOR, LATE_EVERY, LATE_SOON = 120.0, 10.0, 3.0 -- seconds in which they turn, between two, and when none are left
local TOP = 24 -- the most that "Most at once" can be

local search_until = 0.0
local place: { x: number, y: number, z: number }? = nil -- where it started
local late, next_late = 0, 0.0
local last_gone, waits_until = 0.0, 0.0
local ARRIVES_IN = 8.0 -- seconds for one who has to be brought in
local crowd = 1.0 -- times the usual one
local began, came = 0.0, 0
local you_died = false
local told_last = false

local rules: { [string]: any } = {}
local Mode: any = { finder = true, rules = rules }
local last_cause = "" -- what killed the last zombie

function Mode.start()
    Outbreak.phase = "searching"
    table.clear(rules)
    crowd, came, you_died, told_last = 1.0, 0, false, false
    place, late, next_late, last_gone, waits_until = nil, 0, 0.0, 0.0, 0.0
    -- With many first ones there has to be room for those they turn.
    rules.max_zombies = math.min(TOP, math.max(Settings.values.max_zombies, Settings.values.first_zombies + math.floor(Settings.values.max_zombies / 2)))
    rules.scan_zombies = if Settings.values.outbreak_size > OLD_SIZE then 2 else 1 -- they are further apart
    Wave.reset()
    search_until = Game.now + SEARCH_FOR
    Notices.say("Somebody opened a bad can of Vice Breeze")
end

-- How large it is, and where; see Outbreak.zone.
function Mode.zone(): (number, number?, number, number)
    if place == nil then
        return Settings.values.outbreak_size, nil, 0, 0
    end
    return Settings.values.outbreak_size, place.x, place.y, place.z
end

-- Whether some of the people in the zone have yet to turn.
local function more_to_come(): boolean
    return late < (Settings.values.outbreak_size - OLD_SIZE) / ONE_MORE_PER and Game.now - began < LATE_FOR and not Score.practice
end

local function turn_late(player: string)
    if place == nil or not more_to_come() or #Zombies.list >= Settings.values.first_zombies then
        next_late = math.max(next_late, Game.now + LATE_SOON)
        return
    elseif Game.now < (if #Zombies.list == 0 then math.min(next_late, last_gone + LATE_SOON) else next_late) then
        return
    end
    next_late = Game.now + LATE_EVERY
    late += 1
    if Zombies.infect_around(player, place.x, place.y, place.z, Settings.values.outbreak_size) then
        if #Zombies.list == 1 then
            Notices.say("Somebody else in the zone has it")
        end
    else
        Wave.tick(player, #Zombies.list + 1, 0)
        waits_until = Game.now + ARRIVES_IN
    end
end

-- How many people the city can lose this time.
local function limit(): number
    return if crowd == 1 then Settings.values.goal_lost else math.max(5, math.floor(Settings.values.goal_lost * crowd / 5 + 0.5) * 5)
end

function Mode.goal(): string
    return string.format("Stop them all before more than %d people are lost", limit())
end

local function look_around(player: string)
    if not Settings.values.fit_crowd or Score.practice then
        return
    end
    local x, y, z = Game.position(player)
    local first = Zombies.list[1] -- where they begin counts too, and that can be down the street
    local fx, fy, fz = nil, 0.0, 0.0
    if first ~= nil and Game.exists(first.ped) then
        fx, fy, fz = Game.position(first.ped)
    end
    local count = #Zombies.list
    for _, ped in Zombies.people() do
        local px, py, pz = nil, 0.0, 0.0
        if Game.exists(ped) and not Zombies.is_zombie(ped) then
            px, py, pz = Game.position(ped)
        end
        if px ~= nil and x ~= nil and (Game.distance(x, y, z, px, py, pz) < CROWD_WITHIN or (fx ~= nil and Game.distance(fx, fy, fz, px, py, pz) < CROWD_WITHIN)) then
            count += 1
        end
    end
    crowd = math.clamp(count / USUAL_CROWD, LEAST, MOST)
    rules.turn_percent = math.min(100, math.floor(Settings.values.turn_percent / math.sqrt(math.max(1, crowd)) + 0.5)) -- never more of them: new people keep coming
    rules.feed_seconds = math.floor(Settings.values.feed_seconds * math.max(1, crowd) + 0.5)
    Host.log(string.format("%d people around: you can lose %d, %d%% turn, a zombie is busy for %d s", count, limit(), rules.turn_percent, rules.feed_seconds))
end

function Mode.scanned(player: string)
    if Outbreak.phase ~= "searching" then
        return
    end
    if Zombies.infect_near(player, Settings.values.first_zombies, if Settings.values.outbreak_size > OLD_SIZE then Settings.values.outbreak_size else nil) > 0 then
        Outbreak.phase = "active"
        began = Game.now
        next_late = Game.now + LATE_EVERY
        local x, y, z = Game.position(player)
        if x ~= nil then
            place = { x = x, y = y, z = z }
        end
        look_around(player)
        Notices.say(string.format("%d infected. Run", #Zombies.list))
    elseif Game.now > search_until then
        Outbreak.finish("Nobody nearby to infect. Try somewhere busier")
    end
end

function Mode.thought(player: string)
    if Outbreak.phase == "active" and Game.dead(player) then
        you_died = true
        Outbreak.finish("They got you. The city is on its own now")
        return
    end
    if Outbreak.phase == "active" and crowd < QUIET and came < COME and Game.now - began < COME_FOR and #Zombies.list > 0 then
        Wave.tick(player, #Zombies.list + 1, COME_EVERY, function()
            came += 1
        end)
    end
    if Outbreak.phase == "active" and not Settings.values.play_on and Zombies.stats.killed > limit() then
        Outbreak.finish("Too many people died. The city is lost")
        return
    end
    if Outbreak.phase == "active" then
        turn_late(player)
        rules.look_far = Settings.values.last_few > 0 and #Zombies.list <= Settings.values.last_few and Game.now - began > LAST_AFTER and not more_to_come()
        if rules.look_far and not told_last and #Zombies.list > 0 then
            told_last = true
            Host.log(string.format("the last %d look further for people now", #Zombies.list))
        end
    end
    if Outbreak.phase == "active" and #Zombies.list == 0 and Zombies.stats.turned > 0 and not more_to_come() and Game.now >= waits_until then
        Outbreak.finish(string.format("The outbreak has burned out: %d turned, %d people lost", Zombies.stats.turned, Zombies.stats.killed))
    end
end

Events.on("died", function(_, cause)
    last_cause = cause
    last_gone = Game.now
end)

-- Says how the last of them went.
local function last_words(): string
    local dropped = 0
    for _, count in Zombies.stats.deaths do
        dropped += count
    end
    if last_cause == "air" then
        return "The air got the last of them"
    elseif Score.kills > 0 and Score.kills >= dropped then
        return "You got every single one of them"
    end
    return "The last of them is down"
end

local function score(): number
    local points = Score.extra + Score.kills * FOR_A_KILL + Score.freed * FOR_A_RESCUE
    local spare = 1 - Zombies.stats.killed / limit()
    if spare >= 0 and not you_died then
        points += FOR_THE_CITY + math.floor(FOR_THE_REST * spare / 10 + 0.5) * 10
    end
    return points
end

function Mode.card(): any
    return {
        title = "Outbreak",
        stats = {
            { "People lost", string.format("%d of %d", Zombies.stats.killed, limit()) },
            { "Zombies", #Zombies.list },
            { "People saved", Score.saved },
            { "Your kills", Score.kills },
        },
    }
end

function Mode.result(): any
    local stats = Zombies.stats
    local won = stats.killed <= limit() and not you_died
    local over = you_died or #Zombies.list == 0 or not (won or Settings.values.play_on) -- not when you ended it yourself
    local best, beaten = Score.best("best_outbreak", if over then score() else 0)
    if over and won then
        Score.did("won_outbreak")
    end
    return {
        title = if not over then "Called off" elseif won then "City saved" elseif you_died then "They got you" else "City lost",
        line = if not over then "Ended early, so it does not count" elseif won then last_words() elseif you_died then "The city is on its own now" else string.format("More than %d people died", limit()),
        stats = {
            { "Score", if over then score() else 0 },
            { "People saved", Score.saved },
            { "People lost", stats.killed },
            { "Your kills", Score.kills },
            { "Killed by the air", stats.deaths.air or 0 },
            { "People turned", stats.turned },
            { "Zombies evolved", stats.evolved },
            { "It lasted", Score.time() },
        },
        best = tostring(best),
        new_best = beaten,
    }
end

function Mode.status(): string
    if Outbreak.phase == "searching" then
        return "Looking for someone to infect"
    end
    return string.format("%d zombies, %d people lost", #Zombies.list, Zombies.stats.killed)
end

-- What the test runs can jump to; see core/trial.luau.
Mode.trial = {
    settings = { first_zombies = 5, air_seconds = 90, evolve_seconds = 0 },
    steps = {
        {
            name = "Zombies around you",
            have = function()
                return #Zombies.list > 0
            end,
            run = function(player, try)
                if try > 12 and Outbreak.phase == "searching" then -- nobody lives here, so bring some
                    Outbreak.phase = "active"
                end
                if try > 12 then
                    Wave.tick(player, 4, 1)
                    return #Zombies.list >= 3
                end
                return #Zombies.list > 0
            end,
        },
        {
            name = "One of them evolves",
            needs = "Zombies around you",
            run = function(_, try)
                if try == 1 then
                    Zombies.evolve_one()
                end
                return Zombies.stats.evolved > 0
            end,
        },
    },
    win = function()
        local none = #Zombies.list == 0
        Zombies.stats.killed = math.min(Zombies.stats.killed, limit())
        Zombies.gasp()
        if none then
            Outbreak.finish("The outbreak has burned out")
        end
    end,
    lose = function()
        local none = #Zombies.list == 0
        Zombies.stats.killed = limit() + 1
        Zombies.gasp()
        if none then
            Outbreak.finish("The outbreak has burned out")
        end
    end,
}

return Mode
