-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The grab: a zombie lunges, gets hold of someone, they wrestle for a moment, and it bites them in the neck. It ends
-- early if either of them dies, if the zombie is hurt or falls over, or if they get apart.
--
-- There are four ways. "The game's own" uses wrestling moves the game has, see moves.luau. The others are ours: they move
-- the two bodies, point their arms and heads, and bend their backs, face to face, from behind, or with both arms straight
-- out. Where the game's own cannot be done, it is face to face.
--
-- When it has you, you cannot walk off: you are kept in place and the zombie stays on you. The game ignores a slower
-- walk and a speed of 0 for the player, so there are two other ways, and when you still move the next one is tried.
-- Mash a key to shove it off, or shoot or hit it. Every hold ends by itself by the time set for it, whatever happens.

local Bones = require("@/core/joined")("core/bones")
local Host = require("@/host")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Moves = require("@/core/joined_screens")("core/moves")
local Notices = require("@/ui/notices")
local OwnPrompt = require("@/core/joined_rare")("core/own_prompt")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Throws = require("@/core/joined_2")("core/throws")

local BITE_LASTS = 2.0 -- seconds for one bite, the lunge included
local TEETH_AT = 1.0 -- when in that time the teeth land
local CLOSE = 0.7 -- metres between them while it holds on
local LUNGE = 4.0 -- metres a second
local BREAK_AT = 2.5 -- metres apart at which it has lost its grip
local GIVE = 0.8 -- metres somebody may still get away while it leaps at them
local PLAYER_BREAK_AT = 4.0 -- the same as BREAK_AT for you: it comes along when you still manage to move
local HOLD_TEETH = { 0.27, 0.7 } -- when it bites, as parts of the time it holds you
local PINNED = 2.0 -- the same for when it has knocked you down
local PINNED_TEETH = { 0.65 }
local DOWN_FOR = 3000 -- ms somebody lies there whom it takes down
local SHOVE, SHOVE_UP = 3.5, 1.0 -- metres a second it goes backward when you break free
-- You do not do these while held. You can still aim, shoot and hit.
local NOT_WHILE_HELD = { "JUMP", "SPRINT", "ENTER", "COVER" }
local FIGHTING = { "ATTACK", "ATTACK2", "AIM", "RELOAD", "MELEE_ATTACK", "MELEE_ATTACK_LIGHT", "MELEE_ATTACK_HEAVY", "MELEE_BLOCK", "MELEE_GRAPPLE", "DUCK" } -- with the game's own moves
local WALKING = { "MOVE_LR", "MOVE_UD" }
local USUAL_PRESSES = 6 -- the default of that setting; a harder difficulty has more, and holds you longer even with one press
local TELL_TIMES = 2 -- how often an outbreak explains how to get away
local HEAD_UP = 0.6 -- metres from the middle of somebody standing up to the head bone, as the game told it
local CROUCHES, LOWEST = 0.2, 0.7 -- metres lower than that: from here on it is a crouch, and this counts at most
local STOOPS, STOOPS_BACK = 80, 0.35 -- degrees and metres, for every metre lower
local SHOULDER = 0.18 -- metres to each side of the middle of the body
local SHOULDER_UP = 0.38
local NECK_UP = 0.55
local TUG = 0.09 -- radians it wrenches from side to side once its teeth are in
local TUGS = 3.0 -- times a second
local IK_HEAD, IK_LEFT_ARM, IK_RIGHT_ARM = 1, 3, 4

local WRESTLE, BEHIND, ARMS_OUT, MIX = "Wrestle", "From behind", "Arms out", "Mix of both"
local REAL = Moves.STYLE
local LEAPS_FOR = 1.5 -- seconds it has to get to them
local NO_BLOOD = { None = true, Cartoony = true } -- picks of "Blood" that do without
local HOLDS_ON = 0.5 -- seconds it holds on at least before that one bites
local BETWEEN = { [WRESTLE] = 0.62, [BEHIND] = 0.52 } -- metres from one body to the other
local CLOSER = 0.18 -- metres less with "Hold them closer"
local PULLS_BACK = 35 -- how many of a hundred turn someone round who saw them coming
local SPUN_IN = 0.35 -- seconds that takes
local HAS_THEM = 1.0 -- metres; from here on they move as one
local SWING, SWING_BEHIND = 0.4, 0.2 -- radians they turn to and fro
local ROCK = 0.12 -- metres they push each other back and forth
local DRAGS = 0.3 -- metres a second that one from behind drags them backwards
local STIFF, FASTEST = 6.0, 1.8 -- how hard they are moved to where they should be, and metres a second at most
local ENOUGH = 0.015 -- metres off at which nobody is moved
local BEND_EVERY, BEND_LASTS_MS = 0.1, 400
local OWN_EYES = 0.6 -- metres from the middle of the player to the picture, in first person
local ROOM = 0.34 -- metres: a head closer to the picture than this has its hair or its inside in it
local ROOM_GOOD = 0.42 -- from here on it comes back
local AWAY_BACK, AWAY_ASIDE = 28, 25 -- degrees at most that it leans back and tips its neck out of the way
local AWAY_IN = 0.25 -- seconds until it is all the way out
local AWAY_EVERY = 0.05
local AWAY_LOGGED = 12
local ENOUGH_FAILED = 20 -- tries without a single one that works
local BEHIND_FROM = -0.35 -- how far round the back counts as behind: the cosine of the angle
local FACING_FROM = 0.4 -- the same for you, below which you are turned to face it

export type Grab = {
    ped: string, -- the zombie
    target: string,
    player: boolean, -- it is holding you
    since: number,
    bites: number, -- how many it takes
    bitten: number,
    teeth: number, -- how many of them have landed
    health: number, -- the zombie's, to notice when someone hurts it
    stubborn: boolean, -- being hurt does not make it let go
    pinned: boolean, -- you are on the ground under it
    style: string,
    close: boolean,
    extra: number, -- seconds of wrestling before the first bite
    turned: boolean, -- it has their back already
    faced: boolean?, -- you have been turned round to it
    from: number, -- metres apart when it began
    side: number, -- 1 or -1: which way round they swing, and which side of the neck it goes for
    clinch: { x: number, y: number, dx: number, dy: number, at: number }?, -- where the two came together
    bend_at: number,
    away: number, -- in first person: how far it leans out of your eyes, 0 to 1
    away_at: number,
    away_side: number, -- 1 to its right, -1 to its left
    nearest: number, -- metres its head has been from the picture
    presses: number, -- how often you have pressed the key to get away
    x: number, -- where you were when it got you
    y: number,
    head: number, -- the number of the target's head bone, -1 when there is none
    base: number, -- the middle of the target's body if it stood, reckoned from its head
    low: number, -- metres the target is lower than the zombie, because it crouches
    spot: { x: number, y: number, z: number, at: number, slips: number }?, -- where you are kept, and since when
    yours: boolean, -- you are the zombie
    survives: boolean, -- the target gets away in the end, as you do
    moves: Moves.Pair?, -- the game's own moves, while they play
    freed: boolean?, -- it is on its way off you: true because you mashed, false because it has had enough
    brief: Brief?,
    on_teeth: () -> (),
    on_done: () -> (),
}

-- A short hold of you with nothing to press, for core/infection.luau. It ends in a bite, or you get away.
-- `on_free` runs as you push it off, `on_broken` when something else ended the hold: true when it was hurt or fell.
export type Brief = { bites: boolean, seconds: number, on_free: () -> (), on_broken: ((boolean) -> ())? }

-- How you are kept in place.
local AUTO, BACK, CONTROLS = "Automatic", "Put back", "No controls"
local WAYS = { BACK, CONTROLS }
local SLIPS = 0.35 -- metres you may move before a way counts as useless
local SLIPS_IN_A_ROW = 5 -- frames of that; one alone may be a blow or a fall
local FALLING = -1.5 -- metres a second; nobody is stopped in mid-air
local LOST_AFTER = 0.5 -- seconds without a sign of the hold, after which everything is given back
local way = 1 -- which of WAYS Automatic has got to; it starts over with every start of the mod
local took_control = false
local pinned_at = 0.0

local cfg = Rules.values -- zombies.luau adds the other settings, next to the biting ones
Settings.choice({ tab = "Keys", key = "struggle_key", label = "Shove it off", help = "Press this when a zombie has you.", default = "SPACE", options = { "SPACE", "E", "F", "G", "X", "B" } })
Settings.switch({ tab = "Grabs", key = "grab_holds", label = "They hold you in place", help = "Off lets you walk while one has you. It still hangs on and bites.", default = true })
Settings.choice({ tab = "Grabs", key = "hold_way", label = "How they hold you", help = "Automatic uses No controls, which stops shooting too, only when Put back fails.", default = AUTO, options = { AUTO, BACK, CONTROLS } })
Settings.number({ tab = "Grabs", key = "hold_seconds", label = "They hold you for", help = "It bites twice in that time, for half the damage each.", unit = " s", default = 3, min = 1, max = 8, step = 1, presets = { 2, 3, 4, 6 } })
Settings.number({ tab = "Grabs", key = "hold_rest", label = "Rest between holds", help = "How long nothing can grab you after one let go. Shorter in later rounds.", unit = " s", default = 4, min = 1, max = 15, step = 1, presets = { 2, 4, 6, 10 } })
Settings.choice({ tab = "Keys", key = "struggle_button", label = "Shove it off, controller", help = "The same on a controller, with its PlayStation and Xbox name.", default = "Circle / B", options = { "Circle / B", "Cross / A", "Square / X", "Triangle / Y" } })
Settings.number({ tab = "Grabs", key = "struggle_presses", label = "Presses to break free", help = "For mashing. With one press, more of them make you wait longer.", default = 6, min = 1, max = 20, step = 1, presets = { 3, 6, 8, 12 } })

Settings.choice({ tab = "Grabs", key = "struggle_way", label = "How you break free", help = "One press of the button, or mash it as before.", default = "One press", options = { "One press", "Mash" } })
Settings.number({ tab = "Grabs", key = "struggle_wait", label = "It holds on at least", help = "With one press. Pressing sooner counts, but it lets go after this.", unit = " s", default = 0.5, min = 0, max = 3, step = 0.1, presets = { 0, 0.5, 1, 2 } })
Settings.choice({ tab = "Grabs", key = "grab_style", label = "How they grab", help = "The game's own wrestling moves, or ours: face to face, from behind, or arms out. Compare them in Testing.", default = REAL, was = WRESTLE, options = { REAL, WRESTLE, MIX, BEHIND, ARMS_OUT } })
Settings.switch({ tab = "Grabs", key = "grab_turns", label = "They turn you round", help = "When one gets you from behind, you end up face to face. The game's own moves always do that.", default = true })
Settings.number({ tab = "Grabs", key = "wrestle_seconds", label = "Wrestle before the bite", help = "How long their victims can struggle, and you can still save them.", unit = " s", default = 1, min = 0, max = 5, step = 0.5, presets = { 0, 1, 2, 3 } })
Settings.switch({ tab = "Grabs", key = "grab_close", label = "Hold them closer", help = "Chest to chest. Off leaves a little room between the two.", default = true, was = false })
Settings.switch({ tab = "Grabs", key = "grab_away", label = "Faces out of your eyes", help = "In first person: a head that would cover your view leans away.", default = true })

local Grab = {}
Grab.styles = { REAL, WRESTLE, BEHIND, ARMS_OUT }
Grab.slippery = false -- true while nothing can hold you

local grabs: { Grab } = {}
local held: { [string]: boolean } = {}
local holding: { [string]: boolean } = {}
local player_free_at = 0.0

local told = 0
local logged = false
local no_bend, failed = false, 0
local aways = 0

-- True while a zombie has hold of this ped.
function Grab.is_held(ped: string): boolean
    return held[ped] == true
end

-- True while this zombie has hold of someone.
function Grab.is_holding(ped: string): boolean
    return holding[ped] == true
end

function Grab.can_hold(target: string, player: string): boolean
    return not held[target] and not holding[target] and (target ~= player or (Game.now >= player_free_at and not Grab.slippery))
end

-- The air took some of its health. Nobody hurt it, so it does not let go.
function Grab.withered(ped: string, health: number)
    for _, g in grabs do
        if g.ped == ped then
            g.health = math.min(g.health, health)
        end
    end
end

-- Whether one press is enough to get away.
function Grab.one_press(): boolean
    return cfg.struggle_way == "One press"
end

-- For the sign on the screen: how far you are with breaking free, from 0 to 1, and the zombie that has you.
-- Nothing when no zombie has you.
function Grab.on_you(): (number?, string?)
    for _, g in grabs do
        if g.player and g.freed == nil then
            return if Grab.one_press() then 0 else math.min(1, g.presses / cfg.struggle_presses), g.ped
        end
    end
    return nil, nil
end

-- Whether the one that has you holds you only for a moment, with nothing to press.
function Grab.is_brief(): boolean
    for _, g in grabs do
        if g.player and g.brief ~= nil then
            return true
        end
    end
    return false
end

local function health_of(ped: string): number
    local health = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    return if type(health) == "number" then health else 0
end

-- What to do to get away, in words. The game doesn't say which of the two you hold, so it names both.
function Grab.how(): string
    local button = cfg.struggle_button
    if Host.has_playstation_pad() then
        button = string.match(button, "^%a+") or button
    end
    return (if Grab.one_press() then "Press " else "Mash ") .. cfg.struggle_key .. " or " .. button
end

-- True when `ped` is at the back of `target`.
local function at_the_back(ped: string, target: string, from: number): boolean
    local x, y = Game.position(ped)
    local tx, ty = Game.position(target)
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", target)
    if x == nil or tx == nil or type(heading) ~= "number" then
        return false
    end
    local dx, dy = x - tx, y - ty
    return (dx * -math.sin(heading) + dy * math.cos(heading)) / math.max(math.sqrt(dx * dx + dy * dy), 0.01) < from
end

-- "From behind" is only for those it comes at from there. You are not turned for it, so from the front it always wrestles you.
local function pick_style(back: boolean, player: boolean): string
    if cfg.grab_style == REAL then
        return if Moves.ready() then REAL else WRESTLE
    elseif cfg.grab_style == ARMS_OUT or cfg.grab_style == WRESTLE then
        return cfg.grab_style
    elseif back or (not player and (cfg.grab_style == BEHIND or math.random() * 100 < PULLS_BACK)) then
        return BEHIND
    end
    return WRESTLE
end

-- `on_teeth` runs as each bite lands, `on_done` once it has had all its bites.
-- A `stubborn` one hangs on while it is being hurt. `pinned` is for when it has knocked you down. `how` picks one of
-- Grab.styles in place of the setting, and `close` does the same for "Hold them closer". `survives` is for somebody who
-- only takes a bite and goes on.
function Grab.start(ped: string, target: string, player: boolean, bites: number, on_teeth: () -> (), on_done: () -> (), stubborn: boolean?, pinned: boolean?, how: string?, close: boolean?, survives: boolean?, brief: Brief?)
    if not logged then
        logged = true
        Host.log("first grab") -- the last line in the log if the game does not like any of this
    end
    local back = at_the_back(ped, target, BEHIND_FROM)
    local style = how or (if pinned then ARMS_OUT else pick_style(back, player))
    if style == REAL and not Moves.ready() then
        style = WRESTLE
    end
    local extra = if player or style == ARMS_OUT then 0 else cfg.wrestle_seconds
    local lasts = if player then (if pinned then PINNED else cfg.hold_seconds) else BITE_LASTS * bites + extra
    local ms = math.floor((lasts + 0.5) * 1000)
    local x, y = Game.position(target)
    local zx, zy = Game.position(ped)
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, ms)
    if player then
        if told < TELL_TIMES and brief == nil then
            told += 1
            Notices.say(Grab.how() .. " to shove a zombie off" .. (if style == REAL then "" else ", or shoot it"))
        end
    else
        Game.borrow(target)
        Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", target, true)
        if Game.is_settled(target) then
            Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", target, false, false)
        end
        Game.call("TASK::TASK_STAND_STILL", "h,i32->", target, ms)
    end
    held[target] = true
    holding[ped] = true
    table.insert(grabs, {
        ped = ped,
        target = target,
        player = player,
        since = Game.now,
        bites = bites,
        bitten = 0,
        teeth = 0,
        health = health_of(ped),
        stubborn = stubborn == true,
        pinned = pinned == true,
        style = style,
        close = if close ~= nil then close else cfg.grab_close,
        extra = extra,
        turned = if player then at_the_back(ped, target, FACING_FROM) else back,
        from = if x ~= nil and zx ~= nil then Game.distance(x, y, 0, zx, zy, 0) else 0,
        side = if math.random() < 0.5 then 1 else -1,
        clinch = nil,
        bend_at = 0,
        away = 0,
        away_at = 0,
        away_side = 1,
        nearest = math.huge,
        head = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", target, Host.signed_hash("SKEL_Head")) or -1,
        base = 0,
        low = 0,
        presses = 0,
        yours = not player and ped == Game.call("PLAYER::PLAYER_PED_ID", "->h"),
        survives = player or survives == true,
        moves = nil,
        freed = nil,
        x = x or 0,
        y = y or 0,
        brief = brief,
        on_teeth = on_teeth,
        on_done = on_done,
    })
end

-- Undoes whatever keeps you in place. Harmless when nothing does.
local function give_back()
    if took_control then
        took_control = false
        Game.call("PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", 0, 1, 0)
    end
end

-- From the other part of the mod: gives you back your legs when the part that holds you has stopped running.
function Grab.watch()
    if took_control and Game.now - pinned_at > LOST_AFTER then
        give_back()
        Host.log("hold: nobody was looking after it any more, so you can move again")
    end
end

-- Lets go. `got_away` is for someone who is still standing: they get their legs back and run.
-- `saved` says that somebody made the zombie let go, and `why` is for the log.
local function let_go(g: Grab, got_away: boolean, saved: boolean?, why: string?)
    local at = table.find(grabs, g)
    if at ~= nil then
        table.remove(grabs, at)
        if g.nearest < math.huge and aways < AWAY_LOGGED then
            aways += 1
            Host.log(string.format("grab: in first person its head came to %.2f m from the picture, in the end it leant %.0f%% away", g.nearest, g.away * 100))
        end
    end
    held[g.target] = nil
    holding[g.ped] = nil
    if g.moves ~= nil then
        Moves.stop(g.moves)
        g.moves = nil
        if NO_BLOOD[cfg.blood] then -- those bites bleed by themselves
            for _, ped in { g.ped, g.target } do
                if Game.exists(ped) then
                    Game.call("PED::CLEAR_PED_BLOOD_DAMAGE", "h->", ped)
                end
            end
        end
    end
    if g.yours then
        give_back()
    end
    if g.player then
        give_back()
        player_free_at = Game.now + cfg.hold_rest
        local x, y = nil, 0.0
        if Game.exists(g.target) then
            x, y = Game.position(g.target)
        end
        local moved = if x ~= nil then math.sqrt((x - g.x) ^ 2 + (y - g.y) ^ 2) else -1
        Host.log(string.format("%s you for %.1f s, %d of %d bites, %d presses, you moved %.1f m (%s): %s", if g.pinned then "pinned" else "held", Game.now - g.since, g.teeth, if g.pinned then #PINNED_TEETH else #HOLD_TEETH, g.presses, moved, if g.pinned or not cfg.grab_holds then "not kept in place" elseif cfg.hold_way == AUTO then WAYS[way] else cfg.hold_way, why or (if saved then "it was hurt or fell" elseif got_away then "apart, or somebody died" else "it had enough")))
        if g.brief ~= nil and g.brief.on_broken ~= nil and got_away and why == nil then
            g.brief.on_broken(saved == true)
        end
        return
    end
    if not Game.exists(g.target) or Game.dead(g.target) then
        Game.give_back(g.target)
        return
    end
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", g.target, false)
    Game.give_back(g.target)
    if saved then
        Events.fire("saved", g.target)
    end
    if got_away then
        Game.call("TASK::CLEAR_PED_TASKS", "h,b->", g.target, false)
        if Game.exists(g.ped) and not Game.is_cop(g.target) then
            Game.scare_up(g.target, g.ped, false)
        end
    end
end

-- Turns a ped at a point. Headings are in radians and 0 faces +Y.
local function face(ped: string, dx: number, dy: number)
    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, math.atan2(-dx, dy))
end

-- Points an arm or the head at a place in the world. The game forgets this every frame.
local function reach(ped: string, part: number, x: number, y: number, z: number)
    Game.call("PED::SET_IK_TARGET", "h,i32,h,i32,v3,i32,i32,i32->", ped, part, Game.NOBODY, -1, x, y, z, 0, 200, 200)
end

-- Whether the picture is taken from the player's own head.
local function sees_from_own_eyes(x: number, y: number, z: number): boolean
    local cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    return type(cx) == "number" and math.abs(cz - z) < 1.3 and math.sqrt((cx - x) ^ 2 + (cy - y) ^ 2) < OWN_EYES
end

-- Leans a back forward, or backward below 0. The game forgets this after a moment.
local function lean(ped: string, degrees: number)
    if no_bend then
        return
    end
    local fine, problem = Bones.lean(ped, degrees, BEND_LASTS_MS)
    if fine then
        failed = -math.huge
        return
    end
    failed += 1 -- one body may be built in another way, but not all of them
    if failed > ENOUGH_FAILED then
        no_bend = true
        Host.log("grab: backs cannot bend here: " .. tostring(problem))
    end
end

local frame, last_tick = 0.0, 0.0 -- seconds the last frame took

-- Moves a body a little way. Somebody who stands still does not budge for a push in the real game, so it is put there,
-- a few centimetres in every frame.
local function slide(ped: string, x: number, y: number, z: number, dx: number, dy: number, metres: number)
    if metres > 0 then
        Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, x + dx * metres, y + dy * metres, z, false, false, false, 0.0)
    end
end

local function push_to(ped: string, x: number, y: number, z: number, to_x: number, to_y: number)
    local dx, dy = to_x - x, to_y - y
    local far = math.sqrt(dx * dx + dy * dy)
    if far > ENOUGH then
        slide(ped, x, y, z, dx / far, dy / far, math.min(far * math.min(1, STIFF * frame), FASTEST * frame))
    end
end

local seen: { [string]: boolean } = {} -- the ways whose first grab is in the log

-- Moves the two as one: they swing round each other and rock, and one from behind drags its victim along. You stay where
-- you are, so then only the zombie moves.
local function clinch(g: Grab, x: number, y: number, z: number, tx: number, ty: number, tz: number, dx: number, dy: number, flat: number)
    local c = g.clinch
    if c == nil then
        if flat > HAS_THEM then
            if g.player or Game.now - g.since < TEETH_AT + g.extra then
                slide(g.ped, x, y, z, dx, dy, math.min(LUNGE * frame, flat - HAS_THEM + ENOUGH))
            elseif not seen[g.style .. " far"] then
                seen[g.style .. " far"] = true
                Host.log(string.format("grab: %s never got hold of them, still %.1f m apart", g.style, flat))
            end
            return
        end
        if not seen[g.style] then
            seen[g.style] = true
            Host.log(string.format("grab: %s, from %.1f m, has them at %.1f m after %.1f s", g.style, g.from, flat, Game.now - g.since))
        end
        c = { x = (x + tx) / 2, y = (y + ty) / 2, dx = dx, dy = dy, at = Game.now }
        g.clinch = c
    end
    local from = c :: any
    local t = Game.now - from.at
    local behind = g.style == BEHIND
    local angle = math.atan2(from.dy, from.dx) + math.sin(t * 1.9) * (if behind then SWING_BEHIND else SWING) * g.side
    local ax, ay = math.cos(angle), math.sin(angle)
    local eyes = g.player and cfg.grab_away and sees_from_own_eyes(tx, ty, tz) -- chest to chest its head would be in your eyes
    local half = (BETWEEN[g.style] - (if g.close and not eyes then CLOSER else 0)) / 2
    if g.close then
        Game.call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", g.ped, g.target, true)
        Game.call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", g.target, g.ped, true)
    end
    if g.low > 0 then -- it bends down to somebody who crouches, and needs room for that
        half += g.low * STOOPS_BACK / 2
    end
    if g.player then
        push_to(g.ped, x, y, z, tx - ax * half * 2, ty - ay * half * 2)
        return
    end
    local along = if behind then -DRAGS * t else math.sin(t * 3.1) * ROCK
    local mx, my = from.x + from.dx * along, from.y + from.dy * along
    push_to(g.ped, x, y, z, mx - ax * half, my - ay * half)
    push_to(g.target, tx, ty, tz, mx + ax * half, my + ay * half)
end

-- How low the target is right now: the game does not say who crouches, but it says where the head is.
local function find_height(g: Grab, z: number, tz: number)
    g.base, g.low = tz, 0
    if g.head < 0 then
        return
    end
    local _, _, head = Game.call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", g.target, g.head)
    if type(head) ~= "number" or head == 0 or math.abs(head - tz) > 1.2 then
        return
    end
    local low = z - (head - HEAD_UP)
    if low > CROUCHES then
        g.base, g.low = head - HEAD_UP, math.min(low, LOWEST)
        if not seen.crouch and g.player then
            seen.crouch = true
            Host.log(string.format("grab: you are %.2f m lower, so it bends down", low))
        end
    end
end

-- Where the hands and heads go. `into` is the time since the current bite began, below 0 while they still wrestle.
local function wrestle(g: Grab, x: number, y: number, z: number, tx: number, ty: number, tz: number, dx: number, dy: number, into: number)
    local t = Game.now - g.since
    local bites = into > TEETH_AT * 0.6
    local shift, pull = math.sin(t * 7.0) * 0.05, math.sin(t * 9.0 + 1) * (if bites then 0.03 else 0.08)
    -- Ahead of the zombie, to its left, and up from the middle of a body.
    local function at_victim(ped: string, part: number, ahead: number, left: number, up: number)
        reach(ped, part, tx + dx * ahead - dy * left, ty + dy * ahead + dx * left, tz + up)
    end
    local function at_zombie(ped: string, part: number, ahead: number, left: number, up: number)
        reach(ped, part, x + dx * ahead - dy * left, y + dy * ahead + dx * left, z + up)
    end
    if g.style == BEHIND then -- one arm across the chest and one round the neck
        at_victim(g.ped, IK_LEFT_ARM, 0.22, -0.12, 0.3 + shift)
        at_victim(g.ped, IK_RIGHT_ARM, 0.16, 0.08, 0.46 + shift / 2)
        if not g.player then -- they pull at those arms
            at_victim(g.target, IK_LEFT_ARM, 0.26, 0.04, 0.42 + pull)
            at_victim(g.target, IK_RIGHT_ARM, 0.26, -0.08, 0.32 - pull)
        end
    else -- a hand at the back of the neck and an arm round the ribs
        local s = g.side
        at_victim(g.ped, if s > 0 then IK_LEFT_ARM else IK_RIGHT_ARM, 0.08, 0.1 * s, 0.5 + shift / 2)
        at_victim(g.ped, if s > 0 then IK_RIGHT_ARM else IK_LEFT_ARM, 0.14, -0.24 * s, 0.14 + shift)
        if not g.player then -- they push at its chest and its face; their left is its right
            at_zombie(g.target, IK_LEFT_ARM, 0.1 + pull, -0.14, if s > 0 then 0.28 else 0.52)
            at_zombie(g.target, IK_RIGHT_ARM, 0.1 - pull, 0.14, if s > 0 then 0.52 else 0.28)
        end
    end
    if bites and g.away == 0 then
        at_victim(g.ped, IK_HEAD, 0, 0.1 * g.side, NECK_UP - 0.06)
    end
    if not g.player then -- the head goes away from the teeth
        at_victim(g.target, IK_HEAD, if g.style == BEHIND then 0.5 else -0.3, -0.7 * g.side, 0.9)
    end
    if Game.now >= g.bend_at then
        g.bend_at = Game.now + BEND_EVERY
        if not (g.player and sees_from_own_eyes(tx, ty, tz)) then -- or you look at its head from the inside
            lean(g.ped, (if bites then 26 else 12 + pull * 60) + g.low * STOOPS)
        end
        if not g.player then
            lean(g.target, (if g.style == BEHIND then -10 else -15) + pull * 90)
        end
    end
end

-- In first person a head can end up right at the picture, and long hair then hides everything. That one leans back and to its
-- own side until there is room, whichever moves it is in, and comes back when there is more than enough. `dx`, `dy`: where it looks.
local function out_of_your_eyes(g: Grab, tx: number, ty: number, tz: number, dx: number, dy: number)
    if not cfg.grab_away or Game.now < g.away_at then
        return
    end
    g.away_at = Game.now + AWAY_EVERY
    local cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local bone = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", g.ped, Host.signed_hash("SKEL_Head"))
    local hx, hy, hz = nil, 0.0, 0.0
    if type(bone) == "number" and bone >= 0 and type(cx) == "number" and sees_from_own_eyes(tx, ty, tz) then
        hx, hy, hz = Game.call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", g.ped, bone)
    end
    local off = if type(hx) == "number" and (hx ~= 0 or hy ~= 0) then Game.distance(hx, hy, hz, cx, cy, cz) else math.huge
    g.nearest = math.min(g.nearest, off)
    if off < ROOM then
        if g.away == 0 then
            g.away_side = if (hx - cx) * dy - (hy - cy) * dx >= 0 then 1 else -1
        end
        g.away = math.min(1, g.away + AWAY_EVERY / AWAY_IN)
    elseif off > ROOM_GOOD then
        g.away = math.max(0, g.away - AWAY_EVERY / AWAY_IN / 2)
    end
    if g.away > 0 then
        lean(g.ped, -AWAY_BACK * g.away)
        Host.lean(g.ped, "aside", AWAY_ASIDE * g.away * g.away_side, BEND_LASTS_MS, function()
            return false, nil
        end)
    end
end

local function no_actions(names: { string })
    for _, action in names do
        Game.call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, Host.hash("INPUT_" .. action), true)
    end
end

-- Keeps you where you are for this frame. Whatever lasts longer than that is undone by give_back.
local function pin(g: Grab)
    if not cfg.grab_holds and not g.pinned then
        return
    end
    no_actions(NOT_WHILE_HELD)
    if g.pinned then
        return -- on the ground already, and still sliding from the blow
    end
    no_actions(WALKING)
    pinned_at = Game.now
    if g.moves ~= nil then
        no_actions(FIGHTING)
        return -- those move you themselves
    end
    local x, y, z = Game.position(g.target)
    local _, _, falls = Game.call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", g.target, -1)
    if x == nil or (g.spot == nil and (falls or 0) < FALLING) then
        return
    end
    local spot = g.spot
    if spot == nil then
        spot = { x = x, y = y, z = z, at = Game.now, slips = 0 }
        g.spot = spot
    end
    local slipped = math.sqrt((x - spot.x) ^ 2 + (y - spot.y) ^ 2)
    spot.slips = if slipped > SLIPS then spot.slips + 1 else 0
    if cfg.hold_way == AUTO and spot.slips >= SLIPS_IN_A_ROW and way < #WAYS then
        Host.log(string.format("hold: \"%s\" does not keep you in place, %.1f m in %.1f s. Next: \"%s\"", WAYS[way], slipped, Game.now - spot.at, WAYS[way + 1]))
        way += 1
        give_back()
        spot.x, spot.y, spot.z, spot.at, spot.slips, slipped = x, y, z, Game.now, 0, 0
    end
    local now = if cfg.hold_way == AUTO then WAYS[way] else cfg.hold_way
    if now == BACK then
        if slipped > 0.02 then
            Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", g.target, spot.x, spot.y, spot.z, false, false, false, 0.0)
        end
    elseif not took_control and Game.call("PLAYER::IS_PLAYER_CONTROL_ON", "i32->b", 0) ~= false then
        took_control = true
        Game.call("PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", 0, 0, 0)
    end
end

-- Back to one of our own ways, in the middle of a grab.
local function without_moves(g: Grab)
    if g.moves ~= nil then
        Moves.stop(g.moves)
        g.moves = nil
    end
    if g.player or g.yours then
        give_back()
    end
    g.style, g.clinch, g.spot = WRESTLE, nil, nil
    g.since = Game.now - g.extra - g.bitten * BITE_LASTS
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", g.ped, 6000)
    if not g.player then
        Game.call("TASK::TASK_STAND_STILL", "h,i32->", g.target, 6000)
    end
end

-- True once you have pressed often enough.
local function shoved_off(g: Grab): boolean
    if g.brief ~= nil then
        return not g.brief.bites and Game.now - (if g.moves ~= nil then g.moves.since else g.since) >= g.brief.seconds and (g.moves == nil or g.moves.doing == "hold")
    end
    if Host.screens ~= nil and Host.screens.busy() then
        return false
    end
    if Host.key_pressed(cfg.struggle_key) or Host.button_pressed(string.sub(cfg.struggle_button, -1)) then
        g.presses += 1
    end
    if Grab.one_press() then
        if OwnPrompt.free() then
            g.presses += 1
        end
        return g.presses >= 1 and Game.now - g.since >= cfg.struggle_wait * cfg.struggle_presses / USUAL_PRESSES
    end
    return g.presses >= cfg.struggle_presses
end

local function shove(g: Grab, dx: number, dy: number)
    let_go(g, true, true, if g.brief ~= nil then "it was a short one" else "you shoved it off")
    if g.brief ~= nil then
        g.brief.on_free()
    end
    Throws.throw(g.ped, -dx * SHOVE, -dy * SHOVE, SHOVE_UP)
end

-- A grab with the game's own moves, from the moment it has got to you. It holds on, bites, and is pushed off in the end,
-- sooner when you mash. The time it holds you is the one that is set, as long as there is room for a bite in it.
local function with_moves(g: Grab, pair: Moves.Pair, dx: number, dy: number)
    if pair.again > 0 and (g.player or g.yours) and not took_control and Game.call("PLAYER::IS_PLAYER_CONTROL_ON", "i32->b", 0) ~= false then
        took_control = true -- a key of yours got in the way, although it was blocked
        Game.call("PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", 0, 0, 0)
    end
    if g.yours then
        pinned_at = Game.now
        no_actions(NOT_WHILE_HELD)
        no_actions(WALKING)
        no_actions(FIGHTING)
    elseif g.player then
        pin(g)
        if g.freed == nil and shoved_off(g) then
            g.freed = true
            if g.brief ~= nil then
                g.brief.on_free()
            end
            if not Moves.break_free(pair) then
                shove(g, dx, dy)
                return
            end
        end
    end
    local hold_for = if g.brief ~= nil then (if g.brief.bites then g.brief.seconds else math.huge) elseif g.player then cfg.hold_seconds - Moves.bite_takes(pair) elseif g.bitten == 0 then g.extra else 0
    local what = Moves.run(pair, math.max(hold_for, HOLDS_ON))
    if what == "failed" then
        if g.freed == true then
            shove(g, dx, dy)
        elseif g.freed == false then
            let_go(g, false)
            g.on_done()
        elseif pair.stuck and not g.survives then
            -- Rather than bite somebody who stands there as if nothing happened, it takes them down.
            Host.log("grab: takes them down instead")
            Game.knock_over(g.target, DOWN_FOR)
            g.on_teeth()
            let_go(g, false)
            g.on_done()
        else
            without_moves(g)
        end
    elseif what == "teeth" then
        if g.player or g.teeth == g.bitten then -- both rows hurt you, half as much each
            g.teeth += 1
            g.on_teeth()
        end
    elseif what == "bitten" then
        g.bitten += 1
        if g.bitten < g.bites and not g.player then
            if not Moves.hold(pair) then
                without_moves(g)
            end
            return
        elseif g.survives then
            g.freed = false
            if Moves.break_free(pair) then
                return
            end
        end
        let_go(g, false)
        g.on_done()
    elseif what == "off" and g.freed == true then
        shove(g, dx, dy)
    elseif what == "free" then
        let_go(g, false)
        g.on_done()
    end
end

local function update(g: Grab)
    if not Game.exists(g.ped) or not Game.exists(g.target) or Game.dead(g.ped) or Game.dead(g.target) then
        local killed = false
        if Game.exists(g.ped) and Game.dead(g.ped) then
            local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
            killed = Game.call("PED::GET_PED_SOURCE_OF_DEATH", "h->h", g.ped) == player
                or Game.call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", g.ped, player, true, true) == true
        end
        let_go(g, true, killed)
        return
    end
    local health = health_of(g.ped)
    if (health < g.health and not g.stubborn) or Game.call("PED::IS_PED_RAGDOLL", "h->b", g.ped) == true then
        let_go(g, true, true)
        return
    end
    g.health = health
    local x, y, z = Game.position(g.ped)
    local tx, ty, tz = Game.position(g.target)
    if x == nil or tx == nil then
        let_go(g, true)
        return
    end
    local apart = Game.distance(x, y, z, tx, ty, tz)
    -- It may start from further off than it can hold on: it leaps the rest of the way first.
    local limit = if g.player then PLAYER_BREAK_AT elseif g.clinch == nil and Game.now - g.since < TEETH_AT then math.max(BREAK_AT, g.from + GIVE) else BREAK_AT
    if apart > limit or Game.in_vehicle(g.target) then
        let_go(g, true)
        return
    end

    local dx, dy = tx - x, ty - y
    local flat = math.max(math.sqrt(dx * dx + dy * dy), 0.01)
    dx, dy = dx / flat, dy / flat
    if g.player then
        out_of_your_eyes(g, tx, ty, tz, dx, dy)
    end
    if g.moves ~= nil then
        with_moves(g, g.moves, dx, dy)
        return
    end
    if g.player and shoved_off(g) then
        shove(g, dx, dy)
        return
    end
    local into = Game.now - g.since - g.extra - g.bitten * BITE_LASTS
    local tug = if into > TEETH_AT then math.sin(into * TUGS * math.pi * 2) * TUG else 0
    face(g.ped, dx + dy * tug, dy - dx * tug)
    if g.player then
        pin(g)
        -- One that comes from behind turns you round to it, once.
        local since = (Game.now - g.since) / SPUN_IN
        if g.turned and (g.style == REAL or (cfg.grab_turns and g.style == WRESTLE)) and not g.pinned and not g.faced then
            g.faced = since >= 1
            local round = (1 - math.min(1, since)) * math.pi * g.side
            face(g.target, -dx * math.cos(round) + dy * math.sin(round), -dx * math.sin(round) - dy * math.cos(round))
        end
    else
        -- From the front they look at it. Somebody it wants from behind is turned round first.
        local round = if g.style ~= BEHIND then 0 elseif g.turned then math.pi else math.min(1, (Game.now - g.since) / SPUN_IN) * math.pi * g.side
        local bx, by = -dx + dy * tug, -dy - dx * tug
        face(g.target, bx * math.cos(round) - by * math.sin(round), bx * math.sin(round) + by * math.cos(round))
    end
    if g.style == REAL then
        local room = Moves.reach()
        if Game.now - g.since > LEAPS_FOR then
            without_moves(g)
        elseif flat > room + ENOUGH * 2 then
            slide(g.ped, x, y, z, dx, dy, math.min(LUNGE * frame, flat - room))
        elseif not (g.player and g.turned and not g.faced) then
            g.moves = Moves.begin(g.ped, g.target, math.atan2(dx, -dy))
            if g.moves == nil then
                without_moves(g)
            end
        end
        return
    elseif g.style ~= ARMS_OUT then
        find_height(g, z, tz)
        clinch(g, x, y, z, tx, ty, tz, dx, dy, flat)
    elseif flat > CLOSE and (g.player or Game.now - g.since < TEETH_AT) then
        slide(g.ped, x, y, z, dx, dy, math.min(LUNGE * frame, flat - CLOSE))
    end

    if cfg.grab_reach and g.style ~= ARMS_OUT then
        wrestle(g, x, y, z, tx, ty, if g.low > 0 then g.base else tz, dx, dy, into)
    elseif cfg.grab_reach then
        reach(g.ped, IK_LEFT_ARM, tx - dy * SHOULDER, ty + dx * SHOULDER, tz + SHOULDER_UP)
        reach(g.ped, IK_RIGHT_ARM, tx + dy * SHOULDER, ty - dx * SHOULDER, tz + SHOULDER_UP)
        if into > TEETH_AT * 0.6 then
            reach(g.ped, IK_HEAD, tx, ty, tz + NECK_UP)
        end
        if not g.player then -- they try to push it off
            reach(g.target, IK_LEFT_ARM, x + dy * SHOULDER, y - dx * SHOULDER, z + SHOULDER_UP)
            reach(g.target, IK_RIGHT_ARM, x - dy * SHOULDER, y + dx * SHOULDER, z + SHOULDER_UP)
        end
    end
    if g.player then
        local lasts = if g.brief ~= nil then g.brief.seconds + 1 elseif g.pinned then PINNED else cfg.hold_seconds
        local at = (if g.pinned then PINNED_TEETH else HOLD_TEETH)[g.teeth + 1]
        if at ~= nil and into >= at * lasts and (g.brief == nil or g.brief.bites) then
            g.teeth += 1
            g.on_teeth()
        end
        if into >= lasts then
            let_go(g, false)
            g.on_done()
        end
        return
    end
    if into >= TEETH_AT and g.teeth == g.bitten then
        g.teeth += 1
        g.on_teeth()
    end
    if into >= BITE_LASTS then
        g.bitten += 1
        if g.bitten >= g.bites then
            let_go(g, false)
            g.on_done()
        end
    end
end

-- Whether this one has you right before your own eyes, where nothing should be too big.
function Grab.in_your_eyes(ped: string): boolean
    for _, g in grabs do
        if g.ped == ped and g.player then
            local x, y, z = Game.position(g.target)
            return x ~= nil and sees_from_own_eyes(x, y, z)
        end
    end
    return false
end

function Grab.tick()
    frame, last_tick = math.clamp(Game.now - last_tick, 0, 0.1), Game.now
    for i = #grabs, 1, -1 do
        local g = grabs[i]
        if g ~= nil then
            update(g)
        end
    end
end

-- Makes a zombie let go of whoever it has. `saved` when that is your doing.
function Grab.break_hold(ped: string, saved: boolean?)
    for i = #grabs, 1, -1 do
        if grabs[i].ped == ped then
            let_go(grabs[i], true, saved)
        end
    end
end

-- Makes whatever has hold of this one let go.
function Grab.free(target: string)
    for i = #grabs, 1, -1 do
        if grabs[i].target == target then
            let_go(grabs[i], true)
        end
    end
end

-- Lets go of everyone, for when the outbreak ends.
function Grab.clear()
    for i = #grabs, 1, -1 do
        let_go(grabs[i], true)
    end
    told = 0
end

Events.on("unload", function()
    give_back()
    Game.give_all_back()
end)

return Grab
