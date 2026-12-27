-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Free Roam: the air is good for zombies here, so they stay until somebody stops them. Every bite of theirs claims the land
-- around it, and it is on the map. It also spreads by itself where you are not, only on the map: people and zombies are only
-- there around you, so when you come to zombie land, zombies are waiting in it. Kill enough of them and that piece is clean.
-- All of it clean wins. When they hold too much of Leonida, they win. With `roam_stakes` off, nobody does: it can go on until
-- all of Leonida is theirs, and the city falls with it. See roam/city.luau and roam/haven.luau.
--
-- The other Vice City is the same without a winner, but much of it is theirs when you arrive, it stays dark, and its land is
-- kept apart. You get there from a home, see addons/home.luau, or from the phone.

local Events = require("@/core/events")
local City = require("@/core/joined_modes")("roam/city")
local Game = require("@/core/game")
local Goal = require("@/core/joined")("core/goal")
local Haven = require("@/core/joined_modes")("roam/haven")
local Host = require("@/host")
local Land = require("@/core/land")
local Look = require("@/core/joined_screens")("ui/look")
local Night = require("@/core/joined_tricks")("mutators/night_shift")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local TAB = "Free Roam"
local KEY, KEY_FREE = "roam_land", "roam_land_free" -- where the land is saved, with win and lose and without
local KEY_OTHER = "roam_land_other" -- and that of the other Vice City
local LOOK_EVERY = 0.5
local SEEDS = 3 -- places that are theirs when a new one starts
local SEED_AWAY = 350.0 -- metres
local NOT_NEAR = 220.0 -- metres from you, within which land only changes by bites and kills
local LEFT_BEHIND = 130.0 -- metres; zombies this far off stay behind as land
local COMES_EVERY = 1.5
local COUNTS_NEAR = 40.0 -- metres outside zombie land at which a kill still counts for it
local AGAIN_AFTER = 45.0 -- seconds of a clean city before they are back, once you have won or nobody can
local SAYS_EVERY = 20.0
local WARN_AT = 0.75 -- of what they may hold
local TRIES = 2 -- to take a piece of land in one look, while the city falls
local FILL_WIDE, FILL_FAR = 900.0, 9000.0 -- metres: one piece of land there when you arrive, and how far they go
local FILL_TRIES = 400
local FILL_FREE = 1200.0 -- metres around where you arrive that are left alone
local OWED_MOST = 40.0 -- squares it may be behind
local FALLEN = 97 -- percent of Leonida that count as all of it; from there on nowhere is left out
local TELLS_EVERY = 1.0

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = TAB, key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

Settings.switch({ tab = TAB, key = "roam_stakes", label = "Win and lose", help = "Off: just roam. The land still changes hands, and nobody wins.", default = true })
number("roam_lose", "They win with", "How much of Leonida they may hold.", "%", 3, 1, 50, 1, { 2, 3, 5, 10, 25 })
Settings.switch({ tab = TAB, key = "roam_air", label = "Air doesn't hurt them", help = "Off: they burn out in the open air, as in the other modes.", default = true })
number("roam_first", "Zombies at first", "Around you, when it starts.", "", 4, 0, 20, 1, { 0, 2, 4, 8 })
number("roam_zombies", "Zombies in their land", "How many are around you in it.", "", 8, 1, 24, 1, { 4, 8, 12, 16 })
number("roam_clear", "Kills to clear a place", "Then that piece of land is clean.", "", 8, 1, 50, 1, { 4, 8, 12, 20 })
number("roam_radius", "A bite claims", "In every direction.", " m", 150, 100, 500, 50, { 100, 150, 200, 300 })
number("roam_spread", "It spreads every", "By itself, away from you. 0 is never.", " s", 20, 0, 300, 5, { 0, 10, 20, 40, 90 })
number("roam_clean", "Stays clean for", "Bites claim nothing there until then.", " s", 60, 0, 600, 10, { 0, 30, 60, 120, 300 })
Settings.switch({ tab = TAB, key = "roam_keep", label = "Keep it between games", help = "Off starts every game with a new outbreak.", default = true })
number("roam_full", "All of Leonida falls in", "With Win and lose off. 0: it only spreads as set above, to about a quarter.", " min", 90, 0, 480, 10, { 0, 30, 60, 90, 180 })
Settings.switch({ tab = TAB, key = "roam_empties", label = "The city empties", help = "With Win and lose off: fewer drivers and people the more land they hold.", default = true })
number("roam_drivers", "Drivers at the end", "How much of the traffic is left when they hold everything.", "%", 3, 0, 100, 1, { 0, 3, 10, 25, 50 })
number("roam_people", "People at the end", "How many still walk about when they hold everything.", "%", 15, 0, 100, 5, { 0, 5, 15, 30, 50 })
number("roam_cars", "Cars left behind", "Around you at most, once the city has fallen. 0 is none.", "", 8, 0, 16, 1, { 0, 4, 8, 12, 16 })
number("roam_radio", "Radio calls at the end", "The time between two when they hold everything.", " s", 240, 15, 900, 15, { 15, 60, 120, 240, 600 })
number("roam_haven", "Survivors are called at", "How much they hold when the radio sends you somewhere. 0 is never.", "%", 50, 0, 95, 5, { 0, 25, 50, 75 })
number("roam_haven_for", "That place is safe for", "Then it falls, and there is another.", " min", 5, 1, 60, 1, { 2, 5, 10, 20 })
number("roam_marks", "How many on the map", "Circles of zombie land, the closest ones. 0 is none.", "", 40, 0, 100, 10, { 0, 20, 40, 100 })

number("other_held", "Theirs in the other city", "How much of the other Vice City is zombie land when you first get there.", "%", 40, 0, 95, 5, { 0, 20, 40, 60, 80 })
number("other_near", "Zombies on arrival", "In the other Vice City. 0: you have to look for them.", "", 4, 0, 20, 1, { 0, 2, 4, 8, 12 })
number("other_quiet", "They come after", "A moment to look around there first.", " s", 12, 0, 120, 2, { 0, 6, 12, 30, 60 })
Settings.switch({ tab = TAB, key = "other_dark", label = "Night in the other city", help = "It stays night in the other Vice City until you go home.", default = true })

local cfg = Settings.values
local marks = Host.new_map_marks()
local rules: { [string]: any } = {}
local Mode: any = { rules = rules, finder = true }
Mode.to_other = false -- the next start is in the other Vice City
Mode.other = false -- you are there

-- Whether somebody can win.
local function stakes(): boolean
    return cfg.roam_stakes and not Mode.other
end

local cleared = 0 -- pieces of land
local kills_here = 0
local cleaning: { x: number, y: number, count: number }? = nil -- the place that is being taken back
local inside = false -- in zombie land
local clean_places: { { x: number, y: number, until_at: number } } = {} -- where bites claim nothing for now
local where: { x: number, y: number, away: number, mark: number? }? = nil -- the closest zombie land
local next_look, next_spread, next_word = 0.0, 0.0, 0.0
local clean_since: number? = nil
local began = false -- the first land is there
local warned = false
local ending, ending_line = "", ""
local fallen = false -- it was said that all of it is theirs
local owed = 0.0 -- squares that should have fallen by now
local thought_at, next_tell = 0.0, 0.0
local floods = 0
local filling = 0 -- pieces of land still to be tried, before you have arrived
local finds_you_at: number? = nil -- in the other Vice City, for those who stay where they arrive
local dark = false
local shown = false -- a test run looks at the falling city, whatever the settings are

-- How far the city has fallen, from 0 to 1.
local function level(): number
    return if (shown or not stakes()) and cfg.roam_empties then Land.share() / 100 else 0
end

local function calls(): boolean
    return (shown or not stakes()) and cfg.roam_haven > 0 and Land.share() >= cfg.roam_haven
end

local way: Land.Way = {
    key = KEY,
    on = true,
    keep = true,
    radius = function()
        return cfg.roam_radius
    end,
    fades = function()
        return 0
    end,
    marks = function()
        return cfg.roam_marks
    end,
    says = function(name, percent)
        return if percent >= 100 then string.format("Zombies hold all of %s", name) else string.format("Zombies hold %d%% of %s", percent, name)
    end,
}

local function set_rules()
    rules.limit_on = false
    rules.lose_radius = LEFT_BEHIND
    rules.air_seconds = if cfg.roam_air then math.huge else nil
end
set_rules()

local function unmark()
    if where ~= nil and where.mark ~= nil then
        marks:remove_blip(where.mark)
    end
    where = nil
end

function Mode.goal(): string?
    return if stakes() then string.format("Clear all zombie land before they hold %d%% of Leonida", cfg.roam_lose) else nil
end

function Mode.start(player: string)
    Mode.other, Mode.to_other = Mode.to_other, false
    filling = 0
    cleared, kills_here, inside, began, warned = 0, 0, false, false, false
    clean_since, cleaning = nil, nil
    table.clear(clean_places)
    next_look, next_spread, next_word = 0.0, Game.now + cfg.roam_spread, 0.0
    ending, ending_line = "You called it a day", "Zombie land stays where it is"
    fallen, owed, thought_at, next_tell, shown, floods = false, 0, Game.now, 0, false, 0
    set_rules()
    way.keep = cfg.roam_keep
    way.key = if Mode.other then KEY_OTHER elseif stakes() then KEY else KEY_FREE
    if way.key == KEY_FREE and Host.load(KEY_FREE) == nil then -- from before the two were apart
        local old = Host.load(KEY)
        if type(old) == "string" then
            Host.save(KEY_FREE, old)
        end
    end
    unmark()
    Wave.reset()
    Land.start(Score.practice, way)
    finds_you_at = if Mode.other and cfg.other_near > 0 then Game.now + cfg.other_quiet else nil
    dark = Mode.other and cfg.other_dark
    if dark then
        Night.start()
    end
    if Mode.other then
        Notices.say("This is the other Vice City. Here the zombies are winning")
    elseif Land.circles() == 0 then
        Notices.say("The air is good for them today. Stop them before they spread")
    else
        Notices.say("The zombies still hold land from last time. It is on your map")
    end
end

-- A new outbreak: a few of them around you, and a few places not far off.
local function seed(player: string)
    local x, y = Game.position(player)
    if x == nil then
        return
    end
    if not Mode.other then -- there, you get a moment to look around; see find_you
        Zombies.infect_near(player, cfg.roam_first)
        Land.claim(x, y)
    end
    local turn = math.random() * math.pi * 2
    for i = 1, SEEDS - 1 do
        for try = 0, 5 do
            local a = turn + (i / SEEDS + try / 7) * math.pi * 2
            local sx, sy = x + math.cos(a) * SEED_AWAY, y + math.sin(a) * SEED_AWAY
            if Land.district(sx, sy) ~= nil then
                Land.claim(sx, sy)
                break
            end
        end
    end
    Host.log(string.format("roam: a new outbreak, %d places", Land.circles()))
end

-- The land that is theirs can be far from where you arrive. So the place where you are becomes theirs too, with the first of
-- them near you; more keep coming, as anywhere in zombie land.
local function find_you(player: string)
    local x, y = Game.position(player)
    if x == nil or Haven.at(x, y) then
        return
    end
    finds_you_at = nil
    if not Land.owns(x, y) then
        Land.claim(x, y)
        next_look = 0.0
    end
    local some = Zombies.infect_near(player, math.max(0, cfg.other_near - #Zombies.list))
    Host.log(string.format("roam: they find you, %d turned near you, %d about", some, #Zombies.list))
    Notices.say("They know that you are here")
end

-- Pieces all over, so that much of the other city is theirs from the start. A few at a time, for they cost time to count.
local function fill(player: string)
    filling -= 1
    local x, y = Game.position(player)
    if x == nil or Land.share() >= cfg.other_held then
        filling = 0
        return
    end
    local turn, away = math.random() * math.pi * 2, FILL_FAR * math.sqrt(math.random())
    local fx, fy = -3000 + math.cos(turn) * away, math.sin(turn) * away
    if (fx - x) ^ 2 + (fy - y) ^ 2 > FILL_FREE ^ 2 and Land.district(fx, fy) ~= nil then
        Land.flood(fx, fy, FILL_WIDE)
    end
end

local function take_the_win()
    ending, ending_line = "Clean city!", "Not one piece of land is theirs"
    Outbreak.finish("All of Leonida is clean. You did it")
end

local function lost()
    ending, ending_line = "City lost", string.format("They hold %s of Leonida", Land.words(Land.share()))
    local reason = string.format("The zombies hold %s of Leonida. They win", Land.words(Land.share()))
    Outbreak.finish(reason)
    Land.lose_all() -- so the next game is a new one
end

local function clean(player: string)
    local x, y = Game.position(player)
    if x == nil then
        return
    end
    if not inside then -- the fight ended just outside
        local cx, cy, away = Land.closest(x, y)
        if cx == nil or away > COUNTS_NEAR then
            return
        end
        x, y = cx, cy
    end
    kills_here = 0
    cleaning = { x = x :: number, y = y, count = 0 }
end

-- A few circles a frame, because each has a lot of squares to count.
local function go_on_cleaning()
    local at = cleaning :: { x: number, y: number, count: number }
    local some = Land.take_back(at.x, at.y)
    at.count += some
    if some > 0 then
        return
    end
    cleaning = nil
    local n = at.count
    if n == 0 then
        return
    end
    cleared += n
    if cfg.roam_clean > 0 then
        table.insert(clean_places, { x = at.x, y = at.y, until_at = Game.now + cfg.roam_clean })
    end
    next_look = 0.0
    Events.fire("gain", string.format("+%d  land", n))
    Host.log(string.format("roam: cleared %d, %d circles left, %.2f%% of Leonida", n, Land.circles(), Land.share()))
    if Land.circles() > 0 then
        Notices.say("This place is clean. The next one is on your map")
    end
end

local function look(player: string)
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local cx, cy, away = Land.closest(x, y)
    local was = inside
    inside = cx ~= nil and away < 0 and not Haven.at(x, y)
    if cx == nil then
        unmark()
        return
    end
    local mark = if where ~= nil then where.mark else nil
    if mark ~= nil and (inside or where == nil or where.x ~= cx or where.y ~= cy) then
        marks:remove_blip(mark)
        mark = nil
    end
    if mark == nil and not inside then
        mark = marks:add_coord_blip(cx, cy, z, { color = Host.MARK_YELLOW, scale = 1.1 })
    end
    where = { x = cx, y = cy, away = away, mark = mark }
    if inside and not was then
        kills_here = 0
        if Game.now >= next_word then
            next_word = Game.now + SAYS_EVERY
            Notices.say(string.format("This is zombie land. Kill %d of them to clear it", cfg.roam_clear))
        end
    end
end

-- Land falls at a steady pace, so what you clear is won time.
local function fall(player: string)
    local x, y = Game.position(player)
    if x == nil or Land.circles() == 0 then
        return
    end
    owed = math.min(OWED_MOST, owed + (Game.now - thought_at) * Land.squares() / (cfg.roam_full * 60))
    local share = Land.share()
    for _ = 1, TRIES do
        if owed <= 0 then
            break
        end
        owed -= Land.overrun(x, y, if share >= FALLEN then 0 else NOT_NEAR)
    end
    if share >= FALLEN and not fallen then
        fallen = true
        Notices.say("All of Leonida is theirs. You are one of the last")
    elseif share < FALLEN / 2 then
        fallen = false
    end
end

local function tell(player: string)
    if Game.now < next_tell then
        return
    end
    next_tell = Game.now + TELLS_EVERY
    local x, y = Game.position(player)
    City.set(level(), x ~= nil and Haven.at(x, y))
    Events.fire("city", level(), cfg.roam_radio, calls())
end

function Mode.thought(player: string)
    if Game.dead(player) then
        ending, ending_line = "They got you", "Zombie land stays where it is"
        Outbreak.finish(string.format("They got you after %s", Score.time()))
        return
    elseif not Land.ready() or cleaning ~= nil then
        return
    elseif Goal.holding() then
        clean_since = Game.now -- they are not back before you have picked
        return
    end
    if not began then
        began = true
        if Land.circles() == 0 then
            seed(player)
            filling = if Mode.other then FILL_TRIES else 0
        end
    end
    if finds_you_at ~= nil and Game.now >= finds_you_at then
        find_you(player)
    end
    if Game.now >= next_look then
        next_look = Game.now + LOOK_EVERY
        look(player)
    end
    if not stakes() and cfg.roam_full > 0 then
        fall(player)
    elseif cfg.roam_spread > 0 and Game.now >= next_spread then
        local x, y = Game.position(player)
        -- Where there is no room for more, it tries again a moment later.
        next_spread = Game.now + (if x ~= nil and Land.grow(x, y, NOT_NEAR) then cfg.roam_spread else 1.0)
    end
    thought_at = Game.now
    tell(player)
    Haven.tick(player, calls())
    if inside then
        Wave.tick(player, math.min(cfg.roam_zombies, cfg.max_zombies), COMES_EVERY)
    end
    if Land.circles() == 0 then
        if clean_since == nil then
            clean_since = Game.now
            Notices.say("Every piece of land is clean again")
            if stakes() and not Goal.won then
                Goal.win("won_roam", "Leonida is clean again", take_the_win)
                Wave.reset()
                Zombies.clear() -- those still about drop, so that nobody bites you while you pick
            end
        elseif Game.now - (clean_since :: number) >= AGAIN_AFTER then
            clean_since = nil
            seed(player)
            Notices.say("Somebody opened another can. They are back")
        end
        return
    end
    clean_since = nil
    if stakes() and not shown then
        local share = Land.share()
        if share >= cfg.roam_lose then
            lost()
        elseif share >= cfg.roam_lose * WARN_AT then
            if not warned then
                warned = true
                Notices.say(string.format("They hold %s of Leonida. At %d%% it is theirs", Land.words(share), cfg.roam_lose))
            end
        else
            warned = false
        end
    end
end

function Mode.stop()
    if dark then
        dark = false
        Night.stop()
    end
    Mode.other, filling = false, 0
    City.stop()
    Haven.stop()
    Events.fire("city", 0, 0, false)
    unmark()
    Wave.reset()
    Land.stop()
end

function Mode.status(): string
    return string.format("Zombies hold %s of Leonida", Land.words(Land.share()))
end

function Mode.card(): any
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y = nil, 0.0
    if Game.exists(player) then
        x, y = Game.position(player)
    end
    local name, percent = nil, 0
    if x ~= nil then
        name, percent = Land.district(x, y)
    end
    local held = Land.words(Land.share())
    return {
        title = if Mode.other then "The other city" else "Free Roam",
        stats = {
            { "Zombie land", if stakes() and not Goal.won then string.format("%s of %d%%", held, cfg.roam_lose) else held },
            if name ~= nil then { name, Land.words(percent), if percent == 0 then Look.GOOD_ON_CARD else nil } else { "Cleared", cleared },
            if Haven.place ~= nil and x ~= nil and Haven.place.reached == nil then { Haven.place.name, string.format("%d m", Game.distance(x, y, 0, Haven.place.x, Haven.place.y, 0)) } elseif inside then { "Kills to clear it", math.max(0, cfg.roam_clear - kills_here) } elseif where ~= nil then { "Closest", string.format("%d m", math.max(0, where.away)) } else { "Closest", "None" },
            { "Kills", Score.kills },
        },
    }
end

function Mode.result(): any
    local best, beaten = Score.best("best_roam", cleared)
    return {
        title = ending,
        line = if Goal.won and ending ~= "Clean city!" then "But you had won" else ending_line,
        stats = {
            { "Places cleared", cleared },
            { "Zombie land left", Land.words(Land.share()) },
            { "Kills", Score.kills },
            { "Headshots", Score.headshots },
            { "People lost", Zombies.stats.killed },
            { "People saved", Score.saved },
            { "It lasted", Score.time() },
        },
        best = string.format("%d cleared", best),
        new_best = beaten,
    }
end

-- Whether this was cleared a moment ago. Those still about there would claim it again at once.
local function still_clean(x: number, y: number): boolean
    for i = #clean_places, 1, -1 do
        local place = clean_places[i]
        if Game.now >= place.until_at then
            table.remove(clean_places, i)
        elseif (place.x - x) ^ 2 + (place.y - y) ^ 2 < cfg.roam_radius ^ 2 then
            return true
        end
    end
    return false
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end

Events.on("bitten", function(_, victim)
    if running() and Game.exists(victim) then
        local x, y = Game.position(victim)
        if x ~= nil and not still_clean(x, y) then
            Land.claim(x, y)
        end
    end
end)
Events.on("killed", function()
    if running() then
        kills_here += 1
        if kills_here >= cfg.roam_clear then
            clean(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        end
    end
end)
Events.on("tick", function()
    marks:tick()
    if running() then
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(player) then
            Land.tick(player)
            City.tick(player)
            if dark then
                Night.tick()
            end
            if filling > 0 then
                fill(player)
            end
            if cleaning ~= nil then
                go_on_cleaning()
            end
        end
    end
end)
Events.on("unload", function()
    marks:cleanup()
end)

local sure_until = -1.0
local clock = 0.0 -- also goes on while the settings are open
Events.on("tick", function(step)
    clock += step
end)
Settings.action({
    tab = TAB,
    key = "roam_reset",
    label = "Take all land back",
    help = "Starts a new outbreak, at once or in your next game. Press it twice.",
    run = function()
        if clock > sure_until then
            sure_until = clock + 5
            Notices.say("Press again to take all zombie land back")
            return
        end
        sure_until = -1.0
        Host.save(KEY, "")
        Host.save(KEY_FREE, "")
        Host.save(KEY_OTHER, "")
        if running() then
            Land.lose_all()
            unmark()
            -- A new outbreak starts, because land that is given away is no win.
            began, inside, cleaning, clean_since, kills_here = false, false, nil, nil, 0
        end
        Notices.say("The zombies hold nothing now")
    end,
})

-- What the test runs can jump to; see core/trial.luau.
Mode.trial = {
    settings = { roam_clear = 2, roam_spread = 5 },
    steps = {
        {
            name = "Zombie land",
            run = function()
                return began and Land.circles() > 0
            end,
        },
        {
            name = "One kill from clearing it",
            run = function(player)
                if not inside and next_look > Game.now then -- the land from last time can be far away
                    local x, y = Game.position(player)
                    if x ~= nil and not Land.owns(x, y) then
                        Land.claim(x, y)
                    end
                end
                kills_here = cfg.roam_clear - 1
                return inside and #Zombies.list > 0
            end,
        },
        {
            name = "The city falls",
            run = function()
                shown = true
                if Land.share() >= 70 then
                    next_tell = 0.0
                    return true
                end
                for _ = 1, 2 do -- in a spiral over all of it
                    floods += 1
                    local turn, away = floods * 2.4, 400 * math.sqrt(floods)
                    Land.flood(-3000 + math.cos(turn) * away, math.sin(turn) * away, 900)
                end
                return false
            end,
        },
        {
            name = "The last piece of land",
            run = function(player)
                local x, y = Game.position(player)
                if x == nil then
                    return false
                end
                shown = false
                Land.lose_all()
                Land.claim(x, y)
                next_look, next_spread = 0.0, Game.now + 60
                kills_here = 0
                return true
            end,
        },
    },
    win = take_the_win,
    lose = lost,
}

return Mode
