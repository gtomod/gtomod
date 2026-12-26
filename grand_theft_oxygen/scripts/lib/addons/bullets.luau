-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: a zombie you shoot reels and lets go of whoever it has. What else happens is up to core/shots.luau. Fires
-- "struck" with the zombie, whether it was the head, and the spot, for as long as a shot lasts.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Heads = require("@/core/heads")
local Hits = require("@/core/hits")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Shield = require("@/core/joined_2")("core/shield")
local Shots = require("@/core/joined_2")("core/shots")
local Zombies = require("@/core/zombies")

local CLOSE_ENOUGH = 0.6 -- metres from the middle of the screen's line to the middle of the body
local FURTHEST = 80.0
local HEAD_UP = 0.65 -- metres from the middle of the body up to the head, for one that stands
local HEAD_SIZE = 0.26
local REAL_HEAD = 0.19 -- when the game says where the head is: a head is about 0.13, and a little help on top
-- Hardly more than the head itself: from where you stand the line you aim along nearly runs along the ground, so one
-- that passes a hand above a head on the ground comes down more than half a metre behind it (bug 92).
local REAL_HEAD_DOWN = 0.13
local ON_THE_GROUND = 0.8 -- how close to a body on the ground counts, when the game does not say how it lies
local NEAR = 30.0 -- metres: one on the ground this close needs no clear line from body to body
local BOSS_HARM = 60 -- what one through the head takes from a boss

local BRAIN_AT, BRAIN_SIZE = 0.93, 0.13 -- of a big one: how far up, and how far around that, as parts of its height
local BRAIN_EVERY = 0.12 -- seconds; a shot lasts more than a frame
local HEAD_EVERY, DOWN_MS = 0.12, 1500 -- the same for a head, and how long one that lives stays down
local BODY_EVERY = 0.15 -- the same for the body
local BODY_PART = 0.25 -- of its health, for one bullet in the body where those kill
local THICK = 0.17 -- half its width, as a part of its height
local SHOULD_HURT_IN = 0.3 -- seconds in which the game itself takes health for a hit on a big one
local BODY_HARM = 25 -- and what we take when it does not

local cfg = Rules.values
local LOGGED = 25 -- shots written to vise.log in each game
local LOG_EVERY = 0.4

local next_brain, next_body, next_note, next_head = 0.0, 0.0, 0.0, 0.0
local noted = 0
local doubt: { z: Zombies.Zombie, health: number, at: number }? = nil

-- How far a point is from the line you look along, and how far along that is.
local function off_line(cx: number, cy: number, cz: number, dx: number, dy: number, dz: number, x: number, y: number, z: number): (number, number)
    local along = (x - cx) * dx + (y - cy) * dy + (z - cz) * dz
    return Game.distance(cx + dx * along, cy + dy * along, cz + dz * along, x, y, z), along
end

-- How close the line you look along comes to a piece of a body, and how far along that is.
local function off_piece(cx: number, cy: number, cz: number, dx: number, dy: number, dz: number, p: Heads.Piece): (number, number)
    local ux, uy, uz = p.tx - p.x, p.ty - p.y, p.tz - p.z
    local wx, wy, wz = p.x - cx, p.y - cy, p.z - cz
    local long, both = ux * ux + uy * uy + uz * uz, ux * dx + uy * dy + uz * dz
    local ahead, up = wx * dx + wy * dy + wz * dz, wx * ux + wy * uy + wz * uz
    local slant = long - both * both -- 0 when you look right along it
    local part = if slant > 1e-6 then math.clamp((both * ahead - up) / slant, 0, 1) else 0
    return off_line(cx, cy, cz, dx, dy, dz, p.x + ux * part, p.y + uy * part, p.z + uz * part)
end

-- The big one you aim at, and whether it is at the brain.
local function big_in_sights(): (Zombies.Zombie?, boolean)
    local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
    if cx == nil then
        return nil, false
    end
    for _, z in Zombies.list do
        local x, y, bottom, tall = nil, 0.0, 0.0, 0.0
        if z.size > 1 and Game.exists(z.ped) then
            x, y, bottom, tall = Zombies.outline(z)
        end
        if x == nil then
            continue
        end
        local at = Heads.at(z.ped, x, y, bottom + 1)
        local hx, hy, hz = at.x, at.y, at.z
        if at.down and at.known then -- its body goes on from the middle toward the head, as far as it is tall
            local far = Game.distance(x, y, bottom + 1, hx, hy, hz)
            local ux, uy, uz = (hx - x) / far, (hy - y) / far, (hz - bottom - 1) / far
            for i = 0, 8 do
                local up = tall * BRAIN_AT * (1 - i / 8) - 1
                local off, along = off_line(cx, cy, cz, dx, dy, dz, x + ux * up, y + uy * up, bottom + 1 + uz * up)
                if along > 0 and along < FURTHEST * 1.5 and off < tall * (if i == 0 then BRAIN_SIZE else THICK) then
                    return z, i == 0
                end
            end
            continue
        end
        local bx, by, bz = x - cx, y - cy, bottom + tall * BRAIN_AT - cz
        local along = bx * dx + by * dy + bz * dz
        if along > 0 and math.sqrt((bx - dx * along) ^ 2 + (by - dy * along) ^ 2 + (bz - dz * along) ^ 2) < tall * BRAIN_SIZE then
            return z, true
        end
        local flat = dx * dx + dy * dy
        local reach = if flat > 0.001 then (bx * dx + by * dy) / flat else 0
        local up = cz + dz * reach - bottom
        if reach > 0 and reach < FURTHEST * 1.5 and math.sqrt((bx - dx * reach) ^ 2 + (by - dy * reach) ^ 2) < tall * THICK and up > 0 and up < tall then
            return z, false
        end
    end
    return nil, false
end

local function shoot_big(z: Zombies.Zombie, brain: boolean, player: string)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped)
    local full = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", z.ped)
    if type(now) ~= "number" or type(full) ~= "number" then
        return
    end
    if brain and cfg.hunt_brain > 0 then
        if Game.now >= next_brain then
            next_brain = Game.now + BRAIN_EVERY
            Hits.through_head(z, math.max(1, math.floor((full - Zombies.reserve(z)) * cfg.hunt_brain / 100)), player)
            Events.fire("gain", "Right in the brain!")
        end
    elseif doubt == nil and not z.bulletproof then
        doubt = { z = z, health = now, at = Game.now }
    end
end

-- One in the head of an ordinary one: it dies, or goes down and gets up again.
local function shoot_head(z: Zombies.Zombie, player: string)
    if Game.now < next_head then
        return
    end
    next_head = Game.now + HEAD_EVERY
    z.head_hits += 1
    local needed = Shots.heads_needed(z.evolved)
    if z.head_hits >= needed then
        Hits.through_head(z, 100000, player)
        return
    end
    Zombies.hold(z, DOWN_MS / 1000 + 0.7)
    Game.knock_over(z.ped, DOWN_MS)
    Events.fire("gain", string.format("Headshot! %d more", needed - z.head_hits))
end

-- Nobody has seen yet whether the game notices bullets on a body this big.
local function settle_doubt(player: string)
    local d = doubt
    if d ~= nil and Game.now - d.at > SHOULD_HURT_IN then
        doubt = nil
        local now = if Game.exists(d.z.ped) then Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", d.z.ped) else nil
        if type(now) == "number" and now >= d.health and not Game.dead(d.z.ped) then
            Hits.bonus(d.z, BODY_HARM, player)
        end
    end
end

-- The nearest zombie in the middle of the screen, whether it is the head that you aim at, and where you hit it.
local function in_sights(player: string): (Zombies.Zombie?, boolean, number, number, number)
    local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
    if cx == nil then
        return nil, false, 0, 0, 0
    end
    local best, best_along, head = nil, FURTHEST, false
    local far = 0.0
    for _, z in Zombies.list do
        local x, y, height = nil, 0.0, 0.0
        if z.size == 1 and Game.exists(z.ped) then
            x, y, height = Game.position(z.ped)
        end
        if x == nil then
            continue
        end
        local along = (x - cx) * dx + (y - cy) * dy + (height - cz) * dz
        if along <= 0 or along >= best_along then
            continue
        end
        local ox, oy, oz = cx + dx * along - x, cy + dy * along - y, cz + dz * along - height
        if ox * ox + oy * oy + oz * oz > 9 then -- not even near
            continue
        end
        local at = Heads.at(z.ped, x, y, height)
        local off_head, at_far = off_line(cx, cy, cz, dx, dy, dz, at.x, at.y, at.z)
        local at_head, hit, limbs = false, false, 0
        if at.known then -- only what is really there, never where it would be if it stood (bug 88)
            at_head = off_head < (if at.down then REAL_HEAD_DOWN else REAL_HEAD)
            local pieces
            pieces, limbs = Heads.pieces(z.ped, at)
            for _, piece in pieces do
                local off, piece_far = off_piece(cx, cy, cz, dx, dy, dz, piece)
                if off < piece.thick and not at_head and (not hit or piece_far < at_far) then
                    at_far = piece_far
                end
                hit = hit or off < piece.thick
            end
        elseif at.down then -- nobody knows how it lies or where its head is, so any hit will do
            for _, low in { 0, 0.5, 0.9 } do -- wherever the game thinks its middle is
                at_head = at_head or off_line(cx, cy, cz, dx, dy, dz, x, y, height - low) < ON_THE_GROUND
            end
        else
            at_head = off_line(cx, cy, cz, dx, dy, dz, x, y, height + HEAD_UP) < HEAD_SIZE
            hit = math.sqrt(ox * ox + oy * oy) < CLOSE_ENOUGH and math.abs(oz) < 1.0
        end
        hit = hit or at_head
        local clear = Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", player, z.ped, true, false) ~= false
        if noted < LOGGED and Game.now >= next_note and (hit or off_head < 1) then
            next_note = Game.now + LOG_EVERY
            noted += 1
            Host.log(string.format("shot at a zombie that is %s, %.0f m away: %.2f m off its head, %s, %d arms and legs, clear line %s; %s", if at.down then "down" else "up", along, off_head, if at_head then "counts as the head" elseif hit then "counts as the body" else "a miss", limbs, tostring(clear), Heads.tell(z.ped)))
        end
        if hit and (clear or (at.down and along < NEAR)) then
            best, best_along = z, along
            head = at_head
            far = if at.known then at_far else along
        end
    end
    return best, head, cx + dx * far, cy + dy * far, cz + dz * far
end

Events.on("tick", function()
    if #Zombies.list == 0 then
        doubt = nil
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) then
        settle_doubt(player)
        if Game.call("PED::IS_PED_SHOOTING", "h->b", player) == true then
            local big, brain = big_in_sights()
            if big ~= nil then
                shoot_big(big, brain, player)
                local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
                local x, y, z = Game.position(big.ped)
                if cx ~= nil and x ~= nil then
                    local _, far = off_line(cx, cy, cz, dx, dy, dz, x, y, z)
                    Events.fire("struck", big, brain, cx + dx * far, cy + dy * far, cz + dz * far)
                end
                return
            end
        end
    end
    if Game.exists(player) and Game.call("PED::IS_PED_SHOOTING", "h->b", player) == true then
        local z, head, x, y, height = in_sights(player)
        if z ~= nil then
            Events.fire("struck", z, head, x, y, height)
        end
        if z ~= nil and Shots.proof() then -- otherwise the game's own bullets do the rest
            Zombies.stagger(z, true)
            Hits.touched(z, player)
            Shield.struck(z.ped)
            Events.fire("reeled", z)
            local full = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", z.ped)
            if z.boss then -- the game's own bullets hurt this one
                if head and cfg.head_only then
                    Hits.through_head(z, BOSS_HARM, player)
                end
            elseif head and z.headproof then -- it loses the head and keeps coming; see addons/limbs.luau
                return
            elseif head and (Shots.head_kills() or Shots.body_hurts()) then
                shoot_head(z, player)
            elseif Shots.body_hurts() and Game.now >= next_body and type(full) == "number" then
                next_body = Game.now + BODY_EVERY
                Hits.bonus(z, math.ceil(full * BODY_PART), player)
            end
        end
    end
end)

Events.on("started", function()
    noted = 0
end)

return true
