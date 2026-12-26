-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Photo mode: the world all but stops and you fly a camera around it. Everything on the screen goes away, and there
-- are frames to put around the picture. Take it with your usual screenshot key.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Settings = require("@/core/settings")
local Stage = require("@/ui/stage")

local SLOWEST = 0.05 -- how fast time goes; the game locks up at 0
local AGAIN_EVERY = 1.0 -- seconds; the game's own menus put time back
local CAMERA = Host.hash("DEFAULT_SCRIPTED_CAMERA")
local ORDER = 2 -- of the turns; the game's own camera uses the same
local HUD = "0xE51744387071BD00" -- shows or hides the game's own HUD
local FASTER = 4.0 -- with the fast key held
local TURN = 1.3 -- radians a second
local ZOOM = 30.0 -- degrees a second
local WIDEST, TIGHTEST = 100.0, 12.0
local STEEPEST = 1.5
local FURTHEST = 60.0 -- metres from you; further off the game leaves the world out
local HINTS_FOR = 8.0
local DEAD_ZONE = 0.15

local FRAMES = { "None", "Postcard", "Vice Breeze ad", "Wide screen", "Body camera" }

local want = false -- open it on the next frame

Settings.action({
    tab = "Photo",
    key = "photo",
    label = "Take a photo",
    help = "Stops the world and lets you fly around it. Works with and without zombies.",
    run = function()
        want = true
    end,
    closes = true,
})
Settings.choice({ tab = "Photo", key = "photo_frame", label = "Frame", help = "Goofy: a postcard and an ad. Realistic: wide screen and a body camera. You can also change it while you look around.", default = FRAMES[1], options = FRAMES })
Settings.number({ tab = "Photo", key = "photo_speed", label = "Camera speed", help = "", unit = " m/s", default = 4, min = 1, max = 20, step = 1, presets = { 2, 4, 8, 16 } })
-- F5 to F10 belong to the runners (F7 turns on their own first-person view), and Insert opens the VISE Menu.
-- Delete was ours until version 89, and is the menu key of Enhanced Gore. F3 is one of Kerosene. Who opens our panel with
-- Page Down keeps that. VISE's menu pages with it, and we can't tell when that menu is open: so it takes a longer press.
Settings.choice({ tab = "Keys", key = "photo_key", label = "Photo mode", help = "Hold it for a moment to open, and press it to close.", default = if Host.load("panel_key") == "PAGEDOWN" then "NUMPAD0" else "PAGEDOWN", was = "DELETE", options = { "PAGEDOWN", "DELETE", "F3", "NUMPAD0", "NUMPAD5" } })

local cfg = Settings.values
local kit = Host.screens

-- Seconds that its key is held to open it, and after that in which it does not close it: that is still the same press.
local Photo = { hold = 0.4, rests = 0.3 }

local camera: number? = nil
local you = ""
local x, y, z = 0.0, 0.0, 0.0
local home_x, home_y, home_z = 0.0, 0.0, 0.0
local pitch, heading, view = 0.0, 0.0, 50.0
local last, opened, again_at, since = 0.0, 0.0, 0.0, 0.0
local hints = true
local held_since: number? = nil -- nil: not held, or it has done its work
local let_go = true

function Photo.on(): boolean
    return camera ~= nil
end

local function note(what: string)
    Host.log("photo: " .. what)
end

local function hide(everything: boolean)
    Stage.clear = everything
    Game.call(HUD, "b->", not everything)
    Game.call("MAP::_SET_SHOW_MINIMAP_OVERRIDE", "b->", not everything)
end

local function open(by_key: boolean)
    you = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local now = Host.seconds()
    if not Game.exists(you) or Game.dead(you) or now == nil then
        Notices.say("No photos right now")
        return
    end
    local cx, cy, cz = Game.call("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
    local rx, _, rz = Game.call("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", ORDER)
    local px, py, pz = Game.position(you)
    if cx == nil or rx == nil or px == nil then
        Notices.say("No photos right now")
        return
    end
    view = math.clamp(Game.call("CAMERA::GET_GAMEPLAY_CAM_FOV", "->f32") or 50, TIGHTEST, WIDEST)
    local made = Game.call("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32", CAMERA, cx, cy, cz, rx, 0, rz, view, true, ORDER)
    if type(made) ~= "number" or made == 0 then
        Notices.say("The camera does not work here")
        return
    end
    camera = made
    x, y, z, pitch, heading = cx, cy, cz, rx, rz
    home_x, home_y, home_z = px, py, pz
    last, opened, again_at, since, hints = now, now, now, now, true
    Game.call("CAMERA::SET_CAM_ACTIVE", "i32,b->", made, true)
    Game.call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
    Game.call("PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", 0, 0, 0)
    hide(true)
    note("opened with " .. (if by_key then cfg.photo_key else "the button"))
end

local function close()
    local made = camera
    if made == nil then
        return
    end
    camera = nil
    Game.call("MISC::SET_TIME_SCALE", "f32->", 1.0)
    Game.call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
    if Game.call("CAMERA::DOES_CAM_EXIST", "i32->b", made) == true then
        Game.call("CAMERA::SET_CAM_ACTIVE", "i32,b->", made, false)
        Game.call("CAMERA::DESTROY_CAM", "i32,b->", made, false)
    end
    Game.call("PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", 0, 1, 0)
    hide(false)
    note("closed")
end

-- From -1 to 1, from two keys, a stick, or both.
local function push(back: string, forward: string, stick: string?): number
    local by = (if Host.key_held(forward) then 1 else 0) - (if Host.key_held(back) then 1 else 0)
    if stick ~= nil then
        local tilt = Host.stick(stick)
        by += if math.abs(tilt) > DEAD_ZONE then tilt else 0
    end
    return math.clamp(by, -1, 1)
end

local function fly(step: number)
    -- Not the arrows, which also move about on the phone.
    heading -= push("J", "L", "RX") * TURN * step
    pitch = math.clamp(pitch + push("K", "I", "RY") * TURN * step, -STEEPEST, STEEPEST)
    view = math.clamp(view - math.clamp(push("X", "Z") + Host.stick("RT") - Host.stick("LT"), -1, 1) * ZOOM * step, TIGHTEST, WIDEST)
    local ahead, aside = push("S", "W", "LY"), push("A", "D", "LX")
    local up = math.clamp(push("Q", "E") + (if Host.button_held("RB") then 1 else 0) - (if Host.button_held("LB") then 1 else 0), -1, 1)
    local far = cfg.photo_speed * step * (if Host.key_held("SHIFT") or Host.button_held("LS") then FASTER else 1)
    local fx, fy, fz = -math.sin(heading) * math.cos(pitch), math.cos(heading) * math.cos(pitch), math.sin(pitch)
    local nx = x + (fx * ahead + math.cos(heading) * aside) * far
    local ny = y + (fy * ahead + math.sin(heading) * aside) * far
    local nz = z + (fz * ahead + up) * far
    if Game.distance(nx, ny, nz, home_x, home_y, home_z) <= FURTHEST then
        x, y, z = nx, ny, nz
    end
end

-- Every frame while it is off: the button and the key.
function Photo.listen()
    local by_key = false
    if not Host.key_held(cfg.photo_key) then
        held_since, let_go = nil, true
    elseif let_go then
        local now = Host.seconds() or 0
        held_since = held_since or now
        if now - held_since :: number >= Photo.hold then
            by_key, let_go, held_since = true, false, nil
        end
    end
    if want or by_key then
        want = false
        open(by_key)
    end
end

-- Every frame while it is on.
function Photo.tick()
    local now = Host.seconds() or last
    local step = math.clamp(now - last, 0, 0.1)
    last = now
    local by_key = Host.key_pressed(cfg.photo_key) and let_go and now - since >= Photo.rests
    if not Host.key_held(cfg.photo_key) then
        let_go = true
    end
    if by_key or Host.key_pressed("BACKSPACE") or Host.button_pressed("B") or not Game.exists(you) or Game.dead(you) or Game.call("CAMERA::DOES_CAM_EXIST", "i32->b", camera) ~= true then
        close()
        let_go = not by_key -- a key that is still down does not open it again
        return
    end
    if now >= again_at then
        again_at = now + AGAIN_EVERY
        Game.call("MISC::SET_TIME_SCALE", "f32->", SLOWEST)
    end
    if Host.key_pressed("F") or Host.button_pressed("X") then
        Settings.set("photo_frame", FRAMES[(table.find(FRAMES, cfg.photo_frame) or 1) % #FRAMES + 1])
    end
    if Host.key_pressed("H") or Host.button_pressed("Y") then
        hints = not hints
        opened = now
    end
    fly(step)
    Game.call("CAMERA::SET_CAM_COORD", "i32,v3,b->", camera, x, y, z, false)
    Game.call("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", camera, pitch, 0, heading, ORDER, false)
    Game.call("CAMERA::SET_CAM_FOV", "i32,f32->", camera, view)
    Events.fire("frozen", now)
end

-- The frames ---------------------------------------------------------------------------------------

local function words(text: string, px: number, py: number, size: number, color: { number }, align: string?, face: string?)
    kit.draw.text(text, px, py, { size = size, face = face or "heavy", color = color, align = align })
end

local function border(width: number, thick: number, bottom: number, color: { number })
    kit.draw.rect(0, 0, width, thick, color)
    kit.draw.rect(0, 1080 - bottom, width, bottom, color)
    kit.draw.rect(0, thick, thick, 1080 - thick - bottom, color)
    kit.draw.rect(width - thick, thick, thick, 1080 - thick - bottom, color)
end

local draw_frame: { [string]: (number) -> () } = {
    Postcard = function(width)
        border(width, 36, 150, Look.CREAM)
        words("GREETINGS FROM LEONIDA", 64, 948, 54, Look.RED)
        words("Wish you could breathe here", 66, 1012, 32, Look.INK, nil, "bold")
        words("GRAND THEFT OXYGEN", width - 64, 966, 40, Look.INK, "right")
    end,
    ["Vice Breeze ad"] = function(width)
        border(width, 24, 170, Look.TEAL)
        kit.draw.rect(0, 910, width, 10, Look.YELLOW)
        words("VICE BREEZE", 56, 934, 72, Look.CREAM)
        words("Air so fresh, you will never need another breath", 58, 1018, 32, Look.YELLOW, nil, "bold")
        words("Side effects may include biting", width - 56, 1022, 24, Look.CREAM, "right", "plain")
    end,
    ["Wide screen"] = function(width)
        local bar = math.max(0, (1080 - width / 2.39) / 2)
        kit.draw.rect(0, 0, width, bar, { 0, 0, 0 })
        kit.draw.rect(0, 1080 - bar, width, bar, { 0, 0, 0 })
    end,
    ["Body camera"] = function(width)
        local now = Host.clock() or 0
        words("VCPD BODY CAMERA 07", width - 48, 40, 30, Look.CREAM, "right")
        words(string.upper(Host.date(now)) .. string.format("  %02d:%02d:%02d Z", now % 86400 // 3600, now % 3600 // 60, now % 60), width - 48, 76, 30, Look.CREAM, "right")
        kit.draw.rect(48, 48, 22, 22, Look.RED)
        words("REC", 82, 40, 32, Look.CREAM)
    end,
}

if kit ~= nil then
    kit.hud(function()
        if camera == nil then
            return
        end
        local frame = draw_frame[cfg.photo_frame]
        if frame ~= nil then
            frame(kit.draw.width())
        end
        if hints and last - opened < HINTS_FOR then
            local middle = kit.draw.width() / 2
            kit.draw.rect(middle - 560, 60, 1120, 84, Look.INK)
            words("WASD and Q E move, I J K L look, Z X zoom, Shift is faster", middle, 68, 26, Look.CREAM, "center", "bold")
            words("F frame,  H hides this,  " .. cfg.photo_key .. " leaves", middle, 104, 26, Look.YELLOW, "center", "bold")
        end
    end)
end

Events.on("unload", close)

return Photo
