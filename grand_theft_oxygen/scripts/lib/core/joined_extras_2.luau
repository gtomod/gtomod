-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- More of the add-ons in one file, because VISE takes 256 files at most.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["addons/bodies"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: the bodies. When a lot of them lie about, the oldest go while you look elsewhere, and once a game is over
-- paramedics come for the rest. Only bodies of this mod: its zombies and those they killed.
--
-- The game lists no dead people around you, and asking about a body it has taken away can crash it. So those we count
-- stay ours, which the game leaves alone, until they are removed here or given back.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Vehicles = require("@/core/joined_rare")("core/vehicles")
local Zombies = require("@/core/zombies")

local MEDICS = { "s_f_x_aa_emt_00", "s_m_x_aa_emt_00" }
local AMBULANCE = "ambulance"
local LOOK_EVERY = 0.5
local LIES_AT_LEAST = 8.0 -- seconds before a body goes
local NEXT_GOES = 0.1 -- seconds after one went, when there are still too many
local NOT_WITHIN = 10.0 -- metres from you
local WIDE = 1.5 -- metres around a body that have to be out of view
local CALL_AFTER = 5.0 -- seconds after the end
local TRIES_FOR = 25.0 -- seconds to wait for a place that you don't look at
local KEEP_MOST = 40 -- the oldest of more than this go back to the game, when there is no upper limit
local CLOSE = 4.0 -- metres from you, for those above the upper limit
local WAIT_MOST = 20 -- that many above the upper limit can wait for you to look elsewhere; each takes one of the game's 400 places
local TELL_EVERY = 300.0 -- seconds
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
Settings.number({ tab = "Bodies", key = "bodies_most", label = "Most bodies at any time", help = "Above this the oldest vanish, even with Old bodies vanish off. Many bodies cost FPS. 0 is no limit.", default = 20, min = 0, max = 50, step = 5, presets = { 0, 10, 20, 30, 50 } })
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
local handed_back, tell_at = 0, TELL_EVERY -- bodies left to the game
local told = false

-- What the bodies cost, measured: a few seconds as it is, then without something, and so on.
local KINDS = { "as it is", "bodies hidden", "bodies frozen", "bodies without shadow" }
local TURNS = { 1, 2, 1, 3, 1, 4, 1, 2, 1, 3, 1, 4, 1 }
local TURN_FOR, TURN_SETTLES = 4.0, 1.0
local test: { turn: number, since: number, frames: { number }, seconds: { number } }? = nil
local changed: { [string]: number } = {} -- the bodies a turn did something to, and what

local function change(ped: string, kind: number, on: boolean)
    if kind == 2 then
        Game.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, not on)
    elseif kind == 3 then
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, on)
    elseif kind == 4 then
        Game.call("OBJECT::SET_ENTITY_FLAG_SUPPRESS_SHADOW", "h,b->", ped, on)
    end
end

local function put_right(ped: string)
    local kind = changed[ped]
    if kind ~= nil then
        changed[ped] = nil
        if Game.exists(ped) then
            change(ped, kind, false)
        end
    end
end

local function all_right()
    while true do
        local ped = next(changed)
        if ped == nil then
            return
        end
        put_right(ped)
    end
end

local function give_back(ped: string)
    put_right(ped)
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

local function out_of_sight(x: number, y: number, z: number): boolean
    return Game.call("CAMERA::IS_SPHERE_VISIBLE", "v3,f32->b", x, y, z, WIDE) == false
end

-- How many can stay now, or nil for all of them.
local function may_stay(): number?
    local most: number? = if cfg.bodies_most > 0 then cfg.bodies_most else nil
    if cfg.bodies_go then
        return math.min(cfg.bodies_stay, most or math.huge)
    end
    return most
end

local function wanted(): boolean
    return cfg.bodies_go or cfg.medics or cfg.bodies_most > 0
end

Zombies.keep_body = function(ped: string): boolean
    if not wanted() or ours[ped] ~= nil then
        return ours[ped] ~= nil
    end
    if count() >= (if cfg.bodies_most > 0 then cfg.bodies_most + WAIT_MOST else KEEP_MOST) then
        local oldest: string?, since = nil, math.huge
        for other, at in ours do
            if at < since and not taken[other] then
                oldest, since = other, at
            end
        end
        if oldest == nil then
            return false
        end
        local px, py, pz = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        local goes: string?, its = nil, math.huge -- the oldest that you don't see
        for other, at in ours do
            if at < its and not taken[other] and px ~= nil and Game.now - at >= LIES_AT_LEAST and Game.exists(other) and Game.dead(other) then
                local x, y, z = Game.position(other)
                if x ~= nil and Game.distance(px, py, pz, x, y, z) > CLOSE and out_of_sight(x, y, z) then
                    goes, its = other, at
                end
            end
        end
        if goes ~= nil and cfg.bodies_most > 0 then
            ours[goes] = nil
            Game.delete_ped(goes)
            vanished += 1
        else
            give_back(oldest)
            handed_back += 1
        end
    end
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
    ours[ped], Game.kept[ped] = Game.now, true
    return true
end

-- One that gets up again is no body.
Events.on("turned", function(z)
    put_right(z.ped)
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
local function thin_out(player: string, list: { Body }, stay: number)
    if #list <= stay then
        return
    end
    local function soon()
        if Game.saves_work and #list - 1 > stay then
            next_look = math.min(next_look, Game.now + NEXT_GOES)
        end
    end
    local px, py, pz = Game.position(player)
    for i = 1, #list - stay do
        local b = list[i]
        local near = if cfg.bodies_most > 0 and i <= #list - cfg.bodies_most then CLOSE else NOT_WITHIN
        if px ~= nil and Game.now - b.since >= LIES_AT_LEAST and Game.distance(px, py, pz, b.x, b.y, b.z) > near and out_of_sight(b.x, b.y, b.z) then
            remove(b.ped)
            soon()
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
    if not Game.room("extra") then
        return false
    end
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
        Vehicles.create(AMBULANCE, sx, sy, sz, heading, function(made, now)
            if made and visit == this_visit then
                if now ~= nil then
                    at.x, at.y, at.z = now.x, now.y, now.z
                end
                parked = at
            end
        end, { within = 20, clear = true, must = false })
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

Settings.action({ tab = "Testing", key = "bodies_cost", label = "Measure what the bodies cost", help = "Takes a minute, with 10 bodies or more in view. Stand still and close the menu. They flicker. The numbers go into the log.", run = function()
    if test == nil and count() >= 10 then
        test = { turn = 0, since = 0.0, frames = { 0, 0, 0, 0 }, seconds = { 0.0, 0.0, 0.0, 0.0 } }
        Notices.say("Measuring for a minute. Close the menu and stand still")
    else
        Notices.say(if test ~= nil then "It is measuring already" else "That takes 10 bodies on the ground")
    end
end })

local function go_on_measuring(dt: number)
    local t = test :: any
    t.since += dt
    if t.turn > 0 and t.since < TURN_FOR then
        if t.since > TURN_SETTLES then
            local kind = TURNS[t.turn]
            t.frames[kind] += 1
            t.seconds[kind] += dt
        end
        return
    end
    all_right()
    t.turn, t.since = t.turn + 1, 0.0
    local kind = TURNS[t.turn]
    if kind == nil then
        test = nil
        for i, name in KINDS do
            local ms = t.seconds[i] * 1000 / math.max(1, t.frames[i])
            Host.log(string.format("bodies: %s, %.2f ms a frame, %.1f frames a second", name, ms, if ms > 0 then 1000 / ms else 0))
        end
        Notices.say("Measured. The numbers are in the log")
    elseif kind > 1 then
        local many = 0
        for ped in ours do
            if not taken[ped] and Game.exists(ped) and Game.dead(ped) then
                changed[ped] = kind
                change(ped, kind, true)
                many += 1
            end
        end
        Host.log(string.format("bodies: measuring, %d of them: %s", many, KINDS[kind]))
    end
end

local MINUTE, WORTH = 60.0, 10
local frames, seconds = 0, 0.0

local function tell_minute(player: string, list: { Body })
    local fast = frames / math.max(seconds, 0.001)
    frames, seconds = 0, 0.0
    if #list < WORTH then
        return
    end
    local near, sight = 0, 0
    local px, py, pz = Game.position(player)
    for _, b in list do
        if px ~= nil and Game.distance(px, py, pz, b.x, b.y, b.z) <= NOT_WITHIN then
            near += 1
        end
        if not out_of_sight(b.x, b.y, b.z) then
            sight += 1
        end
    end
    Host.log(string.format("bodies: %d lie here, %d within %.0f m, %d in sight, %d zombies, %.1f frames a second in the last minute", #list, near, NOT_WITHIN, sight, #Zombies.list, fast))
end

local function tell(lie: number)
    tell_at = Game.now + TELL_EVERY
    if lie + vanished + handed_back > 0 then
        Host.log(string.format("bodies: %d lie here, %d vanished, %d left to the game", lie, vanished, handed_back))
    end
end

Events.on("started", function()
    call_at, told = nil, false
    vanished, handed_back, tell_at = 0, 0, Game.now + TELL_EVERY
    send_home("a new game")
end)

Events.on("ended", function()
    ended_at, call_at = Game.now, Game.now + CALL_AFTER
    tell(count())
    vanished, handed_back = 0, 0
end)

Events.on("tick", function(dt)
    spawner:tick(dt)
    if dt < 1 then -- not a loading screen
        frames += 1
        seconds += dt
    end
    if test ~= nil then
        go_on_measuring(dt)
        return
    end
    if Game.now < next_look or (next(ours) == nil and parked == nil) then
        return
    end
    next_look = Game.now + (if parked ~= nil then 0.1 else LOOK_EVERY)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Zombies.is_ending() or not Game.exists(player) then
        return
    end
    local list = lying(player)
    if seconds >= MINUTE then
        tell_minute(player, list)
    end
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
    if Game.now >= tell_at then
        tell(#list)
    end
    local stay = may_stay()
    if stay ~= nil then
        thin_out(player, list, stay)
    end
    local done = Outbreak.phase == "off" and parked == nil and call_at == nil and Game.now - ended_at > KEEP_AFTER
    if #list > 0 and (done or not wanted()) then
        give_back(list[1].ped)
    end
end)

Events.on("unload", function()
    all_right()
    send_home("the end", true)
    for ped in table.clone(ours) do
        give_back(ped)
    end
end)

return true
end

parts["addons/breath"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: thin purple breath leaves the mouth of every zombie, more of it as the air gets to it, with a faint
-- glow of the same colour that shows after dark. It drifts forward, down and to one side, and is never drawn over the face. Someone who has just turned coughs out a few big ones.

local Colors = require("@/core/joined_base")("core/colors")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Heads = require("@/core/joined_screens")("core/heads")
local Kinds = require("@/core/joined_base")("core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Zombies = require("@/core/zombies")

local MOUTH = 0.6 -- metres above the middle of the body, for when the game does not say where the head is
local BLOWS, SINKS, ASIDE = 0.7, 0.12, 0.34 -- metres a second: forward, down, and to the left or right
local WISPS = 20.0 -- metres; closer than this a breath is two wisps, one after the other
local GRUESOME = 0.6 -- how much of it a gruesome one breathes out
local BIG_MOUTH = 0.74 -- of a big one, whose brain takes up the top: how far up its height
local NECK = 0.5
local LYING = 0.15 -- the mouth of someone on the ground
local FAR = 70.0 -- metres; no puffs further off
local COUGHS = { 0.3, 0.7, 1.1, 1.7 } -- seconds after turning
local LOOK_EVERY = 0.5 -- seconds between checks for walls in the way
local THINNER = 0.8 -- how much of it there is in the Base look

Settings.switch({ tab = "Display", key = "show_breath", label = "Colored breath", help = "Gets thicker as the air gets to them.", default = true })

Settings.switch({ tab = "Display", key = "breath_behind", label = "Breath stays behind people", help = "Whoever stands in front of breath or mist covers it.", default = true })

-- Where the mouth and the face are. In metres. `up` is how far the mouth is above the middle of the body; without it the
-- game is asked for the head, and the mouth is `under` that. Our own characters have it, because their heads are nowhere
-- near where the game says: a Cartoony one's reaches down to its chest. The face is `face` across, and its middle `eyes`
-- above the mouth.
type Mouth = { up: number?, under: number, out: number, face: number, eyes: number }
local PERSON: Mouth = { up = nil, under = 0.04, out = 0.14, face = 0.26, eyes = 0.05 }
local BIG: Mouth = { up = nil, under = 0, out = 0.18, face = 0.3, eyes = 0.05 } -- for each time its size

local function kind_of_mouth(z: Zombies.Zombie): Mouth
    if z.size > 1 then
        return BIG
    end
    local model = if z.own_body and z.kind ~= nil then Kinds.installed(z.kind) else nil
    if model == nil or string.find(model, "_gruesome_", 1, true) ~= nil then
        return PERSON
    elseif z.gruesome or z.rare ~= nil or string.find(model, "_real_", 1, true) ~= nil then
        return { up = (z.kind :: Kinds.Kind).mouths.base, under = 0, out = 0.22, face = 0.34, eyes = 0.1 }
    end
    return { up = (z.kind :: Kinds.Kind).mouths.cartoony, under = 0, out = 0.42, face = 0.75, eyes = 0.22 }
end

type Breather = { next: number, coughs: number, seen: boolean, look_at: number, side: number, again: number?, ped: string, size: number, mouth: Mouth }

local cfg = Rules.values
local breathers: { [Zombies.Zombie]: Breather } = {}

-- From 0 when it has all its air to 1 when it is about to drop.
local function spent(z: Zombies.Zombie): number
    return math.clamp(z.breathed / Zombies.lifespan(z), 0, 1)
end

local function mixed(at: number, pale: { number }, deep: { number }): { number }
    -- The game wants whole numbers.
    return { math.floor(pale[1] + (deep[1] - pale[1]) * at), math.floor(pale[2] + (deep[2] - pale[2]) * at), math.floor(pale[3] + (deep[3] - pale[3]) * at) }
end

-- `wisp`: thin like breath, and not a ball.
local function puff(x: number, y: number, z: number, size: number, thick: number, color: { number }, wisp: boolean?)
    Puffs.add({ x = x, y = y, z = z, size = size, thick = if Kinds.realistic() then thick * THINNER else thick, color = color, from = if wisp then "nobody" else nil })
end

local for_a_moment = {} :: any
-- Where the mouth is.
local function mouth_of(z: Zombies.Zombie, m: Mouth, x: number, y: number, height: number): (number, number, number)
    local mx, my, mz = x, y, height + (m.up or MOUTH)
    if z.size == 1 and m.up == nil then
        local head = Heads.at(z.ped, x, y, height, for_a_moment)
        if head.known then
            mx, my, mz = head.x, head.y, head.z - m.under
        end
    end
    return mx, my, mz
end

-- Out of the mouth and away from the face, a little to this side.
local function blow(z: Zombies.Zombie, out: number, side: number, size: number, thick: number, color: { number }, mx: number, my: number, mz: number)
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", z.ped) or 0.0
    local fx, fy = -math.sin(heading), math.cos(heading)
    local ahead, aside = BLOWS * z.size, side * ASIDE * z.size * (0.7 + 0.6 * math.random())
    if z.gruesome then
        thick *= GRUESOME
    elseif Kinds.realistic() then
        thick *= THINNER
    end
    Puffs.add({
        x = mx + fx * out * z.size,
        y = my + fy * out * z.size,
        z = mz,
        vx = fx * ahead + fy * aside,
        vy = fy * ahead - fx * aside,
        vz = -SINKS * z.size,
        size = size * z.size,
        thick = thick,
        color = color,
        from = z,
    })
end

local LIT = 3.0 -- metres, a bit more than the light reaches

local function breathe(z: Zombies.Zombie, player: string, px: number, py: number, pz: number)
    local b = breathers[z]
    if b == nil then
        b = { next = 0, coughs = 0, seen = true, look_at = 0, side = if math.random() < 0.5 then -1 else 1, again = nil, ped = z.ped, size = z.size, mouth = kind_of_mouth(z) }
        breathers[z] = b
    elseif b.ped ~= z.ped or b.size ~= z.size then
        b.ped, b.size, b.mouth = z.ped, z.size, kind_of_mouth(z)
    end
    local x, y, height = Game.position(z.ped)
    if x == nil or Game.distance(x, y, height, px, py, pz) > FAR then
        return
    end
    if z.size > 1 then
        local _, _, bottom, tall = Zombies.outline(z)
        height = bottom + tall * BIG_MOUTH - MOUTH
    end
    local tired = spent(z)
    local pale, deep = Look.BREATH_PALE, Look.BREATH_DEEP
    if z.color ~= nil then
        local _, _, a, b = Colors.shown(z.color)
        pale, deep = a, b
    end
    local color = mixed(tired, pale, deep)
    if not z.gruesome and Game.may_see(x, y, height + MOUTH + 0.3, LIT) then
        Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x, y, height + MOUTH + 0.3, color[1], color[2], color[3], 2.5, 1.5 + 3.0 * tired)
    end
    if Game.now >= b.look_at then
        b.look_at = Game.now + LOOK_EVERY
        b.seen = Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", player, z.ped, true, false) ~= false
    end
    if not b.seen or Zombies.is_grabbing(z) then
        return -- with its teeth in someone it does not breathe out
    end
    local mx, my, mz = mouth_of(z, b.mouth, x, y, height)
    Puffs.face(z, mx, my, mz + b.mouth.eyes * z.size, b.mouth.face * z.size)
    local cough = COUGHS[b.coughs + 1]
    if cough ~= nil and z.age >= cough then
        b.coughs += 1
        b.next = Game.now + 0.4
        b.side = -b.side
        blow(z, b.mouth.out, b.side, 0.65, 0.95, deep, mx, my, mz)
    elseif cough == nil and Game.now >= b.next then
        b.next = Game.now + 1.1 - 0.75 * tired
        b.side = -b.side
        if Game.distance(x, y, height, px, py, pz) < WISPS then
            b.again = Game.now + 0.15
        end
        blow(z, b.mouth.out, b.side, 0.34 + 0.26 * tired, 0.75 + 0.25 * tired, color, mx, my, mz)
    elseif b.again ~= nil and Game.now >= b.again then
        b.again = nil
        blow(z, b.mouth.out, b.side, 0.26 + 0.2 * tired, 0.65 + 0.25 * tired, color, mx, my, mz)
    end
end

Events.on("tick", function()
    if not cfg.show_breath or (#Zombies.list == 0 and Zombies.you == nil) then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    local px, py, pz = Game.position(player)
    if px == nil then
        return
    end
    for _, z in Zombies.everyone() do
        if Game.exists(z.ped) and not Zombies.is_lying(z) and not z.hidden then
            breathe(z, player, px, py, pz)
        end
    end
end)

-- The closest to the camera of those who may stand in front of breath or mist.
local MOST_FRONT, FRONT_WITHIN, FRONT_EVERY = 10, 25.0, 0.3
local front: { { ped: string, size: number, away: number } } = {}
local front_at = 0.0
Events.on("tick", function()
    if not cfg.breath_behind or not Puffs.any() then
        return
    end
    if Game.now >= front_at then
        front_at = Game.now + FRONT_EVERY
        table.clear(front)
        local cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
        if type(cx) ~= "number" then
            return
        end
        local function add(ped: string, size: number)
            if Game.exists(ped) and not Game.dead(ped) then
                local x, y, z = Game.position(ped)
                local away = if x ~= nil then Game.distance(x, y, z, cx, cy, cz) else math.huge
                if away < FRONT_WITHIN then
                    table.insert(front, { ped = ped, size = size, away = away })
                end
            end
        end
        for _, z in Zombies.list do
            if not z.hidden and not Zombies.is_lying(z) then
                add(z.ped, z.size)
            end
        end
        for _, ped in Zombies.people() do
            add(ped, 1)
        end
        table.sort(front, function(a, b)
            return a.away < b.away
        end)
        for i = #front, MOST_FRONT + 1, -1 do
            front[i] = nil
        end
    end
    for _, one in front do
        if Game.exists(one.ped) then
            local x, y, z = Game.position(one.ped)
            if x ~= nil then
                Puffs.person(x, y, z, one.size)
            end
        end
    end
end)

-- A few purple wisps at the neck as the teeth land. Small, because you may be the one who is bitten, right before the camera.
Events.on("teeth", function(_, target)
    if not cfg.show_breath then
        return
    end
    local x, y, z = Game.position(target)
    if x ~= nil then
        for i = 1, 3 do
            puff(x, y, z + NECK + i * 0.05, 0.2 + i * 0.05, 0.8, Look.BREATH_DEEP, true)
        end
    end
end)

-- A victim that is about to get up.
Events.on("stirs", function(z)
    local x, y, height = Game.position(z.ped)
    if cfg.show_breath and x ~= nil then
        puff(x, y, height + LYING, 0.5, 0.9, Look.BREATH_DEEP)
    end
end)

Events.on("ended", function()
    table.clear(breathers)
end)
Events.on("died", function(z)
    breathers[z] = nil
    Puffs.no_face(z)
end)

return true
end

parts["addons/bullets"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: a zombie you shoot reels and lets go of whoever it has. What else happens is up to core/shots.luau. Fires
-- "struck" with the zombie, whether it was the head, and the spot, for as long as a shot lasts.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Heads = require("@/core/joined_screens")("core/heads")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Shield = require("@/core/joined_2")("core/shield")
local Shots = require("@/core/joined_2")("core/shots")
local Zombies = require("@/core/zombies")

local CLOSE_ENOUGH = 0.6 -- metres from the middle of the screen's line to the middle of the body
local FURTHEST = 80.0
local HEAD_UP = 0.65 -- metres from the middle of the body up to the head, for one that stands
local HEAD_SIZE = 0.26
local REAL_HEAD = 0.19 -- when the game says where the head is: a head is about 0.13, and a little help on top
-- Hardly more than the head itself: from where you stand the line you aim along nearly runs along the ground, so one
-- that passes a hand above a head on the ground comes down more than half a metre behind it (bug 92).
local REAL_HEAD_DOWN = 0.13
local ON_THE_GROUND = 0.8 -- how close to a body on the ground counts, when the game does not say how it lies
local NEAR = 30.0 -- metres: one on the ground this close needs no clear line from body to body
local BOSS_HARM = 60 -- what one through the head takes from a boss

local BRAIN_AT, BRAIN_SIZE = 0.93, 0.13 -- of a big one: how far up, and how far around that, as parts of its height
local BRAIN_EVERY = 0.12 -- seconds; a shot lasts more than a frame
local HEAD_EVERY, DOWN_MS = 0.12, 1500 -- the same for a head, and how long one that lives stays down
local BODY_EVERY = 0.15 -- the same for the body
local BODY_PART = 0.25 -- of its health, for one bullet in the body where those kill
local THICK = 0.17 -- half its width, as a part of its height
local SHOULD_HURT_IN = 0.3 -- seconds in which the game itself takes health for a hit on a big one
local BODY_HARM = 25 -- and what we take when it does not

local cfg = Rules.values
local LOGGED = 25 -- shots written to vise.log in each game
local LOG_EVERY = 0.4

local next_brain, next_body, next_note, next_head = 0.0, 0.0, 0.0, 0.0
local noted = 0
local doubt: { z: Zombies.Zombie, health: number, at: number }? = nil

-- How far a point is from the line you look along, and how far along that is.
local function off_line(cx: number, cy: number, cz: number, dx: number, dy: number, dz: number, x: number, y: number, z: number): (number, number)
    local along = (x - cx) * dx + (y - cy) * dy + (z - cz) * dz
    return Game.distance(cx + dx * along, cy + dy * along, cz + dz * along, x, y, z), along
end

-- How close the line you look along comes to a piece of a body, and how far along that is.
local function off_piece(cx: number, cy: number, cz: number, dx: number, dy: number, dz: number, p: Heads.Piece): (number, number)
    local ux, uy, uz = p.tx - p.x, p.ty - p.y, p.tz - p.z
    local wx, wy, wz = p.x - cx, p.y - cy, p.z - cz
    local long, both = ux * ux + uy * uy + uz * uz, ux * dx + uy * dy + uz * dz
    local ahead, up = wx * dx + wy * dy + wz * dz, wx * ux + wy * uy + wz * uz
    local slant = long - both * both -- 0 when you look right along it
    local part = if slant > 1e-6 then math.clamp((both * ahead - up) / slant, 0, 1) else 0
    return off_line(cx, cy, cz, dx, dy, dz, p.x + ux * part, p.y + uy * part, p.z + uz * part)
end

-- The big one you aim at, and whether it is at the brain.
local function big_in_sights(): (Zombies.Zombie?, boolean)
    local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
    if cx == nil then
        return nil, false
    end
    for _, z in Zombies.list do
        local x, y, bottom, tall = nil, 0.0, 0.0, 0.0
        if z.size > 1 and Game.exists(z.ped) then
            x, y, bottom, tall = Zombies.outline(z)
        end
        if x == nil then
            continue
        end
        local at = Heads.at(z.ped, x, y, bottom + 1)
        local hx, hy, hz = at.x, at.y, at.z
        if at.down and at.known then -- its body goes on from the middle toward the head, as far as it is tall
            local far = Game.distance(x, y, bottom + 1, hx, hy, hz)
            local ux, uy, uz = (hx - x) / far, (hy - y) / far, (hz - bottom - 1) / far
            for i = 0, 8 do
                local up = tall * BRAIN_AT * (1 - i / 8) - 1
                local off, along = off_line(cx, cy, cz, dx, dy, dz, x + ux * up, y + uy * up, bottom + 1 + uz * up)
                if along > 0 and along < FURTHEST * 1.5 and off < tall * (if i == 0 then BRAIN_SIZE else THICK) then
                    return z, i == 0
                end
            end
            continue
        end
        local bx, by, bz = x - cx, y - cy, bottom + tall * BRAIN_AT - cz
        local along = bx * dx + by * dy + bz * dz
        if along > 0 and math.sqrt((bx - dx * along) ^ 2 + (by - dy * along) ^ 2 + (bz - dz * along) ^ 2) < tall * BRAIN_SIZE then
            return z, true
        end
        local flat = dx * dx + dy * dy
        local reach = if flat > 0.001 then (bx * dx + by * dy) / flat else 0
        local up = cz + dz * reach - bottom
        if reach > 0 and reach < FURTHEST * 1.5 and math.sqrt((bx - dx * reach) ^ 2 + (by - dy * reach) ^ 2) < tall * THICK and up > 0 and up < tall then
            return z, false
        end
    end
    return nil, false
end

local function shoot_big(z: Zombies.Zombie, brain: boolean, player: string)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped)
    local full = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", z.ped)
    if type(now) ~= "number" or type(full) ~= "number" then
        return
    end
    if brain and cfg.hunt_brain > 0 then
        if Game.now >= next_brain then
            next_brain = Game.now + BRAIN_EVERY
            Hits.through_head(z, math.max(1, math.floor((full - Zombies.reserve(z)) * cfg.hunt_brain / 100)), player)
            Events.fire("gain", "Right in the brain!")
        end
    elseif doubt == nil and not z.bulletproof then
        doubt = { z = z, health = now, at = Game.now }
    end
end

-- One in the head of an ordinary one: it dies, or goes down and gets up again.
local function shoot_head(z: Zombies.Zombie, player: string)
    if Game.now < next_head then
        return
    end
    next_head = Game.now + HEAD_EVERY
    z.head_hits += 1
    local needed = Shots.heads_needed(z.evolved)
    if z.head_hits >= needed then
        Hits.through_head(z, 100000, player)
        return
    end
    Zombies.hold(z, DOWN_MS / 1000 + 0.7)
    Game.knock_over(z.ped, DOWN_MS)
    Events.fire("gain", string.format("Headshot! %d more", needed - z.head_hits))
end

-- Nobody has seen yet whether the game notices bullets on a body this big.
local function settle_doubt(player: string)
    local d = doubt
    if d ~= nil and Game.now - d.at > SHOULD_HURT_IN then
        doubt = nil
        local now = if Game.exists(d.z.ped) then Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", d.z.ped) else nil
        if type(now) == "number" and now >= d.health and not Game.dead(d.z.ped) then
            Hits.bonus(d.z, BODY_HARM, player)
        end
    end
end

-- The nearest zombie in the middle of the screen, whether it is the head that you aim at, and where you hit it.
local function in_sights(player: string): (Zombies.Zombie?, boolean, number, number, number)
    local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
    if cx == nil then
        return nil, false, 0, 0, 0
    end
    local best, best_along, head = nil, FURTHEST, false
    local far = 0.0
    for _, z in Zombies.list do
        local x, y, height = nil, 0.0, 0.0
        if z.size == 1 and Game.exists(z.ped) then
            x, y, height = Game.position(z.ped)
        end
        if x == nil then
            continue
        end
        local along = (x - cx) * dx + (y - cy) * dy + (height - cz) * dz
        if along <= 0 or along >= best_along then
            continue
        end
        local ox, oy, oz = cx + dx * along - x, cy + dy * along - y, cz + dz * along - height
        if ox * ox + oy * oy + oz * oz > 9 then -- not even near
            continue
        end
        local at = Heads.at(z.ped, x, y, height)
        local off_head, at_far = off_line(cx, cy, cz, dx, dy, dz, at.x, at.y, at.z)
        local at_head, hit, limbs = false, false, 0
        if at.known then -- only what is really there, never where it would be if it stood (bug 88)
            at_head = off_head < (if at.down then REAL_HEAD_DOWN else REAL_HEAD)
            local pieces
            pieces, limbs = Heads.pieces(z.ped, at)
            for _, piece in pieces do
                local off, piece_far = off_piece(cx, cy, cz, dx, dy, dz, piece)
                if off < piece.thick and not at_head and (not hit or piece_far < at_far) then
                    at_far = piece_far
                end
                hit = hit or off < piece.thick
            end
        elseif at.down then -- nobody knows how it lies or where its head is, so any hit will do
            for _, low in { 0, 0.5, 0.9 } do -- wherever the game thinks its middle is
                at_head = at_head or off_line(cx, cy, cz, dx, dy, dz, x, y, height - low) < ON_THE_GROUND
            end
        else
            at_head = off_line(cx, cy, cz, dx, dy, dz, x, y, height + HEAD_UP) < HEAD_SIZE
            hit = math.sqrt(ox * ox + oy * oy) < CLOSE_ENOUGH and math.abs(oz) < 1.0
        end
        hit = hit or at_head
        local clear = Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", player, z.ped, true, false) ~= false
        if noted < LOGGED and Game.now >= next_note and (hit or off_head < 1) then
            next_note = Game.now + LOG_EVERY
            noted += 1
            Host.log(string.format("shot at a zombie that is %s, %.0f m away: %.2f m off its head, %s, %d arms and legs, clear line %s; %s", if at.down then "down" else "up", along, off_head, if at_head then "counts as the head" elseif hit then "counts as the body" else "a miss", limbs, tostring(clear), Heads.tell(z.ped)))
        end
        if hit and (clear or (at.down and along < NEAR)) then
            best, best_along = z, along
            head = at_head
            far = if at.known then at_far else along
        end
    end
    return best, head, cx + dx * far, cy + dy * far, cz + dz * far
end

Events.on("tick", function()
    if #Zombies.list == 0 then
        doubt = nil
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) then
        settle_doubt(player)
        if Game.call("PED::IS_PED_SHOOTING", "h->b", player) == true then
            local big, brain = big_in_sights()
            if big ~= nil then
                shoot_big(big, brain, player)
                local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
                local x, y, z = Game.position(big.ped)
                if cx ~= nil and x ~= nil then
                    local _, far = off_line(cx, cy, cz, dx, dy, dz, x, y, z)
                    Events.fire("struck", big, brain, cx + dx * far, cy + dy * far, cz + dz * far)
                end
                return
            end
        end
    end
    if Game.exists(player) and Game.call("PED::IS_PED_SHOOTING", "h->b", player) == true then
        local z, head, x, y, height = in_sights(player)
        if z ~= nil then
            Events.fire("struck", z, head, x, y, height)
        end
        if z ~= nil and Shots.proof() then -- otherwise the game's own bullets do the rest
            Zombies.stagger(z, true)
            Hits.touched(z, player)
            Shield.struck(z.ped)
            Events.fire("reeled", z)
            local full = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", z.ped)
            if z.boss then -- the game's own bullets hurt this one
                if head and cfg.head_only then
                    Hits.through_head(z, BOSS_HARM, player)
                end
            elseif head and z.headproof then -- it loses the head and keeps coming; see addons/limbs.luau
                return
            elseif head and (Shots.head_kills() or Shots.body_hurts()) then
                shoot_head(z, player)
            elseif Shots.body_hurts() and Game.now >= next_body and type(full) == "number" then
                next_body = Game.now + BODY_EVERY
                Hits.bonus(z, math.ceil(full * BODY_PART), player)
            end
        end
    end
end)

Events.on("started", function()
    noted = 0
end)

return true
end

parts["addons/get_up"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: a zombie that fell and stays down is put back on its feet. If that does not help after some tries it drops
-- dead, so that an outbreak can always end.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Zombies = require("@/core/zombies")

local LOOK_EVERY = 0.5
local AGAIN_AFTER = 3.0 -- seconds to get going before the next try
local TRIES = 3
local STANDS = 15.0 -- seconds on its feet until a fall is over: down again before that, and the tries go on where they were
local LIFT = 0.6 -- metres, from the second try on: it may be stuck in something

Settings.number({ tab = "Zombies", key = "get_up", label = "Fallen ones get up within", help = "One that stays down longer is put on its feet. 0 leaves them.", unit = " s", default = 6, min = 0, max = 30, step = 1, presets = { 0, 4, 6, 10, 20 } })

Settings.switch({ tab = "Zombies", key = "wounds_no_stop", label = "Wounds don't stop them", help = "The game keeps badly hurt people on the ground. Zombies get up all the same.", default = true })

local YOURS_FOR = 10.0 -- seconds before it went down: whoever hurt it then has killed it, when it never gets up again
local ALL = 10000 -- harm that is meant to kill

type Fall = { since: number, tries: number, next_at: number, yours: boolean?, up_at: number? }

local cfg = Rules.values
local falls: { [any]: Fall } = {}
local next_look = 0.0

local function is_down(ped: string): boolean
    return Game.call("PED::IS_PED_RAGDOLL", "h->b", ped) == true or Game.call("PED::_IS_PED_LYING_DOWN", "h->b", ped) == true
end

local function help_up(z: Zombies.Zombie, fall: Fall)
    fall.tries += 1
    fall.next_at = Game.now + AGAIN_AFTER
    if fall.tries > 1 and cfg.wounds_no_stop then
        local health = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped)
        Game.call("PED::REVIVE_INJURED_PED", "h->", z.ped)
        Zombies.no_wounds(z.ped)
        if type(health) == "number" and health > 0 then -- it gets up, but no healthier
            Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", z.ped, health, Game.NOBODY, false, false)
        end
    end
    if fall.tries > 1 then
        local x, y, height = Game.position(z.ped)
        if x ~= nil then
            Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", z.ped, x, y, height + LIFT, false, false, false, 0.0)
        end
    end
    Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", z.ped, false, false)
    z.target, z.tasked_at = nil, -100.0
    local _, _, height = Game.position(z.ped)
    Host.log(string.format("get up: one was down for %.0f s, try %d, evolved %s, health %d%%, height %.1f, badly hurt %s", Game.now - fall.since, fall.tries, tostring(z.evolved), math.floor(Zombies.health_left(z) * 100), height, tostring(Game.call("PED::IS_PED_INCAPACITATED", "h->b", z.ped) == true)))
end

Events.on("tick", function()
    if Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    if Zombies.is_ending() then
        return
    end
    for _, z in Zombies.list do
        if Zombies.is_lying(z) or z.hidden or z.lame or not Game.exists(z.ped) or Game.dead(z.ped) then
            falls[z] = nil
            continue
        end
        local fall = falls[z]
        if Game.now < z.busy_until or not is_down(z.ped) then
            if fall ~= nil then
                fall.up_at = fall.up_at or Game.now
                if fall.tries == 0 or Game.now - (fall.up_at :: number) >= STANDS then
                    falls[z] = nil
                end
            end
            continue
        end
        if fall ~= nil and fall.up_at ~= nil then
            fall.since, fall.next_at, fall.yours, fall.up_at = Game.now, 0.0, nil, nil
        end
        if fall == nil then
            falls[z] = { since = Game.now, tries = 0, next_at = 0.0, yours = nil }
        elseif cfg.get_up > 0 and Game.now - fall.since >= cfg.get_up and Game.now >= fall.next_at and fall.tries < TRIES then
            help_up(z, fall)
        end
    end
end)

Zombies.add_rule(function(z)
    local fall = falls[z]
    if fall == nil or cfg.get_up <= 0 or z.boss or fall.up_at ~= nil or fall.tries < TRIES or Game.now < fall.next_at or Game.now - fall.since < cfg.get_up then
        return nil
    elseif fall.yours == nil and Hits.lately(z, Game.now - fall.since + YOURS_FOR) then -- it went down because of you
        fall.yours, fall.next_at = true, Game.now + 1
        Hits.bonus(z, ALL, Game.call("PLAYER::PLAYER_PED_ID", "->h") :: any)
        return nil
    end
    return "a fall"
end)

local function forget(z)
    falls[z] = nil
end
Events.on("died", forget)
Events.on("removed", forget)
Events.on("ended", function()
    table.clear(falls)
end)

return true
end

parts["addons/health_bars"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: a small bar over evolved zombies and Patient Zero, for how much they can still take.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Shots = require("@/core/joined_2")("core/shots")
local Stage = require("@/core/joined_base")("ui/stage")
local Wear = require("@/core/joined_2")("core/wear")
local Zombies = require("@/core/zombies")

local OFF, HURT, ALWAYS = "Off", "Once hurt", "Always"
local MOST = 5 -- the closest ones
local FROM, BOSS_FROM = 30.0, 60.0 -- metres
local LOOK_EVERY = 0.2
local OVERHEAD = 0.9 -- metres above the middle of the body
local OVER_LYING = 0.45 -- the same for one that is down
local WIDE, HIGH = 0.9, 9 -- metres, and how high on a screen of 1080
local NARROWEST, WIDEST = 46, 110
local BOSS_WIDER = 1.8

Settings.choice({ tab = "Display", key = "health_bars", label = "Health bars", help = "Over evolved zombies and Patient Zero, while you can see them.", default = ALWAYS, options = { OFF, HURT, ALWAYS } })

local cfg = Rules.values
local kit = Host.screens
local picked: { { z: Zombies.Zombie, left: number, away: number, down: boolean } } = {}
local shown: { { x: number, y: number, wide: number, left: number, boss: boolean } } = {}
local next_look = 0.0

-- Where only shots in the head count, those are what it can still take.
local function left_of(z: Zombies.Zombie): number
    local left = Zombies.health_left(z)
    if not z.boss and Shots.head_kills() then
        left = math.min(left, 1 - z.head_hits / Shots.heads_needed(true))
    end
    return math.clamp(left, 0, 1)
end

local function pick()
    table.clear(picked)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if cfg.health_bars == OFF or Zombies.you ~= nil or not Game.exists(player) then
        return
    end
    local px, py, pz = Game.position(player)
    local bosses_only = Outbreak.mode ~= nil and Outbreak.mode == Outbreak.called("Testing") -- the others have a label there already
    for _, z in Zombies.list do
        if px == nil or z.hidden or not (z.boss or (z.evolved and not bosses_only)) or not Game.exists(z.ped) or Game.dead(z.ped) then
            continue
        end
        local x, y, height = Game.position(z.ped)
        local away = if x ~= nil then Game.distance(x, y, height, px, py, pz) else math.huge
        if away > (if z.boss then BOSS_FROM else FROM) then
            continue
        end
        local left = left_of(z)
        if left <= 0 or (cfg.health_bars == HURT and left >= 0.995) then
            continue
        end
        table.insert(picked, { z = z, left = left, away = away, down = Game.call("PED::IS_PED_RAGDOLL", "h->b", z.ped) == true or Game.call("PED::_IS_PED_LYING_DOWN", "h->b", z.ped) == true })
    end
    table.sort(picked, function(a, b)
        return a.away < b.away
    end)
    for i = #picked, 1, -1 do
        if i > MOST or Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", player, picked[i].z.ped, true, false) == false then
            table.remove(picked, i)
        end
    end
end

Events.on("tick", function()
    table.clear(shown)
    if kit == nil then
        return
    end
    if Game.now >= next_look then
        next_look = Game.now + LOOK_EVERY
        pick()
    end
    for _, p in picked do
        local z = p.z
        if table.find(Zombies.list, z) == nil or not Game.exists(z.ped) then
            continue
        end
        local x, y, height = Game.position(z.ped)
        if x == nil then
            continue
        end
        local up = height + (if p.down then OVER_LYING * z.size else math.max(OVERHEAD + Zombies.taller(z), (Wear.tops[z.ped] or 0) + 0.1))
        local sx, sy = Game.on_screen(x, y, up)
        local _, above = Game.on_screen(x, y, up + 0.5)
        if sx ~= nil and above ~= 0 then
            local wide = math.clamp(math.abs(sy - above) * 2 * 1080 * WIDE, NARROWEST, WIDEST) * (if z.boss then BOSS_WIDER else 1)
            table.insert(shown, { x = sx * kit.draw.width(), y = sy * 1080, wide = wide, left = p.left, boss = z.boss })
        end
    end
end)
Events.on("ended", function()
    table.clear(picked)
    table.clear(shown)
end)

if kit ~= nil then
    Stage.hud(function()
        if kit.busy() then
            return
        end
        for _, s in shown do
            local x = s.x - s.wide / 2
            kit.draw.rect(x - 3, s.y - 3, s.wide + 6, HIGH + 6, Look.INK)
            kit.draw.rect(x, s.y, s.wide * s.left, HIGH, if s.boss then Look.BREATH_DEEP else Look.RED)
        end
    end)
end

return true
end

parts["addons/karen"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: Krabby Karen. Now and then she turns up near the zombies, walks right up to them and tells them that they are too
-- close. Then every zombie around drops what it is doing and goes for her. She never turns and never gets away, and she
-- does not count as somebody you lost.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Karen = require("@/karen")
local Kinds = require("@/core/joined_base")("core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/joined_base")("core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Spots = require("@/core/joined_2")("core/spots")
local Stage = require("@/core/joined_base")("ui/stage")
local Zombies = require("@/core/zombies")

local TAB = "Karen"
local THINK_EVERY = 0.25
local SOONEST = 0.5 -- of the time between two visits, and as much more at most
local AGAIN = 10.0 -- seconds until the next try when there is no crowd or no room for her
local AWAY = 16.0 -- metres from the zombie she picks
local NEAR_YOU = 45.0 -- metres; it has to be a zombie you can see something of
local STOPS_AT = 5.0 -- metres from a zombie
local WALKS_FOR = 15.0 -- seconds at most, and then she says it where she stands
local WALK_EVERY = 2.0
local RUSH = 45.0 -- seconds; whoever is still busy with her then ends it at once
local LONGEST = 90.0 -- seconds; over even if none of them can get to her, or they would leave you alone for good
local CALL_EVERY = 1.0
local REACH = 4.0 -- metres
local NAMED_FROM = 35.0 -- metres
local OVER_HEAD = 1.15 -- metres above the middle of her
local SIZE = 22

Settings.switch({ tab = TAB, key = "karen", label = "Krabby Karen", help = "Now and then she tells the zombies that they are too close. They disagree.", default = true })
-- Our own one looks drawn, so with a look that is not she is one of the game's own people, as in The Loop.
local BY_LOOK, OURS, NEW_ONE = "Goes with the look", "Our own Krabby Karen", "Somebody new"
local WOMEN = { "Linda", "Vicki", "Andrea", "Iris", "Yolanda", "Emelda", "Nicole" }
Settings.choice({ tab = TAB, key = "karen_who", label = "Who plays her", help = "Goes with the look: Linda, and our own cartoon one in the Cartoony look. She changes the next time she comes.", default = BY_LOOK, options = { BY_LOOK, NEW_ONE, OURS, table.unpack(WOMEN) }, everyday = true })
Settings.number({ tab = TAB, key = "karen_every", label = "She turns up every", help = "About that often, while there are enough zombies around you.", unit = " s", default = 150, min = 30, max = 900, step = 30, presets = { 60, 120, 150, 300, 600 } })
Settings.number({ tab = TAB, key = "karen_crowd", label = "Zombies it takes", help = "So many have to be about before she comes.", default = 3, min = 1, max = 15, step = 1, presets = { 1, 3, 5, 8 } })
Settings.number({ tab = TAB, key = "karen_draws", label = "Heard from", help = "Zombies this close to her all go for her.", unit = " m", default = 60, min = 10, max = 200, step = 10, presets = { 20, 40, 60, 100, 200 } })
Settings.number({ tab = TAB, key = "karen_bites", label = "Bites she takes", help = "Until she is dead. More of them keep the zombies busy for longer.", default = 3, min = 1, max = 15, step = 1, presets = { 1, 3, 5, 10 } })

local cfg = Settings.values
local spawner = Host.new_spawner()

type Visit = {
    ped: string,
    stage: string, -- "walking", "talking" or "rushed"
    since: number, -- when that began
    next_task: number,
    bites: number,
    lasts: number, -- seconds the line takes
    words: string,
    until_at: number, -- so long the words are over her head
}
local visit: Visit? = nil
local coming = false
local game = 0
local comes_at = math.huge
local asked = false -- from the button
local next_think = 0.0

local function her_model(): string?
    local who = cfg.karen_who
    if who == BY_LOOK then
        who = if Kinds.realistic() then WOMEN[1] else OURS
    end
    if who == OURS then
        return Kinds.character(Karen.name, Karen.stand_ins)
    end
    local list = table.clone(Karen.stand_ins)
    if who ~= NEW_ONE then
        table.insert(list, 1, "cs_" .. string.lower(who)) -- they are called that in the game
    end
    return Kinds.character(NEW_ONE, list) or Kinds.character(Karen.name, {})
end

local function later()
    comes_at = Game.now + cfg.karen_every * (SOONEST + math.random())
end

local function gone()
    if visit ~= nil then
        Zombies.remove_target(visit.ped)
        visit = nil
    end
    later()
end

local function usable(z: Zombies.Zombie): boolean
    return Game.exists(z.ped) and not Game.dead(z.ped) and not z.hidden and z.lies_until == nil
end

-- The zombie closest to a point and how far it is.
local function closest(x: number, y: number, height: number): (Zombies.Zombie?, number)
    local best, away = nil, math.huge
    for _, z in Zombies.list do
        if usable(z) then
            local zx, zy, zz = Game.position(z.ped)
            local d = if zx ~= nil then Game.distance(x, y, height, zx, zy, zz) else math.huge
            if d < away then
                best, away = z, d
            end
        end
    end
    return best, away
end

local function arrived(ped: string)
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true) -- she is theirs
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
    Game.call("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", ped, 0, false)
    Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, 634, true) -- no chatting
    visit = { ped = ped, stage = "walking", since = Game.now, next_task = Game.now, bites = 0, lasts = 0, words = "", until_at = 0 }
    Host.log("karen: here she comes")
end

-- False when there is nobody to complain to, or nowhere to come from.
local function bring(player: string): boolean
    local px, py, pz = Game.position(player)
    if px == nil then
        return false
    end
    local near = {}
    for _, z in Zombies.list do
        local x, y, height = nil, 0.0, 0.0
        if usable(z) then
            x, y, height = Game.position(z.ped)
        end
        if x ~= nil and Game.distance(px, py, pz, x, y, height) < NEAR_YOU then
            table.insert(near, z)
        end
    end
    if #near < (if asked then 1 else cfg.karen_crowd) then
        return false
    end
    local x, y, z = Spots.near(near[math.random(#near)].ped, AWAY, true)
    local model = her_model()
    if x == nil or model == nil then
        Host.log("karen: not now, " .. (if model == nil then "neither she nor a stand-in is in this game" else "no room for her"))
        return false
    end
    coming = true
    local this_game = game
    spawner:spawn_async({ model = model, x = x, y = y, z = z, behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
        if ped ~= nil then
            spawner:untrack(ped)
        end
        if this_game ~= game then
            if ped ~= nil then
                Game.delete_ped(ped)
            end
            return
        end
        coming = false
        if ped == nil then
            Host.log("karen: she could not appear as " .. model .. ": " .. tostring(problem))
            later()
        else
            Host.log("karen: played by " .. model)
            arrived(ped)
        end
    end)
    return true
end

local left: { [any]: { any } } = {} -- the lines that have not had their turn, by the list they are from

local function words_in_view(ped: string): boolean
    local x, y, z = Game.position(ped)
    local px, py, pz = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if Host.screens == nil or x == nil or px == nil or Game.distance(x, y, z, px, py, pz) > NAMED_FROM then
        return false
    end
    return Game.on_screen(x, y, z + OVER_HEAD) ~= nil
end

local function speak(v: Visit, from: { any })
    if left[from] == nil or #left[from] == 0 then
        left[from] = table.clone(from)
    end
    local line = table.remove(left[from], math.random(#left[from])) :: any
    v.words, v.lasts, v.until_at = line[1], line[3], Game.now + line[3]
    Sounds.at(line[2], v.ped, 1)
    if words_in_view(v.ped) then -- they are over her head, and once is enough
        Host.log("karen: " .. line[1])
    else
        Notices.say(Karen.name .. ": " .. line[1])
    end
end

local function die(v: Visit)
    local ped = v.ped
    Host.log(string.format("karen: gone after %.0f s and %d bites", Game.now - v.since, v.bites))
    gone()
    for _, z in Zombies.list do
        if z.target == ped then
            z.target = nil -- or she would count as a victim
        end
        if z.called_to == ped then
            z.called_until = 0.0
        end
    end
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
    Game.kill(ped, Game.NOBODY)
    if Zombies.keep_body ~= nil then
        Zombies.keep_body(ped)
    end
    Game.release(ped)
    Notices.say(Karen.name .. " would like to speak to the manager. Too late")
end

local function bitten(z: Zombies.Zombie)
    local v = visit
    if v == nil or v.stage ~= "rushed" then
        z.target = nil
        return
    end
    v.bites += 1
    if v.bites >= cfg.karen_bites then
        die(v)
    elseif v.bites == 1 then
        speak(v, Karen.bitten)
    end
end

-- Everybody within earshot, also those who are eating, or have hold of somebody.
local function call_all(v: Visit, first: boolean): number
    local x, y, height = Game.position(v.ped)
    local heard = 0
    for _, z in Zombies.list do
        local zx, zy, zz = nil, 0.0, 0.0
        if usable(z) and not z.boss and not z.flees then
            zx, zy, zz = Game.position(z.ped)
        end
        if x ~= nil and zx ~= nil and Game.distance(x, y, height, zx, zy, zz) <= cfg.karen_draws then
            heard += 1
            z.called_to, z.called_until, z.called_only = v.ped, Game.now + CALL_EVERY * 2, true
            if first then
                z.busy_until, z.still_until = 0.0, math.min(z.still_until, Game.now)
                z.tasked_at = -100.0
                Grab.break_hold(z.ped) -- not your doing, so nobody you saved
            end
        end
    end
    return heard
end

local function complain(v: Visit)
    v.stage, v.since = "talking", Game.now
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", v.ped, -1)
    speak(v, Karen.lines)
end

local function go_on(v: Visit)
    if not Game.exists(v.ped) or Game.dead(v.ped) then
        gone()
        return
    end
    local x, y, height = Game.position(v.ped)
    if x == nil then
        return
    end
    local z, away = closest(x, y, height)
    if v.stage == "walking" then
        if away <= STOPS_AT or (z ~= nil and Game.now - v.since > WALKS_FOR) then
            complain(v)
        elseif z ~= nil and Game.now >= v.next_task then
            v.next_task = Game.now + WALK_EVERY
            Game.call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", v.ped, z.ped, -1, STOPS_AT - 1, 1.0)
            Game.call("PED::SET_PED_KEEP_TASK", "h,b->", v.ped, true)
        end
    elseif v.stage == "talking" then
        if Game.now - v.since >= v.lasts then
            v.stage, v.since, v.next_task = "rushed", Game.now, Game.now + CALL_EVERY
            Zombies.add_target(v.ped, bitten)
            local people = Zombies.people()
            if table.find(people, v.ped) == nil then
                table.insert(people, v.ped) -- the next look around would only be in a second
            end
            Host.log(string.format("karen: %d zombies go for her", call_all(v, true)))
        end
    elseif Game.now - v.since > (if away < REACH then RUSH else LONGEST) then
        die(v) -- they cannot get hold of her
    elseif Game.now >= v.next_task then
        v.next_task = Game.now + CALL_EVERY
        call_all(v, false)
    end
end

Events.on("started", function()
    game += 1
    coming, asked = false, false
    later()
end)

Events.on("tick", function(dt)
    spawner:tick(dt)
    if Outbreak.phase == "off" or Game.now < next_think then
        return
    end
    next_think = Game.now + THINK_EVERY
    if visit ~= nil then
        go_on(visit)
        return
    elseif coming or not (asked or (cfg.karen and Outbreak.mode.name ~= "Testing" and not Outbreak.mode.silent and Game.now >= comes_at)) then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) and not Game.dead(player) then
        if not bring(player) then
            comes_at = Game.now + AGAIN
            if asked then
                Notices.say("She needs a zombie near you to complain about")
            end
        end
        asked = false
    end
end)

-- Hers is not a body of ours any more: the game over, she walks off like anybody else.
local function leave()
    game += 1
    coming, asked = false, false
    local v = visit
    if v ~= nil then
        gone()
        if Game.exists(v.ped) and not Game.dead(v.ped) then
            Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", v.ped, false)
            Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", v.ped, false)
            Game.call("TASK::CLEAR_PED_TASKS", "h,b->", v.ped, false)
            Game.release(v.ped)
        end
    end
    spawner:cleanup("delete")
end
Events.on("ended", leave)
Events.on("unload", leave)

-- Her name over her head, and the words while she says them.
local kit = Host.screens
local tag: { x: number, y: number, words: string, loud: boolean }? = nil
Events.on("tick", function()
    tag = nil
    local v = visit
    if v == nil or kit == nil or not Game.exists(v.ped) then
        return
    end
    local x, y, z = Game.position(v.ped)
    local px, py, pz = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if x == nil or px == nil or Game.distance(x, y, z, px, py, pz) > NAMED_FROM then
        return
    end
    local sx, sy = Game.on_screen(x, y, z + OVER_HEAD)
    if sx ~= nil then
        local loud = Game.now < v.until_at
        tag = { x = sx * kit.draw.width(), y = sy * 1080, words = if loud then v.words else Karen.name, loud = loud }
    end
end)
if kit ~= nil then
    Stage.hud(function()
        local t = tag
        if t == nil or kit.busy() then
            return
        end
        local wide = kit.draw.measure(t.words, SIZE, "heavy") + 24
        kit.draw.rect(t.x - wide / 2 - 3, t.y - 45, wide + 6, 40, Look.INK)
        kit.draw.rect(t.x - wide / 2, t.y - 42, wide, 34, if t.loud then Look.CREAM else Look.YELLOW)
        kit.draw.text(t.words, t.x, t.y - 38, { size = SIZE, face = "heavy", color = Look.INK, align = "center" })
    end)
end

Settings.action({
    tab = TAB,
    key = "karen_now",
    label = "Call her now",
    help = "In a game, with a zombie near you.",
    run = function()
        if Outbreak.phase == "off" then
            Notices.say("Start a game first")
        else
            asked = true
        end
    end,
    closes = true,
})

return true
end

parts["addons/kill_limit"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: a zombie also dies once it has killed enough people.

local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Zombies = require("@/core/zombies")

Settings.switch({ tab = "Victims", key = "limit_on", label = "Kill limit", help = "Off: only the air kills them.", default = true })
Settings.number({ tab = "Victims", key = "kill_limit", label = "Kill limit size", help = "A zombie dies after this many kills.", unit = " kills", default = 10, min = 1, max = 50, step = 1, presets = { 3, 5, 10, 15, 20 } })

local cfg = Rules.values

Zombies.add_rule(function(z)
    return if cfg.limit_on and not z.boss and z.kills >= cfg.kill_limit then "limit" else nil
end)

return true
end

parts["addons/moments"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: what a fight sounds like. A zombie growls as it grabs, eats what it caught, grunts when you hit it, and falls
-- with a last breath. Further off, a horde murmurs.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Rules = require("@/core/joined_base")("core/rules")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Zombies = require("@/core/zombies")

local FEEDS_FIRST, FEEDS_EVERY, FEEDS_VARIES = 0.7, 3.0, 2.0 -- seconds
local HIT_RESTS = 0.4 -- seconds between two grunts of anybody
local HORDE = 5 -- zombies that make one
local HORDE_WITHIN = 80.0 -- metres
local HORDE_EVERY = 9.0 -- seconds: one fades in as the last fades out
local HORDE_NEAR, HORDE_FAR = 12.0, 90.0 -- metres
local LOOK_AGAIN = 2.0 -- seconds

local cfg = Rules.values
local eats: { [Zombies.Zombie]: number } = {} -- when it is heard again
local next_hit, next_horde = 0.0, 0.0

Events.on("grabbed", function(z)
    Sounds.at("grab", z.ped)
end)

Events.on("feeds", function(z)
    eats[z] = Game.now + FEEDS_FIRST
end)

Events.on("hit", function(z)
    if Game.now >= next_hit and not z.headless and not Game.dead(z.ped) then
        next_hit = Game.now + HIT_RESTS
        Sounds.at("hit", z.ped)
    end
end)

Events.on("died", function(z)
    eats[z] = nil
    if not z.headless and not z.hidden then
        Sounds.at("death", z.ped)
    end
end)
Events.on("removed", function(z)
    eats[z] = nil
end)

-- Whoever of them is nearest to the middle of those around you, when there are enough.
local function horde(): string?
    if #Zombies.list < HORDE then
        return nil
    end
    local x, y, height = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if x == nil then
        return nil
    end
    local all, sum_x, sum_y = {}, 0.0, 0.0
    for _, z in Zombies.list do
        if not z.hidden and Game.exists(z.ped) then
            local zx, zy, zz = Game.position(z.ped)
            if zx ~= nil and Game.distance(x, y, height, zx, zy, zz) < HORDE_WITHIN then
                table.insert(all, { ped = z.ped, x = zx, y = zy })
                sum_x += zx
                sum_y += zy
            end
        end
    end
    if #all < HORDE then
        return nil
    end
    local best, least = nil, math.huge
    for _, one in all do
        local off = (one.x - sum_x / #all) ^ 2 + (one.y - sum_y / #all) ^ 2
        if off < least then
            best, least = one.ped, off
        end
    end
    return best
end

Events.on("tick", function()
    for z, at in eats do
        if Game.now >= z.busy_until or not Game.exists(z.ped) then
            eats[z] = nil
        elseif Game.now >= at then
            eats[z] = Game.now + FEEDS_EVERY + math.random() * FEEDS_VARIES
            if not z.headless then
                Sounds.at("feed", z.ped)
            end
        end
    end
    if Game.now >= next_horde then
        next_horde = Game.now + LOOK_AGAIN
        local ped = if cfg.horde_volume > 0 and cfg.sounds_on and cfg.sound_volume > 0 then horde() else nil
        if ped ~= nil and Sounds.at("horde", ped, 1, HORDE_NEAR, HORDE_FAR) ~= nil then
            next_horde = Game.now + HORDE_EVERY
        end
    end
end)

Events.on("started", function()
    next_hit, next_horde = 0, Game.now + LOOK_AGAIN
end)
Events.on("ended", function()
    table.clear(eats)
end)

return true
end

parts["addons/outbreak_area"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: shows where the outbreak is. A purple ring sweeps out over the ground when it starts, and a
-- circle on the map covers the zombies until it is over. In the Outbreak mode it is never smaller than the zone.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Stage = require("@/core/joined_base")("ui/stage")
local Zombies = require("@/core/zombies")

local SWEEP = 1.8 -- seconds the ring takes to reach full size
local FADE = 1.2
local DOTS = 72 -- the ring is a row of soft dots
local EDGE = 20.0 -- metres the map circle reaches past the outermost zombie
local REDRAW = 0.2 -- the map circle is made again when its size is off by this much
local MOVE_EVERY = 0.5

Settings.switch({ tab = "Display", key = "show_ring", label = "Ring when it starts", help = "A purple ring runs out from you to where people can turn.", default = true })
Settings.switch({ tab = "Display", key = "show_area", label = "Outbreak on the map", help = "A circle on the map that follows the zombies.", default = true })

local cfg = Rules.values
local kit = Host.screens
local marks = Host.new_map_marks()
local ring: { x: number, y: number, z: number, at: number }? = nil
local dots: { { x: number, y: number, size: number, alpha: number } } = {}
local area: { id: number, radius: number }? = nil
local next_move = 0.0

local function remove_area()
    if area ~= nil then
        marks:remove_blip(area.id)
        area = nil
    end
end

local function start_ring()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local mode = Outbreak.mode :: any
    if not cfg.show_ring or kit == nil or not Game.exists(player) or (mode ~= nil and mode.silent) then
        return
    end
    local x, y, z = Game.position(player)
    if x ~= nil then
        ring = { x = x, y = y, z = z - 0.9, at = Game.now }
    end
end

local function place_dots()
    table.clear(dots)
    if ring == nil or kit == nil then
        return
    end
    local age = Game.now - ring.at
    if age >= SWEEP + FADE then
        ring = nil
        return
    end
    local out = math.min(age / SWEEP, 1)
    local radius = 1.0 + ((Outbreak.zone()) - 1.0) * (1 - (1 - out) ^ 2)
    local alpha = 0.85 * math.clamp((SWEEP + FADE - age) / FADE, 0, 1)
    for i = 1, DOTS do
        local turn = i / DOTS * math.pi * 2
        local x, y = ring.x + math.cos(turn) * radius, ring.y + math.sin(turn) * radius
        local sx, sy = Game.on_screen(x, y, ring.z)
        local _, above = Game.on_screen(x, y, ring.z + 0.5)
        if sx ~= nil and above ~= 0 then
            local metre = math.abs(sy - above) * 2 * 1080
            local size = math.clamp(metre * radius * 0.2, 16, 220)
            table.insert(dots, { x = sx * kit.draw.width(), y = sy * 1080, size = size, alpha = alpha })
        end
    end
end

local function move_area()
    local mode = Outbreak.mode :: any
    if not cfg.show_area or #Zombies.list == 0 or (mode ~= nil and (mode.silent or (mode.quest ~= nil and mode.quest.quiet))) then
        remove_area()
        return
    end
    local spots = {}
    local cx, cy, cz = 0.0, 0.0, 0.0
    for _, zombie in Zombies.list do
        local x, y, z = nil, 0.0, 0.0
        if Game.exists(zombie.ped) then
            x, y, z = Game.position(zombie.ped)
        end
        if x ~= nil then
            table.insert(spots, { x = x, y = y })
            cx, cy, cz = cx + x, cy + y, cz + z
        end
    end
    if #spots == 0 then
        return
    end
    cx, cy, cz = cx / #spots, cy / #spots, cz / #spots
    local radius = 0.0
    for _, spot in spots do
        radius = math.max(radius, Game.distance(spot.x, spot.y, 0, cx, cy, 0))
    end
    radius += EDGE
    local wide, zx, zy, zz = Outbreak.zone()
    if zx ~= nil then -- it covers all of where people can turn, and grows when they get out of it
        cx, cy, cz, radius = zx, zy, zz, wide
        for _, spot in spots do
            radius = math.max(radius, Game.distance(spot.x, spot.y, 0, cx, cy, 0) + EDGE)
        end
    end
    if area ~= nil and math.abs(radius - area.radius) <= area.radius * REDRAW and radius >= wide and area.radius >= (if zx ~= nil then wide else 0) then
        marks:set_blip_coords(area.id, cx, cy, cz)
        return
    end
    remove_area()
    local id = marks:add_radius_blip(cx, cy, cz, radius)
    if id ~= nil then
        area = { id = id, radius = radius }
    end
end

Events.on("started", start_ring)
Events.on("tick", function()
    marks:tick()
    place_dots()
    if Game.now >= next_move then
        next_move = Game.now + MOVE_EVERY
        move_area()
    end
end)
Settings.on_change("circle_color", remove_area) -- the next look makes it again
Events.on("ended", remove_area)
Events.on("unload", function()
    marks:cleanup()
    area = nil
end)

if kit ~= nil then
    Stage.hud(function()
        local dot = if #dots > 0 and not kit.busy() then kit.draw.picture("@/assets/puff.png") else nil
        if dot ~= nil then
            local r, g, b = Look.BREATH_DEEP[1], Look.BREATH_DEEP[2], Look.BREATH_DEEP[3]
            for _, d in dots do
                kit.draw.image(dot, d.x - d.size / 2, d.y - d.size / 4, d.size, d.size / 2, { r, g, b, d.alpha })
            end
        end
    end)
end

return true
end

parts["addons/police"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: the police. Killing a zombie is not a crime, and when zombies kill people a few officers turn
-- up and go for the zombies, not for you. Officers can be bitten and turn like anyone else.

local Conduct = require("@/core/joined")("core/conduct")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Shots = require("@/core/joined_2")("core/shots")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")

local MODELS = { "s_m_x_vc_policedispatch_00", "s_f_x_vc_policedispatch_00", "s_m_x_vb_policedispatch_00", "s_f_x_vb_policedispatch_00" }
local SQUAD = 2
local AT_ONCE = 4
local FIRST_AFTER = 8.0 -- seconds from the first death to the first squad
local NEXT_AFTER = 25.0
local AWAY = 38.0 -- metres from you, out of sight where possible
local TOO_FAR = 150.0
local THINK_EVERY = 0.25
local SLOWS = 0.3 -- how often an officer's shot slows its zombie down
local CALM_EVERY = 1.0 -- seconds between two times that the same officer is stopped
local SHIELD = { "LAW::_SUPPRESS_WITNESS_REPORTS_FOR_PED", "LAW::_SET_WANTED_ACTION_IGNORED_FOR_PED", "PLAYER::SET_POLICE_IGNORE_PLAYER" }
local COP_HARM = 50 -- and the health it takes when their bullets kill

Settings.switch({ tab = "Police", key = "zombies_no_crime", label = "Killing zombies is legal", help = "No stars for fighting zombies, and the police leave you alone. Going for people still counts, a stray bullet does not.", default = true })
Settings.switch({ tab = "Police", key = "police_come", label = "Police come for zombies", help = "Officers turn up once zombies start killing. They can turn too.", default = true })
Settings.number({ tab = "Police", key = "police_most", label = "Most officers", help = "So an outbreak still burns itself out.", default = 8, min = 2, max = 20, step = 2, presets = { 4, 8, 12, 20 } })

type Officer = { ped: string, target: string?, tasked_at: number }

local cfg = Rules.values
local officers: { Officer } = {}
local spawner = Host.new_spawner()
local coming = 0
local sent = 0
local next_squad = math.huge
local next_think = 0.0
local running = false
local wanted_before: number? = nil
local shielded: string? = nil -- you, while nothing you do counts as a crime
local MOST_STARS = "police_most_stars" -- saved while we allow none, for when the game stops halfway
local most_stars: number? = nil -- how many the game allowed
local calmed: { [string]: number } = {} -- officers who were after you, and when they were stopped
local tidied = false

-- Wanted level ------------------------------------------------------------------------------------

-- While all you do is fight zombies, nothing you do counts: nobody reports you, the police look past you and the game
-- gives no stars. It is better than taking a star back, because by then they know your face and clothes, and shoot.
local function shield(player: string, on: boolean)
    local who = if on then player else nil
    if who ~= shielded then
        if shielded ~= nil and Game.exists(shielded) then
            for _, name in SHIELD do
                Game.call(name, "h,b->", shielded, false)
            end
        end
        shielded = who
        Host.log(if on then "police: fighting zombies is no crime from here" else "police: what you do counts again")
    end
    if who ~= nil then
        for _, name in SHIELD do
            Game.call(name, "h,b->", who, true)
        end
        if most_stars == nil then
            local most = Game.call("PLAYER::GET_MAX_WANTED_LEVEL", "->i32")
            if type(most) == "number" and most > 0 then
                most_stars = most
                Host.save(MOST_STARS, most)
            end
        end
        if most_stars ~= nil then
            Game.call("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", 0)
        end
    elseif most_stars ~= nil then
        Game.call("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", most_stars)
        most_stars = nil
        Host.save(MOST_STARS, nil)
    end
end

-- Stops an officer who goes for you all the same. Ours get a zombie to go for instead.
local function calm(player: string)
    for ped, at in calmed do
        if Game.now - at > CALM_EVERY then
            calmed[ped] = nil
        end
    end
    for _, ped in Zombies.people() do
        if calmed[ped] == nil and Game.exists(ped) and not Game.dead(ped) and Game.is_cop(ped) and Game.call("PED::IS_PED_IN_COMBAT", "h,h->b", ped, player) == true then
            calmed[ped] = Game.now
            Game.call("TASK::CLEAR_PED_TASKS", "h,b->", ped, false)
            for _, officer in officers do
                if officer.ped == ped then
                    officer.target, officer.tasked_at = nil, -100.0
                end
            end
            Host.log("police: an officer went for you over a zombie, stopped")
        end
    end
end

-- Stars you already had when the game began are left alone, and so are those for going for people, or for being a
-- zombie yourself.
local function forgive(player: string)
    local wanted = Game.call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", player)
    if type(wanted) ~= "number" then
        return
    end
    local innocent = not Conduct.a_crime() and Zombies.you == nil
    if wanted ~= (wanted_before or 0) then
        Host.log(string.format(if wanted_before == nil then "police: %d stars from before this game" else "police: %d stars now", wanted))
    end
    if wanted_before == 0 and wanted > 0 and innocent then
        Game.call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", player)
        Host.log(string.format("took back %d stars that came from fighting zombies", wanted))
        wanted = 0
    end
    shield(player, wanted == 0 and innocent)
    if shielded ~= nil then
        calm(player)
    end
    wanted_before = wanted
end

-- Officers ----------------------------------------------------------------------------------------

local function nearest_zombie(ped: string): string?
    local x, y, z = Game.position(ped)
    if x == nil then
        return nil
    end
    local best, best_distance = nil, math.huge
    for _, zombie in Zombies.everyone() do
        local zx, zy, zz = Game.position(zombie.ped)
        if zx ~= nil and not Game.dead(zombie.ped) then
            local d = Game.distance(x, y, z, zx, zy, zz)
            if d < best_distance then
                best, best_distance = zombie.ped, d
            end
        end
    end
    return best
end

local function send_squad(player: string)
    local x, y, z = Spots.near(player, AWAY, true)
    if x == nil then
        return
    end
    for i = 1, math.min(SQUAD, cfg.police_most - sent, AT_ONCE - #officers - coming) do
        local model = MODELS[math.random(#MODELS)]
        coming += 1
        sent += 1
        spawner:spawn_async({
            model = model,
            x = x + i * 1.2 - 1.2,
            y = y,
            z = z,
            behavior = "none",
            loadout = Host.POLICE_WEAPONS,
            timeout_ms = 8000,
        }, function(ped: string?, problem: string?)
            coming = math.max(0, coming - 1)
            if ped == nil then
                sent -= 1
                Host.problem("an officer could not appear: " .. tostring(problem))
                return
            end
            spawner:untrack(ped)
            if not running then
                Game.delete_ped(ped)
                return
            end
            Game.make_cop(ped)
            Zombies.add_target(ped)
            table.insert(officers, { ped = ped, target = nil, tasked_at = -100.0 })
        end)
    end
end

-- Lets the game have an officer back.
local function dismiss(index: number)
    local officer = table.remove(officers, index) :: Officer
    Zombies.remove_target(officer.ped)
    Game.release(officer.ped)
end

local function command(player: string)
    for i = #officers, 1, -1 do
        local officer = officers[i]
        if not Game.exists(officer.ped) or Game.dead(officer.ped) then
            dismiss(i)
            continue
        end
        local x, y, z = Game.position(officer.ped)
        local px, py, pz = Game.position(player)
        if x ~= nil and px ~= nil and Game.distance(x, y, z, px, py, pz) > TOO_FAR then
            dismiss(i)
            continue
        end
        local target = officer.target
        if target ~= nil and Shots.proof() and math.random() < SLOWS and Game.call("PED::IS_PED_SHOOTING", "h->b", officer.ped) == true then
            for _, zombie in Zombies.list do
                if zombie.ped == target then
                    Zombies.stagger(zombie, false)
                    if Shots.cops_hurt() and not zombie.boss then
                        Game.damage(target, COP_HARM, officer.ped)
                    end
                end
            end
        end
        local busy = target ~= nil and Game.exists(target) and not Game.dead(target) and Game.now - officer.tasked_at < 6.0
        if not busy and not Grab.is_held(officer.ped) then
            officer.target = nearest_zombie(officer.ped)
            officer.tasked_at = Game.now
            if officer.target ~= nil then
                Game.fight(officer.ped, officer.target)
            end
        end
    end
end

-- An officer who has turned is a zombie now, so nobody here gives them orders any more.
Events.on("turned", function(z)
    for i, officer in officers do
        if officer.ped == z.ped then
            table.remove(officers, i)
            break
        end
    end
end)

Events.on("bitten", function()
    if next_squad == math.huge then
        next_squad = Game.now + FIRST_AFTER
    end
end)

Events.on("started", function()
    running = true
    sent = 0
    next_squad = math.huge
    wanted_before = nil
    table.clear(calmed)
end)

Events.on("ended", function()
    running = false
    coming = 0
    spawner:cleanup("delete")
    for i = #officers, 1, -1 do
        dismiss(i)
    end
end)

Events.on("tick", function(dt)
    spawner:tick(dt)
    if not tidied then
        tidied = true
        local most = Host.load(MOST_STARS)
        if type(most) == "number" then
            if Game.call("PLAYER::GET_MAX_WANTED_LEVEL", "->i32") == 0 then
                Game.call("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", most)
            end
            Host.save(MOST_STARS, nil)
        end
    end
    if Game.now < next_think or not (Conduct.watching() or shielded ~= nil) then
        return
    end
    next_think = Game.now + THINK_EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    if cfg.zombies_no_crime and Conduct.watching() then
        forgive(player)
    else
        shield(player, false)
    end
    if not running then
        return
    end
    command(player)
    if cfg.police_come and Game.now >= next_squad and #Zombies.everyone() > 0 then
        next_squad = Game.now + NEXT_AFTER
        if sent < cfg.police_most and #officers + coming < AT_ONCE then
            if sent == 0 then
                Notices.say("Somebody called the police")
            end
            Events.fire("police_sent", sent == 0)
            send_squad(player)
        end
    end
end)

Events.on("unload", function()
    running = false
    shield("", false)
    spawner:cleanup("delete")
    for _, officer in officers do
        Game.delete_ped(officer.ped)
    end
    table.clear(officers)
end)

return true
end

parts["addons/powers"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: evolved zombies use their kind's special power. This runs the warning, the power and the rest
-- after it. The powers themselves are listed in powers.luau.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Notices = require("@/core/joined_base")("ui/notices")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Throws = require("@/core/joined_2")("core/throws")
local Zombies = require("@/core/zombies")

local FIRST_REST = 4.0 -- seconds after evolving
local YOU_STAND = 1.4 -- the longest your own power keeps you on the spot, after the warning
local AFTERMATH = 8.0 -- seconds in which someone it hit can still die of it

type Use = any

Settings.switch({ tab = "Powers", key = "powers", label = "Special powers", help = "Evolved zombies use the power of their kind.", default = true })
Settings.number({ tab = "Powers", key = "power_rest", label = "Rest between powers", help = "For each zombie.", unit = " s", default = 15, min = 5, max = 60, step = 5, presets = { 5, 10, 15, 30, 60 } })
Settings.number({ tab = "Powers", key = "power_strength", label = "Power damage", help = "What powers do to you and everyone else.", unit = "%", default = 100, min = 0, max = 300, step = 25, presets = { 0, 50, 100, 200, 300 } })

local cfg = Rules.values
local powers: { [string]: any } = {}
local ready_at: { [Zombies.Zombie]: number } = {}
local using: { Use } = {}
local hit: { [string]: { z: Zombies.Zombie, until_when: number } } = {}
local try_until = 0.0 -- the "now" button is waiting for a zombie that can

local ok, list = pcall(require, "@/powers")
if not ok or type(list) ~= "table" then
    Host.problem("powers.luau is broken, so there are no powers: " .. tostring(list))
    list = {}
end
for _, entry in list :: any do
    local loaded, power = pcall(entry.load)
    if loaded and type(power) == "table" and type(power.label) == "string" then
        powers[entry.name] = power
        Settings.switch({ tab = "Powers", key = "power_" .. entry.name, label = power.label, help = power.help, default = true })
    else
        Host.problem(string.format("power '%s' did not load: %s", tostring(entry.name), tostring(power)))
    end
end
for _, kind in Kinds.list do
    if kind.power ~= nil and powers[kind.power] == nil then
        Host.log(string.format("%s has a power called '%s', which does not exist", kind.name, kind.power))
    end
end

Settings.action({
    tab = "Powers",
    key = "power_now",
    label = "Use a power now",
    help = "One evolves first if none has. Needs an outbreak.",
    run = function()
        try_until = Game.now + 2.0
        for _, z in Zombies.list do
            if z.evolved then
                return
            end
        end
        Zombies.evolve_one()
    end,
    closes = true,
})

-- What powers can do to people -------------------------------------------------------------------

-- Knocks someone off their feet and pushes them, in metres a second.
local function hurt(z: Zombies.Zombie, ped: string, damage: number)
    local full = math.floor(damage * cfg.power_strength / 100)
    if full > 0 then
        Zombies.hurt(z, ped, full)
    end
    hit[ped] = { z = z, until_when = Game.now + AFTERMATH }
end

-- People within so many metres: { ped, distance, dx, dy }, where dx and dy point from the zombie to them.
local function near(use: Use, metres: number): { any }
    local found = {}
    local everyone = if use.z.remote then {} else table.clone(Zombies.people())
    table.insert(everyone, use.player)
    for _, ped in everyone do
        if Game.exists(ped) and not Game.dead(ped) and not Zombies.is_zombie(ped) and not Game.in_vehicle(ped) then
            local x, y, z = Game.position(ped)
            if x ~= nil then
                local dx, dy = x - use.x, y - use.y
                local flat = math.sqrt(dx * dx + dy * dy)
                if flat <= metres and math.abs(z - use.height) < 2.5 * use.z.size then
                    local by = math.max(flat, 0.01)
                    table.insert(found, { ped = ped, distance = flat, dx = dx / by, dy = dy / by })
                end
            end
        end
    end
    return found
end

-- One zombie using its power ----------------------------------------------------------------------

local function locate(use: Use): boolean
    local x, y, height = Game.position(use.z.ped)
    if x == nil then
        return false
    end
    use.x, use.y, use.height = x, y, height
    return true
end

local function aim(use: Use)
    if use.z == Zombies.you then -- wherever you are facing
        local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", use.z.ped) or 0.0
        use.dx, use.dy = -math.sin(heading), math.cos(heading)
        return
    end
    if not Game.exists(use.target) then
        return
    end
    local x, y = Game.position(use.target)
    if x == nil then
        return
    end
    local dx, dy = x - use.x, y - use.y
    local flat = math.sqrt(dx * dx + dy * dy)
    if flat > 0.1 then
        use.dx, use.dy = dx / flat, dy / flat
        Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", use.z.ped, math.atan2(-use.dx, use.dy))
    end
end

local function begin(z: Zombies.Zombie, power: any, target: string, player: string, dx: number?, dy: number?)
    ready_at[z] = Game.now + (power.rest or cfg.power_rest) + power.warn + power.lasts
    local why = if power.stopped ~= nil then power.stopped() else nil
    if why ~= nil then
        Notices.say(why)
        return
    end
    Grab.break_hold(z.ped)
    local use: Use
    use = {
        z = z,
        body = z.ped,
        power = power,
        target = target,
        player = player,
        since = Game.now,
        started = false,
        x = 0,
        y = 0,
        height = 0,
        dx = dx or 0,
        dy = dy or 1,
        done = {},
        near = function(metres: number)
            return near(use, metres)
        end,
        hurt = function(ped: string, damage: number)
            if ped == use.player and cfg.harmless then
                return
            end
            hurt(z, ped, damage)
        end,
        throw = Throws.throw,
        rest = function(seconds: number)
            ready_at[z] = math.max(ready_at[z] or 0, Game.now + seconds)
        end,
    }
    if not locate(use) then
        return
    end
    Zombies.hold(z, power.warn + (if z == Zombies.you then math.min(power.lasts, YOU_STAND) else power.lasts))
    table.insert(using, use)
    Notices.say(string.format("%s: %s", (z.kind :: Kinds.Kind).name, power.label))
    Sounds.at(power.sound, z.ped)
    if not z.remote then
        aim(use)
        Events.fire("power_began", z, target, use.dx, use.dy)
    end
end
-- The host's zombie has begun with it, in a co-op game. Here it can only do something to you.
Events.on("power_from", function(z, target, dx, dy)
    local power = if z.kind ~= nil and z.kind.power ~= nil then powers[z.kind.power] else nil
    if power ~= nil and Game.exists(z.ped) and not Game.dead(z.ped) then
        begin(z, power, target, Game.call("PLAYER::PLAYER_PED_ID", "->h"), dx, dy)
    end
end)

-- Returns true when it is over.
local function carry_on(use: Use, dt: number): boolean
    local z, power = use.z, use.power
    if z.ped ~= use.body or not Game.exists(z.ped) or Game.dead(z.ped) or not locate(use) then
        return true
    end
    local into = Game.now - use.since - power.warn
    if into < 0 then
        aim(use)
        if power.warning ~= nil then
            power.warning(use, dt)
        end
        return false
    end
    if not use.started then
        use.started = true
        if power.start ~= nil then
            power.start(use)
        end
    end
    if into >= power.lasts then
        return true
    end
    return power.frame ~= nil and power.frame(use, into, dt) == true
end

local function choose(player: string)
    for _, z in Zombies.list do
        local power = if z.kind ~= nil and z.kind.power ~= nil then powers[z.kind.power] else nil
        if power == nil or z.remote or not Game.exists(z.ped) then
            continue
        end
        if Game.now < try_until then
            try_until = 0.0
            begin(z, power, z.target or player, player)
            return
        end
        if ready_at[z] == nil then
            ready_at[z] = Game.now + FIRST_REST
        end
        local target = z.target
        if
            Game.now < ready_at[z]
            or not cfg["power_" .. z.kind.power]
            or Game.now < z.still_until
            or Grab.is_holding(z.ped)
            or target == nil
            or not Game.exists(target)
            or Game.dead(target)
        then
            continue
        end
        local x, y, height = Game.position(z.ped)
        local tx, ty, tz = Game.position(target)
        if
            x ~= nil
            and tx ~= nil
            and Game.distance(x, y, if z.size > 1 then tz else height, tx, ty, tz) <= power.reach
            and Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", z.ped, target, true, false) ~= false
        then
            begin(z, power, target, player)
        end
    end
end

-- You, in a mode where you are one of them. The testing mode also passes who the power is aimed at, and your ped.
Events.on("use_power", function(z, target, player)
    local power = if z.kind ~= nil then powers[z.kind.power] else nil
    if power ~= nil then
        begin(z, power, target or z.ped, player or z.ped)
    end
end)

Events.on("tick", function(dt)
    for ped, h in hit do
        if Game.now >= h.until_when or not Game.exists(ped) then
            hit[ped] = nil
        elseif Game.dead(ped) then
            hit[ped] = nil
            Zombies.credit(h.z, ped)
        end
    end
    for i = #using, 1, -1 do
        local use = using[i]
        local fine, over = pcall(carry_on, use, dt)
        if not fine then
            Host.problem(string.format("the power '%s' failed: %s", use.power.label, tostring(over)))
        end
        if over or not fine then
            table.remove(using, i)
            use.z.still_until = math.min(use.z.still_until, Game.now)
            use.z.tasked_at = -100.0 -- off after someone again straight away
        end
    end
    if not cfg.powers or #Zombies.list == 0 then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) then
        choose(player)
    end
end)

Events.on("died", function(z)
    ready_at[z] = nil
end)
Events.on("ended", function()
    table.clear(using)
    table.clear(hit)
    table.clear(ready_at)
    try_until = 0.0
end)

return true
end

parts["addons/profile"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: the criminal profile of Jason and Lucia. The game makes it worse for a zombie as it does for a person. The
-- plugin of the mod (plugins/gto-profile.asi, source in native/) stops that before the game counts it, for the zombies
-- it hears about here; so nothing shows either. Going for real people still counts. Where the plugin cannot work, and
-- for whatever gets past it, a score that moves is put back in the next frame.

local Conduct = require("@/core/joined")("core/conduct")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Zombies = require("@/core/zombies")

local OWN_FAULT_FOR = 5.0 -- seconds after going for a person in which a worse profile is your own doing
local NOTICED = 0.01 -- the score goes from 10 down to -100
local SAME = 0.005
local ANSWERS_WITHIN = 5.0
local LINES = { skipped = 6, counted = 20 } -- in the log, for each game
local MOST_OWED = 12
local GET, SET = "PLAYER::_GET_STORY_CHARACTER_TEMPERAMENT_VALUE", "PLAYER::_SET_STORY_CHARACTER_TEMPERAMENT_VALUE"
local HELD = "profile_quiet_on" -- saved by versions 46 to 48, which used a switch of the game that can stay on in a save
local HOLD_BACK = "PLAYER::_SET_STORY_CHARACTER_TEMPERAMENT_SUPPRESSED"
local OWED = "profile_owed" -- scores that were put back. A save made just before that has the worse one
local TELL, SAYS = "gto.profile", "gto.profile.says"

Settings.switch({ tab = "Police", key = "profile_kept", label = "Profile stays as it is", help = "Fighting zombies never counts for your criminal profile. Going for real people still does.", default = true })

Settings.switch({ tab = "Police", key = "profile_quiet", label = "No purple face in a game", help = "The game hears of nothing you do to anybody, until you really go for people. Off: only what is known to be a zombie is kept out.", default = true })

type Character = { name: string, key: number, score: number?, put_back: number }

local cfg = Rules.values
local characters: { Character } = {}
for _, name in { "jason", "lucia" } do
    table.insert(characters, { name = name, key = Host.hash(name), score = nil, put_back = 0 })
end
local checked = false
local owed: { [string]: { kept: number, low: { number } } } = {}

local function score_of(c: Character): number?
    local score = Game.call(GET, "i32->f32", c.key)
    return if type(score) == "number" and score == score and score >= -200 and score <= 200 then score else nil
end

-- The plugin ------------------------------------------------------------------------------------------

local asked_at: number? = nil
local ready: number? = nil -- how many of the two functions it stands in front of
local told: { [string]: boolean } = {} -- the last thing it heard about "on" and "all on"
local skipped, counted = 0, 0
local lines = { skipped = 0, counted = 0 }

Settings.info({
    tab = "Police",
    key = "profile_state",
    label = "Profile protection",
    help = "Works: no purple face for a zombie. Partly: the face can show, but your score comes back.",
    has_help = true,
    text = function()
        return if ready == 2 then "Works" elseif asked_at == nil then "Load a save first" else "Partly"
    end,
})

local function switch(what: string, on: boolean)
    if ready ~= nil and told[what] ~= on then
        told[what] = on
        Host.tell_plugin(TELL, what .. (if on then "on" else "off"))
    end
end

local function in_hex(ped: string): string
    return (string.gsub(ped, ".", function(c)
        return string.format("%02x", string.byte(c))
    end))
end

local heard_of: { [string]: boolean } = {} -- in this game

local function is_zombie(z)
    if #z.ped == 16 and not heard_of[z.ped] then
        heard_of[z.ped] = true
        Host.tell_plugin(TELL, "add " .. in_hex(z.ped))
    end
end

Events.on("lies", is_zombie) -- a victim that gets up later
Events.on("turned", is_zombie)
Events.on("body_ready", is_zombie)
Events.on("grabbed", function(_, target)
    if target ~= Game.call("PLAYER::PLAYER_PED_ID", "->h") then -- a bullet for the zombie easily hits who it holds
        is_zombie({ ped = target })
    end
end)

Host.on_plugin(SAYS, function(text: string)
    local what, rest, times = string.match(text, "^(%a+) (%w+) ?(%d*)$")
    if what == "ready" then
        ready = tonumber(rest) or 0
        table.clear(told)
        Host.log(if ready == 2 then "profile: the plugin is there, zombies are not counted" else string.format("profile: the plugin is there, but only %d of 2 parts fit this game. Changes are put back", ready :: number))
    elseif what == "skipped" or what == "counted" then
        local n = tonumber(times) or 1
        if what == "skipped" then
            skipped += n
        elseif Conduct.watching() then
            counted += n
        else
            return -- not about us
        end
        lines[what] += 1
        if lines[what] <= LINES[what] then
            Host.log(string.format("profile: event %s %s %d times", rest, if what == "skipped" then "was for a zombie, not counted," else "was for no zombie of ours, counted,", n))
        end
    end
end)

local function ask()
    if asked_at == nil then
        asked_at = Game.now
        Host.tell_plugin(TELL, "hello")
    elseif ready == nil and asked_at ~= math.huge and Game.now - (asked_at :: number) > ANSWERS_WITHIN then
        asked_at = math.huge
        Host.log("profile: the plugin does not answer. Changes are put back instead")
    end
end

-- Putting back ----------------------------------------------------------------------------------------

-- A save can be made in the moment between the change and putting it back, and the game closed after that. So what was
-- put back is remembered, and a save that comes up with just that worse score gets the right one.
local function remember(c: Character, kept: number, low: number)
    local mine = owed[c.name]
    if mine == nil or math.abs(mine.kept - kept) > SAME then
        mine = { kept = kept, low = {} }
        owed[c.name] = mine
    end
    for _, one in mine.low do
        if math.abs(one - low) < SAME then
            return
        end
    end
    if #mine.low < MOST_OWED then
        table.insert(mine.low, low)
        Host.save(OWED, owed)
    end
end

local function repair()
    if Host.load(HELD) then
        for _, c in characters do
            Game.call(HOLD_BACK, "u32,b->", c.key, false)
        end
    end
    local before = Host.load(OWED)
    if type(before) ~= "table" then
        return
    end
    for _, c in characters do
        local mine, score = before[c.name], score_of(c)
        if type(mine) == "table" and type(mine.kept) == "number" and type(mine.low) == "table" and score ~= nil then
            for _, low in mine.low do
                if type(low) == "number" and math.abs(low - score) < SAME then
                    Game.call(SET, "u32,f32->", c.key, mine.kept)
                    Host.log(string.format("profile: this save had %.2f for %s from the middle of a game, now %.2f again", low, c.name, mine.kept))
                    break
                end
            end
        end
    end
    Host.save(OWED, {})
end

local function look(c: Character, own_fault: boolean)
    local score = score_of(c)
    if score == nil then
        return
    end
    local kept = c.score
    if kept == nil or score > kept or own_fault then
        c.score = score
    elseif kept - score > NOTICED then
        Game.call(SET, "u32,f32->", c.key, kept)
        c.put_back += 1
        remember(c, kept, score)
        if c.put_back <= 3 then -- the total comes at the end
            Host.log(string.format("profile: %s went from %.2f to %.2f over a zombie, put back", c.name, kept, score))
        end
    end
end

local function let_go()
    for _, c in characters do
        if c.score ~= nil then
            Host.log(string.format("profile: %s put back %d times, now %.2f", c.name, c.put_back, score_of(c) or 0))
        end
        c.score, c.put_back = nil, 0
    end
    if ready ~= nil then
        Host.log(string.format("profile: %d events were for zombies and not counted, %d were not", skipped, counted))
    end
    skipped, counted = 0, 0
    lines.skipped, lines.counted = 0, 0
end

Events.on("tick", function()
    if not checked then
        if not Game.exists(Game.call("PLAYER::PLAYER_PED_ID", "->h")) then -- in the start menu there is no save yet
            return
        end
        checked = true
        repair()
    end
    ask()
    switch("", cfg.profile_kept) -- also between games: a body can lie there for long
    local own_fault = Zombies.you == nil and Conduct.a_crime() and Conduct.since() < OWN_FAULT_FOR
    -- The body that a cut-off head belongs to, somebody who is just getting another body: for the game those are people that
    -- nobody told it about. Their changes were put back anyway, but by then the face had shown.
    switch("all ", cfg.profile_kept and (Zombies.you ~= nil or (cfg.profile_quiet and Conduct.watching() and not own_fault)))
    if cfg.profile_kept and Conduct.watching() then
        for _, c in characters do
            look(c, own_fault)
        end
    elseif characters[1].score ~= nil or characters[2].score ~= nil then
        let_go()
    end
end)

-- A new game starts from what the profile is now, also when another save was loaded since.
Events.on("started", function()
    table.clear(heard_of)
    for _, c in characters do
        c.score = nil
    end
end)

Events.on("unload", function()
    let_go()
    switch("", false)
    switch("all ", false)
end)

return { repair = repair }
end

parts["addons/scorecard"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: the scorecards at the bottom right. A small one while you play, and a big one when it is over.
-- What is on them comes from the mode: see `card` and `result` in modes.luau.

local Daily = require("@/core/joined_tricks")("core/daily")
local Drops = require("@/core/joined")("core/drops")
local Events = require("@/core/joined_base")("core/events")
local Fit = require("@/core/joined_screens")("ui/fit")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Makers = require("@/makers")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Stage = require("@/core/joined_base")("ui/stage")
local Tally = require("@/core/joined_extras_2")("core/tally")

local EDGE = 24 -- from the right and the bottom of the screen
local STAYS = 15.0 -- seconds the big one stays up
local SLIDE = 0.35
local GAIN_FOR = 2.0 -- seconds a "+200" shows
local SMALL_W, SMALL_H = 420, 236
local BIG_W, BIG_H = 640, 680
local BIG = 0.9 -- how large it is drawn
local SMALL_ROOM, BIG_ROOM = 254, 408 -- how wide the words at the top may be, before they run into the can
local CAN = 172 -- from the right edge of the big one: the can looks out over its top there, and no words go behind it
local COLUMN = 180 -- how wide one of the four numbers on the small one may be

Settings.switch({ tab = "Display", key = "show_hud", label = "Scorecard while you play", help = "The small one at the bottom right.", default = true })
Settings.switch({ tab = "Display", key = "show_result", label = "Scorecard at the end", help = "The big one with all your numbers.", default = true })

local cfg = Settings.values
local kit = Host.screens
local result: any = nil
local result_at = 0.0
local gain = ""
local gain_at = -100.0

Events.on("started", function()
    result = nil
    gain_at = -100.0
end)
Events.on("gain", function(words)
    gain = words
    gain_at = Game.now
end)
-- With friends in the game their kills are in it too.
local function name_of(stat: any): string
    return if Score.team and stat[1] == "Your kills" then "Kills together" else stat[1]
end
local function show(new)
    for _, stat in new.stats do
        stat[1] = name_of(stat)
    end
    result = new
    result_at = Game.now
end
Events.on("result", show)
Events.on("show_card", show)

local function words(text: string, x: number, y: number, size: number, color: { number }, align: string?, face: string?)
    kit.draw.text(text, x, y, { size = size, face = face or "heavy", color = color, align = align })
end

-- The same, made smaller when it is wider than the room there is.
local function fitted(text: string, x: number, y: number, size: number, room: number, face: string?, color: { number }?, align: string?): number
    local fits, wide = Fit.size(text, size, face or "heavy", room)
    words(text, x, y + (size - fits) / 2, fits, color or Look.INK, align, face)
    return wide
end

local function backing(name: string, x: number, y: number, w: number, h: number, band: number)
    local picture = kit.draw.picture("@/assets/" .. name .. ".png")
    if picture ~= nil then
        kit.draw.image(picture, x, y, w, h)
        return
    end
    kit.draw.rect(x + 3, y + 43, w - 14, h - 58, Look.INK)
    kit.draw.rect(x + 9, y + 49, w - 26, h - 70, Look.CREAM)
    kit.draw.rect(x + 9, y + 49, w - 26, band, Look.YELLOW)
end

-- A few words on a strip above a card, from this edge on.
local function tag(text: string, x: number, y: number, color: { number }, from_right: boolean)
    local w = kit.draw.measure(text, 28, "heavy") + 32
    local left = if from_right then x - w else x
    kit.draw.rect(left, y, w, 48, Look.INK)
    kit.draw.rect(left + 5, y + 5, w - 10, 38, color)
    words(text, left + 16, y + 7, 28, Look.CREAM)
end

-- In a co-op game: everybody's kills and headshots. Its right and its lower edge, and how large.
local ROW, NAME_W, NUMBER_W, PAD = 34, 190, 96, 14
local function draw_tally(right: number, bottom: number, size: number, best: string?)
    local rows = Tally.rows()
    if #rows == 0 then
        return
    end
    local three = Tally.helps and not Tally.bites
    local w = (NAME_W + NUMBER_W * (if three then 3 else 2) + PAD * 2) * size
    local h = (PAD * 2 + ROW * (#rows + 1)) * size
    local x, y = right - w, bottom - h
    kit.draw.rect(x, y, w, h, Look.INK)
    kit.draw.rect(x + 5 * size, y + 5 * size, w - 10 * size, h - 10 * size, Look.CREAM)
    local function line(i: number, name: string, kills: string, heads: string, color: { number }, helps: string)
        local top = y + (PAD + ROW * i) * size
        local letters = (if i == 0 then 18 else 24) * size
        fitted(name, x + PAD * size, top + 3 * size, letters, (NAME_W - 8) * size, nil, color)
        words(kills, x + (PAD + NAME_W + NUMBER_W - 12) * size, top + 3 * size, letters, color, "right")
        words(heads, x + (PAD + NAME_W + NUMBER_W * 2 - 4) * size, top + 3 * size, letters, color, "right")
        if three then
            words(helps, x + (PAD + NAME_W + NUMBER_W * 3 - 4) * size, top + 3 * size, letters, color, "right")
        end
    end
    line(0, "", if Tally.bites then "" else "KILLS", if Tally.bites then "BITES" else "HEADS", Look.BLUE, "ASSISTS")
    for i, row in rows do
        line(i, row.name, if Tally.bites then "" else tostring(row.kills), tostring(if Tally.bites then row.kills else row.heads), if row.you then Look.RED else Look.INK, tostring(row.helps))
    end
    if best ~= nil then
        tag("MVP: " .. best, x, y - 40, Look.TEAL, false)
    end
end

-- Up to four numbers, two by two.
local function draw_small(card: any)
    local x, y = kit.draw.width() - SMALL_W - EDGE, 1080 - SMALL_H - EDGE - Drops.card_up()
    if Game.now - gain_at < GAIN_FOR then
        tag(gain, x + 6, y - 14, Look.TEAL, false)
    elseif Daily.playing ~= nil then
        tag("DAILY", x + 6, y - 14, Look.RED, false)
    end
    draw_tally(x + SMALL_W - 10, y - 18, 0.85, nil)
    backing("score_small", x, y, SMALL_W, SMALL_H, 58)
    fitted(card.title, x + 26, y + 56, 32, SMALL_ROOM)
    for i, stat in card.stats do
        local left = x + (if i % 2 == 1 then 26 else 216)
        local top = y + (if i <= 2 then 107 else 158)
        fitted(name_of(stat), left, top, 19, COLUMN, "bold")
        fitted(tostring(stat[2]), left, top + 16, 28, COLUMN, nil, stat[3] or if i == 1 then Look.RED else Look.INK)
    end
end

-- Up to eight rows and a line for the best score. Drawn at nine tenths, so that it starts below the place where
-- the game itself says what you pick up.
local function draw_big(shown: any, age: number)
    local out = 1 - math.clamp(math.min(age, (shown.stays or STAYS) - age) / SLIDE, 0, 1)
    local wide, high = BIG_W * BIG, BIG_H * BIG
    local x, y = kit.draw.width() - wide - EDGE + out * out * (wide + EDGE), 1080 - high - EDGE
    -- From here on everything is measured on the full size card.
    local function at(right: number, down: number): (number, number)
        return x + right * BIG, y + down * BIG
    end
    local function put(text: string, right: number, down: number, size: number, room: number, face: string?, color: { number }?, align: string?): number
        local left, top = at(right, down)
        return fitted(text, left, top, size * BIG, room * BIG, face, color, align) / BIG
    end
    local function bar(right: number, down: number, w: number, h: number, color: { number })
        local left, top = at(right, down)
        kit.draw.rect(left, top, w * BIG, h * BIG, color)
    end
    if (shown.unlocked or shown.paid) ~= nil then
        tag(shown.unlocked or shown.paid, x + wide - CAN, if shown.tag ~= nil then y - 66 else y - 14, Look.TEAL, true)
    end
    if shown.tag ~= nil then
        tag(shown.tag, x + wide - CAN, y - 14, Look.RED, true)
    end
    draw_tally(x - 14, y + high - 20, 1.1, Tally.best())
    backing("score_big", x, y, wide, high, 122 * BIG)
    put(shown.title, 32, 56, 46, BIG_ROOM)
    put(shown.line, 34, 111, 24, BIG_ROOM, "bold")
    put("(by " .. Makers .. ")", 34, 143, 16, BIG_ROOM, "bold")
    for i, stat in shown.stats do
        local top = 186 + (i - 1) * 49
        local value = put(tostring(stat[2]), BIG_W - 46, top - 2, 32, 340, nil, stat[3] or if i == 1 then Look.RED else Look.INK, "right")
        put(stat[1], 34, top, 28, BIG_W - 100 - value, "bold")
        bar(34, top + 41, BIG_W - 80, 2, Look.SAND)
    end
    local by_level = if shown.best_label == nil then shown.level else nil -- the daily card has a label of its own
    local best, middle, room = BIG_H - 84, BIG_W / 2 - 6, BIG_W - 90
    if shown.uncounted then
        put(if shown.practice then "Only a test" elseif shown.why_uncounted ~= nil then shown.why_uncounted else "A goofy helper was on, so no best score", middle, best + 3, 25, room, nil, Look.BLUE, "center")
    elseif shown.new_best then
        bar(26, best - 6, BIG_W - 64, 50, Look.INK)
        bar(31, best - 1, BIG_W - 74, 40, Look.TEAL)
        put((if by_level ~= nil then "BEST ON " .. string.upper(by_level) .. "!  " else "NEW BEST!  ") .. shown.best, middle, best + 1, 30, room, nil, Look.CREAM, "center")
    else
        put((shown.best_label or if by_level ~= nil then "Best on " .. by_level .. ": " else "Best: ") .. shown.best, middle, best + 1, 30, room, nil, Look.BLUE, "center")
    end
end

-- Without the drawing kit the numbers still show, as plain text.
Events.on("draw", function()
    if kit ~= nil or not cfg.show_hud or Outbreak.phase ~= "active" then
        return
    end
    local card = (Outbreak.mode :: any).card()
    Host.box(20, 118, 306, 36 + #card.stats * 20, Look.CREAM, 8)
    Host.text(34, 127, card.title, Look.RED)
    for i, stat in card.stats do
        Host.text(34, 127 + i * 20, string.format("%s: %s", stat[1], tostring(stat[2])), Look.INK)
    end
end)

if kit ~= nil then
    local last = 0.0
    Stage.hud(function()
        local since = Game.now - last
        last = Game.now
        if kit.busy() then
            return
        end
        if Outbreak.phase == "active" then
            if cfg.show_hud and Outbreak.mode ~= nil and not Host.phone_is_out() then -- the phone's keys are named there
                draw_small(Outbreak.mode.card())
            end
            return
        end
        if Host.phone_is_out() then -- the card waits until it is put away
            result_at += since
            return
        end
        local age = Game.now - result_at
        if result ~= nil and (cfg.show_result or result.again) and age < (result.stays or STAYS) then
            draw_big(result, age)
        end
    end)
end

return true
end

parts["addons/scream"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: a runner of the Gruesome look that spots someone stops, looks at them and screams. Then it sprints, bent forward.

local Bones = require("@/core/joined")("core/bones")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Zombies = require("@/core/zombies")

local STANDS = 1.7 -- seconds that it stands still for a scream
local LASTS = 2.9 -- seconds, the longest scream

local FROM = 25.0 -- metres
local TOO_CLOSE = 4.0 -- it just grabs them
local RESTS = 20.0 -- seconds before the same one screams again
local QUIET = 1.0 -- seconds between the end of one scream and the next one of anybody
local NEAR, FAR = 3.0, 60.0 -- metres: as loud as it gets, and not to be heard any more
local TURNS = 5.0 -- radians a second
local JAW, JAW_OPENS = "fb_jaw", 22 -- degrees
local LEANS_IN = 0.6 -- seconds until it is bent all the way
local BEND_EVERY = 0.1
local BEND_LASTS_MS = 400

Settings.switch({ tab = "Zombies", key = "runner_scream", label = "Runners scream first", help = "They stop, look at you, scream, then charge.", default = true })
Settings.number({ tab = "Zombies", key = "runner_lean", label = "Runners bend forward", help = "While they sprint. 0 is off.", unit = "°", default = 18, min = 0, max = 40, step = 2, presets = { 0, 10, 18, 26 } })

type Runner = { met: { [string]: boolean }, next: number, target: string?, until_when: number, runs_from: number }

local cfg = Rules.values
local runners: { [Zombies.Zombie]: Runner } = {}
local free_at = 0.0
local bend_at = 0.0
local no_bend = false

local function is_runner(z: Zombies.Zombie): boolean
    return z.gruesome and z.evolved
end

local function runner_of(z: Zombies.Zombie): Runner
    local r = runners[z]
    if r == nil then
        r = { met = {}, next = 0, target = nil, until_when = 0, runs_from = 0 }
        runners[z] = r
    end
    return r
end

local function scream(z: Zombies.Zombie, r: Runner, target: string)
    local woman = Game.call("PED::IS_PED_MALE", "h->b", z.ped) == false
    r.target, r.until_when, r.next = target, Game.now + STANDS, Game.now + RESTS
    free_at = Game.now + LASTS + QUIET
    Zombies.hold(z, STANDS)
    z.target = nil -- so that it sets off again right after
    if cfg.sounds_on and cfg.sound_volume > 0 then
        local file = Sounds.at(if woman then "runner_woman" else "runner_man", z.ped, 1, NEAR, FAR)
        local you = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        local x, y, height = Game.position(z.ped)
        local px, py, pz = Game.position(you)
        Host.log(string.format("scream: %s at %s, %.0f m from you", file or "no sound", if target == you then "you" else "somebody", if x ~= nil and px ~= nil then Game.distance(x, y, height, px, py, pz) else -1))
    end
end

-- True when it stops to scream, so that it does not go after them just yet.
Zombies.add_habit(function(z, target, distance): boolean
    if not is_runner(z) or not cfg.runner_scream then
        return false
    end
    local r = runner_of(z)
    if r.met[target] or distance > FROM then
        return false
    end
    if distance > TOO_CLOSE and Game.now >= r.next and Game.now >= free_at then
        if Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", z.ped, target, true, false) == false then
            return false -- it has not seen them yet
        end
        r.met[target] = true
        scream(z, r, target)
        return true
    end
    r.met[target] = true
    return false
end)

local function look_at(z: Zombies.Zombie, target: string, step: number)
    local x, y = Game.position(z.ped)
    local tx, ty = nil, 0.0
    if Game.exists(target) then
        tx, ty = Game.position(target)
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", z.ped)
    if x == nil or tx == nil or type(heading) ~= "number" then
        return
    end
    local off = (math.atan2(-(tx - x), ty - y) - heading + math.pi) % (2 * math.pi) - math.pi
    if math.abs(off) > 0.03 then
        local new = heading + math.clamp(off, -TURNS * step, TURNS * step)
        Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", z.ped, (new + math.pi) % (2 * math.pi) - math.pi)
    end
end

-- The jaw turns around its own x, which points sideways.
local function open_jaw(ped: string)
    if no_bend then
        return
    end
    local fine, problem = Host.lean(ped, "jaw", JAW_OPENS, BEND_LASTS_MS, function()
        return Host.bend(ped, JAW, JAW_OPENS, 0, 0, BEND_LASTS_MS)
    end)
    if not fine and problem ~= nil then
        no_bend = true
        Host.log("runners cannot bend here: " .. problem)
    end
end

Events.on("tick", function(step)
    if #Zombies.list == 0 then
        return
    end
    local bends = Game.now >= bend_at
    if bends then
        bend_at = Game.now + BEND_EVERY
    end
    for _, z in Zombies.list do
        if not is_runner(z) or not Game.exists(z.ped) or Game.dead(z.ped) then
            continue
        end
        local r = runner_of(z)
        if r.target ~= nil and Game.now < r.until_when then
            look_at(z, r.target, step)
            r.runs_from = 0
            if bends then
                open_jaw(z.ped)
            end
        elseif z.target ~= nil and Game.now >= z.still_until and not Zombies.is_grabbing(z) and cfg.runner_lean > 0 then
            if r.runs_from == 0 then
                r.runs_from = Game.now
            end
            if bends then
                Bones.lean(z.ped, cfg.runner_lean * math.min(1, (Game.now - r.runs_from) / LEANS_IN), BEND_LASTS_MS)
            end
        else
            r.runs_from = 0
        end
    end
end)

Events.on("died", function(z)
    runners[z] = nil
end)
Events.on("removed", function(z)
    runners[z] = nil
end)
Events.on("ended", function()
    table.clear(runners)
    free_at, bend_at = 0, 0
end)

return true
end

parts["addons/sick_skin"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: people go a sickly grey-purple as they turn.
--
-- The game has no way to paint an ordinary person's skin, so this makes it look that way: sweat, dirty
-- clothes and a small cold light held close to them, which come up over a few seconds. Zombies with a body
-- of their own are left as they were made.
--
-- In the check on VODKA 0.9.1 the dirt made no difference to be seen, so nothing may depend on it.
--
-- Colored ones get the real skin of their color from core/skins.luau. One that has it only gets a little light.
-- One that does not gets a much stronger light, and a colored mist over its body that also shows in the sun.

-- You, as the zombie, get the real dead skin from core/your_skin.luau. Until it is on, or where it can't be, you get the
-- light and the mist, in a pale grey-green.

local Colors = require("@/core/joined_base")("core/colors")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Skins = require("@/core/joined_tricks")("core/skins")
local Zombies = require("@/core/zombies")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local YourSkin = require("@/core/joined_tricks")("core/your_skin")

local COMES_UP = 4.0 -- seconds
local FAR = 45.0 -- metres; nobody can tell from further off
local SWEAT_EVERY = 1.0
local FACE = 0.6 -- metres above the middle of the body
local IN_FRONT = 0.45
local RANGE = 1.3
local BRIGHTEST = 12.0
local COLORED = 2.5 -- how much brighter green and purple ones are lit
local CHEST = 0.15
local DIRTIEST = 0.7
local PAINTED = 0.8 -- the light on one that has the real skin
local MIST = { { 0.62, 0.65 }, { 0.3, 0.95 }, { -0.05, 1.0 }, { -0.45, 0.9 } } -- how far above the middle of the body, and how wide, in metres
local MIST_THICK = 0.42
local MIST_SEEN = 35.0 -- metres
local YOUR_MIST = 0.5 -- as thick as it gets on you
local EVOLVED_MIST = 1.3 -- and once you have evolved
local WALLS_EVERY = 0.4 -- seconds between checks for walls in the way

Settings.number({ tab = "Display", key = "sick_skin", label = "Sick skin", help = "How grey and purple people go when they turn. 0 is off.", unit = "%", default = 50, min = 0, max = 100, step = 10, presets = { 0, 30, 50, 70, 100 } })

Settings.number({ tab = "Your zombie", key = "you_skin", label = "Zombie skin", help = "How grey-green you look. 0 is off.", unit = "%", default = 70, min = 0, max = 100, step = 10, presets = { 0, 30, 50, 70, 100 } })

local cfg = Rules.values
local next_sweat = 0.0
local views: { [any]: { at: number, clear: boolean } } = {}

local function in_view(z: any, player: string): boolean
    local v = views[z]
    if v == nil then
        v = { at = 0, clear = false }
        views[z] = v
    end
    if Game.now >= v.at then
        v.at = Game.now + WALLS_EVERY
        v.clear = Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", player, z.ped, true, false) ~= false
    end
    return v.clear
end

local function light(x: number, y: number, z: number, color: { number }, bright: number)
    Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x, y, z, color[1], color[2], color[3], RANGE, bright)
end

local function show_you(z: any, x: number, y: number, height: number, sweat: boolean)
    local strong = cfg.you_skin / 100 * math.clamp(z.age / COMES_UP, 0, 1)
    if strong <= 0 or Game.in_vehicle(z.ped) then
        return
    end
    if sweat then
        Game.call("PED::SET_PED_SWEAT", "h,f32->", z.ped, strong)
    end
    if YourSkin.on() then
        return
    end
    local thick = YOUR_MIST * strong * (if z.evolved then EVOLVED_MIST else 1)
    for _, m in MIST do
        Puffs.glow(x, y, height + m[1], m[2], thick, Look.ROTTEN)
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", z.ped) or 0.0
    local fx, fy = -math.sin(heading) * IN_FRONT, math.cos(heading) * IN_FRONT
    local bright = BRIGHTEST * COLORED * strong
    light(x + fx, y + fy, height + FACE, Look.ROTTEN, bright)
    light(x - fx, y - fy, height + CHEST, Look.ROTTEN, bright)
end

Events.on("tick", function()
    Puffs.no_glows()
    local strength = cfg.sick_skin / 100
    if (#Zombies.list == 0 and Zombies.you == nil) then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    local px, py, pz = Game.position(player)
    local sweat = Game.now >= next_sweat
    if sweat then
        next_sweat = Game.now + SWEAT_EVERY
    end
    for _, z in Zombies.everyone() do
        if z.own_body or z.hidden or Zombies.is_lying(z) or not Game.exists(z.ped) then
            continue
        end
        local x, y, height = Game.position(z.ped)
        local away = if x ~= nil and px ~= nil then Game.distance(x, y, height, px, py, pz) else FAR + 1
        if away > FAR then
            continue
        end
        if z == Zombies.you then
            show_you(z, x :: number, y, height, sweat)
            continue
        end
        local color = z.color
        local up = math.clamp(z.age / COMES_UP, 0, 1)
        local now = strength * up
        if now <= 0 and color == nil and not z.gruesome then
            continue
        end
        if sweat then
            Game.call("PED::SET_PED_SWEAT", "h,f32->", z.ped, now)
            Game.call("PED::_SET_OUTFIT_DIRT_LEVEL", "h,f32->", z.ped, if z.gruesome then up else now * DIRTIEST)
        end
        if z.gruesome then
            continue -- as filthy as it gets, but nothing that shines
        end
        local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", z.ped) or 0.0
        local skin, strong = Look.SICK, 1
        local painted = color ~= nil and Skins.has(z)
        if color ~= nil then
            skin, strong = Colors.shown(color)
            if not painted and away < MIST_SEEN and in_view(z, player) then
                for _, m in MIST do
                    Puffs.glow(x, y, height + m[1], m[2], MIST_THICK * (0.4 + 0.6 * strong) * up, skin)
                end
            end
        end
        local fx, fy = -math.sin(heading) * IN_FRONT, math.cos(heading) * IN_FRONT
        local bright = if color ~= nil then BRIGHTEST * (if painted then PAINTED else COLORED) * strong * up else BRIGHTEST * now
        if not Game.may_see(x, y, height + FACE, RANGE + 1.5) then
            continue
        end
        Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x + fx, y + fy, height + FACE, skin[1], skin[2], skin[3], RANGE, bright)
        if color ~= nil then -- from behind as well, lower down
            Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x - fx, y - fy, height + CHEST, skin[1], skin[2], skin[3], RANGE, bright)
        end
    end
end)

Events.on("body_gone", function(z)
    views[z] = nil
end)
Events.on("ended", function()
    table.clear(views)
    Puffs.no_glows()
end)

return true
end

parts["addons/stale_air"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: indoors the air is stale, so zombies there last longer and more of their victims turn.
-- "Indoors" is whatever the game itself counts as an interior.

local Events = require("@/core/joined_base")("core/events")
local Fog = require("@/core/joined_extras")("addons/fog")
local Game = require("@/core/joined_base")("core/game")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Zombies = require("@/core/zombies")

local CHECK_EVERY = 1.0 -- seconds

Settings.switch({ tab = "Air", key = "stale_air", label = "Stale air indoors", help = "Zombies last longer and spread more inside buildings.", default = true })
Settings.number({ tab = "Air", key = "stale_life", label = "Indoor lifetime", help = "How long they last on indoor air. 100 is the same as outdoors.", unit = "%", default = 200, min = 100, max = 500, step = 25, presets = { 100, 150, 200, 300, 500 } })
Settings.number({ tab = "Air", key = "stale_spread", label = "Indoor chance to turn", help = "Multiplies the chance that a victim turns. 100 is the same as outdoors.", unit = "%", default = 200, min = 100, max = 500, step = 25, presets = { 100, 150, 200, 300, 500 } })

local cfg = Rules.values
local next_check = 0.0

local function indoors(ped: string): boolean
    local interior = Game.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped)
    return type(interior) == "number" and interior ~= 0 and Game.call("INTERIOR::IS_VALID_INTERIOR", "i32->b", interior) == true
end

Events.on("tick", function()
    if Game.now < next_check then
        return
    end
    next_check = Game.now + CHECK_EVERY
    local fog_life, fog_spread = Fog.life(), Fog.spread()
    for _, z in Zombies.everyone() do
        local stale = cfg.stale_air and Game.exists(z.ped) and indoors(z.ped)
        z.air_use = 1 / (if stale then math.max(cfg.stale_life / 100, fog_life) else fog_life) -- fog comes in too, but it does not add up
        z.spread = (if stale then math.max(cfg.stale_spread / 100, fog_spread) else fog_spread) * (if z.traits ~= nil then z.traits.spread else 1)
    end
end)

return true
end

parts["addons/struggle_sign"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: the sign in the middle of the screen while a zombie has you, with a bar for how far you are with breaking
-- free, and a short warning when one is about to leap.

local OwnPrompt = require("@/core/joined_rare")("core/own_prompt")
local Events = require("@/core/joined_base")("core/events")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Settings = require("@/core/joined_base")("core/settings")
local Stage = require("@/core/joined_base")("ui/stage")
local Tackles = require("@/core/joined_extras_2")("addons/tackles")
local Zombies = require("@/core/zombies")

local WIDE, HIGH = 540, 96
local TOP = 690 -- from the top of a screen that is 1080 high
local BAR = 360

local kit = Host.screens

local function is_gruesome(ped: string?): boolean
    for _, z in Zombies.list do
        if z.ped == ped then
            return z.gruesome
        end
    end
    return false
end

local function words(): (string?, string, number)
    local done, ped = Grab.on_you()
    if Grab.is_brief() then
        return nil, "", 0
    elseif done ~= nil and Grab.one_press() and OwnPrompt.covers("free") then
        return nil, "", 0 -- the game's own prompt says it
    elseif done ~= nil then
        return if is_gruesome(ped) then "FIGHT IT OFF!" else "PERSONAL SPACE!", Grab.how() .. " to break free", done
    elseif Settings.values.tackle_sign and Tackles.warns() then
        return "LOOK OUT!", "Step aside", -1
    end
    return nil, "", 0
end

if kit ~= nil then
    Stage.hud(function()
        local title, help, done = words()
        if title == nil or kit.busy() then
            return
        end
        local middle = kit.draw.width() / 2
        kit.draw.rect(middle - WIDE / 2, TOP, WIDE, HIGH, Look.INK)
        kit.draw.text(title, middle, TOP + 8, { size = 30, face = "heavy", color = if done < 0 then Look.YELLOW else Look.CREAM, align = "center" })
        kit.draw.text(help, middle, TOP + 42, { size = 22, face = "bold", color = Look.YELLOW, align = "center" })
        if done >= 0 and not Grab.one_press() then
            kit.draw.rect(middle - BAR / 2, TOP + 74, BAR, 12, Look.SAND)
            if done > 0 then
                kit.draw.rect(middle - BAR / 2, TOP + 74, BAR * done, 12, Look.RED)
            end
        end
    end)
else
    Events.on("draw", function()
        local title, help = words()
        if title ~= nil then
            Host.box(24, 120, 640, 42, Look.INK, 8)
            Host.text(38, 129, title .. " " .. help, Look.YELLOW, 22)
        end
    end)
end

return true
end

parts["addons/tackles"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: the tackle. A zombie a few metres off stops, crouches and growls, and then leaps at the place where you
-- stood. Step aside, or shoot it while it crouches, and it lands on its face. If it hits you, you go down with it on top.
-- One at a time, with a rest before the next one, whoever it comes from.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Rules = require("@/core/joined_base")("core/rules")
local Ride = require("@/core/joined_2")("core/ride")
local Settings = require("@/core/joined_base")("core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Throws = require("@/core/joined_2")("core/throws")
local Zombies = require("@/core/zombies")

local NEAREST, FURTHEST = 3.2, 6.5 -- metres it tackles from
local LEVEL = 1.2 -- metres it may stand above or below you
local CROUCHES = 0.8 -- seconds of warning
local AIMS_UNTIL = 0.55 -- seconds; after that it leaps at where you were
local LEAPS = 0.75 -- seconds in the air at most
local SPEED, UP, FALLS = 9.0, 2.4, 7.0 -- metres a second, the last one every second
local HITS_WITHIN = 1.15 -- metres
local FLINGS, FLINGS_UP = 3.5, 1.2 -- metres a second you go backward
local ON_ITS_FACE_MS = 1300
local FIRST_AFTER = 12.0 -- seconds into an outbreak
local PLAIN_PERCENT = 30 -- how many of those that have not evolved try it when they can
local THINKS_AGAIN = 6.0 -- seconds until such a one may try after all
local TELL_TIMES = 2

Settings.switch({ tab = "Zombies", key = "tackles", label = "Tackles", help = "They leap at you and knock you down. Step aside when one crouches.", default = true })
Settings.switch({ tab = "Zombies", key = "tackle_sign", label = "Sign before a tackle", help = "\"LOOK OUT!\" on the screen. Off: only the crouch and the growl tell you.", default = false })
Settings.number({ tab = "Zombies", key = "tackle_rest", label = "Time between tackles", help = "From one tackle to the next, whichever zombie does it.", unit = " s", default = 20, min = 5, max = 120, step = 1, presets = { 10, 20, 40, 60 } })

type Tackle = { z: Zombies.Zombie, player: string, since: number, health: number, dx: number, dy: number, leaps: boolean, from: number, nearest: number }

local cfg = Rules.values
local now_on: Tackle? = nil
local next_at = 0.0
local told = 0
local thinks: { [Zombies.Zombie]: number } = {}

local Tackles = {}

-- True while one crouches to leap at you.
function Tackles.warns(): boolean
    return now_on ~= nil and not now_on.leaps
end

local function health(ped: string): number
    return Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped) or 0
end

local function toward(z: Zombies.Zombie, player: string): (number?, number, number, number)
    local x, y, height = Game.position(z.ped)
    local px, py, pz = Game.position(player)
    if x == nil or px == nil then
        return nil, 0, 0, 0
    end
    local dx, dy = px - x, py - y
    local flat = math.max(math.sqrt(dx * dx + dy * dy), 0.01)
    return flat, dx / flat, dy / flat, math.abs(pz - height)
end

local function face(ped: string, dx: number, dy: number)
    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, math.atan2(-dx, dy))
end

local function over(t: Tackle, how: string)
    now_on = nil
    next_at = Game.now + cfg.tackle_rest
    t.z.still_until = math.min(t.z.still_until, Game.now)
    t.z.tasked_at = -100.0
    Host.log(string.format("tackle from %.1f m: %s", t.from, how))
end

Zombies.add_habit(function(z, target, distance): boolean
    if not cfg.tackles or not cfg.grabs or now_on ~= nil or Game.now < next_at then
        return false
    end
    if distance < NEAREST or distance > FURTHEST or z.size > 1 or z.boss or z.headless or Game.now < z.bite_at then
        return false
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if target ~= player or not Grab.can_hold(player, player) or Game.in_vehicle(player) or (cfg.car_is_safe and Ride.is_beside(player)) then
        return false
    end
    if not z.evolved then
        if Game.now < (thinks[z] or 0) then
            return false
        end
        thinks[z] = Game.now + THINKS_AGAIN
        if math.random() * 100 >= PLAIN_PERCENT then
            return false
        end
    end
    local flat, dx, dy, steps = toward(z, player)
    if flat == nil or steps > LEVEL or Game.call("PED::IS_PED_RAGDOLL", "h->b", player) == true or Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", z.ped, player, true, false) == false then
        return false
    end
    now_on = { z = z, player = player, since = Game.now, health = health(z.ped), dx = dx, dy = dy, leaps = false, from = flat, nearest = flat }
    Zombies.hold(z, CROUCHES + LEAPS)
    Sounds.at("wheeze", z.ped)
    if told < TELL_TIMES and Settings.values.tackle_sign then
        told += 1
        Notices.say("That one is about to leap at you! Step aside")
    end
    return true
end)

local function carry_on(t: Tackle)
    local ped = t.z.ped
    if not Game.exists(ped) or Game.dead(ped) or not Game.exists(t.player) or Game.dead(t.player) then
        over(t, "somebody died")
        return
    end
    local flat, dx, dy, steps = toward(t.z, t.player)
    if flat == nil or Game.in_vehicle(t.player) or not Grab.can_hold(t.player, t.player) then
        over(t, "it could not go on")
        return
    end
    local into = Game.now - t.since
    if not t.leaps then
        if health(ped) < t.health or Game.call("PED::IS_PED_RAGDOLL", "h->b", ped) == true then
            over(t, "you stopped it")
            return
        end
        if into < AIMS_UNTIL then
            t.dx, t.dy = dx, dy
        end
        face(ped, t.dx, t.dy)
        if into < CROUCHES then
            return
        end
        t.leaps = true
        t.since, into = Game.now, 0
    end
    t.nearest = math.min(t.nearest, flat)
    if flat <= HITS_WITHIN and steps <= LEVEL then
        Throws.throw(t.player, t.dx * FLINGS, t.dy * FLINGS, FLINGS_UP)
        Sounds.at("tumble", ped)
        over(t, "hit you")
        Zombies.tackled(t.z, t.player)
        return
    end
    if into >= LEAPS then
        Game.knock_over(ped, ON_ITS_FACE_MS)
        over(t, string.format("missed you by %.1f m", t.nearest))
        return
    end
    face(ped, t.dx, t.dy)
    Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", ped, t.dx * SPEED, t.dy * SPEED, UP - FALLS * into)
end

Events.on("tick", function()
    if now_on ~= nil then
        carry_on(now_on)
    end
end)
Events.on("started", function()
    now_on, told = nil, 0
    next_at = Game.now + math.min(FIRST_AFTER, cfg.tackle_rest)
    table.clear(thinks)
end)
Events.on("removed", function(z)
    thinks[z] = nil
end)
Events.on("died", function(z)
    thinks[z] = nil
end)
Events.on("ended", function()
    now_on = nil
    table.clear(thinks)
end)

return Tackles
end

parts["addons/voices"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: zombie voices near you, and your own heartbeat when you are badly hurt. The heartbeat was recorded by
-- khaosm0nst3r.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Zombies = require("@/core/zombies")

local BEAT = "@/assets/sounds/heartbeat.wav"

type Amount = { within: number, rest: number, varies: number }
local OFF, SELDOM, OFTEN = "Off", "Now and then", "Often"
local AMOUNTS: { [string]: Amount } = { -- metres, and seconds between two voices of anybody
    [SELDOM] = { within = 25, rest = 14, varies = 10 },
    [OFTEN] = { within = 35, rest = 5, varies = 4 },
}

local SLOW, FAST = 1.1, 0.6 -- seconds from beat to beat, at the limit and near the end

Settings.choice({ tab = "Display", key = "zombie_voices", label = "Zombie voices", help = "Growls and screeches from zombies near you.", default = SELDOM, options = { OFF, SELDOM, OFTEN } })
Settings.number({ tab = "Display", key = "voices_volume", label = "Loudness of the voices", help = "On top of Sound effects. 0 is off.", unit = "%", default = 80, min = 0, max = 200, step = 10, presets = { 0, 40, 80, 120, 200 } })
Settings.number({ tab = "Display", key = "heart_volume", label = "Your heartbeat", help = "When you are badly hurt, faster the worse it is. On top of Sound effects. 0 is off.", unit = "%", default = 80, min = 0, max = 200, step = 10, presets = { 0, 40, 80, 120, 200 } })
Settings.number({ tab = "Display", key = "heart_below", label = "Heartbeat starts below", help = "How much of your health is left.", unit = "%", default = 30, min = 10, max = 90, step = 10, presets = { 20, 30, 50, 70 } })

local cfg = Rules.values
local next_voice = 0.0
local next_beat = 0.0
local lots: { [Zombies.Zombie]: number } = {} -- which voice is whose

local function can_speak(z: Zombies.Zombie): boolean
    return not z.hidden and not z.headless and Game.exists(z.ped) and not Game.dead(z.ped)
end

local function speak(player: string, amount: Amount)
    local x, y, height = Game.position(player)
    if x == nil then
        return
    end
    local near = {}
    for _, z in Zombies.list do
        if can_speak(z) then
            local zx, zy, zz = Game.position(z.ped)
            if zx ~= nil and Game.distance(x, y, height, zx, zy, zz) < amount.within then
                table.insert(near, z)
            end
        end
    end
    if #near == 0 then
        return
    end
    local z = near[math.random(#near)]
    local woman = Game.call("PED::IS_PED_MALE", "h->b", z.ped) == false
    local lot = lots[z] or math.random()
    lots[z] = lot
    Sounds.at(if woman then "growl_woman" else "growl_man", z.ped, nil, nil, nil, lot)
end

-- What is left of your health, from 0 to 1, or nil when there is no telling.
local function health_left(player: string): number?
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    if type(now) ~= "number" or type(most) ~= "number" or most <= 0 then
        return nil
    end
    return now / most
end

local function beat(player: string)
    local left = health_left(player)
    local limit = cfg.heart_below / 100
    if left == nil or left <= 0 or left >= limit then
        next_beat = Game.now + 0.25 -- soon enough to look again
        return
    end
    next_beat = Game.now + FAST + (SLOW - FAST) * left / limit
    if cfg.sounds_on then
        Host.play_sound(BEAT, cfg.sound_volume / 100 * cfg.heart_volume / 100)
    end
end

Events.on("tick", function()
    if cfg.sound_volume <= 0 or not cfg.sounds_on then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) or Game.dead(player) then
        return
    end
    if cfg.heart_volume > 0 and Game.now >= next_beat then
        beat(player)
    end
    local amount = AMOUNTS[cfg.zombie_voices]
    if amount ~= nil and cfg.voices_volume > 0 and Game.now >= next_voice and #Zombies.list > 0 then
        next_voice = Game.now + amount.rest + math.random() * amount.varies
        speak(player, amount)
    end
end)

Events.on("started", function()
    next_voice, next_beat = Game.now + 2, 0
end)
Events.on("died", function(z)
    lots[z] = nil
end)
Events.on("removed", function(z)
    lots[z] = nil
end)
Events.on("ended", function()
    table.clear(lots)
end)

return true
end

parts["addons/windows"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: break a window from inside and clean air pours in for a while.
--
-- The game does not say when glass breaks. So while you are indoors with a gun up, this keeps a line of
-- sight in mind; when you have fired and that same line suddenly reaches further, what was in the way broke.

local Events = require("@/core/joined_base")("core/events")
local FreshAir = require("@/core/joined")("core/fresh_air")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/joined_base")("core/settings")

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
end

parts["quests/karens_looks"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The Loop: who plays Karen, and its page in the settings. The missions are read later.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Karen = require("@/karen")
local Kinds = require("@/core/joined_base")("core/kinds")
local Kit = require("@/core/joined_quests")("quests/kit")
local Notices = require("@/core/joined_base")("ui/notices")
local Settings = require("@/core/joined_base")("core/settings")

local cfg = Settings.values

-- In the missions she is one of the game's own people, because our own Krabby Karen looks drawn beside them. Those with a name
-- always look the same; "Somebody new" is a woman of the country club, another one every time.
local OURS, NEW_ONE = "Our own Krabby Karen", "Somebody new"
local WOMEN = { Linda = "cs_linda", Vicki = "cs_vicki", Andrea = "cs_andrea", Iris = "cs_iris", Yolanda = "cs_yolanda", Emelda = "cs_emelda", Nicole = "cs_nicole" }
local LOOKS = { "Linda", "Vicki", "Andrea", "Iris", "Yolanda", "Emelda", "Nicole", NEW_ONE, OURS }
Settings.choice({ tab = "Quests", key = "quest_karen", label = "The Loop: who plays Karen", help = "People of the game, or our own character. She changes the next time she comes.", default = LOOKS[1], options = LOOKS })

local function karens_looks(): { string }?
    if cfg.quest_karen == OURS then
        return nil
    end
    local list = table.clone(Karen.stand_ins)
    if WOMEN[cfg.quest_karen] ~= nil then
        table.insert(list, 1, WOMEN[cfg.quest_karen])
    end
    return list
end

local shown: string? = nil
local hide_at = 0.0
local shows = Host.new_spawner()
Settings.action({ tab = "Quests", key = "quest_karen_show", label = "Show her next to you", help = "The one picked above, for 30 seconds. To find out who fits.", closes = true, run = function()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y, z = Game.position(player)
    local model = Kinds.character(if cfg.quest_karen == OURS then Karen.name else NEW_ONE, karens_looks() or Karen.stand_ins)
    if x == nil or model == nil then
        Notices.say("She is not in this game")
        return
    end
    if shown ~= nil and Game.exists(shown) then
        Game.delete_ped(shown)
    end
    shown = nil
    local cx, _, _, dx, dy = Game.line_of_sight()
    if cx == nil then
        dx, dy = 0.0, 1.0
    end
    local far = math.max(0.1, math.sqrt(dx * dx + dy * dy))
    local at = { x = x + dx / far * 2.5, y = y + dy / far * 2.5, z = z }
    shows:spawn_async({ model = model, x = at.x, y = at.y, z = at.z, heading = Kit.way(at, { x = x, y = y, z = z }), behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
        if ped == nil then
            Notices.say(cfg.quest_karen .. " could not appear")
            Host.log("quest: Karen as " .. model .. " could not appear: " .. tostring(problem))
            return
        end
        shows:untrack(ped)
        shown, hide_at = ped, Game.now + 30
        Game.make_nobody(ped)
        Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, 30000)
        Notices.say("Karen, played by " .. cfg.quest_karen)
        Host.log("quest: Karen as " .. model .. " is next to you")
    end)
end })
Events.on("tick", function(dt: number)
    shows:tick(dt)
    if shown ~= nil and Game.now >= hide_at then
        if Game.exists(shown) then
            Game.delete_ped(shown)
        end
        shown = nil
    end
end)
Events.on("unload", function()
    if shown ~= nil and Game.exists(shown) then
        Game.delete_ped(shown)
    end
end)

Settings.number({ tab = "Quests", key = "quest_van_minutes", label = "The Loop: time for the vans", help = "Minutes until the first van of the last mission arrives. The other vans go by it too.", unit = " min", default = 8, was = 7, min = 3, max = 15, step = 1, presets = { 5, 8, 10, 15 } })

return karens_looks
end

parts["quests/loop"] = function()
return require("@/core/joined_missions")("quests/loop")
end

parts["quests/ground_zero"] = function()
return require("@/core/joined_missions")("quests/ground_zero")
end

parts["core/grab"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The grab: a zombie lunges, gets hold of someone, they wrestle for a moment, and it bites them in the neck. It ends
-- early if either of them dies, if the zombie is hurt or falls over, or if they get apart.
--
-- There are four ways. "The game's own" uses wrestling moves the game has, see moves.luau. The others are ours: they move
-- the two bodies, point their arms and heads, and bend their backs, face to face, from behind, or with both arms straight
-- out. Where the game's own cannot be done, it is face to face.
--
-- When it has you, you cannot walk off: you are kept in place and the zombie stays on you. The game ignores a slower
-- walk and a speed of 0 for the player, so there are two other ways, and when you still move the next one is tried.
-- Mash a key to shove it off, or shoot or hit it. Every hold ends by itself by the time set for it, whatever happens.

local Bones = require("@/core/joined")("core/bones")
local Host = require("@/host")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Moves = require("@/core/joined_screens")("core/moves")
local Notices = require("@/core/joined_base")("ui/notices")
local OwnPrompt = require("@/core/joined_rare")("core/own_prompt")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Throws = require("@/core/joined_2")("core/throws")

local BITE_LASTS = 2.0 -- seconds for one bite, the lunge included
local TEETH_AT = 1.0 -- when in that time the teeth land
local CLOSE = 0.7 -- metres between them while it holds on
local LUNGE = 4.0 -- metres a second
local BREAK_AT = 2.5 -- metres apart at which it has lost its grip
local GIVE = 0.8 -- metres somebody may still get away while it leaps at them
local PLAYER_BREAK_AT = 4.0 -- the same as BREAK_AT for you: it comes along when you still manage to move
local HOLD_TEETH = { 0.27, 0.7 } -- when it bites, as parts of the time it holds you
local PINNED = 2.0 -- the same for when it has knocked you down
local PINNED_TEETH = { 0.65 }
local DOWN_FOR = 3000 -- ms somebody lies there whom it takes down
local SHOVE, SHOVE_UP = 3.5, 1.0 -- metres a second it goes backward when you break free
-- You do not do these while held. You can still aim, shoot and hit.
local NOT_WHILE_HELD = { "JUMP", "SPRINT", "ENTER", "COVER" }
local FIGHTING = { "ATTACK", "ATTACK2", "AIM", "RELOAD", "MELEE_ATTACK", "MELEE_ATTACK_LIGHT", "MELEE_ATTACK_HEAVY", "MELEE_BLOCK", "MELEE_GRAPPLE", "DUCK" } -- with the game's own moves
local WALKING = { "MOVE_LR", "MOVE_UD" }
local USUAL_PRESSES = 6 -- the default of that setting; a harder difficulty has more, and holds you longer even with one press
local TELL_TIMES = 2 -- how often an outbreak explains how to get away
local HEAD_UP = 0.6 -- metres from the middle of somebody standing up to the head bone, as the game told it
local CROUCHES, LOWEST = 0.2, 0.7 -- metres lower than that: from here on it is a crouch, and this counts at most
local STOOPS, STOOPS_BACK = 80, 0.35 -- degrees and metres, for every metre lower
local HIPS, HIPS_BACK, HIPS_MOST = 110, 0.85, 60 -- the same when it bends at the hips as well, and degrees at most
local SHOULDER = 0.18 -- metres to each side of the middle of the body
local SHOULDER_UP = 0.38
local NECK_UP = 0.55
local TUG = 0.09 -- radians it wrenches from side to side once its teeth are in
local TUGS = 3.0 -- times a second
local IK_HEAD, IK_LEFT_ARM, IK_RIGHT_ARM = 1, 3, 4

local WRESTLE, BEHIND, ARMS_OUT, MIX = "Wrestle", "From behind", "Arms out", "Mix of both"
local REAL = Moves.STYLE
local LEAPS_FOR = 1.5 -- seconds it has to get to them
local NO_BLOOD = { None = true, Cartoony = true } -- picks of "Blood" that do without
local HOLDS_ON = 0.5 -- seconds it holds on at least before that one bites
local BETWEEN = { [WRESTLE] = 0.62, [BEHIND] = 0.52 } -- metres from one body to the other
local CLOSER = 0.18 -- metres less with "Hold them closer"
local PULLS_BACK = 35 -- how many of a hundred turn someone round who saw them coming
local SPUN_IN = 0.35 -- seconds that takes
local HAS_THEM = 1.0 -- metres; from here on they move as one
local SWING, SWING_BEHIND = 0.4, 0.2 -- radians they turn to and fro
local ROCK = 0.12 -- metres they push each other back and forth
local DRAGS = 0.3 -- metres a second that one from behind drags them backwards
local STIFF, FASTEST = 6.0, 1.8 -- how hard they are moved to where they should be, and metres a second at most
local ENOUGH = 0.015 -- metres off at which nobody is moved
local BEND_EVERY, BEND_LASTS_MS = 0.1, 400
local OWN_EYES = 0.6 -- metres from the middle of the player to the picture, in first person
local ROOM = 0.34 -- metres: a head closer to the picture than this has its hair or its inside in it
local ROOM_GOOD = 0.42 -- from here on it comes back
local AWAY_BACK, AWAY_ASIDE = 28, 25 -- degrees at most that it leans back and tips its neck out of the way
local AWAY_IN = 0.25 -- seconds until it is all the way out
local AWAY_EVERY = 0.05
local AWAY_LOGGED = 12
local ENOUGH_FAILED = 20 -- tries without a single one that works
local BEHIND_FROM = -0.35 -- how far round the back counts as behind: the cosine of the angle
local FACING_FROM = 0.4 -- the same for you, below which you are turned to face it

type Grab = {
    ped: string, -- the zombie
    target: string,
    player: boolean, -- it is holding you
    since: number,
    bites: number, -- how many it takes
    bitten: number,
    teeth: number, -- how many of them have landed
    health: number, -- the zombie's, to notice when someone hurts it
    stubborn: boolean, -- being hurt does not make it let go
    pinned: boolean, -- you are on the ground under it
    style: string,
    close: boolean,
    extra: number, -- seconds of wrestling before the first bite
    turned: boolean, -- it has their back already
    faced: boolean?, -- you have been turned round to it
    from: number, -- metres apart when it began
    side: number, -- 1 or -1: which way round they swing, and which side of the neck it goes for
    clinch: { x: number, y: number, dx: number, dy: number, at: number }?, -- where the two came together
    bend_at: number,
    away: number, -- in first person: how far it leans out of your eyes, 0 to 1
    away_at: number,
    away_side: number, -- 1 to its right, -1 to its left
    nearest: number, -- metres its head has been from the picture
    presses: number, -- how often you have pressed the key to get away
    x: number, -- where you were when it got you
    y: number,
    head: number, -- the number of the target's head bone, -1 when there is none
    base: number, -- the middle of the target's body if it stood, reckoned from its head
    low: number, -- metres the target is lower than the zombie, because it crouches
    good: { x: number, y: number, z: number }?, -- the last place you got to without anything solid in between
    spot: { x: number, y: number, z: number, at: number, slips: number }?, -- where you are kept, and since when
    yours: boolean, -- you are the zombie
    survives: boolean, -- the target gets away in the end, as you do
    moves: Moves.Pair?, -- the game's own moves, while they play
    freed: boolean?, -- it is on its way off you: true because you mashed, false because it has had enough
    brief: Brief?,
    on_teeth: () -> (),
    on_done: () -> (),
}

-- A short hold of you with nothing to press, for core/infection.luau. It ends in a bite, or you get away.
-- `on_free` runs as you push it off, `on_broken` when something else ended the hold: true when it was hurt or fell.
type Brief = { bites: boolean, seconds: number, on_free: () -> (), on_broken: ((boolean) -> ())? }

-- How you are kept in place.
local AUTO, BACK, CONTROLS = "Automatic", "Put back", "No controls"
local WAYS = { BACK, CONTROLS }
local SLIPS = 0.35 -- metres you may move before a way counts as useless
local SLIPS_IN_A_ROW = 5 -- frames of that; one alone may be a blow or a fall
local FALLING = -1.5 -- metres a second; nobody is stopped in mid-air
local LOST_AFTER = 0.5 -- seconds without a sign of the hold, after which everything is given back
local way = 1 -- which of WAYS Automatic has got to; it starts over with every start of the mod
local took_control = false
local pinned_at = 0.0

local cfg = Rules.values -- zombies.luau adds the other settings, next to the biting ones
Settings.choice({ tab = "Keys", key = "struggle_key", label = "Shove it off", help = "Press this when a zombie has you.", default = "SPACE", options = { "SPACE", "E", "F", "G", "X", "B" } })
Settings.switch({ tab = "Grabs", key = "grab_holds", label = "They hold you in place", help = "Off lets you walk while one has you. It still hangs on and bites.", default = true })
Settings.choice({ tab = "Grabs", key = "hold_way", label = "How they hold you", help = "Automatic uses No controls, which stops shooting too, only when Put back fails.", default = AUTO, options = { AUTO, BACK, CONTROLS } })
Settings.number({ tab = "Grabs", key = "hold_seconds", label = "They hold you for", help = "It bites twice in that time, for half the damage each.", unit = " s", default = 3, min = 1, max = 8, step = 1, presets = { 2, 3, 4, 6 } })
Settings.number({ tab = "Grabs", key = "hold_rest", label = "Rest between holds", help = "How long nothing can grab you after one let go. Shorter in later rounds.", unit = " s", default = 4, min = 1, max = 15, step = 1, presets = { 2, 4, 6, 10 } })
Settings.choice({ tab = "Keys", key = "struggle_button", label = "Shove it off, controller", help = "The same on a controller, with its PlayStation and Xbox name.", default = "Circle / B", options = { "Circle / B", "Cross / A", "Square / X", "Triangle / Y" } })
Settings.number({ tab = "Grabs", key = "struggle_presses", label = "Presses to break free", help = "For mashing. With one press, more of them make you wait longer.", default = 6, min = 1, max = 20, step = 1, presets = { 3, 6, 8, 12 } })

Settings.choice({ tab = "Grabs", key = "struggle_way", label = "How you break free", help = "One press of the button, or mash it as before.", default = "One press", options = { "One press", "Mash" } })
Settings.number({ tab = "Grabs", key = "struggle_wait", label = "It holds on at least", help = "With one press. Pressing sooner counts, but it lets go after this.", unit = " s", default = 0.5, min = 0, max = 3, step = 0.1, presets = { 0, 0.5, 1, 2 } })
Settings.choice({ tab = "Grabs", key = "grab_style", label = "How they grab", help = "The game's own wrestling moves, or ours: face to face, from behind, or arms out. Compare them in Testing.", default = REAL, was = WRESTLE, options = { REAL, WRESTLE, MIX, BEHIND, ARMS_OUT } })
Settings.switch({ tab = "Grabs", key = "grab_walls", label = "No grabs through walls", help = "Nothing takes hold of you through bars, a fence, glass or the side of a bus, and no hold carries you to the other side.", default = true })
Settings.switch({ tab = "Grabs", key = "grab_turns", label = "They turn you round", help = "When one gets you from behind, you end up face to face. The game's own moves always do that.", default = true })
Settings.number({ tab = "Grabs", key = "wrestle_seconds", label = "Wrestle before the bite", help = "How long their victims can struggle, and you can still save them.", unit = " s", default = 1, min = 0, max = 5, step = 0.5, presets = { 0, 1, 2, 3 } })
Settings.switch({ tab = "Grabs", key = "grab_stoops", label = "They bend down to you", help = "When you crouch, one that grabs you in our own way bends at the hips, down to your neck.", default = true })
Settings.switch({ tab = "Grabs", key = "grab_close", label = "Hold them closer", help = "Chest to chest. Off leaves a little room between the two.", default = true, was = false })
Settings.switch({ tab = "Grabs", key = "grab_away", label = "Faces out of your eyes", help = "In first person: a head that would cover your view leans away.", default = true })

local Grab = {}
Grab.styles = { REAL, WRESTLE, BEHIND, ARMS_OUT }
Grab.slippery = false -- true while nothing can hold you

local grabs: { Grab } = {}
local held: { [string]: boolean } = {}
local holding: { [string]: boolean } = {}
local player_free_at = 0.0

local told = 0
local logged = false
local no_bend, failed = false, 0
local aways = 0

-- True while a zombie has hold of this ped.
Grab.shown = {} :: { [string]: boolean } -- friends whom one of the host's zombies has, core/shared_city plays that
function Grab.is_held(ped: string): boolean
    return held[ped] == true or Grab.shown[ped] == true
end

-- Whom a zombie has hold of.
function Grab.whom(ped: string): string?
    if holding[ped] then
        for _, g in grabs do
            if g.ped == ped then
                return g.target
            end
        end
    end
    return nil
end

-- True while this zombie has hold of someone.
function Grab.is_holding(ped: string): boolean
    return holding[ped] == true
end

-- Bars are thin, so it takes many lines, at the hips and at the chest.
local SOLID, HALF_WIDE = 1 + 16 + 64, 0.24 -- the city, things and glass; metres
local LINES = 22 -- side by side, by turns at the hips and at the chest
local WALL_EVERY = 0.4 -- seconds until the same one is looked at again
local MOVES_ON, OTHER_FLOOR = 0.2, 2.0 -- metres
local walled: { [string]: { is: boolean, at: number } } = {}

local function solid(ax: number, ay: number, az: number, bx: number, by: number, bz: number, wide: number): boolean
    local dx, dy = bx - ax, by - ay
    local flat = math.sqrt(dx * dx + dy * dy)
    if flat < 0.05 then
        return false
    end
    local sx, sy = -dy / flat * wide, dx / flat * wide
    for i = 0, LINES - 1 do
        local aside, up = -1 + 2 * i / (LINES - 1), if i % 2 == 0 then -0.1 else 0.35
        local hit = Spots.between(ax + sx * aside, ay + sy * aside, az + up, bx + sx * aside, by + sy * aside, bz + up, SOLID)
        -- What somebody wears or carries is in nobody's way.
        if hit ~= nil and not (Game.exists(hit) and Game.call("ENTITY::IS_ENTITY_ATTACHED", "h->b", hit) == true) then
            return true
        end
    end
    return false
end

-- Whether something solid stands between you and this one.
local function is_walled(ped: string, target: string): boolean
    if not cfg.grab_walls then
        return false
    end
    local known = walled[ped]
    if known ~= nil and Game.now < known.at then
        return known.is
    end
    local x, y, z = Game.position(ped)
    local tx, ty, tz = Game.position(target)
    local is = x ~= nil and tx ~= nil and solid(x, y, z, tx, ty, tz, HALF_WIDE)
    if is and (known == nil or not known.is) then
        Host.log("grab: something solid is between you, so it can't take hold of you")
    end
    walled[ped] = { is = is, at = Game.now + WALL_EVERY }
    return is
end

-- The bus somebody rides or stands in. Its roof is felt from above, because lines from inside find nothing.
local VEHICLES, ROOF, LONG, HIGH = 2, 4.0, 7.5, 2.6 -- metres
local aboard: { [string]: { bus: string?, at: number } } = {}
local shut_out = false

local function bus_of(ped: string): string?
    local known = aboard[ped]
    if known ~= nil and Game.now < known.at then
        return known.bus
    end
    local x, y, z = Game.position(ped)
    local bus = if x ~= nil then Spots.between(x, y, z + ROOF, x, y, z, VEHICLES) else nil
    if bus ~= nil then
        local low, high = buffer.create(16), buffer.create(16)
        if Game.exists(bus) then
            Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", bus), low, high)
        end
        if buffer.readf32(high, 4) - buffer.readf32(low, 4) < LONG or buffer.readf32(high, 8) - buffer.readf32(low, 8) < HIGH then
            bus = nil
        end
    end
    aboard[ped] = { bus = bus, at = Game.now + WALL_EVERY }
    return bus
end

-- Whether you are in a bus that this one is not in. At the wheel it is a car like any other, and they pull you out.
Grab.sheltered = nil :: string? -- you, for a moment after you got into the RV
function Grab.shut_in(player: string, ped: string?): boolean
    if Grab.sheltered ~= nil and Grab.sheltered == player then
        return true
    end
    local bus = if cfg.grab_walls then bus_of(player) else nil
    if bus == nil or Game.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", bus, -1) == player then
        shut_out = false
        return false
    end
    local is = ped == nil or bus_of(ped) ~= bus
    if is and not shut_out then
        shut_out = true
        Host.log("grab: you are in a bus, so only those in it can take hold of you")
    end
    return is
end

-- With `ped`, the one that wants to: not through a wall either, when it is you.
Grab.spares = nil :: string? -- nobody gets hold of this one: a player who is down
function Grab.can_hold(target: string, player: string, ped: string?): boolean
    if target == Grab.spares then
        return false
    end
    if target == player and Grab.shut_in(player, ped) then
        return false
    end
    if ped ~= nil and target == player and is_walled(ped, target) then
        return false
    end
    return not held[target] and not holding[target] and (target ~= player or (Game.now >= player_free_at and not Grab.slippery))
end

-- The air took some of its health. Nobody hurt it, so it does not let go.
function Grab.withered(ped: string, health: number)
    for _, g in grabs do
        if g.ped == ped then
            g.health = math.min(g.health, health)
        end
    end
end

-- Whether one press is enough to get away.
function Grab.one_press(): boolean
    return cfg.struggle_way == "One press"
end

-- For the sign on the screen: how far you are with breaking free, from 0 to 1, and the zombie that has you.
-- Nothing when no zombie has you.
function Grab.on_you(): (number?, string?)
    for _, g in grabs do
        if g.player and g.freed == nil then
            return if Grab.one_press() then 0 else math.min(1, g.presses / cfg.struggle_presses), g.ped
        end
    end
    return nil, nil
end

-- Whether the one that has you holds you only for a moment, with nothing to press.
function Grab.is_brief(): boolean
    for _, g in grabs do
        if g.player and g.brief ~= nil then
            return true
        end
    end
    return false
end

local function health_of(ped: string): number
    local health = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    return if type(health) == "number" then health else 0
end

-- What to do to get away, in words. The game doesn't say which of the two you hold, so it names both.
function Grab.how(): string
    local button = cfg.struggle_button
    if Host.has_playstation_pad() then
        button = string.match(button, "^%a+") or button
    end
    local keys = if require("@/core/joined_2")("core/use_key").on_pad() then button else cfg.struggle_key .. " or " .. button
    return (if Grab.one_press() then "Press " else "Mash ") .. keys
end

-- True when `ped` is at the back of `target`.
local function at_the_back(ped: string, target: string, from: number): boolean
    local x, y = Game.position(ped)
    local tx, ty = Game.position(target)
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", target)
    if x == nil or tx == nil or type(heading) ~= "number" then
        return false
    end
    local dx, dy = x - tx, y - ty
    return (dx * -math.sin(heading) + dy * math.cos(heading)) / math.max(math.sqrt(dx * dx + dy * dy), 0.01) < from
end

-- "From behind" is only for those it comes at from there. You are not turned for it, so from the front it always wrestles you.
local function pick_style(back: boolean, player: boolean): string
    if cfg.grab_style == REAL then
        return if Moves.ready() then REAL else WRESTLE
    elseif cfg.grab_style == ARMS_OUT or cfg.grab_style == WRESTLE then
        return cfg.grab_style
    elseif back or (not player and (cfg.grab_style == BEHIND or math.random() * 100 < PULLS_BACK)) then
        return BEHIND
    end
    return WRESTLE
end

-- `on_teeth` runs as each bite lands, `on_done` once it has had all its bites.
-- A `stubborn` one hangs on while it is being hurt. `pinned` is for when it has knocked you down. `how` picks one of
-- Grab.styles in place of the setting, and `close` does the same for "Hold them closer". `survives` is for somebody who
-- only takes a bite and goes on.
function Grab.start(ped: string, target: string, player: boolean, bites: number, on_teeth: () -> (), on_done: () -> (), stubborn: boolean?, pinned: boolean?, how: string?, close: boolean?, survives: boolean?, brief: Brief?)
    if not logged then
        logged = true
        Host.log("first grab") -- the last line in the log if the game does not like any of this
    end
    local back = at_the_back(ped, target, BEHIND_FROM)
    local style = how or (if pinned then ARMS_OUT else pick_style(back, player))
    if style == REAL and not Moves.ready() then
        style = WRESTLE
    end
    local extra = if player or style == ARMS_OUT then 0 else cfg.wrestle_seconds
    local lasts = if player then (if pinned then PINNED else cfg.hold_seconds) else BITE_LASTS * bites + extra
    local ms = math.floor((lasts + 0.5) * 1000)
    local x, y = Game.position(target)
    local zx, zy = Game.position(ped)
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, ms)
    if player then
        if told < TELL_TIMES and brief == nil then
            told += 1
            Notices.say(Grab.how() .. " to shove a zombie off" .. (if style == REAL then "" else ", or shoot it"))
        end
    else
        Game.borrow(target)
        Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", target, true)
        if Game.is_settled(target) then
            Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", target, false, false)
        end
        Game.call("TASK::TASK_STAND_STILL", "h,i32->", target, ms)
    end
    held[target] = true
    holding[ped] = true
    table.insert(grabs, {
        ped = ped,
        target = target,
        player = player,
        since = Game.now,
        bites = bites,
        bitten = 0,
        teeth = 0,
        health = health_of(ped),
        stubborn = stubborn == true,
        pinned = pinned == true,
        style = style,
        close = if close ~= nil then close else cfg.grab_close,
        extra = extra,
        turned = if player then at_the_back(ped, target, FACING_FROM) else back,
        from = if x ~= nil and zx ~= nil then Game.distance(x, y, 0, zx, zy, 0) else 0,
        side = if math.random() < 0.5 then 1 else -1,
        clinch = nil,
        bend_at = 0,
        away = 0,
        away_at = 0,
        away_side = 1,
        nearest = math.huge,
        head = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", target, Host.signed_hash("SKEL_Head")) or -1,
        base = 0,
        low = 0,
        presses = 0,
        yours = not player and ped == Game.call("PLAYER::PLAYER_PED_ID", "->h"),
        survives = player or survives == true,
        moves = nil,
        freed = nil,
        x = x or 0,
        y = y or 0,
        brief = brief,
        on_teeth = on_teeth,
        on_done = on_done,
    })
end

-- Undoes whatever keeps you in place. Harmless when nothing does.
local function give_back()
    if took_control then
        took_control = false
        Game.call("PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", 0, 1, 0)
    end
end

-- From the other part of the mod: gives you back your legs when the part that holds you has stopped running.
function Grab.watch()
    if took_control and Game.now - pinned_at > LOST_AFTER then
        give_back()
        Host.log("hold: nobody was looking after it any more, so you can move again")
    end
end

-- Lets go. `got_away` is for someone who is still standing: they get their legs back and run.
-- `saved` says that somebody made the zombie let go, and `why` is for the log.
local function let_go(g: Grab, got_away: boolean, saved: boolean?, why: string?)
    local at = table.find(grabs, g)
    if at ~= nil then
        table.remove(grabs, at)
        if g.nearest < math.huge and aways < AWAY_LOGGED then
            aways += 1
            Host.log(string.format("grab: in first person its head came to %.2f m from the picture, in the end it leant %.0f%% away", g.nearest, g.away * 100))
        end
    end
    held[g.target] = nil
    holding[g.ped] = nil
    if g.moves ~= nil then
        Moves.stop(g.moves)
        g.moves = nil
        if NO_BLOOD[cfg.blood] then -- those bites bleed by themselves
            for _, ped in { g.ped, g.target } do
                if Game.exists(ped) then
                    Game.call("PED::CLEAR_PED_BLOOD_DAMAGE", "h->", ped)
                end
            end
        end
    end
    if g.yours then
        give_back()
    end
    if g.player then
        give_back()
        player_free_at = Game.now + cfg.hold_rest
        local x, y = nil, 0.0
        if Game.exists(g.target) then
            x, y = Game.position(g.target)
        end
        local moved = if x ~= nil then math.sqrt((x - g.x) ^ 2 + (y - g.y) ^ 2) else -1
        Host.log(string.format("%s you for %.1f s, %d of %d bites, %d presses, you moved %.1f m (%s): %s", if g.pinned then "pinned" else "held", Game.now - g.since, g.teeth, if g.pinned then #PINNED_TEETH else #HOLD_TEETH, g.presses, moved, if g.pinned or not cfg.grab_holds then "not kept in place" elseif cfg.hold_way == AUTO then WAYS[way] else cfg.hold_way, why or (if saved then "it was hurt or fell" elseif got_away then "apart, or somebody died" else "it had enough")))
        if g.brief ~= nil and g.brief.on_broken ~= nil and got_away and why == nil then
            g.brief.on_broken(saved == true)
        end
        return
    end
    if not Game.exists(g.target) or Game.dead(g.target) then
        Game.give_back(g.target)
        return
    end
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", g.target, false)
    Game.give_back(g.target)
    if saved then
        Events.fire("saved", g.target)
    end
    if got_away then
        Game.call("TASK::CLEAR_PED_TASKS", "h,b->", g.target, false)
        if Game.exists(g.ped) and not Game.is_cop(g.target) then
            Game.scare_up(g.target, g.ped, false)
        end
    end
end

-- Turns a ped at a point. Headings are in radians and 0 faces +Y.
local function face(ped: string, dx: number, dy: number)
    Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, math.atan2(-dx, dy))
end

-- Points an arm or the head at a place in the world. The game forgets this every frame.
local function reach(ped: string, part: number, x: number, y: number, z: number)
    Game.call("PED::SET_IK_TARGET", "h,i32,h,i32,v3,i32,i32,i32->", ped, part, Game.NOBODY, -1, x, y, z, 0, 200, 200)
end

-- Whether the picture is taken from the player's own head.
local function sees_from_own_eyes(x: number, y: number, z: number): boolean
    local cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    return type(cx) == "number" and math.abs(cz - z) < 1.3 and math.sqrt((cx - x) ^ 2 + (cy - y) ^ 2) < OWN_EYES
end

-- Leans a back forward, or backward below 0. The game forgets this after a moment.
local function lean(ped: string, degrees: number)
    if no_bend then
        return
    end
    local fine, problem = Bones.lean(ped, degrees, BEND_LASTS_MS)
    if fine then
        failed = -math.huge
        return
    end
    failed += 1 -- one body may be built in another way, but not all of them
    if failed > ENOUGH_FAILED then
        no_bend = true
        Host.log("grab: backs cannot bend here: " .. tostring(problem))
    end
end

local frame, last_tick = 0.0, 0.0 -- seconds the last frame took

-- Moves a body a little way. Somebody who stands still does not budge for a push in the real game, so it is put there,
-- a few centimetres in every frame.
local function slide(ped: string, x: number, y: number, z: number, dx: number, dy: number, metres: number)
    if metres > 0 then
        Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, x + dx * metres, y + dy * metres, z, false, false, false, 0.0)
    end
end

local function push_to(ped: string, x: number, y: number, z: number, to_x: number, to_y: number)
    local dx, dy = to_x - x, to_y - y
    local far = math.sqrt(dx * dx + dy * dy)
    if far > ENOUGH then
        slide(ped, x, y, z, dx / far, dy / far, math.min(far * math.min(1, STIFF * frame), FASTEST * frame))
    end
end

local seen: { [string]: boolean } = {} -- the ways whose first grab is in the log

-- Moves the two as one: they swing round each other and rock, and one from behind drags its victim along. You stay where
-- you are, so then only the zombie moves.
local function clinch(g: Grab, x: number, y: number, z: number, tx: number, ty: number, tz: number, dx: number, dy: number, flat: number)
    local c = g.clinch
    if c == nil then
        if flat > HAS_THEM then
            if g.player or Game.now - g.since < TEETH_AT + g.extra then
                slide(g.ped, x, y, z, dx, dy, math.min(LUNGE * frame, flat - HAS_THEM + ENOUGH))
            elseif not seen[g.style .. " far"] then
                seen[g.style .. " far"] = true
                Host.log(string.format("grab: %s never got hold of them, still %.1f m apart", g.style, flat))
            end
            return
        end
        if not seen[g.style] then
            seen[g.style] = true
            Host.log(string.format("grab: %s, from %.1f m, has them at %.1f m after %.1f s", g.style, g.from, flat, Game.now - g.since))
        end
        c = { x = (x + tx) / 2, y = (y + ty) / 2, dx = dx, dy = dy, at = Game.now }
        g.clinch = c
    end
    local from = c :: any
    local t = Game.now - from.at
    local behind = g.style == BEHIND
    local angle = math.atan2(from.dy, from.dx) + math.sin(t * 1.9) * (if behind then SWING_BEHIND else SWING) * g.side
    local ax, ay = math.cos(angle), math.sin(angle)
    local eyes = g.player and cfg.grab_away and sees_from_own_eyes(tx, ty, tz) -- chest to chest its head would be in your eyes
    local half = (BETWEEN[g.style] - (if g.close and not eyes then CLOSER else 0)) / 2
    if g.close then
        Game.call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", g.ped, g.target, true)
        Game.call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", g.target, g.ped, true)
    end
    if g.low > 0 then -- it bends down to somebody who crouches, and needs room for that
        half += g.low * (if cfg.grab_stoops then HIPS_BACK else STOOPS_BACK) / 2
    end
    if g.player then
        push_to(g.ped, x, y, z, tx - ax * half * 2, ty - ay * half * 2)
        return
    end
    local along = if behind then -DRAGS * t else math.sin(t * 3.1) * ROCK
    local mx, my = from.x + from.dx * along, from.y + from.dy * along
    push_to(g.ped, x, y, z, mx - ax * half, my - ay * half)
    push_to(g.target, tx, ty, tz, mx + ax * half, my + ay * half)
end

-- How low the target is right now: the game does not say who crouches, but it says where the head is.
local function find_height(g: Grab, z: number, tz: number)
    g.base, g.low = tz, 0
    if g.head < 0 then
        return
    end
    local _, _, head = Game.call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", g.target, g.head)
    if type(head) ~= "number" or head == 0 or math.abs(head - tz) > 1.2 then
        return
    end
    local low = z - (head - HEAD_UP)
    if low > CROUCHES then
        g.base, g.low = head - HEAD_UP, math.min(low, LOWEST)
        if not seen.crouch and g.player then
            seen.crouch = true
            Host.log(string.format("grab: you are %.2f m lower, so it bends down", low))
        end
    end
end

-- Where the hands and heads go. `into` is the time since the current bite began, below 0 while they still wrestle.
local function wrestle(g: Grab, x: number, y: number, z: number, tx: number, ty: number, tz: number, dx: number, dy: number, into: number)
    local t = Game.now - g.since
    local bites = into > TEETH_AT * 0.6
    local shift, pull = math.sin(t * 7.0) * 0.05, math.sin(t * 9.0 + 1) * (if bites then 0.03 else 0.08)
    -- Ahead of the zombie, to its left, and up from the middle of a body.
    local function at_victim(ped: string, part: number, ahead: number, left: number, up: number)
        reach(ped, part, tx + dx * ahead - dy * left, ty + dy * ahead + dx * left, tz + up)
    end
    local function at_zombie(ped: string, part: number, ahead: number, left: number, up: number)
        reach(ped, part, x + dx * ahead - dy * left, y + dy * ahead + dx * left, z + up)
    end
    if g.style == BEHIND then -- one arm across the chest and one round the neck
        at_victim(g.ped, IK_LEFT_ARM, 0.22, -0.12, 0.3 + shift)
        at_victim(g.ped, IK_RIGHT_ARM, 0.16, 0.08, 0.46 + shift / 2)
        if not g.player then -- they pull at those arms
            at_victim(g.target, IK_LEFT_ARM, 0.26, 0.04, 0.42 + pull)
            at_victim(g.target, IK_RIGHT_ARM, 0.26, -0.08, 0.32 - pull)
        end
    else -- a hand at the back of the neck and an arm round the ribs
        local s = g.side
        at_victim(g.ped, if s > 0 then IK_LEFT_ARM else IK_RIGHT_ARM, 0.08, 0.1 * s, 0.5 + shift / 2)
        at_victim(g.ped, if s > 0 then IK_RIGHT_ARM else IK_LEFT_ARM, 0.14, -0.24 * s, 0.14 + shift)
        if not g.player then -- they push at its chest and its face; their left is its right
            at_zombie(g.target, IK_LEFT_ARM, 0.1 + pull, -0.14, if s > 0 then 0.28 else 0.52)
            at_zombie(g.target, IK_RIGHT_ARM, 0.1 - pull, 0.14, if s > 0 then 0.52 else 0.28)
        end
    end
    if bites and g.away == 0 then
        at_victim(g.ped, IK_HEAD, 0, 0.1 * g.side, NECK_UP - 0.06)
    end
    if not g.player then -- the head goes away from the teeth
        at_victim(g.target, IK_HEAD, if g.style == BEHIND then 0.5 else -0.3, -0.7 * g.side, 0.9)
    end
    if Game.now >= g.bend_at then
        g.bend_at = Game.now + BEND_EVERY
        if not (g.player and sees_from_own_eyes(tx, ty, tz)) then -- or you look at its head from the inside
            lean(g.ped, (if bites then 26 else 12 + pull * 60) + g.low * STOOPS)
            if g.low > 0 and cfg.grab_stoops then
                local fine, why = Bones.stoop(g.ped, math.min(g.low * HIPS, HIPS_MOST), BEND_LASTS_MS)
                if not seen.hips then
                    seen.hips = true
                    Host.log("grab: " .. (if fine then "it bends at the hips too" else "its hips do not bend here: " .. tostring(why)))
                end
            end
        end
        if not g.player then
            lean(g.target, (if g.style == BEHIND then -10 else -15) + pull * 90)
        end
    end
end

-- In first person a head can end up right at the picture, and long hair then hides everything. That one leans back and to its
-- own side until there is room, whichever moves it is in, and comes back when there is more than enough. `dx`, `dy`: where it looks.
local function out_of_your_eyes(g: Grab, tx: number, ty: number, tz: number, dx: number, dy: number)
    if not cfg.grab_away or Game.now < g.away_at then
        return
    end
    g.away_at = Game.now + AWAY_EVERY
    local cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local bone = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", g.ped, Host.signed_hash("SKEL_Head"))
    local hx, hy, hz = nil, 0.0, 0.0
    if type(bone) == "number" and bone >= 0 and type(cx) == "number" and sees_from_own_eyes(tx, ty, tz) then
        hx, hy, hz = Game.call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", g.ped, bone)
    end
    local off = if type(hx) == "number" and (hx ~= 0 or hy ~= 0) then Game.distance(hx, hy, hz, cx, cy, cz) else math.huge
    g.nearest = math.min(g.nearest, off)
    if off < ROOM then
        if g.away == 0 then
            g.away_side = if (hx - cx) * dy - (hy - cy) * dx >= 0 then 1 else -1
        end
        g.away = math.min(1, g.away + AWAY_EVERY / AWAY_IN)
    elseif off > ROOM_GOOD then
        g.away = math.max(0, g.away - AWAY_EVERY / AWAY_IN / 2)
    end
    if g.away > 0 then
        lean(g.ped, -AWAY_BACK * g.away)
        Host.lean(g.ped, "aside", AWAY_ASIDE * g.away * g.away_side, BEND_LASTS_MS, function()
            return false, nil
        end)
    end
end

local function no_actions(names: { string })
    for _, action in names do
        Game.call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, Host.hash("INPUT_" .. action), true)
    end
end

-- Keeps you where you are for this frame. Whatever lasts longer than that is undone by give_back.
local function pin(g: Grab)
    if not cfg.grab_holds and not g.pinned then
        return
    end
    no_actions(NOT_WHILE_HELD)
    if g.pinned then
        return -- on the ground already, and still sliding from the blow
    end
    no_actions(WALKING)
    pinned_at = Game.now
    if g.moves ~= nil then
        no_actions(FIGHTING)
        return -- those move you themselves
    end
    local x, y, z = Game.position(g.target)
    local _, _, falls = Game.call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", g.target, -1)
    if x == nil or (g.spot == nil and (falls or 0) < FALLING) then
        return
    end
    local spot = g.spot
    if spot == nil then
        spot = { x = x, y = y, z = z, at = Game.now, slips = 0 }
        g.spot = spot
    end
    local slipped = math.sqrt((x - spot.x) ^ 2 + (y - spot.y) ^ 2)
    spot.slips = if slipped > SLIPS then spot.slips + 1 else 0
    if cfg.hold_way == AUTO and spot.slips >= SLIPS_IN_A_ROW and way < #WAYS then
        Host.log(string.format("hold: \"%s\" does not keep you in place, %.1f m in %.1f s. Next: \"%s\"", WAYS[way], slipped, Game.now - spot.at, WAYS[way + 1]))
        way += 1
        give_back()
        spot.x, spot.y, spot.z, spot.at, spot.slips, slipped = x, y, z, Game.now, 0, 0
    end
    local now = if cfg.hold_way == AUTO then WAYS[way] else cfg.hold_way
    if now == BACK then
        if slipped > 0.02 then
            Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", g.target, spot.x, spot.y, spot.z, false, false, false, 0.0)
        end
    elseif not took_control and Game.call("PLAYER::IS_PLAYER_CONTROL_ON", "i32->b", 0) ~= false then
        took_control = true
        Game.call("PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", 0, 0, 0)
    end
end

-- Back to one of our own ways, in the middle of a grab.
local function without_moves(g: Grab)
    if g.moves ~= nil then
        Moves.stop(g.moves)
        g.moves = nil
    end
    if g.player or g.yours then
        give_back()
    end
    g.style, g.clinch, g.spot = WRESTLE, nil, nil
    g.since = Game.now - g.extra - g.bitten * BITE_LASTS
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", g.ped, 6000)
    if not g.player then
        Game.call("TASK::TASK_STAND_STILL", "h,i32->", g.target, 6000)
    end
end

-- True once you have pressed often enough.
local function shoved_off(g: Grab): boolean
    if g.brief ~= nil then
        return not g.brief.bites and Game.now - (if g.moves ~= nil then g.moves.since else g.since) >= g.brief.seconds and (g.moves == nil or g.moves.doing == "hold")
    end
    if Host.screens ~= nil and Host.screens.busy() then
        return false
    end
    if Host.key_pressed(cfg.struggle_key) or Host.button_pressed(string.sub(cfg.struggle_button, -1)) then
        g.presses += 1
    end
    if Grab.one_press() then
        if OwnPrompt.free() then
            g.presses += 1
        end
        return g.presses >= 1 and Game.now - g.since >= cfg.struggle_wait * cfg.struggle_presses / USUAL_PRESSES
    end
    return g.presses >= cfg.struggle_presses
end

local function shove(g: Grab, dx: number, dy: number)
    let_go(g, true, true, if g.brief ~= nil then "it was a short one" else "you shoved it off")
    if g.brief ~= nil then
        g.brief.on_free()
    end
    Throws.throw(g.ped, -dx * SHOVE, -dy * SHOVE, SHOVE_UP)
end

-- A grab with the game's own moves, from the moment it has got to you. It holds on, bites, and is pushed off in the end,
-- sooner when you mash. The time it holds you is the one that is set, as long as there is room for a bite in it.
local function with_moves(g: Grab, pair: Moves.Pair, dx: number, dy: number)
    if pair.again > 0 and (g.player or g.yours) and not took_control and Game.call("PLAYER::IS_PLAYER_CONTROL_ON", "i32->b", 0) ~= false then
        took_control = true -- a key of yours got in the way, although it was blocked
        Game.call("PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", 0, 0, 0)
    end
    if g.yours then
        pinned_at = Game.now
        no_actions(NOT_WHILE_HELD)
        no_actions(WALKING)
        no_actions(FIGHTING)
    elseif g.player then
        pin(g)
        if g.freed == nil and shoved_off(g) then
            g.freed = true
            if g.brief ~= nil then
                g.brief.on_free()
            end
            if not Moves.break_free(pair) then
                shove(g, dx, dy)
                return
            end
        end
    end
    local hold_for = if g.brief ~= nil then (if g.brief.bites then g.brief.seconds else math.huge) elseif g.player then cfg.hold_seconds - Moves.bite_takes(pair) elseif g.bitten == 0 then g.extra else 0
    local what = Moves.run(pair, math.max(hold_for, HOLDS_ON))
    if what == "failed" then
        if g.freed == true then
            shove(g, dx, dy)
        elseif g.freed == false then
            let_go(g, false)
            g.on_done()
        elseif pair.stuck and not g.survives then
            -- Rather than bite somebody who stands there as if nothing happened, it takes them down.
            Host.log("grab: takes them down instead")
            Game.knock_over(g.target, DOWN_FOR)
            g.on_teeth()
            let_go(g, false)
            g.on_done()
        else
            without_moves(g)
        end
    elseif what == "teeth" then
        if g.player or g.teeth == g.bitten then -- both rows hurt you, half as much each
            g.teeth += 1
            g.on_teeth()
        end
    elseif what == "bitten" then
        g.bitten += 1
        if g.bitten < g.bites and not g.player then
            if not Moves.hold(pair) then
                without_moves(g)
            end
            return
        elseif g.survives then
            g.freed = false
            if Moves.break_free(pair) then
                return
            end
        end
        let_go(g, false)
        g.on_done()
    elseif what == "off" and g.freed == true then
        shove(g, dx, dy)
    elseif what == "free" then
        let_go(g, false)
        g.on_done()
    end
end

-- The game's own moves carry you along and stop for nothing. True when that took you through something: then you are back
-- where you were, and the hold is over.
local function went_through(g: Grab, x: number, y: number, z: number): boolean
    if not g.player or g.pinned or not cfg.grab_walls then
        return false
    end
    local good = g.good
    if good == nil or math.abs(z - good.z) > OTHER_FLOOR then
        g.good = { x = x, y = y, z = z }
        return false
    end
    local moved = Game.distance(x, y, 0, good.x, good.y, 0)
    if moved < MOVES_ON then
        return false
    elseif not solid(good.x, good.y, good.z, x, y, z, HALF_WIDE * 0.6) then
        g.good = { x = x, y = y, z = z }
        return false
    end
    Host.log(string.format("grab: the hold moved you %.1f m through something solid, so you are back in front of it", moved))
    let_go(g, true)
    Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", g.target, good.x, good.y, good.z, false, false, false, 0.0)
    return true
end

local function update(g: Grab)
    if not Game.exists(g.ped) or not Game.exists(g.target) or Game.dead(g.ped) or Game.dead(g.target) then
        local killed = false
        if Game.exists(g.ped) and Game.dead(g.ped) then
            local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
            killed = Game.call("PED::GET_PED_SOURCE_OF_DEATH", "h->h", g.ped) == player
                or Game.call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", g.ped, player, true, true) == true
        end
        let_go(g, true, killed)
        return
    end
    local health = health_of(g.ped)
    if (health < g.health and not g.stubborn) or Game.call("PED::IS_PED_RAGDOLL", "h->b", g.ped) == true then
        let_go(g, true, true)
        return
    end
    g.health = health
    local x, y, z = Game.position(g.ped)
    local tx, ty, tz = Game.position(g.target)
    if x == nil or tx == nil then
        let_go(g, true)
        return
    end
    if went_through(g, tx, ty, tz) then
        return
    end
    local apart = Game.distance(x, y, z, tx, ty, tz)
    -- It may start from further off than it can hold on: it leaps the rest of the way first.
    local limit = if g.player then PLAYER_BREAK_AT elseif g.clinch == nil and Game.now - g.since < TEETH_AT then math.max(BREAK_AT, g.from + GIVE) else BREAK_AT
    if apart > limit or Game.in_vehicle(g.target) then
        let_go(g, true)
        return
    end

    local dx, dy = tx - x, ty - y
    local flat = math.max(math.sqrt(dx * dx + dy * dy), 0.01)
    dx, dy = dx / flat, dy / flat
    if g.player then
        out_of_your_eyes(g, tx, ty, tz, dx, dy)
    end
    if g.moves ~= nil then
        with_moves(g, g.moves, dx, dy)
        return
    end
    if g.player and shoved_off(g) then
        shove(g, dx, dy)
        return
    end
    local into = Game.now - g.since - g.extra - g.bitten * BITE_LASTS
    local tug = if into > TEETH_AT then math.sin(into * TUGS * math.pi * 2) * TUG else 0
    face(g.ped, dx + dy * tug, dy - dx * tug)
    if g.player then
        pin(g)
        -- One that comes from behind turns you round to it, once.
        local since = (Game.now - g.since) / SPUN_IN
        if g.turned and (g.style == REAL or (cfg.grab_turns and g.style == WRESTLE)) and not g.pinned and not g.faced then
            g.faced = since >= 1
            local round = (1 - math.min(1, since)) * math.pi * g.side
            face(g.target, -dx * math.cos(round) + dy * math.sin(round), -dx * math.sin(round) - dy * math.cos(round))
        end
    else
        -- From the front they look at it. Somebody it wants from behind is turned round first.
        local round = if g.style ~= BEHIND then 0 elseif g.turned then math.pi else math.min(1, (Game.now - g.since) / SPUN_IN) * math.pi * g.side
        local bx, by = -dx + dy * tug, -dy - dx * tug
        face(g.target, bx * math.cos(round) - by * math.sin(round), bx * math.sin(round) + by * math.cos(round))
    end
    if g.style == REAL then
        local room = Moves.reach()
        if Game.now - g.since > LEAPS_FOR then
            without_moves(g)
        elseif flat > room + ENOUGH * 2 then
            slide(g.ped, x, y, z, dx, dy, math.min(LUNGE * frame, flat - room))
        elseif not (g.player and g.turned and not g.faced) then
            g.moves = Moves.begin(g.ped, g.target, math.atan2(dx, -dy))
            if g.moves == nil then
                without_moves(g)
            end
        end
        return
    elseif g.style ~= ARMS_OUT then
        find_height(g, z, tz)
        clinch(g, x, y, z, tx, ty, tz, dx, dy, flat)
    elseif flat > CLOSE and (g.player or Game.now - g.since < TEETH_AT) then
        slide(g.ped, x, y, z, dx, dy, math.min(LUNGE * frame, flat - CLOSE))
    end

    if cfg.grab_reach and g.style ~= ARMS_OUT then
        wrestle(g, x, y, z, tx, ty, if g.low > 0 then g.base else tz, dx, dy, into)
    elseif cfg.grab_reach then
        reach(g.ped, IK_LEFT_ARM, tx - dy * SHOULDER, ty + dx * SHOULDER, tz + SHOULDER_UP)
        reach(g.ped, IK_RIGHT_ARM, tx + dy * SHOULDER, ty - dx * SHOULDER, tz + SHOULDER_UP)
        if into > TEETH_AT * 0.6 then
            reach(g.ped, IK_HEAD, tx, ty, tz + NECK_UP)
        end
        if not g.player then -- they try to push it off
            reach(g.target, IK_LEFT_ARM, x + dy * SHOULDER, y - dx * SHOULDER, z + SHOULDER_UP)
            reach(g.target, IK_RIGHT_ARM, x - dy * SHOULDER, y + dx * SHOULDER, z + SHOULDER_UP)
        end
    end
    if g.player then
        local lasts = if g.brief ~= nil then g.brief.seconds + 1 elseif g.pinned then PINNED else cfg.hold_seconds
        local at = (if g.pinned then PINNED_TEETH else HOLD_TEETH)[g.teeth + 1]
        if at ~= nil and into >= at * lasts and (g.brief == nil or g.brief.bites) then
            g.teeth += 1
            g.on_teeth()
        end
        if into >= lasts then
            let_go(g, false)
            g.on_done()
        end
        return
    end
    if into >= TEETH_AT and g.teeth == g.bitten then
        g.teeth += 1
        g.on_teeth()
    end
    if into >= BITE_LASTS then
        g.bitten += 1
        if g.bitten >= g.bites then
            let_go(g, false)
            g.on_done()
        end
    end
end

-- Whether this one has you right before your own eyes, where nothing should be too big.
function Grab.in_your_eyes(ped: string): boolean
    for _, g in grabs do
        if g.ped == ped and g.player then
            local x, y, z = Game.position(g.target)
            return x ~= nil and sees_from_own_eyes(x, y, z)
        end
    end
    return false
end

function Grab.tick()
    frame, last_tick = math.clamp(Game.now - last_tick, 0, 0.1), Game.now
    for i = #grabs, 1, -1 do
        local g = grabs[i]
        if g ~= nil then
            update(g)
        end
    end
end

-- Makes a zombie let go of whoever it has. `saved` when that is your doing.
function Grab.break_hold(ped: string, saved: boolean?)
    for i = #grabs, 1, -1 do
        if grabs[i].ped == ped then
            let_go(grabs[i], true, saved)
        end
    end
end

-- Makes whatever has hold of this one let go.
function Grab.free(target: string)
    for i = #grabs, 1, -1 do
        if grabs[i].target == target then
            let_go(grabs[i], true)
        end
    end
end

-- Lets go of everyone, for when the outbreak ends.
function Grab.clear()
    for i = #grabs, 1, -1 do
        let_go(grabs[i], true)
    end
    table.clear(walled)
    told = 0
end

Events.on("unload", function()
    give_back()
    Game.give_all_back()
end)

return Grab
end

parts["core/coop"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Playing together, as the rest of this mod sees it. The network is in a mod of its own, gtomod_multi, which may be there or not.
-- When it is, and is the same version as this one, Coop.here is true. The two talk over VISE's events; its lib/gto.luau says how.
-- Nothing in this mod opens a connection.
--
-- Two ways to send:
--   Coop.share(channel, text)  how something is now. Only the newest one counts, so one that gets lost doesn't matter. Whoever
--                              joins later gets the newest of every channel at once, and so knows how a running game stands.
--   Coop.tell(slot, text)      something that happened. Arrives once and in order. Without a slot it goes to everybody.
--
-- Slot 0 is the one who hosts. Texts are plain letters and numbers, up to 900 of them, without " and \.
-- Channel 0 is where a player is, 1 to 15 are free.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Version = require("@/version")

local UP, DOWN = "gto.multi.up", "gto.multi.down"
local GONE = 5.0 -- seconds without a word from it

type Friend = { slot: number, name: string, newest: { [number]: string } }
type Look = { label: string, text: string, shown: boolean }

local Coop = {}

Coop.here = false -- the co-op mod is there, and the same version
Coop.version = "" -- of the co-op mod; "": there is none
Coop.state = "off" -- "hosting" or "guest"
Coop.slot = 0 -- ours
Coop.friends = {} :: { [number]: Friend }
Coop.looks = {} :: { [string]: Look } -- labels and live lines of its settings, by key

local handlers: { [string]: { (...any) -> () } } = {}
local shared: { [number]: string } = {}
local heard: { any } = {} -- since the last frame
local places: { [number]: any } = {} -- of those, the newest state by slot and channel
local greeting: any = nil
local run: any = nil -- of the one that has greeted us
local seen_at = 0.0

-- "here" and "gone" (the co-op mod), "wrong" (it is this version), "ready", "over", "joined" (slot, name), "left" (slot),
-- "state" (slot, channel, text), "event" (slot, text), and what the co-op mod wants: "pages", "bodies", "say", "warn", "go"
function Coop.on(what: string, fn: (...any) -> ())
    handlers[what] = handlers[what] or {}
    table.insert(handlers[what], fn)
end

local function fire(what: string, ...: any)
    for _, fn in handlers[what] or {} do
        local ok, problem = pcall(fn, ...)
        if not ok then
            Host.problem(string.format("coop: '%s' failed: %s", what, tostring(problem)))
        end
    end
end

-- To the co-op mod.
function Coop.ask(...: any)
    Host.tell_mod(DOWN, { ... })
end

function Coop.is_on(): boolean
    return Coop.state ~= "off"
end
Game.together = Coop.is_on

-- Whether this game is the one that runs what is shared, such as the zombies. Also when you play alone.
function Coop.leads(): boolean
    return Coop.state ~= "guest"
end

local function over()
    if Coop.state == "off" then
        return
    end
    Coop.state, Coop.slot = "off", 0
    table.clear(shared)
    for slot in table.clone(Coop.friends) do
        Coop.friends[slot] = nil
        fire("left", slot)
    end
    fire("over")
end

function Coop.leave()
    if Coop.here then
        Coop.ask("leave")
    end
    over()
end

Coop.said = {} :: { [number]: string }
function Coop.share(channel: number, text: string)
    if shared[channel] ~= text then
        shared[channel] = text
        Coop.said[channel] = text
        if Coop.is_on() then
            Coop.ask("share", channel, text)
        end
    end
end

function Coop.tell(slot: number?, text: string)
    if Coop.is_on() then
        Coop.ask("tell", slot or -1, text)
    end
end

local function greet(number: any, letter: any, its_run: any)
    seen_at = Game.now
    Coop.ask("gto", Version.number, Version.letter)
    if its_run == run then
        return
    end
    run = its_run
    over()
    Coop.version = tostring(number) .. tostring(letter)
    Coop.here = number == Version.number and letter == Version.letter
    Host.coop_log = Coop.here
    Host.peek_again()
    Host.log(string.format("coop: the co-op mod is here, version %s%s", Coop.version, if Coop.here then "" else ", which does not fit"))
    if Coop.here then
        Coop.ask("pages")
        fire("here")
    else
        fire("wrong", Coop.version)
    end
end

local function gone()
    Coop.here, Coop.version, run, Host.coop_log = false, "", nil, false
    Host.log("coop: the co-op mod is gone")
    over()
    fire("gone")
end

local function hear(message: any)
    local what, a, b, c, d = message[1], message[2], message[3], message[4], message[5]
    if what == "bye" then
        if run ~= nil then
            gone()
        end
    elseif not Coop.here then
        return
    elseif what == "is" then
        if a == "off" then
            over()
        elseif (a == "hosting" or a == "guest") and type(b) == "number" then
            Coop.state, Coop.slot = a, b
            for channel, text in shared do
                Coop.ask("share", channel, text)
            end
            fire("ready")
        end
    elseif what ~= "fire" then
        fire(what, a, b)
    elseif Coop.state == "off" or type(b) ~= "number" then
        return
    elseif a == "joined" then
        Coop.friends[b] = { slot = b, name = c, newest = {} }
        fire(a, b, c)
    elseif Coop.friends[b] ~= nil then
        if a == "left" then
            Coop.friends[b] = nil
        elseif a == "state" then
            Coop.friends[b].newest[c] = d
        end
        fire(a, b, c, d)
    end
end

-- It speaks in a frame of its own, and what we do then may not be done outside of ours. So it waits here, also while the settings
-- are open. How its settings look is only kept, and so is right in them.
Host.on_mod(UP, function(message: any)
    local what = message[1]
    if what == "here" then
        greeting = message
    elseif what == "looks" and type(message[2]) == "table" then
        for key, look in message[2] do
            Coop.looks[key] = look
        end
    elseif what == "type" then -- at once: the settings are open then
        local kit = Host.screens
        if kit == nil or kit.keyboard == nil then
            Coop.ask("typed", message[2])
        else
            kit.keyboard({ title = tostring(message[5] or "Your name"), value = tostring(message[3]), max = tonumber(message[4]) or 20, on_done = function(text: string)
                Coop.ask("typed", message[2], text)
            end }):open()
        end
    elseif what == "fire" and message[2] == "state" and type(message[3]) == "number" and type(message[4]) == "number" then
        local which = message[3] * 16 + message[4]
        if places[which] ~= nil then
            places[which][5] = message[5]
        else
            places[which] = message
            table.insert(heard, message)
        end
    elseif #heard < 2000 then
        table.insert(heard, message)
    end
end)

Events.on("tick", function()
    if greeting ~= nil then
        local hello = greeting
        greeting = nil
        greet(hello[2], hello[3], hello[4])
    end
    if #heard > 0 then
        local now = heard
        heard, places = {}, {}
        for _, message in now do
            hear(message)
        end
    end
    if run ~= nil and Game.now - seen_at > GONE then
        gone()
    end
end)
Events.on("unload", function()
    Coop.leave()
end)

return Coop
end

parts["core/wheels"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local StandIn = require("@/core/joined_quests")("core/stand_in")

local function turn(from: number, to: number): number
    return math.atan2(math.sin(to - from), math.cos(to - from))
end

-- The driver of a copy really drives it, to where it is about to be: without this the wheels stay turned and the tires screech.
-- It steps on the gas and the brakes with them. After VISE's own notes on driving. Not for a boat or a train.
local STEERS_EVERY, STEERS_FAR, STEERS_LEAST, STANDS = 0.3, 5.0, 40.0, 0.5 -- seconds, seconds ahead, metres ahead, metres a second
local SLOWS = -1.5 -- metres a second, each second: only from there on they brake
local DRIVE_TO, HOLD = "TASK::TASK_VEHICLE_DRIVE_STRAIGHT_TO_POINT", "TASK::TASK_VEHICLE_TEMP_ACTION"
local BRAKES, BRAKES_MS = 27, 1500
local FULL = "VEHICLE::_SET_MIN_PETROL_LEVEL_FRACTION"
local on_road: { [string]: boolean } = {}
-- A car here goes no faster than its own top speed, whatever it is pushed with. Theirs can be faster, tuned or with a trainer: then
-- the copy fell 20 to 40 m behind and was put in its place, again and again.
local LIMIT, TOP, USUAL = "ENTITY::SET_ENTITY_MAX_SPEED", "VEHICLE::_OVERRIDE_VEHICLE_MAX_SPEED", "VEHICLE::GET_VEHICLE_ESTIMATED_MAX_SPEED"
local NEAR_TOP, MORE, FAST_MOST = 0.85, 1.3, 220.0 -- of its top speed; of theirs; metres a second
local function let_it(w: any, vehicle: string, speed: number)
    if w.top == nil then
        local usual = if Host.has_native(USUAL) then Game.call(USUAL, "h->f32", vehicle) else nil
        w.top = if type(usual) == "number" and usual > 5 then usual * NEAR_TOP else 30.0
    end
    if speed <= w.top or w.top >= FAST_MOST then
        return
    end
    local most = math.min(speed * MORE, FAST_MOST)
    Host.step(string.format("step: a friend's car may go %.0f m/s, they drive %.0f, its own top is about %.0f", most, speed, w.top / NEAR_TOP))
    w.top = if most >= FAST_MOST then FAST_MOST else most * NEAR_TOP
    for _, native in { LIMIT, TOP } do
        if Host.has_native(native) then
            Game.call(native, "h,f32->", vehicle, most)
        end
    end
end
StandIn.wheels = true -- the player's setting
StandIn.steer = function(of: any, ped: string?, vehicle: string, to: any)
    local w = of.wheel
    if not StandIn.wheels or ped == nil or w ~= nil and Game.now < w.next or not Game.exists(ped) then
        return
    end
    local model = tostring(of.model)
    if on_road[model] == nil then
        on_road[model] = Host.has_native(DRIVE_TO) and Host.has_native(HOLD) and Game.call("VEHICLE::IS_THIS_MODEL_A_BOAT", "u64->b", model) ~= true and Game.call("VEHICLE::IS_THIS_MODEL_A_TRAIN", "u64->b", model) ~= true
    end
    if not on_road[model] or Game.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", vehicle, -1) ~= ped then
        return
    end
    if w == nil then
        Host.step("step: a driver steers " .. model)
        w = { h = to.h, at = Game.now - STEERS_EVERY }
        of.wheel = w
        if Host.has_native(FULL) then -- how much gas there is, their own game knows; here it ran dry and the engine went off
            Game.call(FULL, "h,f32->", vehicle, 1.0)
        end
    end
    local speed = math.sqrt(to.vx * to.vx + to.vy * to.vy)
    let_it(w, vehicle, speed)
    local turning = turn(0, to.h - w.h) / math.max(Game.now - w.at, STEERS_EVERY) -- radians a second
    local gains = (speed - (w.v or speed)) / math.max(Game.now - w.at, STEERS_EVERY)
    w.h, w.v, w.at, w.next = to.h, speed, Game.now, Game.now + STEERS_EVERY
    if speed < STANDS then
        Game.call(HOLD, "h,h,i32,i32->", ped, vehicle, BRAKES, BRAKES_MS)
        return
    end
    local x, y, z = Game.position(vehicle)
    if x == nil then
        return
    end
    local fx, fy = -math.sin(to.h), math.cos(to.h)
    local dx, dy, pace = to.vx / speed, to.vy / speed, speed
    if dx * fx + dy * fy < 0 then -- backwards: the wheels stay straight, or the driver would want to turn round
        dx, dy, pace = fx, fy, 1.0
    else -- where the bend leads in a second
        local bend = math.clamp(turning * 0.5, -0.7, 0.7)
        local c, s = math.cos(bend), math.sin(bend)
        dx, dy = dx * c - dy * s, dx * s + dy * c
        pace += if gains < SLOWS then math.max(gains * 3, -speed / 2) else math.clamp(gains * 3, 2, 20)
    end
    local far = math.max(speed * STEERS_FAR, STEERS_LEAST) -- it brakes for the place it is sent to, so that is never close
    Game.call(DRIVE_TO, "h,h,v3,f32,f32,u32,b->", ped, vehicle, x + dx * far, y + dy * far, z, pace, 2.0, 0, false)
end

-- For the log: why a friend's car had to be put in its place. Slow here while they are fast: something here stands in its way.
StandIn.leapt = function(vehicle: string, off: number, dz: number, speed: number)
    local vx, vy = Game.call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", vehicle, -1)
    local here = if type(vx) == "number" and type(vy) == "number" then math.sqrt(vx * vx + vy * vy) else -1
    Host.log(string.format("coop: a friend's car is put in its place, %.1f m off, %.1f m in height, they drive %.0f m/s, here %.0f", off, dz, speed, here))
end

-- Into a bend it is given the speed to turn, as a real one has. To set it to its heading again and again, as we did, pulled the
-- tires sideways each time, and they screeched in every bend. True: that is enough, and it need not be set.
local TURNS, LEVELS, TURNS_MOST, FAR_ROUND = 6.0, 4.0, 3.0, 0.2 -- of what is missing, each second; radians a second; radians
local round: { [string]: { h: number, at: number, rate: number } } = {}
local next_tidy = 0.0
StandIn.bends = function(vehicle: string, to: any, turned: number, pitch: any, roll: any): boolean
    if not StandIn.wheels or type(pitch) ~= "number" or math.abs(turned) > FAR_ROUND then
        round[vehicle] = nil
        return false
    end
    if Game.now >= next_tidy then
        next_tidy = Game.now + 5
        for one, r in round do
            if Game.now - r.at > 5 then
                round[one] = nil
            end
        end
    end
    local rate = to.bend
    if rate == nil then -- traffic: from one word to the next
        local r = round[vehicle]
        if r == nil then
            r = { h = to.h, at = Game.now, rate = 0.0 }
            round[vehicle] = r
        elseif r.h ~= to.h then
            r.rate = turn(r.h, to.h) / math.max(Game.now - r.at, 0.05)
            r.h, r.at = to.h, Game.now
        elseif Game.now - r.at > 0.4 then -- it goes straight on
            r.rate = 0.0
        end
        rate = math.clamp(r.rate, -1.5, 1.5)
    end
    local up = math.clamp(rate + turned * TURNS, -TURNS_MOST, TURNS_MOST)
    local nose, side = turn(pitch, to.pitch or 0) * LEVELS, turn(roll or 0, to.roll or 0) * LEVELS
    local c, s = math.cos(to.h), math.sin(to.h)
    Game.call("ENTITY::SET_ENTITY_ANGULAR_VELOCITY", "h,v3->", vehicle, c * nose - s * side, s * nose + c * side, up)
    return true
end

return StandIn
end

parts["core/night_lights"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Headlights of the vehicles that stand in for the host's traffic and for what friends drive. The game switches them on by itself
-- only once such a vehicle is close, so from afar the road looked empty at night. Whatever somebody drives gets them at dusk.

local City = require("@/core/shared_city")("core/shared_city")
local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Looks = require("@/core/joined")("core/car_looks")
local StandIn = require("@/core/joined_quests")("core/stand_in")

local SET, GET = "VEHICLE::SET_VEHICLE_LIGHTS", "VEHICLE::_GET_LIGHTS_STATE"
local HEADLIGHTS = 0xC6A2C4F2
local OFF, ON = 1, 2 -- the only two the game takes
local DUSK, DAWN = 19, 7 -- hours
local AT_ONCE = 6 -- vehicles a frame
local AGAIN, LOG_EVERY = 3.0, 60.0 -- seconds

local Lights = { on = true } -- each player's own setting
local set: { [string]: { next: number, on: boolean } } = {}
local dark, next_hour, next_log = false, 0.0, 0.0
local count = { on = 0, off = 0, far = 0.0 } -- which had them on already when we came to look, and how far off the dark ones were

local function look_after(vehicle: string)
    local one = set[vehicle]
    if one ~= nil and one.on == dark and Game.now < one.next or one == nil and not dark then
        return false
    end
    one = one or { next = 0.0, on = false }
    set[vehicle] = one
    one.next = Game.now + AGAIN
    local is_on = Host.has_native(GET) and Game.call(GET, "h,u32->b", vehicle, HEADLIGHTS) == true
    if dark and is_on then
        count.on += 1
    elseif dark then
        count.off += 1
        local x, y, z = Game.position(vehicle)
        local px, py, pz = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        count.far = if x ~= nil and px ~= nil then math.max(count.far, Game.distance(x, y, z, px, py, pz)) else count.far
    end
    if dark then -- also when it says they are on: it said so of trucks that had none
        if Looks.whole(vehicle) then
            Game.call(SET, "h,i32->", vehicle, ON)
        end
    elseif one.on then
        Game.call(SET, "h,i32->", vehicle, OFF)
        set[vehicle] = nil
        return true
    end
    one.on = dark
    return true
end

local function forget()
    table.clear(set)
end

Events.on("tick", function()
    if not Coop.is_on() or not Host.has_native(SET) then
        return
    end
    if Game.now >= next_hour then
        next_hour = Game.now + 1
        local hour = Game.call("CLOCK::GET_CLOCK_HOURS", "->i32")
        dark = Lights.on and type(hour) == "number" and (hour >= DUSK or hour < DAWN)
        for vehicle in set do
            if not Game.exists(vehicle) then
                set[vehicle] = nil
            end
        end
    end
    local done = 0
    for _, copy in City.copies do
        if done >= AT_ONCE then
            break
        elseif copy.vehicle ~= nil and (copy.driver ~= nil or string.find(copy.what, ",[tf]%d+$") ~= nil) and Game.exists(copy.vehicle) and look_after(copy.vehicle) then
            done += 1
        end
    end
    for _, body in StandIn.list do
        local ride = body.ride
        if ride ~= nil and ride.ready and ride.vehicle ~= nil and Game.exists(ride.vehicle) then
            look_after(ride.vehicle)
        end
    end
    if Game.now >= next_log then
        next_log = Game.now + LOG_EVERY
        if count.on + count.off > 0 then
            Host.log(string.format("lights: %d looks found them on, %d off, up to %.0f m away", count.on, count.off, count.far))
        end
        count.on, count.off, count.far = 0, 0, 0.0
    end
end)
Coop.on("bodies", function(options: any)
    if type(options.lights) == "boolean" then
        Lights.on = options.lights
        next_hour = 0.0
    end
end)
Coop.on("over", forget)
Events.on("unload", forget)
return Lights
end

parts["core/tally"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Who has killed how many in a co-op game, and with how many headshots. The host counts, for everybody, so that all of them read
-- the same: "ttally <slot>=<kills>=<headshots>=<assists> ..." to everybody when something has changed. Whoever has the most at the end is
-- the MVP, and headshots decide between two with as many.

local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")

local TELLS_EVERY = 0.3 -- seconds
local LAST_SLOT = 3
local HELPED_FOR = 30.0 -- seconds: who hurt it longer ago than that has not helped

type Row = { slot: number, name: string, kills: number, heads: number, helps: number, you: boolean }

local Tally = { on = true, bites = false, helps = true } -- each player's own setting; you are all zombies, so it is bites that count
local kills: { [number]: number }, heads: { [number]: number }, names: { [number]: string } = {}, {}, {}
local helps: { [number]: number } = {} -- assists
local hurt_by: { [any]: { [number]: number } } = setmetatable({}, { __mode = "k" }) :: any -- by zombie and slot: when
local Hits = require("@/core/joined_screens")("core/hits")
local dirty, next_tell = false, 0.0
local rows: { Row } = {}

local function more_first(a: Row, b: Row): boolean
    if a.kills ~= b.kills then
        return a.kills > b.kills
    elseif a.heads ~= b.heads then
        return a.heads > b.heads
    elseif a.helps ~= b.helps then
        return a.helps > b.helps
    end
    return a.slot < b.slot
end

local function sort_out()
    table.clear(rows)
    for slot = 0, LAST_SLOT do
        local friend = Coop.friends[slot]
        if friend ~= nil then
            names[slot] = friend.name
        end
        local you = Coop.is_on() and slot == Coop.slot
        if you or friend ~= nil or (kills[slot] or 0) > 0 then
            table.insert(rows, { slot = slot, name = if you then "You" else names[slot] or "A friend", kills = kills[slot] or 0, heads = heads[slot] or 0, helps = helps[slot] or 0, you = you })
        end
    end
    table.sort(rows, more_first)
end

-- The one with the most first. Empty when you play alone, or with this switched off.
function Tally.rows(): { Row }
    return if Tally.on and #rows > 1 then rows else {}
end

-- Yours, as everybody reads it, or nothing when nobody counts.
function Tally.yours(): number?
    return if Coop.is_on() and #rows > 1 then kills[Coop.slot] or 0 else nil
end

-- Who is the best, or several that are just as good. Nothing when nobody has killed any.
function Tally.best(): string?
    local best = Tally.rows()[1]
    if best == nil or best.kills == 0 then
        return nil
    end
    local who = {}
    for _, row in rows do
        if row.kills == best.kills and row.heads == best.heads then
            table.insert(who, row.name)
        end
    end
    return table.concat(who, " and ")
end

local function tell()
    dirty = false
    local words = {}
    for slot = 0, LAST_SLOT do
        if kills[slot] ~= nil or helps[slot] ~= nil then
            kills[slot] = kills[slot] or 0
            table.insert(words, string.format("%d=%d=%d=%d", slot, kills[slot], heads[slot] or 0, helps[slot] or 0))
        end
    end
    Coop.tell(nil, (if Tally.bites then "ttally bites " else "ttally ") .. table.concat(words, " "))
end

-- Everybody else who has hurt it lately has helped.
local function assist(z: any, killer: number)
    local who = hurt_by[z] or {}
    hurt_by[z] = nil
    if Tally.helps and killer ~= Coop.slot and Hits.lately(z, HELPED_FOR) then
        who[Coop.slot] = Game.now
    end
    for slot, at in who do
        if Tally.helps and slot ~= killer and Game.now - at <= HELPED_FOR and (slot == Coop.slot or Coop.friends[slot] ~= nil) then
            helps[slot] = (helps[slot] or 0) + 1
        end
    end
end
Events.on("friend_hurt", function(z: any, slot: number)
    hurt_by[z] = hurt_by[z] or {}
    hurt_by[z][slot] = Game.now
end)

local function count(slot: number, kill: any)
    kills[slot] = (kills[slot] or 0) + 1
    heads[slot] = (heads[slot] or 0) + if kill.headshot then 1 else 0
    if kill.by ~= nil then
        assist(kill.by, slot)
    end
    dirty = true
    sort_out()
end

local function hosts(): boolean
    return Coop.state == "hosting" and next(Coop.friends) ~= nil
end
local gone: { [string]: { number } } = {} -- of those whose place somebody else has now
local function from_nought()
    table.clear(gone)
    table.clear(kills)
    table.clear(heads)
    table.clear(helps)
    Tally.bites = hosts() and require("@/core/joined_missions")("core/horde").begun()
    if hosts() then
        dirty = true
    end
    sort_out()
end

Events.on("bites_begin", function()
    if hosts() then
        from_nought()
    end
end)
Events.on("team_bit", function(slot: number)
    if hosts() and Tally.bites then
        count(if slot == 0 then Coop.slot else slot, {})
    end
end)
Events.on("killed", function(z, kill)
    if hosts() and not Tally.bites then
        count(Coop.slot, { headshot = kill.headshot, by = z })
    end
end)
Events.on("team_killed", function(z, kill, slot: number)
    if hosts() and not Tally.bites then
        count(slot, { headshot = kill.headshot, by = z })
    end
end)
Events.on("starting", function()
    if Coop.state ~= "guest" then -- a guest's numbers start over when the host's do
        from_nought()
    end
end)
Events.on("result", function() -- the last ones before the end is told
    if hosts() then
        tell()
        for _, row in rows do
            Host.log(string.format("tally: slot %d has %d kills, %d headshots, %d assists", row.slot, row.kills, row.heads, row.helps))
        end
    end
end)
Events.on("tick", function()
    if dirty and hosts() and Game.now >= next_tell then
        next_tell = Game.now + TELLS_EVERY
        tell()
    end
end)

Coop.on("event", function(slot: number, text: string)
    if slot ~= 0 or Coop.state ~= "guest" or string.sub(text, 1, 6) ~= "ttally" then
        return
    end
    table.clear(kills)
    table.clear(heads)
    table.clear(helps)
    Tally.bites = string.sub(text, 1, 12) == "ttally bites"
    for its, k, h, a in string.gmatch(text, "(%d)=(%d+)=(%d+)=?(%d*)") do
        local n = tonumber(its) :: number
        if n <= LAST_SLOT and #k < 7 and #h < 7 and #a < 7 then
            kills[n], heads[n], helps[n] = tonumber(k) :: number, tonumber(h) :: number, tonumber(a) or 0
        end
    end
    sort_out()
end)
-- Whoever comes back can get another place. Their kills go with them.
local function follow()
    for old = 1, LAST_SLOT do
        for slot, friend in Coop.friends do
            if Coop.friends[old] == nil and names[old] == friend.name and kills[old] ~= nil then
                kills[slot], heads[slot] = (kills[slot] or 0) + kills[old], (heads[slot] or 0) + (heads[old] or 0)
                helps[slot] = (helps[slot] or 0) + (helps[old] or 0)
                kills[old], heads[old], helps[old], names[old] = nil, nil, nil, nil
            end
        end
    end
end
Coop.on("joined", function(slot: number, name: string)
    local was = names[slot]
    if Coop.state == "hosting" and was ~= name then
        if was ~= nil and kills[slot] ~= nil then -- somebody else had that place
            gone[was] = { kills[slot], heads[slot] or 0, helps[slot] or 0 }
        end
        local had = gone[name] or {}
        kills[slot], heads[slot], helps[slot], names[slot], gone[name] = had[1], had[2], had[3], name, nil
        follow()
    elseif was ~= name then
        kills[slot], heads[slot], helps[slot] = nil, nil, nil
    end
    dirty = Coop.state == "hosting"
    sort_out()
end)
Coop.on("left", function()
    if Coop.state == "hosting" then
        follow()
        dirty = true
    end
    sort_out()
end)
Coop.on("ready", function()
    table.clear(names)
    from_nought()
end)
Coop.on("bodies", function(options: any)
    if type(options.tally) == "boolean" then
        Tally.on = options.tally
    end
    if type(options.assists) == "boolean" then
        Tally.helps = options.assists
    end
end)

return Tally
end

parts["core/blasts"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Explosions near a player of a co-op game, seen and heard by the others, without harm there: what one does to the zombies is told
-- by the game in which it happened. An event to everybody: "boom <kind> <x> <y> <z>" in centimetres.
--
-- The game only answers whether there is one within so many metres. So the space around you is halved again and again until the
-- place is known to about two metres.

local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Spots = require("@/core/joined_2")("core/spots")

local LOOKS_EVERY = 0.1
local AROUND, FINE = 64.0, 2.1 -- metres: half the side of the space that is searched, and of the last piece of it
local MOST = 4 -- at once
local ASKS = 160 -- questions to the game in one look
local SAME, SAME_FOR = 7.0, 2.5 -- metres and seconds within which it is the same one
local SMOKE, LAST_KIND = 13, 80 -- smoke is made by our own fog, and hurts nobody
local HEARD = 250.0 -- metres
local SHAKES = 0.6

local OFF_MOST, ASIDE = 5.0, 2.0 -- metres
local OVER_GROUND = 0.15

local Blasts = { on = true }
Blasts.told, Blasts.shown = 0, 0

local known: { { x: number, y: number, z: number, at: number } } = {}
local next_look = 0.0
local asks = 0

local function is_there(kind: number, x: number, y: number, z: number, radius: number): boolean
    asks += 1
    return Game.call("FIRE::IS_EXPLOSION_IN_SPHERE", "i32,v3,f32->b", kind, x, y, z, radius) == true
end

local function is_known(x: number, y: number, z: number): boolean
    for i = #known, 1, -1 do
        local one = known[i]
        if Game.now - one.at > SAME_FOR then
            table.remove(known, i)
        elseif Game.distance(x, y, z, one.x, one.y, one.z) < SAME then
            return true
        end
    end
    return false
end
local function remember(x: number, y: number, z: number)
    table.insert(known, { x = x, y = y, z = z, at = Game.now })
end

-- One is about to be made here that everybody has or hears of in another way.
function Blasts.expect(x: number, y: number, z: number)
    remember(x, y, z);
    (known[#known] :: any).theirs = true
end

-- Whether a friend's explosion that is only shown here is about there: then nobody is torn by it.
function Game.only_shown(x: number, y: number, z: number): boolean
    for _, one in known do
        if (one :: any).theirs and Game.now - one.at < SAME_FOR and Game.distance(x, y, z, one.x, one.y, one.z) < SAME * 2 then
            return true
        end
    end
    return false
end

-- Halves a piece of space that has one in it.
local function search(x: number, y: number, z: number, half: number, found: { { number } })
    if half <= FINE then
        for _, one in found do
            if Game.distance(x, y, z, one[1], one[2], one[3]) < SAME then
                return
            end
        end
        table.insert(found, { x, y, z })
        return
    end
    local h = half / 2
    for i = 0, 7 do
        if #found >= MOST or asks >= ASKS then
            return
        end
        local px, py, pz = x + (if i % 2 == 0 then -h else h), y + (if i // 2 % 2 == 0 then -h else h), z + (if i // 4 == 0 then -h else h)
        if is_there(-1, px, py, pz, h * 1.75) then
            search(px, py, pz, h, found)
        end
    end
end

-- How far the closest one is from a point, by halving again.
local function how_far(x: number, y: number, z: number, most: number): number?
    if not is_there(-1, x, y, z, most) then
        return nil
    end
    local least = 0.0
    for _ = 1, 7 do
        local half = (least + most) / 2
        if is_there(-1, x, y, z, half) then
            most = half
        else
            least = half
        end
    end
    return (least + most) / 2
end

-- Two metres are too rough: the place was mostly named too low, so that friends had the fireball under the ground and only heard
-- it. From how far it is from four points follows where it is. With several close together that doesn't add up, and it stays as is.
local function pin(x: number, y: number, z: number): (number, number, number)
    local far = how_far(x, y, z, OFF_MOST)
    local dx, dy, dz = how_far(x + ASIDE, y, z, OFF_MOST + ASIDE), how_far(x, y + ASIDE, z, OFF_MOST + ASIDE), how_far(x, y, z + ASIDE, OFF_MOST + ASIDE)
    if far == nil or dx == nil or dy == nil or dz == nil then
        return x, y, z
    end
    local function along(d: number): number
        return (far * far - d * d + ASIDE * ASIDE) / (2 * ASIDE)
    end
    local px, py, pz = along(dx), along(dy), along(dz)
    if math.abs(math.sqrt(px * px + py * py + pz * pz) - far) > 0.6 then
        return x, y, z
    end
    return x + px, y + py, z + pz
end

local function kind_at(x: number, y: number, z: number): number?
    if is_there(SMOKE, x, y, z, SAME) then
        return nil
    end
    for kind = 0, LAST_KIND do
        if kind ~= SMOKE and is_there(kind, x, y, z, SAME) then
            return kind
        end
    end
    return nil
end

local function whole(value: number): number
    return math.floor(value * 100 + 0.5)
end

local function look()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y, z = nil, 0.0, 0.0
    if Game.exists(player) then
        x, y, z = Game.position(player)
    end
    asks = 0
    if x == nil or not is_there(-1, x, y, z, AROUND) then
        return
    end
    local found: { { number } } = {}
    search(x, y, z, AROUND, found)
    for _, one in found do
        if not is_known(one[1], one[2], one[3]) then
            remember(one[1], one[2], one[3])
            local kind = kind_at(one[1], one[2], one[3])
            if kind ~= nil then
                one[1], one[2], one[3] = pin(one[1], one[2], one[3])
                Blasts.told += 1
                Host.step(string.format("step: an explosion of kind %d, %.0f m from you, is told", kind, Game.distance(x, y, z, one[1], one[2], one[3])))
                Coop.tell(nil, string.format("boom %d %d %d %d", kind, whole(one[1]), whole(one[2]), whole(one[3])))
            end
        end
    end
end

Coop.on("event", function(slot: number, text: string)
    local kind, cx, cy, cz = string.match(text, "^boom (%d+) (%-?%d+) (%-?%d+) (%-?%d+)$")
    if kind == nil or not Blasts.on then
        return
    end
    local x, y, z = tonumber(cx) :: number / 100, tonumber(cy) :: number / 100, tonumber(cz) :: number / 100
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local px, py, pz = nil, 0.0, 0.0
    if Game.exists(player) then
        px, py, pz = Game.position(player)
    end
    if px == nil or Game.distance(x, y, z, px, py, pz) > HEARD or tonumber(kind) :: number > LAST_KIND or is_known(x, y, z) then
        return
    end
    remember(x, y, z);
    (known[#known] :: any).theirs = true
    Blasts.shown += 1
    local ground = Spots.under(x, y, z + 1.2)
    if ground ~= nil and z < ground + OVER_GROUND then
        z = ground + OVER_GROUND
    end
    Host.step("step: an explosion of slot " .. slot .. "'s, kind " .. kind)
    Game.call("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", x, y, z, tonumber(kind), 0.0, true, false, SHAKES)
    Events.fire("friend_blast", x, y, z, tonumber(kind))
end)
Coop.on("bodies", function(options: any)
    if type(options.blasts) == "boolean" then
        Blasts.on = options.blasts
    end
end)
Events.on("tick", function()
    if Blasts.on and Coop.is_on() and next(Coop.friends) ~= nil and Game.now >= next_look then
        next_look = Game.now + LOOKS_EVERY
        look()
    end
end)

return Blasts
end

parts["core/down"] = function()
return require("@/core/shared_city")("core/down")
end

parts["addons/coop"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: what changes when the co-op mod, gtomod_multi, is there. Its pages come under Play, Co-op, and its friends into your world.

local Coop = require("@/core/joined_extras_2")("core/coop")
local Host = require("@/host")
local Menu = require("@/core/joined_screens")("ui/menu")
local Notices = require("@/core/joined_base")("ui/notices")
local Pages = require("@/core/joined_base")("ui/pages")
local Settings = require("@/core/joined_base")("core/settings") :: any
require("@/core/shared_city")("core/shared_city")
require("@/core/joined_extras")("core/same_sky")
local StandIn = require("@/core/joined_quests")("core/stand_in")
require("@/core/joined_extras_2")("core/down")
require("@/core/joined_extras_2")("core/blasts")
require("@/core/joined_screens")("core/clothes")
require("@/core/joined")("core/whole_cars")
require("@/core/joined")("core/same_end")
require("@/core/joined_rare")("core/team")
require("@/core/joined_extras_2")("core/friendly")
require("@/core/shared_city")("core/roles")
require("@/core/shared_city")("core/same_damage")
require("@/core/shared_city")("core/pace")
require("@/core/shared_city")("core/calls")
require("@/core/shared_city")("core/paused")
require("@/core/joined_extras_2")("core/tally")
require("@/core/joined_extras_2")("core/wheels")
require("@/core/joined_rare")("core/trailers")
require("@/core/joined_extras_2")("core/night_lights")
require("@/core/joined_missions")("core/close_look")
require("@/core/joined_missions")("core/horde")
require("@/core/zombies").part("core/turned")
require("@/core/zombies").part("core/door")
require("@/core/joined_missions")("core/bots")
require("@/core/joined_extras")("core/same_things")
local Version = require("@/version")

local KINDS: { [string]: boolean } = { info = true, action = true, choice = true, number = true, switch = true }

local function there(): boolean
    return Coop.here
end
Pages.is_guest = function(): boolean
    return not Coop.leads()
end

-- One of its settings. It says what it is, and we call it when something is done with it.
local function offer(spec: any)
    local key = spec.key
    if not KINDS[spec.kind] or string.sub(key, 1, 5) ~= "coop_" then
        return
    end
    local function look(): any
        return Coop.looks[key] or spec
    end
    if Settings.item(key) == nil then
        local item = table.clone(spec)
        item.label = function(): string
            return look().label
        end
        item.text = function(): string
            return look().text or ""
        end
        item.shown = function(): boolean
            return Coop.here and look().shown ~= false
        end
        item.run = function()
            Coop.ask("press", key)
        end
        Settings[spec.kind](item)
        Settings.on_change(key, function(value: any)
            Coop.ask("set", key, value)
        end)
        Pages.add(Settings.item(key), there)
        Menu.add(Settings.item(key))
    end
    if spec.default ~= nil then
        Coop.ask("set", key, Settings.values[key])
    end
end

Coop.on("pages", function(list: { any }, last: boolean)
    for _, spec in list do
        offer(spec)
    end
    if last then
        Host.log("coop: its settings are under Play, Co-op")
        Notices.say("Co-op is here: END, Play, Co-op")
    end
end)
Coop.on("wrong", function(version: string)
    Notices.warn(string.format("Co-op is off: it is version %s, this is %d%s. Install both from one download", version, Version.number, Version.letter))
end)
Coop.on("bodies", function(options: any)
    for key, value in options do
        if type(value) == type((StandIn :: any)[key]) then
            (StandIn :: any)[key] = value
        end
    end
end)
Coop.on("say", function(text: string)
    Notices.say(text)
end)
Coop.on("warn", function(text: string)
    Notices.warn(text)
end)
Coop.on("go", function()
    local why = StandIn.go_to()
    if why ~= nil then
        Notices.warn(why)
    end
end)

return true
end

parts["core/friendly"] = function()
return require("@/core/shared_city")("core/friendly")
end

parts["core/power"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- One switch for the whole mod, first under Options and first on our page in the VISE Menu. Switched off, whatever is going on
-- ends as if you ended it yourself, a quest brings you back to your story first, and then every part gives back what it holds,
-- as it does when VISE takes the mod out. After that nothing of ours runs but the two menus that switch it on again.
--
-- A part needs nothing extra for this: what it does on "unload" is all it takes. It has to be able to go on after that.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Stage = require("@/core/joined_base")("ui/stage")
local Travel = require("@/core/joined_2")("core/travel")
local UseKey = require("@/core/joined_2")("core/use_key")
local Zombies = require("@/core/zombies")

local has_quests, Detour = pcall(function(): any
    return require("@/core/joined_quests")("addons/detour") -- without the quests the switch still works
end)

local QUIET = 1.5 -- seconds without anything going on before it is all given back: what was asked for may still come
local QUIET_MOST = 8.0 -- and no longer than this
local HOME_MOST = 90.0 -- seconds that a quest may take to bring you back
local ASK_AGAIN = 3.0 -- seconds
local A_FRAME = 6 -- parts that give back what they hold, a frame
local TELLS_AFTER = 3.0 -- seconds in the city

local Power = {}

-- "on", "ending" (what was going on comes to its end), "clearing" or "off"
local stage = if Settings.picked("mod_on") == false then "off" else "on"
local since, quiet, ask_at = 0.0, 0.0, 0.0
local at = 0
local tells = if stage == "off" and Settings.values.show_loaded then TELLS_AFTER else 0.0
Stage.off = stage == "off"

-- What the player wants, also while it is still on its way.
function Power.wanted(): boolean
    return Settings.picked("mod_on") ~= false
end

-- Whether the rest of the mod runs.
function Power.runs(): boolean
    return stage == "on" or stage == "ending"
end

function Power.stage(): string
    return stage
end

local function go(to: string)
    stage = to
    since, quiet, ask_at, at = 0.0, 0.0, 0.0, 0
    Host.log("switch: " .. to)
end

-- True when everything has come to its end.
local function has_ended(step: number): boolean
    since += step
    local trip = if has_quests then Detour.phase() else "off"
    if trip ~= "off" and since < HOME_MOST then
        if since >= ask_at then
            ask_at = since + ASK_AGAIN
            local home = Settings.item("detour_home")
            if home ~= nil and home.run ~= nil and trip ~= "back" and trip ~= "settling" and trip ~= "comparing" then
                home.run()
            end
        end
        quiet = 0
        return false
    end
    if Outbreak.phase ~= "off" then
        Outbreak.finish("Switching off", true)
        quiet = 0
        return false
    end
    quiet += step
    return quiet >= QUIET and (quiet >= QUIET_MOST or not (Zombies.is_ending() or Travel.busy() or Host.something_comes()))
end

-- True when every part has given back what it holds. A few in each frame, so that VISE never finds it too much.
local function has_cleared(): boolean
    if at == 0 then
        at = 1
        Zombies.clear(true)
        return false
    end
    local from = at
    at += A_FRAME -- before it runs: one that breaks is not run again
    if Events.fire_some("unload", from, A_FRAME) then
        return false
    end
    Host.say_goodbye()
    Host.hush()
    return true
end

-- Every frame. True when the rest of the mod is to run in it.
function Power.tick(step: number): boolean
    local wanted = Power.wanted()
    if stage == "on" then
        if not wanted then
            go("ending")
            if Shop.is_open() then
                Shop.close()
            end
        end
        return true
    elseif stage == "ending" then
        if wanted then
            go("on")
        elseif has_ended(step) then
            go("clearing")
            Stage.off = true
        end
        return Power.runs()
    elseif stage == "clearing" then
        if has_cleared() then
            go("off")
            tells = 0
            Notices.clear()
            Notices.say("Grand Theft Oxygen is off")
        end
        return false
    end
    if wanted then
        go("on")
        Stage.off = false
        Notices.say("Grand Theft Oxygen is on")
        return true
    end
    -- Switched off in an earlier game: said once, because nothing else shows that the mod is there.
    if tells > 0 and not Game.screen_hidden() and Game.exists(Game.call("PLAYER::PLAYER_PED_ID", "->h")) then
        tells -= step
        if tells <= 0 then
            local key = if UseKey.on_pad() then "LB + D-pad down" else Settings.values.panel_key
            Notices.say("Grand Theft Oxygen is off. Switch it on " .. (if key ~= nil then "with " .. key else "in the VISE Menu"))
        end
    end
    return false
end

return Power
end

return function(name: string): any
    local part = made[name]
    if part == nil then
        part = parts[name]()
        made[name] = part
        parts[name] = nil -- it ran, so what only that needed can go
    end
    return part
end
