-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The kinds of clue in the scavenger hunt. Each hunt picks some of these and puts them in a new order.
--
-- To add one, give it a line in the list at the end:
--
--   todo    a few words for the scorecard and the message when it is next
--   tells   what you learn, one of these at random; %s is a direction such as "north"
--   area    metres: the map shows a circle of this size instead of the exact place (optional)
--   start   (c): when it becomes the next one (optional)
--   tick    (c, player, distance), four times a second; return true once you have it
--   stop    (c): take away whatever it put in the world (optional)
--
-- `c` has the place (x, y, z) and is yours to keep things in.

local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/ui/look")
local Notices = require("@/ui/notices")
local Puffs = require("@/ui/puffs")
local Zombies = require("@/core/zombies")

local FOUND_AT = 6.0 -- metres
local APPEARS_AT = 80.0 -- metres at which people and zombies are put there
local SEEN_FROM = 80.0
local TALK_AT = 3.0
local TALKS_FOR = 3.0 -- seconds next to a witness that do instead of the button
local TRY_EVERY = 5.0
local FEEL_EVERY = 4.0 -- seconds between "warmer" and "colder"
local CARRIER_HEALTH = 2

local WITNESSES = { "a_f_x_aa_tourist_casual_xxl_low_00", "a_m_x_aa_golfer_sport_mixed_mid_00", "a_m_x_aa_tourist_casual_xxl_low_00" }

local spawner = Host.new_spawner()
local marks = Host.new_map_marks()

local function cloud(c: any)
    Puffs.add({ x = c.x, y = c.y, z = c.z + 0.3, vz = 1.6, life = 2.0, size = 1.0, thick = 0.9, color = if math.random() < 0.5 then Look.BREATH_DEEP else Look.FRESH })
end

-- A marked spot with a cloud over it. Walk up to it.
local trail = {
    todo = "Follow the trail",
    tells = {
        "A trail of Vice Breeze cans. It leads %s",
        "Purple stains on the road, heading %s",
        "A torn hospital wristband. The rest of it went %s",
    },
    tick = function(c, _, distance): boolean
        if distance < SEEN_FROM then
            cloud(c)
        end
        return distance <= FOUND_AT
    end,
}

-- Only the area is known. You are told whether you are getting closer.
local buried = {
    todo = "Search the area",
    area = 60,
    tells = {
        "A phone, still recording. The coughing fades away %s",
        "A delivery note for one can of Vice Breeze. The address is %s",
        "A shoe with teeth marks. The other prints go %s",
    },
    tick = function(c, _, distance): boolean
        if distance <= 12 then
            cloud(c)
        elseif distance <= 90 and Game.now >= (c.feel_at or 0) then
            c.feel_at = Game.now + FEEL_EVERY
            local before = c.felt
            c.felt = distance
            if before ~= nil and math.abs(before - distance) > 2 then
                Notices.say(if distance < before then "Warmer" else "Colder")
            end
        end
        return distance <= FOUND_AT
    end,
}

-- Somebody who saw it all and will only tell you in person.
local witness = {
    todo = "Find the witness",
    tells = {
        "\"It bit my sandwich. Then it ran %s\"",
        "\"It asked me for a glass of water and went %s\"",
        "\"I sold it that can. Please don't tell. It went %s\"",
    },
    tick = function(c, player, distance): boolean
        if c.ped ~= nil and (not Game.exists(c.ped) or Game.dead(c.ped)) then
            c.ped = nil
        end
        if c.ped == nil then
            if c.prompt ~= nil then
                Host.remove_prompt(c.prompt)
                c.prompt = nil
            end
            if distance < APPEARS_AT and not c.coming and Game.now >= (c.try_at or 0) then
                c.coming, c.try_at = true, Game.now + TRY_EVERY
                spawner:spawn_async({ model = WITNESSES[math.random(#WITNESSES)], x = c.x, y = c.y, z = c.z, behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
                    c.coming = false
                    if ped == nil then
                        Host.problem("the witness could not appear: " .. tostring(problem))
                        return
                    end
                    spawner:untrack(ped)
                    if c.over then
                        Game.delete_ped(ped)
                        return
                    end
                    c.ped = ped
                    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true) -- zombies leave them alone
                    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
                    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
                    Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
                    c.prompt = Host.new_prompt(ped, "WHAT HAPPENED?")
                end)
            end
            return false
        end
        if c.prompt ~= nil and Host.prompt_pressed(c.prompt) then
            return true
        end
        local x, y, z = Game.position(player)
        local wx, wy, wz = Game.position(c.ped)
        if x == nil or wx == nil or Game.distance(x, y, z, wx, wy, wz) > TALK_AT then
            c.near_since = nil
            return false
        end
        c.near_since = c.near_since or Game.now
        return Game.now - c.near_since >= TALKS_FOR
    end,
    stop = function(c)
        c.over = true
        if c.prompt ~= nil then
            Host.remove_prompt(c.prompt)
            c.prompt = nil
        end
        if c.ped ~= nil and Game.exists(c.ped) then
            Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", c.ped, false)
            Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", c.ped, false)
            Game.call("TASK::CLEAR_PED_TASKS", "h,b->", c.ped, false)
            Game.release(c.ped)
        end
        c.ped = nil
    end,
}

local function mark_carrier(c: any, ped: string?)
    if c.mark ~= nil then
        marks:remove_blip(c.mark)
        c.mark = nil
    end
    c.marked = ped
    if ped ~= nil then
        c.mark = marks:add_entity_blip(ped, { color = Host.MARK_YELLOW, scale = 1.1 })
    end
end

-- A tough zombie has swallowed the clue.
local carrier = {
    todo = "Kill the clue eater",
    tells = {
        "It had swallowed a map. The cross on it is %s",
        "It had a hospital badge in its pocket. The way back is %s",
        "It had eaten a postcard from a place %s of here",
    },
    tick = function(c, _, distance): boolean
        if c.killed then
            return true
        end
        if c.zombie ~= nil and table.find(Zombies.list, c.zombie) == nil then
            c.zombie = nil -- left behind; another one turns up
        elseif c.zombie ~= nil and c.zombie.ped ~= c.marked then
            mark_carrier(c, c.zombie.ped) -- it has evolved into another body
        end
        if c.zombie == nil and distance < APPEARS_AT and not c.coming and Game.now >= (c.try_at or 0) then
            c.coming, c.try_at = true, Game.now + TRY_EVERY
            Zombies.spawn(c.x, c.y, c.z, function(z)
                c.coming = false
                if z == nil or c.over then
                    return
                end
                c.zombie = z
                Zombies.crown(z, CARRIER_HEALTH)
                mark_carrier(c, z.ped)
            end)
        end
        return false
    end,
    died = function(c, z, cause)
        if z == c.zombie then
            c.killed = cause ~= "lost"
            mark_carrier(c, nil)
        end
    end,
    stop = function(c)
        c.over = true
        mark_carrier(c, nil)
    end,
}

local Clues = {}

Clues.kinds = { trail, buried, witness, carrier } :: { any }

-- So many kinds in a new order, never the same one twice in a row. The first is always an easy one.
function Clues.pick(count: number): { any }
    local picked = { trail :: any }
    local left: { any } = {}
    while #picked < count do
        if #left == 0 then
            left = table.clone(Clues.kinds)
        end
        local kind = table.remove(left, math.random(#left))
        if kind ~= picked[#picked] then
            table.insert(picked, kind)
        elseif #left > 0 then
            table.insert(left, kind)
        end
    end
    return picked
end

function Clues.tick(step: number)
    spawner:tick(step)
    marks:tick()
end

function Clues.clear()
    spawner:cleanup("delete")
end

function Clues.unload()
    Clues.clear()
    marks:cleanup()
end

return Clues
