-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The game waits while the settings are open: its time all but stops, you do not act on what you press, and our own
-- clock stands still too. Whatever closes the settings, or stops them, puts it all back.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Settings = require("@/core/settings")
local View = require("@/core/view")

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
