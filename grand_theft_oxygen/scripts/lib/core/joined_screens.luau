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
local Settings = require("@/core/settings")

local Menu = {}

local bridge = Host.new_menu()
local next_sync = 0.0
local A_FRAME = 6 -- lines put in, or brought up to date, a frame
-- Tabs that are only in our own screen, because VISE takes about 180 lines.
local LEFT_OUT = { Testing = true, ["Which sounds"] = true, ["Test modes"] = true, Powers = true, Colors = true, Presets = true, Cans = true, Limbs = true, Guts = true, Nights = true }
local LEFT_OUT_ITEMS = { phone_app = true, phone_screen = true, phone_real = true, home_door = true, home_reach = true, home_mark = true, home_fade = true, home_weapons = true, home_tips = true, mods_page = true, mut_fog = true, other_held = true, other_near = true, other_quiet = true, other_dark = true, zombie_voices = true, voices_volume = true, heart_volume = true, heart_below = true, bite_volume = true, sound_set = true, sounds_on = true, horde_volume = true, sound_walls = true, breeze = true, breeze_price = true, breeze_bad = true, breeze_guns = true, breeze_goes = true, breeze_look = true, radio_often = true, wounds_no_stop = true, start_healthy = true, karen = true, karen_every = true, karen_crowd = true, karen_draws = true, karen_bites = true, karen_now = true, roam_stakes = true, roam_lose = true, roam_air = true, roam_first = true, roam_zombies = true, roam_clear = true, roam_radius = true, roam_spread = true, roam_clean = true, roam_full = true, guns_drop = true, roam_empties = true, roam_drivers = true, roam_people = true, roam_cars = true, roam_radio = true, roam_haven = true, roam_haven_for = true, roam_keep = true, roam_marks = true, roam_reset = true, goal_words = true, after_win = true, round_win = true, you_win = true, swarm_first = true, swarm_more = true, swarm_every = true, swarm_speed = true, swarm_faster = true, swarm_tougher = true, swarm_ammo = true, swarm_cans = true, zombie_marks = true, god_notice = true, you_reach = true, you_real_skin = true, hospital_bill = true, grab_turns = true, map_colors = true, crowd_bites = true, hold_rest = true, round_bites = true, fan_turn = true, house_with = true, house_planks = true, land = true, land_radius = true, land_air = true, land_fades = true, land_keep = true, land_marks = true, circle_color = true, land_reset = true, you_speed = true, you_drive = true, fan_place = true, fan_up = true, fan_ahead = true, grab_style = true, moves_apart = true, wrestle_seconds = true, grab_close = true, you_skin = true, you_props = true, you_fear = true, you_freeze = true, you_fight = true, people_fear = true, house_way = true, breath_route = true, breath_marks = true, keep_bought = true, bus_sit = true, bus_sit_up = true, bus_sit_in = true, bus_sit_on = true, bus_route = true, bus_seats = true, bus_clear = true, bus_clear_range = true, bus_count = true, bus_words = true, bus_voice = true, chased_saved = true, last_few = true, bodies_go = true, bodies_stay = true, medics = true, get_up = true, profile_kept = true, can_chance = true, health_bars = true, hold_way = true, menu_mouse = true, menu_mouse_speed = true, menu_mouse_flip = true, menu_view = true, struggle_button = true, menu_wheel = true, mini_share = true, mini_unique = true, grab_holds = true, hold_seconds = true, armor_strength = true, adrenaline_seconds = true, round_start = true, price_late = true, struggle_key = true, struggle_presses = true, tackles = true, tackle_rest = true, real_hits = true, blood_spray = true, head_shots = true, head_shots_evolved = true, heads_burst = true, menu_pauses = true, gore_has = true }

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
        page:add_action(key, label, "", item.run)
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
    page:add_action("reset", "Reset all settings", "", Settings.reset)
    for _, item in Settings.items do
        if not LEFT_OUT[item.tab] and not LEFT_OUT_ITEMS[item.key] then
            table.insert(to_add, item)
        end
    end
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

local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Settings = require("@/core/settings")
local View = require("@/core/joined_2")("core/view")

local DEAD_ZONE = 0.02
local STICK_REST = 0.15 -- a pad that lies on the table can read a little
local FAR = 60 -- most units one frame may move it at speed 5
local PER_UNIT = 26 -- units on a screen 1080 high, for a full push at 60 frames a second and speed 5
local PER_RADIAN = 800 -- units for a turn of the camera itself, at speed 5
local FURTHEST = 300 -- units one frame may move it that way at speed 5
local HIDES_AFTER = 5.0 -- seconds without moving or clicking
local WAKES = 0.01 -- radians the camera has to turn before a hidden pointer comes back: it can drift by itself, by less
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
    if dx == 0 and dy == 0 then -- else the camera turned because of the same push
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

local Game = require("@/core/game")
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
end

-- Where you are on the screen, and how far from the camera. The clouds are drawn over the picture, so what is behind
-- you has to be left out here.
local you: { x: number, y: number, high: number, wide: number, away: number }? = nil
local cx, cy, cz = nil :: number?, 0.0, 0.0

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

local function show(x: number, y: number, z: number, wide: number, color: { number }, width: number, from: any)
    local sx, sy = Game.on_screen(x, y, z)
    local _, above = Game.on_screen(x, y, z + 0.5)
    if sx ~= nil and above ~= 0 then
        local metre = math.abs(sy - above) * 2 * 1080
        local size = math.min(math.max(metre * wide, if from ~= nil then SMALLEST_BREATH else SMALLEST), LARGEST)
        local clear = clear_of_you(sx * width, sy * 1080, size, x, y, z)
        if from ~= nil and clear > 0 then
            clear *= clear_of_face(from, sx * width, sy * 1080, size, width)
        end
        if clear > 0.02 then
            color[4] *= clear
            table.insert(shown, { x = sx * width, y = sy * 1080, size = size, high = size, color = color, picture = if from ~= nil then "breath" else "puff" })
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
        table.insert(shown, { x = sx * width, y = sy * 1080, size = size * EDGE, high = size * EDGE * flat, color = { d.edge[1], d.edge[2], d.edge[3], seen }, picture = picture })
    end
    table.insert(shown, { x = sx * width, y = sy * 1080, size = size, high = size * flat, color = { d.color[1], d.color[2], d.color[3], seen }, picture = picture })
end

-- Works out where each one is on the screen. Once a frame.
function Puffs.tick()
    table.clear(shown)
    frame += 1
    if kit == nil or (#puffs == 0 and #glows == 0 and #drops == 0) then
        return
    end
    local width = kit.draw.width()
    find_you(width)
    for i = #drops, 1, -1 do
        if Game.now - drops[i].born >= drops[i].life then
            table.remove(drops, i)
        end
    end
    for _, d in drops do
        show_drop(d, Game.now - d.born, width)
    end
    for _, g in glows do
        show(g.x, g.y, g.z, g.size, { g.color[1], g.color[2], g.color[3], g.thick }, width)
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
        local color = { p.color[1], p.color[2], p.color[3], p.thick * there }
        show(p.x + p.vx * lived, p.y + p.vy * lived, p.z + p.vz * lived, p.size * grown, color, width, p.from)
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

local UI = Host.screens

local X, Y, W = 60, 70, 760
local ROW_H = 56
local TABS_H = 52
local LEFT, RIGHT = X + 34, X + W - 34

type Offer = {
    title: string,
    items: { any },
    fresh: boolean?, -- always opens on the first line
    points: (() -> number)?, -- leave it out where nothing costs points
    price: (any) -> number | string,
    buy: (any) -> string, -- returns what is said about it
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
    if offer == nil or input.pressed("back") then
        return false
    elseif input.pressed("up") then
        selected = (selected - 2) % #items + 1
        said = ""
    elseif input.pressed("down") then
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

local function words(text: string, x: number, y: number, size: number, color: { number }, more: any?)
    local options = more or {}
    options.size, options.face, options.color = size, options.face or "heavy", color
    UI.draw.text(text, x, y, options)
end

function screen:draw(on_top: boolean)
    if offer == nil then
        return
    end
    local draw = UI.draw
    local rows = Y + (if #groups > 1 then 118 + TABS_H else 118)
    local bottom = rows + #items * ROW_H
    draw.rect(X, Y, W, bottom - Y + 176, Look.INK)
    draw.rect(X + 8, Y + 8, W - 16, 96, Look.RAINCOAT)
    draw.rect(X + 8, Y + 110, W - 16, bottom - Y + 58, Look.CREAM)
    words(offer.title, LEFT, Y + 32, 44, Look.INK)
    local points = if offer.points ~= nil then offer.points() else math.huge
    if offer.points ~= nil then
        words(string.format("%d points", points), RIGHT, Y + 38, 32, Look.INK, { align = "right" })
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
    words(if said ~= "" then said else items[selected].help, LEFT, bottom + 14, 25, if said ~= "" then Look.BLUE else Look.INK, { face = "plain", wrap = RIGHT - LEFT })
    if on_top then
        words(UI.input.name("accept") .. (if offer.points ~= nil then "  buy" else "  pick"), LEFT, bottom + 128, 22, Look.CREAM)
        if #groups > 1 then
            words(UI.input.name("tab_left") .. " / " .. UI.input.name("tab_right") .. "  pages", (LEFT + RIGHT) / 2, bottom + 128, 22, Look.CREAM, { align = "center" })
        end
        words(UI.input.name("back") .. "  close", RIGHT, bottom + 128, 22, Look.CREAM, { align = "right" })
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

local Game = require("@/core/game")
local Host = require("@/host")
local Settings = require("@/core/settings")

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
local OTHERS = { "boing", "glug", "gust", "heartbeat", "horn", "karen_snooty", "splash", "stomp", "tumble", "vacuum", "water_burst", "whistle" }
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

return function(name: string): any
    local part = made[name]
    if part == nil then
        part = parts[name]()
        made[name] = part
    end
    return part
end
