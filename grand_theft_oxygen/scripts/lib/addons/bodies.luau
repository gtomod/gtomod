-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: the bodies. When a lot of them lie about, the oldest go while you look elsewhere, and once a game is over
-- paramedics come for the rest. Only bodies of this mod: its zombies and those they killed.
--
-- The game lists no dead people around you, and asking about a body it has taken away can crash it. So those we count
-- stay ours, which the game leaves alone, until they are removed here or given back.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Vehicles = require("@/core/joined_2")("core/vehicles")
local Zombies = require("@/core/zombies")

local MEDICS = { "s_f_x_aa_emt_00", "s_m_x_aa_emt_00" }
local AMBULANCE = "ambulance"
local LOOK_EVERY = 0.5
local LIES_AT_LEAST = 8.0 -- seconds before a body goes
local NOT_WITHIN = 10.0 -- metres from you
local WIDE = 1.5 -- metres around a body that have to be out of view
local CALL_AFTER = 5.0 -- seconds after the end
local TRIES_FOR = 25.0 -- seconds to wait for a place that you don't look at
local KEEP_MOST = 40 -- the oldest of more than this go back to the game
local KEEP_WITHIN = 110.0 -- metres from you; those further off go back as well
local KEEP_AFTER = 150.0 -- seconds after the end
local AWAY = 38.0 -- metres from you where they appear
local PARKS_WITHIN = 35.0 -- metres from there, on a street
local GIVE_UP_AFTER = 120.0 -- seconds
local TOO_FAR = 90.0
local REACHES = 2.0 -- metres
local CHECKS_FOR = 3.0 -- seconds next to a body
local FADES_FOR = 1.2
local ONE_TAKES = 25.0 -- seconds; one they can't get to is taken away all the same

Settings.switch({ tab = "Bodies", key = "bodies_go", label = "Old bodies vanish", help = "The oldest go first, while you look elsewhere.", default = true })
Settings.number({ tab = "Bodies", key = "bodies_stay", label = "Bodies that can stay", help = "Only the ones above this number vanish.", default = 10, min = 0, max = 40, step = 1, presets = { 0, 5, 10, 20, 40 } })
Settings.switch({ tab = "Bodies", key = "medics", label = "Paramedics", help = "They come for the bodies around you when a game is over.", default = true })

type Body = { ped: string, since: number, x: number, y: number, z: number }
type Medic = { ped: string, body: Body?, since: number, there_at: number?, tasked_at: number }

local cfg = Rules.values
local spawner = Host.new_spawner()
local ours: { [string]: number } = {} -- the bodies we hold on to, and since when
local taken: { [string]: boolean } = {} -- one a paramedic goes for: that one is ours to keep until it is gone
local medics: { Medic } = {}
local ambulance: string? = nil
local parked: { x: number, y: number, z: number }? = nil
local next_look = 0.0
local call_at: number? = nil
local called_at = 0.0
local ended_at = 0.0
local visit = 0 -- goes up with each call, so that late answers are recognised
local coming = 0
local vanished, fetched = 0, 0
local told = false

local function give_back(ped: string)
    ours[ped], taken[ped], Game.kept[ped] = nil, nil, nil
    Game.release(ped)
end

local function count(): number
    local many = 0
    for _ in ours do
        many += 1
    end
    return many
end

Zombies.keep_body = function(ped: string): boolean
    if not (cfg.bodies_go or cfg.medics) or ours[ped] ~= nil then
        return ours[ped] ~= nil
    end
    if count() >= KEEP_MOST then
        local oldest: string?, since = nil, math.huge
        for other, at in ours do
            if at < since and not taken[other] then
                oldest, since = other, at
            end
        end
        if oldest == nil then
            return false
        end
        give_back(oldest)
    end
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
    ours[ped], Game.kept[ped] = Game.now, true
    return true
end

-- One that gets up again is no body.
Events.on("turned", function(z)
    ours[z.ped], Game.kept[z.ped] = nil, nil
end)

-- The bodies of this mod that lie around you now, the oldest first. Those far off go back to the game, one a look.
local function lying(player: string): { Body }
    local list: { Body } = {}
    local px, py, pz = Game.position(player)
    local far: string? = nil
    for ped, since in ours do
        if taken[ped] then
            continue
        elseif not Game.kept[ped] or not Game.exists(ped) then
            ours[ped], Game.kept[ped] = nil, nil
        elseif Game.dead(ped) then
            local x, y, z = Game.position(ped)
            if x ~= nil and px ~= nil then
                if Game.distance(px, py, pz, x, y, z) > KEEP_WITHIN then
                    far = ped
                else
                    table.insert(list, { ped = ped, since = since, x = x, y = y, z = z })
                end
            end
        elseif Game.now - since > LIES_AT_LEAST then
            far = ped -- not dead after all
        end
    end
    if far ~= nil then
        give_back(far)
    end
    table.sort(list, function(a, b)
        return a.since < b.since
    end)
    return list
end

local function remove(ped: string)
    ours[ped], taken[ped] = nil, nil
    Game.delete_ped(ped)
end

-- One a look at most: taking a crowd away in one frame is hard on the game.
local function thin_out(player: string, list: { Body })
    if #list <= cfg.bodies_stay then
        return
    end
    local px, py, pz = Game.position(player)
    for i = 1, #list - cfg.bodies_stay do
        local b = list[i]
        if px ~= nil and Game.now - b.since >= LIES_AT_LEAST and Game.distance(px, py, pz, b.x, b.y, b.z) > NOT_WITHIN and Game.call("CAMERA::IS_SPHERE_VISIBLE", "v3,f32->b", b.x, b.y, b.z, WIDE) == false then
            remove(b.ped)
            vanished += 1
            if not told then
                told = true
                Host.log(string.format("bodies: %d lie here, the oldest go while you look elsewhere", #list))
            end
            return
        end
    end
end

-- Paramedics --------------------------------------------------------------------------------------

local function send_home(why: string, at_once: boolean?)
    if parked == nil then
        return
    end
    visit += 1
    coming = 0
    spawner:cleanup("delete")
    for _, m in medics do
        if m.body ~= nil and Game.exists(m.body.ped) then
            Game.call("ENTITY::RESET_ENTITY_ALPHA", "h->", m.body.ped)
            taken[m.body.ped] = nil
        end
        if at_once then
            Game.delete_ped(m.ped)
        elseif Game.exists(m.ped) then
            Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", m.ped, false)
            Game.release(m.ped)
        end
    end
    table.clear(medics)
    if ambulance ~= nil and Game.exists(ambulance) then
        Game.release(ambulance)
    end
    ambulance, parked = nil, nil
    Host.log(string.format("paramedics: they leave with %d (%s)", fetched, why))
end

local function seen(x: number, y: number, z: number): boolean
    return Game.call("CAMERA::IS_SPHERE_VISIBLE", "v3,f32->b", x, y, z, 3.0) ~= false
end

-- False when there is no place for them that you don't look at.
local function call_them(player: string): boolean
    local x, y, z = Spots.near(player, AWAY, true)
    if x == nil or seen(x, y, z) then
        return false
    end
    visit += 1
    local this_visit = visit
    called_at, fetched, parked = Game.now, 0, { x = x, y = y, z = z }
    local sx, sy, sz, heading = Spots.parking(x, y, z, PARKS_WITHIN)
    if sx ~= nil and not seen(sx, sy, sz) then
        local at = { x = sx, y = sy, z = sz }
        Vehicles.create(AMBULANCE, sx, sy, sz, heading, function(made)
            if made and visit == this_visit then
                parked = at
            end
        end)
    end
    for i, model in MEDICS do
        coming += 1
        spawner:spawn_async({ model = model, x = x + i * 1.2, y = y, z = z, behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
            if ped ~= nil then
                spawner:untrack(ped)
            end
            if visit ~= this_visit then
                if ped ~= nil then
                    Game.delete_ped(ped)
                end
                return
            end
            coming -= 1
            if ped == nil then
                Host.problem("a paramedic could not appear: " .. tostring(problem))
                return
            end
            Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
            table.insert(medics, { ped = ped, body = nil, since = 0.0, there_at = nil, tasked_at = -100.0 })
        end)
    end
    Notices.say("Somebody called the paramedics")
    return true
end

local function nearest(m: Medic, list: { Body }): Body?
    local x, y, z = Game.position(m.ped)
    local best, best_far = nil, math.huge
    for _, b in list do
        local far = if x ~= nil then Game.distance(x, y, z, b.x, b.y, b.z) else math.huge
        if far < best_far and not taken[b.ped] then
            best, best_far = b, far
        end
    end
    return best
end

-- True while this one has something to do.
local function work(m: Medic, list: { Body }): boolean
    if not Game.exists(m.ped) or Game.dead(m.ped) then
        return false
    end
    local b = m.body
    if b == nil then
        b = nearest(m, list)
        if b == nil then
            return false
        end
        taken[b.ped] = true
        m.body, m.since, m.there_at, m.tasked_at = b, Game.now, nil, -100.0
    end
    if not Game.exists(b.ped) then
        ours[b.ped], taken[b.ped] = nil, nil
        m.body = nil
        return true
    end
    local x, y, z = Game.position(m.ped)
    if m.there_at == nil then
        if (x ~= nil and Game.distance(x, y, z, b.x, b.y, b.z) <= REACHES) or Game.now - m.since > ONE_TAKES then
            m.there_at = Game.now
            Game.call("TASK::TASK_STAND_STILL", "h,i32->", m.ped, math.floor((CHECKS_FOR + FADES_FOR) * 1000))
        elseif Game.now - m.tasked_at > 4.0 then
            m.tasked_at = Game.now
            Game.call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", m.ped, b.ped, -1, 1.0, 2.0)
        end
    elseif Game.now - m.there_at >= CHECKS_FOR + FADES_FOR then
        remove(b.ped)
        fetched += 1
        m.body = nil
    elseif Game.now - m.there_at >= CHECKS_FOR then
        local part = 1 - (Game.now - m.there_at - CHECKS_FOR) / FADES_FOR
        Game.call("ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", b.ped, math.floor(255 * math.clamp(part, 0, 1)), false)
    end
    return true
end

local function visit_goes_on(player: string, list: { Body })
    local at = parked :: any
    if ambulance == nil and Game.now - called_at < 15.0 then
        ambulance = Vehicles.find(AMBULANCE, at.x, at.y, at.z, 6.0)
        if ambulance ~= nil then
            Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ambulance, true, true)
        end
    end
    local x, y, z = Game.position(player)
    if Game.now - called_at > GIVE_UP_AFTER then
        send_home("it took too long")
        return
    elseif x == nil or Game.distance(x, y, z, at.x, at.y, at.z) > TOO_FAR then
        send_home("you are gone")
        return
    end
    local busy = coming > 0
    for _, m in medics do
        busy = work(m, list) or busy
    end
    if not busy then
        send_home("nothing left to do")
    end
end

Events.on("started", function()
    call_at, told = nil, false
    send_home("a new game")
end)

Events.on("ended", function()
    ended_at, call_at = Game.now, Game.now + CALL_AFTER
    if vanished > 0 then
        Host.log(string.format("bodies: %d went while you looked elsewhere", vanished))
    end
    vanished = 0
end)

Events.on("tick", function(dt)
    spawner:tick(dt)
    if Game.now < next_look or (next(ours) == nil and parked == nil) then
        return
    end
    next_look = Game.now + (if parked ~= nil then 0.1 else LOOK_EVERY)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Zombies.is_ending() or not Game.exists(player) then
        return
    end
    local list = lying(player)
    if parked ~= nil then
        if cfg.medics then
            visit_goes_on(player, list)
        else
            send_home("switched off")
        end
    elseif call_at ~= nil and Game.now >= call_at then
        if not cfg.medics or #list == 0 or Game.dead(player) or Outbreak.phase ~= "off" then
            call_at = nil
            Host.log(string.format("bodies: %d lie around you, no paramedics", #list))
        elseif call_them(player) then
            call_at = nil
            Host.log(string.format("paramedics: called for %d bodies", #list))
        elseif Game.now - ended_at > TRIES_FOR then
            call_at = nil
            Host.log("paramedics: no place for them here")
        else
            call_at = Game.now + 2.0
        end
    end
    if cfg.bodies_go then
        thin_out(player, list)
    end
    local done = Outbreak.phase == "off" and parked == nil and call_at == nil and Game.now - ended_at > KEEP_AFTER
    if #list > 0 and (done or not (cfg.bodies_go or cfg.medics)) then
        give_back(list[1].ped)
    end
end)

Events.on("unload", function()
    send_home("the end", true)
    for ped in table.clone(ours) do
        give_back(ped)
    end
end)

return true
