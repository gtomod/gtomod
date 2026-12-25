-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The three things the cure is made of. Each one is a different kind of trouble.
--
-- To change one, or to add one that can take another's place, each needs:
--
--   name    what it is called
--   todo    a few words for the scorecard while you are close to it
--   model   one of the game's objects
--   place   (x, y, z): where it goes this time, some way from there; returns x, y, z or nil (optional)
--   tick    (c, player, distance), four times a second while you do not have it yet
--   died    (c, zombie, cause) (optional)
--   stop    (c): take away whatever else it put in the world (optional)
--
-- `c` has the place (x, y, z) and is yours to keep things in. `c.offer()` puts the thing there to be picked up.

local Game = require("@/core/game")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Look = require("@/ui/look")
local Notices = require("@/ui/notices")
local Places = require("@/escort/places")
local Pickups = require("@/core/joined")("pickups")
local Puffs = require("@/ui/puffs")
local Spots = require("@/core/joined")("spots")
local Zombies = require("@/core/zombies")

local NEARBY = 80.0 -- metres at which the trouble starts
local TRY_EVERY = 5.0

local STALE_ZOMBIES = 4
local STALE_REACH = 14.0
local OUT_OF_REACH = 45.0 -- seconds next to a shop you cannot get into before it is brought outside
local SHOP_WITHIN = 2500.0

local GUARD = "Gator Gus" -- a name from kinds.luau; any evolved zombie does when there is none
local GUARD_HEALTH = 4

local MELTS_IN = 40.0 -- seconds from when you get near
local MELTS_FROM = 70.0 -- metres
local NEXT_BLOCK = 120.0 -- metres to the next one

-- In a shop, where the air is stale: zombies last longer in there.
local stale = {
    name = "Unopened can of Vice Breeze",
    todo = "Search the shop",
    model = "prop_am_beer_logger_can_01a",
    place = function(x: number, y: number): (number?, number, number)
        local shop = Spots.closest(Places.shops, x, y, 150, SHOP_WITHIN)
        if shop == nil then
            return nil, 0, 0
        end
        return shop[1], shop[2], shop[3]
    end,
    tick = function(c: any, _: string, distance: number)
        if distance > NEARBY then
            return
        end
        c.offer()
        c.sent = c.sent or 0
        if c.sent < STALE_ZOMBIES and Game.now >= (c.next_at or 0) then
            c.next_at = Game.now + 1.5
            c.sent += 1
            local turn = c.sent / STALE_ZOMBIES * math.pi * 2
            Zombies.spawn(c.x + math.cos(turn) * 4, c.y + math.sin(turn) * 4, c.z, function() end)
        end
        Puffs.add({ x = c.x + (math.random() - 0.5) * 8, y = c.y + (math.random() - 0.5) * 8, z = c.z, size = 1.4, thick = 0.5, color = Look.BREATH_DEEP })
        if distance > STALE_REACH * 2 then
            return
        end
        c.near_since = c.near_since or Game.now
        if Game.now - c.near_since > OUT_OF_REACH and not c.outside then
            c.outside = true
            local x, y, z = Spots.street(c.x, c.y, c.z, 80)
            if x ~= nil then
                c.move(x, y, z)
                Notices.say("The can has rolled out of the door. It is on the street")
            end
        end
    end,
}

-- An evolved zombie has it, and wants to keep it.
local guarded = {
    name = "Fresh swamp mint",
    todo = "Beat the mint thief",
    model = "prop_am_crate_plastic_01a",
    tick = function(c: any, _: string, distance: number)
        if c.beaten then
            c.offer()
            return
        end
        if c.guard ~= nil and table.find(Zombies.list, c.guard) == nil then
            c.guard = nil -- left behind; another one turns up
        end
        if c.guard == nil and distance < NEARBY and not c.coming and Game.now >= (c.try_at or 0) then
            c.coming, c.try_at = true, Game.now + TRY_EVERY
            Zombies.spawn(c.x, c.y, c.z, function(z)
                c.coming = false
                if z == nil or c.over then
                    return
                end
                c.guard = z
                Zombies.crown(z, GUARD_HEALTH)
                Zombies.evolve(z, Kinds.called(GUARD))
            end)
        end
    end,
    died = function(c: any, z: any, cause: string)
        if z ~= c.guard then
            return
        end
        c.guard = nil
        if cause ~= "lost" then
            c.beaten = true
            local x, y, height = Game.position(z.ped)
            if x ~= nil then
                c.move(x, y, height - 1)
            end
            Notices.say("The mint is yours. Pick it up")
        end
    end,
}

-- It melts once you are close. Too slow, and there is another block further on.
local melting = {
    name = "Block of dry ice",
    todo = "Save the dry ice",
    model = "prop_am_crate_plastic_02a",
    tick = function(c: any, _: string, distance: number)
        if c.melts_at == nil then
            if distance < MELTS_FROM then
                c.melts_at = Game.now + MELTS_IN
                c.offer()
                Notices.say(string.format("The dry ice is melting. You have %d seconds", MELTS_IN))
            end
            return
        end
        Puffs.add({ x = c.x, y = c.y, z = c.z + 0.2, vz = 0.9, size = 1.0, thick = 0.8, color = Look.CREAM })
        if Game.now >= c.melts_at then
            c.melts_at = nil
            local x, y, z = Spots.street_away(c.x, c.y, c.z, NEXT_BLOCK)
            if x == nil then
                x, y, z = c.x, c.y, c.z
            end
            c.move(x, y, z)
            Notices.say("Too late, it has melted. There is another block further on")
        end
    end,
    words = function(c: any): string?
        return if c.melts_at ~= nil then string.format("%d s", math.max(0, math.ceil(c.melts_at - Game.now))) else nil
    end,
}

local Ingredients = {}

Ingredients.kinds = { stale, guarded, melting } :: { any }

local marks = Host.new_map_marks()

-- Puts one on the map, about `away` metres from here. `can_take` says whether you may have it yet, and
-- `on_take` runs once you do. Nil when there is no place for it.
function Ingredients.lay(kind: any, x: number, y: number, z: number, away: number, can_take: () -> boolean, on_take: (any) -> ()): any?
    local px, py, pz = nil, 0.0, 0.0
    if kind.place ~= nil then
        px, py, pz = kind.place(x, y, z)
    end
    if px == nil then
        px, py, pz = Spots.street_away(x, y, z, away)
    end
    if px == nil then
        return nil
    end
    local c: any = { kind = kind, x = px, y = py, z = pz, taken = false }
    local function show()
        c.mark = marks:add_coord_blip(c.x, c.y, c.z, { color = Host.MARK_YELLOW, scale = 1.2 })
    end
    local function hide()
        if c.mark ~= nil then
            marks:remove_blip(c.mark)
            c.mark = nil
        end
        if c.pickup ~= nil then
            Pickups.remove(c.pickup)
            c.pickup = nil
        end
    end
    function c.offer()
        if c.pickup ~= nil or c.taken then
            return
        end
        c.pickup = Pickups.add({
            x = c.x,
            y = c.y,
            z = c.z,
            model = kind.model,
            color = Look.FRESH,
            on_take = function(): boolean
                if not can_take() then
                    return false
                end
                c.taken = true
                hide()
                on_take(c)
                return true
            end,
        })
    end
    function c.move(nx: number, ny: number, nz: number)
        hide()
        c.x, c.y, c.z = nx, ny, nz
        show()
    end
    function c.stop()
        c.over = true
        hide()
        if kind.stop ~= nil then
            kind.stop(c)
        end
    end
    show()
    return c
end

function Ingredients.tick()
    marks:tick()
end

function Ingredients.unload()
    marks:cleanup()
end

return Ingredients
