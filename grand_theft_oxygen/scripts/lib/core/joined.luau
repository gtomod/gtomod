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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local PatientZero = require("@/core/joined_base")("patient_zero") :: any
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Settings = require("@/core/joined_base")("core/settings")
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
    if growing[z] ~= nil or (z :: any).rare ~= nil then
        return
    end
    local kind, size = BigForm.pick()
    Zombies.hold(z, STANDS)
    Sounds.at("gust", z.ped)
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
            Sounds.at("stomp", z.ped)
            if z.size > 1 and Settings.values.hunt_brain > 0 then
                if Zombies.you == nil then
                    Notices.say("Shoot him in the brain")
                end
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

parts["core/bleeds"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Blood and flesh that fly out of a wound. For guts.luau in the add-ons and core/holes.luau.
--
-- The effects and their file, by name, as Enhanced Gore by HowardTW plays them (MIT). At its own size the largest piece of
-- FLESH is as long as a hand. BLOOD paints the clothes around it red, but only when it is played on a bone.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")

local FILE = "core_blood"

local Bleeds = { FLESH = "blood_dismemberment_limb", BLOOD = "blood_dismemberment_head" }
local asked: { [string]: boolean } = {} -- by whom

-- Asked for early, or the first wound would have nothing to show.
function Bleeds.ask(who: string)
    if next(asked) == nil then
        Game.call("STREAMING::REQUEST_NAMED_PTFX_ASSET", "u32->", Host.hash(FILE))
    end
    asked[who] = true
end

function Bleeds.let_go(who: string)
    if asked[who] then
        asked[who] = nil
        if next(asked) == nil then
            Game.call("STREAMING::REMOVE_NAMED_PTFX_ASSET", "u32->", Host.hash(FILE))
        end
    end
end

function Bleeds.ready(): boolean
    return Game.call("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "u32->b", Host.hash(FILE)) == true
end

-- At a place in the world, flying the way that `yaw` (radians from the first axis) and `pitch` say.
function Bleeds.at(effect: string, x: number, y: number, z: number, pitch: number, yaw: number, size: number)
    Game.call("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", Host.hash(FILE))
    Game.call("GRAPHICS::_TRIGGER_PARTICLE_FX_NON_LOOPED_AT_COORD", "u32,v3,v3,f32,b,b,b,b,i32->i32", Host.hash(effect), x, y, z, 0.0, pitch, yaw, size, false, false, false, false, 0)
end

-- On the bone that a worn wound turns with, so that the clothes round it get red: `ahead` metres from the middle of the
-- wound the way it faces, and flying that way, or with `back` the other way.
-- The effect goes along its own first axis, which has to be the way the wound faces, the second axis of it as its bone has
-- them. Of the two ways to turn it so, the one is taken that is further from pointing straight up, where the game's three
-- angles say nothing.
-- `aside` and `up`: metres from the middle of the wound along it.
function Bleeds.on_bone(ped: string, prop: any, sizes: { [string]: number }, ahead: number, back: boolean, aside: number?, up: number?)
    local off, axes = prop.off_b, prop.loc
    if type(off) ~= "table" or type(axes) ~= "table" or type(prop.bone) ~= "number" then
        return
    end
    local way = if back then -1 else 1
    local at, m = {}, {}
    for row = 1, 3 do
        at[row] = off[row] + axes[row][2] * ahead * way + axes[row][1] * (aside or 0) + axes[row][3] * (up or 0)
        m[row] = { axes[row][1] * way, axes[row][2] * way, axes[row][3] }
    end
    local second, third = 3, 1 -- columns
    local sign = 1
    if math.abs(m[3][3]) > math.abs(m[3][1]) then
        second, third, sign = 1, 3, -1
    end
    local pitch = math.asin(math.clamp(sign * m[3][second], -1, 1))
    local roll, yaw = math.atan2(-m[3][2], m[3][third]), math.atan2(-sign * m[1][second], sign * m[2][second])
    for effect, size in sizes do
        Game.call("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", Host.hash(FILE))
        Game.call("GRAPHICS::_START_PARTICLE_FX_NON_LOOPED_ON_ENTITY_BONE", "u32,h,i32,v3,v3,f32,b,b,b,b,i32->i32", Host.hash(effect), ped, prop.bone, at[1], at[2], at[3], pitch, roll, yaw, size, false, false, false, false, 0)
    end
end

return Bleeds
end

parts["core/blows"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What tears a body besides bullets: blades, explosions and fast vehicles. For limbs.luau and guts.luau in the add-ons.
--
-- Fires "blow" with the zombie and { how, force, heavy, dx, dy }: how is "blade", "blast" or "car", heavy is a blade that
-- goes through an arm, neck says that it goes through a neck too: "chops" is a machete or a
-- cleaver, "cuts" one of the big knives, and force is 1 for what is just enough, more for more. dx and dy say which way it goes, where that
-- is known.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Zombies = require("@/core/zombies")

type Blow = { how: string, force: number, heavy: boolean, neck: string?, dx: number?, dy: number? }

local MACHETE, CLEAVER = 0xED6E6008, 0xD5B28DE0
local BLADES = {
    [MACHETE] = true,
    [CLEAVER] = true,
    [0x8D6185FC] = true, -- bushcraft knife
    [0x98E79C22] = true, -- chef's knife
    [0x4969611C] = true, -- combat knife
    [0xEC26DA4A] = true, -- diving knife
    [0xBB98E9A9] = true, -- everyday knife
    [0x1F1A340C] = true, -- fillet knife
    [0x6B992EEE] = true, -- hunting knife
    [0xA17B7528] = true, -- survival knife
    [0x3DEF9F33] = true, -- switchblade
    [0x8A545EC9] = true, -- vegetable knife
}
local NECK = { -- the game has no sword
    [MACHETE] = "chops",
    [CLEAVER] = "chops",
    [0x8D6185FC] = "cuts", -- bushcraft knife
    [0x98E79C22] = "cuts", -- chef's knife
    [0x4969611C] = "cuts", -- combat knife
    [0x6B992EEE] = "cuts", -- hunting knife
    [0xA17B7528] = "cuts", -- survival knife
}
local CUT_EVERY = 0.3 -- seconds: one swing is one cut
local REACH, REACH_DOWN = 3.0, 1.5 -- metres to one that stands, and to one that lies there dead
local CAN_BE_CUT = 60 -- seconds after its death
local MOST_DEAD = 20

local BLAST_REACH, BLAST_HARM = 7.0, 40 -- metres from it, and the health it costs one that lives through it to be torn
local ANY_KIND, SMOKE_GRENADE, LAST_KIND = -1, 13, 63 -- smoke hurts nobody, and heavy fog and Viv are made of it

local MPH = 2.23694 -- of a metre a second
local BEFORE = 0.5 -- seconds: a hit slows a vehicle down, so what counts is how fast it was just before
local BESIDE = 6.0 -- metres from the middle of a vehicle to one it hits; a bus is long
local THROWN = 0.35 -- seconds in which one that somebody else's vehicle hits is thrown about as fast as that was
local TOUCHED = 0.5 -- seconds: how long ago the vehicle was against one that a vehicle hit before
local ONCE = 1.0 -- seconds: one blast or one vehicle counts once

local cfg = Rules.values
local cut_at: { [string]: number } = {}
local blown_at: { [string]: number } = {}
local rammed_at: { [string]: number } = {}
local known: { [string]: number } = {} -- hit by a vehicle before, and when yours was last against it
local flies: { [string]: { z: any, till: number } } = {}
local dead: { { z: any, ped: string, at: number } } = {}
local speeds: { { at: number, speed: number } } = {}
local vehicle: string? = nil
local swinging = false

local function wanted(): boolean
    return (cfg.limbs or cfg.guts or cfg.rare_limbs) and cfg.blood == "Gory"
end

local function player_ped(): string
    return Game.call("PLAYER::PLAYER_PED_ID", "->h")
end

local function away(ped: string, from: string): number
    local x, y, z = Game.position(ped)
    local fx, fy, fz = Game.position(from)
    return if x ~= nil and fx ~= nil then Game.distance(x, y, z, fx, fy, fz) else math.huge
end

local function blow(z: any, how: string, force: number, heavy: boolean, dx: number?, dy: number?, weapon: number?)
    Host.log(string.format("blow: %s, force %.1f%s%s", how, force, if weapon ~= nil then string.format(", weapon 0x%08X", weapon) else "", if heavy then ", heavy" else ""))
    Events.fire("blow", z, { how = how, force = force, heavy = heavy, neck = if how == "blade" and weapon ~= nil then NECK[weapon] else nil, dx = dx, dy = dy })
end

-- Blades ----------------------------------------------------------------------------------------------

local function cut(z: any, weapon: number)
    if BLADES[weapon] and Game.now - (cut_at[z.ped] or -math.huge) >= CUT_EVERY then
        cut_at[z.ped] = Game.now
        blow(z, "blade", 1, weapon == MACHETE or weapon == CLEAVER, nil, nil, weapon)
    end
end

Events.on("hit", function(z, _, weapon)
    local player = player_ped()
    if wanted() and BLADES[weapon] and not Game.in_vehicle(player) and away(z.ped, player) < REACH then
        cut(z, weapon)
    end
end)

-- One that lies there dead loses no health to a blade, so there it is the swing that counts.
local function cut_the_dead(player: string)
    for i = #dead, 1, -1 do
        if Game.now - dead[i].at > CAN_BE_CUT or not Game.exists(dead[i].ped) then
            table.remove(dead, i)
        end
    end
    local weapon = if #dead > 0 then Hits.weapon(player) else 0
    local now = BLADES[weapon] == true and Game.call("PED::IS_PED_PERFORMING_MELEE_ACTION", "h,i32,u32->b", player, -1, 0) == true
    if now and not swinging then
        local best, near = nil, REACH_DOWN
        for _, one in dead do
            local far = away(one.ped, player)
            if far < near then
                best, near = one, far
            end
        end
        if best ~= nil and best.z.ped == best.ped then
            cut(best.z, weapon)
        end
    end
    swinging = now
end

-- Explosions ------------------------------------------------------------------------------------------

-- The game can only say whether there is one of a kind, or of any. So with smoke about, it is asked for all the others.
local function is_blast_near(x: number, y: number, height: number): boolean
    local function is_there(kind: number): boolean
        return Game.call("FIRE::IS_EXPLOSION_IN_SPHERE", "i32,v3,f32->b", kind, x, y, height, BLAST_REACH) == true
    end
    if not is_there(ANY_KIND) or Game.only_shown ~= nil and Game.only_shown(x, y, height) then
        return false
    elseif not is_there(SMOKE_GRENADE) then
        return true
    end
    for kind = 0, LAST_KIND do
        if kind ~= SMOKE_GRENADE and is_there(kind) then
            return true
        end
    end
    return false
end

local function blast(z: any, lost: number, dies: boolean): boolean
    if Game.now - (blown_at[z.ped] or -math.huge) < ONCE then
        return true
    elseif not dies and lost < BLAST_HARM then
        return false
    end
    local x, y, height = Game.position(z.ped)
    if x == nil or not is_blast_near(x, y, height) then
        return false
    end
    blown_at[z.ped] = Game.now
    blow(z, "blast", if dies then 2 else 1, true)
    return true
end

-- Vehicles --------------------------------------------------------------------------------------------

local function watch_vehicle(player: string)
    local now = if Game.in_vehicle(player) then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else nil
    if now ~= vehicle then
        vehicle = now
        table.clear(speeds)
    end
    while speeds[1] ~= nil and Game.now - speeds[1].at > BEFORE do
        table.remove(speeds, 1)
    end
    local speed = if now ~= nil and Game.exists(now) then Game.call("ENTITY::GET_ENTITY_SPEED", "h->f32", now) else nil
    if type(speed) == "number" then
        table.insert(speeds, { at = Game.now, speed = speed })
    end
end

local function rammed(z: any, by: string, speed: number): boolean
    local force = speed * MPH / math.max(1, cfg.limb_car_speed)
    if force < 1 then
        return false
    end
    rammed_at[z.ped] = Game.now
    flies[z.ped] = nil
    local vx, vy = Game.call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", by, -1)
    local long = if type(vx) == "number" and type(vy) == "number" then math.sqrt(vx * vx + vy * vy) else 0
    if long > 1 then
        blow(z, "car", force, true, vx / long, vy / long)
    else
        blow(z, "car", force, true)
    end
    return true
end

-- The game never forgets that a vehicle hit somebody. So after the first time, one only counts as hit again when your
-- vehicle was really against it, or a shot while you drive past would tear it.
local function hit_by_vehicle(z: any)
    if Game.now - (rammed_at[z.ped] or -math.huge) < ONCE or Game.call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ANY_VEHICLE", "h->b", z.ped) ~= true then
        return
    end
    local touched = known[z.ped]
    if touched ~= nil and Game.now - touched > TOUCHED then
        return
    end
    known[z.ped] = touched or -math.huge
    if vehicle ~= nil and Game.exists(vehicle) and away(z.ped, vehicle) < BESIDE then
        local top = 0.0
        for _, was in speeds do
            top = math.max(top, was.speed)
        end
        if rammed(z, vehicle, top) then
            return
        end
    end
    flies[z.ped] = { z = z, till = Game.now + THROWN } -- somebody else's: seen by how it is thrown
end

local function watch_the_known()
    for ped in known do
        if not Game.exists(ped) then
            known[ped] = nil
        elseif vehicle ~= nil and Game.exists(vehicle) and away(ped, vehicle) < BESIDE and Game.call("ENTITY::IS_ENTITY_TOUCHING_ENTITY", "h,h->b", ped, vehicle) == true then
            known[ped] = Game.now
        end
    end
end

local function watch_the_thrown()
    for ped, one in flies do
        local speed = if Game.exists(ped) then Game.call("ENTITY::GET_ENTITY_SPEED", "h->f32", ped) else nil
        if Game.now > one.till or one.z.ped ~= ped or type(speed) ~= "number" then
            flies[ped] = nil
        else
            rammed(one.z, ped, speed)
        end
    end
end

-------------------------------------------------------------------------------------------------------

Events.on("lost_health", function(z, lost)
    if wanted() and (z.gruesome or z.rare ~= nil) and not blast(z, lost, false) then
        hit_by_vehicle(z)
    end
end)

Events.on("died", function(z)
    if not wanted() or not (z.gruesome or z.rare ~= nil) or not Game.exists(z.ped) then
        return
    end
    local player = player_ped()
    if not blast(z, 0, true) then
        hit_by_vehicle(z)
        if Hits.lately(z, CUT_EVERY) and not Game.in_vehicle(player) and away(z.ped, player) < REACH then
            cut(z, Hits.weapon(player)) -- the one that killed it
        end
    end
    if #dead >= MOST_DEAD then
        table.remove(dead, 1)
    end
    table.insert(dead, { z = z, ped = z.ped, at = Game.now })
end)

Events.on("tick", function()
    if not wanted() or (#Zombies.list == 0 and #dead == 0) then
        return
    end
    local player = player_ped()
    if Game.exists(player) then
        watch_vehicle(player)
        watch_the_known()
        watch_the_thrown()
        cut_the_dead(player)
    end
end)

Events.on("ended", function()
    for _, list in { cut_at, blown_at, rammed_at, known, flies, dead, speeds } :: { any } do
        table.clear(list)
    end
    vehicle, swinging = nil, false
end)

return true
end

parts["core/body_parts"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Where a shot hit a body, and who may lose anything at all. For limbs.luau and guts.luau in the add-ons.
--
-- Never a child: the game's few are left out by name, and so is everybody whose legs are not measured to be as long as
-- those of a grown person. There is no setting for that.

local Bones = require("@/core/joined")("core/bones")
local Game = require("@/core/joined_base")("core/game")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")
local Kinds = require("@/core/joined_base")("core/kinds")

local BELLY, WIDEST = { -0.12, 0.5 }, 0.32 -- parts of the way from the hips to the neck, and metres from that line
local CHEST_FROM, CHEST_TO, CHEST_WIDE = 0.35, 1.1, 0.17 -- on the way from the hips to the neck, and metres from the middle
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
local LONGEST = 2.0 -- metres: no part of a body is longer, wherever its bones may be for a moment
local CHEST = 0.20 -- half as thick as a body: a hit nearer to its middle than to an arm is not one in the arm

local CHILDREN = { "cs_tomas_baby", "cs_tomas_toddler", "cs_tomas_kid", "cs_tomas_cousin_00", "cs_tomas_cousin_01", "cs_tomas_cousin_02", "cs_kat_baby", "cs_rafanavarro" }
local is_child: { [string]: boolean } = {}
for _, name in CHILDREN do
    is_child[string.upper(tostring(Host.model_hash(name)))] = true
end

-- What counts as more than one shot, by the game's groups of weapons.
local HEAVY = { [Host.signed_hash("GROUP_SHOTGUN")] = 2, [Host.signed_hash("GROUP_SNIPER")] = 4 }

type Spot = { x: number, y: number, z: number }

type Hit = { limb: Limb?, piece: number, belly: boolean, within: Spot?, chest: boolean? } -- within: where in the body, when the game says so; chest: right through it
type Ball = { x: number, y: number, z: number, radius: number, limb: Limb?, piece: number, belly: boolean }

local Bodies = { LIMBS = LIMBS }
local wide: { [string]: number } = {} -- by character: how thick its parts are, times a person's

local bones: { [string]: { [string]: number } } = {} -- by character
local grown: { [string]: boolean } = {}

local function model_of(ped: string): string
    return string.upper(tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)))
end

-- The game has said "no number" for a bone once, and that spoils whatever is worked out from it.
local function is_place(v: any): boolean
    return type(v) == "number" and v == v and math.abs(v) < 1e6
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
    if not is_place(x) or not is_place(y) or not is_place(z) or (x == 0 and y == 0 and z == 0) then
        return nil
    end
    return { x = x, y = y, z = z }
end

-- Where a bone is now. Looked up again each time, because other clothes can give a body more bones.
function Bodies.bone(ped: string, bone: string): Spot?
    local number = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash(bone))
    if type(number) ~= "number" or number < 0 then
        return nil
    end
    local x, y, z = Game.call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", ped, number)
    if not is_place(x) or not is_place(y) or not is_place(z) or (x == 0 and y == 0 and z == 0) then
        return nil
    end
    return { x = x, y = y, z = z }
end

-- The ways to read how a bone is turned.
Bodies.turns = Bones.turns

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
        local long = if hip ~= nil and knee ~= nil and ankle ~= nil then apart(hip, knee) + apart(knee, ankle) else LONGEST
        if long >= LONGEST then
            return false -- asked again the next time
        end
        grown[model] = long >= GROWN
        Host.log(string.format("limbs: legs of %s are %.2f m, %s", model, long, if grown[model] then "grown" else "not grown, so nothing comes off"))
    end
    return grown[model]
end

-- Whether anything may come off or out of this one at all.
function Bodies.may_break(z: any): boolean
    return z.size == 1 and not z.boss and not Kinds.is_ours(z.ped) and is_grown(z.ped, model_of(z.ped))
end

-- For a character of ours with thicker arms and legs than people have.
function Bodies.wider(name: string, times: number)
    wide[string.upper(tostring(Host.model_hash(name)))] = times
end

-- Whether this is one of rare.luau, in its own body, which is cut for limbs to come off; see addons/cuts.luau.
function Bodies.has_cuts(z: any): boolean
    return z.rare ~= nil and z.own_body and Settings.values.rare_limbs == true and wide[model_of(z.ped)] ~= nil
end

-- The bone above the cut of a part.
function Bodies.cut_at(part: number): string
    for _, limb in LIMBS do
        if part > limb.first and part < limb.first + 3 then
            return limb.bones[limb.first + 3 - part]
        end
    end
    return HIPS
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
    local times = wide[model] or 1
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
            local off = off_line(x, y, z, at[i], at[i + 1]) / (limb.thick[i] * times)
            if off < nearest then
                best, best_piece, nearest = limb, i, off
            end
        end
    end
    if best ~= nil then
        local hips, neck = spot_of(ped, model, HIPS), spot_of(ped, model, NECK)
        if hips ~= nil and neck ~= nil and off_line(x, y, z, hips, neck) / (CHEST * times) < nearest then
            return nil, 0
        end
    end
    return best, best_piece
end

-- The hips and the neck, between which the belly is, or nil when the game does not say.
function Bodies.trunk(ped: string): (Spot?, Spot?)
    local model = model_of(ped)
    local hips, neck = spot_of(ped, model, HIPS), spot_of(ped, model, NECK)
    if hips == nil or neck == nil or apart(hips, neck) > LONGEST then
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
    if hips == nil or neck == nil or apart(hips, neck) < SHORTEST or apart(hips, neck) > LONGEST then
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

-- Where a spot in the world is in a body, by its bones: so far to its own right, ahead and up from the hips.
function Bodies.within(ped: string, spot: Spot): Spot?
    local frame = Bodies.frame(ped)
    if frame == nil then
        return nil
    end
    local o, m = frame.o, frame.m
    local dx, dy, dz = spot.x - o[1], spot.y - o[2], spot.z - o[3]
    local function along(axis: number): number
        return dx * m[1][axis] + dy * m[2][axis] + dz * m[3][axis]
    end
    return { x = along(1), y = along(2), z = along(3) }
end

-- Wounds that are worn --------------------------------------------------------------------------------

-- A wound is lined up with the body as it stands just then, and a zombie stands bent. Stretched out on the ground its back is
-- straight again, and the wound stood a hand's width off the chest. So once the body has come to rest it is lined up again. Not on
-- one that lies there more bent than it stood: that would only make it worse.
type Settled = { next: number, still: number, x: number?, y: number?, bent: number?, at: number, from: any?, to: any?, times: number }

local LOOK_EVERY, LOOK_LATER, STILL_LOOKS, STILL_WITHIN = 0.2, 2.0, 2, 0.05 -- seconds, looks in a row, and metres between them
local WELL, WELL_TURNED = 0.012, 4 -- metres and degrees that nobody sees
local SLIDES_FOR, SETTLES_MOST, MORE_BENT = 0.35, 5, 0.01 -- seconds, times, and metres

function Bodies.unsettled(): Settled
    return { next = 0, still = 0, x = nil, y = nil, bent = nil, at = 0, from = nil, to = nil, times = 0 }
end

-- How far the bone that it is on lies behind the line from the hips to the neck.
local function bent(ped: string, bone: number?): number?
    if bone == nil then
        return nil
    end
    local x, y, z = Game.call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", ped, bone)
    local at = if type(x) == "number" then Bodies.within(ped, { x = x, y = y, z = z }) else nil
    return if at ~= nil then -at.y else nil
end

-- Call every frame for one that is on. `lies` is whether the body is down. Says for the log what it did.
function Bodies.settle(s: Settled, prop: any, ped: string, lies: boolean): string?
    if prop.at_rest then
        return nil -- it sits as on a straight body already
    end
    if s.from ~= nil then
        local t = math.clamp((Game.now - s.at) / SLIDES_FOR, 0, 1)
        Host.wear_between(prop, s.from, s.to, t * t * (3 - 2 * t))
        if t >= 1 then
            s.from, s.to = nil, nil
        end
        return nil
    end
    if s.bent == nil then
        s.bent = bent(ped, prop.bone) or 0
    end
    if not lies then
        s.still, s.x, s.y = 0, nil, nil
        return nil
    elseif Game.now < s.next or s.times >= SETTLES_MOST then
        return nil
    end
    s.next = Game.now + LOOK_EVERY
    local x, y = Game.position(ped)
    if x == nil then
        return nil
    end
    local still = s.x ~= nil and math.sqrt((x - s.x) ^ 2 + (y - s.y :: number) ^ 2) < STILL_WITHIN
    s.x, s.y = x, y
    s.still = if still then s.still + 1 else 0
    if s.still < STILL_LOOKS then
        return nil
    end
    s.next = Game.now + LOOK_LATER
    local off, turned = Host.worn_off(prop)
    local now = bent(ped, prop.bone)
    if off == nil or turned == nil or now == nil or (off < WELL and turned < WELL_TURNED) then
        return nil
    end
    s.times += 1
    local how = string.format("%.0f cm and %.0f degrees off now that it lies, its back %.1f cm bent and %.1f cm when it was put on", off * 100, turned, now * 100, s.bent * 100)
    if now > s.bent + MORE_BENT then
        return how .. ", left as it is"
    end
    local from, to = Host.worn_places(prop)
    if from == nil or to == nil then
        return how .. ", and it can't be moved here"
    end
    s.from, s.to, s.at = from, to, Game.now
    return how .. ", lined up again"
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

-- The same for the chest: the line passes the body there, and nowhere closer to its middle than there.
function Bodies.through_chest(hips: Spot, neck: Spot, x: number, y: number, z: number, dx: number, dy: number, dz: number): boolean
    local nearest, at = CHEST_WIDE, nil
    for part = -0.1, 1.3, 0.05 do
        local bx, by, bz = hips.x + (neck.x - hips.x) * part, hips.y + (neck.y - hips.y) * part, hips.z + (neck.z - hips.z) * part
        local along = (bx - x) * dx + (by - y) * dy + (bz - z) * dz
        local off = Game.distance(x + dx * along, y + dy * along, z + dz * along, bx, by, bz)
        if along > 0 and off < nearest then
            nearest, at = off, part
        end
    end
    return at ~= nil and at >= CHEST_FROM and at <= CHEST_TO
end

-- Balls that fill the arms, the legs and, last, the body, to ask the game which of them a bullet landed in. A little thinner
-- than the parts are taken to be elsewhere, so that a pellet in the chest is not one in the arm beside it.
function Bodies.balls(ped: string): { Ball }
    local model = model_of(ped)
    local times = wide[model] or 1
    local balls: { Ball } = {}
    local function row(limb: Limb?, piece: number, a: Spot, b: Spot, from: number, to: number, radius: number)
        if apart(a, b) > LONGEST then
            return
        end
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
            row(limb, 1, top, middle, 0.25, 1, limb.thick[1] * BALL * times) -- the first of it is in the shoulder or the hip
            row(limb, 2, middle, last, 0, 1, limb.thick[2] * BALL * times)
            row(limb, 3, middle, last, 1, on, limb.thick[3] * BALL * times)
        end
    end
    local hips, neck = Bodies.trunk(ped)
    if hips ~= nil and neck ~= nil then
        row(nil, 0, hips, neck, TRUNK_FROM, 1, TRUNK * times)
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

parts["core/bones"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- How a bone of somebody is turned, and tipping them over at one. It needs no other part of the mod, so that every part can use it.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")

local Bones = {}

-- How a bone is turned in the world: its own three axes. The game gives three angles, in one of two ways, and nobody knows
-- in which order they are meant, so all of them are here by name and whoever asks finds out which one fits.
local ORDERS = { yxz = { 2, 1, 3 }, xyz = { 1, 2, 3 }, zyx = { 3, 2, 1 } }

local function axes_of(order: { number }, angles: { number }): { { number } }
    local axes = { { 1.0, 0.0, 0.0 }, { 0.0, 1.0, 0.0 }, { 0.0, 0.0, 1.0 } }
    for _, line in order do
        local c, s = math.cos(angles[line]), math.sin(angles[line])
        local one, two = line % 3 + 1, (line + 1) % 3 + 1
        for _, axis in axes do
            axis[one], axis[two] = axis[one] * c - axis[two] * s, axis[one] * s + axis[two] * c
        end
    end
    return axes
end

local function add_turns(out: { [string]: { { number } } }, only: string?, way: string, x: any, y: any, z: any)
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" or x ~= x or y ~= y or z ~= z then
        return
    end
    if math.max(math.abs(x), math.abs(y), math.abs(z)) > 6.4 then
        x, y, z = math.rad(x), math.rad(y), math.rad(z)
    end
    for name, order in ORDERS do
        if only == nil or only == way .. name then
            out[way .. name] = axes_of(order, { x, y, z })
        end
    end
end

-- How the game says a bone is turned: its three axes in the world, by the ways to read its answer. "now xyz" is the right one,
-- as the arms of people show.
function Bones.turns(ped: string, bone: string, only: string?): { [string]: { { number } } }
    local out = {}
    local number = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash(bone))
    if type(number) == "number" and number >= 0 then
        add_turns(out, only, "now ", Game.call("ENTITY::_GET_WORLD_ROTATION_OF_ENTITY_BONE", "h,i32,i32->v3", ped, number, 2))
        if only == nil then
            add_turns(out, nil, "drawn ", Game.call("ENTITY::_GET_LAST_DRAWN_ROTATION_OF_ENTITY_BONE", "h,i32,b,i32->v3", ped, number, false, 2))
        end
    end
    return out
end

-- With VISE. Tips somebody forward at a bone by so many degrees, or back below 0, for a moment. Which way a bone's own axes point is not taken
-- on trust: it turns about the line from the body's left to its right, as the bone has it now. False with a reason when it failed.
local function tip(ped: string, bone: string, degrees: number, ms: number): (boolean, string?)
    local axes = Bones.turns(ped, bone, "now xyz")["now xyz"]
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
    if axes == nil or type(heading) ~= "number" then
        return false, "no answer how a bone is turned"
    elseif math.abs(degrees) < 0.01 then
        return true, nil
    end
    local x, y = -math.cos(heading), -math.sin(heading)
    local line = {}
    for i, axis in axes do
        line[i] = axis[1] * x + axis[2] * y
    end
    return Host.bend_about(ped, { [string.lower(bone)] = { line = line, angle = math.rad(degrees) } }, ms)
end

-- Leans somebody's back forward by so many degrees, or back below 0, for a moment. False with a reason when it failed.
function Bones.lean(ped: string, degrees: number, ms: number): (boolean, string?)
    return Host.lean(ped, "back", degrees, ms, function()
        return tip(ped, "skel_spine3", degrees, ms)
    end)
end

-- Bends somebody forward at the hips, on top of that. Our plugin has no such bend, so it takes VISE.
function Bones.stoop(ped: string, degrees: number, ms: number): (boolean, string?)
    return tip(ped, "skel_spine0", degrees, ms)
end

return Bones
end

parts["core/breeze"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The Vice Breeze machine in Rounds: put points in and see what falls out. A gun from Bob's lost stock, a power-up can,
-- or a bad one with zombies in it. After a few goes it is empty and another one is on, somewhere else.

local Bob = require("@/bob")
local Events = require("@/core/joined_base")("core/events")
local Drops = require("@/core/joined")("core/drops")
local Game = require("@/core/joined_base")("core/game")
local Gear = require("@/core/joined")("core/gear")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Objects = require("@/core/joined_2")("core/objects")
local Pantry = require("@/core/joined_2")("core/pantry")
local Pocket = require("@/core/joined_2")("core/pocket")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Settings = require("@/core/joined_base")("core/settings")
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

type Friend = { x: number, y: number, z: number, tell: (string) -> () }
type Machine = { x: number, y: number, z: number, object: Objects.Object?, mark: number?, heading: number, goes: number, told: boolean, prompt: number?, falls_at: number?, friend: Friend? }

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
    Sounds.at("wheeze", player)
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
            Sounds.at("pop", player)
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
        Sounds.at("pop", player)
        Notices.say("A can of " .. can .. ", next to the machine. Walk over it")
    else
        Host.log("breeze: nothing to give, so the points go back")
        give_back()
        Notices.say("It is stuck. You get your points back")
    end
end

-- A friend in a co-op game has paid in their own game, and this one draws for them. A gun they get at home, by Breeze.gun.
local function falls_for(m: Machine, player: string, friend: Friend)
    local kind = draw()
    Host.log("breeze: for a friend, " .. kind)
    if kind == "bad" then
        bad_can(m, player)
    elseif kind == "can" then
        local cx, cy = can_place(m, friend.x, friend.y, friend.z)
        if Drops.draw(cx, cy, friend.z - 0.9, cfg.bought_seconds) == nil then
            kind = "stuck"
        end
    end
    friend.tell(kind)
end
function Breeze.friend(friend: Friend): boolean
    local m = machine
    if not open or m == nil or m.falls_at ~= nil or Game.distance(friend.x, friend.y, friend.z, m.x, m.y, m.z) > REACH + 3 then
        return false
    end
    forget_prompt(m)
    m.falls_at, m.friend = Game.now + RATTLES, friend
    return true
end
function Breeze.gun(player: string): string?
    local item = gun(player)
    if item == nil or not Pocket.give(item, player) then
        return nil
    end
    given[item.weapon] = true
    Gear.hold(item.weapon)
    return item.name
end

function Breeze.open()
    Breeze.close()
    open = true
    tries, last, before = 0, "", ""
    next_place = Game.now + 4
end

function Breeze.close()
    open = false
    table.clear(given)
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
            if m.friend ~= nil then
                falls_for(m, player, m.friend)
                m.friend = nil
            else
                falls_out(m, player, function()
                    spend(-paid)
                end)
            end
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
            Sounds.at("glug", player)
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
        Objects.branded[m.object] = "sign"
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
            Notices.say(string.format("Vice Breeze, %d points a go. Press %s%s", cfg.breeze_price, if UseKey.on_pad() then "" else "F or ", UseKey.name()))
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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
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
local STUCK_FOR = 2.5 -- seconds without getting any closer, and not climbing in either
local IN_EVERY = 0.6 -- seconds from one way of putting them in to the next
local IN_TRIES, IN_RESTS = 6, 8.0 -- and after so many, seconds until it starts over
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
    rest: number?, -- seconds after a bite in which the next one does not count
    talks: boolean,
}

Settings.switch({ tab = "Escort", key = "companion_warps", label = "In at once when doors are blocked", help = "Whoever comes with you is simply in the car when it stands against something. Off: after 7 seconds.", default = true })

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
local closest, closer_at = math.huge, 0.0 -- on the way to the car
local in_tries, next_in = 0, 0.0
local next_try, next_think, next_task, next_spray, next_fall, next_words = 0.0, 0.0, 0.0, 0.0, 0.0, 0.0
local game = 0
local LIES_FOR = 6.0 -- seconds
local fell_at: number? = nil
local spot_now: any = nil -- where they lay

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

function Companion.body(): string?
    return ped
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
    z.target = nil
    if Game.now - bitten_at < ((who :: Person).rest or 0) then
        return
    end
    bites += 1
    bitten_at = Game.now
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
    require("@/core/joined_missions")("core/peace").keep(new)
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", new, true, true)
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", new, true) -- only our own bites count
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", new, true)
    Game.call("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", new, 0, false)
    Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", new, 634, true) -- no chatting
    mark = marks:add_entity_blip(new, { color = Host.MARK_GOAL, scale = 1.1, who = (who :: Person).name })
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
    if spot_now ~= nil then
        x, y, z = spot_now.x, spot_now.y, spot_now.z
        spot_now = nil
    end
    local looks = if (person :: any).looks ~= nil then (person :: any).looks() else nil
    local model = if looks ~= nil then Kinds.character(person.name .. ", as one of the game's people", looks) else Kinds.character(person.name, person.stand_ins)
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

-- Zombies leave them alone for now, or no longer. They still come with you.
function Companion.spare(on: boolean)
    safe = on
    set_target()
end

function Companion.name(): string
    return if who ~= nil then who.name else "Nobody"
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

-- With `gone` they do not stay behind as somebody who walks the streets.
function Companion.close(gone: boolean?)
    game += 1
    if gone == true and ped ~= nil and Game.exists(ped) then
        Game.delete_ped(ped)
        forget()
    end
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

-- Only seats that it has: about any other one the game says that it isn't free. `skip` so many of them, for another try.
local function free_seat(vehicle: string, skip: number?): number?
    local many = Game.call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", vehicle)
    local free = {}
    for seat = 0, (if type(many) == "number" and many >= 0 then math.min(many, 15) else 6) - 1 do
        if Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", vehicle, seat) == true then
            table.insert(free, seat)
        end
    end
    return if #free > 0 then free[(skip or 0) % #free + 1] else nil
end

-- The door may be against a wall. Then they are simply in: a few ways of that, one after the other.
local function put_in(vehicle: string)
    in_tries += 1
    next_in = Game.now + IN_EVERY
    local seat = free_seat(vehicle, math.floor((in_tries - 1) / 2))
    if seat == nil then
        return
    end
    if in_tries > 1 then
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
    end
    if in_tries % 2 == 1 then
        Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, vehicle, seat)
    else
        Game.call("TASK::TASK_WARP_PED_INTO_VEHICLE", "h,h,i32->", ped, vehicle, seat)
    end
    if in_tries >= IN_TRIES then
        Host.log(string.format("companion: %d ways into the car failed, again in %.0f s", in_tries, IN_RESTS))
        in_tries, next_in = 0, Game.now + IN_RESTS
    end
end

-- Into the vehicle you are in. True while there is nothing else to do.
local function ride(vehicle: string, away: number): boolean
    if Game.in_vehicle(ped :: string) then
        if in_tries > 1 then
            Host.log(string.format("companion: in the car at try %d", in_tries))
        end
        wants_in_since, in_tries, next_in = nil, 0, 0.0
        return Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false) == vehicle
    end
    local seat = free_seat(vehicle)
    if seat == nil then
        return false -- a bike with no room; they catch up on foot
    end
    if wants_in_since == nil then
        wants_in_since, closest, closer_at, in_tries, next_in = Game.now, away, Game.now, 0, 0.0
        if away <= GETS_IN_FROM then
            Game.call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", ped, vehicle, 5000, seat, 2.0, 0)
        end
        return true
    end
    if away < closest - 0.3 then
        closest, closer_at = away, Game.now
    end
    local stuck = Rules.values.companion_warps and away <= GETS_IN_FROM and Game.now - closer_at > STUCK_FOR and Game.call("PED::IS_PED_GETTING_INTO_A_VEHICLE", "h->b", ped) ~= true
    if in_tries == 0 and next_in == 0 and not (stuck or away > GETS_IN_FROM * 2 or Game.now - (wants_in_since :: number) > GETS_IN_WITHIN) then
        return true
    elseif Game.now < next_in then
        return true
    end
    if in_tries == 0 then
        if stuck then
            Host.log("companion: nothing opens for them, so they are put in the car")
        end
        Companion.say("ride")
        set_target()
    end
    put_in(vehicle)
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
    local alone = x == nil or Game.dead(player) or Game.in_vehicle(player) or Companion.distance(x, y, z) > REVIVE_AT
    for _, m in if alone then require("@/core/shared_city")("core/roles").others() else {} do
        alone = alone and Companion.distance(m.x, m.y, m.z) > REVIVE_AT -- a friend can do it too
    end
    if alone then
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

-- Hit by you or by a car they go down although they are not hurt, and some never get up by themselves.
local function lies(player: string): boolean
    if Game.call("PED::IS_PED_RAGDOLL", "h->b", ped) ~= true and Game.call("PED::IS_PED_INCAPACITATED", "h->b", ped) ~= true then
        fell_at = nil
        return false
    end
    fell_at = fell_at or Game.now
    if Game.now - (fell_at :: number) < LIES_FOR then
        return false
    end
    fell_at = nil
    local x, y, z = Game.position(ped :: string)
    if x == nil then
        return false
    end
    Host.log("companion: did not get up, so somebody new comes")
    local old = ped :: string
    forget()
    Game.delete_ped(old)
    spot_now = { x = x, y = y, z = z }
    next_try = Game.now
    return true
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
        fell_at = nil
        return
    end
    if lies(player) then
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
Events.on("ended", function()
    Companion.close()
end)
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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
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
    Events.fire("you_hurt", ped) -- core/peace wants to know too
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
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Notices = require("@/core/joined_base")("ui/notices")
local Shop = require("@/core/joined_screens")("ui/shop")
local Spots = require("@/core/joined_2")("core/spots")

local AWAY = 14.0 -- metres from you when he turns up
local LEFT_BEHIND = 90.0 -- he packs up and follows when you are this far off
local REACH = 3.5 -- metres to talk to him
local BESIDE = 3.0 -- metres: here the key alone opens the shop, for something to pick up can hide his button
local KEY, BUTTON = "F", "Y"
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
    require("@/core/joined_missions")("core/peace").keep(ped)
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
    Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, 634, true) -- no chatting
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
    mark = marks:add_entity_blip(ped, { color = Host.MARK_YELLOW, scale = 1.0, who = "Bob" })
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

-- The game shows one button at a time, and a dropped weapon beside him takes his away.
local function key_beside(player: string): boolean
    if not Host.key_pressed(KEY) and not Host.button_pressed(BUTTON) then
        return false
    end
    return not Shop.is_open() and not (Host.screens ~= nil and Host.screens.busy()) and not Game.in_vehicle(player) and distance(player) < BESIDE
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

-- For a friend, whose game shows him as one of the host's people: whether you stand with him, and his shop.
function Dealer.place(): (number?, number, number)
    if bob == nil or not Game.exists(bob) then
        return nil, 0, 0
    end
    return Game.position(bob)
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
    if talking or (prompt ~= nil and Host.prompt_pressed(prompt)) or key_beside(player) then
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
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Gear = require("@/core/joined")("core/gear")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Pickups = require("@/core/joined_2")("core/pickups")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Spots = require("@/core/joined_2")("core/spots")
local Stage = require("@/core/joined_base")("ui/stage")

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
type Lying = { can: Can, pickup: Pickups.Pickup, goes_at: number, look_at: number?, hidden: boolean?, there: number? }

local TAB = "Cans"
Settings.number({ tab = "Rounds", key = "can_chance", label = "Power-up cans", help = "How many of your kills leave one. What each does is under Extras.", unit = "%", default = 4, min = 0, max = 100, step = 1, presets = { 0, 4, 8, 15, 30 } })
Settings.number({ tab = TAB, key = "can_seconds", label = "They stay for", help = "Then they are gone. They blink at the end.", unit = " s", default = 20, min = 5, max = 120, step = 5, presets = { 10, 20, 40, 60 } })
Settings.number({ tab = TAB, key = "bought_seconds", label = "Bought ones stay for", help = "Cans that you paid for at the machine.", unit = " s", default = 120, min = 10, max = 600, step = 10, presets = { 30, 60, 120, 300 } })
Settings.switch({ tab = TAB, key = "cans_through", label = "Show cans through walls", help = "Off: a can that something stands in front of is hidden, as anything else would be.", default = false })
for _, can in cans :: { Can } do
    Settings.switch({ tab = TAB, key = can.key, label = can.name, help = can.help, default = true })
end
Settings.number({ tab = TAB, key = "glass_seconds", label = "Glass Lungs lasts", help = "How long any hit kills.", unit = " s", default = 30, min = 5, max = 120, step = 5, presets = { 15, 30, 60 } })
Settings.number({ tab = TAB, key = "double_seconds", label = "Double Bubble lasts", help = "How long you get double points.", unit = " s", default = 60, min = 10, max = 180, step = 5, presets = { 30, 60, 90 } })

Settings.number({ tab = "Display", key = "card_lift", label = "Card higher in a vehicle", help = "Also while you hold somebody or can throw something, to keep the game's own buttons free. 0 is off.", unit = "", default = 150, min = 0, max = 500, step = 10, presets = { 0, 100, 150, 200, 300 } })

local cfg = Rules.values
local kit = Host.screens
local Drops = {}

local LIFTS = 700 -- a second, on a screen that is 1080 high
local lifted, lift_to, lift_look, lift_last = 0.0, 0.0, 0.0, 0.0
local UNARMED = 0xA2719263
local held, can_throw = { 0, 0 }, { false, false } -- by hand
-- Somebody you carry or hold on to, or something in either hand that can be thrown: "Throw" and "Drop" are where the card is.
local function has_buttons(you: string): boolean
    for hand = 1, 2 do
        local out = buffer.create(16)
        local weapon = if Game.call("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", you, out, hand - 1, false) == true then buffer.readu32(out, 0) else 0
        if weapon ~= held[hand] then
            held[hand] = weapon
            can_throw[hand] = weapon ~= 0 and weapon ~= UNARMED and (Game.call("WEAPON::IS_WEAPON_MELEE_WEAPON", "u32->b", weapon) == true or Game.call("WEAPON::_IS_WEAPON_THROWABLE", "u32->b", weapon) == true)
            if cfg.testing_tools then
                Host.log(string.format("card: hand %d has 0x%08X%s", hand, weapon, if can_throw[hand] then ", which can be thrown" else ""))
            end
        end
        if can_throw[hand] then
            return true
        end
    end
    return Game.call("ENTITY::_GET_IS_CARRYING_SOMETHING", "h->b", you) == true or Game.call("PED::GET_PED_IS_GRAPPLING", "h->b", you) == true
end

-- How far up the small card is right now, and with it what stands on it.
function Drops.card_up(): number
    if Game.now >= lift_look or Game.now < lift_last then
        lift_look = Game.now + 0.2
        local you = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        lift_to = if cfg.card_lift > 0 and Game.valid(you) and (Game.in_vehicle(you) or has_buttons(you)) then cfg.card_lift else 0
    end
    local most = math.clamp(Game.now - lift_last, 0, 1) * LIFTS
    lift_last = Game.now
    lifted += math.clamp(lift_to - lifted, -most, most)
    return lifted
end

local open = false
local lying: { Lying } = {}
local useless: { [string]: boolean } = {} -- cans that do nothing in this mode
local bag: { Can } = {} -- each one comes once before any comes again
local on_until: { [string]: number } = {}
local next_hint = 0.0
local shown: { { x: number, y: number, size: number, color: { number }, seen: number, name: string? } } = {}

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

-- True when it did something. One that would be wasted stays where it is. `who`: a friend has taken it, for everybody.
local function use(can: Can, player: string, who: string?): boolean
    local worked, words = true, ""
    if can.lasts ~= nil then
        on_until[can.key] = Game.now + cfg[can.lasts]
        words = string.format("%d seconds", cfg[can.lasts])
    else
        worked, words = USES[can.key](player)
    end
    if worked then
        Sounds.at("pop", player)
        Host.log("can taken: " .. can.name)
        Notices.say((if who ~= nil then who .. " took " else "") .. can.name .. "! " .. words)
    elseif who == nil and Game.now >= next_hint then
        next_hint = Game.now + HINT_EVERY
        Notices.say(can.name .. ": " .. words)
    end
    return worked
end

Drops.use, Drops.lying = use, lying
function Drops.take_away(l: Lying)
    local at = table.find(lying, l)
    if at ~= nil then
        table.remove(lying, at)
        Pickups.remove(l.pickup)
    end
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
function Drops.put(can: Can, x: number, y: number, z: number, seconds: number?): any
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
            Events.fire("can_taken", l)
            return true
        end,
    })
    table.insert(lying, l)
    Host.log(string.format("can left behind: %s at %.0f %.0f %.1f", can.name, x, y, z))
    return l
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
    local top = CARD_TOP - 14 - Drops.card_up()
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

-- They are drawn over the picture, so whether something stands in front is for us to find out: the city, cars and things.
local IN_FRONT, LOOKS_EVERY, FADES = 1 + 2 + 16, 0.12, 6.0
local pictured_at = 0.0
local function how_visible(l: Lying, x: number, y: number, z: number, dt: number): number
    if cfg.cans_through then
        return 1
    end
    if l.look_at == nil or Game.now >= l.look_at then
        l.look_at = Game.now + LOOKS_EVERY
        local cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        local yours = if Game.valid(player) and Game.in_vehicle(player) then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else player
        l.hidden = type(cx) == "number" and Spots.between(cx, cy, cz, x, y, z, IN_FRONT, yours) ~= nil
    end
    local to = if l.hidden then 0 else 1
    local there = l.there or to
    l.there = there + math.clamp(to - there, -dt * FADES, dt * FADES)
    return l.there :: number
end

local function place_pictures()
    table.clear(shown)
    local dt = math.clamp(Game.now - pictured_at, 0, 0.5)
    pictured_at = Game.now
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
        local seen = if sx ~= nil and above ~= 0 then how_visible(l, p.x, p.y, z, dt) else 0
        if seen > 0.02 then
            local size = math.clamp(math.abs(sy - above) * 2 * 1080 * TALL, SMALLEST, LARGEST)
            local picture = { x = sx * width, y = sy * 1080, size = size, color = l.can.color, seen = seen, name = nil }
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
                kit.draw.image(picture, s.x - s.size / 2, s.y - s.size / 2, s.size, s.size, { s.color[1], s.color[2], s.color[3], s.seen }, { 0, 0, 0.25, 0.5 })
            end
            if s.name ~= nil and s.seen > 0.5 then
                kit.draw.text(string.upper(s.name), s.x, s.y - s.size / 2 - 30, { size = 24, face = "heavy", color = s.color, align = "center" })
            end
        end
        local top = CARD_TOP - 14 - Drops.card_up()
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

parts["core/fallen"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What comes off a zombie flies away and lies on the ground, in the zombie's own clothes. For addons/limbs.luau.
--
-- By itself the game only hides an arm it takes off. So a stand-in is made below the street, of the same character and in
-- the same clothes and skin, frozen and touching nothing, and of this one only the arm is drawn. The plugin does that
-- (plugins/gto-bodies.asi, source in native/gto-pieces.c). Then the stand-in is moved so that the arm is where the zombie's was, flies
-- along a computed way and ends flat on the ground. Making and dressing somebody takes the game a moment, so it starts
-- with the first hit on an arm or a leg.
--
-- Until the plugin has said that nothing of a stand-in is drawn, it is invisible: nobody ever sees a whole one.
--
-- After an idea and with the findings of Enhanced Gore 1.2 by HowardTW (MIT).

local Bodies = require("@/core/joined")("core/body_parts")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Skins = require("@/core/joined_tricks")("core/skins")
local Spots = require("@/core/joined_2")("core/spots")

local TELL, SAYS = "gto.pieces", "gto.pieces.says"
local BELOW, ASIDE, NEAR = 10.0, 4.0, 1.5 -- metres: where stand-ins are made, how far from each other, and where they are looked for
local COMES_WITHIN, LATEST_MS, DRESSED_WITHIN = 4.0, 60000, 3.0 -- seconds, and how long one that is late is waited for to take it away
local SETTLES = 0.12 -- seconds from the clothes to when they are on
local LATE = 1.5 -- seconds: what isn't ready by then doesn't fall any more
local KEPT = 8.0 -- seconds a stand-in waits for somebody who was hit
local READY_MOST = 3 -- who wait at once
local FAR = 90.0 -- metres
local FALLS = 9.81
local EDGE, DEEPEST, LOST_AFTER = 1.5, 60.0, 3.0 -- metres down from where it was, metres, seconds
local SINKS = 0.008 -- metres: it lies a little in the ground
local EFFECT_FILE, BLEEDS, PAINTS = "core_blood", "blood_dismemberment_limb", "blood_dismemberment_head"
local PAINT_SIZE = 0.5
local LOGGED, LOGGED_TESTING = 150, 1500 -- lines, and with the Testing tools on
local AIR_AFTER, AIR_WIDE = 1.2, 0.5 -- seconds and metres: blood that is left in the air where something came off
local ASIDE_LEAST, ASIDE_MOST, HEAD_LEAST = math.rad(50), math.rad(85), 1.3 -- a head goes to the side, or it lands at the neck of the body
local SETTLED = 0.6 -- seconds
local TRACED = 16 -- pictures that the log shows of one that jumps
local WATCHED, WATCHED_ON = 5.0, 20.0 -- seconds after which the log says how much a stand-in moved its head, and once more
local JUMPS = 0.005 -- metres from one picture to the next
-- A head that lies: its stand-in goes after the head as the game has it, or its hair would hang beside it, and rests when it is near.
-- Some bodies go to and fro in every picture, perhaps because they answer to being put somewhere. Going after that made it worse, so
-- then the middle of it has to do for a while, longer each time.
local MIDDLE_OF, SHAKES_FADE, SHAKES = 0.4, 0.5, 3 -- seconds, seconds, and so many turns back within about that time
local HOLDS, MOST_HOLD, PUT_EVERY, MOST_WAIT = 1, 16, 0.1, 2 -- seconds
local STEP_TURN = math.rad(2) -- radians from one picture to the next
local NEAR_BY, NEAR_TURN = 0.004, math.rad(1) -- metres, radians it may be off
local ABOUT_BY, ABOUT_TURN = 0.03, math.rad(5) -- and while it shakes
-- Being put somewhere seems to end what a stand-in was told to do. One that isn't told to stand still walks on the spot, and its head
-- goes ahead by a step and back again, the hair with it.
local STANDS, NOT_TOLD = Host.hash("SCRIPT_TASK_STAND_STILL"), 7 -- what the game answers when somebody isn't at it
local PAUSES, MOST_PAUSE, QUIET = 0.5, 4, 1 -- seconds it gets after that to come to rest, more each time, till it was quiet for so long
local DOWN_FOR, EVERY_FALL = 60, 0x1FFFFF -- seconds the game leaves it down, asked again at half of that, and all reasons to fall
local STANDS_LOOK, MOST_LOOK = 0.25, 4 -- seconds between two looks at that, and at most when telling it is no use
local OFF_BY = 0.005 -- metres the game may have it off its spot
local UNIT = 20000 -- of the numbers that the plugin says
local SHOWN_FOR, SHOWN_AT, SHOWN_TURNS = 40, 1.1, 0.35 -- seconds, metres in front of you, radians a second

-- Hair swings by itself, by how the game moves the stand-in's head and not by where that is drawn. So a stand-in does
-- a movement the game has anyway, 20 times slower: it doesn't look about, breathe or shift its weight then. The game doesn't keep
-- the last picture of one (seen in the log: over at once), and one that is over leaves the stand-in to itself.
-- That was not enough: it gets up, and what it is told doesn't hold. So the plugin also keeps the first frame of its movement and gives the
-- game that one again in every picture ("cold", native/gto-hair.c). Then there is nothing left for hair to go by, whatever it does.
local FROZEN: { [string]: boolean } = { A = true, E = true } -- of the ways under Testing
local COLD_AFTER = 0.25 -- seconds after which a head of way E isn't gone after any more
local HELD_FILE, HELD_CLIP = "scripted@interactive_events@ie_vrbow@ig2_crazed_ped_grapple_attack", "stage_01_male"
local HELD_AGAIN, HELD_TIMES = 0.5, 6 -- seconds between two looks at whether it still does, and how often it is asked to

Settings.switch({ tab = "Limbs", key = "limb_stay", label = "They stay on the ground", help = "What comes off flies away and lies there, in the zombie's own clothes.", default = false })
Settings.number({ tab = "Limbs", key = "limb_stay_most", label = "Most on the ground", help = "The oldest goes first.", unit = "", default = 8, min = 1, max = 20, step = 1, presets = { 4, 8, 12, 20 } })
Settings.number({ tab = "Limbs", key = "limb_stay_for", label = "They lie there for", help = "Then they vanish.", unit = " s", default = 60, min = 10, max = 600, step = 10, presets = { 30, 60, 120, 300 } })
Settings.number({ tab = "Limbs", key = "limb_fly", label = "How far they fly", help = "About so many metres. Hands further, legs and heads less.", unit = " m", default = 3, min = 0, max = 10, step = 1, presets = { 1, 3, 5, 8 } })

-- What a stand-in doesn't put on, by the names of the slots. All of it but the part is drawn without a size, at the cut, but
-- loose clothes hang by the game's own cloth and would lie there as a whole jacket. Hats fly off by themselves.
-- The numbers are slots without a name: belts and what hangs on them, helmets, towels, bracelets, glasses, wigs, anklets.
local OFTEN: { string | number } = { "dress", "hats", "helmets", "vests", "gilets", "armortorso", "suspenders", "neckwear", "necklaces", "badges", "pins", "aprons", "backpacks", "handbags", "dufflebags", "slings", "bagstraps", "parachutes", "holstersshoulder", "beltbuckles", "wings", "lights", "wraps", "skirts", "tags", "costume", 0xCB9390D3, 0x62835DE4, 0x723DF010, 0x25584DB6, 0x206F73E8, 0x0BEFAAF4, 0x5AE6B7F8, 0x565051D5, 0x93D8D754 }
local LOWER: { string | number } = { "pants", "shorts", "shoes", "boots", "socks", "armorleg", "holstersleg", "undies", 0xC612EE21, 0x800AAB53 }
local ON_HEAD: { string | number } = { "masks", "goggles", "shades", "headphones", "haircaps", "hairaccessories", "bandanas", 0xAA762282, 0xB0BE5649, 0x5438003C, 0x50FA3613 }
local UPPER: { string | number } = { "shirts", "tshirts", "tanktops", "sweatshirts", "hoodies", "jackets", "coats", "patches", "armorarm", "holstersarm", "gloves", "bras", 0x192E2C0B, 0x96B79275 }
local LEAVES_OUT: { [string]: { { string | number } } } = { arm = { OFTEN, LOWER, ON_HEAD }, leg = { OFTEN, UPPER, ON_HEAD }, head = { OFTEN, UPPER, LOWER } }
local ALSO = { "", "alt", "proxy" } -- each of those slots is there three times

-- All three of a slot, as the game wants them. One that is a number has no others.
local function slots_of(word: string | number): { number }
    if type(word) == "number" then
        return { word }
    end
    local out = {}
    for i, start in ALSO do
        out[i] = Host.hash(start .. word)
    end
    return out
end
-- A head and an arm take only what is known to be theirs: a chain that nobody knows would hang in the air beside them.
-- The two numbers are the skin of hands and legs, which have no name that the game knows.
local BODY: { string | number } = { "skin", "heads", "head", "eyes", "hair", "teeth", "beards", "facialhair", "eyebrows", "eyelashes", "makeup", "basetops", "basebottoms", "bodyuppers", "bodylowers", 0x3817131D, 0x44925BFD }
local TAKES: { [string]: { { string | number } } } = { head = { ON_HEAD, { "piercings" } }, arm = { UPPER, { "rings", "bracelets", "watches" } } }

type Vec = { number }
type Axes = { Vec } -- where something's own right, ahead and up point
type Shape = { points: { Vec }, thick: { number }, middle: Vec, long: Vec, up: Vec }
type Way = { from: Vec, speed: Vec, ends: number, turned: Axes, about: Vec, angle: number, wall: boolean, lost: boolean } -- lost: there is no ground where it goes
type Shift = { n: { number }, text: string, axes: Axes, by: Vec } -- how the game has turned and moved a head since it came off, in the space of its stand-in
type StandIn = {
    z: any,
    of: string, -- the zombie's handle
    model: string,
    ped: string?,
    state: string, -- "comes", "hides", "naked" till it is known what for, "dresses", "settles", "waits", "shows", "flies", "lies"
    since: number,
    collection: number?,
    look: any,
    puts_on: { string },
    kind: string?, -- dressed for "arm", "leg" or "head", nil: not known yet
    wanted: number, -- when somebody last thought it may be needed
    part: number?,
    gone: number?,
    lost_at: number,
    from: Vec?, -- where the middle of the part was, and which way it pointed and went
    points: Vec?,
    goes: Vec?,
    shape: Shape?,
    way: Way?,
    bounced: boolean,
    spot: Vec?, -- where the stand-in itself was put last, and how it was turned
    axes: Axes?,
    floor: number?, -- under one that lies
    strayed: number, -- metres that a head was off at most, because its stand-in stood differently
    base: Shape?, -- a head as it came off
    stands: Shift?, -- what the stand-in stands for: `shift`, or close to it
    rest: { last: Shift, before: Shift, middle: Shift, jumped: number, put: number, shakes: number, till: number, hold: number, wait: number, still: number, pause: number }?, -- for one that lies: what the game did last and before, the middle of it, and till when it is taken for one that shakes
    moves: number, -- how often it was put somewhere since it lies
    trace: { string }?, -- the first ones that jumped, for the log
    shift: Shift?, -- how it sits on its stand-in now, and what the plugin was told last that it stands for
    told: string?,
    held: { at: number, times: number, plays: boolean }?, -- in one movement: when that was looked at last, and whether it was
    hair: string?, -- the way it was held from the first
    cold: number?, -- since when the plugin keeps its movement as it was
    told_to_stand: { down: number, moved: boolean, next: number, wait: number, looks: number, forgot: number, times: number }, -- whether it was put somewhere since it was told, and how that went
    bled: Vec?, -- where blood is still in the air
    sway: { spot: Vec, turned: Axes, far: number, angle: number, step: number, last: Vec, jumps: number, jumped: number, again: boolean, since: number }?,
    long: Vec?, -- which way a head lies in the world, and its upper side
    up: Vec?,
}

local cfg = Rules.values
local spawner = Host.new_spawner()
local all: { StandIn } = {} -- the oldest first
local leaving: { { ped: string, frames: number } } = {}
local ready, asked = false, false
local lines, place = 0, 0
local worn: { [string]: { collection: number, at: number } } = {} -- what somebody wore before the head went
local shown: { s: any, since: number, spot: Vec?, turn: number? }? = nil -- a head that testers look at
local strange: { [string]: boolean } = {} -- things the log has named already
local GONE_BEFORE_NOT = 99

local Fallen = {}

local function note(text: string)
    lines += 1
    if lines <= (if cfg.testing_tools then LOGGED_TESTING else LOGGED) then
        Host.log("limbs: " .. text)
    end
end

-- Sums ------------------------------------------------------------------------------------------------

local function add(a: Vec, b: Vec, times: number?): Vec
    local t = times or 1
    return { a[1] + b[1] * t, a[2] + b[2] * t, a[3] + b[3] * t }
end

local function dot(a: Vec, b: Vec): number
    return a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
end

local function cross(a: Vec, b: Vec): Vec
    return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
end

local function length(a: Vec): number
    return math.sqrt(dot(a, a))
end

local function unit(a: Vec, otherwise: Vec): Vec
    local long = length(a)
    return if long > 1e-4 then { a[1] / long, a[2] / long, a[3] / long } else otherwise
end

local function turn(v: Vec, about: Vec, angle: number): Vec
    local c, s = math.cos(angle), math.sin(angle)
    return add(add({ v[1] * c, v[2] * c, v[3] * c }, cross(about, v), s), about, dot(about, v) * (1 - c))
end

local function turned(axes: Axes, about: Vec, angle: number): Axes
    return { turn(axes[1], about, angle), turn(axes[2], about, angle), turn(axes[3], about, angle) }
end

local function out_of(axes: Axes, v: Vec): Vec -- from its own space into the world
    return add(add(add({ 0, 0, 0 }, axes[1], v[1]), axes[2], v[2]), axes[3], v[3])
end

-- The one turn that takes the first into the second.
local function between(a: Axes, b: Axes): (Vec, number)
    local v, same = { 0.0, 0.0, 0.0 }, -1.0
    for i = 1, 3 do
        v = add(v, cross(a[i], b[i]))
        same += dot(a[i], b[i])
    end
    local s = length(v) / 2
    if s > 1e-3 then
        return unit(v, { 0, 0, 1 }), math.atan2(s, same / 2)
    elseif same > 0 then
        return { 0, 0, 1 }, 0
    end
    local best: Vec = { 0, 0, 0 } -- half round: the line that stays where it is
    for i = 1, 3 do
        local line = add(a[i], b[i])
        if length(line) > length(best) then
            best = line
        end
    end
    return unit(best, { 0, 0, 1 }), math.pi
end

-- The game's three angles, turned about its axes in its order 2.
local function angles(axes: Axes): (number, number, number)
    if math.abs(axes[2][3]) > 0.9999 then -- standing on end: turning about two of them is the same then
        return math.asin(math.clamp(axes[2][3], -1, 1)), 0, math.atan2(axes[1][2], axes[1][1])
    end
    return math.asin(math.clamp(axes[2][3], -1, 1)), math.atan2(-axes[1][3], axes[3][3]), math.atan2(-axes[2][1], axes[2][2])
end

-- The part of a stand-in that is drawn, in its own space: along its bones, how thick it is there, where its weight is,
-- which way it is long, and which of its sides ends up on top.
local HEAD_TOP = 0.2
local UPPER_HALF, LOWER_HALF = 15, 16 -- only of our own models
local function shape_of(part: number, bones: { Vec }, ended: boolean, wide: number?): Shape? -- ended: nothing is on the last bone any more
    local points, thick = {}, {}
    local up: Vec
    if part <= 1 then
        points = { bones[1], bones[2], add(bones[2], { 0, 0.02, HEAD_TOP }) }
        thick = { 0.055, 0.08, 0.07 }
        up = { if math.random() < 0.5 then 1 else -1, 0, 0 } -- on one of its ears
    else
        local leg = part >= 9
        for i, bone in bones do
            points[i] = bone
        end
        local last = points[#points]
        local before = if #points > 1 then points[#points - 1] else nil
        local on = if before ~= nil then unit(add(last, before, -1), { 0, 0, -1 }) else { 0, 0, -1 }
        if not ended then
            points[#points + 1] = if leg then add(add(last, { 0, 0.16, 0 }), { 0, 0, -0.06 }) else add(last, on, 0.17)
        end
        local from, to = if leg then 0.085 else 0.055, if leg then 0.045 else 0.025
        for i = 1, #points do
            thick[i] = if #points == 2 then to + 0.01 else from + (to - from) * (i - 1) / (#points - 1)
        end
        up = { 0, 0, 0 }
    end
    if part >= UPPER_HALF then
        points, thick, up = table.clone(bones), {}, { 0, 1, 0 }
        for i = 1, #points do
            thick[i] = 0.11
        end
    end
    for i = 1, #points do
        thick[i] *= wide or 1
    end
    local middle, weight = { 0.0, 0.0, 0.0 }, 0.0
    for i = 1, #points - 1 do
        local r = (thick[i] + thick[i + 1]) / 2
        local w = length(add(points[i + 1], points[i], -1)) * r * r
        middle = add(add(middle, points[i], w / 2), points[i + 1], w / 2)
        weight += w
    end
    if weight < 1e-7 then
        return nil
    end
    middle = { middle[1] / weight, middle[2] / weight, middle[3] / weight }
    local long = unit(add(points[#points], points[1], -1), { 0, 0, -1 })
    if length(up) < 0.5 then
        local bend: Vec = { 0, 0, 0 } -- an elbow or a knee lies flat too
        for _, p in points do
            local off = add(p, points[1], -1)
            off = add(off, long, -dot(off, long))
            if length(off) > length(bend) then
                bend = off
            end
        end
        up = if length(bend) > 0.025 then cross(long, bend) else cross(long, { 0, 1, 0 })
    end
    up = unit(add(up, long, -dot(up, long)), unit(cross(long, { 0, 1, 0 }), { 1, 0, 0 }))
    return { points = points, thick = thick, middle = middle, long = long, up = up }
end

-- How somebody has to be turned for this part of him to point and to face these ways.
local function turned_to(shape: Shape, to_long: Vec, to_up: Vec): Axes
    local to_side, side = cross(to_long, to_up), cross(shape.long, shape.up)
    local axes: Axes = {}
    for i = 1, 3 do
        axes[i] = add(add(add({ 0, 0, 0 }, to_long, shape.long[i]), to_up, shape.up[i]), to_side, side[i])
    end
    return axes
end

-- How it lies in the end: its long way along the ground, that way or as it pointed, whichever side of it is nearer on
-- top. Also how high its middle is then.
local function flat(shape: Shape, now: Axes, along: Vec): (Axes, number)
    local top = if out_of(now, shape.up)[3] >= 0 then 1 else -1
    local to_long = unit({ along[1], along[2], 0 }, { 1, 0, 0 })
    local to_up = { 0, 0, top }
    local axes = turned_to(shape, to_long, to_up)
    local low = math.huge
    for i, p in shape.points do
        low = math.min(low, out_of(axes, add(p, shape.middle, -1))[3] - shape.thick[i])
    end
    return axes, math.max(0, -low - SINKS)
end

local function at(way: Way, t: number): Vec
    return { way.from[1] + way.speed[1] * t, way.from[2] + way.speed[2] * t, way.from[3] + way.speed[3] * t - FALLS / 2 * t * t }
end

local function turned_at(way: Way, t: number): Axes
    return turned(way.turned, way.about, way.angle * math.min(1, t / way.ends))
end

local function lands_after(height: number, up: number): number -- seconds, from so far above where it ends
    return (up + math.sqrt(math.max(0, up * up + 2 * FALLS * height))) / FALLS
end

-- How much of the way between two points is free: 1 all of it.
local function free(a: Vec, b: Vec, not_this: string): number
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", a[1], a[2], a[3], b[1], b[2], b[3], 1, not_this, 7)
    if type(test) ~= "number" or test == 0 then
        return 1
    end
    local hit, where, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    if Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, where, normal, entity, false) ~= 2 or buffer.readi32(hit, 0) == 0 then
        return 1
    end
    local far = length(add({ buffer.readf32(where, 0), buffer.readf32(where, 4), buffer.readf32(where, 8) }, a, -1))
    return math.clamp(far / math.max(0.01, length(add(b, a, -1))), 0, 1)
end

-- Its way from where it is now, that fast, to where it lies. Nil when there is no ground.
local function plan(s: StandIn, from: Vec, now: Axes, speed: Vec, along: Vec, round: boolean): Way?
    local shape = s.shape :: Shape
    local floor = Spots.under(from[1], from[2], from[3] + 0.4)
    if floor == nil or from[3] - floor > 8 then
        return nil
    end
    local ends, lift = flat(shape, now, along)
    local start = { from[1], from[2], math.max(from[3], floor + lift + 0.02) }
    local t = lands_after(start[3] - floor - lift, speed[3])
    local flown = { speed[1] * t, speed[2] * t, 0 }
    local far, reach = length(flown), length(add(shape.points[#shape.points], shape.points[1], -1)) / 2
    local wall = false
    if far > 0.05 then
        local whole = far + reach
        local open = free(start, add(start, flown, whole / far), s.ped :: string)
        if open < 1 then -- it stops before the wall and comes down there
            local part = math.clamp((open * whole - reach) / far, 0.02, 1)
            speed = { speed[1] * part, speed[2] * part, speed[3] }
            flown = { flown[1] * part, flown[2] * part, 0 }
            wall = true
        end
    end
    -- The ground there may be higher or lower. Over an edge it goes on as fast as it was and falls all the way.
    local there = Spots.under(start[1] + flown[1], start[2] + flown[2], start[3] + 0.4)
    local lost = there == nil or start[3] - there > DEEPEST
    if lost then
        t = LOST_AFTER
    elseif start[3] - (there :: number) > EDGE then
        for _ = 1, 2 do
            t = lands_after(start[3] - (there :: number) - lift, speed[3])
            there = Spots.under(start[1] + speed[1] * t, start[2] + speed[2] * t, (there :: number) + 2) or there
        end
        t = lands_after(math.max(0, start[3] - (there :: number) - lift), speed[3])
    else
        local again = lands_after(math.max(0, start[3] - (there :: number) - lift), speed[3])
        if again > 0.02 then
            speed = { flown[1] / again, flown[2] / again, speed[3] }
            t = again
        end
    end
    local about, angle = between(now, ends)
    if round and t > 0.55 then
        angle += 2 * math.pi
    end
    return { from = start, speed = speed, ends = math.max(0.03, t), turned = now, about = about, angle = angle, wall = wall, lost = lost }
end
Fallen.sums = { turn = turn, shape_of = shape_of, flat = flat, between = between, turned = turned, out_of = out_of, angles = angles, lands_after = lands_after } -- for the checks

-- Stand-ins -------------------------------------------------------------------------------------------

local function in_hex(ped: string): string
    return (string.gsub(ped, ".", function(c)
        return string.format("%02x", string.byte(c))
    end))
end

local function to_state(s: StandIn, state: string)
    s.state, s.since = state, Game.now
end

-- One that may still be loading is let go a while later, as core/skins does.
local LET_GO_AFTER = 10.0
local loading: { { collection: number, at: number } } = {}

local function let_go_of_clothes(s: StandIn, loaded: boolean?)
    if s.collection ~= nil then
        if s.state == "dresses" and not loaded then
            table.insert(loading, { collection = s.collection, at = Game.now })
        else
            Skins.release(s.collection)
        end
        s.collection, s.look = nil, nil
    end
end

-- The game still draws somebody for a moment after it was told to delete them. So first nothing of them is.
local function remove(s: StandIn)
    let_go_of_clothes(s)
    local i = table.find(all, s)
    if i ~= nil then
        table.remove(all, i)
    end
    s.state = "gone"
    if shown ~= nil and shown.s == s then
        shown = nil
    end
    local ped = s.ped
    if ped ~= nil and Game.exists(ped) then
        Game.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, false)
        Host.tell_plugin(TELL, "none " .. in_hex(ped))
        table.insert(leaving, { ped = ped, frames = 0 })
    end
end

local function send_away()
    for i = #leaving, 1, -1 do
        local one = leaving[i]
        one.frames += 1
        if one.frames >= 3 then
            table.remove(leaving, i)
            Host.tell_plugin(TELL, "drop " .. in_hex(one.ped))
            spawner:untrack(one.ped)
            Game.delete_ped(one.ped)
        end
    end
end

local file_asked = false
local asked_leans = false -- of our plugin that bends bodies, once
local function can_be(): boolean
    return ready and (cfg.limb_stay or cfg.rare_limbs)
end

-- The rare zombies have a setting of their own, and models that are cut already; see addons/cuts.luau.
local function falls_from(z: any): boolean
    return can_be() and (cfg.limb_stay or z.rare ~= nil)
end

-- Whether it moves by itself, as people do who stand about.
local function idles(ped: string, does: boolean)
    Game.call("PED::SET_PED_CAN_PLAY_AMBIENT_ANIMS", "h,b->", ped, does)
    Game.call("PED::SET_PED_CAN_PLAY_AMBIENT_BASE_ANIMS", "h,b->", ped, does)
end

-- One for a head is held in one movement, and again when the game has taken it out of that, as new clothes may. Just asking for
-- the movement helped about every second one: whatever else keeps it busy has to go first.
local function hold(s: StandIn)
    local ped = s.ped
    if ped == nil then
        return
    elseif s.kind ~= "head" or s.ours ~= nil then
        if s.held ~= nil then -- it is for an arm or a leg now, and those hang as they do on somebody who stands
            s.held, s.hair = nil, nil
            Host.stop_clip(ped, HELD_FILE, HELD_CLIP, 0.01)
            Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, false)
            idles(ped, true)
        end
        return
    end
    local way = s.hair or cfg.head_hair
    s.hair = way -- another one would move a head that lies already
    if way == "C" then
        return
    end
    local held = s.held or { at = -math.huge, times = 0, plays = false }
    if Game.now - held.at < HELD_AGAIN then
        return
    end
    held.at = Game.now
    if way == "B" then
        if s.part ~= nil and held.times > 0 or Host.clips_ready(HELD_FILE) ~= true then
            return -- asking again would move a head that is off
        end
        held.plays = held.times > 0 and Host.clip_plays(ped, HELD_FILE, HELD_CLIP)
        if held.plays or held.times >= HELD_TIMES then
            return
        end
    elseif held.times > 0 then
        return
    end
    held.times += 1
    s.held = held
    idles(ped, false)
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
    Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
    Game.call("PED::SET_PED_CAN_RAGDOLL", "h,b->", ped, false)
    if way == "B" then
        local fine, why = Host.hold_clip(ped, HELD_FILE, HELD_CLIP)
        if not fine or held.times > 1 then
            note(string.format("a stand-in is held still while it %s, time %d: %s", s.state, held.times, tostring(why)))
        end
    else
        Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
    end
end

local function make(z: any): StandIn?
    local x, y, height = Game.position(z.ped)
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", z.ped)
    if x == nil or model == nil then
        return nil
    end
    place = place % 16 + 1
    local s: StandIn = { z = z, of = z.ped, model = tostring(model), ped = nil, state = "comes", since = Game.now, collection = nil, look = nil, puts_on = {}, kind = nil, wanted = Game.now, part = nil, gone = nil, lost_at = 0, from = nil, points = nil, goes = nil, shape = nil, way = nil, bounced = false, spot = nil, axes = nil, floor = nil, strayed = 0, base = nil, stands = nil, rest = nil, moves = 0, trace = nil, shift = nil, told = nil, bled = nil, held = nil, hair = nil, cold = nil, told_to_stand = { down = -math.huge, moved = true, next = 0, wait = STANDS_LOOK, looks = 0, forgot = 0, times = 0 }, sway = nil, long = nil, up = nil }
    s.ours = z.rare
    table.insert(all, s)
    local px, py = x + ((place - 1) % 4) * ASIDE, y + ((place - 1) // 4) * ASIDE
    spawner:spawn_async({ model = s.model, x = px, y = py, z = height - BELOW, snap_ground = false, search_radius = NEAR, behavior = "none", timeout_ms = LATEST_MS }, function(ped: string?, problem: string?)
        if ped == nil then
            note("no stand-in: " .. tostring(problem))
            remove(s)
            return
        end
        Game.make_nobody(ped) -- or the one of a policeman gets bitten, and a zombie of which only an arm is seen comes for you
        Game.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, false)
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
        Game.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ped, false, false, false)
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
        Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, px, py, height - BELOW, false, false, false, -1.0)
        Game.call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", ped, 0.0, 0.0, 0.0, 2, true)
        if cfg.head_hair ~= "C" then
            -- In an outbreak the game had their heads near the ground, as if they had fallen over, and the hair of a head goes with that.
            Game.call("PED::SET_PED_CAN_RAGDOLL", "h,b->", ped, false)
            Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
        end
        s.ped = ped
        if s.state == "gone" then -- it took too long
            Host.tell_plugin(TELL, "none " .. in_hex(ped))
            table.insert(leaving, { ped = ped, frames = 0 })
            return
        end
        to_state(s, "hides")
        Host.tell_plugin(TELL, "none " .. in_hex(ped))
    end)
    return s
end

local function of(z: any): StandIn?
    for _, s in all do
        if s.of == z.ped and s.part == nil then
            return s
        end
    end
    return nil
end

-- What it is for is known now. One that is dressed for something else puts on other things.
local function dress_for(s: StandIn, kind: string)
    if s.kind == kind then
        return
    end
    s.kind = kind
    if s.state == "dresses" then
        s.again = true -- first what loads now has to be there
    elseif s.state ~= "comes" and s.state ~= "hides" and s.state ~= "naked" then
        let_go_of_clothes(s)
        to_state(s, "naked")
        Host.tell_plugin(TELL, "none " .. in_hex(s.ped :: string))
    end
end

-- With a head the game takes everything that belongs to it out of what somebody wears, the face, the hair and all. So this
-- has to be copied before, or the stand-in has no head either.
function Fallen.remember(z: any)
    if not falls_from(z) or z.rare ~= nil or not Game.exists(z.ped) then
        return
    end
    local before = worn[z.ped]
    if before ~= nil then
        Skins.release(before.collection)
        worn[z.ped] = nil
    end
    local collection = Skins.copy_of(z.ped)
    if collection ~= nil then
        worn[z.ped] = { collection = collection, at = Game.now }
    end
end

-- One of the zombie's kind, for when the next hit takes something off. `kind`: "arm", "leg" or "head", when it is known what
-- was hit: then it also puts on what the zombie wears.
function Fallen.prepare(z: any, kind: string?)
    if not falls_from(z) then
        return
    end
    local s = of(z)
    if s == nil then
        local waiting, longest = 0, nil
        for _, other in all do
            if other.part == nil then
                waiting += 1
                longest = if longest == nil or other.wanted < longest.wanted then other else longest
            end
        end
        if waiting >= READY_MOST then
            remove(longest :: StandIn)
        end
        s = make(z)
    end
    if s ~= nil then
        s.wanted = Game.now
        if kind ~= nil then
            dress_for(s, kind)
        end
    end
end

-- A head falls with its neck, whether the zombie lost that too or not: the skin of a face hangs on bones of both, and
-- without the neck the face would be drawn into the cut.
local HEAD_AND_NECK = 1
local OURS = 20 -- on top of the part, for a model that is cut already
local BONES: { [number]: { string } } = { [HEAD_AND_NECK] = { "SKEL_Neck1", "SKEL_Head" } }
for _, limb in Bodies.LIMBS do
    for piece = 1, 3 do
        BONES[limb.first + 3 - piece] = table.move(limb.bones, piece, 3, 1, {})
    end
end

BONES[UPPER_HALF] = { "SKEL_Spine1", "SKEL_Spine3", "SKEL_Neck1", "SKEL_Head" }
BONES[LOWER_HALF] = { "SKEL_Pelvis", "SKEL_L_Calf", "SKEL_L_Foot" }

-- Where the bones of a part are in the world. `gone`: from that part on it was off before.
local function bones_at(ped: string, part: number, gone: number?): { Vec }?
    local names = BONES[part]
    if names == nil then
        return nil
    end
    local out = {}
    for i, name in names do
        if gone ~= nil and part - (i - 1) < gone then
            break -- it ends at the bone where the lost part began
        end
        local spot = Bodies.bone(ped, name)
        if spot == nil then
            return nil
        end
        out[i] = { spot.x, spot.y, spot.z }
    end
    return out
end

-- Called when the game has taken a part off. (gx, gy): the way it goes. `gone`: the part of the same limb that was off before.
function Fallen.fall(z: any, part: number, gx: number, gy: number, gone: number?)
    if not falls_from(z) then
        return
    end
    if part <= HEAD_AND_NECK then
        part, gone = HEAD_AND_NECK, nil
    end
    local bones = bones_at(z.ped, part, gone)
    if bones == nil then
        return
    end
    local on = 0
    for _, s in all do
        on += if s.part ~= nil then 1 else 0
    end
    for _, s in table.clone(all) do
        if on >= cfg.limb_stay_most and s.part ~= nil then
            remove(s)
            on -= 1
        end
    end
    local s = of(z) or make(z)
    if s == nil then
        return
    end
    local first, last = bones[1], bones[#bones]
    s.part, s.gone, s.lost_at = part, gone, Game.now
    s.missing = z.cut_off
    s.from = if part <= HEAD_AND_NECK then add(last, { 0, 0, 0.05 }) else { (first[1] + last[1]) / 2, (first[2] + last[2]) / 2, (first[3] + last[3]) / 2 }
    s.points = if part <= 1 then { 0, 0, 1 } else unit(add(last, first, -1), { 0, 0, -1 })
    s.goes = unit({ gx, gy, 0 }, { 1, 0, 0 })
    dress_for(s, if part <= 1 then "head" elseif part >= 9 then "leg" else "arm")
end

local function move(s: StandIn, middle: Vec, axes: Axes)
    local spot = add(middle, out_of(axes, (s.shape :: Shape).middle), -1)
    local pitch, roll, yaw = angles(axes)
    s.spot, s.axes = spot, axes
    s.told_to_stand.moved = true
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", s.ped, spot[1], spot[2], spot[3], false, false, false, -1.0)
    Game.call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", s.ped, pitch, roll, yaw, 2, true)
    if s.stands ~= nil and s.told ~= s.stands.text then
        s.told = s.stands.text
        Host.tell_plugin(TELL, string.format("as %s %s", in_hex(s.ped :: string), s.told :: string))
    end
end

-- A head has to go with its stand-in, for the hair does. The stand-in goes on breathing, nodding and looking about, and it
-- does not stand under the street as it does above it. So the plugin says in every frame where the game has the head now, the
-- stand-in is put the other way by as much, and the plugin draws the head for just that. Then nothing of it moves.
local function shift_of(text: string): Shift?
    local n = {}
    for word in string.gmatch(text, "%-?%d+") do
        table.insert(n, (tonumber(word) :: number) / UNIT)
    end
    if #n ~= 7 then
        return nil
    end
    local x, y, z, w = n[1], n[2], n[3], n[4]
    local axes = {
        { 1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w) },
        { 2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w) },
        { 2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y) },
    }
    return { n = n, text = text, axes = axes, by = { n[5], n[6], n[7] } }
end

-- This much of the way from one to the other.
local function part_way(from: Shift, to: Shift, share: number): Shift
    local same, size, n = 0, 0, {}
    for i = 1, 4 do
        same += from.n[i] * to.n[i]
    end
    for i = 1, 7 do
        n[i] = from.n[i] + ((if i <= 4 and same < 0 then -to.n[i] else to.n[i]) - from.n[i]) * share
        size += if i <= 4 then n[i] * n[i] else 0
    end
    size = math.sqrt(math.max(size, 1e-6))
    local words = {}
    for i = 1, 7 do
        words[i] = string.format("%d", math.round((if i <= 4 then n[i] / size else n[i]) * UNIT))
    end
    local out = shift_of(table.concat(words, " ")) or to
    for i = 1, 7 do
        out.n[i] = if i <= 4 then n[i] / size else n[i] -- not rounded, or small steps would never get there
    end
    return out
end

-- How far apart the two have the middle of the head, and how much they turn it.
local function apart(s: StandIn, a: Shift, b: Shift): (number, number)
    local middle = (s.base :: Shape).middle
    local _, angle = between(a.axes, b.axes)
    return length(add(add(out_of(a.axes, middle), a.by), add(out_of(b.axes, middle), b.by), -1)), angle
end

local function settle(s: StandIn, dt: number)
    local now, to = s.stands, s.shift
    if now == nil or to == nil or s.base == nil or s.hair == "C" then
        s.stands = to
        return
    end
    local rest = s.rest or { last = to, before = to, middle = now, jumped = -math.huge, put = -math.huge, shakes = 0, till = -math.huge, hold = HOLDS, wait = PUT_EVERY, still = -math.huge, pause = PAUSES }
    s.rest = rest
    local step, turn_by = apart(s, rest.last, to)
    rest.shakes *= math.exp(-dt / SHAKES_FADE)
    if step >= JUMPS or turn_by >= STEP_TURN then
        rest.jumped = Game.now
        local back, back_turn = apart(s, rest.before, to)
        if back < step / 2 and back_turn <= math.max(turn_by / 2, NEAR_TURN) then -- it is back where it was the time before
            rest.shakes += 1
        end
        rest.before = rest.last
    end
    rest.last = to
    rest.middle = part_way(rest.middle, to, 1 - math.exp(-dt / MIDDLE_OF))
    if rest.shakes >= SHAKES then
        if Game.now >= rest.till then
            rest.till, rest.hold, rest.wait = Game.now + rest.hold, math.min(rest.hold * 2, MOST_HOLD), PUT_EVERY
        end
    end
    local far, angle
    if Game.now >= rest.till then
        far, angle = apart(s, now, to)
        if far <= NEAR_BY and angle <= NEAR_TURN then
            if Game.now - rest.still >= QUIET then
                rest.pause = PAUSES
            end
            return
        end
        rest.still = Game.now
        if Game.now - rest.put >= rest.pause then
            if Game.now - rest.put < MOST_PAUSE + QUIET then
                rest.pause = math.min(rest.pause * 2, MOST_PAUSE)
            end
            s.stands, rest.middle, rest.put = to, to, Game.now
        end
        return
    end
    local goal = if Game.now - rest.jumped >= PUT_EVERY then to else rest.middle
    far, angle = apart(s, now, goal)
    if Game.now - rest.put >= rest.wait and (far > ABOUT_BY or angle > ABOUT_TURN) then
        s.stands, rest.put, rest.wait = goal, Game.now, math.min(rest.wait * 2, MOST_WAIT)
    end
end

local function find_head(s: StandIn)
    if s.state ~= "lies" then
        s.stands, s.rest = s.shift, nil
    end
    local base, shift = s.base, s.stands
    if base == nil or shift == nil or shift.text == s.told then
        return
    end
    local function moved(v: Vec): Vec
        return add(out_of(shift.axes, v), shift.by)
    end
    local points = {}
    for i, p in base.points do
        points[i] = moved(p)
    end
    s.shape = { points = points, thick = base.thick, middle = moved(base.middle), long = out_of(shift.axes, base.long), up = out_of(shift.axes, base.up) }
end

-- What the game has a stand-in do, for the log.
local function does(ped: string): string
    local out = {}
    for what, native in { fallen = "PED::IS_PED_RAGDOLL", lying = "PED::_IS_PED_LYING_DOWN", dead = "ENTITY::IS_ENTITY_DEAD", walking = "TASK::IS_PED_WALKING", running = "TASK::IS_PED_RUNNING" } do
        if Game.call(native, "h->b", ped) == true then
            table.insert(out, what)
        end
    end
    table.sort(out)
    return if #out > 0 then table.concat(out, ", ") else "on its feet"
end

-- How much there was to take back, for the log.
local function watch(s: StandIn)
    local shift = s.shift
    if shift == nil or s.state ~= "lies" or shown ~= nil or Game.now - s.since < SETTLED then
        return
    end
    local base = s.base
    if base == nil then
        return
    end
    local sway, spot = s.sway, add(out_of(shift.axes, base.middle), shift.by)
    if sway == nil then
        s.sway = { spot = spot, turned = shift.axes, far = 0, angle = 0, step = 0, last = spot, jumps = 0, jumped = 0, again = false, since = Game.now }
    elseif sway.since ~= math.huge then
        local _, angle = between(sway.turned, shift.axes)
        sway.far, sway.angle = math.max(sway.far, length(add(spot, sway.spot, -1))), math.max(sway.angle, angle)
        local step = length(add(spot, sway.last, -1))
        if step >= JUMPS then
            sway.jumps, sway.jumped = sway.jumps + 1, Game.now - s.since
            s.trace = s.trace or {}
        end
        local trace = s.trace
        if trace ~= nil and #trace < TRACED then
            local off, off_turn = apart(s, s.stands or shift, shift)
            table.insert(trace, string.format("%.0f %.0f %.0f %.0f %.0f/%.1f", spot[1] * 1000, spot[2] * 1000, spot[3] * 1000, math.deg(angle), off * 1000, math.deg(off_turn)))
            if #trace == TRACED then
                note("the head's stand-in " .. in_hex(s.ped :: string) .. " jumps, x y z in mm, degrees, and how far that is from where it was put (mm/degrees), picture by picture: " .. table.concat(trace, " | ") .. "; it is " .. does(s.ped :: string))
            end
        end
        sway.step = math.max(sway.step, step)
        sway.last = spot
        local over = if sway.again then WATCHED_ON else WATCHED
        if Game.now - sway.since >= over then
            local held = s.held
            note(string.format("the head on the ground, %s: in %.0f s the game moved it by %.1f mm (%.1f from one picture to the next) and turned it by %.1f degrees, and that was taken back; hair %s, asked %d times, %s; %d jumps, the last %.1f s after it lay; its movement %s; the stand-in was put somewhere %d times, told to stand still %d times, had forgotten it in %d of %d looks; it is %s", in_hex(s.ped :: string), over, sway.far * 1000, sway.step * 1000, math.deg(sway.angle), s.hair or "?", if held ~= nil then held.times else 0, if held ~= nil and held.plays then "holds" else "doesn't hold", sway.jumps, sway.jumped, if s.cold ~= nil then "is kept as it was" else "goes on", s.moves, s.told_to_stand.times, s.told_to_stand.forgot, s.told_to_stand.looks, does(s.ped :: string)))
            s.moves = 0
            if sway.again then
                sway.since = math.huge
            else
                s.sway = { spot = spot, turned = shift.axes, far = 0, angle = 0, step = 0, last = spot, jumps = 0, jumped = 0, again = true, since = Game.now }
            end
        end
    end
end

local function bleed(s: StandIn, middle: Vec, axes: Axes, size: number)
    if Game.call("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "u32->b", Host.hash(EFFECT_FILE)) ~= true then
        return
    end
    local shape = s.shape :: Shape
    local cut = add(middle, out_of(axes, add(shape.points[1], shape.middle, -1)))
    local out = out_of(axes, shape.long)
    Game.call("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", Host.hash(EFFECT_FILE))
    Game.call("GRAPHICS::_TRIGGER_PARTICLE_FX_NON_LOOPED_AT_COORD", "u32,v3,v3,f32,b,b,b,b,i32->i32", Host.hash(BLEEDS), cut[1], cut[2], cut[3], 0.0, math.asin(math.clamp(out[3], -1, 1)), math.atan2(-out[2], -out[1]), size, false, false, false, false, 0)
end

-- Blood on the skin and the clothes round the cut. The game paints them only for an effect that is on a bone.
function Fallen.paint(ped: string, part: number)
    local bone = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash(BONES[part][1]))
    if type(bone) ~= "number" or bone < 0 or Game.call("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "u32->b", Host.hash(EFFECT_FILE)) ~= true then
        return
    end
    Game.call("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", Host.hash(EFFECT_FILE))
    Game.call("GRAPHICS::_START_PARTICLE_FX_NON_LOOPED_ON_ENTITY_BONE", "u32,h,i32,v3,v3,f32,b,b,b,b,i32->i32", Host.hash(PAINTS), ped, bone, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, PAINT_SIZE, false, false, false, false, 0)
end

-- It is dressed and only the part is drawn: from here on it is the zombie's.
local function set_off(s: StandIn): boolean
    local ped, part = s.ped :: string, s.part :: number
    local bones = bones_at(ped, part, s.gone)
    local x, y, z = Game.position(ped)
    if bones == nil or x == nil then
        return false
    end
    for i, bone in bones do
        bones[i] = add(bone, { x, y, z }, -1)
    end
    local shape = shape_of(part, bones, s.gone ~= nil, if s.ours ~= nil then s.ours.thick else 1)
    if shape == nil then
        return false
    end
    s.shape = shape
    if part == HEAD_AND_NECK and s.ours == nil then
        s.base = shape
    end
    -- Turned from how the stand-in has it to how the zombie had it.
    local straight = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }
    local points = s.points :: Vec
    local about = cross(shape.long, points)
    local now = turned(straight, unit(about, { 1, 0, 0 }), math.atan2(length(about), dot(shape.long, points)))
    local goes = s.goes :: Vec
    if part <= 1 and cfg.limb_fly > 0 then
        goes = turn(goes, { 0, 0, 1 }, (ASIDE_LEAST + (ASIDE_MOST - ASIDE_LEAST) * math.random()) * (if math.random() < 0.5 then 1 else -1))
    end
    local side = (math.random() - 0.5) * 0.3
    local far = cfg.limb_fly * (0.65 + 0.7 * math.random()) * (if part <= 1 then 0.7 elseif part >= 9 then 0.9 elseif part % 3 == 0 then 1.2 else 1)
    if part <= 1 and cfg.limb_fly > 0 then
        far = math.max(far, HEAD_LEAST)
    end
    local up = if cfg.limb_fly == 0 then 0 else 1.6 + 1.1 * math.random()
    local from = s.from :: Vec
    local floor = Spots.under(from[1], from[2], from[3] + 0.4)
    local fast = math.min(10, far / math.max(0.2, lands_after(math.max(0, from[3] - (floor or from[3])), up)))
    local speed = { (goes[1] - goes[2] * side) * fast, (goes[2] + goes[1] * side) * fast, up }
    local lies = turn({ goes[1], goes[2], 0 }, { 0, 0, 1 }, (math.random() - 0.5) * 2.4)
    local way = plan(s, from, now, speed, lies, math.random() < 0.6)
    if way == nil then
        return false
    end
    s.way = way
    to_state(s, "flies")
    move(s, way.from, now)
    bleed(s, way.from, now, 0.25)
    s.bled = way.from
    Fallen.paint(ped, part)
    note(string.format("part %d falls, %.0f ms after it came off, %.1f m in %.1f s%s", part, (Game.now - s.lost_at) * 1000, length({ way.speed[1] * way.ends, way.speed[2] * way.ends, 0 }), way.ends, if way.wall then ", a wall is there" else ""))
    return true
end

Host.on_plugin(SAYS, function(text: string)
    local fits = string.match(text, "^ready (%d)$")
    if fits ~= nil then
        ready = fits == "1"
        Host.log(if ready then "limbs: what comes off can stay on the ground" else "limbs: what comes off cannot stay on the ground in this game")
        return
    end
    local whose, goes = string.match(text, "^head (%x+) ([%d%- ]+)$")
    for _, s in if whose ~= nil then all else {} do
        if s.ped ~= nil and s.base ~= nil and in_hex(s.ped) == whose and not (s.hair == "E" and s.cold ~= nil and Game.now - s.cold > COLD_AFTER) then
            s.shift = shift_of(goes) or s.shift
        end
    end
    local what, hex, rest = string.match(text, "^(%a+) (%x+) (%w+)$")
    if what == nil then
        return
    end
    for _, s in all do
        if s.ped == nil or in_hex(s.ped) ~= hex then
            continue
        end
        if what == "anew" then
            note("the game has set the skeleton of a head's stand-in up anew, time " .. rest .. ", " .. hex)
            s.told = nil -- said once more, and the stand-in put there again
        elseif what == "cold" then
            s.cold = s.cold or Game.now
            note("the movement of a head's stand-in is kept as it was, in " .. rest .. " frames by now, " .. hex)
        elseif what == "warm" then
            note("the movement of a head's stand-in can't be kept as it was: " .. rest .. ", " .. hex)
        elseif what == "stale" then
            note(string.format("the head's stand-in: in %s of 300 looks the game had made no new pose for it", rest))
        elseif what == "no" then
            note("a stand-in is of no use: " .. rest .. (if s.part ~= nil then ", part " .. s.part else ""))
            remove(s)
        elseif what == "none" and s.state == "hides" then
            Game.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", s.ped, true) -- from here on it is there for the game, and nothing of it is drawn
            to_state(s, "naked")
        elseif what == "only" and s.state == "shows" and not set_off(s) then
            remove(s)
        end
        return
    end
end)

-- Every frame -----------------------------------------------------------------------------------------

-- The zombie's own things, skin and wounds of the skin too, less what doesn't belong to that limb.
local function dress(s: StandIn): boolean
    if s.ours ~= nil then -- it comes with all it has
        to_state(s, "settles")
        return true
    end
    local before = if s.kind == "head" then worn[s.of] else nil
    if before ~= nil then
        worn[s.of] = nil -- it belongs to the stand-in now
    end
    local collection = if before ~= nil then before.collection elseif Game.exists(s.of) then Skins.copy_of(s.of) else nil
    if collection == nil then
        return false
    end
    s.collection = collection
    for _, words in LEAVES_OUT[s.kind :: string] do
        for _, word in words do
            for _, slot in slots_of(word) do
                Game.call("MISC::_REMOVE_OUTFIT_COLLECTION_ITEMS_WITH_TAG", "i32,u32->b", collection, slot)
            end
        end
    end
    local takes = TAKES[s.kind :: string]
    if takes ~= nil then
        local words = table.clone(BODY)
        for _, list in takes do
            for _, word in list do
                for _, slot in slots_of(word) do
                    table.insert(words, slot)
                end
            end
        end
        local out, stay = Skins.keep_only(collection, words)
        for i = #out, 1, -1 do
            if strange[out[i]] then
                table.remove(out, i)
            else
                strange[out[i]] = true
            end
        end
        if #out > 0 then
            note("a stand-in leaves out what nobody knows of a " .. s.kind .. ": " .. table.concat(out, " ") .. ", and keeps " .. stay .. " small pieces")
        end
    end
    s.puts_on = Skins.worn_things(collection)
    if Game.call("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", collection) ~= true then
        note("a stand-in cannot be dressed, " .. #s.puts_on .. " things")
        return false
    end
    to_state(s, "dresses")
    return true
end

-- A stand-in for a head lies on its side as the head does, and the game takes that for somebody who fell: seen in the log, it gets up,
-- and its hair goes along. So the game is asked to leave it down, and not to let it answer to what goes on around it.
local function leave_down(ped: string)
    Game.call("PED::_BLOCK_PED_GETUP_FOR_TIME", "h,i32->", ped, DOWN_FOR * 1000)
    Game.call("PED::_SET_BLOCK_PED_REACTIONS", "h,b->", ped, true)
    Game.call("PED::_SET_SHOULD_PED_REACT_TO_EVENTS", "h,b->", ped, false)
    Game.call("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", ped, 0, false)
    Game.call("PED::_SET_PED_TO_DISABLE_RAGDOLL", "h,b->", ped, true)
    Game.call("PED::SET_RAGDOLL_BLOCKING_FLAGS", "h,i32->", ped, EVERY_FALL)
end

-- Right after it was put somewhere, and now and then.
local function stand(s: StandIn)
    local is = s.told_to_stand
    if s.hair ~= "C" and Game.now >= is.down then
        is.down = Game.now + DOWN_FOR / 2
        leave_down(s.ped :: string)
    end
    if s.hair == "B" or s.hair == "C" or not is.moved and Game.now < is.next then
        return
    end
    local forgot = Game.call("TASK::GET_SCRIPT_TASK_STATUS", "h,u32,b->i32", s.ped, STANDS, false) == NOT_TOLD
    is.looks += 1
    if forgot then
        is.forgot += 1
    end
    if forgot or is.moved then
        is.times += 1
        Game.call("TASK::TASK_STAND_STILL", "h,i32->", s.ped, -1)
    end
    is.wait = if forgot and not is.moved then math.min(is.wait * 2, MOST_LOOK) else STANDS_LOOK
    is.next, is.moved = Game.now + is.wait, false
end

-- A head flat on the ground, by where it is on its stand-in now.
local function lay(s: StandIn, spot: Vec)
    local floor, before = s.floor, s.axes
    if floor ~= nil and before ~= nil then
        local shape = s.shape :: Shape
        local axes, lift = flat(shape, before, out_of(before, shape.long))
        s.from = { spot[1], spot[2], floor + lift }
        s.long, s.up = out_of(axes, shape.long), out_of(axes, shape.up)
        move(s, s.from :: Vec, axes)
        stand(s)
    end
end

-- Keeps it exactly there.
local function keep_still(s: StandIn, dt: number)
    stand(s)
    watch(s)
    local before = s.told
    settle(s, dt)
    find_head(s)
    if s.hair ~= "C" and before ~= nil and s.stands ~= nil and s.stands.text == before and s.spot ~= nil then
        local x, y, z = Game.position(s.ped :: string)
        if x ~= nil and length(add({ x, y, z }, s.spot :: Vec, -1)) < OFF_BY then
            return -- it rests
        end
    end
    if s.from ~= nil and s.long ~= nil and s.up ~= nil then
        s.moves += 1
        move(s, s.from, turned_to(s.shape :: Shape, s.long, s.up))
        stand(s)
    end
end

-- In front of a tester's eyes, turning slowly, so that all sides of it can be seen. Its place is chosen once: when it went with the
-- view and with every picture of the game's pose, it swung from side to side.
local function show(s: StandIn, dt: number)
    local one = shown :: any
    local t = Game.now - one.since
    if t > SHOWN_FOR then
        shown, s.spot = nil, nil
        keep_still(s, 0) -- back on the ground
        return
    end
    if one.spot == nil then
        local x, _, _, dx, dy = Game.line_of_sight()
        local px, py, pz = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        if x == nil or px == nil then
            return
        end
        local far = math.max(0.1, math.sqrt(dx * dx + dy * dy))
        dx, dy = dx / far, dy / far
        one.spot, one.turn = { px + dx * SHOWN_AT, py + dy * SHOWN_AT, pz + 0.6 }, math.atan2(dx, -dy)
    end
    settle(s, dt)
    find_head(s)
    local turn_by = one.turn + t * SHOWN_TURNS
    local ahead = { -math.sin(turn_by), math.cos(turn_by), 0 }
    move(s, one.spot, { { ahead[2], -ahead[1], 0 }, ahead, { 0, 0, 1 } })
end

local function fly(s: StandIn, dt: number)
    local way = s.way :: Way
    local t = Game.now - s.since
    find_head(s)
    if t < way.ends then
        move(s, at(way, t), turned_at(way, t))
        return
    end
    if way.lost then
        note("part " .. (s.part :: number) .. " fell where there is no ground")
        remove(s)
        return
    end
    local spot, axes = at(way, way.ends), turned_at(way, way.ends)
    move(s, spot, axes)
    local fast = length({ way.speed[1], way.speed[2], 0 })
    if not s.bounced and not way.wall and fast > 1.2 then -- it comes up again a little, and further on
        s.bounced = true
        local again = plan(s, spot, axes, { way.speed[1] * 0.3, way.speed[2] * 0.3, 0.9 }, out_of(axes, (s.shape :: Shape).long), false)
        if again ~= nil then
            s.way = again
            to_state(s, "flies")
            return
        end
    end
    to_state(s, "lies")
    if s.part == HEAD_AND_NECK and s.ours == nil then
        s.floor = Spots.under(spot[1], spot[2], spot[3] + 0.3)
        note(string.format("the head lies, its middle %s above the ground, %s", if s.floor ~= nil then string.format("%.2f m", spot[3] - s.floor) else "nobody knows how far", if s.shift ~= nil then "and it is kept still" else "and the plugin does not say where the game has it"))
        lay(s, spot)
    end
    bleed(s, spot, axes, 0.15)
    Game.call("GRAPHICS::_ADD_BLOOD_POOL_AT_COORDS_WITH_PARAMS", "v3,f32,f32,f32,b,f32,b->", spot[1], spot[2], spot[3], 0.18, 0.18, 0.0, true, 1.0, false)
end

-- False when it has to go.
local function go_on(s: StandIn, dt: number): boolean
    local waited = Game.now - s.since
    if s.bled ~= nil and Game.now - s.lost_at >= AIR_AFTER then
        Game.call("GRAPHICS::REMOVE_PARTICLE_FX_IN_RANGE", "v3,f32->", s.bled[1], s.bled[2], s.bled[3], AIR_WIDE)
        s.bled = nil
    end
    if s.part ~= nil and s.way == nil and Game.now - s.lost_at > LATE then
        note("part " .. s.part .. " does not fall, its stand-in was not ready in time: it still " .. s.state)
        return false
    elseif s.state == "comes" then
        return waited < COMES_WITHIN -- the spawner says when it comes later, and then it goes at once
    elseif s.ped == nil or not Game.exists(s.ped) then
        if s.part ~= nil then
            note("part " .. s.part .. " is gone: the game has taken it")
        end
        return false
    end
    hold(s)
    if s.state == "hides" then
        return waited < 1
    elseif s.state == "naked" then
        if s.kind == nil then
            return Game.now - s.wanted < KEPT and Game.exists(s.of)
        end
        return dress(s)
    elseif s.state == "dresses" then
        s.look = s.look or Game.call("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "i32->h", s.collection)
        if Game.valid(s.look) and Game.call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", s.look) == true then
            if s.again then -- it is for something else by now
                s.again = nil
                let_go_of_clothes(s, true)
                to_state(s, "naked")
                return true
            end
            Game.call("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", s.ped, s.look, false)
            let_go_of_clothes(s, true)
            to_state(s, "settles")
        end
        return waited < DRESSED_WITHIN
    elseif s.state == "settles" then
        if waited >= SETTLES then
            for _, id in Skins.worn_ids(s.ped) do -- for the log: what it had on before and did not take off
                if table.find(s.puts_on, id) == nil and not strange[id] then
                    strange[id] = true
                    note("a stand-in still wears " .. id)
                end
            end
            if s.held ~= nil then
                s.held.at = -math.huge -- the clothes may have ended it
            end
            to_state(s, "waits")
        end
    elseif s.state == "waits" then
        if s.part ~= nil then
            to_state(s, "shows")
            Host.tell_plugin(TELL, string.format("only %s %d %d", in_hex(s.ped), s.part + (if s.ours ~= nil then OURS else 0), s.gone or GONE_BEFORE_NOT))
            for _, off in if s.part >= UPPER_HALF then s.missing or {} else {} do
                Host.tell_plugin("gto.cuts", string.format("off %s %d", in_hex(s.ped), off))
            end
            if s.kind == "head" and s.ours == nil and FROZEN[s.hair or ""] then
                Host.tell_plugin(TELL, "cold " .. in_hex(s.ped))
            end
        elseif Game.now - s.wanted > KEPT or not Game.exists(s.of) then
            return false
        end
    elseif s.state == "shows" then
        return waited < 1
    elseif s.state == "flies" then
        fly(s, dt)
    elseif s.state == "lies" then
        local x, y, z = Game.position(s.ped)
        local px, py, pz = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        if waited >= cfg.limb_stay_for then
            return false
        elseif x == nil or (px ~= nil and Game.distance(x, y, z, px, py, pz) >= FAR) then
            note(string.format("part %d is taken away after %.0f s, you are too far off", s.part :: number, waited))
            return false
        elseif shown ~= nil and shown.s == s then
            show(s, dt)
        elseif s.floor ~= nil then
            keep_still(s, dt)
        end
    end
    return true
end

Events.on("tick", function(dt)
    if can_be() and cfg.head_hair == "B" and not file_asked and Host.clips_ready(HELD_FILE) ~= false then
        file_asked = true -- it is there now, or this game doesn't have it
    end
    if not asked_leans and Game.exists(Game.call("PLAYER::PLAYER_PED_ID", "->h")) then
        asked_leans = true
        Host.ask_leans()
    end
    if not asked and (cfg.limb_stay or cfg.rare_limbs or cfg.testing_tools) and Game.exists(Game.call("PLAYER::PLAYER_PED_ID", "->h")) then
        asked = true
        Host.tell_plugin(TELL, "hello")
        Game.call("STREAMING::REQUEST_NAMED_PTFX_ASSET", "u32->", Host.hash(EFFECT_FILE))
    end
    spawner:tick(dt)
    send_away()
    if loading[1] ~= nil and Game.now - loading[1].at >= LET_GO_AFTER then
        Skins.release((table.remove(loading, 1) :: any).collection)
    end
    for ped, before in worn do
        if Game.now - before.at > LATE * 2 then -- its stand-in was dressed already
            Skins.release(before.collection)
            worn[ped] = nil
        end
    end
    for _, s in table.clone(all) do
        if s.state ~= "gone" and (not can_be() or not go_on(s, dt)) then
            remove(s)
        end
    end
end)

Events.on("started", function()
    lines = 0
end)
Host.on_unload(function()
    for _, s in all do
        if s.ped ~= nil and Game.exists(s.ped) then
            Game.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", s.ped, false)
        end
    end
    spawner:cleanup("delete")
end)

Settings.choice({ tab = "Testing", key = "head_hair", label = "Head: its hair lies still by", help = "For heads that come off from now on. A: its hidden body is frozen. B: moves slowly. C: follows. D: stands still. E: A, never moved.", default = "A", options = { "A", "B", "C", "D", "E" } })

Settings.action({
    tab = "Testing",
    key = "head_show",
    label = "Show a head up close",
    help = "One from the ground, in front of you for 40 seconds, turning in one place. Again brings it back.",
    run = function()
        for i = #all, 1, -1 do
            if all[i].part == HEAD_AND_NECK and all[i].state == "lies" then
                shown = { s = all[i], since = Game.now }
                all[i].since = Game.now -- or it may go meanwhile
                return
            end
        end
        Host.log("limbs: no head lies there")
    end,
})

-- For the checks and the log of a test: how many are in which state.
function Fallen.count(): { [string]: number }
    local out: { [string]: number } = {}
    for _, s in all do
        out[s.state] = (out[s.state] or 0) + 1
    end
    return out
end

return Fallen
end

parts["core/fear"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- How people take it when you are the zombie. Whoever has you or one of yours in sight runs at once, and so do those next
-- to them a moment later. A few freeze on the spot, and a few put up a fight. Those who look the other way notice nothing
-- until somebody near them is bitten or runs.
--
-- In the other modes people run on sight too with "How scared people are" on that, under Victims.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")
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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Hits = require("@/core/joined_screens")("core/hits")
local Look = require("@/core/joined_screens")("ui/look")
local Objects = require("@/core/joined_2")("core/objects")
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

-- Whether clean air comes in here.
function FreshAir.near(x: number, y: number, z: number): boolean
    for _, s in sources do
        if Game.distance(x, y, z, s.x, s.y, s.z) <= s.reach then
            return true
        end
    end
    return false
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
local Events = require("@/core/joined_base")("core/events")
local FreshAir = require("@/core/joined")("core/fresh_air")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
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

Gear.plugs = false -- bites do half the damage, and infect you less
Gear.cleans = nil :: (() -> boolean)? -- set by core/infection: clean air takes some of it out of you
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
    local cleaned = Gear.cleans ~= nil and Gear.cleans()
    return healed or focus or cleaned, if healed or focus or cleaned then "Good as new" else "you are fine as you are"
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
    damage *= require("@/core/joined_tricks")("core/upgrades").leaves("skin")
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
    if Gear.cleans ~= nil then
        Gear.cleans()
    end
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

local Cue = require("@/core/joined_base")("ui/cue")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/joined_base")("core/rules")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")

local ASK_ME, PLAY_ON, END_IT = "Ask me", "Play on", "End it"
local SAYS_AFTER = 1.0 -- seconds after the start
local SAYS_BY = 20.0 -- seconds; Outbreak only knows its goal once somebody has turned
local ASKS_AFTER = 3.0 -- seconds after the win, so that you see it first
local ENDS_AFTER = 4.0

Settings.switch({ tab = "Options", key = "goal_words", label = "Tell me the goal", help = "What you have to do to win, in large letters when a mode starts.", default = true })
Settings.switch({ tab = "Options", key = "rule_words", everyday = true, label = "Tell me the rules", help = "When a mode starts: which shots stop a zombie there, and whether the air does.", default = true })
Settings.choice({ tab = "Options", key = "after_win", label = "After a win", help = "In Rounds, Take Back Leonida and Holdout, and as the zombie, you can keep playing.", default = ASK_ME, options = { ASK_ME, PLAY_ON, END_IT } })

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
    Events.fire("win_choice", "on")
    Notices.say("You have won. Now see how far you get")
    Host.log("goal: playing on")
end

local function take()
    local fn = on_take
    reset()
    Events.fire("win_choice", "end")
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
        Events.fire("win_choice", "asks")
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

-- Which shots stop them in this mode, and whether the air does. Nothing where neither is your business.
function Goal.rules(): string?
    local mode = Outbreak.mode :: any
    if mode == nil or mode.quest ~= nil or mode.name == "Testing" or mode.name == "Play as the zombie" then
        return nil
    end
    local listed = false
    for _, entry in Outbreak.modes do
        listed = listed or entry.name == mode.name
    end
    if not listed then
        return nil
    end
    local Shots = require("@/core/joined_2")("core/shots")
    local guns = if Shots.head_kills() then "Shoot them in the head, or hit them up close" elseif Shots.proof() and not Shots.body_hurts() then "Bullets don't kill them here. Hit them up close" else "Every bullet hurts them here"
    return guns .. ". " .. (if mode.air_rule ~= nil then mode.air_rule elseif Rules.values.air_seconds == math.huge then "The air does nothing to them" else "Fresh air kills them too, after a while")
end

local function tell_rules()
    local text = if cfg.rule_words then Goal.rules() else nil
    if text == nil then
        return
    end
    Notices.say(text)
    local Roles = require("@/core/shared_city")("core/roles")
    if #Roles.others() > 0 then
        Roles.say(nil, text)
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
        tell_rules()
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

parts["core/gore"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- One choice for how bloody it looks: five levels, from next to none to all there is. A level sets the settings below and nothing
-- else, so it changes no difficulty and no mode. Change one of them by hand and it says Custom.
--
-- To call a level something else, change its name here. To let the levels set one more thing, add its key with five values.

local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Settings = require("@/core/joined_base")("core/settings")

local NAMES = { "Rated Cute", "Rated Ouch", "Rated Yikes", "Rated Gross", "Rated WTF" }
local ABOUT = {
    "Cartoony, next to no blood.",
    "Cartoony, a little blood.",
    "Gruesome, a lot of blood. Limbs come off.",
    "Limbs stay on the ground, and bellies tear open.",
    "The bloodiest. Shotguns blow holes.",
}
local VALUES: { { any } } = { -- the second level is what the settings have by themselves
    { "look", "Cartoony", "Cartoony", "Gruesome", "Gruesome", "Gruesome" },
    { "blood", "None", "Normal", "Gory", "Gory", "Gory" }, -- limbs and bellies need Gruesome and Gory
    { "heads_burst", false, true, true, true, true },
    { "limbs", false, false, true, true, true },
    { "limb_most", 2, 2, 2, 2, 4 },
    { "limb_behead", 25, 25, 25, 25, 50 }, -- only with the limbs above
    { "limb_behead_knife", 10, 10, 10, 10, 25 },
    { "limb_stay", false, false, false, true, true },
    { "guts", false, false, false, true, true },
    { "gut_fallen", 15, 15, 15, 15, 50 },
    { "gut_depth", false, false, false, false, true },
    { "hole", false, false, false, false, true }, -- needs the line above
}
local NEEDS_RESTART = "gut_depth" -- counts from the next start of the game
local CUSTOM = "Custom"
local MOST_WORDS = 400

local Gore = {}

local items: { { item: Settings.Item, values: { any } } } = {}
local mine: { any }? = nil -- what you had set by hand, to go back to
local applying = false
local deep_at_start = false

Settings.choice({ tab = "Play", key = "gore", label = "Rated by the GTO", help = "The look, not how hard it is.", default = NAMES[2], options = { CUSTOM, table.unpack(NAMES) } })
Settings.info({ tab = "Play", key = "gore_has", label = "It means", text = function(): string
    local at = table.find(NAMES, Settings.values.gore)
    return if at ~= nil then ABOUT[at] else "As you have set it yourself."
end })

-- The level that all of these settings are at now.
local function level_now(): string
    for level, name in NAMES do
        local same = true
        for _, one in items do
            same = same and Settings.picked(one.item.key) == one.values[level]
        end
        if same then
            return name
        end
    end
    return CUSTOM
end

local function use(values: { any })
    applying = true
    for i, one in items do
        if values[i] ~= nil and Settings.fits(one.item, values[i]) and Settings.picked(one.item.key) ~= values[i] then
            Settings.set(one.item.key, values[i])
        end
    end
    applying = false
end

local function picked(): { any }
    local values = {}
    for i, one in items do
        values[i] = Settings.picked(one.item.key)
    end
    return values
end

-- "look=Base;limbs=false", by key, so that a later version may cover more.
local function remember()
    mine = picked()
    local parts = {}
    for i, one in items do
        table.insert(parts, one.item.key .. "=" .. tostring((mine :: { any })[i]))
    end
    Host.save("gore_mine", table.concat(parts, ";"))
end

local function recall(text: any)
    if type(text) ~= "string" or #text > MOST_WORDS then
        return
    end
    local found: { [string]: string } = {}
    for key, value in string.gmatch(text, "([%w_]+)=([^;]*)") do
        found[key] = value
    end
    local values: { any } = {}
    for i, one in items do
        local word: any = found[one.item.key]
        if one.item.kind == "number" then
            word = tonumber(word)
        elseif one.item.kind == "switch" then
            word = if word == "true" then true elseif word == "false" then false else nil
        end
        values[i] = if Settings.fits(one.item, word) then word else Settings.picked(one.item.key)
    end
    mine = values
end

local shown = CUSTOM

local function show(name: string)
    shown = name
    if Settings.picked("gore") ~= name then
        applying = true
        Settings.set("gore", name)
        applying = false
    end
end

local function pick(name: string)
    if applying or name == shown then
        return
    end
    if shown == CUSTOM then
        remember()
    end
    local level = table.find(NAMES, name)
    if level == nil then
        if mine ~= nil then
            use(mine)
        end
        shown = CUSTOM
        return
    end
    local values = {}
    for i, one in items do
        values[i] = one.values[level]
    end
    shown = name
    use(values)
    Host.log("rated by the GTO: " .. name)
    if Settings.picked(NEEDS_RESTART) == true and not deep_at_start then
        Notices.say("Wounds go into the body after you restart the game")
    end
end

-- From 1 to 5 and its last word, such as "Yikes", or nil when it is set by hand.
function Gore.level(): (number?, string)
    local name: string = Settings.values.gore
    return table.find(NAMES, name), (string.gsub(name, "^%a+ ", ""))
end

-- Call once, after everything has registered its settings.
function Gore.build()
    for _, line in VALUES do
        local item = Settings.item(line[1])
        if item == nil then
            Host.problem("gore.luau has '" .. tostring(line[1]) .. "', which is not a setting")
        else
            table.insert(items, { item = item, values = { line[2], line[3], line[4], line[5], line[6] } })
        end
    end
    deep_at_start = Settings.picked(NEEDS_RESTART) == true
    recall(Host.load("gore_mine"))
    for _, one in items do
        Settings.on_change(one.item.key, function()
            if not applying then
                show(level_now())
            end
        end)
    end
    -- An update can add to a level, and whoever picked it gets that too. Everybody else keeps what they have.
    local level = table.find(NAMES, Settings.picked("gore"))
    if level ~= nil and Host.load("gore") == NAMES[level] and level_now() ~= NAMES[level] then
        local values = {}
        for i, one in items do
            values[i] = one.values[level]
        end
        use(values)
    end
    shown = Settings.picked("gore")
    show(level_now())
    Settings.on_change("gore", pick)
end

return Gore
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
local Game = require("@/core/joined_base")("core/game")
local Notices = require("@/core/joined_base")("ui/notices")

local REMIND_EVERY = 8.0
local HEIGHT = 6.0 -- metres up or down that still count as there

type Hold = { x: number, y: number, z: number, reach: number, seconds: number, done: number, at: number, remind_at: number }

local Hold = {}

function Hold.new(x: number, y: number, z: number, reach: number, seconds: number): Hold
    return { x = x, y = y, z = z, reach = reach, seconds = seconds, done = 0, at = Game.now, remind_at = Game.now + REMIND_EVERY }
end

-- Call a few times a second. True once it is finished.
-- `also`: a friend is there, which will do as well.
function Hold.tick(h: Hold, player: string, also: boolean?): boolean
    local step = Game.now - h.at
    h.at = Game.now
    local x, y, z = Game.position(player)
    local here = also == true or x ~= nil and Game.distance(x, y, 0, h.x, h.y, 0) <= h.reach and math.abs(z - h.z) <= HEIGHT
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

parts["core/car_looks"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What a vehicle has on it, as numbers that can be sent to a friend's game, and putting it on another one of the same model.
-- In this game paint, livery, wheels, wings and bumpers are all parts that sit in slots, one in each. A model has a kit, and
-- the kit names the parts that fit. The slots that aren't in the kit, such as those of the paint, are asked for by name.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")

local CURRENT, SLOT = "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "VEHICLE::_GET_VEHICLE_MOD_ITEM_SLOT"
local ADD = "VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE"
local KIT, GROUPS = "VISE::_GET_VEHICLE_MOD_KIT_HASH", "VISE::_GET_VEHICLE_MOD_KIT_GROUP_COUNT"
local ITEMS, ITEM = "VISE::_GET_VEHICLE_MOD_KIT_ITEM_COUNT", "VISE::_GET_VEHICLE_MOD_KIT_ITEM_HASH"
local PAINT_1, PAINT_2, PAINT_3, PAINT, LIVERY = 0xFDB508CB, 0x96853611, 0x5A3D8325, 0x32A87BF6, 0x18067725
local FEW = { PAINT_1, PAINT_2, LIVERY }
local ALWAYS = { PAINT_1, PAINT_2, PAINT_3, PAINT, LIVERY }
local MOST_ASKED = 1500 -- parts of one kit, so that an odd one can't hold the game up

local Looks = { MOST = 160, on = false } -- so many parts fit in one message, see Looks.pack
local looks_told, way_told = 0, false

local can: boolean? = nil
function Looks.can(): boolean
    if can == nil then
        can = Host.has_native(CURRENT) and Host.has_native(SLOT) and Host.has_native(ADD)
        Host.log("coop: the parts and the paint of vehicles can" .. (if can then "" else "not") .. " be shared")
    end
    return can == true
end

-- For the checks.
function Looks.forget()
    can = nil
    looks_told, way_told = 0, false
    Looks.lost()
    Looks.told = {}
    Looks.lost()
end

-- Is it all there yet? ------------------------------------------------------------------------------
-- A vehicle that has just been made, or is far off, can be without its list of parts. The game doesn't look first: it takes a
-- lock, trips over what is missing, and the lock stays taken. Everything stands still then, and after 30 seconds the game
-- closes itself. So we look in its memory whether the list is there before we ask or change anything. That takes no lock and
-- can't trip. Where memory looks different, such as in another version of the game, parts and paint are left alone.
--
-- Where to look, and the sum that finds a handle, are from LuzLink (plugin/safe_ecs.h), under these terms:
--   MIT License. Copyright (c) 2026 acuteflower (LuzLink)
--   Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation
--   files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy,
--   modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the
--   Software is furnished to do so, subject to the following conditions: The above copyright notice and this permission notice
--   shall be included in all copies or substantial portions of the Software.
--   THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE
--   WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
--   COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
--   OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
local TWO_32 = 4294967296
local THINGS, VEHICLES, INDEX, POOLS = 0x7445E40, 0xABBDFE4, 0xABBDFF0, 0xABBE000
local GROUP, SLOTS = 0x190, 16
local HAS_PARTS, HAS_DIRT = 0x1E, 0x16

-- Whole numbers of 64 bits, as a high and a low half.
local function times(ah: number, al: number, bh: number, bl: number): (number, number)
    local function low(a: number, b: number): number
        return ((a // 65536 * (b % 65536) + a % 65536 * (b // 65536)) % 65536 * 65536 + a % 65536 * (b % 65536)) % TWO_32
    end
    local a1, a0, b1, b0 = al // 65536, al % 65536, bl // 65536, bl % 65536
    local first = a0 * b0
    local middle = a1 * b0 + a0 * b1 + first // 65536
    return (a1 * b1 + middle // 65536 + low(ah, bl) + low(al, bh)) % TWO_32, middle % 65536 * 65536 + first % 65536
end
local function plus(ah: number, al: number, bh: number, bl: number): (number, number)
    local l = al + bl
    return (ah + bh + l // TWO_32) % TWO_32, l % TWO_32
end
local function rolled(h: number, l: number, by: number): (number, number) -- to the right, by 33 to 63
    h, l, by = l, h, by - 32
    local p = 2 ^ by
    return h // p + l % p * (TWO_32 / p), l // p + h % p * (TWO_32 / p)
end
local function stirred(h: number, l: number): (number, number)
    l = bit32.bxor(l, h // 2)
    h, l = times(h, l, 0xFF51AFD7, 0xED558CCD)
    l = bit32.bxor(l, h // 2)
    h, l = times(h, l, 0xC4CEB9FE, 0x1A85EC53)
    return h, bit32.bxor(l, h // 2)
end

-- The lower half of the sum over a handle.
function Looks.sum(handle: string): number
    local b = buffer.fromstring(handle)
    local ah, al = times(buffer.readu32(b, 4), buffer.readu32(b, 0), 0x87C37B91, 0x114253D5)
    ah, al = rolled(ah, al, 33)
    local bh, bl = times(buffer.readu32(b, 12), buffer.readu32(b, 8), 0x4CF5AD43, 0x2745937F)
    bh, bl = bl * 2 % TWO_32 + bh // 2147483648, bh * 2 % TWO_32 + bl // 2147483648 -- by 31
    ah, al = times(ah, al, 0x4CF5AD43, 0x2745937F)
    ah, al = rolled(ah, al, 37)
    local five_h, five_l = times(ah, al, 0, 5)
    ah, al = plus(five_h, five_l, 0, 0x52DCE729)
    al = bit32.bxor(al, 16)
    bh, bl = times(bh, bl, 0x87C37B91, 0x114253D5)
    bh, bl = rolled(bh, bl, 33)
    bh, bl = plus(bh, bl, five_h, five_l)
    bh, bl = plus(bh, bl, 0, 0x52DCE729)
    bh, bl = times(bh, bl, 0, 5)
    bh, bl = plus(bh, bl, 0, 0x38495AB5)
    bl = bit32.bxor(bl, 16)
    ah, al = plus(ah, al, bh, bl)
    bh, bl = plus(bh, bl, ah, al)
    local _, one = stirred(ah, al)
    local _, two = stirred(bh, bl)
    return (one + two) % TWO_32
end

local image: number? = nil
-- Every look goes through here, so that the log says when one is slow, and by which way.
local function look_at(at: number, size: number): buffer?
    local began = Host.seconds() or 0
    local b = Host.peek(at, size)
    local ms = ((Host.seconds() or 0) - began) * 1000
    if Host.peeks ~= nil and not way_told then
        way_told = true
        Host.log("coop: the game's memory is looked at " .. (if Host.peeks then "by our plugin" else "by VISE, the plugin didn't answer at once"))
    end
    if ms > 5 and looks_told < 6 then
        looks_told += 1
        Host.log(string.format("coop: a look at the game's memory took %.1f ms, %d bytes %s", ms, size, if image ~= nil and at >= image and at < image + 0x10000000 then "of the game's own image" else "elsewhere"))
    end
    return b
end
local function u32(at: number): number?
    local b = look_at(at, 4)
    return if b ~= nil then buffer.readu32(b, 0) else nil
end
local function pointer(at: number): number?
    local b = look_at(at, 8)
    local to = if b ~= nil then buffer.readu32(b, 4) * TWO_32 + buffer.readu32(b, 0) else 0
    return if to > 0x10000 and to < 2 ^ 47 then to else nil
end

-- Looking into the game's own image is slow: all five numbers from there took 60 to 120 ms together. So they are kept, and
-- only looked at again when one isn't found with them.
type Places = { groups: number?, first: number?, wide: number?, index: number?, pools: number?, at: number }
local places: Places? = nil
local PLACES_AGAIN = 1.0 -- seconds
local slow_told = 0
local function look_up(): Places
    local began = Host.seconds() or 0
    local base = image :: number
    local new = {
        groups = u32(base + THINGS), first = pointer(base + THINGS + 8), wide = u32(base + VEHICLES), index = pointer(base + INDEX), pools = pointer(base + POOLS),
        at = Game.now,
    }
    places = new
    local ms = ((Host.seconds() or 0) - began) * 1000
    if slow_told < 6 then
        slow_told += 1
        Host.log(string.format("coop: looked up where vehicles are kept, %.1f ms", ms))
    end
    return new
end

type Panes = { wide: number?, slot: number, index: number?, pools: number? }
local panes: { [number]: Panes } = {} -- of the windows: the same for all vehicles of a sort, and slow to look up
local known_at: { [string]: number }, known_many = {}, 0 -- where the address of each is, of those that were found
-- Where the game keeps the address of this one.
local function find_thing(handle: string, from: Places): number?
    local groups, first = from.groups, from.first
    if groups == nil or first == nil or groups == 0 or groups > 65536 or bit32.band(groups, groups - 1) ~= 0 then
        return nil
    end
    local sum = Looks.sum(handle)
    local mark, group = sum % 128, sum // 128 % groups
    for _ = 1, math.min(groups, 64) do
        local b = look_at(first + group * GROUP, GROUP)
        if b == nil then
            return nil
        end
        local ends = false
        for i = 0, SLOTS - 1 do
            local c = buffer.readu8(b, i)
            if c == mark and buffer.readstring(b, 16 + i * 24, 16) == handle then
                local node = buffer.readu32(b, 36 + i * 24) * TWO_32 + buffer.readu32(b, 32 + i * 24)
                return if node > 0x10000 and node < 2 ^ 47 then node + 0x18 else nil
            end
            ends = ends or c == 0x80
        end
        if ends then
            return nil
        end
        group = (group + 1) % groups
    end
    return nil
end
local function thing_at(handle: string): number?
    local at = known_at[handle]
    if at ~= nil then
        return pointer(at)
    end
    at = find_thing(handle, places or look_up())
    if at == nil and Game.now - (places :: Places).at >= PLACES_AGAIN then
        at = find_thing(handle, look_up())
    end
    if at ~= nil then
        if known_many >= 200 then
            table.clear(known_at)
            known_many = 0
        end
        known_at[handle] = at
        known_many += 1
    end
    return if at ~= nil then pointer(at) else nil
end

local function good(number: any): boolean
    return type(number) == "number" and number > 0 and number < 0xFFFFFFFF
end

function Looks.lost() -- nothing that was found counts any more
    places, known_many = nil, 0
    table.clear(known_at)
    table.clear(panes)
end

local why: string? = nil
local list_at: number? = nil -- where the parts of the last one that was asked about are
local function has(vehicle: string): boolean
    list_at = nil
    if image == nil or image == 0 then
        image = tonumber(if Host.has_native("VISE::_GAME_IMAGE_BASE") then Game.call("VISE::_GAME_IMAGE_BASE", "->u64") or 0 else 0) or 0
    end
    why = "no address of the game"
    if (image :: number) <= 0 or #vehicle ~= 16 then
        return false
    end
    why = "not found by its handle"
    local thing = thing_at(vehicle)
    local number = if thing ~= nil then u32(thing + 0x9C) else nil
    if number == nil then
        return false
    end
    why = "not a vehicle there"
    local from = places or look_up()
    if (from.wide == nil or from.index == nil or from.pools == nil) and Game.now - from.at >= PLACES_AGAIN then
        from = look_up()
    end
    local wide, index, pools = from.wide, from.index, from.pools
    if bit32.band(number, 0x3E0000) ~= 0x40000 or wide == nil or index == nil or pools == nil or wide <= HAS_PARTS or wide > 512 then
        return false
    end
    why = "its parts aren't there yet"
    for _, what in { HAS_PARTS, HAS_DIRT } do
        local at = look_at(index + (bit32.band(number, 0x1FFFF) * wide + what) * 2, 2)
        if at == nil or buffer.readu16(at, 0) == 0xFFFF or pointer(pools + what * 16) == nil then
            return false
        end
        if what == HAS_PARTS then
            local first, size = pointer(pools + what * 16), u32(pools + what * 16 + 8)
            list_at = if first ~= nil and size ~= nil and size >= 0x310 and size < 0x20000 then first + buffer.readu16(at, 0) * size else nil
        end
    end
    why = nil
    return true
end

-- All parts that are on it, wheels and wings too, from the game's memory. This only looks, so it is safe at any time.
local function on_it(vehicle: string): { number }?
    if not has(vehicle) or list_at == nil then
        return nil
    end
    local count, first = u32(list_at + 0x304), pointer(list_at + 0x308)
    if count == nil or first == nil or count == 0 or count > 256 then
        return nil
    end
    local all = look_at(first, count * 8)
    local items = {}
    for i = 0, if all ~= nil then count - 1 else -1 do
        local at = buffer.readu32(all, i * 8 + 4) * TWO_32 + buffer.readu32(all, i * 8)
        local item = if at > 0x10000 and at < 2 ^ 47 then u32(at + 0x20) else nil
        if good(item) and table.find(items, item) == nil then
            table.insert(items, item :: number)
        end
    end
    return items
end

function Looks.whole(vehicle: string): boolean -- all of it has come in, whatever the settings say
    return has(vehicle)
end

Looks.told = {} :: { [string]: boolean }
-- Whether its parts, paint and dirt can be asked for and changed right now. Ask each time, in the same frame.
function Looks.ready(vehicle: string): boolean
    if not Looks.on or not Looks.can() then
        return false
    end
    local yes = has(vehicle)
    local word = why or "yes"
    if not Looks.told[word] then
        Looks.told[word] = true
        Host.log("coop: can a vehicle's parts be touched: " .. word)
    end
    return yes
end

-- Whether the game can be asked about its windows, or break one, without tripping. As LuzLink's canQueryVehicleWindow does it.
local PANES, A_PANE, HAS_PANES = 0xABBF3B0, 0x238, 0x61
function Looks.glass(vehicle: string): boolean
    local thing = if has(vehicle) then thing_at(vehicle) else nil
    local number = if thing ~= nil then u32(thing + 0x9C) else nil
    if number == nil then
        return false
    end
    local sort = bit32.band(number // 0x20000, 31)
    local p = panes[sort]
    if p == nil then
        local at = (image :: number) + PANES + sort * A_PANE
        local slot = look_at(at + HAS_PANES, 1)
        p = { wide = u32(at + 0x14), slot = if slot ~= nil then buffer.readu8(slot, 0) else 255, index = pointer(at + 0x20), pools = pointer(at + 0x30) }
        panes[sort] = p
    end
    if p.slot == 255 or p.wide == nil or p.wide <= p.slot or p.wide > 512 or p.index == nil or p.pools == nil then
        panes[sort] = nil
        return false
    end
    local at = look_at((p.index :: number) + (bit32.band(number, 0x1FFFF) * (p.wide :: number) + p.slot) * 2, 2)
    local first, size = pointer((p.pools :: number) + p.slot * 16), u32((p.pools :: number) + p.slot * 16 + 8)
    if at == nil or buffer.readu16(at, 0) == 0xFFFF or first == nil or size == nil or size < 0x20 or size > 0x20000 then
        return false
    end
    local mine_at = first + buffer.readu16(at, 0) * size
    return pointer(mine_at + 8) ~= nil and pointer(mine_at + 0x18) ~= nil
end

local function fitted(vehicle: string, slot: number): number?
    local item = Game.call(CURRENT, "h,u32->u32", vehicle, slot)
    return if good(item) then item else nil
end

local function slot_of(item: number): number?
    local slot = Game.call(SLOT, "u32->u32", item)
    return if good(slot) then slot else nil
end

local kits: { [number]: { number } } = {}
local function slots_of(vehicle: string): { number }
    local kit = if Host.has_native(KIT) and Host.has_native(GROUPS) and Host.has_native(ITEMS) and Host.has_native(ITEM) then Game.call(KIT, "h->u32", vehicle) else nil
    if not good(kit) then
        return ALWAYS
    end
    local slots = kits[kit]
    if slots ~= nil then
        return slots
    end
    slots = {}
    local known, asked, parts_seen = {}, 0, 0
    local groups = Game.call(GROUPS, "u32->i32", kit)
    for group = 0, (if type(groups) == "number" then math.min(groups, 200) else 0) - 1 do
        local count = Game.call(ITEMS, "u32,i32->i32", kit, group)
        for i = 0, (if type(count) == "number" then count else 0) - 1 do
            asked += 1
            if asked > MOST_ASKED then
                break
            end
            local item = Game.call(ITEM, "u32,i32,i32->u32", kit, group, i)
            local slot = if good(item) then slot_of(item) else nil
            if slot ~= nil then
                parts_seen += 1
                if not known[slot] then
                    known[slot] = true
                    table.insert(slots, slot)
                end
            end
        end
    end
    for _, slot in ALWAYS do -- the paint last, on what is there by then
        local at = table.find(slots, slot)
        if at ~= nil then
            table.remove(slots, at)
        end
        table.insert(slots, slot)
    end
    kits[kit] = slots
    Host.log(string.format("coop: vehicle kit 0x%08X has %d parts in %d groups, for %d slots", kit, parts_seen, if type(groups) == "number" then groups else 0, #slots))
    return slots
end

-- All that is on it.
function Looks.read(vehicle: string): { number }
    local items = on_it(vehicle) or {}
    if #items == 0 and Looks.ready(vehicle) then
        for _, slot in slots_of(vehicle) do
            local item = fitted(vehicle, slot)
            if item ~= nil and table.find(items, item) == nil then
                table.insert(items, item)
            end
        end
    end
    for i = #items, 1, -1 do -- too many: the paint and the livery matter most
        if #items <= Looks.MOST then
            break
        elseif table.find(ALWAYS, slot_of(items[i]) or 0) == nil then
            table.remove(items, i)
        end
    end
    return items
end

-- Only the paint and the livery, for traffic. 0 is none.
function Looks.few(vehicle: string): { number }
    local items = {}
    local ready = Looks.ready(vehicle)
    for i, slot in FEW do
        items[i] = if ready then fitted(vehicle, slot) or 0 else 0
    end
    return items
end

-- Puts these on it. Nothing else is taken off. Returns how many are as they should be, and how many are not.
function Looks.wear(vehicle: string, items: { number }): (number, number)
    local right, wrong = 0, 0
    if not Looks.ready(vehicle) then
        return 0, #items
    end
    for _, item in items do
        local slot = if good(item) then slot_of(item) else nil
        if slot ~= nil then
            if fitted(vehicle, slot) == item then
                right += 1
            else
                wrong += 1
                Host.step(string.format("step: put on %x", item))
                Game.call(ADD, "h,u32->", vehicle, item)
            end
        elseif good(item) then
            wrong += 1 -- this game doesn't know it
        end
    end
    return right, wrong
end

-- Which set of the maker's it is, for the log.
function Looks.set_of(vehicle: string): string
    if not has(vehicle) or list_at == nil then
        return "?"
    end
    return string.format("%x %x", u32(list_at + 0x2E0) or 0, u32(list_at + 0x2E4) or 0)
end

-- Makes a vehicle look like the one that is told of: `drives` is its model, its dirt and its parts. `r` remembers how far it is.
-- The game loads each part before it puts it on, and takes off what sat there itself. So all are asked for at once, a few in
-- each go, and looked at again after a while: one part can push out another.
local WAIT, LONGEST = 1.0, 30.0 -- seconds: after it has come in, to wait for its parts
local IN_ONE_GO, NEXT_GO, LOOKS_AFTER, ROUNDS = 4, 0.1, 3.0, 3
-- One vehicle at a time: a friend's game stopped while two of them were getting parts by turns.
local TURN = 0.4 -- seconds without a new part, and it is the next one's turn
local turn, turn_till = nil :: any, 0.0
local function my_turn(r: any): boolean
    if turn ~= nil and turn ~= r and Game.now < turn_till and Game.now > turn_till - TURN - 1 then
        r.next_dress = Game.now + 0.1 + 0.1 * math.random()
        return false
    end
    turn, turn_till = r, Game.now + TURN
    return true
end
local function put_some(r: any, vehicle: string, name: string)
    if not my_turn(r) then
        return
    end
    local left, began = r.left, Host.seconds() or 0
    local now = table.move(left, 1, math.min(#left, IN_ONE_GO), 1, {})
    Host.step(string.format("step: put %s on %s", Looks.write(now, " "), name))
    for _, item in now do
        r.tried[item] = true
        Game.call(ADD, "h,u32->", vehicle, item)
    end
    r.left = if #left > #now then table.move(left, #now + 1, #left, 1, {}) else nil
    r.asked, r.next_dress = true, Game.now + NEXT_GO
    r.ms += ((Host.seconds() or 0) - began) * 1000
end
function Looks.dress(r: any, vehicle: string, drives: string, name: string)
    if r.words ~= drives then
        r.left, r.ms = nil, 0.0
        r.words, r.tried, r.dress, r.asked, r.next_dress, r.gives_up = drives, {}, 1, false, math.max(r.next_dress, Game.now + (if r.words == "" then WAIT else 0)), Game.now + LONGEST
    end
    if r.dress <= 0 or Game.now < r.next_dress then
        return
    end
    if not Looks.ready(vehicle) then
        r.next_dress = Game.now + 1
        if Game.now > r.gives_up then
            r.dress = 0
            Host.log(string.format("coop: %s stays as it is", name))
        end
        return
    end
    if r.left ~= nil then -- the rest of what was missing. It isn't looked at again in between, that is the slow part
        put_some(r, vehicle, name)
        return
    end
    local items = Looks.parse(table.concat(string.split(drives, " "), " ", 3))
    local began = Host.seconds() or 0
    local on = on_it(vehicle)
    local right, missing, now, unknown = 0, {}, {}, 0 -- now: those that weren't tried in this round
    for _, item in items do
        local slot = if on ~= nil and table.find(on, item) ~= nil then nil else slot_of(item)
        if on ~= nil and table.find(on, item) ~= nil or slot ~= nil and on == nil and fitted(vehicle, slot) == item then
            right += 1
        elseif slot == nil then
            unknown += 1
        else
            table.insert(missing, item)
            if not r.tried[item] then
                table.insert(now, item)
            end
        end
    end
    r.ms += ((Host.seconds() or 0) - began) * 1000
    if #now > 0 then
        r.left = now
        put_some(r, vehicle, name)
        return
    elseif r.asked then
        r.asked, r.next_dress = false, Game.now + LOOKS_AFTER
        return
    elseif #missing > 0 and r.dress < ROUNDS then
        r.dress += 1
        r.tried = {}
        return
    end
    r.dress = 0
    local too = {}
    for _, item in on or {} do
        if table.find(items, item) == nil then
            table.insert(too, item)
        end
    end
    Host.log(string.format("coop: %s has %d of %d parts %d unknown here, set %s, took %.0f ms; without: %s; also has: %s", name, right, #items, unknown, Looks.set_of(vehicle), r.ms, string.sub(Looks.write(missing, " "), 1, 200), string.sub(Looks.write(too, " "), 1, 200)))
end

function Looks.write(items: { number }, between: string): string
    local words = {}
    for i, item in items do
        words[i] = string.format("%x", item)
    end
    return table.concat(words, between)
end

-- Shorter: a star, and then five signs for each part, without anything in between. Tuned cars have more than a hundred parts.
local SIGNS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz!#$&()*+,-./:;<=>?@[]^_"
function Looks.pack(items: { number }): string
    local signs = { "*" }
    for _, item in items do
        for i = 4, 0, -1 do
            local at = item // 85 ^ i % 85 + 1
            table.insert(signs, string.sub(SIGNS, at, at))
        end
    end
    return table.concat(signs)
end

function Looks.parse(text: string?): { number }
    local items = {}
    if text ~= nil and string.sub(text, 1, 1) == "*" then
        for five in string.gmatch(string.sub(text, 2), ".....") do
            local item = 0
            for i = 1, 5 do
                item = item * 85 + (string.find(SIGNS, string.sub(five, i, i), 1, true) or 1) - 1
            end
            if good(item) and #items < Looks.MOST then
                table.insert(items, item)
            end
        end
        return items
    end
    for word in string.gmatch(text or "", "%x+") do
        if #word <= 8 and #items < Looks.MOST then
            table.insert(items, tonumber(word, 16) :: number)
        end
    end
    return items
end

-- What you drive, for the others.
local mine, next_mine = "", 0.0 -- what you drive
function Looks.say(vehicle: string?, channel: number)
    local Coop = require("@/core/joined_extras_2")("core/coop")
    if vehicle == nil then
        mine = ""
        return
    elseif vehicle == mine and Game.now < next_mine then
        return
    end
    local new = vehicle ~= mine
    mine, next_mine = vehicle, Game.now + 5
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", vehicle)
    if type(model) ~= "string" or string.find(model, "^0[xX]%x+$") == nil then
        Coop.share(channel, "none")
        return
    end
    local items = Looks.read(vehicle)
    local dirt = if Looks.ready(vehicle) then Game.call("VEHICLE::GET_VEHICLE_DIRT_LEVEL", "h->f32", vehicle) else nil
    if new then
        Host.log(string.format("coop: you drive %s with %d parts, set %s", model, #items, Looks.set_of(vehicle)))
    end
    Coop.share(channel, string.format("%s %.1f %s", model, if type(dirt) == "number" then dirt else -1, Looks.pack(items)))
end

return Looks
end

parts["core/whole_cars"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- All parts of the host's vehicles in the shared city, such as your own one that is parked there. The list of the city only has
-- their paint. So a friend's game asks for the rest, once it has a copy: "zlook <id>", and hears "zlook <id> <model> 0 <parts>".

local City = require("@/core/shared_city")("core/shared_city")
local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Looks = require("@/core/joined")("core/car_looks")

local ASKS_EVERY, AGAIN, TRIES = 0.25, 6.0, 4 -- seconds; seconds; times

local Whole = {}
local asked: { [number]: { vehicle: string, tries: number, at: number, words: string?, r: any, model: string } } = {}
local next_ask = 0.0

Coop.on("event", function(slot: number, text: string)
    local id_text, words = string.match(text, "^zlook (%d+) ?(.*)$")
    local id = tonumber(id_text)
    if id == nil or not City.on or not Looks.on then
        return
    elseif Coop.state == "hosting" then
        local handle = City.handle_of(id)
        local model = if handle ~= nil and Game.exists(handle) then Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", handle) else nil
        local items = if type(model) == "string" then Looks.read(handle :: string) else {}
        if #items > 0 then
            Coop.tell(slot, string.format("zlook %d %s 0 %s", id, model, Looks.pack(items)))
        end
    elseif Coop.state == "guest" and slot == 0 and asked[id] ~= nil and string.match(words :: string, "^(%S+) 0 [%x*]") == asked[id].model then
        asked[id].words = words
    end
end)
Events.on("tick", function()
    if Coop.state ~= "guest" or not City.on or not Looks.on then
        if next(asked) ~= nil then
            table.clear(asked)
        end
        return
    end
    for id, a in table.clone(asked) do
        local copy = City.copies[id]
        if not Game.exists(a.vehicle) or a.words == nil and (copy == nil or copy.vehicle ~= a.vehicle) or a.words ~= nil and a.r.dress == 0 and a.r.words ~= "" and copy == nil then
            asked[id] = nil
        elseif a.words ~= nil then -- also when you have taken it by now
            Looks.dress(a.r, a.vehicle, a.words, "vehicle " .. id)
        end
    end
    if Game.now < next_ask then
        return
    end
    next_ask = Game.now + ASKS_EVERY
    for id, copy in City.copies do
        local a = asked[id]
        if copy.car and copy.vehicle ~= nil and (a == nil or a.vehicle ~= copy.vehicle or a.words == nil and a.tries < TRIES and Game.now > a.at) then
            if a == nil or a.vehicle ~= copy.vehicle then
                a = { vehicle = copy.vehicle :: string, tries = 0, at = 0, words = nil, model = copy.model, r = { words = "", dress = 0, next_dress = 0.0 } }
                asked[id] = a
            end
            a.tries += 1
            a.at = Game.now + AGAIN
            Coop.tell(0, "zlook " .. id)
            return
        end
    end
end)

return Whole
end

parts["core/same_end"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A co-op game ends for everybody together: the host tells how it went, "zend <title>|<line>|<name>=<number>|...", and the
-- friends get the same card, wherever they are. Their own best scores stay as they are.

local City = require("@/core/shared_city")("core/shared_city")
local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Score = require("@/core/joined_2")("core/score")
local Tally = require("@/core/joined_extras_2")("core/tally")

local ROWS, LONGEST = 8, 80
local SURE_FOR = 6.0 -- seconds in which a second press leaves the host's game
local OTHERS = { ["They got you"] = "They got the host", ["You ended it yourself"] = "The host ended it", ["You got every single one of them"] = "Every single one of them is down" }

local function clean(text: any): string
    local word = string.sub(string.gsub(tostring(text), "[^%w %.,:%-%+%%/!%(%)]", ""), 1, LONGEST)
    return word
end

Events.on("result", function(result)
    if Coop.state ~= "hosting" or not City.on or next(Coop.friends) == nil then
        return
    end
    local words = { clean(OTHERS[result.title] or result.title), clean(OTHERS[result.line] or result.line) }
    for i = 1, math.min(#result.stats, ROWS) do
        table.insert(words, clean(if Score.team and result.stats[i][1] == "Your kills" then "Kills together" else result.stats[i][1]) .. "=" .. clean(result.stats[i][2]))
    end
    Host.log("coop: the end is told to everybody: " .. words[1])
    Coop.tell(nil, "zend " .. table.concat(words, "|"))
end)

Coop.on("event", function(slot: number, text: string)
    if slot ~= 0 or Coop.state ~= "guest" or string.sub(text, 1, 5) ~= "zend " then
        return
    end
    local words = string.split(string.sub(text, 6), "|")
    if #words < 2 or #words > ROWS + 2 then
        return
    end
    local title, line = clean(words[1]), clean(words[2])
    Host.log("coop: the host's game is over: " .. title .. ", " .. line)
    if Outbreak.phase ~= "off" and not City.runs() then
        Notices.say("The host's game is over: " .. title)
        return -- in a game of your own
    end
    local stats = {}
    for i = 3, #words do
        local name, value = string.match(words[i], "^([^=]+)=([^=]*)$")
        if name == "Your kills" then
            table.insert(stats, { "Your kills", Tally.yours() or Score.kills })
            name = "The host's kills"
        end
        if name ~= nil and #stats < ROWS then
            table.insert(stats, { name, value })
        end
    end
    Outbreak.finish("The host's outbreak is over", true)
    Events.fire("show_card", { title = title, line = line, stats = stats, best = "co-op, the same end for everybody", best_label = "" })
end)

-- Home on a friend's PC: only the second press leaves the host's game.
local asked_at, watches = -math.huge, false
Events.on("started", function()
    if watches or not City.runs() then
        return
    end
    watches = true
    local before = Outbreak.waits
    function Outbreak.waits(name: string?): boolean
        if name == nil and City.runs() and City.host_plays and Game.now - asked_at > SURE_FOR then
            asked_at = Game.now
            Notices.say("The host's game is still on, and it ends for everybody together. Press again to leave it")
            return true
        end
        return before ~= nil and before(name) or false
    end
end)

return true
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
