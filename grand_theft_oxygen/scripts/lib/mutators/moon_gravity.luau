-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Low gravity. The game only knows on and off, so this pushes back against it while someone is in the air. There
-- is nothing to put back afterwards.

local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Zombies = require("@/core/zombies")

local LIFT = 7.0 -- metres a second gained back every second, out of the 9.8 that gravity takes
local FASTEST_UP = 6.0 -- it never pushes anyone above this
local HOP = 4.0
local HOP_FROM, HOP_TO = 1.5, 3.5 -- seconds between a zombie's hops

local hop_at: { [string]: number } = {}

local function velocity(entity: string): (number?, number, number)
    local x, y, z = Game.call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", entity, -1)
    return x, y or 0, z or 0
end

local function float(entity: string, step: number)
    if Game.call("ENTITY::IS_ENTITY_IN_AIR", "h->b", entity) ~= true then
        return
    end
    local x, y, z = velocity(entity)
    if x ~= nil and z < FASTEST_UP then
        Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", entity, x, y, z + LIFT * step)
    end
end

local function hop(z: Zombies.Zombie)
    local at = hop_at[z.ped]
    if at == nil or Game.now >= at then
        hop_at[z.ped] = Game.now + HOP_FROM + math.random() * (HOP_TO - HOP_FROM)
        if at ~= nil and z.target ~= nil and Game.now >= z.still_until and not Grab.is_holding(z.ped) then
            local x, y = velocity(z.ped)
            if x ~= nil then
                Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", z.ped, x, y, HOP)
            end
        end
    end
end

return {
    tick = function(step: number)
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(player) then
            local vehicle = if Game.in_vehicle(player) then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else nil
            float(if Game.valid(vehicle) then vehicle else player, step)
        end
        for _, z in Zombies.list do
            if Game.exists(z.ped) and not Game.dead(z.ped) then
                hop(z)
                float(z.ped, step)
            end
        end
    end,
    stop = function()
        table.clear(hop_at)
    end,
}
