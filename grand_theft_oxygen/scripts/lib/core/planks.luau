-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Nails wooden planks across a door or window. It feels for the wall, the glass or the closed door in front of you, or for
-- both sides of an open doorway, and works out from the size of the model how a plank has to be turned to lie across it.

local Game = require("@/core/game")
local Host = require("@/host")
local Objects = require("@/core/objects")
local Settings = require("@/core/settings")

local MODELS = { "prop_am_wood_plank_01a", "prop_am_wood_plank_01b", "prop_am_wood_plank_ky35_01a", "prop_am_wood_plank_ky35_02a", "prop_am_ld_mission_plank_01a", "prop_am_wood_plank_ky35_01b" }
local SHORTEST, LONGEST = 1.1, 3.2 -- metres that a plank may be long
local BROADEST, THICKEST = 0.45, 0.16
local GOOD_LENGTH = 1.8 -- a door and a bit
local REACH = 1.7 -- metres in front of you
local STEP = 0.1
local TO_THE_SIDE = 1.3 -- metres from the middle to a side of an open doorway
local NARROWEST = 0.6
local OFF_THE_WALL = 0.03
local OPEN_SPOT = 1.1 -- metres in front of you when there is nothing to nail them to
local LOWEST, HIGHEST = -0.55, 0.8 -- from the middle of your body
local CROOKED = 0.09 -- radians at most, one way and then the other
local ANYTHING = 1 + 16 + 64 -- the world, objects and glass
local SOLID_GLASS = 4
local FOUND_WITHIN = 0.15
local FALLS_AFTER, FALLS = 0.5, 1.2 -- seconds after which one may have dropped, and metres from its place to look for it then
local FIND_FOR = 5.0

export type Plank = { object: Objects.Object, turn: { number }, x: number, y: number, z: number }
type Wood = { model: string, size: { number }, middle: { number }, long: number, thin: number, broad: number }

local cfg = Settings.values
local wood: Wood? = nil
local Planks = {}

local function each_model(fn: (any) -> ())
    for _, model in MODELS do
        local hash = Host.model_hash(model)
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", hash) == true then
            fn(hash)
        end
    end
end

-- Their sizes are only known once they are loaded, so ask early.
function Planks.load()
    wood = nil
    each_model(function(hash)
        Game.call("STREAMING::REQUEST_MODEL", "u64->", hash)
    end)
end

function Planks.unload()
    each_model(function(hash)
        Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", hash)
    end)
end

-- The plank that is closest to a good length.
local function choose(): Wood?
    if wood ~= nil then
        return wood
    end
    local off = math.huge
    for _, model in MODELS do
        local hash = Host.model_hash(model)
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", hash) ~= true or Game.call("STREAMING::HAS_MODEL_LOADED", "u64->b", hash) ~= true then
            continue
        end
        local low, high = buffer.create(16), buffer.create(16)
        Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", hash, low, high)
        local size, middle, order = {}, {}, { 1, 2, 3 }
        for axis = 1, 3 do
            local a, b = buffer.readf32(low, axis * 4 - 4), buffer.readf32(high, axis * 4 - 4)
            size[axis], middle[axis] = b - a, (a + b) / 2
        end
        table.sort(order, function(a, b)
            return size[a] < size[b]
        end)
        local thin, broad, long = order[1], order[2], order[3]
        Host.log(string.format("planks: %s is %.2f by %.2f by %.2f m", model, size[1], size[2], size[3]))
        if size[long] >= SHORTEST and size[long] <= LONGEST and size[broad] <= BROADEST and size[thin] <= THICKEST and size[thin] > 0 and math.abs(size[long] - GOOD_LENGTH) < off then
            off = math.abs(size[long] - GOOD_LENGTH)
            wood = { model = model, size = size, middle = middle, long = long, thin = thin, broad = broad }
        end
    end
    return wood
end

-- Where a line first meets something, and which way that faces.
local function feel(player: string, x: number, y: number, z: number, dx: number, dy: number, far: number): (number?, number, number)
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", x, y, z, x + dx * far, y + dy * far, z, ANYTHING, player, SOLID_GLASS)
    if type(test) ~= "number" or test == 0 then
        return nil, 0, 0
    end
    local hit, at, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    if Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, at, normal, entity, false) ~= 2 or buffer.readi32(hit, 0) == 0 then
        return nil, 0, 0
    end
    local away = (buffer.readf32(at, 0) - x) * dx + (buffer.readf32(at, 4) - y) * dy
    return math.clamp(away, 0, far), buffer.readf32(normal, 0), buffer.readf32(normal, 4)
end

-- The middle of the place to board up, and the way it is looked at.
local function opening(player: string, x: number, y: number, z: number, fx: number, fy: number): (number, number, number, number, string)
    local away, nx, ny = feel(player, x, y, z, fx, fy, REACH)
    if away ~= nil then
        local flat = math.sqrt(nx * nx + ny * ny)
        if flat > 0.7 and -(nx * fx + ny * fy) / flat > 0.5 then -- square to the wall, not to you
            return x + fx * away, y + fy * away, -nx / flat, -ny / flat, "on something solid"
        end
        return x + fx * away, y + fy * away, fx, fy, "on something solid"
    end
    local rx, ry = fy, -fx
    for i = 3, math.floor(REACH / STEP) do
        local px, py = x + fx * i * STEP, y + fy * i * STEP
        local right = feel(player, px, py, z, rx, ry, TO_THE_SIDE)
        local left = if right ~= nil then feel(player, px, py, z, -rx, -ry, TO_THE_SIDE) else nil
        if right ~= nil and left ~= nil and right + left >= NARROWEST then
            local aside = (right - left) / 2
            return px + rx * aside, py + ry * aside, fx, fy, "in a doorway"
        end
    end
    return x + fx * OPEN_SPOT, y + fy * OPEN_SPOT, fx, fy, "in the open"
end

local function cross(a: { number }, b: { number }): { number }
    return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
end

-- How to turn a model so that its long side lies along `along` and its thin side points along `into`: about x, y and z in
-- radians, as the game takes them (first about y, then x, then z). Also where its axes end up.
function Planks.turn(long: number, thin: number, along: { number }, into: { number }): ({ number }, { { number } })
    local axes: { { number } } = { {}, {}, {} }
    axes[long], axes[thin] = along, into
    local broad = 6 - long - thin
    local a, b = broad % 3 + 1, (broad + 1) % 3 + 1
    axes[broad] = cross(axes[a], axes[b])
    local ax, ay, az = axes[1], axes[2], axes[3]
    local pitch = math.asin(math.clamp(ay[3], -1, 1))
    if math.abs(ay[3]) > 0.9999 then -- standing on end: turning about y and about z is the same then
        return { pitch, 0, math.atan2(ax[2], ax[1]) }, axes
    end
    return { pitch, math.atan2(-ax[3], az[3]), math.atan2(-ay[1], ay[2]) }, axes
end

-- Puts them up in front of you. Returns them and where they are, or nothing when the game has no plank that fits.
function Planks.put_up(player: string, x: number, y: number, z: number, heading: number): ({ Plank }?, number, number)
    local w = choose()
    if w == nil then
        return nil, 0, 0
    end
    local cx, cy, fx, fy, how = opening(player, x, y, z, -math.sin(heading), math.cos(heading))
    local planks: { Plank } = {}
    local many = cfg.house_planks
    for i = 1, many do
        local up = if many == 1 then 0.2 else LOWEST + (HIGHEST - LOWEST) * (i - 1) / (many - 1)
        local tilt = (if i % 2 == 0 then -1 else 1) * CROOKED * (0.4 + 0.6 * math.random())
        -- A model that is long along x and thin along z would be on end here, where a tilt is easily read wrong.
        if w.broad == 2 then
            tilt = 0
        end
        local along = { fy * math.cos(tilt), -fx * math.cos(tilt), math.sin(tilt) }
        local turn, axes = Planks.turn(w.long, w.thin, along, { fx, fy, 0 })
        local out = OFF_THE_WALL + w.size[w.thin] / 2 + (i % 2) * 0.01
        local spot = { cx - fx * out, cy - fy * out, z + up }
        for axis = 1, 3 do -- the game places a model by its own zero point, which need not be its middle
            for n = 1, 3 do
                spot[n] -= axes[axis][n] * w.middle[axis]
            end
        end
        table.insert(planks, { object = Objects.create(w.model, spot[1], spot[2], spot[3]), turn = turn, x = spot[1], y = spot[2], z = spot[3] })
    end
    Host.log(string.format("safehouse: %d planks %s, %s", many, how, w.model))
    return planks, cx, cy
end

-- Every frame until each has appeared: turns it, and keeps it where it is.
function Planks.fix(planks: { Plank })
    for _, plank in planks do
        local object = plank.object
        if object.handle == nil and Game.now - object.since < FIND_FOR then
            local handle = Objects.find(object, if Game.now - object.since > FALLS_AFTER then FALLS else FOUND_WITHIN)
            for _, other in planks do
                if other.object.handle == handle then
                    handle = nil -- that one has its place already
                    break
                end
            end
            if handle ~= nil then
                object.handle = handle
                Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", handle, true)
                Game.call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", handle, plank.turn[1], plank.turn[2], plank.turn[3], 2, true)
                Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", handle, plank.x, plank.y, plank.z, false, false, false, 0.0)
            end
        end
    end
end

function Planks.take_down(planks: { Plank })
    for _, plank in planks do
        Objects.remove(plank.object)
    end
end

return Planks
