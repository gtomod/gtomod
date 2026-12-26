-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The smaller scripts of lib/core, second half, in one file, because VISE takes 256 files at most.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["core/outbreak"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Runs whichever mode is picked, from start to finish. What a mode does is up to its file in lib/modes.

local Host = require("@/host")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Notices = require("@/ui/notices")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")

local THINK_EVERY = 0.25
local SCAN_EVERY = 1.0
local NOTE_EVERY = 30.0 -- seconds between the lines in the log that say how it is going

type Mode = {
    name: string,
    rules: { [string]: any }?,
    start: (string) -> (),
    scanned: ((string) -> ())?,
    thought: ((string) -> ())?,
    stop: (() -> ())?,
    status: () -> string,
    card: () -> any,
    result: (() -> any)?,
    finder: boolean?, -- the arrow to the nearest zombie, see addons/finder.luau
}

local Outbreak = {}

Outbreak.phase = "off" -- "off", "searching" (nobody has turned yet) or "active"
Outbreak.mode = nil :: Mode?
local REACH = 50.0 -- how far from you the first ones can be, about as far as the game lists people

-- How far from where it starts people can turn, and that place once it is running and the mode keeps one.
function Outbreak.zone(): (number, number?, number, number)
    local zone = if Outbreak.mode ~= nil then (Outbreak.mode :: any).zone else nil
    if zone == nil then
        return REACH, nil, 0, 0
    end
    return zone()
end

local modes: { [string]: Mode } = {}
local names: { string } = {}
local ok, listed = pcall(require, "@/modes")
if not ok or type(listed) ~= "table" then
    Host.problem("modes.luau is broken: " .. tostring(listed))
    listed = {}
end
for _, entry in listed :: any do
    table.insert(names, entry.name)
end

Outbreak.modes = listed :: { any } -- the lines in modes.luau

local want_toggle = false
local want_mode: string? = nil
local started_at = 0.0
local next_note = 0.0
local save: number? = nil -- the story save this game was started in

-- Starts the picked mode, or ends the one that is running, on the next frame.
function Outbreak.toggle()
    want_toggle = true
end

-- Starts this mode on the next frame, whichever one is picked in the settings. Another one that is running ends.
function Outbreak.play(name: string)
    want_mode = name
end

function Outbreak.status(): string
    return if Outbreak.mode == nil or Outbreak.phase == "off" then "Nothing going on" else Outbreak.mode.status()
end

-- These come before the settings that zombies.luau adds, so their tab is the first one.
Settings.choice({ tab = "Play", key = "mode", label = "Mode", help = "What starts when you press the button. Switching takes effect the next time you start.", default = names[1], options = names })
Settings.action({
    tab = "Play",
    key = "toggle",
    label = function()
        return if Outbreak.phase == "off" then "Start" else "End it"
    end,
    help = "The start key does the same. Ending drops every zombie.",
    run = Outbreak.toggle,
    closes = true,
})
Settings.info({ tab = "Play", key = "status", label = "Right now", text = Outbreak.status })

require("@/core/presets") -- its choice comes here on the Play page
local Zombies = require("@/core/zombies")

Settings.action({ tab = "Zombies", key = "evolve_now", label = "Evolve one now", help = "For trying out a kind without the wait. Needs zombies about.", run = Zombies.evolve_one, closes = true })

-- F5, F6, F8 and F10 belong to VODKA. No key here is also offered for the panel.
Settings.choice({ tab = "Keys", key = "start_key", label = "Start or end", help = "The key that starts the picked mode, and ends it.", default = "HOME", options = { "HOME", "PAGEUP", "DELETE", "NUMPAD7", "NUMPAD8", "F11" } })

local next_think = 0.0
local next_scan = 0.0
local CALM = { 5, 20 } -- seconds after an ending at which the log says that the game is still running
local calm = #CALM + 1
local ended_at = 0.0

-- Loads the modes. Call once, after the engine's own settings are in.
function Outbreak.load_modes()
    for _, entry in listed :: any do
        local loaded, mode = pcall(entry.load)
        if loaded then
            mode.name = entry.name
            modes[entry.name] = mode
        else
            Host.problem(string.format("mode '%s' did not load: %s", tostring(entry.name), tostring(mode)))
        end
    end
end

-- The mode with this name in modes.luau, or nil when it did not load.
function Outbreak.called(name: string): any
    return modes[name]
end

-- Writes the final counts to vise.log, with every cause of death, add-ons' own included.
local function log_result()
    local stats = Zombies.stats
    local causes = {}
    for cause, count in stats.deaths do
        table.insert(causes, string.format("%s %d", cause, count))
    end
    table.sort(causes)
    Host.log(string.format("result: %d turned, %d evolved, %d people killed; zombies lost to: %s", stats.turned, stats.evolved, stats.killed, if #causes > 0 then table.concat(causes, ", ") else "nothing"))
    Host.log(Zombies.settled_report())
end

-- Ends whatever is running. Every zombie drops. Called off means that it doesn't count: no scorecard and no best score.
function Outbreak.finish(reason: string, called_off: boolean?)
    if Outbreak.phase == "off" then
        return
    end
    local mode = Outbreak.mode
    Host.log(string.format("%s ended after %.0f s: %s", if mode ~= nil then mode.name else "it", Game.now - started_at, reason))
    log_result()
    local result = nil
    if mode ~= nil and mode.result ~= nil and Outbreak.phase == "active" and not called_off then
        local worked, answer = pcall(mode.result)
        result = if worked then answer else nil
        if not worked then
            Host.problem("a mode has no result: " .. tostring(answer))
        end
    end
    Outbreak.phase = "off"
    calm, ended_at = 1, Game.now
    Zombies.clear()
    if mode ~= nil and mode.stop ~= nil then
        local stopped, problem = pcall(mode.stop)
        if not stopped then
            Host.problem("a mode failed to stop: " .. tostring(problem))
        end
    end
    Rules.use({})
    Notices.say(reason)
    Events.fire("ended")
    if result ~= nil then
        Events.fire("result", result)
    end
end

-- Runs one of the mode's functions. One that breaks ends the mode, not the mod.
local function run(name: string, ...: any)
    local mode = Outbreak.mode :: any
    if Outbreak.phase == "off" or mode[name] == nil then
        return
    end
    local ran, problem = pcall(mode[name], ...)
    if not ran then
        Host.problem(string.format("mode '%s' failed in %s: %s", mode.name, name, tostring(problem)))
        Outbreak.finish("Something went wrong. See vise.log")
    end
end

local function start(player: string, name: string?)
    local mode = modes[name or Settings.values.mode]
    if mode == nil then
        Notices.say("That mode did not load. See vise.log")
        return
    end
    Outbreak.mode = mode
    Outbreak.phase = "active"
    next_scan = Game.now
    Rules.use(mode.rules or {})
    Zombies.prepare(player)
    Zombies.reset_stats()
    started_at = Game.now
    next_note = Game.now + NOTE_EVERY
    save = Host.save_number()
    Host.log(string.format("started: %s, version %d", mode.name, require("@/version").number))
    Host.log(Settings.summary())
    Events.fire("starting")
    run("start", player)
    if Outbreak.phase ~= "off" then
        Events.fire("started")
    end
end

-- After VISE has stopped the mod in the middle of a frame. Nobody knows how far it got, so whatever was running ends.
function Outbreak.stopped()
    Events.stopped()
    want_toggle, want_mode = false, nil
    Outbreak.finish("Something went wrong. See vise.log")
end

function Outbreak.tick(step: number)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if want_toggle then
        want_toggle = false
        if Outbreak.phase ~= "off" then
            Outbreak.finish("The outbreak is over")
        elseif Game.valid(player) then
            start(player)
        end
    end
    if want_mode ~= nil then
        local name = want_mode
        want_mode = nil
        if Outbreak.phase ~= "off" then
            Outbreak.finish("On to " .. name)
        end
        if Game.valid(player) then
            start(player, name)
        end
    end
    Zombies.tick(step)
    Events.fire("tick", step)
    if calm <= #CALM and Game.now - ended_at >= CALM[calm] then
        Host.log(string.format("ending: %d s later the game still runs", CALM[calm]))
        calm += 1
    end
    if Outbreak.phase == "off" or not Game.valid(player) then
        return
    end
    if Game.now >= next_think or Game.now >= next_scan then
        local number = Host.save_number()
        if save ~= nil and number ~= nil and number ~= save then
            -- The zombies are gone with the old save, and a mode would take that for a win.
            Outbreak.finish("You loaded a save, so this game is called off", true)
            return
        end
        save = number or save -- VISE may not know it right away
    end
    if Game.now >= next_note then
        next_note = Game.now + NOTE_EVERY
        local stats = Zombies.stats
        Host.log(string.format("%.0f s in: %d zombies, %d turned, %d evolved, %d people killed", Game.now - started_at, #Zombies.list, stats.turned, stats.evolved, stats.killed))
    end
    if Game.now >= next_scan then
        next_scan = Game.now + SCAN_EVERY
        Zombies.scan(player)
        run("scanned", player)
    end
    if Outbreak.phase ~= "off" and Game.now >= next_think then
        next_think = Game.now + THINK_EVERY
        Zombies.think(player)
        run("thought", player)
    end
end

return Outbreak
end

parts["core/pantry"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Vending machines sell water and snacks for points while a mode with a shop is on. Each one has a single
-- thing left per round.

local Game = require("@/core/game")
local Host = require("@/host")
local Notices = require("@/ui/notices")

local MACHINES = {
    { model = "prop_am_vending_water_01a", does = "water" },
    { model = "prop_am_vending_soda_01a", does = "water" },
    { model = "prop_am_vending_soda_02a", does = "water" },
    { model = "prop_vendingmachine_drink", does = "water" },
    { model = "prop_am_vending_snacks_01a", does = "food" },
    { model = "prop_vendingmachine_snack", does = "food" },
}
local WORDS = { water = "WATER", food = "FOOD" }
local LOOK_EVERY = 0.5
local REACH = 2.0 -- metres
local SAME = 1.0 -- metres; a machine this close to an empty one is that one

type Machine = { ped: string, does: string, x: number, y: number, z: number }

local Pantry = {}

local near: Machine? = nil
local prompt: number? = nil
local empty: { Machine } = {}
local next_look = 0.0
local other: { x: number, y: number, z: number }? = nil

local function forget()
    if prompt ~= nil then
        Host.remove_prompt(prompt)
        prompt = nil
    end
    near = nil
end

-- A machine there is somebody else's; nil when there is none.
function Pantry.not_at(place: { x: number, y: number, z: number }?)
    other = place
end

local function is_empty(x: number, y: number, z: number): boolean
    if other ~= nil and Game.distance(x, y, z, other.x, other.y, other.z) < SAME * 3 then
        return true
    end
    for _, e in empty do
        if Game.distance(x, y, z, e.x, e.y, e.z) < SAME then
            return true
        end
    end
    return false
end

local function find(px: number, py: number, pz: number): Machine?
    for _, machine in MACHINES do
        local object = Game.call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", px, py, pz, REACH, Host.model_hash(machine.model), 0, false)
        if Game.exists(object) then
            local x, y, z = Game.position(object)
            if x ~= nil and not is_empty(x, y, z) then
                return { ped = object, does = machine.does, x = x, y = y, z = z }
            end
        end
    end
    return nil
end

-- Every frame. `price` gives what a thing costs, `buy` tries to sell it and says whether that worked.
function Pantry.tick(player: string, price: (string) -> number, buy: (string) -> boolean)
    if near ~= nil and prompt ~= nil and Host.prompt_pressed(prompt) and buy(near.does) then
        table.insert(empty, near)
        forget()
        return
    end
    if Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    local x, y, z = Game.position(player)
    local found = if x ~= nil and not Game.in_vehicle(player) then find(x, y, z) else nil
    if found == nil then
        forget()
    elseif near == nil or near.ped ~= found.ped then
        forget()
        near = found
        prompt = Host.new_prompt(found.ped, string.format("%s: %d POINTS", WORDS[found.does], price(found.does)))
        if prompt == nil then
            Notices.say("This VISE cannot show the button for the machine")
        end
    end
end

-- Fills the machines again.
function Pantry.restock()
    table.clear(empty)
    forget()
end

return Pantry
end

parts["core/pause"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The game waits while the settings are open: its time all but stops, you do not act on what you press, and our own
-- clock stands still too. Whatever closes the settings, or stops them, puts it all back.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Settings = require("@/core/settings")
local View = require("@/core/joined_2")("core/view")

local SLOWEST = 0.01 -- how fast time goes; the game locks up at 0
local AGAIN_EVERY = 0.5 -- seconds; the game's own menus put time back
local LOST_AFTER = 1.0 -- seconds without a sign of the settings, after which the game goes on by itself
-- What you could still do with the mouse, the keyboard or a pad. The kit takes the buttons that the settings use.
local ACTIONS = { "ATTACK", "ATTACK2", "AIM", "MELEE_ATTACK", "MELEE_ATTACK_LIGHT", "MELEE_ATTACK_HEAVY", "MELEE_BLOCK", "SELECT_WEAPON", "TOGGLE_HOLSTER", "RELOAD", "JUMP", "SPRINT", "ENTER", "COVER", "PHONE", "DUCK", "CONTEXT", "VEH_ATTACK", "VEH_AIM", "VEH_ACCELERATE", "VEH_BRAKE", "VEH_MOVE_LR", "VEH_MOVE_UD", "VEH_EXIT", "VEH_HORN", "LOOK_BEHIND" }
local MOUSE_ACTIONS = { "ATTACK", "ATTACK2", "AIM", "MELEE_ATTACK", "MELEE_ATTACK_LIGHT", "MELEE_ATTACK_HEAVY", "VEH_ATTACK", "VEH_AIM", "NEXT_WEAPON", "PREV_WEAPON" }
local FIGHTS = { "ATTACK", "ATTACK2", "RELOAD", "MELEE_ATTACK", "MELEE_ATTACK_LIGHT", "MELEE_ATTACK_HEAVY", "MELEE_BLOCK", "MELEE_GRAPPLE", "MELEE_GRAPPLE_ATTACK", "MELEE_COUNTER" }
local LOOKS = { "LOOK_LR", "LOOK_UD" }

Settings.switch({ tab = "Display", key = "menu_pauses", label = "Game waits in this menu", help = "Off lets you watch what a change does.", default = true })

local cfg = Settings.values

local Pause = {}

local on = false
local took_control = false
local you = ""
local weapon: number? = nil -- in your hands as the settings opened; the wheel that scrolls them may change it
local seen_at, again_at = 0.0, 0.0

-- While view.luau holds the view, the controls that turn it stay on: a blocked one always reads 0, and the mouse part
-- needs to know how far it was pushed.
local function block(actions: { string })
    for _, action in actions do
        Game.call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, Host.hash("INPUT_" .. action), true)
    end
end

local shop_has, shop_at = false, 0.0 -- the shop took your hands, and when it was last seen open

local function hands_back()
    if shop_has then
        shop_has = false
        Game.call("PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", 0, 1, 0)
    end
end

-- Every frame, with whether Bob's shop is open. Its arrow keys do not pull out the phone then, and you stand still, so
-- that nobody hits Bob: blocking the attack keys alone did not stop that. `may_fight` leaves you your hands and legs, for
-- when a zombie is close.
function Pause.shopping(open: boolean, may_fight: boolean)
    if not open then
        hands_back()
        return
    end
    block({ "PHONE" })
    shop_at = Host.seconds() or shop_at
    if may_fight or on then
        hands_back()
        return
    end
    block(FIGHTS)
    if not shop_has and Game.call("PLAYER::IS_PLAYER_CONTROL_ON", "i32->b", 0) ~= false then
        shop_has = true
        Game.call("PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", 0, 0, 0)
    end
end

-- Every frame in photo mode: the keys that fly the camera do not walk you about.
function Pause.stand_still()
    block({ "MOVE_LR", "MOVE_UD" })
    block(ACTIONS)
end

function Pause.on(): boolean
    return on
end

local function in_hands(): number?
    local held = if Game.exists(you) then Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", you) else nil
    return if type(held) == "number" and held ~= 0 then held else nil
end

-- Lets the game go on. Harmless when it was not waiting.
function Pause.release()
    if not on then
        return
    end
    on = false
    Game.call("MISC::SET_TIME_SCALE", "f32->", 1.0)
    if took_control then
        took_control = false
        Game.call("PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", 0, 1, 0)
    end
    local now_held = in_hands()
    if weapon ~= nil and now_held ~= nil and now_held ~= weapon then
        Game.call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", you, weapon, true, 0, false, false, 0)
        Host.log("the wheel changed your weapon behind the settings, so the old one is back")
    end
    weapon = nil
end

-- Every frame, with whether the settings are open. Returns the real seconds since the last frame while the game waits.
function Pause.tick(open: boolean): number
    local now = Host.seconds()
    if not open or now == nil or not cfg.menu_pauses then
        Pause.release()
        if open and cfg.menu_mouse then -- the mouse is for the settings then, and the rest goes on
            block(MOUSE_ACTIONS)
            if not View.holds() then
                block(LOOKS)
            end
        end
        return 0
    end
    local step = if on then math.clamp(now - seen_at, 0, 0.1) else 0
    seen_at = now
    if not on then
        hands_back()
        on, again_at = true, now
        you = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        weapon = in_hands()
        if Game.call("PLAYER::IS_PLAYER_CONTROL_ON", "i32->b", 0) ~= false then -- a story scene may have taken it already
            took_control = true
            Game.call("PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", 0, 0, 0)
        end
    end
    if now >= again_at then
        again_at = now + AGAIN_EVERY
        Game.call("MISC::SET_TIME_SCALE", "f32->", SLOWEST)
    end
    block(ACTIONS)
    if not View.holds() then
        block(LOOKS)
    end
    return step
end

-- From the other part of the mod: lets go when the one that holds the settings has stopped running.
function Pause.watch()
    local now = Host.seconds()
    if on and now ~= nil and now - seen_at > LOST_AFTER then
        Pause.release()
        Host.problem("the settings stopped while the game waited for them, so it goes on")
    end
    if shop_has and now ~= nil and now - shop_at > LOST_AFTER then
        hands_back()
    end
end

Events.on("unload", function()
    hands_back()
    Pause.release()
end)

return Pause
end

parts["core/pickups"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Things lying about for you to walk over. Each one gives off a little cloud and has a mark on the map.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Objects = require("@/core/joined")("core/objects")
local Puffs = require("@/core/joined_screens")("ui/puffs")

local REACH = 2.0 -- metres
local HEIGHT = 3.0 -- metres up or down that still count as the same floor
local SEEN_FROM = 60.0
local APPEARS_AT = 60.0 -- the object is only made this close to you, because further off the ground may not be there
local LOOK_EVERY = 0.1
local PUFF_EVERY = 0.4

type Pickup = {
    x: number,
    y: number,
    z: number,
    model: string?, -- without one there is only its cloud, and what the caller draws
    color: { number }, -- of its cloud
    on_map: { color: number, scale: number }?, -- its mark, in place of the usual one
    unmarked: boolean?, -- true: none at all
    on_take: (Pickup) -> boolean, -- false leaves it lying there
    object: Objects.Object?,
    mark: number?,
}

local Pickups = {}

local list: { Pickup } = {}
local marks = Host.new_map_marks()
local next_look = 0.0
local next_puff = 0.0

-- Needs x, y, z (on the ground), color and on_take, and mostly a model.
function Pickups.add(spec: any): Pickup
    local p = table.clone(spec) :: Pickup
    if not p.unmarked then
        p.mark = marks:add_coord_blip(p.x, p.y, p.z, p.on_map or { color = Host.MARK_YELLOW, scale = 0.9 })
    end
    table.insert(list, p)
    return p
end

function Pickups.remove(p: Pickup)
    local at = table.find(list, p)
    if at == nil then
        return
    end
    table.remove(list, at)
    if p.mark ~= nil then
        marks:remove_blip(p.mark)
    end
    if p.object ~= nil then
        Objects.remove(p.object)
    end
end

function Pickups.clear()
    for i = #list, 1, -1 do
        Pickups.remove(list[i])
    end
end

Events.on("tick", function()
    marks:tick()
    if #list == 0 then
        return
    end
    for _, p in list do
        if p.object ~= nil then
            Objects.settle(p.object)
        end
    end
    if Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local puff = Game.now >= next_puff
    if puff then
        next_puff = Game.now + PUFF_EVERY
    end
    for _, p in table.clone(list) do
        local flat = Game.distance(x, y, 0, p.x, p.y, 0)
        if p.model ~= nil and p.object == nil and flat < APPEARS_AT then
            p.object = Objects.create(p.model :: string, p.x, p.y, p.z)
        end
        if puff and flat < SEEN_FROM then
            Puffs.add({ x = p.x, y = p.y, z = p.z + 0.4, size = 0.6, thick = 0.8, color = p.color })
        end
        if flat <= REACH and math.abs(z - p.z) <= HEIGHT and not Game.dead(player) and p.on_take(p) then
            Pickups.remove(p)
        end
    end
end)
Events.on("ended", Pickups.clear)
Events.on("unload", function()
    Pickups.clear()
    marks:cleanup()
end)

return Pickups
end

parts["core/planks"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Nails wooden planks across a door or window. It feels for the wall, the glass or the closed door in front of you, or for
-- both sides of an open doorway, and works out from the size of the model how a plank has to be turned to lie across it.

local Game = require("@/core/game")
local Host = require("@/host")
local Objects = require("@/core/joined")("core/objects")
local Settings = require("@/core/settings")

local MODELS = { "prop_am_wood_plank_01a", "prop_am_wood_plank_01b", "prop_am_wood_plank_ky35_01a", "prop_am_wood_plank_ky35_02a", "prop_am_ld_mission_plank_01a", "prop_am_wood_plank_ky35_01b" }
local SHORTEST, LONGEST = 1.1, 3.2 -- metres that a plank may be long
local BROADEST, THICKEST = 0.45, 0.16
local GOOD_LENGTH = 1.8 -- a door and a bit
local REACH = 1.7 -- metres in front of you
local STEP = 0.1
local TO_THE_SIDE = 1.3 -- metres from the middle to a side of an open doorway
local NARROWEST = 0.6
local OFF_THE_WALL = 0.03
local OPEN_SPOT = 1.1 -- metres in front of you when there is nothing to nail them to
local LOWEST, HIGHEST = -0.55, 0.8 -- from the middle of your body
local CROOKED = 0.09 -- radians at most, one way and then the other
local ANYTHING = 1 + 16 + 64 -- the world, objects and glass
local SOLID_GLASS = 4
local FOUND_WITHIN = 0.15
local FALLS_AFTER, FALLS = 0.5, 1.2 -- seconds after which one may have dropped, and metres from its place to look for it then
local FIND_FOR = 5.0

type Plank = { object: Objects.Object, turn: { number }, x: number, y: number, z: number }
type Wood = { model: string, size: { number }, middle: { number }, long: number, thin: number, broad: number }

local cfg = Settings.values
local wood: Wood? = nil
local Planks = {}

local function each_model(fn: (any) -> ())
    for _, model in MODELS do
        local hash = Host.model_hash(model)
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", hash) == true then
            fn(hash)
        end
    end
end

-- Their sizes are only known once they are loaded, so ask early.
function Planks.load()
    wood = nil
    each_model(function(hash)
        Game.call("STREAMING::REQUEST_MODEL", "u64->", hash)
    end)
end

function Planks.unload()
    each_model(function(hash)
        Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", hash)
    end)
end

-- The plank that is closest to a good length.
local function choose(): Wood?
    if wood ~= nil then
        return wood
    end
    local off = math.huge
    for _, model in MODELS do
        local hash = Host.model_hash(model)
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", hash) ~= true or Game.call("STREAMING::HAS_MODEL_LOADED", "u64->b", hash) ~= true then
            continue
        end
        local low, high = buffer.create(16), buffer.create(16)
        Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", hash, low, high)
        local size, middle, order = {}, {}, { 1, 2, 3 }
        for axis = 1, 3 do
            local a, b = buffer.readf32(low, axis * 4 - 4), buffer.readf32(high, axis * 4 - 4)
            size[axis], middle[axis] = b - a, (a + b) / 2
        end
        table.sort(order, function(a, b)
            return size[a] < size[b]
        end)
        local thin, broad, long = order[1], order[2], order[3]
        Host.log(string.format("planks: %s is %.2f by %.2f by %.2f m", model, size[1], size[2], size[3]))
        if size[long] >= SHORTEST and size[long] <= LONGEST and size[broad] <= BROADEST and size[thin] <= THICKEST and size[thin] > 0 and math.abs(size[long] - GOOD_LENGTH) < off then
            off = math.abs(size[long] - GOOD_LENGTH)
            wood = { model = model, size = size, middle = middle, long = long, thin = thin, broad = broad }
        end
    end
    return wood
end

-- Where a line first meets something, and which way that faces.
local function feel(player: string, x: number, y: number, z: number, dx: number, dy: number, far: number): (number?, number, number)
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", x, y, z, x + dx * far, y + dy * far, z, ANYTHING, player, SOLID_GLASS)
    if type(test) ~= "number" or test == 0 then
        return nil, 0, 0
    end
    local hit, at, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    if Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, at, normal, entity, false) ~= 2 or buffer.readi32(hit, 0) == 0 then
        return nil, 0, 0
    end
    local away = (buffer.readf32(at, 0) - x) * dx + (buffer.readf32(at, 4) - y) * dy
    return math.clamp(away, 0, far), buffer.readf32(normal, 0), buffer.readf32(normal, 4)
end

-- The middle of the place to board up, and the way it is looked at.
local function opening(player: string, x: number, y: number, z: number, fx: number, fy: number): (number, number, number, number, string)
    local away, nx, ny = feel(player, x, y, z, fx, fy, REACH)
    if away ~= nil then
        local flat = math.sqrt(nx * nx + ny * ny)
        if flat > 0.7 and -(nx * fx + ny * fy) / flat > 0.5 then -- square to the wall, not to you
            return x + fx * away, y + fy * away, -nx / flat, -ny / flat, "on something solid"
        end
        return x + fx * away, y + fy * away, fx, fy, "on something solid"
    end
    local rx, ry = fy, -fx
    for i = 3, math.floor(REACH / STEP) do
        local px, py = x + fx * i * STEP, y + fy * i * STEP
        local right = feel(player, px, py, z, rx, ry, TO_THE_SIDE)
        local left = if right ~= nil then feel(player, px, py, z, -rx, -ry, TO_THE_SIDE) else nil
        if right ~= nil and left ~= nil and right + left >= NARROWEST then
            local aside = (right - left) / 2
            return px + rx * aside, py + ry * aside, fx, fy, "in a doorway"
        end
    end
    return x + fx * OPEN_SPOT, y + fy * OPEN_SPOT, fx, fy, "in the open"
end

local function cross(a: { number }, b: { number }): { number }
    return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
end

-- How to turn a model so that its long side lies along `along` and its thin side points along `into`: about x, y and z in
-- radians, as the game takes them (first about y, then x, then z). Also where its axes end up.
function Planks.turn(long: number, thin: number, along: { number }, into: { number }): ({ number }, { { number } })
    local axes: { { number } } = { {}, {}, {} }
    axes[long], axes[thin] = along, into
    local broad = 6 - long - thin
    local a, b = broad % 3 + 1, (broad + 1) % 3 + 1
    axes[broad] = cross(axes[a], axes[b])
    local ax, ay, az = axes[1], axes[2], axes[3]
    local pitch = math.asin(math.clamp(ay[3], -1, 1))
    if math.abs(ay[3]) > 0.9999 then -- standing on end: turning about y and about z is the same then
        return { pitch, 0, math.atan2(ax[2], ax[1]) }, axes
    end
    return { pitch, math.atan2(-ax[3], az[3]), math.atan2(-ay[1], ay[2]) }, axes
end

-- Puts them up in front of you. Returns them and where they are, or nothing when the game has no plank that fits.
function Planks.put_up(player: string, x: number, y: number, z: number, heading: number): ({ Plank }?, number, number)
    local w = choose()
    if w == nil then
        return nil, 0, 0
    end
    local cx, cy, fx, fy, how = opening(player, x, y, z, -math.sin(heading), math.cos(heading))
    local planks: { Plank } = {}
    local many = cfg.house_planks
    for i = 1, many do
        local up = if many == 1 then 0.2 else LOWEST + (HIGHEST - LOWEST) * (i - 1) / (many - 1)
        local tilt = (if i % 2 == 0 then -1 else 1) * CROOKED * (0.4 + 0.6 * math.random())
        -- A model that is long along x and thin along z would be on end here, where a tilt is easily read wrong.
        if w.broad == 2 then
            tilt = 0
        end
        local along = { fy * math.cos(tilt), -fx * math.cos(tilt), math.sin(tilt) }
        local turn, axes = Planks.turn(w.long, w.thin, along, { fx, fy, 0 })
        local out = OFF_THE_WALL + w.size[w.thin] / 2 + (i % 2) * 0.01
        local spot = { cx - fx * out, cy - fy * out, z + up }
        for axis = 1, 3 do -- the game places a model by its own zero point, which need not be its middle
            for n = 1, 3 do
                spot[n] -= axes[axis][n] * w.middle[axis]
            end
        end
        table.insert(planks, { object = Objects.create(w.model, spot[1], spot[2], spot[3]), turn = turn, x = spot[1], y = spot[2], z = spot[3] })
    end
    Host.log(string.format("safehouse: %d planks %s, %s", many, how, w.model))
    return planks, cx, cy
end

-- Every frame until each has appeared: turns it, and keeps it where it is.
function Planks.fix(planks: { Plank })
    for _, plank in planks do
        local object = plank.object
        if object.handle == nil and Game.now - object.since < FIND_FOR then
            local handle = Objects.find(object, if Game.now - object.since > FALLS_AFTER then FALLS else FOUND_WITHIN)
            for _, other in planks do
                if other.object.handle == handle then
                    handle = nil -- that one has its place already
                    break
                end
            end
            if handle ~= nil then
                object.handle = handle
                Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", handle, true)
                Game.call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", handle, plank.turn[1], plank.turn[2], plank.turn[3], 2, true)
                Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", handle, plank.x, plank.y, plank.z, false, false, false, 0.0)
            end
        end
    end
end

function Planks.take_down(planks: { Plank })
    for _, plank in planks do
        Objects.remove(plank.object)
    end
end

return Planks
end

parts["core/pocket"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What you buy from Bob for a bad moment stays in your pocket until you want it, and what is at work shows above the
-- scorecard with the time it has left.

local Drops = require("@/core/joined")("core/drops")
local Events = require("@/core/events")
local Fit = require("@/core/joined_screens")("ui/fit")
local Game = require("@/core/game")
local Gear = require("@/core/joined")("core/gear")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Settings = require("@/core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Stage = require("@/ui/stage")
local UseKey = require("@/core/joined_2")("core/use_key")

local KEEPS = { adrenaline = true, fan = true, breath = true } -- what is worth waiting with
local MOST = 3 -- of a kind
local WIDEST = 420 -- as wide as the scorecard

Settings.switch({ tab = "Rounds", key = "keep_bought", label = "Keep adrenaline for later", help = "The fan and Big Breath too. Use them with the \"Do it\" key. Off: they work when you buy them.", default = true })

local cfg = Settings.values
local kit = Host.screens

local Pocket = {}

local held: { { item: any, count: number } } = {}

function Pocket.count(does: string): number
    for _, h in held do
        if h.item.does == does then
            return h.count
        end
    end
    return 0
end

function Pocket.clear()
    table.clear(held)
end

-- Hands over something Bob sells, into your pocket if it is for later. The same answers as Gear.give.
function Pocket.give(item: any, player: string): (boolean, string)
    if not KEEPS[item.does] or not cfg.keep_bought then
        return Gear.give(item, player)
    end
    local mine: any = nil
    for _, h in held do
        if h.item.does == item.does then
            mine = h
        end
    end
    if mine == nil then
        mine = { item = item, count = 0 }
        table.insert(held, mine)
    elseif mine.count >= MOST then
        return false, "Your pockets are full of those"
    end
    mine.count += 1
    return true, string.format("In your pocket. %s or D-pad left to use it", UseKey.name())
end

-- One that would be wasted stays in your pocket.
local function use(h: any): string
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) or Game.dead(player) then
        return ""
    end
    local worked, words = Gear.give(h.item, player)
    Host.log(string.format("used: %s, %s", h.item.name, if worked then "worked" else "not now: " .. words))
    if worked then
        h.count -= 1
        if h.count <= 0 then
            table.remove(held, table.find(held, h))
        end
        Sounds.at("pop.wav", player)
    end
    Notices.say(h.item.name .. ": " .. words)
    return words
end

-- Call every frame while there is something to use it for.
function Pocket.tick()
    if #held == 0 or not UseKey.pressed() then
        return
    elseif #held == 1 or kit == nil then
        use(held[1])
        return
    end
    local items = {}
    for _, h in held do
        table.insert(items, { name = h.item.name, help = h.item.help, held = h })
    end
    Shop.open({
        title = "Your pockets",
        items = items,
        price = function(item)
            return "x" .. item.held.count
        end,
        buy = function(item)
            Shop.close()
            return use(item.held)
        end,
    })
end

local function words(): string
    local list = {}
    for _, h in held do
        table.insert(list, if h.count > 1 then string.format("%s x%d", h.item.name, h.count) else h.item.name)
    end
    return UseKey.name() .. ":  " .. table.concat(list, ", ")
end

if kit ~= nil then
    Stage.hud(function()
        if kit.busy() then
            return
        end
        local top = Drops.bars_top()
        local right = kit.draw.width() - 24
        local left, whole = Gear.rush()
        if left > 0 then
            local text = string.format("ADRENALINE  %d", math.ceil(left))
            local wide = kit.draw.measure(text, 26, "heavy") + 28
            top -= 50
            kit.draw.rect(right - wide, top, wide, 44, Look.INK)
            kit.draw.rect(right - wide, top + 38, wide * math.clamp(left / whole, 0, 1), 6, Look.RED)
            kit.draw.text(text, right - wide + 14, top + 5, { size = 26, face = "heavy", color = Look.CREAM })
        end
        if #held > 0 then
            local text = words()
            local size, wide = Fit.size(text, 24, "bold", WIDEST - 28)
            top -= 50
            kit.draw.rect(right - wide - 28, top, wide + 28, 44, Look.INK)
            kit.draw.text(text, right - wide - 14, top + 22 - size * 0.6, { size = size, face = "bold", color = Look.YELLOW })
        end
    end)
end

Events.on("unload", Pocket.clear)

return Pocket
end

parts["core/ride"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The vehicle a mode is about, such as the van of the Clean-Up Crew. It is put on a street and marked on the
-- map, and becomes yours when you get in. When the game has none of its models, the next vehicle you get into
-- will do.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Vehicles = require("@/core/joined_2")("core/vehicles")

local APPEARS_AT = 80.0 -- metres
local CLOSE = 25.0 -- metres from where it was put; whatever you get into there is the one
local LOOK_EVERY = 0.25
local STANDS_WITHIN = 8.0 -- metres from where it was put
local STAYS_IN = 215 -- the game's number for a ped nobody can pull out of a vehicle
local DOOR_ASIDE, DOOR_AHEAD = 5.5, 3.0 -- metres
local EXIT_KEY, EXIT_BUTTON, EXIT_CONTROL = "F", "Y", "INPUT_VEH_EXIT"
local HORN_KEY, HORN_CONTROL = "N", "INPUT_VEH_HORN"
local MEANT_TO = 12.0 -- seconds between the key and being out: from the wheel of a bus it is a walk to the door
local PULLED = 3.0 -- seconds after being out in which you are put back
local BESIDE = 6.0 -- metres: next to it
local ANOTHER_AFTER = 60.0 -- seconds without anyone finding it before there is a new one

local Ride = {}

Ride.vehicle = nil :: string? -- once you have been in it
Ride.standing = nil :: string? -- it waits for you, once the game has made it

local wanted = false
local any_will_do = false
local order: { most_seats: boolean, models: { string }, x: number, y: number, z: number, heading: number }? = nil
local made_at: number? = nil
local made_model: string? = nil
local went_away = false -- you have been out of sight of where it was put
local came_in: string? = nil -- the vehicle you drove up in, which is not the one
local mark: number? = nil
local next_look = 0.0
local next_old = 0.0
local marks = Host.new_map_marks()
local inside_at, left_at = -100.0, -100.0 -- when you were last at the wheel, and last used the key to get out
local kept_out: { [string]: string } = {} -- who the doors are locked for
local pulls = 0
local horn_by: string? = nil -- what told that you use the horn

-- Those of games that are over, until you have left them. Else they pile up and block the road.
local old: { { vehicle: string, since: number, told: boolean? } } = {}
local made: { [string]: boolean } = {} -- the ones the mod put there
local OLD_FOR, OLD_AWAY = 50.0, 60.0 -- seconds and metres, both
local ours: string? = nil -- you sit in one of these already when the game starts

local function is_one_of(vehicle: any, models: { string }): boolean
    local model = string.upper(tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", vehicle)))
    for _, name in models do
        if string.upper(tostring(Host.model_hash(name))) == model then
            return true
        end
    end
    return false
end

-- The game crashes when a vehicle goes that was not made by a script, or that has people in it.
local function is_empty(vehicle: string): boolean
    for seat = -1, 7 do
        if Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", vehicle, seat) == false then
            return false
        end
    end
    return true
end

local function remove(vehicle: string)
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", vehicle, true, true)
    local handle = buffer.create(16)
    buffer.writestring(handle, 0, vehicle, 16)
    Game.gone[vehicle] = true
    Game.call("VEHICLE::DELETE_VEHICLE", "buf->", handle)
    Host.log("an old one is gone")
end

-- With `now` also those close by, but never the one you are in.
local function clear_old(player: string, now: boolean)
    local mine = if Game.in_vehicle(player) then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else nil
    local x, y = Game.position(player)
    for i = #old, 1, -1 do
        local o = old[i]
        if not Game.exists(o.vehicle) then
            made[o.vehicle] = nil
            table.remove(old, i)
        elseif o.vehicle ~= mine and x ~= nil then
            local ox, oy = Game.position(o.vehicle)
            if now or (Game.now - o.since > OLD_FOR and ox ~= nil and Game.distance(x, y, 0, ox, oy, 0) > OLD_AWAY) then
                if is_empty(o.vehicle) then
                    made[o.vehicle] = nil
                    table.remove(old, i)
                    remove(o.vehicle)
                else
                    o.since = Game.now -- looked at again later
                    if not o.told then
                        o.told = true
                        Host.log("an old one stays for now, because somebody is in it")
                    end
                end
            end
        end
    end
end

local function unmark()
    if mark ~= nil then
        marks:remove_blip(mark)
        mark = nil
    end
end

local flagged: string? = nil

local function hold_on(ped: string?)
    if flagged ~= nil and flagged ~= ped and Game.exists(flagged) then
        Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", flagged, STAYS_IN, false)
        Game.call("PED::_SET_PED_CAN_BE_PULLED_OUT_OF_VEHICLE", "h,b->", flagged, true)
    end
    flagged = ped
    if ped ~= nil then
        Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, STAYS_IN, true)
        Game.call("PED::_SET_PED_CAN_BE_PULLED_OUT_OF_VEHICLE", "h,b->", ped, false)
    end
end

-- `most_seats` takes the one of these models with the most seats for passengers, instead of the first.
function Ride.open(models: { string }, x: number, y: number, z: number, heading: number, most_seats: boolean?)
    Ride.close()
    wanted, any_will_do = true, false
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) then
        hold_on(player)
    end
    if Game.exists(player) and Game.in_vehicle(player) then
        came_in = Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false)
        if Game.valid(came_in) and is_one_of(came_in, models) then
            ours, came_in = came_in, nil
        end
    end
    if Game.exists(player) then
        clear_old(player, true)
    end
    order = { most_seats = most_seats == true, models = models, x = x, y = y, z = z, heading = math.atan2(math.sin(heading), math.cos(heading)) }
    went_away = false
    mark = marks:add_coord_blip(x, y, z, { color = Host.MARK_YELLOW, scale = 1.3 })
end

function Ride.close()
    for _, vehicle in { Ride.vehicle or false, Ride.standing or false } do
        if vehicle and made[vehicle] then
            local known = false
            for _, o in old do
                known = known or o.vehicle == vehicle
            end
            if not known then
                table.insert(old, { vehicle = vehicle, since = Game.now })
            end
        end
    end
    ours = nil
    wanted = false
    hold_on(nil)
    inside_at, left_at, pulls = -100.0, -100.0, 0
    table.clear(kept_out)
    Ride.vehicle, Ride.standing, order, made_at, made_model, came_in = nil, nil, nil, nil, nil, nil
    unmark()
end

-- Where it was put, or nil when there is none to look for.
function Ride.where(): (number?, number, number)
    if order == nil then
        return nil, 0, 0
    end
    return order.x, order.y, order.z
end

-- A place on the road next to its front door, for the test runs, or nil. Not on the street's own spot: it stands there.
-- The last value is the way to face it.
function Ride.door(): (number?, number, number, number)
    if order == nil then
        return nil, 0, 0, 0
    end
    local h = order.heading
    return order.x - math.cos(h) * DOOR_ASIDE - math.sin(h) * DOOR_AHEAD, order.y - math.sin(h) * DOOR_ASIDE + math.cos(h) * DOOR_AHEAD, order.z, h - math.pi / 2
end

-- Whether there is one to get into.
function Ride.is_there(): boolean
    local vehicle = Ride.vehicle or Ride.standing
    return vehicle ~= nil and Game.exists(vehicle)
end

-- Puts you at the wheel, for the test runs. False when there is none.
function Ride.sit(player: string): boolean
    if not Ride.is_there() then
        return false
    end
    if not Game.in_vehicle(player) then
        Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", player, Ride.vehicle or Ride.standing, -1)
    end
    return true
end

-- The way from somebody to it in radians, and how far it is, or nil when there is none.
function Ride.way_to(ped: string): (number?, number)
    local x, y = Game.position(ped)
    local vx, vy = nil, 0.0
    if Ride.is_there() then
        vx, vy = Game.position((Ride.vehicle or Ride.standing) :: string)
    end
    if x == nil or vx == nil then
        return nil, 0
    end
    return math.atan2(x - vx, vy - y), Game.distance(x, y, 0, vx, vy, 0)
end

-- You are at the wheel of it, or in one of its seats.
function Ride.is_in(ped: string): boolean
    return Ride.vehicle ~= nil and Game.in_vehicle(ped) and Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false) == Ride.vehicle
end

-- You stand next to it, or are in it.
function Ride.is_beside(ped: string): boolean
    local vehicle = Ride.vehicle or Ride.standing
    if vehicle == nil or not Game.exists(vehicle) then
        return false
    end
    local x, y, z = Game.position(ped)
    local vx, vy, vz = Game.position(vehicle)
    return x ~= nil and vx ~= nil and Game.distance(x, y, z, vx, vy, vz) < BESIDE
end

-- Locks its doors for one of them, so that the game does not let them open one.
function Ride.keep_out(ped: string)
    local vehicle = Ride.vehicle or Ride.standing
    if vehicle ~= nil and kept_out[ped] ~= vehicle and Game.exists(vehicle) then
        kept_out[ped] = vehicle
        Game.call("VEHICLE::_SET_VEHICLE_DOORS_LOCKED_FOR_PED", "h,h,b->", vehicle, ped, true)
    end
end

local function presses(key: string, control: string): boolean
    return Host.key_held(key) or Game.call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, Host.hash(control)) == true
end

-- You were at the wheel until just now, or somebody has you by the arm, and you did not get out yourself.
function Ride.was_pulled_out(player: string): boolean
    if Ride.vehicle == nil or not Game.exists(Ride.vehicle) or Game.now - inside_at > PULLED or Game.now - left_at < MEANT_TO then
        return false
    end
    return not Ride.is_in(player) or Game.call("PED::IS_PED_BEING_JACKED", "h->b", player) == true
end

function Ride.put_back(player: string)
    pulls += 1
    if pulls <= 5 then
        Host.log("pulled out of it, so you are put back at the wheel")
    end
    Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", player, Ride.vehicle, -1)
end

-- Whether you use its horn. The game does not always say so, so the key is asked too.
function Ride.honks(player: string): boolean
    local by = if Game.call("PED::_IS_PED_PRESSING_HORN", "h->b", player) == true then "the game" elseif Game.call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, Host.hash(HORN_CONTROL)) == true then "the control" elseif Host.key_held(HORN_KEY) then "the key" else nil
    if by ~= nil and horn_by ~= by then
        horn_by = by
        Host.log("the horn is known from " .. by)
    end
    return by ~= nil
end

-- Metres a second.
function Ride.speed(): number
    local speed = if Ride.vehicle ~= nil then Game.call("ENTITY::GET_ENTITY_SPEED", "h->f32", Ride.vehicle) else nil
    return if type(speed) == "number" then speed else 0
end

-- It has been yours and will not go any more.
function Ride.is_wrecked(): boolean
    local vehicle = Ride.vehicle
    return vehicle ~= nil and (not Game.exists(vehicle) or Game.call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", vehicle, false, false) == false)
end

local bring: () -> ()
function bring()
    local o = order :: any
    made_at, made_model, went_away = Game.now, nil, false
    if o.most_seats then
        Vehicles.by_seats(o.models, function(models)
            if order == o then
                o.models, o.most_seats = models, false
                bring()
            end
        end)
        return
    end
    for _, model in o.models do
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
            made_model = model
            Vehicles.create(model, o.x, o.y, o.z + 0.5, o.heading, function(made)
                if not made then
                    any_will_do = true
                end
            end)
            return
        end
    end
    Host.log("this game has none of: " .. table.concat(o.models, ", "))
    any_will_do = true
end

local function look(player: string)
    local o = order :: any
    local x, y = Game.position(player)
    if x == nil then
        return
    end
    local away = Game.distance(x, y, 0, o.x, o.y, 0)
    went_away = went_away or away > APPEARS_AT
    if ours ~= nil then
        if Game.exists(ours) and Game.in_vehicle(player) then
            Ride.vehicle, ours = ours, nil
            unmark()
            Host.log("you are in one already, so that is the one")
            Events.fire("got_ride", Ride.vehicle)
            return
        end
        ours = nil
    end
    if Ride.standing == nil and made_model ~= nil then
        Ride.standing = Vehicles.find(made_model, o.x, o.y, o.z, STANDS_WITHIN)
        if Ride.standing ~= nil then
            made[Ride.standing] = true
        end
    elseif Ride.standing ~= nil and not Game.exists(Ride.standing) then
        Ride.standing = nil
    end
    -- Another one only when the first is gone, or it would be made inside it.
    if away < APPEARS_AT and (made_at == nil or (went_away and Ride.standing == nil and Game.now - made_at > ANOTHER_AFTER)) then
        bring()
    end
    if Ride.vehicle == nil and Game.in_vehicle(player) then
        local vehicle = Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false)
        if made_at == nil or away >= CLOSE then
            came_in = vehicle
        end
        if Game.valid(vehicle) and (any_will_do or (away < CLOSE and vehicle ~= came_in)) then
            Ride.vehicle = vehicle
            unmark()
            Events.fire("got_ride", vehicle)
        end
    end
end

-- A few words for the player who does not have it yet.
function Ride.todo(what: string): string
    return if any_will_do then "Take any car or van" else "Get in " .. what
end

Events.on("tick", function()
    marks:tick()
    if #old > 0 and Game.now >= next_old then
        next_old = Game.now + 2
        local you = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(you) then
            clear_old(you, false)
        end
    end
    if wanted and Ride.vehicle ~= nil then
        local driver = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(driver) and Ride.is_in(driver) then
            inside_at = Game.now
            if presses(EXIT_KEY, EXIT_CONTROL) or Host.button_held(EXIT_BUTTON) then
                left_at = Game.now
            end
        end
        return
    end
    if not wanted or Ride.vehicle ~= nil or Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) then
        look(player)
    end
end)
Events.on("ended", Ride.close)
Events.on("unload", function()
    Ride.close()
    marks:cleanup()
end)

return Ride
end

parts["core/route"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The way to where a mode wants you, as the game's own destination: the same as putting the mark on the map yourself, so
-- the game draws the way. Your own mark is remembered and put back when the ride is over.
--
-- Version 49 drew a second route, as missions do (VISE's start_gps_route). That crashed the game: don't go back to it.

local Game = require("@/core/game")
local Host = require("@/host")

local SAME = 30.0 -- meters; the game may move a mark a little, to a road
local LOOK_AFTER = 1.5 -- seconds until the game has surely taken a new mark
local LOOK_EVERY = 1.0

type Place = { x: number, y: number, z: number }

local Route = {}

local ours: Place? = nil -- where our mark stands; nil when there is none of ours
local yours: Place? = nil -- your own mark from before
local shown: string? = nil -- the place asked for last, also when you have changed the mark since
local look_at: number? = nil
local first_look = false

local function mark(): Place?
    if Game.call("MAP::IS_WAYPOINT_ACTIVE", "->b") ~= true then
        return nil
    end
    local x, y, z = Game.call("MAP::_GET_WAYPOINT_COORDS", "->v3")
    if type(x) ~= "number" or type(y) ~= "number" then
        return nil
    end
    return { x = x, y = y, z = z or 0.0 }
end

local function put(at: Place)
    Game.call("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32,f32,i32->", at.x, at.y, at.z, 0)
end

local function same(a: Place, b: Place): boolean
    return Game.distance(a.x, a.y, 0, b.x, b.y, 0) <= SAME
end

function Route.clear()
    if shown == nil then
        return
    end
    local now = mark()
    if ours ~= nil and now ~= nil and same(now, ours) then
        if yours ~= nil then
            put(yours)
            Host.log("route: your own mark is back")
        else
            Game.call("MAP::SET_WAYPOINT_OFF", "->")
            Host.log("route: the mark is off")
        end
    elseif ours ~= nil and now == nil and yours ~= nil then
        put(yours) -- the game takes a mark off when you get there
        Host.log("route: your own mark is back")
    end
    ours, yours, shown, look_at = nil, nil, nil, nil
end

-- You can take our mark off, or put your own somewhere else. Then it stays that way until the next place.
local function look()
    look_at = Game.now + LOOK_EVERY
    local now = mark()
    local fine = ours ~= nil and now ~= nil and same(now, ours)
    if first_look then
        first_look = false
        Host.log(if fine then "route: the map shows the way" else "route: the map did not take the mark")
    end
    if not fine and now ~= nil then
        ours, yours = nil, now
    end
    if not fine then
        look_at = nil
    end
end

-- Call it as often as you like: it only does something when the place is another one.
function Route.to(x: number, y: number, z: number)
    local place = string.format("%.1f %.1f", x, y)
    if place == shown then
        if look_at ~= nil and Game.now >= look_at then
            look()
        end
        return
    end
    local now = mark()
    if now ~= nil and (ours == nil or not same(now, ours)) then
        yours = now
    end
    shown = place
    ours = { x = x, y = y, z = z }
    Host.log("route: the mark goes to " .. place)
    put(ours :: Place)
    first_look = true
    look_at = Game.now + LOOK_AFTER
end

return Route
end

parts["core/score"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What the scorecards count for every mode: your kills, the people you save, the time, and best scores.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Hits = require("@/core/hits")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Presets = require("@/core/presets")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local Score = {}

Score.kills = 0
Score.melee = 0
Score.headshots = 0
Score.easy = false -- something is on that makes it easier, so nothing counts for good
Score.practice = false -- a test run, so nothing counts for good either
Score.last = 0 -- the score the mode came up with at the end
Score.extra = 0 -- points for special ones, which count in every mode
Score.saved = 0 -- people who got away because of you
Score.freed = 0 -- those of them that a zombie had hold of, which is what counts for points

local CLOSE_CALL = 12.0 -- metres between a zombie and whoever it is after, for its death to save them

Settings.switch({ tab = "Victims", key = "chased_saved", label = "Chased ones count as saved", help = "Kill a zombie that is close behind somebody. Points are only for those it had hold of.", default = true })

local began = 0.0
local level, level_changes = "", 0 -- the preset it began with
local rescued: { [string]: boolean } = {}

Events.on("starting", function()
    Score.kills, Score.melee, Score.headshots, Score.saved = 0, 0, 0, 0
    Score.easy, Score.last, Score.extra, Score.freed = false, 0, 0, 0
    began = Game.now
    level, level_changes = Presets.score_key(), Presets.changes
    table.clear(rescued)
end)

function Score.seconds(): number
    return math.floor(Game.now - began)
end

-- The same as "2:05".
function Score.time(): string
    local seconds = Score.seconds()
    return string.format("%d:%02d", seconds // 60, seconds % 60)
end

-- The preset this counts for. Changing something on the way makes it Custom.
function Score.level(): string
    return if Presets.changes == level_changes then level else "Custom"
end

local function number(key: string): number?
    local saved = Host.load(key)
    return if type(saved) == "number" then saved else nil
end

-- Compares a result with the best one on this preset, and saves it when it is better. Returns the best so far and
-- whether this one beat it. The best of all presets is kept under the key itself, for unlocks.luau.
function Score.best(key: string, value: number): (number, boolean)
    local own = key .. "@" .. Score.level()
    if number(key .. "@Mid") == nil and number(key) ~= nil then
        Host.save(key .. "@Mid", number(key)) -- from before there were presets
    end
    local before = number(own) or 0
    Score.last = value
    if value > before and not Score.easy and not Score.practice then
        Host.save(own, value)
        if value > (number(key) or 0) then
            Host.save(key, value)
        end
        return value, true
    end
    return before, false
end

-- A mode was won, or as good as that. The two hard presets have something to unlock.
function Score.beat_it()
    if Score.easy or Score.practice then
        return
    end
    local on = Score.level()
    if on == "Hardcore" or on == "Have Fun Dyin" then
        Host.save("beat_hardcore", true)
    end
    if on == "Have Fun Dyin" then
        Host.save("beat_have_fun_dyin", true)
    end
end

-- Remembers for good that something was done, such as "won_hunt". unlocks.luau goes by these.
function Score.did(key: string)
    if not Score.easy and not Score.practice then
        Host.save(key, true)
        if string.find(key, "won_", 1, true) ~= nil then
            Score.beat_it()
        end
    end
end

local function save(ped: string): boolean
    if rescued[ped] or Zombies.is_zombie(ped) then
        return false
    end
    rescued[ped] = true
    Score.saved += 1
    return true
end

-- Somebody it was about to catch.
local function save_chased(z)
    local target = z.target
    if not Settings.values.chased_saved or target == nil or table.find(Zombies.people(), target) == nil or not Game.exists(target) or Game.dead(target) then
        return
    end
    local x, y, height = Game.position(z.ped)
    local tx, ty, tz = Game.position(target)
    if x ~= nil and tx ~= nil and Game.distance(x, y, height, tx, ty, tz) <= CLOSE_CALL then
        save(target)
    end
end

Events.on("died", function(z, cause)
    if cause ~= "shot" then
        return
    end
    local kill = Hits.kill(z, Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if kill ~= nil then
        Score.kills += 1
        Score.melee += if kill.melee then 1 else 0
        Score.headshots += if kill.headshot then 1 else 0
        save_chased(z)
        Events.fire("killed", z, kill)
        if z.worth > 0 then
            Score.extra += z.worth
            Notices.say(string.format("Jackpot! %d points", z.worth))
        end
    end
end)
Events.on("result", function(result)
    result.level = Score.level()
end)
local freed: { [string]: boolean } = {}
Events.on("starting", function()
    table.clear(freed)
end)
Events.on("saved", function(ped)
    save(ped)
    if not freed[ped] and not Zombies.is_zombie(ped) then
        freed[ped] = true
        Score.freed += 1
    end
end)

return Score
end

parts["core/shield"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- How a zombie is kept from dying of bullets, so that what a bullet does is up to us.
--
-- The hard way is the game's own protection: the bullet does nothing at all, and nobody bleeds. The other way lets it
-- hit like any bullet, with the game's own blood, and takes nearly all of its harm away. If that turns out not to work
-- in a game, the hard way comes back by itself; "Bullets really hit" on the Display page switches it off by hand.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Shots = require("@/core/joined_2")("core/shots")

local PROOF_BULLET = 0x1 -- the game's bit for bullets
local TYPES = { 4, 5 } -- the game's damage types: bullets, and rubber ones
local NO_CRITICAL_HITS = 209 -- the game's flag: a shot in the head is not the end by itself
local PART = 0.01 -- of the harm; with none at all the game might not count it as a hit
local SCRATCH = 5 -- health; what a bullet may still take, and what we give back
local JUST_NOW = 0.3 -- seconds after your bullet hit
local LEAKS = 2 -- bullets that did real harm before the hard way comes back
local LOGGED = 6

local cfg = Rules.values
local soft: { [string]: boolean } = {} -- those that bullets really hit
local struck: { [string]: number } = {}
local leaks, noted = 0, 0
local listeners: { () -> () } = {}

local Shield = {}

Settings.switch({ tab = "Display", key = "real_hits", label = "Bullets really hit", help = "Brings the game's own blood. Off, zombies only stagger. They die of the same things.", default = true })

-- Whether bullets go in. Without the game's blood there is no reason for it.
function Shield.real(): boolean
    return cfg.real_hits and leaks < LEAKS and cfg.blood ~= "None" and cfg.blood ~= "Cartoony"
end

-- Protects one from bullets, or stops doing so.
function Shield.set(ped: string, on: boolean)
    local real = on and Shield.real()
    Game.call("ENTITY::SET_ENTITY_PROOFS", "h,u32,b->", ped, if on and not real then PROOF_BULLET else 0, false)
    if real or soft[ped] then
        for _, kind in TYPES do
            Game.call("PED::_SET_PED_DAMAGE_TYPE_MODIFIER", "h,i32,f32->", ped, kind, if real then PART else 1.0)
        end
        Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, NO_CRITICAL_HITS, real)
    end
    soft[ped] = if real then true else nil
end

-- Your bullet has just hit it.
function Shield.struck(ped: string)
    if soft[ped] then
        struck[ped] = Game.now
    end
end

local function changed()
    for _, fn in listeners do
        fn()
    end
end

-- Whether health it has just lost is only what is left of your bullet, which does not count.
function Shield.absorbs(ped: string, lost: number): boolean
    if not soft[ped] or struck[ped] == nil or Game.now - struck[ped] > JUST_NOW then
        return false
    elseif noted < LOGGED then
        noted += 1
        Host.log(string.format("real hit: the bullet took %d health", lost))
    end
    Game.call("ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", ped) -- or what others do to it next would count as yours
    if lost > SCRATCH then
        Shield.leaked("your bullet took " .. lost)
        return false
    end
    return true
end

-- A bullet did real harm although it should not.
function Shield.leaked(why: string)
    if not Shield.real() then
        return
    end
    leaks += 1
    Host.log("real hits: " .. why .. (if leaks < LEAKS then "" else ", so zombies are fully protected from bullets again and the game shows less blood"))
    if leaks >= LEAKS then
        changed()
    end
end

Events.on("died", function(z, cause)
    if cause ~= "shot" or not soft[z.ped] or Shots.cops_hurt() then
        return
    end
    local killer = Game.call("PED::GET_PED_SOURCE_OF_DEATH", "h->h", z.ped)
    if Game.valid(killer) and Game.exists(killer) and Game.is_cop(killer) then
        Shield.leaked("the police shot one dead")
    end
end)
Events.on("body_gone", function(z)
    soft[z.ped], struck[z.ped] = nil, nil
end)
Events.on("ended", function()
    table.clear(soft)
    table.clear(struck)
end)

-- After this, everybody's protection has to be set again.
function Shield.on_change(fn: () -> ())
    table.insert(listeners, fn)
end

Shots.on_change(changed)
Settings.on_change("real_hits", function()
    leaks = 0
    changed()
end)
Settings.on_change("blood", changed)

return Shield
end

parts["core/shots"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What bullets do to zombies: yours, and those of the police. A mode or a mutator that has its own idea sets the
-- rule `bulletproof` (nobody's bullets kill, or everybody's do), and `head_only` on top of the first.

local Rules = require("@/core/rules")
local Settings = require("@/core/settings")

local HEAD, ALL, NONE = "Headshots kill", "All kill", "Only slow them"

Settings.choice({ tab = "Zombies", key = "bullets", label = "Your bullets", help = "Hits up close, fire and cars always kill. Some modes have their own rule.", default = HEAD, options = { HEAD, ALL, NONE } })
Settings.switch({ tab = "Zombies", key = "cop_bullets", label = "Cops' bullets kill too", help = "Off, the police only slow them down.", default = false })

Settings.number({ tab = "Zombies", key = "head_shots", label = "Headshots to kill", help = "With Headshots kill. One that does not kill knocks them down.", unit = "", default = 1, min = 1, max = 5, step = 1, presets = { 1, 2, 3 } })
Settings.number({ tab = "Zombies", key = "head_shots_evolved", label = "For evolved ones", help = "The same, for runners and characters.", unit = "", default = 2, min = 1, max = 5, step = 1, presets = { 1, 2, 3, 4 } })

local cfg = Rules.values
local Shots = {}

-- Whether the game itself keeps bullets from hurting them, so that what a bullet does is up to us.
function Shots.proof(): boolean
    if cfg.bulletproof ~= nil then
        return cfg.bulletproof
    end
    return not (cfg.bullets == ALL and cfg.cop_bullets)
end

function Shots.head_kills(): boolean
    return cfg.head_only == true or (cfg.bulletproof == nil and cfg.bullets == HEAD)
end

-- How many shots in the head it takes. Where any bullet kills, one is enough.
function Shots.heads_needed(evolved: boolean): number
    if Shots.body_hurts() then
        return 1
    end
    return if evolved then cfg.head_shots_evolved else cfg.head_shots
end

function Shots.body_hurts(): boolean
    return cfg.bulletproof == nil and cfg.bullets == ALL
end

function Shots.cops_hurt(): boolean
    return cfg.bulletproof == nil and cfg.cop_bullets
end

function Shots.on_change(fn: () -> ())
    Settings.on_change("bullets", fn)
    Settings.on_change("cop_bullets", fn)
    Rules.on_change(fn)
end

return Shots
end

parts["core/spots"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Finds places in the world: where someone can stand near you, and streets further off.

local Game = require("@/core/game")
local Host = require("@/host")

local Spots = {}

-- A place to stand about `away` metres from a ped. With `hidden` it is out of your sight if any of the
-- tries is.
function Spots.near(ped: string, away: number, hidden: boolean): (number?, number, number)
    local px, py, pz = Game.position(ped)
    if px == nil then
        return nil, 0, 0
    end
    local fx, fy, fz = nil, 0.0, 0.0
    local from = math.random() * math.pi * 2
    for i = 1, 8 do
        local turn = from + i * math.pi / 4
        local x, y = px + math.cos(turn) * away, py + math.sin(turn) * away
        local out = buffer.create(16)
        if Game.call("PATH::GET_SAFE_COORD_FOR_PED", "v3,b,buf,i32->b", x, y, pz, true, out, 0) == true then
            local sx, sy, sz = buffer.readf32(out, 0), buffer.readf32(out, 4), buffer.readf32(out, 8)
            local d = Game.distance(sx, sy, sz, px, py, pz)
            if d > away * 0.5 and d < away * 1.5 then
                fx, fy, fz = sx, sy, sz
                if not hidden or Game.call("CAMERA::IS_SPHERE_VISIBLE", "v3,f32->b", sx, sy, sz, 1.5) ~= true then
                    break
                end
            end
        end
    end
    return fx, fy, fz
end

-- A place to stand up to `away` metres from a point.
function Spots.around(x: number, y: number, z: number, away: number): (number?, number, number)
    local turn, far = math.random() * math.pi * 2, away * (0.4 + 0.6 * math.random())
    local out = buffer.create(16)
    if Game.call("PATH::GET_SAFE_COORD_FOR_PED", "v3,b,buf,i32->b", x + math.cos(turn) * far, y + math.sin(turn) * far, z, true, out, 0) ~= true then
        return nil, 0, 0
    end
    local sx, sy, sz = buffer.readf32(out, 0), buffer.readf32(out, 4), buffer.readf32(out, 8)
    if Game.distance(sx, sy, 0, x, y, 0) > away * 2 then
        return nil, 0, 0
    end
    return sx, sy, sz
end

local MOTORWAY = 1 -- in the properties of a road
local FAST = 52.0 -- miles an hour from which nobody should stand on it: motorways and their ramps

-- Where the closest street is, which way it goes in radians, and whether its traffic is too fast for people on foot.
local function street_at(x: number, y: number, z: number): (number?, number, number, number, boolean)
    local out, heading = buffer.create(16), buffer.create(16)
    if Game.call("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING", "v3,buf,buf,i32->b", x, y, z, out, heading, 1) ~= true then
        return nil, 0, 0, 0, false
    end
    local sx, sy, sz = buffer.readf32(out, 0), buffer.readf32(out, 4), buffer.readf32(out, 8)
    if sx == 0 and sy == 0 then
        return nil, 0, 0, 0, false
    end
    local density, flags = buffer.create(16), buffer.create(16)
    local fast = Game.call("PATH::GET_VEHICLE_NODE_PROPERTIES", "v3,buf,buf->b", sx, sy, sz, density, flags) == true and bit32.btest(buffer.readu32(flags, 0), MOTORWAY)
    if not fast then
        local node = Game.call("PATH::GET_NTH_CLOSEST_VEHICLE_NODE_ID_WITH_HEADING", "v3,i32,buf,buf,i32->i32", sx, sy, sz, 1, buffer.create(16), buffer.create(16), 1)
        local limit = if type(node) == "number" and node ~= -1 then Game.call("PATH::_GET_ROAD_NODE_SPEED_LIMIT", "i32,b->f32", node, true) else nil
        fast = type(limit) == "number" and limit >= FAST
    end
    return sx, sy, sz, buffer.readf32(heading, 0), fast
end

local STEPS_ASIDE = { 0, 15, 35, 70 } -- metres; the game can say no at one place and know the street a few steps on

-- The street closest to a point and which way it goes, or nil when there is none within `within` metres of it. It asks up
-- to `most` metres aside. A motorway only when there is nothing else, and then the last value is true.
function Spots.street(x: number, y: number, z: number, within: number, most: number?): (number?, number, number, number, boolean)
    local fx, fy, fz, fh = nil, 0.0, 0.0, 0.0
    for _, aside in STEPS_ASIDE do
        for i = 1, if aside == 0 then 1 elseif aside <= math.min(within, most or math.huge) then 4 else 0 do
            local turn = i * math.pi / 2
            local sx, sy, sz, heading, fast = street_at(x + math.cos(turn) * aside, y + math.sin(turn) * aside, z)
            if sx ~= nil and math.sqrt((sx - x) ^ 2 + (sy - y) ^ 2) <= within then
                if not fast then
                    return sx, sy, sz, heading, false
                elseif fx == nil then
                    fx, fy, fz, fh = sx, sy, sz, heading
                end
            end
        end
    end
    return fx, fy, fz, fh, fx ~= nil
end

-- A street about `away` metres off in any direction, or nil when all the tries end up in the sea.
function Spots.street_away(x: number, y: number, z: number, away: number): (number?, number, number, number, boolean)
    local from = math.random() * math.pi * 2
    local fx, fy, fz, fh = nil, 0.0, 0.0, 0.0
    for i = 1, 16 do
        local turn = from + i * 2.4 -- goes round in big steps, so the tries are well spread
        local reach = away * (if i > 8 then 0.6 else 1)
        local sx, sy, sz, heading, fast = Spots.street(x + math.cos(turn) * reach, y + math.sin(turn) * reach, z, away * (if i > 12 then 0.5 else 0.3), if i % 4 == 0 then 15 else 0)
        if sx ~= nil and not fast then
            return sx, sy, sz, heading, false
        elseif sx ~= nil and fx == nil then
            fx, fy, fz, fh = sx, sy, sz, heading
        end
    end
    if fx ~= nil then
        Host.log("only a motorway was found")
    end
    return fx, fy, fz, fh, fx ~= nil
end

local FROM_THE_EDGE = 2.0 -- metres, for half a van
local WIDEST = 16.0
local ASIDE = 3.5 -- metres to the right of a street's own spot, when the game does not know the side of it

local HALF = 6.0 -- metres from the middle of a bus to its ends
local HALF_WIDE = 1.2
local ACROSS = 9.0 -- metres to the side at which a street has ended
local STEEP = 1.5 -- metres the ground may differ under the ends
local LINE_UP = 1.3 -- metres above the ground
local GOOD = 4 -- the most points a place can get
local AROUND = { 0, 25, 50, 80 } -- metres

local function on_road(x: number, y: number, z: number): boolean
    return Game.call("PATH::IS_POINT_ON_ROAD", "v3->b", x, y, z) == true
end

-- Whether anything stands between two points: a car, a wall, a tree.
local function blocked(ax: number, ay: number, bx: number, by: number, z: number): boolean
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", ax, ay, z, bx, by, z, -1, player or Game.NOBODY, 7)
    if type(test) ~= "number" or test == 0 then
        return false
    end
    local hit, at, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    return Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, at, normal, entity, false) == 2 and buffer.readi32(hit, 0) ~= 0
end

-- Whether you can see and walk from one place to another, both on the same level.
function Spots.is_open_way(ax: number, ay: number, bx: number, by: number, z: number): boolean
    local here, there = Spots.under(ax, ay, z + 0.5), Spots.under(bx, by, z + 0.5)
    return (here == nil or there == nil or math.abs(there - here) < 0.7) and not blocked(ax, ay, bx, by, z)
end

-- How well something as long as a bus stands here: road under both ends, none far to the sides (or it is a crossing or a
-- driveway), and nothing in the way.
local function judge(x: number, y: number, z: number, heading: number, room: boolean): number
    local fx, fy = -math.sin(heading), math.cos(heading)
    local points = 0
    for _, way in { 1, -1 } do
        points += if on_road(x + fx * HALF * way, y + fy * HALF * way, z) then 2 else 0
        points -= if on_road(x + fy * ACROSS * way, y - fx * ACROSS * way, z) then 1 else 0
    end
    if not room then
        return points
    end
    for _, way in { 1, -1 } do
        local ground = Spots.under(x + fx * HALF * way, y + fy * HALF * way, z + 3)
        if ground ~= nil and math.abs(ground - z) > STEEP then
            points -= 3
        end
    end
    for _, side in { -1, 0, 1 } do
        local ox, oy = x + fy * HALF_WIDE * side, y - fx * HALF_WIDE * side
        if blocked(ox - fx * HALF, oy - fy * HALF, ox + fx * HALF, oy + fy * HALF, z + LINE_UP) then
            return points - 3
        end
    end
    return points
end

-- The way a street really goes at a point. Near a crossing or a driveway the game can name the way of that one, and then
-- a bus would stand across the street. Also how good the place is; the most is 4.
function Spots.along(x: number, y: number, z: number, heading: number, room: boolean): (number, number)
    local as_told, across = judge(x, y, z, heading, room), judge(x, y, z, heading + math.pi / 2, room)
    if across > as_told + 1 then
        return heading + math.pi / 2, across
    end
    return heading, as_told
end

local function side_of(sx: number, sy: number, sz: number, heading: number): (number, number, number)
    local out = buffer.create(16)
    if Game.call("PATH::GET_POSITION_BY_SIDE_OF_ROAD", "v3,i32,buf->b", sx, sy, sz, 0, out) == true then
        local dx, dy = buffer.readf32(out, 0) - sx, buffer.readf32(out, 4) - sy
        local far = math.sqrt(dx * dx + dy * dy)
        local right = dx * math.cos(heading) + dy * math.sin(heading)
        if far > FROM_THE_EDGE and far < WIDEST and math.abs(right) > far * 0.8 then
            local to = (far - FROM_THE_EDGE) / far
            if right < 0 then
                heading += math.pi -- that is the left side, so it faces the other way
            end
            return sx + dx * to, sy + dy * to, heading
        end
    end
    return sx + math.cos(heading) * ASIDE, sy + math.sin(heading) * ASIDE, heading
end

-- A place to leave a vehicle: at the side of a street close to a point, along it, with room for a bus. Returns its
-- heading too. When no place is good it is the best there is.
function Spots.parking(x: number, y: number, z: number, within: number): (number?, number, number, number)
    local bx, by, bz, bh, best = nil, 0.0, 0.0, 0.0, -math.huge
    local told, tries = 0.0, 0
    for _, aside in AROUND do
        for i = 1, if aside == 0 then 1 else 4 do
            local turn = i * math.pi / 2
            local sx, sy, sz, node = Spots.street(x + math.cos(turn) * aside, y + math.sin(turn) * aside, z, within, 15)
            if sx == nil then
                continue
            end
            tries += 1
            local heading = Spots.along(sx, sy, sz, node, false)
            local px, py, way = side_of(sx, sy, sz, heading)
            local points = judge(px, py, sz, way, true)
            if points > best then
                bx, by, bz, bh, best, told = px, py, sz, way, points, node
            end
            if points >= GOOD then
                break
            end
        end
        if best >= GOOD then
            break
        end
    end
    if bx == nil then
        bx, by, bz, bh = Spots.street(x, y, z, within) -- it asks further around
        if bx == nil then
            return nil, 0, 0, 0
        end
        told = bh
        bx, by, bh = side_of(bx :: number, by, bz, bh)
    end
    Host.log(string.format("parking: %.0f %.0f %.0f, the street is said to go %.2f, it stands %.2f, %.0f points after %d places", bx, by, bz, told, bh, best, tries))
    return bx, by, bz, bh
end

-- The one of these { x, y, z } places closest to a point, but no closer than `least`. Nil when none is
-- within `most` metres.
function Spots.closest(places: { { number } }, x: number, y: number, least: number, most: number): { number }?
    local best, best_away = nil, most
    for _, p in places do
        local away = Game.distance(p[1], p[2], 0, x, y, 0)
        if away >= least and away < best_away then
            best, best_away = p, away
        end
    end
    return best
end

-- How high the first thing under a point is: the ground, a floor or a roof. Nil when nothing is loaded there.
function Spots.under(x: number, y: number, z: number): number?
    local height, normal = buffer.create(16), buffer.create(16)
    if Game.call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, z, height, normal) ~= true then
        return nil
    end
    return buffer.readf32(height, 0)
end

local ROUND = 0.7 -- metres
local STEP = 0.5 -- metres it goes down

-- Whether a spot is the top of something narrow, such as a fence or a wall: the ground is lower on two sides or more.
function Spots.is_perch(x: number, y: number, floor: number): boolean
    local lower = 0
    for i = 0, 7 do
        local turn = i * math.pi / 4
        local there = Spots.under(x + math.cos(turn) * ROUND, y + math.sin(turn) * ROUND, floor + 0.3)
        if there ~= nil and there < floor - STEP then
            lower += 1
        end
    end
    return lower >= 3
end

-- How level the ground is at a point: 1 is flat, 0 a wall. 1 too when nothing is loaded there to tell by.
function Spots.level(x: number, y: number, z: number): number
    local height, normal = buffer.create(16), buffer.create(16)
    if Game.call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, z, height, normal) ~= true then
        return 1
    end
    local up = buffer.readf32(normal, 8)
    return if up > 0 then up else 1
end

local CLEAR = 9.0 -- metres of open air above
local WIDE = 5.0 -- and to all sides

-- Whether something as big as a house has room to stand at a point: open sky, and nothing tall next to it. Also
-- true when nothing is loaded there to tell by.
function Spots.has_room(x: number, y: number, z: number): boolean
    local floor = Spots.under(x, y, z + 1) or z
    for i = 0, 8 do
        local turn = i * math.pi / 4
        local away = if i == 0 then 0 else WIDE
        local top = Spots.under(x + math.cos(turn) * away, y + math.sin(turn) * away, z + CLEAR)
        if top ~= nil and math.abs(top - floor) > 2 then
            return false
        end
    end
    return true
end

-- The closest place with that much room within `most` metres, this one included, or nil.
function Spots.room(x: number, y: number, z: number, most: number): (number?, number, number)
    if Spots.has_room(x, y, z) then
        return x, y, z
    end
    for away = 6, most, 6 do
        for i = 1, 8 do
            local turn = i * math.pi / 4
            local cx, cy = x + math.cos(turn) * away, y + math.sin(turn) * away
            local floor = Spots.under(cx, cy, z + CLEAR)
            if floor ~= nil and math.abs(floor - z) < 4 and Spots.has_room(cx, cy, floor + 1) then
                return cx, cy, floor + 1
            end
        end
    end
    return nil, 0, 0
end

return Spots
end

parts["core/spurts"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The game's own blood particles, played where a hit lands in Realistic and Gory.
--
-- Effects go by the hash of their name, and the names for this game are not known. Never play one that is only a guess:
-- "blood_animal_maul" most likely crashed the game (bug 101). The logs show that the two here ran in the
-- real game: Big for 14 minutes, Small for 44 seconds.

local Game = require("@/core/game")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")

local ASSET = "core"
local BIG, SMALL, NONE = "Big", "Small", "None"
local EFFECTS = { [BIG] = "blood_entry_sniper", [SMALL] = "blood_exit" }
local EVERY = 0.12 -- seconds between two
local MOST, WITHIN = 5, 1.0 -- so many in so many seconds, whatever the weapon

local Spurts = { told = false }
local played: { number } = {}

Settings.choice({ tab = "Display", key = "blood_spray", label = "Blood spray", help = "What flies from a hit in Realistic and Gory.", default = BIG, options = { BIG, SMALL, NONE } })

local cfg = Rules.values

-- Turned this way, in radians.
function Spurts.play(x: number, y: number, z: number, heading: number)
    local effect = EFFECTS[cfg.blood_spray]
    while #played > 0 and Game.now - played[1] >= WITHIN do
        table.remove(played, 1)
    end
    if effect == nil or #played >= MOST or (#played > 0 and Game.now - played[#played] < EVERY) then
        return
    end
    table.insert(played, Game.now)
    if not Spurts.told then
        Spurts.told = true
        Host.log("blood spray: " .. effect)
    end
    Game.call("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", Host.hash(ASSET))
    Game.call("GRAPHICS::_TRIGGER_PARTICLE_FX_NON_LOOPED_AT_COORD", "u32,v3,v3,f32,b,b,b,b,i32->i32", Host.hash(effect), x, y, z, 0.0, 0.0, heading, 1.0, false, false, false, false, 0)
end

return Spurts
end

parts["core/stores"] = function()
-- Stores in Leonida that you can walk into, for the Safehouse: { x, y, z, name }.
--
-- Names and places come from the map points in VISE (MIT License, Copyright (c) 2026 letilav0), which got them from
-- shyncf-source/gta6-runtime-hashes. Only convenience and liquor stores that the game lets you rob are in here, since
-- those have an inside.

return {
    { -4484.3, 231.0, 10.5, "247" },
    { -2232.5, -3188.1, 10.1, "247" },
    { -2005.4, -5353.8, 8.0, "247" },
    { -896.8, 104.7, 12.9, "247" },
    { -431.3, 1629.8, 3.9, "247" },
    { 1807.2, 313.5, 4.0, "247" },
    { -1798.2, 2701.9, 19.4, "247 - Belville" },
    { -3371.4, 2815.5, 12.8, "247 - Emerald Springs" },
    { -1426.3, 6359.4, 98.9, "247 - Millport" },
    { -6361.9, 3532.1, 7.7, "247 - Port Gellhorn" },
    { -305.4, 4236.7, 6.2, "247 - Waning Sands" },
    { 936.6, 2906.2, 6.6, "247 - Washington Beach" },
    { -4038.9, 7182.9, 65.6, "247 - West Kalaga" },
    { 1942.3, 1310.8, 4.8, "A&L Surf Mart" },
    { -797.6, 2942.1, 7.6, "Alpha Convenience Store - Belville" },
    { -5281.9, 3577.0, 64.9, "Alpha Convenience Store - Gellhorn" },
    { -3224.3, 4261.9, 29.9, "Ambrosia Liquors" },
    { -1100.3, 1203.6, 6.2, "Blessed Food Market" },
    { -4003.5, 5715.3, 90.6, "Bunch Farms" },
    { -4849.5, -3373.8, 4.1, "Bunch Farms Country Store" },
    { -2796.6, 4371.7, 23.2, "Cane Grocery" },
    { 1733.0, 1013.0, 4.9, "Corked Wine Bank" },
    { -6331.2, 3305.0, 6.2, "Dale's Shopwell" },
    { -1835.0, 374.1, 4.1, "Delgado & Sons" },
    { -1984.3, -2158.3, 5.1, "Discount Liquors" },
    { -652.2, 1213.9, 3.1, "Dutch Courage" },
    { -6333.1, 2749.3, 12.5, "Eager Beaver" },
    { -3993.4, 2124.3, 5.9, "Emerald Springs Country Store" },
    { -1095.4, 733.0, 4.7, "Emilio's Auto Center" },
    { -2817.2, -3421.6, 4.0, "Globe Oil" },
    { -764.9, 660.5, 3.5, "Globe Oil Food Center - Crosstown" },
    { -5756.4, 6617.2, 15.2, "Huck's Pump N Go" },
    { -888.7, 888.2, 4.1, "Hugo's Quick-Mart" },
    { -5145.0, -3186.4, 4.3, "Jim's Mini Mart" },
    { -6843.4, 537.4, 0.0, "LTD Food Mart - Capri" },
    { -2588.6, -3051.0, 11.3, "LTD Food Mart - Hamlet" },
    { 1611.4, 122.6, 3.7, "LTD Food Mart - Ocean Beach" },
    { -2804.8, -6301.0, 5.1, "Leonida Key Lento Mini Mart" },
    { -3271.6, -2961.4, 8.8, "Leonida Truck Stop" },
    { -1300.2, -403.2, 4.1, "Liquor Store" },
    { 1677.1, 392.0, 4.2, "Ocean Beach Liquor" },
    { -3093.7, -6522.7, 4.5, "One Stop Liquor" },
    { 1776.4, 1394.0, 4.1, "One Stop Liquor - Ocean Beach" },
    { -1071.1, 1271.6, 5.1, "Palmis Liquor" },
    { -4931.3, -3426.8, 1.2, "Poppers Convenience Store" },
    { -793.9, -278.0, 3.9, "Quick Picks Mini Mart" },
    { -2750.0, 918.0, 4.0, "RON Stop'N'Snack - Balsero" },
    { -2067.7, 1145.2, 7.0, "RON Stop'N'Snack - Balsero" },
    { -76.2, 1936.8, 3.2, "RON Stop'N'Snack - Bayside" },
    { -1053.4, 212.0, 3.0, "RON Stop'N'Snack - Little Cuba" },
    { -1979.5, 176.8, 3.4, "RON Stop'N'Snack - Salton" },
    { -1707.2, -1772.3, 6.5, "RON Stop'N'Snack - Southside" },
    { 1648.1, 1729.6, 3.9, "RON Stop'N'Snack - Washington Beach" },
    { -2583.8, -3293.7, 9.8, "Ramon's Groceries" },
    { -3151.6, 6971.6, 139.1, "Redshaw's General Store" },
    { -1283.0, 803.1, 6.5, "Rico's Convenience Store" },
    { -2758.4, -3347.8, 11.7, "Righto Cash & Carry" },
    { -6536.2, 3608.6, 5.8, "Sarena's Bargain Store" },
    { -2476.3, -5972.1, 5.2, "Three Sheets Liquor" },
    { -1124.6, 6470.7, 31.7, "Trotman's Supermarket" },
    { -3756.3, 2947.2, 30.2, "Tucker's Citrus Farms" },
    { -6362.7, 3860.7, 17.9, "Uncle Jack's Liquor" },
    { -821.0, -971.5, 2.6, "Uncle Jack's Liquor" },
    { -398.9, 1254.8, 3.8, "Uncle Jack's Liquor" },
    { -1014.9, 1537.2, 4.7, "Vetiver Minimarket" },
    { -1271.3, -1766.4, 4.1, "Wells Rosa" },
    { -780.9, 986.6, 3.9, "XYZ Market" },
    { -2659.5, 4158.6, 24.3, "Xero Food Mart - Ambrosia" },
    { -1423.5, 2523.3, 16.3, "Xero Food Mart - Belville" },
    { -3560.0, 834.5, 7.1, "Xero Food Mart - Buckskin Swamp" },
    { -6536.3, -183.8, 8.4, "Xero Food Mart - Capri" },
    { -700.7, 1156.1, 2.4, "Xero Food Mart - Crosstown" },
    { -6228.1, -778.8, 7.7, "Xero Food Mart - Grassrivers" },
    { -4098.2, -2360.0, 27.4, "Xero Food Mart - Grassrivers" },
    { -622.1, 1918.2, 3.9, "Xero Food Mart - La Perle" },
    { -1289.3, 996.1, 4.5, "Xero Food Mart - Rockridge" },
    { -1571.9, -88.5, 3.3, "Xero Food Mart - Salton" },
    { -1674.1, -2186.9, 5.1, "Xero Food Mart - Southside" },
    { -1108.6, -888.3, 2.7, "Xero Food Mart - Tequesta" },
    { 159.2, 4040.7, 3.6, "Xero Food Mart - Waning Sands" },
    { -752.7, 1783.2, 5.3, "Zak's Liquor" },
    { 1800.4, 43.3, 4.2, "¡Superprecios! Market" },
}
end

parts["core/survivor_lines"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What the radio says while a city falls in Free Roam: a file name in assets/radio and the words. art/make_radio.py
-- records them.

return {
    -- Fewer and fewer are left to answer.
    fading = {
        { "fading_1", "All units, report in. Any unit. One unit?" },
        { "fading_2", "If you called earlier, we are still looking for officers." },
        { "fading_3", "Be advised, the night shift did not come in. Or the day shift." },
    },
    -- Between two calls to survivors.
    late = {
        { "late_1", "If you can hear this, you are doing better than most." },
        { "late_2", "Keep your windows open and your voice down." },
        { "late_3", "There are more of them than of us. Be nice to each other." },
    },
    -- The place to come to, by the name it has in core/land_map.luau.
    come = {
        ["Ambrosia"] = { "come_ambrosia", "Any survivors out there, come to Ambrosia." },
        ["Balsero"] = { "come_balsero", "Any survivors out there, come to Balsero." },
        ["Belville"] = { "come_belville", "Any survivors out there, come to Belville." },
        ["Buckskin Swamp"] = { "come_buckskin_swamp", "Any survivors out there, come to Buckskin Swamp." },
        ["Capri"] = { "come_capri", "Any survivors out there, come to Capri." },
        ["Crosstown"] = { "come_crosstown", "Any survivors out there, come to Crosstown." },
        ["Decor District"] = { "come_decor_district", "Any survivors out there, come to the Decor District." },
        ["Downtown"] = { "come_downtown", "Any survivors out there, come to Downtown." },
        ["Emerald Springs"] = { "come_emerald_springs", "Any survivors out there, come to Emerald Springs." },
        ["Gloriana Key"] = { "come_gloriana_key", "Any survivors out there, come to Gloriana Key." },
        ["Grayson"] = { "come_grayson", "Any survivors out there, come to Grayson." },
        ["Hamlet"] = { "come_hamlet", "Any survivors out there, come to Hamlet." },
        ["Kelly County"] = { "come_kelly_county", "Any survivors out there, come to Kelly County." },
        ["Key Lento"] = { "come_key_lento", "Any survivors out there, come to Key Lento." },
        ["La Perle"] = { "come_la_perle", "Any survivors out there, come to La Perle." },
        ["Leonard County"] = { "come_leonard_county", "Any survivors out there, come to Leonard County." },
        ["Little Cuba"] = { "come_little_cuba", "Any survivors out there, come to Little Cuba." },
        ["Lummox County"] = { "come_lummox_county", "Any survivors out there, come to Lummox County." },
        ["Mariana County"] = { "come_mariana_county", "Any survivors out there, come to Mariana County." },
        ["Millport"] = { "come_millport", "Any survivors out there, come to Millport." },
        ["Ocean Beach"] = { "come_ocean_beach", "Any survivors out there, come to Ocean Beach." },
        ["Peregrine Bay"] = { "come_peregrine_bay", "Any survivors out there, come to Peregrine Bay." },
        ["Port Gellhorn"] = { "come_port_gellhorn", "Any survivors out there, come to Port Gellhorn." },
        ["Rockridge"] = { "come_rockridge", "Any survivors out there, come to Rockridge." },
        ["Salton"] = { "come_salton", "Any survivors out there, come to Salton." },
        ["Southside"] = { "come_southside", "Any survivors out there, come to Southside." },
        ["Southwind"] = { "come_southwind", "Any survivors out there, come to Southwind." },
        ["Stockyard"] = { "come_stockyard", "Any survivors out there, come to Stockyard." },
        ["Tequesta"] = { "come_tequesta", "Any survivors out there, come to Tequesta." },
        ["Vice Beach"] = { "come_vice_beach", "Any survivors out there, come to Vice Beach." },
        ["Vice City Airport"] = { "come_vice_city_airport", "Any survivors out there, come to Vice City Airport." },
        ["Vice-Dale County"] = { "come_vice_dale_county", "Any survivors out there, come to Vice-Dale County." },
        ["Waning Sands"] = { "come_waning_sands", "Any survivors out there, come to Waning Sands." },
        ["Washington Beach"] = { "come_washington_beach", "Any survivors out there, come to Washington Beach." },
        ["Watson Bay"] = { "come_watson_bay", "Any survivors out there, come to Watson Bay." },
    },
}
end

parts["core/throws"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Sends people flying: off their feet, with a push for a moment.

local Events = require("@/core/events")
local Game = require("@/core/game")

local PUSHED_FOR = 0.2 -- seconds
local DOWN_MS = 1800 -- how long they stay down

type Thrown = { ped: string, x: number, y: number, up: number, until_when: number }

local thrown: { Thrown } = {}

local Throws = {}

-- x, y and up are metres a second.
function Throws.throw(ped: string, x: number, y: number, up: number)
    Game.knock_over(ped, DOWN_MS)
    table.insert(thrown, { ped = ped, x = x, y = y, up = up, until_when = Game.now + PUSHED_FOR })
end

Events.on("tick", function()
    for i = #thrown, 1, -1 do
        local t = thrown[i]
        if Game.now >= t.until_when or not Game.exists(t.ped) then
            table.remove(thrown, i)
        else
            Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", t.ped, t.x, t.y, t.up)
        end
    end
end)
Events.on("ended", function()
    table.clear(thrown)
end)

return Throws
end

parts["core/travel"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Takes you somewhere at once, with the vehicle you are in. The place is loaded first, so that you do not fall
-- through the ground. Only the test runs use it.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Spots = require("@/core/joined_2")("core/spots")

local LEAST, MOST = 0.75, 10.0 -- seconds to wait for the place to load
local LOOK_EVERY = 0.25
local AROUND = 55.0 -- metres around it that are loaded first
local SETTLES = 0.75
local SANK = 1.2 -- metres
local LANDINGS = 3
local OVER = 0.15 -- metres above the ground that it is let go

local Travel = {}

type Trip = { x: number, y: number, z: number, thing: string, in_car: boolean, since: number, scene: boolean, heading: number?, landed_at: number?, rests: number?, landings: number }
local trip: Trip? = nil
local next_look = 0.0

function Travel.busy(): boolean
    return trip ~= nil
end

local function finish()
    local t = trip
    if t == nil then
        return
    end
    trip = nil
    if t.scene then
        Game.call("STREAMING::LOAD_SCENE_STOP", "->")
    end
    Game.call("STREAMING::CLEAR_FOCUS", "->")
    if Game.exists(t.thing) then
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", t.thing, false)
    end
end

-- Turns you, or what you are in, and what you see, which the game would leave as it was.
function Travel.face(thing: string, heading: number)
    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", thing, math.atan2(math.sin(heading), math.cos(heading)))
    Game.call("CAMERA::_CUT_GAMEPLAY_CAM_TO_RELATIVE_HEADING_AND_PITCH", "f32,f32->", 0.0, 0.0)
end

-- `heading` is the way to face there, in radians.
function Travel.to(player: string, x: number, y: number, z: number, heading: number?)
    finish()
    local in_car = Game.in_vehicle(player)
    local thing = if in_car then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else player
    if not Game.valid(thing) then
        thing, in_car = player, false
    end
    Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", thing, true)
    Game.call("STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", x, y, z, 0.0, 0.0, 0.0)
    if Game.call("STREAMING::IS_LOAD_SCENE_ACTIVE", "->b") == true then
        Game.call("STREAMING::LOAD_SCENE_STOP", "->")
    end
    local scene = Game.call("STREAMING::LOAD_SCENE_START_SPHERE", "v3,f32,i32->b", x, y, z, AROUND, 0) == true
    trip = { x = x, y = y, z = z, thing = thing, in_car = in_car, since = Game.now, scene = scene, heading = heading, landed_at = nil, rests = nil, landings = 0 }
    next_look = 0.0
end

-- To a street about so far from a place, or further off when there is none so close: the place itself can be a room that
-- the game only draws once you walk in, or have something as big as a van standing on it. A
-- motorway only when there is nothing else.
function Travel.beside(player: string, x: number, y: number, z: number, away: number)
    local fast: { number }? = nil
    for _, reach in { away, away + 30, away + 80 } do
        for i = 0, 3 do
            local turn = i * math.pi / 2
            local sx, sy, sz, heading, motorway = Spots.street(x + math.cos(turn) * reach, y + math.sin(turn) * reach, z, reach)
            if sx ~= nil and Game.distance(sx, sy, 0, x, y, 0) >= away * 0.6 then
                if not motorway then
                    Travel.to(player, sx, sy, sz, if Game.in_vehicle(player) then heading else nil)
                    return
                end
                fast = fast or { sx, sy, sz, heading }
            end
        end
    end
    if fast ~= nil then
        Travel.to(player, fast[1], fast[2], fast[3], if Game.in_vehicle(player) then fast[4] else nil)
        return
    end
    Travel.to(player, x + away, y, z)
end

-- From the middle of a vehicle down to its wheels. A bus let go at the height of a person is halfway in the road.
local function height_of(thing: string): number
    local low, high = buffer.create(16), buffer.create(16)
    Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", thing), low, high)
    return math.clamp(-buffer.readf32(low, 8), 0, 4)
end

local function land(t: Trip)
    t.landed_at = Game.now
    t.landings += 1
    local z = t.z + 1
    if t.in_car then
        local ground = Spots.under(t.x, t.y, t.z + 2.5)
        z = (if ground ~= nil and math.abs(ground - t.z) < 2 then ground else t.z) + math.max(1, height_of(t.thing) + OVER)
    end
    t.rests = z
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", t.thing, t.x, t.y, z, false, false, false, 0.0)
    if t.heading ~= nil then
        Travel.face(t.thing, if t.in_car then (Spots.along(t.x, t.y, t.z, t.heading, false)) else t.heading)
    end
    if t.in_car then
        Game.call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", t.thing, true, 0, true)
    else
        Game.call("ENTITY::PLACE_ENTITY_ON_GROUND_PROPERLY", "h,b->b", t.thing, false)
    end
    Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", t.thing, false)
end

Events.on("tick", function()
    local t = trip
    if t == nil or Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    if not Game.exists(t.thing) then
        finish()
        return
    elseif t.landed_at ~= nil then
        if Game.now - t.landed_at >= SETTLES then
            local _, _, z = Game.position(t.thing)
            if t.in_car and z ~= nil and t.rests ~= nil and z < t.rests - SANK - 1 and t.landings < LANDINGS then
                Host.log(string.format("travel: it sank %.1f m, so it is put down again", t.rests - z))
                land(t)
                return
            end
            finish()
        end
        return
    end
    Game.call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", t.x, t.y, t.z)
    local waited = Game.now - t.since
    local loaded = not t.scene or Game.call("STREAMING::IS_LOAD_SCENE_LOADED", "->b") == true
    loaded = loaded and Game.call("ENTITY::HAS_COLLISION_LOADED_AROUND_POSITION", "v3->b", t.x, t.y, t.z) == true
    if (loaded and waited >= LEAST) or waited >= MOST then
        land(t)
    end
end)
Events.on("unload", finish)

return Travel
end

parts["core/unlocks"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Knows what in unlocks.luau has been earned. The add-ons that hand things out register for them with
-- Unlocks.each, and their choices in the panel only offer what is there.

local Host = require("@/host")
local Settings = require("@/core/settings")

type Unlock = {
    name: string,
    how: string,
    goal: string,
    least: number?,
    wears: { [string]: { any } }?,
    friend: any?,
    not_in: { string }?,
    kind: any?,
}

local Unlocks = {}

Unlocks.list = {} :: { Unlock }

local ok, listed = pcall(require, "@/unlocks")
if not ok or type(listed) ~= "table" then
    Host.problem("unlocks.luau is missing or broken, so there is nothing to unlock: " .. tostring(listed))
    listed = {}
end
local seen: { [string]: boolean } = {}
for i, entry in ipairs(listed :: any) do
    if type(entry) ~= "table" or type(entry.name) ~= "string" or type(entry.goal) ~= "string" or seen[entry.name] then
        Host.log(string.format("skipped line %d in unlocks.luau: it needs a goal and a name of its own", i))
        continue
    end
    seen[entry.name] = true
    table.insert(Unlocks.list, entry)
end

Settings.switch({ tab = "Unlocks", key = "all_unlocked", label = "Unlock everything", help = "For trying things out. What you have earned stays yours when you switch it off.", default = false })

-- How far along you are, and how far it is. For something that is done or not, that is 0 or 1 of 1.
function Unlocks.progress(unlock: Unlock): (number, number)
    local saved = Host.load(unlock.goal)
    if unlock.least == nil then
        return if saved == true then 1 else 0, 1
    end
    return if type(saved) == "number" then math.min(saved, unlock.least) else 0, unlock.least
end

function Unlocks.earned(unlock: Unlock): boolean
    local have, need = Unlocks.progress(unlock)
    return have >= need
end

function Unlocks.open(unlock: Unlock): boolean
    return Settings.values.all_unlocked or Unlocks.earned(unlock)
end

local watchers: { (Unlock, boolean) -> () } = {}

-- Calls this for every unlock now, and again whenever that may have changed, with whether it is open.
function Unlocks.each(fn: (Unlock, boolean) -> ())
    table.insert(watchers, fn)
    for _, unlock in Unlocks.list do
        fn(unlock, Unlocks.open(unlock))
    end
end

function Unlocks.refresh()
    for _, fn in watchers do
        for _, unlock in Unlocks.list do
            fn(unlock, Unlocks.open(unlock))
        end
    end
end
Settings.on_change("all_unlocked", Unlocks.refresh)

return Unlocks
end

parts["core/use_key"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- One key for whatever a mode has for you to do, such as putting up a board.

local Host = require("@/host")
local Settings = require("@/core/settings")

Settings.choice({ tab = "Keys", key = "use_key", label = "Do it", help = "Boards in Safehouse, the list in Last Bus Out, what you keep in Rounds. D-pad left on a controller.", default = "Z", was = { "B", "X" }, unless = { "power_key" }, options = { "Z", "B", "G", "X", "MOUSE4", "NUMPAD4" } })

local UseKey = {}

function UseKey.pressed(): boolean
    if Host.screens ~= nil and Host.screens.busy() then
        return false -- the key is for the panel or a list
    end
    return Host.key_pressed(Settings.values.use_key) or Host.button_pressed("DPAD_LEFT")
end

function UseKey.name(): string
    return Settings.values.use_key
end

return UseKey
end

parts["core/vehicles"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Puts one of the game's vehicles in the world.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")

local LOADS_WITHIN = 10.0 -- seconds
local WHEELS = 0.4 -- metres that the middle of a vehicle may be up without a lift
local KEEP_FOR = 3.0 -- the model stays loaded this long after the game took the request

type Order = { model: string, x: number, y: number, z: number, heading: number, since: number, made_at: number?, on_done: (boolean) -> () }

local Vehicles = {}

local orders: { Order } = {}

-- `on_done` hears whether the game took the request. It appears a moment later, and the game does not say
-- which vehicle it is. The heading is in radians.
function Vehicles.create(model: string, x: number, y: number, z: number, heading: number, on_done: (boolean) -> ())
    if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) ~= true then
        on_done(false)
        return
    end
    Game.call("STREAMING::REQUEST_MODEL", "u64->", Host.model_hash(model))
    table.insert(orders, { model = model, x = x, y = y, z = z, heading = heading, since = Game.now, on_done = on_done })
end

local function release(index: number)
    local o = table.remove(orders, index) :: Order
    Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Host.model_hash(o.model))
end

-- True for the last look at this one.
local function step(o: Order): boolean
    if o.made_at ~= nil then
        return Game.now - o.made_at > KEEP_FOR
    end
    local hash = Host.model_hash(o.model)
    if Game.call("STREAMING::HAS_MODEL_LOADED", "u64->b", hash) == true then
        local low, high = buffer.create(16), buffer.create(16)
        Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", hash, low, high)
        local z = o.z + math.clamp(-buffer.readf32(low, 8) - WHEELS, 0, 3) -- so that a tall one is not made in the road
        local taken = Game.call("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", hash, o.x, o.y, z, o.heading)
        if taken == 1 then
            o.made_at = Game.now
            o.on_done(true)
            return false
        elseif taken ~= 0 then -- 0 means its queue is full, so ask again
            o.on_done(false)
            return true
        end
    end
    if Game.now - o.since > LOADS_WITHIN then
        o.on_done(false)
        return true
    end
    return false
end

-- The game wants to be told what to look for, and what each number stands for is not written down.
local LOOKS = { 70, 127, 0, 16386, 23 }
local known_look: number? = nil

-- One of this model that stands within so many metres of a place, or nil when the game names none.
function Vehicles.find(model: string, x: number, y: number, z: number, within: number): string?
    for _, look in if known_look ~= nil then { known_look } else LOOKS do
        local vehicle = Game.call("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", x, y, z, within, Host.model_hash(model), look)
        if Game.exists(vehicle) then
            if known_look == nil then
                known_look = look
                Host.log(string.format("vehicles are found with %d", look))
            end
            return vehicle
        end
    end
    return nil
end

local NO_LIST = 0x10000
local MOST_NEAR = 64

-- How many vehicles are around you, and in how many of them somebody sits at the wheel. The list is of the same kind as the
-- one of people; see Game.add_people_near.
function Vehicles.near(player: string): (number, number)
    local out = buffer.create(16)
    Game.call("PED::GET_PED_NEARBY_VEHICLES", "h,buf->", player, out)
    local address = buffer.readu32(out, 4) * 4294967296 + buffer.readu32(out, 0)
    local head = if address >= NO_LIST then Host.read_memory(address, 0x28) else nil
    if head == nil or buffer.readu32(head, 0x10) ~= 16 then
        return 0, 0
    end
    local count = math.min(buffer.readu32(head, 0x08), MOST_NEAR)
    local list = if count > 0 then Host.read_memory(address + 0x28, count * 16) else nil
    if list == nil then
        return 0, 0
    end
    local all, driven = 0, 0
    for i = 0, count - 1 do
        local vehicle = buffer.readstring(list, i * 16, 16)
        if Game.exists(vehicle) then
            all += 1
            if Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", vehicle, -1) == false then
                driven += 1
            end
        end
    end
    return all, driven
end

-- The plane or helicopter this ped is in, or nil.
function Vehicles.aircraft(ped: string): string?
    if not Game.in_vehicle(ped) then
        return nil
    end
    local vehicle = Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
    if not Game.valid(vehicle) then
        return nil
    end
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", vehicle)
    local flies = Game.call("VEHICLE::IS_THIS_MODEL_A_PLANE", "u64->b", model) == true or Game.call("VEHICLE::IS_THIS_MODEL_A_HELI", "u64->b", model) == true
    return if flies then vehicle else nil
end

-- Seats -----------------------------------------------------------------------------------------------

local SEATS_WITHIN = 4.0 -- seconds
type Question = { models: { string }, seats: { [string]: number }, since: number, on_done: ({ string }) -> () }
local questions: { Question } = {}

-- Puts these models in order, the one with the most seats first. Those the game does not have or does not load in time
-- come last, in the order they had.
function Vehicles.by_seats(models: { string }, on_done: ({ string }) -> ())
    for _, model in models do
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
            Game.call("STREAMING::REQUEST_MODEL", "u64->", Host.model_hash(model))
        end
    end
    table.insert(questions, { models = models, seats = {}, since = Game.now, on_done = on_done })
end

local function let_seats_go(q: Question)
    for _, model in q.models do
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
            Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Host.model_hash(model))
        end
    end
end

-- True once it is answered.
local function count_seats(q: Question): boolean
    local open = 0
    for _, model in q.models do
        local hash = Host.model_hash(model)
        if q.seats[model] == nil and Game.call("STREAMING::IS_MODEL_VALID", "u64->b", hash) == true then
            if Game.call("STREAMING::HAS_MODEL_LOADED", "u64->b", hash) == true then -- the game reads it from the model
                local seats = Game.call("VEHICLE::GET_VEHICLE_MODEL_NUMBER_OF_SEATS", "u64->i32", hash)
                q.seats[model] = if type(seats) == "number" and seats >= 0 and seats < 200 then seats else 0
            else
                open += 1
            end
        end
    end
    if open > 0 and Game.now - q.since < SEATS_WITHIN then
        return false
    end
    local sorted, words, place = table.clone(q.models), {}, {}
    for i, model in q.models do
        place[model] = i
        table.insert(words, model .. " " .. tostring(q.seats[model] or "not known"))
    end
    table.sort(sorted, function(a, b)
        local x, y = q.seats[a] or -1, q.seats[b] or -1
        return if x ~= y then x > y else place[a] < place[b]
    end)
    Host.log("seats: " .. table.concat(words, ", "))
    q.on_done(sorted)
    return true
end

Events.on("tick", function()
    for i = #questions, 1, -1 do
        local q = questions[i]
        if count_seats(q) then
            table.remove(questions, i)
            let_seats_go(q)
        end
    end
    for i = #orders, 1, -1 do
        if step(orders[i]) then
            release(i)
        end
    end
end)
local function drop_all()
    for i = #orders, 1, -1 do
        release(i)
    end
    for _, q in questions do
        let_seats_go(q)
    end
    table.clear(questions)
end
Events.on("ended", drop_all)
Events.on("unload", drop_all)

return Vehicles
end

parts["core/view"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Keeps the view still while the settings are open, and says how far the mouse moved meanwhile. Some runners turn the
-- game's camera with the mouse directly. A script can't block that, but it can measure it: so the turn moves our
-- pointer, and you look through a still camera of our own; the game's camera goes on listening to the mouse behind it.
-- On a runner where it does not, the game's camera is put back every frame instead. That works too, but the view shakes.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Settings = require("@/core/settings")

local CAMERA = Host.hash("DEFAULT_SCRIPTED_CAMERA")
local ORDER = 2 -- of the turns; the game's own camera uses the same
local STILL, PUT_BACK, FREE = "Still camera", "Put back", "Free"
local SETTLES = 0.15 -- seconds in which the camera may still swing after the settings open
local LEAST = 0.0003 -- radians a frame; less is not the mouse
local FURTHEST = 0.35 -- radians the game's camera may turn behind the still one, or it hits its limits
local SAME_FRAMES = 20 -- a stick that does not change by a hair for so long is a mouse that a runner turned into one
local CLICKS = 3 -- so many without a sign of the mouse, and the still camera is not for this runner
local SAME_PUSHED = 60 -- the same, for a stick that is pushed all the way
local STUCK_FRAMES = 10
local LOST_AFTER = 1.0

Settings.choice({ tab = "Keys", key = "menu_view", label = "View in this menu", help = "How it is kept still. Try another if the mouse still turns it.", default = "Automatic", options = { "Automatic", STILL, PUT_BACK, FREE } })

local cfg = Settings.values

local View = {}

local on = false
local way = FREE
local camera: number? = nil
local opened, seen_at = 0.0, 0.0
local home_pitch, home_heading, home_tilt = 0.0, 0.0, 0.0 -- where the game's camera looked, and its pitch as put back
local last_pitch, last_heading = 0.0, 0.0
local settled = false
local cut = false -- it was put back in the last frame
local cuts_work = true
local stuck = 0
local moved, furthest = 0.0, 0.0 -- for the log
local stick_x, stick_y, same = 0.0, 0.0, 0
local deaf = false -- the mouse does not get through the still camera on this runner
local heard = false -- it did, in this game
local clicks = 0
local noted: { [string]: boolean } = {}

local function note(text: string)
    if not noted[text] then
        noted[text] = true
        Host.log("view: " .. text)
    end
end

-- How far one direction is from another, the short way round.
local function between(from: number, to: number): number
    return (to - from + math.pi) % (2 * math.pi) - math.pi
end

local function looks(): (number?, number?)
    local pitch, _, heading = Game.call("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", ORDER)
    if type(pitch) ~= "number" or type(heading) ~= "number" or pitch ~= pitch or heading ~= heading then
        return nil, nil
    end
    return pitch, heading
end

local function put_back(heading: number)
    local relative = Game.call("CAMERA::GET_GAMEPLAY_CAM_RELATIVE_HEADING", "->f32")
    if type(relative) == "number" and relative == relative then
        Game.call("CAMERA::_CUT_GAMEPLAY_CAM_TO_RELATIVE_HEADING_AND_PITCH", "f32,f32->", between(0, relative - between(home_heading, heading)), home_tilt)
        cut = true
    end
end

local function stop_filming()
    local made = camera
    if made == nil then
        return
    end
    camera = nil
    Game.call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
    if Game.call("CAMERA::DOES_CAM_EXIST", "i32->b", made) == true then
        Game.call("CAMERA::SET_CAM_ACTIVE", "i32,b->", made, false)
        Game.call("CAMERA::DESTROY_CAM", "i32,b->", made, false)
    end
end

local function film(pitch: number, heading: number): boolean
    local x, y, z = Game.call("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
    local wide = Game.call("CAMERA::GET_GAMEPLAY_CAM_FOV", "->f32")
    if x == nil or type(wide) ~= "number" then
        return false
    end
    local made = Game.call("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32", CAMERA, x, y, z, pitch, 0, heading, math.clamp(wide, 5, 120), true, ORDER)
    if type(made) ~= "number" or made == 0 then
        note("no still camera here")
        return false
    end
    camera = made
    Game.call("CAMERA::SET_CAM_ACTIVE", "i32,b->", made, true)
    Game.call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
    return true
end

local function choose(): string
    if cfg.menu_view ~= "Automatic" then
        return cfg.menu_view
    end
    -- When the game goes on behind the settings, a still camera would lose you.
    return if not cfg.menu_pauses or deaf then PUT_BACK else STILL
end

local function open(now: number)
    local pitch, heading = looks()
    way = choose()
    if way == FREE or pitch == nil or heading == nil or Game.call("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "->b") == false then
        way = FREE -- a scene has the camera, or you want it free
    end
    on, opened, settled, cut, stuck, moved, furthest, same = true, now, false, false, 0, 0, 0, 0
    clicks, cuts_work = 0, true
    if way == FREE then
        return
    end
    local tilt = Game.call("CAMERA::GET_GAMEPLAY_CAM_RELATIVE_PITCH", "->f32")
    home_pitch, home_heading = pitch :: number, heading :: number
    home_tilt = if type(tilt) == "number" and tilt == tilt then tilt else home_pitch
    last_pitch, last_heading = home_pitch, home_heading
    if way == STILL and not film(home_pitch, home_heading) then
        way = PUT_BACK
    end
    note("kept still with \"" .. way .. "\"")
end

-- The still camera gets no mouse, so the game's camera has to be seen again.
local function change(why: string)
    if way ~= STILL or not on or cfg.menu_view ~= "Automatic" then
        return
    end
    stop_filming()
    way = PUT_BACK
    deaf = true
    settled = false
    opened = seen_at
    note(why .. ", so the camera is put back every frame instead")
end

function View.holds(): boolean
    return on and way ~= FREE
end

-- Lets the view go, as it was when the settings opened. Harmless when it was not held.
function View.release()
    if not on then
        return
    end
    on = false
    stop_filming()
    if way ~= FREE then
        local _, heading = looks()
        if heading ~= nil and moved > 0 then
            put_back(heading)
        end
        if moved > 0 then
            note(string.format("\"%s\" worked with the mouse: it moved %.0f degrees in all, and the game's camera was at most %.0f away", way, math.deg(moved), math.deg(furthest)))
        end
    end
end

-- Every frame, with whether the settings are open. Returns how far the mouse turned the camera since the last frame, in
-- radians: to the left, and up.
function View.tick(open_now: boolean): (number, number)
    local now = Host.seconds()
    if not open_now or now == nil or not (cfg.menu_pauses or cfg.menu_mouse) or not Host.game_ready() then
        View.release()
        return 0, 0
    end
    seen_at = now
    if not on then
        open(now)
        return 0, 0
    end
    if way == FREE then
        return 0, 0
    end
    local pitch, heading = looks()
    if pitch == nil or heading == nil then
        return 0, 0
    end
    if not settled then
        settled = now - opened > SETTLES
        last_pitch, last_heading = pitch, heading
        if way == PUT_BACK then
            put_back(heading)
        end
        cut = false
        if not settled then
            return 0, 0
        end
        if way == PUT_BACK then
            put_back(heading)
        end
        return 0, 0
    end
    local left, up = between(last_heading, heading), pitch - last_pitch
    if cut and cuts_work then
        local left_home, up_home = between(home_heading, heading), pitch - home_pitch
        if way == PUT_BACK then
            local waits = math.abs(between(home_heading, last_heading)) + math.abs(last_pitch - home_pitch) > 0.01
            stuck = if waits and math.abs(left) + math.abs(up) < 0.0001 then stuck + 1 else 0
            left, up = left_home, up_home
            if stuck >= STUCK_FRAMES then
                cuts_work, left, up = false, 0, 0
                note("the game's camera does not go back when asked")
            end
        elseif math.abs(left_home) + math.abs(up_home) < math.abs(left) + math.abs(up) then
            left, up = left_home, up_home
        end
    end
    last_pitch, last_heading, cut = pitch, heading, false
    local away = math.max(math.abs(between(home_heading, heading)), math.abs(pitch - home_pitch))
    furthest = math.max(furthest, away)
    if cuts_work and away > (if way == STILL then FURTHEST else LEAST) then
        put_back(heading)
    end
    if math.abs(left) + math.abs(up) < LEAST then
        left, up = 0, 0
    else
        moved += math.abs(left) + math.abs(up)
        heard = heard or way == STILL
    end
    return left, up
end

-- What the sticks say, from the mouse part. A mouse that a runner turned into a stick stays where it was pushed.
function View.stick(x: number, y: number)
    if way == STILL and on and not heard and (x ~= 0 or y ~= 0) then
        same = if x == stick_x and y == stick_y then same + 1 else 0
        if same >= (if math.max(math.abs(x), math.abs(y)) < 0.99 then SAME_FRAMES else SAME_PUSHED) then
            change("the runner turns the mouse into a stick here")
        end
    end
    stick_x, stick_y = x, y
end

-- A click, while nothing said that the mouse moved.
function View.clicked()
    clicks += 1
    if not heard and clicks >= CLICKS then
        change("clicks, but no mouse through the still camera")
    end
end

-- Finds out again what works here, for when you pick another way.
function View.forget()
    View.release()
    deaf, heard, cuts_work = false, false, true
    noted = {}
end

Settings.on_change("menu_view", View.forget)

-- From the other part of the mod, for when the one that holds the settings has stopped running.
function View.watch()
    local now = Host.seconds()
    if on and now ~= nil and now - seen_at > LOST_AFTER then
        View.release()
    end
end

Events.on("unload", View.release)

return View
end

parts["core/wave"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Keeps zombies coming at you until there are so many of them, for the modes where the fight comes to you.

local Game = require("@/core/game")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")

local AWAY = 32.0 -- metres
local LOST = 15.0 -- seconds after which one that never arrived is written off

local Wave = {}

local coming: { number } = {} -- when each one was sent for
local next_at = 0.0
local game = 0

local function write_off()
    for i = #coming, 1, -1 do
        if Game.now - coming[i] > LOST then
            table.remove(coming, i)
        end
    end
end

-- How many were sent for and are not there yet.
function Wave.on_the_way(): number
    write_off()
    return #coming
end

-- Call a few times a second. `most` is how many there should be, `every` the seconds between two.
-- `on_ready` gets each new zombie, and `where` finds a place for one instead of a street around you (both
-- optional).
function Wave.tick(player: string, most: number, every: number, on_ready: ((Zombies.Zombie) -> ())?, where: (() -> (number?, number, number))?)
    write_off()
    if #Zombies.list + #coming >= most or Game.now < next_at then
        return
    end
    next_at = Game.now + every
    local x, y, z = nil, 0.0, 0.0
    if where ~= nil then
        x, y, z = where()
    else
        x, y, z = Spots.near(player, AWAY, true)
    end
    if x == nil then
        if where == nil then
            Zombies.infect_near(player, 1) -- nowhere to put one, so somebody here will have to do
        end
        return
    end
    local sent = Game.now
    local this_game = game
    table.insert(coming, sent)
    Zombies.spawn(x, y, z, function(zombie)
        if this_game ~= game then
            return
        end
        local at = table.find(coming, sent)
        if at ~= nil then
            table.remove(coming, at)
        end
        if zombie ~= nil and on_ready ~= nil then
            on_ready(zombie)
        end
    end)
end

-- When a mode starts and when it is over.
function Wave.reset()
    game += 1
    next_at = 0.0
    table.clear(coming)
end

return Wave
end

parts["core/wear"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Lines a prop of the game up with someone's body. For the zombies' silly hats and for what you wear yourself.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")

-- `bottom` is how far above the middle of the body its underside goes, in metres. For the back it is the
-- height of its middle. `lie` lays a thing that stands on its edge down flat, such as a ring, so that it goes round
-- a neck or a waist.
-- `top` goes before `bottom`: how far up its upper end goes. For a tall thing, whose stand is hidden in the body.
-- `biggest` and `highest` are for one that may be larger, or stick out further above the head, than the others.
type Thing = { model: string, closer: number?, bottom: number, top: number?, lie: boolean?, biggest: number?, highest: number? }

local BEHIND = 0.16 -- metres from the middle of the body to the back
local FLAT = 0.5 -- a thing on the back that is less than this part as high as it is deep lies flat, so it is stood up
local BIGGEST = 1.4 -- metres; anything larger would hide whoever wears it
local HIGHEST = 1.45 -- metres above the middle of the body; whatever would stick out further on a head sits lower
local MISFIT = 12.0 -- centimetres

-- What a prop reports every time, which would fill the log. The bone comes with its last line, "in place".
local EVERYDAY = { "^bone %d", "^model ", "^off %(", "^place kept", "^the game reads" }
local bones: { [string]: string } = {}
local fitted: { [string]: boolean } = {}

local Wear = {}

-- By place and model: the ones that ended up too far off, which should come off again.
Wear.misfits = {} :: { [string]: boolean }

-- The places on your own body that are taken by something you picked: "head", "body" or "back".
Wear.yours = {} :: { [string]: boolean }

-- How far above the middle of its body the thing on somebody's head ends, by body.
Wear.tops = {} :: { [string]: number }

local fits: { [string]: any } = {}
local refused: { [string]: boolean } = {}

function Wear.in_game(thing: Thing): boolean
    if refused[thing.model] then
        return false
    end
    if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(thing.model)) == true then
        return true
    end
    refused[thing.model] = true
    Host.log("no prop called " .. thing.model .. " in this game")
    return false
end

-- Whether it turned out that the game does not make this one.
function Wear.is_refused(model: string): boolean
    return refused[model] == true
end

-- What Host.new_worn_prop needs for it, from the model's own size, or nil until it has loaded.
function Wear.fit(thing: Thing, place: string): any?
    local key = place .. ":" .. thing.model .. (if thing.lie then ":flat" else "")
    if refused[thing.model] then
        return nil
    elseif fits[key] ~= nil then
        return fits[key]
    end
    local hash = Host.model_hash(thing.model)
    if Game.call("STREAMING::HAS_MODEL_LOADED", "u64->b", hash) ~= true then
        return nil
    end
    local low, high = buffer.create(16), buffer.create(16)
    Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", hash, low, high)
    local least, most = {}, {}
    local size = 0.0
    for axis = 1, 3 do
        least[axis] = buffer.readf32(low, axis * 4 - 4)
        most[axis] = buffer.readf32(high, axis * 4 - 4)
        size = math.max(size, most[axis] - least[axis])
    end
    if not (size > 0.05 and size <= (thing.biggest or BIGGEST)) then
        refused[thing.model] = true
        Host.log(string.format("%s is %.2f m, so it is not used", thing.model, size))
        return nil
    end
    local on_back = place == "back"
    local wide, high_up = most[2] - least[2], most[3] - least[3]
    local stood_up = on_back and high_up < wide * FLAT -- a keyboard, say: flat against the back, its top facing out
    local tipped = stood_up or thing.lie == true -- both turn it a quarter, so that what was deep is high
    local thick = if stood_up then high_up else wide
    local tall = if tipped then wide else high_up
    local bottom = if on_back then thing.bottom elseif thing.top ~= nil then thing.top - tall else math.min(thing.bottom, (thing.highest or HIGHEST) - tall)
    fits[key] = {
        models = { thing.model },
        side = -(least[1] + most[1]) / 2,
        forward = (if tipped then 0 else -(least[2] + most[2]) / 2) - (if on_back then BEHIND + thick / 2 - (thing.closer or 0) else 0),
        height = bottom + (if on_back then 0 elseif tipped then wide / 2 else high_up / 2) - (if tipped then (least[2] + most[2]) / 2 else 0),
        pitch = if tipped then -90 else 0,
        key = key,
        top = bottom + tall,
        lift = (least[3] + most[3]) / 2,
        looks = 1, -- they do not stand still for long
        place_key = "gto_place:" .. key,
        log = function(text: string)
            local bone = string.match(text, "^bone (%d+ %(.*)")
            if bone ~= nil then
                bones[thing.model] = bone
            end
            for _, plain in EVERYDAY do
                if string.find(text, plain) ~= nil then
                    return
                end
            end
            if string.find(text, "giving up", 1, true) ~= nil and not refused[thing.model] then
                refused[thing.model] = true -- the game never makes some of them; another one is tried instead
                Wear.misfits[key] = true
            end
            local off = tonumber(string.match(text, "the pin is ([%d%.]+) cm"))
            if off ~= nil and off > MISFIT then
                Wear.misfits[key] = true
            elseif off ~= nil then
                if fitted[key] then
                    return -- once for each prop is enough
                end
                fitted[key] = true
            end
            Host.log(thing.model .. ": " .. text .. (if bones[thing.model] ~= nil then "; bone " .. bones[thing.model] else ""))
        end,
    }
    return fits[key]
end

local asked: { [string]: boolean } = {}

-- The first of these that this game has and that fits. Asks for its model, and is nil until that has loaded.
function Wear.first_fit(things: { Thing }, place: string): any?
    for _, thing in things do
        if Wear.in_game(thing) then
            if not asked[thing.model] then
                asked[thing.model] = true
                Game.call("STREAMING::REQUEST_MODEL", "u64->", Host.model_hash(thing.model))
            end
            local spec = Wear.fit(thing, place)
            if spec ~= nil or not refused[thing.model] then
                return spec
            end
        end
    end
    return nil
end

Events.on("unload", function()
    for model in asked do
        Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Host.model_hash(model))
    end
    table.clear(asked)
end)

return Wear
end

return function(name: string): any
    local part = made[name]
    if part == nil then
        part = parts[name]()
        made[name] = part
    end
    return part
end
