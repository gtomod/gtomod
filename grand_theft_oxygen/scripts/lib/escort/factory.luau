-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The hard ending: clear the Vice Breeze factory, then hold it while the cure goes into every can on the line.
-- The whole hive comes to stop you.

local Companion = require("@/core/joined")("companion")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Hold = require("@/core/joined")("hold")
local Host = require("@/host")
local Look = require("@/ui/look")
local Notices = require("@/ui/notices")
local Objects = require("@/core/joined")("objects")
local Places = require("@/escort/places")
local Puffs = require("@/ui/puffs")
local Settings = require("@/core/settings")
local Spots = require("@/core/joined")("spots")
local Wave = require("@/core/joined")("wave")
local Zombies = require("@/core/zombies")

local TANK = "prop_am_tank_gas_cage_01a"
local LEAST, MOST = 400.0, 9000.0 -- metres from the lab
local STARTS_AT = 60.0
local ONE_BY_ONE = 1.5 -- seconds between two of them
local WORKS_WITHIN = 18.0
local EVOLVES_EVERY = 6 -- one in so many has evolved
local BIG_ONE_AT = 0.5 -- part of the way through
local BIG_ONE_HEALTH = 6

local cfg = Settings.values
local marks = Host.new_map_marks()

local Factory = {
    name = "Fill the Vice Breeze cans",
    level = "Hard",
    bonus = 4000,
    help = "Fight your way into the factory and hold off the whole hive while the cure goes into the cans. The biggest bonus.",
}

local place: any = nil
local mark: number? = nil
local hold: Hold.Hold? = nil
local tank: Objects.Object? = nil
local inside = false -- you have got there
local left = 0 -- still to kill before it is yours
local sent = 0
local big_one = false

function Factory.start(lab: any, _: string): boolean
    local closest = Spots.closest(Places.factories, lab.x, lab.y, LEAST, MOST)
    if closest == nil then
        return false
    end
    local x, y, z = Spots.street(closest[1], closest[2], closest[3], 100)
    place = if x ~= nil then { x = x, y = y, z = z } else { x = closest[1], y = closest[2], z = closest[3] }
    mark = marks:add_coord_blip(place.x, place.y, place.z, { color = Host.MARK_YELLOW, scale = 1.3 })
    hold, inside, big_one = nil, false, false
    left, sent = cfg.escort_guards, 0
    Wave.reset()
    Companion.follow()
    Notices.say("The Vice Breeze factory is on your map. They know you are coming")
    return true
end

local function came_in(z: Zombies.Zombie)
    sent += 1
    if sent % EVOLVES_EVERY == 0 then
        Zombies.evolve(z)
    end
end

function Factory.tick(player: string): string?
    local x, y, z = Game.position(player)
    if x == nil then
        return nil
    end
    local away = Game.distance(x, y, 0, place.x, place.y, 0)
    if hold == nil then
        if away > STARTS_AT then
            return nil
        elseif not inside then
            inside = true
            Notices.say(string.format("Clear the factory. %d of them to go", left))
        end
        if left > 0 then
            Wave.tick(player, math.min(left, 8, cfg.max_zombies), ONE_BY_ONE, came_in)
        elseif away <= WORKS_WITHIN and Companion.is_near(x, y, z, WORKS_WITHIN) then
            hold = Hold.new(place.x, place.y, place.z, WORKS_WITHIN, cfg.escort_fill)
            tank = Objects.create(TANK, place.x, place.y, place.z)
            Companion.stay(place.x + 1.5, place.y, place.z)
            Companion.say("release")
            Notices.say("The cans are filling up. Do not let them through")
        end
        return nil
    end
    if tank ~= nil then
        Objects.settle(tank)
    end
    Puffs.add({ x = place.x, y = place.y, z = place.z + 1, vz = 1.5, life = 1.5, size = 1.2, thick = 0.7, color = Look.FRESH })
    if Hold.tick(hold, player) then
        return "done"
    end
    Wave.tick(player, math.min(math.floor(7 + 6 * Hold.part(hold)), cfg.max_zombies), 2.0, function(zombie)
        if Hold.part(hold :: Hold.Hold) >= BIG_ONE_AT and not big_one then
            big_one = true
            Zombies.crown(zombie, BIG_ONE_HEALTH)
            Zombies.evolve(zombie)
            Notices.say("The hive has sent its biggest one")
        else
            came_in(zombie)
        end
    end)
    return nil
end

function Factory.died(_: Zombies.Zombie, cause: string)
    if inside and hold == nil and left > 0 and cause ~= "lost" then
        left -= 1
        if left == 0 then
            Notices.say("The factory is yours. Bring your scientist to the line")
        end
    end
end

-- Where you have to go for it.
function Factory.where(): any
    return place
end

function Factory.stop()
    if mark ~= nil then
        marks:remove_blip(mark)
        mark = nil
    end
    if tank ~= nil then
        Objects.remove(tank)
        tank = nil
    end
    hold = nil
    inside = false
end

function Factory.todo(): string
    if hold ~= nil then
        return "Hold the factory"
    end
    return if not inside then "Go to the factory" elseif left > 0 then "Clear the factory" else "Go to the line"
end

function Factory.stat(): { any }
    return if hold ~= nil then { "Cans filled", Hold.words(hold) } else { "Left to kill", left }
end

Events.on("tick", function()
    marks:tick()
end)
Events.on("unload", function()
    marks:cleanup()
end)

return Factory
