-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The smaller scripts of lib/core, second half, in one file, because VISE takes 256 files at most.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["core/holes"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A close shotgun blast in the chest goes right through: blood and pieces fly out of the back and the front, and what is
-- left is a ragged oval that one sees daylight through. The zombie is thrown back a step, stands there swaying and looks
-- down at it, and then falls dead. Now and then one takes a few more steps first. Off until the player switches it on.
--
-- The hole itself is the plugin's work (core/hollows.luau), and its lining and the pieces are models of our own, which the
-- setup builds from a prop of the player's own game. Without the models there is still the hole and the blood. The pieces
-- are made while you carry a shotgun and wait out of sight, because one that is only asked for in the blast comes too late.
--
-- Never through a child, see core/body_parts.luau.

local Bleeds = require("@/core/joined")("core/bleeds")
local Bodies = require("@/core/joined")("core/body_parts")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Heads = require("@/core/joined_screens")("core/heads")
local Hits = require("@/core/joined_screens")("core/hits")
local Hollows = require("@/core/joined_2")("core/hollows")
local Host = require("@/host")
local Landed = require("@/core/joined_2")("core/landed")
local Objects = require("@/core/joined_2")("core/objects")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Throws = require("@/core/joined_2")("core/throws")
local Zombies = require("@/core/zombies")

local SHOTGUN = Host.signed_hash("GROUP_SHOTGUN")
local FULL = 100000
local LOGGED = 80

-- Sizes as core/hollows.luau counts them, and the lining that fits.
local SMALL, LARGE = "11 cm", "14 cm"
local SIZES = { [SMALL] = 2, [LARGE] = 3 }
local LININGS = { [SMALL] = "gto_chest_hole", [LARGE] = "gto_chest_hole_big" }
local OTHER = "_b" -- the same for one that leans the other way, with other bones
local CHUNK, STRAND = "gto_flesh_chunk", "gto_gut_strand"
local MODELS = { LININGS[SMALL], LININGS[LARGE], LININGS[SMALL] .. OTHER, LININGS[LARGE] .. OTHER, CHUNK, STRAND }
local LOOK_FOR_MODELS = 3.0 -- VISE adds them some seconds after the start
-- The lining turns with this bone. The first one that the game knows by its name.
local SPINE = { "SKEL_Spine3", "SKEL_Spine2", "SKEL_Spine1" }
local IN_SIGHT = 0.4 -- how straight ahead of the camera something still is in the picture: the cosine of the angle
local ON_WITHIN, ON_DEAD_WITHIN, TIDY = 4.0, 9.0, 10.0 -- seconds for one to get on, and to take away one that came too late

local SKIN = 0.13 -- metres from the middle of a chest to its front and its back
local CHEST = { 0.38, 1.1 } -- parts of the way from the hips to the neck
local STRAIGHT = 0.45 -- how straight from the front or the back a shot has to come: the cosine of the angle
local BRACED_AT = 0.24 -- metres from the middle of the chest at which the line you aim along may pass
local BRACED_FOR = 0.4 -- seconds a body keeps its feet after you last aimed at its chest

local JERK_FOR, JERK = 0.42, 30 -- seconds and degrees that its back gives
local LINED_WITHIN = 1.6 -- seconds the pause waits for the lining at most
local DOWN_IN = 0.45 -- seconds in which the head goes down
local SWAYS, SWAYS_BY = 2.6, 5 -- radians a second, and degrees
local BEND_MS = 220
local USUAL_WAY = "now xyz" -- of the ways that Bodies.turns knows, the one that fits build 1.0.2.1
local IK_HEAD = 1
-- What still flies out of the lining, on its bone. In the game two beams, metres long, stood out of the body for seconds then,
-- so there is nothing until it is known which of the two does that.
local ON_IT: { [string]: { [string]: number } } = { A = {}, B = { [Bleeds.BLOOD] = 0.9 }, C = { [Bleeds.FLESH] = 0.3 }, D = {}, E = {} }
local NEARER = 0.3 -- metres: so much closer it opens again, or it would flicker right at the edge
local TO_HOLE, UP = "to the hole", "up"
local HANDS = { A = "both", B = TO_HOLE, C = UP } -- up in shock and then to the hole, or only one of the two
local ARMS_AT, ARMS_IN, SHOCKED_FOR, ARMS_ON_IN = 0.1, 0.24, 0.75, 0.45 -- seconds after the blast, to come up, up there, and on to the hole
local HAND_UP, HAND_ON = { 0.27, 0.34, 0.08 }, { 0.15, 0.24, -0.13 } -- metres to its side, ahead and up from the middle of the hole
local TELL, SAYS = "gto.arms", "gto.arms.says"
local TREMBLES, TREMBLES_BY = 23, 0.008 -- radians a second, and metres
local WALKS_FOR, WALKS_UP_TO = 1.7, 1.5 -- seconds of the extra steps, and how close to you they end
local DIES_AFTER = 0.12 -- seconds from the push to the end
local BACK_SPEED, FRONT_SPEED = 2.4, 0.9 -- metres a second that it falls with

local BLEEDS_EVERY = 0.9 -- seconds, while it stands there
local SPRAYS_FOR, SPRAY_WIDE = 1.5, 0.4 -- seconds the burst has at least, and metres around it that are cleared then
local TURNED = 0.05 -- radians that it may turn while it stands there

local LITTLE, NORMAL, LOTS = "A little", "Normal", "A lot"
local BURSTS = { [LITTLE] = { pieces = 5, size = 0.7 }, [NORMAL] = { pieces = 10, size = 1.0 }, [LOTS] = { pieces = 16, size = 1.4 } }
local POOLS = 2 -- so many blasts' worth of pieces
local MADE_EVERY, MOVED_EVERY, FOUND_WITHIN, GIVES_UP = 0.06, 4.0, 0.2, 60.0
local BELOW, APART, FAR = 9.0, 0.45, 25.0 -- metres: under you, from one to the next, and how far off they may be left behind
local KEPT_FOR = 45.0 -- seconds after you put the shotgun away
local FALLS = 9.8
local OUT_BACK = 0.7 -- part of the pieces that go out of the far side

local MIXED, BACKWARD, FORWARD = "Mixed", "Backward", "Forward"
local BOTH, NECK_ONLY, GAZE_ONLY = "Both", "Neck", "Eyes"

Settings.switch({ tab = "Guts", key = "hole", label = "Shotguns blow holes", help = "Through a chest, up close. Needs \"Wounds go into the body\".", default = false })
Settings.number({ tab = "Guts", key = "hole_far", label = "Hole: from how far", help = "The furthest a shotgun still does it.", unit = " m", default = 6, min = 1, max = 20, step = 1, presets = { 3, 6, 10, 15 } })
Settings.number({ tab = "Guts", key = "hole_often", label = "Hole: how often", help = "Of the close hits in the chest.", unit = "%", default = 100, min = 5, max = 100, step = 5, presets = { 25, 50, 75, 100 } })
Settings.choice({ tab = "Guts", key = "hole_size", label = "Hole: how wide", help = "It is a third taller than that.", default = LARGE, options = { SMALL, LARGE } })
Settings.number({ tab = "Guts", key = "hole_see", label = "Hole: see through it up to", help = "From the camera. Further off it is a red wound. Less if a strip hangs out.", unit = " m", default = 4.5, min = 0, max = 4.5, step = 0.5, presets = { 0, 2, 3, 4, 4.5 } }) -- not further: the simpler body begins at 4.6, see view_of. A higher number saved before counts as the default
Settings.switch({ tab = "Guts", key = "hole_women", label = "Hole: right through women too", help = "Off: a red wound that leaves their clothes alone.", default = true })
Settings.choice({ tab = "Guts", key = "hole_burst", label = "Hole: what bursts out", help = "Blood and pieces, out of the back and the front.", default = NORMAL, options = { LITTLE, NORMAL, LOTS } })
Settings.number({ tab = "Guts", key = "hole_pause", label = "Hole: it stands there for", help = "Before it falls. 0 and it drops at once.", unit = " s", default = 2, min = 0, max = 6, step = 0.25, presets = { 0, 0.5, 1.25, 2, 4 } })
Settings.switch({ tab = "Guts", key = "hole_looks", label = "Hole: it looks down at it", help = "While it stands there.", default = true })
Settings.switch({ tab = "Guts", key = "hole_hands", label = "Hole: its hands come up", help = "In shock, and then to the hole.", default = true })
Settings.number({ tab = "Guts", key = "hole_most", label = "Hole: most standing at once", help = "The others drop at once.", unit = "", default = 2, min = 1, max = 6, step = 1, presets = { 1, 2, 3, 6 } })
Settings.number({ tab = "Guts", key = "hole_lined", label = "Hole: most with flesh inside", help = "Then one out of your sight goes empty first, the furthest of them.", unit = "", default = 20, min = 6, max = 40, step = 2, presets = { 6, 10, 20, 30, 40 } })
Settings.number({ tab = "Guts", key = "hole_guts", label = "Hole: guts come out too", help = "How often the belly tears open below it. Guts lie beside the body then.", unit = "%", default = 100, min = 0, max = 100, step = 5, presets = { 0, 25, 50, 75, 100 } })
Settings.number({ tab = "Guts", key = "hole_steps", label = "Hole: a few more steps", help = "How many still come on before they fall.", unit = "%", default = 10, min = 0, max = 100, step = 5, presets = { 0, 10, 25, 50, 100 } })
Settings.choice({ tab = "Guts", key = "hole_falls", label = "Hole: which way it falls", help = "Backward is away from the shot. Mixed is mostly that.", default = MIXED, options = { MIXED, BACKWARD, FORWARD } })

type Axes = { o: { number }, m: { { number } } }
type One = {
    z: any,
    ped: string,
    view: Hollows.View,
    at: number,
    dx: number, -- the way the shot went
    dy: number,
    front: boolean, -- it came from the front
    state: string, -- "jerks", "stands", "walks", "falls", "done"
    since: number,
    prop: any?,
    lined_at: number?,
    settled: boolean,
    rests: Bodies.Settled,
    empty: boolean, -- without its flesh it is closed
    long: number?, -- how long it stands there, when it is not what the player picked
    leans: number, -- -1 or 1
    heading: number?,
    bleeds_at: number,
    theirs: boolean?, -- a friend did it, and their game says when it dies
    sprays: { { number } }?, -- where the burst was, till the body is gone from there
}
type Piece = {
    object: Objects.Object,
    state: string, -- "comes", "waits", "flies", "lies"
    since: number,
    from: { number },
    speed: { number },
    turn: { number },
    spin: { number },
    lasts: number, -- seconds in the air
}

local cfg = Rules.values
local all: { One } = {}
local holed: { [string]: boolean } = {} -- by body
local here: { [string]: boolean } = {} -- the models that this game has
local pieces: { Piece } = {}
local leaving: { { prop: any, ped: string, gone_at: number } } = {}
local braced: { [string]: number } = {} -- until when
local looked_for_models, next_piece, armed_at = -math.huge, 0.0, -math.huge
local spot, lines = 0, 0
local asked_for = false
local last_leant = 1 -- one leans this way, the next the other way
local no_bend = false

local Holes = {}

local function note(text: string)
    lines += 1
    if lines <= LOGGED then
        Host.log("hole: " .. text)
    end
end

Settings.info({
    tab = "Guts",
    key = "hole_state",
    label = "Holes",
    help = "Whether they work in this game, and with what inside.",
    has_help = true,
    text = function()
        return if not Hollows.ready() then "See Room in the body" elseif looked_for_models < 0 then "Ready" elseif here[LININGS[LARGE]] and here[CHUNK] then "Ready" else "Without flesh"
    end,
})

-- Whether this body has one.
function Holes.has(ped: string): boolean
    return holed[ped] == true
end

local function player_ped(): string
    return Game.call("PLAYER::PLAYER_PED_ID", "->h")
end

local arms_ready = false

local function ask_for_everything()
    asked_for = true
    if not arms_ready then
        Host.tell_plugin(TELL, "hello")
    end
    if Game.now - looked_for_models >= LOOK_FOR_MODELS then
        looked_for_models = Game.now
        for _, model in MODELS do
            if not here[model] and Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
                here[model] = true
                Game.call("STREAMING::REQUEST_MODEL", "u64->", Host.model_hash(model))
                note(model .. " is there")
            end
        end
    end
    Bleeds.ask("holes")
end

-- Places ----------------------------------------------------------------------------------------------

local function is_woman(ped: string): boolean
    return Game.call("PED::IS_PED_MALE", "h->b", ped) ~= true
end

-- How a top goes along with the hole. On a woman skin showed beside it when her top followed the bones and the skin under it went
-- only as wide as the top, so hers hangs as the game has it and the skin goes wider.
local function top_of(ped: string): Hollows.Top
    return if is_woman(ped) then "loose" else "bones"
end

-- So far ahead of the body's middle the flesh sits, in metres. A top stands off further from a woman's chest.
local function further(ped: string): number
    return (cfg.hole_ahead + (if is_woman(ped) then cfg.hole_ahead_women else 0)) / 100
end

-- Where the middle of the hole is: the body's own axes, with their middle there.
local function middle(ped: string): Axes?
    local frame = Bodies.frame(ped)
    local hips, neck = Bodies.trunk(ped)
    if frame == nil or hips == nil or neck == nil then
        return nil
    end
    local up = Game.distance(hips.x, hips.y, hips.z, neck.x, neck.y, neck.z) * cfg.hole_high / 100
    local m = frame.m
    local ahead = further(ped)
    return { o = { frame.o[1] + m[1][3] * up + m[1][2] * ahead, frame.o[2] + m[2][3] * up + m[2][2] * ahead, frame.o[3] + m[3][3] * up + m[3][2] * ahead }, m = m }
end

local function from(a: Axes, right: number, ahead: number, up: number): (number, number, number)
    local m = a.m
    return a.o[1] + m[1][1] * right + m[1][2] * ahead + m[1][3] * up, a.o[2] + m[2][1] * right + m[2][2] * ahead + m[2][3] * up, a.o[3] + m[3][1] * right + m[3][2] * ahead + m[3][3] * up
end

local function between(low: number, high: number): number
    return low + (high - low) * math.random()
end

-- Pieces ----------------------------------------------------------------------------------------------

local function hide(piece: Piece, x: number, y: number, z: number)
    local handle = piece.object.handle :: string
    Game.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", handle, false)
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", handle, x, y, z, false, false, false, 0.0)
    piece.object.x, piece.object.y, piece.object.z = x, y, z
    piece.state, piece.since = "waits", Game.now
end

local function drop_pieces()
    for _, piece in pieces do
        Objects.remove(piece.object)
    end
    table.clear(pieces)
end

-- Keeps enough of them ready, one after the other, under the ground below you.
local function make_ready(x: number, y: number, z: number)
    if Game.now < next_piece or not here[CHUNK] or not here[STRAND] then
        return
    end
    next_piece = Game.now + MADE_EVERY
    spot = (spot + 1) % 49
    local px, py, pz = x + (spot % 7 - 3) * APART, y + (spot // 7 - 3) * APART, z - BELOW
    for _, piece in pieces do -- those that were left behind come along, one at a time
        if piece.state == "waits" and Game.now - piece.since > MOVED_EVERY and Game.distance(piece.object.x, piece.object.y, piece.object.z, x, y, z) > FAR then
            hide(piece, px, py, pz)
            return
        end
    end
    if #pieces < BURSTS[cfg.hole_burst].pieces * POOLS then
        local model = if #pieces % 5 < 3 then CHUNK else STRAND
        local object = Objects.create(model, px, py, pz)
        table.insert(pieces, { object = object, state = "comes", since = Game.now, from = { 0, 0, 0 }, speed = { 0, 0, 0 }, turn = { 0, 0, 0 }, spin = { 0, 0, 0 }, lasts = 0 })
    end
end

local function next_free(): Piece?
    local oldest: Piece? = nil
    for _, piece in pieces do
        if piece.state == "waits" then
            return piece
        elseif piece.state == "lies" and (oldest == nil or piece.since < oldest.since) then
            oldest = piece
        end
    end
    return oldest
end

-- One flies from here, that fast, and lies where it comes down.
local function fling(x: number, y: number, z: number, sx: number, sy: number, up: number): boolean
    local piece = next_free()
    if piece == nil then
        return false
    end
    local floor = Spots.under(x, y, z + 0.2)
    local drop = if floor ~= nil then math.max(0.05, z - floor) else 1.3
    local t = (up + math.sqrt(up * up + 2 * FALLS * drop)) / FALLS
    local there = Spots.under(x + sx * t, y + sy * t, z + 0.3) -- the ground may be higher or lower there
    if there ~= nil and there < z then
        t = (up + math.sqrt(up * up + 2 * FALLS * math.max(0.05, z - there - 0.02))) / FALLS
    end
    piece.from, piece.speed = { x, y, z }, { sx, sy, up }
    piece.turn = { between(-3, 3), between(-3, 3), between(-3, 3) }
    piece.spin = { between(-9, 9), between(-9, 9), between(-6, 6) }
    piece.lasts = math.min(t, 6)
    piece.state, piece.since = "flies", Game.now
    local handle = piece.object.handle :: string
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", handle, x, y, z, false, false, false, 0.0)
    Game.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", handle, true)
    return true
end

local function move_pieces()
    for i = #pieces, 1, -1 do
        local piece = pieces[i]
        local object, t = piece.object, Game.now - piece.since
        if piece.state == "comes" then
            local handle = Objects.find(object, FOUND_WITHIN)
            if handle ~= nil then
                object.handle = handle
                Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", handle, true, true)
                Game.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", handle, false, false, false)
                Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", handle, true)
                hide(piece, object.x, object.y, object.z)
            elseif t > GIVES_UP then
                table.remove(pieces, i)
            end
        elseif not Game.exists(object.handle) then
            table.remove(pieces, i)
        elseif piece.state == "flies" then
            local into = math.min(t, piece.lasts)
            local p, v = piece.from, piece.speed
            local x, y, z = p[1] + v[1] * into, p[2] + v[2] * into, p[3] + v[3] * into - FALLS / 2 * into * into
            local rx, ry, rz = piece.turn[1] + piece.spin[1] * into, piece.turn[2] + piece.spin[2] * into, piece.turn[3] + piece.spin[3] * into
            if t >= piece.lasts then
                rx, ry = 0, 0 -- flat
                piece.state, piece.since = "lies", Game.now
                object.x, object.y, object.z = x, y, z
                Game.call("GRAPHICS::_ADD_BLOOD_POOL_AT_COORDS_WITH_PARAMS", "v3,f32,f32,f32,b,f32,b->", x, y, z, 0.16, 0.16, 0.0, true, 1.0, false)
            end
            Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", object.handle, x, y, z, false, false, false, 0.0)
            Game.call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", object.handle, rx, ry, rz, 2, true)
        elseif piece.state == "lies" and t > cfg.gut_stays then
            hide(piece, object.x, object.y, object.z - BELOW)
        end
    end
end

-- The blast -------------------------------------------------------------------------------------------

-- All of it in one moment, so that nobody sees the hole come.
local function burst(one: One, a: Axes)
    local how = BURSTS[cfg.hole_burst]
    local far = if one.front then -1 else 1 -- the side that it goes out of, along the body's own way ahead
    if Bleeds.ready() then
        for _, way in { far, -far } do
            local x, y, z = from(a, 0, SKIN * way, 0)
            local yaw = math.atan2(a.m[2][2] * way, a.m[1][2] * way)
            local size = how.size * (if way == far then 1 else 0.65)
            Bleeds.at(Bleeds.FLESH, x, y, z, 0.0, yaw, 0.5 * size)
            Bleeds.at(Bleeds.BLOOD, x, y, z, 0.0, yaw, 1.2 * size)
            table.insert(one.sprays :: { { number } }, { x, y, z })
        end
    end
    local flown = 0
    for i = 1, if cfg.hole_on_it == "E" then 0 else how.pieces do
        local way = if i <= math.ceil(how.pieces * OUT_BACK) then far else -far
        local x, y, z = from(a, between(-0.04, 0.04), (SKIN + 0.03) * way, between(-0.04, 0.04))
        local fast = if way == far then between(2.2, 6.0) else between(1.0, 2.6)
        local ax, ay = a.m[1][2] * way, a.m[2][2] * way
        local long = math.max(0.3, math.sqrt(ax * ax + ay * ay))
        ax, ay = ax / long, ay / long
        local aside = between(-0.35, 0.35) * fast
        if fling(x, y, z, ax * fast - ay * aside, ay * fast + ax * aside, between(0.2, 2.6)) then
            flown += 1
        end
    end
    local x, y, z = from(a, 0, far * 0.9, 0)
    local floor = Spots.under(x, y, z)
    if floor ~= nil and z - floor < 3 then
        Game.call("GRAPHICS::_ADD_BLOOD_POOL_AT_COORDS_WITH_PARAMS", "v3,f32,f32,f32,b,f32,b->", x, y, floor, 0.5 * how.size, 0.5 * how.size, 0.0, true, 1.0, false)
    end
    return flown
end

local function line(ped: string, leans: number): any?
    local model = LININGS[cfg.hole_size]
    if leans > 0 then
        model ..= OTHER
    end
    local hips, neck = Bodies.trunk(ped)
    if not here[model] or hips == nil or neck == nil or cfg.hole_on_it == "D" then
        return nil
    end
    local bone = nil
    for _, name in SPINE do
        local number = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash(name))
        if type(number) == "number" and number >= 0 then
            bone = number
            break
        end
    end
    local made, prop = pcall(Host.new_worn_prop, {
        models = { model },
        forward = further(ped),
        height = Game.distance(hips.x, hips.y, hips.z, neck.x, neck.y, neck.z) * cfg.hole_high / 100,
        side = 0,
        yaw = 0,
        bone = bone,
        body = function(): any?
            return Bodies.frame(ped)
        end,
        looks = 1, -- it does not stand still for long
        log = function(text: string)
            if cfg.testing_tools or string.find(text, "giving up", 1, true) ~= nil or string.find(text, "would not go", 1, true) ~= nil then
                note(model .. ": " .. text)
            end
        end,
    })
    if not made then
        Host.problem("a hole stays empty: " .. tostring(prop))
        return nil
    end
    return prop
end

local function unline(one: One)
    if one.prop ~= nil then
        table.insert(leaving, { prop = one.prop, ped = one.ped, gone_at = Game.now + TIDY })
        one.prop = nil
    end
end

local function to_state(one: One, state: string)
    one.state, one.since = state, Game.now
end

local function standing(): number
    local count = 0
    for _, one in all do
        if one.state == "jerks" or one.state == "stands" or one.state == "walks" then
            count += 1
        end
    end
    return count
end

-- It goes down for good, away from the shot or toward it.
local function fall(one: One, back: boolean)
    to_state(one, "falls")
    Game.call("PED::SET_PED_CAN_RAGDOLL", "h,b->", one.ped, true)
    local speed = if back then BACK_SPEED else -FRONT_SPEED
    Throws.throw(one.ped, one.dx * speed, one.dy * speed, if back then 0.6 else -0.2)
    note(string.format("it falls %s after %.1f s", if back then "backward" else "forward", Game.now - one.at))
end

local function falls_back(): boolean
    return cfg.hole_falls == BACKWARD or (cfg.hole_falls == MIXED and math.random() < 0.7)
end

-- Whether one can see through it from here. A few metres off the game draws a simpler body, and that one can't have a gap: what
-- is taken away there is pulled out into a strip down to the street. So from there on the body keeps its shape, and it is a
-- red wound without the daylight.
local function view_of(ped: string, now: Hollows.View): Hollows.View
    if not cfg.hole_women and is_woman(ped) then
        return "none"
    end
    local cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local x, y, z = Game.position(ped)
    if cx == nil or x == nil then
        return "shut"
    end
    return if Game.distance(cx, cy, cz, x, y, z) < cfg.hole_see - (if now == "open" then 0 else NEARER) then "open" else "shut"
end

-- Takes the flesh out of the holes that nobody will miss it in, until there is room for one more. One behind you goes before one
-- that you see, and a far one before a near one.
local function make_room()
    local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
    local lined: { { one: One, score: number } } = {}
    for age, one in all do
        if one.prop ~= nil then
            local score = -age / 1000 -- the oldest, where nobody knows better
            local x, y, z = nil, 0.0, 0.0
            if Game.exists(one.ped) then
                x, y, z = Game.position(one.ped)
            end
            if cx ~= nil and x ~= nil then
                local far = Game.distance(cx, cy, cz, x, y, z)
                local seen = (x - cx) * dx + (y - cy) * dy + (z - cz) * dz > IN_SIGHT * far
                score += far + (if seen then 0 else FULL)
            end
            table.insert(lined, { one = one, score = score })
        end
    end
    table.sort(lined, function(a, b)
        return a.score > b.score
    end)
    for i = 1, #lined - cfg.hole_lined + 1 do
        unline(lined[i].one)
        lined[i].one.empty = true
        note("the flesh of another hole goes, there are more than " .. tostring(cfg.hole_lined))
    end
end

-- True when there is a hole now.
local function blast(z: any, dx: number, dy: number, long: number?, theirs: boolean?): boolean
    ask_for_everything()
    local ped = z.ped
    local a = middle(ped)
    local leans = if last_leant < 0 and here[LININGS[cfg.hole_size] .. OTHER] then 1 else -1
    local view = view_of(ped, "shut")
    if a == nil or not Hollows.through(ped, cfg.hole_high / 100, SIZES[cfg.hole_size], leans, view, top_of(ped)) then
        return false
    end
    holed[ped] = true
    braced[ped] = nil
    last_leant = leans
    local one: One = { z = z, ped = ped, at = Game.now, dx = dx, dy = dy, front = dx * a.m[1][2] + dy * a.m[2][2] < 0, state = "done", since = Game.now, prop = nil, lined_at = nil, settled = false, rests = Bodies.unsettled(), empty = false, long = long, leans = leans, heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped), bleeds_at = math.huge, sprays = {}, view = view, theirs = theirs }
    local flown = burst(one, a)
    make_room()
    one.prop = line(ped, leans)
    one.settled = one.prop == nil
    local how = "it was dead at once"
    if Game.dead(ped) then
        Game.call("PED::SET_PED_CAN_RAGDOLL", "h,b->", ped, true)
    else
        local down = Heads.is_down(ped)
        local pause = long or cfg.hole_pause
        if down or z.lame or pause <= 0 or standing() >= cfg.hole_most then
            how = if down then "it lies already" else "it drops at once"
            fall(one, true)
        else
            how = "it stands"
            to_state(one, "jerks")
            Game.call("PED::SET_PED_CAN_RAGDOLL", "h,b->", ped, false)
            Zombies.stagger(z, true)
            z.busy_until = 0.0
            Zombies.hold(z, JERK_FOR + LINED_WITHIN + pause + 1)
        end
    end
    table.insert(all, one)
    Events.fire("holed", z, theirs)
    if not theirs then
        Events.fire("gore", z, string.format("o %d %d", dx * 100, dy * 100))
    end
    note(string.format("right through, from the %s, %d pieces fly, %s, %s", if one.front then "front" else "back", flown, if one.prop ~= nil then "with a lining" else "without a lining", how))
    return true
end

-- What it does then -----------------------------------------------------------------------------------

-- The game forgets this every frame.
local function reach(ped: string, part: number, how: number, x: number, y: number, z: number)
    Game.call("PED::SET_IK_TARGET", "h,i32,h,i32,v3,i32,i32,i32->", ped, part, Game.NOBODY, -1, x, y, z, how, 200, 200)
end

local function times(a: { number }, b: { number }): number
    return a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
end

local function one_long(a: { number }): ({ number }, number)
    local long = math.max(1e-5, math.sqrt(times(a, a)))
    return { a[1] / long, a[2] / long, a[3] / long }, long
end

-- A line of the world as the bone has it.
local function seen_by(axes: { { number } }, v: { number }): { number }
    return { times(axes[1], v), times(axes[2], v), times(axes[3], v) }
end

-- Tips its head or its back over, forward and to its right, by so many degrees. Which way a bone's own axes point is not taken on
-- trust: the lines it turns about are those of the body, as the bone has them at that moment.
local function tip_with_vise(one: One, bone: string, name: string, forward: number, aside: number): (boolean, string?)
    local a, turns = middle(one.ped), if no_bend then {} else Bodies.turns(one.ped, bone)
    local axes = turns[USUAL_WAY]
    if a == nil or axes == nil then
        return true, nil
    end
    local m = a.m
    local about = {}
    for i = 1, 3 do
        about[i] = aside * m[i][2] - forward * m[i][1]
    end
    local line, angle = one_long(about)
    if angle < 0.01 then
        line, angle = { 1, 0, 0 }, 0
    end
    return Host.bend_about(one.ped, { [name] = { line = (one_long(seen_by(axes, line))), angle = math.rad(angle) } }, BEND_MS)
end

local function tip(one: One, bone: string, name: string, forward: number, aside: number)
    local back = name == "skel_spine3"
    if not back then
        Host.lean(one.ped, "aside", aside, BEND_MS, function()
            return true, nil -- comes with the other
        end)
    end
    local fine, problem = Host.lean(one.ped, if back then "back" else "neck", forward, BEND_MS, function()
        return tip_with_vise(one, bone, name, forward, aside)
    end)
    if not fine then
        no_bend = true
        note("nobody can bend here: " .. tostring(problem))
    end
end

local function smooth(t: number): number
    t = math.clamp(t, 0, 1)
    return t * t * (3 - 2 * t)
end

-- Its arms. The game doesn't take hands anywhere on somebody who stands there like that, so our plugin bends them
-- (native/gto-arms.c). It wants the places from the hips on, and forgets them when they are not said again.
Host.on_plugin(SAYS, function(text: string)
    if text == "other places" then
        local cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
        local far = {}
        for _, one in all do
            local x, y, z = Game.position(one.ped)
            if cx ~= nil and x ~= nil then
                table.insert(far, string.format("%.1f m %s", Game.distance(cx, cy, cz, x, y, z), one.view))
            end
        end
        note("another model of the body, its arms are learned anew; holes are at " .. table.concat(far, ", "))
        return
    end
    arms_ready = text == "ready 1"
    note(if arms_ready then "arms can go up" elseif text == "fault" then "arms: the plugin ran into something and leaves them alone" else "arms: not yet, or not in this game")
end)

local function in_hex(ped: string): string
    return (string.gsub(ped, ".", function(c)
        return string.format("%02x", string.byte(c))
    end))
end

local function arms(one: One)
    local how = HANDS[cfg.hole_reach]
    local t = Game.now - one.at - ARMS_AT
    if not cfg.hole_hands or not arms_ready or t < 0 then
        return
    end
    local hips, neck = Bodies.trunk(one.ped)
    if hips == nil or neck == nil then
        return
    end
    local high = Game.distance(hips.x, hips.y, hips.z, neck.x, neck.y, neck.z) * cfg.hole_high / 100
    local on = if how == UP then 0 elseif how == TO_HOLE then 1 else smooth((t - SHOCKED_FOR) / ARMS_ON_IN)
    local places = {}
    for _, side in { -1, 1 } do
        local to = {}
        for i = 1, 3 do
            to[i] = HAND_UP[i] + (HAND_ON[i] - HAND_UP[i]) * on
        end
        local shake = TREMBLES_BY * math.sin(Game.now * TREMBLES + side)
        table.insert(places, string.format("%d %d %d", math.round(to[1] * side * 1000), math.round((to[2] + further(one.ped)) * 1000), math.round((to[3] + high + shake) * 1000)))
    end
    Host.tell_plugin(TELL, string.format("reach %s %d %s", in_hex(one.ped), math.round(smooth(t / ARMS_IN) * 100), table.concat(places, " ")))
end

-- Head down, and at the hole.
local function stare(one: One, t: number)
    local down = math.min(1, t / DOWN_IN)
    down = down * down * (3 - 2 * down)
    local a = middle(one.ped)
    if a == nil then
        return
    end
    if cfg.hole_looks then
        if cfg.hole_gaze ~= GAZE_ONLY then
            tip(one, "SKEL_Neck1", "skel_neck1", cfg.hole_bend * down, math.sin(t * SWAYS) * SWAYS_BY)
        end
        if cfg.hole_gaze ~= NECK_ONLY then
            reach(one.ped, IK_HEAD, 0, from(a, 0, 0.32, -0.12))
        end
    else
        tip(one, "SKEL_Neck1", "skel_neck1", 0, math.sin(t * SWAYS) * SWAYS_BY)
    end
end

local function finish(one: One)
    to_state(one, "done")
    if not one.theirs and one.z.ped == one.ped and Game.exists(one.ped) and not Game.dead(one.ped) then
        Hits.bonus(one.z, FULL, player_ped())
    end
end

local function act(one: One)
    local ped, t = one.ped, Game.now - one.since
    if one.state == "done" then
        return
    elseif one.z.ped ~= ped or Game.dead(ped) then
        Game.call("PED::SET_PED_CAN_RAGDOLL", "h,b->", ped, true)
        to_state(one, "done")
        return
    elseif one.state == "falls" then
        if t >= DIES_AFTER then
            finish(one)
        end
        return
    elseif Game.call("PED::IS_PED_RAGDOLL", "h->b", ped) == true then -- something else took it off its feet
        note("it could not keep its feet")
        fall(one, true)
        return
    end
    if one.state ~= "walks" and one.heading ~= nil then -- or it turns away from you, to where it wanted to go
        local now = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
        if type(now) == "number" and math.abs((now - one.heading + math.pi) % (2 * math.pi) - math.pi) > TURNED then
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, one.heading)
        end
    end
    arms(one)
    if one.state == "jerks" then
        -- Only its back gives way. Putting the body itself back a little pulled loose shirts out into a strip metres long.
        tip(one, "SKEL_Spine3", "skel_spine3", JERK * math.sin(math.pi * math.min(1, t / JERK_FOR)) * (if one.front then -1 else 1), 0)
        if t >= JERK_FOR then
            to_state(one, "stands")
        end
    elseif one.state == "stands" then
        stare(one, t)
        if one.prop ~= nil and one.lined_at == nil and Game.now - one.at < LINED_WITHIN then
            one.since = math.max(one.since, Game.now - DOWN_IN) -- time only counts once there is flesh in it
        end
        if t >= math.max(DOWN_IN, one.long or cfg.hole_pause) then
            if one.long == nil and math.random() * 100 < cfg.hole_steps then
                to_state(one, "walks")
                one.z.still_until = Game.now + WALKS_FOR + 1 -- it goes nowhere else, and gets hold of nobody
                Game.call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", ped, player_ped(), -1, WALKS_UP_TO, 1.0)
                note("it comes on")
            else
                fall(one, falls_back())
            end
        end
    elseif one.state == "walks" then
        local x, y, z = Game.position(ped)
        local px, py, pz = Game.position(player_ped())
        if t >= WALKS_FOR or x == nil or px == nil or (t > 0.4 and Game.distance(x, y, z, px, py, pz) < WALKS_UP_TO + 0.1) then
            fall(one, false)
        end
    end
end

local function lining(one: One, dt: number)
    local prop = one.prop
    if prop == nil then
        return
    end
    local fine, problem = Host.update_worn_prop(prop, dt, true, one.ped)
    if not fine then
        Host.problem("holes: " .. tostring(problem))
        unline(one)
        one.settled, one.empty = true, true
    elseif one.settled then
        local text = Bodies.settle(one.rests, prop, one.ped, one.state == "done" or one.state == "falls" and Game.dead(one.ped))
        if text ~= nil then
            note("the lining is " .. text)
        end
    elseif prop:is_worn() then
        one.settled = true
        one.lined_at = Game.now
        one.bleeds_at = Game.now + BLEEDS_EVERY
        local off, turned = Host.worn_off(prop)
        note(string.format("the lining is on after %.2f s, %s", Game.now - one.at, if off ~= nil and turned ~= nil then string.format("%.0f cm and %.0f degrees off", off * 100, turned) else "place unknown"))
        local sizes = ON_IT[cfg.hole_on_it]
        if next(sizes) ~= nil and Bleeds.ready() then
            for _, back in { false, true } do
                Bleeds.on_bone(one.ped, prop, sizes, SKIN, back)
            end
        end
    elseif Game.now - one.at > (if one.state ~= "done" then ON_WITHIN else ON_DEAD_WITHIN) then
        one.settled = true
        note("the lining did not get on, so the hole is closed")
        unline(one)
        one.empty = true
    end
end

-- The burst goes on dripping where it was for some seconds, in the air, once the body has fallen or walked on.
local function clear_air(one: One, now: boolean)
    if one.sprays == nil or not (now or (one.state ~= "jerks" and one.state ~= "stands" and Game.now - one.at >= SPRAYS_FOR)) then
        return
    end
    for _, spot in one.sprays do
        Game.call("GRAPHICS::REMOVE_PARTICLE_FX_IN_RANGE", "v3,f32->", spot[1], spot[2], spot[3], SPRAY_WIDE)
    end
    one.sprays = nil
end

-- On its own bone, so that nothing stays in the air when it falls.
local function bleed(one: One)
    if ON_IT[cfg.hole_on_it][Bleeds.BLOOD] == nil or Game.now < one.bleeds_at or one.prop == nil or not (one.state == "stands" or one.state == "walks") or Game.now - one.at > 8 or not Bleeds.ready() then
        return
    end
    one.bleeds_at = Game.now + BLEEDS_EVERY * between(0.7, 1.3)
    Bleeds.on_bone(one.ped, one.prop, { [Bleeds.BLOOD] = 0.35 }, SKIN, math.random() < 0.5)
end

-- Whose chest it is ------------------------------------------------------------------------------------

local function may_have_one(z: any): boolean
    return cfg.hole and z.gruesome and cfg.blood == "Gory" and Game.exists(z.ped) and not holed[z.ped] and Hollows.ready()
end

local function carries_shotgun(player: string): boolean
    return Game.call("WEAPON::GET_WEAPONTYPE_GROUP", "u32->i32", Hits.weapon(player)) == SHOTGUN
end

-- The way from you to it along the ground, when that is close enough and straight enough on its front or its back.
local function shot_at(z: any, player: string): (number?, number)
    local x, y, height = Game.position(z.ped)
    local px, py, pz = Game.position(player)
    if x == nil or px == nil or Game.distance(x, y, height, px, py, pz) > cfg.hole_far then
        return nil, 0
    end
    local dx, dy = x - px, y - py
    local far = math.sqrt(dx * dx + dy * dy)
    local frame = Bodies.frame(z.ped)
    if far < 0.05 or frame == nil then
        return nil, 0
    end
    dx, dy = dx / far, dy / far
    local fx, fy = frame.m[1][2], frame.m[2][2]
    local flat = math.sqrt(fx * fx + fy * fy)
    if flat > 0.5 and math.abs(dx * fx + dy * fy) / flat < STRAIGHT then
        return nil, 0
    end
    return dx, dy
end

function Landed.goes_through(z: any): boolean
    local player = player_ped()
    return may_have_one(z) and carries_shotgun(player) and Bodies.may_break(z) and shot_at(z, player) ~= nil
end

-- A shotgun throws people off their feet, and from there nobody can stand and look down at himself. So whoever's chest you
-- aim at up close keeps his feet for as long as you do.
local function brace(player: string)
    for ped, until_when in braced do
        if Game.now >= until_when or Game.dead(ped) then -- a dead one has to go limp
            braced[ped] = nil
            if Game.exists(ped) then
                Game.call("PED::SET_PED_CAN_RAGDOLL", "h,b->", ped, true)
            end
        end
    end
    if cfg.hole_pause <= 0 then
        return
    end
    local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
    if cx == nil then
        return
    end
    for _, z in Zombies.list do
        local x, y, height = nil, 0.0, 0.0
        if Game.exists(z.ped) then
            x, y, height = Game.position(z.ped)
        end
        if x == nil then
            continue
        end
        local along = (x - cx) * dx + (y - cy) * dy + (height - cz) * dz
        if along <= 0 or along > cfg.hole_far + 6 or Game.distance(cx + dx * along, cy + dy * along, cz + dz * along, x, y, height) > 1.2 then
            continue
        end
        if not may_have_one(z) or Game.dead(z.ped) or z.lame or not Bodies.may_break(z) or shot_at(z, player) == nil then
            continue
        end
        local a = middle(z.ped)
        if a ~= nil then
            local far = (a.o[1] - cx) * dx + (a.o[2] - cy) * dy + (a.o[3] - cz) * dz
            if Game.distance(cx + dx * far, cy + dy * far, cz + dz * far, a.o[1], a.o[2], a.o[3]) < BRACED_AT then
                if braced[z.ped] == nil then
                    Hollows.meet(z.ped)
                    if not Heads.is_down(z.ped) then
                        Game.call("PED::SET_PED_CAN_RAGDOLL", "h,b->", z.ped, false)
                    end
                end
                braced[z.ped] = Game.now + BRACED_FOR
            end
        end
    end
end

-- Whether any of it went into the chest.
local function in_chest(z: any, hits: any): boolean
    local hips, neck = Bodies.trunk(z.ped)
    if hips == nil or neck == nil then
        return false
    end
    local long = Game.distance(hips.x, hips.y, hips.z, neck.x, neck.y, neck.z)
    for _, hit in hits do
        if hit.chest then
            return true
        elseif hit.limb == nil then
            if hit.within ~= nil then
                local high = hit.within.z / long
                if high >= CHEST[1] and high <= CHEST[2] then
                    return true
                end
            elseif not hit.belly then
                return true
            end
        end
    end
    return false
end

Events.on("landed", function(z, hits, head)
    if head or not may_have_one(z) then
        for _, one in all do -- a second shot, and that is that
            if one.ped == z.ped and not head and one.long == nil and (one.state == "stands" or one.state == "walks") then
                fall(one, true)
            end
        end
        return
    end
    local player = player_ped()
    if not carries_shotgun(player) or not Bodies.may_break(z) or not in_chest(z, hits) or math.random() * 100 >= cfg.hole_often then
        return
    end
    local dx, dy = shot_at(z, player)
    if dx ~= nil then
        blast(z, dx, dy)
    end
end)

Events.on("gore_from", function(z, word)
    local dx, dy = string.match(word, "^o (%-?%d+) (%-?%d+)$")
    if dx ~= nil and may_have_one(z) and Bodies.may_break(z) then
        blast(z, tonumber(dx) :: number / 100, tonumber(dy) :: number / 100, nil, true)
    end
end)

-- Every frame -----------------------------------------------------------------------------------------

local function let_go(one: One)
    unline(one)
    clear_air(one, true)
    if Game.exists(one.ped) then
        Hollows.mend(one.ped)
        Game.call("PED::SET_PED_CAN_RAGDOLL", "h,b->", one.ped, true)
        if one.state ~= "done" and one.z.ped == one.ped then
            one.z.still_until = Game.now
        end
    end
    holed[one.ped] = nil
end

local function close_all()
    for _, one in all do
        let_go(one)
    end
    table.clear(all)
end

local function forget_everything()
    drop_pieces()
    for model in here do
        Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Host.model_hash(model))
    end
    table.clear(here)
    Bleeds.let_go("holes")
    looked_for_models, asked_for = -math.huge, false
end

local was_on = false

Events.on("tick", function(dt)
    if was_on and not cfg.hole then
        close_all()
    end
    was_on = cfg.hole
    local player = player_ped()
    local armed = cfg.hole and #Zombies.list > 0 and cfg.blood == "Gory" and Hollows.ready() and Game.exists(player) and carries_shotgun(player)
    if armed then
        armed_at = Game.now
        ask_for_everything()
        local x, y, z = Game.position(player)
        if x ~= nil then
            make_ready(x, y, z)
        end
        brace(player)
    elseif next(braced) ~= nil then
        for ped in braced do
            if Game.exists(ped) then
                Game.call("PED::SET_PED_CAN_RAGDOLL", "h,b->", ped, true)
            end
        end
        table.clear(braced)
    end
    move_pieces()
    for i = #all, 1, -1 do
        local one = all[i]
        if not Game.exists(one.ped) then
            unline(one)
            clear_air(one, true)
            holed[one.ped] = nil
            table.remove(all, i)
        else
            act(one)
            one.view = if one.empty then "none" else view_of(one.ped, one.view) -- one only sees road or nothing in an empty one
            Hollows.look(one.ped, one.view, top_of(one.ped))
            lining(one, dt)
            bleed(one)
            clear_air(one, false)
        end
    end
    for i = #leaving, 1, -1 do
        local one = leaving[i]
        Host.update_worn_prop(one.prop, dt, false, if Game.exists(one.ped) then one.ped else Game.NOBODY)
        if Game.now >= one.gone_at and Host.is_tidy(one.prop) then
            table.remove(leaving, i)
        end
    end
    if asked_for and Game.now - armed_at > KEPT_FOR and #all == 0 and #leaving == 0 then
        forget_everything()
    end
end)

Events.on("started", function()
    lines = 0
end)

Events.on("unload", function()
    for _, one in all do
        if one.prop ~= nil then
            one.prop:remove("unload")
        end
        if Game.exists(one.ped) then
            Game.call("PED::SET_PED_CAN_RAGDOLL", "h,b->", one.ped, true)
        end
    end
    for _, one in leaving do
        one.prop:remove("unload")
    end
    table.clear(all)
    table.clear(leaving)
    forget_everything()
end)

-- For testers: whatever the look and the weapon, but never through anybody who is not grown ------------

Settings.number({ tab = "Testing", key = "hole_high", label = "Hole: how high", help = "On the way from the hips to the neck.", unit = "%", default = 62, min = 45, max = 90, step = 1, presets = { 58, 62, 66, 70 } })
Settings.number({ tab = "Testing", key = "hole_ahead", label = "Hole: the flesh further ahead", help = "If the lining sticks out of the back or the front.", unit = " cm", default = 0, min = -8, max = 8, step = 1, presets = { -3, 0, 3 } })
Settings.number({ tab = "Testing", key = "hole_ahead_women", label = "Hole: and on women so much more", help = "If the ring is hidden in the top.", unit = " cm", default = 2, min = -8, max = 8, step = 1, presets = { 0, 2, 3, 5 } })
Settings.number({ tab = "Testing", key = "hole_bend", label = "Hole: how far the head goes down", help = "Below 0 is the other way, if it looks up.", unit = " degrees", default = 40, min = -70, max = 70, step = 5, presets = { -40, 20, 40, 60 } })
Settings.choice({ tab = "Testing", key = "hole_gaze", label = "Hole: it looks down with", help = "Pick what looks best.", default = GAZE_ONLY, options = { GAZE_ONLY, NECK_ONLY, BOTH } })

Settings.choice({ tab = "Testing", key = "hole_on_it", label = "Hole: bleeds on the body", help = "A: not at all. B: blood. C: flesh. D: as A, no lining. E: as A, no pieces.", default = "A", options = { "A", "B", "C", "D", "E" } })

Settings.choice({ tab = "Testing", key = "hole_reach", label = "Hole: its hands come up with", help = "A: up in shock, then to the hole. B: only to it. C: only up.", default = "A", options = { "A", "B", "C" } })

local function test(long: number?)
    ask_for_everything()
    local player = player_ped()
    local x, y, height = Game.position(player)
    local best, far = nil, math.huge
    for _, z in Zombies.list do
        if x ~= nil and Game.exists(z.ped) and not Game.dead(z.ped) and not holed[z.ped] and Bodies.may_break(z) then
            local zx, zy, zz = Game.position(z.ped)
            if zx ~= nil and Game.distance(x, y, height, zx, zy, zz) < far then
                best, far = z, Game.distance(x, y, height, zx, zy, zz)
            end
        end
    end
    if best == nil or not Hollows.ready() then
        Host.log("hole: " .. (if best == nil then "no zombie near" else "bodies can't give way now, see Guts > Room in the body"))
        return
    end
    armed_at = Game.now
    local zx, zy = Game.position(best.ped)
    local dx, dy = zx - x, zy - y
    local flat = math.max(0.05, math.sqrt(dx * dx + dy * dy))
    if not blast(best, dx / flat, dy / flat, long) then
        Host.log("hole: this body can't have one")
    end
end

Settings.action({ tab = "Testing", key = "hole_now", label = "Blast through a chest", help = "The nearest zombie, as a shotgun would. All of it, to the fall.", run = function()
    test(nil)
end })
Settings.action({ tab = "Testing", key = "hole_stands", label = "The same, and it stands for a minute", help = "To look at it and to film it.", run = function()
    test(60)
end })
Settings.action({ tab = "Testing", key = "hole_close", label = "Close all holes", help = "And let those zombies go.", run = close_all })

return Holes
end

parts["core/hollows"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Lets a zombie's body give way where it is hurt: deep where a belly tears open, so that the wound lies inside it, and a
-- little where a bullet went in. For addons/guts.luau.
--
-- The plugin does it (plugins/gto-bodies.asi, source in native/gto-depth.c). It has to work while the game starts, so it is told here
-- whether the player wants it, and goes by that from the next start on: while the setting is off it touches nothing. Where
-- it can't, wounds sit on the clothes as before. After two starts in a row that failed with it on, it stays out, the setting goes off and you are told.
--
-- Places are in the pose that bodies are modeled in, in metres: x across, y to the back, z up, 0 at the hips. How hits add
-- up and how a hollow is written down is after Enhanced Gore 1.2 by HowardTW (MIT, see licenses/Enhanced-Gore.txt).

local Bodies = require("@/core/joined")("core/body_parts")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")

local TELL, SAYS = "gto.depth", "gto.depth.says"
local ASK_AGAIN, TIMES = 5.0, 4 -- seconds, and how often at most
local MOST = 6 -- hollows in one body
local WIDE, THICK = 0.17, 0.135 -- half of a body
local TOP, LOW = 0.95, -0.05 -- parts of the way from the hips to the neck: hits further up or down make none
local SAME = 0.065 -- metres: a hit this near an old one makes that one deeper
local BESIDE = 0.10 -- and one this near an open one makes none
local FIRST, DEEPEST, AFTER = 0.015, 0.045, 5 -- metres after one shot, and after so many in the same place
local OPEN = 7 -- the depth of an open one, as it is written down
local LOGGED = 40
local CUT_OUT = { [-1] = 1, [1] = 2 } -- how a hole right through is made, leaning one way or the other; see native/make_through.py
local THROUGH_AT = 0.125 -- metres: from the middle of a chest to its front and to its back

Settings.switch({ tab = "Guts", key = "gut_depth", label = "Wounds go into the body", help = "The body itself gives way. Restart the game after switching it on.", default = false })
Settings.number({ tab = "Guts", key = "gut_deep", label = "How deep the wound lies", help = "With the body giving way. Less if it is hidden in there.", unit = " cm", default = 3, min = 0, max = 12, step = 1, presets = { 0, 2, 3, 5 } })
Settings.switch({ tab = "Guts", key = "gut_dents", label = "Shots leave hollows", help = "With the body giving way. Each shot in the same place makes it deeper.", default = true })

-- To find out whether poles and cars flicker because of this (bug 251). Works at once, without a new start.
local TIDY = { ["Only ours"] = "tidy ours", ["Everyone, as in 1.4"] = "tidy all", ["Nothing at all"] = "tidy none" }
Settings.choice({ tab = "Testing", key = "depth_tidy", label = "Deep wounds: what is written", help = "For finding a flicker. With Nothing at all no new deep wounds show.", default = "Only ours", options = { "Only ours", "Everyone, as in 1.4", "Nothing at all" } })
local SEES = 2.0 -- seconds in the city before a word about it
local COUNT_EVERY = 60.0 -- seconds

type Hollow = { x: number, y: number, z: number, down: number, weight: number, open: boolean }
type Shot = { right: number, ahead: number, up: number, weight: number }
-- How the clothes and the skin under them go along with a hole right through (native/make_kept.py): they follow the bones, or hang as the
-- game has them, and the skin may go wider than they do.
local NO_CLOTH, SHUT, KEPT, WIDER, NOT_IN_CLOTH = 0x80000000, 0x80000, 0x100000, 0x200000, 0x60000
-- Seen in the game with "loose": nothing bare on a dozen women. The game's own cloth is not told of the hole then.
type Top = "bones" | "loose"
local TOPS: { [Top]: number } = { bones = NO_CLOTH, loose = KEPT + WIDER + NOT_IN_CLOTH }

-- What there is of a hole right through: one can see through it, the body keeps its shape in there, or the body is left as it is.
type View = "open" | "shut" | "none"
type Person = { ped: string, waiting: { Shot }, neck: number?, side: number, hollows: { Hollow }, at: { x: number, up: number }?, through: { high: number, wide: number, leans: number, view: View, top: Top }? }

local cfg = Rules.values
local people: { [string]: Person } = {} -- by body
local by_hex: { [string]: string } = {}
local ready: boolean? = nil -- nil: not known yet
local why = ""
local told = "" -- which reason the log has already
-- Tequila's Native has the game's programs ready before the game starts. The plugin makes ours for it once, and it takes them at the next start.
local STATES: { [string]: string } = { making = "Getting ready", once = "Start the game again", files = "Switch Native off", native = "Switch Native off" }
local failed = false -- the last two starts of the game with it on
local untold, plays = false, 0.0 -- whether you still have to be told, and for how many seconds you can see the city
local wanted: boolean? = nil -- what the plugin was told
local asked_at, asked = -math.huge, 0
local lines = 0
local tidied: string? = nil -- what the plugin was told
local counted_at = 0.0

local Hollows = {}

local function note(text: string)
    lines += 1
    if lines <= LOGGED then
        Host.log("guts: " .. text)
    end
end

Settings.info({
    tab = "Guts",
    key = "depth_state",
    label = "Room in the body",
    help = "On Tequila's Native: start the game once more. If it says switch Native off, do so for holes.",
    has_help = true,
    text = function()
        return if ready then "Ready" elseif not cfg.gut_depth then (if failed then "Off, two starts failed" else "Switch it on first") elseif why == "off" then "Restart the game" elseif why == "programs" then "Not with this runner" elseif STATES[why] then STATES[why] elseif ready == false then "Not in this game" else "Asking"
    end,
})

local function in_hex(ped: string): string
    local hex = string.gsub(ped, ".", function(c)
        return string.format("%02x", string.byte(c))
    end)
    return hex
end

-- Writing it down --------------------------------------------------------------------------------------

local function steps(value: number, from: number, by: number, most: number): number
    return math.clamp(math.round((value - from) / by), 0, most)
end

local function depth(h: Hollow): number
    return FIRST + (DEEPEST - FIRST) * math.sqrt(math.clamp((h.weight - 1) / (AFTER - 1), 0, 1))
end

local function word(h: Hollow): string
    local deep = if h.open then OPEN else steps(depth(h), 0.015, 0.0055, OPEN - 1)
    local place = steps(h.x, -0.255, 0.002, 255) + steps(h.y, -0.255, 0.002, 255) * 0x100 + steps(h.z, -0.05, 0.0015, 511) * 0x10000
    return string.format("%08x", place + steps(h.down, 0, 0.65 / 3, 3) * 0x2000000 + deep * 0x8000000)
end

local function send(p: Person)
    if p.neck == nil then
        return
    end
    table.sort(p.hollows, function(a, b)
        if a.open ~= b.open then
            return a.open
        end
        return a.weight > b.weight
    end)
    while #p.hollows > MOST do
        table.remove(p.hollows)
    end
    local words = {}
    local t = p.through
    if t ~= nil and t.view ~= "none" then -- a hole right through, once from the front and once from the back
        for _, y in { -THROUGH_AT, THROUGH_AT } do
            local place = steps(0, -0.255, 0.002, 255) + steps(y, -0.255, 0.002, 255) * 0x100 + steps(t.high * p.neck, -0.05, 0.0015, 511) * 0x10000
            table.insert(words, string.format("%08x", place + CUT_OUT[t.leans * p.side] * 0x2000000 + OPEN * 0x8000000 + (t.wide - 1) * 0x40000000))
        end
    end
    for _, h in p.hollows do
        if #words < MOST then
            table.insert(words, word(h))
        end
    end
    Host.tell_plugin(TELL, if #words > 0 then (if t ~= nil and t.view ~= "none" then "through " else "wounds ") .. in_hex(p.ped) .. " " .. (if t ~= nil and t.view ~= "none" then string.format("%08x ", TOPS[t.top] + (if t.view == "shut" then SHUT else 0)) else "") .. table.concat(words, " ") else "whole " .. in_hex(p.ped))
end

-- Onto the skin of a body that is as wide and thick as most are: how far out, and how much a hollow there leads down.
local function on_skin(x: number, y: number, high: number): (number, number, number)
    local out = math.sqrt((x / WIDE) ^ 2 + (y / THICK) ^ 2)
    if out > 1e-3 then
        local most = if high < 0.6 then 1.07 - 0.35 * math.max(0, high - 0.4) else math.max(0.6, 1 - 1.2 * (high - 0.6))
        local to = math.min(most, math.max(0.72 * most, out)) / out
        x, y = x * to, y * to
    else
        y = -THICK
    end
    local ix, iy = -x / WIDE ^ 2, -y / THICK ^ 2
    local long = math.max(1e-6, math.sqrt(ix * ix + iy * iy))
    ix, iy = ix / long, iy / long
    local back = 0.03 * math.max(0, -iy) -- the game feels hits on the back further in
    return x - ix * back, y - iy * back, 0.65 * math.clamp((high - 0.58) / 0.27, 0, 1)
end

-- People ----------------------------------------------------------------------------------------------

local function forget(ped: string)
    if people[ped] ~= nil then
        people[ped] = nil
        by_hex[in_hex(ped)] = nil
        Host.tell_plugin(TELL, "whole " .. in_hex(ped))
    end
end

local function person(ped: string): Person
    local p = people[ped]
    if p == nil then
        p = { ped = ped, waiting = {}, neck = nil, side = 1, hollows = {}, at = nil, through = nil }
        people[ped] = p
        by_hex[in_hex(ped)] = ped
        Host.tell_plugin(TELL, "ask " .. in_hex(ped))
    end
    return p
end

-- Puts the open one in, once it is known how this body is made.
local function put_open(p: Person)
    local at, neck = p.at, p.neck
    if at == nil or neck == nil then
        return
    end
    p.at = nil
    local x = at.x * p.side
    for i = #p.hollows, 1, -1 do
        local h = p.hollows[i]
        if h.y < 0 and math.sqrt((h.x - x) ^ 2 + (h.z - at.up) ^ 2) < BESIDE then
            table.remove(p.hollows, i)
        end
    end
    table.insert(p.hollows, { x = x, y = -THICK, z = at.up, down = 0, weight = 100, open = true })
    send(p)
end

-- Such a hit, once it is known how this body is made.
local function dent(p: Person, neck: number, shot: Shot)
    local high = shot.up / neck
    if high > TOP or high < LOW then
        return
    end
    local x, y, down = on_skin(shot.right * p.side, -shot.ahead, high)
    local best, near = nil, SAME
    for _, h in p.hollows do
        local far = math.sqrt((h.x - x) ^ 2 + (h.y - y) ^ 2 + (h.z - shot.up) ^ 2)
        if h.open and far < BESIDE then
            return
        elseif not h.open and far < near then
            best, near = h, far
        end
    end
    if best ~= nil then
        best.weight += shot.weight
    else
        table.insert(p.hollows, { x = x, y = y, z = shot.up, down = down, weight = shot.weight, open = false })
    end
    send(p)
end

local function on(): boolean
    return cfg.gut_depth and ready == true
end

-- A belly tears open: so far to its own right, and up from the hips. True when the body gives way there.
function Hollows.open(ped: string, right: number, up: number): boolean
    if not on() then
        return false
    end
    local p = person(ped)
    p.at = { x = right, up = up }
    put_open(p)
    return true
end

-- Whether bodies can give way now.
function Hollows.ready(): boolean
    return on()
end

-- Asks how this body is made, so that whatever happens to it next shows at once.
function Hollows.meet(ped: string)
    if on() then
        person(ped)
    end
end

-- An oval right through the chest, so high (a part of the way from the hips to the neck), 1 to 4 wide and leaning one way
-- (-1) or the other (1). True when bodies can give way.
function Hollows.through(ped: string, high: number, wide: number, leans: number, view: View, top: Top): boolean
    if not on() then
        return false
    end
    local p = person(ped)
    p.through = { high = high, wide = wide, leans = leans, view = view, top = top }
    send(p) -- or as soon as it is known how this body is made
    return true
end

-- Whole again, when the wound that was in there is gone. A hole right through stays.
function Hollows.close(ped: string)
    local p = people[ped]
    if p == nil or p.through == nil then
        forget(ped)
        return
    end
    p.at = nil
    for i = #p.hollows, 1, -1 do
        if p.hollows[i].open then
            table.remove(p.hollows, i)
        end
    end
    send(p)
end

-- Whole again, with nothing left in it at all.
function Hollows.mend(ped: string)
    forget(ped)
end

-- A bullet went into the body, so far to its own right, ahead and up from the hips.
function Hollows.hit(ped: string, within: Bodies.Spot, weight: number)
    if not on() or not cfg.gut_dents then
        return
    end
    local p = person(ped)
    local shot = { right = within.x, ahead = within.y, up = within.z, weight = weight }
    if p.neck ~= nil then
        dent(p, p.neck, shot)
    elseif #p.waiting < MOST then
        table.insert(p.waiting, shot) -- until it is known how this body is made
    end
end

-- The plugin ------------------------------------------------------------------------------------------

Host.on_plugin(SAYS, function(text: string)
    local state, reason = string.match(text, "^ready (%d) ?(.*)$")
    if state ~= nil then
        if (state == "1") ~= ready then
            note(if state == "1" then "bodies can give way" else "bodies stay whole: " .. tostring(reason))
        end
        ready, why = state == "1", string.match(tostring(reason), "^%a*") or ""
        if why == "last" then
            if not failed then
                failed, untold = true, true
            end
            note("the game did not get as far as the city the last two times with this on, so it is off now")
            Settings.set("gut_depth", false)
        elseif why == "off" then
            asked = TIMES -- not before the next start
        elseif why == "making" then
            asked = 0 -- it takes a moment
        elseif why == "once" and told ~= why then
            told = why
            note("the programs for Tequila's Native are made, and it takes them when the game starts again")
            Notices.say("Wounds go into the body from the next start of the game on. Close it and start it once more")
        elseif STATES[why] ~= nil and told ~= why then
            told = why
            note("Tequila's Native did not take our programs, so wounds stay on the skin. With Native off they go in")
        elseif why == "programs" and told ~= why then
            told = why
            note("the plugin saw none of the programs that shape people: this runner made them earlier or has its own, so wounds stay on the skin")
        end
        return
    end
    local wrote, own, others, held, kind, low, high = string.match(text, "^tidied (%d+) (%d+) (%d+) (%x+) (%x+) (%x+) (%x+)$")
    if wrote ~= nil then
        Host.log(string.format(
            "counts: deep wounds: written %s times, cleared after ours %s, others not empty %s (the last held 0x%s, kind 0x%s), records from 0x%s to 0x%s, \"%s\"",
            wrote, tostring(own), tostring(others), tostring(held), tostring(kind), tostring(low), tostring(high), cfg.depth_tidy
        ))
        return
    end
    local hex, neck, left = string.match(text, "^body (%x+) (%d+) ([01])$")
    local p = if hex ~= nil then people[by_hex[hex] or ""] else nil
    if p ~= nil then
        p.neck = (tonumber(neck) :: number) / 1000
        p.side = if left == "1" then -1 else 1 -- of that pose, to the body's own right
        if p.through ~= nil then
            note(string.format("a hole right through, %d wide, neck at %.3f", p.through.wide, p.neck :: number))
            send(p)
        end
        put_open(p)
        for _, shot in p.waiting do
            dent(p, p.neck :: number, shot)
        end
        table.clear(p.waiting)
        return
    end
    local no, reason_no = string.match(text, "^no (%x+) (.*)$")
    if no ~= nil then
        note("a body stays whole: " .. tostring(reason_no))
        if reason_no == "fault" then
            ready, why = false, "fault"
        end
        if by_hex[no] ~= nil then
            people[by_hex[no]] = nil
            by_hex[no] = nil
        end
    end
end)

-- How much of it there is to be from now on.
function Hollows.look(ped: string, view: View, top: Top)
    local p = people[ped]
    if p ~= nil and p.through ~= nil and (p.through.view ~= view or p.through.top ~= top) then
        p.through.view, p.through.top = view, top
        send(p)
    end
end

Events.on("tick", function(dt)
    if untold then
        plays = if Game.call("DLC::GET_IS_LOADING_SCREEN_ACTIVE", "->b") ~= true and Game.call("CAMERA::IS_SCREEN_FADED_OUT", "->b") ~= true then plays + dt else 0
        if plays >= SEES then
            untold = false
            Notices.say("Wounds in the body are off now: the game did not start twice. Guts in the settings has them")
        end
    end
    if wanted ~= cfg.gut_depth then
        wanted = cfg.gut_depth
        Host.tell_plugin(TELL, if wanted then "on" else "off")
    end
    if cfg.gut_depth and ready == true and (tidied ~= cfg.depth_tidy or Game.now - counted_at >= COUNT_EVERY) then
        Host.tell_plugin(TELL, "count") -- how it was until now
        if tidied ~= cfg.depth_tidy then
            tidied = cfg.depth_tidy
            Host.tell_plugin(TELL, TIDY[cfg.depth_tidy] or "tidy ours")
        end
        counted_at = Game.now
    end
    if cfg.gut_depth and ready ~= true and asked < TIMES and Game.now - asked_at >= ASK_AGAIN and Game.exists(Game.call("PLAYER::PLAYER_PED_ID", "->h")) then
        asked += 1
        asked_at = Game.now
        Host.tell_plugin(TELL, "hello")
    end
    for ped in table.clone(people) do
        if not cfg.gut_depth or not Game.exists(ped) then
            forget(ped)
        end
    end
end)

Events.on("started", function()
    lines = 0
end)

Host.on_unload(function()
    for ped in table.clone(people) do
        forget(ped)
    end
end)

return Hollows
end

parts["core/landed"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Where your bullets really landed on a zombie. For limbs.luau and guts.luau in the add-ons and core/holes.luau, which need
-- the exact spot.
--
-- What bullets.luau goes by is the line you look along. That is right when you aim, but not from the hip at somebody a
-- step away, nor for a shotgun, whose pellets spread and throw the body before anybody can look. The game itself keeps
-- the places for one frame, so it is asked for them. Where it does not say, the line you look along still counts.
--
-- Fires "landed" with the zombie and what was hit, or with nothing hit and true for the head by that line. What was hit
-- is worked out right away, because a body moves on until the event comes.

local Bodies = require("@/core/joined")("core/body_parts")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Zombies = require("@/core/zombies")

local AFTER = 0.3 -- seconds from the shot in which a bullet lands
local WAIT = 0.1 -- and in which the game's word is waited for
local SAME = 0.15 -- the line you look along says nothing new this soon after the game's word
local NEAR = 1.4 -- metres from the middle of a body to a spot on it
local LOGGED = 40
local WIDER = 1.8 -- how much thicker a part is taken to be when a bullet landed on somebody but in none of them
local LINE_WIDER = 1.3 -- the same for the line you look along
local WATCHED, BESIDE, FURTHEST = 2, 1.0, 60 -- how many you look at, and metres from the line you look along, and along it
local BODY: Hit = { limb = nil, piece = 0, belly = false }
local BELLY: Hit = { limb = nil, piece = 0, belly = true }
local CHEST: Hit = { limb = nil, piece = 0, belly = false, chest = true }
local SEARCHED = 2 -- bodies in one frame that are gone over piece by piece; for the others the line you look along counts

type Spot = Bodies.Spot
type Hit = Bodies.Hit
type Ball = Bodies.Ball
type Limb = Bodies.Limb
type Aimed = { ped: string, hit: Hit, at: number }
type Was = { ped: string, balls: { Ball }, hips: Spot?, neck: Spot? }
type Guess = { z: any, ped: string, head: boolean, chest: boolean, hit: Hit, at: number }

local cfg = Rules.values
local guesses: { [any]: Guess } = {} -- by zombie
local aimed: { [any]: Aimed } = {} -- what the line you look along went through in your last shot
local into_belly: { [any]: number } = {} -- when that line last went through the belly, behind an arm too
local into_chest: { [any]: number } = {} -- the same for the chest
local told: { [any]: number } = {} -- when the game last said something about it
local until_at = -math.huge
local lines = 0
local searched = 0 -- in this frame
local was: { [any]: Was } = {} -- where the parts of those you look at were in the frame before
local place = buffer.create(16)

local Landed = {
    -- Set by core/holes.luau: whether a blast in the chest would go right through this one now. Then an arm in front of the
    -- chest does not count.
    goes_through = nil :: ((any) -> boolean)?,
}

local function right_through(z: any): boolean
    return Game.now - (into_chest[z] or -math.huge) < WAIT and Landed.goes_through ~= nil and Landed.goes_through(z)
end

local function note(text: string)
    lines += 1
    if lines <= LOGGED then
        Host.log("landed: " .. text)
    end
end

-- Where your last bullet landed, on whatever that was. The game says so in the frame in which it does.
local function last_place(player: string): Spot?
    buffer.fill(place, 0, 0)
    if Game.call("WEAPON::GET_PED_LAST_WEAPON_IMPACT_COORD", "h,buf->b", player, place) ~= true then
        return nil
    end
    local x, y, z = buffer.readf32(place, 0), buffer.readf32(place, 4), buffer.readf32(place, 8)
    return if x == 0 and y == 0 and z == 0 then nil else { x = x, y = y, z = z }
end

local function in_ball(x: number, y: number, z: number, radius: number): boolean
    return Game.call("MISC::HAS_BULLET_IMPACTED_IN_AREA", "v3,f32,b,b->b", x, y, z, radius, true, false) == true
end

-- Which of these balls a bullet landed in.
local function touched(balls: { Ball }, wider: number): { Ball }
    local list = {}
    for _, ball in balls do
        if in_ball(ball.x, ball.y, ball.z, if ball.limb ~= nil then ball.radius * wider else ball.radius) then
            table.insert(list, ball)
        end
    end
    return list
end

-- What a bullet hit that landed in the body and in no arm or leg.
local function in_body(list: { Ball }): Hit
    for _, ball in list do
        if ball.belly then
            return BELLY
        end
    end
    return BODY
end

-- Of what was touched, the one part that was touched most. Nothing when one landed in the body itself.
local function most_touched(list: { Ball }): Hit?
    local times: { [Limb]: number } = {}
    local best: Ball? = nil
    for _, ball in list do
        local limb = ball.limb
        if limb == nil then
            return nil
        end
        times[limb] = (times[limb] or 0) + 1
        if best == nil or times[limb] > times[best.limb :: Limb] then
            best = ball
        end
    end
    return if best ~= nil then { limb = best.limb, piece = best.piece, belly = false } else nil
end

-- What the line you look along went through, by where the parts were just before the shot: a shotgun throws a body in the
-- same moment. Nothing when it passes by.
local function on_line(balls: { Ball }): Hit?
    local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
    if cx == nil then
        return nil
    end
    -- One bullet stops in what it meets first: an arm held out in front of the chest, not the chest behind it.
    local first: Ball?, front = nil, math.huge
    local single = Bodies.shot_weight() == 1
    local best: Ball?, nearest = nil, LINE_WIDER
    for _, ball in balls do
        local along = (ball.x - cx) * dx + (ball.y - cy) * dy + (ball.z - cz) * dz
        local off = Game.distance(cx + dx * along, cy + dy * along, cz + dz * along, ball.x, ball.y, ball.z) / ball.radius
        if along > 0 and off < nearest then
            best, nearest = ball, off
        end
        if single and along > 0 and off < 1 and along - ball.radius < front then
            first, front = ball, along - ball.radius
        end
    end
    best = first or best
    return if best ~= nil then { limb = best.limb, piece = best.piece, belly = best.belly } else nil
end

-- What bullets hit that landed on this one, when the game does not say where the last one did. That is what you aimed at.
-- When you aimed at nothing, the game is asked piece by piece. It is not exact: a shot in an ankle came back as one in the
-- body too.
local function search(z: any, bullets: number): ({ Hit }, string)
    local line = aimed[z]
    if line ~= nil and line.ped == z.ped and Game.now - line.at < WAIT then
        return { line.hit }, "by the line you look along"
    end
    local hits: { Hit } = {}
    local found: { [Limb]: boolean } = {}
    local now = touched(Bodies.balls(z.ped), 1)
    local trunk = false
    for _, ball in now do
        local limb = ball.limb
        if limb == nil then
            trunk = true
        elseif not found[limb] then
            local hit = Bodies.hit_at(z.ped, ball)
            if hit.limb ~= nil then
                found[hit.limb] = true
                table.insert(hits, hit)
                if bullets <= 1 then
                    break -- one bullet hits one thing
                end
            end
        end
    end
    if #hits > 0 then
        return hits, "by its parts"
    elseif trunk then
        return { in_body(now) }, "by its parts"
    end
    local before = was[z]
    local hit = nil
    if before ~= nil and before.ped == z.ped then
        local then_ = touched(before.balls, 1)
        hit = most_touched(then_)
        if hit ~= nil then
            return { hit }, "by where its parts were"
        elseif #then_ > 0 then
            return { in_body(then_) }, "by where its parts were"
        end
    end
    hit = most_touched(touched(if before ~= nil then before.balls else Bodies.balls(z.ped), WIDER))
    return { hit or BODY }, if hit ~= nil then "close by" else "nowhere in it"
end

-- What has landed on this one in this frame.
local function look(z: any, last: Spot?): { Hit }?
    local count = Game.call("MISC::_GET_NUMBER_OF_BULLETS_IMPACTED_ENTITY", "h,b,b->i32", z.ped, true, false)
    local bullets = if type(count) == "number" then count else 0
    local hits: { Hit } = {}
    local how = "last place known"
    if last ~= nil then
        local x, y, height = Game.position(z.ped)
        if x ~= nil and Game.distance(x, y, height, last.x, last.y, last.z) < NEAR then
            local hit = Bodies.hit_at(z.ped, last)
            if hit.limb == nil and cfg.guts and cfg.gut_depth then
                hit.within = Bodies.within(z.ped, last)
            end
            if bullets > 0 or hit.limb ~= nil or hit.belly then
                table.insert(hits, hit)
            end
        end
    end
    if bullets == 0 and #hits == 0 then
        return nil
    elseif right_through(z) then
        note(string.format("%d on one, by the line you look along: chest", bullets))
        return { CHEST }
    elseif bullets > 1 or #hits == 0 then -- a shotgun, or the last bullet went elsewhere: ask piece by piece
        if searched >= SEARCHED then
            return if #hits > 0 then hits else nil
        end
        searched += 1
        local more, by = search(z, bullets)
        how = if #hits > 0 then how .. " and " .. by else by
        for _, hit in more do
            table.insert(hits, hit)
        end
    end
    if cfg.guts and Game.now - (into_belly[z] or -math.huge) < WAIT then
        local there = false
        for _, hit in hits do
            there = there or hit.belly
        end
        if not there then
            table.insert(hits, BELLY)
        end
    end
    local names = {}
    for _, hit in hits do
        table.insert(names, if hit.limb ~= nil then hit.limb.name .. " " .. hit.piece elseif hit.belly then "belly" else "body")
    end
    note(string.format("%d on one, %s: %s", bullets, how, table.concat(names, ", ")))
    return hits
end

local function wanted(z: any): boolean
    return Game.exists(z.ped) and (z.gruesome and Bodies.may_break(z) or Bodies.has_cuts(z))
end

-- Remembers where the parts of those are that you look at: the nearest two around the middle of the screen.
local function remember()
    local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
    local near: { { z: any, along: number } } = {}
    if cx ~= nil then
        for _, z in Zombies.list do
            local x, y, height = nil, 0.0, 0.0
            if (z.gruesome or z.rare ~= nil) and Game.exists(z.ped) then
                x, y, height = Game.position(z.ped)
            end
            if x ~= nil then
                local along = (x - cx) * dx + (y - cy) * dy + (height - cz) * dz
                if along > 0 and along < FURTHEST and Game.distance(cx + dx * along, cy + dy * along, cz + dz * along, x, y, height) < BESIDE + along * 0.02 then
                    table.insert(near, { z = z, along = along })
                end
            end
        end
    end
    table.sort(near, function(a, b)
        return a.along < b.along
    end)
    table.clear(was)
    for i = 1, math.min(WATCHED, #near) do
        local z = near[i].z
        if Bodies.may_break(z) or Bodies.has_cuts(z) then
            local hips, neck = Bodies.trunk(z.ped)
            was[z] = { ped = z.ped, balls = Bodies.balls(z.ped), hips = hips, neck = neck }
        end
    end
end

Events.on("struck", function(z, head, x, y, height)
    if not (cfg.limbs or cfg.guts or cfg.hole or cfg.rare_limbs) or not wanted(z) then
        return
    end
    if guesses[z] == nil and Game.now - (told[z] or -math.huge) > SAME then
        guesses[z] = { z = z, ped = z.ped, head = head, chest = false, hit = Bodies.hit_at(z.ped, { x = x, y = y, z = height }), at = Game.now }
    end
end)

Events.on("tick", function()
    if not (cfg.limbs or cfg.guts or cfg.hole or cfg.rare_limbs) or cfg.blood ~= "Gory" or #Zombies.list == 0 then
        table.clear(guesses)
        table.clear(was)
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    if Game.call("PED::IS_PED_SHOOTING", "h->b", player) == true then
        until_at = Game.now + AFTER
        local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
        for z, before in was do
            local hit = if before.ped == z.ped then on_line(before.balls) else nil
            aimed[z] = if hit ~= nil then { ped = z.ped, hit = hit, at = Game.now } else nil
            local hips, neck = before.hips, before.neck
            if cx ~= nil and before.ped == z.ped and hips ~= nil and neck ~= nil and Bodies.through_belly(hips, neck, cx, cy, cz, dx, dy, dz) then
                into_belly[z] = Game.now
            end
            if cx ~= nil and before.ped == z.ped and hips ~= nil and neck ~= nil and Bodies.through_chest(hips, neck, cx, cy, cz, dx, dy, dz) then
                into_chest[z] = Game.now
            end
        end
    end
    if Game.now < until_at then
        local last = last_place(player)
        searched = 0
        for _, z in table.clone(Zombies.list) do
            local hits = if wanted(z) then look(z, last) else nil
            if hits ~= nil then
                -- The head is the other way round: what kills is decided by the line you look along, so that says it.
                local guess = guesses[z]
                local head = guess ~= nil and guess.head
                guesses[z] = nil
                told[z] = Game.now
                Events.fire("landed", z, if head then {} else hits, head)
            end
        end
    end
    remember()
    for z, guess in guesses do
        guess.chest = guess.chest or right_through(z)
        if Game.now - guess.at >= WAIT then
            guesses[z] = nil
            if guess.ped == z.ped and Game.exists(z.ped) then
                Events.fire("landed", z, if guess.head then {} elseif guess.chest then { CHEST } else { guess.hit }, guess.head)
            end
        end
    end
end)

local function forget(z: any)
    guesses[z], aimed[z], told[z], was[z], into_belly[z] = nil, nil, nil, nil, nil
    into_chest[z] = nil
end
Events.on("died", forget)
Events.on("removed", forget)
Events.on("started", function()
    lines = 0
end)
Events.on("ended", function()
    table.clear(guesses)
    table.clear(aimed)
    table.clear(into_belly)
    table.clear(into_chest)
    table.clear(told)
    table.clear(was)
end)

return Landed
end

parts["core/objects"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Puts the game's own objects in the world and takes them away again.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")

local FIND_FOR = 5.0 -- seconds to wait for one to appear
local NEAR = 2.0 -- metres from where it was put, unless `find` is told otherwise

type Object = { model: string, x: number, y: number, z: number, handle: string?, since: number }

local Objects = {}

local BRANDS = { prop_am_beer_logger_can_01a = "can", prop_am_energy_blackdragon_can_01a = "can", prop_am_icebox_01a = "sign" }
Objects.branded = setmetatable({}, { __mode = "k" }) :: any -- what is Vice Breeze, and which picture it gets: see addons/vice_breeze.luau

local ours: { [any]: boolean } = setmetatable({}, { __mode = "k" }) :: any -- what `create` made
local whose: { [string]: any } = setmetatable({}, { __mode = "v" }) :: any -- which of them a handle belongs to
local late: { { object: Object, until_at: number } } = {} -- not there yet when it was taken away
local LATE_FOR, next_late = 60.0, 0.0 -- seconds
local BESIDES = { 0, 1, 0.5, 1.5, 0.25, 1.25, 0.75, 1.75 } -- half turns

-- The game does not hand over what it makes, so it has to be looked for. It only ever names the closest one, so when that is
-- another of ours, it is asked again from places around, until it names one that is nobody's.
function Objects.find(object: Object, within: number?): string?
    local near = within or NEAR
    local model = Host.model_hash(object.model)
    for _, mission in { true, false } do
        local handle = Game.call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", object.x, object.y, object.z, near, model, 0, mission)
        if Game.exists(handle) then
            if not ours[object] then
                return handle
            elseif whose[handle] == nil or whose[handle] == object then
                whose[handle] = object
                return handle
            end
            for _, turn in BESIDES do
                local x, y = object.x + math.cos(turn * math.pi) * near, object.y + math.sin(turn * math.pi) * near
                handle = Game.call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", x, y, object.z, near, model, 0, mission)
                if Game.exists(handle) and (whose[handle] == nil or whose[handle] == object) then
                    whose[handle] = object
                    return handle
                end
            end
        end
    end
    return nil
end

function Objects.create(model: string, x: number, y: number, z: number): Object
    Game.call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", Host.model_hash(model), x, y, z, false)
    local object: Object = { model = model, x = x, y = y, z = z, handle = nil, since = Game.now }
    Objects.branded[object] = BRANDS[model]
    ours[object] = true
    return object
end

-- Every frame until it has a handle: stands it on the ground once it has appeared.
function Objects.settle(object: Object)
    if object.handle == nil and Game.now - object.since < FIND_FOR then
        object.handle = Objects.find(object)
        if object.handle ~= nil then
            Game.call("ENTITY::PLACE_ENTITY_ON_GROUND_PROPERLY", "h,b->b", object.handle, false)
        end
    end
end

function Objects.remove(object: Object)
    Objects.branded[object] = nil
    -- One that took so long that it was never found is looked for once more.
    local handle = object.handle or Objects.find(object) or Objects.find(object, 4.0) -- it can have rolled off
    if handle ~= nil and Game.exists(handle) then
        local out = buffer.create(16)
        buffer.writestring(out, 0, handle, 16)
        Game.gone[handle] = true
        whose[handle] = nil
        Game.call("OBJECT::DELETE_OBJECT", "buf->", out)
    elseif object.handle == nil and ours[object] and string.sub(object.model, 1, 4) == "gto_" then -- the game has none of those itself
        table.insert(late, { object = object, until_at = Game.now + LATE_FOR })
    end
end

Events.on("tick", function()
    if #late == 0 or Game.now < next_late then
        return
    end
    next_late = Game.now + 1
    for i = #late, 1, -1 do
        local one = late[i]
        if Game.now >= one.until_at then
            table.remove(late, i)
        elseif Objects.find(one.object, 4.0) ~= nil then
            table.remove(late, i)
            Host.log(one.object.model .. " came late, so it is taken away now")
            Objects.remove(one.object)
        end
    end
end)

-- Every frame until it has a handle, for something as tall as a machine: it stands straight, turned to `heading`, however
-- the ground slopes, and nothing knocks it over.
function Objects.settle_upright(object: Object, heading: number)
    if object.handle ~= nil then
        return
    end
    Objects.settle(object)
    if object.handle ~= nil then
        Game.call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", object.handle, 0, 0, heading, 2, true)
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", object.handle, true)
    end
end

return Objects
end

parts["core/outbreak"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Runs whichever mode is picked, from start to finish. What a mode does is up to its file in lib/modes.

local Host = require("@/host")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Notices = require("@/core/joined_base")("ui/notices")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")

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

-- Whether the player has switched the whole mod off, see core/power.luau.
local function is_off(): boolean
    if Settings.picked("mod_on") ~= false then
        return false
    end
    Notices.say("Grand Theft Oxygen is switched off. Switch it on first")
    return true
end

-- Starts the picked mode, or ends the one that is running, on the next frame.
function Outbreak.toggle()
    if is_off() then
        return
    end
    want_toggle = true
end

-- Starts this mode on the next frame, whichever one is picked in the settings. Another one that is running ends.
function Outbreak.play(name: string)
    if is_off() then
        return
    end
    want_mode = name
end

function Outbreak.status(): string
    return if Outbreak.mode == nil or Outbreak.phase == "off" then "Nothing going on" else Outbreak.mode.status()
end

-- These come before the settings that zombies.luau adds, so their tab is the first one.
Settings.choice({ tab = "Play", key = "mode", label = "Mode", help = "What starts when you press the button. Switching takes effect the next time you start.", default = names[1], options = names, renamed = { ["Free Roam"] = "Take Back Leonida" } })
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

require("@/core/joined_screens")("core/presets") -- its choice comes here on the Play page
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

-- One that is not in modes.luau, so nobody can pick it: for a script that plays it itself.
function Outbreak.add(name: string, mode: any)
    mode.name = name
    modes[name] = mode
end

-- The mode with this name in modes.luau, or nil when it did not load.
function Outbreak.called(name: string): any
    local mode = modes[name]
    if mode ~= nil and mode.open ~= nil then -- a big one, read only now
        local opened, whole = pcall(mode.open)
        if opened then
            whole.name = name
            modes[name] = whole
        else
            Host.problem(string.format("mode '%s' did not load: %s", name, tostring(whole)))
            modes[name] = nil
        end
    end
    return modes[name]
end

-- Whether it is there, and whether it has a test run, without reading it.
function Outbreak.has(name: string): (boolean, boolean)
    local mode = modes[name]
    return mode ~= nil, mode ~= nil and mode.trial ~= nil
end

-- What of a mode stays for the next time, in words, or nil: `saved` in modes.luau.
local function kept_of(mode: any): string?
    for _, entry in listed :: any do
        if mode ~= nil and entry.name == mode.name and not require("@/core/joined_2")("core/score").practice then
            return entry.saved
        end
    end
    return nil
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
-- By you: with the start key or the menu. Then it ends with the same words in every mode, unless you had won already.
function Outbreak.finish(reason: string, called_off: boolean?, by_you: boolean?)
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
        if by_you and result ~= nil and not result.keeps_title and not require("@/core/joined")("core/goal").won then
            local kept = kept_of(mode)
            result.title = "Called off"
            result.line = result.reached or (if kept ~= nil then "You ended it yourself, and " .. kept else "You ended it yourself")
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
    Notices.clear() -- what still waits is about a game that is over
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
    local mode = Outbreak.called(name or Settings.values.mode)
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
    Host.log(string.format("started: %s, version %d%s", mode.name, require("@/version").number, require("@/version").letter))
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

local CROWD = 24 -- with more of them a frame's work is split up
local splits = true

function Outbreak.tick(step: number)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if (want_toggle or want_mode ~= nil) and Outbreak.waits ~= nil and Outbreak.waits(want_mode) then
        want_toggle, want_mode = false, nil -- a quest winds up first and starts it then
    end
    if want_toggle then
        want_toggle = false
        if Outbreak.phase ~= "off" then
            local kept = kept_of(Outbreak.mode)
            Outbreak.finish(if kept ~= nil then "You called it off, and " .. kept else "You called it off", nil, true)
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
    if #Zombies.list <= CROWD or not Outbreak.can_split() then
        Events.fire("tick", step)
        Outbreak.decide(player)
        return
    end
    local all = Events.fire_tick(step, 1)
    Host.later[1] = function()
        Events.fire_tick(step, 2, all)
    end
    Host.later[2] = function()
        Events.fire_tick(step, 3, all)
        Outbreak.decide(player)
    end
end

-- Whether a big crowd's frame can go on in VISE's next calls. Not any more once VISE has stopped one of those.
function Outbreak.can_split(): boolean
    if splits and (Host.later[1] ~= nil or Host.later[2] ~= nil) then
        splits = false
        Host.later[1], Host.later[2] = nil, nil
        Host.problem(string.format("crowd: VISE stopped a part of it, with %d zombies there. No more than %d from here on, until the mod is loaded again", #Zombies.list, CROWD))
        Zombies.limit = CROWD
        Outbreak.stopped()
    end
    return splits and Host.has_later
end

-- What the zombies and the mode do about it.
function Outbreak.decide(player: string)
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
        if Zombies.scan(player, true) then
            run("scanned", player)
        end
    elseif Zombies.is_scanning() and Zombies.scan_on(player) then
        run("scanned", player)
    end
    if Outbreak.phase ~= "off" and Game.now >= next_think then
        next_think = Game.now + THINK_EVERY
        Zombies.think(player)
        run("thought", player)
    elseif Outbreak.phase ~= "off" and Zombies.is_thinking() then
        Zombies.think(player)
    end
end

return Outbreak
end

parts["core/pantry"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Vending machines sell water and snacks for points while a mode with a shop is on. Each one has a single
-- thing left per round.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")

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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")
local View = require("@/core/joined_2")("core/view")

local SLOWEST = 0.01 -- how fast time goes; the game locks up at 0
local AGAIN_EVERY = 0.5 -- seconds; the game's own menus put time back
local LOST_AFTER = 1.0 -- seconds without a sign of the settings, after which the game goes on by itself
-- What you could still do with the mouse, the keyboard or a pad. The kit takes the buttons that the settings use.
local ACTIONS = { "ATTACK", "ATTACK2", "AIM", "MELEE_ATTACK", "MELEE_ATTACK_LIGHT", "MELEE_ATTACK_HEAVY", "MELEE_BLOCK", "SELECT_WEAPON", "TOGGLE_HOLSTER", "RELOAD", "JUMP", "SPRINT", "ENTER", "COVER", "PHONE", "DUCK", "CONTEXT", "VEH_ATTACK", "VEH_AIM", "VEH_ACCELERATE", "VEH_BRAKE", "VEH_MOVE_LR", "VEH_MOVE_UD", "VEH_EXIT", "VEH_HORN", "LOOK_BEHIND" }
local MOUSE_ACTIONS = { "ATTACK", "ATTACK2", "AIM", "MELEE_ATTACK", "MELEE_ATTACK_LIGHT", "MELEE_ATTACK_HEAVY", "VEH_ATTACK", "VEH_AIM", "NEXT_WEAPON", "PREV_WEAPON" }
local FIGHTS = { "ATTACK", "ATTACK2", "RELOAD", "MELEE_ATTACK", "MELEE_ATTACK_LIGHT", "MELEE_ATTACK_HEAVY", "MELEE_BLOCK", "MELEE_GRAPPLE", "MELEE_GRAPPLE_ATTACK", "MELEE_COUNTER" }
local ON_THE_PHONE = { "CELLPHONE_UP", "CELLPHONE_DOWN", "CELLPHONE_LEFT", "CELLPHONE_RIGHT", "CELLPHONE_SELECT", "CELLPHONE_CANCEL", "CELLPHONE_OPTION", "CELLPHONE_EXTRA_OPTION", "OPEN_PHONE" }
-- What VISE's UI kit switches off while a menu is open, and what it reads itself: menus, wheels, radio, HUD. Some have no name.
local REST = {
    0x4CF871D0, 0x0F39B3D4, 0x972F8D1E, 0xE8342FF2, 0x580C4473, 0xF1301666, 0xAC4BD4F1, 0xD9D0E1C0, 0x8FFC75D6, 0xCEFD9220,
    0x07CE1E61, 0xF84FA74F, 0xB2F377E8, 0xE30CD707, 0xDE794E3E, 0xDB096B85, 0x06052D11, 0x7DCA9C75, 0xB73BCA77, 0xF19BE385,
    0x9469BE68, 0xCEE12B50, 0xD0842EDF, 0xF78D7337, 0x7F8D09B8, 0x9959A6F0, 0xF8982F00, 0xF63A17F9, 0x26A18F47, 0x09A92B8B,
    0xF6BB7378, 0x424BD2D2, 0xFEFAB9B4, 0x63A0D258, 0x65D24C98, 0x22E0F7E7, 0x9785CE13, 0x889A626F, 0x4D8FB4C1, 0xFDA83190,
    0x911CB09E, 0x0DC15ADD, 0x6319DB71, 0x4403F97F, 0xB1DA5574, 0x05CA7C52, 0xAD7FCC5B, 0x1AF81D9E, 0xA65EBAB4, 0x65F9EC5B,
    0x82A9B758, 0xDEB34313, 0x43DBF61F, 0x37933367, 0xC7B5340A, 0x308588E6, 0x22A3B800, 0x156F7119, 0xFBD7B3E6, 0xA4DB0458,
    0x6DB8C62F, 0xD596CFB0, 0x771D6E13, 0x7C0162C0, 0xCBD5B26E, 0xE624C062, 0xE885EF16, 0x110AD1D2, 0x91E9231C, 0x17BEC168,
}
local STANDS, STANDS_EVERY = 600, 0.4 -- milliseconds that you are told to stand still, and seconds until the next time
local LOOKS = { "LOOK_LR", "LOOK_UD" }

Settings.switch({ tab = "Display", key = "menu_pauses", label = "Game waits in this menu", help = "Off: watch what a change does. Never in co-op.", default = true })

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
local stands_at = 0.0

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
    -- One key still threw a punch. Whoever is told to stand still throws none.
    if shop_has and shop_at >= stands_at then
        stands_at = shop_at + STANDS_EVERY
        Game.call("TASK::TASK_STAND_STILL", "h,i32->", Game.call("PLAYER::PLAYER_PED_ID", "->h"), STANDS)
    end
end

-- Every frame in photo mode: the keys that fly the camera do not walk you about or pull out the phone and call somebody.
function Pause.stand_still()
    block({ "MOVE_LR", "MOVE_UD" })
    block(ACTIONS)
    block(ON_THE_PHONE)
    for _, number in REST do
        Game.call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, number, true)
    end
end

-- Holding the arrow up pulls out the phone, also when its control is blocked on every pad. What stops that is to have the
-- game wait until the key is let go: every frame while something of ours is open that reads the key, and until it is up.
local PHONE = Host.hash("INPUT_PHONE")
local kept = false

-- Every frame, with whether one of our screens is open.
function Pause.no_phone(open: boolean)
    kept = open or (kept and (Host.key_held("UP") or Host.button_held("DPAD_UP")))
    if kept then
        Game.call("PAD::_DEBOUNCE_CONTROL_ACTION", "i32,u32->", 0, PHONE)
    end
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
    if not open or now == nil or not Game.waits(cfg.menu_pauses) then
        Pause.release()
        if open and cfg.menu_mouse then -- the mouse is for the settings then, and the rest goes on
            block(if Game.together() then ACTIONS else MOUSE_ACTIONS)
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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Objects = require("@/core/joined_2")("core/objects")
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
Pickups.list = list

-- Needs x, y, z (on the ground), color and on_take.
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

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Objects = require("@/core/joined_2")("core/objects")
local Settings = require("@/core/joined_base")("core/settings")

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
local FURTHER_DOWN = { 0.0, 0.4, 0.8, 1.2, 1.6, 1.9, 2.2 }
local FIND_FOR = 5.0
local FEELERS, FEELS = 36, 3.6 -- how many ways it feels for the walls around you, and metres
local SAME_WALL, SAME_WAY = 0.25, 0.97 -- metres off a flat wall, and how alike two ways are, for both to be the same wall
local ENOUGH = 3 -- feelers that have to agree on it
local SQUARE = 0.6 -- how well the walls have to agree on where the corners of the room are, 0 to 1
local SHOULDER = 1.5 -- metres that the camera may look past you at most
local DOOR_WITHIN = 1.1 -- metres from where you look to the middle of a door
local SCAN, SCAN_STEP, BACK = 1.6, 0.05, 0.6 -- metres to each side, between two feelers, and from the wall to where they start
local EDGE = 0.012 -- metres that a door or a window lies deeper than its frame
local LEAF = { 0.65, 1.5 } -- metres that one may be wide
local TALL = { 1.8, 2.8 }
local LOOSE_EVERY, LOOSE_WITHIN = 0.5, 0.7 -- seconds between two looks for a loose one, and metres
local AROUND, BELOW = { 0.5, 1.0 }, 0.3 -- metres from the middle of a door, and under its lowest plank

type Plank = { object: Objects.Object, turn: { number }, x: number, y: number, z: number }
type Wood = { model: string, size: { number }, middle: { number }, long: number, thin: number, broad: number }

local cfg = Settings.values
local wood: Wood? = nil
local owner: { [string]: any } = {} -- by handle: the plank it is, so that two never take the same one
local waiting: { [any]: number } = {} -- planks that the game has not shown yet, and since when
local looks: { [any]: any } = setmetatable({}, { __mode = "k" }) :: any -- by set: where to look for loose ones next
local theirs: { [string]: boolean } = {} -- planks that lay there before ours, which are not ours to take away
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

-- Where a line first meets something, which way that faces, and what it is when it is a thing and not the building.
local function feel(player: string, x: number, y: number, z: number, dx: number, dy: number, far: number): (number?, number, number, string?)
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", x, y, z, x + dx * far, y + dy * far, z, ANYTHING, player, SOLID_GLASS)
    if type(test) ~= "number" or test == 0 then
        return nil, 0, 0
    end
    local hit, at, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    if Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, at, normal, entity, false) ~= 2 or buffer.readi32(hit, 0) == 0 then
        return nil, 0, 0
    end
    local away = (buffer.readf32(at, 0) - x) * dx + (buffer.readf32(at, 4) - y) * dy
    return math.clamp(away, 0, far), buffer.readf32(normal, 0), buffer.readf32(normal, 4), buffer.readstring(entity, 0, 16)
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

-- The way the wall there faces, so that planks lie flat on it although you look at it from the side. A door frame or a
-- shelf can face another way than the wall it is on, so several feelers have to agree on one. Where none do, such as in
-- an open door, it goes by the corners of the room.
local function straight(player: string, x: number, y: number, z: number, cx: number, cy: number, fx: number, fy: number): (number, number)
    local hits = {}
    local across, up = 0.0, 0.0
    for i = 0, FEELERS - 1 do
        local way = i * math.pi * 2 / FEELERS
        local dx, dy = math.cos(way), math.sin(way)
        local away, nx, ny = feel(player, x, y, z, dx, dy, FEELS)
        local flat = math.sqrt(nx * nx + ny * ny)
        if away ~= nil and flat > 0.7 then
            local hit = { x = x + dx * away, y = y + dy * away, nx = -nx / flat, ny = -ny / flat }
            table.insert(hits, hit)
            local four = 4 * math.atan2(hit.ny, hit.nx)
            across += math.cos(four)
            up += math.sin(four)
        end
    end
    local best, most, facing = nil, ENOUGH - 1, 0.0
    for _, a in hits do
        local ahead = a.nx * fx + a.ny * fy
        if ahead > 0.2 then
            local agree = 0
            for _, b in hits do
                if a.nx * b.nx + a.ny * b.ny > SAME_WAY and math.abs((b.x - cx) * a.nx + (b.y - cy) * a.ny) < SAME_WALL then
                    agree += 1
                end
            end
            if agree > most or (agree == most and best ~= nil and ahead > facing + 0.01) then
                best, most, facing = a, agree, ahead
            end
        end
    end
    if best ~= nil then
        return best.nx, best.ny
    end
    if #hits >= 6 and math.sqrt(across * across + up * up) / #hits > SQUARE then
        local corner = math.atan2(up, across) / 4
        local look = math.atan2(fy, fx)
        local way = corner + math.round((look - corner) / (math.pi / 2)) * math.pi / 2
        return math.cos(way), math.sin(way)
    end
    return fx, fy
end

Planks.feel = feel
Planks.opening = opening
Planks.straight = straight

-- Where to feel from so that it meets what is in the middle of the screen: in third person the camera looks past your
-- shoulder, half a metre beside you and more.
function Planks.aim(player: string, x: number, y: number, z: number, fx: number, fy: number): (number, number)
    local cx, cy = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    if type(cx) ~= "number" or type(cy) ~= "number" then
        return x, y
    end
    local aside = (cx - x) * fy - (cy - y) * fx
    local off = math.abs(aside)
    if off < 0.02 or off > SHOULDER then
        return x, y
    end
    local sx, sy = fy * aside / off, -fx * aside / off
    local free = feel(player, x, y, z, sx, sy, off + 0.1)
    if free ~= nil then
        return x, y -- something is between you and there
    end
    return x + sx * off, y + sy * off
end

-- The middle of a door that is an object of its own, and the way it faces.
local function leaf(handle: string?, fx: number, fy: number): (number?, number)
    if handle == nil or not Game.exists(handle) then
        return nil, 0
    end
    local x, y = Game.position(handle)
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", handle)
    if x == nil or model == nil then
        return nil, 0
    end
    local low, high = buffer.create(16), buffer.create(16)
    Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, low, high)
    local size, middle = {}, {}
    for axis = 1, 3 do
        local a, b = buffer.readf32(low, axis * 4 - 4), buffer.readf32(high, axis * 4 - 4)
        size[axis], middle[axis] = b - a, (a + b) / 2
    end
    local wide, thin = math.max(size[1], size[2]), math.min(size[1], size[2])
    if size[3] < TALL[1] or size[3] > TALL[2] or wide < LEAF[1] or wide > LEAF[2] or thin > 0.35 then
        return nil, 0
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", handle) or 0.0
    local c, s = math.cos(heading), math.sin(heading)
    local nx, ny = -s, c -- its thin side
    if size[1] < size[2] then
        nx, ny = c, s
    end
    if math.abs(nx * fx + ny * fy) < SAME_WAY then
        return nil, 0 -- it stands open
    end
    return x + middle[1] * c - middle[2] * s, y + middle[1] * s + middle[2] * c
end

-- The shut door or the window at a place on a wall: its middle and the way the wall is looked at. A door that is part of the
-- building is known by its frame, as it lies a bit deeper than what is on both sides of it. Nil where there is only wall.
function Planks.door_at(player: string, x: number, y: number, z: number, px: number, py: number, fx: number, fy: number): any
    local nx, ny = straight(player, x, y, z, px, py, fx, fy)
    local tx, ty = ny, -nx
    local many = math.floor(SCAN / SCAN_STEP + 0.5)
    local depths: { number } = {}
    local best, off = nil, DOOR_WITHIN
    for i = -many, many do
        local aside = i * SCAN_STEP
        local away, _, _, handle = feel(player, px + tx * aside - nx * BACK, py + ty * aside - ny * BACK, z, nx, ny, BACK + 0.6)
        table.insert(depths, away or BACK + 0.6)
        if away ~= nil and handle ~= nil then
            local lx, ly = leaf(handle, nx, ny)
            if lx ~= nil then
                local far = math.abs((lx - px) * tx + (ly - py) * ty)
                if far < off and math.abs((lx - px) * nx + (ly - py) * ny) < 0.5 then
                    best, off = { x = lx, y = ly, nx = nx, ny = ny, how = "at a shut door" }, far
                end
            end
        end
    end
    if best ~= nil then
        return best
    end
    local from = 1
    for i = 2, #depths + 1 do
        if i <= #depths and math.abs(depths[i] - depths[i - 1]) < EDGE then
            continue
        end
        local wide = (i - from) * SCAN_STEP
        if from > 1 and i <= #depths and wide >= LEAF[1] and wide <= LEAF[2] and depths[from - 1] <= depths[from] - EDGE and depths[i] <= depths[i - 1] - EDGE then
            local aside = ((from + i - 1) / 2 - many - 1) * SCAN_STEP
            if math.abs(aside) < off then
                off = math.abs(aside)
                best = { x = px + tx * aside, y = py + ty * aside, nx = nx, ny = ny, how = "in a frame" }
            end
        end
        from = i
    end
    return best
end

-- The closest plank to a place that is none of those we have up.
local function loose_at(model: string, x: number, y: number, z: number, within: number): string?
    local handle = Objects.find({ model = model, x = x, y = y, z = z, since = Game.now }, within)
    if handle == nil or theirs[handle] or owner[handle] ~= nil then
        return nil
    end
    local px, py, pz = Game.position(handle)
    if px == nil or Game.distance(px, py, pz, x, y, z) > within + 0.05 then
        return nil
    end
    return handle
end

-- The places around a door where a loose one can lie or hang.
local function places(planks: { Plank }): { { number } }
    local list = {}
    if #planks == 0 then
        return list
    end
    local x, y, low, high = 0.0, 0.0, math.huge, -math.huge
    for _, p in planks do
        x += p.x / #planks
        y += p.y / #planks
        low, high = math.min(low, p.z), math.max(high, p.z)
    end
    for _, z in { low - BELOW, (low + high) / 2 } do
        for _, far in AROUND do
            for turn = 0, 3 do
                table.insert(list, { x + far * math.cos(turn * math.pi / 2), y + far * math.sin(turn * math.pi / 2), z, LOOSE_WITHIN })
            end
        end
    end
    for i = 2, #planks do
        local a, b = planks[i - 1], planks[i]
        local half = Game.distance(a.x, a.y, a.z, b.x, b.y, b.z) / 2
        table.insert(list, { (a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2, math.min(half * 0.9, LOOSE_WITHIN) })
    end
    return list
end

-- Call before a set is made: what lies there now stays when the loose ones are taken away.
function Planks.look_around(planks: { any }, model: string)
    for plank, since in waiting do
        if Game.now - since < FIND_FOR then
            return -- one of ours that is on its way would be taken for theirs
        end
        waiting[plank] = nil
    end
    for _, at in places(planks) do
        local handle = loose_at(model, at[1], at[2], at[3], at[4])
        if handle ~= nil then
            theirs[handle] = true
        end
    end
end

local function delete(model: string, handle: string)
    Objects.remove({ model = model, x = 0, y = 0, z = 0, handle = handle, since = Game.now })
end

-- The game can show one late, after another was made for it, or let one fall that was not found in time. One look at a time.
local function take_loose(planks: { Plank })
    local set = looks[planks]
    if set == nil then
        set = { again_at = 0.0, at = 0, places = places(planks) }
        looks[planks] = set
    end
    if #set.places == 0 or Game.now < set.again_at then
        return
    end
    set.again_at = Game.now + LOOSE_EVERY
    for plank, since in waiting do
        if Game.now - since < FIND_FOR then
            return -- it could be that one
        end
        waiting[plank] = nil
    end
    set.at = set.at % #set.places + 1
    local at = set.places[set.at]
    local model = planks[1].object.model
    local handle = loose_at(model, at[1], at[2], at[3], at[4])
    local again: any = planks[set.at]
    if handle == nil and again ~= nil and again.again ~= nil and again.object.handle ~= nil then
        -- The one it was made for can have come after all, and then both are in the same place and only one can be found. So
        -- ours steps aside for the look, within the same moment.
        local ours, put = again.object.handle, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET"
        Game.call(put, "h,v3,b,b,b,f32->", ours, again.x, again.y, again.z + 5, false, false, false, 0.0)
        handle = loose_at(model, again.x, again.y, again.z, FOUND_WITHIN)
        Game.call(put, "h,v3,b,b,b,f32->", ours, again.x, again.y, again.z, false, false, false, 0.0)
    end
    if handle ~= nil then
        Host.log("planks: a loose one is taken away")
        delete(model, handle)
    end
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

-- Whether the game has given us a plank yet.
function Planks.ready(): boolean
    return choose() ~= nil
end

-- Puts them up in front of you. Returns them and where they are, or nothing when the game has no plank that fits.
-- With `at`, { x, y }, that is their middle.
function Planks.put_up(player: string, x: number, y: number, z: number, heading: number, at: any?): ({ Plank }?, number, number)
    local w = choose()
    if w == nil then
        return nil, 0, 0
    end
    local cx, cy, fx, fy, how = opening(player, x, y, z, -math.sin(heading), math.cos(heading))
    if at ~= nil then
        cx, cy, fx, fy, how = at.x, at.y, -math.sin(heading), math.cos(heading), "right in the doorway"
    end
    fx, fy = straight(player, x, y, z, cx, cy, fx, fy)
    local Doors = require("@/core/joined_rare")("core/doors")
    local door, back, spread = Doors.at(player, cx, cy, z, fx, fy), 0.0, 0.0
    if door ~= nil then
        cx, cy = door.x, door.y
        door.nx, door.ny = Doors.outward(cx, cy, z, door.nx, door.ny)
        fx, fy, back = door.nx, door.ny, Doors.clear(player, door, z)
        spread = math.max(0, (door.wide + 0.2 - w.size[w.long]) / 2) -- a wide one gets them by turns to the left and right
        how = string.format("inside a door of %d, %.2f m wide", #door.leaves, door.wide)
    elseif how ~= "on something solid" and how ~= "in the open" then
        fx, fy = Doors.outward(cx, cy, z, fx, fy)
        local deep = Doors.depth(player, cx, cy, z, fx, fy)
        cx, cy = cx - fx * deep, cy - fy * deep
    end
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
        local out = back + OFF_THE_WALL + w.size[w.thin] / 2 + (i % 2) * 0.01
        local aside = if i % 2 == 0 then spread else -spread
        local spot = { cx - fx * out + fy * aside, cy - fy * out - fx * aside, z + up }
        for axis = 1, 3 do -- the game places a model by its own zero point, which need not be its middle
            for n = 1, 3 do
                spot[n] -= axes[axis][n] * w.middle[axis]
            end
        end
        table.insert(planks, { turn = turn, x = spot[1], y = spot[2], z = spot[3] } :: any)
    end
    Planks.look_around(planks, w.model)
    for _, plank in planks do
        plank.object = Objects.create(w.model, plank.x, plank.y, plank.z)
        waiting[plank] = Game.now
    end
    Doors.hold(planks, cx, cy, z, fx, fy, door)
    Host.log(string.format("safehouse: %d planks %s, %s", many, how, w.model))
    return planks, cx, cy
end

-- Every frame until each has appeared: turns it, and keeps it where it is.
function Planks.fix(planks: { Plank })
    for _, plank in planks do
        local object = plank.object
        if object.handle == nil and Game.now - object.since < FIND_FOR then
            local late = Game.now - object.since > FALLS_AFTER
            waiting[plank] = object.since
            local handle = loose_at(object.model, plank.x, plank.y, plank.z, FOUND_WITHIN)
            if handle == nil and late then
                -- The closest one can be its neighbour, so it is looked for further down too.
                for _, down in FURTHER_DOWN do
                    handle = handle or loose_at(object.model, plank.x, plank.y, plank.z - down, FALLS / 2)
                end
            end
            if handle ~= nil then
                object.handle = handle
                owner[handle], waiting[plank] = plank, nil
                Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", handle, true)
                Game.call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", handle, plank.turn[1], plank.turn[2], plank.turn[3], 2, true)
                Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", handle, plank.x, plank.y, plank.z, false, false, false, 0.0)
            end
        end
    end
    take_loose(planks)
end

-- Doors and people push planks over, so each one goes back to its place. One that is gone is made again.
function Planks.keep(planks: { Plank })
    for _, plank in planks do
        local object = plank.object
        local any: any = plank
        if Game.now >= (any.looked or 0) then
            any.looked = Game.now + 0.4
            local handle = object.handle
            if handle ~= nil and Game.exists(handle) then
                local x, y, z = Game.position(handle)
                if x ~= nil then
                    any.off = Game.distance(x, y, z, plank.x, plank.y, plank.z)
                    if any.off > 0.05 or not any.held then
                        any.held = true
                        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", handle, true, true)
                        Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", handle, plank.x, plank.y, plank.z, false, false, false, 0.0)
                    end
                end
                Game.call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", handle, plank.turn[1], plank.turn[2], plank.turn[3], 2, true)
                Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", handle, true)
            elseif Game.now - object.since > FIND_FOR and (any.again or 0) < 3 then
                if handle ~= nil then
                    owner[handle] = nil
                end
                any.again = (any.again or 0) + 1
                any.held = nil
                Host.log("planks: one was gone, so it is made again")
                plank.object = Objects.create(object.model, plank.x, plank.y, plank.z)
                waiting[plank] = Game.now
            end
        end
    end
end

function Planks.take_down(planks: { Plank })
    require("@/core/joined_rare")("core/doors").let_go(planks)
    for _, plank in planks do
        local object = plank.object
        local handle = object.handle or loose_at(object.model, plank.x, plank.y, plank.z, FALLS)
        waiting[plank] = nil
        if handle ~= nil then
            owner[handle] = nil
            delete(object.model, handle)
        end
    end
    for _, plank in planks do -- and any that were in the same place
        local handle = loose_at(plank.object.model, plank.x, plank.y, plank.z, FOUND_WITHIN)
        if handle ~= nil then
            delete(plank.object.model, handle)
        end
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
local Events = require("@/core/joined_base")("core/events")
local Fit = require("@/core/joined_screens")("ui/fit")
local Game = require("@/core/joined_base")("core/game")
local Gear = require("@/core/joined")("core/gear")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Stage = require("@/core/joined_base")("ui/stage")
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
    return true, string.format("In your pocket. %s to use it", UseKey.name())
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
        Sounds.at("pop", player)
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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Vehicles = require("@/core/joined_rare")("core/vehicles")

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
    local passengers = Game.call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", vehicle)
    if type(passengers) ~= "number" or passengers < 0 or passengers > 15 then
        return false
    end
    for seat = -1, passengers - 1 do -- a seat that it doesn't have counts as not free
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
            Vehicles.create(model, o.x, o.y, o.z + 0.5, o.heading, function(made, now)
                if order ~= o then
                    return
                elseif made and now ~= nil then
                    o.x, o.y, o.z, o.heading = now.x, now.y, now.z - 0.5, now.heading
                    if mark ~= nil then
                        marks:set_blip_coords(mark, o.x, o.y, o.z)
                    end
                elseif now ~= nil and now.blocked then
                    made_at = nil -- once more, something drives away or you do
                elseif not made then
                    any_will_do = true
                end
            end, { within = 30, clear = true, must = false })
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

local Game = require("@/core/joined_base")("core/game")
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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Presets = require("@/core/joined_screens")("core/presets")
local Settings = require("@/core/joined_base")("core/settings")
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

-- The preset this counts for.
function Score.level(): string
    return if Score.team then "Co-op" elseif Presets.changes == level_changes then level else "Custom"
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
    local on = string.gsub(string.gsub(Score.level(), ", Infection$", ""), ", Meter$", "")
    if on == "Hardcore" or on == "Have Fun Dyin" then
        Host.save("beat_hardcore", true)
    end
    if on == "Have Fun Dyin" then
        Host.save("beat_have_fun_dyin", true)
    end
end

-- Remembers for good that something was done, such as "won_hunt". unlocks.luau goes by these.
function Score.did(key: string)
    Events.fire("did", key)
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
    if cause ~= "shot" or Score.taken ~= nil and Score.taken(z) then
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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Shots = require("@/core/joined_2")("core/shots")

local PROOF_BULLET, PROOF_FIRE = 0x1, 0x2 -- the game's bits for bullets and for fire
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

Shield.fireproof = {} :: { [string]: boolean } -- whom fire doesn't hurt; see addons/rare.luau
Shield.apart = {} :: { [string]: boolean } -- characters of ours: if a bullet does one real harm, only that one is protected the hard way (then it is false)

Settings.switch({ tab = "Display", key = "real_hits", label = "Bullets really hit", help = "Brings the game's own blood. Off, zombies only stagger. They die of the same things.", default = true })

-- Whether bullets go in. Without the game's blood there is no reason for it.
function Shield.real(): boolean
    return cfg.real_hits and leaks < LEAKS and cfg.blood ~= "None" and cfg.blood ~= "Cartoony"
end

-- Protects one from bullets, or stops doing so.
function Shield.set(ped: string, on: boolean)
    local real = on and Shield.real() and Shield.apart[ped] ~= false
    Game.call("ENTITY::SET_ENTITY_PROOFS", "h,u32,b->", ped, (if on and not real then PROOF_BULLET else 0) + (if Shield.fireproof[ped] then PROOF_FIRE else 0), false)
    if real or soft[ped] then
        for _, kind in TYPES do
            Game.call("PED::_SET_PED_DAMAGE_TYPE_MODIFIER", "h,i32,f32->", ped, kind, if real then PART else 1.0)
        end
        Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, NO_CRITICAL_HITS, real)
    end
    soft[ped] = if real then true else nil
end

-- Once more, after `fireproof` has changed.
function Shield.set_again(z: any)
    Shield.set(z.ped, Shots.proof() and not z.boss)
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
    if lost > SCRATCH and Shield.apart[ped] then
        Shield.apart[ped] = false
        Host.log(string.format("real hits: your bullet took %d from a rare one, so that one is fully protected", lost))
        Shield.set(ped, true)
        return false
    elseif lost > SCRATCH then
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

local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")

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

local Game = require("@/core/joined_base")("core/game")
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
    for i = 1, 16 do
        if i == 9 and fx ~= nil then
            break -- off the pavement only when there is none
        end
        local turn = from + i * math.pi / 4
        local x, y = px + math.cos(turn) * away, py + math.sin(turn) * away
        local out = buffer.create(16)
        if Game.call("PATH::GET_SAFE_COORD_FOR_PED", "v3,b,buf,i32->b", x, y, pz, i <= 8, out, 0) == true then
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

local CITY = 1 -- of what a line can hit: only what the city is made of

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

-- The first thing on the line from one place to another, of what `kinds` adds up to: 1 the city, 2 vehicles, 16 things, 64 glass.
-- Its handle, which is no entity for the city itself. Nil when nothing is in the way.
function Spots.between(ax: number, ay: number, az: number, bx: number, by: number, bz: number, kinds: number, not_this: string?): string?
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", ax, ay, az, bx, by, bz, kinds, not_this or Game.NOBODY, 7)
    if type(test) ~= "number" or test == 0 then
        return nil
    end
    local hit, at, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    if Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, at, normal, entity, false) ~= 2 or buffer.readi32(hit, 0) == 0 then
        return nil
    end
    return buffer.readstring(entity, 0, 16)
end

-- How many metres it is open this way before something of the city stands in it, up to `most`. Cars and people don't count.
function Spots.open_for(x: number, y: number, z: number, dx: number, dy: number, most: number): number
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", x, y, z, x + dx * most, y + dy * most, z, CITY, Game.NOBODY, 7)
    if type(test) ~= "number" or test == 0 then
        return most
    end
    local hit, at, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    if Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, at, normal, entity, false) ~= 2 or buffer.readi32(hit, 0) == 0 then
        return most
    end
    return math.min(most, Game.distance(x, y, z, buffer.readf32(at, 0), buffer.readf32(at, 4), z))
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

local VAN_LONG, VAN_WIDE = 3.4, 1.35 -- metres from the middle of a van to its ends and its sides
local UNEVEN = 0.7 -- metres between its wheels at most
local MOST_ASKED = 160 -- questions to the game
local ALONG = { 0, 8, -8, 16, -16, 26, -26, 38, -38 } -- metres

-- A level place beside the road for a van, close to one at its side as Spots.parking gives it, with nothing between the two. Nil
-- when there is none: a street with houses to its edge.
function Spots.beside_road(x: number, y: number, z: number, heading: number): (number?, number, number)
    local fx, fy = -math.sin(heading), math.cos(heading)
    local rx, ry = fy, -fx
    local asked = 0
    local function level(cx: number, cy: number): number?
        local least, most = math.huge, -math.huge
        for _, p in { { 0, 0 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } } do
            local px, py = cx + fx * VAN_LONG * p[1] + rx * VAN_WIDE * p[2], cy + fy * VAN_LONG * p[1] + ry * VAN_WIDE * p[2]
            asked += 2
            local ground = Spots.under(px, py, z + 2.5)
            if ground == nil or on_road(px, py, ground) then
                return nil
            end
            least, most = math.min(least, ground), math.max(most, ground)
            if most - least > UNEVEN or math.abs(ground - z) > STEEP then
                return nil
            end
        end
        return most
    end
    for _, along in ALONG do
        local sx, sy = x + fx * along, y + fy * along
        for _, side in { 1, -1 } do
            for aside = if side == 1 then 2 else 7, if side == 1 then 10 else 17, 1.5 do
                if asked > MOST_ASKED then
                    return nil, 0, 0
                end
                local cx, cy = sx + rx * aside * side, sy + ry * aside * side
                asked += 1
                local ground = if on_road(cx, cy, z) then nil else level(cx, cy)
                if ground ~= nil then
                    asked += 5
                    local free = not blocked(sx, sy, cx, cy, ground + 1)
                    for _, w in { -VAN_WIDE, 0, VAN_WIDE } do
                        free = free and not blocked(cx + rx * w - fx * VAN_LONG, cy + ry * w - fy * VAN_LONG, cx + rx * w + fx * VAN_LONG, cy + ry * w + fy * VAN_LONG, ground + 1)
                    end
                    local top = if free then Spots.under(cx, cy, ground + 7) else nil
                    if free and (top == nil or top < ground + 1) then
                        return cx, cy, ground
                    end
                end
            end
        end
    end
    return nil, 0, 0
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

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")

local ASSET = "core"
local BIG, SMALL, NONE = "Big", "Small", "None"
local EFFECTS = { [BIG] = "blood_entry_sniper", [SMALL] = "blood_exit" }
local EVERY = 0.12 -- seconds between two
local MOST, WITHIN = 5, 1.0 -- so many in so many seconds, whatever the weapon

local Spurts = { told = false }
local played: { number } = {}

Settings.choice({ tab = "Display", key = "blood_spray", label = "Blood spray", help = "What flies from a hit in Realistic and Gory.", default = BIG, options = { BIG, SMALL, NONE } })

local cfg = Rules.values

local function effect_now(effect: string, x: number, y: number, z: number, heading: number)
    Game.call("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", Host.hash(ASSET))
    Game.call("GRAPHICS::_TRIGGER_PARTICLE_FX_NON_LOOPED_AT_COORD", "u32,v3,v3,f32,b,b,b,b,i32->i32", Host.hash(effect), x, y, z, 0.0, 0.0, heading, 1.0, false, false, false, false, 0)
end
-- On top, for what a friend did. `most` a frame.
local outs, outs_at = 0, 0.0
function Spurts.out(x: number, y: number, z: number, heading: number, most: number)
    outs = if outs_at == Game.now then outs + 1 else 1
    outs_at = Game.now
    if cfg.blood_spray ~= NONE and outs <= most then
        effect_now(if most > 1 then EFFECTS[BIG] else EFFECTS[SMALL], x, y, z, heading)
    end
end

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
    effect_now(effect, x, y, z, heading)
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
-- What the radio says while a city falls in Take Back Leonida: a file name in assets/radio and the words. art/make_radio.py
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
        ["Balsero"] = { "come_mark", "Any survivors out there, come to Balsero." },
        ["Belville"] = { "come_belville", "Any survivors out there, come to Belville." },
        ["Buckskin Swamp"] = { "come_mark", "Any survivors out there, come to Buckskin Swamp." },
        ["Capri"] = { "come_capri", "Any survivors out there, come to Capri." },
        ["Crosstown"] = { "come_crosstown", "Any survivors out there, come to Crosstown." },
        ["Decor District"] = { "come_decor_district", "Any survivors out there, come to the Decor District." },
        ["Downtown"] = { "come_downtown", "Any survivors out there, come to Downtown." },
        ["Emerald Springs"] = { "come_emerald_springs", "Any survivors out there, come to Emerald Springs." },
        ["Gloriana Key"] = { "come_gloriana_key", "Any survivors out there, come to Gloriana Key." },
        ["Grayson"] = { "come_grayson", "Any survivors out there, come to Grayson." },
        ["Hamlet"] = { "come_hamlet", "Any survivors out there, come to Hamlet." },
        ["Kelly County"] = { "come_mark", "Any survivors out there, come to Kelly County." },
        ["Key Lento"] = { "come_key_lento", "Any survivors out there, come to Key Lento." },
        ["La Perle"] = { "come_la_perle", "Any survivors out there, come to La Perle." },
        ["Leonard County"] = { "come_mark", "Any survivors out there, come to Leonard County." },
        ["Little Cuba"] = { "come_little_cuba", "Any survivors out there, come to Little Cuba." },
        ["Lummox County"] = { "come_mark", "Any survivors out there, come to Lummox County." },
        ["Mariana County"] = { "come_mark", "Any survivors out there, come to Mariana County." },
        ["Millport"] = { "come_mark", "Any survivors out there, come to Millport." },
        ["Ocean Beach"] = { "come_ocean_beach", "Any survivors out there, come to Ocean Beach." },
        ["Peregrine Bay"] = { "come_peregrine_bay", "Any survivors out there, come to Peregrine Bay." },
        ["Port Gellhorn"] = { "come_port_gellhorn", "Any survivors out there, come to Port Gellhorn." },
        ["Rockridge"] = { "come_rockridge", "Any survivors out there, come to Rockridge." },
        ["Salton"] = { "come_mark", "Any survivors out there, come to Salton." },
        ["Southside"] = { "come_southside", "Any survivors out there, come to Southside." },
        ["Southwind"] = { "come_southwind", "Any survivors out there, come to Southwind." },
        ["Stockyard"] = { "come_stockyard", "Any survivors out there, come to Stockyard." },
        ["Tequesta"] = { "come_tequesta", "Any survivors out there, come to Tequesta." },
        ["Vice Beach"] = { "come_vice_beach", "Any survivors out there, come to Vice Beach." },
        ["Vice City Airport"] = { "come_vice_city_airport", "Any survivors out there, come to Vice City Airport." },
        ["Vice-Dale County"] = { "come_mark", "Any survivors out there, come to Vice-Dale County." },
        ["Waning Sands"] = { "come_mark", "Any survivors out there, come to Waning Sands." },
        ["Washington Beach"] = { "come_washington_beach", "Any survivors out there, come to Washington Beach." },
        ["Watson Bay"] = { "come_mark", "Any survivors out there, come to Watson Bay." },
    },
}
end

parts["core/throws"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Sends people flying: off their feet, with a push for a moment.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")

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
-- Takes you somewhere at once, with your vehicle. The place is loaded first, or you would fall.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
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

type Trip = { x: number, y: number, z: number, thing: string, in_car: boolean, since: number, scene: boolean, heading: number?, landed_at: number?, rests: number?, landings: number, where: (() -> (number?, number, number, number))? }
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
-- `where` is asked once more when the place has loaded, for somebody who walks on.
function Travel.to(player: string, x: number, y: number, z: number, heading: number?, where: (() -> (number?, number, number, number))?)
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
    trip = { x = x, y = y, z = z, thing = thing, in_car = in_car, since = Game.now, scene = scene, heading = heading, landed_at = nil, rests = nil, landings = 0, where = where }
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
    if t.where ~= nil and t.landings == 0 then
        local x, y, z, heading = t.where()
        if x ~= nil and Game.distance(x, y, z, t.x, t.y, t.z) < AROUND then
            t.x, t.y, t.z, t.heading = x, y, z, heading
        end
    end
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
    elseif t.where == nil or math.abs((Spots.under(t.x, t.y, t.z + 0.5) or -999) - t.z) < 2 then -- else down to the sea bed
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
local Settings = require("@/core/joined_base")("core/settings")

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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")

Settings.choice({ tab = "Keys", key = "use_key", label = "Do it", help = "Boards in Safehouse, the list in Last Bus Out, what you keep in Rounds. D-pad left on a controller.", default = "Z", was = { "B", "X" }, unless = { "power_key" }, options = { "Z", "B", "G", "X", "MOUSE4", "NUMPAD4" } })

local OwnPrompt = require("@/core/joined_rare")("core/own_prompt")

local UseKey = {}

-- Which of the two you play with, for the words on the screen. They change only after the other one was in use for a moment
-- and the first one was not, so that a nudge or a controller that is only plugged in changes nothing. A key counts more than
-- the controller, because some programs turn keys into presses of a controller. The right stick does not count at all,
-- because they turn a mouse into that.
local KEYS = { "W", "A", "S", "D", "E", "SPACE", "LMB", "RMB", "UP", "DOWN", "LEFT", "RIGHT", "RETURN", "BACK", "SHIFT", "CTRL", "TAB", "F", "Q", "R", "END", "HOME" }
local KEY_COUNTS_FOR = 3.0 -- seconds in which a key you pressed says that you play with the keyboard
local key_at = -math.huge
local BUTTONS = { "DPAD_LEFT", "DPAD_UP", "DPAD_DOWN", "DPAD_RIGHT", "A", "B", "X", "Y", "LT", "RT" }
local STICKS = { "LX", "LY" }
local PUSHED, LOOKS_EVERY = 0.5, 0.1
local CHANGES_AFTER, FORGETS_AFTER, STAYS = 0.6, 2.0, 5.0 -- seconds: in use, not in use, and the least between two changes
local on_pad, next_look = Host.load("on_pad") == true, 0.0
local other_for, other_at, changed_at = 0.0, 0.0, -math.huge

local function in_use(): (boolean, boolean) -- keys, controller
    local key = Host.key_held(Settings.values.use_key)
    for _, name in KEYS do
        key = key or Host.key_held(name)
    end
    local pad = false
    for _, name in STICKS do
        pad = pad or math.abs(Host.stick(name)) > PUSHED
    end
    for _, name in BUTTONS do
        pad = pad or Host.button_held(name)
    end
    return key, pad and not key
end

Events.on("tick", function()
    if Game.now < next_look then
        return
    end
    next_look = Game.now + LOOKS_EVERY
    local key, pad = in_use()
    if key then
        key_at = Game.now
    end
    pad = pad and Game.now - key_at > KEY_COUNTS_FOR
    local same, other = if on_pad then pad else key, if on_pad then key else pad
    if same or Game.now - other_at > FORGETS_AFTER then
        other_for = 0.0
    end
    if not other then
        return
    end
    other_for, other_at = other_for + LOOKS_EVERY, Game.now
    if other_for >= CHANGES_AFTER and Game.now - changed_at >= STAYS then
        on_pad, other_for, changed_at = not on_pad, 0.0, Game.now
        Host.save("on_pad", on_pad)
        Host.log("keys: the words now name " .. (if on_pad then "the controller" else "the keyboard"))
    end
end)

Settings.switch({ tab = "Keys", key = "pad_picture", label = "Picture of the button", help = "With a controller: a small D-pad beside the words, with the side to press lit up.", default = true })

-- Beside words that say "D-pad left": a D-pad with its left side lit up. `rect` draws one, as x, y, width, height, color.
function UseKey.picture(words: string, rect: (...any) -> (), x: number, y: number, size: number, ground: any, plain: any, lit: any)
    if not on_pad or not Settings.values.pad_picture or string.find(words, "D-pad left", 1, true) == nil then
        return
    end
    local arm = math.floor(size * 0.26)
    local from = (size - arm * 3) / 2
    rect(x, y, size, size, ground, 6)
    rect(x + from + arm, y + from, arm, arm * 3, plain, 2)
    rect(x + from + arm, y + from + arm, arm * 2, arm, plain, 2)
    rect(x + from, y + from + arm, arm, arm, lit, 2)
end

-- A button as people call it, for one of VISE's names such as "DPAD_LEFT".
function UseKey.button(name: string): string
    local way = string.match(name, "^DPAD_(%a+)$")
    return if way ~= nil then "D-pad " .. string.lower(way) else UseKey.on_it(name)
end

local PLAYSTATION = { A = "Cross", B = "Circle", X = "Square", Y = "Triangle", LB = "L1", RB = "R1", LT = "L2", RT = "R2" }

-- The name that is on the button, by the setting "Buttons shown for" in ui/keys.
function UseKey.on_it(name: string): string
    local look = Settings.values.pad_look
    return if on_pad and look ~= "Xbox" and (look == "PlayStation" or not Host.has_xbox_pad()) then PLAYSTATION[name] or name else name
end

function UseKey.on_pad(): boolean
    return on_pad
end

-- Words with {do it}, {bite} and {settings} in them, for what you play with right now.
function UseKey.fill(words: string): string
    local cfg = Settings.values
    if OwnPrompt.covers("here") then
        words = string.gsub(words, ": {do it}$", "") -- the game's own prompt says which button
    end
    -- The sign on a thing has the game's own button on it, which is another one than ours.
    words = string.gsub(words, "{there}", if cfg.own_prompts and Host.has_place_prompts() then "the button shown" else UseKey.name())
    words = string.gsub(words, "{do it}", UseKey.name())
    words = string.gsub(words, "{bite}", if on_pad then "the button on them" else tostring(cfg.bite_key))
    return (string.gsub(words, "{settings}", if on_pad then UseKey.on_it("LB") .. " + D-pad down" else tostring(cfg.panel_key)))
end

function UseKey.pressed(): boolean
    if Host.phone_has_keys or (Host.screens ~= nil and Host.screens.busy()) then
        return false -- the key is for the app on the phone, the panel or a list
    end
    if Host.key_pressed(Settings.values.use_key) or Host.button_pressed("DPAD_LEFT") then
        OwnPrompt.key_used()
        return true
    end
    Host.asked = Host.asked or OwnPrompt.pressed()
    return OwnPrompt.pressed()
end

-- The key that closes a screen of ours. Backspace does too, but some runners open a window of their own with it.
function UseKey.closes(input: any): string
    return if input.device ~= nil and input.device() == "pad" then UseKey.on_it(input.name("back")) else tostring(Settings.values.panel_key)
end

-- Before a screen names its buttons: VISE takes a very short key for a controller, because the game passes it on as one.
function UseKey.settle(input: any)
    if input.set_device ~= nil and input.device() == "pad" and not on_pad and Game.now - key_at < KEY_COUNTS_FOR then
        input.set_device("keyboard")
    end
end

function UseKey.name(): string
    return if on_pad then "D-pad left" else Settings.values.use_key
end

return UseKey
end

parts["core/view"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Keeps the view still while the settings are open, and says how far the mouse moved meanwhile. Some runners turn the
-- game's camera with the mouse directly. A script can't block that, but it can measure it: so the turn moves our
-- pointer, and you look through a still camera of our own; the game's camera goes on listening to the mouse behind it.
-- On a runner where it does not, the game's camera is put back every frame instead. That works too, but the view shakes.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")

local CAMERA = Host.hash("DEFAULT_SCRIPTED_CAMERA")
local ORDER = 2 -- of the turns; the game's own camera uses the same
local STILL, PUT_BACK, FREE = "Still camera", "Put back", "Free"
local SETTLES = 0.15 -- seconds in which the camera may still swing after the settings open
local CALM = 0.4 -- seconds without a turn until the camera of somebody who is held or knocked down has come to rest
local LONGEST = 1.5 -- seconds to wait for that at most, once you are free again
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
local shaken = false -- a zombie has you, you are on the ground, or nothing was pressed for long: then the game turns the camera by itself
local shaken_at = 0.0 -- when that began or ended
local calm_since: number? = nil -- since when it has not turned; only matters after that began or ended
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

local function is_shaken(): boolean
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return false
    end
    return Grab.on_you() ~= nil
        or Game.call("PED::IS_PED_RAGDOLL", "h->b", player) == true
        or Game.call("TASK::IS_PED_GETTING_UP", "h->b", player) == true
        or Game.call("CAMERA::IS_CINEMATIC_IDLE_CAM_RENDERING", "->b") == true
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
    return if not Game.waits(cfg.menu_pauses) or deaf then PUT_BACK else STILL
end

local function open(now: number)
    local pitch, heading = looks()
    way = choose()
    if way == FREE or pitch == nil or heading == nil or Game.call("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "->b") == false then
        way = FREE -- a scene has the camera, or you want it free
    end
    on, opened, settled, cut, stuck, moved, furthest, same = true, now, false, false, 0, 0, 0, 0
    clicks, cuts_work = 0, true
    shaken, shaken_at = is_shaken(), now
    -- While the game goes on, the camera still comes round behind you when you have just stopped running.
    calm_since = if shaken or not Game.waits(cfg.menu_pauses) then now else nil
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
    settled, calm_since = false, nil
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
    if not open_now or now == nil or not (Game.waits(cfg.menu_pauses) or cfg.menu_mouse) or not Host.game_ready() then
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
    if is_shaken() ~= shaken then
        shaken, shaken_at, settled, calm_since = not shaken, now, false, now
    end
    if not settled and calm_since ~= nil then
        if math.abs(between(last_heading, heading)) + math.abs(pitch - last_pitch) >= LEAST then
            calm_since = now
        end
        last_pitch, last_heading, cut = pitch, heading, false
        if shaken and not Game.waits(cfg.menu_pauses) then -- the game goes on, so it can swing again at any time
            return 0, 0
        end
        settled = now - calm_since > CALM or (not shaken and now - shaken_at > LONGEST)
        if settled and way == PUT_BACK then -- from here on it is kept where it came to rest
            local tilt = Game.call("CAMERA::GET_GAMEPLAY_CAM_RELATIVE_PITCH", "->f32")
            home_pitch, home_heading = pitch, heading
            home_tilt = if type(tilt) == "number" and tilt == tilt then tilt else home_pitch
            cuts_work, stuck = true, 0
        end
        return 0, 0
    elseif not settled then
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

local Game = require("@/core/joined_base")("core/game")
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
    if #Zombies.list + #coming >= math.min(most, Zombies.limit) or Game.now < next_at then
        return
    end
    next_at = Game.now + every
    local x, y, z = nil, 0.0, 0.0
    if Zombies.no_room() then
        x = nil
    elseif where ~= nil then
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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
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

parts["core/wound_colors"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Our wounds take their colors from the color chart of a small camera, a prop of the game's own. Pointing at the chart doesn't make the
-- game keep it: on Tequila the wounds were gray for a minute and more, turned red, and the next one was gray again (bug 253). So as long
-- as wounds are on, one such camera is kept close: inside the player's chest, where it is in the picture without being seen, or under
-- the ground.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Objects = require("@/core/joined_2")("core/objects")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")

local CAMERA = "prop_am_camera_action_01a"
local LOOK_EVERY = 0.5 -- seconds
local LOOK_FOR = 5.0 -- seconds until one that never showed up is made again
local UNDER = 2.5 -- metres
local TOO_FAR = 15.0 -- metres: then it comes along
local FOUND_WITHIN = 2.0 -- metres; it may have begun to fall
local MOST_TRIES, LATER = 5, 60.0 -- then one more every so many seconds
local LOST = 5.0 -- metres from the one whose chest it should be in
local LOGGED = 30

local CHEST = "SKEL_Spine2"

local INSIDE, UNDERNEATH, LOADED, NOT = "One in your chest", "One under the ground", "Only loaded", "Not at all"
Settings.choice({ tab = "Testing", key = "wound_colors", label = "Colors of the wounds", help = "How the camera that they come from is kept. If wounds are gray.", default = INSIDE, options = { INSIDE, UNDERNEATH, LOADED, NOT } })

local cfg = Rules.values
local asked, loaded = false, false
local one: Objects.Object? = nil
local tries = 0
local holder: string? = nil -- whose chest it is in
local how: string? = nil
local next_look, made_at, lines = 0.0, 0.0, 0

local function note(text: string)
    lines += 1
    if lines <= LOGGED then
        Host.log("wound colors: " .. text)
    end
end

local function put_away()
    if one ~= nil then
        Objects.remove(one)
        one = nil
    end
    holder = nil
end

local function let_go()
    put_away()
    if asked then
        Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Host.model_hash(CAMERA))
        note("let go of")
    end
    asked, loaded, tries = false, false, 0
end

local function hold(player: string)
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local it = one
    if it == nil then
        if tries < MOST_TRIES or Game.now - made_at >= LATER then
            tries += 1
            made_at = Game.now
            one = Objects.create(CAMERA, x, y, z - UNDER)
        end
        return
    end
    if it.handle == nil then
        it.handle = Objects.find(it, FOUND_WITHIN)
        if it.handle == nil then
            if Game.now - it.since >= LOOK_FOR then
                note("none showed up, try " .. tries)
                one = nil
            end
            return
        end
        Game.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", it.handle, false, false, false)
        if how == INSIDE then
            local bone = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", player, Host.signed_hash(CHEST))
            Game.call("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", it.handle, player, bone or -1, 0, 0, 0, 0, 0, 0, false, false, false, false, 2)
            holder = player
        else
            Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", it.handle, true)
        end
        tries = 0
        note("there is one, \"" .. tostring(how) .. "\"")
    elseif not Game.exists(it.handle) then
        note("the game took it away")
        one, holder = nil, nil
        return
    end
    if how == INSIDE then
        local ox, oy, oz = Game.position(it.handle)
        if holder ~= player or ox == nil or Game.distance(x, y, z, ox, oy, oz) > LOST then -- another one plays now, or it stayed behind
            put_away()
        end
        return
    end
    if Game.distance(x, y, z, it.x, it.y, it.z) > TOO_FAR then
        it.x, it.y, it.z = x, y, z - UNDER
        Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", it.handle, it.x, it.y, it.z, false, false, false, 0.0)
    end
end

Events.on("tick", function()
    local searching = one ~= nil and one.handle == nil -- every frame, before it falls far
    if Game.now < next_look and next_look - Game.now <= LOOK_EVERY and not searching then
        return
    end
    next_look = Game.now + LOOK_EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not (cfg.guts or cfg.hole) or cfg.blood ~= "Gory" or cfg.wound_colors == NOT or not Game.exists(player) then
        if asked then
            let_go()
        end
        return
    end
    local hash = Host.model_hash(CAMERA)
    if not asked then
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", hash) ~= true then
            return
        end
        asked = true
        Game.call("STREAMING::REQUEST_MODEL", "u64->", hash)
        note("asked for the camera, \"" .. cfg.wound_colors .. "\"")
    end
    if not loaded then
        loaded = Game.call("STREAMING::HAS_MODEL_LOADED", "u64->b", hash) == true
        if loaded then
            note("the camera's model is loaded")
        end
    end
    if how ~= cfg.wound_colors then
        put_away()
        how = cfg.wound_colors
    end
    if loaded and how ~= LOADED then
        hold(player)
    end
end)

Events.on("started", function()
    tries = 0
end)

Events.on("unload", let_go)

return {}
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
