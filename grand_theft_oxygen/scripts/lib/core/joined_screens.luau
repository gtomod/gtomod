-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The smaller scripts of lib/ui in one file, because VISE takes 256 files at most.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["ui/fit"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Words that must not run into what stands next to them.

local Host = require("@/host")

local UI = Host.screens

local Fit = {}

-- The size at which this text is no wider than the room there is, and never more than `size`.
-- The second is how wide the text comes out.
function Fit.size(text: string, size: number, face: string, room: number): (number, number)
    local wide = UI.draw.measure(text, size, face)
    if wide <= room then
        return size, wide
    end
    local fits = math.max(1, math.floor(size * room / wide))
    return fits, UI.draw.measure(text, fits, face)
end

return Fit
end

parts["ui/look"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The mod's colours, taken from the zombie concept sheets. Red, green and blue from 0 to 255.

return {
    INK = { 29, 26, 51 },
    CREAM = { 255, 253, 244 },
    YELLOW = { 255, 201, 60 },
    RED = { 229, 72, 77 },
    BLUE = { 63, 106, 191 },
    TEAL = { 47, 158, 143 },
    BREATH_PALE = { 178, 120, 232 },
    BREATH_DEEP = { 146, 58, 220 },
    ROTTEN = { 158, 186, 128 }, -- cast over you when you are the zombie
    SICK = { 150, 140, 205 }, -- cast over people who have turned
    FIRE = { 255, 120, 24 },
    FLAME = { 255, 206, 74 },
    SMOKE = { 84, 80, 78 },
    WATER = { 120, 200, 245 },
    GOOD = { 120, 232, 96 }, -- words that say something works
    GOOD_ON_CARD = { 32, 122, 44 }, -- the same on the pale cards
    FRESH = { 190, 255, 225 }, -- clean air
    RAINCOAT = { 255, 214, 10 },
    DUST = { 158, 150, 138 },
    SAND = { 226, 220, 200 }, -- empty part of a slider, a switch that is off
}
end

parts["ui/menu"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The mod's page in the VISE Menu, built from the settings list, for players whose game does not show our own settings
-- screen. That menu only has buttons and switches, so a number steps through its presets.
--
-- VISE stops a script that does too much in one go, also while it loads, and menu_bridge.luau goes through every text
-- letter by letter. So the page is put together a few lines a frame, and has no help texts: with them it was also too
-- long for VISE, which then showed no page at all.

local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Settings = require("@/core/joined_base")("core/settings")

local OFF = "Grand Theft Oxygen is switched off. Switch it on first"

local Menu = {}

local bridge = Host.new_menu()
local next_sync = 0.0
local A_FRAME = 6 -- lines put in, or brought up to date, a frame
-- Tabs that are only in our own screen, because VISE takes about 180 lines.
local LEFT_OUT = { Testing = true, ["Which sounds"] = true, ["Test modes"] = true, Powers = true, Colors = true, Presets = true, Cans = true, Limbs = true, Guts = true, Nights = true }
local LEFT_OUT_ITEMS = { phone_app = true, phone_screen = true, phone_real = true, phone_cards = true, home_door = true, home_reach = true, home_mark = true, home_fade = true, home_weapons = true, home_tips = true, mods_page = true, mut_fog = true, other_held = true, other_near = true, other_quiet = true, other_dark = true, zombie_voices = true, voices_volume = true, heart_volume = true, heart_below = true, bite_volume = true, sound_set = true, sounds_on = true, horde_volume = true, sound_walls = true, breeze = true, breeze_price = true, breeze_bad = true, breeze_guns = true, breeze_goes = true, breeze_look = true, radio_often = true, wounds_no_stop = true, start_healthy = true, karen = true, karen_every = true, karen_crowd = true, karen_draws = true, karen_bites = true, karen_now = true, roam_stakes = true, roam_lose = true, roam_air = true, roam_first = true, roam_zombies = true, roam_clear = true, roam_radius = true, roam_spread = true, roam_clean = true, roam_full = true, guns_drop = true, roam_empties = true, roam_drivers = true, roam_people = true, roam_cars = true, roam_radio = true, roam_haven = true, roam_haven_for = true, roam_keep = true, roam_marks = true, roam_reset = true, goal_words = true, after_win = true, round_win = true, you_win = true, swarm_first = true, swarm_more = true, swarm_every = true, swarm_speed = true, swarm_faster = true, swarm_tougher = true, swarm_ammo = true, swarm_cans = true, zombie_marks = true, god_notice = true, you_reach = true, you_real_skin = true, hospital_bill = true, grab_turns = true, map_colors = true, crowd_bites = true, hold_rest = true, round_bites = true, fan_turn = true, house_with = true, house_planks = true, land = true, land_radius = true, land_air = true, land_fades = true, land_keep = true, land_marks = true, circle_color = true, land_reset = true, you_speed = true, you_drive = true, fan_place = true, fan_up = true, fan_ahead = true, grab_style = true, moves_apart = true, wrestle_seconds = true, grab_close = true, you_skin = true, you_props = true, you_fear = true, you_freeze = true, you_fight = true, people_fear = true, house_way = true, breath_route = true, breath_marks = true, keep_bought = true, bus_sit = true, bus_sit_up = true, bus_sit_in = true, bus_sit_on = true, bus_route = true, bus_seats = true, bus_clear = true, bus_clear_range = true, bus_count = true, bus_words = true, bus_voice = true, chased_saved = true, last_few = true, bodies_go = true, bodies_stay = true, medics = true, get_up = true, profile_kept = true, can_chance = true, health_bars = true, hold_way = true, menu_mouse = true, menu_mouse_speed = true, menu_mouse_flip = true, menu_view = true, struggle_button = true, menu_wheel = true, mini_share = true, mini_unique = true, grab_holds = true, hold_seconds = true, armor_strength = true, adrenaline_seconds = true, round_start = true, price_late = true, struggle_key = true, struggle_presses = true, tackles = true, tackle_rest = true, real_hits = true, blood_spray = true, head_shots = true, head_shots_evolved = true, heads_burst = true, menu_pauses = true, gore_has = true }

local page: any = nil
local to_add: { Settings.Item } = {}
local stale: { Settings.Item } = {} -- changed, but not on the page yet
local waits: { [string]: boolean } = {} -- the keys of those

local function value_text(item: Settings.Item): string
    local value = Settings.values[item.key]
    local shown = if item.kind == "number" then string.format(if value % 1 == 0 then "%d%s" else "%g%s", value, item.unit or "") else value
    return Settings.label(item) .. ": " .. shown
end

local function next_preset(item: Settings.Item): number
    local presets = item.presets or { item.min :: number, item.max :: number }
    for _, preset in presets do
        if preset > Settings.values[item.key] then
            return preset
        end
    end
    return presets[1]
end

local function changed(item: Settings.Item)
    if not waits[item.key] then
        waits[item.key] = true
        table.insert(stale, item)
    end
end

local function add(item: Settings.Item)
    local key = item.key
    if item.kind == "action" then
        -- This menu's own labels are not redrawn as things change, so the start button names both.
        local label = if key == "toggle" then "Start or end the outbreak" else Settings.label(item)
        page:add_action(key, label, "", function()
            if Settings.picked("mod_on") == false then
                Notices.say(OFF)
            else
                (item.run :: () -> ())()
            end
        end)
        return
    elseif item.kind == "switch" then
        page:add_toggle(key, Settings.label(item), "", Settings.values[key], function(on)
            Settings.set(key, on)
        end)
    elseif item.kind == "number" or item.kind == "choice" then
        page:add_action(key, value_text(item), "", function()
            if item.kind == "number" then
                Settings.set(key, next_preset(item))
            else
                local options = item.options :: { string }
                Settings.set(key, options[(table.find(options, Settings.values[key]) or 0) % #options + 1])
            end
        end)
    else
        return
    end
    Settings.on_change(key, function()
        changed(item)
    end)
end

-- Call once, after everything has registered its settings. The lines follow in Menu.tick.
function Menu.build()
    page = bridge:add_menu("grand_theft_oxygen", "Grand Theft Oxygen", "Zombie outbreak that dies out in our air.")
    add(Settings.item("mod_on") :: Settings.Item)
    page:add_action("reset", "Reset all settings", "", Settings.reset)
    for _, item in Settings.items do
        if not LEFT_OUT[item.tab] and not LEFT_OUT_ITEMS[item.key] and item.key ~= "mod_on" then
            table.insert(to_add, item)
        end
    end
end

-- One that comes while the game runs.
function Menu.add(item: Settings.Item)
    table.insert(to_add, item)
end

function Menu.tick(now: number)
    for _ = 1, math.min(A_FRAME, #to_add) do
        add(table.remove(to_add, 1) :: Settings.Item)
    end
    if #to_add > 0 then
        return
    end
    for _ = 1, math.min(A_FRAME, #stale) do
        local item = table.remove(stale, 1) :: Settings.Item
        waits[item.key] = nil
        if item.kind == "switch" then
            page:set_toggle(item.key, Settings.values[item.key])
        else
            page:set_label(item.key, value_text(item))
        end
    end
    bridge:poll()
    if bridge:is_dirty() and now >= next_sync then
        next_sync = now + 0.25
        bridge:sync(false)
    end
end

return Menu
end

parts["ui/mouse"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A pointer for the settings. Nothing tells a script where the mouse is, only how far the camera would turn or did
-- turn, so that moves a pointer of our own. pause.luau and view.luau keep the camera itself still. When neither says
-- how the mouse moves, there is no pointer and the keys do everything.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Settings = require("@/core/joined_base")("core/settings")
local View = require("@/core/joined_2")("core/view")

local DEAD_ZONE = 0.02
local STICK_REST = 0.15 -- a pad that lies on the table can read a little
local FAR = 60 -- most units one frame may move it at speed 5
local PER_UNIT = 26 -- units on a screen 1080 high, for a full push at 60 frames a second and speed 5
local PER_RADIAN = 800 -- units for a turn of the camera itself, at speed 5
local FURTHEST = 300 -- units one frame may move it that way at speed 5
local HIDES_AFTER = 5.0 -- seconds without moving or clicking
local WAKES = 0.01 -- radians the camera has to turn before a hidden pointer comes back: it can drift by itself, by less
local DRIFTS = 0.003 -- radians a frame: with friends the game goes on, and its camera creeps by up to 0.001
local WAKES_IN = 0.3 -- seconds without a turn after which that starts from nothing again
local DOT = 22
local MARGIN = 4

Settings.switch({ tab = "Keys", key = "menu_mouse", label = "Mouse in this menu", help = "Move, click, and right-click to go back. The keys always work too.", default = true })
Settings.number({ tab = "Keys", key = "menu_mouse_speed", label = "Mouse speed here", help = "Only in this menu.", default = 5, min = 1, max = 15, step = 1, presets = { 3, 5, 8, 12 } })
Settings.number({ tab = "Keys", key = "menu_wheel", label = "Lines the wheel scrolls", help = "Only in this menu. 0 switches the wheel off here.", default = 2, min = 0, max = 6, step = 1, presets = { 0, 1, 2, 4 } })
Settings.switch({ tab = "Keys", key = "menu_mouse_flip", label = "Flip up and down here", help = "For when the dot goes up as you pull the mouse down.", default = false })

local cfg = Settings.values

local Mouse = { x = 460.0, y = 540.0, moved = false }

local seen = false -- it has moved at least once since the game started
local told = false
local idle = math.huge
local woken_x, woken_y, woken_ago = 0.0, 0.0, 0.0 -- radians so far, and seconds since the last of them
local dx, dy = 0.0, 0.0 -- pushes from -1 to 1
local turned_x, turned_y = 0.0, 0.0 -- radians, to the right and down
local down, was_down = false, false
local back_down, was_back = false, false
-- The wheel picks the next weapon, so that is what a script can see of it.
local WHEEL_UP, WHEEL_DOWN = "INPUT_PREV_WEAPON", "INPUT_NEXT_WEAPON"
local turning = 0 -- which way the wheel turned in the last frame: -1 is up
local wheel = 0 -- the same, but only in the frame in which it starts
local wheel_told = false
local KEYS_REST = 0.25 -- seconds
local keys_rest = 0.0

local function push(name: string, stick: string, turned: number): number
    local control = Host.hash("INPUT_" .. name)
    local value = Game.call("PAD::GET_CONTROL_UNBOUND_NORMAL", "i32,u32->f32", 0, control)
    if type(value) ~= "number" or value ~= value or math.abs(value) < DEAD_ZONE then
        value = Game.call("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, control)
    end
    if type(value) == "number" and value == value and math.abs(value) >= DEAD_ZONE then
        return value
    end
    local tilt = Host.stick(stick)
    return if math.abs(tilt) >= STICK_REST then tilt * turned else 0
end

local function turns_wheel(control: string): boolean
    return Game.call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, Host.hash(control)) == true
end

-- With friends the game goes on behind the settings, and a vehicle that rolls turns the camera all by itself.
function Mouse.rolls(): boolean
    local ped = if Game.together() then Game.call("PLAYER::PLAYER_PED_ID", "->h") else nil
    if not Game.exists(ped) or not Game.in_vehicle(ped) then
        return false
    end
    local speed = Game.call("ENTITY::GET_ENTITY_SPEED", "h->f32", ped)
    return type(speed) == "number" and speed > 1
end

-- Reads the mouse, with how far the camera itself turned to the left and up. Has to come before the controls are
-- blocked for this frame.
function Mouse.sample(left: number, up: number)
    dx, dy, turned_x, turned_y, wheel = 0, 0, 0, 0, 0
    if not cfg.menu_mouse then
        return
    end
    if cfg.menu_wheel > 0 then
        local way = if turns_wheel(WHEEL_UP) then -1 elseif turns_wheel(WHEEL_DOWN) then 1 else 0
        if way ~= turning then
            wheel, turning = way, way
        end
        if wheel ~= 0 and not wheel_told then
            wheel_told = true
            Host.log("mouse: the wheel scrolls the settings")
        end
    end
    dx, dy = push("LOOK_LR", "RX", 1), push("LOOK_UD", "RY", -1)
    View.stick(dx, dy)
    local drifts = Game.together() and math.abs(left) + math.abs(up) < DRIFTS
    if dx == 0 and dy == 0 and not drifts and not Mouse.rolls() then -- else the camera turned because of the same push
        turned_x, turned_y = -left, -up
    end
end

function Mouse.shown(): boolean
    return seen and idle < HIDES_AFTER
end

-- Once a frame while the settings are on screen.
function Mouse.tick(dt: number, width: number)
    was_down, was_back = down, back_down
    if not cfg.menu_mouse then
        down, back_down, Mouse.moved, idle = false, false, false, math.huge
        return
    end
    down, back_down = Host.key_held("LMB"), Host.key_held("RMB")
    keys_rest = if Mouse.shown() and (down or back_down) then KEYS_REST else math.max(0, keys_rest - dt)
    local speed = cfg.menu_mouse_speed / 5
    local scale = PER_UNIT * speed * math.clamp(dt * 60, 0.5, 2)
    local far = FAR * speed
    local turns = turned_x ~= 0 or turned_y ~= 0
    woken_ago = if turns then 0 else woken_ago + dt
    if Mouse.shown() or woken_ago > WAKES_IN then
        woken_x, woken_y = 0, 0
    end
    if turns and not Mouse.shown() then
        woken_x += turned_x
        woken_y += turned_y
        turns = math.abs(woken_x) + math.abs(woken_y) >= WAKES
        turned_x, turned_y = woken_x, woken_y -- nothing is lost of what it took to wake it
    end
    Mouse.moved = turns or dx ~= 0 or dy ~= 0
    if Mouse.moved then
        local by_x, by_y = dx * scale, dy * scale
        if turns then
            by_x, by_y, far = turned_x * PER_RADIAN * speed, turned_y * PER_RADIAN * speed, FURTHEST * speed
        end
        if cfg.menu_mouse_flip then
            by_y = -by_y
        end
        Mouse.x = math.clamp(Mouse.x + math.clamp(by_x, -far, far), MARGIN, width - MARGIN)
        Mouse.y = math.clamp(Mouse.y + math.clamp(by_y, -far, far), MARGIN, 1080 - MARGIN)
        if not seen then
            seen = true
            Host.log(string.format("mouse: it moves the pointer in the settings, read from the %s", if turns then "camera" else "controls"))
        end
    elseif down and not seen and not told then
        told = true
        Host.log("mouse: a click, but this runner does not say how the mouse moves, so there is no pointer")
    end
    if down and not was_down and not Mouse.shown() then
        View.clicked()
    end
    -- A click while it is hidden does nothing: nobody can see what it would hit.
    idle = if Mouse.moved or (down and Mouse.shown()) then 0 else idle + dt
end

-- The settings just opened: a button that is still down from playing does not count as a click.
function Mouse.reset()
    down, back_down = true, true
    was_down, was_back = true, true
    idle = math.huge
    woken_x, woken_y = 0, 0
    dx, dy, turned_x, turned_y, keys_rest, wheel = 0, 0, 0, 0, 0, 0
end

-- The keys take over again.
function Mouse.hide()
    idle = math.huge
end

function Mouse.clicked(): boolean
    return Mouse.shown() and down and not was_down
end

-- -1 for a notch up, 1 for a notch down, else 0.
function Mouse.wheel(): number
    return wheel
end

function Mouse.held(): boolean
    return Mouse.shown() and down
end

function Mouse.went_back(): boolean
    return Mouse.shown() and back_down and not was_back
end

-- A runner can also have the mouse buttons as buttons of a controller. So while one is down, and shortly after, only
-- the pointer counts.
function Mouse.has_the_say(): boolean
    return keys_rest > 0
end

function Mouse.is_in(x: number, y: number, w: number, h: number): boolean
    return Mouse.x >= x and Mouse.x < x + w and Mouse.y >= y and Mouse.y < y + h
end

function Mouse.draw(draw: any)
    if not Mouse.shown() then
        return
    end
    draw.shape("circle", Mouse.x - DOT / 2, Mouse.y - DOT / 2, DOT, DOT, Look.INK)
    draw.shape("circle", Mouse.x - DOT / 2 + 4, Mouse.y - DOT / 2 + 4, DOT - 8, DOT - 8, Look.RED)
end

return Mouse
end

parts["ui/puffs"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Soft clouds drawn in the world: breath, bites and special powers. They all share one limit, because the
-- game draws only so many pieces a frame. Drops and splashes, for blood and goo, have a limit of their own.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")

local MOST = 60
local SMALLEST = 20 -- so a puff still shows from a distance
local SMALLEST_BREATH = 6
local LARGEST = 400
local FADES_IN = 5 -- breath is all there after a fifth of its life

type Puff = {
    x: number,
    y: number,
    z: number,
    vx: number, -- metres a second
    vy: number,
    vz: number,
    born: number,
    life: number, -- seconds
    size: number, -- metres
    thick: number, -- 0 to 1
    color: { number },
    from: any, -- whose breath it is, or nil
}

-- Something wet that flies and falls, or stays where it landed.
type Drop = {
    x: number,
    y: number,
    z: number,
    vx: number,
    vy: number,
    vz: number,
    born: number,
    life: number,
    size: number,
    thick: number,
    color: { number },
    splash: boolean, -- a splash instead of a drop
    flat: boolean, -- it lies on the ground
    edge: { number }?, -- the color of a line around it, as in a cartoon
}

local MOST_GLOWS = 40
local MOST_DROPS = 40
local SMALLEST_DROP = 3
local FALLS = 9.8 -- metres a second, faster every second
local LYING = 0.4 -- how high something flat on the ground looks, next to how wide
local EDGE = 1.22 -- how much bigger the shape behind it is that makes the line
local GOES = 0.35 -- the last part of its life, in which it fades
local YOUR_HEAD, YOUR_FEET, YOUR_WIDTH = 0.95, 1.0, 0.75 -- metres above and below the middle of your body, and across
local THROUGH_YOUR_EYES = 0.9 -- metres: a camera this close does not show you
local CORE = 0.4 -- how much of a cloud's size, from its middle, is thick enough to see

local kit = Host.screens
local glows: { { x: number, y: number, z: number, size: number, thick: number, color: { number } } } = {}
local puffs: { Puff } = {}
local drops: { Drop } = {}
local shown: { { x: number, y: number, size: number, high: number, color: { number }, picture: string } } = {}

-- The faces of those who breathe. Breath fades out where it would be drawn over the face it came from.
type Face = { x: number, y: number, z: number, size: number, frame: number, sx: number?, sy: number, wide: number }
local faces: { [any]: Face } = {}
local frame = 0

local spare: typeof(shown) = {} -- records of the frame before, to be used again
local function put_down(x: number, y: number, size: number, high: number, color: { number }, seen: number, picture: string)
    local s = table.remove(spare) or { x = 0.0, y = 0.0, size = 0.0, high = 0.0, color = { 0.0, 0.0, 0.0, 0.0 }, picture = "" }
    s.x, s.y, s.size, s.high, s.picture = x, y, size, high, picture
    local c = s.color
    c[1], c[2], c[3], c[4] = color[1], color[2], color[3], seen
    table.insert(shown, s)
end

local Puffs = {}

-- Needs x, y, z, size, thick and color. The rest is optional: life (1.5) and vx, vy, vz (it rises slowly).
-- `from` makes it breath, which is drawn as a wisp and stays off the face given for the same one with Puffs.face.
function Puffs.add(spec: any)
    if #puffs >= MOST then
        table.remove(puffs, 1)
    end
    local shift = if spec.from ~= nil then 0 else 0.2
    table.insert(puffs, {
        x = spec.x + (math.random() - 0.5) * shift,
        y = spec.y + (math.random() - 0.5) * shift,
        z = spec.z,
        vx = spec.vx or 0,
        vy = spec.vy or 0,
        vz = spec.vz or 0.55,
        born = Game.now,
        life = spec.life or 1.5,
        size = spec.size,
        thick = spec.thick,
        color = spec.color,
        from = spec.from,
    })
end

-- A soft cloud that stays where it is put, over whatever is there, until Puffs.no_glows. For something that moves,
-- clear them and add them again every frame.
function Puffs.glow(x: number, y: number, z: number, size: number, thick: number, color: { number })
    if #glows < MOST_GLOWS then
        table.insert(glows, { x = x, y = y, z = z, size = size, thick = thick, color = color })
    end
end

-- Needs x, y, z, size, thick, color and life. The rest is optional.
function Puffs.drop(spec: any)
    if #drops >= MOST_DROPS then
        table.remove(drops, 1)
    end
    table.insert(drops, {
        x = spec.x,
        y = spec.y,
        z = spec.z,
        vx = spec.vx or 0,
        vy = spec.vy or 0,
        vz = spec.vz or 0,
        born = Game.now,
        life = spec.life,
        size = spec.size,
        thick = spec.thick,
        color = spec.color,
        splash = spec.splash == true,
        flat = spec.flat == true,
        edge = spec.edge,
    })
end

function Puffs.no_glows()
    table.clear(glows)
end

-- Where someone's face is now, and how wide it is in metres. Again every frame while they breathe.
function Puffs.face(from: any, x: number, y: number, z: number, size: number)
    local f = faces[from]
    if f == nil then
        faces[from] = { x = x, y = y, z = z, size = size, frame = -1, sx = nil, sy = 0, wide = 0 }
    else
        f.x, f.y, f.z, f.size = x, y, z, size
    end
end

function Puffs.no_face(from: any)
    faces[from] = nil
end

function Puffs.clear()
    table.clear(faces)
    table.clear(glows)
    table.clear(puffs)
    table.clear(drops)
    table.clear(shown)
    table.clear(spare)
end

-- Where you are on the screen, and how far from the camera. The clouds are drawn over the picture, so what is behind
-- you has to be left out here.
local you: { x: number, y: number, high: number, wide: number, away: number }? = nil
local cx, cy, cz = nil :: number?, 0.0, 0.0

-- The others who may stand in front of a cloud. Told again in every frame, with Puffs.person.
type Body = { x: number, y: number, high: number, wide: number, away: number }
local OTHERS_HEAD, OTHERS_WIDTH, IN_FRONT = 0.85, 0.5, 0.35 -- metres; so much closer to you than the cloud
local others: { { x: number, y: number, z: number, size: number } } = {}
local bodies: { Body } = {}

function Puffs.any(): boolean
    return #puffs > 0 or #glows > 0
end

function Puffs.person(x: number, y: number, z: number, size: number)
    table.insert(others, { x = x, y = y, z = z, size = size })
end

local function find_others(width: number)
    table.clear(bodies)
    if cx == nil then
        return
    end
    for _, o in others do
        local sx, top = Game.on_screen(o.x, o.y, o.z + OTHERS_HEAD * o.size)
        local bx, bottom = Game.on_screen(o.x, o.y, o.z - YOUR_FEET)
        if sx ~= nil then
            local metre = if bx ~= nil then math.abs(bottom - top) / (OTHERS_HEAD * o.size + YOUR_FEET) * 1080 else 0
            if bx == nil then -- the feet are below the picture
                local mx, middle = Game.on_screen(o.x, o.y, o.z)
                metre, bottom = if mx ~= nil then math.abs(middle - top) / (OTHERS_HEAD * o.size) * 1080 else 0, 1
            end
            table.insert(bodies, { x = sx * width, y = (top + bottom) / 2 * 1080, high = math.abs(bottom - top) * 1080, wide = metre * OTHERS_WIDTH * o.size, away = Game.distance(o.x, o.y, o.z, cx :: number, cy, cz) })
        end
    end
end

-- 0 for a cloud that somebody else stands in front of, up to 1 for one that is clear of everybody.
local function clear_of_others(sx: number, sy: number, size: number, x: number, y: number, z: number): number
    if #bodies == 0 then
        return 1
    end
    local away, reach, clear = Game.distance(x, y, z, cx :: number, cy, cz), size * CORE, 1
    for _, b in bodies do
        if away > b.away + IN_FRONT then
            clear = math.min(clear, math.max((math.abs(sx - b.x) - b.wide / 2) / reach, (math.abs(sy - b.y) - b.high / 2) / reach))
        end
    end
    return math.max(0, clear)
end

local function find_you(width: number)
    you = nil
    cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if cx == nil or not Game.exists(player) then
        return
    end
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local away = Game.distance(x, y, z, cx :: number, cy, cz)
    if away < THROUGH_YOUR_EYES then
        return
    end
    local sx, top = Game.on_screen(x, y, z + YOUR_HEAD)
    local bx, bottom = Game.on_screen(x, y, z - YOUR_FEET)
    if bx == nil and sx ~= nil then
        bottom = 1 -- your feet are below the picture
    elseif sx == nil then
        return
    end
    local high = math.abs(bottom - top) * 1080
    local _, middle = Game.on_screen(x, y, z)
    local metre = math.abs(middle - top) / YOUR_HEAD * 1080
    you = { x = (sx :: number) * width, y = (top + bottom) / 2 * 1080, high = high, wide = metre * YOUR_WIDTH, away = away }
end

-- 0 for a cloud that you stand in front of, 1 for one that is clear of you, and in between at your edges.
local function clear_of_you(sx: number, sy: number, size: number, x: number, y: number, z: number): number
    if you == nil or Game.distance(x, y, z, cx :: number, cy, cz) < you.away + 0.3 then
        return 1
    end
    local reach = size * CORE
    local aside = math.max((math.abs(sx - you.x) - you.wide / 2) / reach, (math.abs(sy - you.y) - you.high / 2) / reach)
    return math.clamp(aside, 0, 1)
end

-- 0 for breath over the face it came from, 1 for breath that is clear of it. It only looks at the screen: seen from
-- the front, what has left the mouth is still right before the face.
local function clear_of_face(from: any, sx: number, sy: number, size: number, width: number): number
    local f = faces[from]
    if f == nil then
        return 1
    end
    if f.frame ~= frame then
        f.frame = frame
        local x, y = Game.on_screen(f.x, f.y, f.z)
        local _, above = Game.on_screen(f.x, f.y, f.z + 0.5)
        f.sx = if x ~= nil and above ~= 0 then x * width else nil
        f.sy = y * 1080
        f.wide = math.abs(y - above) * 2 * 1080 * f.size
    end
    if f.sx == nil then
        return 1
    end
    local away = math.sqrt((sx - f.sx) ^ 2 + (sy - f.sy) ^ 2) - f.wide / 2
    return math.clamp(away / (size * CORE), 0, 1)
end

local function show(x: number, y: number, z: number, wide: number, color: { number }, thick: number, width: number, from: any)
    local sx, sy = Game.on_screen(x, y, z)
    local _, above = Game.on_screen(x, y, z + 0.5)
    if sx ~= nil and above ~= 0 then
        local metre = math.abs(sy - above) * 2 * 1080
        local size = math.min(math.max(metre * wide, if from ~= nil then SMALLEST_BREATH else SMALLEST), LARGEST)
        local clear = clear_of_you(sx * width, sy * 1080, size, x, y, z)
        if clear > 0 then
            clear *= clear_of_others(sx * width, sy * 1080, size, x, y, z)
        end
        if from ~= nil and clear > 0 then
            clear *= clear_of_face(from, sx * width, sy * 1080, size, width)
        end
        if clear > 0.02 then
            put_down(sx * width, sy * 1080, size, size, color, thick * clear, if from ~= nil then "breath" else "puff")
        end
    end
end

local function show_drop(d: Drop, lived: number, width: number)
    local x, y = d.x + d.vx * lived, d.y + d.vy * lived
    local z = if d.splash then d.z else d.z + d.vz * lived - FALLS * lived * lived / 2
    local sx, sy = Game.on_screen(x, y, z)
    local _, above = Game.on_screen(x, y, z + 0.5)
    if sx == nil or above == 0 then
        return
    end
    local size = math.min(math.max(math.abs(sy - above) * 2 * 1080 * d.size, SMALLEST_DROP), LARGEST)
    local left = 1 - lived / d.life
    local seen = d.thick * math.min(1, left / GOES) * clear_of_you(sx * width, sy * 1080, size, x, y, z)
    if seen <= 0.02 then
        return
    end
    local flat, picture = if d.flat then LYING else 1, if d.splash then "splash" else "drop"
    if d.edge ~= nil then
        put_down(sx * width, sy * 1080, size * EDGE, size * EDGE * flat, d.edge, seen, picture)
    end
    put_down(sx * width, sy * 1080, size, size * flat, d.color, seen, picture)
end

-- Works out where each one is on the screen. Once a frame.
function Puffs.tick()
    table.move(shown, 1, #shown, #spare + 1, spare)
    table.clear(shown)
    frame += 1
    if kit == nil or (#puffs == 0 and #glows == 0 and #drops == 0) then
        table.clear(others)
        return
    end
    local width = kit.draw.width()
    find_you(width)
    find_others(width)
    table.clear(others)
    for i = #drops, 1, -1 do
        if Game.now - drops[i].born >= drops[i].life then
            table.remove(drops, i)
        end
    end
    for _, d in drops do
        show_drop(d, Game.now - d.born, width)
    end
    for _, g in glows do
        show(g.x, g.y, g.z, g.size, g.color, g.thick, width)
    end
    for i = #puffs, 1, -1 do
        local p = puffs[i]
        local lived = Game.now - p.born
        local age = lived / p.life
        if age >= 1 then
            table.remove(puffs, i)
            continue
        end
        local grown, there = 0.6 + 0.8 * age, 1 - age
        if p.from ~= nil then
            grown, there = 0.4 + age, (1 - age * age) * math.min(1, age * FADES_IN)
        end
        show(p.x + p.vx * lived, p.y + p.vy * lived, p.z + p.vz * lived, p.size * grown, p.color, p.thick * there, width, p.from)
    end
end

if kit ~= nil then
    kit.hud(function()
        local open = #shown > 0 and not kit.busy()
        local pictures: { [string]: any } = {}
        for _, s in if open then shown else {} do
            if pictures[s.picture] == nil then
                pictures[s.picture] = kit.draw.picture("@/assets/" .. s.picture .. ".png") or kit.draw.picture("@/assets/puff.png") or false
            end
            if pictures[s.picture] then
                kit.draw.image(pictures[s.picture], s.x - s.size / 2, s.y - s.high / 2, s.size, s.high, s.color)
            end
        end
    end)
end

return Puffs
end

parts["ui/shop"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A list to pick from, drawn on the left like the settings panel: Bob's shop, and the ways to end an escort.
-- Zombies do not wait while it is open.
--
-- Items with a `group` are spread over pages of that name; left and right go from one to the next.

local Fit = require("@/core/joined_screens")("ui/fit")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Stage = require("@/core/joined_base")("ui/stage")

local UI = Host.screens

local X, Y, W = 60, 70, 760 -- X changes with the side you want it on
local ROW_H = 56
local TABS_H = 52
local LEFT, RIGHT = X + 34, X + W - 34

type Offer = {
    title: string,
    items: { any },
    fresh: boolean?, -- always opens on the first line
    points: ((string?) -> number)?, -- by page; leave it out where nothing costs points
    unit: ((string?) -> string)?, -- what they are called, by page
    price: (any) -> number | string,
    buy: (any) -> string, -- returns what is said about it
    draw: ((selected: number, said: string, on_top: boolean) -> ())?, -- draws it all itself, side by side: left and right move too
}

local Shop = {}

local offer: Offer? = nil
local selected = 1
local groups: { string } = {} -- empty when there is only one page
local group = 1
local items: { any } = {} -- the ones on this page
local title = "" -- of the last list; the same one opens where you left it
local said = ""
local screen: any = { is_open = false }
local TURN_REST = 0.25 -- seconds between two pages: a key can arrive twice, as itself and as the game's own button
local since_turn = 1.0

local function to_group(wanted: number)
    group, items = wanted, {}
    if offer == nil then
        return
    end
    for _, item in offer.items do
        if #groups == 0 or item.group == groups[group] then
            table.insert(items, item)
        end
    end
end

function screen:update(dt: number): boolean
    local input = UI.input
    since_turn += dt
    local may_turn = #groups > 1 and since_turn >= TURN_REST
    local sideways = offer ~= nil and offer.draw ~= nil and since_turn >= TURN_REST
    if offer == nil or input.pressed("back") then
        return false
    elseif input.pressed("up") or (sideways and input.pressed("left")) then
        since_turn = 0
        selected = (selected - 2) % #items + 1
        said = ""
    elseif input.pressed("down") or (sideways and input.pressed("right")) then
        since_turn = 0
        selected = selected % #items + 1
        said = ""
    elseif may_turn and (input.pressed("left") or input.pressed("tab_left")) then
        since_turn = 0
        to_group((group - 2) % #groups + 1)
        selected, said = 1, ""
    elseif may_turn and (input.pressed("right") or input.pressed("tab_right")) then
        since_turn = 0
        to_group(group % #groups + 1)
        selected, said = 1, ""
    elseif input.pressed("accept") then
        said = offer.buy(items[selected])
    end
    return true
end

local drawn = 0 -- pieces so far in this frame: every letter is one
local MOST, KEYS = 352, 44 -- VISE leaves out what comes after 360, and the line with the keys comes last

local function letters(text: string): number
    return #string.gsub(text, "%s", "")
end

local function words(text: string, x: number, y: number, size: number, color: { number }, more: any?)
    local options = more or {}
    options.size, options.face, options.color = size, options.face or "heavy", color
    drawn += letters(text)
    UI.draw.text(text, x, y, options)
end

-- As many whole sentences of it as there is room for.
local function shortened(text: string, room: number): string
    while letters(text) > room do
        local less = string.match(text, "^(.+)%. .-$")
        if less == nil then
            return text
        end
        text = less
    end
    return text
end

function screen:draw(on_top: boolean)
    if offer == nil then
        return
    elseif offer.draw ~= nil then
        offer.draw(selected, said, on_top)
        return
    end
    local draw = UI.draw
    drawn = 6
    X = Stage.side(W, 60, draw.width())
    LEFT, RIGHT = X + 34, X + W - 34
    local rows = Y + (if #groups > 1 then 118 + TABS_H else 118)
    local bottom = rows + #items * ROW_H
    draw.rect(X, Y, W, bottom - Y + 176, Look.INK)
    draw.rect(X + 8, Y + 8, W - 16, 96, Look.RAINCOAT)
    draw.rect(X + 8, Y + 110, W - 16, bottom - Y + 8, Look.CREAM) -- the keys stand on the dark strip below it
    words(offer.title, LEFT, Y + 32, 44, Look.INK)
    local points = if offer.points ~= nil then offer.points(groups[group]) else math.huge
    if offer.points ~= nil then
        words(string.format("%d %s", points, if offer.unit ~= nil then offer.unit(groups[group]) else "points"), RIGHT, Y + 38, 32, Look.INK, { align = "right" })
    end
    if #groups > 1 then
        local wide = (RIGHT - LEFT) / #groups
        for i, name in groups do
            local x = LEFT + (i - 1) * wide
            if i == group then
                draw.rect(x, Y + 118, wide, TABS_H - 10, Look.INK)
            end
            words(name, x + wide / 2, Y + 125, 26, if i == group then Look.YELLOW else Look.INK, { align = "center" })
        end
    end
    for i, item in items do
        local y = rows + (i - 1) * ROW_H
        if i == selected then
            draw.rect(LEFT - 14, y, RIGHT - LEFT + 28, ROW_H, Look.INK)
            draw.rect(LEFT - 10, y + 4, RIGHT - LEFT + 20, ROW_H - 8, Look.YELLOW)
        end
        local mid = y + ROW_H / 2 - 17
        local price = offer.price(item)
        local room = RIGHT - LEFT - 36 - draw.measure(tostring(price), 28, "heavy")
        local size = Fit.size(item.name, 28, "bold", room)
        words(item.name, LEFT + 4, mid + 17 * (1 - size / 28), size, Look.INK, { face = "bold" })
        words(tostring(price), RIGHT - 8, mid, 28, if type(price) == "string" or points >= price then Look.INK else Look.RED, { align = "right" })
    end
    words(if said ~= "" then said else shortened(items[selected].help, MOST - KEYS - drawn), LEFT, bottom + 14, 25, Look.INK, { face = if said ~= "" then "bold" else "plain", wrap = RIGHT - LEFT })
    if on_top then
        require("@/core/joined_2")("core/use_key").settle(UI.input)
        local Keys = require("@/core/joined_extras")("ui/keys")
        Keys.line(draw, UI.input, { { "accept", if offer.points ~= nil then "buy" else "pick" } }, LEFT, bottom + 141, 21, Look.CREAM, Look.INK, "left", true)
        if #groups > 1 then
            Keys.line(draw, UI.input, { { { "tab_left", "tab_right" }, "pages" } }, (LEFT + RIGHT) / 2, bottom + 141, 21, Look.CREAM, Look.INK, "center", true)
        end
        Keys.line(draw, UI.input, { { "back", "close" } }, RIGHT, bottom + 141, 21, Look.CREAM, Look.INK, "right", true)
    end
end

function screen:_opened()
    self.is_open = true
end

function screen:_closed()
    self.is_open = false
end

-- False when this VISE cannot show it.
function Shop.open(new_offer: Offer): boolean
    if UI == nil then
        return false
    end
    if new_offer.title ~= title or new_offer.fresh then
        title, selected, group = new_offer.title, 1, 1
    end
    offer = new_offer
    said = ""
    table.clear(groups)
    for _, item in new_offer.items do
        if item.group ~= nil and table.find(groups, item.group) == nil then
            table.insert(groups, item.group)
        end
    end
    to_group(math.clamp(group, 1, math.max(#groups, 1)))
    selected = math.clamp(selected, 1, math.max(#items, 1))
    if not screen.is_open then
        UI.focus(screen)
    end
    return true
end

function Shop.is_open(): boolean
    return screen.is_open
end

-- Closes it on the next frame.
function Shop.close()
    offer = nil
end

return Shop
end

parts["ui/sounds"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Everything zombies do that can be heard, and the short sounds around them. A sound comes from whoever makes it, goes
-- along with them, and gets quieter and duller the further off they are. Who recorded what is in licenses/Sounds.txt.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")

local FOLDER = "@/assets/sounds/"
local NEAR, FAR = 3.0, 45.0 -- metres: as loud as it gets, and not to be heard any more
local MOUTH = 0.6 -- metres above the middle of a body
local VARIES = 0.15 -- how much quieter one can be than the last
local WALLS = 0.4 -- how much is left of it with a wall in between
local MOST = 16 -- of ours at once; VISE plays 32 for all mods together
local READ_EVERY = 1.0 -- seconds between two files that are read ahead once you play
local LOOK_AGAIN = 0.25 -- seconds between two looks at which have ended

local NEW, OLD, MIX = "New", "khaosm0nst3r's", "A mix"
local TURNS, OFF = "Take turns", "Off"

-- To change a sound, change it here. `files` are the new ones, `old` those by khaosm0nst3r. With more than one, the same
-- never plays twice running, and with `label` you can pick one of them. `voices` says which files are one and the same
-- voice: whoever turns gets a voice and keeps it. `old_loud` brings the old ones to the loudness of the new. `most` is how many of a kind can be heard at once, `loud` how loud it is
-- next to a bite, `setting` a loudness of its own.
type Kind = { files: { string }, old: { string }?, old_loud: number?, voices: { { number } }?, label: string?, most: number?, loud: number?, setting: string? }
local KINDS: { [string]: Kind } = {
    bite = { label = "Bites", files = { "bite_1", "bite_2", "bite_3", "bite_4", "bite_5" }, old = { "chomp" }, most = 4, setting = "bite_volume" },
    feed = { label = "Feeding", files = { "feed_1", "feed_2", "feed_3" }, most = 2, loud = 0.6, setting = "bite_volume" },
    grab = { label = "Grabbing you or others", files = { "grab_1", "grab_2", "grab_3" }, most = 2, loud = 0.7 },
    growl_man = {
        label = "Growls of men",
        files = { "growl_man_a1", "growl_man_a2", "growl_man_a3", "growl_man_a4", "growl_man_b1", "growl_man_b2", "growl_man_b3", "growl_man_c1", "growl_man_c2" },
        voices = { { 1, 4 }, { 5, 7 }, { 8, 9 } },
        old = { "voice_man_1", "voice_man_2", "voice_man_3" },
        old_loud = 0.7,
        setting = "voices_volume",
    },
    growl_woman = {
        label = "Growls of women",
        files = { "growl_woman_a1", "growl_woman_a2", "growl_woman_a3", "growl_woman_b1", "growl_woman_c1" },
        voices = { { 1, 3 }, { 4, 4 }, { 5, 5 } },
        old = { "runner/runner_scream_woman_4" },
        old_loud = 0.35,
        loud = 0.8,
        setting = "voices_volume",
    },
    runner_man = { label = "Screams of men who run", files = { "runner_man_1", "runner_man_2", "runner_man_3" }, old = { "runner/runner_scream_man_4" }, old_loud = 0.65, loud = 0.85 },
    runner_woman = { label = "Screams of women who run", files = { "runner_woman_1", "runner_woman_2" }, old = { "runner/runner_scream_woman_4" }, old_loud = 0.5, loud = 0.85 },
    hit = { label = "When you hit one", files = { "hit_1", "hit_2" }, most = 2, loud = 0.6 },
    death = { label = "Last breath", files = { "death_1", "death_2" }, most = 3, loud = 0.7 },
    cough = { label = "Coughs", files = { "cough_1", "cough_2", "cough_3", "cough_4" }, most = 3 },
    wheeze = { label = "Wheezes", files = { "wheeze_1", "wheeze_2", "wheeze_3" }, most = 3 },
    horde = { label = "Horde in the distance", files = { "horde_1", "horde_2" }, most = 2, loud = 0.35, setting = "horde_volume" },
    burp = { label = "Burps", files = { "burp_1", "burp_2" } },
    pop = { label = "Pops", files = { "pop_1", "pop_2" } },
    burst = { files = { "burst" }, most = 4 },
}
-- Those that are played by their own name.
local OTHERS = { "boing", "glug", "gust", "heartbeat", "horn", "karen_snooty", "karen_charge", "karen_taxes", "karen_air", "karen_concern", "karen_jacket", "karen_bitten_1", "karen_bitten_2", "karen_bitten_3", "splash", "stomp", "tumble", "vacuum", "water_burst", "whistle" }
local ORDER = { "growl_man", "growl_woman", "runner_man", "runner_woman", "grab", "bite", "feed", "hit", "death", "cough", "wheeze", "horde", "burp", "pop" }

Settings.switch({ tab = "Display", key = "sounds_on", label = "Zombie sounds", help = "Off silences all of them, powers and your heartbeat too. The police radio has its own switch.", default = true })
Settings.number({ tab = "Display", key = "sound_volume", label = "Sound effects", help = "How loud all of it is. 0 is off.", unit = "%", default = 80, min = 0, max = 200, step = 10, presets = { 0, 40, 80, 120, 200 } })
Settings.choice({ tab = "Display", key = "sound_set", label = "Sound set", help = "Bites, growls and screams: the new ones, the ones by khaosm0nst3r or both.", default = NEW, options = { NEW, OLD, MIX } })
Settings.number({ tab = "Display", key = "bite_volume", label = "Loudness of bites", help = "And of feeding. On top of Sound effects. 0 is off.", unit = "%", default = 100, min = 0, max = 200, step = 10, presets = { 0, 50, 100, 150, 200 } })
Settings.number({ tab = "Display", key = "horde_volume", label = "Loudness of the horde", help = "A murmur when several are around. On top of Sound effects. 0 is off.", unit = "%", default = 100, min = 0, max = 200, step = 10, presets = { 0, 50, 100, 150, 200 } })
Settings.switch({ tab = "Display", key = "sound_walls", label = "Quieter through walls", help = "When one of you is indoors and the other is not.", default = true })

local cfg = Settings.values

type Playing = { id: number, ped: string, kind: string }
local playing: { Playing } = {}
local last: { [any]: string } = {} -- by the list it came from
local look_at = 0.0
local own: { [any]: { string } } = {} -- the files of one voice

local Sounds = {}

local function pick(list: { string }): string
    local i = math.random(#list)
    if list[i] == last[list] and #list > 1 then -- not the same one twice running
        i = i % #list + 1
    end
    last[list] = list[i]
    return list[i]
end

local by_name: { [string]: { [string]: string } } = {} -- of a kind: what the choice says, and the file

-- The file to play now, or nil when you switched this kind off. `lot`, from 0 to 1, stands for whose voice it is.
local function file_of(kind: string, lot: number?): string?
    local one = KINDS[kind]
    local choice = if one.label ~= nil then cfg["sound_" .. kind] else TURNS
    if choice == OFF then
        return nil
    elseif choice ~= TURNS then
        return by_name[kind][choice]
    end
    local chance = lot or math.random()
    if one.old ~= nil and (cfg.sound_set == OLD or cfg.sound_set == MIX and chance < 0.5) then
        return if lot ~= nil then one.old[math.floor(lot * 1000) % #one.old + 1] else pick(one.old)
    elseif lot == nil or one.voices == nil then
        return pick(one.files)
    end
    local from = one.voices[math.floor(lot * 1000) % #one.voices + 1]
    if own[from] == nil then
        own[from] = table.move(one.files, from[1], from[2], 1, {})
    end
    return pick(own[from])
end

-- How loud a file is next to the new ones.
local function level(one: Kind, file: string?): number
    return if one.old_loud ~= nil and table.find(one.old :: { string }, file :: string) ~= nil then one.old_loud else 1
end

local function room_of(ped: string): number
    local room = Game.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped)
    return if type(room) == "number" and room ~= 0 and Game.call("INTERIOR::IS_VALID_INTERIOR", "i32->b", room) == true then room else 0
end

local function start(kind: string, file: string, ped: string, volume: number, near: number, far: number, varies: boolean): boolean
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) or not Game.exists(ped) then
        return false
    end
    if not cfg.sounds_on then
        return false
    end
    volume *= cfg.sound_volume / 100 * (if varies then 1 - VARIES * math.random() else 1)
    if volume <= 0 then
        return false
    end
    local path = FOLDER .. file .. ".wav"
    if ped == player then
        return Host.play_sound(path, volume)
    end
    local x, y, z = Game.position(ped)
    local px, py, pz = Game.position(player)
    if x == nil or px == nil or Game.distance(x, y, z, px, py, pz) >= far or #playing >= MOST then
        return false
    end
    if cfg.sound_walls and room_of(ped) ~= room_of(player) then
        volume *= WALLS
    end
    local heard, id = Host.play_at(path, x, y, z + MOUTH, near, far, volume)
    if id ~= nil then
        table.insert(playing, { id = id, ped = ped, kind = kind })
    end
    return heard
end

local function how_many(kind: string): number
    local n = 0
    for _, one in playing do
        n += if one.kind == kind then 1 else 0
    end
    return n
end

-- One of a kind from the list above, or a file of its own. `loud` makes it quieter still, 1 when left out. `lot`, from 0 to
-- 1, stands for whose voice it is. Returns the name of the file, when it played.
function Sounds.at(kind: string, ped: string, loud: number?, near: number?, far: number?, lot: number?): string?
    local one = KINDS[kind]
    local volume = loud or 1
    local file: string? = kind
    if one ~= nil then
        if one.most ~= nil and how_many(kind) >= one.most then
            return nil
        end
        volume *= one.loud or 1
        if one.setting ~= nil then
            volume *= cfg[one.setting] / 100
        end
        file = if volume > 0 then file_of(kind, lot) else nil
        volume *= level(one, file)
    end
    return if file ~= nil and start(kind, file, ped, volume, near or NEAR, far or FAR, one ~= nil) then file else nil
end

-- What you pick is heard at once, one at a time.
local sample: number? = nil
local function let_hear(kind: string)
    if sample ~= nil then
        Host.stop_sound(sample)
        sample = nil
    end
    local file = file_of(kind)
    if file ~= nil and cfg.sounds_on and cfg.sound_volume > 0 then
        local _, id = Host.play_sound(FOLDER .. file .. ".wav", cfg.sound_volume / 100 * level(KINDS[kind], file))
        sample = id
    end
end

for _, kind in ORDER do
    local one = KINDS[kind]
    local options, files = { TURNS }, {}
    for i, file in one.files do
        table.insert(options, tostring(i))
        files[tostring(i)] = file
    end
    for i, file in one.old or {} do
        local name = if #(one.old :: { string }) > 1 then OLD .. " " .. i else OLD
        table.insert(options, name)
        files[name] = file
    end
    table.insert(options, OFF)
    by_name[kind] = files
    Settings.choice({ tab = "Which sounds", key = "sound_" .. kind, label = one.label :: string, help = "All of them in turn, always the same one, or none. You hear what you pick.", default = TURNS, options = options })
    Settings.on_change("sound_" .. kind, function()
        let_hear(kind)
    end)
end

Settings.on_change("sounds_on", function()
    if not cfg.sounds_on then
        for _, one in playing do
            Host.stop_sound(one.id)
        end
    end
end)

-- Every file is read once, while the game loads, so that nothing halts when it is first heard. What is left goes slowly.
local to_read: { string } = table.clone(OTHERS)
for _, one in KINDS do
    for _, list in { one.files, one.old or {} } do
        for _, file in list do
            if table.find(to_read, file) == nil then -- one of the old ones serves two kinds
                table.insert(to_read, file)
            end
        end
    end
end
local all_files, at_load, next_read = #to_read, 0, 0.0

local function read_ahead()
    local loading = not Host.game_ready() or Game.screen_hidden()
    local now = Host.seconds() or 0
    if not loading and now < next_read and next_read < now + READ_EVERY then
        return
    end
    next_read = now + READ_EVERY
    at_load += if loading then 1 else 0
    Host.read_sound(FOLDER .. table.remove(to_read) .. ".wav")
    if #to_read == 0 then
        Host.log(string.format("sounds: %d files read ahead, %d of them while the game loaded", all_files, at_load))
    end
end

-- Every frame: sounds walk along with whoever makes them.
function Sounds.tick()
    if #to_read > 0 then
        read_ahead()
    end
    if #playing == 0 then
        return
    end
    local now = Host.seconds() or 0
    if now >= look_at or look_at > now + LOOK_AGAIN then
        look_at = now + LOOK_AGAIN
        for i = #playing, 1, -1 do
            if not Host.sound_plays(playing[i].id) then
                table.remove(playing, i)
            end
        end
    end
    for _, one in playing do
        if Game.exists(one.ped) then
            local x, y, z = Game.position(one.ped)
            if x ~= nil then
                Host.move_sound(one.id, x, y, z + MOUTH)
            end
        end
    end
end

return Sounds
end

parts["core/heads"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Where a zombie's head really is, also when it is on the ground.
--
-- The game has more than one way to ask. Which of them it answers, and rightly, is found out for each character while
-- one of them stands upright, when it is known where a head has to be, or lying down, if head and hips are both told.
-- Without an answer, one that is down is known by other signs, and Heads.at says that it does not know the head.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Zombies = require("@/core/zombies")

local HEAD, HIPS = 31086, 11816 -- the game's numbers for SKEL_Head and SKEL_Pelvis
local STANDING = 0.65 -- metres from the middle of a body up to the head, for when the game does not tell
local TO_THE_MIDDLE = 0.07 -- metres on from the bone, which is at the top of the neck, into the head
local LOWEST, HIGHEST, ASIDE = 0.45, 1.1, 0.45 -- metres: where the head of someone upright can be, from the middle of the body
local FURTHEST = 4.0 -- metres: a body that slid away from where the game says it is
local FLAT = 0.6 -- the way from hips to head climbs less than this: it is not upright
local LOW = 0.6 -- metres: the middle of a body this close to the ground is not standing
local BONES = 400 -- the most a character has
local LEARN_EVERY = 0.25
local NECK_TO_HIPS = { 0.35, 0.95 } -- metres: how far those two are apart on a grown person
local LEARN_TRIES = 8 -- a character that is bent over or in a car now may stand straight a little later

type Head = {
    x: number,
    y: number,
    z: number,
    down: boolean, -- it is lying or bent over
    known: boolean, -- false: the game did not say, and this is where it would be if it stood
    hips: boolean, -- the game says where the hips are too, so lx, ly, lz is not a guess
    lx: number, -- the hips
    ly: number,
    lz: number,
}
-- One piece of a body: from one point to another, and how thick it is around that line.
type Piece = { x: number, y: number, z: number, tx: number, ty: number, tz: number, thick: number }
type Way = { name: string, head: number, hips: number?, on: number }

-- Arms and legs, from the body outward, with how far apart the bones of a grown person can be. The first is measured from
-- the hips for a leg, and from the head for an arm.
type Limb = { bones: { string }, from_head: boolean, first: number, thick: number }
local LIMBS: { Limb } = {}
for _, side in { "L", "R" } do
    table.insert(LIMBS, { bones = { "SKEL_" .. side .. "_Thigh", "SKEL_" .. side .. "_Calf", "SKEL_" .. side .. "_Foot" }, from_head = false, first = 0.35, thick = 0.14 })
    table.insert(LIMBS, { bones = { "SKEL_" .. side .. "_UpperArm", "SKEL_" .. side .. "_Forearm", "SKEL_" .. side .. "_Hand" }, from_head = true, first = 0.5, thick = 0.11 })
end
local SHORTEST, LONGEST = 0.1, 0.65 -- metres from one of these to the next
local TRUNK = 0.24 -- half as wide as a chest with the clothes on
local TRUNK_DOWN = 0.19 -- half as thick as one on the ground, which you see from its side
local SHOULDERS = 0.7 -- how far up from the hips to the head the chest goes; the head is not part of it
local LEGS = 0.9 -- metres down from the hips, for when the game does not say where the legs are

local Heads = {}

local limb_bones: { [string]: { { number } } } = {} -- by character: the numbers of those bones, in the order of LIMBS

local ways: { [string]: Way | false } = {} -- by character; false when nothing answers
local tries: { [string]: number } = {}
local next_learn = 0.0

local function by_number(ped: string, bone: number): (number?, number, number)
    local x, y, z = Game.call("PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", ped, bone, 0.0, 0.0, 0.0)
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" or (x == 0 and y == 0 and z == 0) then
        return nil, 0, 0
    end
    return x, y, z
end

local function by_place(ped: string, bone: number?): (number?, number, number)
    if type(bone) ~= "number" or bone < 0 then
        return nil, 0, 0
    end
    local x, y, z = Game.call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", ped, bone)
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" or (x == 0 and y == 0 and z == 0) then
        return nil, 0, 0
    end
    return x, y, z
end

local function read(ped: string, way: Way, bone: number?): (number?, number, number)
    if way.name == "number" then
        return by_number(ped, bone :: number)
    end
    return by_place(ped, bone)
end

local function model_of(ped: string): string
    return tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped))
end

-- Whether it is on the ground, going by everything but its bones.
function Heads.is_down(ped: string): boolean
    if Game.call("PED::IS_PED_RAGDOLL", "h->b", ped) == true or Game.call("PED::_IS_PED_LYING_DOWN", "h->b", ped) == true then
        return true
    end
    local up = Game.call("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", "h,b->f32", ped, false)
    return type(up) == "number" and up > -1 and up < LOW
end

local function candidates(ped: string): { Way }
    return {
        { name = "number", head = HEAD, hips = HIPS, on = TO_THE_MIDDLE },
        {
            name = "index",
            head = Game.call("PED::GET_PED_BONE_INDEX", "h,i32->i32", ped, HEAD) or -1,
            hips = Game.call("PED::GET_PED_BONE_INDEX", "h,i32->i32", ped, HIPS),
            on = TO_THE_MIDDLE,
        },
        {
            name = "name",
            head = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash("SKEL_Head")) or -1,
            hips = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash("SKEL_Pelvis")),
            on = TO_THE_MIDDLE,
        },
    }
end

-- Goes through all the bones of someone upright: the head is just below the highest one, the hips are in the middle.
local function search(ped: string, x: number, y: number, z: number): Way?
    local bones: { { i: number, x: number, y: number, z: number } } = {}
    local top, missing = -math.huge, 0
    for i = 0, BONES - 1 do
        local bx, by, bz = by_place(ped, i)
        if bx == nil then
            missing += 1
            if missing >= 8 then
                break
            end
        else
            missing = 0
            table.insert(bones, { i = i, x = bx - x, y = by - y, z = bz - z })
            if math.abs(bx - x) < ASIDE and math.abs(by - y) < ASIDE and bz - z < HIGHEST then
                top = math.max(top, bz - z)
            end
        end
    end
    if top < LOWEST then
        return nil
    end
    local tx, ty, count = 0, 0, 0 -- the middle of all that is as high as a head
    for _, b in bones do
        if b.z > top - 0.2 and b.z <= top and math.abs(b.x) < ASIDE and math.abs(b.y) < ASIDE then
            tx, ty, count = tx + b.x, ty + b.y, count + 1
        end
    end
    tx, ty = tx / count, ty / count
    local head, head_off, hips, hips_off = -1, math.huge, nil, math.huge
    for _, b in bones do
        local off = Game.distance(b.x, b.y, b.z, tx, ty, top - 0.12)
        if off < head_off then
            head, head_off = b.i, off
        end
        off = Game.distance(b.x, b.y, b.z, 0, 0, 0)
        if off < hips_off then
            hips, hips_off = b.i, off
        end
    end
    return { name = "search", head = head, hips = hips, on = 0 }
end

local function learn(ped: string, model: string, upright: boolean)
    local x, y, z = Game.position(ped)
    if x == nil then
        return
    end
    local said = {}
    local found: Way? = nil
    for _, way in candidates(ped) do
        local hx, hy, hz = read(ped, way, way.head)
        if hx == nil then
            table.insert(said, way.name .. " nothing")
        else
            table.insert(said, string.format("%s %.2f %.2f %.2f", way.name, hx - x, hy - y, hz - z))
            local lx, ly, lz = read(ped, way, way.hips)
            local long = if lx ~= nil then Game.distance(hx, hy, hz, lx, ly, lz) else 0
            -- Two bones that far apart, both on the body, are a head and hips, however it stands.
            if found == nil and long > NECK_TO_HIPS[1] and long < NECK_TO_HIPS[2] and lx ~= nil and Game.distance(lx, ly, lz, x, y, z) < NECK_TO_HIPS[2] then
                found = way
            end
            if found == nil and upright and math.abs(hx - x) < ASIDE and math.abs(hy - y) < ASIDE and hz - z > LOWEST and hz - z < HIGHEST then
                found = way
            end
        end
    end
    if found == nil and not upright then
        return -- it has to stand first
    end
    if found == nil then
        if not Host.may_search_bones() then
            return -- another time
        end
        found = search(ped, x, y, z)
        tries[model] = (tries[model] or 0) + 1
        if found == nil and tries[model] < LEARN_TRIES then
            return
        end
    end
    ways[model] = found or false
    Host.log(string.format("head of %s %s: %s; using %s", model, if upright then "upright" else "down", table.concat(said, ", "), if found ~= nil then string.format("%s, bone %d", found.name, found.head) else "none"))
end

-- The head of this body, whose middle the game says is at x, y, z.
-- `into` is filled and given back, for somebody who is done with it before asking again.
function Heads.at(ped: string, x: number, y: number, z: number, into: Head?): Head
    local model = model_of(ped)
    if ways[model] == nil and Heads.is_down(ped) then -- it fell before anyone like it was seen standing (bug 90)
        learn(ped, model, false)
    end
    local way = ways[model]
    if way then -- never one that has not been right
        local hx, hy, hz = read(ped, way, way.head)
        if hx ~= nil and Game.distance(hx, hy, hz, x, y, z) < FURTHEST then
            local lx, ly, lz = read(ped, way, way.hips)
            local long = if lx ~= nil then Game.distance(hx, hy, hz, lx, ly, lz) else 0
            local sure = long >= 0.2 and long <= 1.3
            if not sure then -- those can't be the hips
                lx, ly, lz = x, y, z
                long = Game.distance(hx, hy, hz, x, y, z)
            end
            local on = if long > 0.2 and long < 1.6 then way.on / long else 0
            if on == 0 and way.on > 0 then
                lx, ly, lz = hx, hy, hz -- only the head is sure
            end
            local h = into or {} :: any
            h.x, h.y, h.z = hx + (hx - lx :: number) * on, hy + (hy - ly) * on, hz + (hz - lz) * on
            h.down = if lx == hx and ly == hy and lz == hz then Heads.is_down(ped) else (hz - lz) / long < FLAT
            h.known, h.hips = true, sure
            h.lx, h.ly, h.lz = lx :: number, ly, lz
            return h
        end
    end
    local h = into or {} :: any
    h.x, h.y, h.z, h.down = x, y, z + STANDING, Heads.is_down(ped)
    h.known, h.hips, h.lx, h.ly, h.lz = false, false, x, y, z
    return h
end

local function numbers_for(ped: string, model: string): { { number } }
    local all = limb_bones[model]
    if all == nil then
        all = {}
        for i, limb in LIMBS do
            all[i] = {}
            for k, name in limb.bones do
                local number = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash(name))
                all[i][k] = if type(number) == "number" then number else -1
            end
        end
        limb_bones[model] = all
    end
    return all
end

-- The body as it is right now, piece by piece, for a head that is known. Also says how many arms and legs the game told of.
function Heads.pieces(ped: string, head: Head): ({ Piece }, number)
    local hx, hy, hz = head.lx, head.ly, head.lz
    if not head.hips then
        local x, y, z = Game.position(ped)
        if x ~= nil then
            hx, hy, hz = x, y, z
        end
    end
    local trunk = if head.down then TRUNK_DOWN else TRUNK
    local pieces: { Piece } = {
        {
            x = hx,
            y = hy,
            z = hz,
            tx = hx + (head.x - hx) * SHOULDERS,
            ty = hy + (head.y - hy) * SHOULDERS,
            tz = hz + (head.z - hz) * SHOULDERS,
            thick = trunk,
        },
    }
    local told, legs = 0, 0
    for i, numbers in numbers_for(ped, model_of(ped)) do
        local limb = LIMBS[i]
        local px, py, pz = hx, hy, hz
        if limb.from_head then
            px, py, pz = head.x, head.y, head.z
        end
        local found: { Piece } = {}
        for k, number in numbers do
            local x, y, z = by_place(ped, number)
            local far = if x ~= nil then Game.distance(x, y, z, px, py, pz) else math.huge
            if x == nil or far > (if k == 1 then limb.first else LONGEST) or (k > 1 and far < SHORTEST) then
                break -- that is no arm or leg
            end
            if k > 1 then
                table.insert(found, { x = px, y = py, z = pz, tx = x, ty = y, tz = z, thick = limb.thick })
            end
            px, py, pz = x, y, z
        end
        if #found == #numbers - 1 then
            told += 1
            legs += if limb.from_head then 0 else 1
            table.move(found, 1, #found, #pieces + 1, pieces)
        end
    end
    if legs < 2 then
        local tx, ty, tz = hx, hy, hz - LEGS
        if head.down then -- about as far on from the hips as the head is on the other side
            tx, ty, tz = 2 * hx - head.x, 2 * hy - head.y, 2 * hz - head.z
        end
        table.insert(pieces, { x = hx, y = hy, z = hz, tx = tx, ty = ty, tz = tz, thick = trunk })
    end
    return pieces, told
end

local for_a_moment = {} :: any
-- Whether this much of the way from its hips to its head goes up, or nil when the game does not tell.
function Heads.straight(ped: string, much: number): boolean?
    local x, y, z = Game.position(ped)
    if x == nil then
        return nil
    end
    local head = Heads.at(ped, x, y, z, for_a_moment)
    if not head.known or not head.hips then
        return nil
    end
    local long = Game.distance(head.x, head.y, head.z, head.lx, head.ly, head.lz)
    if long <= 0.1 then
        return nil
    end
    return (head.z - head.lz) / long >= much
end

-- The number of the bone that a hat goes on, or nil when the game does not name it.
function Heads.bone(ped: string): number?
    local way = ways[model_of(ped)]
    if way and way.name ~= "number" then
        return way.head
    end
    local head = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash("SKEL_Head"))
    local hips = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash("SKEL_Pelvis"))
    local hx, hy, hz = by_place(ped, head)
    local lx, ly, lz = by_place(ped, hips)
    if hx == nil or lx == nil then
        return nil
    end
    local long = Game.distance(hx, hy, hz, lx, ly, lz)
    return if long > NECK_TO_HIPS[1] and long < NECK_TO_HIPS[2] then head else nil
end

-- All that the game says about this body now, for the log.
function Heads.tell(ped: string): string
    local x, y, z = Game.position(ped)
    if x == nil then
        return "no body"
    end
    local way = ways[model_of(ped)]
    local parts = {
        "using " .. (if way == nil then "nothing yet" elseif way == false then "none" else way.name),
        string.format(
            "ragdoll %s, lying %s, up %s",
            tostring(Game.call("PED::IS_PED_RAGDOLL", "h->b", ped)),
            tostring(Game.call("PED::_IS_PED_LYING_DOWN", "h->b", ped)),
            tostring(Game.call("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", "h,b->f32", ped, false)):sub(1, 5)
        ),
    }
    local all = candidates(ped)
    if way and way.name == "search" then
        table.insert(all, way)
    end
    for _, one in all do
        local hx, hy, hz = read(ped, one, one.head)
        table.insert(parts, one.name .. " " .. (if hx ~= nil then string.format("%.2f %.2f %.2f", hx - x, hy - y, hz - z) else "nothing"))
    end
    return table.concat(parts, ", ")
end

Events.on("tick", function()
    if Game.now < next_learn then
        return
    end
    next_learn = Game.now + LEARN_EVERY
    for _, z in Zombies.list do
        if z.lies_until == nil and Game.exists(z.ped) and not Game.dead(z.ped) then
            local model = model_of(z.ped)
            if ways[model] == nil and not Heads.is_down(z.ped) then
                learn(z.ped, model, true)
                return
            end
        end
    end
end)

return Heads
end

parts["core/hits"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Notices when you hurt a zombie, and how you killed one. Fires "hit" with the zombie, the health it lost
-- and the weapon in your hands. Fires "lost_health" with the zombie and how much, whoever or whatever did it.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Shield = require("@/core/joined_2")("core/shield")
local Zombies = require("@/core/zombies")

local UNARMED = 0xA2719263
local JUST_NOW = 4.0 -- seconds: a zombie you hurt this long ago dies of it, unless somebody else did it
local DIES_WITHIN = 0.6 -- seconds after one through the head
local CERTAIN = 10000 -- that much harm is meant to kill
local STILL_UP = 0.15 -- seconds after which one that should be dead is made dead (bug 99)
local ARMS_LENGTH = 3.0 -- metres
local SAME_BLOW = 0.3 -- seconds: it dies of a blow of yours no longer ago than this, whoever else the game names
local SWING = 5.0 -- metres: a blow can knock it back a bit
local KNOCKED_OUT = 10 -- what this game leaves of somebody's health when it knocks them out
local LOGGED = 12 -- kills written to vise.log in each game, to check what the real game answers

type Kill = { melee: boolean, headshot: boolean, splash: boolean }

local Hits = {}

local health: { [string]: number } = {}
local splashed: { [string]: boolean } = {} -- hurt last by a blast of ours, not by the weapon itself
local finished_by: { [string]: number } = {} -- the weapon whose extra damage came last
local through_head: { [string]: number } = {} -- when; the game can take a moment to notice that it is dead
local hurt: { [string]: { at: number, weapon: number } } = {} -- when you last hurt it, and with what
local thrown: { weapon: number, at: number }? = nil -- a bat or the like that has just left your hands
local doomed: { [string]: number } = {} -- shot in the head for good, whatever else happens to its health
local held = 0
local carried: { [number]: boolean } = {} -- everything you had in your hands in this game that is not for swinging
local logged, unsure = 0, 0
local out_cold, refilled = 0, 0

function Hits.weapon(player: string): number
    local weapon = Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", player)
    return if type(weapon) == "number" then weapon else 0
end

-- The guns you have had in your hands in this game.
function Hits.guns(): { number }
    local list = {}
    for weapon in carried do
        table.insert(list, weapon)
    end
    return list
end

local function is_melee(weapon: any): boolean
    return weapon == UNARMED or (type(weapon) == "number" and Game.call("WEAPON::IS_WEAPON_MELEE_WEAPON", "u32->b", weapon) == true)
end

-- Whether you fight with your fists or something to swing. With empty hands the game sometimes answers 0.
local function swings(player: string): boolean
    local weapon = Hits.weapon(player)
    return weapon == 0 or is_melee(weapon)
end

local function metres_between(ped: string, player: string): number?
    local x, y, z = Game.position(ped)
    local px, py, pz = Game.position(player)
    return if x ~= nil and px ~= nil then Game.distance(x, y, z, px, py, pz) else nil
end

-- What you hurt somebody with just now: a bat you have thrown is no longer in your hands.
local function used(player: string): number
    return if thrown ~= nil and Game.now - thrown.at < JUST_NOW then thrown.weapon else Hits.weapon(player)
end

local function watch_hands(player: string)
    local now = Hits.weapon(player)
    if now ~= held then
        if held ~= UNARMED and held ~= 0 and is_melee(held) then
            thrown = { weapon = held, at = Game.now }
        end
        held = now
        if now ~= 0 and not is_melee(now) then
            carried[now] = true
        end
    end
    if thrown ~= nil and (now == thrown.weapon or Game.call("PED::IS_PED_SHOOTING", "h->b", player) == true) then
        thrown = nil -- it was not thrown, or something else is in use since
    end
end

-- Whether the health it has just lost is your doing. The game does not always say so for a bat or a fist.
local function by_you(ped: string, player: string): boolean
    if Game.call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", ped, player, true, true) == true then
        return true
    end
    if thrown ~= nil and Game.now - thrown.at < JUST_NOW then
        return Game.call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ANY_PED", "h->b", ped) ~= true
    end
    if Game.call("PED::IS_PED_IN_MELEE_COMBAT", "h->b", player) ~= true or not swings(player) then
        return false
    end
    local away = metres_between(ped, player)
    return away ~= nil and away < ARMS_LENGTH
end

-- Damage from you that does not set off another "hit".
local function harm(z: Zombies.Zombie, amount: number, player: string)
    Game.damage(z.ped, amount, player)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped)
    if type(now) == "number" then
        health[z.ped] = now
    end
    hurt[z.ped] = { at = Game.now, weapon = used(player) }
end

-- Your bullet hit it, whether or not it lost health. Some bleed out a moment later, and then the game names nobody.
function Hits.touched(z: Zombies.Zombie, player: string)
    hurt[z.ped] = { at = Game.now, weapon = Hits.weapon(player) }
end

-- More damage on top of a hit. If it kills, it counts as that weapon's kill.
function Hits.bonus(z: Zombies.Zombie, amount: number, player: string)
    finished_by[z.ped] = Hits.weapon(player)
    harm(z, amount, player)
end

-- The same for a bullet through the head, in the game's own words a headshot.
function Hits.through_head(z: Zombies.Zombie, amount: number, player: string)
    through_head[z.ped] = Game.now
    if amount >= CERTAIN then
        doomed[z.ped] = Game.now
    end
    Hits.bonus(z, amount, player)
end

-- Damage to a zombie standing near the one you hit.
function Hits.splash(z: Zombies.Zombie, amount: number, player: string)
    if not Game.dead(z.ped) then
        splashed[z.ped] = true
        harm(z, amount, player)
    end
end

-- Takes health from a zombie without it being anyone's doing.
function Hits.wither(z: Zombies.Zombie, amount: number)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped)
    if type(now) == "number" and now > amount then
        health[z.ped] = now - math.floor(amount)
        Grab.withered(z.ped, health[z.ped])
        Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", z.ped, health[z.ped], Game.NOBODY, false, false)
    end
end

local function last_hurt(ped: string): string
    return if hurt[ped] ~= nil then string.format("you hurt it %.1f s before", Game.now - hurt[ped].at) else "you never hurt it"
end

-- Whether you hurt it no longer ago than so many seconds.
function Hits.lately(z: Zombies.Zombie, seconds: number): boolean
    local last = hurt[z.ped]
    return last ~= nil and Game.now - last.at <= seconds
end

local function how_far(ped: string, player: string): string
    local away = metres_between(ped, player)
    return if away ~= nil then string.format("%.0f m", away) else "unknown"
end

-- On a friend's PC the game often says nothing at all of who shot a copy of the host's zombie: neither that it lost health to you nor,
-- once it is dead, who did it. Nobody but you can have done that there, unless another player has just wounded it. So your last shots
-- are kept, and one that went through it is what it died of.
local RAYS, RAY_LASTS, THEIRS_LASTS = 16, 1.2, 1.5 -- how many; seconds
local WIDE, TALL, HEAD_AT, HEAD_WIDE = 0.7, 1.1, 0.65, 0.35 -- metres from the middle of a body
local rays: { { at: number, line: { number } } } = {}
local theirs: { [string]: number } = {} -- when another player wounded it
local guessed = 0

local function keep_ray()
    local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
    if cx ~= nil then
        table.insert(rays, { at = Game.now, line = { cx, cy, cz, dx, dy, dz } })
        if #rays > RAYS then
            table.remove(rays, 1)
        end
    end
end

-- Whether one of your last shots went through it, and through its head.
local function went_through(ped: string): (boolean, boolean)
    local x, y, z = Game.position(ped)
    local through, head = false, false
    if x == nil then
        return through, head
    end
    for _, ray in rays do
        local l = ray.line
        local along = (x - l[1]) * l[4] + (y - l[2]) * l[5] + (z - l[3]) * l[6]
        if Game.now - ray.at <= RAY_LASTS and along > 0 then
            local ox, oy, oz = l[1] + l[4] * along - x, l[2] + l[5] * along - y, l[3] + l[6] * along - z
            local aside, more = math.sqrt(ox * ox + oy * oy), along * 0.01
            through = through or aside < WIDE + more and math.abs(oz) < TALL + more
            head = head or aside < HEAD_WIDE and math.abs(oz - HEAD_AT) < HEAD_WIDE
        end
    end
    return through, head
end

-- How you killed a zombie that has just died, or nil when it was not you.
function Hits.kill(z: Zombies.Zombie, player: string): Kill?
    if not Game.exists(z.ped) then
        return nil
    end
    local killer = Game.call("PED::GET_PED_SOURCE_OF_DEATH", "h->h", z.ped)
    local driving = if Game.in_vehicle(player) then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else nil
    local by_car = driving ~= nil and killer == driving
    local named = killer == player or by_car
    -- For a bat the game may name the bat, or nobody. Then it is yours if you were the last to hurt it.
    if not named then
        local last = hurt[z.ped]
        local blow = last ~= nil and Game.now - last.at < SAME_BLOW -- the butt of a gun too
        local before = health[z.ped]
        if before ~= nil and before > 0 and by_you(z.ped, player) then -- the blow that killed it, not seen yet
            hurt[z.ped] = { at = Game.now, weapon = used(player) }
        end
        local mine = hurt[z.ped] ~= nil and Game.now - hurt[z.ped].at < JUST_NOW
        local someone = Game.valid(killer) and killer ~= z.ped and Game.exists(killer) and Game.call("ENTITY::IS_ENTITY_A_PED", "h->b", killer) == true
        if someone and not blow and swings(player) then -- in a crowd it can name the one beside it
            local away = metres_between(z.ped, player)
            blow = away ~= nil and away < ARMS_LENGTH and Game.call("PED::IS_PED_PERFORMING_MELEE_ACTION", "h,i32,u32->b", player, 0, 0) == true
        end
        if someone and blow then
            local away = metres_between(z.ped, player)
            blow = away ~= nil and away < SWING
        end
        local counts = mine and (blow or not someone)
        if unsure < LOGGED then
            unsure += 1
            Host.log(string.format("the game does not name you for this kill: it names %s, cause %s, %s, %s away, so it %s", if someone then "someone else" elseif Game.valid(killer) then "a thing" else "nobody", tostring(Game.call("PED::GET_PED_CAUSE_OF_DEATH", "h->u32", z.ped)), last_hurt(z.ped), how_far(z.ped, player), if counts then "counts" else "does not count"))
        end
        if not counts and z.remote and not someone and not swings(player) and (theirs[z.ped] == nil or Game.now - theirs[z.ped] > THEIRS_LASTS) then
            if Game.call("PED::IS_PED_SHOOTING", "h->b", player) == true then
                keep_ray()
            end
            local through, head = went_through(z.ped)
            if through then
                counts = true
                hurt[z.ped] = { at = Game.now, weapon = Hits.weapon(player) }
                through_head[z.ped] = if head then Game.now else nil
            end
            if guessed < LOGGED then
                guessed += 1
                Host.log(string.format("kill: nobody is named for a copy that died, health before %s, your shots of the last second %s, through the head %s", tostring(before), if through then "went through it, so it is yours" else "went elsewhere", tostring(head)))
            end
        end
        if not counts then
            return nil
        end
    end
    local splash = splashed[z.ped] == true
    local weapon = Game.call("PED::GET_PED_CAUSE_OF_DEATH", "h->u32", z.ped)
    if not splash and finished_by[z.ped] ~= nil and weapon == UNARMED then
        weapon = finished_by[z.ped]
    end
    if not is_melee(weapon) and (not named or weapon == 0) and hurt[z.ped] ~= nil then
        weapon = hurt[z.ped].weapon
    end
    local melee = is_melee(weapon)
    if not melee and named and not carried[weapon] and swings(player) then
        -- The game can name a cause for a bat or a fist that is no weapon it knows (bug 34). Up close and with nothing
        -- else in your hands since the start, it was a blow.
        local away = metres_between(z.ped, player)
        melee = away ~= nil and away < SWING
    end
    local shot_there = through_head[z.ped] ~= nil and Game.now - through_head[z.ped] < DIES_WITHIN
    local headshot = shot_there or Game.call("PED::_PED_WAS_KILLED_BY_HEADSHOT", "h->b", z.ped) == true
    if logged < LOGGED then
        logged += 1
        Host.log(string.format("kill: weapon %s, in hand 0x%08X, %s away, melee %s, headshot %s, splash %s", if type(weapon) == "number" then string.format("0x%08X", weapon) else "unknown", Hits.weapon(player), how_far(z.ped, player), tostring(melee), tostring(headshot), tostring(splash)))
    end
    return {
        melee = melee and not splash and not by_car,
        headshot = headshot and not melee and not splash,
        splash = splash,
    }
end

-- One with a reserve of health is dead once only that is left; see core/zombies.luau.
local function finish_off(z: Zombies.Zombie, player: string)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped)
    if type(now) ~= "number" or now <= 0 or now > Zombies.reserve(z) then
        return
    end
    local last = hurt[z.ped]
    if last ~= nil and Game.now - last.at < JUST_NOW then
        Hits.bonus(z, now, player)
    end
    if not Game.dead(z.ped) then
        Game.kill(z.ped, if last ~= nil and Game.now - last.at < JUST_NOW then player else Game.NOBODY)
    end
end

-- A bad fall knocks a zombie out, and the game then takes nearly all of its health and gives some back when it wakes up
-- (bug 115). It keeps what it had, unless it was your blow that did it. A special one always does: it would be dead.
local function knocked_out(z: Zombies.Zombie, before: number, now: number, player: string): boolean
    if now ~= KNOCKED_OUT or before <= KNOCKED_OUT or doomed[z.ped] ~= nil or Game.dead(z.ped) then
        return false
    end
    local yours = by_you(z.ped, player)
    if out_cold < LOGGED then
        out_cold += 1
        Host.log(string.format("knocked out: health %d to %d, evolved %s, by you %s", before, now, tostring(z.evolved), tostring(yours)))
    end
    if yours and not z.boss then
        return false
    end
    Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", z.ped, before, Game.NOBODY, false, false)
    return true
end

Events.on("tick", function()
    if Outbreak.phase == "off" or #Zombies.list == 0 then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    watch_hands(player)
    if Game.together() and Game.call("PED::IS_PED_SHOOTING", "h->b", player) == true then
        keep_ray()
    end
    for _, z in table.clone(Zombies.list) do
        local now = if Game.exists(z.ped) then Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped) else nil
        if type(now) ~= "number" then
            continue
        end
        local before = health[z.ped]
        if before ~= nil and now < before and knocked_out(z, before, now, player) then
            now = before
        elseif before == KNOCKED_OUT and now > before and refilled < LOGGED then
            refilled += 1
            Host.log(string.format("knocked out: the game gave it %d health back", now - before))
        end
        if before ~= nil and now < before and doomed[z.ped] == nil and not is_melee(Hits.weapon(player)) and Shield.absorbs(z.ped, before - now) and now > 0 then
            now = before
            Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", z.ped, now, Game.NOBODY, false, false)
        end
        health[z.ped] = now
        if before ~= nil and now < before then
            Events.fire("lost_health", z, before - now) -- to whatever it was
        end
        if before ~= nil and now < before and by_you(z.ped, player) then
            hurt[z.ped] = { at = Game.now, weapon = used(player) }
            splashed[z.ped] = nil
            Events.fire("hit", z, before - now, Hits.weapon(player))
        end
        if doomed[z.ped] ~= nil and Game.now - doomed[z.ped] > STILL_UP then
            doomed[z.ped] = math.huge -- once; and it stays marked, for its health can go later than its life
            if now > 0 and not Game.dead(z.ped) then
                Host.log(string.format("a headshot left it %d health, so it is finished off", now))
                through_head[z.ped] = Game.now
                Game.kill(z.ped, player)
            end
        end
        if z.boss and Game.exists(z.ped) then
            finish_off(z, player)
        end
    end
end)
-- One that you were fighting, but that something else finished off.
Events.on("died", function(z, cause)
    if cause ~= "shot" and hurt[z.ped] ~= nil and unsure < LOGGED then
        unsure += 1
        Host.log(string.format("not your kill: it died of %s, %s", cause, last_hurt(z.ped)))
    end
end)
Events.on("gore_from", function(z)
    theirs[z.ped] = Game.now
end)
Events.on("body_gone", function(z)
    doomed[z.ped] = nil
    theirs[z.ped] = nil
end)
Events.on("started", function()
    thrown, held = nil, 0
    table.clear(carried)
    logged, unsure, guessed = 0, 0, 0
    table.clear(rays)
    table.clear(theirs)
    out_cold, refilled = 0, 0
end)
Events.on("ended", function()
    table.clear(health)
    table.clear(splashed)
    table.clear(finished_by)
    table.clear(through_head)
    table.clear(doomed)
    table.clear(hurt)
end)

return Hits
end

parts["core/blood"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Blood, or goo, when you shoot or hit a zombie. The player picks how much on the Play page.
--
-- What is red comes from the game alone: its own spray when a bullet really goes in (core/shield.luau), particles
-- (core/spurts.luau), marks on the body and pools on the ground. What we draw ourselves looks laid over the picture, so
-- only Cartoony has that, as goo.
-- Every pool stays and costs the game something to draw, so there is a limit to how many come in a
-- minute and how close together. "Show the blood" and "Show its parts" on the Testing page show what there is.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Heads = require("@/core/joined_screens")("core/heads")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Spurts = require("@/core/joined_2")("core/spurts")
local Zombies = require("@/core/zombies")

local NONE, CARTOONY, NORMAL, REALISTIC, GORY = "None", "Cartoony", "Normal", "Realistic", "Gory"

type Level = {
    spray: boolean, -- whether the game's particle may come on top, see core/spurts.luau
    trail: number, -- seconds after a hit in which it leaves spots where it goes
    marks: { number }, -- how strong the game's marks on the body are after each hit; the last one stays
    wound: number, -- how much it goes on bleeding, 0 to 1
    pool: number, -- how big a pool is under one that dies, in metres; 0 for none
    spots: number, -- smaller ones around it, and under it with every hit
    pools_a_minute: number,
}

-- Which hashes the game answers to is known from other mods for this version of it. Names from older games do nothing.
local FACE, BODY = 0x34299488, 0xD7D636E5
local MORE = 0x2222B503 -- on top of those, from the third hit on
local WOUND_KIND = 0x5226

local LEVELS: { [string]: Level } = {
    [CARTOONY] = { spray = false, trail = 0, marks = {}, wound = 0, pool = 0, spots = 0, pools_a_minute = 0 },
    [NORMAL] = { spray = false, trail = 0, marks = { 0.25, 0.4 }, wound = 0, pool = 0.25, spots = 0, pools_a_minute = 8 },
    [REALISTIC] = { spray = true, trail = 6, marks = { 0.4, 0.6, 0.8 }, wound = 0.6, pool = 0.5, spots = 1, pools_a_minute = 16 },
    [GORY] = { spray = true, trail = 15, marks = { 0.6, 0.75, 0.9, 1.0 }, wound = 1.0, pool = 0.7, spots = 4, pools_a_minute = 40 },
}
local DROPS, DROP_SIZE, DROP_FAST, SPLASH = 6, 0.11, 3.2, 0.6 -- of the goo: how many, metres, metres a second, metres
local GOO = { { 104, 214, 62 }, { 176, 92, 232 }, { 255, 126, 190 } } -- slime green, breath purple, bubble gum

local SHOT_EVERY = 0.12 -- seconds; one shot lasts more than a frame
local SHOT_NOT_BLOW = 0.35 -- the health a bullet takes does not count as a blow for this long
local POOLS_APART = 0.45 -- metres
local REMEMBERED = 60.0 -- seconds, in which a pool counts
local FORGETS = 30.0 -- seconds without a hit before the marks start again
local WIPE_EVERY = 0.5
local WIPE_FOR = 4.0 -- seconds after a hit in which the game's own blood is wiped off
local SEEN = 45.0 -- metres
local TRAIL_EVERY = 1.2 -- seconds
local LIES_AFTER = 1.2 -- seconds after it died, when it is on the ground
local GOO_STAYS = 5.0

type Hurt = { ped: string, hits: number, at: number, shot_at: number, bleeds: boolean, pools: boolean?, wipe_at: number, trail_at: number }
type Body = { ped: string, at: number, level: string }

local cfg = Rules.values
local hurt: { [any]: Hurt } = {} -- by zombie
local shown_as: { [any]: string } = {} -- a level of its own, in the Testing mode
local bodies: { Body } = {}
local pools: { { x: number, y: number, at: number } } = {}
local told_burst = false

local Blood = {}

Blood.levels = { NORMAL, REALISTIC, GORY, CARTOONY }

Settings.choice({
    tab = "Play",
    key = "blood",
    label = "Blood",
    help = "When you shoot or hit zombies. None wipes off what the game shows, Cartoony is goo.",
    default = NORMAL,
    options = { NONE, CARTOONY, NORMAL, REALISTIC, GORY },
})
Settings.switch({ tab = "Display", key = "heads_burst", label = "Heads burst in Gory", help = "From a headshot that kills. Not on our own characters.", default = true })

local function level_of(z: any): string
    return shown_as[z] or cfg.blood
end

-- What the game shows ------------------------------------------------------------------------------------

local function mark(ped: string, pack: number, much: number)
    Game.call("PED::APPLY_PED_DAMAGE_PACK", "h,u32,f32,f32->", ped, pack, much, 1.0)
end

local function wound(ped: string, much: number, first: boolean)
    if first then
        Game.call("PED::_SET_BLEEDING_WOUND_EFFECT_ON_PED", "h,i32,i32,v3,v3,f32->", ped, 1, WOUND_KIND, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, much)
    else
        Game.call("PED::_UPDATE_BLEEDING_WOUND_EFFECT_ON_PED", "h,f32->", ped, much)
    end
end

local function wipe(ped: string)
    Game.call("PED::CLEAR_PED_BLOOD_DAMAGE", "h->", ped)
end

local function ground_under(ped: string): (number?, number, number)
    local x, y, z = Game.position(ped)
    local up = Game.call("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", "h,b->f32", ped, false)
    if x == nil or type(up) ~= "number" or up < -1 or up > 2.5 then
        return nil, 0, 0 -- on stairs of a tower, in the air, or unknown
    end
    return x, y, z - up
end

local function pool(x: number, y: number, z: number, size: number, most: number)
    while #pools > 0 and Game.now - pools[1].at > REMEMBERED do
        table.remove(pools, 1)
    end
    if #pools >= most then
        return
    end
    for _, p in pools do
        if math.abs(p.x - x) < POOLS_APART and math.abs(p.y - y) < POOLS_APART then
            return
        end
    end
    table.insert(pools, { x = x, y = y, at = Game.now })
    Game.call("GRAPHICS::_ADD_BLOOD_POOL_AT_COORDS_WITH_PARAMS", "v3,f32,f32,f32,b,f32,b->", x, y, z, size, size, 0.0, true, 1.0, false)
end

local function spots(ped: string, level: Level, count: number, away: number)
    local x, y, z = ground_under(ped)
    if x == nil then
        return
    end
    for _ = 1, count do
        local around, far = math.random() * 2 * math.pi, away * (0.6 + math.random() * 0.6)
        pool(x + math.cos(around) * far, y + math.sin(around) * far, z, 0.06 + math.random() * 0.14, level.pools_a_minute)
    end
end

-- What flies -------------------------------------------------------------------------------------------

local function spray(level: Level, goo: boolean, x: number, y: number, z: number, head: boolean, player: string, theirs: boolean?)
    local px, py, pz = Game.position(player)
    if px == nil or Game.distance(x, y, z, px, py, pz) > SEEN then
        return
    end
    local away = math.max(0.1, math.sqrt((x - px) ^ 2 + (y - py) ^ 2))
    local bx, by = (x - px) / away, (y - py) / away -- on from you, the way the bullet goes
    if not goo then
        if level.spray then
            Spurts.play(x, y, z, math.atan2(bx, -by)) -- back toward you
            if theirs then -- your own bullets bring the game's blood by themselves, a friend's don't
                Spurts.out(x + bx * 0.15, y + by * 0.15, z, math.atan2(-bx, by), 1)
            end
        end
        return
    end
    Puffs.drop({ x = x, y = y, z = z, size = SPLASH * (if head then 1.4 else 1), thick = 1, color = GOO[math.random(#GOO)], life = 0.45, splash = true, edge = Look.INK })
    for _ = 1, DROPS * (if head then 2 else 1) do
        local fast = DROP_FAST * (0.4 + math.random() * 0.6)
        Puffs.drop({
            x = x,
            y = y,
            z = z,
            vx = bx * fast * 0.5 + (math.random() - 0.5) * fast,
            vy = by * fast * 0.5 + (math.random() - 0.5) * fast,
            vz = math.random() * fast * 0.8 + 0.3,
            size = DROP_SIZE * (0.6 + math.random() * 0.9),
            thick = 0.95,
            color = GOO[math.random(#GOO)],
            life = 0.45 + math.random() * 0.3,
            edge = Look.INK,
        })
    end
end

-- Goo on the ground, where the game has nothing for us.
local function puddle(ped: string)
    local x, y, z = ground_under(ped)
    if x ~= nil then
        Puffs.drop({ x = x, y = y, z = z + 0.03, size = 1.3, thick = 0.9, color = GOO[math.random(#GOO)], life = GOO_STAYS, splash = true, flat = true, edge = Look.INK })
    end
end

-- Hits ---------------------------------------------------------------------------------------------------

local function record(z: any): Hurt
    local h = hurt[z]
    if h == nil or h.ped ~= z.ped or Game.now - h.at > FORGETS then
        h = { ped = z.ped, hits = 0, at = -math.huge, shot_at = if h ~= nil then h.shot_at else -math.huge, bleeds = false, pools = nil, wipe_at = 0, trail_at = 0 }
        hurt[z] = h
    end
    return h
end

-- One hit at this spot.
function Blood.hit(z: any, head: boolean, x: number, y: number, height: number, player: string, theirs: boolean?)
    local zx, zy, zz = Game.position(z.ped)
    if not theirs and zx ~= nil then
        Events.fire("gore", z, string.format("b %d %d %d %d", if head then 1 else 0, (x - zx) * 100, (y - zy) * 100, (height - zz) * 100))
    end
    local h = record(z)
    h.at = Game.now
    local name = level_of(z)
    local level = LEVELS[name]
    local ours = name ~= NONE and name ~= CARTOONY
    if h.pools ~= ours then
        h.pools = ours
        Game.call("PED::_SET_BLOOD_POOLS_ENABLED_FOR_PED", "h,b->", z.ped, ours)
    end
    if not ours then
        wipe(z.ped)
        h.wipe_at = Game.now + WIPE_EVERY
    end
    if level == nil then
        return
    end
    spray(level, name == CARTOONY, x, y, height, head, player, theirs)
    h.hits += 1
    local much = level.marks[h.hits]
    if much ~= nil then
        mark(z.ped, if head then FACE else BODY, much)
        if h.hits >= 2 and name == GORY then
            mark(z.ped, MORE, much)
        end
    end
    if level.wound > 0 then
        wound(z.ped, level.wound, not h.bleeds)
        h.bleeds = true
    end
    if level.spots > 0 then
        spots(z.ped, level, if name == GORY then 2 else 1, 0.5)
    end
end

-- Shows one zombie at a level of its own, whatever is picked.
function Blood.show_as(z: any, name: string?)
    shown_as[z] = name
end

-- For the Testing page: the parts one by one, each on a zombie of its own, to see which ones the game shows.
Blood.parts = {
    { name = "1 face", show = function(ped: string) mark(ped, FACE, 1.0) end },
    { name = "2 body", show = function(ped: string) mark(ped, BODY, 1.0) end },
    { name = "3 more", show = function(ped: string) mark(ped, MORE, 1.0) end },
    { name = "4 wound", show = function(ped: string) wound(ped, 1.0, true) end },
    {
        name = "5 pool",
        show = function(ped: string)
            local x, y, z = ground_under(ped)
            if x ~= nil then
                pool(x, y, z, 0.9, 40)
            end
        end,
    },
    {
        name = "6 game's pool",
        show = function(ped: string)
            Game.call("PED::_SET_BLOOD_POOLS_ENABLED_FOR_PED", "h,b->", ped, true)
            Game.call("GRAPHICS::_ADD_BLOOD_POOLS_FOR_PED", "h->", ped)
        end,
    },
}

Events.on("struck", function(z, head, x, y, height)
    local h = record(z)
    if Game.now - h.shot_at < SHOT_EVERY or not Game.exists(z.ped) then
        return
    end
    h.shot_at = Game.now
    Blood.hit(z, head, x, y, height, Game.call("PLAYER::PLAYER_PED_ID", "->h"))
end)

-- Blows, and whatever else of yours hurts it.
Events.on("hit", function(z)
    local x, y, height = Game.position(z.ped)
    if x == nil or Game.now - record(z).shot_at < SHOT_NOT_BLOW then
        return
    end
    local at = Heads.at(z.ped, x, y, height)
    local up = if math.random() < 0.5 then 1 else 0.5 -- a blow lands on the head or on the chest
    Blood.hit(z, up == 1, at.lx + (at.x - at.lx) * up, at.ly + (at.y - at.ly) * up, at.lz + (at.z - at.lz) * up, Game.call("PLAYER::PLAYER_PED_ID", "->h"))
end)

local function burst(ped: string, weapon: number)
    if not told_burst then
        told_burst = true
        Host.log("blood: the first head bursts now")
    end
    Game.call("PED::EXPLODE_PED_HEAD", "h,u32->", ped, weapon)
end
-- A friend's headshots. The word of it comes before the body is dead here, and the head only bursts on a dead one. And it wants
-- a gun, which you may not hold.
local A_GUN, NO_HANDS = 0x817F229B, 0xA2719263
local WAITS = 1.5 -- seconds
local to_burst: { { z: any, ped: string, weapon: number, at: number, by: string } } = {}
local function burst_theirs()
    for i = #to_burst, 1, -1 do
        local b = to_burst[i]
        if not Game.exists(b.ped) then
            table.remove(to_burst, i)
        elseif b.z.headless and b.z.ped == b.ped then
            table.remove(to_burst, i)
            Host.step(string.format("step: %s headshot, the head is off, %.2f s later", if b.by == "you" then "your" else "a friend's", Game.now - b.at))
            local x, y, z = Game.position(b.ped)
            if x ~= nil then
                for side = 0, 2 do
                    Spurts.out(x, y, z + 0.3, side * 2.1, 3)
                end
            end
        elseif b.z.head_goes ~= nil and b.z.ped == b.ped and Game.now - b.at < WAITS / 2 then
            continue -- it is being taken off
        elseif Game.dead(b.ped) or Game.now - b.at > WAITS then
            table.remove(to_burst, i)
            Host.step(string.format("step: %s headshot, the head bursts, %.2f s later", if b.by == "you" then "your" else "a friend's", Game.now - b.at))
            burst(b.ped, b.weapon)
            local x, y, z = Game.position(b.ped)
            if x ~= nil then
                local at = Heads.at(b.ped, x, y, z)
                for side = 0, 2 do
                    Spurts.out(at.x, at.y, at.z, side * 2.1, 3)
                end
            end
        end
    end
end

local function killed(z: any, headshot: boolean, by: string?)
    local name = level_of(z)
    if name == NONE or not Game.exists(z.ped) then
        return
    end
    if name == GORY and headshot and cfg.heads_burst and not z.headless and z.size == 1 and not Kinds.is_ours(z.ped) then
        if by == nil and Game.takes_head ~= nil and Game.takes_head(z) then
            table.insert(to_burst, { z = z, ped = z.ped, weapon = Hits.weapon(Game.call("PLAYER::PLAYER_PED_ID", "->h")), at = Game.now, by = "you" })
        elseif by == nil then
            burst(z.ped, Hits.weapon(Game.call("PLAYER::PLAYER_PED_ID", "->h")))
        else
            local weapon = Hits.weapon(by)
            table.insert(to_burst, { z = z, ped = z.ped, weapon = if weapon == 0 or weapon == NO_HANDS then A_GUN else weapon, at = Game.now, by = by })
        end
    elseif by ~= nil and headshot then
        Host.step(string.format("step: a friend's headshot, no burst: blood %s, %s, no head %s, size %s, ours %s", name, tostring(cfg.heads_burst), tostring(z.headless), tostring(z.size), tostring(Kinds.is_ours(z.ped))))
    end
    table.insert(bodies, { ped = z.ped, at = Game.now + LIES_AFTER, level = name })
end
Events.on("killed", function(z, kill)
    killed(z, kill.headshot)
    Events.fire("gore", z, if kill.headshot then "k 1" else "k 0")
end)

-- What a friend did to it, in a co-op game. The numbers are centimetres from its middle.
Events.on("gore_from", function(z, word, by)
    local head, x, y, height = string.match(word, "^b (%d) (%-?%d+) (%-?%d+) (%-?%d+)$")
    local zx, zy, zz = Game.position(z.ped)
    if head ~= nil and zx ~= nil then
        Blood.hit(z, head == "1", zx + (tonumber(x) :: number) / 100, zy + (tonumber(y) :: number) / 100, zz + (tonumber(height) :: number) / 100, by, true)
    elseif string.sub(word, 1, 2) == "k " then
        killed(z, word == "k 1", by)
    end
end)

Events.on("tick", function()
    burst_theirs()
    for i = #bodies, 1, -1 do
        local b = bodies[i]
        if Game.now < b.at then
            continue
        end
        table.remove(bodies, i)
        local level = LEVELS[b.level]
        if not Game.exists(b.ped) or level == nil then
            continue
        elseif b.level == CARTOONY then
            puddle(b.ped)
        else
            local x, y, z = ground_under(b.ped)
            if x ~= nil then
                pool(x, y, z, level.pool, level.pools_a_minute)
            end
            spots(b.ped, level, level.spots, 0.8)
        end
    end
    for z, h in hurt do
        local level = LEVELS[level_of(z)]
        if level ~= nil and Game.now - h.at < level.trail and Game.now >= h.trail_at and Game.exists(h.ped) and not Game.dead(h.ped) then
            h.trail_at = Game.now + TRAIL_EVERY
            spots(h.ped, level, 1, 0.15)
        end
        if h.pools == false and Game.now >= h.wipe_at and Game.now - h.at < WIPE_FOR and Game.exists(h.ped) then
            h.wipe_at = Game.now + WIPE_EVERY
            wipe(h.ped)
        elseif Game.now - h.at > FORGETS and Game.now - h.shot_at > FORGETS then
            hurt[z] = nil
        end
    end
end)

Events.on("removed", function(z)
    hurt[z], shown_as[z] = nil, nil
end)
Events.on("ended", function()
    table.clear(hurt)
    table.clear(shown_as)
end)

return Blood
end

parts["core/clothes"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What the players of a co-op game really wear, on their bodies in the others' games. Told to everybody when it changes and to
-- whoever comes: "wears <number> <part> <of> <model> <id> <id> ..." with the game's own numbers for clothes, hair, face and all.
--
-- When one of them is a zombie, that is what they wear without the dead skin, and "dead <name>" says whose skin they have. Each game
-- gets that skin itself first, because its things stay unseen as long as they aren't loaded. Until then, and in a game that doesn't
-- have it, they keep their ordinary skin. "dead -" takes it off.
--
-- It is put on in the way that core/skins and the player's own zombie skin use: a copy of what the body wears, with the new
-- things in it and the others taken out, loaded first and then worn. A body that comes out without clothes is made anew and
-- stays as the game dresses it.

local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Skins = require("@/core/joined_tricks")("core/skins")
local StandIn = require("@/core/joined_quests")("core/stand_in")

local LOOKS_EVERY = 4.0 -- seconds between two looks at what you wear
local IN_ONE = 44 -- ids in one message
local MOST = 64
local FRESH = 2.5 -- seconds in which a new body is still being dressed by the game
local LOADS = 15.0
local CHECK_AFTER = 1.5
local TRIES = 3
local ENOUGH = 0.7 -- of the things have to be on

type Worn = { number: number, model: string, ids: { string }, of: number, got: number }
type Dressing = { dead: string?, slot: number, ped: string, number: number, collection: number?, look: string?, at: number, wants: { string }, stage: string }
type State = { dead: string?, no_dead: string?, ped: string, born: number, number: number, tries: number, plain: boolean, other: boolean? }

local Clothes = { on = true, echo = false }
Clothes.of = {} :: { [number]: Worn } -- by slot
Clothes.dead = {} :: { [number]: string } -- by slot: whose dead skin they have on
local PLACES = { "face", "hands", "legs", "eyes" }
local mine_dead = "-"
local coming: { [number]: Worn } = {}
local states: { [number]: State } = {}
local job: Dressing? = nil
local mine, number = "", 0
local mine_ids: { string } = {}
local mine_model = ""
local next_look = 0.0

-- You ---------------------------------------------------------------------------------------------------

local function tell(slot: number?)
    if #mine_ids == 0 then
        return
    end
    local of = math.ceil(#mine_ids / IN_ONE)
    for part = 1, of do
        local ids = {}
        for i = (part - 1) * IN_ONE + 1, math.min(#mine_ids, part * IN_ONE) do
            table.insert(ids, string.sub(mine_ids[i], 3))
        end
        Coop.tell(slot, string.format("wears %d %d %d %s %s", number, part, of, mine_model, table.concat(ids, " ")))
    end
    Coop.tell(slot, "dead " .. mine_dead)
end

local function look_at_you(player: string)
    if Game.dead(player) then
        return
    end
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", player)
    local plain, dead = require("@/core/joined_tricks")("core/your_skin").plain(player)
    local ids = plain or Skins.worn_ids(player)
    local good = {}
    for _, id in ids do
        if #good < MOST and string.find(id, "^0[xX]%x+$") ~= nil and #id == 18 then
            table.insert(good, id)
        end
    end
    table.sort(good)
    local text = tostring(model) .. table.concat(good, " ")
    local now_dead = dead or "-"
    if type(model) ~= "string" or #good < 3 or (text == mine and now_dead == mine_dead) then
        return
    elseif text == mine then
        mine_dead = now_dead
        Coop.tell(nil, "dead " .. mine_dead)
        return
    end
    mine_dead = now_dead
    mine, mine_ids, mine_model = text, good, model
    number = (number + 1) % 1000
    Host.log(string.format("clothes: you wear %d things, told to the others", #good))
    tell(nil)
end

-- Them --------------------------------------------------------------------------------------------------

local function hear(slot: number, text: string)
    local whose = string.match(text, "^dead ([%w_%-]+)$")
    if whose ~= nil then
        Clothes.dead[slot] = if string.find(whose, "^gto_skin_") ~= nil then whose else nil
        return
    end
    local n, part, of, model, rest = string.match(text, "^wears (%d+) (%d+) (%d+) (%S+) ([%x ]+)$")
    if n == nil then
        return
    end
    local which, p, all = tonumber(n) :: number, tonumber(part) :: number, tonumber(of) :: number
    local w = coming[slot]
    if w == nil or w.number ~= which or p == 1 then
        w = { number = which, model = model :: string, ids = {}, of = all, got = 0 }
        coming[slot] = w
    end
    if p ~= w.got + 1 or all > 4 then
        return
    end
    w.got = p
    for id in string.gmatch(rest :: string, "%x+") do
        if #id == 16 and #w.ids < MOST then
            table.insert(w.ids, "0x" .. id)
        end
    end
    if w.got == w.of and #w.ids >= 3 then
        Clothes.of[slot], coming[slot] = w, nil
        StandIn.plays[slot] = w.model
        Host.log(string.format("clothes: slot %d wears %d things", slot, #w.ids))
    end
end

local function same(a: string, b: string): boolean
    return string.lower(a) == string.lower(b)
end
local function has(list: { string }, id: string): boolean
    for _, one in list do
        if same(one, id) then
            return true
        end
    end
    return false
end
function Clothes.is_player(model: string): boolean
    return same(model, Host.model_hash("player_story000_00")) or same(model, Host.model_hash("player_story000_01"))
end
local function many_of(wants: { string }, on: { string }): number
    local n = 0
    for _, id in wants do
        n += if has(on, id) then 1 else 0
    end
    return n
end

local function drop_job()
    if job ~= nil and job.collection ~= nil then
        Skins.release(job.collection)
    end
    job = nil
end

-- Puts together what the body has to wear. False: there is nothing to do, or it can't be done.
local function start(slot: number, s: State, w: Worn): boolean
    local on = Skins.worn_ids(s.ped)
    if #on < 3 then
        return false -- the game is still dressing it
    end
    s.tries += 1
    if many_of(w.ids, on) == #w.ids and #on == #w.ids then
        s.number = w.number
        return false
    end
    Host.step(string.format("step: dress slot %d in %d things, try %d", slot, #w.ids, s.tries))
    local collection = Skins.copy_of(s.ped)
    if collection == nil then
        return false
    end
    local put = 0
    for _, id in w.ids do
        put += if has(on, id) or Skins.insert(collection, id) then 1 else 0
    end
    if put < #w.ids * ENOUGH then
        Skins.release(collection)
        Host.log(string.format("clothes: the game takes only %d of %d things for slot %d, so that body stays as it is", put, #w.ids, slot))
        s.number, s.plain = w.number, true
        return false
    end
    for _, id in on do
        if not has(w.ids, id) then
            Skins.take_out(collection, id)
        end
    end
    local inside = Skins.things_in(collection) -- one thing can push another out
    for _, id in w.ids do
        if not has(inside, id) then
            Skins.insert(collection, id)
        end
    end
    if Game.call("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", collection) ~= true then
        Skins.release(collection)
        return false
    end
    job = { slot = slot, ped = s.ped, number = w.number, collection = collection, look = nil, at = Game.now, wants = w.ids, stage = "loads" }
    return true
end

-- Their dead face, arms, legs and eyes, in the places of the ordinary ones. False: not now.
local function start_dead(slot: number, s: State, whose: string): boolean
    local state, items = Skins.someone(whose, s.ped)
    if state == "none" then
        s.no_dead = whose
        Host.log(string.format("clothes: there is no %s here, so slot %d keeps ordinary skin", whose, slot))
    end
    local collection = if state == "ready" then Skins.copy_of(s.ped) else nil
    if collection == nil then
        return false
    end
    local on, wants = Skins.wears(s.ped), {}
    for _, place in PLACES do
        local put = {}
        for _, item in Skins.at_place(items, place) do
            if Skins.insert(collection, item.id) then
                put[item.id] = true
                table.insert(wants, item.id)
            end
        end
        for _, item in if next(put) ~= nil then Skins.at_place(on, place) else {} do
            if not put[item.id] then
                Skins.take_out(collection, item.id)
            end
        end
    end
    if #wants == 0 or Game.call("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", collection) ~= true then
        Skins.release(collection)
        s.no_dead = whose
        return false
    end
    Host.step(string.format("step: slot %d gets %d things of %s", slot, #wants, whose))
    job = { dead = whose, slot = slot, ped = s.ped, number = s.number, collection = collection, look = nil, at = Game.now, wants = wants, stage = "loads" }
    return true
end

local function go_on(j: Dressing)
    local s = states[j.slot]
    if s == nil or s.ped ~= j.ped or not Game.exists(j.ped) or Game.dead(j.ped) then
        drop_job()
        return
    end
    if j.stage == "loads" then
        if not Game.valid(j.look) then
            j.look = Game.call("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "i32->h", j.collection)
        end
        if Game.valid(j.look) and Game.call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", j.look) == true then
            Host.step("step: slot " .. j.slot .. " puts it on")
            Game.call("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", j.ped, j.look, false)
            j.stage, j.at = "looks", Game.now + CHECK_AFTER
        elseif Game.now - j.at > LOADS then
            Host.log(string.format("clothes: those of slot %d did not load in time", j.slot))
            if j.dead ~= nil then
                s.no_dead = j.dead
            end
            drop_job()
        end
    elseif Game.now >= j.at then
        local on = Skins.worn_ids(j.ped)
        local n = many_of(j.wants, on)
        Host.log(string.format("clothes: slot %d wears %d of its %d things now, %d in all", j.slot, n, #j.wants, #on))
        drop_job()
        if j.dead ~= nil then
            if n >= #j.wants * ENOUGH then
                s.dead = j.dead
            else
                s.no_dead, s.number, s.tries = j.dead, -1, 0 -- back to what they wore
            end
        elseif n < #j.wants * ENOUGH then -- rather a plain one than one without a shirt
            s.number, s.plain = j.number, true
            Host.log(string.format("clothes: slot %d gets a new body in plain clothes", j.slot))
            StandIn.remake(j.slot)
        elseif n == #j.wants or s.tries >= TRIES then
            s.number = j.number
        end
    end
end

local function dress()
    if job ~= nil then
        go_on(job)
        return
    end
    for slot, body in StandIn.list do
        local w, ped = Clothes.of[slot], body.ped
        if w == nil or ped == nil or body.seated or not Game.exists(ped) or Game.dead(ped) then
            continue
        end
        local s = states[slot]
        if s == nil or s.ped ~= ped then
            s = { ped = ped, born = Game.now, number = -1, tries = 0, plain = s ~= nil and s.plain and s.number == w.number, other = s ~= nil and s.other }
            if s.plain then
                s.number = w.number
            end
            states[slot] = s
        end
        local whose = Clothes.dead[slot]
        if s.dead ~= nil and s.dead ~= whose then
            s.dead, s.number, s.tries = nil, -1, 0 -- they are alive again
        end
        if whose ~= nil and s.number == w.number and s.dead == nil and s.no_dead ~= whose and not s.plain and Game.now - s.born >= FRESH then
            if start_dead(slot, s, whose) then
                return
            end
            s.born = Game.now
            continue
        end
        if s.number == w.number or Game.now - s.born < FRESH then
            continue
        elseif not same(tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)), w.model) then
            if not s.other and Clothes.is_player(w.model) then -- it gets the right body, and that one its clothes
                Host.step("step: another body for slot " .. slot .. ", who plays somebody else")
                states[slot] = { ped = ped, born = Game.now, number = -1, tries = 0, plain = false, other = true }
                StandIn.remake(slot)
                return
            end
            s.number = w.number
            Host.log(string.format("clothes: slot %d plays somebody else than its body here, so that keeps its own", slot))
        elseif s.tries >= TRIES * 2 then
            s.number = w.number
        elseif start(slot, s, w) then
            s.dead = nil
            return
        end
        s.born = Game.now -- not again at once
    end
end

local function forget(slot: number)
    Clothes.dead[slot] = nil
    Clothes.of[slot], coming[slot], states[slot], StandIn.plays[slot] = nil, nil, nil, nil
    if job ~= nil and job.slot == slot then
        drop_job()
    end
end

Coop.on("event", function(slot: number, text: string)
    hear(slot, text)
end)
Coop.on("joined", function(slot: number)
    tell(slot)
end)
Coop.on("left", forget)
Coop.on("over", function()
    for slot in table.clone(states) do
        forget(slot)
    end
    table.clear(Clothes.of)
    mine, mine_dead = "", "-"
    table.clear(Clothes.dead)
    next_look, mine_ids = 0, {}
end)
Coop.on("bodies", function(options: any)
    if type(options.clothes) == "boolean" then
        Clothes.on = options.clothes
    end
    Clothes.echo = options.echo == true
end)
Events.on("tick", function()
    if not Coop.is_on() or next(Coop.friends) == nil then
        return
    end
    if Game.now >= next_look then
        next_look = Game.now + LOOKS_EVERY
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(player) then
            look_at_you(player)
        end
        if Clothes.echo and #mine_ids > 0 then -- the pretend friend, so that you can see it alone
            for slot in Coop.friends do
                Clothes.of[slot] = { number = number, model = mine_model, ids = mine_ids, of = 1, got = 1 }
                StandIn.plays[slot] = mine_model
            end
        end
    end
    if Clothes.on then
        dress()
    elseif job ~= nil then
        drop_job()
    end
end)
Events.on("unload", drop_job)

return Clothes
end

parts["core/moves"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The game's own wrestling moves, for the grab. The game has them for scenes in which somebody crazed gets hold of you
-- and bites. Each has a clip for both of the two, and one set for a man and one for a woman who is held. Only names are
-- used here: the movements themselves are the game's and stay in it.
--
-- The two are put together at the start, at the distance the clips were made for. After that the clips move them, so
-- nothing else may push or turn them while they play.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")

local CHECK_AFTER, CHECK_EVERY = 0.4, 0.3 -- seconds until a clip has to be playing, and from one look at that to the next
local AGAIN = 3 -- times a clip is played again in one grab, when something else took its place
local CHANCES = 3 -- as many failed grabs in a row, and it is not tried again in this game
local STEP = 0.4 -- metres of difference in height at which there is no room for this
local LOOSE_FOR, YOU_LOOSE_FOR = 1.5, 20 -- seconds in which a clip that begins after the end is stopped again
local LOOK_LOOSE = 0.1 -- from one look at that to the next
local LATE_LINES = 6 -- in the log; after that every fiftieth with the count
local late_told = 0
local BLEND, OUT = 0.15, 0.2 -- seconds from one movement into the next, and out of the last
local PLACING = 0.15 -- seconds they are put in place for; the game takes a moment to turn somebody
local GONE_AFTER = 0.3 -- seconds after the cut at which nothing of the bite may be left

type Set = {
    name: string,
    file: string,
    ahead: number, -- metres from the one it holds to the zombie; they face each other
    halves: { [boolean]: { string } }, -- by whether a woman is held: what comes behind the name for the held one, and for the zombie
    hold: string,
    bite: string,
    teeth: { number }, -- seconds into the bite
    cut: number, -- seconds after which the bite HAS to end
    free: string,
    lets_go: number, -- seconds until it is off
    ends: number, -- and until the held one has its arms back
}

-- Measured in the game. The bite of this one kills whoever is held after 3.3 seconds, whatever their health and with
-- god mode on, so it is cut long before that. How much a bite hurts is up to the mod.
local CRAZED: Set = {
    name = "Crazed",
    file = "scripted@interactive_events@ie_vrbow@ig2_crazed_ped_grapple_attack",
    ahead = 0.6,
    halves = { [false] = { "_jason", "_male" }, [true] = { "_lucia_lucia", "_lucia_female" } },
    hold = "stage_01", -- 8.8 seconds
    bite = "bite_01",
    teeth = { 1.9, 2.3 },
    cut = 2.4,
    free = "push_from_stage_01",
    lets_go = 0.9,
    ends = 1.3,
}
local cfg = Rules.values
Settings.number({ tab = "Grabs", key = "moves_apart", label = "The game's own: room", help = "More when bodies go into each other, less when their hands do not touch.", unit = " cm", default = 15, was = 0, min = -40, max = 40, step = 5, presets = { 0, 10, 15, 20, 30 } })

type Pair = {
    ped: string,
    target: string,
    set: Set,
    halves: { string },
    heading: number, -- which way the held one looks
    doing: string, -- "placing", "hold", "bite", "bitten" or "free"
    since: number, -- when it began to do that
    teeth: number, -- of this bite, how many have landed
    bite: { string }?, -- the clips of a bite that may still be going
    bit_at: number, -- when that began, by the real clock
    cut_at: number?, -- when something else took its place, by the real clock
    clips: { string }?, -- what the two are playing: the held one, the zombie
    played_at: number,
    look_at: number, -- when to see next whether they do
    again: number, -- how often a clip had to be played again
    stuck: boolean, -- somebody of the street who would not follow
}

local Moves = {}
Moves.STYLE = "The game's own" -- what the setting calls it

local failed = 0
local missing: { [string]: boolean } = {}
local look_at = 0.0
local loaded: { [string]: boolean } = {}
local told: { [string]: boolean } = {}
local biting: { Pair } = {} -- everybody whose bite has to be cut

-- There is one so far. The game has more, but none whose bite has been measured.
local function chosen(): Set
    return CRAZED
end

local function give_up(what: string)
    failed += 1
    Host.log(string.format("moves: %s%s", what, if failed >= CHANCES then ". No more of these in this game, the mod's own instead" else ""))
end

-- Loads the clips. True when they are there.
function Moves.ready(): boolean
    local set = chosen()
    if failed >= CHANCES or missing[set.file] then
        return false
    end
    local there = Host.clips_ready(set.file)
    if there == nil then
        missing[set.file] = true
        Host.log("moves: this game or this VISE does not have \"" .. set.name .. "\", so the mod's own")
        return false
    end
    loaded[set.file] = there or nil
    return there
end

-- The clock the bite is cut by. The mod's own stands still while the settings are open, and counts too little when the
-- game stutters. This one never runs behind the game, so the bite can only end early.
local function clock(): number
    return Host.seconds() or Game.now
end

-- A clip that was asked for only just before the end can start after it: a player who had been bitten stood there and could
-- not walk. So whoever is let go is looked after for a while, you for longer than others.
type Loose = { ped: string, file: string, clips: { string }, from: number, until_: number, look_at: number, tries: number }
local loose: { Loose } = {}

local function not_loose(ped: string)
    for i = #loose, 1, -1 do
        if loose[i].ped == ped then
            table.remove(loose, i)
        end
    end
end

local function look_after(ped: string, file: string, clips: { string })
    not_loose(ped)
    local lasts = if ped == Game.call("PLAYER::PLAYER_PED_ID", "->h") then YOU_LOOSE_FOR else LOOSE_FOR
    table.insert(loose, { ped = ped, file = file, clips = clips, from = clock(), until_ = clock() + lasts, look_at = 0, tries = 0 })
end

local function free_loose()
    local now = clock()
    for i = #loose, 1, -1 do
        local one = loose[i]
        if now < one.look_at then
            continue
        elseif not Game.exists(one.ped) or Game.dead(one.ped) then
            table.remove(loose, i)
            continue
        end
        one.look_at = now + LOOK_LOOSE
        local plays = false
        for _, clip in one.clips do
            if Host.clip_plays(one.ped, one.file, clip) then
                plays = true
                Host.stop_clip(one.ped, one.file, clip, OUT)
                late_told += 1
                if late_told <= LATE_LINES or late_told % 50 == 0 then
                    Host.log(string.format("moves: %s began after the end, so it is stopped again (%.1f s after it, try %d, number %d)", clip, now - one.from, one.tries + 1, late_told))
                end
            end
        end
        if plays then
            one.tries += 1
            one.look_at = now + OUT + LOOK_LOOSE -- it takes that long to fade out
            one.until_ = math.max(one.until_, now + LOOSE_FOR)
            if one.tries > 1 and not Game.in_vehicle(one.ped) then -- asking nicely was not enough
                Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", one.ped, false, false)
            else
                Game.call("TASK::CLEAR_PED_TASKS", "h,b->", one.ped, false)
            end
        elseif now >= one.until_ then
            table.remove(loose, i)
        end
    end
end

-- What somebody is up to who does not follow, for the log.
local function up_to(ped: string): string
    local you = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if ped == you then
        return "it is you"
    end
    local x, y, z = Game.position(ped)
    local px, py, pz = Game.position(you)
    local words = { if x ~= nil and px ~= nil then string.format("%.0f m from you", Game.distance(x, y, z, px, py, pz)) else "nowhere" }
    for name, is in { ["on screen"] = "ENTITY::IS_ENTITY_ON_SCREEN", fleeing = "PED::IS_PED_FLEEING", ["getting up"] = "TASK::IS_PED_GETTING_UP", ["in a scenario"] = "PED::IS_PED_USING_ANY_SCENARIO", falling = "PED::IS_PED_FALLING" } do
        if Game.call(is, "h->b", ped) == true then
            table.insert(words, name)
        end
    end
    if Game.is_cop(ped) then
        table.insert(words, "police")
    end
    return table.concat(words, ", ")
end

local function play(pair: Pair, name: string): boolean
    local names = { name .. pair.halves[1], name .. pair.halves[2] }
    if name == pair.set.bite then
        pair.bite, pair.bit_at, pair.cut_at = names, clock(), nil
        if table.find(biting, pair) == nil then
            table.insert(biting, pair)
        end
    elseif pair.bite ~= nil and pair.cut_at == nil then
        pair.cut_at = clock()
    end
    local first, why = Host.play_clip(pair.target, pair.set.file, names[1], BLEND, OUT)
    local second, why_not = Host.play_clip(pair.ped, pair.set.file, names[2], BLEND, OUT)
    pair.clips, pair.played_at, pair.look_at = names, Game.now, Game.now + CHECK_AFTER
    if not first or not second then
        give_up(string.format("%s did not start: %s, %s", names[1], tostring(why), tostring(why_not)))
        return false
    end
    if not told[names[1]] then
        told[names[1]] = true
        Host.log("moves: " .. names[1] .. " and " .. names[2])
    end
    return true
end

local function apart()
    return cfg.moves_apart / 100
end

-- How close the zombie has to be before this can begin.
function Moves.reach(): number
    return chosen().ahead + apart()
end

local function put(pair: Pair)
    local tx, ty, tz = Game.position(pair.target)
    if tx == nil then
        return
    end
    local ahead, heading = pair.set.ahead + apart(), pair.heading
    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", pair.target, heading)
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", pair.ped, tx - math.sin(heading) * ahead, ty + math.cos(heading) * ahead, tz, false, false, false, 0.0)
    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", pair.ped, math.atan2(-math.sin(heading), -math.cos(heading)))
end

-- Puts the two together, with the held one looking this way. Nothing when it cannot be done here: use another way.
function Moves.begin(ped: string, target: string, heading: number): Pair?
    local set = chosen()
    if not loaded[set.file] then
        return nil
    end
    local _, _, z = Game.position(ped)
    local _, _, tz = Game.position(target)
    if z == nil or tz == nil or math.abs(z - tz) > STEP or Game.call("PED::IS_PED_RAGDOLL", "h->b", target) == true then
        return nil
    end
    local woman = Game.call("PED::IS_PED_MALE", "h->b", target) == false
    local pair: Pair = { ped = ped, target = target, set = set, halves = set.halves[woman], heading = heading, doing = "placing", since = Game.now, teeth = 0, bite = nil, bit_at = 0, cut_at = nil, clips = nil, played_at = 0, look_at = 0, again = 0, stuck = false }
    for _, one in { ped, target } do -- a jump that has just begun would end the clip
        not_loose(one)
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", one, false, false)
    end
    put(pair)
    return pair
end

local function now_do(pair: Pair, what: string, name: string): boolean
    pair.doing, pair.since = what, Game.now
    return play(pair, name)
end

-- Holds on, from the start. False when it did not work.
function Moves.hold(pair: Pair): boolean
    return now_do(pair, "hold", pair.set.hold)
end

-- The held one breaks free. False when it did not work.
function Moves.break_free(pair: Pair): boolean
    if pair.doing == "bitten" and pair.clips ~= nil then -- that is playing already
        pair.doing, pair.since = "free", pair.played_at
        return true
    end
    return now_do(pair, "free", pair.set.free)
end

-- Seconds a bite takes.
function Moves.bite_takes(pair: Pair): number
    return pair.set.cut
end

-- Goes on with whatever the two are doing, and has to be called in every frame. `hold_for` is how long it holds on
-- before it bites; the end of the bite is up to Moves.watch. Says what has just happened: "teeth" for each time they land, "bitten" when the bite is over, "off"
-- when the zombie is off, "free" when the held one can go, or "failed". After "bitten" call hold, break_free or stop.
function Moves.run(pair: Pair, hold_for: number): string?
    Game.call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", pair.ped, pair.target, true)
    Game.call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", pair.target, pair.ped, true)
    local set, t = pair.set, Game.now - pair.since
    if pair.doing == "placing" then
        put(pair)
        return if t >= PLACING and not Moves.hold(pair) then "failed" else nil
    end
    local clips = pair.clips
    if clips == nil then
        return "failed"
    elseif Game.now >= pair.look_at then
        pair.look_at = Game.now + CHECK_EVERY
        local one, other = Host.clip_plays(pair.target, set.file, clips[1]), Host.clip_plays(pair.ped, set.file, clips[2])
        if one and other then
            failed = 0
        elseif one and pair.doing == "bite" then
            -- Never start a bite over while the victim is still in one: only the first start says when it kills.
            pair.look_at = Game.now + 60
        else
            for _, ped in { pair.target, pair.ped } do
                if Game.dead(ped) or Game.call("PED::IS_PED_RAGDOLL", "h->b", ped) == true then
                    return "failed" -- somebody hit them or they fell; the moves are fine
                end
            end
            local what = string.format("%s: held one %s, zombie %s", clips[1], if one then "moves" else "does nothing", if other then "moves" else "does nothing")
            local yours = pair.target == Game.call("PLAYER::PLAYER_PED_ID", "->h")
            if pair.again >= AGAIN then
                what ..= " (" .. up_to(if one then pair.ped else pair.target) .. ")"
                pair.stuck = other and not one and not yours
                if pair.stuck then
                    Host.log("moves: " .. what) -- it is this one, not the moves
                else
                    give_up(what)
                end
                return "failed"
            end
            pair.again += 1
            Host.log(string.format("moves: %s. Again, %d of %d", what, pair.again, AGAIN))
            if not one and not yours then
                -- Something else keeps this one busy. Asking again alone never helped in the game.
                Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", pair.target, false, false)
            end
            if pair.doing ~= "hold" then -- the hold takes no longer for it
                pair.since = Game.now
            end
            return if play(pair, string.sub(clips[1], 1, #clips[1] - #pair.halves[1])) then nil else "failed"
        end
    end
    if pair.doing == "hold" then
        if t >= hold_for then
            pair.teeth = 0
            return if now_do(pair, "bite", set.bite) then nil else "failed"
        end
    elseif pair.doing == "bite" or pair.doing == "bitten" then
        local at = set.teeth[pair.teeth + 1]
        if at ~= nil and (t >= at or pair.doing == "bitten") then
            pair.teeth += 1
            return "teeth"
        end
        return if pair.doing == "bitten" then "bitten" else nil
    elseif t >= set.ends then
        return "free"
    elseif t >= set.lets_go then
        return "off"
    end
    return nil
end

-- Ends the movements of both, so that they can walk again.
function Moves.stop(pair: Pair)
    local clips, bite = pair.clips, pair.bite
    pair.clips, pair.bite = nil, nil
    local at = table.find(biting, pair)
    if at ~= nil then
        table.remove(biting, at)
    end
    if clips == nil then
        return
    end
    for i, ped in { pair.target, pair.ped } do
        if Game.exists(ped) then
            Host.stop_clip(ped, pair.set.file, clips[i], OUT)
            if bite ~= nil and bite[i] ~= clips[i] then -- it may still be there when the next one never began
                Host.stop_clip(ped, pair.set.file, bite[i], OUT)
            end
            local half = pair.halves[i]
            look_after(ped, pair.set.file, { pair.set.hold .. half, pair.set.bite .. half, pair.set.free .. half })
            if not Game.dead(ped) then
                Game.call("TASK::CLEAR_PED_TASKS", "h,b->", ped, false)
            end
        end
    end
end


-- Cuts every bite in time, and makes sure that it is gone. Both parts of the mod call this in every frame, also while
-- the settings or the photo mode are open: whoever is held dies when a bite plays on.
function Moves.watch()
    free_loose()
    for i = #biting, 1, -1 do
        local pair = biting[i]
        local now, bite = clock(), pair.bite
        if bite == nil then
            table.remove(biting, i)
        elseif pair.cut_at == nil then
            if now - pair.bit_at >= pair.set.cut then
                pair.doing, pair.since = "bitten", Game.now
                if not play(pair, pair.set.free) then
                    Moves.stop(pair)
                end
            end
        elseif now - pair.cut_at >= GONE_AFTER then
            if Host.clip_plays(pair.target, pair.set.file, bite[1]) then
                Host.log("moves: the bite did not make room for the next one, so everything stops")
                Moves.stop(pair)
            else
                pair.bite, pair.cut_at = nil, nil
                table.remove(biting, i)
            end
        end
    end
end

local function drop()
    for file in loaded do
        Host.drop_clips(file)
    end
    table.clear(loaded)
end

Events.on("starting", function() -- another try with every game
    failed, look_at = 0, 0
    table.clear(missing)
end)
-- So that the first grab has them already.
Events.on("tick", function()
    if cfg.grab_style == Moves.STYLE and Game.now >= look_at then
        look_at = Game.now + (if Moves.ready() then 1 else 0.1)
    end
end)
Events.on("unload", drop) -- not after every game: whoever was held may still need them

return Moves
end

parts["core/land"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Your horde's land. Every bite while you are the zombie claims a circle around it. What you own is counted on the squares of
-- core/land_map.luau, by district and for all of Leonida, and it is still yours the next time you play. Squares where two
-- circles overlap count once.
--
-- Free roam plays for land too, with a store and numbers of its own: see `Way`.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Map = require("@/core/joined_screens")("core/land_map")
local Notices = require("@/core/joined_base")("ui/notices")
local Settings = require("@/core/joined_base")("core/settings")

local TAB = "Your zombie"
local MOST = 600 -- circles that are remembered; that fits in the store many times over
local SAME_PLACE = 0.3 -- of a circle: a bite this close to its middle renews it
local SMALLEST = 60 -- metres; one that has shrunk to this is gone
local STAY_NEAR = 300.0 -- metres from the edge of a circle within which it does not shrink
local LOADS = 6 -- circles a frame when a game starts
local FADES = 6 -- circles a frame when they shrink
local BAND = 100 -- metres; how finely the closest circles are told apart
local LOOKS_EVERY = 3.0 -- seconds between looks at which circles are on the map
local DRAWS = 8 -- how many go on or off the map in a frame
local SAVES_EVERY = 20.0
local STEPS = { 25, 50, 75, 100 } -- percent of a district worth a word
local SURE_FOR = 5.0

Settings.switch({ tab = TAB, key = "land", label = "Own the land", help = "Every bite of yours or your horde's claims the land around it.", default = true })
Settings.number({ tab = TAB, key = "land_radius", label = "A bite claims", help = "In every direction.", unit = " m", default = 200, min = 100, max = 500, step = 50, presets = { 100, 200, 300, 500 } })
Settings.number({ tab = TAB, key = "land_air", label = "Air lasts longer on it", help = "How much slower you run out on your own land.", unit = "%", default = 40, min = 0, max = 90, step = 10, presets = { 0, 20, 40, 60 } })
Settings.number({ tab = TAB, key = "land_fades", label = "Fresh air takes it back", help = "How much the circles shrink every minute while you are far away. 0 is never.", unit = " m", default = 0, min = 0, max = 50, step = 5, presets = { 0, 5, 10, 20 } })
Settings.switch({ tab = TAB, key = "land_keep", label = "Keep it between games", help = "Off starts every game with nothing, and leaves what you had alone.", default = true })
Settings.number({ tab = TAB, key = "land_marks", label = "How many on the map", help = "Circles of your land, the closest ones. 0 is none.", default = 40, min = 0, max = 100, step = 10, presets = { 0, 20, 40, 100 } })

-- How land is played for in this game.
type Way = {
    key: string, -- where it is saved
    on: boolean,
    keep: boolean,
    radius: () -> number,
    fades: () -> number, -- metres a minute
    marks: () -> number,
    says: (string, number) -> string, -- the district and how much of it, in percent
}

type Circle = { x: number, y: number, r: number, mark: number? }

local cfg = Settings.values
local marks = Host.new_map_marks()
local circles: { Circle } = {}
local covered: { [number]: number } = {} -- how many circles are over a square
local mine: { [string]: number } = {} -- squares of a district that are yours, by its letter
local all_mine, all_squares = 0, 0
local to_load: { Circle } = {}
local running = false
local changed = false
local next_look, next_save, next_fade = 0.0, 0.0, 0.0
local fading = 0 -- the circle to look at next, while they shrink
local clock = 0.0 -- also goes on while the settings are open
local sure_until = -1.0
local practice = false
local YOURS: Way = {
    key = "land",
    on = true,
    keep = true,
    radius = function()
        return cfg.land_radius
    end,
    fades = function()
        return cfg.land_fades
    end,
    marks = function()
        return cfg.land_marks
    end,
    says = function(name, percent)
        return if percent >= 100 then string.format("All of %s belongs to your horde", name) else string.format("Your horde owns %d%% of %s", percent, name)
    end,
}
local way = YOURS

for _, d in Map.districts :: any do
    all_squares += d.cells
end

local Land = {}

local function letter_at(column: number, row: number): string?
    local line = (Map.rows :: any)[row + 1]
    if line == nil or column < 0 or column >= #line then
        return nil
    end
    local letter = string.sub(line, column + 1, column + 1)
    return if letter ~= "." then letter else nil
end

local function square(x: number, y: number): (number, number)
    return math.floor((x - Map.west) / Map.size), math.floor((y - Map.south) / Map.size)
end

-- Counts the squares under a circle in, or out with -1. Returns how many became yours or stopped being so.
local function count(c: Circle, by: number): number
    local n = 0
    local left, low = square(c.x - c.r, c.y - c.r)
    local right, top = square(c.x + c.r, c.y + c.r)
    for row = low, top do
        for column = left, right do
            local dx = Map.west + (column + 0.5) * Map.size - c.x
            local dy = Map.south + (row + 0.5) * Map.size - c.y
            local letter = if dx * dx + dy * dy <= c.r * c.r then letter_at(column, row) else nil
            if letter ~= nil then
                local key = row * 1000 + column
                local before = covered[key] or 0
                local after = math.max(0, before + by)
                covered[key] = if after > 0 then after else nil
                if (before == 0) ~= (after == 0) then
                    n += 1
                    mine[letter] = (mine[letter] or 0) + by
                    all_mine += by
                end
            end
        end
    end
    return n
end

local function unmark(c: Circle)
    if c.mark ~= nil then
        marks:remove_blip(c.mark)
        c.mark = nil
    end
end

local function drop(i: number)
    count(circles[i], -1)
    unmark(circles[i])
    table.remove(circles, i)
end

local function resize(c: Circle, r: number)
    count(c, -1)
    unmark(c)
    c.r = r
    count(c, 1)
end

-- As text: x, y and the size in tens of metres.
local function save()
    if not changed or not way.keep or practice or #to_load > 0 then
        return
    end
    changed = false
    local parts = {}
    for _, c in circles do
        table.insert(parts, string.format("%d,%d,%d", math.round(c.x / 10), math.round(c.y / 10), math.round(c.r / 10)))
    end
    if not Host.save(way.key, table.concat(parts, ";")) then
        Host.log("land: there is no room to save it")
    end
end

local function forget()
    for _, c in circles do
        unmark(c)
    end
    table.clear(circles)
    table.clear(covered)
    table.clear(mine)
    table.clear(to_load)
    all_mine, fading = 0, 0
end

function Land.start(only_a_test: boolean, other: Way?)
    forget()
    YOURS.on, YOURS.keep = cfg.land, cfg.land_keep
    way = other or YOURS
    running, practice, changed = way.on, only_a_test, false
    next_look, next_save, next_fade = 0, Game.now + SAVES_EVERY, Game.now + 60
    local text = if running and way.keep then Host.load(way.key) else nil
    if type(text) == "string" then
        for x, y, r in string.gmatch(text, "(%-?%d+),(%-?%d+),(%d+)") do
            if #to_load < MOST then
                table.insert(to_load, { x = tonumber(x) :: number * 10, y = tonumber(y) :: number * 10, r = tonumber(r) :: number * 10 })
            end
        end
        Host.log(string.format("land: %d circles from before", #to_load))
    end
end

function Land.stop()
    if running then
        save()
        running = false
        Host.log(string.format("land: %d circles, %d of %d squares", #circles, all_mine, all_squares))
    end
    for _, c in circles do
        unmark(c)
    end
end

-- Whether land is played for in this game.
function Land.on(): boolean
    return running
end

-- The district at a place and how much of it is yours, in percent. Nothing out in the wild or at sea.
function Land.district(x: number, y: number): (string?, number)
    local letter = letter_at(square(x, y))
    if letter == nil then
        return nil, 0
    end
    local d = (Map.districts :: any)[letter]
    return d.name, (mine[letter] or 0) / d.cells * 100
end

-- False until everything from earlier games is back.
function Land.ready(): boolean
    return #to_load == 0
end

-- The district to win next: this one, or if that much of it is yours already, or there is none here, the closest one of
-- which it is not. Returns its name, how much of it is yours, its middle and whether you are in it. Nothing when all are won.
function Land.aim(x: number, y: number, goal: number): (string?, number, number, number, boolean)
    local here = letter_at(square(x, y))
    if here ~= nil then
        local d = (Map.districts :: any)[here]
        local percent = (mine[here] or 0) / d.cells * 100
        if percent < goal then
            return d.name, percent, d.x, d.y, true
        end
    end
    local best, closest = nil, math.huge
    for letter, d in Map.districts :: any do
        local away = (d.x - x) ^ 2 + (d.y - y) ^ 2
        if letter ~= here and away < closest and (mine[letter] or 0) / d.cells * 100 < goal then
            best, closest = letter, away
        end
    end
    if best == nil then
        return nil, 100, 0, 0, false
    end
    local d = (Map.districts :: any)[best]
    return d.name, (mine[best] or 0) / d.cells * 100, d.x, d.y, false
end

-- How much of a district is yours, by its name.
function Land.percent(name: string): number
    for letter, d in Map.districts :: any do
        if d.name == name then
            return (mine[letter] or 0) / d.cells * 100
        end
    end
    return 0
end

-- How many districts are won, and how many there are.
function Land.districts(goal: number): (number, number)
    local won, all = 0, 0
    for letter, d in Map.districts :: any do
        all += 1
        won += if (mine[letter] or 0) / d.cells * 100 >= goal then 1 else 0
    end
    return won, all
end

-- How much of Leonida is yours, in percent.
function Land.share(): number
    return all_mine / all_squares * 100
end

-- For a card: whole numbers, but a little is never shown as nothing, nor nearly all as all.
function Land.words(percent: number): string
    if percent > 0 and percent < 1 then
        return string.format("%.1f%%", math.max(0.1, percent))
    end
    return string.format("%d%%", math.floor(percent + 1e-6))
end

function Land.owns(x: number, y: number): boolean
    if not running then
        return false
    end
    local column, row = square(x, y)
    if covered[row * 1000 + column] ~= nil then
        return true
    elseif letter_at(column, row) ~= nil then
        return false
    end
    for _, c in circles do -- out in the wild there are no squares
        if (c.x - x) ^ 2 + (c.y - y) ^ 2 < c.r * c.r then
            return true
        end
    end
    return false
end

-- Somebody was bitten here. Returns how many squares that won.
function Land.claim(x: number, y: number): number
    if not running then
        return 0
    end
    local radius = way.radius()
    local letter = letter_at(square(x, y))
    local before = if letter ~= nil then mine[letter] or 0 else 0
    local new = 0
    local renewed = false
    for _, c in circles do
        if (c.x - x) ^ 2 + (c.y - y) ^ 2 < (radius * SAME_PLACE) ^ 2 then
            renewed = true
            if c.r < radius then
                local had = all_mine
                resize(c, radius)
                new = all_mine - had
                changed = true
            end
            break
        end
    end
    if not renewed then
        local c: Circle = { x = x, y = y, r = radius }
        new = count(c, 1)
        if new == 0 and letter ~= nil then
            count(c, -1) -- all of it is yours already
            return 0
        end
        table.insert(circles, c)
        changed = true
        if #circles > MOST then
            local least = 1
            for i = 2, #circles - 1 do
                if circles[i].r < circles[least].r then
                    least = i
                end
            end
            drop(least)
        end
    end
    next_look = math.min(next_look, Game.now + 0.3)
    if letter ~= nil and new > 0 then
        local d = (Map.districts :: any)[letter]
        local was, now = before / d.cells * 100, (mine[letter] or 0) / d.cells * 100
        for i = #STEPS, 1, -1 do
            if was < STEPS[i] and now >= STEPS[i] then
                Notices.say(way.says(d.name, math.floor(now)))
                Events.fire("land", d.name, STEPS[i])
                break
            end
        end
    end
    return new
end

-- Takes back circles over this place, a few at a time. Returns how many that were; none means that all are gone.
function Land.take_back(x: number, y: number): number
    local n = 0
    for i = #circles, 1, -1 do
        local c = circles[i]
        if (c.x - x) ^ 2 + (c.y - y) ^ 2 < c.r * c.r then
            drop(i)
            n += 1
            if n >= FADES then
                break
            end
        end
    end
    changed = changed or n > 0
    return n
end

function Land.circles(): number
    return #circles + #to_load
end

-- The closest circle: its middle, and how far its edge is, which is below 0 inside it.
function Land.closest(x: number, y: number): (number?, number, number)
    local best, away = nil, math.huge
    for _, c in circles do
        local d = math.sqrt((c.x - x) ^ 2 + (c.y - y) ^ 2) - c.r
        if d < away then
            best, away = c, d
        end
    end
    if best == nil then
        return nil, 0, 0
    end
    return best.x, best.y, away
end

-- Friends who are somewhere else: land doesn't change by itself near them either.
Land.others = {} :: { { x: number, y: number } }
local function near_others(x: number, y: number, r: number): boolean
    for _, o in Land.others do
        if (x - o.x) ^ 2 + (y - o.y) ^ 2 < r * r then
            return true
        end
    end
    return false
end

-- The closest circles that reach this far, for a friend who is there.
function Land.around(x: number, y: number, within: number, most: number): { { x: number, y: number, r: number } }
    local found: { any } = {}
    for _, c in circles do
        local away = math.sqrt((c.x - x) ^ 2 + (c.y - y) ^ 2) - c.r
        if away < within then
            table.insert(found, { x = c.x, y = c.y, r = c.r, away = away })
        end
    end
    table.sort(found, function(a, b)
        return a.away < b.away
    end)
    for i = #found, most + 1, -1 do
        found[i] = nil
    end
    return found
end

-- One more circle at the edge of a random one, on land and at least so many metres from you. True when there was room.
function Land.grow(px: number, py: number, away: number): boolean
    if not running or #to_load > 0 or #circles == 0 or #circles >= MOST then
        return false
    end
    local c = circles[math.random(#circles)]
    local turn = math.random() * math.pi * 2
    local x, y = c.x + math.cos(turn) * c.r, c.y + math.sin(turn) * c.r
    if letter_at(square(x, y)) == nil or (x - px) ^ 2 + (y - py) ^ 2 < away * away or near_others(x, y, away) then
        return false
    end
    return Land.claim(x, y) > 0
end

local FULL_AT = 0.95 -- of the circles there can be; from there on they get larger instead
local WIDER, WIDEST = 50.0, 1200.0 -- metres
local LANDS = 500.0 -- metres, of one that comes down far from all others then
local MISSES = 10 -- in a row, and it looks for a square that is left
local FAR = 0.04 -- of the time it turns up somewhere else entirely
local SQUARES_A_LOOK = 200
local misses = 0
local cursor = 0

local function too_close(x: number, y: number, r: number, px: number, py: number, away: number): boolean
    return (x - px) ^ 2 + (y - py) ^ 2 < (away + r) ^ 2 or away > 0 and near_others(x, y, away + r)
end

-- The next square that nobody holds, a few at a time from where it looked last.
local function free_square(): (number?, number)
    local rows = Map.rows :: any
    local wide = #rows[1]
    if cursor == 0 then
        cursor = math.random(#rows * wide)
    end
    for _ = 1, SQUARES_A_LOOK do
        cursor = cursor % (#rows * wide) + 1
        local row, column = (cursor - 1) // wide, (cursor - 1) % wide
        if covered[row * 1000 + column] == nil and letter_at(column, row) ~= nil then
            return Map.west + (column + 0.5) * Map.size, Map.south + (row + 0.5) * Map.size
        end
    end
    return nil, 0
end

local function widen(c: Circle, r: number, px: number, py: number, away: number): number
    if r <= c.r or r > WIDEST or too_close(c.x, c.y, r, px, py, away) then
        return 0
    end
    local had = all_mine
    resize(c, r)
    changed = true
    return all_mine - had
end

-- A large piece at once, for the test runs.
function Land.flood(x: number, y: number, r: number)
    if running and #to_load == 0 and #circles < MOST then
        local c: Circle = { x = x, y = y, r = r }
        count(c, 1)
        table.insert(circles, c)
        next_look = math.min(next_look, Game.now + 0.3)
    end
end

-- The smallest circle goes, for a large one here. By then most of the small ones lie under others.
local function move_smallest(x: number, y: number): number
    local least = 1
    for i, c in circles do
        if c.r < circles[least].r then
            least = i
        end
    end
    local had = all_mine
    drop(least)
    Land.flood(x, y, LANDS)
    changed = true
    return all_mine - had
end

-- Like `grow`, but it goes on until all of Leonida is taken. Returns how many squares that won.
function Land.overrun(px: number, py: number, away: number): number
    if not running or #to_load > 0 or #circles == 0 then
        return 0
    end
    local full = #circles >= MOST * FULL_AT
    local won = 0
    if misses >= MISSES or math.random() < FAR then
        local x, y = free_square()
        if x ~= nil and not full and not too_close(x, y, 0, px, py, away) then
            won = Land.claim(x, y)
        elseif x ~= nil and full then
            local best, closest = nil, math.huge
            for _, c in circles do
                local d = (c.x - x) ^ 2 + (c.y - y) ^ 2
                if d < closest then
                    best, closest = c, d
                end
            end
            won = widen(best :: any, math.sqrt(closest) + Map.size, px, py, away)
            if won == 0 and not too_close(x, y, LANDS, px, py, away) then -- too far off for that
                won = move_smallest(x, y)
            end
        end
    elseif full then
        local c = circles[math.random(#circles)]
        won = widen(c, c.r + WIDER, px, py, away)
    else
        local had = all_mine
        Land.grow(px, py, away)
        won = all_mine - had
    end
    misses = if won > 0 then math.max(0, misses - 1) else misses + 1
    return won
end

function Land.squares(): number
    return all_squares
end

-- Everything goes, also what was saved.
function Land.lose_all()
    forget()
    changed = false
    if way.keep and not practice then
        Host.save(way.key, "")
    end
end

-- Puts the closest circles on the map. Counted in bands of distance, because sorting hundreds takes too long for a frame.
local function draw(px: number, py: number, pz: number)
    local band: { [Circle]: number } = {}
    local in_band: { [number]: number } = {}
    for _, c in circles do
        local b = math.floor(math.sqrt((c.x - px) ^ 2 + (c.y - py) ^ 2) / BAND)
        band[c] = b
        in_band[b] = (in_band[b] or 0) + 1
    end
    local last, total = -1, 0
    for b = 0, 300 do
        total += in_band[b] or 0
        if total > way.marks() then
            break
        end
        last = b
    end
    local spare = way.marks() - (total - (in_band[last + 1] or 0)) -- for some of the band after that
    local done = 0
    for _, c in circles do
        local shown = band[c] <= last
        if band[c] == last + 1 and spare > 0 then
            spare -= 1
            shown = true
        end
        if shown == (c.mark ~= nil) then
            continue
        elseif done >= DRAWS then
            next_look = Game.now -- the rest in the next frame
            return
        end
        done += 1
        if shown then
            c.mark = marks:add_radius_blip(c.x, c.y, pz, c.r)
        else
            unmark(c)
        end
    end
end

-- A few circles a frame, from the last to the first.
local function fade(px: number, py: number)
    for _ = 1, FADES do
        local c = circles[fading]
        if c == nil then
            fading = 0
            return
        end
        if math.sqrt((c.x - px) ^ 2 + (c.y - py) ^ 2) - c.r > STAY_NEAR then
            changed = true
            if c.r - way.fades() <= SMALLEST then
                drop(fading)
            else
                resize(c, c.r - way.fades())
            end
        end
        fading -= 1
    end
end

-- Every frame while you are the zombie.
function Land.tick(player: string)
    if not running then
        return
    end
    for _ = 1, math.min(LOADS, #to_load) do
        local c = table.remove(to_load) :: Circle
        table.insert(circles, c)
        count(c, 1)
    end
    if #to_load > 0 then
        return
    end
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    if Game.now >= next_look then
        next_look = Game.now + LOOKS_EVERY
        draw(x, y, z)
    end
    if Game.now >= next_fade then
        next_fade = Game.now + 60
        fading = if way.fades() > 0 then #circles else 0
    end
    if fading > 0 then
        fade(x, y)
    end
    if Game.now >= next_save then
        next_save = Game.now + SAVES_EVERY
        save()
    end
end

Settings.action({
    tab = TAB,
    key = "land_reset",
    label = "Give all land back",
    help = "Your horde starts again with nothing. Press it twice.",
    run = function()
        if clock > sure_until then
            sure_until = clock + SURE_FOR
            Notices.say("Press again to give all your land back")
            return
        end
        sure_until = -1
        if way == YOURS then
            forget()
        end
        Host.save("land", "")
        Notices.say("Your horde owns nothing now")
    end,
})
Settings.on_change("circle_color", function()
    for _, c in circles do
        unmark(c)
    end
    next_look = 0
end)
Events.on("tick", function(step)
    clock += step
    marks:tick()
end)
Events.on("unload", function()
    marks:cleanup()
end)

return Land
end

parts["core/land_map"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The land your horde can own: one letter for every 100 metres where there is something, "." for water and wilderness.
-- The first row is the south, the first letter in it the west. Each letter is a district; `x` and `y` are a place in the
-- middle of it, which can be water, and `meet` one on land with a road, a petrol station or a shop if there is one.
--
-- Worked out by us from where the known places are, so the borders are close but not the game's own. The places come from
-- the map points in VISE (MIT License, Copyright (c) 2026 letilav0), which got them from
-- shyncf-source/gta6-runtime-hashes, and from "GTA VI Landmarks Data" by gtadb.org and contributors (CC BY 4.0), of
-- which we used the positions and the names of the districts.

return {
    west = -9200,
    south = -7400,
    size = 100, -- metres
    districts = {
        A = { name = "Ambrosia", cells = 192, x = -2650, y = 3850, meet = { -2660, 4159, 24 } },
        B = { name = "Balsero", cells = 95, x = -2450, y = 750, meet = { -2759, 917, 5 } },
        C = { name = "Belville", cells = 91, x = -1350, y = 2850, meet = { -1306, 2882, 11 } },
        D = { name = "Buckskin Swamp", cells = 83, x = -4050, y = 550, meet = { -4489, 224, 13 } },
        E = { name = "Capri", cells = 161, x = -6650, y = 50, meet = { -6738, 182, 11 } },
        F = { name = "Crosstown", cells = 41, x = -650, y = 1150, meet = { -695, 1142, 4 } },
        G = { name = "Decor District", cells = 68, x = -150, y = 2250, meet = { -139, 2224, 3 } },
        H = { name = "Downtown", cells = 194, x = -350, y = 150, meet = { -718, 74, 13 } },
        I = { name = "Emerald Springs", cells = 70, x = -4050, y = 2250, meet = { -3987, 2123, 7 } },
        J = { name = "Gloriana Key", cells = 60, x = 750, y = -1950, meet = { 577, -2033, 5 } },
        K = { name = "Grayson", cells = 39, x = -5650, y = 6650, meet = { -5766, 6620, 16 } },
        L = { name = "Hamlet", cells = 147, x = -2750, y = -3250, meet = { -2393, -3493, 10 } },
        M = { name = "Kelly County", cells = 469, x = -5150, y = 3750, meet = { -5261, 3547, 66 } },
        N = { name = "Key Lento", cells = 143, x = -2650, y = -5950, meet = { -2734, -6379, 5 } },
        O = { name = "La Perle", cells = 54, x = -1050, y = 1550, meet = { -985, 1599, 4 } },
        P = { name = "Leonard County", cells = 51, x = -1550, y = 4250, meet = { -1561, 4380, 26 } },
        Q = { name = "Little Cuba", cells = 31, x = -1250, y = 50, meet = { -1057, 204, 4 } },
        R = { name = "Lummox County", cells = 389, x = -3050, y = 7050, meet = { -3155, 6972, 140 } },
        S = { name = "Mariana County", cells = 497, x = -4550, y = -3650, meet = { -4027, -2416, 26 } },
        T = { name = "Millport", cells = 74, x = -1050, y = 6450, meet = { -1276, 6351, 69 } },
        U = { name = "Ocean Beach", cells = 272, x = 1750, y = 150, meet = { 1625, 133, 3 } },
        V = { name = "Peregrine Bay", cells = 48, x = -1550, y = -3750, meet = { -1720, -3574, 5 } },
        W = { name = "Port Gellhorn", cells = 306, x = -6750, y = 3750, meet = { -6343, 3517, 9 } },
        X = { name = "Rockridge", cells = 82, x = -1550, y = 950, meet = { -1404, 1111, 4 } },
        Y = { name = "Salton", cells = 135, x = -1650, y = -450, meet = { -1698, -673, 4 } },
        Z = { name = "Southside", cells = 120, x = -1850, y = -2150, meet = { -1672, -2190, 5 } },
        a = { name = "Southwind", cells = 76, x = -5750, y = -6450, meet = { -6378, -6414, 3 } },
        b = { name = "Stockyard", cells = 17, x = -350, y = 1850, meet = { -228, 1879, 4 } },
        c = { name = "Tequesta", cells = 241, x = -550, y = -1450, meet = { -965, -1188, 5 } },
        d = { name = "Vice Beach", cells = 88, x = 550, y = 1850, meet = { 776, 2300, 6 } },
        e = { name = "Vice City Airport", cells = 119, x = -2650, y = -650, meet = { -2209, -831, 9 } },
        f = { name = "Vice-Dale County", cells = 149, x = 350, y = 650, meet = { 391, 348, 5 } },
        g = { name = "Waning Sands", cells = 179, x = -150, y = 4350, meet = { -150, 4136, 6 } },
        h = { name = "Washington Beach", cells = 109, x = 1550, y = 2250, meet = { 1491, 2510, 4 } },
        i = { name = "Watson Bay", cells = 80, x = -5050, y = -3150, meet = { -5022, -3442, 3 } },
    },
    rows = {
        ".......................................aa..aa...............................................................................................",
        "...................SSS................aaa.aaa....................NN.........................................................................",
        "...................SSS.................a.aaa....................NNN.........................................................................",
        "..................SSS.....................aa..aa.................NN.........................................................................",
        "...................SS.........................aaaa.......NN.................................................................................",
        "...SS.....SSS......SSS........................aaaaa.....NNNNN...............................................................................",
        "...SSS....SSS......SS....S.aaa................aaaaa......NNNNNN........SS...................................................................",
        "...SS......S.........SSSSSaaaa...........................NNNNNNN.......SSS..................................................................",
        ".....................SSSSSaaaa...........................NNNNNNNN......SS...................................................................",
        ".................SSS.SSS..aaaa...aa.......................NNNNNNNN..........................................................................",
        ".................SSS.SaSSaaaaa.aaaSa.........................NNNNNN.........................................................................",
        ".................SSS...SSaaaaa.aaaa...........................NNNNN.........................................................................",
        ".................SSS....a..aa..aaa.............................NNNNN........................................................................",
        "................................aa..............................NNNNN.......................................................................",
        ".....................................................N..........NNNNN.......................................................................",
        "....................................................NNN.........NNNNNNNN....................................................................",
        "....................................................SNN..........NNNNNNNN...................................................................",
        ".................................................................NNNNNNNN...................................................................",
        "..........SS......................................................NNNNNNNN..................................................................",
        "..........SSS......................................................NNNNNNN..................................................................",
        "..........SSS.............................................SSS..NN...NNNNNN..................................................................",
        "..........................................................SSSS.SSN..NNNNNN..................................................................",
        "...........................................................SSS.SS...NNNNNN..................................................................",
        "...............................S.....................SS................NN...................................................................",
        "..............................SSS....................SSS...........SS.......................................................................",
        "..............................SSS..............SS....SS.SSS.....SSSSS.......NN..............................................................",
        "...............................................SSS......SSS.....SSSSS.......NNN.............................................................",
        "...............................................SS.......SS.....SSSSS........NS.S............................................................",
        "..............................................SS.......SSSS....SSSSS........SSSSS...........................................................",
        "..........................SS.................SSSSSSS...SSSS....SSSS.........VVSSS...........................................................",
        "..........................SS..................SS.SSS....SS.....SSS.......VVV................................................................",
        "..........................SS......................S.S........SSSSSS......VVV................................................................",
        "...................................................SSS.SSSSSSSSSSSL.......VV...VV...........................................................",
        "...................S...............................SSS.SSSSSSSSS.LL.LL.........VV...........................................................",
        "..................SSS...................................S.SS.....LLLff......VV..............................................................",
        "..................SSS.........................SSS.........SSSSS..LLLLL.....VVV............................................................UU",
        "..............................................SSSSS.......SS.SSL.LLL.......VVV............................................................UU",
        ".........................................iii..SSSiSS..SSS.SS.SLLLLLL..L.VVVVVV.V..........................................................UU",
        ".......................................iiiiiii...iSSSSSSS.SSLLLLLLLLLLLLLVVVVVVfV........Sf.................................................",
        "......................................iiiiiiii.....SSSS..SLLLLLLLLLLLLLLLLVVV.VVV........Sff................................................",
        "......................................iiiiiiiiii.SS.SSS..SLLLLLLLLLLLLL.LL..........SSS..Sff................................................",
        ".....................................iiiiiiiiiii.SSS..SS.LLLLLLLLLLLLLL.............SSS.....................................................",
        ".....................................iiiiiiii.i..SSSSSSS..LLLLLLLLLLLLL.............SSS.....JJ..............................................",
        ".....................................iiiiii..ii...SSSSSSSLLLLLLLLLLL.L.....................JJJ..............................................",
        "......................................iiiii..iSS.SSSSSSSSLLLLLLLLLLL....VVV..VV........cc...JJ..............................................",
        "......................................iiii.SSSS...SS...SSLLLLLLLLLL.....ZVZ.ZZZ.......ccc...................................................",
        "................................SS.........SS........SSSSL.LLLL.LLL...ZZZZ...ZZ.ccc....ccc......ff..........................................",
        "................................SSS.......iS......SSSSSSS...L.......LZZfZZZ.....ccc....ccc......fff.........................................",
        "...........................SS..iii.......iiSSS....SSSSS.............ZZZZZZZZ..Z..cc....ccc......ff..........................................",
        "..........................SSS.iiiii.......iSSS...SSSSSS...........LZZZZZZZZZZZZc............................................................",
        "...........................SS..SSS..........SS...SSSS............LZZ.ZZZZZZZZZZc............................................................",
        "................................S............SS...SS..............ZZ.ZZZZZZZZZcc.ccc.............J..........................................",
        ".................................S...........SSS........S...LL........ZZZZZZZZccccccc........JJ.JJJJ........................................",
        "................................SSS..........SS........SSS.LLL.......ZZZZZZZZZccccccc....cc..JJJJJJJ........................................",
        "................................SSS............SSS.....SSS..LL.......ZZZZZZZZZcccc.ccc..ccccccJJJJJJ........................................",
        "........................................SS.....SSSS..................ZZZZZZZZZccc..cc..ccccccc.JJJJJJ.......................................",
        "..................................SS.SSSSSSSS...SS...........eZZ....ZZZ..ZZZZZcccc.ccc..ccccccc..JJJJ.......JJ..............................",
        ".................................SSSSSSSS.SSS................eZZ....ZZZ.eeZZZZcccccccc....cccccc...J...J...JJJUU............................",
        "..................................SSSSS....S..................e......Z..eeeZZZcccccccc.....ccccccc....JJJ.JJJUUU............................",
        "...................S...............SSS....SSS.................ee........eeeZZcccccccccc.c....cccccJJJ.JJJ.JUUUUU............................",
        "..................SSS..............SSS....SSS.............eee.eee........eeYYYccccccccccccc....cccJJJ........UUUU...........................",
        "..................SSS......................S..............eee.ee..........YYYYcccccccccccccc...ccccc........UUUUUU..........................",
        "..........................................................ee............YYYYYYYccccccccccccccc..ccc.........UUUUU...........................",
        ".....................................................SSS................eYYYYYYYcccccccccccccc...c...........U..............................",
        "................................................SS...SSS............eeeeYYYYYYYYcccccccccccccc..ccc....U....UUU.............................",
        "............................EEE.................SSS..SSS.........eeeeeeY.YYYYYYYccccccccccccc...ccc...fUU...UUU.............................",
        "............................EEE.................SS..............eeeeeeeY..YYYYYYYcccccccc.......HHH...fUUUUU.U..............................",
        "...........................EEEE....EES...........................eeeeeeeYYYYYYYYYHHHHHHHHH.....cHHHf....UUUU................................",
        ".........................EE.EEE....EEE.........SSS...eee..........eeeeeeYYYYYYYYYcHHHHHHHHH..HHHHHff...UUUUU.UUUU...........................",
        ".........................EEE.ESE....E......S...SSS.eeeee..........eeeeeeYYYYYYYYY.HHHHHHHHH..HHfffff....UUUUUUUUU...........................",
        ".....................EEE.EEEEEE............SS..SSSDeeeee......eee.....eYYYYYYYYYQcHHHHHHHH...HHff.........UUUUUUUU..........................",
        ".....................EEEEEEEE.EEE..........SS..DDDD.ee........eee..e....YYYYYYYQQQHHHHHHHH.HHHfffff......UUUUUUUUU..........................",
        ".....................EEEEEEEE.EEEE.............DDDD...........eeeeeee....YYYYYQQQQHHHHHHHHHHH.fffff...fUUUUUUUUUUUU.........................",
        "...................EEEEEEEEEE..EEE....................Dee.ee..eeeeeee.YYYYYYYYQQQQHHHHHHHHHHH.ffffff.fffUUUUUUUUUUU.........................",
        "...................EEEEEEEEEE..EEE............DDD.....DDe.eee.eeeee.eYYYYYYYYYQQQQHHHHHHHHHHHH.fffff..fUUUUUUUUUUUU.........................",
        "..................EEEEEEEEEEEE...........DDD..DDD.........ee.......BYYYYYYYYYYQQQQHHHHHHHHHHHHHfffff..fUUUUUUUUUU...........................",
        "..................EEEEEEEEEEEE...........DDD..DDDD.................BBBYYYYYYYQQQQQHHHHHHHHHHHHffffff....UUUUUUUUUUU.........................",
        "..................EEEEEEEEEEEE..........EDD...DDD.................BBBBBYYYYYYQQQQQHHHHHHHHHHHHffffff....UUUUUUUUUUU.........................",
        "....................EEEEEEEEE..........EED.....................eBBBBBBBBBBYYXXXXXQHHHHHHHHHHHHHffffff..UUUUUUUUUUU..........................",
        "...................EEEEEEEEEE...........MM.........D..........BBBBBBBBBBBBXXXXXXX..HHHHHHHHHHHHff.fffd.UUUUUUUUUU...........................",
        "...................EEEEEEEEE......................DDDDDDD.....BBBBBBBBBBBBXXXXXXXXXFFFHHHHHHHHdf...fddUUUUUUUUUUUU..........................",
        "...........E........E.EEMMMM......................DDDDDDDDDD..BBBBBBBBBBBBXXXXXXXXXFFFHHHHH.........fd.UUUUUUUUUU...........................",
        "..........EEE..........MMMMM....................DDDDDD.DDDDD..BBBBBB..BBBBXXXXXXXXFFFHHHHHH........ff..UUUUUUUUUUU..........................",
        "..........EEE..........MM.............M.........DDDD...DDDDD..BBBBBBBBBBXXXXXXXXXXFFFFHHHHHd......fff.UUUUUUUUUUUU..........................",
        ".....................................MMM.........DDD............BBBBBBBXXXXXXXXXXXFFFFFHHHdddddd...ff.UUUUUUUUUUUU..........................",
        "....................................MMMMM.........D................BB.BXXX.XXXXXXOOFFFHHHHdddddddd......UUUUUUUUUU........UUU...............",
        ".....................................MMM.........................BB...XXX..XXOOOOOOOFFFHHH.ddddddd......UUUUUUUhhh........UUU...............",
        "......................................MMM...........DDD...DD.....BBB......XXX.OOOOOOFFFHHH......d......UUUUUUUUhhh.........U................",
        ".....................................MMMMMM.........IID...IID....BBB......XXO..OOOOOFFFFFF..dd.........UUUUUUUhhhh..........................",
        ".....................................MMMMMMM.........I....II..................OOOOOOOFFFFF..fffd.......dddUUdhhhhh..........................",
        "M....................................MMMMMMM.......................B..........OOOOOOOFFFbb..bffdd.......ddddddhhhh..........................",
        "MM...................................MMMMMMMMM....................BXX..........OOOOOOObbbbb...GGG........dddddhhhh..........................",
        "MM.....M.......MMM...WW................MMMMMMM.MMII...............AXX.............OOOObbbbbGG....d....dddddddhhhh...........................",
        "......MMM.....MMMM...WWW...............MMMMMMMMMMIII................................OObbbbGGG...Gdd..dddd.dhhhhhh....h......................",
        "......MMM......MMM...WWWWW....................MMIIIII............................OOO.GGGGGGGGG..Gdd..dddhhhhhhhhh...hff.....................",
        "........M.......MMMW..WWWW.....WWW.........MMM....IIII...........................OOOGGGGGGGGGG...d..ddddhhhhhhhh....hff.....................",
        ".......MMM.......MWW..WWWW.....WWW.........III.....II.I........AA.................CGGGGGGGGGGG..Gdddddddhhhhhhh.............................",
        ".......MMM.............WWWW.....W........MMMI........III....II.AAA...........C......GGGGGGGGGG..Gdddd.dhhhhhhh..............................",
        ".......................WWWWWW............MMMII....II.III....IAAAA..AAA.....CCCCC......GGGGGGG...fffdd.dhhhhhhh..............................",
        ".......................WWWWWWW....MMM......MIII..IIII.......IA.....AAA.PPCCCCCCCC......GGG.....Gfff....hhhhhhh..............................",
        "..........MMM...........WWWWWW....MMM........III.IIII.....IIAA....AAAA.PPCCCCCCCCC.CCC.GPG....GGG.......hhhhh...............................",
        "..........MMM...........WWWWWW.....M.........III.IIIII...IIIAA....AAA.CCCCCCCCCCCCCCCC..fff...fff......hhhhh................................",
        "..........MM............WWWWWWW.....M.............MMMMMM.MIA..........ACCCCCCCCCCCCCCC..fff...ff....hhh.hhhh................................",
        "........................WWWWWWW....MMM.............MMMMM.MMA...........AC..CCCCCCCCCCC.fffff..fff...hhh.....................................",
        "........................WWWWWWW....MMM...............MMM..M.................CCC..CCCCCfPffff..fff....h......................................",
        "M.............WWWWWW.....WWWWWW.................MM..............AA..................CCffffff..fff...hh......................................",
        "M.............MMWWWW.....WWWWWW................MMM...........AA.AAA...AAC..CCCC.....CCf...ff...ff..hhh......................................",
        "...............MWWWWW.....WWWW.......MMM.....MM.MM..........AAA.AA....AAA..PPCC.....................hh......................................",
        "..................WKW....WWWWWW...MM.MMMM....MMM..M..........AA........AAAAPPCC............ggggg............................................",
        "...................WW.WWWWWWWWW..MMMMMMMMM...MM..MMM...MM.....A........AA.APP...........Pgggggggg...........................................",
        "......................WWWWWWWWW...MMMMMMMMM......MMM...MMA....AA....AAA.AAA...PPP......gggggg.ggggg.........................................",
        "......................WWWWWWWW..........MMM...MM.......MM.....AAAA.AAAAAAAA...PPPP....gggggg..ggggg.........................................",
        "......................WWWWWWWWW...MM.........MMM.MM..........AAAAAAAAAAAAA....PPP....gPgggggg.gg.gg.........................................",
        "......................WWWWWWWWW...MMM.........MM.MMMMM.....AAAAAAAAAAAAAA.....PPP....ggggggggggg............................................",
        "......................WWWWWWWWW...MM.......MMM..MAMMMM....AAAAAAAAAAAA.A.............gggggggggggg...........................................",
        ".............WW........WWWWWWW...WWM.......MMM..MMMMMMMM.AAAAAAAAAAAA................ggggggggggggg..........................................",
        "MM..........WWW....WWW...WWWWWWW.WWW.......MMM...MMMMMMMA.AAAAAAAAAAA.......P......gg.gggggggggggg..........................................",
        "MMM..........WW....WWWW..WWWWWWW.WWW......MMMM..MMMM..MM..AAAAAAAAAA.......PPP....gggg.gggggggggg...........................................",
        "MWW............WW...WWWWWWWWWWWWWW.........MMM..MMMM......AAAAAAAA.........PPP....ggg..ggg...gggg...........................................",
        "............WWWWWW..WWWWWW.WWWWWWW.........MM....MMM...MM....AAAAA..........PP....ggg...gg....gg............................................",
        "............WWWWWW..WWWWWW..WWWWW................MMMM.MMM...AAAAAA.....PPP............gg....................................................",
        "............WWWWWWWWWW........WWW...MM...........MMMM.MMM...AAAAAA.....PPP...........gggg...................................................",
        ".................WKWW...............MMM..........MMMMMMM.....AAA.......PP...........ggggg...................................................",
        ".................WWWWW.............MMMM...........MMMMMM......AA..A..................gggg...g...............................................",
        "................WWWWWW............MMM....MM.......MMMMMM.MM......AAA.................gggg..ggg..............................................",
        "................WWW...........M..MMMM....MMM........MM...MM......AAA............g......gg..ggg..............................................",
        "...............WWW........MM.MMMMMM......MM...MMM...MMM.MMMM...................ggg..........ggg.............................................",
        "................WW........MMMMMMMMM........MM.MMM...MMM.MMMM...................gggg.........ggg.............................................",
        "................WW........MM....MMM....M...MMM.MMMM..MM.MMMM....................TTgg........................................................",
        "................................MMM...MMM..MMM.MMMM..MMMMMM....RRR.....PPPP......TT.........................................................",
        "................................MM....MMM......MMMMMMMMMMMM....RRR.....RRPP.................................................................",
        ".............................................MMMM..MM....M......RR......RRT.................................................................",
        ".............................................RRR...RM..........R...RR.....TT..............RR................................................",
        ".............................................RR...RRR.........RRRRRPRRR...TT..............RR................................................",
        "...................................................RR.........RRRRRRRRR...TT........TT....RR................................................",
        "..............................................RR..............RRRRR.RRR............TTT......................................................",
        "......................................RR.....RRR.........RR....RRRRRRRR......TTTT..TTT...........ggg........................................",
        "......................................RR......RR........RRRR...RRRRRRR......TTTTTTTTT............ggg........................................",
        "..................................K...RR........RRR.....RRRRR.....RRR.......TTTTTTTTTT............gg........................................",
        ".................................KKK......RR....RRR.......RR......RRR.......TTTTTTTTTT......................................................",
        ".................................KKKKK....RRR...RRR...........RRR............T..TTT.T.......................................................",
        ".................................KKKKKK...RR.......RR.....RRR.RRRR..........RTTRT.TTT....RR.................................................",
        "..................................KKKK.KKK........RRRRRR..RRRRRRR.......R...RRRRRRTTTT...RRR................................................",
        "..................................KKKK.KKK.RR.....RRRRRRR..RRRRR.......RRRR..RRRR.TTTT...RR.................................................",
        ".................................KKKKK..K.KRR....RRR.RRRR..RRRR.......RRRRRRRRRR...TTT......................................................",
        ".................................RRK.......RR...RRRRRRRRR...RRR........RRRRR.RRR............................................................",
        "................................................RRRRR.RRR....R.RRR....RRRRRRRRR.............................................................",
        "...............................................RRRR....R......RRRR....RRR...RRRR............................................................",
        "...............................................RRRR.....RR....RRR.RRR.RR.....RRRR...........................................................",
        ".......................................................RRR.....R..RRR.........RRRR..........................................................",
        "....................................................RRR.RR.........RR..........RRR..........................................................",
        "....................................................RRRRR.......................R...........................................................",
        "....................................................RRRRR........RRR.....R..................................................................",
        ".......................................................RRRRR...RRRRR....RRR.................................................................",
        "......................................RRR.............RRRRRR..RRR.RR....RRR.................................................................",
        "......................................RRR..............RR......RRRR.........................................................................",
        "......................................RR...........RR...........RRR.........................................................................",
        "...................................................RR............RR.........................................................................",
        ".....................................................R.....RRR..............................................................................",
        "...................................................RRRR....RRR..............................................................................",
        "..............................................RR...RRRR.....R...............................................................................",
    },
}
end

parts["core/presets"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The difficulty choice on the Play page, the presets you save yourself, which keep every other setting as well, and the
-- codes to share a difficulty. The numbers of
-- the ones that come with the mod are in presets.luau.

local Events = require("@/core/joined_base")("core/events")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Settings = require("@/core/joined_base")("core/settings")

local ok, listed = pcall(require, "@/presets")
if not ok or type(listed) ~= "table" then
    Host.problem("presets.luau is broken, so there is only one difficulty: " .. tostring(listed))
    listed = { names = { "Mid" }, middle = "Mid", values = {} }
end

type Values = { [string]: any }

local TAB = "Presets"
local CUSTOM = "Custom"
local MOST_OWN = 8
local LONGEST_NAME = 14
local SURE_FOR = 5.0 -- seconds to press again before deleting is forgotten

local MIDDLE: string = listed.middle
local kit = Host.screens

local Presets = {}

Presets.changes = 0 -- goes up whenever something a preset covers is changed; core/score.luau goes by it

local items: { Settings.Item } = {} -- what the presets cover, in the order of presets.luau
local shared: { Settings.Item } = {} -- what no difficulty sets, but a code brings along
local SHARED_FROM = 200 -- their numbers in a code begin behind this one
local graded: { [string]: boolean } = {} -- those of them that a difficulty sets by now
local UNSAID = { combat = "Classic" } -- what a code means that does not say it, where that is not the default any more
local function unsaid(item: Settings.Item, combat: any): any
    if item.key == "inf_way" and combat == "Infection" then
        return "Chance" -- there was no meter yet in a code that doesn't name it
    end
    return if UNSAID[item.key] ~= nil then UNSAID[item.key] else item.default
end
local built_in: { [string]: Values } = {}
type Own = { name: string, values: string, all: { string }? } -- `all` is missing in one from before version 96r: only a difficulty
local own: { Own } = {}
local parsed: { [string]: Values } = {}
local applying = false
local sure_until = -1.0
local sure_of = ""
local sure_for = "" -- to do what
local last_own: string? = nil -- the one of yours that was on before you changed something by hand
local mine: () -> string? -- see below
local set_all_at = math.huge -- when the rest of the one picked under Difficulty follows
local now = 0.0

local saved = Host.load("own_presets")
if type(saved) == "table" then
    for _, entry in ipairs(saved) do
        if type(entry) == "table" and type(entry.name) == "string" and type(entry.values) == "string" and #own < MOST_OWN then
            table.insert(own, { name = entry.name, values = entry.values, all = if type(entry.all) == "table" then entry.all else nil })
        end
    end
end

-- Values as text --------------------------------------------------------------------------------------

local function short(value: any): string
    return if value == true then "1" elseif value == false then "0" else tostring(value)
end

local function to_text(values: Values): string
    local parts = {}
    for _, item in items do
        table.insert(parts, item.key .. "=" .. short(values[item.key]))
    end
    return table.concat(parts, ";")
end

-- Whatever is missing or no longer allowed gets its default.
local function from_text(text: string): Values
    local found: { [string]: string } = {}
    for key, value in string.gmatch(text, "([%w_]+)=([^;]*)") do
        found[key] = value
    end
    local values = {}
    for _, item in items do
        local word: any = found[item.key]
        if item.kind == "number" then
            word = tonumber(word)
        elseif item.kind == "switch" then
            word = if word == "true" or word == "1" then true elseif word == "false" or word == "0" then false else nil
        end
        values[item.key] = if Settings.fits(item, word) then word else item.default
    end
    return values
end

local function picked(): Values
    local values = {}
    for _, item in items do
        values[item.key] = Settings.picked(item.key)
    end
    return values
end

local function find_own(name: string): number?
    for i, entry in own do
        if entry.name == name then
            return i
        end
    end
    return nil
end

local function values_of(name: string): Values?
    if built_in[name] ~= nil then
        return built_in[name]
    end
    if parsed[name] == nil then
        local at = find_own(name)
        local text = if at ~= nil then own[at].values .. ";" .. table.concat(own[at].all or {}, ";") elseif name == CUSTOM then Host.load("custom_preset") else nil
        if type(text) == "string" then
            parsed[name] = from_text(text)
        end
    end
    return parsed[name]
end

local function same(a: Values, b: Values): boolean
    for _, item in items do
        if a[item.key] ~= b[item.key] then
            return false
        end
    end
    return true
end

-- Which one is on --------------------------------------------------------------------------------------

local current = MIDDLE

function Presets.current(): string
    return if Settings.is_fixed("preset") then MIDDLE else current
end

-- For keeping scores apart: "custom" for everything that did not come with the mod.
function Presets.score_key(): string
    local name, kind = Presets.current(), ""
    if Settings.values.combat == "Infection" then -- another game altogether, with scores of its own
        kind = if Settings.values.inf_way == "Chance" then ", Infection" else ", Meter"
        for _, item in shared do
            if item.key ~= "combat" and item.key ~= "inf_way" and not graded[item.key] and Settings.values[item.key] ~= item.default then
                return CUSTOM
            end
        end
    end
    if built_in[name] ~= nil then
        return name .. kind
    end
    local values = if find_own(name) ~= nil then values_of(name) else nil
    for _, listed_name in listed.names do -- one of yours can be as hard as one of the mod's, and differ in its looks
        if values ~= nil and same(values, built_in[listed_name]) then
            return listed_name .. kind
        end
    end
    return CUSTOM
end

local function show(name: string)
    current = name
    if name ~= CUSTOM then
        last_own = if find_own(name) ~= nil then name else nil
    end
    if name == CUSTOM then
        Settings.allow("preset", CUSTOM, true)
    end
    if Settings.picked("preset") ~= name then
        applying = true
        Settings.set("preset", name)
        applying = false
    end
end

-- After a change by hand: the name of the preset this is now.
local function look_again()
    local values = picked()
    local shown = values_of(current)
    if current ~= CUSTOM and shown ~= nil and same(values, shown) then
        show(current)
        return
    end
    if last_own ~= nil and find_own(last_own) ~= nil and same(values, values_of(last_own) :: Values) then
        show(last_own)
        return
    end
    for _, name in listed.names do
        if same(values, built_in[name]) then
            show(name)
            return
        end
    end
    for _, entry in own do
        if same(values, values_of(entry.name) :: Values) then
            show(entry.name)
            return
        end
    end
    show(CUSTOM)
end

local function use(values: Values)
    local was = applying
    applying = true
    for _, item in items do
        if Settings.picked(item.key) ~= values[item.key] then
            Settings.set(item.key, values[item.key])
            Presets.changes += 1
        end
    end
    applying = was
end

-- Everything else ---------------------------------------------------------------------------------------
--
-- One of yours keeps every setting there is, also what an add-on brings, but only what is not at its default: VISE has
-- 64 KiB for all that the mod remembers. A setting that is newer than the preset gets its default.

local LEFT_OUT = { mod_on = true, preset = true, mode = true, testing_tools = true, advanced = true, all_unlocked = true, quest_from = true }
local LEFT_OUT_TABS = { Testing = true, ["Test modes"] = true }
local TRIES = 3 -- one setting can change another, as "How bloody" does
local PIECE = 2000 -- characters in one text
local REST = 1.0 -- seconds on one under Difficulty before its looks and keys follow

local others: { Settings.Item } = {}
local looked = false -- whether `changed` still holds
local changed = false

local function find_the_rest()
    local covered: { [string]: boolean } = {}
    for _, item in items do
        covered[item.key] = true
    end
    for _, item in Settings.items do
        if item.default ~= nil and not covered[item.key] and not LEFT_OUT[item.key] and not LEFT_OUT_TABS[item.tab] then
            table.insert(others, item)
        end
    end
    for _, list in { items, others } do
        for _, item in list do
            Settings.on_change(item.key, function()
                looked = false
            end)
        end
    end
end

local function all_now(): { string }
    local pieces, piece = {}, ""
    for _, item in others do
        local value = Settings.picked(item.key)
        if value ~= item.default then
            local line = item.key .. "=" .. short(value) .. ";"
            if #piece + #line > PIECE then
                table.insert(pieces, piece)
                piece = ""
            end
            piece ..= line
        end
    end
    table.insert(pieces, piece)
    return pieces
end

local function read_all(pieces: { string }): Values
    local found: { [string]: string } = {}
    for _, piece in pieces do
        for key, value in string.gmatch(tostring(piece), "([%w_]+)=([^;]*)") do
            found[key] = value
        end
    end
    local values = {}
    for _, item in others do
        local word: any = found[item.key]
        if item.kind == "number" then
            word = tonumber(word)
        elseif item.kind == "switch" then
            word = if word == "true" or word == "1" then true elseif word == "false" or word == "0" then false else nil
        elseif item.renamed ~= nil and word ~= nil then
            word = item.renamed[word] or word
        end
        values[item.key] = if word ~= nil and Settings.fits(item, word) then word else item.default
    end
    return values
end

local function apply(pieces: { string })
    local values = read_all(pieces)
    for _ = 1, TRIES do
        local again = false
        for _, item in others do
            if Settings.picked(item.key) ~= values[item.key] then
                Settings.set(item.key, values[item.key])
                again = true
            end
        end
        if not again then
            break
        end
    end
end

-- Whether anything is not as it was saved in this one of yours.
local function is_changed(name: string): boolean
    if looked then
        return changed
    end
    looked, changed = true, name ~= current
    local at = find_own(name)
    local all = if at ~= nil then own[at].all else nil
    if not changed and all ~= nil then
        local values = read_all(all)
        for _, item in others do
            if Settings.picked(item.key) ~= values[item.key] then
                changed = true
                break
            end
        end
    end
    return changed
end

-- What is on is kept before one of yours replaces it, unless that is saved already.
local function keep_before()
    local at = if last_own ~= nil then find_own(last_own) else nil
    if at ~= nil and own[at].all ~= nil and not is_changed(own[at].name) then
        return
    end
    Host.save("own_before", { values = to_text(picked()), all = all_now() })
end

local function set_the_rest(name: string)
    local at = find_own(name)
    if at ~= nil and own[at].all ~= nil then
        apply(own[at].all :: { string })
        Host.log("preset: all settings of " .. name)
    end
    looked = false
end

local function pick(name: string)
    if applying or name == current then
        return
    end
    if current == CUSTOM then -- so that you can go back to it
        parsed[CUSTOM] = picked()
        Host.save("custom_preset", to_text(parsed[CUSTOM]))
    end
    local values = values_of(name)
    if values ~= nil then
        if find_own(name) ~= nil and set_all_at == math.huge then
            keep_before()
        end
        current = name
        last_own = if find_own(name) ~= nil then name else nil
        use(values)
        set_all_at = if last_own ~= nil then now + REST else math.huge -- you may only be passing it on the way to another
        Host.log("preset: " .. name)
    end
end

local function keep(name: string, values: Values)
    local at = find_own(name)
    local entry: Own = { name = name, values = to_text(values), all = all_now() }
    if at ~= nil then
        own[at] = entry
    else
        table.insert(own, entry)
    end
    parsed[name] = table.clone(values)
    looked = false
    Settings.allow("preset", name, true)
    if not Host.save("own_presets", own) then
        Notices.say("There was no room to save it")
        return
    end
    Notices.say("Saved as " .. name)
end

-- Your own ---------------------------------------------------------------------------------------------

local function free_name(): string
    for i = 1, MOST_OWN + 1 do
        local name = "My preset " .. i
        if find_own(name) == nil then
            return name
        end
    end
    return "My preset"
end

-- Asks for a name and hands it on. Without a keyboard on the screen it is "My preset 1" and so on.
local function ask_name(title: string, start: string, renames: boolean, fn: (string) -> ())
    local function done(text: string)
        local name = string.gsub(string.gsub(text, "[^%w '%-%.,]", ""), "^%s*(.-)%s*$", "%1")
        if name == "" then
            name = free_name()
        end
        if built_in[name] ~= nil or name == CUSTOM then
            Notices.say(name .. " is taken. Pick another name")
        elseif find_own(name) ~= nil and not (renames and name == start) then
            Notices.say("You have one called " .. name .. ". Pick another name")
        elseif not renames and #own >= MOST_OWN then
            Notices.say(string.format("You have %d already. Delete one first", MOST_OWN))
        else
            fn(name)
        end
    end
    if kit == nil or kit.keyboard == nil then
        done(start)
        return
    end
    kit.keyboard({ title = title, value = start, max = LONGEST_NAME, on_done = done }):open()
end

-- The one that saving over, a new name and deleting are about: the one that is on, or that was until you changed something.
mine = function(): string?
    if find_own(current) ~= nil then
        return current
    end
    return if current == CUSTOM and last_own ~= nil and find_own(last_own) ~= nil then last_own else nil
end

local function play_with(name: string)
    if name == current and not is_changed(name) then
        return
    end
    if name ~= current then
        Settings.set("preset", name) -- this keeps what was on
    else
        keep_before()
    end
    set_all_at = math.huge
    set_the_rest(name)
    Host.save("own_last", name)
    Notices.say("You play with " .. name)
end

local function has_before(): boolean
    return type(Host.load("own_before")) == "table"
end

-- Back to what was on before one of yours replaced it. What is on now is kept in its place.
local function go_back()
    local before = Host.load("own_before")
    if type(before) ~= "table" or type(before.values) ~= "string" or type(before.all) ~= "table" then
        return
    end
    set_all_at = math.huge
    Host.save("own_before", { values = to_text(picked()), all = all_now() })
    use(from_text(before.values .. ";" .. table.concat(before.all, ";")))
    apply(before.all)
    looked = false
    look_again()
    Notices.say("Everything is as it was before")
end

local function save_new()
    if #own >= MOST_OWN then
        Notices.say(string.format("You have %d already. Delete one first", MOST_OWN))
        return
    end
    ask_name("Name your preset", free_name(), false, function(name)
        keep(name, picked())
        show(name)
        Host.save("own_last", name)
    end)
end

local function is_sure(what: string): boolean
    return now <= sure_until and sure_of == mine() and sure_for == what
end

-- The second press in a row on the same one.
local function press_again(what: string): boolean
    if is_sure(what) then
        sure_until = -1
        return true
    end
    sure_until, sure_of, sure_for = now + SURE_FOR, mine() or "", what
    return false
end

local function save_over()
    local name = mine()
    if name == nil or not is_changed(name) then
        Notices.say("Nothing has changed since you saved it")
    elseif press_again("over") then
        keep(name, picked())
        show(name)
    end
end

local function rename()
    local name = mine()
    if name == nil then
        Notices.say("Pick one of your own presets first")
        return
    end
    ask_name("A new name for " .. name, name, true, function(new)
        local at = find_own(name)
        if at == nil or new == name then
            return
        end
        local was_on = current == name
        own[at] = { name = new, values = own[at].values, all = own[at].all }
        parsed[new], parsed[name] = parsed[name], nil
        Settings.allow("preset", new, true)
        if was_on then
            show(new)
        else
            last_own = new
        end
        Settings.allow("preset", name, false)
        looked = false
        Host.save("own_last", new)
        if Host.save("own_presets", own) then
            Notices.say(name .. " is now " .. new)
        else
            Notices.say("There was no room to save it")
        end
    end)
end

local function delete_mine()
    local name = mine()
    local at = if name ~= nil then find_own(name) else nil
    if name == nil or at == nil then
        Notices.say("Pick one of your own presets first")
    elseif press_again("delete") then
        table.remove(own, at)
        parsed[name] = nil
        last_own = nil
        Host.save("own_presets", own)
        look_again()
        Settings.allow("preset", name, false)
        Notices.say(name .. " is gone. Its settings are still on")
    end
end

-- Codes -------------------------------------------------------------------------------------------------
--
-- Which preset of the mod it is closest to, then what is different. Five bits a letter, without the letters that
-- look like numbers.

local CODE = 3 -- see presets.luau
local PLACES = { [2] = 7, [3] = 8 } -- bits for the number of a line, by the CODE of the code; 2 is from before version 63
local LETTERS = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
local CHECK = 1024

local function steps_of(item: Settings.Item): number
    if item.kind == "number" then
        return math.round((item.max :: number - item.min :: number) / item.step :: number)
    elseif item.kind == "choice" then -- by its place in the list, so new options go at the end
        return #(item.options :: { string }) - 1
    end
    return 1
end

-- The setting with this number in a code.
local function numbered(at: number): Settings.Item?
    return if at > SHARED_FROM then shared[at - SHARED_FROM] else items[at]
end

local function width(most: number): number
    local bits = 1
    while 2 ^ bits <= most do
        bits += 1
    end
    return bits
end

local function check_of(bits: { number }): number
    local sum = 7
    for _, bit in bits do
        sum = (sum * 33 + bit + 1) % 65521
    end
    return sum % CHECK
end

local function put(bits: { number }, value: number, count: number)
    for i = count - 1, 0, -1 do
        table.insert(bits, bit32.extract(value, i))
    end
end

function Presets.encode(values: Values): string
    local base, different = 1, nil :: { number }?
    for i, name in listed.names do
        local list = {}
        for at, item in items do
            if values[item.key] ~= built_in[name][item.key] then
                table.insert(list, at)
            end
        end
        if different == nil or #list < #different then
            base, different = i, list
        end
    end
    for at, item in shared do
        if not graded[item.key] and values[item.key] ~= nil and values[item.key] ~= unsaid(item, values.combat) then
            table.insert(different :: { number }, SHARED_FROM + at)
        end
    end
    local bits: { number } = {}
    put(bits, CODE, 4)
    put(bits, base, 4)
    put(bits, #(different :: { number }), PLACES[CODE])
    for _, at in different :: { number } do
        local item = numbered(at) :: Settings.Item
        local value = values[item.key]
        put(bits, at, PLACES[CODE])
        put(bits, if item.kind == "number" then math.round((value - item.min :: number) / item.step :: number) elseif item.kind == "choice" then table.find(item.options :: { string }, value) :: number - 1 elseif value then 1 else 0, width(steps_of(item)))
    end
    put(bits, check_of(bits), 10)
    while #bits % 5 ~= 0 do
        table.insert(bits, 0)
    end
    local letters = {}
    for i = 1, #bits, 5 do
        local n = bits[i] * 16 + bits[i + 1] * 8 + bits[i + 2] * 4 + bits[i + 3] * 2 + bits[i + 4]
        table.insert(letters, string.sub(LETTERS, n + 1, n + 1))
    end
    return (string.gsub(table.concat(letters), "(....)", "%1-"):gsub("%-$", ""))
end

-- The values in a code, or nil and what is wrong with it.
function Presets.decode(code: string): (Values?, string?)
    local text = string.upper(code):gsub("[^%w]", ""):gsub("O", "0"):gsub("[IL]", "1")
    local bits: { number } = {}
    for letter in string.gmatch(text, ".") do
        local at = string.find(LETTERS, letter, 1, true)
        if at == nil then
            return nil, "That code has a letter that is never used"
        end
        put(bits, at - 1, 5)
    end
    local next_bit = 1
    local function take(count: number): number
        local value = 0
        for _ = 1, count do
            value = value * 2 + (bits[next_bit] or 0)
            next_bit += 1
        end
        return value
    end
    local wrong = "That code is not right. Check each letter"
    if #bits < 25 then
        return nil, wrong
    end
    local made_for = take(4)
    local base = listed.names[take(4)]
    local places = PLACES[made_for]
    local count = if places ~= nil then take(places) else 0
    if places == nil then
        return nil, "That code is for another version of the mod, or not right"
    elseif base == nil or count > #items + #shared then
        return nil, wrong
    end
    local values = table.clone(built_in[base])
    for _, item in shared do
        if not graded[item.key] then
            values[item.key] = unsaid(item)
        end
    end
    local way = nil
    for _ = 1, count do
        local item = numbered(take(places))
        if item == nil then
            return nil, wrong
        end
        local step = take(width(steps_of(item)))
        if item.kind == "number" then
            values[item.key] = item.min :: number + step * item.step :: number
        elseif item.kind == "choice" then
            values[item.key] = (item.options :: { string })[step + 1]
        else
            values[item.key] = step == 1
        end
        if not Settings.fits(item, values[item.key]) then
            return nil, wrong
        end
        way = if item.key == "inf_way" then values.inf_way else way
    end
    local which = Settings.item("inf_way")
    if way == nil and which ~= nil then
        values.inf_way = unsaid(which, values.combat)
    end
    local covered = table.move(bits, 1, next_bit - 1, 1, {})
    if next_bit + 9 > #bits or take(10) ~= check_of(covered) then
        return nil, wrong
    end
    return values, nil
end

local playing = false
Events.on("started", function()
    playing = true
end)
Events.on("ended", function()
    playing = false
end)

local function show_code()
    local values = picked()
    for _, item in shared do
        values[item.key] = Settings.picked(item.key)
    end
    local code = Presets.encode(values)
    Host.log(string.format("code for %s: %s", current, code))
    if playing then -- the card has no room now
        Notices.say(if #code <= 40 then "Code: " .. code else "The code is in vise.log. Or look again when this is over")
        return
    end
    local rows = {}
    local groups = string.split(code, "-")
    local per_row = math.max(3, math.ceil(#groups / 7))
    for i = 1, #groups, per_row do
        table.insert(rows, { if i == 1 then "Code" else "", table.concat(groups, "-", i, math.min(#groups, i + per_row - 1)) })
    end
    Events.fire("show_card", { title = current, line = "Your friend types this under Presets", stats = rows, best_label = "", best = "It is in vise.log too", new_best = false, stays = 60, again = true })
end

local function enter_code()
    if kit == nil or kit.keyboard == nil then
        Notices.say("This VISE has nothing to type with")
        return
    end
    kit.keyboard({
        title = "Type the code",
        max = 200,
        on_done = function(text: string)
            local values, problem = Presets.decode(text)
            if values == nil then
                Notices.say(problem :: string)
                return
            end
            if current == CUSTOM then
                parsed[CUSTOM] = picked()
                Host.save("custom_preset", to_text(parsed[CUSTOM]))
            end
            use(values)
            for _, item in shared do
                if Settings.picked(item.key) ~= values[item.key] then
                    Settings.set(item.key, values[item.key])
                end
            end
            look_again()
            Notices.say("The code worked: " .. current .. ". Save it to keep it")
        end,
    }):open()
end

-- The panel ---------------------------------------------------------------------------------------------

local options = table.clone(listed.names)
for _, entry in own do
    if table.find(options, entry.name) == nil then
        table.insert(options, entry.name)
    end
end
Settings.choice({ tab = "Play", key = "preset", label = "Difficulty", help = "Changes the game: how hard every mode is. Change something by hand and it says Custom. Save yours: My own presets.", default = MIDDLE, options = options })

local function has_mine(): boolean
    return mine() ~= nil
end

Settings.info({ tab = TAB, key = "preset_now", label = "Difficulty in use", text = Presets.current })
Settings.action({ tab = TAB, key = "preset_save", label = "Save as a new one", help = "Asks for a name, also with a controller. It keeps every setting: difficulty, looks, sounds, twists, screen and keys. Not the mode.", run = save_new })
for i = 1, MOST_OWN do -- the ones you have, to switch between
    Settings.action({
        tab = TAB,
        key = "preset_own_" .. i,
        label = function()
            local name = if own[i] ~= nil then own[i].name else ""
            return if name ~= mine() then name elseif is_changed(name) then name .. "  (changed since)" else name .. "  (in use)"
        end,
        help = "One of yours. Press to play with all its settings. Then you can also save over it, rename it or delete it.",
        shown = function()
            return own[i] ~= nil
        end,
        run = function()
            if own[i] ~= nil then
                play_with(own[i].name)
            end
        end,
    })
end
Settings.action({
    tab = TAB,
    key = "preset_over",
    label = function()
        return (if is_sure("over") then "Press again to save over " else "Save over ") .. (mine() or "")
    end,
    help = "You have changed something since. This keeps it under the same name.",
    shown = function()
        local name = mine()
        return name ~= nil and is_changed(name)
    end,
    run = save_over,
})
Settings.action({
    tab = TAB,
    key = "preset_rename",
    label = function()
        return "Rename " .. (mine() or "")
    end,
    help = "Gives it another name. Its settings stay.",
    shown = has_mine,
    run = rename,
})
Settings.action({
    tab = TAB,
    key = "preset_delete",
    label = function()
        return (if is_sure("delete") then "Press again to delete " else "Delete ") .. (mine() or "")
    end,
    help = "Only this one of yours goes. How everything is set now stays.",
    shown = has_mine,
    run = delete_mine,
})
Settings.action({ tab = TAB, key = "preset_before", label = "Back to how it was before", help = "All settings as they were before you last picked one of yours. Press it again to undo that.", shown = has_before, run = go_back })
Settings.action({ tab = TAB, key = "preset_code", label = "Show a code for the difficulty", help = "A friend who types it plays exactly as hard. Your keys and looks are not in it. It is also written to vise.log, to copy it from.", run = show_code, closes = true })
Settings.action({ tab = TAB, key = "preset_enter", label = "Type a code", help = "From a friend, or from somewhere online. Capitals and dashes do not matter.", run = enter_code })
Settings.on_change("preset", pick)

-- Call once, after everything has registered its settings.
function Presets.build()
    for _, line in listed.values do
        local item = Settings.item(line[1])
        if item == nil or (item.kind ~= "number" and item.kind ~= "switch") then
            Host.problem(string.format("presets.luau has '%s', which is not a setting it can use", tostring(line[1])))
            continue
        end
        table.insert(items, item)
    end
    for _, key in listed.shared or {} do
        local item = Settings.item(key)
        if item ~= nil then
            table.insert(shared, item)
            graded[key] = table.find(items, item) ~= nil
            Settings.on_change(key, function()
                Presets.changes += 1
            end)
        end
    end
    for i, name in listed.names do
        local values = {}
        for _, line in listed.values do
            local item = Settings.item(line[1])
            if item ~= nil then
                local column = if name == MIDDLE then nil elseif i < (table.find(listed.names, MIDDLE) :: number) then i + 1 else i
                local value = if column ~= nil then line[column] else nil
                values[item.key] = if value ~= nil then value else item.default
            end
        end
        built_in[name] = values
    end
    for _, item in items do
        Settings.on_change(item.key, function()
            if not applying then
                Presets.changes += 1
                look_again()
            end
        end)
    end
    find_the_rest()
    current = Settings.picked("preset")
    last_own = if find_own(current) ~= nil then current else Host.load("own_last")
    -- A change by hand always makes it Custom. So when one that came with the mod is on and the values differ, an update
    -- has changed its numbers.
    -- Infection numbers you had set yourself, before the difficulties had any, stay yours: that is Custom then.
    local yours = false
    if Host.load("graded_infection") ~= true then
        for _, item in items do
            yours = yours or (graded[item.key] and Settings.picked(item.key) ~= item.default)
        end
        Host.save("graded_infection", true)
    end
    if not yours and built_in[current] ~= nil and Host.load("preset") == current and not same(picked(), built_in[current]) then
        use(built_in[current])
        Host.log("preset: " .. current .. " has new numbers in this version")
    end
    look_again()
end

Events.on("tick", function(step)
    now += step
    if now >= set_all_at then
        set_all_at = math.huge
        local name = mine()
        if name ~= nil and name == current then
            set_the_rest(name)
        end
    end
end)

return Presets
end

parts["addons/silly_heads"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: whoever turns gets something stuck on their head, and some get something on their back too, so
-- you can spot them in a crowd. All of it is already in the game. It is put on while they stand frozen,
-- because it can only be lined up on someone standing still.
--
-- One that evolves changes into its kind's costume, `wears` in kinds.luau, unless it gets a body of its own.
--
-- To add a prop, give it a line in PROPS. The first list goes with the Cartoony look, the second with
-- Base. For the head, `bottom` is how far above the middle of the body its underside goes, in metres:
-- the top of a head is at about 0.8, and lower than that covers the face. For the back it is the height of
-- its middle. A prop this game does not have, or one that is too big, is skipped and named in vise.log.

local Colors = require("@/core/joined_base")("core/colors")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Heads = require("@/core/joined_screens")("core/heads")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Objects = require("@/core/joined_2")("core/objects")
local Settings = require("@/core/joined_base")("core/settings")
local Wear = require("@/core/joined_2")("core/wear")
local Zombies = require("@/core/zombies")

type Thing = Wear.Thing
type Outfit = { head: { Thing }, back: { Thing } }

local PROPS: { cartoony: Outfit, realistic: Outfit } = {
    cartoony = {
        head = {
            { model = "prop_am_light_table_club_shade_01a", bottom = 0.58, top = 1.08 },
            { model = "prop_am_light_table_club_shade_04a", bottom = 0.58, top = 1.08 },
            { model = "prop_am_garden_ornament_flamingo_01a", bottom = 0.77, highest = 2.2 },
            { model = "prop_am_food_box_pizza_01a", bottom = 0.79 },
            { model = "prop_am_beachball_01a", bottom = 0.76 },
            { model = "prop_am_garden_ornament_mushroom_01a", bottom = 0.74 },
            { model = "prop_am_inflatable_turtle_01a", bottom = 0.74 },
            { model = "prop_am_gnome_01a", bottom = 0.77 },
            { model = "prop_am_gnome_02a", bottom = 0.77 },
            { model = "prop_am_pineapple_01a", bottom = 0.77 },
            { model = "prop_am_roadcone_01a", bottom = 0.72, highest = 2.0 },
            { model = "prop_am_rubber_duck_01b", bottom = 0.78 },
            { model = "prop_am_food_bucket_chicken_01b", bottom = 0.76 },
            { model = "prop_am_toiletroll_01a", bottom = 0.73 },
            { model = "prop_am_beach_bucket_01a", bottom = 0.7 },
            { model = "prop_am_plate_cake_01a", bottom = 0.79 },
            { model = "prop_am_lobstertrap_01a", bottom = 0.72 },
            { model = "prop_am_garden_ornament_flamingo_02a", bottom = 0.77, highest = 2.2 },
            { model = "prop_am_birdbath_01a", bottom = 0.74, highest = 1.6 },
            { model = "prop_am_orn_crystal_ball_01a", bottom = 0.78 },
        },
        back = {
            { model = "prop_am_tank_scuba_01a", bottom = 0.25, closer = 0.09 },
            { model = "prop_am_boogie_board_01a", bottom = 0.25 },
            { model = "prop_am_bird_taxidermy_06a", bottom = 0.3 },
        },
    },
    realistic = {
        head = {
            { model = "prop_am_hat_sport_01a", bottom = 0.68 },
            { model = "prop_am_hardhat_01a", bottom = 0.67 },
            { model = "prop_am_football_helmet_01a", bottom = 0.52 },
            { model = "prop_am_helmet_welding_01a", bottom = 0.5 },
            { model = "prop_am_bucket_02a", bottom = 0.6 },
            { model = "prop_am_shopping_basket_01a", bottom = 0.66 },
        },
        back = {
            { model = "prop_am_backpack_01a", bottom = 0.25 },
            { model = "prop_am_backpack_01b", bottom = 0.25 },
            { model = "prop_am_tank_scuba_01b", bottom = 0.25, closer = 0.09 },
            { model = "prop_am_fishing_net_01a", bottom = 0.25 },
        },
    },
}
local HEADS_LOADED = 10 -- different ones per outbreak, to go easy on memory
local BACKS_LOADED = 3
local BACK_PERCENT = 35 -- how many get something on their back as well
local UPRIGHT = { 0.97, 0.93 } -- how much of the way from hips to head goes up, for a place to be measured
local UPRIGHT_FOR = { 2.0, 3.5 } -- seconds each of these is waited for; after that it is as it is
local WAIT_FOR_FIT = 5.0 -- the longest a new zombie stays frozen for its prop
local LINGER = 15.0 -- seconds it stays on a dead zombie
local TIDY = 4.0 -- seconds spent making sure it is gone
local LATE = 120.0 -- seconds it is looked for after that, when the game had not made it yet
local STRAY = 1.5 -- metres from where it was asked for
local LOOK_EVERY = 0.25 -- one of them at a time

Settings.switch({ tab = "Your zombie", key = "you_props", label = "Silly things on you", help = "A hat when you turn, and a costume when you evolve.", default = false })
Settings.switch({ tab = "Display", key = "silly_heads", label = "Things on their heads", help = "Whoever turns gets one, so you can spot them.", default = true })
Settings.switch({ tab = "Display", key = "costumes", label = "Costumes when they evolve", help = "Only for kinds whose own character is not installed.", default = true })
Settings.switch({ tab = "Display", key = "silly_backs", label = "Things on their backs", help = "Some of them get one of these too.", default = true })

type Worn = { prop: any, key: string, place: string, ped: string, zombie: Zombies.Zombie?, costume: boolean, wears: any?, prop_model: string, since: number, off_at: number? }

local cfg = Settings.values
local worn: { Worn } = {}
local loaded: Outfit = { head = {}, back = {} }
local last_pick = { head = 0, back = 0 }

local function some_of(list: { Thing }, most: number): { Thing }
    local left = table.clone(list)
    local picked = {}
    while #left > 0 and #picked < most do
        local thing = table.remove(left, math.random(#left)) :: Thing
        if Wear.in_game(thing) then
            table.insert(picked, thing)
        end
    end
    return picked
end

local function let_go_of_models()
    for _, list in { loaded.head, loaded.back } do
        for _, thing in list do
            Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Host.model_hash(thing.model))
        end
    end
    loaded = { head = {}, back = {} }
end

local function ask_for_models()
    let_go_of_models()
    local outfit = if Kinds.realistic() then PROPS.realistic else PROPS.cartoony
    if Kinds.mixed_looks() then
        outfit = { head = {}, back = {} }
        for _, look in { PROPS.cartoony, PROPS.realistic } do
            table.move(look.head, 1, #look.head, #outfit.head + 1, outfit.head)
            table.move(look.back, 1, #look.back, #outfit.back + 1, outfit.back)
        end
    end
    loaded = {
        head = if cfg.silly_heads and Colors.props() and not Kinds.gruesome() then some_of(outfit.head, HEADS_LOADED) else {},
        back = if cfg.silly_backs and Colors.props() and not Kinds.gruesome() then some_of(outfit.back, BACKS_LOADED) else {},
    }
    for _, list in { loaded.head, loaded.back } do
        for _, thing in list do
            Game.call("STREAMING::REQUEST_MODEL", "u64->", Host.model_hash(thing.model))
        end
    end
end

-- The next one that has loaded, so a small pack does not all wear the same thing.
local function pick(place: string): any?
    local list: { Thing } = (loaded :: any)[place]
    for _ = 1, #list do
        last_pick[place] = last_pick[place] % #list + 1
        local spec = Wear.fit(list[last_pick[place]], place)
        if spec ~= nil then
            return spec
        end
    end
    return nil
end

local function put_on(z: Zombies.Zombie, place: string, costume: any?): boolean
    local spec = if costume ~= nil then Wear.first_fit(costume[place], place) else pick(place)
    if spec == nil then
        return false
    end
    if z == Zombies.you then -- you do stand still, so it is measured better, and not with a place from a zombie that leaned
        spec = table.clone(spec)
        spec.looks, spec.place_key = 6, "gto_you:" .. spec.key
    end
    if place == "head" then
        spec = table.clone(spec)
        spec.head = Heads.bone(z.ped)
        spec.is_straight = function(): boolean
            return Heads.straight(z.ped, UPRIGHT[1]) == true
        end
    end
    local made, prop = pcall(Host.new_worn_prop, spec)
    if not made then
        Host.problem("nothing to wear: " .. tostring(prop))
        loaded = { head = {}, back = {} }
        return false
    end
    Wear.misfits[spec.key] = nil
    if place == "head" then
        Wear.tops[z.ped] = spec.top
    end
    table.insert(worn, { prop = prop, key = spec.key, place = place, ped = z.ped, zombie = z, costume = costume ~= nil, wears = costume, prop_model = spec.models[1], since = Game.now })
    return true
end

-- The game can make a prop long after it was asked for, and then nobody wears it: it hangs in the air. So the places of
-- those that had not come when their owner was done with them are looked at for a while.
local late: { { object: Objects.Object, until_when: number } } = {}
local look_at, looked = 0.0, 0

local function watch_for(w: Worn)
    for _, one in w.prop.asked or {} do
        if type(one.at) == "table" then
            table.insert(late, { object = { model = one.model or w.prop_model, x = one.at[1], y = one.at[2], z = one.at[3], handle = nil, since = Game.now }, until_when = Game.now + LATE })
        end
    end
end

-- Whether somebody else is still waiting for one like it.
local function is_expected(model: string): boolean
    for _, w in worn do
        if w.off_at == nil and w.prop_model == model and not w.prop:is_worn() then
            return true
        end
    end
    return false
end

local function clear_stray(object: Objects.Object)
    if is_expected(object.model) then
        return
    end
    local handle = Objects.find(object, STRAY)
    if handle ~= nil and Game.call("ENTITY::IS_ENTITY_ATTACHED", "h->b", handle) == false then
        Host.log(object.model .. " came when nobody wanted it any more, so it is taken away")
        object.handle = handle
        Objects.remove(object)
        object.handle = nil
    end
end

local function look_for_strays()
    if #late == 0 or Game.now < look_at then
        return
    end
    look_at = Game.now + LOOK_EVERY
    looked = looked % #late + 1
    if Game.now >= late[looked].until_when then
        table.remove(late, looked)
        return
    end
    clear_stray(late[looked].object)
end

type Waiting = { until_when: number, places: { string }, costume: any?, walks: boolean? }
local waiting: { [Zombies.Zombie]: Waiting } = {}

Events.on("started", ask_for_models)

-- Gruesome ones and our own characters never wear any of this. A prop can still be waiting for its model when the zombie
-- gets a body of its own, so this is asked every frame and not only when somebody turns.
local function goes_without(z: Zombies.Zombie): boolean
    return z.gruesome or z.own_body or (z == Zombies.you and not cfg.you_props)
end

local function dress_up(z: Zombies.Zombie)
    if goes_without(z) or Kinds.is_ours(z.ped) then
        return
    elseif z.hidden then
        return -- a gray one, which nothing may give away
    end
    local places = {}
    local yours = if z == Zombies.you then Wear.yours else {}
    if #loaded.head > 0 and not yours.head then
        table.insert(places, "head")
    end
    if #loaded.back > 0 and not yours.back and math.random() * 100 < BACK_PERCENT then
        table.insert(places, "back")
    end
    if #places > 0 then
        waiting[z] = { until_when = Game.now + WAIT_FOR_FIT, places = places }
    end
end
Events.on("turned", dress_up)
Events.on("became", dress_up)

Events.on("no_body", function(z: Zombies.Zombie)
    if Kinds.mini_bosses() then
        return -- it stays rotten until its own body comes
    end
    local costume = if z.kind ~= nil then z.kind.wears else nil
    if costume == nil or not cfg.costumes or goes_without(z) then
        return
    end
    for _, w in worn do
        if w.zombie == z then
            w.zombie = nil
            w.off_at = Game.now
        end
    end
    Wear.tops[z.ped] = nil
    local yours = if z == Zombies.you then Wear.yours else {}
    local places = {}
    for _, place in { "head", "body", "back" } do
        if costume[place] ~= nil and not yours[place] then
            table.insert(places, place)
        end
    end
    waiting[z] = { until_when = Game.now + WAIT_FOR_FIT, places = places, costume = costume }
end)

Events.on("died", function(z)
    waiting[z] = nil
end)
Events.on("removed", function(z)
    waiting[z] = nil
end)

Events.on("ended", function()
    table.clear(waiting)
    table.clear(Wear.tops)
    let_go_of_models()
end)

-- A prop is lined up with the body as if it stood straight. On one that coughs or sways just then it would end up beside
-- the head or off the back, and stay there.
local function leans(w: Worn): boolean
    local waited = Game.now - w.since
    local least = if waited < UPRIGHT_FOR[1] then UPRIGHT[1] elseif waited < UPRIGHT_FOR[2] then UPRIGHT[2] else nil
    if least == nil or w.prop:is_worn() then
        return false
    end
    return Heads.straight(w.ped, least) == false
end

local function has_prop(z: Zombies.Zombie, place: string): Worn?
    for _, w in worn do
        if w.zombie == z and w.place == place then
            return w
        end
    end
    return nil
end

-- You wear nothing of this in a car. A prop is made right where you are and is solid at first, so it made the car spin.
-- What you had on comes back once you are out.
local function take_off_in_cars(): boolean
    local you = Zombies.you
    if you == nil or not Game.exists(you.ped) or not Game.in_vehicle(you.ped) then
        return false
    end
    for _, w in worn do
        if w.zombie == you then
            w.zombie = nil
            w.off_at = Game.now
            local wait: Waiting = waiting[you] or { until_when = 0, places = {}, costume = if w.costume then w.wears else nil, walks = true }
            if table.find(wait.places, w.place) == nil then
                table.insert(wait.places, w.place)
            end
            waiting[you] = wait
        end
    end
    if waiting[you] ~= nil then
        waiting[you].until_when = Game.now + WAIT_FOR_FIT
    end
    return true
end

Events.on("tick", function(dt)
    local driving = take_off_in_cars()
    for z, wait in waiting do
        if goes_without(z) then
            waiting[z] = nil
            continue
        elseif driving and z == Zombies.you then
            continue
        end
        local all_on = true
        for _, place in wait.places do
            local w = has_prop(z, place)
            if w == nil and Game.exists(z.ped) then
                put_on(z, place, wait.costume)
            end
            all_on = all_on and w ~= nil and w.prop:is_worn()
        end
        if all_on or Game.now >= wait.until_when or not Game.exists(z.ped) then
            waiting[z] = nil
        elseif not wait.walks and z ~= Zombies.you and z.still_until - Game.now < 0.5 then
            Zombies.hold(z, math.min(1.0, wait.until_when - Game.now))
        end
    end
    for i = #worn, 1, -1 do
        local w = worn[i]
        local z = w.zombie
        local wanted = if w.costume then cfg.costumes elseif not Colors.props() then false elseif w.place == "head" then cfg.silly_heads else cfg.silly_backs
        wanted = wanted and not (z ~= nil and goes_without(z))
        if not wanted or Wear.misfits[w.key] or not Game.exists(w.ped) then
            if wanted and w.off_at == nil and z ~= nil and Wear.is_refused(w.prop_model) and Game.exists(w.ped) and waiting[z] == nil then
                w.zombie = nil -- something else in its place, while it walks on
                waiting[z] = { until_when = Game.now + WAIT_FOR_FIT, places = { w.place }, costume = w.wears, walks = true }
            end
            w.off_at = math.min(w.off_at or Game.now, Game.now)
        elseif w.off_at == nil then
            if z ~= nil and z.ped ~= w.ped then
                w.off_at = Game.now -- it evolved into a character of its own
            elseif z == nil or (z ~= Zombies.you and table.find(Zombies.list, z) == nil) then
                w.zombie = nil
                w.off_at = Game.now + LINGER
            end
        end
        local off = w.off_at ~= nil and Game.now >= w.off_at :: number
        if not off and Game.exists(w.ped) and w.prop.stage == "zero" and leans(w) then
            continue
        end
        local fine, problem = Host.update_worn_prop(w.prop, dt, not off, if Game.exists(w.ped) then w.ped else Game.NOBODY)
        if not fine then
            Host.problem(w.key .. " broke, so it is left alone: " .. tostring(problem))
            table.remove(worn, i)
            if z ~= nil and waiting[z] ~= nil then
                waiting[z] = nil -- or it would get a new one every frame
            end
        elseif off and Game.now >= w.off_at :: number + TIDY then
            table.remove(worn, i)
            watch_for(w)
        end
    end
    look_for_strays()
end)

Events.on("unload", function()
    for _, w in worn do
        w.prop:remove("unload")
    end
    for _, one in late do
        clear_stray(one.object)
    end
    table.clear(late)
    table.clear(worn)
    let_go_of_models()
end)

return true
end

parts["addons/radio"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: police radio chatter about the outbreak, as text on screen and in a voice of our own.
--
-- To add a line, put it in LINES under the moment it belongs to and run art/make_radio.py, which records
-- it. A line without a recording still shows as text.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/joined_base")("core/settings")
local Survivors = require("@/core/joined_2")("core/survivor_lines")
local Stage = require("@/core/joined_base")("ui/stage")

local REST = 14.0 -- seconds between lines at least
local QUIET = 45.0 -- with nothing new for this long, somebody fills the silence
local STAYS = 6.0 -- seconds a line stays up
local SIZE = 20
local TOP = 202 -- unless a question card is in the way
local WAITS = 10.0 -- a line nobody got round to saying by then is old news

-- Each one is a file name in assets/radio and the words.
local LINES = {
    call = {
        { "call_1", "Report of a man biting people. Caller says he looks unwell." },
        { "call_2", "Caller reports a biting. No, not a dog. Yes, I asked." },
        { "call_3", "Disturbance in progress. Suspect is purple and will not talk." },
        { "call_4", "Got a guy chewing on a jogger. No, the jogger didn't start it." },
        { "call_5", "Her husband's purple, and he bit the mailman. The purple is new." },
    },
    units = {
        { "units_1", "Two units on the way. Bring gloves." },
        { "units_2", "Two units coming. They asked if it's contagious. I said, drive." },
        { "units_3", "We're sending a car. Sir, stop petting him." },
    },
    more = {
        { "more_1", "Sending more officers. Please stop feeding them officers." },
        { "more_2", "Sending everybody we've got. It's Kevin. We're sending Kevin." },
        { "more_3", "Backup's on the way. Try not to get eaten before they park." },
    },
    turned = {
        { "turned_1", "The victim on that last call is now the suspect on this one." },
        { "turned_2", "Do not try to reason with them. We tried. He was bitten." },
        { "turned_3", "Suspects are slow, purple, and very interested in necks." },
        { "turned_4", "The witness can't talk. She's eating the other witness." },
        { "turned_5", "We told him not to hug her. He hugged her. That's two now." },
    },
    evolved = {
        { "evolved_1", "One of them has changed into something. Do not ask me what." },
        { "evolved_2", "We have a big one. I repeat, a big one. Dress accordingly." },
        { "evolved_3", "One of them just got bigger. Nobody's paid enough for bigger." },
        { "evolved_4", "Be advised, we're gonna need a bigger fan." },
    },
    officer = {
        { "officer_1", "Officer down. Correction. Officer up. Officer is biting." },
        { "officer_2", "That officer is no longer on our side. Or any side." },
        { "officer_3", "Officer just bit his partner. To be fair, they never got along." },
        { "officer_4", "Don't salute that officer. He'll keep the hand." },
    },
    quiet = {
        { "quiet_1", "Reminder. Vice Breeze canned air is not safe. Stop opening it." },
        { "quiet_2", "Be advised, they last longer indoors. Get some fresh air." },
        { "quiet_3", "To the caller asking if he can keep one. No." },
        { "quiet_4", "Free canned air isn't a deal. It's a symptom." },
        { "quiet_5", "The mayor says there's no outbreak. He's saying it from a vault." },
    },
    over = {
        { "over_1", "Suspects have all fallen over. Cause of death, air." },
        { "over_2", "Scene is clear. The report will say gas leak." },
        { "over_3", "They're all down. Somebody open a window, and call the janitor." },
        { "over_4", "That's all of them. If anyone asks, it was food poisoning." },
    },
    fading = Survivors.fading,
    late = Survivors.late,
    come = {}, -- that one goes by the place
}
-- When two things happen at once, the later one here is the one worth saying.
local ORDER = { "quiet", "turned", "units", "more", "evolved", "officer", "call", "over", "fading", "late", "come" }
local FADES_FROM = 0.3 -- of a city that falls; until then the quiet moments are as ever
local CUT_IN = 3.0 -- seconds after a line in which the call to survivors may follow

Settings.switch({ tab = "Police", key = "radio_text", label = "Police radio", help = "Radio lines about the outbreak on screen.", default = true })
Settings.switch({ tab = "Police", key = "radio_voice", label = "Radio voice", help = "Says the lines out loud. Needs the police radio on.", default = true })
Settings.number({ tab = "Police", key = "radio_volume", label = "Radio volume", help = "Of the voice.", unit = "%", default = 60, min = 10, max = 200, step = 10, presets = { 30, 60, 100, 150 } })

local OFTEN: { [string]: number } = { ["Rarely"] = 4.0, ["Now and then"] = 2.0, ["Normal"] = 1.0, ["Often"] = 0.6 } -- times REST and QUIET
Settings.choice({ tab = "Police", key = "radio_often", label = "How often the radio talks", help = "In every mode. When a city falls in Take Back Leonida, it talks less and less by itself.", default = "Normal", options = { "Rarely", "Now and then", "Normal", "Often" } })

local cfg = Settings.values
local called = false -- the police know nothing until somebody has died
local waiting: { [string]: number } = {}
local used: { [string]: { [string]: boolean } } = {}
local words = ""
local emergency = false
local until_at = 0.0
local free_at = 0.0
local spoke_at = 0.0
local no_sound = false
local fallen, slowest = 0.0, 0.0 -- how far the city has fallen, and the seconds between two lines when all of it has
local survivors = false -- nobody but them is left to talk to
local place = ""
local left_other = -1.0 -- when you left the other Vice City

-- Longer and longer, the more of the city is gone.
local function pause(seconds: number): number
    local usual = seconds * (OFTEN[cfg.radio_often] or 1)
    return usual + math.max(0, slowest - usual) * fallen
end

local function wants(moment: string)
    if called and not survivors then
        waiting[moment] = Game.now
    end
end

-- Any line for the moment, and none twice until all have had a turn.
local function pick(moment: string): { string }
    local said = used[moment] or {}
    used[moment] = said
    local left = {}
    for _, line in LINES[moment] do
        if not said[line[1]] then
            table.insert(left, line)
        end
    end
    if #left == 0 then
        table.clear(said)
        left = LINES[moment]
    end
    local line = left[math.random(#left)]
    said[line[1]] = true
    return line
end

local function say(moment: string)
    local line = if moment == "come" then Survivors.come[place] else pick(moment)
    if line == nil then
        return
    end
    emergency = moment == "come" or moment == "late"
    words = line[2]
    until_at = Game.now + STAYS
    free_at = Game.now + pause(REST)
    spoke_at = Game.now
    if cfg.radio_voice and not Host.play_sound("@/assets/radio/" .. line[1] .. ".wav", cfg.radio_volume / 100) and not no_sound then
        no_sound = true
        Host.log("the radio voice could not play, so it is text only")
    end
end

Events.on("started", function()
    called = false
    table.clear(waiting)
end)
Events.on("bitten", function()
    if not called then
        called = true
        wants("call")
    end
end)
Events.on("police_sent", function(first)
    wants(if first then "units" else "more")
end)
Events.on("turned", function(z)
    wants(if z.officer then "officer" else "turned")
end)
Events.on("evolved", function()
    wants("evolved")
end)
Events.on("ended", function()
    table.clear(waiting)
    if left_other == Game.now then
        until_at = 0.0
    else
        wants("over")
    end
    called = false
    free_at = math.min(free_at, Game.now + 3.0)
end)

-- From Take Back Leonida, about once a second.
Events.on("city", function(level, gap, no_police)
    if no_police and not survivors then -- whatever the police still had to say
        local call = waiting.come
        table.clear(waiting)
        waiting.come = call
    end
    fallen, slowest, survivors = level, gap, no_police
end)
Events.on("left_other", function()
    left_other = Game.now
end)
Events.on("survivors", function(name)
    place = name
    waiting.come = Game.now
    free_at = math.min(free_at, math.max(Game.now, until_at + CUT_IN))
end)

Events.on("tick", function()
    if not cfg.radio_text or (Outbreak.phase ~= "off" and Outbreak.mode ~= nil and (Outbreak.mode :: any).silent) then
        table.clear(waiting)
        until_at = 0.0
        return
    end
    if (called or until_at > Game.now or next(waiting) ~= nil) and Game.screen_hidden() then
        table.clear(waiting)
        until_at = 0.0
        return
    end
    if Game.now < free_at then
        return
    end
    if Game.now - spoke_at > pause(QUIET) then
        if survivors then
            waiting.late = Game.now
        elseif called then
            wants(if fallen >= FADES_FROM then "fading" else "quiet")
        end
    end
    local best = nil
    for _, moment in ORDER do
        local at = waiting[moment]
        if at ~= nil and Game.now - at > WAITS and moment ~= "come" then
            waiting[moment] = nil
        elseif at ~= nil then
            best = moment
        end
    end
    if best ~= nil then
        waiting[best] = nil
        say(best)
    end
end)

Events.on("draw", function()
    if Game.now >= until_at then
        return
    end
    local title = if emergency then "EMERGENCY RADIO" else "POLICE RADIO"
    local wide = math.max(Host.text_width(words, SIZE), Host.text_width(title, SIZE)) + 28
    local top = Stage.down(math.max(TOP, Stage.card_ends + 12), 54)
    local x = Stage.message(wide + 6, 24)
    Host.box(x, top, wide + 6, 76, Look.INK, 10)
    Host.box(x + 3, top + 3, wide, 70, Look.TEAL, 8)
    Host.text(x + 17, top + 9, title, Look.INK, SIZE)
    Host.text(x + 17, top + 37, words, Look.CREAM, SIZE)
end)

return true
end

parts["addons/friends"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: somebody you have unlocked comes along when a mode starts. They ride with you, spray clean air at
-- zombies that get close, and go down when bitten too often. Lose them and they are back the next time.

local Companion = require("@/core/joined")("core/companion")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/joined_base")("core/settings")
local Unlocks = require("@/core/joined_2")("core/unlocks")

local NOBODY = "Nobody"

Settings.choice({ tab = "Unlocks", key = "friend", label = "Who comes along", help = "From the next start. Not in Escort or when you are the zombie.", default = NOBODY, options = { NOBODY } })
Settings.number({ tab = "Unlocks", key = "friend_bites", label = "Bites they survive", help = "Then they go down, and you have 45 seconds to help them up.", default = 6, min = 1, max = 20, step = 1, presets = { 2, 4, 6, 10 } })

local DOWN_FOR = 45

local by_name: { [string]: Unlocks.Unlock } = {}
local along = false

Unlocks.each(function(unlock, open)
    if unlock.friend ~= nil then
        by_name[unlock.name] = unlock
        Settings.allow("friend", unlock.name, open)
    end
end)

Events.on("started", function()
    local unlock = by_name[Settings.values.friend]
    local mode = Outbreak.mode :: any
    if unlock == nil or mode.alone or table.find(unlock.not_in or {}, mode.name) ~= nil then
        return
    end
    local x, y, z = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if x == nil then
        return
    end
    along = true
    local friend = unlock.friend
    Companion.open({ name = friend.name, stand_ins = friend.stand_ins, says = friend.says, bites = Settings.values.friend_bites, down_for = DOWN_FOR, talks = true }, x, y, z)
    Companion.follow()
end)

local function leave()
    if along then
        along = false
        Companion.close()
    end
end

Events.on("companion_gone", function()
    if along then
        Notices.say(Settings.values.friend .. " has had enough. Back next time")
        leave()
    end
end)
Events.on("companion_down", function()
    if along then
        Notices.warn(string.format("%s is down. Stand next to them within %d seconds", Settings.values.friend, DOWN_FOR))
    end
end)
Events.on("ended", leave)
Events.on("unload", leave)

return true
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
