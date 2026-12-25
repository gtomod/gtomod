-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Puts Bob in the world near you, marks him on the map and offers his shop when you walk up to him.

local Bob = require("@/bob")
local Game = require("@/core/game")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Notices = require("@/ui/notices")
local Shop = require("@/ui/shop")
local Spots = require("@/core/spots")

local AWAY = 14.0 -- metres from you when he turns up
local LEFT_BEHIND = 90.0 -- he packs up and follows when you are this far off
local REACH = 3.5 -- metres to talk to him
local TRY_EVERY = 5.0
local FACE_EVERY = 2.0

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
local offer: Shop.Offer? = nil

local function pack_up()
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
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
    Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, 634, true) -- no chatting
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
    mark = marks:add_entity_blip(ped, { color = Host.MARK_YELLOW, scale = 1.0 })
    prompt = Host.new_prompt(ped, "BUY FROM " .. string.upper(Bob.name))
    Notices.say(Bob.name .. " is open for business")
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
    next_try = Game.now
end

function Dealer.close()
    here = false
    offer = nil
    Shop.close()
    pack_up()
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
    if talking or (prompt ~= nil and Host.prompt_pressed(prompt)) then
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
