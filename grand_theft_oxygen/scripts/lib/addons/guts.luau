-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: shots in the belly, blades and explosions tear it open, in the Gruesome look with Blood on Gory. The wound stays on the zombie, which
-- keeps coming. In some a broken rib sticks out. One that lies on the ground with an open belly has its guts beside it.
-- Off until the player switches it on.
--
-- The wound and the guts are models of our own, which the setup builds from a prop of the player's own game. Where they
-- are missing nothing tears, and all else stays as it is. The wound is a hollow of its own that sits on the clothes. Where
-- the player wants it and the game allows it, the body gives way and it lies inside (core/hollows.luau).
--
-- Never from a child, see core/body_parts.luau. After an idea of Enhanced Gore by HowardTW (MIT).

local Bleeds = require("@/core/joined")("core/bleeds")
local Bodies = require("@/core/joined")("core/body_parts")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Heads = require("@/core/heads")
local Hits = require("@/core/hits")
local Holes = require("@/core/joined_2")("core/holes")
local Hollows = require("@/core/joined_2")("core/hollows")
local Host = require("@/host")
local Objects = require("@/core/joined_2")("core/objects")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")
require("@/core/joined_2")("core/wound_colors") -- or they can stay gray
require("@/core/joined_2")("core/landed") -- which says where a shot really landed

-- Metres. The wound faces ahead, and its middle is on the skin. The guts start at the body and go ahead from there.
local WOUND, WOUND_RIB, PILE = "gto_torn_belly", "gto_torn_belly_rib", "gto_guts"
local MODELS = { WOUND, WOUND_RIB, PILE }

local FULL = 100000
local SHOT_EVERY = 0.05 -- seconds; core/landed.luau already tells each shot only once
local MOST_OPEN = 8 -- bodies with a wound at once, or as many as may have flesh in a hole; the oldest loses it first
local ON_WITHIN, ON_DEAD_WITHIN = 4.0, 9.0 -- seconds in which the wound has to be on, or it is left out; a dead one falls first
local TIDY = 10.0 -- and in which one that came too late is still taken away
local OFF, TURNED = 0.10, 40 -- metres and degrees: a wound further off than that is put on again
local CHECK_EVERY, AGAIN = 1.0, 3 -- seconds, and how often at most
local LOOK_EVERY = 0.25
local LOOK_FOR_MODELS = 3.0 -- VISE adds them some seconds after the start
local LIES_STILL, MOVES = 3, 0.04 -- looks in a row in which it must not move further than so many metres
local FOUND_WITHIN = 0.3 -- metres
local LOGGED = 150

local FRONT, UP = 0.19, 0.15 -- where the wound goes, ahead of the hips and up from them, as the body itself is turned
local ALONG = 0.22 -- how far the belly is on the way from the hips to the neck
local BESIDE = 0.12 -- from the middle of a body that lies to where the guts start
local POOL = 0.45 -- the blood under the guts
-- The wound turns with this bone. The first one that the game knows by its name; otherwise VISE looks for the nearest.
local SPINE = { "SKEL_Spine1", "SKEL_Spine2", "SKEL_Spine0", "SKEL_Spine3" }

local FLESH_SIZE, BLOOD_SIZE = 0.3, 0.9

local COMES, DIES = "It keeps coming", "Kills it"

Settings.switch({ tab = "Guts", key = "guts", label = "Bellies tear open", help = "From shots. Only in the Gruesome look with Blood on Gory.", default = false })
Settings.number({ tab = "Guts", key = "gut_shots", label = "Shots to tear one", help = "In the belly. A shotgun counts double.", unit = "", default = 3, min = 1, max = 10, step = 1, presets = { 1, 2, 3, 5, 8 } })
Settings.switch({ tab = "Guts", key = "gut_blades", label = "Blades tear one too", help = "Of the dead as well.", default = true })
Settings.number({ tab = "Guts", key = "gut_stabs", label = "Stabs to tear one", help = "With a knife, a machete or a cleaver.", unit = "", default = 2, min = 1, max = 10, step = 1, presets = { 1, 2, 3, 5 } })
Settings.switch({ tab = "Guts", key = "gut_blasts", label = "Explosions tear one too", help = "Of whoever is close to one.", default = true })
Settings.choice({ tab = "Guts", key = "gut_kills", label = "A torn belly", help = "What it does to a zombie.", default = COMES, options = { COMES, DIES } })
Settings.number({ tab = "Guts", key = "gut_rib", label = "A rib sticks out", help = "In how many of the wounds.", unit = "%", default = 35, min = 0, max = 100, step = 5, presets = { 0, 20, 35, 50, 100 } })
Settings.switch({ tab = "Guts", key = "gut_ground", label = "Guts on the ground", help = "Beside one that lies there with its belly open.", default = true })
Settings.number({ tab = "Guts", key = "gut_fallen", label = "Torn open when it dies", help = "How many of the zombies that are killed, wherever they were hit.", unit = "%", default = 15, min = 0, max = 100, step = 5, presets = { 0, 15, 30, 50, 100 } })
Settings.number({ tab = "Guts", key = "gut_stays", label = "They lie there for", help = "Guts on the ground.", unit = " s", default = 60, min = 10, max = 300, step = 10, presets = { 30, 60, 120, 300 } })
Settings.number({ tab = "Guts", key = "gut_most", label = "Most on the ground", help = "Then the oldest ones go.", unit = "", default = 10, min = 1, max = 30, step = 1, presets = { 4, 10, 20, 30 } })
Settings.number({ tab = "Guts", key = "gut_out", label = "How far a wound sticks out", help = "More if clothes hide it, less if it floats.", unit = " cm", default = 0, min = -6, max = 10, step = 1, presets = { -2, 0, 2, 5 } })
Settings.number({ tab = "Guts", key = "gut_up", label = "How high it sits", help = "From where the belly is.", unit = " cm", default = 0, min = -15, max = 15, step = 1, presets = { -5, 0, 5 } })
Settings.number({ tab = "Guts", key = "gut_side", label = "How far to the side", help = "Above 0 is to its own right.", unit = " cm", default = 0, min = -15, max = 15, step = 1, presets = { -5, 0, 5 } })
Settings.number({ tab = "Guts", key = "gut_turn", label = "Which way it faces", help = "0 is straight ahead, above 0 is to its own left.", unit = " degrees", default = 0, min = -180, max = 180, step = 5, presets = { -90, 0, 90, 180 } })
Settings.switch({ tab = "Guts", key = "gut_spray", label = "Blood and flesh fly", help = "When a belly tears open.", default = true })

type Open = {
    z: any,
    ped: string,
    prop: any?, -- the wound, until it is known that it does not get on
    at: number,
    settled: boolean,
    painted: boolean,
    spilled: boolean,
    x: number?,
    y: number?,
    still: number, -- looks in a row in which it lay still
    check_at: number,
    again: number, -- how often the wound was put on again
    rests: Bodies.Settled,
}
type Lying = { object: Objects.Object, at: number, heading: number }

local cfg = Rules.values
local shots: { [any]: { ped: string, count: number, at: number } } = {}
local stabs: { [string]: number } = {} -- by body
local torn: { [string]: boolean } = {} -- by body: once is enough
local open: { Open } = {}
local leaving: { { prop: any, ped: string, gone_at: number } } = {}
local lying: { Lying } = {}
local here: { [string]: boolean } = {} -- the models that this game has
local looked_for_models = -math.huge
local next_look, lines = 0.0, 0

-- Whether any belly can tear: from hits on it, or below a shotgun's hole.
local function wanted(): boolean
    return cfg.guts or (cfg.hole and cfg.hole_guts > 0)
end

local function note(text: string)
    lines += 1
    if lines <= LOGGED then
        Host.log("guts: " .. text)
    end
end

Settings.info({
    tab = "Guts",
    key = "guts_state",
    label = "Models",
    help = "The wound and the guts, which the setup of the characters builds.",
    has_help = true,
    text = function()
        return if here[WOUND] and here[PILE] then "Ready" elseif not wanted() then "Switch it on first" elseif looked_for_models < 0 then "Once a zombie comes" else "Not in this game"
    end,
})

-- Asked for early, or the first belly would have nothing to show.
local function ask_for_everything()
    if Game.now - looked_for_models >= LOOK_FOR_MODELS then
        looked_for_models = Game.now
        for _, model in MODELS do
            if not here[model] and Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
                here[model] = true
                Game.call("STREAMING::REQUEST_MODEL", "u64->", Host.model_hash(model))
                note(model .. " is there")
            end
        end
    end
    Bleeds.ask("guts")
end

local function let_go_of_everything()
    for model in here do
        Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Host.model_hash(model))
    end
    table.clear(here)
    Bleeds.let_go("guts")
end

-- On the ground ---------------------------------------------------------------------------------------

local function take_away(one: Lying)
    local object = one.object
    if object.handle == nil then
        object.handle = Objects.find(object, FOUND_WITHIN)
    end
    if object.handle ~= nil then
        Objects.remove(object)
    end
end

-- Beside the body, on the side that the belly faces.
local function spill(one: Open)
    one.spilled = true
    local _, _, z = Game.position(one.ped)
    local above = Game.call("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", "h,b->f32", one.ped, false)
    local hips, neck = Bodies.trunk(one.ped)
    if not here[PILE] or z == nil or hips == nil or neck == nil or type(above) ~= "number" or above < -1 or above > 2.5 then
        return -- in the air, or nobody knows where the ground is
    end
    local along_x, along_y = neck.x - hips.x, neck.y - hips.y
    local long = math.sqrt(along_x * along_x + along_y * along_y)
    local out_x, out_y = 0.0, 1.0
    if long > 0.05 then
        out_x, out_y = -along_y / long, along_x / long
    end
    local bx, by = Game.position(one.ped)
    local fx, fy = Game.call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", one.ped, 0.0, 1.0, 0.0)
    if type(fx) == "number" and type(fy) == "number" and bx ~= nil and (fx - bx) * out_x + (fy - by) * out_y < 0 then
        out_x, out_y = -out_x, -out_y
    end
    local x = hips.x + (neck.x - hips.x) * ALONG + out_x * BESIDE
    local y = hips.y + (neck.y - hips.y) * ALONG + out_y * BESIDE
    while #lying >= cfg.gut_most do
        take_away(table.remove(lying, 1) :: Lying)
    end
    if cfg.gut_spray then
        Game.call("GRAPHICS::_ADD_BLOOD_POOL_AT_COORDS_WITH_PARAMS", "v3,f32,f32,f32,b,f32,b->", x + out_x * 0.15, y + out_y * 0.15, z - above, POOL, POOL, 0.0, true, 1.0, false)
    end
    table.insert(lying, { object = Objects.create(PILE, x, y, z - above), at = Game.now, heading = math.atan2(-out_x, out_y) })
    note("guts on the ground")
end

local function lie(one: Lying)
    local object = one.object
    if object.handle ~= nil then
        return
    end
    local handle = Objects.find(object, FOUND_WITHIN)
    if handle == nil then
        return
    end
    object.handle = handle
    Game.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", handle, false, false, false)
    Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", handle, true)
    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", handle, one.heading)
end

-- Whether it has come to rest on the ground. While it still falls and slides nobody knows where the guts would go.
local function lies(one: Open): boolean
    local x, y = Game.position(one.ped)
    if x == nil or not (Game.dead(one.ped) or Heads.is_down(one.ped)) then
        one.still, one.x, one.y = 0, nil, nil
        return false
    end
    local moved = if one.x ~= nil then math.sqrt((x - one.x) ^ 2 + (y - one.y :: number) ^ 2) else math.huge
    one.x, one.y = x, y
    one.still = if moved < MOVES then one.still + 1 else 0
    return one.still >= LIES_STILL
end

-- On the body -----------------------------------------------------------------------------------------

local function spine_of(ped: string): number?
    for _, name in SPINE do
        local bone = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash(name))
        if type(bone) == "number" and bone >= 0 then
            return bone
        end
    end
    return nil
end

local function wound_on(ped: string, inside: boolean): any?
    local model = if here[WOUND_RIB] and math.random() * 100 < cfg.gut_rib then WOUND_RIB else WOUND
    if not here[model] then
        return nil
    end
    local made, prop = pcall(Host.new_worn_prop, {
        models = { model },
        forward = FRONT + cfg.gut_out / 100 - (if inside then cfg.gut_deep / 100 else 0),
        height = UP + cfg.gut_up / 100,
        side = cfg.gut_side / 100,
        yaw = cfg.gut_turn,
        bone = spine_of(ped),
        body = function(): any?
            return Bodies.frame(ped)
        end,
        looks = 1, -- it does not stand still for long
        log = function(text: string)
            if cfg.testing_tools or string.find(text, "giving up", 1, true) ~= nil or string.find(text, "turn up", 1, true) ~= nil or string.find(text, "would not go", 1, true) ~= nil then
                note(model .. ": " .. text)
            end
        end,
    })
    if not made then
        Host.problem("no belly can tear open: " .. tostring(prop))
        return nil
    end
    return prop
end

local function take_off(one: Open)
    if one.prop ~= nil then
        table.insert(leaving, { prop = one.prop, ped = one.ped, gone_at = Game.now + TIDY })
        one.prop = nil
        Hollows.close(one.ped)
    end
end

-- New clothes or a new skin can move the wound to another bone, and then it sits askew. While the body is still, it is
-- looked at once a second and put on again if so.
local function check(one: Open)
    one.check_at = Game.now + CHECK_EVERY
    local prop = one.prop
    if Game.dead(one.ped) or Heads.is_down(one.ped) then
        return -- a body that falls bends, so it says nothing about the wound, and one that lies has it lined up below
    end
    if one.again >= AGAIN or type(prop.still_s) ~= "number" or prop.still_s < 0.6 then
        return
    end
    local off, turned = Host.worn_off(prop)
    if off ~= nil and turned ~= nil and (off > OFF or turned > TURNED) then
        one.again += 1
        note(string.format("the wound was %.0f cm and %.0f degrees off, so it is put on again", off * 100, turned))
        Host.wear_again(prop, spine_of(one.ped))
    end
end

local function has_effects(): boolean
    return cfg.gut_spray and Bleeds.ready()
end

local function spray(ped: string)
    local x, y, z = Game.call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", ped, 0.0, FRONT, UP)
    local bx, by = Game.position(ped)
    if not has_effects() or type(x) ~= "number" or bx == nil then
        return
    end
    Bleeds.at(Bleeds.FLESH, x, y, z, 0.0, math.atan2(y - by, x - bx), FLESH_SIZE)
end

-- Blood on the clothes round the wound.
local function paint(one: Open)
    one.painted = true
    if has_effects() then
        Bleeds.on_bone(one.ped, one.prop, { [Bleeds.FLESH] = FLESH_SIZE, [Bleeds.BLOOD] = BLOOD_SIZE }, 0, false)
    end
end

-- Tearing ---------------------------------------------------------------------------------------------

local function tear(z: any, below_a_hole: boolean?)
    ask_for_everything()
    if not here[WOUND] then
        return
    end
    torn[z.ped] = true
    note(if below_a_hole then "a belly tears open below a hole" else "a belly tears open")
    if not below_a_hole then -- enough flies already
        spray(z.ped)
    end
    while #open >= (if cfg.hole then math.max(MOST_OPEN, cfg.hole_lined) else MOST_OPEN) do
        take_off(table.remove(open, 1) :: Open)
    end
    table.insert(open, { z = z, ped = z.ped, prop = wound_on(z.ped, Hollows.open(z.ped, cfg.gut_side / 100, UP + cfg.gut_up / 100)), at = Game.now, settled = false, painted = false, spilled = false, still = 0, check_at = 0, again = 0, rests = Bodies.unsettled() })
    if cfg.gut_kills == DIES and not below_a_hole and not Game.dead(z.ped) then
        Hits.bonus(z, FULL, Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    end
end

local function may_tear(z: any): boolean
    return cfg.guts and z.gruesome and cfg.blood == "Gory" and Game.exists(z.ped) and not torn[z.ped] and not Holes.has(z.ped)
end

-- Shots in the body that open nothing leave a small hollow.
Events.on("landed", function(z, hits, head)
    if head or not cfg.guts or not cfg.gut_depth or not z.gruesome or cfg.blood ~= "Gory" or not Game.exists(z.ped) or not Bodies.may_break(z) then
        return
    end
    for _, hit in hits do
        if hit.limb == nil and hit.within ~= nil then
            Hollows.hit(z.ped, hit.within, Bodies.shot_weight())
        end
    end
end)

Events.on("landed", function(z, hits, head)
    if head or not may_tear(z) then
        return
    end
    local r = shots[z]
    if r == nil or r.ped ~= z.ped then
        r = { ped = z.ped, count = 0, at = -math.huge }
        shots[z] = r
    end
    if Game.now - r.at < SHOT_EVERY then
        return
    end
    r.at = Game.now
    local in_it = false
    for _, hit in hits do
        in_it = in_it or hit.belly
    end
    if not in_it or not Bodies.may_break(z) then
        return
    end
    r.count += Bodies.shot_weight()
    if r.count >= cfg.gut_shots then
        shots[z] = nil
        tear(z)
    end
end)

Events.on("blow", function(z, blow)
    if blow.how == "car" or not (if blow.how == "blade" then cfg.gut_blades else cfg.gut_blasts) or not may_tear(z) or not Bodies.may_break(z) then
        return
    elseif blow.how == "blade" then
        stabs[z.ped] = (stabs[z.ped] or 0) + 1
        if stabs[z.ped] < cfg.gut_stabs then
            return
        end
    end
    stabs[z.ped] = nil
    tear(z)
end)

-- Some of those that are killed lie there torn open, wherever they were hit. Not those that ran out of air.
Events.on("died", function(z, cause)
    shots[z] = nil
    if cause == "shot" and may_tear(z) and math.random() * 100 < cfg.gut_fallen and Bodies.may_break(z) then
        tear(z)
    end
end)

-- A shotgun that goes through a chest leaves the belly open too. It dies of the hole in its own time.
Events.on("holed", function(z)
    if not torn[z.ped] and Game.exists(z.ped) and Bodies.may_break(z) and math.random() * 100 < cfg.hole_guts then
        tear(z, true)
    end
end)

-- Every frame -----------------------------------------------------------------------------------------

local function follow(one: Open, dt: number)
    local prop = one.prop
    if prop == nil then
        return
    end
    local alive = one.z.ped == one.ped and not Game.dead(one.ped)
    local fine, problem = Host.update_worn_prop(prop, dt, true, one.ped)
    if not fine then
        Host.problem("guts: " .. tostring(problem))
        one.prop, one.settled = nil, true
        return
    end
    if one.settled then
        if Game.now >= one.check_at then
            check(one)
        end
        local text = Bodies.settle(one.rests, prop, one.ped, Game.dead(one.ped) or Heads.is_down(one.ped))
        if text ~= nil then
            note("the wound is " .. text)
        end
        return
    elseif prop:is_worn() then
        one.settled = true
        local off, turned = Host.worn_off(prop)
        if off ~= nil and turned ~= nil then
            note(string.format("the wound is on, %.0f cm and %.0f degrees from where it should be", off * 100, turned))
        end
        if not one.painted then
            paint(one)
        end
    elseif Game.now - one.at > (if alive then ON_WITHIN else ON_DEAD_WITHIN) then
        one.settled = true
        note("the wound did not get on")
        take_off(one)
    elseif alive and not one.z.lame and one.z.still_until - Game.now < 0.5 then
        Zombies.hold(one.z, 1.0) -- it stands there and looks down at itself
    end
end

local function look()
    for _, one in open do
        if cfg.gut_ground and not one.spilled and lies(one) then
            spill(one)
        end
    end
    for i = #lying, 1, -1 do
        if Game.now - lying[i].at >= cfg.gut_stays then
            take_away(table.remove(lying, i) :: Lying)
        else
            lie(lying[i])
        end
    end
    for ped in torn do
        if not Game.exists(ped) then
            torn[ped] = nil
        end
    end
end

local was_on = false

Events.on("tick", function(dt)
    if was_on and not wanted() then -- switched off: all of it goes, also what the button for testers made
        for i = #open, 1, -1 do
            take_off(open[i])
        end
        for i = #lying, 1, -1 do
            take_away(lying[i])
        end
        table.clear(open)
        table.clear(lying)
    end
    was_on = wanted()
    if was_on and #Zombies.list > 0 then
        ask_for_everything()
    end
    for i = #open, 1, -1 do
        local one = open[i]
        if not wanted() and not cfg.testing_tools or not Game.exists(one.ped) then
            take_off(one)
            table.remove(open, i)
        else
            follow(one, dt)
        end
    end
    for i = #leaving, 1, -1 do
        local one = leaving[i]
        Host.update_worn_prop(one.prop, dt, false, if Game.exists(one.ped) then one.ped else Game.NOBODY)
        if Game.now >= one.gone_at then
            table.remove(leaving, i)
        end
    end
    if Game.now >= next_look then
        next_look = Game.now + LOOK_EVERY
        look()
    end
end)

Events.on("removed", function(z)
    shots[z] = nil
end)

Events.on("started", function()
    lines = 0
    table.clear(shots)
    table.clear(stabs)
    table.clear(torn)
end)

Events.on("unload", function()
    for _, one in open do
        if one.prop ~= nil then
            one.prop:remove("unload")
        end
    end
    for _, one in leaving do
        one.prop:remove("unload")
    end
    for _, one in lying do
        take_away(one)
    end
    table.clear(open)
    table.clear(leaving)
    table.clear(lying)
    let_go_of_everything()
end)

-- For testers: whatever the look and the settings, but never from anybody who is not grown.
Settings.action({
    tab = "Testing",
    key = "gut_now",
    label = "Tear a belly open",
    help = "Of the zombie nearest to you, if it is still whole.",
    run = function()
        ask_for_everything()
        local x, y, height = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        local best, far = nil, math.huge
        for _, z in Zombies.list do
            if x ~= nil and not torn[z.ped] and Game.exists(z.ped) and not Game.dead(z.ped) and Bodies.may_break(z) then
                local zx, zy, zz = Game.position(z.ped)
                if zx ~= nil and Game.distance(x, y, height, zx, zy, zz) < far then
                    best, far = z, Game.distance(x, y, height, zx, zy, zz)
                end
            end
        end
        if best == nil or not here[WOUND] then
            Host.log("guts: " .. (if best == nil then "no zombie near whose belly can tear" else "the models are not in this game"))
            return
        end
        tear(best)
    end,
})

return true
