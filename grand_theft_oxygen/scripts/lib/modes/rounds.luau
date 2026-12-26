-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Rounds: zombies come at you from all sides, more and tougher every round. Clear round 10 and you win, and from
-- there on you can see how far you get. Kills
-- earn points and Bob the Dealer takes points for his goods. Guns kill here. The air does not, but
-- outdoors it weakens them, so a fight inside is a harder one.

local Bob = require("@/bob")
local Breeze = require("@/core/joined")("core/breeze")
local Dealer = require("@/core/joined")("core/dealer")
local Drops = require("@/core/joined")("core/drops")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Gear = require("@/core/joined")("core/gear")
local Goal = require("@/core/joined")("core/goal")
local Hits = require("@/core/hits")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Pantry = require("@/core/joined_2")("core/pantry")
local Pocket = require("@/core/joined_2")("core/pocket")
local Rules = require("@/core/rules")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")

local AWAY = 35.0 -- metres from you, out of sight where possible
local FIRST_AFTER = 8.0 -- seconds before the first round
local SPAWN_EVERY = 1.5
local HASTIER = 0.04 -- that much less rest between two holds with every round
local LEFT_BEHIND = 90.0 -- a zombie this far off comes back in somewhere closer
local STUCK_AFTER = 25.0 -- so does one that has got no closer for this long
local NO_ROOM = 20.0 -- seconds between hints when there is nowhere for them to come from
local FASTER = 3 -- percent a round
local FASTEST = 150 -- percent of the speed setting
local EVOLVED_FROM = 3 -- from this round on, some have evolved
local EVOLVED_WORTH = 3 -- times the points
local WEAKEN_EVERY = 1.0
local WEAKEN = 0.02 -- part of its health a zombie loses each time it is outdoors
local WEAKEST = 0.4 -- and what the air leaves it

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = "Rounds", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

local START_POINTS = 0.8 -- of what plain kills in the rounds you skip would have earned
local DEARER_AFTER = 5 -- the last round at the plain price

number("round_win", "Win after round", "Clear this round to win. After that you can play on. 0 is never.", "", 10, 0, 50, 1, { 0, 5, 10, 15, 20 })
number("round_start", "Start on round", "You get points for the rounds you skip. Best scores only count from round 1.", "", 1, 1, 20, 1, { 1, 5, 10, 15 })
Settings.number({ tab = "Rounds", key = "round_first", label = "Zombies in round 1", help = "How many come at you to start with.", unit = "", default = 4, was = 6, min = 1, max = 30, step = 1, presets = { 2, 4, 8, 15 } })
number("round_more", "More each round", "Added to the count every round.", "", 3, 0, 15, 1, { 0, 2, 3, 5, 10 })
number("round_tougher", "Tougher each round", "Health added every round.", "%", 12, 0, 50, 1, { 0, 6, 12, 25, 50 })
number("round_break", "Break between rounds", "Time to shop. The clock stops while you do.", " s", 20, 5, 90, 5, { 10, 20, 30, 60 })
Settings.switch({ tab = "Rounds", key = "round_air", label = "Outdoor air weakens them", help = "They lose up to 60% of their health out in the open, and none inside.", default = true })
Settings.number({ tab = "Rounds", key = "round_bites", label = "Bites get worse", help = "How much more a bite hurts you, for every round that is over.", unit = "%", default = 0, was = 3, min = 0, max = 25, step = 1, presets = { 0, 3, 5, 10 } })
number("price_growth", "Food and water cost more", "How much their price goes up every round. So you cannot live on them.", "%", 15, 0, 100, 5, { 0, 15, 30, 50 })
number("price_late", "Bob's prices after round 5", "Added every round, except for food and water, which rise by themselves.", "%", 10, 0, 50, 5, { 0, 10, 20, 30 })
number("points_kill", "Points for a kill", "Evolved zombies are worth three times as much.", "", 100, 0, 1000, 10, { 50, 100, 200, 500 })
number("points_melee", "Points for a melee kill", "For anything you swing, fists too.", "", 200, 0, 1000, 10, { 100, 200, 400, 1000 })
number("points_headshot", "Extra for a headshot", "On top of the points for the kill.", "", 100, 0, 1000, 10, { 0, 50, 100, 200 })
number("points_growth", "Points grow each round", "Every kill is worth this much more per round.", "%", 10, 0, 100, 5, { 0, 10, 25, 50 })

local cfg = Settings.values

local round = 0
local points = 0
local earned_all = 0 -- spent ones too
local to_come = 0 -- still to appear this round
local evolved_to_come = 0
local coming = 0
local fighting = false
local taken = false -- you ended it as a win
local lost = false -- they got you, so it was not you who ended it
local next_round = 0.0
local next_spawn = 0.0
local next_hint = 0.0
local next_weaken = 0.0
local seen: { [Zombies.Zombie]: { distance: number, at: number } } = {}
local game = 0 -- so a zombie that arrives late does not land in the next game

local rules: { [string]: any } = {}
local Mode: any = { rules = rules }

local function set_rules()
    local past = round - 1
    rules.limit_on = false
    rules.police_come = false
    rules.bulletproof = false
    rules.hunt_you = true
    rules.turn_percent = 0
    rules.evolve_seconds = 0
    rules.air_seconds = math.huge
    rules.lose_radius = LEFT_BEHIND
    rules.health_percent = cfg.health_percent * (1 + math.max(past, 0) * cfg.round_tougher / 100)
    rules.speed_percent = cfg.speed_percent * math.min(100 + math.max(past, 0) * FASTER, FASTEST) / 100
    rules.bite_damage = cfg.bite_damage * (1 + math.max(past, 0) * cfg.round_bites / 100) * (if Gear.plugs then 0.5 else 1)
    rules.hold_rest = math.max(1, cfg.hold_rest * (1 - math.max(past, 0) * HASTIER))
end
set_rules()

local function rest(seconds: number)
    fighting = false
    next_round = Game.now + seconds
end

local function begin_round()
    round += 1
    set_rules()
    fighting = true
    to_come = cfg.round_first + (round - 1) * cfg.round_more
    evolved_to_come = if round >= EVOLVED_FROM then math.floor(round / EVOLVED_FROM) else 0
    next_spawn = Game.now
    Pantry.restock()
    Notices.say(string.format("Round %d: %d zombies", round, to_come))
    Events.fire("round", round)
end

local function came_in(z: Zombies.Zombie)
    if evolved_to_come > 0 and to_come + coming < evolved_to_come * 2 then -- towards the end of the round
        evolved_to_come -= 1
        Zombies.evolve(z)
    end
end

local function send_one(player: string)
    local x, y, z = Spots.near(player, AWAY, true)
    if x == nil then
        -- Nowhere to put one, so somebody here will have to do.
        if Zombies.infect_near(player, 1) > 0 then
            to_come -= 1
            came_in(Zombies.list[#Zombies.list])
        elseif Game.now >= next_hint then
            next_hint = Game.now + NO_ROOM
            Notices.say("They cannot get to you here. Try outside")
        end
        return
    end
    to_come -= 1
    coming += 1
    local this_game = game
    Zombies.spawn(x, y, z, function(zombie)
        if this_game ~= game then
            return
        end
        coming -= 1
        if zombie == nil then
            to_come += 1
            next_spawn = Game.now + SPAWN_EVERY * 2
        else
            came_in(zombie)
        end
    end)
end

-- True for one that has been getting no closer, such as behind a fence.
local function is_stuck(z: Zombies.Zombie, player: string): boolean
    local x, y, height = Game.position(z.ped)
    local px, py, pz = Game.position(player)
    if x == nil or px == nil then
        return false
    end
    local away = Game.distance(x, y, height, px, py, pz)
    local last = seen[z]
    if last == nil or away < last.distance - 3 or away < 12 then
        seen[z] = { distance = away, at = Game.now }
        return false
    end
    return Game.now - last.at > STUCK_AFTER
end

local function price(item: any): number
    local more = if item.rises then math.max(round - 1, 0) * cfg.price_growth / 100 else math.max(round - DEARER_AFTER, 0) * cfg.price_late / 100
    return math.floor(item.price * (1 + more) * (Rules.values.prices or 1) / 10 + 0.5) * 10
end

local function buy(item: any): (boolean, string)
    local cost = price(item)
    if points < cost then
        return false, string.format("You are %d points short", cost - points)
    end
    local sold, words = Pocket.give(item, Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if sold then
        points -= cost
        set_rules()
        Host.log("sold: " .. item.name)
    end
    return sold, words
end

-- What Bob asks for the same thing.
local function item_that(does: string): any
    for _, item in Bob.sells do
        if item.does == does then
            return item
        end
    end
    return { name = does, price = 200, does = does, rises = true }
end

local function machine_price(does: string): number
    return price(item_that(does))
end

local function buy_from_machine(does: string): boolean
    local sold, words = buy(item_that(does))
    Notices.say(words)
    return sold
end

local function points_now(): number
    return points
end

local function spend(amount: number)
    points -= amount
end

local function weaken()
    for _, z in Zombies.list do
        local inside = z.air_use < 1 -- set by the stale air add-on
        if inside or not Game.exists(z.ped) or Game.dead(z.ped) then
            continue
        end
        local full = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", z.ped)
        local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped)
        if type(full) == "number" and type(now) == "number" and now > full * WEAKEST then
            Hits.wither(z, math.max(1, math.min(full * WEAKEN, now - full * WEAKEST)))
        end
    end
end

-- What you have when you start later on.
local function points_for_skipping(rounds: number): number
    local sum = 0
    for i = 1, rounds do
        sum += (cfg.round_first + (i - 1) * cfg.round_more) * cfg.points_kill * (1 + (i - 1) * cfg.points_growth / 100)
    end
    return math.floor(sum * START_POINTS / 50 + 0.5) * 50
end

function Mode.start()
    game += 1
    round, points, earned_all, to_come, evolved_to_come, coming = 0, 0, 0, 0, 0, 0
    taken, lost = false, false
    table.clear(seen)
    Gear.clear()
    Pocket.clear()
    Drops.open()
    Breeze.open()
    set_rules()
    local skips = if Score.practice then 0 else cfg.round_start - 1
    if skips > 0 then
        round = skips
        points = points_for_skipping(skips)
        Score.easy = true -- so no best score
        rest(cfg.round_break + FIRST_AFTER)
        Notices.say(string.format("Round %d comes next. You have %d points for Bob", skips + 1, points))
    else
        rest(FIRST_AFTER)
        Notices.say("They are coming for you. Get ready")
    end
    Dealer.open({
        title = Bob.name,
        items = Bob.sells,
        points = function()
            return points
        end,
        price = price,
        buy = function(item)
            local _, words = buy(item)
            return words
        end,
    })
end

function Mode.goal(): string
    return if cfg.round_win > 0 then string.format("Clear round %d. Kills earn points for Bob's shop", cfg.round_win) else "Nobody wins this. See how many rounds you last"
end

local function left_now(): number
    return to_come + coming + #Zombies.list
end

local function take_the_win()
    taken = true
    Outbreak.finish(string.format("You cleared round %d. The city owes you one", round))
end

function Mode.thought(player: string)
    if Game.dead(player) then
        Host.log(string.format("lost in round %d: %d points earned, %d left, %d kills, %d still to beat", round, earned_all, points, Score.kills, left_now()))
        lost = true
        Outbreak.finish(string.format("They got you in round %d", round))
        return
    elseif Goal.holding() then
        next_round = math.max(next_round, Game.now + 3) -- time to pick, and to get ready
        return
    end
    if cfg.round_air and Game.now >= next_weaken then
        next_weaken = Game.now + WEAKEN_EVERY
        weaken()
    end
    if not fighting then
        if Shop.is_open() then
            next_round = math.max(next_round, Game.now + 3)
        elseif Game.now >= next_round then
            begin_round()
        end
        return
    end
    if to_come > 0 and #Zombies.list + coming < cfg.max_zombies and Game.now >= next_spawn then
        next_spawn = Game.now + SPAWN_EVERY
        send_one(player)
    end
    if to_come == 0 and coming == 0 and #Zombies.list == 0 then
        Host.log(string.format("round %d over: %d points earned so far, %d left, %d kills", round, earned_all, points, Score.kills))
        Notices.say(string.format("Round %d survived. Next in %d seconds", round, cfg.round_break))
        rest(cfg.round_break)
        if cfg.round_win > 0 and round >= cfg.round_win then
            Goal.win("won_rounds", string.format("Round %d cleared", round), take_the_win)
        end
    end
end

function Mode.stop()
    game += 1
    table.clear(seen)
    Dealer.close()
    Pantry.restock()
    Gear.clear()
    Pocket.clear()
    Drops.clear()
    Breeze.close()
end

function Mode.status(): string
    return if round == 0 then "Starting" else string.format("Round %d, %d points", round, points)
end

function Mode.card(): any
    local next_stat = if fighting then { "Zombies left", left_now() } else { "Next round in", math.max(0, math.ceil(next_round - Game.now)) }
    return {
        title = if round == 0 then "Get ready" elseif cfg.round_win > 0 and not Goal.won then string.format("Round %d of %d", round, cfg.round_win) else string.format("Round %d", round),
        stats = { { "Points", points }, next_stat, { "Kills", Score.kills }, if Gear.armor > 0 then { "Armor", math.ceil(Gear.armor) } else { "Headshots", Score.headshots } },
    }
end

local AS_GOOD_AS_WON = 10 -- the round that counts as beating a preset, also when you don't clear it

function Mode.result(): any
    local best, beaten = Score.best("best_round", round)
    local most, more = Score.best("best_points", earned_all)
    if round >= AS_GOOD_AS_WON then
        Score.beat_it()
    end
    return {
        title = if taken then "You win!" else string.format("Round %d", round),
        line = if taken then string.format("You cleared round %d", round) elseif Goal.won then "You had won already" elseif lost then "The zombies got you in the end" else "You ended it yourself",
        stats = {
            { "Points earned", earned_all },
            { "Points left", points },
            { "Kills", Score.kills },
            { "Headshots", Score.headshots },
            { "Melee kills", Score.melee },
            { "People lost", Zombies.stats.killed },
            { "People saved", Score.saved },
            { "Time survived", Score.time() },
        },
        best = string.format("round %d, %d points", best, most),
        new_best = beaten or more,
        why_uncounted = if cfg.round_start > 1 then "You did not start at round 1, so no best score" else nil,
    }
end

-- What a kill is worth, and the words for it.
local function worth(z: Zombies.Zombie, kill: Hits.Kill): (number, string)
    local earned = if kill.melee then cfg.points_melee else cfg.points_kill
    local words = if kill.melee then "melee" elseif kill.splash then "splash" else "kill"
    if kill.headshot then
        earned += cfg.points_headshot
        words = "headshot"
    end
    if z.worth > 0 then
        earned += z.worth
        words = "jackpot"
    end
    if z.evolved then
        earned *= EVOLVED_WORTH
        words ..= ", evolved"
    end
    return math.floor(earned * (1 + (round - 1) * cfg.points_growth / 100) + 0.5), words
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end

Events.on("died", function(z, cause)
    seen[z] = nil
    if running() and cause == "lost" then
        to_come += 1
        if z.evolved then
            evolved_to_come += 1
        end
    end
end)
Events.on("killed", function(z, kill)
    if running() then
        local earned, words = worth(z, kill)
        if Drops.points_times() > 1 then
            earned *= Drops.points_times()
            words ..= ", double"
        end
        points += earned
        earned_all += earned
        Events.fire("gain", string.format("+%d  %s", earned, words))
        Drops.roll(z.ped)
    end
end)
Events.on("tick", function(step)
    Dealer.tick(step)
    if running() then
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(player) and not Game.dead(player) then
            Pantry.tick(player, machine_price, buy_from_machine)
            if not Breeze.tick(player, points_now, spend) then
                Pocket.tick()
            end
        end
    end
end)
Events.on("unload", Dealer.unload)

Zombies.add_rule(function(z)
    if running() and is_stuck(z, Game.call("PLAYER::PLAYER_PED_ID", "->h")) then
        return "lost"
    end
    return nil
end)

Settings.action({
    tab = "Rounds",
    key = "talk_to_bob",
    label = "Shop with " .. Bob.name,
    help = "The same as his button in the game. Stand next to him first.",
    run = Dealer.ask,
    closes = true,
})

-- What the test runs can jump to; see core/trial.luau.
local function jump_to(wanted_round: number): () -> boolean
    return function()
        game += 1 -- those on their way are for the round before
        coming = 0
        for _, z in table.clone(Zombies.list) do
            Zombies.remove(z)
        end
        table.clear(seen)
        round = wanted_round - 1
        begin_round()
        return true
    end
end

Mode.trial = {
    settings = { round_first = 4, round_more = 1, round_break = 30 },
    steps = {
        { name = "Round 1", run = jump_to(1) },
        {
            name = "Bob's shop, with 10,000 points",
            run = function(_, try)
                if try == 1 then
                    jump_to(math.max(round, 1))()
                    to_come = 0
                    points += 10000
                    rest(120)
                end
                return Dealer.is_here()
            end,
        },
        {
            name = "The power-up cans",
            run = function(player, try)
                if try == 1 then
                    jump_to(math.max(round, 1))()
                    Drops.put_all(player)
                end
                return Drops.count() > 0
            end,
        },
        {
            name = "The Vice Breeze machine, with 10,000 points",
            run = function(_, try)
                if try == 1 then
                    jump_to(math.max(round, 1))()
                    to_come = 0
                    points += 10000
                    rest(120)
                    Breeze.now()
                end
                return Breeze.ready()
            end,
        },
        { name = "Round 5", run = jump_to(5) },
        { name = "Round 10", run = jump_to(10) },
        {
            name = "The last round before the win",
            run = function()
                jump_to(math.max(cfg.round_win, 1))()
                to_come, evolved_to_come = 1, 0
                return true
            end,
        },
        { name = "Round 20", run = jump_to(20) },
    },
    win = function()
        round = math.max(round, cfg.round_win, 1)
        take_the_win()
    end,
    lose = function()
        lost = true
        Outbreak.finish(string.format("They got you in round %d", round))
    end,
}

return Mode
