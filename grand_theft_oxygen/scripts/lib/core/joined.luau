-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The smaller scripts of lib/core, first half, in one file, because VISE takes 256 files at most.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["core/big_form"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Patient Zero's big form: he stops, swells up in a purple cloud, and comes out of it several times the size of
-- everybody else. What he becomes is in patient_zero.luau.
--
-- The size is that of the character: a script cannot make a body bigger.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local PatientZero = require("@/patient_zero") :: any
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Settings = require("@/core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")

local USUAL = 4 -- the size that is taken when the picked one is not installed
local STANDS = 1.8 -- seconds he stands still for it
local ROOM_WITHIN = 40.0 -- metres
local PUFF_EVERY = 0.12
local HEAD = 3.0 -- times its size, while he has no big body
local HEAD_EVERY = 0.4
local HEAD_LASTS_MS = 1200

Settings.number({ tab = "Hunt", key = "hunt_size", label = "How big he gets", help = "Patient Zero, after your first hit. Times the size of a normal zombie.", unit = "x", default = USUAL, min = 3, max = 5, step = 1, presets = { 3, 4, 5 } })

Settings.number({ tab = "Hunt", key = "hunt_brain", label = "A shot in the brain takes", help = "Of his health, once he is big. 0 makes it no weak spot.", unit = "%", default = 3, min = 0, max = 25, step = 1, presets = { 0, 1, 3, 5, 10 } })

local BigForm = {}

type Growing = { until_when: number, puff_at: number, head_at: number, cloudy: boolean, body: string, waits: boolean, size: number }
local growing: { [Zombies.Zombie]: Growing } = {}

local function of_size(size: number): Kinds.Kind
    local entry = table.clone(PatientZero.big)
    entry.name = PatientZero.big_sizes[size] or PatientZero.big.name
    return Kinds.make(entry)
end

-- What he turns into now, and its size: the picked one, or the usual one when the game does not have that.
function BigForm.pick(): (Kinds.Kind, number)
    local size = Settings.values.hunt_size
    local kind = of_size(size)
    if Kinds.installed(kind) == nil then
        kind, size = of_size(USUAL), USUAL
    end
    return kind, size
end

-- Whether he has started to grow, or is done.
function BigForm.done(z: Zombies.Zombie): boolean
    return growing[z] ~= nil
end

-- `into` is for the testing mode, which wants one particular look.
function BigForm.grow(z: Zombies.Zombie, into: Kinds.Kind?)
    if growing[z] ~= nil then
        return
    end
    local kind, size = BigForm.pick()
    Zombies.hold(z, STANDS)
    Sounds.at("gust.wav", z.ped)
    -- He would be stuck in a roof otherwise.
    local x, y, height = Game.position(z.ped)
    if x ~= nil then
        local rx, ry, rz = Spots.room(x, y, height, ROOM_WITHIN)
        if rx == nil then
            Host.log("no room around here for him to grow")
        elseif rx ~= x or ry ~= y then
            Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", z.ped, rx, ry, rz, false, false, false, 0.0)
        end
    end
    local body = z.ped
    local waits = Zombies.transform(z, into or kind)
    growing[z] = { until_when = Game.now + STANDS, puff_at = 0, head_at = 0, cloudy = true, body = body, waits = waits, size = size }
    Events.fire("growing", z)
end

local function cloud(z: Zombies.Zombie, size: number, pieces: number, push: number)
    local x, y, height = Game.position(z.ped)
    if x == nil then
        return
    end
    for i = 1, pieces do
        local turn = i / pieces * math.pi * 2 + math.random()
        Puffs.add({ x = x, y = y, z = height - 0.6 + math.random() * 1.7 * size, vx = math.cos(turn) * push, vy = math.sin(turn) * push, life = 1.2, size = 0.9 + 0.5 * size, thick = 0.85, color = Look.BREATH_DEEP })
    end
end

Events.on("tick", function()
    for z, g in growing do
        if table.find(Zombies.list, z) == nil then
            growing[z] = nil
            continue
        elseif not Game.exists(z.ped) then
            continue
        end
        if g.cloudy and Game.now >= g.puff_at then
            g.puff_at = Game.now + PUFF_EVERY
            cloud(z, if g.waits then g.size else 1, 3, 1.0)
        end
        if g.waits and z.ped ~= g.body then
            g.waits = false -- the big body is here
            g.until_when = Game.now
            z.size = g.size
        end
        if g.cloudy and Game.now >= g.until_when then
            g.cloudy = false
            cloud(z, z.size, 12, 2.0 + z.size)
            Sounds.at("stomp.wav", z.ped)
            if z.size > 1 and Settings.values.hunt_brain > 0 then
                Notices.say("Shoot him in the brain")
            end
        end
        if z.size > 1 then -- the weak spot glows
            local x, y, bottom, tall = Zombies.outline(z)
            if x ~= nil then
                Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x, y, bottom + tall * 1.05, 255, 90, 170, 3.0 * z.size, 3 + 2 * math.sin(Game.now * 5))
            end
        end
        if z.ped == g.body and Game.now >= g.head_at then
            g.head_at = Game.now + HEAD_EVERY
            Host.swell_head(z.ped, HEAD, HEAD_LASTS_MS)
        end
    end
end)

return BigForm
end

parts["core/body_parts"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Where a shot hit a body, and who may lose anything at all. For limbs.luau and guts.luau in the add-ons.
--
-- Never a child: the game's few are left out by name, and so is everybody whose legs are not measured to be as long as
-- those of a grown person. There is no setting for that.

local Game = require("@/core/game")
local Hits = require("@/core/hits")
local Host = require("@/host")
local Kinds = require("@/core/kinds")

local BELLY, WIDEST = { -0.12, 0.5 }, 0.32 -- parts of the way from the hips to the neck, and metres from that line
local THROUGH, ACROSS = 0.3, 0.15 -- how far up the middle of the belly goes, and metres from it that a line may pass by
local BALL = 0.8 -- how much of its thickness a ball in a limb has
local TRUNK, TRUNK_FROM = 0.17, 0.25 -- metres for a ball in the body, and how far up from the hips to the neck they begin
local GROWN = 0.68 -- metres from the hip down to the ankle: those of a grown person are longer

-- The game's own numbers for the parts: a hand, a forearm and a whole arm, or a foot, a lower leg and a whole leg.
type Limb = { name: string, first: number, leg: boolean, bones: { string }, thick: { number }, tip: number }
local LIMBS: { Limb } = {}
for i, side in { "L", "R" } do
    local word = if side == "L" then "left " else "right "
    table.insert(LIMBS, { name = word .. "arm", first = i * 3, leg = false, bones = { "SKEL_" .. side .. "_UpperArm", "SKEL_" .. side .. "_Forearm", "SKEL_" .. side .. "_Hand" }, thick = { 0.10, 0.09, 0.09 }, tip = 0.15 })
    table.insert(LIMBS, { name = word .. "leg", first = 6 + i * 3, leg = true, bones = { "SKEL_" .. side .. "_Thigh", "SKEL_" .. side .. "_Calf", "SKEL_" .. side .. "_Foot" }, thick = { 0.14, 0.11, 0.11 }, tip = 0.12 })
end
local HIPS, NECK = "SKEL_Pelvis", "SKEL_Neck1"
local SHORTEST = 0.2 -- metres from the one to the other
local CHEST = 0.20 -- half as thick as a body: a hit nearer to its middle than to an arm is not one in the arm

local CHILDREN = { "cs_tomas_baby", "cs_tomas_toddler", "cs_tomas_kid", "cs_tomas_cousin_00", "cs_tomas_cousin_01", "cs_tomas_cousin_02", "cs_kat_baby", "cs_rafanavarro" }
local is_child: { [string]: boolean } = {}
for _, name in CHILDREN do
    is_child[string.upper(tostring(Host.model_hash(name)))] = true
end

-- What counts as more than one shot, by the game's groups of weapons.
local HEAVY = { [Host.signed_hash("GROUP_SHOTGUN")] = 2, [Host.signed_hash("GROUP_SNIPER")] = 4 }

type Spot = { x: number, y: number, z: number }

type Hit = { limb: Limb?, piece: number, belly: boolean }
type Ball = { x: number, y: number, z: number, radius: number, limb: Limb?, piece: number, belly: boolean }

local Bodies = { LIMBS = LIMBS }

local bones: { [string]: { [string]: number } } = {} -- by character
local grown: { [string]: boolean } = {}

local function model_of(ped: string): string
    return string.upper(tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)))
end

local function spot_of(ped: string, model: string, bone: string): Spot?
    local known = bones[model]
    if known == nil then
        known = {}
        bones[model] = known
    end
    if known[bone] == nil then
        local number = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash(bone))
        known[bone] = if type(number) == "number" then number else -1
    end
    if known[bone] < 0 then
        return nil
    end
    local x, y, z = Game.call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", ped, known[bone])
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" or (x == 0 and y == 0 and z == 0) then
        return nil
    end
    return { x = x, y = y, z = z }
end

local function apart(a: Spot, b: Spot): number
    return Game.distance(a.x, a.y, a.z, b.x, b.y, b.z)
end

-- Bones of the same length however somebody stands or lies, so one look at a character is enough.
local function is_grown(ped: string, model: string): boolean
    if is_child[model] then
        return false
    end
    if grown[model] == nil then
        local leg = LIMBS[2].bones
        local hip, knee, ankle = spot_of(ped, model, leg[1]), spot_of(ped, model, leg[2]), spot_of(ped, model, leg[3])
        if hip == nil or knee == nil or ankle == nil then
            return false
        end
        local long = apart(hip, knee) + apart(knee, ankle)
        grown[model] = long >= GROWN
        Host.log(string.format("limbs: legs of %s are %.2f m, %s", model, long, if grown[model] then "grown" else "not grown, so nothing comes off"))
    end
    return grown[model]
end

-- Whether anything may come off or out of this one at all.
function Bodies.may_break(z: any): boolean
    return z.size == 1 and not z.boss and not Kinds.is_ours(z.ped) and is_grown(z.ped, model_of(z.ped))
end

-- How far a point is from the line between two others.
local function off_line(x: number, y: number, z: number, a: Spot, b: Spot): number
    local ux, uy, uz = b.x - a.x, b.y - a.y, b.z - a.z
    local long = ux * ux + uy * uy + uz * uz
    local part = if long > 1e-6 then math.clamp(((x - a.x) * ux + (y - a.y) * uy + (z - a.z) * uz) / long, 0, 1) else 0
    return Game.distance(x, y, z, a.x + ux * part, a.y + uy * part, a.z + uz * part)
end

-- Which arm or leg a shot at this spot hit, and how far from the body: 1 the whole of it, 2 from the elbow or the knee,
-- 3 a hand or a foot. Nil when it hit the body.
function Bodies.hit_limb(ped: string, x: number, y: number, z: number): (Limb?, number)
    local model = model_of(ped)
    local best, best_piece, nearest = nil, 0, 1.0
    for _, limb in LIMBS do
        local at: { Spot } = {}
        for i, bone in limb.bones do
            local spot = spot_of(ped, model, bone)
            if spot == nil then
                break
            end
            at[i] = spot
        end
        if #at < 3 then
            continue
        end
        local on = limb.tip / math.max(0.05, apart(at[2], at[3])) -- a hand goes on the way the forearm points
        at[4] = { x = at[3].x + (at[3].x - at[2].x) * on, y = at[3].y + (at[3].y - at[2].y) * on, z = at[3].z + (at[3].z - at[2].z) * on }
        for i = 1, 3 do
            local off = off_line(x, y, z, at[i], at[i + 1]) / limb.thick[i]
            if off < nearest then
                best, best_piece, nearest = limb, i, off
            end
        end
    end
    if best ~= nil then
        local hips, neck = spot_of(ped, model, HIPS), spot_of(ped, model, NECK)
        if hips ~= nil and neck ~= nil and off_line(x, y, z, hips, neck) / CHEST < nearest then
            return nil, 0
        end
    end
    return best, best_piece
end

-- The hips and the neck, between which the belly is, or nil when the game does not say.
function Bodies.trunk(ped: string): (Spot?, Spot?)
    local model = model_of(ped)
    local hips, neck = spot_of(ped, model, HIPS), spot_of(ped, model, NECK)
    if hips == nil or neck == nil then
        return nil, nil
    end
    return hips, neck
end

-- How a body sits in the world as its bones have it: `o` the hips, and the columns of `m` its own right, ahead and up.
-- The game's own idea of where somebody faces does not turn with the belly. The bones are looked up again each time,
-- because other clothes can give a body more of them.
function Bodies.frame(ped: string): any?
    bones[model_of(ped)] = nil
    local hips, neck = Bodies.trunk(ped)
    if hips == nil or neck == nil or apart(hips, neck) < SHORTEST then
        return nil
    end
    local function unit(x: number, y: number, z: number): (number, number, number)
        local long = math.max(1e-6, math.sqrt(x * x + y * y + z * z))
        return x / long, y / long, z / long
    end
    local model = model_of(ped)
    local rx, ry, rz = 0.0, 0.0, 0.0
    for _, bone in { "Thigh", "UpperArm" } do -- the belly is between them, so it is turned about half as far
        local left, right = spot_of(ped, model, "SKEL_L_" .. bone), spot_of(ped, model, "SKEL_R_" .. bone)
        if left == nil or right == nil or apart(left, right) < 0.05 then
            return nil
        end
        local x, y, z = unit(right.x - left.x, right.y - left.y, right.z - left.z)
        rx, ry, rz = rx + x, ry + y, rz + z
    end
    local ux, uy, uz = unit(neck.x - hips.x, neck.y - hips.y, neck.z - hips.z)
    local fx, fy, fz = unit(uy * rz - uz * ry, uz * rx - ux * rz, ux * ry - uy * rx)
    rx, ry, rz = fy * uz - fz * uy, fz * ux - fx * uz, fx * uy - fy * ux
    return { o = { hips.x, hips.y, hips.z }, m = { { rx, fx, ux }, { ry, fy, uy }, { rz, fz, uz } } }
end

-- Whether a spot is in the belly: how far up it is on the way from the hips to the neck.
function Bodies.in_belly(ped: string, x: number, y: number, z: number): boolean
    local hips, neck = Bodies.trunk(ped)
    if hips == nil or neck == nil then
        return false
    end
    local ux, uy, uz = neck.x - hips.x, neck.y - hips.y, neck.z - hips.z
    local up = ((x - hips.x) * ux + (y - hips.y) * uy + (z - hips.z) * uz) / math.max(0.01, ux * ux + uy * uy + uz * uz)
    return up > BELLY[1] and up < BELLY[2] and off_line(x, y, z, hips, neck) < WIDEST
end

-- Whether a line passes through the belly between these two, whatever else it goes through. A bullet that goes through an
-- arm held in front of it goes on into the belly, and no ball below reaches down to where the belly begins.
function Bodies.through_belly(hips: Spot, neck: Spot, x: number, y: number, z: number, dx: number, dy: number, dz: number): boolean
    for part = 0, THROUGH, 0.1 do
        local bx, by, bz = hips.x + (neck.x - hips.x) * part, hips.y + (neck.y - hips.y) * part, hips.z + (neck.z - hips.z) * part
        local along = (bx - x) * dx + (by - y) * dy + (bz - z) * dz
        if along > 0 and Game.distance(x + dx * along, y + dy * along, z + dz * along, bx, by, bz) < ACROSS then
            return true
        end
    end
    return false
end

-- Balls that fill the arms, the legs and, last, the body, to ask the game which of them a bullet landed in. A little thinner
-- than the parts are taken to be elsewhere, so that a pellet in the chest is not one in the arm beside it.
function Bodies.balls(ped: string): { Ball }
    local model = model_of(ped)
    local balls: { Ball } = {}
    local function row(limb: Limb?, piece: number, a: Spot, b: Spot, from: number, to: number, radius: number)
        local steps = math.max(1, math.ceil(apart(a, b) * (to - from) / radius))
        for i = 1, steps do
            local part = from + (to - from) * (i - 0.5) / steps
            table.insert(balls, { x = a.x + (b.x - a.x) * part, y = a.y + (b.y - a.y) * part, z = a.z + (b.z - a.z) * part, radius = radius, limb = limb, piece = piece, belly = limb == nil and part < BELLY[2] })
        end
    end
    for _, limb in LIMBS do
        local top, middle, last = spot_of(ped, model, limb.bones[1]), spot_of(ped, model, limb.bones[2]), spot_of(ped, model, limb.bones[3])
        if top ~= nil and middle ~= nil and last ~= nil then
            local on = 1 + limb.tip / math.max(0.05, apart(middle, last))
            row(limb, 1, top, middle, 0.25, 1, limb.thick[1] * BALL) -- the first of it is in the shoulder or the hip
            row(limb, 2, middle, last, 0, 1, limb.thick[2] * BALL)
            row(limb, 3, middle, last, 1, on, limb.thick[3] * BALL)
        end
    end
    local hips, neck = Bodies.trunk(ped)
    if hips ~= nil and neck ~= nil then
        row(nil, 0, hips, neck, TRUNK_FROM, 1, TRUNK)
    end
    return balls
end

-- What a bullet at this spot hit: an arm or a leg, the belly, or nothing that can come off or out.
function Bodies.hit_at(ped: string, spot: Spot): Hit
    local limb, piece = Bodies.hit_limb(ped, spot.x, spot.y, spot.z)
    return { limb = limb, piece = piece, belly = limb == nil and Bodies.in_belly(ped, spot.x, spot.y, spot.z) }
end

-- How many shots one from what you hold counts as.
function Bodies.shot_weight(): number
    local group = Game.call("WEAPON::GET_WEAPONTYPE_GROUP", "u32->i32", Hits.weapon(Game.call("PLAYER::PLAYER_PED_ID", "->h")))
    return HEAVY[group] or 1
end

return Bodies
end

parts["core/breeze"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The Vice Breeze machine in Rounds: put points in and see what falls out. A gun from Bob's lost stock, a power-up can,
-- or a bad one with zombies in it. After a few goes it is empty and another one is on, somewhere else.

local Bob = require("@/bob")
local Events = require("@/core/events")
local Drops = require("@/core/joined")("core/drops")
local Game = require("@/core/game")
local Gear = require("@/core/joined")("core/gear")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Objects = require("@/core/joined")("core/objects")
local Pantry = require("@/core/joined_2")("core/pantry")
local Pocket = require("@/core/joined_2")("core/pocket")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Settings = require("@/core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Spots = require("@/core/joined_2")("core/spots")
local UseKey = require("@/core/joined_2")("core/use_key")
local Zombies = require("@/core/zombies")

-- Those with a menu of their own in the game show its button in front, so F may open that instead of ours. The "Do it" key
-- always works.
local LOOKS: { [string]: { string } } = {
    ["Ice box"] = { "prop_am_icebox_01a" },
    ["Soda machine"] = { "prop_am_vending_soda_02a", "prop_am_vending_soda_01a", "prop_vendingmachine_drink" },
    ["Water machine"] = { "prop_am_vending_water_01a" },
    ["Snack machine"] = { "prop_am_vending_snacks_01a", "prop_vendingmachine_snack" },
    ["Coffee machine"] = { "prop_am_vending_coffee_01a", "prop_vendingmachine_coffee" },
    ["Fridge"] = { "prop_am_conv_fridge_02a", "prop_am_fridge_01a" },
}
local LOOK_NAMES = { "Ice box", "Soda machine", "Water machine", "Snack machine", "Coffee machine", "Fridge" }
local AWAY = 28.0 -- metres from you
local APPEARS_AT = 60.0 -- closer than that it is made: further off the ground may not be there
local TOO_FAR = 220.0 -- then it comes along to somewhere near you
local REACH = 2.6
local STANDS_FOR = 10.0 -- seconds for the object to appear, then another place is tried
local RATTLES = 2.5 -- seconds between the points and what falls out
local NEXT_AFTER = 12.0 -- seconds without one after it is empty
local BAD_AWAY = 9.0 -- metres at which those from a bad can turn up
local CAN_AWAY = 2.5 -- further than you reach, so that you see it before you have it
local CAN_ROOM = 0.7 -- metres between two cans
local PURPLE = { 170, 90, 230 }
local PUFF_EVERY = 0.5
local LOOK_EVERY = 0.25
local FLAT = 0.985 -- how level the ground has to be: about 10 degrees
local PLACES = 8 -- tries for level ground, then any will do

local function number(key: string, label: string, help: string, unit: string, default: number, min: number, max: number, step: number, presets: { number })
    Settings.number({ tab = "Rounds", key = key, label = label, help = help, unit = unit, default = default, min = min, max = max, step = step, presets = presets })
end
Settings.switch({ tab = "Rounds", key = "breeze", label = "Vice Breeze machine", help = "Put points in and see what falls out: a gun, a power-up can or a bad surprise.", default = true })
number("breeze_price", "A go on it costs", "In points. The same all game long.", "", 950, 0, 5000, 50, { 0, 500, 950, 1500, 2500 })
number("breeze_bad", "Bad cans", "How many goes let zombies out in place of a prize.", "%", 20, 0, 100, 5, { 0, 10, 20, 40 })
number("breeze_guns", "Guns among the prizes", "The other prizes are power-up cans.", "%", 60, 0, 100, 5, { 0, 30, 60, 100 })
number("breeze_goes", "Goes before it is empty", "Then there is another one somewhere else. 0: it never runs out.", "", 4, 0, 20, 1, { 0, 2, 4, 8 })

Settings.choice({ tab = "Rounds", key = "breeze_look", label = "What the machine looks like", help = "In front of some, F opens the game's own menu. The \"Do it\" key always works.", default = "Ice box", options = LOOK_NAMES })

type Machine = { x: number, y: number, z: number, object: Objects.Object?, mark: number?, heading: number, goes: number, told: boolean, prompt: number?, falls_at: number? }

local WORDS_BAD = { "A bad can. Something is climbing out", "This one is well past its date. Run", "It says: may contain zombies" }

local cfg = Settings.values
local marks = Host.new_map_marks()
local Breeze = {}

local open = false
local machine: Machine? = nil
local next_place, next_look, next_puff = 0.0, 0.0, 0.0
local word = 0
local model: string? = nil
local tries = 0
local given: { [number]: boolean } = {} -- guns that fell out in this game
local last, before = "", "" -- what the last two goes gave
local token = 0 -- so that a zombie that arrives late is not of the next game

local function forget_prompt(m: Machine)
    if m.prompt ~= nil then
        Host.remove_prompt(m.prompt)
        m.prompt = nil
    end
end

local function take_away()
    local m = machine
    machine = nil
    if m == nil then
        return
    end
    forget_prompt(m)
    if m.mark ~= nil then
        marks:remove_blip(m.mark)
    end
    if m.object ~= nil then
        Objects.remove(m.object)
    end
    Pantry.not_at(nil)
end

local function pick_model(): string?
    for _, look in { cfg.breeze_look, table.unpack(LOOK_NAMES) } do
        for _, name in LOOKS[look] do
            if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(name)) == true then
                return name
            end
        end
    end
    return nil
end

local function put_one(player: string)
    next_place = Game.now + 3
    model = pick_model()
    if model == nil then
        open = false
        Host.log("breeze: the game has none of the machines")
        return
    end
    local x, y, z = Spots.near(player, AWAY, true)
    if x == nil then
        return
    end
    tries += 1
    if tries < PLACES and Spots.level(x, y, z + 1) < FLAT then
        next_place = Game.now + 0.3
        return
    end
    tries = 0
    local px, py = Game.position(player)
    local heading = if px ~= nil then math.atan2(-(x - px), y - py) else 0 -- its front to you
    local m: Machine = { x = x, y = y, z = Spots.under(x, y, z + 1) or z, object = nil, mark = nil, heading = heading, goes = 0, told = false, prompt = nil, falls_at = nil }
    m.mark = marks:add_coord_blip(m.x, m.y, m.z, { color = Host.MARK_GOAL, scale = 0.9 })
    machine = m
    Pantry.not_at(m)
    Host.log(string.format("breeze: %s at %.0f %.0f %.0f", model, m.x, m.y, m.z))
    Notices.say("A Vice Breeze machine is on somewhere near. It is on your map")
end

-- Something Bob sells that shoots, that you do not have and that has not fallen out before, or nil. You can only carry so
-- many, so without the last part the same one comes again as soon as it is gone.
local function gun(player: string): any
    local left = {}
    for _, item in Bob.sells :: { any } do
        if item.gun and not given[item.weapon] and Game.call("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,b->b", player, item.weapon, 0, false) ~= true then
            table.insert(left, item)
        end
    end
    return if #left > 0 then left[math.random(#left)] else nil
end

local function bad_can(m: Machine, player: string)
    word = word % #WORDS_BAD + 1
    Notices.say(WORDS_BAD[word])
    Sounds.at("wheeze.wav", player)
    local mine = token
    for _ = 1, 2 do
        local x, y, z = Spots.around(m.x, m.y, m.z, BAD_AWAY)
        if x ~= nil then
            Zombies.spawn(x, y, z, function(zombie)
                if zombie ~= nil and mine ~= token then
                    Zombies.remove(zombie)
                end
            end)
        end
    end
end

-- A bad can, a gun or a power-up can. Never the same three times running, unless your settings leave nothing else.
local function draw(): string
    local kind = ""
    for _ = 1, 12 do
        kind = if math.random() * 100 < cfg.breeze_bad then "bad" elseif math.random() * 100 < cfg.breeze_guns then "gun" else "can"
        if kind ~= last or kind ~= before then
            break
        end
    end
    before, last = last, kind
    return kind
end

-- Next to the machine and a little to your side of it, in sight while you look at the machine: on one side, on the other,
-- then further out, so that no two cans lie in one place.
local function can_place(m: Machine, x: number, y: number, z: number): (number, number)
    local far = math.max(0.1, math.sqrt((x - m.x) ^ 2 + (y - m.y) ^ 2))
    local dx, dy = (x - m.x) / far, (y - m.y) / far
    for i = 0, 9 do
        local aside = (CAN_AWAY + i // 2 * (CAN_ROOM + 0.1)) * (if i % 2 == 0 then 1 else -1)
        local cx, cy = m.x + dx * 0.8 - dy * aside, m.y + dy * 0.8 + dx * aside
        if Drops.is_free(cx, cy, CAN_ROOM) and Spots.is_open_way(x, y, cx, cy, z) then
            return cx, cy
        end
    end
    local back = CAN_AWAY -- walls all round, so behind you, where you came from
    while back < CAN_AWAY + 4 and not Drops.is_free(x + dx * back, y + dy * back, CAN_ROOM) do
        back += CAN_ROOM + 0.1
    end
    return x + dx * back, y + dy * back
end

-- What falls out. A gun that the game does not hand over becomes a can, and a can that is not there a refund.
local function falls_out(m: Machine, player: string, give_back: () -> ())
    local kind = draw()
    if kind == "bad" then
        Host.log("breeze: a bad can")
        bad_can(m, player)
        return
    end
    local item = if kind == "gun" then gun(player) else nil
    if item ~= nil then
        local got = Pocket.give(item, player)
        Host.log(string.format("breeze: %s, %s", item.name, if got then "given" else "not given"))
        if got then
            given[item.weapon] = true
            Gear.hold(item.weapon)
            Sounds.at("pop.wav", player)
            Notices.say(item.name .. "! It is yours")
            return
        end
    end
    local x, y, z = Game.position(player)
    local can = nil
    if x ~= nil then
        local cx, cy = can_place(m, x, y, z)
        can = Drops.draw(cx, cy, z - 0.9, cfg.bought_seconds)
    end
    if can ~= nil then
        Host.log("breeze: a can of " .. can)
        Sounds.at("pop.wav", player)
        Notices.say("A can of " .. can .. ", next to the machine. Walk over it")
    else
        Host.log("breeze: nothing to give, so the points go back")
        give_back()
        Notices.say("It is stuck. You get your points back")
    end
end

function Breeze.open()
    Breeze.close()
    open = true
    tries, last, before = 0, "", ""
    table.clear(given)
    next_place = Game.now + 4
end

function Breeze.close()
    open = false
    token += 1
    take_away()
end

-- Every frame while the mode runs. True when it took the "Do it" key. `points` says what you have, `spend` takes that many of them, or gives them back when
-- it is less than nothing.
function Breeze.tick(player: string, points: () -> number, spend: (number) -> ()): boolean
    if not open or not cfg.breeze then
        if machine ~= nil then
            take_away()
        end
        return false
    end
    local m = machine
    if m == nil then
        if Game.now >= next_place then
            put_one(player)
        end
        return false
    end
    if m.object ~= nil then
        Objects.settle_upright(m.object, m.heading)
    end
    if m.falls_at ~= nil then
        if Game.now >= m.falls_at then
            m.falls_at = nil
            local paid = cfg.breeze_price
            falls_out(m, player, function()
                spend(-paid)
            end)
            m.goes += 1
            if cfg.breeze_goes > 0 and m.goes >= cfg.breeze_goes then
                take_away()
                next_place = Game.now + NEXT_AFTER
                Notices.say("The machine is empty. There is another one somewhere")
            end
        end
        return false
    end
    local key = m.prompt ~= nil and UseKey.pressed()
    if key or (m.prompt ~= nil and Host.prompt_pressed(m.prompt)) then
        local short = cfg.breeze_price - points()
        if short > 0 then
            Notices.say(string.format("You are %d points short", short))
        else
            spend(cfg.breeze_price)
            m.falls_at = Game.now + RATTLES
            forget_prompt(m)
            Sounds.at("glug.wav", player)
            Notices.say("It rattles")
        end
        return key and short <= 0 -- else it is for your pockets
    end
    if Game.now < next_look then
        return false
    end
    next_look = Game.now + LOOK_EVERY
    local x, y, z = Game.position(player)
    if x == nil then
        return false
    end
    local away = Game.distance(x, y, 0, m.x, m.y, 0)
    if away > TOO_FAR then
        take_away()
        next_place = Game.now + 1
        return false
    end
    if m.object == nil and away < APPEARS_AT then
        m.object = Objects.create(model :: string, m.x, m.y, m.z)
    elseif m.object ~= nil and m.object.handle == nil and Game.now - m.object.since > STANDS_FOR then
        Host.log("breeze: the machine did not appear, so another place")
        take_away()
        return false
    end
    if Game.now >= next_puff and away < APPEARS_AT then
        next_puff = Game.now + PUFF_EVERY
        Puffs.add({ x = m.x, y = m.y, z = m.z + 2.1, vz = 0.3, size = 0.6, thick = 0.7, color = PURPLE })
    end
    local handle = if m.object ~= nil then m.object.handle else nil
    local near = handle ~= nil and away <= REACH and math.abs(z - m.z) < 3 and not Game.in_vehicle(player)
    if near and m.prompt == nil then
        m.prompt = Host.new_prompt(handle, string.format("VICE BREEZE: %d POINTS", cfg.breeze_price))
        if not m.told then
            m.told = true
            Notices.say(string.format("Vice Breeze, %d points a go. Press F or %s", cfg.breeze_price, UseKey.name()))
        end
    elseif not near then
        forget_prompt(m)
    end
    return false
end

-- Whether there is one on, whether or not it has been made yet.
function Breeze.ready(): boolean
    return machine ~= nil
end

function Breeze.place(): Machine?
    return machine
end

-- For the tests: one close to you, now.
function Breeze.now()
    take_away()
    next_place = 0
end

Events.on("tick", function()
    marks:tick()
end)
Events.on("ended", Breeze.close)
Events.on("unload", function()
    Breeze.close()
    marks:cleanup()
end)

return Breeze
end

parts["core/bus_lines"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What the dispatcher says in Last Bus Out: a file name in assets/cues and the words, the order first. One of each at
-- random. art/make_radio.py records them.

return {
    ahead = {
        { "bus_ahead", "Stop coming up. Pull over and wait for them." },
        { "bus_ahead_2", "Pull over at this stop. Nobody has exact change." },
        { "bus_ahead_3", "Pull over here. Survivors. Probably." },
    },
    fight = {
        { "bus_fight", "Get out and fight! Zombies at the stop!" },
        { "bus_fight_2", "Get out and fight! They do not have tickets!" },
        { "bus_fight_3", "Get out and fight! Honking is not helping!" },
    },
    board = {
        { "bus_board", "Keep them covered! They are getting on." },
        { "bus_board_2", "Cover the survivors! One of them brought luggage." },
        { "bus_board_3", "Cover them! They are boarding. Slowly." },
    },
    clear = {
        { "bus_clear", "Stop is clear! They are getting on." },
        { "bus_clear_2", "All clear! Tell them to hurry. They will not." },
        { "bus_clear_3", "That was the last one! They are getting on now." },
    },
    go = {
        { "bus_go", "Get back in and drive! Everyone is on." },
        { "bus_go_2", "Get back in and drive! Nobody else has a license." },
        { "bus_go_3", "Back on the bus and drive! Everyone is on but you." },
    },
    last = {
        { "bus_last", "Get them out of the city! That was the last stop." },
        { "bus_last_2", "Drive out of the city! No more stops. Not even for snacks." },
    },
}
end

parts["core/companion"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Someone who comes with you: walks behind you, rides in your vehicle, sprays zombies that get too close, and
-- goes down when bitten too often. Get them back up in time or they are gone.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Rules = require("@/core/rules")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")

local APPEARS_AT = 90.0 -- metres
local TRY_EVERY = 5.0
local THINK_EVERY = 0.5
local TASK_EVERY = 2.0
local KEEPS_BEHIND = 3.5
local RUNS_FROM = 7.0 -- metres behind at which walking is not enough
local LOST_AT = 45.0 -- so far behind that they catch up out of your sight
local LOST_FOR = 6.0
local CATCHES_UP_AT = 14.0
local GETS_IN_FROM = 12.0
local GETS_IN_WITHIN = 7.0 -- seconds to walk to the door, then they are simply in
local SEATS = 6
local SPRAY_EVERY = 7.0
local SPRAY_REACH = 4.0
local HEALS_EVERY = 25.0 -- seconds without a bite to get over one
local REVIVE_AT = 2.5
local REVIVE_FOR = 3.0
local DOWN_EVERY = 1.5
local DOWN_MS = 2500
local QUIET_FOR = 40.0 -- seconds between things said for no reason

type Person = {
    name: string,
    stand_ins: { string },
    says: { [string]: { string } },
    bites: number, -- how many they survive
    down_for: number, -- seconds you have to help them up
    talks: boolean,
}

local Companion = {}

-- "off", "waiting" (to be found), "following", "staying", "down" or "gone"
Companion.state = "off"

local who: Person? = nil
local spot = { x = 0.0, y = 0.0, z = 0.0 } -- where to wait or stay
local safe = false -- zombies leave them alone
local ped: string? = nil
local mark: number? = nil
local coming = false
local bites = 0 -- had so far
local before_down = "following"
local down_until = 0.0
local helped_since: number? = nil
local bitten_at = 0.0
local behind_since: number? = nil
local wants_in_since: number? = nil
local next_try, next_think, next_task, next_spray, next_fall, next_words = 0.0, 0.0, 0.0, 0.0, 0.0, 0.0
local game = 0

local spawner = Host.new_spawner()
local marks = Host.new_map_marks()

-- One of the lines for this moment, if they are the talking kind.
function Companion.say(moment: string)
    if who == nil or not who.talks or who.says[moment] == nil then
        return
    end
    local lines = who.says[moment]
    next_words = Game.now + QUIET_FOR
    Notices.say(string.format("%s: %s", who.name, lines[math.random(#lines)]))
end

function Companion.distance(x: number, y: number, z: number): number
    if ped == nil or not Game.exists(ped) then
        return math.huge
    end
    local px, py, pz = Game.position(ped)
    return if px == nil then math.huge else Game.distance(px, py, pz, x, y, z)
end

-- In the world, and not only on their way.
function Companion.is_here(): boolean
    return ped ~= nil and Game.exists(ped)
end

-- On their feet and this close to a place.
function Companion.is_near(x: number, y: number, z: number, within: number): boolean
    return (Companion.state == "following" or Companion.state == "staying") and Companion.distance(x, y, z) <= within
end

-- A few words for the scorecard.
function Companion.health(): string
    if Companion.state == "down" then
        return string.format("down, %d s", math.max(0, math.ceil(down_until - Game.now)))
    elseif Companion.state == "gone" then
        return "gone"
    elseif Companion.state == "waiting" or who == nil then
        return "missing"
    end
    return string.format("%d%%", math.ceil(100 * (1 - bites / who.bites)))
end

local on_bite: (Zombies.Zombie) -> ()

local function set_target()
    if ped == nil then
        return
    end
    if (Companion.state == "following" or Companion.state == "staying") and not safe and not Game.in_vehicle(ped) then
        Zombies.add_target(ped, on_bite)
    else
        Zombies.remove_target(ped)
    end
end

local function go_down()
    before_down = Companion.state
    Companion.state = "down"
    down_until = Game.now + (who :: Person).down_for
    helped_since = nil
    next_fall = Game.now
    set_target()
    Companion.say("down")
    Events.fire("companion_down")
end

on_bite = function(z)
    if Companion.state ~= "following" and Companion.state ~= "staying" then
        return
    end
    if Rules.values.harmless then
        z.target = nil
        return
    end
    bites += 1
    bitten_at = Game.now
    z.target = nil
    next_task = Game.now
    if bites >= (who :: Person).bites then
        go_down()
    else
        Companion.say("bitten")
    end
end

local function get_up()
    Companion.state = before_down
    bites = math.floor((who :: Person).bites / 2)
    bitten_at = Game.now
    next_task = Game.now
    if ped ~= nil and Game.exists(ped) then
        Game.call("TASK::CLEAR_PED_TASKS", "h,b->", ped, false)
    end
    set_target()
    Companion.say("up")
    Events.fire("companion_up")
end

local function arrived(new: string)
    ped = new
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", new, true, true)
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", new, true) -- only our own bites count
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", new, true)
    Game.call("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", new, 0, false)
    Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", new, 634, true) -- no chatting
    mark = marks:add_entity_blip(new, { color = Host.MARK_GOAL, scale = 1.1 })
    next_task = Game.now
    set_target()
end

local function forget()
    if mark ~= nil then
        marks:remove_blip(mark)
        mark = nil
    end
    if ped ~= nil then
        Zombies.remove_target(ped)
        ped = nil
    end
end

local function bring(player: string)
    local person = who :: Person
    local x, y, z: number? = spot.x, spot.y, spot.z
    if Companion.state == "following" or Companion.state == "down" then
        x, y, z = Spots.near(player, CATCHES_UP_AT, true)
    end
    local model = Kinds.character(person.name, person.stand_ins)
    if x == nil or model == nil then
        return
    end
    coming = true
    local this_game = game
    spawner:spawn_async({ model = model, x = x, y = y, z = z, behavior = "none", timeout_ms = 8000 }, function(new: string?, problem: string?)
        if this_game ~= game then
            if new ~= nil then
                spawner:untrack(new)
                Game.delete_ped(new)
            end
            return
        end
        coming = false
        if new == nil then
            Host.problem(person.name .. " could not appear: " .. tostring(problem))
            return
        end
        spawner:untrack(new)
        arrived(new)
    end)
end

-- Puts someone at a place, for you to find.
function Companion.open(person: Person, x: number, y: number, z: number)
    game += 1
    who = person
    spot = { x = x, y = y, z = z }
    safe, coming, bites = false, false, 0
    behind_since, wants_in_since, helped_since = nil, nil, nil
    next_try = Game.now
    next_words = Game.now + QUIET_FOR
    Companion.state = "waiting"
end

-- Comes with you from now on.
function Companion.follow()
    if Companion.state == "down" then
        before_down = "following"
        return
    elseif Companion.state == "off" or Companion.state == "gone" then
        return
    end
    Companion.state = "following"
    safe = false
    next_task = Game.now
    set_target()
end

-- Goes to a place and stays there. `out_of_reach` keeps zombies off them.
function Companion.stay(x: number, y: number, z: number, out_of_reach: boolean?)
    spot = { x = x, y = y, z = z }
    safe = out_of_reach == true
    if Companion.state == "down" then
        before_down = "staying"
    elseif Companion.state == "following" or Companion.state == "waiting" then
        Companion.state = "staying"
        next_task = Game.now
        set_target()
    end
end

-- Puts them down somewhere at once.
function Companion.place(x: number, y: number, z: number)
    if ped ~= nil and Game.exists(ped) then
        if Game.in_vehicle(ped) then
            Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
        end
        Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, x, y, z, false, false, false, 0.0)
        next_task = Game.now
    end
end

function Companion.close()
    game += 1
    if ped ~= nil and Game.exists(ped) then
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
        Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, false)
        Game.call("TASK::CLEAR_PED_TASKS", "h,b->", ped, false)
        Game.release(ped)
    end
    forget()
    spawner:cleanup("delete")
    Companion.state = "off"
    who = nil
end

local function walk_to(target: string, speed: number)
    Game.call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", ped, target, -1, KEEPS_BEHIND - 1, speed)
    Game.call("PED::SET_PED_KEEP_TASK", "h,b->", ped, true)
end

local function stand()
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
end

local function free_seat(vehicle: string): number?
    for seat = 0, SEATS - 1 do
        if Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", vehicle, seat) == true then
            return seat
        end
    end
    return nil
end

-- Into the vehicle you are in. True while there is nothing else to do.
local function ride(vehicle: string, away: number): boolean
    if Game.in_vehicle(ped :: string) then
        wants_in_since = nil
        return Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false) == vehicle
    end
    local seat = free_seat(vehicle)
    if seat == nil then
        return false -- a bike with no room; they catch up on foot
    end
    if wants_in_since == nil then
        wants_in_since = Game.now
        if away <= GETS_IN_FROM then
            Game.call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", ped, vehicle, 5000, seat, 2.0, 0)
        end
    elseif away > GETS_IN_FROM * 2 or Game.now - wants_in_since > GETS_IN_WITHIN then
        wants_in_since = nil
        Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, vehicle, seat)
        Companion.say("ride")
        set_target()
    end
    return true
end

local function follow(player: string, away: number)
    local vehicle = if Game.in_vehicle(player) then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else nil
    if Game.valid(vehicle) then
        if ride(vehicle, away) then
            return
        end
    else
        wants_in_since = nil
    end
    if Game.in_vehicle(ped :: string) then
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false) -- out they get
        next_task = Game.now
    end
    if away > LOST_AT then
        behind_since = behind_since or Game.now
        if Game.now - (behind_since :: number) > LOST_FOR then
            behind_since = nil
            local x, y, z = Spots.near(player, CATCHES_UP_AT, true)
            if x ~= nil then
                Companion.place(x, y, z + 1)
            end
        end
    else
        behind_since = nil
    end
    if Game.now >= next_task then
        next_task = Game.now + TASK_EVERY
        if away > KEEPS_BEHIND then
            walk_to(player, if away > RUNS_FROM then 2.0 else 1.0)
        else
            stand()
        end
    end
end

local function stay()
    if Game.now < next_task then
        return
    end
    next_task = Game.now + TASK_EVERY * 2
    if Companion.distance(spot.x, spot.y, spot.z) > 4 then
        Companion.place(spot.x, spot.y, spot.z + 1)
    end
    stand()
end

-- A puff of oxygen at whatever is too close. It also makes a zombie let go of you.
local function spray(player: string)
    if Game.now < next_spray or Grab.is_held(ped :: string) or Game.in_vehicle(ped :: string) then
        return
    end
    local x, y, z = Game.position(ped :: string)
    if x == nil then
        return
    end
    local hit = false
    for _, zombie in Zombies.list do
        local zx, zy, zz = nil, 0.0, 0.0
        if Game.exists(zombie.ped) and not Game.dead(zombie.ped) then
            zx, zy, zz = Game.position(zombie.ped)
        end
        if zx ~= nil and Game.distance(x, y, z, zx, zy, zz) <= SPRAY_REACH then
            hit = true
            Zombies.stagger(zombie, Grab.is_held(player) and Grab.is_holding(zombie.ped))
            local dx, dy = (zx - x) * 1.5, (zy - y) * 1.5
            Puffs.add({ x = x, y = y, z = z + 0.4, vx = dx, vy = dy, vz = 0.1, life = 0.8, size = 0.8, thick = 0.8, color = Look.FRESH })
        end
    end
    if hit then
        next_spray = Game.now + SPRAY_EVERY
    end
end

local function lie_there(player: string)
    if Game.now >= down_until then
        Companion.state = "gone"
        Events.fire("companion_gone")
        return
    end
    if Game.now >= next_fall then
        next_fall = Game.now + DOWN_EVERY
        Game.knock_over(ped :: string, DOWN_MS)
    end
    local x, y, z = Game.position(player)
    if x == nil or Game.dead(player) or Game.in_vehicle(player) or Companion.distance(x, y, z) > REVIVE_AT then
        helped_since = nil
        return
    end
    if helped_since == nil then
        helped_since = Game.now
        Notices.say("Stay close. You are helping " .. (who :: Person).name .. " up")
    elseif Game.now - helped_since >= REVIVE_FOR then
        get_up()
    end
end

local function think(player: string)
    if ped ~= nil and (not Game.exists(ped) or Game.dead(ped)) then
        forget() -- the game took them away; they come back, no harm done
    end
    if ped == nil then
        if Companion.state == "down" and Game.now >= down_until then
            down_until = Game.now + 5 -- nobody could have reached them
        end
        local x, y = Game.position(player)
        local close = x ~= nil and (Companion.state == "following" or Companion.state == "down" or Game.distance(x, y, 0, spot.x, spot.y, 0) < APPEARS_AT)
        if close and not coming and Game.now >= next_try then
            next_try = Game.now + TRY_EVERY
            bring(player)
        end
        return
    end
    if Companion.state == "down" then
        lie_there(player)
        return
    end
    if bites > 0 and Game.now - bitten_at > HEALS_EVERY then
        bites -= 1
        bitten_at = Game.now
    end
    if Grab.is_held(ped) then
        return
    end
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true) -- a grab switches it off
    set_target()
    spray(player)
    if Companion.state == "following" then
        local x, y, z = Game.position(player)
        if x ~= nil then
            follow(player, Companion.distance(x, y, z))
        end
        if Game.now >= next_words then
            Companion.say("idle")
        end
    else
        stay()
    end
end

Events.on("tick", function(step)
    spawner:tick(step)
    marks:tick()
    if Companion.state == "off" or Companion.state == "gone" or Game.now < next_think then
        return
    end
    next_think = Game.now + THINK_EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) then
        think(player)
    end
end)
Events.on("ended", Companion.close)
Events.on("unload", function()
    Companion.close()
    marks:cleanup()
end)

return Companion
end

parts["core/conduct"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What you do to real people during a game. A zombie, dead or alive, is not one of them. The police and the criminal
-- profile ask here before they take something back.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Zombies = require("@/core/zombies")

local A_CRIME = 3 -- one stray bullet is less than this, unless it kills
local STRAY_FOR = 20.0 -- seconds after which a stray one is forgotten
local CRIME_FOR = 60.0 -- and a crime, once the stars are gone too
local AFTER = 60.0 -- seconds after the end; the game can take its time to send a star
local BODIES_WITHIN = 60.0 -- metres: as long as you stand by the bodies of a game, whoever finds them must not blame you
local BODIES_FOR = 600.0 -- seconds after the end at most
local BODIES_EVERY = 5.0
local LOOK_EVERY = 0.25
local GATHER_EVERY = 2.0 -- after the end nobody else looks for people any more

local Conduct = {}

local harm = 0 -- 1 for hurting somebody, 3 for a death
local harm_at = -math.huge
local told = false -- the log knows about this crime
local health: { [string]: number } = {}
local running = false
local watch_until = -math.huge
local next_look = 0.0
local near: { string } = {} -- the people near you, after the end
local next_gather = 0.0
local ended_at, next_bodies = 0.0, 0.0
local zombies: { [string]: boolean } = {} -- everybody who was one in this game

-- True while a game runs and for a while after it.
function Conduct.watching(): boolean
    return running or Game.now < watch_until
end

-- True once you have gone for real people.
function Conduct.a_crime(): boolean
    return harm >= A_CRIME
end

-- Seconds since you last hurt a real person.
function Conduct.since(): number
    return Game.now - harm_at
end

-- True when the player has hurt this ped since the last look.
local function hurt_by(ped: string, player: string): boolean
    if not Game.exists(ped) then
        return false
    end
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    if type(now) ~= "number" then
        return false
    end
    local before = health[ped]
    health[ped] = now
    if before == nil or now >= before or Game.call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", ped, player, true, true) ~= true then
        return false
    end
    Game.call("ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", ped) -- or a bite or bleeding after it would be yours too
    return not Grab.is_held(ped) -- shooting at the zombie that has them
end

local function was_zombie(z)
    zombies[z.ped] = true
    health[z.ped] = nil
end

Events.on("lies", was_zombie) -- a victim that gets up later
Events.on("turned", was_zombie)
Events.on("body_ready", was_zombie)

local function people(player: string): { string }
    if running then
        return Zombies.people()
    end
    if Game.now >= next_gather then
        next_gather = Game.now + GATHER_EVERY
        table.clear(near)
        local found: { [string]: boolean } = {}
        Game.add_people_near(player, found)
        for ped in found do
            if not zombies[ped] and (health[ped] ~= nil or Game.is_bystander(ped, player)) then
                table.insert(near, ped)
            end
        end
    end
    return near
end

-- Whether anybody who died in the game lies near you.
local function by_the_bodies(player: string): boolean
    local x, y, z = Game.position(player)
    if x == nil then
        return false
    end
    for _, known in { zombies, health } :: { { [string]: any } } do
        for ped in known do
            if Game.exists(ped) and Game.dead(ped) then
                local bx, by, bz = Game.position(ped)
                if bx ~= nil and Game.distance(x, y, z, bx, by, bz) < BODIES_WITHIN then
                    return true
                end
            end
        end
    end
    return false
end

Events.on("started", function()
    running = true
    harm, harm_at, told = 0, -math.huge, false
    table.clear(health)
    table.clear(zombies)
end)

Events.on("ended", function()
    running = false
    ended_at = Game.now
    watch_until = Game.now + AFTER
    next_bodies = 0.0
    next_gather = 0.0
end)

Events.on("tick", function()
    if Game.now < next_look or not Conduct.watching() then
        return
    end
    next_look = Game.now + LOOK_EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    if not running and Game.now >= next_bodies then
        next_bodies = Game.now + BODIES_EVERY
        if watch_until - Game.now < AFTER / 2 and Game.now - ended_at < BODIES_FOR and by_the_bodies(player) then
            watch_until = Game.now + AFTER / 2
        end
    end
    for _, ped in people(player) do
        if not zombies[ped] and hurt_by(ped, player) then
            harm += if Game.dead(ped) then A_CRIME else 1
            harm_at = Game.now
            if not Conduct.a_crime() then
                Host.log("you hurt a person, which may have been a stray one")
            elseif not told then
                told = true
                Host.log("you hurt a person, which counts as a crime now")
            end
        end
    end
    if harm > 0 and Conduct.since() > (if Conduct.a_crime() then CRIME_FOR else STRAY_FOR) then
        local wanted = if Conduct.a_crime() then Game.call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", player) else 0
        if wanted == 0 then
            harm, told = 0, false
        end
    end
end)

return Conduct
end

parts["core/dealer"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Puts Bob in the world near you, marks him on the map and offers his shop when you walk up to him.

local Bob = require("@/bob")
local Game = require("@/core/game")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Notices = require("@/ui/notices")
local Shop = require("@/core/joined_screens")("ui/shop")
local Spots = require("@/core/joined_2")("core/spots")

local AWAY = 14.0 -- metres from you when he turns up
local LEFT_BEHIND = 90.0 -- he packs up and follows when you are this far off
local REACH = 3.5 -- metres to talk to him
local TRY_EVERY = 5.0
local FACE_EVERY = 2.0
local FEET = 1.0 -- metres from the middle of a body down to them
local LANDS = 1.0 -- seconds until he stands where he will stay
local MOVES = 4 -- times he may turn out to stand on a fence and try elsewhere

local Dealer = {}

local spawner = Host.new_spawner()
local marks = Host.new_map_marks()
local bob: string? = nil
local mark: number? = nil
local prompt: number? = nil
local coming = false
local here = false -- wanted at all
local asked = false
local next_try = 0.0
local next_face = 0.0
local look_at: number? = nil -- when to see what he stands on
local moved = 0
local offer: Shop.Offer? = nil

local function pack_up()
    look_at = nil
    if prompt ~= nil then
        Host.remove_prompt(prompt)
        prompt = nil
    end
    if mark ~= nil then
        marks:remove_blip(mark)
        mark = nil
    end
    if bob ~= nil then
        Game.delete_ped(bob)
        bob = nil
    end
end

local function arrive(ped: string)
    bob = ped
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
    Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, 634, true) -- no chatting
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
    mark = marks:add_entity_blip(ped, { color = Host.MARK_YELLOW, scale = 1.0 })
    prompt = Host.new_prompt(ped, "BUY FROM " .. string.upper(Bob.name))
    look_at = Game.now + LANDS
    if moved == 0 then
        Notices.say(Bob.name .. " is open for business")
    end
end

local function bring(player: string)
    local name = Kinds.character(Bob.name, Bob.stand_ins)
    local x, y, z = Spots.near(player, AWAY, false)
    if name == nil or x == nil then
        return
    end
    coming = true
    spawner:spawn_async({ model = name, x = x, y = y, z = z, behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
        coming = false
        if ped == nil then
            Host.problem(Bob.name .. " could not appear: " .. tostring(problem))
            return
        end
        spawner:untrack(ped)
        if here then
            arrive(ped)
        else
            Game.delete_ped(ped)
        end
    end)
end

local function distance(player: string): number
    local x, y, z = Game.position(player)
    local bx, by, bz = Game.position(bob :: string)
    return if x == nil or bx == nil then math.huge else Game.distance(x, y, z, bx, by, bz)
end

-- Opens the shop when you are close enough.
local function talk(player: string)
    if distance(player) > REACH then
        Notices.say("Walk up to " .. Bob.name .. " first")
    elseif offer ~= nil and not Shop.open(offer) then
        Notices.say("This VISE cannot show the shop")
    end
end

-- For the button in the panel, in case the prompt on Bob does not show. Waits until the panel has closed.
function Dealer.ask()
    asked = true
end

function Dealer.open(new_offer: Shop.Offer)
    offer = new_offer
    here = true
    moved = 0
    next_try = Game.now
end

function Dealer.close()
    here = false
    offer = nil
    Shop.close()
    pack_up()
end

-- Whether he is standing there.
function Dealer.is_here(): boolean
    return bob ~= nil and Game.exists(bob)
end

-- Every frame.
function Dealer.tick(step: number)
    spawner:tick(step)
    marks:tick()
    local talking = asked
    asked = false
    if not here then
        if talking then
            Notices.say(Bob.name .. " only shows up in a game of rounds")
        end
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    if bob ~= nil and (not Game.exists(bob) or Game.dead(bob)) then
        pack_up()
    end
    if bob == nil then
        if talking then
            Notices.say(Bob.name .. " is on the way")
        end
        if not coming and Game.now >= next_try then
            next_try = Game.now + TRY_EVERY
            bring(player)
        end
        return
    end
    if look_at ~= nil and Game.now >= look_at then
        look_at = nil
        local bx, by, bz = Game.position(bob)
        if moved < MOVES and bx ~= nil and Spots.is_perch(bx, by, bz - FEET) then
            moved += 1
            Host.log(Bob.name .. " stood on top of something narrow, so he goes elsewhere")
            pack_up()
            next_try = Game.now
            return
        end
    end
    if talking or (prompt ~= nil and Host.prompt_pressed(prompt)) then
        talk(player)
    end
    if Game.now < next_face then
        return
    end
    next_face = Game.now + FACE_EVERY
    local away = distance(player)
    if away > LEFT_BEHIND then
        pack_up()
        return
    end
    if prompt ~= nil and not Host.prompt_exists(prompt) then
        prompt = Host.new_prompt(bob, "BUY FROM " .. string.upper(Bob.name))
    end
    if away < 15 then
        local x, y = Game.position(player)
        local bx, by = Game.position(bob)
        if x ~= nil and bx ~= nil then
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", bob, math.atan2(-(x - bx), y - by))
        end
    end
end

function Dealer.unload()
    Dealer.close()
    spawner:cleanup("delete")
    marks:cleanup()
end

return Dealer
end

parts["core/drops"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Power-up cans: now and then a zombie you kill leaves one behind. Walk over it to use it. The list of them is in
-- cans.luau; a mode that wants them calls Drops.open, Drops.roll for every kill, and Drops.clear.

local cans = require("@/cans")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Gear = require("@/core/joined")("core/gear")
local Hits = require("@/core/hits")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Pickups = require("@/core/joined_2")("core/pickups")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Spots = require("@/core/joined_2")("core/spots")
local Stage = require("@/ui/stage")

local MODEL = "prop_am_energy_blackdragon_can_01a"
local MOST = 5 -- lying about at once
local BLINKS = 5.0 -- the last seconds before one goes, in which it blinks
local HOVERS = 0.75 -- metres above the ground
local TALL = 0.55 -- how big the picture is
local SEEN_FROM, NAMED_FROM = 60.0, 14.0 -- metres
local SMALLEST, LARGEST = 26, 170 -- on a screen that is 1080 high
local SURE = 100000
local BOSS_HARM = 100
local HINT_EVERY = 4.0
local CARD_TOP = 1080 - 236 - 24 -- the small scorecard; what is on is listed above it

type Can = { key: string, name: string, color: { number }, help: string, lasts: string? }
type Lying = { can: Can, pickup: Pickups.Pickup, goes_at: number }

local TAB = "Cans"
Settings.number({ tab = "Rounds", key = "can_chance", label = "Power-up cans", help = "How many of your kills leave one. What each does is under Extras.", unit = "%", default = 4, min = 0, max = 100, step = 1, presets = { 0, 4, 8, 15, 30 } })
Settings.number({ tab = TAB, key = "can_seconds", label = "They stay for", help = "Then they are gone. They blink at the end.", unit = " s", default = 20, min = 5, max = 120, step = 5, presets = { 10, 20, 40, 60 } })
Settings.number({ tab = TAB, key = "bought_seconds", label = "Bought ones stay for", help = "Cans that you paid for at the machine.", unit = " s", default = 120, min = 10, max = 600, step = 10, presets = { 30, 60, 120, 300 } })
for _, can in cans :: { Can } do
    Settings.switch({ tab = TAB, key = can.key, label = can.name, help = can.help, default = true })
end
Settings.number({ tab = TAB, key = "glass_seconds", label = "Glass Lungs lasts", help = "How long any hit kills.", unit = " s", default = 30, min = 5, max = 120, step = 5, presets = { 15, 30, 60 } })
Settings.number({ tab = TAB, key = "double_seconds", label = "Double Bubble lasts", help = "How long you get double points.", unit = " s", default = 60, min = 10, max = 180, step = 5, presets = { 30, 60, 90 } })

local cfg = Rules.values
local kit = Host.screens
local Drops = {}

local open = false
local lying: { Lying } = {}
local useless: { [string]: boolean } = {} -- cans that do nothing in this mode
local bag: { Can } = {} -- each one comes once before any comes again
local on_until: { [string]: number } = {}
local next_hint = 0.0
local shown: { { x: number, y: number, size: number, color: { number }, name: string? } } = {}

local function is_on(key: string): boolean
    return (on_until[key] or 0) > Game.now
end

local function draw_one(): Can?
    for i = #bag, 1, -1 do
        if not cfg[bag[i].key] then
            table.remove(bag, i)
        end
    end
    if #bag == 0 then
        for _, can in cans :: { Can } do
            if cfg[can.key] and not useless[can.key] then
                table.insert(bag, can)
            end
        end
    end
    return if #bag > 0 then table.remove(bag, math.random(#bag)) else nil
end

local USES: { [string]: (string) -> (boolean, string) } = {
    can_oxygen = Gear.big_breath,
    can_refill = Gear.refill,
    can_wind = Gear.second_wind,
}

-- True when it did something. One that would be wasted stays where it is.
local function use(can: Can, player: string): boolean
    local worked, words = true, ""
    if can.lasts ~= nil then
        on_until[can.key] = Game.now + cfg[can.lasts]
        words = string.format("%d seconds", cfg[can.lasts])
    else
        worked, words = USES[can.key](player)
    end
    if worked then
        Sounds.at("pop.wav", player)
        Host.log("can taken: " .. can.name)
        Notices.say(can.name .. "! " .. words)
    elseif Game.now >= next_hint then
        next_hint = Game.now + HINT_EVERY
        Notices.say(can.name .. ": " .. words)
    end
    return worked
end

local function forget(l: Lying)
    local at = table.find(lying, l)
    if at ~= nil then
        table.remove(lying, at)
    end
end

-- Whether no can lies within `reach` metres of a place.
function Drops.is_free(x: number, y: number, reach: number): boolean
    for _, l in lying do
        if (l.pickup.x - x) ^ 2 + (l.pickup.y - y) ^ 2 < reach * reach then
            return false
        end
    end
    return true
end

-- Puts one on the ground, for as many seconds, or for as long as the settings say.
function Drops.put(can: Can, x: number, y: number, z: number, seconds: number?)
    if #lying >= MOST then
        Pickups.remove(lying[1].pickup)
        table.remove(lying, 1)
    end
    local l = { can = can, goes_at = Game.now + (seconds or cfg.can_seconds) } :: any
    l.pickup = Pickups.add({
        x = x,
        y = y,
        z = z,
        model = if kit == nil then MODEL else nil, -- our own picture is easier to see, and leaves the game alone
        color = can.color,
        on_take = function(): boolean
            if not use(can, Game.call("PLAYER::PLAYER_PED_ID", "->h")) then
                return false
            end
            forget(l)
            return true
        end,
    })
    table.insert(lying, l)
    Host.log(string.format("can left behind: %s at %.0f %.0f %.1f", can.name, x, y, z))
end

-- One of those that are on, at this place. Its name, or nil when there is none.
function Drops.draw(x: number, y: number, z: number, seconds: number?): string?
    local can = if open then draw_one() else nil
    if can == nil then
        return nil
    end
    Drops.put(can, x, y, Spots.under(x, y, z + 1) or z, seconds)
    return can.name
end

-- After a kill of yours: perhaps it leaves one. `chance` in percent, or the one from the settings for Rounds.
function Drops.roll(ped: string, chance: number?)
    local percent = chance or cfg.can_chance
    if not open or percent <= 0 or math.random() * 100 >= percent or not Game.exists(ped) then
        return
    end
    local x, y, z = Game.position(ped)
    local can = if x ~= nil then draw_one() else nil
    if can ~= nil then
        Drops.put(can, x :: number, y, Spots.under(x :: number, y, z + 0.5) or z - 0.9)
        Notices.say("It left a can of " .. can.name .. ". Walk over it")
    end
end

-- One of each in a half circle in front of you, for the tests.
function Drops.put_all(player: string): boolean
    local x, y, z = Game.position(player)
    if x == nil then
        return false
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0
    for i, can in cans :: { Can } do
        local turn = heading + (i - (#cans + 1) / 2) * 0.55
        local cx, cy = x - math.sin(turn) * 6, y + math.cos(turn) * 6
        Drops.put(can, cx, cy, Spots.under(cx, cy, z) or z - 0.9)
    end
    return true
end

-- What points are multiplied by now.
function Drops.points_times(): number
    return if is_on("can_double") then 2 else 1
end

-- Where the strips above the scorecard end, for whoever wants to put another one there.
function Drops.bars_top(): number
    local top = CARD_TOP - 14
    for _, can in cans :: { Can } do
        if can.lasts ~= nil and is_on(can.key) then
            top -= 50
        end
    end
    return top
end

function Drops.count(): number
    return #lying
end

-- `without` names the cans that would do nothing in this mode, by key.
function Drops.open(without: { [string]: boolean }?)
    Drops.clear()
    useless = without or {}
    open = true
end

function Drops.clear()
    open = false
    for i = #lying, 1, -1 do
        Pickups.remove(lying[i].pickup)
    end
    table.clear(lying)
    table.clear(bag)
    table.clear(on_until)
    table.clear(shown)
end

local function place_pictures()
    table.clear(shown)
    if kit == nil or #lying == 0 then
        return
    end
    local px, py, pz = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if px == nil then
        return
    end
    local width = kit.draw.width()
    local nearest, nearest_away = nil, NAMED_FROM
    for i, l in lying do
        local p, left = l.pickup, l.goes_at - Game.now
        local away = Game.distance(px, py, pz, p.x, p.y, p.z)
        if away > SEEN_FROM or (left < BLINKS and left * 4 % 2 < 0.7) then
            continue
        end
        local z = p.z + HOVERS + math.sin(Game.now * 2.5 + i) * 0.07
        local sx, sy = Game.on_screen(p.x, p.y, z)
        local _, above = Game.on_screen(p.x, p.y, z + 0.5)
        if sx ~= nil and above ~= 0 then
            local size = math.clamp(math.abs(sy - above) * 2 * 1080 * TALL, SMALLEST, LARGEST)
            local picture = { x = sx * width, y = sy * 1080, size = size, color = l.can.color, name = nil }
            table.insert(shown, picture)
            if away < nearest_away then
                nearest, nearest_away = picture :: any, away
                nearest.name = l.can.name
            end
        end
    end
    for _, picture in shown do
        if picture ~= nearest then
            picture.name = nil
        end
    end
end

Events.on("tick", function()
    for _, l in table.clone(lying) do
        if Game.now >= l.goes_at then
            forget(l)
            Pickups.remove(l.pickup)
            Host.log("can gone, nobody took it: " .. l.can.name)
        end
    end
    place_pictures()
end)

Events.on("hit", function(z)
    if is_on("can_glass") and not Game.dead(z.ped) then
        Hits.bonus(z, if z.boss then BOSS_HARM else SURE, Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    end
end)
Events.on("ended", Drops.clear)
Events.on("unload", Drops.clear)

if kit ~= nil then
    Stage.hud(function()
        if kit.busy() then
            return
        end
        local picture = if #shown > 0 then kit.draw.picture("@/assets/can.png") else nil
        for _, s in shown do
            if picture ~= nil then
                kit.draw.image(picture, s.x - s.size / 2, s.y - s.size / 2, s.size, s.size, { s.color[1], s.color[2], s.color[3], 1 })
            end
            if s.name ~= nil then
                kit.draw.text(string.upper(s.name), s.x, s.y - s.size / 2 - 30, { size = 24, face = "heavy", color = s.color, align = "center" })
            end
        end
        local top = CARD_TOP - 14
        for _, can in cans :: { Can } do
            if can.lasts ~= nil and is_on(can.key) then
                local words = string.format("%s  %d", string.upper(can.name), math.ceil(on_until[can.key] - Game.now))
                local wide = kit.draw.measure(words, 26, "heavy") + 28
                local x = kit.draw.width() - 24 - wide
                top -= 50
                kit.draw.rect(x, top, wide, 44, Look.INK)
                kit.draw.rect(x, top + 38, wide * math.clamp((on_until[can.key] - Game.now) / cfg[can.lasts], 0, 1), 6, can.color)
                kit.draw.text(words, x + 14, top + 5, { size = 26, face = "heavy", color = can.color })
            end
        end
    end)
end

return Drops
end

parts["core/fear"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- How people take it when you are the zombie. Whoever has you or one of yours in sight runs at once, and so do those next
-- to them a moment later. A few freeze on the spot, and a few put up a fight. Those who look the other way notice nothing
-- until somebody near them is bitten or runs.
--
-- In the other modes people run on sight too with "How scared people are" on that, under Victims.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local TAB = "Your zombie"
local OFF, UNEASY, SCARED, TERRIFIED = "Not at all", "A bit", "Scared", "Terrified"
-- From how far off they know what you are, how many of a hundred care, how far panic jumps from one to the next, how
-- often it does, and how far off a bite is noticed, also by those who look the other way. Distances are metres.
type Level = { sees: number, cares: number, spreads: number, jumps: number, bite: number }
local LEVELS: { [string]: Level } = {
    [UNEASY] = { sees = 12, cares = 60, spreads = 5, jumps = 1, bite = 14 },
    [SCARED] = { sees = 40, cares = 100, spreads = 8, jumps = 1, bite = 22 },
    [TERRIFIED] = { sees = 70, cares = 100, spreads = 14, jumps = 2, bite = 35 },
}
local ON_SIGHT: Level = { sees = 40, cares = 100, spreads = 0, jumps = 0, bite = 0 } -- in the other modes
local MOST_LOOKS = 12 -- lines of sight in one go; the rest have their turn a moment later
local EVERY = 0.25 -- seconds
local GRACE = 3.0 -- seconds after you turn before anybody notices
local CATCHES_ON = { 0.3, 1.1 } -- seconds until the next one runs too
local AGAIN_AFTER = 12.0 -- seconds; whoever has got away by then can be scared again
local BRAVE_AGAIN = 6.0 -- the same for those who did not care
local COWERS = { 3.0, 6.0 } -- seconds
local COWER_SPREAD = 500 -- milliseconds longer, so that they never stand up by themselves first
local FIGHTS_FOR = 7.0 -- seconds; then they think better of it

Settings.choice({ tab = TAB, key = "you_fear", label = "How scared people are", help = "Scared: whoever sees a zombie runs at once. Those with their backs turned do not notice.", default = SCARED, options = { OFF, UNEASY, SCARED, TERRIFIED } })
Settings.number({ tab = TAB, key = "you_freeze", label = "Too scared to run", help = "How many crouch down for a few seconds. They are easy to get.", unit = "%", default = 15, min = 0, max = 100, step = 5, presets = { 0, 15, 30, 50 } })
Settings.number({ tab = TAB, key = "you_fight", label = "Fight back", help = "How many come at you with their fists.", unit = "%", default = 5, min = 0, max = 100, step = 5, presets = { 0, 5, 15, 30 } })

local cfg = Settings.values
local again: { [string]: number } = {} -- when somebody can be scared the next time
local soon: { { ped: string, at: number, jumps: number } } = {}
local runs_at: { [string]: number } = {} -- those who freeze or fight, and when they run after all
local next_look = 0.0
local began = 0.0
local turn = 0 -- which of the others is looked at next
local counts = { ran = 0, froze = 0, fought = 0 }

local Fear = {}

local function can_be(ped: string): boolean
    return Game.exists(ped) and not Zombies.is_cast(ped) and not Game.dead(ped) and not Zombies.is_zombie(ped) and not Grab.is_held(ped) and not Game.is_cop(ped)
end

local function react(ped: string, you: string, jumps: number)
    again[ped] = Game.now + AGAIN_AFTER
    local dice = math.random() * 100
    if dice < cfg.you_freeze then
        counts.froze += 1
        local seconds = COWERS[1] + math.random() * (COWERS[2] - COWERS[1])
        runs_at[ped] = Game.now + seconds
        Game.call("TASK::TASK_COWER", "h,i32,h,i32->", ped, math.floor(seconds * 1000) + COWER_SPREAD, you, 0)
    elseif dice < cfg.you_freeze + cfg.you_fight then
        counts.fought += 1
        runs_at[ped] = Game.now + FIGHTS_FOR
        Game.fight(ped, you)
    else
        counts.ran += 1
        Game.scare_up(ped, you, false)
    end
    local level = LEVELS[cfg.you_fear]
    if jumps <= 0 or level == nil then
        return
    end
    local x, y, z = Game.position(ped)
    if x == nil then
        return
    end
    for _, other in Zombies.people() do
        if other ~= ped and Game.now >= (again[other] or 0) and can_be(other) then
            local ox, oy, oz = Game.position(other)
            if ox ~= nil and Game.distance(x, y, z, ox, oy, oz) < level.spreads then
                again[other] = Game.now + AGAIN_AFTER
                table.insert(soon, { ped = other, at = Game.now + CATCHES_ON[1] + math.random() * (CATCHES_ON[2] - CATCHES_ON[1]), jumps = jumps - 1 })
            end
        end
    end
end

-- Everybody who has this zombie in sight. With `bite` it is about the moment its teeth land, which is heard as well.
local function look_round(zombie: string, level: Level, bite: boolean, tell: (string, string, number) -> ())
    local x, y, z = Game.position(zombie)
    if x == nil then
        return
    end
    local looks = 0
    for _, ped in Zombies.people() do
        if (not bite and Game.now < (again[ped] or 0)) or runs_at[ped] ~= nil or not can_be(ped) then
            continue
        end
        local px, py, pz = Game.position(ped)
        if px == nil or Game.distance(x, y, z, px, py, pz) >= (if bite then level.bite else level.sees) then
            continue
        end
        if not bite then
            local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
            if type(heading) == "number" and (x - px) * -math.sin(heading) + (y - py) * math.cos(heading) <= 0 then
                continue
            elseif looks >= MOST_LOOKS then
                return
            end
            looks += 1
            if Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", ped, zombie, true, false) == false then
                continue
            end
        end
        if bite or math.random() * 100 < level.cares then
            tell(ped, zombie, level.jumps)
        else
            again[ped] = Game.now + BRAVE_AGAIN
        end
    end
end

-- One of the zombies in the list, a different one each time.
local function another(): string?
    for _ = 1, #Zombies.list do
        turn = turn % #Zombies.list + 1
        local z = Zombies.list[turn]
        if not z.hidden and not Zombies.is_lying(z) and Game.exists(z.ped) and not Game.dead(z.ped) then
            return z.ped
        end
    end
    return nil
end

function Fear.start()
    Fear.clear()
    began = Game.now
end

-- Every frame while you are the zombie.
function Fear.tick(you: string)
    for i = #soon, 1, -1 do
        local one = soon[i]
        if Game.now >= one.at then
            table.remove(soon, i)
            if runs_at[one.ped] == nil and can_be(one.ped) then
                react(one.ped, you, one.jumps)
            end
        end
    end
    if Game.now < next_look or Game.now - began < GRACE then
        return
    end
    next_look = Game.now + EVERY
    for ped, at in runs_at do
        if Game.now >= at then
            runs_at[ped] = nil
            if can_be(ped) then
                Game.scare_up(ped, you, false)
            end
        end
    end
    local level = LEVELS[cfg.you_fear]
    if level == nil then
        return
    end
    look_round(you, level, false, react)
    local other = another()
    if other ~= nil then
        look_round(other, level, false, react)
    end
end

-- Your teeth have landed.
function Fear.saw_a_bite(you: string)
    local level = LEVELS[cfg.you_fear]
    if level ~= nil then
        look_round(you, level, true, react)
    end
end

-- In the other modes, with the setting for it.
Events.on("tick", function()
    if cfg.people_fear ~= Zombies.ON_SIGHT or Zombies.you ~= nil or #Zombies.list == 0 or cfg.hunt_you or Game.now < next_look then
        return
    end
    next_look = Game.now + EVERY / 2
    local zombie = another()
    if zombie ~= nil then
        look_round(zombie, ON_SIGHT, false, function(ped, from)
            again[ped] = Game.now + AGAIN_AFTER
            Game.scare_up(ped, from, false)
        end)
    end
end)
Events.on("ended", function()
    if Zombies.you == nil then
        table.clear(again)
        next_look = 0
    end
end)

function Fear.clear()
    if counts.ran + counts.froze + counts.fought > 0 then
        Host.log(string.format("fear: %d ran from you, %d froze, %d fought back", counts.ran, counts.froze, counts.fought))
    end
    counts = { ran = 0, froze = 0, fought = 0 }
    table.clear(again)
    table.clear(soon)
    table.clear(runs_at)
    next_look = 0
end

return Fear
end

parts["core/fresh_air"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Places where clean air comes in: a fan, or a window somebody has broken. Zombies in it slow down and
-- weaken fast. Where the air can kill, it uses up theirs; in a mode where it cannot, it hurts them.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Hits = require("@/core/hits")
local Look = require("@/core/joined_screens")("ui/look")
local Objects = require("@/core/joined")("core/objects")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Zombies = require("@/core/zombies")

local MOST = 4 -- at once; the oldest goes first
local EVERY = 0.5 -- seconds between doses
local BREATHS = 8.0 -- times as fast as they use up their air
local HARM = 30.0 -- health a second, where the air does not kill
local PUFF_EVERY = 0.3
local SEEN_FROM = 50.0

type Source = {
    x: number,
    y: number,
    z: number,
    reach: number,
    until_when: number,
    strength: number,
    object: Objects.Object?,
}

local FreshAir = {}

local sources: { Source } = {}
local next_dose = 0.0
local next_puff = 0.0

local function shut(index: number)
    local s = table.remove(sources, index) :: Source
    if s.object ~= nil then
        Objects.remove(s.object)
    end
end

-- Lets clean air in at a place for some seconds. `model` also puts one of the game's objects there, and
-- `strength` makes it work that many times as fast.
function FreshAir.open(x: number, y: number, z: number, reach: number, seconds: number, model: string?, strength: number?)
    while #sources >= MOST do
        shut(1)
    end
    table.insert(sources, { x = x, y = y, z = z, reach = reach, until_when = Game.now + seconds, strength = strength or 1, object = if model ~= nil then Objects.create(model, x, y, z) else nil })
end

function FreshAir.count(): number
    return #sources
end

function FreshAir.clear()
    for i = #sources, 1, -1 do
        shut(i)
    end
end

local function dose(player: string)
    for _, zombie in table.clone(Zombies.list) do
        local x, y, z = nil, 0.0, 0.0
        if Game.exists(zombie.ped) and not Game.dead(zombie.ped) then
            x, y, z = Game.position(zombie.ped)
        end
        if x == nil then
            continue
        end
        for _, s in sources do
            if Game.distance(x, y, z, s.x, s.y, s.z) <= s.reach then
                Zombies.stagger(zombie, false)
                if Zombies.lifespan(zombie) < math.huge then
                    zombie.breathed += EVERY * BREATHS * s.strength
                else
                    Hits.splash(zombie, HARM * EVERY * s.strength, player)
                end
                break
            end
        end
    end
end

Events.on("tick", function()
    if #sources == 0 then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    for i = #sources, 1, -1 do
        local s = sources[i]
        if Game.now >= s.until_when then
            shut(i)
        elseif s.object ~= nil then
            Objects.settle(s.object)
        end
    end
    if not Game.exists(player) then
        return
    end
    if Game.now >= next_dose then
        next_dose = Game.now + EVERY
        dose(player)
    end
    if Game.now >= next_puff then
        next_puff = Game.now + PUFF_EVERY
        local px, py, pz = Game.position(player)
        for _, s in sources do
            if px ~= nil and Game.distance(px, py, pz, s.x, s.y, s.z) < SEEN_FROM then
                local turn = math.random() * math.pi * 2
                local speed = s.reach / 1.2
                Puffs.add({ x = s.x, y = s.y, z = s.z + 0.6, vx = math.cos(turn) * speed, vy = math.sin(turn) * speed, vz = 0.2, life = 1.2, size = 0.8, thick = 0.55, color = Look.FRESH })
            end
        end
    end
end)
Events.on("ended", FreshAir.clear)
Events.on("unload", FreshAir.clear)

return FreshAir
end

parts["core/gear"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What the things Bob sells do. The list itself is in bob.luau.

local Bob = require("@/bob")
local Events = require("@/core/events")
local FreshAir = require("@/core/joined")("core/fresh_air")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Hits = require("@/core/hits")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local BREATH_REACH = 30.0 -- metres
local FOCUS = 0 -- the game keeps focus in this slot
local DROPS_A_FRAME = 2 -- zombies, for the big breath
local FAN = "prop_am_fan_stand_01a"
local FAN_REACH = 6.0
local FAN_LASTS = 45.0
local DOWN_MS = 1500
local STAMINA = 540 -- ped config flag: never out of breath
local ARMOR_TAKES = 0.75 -- of every blow
local LOADS_FOR = 6.0 -- seconds; a gun arrives a few frames after it is bought
local LOADS_EVERY = 0.3
local HANDS_FOR = 20.0 -- seconds to get a gun into your hands; a zombie that holds you keeps them busy
local PLENTY = 240 -- rounds, when the game does not say how many you can carry
local BOUGHT = 0xE5191663 -- the game's reason for getting ammo
local SPLASH_REST = 0.15 -- seconds between splashes, so a shotgun's pellets make one

local cfg = Rules.values
local Gear = {}

Settings.number({ tab = "Rounds", key = "water_focus", label = "Focus from water", help = "How much of your focus meter one bottle fills.", unit = "%", default = 35, min = 5, max = 100, step = 5, presets = { 20, 35, 50, 100 } })
Settings.number({ tab = "Rounds", key = "food_health", label = "Health from food", help = "How much of your health one bite to eat gives back.", unit = "%", default = 40, min = 5, max = 100, step = 5, presets = { 20, 40, 60, 100 } })

Settings.number({ tab = "Rounds", key = "armor_strength", label = "Body armor takes", help = "How much damage it soaks up before it is worn out.", default = 150, min = 25, max = 500, step = 25, presets = { 100, 150, 250, 500 } })
Settings.number({ tab = "Rounds", key = "adrenaline_seconds", label = "Adrenaline lasts", help = "No zombie can hold you, and bites do half the damage.", unit = " s", default = 30, min = 10, max = 120, step = 5, presets = { 20, 30, 60, 90 } })

Gear.plugs = false -- bites do half the damage
Gear.armor = 0 -- how much harm it still takes

local owned: { [number]: any } = {}
local to_load: { [number]: { since: number, next: number, hold: boolean? } } = {} -- guns on their way
local in_hands: { weapon: number, till: number }? = nil -- the gun you are to hold next
local rush_until = 0.0
local next_hands = 0.0
local rush_lasts = 1.0
local rushing: string? = nil -- who has the adrenaline
local next_splash = 0.0
local to_drop: { Zombies.Zombie } = {} -- those the big breath has yet to drop
local logged_focus = false
local fullest = 13.0 -- the most focus seen so far; the meter ends at 13 at first and grows with the story
local whose = "" -- Jason and Lucia each have their own
local next_focus = 0.0

local function cloud(x: number, y: number, z: number, wide: number, count: number)
    for i = 1, count do
        local turn = i / count * math.pi * 2
        Puffs.add({ x = x, y = y, z = z, vx = math.cos(turn) * wide, vy = math.sin(turn) * wide, vz = 0.4, life = 0.7, size = 0.9, thick = 0.7, color = Look.FRESH })
    end
end

local function fill_ammo(player: string, weapon: number): (boolean, string)
    local ammo = Game.call("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", player, weapon)
    if type(ammo) ~= "number" or ammo == 0 then
        return false, "Hold a gun first"
    end
    local most = buffer.create(16)
    -- The game answers by the gun. By the kind of ammo, it said no for every gun Bob sells.
    if Game.call("WEAPON::GET_MAX_AMMO", "h,buf,u32->b", player, most, weapon) ~= true or buffer.readi32(most, 0) <= 0 then
        Game.call("WEAPON::GET_MAX_AMMO_BY_TYPE", "h,buf,u32->b", player, most, ammo)
    end
    local full = buffer.readi32(most, 0)
    if full <= 0 then
        full = PLENTY
    end
    local now = Game.call("WEAPON::GET_PED_AMMO_BY_TYPE", "h,u32->i32", player, ammo)
    if type(now) == "number" and now >= full then
        return false, "That one is full already"
    end
    Game.call("WEAPON::SET_PED_AMMO_BY_TYPE", "h,u32,i32,u32->", player, ammo, full, BOUGHT)
    return true, "Filled up"
end

-- How much focus there is, or nil when the game does not say.
local function focus_now(player: string): number?
    if not Game.valid(player) then
        return nil
    end
    local now = Game.call("PLAYER::_GET_PLAYER_SPECIAL_ABILITY_METER", "h,i32->f32", player, FOCUS)
    if type(now) ~= "number" or now ~= now then
        return nil
    end
    if player ~= whose then
        whose, fullest = player, 13.0
    end
    fullest = math.max(fullest, now)
    return now
end

-- Puts some in, and says whether there was room for it.
local function add_focus(player: string, percent: number): boolean
    local before = focus_now(player)
    Game.call("PLAYER::_CHANGE_PED_SPECIAL_ABILITY_METER", "h,i32,f32,b,b->", player, FOCUS, fullest * percent / 100, true, false)
    local after = focus_now(player)
    if not logged_focus then
        logged_focus = true
        Host.log(string.format("focus: was %s, now %s, the most seen is %.1f", tostring(before), tostring(after), fullest))
    end
    return before == nil or after == nil or after > before + 0.05 or before < fullest - 0.5
end

-- Water fills part of the game's own focus meter, which slows time while you aim.
local function water(player: string): (boolean, string)
    if Game.call("PLAYER::IS_SPECIAL_ABILITY_ENABLED", "h,i32->b", player, FOCUS) ~= true then
        return false, "You have no focus to fill up yet"
    end
    if not add_focus(player, cfg.water_focus) then
        return false, "Your focus is full"
    end
    return true, "Refreshing. Your head clears"
end

local function food(player: string): (boolean, string)
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
    if type(most) ~= "number" or type(now) ~= "number" or most <= 0 then
        return false, "You cannot eat right now"
    elseif now >= most then
        return false, "You are not hungry"
    end
    local after = math.min(most, now + math.ceil(most * cfg.food_health / 100))
    Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, after, Game.NOBODY, false, false)
    return true, "That hit the spot"
end

local function medicine(player: string): (boolean, string)
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
    if type(most) ~= "number" or type(now) ~= "number" or most <= 0 then
        return false, "Not right now"
    elseif now >= most then
        return false, "There is nothing wrong with you"
    end
    Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, most, Game.NOBODY, false, false)
    return true, "Good as new. Mostly"
end

-- What the last game did to you is not part of the next one.
Settings.switch({ tab = "Options", key = "start_healthy", label = "Start with full health", help = "Heals you when a game begins. Off: you go on with what you have.", default = true })
Events.on("started", function()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Settings.values.start_healthy and Game.exists(player) and not Game.dead(player) and medicine(player) then
        Host.log("you start with full health")
    end
end)

-- All your health and focus at once.
function Gear.second_wind(player: string): (boolean, string)
    local healed = medicine(player)
    local focus = Game.call("PLAYER::IS_SPECIAL_ABILITY_ENABLED", "h,i32->b", player, FOCUS) == true
    focus = focus and add_focus(player, 100)
    return healed or focus, if healed or focus then "Good as new" else "you are fine as you are"
end

-- Ammo for every gun you have used in this game, and for those that Bob sells.
function Gear.refill(player: string): (boolean, string)
    local guns = Hits.guns()
    for _, item in Bob.sells :: { any } do
        if item.gun and table.find(guns, item.weapon) == nil then
            table.insert(guns, item.weapon)
        end
    end
    local filled = 0
    for _, gun in guns do
        if Game.call("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,b->b", player, gun, 0, false) == true and fill_ammo(player, gun) then
            filled += 1
        end
    end
    return filled > 0, if filled > 0 then "Your guns are full" else "your guns are full already"
end

local function calm_down()
    if rushing ~= nil then
        Host.log("adrenaline: over")
        if Game.exists(rushing) then
            Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", rushing, STAMINA, false)
        end
        rushing = nil
    end
    rush_until = 0.0
    Grab.slippery = false
end

local function adrenaline(player: string): (boolean, string)
    if rushing ~= nil then
        return false, "One at a time. Doctor's orders"
    end
    rush_lasts = cfg.adrenaline_seconds
    rushing, rush_until = player, Game.now + rush_lasts
    Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", player, STAMINA, true)
    Grab.free(player)
    Grab.slippery = true
    local focus = "not yours yet"
    if Game.call("PLAYER::IS_SPECIAL_ABILITY_ENABLED", "h,i32->b", player, FOCUS) == true then
        local was = focus_now(player)
        add_focus(player, 100)
        focus = string.format("was %s, now %s", tostring(was), tostring(focus_now(player)))
    end
    Host.log(string.format("adrenaline: works for %d s; focus: %s", rush_lasts, focus))
    return true, "nothing can hold you for " .. rush_lasts .. " seconds"
end

-- How many seconds the adrenaline has left, and how many it had.
function Gear.rush(): (number, number)
    return if rushing ~= nil then math.max(0, rush_until - Game.now) else 0, rush_lasts
end

local function armor(): (boolean, string)
    if Gear.armor >= cfg.armor_strength then
        return false, "Yours is still like new"
    end
    Gear.armor = cfg.armor_strength
    return true, "Snug. Mind the bite marks"
end

-- What is left of a blow from a zombie once your gear has had its share.
function Gear.softens(damage: number): number
    if rushing ~= nil then
        damage *= 0.5
    end
    if Gear.armor > 0 then
        local takes = math.min(damage * ARMOR_TAKES, Gear.armor)
        Gear.armor -= takes
        damage -= takes
    end
    return damage
end

function Gear.big_breath(player: string): (boolean, string)
    local x, y, z = Game.position(player)
    if x == nil then
        return false, "Not here"
    end
    local dropped = 0
    for _, zombie in table.clone(Zombies.list) do
        local zx, zy, zz = nil, 0.0, 0.0
        if Game.exists(zombie.ped) then
            zx, zy, zz = Game.position(zombie.ped)
        end
        if zx ~= nil and not zombie.boss and table.find(to_drop, zombie) == nil and Game.distance(x, y, z, zx, zy, zz) <= BREATH_REACH then
            Grab.break_hold(zombie.ped)
            table.insert(to_drop, zombie)
            dropped += 1
        end
    end
    if dropped == 0 then
        return false, "Keep it until there are zombies about"
    end
    cloud(x, y, z, 9, 14)
    return true, string.format("%d of them down", dropped)
end

local function fan(player: string): (boolean, string)
    local x, y, z = Game.position(player)
    if x == nil or Game.in_vehicle(player) then
        return false, "Not in here"
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0
    FreshAir.open(x - math.sin(heading) * 1.2, y + math.cos(heading) * 1.2, z - 0.9, FAN_REACH, FAN_LASTS, FAN)
    return true, "It is right in front of you"
end

-- Hands over something from the list. Returns whether it worked, and a few words to show.
function Gear.give(item: any, player: string): (boolean, string)
    if item.does == "ammo" then
        return fill_ammo(player, Hits.weapon(player))
    elseif item.does == "water" then
        return water(player)
    elseif item.does == "food" then
        return food(player)
    elseif item.does == "medicine" then
        return medicine(player)
    elseif item.does == "adrenaline" then
        return adrenaline(player)
    elseif item.does == "armor" then
        return armor()
    elseif item.does == "fan" then
        return fan(player)
    elseif item.does == "breath" then
        return Gear.big_breath(player)
    elseif item.does == "plugs" then
        if Gear.plugs then
            return false, "You are wearing them"
        end
        Gear.plugs = true
        return true, "They suit you"
    elseif item.weapon ~= nil then
        -- A new gun can take the place of an old one, so it may be gone again.
        if to_load[item.weapon] ~= nil or (owned[item.weapon] ~= nil and Game.call("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,b->b", player, item.weapon, 0, false) ~= false) then
            return false, "You have it already"
        end
        if not Host.give_weapon(player, item.weapon) then
            return false, "The game would not hand it over"
        end
        owned[item.weapon] = item
        if item.gun then
            to_load[item.weapon] = { since = Game.now, next = Game.now + LOADS_EVERY }
        end
        return true, "All yours"
    end
    return false, "Bob has run out"
end

-- Takes a gun that was just handed over in the hands as soon as it is there.
function Gear.hold(weapon: number)
    if to_load[weapon] ~= nil then
        to_load[weapon].hold = true
    end
end

-- Tries until it is seen in your hands.
local function take_in_hands(player: string)
    local next_one = in_hands :: { weapon: number, till: number }
    if Game.now > next_one.till then
        Host.log(string.format("gun 0x%08X did not get into your hands", next_one.weapon))
        in_hands = nil
    elseif Game.exists(player) and not Grab.is_held(player) then
        if Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", player) == next_one.weapon then
            in_hands = nil
            return
        end
        Game.call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", player, next_one.weapon, true, 0, false, false, 0)
    end
end

-- Bob's extras stop working. The weapons themselves are yours to keep.
function Gear.clear()
    table.clear(owned)
    table.clear(to_load)
    table.clear(to_drop)
    in_hands = nil
    Gear.plugs = false
    Gear.armor = 0
    calm_down()
end

Zombies.soften(Gear.softens)

Events.on("tick", function()
    if Game.now >= next_focus or next_focus > Game.now + 5 then
        next_focus = Game.now + 1
        focus_now(Game.call("PLAYER::PLAYER_PED_ID", "->h")) -- so that we know how much fits in
    end
    for _ = 1, math.min(DROPS_A_FRAME, #to_drop) do
        local zombie = table.remove(to_drop, 1) :: Zombies.Zombie
        if table.find(Zombies.list, zombie) ~= nil and Game.exists(zombie.ped) then
            Game.kill(zombie.ped, Game.NOBODY)
        end
    end
    if rushing ~= nil and Game.now >= rush_until then
        calm_down()
    end
    for weapon, load in to_load do
        if Game.now >= load.next then
            load.next = Game.now + LOADS_EVERY
            local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
            local got = Game.exists(player) and Game.call("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,b->b", player, weapon, 0, false) == true
            if got then
                local loaded, words = fill_ammo(player, weapon)
                Host.log(string.format("gun 0x%08X arrived, ammo: %s", weapon, if loaded then "filled" else words))
            end
            if got and load.hold then
                in_hands = { weapon = weapon, till = Game.now + HANDS_FOR }
                next_hands = 0.0
            end
            if got or Game.now - load.since > LOADS_FOR then
                to_load[weapon] = nil
                if not got then
                    Host.log(string.format("gun 0x%08X did not arrive", weapon))
                end
            end
        end
    end
    if in_hands ~= nil and Game.now >= next_hands then
        next_hands = Game.now + LOADS_EVERY
        take_in_hands(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    end
end)

Events.on("hit", function(z, _, weapon)
    local item = owned[weapon]
    if item == nil then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y, height = Game.position(z.ped)
    if item.damage ~= nil and not Game.dead(z.ped) then
        Hits.bonus(z, item.damage, player)
    end
    if item.knock and not z.boss and not Game.dead(z.ped) then
        Game.knock_over(z.ped, DOWN_MS)
    end
    if item.slow then
        Zombies.stagger(z, true)
    end
    if item.splash == nil or x == nil or Game.now < next_splash then
        return
    end
    next_splash = Game.now + SPLASH_REST
    cloud(x, y, height + 0.3, item.reach, 8)
    for _, other in table.clone(Zombies.list) do
        if other ~= z and Game.exists(other.ped) then
            local ox, oy, oz = Game.position(other.ped)
            if ox ~= nil and Game.distance(x, y, height, ox, oy, oz) <= item.reach then
                Hits.splash(other, item.splash, player)
            end
        end
    end
end)

return Gear
end

parts["core/goal"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What you have to do to win. A mode says it with `goal`, and it shows large when the mode begins. A mode that goes on
-- after you have won calls Goal.win, and you pick whether you take the win or play on.

local Cue = require("@/ui/cue")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")

local ASK_ME, PLAY_ON, END_IT = "Ask me", "Play on", "End it"
local SAYS_AFTER = 1.0 -- seconds after the start
local SAYS_BY = 20.0 -- seconds; Outbreak only knows its goal once somebody has turned
local ASKS_AFTER = 3.0 -- seconds after the win, so that you see it first
local ENDS_AFTER = 4.0

Settings.switch({ tab = "Options", key = "goal_words", label = "Tell me the goal", help = "What you have to do to win, in large letters when a mode starts.", default = true })
Settings.choice({ tab = "Options", key = "after_win", label = "After a win", help = "In Rounds and as the zombie, you can keep playing for a better score.", default = ASK_ME, options = { ASK_ME, PLAY_ON, END_IT } })

local cfg = Settings.values
local Goal = {}

Goal.won = false -- in this game
Goal.won_at = "" -- how long that took

local says_at = math.huge
local asks_at, ends_at = math.huge, math.huge
local waiting = false -- for your answer
local why, on_take = "", nil :: (() -> ())?

-- True from the win until you have picked what comes next. Nothing should run out in the meantime.
function Goal.holding(): boolean
    return asks_at < math.huge or ends_at < math.huge or waiting
end

local HOW_TO_WIN = "HOW TO WIN"

local function reset()
    if waiting then
        Shop.close()
    end
    says_at, asks_at, ends_at, waiting = math.huge, math.huge, math.huge, false
    on_take = nil
end

local function play_on()
    asks_at, waiting = math.huge, false
    Notices.say("You have won. Now see how far you get")
    Host.log("goal: playing on")
end

local function take()
    local fn = on_take
    reset()
    Host.log("goal: taking the win")
    if fn ~= nil then
        fn()
    end
end

-- Call when the goal is reached. Only the first time in a game counts. `key` is what unlocks.luau goes by, `words` what
-- you did, such as "Round 10 survived", and `finish` ends the mode as a win.
function Goal.win(key: string, words: string, finish: () -> ())
    if Goal.won then
        return
    end
    Goal.won, Goal.won_at = true, Score.time()
    why, on_take = words, finish
    Host.log(string.format("goal: won after %s, %s", Goal.won_at, words))
    Score.did(key)
    Cue.show("YOU WIN!", words, true, nil)
    if cfg.after_win == END_IT then
        ends_at = Game.now + ENDS_AFTER
    elseif cfg.after_win == ASK_ME then
        asks_at = Game.now + ASKS_AFTER
    else
        play_on()
    end
end

local function ask()
    asks_at = math.huge
    waiting = Shop.open({
        title = "You win!",
        fresh = true,
        items = {
            { name = "Play on", help = why .. ". Keep going for a better score. The win stays yours" },
            { name = "Take the win", help = why .. ". End it here, with your scorecard", take = true },
        },
        price = function()
            return ""
        end,
        buy = function(item)
            if item.take then
                take()
            else
                Shop.close()
                play_on()
            end
            return ""
        end,
    })
    if not waiting then
        play_on()
    end
end

Events.on("starting", function()
    reset()
    Goal.won, Goal.won_at = false, ""
end)
Events.on("started", function()
    if not Score.practice then -- a question or a stage is on the screen in a test run
        says_at = Game.now + SAYS_AFTER
    end
end)
Events.on("ended", function()
    reset()
    Cue.clear(HOW_TO_WIN) -- it may still wait for the phone to be put away
end)
Events.on("unload", reset)

Events.on("tick", function()
    if Outbreak.phase == "off" then
        return
    end
    if Game.now >= says_at and (Outbreak.phase ~= "searching" or Game.now >= says_at + SAYS_BY) then
        says_at = math.huge
        local mode = Outbreak.mode :: any
        local words = if mode ~= nil and mode.goal ~= nil and cfg.goal_words then mode.goal() else nil
        if words ~= nil then
            Cue.show(HOW_TO_WIN, words, true, nil)
        end
    end
    if Game.now >= ends_at then
        take()
    elseif Game.now >= asks_at then
        ask()
    elseif waiting and not Shop.is_open() then
        play_on() -- closed without an answer
    end
end)

return Goal
end

parts["core/history"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Our own lines from vise.log, kept for the last few times the game was played. VISE empties vise.log at every
-- start of the game, so after a crash and a restart it no longer says what happened. "Collect the logs" in the
-- download makes a text file of them.

local Host = require("@/host")

local KEY = "history"
local SESSIONS = 5
local FIRST, LAST = 1500, 3500 -- characters of one session that are kept: from its start, and from its end
local WAIT = 2.0 -- seconds after a new line, so that a burst of them is saved in one go
local REST = 10.0 -- seconds between saves
local REST_IN_TROUBLE = 1.0 -- the same after something went wrong, in case the game crashes next

local History = {}

local before: { string } = {}
local first, last = "", ""
local cut = false -- something between the two was left out
local dirty_for: number? = nil
local since_save = REST
local trouble = false

local function add(text: string, problem: boolean)
    trouble = trouble or problem
    local line = string.sub(Host.stamp(), -8) .. " " .. (string.gsub(text, "[%c]", " ")) .. "\n"
    if not cut and #first + #line <= FIRST and last == "" then
        first ..= line
    else
        last ..= line
        if #last > LAST then
            cut = true
            local from = string.find(last, "\n", #last - LAST, true) or 0
            last = string.sub(last, from + 1)
        end
    end
    dirty_for = dirty_for or 0
end

function History.save()
    local sessions = table.clone(before)
    table.insert(sessions, first .. (if cut then "(left out)\n" else "") .. last)
    local fine, saved = pcall(Host.save, KEY, sessions)
    if (not fine or not saved) and #before > 0 then
        table.remove(before, 1) -- too much in all, so the oldest goes; the next save tries again
    else
        dirty_for = nil
    end
    since_save = 0
    trouble = false
end

-- Every frame, with the seconds since the last one.
function History.tick(dt: number)
    since_save += dt
    if dirty_for ~= nil then
        dirty_for += dt
        if (dirty_for >= WAIT and since_save >= REST) or (trouble and since_save >= REST_IN_TROUBLE) then
            History.save()
        end
    end
end

local kept = Host.load(KEY)
if type(kept) == "table" then
    for i = math.max(1, #kept - SESSIONS + 2), #kept do
        if type(kept[i]) == "string" then
            table.insert(before, kept[i])
        end
    end
end
first = string.format("%s, version %d, VISE %s\n", Host.stamp(), require("@/version").number, Host.vise_version())
Host.logged = add

return History
end

parts["core/hold"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Something that has to keep going at one place while zombies come for it: it only gets further while you and
-- the one you look after are both there.

local Companion = require("@/core/joined")("core/companion")
local Game = require("@/core/game")
local Notices = require("@/ui/notices")

local REMIND_EVERY = 8.0
local HEIGHT = 6.0 -- metres up or down that still count as there

type Hold = { x: number, y: number, z: number, reach: number, seconds: number, done: number, at: number, remind_at: number }

local Hold = {}

function Hold.new(x: number, y: number, z: number, reach: number, seconds: number): Hold
    return { x = x, y = y, z = z, reach = reach, seconds = seconds, done = 0, at = Game.now, remind_at = Game.now + REMIND_EVERY }
end

-- Call a few times a second. True once it is finished.
function Hold.tick(h: Hold, player: string): boolean
    local step = Game.now - h.at
    h.at = Game.now
    local x, y, z = Game.position(player)
    local here = x ~= nil and Game.distance(x, y, 0, h.x, h.y, 0) <= h.reach and math.abs(z - h.z) <= HEIGHT
    local working = Companion.is_near(h.x, h.y, h.z, h.reach)
    if here and working then
        h.done += step
    elseif Game.now >= h.remind_at then
        h.remind_at = Game.now + REMIND_EVERY
        Notices.say(if here then "It has stopped. Get your scientist back on their feet" else "It has stopped. Go back")
    end
    return h.done >= h.seconds
end

-- From 0 to 1.
function Hold.part(h: Hold): number
    return math.clamp(h.done / h.seconds, 0, 1)
end

function Hold.words(h: Hold): string
    return string.format("%d%%", math.floor(Hold.part(h) * 100))
end

return Hold
end

parts["core/landed"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Where your bullets really landed on a zombie. For limbs.luau and guts.luau in the add-ons, which need the exact spot.
--
-- What bullets.luau goes by is the line you look along. That is right when you aim, but not from the hip at somebody a
-- step away, nor for a shotgun, whose pellets spread and throw the body before anybody can look. The game itself keeps
-- the places for one frame, so it is asked for them. Where it does not say, the line you look along still counts.
--
-- Fires "landed" with the zombie and what was hit, or with nothing hit and true for the head by that line. What was hit
-- is worked out right away, because a body moves on until the event comes.

local Bodies = require("@/core/joined")("core/body_parts")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Rules = require("@/core/rules")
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
local SEARCHED = 2 -- bodies in one frame that are gone over piece by piece; for the others the line you look along counts

type Spot = Bodies.Spot
type Hit = Bodies.Hit
type Ball = Bodies.Ball
type Limb = Bodies.Limb
type Aimed = { ped: string, hit: Hit, at: number }
type Was = { ped: string, balls: { Ball }, hips: Spot?, neck: Spot? }
type Guess = { z: any, ped: string, head: boolean, hit: Hit, at: number }

local cfg = Rules.values
local guesses: { [any]: Guess } = {} -- by zombie
local aimed: { [any]: Aimed } = {} -- what the line you look along went through in your last shot
local into_belly: { [any]: number } = {} -- when that line last went through the belly, behind an arm too
local told: { [any]: number } = {} -- when the game last said something about it
local until_at = -math.huge
local lines = 0
local searched = 0 -- in this frame
local was: { [any]: Was } = {} -- where the parts of those you look at were in the frame before
local place = buffer.create(16)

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
    local best: Ball?, nearest = nil, LINE_WIDER
    for _, ball in balls do
        local along = (ball.x - cx) * dx + (ball.y - cy) * dy + (ball.z - cz) * dz
        local off = Game.distance(cx + dx * along, cy + dy * along, cz + dz * along, ball.x, ball.y, ball.z) / ball.radius
        if along > 0 and off < nearest then
            best, nearest = ball, off
        end
    end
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
            if bullets > 0 or hit.limb ~= nil or hit.belly then
                table.insert(hits, hit)
            end
        end
    end
    if bullets == 0 and #hits == 0 then
        return nil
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
    return z.gruesome and Game.exists(z.ped) and Bodies.may_break(z)
end

-- Remembers where the parts of those are that you look at: the nearest two around the middle of the screen.
local function remember()
    local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
    local near: { { z: any, along: number } } = {}
    if cx ~= nil then
        for _, z in Zombies.list do
            local x, y, height = nil, 0.0, 0.0
            if z.gruesome and Game.exists(z.ped) then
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
        if Bodies.may_break(z) then
            local hips, neck = Bodies.trunk(z.ped)
            was[z] = { ped = z.ped, balls = Bodies.balls(z.ped), hips = hips, neck = neck }
        end
    end
end

Events.on("struck", function(z, head, x, y, height)
    if not (cfg.limbs or cfg.guts) or not wanted(z) then
        return
    end
    if guesses[z] == nil and Game.now - (told[z] or -math.huge) > SAME then
        guesses[z] = { z = z, ped = z.ped, head = head, hit = Bodies.hit_at(z.ped, { x = x, y = y, z = height }), at = Game.now }
    end
end)

Events.on("tick", function()
    if not (cfg.limbs or cfg.guts) or cfg.blood ~= "Gory" or #Zombies.list == 0 then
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
        if Game.now - guess.at >= WAIT then
            guesses[z] = nil
            if guess.ped == z.ped and Game.exists(z.ped) then
                Events.fire("landed", z, if guess.head then {} else { guess.hit }, guess.head)
            end
        end
    end
end)

local function forget(z: any)
    guesses[z], aimed[z], told[z], was[z], into_belly[z] = nil, nil, nil, nil, nil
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
    table.clear(told)
    table.clear(was)
end)

return true
end

parts["core/objects"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Puts the game's own objects in the world and takes them away again.

local Game = require("@/core/game")
local Host = require("@/host")

local FIND_FOR = 5.0 -- seconds to wait for one to appear
local NEAR = 2.0 -- metres from where it was put, unless `find` is told otherwise

type Object = { model: string, x: number, y: number, z: number, handle: string?, since: number }

local Objects = {}

-- The game does not hand over what it makes, so it has to be looked for.
function Objects.find(object: Object, within: number?): string?
    for _, mission in { true, false } do
        local handle = Game.call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", object.x, object.y, object.z, within or NEAR, Host.model_hash(object.model), 0, mission)
        if Game.exists(handle) then
            return handle
        end
    end
    return nil
end

function Objects.create(model: string, x: number, y: number, z: number): Object
    Game.call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", Host.model_hash(model), x, y, z, false)
    return { model = model, x = x, y = y, z = z, handle = nil, since = Game.now }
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
    -- One that took so long that it was never found is looked for once more.
    local handle = object.handle or Objects.find(object)
    if handle ~= nil and Game.exists(handle) then
        local out = buffer.create(16)
        buffer.writestring(out, 0, handle, 16)
        Game.gone[handle] = true -- two of the same close together can share the one that was found
        Game.call("OBJECT::DELETE_OBJECT", "buf->", out)
    end
end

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

return function(name: string): any
    local part = made[name]
    if part == nil then
        part = parts[name]()
        made[name] = part
    end
    return part
end
