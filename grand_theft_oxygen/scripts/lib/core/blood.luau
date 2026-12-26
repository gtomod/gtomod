-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Blood, or goo, when you shoot or hit a zombie. The player picks how much on the Play page.
--
-- What is red comes from the game alone: its own spray when a bullet really goes in (core/shield.luau), particles
-- (core/spurts.luau), marks on the body and pools on the ground. What we draw ourselves looks laid over the picture, so
-- only Cartoony has that, as goo.
-- Every pool stays and costs the game something to draw, so there is a limit to how many come in a
-- minute and how close together. "Show the blood" and "Show its parts" on the Testing page show what there is.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Heads = require("@/core/heads")
local Hits = require("@/core/hits")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Spurts = require("@/core/joined_2")("core/spurts")
local Zombies = require("@/core/zombies")

local NONE, CARTOONY, NORMAL, REALISTIC, GORY = "None", "Cartoony", "Normal", "Realistic", "Gory"

export type Level = {
    spray: boolean, -- whether the game's particle may come on top, see core/spurts.luau
    trail: number, -- seconds after a hit in which it leaves spots where it goes
    marks: { number }, -- how strong the game's marks on the body are after each hit; the last one stays
    wound: number, -- how much it goes on bleeding, 0 to 1
    pool: number, -- how big a pool is under one that dies, in metres; 0 for none
    spots: number, -- smaller ones around it, and under it with every hit
    pools_a_minute: number,
}

-- Which hashes the game answers to is known from other mods for this version of it. Names from older games do nothing.
local FACE, BODY = 0x34299488, 0xD7D636E5
local MORE = 0x2222B503 -- on top of those, from the third hit on
local WOUND_KIND = 0x5226

local LEVELS: { [string]: Level } = {
    [CARTOONY] = { spray = false, trail = 0, marks = {}, wound = 0, pool = 0, spots = 0, pools_a_minute = 0 },
    [NORMAL] = { spray = false, trail = 0, marks = { 0.25, 0.4 }, wound = 0, pool = 0.25, spots = 0, pools_a_minute = 8 },
    [REALISTIC] = { spray = true, trail = 6, marks = { 0.4, 0.6, 0.8 }, wound = 0.6, pool = 0.5, spots = 1, pools_a_minute = 16 },
    [GORY] = { spray = true, trail = 15, marks = { 0.6, 0.75, 0.9, 1.0 }, wound = 1.0, pool = 0.7, spots = 4, pools_a_minute = 40 },
}
local DROPS, DROP_SIZE, DROP_FAST, SPLASH = 6, 0.11, 3.2, 0.6 -- of the goo: how many, metres, metres a second, metres
local GOO = { { 104, 214, 62 }, { 176, 92, 232 }, { 255, 126, 190 } } -- slime green, breath purple, bubble gum

local SHOT_EVERY = 0.12 -- seconds; one shot lasts more than a frame
local SHOT_NOT_BLOW = 0.35 -- the health a bullet takes does not count as a blow for this long
local POOLS_APART = 0.45 -- metres
local REMEMBERED = 60.0 -- seconds, in which a pool counts
local FORGETS = 30.0 -- seconds without a hit before the marks start again
local WIPE_EVERY = 0.5
local WIPE_FOR = 4.0 -- seconds after a hit in which the game's own blood is wiped off
local SEEN = 45.0 -- metres
local TRAIL_EVERY = 1.2 -- seconds
local LIES_AFTER = 1.2 -- seconds after it died, when it is on the ground
local GOO_STAYS = 5.0

type Hurt = { ped: string, hits: number, at: number, shot_at: number, bleeds: boolean, pools: boolean?, wipe_at: number, trail_at: number }
type Body = { ped: string, at: number, level: string }

local cfg = Rules.values
local hurt: { [any]: Hurt } = {} -- by zombie
local shown_as: { [any]: string } = {} -- a level of its own, in the Testing mode
local bodies: { Body } = {}
local pools: { { x: number, y: number, at: number } } = {}
local told_burst = false

local Blood = {}

Blood.levels = { NORMAL, REALISTIC, GORY, CARTOONY }

Settings.choice({
    tab = "Play",
    key = "blood",
    label = "Blood",
    help = "When you shoot or hit zombies. None wipes off what the game shows, Cartoony is goo.",
    default = NORMAL,
    options = { NONE, CARTOONY, NORMAL, REALISTIC, GORY },
})
Settings.switch({ tab = "Display", key = "heads_burst", label = "Heads burst in Gory", help = "From a headshot that kills. Not on our own characters.", default = true })

local function level_of(z: any): string
    return shown_as[z] or cfg.blood
end

-- What the game shows ------------------------------------------------------------------------------------

local function mark(ped: string, pack: number, much: number)
    Game.call("PED::APPLY_PED_DAMAGE_PACK", "h,u32,f32,f32->", ped, pack, much, 1.0)
end

local function wound(ped: string, much: number, first: boolean)
    if first then
        Game.call("PED::_SET_BLEEDING_WOUND_EFFECT_ON_PED", "h,i32,i32,v3,v3,f32->", ped, 1, WOUND_KIND, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, much)
    else
        Game.call("PED::_UPDATE_BLEEDING_WOUND_EFFECT_ON_PED", "h,f32->", ped, much)
    end
end

local function wipe(ped: string)
    Game.call("PED::CLEAR_PED_BLOOD_DAMAGE", "h->", ped)
end

local function ground_under(ped: string): (number?, number, number)
    local x, y, z = Game.position(ped)
    local up = Game.call("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", "h,b->f32", ped, false)
    if x == nil or type(up) ~= "number" or up < -1 or up > 2.5 then
        return nil, 0, 0 -- on stairs of a tower, in the air, or unknown
    end
    return x, y, z - up
end

local function pool(x: number, y: number, z: number, size: number, most: number)
    while #pools > 0 and Game.now - pools[1].at > REMEMBERED do
        table.remove(pools, 1)
    end
    if #pools >= most then
        return
    end
    for _, p in pools do
        if math.abs(p.x - x) < POOLS_APART and math.abs(p.y - y) < POOLS_APART then
            return
        end
    end
    table.insert(pools, { x = x, y = y, at = Game.now })
    Game.call("GRAPHICS::_ADD_BLOOD_POOL_AT_COORDS_WITH_PARAMS", "v3,f32,f32,f32,b,f32,b->", x, y, z, size, size, 0.0, true, 1.0, false)
end

local function spots(ped: string, level: Level, count: number, away: number)
    local x, y, z = ground_under(ped)
    if x == nil then
        return
    end
    for _ = 1, count do
        local around, far = math.random() * 2 * math.pi, away * (0.6 + math.random() * 0.6)
        pool(x + math.cos(around) * far, y + math.sin(around) * far, z, 0.06 + math.random() * 0.14, level.pools_a_minute)
    end
end

-- What flies -------------------------------------------------------------------------------------------

local function spray(level: Level, goo: boolean, x: number, y: number, z: number, head: boolean, player: string)
    local px, py, pz = Game.position(player)
    if px == nil or Game.distance(x, y, z, px, py, pz) > SEEN then
        return
    end
    local away = math.max(0.1, math.sqrt((x - px) ^ 2 + (y - py) ^ 2))
    local bx, by = (x - px) / away, (y - py) / away -- on from you, the way the bullet goes
    if not goo then
        if level.spray then
            Spurts.play(x, y, z, math.atan2(bx, -by)) -- back toward you
        end
        return
    end
    Puffs.drop({ x = x, y = y, z = z, size = SPLASH * (if head then 1.4 else 1), thick = 1, color = GOO[math.random(#GOO)], life = 0.45, splash = true, edge = Look.INK })
    for _ = 1, DROPS * (if head then 2 else 1) do
        local fast = DROP_FAST * (0.4 + math.random() * 0.6)
        Puffs.drop({
            x = x,
            y = y,
            z = z,
            vx = bx * fast * 0.5 + (math.random() - 0.5) * fast,
            vy = by * fast * 0.5 + (math.random() - 0.5) * fast,
            vz = math.random() * fast * 0.8 + 0.3,
            size = DROP_SIZE * (0.6 + math.random() * 0.9),
            thick = 0.95,
            color = GOO[math.random(#GOO)],
            life = 0.45 + math.random() * 0.3,
            edge = Look.INK,
        })
    end
end

-- Goo on the ground, where the game has nothing for us.
local function puddle(ped: string)
    local x, y, z = ground_under(ped)
    if x ~= nil then
        Puffs.drop({ x = x, y = y, z = z + 0.03, size = 1.3, thick = 0.9, color = GOO[math.random(#GOO)], life = GOO_STAYS, splash = true, flat = true, edge = Look.INK })
    end
end

-- Hits ---------------------------------------------------------------------------------------------------

local function record(z: any): Hurt
    local h = hurt[z]
    if h == nil or h.ped ~= z.ped or Game.now - h.at > FORGETS then
        h = { ped = z.ped, hits = 0, at = -math.huge, shot_at = if h ~= nil then h.shot_at else -math.huge, bleeds = false, pools = nil, wipe_at = 0, trail_at = 0 }
        hurt[z] = h
    end
    return h
end

-- One hit at this spot.
function Blood.hit(z: any, head: boolean, x: number, y: number, height: number, player: string)
    local h = record(z)
    h.at = Game.now
    local name = level_of(z)
    local level = LEVELS[name]
    local ours = name ~= NONE and name ~= CARTOONY
    if h.pools ~= ours then
        h.pools = ours
        Game.call("PED::_SET_BLOOD_POOLS_ENABLED_FOR_PED", "h,b->", z.ped, ours)
    end
    if not ours then
        wipe(z.ped)
        h.wipe_at = Game.now + WIPE_EVERY
    end
    if level == nil then
        return
    end
    spray(level, name == CARTOONY, x, y, height, head, player)
    h.hits += 1
    local much = level.marks[h.hits]
    if much ~= nil then
        mark(z.ped, if head then FACE else BODY, much)
        if h.hits >= 2 and name == GORY then
            mark(z.ped, MORE, much)
        end
    end
    if level.wound > 0 then
        wound(z.ped, level.wound, not h.bleeds)
        h.bleeds = true
    end
    if level.spots > 0 then
        spots(z.ped, level, if name == GORY then 2 else 1, 0.5)
    end
end

-- Shows one zombie at a level of its own, whatever is picked.
function Blood.show_as(z: any, name: string?)
    shown_as[z] = name
end

-- For the Testing page: the parts one by one, each on a zombie of its own, to see which ones the game shows.
Blood.parts = {
    { name = "1 face", show = function(ped: string) mark(ped, FACE, 1.0) end },
    { name = "2 body", show = function(ped: string) mark(ped, BODY, 1.0) end },
    { name = "3 more", show = function(ped: string) mark(ped, MORE, 1.0) end },
    { name = "4 wound", show = function(ped: string) wound(ped, 1.0, true) end },
    {
        name = "5 pool",
        show = function(ped: string)
            local x, y, z = ground_under(ped)
            if x ~= nil then
                pool(x, y, z, 0.9, 40)
            end
        end,
    },
    {
        name = "6 game's pool",
        show = function(ped: string)
            Game.call("PED::_SET_BLOOD_POOLS_ENABLED_FOR_PED", "h,b->", ped, true)
            Game.call("GRAPHICS::_ADD_BLOOD_POOLS_FOR_PED", "h->", ped)
        end,
    },
}

Events.on("struck", function(z, head, x, y, height)
    local h = record(z)
    if Game.now - h.shot_at < SHOT_EVERY or not Game.exists(z.ped) then
        return
    end
    h.shot_at = Game.now
    Blood.hit(z, head, x, y, height, Game.call("PLAYER::PLAYER_PED_ID", "->h"))
end)

-- Blows, and whatever else of yours hurts it.
Events.on("hit", function(z)
    local x, y, height = Game.position(z.ped)
    if x == nil or Game.now - record(z).shot_at < SHOT_NOT_BLOW then
        return
    end
    local at = Heads.at(z.ped, x, y, height)
    local up = if math.random() < 0.5 then 1 else 0.5 -- a blow lands on the head or on the chest
    Blood.hit(z, up == 1, at.lx + (at.x - at.lx) * up, at.ly + (at.y - at.ly) * up, at.lz + (at.z - at.lz) * up, Game.call("PLAYER::PLAYER_PED_ID", "->h"))
end)

Events.on("killed", function(z, kill)
    local name = level_of(z)
    if name == NONE or not Game.exists(z.ped) then
        return
    end
    if name == GORY and kill.headshot and cfg.heads_burst and not z.headless and z.size == 1 and not Kinds.is_ours(z.ped) then
        if not told_burst then
            told_burst = true
            Host.log("blood: the first head bursts now")
        end
        Game.call("PED::EXPLODE_PED_HEAD", "h,u32->", z.ped, Hits.weapon(Game.call("PLAYER::PLAYER_PED_ID", "->h")))
    end
    table.insert(bodies, { ped = z.ped, at = Game.now + LIES_AFTER, level = name })
end)

Events.on("tick", function()
    for i = #bodies, 1, -1 do
        local b = bodies[i]
        if Game.now < b.at then
            continue
        end
        table.remove(bodies, i)
        local level = LEVELS[b.level]
        if not Game.exists(b.ped) or level == nil then
            continue
        elseif b.level == CARTOONY then
            puddle(b.ped)
        else
            local x, y, z = ground_under(b.ped)
            if x ~= nil then
                pool(x, y, z, level.pool, level.pools_a_minute)
            end
            spots(b.ped, level, level.spots, 0.8)
        end
    end
    for z, h in hurt do
        local level = LEVELS[level_of(z)]
        if level ~= nil and Game.now - h.at < level.trail and Game.now >= h.trail_at and Game.exists(h.ped) and not Game.dead(h.ped) then
            h.trail_at = Game.now + TRAIL_EVERY
            spots(h.ped, level, 1, 0.15)
        end
        if h.pools == false and Game.now >= h.wipe_at and Game.now - h.at < WIPE_FOR and Game.exists(h.ped) then
            h.wipe_at = Game.now + WIPE_EVERY
            wipe(h.ped)
        elseif Game.now - h.at > FORGETS and Game.now - h.shot_at > FORGETS then
            hurt[z] = nil
        end
    end
end)

Events.on("removed", function(z)
    hurt[z], shown_as[z] = nil, nil
end)
Events.on("ended", function()
    table.clear(hurt)
    table.clear(shown_as)
end)

return Blood
