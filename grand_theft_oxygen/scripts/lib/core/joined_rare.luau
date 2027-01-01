-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The rare zombies in one file, because VISE takes 256 files at most.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["core/rests"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- How the bones of the back sit in a body that stands straight. A wound hangs on one of them. Lined up with a zombie as it stands
-- just then, bent and turned, it ended up as far as a hand's width from its place once the body moved on. So this looks at a few
-- people who walk by and stand upright, takes the middle of them, and every wound goes on by that, however its zombie stands or lies.
--
-- Until enough people were seen, or where the game's answers don't fit together, wounds are lined up as before.

local Bodies = require("@/core/joined")("core/body_parts")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Zombies = require("@/core/zombies")

local BONES = { "SKEL_Spine1", "SKEL_Spine2", "SKEL_Spine0", "SKEL_Spine3" }
local KEY = "gto_wound_rest_"
local WAY = "now xyz" -- of the ways to read how a bone is turned, the one that fits build 1.0.2.1
local EVERY, PEOPLE = 0.5, 11 -- seconds between two looks, and people for each bone
local STRAIGHT, LEG, SLOW = 0.97, 0.3, 2.2 -- how upright a back is, how far a knee is below the hip, and metres a second
local SAME, SAME_TURN = 0.08, 15 -- metres and degrees: more than that, and the game means its answer in another way
local FAR, FAR_TURN = 0.30, 75 -- further than that from the body as it is now can't be right
local UNFIT_MOST = 3 -- wounds in a row, and then it is left be
local LOGGED = 40

type Frame = { o: { number }, m: { { number } } }

Settings.switch({ tab = "Guts", key = "wound_rest", label = "Wounds sit as on a straight body", help = "The mod learns from people nearby where a wound belongs. Off: it goes by how the zombie stands just then.", default = true })

local cfg = Rules.values
local known: { [string]: Frame | false } = {} -- by bone and sex; false: not kept from before
local seen: { [string]: { any } } = {}
local looked: { [string]: boolean } = {} -- people
local proven = false -- that the game means a bone's turn as we read it
local next_look, next_one, unfit, lines = 0.0, 0, 0, 0

local Rests = {}

local function note(text: string)
    lines += 1
    if lines <= LOGGED then
        Host.log(text)
    end
end

-- a turned back, times b
local function back(a: { { number } }, b: { { number } }): { { number } }
    local out = {}
    for row = 1, 3 do
        out[row] = {}
        for column = 1, #b[1] do
            out[row][column] = a[1][row] * b[1][column] + a[2][row] * b[2][column] + a[3][row] * b[3][column]
        end
    end
    return out
end

local function forth(a: { { number } }, b: { { number } }): { { number } }
    return back({ { a[1][1], a[2][1], a[3][1] }, { a[1][2], a[2][2], a[3][2] }, { a[1][3], a[2][3], a[3][3] } }, b)
end

local function apart(a: Frame, b: Frame): (number, number)
    local same = 0.0
    for row = 1, 3 do
        for column = 1, 3 do
            same += a.m[row][column] * b.m[row][column]
        end
    end
    return Game.distance(a.o[1], a.o[2], a.o[3], b.o[1], b.o[2], b.o[3]), math.deg(math.acos(math.clamp((same - 1) / 2, -1, 1)))
end

local function bone_frame(ped: string, bone: string): Frame?
    local at, axes = Bodies.bone(ped, bone), Bodies.turns(ped, bone)[WAY]
    if at == nil or axes == nil then
        return nil
    end
    local m = {}
    for row = 1, 3 do
        m[row] = { axes[1][row], axes[2][row], axes[3][row] }
    end
    return { o = { at.x, at.y, at.z }, m = m }
end

-- One thing in the world as another one has it, and the other way round.
local function seen_from(a: Frame, b: Frame): Frame
    local o = back(a.m, { { b.o[1] - a.o[1] }, { b.o[2] - a.o[2] }, { b.o[3] - a.o[3] } })
    return { o = { o[1][1], o[2][1], o[3][1] }, m = back(a.m, b.m) }
end

local function placed(a: Frame, b: Frame): Frame
    local o = forth(a.m, { { b.o[1] }, { b.o[2] }, { b.o[3] } })
    return { o = { a.o[1] + o[1][1], a.o[2] + o[2][1], a.o[3] + o[3][1] }, m = forth(a.m, b.m) }
end

Rests.seen_from, Rests.placed = seen_from, placed

local function key_of(ped: string, bone: string): string
    return bone .. (if Game.call("PED::IS_PED_MALE", "h->b", ped) == true then "_m" else "_f")
end

local function rest_of(key: string): Frame?
    if known[key] == nil then
        local n = Host.load(KEY .. key)
        local whole = type(n) == "table" and #n == 12
        for i = 1, 12 do
            whole = whole and type(n[i]) == "number" and n[i] == n[i]
        end
        known[key] = if whole then { o = { n[1], n[2], n[3] }, m = { { n[4], n[5], n[6] }, { n[7], n[8], n[9] }, { n[10], n[11], n[12] } } } else false
    end
    return known[key] or nil
end

local function first_bone(ped: string): string?
    for _, bone in BONES do
        if Bodies.bone(ped, bone) ~= nil then
            return bone
        end
    end
    return nil
end

local function stands_straight(ped: string, body: Frame?): boolean
    if body == nil or body.m[3][3] < STRAIGHT then
        return false
    end
    for _, side in { "L", "R" } do
        local hip, knee = Bodies.bone(ped, "SKEL_" .. side .. "_Thigh"), Bodies.bone(ped, "SKEL_" .. side .. "_Calf")
        if hip == nil or knee == nil or hip.z - knee.z < LEG then
            return false -- sits, or runs
        end
    end
    local speed = Game.call("ENTITY::GET_ENTITY_SPEED", "h->f32", ped)
    return type(speed) == "number" and speed < SLOW
end

-- Looks at one of the people near you. True when it was of use.
function Rests.learn(ped: string): boolean
    local body = Bodies.frame(ped)
    if not stands_straight(ped, body) then
        return false
    end
    local of_use = false
    for _, bone in { first_bone(ped) or BONES[1], "SKEL_Spine3" } do -- those of a belly and of a chest
        local key = key_of(ped, bone)
        local at = if rest_of(key) == nil then bone_frame(ped, bone) else nil
        if at ~= nil then
            local one, list = seen_from(at, body :: any), seen[key] or {}
            seen[key] = list
            table.insert(list, { off = one.o, loc = one.m })
            of_use = true
            if #list >= PEOPLE then
                local o, m = require("body_prop")._math.middle_of(list)
                known[key], seen[key] = { o = o, m = m }, nil
                Host.save(KEY .. key, { o[1], o[2], o[3], m[1][1], m[1][2], m[1][3], m[2][1], m[2][2], m[2][3], m[3][1], m[3][2], m[3][3] })
                Host.log(string.format("wounds: how %s sits in a straight body is known now, from %d people", key, PEOPLE))
            end
        end
    end
    return of_use
end

-- Where the body would be if it stood straight on this bone, for a wound that goes on: as the bone has it. `held` is the bone as
-- the game shows it by what hangs on it, `now` the body as it is. Nil when it isn't known or doesn't fit.
function Rests.place(ped: string, number: number?, held: Frame?, now: Frame?): Frame?
    if not cfg.wound_rest or held == nil or now == nil or unfit >= UNFIT_MOST then
        return nil
    end
    for _, bone in BONES do
        if Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash(bone)) == number then
            local rest, at = rest_of(key_of(ped, bone)), bone_frame(ped, bone)
            if rest == nil or at == nil then
                return nil
            end
            local off, turned = apart(at, held)
            local far, far_turned = apart(placed(held, rest), now)
            -- One that falls has moved on between the two answers, so once they were the same, that is known for good.
            local same = proven or (off < SAME and turned < SAME_TURN)
            if not same or far > FAR or far_turned > FAR_TURN then
                if not same then
                    unfit += 1
                end
                note(string.format("wounds: %s doesn't fit, the bone %.0f cm and %.0f degrees, the body %.0f cm and %.0f degrees, so it is lined up as it stands", bone, off * 100, turned, far * 100, far_turned))
                return nil
            end
            proven, unfit = true, 0
            note(string.format("wounds: put on by %s of a straight body, %.0f cm and %.0f degrees from how this one is bent", bone, far * 100, far_turned))
            return rest
        end
    end
    return nil
end

Host.rest_of = Rests.place

function Rests.forget()
    known, seen, looked, unfit, proven = {}, {}, {}, 0, false
end

Events.on("tick", function()
    if Game.now < next_look then
        return
    end
    next_look = Game.now + EVERY
    if not cfg.wound_rest or not (cfg.guts or cfg.hole) then
        return
    end
    local people = Zombies.people()
    if #people == 0 then
        return
    end
    next_one = next_one % #people + 1 -- one at a time, in turn
    local ped = people[next_one]
    if not looked[ped] and Game.exists(ped) and not Game.dead(ped) then
        looked[ped] = Rests.learn(ped) or nil
    end
end)

Events.on("started", function()
    looked, unfit, lines = {}, 0, 0
end)

return Rests
end

parts["core/bare_bones"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Down to the bone: some of the forearms and lower legs that would come off lose only their flesh, and the bones stay on. For
-- limbs.luau in the add-ons, which says when.
--
-- The bones are models of our own, which the setup builds beside those of the wounds. They are put into the limb first, where
-- nobody sees them, and only then does the game take the limb off. Where they are missing, limbs come off as ever.

local Bleeds = require("@/core/joined")("core/bleeds")
local Bodies = require("@/core/joined")("core/body_parts")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Rests = require("@/core/joined_rare")("core/rests")
local Settings = require("@/core/joined_base")("core/settings")

local ON_WITHIN = 2.5 -- seconds in which the bones have to be in the limb, or it comes off as ever
local TIDY = 10.0 -- and in which bones that came too late are still taken away
local LOOK_FOR_MODELS = 3.0
local STILL = 1.0 -- VISE waits for a body to stand still, but bones are lined up with bones, however it moves
local LOGGED = 80
local MODELS = { "gto_bone_arm_l", "gto_bone_leg_l", "gto_bone_arm_r", "gto_bone_leg_r" } -- in the order of Bodies.LIMBS

Settings.number({ tab = "Limbs", key = "limb_bone", label = "Shot down to the bone", help = "How many arms and legs lose only their flesh. The bare bones stay on, until they are shot off too.", unit = "%", default = 30, min = 0, max = 100, step = 5, presets = { 0, 15, 30, 50, 100 }, everyday = true })
Settings.number({ tab = "Limbs", key = "limb_bone_most", label = "Most bare bones", help = "At once, on all zombies together. Then limbs come off as ever.", unit = "", default = 8, min = 1, max = 24, step = 1, presets = { 4, 8, 16, 24 } })

type Limb = Bodies.Limb
-- `rest`: how the bones sit on the upper arm or the thigh, `long`: from that bone to the elbow or the knee, `held_by`: whether they hang there now.
type One = { ped: string, limb: Limb, prop: any, at: number, done: ((boolean) -> ())?, rest: any?, long: number, look_at: number, bad: number, held_by: string?, told: number, sits: { any }, ups: { { number } }, seen: { { { number } } }, looks: number, failed: number, turns: number, right: boolean, pause: number, reach: number, was: any? }

local cfg = Rules.values
local LOOK_CLOSE, CLOSE_FOR, LOOK_LATER, TELL_EVERY = 0.06, 4.0, 0.5, 5.0 -- seconds
local OFF, LENGTH = 0.7, 0.06 -- metres: an arm that swings or wrestles is up to half a metre further by the time it is asked
local SITS_MOST = 15
local LOOKS, PICTURES = 8, 2 -- how many times they are looked at, and how many pictures an object may be behind
local AGREE, AGREE_MORE, AGREE_MOST = 1.5, 0.5, 4.0 -- degrees: looks further apart than that don't count, after each failure a bit more is fine
local RIGHT_WITHIN, TURNS_MOST, AFTER_A_PIN, SAME_LONG = 1.5, 4, 0.25, 0.03 -- degrees, times, seconds, metres
local TRIES_THERE, MOST_BAD = 3, 8
local all: { One } = {}
local leaving: { { prop: any, ped: string, gone_at: number } } = {}
local here: { [string]: boolean } = {}
local looked_at = -math.huge
local lines = 0

local Bare = {}

local function note(text: string)
    lines += 1
    if lines <= LOGGED then
        Host.log("bones: " .. text)
    end
end

local function model_of(limb: Limb): string
    return MODELS[table.find(Bodies.LIMBS, limb) or 1]
end

-- Asked for early, or the first one would come too late.
local function ask()
    if Game.now - looked_at < LOOK_FOR_MODELS then
        return
    end
    looked_at = Game.now
    for _, model in MODELS do
        if not here[model] and Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
            here[model] = true
            Game.call("STREAMING::REQUEST_MODEL", "u64->", Host.model_hash(model))
            note(model .. " is there")
        end
    end
    Bleeds.ask("bones")
end

local function let_go()
    for model in here do
        Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Host.model_hash(model))
    end
    table.clear(here)
    looked_at = -math.huge
    Bleeds.let_go("bones")
end

Settings.info({
    tab = "Limbs",
    key = "limb_bone_state",
    label = "Bare bones",
    help = "Models of arms and legs, which the setup of the characters builds.",
    has_help = true,
    text = function()
        return if here[MODELS[1]] and here[MODELS[2]] then "Ready" elseif not cfg.limbs or cfg.limb_bone == 0 then "Switch it on first" elseif looked_at < 0 then "Once a zombie comes" else "Not in this game"
    end,
})

local function unit(x: number, y: number, z: number): (number, number, number)
    local long = math.max(1e-6, math.sqrt(x * x + y * y + z * z))
    return x / long, y / long, z / long
end

-- How a forearm or a lower leg lies in the world: up is to the elbow or the knee, and ahead is where the thumb or the toes are.
-- An arm bends that way, and toes point where the body does. The place is the elbow, or for a leg the ankle, so that the foot
-- is on the ground.
local function frame_of(ped: string, limb: Limb): any?
    local top, middle, last = Bodies.bone(ped, limb.bones[1]), Bodies.bone(ped, limb.bones[2]), Bodies.bone(ped, limb.bones[3])
    local body = Bodies.frame(ped)
    if top == nil or middle == nil or last == nil or body == nil then
        return nil
    end
    local ux, uy, uz = unit(middle.x - last.x, middle.y - last.y, middle.z - last.z)
    local ax, ay, az = body.m[1][2], body.m[2][2], body.m[3][2]
    if not limb.leg then
        local bx, by, bz = unit(top.x - middle.x, top.y - middle.y, top.z - middle.z)
        local straight = bx * ux + by * uy + bz * uz
        ax, ay, az = ax * 0.3 + bx - ux * straight, ay * 0.3 + by - uy * straight, az * 0.3 + bz - uz * straight + 0.1
    end
    local along = ax * ux + ay * uy + az * uz
    ax, ay, az = ax - ux * along, ay - uy * along, az - uz * along
    if ax * ax + ay * ay + az * az < 1e-4 then -- it points right where the thumb or the toes should: any way across will do
        ax, ay, az = body.m[1][3], body.m[2][3], body.m[3][3]
        along = ax * ux + ay * uy + az * uz
        ax, ay, az = ax - ux * along, ay - uy * along, az - uz * along
    end
    ax, ay, az = unit(ax, ay, az)
    local rx, ry, rz = ay * uz - az * uy, az * ux - ax * uz, ax * uy - ay * ux
    local o = if limb.leg then last else middle
    return { o = { o.x, o.y, o.z }, m = { { rx, ax, ux }, { ry, ay, uy }, { rz, az, uz } } }
end

local function find(ped: string, limb: Limb): number?
    for i, one in all do
        if one.ped == ped and one.limb == limb then
            return i
        end
    end
    return nil
end

local function take_away(i: number)
    local one = table.remove(all, i) :: One
    table.insert(leaving, { prop = one.prop, ped = one.ped, gone_at = Game.now + TIDY })
end

-- Whether this limb of this one can be shot down to the bone at all. The rare ones have limbs of their own.
function Bare.can(z: any, limb: Limb): boolean
    return here[model_of(limb)] == true and #all < cfg.limb_bone_most and not Bodies.has_cuts(z) and z.rare == nil and find(z.ped, limb) == nil
end

-- Whether it is this time.
function Bare.wanted(z: any, limb: Limb): boolean
    return cfg.limb_bone > 0 and Bare.can(z, limb) and math.random() * 100 < cfg.limb_bone
end

-- Flesh flies from the middle of the limb.
function Bare.spray(ped: string, limb: Limb, size: number)
    local a, b = Bodies.bone(ped, limb.bones[2]), Bodies.bone(ped, limb.bones[3])
    if a ~= nil and b ~= nil and Bleeds.ready() then
        Bleeds.at(Bleeds.FLESH, (a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2, 0.0, math.random() * 2 * math.pi, size)
    end
end

-- The middle of some directions, and how far they are from it, in degrees.
local function apart(ups: { { number } }): (number, number, number, number)
    local x, y, z, sum = 0.0, 0.0, 0.0, 0.0
    for _, up in ups do
        x, y, z = x + up[1], y + up[2], z + up[3]
    end
    x, y, z = unit(x, y, z)
    for _, up in ups do
        sum += math.deg(math.acos(math.clamp(x * up[1] + y * up[2] + z * up[3], -1, 1)))
    end
    return sum / math.max(1, #ups), x, y, z
end

-- A forearm is stiff, so every look has to give the same. While it swings that is so only when the places and the turns of the bones
-- are of the same picture. So each turn is held against the places of its own picture and against those of the one before, and
-- what agrees best counts.
local function middle_of(sits: { any }): (any, number, number, boolean)
    local late, ups, late_ups = {}, {}, {}
    for _, s in sits do
        table.insert(ups, { s.loc[1][3], s.loc[2][3], s.loc[3][3] })
        if s.late ~= nil then
            table.insert(late, s.late)
            table.insert(late_ups, { s.late.loc[1][3], s.late.loc[2][3], s.late.loc[3][3] })
        end
    end
    local now, before = apart(ups), apart(late_ups)
    local older = #late >= 3 and before < now
    local o, m = require("body_prop")._math.middle_of(if older then late else sits)
    return { o = o, m = m }, now, before, older
end

-- Puts the bones into the limb. `done` is told once whether they are in.
function Bare.put(z: any, limb: Limb, done: (boolean) -> ())
    local ped = z.ped
    local bone = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash(limb.bones[2]))
    if type(bone) ~= "number" or bone < 0 then
        done(false)
        return
    end
    local model = model_of(limb)
    local made, prop = pcall(Host.new_worn_prop, {
        models = { model },
        forward = 0,
        height = 0,
        side = 0,
        bone = bone,
        body = function(): any?
            return frame_of(ped, limb)
        end,
        looks = 1,
        own_frame = true,
        log = function(text: string)
            if cfg.testing_tools or string.find(text, "giving up", 1, true) ~= nil or string.find(text, "turn up", 1, true) ~= nil then
                note(model .. ": " .. text)
            end
        end,
    })
    if not made then
        Host.problem("no bones can be laid bare: " .. tostring(prop))
        done(false)
        return
    end
    prop.watched = true -- by still_held below
    local sits: { any } = {} -- how the bones sit in the limb, from the game's own bones over a few frames
    prop.rest_for = function(): any?
        if #sits == 0 then
            return nil
        end
        return middle_of(sits)
    end
    prop.standing_still = function(): boolean
        return true
    end
    table.insert(all, { ped = ped, limb = limb, prop = prop, at = Game.now, done = done, rest = nil, long = 0.0, look_at = 0.0, bad = 0, held_by = nil, told = 0.0, sits = sits, ups = {}, seen = { {}, {}, {} }, looks = 0, failed = 0, turns = 0, right = false, pause = 0.0, reach = 0.0, was = nil })
end

-- What a bone of the body has as its own place and axes, in the world.
local function bone_of(ped: string, name: string): any?
    local at, axes = Bodies.bone(ped, name), Bodies.turns(ped, name)["now xyz"]
    if at == nil or axes == nil then
        return nil
    end
    local m = {}
    for row = 1, 3 do
        m[row] = { axes[1][row], axes[2][row], axes[3][row] }
    end
    return { o = { at.x, at.y, at.z }, m = m }
end

local function length_of(ped: string, limb: Limb): number?
    local a, b = Bodies.bone(ped, limb.bones[1]), Bodies.bone(ped, limb.bones[2])
    return if a ~= nil and b ~= nil then Game.distance(a.x, a.y, a.z, b.x, b.y, b.z) else nil
end

local function reach_of(ped: string, limb: Limb): number?
    local a, b = Bodies.bone(ped, limb.bones[2]), Bodies.bone(ped, limb.bones[3])
    return if a ~= nil and b ~= nil then Game.distance(a.x, a.y, a.z, b.x, b.y, b.z) else nil
end

-- Where the bones go on, seen from the bone they hang on. That one is the elbow itself, or the knee, and the ankle is right below it.
local function joint_at(one: One, m: any, otherwise: any): any
    local reach = if one.limb.leg then reach_of(one.ped, one.limb) else 0.0
    return if reach ~= nil then { -reach * m[1][3], -reach * m[2][3], -reach * m[3][3] } else otherwise
end

-- The object that hangs there is a picture behind the bones while an arm swings. Lined up by it, the bones ended up 7 cm beside the elbow
-- in the real game. So where they belong is worked out from the bones alone, which are asked in one go.
local function learn(one: One)
    local bone, frame = bone_of(one.ped, one.limb.bones[2]), frame_of(one.ped, one.limb)
    if bone ~= nil and frame ~= nil and #one.sits < SITS_MOST then
        local sit, late = Rests.seen_from(bone, frame), nil
        if one.was ~= nil then
            late = Rests.seen_from(bone, one.was)
            late = { off = joint_at(one, late.m, sit.o), loc = late.m }
        end
        table.insert(one.sits, { off = joint_at(one, sit.m, sit.o), loc = sit.m, late = late })
        one.was = frame
    end
end

-- In the real game bones went on up to 54 degrees off while the limb swung, and stayed so. So once on, they are looked at: by where
-- the elbow and the wrist are, or the knee and the ankle, it is known which way they should point. An object is a picture or two behind
-- the bones, so each look is held against those pictures too, and the one that gives the same each time counts. Then they are
-- turned about the joint.
local function turn_right(one: One)
    local prop = one.prop
    if one.right or one.held_by ~= nil or Game.now < one.pause or prop.stage ~= "worn" or prop.obj == nil or prop.loc == nil or prop.off_b == nil or type(prop.frame) ~= "function" then
        return
    end
    local want, is, reach = frame_of(one.ped, one.limb), prop:frame(prop.obj), reach_of(one.ped, one.limb)
    if want == nil or is == nil or reach == nil or math.abs(reach - one.reach) > SAME_LONG then
        return
    end
    table.insert(one.ups, 1, { want.m[1][3], want.m[2][3], want.m[3][3] })
    if #one.ups <= PICTURES then
        return
    end
    one.ups[PICTURES + 2] = nil
    for back, up in one.ups do -- where they should point, as the object itself sees it: straight up when all is right
        table.insert(one.seen[back], {
            is.m[1][1] * up[1] + is.m[2][1] * up[2] + is.m[3][1] * up[3],
            is.m[1][2] * up[1] + is.m[2][2] * up[2] + is.m[3][2] * up[3],
            is.m[1][3] * up[1] + is.m[2][3] * up[2] + is.m[3][3] * up[3],
        })
    end
    one.looks += 1
    if one.looks < LOOKS then
        return
    end
    local least, x, y, z = math.huge, 0.0, 0.0, 1.0
    for _, ups in one.seen do
        local far, a, b, c = apart(ups)
        if far < least then
            least, x, y, z = far, a, b, c
        end
        table.clear(ups)
    end
    table.clear(one.ups)
    one.looks, one.pause = 0, Game.now + AFTER_A_PIN
    if least > math.min(AGREE_MOST, AGREE + one.failed * AGREE_MORE) then
        one.failed += 1
        return
    end
    local off = math.deg(math.acos(math.clamp(z, -1, 1)))
    if off <= RIGHT_WITHIN or one.turns >= TURNS_MOST or z < -0.5 then
        one.right = true
        note(string.format("%s: they point %.1f degrees from where they should, by looks %.1f apart, turned %d times", one.limb.name, off, least, one.turns))
        return
    end
    local c = 1 / (1 + z) -- the shortest turn from straight up to there
    local turn = { { 1 - x * x * c, -x * y * c, x }, { -x * y * c, 1 - y * y * c, y }, { -x, -y, z } }
    local loc, at = {}, prop.off_b
    for row = 1, 3 do
        loc[row] = {}
        for k = 1, 3 do
            loc[row][k] = prop.loc[row][1] * turn[1][k] + prop.loc[row][2] * turn[2][k] + prop.loc[row][3] * turn[3][k]
        end
    end
    if one.limb.leg then -- its place is the ankle, that of an arm the elbow, which is the joint itself
        at = joint_at(one, loc, at)
    end
    prop:pin_at(at, loc)
    one.turns += 1
    note(string.format("%s: turned into place, they were %.1f degrees off, by looks %.1f apart", one.limb.name, off, least))
end

-- Kept while the limb is still whole, for the case below.
local function remember(one: One)
    local upper, frame = bone_of(one.ped, one.limb.bones[1]), frame_of(one.ped, one.limb)
    one.long = length_of(one.ped, one.limb) or 0.0
    one.reach = reach_of(one.ped, one.limb) or 0.0
    if upper ~= nil and frame ~= nil then
        one.rest = Rests.seen_from(upper, frame)
    end
end

-- In the real game a forearm that comes off lets go of what hangs on it: the bones stayed in the air where the arm had been. So they
-- are looked at, and put on again. Where the forearm or the lower leg holds nothing any more, the bone above it does, and the
-- elbow or the knee is stiff then. False when nothing holds them, and then they go: nothing may hang in the air.
local function still_held(one: One): boolean
    local prop = one.prop
    if Game.now < one.look_at or type(prop.frame) ~= "function" or prop.obj == nil or prop.stage ~= "worn" or not prop:exists(prop.obj) then
        return true
    end
    one.look_at = Game.now + (if Game.now - one.at < CLOSE_FOR then LOOK_CLOSE else LOOK_LATER)
    local is, want = prop:frame(prop.obj), nil
    if one.held_by ~= nil then
        local upper = bone_of(one.ped, one.limb.bones[1])
        want = if upper ~= nil then Rests.placed(upper, one.rest) else nil
    else
        local long = length_of(one.ped, one.limb)
        want = if long ~= nil and math.abs(long - one.long) < LENGTH then frame_of(one.ped, one.limb) else nil
    end
    local held = Game.call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", prop.obj, one.ped) == true
    local off, turned = math.huge, 180.0
    if is ~= nil and want ~= nil then
        off = Game.distance(is.o[1], is.o[2], is.o[3], want.o[1], want.o[2], want.o[3])
        turned = math.deg(math.acos(math.clamp(is.m[1][3] * want.m[1][3] + is.m[2][3] * want.m[2][3] + is.m[3][3] * want.m[3][3], -1, 1)))
    end
    local good = held and off < OFF
    if not good or Game.now >= one.told then
        one.told = Game.now + TELL_EVERY
        if not good or cfg.testing_tools then
            note(string.format("%s: %s, by the picture before %s from its place and %.0f degrees, on the %s", one.limb.name, if held then "held" else "let go of", if off < 100 then string.format("%.0f cm", off * 100) else "nobody knows how far", turned, one.held_by or "limb itself"))
        end
    end
    if good then
        one.bad = 0
        return true
    end
    one.bad += 1
    if one.bad > MOST_BAD then
        note(one.limb.name .. ": nothing holds the bones, so they are taken away")
        return false
    end
    if one.held_by == nil and (want == nil or one.bad > TRIES_THERE) and one.rest ~= nil then
        local bone = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", one.ped, Host.signed_hash(one.limb.bones[1]))
        if type(bone) == "number" and bone >= 0 then
            one.held_by, one.bad = if one.limb.leg then "thigh" else "upper arm", 0
            prop.bone = bone
            prop:pin_at(one.rest.o, one.rest.m)
            return true
        end
    end
    prop:pin_at(prop.off_b, prop.loc)
    return true
end

-- The bones go too. False when there were none.
function Bare.drop(ped: string, limb: Limb): boolean
    local i = find(ped, limb)
    if i == nil then
        return false
    end
    take_away(i)
    return true
end

Events.on("tick", function(dt)
    if cfg.limbs and cfg.limb_bone > 0 or cfg.testing_tools then
        if Game.exists(Game.call("PLAYER::PLAYER_PED_ID", "->h")) then
            ask()
        end
    elseif next(here) ~= nil and #all == 0 then
        let_go()
    end
    for i = #all, 1, -1 do
        local one = all[i]
        if not Game.exists(one.ped) then
            take_away(i)
            continue
        end
        one.prop.still_s = STILL
        if one.done ~= nil then
            learn(one)
        end
        local fine, problem = Host.update_worn_prop(one.prop, dt, true, one.ped)
        local done = one.done
        if not fine then
            Host.problem("bones: " .. tostring(problem))
            take_away(i)
            if done ~= nil then
                done(false)
            end
        elseif done ~= nil then
            if one.prop:is_worn() then
                one.done = nil
                remember(one)
                if #one.sits > 0 and one.prop.fit ~= nil then -- by all the looks, before the flesh comes off
                    local rest, now, before, older = middle_of(one.sits)
                    one.prop:pin_at(rest.o, rest.m)
                    note(string.format("%s: the looks are %.1f degrees apart, %.1f with the places of the picture before, which %s", one.limb.name, now, before, if older then "count" else "don't count"))
                end
                local o = one.prop.off_b
                note(string.format("in the limb after %.1f s, by %d looks at its bones, %s cm from the bone it is on", Game.now - one.at, #one.sits, if type(o) == "table" then string.format("%.1f", math.sqrt(o[1] ^ 2 + o[2] ^ 2 + o[3] ^ 2) * 100) else "?"))
                done(true)
            elseif Game.now - one.at > ON_WITHIN then
                note("the bones did not get in, so the limb comes off")
                take_away(i)
                done(false)
            end
        elseif not still_held(one) then
            take_away(i)
        else
            turn_right(one)
        end
    end
    for i = #leaving, 1, -1 do
        local one = leaving[i]
        Host.update_worn_prop(one.prop, dt, false, if Game.exists(one.ped) then one.ped else Game.NOBODY)
        if Game.now >= one.gone_at and Host.is_tidy(one.prop) then
            table.remove(leaving, i)
        end
    end
end)

Events.on("started", function()
    lines = 0
end)

Events.on("unload", function()
    for _, list in { all, leaving } :: { any } do
        for _, one in list do
            one.prop:remove("unload")
        end
        table.clear(list)
    end
    let_go()
end)

return Bare
end

parts["core/strands"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Guts that hang out of a torn belly and swing while the zombie walks, and lie still beside it once it is down. For guts.luau in
-- the add-ons.
--
-- Two strands, each a row of short pieces, which are models of our own on the bone that the wound is on. The game knows nothing of
-- ropes, so we work out ourselves how a row hangs, for a few zombies near you only, and tell each piece where it is on that bone.
-- Everything here is in metres and seconds.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")

local LINK = "gto_gut_link"
local LONG, THICK = 0.082, 0.013 -- of a piece
local FROM = { { -0.026, 0.016, -0.036 }, { 0.030, 0.014, -0.042 } } -- in the wound: to its right, ahead and up
local ROUND = 0.15 -- how a body goes round: half as wide as it is at the belly
local FALLS, SLOWS, RUBS = 9.8, 1.4, 0.35 -- the last: how much of its way a piece keeps on the ground
local LONGEST_STEP = 0.05
local PULLS = 3 -- times that all pieces are pulled together again, each frame
local JUMPED = 0.6 -- further than that between two frames nobody goes: the zombie was put somewhere else
local FAR = 30.0 -- from you: beyond that they hang still
local MOVED, TURNED = 0.0015, 0.012 -- less than that nobody sees, so the game isn't told
local RESTS_BELOW, RESTS_AFTER, WAKES = 0.0012, 0.6, 0.04
local LOOK_EVERY, CARES_EVERY = 0.25, 0.5
local TIDY = 10.0
local STILL = 1.0
local SPOTS, SPOT_APART, SPOT_BELOW = 63, 0.7, 8.0 -- where they are made: so many places, metres from one to the next, and under the wound
local spot = 0

Settings.switch({ tab = "Guts", key = "gut_hang", label = "Guts hang out and swing", help = "While it walks. They lie still once it is down.", default = true, everyday = true })
Settings.number({ tab = "Guts", key = "gut_hang_long", label = "How long they hang", help = "One of the two is a piece shorter. More pieces cost more frames.", unit = " pieces", default = 3, min = 1, max = 6, step = 1, presets = { 2, 3, 4, 6 } })
Settings.number({ tab = "Guts", key = "gut_hang_most", label = "Zombies with hanging guts", help = "At once. The one that has had them longest loses them first.", unit = "", default = 3, min = 1, max = 8, step = 1, presets = { 1, 3, 5, 8 } })

type Point = { number } -- where it is, and where it was the frame before
type Piece = { prop: any, off: { number }?, loc: any?, cared: number }
type Strand = { from: { number }, points: { Point }, pieces: { Piece } }
type Hanging = { ped: string, wound: any, strands: { Strand }, last: number, down: boolean, ground: number?, look_at: number, near: boolean, still: number, sleeps: boolean, x: number?, y: number?, z: number? }

local cfg = Rules.values
local all: { Hanging } = {}
local leaving: { { prop: any, ped: string, gone_at: number } } = {}

local Strands = { LINK = LINK }

local function axis(m: any, column: number): (number, number, number)
    return m[1][column], m[2][column], m[3][column]
end

-- a, the other way about, times b
local function back_times(a: any, b: any): any
    local out = {}
    for row = 1, 3 do
        out[row] = {}
        for column = 1, 3 do
            out[row][column] = a[1][row] * b[1][column] + a[2][row] * b[2][column] + a[3][row] * b[3][column]
        end
    end
    return out
end

local function straight_down(strand: Strand, x: number, y: number, z: number)
    for i, p in strand.points do
        p[1], p[2], p[3] = x, y, z - (i - 1) * LONG
        p[4], p[5], p[6] = p[1], p[2], p[3]
    end
end

-- How piece `i` of a strand lies: from its upper end, with its second axis up along itself. Every other one is turned half
-- about, or they would look like beads on a string.
local function lies(strand: Strand, i: number, right_x: number, right_y: number, right_z: number): any
    local a, b = strand.points[i], strand.points[i + 1]
    local ux, uy, uz = a[1] - b[1], a[2] - b[2], a[3] - b[3]
    local long = math.max(1e-6, math.sqrt(ux * ux + uy * uy + uz * uz))
    ux, uy, uz = ux / long, uy / long, uz / long
    local along = right_x * ux + right_y * uy + right_z * uz
    local rx, ry, rz = right_x - ux * along, right_y - uy * along, right_z - uz * along
    long = math.sqrt(rx * rx + ry * ry + rz * rz)
    if long < 0.05 then -- it lies along that way itself
        rx, ry, rz = uy, -ux, 0
        long = math.max(1e-6, math.sqrt(rx * rx + ry * ry))
    end
    if i % 2 == 0 then
        long = -long
    end
    rx, ry, rz = rx / long, ry / long, rz / long
    return { o = { a[1], a[2], a[3] }, m = { { rx, uy * rz - uz * ry, ux }, { ry, uz * rx - ux * rz, uy }, { rz, ux * ry - uy * rx, uz } } }
end

-- One step of time for one strand, with the wound at `o`, turned as `m`.
local function swing(one: Hanging, strand: Strand, o: any, m: any, dt: number): number
    local points = strand.points
    local rx, ry, rz = axis(m, 1)
    local ax, ay, az = axis(m, 2)
    local ux, uy, uz = axis(m, 3)
    local f = strand.from
    local x, y, z = o[1] + rx * f[1] + ax * f[2] + ux * f[3], o[2] + ry * f[1] + ay * f[2] + uy * f[3], o[3] + rz * f[1] + az * f[2] + uz * f[3]
    local first = points[1]
    if math.abs(x - first[1]) + math.abs(y - first[2]) + math.abs(z - first[3]) > JUMPED then
        straight_down(strand, x, y, z)
    end
    first[1], first[2], first[3] = x, y, z
    local keeps = math.exp(-SLOWS * dt) * dt / math.max(one.last, 1e-3)
    local fall = FALLS * dt * dt
    for i = 2, #points do
        local p = points[i]
        local px, py, pz = p[1], p[2], p[3]
        p[1], p[2], p[3] = px + (px - p[4]) * keeps, py + (py - p[5]) * keeps, pz + (pz - p[6]) * keeps - fall
        p[4], p[5], p[6] = px, py, pz
    end
    local ground = one.ground
    for _ = 1, PULLS do
        for i = 2, #points do
            local a, b = points[i - 1], points[i]
            local dx, dy, dz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
            local off = (math.sqrt(dx * dx + dy * dy + dz * dz) - LONG) / math.max(1e-6, math.sqrt(dx * dx + dy * dy + dz * dz))
            if i == 2 then -- the upper end stays in the wound
                b[1], b[2], b[3] = b[1] - dx * off, b[2] - dy * off, b[3] - dz * off
            else
                off /= 2
                a[1], a[2], a[3] = a[1] + dx * off, a[2] + dy * off, a[3] + dz * off
                b[1], b[2], b[3] = b[1] - dx * off, b[2] - dy * off, b[3] - dz * off
            end
        end
        for i = 2, #points do -- never into the body, nor into the ground
            local p = points[i]
            local dx, dy, dz = p[1] - o[1], p[2] - o[2], p[3] - o[3]
            local aside, ahead = dx * rx + dy * ry + dz * rz, dx * ax + dy * ay + dz * az
            local part = aside / ROUND
            local least = THICK - 0.12 * (1 - math.sqrt(math.max(0.02, 1 - part * part)))
            if ahead < least and math.abs(part) < 1 then
                local by = least - ahead
                p[1], p[2], p[3] = p[1] + ax * by, p[2] + ay * by, p[3] + az * by
            end
            if ground ~= nil and p[3] < ground + THICK then
                p[3] = ground + THICK
                p[4], p[5], p[6] = p[1] - (p[1] - p[4]) * RUBS, p[2] - (p[2] - p[5]) * RUBS, p[3]
            end
        end
    end
    local most = 0.0
    for i = 2, #points do
        local p = points[i]
        most = math.max(most, math.abs(p[1] - p[4]) + math.abs(p[2] - p[5]) + math.abs(p[3] - p[6]))
    end
    return most
end

local function differs(a: any, b: any, off_a: any, off_b: any): boolean
    for i = 1, 3 do
        if math.abs(off_a[i] - off_b[i]) > MOVED then
            return true
        end
        for k = 1, 3 do
            if math.abs(a[i][k] - b[i][k]) > TURNED then
                return true
            end
        end
    end
    return false
end

-- The bone itself, from the wound, the one thing on it whose place is known.
local function bone_of(wound: any, now: any): (any, any)
    local loc, off = wound.loc, wound.off_b
    local m = {}
    for row = 1, 3 do
        m[row] = {}
        for column = 1, 3 do
            m[row][column] = now.m[row][1] * loc[column][1] + now.m[row][2] * loc[column][2] + now.m[row][3] * loc[column][3]
        end
    end
    local o = {}
    for row = 1, 3 do
        o[row] = now.o[row] - (m[row][1] * off[1] + m[row][2] * off[2] + m[row][3] * off[3])
    end
    return o, m
end

local function put(piece: Piece, at: any, bone_o: any, bone_m: any)
    local loc = back_times(bone_m, at.m)
    local dx, dy, dz = at.o[1] - bone_o[1], at.o[2] - bone_o[2], at.o[3] - bone_o[3]
    local off = {}
    for i = 1, 3 do
        off[i] = bone_m[1][i] * dx + bone_m[2][i] * dy + bone_m[3][i] * dz
    end
    if piece.off == nil or differs(loc, piece.loc, off, piece.off) then
        piece.off, piece.loc = off, loc
        piece.prop:pin_at(off, loc)
    end
end

local function drop(one: Hanging)
    for _, strand in one.strands do
        for _, piece in strand.pieces do
            table.insert(leaving, { prop = piece.prop, ped = one.ped, gone_at = Game.now + TIDY })
        end
    end
end

local function find(ped: string): number?
    for i, one in all do
        if one.ped == ped then
            return i
        end
    end
    return nil
end

local function new_piece(one: Hanging, strand: Strand, i: number): Piece?
    local made, prop = pcall(Host.new_worn_prop, {
        models = { LINK },
        forward = 0,
        height = 0,
        side = 0,
        bone = one.wound.bone,
        body = function(): any?
            local now = one.wound:frame(one.wound.obj)
            if now == nil then
                return nil
            end
            return lies(strand, i, axis(now.m, 1))
        end,
        looks = 1,
        own_frame = true,
        log = function(text: string)
            if string.find(text, "giving up", 1, true) ~= nil or string.find(text, "turn up", 1, true) ~= nil or string.find(text, "leaving it", 1, true) ~= nil then
                Host.log("guts: a piece that hangs: " .. text)
            end
        end,
    })
    if not made then
        Host.problem("no guts can hang: " .. tostring(prop))
        return nil
    end
    prop.standing_still = function(): boolean
        return true
    end
    spot = spot % SPOTS + 1
    local dx, dy, target = (spot % 8) * SPOT_APART, (spot // 8) * SPOT_APART, prop.target
    if type(target) == "function" then
        prop.target = function(self: any, body: any): (any, any)
            local where, axes = target(self, body)
            if self.stage == "none" then -- where it is made
                where = { where[1] + dx, where[2] + dy, where[3] - SPOT_BELOW }
            end
            return where, axes
        end
    end
    return { prop = prop, off = nil, loc = nil, cared = 0.0 }
end

local function has_place(wound: any): boolean
    return type(wound.frame) == "function" and type(wound.off_b) == "table" and type(wound.loc) == "table" and type(wound.bone) == "number" and wound.obj ~= nil
end

-- From this wound, which is on. False when that can't be.
function Strands.hang(ped: string, wound: any): boolean
    if not cfg.gut_hang or find(ped) ~= nil or not has_place(wound) then
        return false
    end
    local now = wound:frame(wound.obj)
    if now == nil then
        return false
    end
    while #all >= cfg.gut_hang_most do
        drop(table.remove(all, 1) :: Hanging)
    end
    local one: Hanging = { ped = ped, wound = wound, strands = {}, last = 1 / 30, down = false, ground = nil, look_at = 0, near = true, still = 0.0, sleeps = false, x = nil, y = nil, z = nil }
    for n, from in FROM do
        local strand: Strand = { from = from, points = {}, pieces = {} }
        for i = 1, math.max(1, cfg.gut_hang_long - (n - 1)) + 1 do
            strand.points[i] = table.create(6, 0)
        end
        straight_down(strand, now.o[1] + now.m[1][2] * 0.03, now.o[2] + now.m[2][2] * 0.03, now.o[3] - 0.04)
        table.insert(one.strands, strand)
        for i = 1, #strand.points - 1 do
            local piece = new_piece(one, strand, i)
            if piece == nil then
                drop(one)
                return false
            end
            table.insert(strand.pieces, piece)
        end
    end
    table.insert(all, one)
    return true
end

function Strands.let_go(ped: string)
    local i = find(ped)
    if i ~= nil then
        drop(table.remove(all, i) :: Hanging)
    end
end

-- What is asked of the game only now and then: how far off it is, whether it is down, and where the ground is then.
local function look(one: Hanging, px: number?, py: number, pz: number, is_down: (string) -> boolean)
    one.look_at = Game.now + LOOK_EVERY
    local x, y, z = Game.position(one.ped)
    if x == nil then
        return
    end
    one.near = px ~= nil and Game.distance(x, y, z, px, py, pz) < FAR
    one.down = Game.dead(one.ped) or is_down(one.ped)
    if one.down then
        local above = Game.call("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", "h,b->f32", one.ped, false)
        one.ground = if type(above) == "number" and above > -1 and above < 2.5 then z - above else nil
    else
        one.ground = nil
    end
    if one.sleeps and (not one.down or one.x == nil or Game.distance(x, y, z, one.x, one.y :: number, one.z :: number) > WAKES) then
        one.sleeps, one.still = false, 0.0
    end
    if not one.sleeps then
        one.x, one.y, one.z = x, y, z
    end
end

local function care(one: Hanging, piece: Piece, dt: number)
    local prop = piece.prop
    piece.cared += dt
    if prop:is_worn() and piece.cared < CARES_EVERY then
        return
    end
    prop.still_s = STILL
    local fine, problem = Host.update_worn_prop(prop, piece.cared, true, one.ped)
    piece.cared = 0.0
    if not fine then
        Host.problem("guts that hang: " .. tostring(problem))
    end
    if not prop:is_worn() then
        piece.off, piece.loc = nil, nil
        one.sleeps = false -- one that comes back has to be put in its place
    end
end

-- Every frame. `is_down`: whether somebody lies on the ground.
function Strands.tick(dt: number, is_down: (string) -> boolean)
    if #all > 0 then
        local px, py, pz = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        for i = #all, 1, -1 do
            local one = all[i]
            if not cfg.gut_hang or not Game.exists(one.ped) then
                drop(table.remove(all, i) :: Hanging)
                continue
            end
            for _, strand in one.strands do
                for _, piece in strand.pieces do
                    care(one, piece, dt)
                end
            end
            if Game.now >= one.look_at then
                look(one, px, py, pz, is_down)
            end
            if dt <= 0 or one.sleeps or not one.near or not has_place(one.wound) or not one.wound:is_worn() then
                continue
            end
            local now = one.wound:frame(one.wound.obj)
            if now == nil then
                continue
            end
            local step = math.min(dt, LONGEST_STEP)
            local most = 0.0
            local bone_o, bone_m = bone_of(one.wound, now)
            local rx, ry, rz = axis(now.m, 1)
            for _, strand in one.strands do
                most = math.max(most, swing(one, strand, now.o, now.m, step))
                for k, piece in strand.pieces do
                    if piece.prop:is_worn() then
                        put(piece, lies(strand, k, rx, ry, rz), bone_o, bone_m)
                    end
                end
            end
            one.last = step
            one.still = if one.down and most < RESTS_BELOW then one.still + step else 0.0
            one.sleeps = one.still >= RESTS_AFTER
        end
    end
    for i = #leaving, 1, -1 do
        local one = leaving[i]
        Host.update_worn_prop(one.prop, dt, false, if Game.exists(one.ped) then one.ped else Game.NOBODY)
        if Game.now >= one.gone_at and Host.is_tidy(one.prop) then
            table.remove(leaving, i)
        end
    end
end

-- For the log and the checks: how many hang, and how many of those lie still for good.
function Strands.count(): (number, number)
    local sleep = 0
    for _, one in all do
        sleep += if one.sleeps then 1 else 0
    end
    return #all, sleep
end

Events.on("unload", function()
    for _, one in all do
        drop(one)
    end
    for _, one in leaving do
        one.prop:remove("unload")
    end
    table.clear(all)
    table.clear(leaving)
end)

return Strands
end

parts["rare"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Grand Theft Oxygen: the rare zombies of the Gruesome look. They turn up among the others now and then, in a body of their
-- own that the characters setup makes. One whose body is not in the game never comes.
--
--   name      as its character is called; the model is found by it, as in kinds.luau
--   key       the start of its settings
--   percent   so many of a hundred zombies are one of these (a setting)
--   after     seconds before the first one can come, and in Rounds from which round on
--   round     in Rounds it always comes in every round that this goes into (a setting)
--   most      how many at once (a setting), and many: from how many on its setting warns. A guess, no PC has shown it yet
--   speed, health, bite   as in kinds.luau
--   thick     how thick its arms and legs are, times a person's
--   mouth     where its breath comes out: metres above the middle of the body
--   tough     so many times the shots take a limb off
--   whole     nothing comes off before it has only this part of its health left
--   halves    it can be blown in half
--   boss      with a health bar and a word before it comes. It leaves after `stays` seconds.
--   burns     it is on fire
--
-- Its model needs the cuts for limbs that come off: see split.py beside the models.
--
-- Models, all CC BY 4.0, changed by us: "Zombie Hazmat" by LxNazarov, "Zombie {DRAFT}" by AspectStudios, "Zombie: The Burnt"
-- by CatBYTE Studio (K3NMA), "Bloodthirsty Zombie Monster" by ItsKrish7, "GORETHAX // The Chainbound Devourer" by Atahan3D.

return {
    { name = "Hazmat Zombie", key = "hazmat", label = "Hazmat suit", percent = 3.25, most = 3, many = 8, after = 0, from_round = 2, speed = 0.8, health = 1.5, bite = 1, thick = 1.3, mouth = 0.62 },
    { name = "Torn Up Zombie", key = "torn", label = "Torn-up one", percent = 3.25, most = 3, many = 5, after = 0, from_round = 2, speed = 1, health = 1.2, bite = 1.2, thick = 1.1, mouth = 0.62, halves = true },
    { name = "Burnt Zombie", key = "burnt", label = "Burnt one", percent = 2.25, most = 2, many = 8, after = 30, from_round = 3, speed = 0.9, health = 1.2, bite = 1, thick = 0.9, mouth = 0.62, burns = true },
    { name = "Bloodthirsty Zombie", key = "blood", label = "Bloodthirsty", percent = 1.75, most = 5, many = 8, after = 90, from_round = 5, speed = 1.05, health = 4, bite = 1.6, thick = 1.9, mouth = 0.8, tough = 2, halves = true },
    { name = "Gorethax", key = "gorethax", label = "Gorethax", percent = 1.25, most = 1, many = 4, after = 180, from_round = 8, round = 10, speed = 0.7, health = 12, bite = 2, thick = 3.2, mouth = 0.8, tough = 2, whole = 0.3, boss = true, stays = 240 },
}
end

parts["addons/rare"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: rare zombies with a body of their own, in the Gruesome look. Who there is stands in rare.luau.
--
-- For each zombie that turns, dice are thrown for each of them. The next zombie that you don't see then gets that body; when
-- there is none for a while, one is brought in from out of your sight. So nobody changes before your eyes, unless the player
-- wants many of them.
--
-- The burnt one is on fire. The game's own fire never took on him while he was protected from it, it would hurt him, and it is
-- hard to see on a person. So he wears flames that are only an effect: the game's torch, on a few of his bones. That one is known
-- to work from Kerosene by ACDevkit (MIT). Never play an effect whose name is only a guess (bug 101).
-- You burn with the game's own fire, for a short time and never to death, and with the same flames.

local Bodies = require("@/core/joined")("core/body_parts")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Look = require("@/core/joined_screens")("ui/look")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Shield = require("@/core/joined_2")("core/shield")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")

local TAB = "Rare"
local IN_MODES = { Outbreak = true, Rounds = true, Swarm = true, ["Take Back Leonida"] = true }
local THINK_EVERY = 0.25
local OUT_OF_SIGHT = 18.0 -- metres
local WAITS = 12.0 -- seconds for one that you don't see, then one is brought in
local AWAY = 35.0 -- metres
local MOST_WAITING = 2
local MOST = 150 -- as many as there can be zombies: "Most at once" under Victims
local PLENTY = 10 -- percent. From there on one becomes it as soon as it turns, seen or not, and from the start
local WORD_AGAIN = 60.0 -- seconds between two words about a boss
local AHEAD, ALL_AHEAD, BESIDE_YOU = 5.0, 8.0, 2.7 -- metres, for those that are put in front of you
local HOLD_AGAIN = 3.0 -- seconds
local ROOM = 1.6 -- times the usual between two of them, when all are shown side by side
local MOST_FLAMES = 8 -- how many burn with the game's fire at once. The others glow
local WARNED = 6.0 -- seconds between the word and the boss
local AGAIN = 10.0 -- seconds, when there was no place for one
local ARRIVES = 12.0 -- seconds until one that never came is written off

local FLAMES, OWN, GLOW, OFF = "Flames", "The game's own fire", "Glow and smoke", "Off"
local EFFECTS_IN, FLAME = "core", "ent_amb_fire_torch"
local BURNING_BONES = { -- and which lost parts take each away, by the numbers of cuts.luau
    { bone = "SKEL_Spine3", gone = { 15 } },
    { bone = "SKEL_Pelvis", gone = { 16 } },
    { bone = "SKEL_Head", gone = { 1, 15 } },
    { bone = "SKEL_L_Forearm", gone = { 4, 5, 15 } },
    { bone = "SKEL_R_Forearm", gone = { 7, 8, 15 } },
    { bone = "SKEL_L_Thigh", gone = { 11, 16 } },
    { bone = "SKEL_R_Thigh", gone = { 14, 16 } },
}
local IN_FULL, FEWER = 3, 3 -- so many of them burn all over; the others on so many bones, the first ones above
local BURNS_ON = 8.0 -- seconds, after he is dead
local ALIGHT_AGAIN = 3.0 -- seconds
local BESIDE = 4.0 -- metres
local HOT = 0.25 -- of your health: with less than that you are put out at once
local HURT_LATELY = 0.6 -- seconds
local TRACED = 12 -- lines in the log

local List = require("@/core/joined_rare")("rare") :: { any }
local cfg = Settings.values

Settings.switch({ tab = TAB, key = "rare", label = "Rare zombies", help = "Now and then one with a body of its own. Only in the Gruesome look.", default = true })
Settings.info({
    tab = TAB,
    key = "rare_has",
    label = "Their characters",
    help = "The characters setup adds them.",
    has_help = true,
    text = function(): string
        local missing = 0
        for _, one in List do
            missing += if Kinds.installed(one.kind) == nil then 1 else 0
        end
        return if missing == 0 then "all in the game" elseif missing == #List then "not in the game" else string.format("%d of %d missing", missing, #List)
    end,
})
local show: ({ any }) -> ()
Settings.action({
    tab = TAB,
    key = "rare_show_all",
    label = "Show all five",
    help = "They stand still in front of you, for a good look. No game has to be running.",
    closes = true,
    run = function()
        show(List)
    end,
})
for _, one in List do
    one.kind = Kinds.make({ name = one.name, realistic = Kinds.model_for(one.name), speed = one.speed, health = one.health, bite = one.bite, mouths = { cartoony = one.mouth, base = one.mouth } })
    Kinds.own(one.kind)
    Settings.switch({ tab = TAB, key = "rare_" .. one.key, label = one.label, help = "Off, it never comes.", default = true })
    local often = "rare_" .. one.key .. "_percent"
    Settings.number({
        tab = TAB,
        key = often,
        label = function(): string
            local percent = cfg[often]
            return one.label .. ": " .. (if percent > 0 then string.format("about 1 in %d", math.round(100 / percent)) else "never")
        end,
        help = (if one.boss then "At 0% he only comes in his rounds, see below." else "How many of the zombies are one of these. 0% is never.")
            .. " Over 100% in all, they share: two at 100% are half and half.",
        unit = "%",
        default = one.percent,
        min = 0,
        max = 100,
        step = 0.25,
        presets = { 0, 1, 2, 5, 10, 25, 50, 100 },
    })
    local most = "rare_" .. one.key .. "_most"
    Settings.number({
        tab = TAB,
        key = most,
        label = function(): string
            return one.label .. ": most at once" .. (if cfg[most] > one.many then ", may slow the game" else "")
        end,
        help = string.format('More than %d can slow the game down on some PCs. "Most at once" under Victims counts for all zombies together.', one.many),
        unit = "",
        default = one.most,
        min = 1,
        max = MOST,
        step = 1,
        presets = { 1, 2, 3, 5, 10, 24, MOST },
    })
end
Settings.number({ tab = TAB, key = "rare_boss_round", label = "Gorethax comes in every", help = "Only in Rounds: every round that this goes into. 0 leaves it to chance.", unit = " rounds", default = 10, min = 0, max = 50, step = 1, presets = { 0, 5, 10, 20 } })
Settings.number({ tab = TAB, key = "rare_boss_health", label = "Gorethax: his health", help = "Times that of an ordinary zombie.", unit = "x", default = 12, min = 2, max = 50, step = 1, presets = { 6, 12, 20, 40 } })
Settings.choice({ tab = TAB, key = "rare_fire", label = "The burnt one burns with", help = "Flames are only an effect. The game's own fire is harder to see, and he may throw himself about.", default = FLAMES, options = { FLAMES, OWN, GLOW, OFF } })
Settings.number({ tab = TAB, key = "rare_flame_size", label = "How big his flames are", help = "Smaller ones cost less.", unit = "x", default = 1.5, min = 0.25, max = 3, step = 0.25, presets = { 0.5, 1, 1.5, 2 } })
Settings.switch({ tab = TAB, key = "rare_fire_you", label = "He sets you on fire", help = "When he holds you for too long. Break free in time and nothing happens.", default = true })
Settings.number({ tab = TAB, key = "rare_fire_after", label = "On fire after", help = "So long he has to hold you.", unit = " s", default = 1.5, min = 0, max = 5, step = 0.5, presets = { 0.5, 1.5, 3 } })
Settings.number({ tab = TAB, key = "rare_fire_for", label = "You burn for", help = "Then it goes out. It also goes out before it kills you.", unit = " s", default = 2.5, min = 0.5, max = 10, step = 0.5, presets = { 1, 2.5, 5 } })

type Wish = { one: any, since: number, at: number, coming: number?, asked: boolean, says: boolean, plenty: boolean }
local wishes: { Wish } = {}
local began, round = 0.0, 0
local next_think = 0.0
local game = 0
local word_at = -math.huge
local ready_to_be: { [any]: boolean } = {} -- turned a moment ago
local lines = 0

local function note(text: string)
    lines += 1
    if lines <= 40 then
        Host.log("rare: " .. text)
    end
end

local function player_ped(): string
    return Game.call("PLAYER::PLAYER_PED_ID", "->h")
end

local function about(): boolean
    local mode = Outbreak.mode
    return cfg.rare and Kinds.gruesome() and Outbreak.phase ~= "off" and mode ~= nil and IN_MODES[mode.name] == true
end

-- How many of this one there are, with those that are on their way.
local function count(one: any): number
    local n = 0
    for _, z in Zombies.list do
        n += if z.rare == one then 1 else 0
    end
    for _, wish in wishes do
        n += if wish.one == one then 1 else 0
    end
    return n
end

local function has_room(one: any): boolean
    return count(one) < cfg["rare_" .. one.key .. "_most"]
end

local function share_of(one: any): number
    return if cfg["rare_" .. one.key] then cfg["rare_" .. one.key .. "_percent"] else 0
end

-- With many bosses only the first of them is worth a word.
local function may_say(): boolean
    if Game.now - word_at < WORD_AGAIN then
        return false
    end
    word_at = Game.now
    return true
end

local function wish_for(one: any, asked: boolean, plenty: boolean?)
    local says = one.boss and not plenty and (asked or may_say())
    if says then
        Notices.say("The ground shakes. Something big is on its way")
        Sounds.at("stomp", player_ped())
    end
    table.insert(wishes, { one = one, since = Game.now, at = Game.now + (if says then WARNED else 0), asked = asked, says = says, plenty = plenty == true })
    note(one.name .. " is on its way")
end

local function become(z: any, one: any, says: boolean)
    if one.boss then
        Zombies.crown(z, cfg.rare_boss_health, false)
        z.extra_air = one.stays
    end
    z.rare = one
    local kind = table.clone(one.kind)
    if one.boss then
        kind.health = 1 -- it has got it from the crown
    end
    Zombies.become_rare(z, kind)
    if says then
        Notices.say(one.name .. " is here. Aim for the head, or keep away from him")
    end
end

local function sees(z: any): boolean
    local x, y, height = Game.position(z.ped)
    local px, py, pz = Game.position(player_ped())
    if x == nil or px == nil then
        return true
    end
    return Game.distance(x, y, height, px, py, pz) < OUT_OF_SIGHT or Game.call("CAMERA::IS_SPHERE_VISIBLE", "v3,f32->b", x, y, height, 1.5) == true
end

local function fits(z: any): boolean
    return z.rare == nil and z.gruesome and not z.evolved and not z.boss and not z.officer and not z.hidden and not z.flees and not Zombies.is_lying(z) and Game.exists(z.ped) and not Game.dead(z.ped) and not Grab.is_holding(z.ped)
end

local function bring(wish: Wish)
    local x, y, height = Spots.near(player_ped(), AWAY, true)
    if x == nil then
        wish.at = Game.now + AGAIN
        return
    end
    wish.coming = Game.now
    local this_game = game
    Zombies.spawn(x, y, height, function(z)
        if this_game ~= game then
            return
        end
        local i = table.find(wishes, wish)
        if z ~= nil and i ~= nil then
            table.remove(wishes, i)
            become(z, wish.one, wish.says)
        else
            wish.coming, wish.at = nil, Game.now + AGAIN
        end
    end, true)
end

local function grant()
    for i = #wishes, 1, -1 do
        local wish = wishes[i]
        if wish.coming ~= nil then
            if Game.now - wish.coming > ARRIVES then
                table.remove(wishes, i)
            end
        elseif Game.now >= wish.at then
            local got = nil
            for z in ready_to_be do
                if got == nil and fits(z) and not sees(z) then
                    got = z
                end
            end
            if got ~= nil then
                ready_to_be[got] = nil
                table.remove(wishes, i)
                become(got, wish.one, wish.says)
            elseif wish.asked or not wish.plenty and (wish.one.boss or Game.now - wish.since > WAITS) then
                bring(wish)
            end
        end
    end
end

Events.on("turned", function(z)
    if not about() or z.rare ~= nil or not z.gruesome then
        return
    end
    ready_to_be[z] = true
    local all, might = 0, {}
    for _, one in List do
        local share = share_of(one)
        local early = if Outbreak.mode.name == "Rounds" then round < one.from_round else Game.now - began < one.after
        if share > 0 and (share >= PLENTY or Outbreak.phase == "active" and not early and #wishes < MOST_WAITING) and has_room(one) and Kinds.installed(one.kind) ~= nil then
            all += share
            table.insert(might, one)
        end
    end
    local dice = math.random() * math.max(100, all)
    for _, one in might do
        dice -= share_of(one)
        if dice < 0 then
            if share_of(one) < PLENTY then
                wish_for(one, false)
            elseif fits(z) then
                ready_to_be[z] = nil
                become(z, one, one.boss and may_say())
            else
                wish_for(one, false, true)
            end
            return
        end
    end
end)

Events.on("round", function(number)
    round = number
    for _, one in List do
        local every = cfg.rare_boss_round
        if one.round ~= nil and every > 0 and number % every == 0 and about() and cfg["rare_" .. one.key] and has_room(one) and Kinds.installed(one.kind) ~= nil then
            wish_for(one, false)
        end
    end
end)

local told = 0

-- Fire ------------------------------------------------------------------------------------------------

type Fire = { ped: string, lit_at: number, health: number?, held_at: number?, looked: number }
local fires: { [any]: Fire } = {}
local you_burn: number? = nil -- since when
local you_wear: string? = nil -- your body then

local function light(ped: string)
    Game.call("FIRE::START_ENTITY_FIRE", "h,f32,i32,i32->", ped, 0.0, 0, 0)
end

-- The flames that somebody wears.
type Worn = { ped: string, off: any, size: number, on: number, handles: { [string]: number }, ends: number? }
local worn: { [string]: Worn } = {}
local flames_fail = false
local in_vain = 0 -- how often the game gave none

local function take_off(ped: string)
    local w = worn[ped]
    if w ~= nil then
        worn[ped] = nil
        for _, handle in w.handles do
            Game.call("GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32,b->", handle, false)
        end
    end
end

local function is_gone(off: any, parts: { number }): boolean
    for _, part in parts do
        if off ~= nil and off[part] then
            return true
        end
    end
    return false
end

-- `off` is what he has lost, as cuts.luau keeps it.
local function wear_flames(ped: string, off: any, on: number)
    if flames_fail or not Game.exists(ped) then
        return
    elseif Game.call("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "u32->b", Host.hash(EFFECTS_IN)) ~= true then
        Game.call("STREAMING::REQUEST_NAMED_PTFX_ASSET", "u32->", Host.hash(EFFECTS_IN))
        return
    end
    if worn[ped] ~= nil and worn[ped].size ~= cfg.rare_flame_size then
        take_off(ped)
    end
    local w = worn[ped] or { ped = ped, off = off, size = cfg.rare_flame_size, on = on, handles = {}, ends = nil }
    worn[ped] = w
    w.off, w.on = off, on
    for i, one in BURNING_BONES do
        local handle = w.handles[one.bone]
        if i > on or is_gone(off, one.gone) then
            if handle ~= nil then
                w.handles[one.bone] = nil
                Game.call("GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32,b->", handle, false)
            end
        elseif handle == nil or Game.call("GRAPHICS::DOES_PARTICLE_FX_LOOPED_EXIST", "i32->b", handle) == false then
            w.handles[one.bone] = nil
            local bone = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash(one.bone))
            if type(bone) == "number" and bone >= 0 then
                Game.call("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", Host.hash(EFFECTS_IN))
                local new = Game.call("GRAPHICS::_START_PTFX_LOOPED_ON_ENTITY_BONE", "u32,h,i32,v3,v3,f32,b,b,b,b,i32->i32", Host.hash(FLAME), ped, bone, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, w.size, false, false, false, false, 0)
                if type(new) == "number" and new > 0 then
                    w.handles[one.bone] = new
                    if told < TRACED then
                        told += 1
                        note(string.format("flames on %s, number %d", one.bone, new))
                    end
                elseif new == nil then
                    flames_fail = true -- the game doesn't know the call, and it is in the log already
                    return
                else
                    in_vain += 1
                    if in_vain >= TRACED then
                        flames_fail = true
                        note("the game gives no flames, so he gets smoke and glow")
                    end
                end
            end
        end
    end
end

local function put_out(ped: string)
    if Game.exists(ped) then
        Game.call("FIRE::STOP_ENTITY_FIRE", "h,b,b->", ped, true, true)
    end
end

local function burning(ped: string): boolean
    return Game.call("FIRE::IS_ENTITY_ON_FIRE", "h->b", ped) == true
end

local function health_of(ped: string): number?
    local health = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    return if type(health) == "number" then health else nil
end

local function put_you_out()
    if you_burn ~= nil then
        you_burn = nil
        put_out(player_ped())
        for ped in table.clone(worn) do
            if ped == you_wear then
                take_off(ped)
            end
        end
        you_wear = nil
    end
end

-- Whoever caught it only by standing beside one of them.
local function spare_the_others(spots: { { number } })
    if #spots == 0 then
        return
    end
    local function spare(ped: string)
        if not Game.exists(ped) or not burning(ped) then
            return
        end
        local px, py, pz = Game.position(ped)
        for _, spot in spots do
            if px ~= nil and Game.distance(spot[1], spot[2], spot[3], px, py, pz) < BESIDE then
                put_out(ped)
                return
            end
        end
    end
    local meant = {}
    for _, other in Zombies.list do
        if other.rare ~= nil and other.rare.burns then
            meant[other.ped] = true
        else
            spare(other.ped)
        end
    end
    for _, ped in Zombies.people() do
        if not meant[ped] then
            spare(ped)
        end
    end
    if you_burn == nil then
        spare(player_ped())
    end
end

-- So long he has to hold you. In infection combat he lets go sooner by himself, so there it is half of that.
local function holds_for(): number
    local brief = (Grab :: any).is_brief
    if brief ~= nil and brief() then
        return math.min(cfg.rare_fire_after, (cfg.inf_hold or 1) / 2)
    end
    return cfg.rare_fire_after
end

-- Gives where it is, if it burns.
local function tend(z: any, flames: boolean, number: number): { number }?
    local fire = fires[z]
    if fire == nil or fire.ped ~= z.ped then
        if fire ~= nil then
            take_off(fire.ped)
            Shield.fireproof[fire.ped] = nil
        end
        fire = { ped = z.ped, lit_at = -math.huge, health = nil, held_at = nil, looked = 0 }
        fires[z] = fire
    end
    local f = fire :: Fire
    local proof = if cfg.rare_fire == OWN then nil else true
    if Shield.fireproof[z.ped] ~= proof then
        Shield.fireproof[z.ped] = proof
        Shield.set_again(z)
    end
    if cfg.rare_fire == FLAMES and flames then
        wear_flames(z.ped, z.off_parts, if number <= IN_FULL then #BURNING_BONES else FEWER)
    else
        take_off(z.ped)
    end
    flames = flames and cfg.rare_fire == OWN
    local on = burning(z.ped)
    if not flames then
        if on then
            put_out(z.ped)
        end
    elseif not on and Game.now - f.lit_at > ALIGHT_AGAIN then
        f.lit_at = Game.now
        light(z.ped)
        if told < TRACED then
            told += 1
            note(string.format("the burnt one is lit, health %s", tostring(health_of(z.ped))))
        end
    end
    -- What the fire takes from him he gets back. What you do to him counts.
    local health = health_of(z.ped)
    if health ~= nil and f.health ~= nil and health < f.health and on and not Hits.lately(z, HURT_LATELY) then
        Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", z.ped, f.health, Game.NOBODY, false, false)
        if told < TRACED then
            told += 1
            note(string.format("the fire took %d health from the burnt one", f.health - health))
        end
    else
        f.health = health
    end
    -- You
    local _, by = Grab.on_you()
    if by ~= z.ped or not cfg.rare_fire_you or cfg.rare_fire == OFF or Rules.values.harmless then
        f.held_at = nil
    else
        f.held_at = f.held_at or Game.now
        if you_burn == nil and Game.now - (f.held_at :: number) >= holds_for() then
            you_burn = Game.now
            f.held_at = Game.now + cfg.rare_fire_for -- a second time only after that
            you_wear = player_ped()
            light(player_ped())
            if cfg.rare_fire == FLAMES then
                wear_flames(player_ped(), nil, #BURNING_BONES)
            end
            Notices.warn("You are on fire! Get away from him")
        end
    end
    local x, y, height = Game.position(z.ped)
    return if on and x ~= nil then { x, y, height } else nil
end

local function tend_you()
    if you_burn == nil then
        return
    end
    local ped = player_ped()
    local now, full = health_of(ped), Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped)
    local low = now ~= nil and type(full) == "number" and now < full * HOT
    if Game.now - you_burn >= cfg.rare_fire_for or low or Game.dead(ped) then
        put_you_out()
    end
end

local function smoulder(z: any)
    local x, y, height = Game.position(z.ped)
    if x == nil then
        return
    end
    Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x, y, height + 0.2, 255, 110, 20, 4.0, 5.0 + 2.0 * math.sin(Game.now * 11))
    local bare = cfg.rare_fire == FLAMES and (worn[z.ped] == nil or next(worn[z.ped].handles) == nil) -- then the puffs have to do it
    if cfg.rare_fire ~= OWN and math.random() < (if bare then 0.3 else 0.12) then
        Puffs.add({ x = x + (math.random() - 0.5) * 0.5, y = y + (math.random() - 0.5) * 0.5, z = height + math.random() * 0.8, vz = 0.7, life = 1.0, size = 0.35, thick = 0.6, color = if math.random() < (if bare then 0.2 else 0.5) then Look.SMOKE else Look.FLAME })
    end
end

local watch_flames: () -> ()
Events.on("tick", function()
    tend_you()
    if Outbreak.phase == "off" then
        return
    end
    local thinks = Game.now >= next_think
    if thinks then
        watch_flames()
        next_think = Game.now + THINK_EVERY
        if about() or #wishes > 0 then
            grant()
        end
    end
    local spots, lit = {}, 0
    for _, z in Zombies.list do
        if thinks and z.rare ~= nil and z.own_body and Shield.apart[z.ped] == nil then
            Shield.apart[z.ped] = true
        end
        if z.rare ~= nil and z.rare.burns and z.own_body and Game.exists(z.ped) and not Game.dead(z.ped) then
            lit += 1
            if thinks then
                table.insert(spots, tend(z, lit <= MOST_FLAMES, lit))
            end
            if cfg.rare_fire ~= OFF and lit <= MOST_FLAMES then
                smoulder(z)
            end
        end
    end
    spare_the_others(spots)
end)

local function gone(z: any)
    ready_to_be[z] = nil
    Shield.apart[z.ped] = nil
    local fire = fires[z]
    if fire ~= nil then
        fires[z] = nil
        Shield.fireproof[fire.ped] = nil
        put_out(fire.ped)
        if worn[fire.ped] ~= nil then
            worn[fire.ped].ends = Game.now + BURNS_ON
        end
    end
end
Events.on("died", gone)
Events.on("removed", gone)

function watch_flames()
    for ped, w in table.clone(worn) do
        if not Game.exists(ped) or (w.ends ~= nil and Game.now >= w.ends) then
            take_off(ped)
        elseif w.ends ~= nil then
            wear_flames(ped, w.off, w.on) -- a limb can still come off him
        end
    end
end

Events.on("starting", function() -- before the first ones turn
    game += 1
    began, round, lines, told, word_at = Game.now, 0, 0, 0, -math.huge
    flames_fail, in_vain = false, 0
end)
Events.on("ended", function()
    game += 1
    put_you_out()
    for z in table.clone(fires) do
        gone(z)
    end
    for ped in table.clone(worn) do
        take_off(ped)
    end
    table.clear(Shield.fireproof)
    table.clear(Shield.apart)
    table.clear(wishes)
    table.clear(ready_to_be)
end)
Host.on_unload(function()
    put_you_out()
    for ped in table.clone(worn) do
        take_off(ped)
    end
end)

-- To look at them -----------------------------------------------------------------------------------------

local function testing(): boolean
    return Outbreak.phase == "off" or (Outbreak.mode ~= nil and Outbreak.mode.name == "Testing")
end

-- Those that were put in front of you while another game runs. In the Testing mode the mode itself keeps them.
local placed: { [any]: number } = {} -- when it was told to stand still

local function put_there(which: { any })
    local ped = player_ped()
    local x, y, height = Game.position(ped)
    if x == nil then
        return
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0.0
    local fx, fy = -math.sin(heading), math.cos(heading)
    local this_game = game
    for i, one in which do
        local side = (i - (#which + 1) / 2) * BESIDE_YOU
        local ahead = if #which > 1 then ALL_AHEAD else AHEAD
        local sx, sy = x + fx * ahead + fy * side, y + fy * ahead - fx * side
        local ground = Spots.under(sx, sy, height + 1.5)
        Zombies.spawn(sx, sy, if ground ~= nil and math.abs(ground - height) < 4 then ground + 1 else height, function(z)
            if z == nil then
                return
            elseif this_game ~= game or Outbreak.phase == "off" then
                Zombies.remove(z)
                return
            end
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", z.ped, math.atan2(-(x - sx), y - sy))
            placed[z] = -math.huge
            become(z, one, false)
        end, true)
    end
end

local function keep_still()
    for z, at in placed do
        if table.find(Zombies.list, z) == nil then
            placed[z] = nil
        elseif cfg.rare_still and Game.now - at > HOLD_AGAIN then
            placed[z] = Game.now
            Zombies.hold(z, HOLD_AGAIN * 2)
        elseif not cfg.rare_still and at > 0 then
            placed[z] = -math.huge
            z.still_until = math.min(z.still_until, Game.now)
        end
    end
end
Events.on("tick", keep_still)
Events.on("ended", function()
    table.clear(placed)
end)

-- In front of you. With no game running the Testing mode does it: there nothing else goes on, and nobody can hurt you.
function show(which: { any })
    local there, these, missing = {}, {}, {}
    for _, one in which do
        if Kinds.installed(one.kind) ~= nil then
            local kind = table.clone(one.kind)
            kind.gruesome = true
            kind.room = if #which > 1 then ROOM else nil
            kind.become = function(z: any)
                become(z, one, false)
            end
            table.insert(there, one)
            table.insert(these, kind)
        else
            table.insert(missing, one.name)
        end
    end
    if #missing > 0 then
        Notices.say(table.concat(missing, ", ") .. (if #missing == 1 then " is" else " are") .. " not in the game. Run the characters setup")
    end
    if #these > 0 and testing() then
        Outbreak.show_these(these)
    elseif #these > 0 then
        put_there(there)
    end
end

local function picked(): any
    for _, one in List do
        if one.label == cfg.rare_pick then
            return one
        end
    end
    return List[1]
end

local names = {}
for _, one in List do
    table.insert(names, one.label)
end
Settings.choice({ tab = TAB, key = "rare_pick", label = "Which one", help = "For the two lines below.", default = names[1], options = names })
Settings.action({
    tab = TAB,
    key = "rare_put",
    label = "Put it in front of me",
    help = "It stands still, for a good look. No game has to be running.",
    closes = true,
    run = function()
        show({ picked() })
    end,
})
Settings.action({
    tab = TAB,
    key = "rare_now",
    label = "Bring that one now",
    help = "While a game is running: it comes from out of your sight, and fights.",
    closes = true,
    run = function()
        local one = picked()
        if testing() then
            show({ one })
        elseif Kinds.installed(one.kind) == nil then
            Notices.say(one.label .. " is not in the game. Run the characters setup")
        else
            wish_for(one, true)
        end
    end,
})
Settings.switch({ tab = TAB, key = "rare_still", label = "Keep them still", help = "Those that you put in front of you. Off lets them loose.", default = true })
for from, to in { rare_still = "test_freeze", test_freeze = "rare_still" } do -- the Testing mode has the same switch
    Settings.on_change(from, function(on)
        if cfg[to] ~= on then
            Settings.set(to, on)
        end
    end)
end
Settings.action({
    tab = TAB,
    key = "rare_away",
    label = "Take them away",
    help = "Those that you put in front of you. A game that is running goes on.",
    closes = true,
    run = function()
        for z in table.clone(placed) do
            Zombies.remove(z)
        end
        table.clear(placed)
        if Outbreak.phase ~= "off" and testing() then
            Outbreak.finish("All gone")
        end
    end,
})

-- How thick the parts of these are, for where a shot hit.
for _, one in List do
    Bodies.wider(one.kind.model, one.thick)
end

return true
end

parts["addons/cuts"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: arms, legs and heads come off the rare zombies of rare.luau, and some of them are blown in half.
--
-- The game's own way to take a limb off knows only its own people. The models of these are cut already, with both ends closed,
-- and the plugin (plugins/gto-bodies.asi, source in native/gto-cuts.c) hides what is off, in every frame. What comes off flies
-- away as with the others: core/fallen.luau. The plugin takes a limb off whomever it is told, so only these are ever named.
--
-- How many shots it takes, what a lost leg does and how long things lie there is set with the limbs of the others.

local Bleeds = require("@/core/joined")("core/bleeds")
local Bodies = require("@/core/joined")("core/body_parts")
local Events = require("@/core/joined_base")("core/events")
local Fallen = require("@/core/joined")("core/fallen")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Zombies = require("@/core/zombies")

local TELL, SAYS = "gto.cuts", "gto.cuts.says"
local TAB = "Rare"
local HEAD, UPPER, LOWER = 1, 15, 16 -- the plugin's numbers; arms and legs are those of core/body_parts.luau
local FULL = 100000
local ANSWERS_WITHIN = 5.0 -- seconds
local LATELY = 0.7 -- seconds between a hit and the death it brings
local HEAVY = 2 -- what a shotgun counts for
local DOWN_MS, DOWN_AGAIN = 3000, 2.5
local FEW = 0.35 -- of its health: with less than that a shotgun can tear one in half
local LOGGED = 60

Settings.switch({ tab = TAB, key = "rare_limbs", label = "Their limbs come off", help = "Arms, legs and heads. Needs Blood on Gory.", default = true })
Settings.number({ tab = TAB, key = "rare_head", label = "Heads come off", help = "Chance when a shot in the head kills one. A shotgun or a sniper rifle always does it.", unit = "%", default = 50, min = 0, max = 100, step = 5, presets = { 0, 25, 50, 100 } })
Settings.number({ tab = TAB, key = "rare_halves", label = "Blown in half", help = "Chance for the torn-up one and Bloodthirsty, by an explosion or a shotgun in the body.", unit = "%", default = 60, min = 0, max = 100, step = 5, presets = { 0, 30, 60, 100 } })

local cfg = Rules.values

type Body = { ped: string, shots: { [string]: number }, off: { [number]: boolean }, count: number, body_at: number, head_at: number, down_until: number?, again_at: number, dx: number, dy: number }
type Asked = { z: any, hex: string, part: number, at: number, dx: number, dy: number, gone: number?, theirs: boolean? }
local bodies: { [any]: Body } = {}
local waiting: { Asked } = {}
local ready, asked = false, false
local lines, taken = 0, 0

local function note(text: string)
    lines += 1
    if lines <= LOGGED then
        Host.log("cuts: " .. text)
    end
end

local function in_hex(ped: string): string
    return (string.gsub(ped, ".", function(c)
        return string.format("%02x", string.byte(c))
    end))
end

local function player_ped(): string
    return Game.call("PLAYER::PLAYER_PED_ID", "->h")
end

local function body_of(z: any): Body
    local b = bodies[z]
    if b == nil or b.ped ~= z.ped then
        b = { ped = z.ped, shots = {}, off = {}, count = 0, body_at = -math.huge, head_at = -math.huge, down_until = nil, again_at = 0.0, dx = 0.0, dy = 0.0 }
        bodies[z] = b
        z.off_parts = b.off -- also for rare.luau
    end
    return b :: Body
end

-- Whether anything may come off this one now. A dead one too, as long as it lies there.
local function may(z: any): boolean
    return ready and Bodies.has_cuts(z) and cfg.blood == "Gory" and Game.exists(z.ped)
end

-- A boss keeps everything until he is nearly done.
local function gives(z: any): boolean
    if not may(z) then
        return false
    end
    local whole = z.rare.whole
    return (whole == nil or Game.dead(z.ped) or Zombies.health_left(z) <= whole)
end

local function is_off(b: Body, part: number): boolean
    if b.off[part] then
        return true
    elseif part == HEAD or part == 4 or part == 5 or part == 7 or part == 8 then
        return b.off[UPPER] == true or (part == 4 or part == 7) and b.off[part + 1] == true
    elseif part == UPPER or part == LOWER then
        return b.off[UPPER] == true or b.off[LOWER] == true
    end
    return b.off[LOWER] == true or (part == 10 or part == 13) and b.off[part + 1] == true
end

local function away_from_you(z: any): (number, number)
    local x, y = Game.position(z.ped)
    local px, py = Game.position(player_ped())
    if x == nil or px == nil then
        return 1, 0
    end
    local far = math.max(0.1, math.sqrt((x - px) ^ 2 + (y - py) ^ 2))
    return (x - px) / far, (y - py) / far
end

local function take(z: any, part: number, dx: number?, dy: number?, theirs: boolean?)
    local b = body_of(z)
    if is_off(b, part) then
        return
    end
    local gone = nil
    if (part == 5 or part == 8 or part == 11 or part == 14) and b.off[part - 1] then
        gone = part - 1
    end
    local ax, ay = away_from_you(z)
    local missing = {}
    for off in b.off do
        table.insert(missing, off)
    end
    z.cut_off = missing -- what the half that flies doesn't have either
    b.off[part] = true
    table.insert(waiting, { z = z, hex = in_hex(z.ped), part = part, at = Game.now, dx = dx or ax, dy = dy or ay, gone = gone, theirs = theirs })
    Host.tell_plugin(TELL, string.format("off %s %d", in_hex(z.ped), part))
end

local function finish(z: any)
    if Game.exists(z.ped) and not Game.dead(z.ped) then
        Hits.bonus(z, FULL, player_ped())
    end
end

local function came_off(a: Asked)
    local z = a.z
    taken += 1
    if not Game.exists(z.ped) then
        return
    end
    if not a.theirs then
        Events.fire("gore", z, string.format("c %d %d %d", a.part, a.dx * 100, a.dy * 100))
    end
    Fallen.fall(z, a.part, a.dx, a.dy, a.gone)
    Fallen.paint(z.ped, a.part)
    local spot = Bodies.bone(z.ped, if a.part == HEAD then "SKEL_Neck0" elseif a.part >= UPPER then "SKEL_Spine1" else Bodies.cut_at(a.part))
    if spot ~= nil and Bleeds.ready() then
        Bleeds.at(Bleeds.FLESH, spot.x, spot.y, spot.z, 0.3, math.atan2(a.dy, a.dx), if a.part >= UPPER then 0.9 else 0.45)
    end
    if a.part == HEAD or a.part == UPPER or a.part == LOWER then
        z.headless = z.headless or a.part ~= LOWER
        Grab.break_hold(z.ped, true)
        if not a.theirs then
            finish(z)
        end
        return
    end
    local b = body_of(z)
    b.count += 1
    if a.part >= 9 and not Game.dead(z.ped) then
        if z.boss or cfg.limb_leg == "Kills it" then
            if not a.theirs then
                finish(z)
            end
        else
            z.lame = true
            Zombies.stagger(z, true)
            b.down_until, b.again_at = b.down_until or Game.now + (if not a.theirs then cfg.limb_lasts elseif z.remote then 100000 else cfg.limb_lasts + 6), 0.0
        end
    end
end

Host.on_plugin(SAYS, function(text: string)
    local fits = string.match(text, "^ready (%d)$")
    if fits ~= nil then
        ready = fits == "1"
        Host.log("cuts: " .. (if ready then "the rare zombies can lose limbs" else "nothing comes off the rare zombies in this game"))
        return
    elseif text == "fault" then
        ready = false
        table.clear(waiting)
        Host.log("cuts: the plugin has stopped, nothing more comes off")
        return
    end
    local what, hex, rest = string.match(text, "^(%a+) (%x+) (.+)$")
    if what == "shares" then
        note("part " .. rest .. ": its helper bone has no place of its own in this game, a ring of skin may stay")
        return
    elseif what ~= "off" and what ~= "no" then
        return
    end
    local part = if what == "off" then tonumber(string.match(rest, "^(%d+)")) else nil
    for i, a in waiting do
        if a.hex == hex and (what == "no" or a.part == part) then
            table.remove(waiting, i)
            if what == "off" then
                note(string.format("part %s is off a %s", rest, a.z.rare.name))
                came_off(a)
            else
                note(string.format("part %d stays on: %s", a.part, rest))
                body_of(a.z).off[a.part] = nil
            end
            return
        end
    end
end)

-- What a friend did to it, in a co-op game.
Events.on("gore_from", function(z, word)
    local part, dx, dy = string.match(word, "^c (%d+) (%-?%d+) (%-?%d+)$")
    if part ~= nil and may(z) then
        take(z, tonumber(part) :: number, (tonumber(dx) :: number) / 100, (tonumber(dy) :: number) / 100, true)
    end
end)

local function in_two(z: any, dx: number?, dy: number?): boolean
    if not z.rare.halves or math.random() * 100 >= cfg.rare_halves then
        return false
    end
    take(z, if math.random() < 0.5 then UPPER else LOWER, dx, dy)
    return true
end

Events.on("struck", function(z, head)
    if gives(z) then
        Bleeds.ask("cuts")
        Fallen.prepare(z, "arm")
        if head then
            body_of(z).head_at = Game.now
        end
    end
end)

Events.on("landed", function(z, hits, head)
    if not may(z) then
        return
    end
    local b, weight = body_of(z), Bodies.shot_weight()
    if head then
        b.head_at = Game.now
        return
    end
    if not gives(z) then
        return
    end
    local counted = {}
    for _, hit in hits do
        local limb = hit.limb
        if limb == nil then
            if weight >= HEAVY and not counted.body then
                counted.body = true
                b.body_at = Game.now
                if Zombies.health_left(z) < FEW and in_two(z) then
                    return
                end
            end
        elseif not counted[limb.name] and b.count < cfg.limb_most and not (limb.leg and cfg.limb_leg == "Never comes off") then
            counted[limb.name] = true
            b.shots[limb.name] = (b.shots[limb.name] or 0) + weight
            local part = limb.first + (if hit.piece == 1 then 2 else 1)
            local have = b.shots[limb.name]
            for _, other in if cfg.limb_any then Bodies.LIMBS else {} do
                have += if other ~= limb then (b.shots[other.name] or 0) / 2 else 0
            end
            if have >= cfg.limb_shots * (z.rare.tough or 1) and not is_off(b, part) then
                b.shots[limb.name] = 0
                take(z, part)
            end
        end
    end
end)

local ARMS, LEGS = { 4, 5, 7, 8 }, { 10, 11, 13, 14 }
local function one_of(b: Body, parts: { number }): number?
    local left = {}
    for _, part in parts do
        if not is_off(b, part) then
            table.insert(left, part)
        end
    end
    return if #left > 0 then left[math.random(#left)] else nil
end

Events.on("blow", function(z, blow)
    if not may(z) then
        return
    end
    local b = body_of(z)
    b.dx, b.dy = blow.dx or 0, blow.dy or 0
    local dead = Game.dead(z.ped)
    if blow.how == "blast" then
        b.body_at = Game.now
        if not cfg.limb_blasts or not gives(z) or in_two(z, blow.dx, blow.dy) then
            return
        end
        for _ = 1, math.random(1, 2) do
            local part = one_of(b, if math.random() < 0.5 then ARMS else LEGS)
            if part ~= nil and b.count < cfg.limb_most then
                take(z, part, blow.dx, blow.dy)
            end
        end
        if dead and math.random() < 0.3 then
            take(z, HEAD, blow.dx, blow.dy)
        end
    elseif not gives(z) then
        return
    elseif blow.how == "car" then
        local part = one_of(b, LEGS)
        if cfg.limb_cars and part ~= nil and b.count < cfg.limb_most then
            take(z, part, blow.dx, blow.dy)
        end
    elseif blow.how == "blade" and cfg.limb_blades then
        if blow.neck ~= nil and not z.boss and math.random() * 100 < (if blow.neck == "chops" then cfg.limb_behead else cfg.limb_behead_knife) then
            take(z, HEAD)
        elseif blow.heavy then
            b.shots.blade = (b.shots.blade or 0) + 1
            local part = one_of(b, ARMS)
            if b.shots.blade >= cfg.limb_shots * (z.rare.tough or 1) and part ~= nil and b.count < cfg.limb_most then
                b.shots.blade = 0
                take(z, part)
            end
        end
    end
end)

Events.on("killed", function(z, kill)
    if not may(z) then
        return
    end
    local b = body_of(z)
    if kill.headshot or Game.now - b.head_at < LATELY then
        if Bodies.shot_weight() >= HEAVY or math.random() * 100 < cfg.rare_head then
            take(z, HEAD)
        end
    elseif Game.now - b.body_at < LATELY then
        in_two(z, if b.dx ~= 0 then b.dx else nil, if b.dx ~= 0 then b.dy else nil)
    end
end)

Events.on("tick", function()
    if not asked and cfg.rare_limbs and Game.exists(player_ped()) then
        asked = true
        Host.tell_plugin(TELL, "hello")
    end
    for i = #waiting, 1, -1 do
        if Game.now - waiting[i].at > ANSWERS_WITHIN then
            table.remove(waiting, i)
            note("the plugin does not answer")
        end
    end
    for z, b in bodies do
        if b.down_until ~= nil and Game.exists(z.ped) and not Game.dead(z.ped) then
            if Game.now >= b.down_until then
                b.down_until = nil
                finish(z)
            elseif Game.now >= b.again_at then
                b.again_at = Game.now + DOWN_AGAIN
                Game.knock_over(z.ped, DOWN_MS)
            end
        end
    end
end)

-- A body that was let go of can still be drawn, so the plugin forgets it by itself.
Events.on("removed", function(z)
    bodies[z] = nil
end)
Events.on("ended", function()
    if taken > 0 then
        Host.log(string.format("cuts: %d came off", taken))
    end
    Bleeds.let_go("cuts")
    table.clear(bodies)
    table.clear(waiting)
    lines, taken = 0, 0
end)

-- For testers.
local ORDER = { 4, 10, 8, 14, HEAD }
local HALVES = { UPPER, LOWER }
local function nearest(can: (any) -> boolean): any
    local x, y, height = Game.position(player_ped())
    local best, near = nil, math.huge
    for _, z in Zombies.list do
        local zx, zy, zz = nil, 0.0, 0.0
        if may(z) and can(z) then
            zx, zy, zz = Game.position(z.ped)
        end
        local far = if x ~= nil and zx ~= nil then Game.distance(x, y, height, zx, zy, zz) else math.huge
        if far < near then
            best, near = z, far
        end
    end
    if best == nil then
        Notices.say(if cfg.blood ~= "Gory" then "Set Blood to Gory first" elseif not cfg.rare_limbs then 'Switch "Their limbs come off" on first' elseif not ready then "Limbs can't come off in this game version. See vise.log" else "No rare zombie near that can lose it")
    end
    return best
end
Settings.action({
    tab = TAB,
    key = "rare_cut_now",
    label = "Take a limb off one",
    help = "For trying it out. The nearest rare zombie: left forearm, left shin, right arm, right leg, head.",
    run = function()
        local z = nearest(function(z)
            return not is_off(body_of(z), HEAD)
        end)
        for _, part in if z ~= nil then ORDER else {} do
            if not is_off(body_of(z), part) then
                take(z, part)
                return
            end
        end
    end,
})
Settings.action({
    tab = TAB,
    key = "rare_half_now",
    label = "Blow one in half",
    help = "For trying it out. The nearest torn-up one or Bloodthirsty.",
    run = function()
        local z = nearest(function(z)
            return z.rare.halves == true and not is_off(body_of(z), UPPER)
        end)
        if z ~= nil then
            take(z, HALVES[math.random(2)])
        end
    end,
})

return true
end

parts["core/pounding"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Zombies at a board: they walk up to it, beat on it with their fists, and it gives a little more with every blow. Also what
-- shows how much each board still has. For Safehouse, Holdout and the missions, which say who is at which board.
--
-- A board is any table with x, y, z, `holds` (seconds against one zombie) and, when it is made of planks, `planks`.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Settings = require("@/core/joined_base")("core/settings")
local Stage = require("@/core/joined_base")("ui/stage")
local Zombies = require("@/core/zombies")

local _doors = require("@/core/joined_rare")("core/doors")

local STANDS = 0.75 -- metres from the board, as seen from above
local NEAR = 1.05 -- from here on it stays where it is
local TRIES_FOR = 3.0 -- seconds to get there. Whoever is in the way of the others, they beat on it from where they are
local WALKS_EVERY, STANDS_EVERY = 1.2, 3.0 -- seconds between two times it is told
local KEEPS, FORGETS = 0.8, 1.5 -- seconds without a word from the mode: it may plan for itself again, and is no longer at it
local EVERY = 1.3 -- seconds between two blows of one zombie, more or less
local WINDS_UP, STAYS = 0.45, 0.25 -- seconds from the raised fist to the blow, and with the fist on the wood
local BOTH = 0.3 -- of all blows are with both fists
local RIGHT_ARM, LEFT_ARM = 4, 3 -- as the game counts them
local MOVES = "gameplay@melee@unarmed@arcade@zombie@standard@attack" -- the game's own, for a whole body that strikes
local STRIKES = { -- the clip, how long it is, and when its blow lands, in seconds
    { "att_d1_medium_v1", 2.5, 0.9 },
    { "att_d1_light_v1", 2.5, 0.9 },
    { "att_d2_light_v2", 1.833, 0.7 },
    { "att_d2_medium_v2", 1.833, 0.7 },
    { "att_d1_heavy_v1", 2.667, 1.0 },
}
local ENOUGH = 0.8 -- of a clip, after which the next one may begin
local ASK_EVERY = 1.0 -- seconds, until the game has the clips
local SEEN_WITHIN = 45.0 -- metres from you, for its arms and the dust
local GIVES, GIVES_FOR = 0.045, 0.11 -- metres a plank is knocked back, and seconds
local HEARD_EVERY = 0.12 -- seconds between two thuds
local SHOWS_WITHIN = 12.0 -- metres from you
local OVER = 1.0 -- metres above the middle
local HIT_FOR = 4.0 -- seconds after a blow in which a board counts as beaten on

local CLOSE_BY, WHEN_HIT, OFF = "Close by", "When hit", "Off"
local WHOLE_BODY, ARMS = "Body", "Arms"

Settings.switch({ tab = "Holdout", key = "board_beat", everyday = true, label = "Blows at boards", help = "Zombies come up and beat on them. In Safehouse and missions too.", default = true })
Settings.choice({ tab = "Holdout", key = "board_moves", label = "They hit with", help = "The game's own zombie attacks, or only their arms.", default = WHOLE_BODY, options = { WHOLE_BODY, ARMS } })
Settings.choice({ tab = "Holdout", key = "board_bar", everyday = true, label = "Board health", help = "In percent, above each board.", default = CLOSE_BY, options = { CLOSE_BY, WHEN_HIT, OFF } })

local cfg = Settings.values
local kit = Host.screens

type Work = {
    board: any,
    came: number, -- since when it is at this board
    told: number, -- when the mode last said so
    due: number, -- what its next blow does
    walk: number,
    stand: number,
    next: number,
    lands: number?,
    landed: boolean,
    left: boolean,
    both: boolean,
    clip: { any }?, -- the one of STRIKES it is doing
}

local at_it: { [any]: Work } = {}
local loose: { { plank: any, till: number } } = {} -- planks that were knocked back a moment ago
local shown: { any } = {}
local full_ones: { [any]: number } = {}
local shown_till, heard_at, blows = 0.0, 0.0, 0
local ready: boolean? = false -- whether the clips are there; nil when this game has none
local ask_at = 0.0

local Pounding = {}

function Pounding.on(): boolean
    return cfg.board_beat == true
end

-- Holdout keeps what stands in the world apart from what is saved, in `up`.
local function a_plank(board: any): any
    local there = {}
    for _, plank in (board.up or board).planks or {} do
        if plank.object ~= nil and plank.object.handle ~= nil then
            table.insert(there, plank)
        end
    end
    return if #there > 0 then there[math.random(#there)] else nil
end

local function handle_of(board: any): string?
    local plank, object = a_plank(board), (board.up or board).object
    local handle = if plank ~= nil then plank.object.handle elseif object ~= nil then object.handle else nil
    return if handle ~= nil and Game.exists(handle) then handle else nil
end

-- With every thought, for each zombie that a board stops. `harm` is what it does to the board in this time.
function Pounding.at(z: any, board: any, harm: number, x: number, y: number)
    local one = at_it[z]
    if one == nil or one.board ~= board then
        one = { board = board, came = Game.now, told = 0, due = 0, walk = 0, stand = 0, next = Game.now + 0.2 + math.random() * 0.8, lands = nil, landed = false, left = math.random() < 0.5, both = false }
        at_it[z] = one
    end
    one.told = Game.now
    z.still_until = math.max(z.still_until, Game.now + KEEPS) -- it goes nowhere else
    local dx, dy = board.x - x, board.y - y
    local far = math.sqrt(dx * dx + dy * dy)
    if far > NEAR + 0.5 and one.stand > 0 and one.lands == nil and Game.now - one.came > 2 * TRIES_FOR then
        one.came = Game.now -- it was pushed away, or its own blows took it there
    end
    if far > NEAR and Game.now - one.came < TRIES_FOR then
        local to = handle_of(board)
        if to ~= nil then
            if Game.now >= one.walk then
                one.walk, one.stand = Game.now + WALKS_EVERY, 0
                if board.tin then
                    Game.call("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", z.ped, board.x - dx / far * STANDS, board.y - dy / far * STANDS, board.z, 1.0, Game.NOBODY, false, 0, 0.0)
                else
                    Game.call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", z.ped, to, -1, STANDS, 1.0)
                end
            end
            return
        end
    end
    if Game.now >= one.stand and one.clip == nil then
        one.stand = Game.now + STANDS_EVERY
        Game.call("TASK::TASK_STAND_STILL", "h,i32->", z.ped, math.floor((STANDS_EVERY + KEEPS) * 1000))
    end
    if far > 0.2 then
        local should = math.atan2(-dx, dy)
        local is = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", z.ped) or 0.0
        if math.cos(should - is) < 0.94 then
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", z.ped, should)
        end
    end
    one.due += harm
end

local function lands(one: Work, x: number, y: number, seen: boolean)
    local board = one.board
    one.landed = true
    blows += 1
    board.holds -= one.due
    board.hit_at = Game.now
    one.due = 0
    if Game.now >= heard_at then
        heard_at = Game.now + HEARD_EVERY
        Host.play_at("@/assets/sounds/thud.wav", board.x, board.y, board.z, 5, 40, (0.55 + 0.3 * math.random()) * cfg.sound_volume / 100)
    end
    if not seen then
        return
    end
    Puffs.add({ x = board.x, y = board.y, z = board.z + 0.1 + 0.4 * math.random(), size = 0.45, thick = 0.5, color = Look.DUST })
    local plank = a_plank(board)
    if plank ~= nil and Game.exists(plank.object.handle) then
        local dx, dy = board.x - x, board.y - y
        local far = math.max(math.sqrt(dx * dx + dy * dy), 0.01)
        Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", plank.object.handle, plank.x + dx / far * GIVES, plank.y + dy / far * GIVES, plank.z, false, false, false, 0.0)
        table.insert(loose, { plank = plank, till = Game.now + GIVES_FOR })
    end
    if blows == 1 then
        Host.log(string.format("boards: the first blow lands, from %.2f m, %.1f of the board left", math.sqrt((board.x - x) ^ 2 + (board.y - y) ^ 2), board.holds))
    end
end

-- Has it strike with its whole body, when the game has the clips. False when its arms have to do.
local function strikes(z: any, one: Work): boolean
    if cfg.board_moves ~= WHOLE_BODY or ready == nil then
        return false
    elseif not ready then
        if Game.now >= ask_at then
            ask_at = Game.now + ASK_EVERY
            ready = Host.clips_ready(MOVES)
            Host.log("boards: the game's own attacks " .. (if ready == nil then "are not there, so it is arms only" elseif ready then "are there" else "are loading"))
        end
        if not ready then
            return false
        end
    end
    local clip = STRIKES[math.random(#STRIKES)]
    local ok, status = Host.play_clip(z.ped, MOVES, clip[1], 0.2, 0.25)
    if not ok then
        ready = nil
        Host.log("boards: an attack did not play, so it is arms only: " .. tostring(status))
        return false
    end
    one.clip = clip
    return true
end

-- The fist goes up beside its head and comes down on the wood. The game forgets an arm's goal every frame.
local function swing(z: any, one: Work, x: number, y: number, height: number)
    local dx, dy = one.board.x - x, one.board.y - y
    local far = math.max(math.sqrt(dx * dx + dy * dy), 0.01)
    dx /= far
    dy /= far
    local up = Game.now < (one.lands :: number) - 0.15
    local ahead, high = if up then 0.3 else math.min(far, 0.8), if up then 0.85 else 0.35
    for _, arm in { LEFT_ARM, RIGHT_ARM } do
        if one.both or (arm == LEFT_ARM) == one.left then
            local side = if arm == LEFT_ARM then 0.2 else -0.2
            Game.call("PED::SET_IK_TARGET", "h,i32,h,i32,v3,i32,i32,i32->", z.ped, arm, Game.NOBODY, -1, x + dx * ahead - dy * side, y + dy * ahead + dx * side, height + high, 0, if up then 200 else 90, 200)
        end
    end
end

Events.on("tick", function()
    for i = #loose, 1, -1 do
        local one = loose[i]
        if Game.now >= one.till then
            table.remove(loose, i)
            local plank = one.plank
            if plank.object ~= nil and plank.object.handle ~= nil and Game.exists(plank.object.handle) then
                Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", plank.object.handle, plank.x, plank.y, plank.z, false, false, false, 0.0)
            end
        end
    end
    if next(at_it) == nil then
        return
    end
    local px, py = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    for z, one in at_it do
        if Game.now - one.told > FORGETS or one.board.holds <= 0 or not Game.exists(z.ped) or Game.dead(z.ped) then
            at_it[z] = nil
            continue
        end
        if one.stand <= 0 then
            continue -- still on its way
        end
        if one.lands == nil then
            if Game.now < one.next or Grab.is_holding(z.ped) or Game.call("PED::IS_PED_RAGDOLL", "h->b", z.ped) == true then
                continue
            end
            one.landed, one.left, one.both = false, not one.left, math.random() < BOTH
            one.lands = Game.now + (if strikes(z, one) then (one.clip :: any)[3] else WINDS_UP)
        end
        local x, y, height = Game.position(z.ped)
        if x == nil then
            continue
        end
        local seen = px ~= nil and Game.distance(x, y, 0, px, py, 0) < SEEN_WITHIN
        if seen and one.clip == nil then
            swing(z, one, x, y, height)
        end
        if not one.landed and Game.now >= (one.lands :: number) then
            lands(one, x, y, seen)
        elseif one.landed and Game.now >= (one.lands :: number) + (if one.clip ~= nil then one.clip[2] * ENOUGH - one.clip[3] else STAYS) then
            one.next = Game.now + (if one.clip ~= nil then 0.3 * math.random() else (EVERY - WINDS_UP - STAYS) * (0.6 + 0.8 * math.random()))
            one.lands, one.clip = nil, nil
        end
    end
end)

Events.on("started", function()
    blows, ready = 0, false
end)

Events.on("unload", function()
    Host.drop_clips(MOVES)
    table.clear(at_it)
    table.clear(loose)
    table.clear(shown)
end)

function Pounding.percent(board: any, full: number): number
    return math.clamp(math.ceil(board.holds / math.max(full, 0.1) * 100), 1, 100)
end

-- Every frame, from whoever has boards standing: which ones, and how much a new one holds.
function Pounding.show(boards: { any }, full: number)
    if cfg.board_bar == OFF then
        return
    end
    shown_till = Game.now + 0.3
    if shown ~= boards then
        shown = boards
        table.clear(full_ones)
    end
    for _, board in boards do
        full_ones[board] = full
    end
end

-- What is drawn now: across and down on a screen of 1080, percent, and whether it is being hit.
function Pounding.signs(wide: number): { { number } }
    local list = {}
    if cfg.board_bar == OFF or Game.now > shown_till or Game.now < shown_till - 1 then
        return list
    end
    local px, py, pz = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if px == nil then
        return list
    end
    for _, board in shown do
        local hit = Game.now - (board.hit_at or -math.huge)
        if board.holds > 0 and Game.distance(px, py, pz, board.x, board.y, board.z) <= SHOWS_WITHIN and (cfg.board_bar == CLOSE_BY or hit < HIT_FOR) then
            local sx, sy = Game.on_screen(board.x, board.y, board.z + OVER)
            if sx ~= nil then
                table.insert(list, { sx * wide, sy * 1080, Pounding.percent(board, full_ones[board] or board.holds), if hit < 0.2 then 1 else 0 })
            end
        end
    end
    return list
end

local W, H = 84, 34
if kit ~= nil then
    Stage.hud(function()
        if #shown == 0 or Game.now > shown_till or kit.busy() then
            return
        end
        for _, s in Pounding.signs(kit.draw.width()) do
            local x, y, percent = s[1] - W / 2, s[2] - H / 2, s[3]
            local color = if percent > 60 then Look.FRESH elseif percent > 30 then Look.YELLOW else Look.RED
            kit.draw.rect(x, y, W, H, if s[4] == 1 then Look.RED else Look.INK)
            kit.draw.text(string.format("%d%%", percent), s[1], y + 3, { size = 20, face = "heavy", color = if s[4] == 1 or percent <= 30 then Look.CREAM else color, align = "center" })
            kit.draw.rect(x + 6, y + H - 8, (W - 12) * percent / 100, 4, color)
        end
    end)
end

return Pounding
end

parts["core/doors"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The doors behind the boards: finds one or both leaves at an opening, shuts them, and keeps them shut for as long as the
-- boards are up. Also says where the inner side of that opening is, which is where the boards go.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")

local WIDE, TALL, THICK = { 0.5, 1.6 }, { 1.8, 3.2 }, 0.4 -- metres a leaf may measure
local REACH = 1.7 -- metres to each side of an opening in which it feels for leaves
local LOOKS_EVERY = 0.25 -- seconds
local SHUT = 0.05 -- radians that a leaf may be off
local TAKES = 1.0 -- seconds that one way of shutting it gets before the next
local FINDS_EVERY, FINDS, FINDS_WITHIN = 2.0, 6, 9.0 -- for boards that are back after you were away: seconds, how often, and metres from you
local STICKS_OUT, MOST_OUT = 0.1, 0.3 -- metres from the middle of a leaf to in front of its handle, and the most a frame may stand out
local TOO_LONG = 0.03 -- seconds that a look into the game's list of doors may take
local slow = false
local LOCKED, FOR_EVER = 1, 0x01000001 -- what the game notes about a door
local DEEP = 0.45 -- metres that a doorway may go on toward the room

Settings.switch({ tab = "Holdout", key = "board_doors", label = "Shut doors", help = "Doors close behind boards and stay shut. In Safehouse and missions too.", default = true })

local cfg = Settings.values
local held: { [any]: any } = {} -- by set of planks
local Doors = { none = false } -- none: what is boarded up now is a gap in a fence, so there is nothing to look for

-- The leaf that a thing is: where it hangs, how wide it is, and which way it points from there. Nil for anything else.
local function leaf(handle: string?): any
    if handle == nil or not Game.exists(handle) then
        return nil
    end
    local x, y, z = Game.position(handle)
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", handle)
    if x == nil or model == nil then
        return nil
    end
    local low, high = buffer.create(16), buffer.create(16)
    Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, low, high)
    local size, middle = {}, {}
    for axis = 1, 3 do
        local a, b = buffer.readf32(low, axis * 4 - 4), buffer.readf32(high, axis * 4 - 4)
        size[axis], middle[axis] = b - a, (a + b) / 2
    end
    local long = if size[1] >= size[2] then 1 else 2
    local wide = size[long]
    if size[3] < TALL[1] or size[3] > TALL[2] or wide < WIDE[1] or wide > WIDE[2] or size[3 - long] > THICK or math.abs(middle[long]) < wide * 0.25 then
        return nil
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", handle) or 0.0
    local way = heading + (if long == 2 then math.pi / 2 else 0) + (if middle[long] < 0 then math.pi else 0)
    return { handle = handle, x = x, y = y, z = z, wide = wide, ax = math.cos(way), ay = math.sin(way), heading = heading }
end

-- A door's number is too long for a number here, so it comes as text. All zeros is none.
local function real(door: any): any
    if door == nil or door == 0 or (type(door) == "string" and string.find(string.gsub(door, "^0[xX]", ""), "[^0]") == nil) then
        return nil
    end
    return door
end

-- The leaves around an opening, also those that stand open to either side.
local function around(player: string, x: number, y: number, z: number, fx: number, fy: number): { any }
    local found, seen = {}, {}
    local tx, ty = fy, -fx
    local Planks = require("@/core/joined_2")("core/planks")
    local function look(px: number, py: number, dx: number, dy: number, far: number)
        local _, _, _, handle = Planks.feel(player, px, py, z, dx, dy, far)
        if handle ~= nil and not seen[handle] then
            seen[handle] = true
            local one = leaf(handle)
            if one ~= nil then
                table.insert(found, one)
            end
        end
    end
    for _, ahead in { -0.8, -0.4, 0.35, 0.75 } do
        look(x + fx * ahead, y + fy * ahead, tx, ty, REACH)
        look(x + fx * ahead, y + fy * ahead, -tx, -ty, REACH)
    end
    for i = -7, 7 do
        local px, py = x + tx * i * 0.2, y + ty * i * 0.2
        look(px - fx * 0.9, py - fy * 0.9, fx, fy, 1.8)
        look(px + fx * 0.9, py + fy * 0.9, -fx, -fy, 1.8)
    end
    -- And those that the game has in its own list of doors. Going through that list one by one stopped the game for two seconds,
    -- so it is asked for the closest one, at the middle and at both sides. When even that is slow here, it is not asked again.
    if not slow and Host.has_native("VISE::_DOOR_FIND_NEAREST") then
        local began = Host.seconds() or 0
        for _, aside in { 0, -1, 1 } do
            local px, py = x + tx * aside, y + ty * aside
            local door = real(Game.call("VISE::_DOOR_FIND_NEAREST", "f32,f32,f32,f32->u64", px, py, z, if aside == 0 then 2.2 else 1.6))
            local handle = if door ~= nil then Game.call("OBJECT::_GET_SUB_ENTITY_OF_DOOR", "u64->h", door) else nil
            if type(handle) == "string" and not seen[handle] then
                seen[handle] = true
                local one = leaf(handle)
                if one ~= nil then
                    one.door = door
                    table.insert(found, one)
                end
            end
            local took = (Host.seconds() or 0) - began
            if took > TOO_LONG then
                slow = true
                Host.log(string.format("doors: the game's list takes %.0f ms, so it is not asked again", took * 1000))
                break
            end
        end
    end
    return found
end

-- The door at an opening: the middle between its sides, the way it is looked at, how wide it is, and its leaves with the
-- way each points when shut. Two leaves that hang opposite each other are one door.
function Doors.at(player: string, x: number, y: number, z: number, fx: number, fy: number): any
    if Doors.none then
        return nil
    end
    local list = around(player, x, y, z, fx, fy)
    local best, least = nil, 1.4
    for i, a in list do
        for n = i + 1, #list do
            local b = list[n]
            local dx, dy = b.x - a.x, b.y - a.y
            local apart = math.sqrt(dx * dx + dy * dy)
            local mx, my = (a.x + b.x) / 2, (a.y + b.y) / 2
            local off = math.abs((mx - x) * fy - (my - y) * fx)
            if math.abs(a.z - b.z) < 0.5 and math.abs(apart - a.wide - b.wide) < 0.35 and math.abs(dx * fx + dy * fy) < apart * 0.35 and math.abs((mx - x) * fx + (my - y) * fy) < 0.7 and off < least then
                dx, dy = dx / apart, dy / apart
                local nx, ny = -dy, dx
                if nx * fx + ny * fy < 0 then
                    nx, ny = -nx, -ny
                end
                a.sx, a.sy, b.sx, b.sy = dx, dy, -dx, -dy
                best, least = { x = mx, y = my, nx = nx, ny = ny, wide = apart, leaves = { a, b } }, off
            end
        end
    end
    if best ~= nil then
        return best
    end
    least = 0.6
    for _, a in list do
        local tx, ty = fy, -fx
        local aside = (x - a.x) * tx + (y - a.y) * ty
        if a.ax * tx + a.ay * ty < 0 and math.abs(a.ax * fx + a.ay * fy) < 0.25 or (aside < 0 and math.abs(a.ax * fx + a.ay * fy) >= 0.25) then
            tx, ty = -tx, -ty
        end
        local mx, my = a.x + tx * a.wide / 2, a.y + ty * a.wide / 2
        local off = math.abs((mx - x) * fy - (my - y) * fx)
        if off < least and math.abs((a.x - x) * fx + (a.y - y) * fy) < 0.5 then
            a.sx, a.sy = tx, ty
            best, least = { x = mx, y = my, nx = fx, ny = fy, wide = a.wide, leaves = { a } }, off
        end
    end
    return best
end

local function room(x: number, y: number, z: number): number
    local there = Game.call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", x, y, z)
    return if type(there) == "number" then there else 0
end

-- The way out through an opening. The way it is looked at when the game does not say which side is the room.
function Doors.outward(x: number, y: number, z: number, fx: number, fy: number): (number, number)
    if room(x + fx * 1.2, y + fy * 1.2, z) ~= 0 and room(x - fx * 1.2, y - fy * 1.2, z) == 0 then
        return -fx, -fy
    end
    return fx, fy
end

-- How far into the room the boards have to be, from the middle of a shut door, to be clear of its handle and its frame.
function Doors.clear(player: string, door: any, z: number): number
    local Planks = require("@/core/joined_2")("core/planks")
    local out = STICKS_OUT
    local tx, ty = door.ny, -door.nx
    local many = math.ceil((door.wide / 2 + 0.15) / 0.1)
    for i = -many, many do
        local px, py = door.x + tx * i * 0.1 - door.nx * 0.9, door.y + ty * i * 0.1 - door.ny * 0.9
        local away, _, _, handle = Planks.feel(player, px, py, z, door.nx, door.ny, 0.9)
        if away ~= nil and leaf(handle) == nil and 0.9 - away <= MOST_OUT then
            out = math.max(out, 0.9 - away)
        end
    end
    return out
end

-- How far a doorway without a door goes on toward the room.
function Doors.depth(player: string, x: number, y: number, z: number, fx: number, fy: number): number
    local Planks = require("@/core/joined_2")("core/planks")
    local right = Planks.feel(player, x, y, z, fy, -fx, REACH)
    local left = Planks.feel(player, x, y, z, -fy, fx, REACH)
    if right == nil or left == nil then
        return 0
    end
    for i = 1, math.floor(DEEP / 0.05 + 0.5) do
        local px, py = x - fx * i * 0.05, y - fy * i * 0.05
        local r = Planks.feel(player, px, py, z, fy, -fx, right + 0.1)
        local l = Planks.feel(player, px, py, z, -fy, fx, left + 0.1)
        if r == nil and l == nil then
            return i * 0.05
        end
    end
    return 0
end

-- Keeps the door at these planks shut from now on. Without `door` it looks for one, as after coming back to a base.
function Doors.hold(planks: any, x: number, y: number, z: number, nx: number, ny: number, door: any?)
    if cfg.board_doors and not Doors.none then
        held[planks] = { x = x, y = y, z = z, nx = nx, ny = ny, leaves = if door ~= nil then door.leaves else nil, tries = 0, at = 0.0 }
    end
end

-- Nobody opens it then, not by hand and not by walking into it. One that was locked before stays as it was.
local number_of: (any) -> any
local function lock(one: any, on: boolean)
    if not one.door or on == (one.locked == true) then
        return
    end
    if on then
        local there, flags = Game.call("VISE::_DOOR_GET_INFO", "u64->b,u32,f32,f32", one.door)
        if there ~= true or type(flags) ~= "number" or flags == FOR_EVER or bit32.btest(flags, LOCKED) then
            return
        end
    end
    one.locked = on
    Game.call("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", one.door, true, 1, if on then 1 else 0, 0)
end

local function thaw(one: any)
    if one.frozen and Game.exists(one.handle) then
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", one.handle, false)
    end
    one.frozen = false
end

-- The boards are gone, so the door is a door again.
function Doors.let_go(planks: any)
    local h = held[planks]
    held[planks] = nil
    if h ~= nil and h.leaves ~= nil then
        for _, one in h.leaves do
            thaw(one)
            lock(one, false)
            -- It stands open again when it did before, so that air and whoever broke through get in.
            if one.was ~= nil and Game.exists(one.handle) then
                if one.way == 3 then
                    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", one.handle, one.was)
                elseif one.ratio ~= nil then
                    Game.call("OBJECT::_SET_DOOR_OPEN_RATIO", "u64,f32,b,i32->", one.door, one.ratio, false, 2)
                end
            end
        end
    end
end

-- The game's own number for the door that a leaf belongs to.
function number_of(one: any): any
    if one.door == nil then
        -- The game's own question can freeze it for good when that is no door after all, so it is only asked without VISE's.
        local door = nil
        if Host.has_native("VISE::_DOOR_FIND_NEAREST") then
            door = Game.call("VISE::_DOOR_FIND_NEAREST", "f32,f32,f32,f32->u64", one.x, one.y, one.z, 0.4)
        else
            door = Game.call("OBJECT::_GET_DOOR_FROM_ENTITY", "h->u64", one.handle)
        end
        one.door = real(door) or false
        if not one.door then
            Host.log("doors: the game knows no door there, so it is turned by hand")
        end
    end
    return one.door
end

-- The game shuts it first, as it does its own doors. One that does not listen is turned by hand.
local function shut(one: any)
    local now = leaf(one.handle)
    if now == nil then
        return
    end
    local off = math.atan2(now.ax * one.sy - now.ay * one.sx, now.ax * one.sx + now.ay * one.sy)
    if math.abs(off) <= SHUT then
        one.looked = true
        if not one.frozen then
            one.frozen = true
            Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", one.handle, true)
            number_of(one)
            lock(one, true)
            Host.log("doors: a leaf is shut, " .. (one.how or "it was already"))
        end
        one.since = nil
        return
    end
    if one.since == nil then
        one.since, one.way = Game.now, if one.way == 3 then 3 else 0
        thaw(one)
        Host.log(string.format("doors: a leaf stands %.0f degrees open", math.deg(math.abs(off))))
    end
    local door = number_of(one)
    if one.was == nil and not one.looked then
        one.was = now.heading
        if door then
            local ratio = Game.call("OBJECT::_GET_DOOR_OPEN_RATIO", "u64->f32", door)
            one.ratio = if type(ratio) == "number" and math.abs(ratio) > 0.05 then ratio else nil
        end
    end
    one.looked = true
    local way = if one.way == 3 or not door then 3 else 1 + math.floor((Game.now - one.since) / TAKES)
    if way == one.way and way < 3 then
        return
    end
    one.way = math.min(way, 3)
    if way == 1 then
        one.how = "the game set it to shut"
        Game.call("OBJECT::_SET_DOOR_OPEN_RATIO", "u64,f32,b,i32->", door, 0.0, false, 2)
    elseif way == 2 then
        one.how = "the game closed it"
        Game.call("OBJECT::_CLOSE_DOOR", "u64,b,i32->", door, false, 2)
    else
        one.how = "turned by hand"
        Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", one.handle, math.atan2(math.sin(now.heading + off), math.cos(now.heading + off)))
        Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", one.handle, one.x, one.y, one.z, false, false, false, 0.0)
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", one.handle, true)
        one.frozen = true
    end
end

local looks_at = 0.0
Events.on("tick", function()
    if next(held) == nil or Game.now < looks_at then
        return
    end
    looks_at = Game.now + LOOKS_EVERY
    for _, h in held do
        if h.leaves ~= nil then
            for _, one in h.leaves do
                if Game.exists(one.handle) then
                    shut(one)
                end
            end
        elseif h.tries < FINDS and Game.now >= h.at then
            h.at = Game.now + FINDS_EVERY
            local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
            local x, y = nil, 0
            if player ~= nil then
                x, y = Game.position(player)
            end
            if x ~= nil and Game.distance(x, y, 0, h.x, h.y, 0) < FINDS_WITHIN then
                h.tries += 1
                local door = Doors.at(player, h.x, h.y, h.z, h.nx, h.ny)
                h.leaves = if door ~= nil then door.leaves else nil
            end
        end
    end
end)

return Doors
end

parts["core/infection"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Infection combat, the other way zombies can fight you. The settings pick it; without that nothing in here does anything.
--
-- Those who have just turned hit and kick with the game's own fighting. How much a blow hurts matters little: each one
-- that lands fills your infection meter. Fresh air drains it, and full means that you turn and lose. The settings also have
-- the other way, where any blow may infect you for good. Those who have evolved get hold of you as well.
-- That is up to the game when it does so by itself, and then its own ways to get free count. When it doesn't, there is a short
-- hold of ours that ends by itself, with no keys to press. Every hold ends in one of three ways: nothing, a scratch, or a bite.
--
-- A blow you block or step away from never lands, so it can't infect you. Armor and Nose Plugs make it less, blows from
-- behind and a crowd around you more.
--
-- A mode with germs of its own can lend the meter its number: Infection.keeper has get() for how full it is, 0 to 100, and
-- add(amount, how) for what goes on top, or comes off when the amount is below 0.

local Events = require("@/core/joined_base")("core/events")
local FreshAir = require("@/core/joined")("core/fresh_air")
local Game = require("@/core/joined_base")("core/game")
local Gear = require("@/core/joined")("core/gear")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Stage = require("@/core/joined_base")("ui/stage")
local UseKey = require("@/core/joined_2")("core/use_key")
local Zombies = require("@/core/zombies")

local TAB = "Combat"
local CLASSIC, INFECTION = "Classic", "Infection"
local AUTO, GAME, OURS = "Automatic", "Only the game's own", "Only the mod's"
local ARMS_LENGTH = 3.5 -- metres: from further off it was no blow
local CROWD = 3.0 -- metres in which others count as around you
local CROWD_MOST = 4 -- as many of them at most
local SAME_BLOW = 0.35 -- seconds in which one zombie lands one blow
local NOT_A_BLOW = 0.15 -- seconds after harm by the mod itself
local FLOOR = 0.2 -- of your health; blows take you no lower
local BEHIND = -0.35 -- the cosine of the angle from which on it is behind you
local COUGHS = 3.0 -- seconds from one of your coughs to the next
local SURELY_DEAD = 1.5 -- seconds after which you should be
local SAYS_FOR = 2.5
local BITTEN_FOR = 1.5
local FLASH_FOR, FLASH = 0.6, 0.35 -- seconds it takes to go, and how thick it is at first
local HARM_SHOWS = 0.3 -- seconds after which a scratch has to have cost you health
local LANDS_AFTER = 0.35 -- seconds into a swing at which it hits whoever is still there
local SWING_LASTS = 1.2 -- seconds after which it is the next one
local SWING_REACH = 1.4 -- metres
local UNFELT = 3 -- swings in a row that did nothing, after which one point of harm tells whether god mode is on
local A_MOMENT = 1.1 -- seconds from one look at who is within reach to the next, at most
local LOGGED = 30 -- blows and holds written to vise.log in each game
local MANY = 100000
local LONGEST_BITE = 6.0 -- seconds after which no hold of ours can still be going
local TOLD, TOLD_METER = "told_infection", "told_meter"
local METER, CHANCE = "Meter", "Chance"
local FULL = 100
local HIGH_FROM = 75 -- from here on it is red, and you cough
local HIGH_COUGHS = 7.0 -- seconds
local TURNS_IN = 2.0 -- seconds from a full meter until you turn, at most
local DRAINS_AFTER = 4.0 -- seconds without another hit; in fresh air at once
local LOOKS_EVERY = 0.5 -- seconds between looks at the air you are in
local GETS_UP = 8.0 -- seconds in which nothing infects you after a mission has put you back

Settings.choice({ tab = TAB, key = "combat", label = "Combat", help = "Infection: they hit and grapple, and that infects you. Fully infected, you lose. Classic: they grab and bite.", default = INFECTION, options = { CLASSIC, INFECTION } })
Settings.choice({ tab = TAB, key = "inf_way", label = "How you get infected", help = "Meter: every hit fills it, fresh air drains it, and full means you turn. Chance: any hit may infect you for good.", default = METER, options = { METER, CHANCE } })
-- Lines for the one way are not there with the other, and none of them with Classic.
local function by_infection(): boolean
    return Settings.values.combat == INFECTION
end
local function by_meter(): boolean
    return by_infection() and Settings.values.inf_way == METER
end
local function by_chance(): boolean
    return by_infection() and Settings.values.inf_way == CHANCE
end
local function percent(key: string, label: string, help: string, default: number, most: number, presets: { number }, was: number?, shown: (() -> boolean)?)
    Settings.number({ tab = TAB, key = key, label = label, help = help, unit = "%", default = default, was = was, min = 0, max = most, step = 1, presets = presets, shown = shown })
end
percent("inf_m_hit", "A blow fills the meter by", "More from behind, in a crowd and from the nastier ones. One you block or dodge adds nothing.", 8, 100, { 0, 5, 8, 12, 20 }, nil, by_meter)
Settings.number({ tab = TAB, key = "inf_pause", label = "Pause after a blow", help = "So long no other blow adds to the meter, so a crowd can't fill it at once. Scratches and bites still do.", unit = " s", default = 1.5, min = 0, max = 10, step = 0.5, presets = { 0, 1, 1.5, 2, 3 }, shown = by_meter })
percent("inf_m_scratch", "A scratch fills it by", "When one that grapples you scratches you.", 20, 100, { 0, 10, 20, 35, 50 }, nil, by_meter)
percent("inf_m_bite", "A bite fills it by", "When one that grapples you bites you. 100 is the end at once.", 50, 100, { 25, 35, 50, 75, 100 }, nil, by_meter)
Settings.number({ tab = TAB, key = "inf_drain", label = "The meter drains by", help = "Each second, once nothing has hit you for four.", unit = "%", default = 1, min = 0, max = 10, step = 0.25, presets = { 0, 0.5, 1, 2, 4 }, shown = by_meter })
Settings.number({ tab = TAB, key = "inf_fresh", label = "Fresh air drains it by", help = "Each second near a fan, a broken window or a pocket of fresh air, also while they hit you.", unit = "%", default = 5, min = 0, max = 50, step = 0.5, presets = { 0, 2.5, 5, 10, 20 }, shown = by_meter })
percent("inf_inside", "Stale air slows that to", "How much of the draining is left indoors, and outside the pockets in Last Breath.", 25, 100, { 0, 25, 50, 100 }, nil, by_meter)
percent("inf_can", "Clean air to breathe in", "How much of the meter a Second Wind or Pure Oxygen can takes off, and Bob's Big Breath.", 50, 100, { 0, 25, 50, 100 }, nil, by_meter)
Settings.switch({ tab = TAB, key = "inf_bar", label = "Show the meter", help = "Whenever there is something in it. At the left edge, or low in the middle with Menu and messages on another side.", default = true, shown = by_meter })
percent("inf_hit", "A blow infects you", "The chance for each blow that lands. One you block or dodge never counts.", 4, 100, { 0, 2, 4, 7, 15 }, nil, by_chance)
percent("inf_bite", "A grapple ends in a bite", "The chance of that. A bite infects you, or fills half of your meter.", 15, 100, { 0, 5, 15, 30, 50 })
percent("inf_scratch", "A grapple scratches you", "The chance that it only hurts. What is left of 100 is getting away unharmed.", 35, 100, { 0, 15, 25, 35, 50 }, 25)
Settings.number({ tab = TAB, key = "inf_scratch_harm", label = "Damage of a scratch", help = "Health you lose to it.", default = 12, min = 0, max = 100, step = 1, presets = { 0, 6, 12, 25 } })
percent("inf_harm", "Damage of a blow", "How much of the game's own damage is left.", 25, 100, { 0, 25, 50, 100 })
Settings.switch({ tab = TAB, key = "inf_deadly", label = "Damage can kill you", help = "Off: blows and scratches leave you a bit of health, so only an infection ends it.", default = false })
Settings.choice({ tab = TAB, key = "inf_grapple", label = "Who grapples how", help = "Automatic: the mod's short hold, until the game grapples you by itself. Then only the game's.", default = AUTO, options = { AUTO, GAME, OURS } })
Settings.number({ tab = TAB, key = "inf_rest", label = "Time between grapples", help = "The mod's own, from one to the next, whichever zombie does it.", unit = " s", default = 4, was = 8, min = 2, max = 60, step = 1, presets = { 4, 8, 15, 30 } })
Settings.number({ tab = TAB, key = "inf_hold", label = "The mod's hold lasts", help = "Until you are free, or it bites. There is nothing to press.", unit = " s", default = 1, min = 0.5, max = 4, step = 0.5, presets = { 0.5, 1, 2, 3 } })
Settings.number({ tab = TAB, key = "inf_escape", label = "Time to get free", help = "Out of the game's own grapple faster than this, and it does nothing to you.", unit = " s", default = 1.5, min = 0, max = 6, step = 0.5, presets = { 0, 1, 1.5, 3 } })
Settings.choice({ tab = TAB, key = "inf_blows", label = "Who hits how", help = "Automatic: one that stands before you without hitting strikes by itself. Step back or block.", default = AUTO, options = { AUTO, GAME } })
Settings.number({ tab = TAB, key = "inf_every", label = "Time between blows", help = "For each zombie that strikes by itself. In a crowd there is one every half of that.", unit = " s", default = 3, min = 1, max = 15, step = 0.5, presets = { 1.5, 3, 5, 8 } })
percent("inf_behind", "Worse from behind", "Added to how much it infects you, or to the chance of that.", 50, 200, { 0, 50, 100 })
percent("inf_crowd", "Worse in a crowd", "The same, for each other zombie right next to you, four at most.", 10, 100, { 0, 10, 25, 50 }, 25)
percent("inf_armor", "Less with armor", "Taken off how much it infects you, or off the chance, while Bob's armor lasts.", 50, 100, { 0, 50, 75, 100 })
percent("inf_plugs", "Less with Nose Plugs", "The same for Bob's Nose Plugs, until the game is over. With armor they add up.", 50, 100, { 0, 25, 50, 75, 100 })
Settings.number({ tab = TAB, key = "inf_time", label = "Time until you turn", help = "Once you are infected. There is no cure.", unit = " s", default = 10, min = 0, max = 300, step = 5, presets = { 0, 10, 30, 60, 180 }, shown = by_chance })
Settings.number({ tab = TAB, key = "inf_saves", label = "Infections you get over", help = "How many in each game do nothing to you. A full meter is empty again then.", default = 0, min = 0, max = 10, step = 1, presets = { 0, 1, 2, 3 } })
Settings.switch({ tab = TAB, key = "inf_leaps", label = "They leap at you too", help = "The tackles of Classic. Off here, whatever Tackles says.", default = false })
Settings.switch({ tab = TAB, key = "inf_says", label = "Say how it went", help = "A few words on the screen, from when one gets hold of you to how it ends.", default = true })
Settings.switch({ tab = TAB, key = "inf_flash", label = "Flash when it hurts", help = "The screen goes red for a moment after a bite, and orange after a scratch.", default = true })
Settings.switch({ tab = TAB, key = "inf_god", label = "Blows count in god mode", help = "The game says nothing about blows then, so a swing from close up counts as one.", default = true })

for _, item in Settings.items do
    if string.sub(item.key, 1, 4) == "inf_" and item.shown == nil then
        item.shown = by_infection
    end
end

local cfg = Rules.values
local Infection = {}
Infection.rests = false -- you have turned for a while (core/turned): its meter would only confuse
Infection.keeper = nil :: { get: () -> number, add: (number, string) -> () }? -- see above

local meter, fullest = 0.0, 0.0 -- how full it is, and the most in this game
local rose_at, looked_at = -math.huge, -math.huge
local counted_at = -math.huge -- when a blow last went into it
local last_tick = nil :: number?
local air = "open" -- "fresh" in clean air that somebody lets in, "stale" where there is little, else "open"

type Theirs = { z: Zombies.Zombie, since: number, rolled: boolean }
local infected: { at: number, till: number, z: Zombies.Zombie? }? = nil
local turned_at: number? = nil -- when you turned, until that is known to have worked
local saves = 0 -- how many you have got over
local next_grab, last_near = 0.0, -math.huge
local next_cough = 0.0
local spared_until = -math.huge
local health: number? = nil -- yours, in the frame before
local blow_at: { [Zombies.Zombie]: number } = {}
local theirs: Theirs? = nil -- a grapple of the game's own
local game_grapples = false -- it has been seen to do that, since the mod was loaded
local logged = 0
local blows, holds = 0, 0
local title, words, says_until = "", "", -math.huge
local tone: { number }? = nil -- the color of those words
local flash: { number }?, flash_at = nil, -math.huge
local bitten_until = -math.huge -- so long it says how you were infected, before the time you have left
local caught = ""
local hold: { at: number, till: number }? = nil -- the mod's own, while it lasts
local expects: { health: number, at: number }? = nil -- what a scratch should have left you
local close_for = 0.0 -- seconds one of them was within reach of you
local told_god = false
local god = false -- harm took nothing from you, so the game says nothing about blows either
local reach: { [Zombies.Zombie]: number } = {} -- when they were last right in front of you
type Swing = { at: number, seen: boolean }
local swings: { [Zombies.Zombie]: Swing } = {}
local WINDS_UP = 0.45 -- seconds from when you can see it strike until it lands
local PULLS_BACK = 0.25 -- seconds its arm stays out after that
local STRIKE_REACH = 1.6 -- metres; further off than that when it lands, and it misses
local STRIKE_HARM = 20 -- health, before "Damage of a blow"
local FIRST_WAIT = 0.6 -- seconds one that has just got to you waits at least
local GETS_CLOSE, FOLLOWS_FROM = 1.8, 2.3 -- metres: nearer than the first the game's own fighting takes over, until you are further than the second
local SHOULDER, SHOULDER_UP = 0.15, 0.35 -- metres from the middle of your body to where it strikes
local RIGHT_ARM, LEFT_ARM = 4, 3 -- as the game counts them
type Strike = { lands: number, landed: boolean, left: boolean }
local strikes: { [Zombies.Zombie]: Strike } = {} -- those of the mod's own that are going on
local came: { [Zombies.Zombie]: number } = {} -- when they got to you, or last struck
local next_strike, struck, missed, blocked = 0.0, 0, 0, 0
local nameless = 0 -- times you lost health up close and the game named nobody
local swung, unfelt = 0, 0 -- all of them, and those in a row that the game said nothing about

local function log(text: string)
    if logged < LOGGED then
        logged += 1
        Host.log("infection: " .. text)
    end
end

local function you(): string
    return Game.call("PLAYER::PLAYER_PED_ID", "->h")
end

-- Whether the settings ask for it, and you are somebody who can be infected.
function Infection.on(): boolean
    return cfg.combat == INFECTION and Zombies.you == nil
end

-- Whether you have a meter now, and not a chance for each hit.
function Infection.metered(): boolean
    return cfg.inf_way == METER and Infection.on()
end

-- How full it is, 0 to 100.
function Infection.level(): number
    local keeper = Infection.keeper
    return math.clamp(if keeper ~= nil then keeper.get() else meter, 0, FULL)
end

-- The air you are in: "fresh", "stale" or "open".
function Infection.air(): string
    return air
end

local function add(amount: number, how: string)
    local keeper = Infection.keeper
    if keeper ~= nil then
        keeper.add(amount, how)
    else
        meter = math.clamp(meter + amount, 0, FULL)
    end
    fullest = math.max(fullest, Infection.level())
end

-- Whether nothing of theirs counts now: a test run, or a mission somebody is trying out.
local trying = false
Events.on("trying", function(now)
    trying = now
end)
local function safe(): boolean
    return cfg.harmless == true or (trying and Settings.values.test_safe == true)
end

local function fits(z: Zombies.Zombie): boolean
    return Infection.on() and z.size <= 1 and not z.headless
end

local function say(big: string, small: string, seconds: number, color: { number }?)
    title, words, says_until, tone = big, small, Game.now + seconds, color
end

local function flashes(color: { number })
    flash, flash_at = color, Game.now
end

local function health_of(ped: string): number?
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    return if type(now) == "number" then now else nil
end

local function lowest(player: string): number
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    return if cfg.inf_deadly or type(most) ~= "number" then 0 else math.ceil(most * FLOOR)
end

local function from_behind(z: Zombies.Zombie, player: string): boolean
    local x, y = Game.position(z.ped)
    local px, py = Game.position(player)
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player)
    if x == nil or px == nil or type(heading) ~= "number" then
        return false
    end
    local dx, dy = x - px, y - py
    return (dx * -math.sin(heading) + dy * math.cos(heading)) / math.max(math.sqrt(dx * dx + dy * dy), 0.01) < BEHIND
end

local function near(player: string, within: number, but: Zombies.Zombie?): { Zombies.Zombie }
    local list = {}
    local px, py, pz = Game.position(player)
    if px == nil then
        return list
    end
    for _, z in Zombies.list do
        if z ~= but and z.lies_until == nil and Game.exists(z.ped) and not Game.dead(z.ped) then
            local x, y, height = Game.position(z.ped)
            if x ~= nil and Game.distance(x, y, height, px, py, pz) <= within then
                table.insert(list, z)
            end
        end
    end
    return list
end

-- How much worse it is now: some kinds bite worse than others, and so do those behind you and in a crowd.
local function weight(z: Zombies.Zombie, player: string): number
    local more = 1 + (if from_behind(z, player) then cfg.inf_behind / 100 else 0)
    more += math.min(#near(player, CROWD, z), CROWD_MOST) * cfg.inf_crowd / 100
    return more * z.bite
end

-- What Bob's gear lets through, 0 to 1.
local function lets_in(): number
    return (if Gear.armor > 0 then 1 - cfg.inf_armor / 100 else 1) * (if Gear.plugs then 1 - cfg.inf_plugs / 100 else 1) * require("@/core/joined_tricks")("core/upgrades").leaves("stomach")
end

-- The chance to be infected by this one now, in percent.
function Infection.odds(z: Zombies.Zombie, player: string, chance: number): number
    return math.clamp(chance * weight(z, player) * lets_in(), 0, 100)
end

-- Takes the meter down to this, and lets nothing infect you for a while. For whoever has just been helped up.
function Infection.ease(level: number, seconds: number)
    if Infection.metered() and Infection.level() > level then
        add(level - Infection.level(), "helped up")
    end
    infected = nil
    spared_until = math.max(spared_until, Game.now + seconds)
end

local function rolls(chance: number): boolean
    return math.random() * 100 < chance
end

local function turn(player: string)
    local by = if infected ~= nil and infected.z ~= nil and Game.exists(infected.z.ped) then infected.z.ped else Game.NOBODY
    infected = nil
    say("YOU TURNED", "One of them now", 5)
    Host.log("infection: you turned")
    if Zombies.spare ~= nil and Zombies.spare(player, MANY) <= 0 then
        spared_until = Game.now + GETS_UP
        add(-FULL, "a mission put you back")
        return -- a quest takes it from here
    end
    turned_at = Game.now
    Zombies.ours_at = Game.now
    Game.kill(player, by)
end

local function can_be(player: string): boolean
    return infected == nil and turned_at == nil and Game.now >= spared_until and Infection.on() and Outbreak.phase ~= "off" and Game.exists(player) and not Game.dead(player)
end

function Infection.infect(z: Zombies.Zombie?, how: string)
    local player = you()
    if not can_be(player) then
        return
    elseif safe() then
        say("INFECTED", "But they can't hurt you in this test", 3)
        return
    end
    Host.log("infection: infected by " .. how)
    flashes(Look.RED)
    caught = if how == "a bite" then "BITTEN" else "INFECTED"
    local answer = { handled = false, title = "INFECTED", words = "" }
    Events.fire("infected_you", answer) -- a mode with germs of its own takes it from here
    if answer.handled then
        say(answer.title, answer.words, 4)
    elseif saves < cfg.inf_saves then
        saves += 1
        if Infection.metered() then
            add(-FULL, "you got over it")
        end
        local left = cfg.inf_saves - saves
        say("INFECTED", if left > 0 then string.format("You get over it. %d more like that", left) else "You get over it. The next one is the end", 4)
    else
        local time = if Infection.metered() then math.min(cfg.inf_time, TURNS_IN) else cfg.inf_time -- the meter was the warning
        infected = { at = Game.now, till = Game.now + time, z = z }
        bitten_until = Game.now + math.min(BITTEN_FOR, time / 2)
        next_cough = Game.now
    end
end

-- Fills the meter. Returns how much went in, and whether it is full now.
local function fill(z: Zombies.Zombie, player: string, amount: number, how: string): (number, boolean)
    if safe() or not can_be(player) then
        return 0, false
    end
    amount *= lets_in()
    if amount <= 0 then
        return 0, false
    end
    add(amount, how)
    rose_at = Game.now
    local full = Infection.level() >= FULL
    if full then
        Infection.infect(z, how)
    end
    return amount, full
end

-- A lungful of clean air, from a can or from Bob. Says whether there was anything to take off.
Gear.cleans = function(): boolean
    if not Infection.metered() or infected ~= nil or Infection.level() <= 0 or cfg.inf_can <= 0 or Outbreak.phase == "off" then
        return false
    end
    add(-cfg.inf_can, "clean air")
    log(string.format("clean air, now %.0f%%", Infection.level()))
    return true
end

local function look_at_the_air(player: string)
    if Game.now - looked_at < LOOKS_EVERY and looked_at <= Game.now then
        return
    end
    looked_at = Game.now
    local x, y, z = Game.position(player)
    local interior = Game.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", player)
    if x ~= nil and FreshAir.near(x, y, z) then
        air = "fresh"
    elseif (type(interior) == "number" and interior ~= 0) or (Outbreak.mode ~= nil and Outbreak.mode.name == "Last Breath") then
        air = "stale"
    else
        air = "open"
    end
end

-- Fresh air drains it, whatever they do to you. Any other only while they leave you alone.
local function drain(player: string)
    local since = math.clamp(Game.now - (last_tick or Game.now), 0, 0.5)
    last_tick = Game.now
    look_at_the_air(player)
    if Infection.keeper ~= nil or meter <= 0 or infected ~= nil then
        return
    elseif air == "fresh" then
        meter = math.max(0, meter - math.max(cfg.inf_fresh, cfg.inf_drain) * since)
    elseif Game.now - rose_at >= DRAINS_AFTER then
        meter = math.max(0, meter - cfg.inf_drain * (if air == "stale" then cfg.inf_inside / 100 else 1) * since)
    end
end

-- Whether harm that leaves you this much says anything about god mode: not with armor, nor when a quest catches you as you go down.
local function tells(player: string, left: number): boolean
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    return Gear.armor <= 0 and type(most) == "number" and left > most * FLOOR
end

-- Damage by a scratch, down to where it stops.
local function scratch(z: Zombies.Zombie, player: string)
    local now = health_of(player)
    if now == nil or safe() then
        return
    end
    local harm = math.min(cfg.inf_scratch_harm, math.max(now - math.max(lowest(player), if cfg.inf_deadly then 0 else 1), 0))
    if harm > 0 then
        expects = if tells(player, now - harm) then { health = now, at = Game.now + HARM_SHOWS } else nil
        Zombies.hurt(z, player, harm)
    end
end

-- A scratch that costs nothing: god mode, in all likelihood. Then the game doesn't tell about blows either.
local function watch_harm(player: string)
    local one = expects
    if one == nil or Game.now < one.at then
        return
    end
    expects = nil
    local now = health_of(player)
    if now ~= nil and now >= one.health then
        log("harm took no health from you: god mode?")
        god = true
        if cfg.god_notice and not told_god then
            told_god = true
            Notices.say("God mode is on. " .. (if cfg.inf_god then "They can still infect you" else "Only a grapple can infect you then"))
        end
    else
        god = false
    end
end

local function outcome(z: Zombies.Zombie, player: string): string
    -- With the meter your gear counts once, in how much a bite fills it.
    local bite = if Infection.metered() then math.clamp(cfg.inf_bite * weight(z, player), 0, 100) else Infection.odds(z, player, cfg.inf_bite)
    local roll = math.random() * 100
    return if roll < bite then "bite" elseif roll < bite + cfg.inf_scratch * z.bite then "scratch" else "nothing"
end

local function apply(z: Zombies.Zombie, player: string, what: string)
    if Infection.metered() and what ~= "nothing" then
        local bitten = what == "bite"
        local color = if bitten then Look.RED else Look.FIRE
        if not bitten then
            scratch(z, player)
        end
        flashes(color)
        Sounds.at("hit", player)
        local amount, full = fill(z, player, if bitten then cfg.inf_m_bite else cfg.inf_m_scratch, if bitten then "a bite" else "a scratch")
        log(string.format("%s, +%.0f%%, now %.0f%%", what, amount, Infection.level()))
        if not full and cfg.inf_says and infected == nil then
            say(if bitten then "BITTEN" else "SCRATCHED", if amount > 0 then string.format("You are %.0f%% infected now", Infection.level()) else "It did not infect you", SAYS_FOR, color)
        end
        return
    elseif what == "bite" then
        Infection.infect(z, "a bite")
        return
    elseif what == "scratch" then
        scratch(z, player)
        flashes(Look.FIRE)
        Sounds.at("hit", player)
    end
    if cfg.inf_says and infected == nil then
        if what == "scratch" then
            say("SCRATCHED", "It hurts, but you are not infected", SAYS_FOR, Look.FIRE)
        else
            say("PUSHED IT OFF", "No bite, no scratch", SAYS_FOR, Look.GOOD)
        end
    end
end

-- It is right in front of you. The blows are up to the game; this is for the hold.
local function meets(z: Zombies.Zombie, player: string)
    if Game.now - last_near > cfg.inf_rest then -- the game's own fighting gets a chance to begin first
        next_grab = math.max(next_grab, Game.now + cfg.inf_rest / 2)
    end
    reach[z] = Game.now
    close_for += math.min(Game.now - last_near, A_MOMENT)
    last_near = Game.now
    if not z.evolved or cfg.inf_grapple == GAME or (cfg.inf_grapple == AUTO and game_grapples) then
        return
    elseif Game.now < next_grab or theirs ~= nil or infected ~= nil or turned_at ~= nil or not cfg.grabs then
        return
    elseif not Grab.can_hold(player, player, z.ped) or Game.call("PED::IS_PED_RAGDOLL", "h->b", player) == true then
        return
    end
    next_grab = Game.now + cfg.inf_hold + cfg.inf_rest
    local what = outcome(z, player)
    local done = false
    holds += 1
    log(string.format("the mod's hold: %s", what))
    local function once()
        hold = nil
        if not done then
            done = true
            apply(z, player, what)
        end
    end
    local function broken(hurt: boolean)
        hold = nil
        if done then
            return
        end
        done = true
        log("something ended the hold, so no " .. (if what == "nothing" then "harm" else what))
        if cfg.inf_says and Outbreak.phase ~= "off" then
            say(if hurt then "YOU FOUGHT IT OFF" else "IT LOST ITS GRIP", "No bite, no scratch", SAYS_FOR, Look.GOOD)
        end
    end
    hold = { at = Game.now, till = Game.now + cfg.inf_hold + LONGEST_BITE }
    -- Hurt it before its teeth are in, and nothing happens to you.
    Grab.start(z.ped, player, true, 1, function()
        Sounds.at("bite", z.ped)
        Events.fire("teeth", z, player)
        once()
    end, function()
        z.tasked_at = -100.0
    end, false, false, nil, nil, nil, { bites = what == "bite", seconds = cfg.inf_hold, on_free = once, on_broken = broken })
    Events.fire("grabbed", z, player)
end

-- Whether it runs up to you by itself. Right in front of you the game's own fighting has it.
local function runs(z: Zombies.Zombie, distance: number): boolean
    return cfg.inf_blows == AUTO and distance > (if z.ran then GETS_CLOSE else FOLLOWS_FROM)
end

local function tackled(z: Zombies.Zombie, player: string)
    apply(z, player, outcome(z, player))
end

Zombies.other_combat = {
    fits = fits,
    meets = meets,
    tackled = tackled,
    runs = runs,
}
Rules.also("tackles", function(on)
    return on and (cfg.combat ~= INFECTION or cfg.inf_leaps)
end)

-- A grapple of the game's own: seen, never started. Get free soon enough and it does nothing.
local function watch_grapple(player: string)
    local held = Game.call("PED::GET_PED_IS_BEING_GRAPPLED", "h->b", player) == true
    local one = theirs
    if one == nil then
        if not held then
            return
        end
        for _, z in near(player, ARMS_LENGTH) do
            if fits(z) and Game.call("PED::GET_PED_IS_GRAPPLING", "h->b", z.ped) == true then
                theirs = { z = z, since = Game.now, rolled = false }
                if not game_grapples then
                    game_grapples = true
                    Host.log("infection: the game grapples by itself")
                end
                log(string.format("the game's grapple begins, evolved %s, state %s", tostring(z.evolved), tostring(Game.call("PED::GET_PED_GRAPPLE_STATE", "h->i32", player))))
                return
            end
        end
        return
    end
    if held and not one.rolled and Game.now - one.since >= cfg.inf_escape then
        one.rolled = true
        local what = outcome(one.z, player)
        holds += 1
        log("the game's grapple: " .. what)
        apply(one.z, player, what)
    end
    if not held then
        log(string.format("the game's grapple ends after %.1f s", Game.now - one.since))
        theirs = nil
        if not one.rolled and cfg.inf_says and infected == nil then
            say("CLOSE CALL", "You got away in time", SAYS_FOR)
        end
    end
end

local function landed(by: Zombies.Zombie, player: string, how: string)
    blows += 1
    if Infection.metered() then
        if Game.now - counted_at < cfg.inf_pause then
            log(string.format("a blow, %s, adds nothing so soon after another", how))
            return
        end
        counted_at = Game.now
        local amount = fill(by, player, cfg.inf_m_hit * weight(by, player), "a blow")
        log(string.format("a blow, %s, +%.1f%%, now %.0f%%", how, amount, Infection.level()))
        return
    end
    local chance = Infection.odds(by, player, cfg.inf_hit)
    log(string.format("a blow, %s, %.1f%% to infect", how, chance))
    if rolls(chance) then
        Infection.infect(by, "a blow")
    end
end

local function turned_to(z: Zombies.Zombie, x: number, y: number, px: number, py: number): boolean
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", z.ped)
    local dx, dy = px - x, py - y
    return type(heading) == "number" and (dx * -math.sin(heading) + dy * math.cos(heading)) / math.max(math.sqrt(dx * dx + dy * dy), 0.01) > 0.3
end

-- Finds out whose blow has just landed, gives you back what it took too much, and rolls.
local function watch_blows(player: string)
    local now = health_of(player)
    local before = health
    health = now
    local fell = now ~= nil and before ~= nil and now < before and Game.now - Zombies.ours_at >= NOT_A_BLOW
    if now == nil or (not fell and Game.call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ANY_PED", "h->b", player) ~= true) then
        return
    end
    local by = nil
    for _, z in near(player, ARMS_LENGTH) do
        if Game.call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", player, z.ped, true, true) == true then
            by = z
            break
        end
    end
    if by == nil and fell then
        for z in swings do
            by = z
        end
        if next(reach) ~= nil and nameless < 5 then
            nameless += 1
            log(string.format("%d to %d health up close, and the game names nobody; one of them swings: %s", before or 0, now, tostring(by ~= nil)))
        end
    end
    Game.call("ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", player)
    if by == nil or now <= 0 or not fits(by) or Game.now - Zombies.ours_at < NOT_A_BLOW then
        return
    end
    if before ~= nil and before > now then
        local left = if safe() then before else math.floor(before - (before - now) * cfg.inf_harm / 100 + 0.5)
        left = math.max(left, math.min(before, lowest(player)))
        if left > now then
            Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, left, Game.NOBODY, false, false)
            health = left
        end
    end
    if Game.now - (blow_at[by] or -math.huge) < SAME_BLOW then
        return
    end
    blow_at[by] = Game.now
    god, unfelt = false, 0
    if theirs ~= nil then
        return -- part of a grapple, which has a roll of its own
    end
    landed(by, player, string.format("%s to %s health", tostring(before), tostring(now)))
end

-- With god mode on the game says nothing about blows. Then a swing counts when it is turned to you and you are still
-- right there as it lands. It only looks at those who have got to you.
local function watch_swings(player: string)
    if not cfg.inf_god or safe() or theirs ~= nil or Game.now < spared_until then
        return
    end
    for z, at in reach do
        if Game.now - at > A_MOMENT * 1.5 or not fits(z) or not Game.exists(z.ped) or Game.dead(z.ped) then
            reach[z], swings[z] = nil, nil
            continue
        end
        local swing = swings[z]
        local still = Game.call("PED::IS_PED_PERFORMING_MELEE_ACTION", "h,i32,u32->b", z.ped, 0, 0) == true
        if swing == nil or swing.seen then
            if not still then
                swings[z] = nil
            elseif swing == nil or Game.now - swing.at >= SWING_LASTS then
                swings[z] = { at = Game.now, seen = false }
            end
        elseif Game.now - swing.at >= LANDS_AFTER then
            swing.seen = true
            swung += 1
            local x, y, height = Game.position(z.ped)
            local px, py, pz = Game.position(player)
            local felt = Game.now - (blow_at[z] or -math.huge) <= LANDS_AFTER + SAME_BLOW
            if felt or x == nil or px == nil or Game.distance(x, y, height, px, py, pz) > SWING_REACH or not turned_to(z, x, y, px, py) then
                continue
            elseif god then
                landed(z, player, "seen, in god mode")
            else
                unfelt += 1
                local now = health_of(player)
                if unfelt >= UNFELT and expects == nil and now ~= nil and tells(player, now - 1) then
                    unfelt = 0
                    expects = { health = now, at = Game.now + HARM_SHOWS }
                    Zombies.hurt(z, player, 1)
                end
            end
        end
    end
end

Events.on("tick", function()
    if turned_at ~= nil and Game.now - turned_at >= SURELY_DEAD then
        turned_at = nil
        if Outbreak.phase ~= "off" and not Game.dead(you()) then -- god mode; it is lost all the same
            Outbreak.finish("You were infected and turned, so this one is lost", true)
        end
    end
    if Outbreak.phase == "off" or not Infection.on() then
        infected, theirs, health = nil, nil, nil
        return
    end
    local player = you()
    if not Game.exists(player) or Game.dead(player) then
        infected, theirs, health = nil, nil, nil
        return
    end
    if infected ~= nil then
        if Game.now >= infected.till then
            turn(player)
            return
        elseif Game.now >= next_cough then
            next_cough = Game.now + COUGHS
            Sounds.at("cough", player, 0.8)
        end
    end
    if Infection.metered() then
        drain(player)
        if infected == nil and Infection.level() >= HIGH_FROM and Game.now >= next_cough then
            next_cough = Game.now + HIGH_COUGHS
            Sounds.at("cough", player, 0.5)
        end
    else
        last_tick = nil
    end
    if turned_at == nil then
        watch_harm(player)
        watch_grapple(player)
        watch_blows(player)
        watch_swings(player)
    end
end)

local function forget()
    infected, turned_at, theirs, health = nil, nil, nil, nil
    hold, expects, bitten_until = nil, nil, -math.huge
    counted_at = -math.huge
    meter, rose_at, looked_at, last_tick, air = 0, -math.huge, -math.huge, nil, "open"
    table.clear(blow_at)
    table.clear(reach)
    table.clear(swings)
    table.clear(strikes)
    table.clear(came)
end

Events.on("started", function()
    forget()
    saves, logged, blows, holds, close_for = 0, 0, 0, 0, 0
    swung, unfelt, flash, god = 0, 0, nil, false
    next_strike, struck, missed, blocked, nameless = 0, 0, 0, 0, 0
    next_grab, last_near, says_until = 0, -math.huge, -math.huge
    next_cough, fullest = 0, 0
    local told = if by_meter() then TOLD_METER else TOLD
    if Infection.on() and Host.load(told) ~= true and (Outbreak.mode == nil or Outbreak.mode.name ~= "Play as the zombie") then
        local text = UseKey.fill(if by_meter() then "Hits fill your infection meter, fresh air drains it. Full, and you turn. More: {settings}, Difficulty" else "Any hit can infect you now, and then you lose. Change it: {settings}, Difficulty, Combat")
        local function seen()
            Host.save(told, true)
        end
        local warn = (Notices :: any).warn
        if warn ~= nil then
            warn(text, seen) -- stays up until it could be read
        else
            Notices.say(text)
            seen()
        end
    end
end)
Events.on("ended", function()
    if blows + holds > 0 or close_for > 0 then
        Host.log(string.format("infection: %d blows (%d the mod's own, %d more missed, %d blocked) of %d swings and %d grapples in this game, one of them within reach for %.0f s, god mode %s, the game grapples by itself: %s; %s", blows, struck, missed, blocked, swung, holds, close_for, tostring(god), tostring(game_grapples), if Infection.metered() then string.format("the meter was at %.0f%% at most", fullest) else "a chance for each hit"))
    end
    forget()
end)
for _, gone in { "died", "removed" } do
    Events.on(gone, function(z)
        blow_at[z], reach[z], swings[z], strikes[z], came[z] = nil, nil, nil, nil, nil
        if theirs ~= nil and theirs.z == z then
            theirs = nil
        end
    end)
end

-- One of the mod's own strikes: it turns to you, its arm comes at you, and it lands if you are still there.
local function strike(z: Zombies.Zombie, one: Strike, player: string)
    local x, y, height = Game.position(z.ped)
    local px, py, pz = Game.position(player)
    if x == nil or px == nil then
        strikes[z] = nil
        return
    end
    local dx, dy = px - x, py - y
    local far = math.max(math.sqrt(dx * dx + dy * dy), 0.01)
    if far <= STRIKE_REACH * 1.5 then
        local side = if one.left then SHOULDER else -SHOULDER
        Game.call("PED::SET_IK_TARGET", "h,i32,h,i32,v3,i32,i32,i32->", z.ped, if one.left then LEFT_ARM else RIGHT_ARM, Game.NOBODY, -1, px - dy / far * side, py + dx / far * side, pz + SHOULDER_UP, 0, 150, 200)
    end
    if one.landed or Game.now < one.lands then
        return
    end
    one.landed = true
    if Game.distance(x, y, height, px, py, pz) > STRIKE_REACH or not turned_to(z, x, y, px, py) then
        missed += 1
        return
    elseif Game.call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, Host.hash("INPUT_MELEE_BLOCK")) == true and not from_behind(z, player) then
        blocked += 1
        return
    end
    struck += 1
    Sounds.at("hit", player)
    local now = health_of(player)
    if now ~= nil and not safe() then
        local harm = math.floor(math.min(STRIKE_HARM * cfg.inf_harm / 100, math.max(now - lowest(player), 0)) + 0.5)
        if harm > 0 then
            Zombies.hurt(z, player, harm)
        end
    end
    landed(z, player, "the mod's")
end

local function watch_strikes(player: string)
    for z, one in strikes do
        if Game.now > one.lands + PULLS_BACK or not Game.exists(z.ped) or Game.dead(z.ped) or Game.call("PED::IS_PED_RAGDOLL", "h->b", z.ped) == true then
            strikes[z] = nil
        end
    end
    local free = cfg.inf_blows == AUTO and theirs == nil and not Grab.is_held(player) and Game.now >= spared_until and not Game.in_vehicle(player)
    if not free then
        table.clear(strikes)
        return
    end
    local best, longest = nil, 0.0
    for z, at in reach do
        if Game.now - at > A_MOMENT * 1.5 or not fits(z) or not Game.exists(z.ped) or Game.dead(z.ped) then
            reach[z], swings[z], came[z] = nil, nil, nil
            continue
        end
        local since = came[z]
        if since == nil then
            since = Game.now - cfg.inf_every + FIRST_WAIT
            came[z] = since
        end
        since = math.max(since, blow_at[z] or -math.huge)
        local waited = Game.now - since
        if waited >= cfg.inf_every and waited > longest and strikes[z] == nil and swings[z] == nil then
            best, longest = z, waited
        end
    end
    if best ~= nil and Game.now >= next_strike and Game.call("PED::IS_PED_RAGDOLL", "h->b", best.ped) ~= true and Game.call("PED::IS_PED_RAGDOLL", "h->b", player) ~= true then
        next_strike = Game.now + cfg.inf_every / 2
        came[best] = Game.now
        strikes[best] = { lands = Game.now + WINDS_UP, landed = false, left = math.random() < 0.5 }
        local x, y = Game.position(best.ped)
        local px, py = Game.position(player)
        if x ~= nil and px ~= nil then
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", best.ped, math.atan2(x - px, py - y))
        end
    end
    for z, one in strikes do
        strike(z, one, player)
    end
end
Events.on("tick", function()
    if Outbreak.phase ~= "off" and turned_at == nil and Infection.on() then
        local player = you()
        if Game.exists(player) and not Game.dead(player) then
            watch_strikes(player)
        end
    end
end)

-- What stands on the screen now: large, small, whether you are infected, and a color for the large words.
function Infection.sign(): (string?, string, boolean, { number }?)
    if infected ~= nil and Game.now < bitten_until and caught ~= "INFECTED" then
        return caught, "You are infected", true
    elseif infected ~= nil and Infection.metered() then
        return "INFECTED", "You are turning", true
    elseif infected ~= nil then
        return "INFECTED", string.format("You turn in %d s", math.max(math.ceil(infected.till - Game.now), 0)), true
    elseif Game.now < says_until then
        return title, words, false, tone
    elseif hold ~= nil and cfg.inf_says and Game.now < hold.till then
        return "IT HAS YOU", "Trying to push it off", false
    end
    return nil, "", false
end

-- What the meter says: how full it is, the words under it, and the color of its bar. Nothing while it is empty.
function Infection.bar(): (number?, string, { number })
    if Outbreak.phase == "off" or not Infection.metered() or not cfg.inf_bar then
        return nil, "", Look.YELLOW
    end
    local level = if infected ~= nil then FULL else Infection.level()
    if level <= 0 then
        return nil, "", Look.YELLOW
    end
    local high = level >= HIGH_FROM
    local words = if infected ~= nil then "You are turning" elseif Infection.keeper ~= nil then (if level >= 60 then "You need meds" else "") elseif air == "fresh" then "Fresh air clears it" elseif air == "stale" then Infection.stay_in or "Stale air. Get outside" elseif high then "Get to fresh air" else ""
    if air == "stale" and words ~= "" and Outbreak.mode ~= nil and Outbreak.mode.name == "Last Breath" and infected == nil and Infection.keeper == nil then
        words = "Bad air. Get to a pocket"
    end
    return level, words, if high then Look.RED elseif level >= 40 then Look.FIRE else Look.YELLOW
end

local BAR_W, BAR_H = 280, 66 -- the meter
local BAR_LEFT, BAR_LOW = 736, 980 -- how far down it is at the left edge, under the numbers of a runner, or in the middle, at the lower edge
-- Where the meter is: at the left edge, or in the middle when "Menu and messages" says that the left is taken.
function Infection.place(screen: number): (number, number)
    local side = Settings.values.menu_side
    if side == nil or side == "Left" then
        return 24, BAR_LEFT
    end
    return (screen - BAR_W) / 2, BAR_LOW
end

local WIDE, HIGH = 460, 88
local TOP = 560 -- from the top of a screen that is 1080 high, above the sign for a grab
local TURNED_TOP = 300 -- for "YOU TURNED": the game's own "Wasted" is in the middle
local WORDS_H = 28 -- for the line under it
local PULSE = 0.4 -- seconds its edge is red after a hit
local kit = Host.screens
if kit ~= nil then
    Stage.hud(function()
        local since = Game.now - flash_at
        if cfg.inf_flash and flash ~= nil and since < FLASH_FOR and not kit.busy() then
            kit.draw.rect(0, 0, kit.draw.width(), 1080, { flash[1], flash[2], flash[3], FLASH * (1 - since / FLASH_FOR) })
        end
        local level, about, tint = Infection.bar()
        if level ~= nil and not Infection.rests and not kit.busy() then
            local BAR_X, BAR_Y = Infection.place(kit.draw.width())
            local high = BAR_H + (if about ~= "" then WORDS_H else 0)
            if Game.now - rose_at < PULSE then
                kit.draw.rect(BAR_X - 5, BAR_Y - 5, BAR_W + 10, high + 10, Look.RED)
            end
            kit.draw.rect(BAR_X, BAR_Y, BAR_W, high, Look.INK)
            kit.draw.text("INFECTION", BAR_X + 14, BAR_Y + 7, { size = 24, face = "heavy", color = Look.CREAM })
            kit.draw.text(string.format("%d%%", math.ceil(level)), BAR_X + BAR_W - 14, BAR_Y + 7, { size = 24, face = "heavy", color = tint, align = "right" })
            kit.draw.rect(BAR_X + 14, BAR_Y + 40, BAR_W - 28, 14, Look.SAND)
            kit.draw.rect(BAR_X + 14, BAR_Y + 40, (BAR_W - 28) * level / FULL, 14, tint)
            if about ~= "" then
                kit.draw.text(about, BAR_X + 14, BAR_Y + BAR_H - 4, { size = 20, face = "bold", color = if air == "fresh" and infected == nil then Look.FRESH else Look.CREAM })
            end
        end
        local big, small, bad, color = Infection.sign()
        if big == nil or kit.busy() then
            return
        end
        local middle = kit.draw.width() / 2
        local top = if big == "YOU TURNED" then TURNED_TOP else TOP
        kit.draw.rect(middle - WIDE / 2, top, WIDE, HIGH, if bad then Look.RED else Look.INK)
        kit.draw.text(big, middle, top + 8, { size = 34, face = "heavy", color = if bad then Look.CREAM else color or Look.YELLOW, align = "center" })
        kit.draw.text(small, middle, top + 50, { size = 22, face = "bold", color = Look.CREAM, align = "center" })
    end)
else
    Events.on("draw", function()
        local level, about = Infection.bar()
        if level ~= nil then
            Host.box(24, 214, 420, 36, Look.INK, 8)
            Host.text(38, 221, string.format("INFECTION %d%%  %s", math.ceil(level), about), Look.CREAM, 20)
        end
        local big, small = Infection.sign()
        if big ~= nil then
            Host.box(24, 168, 640, 42, Look.INK, 8)
            Host.text(38, 177, big .. " " .. small, Look.YELLOW, 22)
        end
    end)
end

return Infection
end

parts["core/own_prompt"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The game's own button prompts, with our words. Two of them:
--
--   "here": for what the "Do it" key does where you are. It hangs on a body or at a place, shows while you face it, and the
--           game picks the button for it, for a keyboard or a controller. OwnPrompt.offer(...)
--   "free": for getting away from a zombie that has you. It is on the screen wherever you look. OwnPrompt.free()
--
-- Both are asked for again and again, and go away by themselves when nobody does. Our own keys always work as well. What you
-- look at has one prompt, never two: the game's, and our line only when the game has none. The game doesn't say whether it
-- draws one, so when nobody has pressed it after a while it goes, and our line takes over until you turn to something else.
-- "free" is different: until somebody has pressed that kind, our sign stays beside it.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")

local KEPT = "own_prompts"
local STAYS = 0.6 -- seconds after it was last asked for
local AGAIN = 2.0 -- seconds until the next try when the game made none
local LOOKS = 0.5 -- seconds between two looks whether the game still has it
local SAME = 0.6 -- metres it may be off before it is put elsewhere
local MOVES_EVERY = 0.4 -- seconds between two such moves
local COVERS = { here = 6.0, aside = 1.5, free = 1.2 } -- seconds it stands in for our own line, which then comes back
local LOGGED = 12 -- lines in the log for each kind

Settings.switch({ tab = "Keys", key = "own_prompts", label = "The game's own buttons", help = "On what you look at, and to break free. Your keys work as well. Off: only our line.", default = true })

export type Offer = { text: string, ped: string?, x: number?, y: number?, z: number? }

local OwnPrompt = {}

local cfg = Settings.values
local proven: { [string]: boolean } = {} -- the kinds that somebody has pressed, in any game so far
local kept = Host.load(KEPT)
if type(kept) == "table" then
    for kind, yes in kept do
        proven[tostring(kind)] = yes == true
    end
end

type Made = { id: number, kind: string, text: string, ped: string?, x: number, y: number, z: number, since: number, moved: number }

local wanted: Offer?, wanted_till = nil, 0.0
local here: Made? = nil
local next_try, next_check = 0.0, 0.0
local seen_at = 0.0 -- when its place was last on the screen: beside it the game draws nothing
local pressed = false
local ours: Offer? = nil -- what nobody pressed the game's own for, so our line has it now
local OTHER = 2.5 -- metres from there it is something else

local free: number? = nil
local free_till, free_since, free_next = 0.0, 0.0, 0.0

local lines: { [string]: number } = {}
local function note(kind: string, words: string)
    lines[kind] = (lines[kind] or 0) + 1
    if lines[kind] <= LOGGED then
        Host.log("prompts: " .. words)
    end
end

local WHERE = { body = "on a body", place = "at a place", free = "to break free" }

local function works(kind: string)
    note("pressed " .. kind, string.format("the game's own was pressed, %s", WHERE[kind]))
    if not proven[kind] then
        proven[kind] = true
        Host.save(KEPT, proven)
    end
end

local function busy(): boolean
    return Host.phone_has_keys or Host.phone_is_out() or (Host.screens ~= nil and Host.screens.busy())
end

-- What you look at -------------------------------------------------------------------------------------

-- Every frame, or at least twice a second, for as long as the key does this. The last one to ask gets it.
function OwnPrompt.offer(offer: Offer)
    wanted, wanted_till = offer, Game.now + STAYS
end

local function forget()
    if here ~= nil then
        Host.remove_prompt(here.id)
        here = nil
    end
end

local function make(o: Offer)
    local text = string.upper(o.text)
    local kind = if o.ped ~= nil then "body" else "place"
    local id, problem
    if o.ped ~= nil then
        id, problem = Host.new_prompt(o.ped, text)
    else
        id, problem = Host.new_prompt_at(o.x or 0, o.y or 0, o.z or 0, text)
    end
    if id == nil or problem ~= nil then -- a button without words says nothing, so then it is our line
        if id ~= nil then
            Host.remove_prompt(id)
        end
        next_try = Game.now + AGAIN
        note("none", "none of the game's own, so our line: " .. tostring(problem or "this VISE has none"))
        return
    end
    here = { id = id, kind = kind, text = text, ped = o.ped, x = o.x or 0, y = o.y or 0, z = o.z or 0, since = Game.now, moved = Game.now }
    next_check = Game.now + LOOKS
    note("made " .. kind, string.format("asked the game for \"%s\", %s", text, WHERE[kind]))
end

local function look_after_here()
    pressed = false
    local o = wanted
    if o == nil or Game.now > wanted_till or not cfg.own_prompts or Game.now < free_till or busy() then
        wanted, ours = nil, nil
        forget()
        return
    end
    if ours ~= nil then
        if ours.text == o.text and ours.ped == o.ped and Game.distance(ours.x or 0, ours.y or 0, ours.z or 0, o.x or 0, o.y or 0, o.z or 0) < OTHER then
            return
        end
        ours = nil
    end
    local h = here
    if h ~= nil and (h.ped ~= nil or Game.on_screen(h.x, h.y, h.z) ~= nil) then
        seen_at = Game.now
    end
    if h ~= nil and (Game.now - h.since > COVERS.here or Game.now - math.max(h.since, seen_at) > COVERS.aside) and not Host.prompt_pressed(h.id) then
        note("ours", string.format("nobody pressed the game's own for \"%s\", so our line has it", h.text))
        ours = o
        forget()
        return
    end
    if h ~= nil then
        if Host.prompt_pressed(h.id) then
            pressed = true
            h.since = Game.now
            works(h.kind)
            return
        end
        local off = if o.ped ~= nil then 0 else Game.distance(h.x, h.y, h.z, o.x or 0, o.y or 0, o.z or 0)
        if h.ped ~= o.ped or (off > SAME and Game.now - h.moved >= MOVES_EVERY) then
            forget()
        elseif Game.now >= next_check then
            next_check = Game.now + LOOKS
            if not Host.prompt_exists(h.id) then
                note("gone", "the game dropped it, so it is made again")
                forget()
                next_try = Game.now + LOOKS
            end
        end
    end
    h = here
    if h == nil then
        if Game.now >= next_try then
            make(o)
        end
    elseif h.text ~= string.upper(o.text) then
        h.text, h.since = string.upper(o.text), Game.now
        if not Host.prompt_text(h.id, h.text) then
            forget()
        end
    end
end

-- True for one frame when the prompt on what you look at was pressed. core/use_key.luau asks, so it counts as "Do it".
function OwnPrompt.pressed(): boolean
    return pressed
end

-- For the log: "Do it" was pressed with our key although the game's prompt should have been there.
function OwnPrompt.key_used()
    if here ~= nil then
        note("key", string.format("your key was used with the game's own up for %.1f s, %s", Game.now - here.since, WHERE[here.kind]))
    end
end

-- Getting away -----------------------------------------------------------------------------------------

local function forget_free()
    if free ~= nil then
        Host.hide_screen_prompt(free)
        free = nil
    end
end

-- Every frame while one press gets you away. True when the game's prompt for it was pressed.
function OwnPrompt.free(): boolean
    if Game.now > free_till then
        free_since = Game.now
    end
    free_till = Game.now + STAYS
    if not cfg.own_prompts or busy() then
        forget_free()
        return false
    end
    if free == nil then
        if Game.now >= free_next then
            local id, problem = Host.new_screen_prompt("BREAK FREE")
            free = id
            free_next = Game.now + AGAIN
            note(if id ~= nil then "made free" else "none free", if id ~= nil then "asked the game for \"BREAK FREE\"" else "none of the game's own to break free, so our sign: " .. tostring(problem))
        end
        return false
    elseif Host.screen_prompt_pressed(free) then
        works("free")
        return true
    end
    return false
end

-- Whether the game's own prompt stands in for our line right now. `slot` is "here" or "free".
function OwnPrompt.covers(slot: string): boolean
    if slot == "free" then
        return free ~= nil and proven.free == true and Game.now - free_since < COVERS.free
    end
    return here ~= nil -- both kinds have been pressed in the game, on a body and at a place
end

Events.on("tick", function()
    if free ~= nil and Game.now > free_till then
        forget_free()
    end
    look_after_here()
end)

Events.on("unload", function()
    forget()
    forget_free()
end)

return OwnPrompt
end

parts["core/vehicles"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Puts one of the game's vehicles in the world.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")

local LOADS_WITHIN = 10.0 -- seconds
local WHEELS = 0.4 -- metres that the middle of a vehicle may be up without a lift
local KEEP_FOR = 3.0 -- the model stays loaded this long after the game took the request

type Order = { model: string, x: number, y: number, z: number, heading: number, since: number, made_at: number?, on_done: (boolean, any?) -> (), wish: any?, blocked: boolean? }

local Vehicles = {}

local orders: { Order } = {}

-- `on_done` hears whether the game took the request. It appears a moment later, and the game does not say
-- which vehicle it is. The heading is in radians. `wish` is for core/room: how many metres it may go aside when something
-- stands there. `on_done` also gets the order with the place it has now, `blocked` when there was no room at all.
function Vehicles.create(model: string, x: number, y: number, z: number, heading: number, on_done: (boolean, any?) -> (), wish: any?)
    if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) ~= true then
        on_done(false)
        return
    elseif not Game.room("any") then
        on_done(false, { blocked = true })
        return
    end
    Game.call("STREAMING::REQUEST_MODEL", "u64->", Host.model_hash(model))
    table.insert(orders, { model = model, x = x, y = y, z = z, heading = heading, since = Game.now, on_done = on_done, wish = wish })
end

local function release(index: number)
    local o = table.remove(orders, index) :: Order
    Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Host.model_hash(o.model))
end

local not_made = 0
-- True for the last look at this one.
local function step(o: Order): boolean
    if o.made_at ~= nil then
        return Game.now - o.made_at > KEEP_FOR
    end
    local hash = Host.model_hash(o.model)
    if Game.call("STREAMING::HAS_MODEL_LOADED", "u64->b", hash) == true then
        local low, high = buffer.create(16), buffer.create(16)
        Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", hash, low, high)
        local room = if o.wish ~= nil and o.wish.at_once then "go" else require("@/core/joined_extras")("core/room").ready(o, low, high)
        if room == "wait" then
            o.since = Game.now
            return false
        elseif room == "no" then
            o.blocked = true
            o.on_done(false, o)
            return true
        end
        local z = o.z + math.clamp(-buffer.readf32(low, 8) - WHEELS, 0, 3) -- so that a tall one is not made in the road
        local taken: any = nil
        if Host.can_track() then
            local request = Game.call("VISE::_CREATE_VEHICLE_TRACKED", "u64,v3,f32->u32", hash, o.x, o.y, z, o.heading)
            taken = if type(request) == "number" and request > 0 then 1 else 0;
            (o :: any).request = if taken == 1 then request else nil
        else
            taken = Game.call("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", hash, o.x, o.y, z, o.heading)
        end
        if taken == 1 then
            o.made_at = Game.now
            Game.tally["VISE::_CREATE_VEHICLE"] += if (o :: any).request ~= nil then 1 else 0
            if Game.car_made ~= nil then
                (o :: any).car = Game.car_made(o)
            end
            o.on_done(true, o)
            return false
        elseif taken ~= 0 then -- 0 means its queue is full, so ask again
            not_made += 1
            if not_made <= 5 or not_made % 50 == 0 then
                Host.log(string.format("a vehicle wasn't made, answer %s, %s, %d times so far", tostring(taken), o.model, not_made))
            end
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
    local known = if Game.car_at ~= nil then Game.car_at(model, x, y, within) else nil
    if known ~= nil then
        return known
    end
    for _, look in if known_look ~= nil then { known_look } else LOOKS do
        local vehicle = Game.call("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", x, y, z, within, Host.model_hash(model), look)
        if Game.exists(vehicle) then
            if known_look == nil then
                known_look = look
                Host.log(string.format("vehicles are found with %d", look))
            end
            if Game.car_found ~= nil then
                Game.car_found(model, x, y, vehicle)
            end
            return vehicle
        end
    end
    return nil
end

local NO_LIST = 0x10000
local MOST_NEAR = 64

-- The vehicles around you. The list is of the same kind as the one of people; see Game.add_people_near.
local function around(player: string): { string }
    local out = buffer.create(16)
    Game.call("PED::GET_PED_NEARBY_VEHICLES", "h,buf->", player, out)
    local address = buffer.readu32(out, 4) * 4294967296 + buffer.readu32(out, 0)
    local head = if address >= NO_LIST then Host.peek(address, 0x28) else nil
    if head == nil or buffer.readu32(head, 0x10) ~= 16 then
        return {}
    end
    local count = math.min(buffer.readu32(head, 0x08), MOST_NEAR)
    local list = if count > 0 then Host.peek(address + 0x28, count * 16) else nil
    local found = {}
    if list == nil then
        return found
    end
    for i = 0, count - 1 do
        local vehicle = buffer.readstring(list, i * 16, 16)
        if Game.exists(vehicle) then
            table.insert(found, vehicle)
        end
    end
    return found
end

Vehicles.around = around

-- Trailers have no seats, but the game says that somebody sits in them. So they were never taken away, piled up, and with a hundred
-- of them the game made no more vehicles.
local TRAILERS: { [string]: boolean } = {}
for _, model in {
    "0X36A5593334CF0B3A", "0X1D8B67FC5923E749", "0XE629C6719A92536F", "0X2E6077A8514A5F6C", "0X812159B63354BDF5",
    "0X95419D130DB9CFC8", "0X5206C866C9A12887", "0XC6046E50D9AAB079", "0XB237161F01B3A9AD", "0X3D4C96A3B2BD14FE",
    "0X5E5E5958D4AD69D2", "0XE9C20F736C4ECA84", "0X8AB3B730A31FA764", "0X1AE7FB9402B19C09", "0XC7D11853C8F8DDBD",
    "0X4B07DB8965F39AB4", "0X482842F930E9CB85", "0X524EE43F28963650", "0XDB8CB92A4CBA3353", "0X590D9A862B150F3B",
    "0XDDAEB6DEB3F0CBDA", "0XFE29572E616C25AD", "0X7D26ACDBD3BCB481", "0XFD51227D82ADB62F", "0X8FFF5E427EB5B1CE",
    "0X8970C692A0DAE75C", "0X15A062E3FD993486", "0X7B4E1D9F1CB85552",
} do
    TRAILERS[model] = true
end
function Vehicles.is_trailer(vehicle: string): boolean
    return TRAILERS[string.upper(tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", vehicle)))] == true
end

-- Every vehicle there is, from a list that is new. Nil: this VISE hasn't got one.
local lists_all: boolean? = nil
function Vehicles.all(): { string }?
    if lists_all == nil then
        lists_all = Host.has_native("VISE::_POOL_SNAPSHOT") and Host.has_native("VISE::_POOL_SNAPSHOT_AT")
    end
    local many = if lists_all then Game.call("VISE::_POOL_SNAPSHOT", "i32->i32", 1) else nil
    if type(many) ~= "number" or many <= 0 then
        return nil
    end
    local found = {}
    for i = 0, math.min(many, 400) - 1 do
        local vehicle = Game.call("VISE::_POOL_SNAPSHOT_AT", "i32,i32->h", 1, i)
        if Game.exists(vehicle) then
            table.insert(found, vehicle)
        end
    end
    return found
end

-- How many vehicles are around you, and in how many of them somebody sits at the wheel.
function Vehicles.near(player: string): (number, number)
    local all, driven = around(player), 0
    for _, vehicle in all do
        if Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", vehicle, -1) == false then
            driven += 1
        end
    end
    return #all, driven
end

-- How many of those around you are wrecks.
function Vehicles.wrecks(player: string): number
    local wrecks = 0
    for _, vehicle in around(player) do
        if Game.dead(vehicle) then
            wrecks += 1
        end
    end
    return wrecks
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

parts["addons/reserved"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The game has 400 places for people, vehicles and objects that scripts hold on to, its own story included. With all of them
-- taken it stops. So this keeps a list of what we hold, takes our cars away again once you are far off and don't see them, and
-- says when there is no room for more.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")
local Vehicles = require("@/core/joined_rare")("core/vehicles")

local PLACES = 400
-- Up to which we go on. "extra" is for what nobody misses, "any" for what a game needs.
local UP_TO = { extra = 300, zombie = 350, any = 380 }
local STORY = 130 -- places left to the story while nobody can tell how many it takes
local LIST_AT, HAS, IN_USE = 0x7BC4FD8, 0x0C, 0x10 -- where the game keeps the number, in the version that all runners start

local TELLS_EVERY, TELLS_SOON = 60.0, 15.0 -- seconds
local LOOK_EVERY = 1.0
local MOST_CARS = 50 -- above this the ones that wait go sooner
local AWAY, AWAY_SOON = 180.0, 90.0 -- metres from you at which one goes, never where you see it
local LAST_ONE = 400.0 -- and the one you drove last
local TAKEN_WITHIN = 20.0 -- seconds in which whoever asked for a car finds it
local LOST_AFTER = 900.0
local STAYS_FOR = 60 -- looks, one a second, until the log says why one does not go
local MOST_MISSING = 12 -- cars that nobody has found; above that no extra ones are made
local STREAMED = 200.0 -- metres within which looking for one makes sense
local GIVEN_FOR = 5.0 -- seconds until the game has to have let go of something
local A_LOOK = 80 -- things of the list
local MARK, GIVE = "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED"

type Car = { model: string, x: number, y: number, z: number, since: number, next: number, request: number?, vehicle: string?, taken: boolean, waits: boolean, stays: number? }
type Thing = { kind: string?, given: number?, tries: number }

local cars: { Car } = {}
local by: { [string]: Car } = {}
local held: { [string]: Thing } = {}
local order: { string } = {}
local cursor = 0
local searching = false
local refused = 0
local made, went, lost, births, asked = 0, 0, 0, 0, 0
local stuck = { person = 0, vehicle = 0 } :: { [string]: number }
local places: number? = nil
local most, next_look, next_word = 0, 0.0, 5.0
local full = false
local stays_told = 0
Game.cars = cars

-- Cars ---------------------------------------------------------------------------------------------

function Game.car_made(o: any): Car
    local car: Car = { model = o.model, x = o.x, y = o.y, z = o.z, since = Game.now, next = Game.now + 3, request = o.request, vehicle = nil, taken = false, waits = false }
    table.insert(cars, car)
    made += 1
    asked += if car.request ~= nil then 1 else 0
    return car
end

-- One that VISE has told us of, for whoever looks for it there.
function Game.car_at(model: string, x: number, y: number, within: number): string?
    if searching then
        return nil
    end
    for _, car in cars do
        if car.vehicle ~= nil and car.model == model and Game.distance(x, y, 0, car.x, car.y, 0) <= within and Game.exists(car.vehicle) then
            car.taken, car.waits = true, false
            return car.vehicle
        end
    end
    return nil
end

-- Somebody has found one: it is the one that was made closest to there and has not been found yet.
function Game.car_found(model: string, x: number, y: number, vehicle: string)
    local car: Car? = by[vehicle]
    if car == nil then
        local near = 30.0
        for _, one in cars do
            local far = if one.vehicle == nil and one.model == model then math.max(math.abs(one.x - x), math.abs(one.y - y)) else math.huge
            if far < near then
                car, near = one, far
            end
        end
        if car == nil then
            return
        end
        if births < 3 then
            births += 1
            Host.log("reserved: a car we made is " .. (if Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", vehicle) == true then "ours from the start" else "not ours by itself"))
        end
        car.vehicle, by[vehicle] = vehicle, car
    end
    if not searching then
        (car :: Car).taken, (car :: Car).waits = true, false
    end
end

-- Instead of giving a car of ours back: it stays where it is until you are far off. False when it is none of ours.
function Game.car_waits(vehicle: string): boolean
    local car = by[vehicle]
    if car == nil then
        return false
    end
    car.taken, car.waits = false, true
    return true
end

-- How many of ours there are, those that wait included.
function Game.cars_held(): number
    return #cars
end

-- How many wait within so many metres.
function Game.cars_waiting(x: number, y: number, within: number): number
    local many = 0
    for _, car in cars do
        if car.waits and Game.distance(x, y, 0, car.x, car.y, 0) <= within then
            many += 1
        end
    end
    return many
end

local function forget(i: number)
    local car = table.remove(cars, i) :: Car
    if car.vehicle ~= nil then
        by[car.vehicle] = nil
    end
end

local function seen(x: number, y: number, z: number): boolean
    return Game.call("CAMERA::IS_SPHERE_VISIBLE", "v3,f32->b", x, y, z, 4.0) ~= false
end

-- The game crashes when one goes that somebody sits in. Only seats that it has: any other counts as not free.
local function is_empty(vehicle: string): boolean
    if Vehicles.is_trailer(vehicle) then
        return true
    end
    local passengers = Game.call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", vehicle)
    if type(passengers) ~= "number" or passengers < 0 or passengers > 15 then
        return false
    end
    for seat = -1, passengers - 1 do
        if Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", vehicle, seat) == false and Game.exists(Game.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", vehicle, seat)) then -- a trailer has no wheel, and says it is taken
            return false
        end
    end
    return true
end

local function take_away(vehicle: string)
    Game.call(MARK, "h,b,b->", vehicle, true, true)
    local handle = buffer.create(16)
    buffer.writestring(handle, 0, vehicle, 16)
    Game.gone[vehicle] = true
    Game.call("VEHICLE::DELETE_VEHICLE", "buf->", handle)
    went += 1
end

local function give(entity: string)
    local handle = buffer.create(16)
    buffer.writestring(handle, 0, entity, 16)
    Game.call(GIVE, "buf->", handle)
end

-- VISE says which car it was, a moment after it was asked for. An old VISE can't, and then it has to be looked for.
local function hear()
    asked = 0
    for i = #cars, 1, -1 do
        local car = cars[i]
        if car.request ~= nil then
            local state, vehicle = Game.call("VISE::_CREATE_RESULT", "u32->i32,h", car.request)
            if state == 1 and Game.now - car.since < LOST_AFTER then
                asked += 1
                continue
            end
            Game.call("VISE::_CREATE_RELEASE", "u32->b", car.request) -- only the number, not the car
            car.request = nil
            if state == 2 and Game.exists(vehicle) and by[vehicle] == nil then
                if car.vehicle ~= nil then
                    by[car.vehicle] = nil -- another one of this kind stood there
                end
                Game.call(MARK, "h,b,b->", vehicle, true, true)
                car.vehicle, by[vehicle] = vehicle, car
            elseif state == 3 and car.vehicle == nil then
                refused += 1;
                (car :: any).failed = true
                forget(i)
            end
        end
    end
end

-- One that nobody has found yet: first where it was put, then around it, then among all that are near you.
local function search(car: Car, player: string)
    searching = true
    local age = Game.now - car.since
    for _, within in if age < 10 then { 6.0 } else { 6.0, 20.0 } do
        local vehicle = Vehicles.find(car.model, car.x, car.y, car.z, within)
        if vehicle ~= nil and by[vehicle] == car then
            break
        end
    end
    if car.vehicle == nil and age >= 10 then
        local model = string.upper(tostring(Host.model_hash(car.model)))
        for _, vehicle in Vehicles.around(player) do
            if by[vehicle] == nil and Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", vehicle) == true and string.upper(tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", vehicle))) == model then
                car.vehicle, by[vehicle] = vehicle, car
                break
            end
        end
    end
    searching = false
    if car.vehicle ~= nil then
        Game.call(MARK, "h,b,b->", car.vehicle, true, true)
    end
end

local function look_at_cars(player: string)
    local px, py = Game.position(player)
    if px == nil then
        return
    end
    local mine = if Game.in_vehicle(player) then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else nil
    local last = Game.call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
    local away = if #cars > MOST_CARS or not Game.room("extra") then AWAY_SOON else AWAY
    local furthest, far_off = nil :: Car?, away
    for i = #cars, 1, -1 do
        local car = cars[i]
        local vehicle = car.vehicle
        if vehicle == nil then
            local age = Game.now - car.since
            car.waits = car.waits or age > TAKEN_WITHIN
            if age > LOST_AFTER then
                lost += 1
                forget(i)
            elseif car.request == nil and age > 3 and Game.now >= car.next and Game.distance(px, py, 0, car.x, car.y, 0) < STREAMED then
                car.next = Game.now + (if age < 60 then 3 else 15)
                search(car, player)
            end
        elseif not Game.exists(vehicle) then
            forget(i)
        else
            local x, y, z = Game.position(vehicle)
            if x ~= nil then
                car.x, car.y, car.z = x, y, z
                local far = Game.distance(px, py, 0, x, y, 0)
                if car.waits and vehicle ~= mine and far > far_off then
                    local why = if vehicle == last and far <= LAST_ONE then "the one you drove last" elseif seen(x, y, z) then "in sight" elseif not is_empty(vehicle) then "somebody sits in it" else nil
                    if why == nil then
                        furthest, far_off = car, far
                    else
                        car.stays = (car.stays or 0) + 1
                        if car.stays == STAYS_FOR and stays_told < 10 then
                            stays_told += 1
                            Host.log(string.format("reserved: a car %.0f m away should go, but stays: %s", far, why))
                        end
                    end
                end
            end
        end
    end
    local at = if furthest ~= nil then table.find(cars, furthest) else nil -- its number may have changed, when others went
    if at ~= nil then -- one at a time
        local vehicle = cars[at].vehicle :: string
        forget(at)
        take_away(vehicle)
    end
end

-- Everything else ----------------------------------------------------------------------------------

function Game.marked(entity: any)
    if not Game.valid(entity) then
        return
    end
    local thing = held[entity]
    if thing == nil then
        held[entity] = { kind = nil, given = nil, tries = 0 }
        table.insert(order, entity)
    else
        thing.given, thing.tries = nil, 0
    end
end

function Game.given(entity: string)
    local thing = held[entity]
    if thing ~= nil and thing.given == nil then
        thing.given = Game.now
    end
end

local function kind_of(entity: string): string
    if by[entity] ~= nil or Game.call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", entity) == true then
        return "vehicle"
    end
    return if Game.call("ENTITY::IS_ENTITY_A_PED", "h->b", entity) == true then "person" else "object"
end

-- Whether the game still holds what we gave back. If so it is given back once more, and somebody far off is taken away.
local function check(entity: string, thing: Thing, player: string): boolean
    if Game.now - (thing.given :: number) < GIVEN_FOR then
        return true
    end
    local kind = thing.kind :: string
    -- An object that isn't ours any more is never asked about: the game stopped while its objects were being asked.
    if kind == "object" or Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", entity) ~= true then
        return false
    end
    if thing.tries == 0 then
        stuck[kind] += 1
        if stuck[kind] <= 3 then
            Host.log("reserved: a " .. kind .. " was given back, but the game still holds it")
        end
    end
    thing.tries += 1
    thing.given = Game.now + thing.tries * GIVEN_FOR
    local tries = thing.tries
    if tries <= 2 then
        Game.call(MARK, "h,b,b->", entity, true, true)
        give(entity)
    elseif kind == "person" then
        local x, y, z = Game.position(entity)
        local px, py = Game.position(player)
        if x ~= nil and px ~= nil and Game.distance(x, y, 0, px, py, 0) > AWAY_SOON and not seen(x, y, z) and not Game.in_vehicle(entity) then
            Game.delete_ped(entity)
            return false
        end
    end
    thing.given, thing.tries = Game.now + tries * GIVEN_FOR, tries -- the mark above has emptied these
    return true
end

local function sweep(player: string)
    for _ = 1, math.min(A_LOOK, #order) do
        cursor = if cursor >= #order then 1 else cursor + 1
        local entity = order[cursor]
        local thing = held[entity]
        local stays = not Game.gone[entity] and Game.exists(entity)
        if stays then
            thing.kind = thing.kind or kind_of(entity)
            if thing.given ~= nil then
                stays = check(entity, thing, player)
            end
        end
        if not stays then
            held[entity] = nil
            order[cursor] = order[#order]
            order[#order] = nil
            cursor -= 1
        end
    end
end

-- How full it is -----------------------------------------------------------------------------------

local list_at: number? = nil

-- How many of the places are taken, or nil in a version of the game where the number is somewhere else.
local function in_use(): number?
    if list_at == nil then
        local base = tonumber(Game.call("VISE::_GAME_IMAGE_BASE", "->u64") or 0)
        list_at = if base ~= nil and base > 0 then base + LIST_AT else 0
    end
    local where = if (list_at :: number) > 0 then Host.peek(list_at :: number, 8) else nil
    local address = if where ~= nil then buffer.readu32(where, 4) * 4294967296 + buffer.readu32(where, 0) else 0
    local head = if address > 0x10000 and address < 2 ^ 47 then Host.peek(address, 0x18) else nil
    if head == nil or buffer.readu32(head, HAS) ~= PLACES or buffer.readu32(head, IN_USE) > PLACES then
        return nil
    end
    return buffer.readu32(head, IN_USE)
end

-- What sits in the places, for the log. Only reads memory and asks the game nothing, all of it in one frame, so nothing in the list
-- can go away meanwhile. Does nothing where the list looks different.
local A_PLACE, A_READ = 120, 4096 -- bytes; more than that VISE doesn't read at once
local THING, KIND, MARKED, MODEL_DATA, MODEL = 0x68, 0x30, 0xE8, 0x20, 0x60
local KIND_NAMES = { [2] = "cars", [3] = "people", [4] = "objects" }
local model_names: { [string]: string } = {}
do
    local hash = Host.model_hash
    Host.model_hash = function(name: string): any
        local model = hash(name)
        model_names[string.upper(tostring(model))] = name
        return model
    end
end

local function pointer(b: buffer, at: number): number?
    local address = buffer.readu32(b, at + 4) * 4294967296 + buffer.readu32(b, at)
    return if address > 0x10000 and address < 2 ^ 47 then address else nil
end

local function read(address: number, size: number): buffer?
    local all = buffer.create(size)
    for at = 0, size - 1, A_READ do
        local part = Host.peek(address + at, math.min(A_READ, size - at))
        if part == nil then
            return nil
        end
        buffer.copy(all, at, part)
    end
    return all
end

type Contents = { taken: number, kinds: { [string]: number }, loose: { [string]: number }, models: { [string]: { [string]: number } } }

local function contents(): Contents?
    local where = if (list_at or 0) > 0 then Host.peek(list_at :: number, 8) else nil
    local list = if where ~= nil then pointer(where, 0) else nil
    local head = if list ~= nil then Host.peek(list, 0x30) else nil
    if head == nil or buffer.readu32(head, 0x08) ~= A_PLACE or buffer.readu32(head, HAS) ~= PLACES then
        return nil
    end
    local first, marks_at = pointer(head, 0x00), pointer(head, 0x28)
    local marks = if marks_at ~= nil then read(marks_at, PLACES * 4) else nil
    local all = if first ~= nil and marks ~= nil then read(first, PLACES * A_PLACE) else nil
    if all == nil then
        return nil
    end
    local found: Contents = { taken = 0, kinds = {}, loose = {}, models = {} }
    local seen_models: { [number]: string } = {}
    for i = 0, PLACES - 1 do
        if bit32.band(buffer.readu32(marks :: buffer, i * 4), 0x1FFFF) ~= 0x1FFFF then
            continue -- a free one can still hold an old address
        end
        found.taken += 1
        local at = pointer(all, i * A_PLACE + THING)
        local thing = if at ~= nil then Host.peek(at, MARKED + 4) else nil
        local kind = if thing ~= nil then KIND_NAMES[buffer.readu8(thing, KIND)] or "others" else "empty"
        found.kinds[kind] = (found.kinds[kind] or 0) + 1
        if thing == nil then
            continue
        end
        if bit32.band(buffer.readu32(thing, MARKED), 0x380000) ~= 0x180000 then
            found.loose[kind] = (found.loose[kind] or 0) + 1
        end
        local data = pointer(thing, MODEL_DATA)
        if data ~= nil then
            local model = seen_models[data]
            if model == nil then
                local number = Host.peek(data + MODEL, 8)
                model = if number ~= nil then string.format("0X%08X%08X", buffer.readu32(number, 4), buffer.readu32(number, 0)) else "unknown"
                model = model_names[model] or model
                seen_models[data] = model
            end
            local many = found.models[kind] or {}
            found.models[kind] = many
            many[model] = (many[model] or 0) + 1
        end
    end
    return found
end

local function most_of(models: { [string]: number }?, lines: number): string
    local list = {}
    for model, n in models or {} do
        table.insert(list, { model = model, n = n })
    end
    table.sort(list, function(a, b)
        return a.n > b.n or a.n == b.n and a.model < b.model
    end)
    local words = {}
    for i = 1, math.min(lines, #list) do
        table.insert(words, list[i].n .. " x " .. list[i].model)
    end
    return if #words > 0 then table.concat(words, ", ") else "none"
end

local lists_failed = 0

local function tell_contents()
    if places == nil or lists_failed >= 3 then
        return
    end
    local now = in_use()
    local c = contents()
    if c == nil or now == nil or c.taken ~= now then
        lists_failed += 1
        Host.log("reserved: what is in the places can't be read, " .. (if c == nil then "the list looks different" else string.format("%d marked, but %s in use", c.taken, tostring(now))))
        return
    end
    local k, l = c.kinds, c.loose
    Host.log(string.format("reserved: in the places are %d people, %d cars, %d objects, %d others, %d empty; no longer reserved but still in one: %d people, %d cars, %d objects",
        k.people or 0, k.cars or 0, k.objects or 0, k.others or 0, k.empty or 0, l.people or 0, l.cars or 0, l.objects or 0))
    Host.log("reserved: objects in them: " .. most_of(c.models.objects, 10))
    Host.log("reserved: people in them: " .. most_of(c.models.people, 4) .. "; cars: " .. most_of(c.models.cars, 4))
end

local function ours(): (number, number, number, number)
    local people, vehicles, objects, waiting = 0, #cars, 0, 0
    for entity, thing in held do
        if thing.kind == "person" then
            people += 1
        elseif thing.kind == "vehicle" and by[entity] == nil then
            vehicles += 1
        end
    end
    for _, car in cars do
        waiting += if car.waits then 1 else 0
    end
    objects = math.max(0, Game.tally["VISE::_CREATE_OBJECT"] - Game.tally["OBJECT::DELETE_OBJECT"])
    return people, vehicles, objects, waiting
end

function Game.room(what: string): boolean
    local up_to = UP_TO[what]
    if what == "extra" then
        local missing = 0
        for _, car in cars do
            missing += if car.vehicle == nil then 1 else 0
        end
        if missing >= MOST_MISSING then
            return false
        end
    end
    if places ~= nil then
        return places < up_to
    end
    local people, vehicles, objects = ours()
    return people + vehicles + objects < up_to - STORY
end

local function tell()
    local people, vehicles, objects, waiting = ours()
    local not_found = 0
    for _, car in cars do
        not_found += if car.vehicle == nil then 1 else 0
    end
    Host.log(string.format(
        "reserved: %s of %d places in use, %d at most so far; ours are %d people, %d cars (%d wait, %d not found), %d objects",
        if places ~= nil then tostring(places) else "unknown", PLACES, most, people, vehicles, waiting, not_found, objects
    ))
    Host.log(string.format("reserved: %d cars made, %d taken away, %d never came, %d never found; given back but still held: %d people, %d vehicles", made, went, refused, lost, stuck.person, stuck.vehicle))
    tell_contents()
end

-- For the tests, and only by the button: which people and cars in the whole game are reserved, and how many of them we know. A
-- slice a frame, each from a list that is new, because the game crashes when it is asked about somebody who has gone. Objects
-- are left out: the game stopped when they were asked about. What people and cars don't take is theirs.
local KINDS = { [0] = "person", [1] = "vehicle" }
local SLICE = 400
local count: any = nil

local function start_count()
    count = { kind = 0, at = 0, all = 0, known = 0, before = 0, models = {} }
end

local function count_all()
    local c = count
    local many = Game.call("VISE::_POOL_SNAPSHOT", "i32->i32", c.kind)
    many = if type(many) == "number" then many else 0
    for i = c.at, math.min(c.at + SLICE, many) - 1 do
        local entity = Game.call("VISE::_POOL_SNAPSHOT_AT", "i32,i32->h", c.kind, i)
        if Game.exists(entity) and Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", entity) == true then
            c.all += 1
            if held[entity] ~= nil or by[entity] ~= nil then
                c.known += 1
            end
            local model = tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", entity))
            c.models[model] = (c.models[model] or 0) + 1
        end
    end
    c.at += SLICE
    if c.at < many then
        return
    end
    local names = {}
    for model, n in c.models do
        table.insert(names, { model = model, n = n })
    end
    table.sort(names, function(a, b)
        return a.n > b.n
    end)
    local words = {}
    for i = 1, math.min(6, #names) do
        table.insert(words, names[i].n .. " x " .. names[i].model)
    end
    Host.log(string.format("reserved: in the whole game %d of %d are reserved, kind %s, %d of them known to us; most: %s", c.all, many, KINDS[c.kind], c.known, table.concat(words, ", ")))
    if c.kind == 0 then
        count = { kind = 1, at = 0, all = 0, known = 0, before = c.all, models = {} }
        return
    end
    count = nil
    local taken = in_use()
    if taken ~= nil then
        Host.log(string.format("reserved: %d of %d places in use, so about %d are objects", taken, PLACES, math.max(0, taken - c.before - c.all)))
    end
end

Settings.action({ tab = "Testing", key = "reserved_now", label = "Count what is reserved", help = "People and cars that scripts hold on to. The numbers go into the log.", run = function()
    start_count()
    tell()
end })

Events.on("tick", function()
    if count ~= nil then
        count_all()
    end
    if asked > 0 then
        hear()
    end
    if Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    places = in_use()
    most = math.max(most, places or 0)
    look_at_cars(player)
    sweep(player)
    local room = Game.room("extra")
    if room == full then
        full = not room
        Host.log(if full then "reserved: getting full, or too many cars not found, so nothing extra is made for now" else "reserved: there is room again")
        next_word = Game.now
    end
    if Game.now >= next_word then
        next_word = Game.now + (if full then TELLS_SOON else TELLS_EVERY)
        tell()
    end
end)

-- Whatever a game had stays in the street until you have gone.
Events.on("ended", function()
    for _, car in cars do
        car.taken, car.waits = false, true
    end
end)

Events.on("unload", function()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    for i = #cars, 1, -1 do
        local vehicle, x, y, z = cars[i].vehicle, cars[i].x, cars[i].y, cars[i].z
        forget(i)
        if vehicle ~= nil and Game.exists(vehicle) then
            local px, py = Game.position(player)
            if px ~= nil and Game.distance(px, py, 0, x, y, 0) > AWAY_SOON and not seen(x, y, z) and is_empty(vehicle) then
                take_away(vehicle)
            else
                give(vehicle)
            end
        end
    end
end)

return { cars = cars, held = held, tell = tell, places = function() return places end }
end

parts["addons/vice_breeze"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: every can and every machine of Vice Breeze looks like Vice Breeze. The game has no such can, and a mod cannot add
-- one, so our picture is drawn where the game's own can or ice box stands. The pictures are in assets/can.png: the can in
-- one color for the power-ups, the can, the bad can, and below them the sign.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Objects = require("@/core/joined_2")("core/objects")
local Settings = require("@/core/joined_base")("core/settings")
local Stage = require("@/core/joined_base")("ui/stage")

local SHEET = "@/assets/can.png"
local CAN = { 0.25, 0, 0.5, 0.5 }
local SIGN = { 0, 270 / 512, 0.5, 494 / 512 }
local SIGN_SHAPE = 224 / 512 -- how high it is for how wide
local MOST = 8 -- pictures at once
local LOOK_EVERY = 0.3
local FADE = 0.2 -- the last part of the way, in which it fades
local CAN_FROM, SIGN_FROM = 35.0, 60.0 -- metres
local CAN_HIGH, SIGN_HIGH = 0.5, 0.75 -- metres in the world. The can is large enough to hide the game's own
local CAN_SIZE, SIGN_SIZE = { 34, 230 }, { 26, 210 } -- dots high, on a screen of 1080
local CAN_UP = 0.22 -- metres from the ground to its middle
local TOP = 1.9 -- metres to the top of a machine that the game says nothing about
local OVER = 0.15
local IN_THE_WAY = 1 + 2 + 16 + 256 -- the city, vehicles, objects and plants; not people, who would make it flicker
local ITSELF = 1.2 -- metres: what is hit this close to the picture is the thing itself

Settings.switch({ tab = "Display", key = "breeze_labels", label = "Vice Breeze pictures", help = "Our can and our sign on the cans and machines in the world. Off: the game's own cans and ice boxes.", default = true })

local cfg = Settings.values
local kit = Host.screens
local shown: { any } = {}
local tops: { [string]: number } = {}
local next_look = 0.0
local told = false

local function top_of(model: string): number
    if tops[model] == nil then
        local low, high = buffer.create(16), buffer.create(16)
        Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", Host.model_hash(model), low, high)
        local top = buffer.readf32(high, 8) -- from its own zero point
        tops[model] = if top > 0.4 and top < 4 then top else TOP
    end
    return tops[model]
end

-- How high the middle of the picture is, from the ground.
local function middle_of(what: string, model: string): number
    return if what == "sign" then top_of(model) + OVER + SIGN_HIGH / 2 else CAN_UP
end

-- Whether something stands between the camera and the picture. `but` is you, or what you sit in.
local function is_hidden(cx: number, cy: number, cz: number, s: any, but: string): boolean
    local z = s.z + s.up
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", cx, cy, cz, s.x, s.y, z, IN_THE_WAY, but, 7)
    if type(test) ~= "number" or test == 0 then
        return false
    end
    local hit, at, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    if Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, at, normal, entity, false) ~= 2 or buffer.readi32(hit, 0) == 0 then
        return false
    end
    return Game.distance(buffer.readf32(at, 0), buffer.readf32(at, 4), buffer.readf32(at, 8), s.x, s.y, z) > ITSELF
end

-- Which ones to draw. What stands in front of them hides them.
local function look()
    table.clear(shown)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y, z = Game.position(player)
    local cx, cy, cz = Game.line_of_sight()
    if x == nil or cx == nil then
        return
    end
    for object, what in Objects.branded do
        if object.handle == nil or not Game.exists(object.handle) then
            continue
        end
        local ox, oy, oz = Game.position(object.handle)
        if ox == nil then
            continue
        end
        local from = if what == "sign" then SIGN_FROM else CAN_FROM
        local away = Game.distance(x, y, z, ox, oy, oz)
        if away < from then
            table.insert(shown, { what = what, x = ox, y = oy, z = oz, away = away, from = from, model = object.model, up = middle_of(what, object.model) })
        end
    end
    table.sort(shown, function(a, b)
        return a.away < b.away
    end)
    local but = if Game.in_vehicle(player) then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else player
    for i = #shown, 1, -1 do
        if i > MOST or is_hidden(cx, cy, cz, shown[i], if Game.valid(but) then but else player) then
            table.remove(shown, i)
        end
    end
end

Events.on("tick", function()
    if kit == nil or not cfg.breeze_labels or next(Objects.branded) == nil then
        if #shown > 0 then
            table.clear(shown)
        end
        return
    end
    if Game.now >= next_look or Game.now < next_look - LOOK_EVERY then
        next_look = Game.now + LOOK_EVERY
        look()
    end
end)

Events.on("unload", function()
    table.clear(shown)
end)

if kit ~= nil then
    Stage.hud(function()
        if #shown == 0 or kit.busy() then
            return
        end
        local sheet = kit.draw.picture(SHEET)
        if sheet == nil then
            return
        end
        local width = kit.draw.width()
        for i = #shown, 1, -1 do -- the nearest one last, so that it is in front
            local s = shown[i]
            local sign = s.what == "sign"
            local tall = if sign then SIGN_HIGH else CAN_HIGH
            local middle = s.z + s.up
            local sx, sy = Game.on_screen(s.x, s.y, middle)
            local _, above = Game.on_screen(s.x, s.y, middle + tall / 2)
            if sx == nil or above == 0 then
                continue
            end
            local size = if sign then SIGN_SIZE else CAN_SIZE
            local high = math.clamp(math.abs(sy - above) * 2 * 1080, size[1], size[2])
            local wide = if sign then high / SIGN_SHAPE else high
            local alpha = math.clamp((s.from - s.away) / (s.from * FADE), 0, 1)
            kit.draw.image(sheet, sx * width - wide / 2, sy * 1080 - high / 2, wide, high, { 255, 255, 255, alpha }, if sign then SIGN else CAN)
            if not told then
                told = true
                Host.log("vice breeze: the first picture is up, over " .. s.model)
            end
        end
    end)
end

return { shown = shown }
end

parts["core/trailers"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Trailers of the host's traffic. They came as loose vehicles, stood on their legs and were pushed along the road, which made them
-- jump. The host names the truck of each one, in the word where a car has its driver: "t30" for number 30 of the city, "f0" for the
-- truck a player drives. Here they go with the copy of that truck, and only the truck is driven.

local City = require("@/core/shared_city")("core/shared_city")
local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local StandIn = require("@/core/joined_quests")("core/stand_in")
local Vehicles = require("@/core/joined_rare")("core/vehicles")

local IS, OF = "VEHICLE::IS_VEHICLE_ATTACHED_TO_TRAILER", "VEHICLE::GET_VEHICLE_TRAILER_VEHICLE"
local LEGS = "VEHICLE::SET_TRAILER_LEGS_RAISED"
local LOOKS_EVERY, KNOWN_FOR = 1.0, 5.0 -- seconds
local SOFTLY = 12.0 -- of the way a second
local function turn(from: number, to: number): number
    return math.atan2(math.sin(to - from), math.cos(to - from))
end

local Trailers = { on = true, hitched = 0 } -- each player's own setting; for the log and the checks
type Pull = { truck: string, seen: number }
local pulls: { [string]: Pull } = {} -- the host: which truck pulls it
type Tie = { truck: string, at: number, x: number, y: number, z: number, h: number, p: number, r: number, free: number? }
local ties: { [string]: Tie } = {} -- a friend: by trailer
local next_look = 0.0

local function has(): boolean
    return Host.has_native(IS) and Host.has_native(OF)
end

-- The host -------------------------------------------------------------------------------------------------

local function look_at(truck: string?)
    if truck == nil or not Game.exists(truck) or Game.call(IS, "h->b", truck) ~= true then
        return
    end
    local out = buffer.create(16)
    if Game.call(OF, "h,buf->b", truck, out) == true then
        local trailer = buffer.readstring(out, 0, 16)
        if trailer ~= truck and Game.exists(trailer) then
            pulls[trailer] = { truck = truck, seen = Game.now }
        end
    end
end

local function mine(): string?
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    return if Game.exists(player) and Game.in_vehicle(player) then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else nil
end

StandIn.pulled_by = function(trailer: string): string?
    local pull = pulls[trailer]
    if pull == nil or Game.now - pull.seen > KNOWN_FOR then
        return nil
    end
    local one = City.shared[pull.truck]
    if one ~= nil then
        return "t" .. one.id
    elseif pull.truck == mine() then
        return "f" .. Coop.slot
    end
    for slot, body in StandIn.list do
        if body.ride ~= nil and body.ride.vehicle == pull.truck then
            return "f" .. slot
        end
    end
    return nil
end

-- A friend -------------------------------------------------------------------------------------------------

local function truck_of(copy: any): (string?, any)
    local how, number = string.match(copy.what, ",([tf])(%d+)$")
    local truck, other = nil, nil
    if how == "t" then
        other = City.copies[tonumber(number) :: number]
        truck = if other ~= nil and other.car and not other.glides then other.vehicle else nil
    elseif how == "f" then
        local body = StandIn.list[tonumber(number) :: number]
        truck = if body ~= nil and body.ride ~= nil and body.ride.ready then body.ride.vehicle elseif tonumber(number) == Coop.slot then mine() else nil
    end
    return if truck ~= nil and Game.exists(truck) then truck else nil, other
end

local function untie(trailer: string)
    local tie = ties[trailer]
    ties[trailer] = nil
    if tie ~= nil and Game.exists(trailer) then
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", trailer, false)
    end
end

-- True: it goes with its truck, and nobody else has to move it. The game's own hitch put it some 7 metres too far forward, under
-- the cab. So each frame it is put where it is behind the host's truck, seen from where that truck is here.
StandIn.follows = function(copy: any, vehicle: string, x: number, y: number): boolean
    local truck, other = nil, nil
    if Trailers.on and copy.driver == nil and has() then
        truck, other = truck_of(copy)
    end
    local t = ties[vehicle]
    if t ~= nil and t.truck ~= truck then
        untie(vehicle)
        t = nil
    end
    if truck == nil or truck == vehicle then
        return false
    end
    local tx, ty, tz = Game.position(truck)
    if tx == nil then
        return false
    end
    local rx, ry, rz = x - tx, y - ty, copy.up - tz
    if other ~= nil and other.tx ~= nil then
        rx, ry, rz = x - other.tx, y - other.ty, copy.up - other.up
    end
    if t == nil then
        t = { truck = truck, at = 0.0, x = rx, y = ry, z = rz, h = copy.h, p = copy.pitch, r = copy.roll }
        ties[vehicle] = t
        Trailers.hitched += 1
        Host.step("step: trailer " .. copy.id .. " goes with its truck")
        if Host.has_native(LEGS) then
            Game.call(LEGS, "h->", vehicle)
        end
    end
    local since = Game.now - t.at
    if since > 0.5 then -- new, or back from far away, where it was moved in another way
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", vehicle, true)
        t.x, t.y, t.z, t.h, t.p, t.r = rx, ry, rz, copy.h, copy.pitch, copy.roll
    end
    t.at = Game.now
    local part = math.min(since * SOFTLY, 1) -- the host's words come some times a second, and the steps between them are not to be seen
    t.x, t.y, t.z = t.x + (rx - t.x) * part, t.y + (ry - t.y) * part, t.z + (rz - t.z) * part
    t.h, t.p, t.r = t.h + turn(t.h, copy.h) * part, t.p + turn(t.p, copy.pitch) * part, t.r + turn(t.r, copy.roll) * part
    if Game.now >= (t.free or 0) then -- false: until it is said anew. For one frame only, the truck still ran into it and stood
        t.free = Game.now + 1
        Game.call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", truck, vehicle, false)
        Game.call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", vehicle, truck, false)
    end
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", vehicle, tx + t.x, ty + t.y, tz + t.z, false, false, false, 0.0)
    Game.call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", vehicle, t.p, t.r, turn(0, t.h), 2, true)
    return true
end

Events.on("tick", function()
    if not Coop.is_on() or Game.now < next_look then
        return
    end
    next_look = Game.now + LOOKS_EVERY
    if Coop.state == "hosting" and has() then
        for vehicle, one in City.shared do
            if one.kind == "c" and not Vehicles.is_trailer(vehicle) then
                look_at(vehicle)
            end
        end
        look_at(mine())
        for _, body in StandIn.list do
            look_at(if body.ride ~= nil then body.ride.vehicle else nil)
        end
    end
    for trailer, pull in pulls do
        if Game.now - pull.seen > KNOWN_FOR then
            pulls[trailer] = nil
        end
    end
    for trailer in ties do
        if not Game.exists(trailer) then
            ties[trailer] = nil
        end
    end
end)
Coop.on("bodies", function(options: any)
    if type(options.trailers) == "boolean" then
        Trailers.on = options.trailers
    end
end)
local function forget()
    for trailer in table.clone(ties) do
        untie(trailer)
    end
    table.clear(pulls)
end
Coop.on("over", forget)
Events.on("unload", forget)
return Trailers
end

parts["base/indoors"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: walking about inside the RV of a camp. It is furnished, but solid for people. So an unseen floor and unseen walls
-- are put into it, and it stops being solid for you alone, one frame at a time. How that is done and the measured places
-- follow Immersive Camping, Copyright (c) 2026 Zlizz3R, MIT License: see licenses/Fair-Profile.txt, further down.
--
-- A place in it is given the way the RV sees it: metres to its right, toward its front, and up.

local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Objects = require("@/core/joined_2")("core/objects")
local Rv = require("@/core/joined_base")("base/rv")

local MODEL = "journey" -- the only one that was measured
local MAT, BOX, UP = "prop_am_gym_mat_01a", "prop_am_cabinet_filing_04a", math.pi / 2
-- model, place, turned about x and about z. A mat is 2.46 by 1.24 m: lying it is the floor, on its edge a wall. A cabinet
-- fills an armchair. The last three are what you see: a mattress and two pillows.
local PARTS = {
    { MAT, -0.36, -0.12, 0.11, 0, UP }, { MAT, 0.36, -0.12, 0.11, 0, UP }, { MAT, 0.30, -2.33, 0.35, 0, UP },
    { MAT, -1.00, -0.05, 0.78, UP, UP }, { MAT, 1.03, -0.05, 0.78, UP, UP }, { MAT, 0.0, 0.76, 0.78, UP, 0 },
    { MAT, -0.44, -2.33, 0.98, UP, UP }, { MAT, 1.05, -2.40, 0.98, UP, UP }, { MAT, 0.3, -3.25, 0.98, UP, 0 },
    { BOX, -0.66, -0.40, -0.50, 0, 0 }, { BOX, 0.66, -0.40, -0.50, 0, 0 },
    { "prop_am_mattress_double_02a", 0.285, -2.15, 0.18, 0, UP, true }, { "prop_am_bedpillow_01b", -0.05, -2.95, 0.40, 0, 0.05, true }, { "prop_am_bedpillow_01b", 0.68, -2.95, 0.40, 0, -0.06, true },
}
local STAND, OUT, DOOR = { 0.0, 0.15, 1.15 }, { -2.2, 0.25, 0.50 }, { -1.14, 0.02, 1.10 }
local ROOM = { -1.35, 1.35, -3.5, 1.3, 0.7, 2.0 } -- from and to, for your middle, as long as all is well
local LOW, STANDS = -1.05, -0.8 -- behind the first you go bent; from the second on you reach the door and the wheel
-- Where the words hang: not in or behind an unseen part, or the game does not show its prompt.
local SPOTS = { wheel = { 0.12, 0.70, 1.20 }, leave = { -0.92, 0.25, 1.25 }, rest = { 0.30, -2.30, 0.60 }, stash = { 0.90, 0.15, 1.25 } }
local NEAR, FAR = 9.0, 16.0 -- metres from the RV at which it is made ready and taken away
local OVER, FOUND_WITHIN, WAITS, AGAIN = 3.8, 1.2, 4.0, 3 -- metres over it where a part is made, and seconds for it to come
local LOOKS_EVERY, FALLS, BARRED = 0.15, 2, 60.0
local MOVED, GONE = 0.5, 6.0 -- metres
local RISES = 3.0 -- seconds

type Part = { object: any, at: { any }, there: boolean }

local Indoors = {}

local rv: string? = nil -- the one with our parts in it
local parts: { Part } = {}
local failed, barred_until, next_look = 0, 0.0, 0.0
local you: string? = nil -- while you are in there
local falls, bent, hard = 0, false, false
local rose_at: number? = nil -- when you last got up in there
local raised = 0
local stood: { number } = { 0, 0, 0 }
local out: { number } = { 0, 0, 0 } -- next to its door, where it stood

local function world(at: { any }): (number, number, number)
    return Game.call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", rv, at[1], at[2], at[3])
end

local function place(ped: string, x: number, y: number, z: number)
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, x, y, z, false, false, false, 0.0)
end

local function crouch(on: boolean)
    if on ~= bent then
        bent = on
        rose_at, raised = if on then nil else Game.now, 0
        Game.call("TASK::TASK_SET_CROUCH_MOVEMENT", "h,b,u32,b->", you, on, 0, false)
    end
end

-- Back from the bed somebody can stay down although they were told to get up (seen in the game), so it is asked again, harder.
local function rise(ped: string?)
    if rose_at == nil or ped == nil then
        return
    end
    local since = Game.now - rose_at
    if since > RISES then
        rose_at = nil
    elseif since > (raised + 1) * 0.6 and Game.call("PED::IS_PED_DUCKING", "h->b", ped) == true then
        raised += 1
        Host.log("holdout: still bent over in the RV, try " .. raised)
        if raised >= 2 then
            Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
        else
            Game.call("TASK::TASK_SET_CROUCH_MOVEMENT", "h,b,u32,b->", ped, false, 0, true)
        end
    end
end

-- Soft and far away first: the game may take its time to delete a thing, and a wall left behind unseen would lift the RV.
local function drop_parts()
    for _, part in parts do
        local object = part.object
        local handle = object.handle or Objects.find(object, FOUND_WITHIN)
        if handle ~= nil and Game.exists(handle) then
            object.handle = handle
            Game.call("ENTITY::DETACH_ENTITY", "h,b,b->", handle, false, false)
            Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", handle, false)
            Game.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", handle, false, false, false)
            place(handle, 0, 0, -90)
        end
        Objects.remove(object)
    end
    table.clear(parts)
    if hard and rv ~= nil and Game.exists(rv) then
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", rv, false)
    end
    rv, hard = nil, false
end

local function on_it(part: Part)
    local handle, at = part.object.handle, part.at
    Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", handle, false) -- held in the world it would stay behind
    if not at[7] then
        Game.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", handle, false)
    end
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", handle, true, true)
    Game.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", handle, false, false, false)
    Game.call("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", handle, rv, 0, at[2], at[3], at[4], at[5], 0, at[6], false, false, false, true, 2)
    part.there = true
end

-- One part after the other, over the roof, so that none is taken for another; then it hangs in the RV and is soft.
local function make()
    local last = parts[#parts]
    if last == nil or last.there then
        local at = PARTS[#parts + 1]
        if at ~= nil then
            local x, y, z = world({ 0, 0, OVER })
            if x == nil or y == nil or z == nil then
                return
            end
            local object = Objects.create(at[1], x, y, z)
            object.hidden = true -- friends' games get none of it told: theirs would be seen
            table.insert(parts, { object = object, at = at, there = false })
        end
        return
    end
    local object = last.object
    object.handle = Objects.find(object, FOUND_WITHIN)
    if object.handle ~= nil then
        on_it(last)
        if #parts == #PARTS then
            Host.log("holdout: the RV can be walked into")
        end
    elseif Game.now - object.since > WAITS then
        failed += 1
        Host.log(string.format("holdout: %s did not come, so the RV can't be walked into yet", object.model))
        drop_parts()
        barred_until = Game.now + 10
    end
end

local function complete(): boolean
    return rv ~= nil and #parts == #PARTS and parts[#PARTS].there
end

-- Hanging on the RV nobody can stand on a part, so each is let go where it is and held in the world.
local function harden()
    hard = true
    Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", rv, true) -- or the walls push it about
    for _, part in parts do
        local handle = part.object.handle
        if not part.at[7] and Game.exists(handle) then
            Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", handle, true)
            Game.call("ENTITY::DETACH_ENTITY", "h,b,b->", handle, false, true)
            Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", handle, true)
            Game.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", handle, true, true, false)
        end
    end
end

-- Back onto the RV, soft, for the next time you go in.
local function soften()
    for _, part in parts do
        if not part.at[7] and Game.exists(part.object.handle) then
            on_it(part)
        end
    end
    hard = false
    Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", rv, false)
end

function Indoors.is_in(): boolean
    return you ~= nil
end

-- Where its door is in the world, or nil while nobody can go in.
function Indoors.door(): (number?, number, number)
    if you ~= nil or not complete() or not Game.exists(rv) or Game.now < barred_until then
        return nil, 0, 0
    end
    return world(DOOR)
end

function Indoors.enter(player: string): boolean
    if you ~= nil or not complete() or Game.dead(player) or Game.in_vehicle(player) or Grab.is_held(player) then
        return false
    end
    you, falls, bent = player, 0, false
    stood, out = { Game.position(rv) }, { world(OUT) }
    harden()
    Game.call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", player, rv, true)
    place(player, world(STAND))
    Grab.sheltered = player
    Coop.tell(nil, "rvin 1")
    Host.log("holdout: you are inside the RV")
    return true
end

-- You are not in there any more, wherever you are now.
local function over(why: string, again: boolean?)
    if you ~= nil then
        if Game.exists(you) then
            crouch(false)
        end
        if Grab.sheltered == you then
            Grab.sheltered = nil
        end
        you = nil
        Coop.tell(nil, "rvin 0")
        Host.log("holdout: out of the RV, " .. why)
    end
    if again and complete() and Game.exists(rv) then
        soften()
    else
        drop_parts()
    end
end

-- Next to its door, on the ground.
function Indoors.leave(why: string, again: boolean?)
    local ped = you
    if ped == nil then
        return
    end
    if rv ~= nil and Game.exists(rv) then
        local x, y, z = Game.position(rv)
        if x ~= nil and Game.distance(x, y, z, stood[1], stood[2], stood[3]) > FAR then -- a copy that was taken away under you
            place(ped, out[1], out[2], out[3])
        else
            place(ped, world(OUT))
        end
    end
    over(why, again)
end

function Indoors.drive(): boolean
    local ped, vehicle = you, rv
    if ped == nil or vehicle == nil or Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32,b->b", vehicle, -1, false) ~= true then
        return false
    end
    over("to the wheel")
    Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, vehicle, -1)
    return true
end

-- What you look at in there, and where its words hang.
function Indoors.look(player: string): (string?, any)
    if you == nil or rv == nil or not Game.exists(rv) then
        return nil, nil
    end
    local _, _, camera = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    local x, y, z = Game.position(player)
    local _, along = Game.call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", rv, x, y, z)
    local turn = (camera or 0) - (Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", rv) or 0)
    local right, front = -math.sin(turn), math.cos(turn)
    local stands = (along or 0) > STANDS
    local what = if front < -0.6 then "rest" elseif not stands then (if front > 0.6 then nil else "rest") elseif front > 0.75 then "wheel" elseif right < 0 then "leave" else "stash"
    if what == nil then
        return nil, nil
    end
    local sx, sy, sz = world(SPOTS[what])
    return what, { x = sx, y = sy, z = sz }
end

local function watch(player: string)
    if Game.in_vehicle(player) then
        over("into a seat")
        return
    end
    local vx, vy, vz = Game.position(rv)
    if vx == nil or Game.distance(vx, vy, vz, stood[1], stood[2], stood[3]) > MOVED then
        Indoors.leave("it moved")
        return
    end
    local x, y, z = Game.position(player)
    local a, l, up = Game.call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", rv, x, y, z)
    if a == nil or l == nil or up == nil then
        return
    end
    if a >= ROOM[1] and a <= ROOM[2] and l >= ROOM[3] and l <= ROOM[4] and up >= ROOM[5] and up <= ROOM[6] then
        crouch(l < LOW + (if bent then 0.1 else 0))
        rise(you)
        return
    end
    if math.abs(a) > GONE or math.abs(l) > GONE + 2 or math.abs(up) > GONE then
        over("you are somewhere else")
        return
    end
    falls += 1
    Host.log(string.format("holdout: you fell out of the RV's room: %.2f %.2f %.2f", a, l, up))
    if falls > FALLS then
        barred_until = Game.now + BARRED
        Indoors.leave("its floor doesn't hold")
    else
        place(player, world(STAND))
    end
end

function Indoors.is_one(vehicle: string): boolean
    return Game.exists(vehicle) and Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", vehicle) == Host.model_hash(MODEL)
end

-- Every frame of a game. `wanted`: a camp stands and the setting is on; `x` and `y` are you. `theirs`: your copy of the host's RV.
function Indoors.tick(player: string, wanted: boolean, x: number, y: number, theirs: string?)
    local vehicle = theirs or Rv.handle()
    if you ~= nil and (you ~= player or Game.dead(player)) then
        over("dead")
        return
    end
    if not wanted or vehicle == nil or not Game.exists(vehicle) or Game.dead(vehicle) or (theirs == nil and Rv.model() ~= MODEL) or (rv ~= nil and rv ~= vehicle) then
        Indoors.clear()
        return
    end
    local vx, vy = Game.position(vehicle)
    local away = Game.distance(x, y, 0, vx or math.huge, vy or 0, 0)
    if you == nil then
        rise(player) -- also for whoever has just stepped out
        if rv ~= nil and (away > FAR or Game.in_vehicle(player)) then
            drop_parts()
        elseif not complete() and failed < AGAIN and Game.now >= barred_until and away < NEAR and not Game.in_vehicle(player) and (rv ~= nil or Game.room("extra")) then
            rv = vehicle
            make()
        end
        return
    end
    Grab.sheltered = player
    Game.call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", player, rv, true) -- for this frame
    Game.call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, Host.hash("INPUT_ENTER"), true) -- or you go for the wheel through the wall
    if Game.now >= next_look then
        next_look = Game.now + LOOKS_EVERY
        watch(player)
    end
end

-- Nobody stays in there and nothing of it is left.
function Indoors.clear()
    if you ~= nil then
        Indoors.leave("the camp is over")
    elseif rv ~= nil then
        drop_parts()
    end
end

Coop.on("joined", function(slot: number)
    if you ~= nil then
        Coop.tell(slot, "rvin 1")
    end
end)
Events.on("ended", function()
    Indoors.clear()
    failed, barred_until = 0, 0.0
end)
Events.on("unload", Indoors.clear)

return Indoors
end

parts["core/team"] = function()
return require("@/core/shared_city")("core/team")
end

parts["roam/haven"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The place survivors are sent to when most of the land is gone. The radio names a district, it is on the map, and the air
-- is good there for a while. Then it falls too, and there is another call.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Land = require("@/core/joined_screens")("core/land")
local Map = require("@/core/joined_screens")("core/land_map")
local Notices = require("@/core/joined_base")("ui/notices")
local Settings = require("@/core/joined_base")("core/settings")
local Zombies = require("@/core/zombies")

local NEAREST, FURTHEST = 600.0, 4500.0 -- metres
local THERE = 80.0 -- metres at which you have made it
local SAFE = 170.0 -- metres around it without new zombies
local NEXT_CALL = 60.0 -- seconds after one has fallen
local DROPS_EVERY = 4.0 -- seconds
local AMONG = 3 -- one of the closest so many

type Place = { name: string, x: number, y: number, z: number, mark: number?, reached: number? }

local cfg = Settings.values
local marks = Host.new_map_marks()
local Haven = {}
Haven.place = nil :: Place?
Haven.reached = 0 -- how many you have made it to

local next_call, next_drop = 0.0, 0.0
local before: string? = nil

local function unmark()
    local place = Haven.place
    if place ~= nil and place.mark ~= nil then
        marks:remove_blip(place.mark)
    end
    Haven.place = nil
end

function Haven.stop()
    unmark()
    next_drop = 0.0
    next_call, before, Haven.reached = 0.0, nil, 0
end

-- One of the closest districts that is not zombie land yet, else any.
local function choose(x: number, y: number): Place?
    local free, all = {}, {}
    for _, d in Map.districts :: any do
        local away = math.sqrt((d.meet[1] - x) ^ 2 + (d.meet[2] - y) ^ 2)
        if away >= NEAREST and away <= FURTHEST and d.name ~= before then
            local one = { d = d, away = away }
            table.insert(all, one)
            if not Land.owns(d.meet[1], d.meet[2]) then
                table.insert(free, one)
            end
        end
    end
    local list = if #free > 0 then free else all
    if #list == 0 then
        return nil
    end
    table.sort(list, function(a, b)
        return a.away < b.away
    end)
    local d = list[math.random(math.min(AMONG, #list))].d
    return { name = d.name, x = d.meet[1], y = d.meet[2], z = d.meet[3], mark = nil, reached = nil }
end

-- Whether the air is good here.
function Haven.at(x: number, y: number): boolean
    local place = Haven.place
    return place ~= nil and (place.x - x) ^ 2 + (place.y - y) ^ 2 < SAFE * SAFE
end

local function heal(player: string)
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    if type(most) == "number" and most > 0 then
        Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, most, Game.NOBODY, false, false)
    end
end

-- A few times a second. `calls` is whether it has come to that.
function Haven.tick(player: string, calls: boolean)
    local x, y = Game.position(player)
    if x == nil then
        return
    end
    local place = Haven.place
    if place == nil then
        if calls and Game.now >= next_call then
            place = choose(x, y)
            next_call = Game.now + NEXT_CALL
            if place ~= nil then
                place.mark = marks:add_coord_blip(place.x, place.y, place.z, { color = Host.MARK_GOAL, scale = 1.2 })
                Haven.place, before = place, place.name
                Events.fire("survivors", place.name)
                Notices.say(string.format("Survivors are asked to come to %s. It is on your map", place.name))
            end
        end
        return
    elseif not calls and place.reached == nil then -- you took back enough of the land
        unmark()
        return
    end
    if place.reached == nil then
        if (place.x - x) ^ 2 + (place.y - y) ^ 2 < THERE * THERE then
            place.reached = Game.now
            Haven.reached += 1
            next_drop = 0.0
            heal(player)
            Notices.say("You made it. The air is good here, so catch your breath")
        elseif Game.now >= next_call then
            next_call = Game.now + math.max(NEXT_CALL, cfg.roam_radio)
            Events.fire("survivors", place.name)
        end
    elseif #Zombies.list > 0 and Haven.at(x, y) and Game.now >= next_drop then -- those who came along
        next_drop = Game.now + DROPS_EVERY
        Zombies.clear()
    elseif Game.now - (place.reached :: number) >= cfg.roam_haven_for * 60 then
        Notices.say(place.name .. " has fallen too. Listen to the radio")
        unmark()
        next_call = Game.now + NEXT_CALL
    end
end

Events.on("tick", function()
    marks:tick()
end)
Events.on("unload", function()
    marks:cleanup()
end)

return Haven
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
