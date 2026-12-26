-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-ons that only show or offer something in one file, because VISE takes 256 files at most.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["addons/about"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Who made this and where to find us, under Options, About. A game can't open a link, so they are short enough to type.

local Makers = require("@/makers")
local Settings = require("@/core/settings")

local LINES = {
    { "Made by", Makers },
    { "Discord", "discord.gg/hfgmspRxZB", "Tell us what broke and what you want next. Type it in your browser." },
    { "TikTok", "tiktok.com/@gtomod", "Our clips. Type it in your browser." },
    { "Version", require("@/version").number .. " (alpha 1.2)" },
    { "Zombie sounds", "khaosm0nst3r", "The growls, screams, bites and the heartbeat." },
}

for i, line in LINES do
    Settings.info({
        tab = "About",
        key = "about_" .. i,
        label = line[1],
        help = line[3] or "",
        has_help = true,
        text = function()
            return line[2]
        end,
    })
end
end

parts["addons/coughs"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: you can hear them. Whoever turns coughs, and zombies near you wheeze, more often as the air gets
-- to them. Only one at a time and with a rest in between, so a crowd does not turn into noise.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Zombies = require("@/core/zombies")

local LATE = 2.5 -- seconds; a cough that had to wait for others longer than this is left out
type Amount = { near: number, loud: number, cough_rest: number, rest: number, sooner: number, varies: number }
local OFF, SELDOM, OFTEN = "Off", "Now and then", "Often"
local AMOUNTS: { [string]: Amount } = { -- metres, how loud, and seconds: between coughs, between wheezes, less as the air gets to them
    [SELDOM] = { near = 12, loud = 0.45, cough_rest = 2.0, rest = 30, sooner = 10, varies = 15 },
    [OFTEN] = { near = 25, loud = 1, cough_rest = 1.2, rest = 7, sooner = 4, varies = 2 },
}
local FIRST_COUGH = 0.3 -- seconds after turning, along with the breath

Settings.choice({ tab = "Display", key = "breathing", label = "Coughs and wheezes", help = "What you hear from zombies near you.", default = SELDOM, options = { OFF, SELDOM, OFTEN } })
if Host.load("coughs") == false and Host.load("breathing") == nil then -- the switch it was before
    Settings.set("breathing", OFF)
end

local cfg = Rules.values
local cough_at: { [Zombies.Zombie]: number } = {}
local next_cough = 0.0
local next_wheeze = 0.0

Events.on("started", function()
    next_wheeze = 0
end)

Events.on("turned", function(z)
    cough_at[z] = Game.now + FIRST_COUGH
end)
Events.on("stirs", function(z)
    cough_at[z] = Game.now
end)
Events.on("died", function(z)
    cough_at[z] = nil
end)
Events.on("ended", function()
    table.clear(cough_at)
end)

-- One of those near you, and how spent it is, from 0 to 1.
local function somebody_near(within: number): (Zombies.Zombie?, number)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y, z = nil, 0.0, 0.0
    if Game.exists(player) then
        x, y, z = Game.position(player)
    end
    if x == nil then
        return nil, 0
    end
    local near = {}
    for _, zombie in Zombies.list do
        if Game.exists(zombie.ped) and not zombie.hidden then
            local zx, zy, zz = Game.position(zombie.ped)
            if zx ~= nil and Game.distance(x, y, z, zx, zy, zz) < within then
                table.insert(near, zombie)
            end
        end
    end
    if #near == 0 then
        return nil, 0
    end
    local one = near[math.random(#near)]
    return one, math.clamp(one.breathed / Zombies.lifespan(one), 0, 1)
end

Events.on("tick", function()
    local amount = AMOUNTS[cfg.breathing]
    if amount == nil then
        return
    end
    for z, at in cough_at do
        if Game.now >= at and Game.now >= next_cough then
            cough_at[z] = nil
            if not z.hidden and Game.now - at < LATE then
                next_cough = Game.now + amount.cough_rest
                Sounds.at("cough.wav", z.ped, amount.loud)
                break
            end
        end
    end
    if #Zombies.list > 0 and Game.now >= next_wheeze then
        local z, spent = somebody_near(amount.near)
        next_wheeze = Game.now + amount.rest - amount.sooner * spent + math.random() * amount.varies
        if z ~= nil then
            Sounds.at(if spent > 0.6 and math.random() < 0.5 then "cough.wav" else "wheeze.wav", z.ped, amount.loud)
        end
    end
end)

return true
end

parts["addons/finder"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: an arrow toward the nearest zombie while none is in view, so that nobody runs around looking for the last
-- one. Only in modes that say so with `finder = true`: in some of the others, finding them is the game.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Stage = require("@/ui/stage")
local Zombies = require("@/core/zombies")

local EVERY = 0.2 -- seconds between two looks around
local IN_VIEW, IN_VIEW_WITHIN = 0.6, 60.0 -- radians to each side of where the camera looks, and metres
local ACROSS, DOWN = 0.42, 330.0 -- how far from the middle the arrow sits: a share of the width, and units
local SIZE = 46.0
local PURPLE = { 150, 70, 200 }

Settings.switch({ tab = "Display", key = "show_finder", label = "Arrow to the nearest zombie", help = "Only when you can't see any. In Outbreak, Rounds and at bus stops.", default = true })

local cfg = Rules.values
local kit = Host.screens
local toward: { angle: number, far: number }? = nil
local next_look = 0.0

local function look(): { angle: number, far: number }?
    local mode = Outbreak.mode :: any
    if not cfg.show_finder or Outbreak.phase ~= "active" or mode == nil or not mode.finder then
        return nil
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return nil
    end
    local px, py = Game.position(player)
    local _, _, turn = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2) -- radians in this game
    if turn == nil then
        return nil
    end
    local nearest = nil
    for _, z in Zombies.list do
        if z.hidden or not Game.exists(z.ped) then
            continue
        end
        local x, y = Game.position(z.ped)
        local dx, dy = x - px, y - py
        local far = math.sqrt(dx * dx + dy * dy)
        local ahead = dy * math.cos(turn) - dx * math.sin(turn)
        local right = dx * math.cos(turn) + dy * math.sin(turn)
        local angle = math.atan2(right, ahead)
        if math.abs(angle) < IN_VIEW and far < IN_VIEW_WITHIN then
            return nil
        end
        if nearest == nil or far < nearest.far then
            nearest = { angle = angle, far = far }
        end
    end
    return nearest
end

Events.on("tick", function()
    if Game.now >= next_look or next_look > Game.now + EVERY then
        next_look = Game.now + EVERY
        toward = look()
    end
end)

if kit ~= nil then
    Stage.hud(function()
        if toward == nil or Outbreak.phase ~= "active" or kit.busy() then
            return
        end
        local width = kit.draw.width()
        local right, up = math.sin(toward.angle), math.cos(toward.angle)
        local x, y = width / 2 + right * width * ACROSS, 540 - up * DOWN
        local heading = math.deg(math.atan2(-up, right))
        local back = SIZE + 12
        kit.draw.shape("circle", x - back / 2, y - back / 2, back, back, Look.CREAM)
        kit.draw.shape("arrow", x - SIZE / 2, y - SIZE / 2, SIZE, SIZE, PURPLE, heading)
        kit.draw.text(string.format("%d m", toward.far), x, y + back / 2 + 2, { size = 20, face = "bold", color = Look.CREAM, align = "center" })
    end)
end

return true
end

parts["addons/god_mode_note"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: a message, once per game, and a line in the log when bites do not take any health from you, because of god mode in a trainer, say. How
-- hard a mode felt then says nothing about its difficulty.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Settings = require("@/core/settings")

local LOOK_AFTER = 0.3 -- seconds: long enough for the bite to count, too short to heal
local SURE_AFTER = 4 -- bites without any harm

local MOST = 0.8 -- of all bites

local before: number? = nil
local look_at = 0.0
local bites, harmless = 0, 0
local said = false
local shown = false -- since the game started

Settings.switch({ tab = "Display", key = "god_notice", label = "Say when god mode is on", help = "Once per game, when bites take no health from you.", default = true })

local function health(player: string): number
    return Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player) or 0
end

Events.on("started", function()
    before, bites, harmless, said = nil, 0, 0, false
end)

Events.on("bites_you", function(_, player)
    if before == nil and Game.exists(player) then
        before = health(player)
        look_at = Game.now + LOOK_AFTER
    end
end)

Events.on("tick", function()
    if before == nil or Game.now < look_at then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) then
        bites += 1
        if health(player) >= before then
            harmless += 1
        end
    end
    before = nil
    if harmless >= SURE_AFTER and harmless >= bites * MOST and not said then
        said = true
        Host.log(string.format("%d bites took no health from the player: god mode, or armor", harmless))
        if Settings.values.god_notice and not shown then
            shown = true
            Notices.say("Zombies can't hurt you. Is god mode on?")
        end
    end
end)

Events.on("ended", function()
    if bites > 0 then
        Host.log(string.format("the player was bitten %d times, %d of them without losing health", bites, harmless))
    end
end)

return true
end

parts["addons/home"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: at a home, one key opens a list that takes you to the other Vice City, where the zombies are winning. It is the
-- same map: Free Roam without a winner, with land of its own; see modes/free_roam.luau. At any home you can go back.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Stage = require("@/ui/stage")
local UseKey = require("@/core/joined_2")("core/use_key")

local MODE = "Free Roam"
local LOOK_EVERY = 0.5
local LEAVES = 10.0 -- metres further out before a home is left, so that it does not flicker
local FADE = 0.7 -- seconds to black; it stays so for a moment and comes back as fast
local BLACK = 0.5
local TRAVEL = FADE * 2 + BLACK
-- Where they live, by day or by night. The places of their doors, a few metres off at most.
local HOMES = {
    { name = "Jason's house", x = -2350.0, y = -5536.6 },
    { name = "The motel in Port Gellhorn", x = -5362.8, y = 3483.1 },
    { name = "The Bayside apartment", x = -466.6, y = 1231.9 },
    { name = "Pegassi Residences", x = -28.6, y = -939.3 },
    { name = "The Watson Bay safehouse", x = -4582.7, y = -2945.8 },
}

Settings.switch({ tab = "Free Roam", key = "home_door", label = "Other city from home", help = "At a home, the Do it key takes you to a Vice City full of zombies, and back.", default = true })
Settings.number({ tab = "Free Roam", key = "home_reach", label = "How close to home", help = "How far from its door you can do that.", unit = " m", default = 25, min = 5, max = 100, step = 5, presets = { 10, 25, 50, 100 } })
Settings.switch({ tab = "Free Roam", key = "home_mark", label = "Closest home on the map", help = "While you are in the other Vice City.", default = true })
Settings.switch({ tab = "Free Roam", key = "home_fade", label = "Fade to black", help = "On the way to the other Vice City and back.", default = true })

local cfg = Settings.values
local kit = Host.screens
local marks = Host.new_map_marks()

type Place = { name: string, x: number, y: number }

local Home = {}

local at: Place? = nil
local marked: Place?, mark = nil :: Place?, nil :: number?
local next_look = 0.0
local travels: number? = nil -- seconds since you set off
local arrive: (() -> ())? = nil

function Home.is_other(): boolean
    local roam = Outbreak.called(MODE)
    return roam ~= nil and roam.other == true and Outbreak.phase ~= "off"
end

local function travel(there: () -> ())
    if travels ~= nil then
        return
    end
    if kit ~= nil and cfg.home_fade then
        travels, arrive = 0.0, there
    else
        there()
    end
end

function Home.go()
    travel(function()
        local roam = Outbreak.called(MODE)
        if roam == nil then
            Notices.say("Free Roam did not load. See vise.log")
            return
        end
        Host.log("home: off to the other Vice City")
        roam.to_other = true
        Outbreak.play(MODE)
    end)
end

function Home.back()
    travel(function()
        if Home.is_other() then
            Outbreak.finish("You are home again. The other Vice City is still there")
        end
    end)
end

local function closest(x: number, y: number): (Place, number)
    local best, least = HOMES[1], math.huge
    for _, home in HOMES do
        local away = math.sqrt((home.x - x) ^ 2 + (home.y - y) ^ 2)
        if away < least then
            best, least = home, away
        end
    end
    return best, least
end

local function unmark()
    if mark ~= nil then
        marks:remove_blip(mark)
    end
    marked, mark = nil, nil
end

local function look()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not cfg.home_door or not Game.exists(player) then
        at = nil
        unmark()
        return
    end
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local home, away = closest(x, y)
    local was = at
    at = if away <= cfg.home_reach + (if was == home then LEAVES else 0) then home else nil
    local other = Home.is_other()
    if at ~= nil and was ~= at then
        if other then
            Notices.say(string.format("%s. Press %s to go back to your own Vice City", home.name, UseKey.name()))
        elseif Outbreak.phase == "off" then
            Notices.say(string.format("%s. Press %s for the other Vice City", home.name, UseKey.name()))
        end
    end
    if not other or not cfg.home_mark or at ~= nil then
        unmark()
    elseif marked ~= home then
        unmark()
        marked = home
        mark = marks:add_coord_blip(home.x, home.y, z, { color = Host.MARK_WHITE, scale = 1.1 })
    end
end

local function ask()
    local other = Home.is_other()
    local items = if other
        then { { name = "Go back to your own Vice City", help = "The zombies there keep what they hold until you return.", run = Home.back } }
        else { { name = "Go to the other Vice City", help = "The same streets, but the zombies are winning. Come back to any home to leave.", run = Home.go } }
    table.insert(items, { name = "Stay here", help = "Nothing happens.", run = function() end })
    local open = Shop.open({
        title = "Home",
        fresh = true,
        items = items,
        price = function()
            return ""
        end,
        buy = function(item)
            Shop.close()
            item.run()
            return item.help
        end,
    })
    if not open then
        items[1].run() -- no lists in this VISE
    end
end

Events.on("tick", function(dt)
    marks:tick()
    if travels ~= nil then
        travels += dt
        if arrive ~= nil and travels >= FADE + BLACK / 2 then
            local there = arrive
            arrive = nil
            there()
        end
        if travels ~= nil and travels >= TRAVEL then
            travels = nil
        end
        return
    end
    if Game.now >= next_look then
        next_look = Game.now + LOOK_EVERY
        look()
    end
    -- Another mode may have a use for the same key.
    if at ~= nil and (Outbreak.phase == "off" or Home.is_other()) and UseKey.pressed() then
        ask()
    end
end)

if kit ~= nil then
    Stage.hud(function()
        if travels ~= nil then
            local dark = math.clamp(math.min(travels, TRAVEL - travels) / FADE, 0, 1)
            kit.draw.rect(0, 0, kit.draw.width(), 1080, { Look.INK[1], Look.INK[2], Look.INK[3], dark })
        end
    end)
end

Events.on("unload", function()
    marks:cleanup()
end)

return Home
end

parts["addons/hospital_bill"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: when a game of ours kills you, the hospital still sends its bill, out of the money of your story. This gives
-- back what went missing between your last moments and the time you are up again, once, and never more than that.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/settings")

local PLACES = { { name = "wallet", key = 0x96F2DE61 }, { name = "bank", key = 0x545AA73A } }
local LOOK_EVERY = 1.0
local WAITS = 8.0 -- seconds the bill may take, once you are up again
local MOST = 20000 -- dollars; more than that is no hospital bill

Settings.switch({ tab = "Zombies", key = "hospital_bill", label = "Pay your hospital bill", help = "When you die in one of our games, you get back what the hospital takes.", default = true })

local had: { [string]: number } = {} -- while you were alive
local next_look = 0.0
local down, up_at = false, nil :: number?
local loaded: number? = nil -- which save it is; another one has money of its own

-- How much is there after adding `more`, or nil when the game does not say.
local function money(key: number, more: number): number?
    local there = Game.call("VISE::_ADD_CASH", "u32,i64->i64", key, more)
    return if type(there) == "number" and there >= 0 then there else nil
end

local function look()
    table.clear(had)
    loaded = Host.save_number()
    for _, place in PLACES do
        had[place.name] = money(place.key, 0) :: any
    end
end

-- The bank gets it through the game's own way of paying in. Changing the number there makes the game refuse to pay in or
-- out until the next load.
local function pay(place: any, amount: number): boolean
    if place.name ~= "bank" then
        return money(place.key, amount) ~= nil
    elseif not Host.has_native("VISE::_BANK_CREDIT") then
        Host.log("hospital: this VISE cannot pay into the bank")
        return false
    end
    local paid = Game.call("VISE::_BANK_CREDIT", "i64->i64", amount)
    return type(paid) == "number" and paid >= amount
end

local function give_back(): boolean
    local paid = 0
    for _, place in PLACES do
        local before, now = had[place.name], money(place.key, 0)
        if before ~= nil and now ~= nil and now < before and before - now <= MOST then
            if pay(place, before - now) then
                paid += before - now
                Host.log(string.format("hospital: $%d back in the %s", before - now, place.name))
            end
        end
    end
    if paid > 0 then
        Notices.say(string.format("The hospital took $%d. You got it back", paid))
    end
    return paid > 0
end

Events.on("tick", function()
    if Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    if not down and Outbreak.phase ~= "active" then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    if next(had) ~= nil and Host.save_number() ~= loaded then
        down, up_at = false, nil
        table.clear(had)
        return
    end
    if Game.dead(player) then
        if not down and next(had) ~= nil then
            down = Settings.values.hospital_bill
        end
        up_at = nil
    elseif not down then
        if Settings.values.hospital_bill then
            look()
        end
    else
        up_at = up_at or Game.now
        if give_back() or Game.now - (up_at :: number) > WAITS then
            down, up_at = false, nil
            table.clear(had)
        end
    end
end)

-- Dead or not is looked at once a second, and dying ends most games at once.
Events.on("ended", function()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if next(had) ~= nil and Settings.values.hospital_bill and Game.exists(player) and Game.dead(player) then
        down = true
    elseif not down then
        table.clear(had)
    end
end)

return true
end

parts["addons/loaded_message"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: slides in once you can play, to show that the mod has loaded and which keys it uses.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Makers = require("@/makers")
local Notices = require("@/ui/notices")
local Settings = require("@/core/settings")
local Stage = require("@/ui/stage")

local WAIT = 1.0 -- seconds between the game being ready and the message
local STAY = 10.0
local SLIDE = 0.35
local W, H = 640, 226
local LEFT, SECOND = 226, 426 -- where the words start, and the second key

Settings.switch({ tab = "Display", key = "show_loaded", label = "Show a message on loading", help = "Tells you the mod is running, and its keys.", default = true })

local kit = Host.screens
local shown_for = -WAIT
local done = not Settings.values.show_loaded

local function playing(): boolean
    return Game.exists(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        and Game.call("DLC::GET_IS_LOADING_SCREEN_ACTIVE", "->b") ~= true
        and Game.call("CAMERA::IS_SCREEN_FADED_OUT", "->b") ~= true
end

local function keys(): (string, string)
    return Settings.values.start_key .. "  start", (Settings.values.panel_key or "VISE Menu") .. "  settings"
end

local function draw()
    local draw = kit.draw
    -- In from the right edge, and out the same way.
    local out = 1 - math.clamp(math.min(shown_for, STAY - shown_for) / SLIDE, 0, 1)
    local x, y = draw.width() - W - 20 + out * out * (W + 20), 30
    local card = draw.picture("@/assets/loaded.png")
    if card ~= nil then
        draw.image(card, x, y, W, H)
    else
        draw.rect(x + 10, y + 48, 612, 162, Look.INK)
        draw.rect(x + 16, y + 54, 600, 150, Look.YELLOW)
        draw.text("Grand Theft Oxygen", x + LEFT, y + 66, { size = 34, face = "heavy", color = Look.INK })
    end
    local outbreak, settings = keys()
    draw.text(string.format("Alpha 1.2, version %d", require("@/version").number), x + LEFT, y + 109, { size = 23, face = "bold", color = Look.INK })
    draw.text("(by " .. Makers .. ")", x + LEFT, y + 137, { size = 17, face = "bold", color = Look.INK })
    draw.text(outbreak, x + LEFT, y + 169, { size = 24, face = "heavy", color = Look.INK })
    draw.text(settings, x + SECOND, y + 169, { size = 24, face = "heavy", color = Look.INK })
end

Events.on("started", function() -- the keys are known by now
    done = true
end)

Events.on("tick", function(dt)
    if done or (shown_for < 0 and not playing()) then
        return
    end
    shown_for += dt
    if shown_for >= 0 and kit == nil then
        local outbreak, settings = keys()
        Notices.say("Loaded. " .. outbreak .. ", " .. settings)
        done = true
    elseif shown_for >= STAY then
        done = true
    end
end)

if kit ~= nil then
    Stage.hud(function()
        if not done and shown_for >= 0 and not kit.busy() then
            draw()
        end
    end)
end

return true
end

parts["addons/map_marks"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: red marks on the minimap, larger for evolved zombies.

local Host = require("@/host")
local Events = require("@/core/events")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local OURS = "Our own"
Settings.choice({ tab = "Display", key = "map_colors", label = "Colors of the marks", help = "Ours are red, yellow, white and pink. Try the game's if ours look wrong. For new marks.", default = OURS, options = { OURS, "The game's" } })
local function pick_colors()
    Host.own_colors = Settings.values.map_colors == OURS
end
Settings.on_change("map_colors", pick_colors)
pick_colors()

-- The game has these colors for circles and takes no others. Others, such as blip_style_cop, _enemy and _heat_vehicle, show nothing.
local PINK = "Pink"
local CIRCLES = {
    [PINK] = Host.CIRCLE,
    ["Light blue"] = "blip_style_waypoint",
    ["Pale"] = "blip_style_activity",
}
Settings.choice({ tab = "Display", key = "circle_color", label = "Circles on the map", help = "For the outbreak, your land and places to look for. For new circles.", default = PINK, options = { PINK, "Light blue", "Pale" } })
local function pick_circles()
    Host.circle_style = CIRCLES[Settings.values.circle_color] or Host.CIRCLE
    Host.log("map: circles are " .. Host.circle_style)
end
Settings.on_change("circle_color", pick_circles)
pick_circles()
Settings.switch({ tab = "Display", key = "show_blips", label = "Show zombies on the map", help = "Red marks on the minimap.", default = true })
local DOTS = "Dots"
Settings.choice({ tab = "Display", key = "zombie_marks", label = "Zombies are", help = "The kind of mark. Pick the one you see best.", default = DOTS, options = { DOTS, "Pins" } })
-- The game's own dark red, with its small picture for people.
local RED, PERSON = Host.hash("blip_style_heat_vehicle"), Host.hash("blip_npc")

local blips = Host.new_map_marks()
local marks: { [Zombies.Zombie]: number } = {}

local made, missing = 0, 0 -- in this game, for the log

local function mark(z: Zombies.Zombie)
    if Rules.values.show_blips and not z.hidden and marks[z] == nil then
        local dots = Settings.values.zombie_marks == DOTS
        marks[z] = blips:add_entity_blip(z.ped, {
            color = if dots then nil else Host.MARK_RED,
            style = if dots then RED else nil,
            sprite = if dots then PERSON else nil,
            scale = if z.evolved then 1.2 else 0.7,
        })
        if marks[z] ~= nil then
            made += 1
        else
            missing += 1
        end
    end
end

local function unmark(z: Zombies.Zombie)
    if marks[z] ~= nil then
        blips:remove_blip(marks[z])
        marks[z] = nil
    end
end

Events.on("body_ready", mark)
Events.on("body_gone", unmark)
Events.on("hides", unmark)
Events.on("shows", mark)
Events.on("tick", function()
    blips:tick()
end)
Events.on("started", function()
    made, missing = 0, 0
end)
Events.on("ended", function()
    if made + missing > 0 then
        Host.log(string.format("map: %d zombies had a mark, %d times the game made none", made, missing))
    end
end)
Events.on("unload", function()
    blips:cleanup()
end)
local function redo()
    for _, z in Zombies.list do
        if Rules.values.show_blips then
            mark(z)
        else
            unmark(z)
        end
    end
end
Settings.on_change("show_blips", redo)
Settings.on_change("zombie_marks", function()
    for _, z in Zombies.list do
        unmark(z)
    end
    redo()
end)
Rules.on_change(redo)

return true
end

parts["addons/missing_note"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: says once per session that the Gruesome look cannot show, when the skins for it are not in the game. Without
-- them those zombies look like anybody else, and it seems as if the look does nothing.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Kinds = require("@/core/kinds")
local Notices = require("@/ui/notices")

local AFTER = 8.0 -- seconds; the start has a message of its own

local at: number? = nil
local told = false

Events.on("started", function()
    if not told and Kinds.gruesome() then
        at = Game.now + AFTER
    end
end)

Events.on("ended", function()
    at = nil
end)

Events.on("tick", function()
    if at == nil or Game.now < at then
        return
    end
    at = nil
    told = true
    local missing = Kinds.missing()
    if missing ~= nil then
        Notices.say(missing .. ". The All-In-One download adds them")
    end
end)
end

parts["addons/phone"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: an app on the phone that starts a mode or ends it. Everything else stays in our own settings, and
-- one line of it opens those. It is on the screen of the phone (phone_screen.luau). Where that does not work, or when it
-- is switched off, our own list opens. That one waits until the phone is put away, because both read the same keys.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Home = require("@/core/joined_extras")("addons/home")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Screen = require("@/core/joined_extras")("addons/phone_screen")
local Settings = require("@/core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local modes = require("@/modes")

-- VISE tells when the app is opened, but in the game it never did on foot. So these count too while it is the one picked.
-- E is not one of them: on the phone it goes to the next app.
local OPENS = { "RETURN", "SPACE", "MOUSE1" }
local AGAIN_EVERY = 10.0 -- seconds between tries to put it on the phone
local TRIES = 5
local FIRST = 6 -- modes on the first page of the list; all of them on one would not fit
local PAGES = { "Modes", "More modes" }
local DEAF = 1.0 -- seconds after our list has closed; what you pressed in it may have opened the app again

Settings.switch({ tab = "Keys", key = "phone_app", label = "App on the phone", help = "Pick a mode and start it from your phone.", default = true })
Settings.switch({ tab = "Keys", key = "phone_screen", label = "The app is on the phone's screen", help = "Off: a list opens beside it once you put the phone away.", default = true })

local cfg = Settings.values

local id: number? = nil
local tries, next_try = 0, 0.0
local wanted = false -- the app was opened, and its list still has to come
local deaf_until = 0.0

local function filled(about: string): string
    return (string.gsub(about, "{([%w_]+)}", function(key)
        return tostring(cfg[key])
    end))
end

local function all_items(): { any }
    local items: { any } = {}
    local n = 0
    if Outbreak.phase ~= "off" and Outbreak.mode ~= nil then
        table.insert(items, { group = PAGES[1], name = "End " .. (if Home.is_other() then "your trip" else Outbreak.mode.name), row = if Home.is_other() then "Go back home" else "End this game", help = "Every zombie drops.", run = if Home.is_other() then Home.back else Outbreak.toggle })
    end
    for _, mode in modes :: any do
        if mode.name ~= "Testing" then
            n += 1
            table.insert(items, {
                group = if n <= FIRST then PAGES[1] else PAGES[2],
                name = mode.name,
                help = filled(mode.about),
                run = function()
                    Outbreak.play(mode.name)
                end,
            })
            if n == FIRST then -- on the page that comes up first, so that nobody has to look for it
                table.insert(items, { group = PAGES[1], name = "All settings", help = "Opens the full menu of the mod.", run = function()
                    Events.fire("open_settings")
                end })
            end
        end
    end
    if not Home.is_other() then
        table.insert(items, { group = PAGES[2], name = "The other Vice City", help = "Free Roam where much of the city is already theirs, and nobody wins.", run = Home.go })
    end
    return items
end

-- While something is on, only what ends it, so that nobody starts a second game by mistake.
local function on_the_phone(): boolean
    local rows, last = {}, nil
    local items = all_items()
    local ends = items[1] ~= nil and items[1].row ~= nil
    for i, item in items do
        local row = { name = item.row or item.name, run = item.run }
        if item.name == "All settings" then
            last = row -- at the end, as on any phone
            row.run = function()
                Notices.say("Put your phone away, then the settings open")
                item.run()
            end
        elseif i == 1 or not ends then
            table.insert(rows, row)
        end
    end
    table.insert(rows, last)
    return id ~= nil and Screen.open(id, rows)
end

local function show()
    local items = all_items()
    local open = Shop.open({
        title = "Grand Theft Oxygen",
        fresh = true,
        items = items,
        price = function()
            return ""
        end,
        buy = function(item)
            Shop.close()
            item.run()
            return item.help
        end,
    })
    if not open then
        Notices.say("This VISE cannot show the list")
    end
end

local function pressed(): boolean
    if Host.screens ~= nil and Host.screens.busy() then
        return false
    end
    for _, key in OPENS do
        if Host.key_pressed(key) then
            return true
        end
    end
    return Host.button_pressed("A")
end

local function put_on_phone()
    if tries >= TRIES or Game.now < next_try or not Game.exists(Game.call("PLAYER::PLAYER_PED_ID", "->h")) then
        return
    end
    tries, next_try = tries + 1, Game.now + AGAIN_EVERY
    local new, why = Host.phone_app("gto_modes", "GTO", "@/assets/phone.png")
    id = new
    if new ~= nil then
        Host.log("phone: our app is on it the next time it comes out")
    elseif tries == 1 or tries == TRIES then
        Host.log("phone: no app: " .. tostring(why))
    end
end

local function take_off()
    if id ~= nil then
        Host.remove_phone_app(id)
        id = nil
    end
    tries, next_try, wanted = 0, 0.0, false
    Screen.close()
end

Events.on("tick", function()
    if not cfg.phone_app then
        take_off()
        return
    elseif id == nil then
        put_on_phone()
        return
    end
    local opened = Host.phone_app_opened(id)
    Screen.tick()
    if not opened and not wanted and not Screen.is_open() and Host.phone_app_picked(id) and pressed() then
        opened = true
        Host.log("phone: opened by the key")
    end
    if Shop.is_open() or Screen.is_open() then
        deaf_until = Game.now + DEAF
    elseif opened and Game.now >= deaf_until and not wanted then
        Host.log("phone: our app was opened")
        if cfg.phone_screen and Host.phone_is_out() and on_the_phone() then
            return
        end
        wanted = true
        Screen.hush()
        if Host.phone_is_out() then
            Notices.say("Put your phone away to pick a mode")
        end
    end
    if wanted and not Host.phone_is_out() and (Host.screens == nil or not Host.screens.busy()) then
        wanted = false
        show()
    end
end)

Events.on("unload", take_off)

return true
end

parts["addons/phone_page"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A page of ours on the real screen of the phone, painted by the phone itself, with the light and the dirt of its glass.
-- The phone takes it as its wallpaper, and the plugin of the mod (plugins/gto-phone.asi, source in native/) takes the
-- icons and the reminders off it while it is up, and puts everything back afterwards. Without the plugin, or in another
-- version of the game, phone_screen.luau draws over the glass instead.
--
-- A page is a picture for every line that can be the picked one: assets/phone/<page>_<line>.png, made from
-- art/phone_pages.html. Its lines are here and there, in the same order.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")

local TELL, SAYS = "gto.phone", "gto.phone.says"
local MODES = { "Outbreak", "Rounds", "Swarm", "Play as the zombie", "Scavenger hunt", "Last Breath", "Escort", "Clean-Up Crew", "Safehouse", "Last Bus Out", "Free Roam", "The other Vice City", "All settings" }
local PAGES: { [string]: { string } } = {
    modes = MODES,
    game = { "End this game", "All settings" },
    trip = { "Go back home", "All settings" },
}
local ICONS, REMINDERS, NAME, KEYS = 1, 2, 4, 8 -- what comes off the home screen; with its keys on, Space opens the app you had picked there
local ASK_EVERY, ASKS = 3.0, 5 -- seconds between questions to the plugin
local AGAIN_EVERY = 0.5 -- seconds; the phone may bring a reminder back while our page is up
local ANSWERS_WITHIN = 1.5
local DROP_AFTER, DROP_TRIES = 1.0, 10 -- seconds after the page is gone, and how often to try

local Page = {}

local ready = false
local asks, next_ask = 0, 0.0
local pictures: { [string]: string } = {}
local up: string? = nil -- the picture that is on
local next_show, waits_since = 0.0, nil :: number?
local failed = false
local drop_at, drops = math.huge, 0

local function tell(what: string)
    Host.tell_plugin(TELL, what)
end

local function send(key: string)
    tell(string.format("show %s %d", key, ICONS + REMINDERS + NAME + KEYS))
    next_show = Game.now + AGAIN_EVERY
    waits_since = waits_since or Game.now
end

local function fail(why: string)
    failed, ready, waits_since = true, false, nil
    Host.log("phone page: " .. why .. ". The app is drawn over the glass instead")
end

Host.on_plugin(SAYS, function(text: string)
    if text == "ready 1" then
        ready = true
        Host.log("phone page: the plugin is there, our page goes on the phone's own screen")
    elseif text == "ready 0" then
        ready, asks = false, ASKS
        Host.log("phone page: the plugin does not fit this game. The app is drawn over the glass instead")
    elseif string.sub(text, 1, 6) == "shown " then
        waits_since = nil
    elseif string.sub(text, 1, 3) == "no " and up ~= nil then
        fail("the phone would not take it (" .. text .. ")")
        if text == "no error" then
            asks = ASKS -- the plugin has had enough for this time
        end
    end
end)

-- The page these lines are on, and what each does in its order. Nil when one of them is on no page.
function Page.fit(rows: { any }): (string?, { any })
    local name = if rows[1] == nil then nil elseif rows[1].name == "End this game" then "game" elseif rows[1].name == "Go back home" then "trip" else "modes"
    local out = {}
    for _, wanted in PAGES[name or ""] or {} do
        for _, row in rows do
            if row.name == wanted then
                table.insert(out, row)
                break
            end
        end
    end
    if name == nil or #out ~= #PAGES[name] or (name == "modes" and #rows ~= #MODES) then
        return nil, {}
    end
    return name, out
end

function Page.ready(): boolean
    return ready
end

-- Puts a page on the phone with this line picked. False when it cannot.
function Page.show(name: string, line: number): boolean
    if not ready then
        return false
    end
    local file = string.format("%s_%d", name, line)
    local key = pictures[file]
    if key == nil then
        key = Host.load_picture("@/assets/phone/" .. file .. ".png")
        if key == nil then
            fail("no picture " .. file)
            return false
        end
        pictures[file] = key
    end
    up, failed, drop_at = key, false, math.huge
    send(key)
    return true
end

-- Whether it is up, and stayed so.
function Page.stands(): boolean
    return up ~= nil and not failed
end

function Page.hide()
    if up ~= nil then
        up, waits_since = nil, nil
        tell("back")
        drop_at, drops = Game.now + DROP_AFTER, 0
    end
end

-- Every frame while the app is on the phone at all.
function Page.tick()
    if not ready and asks < ASKS and Game.now >= next_ask then
        asks, next_ask = asks + 1, Game.now + ASK_EVERY
        tell("hello")
    end
    if up ~= nil and not failed then
        if waits_since ~= nil and Game.now - waits_since > ANSWERS_WITHIN then
            fail("the plugin does not answer")
        elseif Game.now >= next_show then
            send(up)
        end
    elseif Game.now >= drop_at then -- the pictures are big, and there is room for 64 of all mods together
        for file, key in pictures do
            if Host.drop_picture(key) then
                pictures[file] = nil
            end
        end
        drops += 1
        drop_at = if next(pictures) == nil or drops >= DROP_TRIES then math.huge else Game.now + DROP_AFTER
    end
end

Events.on("unload", Page.hide)

return Page
end

parts["addons/phone_screen"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The app on the phone: which line is picked, and the keys. The phone paints it itself (phone_page.luau). Where that does
-- not work, or when it is switched off, this looks where the phone in your hand is on the screen, and lays a picture over
-- its glass in narrow strips that lean and shrink with it.
--
-- The words of that picture are in assets/phone_screen.png, made from art/phone_screen.html. A row that is not in there is left out: add
-- it to both lists.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Page = require("@/core/joined_extras")("addons/phone_page")
local Settings = require("@/core/settings")
local Stage = require("@/ui/stage")

local ROWS = { "Outbreak", "Rounds", "Swarm", "Play as the zombie", "Scavenger hunt", "Last Breath", "Escort", "Clean-Up Crew", "Safehouse", "Last Bus Out", "Free Roam", "The other Vice City", "All settings", "End this game", "Go back home" }
local EMPTY = 16 -- the row without words
local PICTURE = "@/assets/phone_screen.png"
local WIDE, HIGH = 864, 1224 -- of the picture, in the measure its rows are made in
local HEAD, ROW, FOOT = 156, 62, 116 -- how high the pieces are, in the same measure
local HEAD_AT, FOOT_AT = 992, 992 -- how far down in the picture
local SHOWN = 8 -- rows at once
local TALL = HEAD + SHOWN * ROW + FOOT
-- Where the head and the foot are cut in two: above their words. A cut through words shows when the phone leans.
local HEAD_CUT, FOOT_CUT = 62, 44
local STEP, PIECES = 1.5, 22 -- how much lower the next piece may be, and how many one strip may have
local STRIPS = 12 -- two for the head, two for the foot, and the rows
local MOST = 370 -- the game leaves out what comes after 400 sprites in a frame, and other mods draw too
local SPRITE = "GRAPHICS::_DRAW_SCRIPT_SPRITE_WITH_UV"
local SIDE, TOP, BOTTOM = 0.04, 0.07, 0.1 -- how much of the phone is around its glass
local MESSAGES = 0xC44A10D7 -- where the phone's own screens get theirs
local HUSH = 0.3 -- seconds after a press in which the phone does not hear of it
local REST = 0.2 -- seconds between two steps, because one press can arrive twice
local LOST = 0.6 -- seconds without seeing the phone, and the app closes

type Row = { name: string, run: () -> () }
type Point = { x: number, y: number }
type Glass = { tl: Point, tr: Point, bl: Point, br: Point }

Settings.switch({ tab = "Keys", key = "phone_real", label = "The phone shows it itself", help = "Off: it is drawn over the glass.", default = true })

local cfg = Settings.values
local kit = Host.screens
local Screen = {}

local open = false
local page: string? = nil -- the one the phone shows itself; without it we draw
local page_at = 0
local rows: { Row } = {}
local at, first = 1, 1
local glass: Glass? = nil
local seen_at, hush_until, rest_until = 0.0, 0.0, 0.0
local sizes: { [string]: { number } } = {}
local told = ""
local claimed: number? = nil
local others = 0 -- how many pieces everything else of the mod drew a frame ago
local let_go = false -- the key that opened the app has come up again. Before that, nothing counts

local function tell(what: string)
    if what ~= told then
        told = what
        Host.log("phone screen: " .. what)
    end
end

-- The phone in the player's hand, and its smallest and largest corner.
local function phone(player: string): (string?, { number }?)
    local held = Game.call("ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND", "h->h", player)
    if not Game.exists(held) then
        return nil, nil
    end
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", held)
    if model == nil or model ~= Game.call("MOBILE::_GET_MOBILE_PHONE_MODEL_FOR_PED", "h->u64", player) then
        return nil, nil
    end
    local size = sizes[model]
    if size == nil then
        local low, high = buffer.create(16), buffer.create(16)
        Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, low, high)
        size = {}
        for i = 0, 2 do
            size[i + 1], size[i + 4] = buffer.readf32(low, i * 4), buffer.readf32(high, i * 4)
        end
        sizes[model] = size
        Host.log(string.format("phone screen: the phone is %.3f by %.3f by %.3f", size[4] - size[1], size[5] - size[2], size[6] - size[3]))
    end
    return held, size
end

-- Which of the three ways of the phone is its thickness, which its width and which its height.
local function ways(size: { number }): (number, number, number)
    local order = { 1, 2, 3 }
    table.sort(order, function(a, b)
        return size[a + 3] - size[a] < size[b + 3] - size[b]
    end)
    return order[1], order[2], order[3]
end

-- Where the glass is on the screen, each corner from 0 to 1. Nothing when it cannot be seen.
local function find(player: string): Glass?
    local held, size = phone(player)
    if held == nil or size == nil then
        return nil
    end
    local thin, wide, tall = ways(size)
    if size[tall + 3] - size[tall] < 0.05 then
        return nil
    end
    local function place(t: number, w: number, h: number): (number?, number, number)
        local p = { 0, 0, 0 }
        for way, part in { [thin] = t, [wide] = w, [tall] = h } do
            p[way] = size[way] + (size[way + 3] - size[way]) * part
        end
        return Game.call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", held, p[1], p[2], p[3])
    end
    -- The glass is on the side of the one who holds it. From behind there is nothing to see.
    local px, py, pz = Game.position(player)
    local cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local ax, ay, az = place(0, 0.5, 0.5)
    local bx, by, bz = place(1, 0.5, 0.5)
    if px == nil or cx == nil or ax == nil or bx == nil then
        return nil
    end
    local front = if Game.distance(ax, ay, az, px, py, pz + 0.65) < Game.distance(bx, by, bz, px, py, pz + 0.65) then 0 else 1
    local nearer = if Game.distance(ax, ay, az, cx, cy, cz) < Game.distance(bx, by, bz, cx, cy, cz) then 0 else 1
    if front ~= nearer then
        return nil
    end
    local _, _, low_z = place(front, 0.5, 0)
    local _, _, high_z = place(front, 0.5, 1)
    local up = if low_z ~= nil and high_z ~= nil and high_z < low_z then 0 else 1 -- which end is the upper one
    local function corner(w: number, top: boolean): Point?
        local h = if top then 1 - TOP else BOTTOM
        local x, y, z = place(front, w, if up == 1 then h else 1 - h)
        if x == nil then
            return nil
        end
        local sx, sy = Game.on_screen(x, y, z)
        return if sx ~= nil then { x = sx, y = sy } else nil
    end
    local tl, tr, bl, br = corner(SIDE, true), corner(1 - SIDE, true), corner(SIDE, false), corner(1 - SIDE, false)
    if tl == nil or tr == nil or bl == nil or br == nil then
        return nil
    end
    if tl.x > tr.x then
        tl, tr, bl, br = tr, tl, br, bl
    end
    return { tl = tl, tr = tr, bl = bl, br = br }
end

-- One strip of the picture, `high` of its measures from `from_x` and `from_y` on, laid `top` down on the glass.
--
-- The game turns a sprite before it stretches it to the screen, so a turned one is no longer square: on a wide screen
-- its sides lean far while its top hardly slopes. That lean is made to fit the sides of the glass. What the top still
-- slopes is made by cutting the strip into pieces, each a bit lower than the one before.
local function strip(g: Glass, picture: any, width: number, top: number, high: number, from_x: number, from_y: number)
    local mid = (top + high / 2) / TALL
    local lx, ly = (g.tl.x + (g.bl.x - g.tl.x) * mid) * width, (g.tl.y + (g.bl.y - g.tl.y) * mid) * 1080
    local rx, ry = (g.tr.x + (g.br.x - g.tr.x) * mid) * width, (g.tr.y + (g.br.y - g.tr.y) * mid) * 1080
    local down = (g.bl.y + g.br.y - g.tl.y - g.tr.y) / 2 * 1080
    if down < 1 or rx - lx < 1 then
        return
    end
    local lean = (g.tl.x + g.tr.x - g.bl.x - g.br.x) / 2 * width / down -- to the left, for each one down
    local turn = math.atan(lean * 1080 / width)
    local function rise(left: Point, right: Point): number
        return math.abs((right.y - left.y) * 1080 - (right.x - left.x) * width * lean * (1080 / width) ^ 2)
    end
    local pieces = math.clamp(math.ceil(math.max(rise(g.tl, g.tr), rise(g.bl, g.br)) / STEP), 1, math.clamp((MOST - others) // STRIPS, 1, PIECES))
    -- A little over the next one, so that nothing shows between.
    local tall, long = (down * high / TALL + 2) / 1080 / math.cos(turn), ((rx - lx) / pieces + 0.6) / width / math.cos(turn)
    local name = vise.joaat(picture.name)
    for i = 0, pieces - 1 do
        local part = (i + 0.5) / pieces
        pcall(kit.draw.native_call, SPRITE, "u64,u32,f32,f32,f32,f32,f32,i32,i32,i32,i32,f32,f32,f32,f32->",
            picture.key, name, (lx + (rx - lx) * part) / width, (ly + (ry - ly) * part) / 1080, long, tall, -turn,
            255, 255, 255, 255, (from_x + 432 * i / pieces) / WIDE, from_y / HIGH, (from_x + 432 * (i + 1) / pieces) / WIDE, (from_y + high) / HIGH)
    end
end

local function draw()
    local state = if kit ~= nil then kit.draw.state else nil
    if not open or page ~= nil or state == nil or state.skipped then
        return
    end
    glass = find(Game.call("PLAYER::PLAYER_PED_ID", "->h")) -- as late as can be, or it runs behind the phone as you walk
    local g = glass
    if g == nil then
        return
    end
    seen_at = Game.now
    local picture = kit.draw.picture(PICTURE)
    if picture == nil then
        return
    end
    local width = kit.draw.width()
    strip(g, picture, width, 0, HEAD_CUT, 0, HEAD_AT)
    strip(g, picture, width, HEAD_CUT, HEAD - HEAD_CUT, 0, HEAD_AT + HEAD_CUT)
    for i = 0, SHOWN - 1 do -- a list that is short ends in empty rows
        local row = rows[first + i]
        local number = if row ~= nil then table.find(ROWS, row.name) or EMPTY else EMPTY
        strip(g, picture, width, HEAD + i * ROW, ROW, if first + i == at then 432 else 0, (number - 1) * ROW)
    end
    local foot = FOOT_AT + (if kit.input.device() == "pad" then FOOT else 0)
    strip(g, picture, width, TALL - FOOT, FOOT_CUT, 432, foot)
    strip(g, picture, width, TALL - FOOT + FOOT_CUT, FOOT - FOOT_CUT, 432, foot + FOOT_CUT)
end

-- What you press while the app is open must not start another one below it. The phone may still hear which icon it is on.
local function keep_quiet()
    for _ = 1, 4 do
        if Game.call("UIEVENTS::EVENTS_UI_IS_PENDING", "u32->b", MESSAGES) ~= true then
            return
        end
        Game.call("UIEVENTS::EVENTS_UI_POP_MESSAGE", "u32->", MESSAGES)
    end
end

local function pressed(keys: { string }, button: string): boolean
    for _, key in keys do
        if Host.key_pressed(key) then
            return true
        end
    end
    return Host.button_pressed(button)
end

-- Whether the picture has a row with this name.
function Screen.knows(name: string): boolean
    return table.find(ROWS, name) ~= nil
end

local function held(): boolean
    for _, key in { "RETURN", "SPACE", "MOUSE1", "BACK", "UP", "DOWN" } do
        if Host.key_held(key) then
            return true
        end
    end
    return Host.button_held("A") or Host.button_held("B")
end

function Screen.is_open(): boolean
    return open
end

function Screen.close()
    open, glass, page, page_at = false, nil, nil, 0
    Page.hide()
    if claimed ~= nil then
        Host.claim_phone(claimed, false)
        claimed = nil
    end
    table.clear(rows)
end

local function start(id: number)
    open, at, first, claimed, let_go = true, 1, 1, id, false
    Host.claim_phone(id, true)
    seen_at, hush_until = Game.now, Game.now + HUSH
    rest_until = Game.now + REST
end

local function open_page(id: number, what: { Row }): boolean
    local name, fitting = Page.fit(what)
    if not cfg.phone_real or name == nil or not Page.ready() then
        return false
    end
    Screen.close()
    if not Page.show(name, 1) then
        return false
    end
    rows, page, page_at = fitting, name, 1
    start(id)
    tell("open, on the phone's own screen")
    told = ""
    return true
end

-- Shows these on the phone. False when it cannot: then show them another way.
function Screen.open(id: number, what: { Row }): boolean
    if open_page(id, what) then
        return true
    end
    if kit == nil or kit.draw.native_call == nil or kit.draw.state == nil or kit.draw.state.backend ~= "game" then
        tell("this VISE cannot draw it")
        return false
    end
    local there = find(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if there == nil then
        tell("the phone was not found, or not from the front")
        return false
    elseif kit.draw.picture(PICTURE) == nil then
        tell("no picture")
        return false
    end
    Screen.close()
    for _, row in what do
        if Screen.knows(row.name) then
            table.insert(rows, row)
        end
    end
    glass = there
    start(id)
    tell(string.format("open, corners %.3f %.3f, %.3f %.3f, %.3f %.3f, %.3f %.3f", there.tl.x, there.tl.y, there.tr.x, there.tr.y, there.bl.x, there.bl.y, there.br.x, there.br.y))
    told = ""
    return true
end

-- The phone does not hear of the key that was just pressed.
function Screen.hush()
    hush_until = Game.now + HUSH
end

-- Once a frame, after the phone was asked whether it is out.
function Screen.tick()
    Page.tick()
    if not open then
        if Game.now < hush_until then
            keep_quiet()
        end
        return
    elseif not Host.phone_is_out() then
        Screen.close()
        return
    end
    others = if kit.draw.state ~= nil then kit.draw.state.count or 0 else 0
    if page ~= nil then
        if page_at ~= at and Page.stands() then
            page_at = at
            Page.show(page, at)
        end
        if not Page.stands() then
            Page.hide()
            page = nil -- from now on we draw
        end
        seen_at = Game.now
    elseif Game.now - seen_at > LOST then
        tell("the phone is out of sight")
        Screen.close()
        return
    end
    local pick, back = pressed({ "RETURN", "SPACE" }, "A"), pressed({ "BACK" }, "B")
    if pick or back then
        hush_until = Game.now + HUSH
    end
    if Game.now < hush_until then
        keep_quiet()
    end
    if Game.now < rest_until or not let_go then
        let_go = let_go or not held()
    else
        local up, down = pressed({ "UP" }, "DPAD_UP"), pressed({ "DOWN" }, "DPAD_DOWN")
        if up or down or back or pick then
            rest_until, let_go = Game.now + REST, false
        end
        if up then
            at = if at > 1 then at - 1 else #rows
        elseif down then
            at = if at < #rows then at + 1 else 1
        elseif back then
            Screen.close()
            return
        elseif pick and rows[at] ~= nil then
            local run = rows[at].run
            Screen.close()
            run()
            return
        end
    end
    first = math.clamp(first, math.max(1, at - SHOWN + 1), at)
end

if kit ~= nil then
    Stage.hud(draw)
end
Events.on("unload", Screen.close)

return Screen
end

parts["addons/rising_tip"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: says once in every outbreak that a victim on the ground may not stay there.

local Events = require("@/core/events")
local Notices = require("@/ui/notices")

local told = false

Events.on("started", function()
    told = false
end)
Events.on("stirs", function()
    if not told then
        told = true
        Notices.say("That one is getting up again. Finish them off")
    end
end)

return true
end

parts["addons/unlocks"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: the Unlocks group, and a word on the scorecard when you have earned something. What there is to
-- earn is in unlocks.luau.

local Events = require("@/core/events")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/settings")
local Unlocks = require("@/core/joined_2")("core/unlocks")

local TAB = "Unlocks"

for i, unlock in Unlocks.list do
    Settings.info({
        tab = TAB,
        key = "unlock_" .. i,
        label = unlock.name,
        help = unlock.how,
        has_help = true,
        text = function()
            if Unlocks.open(unlock) then
                return "Yours"
            end
            local have, need = Unlocks.progress(unlock)
            return if need == 1 then "Locked" else string.format("%d of %d", have, need)
        end,
    })
end

for _, unlock in Unlocks.list do
    if unlock.kind ~= nil then
        table.insert(Kinds.guests, {
            kind = Kinds.make(unlock.kind),
            about = function()
                local mode = if Outbreak.phase == "off" then nil else Outbreak.mode
                return Unlocks.open(unlock) and (mode == nil or table.find(unlock.not_in or {}, mode.name) == nil)
            end,
        })
    end
end

Unlocks.each(function(unlock, open)
    if unlock.kind ~= nil then
        Settings.allow("next_kind", unlock.kind.name, open)
        if Settings.values.you_kind ~= nil then
            Settings.allow("you_kind", unlock.kind.name, open)
        end
    end
end)

-- What you had when the mode began.
local earned: { [string]: boolean } = {}
Events.on("starting", function()
    for _, unlock in Unlocks.list do
        earned[unlock.name] = Unlocks.earned(unlock)
    end
end)

Events.on("result", function(result)
    local new = {}
    for _, unlock in Unlocks.list do
        if not earned[unlock.name] and Unlocks.earned(unlock) then
            earned[unlock.name] = true
            table.insert(new, unlock.name)
            Host.log("unlocked: " .. unlock.name)
        end
    end
    if #new == 0 then
        return
    end
    Unlocks.refresh()
    result.unlocked = if #new == 1 then "UNLOCKED: " .. new[1] else string.format("%d THINGS UNLOCKED", #new)
    Notices.say("Unlocked: " .. table.concat(new, ", ") .. ". Look under Unlocks")
end)

return true
end

parts["addons/wardrobe"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: what you have unlocked to wear, on you. It is put on while you stand still, because it can only be
-- lined up then, and it is out of the way in vehicles and cutscenes.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Settings = require("@/core/settings")
local Unlocks = require("@/core/joined_2")("core/unlocks")
local Wear = require("@/core/joined_2")("core/wear")

local PLACES = { "head", "body", "back" } -- where something counts as belonging, first one first
local NOTHING = "Nothing"
local LOOKS = 3 -- how often it measures before it settles; you can stand still longer than a zombie
local TRIES = 3 -- at lining it up
local TIDY = 4.0 -- seconds spent making sure it is gone
local LOOK_EVERY = 0.5

local LABELS = { head = "On your head", body = "Around your middle", back = "On your back" }
for _, place in PLACES do
    Settings.choice({ tab = "Unlocks", key = "wear_" .. place, label = LABELS[place], help = "Stand still for a few seconds and it goes on.", default = NOTHING, options = { NOTHING } })
end

type Worn = { prop: any, place: string, name: string, key: string, tries: number, off_at: number? }

local cfg = Settings.values
local by_name: { [string]: Unlocks.Unlock } = {}
local worn: { [string]: Worn } = {} -- by place
local leaving: { Worn } = {}
local gave_up: { [string]: string } = {} -- by place: what would not fit
local hidden = false
local next_look = 0.0

-- The place it is picked under. "Patient Zero's Can" goes around you, and what is on top comes with it.
local function main_place(unlock: Unlocks.Unlock): string?
    local wears = unlock.wears :: any
    if wears.body ~= nil then
        return "body"
    end
    return if wears.head ~= nil then "head" elseif wears.back ~= nil then "back" else nil
end

Unlocks.each(function(unlock, open)
    if unlock.wears == nil then
        return
    end
    local place = main_place(unlock)
    if place ~= nil then
        by_name[unlock.name] = unlock
        Settings.allow("wear_" .. place, unlock.name, open)
    end
end)

-- What goes on this place: what you picked for it, or else a part of something you picked for another.
local function wanted(place: string): Unlocks.Unlock?
    local own = by_name[cfg["wear_" .. place]]
    if own ~= nil then
        return own
    end
    for _, other in PLACES do
        local unlock = by_name[cfg["wear_" .. other]]
        if unlock ~= nil and (unlock.wears :: any)[place] ~= nil then
            return unlock
        end
    end
    return nil
end

local function take_off(place: string)
    local w = worn[place]
    if w ~= nil then
        worn[place] = nil
        w.off_at = Game.now
        table.insert(leaving, w)
    end
end

local function put_on(place: string, unlock: Unlocks.Unlock, tries: number)
    local fitted = Wear.first_fit((unlock.wears :: any)[place], place)
    if fitted == nil then
        return
    end
    local spec = table.clone(fitted)
    local key = place .. ":" .. spec.models[1]
    spec.looks = LOOKS
    spec.place_key = string.format("gto_yours:%s:%d", key, tries) -- a new try measures again
    Wear.misfits[key] = nil
    local made, prop = pcall(Host.new_worn_prop, spec)
    if not made then
        Host.problem("nothing for you to wear: " .. tostring(prop))
        gave_up[place] = unlock.name
        return
    end
    worn[place] = { prop = prop, place = place, name = unlock.name, key = key, tries = tries }
end

local function look()
    for _, place in PLACES do
        local unlock = wanted(place)
        local w = worn[place]
        Wear.yours[place] = unlock ~= nil
        if unlock == nil or gave_up[place] ~= unlock.name then
            gave_up[place] = nil :: any
        end
        if w ~= nil and (unlock == nil or unlock.name ~= w.name) then
            take_off(place)
        elseif w ~= nil and Wear.misfits[w.key] then
            take_off(place)
            if w.tries < TRIES then
                put_on(place, unlock :: Unlocks.Unlock, w.tries + 1)
            else
                gave_up[place] = w.name
                Host.log(w.name .. " would not line up, so it is off. Pick it again to try once more")
            end
        elseif w == nil and unlock ~= nil and gave_up[place] == nil then
            put_on(place, unlock, 1)
        end
    end
end

Events.on("tick", function(dt)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local here = Game.exists(player)
    if Game.now >= next_look then
        next_look = Game.now + LOOK_EVERY
        look()
        if next(worn) ~= nil then
            hidden = not here or Game.in_vehicle(player) or Game.call("ANIMSCENE::_IS_CUTSCENE_PLAYING", "->b") == true
        end
    end
    for _, w in worn do
        local fine, problem = Host.update_worn_prop(w.prop, dt, here and not hidden, if here then player else Game.NOBODY)
        if not fine then
            Host.problem(w.name .. " broke, so it is off: " .. tostring(problem))
            gave_up[w.place] = w.name
            worn[w.place] = nil
        end
    end
    for i = #leaving, 1, -1 do
        local w = leaving[i]
        Host.update_worn_prop(w.prop, dt, false, Game.NOBODY)
        if Game.now >= w.off_at :: number + TIDY then
            table.remove(leaving, i)
        end
    end
end)

Events.on("unload", function()
    for _, w in worn do
        w.prop:remove("unload")
    end
    for _, w in leaving do
        w.prop:remove("unload")
    end
    table.clear(worn)
    table.clear(leaving)
end)

return true
end

return function(name: string): any
    local part = made[name]
    if part == nil then
        part = parts[name]()
        made[name] = part
    end
    return part
end
