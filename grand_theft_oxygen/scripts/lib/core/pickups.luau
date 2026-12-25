-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Things lying about for you to walk over. Each one gives off a little cloud and has a mark on the map.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Objects = require("@/core/objects")
local Puffs = require("@/ui/puffs")

local REACH = 2.0 -- metres
local HEIGHT = 3.0 -- metres up or down that still count as the same floor
local SEEN_FROM = 60.0
local APPEARS_AT = 60.0 -- the object is only made this close to you, because further off the ground may not be there
local LOOK_EVERY = 0.1
local PUFF_EVERY = 0.4

export type Pickup = {
    x: number,
    y: number,
    z: number,
    model: string?, -- without one there is only its cloud, and what the caller draws
    color: { number }, -- of its cloud
    on_map: { color: number, scale: number }?, -- its mark, in place of the usual one
    unmarked: boolean?, -- true: none at all
    on_take: (Pickup) -> boolean, -- false leaves it lying there
    object: Objects.Object?,
    mark: number?,
}

local Pickups = {}

local list: { Pickup } = {}
local marks = Host.new_map_marks()
local next_look = 0.0
local next_puff = 0.0

-- Needs x, y, z (on the ground), color and on_take, and mostly a model.
function Pickups.add(spec: any): Pickup
    local p = table.clone(spec) :: Pickup
    if not p.unmarked then
        p.mark = marks:add_coord_blip(p.x, p.y, p.z, p.on_map or { color = Host.MARK_YELLOW, scale = 0.9 })
    end
    table.insert(list, p)
    return p
end

function Pickups.remove(p: Pickup)
    local at = table.find(list, p)
    if at == nil then
        return
    end
    table.remove(list, at)
    if p.mark ~= nil then
        marks:remove_blip(p.mark)
    end
    if p.object ~= nil then
        Objects.remove(p.object)
    end
end

function Pickups.clear()
    for i = #list, 1, -1 do
        Pickups.remove(list[i])
    end
end

Events.on("tick", function()
    marks:tick()
    if #list == 0 then
        return
    end
    for _, p in list do
        if p.object ~= nil then
            Objects.settle(p.object)
        end
    end
    if Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local puff = Game.now >= next_puff
    if puff then
        next_puff = Game.now + PUFF_EVERY
    end
    for _, p in table.clone(list) do
        local flat = Game.distance(x, y, 0, p.x, p.y, 0)
        if p.model ~= nil and p.object == nil and flat < APPEARS_AT then
            p.object = Objects.create(p.model :: string, p.x, p.y, p.z)
        end
        if puff and flat < SEEN_FROM then
            Puffs.add({ x = p.x, y = p.y, z = p.z + 0.4, size = 0.6, thick = 0.8, color = p.color })
        end
        if flat <= REACH and math.abs(z - p.z) <= HEIGHT and not Game.dead(player) and p.on_take(p) then
            Pickups.remove(p)
        end
    end
end)
Events.on("ended", Pickups.clear)
Events.on("unload", function()
    Pickups.clear()
    marks:cleanup()
end)

return Pickups
