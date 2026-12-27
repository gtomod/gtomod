-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The special powers, the twists and what some colors do, in one file, because VISE takes 256 files at most.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["colors/hothead"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Red: every hit from you makes it faster, up to a point.

local Zombies = require("@/core/zombies")

local FASTER = 1.18 -- a hit
local FASTEST = 2.0

local Trick = {}

function Trick.hit(z: Zombies.Zombie)
    local traits = table.clone(z.traits :: Zombies.Traits)
    traits.speed = math.min(traits.speed * FASTER, FASTEST)
    Zombies.set_traits(z, traits)
end

return Trick
end

parts["colors/jackpot"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Gold: runs away from you and bites nobody.

local Zombies = require("@/core/zombies")

local Trick = {}

function Trick.start(z: Zombies.Zombie)
    z.flees = true
end

return Trick
end

parts["colors/sleeper"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Gray: nothing gives it away until it is close to you or to the one it is after. Then it goes for them.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Zombies = require("@/core/zombies")

local WAKES = 5.0 -- metres
local RUSH = 1.9 -- times as fast from then on

local Trick = {}

function Trick.start(z: Zombies.Zombie)
    z.hidden = true
    Events.fire("hides", z)
end

local function wake(z: Zombies.Zombie)
    z.hidden = false
    local traits = table.clone(z.traits :: Zombies.Traits)
    traits.speed *= RUSH
    Zombies.set_traits(z, traits)
    Events.fire("shows", z)
end

local function near(ped: string?, x: number, y: number, z: number): boolean
    if ped == nil or not Game.exists(ped) then
        return false
    end
    local px, py, pz = Game.position(ped)
    return px ~= nil and Game.distance(x, y, z, px, py, pz) < WAKES
end

function Trick.frame(z: Zombies.Zombie)
    if not z.hidden then
        return
    end
    local x, y, height = Game.position(z.ped)
    if x ~= nil and (near(Game.call("PLAYER::PLAYER_PED_ID", "->h"), x, y, height) or near(z.target, x, y, height)) then
        wake(z)
    end
end

Trick.hit = function(z: Zombies.Zombie)
    if z.hidden then
        wake(z)
    end
end

return Trick
end

parts["mutators/big_heads"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Zombies with a head too big for them.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Zombies = require("@/core/zombies")

local SIZE = 2.1
local EVERY = 0.4 -- seconds
local LASTS_MS = 1200 -- a little longer, so that it never flickers and is gone soon after
local ENOUGH = 20 -- tries without a single one that works

local on = false
local next_real = 0.0
local next_at = 0.0
local failed = 0

-- Photo mode stops our clock, but not the one that lets a head shrink back.
Events.on("frozen", function(seconds)
    if on and seconds >= next_real then
        next_real = seconds + EVERY
        for _, z in Zombies.everyone() do
            if Game.exists(z.ped) then
                Host.swell_head(z.ped, SIZE, LASTS_MS)
            end
        end
    end
end)

return {
    start = function()
        on, next_at, next_real, failed = true, 0.0, 0.0, 0
    end,
    stop = function()
        on = false
    end,
    tick = function()
        if Game.now < next_at or failed > ENOUGH then
            return
        end
        next_at = Game.now + EVERY
        for _, z in Zombies.everyone() do
            if Game.exists(z.ped) then
                local done, problem = Host.swell_head(z.ped, if Grab.in_your_eyes(z.ped) then 1 else SIZE, LASTS_MS)
                if done then
                    failed = -math.huge
                else
                    failed += 1
                    if failed > ENOUGH then
                        Host.problem("big heads do not work here: " .. tostring(problem))
                        Notices.say("Big heads do not work with this VISE")
                        return
                    end
                end
            end
        end
    end,
}
end

parts["mutators/moon_gravity"] = function()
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
end

parts["mutators/night_shift"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Night for as long as the mode lasts. Your own time of day comes back afterwards.

local Game = require("@/core/game")

local DARK_FROM, DARK_TO = 22, 4 -- hours
local EVERY = 5.0

local next_at = 0.0
local before: { hour: number, minute: number }? = nil

local function set(hour: number, minute: number)
    Game.call("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", hour, minute, 0, false)
end

return {
    start = function()
        next_at, before = 0.0, nil
    end,
    tick = function()
        if Game.now < next_at then
            return
        end
        next_at = Game.now + EVERY
        local hour = Game.call("CLOCK::GET_CLOCK_HOURS", "->i32")
        if type(hour) == "number" and hour < DARK_FROM and hour >= DARK_TO then
            if before == nil then
                before = { hour = hour, minute = Game.call("CLOCK::GET_CLOCK_MINUTES", "->i32") or 0 }
            end
            set(DARK_FROM, 30)
        end
    end,
    stop = function()
        if before ~= nil then
            set(before.hour, before.minute)
            before = nil
        end
    end,
}
end

parts["mutators/one_hit"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Whatever you do to a zombie finishes it. Bosses only feel it more.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Hits = require("@/core/hits")

local BOSS_HARM = 100

local on = false

Events.on("hit", function(z)
    if on and not Game.dead(z.ped) then
        Hits.bonus(z, if z.boss then BOSS_HARM else 100000, Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    end
end)

return {
    start = function()
        on = true
    end,
    stop = function()
        on = false
    end,
}
end

parts["mutators/poppers"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A dying zombie goes off like a party popper.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Sounds = require("@/core/joined_screens")("ui/sounds")

local COLORS = { Look.YELLOW, Look.RED, Look.TEAL, Look.BLUE, Look.BREATH_DEEP }
local PIECES = 14

local on = false

Events.on("died", function(z)
    if not on or not Game.exists(z.ped) then
        return
    end
    local x, y, height = Game.position(z.ped)
    if x == nil then
        return
    end
    for i = 1, PIECES do
        local turn = i / PIECES * math.pi * 2
        local speed = 1.5 + math.random() * 2
        Puffs.add({ x = x, y = y, z = height + 0.4, vx = math.cos(turn) * speed, vy = math.sin(turn) * speed, vz = 0.5 + math.random() * 2.5, life = 1.3, size = 0.35, thick = 0.95, color = COLORS[i % #COLORS + 1] })
    end
    Sounds.at("burst", z.ped)
end)

return {
    start = function()
        on = true
    end,
    stop = function()
        on = false
    end,
}
end

parts["mutators/slapstick"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Every hit sends a zombie flying, bullets too.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Throws = require("@/core/joined_2")("core/throws")

local AWAY = 9.0 -- metres a second
local UP = 5.0
local REST = 1.0 -- seconds before the same one can fly again

local on = false
local flew: { [string]: number } = {}

local function launch(z)
    if not on or z.boss or not Game.exists(z.ped) or Game.now < (flew[z.ped] or 0) then
        return
    end
    local x, y = Game.position(z.ped)
    local px, py = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if x == nil or px == nil then
        return
    end
    flew[z.ped] = Game.now + REST
    local dx, dy = x - px, y - py
    local far = math.max(math.sqrt(dx * dx + dy * dy), 0.1)
    Throws.throw(z.ped, dx / far * AWAY, dy / far * AWAY, UP)
    Sounds.at("boing", z.ped)
end

Events.on("hit", launch)
Events.on("reeled", launch)

return {
    start = function()
        on = true
    end,
    stop = function()
        on = false
        table.clear(flew)
    end,
}
end

parts["mutators/storm"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A thunderstorm for as long as the mode lasts. The game picks its own weather again afterwards.

local Game = require("@/core/game")
local Host = require("@/host")

local AGAIN_EVERY = 10.0 -- seconds; story scripts may change it
local FLASH_FROM, FLASH_TO = 6.0, 16.0

local thunder = Host.hash("thunder")
local next_at, flash_at = 0.0, 0.0

return {
    start = function()
        next_at, flash_at = 0.0, Game.now + FLASH_FROM
    end,
    tick = function()
        if Game.now >= next_at then
            next_at = Game.now + AGAIN_EVERY
            Game.call("MISC::SET_CURR_WEATHER_STATE", "u32,u32,f32,b->", thunder, thunder, 1.0, true)
        end
        if Game.now >= flash_at then
            flash_at = Game.now + FLASH_FROM + math.random() * (FLASH_TO - FLASH_FROM)
            Game.call("MISC::FORCE_LIGHTNING_FLASH", "->")
        end
    end,
    stop = function()
        Game.call("MISC::CLEAR_OVERRIDE_WEATHER", "->")
        Game.call("MISC::CLEAR_WEATHER_TYPE_PERSIST", "->")
        Game.call("MISC::_SET_WEATHER_TYPE_FROZEN", "b->", false)
    end,
}
end

parts["powers/belly_bounce"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Gator Gus: flops forward and sends everyone around the landing flying.

local Game = require("@/core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")

local FORWARD = 5.0 -- metres a second
local UP = 4.0
local PUSHES_FOR = 0.25
local LANDS_AT = 0.9
local AROUND = 3.5 -- metres
local FLING = 6.0
local DAMAGE = 35
local TO_YOU = 15

return {
    label = "Belly Bounce",
    help = "Gator Gus. Sends people flying where he lands.",
    sound = "boing",
    reach = 4.5,
    warn = 1.0,
    lasts = 1.4,
    frame = function(use, into)
        if into < PUSHES_FOR then
            Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", use.z.ped, use.dx * FORWARD, use.dy * FORWARD, UP)
        elseif into >= LANDS_AT and not use.landed then
            use.landed = true
            for i = 0, 9 do
                local turn = i / 10 * math.pi * 2
                Puffs.add({ x = use.x, y = use.y, z = use.height - 0.7, vx = math.cos(turn) * 5, vy = math.sin(turn) * 5, vz = 0.3, life = 0.8, size = 1.0, thick = 0.8, color = Look.DUST })
            end
            for _, who in use.near(AROUND) do
                use.throw(who.ped, who.dx * FLING, who.dy * FLING, 5.0)
                use.hurt(who.ped, if who.ped == use.player then TO_YOU else DAMAGE)
            end
        end
        return nil
    end,
}
end

parts["powers/belly_slide"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Snorkel Sid: throws himself on his belly and slides along on his own puddle, bowling people over.

local Game = require("@/core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")

local SPEED = 10.0 -- metres a second at the start
local SLOWS = 3.0 -- metres a second, every second
local WIDTH = 1.5 -- metres
local FLING = 5.0
local DAMAGE = 40
local TO_YOU = 15
local STUCK_AFTER = 0.4 -- seconds without getting anywhere
local LASTS = 1.8
local SPLASHES = 0.06 -- seconds from one to the next

return {
    label = "Belly Slide",
    help = "Snorkel Sid. Slides a long way and bowls people over.",
    sound = "splash",
    reach = 13.0,
    warn = 1.1,
    lasts = LASTS,
    warning = function(use)
        if math.random() < 0.3 then
            Puffs.add({ x = use.x + use.dx, y = use.y + use.dy, z = use.height - 0.8, size = 0.7, thick = 0.8, color = Look.WATER, life = 1.0 })
        end
    end,
    start = function(use)
        use.moved_at, use.last_x, use.last_y, use.splash_at = 0, use.x, use.y, 0
        Game.knock_over(use.z.ped, math.floor(LASTS * 1000)) -- lying down, he slides
    end,
    frame = function(use, into)
        local speed = SPEED - SLOWS * into
        Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", use.z.ped, use.dx * speed, use.dy * speed, -0.5)
        if into >= use.splash_at then
            use.splash_at = into + SPLASHES
            local side = if math.random() < 0.5 then 1 else -1
            Puffs.add({ x = use.x, y = use.y, z = use.height - 0.6, vx = -use.dy * side * 2.5, vy = use.dx * side * 2.5, vz = 1.0, life = 0.8, size = 0.7, thick = 0.8, color = Look.WATER })
        end
        if math.sqrt((use.x - use.last_x) ^ 2 + (use.y - use.last_y) ^ 2) > 0.5 then
            use.moved_at, use.last_x, use.last_y = into, use.x, use.y
        elseif into - use.moved_at > STUCK_AFTER then
            return true -- he has run into something
        end
        for _, who in use.near(WIDTH) do
            if not use.done[who.ped] then
                use.done[who.ped] = true
                use.throw(who.ped, use.dx * FLING, use.dy * FLING, 3.0)
                use.hurt(who.ped, if who.ped == use.player then TO_YOU else DAMAGE)
            end
        end
        return nil
    end,
}
end

parts["powers/dust_cloud"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Vacuum Viv: empties the bag. For a few seconds the zombies inside the cloud use up no air.

local Game = require("@/core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Zombies = require("@/core/zombies")

local ACROSS = 5.0 -- metres from its middle to its edge
local MOST_SAVED = 8.0 -- seconds of air one zombie can save in its whole life, so outbreaks still burn out
local SMOKE_GRENADE = 13 -- the game's own grey smoke

local saved: { [any]: number } = setmetatable({}, { __mode = "k" }) :: any

return {
    needs = "zombies",
    label = "Dust Cloud",
    help = "Vacuum Viv. Zombies inside use up no air.",
    sound = "vacuum",
    reach = 12.0,
    warn = 1.0,
    lasts = 6.0,
    start = function(use)
        use.at = { use.x, use.y, use.height }
        use.z.still_until = Game.now -- she carries on while it hangs there
        use.z.tasked_at = -100.0
        Game.call("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", use.x, use.y, use.height - 0.8, SMOKE_GRENADE, 0.0, false, false, 0.0)
    end,
    frame = function(use, into, dt)
        local x, y, height = use.at[1], use.at[2], use.at[3]
        use.next = use.next or 0
        if into >= use.next then
            use.next = into + 0.16
            local turn, out = math.random() * math.pi * 2, math.sqrt(math.random()) * ACROSS * 0.8
            Puffs.add({ x = x + math.cos(turn) * out, y = y + math.sin(turn) * out, z = height + math.random() * 1.2 - 0.6, vz = 0.15, life = 2.5, size = 2.6, thick = 0.75, color = Look.DUST })
        end
        for _, z in Zombies.everyone() do
            if Game.exists(z.ped) then
                local zx, zy, zz = Game.position(z.ped)
                if zx ~= nil and Game.distance(zx, zy, zz, x, y, height) < ACROSS then
                    local breath = dt * z.air_use
                    local so_far = (saved[z] or 0) + breath
                    if so_far <= MOST_SAVED then
                        saved[z] = so_far
                        z.breathed = math.max(0, z.breathed - breath) -- gives back this frame's breath
                    end
                end
            end
        end
        return nil
    end,
}
end

parts["powers/fire_burp"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Barbecue Barry: a short burst of fire out of his mouth. Rain puts it out.

local Game = require("@/core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Rules = require("@/core/rules")

local REACH = 7.0
local WIDTH = 0.8 -- how squarely in front of him you have to be; 1 is dead ahead
local BURNS_FOR = 2.5 -- seconds
local DAMAGE = 30
local TO_YOU = 20
local MOUTH = 0.65
local TOO_WET = 0.15

return {
    label = "Fire Burp",
    help = "Barbecue Barry. Rain puts it out.",
    sound = "burp",
    reach = 6.0,
    warn = 1.2,
    lasts = 4.0,
    stopped = function(): string?
        local rain = Game.call("MISC::GET_RAIN_LEVEL", "->f32")
        return if type(rain) == "number" and rain > TOO_WET then "The rain put Barry's fire out" else nil
    end,
    warning = function(use)
        Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", use.x + use.dx * 0.4, use.y + use.dy * 0.4, use.height + MOUTH, 255, 120, 20, 3.0, 6.0)
        if math.random() < 0.2 then
            Puffs.add({ x = use.x + use.dx * 0.3, y = use.y + use.dy * 0.3, z = use.height + MOUTH, size = 0.4, thick = 0.7, color = Look.SMOKE })
        end
    end,
    -- The fire comes out for the first 1.2 seconds. After that it only puts out whoever is still alight.
    frame = function(use, into)
        if into < 1.2 then
            local swing = math.sin(into * 6) * 0.15
            for _, color in { Look.FIRE, Look.FLAME } do
                Puffs.add({
                    x = use.x + use.dx * 0.5,
                    y = use.y + use.dy * 0.5,
                    z = use.height + MOUTH,
                    vx = (use.dx - use.dy * swing) * 9,
                    vy = (use.dy + use.dx * swing) * 9,
                    vz = 0.3 + math.random() * 0.6,
                    life = 0.7,
                    size = 0.9,
                    thick = 0.95,
                    color = color,
                })
            end
            Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", use.x + use.dx * 2.5, use.y + use.dy * 2.5, use.height + 0.8, 255, 130, 30, 8.0, 14.0)
            for _, who in use.near(REACH) do
                local ahead = who.dx * use.dx + who.dy * use.dy
                if not use.done[who.ped] and ahead > WIDTH and who.distance < into * 9 then
                    use.done[who.ped] = Game.now
                    if who.ped ~= use.player or not Rules.values.harmless then
                        Game.call("FIRE::START_ENTITY_FIRE", "h,f32,i32,i32->", who.ped, 0.0, 0, 0)
                    end
                    use.hurt(who.ped, if who.ped == use.player then TO_YOU else DAMAGE)
                end
            end
        else
            use.z.still_until = math.min(use.z.still_until, Game.now)
        end
        for ped, at in use.done do
            if at ~= 0 and Game.now - at > BURNS_FOR then
                use.done[ped] = 0
                if Game.exists(ped) then
                    Game.call("FIRE::STOP_ENTITY_FIRE", "h,b,b->", ped, true, true)
                end
            end
        end
        return nil
    end,
}
end

parts["powers/road_rage"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Taxi Terry: honks, then charges in a straight line and knocks over whatever is in the way.

local Game = require("@/core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")

local SPEED = 9.0 -- metres a second
local WIDTH = 1.4 -- metres
local FLING = 8.0
local DAMAGE = 60
local TO_YOU = 25
local STUCK_AFTER = 0.4 -- seconds without getting anywhere

return {
    label = "Road Rage",
    help = "Taxi Terry. Honks, then charges in a straight line.",
    sound = "horn",
    reach = 14.0,
    warn = 1.3,
    lasts = 1.8,
    start = function(use)
        use.moved_at, use.last_x, use.last_y = 0, use.x, use.y
    end,
    frame = function(use, into)
        Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", use.z.ped, math.atan2(-use.dx, use.dy))
        Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", use.z.ped, use.dx * SPEED, use.dy * SPEED, -0.5)
        if math.sqrt((use.x - use.last_x) ^ 2 + (use.y - use.last_y) ^ 2) > 0.5 then
            use.moved_at, use.last_x, use.last_y = into, use.x, use.y
            Puffs.add({ x = use.x, y = use.y, z = use.height - 0.8, size = 0.8, thick = 0.7, color = Look.DUST })
        elseif into - use.moved_at > STUCK_AFTER then
            return true -- he has run into something
        end
        for _, who in use.near(WIDTH) do
            if not use.done[who.ped] then
                use.done[who.ped] = true
                use.throw(who.ped, use.dx * FLING, use.dy * FLING, 3.5)
                use.hurt(who.ped, if who.ped == use.player then TO_YOU else DAMAGE)
            end
        end
        return nil
    end,
}
end

parts["powers/stomp"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Patient Zero, once he is big: one foot down, and everybody around it goes flying. The bigger he is, the further
-- it reaches.

local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Settings = require("@/core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")

local AROUND = 1.3 -- metres for every person he is tall
local LEAST = 3.5
local FLING, UP = 8.0, 6.0
local DAMAGE = 60
local TO_YOU = 30
local PIECES = 14

Settings.number({ tab = "Powers", key = "stomp_rest", label = "Rest after he stomps on you", help = "Patient Zero, once he is big. Time for you to get up and get away, or hit back.", unit = " s", default = 9, min = 3, max = 30, step = 1, presets = { 3, 6, 9, 15 } })

return {
    label = "Stomp",
    help = "Patient Zero, once he is big. Everybody around his foot goes flying.",
    sound = "gust",
    reach = 5.5,
    warn = 0.9,
    lasts = 0.8,
    rest = 3.0,
    start = function(use)
        local reach = math.max(LEAST, AROUND * use.z.size)
        Sounds.at("stomp", use.z.ped)
        for i = 1, PIECES do
            local turn = i / PIECES * math.pi * 2
            local speed = reach / 0.8
            Puffs.add({ x = use.x, y = use.y, z = use.height - 0.7, vx = math.cos(turn) * speed, vy = math.sin(turn) * speed, vz = 0.4, life = 0.9, size = 0.8 + 0.3 * use.z.size, thick = 0.85, color = Look.DUST })
        end
        for _, who in use.near(reach) do
            use.throw(who.ped, who.dx * FLING, who.dy * FLING, UP)
            use.hurt(who.ped, if who.ped == use.player then TO_YOU else DAMAGE)
            if who.ped == use.player then
                use.rest(Settings.values.stomp_rest)
            end
        end
    end,
}
end

parts["powers/water_burst"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Overtime Otis: his water jug glugs, then a blast of water knocks people down.

local Game = require("@/core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")

local REACH = 8.0
local WIDTH = 0.75
local PUSH = 7.0 -- metres a second
local DAMAGE = 8
local CHEST = 0.5

return {
    label = "Water Cooler Burst",
    help = "Overtime Otis. Knocks people down.",
    sound = "water_burst",
    reach = 6.5,
    warn = 1.4,
    lasts = 1.0,
    warning = function(use)
        if math.random() < 0.25 then
            Puffs.add({ x = use.x, y = use.y, z = use.height + 0.9, size = 0.3, thick = 0.9, color = Look.WATER, life = 0.8 })
        end
    end,
    start = function(use)
        Game.call("FIRE::STOP_FIRE_IN_RANGE", "v3,f32->", use.x, use.y, use.height, REACH)
    end,
    frame = function(use, into)
        for _ = 1, 2 do
            Puffs.add({
                x = use.x + use.dx * 0.5,
                y = use.y + use.dy * 0.5,
                z = use.height + CHEST,
                vx = use.dx * 11 + (math.random() - 0.5) * 3,
                vy = use.dy * 11 + (math.random() - 0.5) * 3,
                vz = 0.2,
                life = 0.7,
                size = 0.9,
                thick = 0.9,
                color = Look.WATER,
            })
        end
        for _, who in use.near(REACH) do
            local ahead = who.dx * use.dx + who.dy * use.dy
            if not use.done[who.ped] and ahead > WIDTH and who.distance < into * 11 then
                use.done[who.ped] = true
                use.throw(who.ped, use.dx * PUSH, use.dy * PUSH, 2.0)
                use.hurt(who.ped, DAMAGE)
            end
        end
        return nil
    end,
}
end

parts["powers/whistle"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Whistle Wendy: blows her whistle, and every zombie that hears it runs at whoever she has her eye on.

local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Zombies = require("@/core/zombies")

local HEARD = 45.0 -- metres
local FOR = 10.0 -- seconds they stay after them
local LOOKS = 20.0 -- metres; when you are her, it is whoever is closest within this
local RINGS = 12

return {
    label = "Everybody In",
    help = "Whistle Wendy. Every zombie nearby runs at the one she is after.",
    sound = "whistle",
    reach = 18.0,
    warn = 1.0,
    lasts = 0.6,
    needs = "zombies",
    start = function(use)
        for i = 1, RINGS do
            local turn = i / RINGS * math.pi * 2
            Puffs.add({ x = use.x, y = use.y, z = use.height + 0.7, vx = math.cos(turn) * 6, vy = math.sin(turn) * 6, vz = 0, life = 0.7, size = 0.5, thick = 0.7, color = Look.YELLOW })
        end
        local target = use.target
        if use.z == Zombies.you then
            local closest = nil
            for _, who in use.near(LOOKS) do
                if closest == nil or who.distance < closest.distance then
                    closest = who
                end
            end
            if closest == nil then
                Notices.say("Nobody close enough to whistle at")
                return
            end
            target = closest.ped
        end
        local heard = Zombies.call(use.z, target, HEARD, FOR)
        if heard > 0 and target == use.player then
            Notices.say(string.format("%d of them heard that. Run", heard))
        end
    end,
}
end

return function(name: string): any
    local part = made[name]
    if part == nil then
        part = parts[name]()
        made[name] = part
    end
    return part
end
