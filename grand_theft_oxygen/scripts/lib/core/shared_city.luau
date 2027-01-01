-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What is for playing together, and what found no room elsewhere, in one file, because VISE takes 256 files at most. Its name is
-- that of an older file, so that a folder which still has that one doesn't get one more.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["core/team"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Playing a game of the host's together: everybody's kills count, everybody gets the points and the Bob Bucks, one takes a can and
-- all get what is in it, a friend can pick up whatever the mode laid out, sees the host's card and marks, shops at Bob's, and gets
-- to feel the powers of evolved zombies. And friendly fire, when the host wants it.
--
-- The host's game runs the mode. All of it goes as events, which arrive once and in order:
--   host to all    "trules <friendly fire> <harm> <cans for all> <points for all>"
--                  "tcard <title>|<name>=<value>|..."       the mode's card, "tcard -" without one
--                  "tmarks <x> <y> <z> <radius> <color>;..."  what is on the host's map, in metres
--                  "tshop <x> <y> <z> <round>"              where Bob stands, in centimetres. "tshop -": there is no shop
--                  "tice <x> <y> <z> <price>"               the Vice Breeze machine, the same way
--                  "tcue <title>|<words>"                   what stands large on the host's screen, such as a win
--                  "twin asks", "twin on", "twin end"       after a win the host picks whether it goes on
--                  "tpay <slot> <points> <words>"           for a kill of that one's. "thave <points>": as many at least
--                  "tbucks <n>"                             the host has earned them
--                  "tcan <number> <key> <x> <y> <z> <seconds>", "tpick <number> <x> <y> <z> <r> <g> <b>", "tgone <number>"
--                  "tpow <zombie> <slot it is after, or -1> <dx> <dy>"  thousandths
--   to the host    "tkill <zombie> <melee, head, splash>", "ttake <number>", "tgo": they have paid the machine
--   to one         "thurt <percent>"                        you have hit them
--                  "tfall <what>"                           from the machine: gun, can, bad, stuck, or busy
--   to all         "tcans <number>"                         taken, everybody gets it

local City = require("@/core/shared_city")("core/shared_city")
local Coop = require("@/core/joined_extras_2")("core/coop")
local Drops = require("@/core/joined")("core/drops")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Breeze = require("@/core/joined")("core/breeze")
local Cue = require("@/core/joined_base")("ui/cue")
local Dealer = require("@/core/joined")("core/dealer")
local Pantry = require("@/core/joined_2")("core/pantry")
local UseKey = require("@/core/joined_2")("core/use_key")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Pickups = require("@/core/joined_2")("core/pickups")
local Pocket = require("@/core/joined_2")("core/pocket")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Stage = require("@/core/joined_base")("ui/stage")
local StandIn = require("@/core/joined_quests")("core/stand_in")
local Upgrades = require("@/core/joined_tricks")("core/upgrades")
local Zombies = require("@/core/zombies")
local Tally = require("@/core/joined_extras_2")("core/tally")
local Hits = require("@/core/joined_screens")("core/hits")
local Moves = require("@/core/joined_extras")("core/moves")
local cans = require("@/cans")

local LOOKS_EVERY = 0.5
local TELLS_EVERY = 1.0
local LOGS_EVERY = 30.0
local MARKS, FAR = 16, 4000 -- on the host's map: so many of them, and metres
local TALKS = 3.5 -- metres to Bob
local LONGEST = 60

local Team = {}
Team.friendly, Team.harm, Team.cans, Team.points = false, 10, true, true -- the host's say
Team.powers, Team.marks, Team.card = true, true, true -- each player's own
Team.wallet = 0
Team.taker = nil :: any -- where the friend is who takes something now

local own = { friendly = false, harm = 10, cans = true, points = true }
local asked = false -- the settings have come
local count: { [string]: number } = {}
local next_look, next_tell, next_log = 0.0, 0.0, 0.0
local said_card, said_marks, said_shop, said_rules = "", "", "", ""

local function did(what: string)
    count[what] = (count[what] or 0) + 1
end
Team.did, Team.count = did, count
local function hosts(): boolean
    return Coop.state == "hosting"
end
local function guest(): boolean
    return Coop.state == "guest"
end
local function whole(value: number): number
    return math.floor(value + 0.5)
end
local function clean(text: any): string
    return (string.sub(string.gsub(tostring(text), "[^%w %.,:%-%+%%/!%(%)']", ""), 1, LONGEST))
end
local function you(): string
    return Game.call("PLAYER::PLAYER_PED_ID", "->h")
end
local function name_of(slot: number?): string?
    local body = if slot ~= nil then StandIn.list[slot] else nil
    return if body ~= nil then body.name else nil
end
local function game_on(): boolean
    return Outbreak.phase ~= "off" and not City.runs()
end
local function rounds(): any
    return Outbreak.called("Rounds")
end

local function tell_rules(slot: number?)
    local text = string.format("trules %d %d %d %d", if own.friendly then 1 else 0, own.harm, if own.cans then 1 else 0, if own.points then 1 else 0)
    if slot == nil and text == said_rules then
        return
    end
    said_rules = text
    Coop.tell(slot, text)
end
local function use_own()
    Team.friendly, Team.harm, Team.cans, Team.points = own.friendly, own.harm, own.cans, own.points
    local mode = rounds()
    if mode ~= nil then
        mode.all_earn = own.points
    end
end

-- Kills --------------------------------------------------------------------------------------------------

local counted: { [any]: boolean } = setmetatable({}, { __mode = "k" }) :: any

Score.taken = function(z: any): boolean -- a friend's already, though you hit it while it fell
    return counted[z] == true
end
Events.on("killed", function(z, kill)
    if hosts() then
        counted[z] = true
    elseif guest() and z.remote then
        local id = City.number_of(z)
        if id ~= nil then
            did("kills told")
            Coop.tell(0, string.format("tkill %d %d%d%d", id, if kill.melee then 1 else 0, if kill.headshot then 1 else 0, if kill.splash then 1 else 0))
            if not Team.points then
                Upgrades.earn(Upgrades.for_kill(z))
            end
        end
    end
end)

local function friend_did(slot: number, z: any, marks: string)
    counted[z] = true
    did("kills of friends")
    local kill = { melee = string.sub(marks, 1, 1) == "1", headshot = string.sub(marks, 2, 2) == "1", splash = string.sub(marks, 3, 3) == "1" }
    Score.kills += 1
    Score.melee += if kill.melee then 1 else 0
    Score.headshots += if kill.headshot then 1 else 0
    Score.team = true
    Events.fire("team_killed", z, kill, slot, name_of(slot))
end
local function friend_killed(slot: number, id: number, marks: string)
    local z = City.zombie_of(id)
    if z == nil or counted[z] or not game_on() then
        did("kills of friends that don't count")
        return
    end
    friend_did(slot, z, marks)
end

-- A copy of a zombie can die on a friend's PC without that game knowing of whom: bullets that go wide, as those of a machine gun do,
-- or those of the others' bodies there. Live, 90 of 150 had no name. So the host looks who it was: whoever wounded it last, or whose
-- last shots went closest by it.
local SHOT_LASTS, WAITS, HARMED, WIDE, WIDER = 1.5, 1.0, 4.0, 2.5, 0.2 -- seconds; metres aside, and more for each metre away
type Shot = { at: number, x: number, y: number, dx: number, dy: number }
local shots: { [number]: { Shot } }, last_shots: { [number]: number } = {}, {} -- by slot
local harmed: { [any]: { slot: number, at: number } } = setmetatable({}, { __mode = "k" }) :: any
local unnamed: { { z: any, slot: number, at: number, x: number, y: number } } = {}
local function keep_shot(slot: number, x: number, y: number, dx: number, dy: number)
    local long = math.sqrt(dx * dx + dy * dy)
    if long > 0.1 then
        local list = shots[slot] or {}
        shots[slot] = list
        table.insert(list, { at = Game.now, x = x, y = y, dx = dx / long, dy = dy / long })
        if #list > 16 then
            table.remove(list, 1)
        end
    end
end
local function watch_shots(player: string)
    if Game.call("PED::IS_PED_SHOOTING", "h->b", player) == true then
        local x, y, _, dx, dy = Game.line_of_sight()
        if x ~= nil then
            keep_shot(0, x, y, dx, dy)
        end
    end
    for slot, doing in Moves.of do
        local body = StandIn.list[slot]
        local place = if body ~= nil then body.places[#body.places] else nil
        if place ~= nil and last_shots[slot] ~= nil and doing.shots ~= last_shots[slot] then
            keep_shot(slot, place.x, place.y, doing.x - place.x, doing.y - place.y)
        end
        last_shots[slot] = doing.shots
    end
end
local function whose(one: any): number?
    local last = harmed[one.z]
    if last ~= nil and one.at - last.at < HARMED then
        return last.slot
    elseif Hits.lately(one.z, WAITS + 1) then
        return 0
    end
    local best, least = nil :: number?, 1.0
    for slot, list in shots do
        for _, shot in list do
            local x, y = one.x - shot.x, one.y - shot.y
            local along = x * shot.dx + y * shot.dy
            local off = math.abs(x * shot.dy - y * shot.dx) / (WIDE + WIDER * along)
            if math.abs(one.at - shot.at) < SHOT_LASTS and along > 0 and off < least then
                best, least = slot, off
            end
        end
    end
    return best
end
local function name_them()
    while unnamed[1] ~= nil and Game.now - unnamed[1].at >= WAITS do
        local one = table.remove(unnamed, 1) :: any
        if not counted[one.z] and game_on() then
            local slot = whose(one)
            if slot == nil then
                did("killed by nobody we know")
            elseif slot == 0 then
                counted[one.z] = true
                did("kills of yours a friend's PC told first")
                Score.kills += 1
                Events.fire("killed", one.z, { melee = false, headshot = false, splash = false })
            elseif StandIn.list[slot] ~= nil then
                did("kills of friends found by their shots")
                friend_did(slot, one.z, "000")
            end
        end
    end
end
Events.on("friend_hurt", function(z: any, slot: number)
    harmed[z] = { slot = slot, at = Game.now }
end)
Events.on("friend_ended", function(z: any, slot: number)
    local x, y = Game.position(z.ped)
    if x ~= nil and #unnamed < 60 then
        table.insert(unnamed, { z = z, slot = slot, at = Game.now, x = x, y = y })
    end
end)

-- Rounds has paid for a kill of yours (no slot) or of a friend's.
Events.on("earned", function(points: number, words: string, slot: number?)
    if not hosts() then
        return
    end
    local text = string.format("tpay %d %d %s", slot or 0, points, clean(words))
    if Team.points then
        Coop.tell(nil, text)
    elseif slot ~= nil then
        Coop.tell(slot, text)
    end
end)
Events.on("paid", function(bucks: number)
    if hosts() and Team.points then
        Coop.tell(nil, "tbucks " .. whole(bucks))
    end
end)
Events.on("starting", function()
    Score.team = nil
    table.clear(counted)
    table.clear(unnamed)
end)

-- Cans, and whatever a mode lays out to be picked up -------------------------------------------------------

local lies: { [any]: number } = {} -- the host: its number, by the thing itself
local here: { [number]: any } = {} -- a guest: what stands for it here
local used: { [number]: number } = {} -- cans that have been taken, so that two at once don't count twice
local last_number = 0

local function number_for(thing: any): number
    last_number = last_number % 99999 + 1
    lies[thing] = last_number
    return last_number
end
local function by_number(number: number): any
    for thing, its in lies do
        if its == number then
            return thing
        end
    end
    return nil
end

local function place_words(thing: any): string
    return string.format("%d %d %d", whole(thing.x * 100), whole(thing.y * 100), whole(thing.z * 100))
end
local function can_text(l: any): string
    return string.format("tcan %d %s %s %d", lies[l], l.can.key, place_words(l.pickup), math.max(1, whole(l.goes_at - Game.now)))
end
local function pick_text(p: any): string
    return string.format("tpick %d %s %d %d %d", lies[p], place_words(p), p.color[1], p.color[2], p.color[3])
end

-- What has come and gone since the last look.
local function look_at_things()
    local is_can: { [any]: boolean }, there: { [any]: boolean } = {}, {}
    if game_on() then
        for _, l in Drops.lying do
            is_can[l.pickup], there[l] = true, true
            if lies[l] == nil then
                number_for(l)
                Coop.tell(nil, can_text(l))
            end
        end
        for _, p in Pickups.list do
            if not is_can[p] then
                there[p] = true
                if lies[p] == nil then
                    number_for(p)
                    Coop.tell(nil, pick_text(p))
                end
            end
        end
    end
    for thing, number in table.clone(lies) do
        if not there[thing] then
            lies[thing] = nil
            Coop.tell(nil, "tgone " .. number)
        end
    end
end

local function clear_here()
    for number, thing in table.clone(here) do
        here[number] = nil
        if thing.can ~= nil then
            Drops.take_away(thing)
        else
            Pickups.remove(thing)
        end
    end
end

local function can_of(key: string): any
    for _, can in cans :: { any } do
        if can.key == key then
            return can
        end
    end
    return nil
end

-- You have walked over a can.
Events.on("can_taken", function(l)
    local number = if hosts() then lies[l] else nil
    for its, thing in here do
        if thing == l then
            number = its
        end
    end
    if number == nil or not Coop.is_on() then
        return
    end
    here[number], lies[l], used[number] = nil, nil, Game.now
    did("cans taken")
    Coop.tell(nil, string.format("tcans %d %s", number, l.can.key))
end)

local function friend_took(slot: number, number: number, key: string)
    local l = here[number] or (if hosts() then by_number(number) else nil)
    if l ~= nil and l.can ~= nil then
        Drops.take_away(l)
        lies[l] = nil
    end
    here[number] = nil
    if used[number] ~= nil and Game.now - used[number] < 10 then
        return
    end
    used[number] = Game.now
    local can, player = can_of(key), you()
    if can ~= nil and Team.cans and Outbreak.phase ~= "off" and Game.exists(player) and not Game.dead(player) then
        did("cans of friends")
        Drops.use(can, player, name_of(slot) or "A friend")
    end
end

-- A friend stands on something of the mode's: it counts as if you did.
local function friend_picks(slot: number, number: number)
    local p = by_number(number)
    if p == nil or p.can ~= nil or table.find(Pickups.list, p) == nil then
        return
    end
    Team.taker = { slot = slot, x = p.x, y = p.y, z = p.z }
    local ok, taken = pcall(p.on_take, p)
    Team.taker = nil
    Host.log(string.format("team: slot %d picks up number %d, %s", slot, number, if not ok then tostring(taken) elseif taken then "taken" else "not now"))
    if ok and taken then
        Pickups.remove(p)
        Notices.say((name_of(slot) or "A friend") .. " picked it up")
    end
end

-- The host's card, marks and shop ----------------------------------------------------------------------------

local card: any = nil
local marks = Host.new_map_marks(true)
local shown: { number } = {}
local bob: { x: number, y: number, z: number, round: number }? = nil
local near_bob = false
local ice: { x: number, y: number, z: number, price: number }? = nil -- the Vice Breeze machine
local paid: number?, paid_at, ice_told, said_ice = nil, 0.0, false, ""
local ICE_REACH, ICE_LATE = 2.8, 8.0 -- metres, and seconds without an answer, after which the points come back
local COLORS = { red = Host.MARK_RED, yellow = Host.MARK_YELLOW, white = Host.MARK_WHITE, pink = Host.MARK_GOAL }

local function say_card()
    local text = "-"
    local mode = Outbreak.mode :: any
    if game_on() and mode ~= nil and mode.card ~= nil then
        local ok, now = pcall(mode.card)
        if ok and now ~= nil then
            local words = { clean(now.title) }
            for i = 1, math.min(#now.stats, 4) do
                table.insert(words, clean(now.stats[i][1]) .. "=" .. clean(now.stats[i][2]))
            end
            text = table.concat(words, "|")
        end
    end
    if text ~= said_card then
        said_card = text
        Coop.tell(nil, "tcard " .. text)
    end
end

local function say_marks()
    local words = {}
    if game_on() then
        local x, y, z = Game.position(you())
        for _, list in Host.pins do
            for _, m in list do
                if #words < MARKS and x ~= nil and Game.distance(x, y, z, m.x, m.y, m.z) < FAR and m.opts.follows == nil then
                    local color = m.color or "yellow"
                    table.insert(words, string.format("%d %d %d %d %s", whole(m.x), whole(m.y), whole(m.z), whole(m.radius or 0), if COLORS[color] ~= nil then color else "yellow"))
                end
            end
        end
        table.sort(words)
    end
    local text = if #words == 0 then "-" else table.concat(words, ";")
    if text ~= said_marks then
        said_marks = text
        Coop.tell(nil, "tmarks " .. text)
    end
end

local function say_shop()
    local text = "-"
    local mode = rounds()
    if game_on() and Outbreak.mode == mode then
        local x, y, z = Dealer.place()
        text = string.format("%d %d %d %d", whole((x or 0) * 100), whole(y * 100), whole(z * 100), mode.round_now())
    end
    if text ~= said_shop then
        said_shop = text
        Coop.tell(nil, "tshop " .. text)
    end
    local m = if text ~= "-" then Breeze.place() else nil
    local its = if m ~= nil and m.object ~= nil and m.object.handle ~= nil then string.format("%d %d %d %d", whole(m.x * 100), whole(m.y * 100), whole(m.z * 100), Settings.values.breeze_price) else "-"
    if its ~= said_ice then
        said_ice = its
        Coop.tell(nil, "tice " .. its)
    end
end

-- A win and the other large words are for everybody, and the host picks what comes after a win.
Events.on("cue", function(big: string, small: string)
    if hosts() and game_on() and next(Coop.friends) ~= nil then
        Coop.tell(nil, "tcue " .. clean(big) .. "|" .. clean(small))
    end
end)
Events.on("win_choice", function(what: string)
    if hosts() and next(Coop.friends) ~= nil then
        Coop.tell(nil, "twin " .. what)
    end
end)
local AFTER_WIN = { asks = "The host picks: play on, or take the win", on = "The host plays on. Now see how far you all get", ["end"] = "The host takes the win" }
local function hear_win(what: string)
    if City.runs() and AFTER_WIN[what] ~= nil then
        Notices.answer()
        Notices.say(AFTER_WIN[what])
    end
end
local function hear_cue(text: string)
    local big, small = string.match(text, "^([^|]+)|([^|]*)$")
    if big ~= nil and City.runs() then
        Cue.show(clean(big), clean(small), true, nil)
    end
end

local function clear_marks()
    for _, id in shown do
        marks:remove_blip(id)
    end
    table.clear(shown)
end
local function hear_marks(text: string)
    clear_marks()
    if not Team.marks or text == "-" then
        return
    end
    for _, one in string.split(text, ";") do
        local x, y, z, radius, color = string.match(one, "^(%-?%d+) (%-?%d+) (%-?%d+) (%d+) (%l+)$")
        if x ~= nil and #shown < MARKS then
            local at = { tonumber(x) :: number, tonumber(y) :: number, tonumber(z) :: number }
            local id = if radius ~= "0" then marks:add_radius_blip(at[1], at[2], at[3], tonumber(radius)) else marks:add_coord_blip(at[1], at[2], at[3], { color = COLORS[color :: string] or Host.MARK_YELLOW, scale = 1.0 })
            if id ~= nil then
                table.insert(shown, id)
            end
        end
    end
end

local plain_card = City.mode.card
function City.mode.card(): any
    if card == nil or not Team.card then
        return plain_card()
    end
    local stats = {}
    for _, stat in card.stats do
        local value: any = stat[2]
        if stat[1] == "Points" and bob ~= nil then
            value = Team.wallet
        elseif string.find(stat[1], "[Kk]ills$") ~= nil then
            value = string.format("%s, you %d", value, Tally.yours() or Score.kills)
        end
        table.insert(stats, { stat[1], value })
    end
    return { title = card.title, stats = stats }
end

local function pay(points: number, least: number?)
    local mode = rounds()
    if mode ~= nil and bob ~= nil then
        Team.wallet = mode.as_friend(bob.round, points, least)
    end
end

local function hear_shop(text: string)
    local x, y, z, round = string.match(text, "^(%-?%d+) (%-?%d+) (%-?%d+) (%d+)$")
    if x == nil then
        if bob ~= nil then
            bob, near_bob, Team.wallet = nil, false, 0
            Shop.close()
            Pocket.clear()
            Pantry.restock()
        end
        ice, paid = nil, nil
        Pantry.not_at(nil)
        return
    end
    if bob == nil then
        local mode = rounds()
        if mode ~= nil then
            mode.as_friend(0, -math.huge, 0)
        end
        Host.log("team: the host plays Rounds, with Bob's shop for you too")
    end
    bob = { x = tonumber(x) :: number / 100, y = tonumber(y) :: number / 100, z = tonumber(z) :: number / 100, round = tonumber(round) :: number }
    pay(0)
end

local function hear_ice(text: string)
    local x, y, z, price = string.match(text, "^(%-?%d+) (%-?%d+) (%-?%d+) (%d+)$")
    ice, ice_told = nil, false
    if x ~= nil and bob ~= nil then
        ice = { x = tonumber(x) :: number / 100, y = tonumber(y) :: number / 100, z = tonumber(z) :: number / 100, price = tonumber(price) :: number }
    end
    Pantry.not_at(ice)
end

-- What fell out of the machine for you. The can lies there for everybody, and a gun is one that you don't have yet.
local function hear_fall(what: string)
    local back = paid
    if back == nil then
        return -- it came too late, and the points are back
    end
    paid = nil
    if what == "gun" then
        local name = Breeze.gun(you())
        if name ~= nil then
            Notices.say(name .. "! It is yours")
            return
        end
        what = "stuck"
    end
    if what == "bad" then
        Notices.say("A bad can. Something is climbing out")
    elseif what == "can" then
        Notices.say("A can, next to the machine. Walk over it")
    else
        pay(back)
        Notices.say(if what == "busy" then "Somebody is using it. You get your points back" else "It is stuck. You get your points back")
    end
end

-- True when it took the "Do it" key.
local function at_ice(player: string, x: number?, y: number, z: number): boolean
    if paid ~= nil and Game.now - paid_at > ICE_LATE then
        hear_fall("stuck")
    end
    local m = ice
    if m == nil or x == nil or paid ~= nil or Game.distance(x, y, z, m.x, m.y, m.z + 0.9) > ICE_REACH or Game.in_vehicle(player) or Shop.is_open() then
        return false
    end
    if not ice_told then
        ice_told = true
        Notices.answer()
        Notices.say(string.format("Vice Breeze, %d points a go. Press %s%s", m.price, if UseKey.on_pad() then "" else "F or ", UseKey.name()))
    end
    local key = UseKey.pressed()
    if not key and not Host.key_pressed("F") and not Host.button_pressed("Y") or Host.screens ~= nil and Host.screens.busy() then
        return false
    end
    local short = m.price - Team.wallet
    if short > 0 then
        Notices.say(string.format("You are %d points short", short))
        return false
    end
    Host.log("team: you pay the host's Vice Breeze machine")
    pay(-m.price)
    paid, paid_at = m.price, Game.now
    Notices.say("It rattles")
    Coop.tell(0, "tgo")
    return key
end

local function friend_pays_ice(slot: number)
    local body = StandIn.list[slot]
    local at = if body ~= nil then body.places[#body.places] else nil
    local function tell(what: string)
        Coop.tell(slot, "tfall " .. what)
    end
    if at == nil or not game_on() or Outbreak.mode ~= rounds() or not Breeze.friend({ x = at.x, y = at.y, z = at.z, tell = tell }) then
        tell("busy")
    else
        Notices.say((name_of(slot) or "A friend") .. " tries the Vice Breeze machine")
    end
end

local function shop(player: string)
    near_bob = false
    local b = bob
    if b == nil or not City.runs() then
        return
    end
    pay(0) -- what you have bought is gone from it
    local x, y, z = Game.position(player)
    if not at_ice(player, x, y, z) then
        Pocket.tick()
    end
    rounds().vending(player)
    if x == nil or (b.x == 0 and b.y == 0) or Game.distance(x, y, z, b.x, b.y, b.z) > TALKS or Game.in_vehicle(player) or Shop.is_open() then
        return
    end
    near_bob = true
    if (Host.key_pressed("F") or Host.button_pressed("Y")) and not (Host.screens ~= nil and Host.screens.busy()) then
        Host.log("team: you shop at the host's Bob")
        Shop.open(rounds().offer())
    end
end

-- What is heard ----------------------------------------------------------------------------------------------------

local function forget()
    card, said_card, said_marks, said_shop, said_rules, said_ice = nil, "", "", "", "", ""
    hear_shop("-")
    clear_marks()
    clear_here()
    table.clear(lies)
    table.clear(used)
end

local from_host: { [string]: (string) -> () } = {
    trules = function(text)
        local fire, harm, all_cans, all_points = string.match(text, "^(%d) (%d+) (%d) (%d)$")
        if fire ~= nil then
            local was = Team.friendly
            Team.friendly, Team.harm, Team.cans, Team.points = fire == "1", tonumber(harm) :: number, all_cans == "1", all_points == "1"
            Host.log("team: the host's rules, " .. text)
            if Team.friendly ~= was then
                Notices.warn(if Team.friendly then "Friendly fire is on: friends can hurt each other" else "Friendly fire is off")
            end
        end
    end,
    tcard = function(text)
        local words = string.split(text, "|")
        card = nil
        if text ~= "-" and #words <= 5 then
            local stats = {}
            for i = 2, #words do
                local name, value = string.match(words[i], "^([^=]*)=(.*)$")
                if name ~= nil then
                    table.insert(stats, { clean(name), clean(value) })
                end
            end
            card = { title = clean(words[1]), stats = stats }
        end
    end,
    tmarks = hear_marks,
    tshop = hear_shop,
    tice = hear_ice,
    tfall = hear_fall,
    tcue = hear_cue,
    twin = hear_win,
    tpay = function(text)
        local slot, points, words = string.match(text, "^(%d+) (%d+) (.*)$")
        if slot ~= nil and bob ~= nil then
            local n, from = tonumber(points) :: number, tonumber(slot) :: number
            if not Team.cans and from == Coop.slot then
                n *= Drops.points_times()
            end
            pay(n)
            Events.fire("gain", string.format("+%d  %s%s", n, clean(words), if from == Coop.slot then "" else ", " .. (name_of(from) or "a friend")))
        end
    end,
    thave = function(text)
        local least = tonumber(text)
        if least ~= nil and bob ~= nil then
            pay(0, least)
        end
    end,
    tbucks = function(text)
        local bucks = tonumber(text)
        if bucks ~= nil and Team.points and City.host_plays ~= nil then
            count.bucks = (count.bucks or 0) + bucks
            Upgrades.earn(math.clamp(bucks, 0, 1000))
        end
    end,
    tcan = function(text)
        local number, key, x, y, z, seconds = string.match(text, "^(%d+) ([%l_]+) (%-?%d+) (%-?%d+) (%-?%d+) (%d+)$")
        local can = if number ~= nil then can_of(key :: string) else nil
        if can ~= nil then
            here[tonumber(number) :: number] = Drops.put(can, tonumber(x) :: number / 100, tonumber(y) :: number / 100, tonumber(z) :: number / 100, tonumber(seconds))
        end
    end,
    tpick = function(text)
        local number, x, y, z, r, g, b = string.match(text, "^(%d+) (%-?%d+) (%-?%d+) (%-?%d+) (%d+) (%d+) (%d+)$")
        if number == nil then
            return
        end
        local its, next_ask = tonumber(number) :: number, 0.0
        here[its] = Pickups.add({ x = tonumber(x) :: number / 100, y = tonumber(y) :: number / 100, z = tonumber(z) :: number / 100, color = { tonumber(r), tonumber(g), tonumber(b) }, unmarked = true, on_take = function(): boolean
            if Game.now >= next_ask then
                next_ask = Game.now + 1.5
                Coop.tell(0, "ttake " .. its)
            end
            return false -- the host says when it is gone
        end })
    end,
    tgone = function(text)
        local number = tonumber(text)
        local thing = if number ~= nil then here[number] else nil
        if thing ~= nil then
            here[number :: number] = nil
            if thing.can ~= nil then
                Drops.take_away(thing)
            else
                Pickups.remove(thing)
            end
        end
    end,
}

Coop.on("event", function(slot: number, text: string)
    local what, rest = string.match(text, "^(%l+) ?(.*)$")
    if what == nil then
        return
    elseif what == "tcans" then
        local number, key = string.match(rest, "^(%d+) ([%l_]+)$")
        if number ~= nil then
            friend_took(slot, tonumber(number) :: number, key :: string)
        end
    elseif hosts() then
        if what == "tkill" then
            local id, how = string.match(rest, "^(%d+) (%d%d%d)$")
            if id ~= nil then
                friend_killed(slot, tonumber(id) :: number, how :: string)
            end
        elseif what == "ttake" then
            friend_picks(slot, tonumber(rest) or -1)
        elseif what == "tgo" then
            friend_pays_ice(slot)
        end
    elseif slot == 0 and guest() and from_host[what] ~= nil then
        from_host[what](rest)
    end
end)

Coop.on("joined", function(slot: number)
    if not hosts() then
        return
    end
    tell_rules(slot)
    for _, one in { { "tcard ", said_card }, { "tshop ", said_shop }, { "tice ", said_ice }, { "tmarks ", said_marks } } do
        if one[2] ~= "" then
            Coop.tell(slot, one[1] .. one[2])
        end
    end
    for thing in lies do
        Coop.tell(slot, if thing.can ~= nil then can_text(thing) else pick_text(thing))
    end
    local mode = rounds()
    if Team.points and game_on() and Outbreak.mode == mode then
        Coop.tell(slot, "thave " .. mode.points_now()) -- nobody starts with less than you have
    end
end)
Coop.on("ready", function()
    use_own()
    forget()
end)
Coop.on("over", function()
    use_own()
    forget()
end)
Coop.on("bodies", function(options: any)
    if type(options.friendly) ~= "boolean" or type(options.friendly_harm) ~= "number" then
        return
    end
    own.friendly, own.harm, own.cans, own.points = options.friendly, options.friendly_harm, options.cans_all == true, options.points_all == true
    Team.powers, Team.marks, Team.card = options.powers == true, options.marks_all == true, options.host_card == true
    if not guest() then
        use_own()
        if hosts() then
            tell_rules()
        end
    end
    if not asked then
        asked = true
        Host.log(string.format("team: friendly fire %s, cans for all %s, points for all %s, powers %s", tostring(own.friendly), tostring(own.cans), tostring(own.points), tostring(Team.powers)))
    end
end)

Events.on("tick", function()
    if not Coop.is_on() then
        return
    end
    marks:tick()
    local player = you()
    if not Game.exists(player) then
        return
    end
    if guest() then
        shop(player)
    elseif next(Coop.friends) ~= nil then
        watch_shots(player)
        name_them()
        if Game.now >= next_look then
            next_look = Game.now + LOOKS_EVERY
            look_at_things()
        end
        if Game.now >= next_tell then
            next_tell = Game.now + TELLS_EVERY
            say_shop()
            say_card()
            say_marks()
        end
    end
    if Game.now >= next_log then
        next_log = Game.now + LOGS_EVERY
        local words = {}
        for what, n in count do
            table.insert(words, what .. " " .. n)
        end
        if #words > 0 then
            table.sort(words)
            Host.log("team: " .. table.concat(words, ", "))
            table.clear(count)
        end
    end
end)
Events.on("ended", function()
    if guest() then -- what stood for the host's things went with the game here
        table.clear(here)
    end
end)
Events.on("unload", function()
    marks:cleanup()
end)

if Host.screens ~= nil then
    local kit = Host.screens
    Stage.hud(function()
        if near_bob and not kit.busy() then
            kit.draw.text("F  BUY FROM BOB", kit.draw.width() / 2, 760, { size = 28, face = "heavy", color = Look.YELLOW, align = "center" })
        end
    end)
end

return Team
end

parts["core/down"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- With real friends around, what would kill you puts you down instead. You lie there and nothing hurts you, until a friend has stood
-- next to you for a while: then you are up again with half your health. When nobody comes you wake up next to one of them, and
-- when nobody is left standing, you die as you always do. An end that comes in one blow, such as a fall, still is one.
--
-- How it is caught before the game does, the times and what has to be put back follow LuzLink's downed.h (MIT, its notice is in
-- core/car_looks). The friends' side is in core/stand_in: they see a health of 0, and tell "up".

local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Infection = require("@/core/joined_rare")("core/infection")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Stage = require("@/core/joined_base")("ui/stage")
local StandIn = require("@/core/joined_quests")("core/stand_in")
local Zombies = require("@/core/zombies")

local LOW = 0.15 -- of your health: here you go down. Zombies' blows with Infection combat stop at 0.2
local LIES, LIES_AGAIN = 2500, 1.5 -- ms, and seconds until that is asked for again
local BACK_AT = 0.5
local GRACE = 3.0 -- seconds in which nothing hurts you after it
local ALL_DOWN_FOR = 3.0
local SILENT = 5.0 -- seconds without a word: that friend can't help

local Down = { on = true, time = 30.0 }
Down.since = nil :: number? -- when you went down
Down.calm = false -- a mode has you on the zombies' side
Down.some_turned = false -- of your friends
Down.turned = false -- nobody came in time, and you hunt your team: core/turned
Down.turn, Down.or_else, Down.turned_hit = nil :: any, nil :: any, nil :: any
Down.horde = false -- you host and are a zombie yourself, and core/horde sees to it that you can go down all the same

local guarded: string? = nil -- the player that doesn't die of a wound
local next_lie, grace_until, alone_since = 0.0, nil :: number?, nil :: number?
local sign = ""

local function health(player: string): (number, number)
    local now, most = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player), Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    if type(now) ~= "number" or type(most) ~= "number" or most <= 0 then
        return 0, 0
    end
    return now, most
end
local function set_health(player: string, part: number)
    local now, most = health(player)
    if now > 0 then
        Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, math.max(1, math.floor(most * part)), Game.NOBODY, false, false)
    end
end
local function controls(on: boolean)
    Game.call("PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", 0, if on then 1 else 0, if on then 0 else 256) -- 256: you can look around
end

local function go_down(player: string, why: string)
    if Down.since ~= nil then
        return
    end
    Host.step("step: you go down, " .. why)
    Down.since, next_lie, alone_since, grace_until = Game.now, 0.0, nil, nil
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", player, true)
    set_health(player, BACK_AT)
    StandIn.set_health(0)
    Grab.spares = player
    Grab.free(player)
    Notices.warn("You are down. A friend has to stand next to you")
end

-- What was changed for lying there, put back.
local function let_go(player: string?)
    Down.since, sign = nil, ""
    StandIn.set_health(nil)
    Grab.spares = if Down.calm then player else nil
    controls(true)
    if player ~= nil and Game.exists(player) then
        grace_until = Game.now + GRACE
    end
end
local function up(player: string, why: string)
    if Down.since == nil then
        return
    end
    Host.log(string.format("coop: you are up again after %.0f s, %s", Game.now - Down.since, why))
    let_go(player)
    set_health(player, BACK_AT)
    Infection.ease(50, GRACE)
end

Down.up = up

-- Goes on top of the one that quests have, and lets it go first.
local before = nil :: ((string, number) -> number)?
local function sparing(player: string, damage: number): number
    if before ~= nil then
        damage = before(player, damage)
    end
    if Down.calm then
        return 0
    elseif guarded == nil then
        return damage
    end
    if Down.since ~= nil or grace_until ~= nil then
        return 0
    end
    local now, most = health(player)
    if player ~= guarded or Game.in_vehicle(player) or now <= 0 or now - damage > most * LOW then
        return damage
    end
    go_down(player, if damage > most then "infected" else "bitten")
    return 0
end

local function guard(player: string?)
    if guarded == player then
        return
    end
    if guarded ~= nil and Game.exists(guarded) then
        Game.call("PED::SET_PED_DIES_WHEN_INJURED", "h,b->", guarded, true)
    end
    guarded = player
    if player ~= nil then
        Game.call("PED::SET_PED_DIES_WHEN_INJURED", "h,b->", player, false)
    end
end

-- Friends who are here, and of those the ones on their feet.
local function count_friends(): (number, number)
    local here, standing = 0, 0
    for _, body in StandIn.list do
        here += 1
        if body.flags % 2 == 0 and not body.turned and Game.now - body.heard_at < SILENT then
            standing += 1
        end
    end
    return here, standing
end

local function lie(player: string, wanted: boolean)
    local here, standing = count_friends()
    if not wanted or here == 0 then
        up(player, "nobody else is here any more")
        return
    end
    controls(false)
    if Game.now >= next_lie then
        next_lie = Game.now + LIES_AGAIN
        Game.knock_over(player, LIES)
    end
    alone_since = if standing > 0 then nil else alone_since or Game.now
    if alone_since ~= nil and Game.now - alone_since > ALL_DOWN_FOR then
        Host.log("coop: everybody is down")
        let_go(player)
        grace_until = nil
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", player, false)
        guard(nil)
        Zombies.ours_at = Game.now
        Game.kill(player, Game.NOBODY)
        return
    end
    local left = Down.time - (Game.now - (Down.since :: number))
    sign = if standing == 0 then "Everybody is down" else string.format("You are down. A friend can help you up%s: %d", if Down.or_else ~= nil then Down.or_else() else "", math.max(0, math.ceil(left)))
    if left <= 0 and not (Down.turn ~= nil and Down.turn(player)) then
        up(player, "nobody came")
        if StandIn.go_to(true) == nil then
            Notices.say("Nobody came. You wake up next to a friend")
        end
    end
end

Coop.on("event", function(_, text: string)
    if text == "up" and Down.since ~= nil then
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(player) then
            up(player, "a friend helped")
            Notices.say("You are back up")
        end
    end
end)
Coop.on("bodies", function(options: any)
    if type(options.down) == "boolean" and type(options.down_for) == "number" then
        Down.on, Down.time = options.down, options.down_for
    end
end)
local function stop()
    local player = guarded
    if Down.since ~= nil then
        if player ~= nil and Game.exists(player) then
            up(player, "co-op is over")
        else
            let_go(nil)
        end
    end
    if grace_until ~= nil and player ~= nil and Game.exists(player) then
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", player, false)
    end
    grace_until = nil
    if Zombies.spare == sparing then
        Zombies.spare, before = before, nil
    end
    guard(nil)
end
Events.on("tick", function()
    local wanted = Coop.is_on() and Down.on and next(StandIn.list) ~= nil and (Down.horde or Zombies.you == nil and not (Zombies.on_quest ~= nil and Zombies.on_quest()))
    if not wanted and Down.since == nil and grace_until == nil then
        if guarded ~= nil then
            stop()
        end
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    elseif Game.dead(player) or (guarded ~= nil and guarded ~= player) then
        if (Down.since ~= nil or grace_until ~= nil) and guarded ~= nil and Game.exists(guarded) then -- the same body can wake up at the hospital
            Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", guarded, false)
        end
        if Down.since ~= nil then
            let_go(nil)
        end
        grace_until = nil
        guard(nil)
        return
    end
    guard(player)
    if Zombies.spare ~= sparing then
        before, Zombies.spare = Zombies.spare, sparing
    end
    if grace_until ~= nil and Game.now >= grace_until then
        grace_until = nil
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", player, false)
    end
    if Down.since ~= nil then
        lie(player, wanted)
    elseif wanted and grace_until == nil and not Down.turned and not Game.in_vehicle(player) then
        local now, most = health(player)
        if now > 0 and now <= most * LOW then
            go_down(player, "badly hurt")
        end
    end
end)
Events.on("unload", stop)

local kit = Host.screens
if kit ~= nil then
    Stage.hud(function()
        if sign ~= "" and not kit.busy() then
            kit.draw.text(sign, kit.draw.width() / 2, 720, { size = 30, face = "bold", color = Look.CREAM, align = "center" })
        end
    end)
end

return Down
end

parts["core/friendly"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Two ways to get hurt in a co-op game: by a friend, when the host has friendly fire on, and by the powers of the host's evolved
-- zombies. The words for it are listed in core/team.

local City = require("@/core/shared_city")("core/shared_city")
local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Spots = require("@/core/joined_2")("core/spots")
local StandIn = require("@/core/joined_quests")("core/stand_in")
local Team = require("@/core/joined_rare")("core/team")
local Zombies = require("@/core/zombies")

local SHOT_EVERY, BLOW_EVERY = 0.09, 0.7 -- seconds
local WIDE, TALL, HEAD = 0.35, 0.95, 0.6 -- metres around the middle of a body
local ARM, REACH = 1.7, 150.0
local HEAD_TIMES = 2.5
local BLAST, BLAST_HARM = 7.0, 60 -- metres, and percent right beside it
local MOST_HARM = 60 -- percent at once
local TURNED_HARM = 15 -- to a friend who has turned, also without friendly fire
local SOLID = 1 + 2 + 16 -- the city, vehicles and things

local did, count = Team.did, Team.count

local function whole(value: number): number
    return math.floor(value + 0.5)
end
local function you(): string
    return Game.call("PLAYER::PLAYER_PED_ID", "->h")
end

-- Friendly fire ------------------------------------------------------------------------------------------------

local next_shot, next_blow = 0.0, 0.0

local function hit(body: any, part: number, how: string)
    did("friends hit")
    if (count["friends hit"] or 0) <= 3 then
        Host.log(string.format("team: friendly fire, you hit slot %d, %s", body.slot, how))
    end
    Coop.tell(body.slot, "thurt " .. math.clamp(whole((if body.turned then TURNED_HARM else Team.harm) * part), 1, MOST_HARM))
end

local function look_at_shots(player: string)
    if next(StandIn.list) == nil or Game.dead(player) then
        return
    end
    local shoots = Game.now >= next_shot and Game.call("PED::IS_PED_SHOOTING", "h->b", player) == true
    local swings = Game.now >= next_blow and not shoots and Game.call("PED::IS_PED_PERFORMING_MELEE_ACTION", "h,i32,u32->b", player, -1, 0) == true
    if not shoots and not swings then
        return
    end
    local px, py, pz = Game.position(player)
    local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
    if px == nil or cx == nil then
        return
    end
    if shoots then
        next_shot = Game.now + SHOT_EVERY
    else
        next_blow = Game.now + BLOW_EVERY
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0
    local best, along, at_head = nil, REACH, false
    for _, body in StandIn.list do
        if body.ped ~= nil and Game.exists(body.ped) and body.flags == 0 and (Team.friendly or body.turned) then
            local x, y, z = Game.position(body.ped)
            if x ~= nil and shoots then
                local t = ((x - cx) * dx + (y - cy) * dy) / math.max(dx * dx + dy * dy, 0.0001)
                local off = math.sqrt((cx + dx * t - x) ^ 2 + (cy + dy * t - y) ^ 2)
                local high = cz + dz * t - z
                local before = (px - cx) * dx + (py - cy) * dy + (pz - cz) * dz -- the camera is behind you
                if t > before and t < along and off < WIDE and math.abs(high) < TALL and Spots.between(cx + dx * before, cy + dy * before, cz + dz * before, cx + dx * t, cy + dy * t, cz + dz * t, SOLID, player) == nil then
                    best, along, at_head = body, t, high > HEAD
                end
            elseif x ~= nil and math.abs(z - pz) < 1.5 then
                local ax, ay = x - px, y - py
                local far = math.sqrt(ax * ax + ay * ay)
                if far < math.min(ARM, along) and (far < 0.6 or (-math.sin(heading) * ax + math.cos(heading) * ay) / far > 0.6) then
                    best, along = body, far
                end
            end
        end
    end
    if best ~= nil then
        hit(best, if at_head then HEAD_TIMES else 1, if swings then "with a blow" elseif at_head then "in the head" else "with a shot")
    end
end

local Down = require("@/core/shared_city")("core/down")
local function get_hurt(slot: number, percent: number)
    local player = you()
    if Down.turned then
        Down.turned_hit(slot, percent)
        return
    elseif not Team.friendly or not Game.exists(player) or Game.dead(player) then
        return
    end
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    if type(most) ~= "number" or most <= 0 then
        return
    end
    did("hits by friends")
    local harm = most * math.clamp(percent, 0, MOST_HARM) / 100
    if Zombies.spare ~= nil then
        harm = Zombies.spare(player, harm) -- you go down instead of dying
    end
    if harm >= 1 then
        local body = StandIn.list[slot]
        Game.damage(player, harm, if body ~= nil and body.ped ~= nil and Game.exists(body.ped) then body.ped else Game.NOBODY)
    end
end

-- Evolved zombies' powers ----------------------------------------------------------------------------------------

Events.on("power_began", function(z, target, dx, dy)
    local id = if Coop.state == "hosting" then City.number_of(z) else nil
    if id == nil then
        return
    end
    local after = -1
    for slot, body in StandIn.list do
        if body.ped == target then
            after = slot
        end
    end
    did("powers told")
    Coop.tell(nil, string.format("tpow %d %d %d %d", id, after, whole(dx * 1000), whole(dy * 1000)))
end)
local function hear_power(id: number, after: number, dx: number, dy: number)
    local z = City.zombie_of(id)
    if not Team.powers or z == nil or not z.remote or not Game.exists(z.ped) then
        did("powers that aren't shown")
        return
    end
    did("powers shown")
    local body = StandIn.list[if after == -1 then 0 else after]
    Host.step(string.format("step: a power of the host's zombie %d, %s", id, if z.kind ~= nil then tostring(z.kind.power) else "no kind"))
    Events.fire("power_from", z, if after == Coop.slot then you() elseif after >= 0 and body ~= nil and body.ped ~= nil then body.ped else Game.NOBODY, dx / 1000, dy / 1000)
end

Coop.on("event", function(slot: number, text: string)
    local what, rest = string.match(text, "^(%l+) (.*)$")
    if what == "thurt" then
        get_hurt(slot, tonumber(rest) or 0)
    elseif what == "boom" and Team.friendly then
        local x, y, z = string.match(rest, "^%-?%d+ (%-?%d+) (%-?%d+) (%-?%d+)$")
        local px, py, pz = Game.position(you())
        if x ~= nil and px ~= nil then
            local far = Game.distance(px, py, pz, tonumber(x) :: number / 100, tonumber(y) :: number / 100, tonumber(z) :: number / 100)
            if far < BLAST then
                get_hurt(slot, BLAST_HARM * (1 - far / BLAST))
            end
        end
    elseif what == "tpow" and slot == 0 and Coop.state == "guest" then
        local id, after, dx, dy = string.match(rest, "^(%d+) (%-?%d+) (%-?%d+) (%-?%d+)$")
        if id ~= nil then
            hear_power(tonumber(id) :: number, tonumber(after) :: number, tonumber(dx) :: number, tonumber(dy) :: number)
        end
    end
end)
Events.on("tick", function()
    if (Team.friendly or Down.some_turned) and Coop.is_on() then
        local player = you()
        if Game.exists(player) then
            look_at_shots(player)
        end
    end
end)

return true
end

parts["modes/last_breath"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Last Breath: the whole city has bad air, so now you are the one who cannot breathe and the zombies can. Run
-- from one pocket of fresh air to the next. None of them lasts, and each one is further away.

local Events = require("@/core/joined_base")("core/events")
local FreshAir = require("@/core/joined")("core/fresh_air")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Pickups = require("@/core/joined_2")("core/pickups")
local Route = require("@/core/joined_2")("core/route")
local Rules = require("@/core/joined_base")("core/rules")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Travel = require("@/core/joined_2")("core/travel")
local Wave = require("@/core/joined_2")("core/wave")
local Zombies = require("@/core/zombies")

local REACH = 9.0 -- metres around the middle of a pocket
local KILLS_FAST = 5.0 -- how much stronger its air is than a fan's
local BREATHE_IN = 4.0 -- times as fast as you run out
local TANK = "prop_am_tank_scuba_01a"
local TANK_NEAR, TANK_FAR = 25.0, 60.0
local TANK_OFF = 12.0 -- metres to the side of the way there
local CHOKE_EVERY = 1.0
local GIVE_UP_AT = 0.06 -- part of your health at which the bad air has won
local DOWN_MS = 2500
local WARN_AT = 15.0
local UP_AGAIN = 20.0 -- seconds of breath a friend has at least who was down
local TRIES = 16
local ZOMBIES_LAST = 900 -- seconds; the bad air suits them
local LEFT_BEHIND = 130.0
local FOR_A_POCKET, FOR_A_KILL, FOR_A_TANK, FOR_WINNING = 300, 50, 50, 1500

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = "Last Breath", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end

number("breath_seconds", "Your breath", "How long you last in the bad air before it hurts you.", " s", 60, 15, 300, 5, { 30, 45, 60, 90, 120 })
number("breath_pockets", "Pockets to reach", "The last one saves the city.", "", 8, 1, 30, 1, { 4, 8, 12, 20 })
number("breath_distance", "First pocket", "How far away it is. Twice as far when you are driving.", " m", 160, 50, 1000, 10, { 100, 160, 250, 500 })
number("breath_further", "Each next one is further by", "", " m", 25, 0, 300, 5, { 0, 25, 50, 100 })
number("breath_open", "A pocket lasts", "Counted from when you get there.", " s", 25, 5, 120, 5, { 10, 15, 25, 40, 60 })
number("breath_tank", "Breath from an air tank", "There is one on the way to each pocket.", " s", 20, 0, 120, 5, { 0, 10, 20, 40 })
number("breath_hurt", "The bad air does", "Health you lose every second once you are out of breath.", "%", 5, 1, 50, 1, { 2, 5, 10, 20 })
number("breath_zombies", "Zombies at first", "One more comes with every pocket.", "", 4, 0, 16, 1, { 2, 4, 6, 10 })
number("breath_haze", "Purple haze", "How thick the bad air looks. 0 is off.", "%", 50, 0, 100, 10, { 0, 30, 50, 80, 100 })

Settings.switch({ tab = "Last Breath", key = "breath_route", label = "Show the way", help = "The next pocket becomes your destination, by itself. Your own mark comes back after.", default = true })
Settings.switch({ tab = "Last Breath", key = "breath_marks", label = "Air tanks on the map", help = "A small white mark. The big mark is always the fresh air.", default = true })

local cfg = Settings.values
local kit = Host.screens

local function tank_breath(): number
    return Rules.values.breath_tank
end

local marks = Host.new_map_marks()

type Pocket = { x: number, y: number, z: number, closes: number?, mark: number?, ring: number? }

local breath = 0.0
local pocket: Pocket? = nil -- the one to go to, or the one you are in
local tank: Pickups.Pickup? = nil -- the one on the way there; there is never more than one
local shows_way = false
local reached = 0
local tanks = 0
local breaths: { [number]: any } = {} -- by slot: how a friend is doing
local inside = false
local next_choke = 0.0
local warned = false
local won, choked = false, false

local rules: { [string]: any } = {}
local Mode: any = { rules = rules }

local function set_rules()
    rules.hunt_you = true
    rules.bulletproof = false
    rules.limit_on = false
    rules.stale_air = false
    rules.air_seconds = ZOMBIES_LAST
    rules.lose_radius = LEFT_BEHIND
end
set_rules()

local function unmark(p: Pocket)
    for _, key in { "mark", "ring" } do
        local id = (p :: any)[key]
        if id ~= nil then
            marks:remove_blip(id);
            (p :: any)[key] = nil
        end
    end
end

local function friends(): any -- in a co-op game; core/roles says how
    return require("@/core/shared_city")("core/roles")
end

-- A place for a tank on the way to a pocket, or anywhere near you when there is none.
local function tank_place(player: string, x: number, y: number, z: number, p: Pocket): (number?, number, number)
    local away = TANK_NEAR + math.random() * (TANK_FAR - TANK_NEAR)
    local far = Game.distance(x, y, 0, p.x, p.y, 0)
    if far > away then
        local part = away / far
        local tx, ty, tz = Spots.around(x + (p.x - x) * part, y + (p.y - y) * part, z + (p.z - z) * part, TANK_OFF)
        if tx ~= nil then
            return tx, ty, tz
        end
    end
    return Spots.near(player, away, false)
end

local function forget_tank()
    if tank ~= nil then
        Pickups.remove(tank)
        tank = nil
    end
end

-- Puts the next pocket about so far away, and an air tank on the way. False when there is no street to put it on.
local function next_pocket(player: string): boolean
    local x, y, z = Game.position(player)
    if x == nil then
        return false
    end
    local away = (cfg.breath_distance + reached * cfg.breath_further) * (if Game.in_vehicle(player) then 2 else 1)
    local best, best_off = nil, math.huge
    local from = math.random() * math.pi * 2
    for i = 1, TRIES do
        local turn = from + i * 2.4 -- goes round in big steps, so the tries are well spread
        local sx, sy, sz = Spots.street(x + math.cos(turn) * away, y + math.sin(turn) * away, z, away * 0.5)
        if sx ~= nil then
            local off = math.abs(Game.distance(sx, sy, 0, x, y, 0) - away)
            if off < best_off then
                best, best_off = { x = sx, y = sy, z = sz }, off
            end
            if off < away * 0.2 then
                break
            end
        end
    end
    if best == nil then
        return false
    end
    local p: Pocket = { x = best.x, y = best.y, z = best.z, closes = nil, mark = nil, ring = nil }
    p.mark = marks:add_coord_blip(p.x, p.y, p.z, { color = Host.MARK_YELLOW, scale = 1.2 })
    p.ring = marks:add_radius_blip(p.x, p.y, p.z, math.max(REACH * 2, 25))
    pocket = p
    forget_tank() -- the one from before, or its mark would stay
    if tank_breath() > 0 then
        local tx, ty, tz = tank_place(player, x, y, z, p)
        if tx ~= nil then
            tank = Pickups.add({
                x = tx,
                y = ty,
                z = tz,
                model = TANK,
                color = Look.FRESH,
                on_map = { color = Host.MARK_WHITE, scale = 0.7 },
                unmarked = not cfg.breath_marks,
                on_take = function(): boolean
                    local least = breath
                    for _, m in friends().others() do
                        least = math.min(least, if breaths[m.slot] ~= nil then breaths[m.slot].left else least)
                    end
                    if least > cfg.breath_seconds - math.min(tank_breath(), cfg.breath_seconds) / 2 then
                        return false -- most of it would be wasted
                    end
                    for _, b in breaths do
                        b.left = math.min(cfg.breath_seconds, b.left + tank_breath())
                    end
                    breath = math.min(cfg.breath_seconds, breath + tank_breath())
                    tanks += 1
                    tank = nil
                    Events.fire("gain", string.format("+%d s  air tank", tank_breath()))
                    return true
                end,
            })
        end
    end
    return true
end

function Mode.goal(): string
    return if cfg.breath_pockets == 1 then "Reach a pocket of fresh air" else string.format("Reach %d pockets of fresh air, one after the other", cfg.breath_pockets)
end

function Mode.start(player: string)
    breath = cfg.breath_seconds
    table.clear(breaths)
    pocket, tank, reached, tanks = nil, nil, 0, 0
    inside, warned, won, choked = false, false, false, false
    next_choke = 0.0
    Wave.reset()
    if not next_pocket(player) then
        Outbreak.finish("No street around here. Try somewhere else", true)
        return
    end
    local mark = if cfg.breath_route then "end of the route on your map" else "yellow mark on your map" -- the route's pin covers ours
    Notices.say(if tank ~= nil and cfg.breath_marks then "The whole city has bad air. Run to the " .. mark .. ", that is fresh air. The small white one is an air tank" else "The whole city has bad air. Run to the " .. mark .. ", that is fresh air")
end

local function arrive(p: Pocket, by: string?)
    reached += 1
    p.closes = Game.now + cfg.breath_open
    FreshAir.open(p.x, p.y, p.z, REACH, cfg.breath_open, nil, KILLS_FAST)
    friends().air(p.x, p.y, p.z, REACH, cfg.breath_open)
    Events.fire("gain", string.format("+%d  pocket %d", FOR_A_POCKET, reached))
    if reached >= cfg.breath_pockets then
        won = true
        Outbreak.finish("The wind turns and blows the bad air out to sea. You made it")
        return
    end
    Notices.say(if by ~= nil then string.format("%s has opened a pocket. It lasts %d seconds", by, cfg.breath_open) else string.format("Breathe in. This one lasts %d seconds", cfg.breath_open))
    friends().say(nil, string.format("%s. It lasts %d seconds", if by ~= nil then by .. " has opened a pocket" else "The host has opened a pocket", cfg.breath_open))
end

-- Each friend has a breath of their own. It is kept here, so that it is the same for everybody.
Mode.air_rule = "The bad air keeps them going, but not you"
Mode.job = "Your breath runs out as well. Run to the fresh air on your map, whoever is there first opens it. An air tank fills up all of you"
function Mode.friend(m: any)
    local p, b = pocket, breaths[m.slot]
    if b == nil then
        b = { left = cfg.breath_seconds, at = Game.now, tell_at = 0.0, choke_at = 0.0 }
        breaths[m.slot] = b
    end
    local since = Game.now - b.at
    b.at = Game.now
    if since > 1.5 then
        b.left = math.max(b.left, UP_AGAIN) -- they were down: some air to get going again
    end
    since = math.min(since, 1)
    local there = p ~= nil and Game.distance(m.x, m.y, 0, p.x, p.y, 0) <= REACH and math.abs(m.z - p.z) < 8
    if there and (p :: Pocket).closes == nil then
        arrive(p :: Pocket, m.name)
        if won then
            return
        end
    end
    b.left = if there then math.min(cfg.breath_seconds, b.left + since * BREATHE_IN) else math.max(0, b.left - since)
    if b.left <= 0 and Game.now >= b.choke_at then
        b.choke_at = Game.now + CHOKE_EVERY
        friends().hurt(m.slot, cfg.breath_hurt)
    end
    if Game.now >= b.tell_at then
        b.tell_at = Game.now + 1
        local short = 1 - b.left / cfg.breath_seconds
        friends().mine(m.slot, "Breath", string.format("%d s", math.ceil(b.left)), if there then 0 else (12 + 40 * short * short) * cfg.breath_haze / 100)
    end
end

local function choke(player: string): boolean
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
    if type(most) ~= "number" or type(now) ~= "number" or most <= 0 then
        return false
    end
    local after = now - math.max(1, math.floor(most * cfg.breath_hurt / 100))
    if after <= most * GIVE_UP_AT then
        return true
    end
    Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, after, Game.NOBODY, false, false)
    return false
end

function Mode.thought(player: string)
    if Game.dead(player) then
        Outbreak.finish(string.format("You made it to %d of %d", reached, cfg.breath_pockets))
        return
    end
    local p = pocket
    local x, y, z = Game.position(player)
    if p == nil or x == nil then
        return
    end
    inside = Game.distance(x, y, 0, p.x, p.y, 0) <= REACH and math.abs(z - p.z) < 8
    if inside and p.closes == nil then
        arrive(p)
        if won then
            return
        end
    elseif p.closes ~= nil and Game.now >= p.closes then
        unmark(p)
        inside = false
        if next_pocket(player) then
            Notices.say("This air is used up. On to the next one")
        else
            p.closes = Game.now + 1 -- try again in a moment
            return
        end
    end
    if breath <= 0 and Game.now >= next_choke then
        next_choke = Game.now + CHOKE_EVERY
        if choke(player) then
            choked = true
            Outbreak.finish(string.format("You ran out of breath. You made it to %d of %d", reached, cfg.breath_pockets))
            Game.knock_over(player, DOWN_MS)
            return
        end
    end
    local low = breath <= WARN_AT
    if low and not warned then
        Notices.warn("You are running out of breath")
    end
    warned = low
    Wave.tick(player, math.min(Zombies.crowd(cfg.breath_zombies + reached), cfg.max_zombies), 3.0)
end

local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end

Events.on("tick", function(step)
    marks:tick()
    local p = pocket
    if running() and cfg.breath_route and p ~= nil and p.closes == nil then
        Route.to(p.x, p.y, p.z)
        shows_way = true
    elseif shows_way then
        shows_way = false
        Route.clear()
    end
    if running() then
        breath = if inside then math.min(cfg.breath_seconds, breath + step * BREATHE_IN) else math.max(0, breath - step)
    end
end)
Events.on("unload", function()
    if shows_way then
        Route.clear()
    end
    marks:cleanup()
end)

function Mode.stop()
    if pocket ~= nil then
        unmark(pocket)
        pocket = nil
    end
    forget_tank()
    if shows_way then
        shows_way = false
        Route.clear()
    end
    inside = false
    Wave.reset()
end

function Mode.status(): string
    return string.format("%d of %d pockets, %d s of breath left", reached, cfg.breath_pockets, math.ceil(breath))
end

function Mode.card(): any
    local p = pocket
    local where: { any } = { "Fresh air", "-" }
    if p ~= nil and p.closes ~= nil then
        where = { "It lasts", string.format("%d s", math.max(0, math.ceil(p.closes - Game.now))) }
    elseif p ~= nil then
        local x, y = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        if x ~= nil then
            where = { "Fresh air in", string.format("%d m", Game.distance(x, y, 0, p.x, p.y, 0)) }
        end
    end
    return {
        title = if inside then "Breathe in" else "Hold your breath",
        stats = { { "Breath", string.format("%d s", math.ceil(breath)) }, where, { "Pockets", string.format("%d of %d", reached, cfg.breath_pockets) }, { "Zombies", #Zombies.list } },
    }
end

local function score(): number
    return Score.extra + reached * FOR_A_POCKET + Score.kills * FOR_A_KILL + tanks * FOR_A_TANK + (if won then FOR_WINNING else 0)
end

function Mode.result(): any
    local best, beaten = Score.best("best_last_breath", score())
    if won then
        Score.did("won_last_breath")
    end
    return {
        title = if won then "You can breathe" elseif choked then "Out of breath" else "Not this time",
        line = if won then "The wind has turned" else "The bad air is still there",
        stats = {
            { "Score", score() },
            { "Pockets reached", string.format("%d of %d", reached, cfg.breath_pockets) },
            { "Air tanks", tanks },
            { "Your kills", Score.kills },
            { "People lost", Zombies.stats.killed },
            { "You lasted", Score.time() },
        },
        best = tostring(best),
        new_best = beaten,
    }
end

-- The haze: one see-through sheet over everything, thicker as you run out.
if kit ~= nil then
    kit.hud(function()
        if not running() or inside or cfg.breath_haze == 0 or kit.busy() then
            return
        end
        local short = 1 - breath / cfg.breath_seconds
        local thick = (0.12 + 0.4 * short * short) * cfg.breath_haze / 100
        kit.draw.rect(0, 0, kit.draw.width(), 1080, { Look.BREATH_DEEP[1], Look.BREATH_DEEP[2], Look.BREATH_DEEP[3], thick })
    end)
end

-- What the test runs can jump to; see core/trial.luau.
local going_to: Pocket? = nil

local function leave_with(seconds: number): (string, number) -> boolean
    return function(player, try)
        local p = pocket
        if try == 1 and p ~= nil and inside then
            p.closes = Game.now -- or you would breathe in again
        end
        breath = seconds
        return not inside
    end
end

Mode.trial = {
    settings = { breath_distance = 120, breath_further = 10, breath_pockets = 4, breath_seconds = 45, breath_open = 20 },
    steps = {
        {
            name = "The next pocket of fresh air",
            run = function(player, try)
                local p = pocket
                if try == 1 then
                    going_to = nil
                end
                if p == nil then
                    return false
                elseif p.closes == nil and going_to ~= p then
                    going_to = p
                    Travel.to(player, p.x, p.y, p.z)
                elseif p.closes ~= nil then
                    if going_to == p then
                        return true
                    end
                    p.closes = Game.now
                end
                return false
            end,
        },
        { name = "Nearly out of breath", run = leave_with(12) },
        { name = "Out of breath", run = leave_with(0) },
    },
    win = function()
        reached = cfg.breath_pockets
        won = true
        Outbreak.finish("The wind turns and blows the bad air out to sea. You made it")
    end,
    lose = function(player)
        choked = true
        Outbreak.finish(string.format("You ran out of breath. You made it to %d of %d", reached, cfg.breath_pockets))
        Game.knock_over(player, DOWN_MS)
    end,
}

return Mode
end

parts["base/furnish"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: furniture for your base. You pick a piece from a list and it is in your hands: it stands where you look, you turn it,
-- raise it, flip through others of its kind and put it down, or take up what stands there already. How that works follows the
-- home editor of Homestead by Seven, who said yes to it: see licenses/Fair-Profile.txt. The code is our own.
--
-- What stands is in `deco` of the base, each with its model, its place, the way it points, and how far over the ground it is.
-- In a game together friends see it by itself (core/same_things), but not what is still in your hands.

local Events = require("@/core/joined_base")("core/events")
local Furniture = require("@/core/joined_tricks")("base/furniture")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Objects = require("@/core/joined_2")("core/objects")
local Place = require("@/core/joined_missions")("base/furnish_place")
local Shop = require("@/core/joined_screens")("ui/shop")
local UseKey = require("@/core/joined_2")("core/use_key")

local TAKES_WITHIN = 6.0 -- metres from you
local TURN, FINE, LIFT = math.rad(15), math.rad(1), 0.05
local REPEATS_AFTER, REPEATS = 0.4, 0.09 -- seconds that a key is held
local LOWEST, HIGHEST = -0.5, 2.0 -- metres that you can move it up and down
local COMES_IN, TRY_AGAIN, LOOKS = 5.0, 20.0, 1.0 -- seconds
local EVERY = 0.12 -- seconds between two that are made
local MAKES_HAPPY, HAPPY_MOST = 5, 3 -- so many pieces for one more mood in the morning
-- What you would do with the same keys.
local BLOCKED = { "ATTACK", "ATTACK2", "AIM", "MELEE_ATTACK", "MELEE_ATTACK_LIGHT", "MELEE_ATTACK_HEAVY", "MELEE_BLOCK", "SELECT_WEAPON", "TOGGLE_HOLSTER", "NEXT_WEAPON", "PREV_WEAPON", "RELOAD", "COVER", "PHONE", "CONTEXT", "DUCK", "ENTER" }

type Piece = { model: string, x: number, y: number, z: number, heading: number, up: number }
type Hand = { kind: any, models: { string }, at: number, turn: number, lift: number, heading: number, old: Piece?, ghost: any, shown: string?, waits: any, place: Piece?, why: string? }

local Furnish = {}

Furnish.on = false -- something is in your hands, or you look for something to take up
Furnish.most = 24

local hand: Hand? = nil
local aimed: Piece? = nil -- what you would take up
local built: { [Piece]: any } = {}
local again: { [Piece]: number } = setmetatable({}, { __mode = "k" }) :: any -- when one that did not come is tried once more
local leaving: { any } = {} -- asked for and not wanted any more, before they came
local held: { [string]: number } = {}
local next_make, next_look, next_aim = 0.0, 0.0, 0.0
local base: any = nil

local function soft(handle: string)
    Game.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", handle, false, false, false)
    Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", handle, true)
end

local function stand(handle: string, p: Piece)
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", handle, p.x, p.y, p.z, false, false, false, 0.0)
    Game.call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", handle, 0, 0, p.heading, 2, true)
end

-- One that has not come yet is taken away when it does, or it would stand there for good.
local function drop(object: any)
    if object == nil then
        return
    elseif object.handle == nil and Objects.find(object) == nil then
        table.insert(leaving, object)
    else
        Objects.remove(object)
    end
end

local function drop_ghost()
    if hand ~= nil and hand.ghost ~= nil then
        drop(hand.ghost)
        hand.ghost = nil
    end
end

-- What stands ------------------------------------------------------------------------------------------

local function hide(piece: Piece)
    drop(built[piece])
    built[piece] = nil
end

local function keep(x: number, y: number, z: number)
    for piece, object in table.clone(built) do
        if object.handle == nil then
            object.handle = Objects.find(object)
            if object.handle ~= nil then
                stand(object.handle, piece)
                Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", object.handle, true)
            elseif Game.now - object.since > COMES_IN then
                hide(piece)
                again[piece] = Game.now + TRY_AGAIN
                Host.log("holdout: " .. piece.model .. " did not come")
            end
        elseif Game.now >= next_look and not Game.exists(object.handle) then
            built[piece] = nil -- the game took it
        end
    end
    if Game.now >= next_look then
        next_look = Game.now + LOOKS
    end
    if Game.now < next_make or not Game.room("extra") then
        return
    end
    for _, piece in base.deco do
        -- None comes up around you.
        if built[piece] == nil and Game.now >= (again[piece] or 0) and (piece.up > 0.9 or Game.distance(x, y, 0, piece.x, piece.y, 0) > 0.8 or math.abs(z - piece.z) > 3) then
            next_make = Game.now + EVERY
            built[piece] = Objects.create(piece.model, piece.x, piece.y, piece.z)
            return
        end
    end
end

-- In your hands ---------------------------------------------------------------------------------------

local function take(kind: any, model: string, old: Piece?)
    local _, _, heading = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    local models = Furniture.models(kind)
    hand = { kind = kind, models = models, at = table.find(models, model) or 1, turn = 0, lift = 0, heading = if old ~= nil then old.heading else heading or 0, old = old, ghost = nil, shown = nil, waits = nil, place = nil, why = nil }
    aimed, Furnish.on = nil, true
    base.in_hand = old -- so that it is not forgotten when the game ends now
    table.clear(held)
    Host.log(string.format("holdout: %s is in your hands", model))
end

local function back(piece: Piece)
    table.insert(base.deco, piece)
end

-- Nothing is in your hands any more; what you were moving stands where it was.
function Furnish.stop()
    drop_ghost()
    if hand ~= nil and hand.old ~= nil and base ~= nil and not base.theirs then
        back(hand.old)
    end
    if aimed ~= nil and built[aimed] ~= nil and Game.exists(built[aimed].handle) then
        Game.call("ENTITY::RESET_ENTITY_ALPHA", "h->", built[aimed].handle)
    end
    hand, aimed, Furnish.on = nil, nil, false
    if base ~= nil then
        base.in_hand = nil
    end
end

local function aim_at(piece: Piece?)
    if aimed == piece then
        return
    end
    for one, alpha in { [aimed or 0] = 255, [piece or 0] = 150 } :: any do
        local object = if one ~= 0 then built[one] else nil
        if object ~= nil and object.handle ~= nil and Game.exists(object.handle) then
            if alpha == 255 then
                Game.call("ENTITY::RESET_ENTITY_ALPHA", "h->", object.handle)
            else
                Game.call("ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", object.handle, alpha, false)
            end
        end
    end
    aimed = piece
end

-- Pressed now, or held for a while, and then again and again.
local function press(key: string, button: string): boolean
    local now = Host.key_pressed(key) or Host.button_pressed(button)
    if now then
        held[key] = Game.now + REPEATS_AFTER
    elseif (Host.key_held(key) or Host.button_held(button)) and held[key] ~= nil and Game.now >= held[key] then
        held[key] = Game.now + REPEATS
        now = true
    end
    return now
end

local function once(key: string, button: string): boolean
    return Host.key_pressed(key) or Host.button_pressed(button)
end

local function look_for_one(x: number, y: number, z: number)
    if Game.now < next_aim then
        return
    end
    next_aim = Game.now + 0.1
    local ax, ay, az, dx, dy, dz = Place.view(x, y, z)
    local best, least = nil, 0.5 -- radians beside where you look
    for _, piece in base.deco do
        local size = Furniture.size(piece.model)
        local ox, oy, oz = piece.x - (ax or 0), piece.y - ay, piece.z + (size[3] + size[6]) / 2 - az
        local far = math.sqrt(ox * ox + oy * oy + oz * oz)
        if ax ~= nil and (base.theirs or built[piece] ~= nil) and far < TAKES_WITHIN then
            local off = math.acos(math.clamp((ox * dx + oy * dy + oz * dz) / math.max(far, 0.01), -1, 1))
            if off < least then
                best, least = piece, off
            end
        end
    end
    aim_at(best)
end

local function hold_it(h: Hand, x: number, y: number, z: number)
    local step = if Host.key_held("SHIFT") or Host.button_held("LS") then FINE else TURN
    if press("LEFT", "LB") then
        h.turn += step
    elseif press("RIGHT", "RB") then
        h.turn -= step
    end
    if press("UP", "DPAD_UP") then
        h.lift = math.min(h.lift + LIFT, HIGHEST)
    elseif press("DOWN", "DPAD_DOWN") then
        h.lift = math.max(h.lift - LIFT, LOWEST)
    end
    if #h.models > 1 and h.old == nil then
        if once("E", "DPAD_RIGHT") then
            h.at = h.at % #h.models + 1
        elseif Host.key_pressed("Q") then
            h.at = (h.at - 2) % #h.models + 1
        end
    end
    local model = h.models[h.at]
    local ghost = h.ghost
    if ghost ~= nil and ghost.handle == nil then
        ghost.handle = Objects.find(ghost)
        if ghost.handle ~= nil then
            soft(ghost.handle)
            Game.call("ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", ghost.handle, 190, false)
        elseif Game.now - ghost.since > COMES_IN then
            drop_ghost()
            table.remove(h.models, h.at)
            Host.log("holdout: " .. model .. " did not come, so it is off the list")
            if #h.models == 0 or h.old ~= nil then
                Furnish.stop()
                Notices.say("That one is not here")
            else
                h.at = math.min(h.at, #h.models)
            end
            return
        end
    elseif ghost ~= nil and not Game.exists(ghost.handle) then
        h.ghost = nil
        return
    elseif ghost ~= nil and h.shown ~= model then
        drop_ghost()
        h.place = nil
        return
    elseif ghost == nil then
        if h.waits == nil or h.waits.handle ~= nil or Game.now - h.waits.since > COMES_IN then -- the same one just went up there
            if not Game.room("extra") then
                h.why = "There is too much around here right now"
                return
            end
            h.ghost = Objects.create(model, x, y, z + 3)
            h.ghost.hidden = true -- friends' games hear of it once it is down
            h.shown, h.waits = model, nil
        end
        return
    end
    if ghost.handle == nil then
        return
    end
    local p, why = Place.for_it(base, h, model, x, y, z)
    h.place, h.why = p, why
    if p ~= nil then
        stand(ghost.handle, p)
    end
end

-- What the "Do it" key does meanwhile. True when something changed.
function Furnish.press(): boolean
    local h = hand
    if h == nil then
        local piece = aimed
        local kind = if piece ~= nil then Furniture.kind(piece.model) else nil
        if piece == nil or kind == nil then
            return false
        end
        aim_at(nil)
        if not base.theirs then -- a friend's stays where it is until the host's game has moved it
            table.remove(base.deco, table.find(base.deco, piece) :: number)
            hide(piece)
        end
        take(kind, piece.model, piece)
        return false -- kept as it was until it is down again
    end
    local p = h.place
    if p == nil or h.why ~= nil then
        Notices.say(h.why or "Wait, it is on its way")
        return false
    elseif h.old == nil and #base.deco >= Furnish.most then
        Notices.say(string.format("%d pieces is the most. Take something away first", Furnish.most))
        return false
    elseif h.old == nil and base.stash.wood < 1 then
        Notices.say("No wood left. Bring some home")
        return false
    end
    if base.theirs then
        base.send(p, h.old)
        drop_ghost()
        h.place = nil
        if h.old ~= nil then
            hand = nil
        end
        return true
    end
    if h.old == nil then
        base.stash.wood -= 1
    end
    drop_ghost()
    table.insert(base.deco, p)
    built[p] = Objects.create(p.model, p.x, p.y, p.z)
    h.waits, h.place = built[p], nil
    Host.log(string.format("holdout: %s stands at %.1f %.1f %.1f, %d pieces", p.model, p.x, p.y, p.z, #base.deco))
    if h.old ~= nil then
        hand, base.in_hand = nil, nil -- and on to the next one to move
    end
    return true
end

-- Takes one away for good. Its wood comes back.
local function take_away(piece: Piece)
    local i = table.find(base.deco, piece)
    if i ~= nil then
        table.remove(base.deco, i)
    end
    if base.theirs then
        base.send(nil, piece)
        return
    end
    base.stash.wood += 1
    Notices.say(string.format("%s is gone, and its wood is back", Furniture.name(piece.model)))
end

function Furnish.says(): any
    local pad = UseKey.on_pad()
    local h = hand
    if h == nil then
        local stop = if pad then UseKey.on_it("B") .. " stops" else "BACK stops"
        if aimed == nil then
            return { key = false, text = "Look at what you want to move", more = stop }
        end
        return { key = true, text = "Pick it up: " .. string.lower(Furniture.name(aimed.model)), more = (if pad then "D-pad right takes it away, " else "DELETE takes it away, ") .. stop }
    end
    local what = string.lower(h.kind[2])
    if #h.models > 1 and h.old == nil then
        what ..= string.format(" %d of %d", h.at, #h.models)
    end
    local more = if pad then string.format("%s and %s turn, D-pad up and down move%s, %s stops", UseKey.on_it("LB"), UseKey.on_it("RB"), if h.old == nil then ", right another one" else "", UseKey.on_it("B")) else string.format("LEFT and RIGHT turn, UP and DOWN move%s, BACK or DELETE stops", if h.old == nil then ", Q and E another one" else "")
    if h.place == nil and h.why == nil then
        return { key = false, text = "Here it comes: " .. what, more = more }
    elseif h.why ~= nil then
        return { key = false, text = h.why, more = more }
    end
    return { key = true, text = "Put it here: " .. what, more = more }
end

-- Every frame. `shown`: the base stands and is close; `may`: this is a moment to furnish it. True when something changed.
function Furnish.tick(b: any, player: string, shown: boolean, may: boolean): boolean
    if b ~= base then
        Furnish.clear()
        base = b
    end
    local x, y, z = Game.position(player)
    if x == nil then
        return false
    end
    for piece in table.clone(built) do
        if not shown or table.find(b.deco, piece) == nil then
            hide(piece)
        end
    end
    if Furnish.on and (not may or not shown) then
        Furnish.stop()
        Notices.say("You put it back for now")
        return true
    end
    if shown and not b.theirs then
        keep(x, y, z)
    end
    if aimed ~= nil and table.find(b.deco, aimed) == nil then -- a friend was quicker
        aim_at(nil)
    end
    if not Furnish.on then
        return false
    end
    if Host.phone_has_keys or (Host.screens ~= nil and Host.screens.busy()) then
        return false
    end
    for _, action in BLOCKED do
        Game.call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, Host.hash("INPUT_" .. action), true)
    end
    if once("BACK", "B") or hand ~= nil and once("DELETE", "B") then
        local was = hand ~= nil and hand.old ~= nil
        Furnish.stop()
        Furnish.on = was -- from moving one back to looking for one
        return was
    end
    if hand ~= nil then
        hold_it(hand, x, y, z)
    elseif #b.deco == 0 then
        Furnish.stop()
    else
        look_for_one(x, y, z)
        if aimed ~= nil and once("DELETE", "DPAD_RIGHT") then
            local piece = aimed
            aim_at(nil)
            take_away(piece)
            return true
        end
    end
    return false
end

-- The list ---------------------------------------------------------------------------------------------

function Furnish.items(b: any): { any }
    local items = {}
    table.insert(items, { group = "Yours", name = "Move or take away", price = string.format("%d of %d", #b.deco, Furnish.most), help = "Look at a piece and pick it up, or take it away and get its wood back", run = function()
        if #b.deco == 0 then
            return "There is none yet"
        end
        Shop.close()
        hand, Furnish.on = nil, true
        return ""
    end })
    if not b.theirs then
    table.insert(items, { group = "Yours", name = "Take it all away", price = string.format("%d wood", #b.deco), help = "All of it goes, and the wood comes back", run = function()
        local many = Furnish.give_back(b)
        return if many == 0 then "There is none yet" else string.format("%d wood back", many)
    end })
    end
    for _, kind in Furniture.kinds do
        local models = Furniture.models(kind)
        if #models > 0 then
            table.insert(items, { group = kind[1], name = kind[2], price = "1 wood", help = string.format("%s. You have %d wood, and %d of %d pieces stand", if #models == 1 then "One kind" else string.format("%d kinds to flip through", #models), b.stash.wood, #b.deco, Furnish.most), run = function()
                if #b.deco >= Furnish.most then
                    return "That is the most. Take something away first"
                elseif b.stash.wood < 1 then
                    return "No wood"
                end
                Shop.close()
                take(kind, models[1], nil)
                return ""
            end })
        end
    end
    return items
end

-- All of it is packed up for good. Says how much wood that is.
function Furnish.give_back(b: any): number
    Furnish.stop()
    local many = #b.deco
    b.stash.wood += many
    b.deco = {}
    return many
end

function Furnish.cheer(b: any): number
    return math.min(math.floor(#b.deco / MAKES_HAPPY), HAPPY_MOST)
end

-- On the road, each is where it stood as the RV sees it: out on the side of the yard, ahead, and up from the ground. So it goes
-- to the same place at the next camp, on whichever side the yard is there.
local function side_of(b: any, way: number): number
    return if b.yard ~= 0 then (if b.yard < 0 then -1 else 1) else way
end

function Furnish.pack(b: any, way: number)
    Furnish.stop()
    local side, c, s = side_of(b, way), math.cos(b.vh), math.sin(b.vh)
    for _, p in b.deco do
        local dx, dy = p.x - b.vx, p.y - b.vy
        p.x, p.y, p.z, p.heading = (dx * c + dy * s) * side, dy * c - dx * s, 0, (p.heading - b.vh) * side
    end
end

function Furnish.unpack(b: any, way: number, floor: number)
    local side, c, s = side_of(b, way), math.cos(b.vh), math.sin(b.vh)
    for _, p in b.deco do
        local out = if b.yard ~= 0 then math.min(p.x, b.yw + math.abs(b.yard) - 0.35) else p.x
        local most = if b.yard ~= 0 then require("@/core/joined_holdout")("base/yard").half(b) - 0.35 else math.huge
        local a, l = out * side, math.clamp(p.y, -most, most)
        p.x, p.y, p.heading = b.vx + a * c - l * s, b.vy + a * s + l * c, p.heading * side + b.vh
        p.z = (Place.ground(p.x, p.y, floor) or floor - 1) + p.up
    end
end

-- Nothing of it is in the world any more. The base still has it.
function Furnish.clear()
    Furnish.stop()
    for piece in table.clone(built) do
        hide(piece)
    end
    base = nil
end

Events.on("tick", function()
    for i = #leaving, 1, -1 do
        local object = leaving[i]
        if Objects.find(object) ~= nil or Game.now - object.since > COMES_IN * 3 then
            table.remove(leaving, i)
            Objects.remove(object)
        end
    end
end)
Events.on("unload", Furnish.clear)

return Furnish
end

parts["core/roles"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A part for friends in the host's game, whichever mode it is. What everybody has is in core/team: kills, cans, things to pick up,
-- the card. This is for what one mode alone needs, such as boards, breath or the list on the bus.
--
-- The host's game runs the mode. It can have these, all optional and only ever called there:
--   Mode.job               words for friends when it begins; {key} is their "Do it" key
--   Mode.friend_calm       true: zombies do nothing to them, for they are on their side
--   Mode.friend(m)         four times a second for each friend on their feet: m.slot, m.name, m.x, m.y, m.z, m.heading, and m.ped,
--                          the body that stands for them, which is nil while it is on its way
--   Mode.friend_does(m)    they pressed that key
--   Mode.friend_picks(m, n, what)   they took the n-th line of a list that Roles.list showed them
--
-- As events, which arrive once and in order:
--   host to a friend  "rjob <key 0 or 1><calm 0 or 1> <words>", "rsay <words>", "rmine <name>=<value>=<haze percent>", "rhurt <percent>",
--                     "rlist <title>|<name>=<price>|...", "rfull", "rair <x> <y> <z> <reach> <seconds>",
--                     "rgust <x> <y> <z> <heading>" in centimetres and hundredths, "rend"
--   a friend to host  "rdo", "rtake <line> <name>"

local City = require("@/core/shared_city")("core/shared_city")
local Coop = require("@/core/joined_extras_2")("core/coop")
require("@/core/shared_city")("core/team") -- first: its card goes under ours
local Down = require("@/core/joined_extras_2")("core/down")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Gear = require("@/core/joined")("core/gear")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Shop = require("@/core/joined_screens")("ui/shop")
local Stage = require("@/core/joined_base")("ui/stage")
local StandIn = require("@/core/joined_quests")("core/stand_in")
local UseKey = require("@/core/joined_2")("core/use_key")
local YourSkin = require("@/core/joined_tricks")("core/your_skin")

local EVERY = 0.25
local SILENT = 5.0 -- seconds without a word: they can't do anything now
local LEAST = 0.06 -- of your health: a mode of the host's takes no more than that, and with "down" on you are down by then
local AGAIN = 0.4 -- seconds between two presses
local LONGEST = 190

local Roles = { on = true, instead = nil :: any } -- instead: what a quest has for friends, in place of its mode
Roles.done = 0 -- for the log

local mine: { name: string, value: string, haze: number }? = nil
local job, has_key = "", false
local air: { x: number, y: number, z: number, reach: number, till: number }? = nil
local next_think, next_press, next_puff = 0.0, 0.0, 0.0
local told: any = nil -- the mode whose job was told
local failed: { [any]: boolean } = {}

local function clean(text: any): string
    return (string.sub(string.gsub(tostring(text), "[^%w %.,:;%-%+%%/!%?%(%)'{}]", ""), 1, LONGEST))
end
local function hosts(): boolean
    return Coop.state == "hosting"
end
local function mode_now(): any
    return if Roles.on and hosts() and Outbreak.phase ~= "off" and not City.runs() then Roles.instead or Outbreak.mode else nil
end

local function mate(slot: number): any
    local body = StandIn.list[slot]
    local place = if body ~= nil then body.places[#body.places] else nil
    if place == nil or body.flags % 2 ~= 0 or Game.now - body.heard_at > SILENT then
        return nil
    end
    local ped = if body.ped ~= nil and Game.exists(body.ped) then body.ped else nil
    return { slot = slot, name = body.name, x = place.x, y = place.y, z = place.z, heading = place.h, ped = ped }
end

-- The host's friends on their feet. Empty when nobody plays along, so a mode can ask at any time.
function Roles.others(): { any }
    local all = {}
    if Roles.on and hosts() then
        for slot in StandIn.list do
            table.insert(all, mate(slot))
        end
    end
    return all
end
-- One of them within so many metres, or nil.
function Roles.near(x: number, y: number, z: number, reach: number, up: number?): any
    for _, m in Roles.others() do
        if Game.distance(m.x, m.y, 0, x, y, 0) <= reach and math.abs(m.z - z) <= (up or 8) then
            return m
        end
    end
    return nil
end

function Roles.say(slot: number?, text: string)
    Coop.tell(slot, "rsay " .. clean(text))
end
-- Their own line on the card, in the place of the host's with the same name, and how thick the haze before their eyes is.
function Roles.mine(slot: number, name: string, value: string, haze: number)
    Coop.tell(slot, string.format("rmine %s=%s=%d", clean(name), clean(value), math.clamp(math.floor(haze), 0, 100)))
end
function Roles.hurt(slot: number, percent: number)
    Coop.tell(slot, string.format("rhurt %d", math.clamp(math.ceil(percent), 1, 100)))
end
function Roles.fill(slot: number?)
    Coop.tell(slot, "rfull")
end
function Roles.air(x: number, y: number, z: number, reach: number, seconds: number)
    if #Roles.others() > 0 then
        Coop.tell(nil, string.format("rair %.0f %.0f %.0f %.0f %.0f", x, y, z, reach, seconds))
    end
end
function Roles.gust(m: any)
    Coop.tell(nil, string.format("rgust %.0f %.0f %.0f %.0f", m.x * 100, m.y * 100, m.z * 100, m.heading * 100))
    Roles.show_gust(m.x, m.y, m.z, m.heading)
end
function Roles.show_gust(x: number, y: number, z: number, heading: number)
    local fx, fy = -math.sin(heading), math.cos(heading)
    for i = -3, 3 do
        Puffs.add({ x = x + fx * 0.8, y = y + fy * 0.8, z = z + 0.4, vx = (fx - fy * i * 0.2) * 14, vy = (fy + fx * i * 0.2) * 14, vz = 0.3, life = 0.8, size = 1.2, thick = 0.8, color = Look.FRESH })
    end
end
function Roles.list(slot: number, title: string, items: { { string } })
    local words = { clean(title) }
    for i = 1, math.min(#items, 16) do
        table.insert(words, (string.gsub(clean(items[i][1]), "=", "")) .. "=" .. clean(items[i][2]))
    end
    Coop.tell(slot, "rlist " .. string.sub(table.concat(words, "|"), 1, 850))
end

-- A mistake in one mode's part for friends must not end the host's game.
local function ask(mode: any, what: string, ...: any)
    if mode == nil or mode[what] == nil or failed[mode[what]] then
        return
    end
    local ok, problem = pcall(mode[what], ...)
    if not ok then
        failed[mode[what]] = true
        Host.problem("a friend's part, " .. what .. ": " .. tostring(problem))
    end
end

local function tell_job(slot: number?, mode: any)
    if mode.job ~= nil then
        Coop.tell(slot, string.format("rjob %d%d %s", if mode.friend_does ~= nil then 1 else 0, if mode.friend_calm then 1 else 0, clean(mode.job)))
    end
end

local function forget()
    if mine ~= nil or job ~= "" then
        Shop.close()
    end
    mine, air, job, has_key = nil, nil, "", false
    if Down.calm then
        Down.calm = false
        YourSkin.guest = nil
        if Down.since == nil then
            Grab.spares = nil
        end
    end
    StandIn.calm = false
end

-- What a friend hears ----------------------------------------------------------------------------------

local function hurt(percent: number)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Down.since ~= nil or not Game.exists(player) or Game.dead(player) then
        return
    end
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
    if type(most) == "number" and type(now) == "number" and most > 0 then
        local after = math.floor(math.max(most * LEAST, now - most * percent / 100))
        if after < now then
            Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, math.max(1, after), Game.NOBODY, false, false)
        end
    end
end

local function show_list(text: string)
    local words, items = string.split(text, "|"), {}
    for i = 2, #words do
        local name, price = string.match(words[i], "^([^=]+)=(.*)$")
        if name ~= nil then
            table.insert(items, { name = name, help = price, price = price, line = i - 1 })
        end
    end
    if #items == 0 then
        return
    end
    Shop.open({
        title = words[1],
        items = items,
        price = function(item): string
            return item.price
        end,
        buy = function(item): string
            Coop.tell(0, string.format("rtake %d %s", item.line, clean(item.name)))
            Shop.close()
            return ""
        end,
    })
end

local hears: { [string]: (string) -> () } = {
    rjob = function(text)
        local key, calm, words = string.match(text, "^(%d)(%d) (.+)$")
        if key ~= nil then
            job, has_key = string.gsub(words :: string, "{key}", UseKey.name()) :: string, key == "1"
            Host.log("your part: " .. job)
            Notices.answer() -- at once, before whatever else waits
            Notices.say(job)
            Down.calm = calm == "1"
            if Down.calm then
                Grab.spares = Game.call("PLAYER::PLAYER_PED_ID", "->h")
                YourSkin.guest = { ped = Grab.spares } -- you look it too
            end
        end
    end,
    rgust = function(text)
        local x, y, z, h = string.match(text, "^(%-?%d+) (%-?%d+) (%-?%d+) (%-?%d+)$")
        if x ~= nil then
            Roles.show_gust(tonumber(x) :: number / 100, tonumber(y) :: number / 100, tonumber(z) :: number / 100, tonumber(h) :: number / 100)
        end
    end,
    rsay = function(text)
        Notices.say(clean(text))
    end,
    rmine = function(text)
        local name, value, haze = string.match(text, "^([^=]+)=([^=]*)=(%d+)$")
        mine = if name ~= nil then { name = name, value = value :: string, haze = math.clamp(tonumber(haze) :: number, 0, 100) } else nil
    end,
    rhurt = function(text)
        hurt(math.clamp(tonumber(text) or 0, 0, 100))
    end,
    rfull = function()
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(player) and Gear.refill(player) then
            Notices.say("Your guns are full again")
        end
    end,
    rair = function(text)
        local x, y, z, reach, seconds = string.match(text, "^(%-?%d+) (%-?%d+) (%-?%d+) (%d+) (%d+)$")
        if x ~= nil then
            air = { x = tonumber(x) :: number, y = tonumber(y) :: number, z = tonumber(z) :: number, reach = tonumber(reach) :: number, till = Game.now + math.min(tonumber(seconds) :: number, 600) }
        end
    end,
    rlist = show_list,
    rend = forget,
}

Coop.on("event", function(slot: number, text: string)
    local what, rest = string.match(text, "^(r%l+) ?(.*)$")
    if what == nil or not Roles.on then
        return
    elseif hosts() then
        local mode, m = mode_now(), mate(slot)
        if mode == nil or m == nil then
            return
        elseif what == "rdo" then
            Roles.done += 1
            Host.log(string.format("roles: slot %d does it at %.0f %.0f %.0f", slot, m.x, m.y, m.z))
            ask(mode, "friend_does", m)
        elseif what == "rtake" then
            local line, name = string.match(rest, "^(%d+) (.+)$")
            if line ~= nil then
                ask(mode, "friend_picks", m, tonumber(line), name)
            end
        end
    elseif slot == 0 and Coop.state == "guest" and hears[what] ~= nil then
        hears[what](rest)
    end
end)
Coop.on("joined", function(slot: number)
    local mode = mode_now()
    if mode ~= nil and mode == told then
        tell_job(slot, mode)
    end
end)
Coop.on("ready", forget)
Coop.on("over", forget)
Coop.on("bodies", function(options: any)
    if type(options.roles) == "boolean" then
        Roles.on = options.roles
    end
end)

local plain_card = City.mode.card
function City.mode.card(): any
    local card = plain_card()
    if card ~= nil and mine ~= nil then
        local stats, found = {}, false
        for _, stat in card.stats do
            local same = stat[1] == mine.name
            found = found or same
            table.insert(stats, if same then { mine.name, mine.value } else stat)
        end
        if not found then
            table.insert(stats, 1, { mine.name, mine.value })
            stats[5] = nil
        end
        return { title = card.title, stats = stats }
    end
    return card
end

Events.on("tick", function()
    if not Coop.is_on() then
        return
    elseif not hosts() then
        if has_key and City.runs() and Down.since == nil and not Down.turned and Game.now >= next_press and UseKey.pressed() and not Shop.is_open() then
            next_press = Game.now + AGAIN
            if not require("@/core/zombies").part("base/camp_guest").press() then
                Coop.tell(0, "rdo")
            end
        end
        if air ~= nil and Game.now >= next_puff then
            next_puff = Game.now + 0.15
            local turn, off = math.random() * math.pi * 2, math.sqrt(math.random()) * air.reach
            Puffs.add({ x = air.x + math.cos(turn) * off, y = air.y + math.sin(turn) * off, z = air.z + 0.3, vz = 0.8, life = 1.6, size = 1.0, thick = 0.7, color = Look.FRESH })
            if Game.now >= air.till then
                air = nil
            end
        end
        return
    elseif Game.now < next_think then
        return
    end
    next_think = Game.now + EVERY
    local mode = mode_now()
    StandIn.calm = mode ~= nil and mode.friend_calm == true
    if mode ~= told then
        if told ~= nil then
            Coop.tell(nil, "rend")
        end
        told = nil
        if mode ~= nil and #Roles.others() > 0 then
            told = mode
            tell_job(nil, mode)
        end
    end
    if mode ~= nil and mode.friend ~= nil then
        for _, m in Roles.others() do
            ask(mode, "friend", m)
        end
    end
end)

if Host.screens ~= nil then
    local kit = Host.screens
    Stage.hud(function()
        if mine ~= nil and mine.haze > 0 and City.runs() and not kit.busy() then
            kit.draw.rect(0, 0, kit.draw.width(), 1080, { Look.BREATH_DEEP[1], Look.BREATH_DEEP[2], Look.BREATH_DEEP[3], mine.haze / 100 })
        end
    end)
end

return Roles
end

parts["core/same_damage"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What a crash does to a vehicle, the same for everybody. A vehicle is broken in one game only: a player's own in theirs, and the
-- traffic in the host's. That game tells what is broken, and the others break it on their copy too. Dents can't be told.
--
--   to all      "dam <model> <state>"   of what you drive, or drove last
--   to all      "zdam <id> <state>"     from the host, of one in the shared city
--   to the host "zdam <id>"             a copy of it has just come: how is it?
--   to all      "wreck <model>", "zwreck <id>"   the same two, and it has blown up
--   to all      "zlie <id> <x> <y> <z>"   from the host, in centimetres: where a dead zombie has come to rest
-- A state: "<tires> <rims> <windows> <doors> <engine> <body> <gear up>", the first four with a bit for each, the next two of 1000.
--
-- The game trips over a vehicle that isn't all there, and freezes. So it is only asked about one that core/car_looks finds whole.

local City = require("@/core/shared_city")("core/shared_city")
local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Looks = require("@/core/joined")("core/car_looks")
local StandIn = require("@/core/joined_quests")("core/stand_in")

local Blasts = require("@/core/joined_extras_2")("core/blasts")

local LOOKS_EVERY, CITY_EVERY, ASKS_EVERY, AGAIN = 0.5, 0.1, 0.25, 5.0 -- seconds
local CITY_SLOWLY = 0.5 -- seconds, where looking at the game's memory is slow
local SAFE, BLAST, BLAST_WAITS = 8.0, 5.0, 5.0 -- metres to you, metres around a friend's explosion, seconds
local RESTS_AFTER, RESTS_OFF, RESTS_MOST = 2.5, 0.35, 20.0 -- seconds, metres, metres
local WHEELS, WINDOWS, DOORS = 8, 8, 6
local STEP = 50 -- health is told in steps, or every scratch would be a message
local SMOKES = 150 -- of 1000. Less than that on a copy, and it burns and blows up by itself
local KEEPS = 60 -- vehicles

type State = { tires: number, rims: number, windows: number, doors: number, engine: number, body: number, gear: number }

type Done = { text: string, state: State }
local done: { [string]: Done } = {} -- by vehicle, what we have broken on it

local Damage = { on = true, laid = 0 }
City.wrecks = true
Damage.told, Damage.broken, Damage.wrecked = 0, 0, 0 -- for the log and the checks

local can: boolean? = nil
local function able(): boolean
    if can == nil then
        can = true
        for _, name in { "GET_VEHICLE_BODY_HEALTH", "SET_VEHICLE_BODY_HEALTH", "GET_VEHICLE_ENGINE_HEALTH", "SET_VEHICLE_ENGINE_HEALTH", "IS_VEHICLE_TYRE_BURST", "SET_VEHICLE_TYRE_BURST", "IS_VEHICLE_WINDOW_INTACT", "SMASH_VEHICLE_WINDOW", "_IS_VEHICLE_DOOR_BROKEN", "SET_VEHICLE_DOOR_BROKEN" } do
            can = can and Host.has_native("VEHICLE::" .. name)
        end
        Host.log("coop: damage to vehicles can" .. (if can then "" else "not") .. " be shared")
    end
    return can == true
end

function Damage.forget() -- for the checks
    can = nil
end

local stepped: { [string]: boolean } = {}
local function step_once(what: string) -- a line before the first of each, so that a freeze has a name
    if not stepped[what] then
        stepped[what] = true
        Host.step("step: damage, " .. what)
    end
end

local function bits(most: number, test: (number) -> boolean): number
    local all = 0
    for i = 0, most - 1 do
        if test(i) then
            all += 2 ^ i
        end
    end
    return all
end

-- What is broken -------------------------------------------------------------------------------------

-- A window that was never there isn't whole either. So only those count that were whole when we looked before.
local whole: { [string]: number } = {}
local many = 0

local function health(vehicle: string, name: string): number
    local h = Game.call("VEHICLE::" .. name, "h->f32", vehicle)
    return if type(h) == "number" and h == h then math.clamp(math.floor(h / STEP + 0.5) * STEP, 0, 1000) else 1000
end

local function look(vehicle: string): State?
    if not Looks.whole(vehicle) then
        return nil
    end
    step_once("how is one")
    local state = { tires = 0, rims = 0, windows = 0, doors = 0, engine = health(vehicle, "GET_VEHICLE_ENGINE_HEALTH"), body = health(vehicle, "GET_VEHICLE_BODY_HEALTH"), gear = 0 }
    if whole[vehicle] == nil then
        if many >= KEEPS then
            table.clear(whole)
            many = 0
        end
        whole[vehicle] = 0
        many += 1
    end
    if Looks.glass(vehicle) then
        step_once("its windows")
        local now = bits(WINDOWS, function(i)
            return Game.call("VEHICLE::IS_VEHICLE_WINDOW_INTACT", "h,i32->b", vehicle, i) == true
        end)
        whole[vehicle] = bit32.bor(whole[vehicle], now)
        state.windows = bit32.band(bit32.bor(whole[vehicle], if done[vehicle] ~= nil then done[vehicle].state.windows else 0), bit32.bnot(now))
    end
    step_once("its tires")
    state.tires = bits(WHEELS, function(i)
        return Game.call("VEHICLE::IS_VEHICLE_TYRE_BURST", "h,i32,b->b", vehicle, i, false) == true
    end)
    if state.tires ~= 0 then
        state.rims = bits(WHEELS, function(i)
            return bit32.btest(state.tires, 2 ^ i) and Game.call("VEHICLE::IS_VEHICLE_TYRE_BURST", "h,i32,b->b", vehicle, i, true) == true
        end)
    end
    step_once("its doors")
    state.doors = bits(DOORS, function(i)
        return Game.call("VEHICLE::_IS_VEHICLE_DOOR_BROKEN", "h,i32->b", vehicle, i) == true
    end)
    return state
end

local function write(s: State): string
    return string.format("%d %d %d %d %d %d %d", s.tires, s.rims, s.windows, s.doors, s.engine, s.body, s.gear)
end
local function read(text: string): State?
    local a, b, c, d, e, f, g = string.match(text, "^(%d+) (%d+) (%d+) (%d+) (%d+) (%d+) (%d)$")
    if a == nil then
        return nil
    end
    return {
        tires = bit32.band(tonumber(a) :: number, 255), rims = bit32.band(tonumber(b) :: number, 255), windows = bit32.band(tonumber(c) :: number, 255), doors = bit32.band(tonumber(d) :: number, 63),
        engine = math.min(tonumber(e) :: number, 1000), body = math.min(tonumber(f) :: number, 1000), gear = tonumber(g) :: number,
    }
end

-- The same on a copy ---------------------------------------------------------------------------------

local NEW: State = { tires = 0, rims = 0, windows = 0, doors = 0, engine = 1000, body = 1000, gear = 0 }

local function each(mask: number, most: number, fn: (number) -> ())
    for i = 0, most - 1 do
        if bit32.btest(mask, 2 ^ i) then
            fn(i)
        end
    end
end

-- Returns true when it looks like that now. It is not hurt by anything else here, and isn't again when we are done.
local function wear(vehicle: string, text: string): boolean
    local was = done[vehicle]
    if was ~= nil and was.text == text then
        return true
    end
    local new = read(text)
    if new == nil or not Game.exists(vehicle) or not Looks.whole(vehicle) then
        return false
    end
    local old = if was ~= nil then was.state else NEW
    local function less(now: number, before: number): boolean
        return bit32.band(before, bit32.bnot(now)) ~= 0
    end
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", vehicle, false)
    if less(new.tires, old.tires) or less(new.windows, old.windows) or less(new.doors, old.doors) or new.body > math.max(old.body, SMOKES) + STEP then
        step_once("mended")
        Game.call("VEHICLE::SET_VEHICLE_FIXED", "h->", vehicle)
        old = NEW
    end
    if new.body ~= old.body then
        step_once("health")
        Game.call("VEHICLE::SET_VEHICLE_BODY_HEALTH", "h,f32->", vehicle, math.max(new.body, SMOKES))
    end
    if new.engine ~= old.engine then
        Game.call("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", vehicle, math.max(new.engine, SMOKES))
    end
    local panes = bit32.band(new.windows, bit32.bnot(old.windows))
    if panes ~= 0 and Looks.glass(vehicle) then
        step_once("break a window")
        each(panes, WINDOWS, function(i)
            if Game.call("VEHICLE::IS_VEHICLE_WINDOW_INTACT", "h,i32->b", vehicle, i) == true then
                Game.call("VEHICLE::SMASH_VEHICLE_WINDOW", "h,i32->", vehicle, i)
                Damage.broken += 1
            end
        end)
    end
    each(bit32.band(new.doors, bit32.bnot(old.doors)), DOORS, function(i)
        if Game.call("VEHICLE::_IS_VEHICLE_DOOR_BROKEN", "h,i32->b", vehicle, i) == false then
            step_once("take a door off")
            Game.call("VEHICLE::SET_VEHICLE_DOOR_BROKEN", "h,i32,b->", vehicle, i, true) -- gone at once: one that lies about takes a place in the game's list
            Damage.broken += 1
        end
    end)
    each(bit32.band(new.tires, bit32.bnot(old.tires)), WHEELS, function(i)
        if Game.call("VEHICLE::IS_VEHICLE_TYRE_BURST", "h,i32,b->b", vehicle, i, false) == false then
            step_once("a flat tire")
            Game.call("VEHICLE::SET_VEHICLE_TYRE_BURST", "h,i32,b,f32->", vehicle, i, bit32.btest(new.rims, 2 ^ i), 1000.0)
            Damage.broken += 1
        end
    end)
    if new.gear ~= old.gear and Host.has_native("VEHICLE::CONTROL_LANDING_GEAR") then
        step_once("landing gear")
        Game.call("VEHICLE::CONTROL_LANDING_GEAR", "h,i32->", vehicle, new.gear)
    end
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", vehicle, true)
    done[vehicle] = { text = text, state = new }
    return true
end

-- Wrecks ------------------------------------------------------------------------------------------------

local blows: { [string]: number } = {} -- vehicles that have to blow up, and until when we try
local blown: { [string]: number } = {}

-- It is a real explosion, so never with you beside it.
local function blow_up()
    local vehicle, till = next(blows)
    if vehicle == nil then
        return
    end
    for one, ends in table.clone(blows) do
        if not Game.exists(one) or Game.dead(one) or Game.now > ends then
            blows[one] = nil
        end
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local px, py, pz = nil, 0.0, 0.0
    if Game.exists(player) then
        px, py, pz = Game.position(player)
    end
    if px == nil then
        return
    end
    for one in blows do
        local x, y, z = Game.position(one)
        if x ~= nil and Game.distance(x, y, z, px, py, pz) > SAFE and Game.now - (blown[one] or -math.huge) > AGAIN and Looks.whole(one) then
            blown[one] = Game.now
            step_once("blow it up")
            Blasts.expect(x, y, z)
            Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", one, false)
            Game.call("VEHICLE::EXPLODE_VEHICLE", "h,b,b,h->", one, true, false, Game.NOBODY)
            Damage.wrecked += 1
            return -- one at a time
        end
    end
end

-- Who tells what --------------------------------------------------------------------------------------

local GOOD = write(NEW)
local mine, mine_said = "", ""
local next_look, next_city, next_ask, next_tidy = 0.0, 0.0, 0.0, 0.0
local theirs: { [number]: { model: string, text: string, wreck: boolean? } } = {} -- by slot
local city: { [number]: { handle: string, body: number, text: string, looked: boolean, wreck: boolean? } } = {} -- the host's, by number
local at_city = 0
local copies: { [number]: { vehicle: string, tries: number, at: number, text: string?, wreck: boolean? } } = {} -- a guest's

local function forget()
    mine, mine_said = "", ""
    table.clear(theirs)
    table.clear(city)
    table.clear(copies)
    table.clear(done)
    table.clear(whole)
    table.clear(blows)
    table.clear(blown)
    many = 0
end

local function look_at_mine()
    local vehicle = StandIn.my_car
    if vehicle == nil or not Game.exists(vehicle) then
        return
    elseif Game.dead(vehicle) then
        local was = string.match(mine_said, "^dam (%w+)")
        if vehicle == mine and was ~= nil then
            mine_said = "wreck " .. was
            Damage.told += 1
            Coop.tell(nil, mine_said)
        end
        return
    end
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", vehicle)
    local state = if type(model) == "string" then look(vehicle) else nil
    if state == nil then
        return
    end
    if Game.call("VEHICLE::IS_THIS_MODEL_A_PLANE", "u64->b", model) == true and Host.has_native("VEHICLE::GET_LANDING_GEAR_STATE") then
        step_once("landing gear, asked")
        local gear = Game.call("VEHICLE::GET_LANDING_GEAR_STATE", "h->i32", vehicle)
        state.gear = if gear == 1 or gear == 3 then 1 else 0 -- on its way up, or up
    end
    local text = string.format("dam %s %s", model, write(state))
    if text ~= mine_said or vehicle ~= mine then
        Damage.told += 1
        Coop.tell(nil, text)
        mine, mine_said = vehicle, text
    end
end

local function look_at_city() -- one at a time
    local list = {}
    for handle, one in City.shared do
        if one.kind == "c" and handle ~= StandIn.my_car then
            table.insert(list, one)
        end
    end
    if #list == 0 then
        return
    end
    table.sort(list, function(a, b)
        return a.id < b.id
    end)
    at_city = at_city % #list + 1
    local one = list[at_city]
    if not Game.exists(one.handle) then
        return
    end
    local known = city[one.id]
    if Game.dead(one.handle) then
        if known == nil or known.handle ~= one.handle or not known.wreck then
            city[one.id] = { handle = one.handle, body = 0, text = GOOD, looked = true, wreck = true }
            Damage.told += 1
            Coop.tell(nil, "zwreck " .. one.id)
        end
        return
    elseif not Looks.whole(one.handle) then
        return
    end
    if known == nil or known.handle ~= one.handle then
        known = { handle = one.handle, body = 1000, text = GOOD, looked = false }
        city[one.id] = known
    end
    local body = Game.call("VEHICLE::GET_VEHICLE_BODY_HEALTH", "h->f32", one.handle)
    if type(body) ~= "number" or known.looked and math.abs(body - known.body) < 1 then
        return -- nothing has hit it
    end
    known.body, known.looked = body, true
    local state = look(one.handle)
    if state ~= nil and write(state) ~= known.text then
        known.text = write(state)
        Damage.told += 1
        Coop.tell(nil, string.format("zdam %d %s", one.id, known.text))
    end
end

local function keep_copies()
    for id, one in table.clone(copies) do
        local copy = City.copies[id]
        if copy == nil or copy.vehicle ~= one.vehicle then
            copies[id] = nil
        elseif one.wreck then
            if not Game.dead(one.vehicle) then
                blows[one.vehicle] = math.huge
            end
        elseif one.text ~= nil and not Game.dead(one.vehicle) then
            wear(one.vehicle, one.text)
        end
    end
    if Game.now < next_ask then
        return
    end
    next_ask = Game.now + ASKS_EVERY
    for id, copy in City.copies do
        local one = copies[id]
        if copy.car and copy.vehicle ~= nil and (one == nil or one.text == nil and not one.wreck and one.tries < 2 and Game.now > one.at) then
            local vehicle = copy.vehicle :: string
            one = one or { vehicle = vehicle, tries = 0, at = 0.0, text = nil }
            one.tries += 1
            one.at = Game.now + AGAIN
            copies[id] = one
            Coop.tell(0, "zdam " .. id)
            return
        end
    end
end

Coop.on("event", function(slot: number, text: string)
    if not Damage.on then
        return
    end
    local model, state = string.match(text, "^dam (0[xX]%x+) ([%d ]+)$")
    if model ~= nil then
        if read(state :: string) ~= nil then
            theirs[slot] = { model = model, text = state :: string }
        end
        return
    end
    model = string.match(text, "^wreck (0[xX]%x+)$")
    if model ~= nil then
        theirs[slot] = { model = model, text = "", wreck = true }
        return
    end
    local gone = tonumber(string.match(text, "^zwreck (%d+)$"))
    if gone ~= nil then
        local copy = if Coop.state == "guest" and slot == 0 then City.copies[gone] else nil
        if copy ~= nil and copy.vehicle ~= nil then
            copies[gone] = { vehicle = copy.vehicle, tries = 2, at = 0.0, text = nil, wreck = true }
        end
        return
    end
    local id_text, words = string.match(text, "^zdam (%d+) ?([%d ]*)$")
    local id = tonumber(id_text)
    if id == nil then
        return
    elseif Coop.state == "hosting" and words == "" then
        local known = city[id]
        if known ~= nil then
            Coop.tell(slot, if known.wreck then "zwreck " .. id else string.format("zdam %d %s", id, known.text))
        end
    elseif Coop.state == "guest" and slot == 0 and read(words :: string) ~= nil then
        local copy = City.copies[id]
        if copy ~= nil and copy.vehicle ~= nil then
            local one = copies[id] or { vehicle = copy.vehicle, tries = 1, at = 0.0, text = nil }
            one.text = words
            copies[id] = one
        end
    end
end)
Coop.on("joined", function()
    mine, mine_said = "", "" -- it is told again
end)
Coop.on("left", function(slot: number)
    theirs[slot] = nil
end)
Coop.on("over", forget)
Coop.on("bodies", function(options: any)
    if type(options.damage) == "boolean" then
        Damage.on = options.damage
        City.wrecks = Damage.on
    end
    if type(options.wheels) == "boolean" then
        StandIn.wheels = options.wheels
    end
    if type(options.now) == "boolean" then
        StandIn.now = options.now
    end
    if type(options.fists) == "boolean" then
        StandIn.fists = options.fists
    end
    if type(options.throws) == "boolean" then
        StandIn.throws = options.throws
    end
end)

Events.on("tick", function()
    if not Damage.on or not Coop.is_on() or next(Coop.friends) == nil or not able() then
        return
    end
    if Game.now >= next_look then
        next_look = Game.now + LOOKS_EVERY
        look_at_mine()
        for slot, one in theirs do
            local body = StandIn.list[slot]
            local ride = if body ~= nil then body.ride else nil
            if ride ~= nil and ride.vehicle ~= nil and ride.ready and string.lower(ride.model) == string.lower(one.model) then
                if one.wreck then
                    ride.wrecked = true
                    if not Game.dead(ride.vehicle) then
                        blows[ride.vehicle] = math.huge
                    end
                elseif ride.wrecked then
                    ride.wrecked = nil -- they have a new one like it
                elseif not Game.dead(ride.vehicle) then
                    wear(ride.vehicle, one.text)
                end
            end
        end
    end
    blow_up()
    if City.on and Game.now >= next_city then
        next_city = Game.now + (if Host.peeks == false then CITY_SLOWLY else CITY_EVERY)
        if Coop.state == "hosting" then
            look_at_city()
        elseif Coop.state == "guest" then
            keep_copies()
        end
    end
    if Game.now >= next_tidy then
        next_tidy = Game.now + 10
        for vehicle in table.clone(done) do
            if not Game.exists(vehicle) then
                done[vehicle] = nil
            end
        end
        table.clear(blown)
    end
end)

-- A friend's explosion does no harm here. What it would have wrecked in the host's city is wrecked by us, and so everybody has it.
local HARMLESS = { [3] = true, [11] = true, [12] = true, [13] = true, [14] = true, [19] = true, [20] = true, [21] = true, [22] = true, [24] = true, [39] = true } -- kinds: fire, gas, smoke and water. A grenade is 0, a rocket 38
Events.on("friend_blast", function(x: number, y: number, z: number, kind: number)
    if not Damage.on or not City.on or Coop.state ~= "hosting" or HARMLESS[kind] then
        return
    end
    for handle, one in City.shared do
        if one.kind == "c" and Game.exists(handle) and not Game.dead(handle) then
            local cx, cy, cz = Game.position(handle)
            if cx ~= nil and Game.distance(x, y, z, cx, cy, cz) < BLAST then
                blows[handle] = Game.now + BLAST_WAITS
            end
        end
    end
end)

-- Where the dead lie -----------------------------------------------------------------------------------

local rests: { { z: any, id: number, at: number } } = {}
Events.on("died", function(z)
    local id = if Coop.is_on() and Coop.state == "hosting" and City.on and City.wounds and not z.remote then City.number_of(z) else nil
    if id ~= nil and #rests < 40 then
        table.insert(rests, { z = z, id = id, at = Game.now + RESTS_AFTER })
    end
end)
Events.on("tick", function()
    local one = rests[1]
    if one == nil or Game.now < one.at then
        return
    end
    table.remove(rests, 1)
    if Coop.state ~= "hosting" or not Game.exists(one.z.ped) then
        return
    end
    local x, y, z = Game.position(one.z.ped)
    if x ~= nil then
        Coop.tell(nil, string.format("zlie %d %d %d %d", one.id, math.floor(x * 100 + 0.5), math.floor(y * 100 + 0.5), math.floor(z * 100 + 0.5)))
    end
end)
Coop.on("event", function(slot: number, text: string)
    local id, cx, cy, cz = string.match(text, "^zlie (%d+) (%-?%d+) (%-?%d+) (%-?%d+)$")
    if id == nil or slot ~= 0 or Coop.state ~= "guest" or not City.wounds then
        return
    end
    local it = City.zombie_of(tonumber(id) :: number)
    if it == nil or it.ped == nil or not Game.exists(it.ped) or not Game.dead(it.ped) then
        return
    end
    local x, y, z = Game.position(it.ped)
    local tx, ty, tz = tonumber(cx) :: number / 100, tonumber(cy) :: number / 100, tonumber(cz) :: number / 100
    if x == nil then
        return
    end
    local off = Game.distance(x, y, z, tx, ty, tz)
    if off > RESTS_OFF and off < RESTS_MOST then
        step_once("a dead one lies elsewhere")
        Damage.laid += 1
        Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", it.ped, tx, ty, tz + 0.1, false, false, false, 0.0)
    end
end)

return Damage
end

parts["runners"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Grand Theft Oxygen: what zombies evolve into with the Gruesome look. A man becomes one that says woman = false, and
-- a woman one that says woman = true. The rest is as in kinds.luau, only that these have one character each.

return {
    { name = "Runner Man", woman = false, mouths = { base = 0.61 }, health = 0.7 },
    { name = "Runner Woman", woman = true, mouths = { base = 0.52 }, health = 0.7 },
}
end

parts["core/shared_city"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- One city for everybody in a co-op game. The host's people, vehicles and zombies are the real ones. Its game says which are
-- the closest and where they are. The others switch their own off while they are near the host, and show copies that go where
-- the real ones go, as core/stand_in does it with friends.
--
-- People and vehicles are only pictures: they can't be hurt. A zombie is more than that. It can be hit and killed wherever it is
-- shown, and that is told to the host, who takes it from the real one. When the real one goes for a friend, the friend's own
-- game takes over its mind until it is done with them, so that it runs, grabs and bites there as any zombie does. For that a
-- game of its own runs on the friend's PC, "With friends", in which nothing happens by itself.
--
-- A mode of your own needs your own people, so while one runs on a friend's PC they have their city back.
-- Clothes, what people are doing and the special powers of zombies aren't shared, and neither are the host's rounds and points.
--
-- What is sent, always the newest of it, so a lost one doesn't matter:
--   channels 2 to 5, who there is, when it changes:  "<id>p<model>;" a person, "<id>c<model>,<paint.paint.livery>,<driver's model>;"
--                    a vehicle, "<id>z<model>,<marks>,<health>,<size>,<kind>,<color>;" a zombie
--   channels 6 to 11, where they are, 10 times a second, and those that don't move now and then. Those close to a player have
--                    6 and 7 to themselves, 20 times a second:
--                    "<id> <x> <y> <z> <heading> <vx> <vy>" in centimetres and thousandths of a radian, and then for a person
--                    " <down>;", for a vehicle " <pitch> <roll>;", for a zombie " <down> <health> <who it goes for>;"
--   channel 14, how far from the host it goes. Channel 15, from a friend: "1" while their game shows our zombies.
--   "-" is an empty one.
-- And events. To the host: "zhit <id> <percent>", "zdead <id>", "took <id>", "zask <id>" for wounds it had before. From the host:
-- "zdied <id>", "zover". Both ways: "zgore <id> <word>", a wound, from the game in which it happened to all the others. The add-ons
-- for blood, limbs, bellies and holes write those words ("gore") and show them ("gore_from").

local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Looks = require("@/core/joined")("core/car_looks")
local Moves = require("@/core/joined_screens")("core/moves")
local Blood = require("@/core/joined_screens")("core/blood")
local Colors = require("@/core/joined_base")("core/colors")
local Kinds = require("@/core/joined_base")("core/kinds")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Score = require("@/core/joined_2")("core/score")
local StandIn = require("@/core/joined_quests")("core/stand_in")
local Vehicles = require("@/core/joined_rare")("core/vehicles")
local Zombies = require("@/core/zombies")

local CLOSE_PARTS, CLOSE_MOST, CLOSE_EVERY = 2, 36, 0.05 -- channels of the six, how many fit into them, and seconds
local CLOSE_BODY, CLOSE_CAR = 45.0, 150.0 -- metres
local WHO, WHO_LAST, WHERE, WHERE_LAST, REACH, SHOWS = 2, 5, 6, 11, 14, 15 -- channels
local FULL = 880 -- letters in one
-- Driving fast, what is ahead counts as closer, and what is behind as further off: at 60 m/s 100 m become 350 m ahead and 40 m behind.
local FAST_FROM, FAST_BY, FAST_MOST = 10.0, 20.0, 2.5 -- metres a second; so much more for once more as far ahead; at most
local AHEAD_MOST = 400.0 -- metres
local FAST_CARS, FAST_PEOPLE = 10, 5 -- so many more vehicles, and no more people than this
local FAST_MAKES, FAST_CHOOSES = 0.06, 0.25 -- seconds
local GLIDES_FROM, GLIDES_TO = 110.0, 90.0 -- metres from you: further off it is moved by hand
local CHOOSES_EVERY, SAYS_EVERY, MAKES_EVERY, CLEARS_EVERY = 0.5, 0.1, 0.2, 0.25 -- seconds
local STAYS = 25.0 -- metres by which one that is shared already counts as closer, so that they don't change all the time
local LOOKOUTS = 4 -- the game only lists who is within about 50 m of somebody, so we also ask from people further out
local MORE = 40.0 -- metres past the reach at which a friend has a city of their own again
local STALE = 3.0 -- seconds without a word, and the copies go
local AHEAD = 0.35 -- seconds to go on after the last word
local ON_THE_WAY = 0.04 -- seconds that a word takes to be said and to get here
local PED_JUMPS, CAR_JUMPS = 4.0, 9.0 -- metres off: put in its place. A body in sight first gets this long to run there, if it isn't too far
local CATCHES_UP, PED_FAR = 4.0, 15.0
local WALKS, RUNS = 2.2, 4.6
local TASK_EVERY = 0.6
local COMES_IN, TRIES = 12.0, 2
local PARKED, FALLEN = 40.0, 30.0 -- metres by which those count as further off
local STILL_EVERY = 1.5 -- seconds between two words about one that doesn't move
local LEFT_OUT = 1.0 -- seconds that nobody speaks of one, and its copy goes
local OURS_FROM, OURS_TO = 8.0, 14.0 -- metres from you: its mind is ours from the first, and until the second
local MEANS_YOU = 1.5 -- seconds after which it no longer does
local TOO_FAR = 25.0 -- metres from the real one: enough of that
local AGREES = 4.0 -- seconds the host has to say that one you killed is dead
local HIT_EVERY = 0.15
local QUIET = 20.0 -- seconds without zombies after you have ended "With friends" yourself
local NONE_FOR = 8.0 -- seconds without one, and it ends
local STRANGER = "a_m_x_aa_vagrant_mixed_mixed_low_00" -- for a character that you haven't got
local WITH_LOOKS = { require("@/bob"), { name = "Dr. Gale Force", stand_ins = { "s_m_x_aa_constructionworker_00" } }, require("@/karen") } :: { any }
local FALL_EVERY, FALL_MS = 2.0, 2500
local TELLS_EVERY = 30.0
local MIRROR = 12.0 -- metres aside, for looking at the copies alone

type Shared = { id: number, handle: string, kind: string, what: string, seen: number, z: any, said: string, said_at: number, close: boolean? }
type Copy = {
    id: number, what: string, kind: string, car: boolean, model: string, driver: string?, paint: { number },
    x: number, y: number, up: number, h: number, vx: number, vy: number, pitch: number, roll: number, down: boolean, heard: number?,
    ped: string?, vehicle: string?, order: any, coming: boolean, asked: number, tries: number, ready: boolean,
    next_task: number, pace: number, next_seat: number, next_fall: number, seen: number,
    look: any, z: any, health: number, was: number?, lost: number, hurt: number, hurt_at: number, next_hit: number, target: number, meant: number,
    waits: number, told: boolean, paints: number, next_paint: number, behind: number?, glides: boolean?, stuck: number?, has: boolean?, wheel: any,
}

local City = {}

City.on = true -- the player's settings
City.people = 15
City.cars = 20
City.zombies = 24
City.reach = 100.0
City.mirror = false
City.ahead = true -- further ahead when somebody drives fast
City.keeps = nil :: string? -- the copy of an RV that you are inside of
City.host_plays = false -- a game of the host's is on, also when none of its zombies are near you
City.wounds = true -- a friend sees them as the host has them set

-- How it goes, for the log and the checks.
City.shares, City.shows, City.hits, City.loans = 0, 0, 0, 0
City.copies = {} :: { [number]: Copy }

local spawner = Host.new_spawner()
local game = 0
local shared: { [string]: Shared } = {} -- by handle
local ids: { [number]: number } = {} -- when a number is free again
local next_choice, next_word, next_make, next_clear, next_tell = 0.0, 0.0, 0.0, 0.0, 0.0
local sent_any = false
local heard_at = -math.huge
-- The host's game stands still (core/paused): what it shares stays where it is until it goes on.
City.waits = false
function City.wait(on: boolean)
    if City.waits ~= on then
        City.waits, heard_at = on, math.max(heard_at, Game.now)
    end
end
local who: { [number]: string } = {}
local ours: { [string]: boolean } = {} -- the bodies and vehicles of copies
local dropped: { { vehicle: string, at: number, tries: number, model: string? } } = {} -- vehicles to take away once nobody sits in them
-- Old versions of VISE make no more vehicles after a hundred or so. So a copy that goes is hidden for a while, for the next one of its kind.
local SPARES, SPARE_FOR = 12, 90.0
local spares: { { vehicle: string, model: string, at: number } } = {}
local orphans: { { car: any, model: string, at: number } } = {} -- asked for, but by now nobody wants them
local reused, refused_cars, next_car = 0, 0, 0.0
local given: { [number]: { vehicle: string, model: string?, at: number, keeps: boolean } } = {} -- by slot: what a friend has just got into
local yours: { [number]: boolean } = {} -- copies you have taken for yourself
local clearing = false
local real = false -- it is a game with real friends
local off_by, many, jumps, cleared = 0.0, 0, 0, 0
local took, took_most = 0.0, 0.0
local was_id: { [any]: { id: number, at: number } } = {} -- zombies that have died: their number, and when
local was_z: { [number]: { z: any, at: number } } = {} -- the same the other way round
local lasting: { [any]: { string } } = {} -- wounds that stay, for friends who come later
local gore_told, gore_heard, gore_lost = 0, 0, 0
local host_gore = "" -- how the host has blood, limbs, bellies and holes set
local fallen: { [string]: boolean } = {} -- were zombies: their bodies lie in each game by themselves
local host_reach: number? = nil
local quiet_until, began_at, last_zombie, next_drop = -math.huge, 0.0, 0.0, 0.0
local beats = 0
local last_car: string? = nil -- the one you were in

-- The friend's game, for as long as there are zombies of the host's.
local Mode = { silent = true, finder = true, rules = { limit_on = false, stale_air = false, police_come = false, evolve_seconds = 0 } }
local NAME = "With friends"
local plays = false -- we have started it
local function running(): boolean
    return Outbreak.phase ~= "off" and Outbreak.mode == Mode :: any
end
City.runs = running
local function their_zombies(): number
    local n = 0
    for _, z in Zombies.list do
        n += if z.remote then 1 else 0
    end
    return n
end
function Mode.start() end
function Mode.status(): string
    return string.format("In a friend's game, %d zombies here", their_zombies())
end
function Mode.card(): any
    return { title = "CO-OP", stats = { { "Zombies here", their_zombies() }, { "Your kills", Score.kills } } }
end
Outbreak.add(NAME, Mode)
City.mode, City.shared = Mode, shared

local function whole(value: number): number
    return math.floor(value + 0.5)
end
local function turn(from: number, to: number): number
    return math.atan2(math.sin(to - from), math.cos(to - from))
end
local function is_model(text: any): boolean
    return type(text) == "string" and string.find(text, "^0[xX]%x+$") ~= nil
end
local function model_of(entity: string): string?
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", entity)
    return if is_model(model) then model else nil
end
local function driver_of(vehicle: string): string?
    if Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", vehicle, -1) ~= false then
        return nil
    end
    local ped = Game.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", vehicle, -1)
    return if Game.exists(ped) then ped else nil
end
local function vehicle_of(ped: string): string?
    return if Game.in_vehicle(ped) then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false) else nil
end

-- Everybody who belongs to a friend or to us, and so to nobody's city.
local function not_city(player: string): { [string]: boolean }
    local out = table.clone(ours)
    out[player] = true
    local mine = vehicle_of(player)
    if mine ~= nil then
        out[mine] = true
    end
    if StandIn.my_car ~= nil then
        out[StandIn.my_car] = true -- friends have it already
    end
    for _, body in StandIn.list do
        if body.ped ~= nil then
            out[body.ped] = true
        end
        if body.ride ~= nil and body.ride.vehicle ~= nil then
            out[body.ride.vehicle] = true
        end
    end
    for _, list in { dropped :: { any }, spares :: { any }, given :: any } do
        for _, d in list do
            out[d.vehicle] = true
        end
    end
    return out
end

-- The host decides how far it goes.
local function reach(): number
    return if Coop.state == "guest" and host_reach ~= nil then host_reach else City.reach
end

-- How fast you go, and which way: 0 to 1 for how much of the look ahead that brings.
local function pace_of(player: string): (number, number, number)
    local vx, vy = Game.call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", vehicle_of(player) or player, -1)
    if not City.ahead or type(vx) ~= "number" or type(vy) ~= "number" then
        return 0, 0, 0
    end
    local speed = math.sqrt(vx * vx + vy * vy)
    if speed <= FAST_FROM then
        return 0, 0, 0
    end
    return math.min((speed - FAST_FROM) / FAST_BY, FAST_MOST), vx / speed, vy / speed
end
-- How far off something counts as, that is so many metres away.
local function counts_as(far: number, dx: number, dy: number, more: number, ux: number, uy: number): number
    if more <= 0 or far > AHEAD_MOST then
        return if more <= 0 then far else math.huge
    end
    local along = dx * ux + dy * uy
    local other = far * far - along * along
    along = if along > 0 then along / (1 + more) else along * (1 + more / 2)
    return math.sqrt(math.max(0, other) + along * along)
end

-- People and vehicles within the reach, with how far each is.
local function look_around(player: string): ({ [string]: number }, { [string]: number })
    local px, py, pz = Game.position(player)
    local more, ux, uy = pace_of(player)
    local every = Vehicles.all()
    local people: { [string]: number }, cars: { [string]: number } = {}, {}
    if px == nil then
        return people, cars
    end
    local asked = { [player] = true }
    local function ask(ped: string)
        asked[ped] = true
        local found: { [string]: boolean } = {}
        Game.add_people_near(ped, found)
        for one in found do
            if people[one] == nil and one ~= player and not fallen[one] and Game.exists(one) then
                local x, y, z = Game.position(one)
                local far = if x ~= nil then Game.distance(px, py, pz, x, y, z) else math.huge
                if far <= reach() and Game.call("PED::IS_PED_HUMAN", "h->b", one) ~= false then -- a bird is no walker
                    people[one] = far
                end
            end
        end
        for _, one in if every ~= nil then {} else Vehicles.around(ped) do
            if cars[one] == nil then
                local x, y, z = Game.position(one)
                local far = if x ~= nil then Game.distance(px, py, pz, x, y, z) else math.huge
                far = if x ~= nil then counts_as(far, x - px, y - py, more, ux, uy) else far
                if far <= reach() then
                    cars[one] = far
                end
            end
        end
    end
    for _, one in every or {} do
        local x, y, z = Game.position(one)
        if x ~= nil then
            local far = counts_as(Game.distance(px, py, pz, x, y, z), x - px, y - py, more, ux, uy)
            if far <= reach() then
                cars[one] = far
            end
        end
    end
    ask(player)
    for _, body in StandIn.list do
        if body.ped ~= nil and Game.exists(body.ped) then
            ask(body.ped)
        end
    end
    for _ = 1, if more > 0 then 0 else LOOKOUTS do
        local best, most = nil, 35.0
        for one, far in people do
            if not asked[one] and far > most then
                best, most = one, far
            end
        end
        if best == nil then
            break
        end
        ask(best)
    end
    return people, cars
end

-- The host ------------------------------------------------------------------------------------------


local function free_id(): number?
    for id = 1, 240 do -- driving fast there are many new ones
        if (ids[id] or 0) <= Game.now then
            return id
        end
    end
    return nil
end

local function clean(name: string): string
    return (string.gsub(name, "[^%w %-%.]", ""))
end

local GRUESOME, EVOLVED, OWN, BOSS, RUNS, HIDDEN = 1, 2, 4, 8, 16, 32

-- What somebody has to know to show it. Nil: not to be shared.
local function what_is(handle: string, kind: string, z: any, was: string?): string?
    if was ~= nil and (kind == "p" or kind == "c" and Game.dead(handle)) then
        return was
    end
    local model = model_of(handle)
    if model == nil then
        return nil
    elseif kind == "z" then
        local marks = 0
        for mark, on in { [GRUESOME] = z.gruesome, [EVOLVED] = z.evolved, [OWN] = z.own_body, [BOSS] = z.boss, [RUNS] = z.runs, [HIDDEN] = z.hidden } do
            marks += if on then mark else 0
        end
        local health = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", handle)
        return string.format("z%s,%d,%d,%d,%s,%s", model, marks, if type(health) == "number" then health else 200, whole(z.size * 10),
            if z.kind ~= nil then clean(z.kind.name) else "-", if z.color ~= nil then clean(z.color.name) else "-")
    elseif kind == "p" then
        return "p" .. model
    end
    local driver = driver_of(handle)
    local paint = if was ~= nil then string.match(was, ",([%x%.]+),") else nil
    if paint == nil or paint == "0.0.0" then -- it may not have had it yet
        paint = Looks.write(Looks.few(handle), ".")
    end
    return string.format("c%s,%s,%s", model, paint, (driver ~= nil and model_of(driver)) or StandIn.pulled_by ~= nil and StandIn.pulled_by(handle) or "-")
end

local function share_one(handle: string, kind: string, z: any)
    local one = shared[handle]
    local what = what_is(handle, kind, z, if one ~= nil and one.kind == kind then one.what else nil)
    if one ~= nil then
        if what ~= nil and one.what ~= what then
            one.what, one.said_at = what, -math.huge
        end
        one.seen, one.kind, one.z = Game.now, kind, z -- the same number when somebody turns: it is still them
        return
    end
    local id = free_id()
    if what == nil or id == nil then
        return
    end
    ids[id] = math.huge
    shared[handle] = { id = id, handle = handle, kind = kind, what = what, seen = Game.now, z = z, said = "", said_at = -math.huge }
end

local function stop_one(handle: string)
    ids[shared[handle].id] = Game.now + 20 -- so that nobody takes the next one for it
    shared[handle] = nil
end

local function choose(player: string)
    local people, cars = look_around(player)
    local leave_out = not_city(player)
    local px, py, pz = Game.position(player)
    local zombies: { [string]: number }, minds: { [string]: any }, lying: { [string]: boolean } = {}, {}, {}
    for _, z in Zombies.list do
        if z.remote then
            leave_out[z.ped] = true
        elseif px ~= nil and Game.exists(z.ped) then
            local x, y, height = Game.position(z.ped)
            local far = if x ~= nil then Game.distance(px, py, pz, x, y, height) else math.huge
            if Zombies.is_lying(z) then
                lying[z.ped] = true
                people[z.ped] = if far <= City.reach then far else nil -- nobody can tell yet
            elseif far <= City.reach then
                zombies[z.ped], minds[z.ped], people[z.ped] = far, z, nil
            end
        end
    end
    -- The game's own list of who is near leaves out some, now one and then another. They would go from a friend's city and come
    -- back as somebody new, above all the dead.
    for handle, one in shared do
        if one.kind == "p" and px ~= nil and people[handle] == nil and zombies[handle] == nil and Game.exists(handle) then
            local x, y, height = Game.position(handle)
            local far = if x ~= nil then Game.distance(px, py, pz, x, y, height) else math.huge
            people[handle] = if far <= City.reach then far else nil
        end
    end
    local chosen: { [string]: string } = {}
    local function pick(from: { [string]: number }, most: number, kind: string, further: (string) -> number?)
        local list = {}
        for handle, far in from do
            local more = if leave_out[handle] then nil else further(handle)
            if more ~= nil then
                table.insert(list, { handle, far + more - if shared[handle] ~= nil then STAYS else 0 })
            end
        end
        table.sort(list, function(a, b)
            return a[2] < b[2]
        end)
        for i = 1, math.min(#list, most) do
            chosen[list[i][1]] = kind
        end
    end
    pick(zombies, City.zombies, "z", function()
        return 0
    end)
    local fast = pace_of(player) > 0
    pick(people, if fast then math.min(City.people, FAST_PEOPLE) else City.people, "p", function(ped)
        return if chosen[ped] ~= nil or fallen[ped] or Game.in_vehicle(ped) or Zombies.is_zombie(ped) and not lying[ped] then nil elseif Game.dead(ped) then FALLEN else 0
    end)
    pick(cars, City.cars + if fast and City.cars > 0 then FAST_CARS else 0, "c", function(vehicle)
        return if Game.dead(vehicle) then (if City.wrecks and shared[vehicle] ~= nil then PARKED else nil) elseif driver_of(vehicle) ~= nil or StandIn.pulled_by ~= nil and StandIn.pulled_by(vehicle) ~= nil then 0 else PARKED
    end)
    for handle in table.clone(shared) do
        if chosen[handle] == nil then
            stop_one(handle)
        end
    end
    for handle, kind in chosen do
        share_one(handle, kind, minds[handle])
    end
end

City.shared = shared
function City.handle_of(id: number): string?
    for handle, one in shared do
        if one.id == id and one.kind == "c" then
            return handle
        end
    end
    return nil
end

local ordered: { Shared } = {} -- the same table each time, or every frame would throw one away
local function by_id(a: Shared, b: Shared): boolean
    return a.id < b.id
end
local function in_order(): { Shared }
    table.clear(ordered)
    for _, one in shared do
        table.insert(ordered, one)
    end
    table.sort(ordered, by_id)
    return ordered
end

local hear -- see below

local function say(channel: number, text: string)
    if City.mirror then
        hear(channel, text)
    end
    Coop.share(channel, text)
end

local function say_who()
    local at, text = WHO, ""
    for _, one in in_order() do
        local word = one.id .. one.what .. ";"
        if #text + #word > FULL then
            say(at, text)
            at, text = at + 1, ""
            if at > WHO_LAST then
                break
            end
        end
        text ..= word
    end
    for channel = at, WHO_LAST do
        say(channel, if channel == at and text ~= "" then text else "-")
    end
end

-- Whose turn it is to run from it: a slot and one more, 0 for nobody of us.
-- HAS more when it has hold of them.
local HAS = 100
local function goes_for(z: any): number
    local whom = Grab.whom(z.ped)
    local more = if whom ~= nil then HAS else 0
    whom = whom or z.target
    if whom == nil then
        return 0
    elseif whom == Game.call("PLAYER::PLAYER_PED_ID", "->h") then
        return Coop.slot + 1 + more
    end
    for slot, body in StandIn.list do
        if body.ped == whom then
            return slot + 1 + more
        end
    end
    return 0
end

local function where(one: Shared): string?
    local x, y, z = Game.position(one.handle)
    if x == nil then
        return nil
    end
    local vx, vy = Game.call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", one.handle, -1)
    local h = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", one.handle) or 0
    local start = string.format("%d %d %d %d %d %d %d", one.id, whole(x * 100), whole(y * 100), whole(z * 100), whole(h * 1000), whole((vx or 0) * 100), whole((vy or 0) * 100))
    if one.kind ~= "c" then
        local lies = Game.dead(one.handle) or Game.call("PED::IS_PED_RAGDOLL", "h->b", one.handle) == true
        if one.kind == "p" then
            return start .. (if lies then " 1;" else " 0;")
        end
        return string.format("%s %d %d %d;", start, if lies then 1 else 0, math.ceil(Zombies.health_left(one.z) * 100), goes_for(one.z))
    end
    local pitch, roll, yaw = Game.call("ENTITY::GET_ENTITY_ROTATION", "h,i32->v3", one.handle, 2)
    if type(pitch) ~= "number" or math.abs(turn(h, yaw or 9)) > 0.2 then
        pitch, roll = 0, 0
    end
    return string.format("%s %d %d;", start, whole(pitch * 1000), whole((roll or 0) * 1000))
end

-- Those that somebody has close by, or that come at them fast, are told twice as often as the rest.
City.often = true -- the host's setting
local close: { any } = {}
local function closer(a: any, b: any): boolean
    return a.far < b.far
end
local function choose_close(player: string)
    table.clear(close)
    local spots = {}
    local px, py = Game.position(player)
    if px ~= nil then
        table.insert(spots, { px, py })
    end
    for _, body in StandIn.list do
        local last = body.places[#body.places]
        if last ~= nil then
            table.insert(spots, { last.x, last.y })
        end
    end
    for _, one in shared do
        one.close = false
        local x, y = nil, 0.0
        if City.often and Game.exists(one.handle) then
            x, y = Game.position(one.handle)
        end
        if x ~= nil then
            local far = math.huge
            for _, at in spots do
                far = math.min(far, Game.distance(x, y, 0, at[1], at[2], 0))
            end
            if one.kind == "c" then
                local vx, vy = Game.call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", one.handle, -1)
                local speed = math.sqrt((vx or 0) ^ 2 + (vy or 0) ^ 2)
                far = if speed > 1 and far < CLOSE_CAR then far / (1 + speed / 15) else math.huge
            elseif far > CLOSE_BODY then
                far = math.huge
            elseif one.kind == "p" then
                far += CLOSE_BODY -- zombies first
            end
            if far < math.huge then
                (one :: any).far = far
                table.insert(close, one)
            end
        end
    end
    table.sort(close, closer)
    for i = 1, math.min(#close, CLOSE_MOST) do
        close[i].close = true
    end
end

-- A part of them in each frame, so that none of the frames has all the work.
local some: { Shared } = {}
local turn_close, turn_far = 0, 0
local function say_where(wants_close: boolean)
    table.clear(some)
    for _, one in in_order() do
        if (one.close == true) == wants_close then
            table.insert(some, one)
        end
    end
    local first, parts, at = WHERE, CLOSE_PARTS, turn_close
    if wants_close then
        turn_close = (turn_close + 1) % parts
    else
        first, parts, at = WHERE + CLOSE_PARTS, WHERE_LAST - WHERE + 1 - CLOSE_PARTS, turn_far
        turn_far = (turn_far + 1) % parts
    end
    local size = math.ceil(#some / parts)
    local text = ""
    for i = at * size + 1, math.min(#some, (at + 1) * size) do
        local one = some[i]
        local word = if Game.exists(one.handle) then where(one) else nil
        if word ~= nil and #text + #word <= FULL and (word ~= one.said or Game.now - one.said_at > STILL_EVERY) then
            text ..= word
            one.said, one.said_at = word, Game.now
        end
    end
    if text ~= "" then
        say(first + at, text)
    end
end

-- How often is by the clock and not by the frames, or a slow PC would tell less.
local next_close = 0.0
local function say_on_time()
    for _ = 1, 2 do
        if Game.now < next_word then
            break
        end
        next_word = math.max(next_word + SAYS_EVERY / (WHERE_LAST - WHERE + 1 - CLOSE_PARTS), Game.now - 0.02)
        say_where(false)
    end
    for _ = 1, CLOSE_PARTS do
        if #close == 0 or Game.now < next_close then
            break
        end
        next_close = math.max(next_close + CLOSE_EVERY / CLOSE_PARTS, Game.now - 0.02)
        say_where(true)
    end
end

local function stop_sharing()
    if sent_any then
        sent_any = false
        for handle in table.clone(shared) do
            stop_one(handle)
        end
        for channel = WHO, WHERE_LAST do
            say(channel, "-")
        end
        table.clear(StandIn.shared)
    end
end

-- The friend ----------------------------------------------------------------------------------------

-- What happened to the host's one. Alone, with the copies beside the real ones, the host is you.
local host_hears
local function tell_host(text: string)
    if City.mirror then
        host_hears(1, text)
    else
        Coop.tell(0, text)
    end
end

-- When the host's zombie has hold of the host or of another friend, the two copies wrestle here too. Only for the eye.
City.holds = true -- the player's setting
City.wrestles = 0 -- for the log and the checks
local WRESTLES_AT, TRIES_AGAIN, LETS_GO = 3.0, 1.5, 3.0 -- metres, seconds, seconds
local wrestles: { [number]: { ped: string, whom: string, pair: any, ends: number? } } = {} -- by the number of the zombie
local rests: { [number]: number } = {}
local function part(id: number)
    local w = wrestles[id]
    if w ~= nil then
        wrestles[id], rests[id] = nil, Game.now + TRIES_AGAIN
        Grab.shown[w.whom] = nil
        Moves.stop(w.pair)
    end
end
local function stands(ped: string): boolean
    return Game.exists(ped) and not Game.dead(ped) and not Game.in_vehicle(ped)
end
-- True while they do, and then nothing else may move them.
local function wrestle(copy: Copy, ped: string): boolean
    local w = wrestles[copy.id]
    local body = if City.holds and copy.has and copy.target ~= Coop.slot + 1 then StandIn.list[copy.target - 1] else nil
    local whom = if body ~= nil and body.flags % 2 == 0 then body.ped else nil -- an odd one is down
    if w ~= nil then
        if w.ped ~= ped or not stands(ped) or not stands(w.whom) or (whom ~= nil and whom ~= w.whom) or body ~= nil and whom == nil then
            part(copy.id)
            return false
        elseif whom == nil and w.ends == nil then
            w.ends = Game.now + LETS_GO
            if w.pair.doing == "placing" or not Moves.break_free(w.pair) then
                part(copy.id)
                return false
            end
        end
        local what = Moves.run(w.pair, math.huge)
        if what == "failed" or what == "free" or w.ends ~= nil and Game.now >= w.ends then
            part(copy.id)
            return false
        end
        return true
    elseif whom == nil or Game.now < (rests[copy.id] or 0) or Grab.shown[whom] or Grab.is_held(whom) or not stands(ped) or not stands(whom) then
        return false
    end
    local x, y, z = Game.position(ped)
    local ox, oy, oz = Game.position(whom)
    if x == nil or ox == nil or Game.distance(x, y, z, ox, oy, oz) > WRESTLES_AT or not Moves.ready() then
        return false
    end
    local pair = Moves.begin(ped, whom, math.atan2(-(x - ox), y - oy))
    if pair == nil then
        rests[copy.id] = Game.now + TRIES_AGAIN
        Host.log(string.format("city: zombie %d can't wrestle slot %d here, the friend lies, stands too high or the moves aren't there", copy.id, copy.target - 1))
        return false
    end
    wrestles[copy.id] = { ped = ped, whom = whom, pair = pair, ends = nil }
    Grab.shown[whom] = true
    City.wrestles += 1
    Host.log(string.format("city: zombie %d wrestles slot %d here too, number %d", copy.id, copy.target - 1, City.wrestles))
    return true
end

local function let_go(copy: Copy)
    part(copy.id)
    if copy.z ~= nil then
        local z = copy.z
        copy.z = nil
        if table.find(Zombies.list, z) ~= nil then
            if copy.ped ~= nil then
                ours[copy.ped] = nil
            end
            copy.ped = nil
            Zombies.remove(z)
        elseif copy.ped ~= nil then -- it is dead, and its body stays
            ours[copy.ped], copy.ped = nil, nil
        end
    end
    if copy.ped ~= nil then
        ours[copy.ped] = nil
        Game.delete_ped(copy.ped)
        copy.ped = nil
    end
    if copy.vehicle ~= nil then
        ours[copy.vehicle] = nil
        if not yours[copy.id] then
            table.insert(dropped, { vehicle = copy.vehicle, at = Game.now + 0.5, tries = 0, model = copy.model })
        end
        copy.vehicle = nil
    elseif copy.order ~= nil and copy.order.car ~= nil then
        table.insert(orphans, { car = copy.order.car, model = copy.model, at = Game.now })
    end
end

-- A vehicle of your own that stands within so many metres of a place, and one of the right model that nobody sits in, if any.
local STANDS_AT = 3.0 -- metres
local is_empty: (string) -> boolean
local function own_at(model: string, x: number, y: number, z: number, within: number, last_too: boolean?): (string?, boolean)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local leave_out = if Game.exists(player) then not_city(player) else nil
    local mine = if last_too then last_car else nil -- the one you came with: friends have it already, but nobody drives it here
    for _, body in StandIn.list do
        if body.ride ~= nil and body.ride.vehicle == mine then
            mine = nil
        end
    end
    local there = false
    for _, vehicle in if leave_out ~= nil then Vehicles.around(player) else {} do
        if not Game.exists(vehicle) then
            continue
        end
        local cx, cy, cz = Game.position(vehicle)
        if cx ~= nil and Game.distance(x, y, z, cx, cy, cz) < within then
            there = true
            if (vehicle == mine or not (leave_out :: any)[vehicle] and vehicle ~= last_car and Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", vehicle) == false) and not Game.dead(vehicle) and model_of(vehicle) == model and is_empty(vehicle) then
                return vehicle, true
            end
        end
    end
    return nil, there
end

-- A friend has got into this one: its copy goes on as theirs, so that there is no gap, and no second one in its place.
local HANDS_OVER = 4.0 -- metres
StandIn.hand_over = function(model: string, x: number, y: number, z: number, slot: number): (string?, boolean?)
    local g = given[slot]
    if g ~= nil and g.model == model and Game.exists(g.vehicle) then
        given[slot] = nil
        return g.vehicle, g.keeps -- the very one, so that there is no second one
    end
    for id, copy in City.copies do
        local vehicle = copy.vehicle
        if vehicle ~= nil and copy.model == model and not yours[id] and Game.exists(vehicle) then
            local cx, cy, cz = Game.position(vehicle)
            if cx ~= nil and Game.distance(x, y, z, cx, cy, cz) < HANDS_OVER then
                yours[id] = true
                ours[vehicle], copy.vehicle = nil, nil
                if copy.ped ~= nil then
                    ours[copy.ped] = nil
                    Game.delete_ped(copy.ped)
                    copy.ped = nil
                end
                return vehicle
            end
        end
    end
    local own = own_at(model, x, y, z, HANDS_OVER, true) -- the same one, parked in your own city, or the one you came with
    return own, if own ~= nil and own == last_car then true else nil
end

local function remove(id: number)
    let_go(City.copies[id])
    City.copies[id] = nil
end

local function kind_of(name: string): any
    for _, list in { Kinds.list, Kinds.runners } do
        for _, kind in list do
            if clean(kind.name) == name then
                return kind
            end
        end
    end
    for _, guest in Kinds.guests do
        if clean(guest.kind.name) == name then
            return guest.kind
        end
    end
    return nil
end

local function look_of(words: { string }): any
    local marks, health, size = tonumber(words[2]), tonumber(words[3]), tonumber(words[4])
    if marks == nil or health == nil or size == nil then
        return nil
    end
    local function has(mark: number): boolean
        return math.floor(marks / mark) % 2 == 1
    end
    local color = nil
    for _, one in Colors.list do
        color = if clean(one.name) == words[6] then one else color
    end
    return {
        health = math.clamp(health, 15, 100000), size = math.clamp(size / 10, 1, 10), kind = kind_of(words[5] or "-"), color = color,
        gruesome = has(GRUESOME), evolved = has(EVOLVED), own_body = has(OWN), boss = has(BOSS), runs = has(RUNS), hidden = has(HIDDEN),
    }
end

-- The same one, who has changed in a way that needs no other body. False: it does.
local function becomes(copy: Copy, what: string, words: { string }): boolean
    local kind = string.sub(what, 1, 1)
    if words[1] ~= copy.model then
        return false
    elseif kind == "c" and copy.kind == "c" then -- also while it is being made, or it would be made twice
        local driver = if is_model(words[3]) then words[3] else nil
        if words[2] ~= string.split(copy.what, ",")[2] then -- its paint has come
            copy.paint = Looks.parse(words[2] or "")
            copy.paints, copy.next_paint = 20, Game.now
        end
        local same = driver == copy.driver
        copy.what, copy.driver, copy.tries = what, driver, 0
        if copy.ped ~= nil and not same then
            ours[copy.ped] = nil
            Game.delete_ped(copy.ped)
            copy.ped = nil
        end
        return true
    elseif kind ~= "z" or copy.kind == "c" or copy.coming then
        return false
    end
    local look = look_of(words)
    if look == nil then
        return false
    end
    copy.what, copy.kind, copy.look = what, "z", look
    if copy.z ~= nil and copy.ped ~= nil and Game.exists(copy.ped) and not Game.dead(copy.ped) then
        Zombies.looks_now(copy.z, look)
        copy.was = nil
    end
    return true
end

local listed: { [number]: string } = {} -- everybody in the lists, and what kind
local function read_who()
    table.clear(listed)
    for channel = WHO, WHO_LAST do
        for id_text, what in string.gmatch(who[channel] or "", "(%d+)([pcz][^;]+);") do
            local id = tonumber(id_text) :: number
            listed[id] = (listed[id] or "") .. string.sub(what, 1, 1)
            local copy = City.copies[id]
            local words = string.split(string.sub(what, 2), ",")
            if copy ~= nil and copy.what ~= what and not becomes(copy, what, words) then
                remove(id)
                copy = nil
            end
            if copy ~= nil then
                copy.seen = Game.now
                continue
            end
            local kind = string.sub(what, 1, 1)
            local look = if kind == "z" then look_of(words) else nil
            yours[id] = nil
            if is_model(words[1]) and (kind ~= "z" or look ~= nil) then
                City.copies[id] = {
                    id = id, what = what, kind = kind, car = kind == "c", model = words[1], driver = if kind == "c" and is_model(words[3]) then words[3] else nil,
                    paint = if kind == "c" then Looks.parse(words[2]) else {},
                    x = 0, y = 0, up = 0, h = 0, vx = 0, vy = 0, pitch = 0, roll = 0, down = false, heard = nil,
                    ped = nil, vehicle = nil, order = nil, coming = false, asked = -math.huge, tries = 0, ready = false,
                    next_task = 0, pace = -1, next_seat = 0, next_fall = 0, seen = Game.now,
                    look = look, z = nil, health = 100, was = nil, lost = 0, hurt = 0, hurt_at = -math.huge, next_hit = 0, target = 0, meant = -math.huge,
                    waits = -math.huge, told = false, paints = 0, next_paint = 0,
                } :: any
            end
        end
    end
end

-- Those that are in none of the lists any more. One can be missing for a moment, while it moves from one list to another.
local missing: { number } = {}
local function drop_missing()
    for id, copy in City.copies do
        if listed[id] ~= nil and string.find(listed[id], copy.kind, 1, true) ~= nil then
            copy.seen = Game.now
        elseif Game.now - copy.seen > LEFT_OUT then
            table.insert(missing, id)
        end
    end
    for _, id in missing do
        remove(id)
    end
    table.clear(missing)
end

-- The whole numbers from here on, up to the next ";". Letter by letter and into the same table: this is done some hundred times
-- a second, and words cut out of it would fill our memory.
local v: { number } = {}
local MINUS, NOUGHT, NINE, ENDS = 45, 48, 57, 59
local function numbers(text: string, at: number): number
    table.clear(v)
    local value, below = nil :: number?, false
    for i = at, #text do
        local c = string.byte(text, i)
        if c >= NOUGHT and c <= NINE then
            value = (value or 0) * 10 + c - NOUGHT
            continue
        elseif value ~= nil then
            table.insert(v, if below then -value else value)
            value = nil
        end
        below = c == MINUS
        if c == ENDS then
            return i + 1
        end
    end
    if value ~= nil then
        table.insert(v, if below then -value else value)
    end
    return #text + 1
end

hear = function(channel: number, text: string)
    if channel == REACH then
        heard_at, host_reach = Game.now, math.clamp(tonumber(string.match(text, "^%d+")) or City.reach, 20, 400)
        host_gore = string.match(text, " (%a+[01]+)$") or ""
        City.host_plays = string.find(text, "^%d+ %d+ 1 ") ~= nil
        return
    elseif channel < WHO or channel > WHERE_LAST then
        return
    end
    heard_at = Game.now
    if channel <= WHO_LAST then
        if who[channel] ~= text then
            who[channel] = text
            read_who()
        end
        return
    end
    local at = 1
    while at <= #text do
        at = numbers(text, at)
        local copy = City.copies[v[1] or 0]
        if copy ~= nil and #v == (if copy.kind == "c" then 9 elseif copy.kind == "z" then 10 else 8) then
            copy.x, copy.y, copy.up, copy.h = v[2] / 100, v[3] / 100, v[4] / 100, v[5] / 1000
            copy.vx, copy.vy, copy.heard = v[6] / 100, v[7] / 100, Game.now
            if City.mirror then
                copy.x += MIRROR
            end
            if copy.car then
                copy.pitch, copy.roll = v[8] / 1000, v[9] / 1000
            else
                copy.down = v[8] == 1
                if copy.kind == "z" then
                    copy.health, copy.target, copy.has = math.clamp(v[9], 0, 100), v[10] % HAS, v[10] >= HAS
                end
            end
        end
    end
end

-- Which of them had to be put in place most often, and how far that was. For the log.
local leapers: { [number]: any } = {}
local function leaps(copy: Copy, far: number, high: number, away: number?)
    local one = leapers[copy.id] or { n = 0, what = (if copy.car then "car " else "body ") .. copy.model, far = 0, high = 0 }
    leapers[copy.id] = one
    one.n += 1
    one.away = away or 0
    one.far, one.high = math.max(one.far, far), math.max(one.high, math.abs(high))
end
local function most_leaps(): string?
    local best = nil
    for id, one in leapers do
        if best == nil or one.n > best.n then
            best = one
        end
    end
    table.clear(leapers)
    return if best ~= nil and best.n > 5 then string.format("city: put in place most often: %s, %d times, up to %.1f m off and %.1f m too high or low, %d m from you", best.what, best.n, best.far, best.high, best.away) else nil
end
local function put(entity: string, x: number, y: number, z: number, h: number)
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", entity, x, y, z, false, false, false, 0.0)
    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", entity, turn(0, h))
    jumps += 1
end

-- From here on it is one of the zombies of this game, but the host's runs it.
local function make_zombie(copy: Copy, ped: string)
    Host.step("step: body " .. copy.id .. " is a zombie")
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
    copy.z = Zombies.from_afar(ped, copy.look)
    if copy.health < 100 then
        Zombies.set_health_left(copy.z, copy.health / 100)
    end
    copy.was, copy.lost, copy.hurt, copy.told, copy.pace = nil, 0, 0, false, -1
    tell_host("zask " .. copy.id)
end

local missing: { [string]: boolean } = {}
local function bring_body(copy: Copy, theirs: string)
    local model = Kinds.instead(theirs, WITH_LOOKS) or if copy.tries > 1 then STRANGER else theirs
    if model ~= theirs and not missing[theirs] then
        missing[theirs] = true
        Host.log("city: " .. theirs .. " isn't in this game, so " .. model .. " comes instead")
    end
    Host.step("step: make body " .. copy.id .. ", " .. copy.kind .. " " .. model)
    copy.coming, copy.asked = true, Game.now
    copy.tries += 1
    local this_game = game
    spawner:spawn_async({ model = model, x = copy.x, y = copy.y, z = copy.up, heading = turn(0, copy.h), behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
        if ped ~= nil then
            spawner:untrack(ped)
        end
        copy.coming = false
        if ped == nil then
            Host.problem("city: a body did not come: " .. tostring(problem))
            if copy.kind == "z" then
                copy.model = STRANGER
            end
            return
        elseif ped == Game.call("PLAYER::PLAYER_PED_ID", "->h") then
            Host.log("city: body " .. copy.id .. " came as yourself, so it is made again")
            return
        elseif this_game ~= game or City.copies[copy.id] ~= copy then
            Game.delete_ped(ped)
            return
        end
        copy.ped, copy.next_task, copy.pace, copy.tries, (copy :: any).held = ped, 0, -1, 0, nil
        Host.step("step: body " .. copy.id .. " is there")
        ours[ped] = true
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        if copy.kind == "z" then
            return -- see look_after
        end
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
        Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
        Game.call("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", ped, 0, false)
    end)
end

local MOST_HELD = 80
local function refuse_car()
    refused_cars += 1
    if refused_cars >= 4 then -- asking again and again only costs frames
        next_car = Game.now + 15
    end
end

local function bring_car(copy: Copy)
    Host.step("step: make vehicle " .. copy.id .. " " .. copy.model)
    copy.asked, copy.order, copy.coming = Game.now, nil, true
    copy.tries += 1
    Vehicles.create(copy.model, copy.x, copy.y, copy.up + 0.3, turn(0, copy.h), function(made, order)
        copy.coming = false
        if not made or order == nil then
            refuse_car()
            return
        end
        refused_cars = 0
        if City.copies[copy.id] == copy then
            copy.order = order
        elseif order.car ~= nil then
            table.insert(orphans, { car = order.car, model = copy.model, at = Game.now })
        end
    end, { at_once = true })
end

local function show_spare(vehicle: string, on: boolean)
    Host.step("step: a spare vehicle is " .. (if on then "used again" else "put away"))
    Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", vehicle, not on)
    Game.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", vehicle, on, on, false)
    Game.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", vehicle, on)
end

-- One at a time. True: something was asked for.
local function make(copy: Copy, x: number, y: number, z: number): boolean
    if copy.heard == nil or copy.coming or yours[copy.id] or Game.distance(x, y, z, copy.x, copy.y, copy.up) > math.max(reach() * 2, if City.ahead then AHEAD_MOST else 0) + MORE then
        return false
    elseif copy.car and copy.vehicle == nil then
        if copy.order == nil and copy.tries < TRIES or copy.order ~= nil and Game.now - copy.asked > COMES_IN and copy.tries < TRIES then
            if copy.order ~= nil and copy.order.car ~= nil then
                table.insert(orphans, { car = copy.order.car, model = copy.model, at = Game.now })
            end
            -- Two in one place throw each other about. So your own of this kind becomes the copy, and for others we wait until they are gone.
            local own, there = own_at(copy.model, copy.x, copy.y, copy.up, STANDS_AT)
            if own ~= nil then
                copy.asked, copy.order = Game.now, { car = { vehicle = own } }
                return true
            elseif there then
                return false
            end
            for i, spare in spares do
                if spare.model == copy.model and Game.exists(spare.vehicle) then
                    table.remove(spares, i)
                    reused += 1
                    put(spare.vehicle, copy.x, copy.y, copy.up + 0.3, copy.h)
                    show_spare(spare.vehicle, true)
                    copy.asked, copy.order = Game.now, { car = { vehicle = spare.vehicle } }
                    return true
                end
            end
            if copy.order ~= nil and copy.order.car ~= nil and copy.order.car.failed then
                refuse_car()
                copy.order = nil
            end
            if Game.now < next_car then
                return false
            elseif Game.cars_held ~= nil and Game.cars_held() >= MOST_HELD then -- the game makes about a hundred, then no more
                next_car = Game.now + 5
                Host.step("step: no more vehicles for now, " .. Game.cars_held() .. " are ours already")
                return false
            end
            bring_car(copy)
            return true
        end
        return false
    end
    if copy.kind == "z" and (Outbreak.phase == "off" or Game.now < copy.waits or not Game.room("zombie")) then
        return false
    end
    local model = if copy.car then copy.driver else copy.model
    if copy.ped == nil and model ~= nil and copy.tries < TRIES + 1 and (not copy.car or copy.vehicle ~= nil) and Game.now - copy.asked > 1 then
        bring_body(copy, model)
        return true
    end
    return false
end

-- Far from you the ground, or the crane someone works on, may not be there yet. Who falls again and again is held.
local FALLS_MOST, FELL_LONG_AGO, HELD_FOR = 3, 8.0, 10.0 -- seconds
local function move_body(copy: Copy, ped: string, tx: number, ty: number)
    local x, y, z = Game.position(ped)
    if x == nil then
        return
    end
    local dx, dy = tx - x, ty - y
    local off = math.sqrt(dx * dx + dy * dy)
    local c = copy :: any
    if c.held ~= nil then
        if Game.now < c.held and not copy.down then
            if off + math.abs(copy.up - z) > 0.05 then
                local part = if off < PED_JUMPS and math.abs(copy.up - z) < 2.5 then 0.35 else 1
                Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, x + dx * part, y + dy * part, z + (copy.up - z) * part, false, false, false, 0.0)
                Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, turn(0, copy.h))
            end
            return
        end
        c.held, c.falls, copy.next_task = nil, FALLS_MOST - 1, 0 -- one more fall and it is held again
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
    end
    if copy.down then
        if Game.now >= copy.next_fall then
            copy.next_fall, copy.pace = Game.now + FALL_EVERY, -1
            Game.knock_over(ped, FALL_MS)
        end
        return
    end
    off_by += off
    many += 1
    if Game.call("PED::IS_PED_RAGDOLL", "h->b", ped) == true and off < PED_FAR then
        copy.pace = -1
        return -- it fell here, and gets up here
    end
    local high = math.abs(copy.up - z) > 2.5
    local behind = off > PED_JUMPS or high
    copy.behind = if behind then copy.behind or Game.now else nil
    if behind and (off > PED_FAR or Game.now - (copy.behind :: number) > (if high then 1 else CATCHES_UP) or Game.call("ENTITY::IS_ENTITY_ON_SCREEN", "h->b", ped) == false) then
        leaps(copy, off, copy.up - z)
        put(ped, tx, ty, copy.up, copy.h)
        copy.next_task, copy.behind = 0, nil
        c.falls = if not high or copy.up < z then 0 elseif Game.now - (c.fell or 0) > FELL_LONG_AGO then 1 else c.falls + 1
        c.fell = Game.now
        if c.falls >= FALLS_MOST then
            c.held = Game.now + HELD_FOR
            Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
        end
        return
    end
    local speed = math.sqrt(copy.vx * copy.vx + copy.vy * copy.vy)
    local pace = if behind then 3 elseif speed < 0.3 then (if off > 0.7 then 1 else 0) elseif speed <= WALKS then 1 elseif speed <= RUNS then 2 else 3
    if pace == 0 then
        if copy.pace ~= 0 then
            Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, turn(0, copy.h))
        end
    elseif pace ~= copy.pace or Game.now >= copy.next_task then
        copy.next_task = Game.now + TASK_EVERY
        Game.call("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", ped, tx + copy.vx * 1.5, ty + copy.vy * 1.5, copy.up, pace, Game.NOBODY, false, 0, 0.0)
    end
    copy.pace = pace
    if pace > 0 and off > 0.35 then
        local pull = math.min(off * 2.5, if behind then 5.0 else 3.0) / off
        local _, _, vz = Game.call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", ped, -1)
        Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", ped, copy.vx + dx * pull, copy.vy + dy * pull, vz or 0)
    end
end

-- Where a friend is by now. Their newest word is always a little old, and to show the place it names, or to wait for the next one
-- as we did before, leaves a fast car some metres behind. So it goes on from that word with their speed, in a bend along the bend,
-- and what the next word corrects is made good softly: a sixth of a second for most of it.
local GOES_ON, SOFT, LEAPS, BENDS = 0.25, 6.0, 8.0, 1.5 -- seconds at most; how quickly it is made good; metres; radians a second
local RIDING = 2 -- of the flags: from this on they are in a vehicle
StandIn.ahead = function(body: any): any
    local list = body.places
    local last = list[#list]
    local s = body.shown
    if s ~= nil and s.now == Game.now then
        return s
    end
    local gone = Game.now - body.heard_at > GOES_ON * 2 -- nothing more came: they stand
    local on = math.clamp(Game.now - body.early - last.at, 0, GOES_ON)
    local rides = body.flags >= RIDING
    local bend = 0.0
    local before = list[#list - 3]
    if rides and before ~= nil and last.at - before.at > 0.05 and last.at - before.at < 0.6 then
        bend = math.clamp(turn(before.h, last.h) / (last.at - before.at), -BENDS, BENDS)
    end
    local c, d = math.cos(bend * on / 2), math.sin(bend * on / 2)
    local x, y, z = last.x + (last.vx * c - last.vy * d) * on, last.y + (last.vx * d + last.vy * c) * on, last.z + if rides then last.vz * on else 0
    local h, pitch, roll = last.h + bend * on, last.pitch or 0, last.roll or 0
    local step = if s ~= nil then Game.now - s.now else 1
    if s == nil or step > 0.5 or rides ~= s.rides or Game.distance(x, y, z, s.x, s.y, s.z) > LEAPS then
        s = { x = x, y = y, z = z, h = h, pitch = pitch, roll = roll }
        body.shown = s
    else
        local part = 1 - math.exp(-SOFT * step)
        local quick = 1 - math.exp(-2 * SOFT * step)
        if not gone then
            s.x, s.y, s.z, s.h = s.x + s.vx * step, s.y + s.vy * step, s.z + (if rides then s.vz * step else 0), s.h + s.bend * step
        end
        s.x += (x - s.x) * part
        s.y += (y - s.y) * part
        s.z += (z - s.z) * quick
        s.h += turn(s.h, h) * quick
        s.pitch += turn(s.pitch, pitch) * quick
        s.roll += turn(s.roll, roll) * quick
    end
    s.now, s.at, s.rides, s.bend = Game.now, Game.now - body.early, rides, if gone then 0 else bend
    c, d = math.cos(bend * on), math.sin(bend * on)
    s.vx, s.vy, s.vz = last.vx * c - last.vy * d, last.vx * d + last.vy * c, last.vz
    if gone then
        s.vx, s.vy, s.vz = 0, 0, 0
    end
    return s
end

-- Blows, tackles and throws of a friend's body --------------------------------------------------------------

do
    local Actions = require("@/core/joined_extras")("core/moves")
    local Look = require("@/core/joined_screens")("ui/look")
    local Objects = require("@/core/joined_2")("core/objects")
    local Puffs = require("@/core/joined_screens")("ui/puffs")
    local Spots = require("@/core/joined_2")("core/spots")

    -- The game's own clips, for one body alone. All of them bare-handed; an overhand blow does for a bat or a blade too.
    local FISTS = "gameplay@melee@unarmed@chr_jason@combat"
    local BLOWS = { "att_d2_ra_straight_v1", "att_d2_punch_high_hook_v1", "att_d2_punch_high_jab_v2", "att_d1_punch_high_uppercut_v1", "att_d2_kick_mid_side_v1" }
    local SWING = "att_d2_punch_high_overhand_v1"
    local LEAP, LEAP_CLIP, LEAP_FOR = "gameplay@grapple@unarmed@chr_jason@front_beatdown_pt3@noncombat", "running_tackle_from_front_running_trans_mount_att", 1.4
    local FLOOR = "gameplay@grapple@unarmed@chr_jason@front_beatdown_pt3@combat"
    local FLOOR_CLIPS = { "att_light_high_v1_att", "att_light_high_v2_att", "att_heavy_high_v1_att" }
    local HOLD_THEM = "gameplay@grapple@unarmed@chr_jason@front_hold@combat"
    local HOLD_CLIPS = { "att_medium_high_v1_att", "att_multi_light_high_v1_att" }
    local FILES = { FISTS, LEAP, FLOOR, HOLD_THEM }
    local CLIP_FOR = 1.5 -- seconds until the next one of a fight on the ground, or of a hold
    local RAN, RAN_FOR = 3.0, 1.0 -- metres a second, and seconds since: then it is a tackle and not a hold
    local GRIPS_MOST = 15.0 -- seconds
    local LIES_MS = 3000
    local ASKS_EVERY = 1.0

    StandIn.fists, StandIn.throws = true, true -- the player's settings
    local has: { [string]: boolean } = {} -- false: this game has none of those clips
    local next_ask = 0.0

    -- They take a moment to load, so they are asked for as soon as a friend is there.
    local function load_clips()
        if Game.now < next_ask then
            return
        end
        next_ask = Game.now + ASKS_EVERY
        for _, file in FILES do
            if has[file] == nil then
                local there = Host.clips_ready(file)
                if there ~= false then
                    has[file] = there == true
                    Host.log(string.format("coop: moves of a friend, %s: %s", file, if there then "there" else "not in this game"))
                end
                return -- one after the other
            end
        end
    end

    local function plays(ped: string, file: string, clip: string): boolean
        if not has[file] then
            return false
        end
        local ok, status = Host.play_clip(ped, file, clip, 0.12, 0.2)
        if not ok then
            has[file] = false
            Host.log("coop: a friend's move did not play: " .. tostring(status))
        end
        return ok
    end

    local function face(ped: string, to: string?, h: number)
        local x, y = Game.position(ped)
        local tx, ty = nil, 0.0
        if to ~= nil then
            tx, ty = Game.position(to)
        end
        if x ~= nil and tx ~= nil and math.abs(tx - x) + math.abs(ty - y) > 0.2 then
            h = math.atan2(-(tx - x), ty - y)
        end
        Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, turn(0, h))
    end

    Actions.strike = function(slot: number, ped: string, armed: boolean, place: any, target: string?): boolean
        if not StandIn.fists or not has[FISTS] then
            return false
        end
        face(ped, target, place.h)
        Host.step("step: slot " .. slot .. " strikes")
        return plays(ped, FISTS, if armed then SWING else BLOWS[math.random(#BLOWS)])
    end

    local gripping: { [number]: { since: number, next: number, floor: boolean, ped: string } } = {}
    local ran_at: { [number]: number } = {}
    Actions.grip = function(slot: number, ped: string, grips: boolean, place: any, in_reach: (string, number) -> string?): boolean
        if place.vx * place.vx + place.vy * place.vy > RAN * RAN then
            ran_at[slot] = Game.now
        end
        local g = gripping[slot]
        if not grips or not StandIn.fists then
            if g ~= nil then
                gripping[slot] = nil
                if g.ped == ped then
                    Host.step("step: slot " .. slot .. " lets go")
                    Game.call("TASK::CLEAR_PED_TASKS", "h,b->", ped, true)
                end
            end
            return false
        end
        if g == nil or g.ped ~= ped then
            local floor = Game.now - (ran_at[slot] or -math.huge) < RAN_FOR
            g = { since = Game.now, next = 0, floor = floor, ped = ped }
            gripping[slot] = g
            local target = in_reach(ped, place.h)
            face(ped, target, place.h)
            Host.step(string.format("step: slot %d %s somebody", slot, if floor then "tackles" else "wrestles"))
            if floor then
                -- Whoever is the real one here goes down too. A copy does so when its own game says it.
                if target ~= nil and Coop.state == "hosting" and not Grab.is_holding(target) then
                    Game.knock_over(target, LIES_MS)
                end
                if plays(ped, LEAP, LEAP_CLIP) then
                    g.next = Game.now + LEAP_FOR
                end
            end
        end
        if Game.now - g.since > GRIPS_MOST then
            return false
        end
        if Game.now >= g.next then
            g.next = Game.now + CLIP_FOR
            local clips = if g.floor then FLOOR_CLIPS else HOLD_CLIPS
            if not plays(ped, if g.floor then FLOOR else HOLD_THEM, clips[math.random(#clips)]) and not has[LEAP] then
                return false
            end
        end
        return true
    end

    -- What they throw: a harmless thing on nearly the same way. It only shows where to look. The explosion itself is told by their
    -- game, and then this is gone. The numbers fit the grenades of a game between two PCs: hardly ever more than 4 m off.
    local THROWN: { [number]: string } = {}
    local CAN, BOTTLE, MOLOTOV = "prop_am_soda_ecola_can_01a", "prop_am_con_molotov_01a", 0x517AB3F0
    for _, weapon in { 0x82ACE2D4, 0xC24E18BF, 0x25EAE03C, 0x665A20B5, 0x300AEA9F, 0xC35C9BF1, 0x48281305, 0xB77A8708, 0x9BFBEA47 } do
        THROWN[weapon] = CAN
    end
    THROWN[MOLOTOV] = BOTTLE
    local SPEED, LIFT, FALLS = 18.0, 0.14, 9.8 -- metres a second; radians above where they look; metres a second, each second
    local ROLLS = 9.0 -- metres a second that it loses each second on the ground
    local STAYS, FIND_MOST = 7.0, 2.0 -- seconds
    local ENDS = 15.0 -- metres around an explosion
    local TRAIL_EVERY = 0.05
    local MOST = 8
    type Flying = { slot: number, object: any, molotov: boolean, x: number, y: number, z: number, vx: number, vy: number, vz: number, since: number, down: boolean, next_trail: number, held: boolean }
    local flying: { Flying } = {}

    local function drop(i: number)
        local one = table.remove(flying, i) :: Flying
        Objects.remove(one.object)
    end

    Actions.throw = function(slot: number, ped: string, weapon: number, place: any, doing: any): boolean
        local model = THROWN[weapon]
        if not StandIn.throws or model == nil then
            return false
        end
        local x, y, z = Game.position(ped)
        if x == nil then
            return false
        end
        z += 0.7
        local dx, dy, dz = doing.x - place.x, doing.y - place.y, doing.z - place.z - 0.7
        if doing.marks % 2 ~= 1 then -- it isn't said where they look
            dx, dy, dz = -math.sin(place.h), math.cos(place.h), 0
        end
        local flat = math.max(math.sqrt(dx * dx + dy * dy), 0.01)
        local up = math.clamp(math.atan2(dz, flat) + LIFT, -1.4, 1.4)
        dx, dy = dx / flat, dy / flat
        if #flying >= MOST then
            drop(1)
        end
        Host.step("step: slot " .. slot .. " throws something")
        x, y = x + dx * 0.6, y + dy * 0.6
        table.insert(flying, {
            slot = slot, object = Objects.create(model, x, y, z), molotov = weapon == MOLOTOV, x = x, y = y, z = z, since = Game.now, down = false, next_trail = 0.0, held = false,
            vx = place.vx + dx * math.cos(up) * SPEED, vy = place.vy + dy * math.cos(up) * SPEED, vz = math.sin(up) * SPEED,
        })
        face(ped, nil, math.atan2(-dx, dy))
        plays(ped, FISTS, SWING)
        return true
    end

    Events.on("friend_blast", function(x: number, y: number, z: number)
        for i, one in flying do -- the one thrown first goes first
            if Game.distance(x, y, z, one.x, one.y, one.z) < ENDS then
                drop(i)
                return
            end
        end
    end)

    local function fly(one: Flying, step: number)
        if not one.down then
            one.vz -= FALLS * step
            one.x, one.y, one.z = one.x + one.vx * step, one.y + one.vy * step, one.z + one.vz * step
            local ground = Spots.under(one.x, one.y, one.z + 1)
            if one.vz < 0 and ground ~= nil and one.z <= ground + 0.06 then
                one.z, one.down, one.vz = ground + 0.05, true, 0
                one.vx, one.vy = one.vx * 0.6, one.vy * 0.6
            end
            if Game.now >= one.next_trail then
                one.next_trail = Game.now + TRAIL_EVERY
                Puffs.add({ x = one.x, y = one.y, z = one.z, size = 0.1, thick = 0.35, color = Look.DUST, life = 0.6, vz = 0.1 })
            end
        else
            local speed = math.sqrt(one.vx * one.vx + one.vy * one.vy)
            if speed < 0.2 then
                return
            end
            local left = math.max(speed - ROLLS * step, 0) / speed
            one.vx, one.vy = one.vx * left, one.vy * left
            one.x, one.y = one.x + one.vx * step, one.y + one.vy * step
            one.z = (Spots.under(one.x, one.y, one.z + 0.6) or one.z - 0.05) + 0.05
        end
    end

    Events.on("tick", function(step: number)
        if #flying == 0 and (not Actions.on or not Coop.is_on() or next(Coop.friends) == nil) then
            table.clear(has)
            return
        end
        if StandIn.fists or StandIn.throws then
            load_clips()
        end
        for i = #flying, 1, -1 do
            local one = flying[i]
            if Game.now - one.since > STAYS or one.molotov and one.down or not Coop.is_on() then
                drop(i)
                continue
            end
            fly(one, math.min(step, 0.1))
            local object = one.object
            if object.handle == nil and Game.now - one.since < FIND_MOST then
                object.handle = Objects.find(object) or Objects.find(object, 5.0)
            end
            if object.handle ~= nil and Game.exists(object.handle) then
                if not one.held then
                    one.held = true
                    Game.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", object.handle, false, false, false)
                    Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", object.handle, true)
                end
                Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", object.handle, one.x, one.y, one.z, false, false, false, 0.0)
            end
        end
    end)
    local function clear()
        for i = #flying, 1, -1 do
            drop(i)
        end
        table.clear(gripping)
        table.clear(ran_at)
    end
    Coop.on("over", clear)
    Events.on("unload", clear)
    Coop.on("left", function(slot: number)
        gripping[slot] = nil
    end)
end

local function move_car(copy: Copy, vehicle: string, tx: number, ty: number, away: number)
    if vehicle == City.keeps then
        return
    end
    local x, y, z = Game.position(vehicle)
    if x == nil then
        return
    end
    local glides = Game.now < (copy.stuck or 0) or away > if copy.glides then GLIDES_TO else GLIDES_FROM
    if glides ~= (copy.glides == true) then
        copy.glides = glides
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", vehicle, glides)
        if not glides then
            put(vehicle, tx, ty, copy.up, copy.h)
            return
        end
    end
    if glides then
        if math.abs(tx - x) + math.abs(ty - y) + math.abs(copy.up - z) > 0.05 then
            local near = Game.distance(x, y, 0, tx, ty, 0) < CAR_JUMPS * 2
            local part = if near then 0.35 else 1
            Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", vehicle, x + (tx - x) * part, y + (ty - y) * part, z + (copy.up - z) * part, false, false, false, 0.0)
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", vehicle, turn(0, copy.h))
        end
        return
    end
    copy.tx, copy.ty = tx, ty
    if StandIn.follows ~= nil and StandIn.follows(copy, vehicle, tx, ty) then -- a trailer, hitched to its truck
        return
    end
    local dx, dy, dz = tx - x, ty - y, copy.up - z
    local off = math.sqrt(dx * dx + dy * dy)
    off_by += off
    many += 1
    if off > 4 and copy.vx * copy.vx + copy.vy * copy.vy > 25 then -- the game holds it: by hand for a while
        copy.stuck = Game.now + 5
    end
    local turned = turn(Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", vehicle) or copy.h, copy.h)
    if off > CAR_JUMPS or math.abs(dz) > CAR_JUMPS / 2 then
        leaps(copy, off, dz, away)
        put(vehicle, tx, ty, copy.up, copy.h)
        dx, dy, dz, off, turned = 0, 0, 0, 0, 1
    end
    local _, _, vz = Game.call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", vehicle, -1)
    local pitch, roll = Game.call("ENTITY::GET_ENTITY_ROTATION", "h,i32->v3", vehicle, 2)
    local leans = type(pitch) == "number" and (math.abs(turn(pitch, copy.pitch)) > 0.1 or math.abs(turn(roll or 0, copy.roll)) > 0.1)
    if (leans or StandIn.bends == nil or not StandIn.bends(vehicle, copy, turned, pitch, roll)) and (math.abs(turned) > 0.04 or leans) then
        Game.call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", vehicle, copy.pitch, copy.roll, turn(0, copy.h), 2, true)
    end
    -- a turn stops it, so its speed comes after
    if off > 0.3 or copy.vx * copy.vx + copy.vy * copy.vy > 0.1 then
        local pull = if off > 0.01 then math.min(off * 4, 12) / off else 0
        Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", vehicle, copy.vx + dx * pull, copy.vy + dy * pull, if math.abs(dz) > 0.15 then math.clamp(dz * 5, -8, 8) else vz or 0)
    end
    if StandIn.steer ~= nil then
        StandIn.steer(copy, copy.ped, vehicle, copy)
    end
end

-- A zombie of the host's: what you did to it, whether it is after you, and whether it is still alive.
local function tend(copy: Copy, ped: string, tx: number, ty: number, player: string)
    local z = copy.z
    if table.find(Zombies.list, z) == nil then -- it is dead, and its body is no longer ours
        part(copy.id)
        ours[ped], copy.ped, copy.z = nil, nil, nil
        copy.waits = Game.now + AGREES
        return
    end
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    local full = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped)
    if type(now) ~= "number" or type(full) ~= "number" or full <= 0 or Game.dead(ped) then
        return -- the next look at them finds it dead
    end
    if copy.was ~= nil and now < copy.was then
        copy.lost += copy.was - now
        copy.hurt_at = Game.now
    end
    if copy.lost > 0 and Hits.lately(z, 1.5) then -- your doing; that is known a frame later
        copy.hurt += copy.lost / math.max(1, full - Zombies.reserve(z)) * 100
        copy.lost = 0
    elseif copy.lost > 0 and Game.now - copy.hurt_at > 0.3 then
        copy.lost = 0
    end
    copy.was = now
    if copy.hurt > 0 and Game.now >= copy.next_hit then
        copy.next_hit = Game.now + HIT_EVERY
        City.hits += 1
        tell_host(string.format("zhit %d %d", copy.id, math.clamp(math.ceil(copy.hurt), 1, 100)))
        copy.hurt = 0
    elseif copy.hurt == 0 and Game.now - copy.hurt_at > 1.5 then -- the others hurt it too
        local over = Zombies.health_left(z) * 100 - copy.health
        if over > 3 and copy.health > 0 then
            Hits.wither(z, over / 100 * (full - Zombies.reserve(z)))
            copy.was = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
        end
    end
    if copy.target == Coop.slot + 1 then
        copy.meant = Game.now
    end
    local x, y, height = Game.position(ped)
    local px, py, pz = Game.position(player)
    if x == nil or px == nil then
        return
    end
    local away = Game.distance(x, y, height, px, py, pz)
    local loan = Game.now - copy.meant < MEANS_YOU and not Game.dead(player) and away < (if z.loan then OURS_TO else OURS_FROM) and Game.distance(x, y, 0, tx, ty, 0) < TOO_FAR
    if loan ~= (z.loan == true) then
        z.loan, z.target, z.tasked_at, z.ran = loan, nil, -100.0, nil
        City.loans += if loan then 1 else 0
        copy.pace, copy.next_task = -1, 0
    end
    if loan or Grab.is_holding(ped) then
        part(copy.id)
    elseif not wrestle(copy, ped) then
        move_body(copy, ped, tx, ty)
    end
end

local function look_after(copy: Copy, mine: string?, player: string, px: number, py: number)
    if copy.heard == nil or yours[copy.id] then
        return
    end
    local on = math.min(Game.now - copy.heard + if StandIn.now then ON_THE_WAY else 0, AHEAD)
    local tx, ty = copy.x + copy.vx * on, copy.y + copy.vy * on
    local away = Game.distance(tx, ty, 0, px, py, 0)
    if copy.ped ~= nil and not Game.exists(copy.ped) then
        ours[copy.ped], copy.ped = nil, nil
        if copy.z ~= nil and table.find(Zombies.list, copy.z) == nil then
            copy.z = nil
        end
    end
    if copy.kind == "z" and copy.ped ~= nil then
        if copy.z == nil then
            if Outbreak.phase == "off" then
                return
            end
            make_zombie(copy, copy.ped) -- a new one, or somebody who has turned
        end
        tend(copy, copy.ped, tx, ty, player)
        return
    end
    if not copy.car then
        if copy.ped ~= nil then
            move_body(copy, copy.ped, tx, ty)
        end
        return
    end
    if copy.vehicle == nil then
        local car = if copy.order ~= nil then copy.order.car else nil
        if car == nil or car.vehicle == nil or not Game.exists(car.vehicle) then
            return
        end
        local made = car.vehicle :: string
        car.taken, car.waits, copy.vehicle, copy.tries = true, false, made, 0
        ours[made] = true
        Host.step("step: vehicle " .. copy.id .. " is there")
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", made, true, true)
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", made, true)
        if copy.driver ~= nil then
            Game.call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", made, true, true, false)
        end
        copy.paints, copy.next_paint = 20, Game.now + 1
    end
    local vehicle = copy.vehicle :: string
    if not Game.exists(vehicle) then
        ours[vehicle], copy.vehicle, copy.order = nil, nil, nil
        return
    end
    if copy.paints > 0 and Game.now >= copy.next_paint then
        copy.paints, copy.next_paint = copy.paints - 1, Game.now + 1
        if Looks.ready(vehicle) then
            copy.paints = 0
            Host.step("step: paint vehicle " .. copy.id)
            Looks.wear(vehicle, copy.paint)
        end
    end
    if vehicle == mine then -- you have taken it: from now on it is a car of your own
        yours[copy.id] = true
        tell_host("took " .. copy.id)
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", vehicle, false)
        ours[vehicle] = nil
        if copy.ped ~= nil then
            ours[copy.ped] = nil
            Game.delete_ped(copy.ped)
            copy.ped = nil
        end
        copy.vehicle = nil
        Game.release(vehicle)
        return
    end
    if copy.ped ~= nil and not Game.in_vehicle(copy.ped) and Game.now >= copy.next_seat and Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", vehicle, -1) ~= false then
        copy.next_seat = Game.now + 1
        Host.step("step: seat a driver in vehicle " .. copy.id)
        Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", copy.ped, vehicle, -1)
    end
    move_car(copy, vehicle, tx, ty, away)
end

-- The game crashes when a vehicle goes that somebody sits in. Only seats that it has: any other counts as not free.
is_empty = function(vehicle: string): boolean
    if Vehicles.is_trailer(vehicle) then
        return true
    end
    local passengers = Game.call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", vehicle)
    if type(passengers) ~= "number" or passengers < 0 or passengers > 15 then
        return false
    end
    for seat = -1, passengers - 1 do
        if Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", vehicle, seat) == false and Game.exists(Game.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", vehicle, seat)) then -- a trailer has no wheel, and says it is taken
            return false
        end
    end
    return true
end

local function delete_vehicle(vehicle: string)
    Host.step("step: take a vehicle away")
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", vehicle, true, true)
    local handle = buffer.create(16)
    buffer.writestring(handle, 0, vehicle, 16)
    Game.gone[vehicle] = true
    Game.call("VEHICLE::DELETE_VEHICLE", "buf->", handle)
end

local function take_dropped()
    for slot, g in table.clone(given) do
        if Game.now - g.at > 8 then -- they were out again before we saw them drive
            given[slot] = nil
        end
    end
    for i = #orphans, 1, -1 do
        local o = orphans[i]
        if o.car.vehicle ~= nil and Game.exists(o.car.vehicle) then
            table.remove(orphans, i)
            o.car.taken, o.car.waits = true, false
            Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", o.car.vehicle, true, true)
            table.insert(dropped, { vehicle = o.car.vehicle, at = Game.now, tries = 0, model = o.model })
        elseif Game.now - o.at > 20 then
            table.remove(orphans, i)
            o.car.waits = true
        end
    end
    for i = #spares, 1, -1 do
        if not Game.exists(spares[i].vehicle) then
            table.remove(spares, i)
        elseif Coop.state ~= "guest" or Game.now - spares[i].at > SPARE_FOR then
            delete_vehicle(table.remove(spares, i).vehicle)
        end
    end
    for i = #dropped, 1, -1 do
        local d = dropped[i]
        if Game.now >= d.at then
            if not Game.exists(d.vehicle) then
                table.remove(dropped, i)
            elseif is_empty(d.vehicle) then
                table.remove(dropped, i)
                if d.model ~= nil and #spares < SPARES and Coop.state == "guest" and not Game.dead(d.vehicle) then
                    show_spare(d.vehicle, false)
                    table.insert(spares, { vehicle = d.vehicle, model = d.model, at = Game.now })
                else
                    delete_vehicle(d.vehicle)
                end
            else
                d.at = Game.now + 1
                d.tries += 1
                if d.tries >= 5 then -- somebody has got in: then it is theirs
                    table.remove(dropped, i)
                    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", d.vehicle, false)
                    Game.release(d.vehicle)
                end
            end
        end
    end
end

local next_kept = 0.0
local shows_said: { [number]: string? } = {}
-- Your own people and vehicles go, a few at a time. Whoever belongs to the story stays, and so does the car you came in.
local function clear_own(player: string)
    local leave_out = not_city(player)
    local people, cars = look_around(player)
    local left = 3
    local last = Game.call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
    local parked = 2
    -- One of yours that stands where a copy of its kind is to come stays: it becomes that copy.
    for vehicle in cars do
        if not leave_out[vehicle] and Game.exists(vehicle) then
            local x, y, z = Game.position(vehicle)
            for _, copy in City.copies do
                if x ~= nil and copy.car and copy.vehicle == nil and copy.heard ~= nil and not yours[copy.id] and copy.tries < TRIES and Game.distance(x, y, z, copy.x, copy.y, copy.up) < STANDS_AT and model_of(vehicle) == copy.model then
                    leave_out[vehicle] = true
                    break
                end
            end
        end
    end
    -- The drivers of those far ahead, whom looking around you doesn't find.
    for vehicle in cars do
        local driver = if not leave_out[vehicle] and Game.exists(vehicle) then driver_of(vehicle) else nil
        if driver ~= nil and people[driver] == nil and Game.exists(driver) then
            people[driver] = cars[vehicle]
        end
    end
    local mission, taken, all = 0, 0, 0
    for vehicle in cars do
        if Game.now >= next_kept and not leave_out[vehicle] and Game.exists(vehicle) then
            all += 1
            if Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", vehicle) ~= false then
                mission += 1
            elseif not is_empty(vehicle) then
                taken += 1
            end
        end
        if parked > 0 and not leave_out[vehicle] and vehicle ~= last and vehicle ~= last_car and Game.exists(vehicle) and Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", vehicle) == false and is_empty(vehicle) then
            parked -= 1
            cleared += 1
            leave_out[vehicle] = true
            table.insert(dropped, { vehicle = vehicle, at = Game.now, tries = 0 })
        end
    end
    if Game.now >= next_kept then
        next_kept = Game.now + TELLS_EVERY
        Host.log(string.format("city: your own vehicles near you: %d, of the game's story %d, not empty %d, waiting to go %d", all, mission, taken, #dropped))
    end
    for ped in people do
        if left > 0 and not leave_out[ped] and not Zombies.is_zombie(ped) and Game.exists(ped) and Game.call("ENTITY::IS_ENTITY_A_PED", "h->b", ped) == true and Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", ped) == false then
            local vehicle = vehicle_of(ped)
            if vehicle == nil or not leave_out[vehicle] then
                left -= 1
                cleared += 1
                Game.delete_ped(ped)
                if vehicle ~= nil and Game.exists(vehicle) and Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", vehicle) == false then
                    table.insert(dropped, { vehicle = vehicle, at = Game.now + 0.5, tries = 0 })
                    leave_out[vehicle] = true
                end
            end
        end
    end
end

local can_empty = Host.has_native("VEHICLE::SET_PARKED_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME")
local function nobody_new()
    if can_empty then
        Game.call("VEHICLE::SET_PARKED_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
    end
    Game.call("VEHICLE::SET_RANDOM_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
    Game.call("VEHICLE::_SET_VEHICLE_DENSITY_MULTIPLIER_ON_ROADS_THIS_FRAME", "f32->", 0.0)
    Game.call("PED::SET_PED_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
    Game.call("PED::SET_SCENARIO_PED_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
end

local function forget_all()
    table.clear(who)
    for id in table.clone(City.copies) do
        remove(id)
    end
    table.clear(yours)
    clearing = false
end

-- Whether you are close enough to the host to share its city.
local function near_host(x: number, y: number): boolean
    local body = StandIn.list[0]
    local place = if body ~= nil then body.places[#body.places] else nil
    return place ~= nil and Game.distance(x, y, 0, place.x, place.y, 0) <= reach() + if clearing then MORE else 0
end

-- Too far off to share it: then your own city is around you, and what you do there only the host's game can count.
function City.apart(x: number, y: number): boolean
    return not City.on or not near_host(x, y)
end

-- Wounds --------------------------------------------------------------------------------------------

local KEEPS = 15.0 -- seconds in which a dead one can still get one
local function number_of(z: any): number?
    if z.remote then
        for id, copy in City.copies do
            if copy.z == z then
                return id
            end
        end
    elseif shared[z.ped] ~= nil then
        return shared[z.ped].id
    end
    local was = was_id[z]
    return if was ~= nil and Game.now - was.at < KEEPS then was.id else nil
end
local function zombie_of(id: number): any
    if City.mirror or Coop.state == "guest" then
        local copy = City.copies[id]
        if copy ~= nil and copy.z ~= nil then
            return copy.z
        end
    else
        for _, one in shared do
            if one.id == id and one.kind == "z" and one.z ~= nil then
                return one.z
            end
        end
    end
    local was = was_z[id]
    return if was ~= nil and Game.now - was.at < KEEPS then was.z else nil
end
City.number_of, City.zombie_of = number_of, zombie_of
local function keep_wound(z: any, word: string)
    if string.find(word, "^[lnctog] ") ~= nil then
        lasting[z] = lasting[z] or {}
        if #lasting[z] < 12 then
            table.insert(lasting[z], word)
        end
    end
end
local function wound(z: any, word: string, slot: number)
    if z == nil or not Game.exists(z.ped) then
        gore_lost += 1
        return
    end
    gore_heard += 1
    local body = StandIn.list[slot]
    if string.sub(word, 1, 2) ~= "b " then
        Host.step("step: a wound of slot " .. slot .. "'s, " .. word)
    end
    Events.fire("gore_from", z, word, if body ~= nil and body.ped ~= nil and Game.exists(body.ped) then body.ped else Game.call("PLAYER::PLAYER_PED_ID", "->h"))
end
Events.on("gore", function(z, word)
    if not Coop.is_on() or not City.on then
        return
    end
    if Coop.state == "hosting" and not z.remote then
        keep_wound(z, word)
    end
    local id = number_of(z)
    if id == nil then
        return
    end
    gore_told += 1
    if City.mirror then
        if not z.remote then
            wound(zombie_of(id), word, 1)
        end
    elseif Coop.state == "guest" then
        Coop.tell(0, "zgore " .. id .. " " .. word)
    else
        Coop.tell(nil, "zgore " .. id .. " " .. word)
    end
end)
-- True: it was about a wound.
local function hears_wound(slot: number, text: string): boolean
    local asked = string.match(text, "^zask (%d+)$")
    if asked ~= nil then
        local z = if Coop.state == "hosting" then zombie_of(tonumber(asked) :: number) else nil
        for _, word in lasting[z or 0] or {} do
            Coop.tell(slot, "zgore " .. asked .. " " .. word)
        end
        return true
    end
    local id, word = string.match(text, "^zgore (%d+) (%a [%d%- ]+)$")
    if id == nil then
        return false
    end
    local z = zombie_of(tonumber(id) :: number)
    if Coop.state == "hosting" then
        for other in Coop.friends do
            if other ~= slot then
                Coop.tell(other, text)
            end
        end
        if z ~= nil then
            keep_wound(z, word)
        end
    end
    wound(z, word, slot)
    return true
end
local function gore_word(): string
    local cfg = Rules.values
    return string.gsub(cfg.blood, "%A", "") .. (if cfg.limbs then "1" else "0") .. (if cfg.guts then "1" else "0") .. (if cfg.hole then "1" else "0")
end
-- Whoever has blood on None or Cartoony keeps it that way.
local told_depth = false
local function use_host_gore()
    local blood, limbs, guts, hole = string.match(host_gore, "^(%a+)(%d)(%d)(%d)$")
    local mine = Settings.values.blood
    local rules: { [string]: any } = { limit_on = false, stale_air = false, police_come = false, evolve_seconds = 0 }
    if City.wounds and blood ~= nil and mine ~= "None" and mine ~= "Cartoony" and table.find(Blood.levels, blood) ~= nil and blood ~= "Cartoony" then
        rules.blood, rules.limbs, rules.guts, rules.hole = blood, limbs == "1", guts == "1", hole == "1"
        if hole == "1" and not Settings.values.gut_depth and not told_depth then
            told_depth = true
            Notices.say("Your friend's shotgun blows holes. To see them too: END, Play, Single player, Rated WTF, then restart the game once")
        end
    end
    Mode.rules = rules
end

-- The host hears what a friend did.
host_hears = function(slot: number, text: string)
    local what, id_text, much = string.match(text, "^(%a+) (%d+) ?(%d*)$")
    local one: Shared? = nil
    for _, each in shared do
        if each.id == tonumber(id_text) then
            one = each
        end
    end
    if one == nil or not Game.exists(one.handle) then
        return
    end
    local body = StandIn.list[slot]
    local by = if body ~= nil and body.ped ~= nil and Game.exists(body.ped) then body.ped else Game.NOBODY
    if what == "took" and one.kind == "c" then
        local vehicle = one.handle
        local driver = driver_of(vehicle)
        local story = driver ~= nil and Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", driver) ~= false
        if vehicle ~= vehicle_of(Game.call("PLAYER::PLAYER_PED_ID", "->h")) and not story and not City.mirror then
            if driver ~= nil then
                Game.delete_ped(driver)
            end
            stop_one(vehicle)
            given[slot] = { vehicle = vehicle, model = model_of(vehicle), at = Game.now, keeps = Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", vehicle) ~= false }
            Host.log(string.format("city: slot %d has got into vehicle %d%s", slot, one.id, if given[slot].keeps then ", which is yours or the story's" else ""))
        end
    elseif one.kind == "z" and one.z ~= nil and Zombies.is_zombie(one.handle) and not Game.dead(one.handle) then
        City.hits += 1
        if what == "zdead" then
            Events.fire("friend_ended", one.z, slot)
            Game.kill(one.handle, by)
        elseif what == "zhit" then
            local z = one.z
            Events.fire("friend_hurt", z, slot)
            local full = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", z.ped)
            local harm = math.clamp(tonumber(much) or 0, 0, 100) / 100
            if type(full) == "number" then
                -- Never the end of it: that is for "zdead".
                Hits.wither(z, math.max(0, math.min(harm, Zombies.health_left(z) - 0.02)) * (full - Zombies.reserve(z)))
            end
            Zombies.stagger(z, true)
        end
    end
end
Coop.on("event", function(slot: number, text: string)
    if not City.on then
        return
    elseif Coop.state == "hosting" then
        if not hears_wound(slot, text) then
            host_hears(slot, text)
        end
        return
    elseif slot ~= 0 or Coop.state ~= "guest" then
        return
    end
    if hears_wound(slot, text) then
        return
    end
    local id = tonumber(string.match(text, "^zdied (%d+)$"))
    local copy = if id ~= nil then City.copies[id] else nil
    if copy ~= nil and copy.z ~= nil and copy.ped ~= nil and Game.exists(copy.ped) and not Game.dead(copy.ped) then
        copy.told = true
        Game.kill(copy.ped, Game.NOBODY)
    elseif text == "zover" and running() then
        plays, quiet_until = false, Game.now + 3
        Outbreak.finish("The host's outbreak is over")
    end
end)
Events.on("died", function(z)
    local id = if Coop.is_on() then number_of(z) else nil
    if id ~= nil then
        was_id[z] = { id = id, at = Game.now }
        if z.remote == true or not City.mirror then
            was_z[id] = { z = z, at = Game.now }
        end
    end
    lasting[z] = nil
    if not z.remote then
        if Coop.is_on() then
            fallen[z.ped] = true
        end
        if shared[z.ped] ~= nil and Coop.state == "hosting" and not City.mirror then
            Coop.tell(nil, "zdied " .. shared[z.ped].id)
        elseif City.mirror and shared[z.ped] ~= nil then
            local copy = City.copies[shared[z.ped].id]
            if copy ~= nil and copy.z ~= nil and copy.ped ~= nil and Game.exists(copy.ped) and not Game.dead(copy.ped) then
                copy.told = true
                Game.kill(copy.ped, Game.NOBODY)
            end
        end
        return
    end
    for _, copy in City.copies do
        if copy.z == z and not copy.told then
            copy.told = true
            City.hits += 1
            tell_host("zdead " .. copy.id)
        end
    end
end)
-- One that is dead has to lie. Seen once on a friend's side: killed right after its head came off, it stayed on its feet for good.
local LOOKS_AFTER, STANDS_OVER = 1.2, 0.72 -- seconds; metres from the ground to its hips
local stiff: { { ped: string, at: number, tries: number, id: number? } } = {}
Events.on("died", function(z)
    if Coop.is_on() and #stiff < 40 then
        table.insert(stiff, { ped = z.ped, at = Game.now + LOOKS_AFTER, tries = 0, id = number_of(z) })
    end
end)
local function still_stands(ped: string): boolean
    local bone = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash("SKEL_Pelvis"))
    if type(bone) ~= "number" or bone < 0 then
        return false
    end
    local x, y, z = Game.call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", ped, bone)
    local ground = if type(x) == "number" then require("@/core/joined_2")("core/spots").under(x, y, z) else nil
    return ground ~= nil and z - ground > STANDS_OVER and z - ground < 1.6
end
Events.on("tick", function()
    for i = #stiff, 1, -1 do
        local one = stiff[i]
        if Game.now < one.at then
            continue
        elseif not Game.exists(one.ped) or not Game.dead(one.ped) or Game.in_vehicle(one.ped) or not still_stands(one.ped) then
            table.remove(stiff, i)
            continue
        end
        one.tries += 1
        one.at = Game.now + LOOKS_AFTER
        Host.log(string.format("city: dead zombie %s still stands, limp %s, try %d", tostring(one.id), tostring(Game.call("PED::IS_PED_RAGDOLL", "h->b", one.ped)), one.tries))
        if one.tries <= 2 then -- what it was doing can hold it up: live, 30 of 75 still stood after only a push
            Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", one.ped, false)
            Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", one.ped, false, false)
            Game.knock_over(one.ped, FALL_MS)
        else
            table.remove(stiff, i)
            Game.delete_ped(one.ped)
        end
    end
end)
Events.on("started", function()
    table.clear(stiff)
    for handle in fallen do -- those of the last game still lie here, and friends would get them as people of the street
        if not Game.exists(handle) then
            fallen[handle] = nil
        end
    end
    table.clear(was_id)
    table.clear(was_z)
    table.clear(lasting)
end)
Events.on("ended", function()
    for handle, one in shared do
        if one.kind == "z" then
            fallen[handle] = true
        end
    end
    if Coop.state == "hosting" and sent_any and not City.mirror then
        Coop.tell(nil, "zover")
    end
end)

Coop.on("state", function(slot: number, channel: number, text: string)
    if slot == 0 and Coop.state == "guest" and City.on then
        hear(channel, text)
    end
end)
Coop.on("bodies", function(options: any)
    if type(options.city) == "boolean" then
        City.on = options.city
    end
    if type(options.city_people) == "number" and type(options.city_cars) == "number" and type(options.city_reach) == "number" then
        City.people, City.cars, City.reach = options.city_people, options.city_cars, options.city_reach
    end
    if type(options.city_zombies) == "number" then
        City.zombies = options.city_zombies
    end
    if type(options.wounds) == "boolean" then
        City.wounds = options.wounds
    end
    City.ahead = options.city_ahead ~= false
    City.often = options.city_often ~= false
    City.holds = options.city_holds ~= false
    Game.heads_off = options.heads ~= false
    real = options.city_real == true
    local mirror = options.city_mirror == true
    if mirror ~= City.mirror then
        City.mirror = mirror
        forget_all()
    end
end)
-- A new friend gets the newest of each channel by itself. What they are told of somebody who has left must not stay with us.
Coop.on("left", function(slot: number)
    StandIn.shared[slot] = nil
end)
Coop.on("over", function()
    forget_all()
    table.clear(StandIn.shared)
    host_reach, City.host_plays = nil, false
    if running() then
        plays = false
        Outbreak.finish("You are on your own again", true)
    end
    for handle in table.clone(shared) do
        stop_one(handle)
    end
    sent_any = false
end)

-- Starts the friend's own game with the host's, or with the first zombie, and ends it when there have been none for a while. So the
-- card is there by day too, when a base has no visitors yet.
local most_urgent: (number, number) -> { Copy }
local function run_game()
    if plays and Outbreak.phase == "off" and Game.now > began_at + 1 then
        plays = false -- you have ended it yourself
        quiet_until = Game.now + QUIET
        Notices.say("No zombies of the host's for 20 seconds. You can start a mode of your own now")
    end
    for _, copy in City.copies do
        if copy.kind == "z" and copy.heard ~= nil then
            last_zombie = Game.now
            break
        end
    end
    if not plays then
        if (last_zombie == Game.now or City.host_plays) and Outbreak.phase == "off" and Game.now >= quiet_until then
            plays, began_at = true, Game.now
            use_host_gore()
            Outbreak.play(NAME)
        end
    elseif Game.now - last_zombie > NONE_FOR and running() and not City.host_plays then
        plays = false
        Outbreak.finish("No zombies near the host any more", true)
    end
end

-- Driving fast: vehicles first, the closest first, and then who sits in them.
local urgent: { Copy } = {}
local function first_needed(a: any, b: any): boolean
    return a.order_by < b.order_by
end
most_urgent = function(x: number, y: number): { Copy }
    table.clear(urgent)
    for _, copy in City.copies do
        if copy.heard ~= nil and not copy.coming and (copy.ped == nil or copy.car and copy.vehicle == nil) and not (copy.car and copy.vehicle ~= nil and copy.driver == nil) then
            (copy :: any).order_by = Game.distance(x, y, 0, copy.x, copy.y, 0) + if copy.kind == "z" then 0 elseif not copy.car then 300 elseif copy.vehicle ~= nil then 60 else 0
            table.insert(urgent, copy)
        end
    end
    table.sort(urgent, first_needed)
    return urgent
end

local LOST_AFTER = 10 -- seconds
local lost_for = 0.0
local at_work: { any } = {}
Events.on("tick", function(step: number)
    if not Coop.is_on() and next(City.copies) == nil and #dropped + #spares + #orphans == 0 then
        return
    end
    local began = Host.seconds() or 0
    spawner:tick(step)
    take_dropped()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        lost_for += step
        if lost_for >= LOST_AFTER and lost_for - step < LOST_AFTER and Coop.is_on() then -- once each time
            local whole_handle = type(player) == "string" and #player == 16
            Host.log(string.format("city: the game doesn't say where you are for %d s, so nothing is shown. Your handle is %s", LOST_AFTER,
                if player == nil then "missing" elseif player == Game.NOBODY then "nobody's" elseif whole_handle then "there, but nobody has it" else "odd"))
            Notices.warn("The mod lost sight of you, so friends and zombies stand still. Restart the game, then join again")
            Coop.share(SHOWS, "0")
        end
        return
    end
    lost_for = 0
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    last_car = vehicle_of(player) or last_car
    local shares = City.on and Coop.state == "hosting" and (City.mirror or real and next(Coop.friends) ~= nil)
    if shares then
        sent_any = true
        if Game.now >= next_choice then
            next_choice = Game.now + if pace_of(player) > 0 then FAST_CHOOSES else CHOOSES_EVERY
            choose(player)
            choose_close(player)
            say_who()
            beats = (beats + 1) % 1000 -- so that there is always something new, or they would take us for gone
            say(REACH, whole(City.reach) .. " " .. beats .. (if Outbreak.phase ~= "off" then " 1 " else " 0 ") .. gore_word())
        else
            say_on_time()
        end
    else
        stop_sharing()
    end
    local shows = City.on and (City.mirror and shares or Coop.state == "guest" and (City.waits or Game.now - heard_at < STALE) and (Outbreak.phase == "off" or running()) and near_host(x, y))
    if shows then
        if Coop.state == "guest" then
            if not clearing then
                clearing = true
                Host.log("city: you share the host's now, your own people and traffic go")
                read_who()
            end
            run_game()
            nobody_new()
            if Game.now >= next_clear then
                next_clear = Game.now + CLEARS_EVERY
                clear_own(player)
            end
        end
        if Game.now >= next_make and Game.room("extra") then
            local fast = pace_of(player) > 0
            for _, copy in if fast then most_urgent(x, y) else City.copies do
                if make(copy, x, y, z) then
                    next_make = Game.now + if fast then FAST_MAKES else MAKES_EVERY
                    break
                end
            end
        end
        if Game.now >= next_drop then
            next_drop = Game.now + CLEARS_EVERY
            drop_missing()
        end
        local mine = vehicle_of(player)
        table.clear(at_work)
        for _, copy in City.copies do
            table.insert(at_work, copy)
        end
        for _, copy in at_work do
            look_after(copy, mine, player, x, y)
        end
        table.clear(at_work)
    elseif clearing or next(City.copies) ~= nil then
        for id in table.clone(City.copies) do
            remove(id)
        end
        plays = plays and running()
        if plays then
            plays = false
            Outbreak.finish("You are too far from the host", true)
        end
        if clearing then
            clearing = false
            Host.log("city: your own is back")
        end
    end
    for slot, friend in Coop.friends do
        if friend.newest[SHOWS] ~= shows_said[slot] and Coop.state == "hosting" then
            shows_said[slot] = friend.newest[SHOWS]
            Host.log(string.format("city: slot %d %s your city", slot, if shows_said[slot] == "1" then "shows" else "doesn't show"))
        end
        StandIn.shared[slot] = if shares and Coop.state == "hosting" and not City.mirror and friend.newest[SHOWS] == "1" then true else nil
    end
    if Coop.state == "guest" then
        Coop.share(SHOWS, if shows and Game.now >= quiet_until then "1" else "0")
    end
    local cost = ((Host.seconds() or 0) - began) * 1000
    took += cost
    took_most = math.max(took_most, cost)
    if Game.now >= next_tell then
        local n, bodies, vehicles, minds = 0, 0, 0, their_zombies()
        local kinds = { p = 0, c = 0, z = 0 }
        for _, one in shared do
            n += 1
            kinds[one.kind] += 1
        end
        for _, copy in City.copies do
            bodies += if copy.ped ~= nil then 1 else 0
            vehicles += if copy.vehicle ~= nil then 1 else 0
        end
        City.shares, City.shows = n, bodies + vehicles
        if next_tell > 0 and (n > 0 or many > 0) then
            local worst = most_leaps()
            if worst ~= nil then
                Host.log(worst)
            end
            Host.log(string.format("city: shares %d (%d people, %d vehicles, %d zombies), shows %d people and drivers, %d of them zombies, %d vehicles, %d blows told, %d went for you, off by %.2f m, put in place %d times, own taken away %d, %.2f ms a second, at most %.2f ms in a frame",
                n, kinds.p, kinds.c, kinds.z, bodies, minds, vehicles, City.hits, City.loans, if many > 0 then off_by / many else 0, jumps, cleared, took / TELLS_EVERY, took_most))
        end
        if gore_told + gore_heard + gore_lost > 0 then
            Host.log(string.format("city: wounds told %d, heard %d, for nobody here %d, the host has %s", gore_told, gore_heard, gore_lost, if host_gore == "" then gore_word() else host_gore))
            gore_told, gore_heard, gore_lost = 0, 0, 0
        end
        if reused + #spares + #orphans > 0 then
            Host.log(string.format("city: vehicles used again %d, spare ones %d, nobody's %d", reused, #spares, #orphans))
        end
        next_tell = Game.now + TELLS_EVERY
        City.hits, City.loans = 0, 0
        off_by, many, jumps, cleared, took, took_most = 0, 0, 0, 0, 0, 0
    end
end)

Events.on("unload", function()
    game += 1
    forget_all()
    for _, d in dropped do
        Game.release(d.vehicle) -- it goes once you are far off
    end
    table.clear(dropped)
    spawner:cleanup("delete")
end)

return City
end

parts["core/pace"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- How fast each game runs while you play together: with a slow one everything about that friend lags, however good the connection
-- is. Every ten seconds a line in the co-op log, and a word to the others: "pace <frames a second> <longest frame, ms> <KB> <tenths of a ms our scripts take in a frame>".

local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")

local EVERY = 10.0 -- seconds
local LONG = 0.05 -- seconds: a frame that can be felt
local SLOW, SLOW_TIMES = 20, 3 -- frames a second, and so many words in a row
local AGAIN = 300.0 -- seconds until it is said once more
local LOOKS_FOR, LOOKS_EVERY, DEAREST = 10.0, 30.0, 5 -- seconds in which our parts are timed, how often, and how many are named
local EMPTIED = 1024 -- KB less from one frame to the next: our memory was cleared. When that is done in one go, the frame is a long one

local Pace = { on = true, of = {} :: { [number]: { frames: number, longest: number, memory: number } } }

local STANDS = 1.0 -- seconds: the whole game stood still, and the log says what was going on

local held: (() -> number)? = if type(gcinfo) == "function" then gcinfo else nil -- KB; VISE may not have it
local frames, seconds, longest, long, emptied = 0, 0.0, 0.0, 0, 0
local last_frame: number? = nil
local memory = 0
local our_ms, our_ticks = nil :: number?, 0
local slow: { [number]: number } = {}
local said: { [number]: number } = {}
local timed: any = nil
local timed_at, timed_frames, next_timed = 0.0, 0, 0.0

local function start_over(now: number?)
    frames, seconds, longest, long, emptied = 0, 0.0, 0.0, 0, 0
    last_frame = now
end

-- Milliseconds a frame since the last time, and KB.
local function our_cost(): (number?, number)
    for _, one in Host.costs() do
        if string.find(one.name, "grand_theft_oxygen", 1, true) ~= nil then
            local ms, ticks = our_ms, our_ticks
            our_ms, our_ticks = one.total_ms, one.ticks
            return if ms ~= nil and one.ticks > ticks then (one.total_ms - ms) / (one.ticks - ticks) else nil, one.memory_kb
        end
    end
    return nil, 0
end

local function tell()
    local fast = frames / math.max(seconds, 0.001)
    local ms, kb = our_cost()
    Host.step(string.format("pace: %.0f frames a second, the longest took %.0f ms, %d took over %.0f ms; our scripts take %s ms a frame and hold %.0f KB, cleared of old things %s times",
        fast, longest * 1000, long, LONG * 1000, if ms ~= nil then string.format("%.1f", ms) else "?", kb, if held ~= nil then tostring(emptied) else "?"))
    if next(Coop.friends) ~= nil then
        Coop.tell(nil, string.format("pace %d %d %d %d", math.round(fast), math.round(math.min(longest, 60) * 1000), math.round(kb), math.round((ms or 0) * 10)))
    end
end

-- Which of our parts take the time. Not while the player measures it with the button on the Testing page.
local function look_closer(now: number)
    if timed == nil then
        if now >= next_timed and Events.timed == nil then
            timed, timed_at, timed_frames = {}, now, 0
            Events.timed = timed
        end
        return
    elseif Events.timed ~= timed then
        timed, next_timed = nil, now + LOOKS_EVERY
        return
    end
    timed_frames += 1
    if now - timed_at < LOOKS_FOR then
        return
    end
    local all = {}
    for name, one in timed do
        table.insert(all, { name = name, ms = one.seconds * 1000 / timed_frames, most = (one.most or 0) * 1000 })
    end
    table.sort(all, function(a, b)
        return a.ms > b.ms
    end)
    local words = {}
    for i = 1, math.min(DEAREST, #all) do
        table.insert(words, string.format("%s %.2f ms", all[i].name, all[i].ms))
    end
    Host.step("pace: the dearest of our parts: " .. table.concat(words, ", "))
    table.sort(all, function(a, b)
        return a.most > b.most
    end)
    table.clear(words)
    for i = 1, math.min(DEAREST, #all) do
        table.insert(words, string.format("%s %.0f ms", all[i].name, all[i].most))
    end
    Host.step("pace: the longest that one of them took in a frame: " .. table.concat(words, ", "))
    Events.timed, timed, next_timed = nil, nil, now + LOOKS_EVERY
end

local function stop()
    if timed ~= nil and Events.timed == timed then
        Events.timed = nil
    end
    timed, our_ms = nil, nil
    start_over(nil)
end

-- Milliseconds that each mod has taken so far. Asked for once a second, so that a stop can be told from what came before.
local spent: { [string]: number } = {}
local spent_at = 0.0
local function look_at_spent(now: number)
    spent_at = now
    for _, one in Host.costs() do
        spent[one.name] = one.total_ms
    end
end
-- The game stood still. Whether it was one of the mods, and what else was going on.
local function stood_still(now: number, took: number, freed: number)
    local most, who, all = 0.0, "none", 0.0
    for _, one in Host.costs() do
        local ms = one.total_ms - (spent[one.name] or one.total_ms)
        all += ms
        if ms > most then
            most, who = ms, one.name
        end
    end
    local City = require("@/core/shared_city")("core/shared_city")
    local bodies, vehicles, coming, newest = 0, 0, 0, math.huge
    for _, copy in City.copies do
        bodies += if copy.ped ~= nil then 1 else 0
        vehicles += if copy.vehicle ~= nil then 1 else 0
        coming += if copy.coming then 1 else 0
        newest = math.min(newest, Game.now - copy.asked)
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local vx, vy = nil, nil
    if Game.exists(player) then
        local sits, vehicle = Game.in_vehicle(player), nil
        vehicle = if sits then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else nil
        vx, vy = Game.call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", if Game.exists(vehicle) then vehicle else player, -1)
    end
    Host.step(string.format("pace: THE GAME STOOD STILL for %.1f s. All mods took %.0f ms since %.1f s ago, the most %s with %.0f ms; %.0f KB of ours were cleared; you went %s m/s; copies: %d people, %d vehicles, %d being made, the last one asked for %s s ago",
        took, all, now - spent_at, who, most, math.max(0, freed), if type(vx) == "number" and type(vy) == "number" then string.format("%.0f", math.sqrt(vx * vx + vy * vy)) else "?",
        bodies, vehicles, coming, if newest < 1000 then string.format("%.1f", newest) else "?"))
end

Events.on("tick", function()
    local now = Host.seconds()
    if now == nil then
        return
    elseif not Coop.is_on() then
        if last_frame ~= nil then
            stop()
        end
        return
    end
    local before = last_frame
    if before == nil then
        next_timed = now + LOOKS_EVERY / 2
        our_cost()
        start_over(now)
        return
    end
    last_frame = now
    local took = now - before
    frames += 1
    seconds += took
    longest = math.max(longest, took)
    if took >= LONG then
        long += 1
    end
    local kb = if held ~= nil then held() else 0
    if memory - kb >= EMPTIED then
        emptied += 1
    end
    if took >= STANDS then
        stood_still(now, took, memory - kb)
    end
    if took >= STANDS or now - spent_at >= 1 then
        look_at_spent(now)
    end
    memory = kb
    look_closer(now)
    if seconds >= EVERY then
        tell()
        start_over(now)
    end
end)

Coop.on("event", function(slot: number, text: string)
    local fast, most, kb, ours = string.match(text, "^pace (%d+) (%d+) (%d+) (%d+)$")
    if fast == nil then
        return
    end
    local n = tonumber(fast) :: number
    Pace.of[slot] = { frames = n, longest = tonumber(most) :: number, memory = tonumber(kb) :: number }
    Host.step(string.format("pace: slot %d has %d frames a second, the longest took %s ms; our scripts take %.1f ms a frame there and hold %s KB", slot, n, most, (tonumber(ours) or 0) / 10, kb))
    slow[slot] = if n < SLOW then (slow[slot] or 0) + 1 else 0
    local friend = Coop.friends[slot]
    if Pace.on and friend ~= nil and slow[slot] >= SLOW_TIMES and Game.now >= (said[slot] or -math.huge) then
        said[slot] = Game.now + AGAIN
        Notices.say(string.format("%s's game only runs at %d frames a second. They lag because of that, not the connection", friend.name, n))
    end
end)
Coop.on("left", function(slot: number)
    Pace.of[slot], slow[slot], said[slot] = nil, nil, nil
end)
Coop.on("bodies", function(options: any)
    if type(options.pace) == "boolean" then
        Pace.on = options.pace
    end
end)
Events.on("unload", stop)

return Pace
end

parts["core/paused"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Somebody's game stands still: the pause menu, photo mode, or it loads. Nothing of theirs runs then, so the host's people and
-- zombies can't go on. Our plugin keeps them in the game and tells the others (native/coop_pause.h), and here you get to see it.

local City = require("@/core/shared_city")("core/shared_city")
local Coop = require("@/core/joined_extras_2")("core/coop")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local StandIn = require("@/core/joined_quests")("core/stand_in")

local Paused = { of = {} :: { [number]: boolean } }

local function set(slot: number, on: boolean, say: boolean)
    if (Paused.of[slot] == true) == on then
        return
    end
    Paused.of[slot] = if on then true else nil
    local body = StandIn.list[slot]
    local name = "A friend"
    if body ~= nil then
        body.paused = on
        name = body.name
    end
    local hosts = slot == 0 and Coop.state == "guest"
    if hosts then
        City.wait(on)
    end
    if say then
        Host.step(string.format("step: slot %d %s", slot, if on then "has paused" else "goes on after a pause"))
        Notices.say(if not on then name .. " is back" elseif hosts then name .. " has paused. Their city waits" else name .. " has paused")
    end
end

Coop.on("event", function(slot: number, text: string)
    if slot ~= Coop.slot and (text == "pause 1" or text == "pause 0") then
        set(slot, text == "pause 1", true)
    end
end)
Coop.on("left", function(slot: number)
    set(slot, false, false)
end)
local function forget()
    table.clear(Paused.of)
    City.wait(false)
end
Coop.on("ready", forget)
Coop.on("over", forget)

return Paused
end

parts["core/calls"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- For friends who don't talk to each other: marks and shouts. And the host's game gets harder with a third and a fourth player.
--
-- A mark: what you look at, a zombie, a can or a place, is shown to everybody for some seconds. "ping z <id> <x> <y> <z>",
-- "ping c <x> <y> <z>" or "ping s <x> <y> <z>", in centimetres. A shout: "shout <number>", see SHOUTS.

local Coop = require("@/core/joined_extras_2")("core/coop")
local City = require("@/core/shared_city")("core/shared_city")
local Down = require("@/core/joined_extras_2")("core/down")
local Drops = require("@/core/joined")("core/drops")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Stage = require("@/core/joined_base")("ui/stage")
local StandIn = require("@/core/joined_quests")("core/stand_in")
local Zombies = require("@/core/zombies")

local SHOUTS = { "Help me!", "Get in!", "Run!", "Over here!", "Wait for me!", "Thanks!" }
local HELP, GET_IN = 1, 2
local FARTHEST = 150.0 -- metres
local BESIDE_ZOMBIE, BESIDE_CAN = 0.9, 0.6 -- metres from the line you look along
local FURTHER_OUT = 0.012 -- and more for each metre, as the hand shakes
local PING_REST, SHOUT_REST = 0.6, 1.5 -- seconds
local PICKS_FOR = 0.9 -- seconds after the last press it is said
local STAYS = 4.0 -- seconds over somebody's head
local HEARD_REST = 0.4 -- for each friend: more often than that is not shown
local ANYTHING = -1

local Calls = { pings = true, shouts = true, ping_key = "B", shout_key = "M", lasts = 8.0, harder = true, from = 3, many = 25, tougher = 20 }
type Mark = { x: number, y: number, z: number, what: string, id: number?, zombie: any?, by: string, slot: number, till: number }
Calls.marks = {} :: { [number]: Mark } -- one for each player
Calls.said = {} :: { [number]: { text: string, till: number } }
local heard_at: { [number]: number } = {}
local next_ping, next_shout = 0.0, 0.0
local picked, says_at, picks_with = nil :: number?, 0.0, ""
local kit = Host.screens
local NAMES = { z = "Zombie", c = "Can", s = "Here" }

local function you(): string?
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    return if Game.exists(player) then player else nil
end

-- How far a place is along the line you look along, and beside it.
local function off(cx: number, cy: number, cz: number, dx: number, dy: number, dz: number, x: number, y: number, z: number): (number, number)
    local along = (x - cx) * dx + (y - cy) * dy + (z - cz) * dz
    return along, Game.distance(x, y, z, cx + dx * along, cy + dy * along, cz + dz * along)
end

-- Where the line meets the world.
local function meets(player: string, cx: number, cy: number, cz: number, dx: number, dy: number, dz: number): number?
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", cx, cy, cz, cx + dx * FARTHEST, cy + dy * FARTHEST, cz + dz * FARTHEST, ANYTHING, player, 7)
    if type(test) ~= "number" or test == 0 then
        return nil
    end
    local hit, at, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    if Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, at, normal, entity, false) ~= 2 or buffer.readi32(hit, 0) == 0 then
        return nil
    end
    return Game.distance(cx, cy, cz, buffer.readf32(at, 0), buffer.readf32(at, 4), buffer.readf32(at, 8))
end

local function name_of(slot: number): string
    local body = StandIn.list[slot]
    return if slot == Coop.slot then "You" elseif body ~= nil then body.name else "A friend"
end

local function show(slot: number, what: string, id: number?, x: number, y: number, z: number)
    local zombie = if id ~= nil and City.zombie_of ~= nil then City.zombie_of(id) else nil
    Calls.marks[slot] = { x = x, y = y, z = z, what = what, id = id, zombie = zombie, by = name_of(slot), slot = slot, till = Game.now + Calls.lasts }
    local player = you()
    if player ~= nil then
        Sounds.at("pop", player, 0.5)
    end
end

local function tell(what: string, id: number?, x: number, y: number, z: number)
    local text = string.format("ping %s%s %d %d %d", what, if id ~= nil then " " .. id else "", math.round(x * 100), math.round(y * 100), math.round(z * 100))
    Coop.tell(nil, text)
    Host.step("step: your " .. text)
end

function Calls.ping()
    local player = you()
    local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
    if player == nil or cx == nil or Game.now < next_ping then
        return
    end
    next_ping = Game.now + PING_REST
    local px, py, pz = Game.position(player)
    local wall = meets(player, cx, cy, cz, dx, dy, dz)
    local nearest, best = (wall or FARTHEST) + 1.5, nil :: any
    for _, z in Zombies.list do
        local x, y, height = Game.position(z.ped)
        if x ~= nil and not Game.dead(z.ped) and not z.hidden then
            local along, beside = off(cx, cy, cz, dx, dy, dz, x, y, height)
            if along > 0 and along < nearest and beside < BESIDE_ZOMBIE + along * FURTHER_OUT then
                nearest, best = along, { what = "z", id = City.number_of(z), zombie = z, x = x, y = y, z = height }
            end
        end
    end
    if best == nil then
        for _, l in Drops.lying do
            local p = l.pickup
            local along, beside = off(cx, cy, cz, dx, dy, dz, p.x, p.y, p.z)
            if along > 0 and along < nearest and beside < BESIDE_CAN + along * FURTHER_OUT then
                nearest, best = along, { what = "c", x = p.x, y = p.y, z = p.z }
            end
        end
    end
    if best == nil and wall ~= nil then
        best = { what = "s", x = cx + dx * wall, y = cy + dy * wall, z = cz + dz * wall }
    end
    if best == nil or px == nil then
        Notices.say("Nothing there to mark. Look at something closer")
        return
    end
    show(Coop.slot, best.what, best.id, best.x, best.y, best.z)
    if best.zombie ~= nil then
        Calls.marks[Coop.slot].zombie = best.zombie
    end
    tell(best.what, best.id, best.x, best.y, best.z)
end

-- What fits best comes first: whoever is down wants help, and whoever drives has a seat.
local function first_shout(): number
    local player = you()
    if player == nil or Game.dead(player) or Down.since ~= nil then
        return HELP
    end
    return if Game.in_vehicle(player) then GET_IN else HELP
end

function Calls.shout(n: number)
    if SHOUTS[n] == nil or Game.now < next_shout then
        return
    end
    next_shout = Game.now + SHOUT_REST
    Coop.tell(nil, "shout " .. n)
    Notices.say("You: " .. SHOUTS[n])
    Host.step("step: your shout " .. n)
end

-- The first one, or the next. `button`: what it was asked for with, for the line under it.
function Calls.pick(button: string)
    picked = if picked == nil then first_shout() else picked % #SHOUTS + 1
    says_at, picks_with = Game.now + PICKS_FOR, button
end

local function hears(slot: number, text: string)
    if slot == Coop.slot or Coop.friends[slot] == nil and StandIn.list[slot] == nil then
        return
    end
    local n = tonumber(string.match(text, "^shout (%d)$") or "")
    local what, id, x, y, z = string.match(text, "^ping ([zcs]) ?(%d*) (%-?%d+) (%-?%d+) (%-?%d+)$")
    if n == nil and what == nil or Game.now - (heard_at[slot] or -math.huge) < HEARD_REST then
        return
    end
    heard_at[slot] = Game.now
    if n ~= nil then
        if Calls.shouts and SHOUTS[n] ~= nil then
            Calls.said[slot] = { text = SHOUTS[n], till = Game.now + STAYS }
            Notices.say(name_of(slot) .. ": " .. SHOUTS[n])
            Host.step(string.format("step: slot %d shouts %d", slot, n))
        end
    elseif Calls.pings then
        show(slot, what, if what == "z" then tonumber(id) else nil, tonumber(x) :: number / 100, tonumber(y) :: number / 100, tonumber(z) :: number / 100)
        Host.step(string.format("step: slot %d marks %s %s", slot, what, id or ""))
    end
end
Coop.on("event", hears)

-- Only the host's game makes zombies, so only there it counts. What a friend's copy of one can take is told as it is.
local told_harder = 0
local function how_hard()
    local players = 1
    if Coop.state == "hosting" then
        for _ in Coop.friends do
            players += 1
        end
    end
    local more = if Calls.harder and Coop.state == "hosting" then math.max(0, players - Calls.from + 1) else 0
    Zombies.many, Zombies.tougher = 1 + more * Calls.many / 100, 1 + more * Calls.tougher / 100
    if more ~= told_harder then
        told_harder = more
        Host.step(string.format("step: %d players, so %.2f times the zombies with %.2f times the health", players, Zombies.many, Zombies.tougher))
        if more > 0 and Calls.many + Calls.tougher > 0 then
            Notices.say(string.format("%d of you now: more zombies, and tougher ones", players))
        end
    end
end

local signs: { { x: number, y: number, words: string, color: any } } = {}
local function look_at_marks(player: string)
    table.clear(signs)
    local px, py, pz = Game.position(player)
    for slot, m in Calls.marks do
        if m.zombie ~= nil then
            local x, y, z = Game.position(m.zombie.ped)
            if not Game.exists(m.zombie.ped) or Game.dead(m.zombie.ped) then
                m.till = 0.0
            elseif x ~= nil then
                m.x, m.y, m.z = x, y, z + 1.1
            end
        end
        if Game.now >= m.till then
            Calls.marks[slot] = nil
            continue
        end
        local sx, sy = Game.on_screen(m.x, m.y, m.z)
        if sx ~= nil and px ~= nil and kit ~= nil then
            table.insert(signs, { x = sx * kit.draw.width(), y = sy * 1080, words = string.format("%s: %s, %d m", m.by, NAMES[m.what], math.round(Game.distance(px, py, pz, m.x, m.y, m.z))), color = if m.what == "z" then Look.RED elseif m.what == "c" then Look.FRESH else Look.YELLOW })
        end
    end
    for slot, s in Calls.said do
        local body = StandIn.list[slot]
        if Game.now >= s.till or body == nil then
            Calls.said[slot] = nil
        elseif body.ped ~= nil and Game.exists(body.ped) then
            local x, y, z = Game.position(body.ped)
            local sx, sy = nil, 0.0
            if x ~= nil then
                sx, sy = Game.on_screen(x, y, z + 1.45)
            end
            if sx ~= nil and kit ~= nil then
                table.insert(signs, { x = sx * kit.draw.width(), y = sy * 1080 - 46, words = s.text, color = Look.YELLOW })
            end
        end
    end
end
Calls.signs = signs
if kit ~= nil then
    Stage.hud(function()
        if kit.busy() then
            return
        end
        for _, s in signs do
            kit.draw.rect(s.x - 8, s.y - 8, 16, 16, Look.INK)
            kit.draw.rect(s.x - 5, s.y - 5, 10, 10, s.color)
            local wide = kit.draw.measure(s.words, 24, "bold") + 20
            kit.draw.rect(s.x - wide / 2, s.y - 46, wide, 34, Look.INK) -- or it can't be read over sand
            kit.draw.text(s.words, s.x, s.y - 41, { size = 24, face = "bold", color = s.color, align = "center" })
        end
        if picked ~= nil then
            local wide = kit.draw.width() / 2
            kit.draw.rect(wide - 190, 846, 380, 66, Look.INK)
            kit.draw.text(SHOUTS[picked], wide, 854, { size = 30, face = "bold", color = Look.YELLOW, align = "center" })
            kit.draw.text(picks_with .. ": the next one", wide, 888, { size = 16, face = "bold", color = Look.CREAM, align = "center" })
        end
    end)
end

local function stop()
    table.clear(signs)
    table.clear(Calls.marks)
    table.clear(Calls.said)
    table.clear(heard_at)
    picked = nil
    how_hard()
end

local next_count = 0.0
Events.on("tick", function()
    if Game.now >= next_count then
        next_count = Game.now + 1.0
        how_hard()
    end
    if not Coop.is_on() then
        if picked ~= nil or next(Calls.marks) ~= nil then
            stop()
        end
        return
    end
    local player = you()
    if player == nil then
        return
    end
    local typing = kit ~= nil and kit.busy()
    if Calls.pings and not typing and Host.key_pressed(Calls.ping_key) then
        Calls.ping()
    end
    if Calls.shouts and not typing and Host.key_pressed(Calls.shout_key) then
        Calls.pick(Calls.shout_key)
    end
    if picked ~= nil and Game.now >= says_at then
        local n = picked
        picked = nil
        Calls.shout(n)
    end
    look_at_marks(player)
end)
Coop.on("over", stop)
Coop.on("left", function(slot: number)
    Calls.marks[slot], Calls.said[slot] = nil, nil
end)
Coop.on("bodies", function(options: any)
    Calls.pings, Calls.shouts, Calls.harder = options.pings ~= false, options.shouts ~= false, options.harder ~= false
    Calls.ping_key, Calls.shout_key = options.ping_key or Calls.ping_key, options.shout_key or Calls.shout_key
    Calls.lasts = tonumber(options.ping_lasts) or Calls.lasts
    Calls.from = tonumber(options.harder_from) or Calls.from
    Calls.many, Calls.tougher = tonumber(options.harder_many) or Calls.many, tonumber(options.harder_health) or Calls.tougher
    how_hard()
end)

return Calls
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
