-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Calls into the game. A call that fails is logged once and then treated as "no answer".
-- Only use these from events, rules and menu rows; the game refuses calls made while a script loads.

local Events = require("@/core/events")
local Host = require("@/host")

local Game = {}

Game.now = 0.0 -- seconds the mod has been running
Game.NOBODY = string.rep("\0", 16)

local POPULATION_MISSION = 7
local GROUP_COP = 0xA49E591C
local WEAPON_UNARMED = 0xA2719263
local BODY_KIND = 0x4349E22B -- the game's "relax" way of falling over

-- How often these were asked for, for addons/counts.luau: what we take of the game has to be given back.
Game.tally = {
    ["MISC::_REQUEST_OUTFIT_COLLECTION"] = 0,
    ["MISC::_RELEASE_OUTFIT_COLLECTION"] = 0,
    ["MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION"] = 0,
    ["VISE::_REQUEST_MODEL_OUTFIT"] = 0,
    ["MISC::_RELEASE_OUTFIT_REQUEST"] = 0,
    ["VISE::_CREATE_OBJECT"] = 0,
    ["VISE::_CREATE_VEHICLE"] = 0,
    ["OBJECT::DELETE_OBJECT"] = 0,
    ["VEHICLE::DELETE_VEHICLE"] = 0,
} :: { [string]: number }
Game.calls = 0 -- all of them

local reported: { [string]: boolean } = {}
local gone: { [string]: boolean } = {} -- everybody we deleted
Game.gone = gone

function Game.call(name: string, signature: string, ...: any): ...any
    -- In this version of the game the handle of someone deleted still leads to where they were in memory. Asking
    -- anything about them, even whether they exist, can crash it.
    local first = ...
    if first ~= nil and gone[first] then
        return nil
    end
    Game.calls += 1
    local times = Game.tally[name]
    if times ~= nil then
        Game.tally[name] = times + 1
    end
    local result = table.pack(pcall(Host.call_native, name, signature, ...))
    if result[1] then
        return table.unpack(result, 2, result.n)
    end
    if not reported[name] then
        reported[name] = true
        Host.problem("" .. name .. " failed: " .. tostring(result[2]))
    end
    return nil
end

function Game.valid(ped: any): boolean
    return type(ped) == "string" and #ped == 16 and ped ~= Game.NOBODY
end

function Game.exists(ped: any): boolean
    return Game.valid(ped) and Game.call("ENTITY::DOES_ENTITY_EXIST", "h->b", ped) == true
end

function Game.dead(ped: string): boolean
    return Game.call("ENTITY::IS_ENTITY_DEAD", "h->b", ped) == true
end

-- From where you look, and which way.
function Game.line_of_sight(): (number?, number, number, number, number, number)
    local cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local pitch, _, heading = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    if cx == nil or pitch == nil then
        return nil, 0, 0, 0, 0, 0
    end
    return cx, cy, cz, -math.sin(heading) * math.cos(pitch), math.cos(heading) * math.cos(pitch), math.sin(pitch)
end

function Game.in_vehicle(ped: string): boolean
    return Game.call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false) == true
end

function Game.position(ped: string): (number?, number, number)
    local x, y, z = Game.call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    return x, y or 0.0, z or 0.0
end

function Game.distance(ax: number, ay: number, az: number, bx: number, by: number, bz: number): number
    return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2)
end

function Game.kill(ped: string, killer: string)
    Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", ped, 0, killer, false, false)
end

-- Takes health from someone, with `by` as the one who did it.
function Game.damage(ped: string, amount: number, by: string)
    Game.call("PED::APPLY_DAMAGE_TO_PED", "h,i32,i32,h,b,u32->", ped, math.floor(amount), 0, by, false, WEAPON_UNARMED)
end

-- Off their feet for a moment.
function Game.knock_over(ped: string, ms: number)
    local request = buffer.create(128)
    buffer.writeu32(request, 0, BODY_KIND)
    buffer.writei32(request, 4, ms)
    buffer.writei32(request, 8, ms + 700)
    Game.call("PED::_REQUEST_RAGDOLL_FOR_PED", "h,buf->b", ped, request)
end

function Game.delete_ped(ped: string)
    Game.kept[ped] = nil
    if Game.exists(ped) then
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        local handle = buffer.create(16)
        buffer.writestring(handle, 0, ped, 16)
        gone[ped] = true
        Game.call("PED::DELETE_PED", "buf->", handle)
    end
end

-- People of the street who are ours for as long as something has hold of them. The game tells its own people what to do and
-- updates those further away less often, and then they do not follow a movement they are asked for.
local borrowed: { [string]: boolean } = {}

function Game.borrow(ped: string)
    if Game.exists(ped) and Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", ped) ~= true then
        borrowed[ped] = true
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
    end
end

-- Somebody has become ours for good.
function Game.keep_borrowed(ped: string)
    borrowed[ped] = nil
end

-- Bodies that stay ours, so that nobody else gives them back while the bodies add-on still asks about them.
Game.kept = {} :: { [string]: boolean }

-- Gives a body back to the game to clean up.
function Game.release(ped: string)
    if not Game.kept[ped] and Game.exists(ped) then
        local handle = buffer.create(16)
        buffer.writestring(handle, 0, ped, 16)
        Game.call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle)
    end
end

-- Nothing for anybody who was not borrowed.
function Game.give_back(ped: string)
    if borrowed[ped] then
        borrowed[ped] = nil
        Game.release(ped)
    end
end

function Game.give_all_back()
    for ped in table.clone(borrowed) do
        Game.give_back(ped)
    end
end

-- Where a point in the world is on the screen, from 0 to 1, or nil when it is off screen.
function Game.on_screen(x: number, y: number, z: number): (number?, number)
    local across, down = buffer.create(8), buffer.create(8)
    if Game.call("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b", x, y, z, across, down) ~= true then
        return nil, 0
    end
    return buffer.readf32(across, 0), buffer.readf32(down, 0)
end

-- Sitting, leaning or otherwise busy with something the game gave them to do on the spot.
function Game.is_settled(ped: string): boolean
    return Game.call("PED::IS_PED_USING_ANY_SCENARIO", "h,b->b", ped, true) == true
end

function Game.is_cop(ped: string): boolean
    return Game.call("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", ped) == GROUP_COP
end

function Game.make_cop(ped: string)
    Game.call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", ped, GROUP_COP)
end

-- Takes every gun away, those in a holster too.
function Game.disarm(ped: string)
    Game.call("PED::_REMOVE_PED_ACTIVE_ITEM", "h,b,b->", ped, true, true)
    for carried = 1, 3 do -- the game's three kinds: special, small and long
        Game.call("WEAPON::_REMOVE_ALL_PED_WEAPONS_OF_CATEGORY", "h,i32,u32->", ped, carried, 0)
    end
    Game.call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", ped, WEAPON_UNARMED, true, 0, false, false, 0)
end

function Game.fight(ped: string, target: string)
    Game.call("TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", ped, target, 0, 16, 0, 0)
    Game.call("PED::SET_PED_KEEP_TASK", "h,b->", ped, true)
end

-- Gets someone who is_settled up and running from a threat. `now` skips getting up properly.
function Game.scare_up(ped: string, threat: string, now: boolean)
    if now then
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
    else
        local x, y, z = Game.position(threat)
        if x ~= nil then
            Game.call("PED::SET_PED_SHOULD_PLAY_FLEE_SCENARIO_EXIT", "h,v3,i32->b", ped, x, y, z, 0)
        end
    end
    Game.call("TASK::TASK_FLEE_PED", "h,h,i32,u64->", ped, threat, 0, 0)
end

-- Bodies that are only there for something of theirs to be seen, such as an arm on the ground. They are nobody: not to be
-- bitten or turned, whoever they look like. That they are ours isn't enough, for police of the game's script are that too.
local nobodies: { [string]: boolean } = {}
-- For the game each of them is still a living person, and the police shot at the place where one was. So they are in a group that
-- nobody has anything against, and their hands are empty: what a policeman carries hung in the air beside his arm.
local GROUP_NOBODY = Host.hash("GTO_NOBODY")
local RESPECT = 1
local NOBODIES_EVERY = 1.0 -- seconds; clothes can bring a gun along
local spare: () -> ()
local nobody_group, nobodies_at, nobodies_told = false, 0.0, 0

local function tell_of_nobody(text: string)
    nobodies_told += 1
    if nobodies_told <= 20 then
        Host.log("nobody: " .. text)
    end
end

local function leave_alone(ped: string)
    if not nobody_group then
        nobody_group = true
        Game.call("PED::ADD_RELATIONSHIP_GROUP", "u32,buf->b", GROUP_NOBODY, buffer.create(16))
        Game.call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "u32,u32,u32->", RESPECT, GROUP_NOBODY, GROUP_COP)
        Game.call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "u32,u32,u32->", RESPECT, GROUP_COP, GROUP_NOBODY)
    end
    if Game.call("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", ped) ~= GROUP_NOBODY then
        Game.call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", ped, GROUP_NOBODY)
    end
    local gun = Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", ped)
    if type(gun) == "number" and gun ~= 0 and gun ~= WEAPON_UNARMED then
        tell_of_nobody(string.format("one of our hidden bodies had 0x%08X in its hand, it is taken away", gun))
        Game.disarm(ped)
    end
end

function Game.make_nobody(ped: string)
    nobodies[ped] = true
    Game.disarm(ped) -- also what it carries without having it in its hand
    leave_alone(ped)
    Events.fire("nobody", ped)
end

Events.on("tick", function()
    if Game.now < nobodies_at then
        return
    end
    nobodies_at = Game.now + NOBODIES_EVERY
    for ped in nobodies do
        if Game.exists(ped) then
            leave_alone(ped)
        else
            nobodies[ped] = nil
        end
    end
    if next(nobodies) ~= nil then
        spare()
    end
end)

function Game.is_nobody(ped: string): boolean
    return nobodies[ped] == true
end

-- An ordinary living person on foot. Story characters and anyone another script owns are left alone,
-- except police, who often belong to the game's own police script.
function Game.is_bystander(ped: string, player: string): boolean
    return ped ~= player
        and not nobodies[ped]
        and Game.exists(ped)
        and not Game.dead(ped)
        and Game.call("PED::IS_PED_HUMAN", "h->b", ped) == true
        and Game.call("PED::IS_PED_A_PLAYER", "h->b", ped) ~= true
        and (borrowed[ped] or Game.call("ENTITY::GET_ENTITY_POPULATION_TYPE", "h->u32", ped) ~= POPULATION_MISSION)
        and (borrowed[ped] or Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", ped) ~= true or Game.is_cop(ped))
        and not Game.in_vehicle(ped)
end

-- The game answers with a pointer to a list it owns: a u32 count at +0x08 and 16-byte handles
-- from +0x28. The list is only good until the next frame, so it is copied straight away.
function Game.add_people_near(ped: string, into: { [string]: boolean })
    local out = buffer.create(16)
    Game.call("PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", ped, out, -1)
    local address = buffer.readu32(out, 4) * 4294967296 + buffer.readu32(out, 0)
    if address < 0x10000 then
        return
    end
    local head = Host.read_memory(address, 0x28)
    if head == nil then
        return
    end
    local count = math.min(buffer.readu32(head, 0x08), 64)
    if count == 0 or buffer.readu32(head, 0x10) ~= 16 then
        return
    end
    local list = Host.read_memory(address + 0x28, count * 16)
    if list == nil then
        return
    end
    for i = 0, count - 1 do
        local handle = buffer.readstring(list, i * 16, 16)
        if Game.valid(handle) and not nobodies[handle] then
            into[handle] = true
        end
    end
end

-- Whoever near you is after one of our hidden bodies is told to stop.
spare = function()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    local near: { [string]: boolean } = {}
    Game.add_people_near(player, near)
    for officer in near do
        if Game.exists(officer) and not Game.dead(officer) and Game.is_cop(officer) then
            for ped in nobodies do
                if Game.call("PED::IS_PED_IN_COMBAT", "h,h->b", officer, ped) == true then
                    Game.call("TASK::CLEAR_PED_TASKS", "h,b->", officer, false)
                    tell_of_nobody("an officer was after one of our hidden bodies, and is told to stop")
                    break
                end
            end
        end
    end
end

local hidden, hidden_until = false, -1.0
-- Whether the game shows a loading screen or a black one, looked at twice a second.
function Game.screen_hidden(): boolean
    if Game.now >= hidden_until or Game.now < hidden_until - 1 then
        hidden_until = Game.now + 0.5
        hidden = Game.call("DLC::GET_IS_LOADING_SCREEN_ACTIVE", "->b") == true or Game.call("CAMERA::IS_SCREEN_FADED_OUT", "->b") == true
    end
    return hidden
end

return Game
