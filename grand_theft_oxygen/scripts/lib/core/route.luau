-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The way to where a mode wants you, as the game's own destination: the same as putting the mark on the map yourself, so
-- the game draws the way. Your own mark is remembered and put back when the ride is over.
--
-- Version 49 drew a second route, as missions do (VISE's start_gps_route). That crashed the game: don't go back to it.

local Game = require("@/core/game")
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
