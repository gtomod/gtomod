-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Puts the game's own objects in the world and takes them away again.

local Game = require("@/core/game")
local Host = require("@/host")

local FIND_FOR = 5.0 -- seconds to wait for one to appear
local NEAR = 2.0 -- metres from where it was put, unless `find` is told otherwise

export type Object = { model: string, x: number, y: number, z: number, handle: string?, since: number }

local Objects = {}

-- The game does not hand over what it makes, so it has to be looked for.
function Objects.find(object: Object, within: number?): string?
    for _, mission in { true, false } do
        local handle = Game.call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", object.x, object.y, object.z, within or NEAR, Host.model_hash(object.model), 0, mission)
        if Game.exists(handle) then
            return handle
        end
    end
    return nil
end

function Objects.create(model: string, x: number, y: number, z: number): Object
    Game.call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", Host.model_hash(model), x, y, z, false)
    return { model = model, x = x, y = y, z = z, handle = nil, since = Game.now }
end

-- Every frame until it has a handle: stands it on the ground once it has appeared.
function Objects.settle(object: Object)
    if object.handle == nil and Game.now - object.since < FIND_FOR then
        object.handle = Objects.find(object)
        if object.handle ~= nil then
            Game.call("ENTITY::PLACE_ENTITY_ON_GROUND_PROPERLY", "h,b->b", object.handle, false)
        end
    end
end

function Objects.remove(object: Object)
    -- One that took so long that it was never found is looked for once more.
    local handle = object.handle or Objects.find(object)
    if handle ~= nil and Game.exists(handle) then
        local out = buffer.create(16)
        buffer.writestring(out, 0, handle, 16)
        Game.gone[handle] = true -- two of the same close together can share the one that was found
        Game.call("OBJECT::DELETE_OBJECT", "buf->", out)
    end
end

return Objects
