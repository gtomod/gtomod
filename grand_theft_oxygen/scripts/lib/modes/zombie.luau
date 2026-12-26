-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- You are the zombie. The air is killing you, a little faster every minute, and only biting people and cans
-- of Vice Breeze keep you going. Last long enough and you evolve: a second wind, and a power of your own. Your horde
-- wins when it owns most of a district.

local Events = require("@/core/events")
local Fear = require("@/core/joined")("core/fear")
local Game = require("@/core/game")
local Goal = require("@/core/joined")("core/goal")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Land = require("@/core/land")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Kinds = require("@/core/kinds")
local Pickups = require("@/core/joined_2")("core/pickups")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")

local KEEPS = 0.8 -- metres further than your reach, at which the button moves on to somebody else
local EAGER = 0.7 -- seconds a press still counts for, while you or they are only just too far away
local LOOK_EVERY = 0.2
local LAND_EVERY = 0.5
local REST = 0.4 -- seconds from one bite to the next
local WARN_AT = 10.0 -- seconds of air left
local WIND_EVERY = 60.0
local CANS = 3 -- lying about at once
local CAN_NEAR, CAN_FAR = 45.0, 110.0
local CAN_IN_TEST = 15.0
local CAN_LOST = 200.0 -- metres; one left this far behind turns up somewhere nearer
local CAN_AFTER = 8.0 -- seconds before another one turns up
local CAN = "prop_am_energy_blackdragon_can_01a"
local SETTLED = 3 -- seconds in another district until that is the one to win
local FASTER = 1.15 -- how much quicker you are once you have evolved
local DRESS_AT = 2.5 -- seconds; by then the hats have loaded
local DOWN_MS = 2500
local FOR_A_BITE, FOR_THE_HORDE, FOR_A_CAN, FOR_EVOLVING, FOR_A_SECOND, FOR_LAND = 100, 50, 50, 500, 2, 5

local STOPPED = 1.0 -- metres a second; by then you can get out
local ASK_EVERY = 3.0 -- seconds between tries to get you out
local JOKE_EVERY = 5.0
local GET_IN_KEY, GET_IN_BUTTON = "F", "Y"
local NO_DOORS = { "You forgot how doors work", "Brains, yes. Driving licence, no", "The handle defeats you", "Zombies walk" }

local TAB = "Your zombie"

local function seconds(key: string, label: string, help: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = TAB, key = key, label = label, help = help, unit = " s", default = default, min = min, max = max, step = step, presets = presets })
end
local function percent(key: string, label: string, help: string, default: number, presets: { number }, from: number?, to: number?)
    Settings.number({ tab = TAB, key = key, label = label, help = help, unit = "%", default = default, min = from or 0, max = to or 100, step = 5, presets = presets })
end

percent("you_win", "Win with", "How much of a district your horde has to own. After that you can play on. 0 is never.", 75, { 0, 25, 50, 75, 100 })
seconds("you_air", "Your air", "What you start with, and the most you can hold.", 60, 20, 300, 5, { 30, 45, 60, 90, 120 })
seconds("you_bite_air", "Air from a bite", "What biting somebody gives you.", 12, 0, 60, 1, { 5, 8, 12, 20, 30 })
seconds("you_horde_air", "Air from your horde", "What you get when a zombie you made bites somebody, or your power kills.", 4, 0, 30, 1, { 0, 2, 4, 8 })
seconds("you_can_air", "Air from a can", "Vice Breeze cans have a mark on the map.", 30, 5, 120, 5, { 15, 30, 60 })
percent("you_wind", "Wind picks up", "How much faster you run out, added every minute.", 20, { 0, 10, 20, 30, 50 })
percent("you_heal", "Health from a bite", "How much of your health it gives back.", 30, { 0, 15, 30, 50, 100 })
percent("you_turn", "Chance your victims turn", "Those who do hunt for you.", 60, { 0, 20, 40, 60, 100 })
seconds("you_evolve", "You evolve after", "0 means never.", 120, 0, 600, 10, { 0, 60, 120, 180, 300 })
seconds("you_power_rest", "Rest between your powers", "", 10, 0, 60, 5, { 0, 5, 10, 20, 30 })
Settings.choice({ tab = TAB, key = "you_kind", label = "You evolve into", help = "It decides which power you get.", default = Kinds.ANY, options = Kinds.names() })
Settings.switch({ tab = TAB, key = "you_wanted", label = "Police hunt you", help = "Off keeps your wanted level at nothing in this mode.", default = true })

percent("you_speed", "How fast you run", "Compared with normal. People run too once they see you.", 110, { 100, 110, 125, 150 }, 80, 150)
Settings.number({ tab = TAB, key = "you_reach", label = "How far you can reach", help = "How close you have to be to bite somebody.", unit = " m", default = 3, min = 1.5, max = 5, step = 0.5, presets = { 2, 2.5, 3, 4 } })
Settings.switch({ tab = TAB, key = "you_drive", label = "Zombies can drive", help = "Off keeps you out of cars, bikes and everything else while you are one.", default = false })

Settings.choice({ tab = "Keys", key = "bite_key", label = "Bite", help = "When you are the zombie. The button that shows on people does the same.", default = "E", options = { "E", "F", "G", "Q", "LMB", "MOUSE4", "NUMPAD4" } })
Settings.choice({ tab = "Keys", key = "power_key", label = "Your power", help = "When you are the zombie and have evolved.", default = "T", options = { "T", "B", "X", "Z", "CAPSLOCK", "MOUSE5", "NUMPAD6" } })
Settings.choice({ tab = "Keys", key = "power_button", label = "Your power, controller", help = "When you are the zombie and have evolved.", default = "DPAD_LEFT", options = { "DPAD_LEFT", "DPAD_RIGHT", "DPAD_UP", "DPAD_DOWN", "LB", "RB" } })

local cfg = Settings.values

local you: Zombies.Zombie? = nil
local had_stars = false -- before this game
local save: number? = nil -- the story save it began in
local began = 0.0
local winds = 0 -- how often it has picked up
local bitten, fed, cans = 0, 0, 0
local squares = 0 -- of land won in this game
local on_own_land = false
local next_land = 0.0
local power: string? = nil -- what yours is called
local power_at = 0.0
local target: string? = nil
local wants_until = 0.0 -- you pressed the button and nobody was close enough yet
local prompt: number? = nil
local biting: string? = nil
local own_bite = false -- the "bitten" that is about to come is from your own teeth
local next_look = 0.0
local bite_at = 0.0
local can_at = 0.0
local warned = false
local ask_at, joke_at = 0.0, 0.0
local jokes = 0
local lying: { Pickups.Pickup } = {}
local dressed = false -- the silly hat has been asked for
local ending, ending_line = "", ""
local marks = Host.new_map_marks()
local aim: { name: string, x: number, y: number, inside: boolean, mark: number? }? = nil -- the district to win
local won_name = ""
local next_aim = 0.0
local elsewhere = 0 -- looks in a row in which you were in another district

local Mode: any = { alone = true }

local function air_left(z: Zombies.Zombie): number
    return math.max(0, Zombies.lifespan(z) - z.breathed)
end

local function breathe_in(z: Zombies.Zombie, air: number, why: string)
    z.breathed = math.max(0, z.breathed - air)
    if air > 0 then
        Events.fire("gain", string.format("+%d s  %s", air, why))
    end
end

local function forget_target()
    if prompt ~= nil then
        Host.remove_prompt(prompt)
        prompt = nil
    end
    target = nil
end

-- Biting ------------------------------------------------------------------------------------------

local function can_bite(ped: string, player: string): boolean
    return Game.exists(ped) and not Game.dead(ped) and not Zombies.is_zombie(ped) and not Game.in_vehicle(ped) and Grab.can_hold(ped, player)
end

local function look_for_target(player: string)
    local x, y, z = Game.position(player)
    if x == nil or Game.in_vehicle(player) then
        forget_target()
        return
    end
    local best, best_distance = nil, cfg.you_reach
    for _, ped in Zombies.people() do
        if can_bite(ped, player) then
            local tx, ty, tz = Game.position(ped)
            if tx ~= nil then
                local d = Game.distance(x, y, z, tx, ty, tz)
                if ped == target and d <= cfg.you_reach + KEEPS then
                    best = ped
                    break
                elseif d < best_distance then
                    best, best_distance = ped, d
                end
            end
        end
    end
    if best == target and (best == nil or prompt == nil or Host.prompt_exists(prompt)) then
        return
    end
    forget_target()
    target = best
    if best ~= nil then
        prompt = Host.new_prompt(best, "BITE")
    end
end

local function heal(player: string)
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
    if type(most) == "number" and type(now) == "number" and now > 0 and now < most then
        Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, math.min(most, now + math.ceil(most * cfg.you_heal / 100)), Game.NOBODY, false, false)
    end
end

local function bite(z: Zombies.Zombie)
    local ped = target :: string
    forget_target()
    if not can_bite(ped, z.ped) then
        return
    end
    biting = ped
    Grab.start(z.ped, ped, false, 1, function()
        Sounds.at("chomp.wav", z.ped)
        Events.fire("teeth", z, ped)
        Fear.saw_a_bite(z.ped)
    end, function()
        if you ~= z or not Game.exists(ped) then
            return
        end
        bitten += 1
        breathe_in(z, cfg.you_bite_air, "bite")
        heal(z.ped)
        own_bite = true
        Zombies.finish_off(z, ped, cfg.you_turn)
        own_bite = false
    end, true)
    Events.fire("grabbed", z, ped)
end

local function drop_aim()
    if aim ~= nil and aim.mark ~= nil then
        marks:remove_blip(aim.mark)
    end
    aim = nil
end

-- For a card: whole numbers, and never the goal before it is reached.
local function percent_of(name: string): string
    return Land.words(Land.percent(name))
end

local function take_the_win()
    ending, ending_line = "You win!", string.format("%s of %s is yours", percent_of(won_name), won_name)
    Outbreak.finish(string.format("Your horde rules %s", won_name))
end

local function win(name: string)
    if Goal.won or cfg.you_win <= 0 then
        return
    end
    won_name = name
    drop_aim()
    local won, all = Land.districts(cfg.you_win)
    Goal.win("won_zombie", string.format("%s is yours. That is %d of %d districts", name, won, all), take_the_win)
end

-- Which district it is about: the one you are in, or the closest one that is not won yet.
local function look_for_aim(player: string)
    if Goal.won or cfg.you_win <= 0 or not Land.on() or not Land.ready() then
        return
    end
    local x, y, height = Game.position(player)
    if x == nil then
        return
    end
    if aim ~= nil and Land.percent(aim.name) >= cfg.you_win then
        win(aim.name) -- bites next door reached into it
        return
    end
    local name, _, ax, ay, inside = Land.aim(x, y, cfg.you_win)
    if aim ~= nil and (not inside or (name ~= aim.name and elsewhere < SETTLED)) then
        elsewhere = if inside then elsewhere + 1 else 0
        name, ax, ay, inside = aim.name, aim.x, aim.y, false -- you are only passing through
    end
    if name == nil then
        drop_aim()
        return
    elseif aim ~= nil and aim.name == name and aim.inside == inside then
        if inside then
            elsewhere = 0
        end
        return
    end
    local new = aim == nil or aim.name ~= name
    drop_aim()
    aim = { name = name, x = ax, y = ay, inside = inside, mark = if inside then nil else marks:add_coord_blip(ax, ay, height, { color = Host.MARK_YELLOW, scale = 1.2 }) }
    if new then
        Host.log(string.format("goal: %s, %.0f%% of it is yours, %s", name, Land.percent(name), if inside then "you are in it" else "it is marked"))
        Notices.say(if inside then string.format("Own %d%% of %s to win. Every bite claims land", cfg.you_win, name) else string.format("The closest district to win is %s. It is on your map", name))
    end
end

local function claim(victim: string)
    local x, y = nil, 0.0
    if Game.exists(victim) then
        x, y = Game.position(victim)
    end
    if x == nil then
        return
    end
    local here, before = Land.district(x, y)
    local new = Land.claim(x, y)
    if here ~= nil and before < cfg.you_win and Land.percent(here) >= cfg.you_win then
        win(here)
    end
    if new > 0 then
        squares += new
        Events.fire("gain", string.format("+%d  land", new * FOR_LAND))
    end
end

Events.on("bitten", function(_, victim)
    local z = you
    if z ~= nil and Land.on() then
        claim(victim)
    end
    if z ~= nil and not own_bite then
        fed += 1
        breathe_in(z, cfg.you_horde_air, "horde")
    end
end)

-- Vice Breeze ---------------------------------------------------------------------------------------

local function take_can(can: Pickups.Pickup): boolean
    local z = you
    if z == nil then
        return false
    end
    table.remove(lying, table.find(lying, can))
    cans += 1
    can_at = Game.now + CAN_AFTER
    breathe_in(z, cfg.you_can_air, "Vice Breeze")
    Sounds.at("glug.wav", z.ped)
    return true
end

local function lay_can(x: number, y: number, z: number)
    table.insert(lying, Pickups.add({ x = x, y = y, z = z, model = CAN, color = Look.BREATH_DEEP, on_take = take_can }))
end

local function put_cans(player: string)
    local x, y = Game.position(player)
    if x == nil then
        return
    end
    for i = #lying, 1, -1 do
        if Game.distance(x, y, 0, lying[i].x, lying[i].y, 0) > CAN_LOST then
            Pickups.remove(table.remove(lying, i) :: Pickups.Pickup)
        end
    end
    if #lying >= CANS or Game.now < can_at then
        return
    end
    can_at = Game.now + 1.0
    local cx, cy, cz = Spots.near(player, CAN_NEAR + math.random() * (CAN_FAR - CAN_NEAR), false)
    if cx ~= nil then
        lay_can(cx, cy, cz)
    end
end

-- Evolving -------------------------------------------------------------------------------------------

local function evolve(z: Zombies.Zombie)
    z.evolved = true
    z.kind = Kinds.called(cfg.you_kind) or Kinds.pick()
    z.breathed = 0
    z.speed = FASTER * (if z.kind ~= nil then z.kind.speed else 1)
    warned = false
    Zombies.stats.evolved += 1
    Score.did("evolved_yourself")
    power_at = Game.now
    power = if z.kind ~= nil then z.kind.power else nil
    Events.fire("no_body", z) -- you keep your own
    local x, y, height = Game.position(z.ped)
    if x ~= nil then
        for i = 1, 12 do
            local turn = i / 12 * math.pi * 2
            Puffs.add({ x = x, y = y, z = height + 0.3, vx = math.cos(turn) * 4, vy = math.sin(turn) * 4, vz = 0.5, life = 1.2, size = 1.1, thick = 0.9, color = Look.BREATH_DEEP })
        end
    end
    local who = if z.kind == nil then "You have evolved" else string.format("You are %s now", z.kind.name)
    Notices.say(string.format("Second wind! %s%s", who, if power ~= nil then string.format(". Press %s for your power", cfg.power_key) else ""))
end

local function use_power(z: Zombies.Zombie)
    if power == nil or Grab.is_holding(z.ped) or Game.in_vehicle(z.ped) then
        return
    end
    if Game.now < power_at then
        Notices.say(string.format("Your power is back in %d s", math.ceil(power_at - Game.now)))
        return
    end
    power_at = Game.now + cfg.you_power_rest
    Events.fire("use_power", z)
end

-- Cars ----------------------------------------------------------------------------------------------------

-- Zombies do not drive. This lasts for one frame at a time, so you can get in again the moment you are not one any more.
local function keep_out_of_cars(z: Zombies.Zombie)
    if Game.in_vehicle(z.ped) then
        local vehicle = Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", z.ped, false)
        if Game.now < ask_at or type(vehicle) ~= "string" or not Game.exists(vehicle) then
            return
        end
        local speed = Game.call("ENTITY::GET_ENTITY_SPEED", "h->f32", vehicle)
        if type(speed) == "number" and speed < STOPPED and Game.call("ENTITY::IS_ENTITY_IN_AIR", "h->b", vehicle) ~= true then
            ask_at = Game.now + ASK_EVERY
            Game.call("TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", z.ped, 0, 0)
        elseif Game.now >= joke_at then
            joke_at = Game.now + JOKE_EVERY * 2
            Notices.say("Zombies can't drive. Stop, and you get out")
        end
        return
    end
    Game.call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, Host.hash("INPUT_ENTER"), true)
    if (Host.key_pressed(GET_IN_KEY) or Host.button_pressed(GET_IN_BUTTON)) and Game.now >= joke_at and cfg.bite_key ~= GET_IN_KEY then
        joke_at = Game.now + JOKE_EVERY
        jokes = jokes % #NO_DOORS + 1
        Notices.say(NO_DOORS[jokes])
    end
end

-- The mode ---------------------------------------------------------------------------------------------

local function stars(player: string): number
    return Game.call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", player) or 0
end

function Mode.start(player: string)
    had_stars, save = stars(player) > 0, Host.save_number()
    you = Zombies.become(player, cfg.you_air)
    began = Game.now
    Fear.start()
    ask_at, joke_at, jokes = 0.0, 0.0, 0
    winds = 0
    bitten, fed, cans, squares = 0, 0, 0, 0
    on_own_land, next_land = false, 0.0
    Land.start(Score.practice)
    power = nil
    biting = nil
    warned = false
    wants_until, next_look, bite_at, can_at = 0.0, 0.0, 0.0, Game.now + 2.0
    dressed = false
    ending, ending_line = "You gave up", "You ended it yourself"
    drop_aim()
    won_name, next_aim = "", Game.now + 7.0
    Notices.say("The air is killing you. Bite people to stay alive")
end

local function over(title: string, line: string, reason: string)
    ending, ending_line = title, line
    Outbreak.finish(reason)
end

function Mode.scanned(player: string)
    if not dressed and you ~= nil and you.age >= DRESS_AT then
        dressed = true
        Events.fire("became", you)
    end
    put_cans(player)
end

function Mode.goal(): string
    return if cfg.land and cfg.you_win > 0 then string.format("Own %d%% of a district. Every bite claims land", cfg.you_win) else "Nobody wins this. See how long you last"
end

function Mode.thought(player: string)
    local z = you
    if z == nil then
        return
    end
    if player ~= z.ped then
        over("Out of your body", "Somebody else has it now", "You are somebody else now")
        return
    elseif Game.dead(player) then
        over("They got you", "Zombies are not popular", string.format("They got you after %s", Score.time()))
        return
    elseif air_left(z) <= 0 then
        local ped = z.ped
        over("The air got you", "Fresh air is bad for you", string.format("You ran out of air after %s", Score.time()))
        Game.knock_over(ped, DOWN_MS)
        return
    end
    if Game.now >= next_aim then
        next_aim = Game.now + 1.0
        look_for_aim(player)
    end
    local minutes = math.floor((Game.now - began) / WIND_EVERY)
    if minutes > winds then
        winds = minutes
        if cfg.you_wind > 0 then
            Notices.say("The wind picks up. You run out of air faster")
        end
    end
    local low = air_left(z) <= WARN_AT
    if low and not warned then
        Notices.say("You can hardly breathe. Bite somebody!")
    end
    warned = low
    if not z.evolved and cfg.you_evolve > 0 and Game.now - began >= cfg.you_evolve then
        evolve(z)
    end
    if not cfg.you_wanted and (Game.call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", player) or 0) > 0 then
        Game.call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", player)
    end
end

Events.on("tick", function(step)
    local z = you
    if z == nil or not Game.exists(z.ped) or Game.dead(z.ped) then
        return
    end
    marks:tick()
    z.age += step
    Land.tick(z.ped)
    if Game.now >= next_land then
        next_land = Game.now + LAND_EVERY
        local x, y = Game.position(z.ped)
        on_own_land = x ~= nil and Land.owns(x, y)
    end
    z.breathed += (if Goal.holding() then 0 else step) * z.air_use * (1 + winds * cfg.you_wind / 100) * (if on_own_land then 1 - cfg.land_air / 100 else 1)
    local speed = (if z.evolved then z.speed else 1) * cfg.you_speed / 100
    if speed ~= 1 and not Game.in_vehicle(z.ped) then
        Game.call("PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", z.ped, speed) -- the game forgets this every frame
    end
    Fear.tick(z.ped)
    if not cfg.you_drive then
        keep_out_of_cars(z)
    end
    if biting ~= nil then
        if Grab.is_holding(z.ped) then
            return
        end
        biting = nil
        bite_at = Game.now + REST
        next_look = bite_at
        Game.call("TASK::CLEAR_PED_TASKS", "h,b->", z.ped, false) -- you can walk again
    end
    if Game.now < z.still_until then -- busy with your power
        forget_target()
        return
    end
    if Host.key_pressed(cfg.bite_key) then
        wants_until = Game.now + EAGER
    end
    local eager = Game.now < wants_until
    if Game.now >= next_look or (eager and target == nil) then
        next_look = Game.now + LOOK_EVERY
        look_for_target(z.ped)
    end
    local pressed = prompt ~= nil and Host.prompt_pressed(prompt)
    if (eager or pressed) and target ~= nil and Game.now >= bite_at then
        wants_until = 0.0
        bite(z)
    elseif Host.key_pressed(cfg.power_key) or Host.button_pressed(cfg.power_button) then
        use_power(z)
    end
end)

function Mode.stop()
    -- The police were after a zombie, and that is not you any more.
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if you ~= nil and not had_stars and Host.save_number() == save and Game.exists(player) and stars(player) > 0 then
        Game.call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", player)
        Host.log("the police forget what you did as a zombie")
    end
    forget_target()
    if biting ~= nil and you ~= nil and Game.exists(you.ped) then
        Game.call("TASK::CLEAR_PED_TASKS", "h,b->", you.ped, false)
    end
    biting = nil
    you = nil
    Fear.clear()
    Land.stop()
    drop_aim()
    table.clear(lying) -- the pickups clear themselves away
end
Events.on("unload", function()
    Mode.stop()
    marks:cleanup()
end)

local function score(): number
    local evolved = if you ~= nil and you.evolved then FOR_EVOLVING else 0
    return bitten * FOR_A_BITE + fed * FOR_THE_HORDE + cans * FOR_A_CAN + evolved + squares * FOR_LAND + math.floor(Game.now - began) * FOR_A_SECOND
end

-- The district to win and how much of it is yours. After that the one you are in, or all of Leonida out in the wild.
local function land_line(): any
    if aim ~= nil then
        return { aim.name, string.format("%s of %d%%", percent_of(aim.name), cfg.you_win), if on_own_land then Look.GOOD_ON_CARD else nil }
    end
    local x, y = nil, 0.0
    if you ~= nil and Game.exists(you.ped) then
        x, y = Game.position(you.ped)
    end
    local name, percent = nil, 0
    if x ~= nil then
        name, percent = Land.district(x, y)
    end
    if name == nil then
        return { "Leonida", Land.words(Land.share()) }
    end
    return { name, Land.words(percent), if on_own_land then Look.GOOD_ON_CARD else nil }
end

function Mode.card(): any
    local z = you
    return {
        title = if z ~= nil and z.kind ~= nil then z.kind.name else "Zombie you",
        stats = {
            { "Air left", if z ~= nil then string.format("%d s", math.ceil(air_left(z))) else "0 s" },
            { "Your horde", #Zombies.list },
            if Land.on() then land_line() else { "Bitten", bitten },
            if power ~= nil then { "Power", if Game.now >= power_at then "Ready" else string.format("%d s", math.ceil(power_at - Game.now)) } else { "Lasted", Score.time() },
        },
    }
end

function Mode.result(): any
    local best, beaten = Score.best("best_zombie", score())
    local stats: { any } = { { "Score", score() } }
    if Land.on() then -- at most seven lines in all, or the letters of a second card next to this one are more than the game draws
        local line = land_line()
        table.insert(stats, { "You + horde bit", string.format("%d + %d", bitten, fed) })
        table.insert(stats, { "People turned", Zombies.stats.turned })
        table.insert(stats, if line[1] == "Leonida" then { "Cans of Vice Breeze", cans } else { "Your " .. line[1], line[2] })
        table.insert(stats, { "Your Leonida", Land.words(Land.share()) })
    else
        table.insert(stats, { "People you bit", bitten })
        table.insert(stats, { "Bitten by your horde", fed })
        table.insert(stats, { "People turned", Zombies.stats.turned })
        table.insert(stats, { "Cans of Vice Breeze", cans })
    end
    table.insert(stats, { "Evolved", if you ~= nil and you.evolved then (if you.kind ~= nil then you.kind.name else "Yes") else "No" })
    table.insert(stats, { "It lasted", Score.time() })
    return {
        title = ending,
        line = if Goal.won and ending ~= "You win!" then string.format("But you had won %s", won_name) else ending_line,
        stats = stats,
        best = tostring(best),
        new_best = beaten,
    }
end

function Mode.status(): string
    return string.format("You have %d s of air left", if you ~= nil then math.ceil(air_left(you)) else 0)
end

-- What the test runs can jump to; see core/trial.luau.
Mode.trial = {
    settings = { you_evolve = 0, you_air = 90, you_power_rest = 3 },
    steps = {
        {
            name = "You evolve",
            run = function()
                if you ~= nil and not you.evolved then
                    evolve(you)
                end
                return true
            end,
        },
        {
            name = "Nearly out of air",
            run = function(player)
                if you ~= nil then
                    local x, y, z = Spots.near(player, CAN_IN_TEST, false)
                    if x ~= nil then
                        lay_can(x, y, z)
                    end
                    you.breathed = Zombies.lifespan(you) - WARN_AT - 5
                end
                return true
            end,
        },
        {
            name = "One bite from winning",
            run = function()
                Settings.fix({ you_win = 1, you_air = 90, you_evolve = 0, you_power_rest = 3 })
                return aim ~= nil
            end,
        },
        {
            name = "The wind picks up",
            run = function()
                began -= WIND_EVERY
                return true
            end,
        },
    },
    win = function()
        won_name = if aim ~= nil then aim.name else "Downtown"
        take_the_win()
    end,
    lose = function()
        if you ~= nil then
            you.breathed = Zombies.lifespan(you)
        end
    end,
}

return Mode
