-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Where a shot hit a body, and who may lose anything at all. For limbs.luau in the add-ons.
--
-- Never a child: the game's few are left out by name, and so is everybody whose legs are not measured to be as long as
-- those of a grown person. There is no setting for that.

local Game = require("@/core/game")
local Hits = require("@/core/hits")
local Host = require("@/host")
local Kinds = require("@/core/kinds")

local BALL = 0.8 -- how much of its thickness a ball in a limb has
local TRUNK, TRUNK_FROM = 0.17, 0.25 -- metres for a ball in the body, and how far up from the hips to the neck they begin
local GROWN = 0.68 -- metres from the hip down to the ankle: those of a grown person are longer

-- The game's own numbers for the parts: a hand, a forearm and a whole arm, or a foot, a lower leg and a whole leg.
export type Limb = { name: string, first: number, leg: boolean, bones: { string }, thick: { number }, tip: number }
local LIMBS: { Limb } = {}
for i, side in { "L", "R" } do
    local word = if side == "L" then "left " else "right "
    table.insert(LIMBS, { name = word .. "arm", first = i * 3, leg = false, bones = { "SKEL_" .. side .. "_UpperArm", "SKEL_" .. side .. "_Forearm", "SKEL_" .. side .. "_Hand" }, thick = { 0.10, 0.09, 0.09 }, tip = 0.15 })
    table.insert(LIMBS, { name = word .. "leg", first = 6 + i * 3, leg = true, bones = { "SKEL_" .. side .. "_Thigh", "SKEL_" .. side .. "_Calf", "SKEL_" .. side .. "_Foot" }, thick = { 0.14, 0.11, 0.11 }, tip = 0.12 })
end
local HIPS, NECK = "SKEL_Pelvis", "SKEL_Neck1"
local CHEST = 0.20 -- half as thick as a body: a hit nearer to its middle than to an arm is not one in the arm

local CHILDREN = { "cs_tomas_baby", "cs_tomas_toddler", "cs_tomas_kid", "cs_tomas_cousin_00", "cs_tomas_cousin_01", "cs_tomas_cousin_02", "cs_kat_baby", "cs_rafanavarro" }
local is_child: { [string]: boolean } = {}
for _, name in CHILDREN do
    is_child[string.upper(tostring(Host.model_hash(name)))] = true
end

-- What counts as more than one shot, by the game's groups of weapons.
local HEAVY = { [Host.signed_hash("GROUP_SHOTGUN")] = 2, [Host.signed_hash("GROUP_SNIPER")] = 4 }

export type Spot = { x: number, y: number, z: number }

export type Hit = { limb: Limb?, piece: number }
export type Ball = { x: number, y: number, z: number, radius: number, limb: Limb?, piece: number }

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

-- Whether anything may come off this one at all.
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

-- Balls that fill the arms, the legs and, last, the body, to ask the game which of them a bullet landed in. A little thinner
-- than the parts are taken to be elsewhere, so that a pellet in the chest is not one in the arm beside it.
function Bodies.balls(ped: string): { Ball }
    local model = model_of(ped)
    local balls: { Ball } = {}
    local function row(limb: Limb?, piece: number, a: Spot, b: Spot, from: number, to: number, radius: number)
        local steps = math.max(1, math.ceil(apart(a, b) * (to - from) / radius))
        for i = 1, steps do
            local part = from + (to - from) * (i - 0.5) / steps
            table.insert(balls, { x = a.x + (b.x - a.x) * part, y = a.y + (b.y - a.y) * part, z = a.z + (b.z - a.z) * part, radius = radius, limb = limb, piece = piece })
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
    local hips, neck = spot_of(ped, model, HIPS), spot_of(ped, model, NECK)
    if hips ~= nil and neck ~= nil then
        row(nil, 0, hips, neck, TRUNK_FROM, 1, TRUNK)
    end
    return balls
end

-- What a bullet at this spot hit: an arm or a leg, or nothing that can come off.
function Bodies.hit_at(ped: string, spot: Spot): Hit
    local limb, piece = Bodies.hit_limb(ped, spot.x, spot.y, spot.z)
    return { limb = limb, piece = piece }
end

-- How many shots one from what you hold counts as.
function Bodies.shot_weight(): number
    local group = Game.call("WEAPON::GET_WEAPONTYPE_GROUP", "u32->i32", Hits.weapon(Game.call("PLAYER::PLAYER_PED_ID", "->h")))
    return HEAVY[group] or 1
end

return Bodies
