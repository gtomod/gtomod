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
