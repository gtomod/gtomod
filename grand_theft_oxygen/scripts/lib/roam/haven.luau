-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The place survivors are sent to when most of the land is gone. The radio names a district, it is on the map, and the air
-- is good there for a while. Then it falls too, and there is another call.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Land = require("@/core/land")
local Map = require("@/core/land_map")
local Notices = require("@/ui/notices")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local NEAREST, FURTHEST = 600.0, 4500.0 -- metres
local THERE = 80.0 -- metres at which you have made it
local SAFE = 170.0 -- metres around it without new zombies
local NEXT_CALL = 60.0 -- seconds after one has fallen
local DROPS_EVERY = 4.0 -- seconds
local AMONG = 3 -- one of the closest so many

export type Place = { name: string, x: number, y: number, z: number, mark: number?, reached: number? }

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
