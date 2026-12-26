-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: break a window from inside and clean air pours in for a while.
--
-- The game does not say when glass breaks. So while you are indoors with a gun up, this keeps a line of
-- sight in mind; when you have fired and that same line suddenly reaches further, what was in the way broke.

local Events = require("@/core/events")
local FreshAir = require("@/core/joined")("core/fresh_air")
local Game = require("@/core/game")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/settings")

local EVERY = 0.15 -- seconds between looks
local FURTHEST = 25.0 -- metres
local OPENED = 1.5 -- how much further the line has to reach
local AFTER_SHOT = 0.4 -- seconds to give the glass to fall
local REACH = 7.0
local LASTS = 45.0
local APART = 4.0 -- metres between two broken windows
local HITS = 1 + 16 + 64 -- the world, objects and glass; not people or cars
local KEEP_GLASS = 4 -- the game's option for lines that stop at glass

Settings.switch({ tab = "Air", key = "windows", label = "Broken windows let air in", help = "Shoot out a window while you are inside. Zombies near it weaken fast.", default = true })

type Line = { x: number, y: number, z: number, dx: number, dy: number, dz: number, reach: number }

local cfg = Settings.values
local line: Line? = nil -- the last one looked along
local shot_at = -100.0
local next_look = 0.0
local broken: { { x: number, y: number, z: number, at: number } } = {}

-- How far the way is clear, up to FURTHEST. Nil when the game gives no answer.
local function look(player: string, x: number, y: number, z: number, dx: number, dy: number, dz: number): number?
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", x, y, z, x + dx * FURTHEST, y + dy * FURTHEST, z + dz * FURTHEST, HITS, player, KEEP_GLASS)
    if type(test) ~= "number" or test == 0 then
        return nil
    end
    local hit, at, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    if Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, at, normal, entity, false) ~= 2 then
        return nil
    end
    if buffer.readi32(hit, 0) == 0 then
        return FURTHEST
    end
    return Game.distance(x, y, z, buffer.readf32(at, 0), buffer.readf32(at, 4), buffer.readf32(at, 8))
end

local function indoors(ped: string): boolean
    local interior = Game.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped)
    return type(interior) == "number" and interior ~= 0
end

local function let_in(old: Line)
    local x, y, z = old.x + old.dx * old.reach, old.y + old.dy * old.reach, old.z + old.dz * old.reach
    for i = #broken, 1, -1 do
        local b = broken[i]
        if Game.now - b.at > LASTS then
            table.remove(broken, i)
        elseif Game.distance(x, y, z, b.x, b.y, b.z) < APART then
            return
        end
    end
    table.insert(broken, { x = x, y = y, z = z, at = Game.now })
    FreshAir.open(x, y, z, REACH, LASTS)
    Host.log("a window broke")
    Notices.say("Fresh air is coming in")
end

Events.on("tick", function()
    if not cfg.windows or Outbreak.phase == "off" then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    if Game.call("PED::IS_PED_SHOOTING", "h->b", player) == true then
        shot_at = Game.now
    end
    if Game.now < next_look then
        return
    end
    next_look = Game.now + EVERY
    if not indoors(player) then
        line = nil
        return
    end
    if line ~= nil and Game.now - shot_at < AFTER_SHOT then
        local reach = look(player, line.x, line.y, line.z, line.dx, line.dy, line.dz)
        if reach ~= nil and reach > line.reach + OPENED then
            let_in(line)
            line = nil
        end
        return
    end
    local x, y, z = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local pitch, _, heading = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    line = nil
    if x == nil or pitch == nil then
        return
    end
    local dx, dy, dz = -math.sin(heading) * math.cos(pitch), math.cos(heading) * math.cos(pitch), math.sin(pitch)
    local reach = look(player, x, y, z, dx, dy, dz)
    if reach ~= nil and reach < FURTHEST then
        line = { x = x, y = y, z = z, dx = dx, dy = dy, dz = dz, reach = reach }
    end
end)
Events.on("ended", function()
    line = nil
    table.clear(broken)
end)

return true
