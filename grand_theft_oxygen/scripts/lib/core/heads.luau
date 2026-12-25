-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Where a zombie's head really is, also when it is on the ground.
--
-- The game has more than one way to ask. Which of them it answers, and rightly, is found out for each character while
-- one of them stands upright, when it is known where a head has to be, or lying down, if head and hips are both told.
-- Without an answer, one that is down is known by other signs, and Heads.at says that it does not know the head.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Zombies = require("@/core/zombies")

local HEAD, HIPS = 31086, 11816 -- the game's numbers for SKEL_Head and SKEL_Pelvis
local STANDING = 0.65 -- metres from the middle of a body up to the head, for when the game does not tell
local TO_THE_MIDDLE = 0.07 -- metres on from the bone, which is at the top of the neck, into the head
local LOWEST, HIGHEST, ASIDE = 0.45, 1.1, 0.45 -- metres: where the head of someone upright can be, from the middle of the body
local FURTHEST = 4.0 -- metres: a body that slid away from where the game says it is
local FLAT = 0.6 -- the way from hips to head climbs less than this: it is not upright
local LOW = 0.6 -- metres: the middle of a body this close to the ground is not standing
local BONES = 400 -- the most a character has
local LEARN_EVERY = 0.25
local NECK_TO_HIPS = { 0.35, 0.95 } -- metres: how far those two are apart on a grown person
local LEARN_TRIES = 8 -- a character that is bent over or in a car now may stand straight a little later

export type Head = {
    x: number,
    y: number,
    z: number,
    down: boolean, -- it is lying or bent over
    known: boolean, -- false: the game did not say, and this is where it would be if it stood
    hips: boolean, -- the game says where the hips are too, so lx, ly, lz is not a guess
    lx: number, -- the hips
    ly: number,
    lz: number,
}
-- One piece of a body: from one point to another, and how thick it is around that line.
export type Piece = { x: number, y: number, z: number, tx: number, ty: number, tz: number, thick: number }
type Way = { name: string, head: number, hips: number?, on: number }

-- Arms and legs, from the body outward, with how far apart the bones of a grown person can be. The first is measured from
-- the hips for a leg, and from the head for an arm.
type Limb = { bones: { string }, from_head: boolean, first: number, thick: number }
local LIMBS: { Limb } = {}
for _, side in { "L", "R" } do
    table.insert(LIMBS, { bones = { "SKEL_" .. side .. "_Thigh", "SKEL_" .. side .. "_Calf", "SKEL_" .. side .. "_Foot" }, from_head = false, first = 0.35, thick = 0.14 })
    table.insert(LIMBS, { bones = { "SKEL_" .. side .. "_UpperArm", "SKEL_" .. side .. "_Forearm", "SKEL_" .. side .. "_Hand" }, from_head = true, first = 0.5, thick = 0.11 })
end
local SHORTEST, LONGEST = 0.1, 0.65 -- metres from one of these to the next
local TRUNK = 0.24 -- half as wide as a chest with the clothes on
local TRUNK_DOWN = 0.19 -- half as thick as one on the ground, which you see from its side
local SHOULDERS = 0.7 -- how far up from the hips to the head the chest goes; the head is not part of it
local LEGS = 0.9 -- metres down from the hips, for when the game does not say where the legs are

local Heads = {}

local limb_bones: { [string]: { { number } } } = {} -- by character: the numbers of those bones, in the order of LIMBS

local ways: { [string]: Way | false } = {} -- by character; false when nothing answers
local tries: { [string]: number } = {}
local next_learn = 0.0

local function by_number(ped: string, bone: number): (number?, number, number)
    local x, y, z = Game.call("PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", ped, bone, 0.0, 0.0, 0.0)
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" or (x == 0 and y == 0 and z == 0) then
        return nil, 0, 0
    end
    return x, y, z
end

local function by_place(ped: string, bone: number?): (number?, number, number)
    if type(bone) ~= "number" or bone < 0 then
        return nil, 0, 0
    end
    local x, y, z = Game.call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", ped, bone)
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" or (x == 0 and y == 0 and z == 0) then
        return nil, 0, 0
    end
    return x, y, z
end

local function read(ped: string, way: Way, bone: number?): (number?, number, number)
    if way.name == "number" then
        return by_number(ped, bone :: number)
    end
    return by_place(ped, bone)
end

local function model_of(ped: string): string
    return tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped))
end

-- Whether it is on the ground, going by everything but its bones.
function Heads.is_down(ped: string): boolean
    if Game.call("PED::IS_PED_RAGDOLL", "h->b", ped) == true or Game.call("PED::_IS_PED_LYING_DOWN", "h->b", ped) == true then
        return true
    end
    local up = Game.call("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", "h,b->f32", ped, false)
    return type(up) == "number" and up > -1 and up < LOW
end

local function candidates(ped: string): { Way }
    return {
        { name = "number", head = HEAD, hips = HIPS, on = TO_THE_MIDDLE },
        {
            name = "index",
            head = Game.call("PED::GET_PED_BONE_INDEX", "h,i32->i32", ped, HEAD) or -1,
            hips = Game.call("PED::GET_PED_BONE_INDEX", "h,i32->i32", ped, HIPS),
            on = TO_THE_MIDDLE,
        },
        {
            name = "name",
            head = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash("SKEL_Head")) or -1,
            hips = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash("SKEL_Pelvis")),
            on = TO_THE_MIDDLE,
        },
    }
end

-- Goes through all the bones of someone upright: the head is just below the highest one, the hips are in the middle.
local function search(ped: string, x: number, y: number, z: number): Way?
    local bones: { { i: number, x: number, y: number, z: number } } = {}
    local top, missing = -math.huge, 0
    for i = 0, BONES - 1 do
        local bx, by, bz = by_place(ped, i)
        if bx == nil then
            missing += 1
            if missing >= 8 then
                break
            end
        else
            missing = 0
            table.insert(bones, { i = i, x = bx - x, y = by - y, z = bz - z })
            if math.abs(bx - x) < ASIDE and math.abs(by - y) < ASIDE and bz - z < HIGHEST then
                top = math.max(top, bz - z)
            end
        end
    end
    if top < LOWEST then
        return nil
    end
    local tx, ty, count = 0, 0, 0 -- the middle of all that is as high as a head
    for _, b in bones do
        if b.z > top - 0.2 and b.z <= top and math.abs(b.x) < ASIDE and math.abs(b.y) < ASIDE then
            tx, ty, count = tx + b.x, ty + b.y, count + 1
        end
    end
    tx, ty = tx / count, ty / count
    local head, head_off, hips, hips_off = -1, math.huge, nil, math.huge
    for _, b in bones do
        local off = Game.distance(b.x, b.y, b.z, tx, ty, top - 0.12)
        if off < head_off then
            head, head_off = b.i, off
        end
        off = Game.distance(b.x, b.y, b.z, 0, 0, 0)
        if off < hips_off then
            hips, hips_off = b.i, off
        end
    end
    return { name = "search", head = head, hips = hips, on = 0 }
end

local function learn(ped: string, model: string, upright: boolean)
    local x, y, z = Game.position(ped)
    if x == nil then
        return
    end
    local said = {}
    local found: Way? = nil
    for _, way in candidates(ped) do
        local hx, hy, hz = read(ped, way, way.head)
        if hx == nil then
            table.insert(said, way.name .. " nothing")
        else
            table.insert(said, string.format("%s %.2f %.2f %.2f", way.name, hx - x, hy - y, hz - z))
            local lx, ly, lz = read(ped, way, way.hips)
            local long = if lx ~= nil then Game.distance(hx, hy, hz, lx, ly, lz) else 0
            -- Two bones that far apart, both on the body, are a head and hips, however it stands.
            if found == nil and long > NECK_TO_HIPS[1] and long < NECK_TO_HIPS[2] and lx ~= nil and Game.distance(lx, ly, lz, x, y, z) < NECK_TO_HIPS[2] then
                found = way
            end
            if found == nil and upright and math.abs(hx - x) < ASIDE and math.abs(hy - y) < ASIDE and hz - z > LOWEST and hz - z < HIGHEST then
                found = way
            end
        end
    end
    if found == nil and not upright then
        return -- it has to stand first
    end
    if found == nil then
        if not Host.may_search_bones() then
            return -- another time
        end
        found = search(ped, x, y, z)
        tries[model] = (tries[model] or 0) + 1
        if found == nil and tries[model] < LEARN_TRIES then
            return
        end
    end
    ways[model] = found or false
    Host.log(string.format("head of %s %s: %s; using %s", model, if upright then "upright" else "down", table.concat(said, ", "), if found ~= nil then string.format("%s, bone %d", found.name, found.head) else "none"))
end

-- The head of this body, whose middle the game says is at x, y, z.
function Heads.at(ped: string, x: number, y: number, z: number): Head
    local model = model_of(ped)
    if ways[model] == nil and Heads.is_down(ped) then -- it fell before anyone like it was seen standing (bug 90)
        learn(ped, model, false)
    end
    local way = ways[model]
    if way then -- never one that has not been right
        local hx, hy, hz = read(ped, way, way.head)
        if hx ~= nil and Game.distance(hx, hy, hz, x, y, z) < FURTHEST then
            local lx, ly, lz = read(ped, way, way.hips)
            local long = if lx ~= nil then Game.distance(hx, hy, hz, lx, ly, lz) else 0
            local sure = long >= 0.2 and long <= 1.3
            if not sure then -- those can't be the hips
                lx, ly, lz = x, y, z
                long = Game.distance(hx, hy, hz, x, y, z)
            end
            local on = if long > 0.2 and long < 1.6 then way.on / long else 0
            if on == 0 and way.on > 0 then
                lx, ly, lz = hx, hy, hz -- only the head is sure
            end
            return {
                x = hx + (hx - lx :: number) * on,
                y = hy + (hy - ly) * on,
                z = hz + (hz - lz) * on,
                down = if lx == hx and ly == hy and lz == hz then Heads.is_down(ped) else (hz - lz) / long < FLAT,
                known = true,
                hips = sure,
                lx = lx :: number,
                ly = ly,
                lz = lz,
            }
        end
    end
    return { x = x, y = y, z = z + STANDING, down = Heads.is_down(ped), known = false, hips = false, lx = x, ly = y, lz = z }
end

local function numbers_for(ped: string, model: string): { { number } }
    local all = limb_bones[model]
    if all == nil then
        all = {}
        for i, limb in LIMBS do
            all[i] = {}
            for k, name in limb.bones do
                local number = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash(name))
                all[i][k] = if type(number) == "number" then number else -1
            end
        end
        limb_bones[model] = all
    end
    return all
end

-- The body as it is right now, piece by piece, for a head that is known. Also says how many arms and legs the game told of.
function Heads.pieces(ped: string, head: Head): ({ Piece }, number)
    local hx, hy, hz = head.lx, head.ly, head.lz
    if not head.hips then
        local x, y, z = Game.position(ped)
        if x ~= nil then
            hx, hy, hz = x, y, z
        end
    end
    local trunk = if head.down then TRUNK_DOWN else TRUNK
    local pieces: { Piece } = {
        {
            x = hx,
            y = hy,
            z = hz,
            tx = hx + (head.x - hx) * SHOULDERS,
            ty = hy + (head.y - hy) * SHOULDERS,
            tz = hz + (head.z - hz) * SHOULDERS,
            thick = trunk,
        },
    }
    local told, legs = 0, 0
    for i, numbers in numbers_for(ped, model_of(ped)) do
        local limb = LIMBS[i]
        local px, py, pz = hx, hy, hz
        if limb.from_head then
            px, py, pz = head.x, head.y, head.z
        end
        local found: { Piece } = {}
        for k, number in numbers do
            local x, y, z = by_place(ped, number)
            local far = if x ~= nil then Game.distance(x, y, z, px, py, pz) else math.huge
            if x == nil or far > (if k == 1 then limb.first else LONGEST) or (k > 1 and far < SHORTEST) then
                break -- that is no arm or leg
            end
            if k > 1 then
                table.insert(found, { x = px, y = py, z = pz, tx = x, ty = y, tz = z, thick = limb.thick })
            end
            px, py, pz = x, y, z
        end
        if #found == #numbers - 1 then
            told += 1
            legs += if limb.from_head then 0 else 1
            table.move(found, 1, #found, #pieces + 1, pieces)
        end
    end
    if legs < 2 then
        local tx, ty, tz = hx, hy, hz - LEGS
        if head.down then -- about as far on from the hips as the head is on the other side
            tx, ty, tz = 2 * hx - head.x, 2 * hy - head.y, 2 * hz - head.z
        end
        table.insert(pieces, { x = hx, y = hy, z = hz, tx = tx, ty = ty, tz = tz, thick = trunk })
    end
    return pieces, told
end

-- Whether this much of the way from its hips to its head goes up, or nil when the game does not tell.
function Heads.straight(ped: string, much: number): boolean?
    local x, y, z = Game.position(ped)
    if x == nil then
        return nil
    end
    local head = Heads.at(ped, x, y, z)
    if not head.known or not head.hips then
        return nil
    end
    local long = Game.distance(head.x, head.y, head.z, head.lx, head.ly, head.lz)
    if long <= 0.1 then
        return nil
    end
    return (head.z - head.lz) / long >= much
end

-- The number of the bone that a hat goes on, or nil when the game does not name it.
function Heads.bone(ped: string): number?
    local way = ways[model_of(ped)]
    if way and way.name ~= "number" then
        return way.head
    end
    local head = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash("SKEL_Head"))
    local hips = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash("SKEL_Pelvis"))
    local hx, hy, hz = by_place(ped, head)
    local lx, ly, lz = by_place(ped, hips)
    if hx == nil or lx == nil then
        return nil
    end
    local long = Game.distance(hx, hy, hz, lx, ly, lz)
    return if long > NECK_TO_HIPS[1] and long < NECK_TO_HIPS[2] then head else nil
end

-- All that the game says about this body now, for the log.
function Heads.tell(ped: string): string
    local x, y, z = Game.position(ped)
    if x == nil then
        return "no body"
    end
    local way = ways[model_of(ped)]
    local parts = {
        "using " .. (if way == nil then "nothing yet" elseif way == false then "none" else way.name),
        string.format(
            "ragdoll %s, lying %s, up %s",
            tostring(Game.call("PED::IS_PED_RAGDOLL", "h->b", ped)),
            tostring(Game.call("PED::_IS_PED_LYING_DOWN", "h->b", ped)),
            tostring(Game.call("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", "h,b->f32", ped, false)):sub(1, 5)
        ),
    }
    local all = candidates(ped)
    if way and way.name == "search" then
        table.insert(all, way)
    end
    for _, one in all do
        local hx, hy, hz = read(ped, one, one.head)
        table.insert(parts, one.name .. " " .. (if hx ~= nil then string.format("%.2f %.2f %.2f", hx - x, hy - y, hz - z) else "nothing"))
    end
    return table.concat(parts, ", ")
end

Events.on("tick", function()
    if Game.now < next_learn then
        return
    end
    next_learn = Game.now + LEARN_EVERY
    for _, z in Zombies.list do
        if z.lies_until == nil and Game.exists(z.ped) and not Game.dead(z.ped) then
            local model = model_of(z.ped)
            if ways[model] == nil and not Heads.is_down(z.ped) then
                learn(z.ped, model, true)
                return
            end
        end
    end
end)

return Heads
