-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Vending machines sell water and snacks for points while a mode with a shop is on. Each one has a single
-- thing left per round.

local Game = require("@/core/game")
local Host = require("@/host")
local Notices = require("@/ui/notices")

local MACHINES = {
    { model = "prop_am_vending_water_01a", does = "water" },
    { model = "prop_am_vending_soda_01a", does = "water" },
    { model = "prop_am_vending_soda_02a", does = "water" },
    { model = "prop_vendingmachine_drink", does = "water" },
    { model = "prop_am_vending_snacks_01a", does = "food" },
    { model = "prop_vendingmachine_snack", does = "food" },
}
local WORDS = { water = "WATER", food = "FOOD" }
local LOOK_EVERY = 0.5
local REACH = 2.0 -- metres
local SAME = 1.0 -- metres; a machine this close to an empty one is that one

type Machine = { ped: string, does: string, x: number, y: number, z: number }

local Pantry = {}

local near: Machine? = nil
local prompt: number? = nil
local empty: { Machine } = {}
local next_look = 0.0

local function forget()
    if prompt ~= nil then
        Host.remove_prompt(prompt)
        prompt = nil
    end
    near = nil
end

local function is_empty(x: number, y: number, z: number): boolean
    for _, e in empty do
        if Game.distance(x, y, z, e.x, e.y, e.z) < SAME then
            return true
        end
    end
    return false
end

local function find(px: number, py: number, pz: number): Machine?
    for _, machine in MACHINES do
        local object = Game.call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", px, py, pz, REACH, Host.model_hash(machine.model), 0, false)
        if Game.exists(object) then
            local x, y, z = Game.position(object)
            if x ~= nil and not is_empty(x, y, z) then
                return { ped = object, does = machine.does, x = x, y = y, z = z }
            end
        end
    end
    return nil
end

-- Every frame. `price` gives what a thing costs, `buy` tries to sell it and says whether that worked.
function Pantry.tick(player: string, price: (string) -> number, buy: (string) -> boolean)
    if near ~= nil and prompt ~= nil and Host.prompt_pressed(prompt) and buy(near.does) then
        table.insert(empty, near)
        forget()
        return
    end
    if Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    local x, y, z = Game.position(player)
    local found = if x ~= nil and not Game.in_vehicle(player) then find(x, y, z) else nil
    if found == nil then
        forget()
    elseif near == nil or near.ped ~= found.ped then
        forget()
        near = found
        prompt = Host.new_prompt(found.ped, string.format("%s: %d POINTS", WORDS[found.does], price(found.does)))
        if prompt == nil then
            Notices.say("This VISE cannot show the button for the machine")
        end
    end
end

-- Fills the machines again.
function Pantry.restock()
    table.clear(empty)
    forget()
end

return Pantry
