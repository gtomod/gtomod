-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A pointer for the settings. Nothing tells a script where the mouse is, only how far the camera would turn or did
-- turn, so that moves a pointer of our own. pause.luau and view.luau keep the camera itself still. When neither says
-- how the mouse moves, there is no pointer and the keys do everything.

local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/ui/look")
local Settings = require("@/core/settings")
local View = require("@/core/joined")("view")

local DEAD_ZONE = 0.02
local STICK_REST = 0.15 -- a pad that lies on the table can read a little
local FAR = 60 -- most units one frame may move it at speed 5
local PER_UNIT = 26 -- units on a screen 1080 high, for a full push at 60 frames a second and speed 5
local PER_RADIAN = 800 -- units for a turn of the camera itself, at speed 5
local FURTHEST = 300 -- units one frame may move it that way at speed 5
local HIDES_AFTER = 5.0 -- seconds without moving or clicking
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
