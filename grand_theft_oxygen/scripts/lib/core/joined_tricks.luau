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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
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

local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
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

local Game = require("@/core/joined_base")("core/game")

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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Hits = require("@/core/joined_screens")("core/hits")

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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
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

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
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

local Game = require("@/core/joined_base")("core/game")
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

local Game = require("@/core/joined_base")("core/game")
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

local Game = require("@/core/joined_base")("core/game")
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

local Game = require("@/core/joined_base")("core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Settings = require("@/core/joined_base")("core/settings")
local Zombies = require("@/core/zombies")

local ACROSS = 5.0 -- metres from its middle to its edge
local MOST_SAVED = 8.0 -- seconds of air one zombie can save in its whole life, so outbreaks still burn out
local SMOKE_GRENADE = 13 -- the game's own grey smoke, which turns white in the sun and then fills the whole picture
local BROWN = { 124, 106, 84 }
local SUN_UP, SUN_DOWN = 6, 20 -- by the game's clock

Settings.choice({ tab = "Powers", key = "dust_smoke", label = "Smoke in Viv's dust", help = "The game's own smoke makes her cloud thicker, but the sun turns it white.", default = "Without sun", options = { "Without sun", "Always", "Never" } })

local cfg = Settings.values

local function takes_smoke(): boolean
    if cfg.dust_smoke ~= "Without sun" then
        return cfg.dust_smoke == "Always"
    end
    local hour = Game.call("CLOCK::GET_CLOCK_HOURS", "->i32")
    return type(hour) == "number" and (hour < SUN_UP or hour >= SUN_DOWN)
end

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
        use.smokes = takes_smoke()
        if use.smokes then
            Game.call("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", use.x, use.y, use.height - 0.8, SMOKE_GRENADE, 0.0, false, false, 0.0)
        end
    end,
    frame = function(use, into, dt)
        local x, y, height = use.at[1], use.at[2], use.at[3]
        use.next = use.next or 0
        if into >= use.next then
            use.next = into + (if use.smokes then 0.16 else 0.1) -- alone it has to be thicker
            local turn, out = math.random() * math.pi * 2, math.sqrt(math.random()) * ACROSS * 0.8
            Puffs.add({ x = x + math.cos(turn) * out, y = y + math.sin(turn) * out, z = height + math.random() * 1.2 - 0.6, vz = 0.15, life = 2.5, size = if use.smokes then 2.6 else 3.0, thick = if use.smokes then 0.75 else 0.85, color = BROWN })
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

local Game = require("@/core/joined_base")("core/game")
local Look = require("@/core/joined_screens")("ui/look")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Rules = require("@/core/joined_base")("core/rules")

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

local Game = require("@/core/joined_base")("core/game")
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
local Settings = require("@/core/joined_base")("core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")

local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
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
            local part = if who.ped == use.player then Rules.values.gentle or 1 else 1 -- a quest can make it a push
            use.throw(who.ped, who.dx * FLING * part, who.dy * FLING * part, UP * part)
            use.hurt(who.ped, if who.ped == use.player then math.ceil(TO_YOU * part) else DAMAGE)
            if who.ped == use.player then
                Host.log(string.format("stomp: it reached you, it reaches %.1f m", reach))
            end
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

local Game = require("@/core/joined_base")("core/game")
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
local Notices = require("@/core/joined_base")("ui/notices")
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
        local heard = if use.z.remote then 0 else Zombies.call(use.z, target, HEARD, FOR)
        if heard > 0 and target == use.player then
            Notices.say(string.format("%d of them heard that. Run", heard))
        end
    end,
}
end

parts["core/photo"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Photo mode: the world all but stops and you fly a camera around it. Everything on the screen goes away, and there
-- are frames to put around the picture. Take it with your usual screenshot key.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Settings = require("@/core/joined_base")("core/settings")
local Stage = require("@/core/joined_base")("ui/stage")

local SLOWEST = 0.05 -- how fast time goes; the game locks up at 0
local AGAIN_EVERY = 1.0 -- seconds; the game's own menus put time back
local CAMERA = Host.hash("DEFAULT_SCRIPTED_CAMERA")
local ORDER = 2 -- of the turns; the game's own camera uses the same
local HUD = "0xE51744387071BD00" -- shows or hides the game's own HUD
local FASTER = 4.0 -- with the fast key held
local TURN = 1.3 -- radians a second
local ZOOM = 30.0 -- degrees a second
local WIDEST, TIGHTEST = 100.0, 12.0
local STEEPEST = 1.5
local FURTHEST = 60.0 -- metres from you; further off the game leaves the world out
local HINTS_FOR = 8.0
local DEAD_ZONE = 0.15

local FRAMES = { "None", "Postcard", "Vice Breeze ad", "Wide screen", "Body camera" }

local want = false -- open it on the next frame

Settings.action({
    tab = "Photo",
    key = "photo",
    label = "Take a photo",
    help = "Stops the world and lets you fly around it. Works with and without zombies.",
    run = function()
        want = true
    end,
    closes = true,
})
Settings.choice({ tab = "Photo", key = "photo_frame", label = "Frame", help = "Goofy: a postcard and an ad. Realistic: wide screen and a body camera. You can also change it while you look around.", default = FRAMES[1], options = FRAMES })
Settings.number({ tab = "Photo", key = "photo_speed", label = "Camera speed", help = "", unit = " m/s", default = 4, min = 1, max = 20, step = 1, presets = { 2, 4, 8, 16 } })
-- F5 to F10 belong to the runners (F7 turns on their own first-person view), and Insert opens the VISE Menu.
-- Delete was ours until version 89, and is the menu key of Enhanced Gore. F3 is one of Kerosene. Who opens our panel with
-- Page Down keeps that. VISE's menu pages with it, and we can't tell when that menu is open: so it takes a longer press.
Settings.choice({ tab = "Keys", key = "photo_key", label = "Photo mode", help = "Hold it for a moment to open, and press it to close.", default = if Host.load("panel_key") == "PAGEDOWN" then "NUMPAD0" else "PAGEDOWN", was = "DELETE", options = { "PAGEDOWN", "DELETE", "F3", "NUMPAD0", "NUMPAD5" } })

local cfg = Settings.values
local kit = Host.screens

-- Seconds that its key is held to open it, and after that in which it does not close it: that is still the same press.
local Photo = { hold = 0.4, rests = 0.3 }

local camera: number? = nil
local you = ""
local x, y, z = 0.0, 0.0, 0.0
local home_x, home_y, home_z = 0.0, 0.0, 0.0
local pitch, heading, view = 0.0, 0.0, 50.0
local last, opened, again_at, since = 0.0, 0.0, 0.0, 0.0
local hints = true
local held_since: number? = nil -- nil: not held, or it has done its work
local let_go = true

function Photo.on(): boolean
    return camera ~= nil
end

local function note(what: string)
    Host.log("photo: " .. what)
end

local function hide(everything: boolean)
    Stage.clear = everything
    Game.call(HUD, "b->", not everything)
    Game.call("MAP::_SET_SHOW_MINIMAP_OVERRIDE", "b->", not everything)
end

local function open(by_key: boolean)
    you = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local now = Host.seconds()
    if not Game.exists(you) or Game.dead(you) or now == nil then
        Notices.say("No photos right now")
        return
    end
    local cx, cy, cz = Game.call("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
    local rx, _, rz = Game.call("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", ORDER)
    local px, py, pz = Game.position(you)
    if cx == nil or rx == nil or px == nil then
        Notices.say("No photos right now")
        return
    end
    view = math.clamp(Game.call("CAMERA::GET_GAMEPLAY_CAM_FOV", "->f32") or 50, TIGHTEST, WIDEST)
    local made = Game.call("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32", CAMERA, cx, cy, cz, rx, 0, rz, view, true, ORDER)
    if type(made) ~= "number" or made == 0 then
        Notices.say("The camera does not work here")
        return
    end
    camera = made
    x, y, z, pitch, heading = cx, cy, cz, rx, rz
    home_x, home_y, home_z = px, py, pz
    last, opened, again_at, since, hints = now, now, now, now, true
    Game.call("CAMERA::SET_CAM_ACTIVE", "i32,b->", made, true)
    Game.call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
    Game.call("PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", 0, 0, 0)
    hide(true)
    note("opened with " .. (if by_key then cfg.photo_key else "the button"))
end

local function close()
    local made = camera
    if made == nil then
        return
    end
    camera = nil
    Game.call("MISC::SET_TIME_SCALE", "f32->", 1.0)
    Game.call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
    if Game.call("CAMERA::DOES_CAM_EXIST", "i32->b", made) == true then
        Game.call("CAMERA::SET_CAM_ACTIVE", "i32,b->", made, false)
        Game.call("CAMERA::DESTROY_CAM", "i32,b->", made, false)
    end
    Game.call("PLAYER::SET_PLAYER_CONTROL", "i32,i32,i32->", 0, 1, 0)
    hide(false)
    note("closed")
end

-- From -1 to 1, from two keys, a stick, or both.
local function push(back: string, forward: string, stick: string?): number
    local by = (if Host.key_held(forward) then 1 else 0) - (if Host.key_held(back) then 1 else 0)
    if stick ~= nil then
        local tilt = Host.stick(stick)
        by += if math.abs(tilt) > DEAD_ZONE then tilt else 0
    end
    return math.clamp(by, -1, 1)
end

local function fly(step: number)
    -- Not the arrows, which also move about on the phone.
    heading -= push("J", "L", "RX") * TURN * step
    pitch = math.clamp(pitch + push("K", "I", "RY") * TURN * step, -STEEPEST, STEEPEST)
    view = math.clamp(view - math.clamp(push("X", "Z") + Host.stick("RT") - Host.stick("LT"), -1, 1) * ZOOM * step, TIGHTEST, WIDEST)
    local ahead, aside = push("S", "W", "LY"), push("A", "D", "LX")
    local up = math.clamp(push("Q", "E") + (if Host.button_held("RB") then 1 else 0) - (if Host.button_held("LB") then 1 else 0), -1, 1)
    local far = cfg.photo_speed * step * (if Host.key_held("SHIFT") or Host.button_held("LS") then FASTER else 1)
    local fx, fy, fz = -math.sin(heading) * math.cos(pitch), math.cos(heading) * math.cos(pitch), math.sin(pitch)
    local nx = x + (fx * ahead + math.cos(heading) * aside) * far
    local ny = y + (fy * ahead + math.sin(heading) * aside) * far
    local nz = z + (fz * ahead + up) * far
    if Game.distance(nx, ny, nz, home_x, home_y, home_z) <= FURTHEST then
        x, y, z = nx, ny, nz
    end
end

-- Every frame while it is off: the button and the key.
function Photo.listen()
    local by_key = false
    if not Host.key_held(cfg.photo_key) then
        held_since, let_go = nil, true
    elseif let_go then
        local now = Host.seconds() or 0
        held_since = held_since or now
        if now - held_since :: number >= Photo.hold then
            by_key, let_go, held_since = true, false, nil
        end
    end
    if want or by_key then
        want = false
        open(by_key)
    end
end

-- Every frame while it is on.
function Photo.tick()
    local now = Host.seconds() or last
    local step = math.clamp(now - last, 0, 0.1)
    last = now
    local by_key = Host.key_pressed(cfg.photo_key) and let_go and now - since >= Photo.rests
    if not Host.key_held(cfg.photo_key) then
        let_go = true
    end
    if by_key or Host.key_pressed("BACKSPACE") or Host.button_pressed("B") or not Game.exists(you) or Game.dead(you) or Game.call("CAMERA::DOES_CAM_EXIST", "i32->b", camera) ~= true then
        close()
        let_go = not by_key -- a key that is still down does not open it again
        return
    end
    if now >= again_at then
        again_at = now + AGAIN_EVERY
        Game.call("MISC::SET_TIME_SCALE", "f32->", if Game.together() then 1.0 else SLOWEST)
    end
    if Host.key_pressed("F") or Host.button_pressed("X") then
        Settings.set("photo_frame", FRAMES[(table.find(FRAMES, cfg.photo_frame) or 1) % #FRAMES + 1])
    end
    if Host.key_pressed("H") or Host.button_pressed("Y") then
        hints = not hints
        opened = now
    end
    fly(step)
    Game.call("CAMERA::SET_CAM_COORD", "i32,v3,b->", camera, x, y, z, false)
    Game.call("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", camera, pitch, 0, heading, ORDER, false)
    Game.call("CAMERA::SET_CAM_FOV", "i32,f32->", camera, view)
    Events.fire("frozen", now)
end

-- The frames ---------------------------------------------------------------------------------------

local function words(text: string, px: number, py: number, size: number, color: { number }, align: string?, face: string?)
    kit.draw.text(text, px, py, { size = size, face = face or "heavy", color = color, align = align })
end

local function border(width: number, thick: number, bottom: number, color: { number })
    kit.draw.rect(0, 0, width, thick, color)
    kit.draw.rect(0, 1080 - bottom, width, bottom, color)
    kit.draw.rect(0, thick, thick, 1080 - thick - bottom, color)
    kit.draw.rect(width - thick, thick, thick, 1080 - thick - bottom, color)
end

local draw_frame: { [string]: (number) -> () } = {
    Postcard = function(width)
        border(width, 36, 150, Look.CREAM)
        words("GREETINGS FROM LEONIDA", 64, 948, 54, Look.RED)
        words("Wish you could breathe here", 66, 1012, 32, Look.INK, nil, "bold")
        words("GRAND THEFT OXYGEN", width - 64, 966, 40, Look.INK, "right")
    end,
    ["Vice Breeze ad"] = function(width)
        border(width, 24, 170, { 18, 169, 164 })
        kit.draw.rect(0, 900, width, 10, Look.CREAM)
        kit.draw.rect(0, 910, width, 10, { 255, 95, 143 })
        local sheet = kit.draw.picture("@/assets/can.png")
        if sheet ~= nil then
            kit.draw.image(sheet, 40, 872, 448, 196, nil, { 0, 270 / 512, 0.5, 494 / 512 })
        else
            words("VICE BREEZE", 56, 934, 50, Look.CREAM)
        end
        words("Air so fresh, you will never need another breath", 524, 944, 38, Look.CREAM, nil, "bold")
        words("Side effects may include biting", 524, 1004, 26, Look.INK, nil, "bold")
    end,
    ["Wide screen"] = function(width)
        local bar = math.max(0, (1080 - width / 2.39) / 2)
        kit.draw.rect(0, 0, width, bar, { 0, 0, 0 })
        kit.draw.rect(0, 1080 - bar, width, bar, { 0, 0, 0 })
    end,
    ["Body camera"] = function(width)
        local now = Host.clock() or 0
        words("VCPD BODY CAMERA 07", width - 48, 40, 30, Look.CREAM, "right")
        words(string.upper(Host.date(now)) .. string.format("  %02d:%02d:%02d Z", now % 86400 // 3600, now % 3600 // 60, now % 60), width - 48, 76, 30, Look.CREAM, "right")
        kit.draw.rect(48, 48, 22, 22, Look.RED)
        words("REC", 82, 40, 32, Look.CREAM)
    end,
}

if kit ~= nil then
    kit.hud(function()
        if camera == nil then
            return
        end
        local frame = draw_frame[cfg.photo_frame]
        if frame ~= nil then
            frame(kit.draw.width())
        end
        if hints and last - opened < HINTS_FOR then
            local middle = kit.draw.width() / 2
            kit.draw.rect(middle - 560, 60, 1120, 84, Look.INK)
            local pad = require("@/core/joined_2")("core/use_key").on_pad()
            words(if pad then "Sticks move and look, LB RB down and up, LT RT zoom, left stick pressed is faster" else "WASD and Q E move, I J K L look, Z X zoom, Shift is faster", middle, 68, 26, Look.CREAM, "center", "bold")
            words(if pad then "X frame,  Y hides this,  B leaves" else "F frame,  H hides this,  " .. cfg.photo_key .. " leaves", middle, 104, 26, Look.YELLOW, "center", "bold")
        end
    end)
end

Events.on("unload", close)

return Photo
end

parts["core/daily"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The daily challenge: one mode with a goofy and a realistic mutator, worked out from the date, so that everyone in
-- the world plays the same one without anything going over the internet. A new one starts at midnight UTC.

local Events = require("@/core/joined_base")("core/events")
local Host = require("@/host")
local Mutators = require("@/core/joined_base")("core/mutators")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")

local TAB = "Daily"
local DAY = 86400 -- seconds
local STAYS = 45.0 -- seconds the card stays up, for a screenshot
local YOURS = { Colors = true, Display = true, Keys = true, Options = true, Unlocks = true } -- tabs that are left the way you have them
local ALSO_YOURS = { look = true, marks = true }
local NOT_YOURS = { friend = true }

export type Challenge = {
    day: number, -- days since 1970
    mode: string,
    mutators: { { mutator: Mutators.Mutator, value: any } },
}

local Daily = {}

Daily.playing = nil :: Challenge?

local over: Challenge? = nil -- the one that has just ended, until its card is made
local last_card: any = nil

-- Numbers that look random, but are the same everywhere for the same day.
local function dice(day: number): (number) -> number
    local state = (day * 7919 + 104729) % 2147483647
    local function roll(sides: number): number
        state = state * 48271 % 2147483647
        return math.floor(state / 2147483647 * sides) + 1
    end
    for _ = 1, 4 do
        roll(2)
    end
    return roll
end

local function goes_with(m: Mutators.Mutator, mode: any, other: Mutators.Mutator?): boolean
    if type(mode.daily) == "table" and table.find(mode.daily, m.key) == nil then
        return false
    elseif m.daily_in ~= nil and table.find(m.daily_in, mode.name) == nil then
        return false
    end
    return other == nil or m.not_with ~= other.key and other.not_with ~= m.key
end

-- What there is to play on a day.
function Daily.challenge(day: number): Challenge?
    local roll = dice(day)
    local modes = {}
    for _, mode in Outbreak.modes do
        if mode.daily ~= false then
            table.insert(modes, mode)
        end
    end
    if #modes == 0 then
        return nil
    end
    local mode = modes[roll(#modes)]
    local picked = {}
    for _, set in { "Goofy", "Realistic" } do
        local fits = {}
        for _, m in Mutators.list do
            if m.set == set and goes_with(m, mode, if #picked > 0 then picked[1].mutator else nil) then
                table.insert(fits, m)
            end
        end
        if #fits > 0 then
            local m = fits[roll(#fits)]
            local options = if m.options ~= nil then m.options() else nil
            table.insert(picked, { mutator = m, value = if options ~= nil then options[1 + roll(#options - 1)] else true })
        end
    end
    return { day = day, mode = mode.name, mutators = picked }
end

local function today(): number?
    local now = Host.clock()
    return if now ~= nil then now // DAY else nil
end

local function title(entry: any): string
    return if entry.mutator.options ~= nil then entry.mutator.name .. " " .. entry.value else entry.mutator.name
end

-- The best score of a day, and how many days in a row you have played, that one included.
local function saved(day: number): (number, number)
    local words = Host.load("daily")
    if type(words) ~= "string" then
        return 0, 0
    end
    local on, best, streak = string.match(words, "^(%d+) (%d+) (%d+)$")
    if on == nil then
        return 0, 0
    elseif tonumber(on) == day then
        return tonumber(best) :: number, tonumber(streak) :: number
    end
    return 0, if tonumber(on) == day - 1 then tonumber(streak) :: number else 0
end

local function days(count: number): string
    return if count == 1 then "1 day" else string.format("%d days", count)
end

local function release()
    if Daily.playing ~= nil then
        over = Daily.playing
        Daily.playing = nil
        Settings.fix({})
    end
end

function Daily.play()
    if Outbreak.phase ~= "off" then
        Notices.say("End this one first")
        return
    end
    local day = today()
    local challenge = if day ~= nil then Daily.challenge(day) else nil
    if challenge == nil then
        Notices.say("There is no challenge, because the date is missing")
        return
    end
    local values: { [string]: any } = {}
    for _, item in Settings.items do
        if item.default ~= nil and (NOT_YOURS[item.key] or not (YOURS[item.tab] or ALSO_YOURS[item.key])) then
            values[item.key] = item.default
        end
    end
    values.mode = challenge.mode
    values.fog = "Off" -- it comes when it likes, which would not be the same for everyone
    values.color_power = 0 -- the colors are yours to pick, so they may not change the odds
    for _, entry in challenge.mutators do
        values[Mutators.setting(entry.mutator)] = entry.value
    end
    over = nil
    Daily.playing = challenge
    Settings.fix(values)
    Outbreak.toggle()
end

-- The card to share: the day, what was on, the score, and the first few numbers of the mode's own card.
local function make_card(challenge: Challenge, result: any)
    local before, streak = saved(challenge.day)
    if before == 0 then
        streak += 1 -- the first one today
    end
    local score = math.floor(Score.last)
    local best = math.max(before, score)
    if score > 0 then
        Host.save("daily", string.format("%d %d %d", challenge.day, best, streak))
    end
    local stats: { any } = { { "Score", score } }
    for _, entry in challenge.mutators do
        table.insert(stats, { entry.mutator.set, title(entry) })
    end
    table.insert(stats, { "Days in a row", if score > 0 then streak else math.max(streak - 1, 0) })
    for _, stat in result.stats do
        if #stats < 8 and stat[1] ~= "Score" and stat[1] ~= "Points earned" then
            table.insert(stats, stat)
        end
    end
    result.title = challenge.mode
    result.line = "The same for everyone. Can you beat it?"
    result.stats = stats
    result.best = tostring(best)
    result.best_label = "Your best today: "
    result.new_best = score > before
    result.uncounted = false
    result.tag = "DAILY CHALLENGE  " .. string.upper(Host.date(challenge.day * DAY))
    result.stays = STAYS
    last_card = result
    Host.log(string.format("daily challenge: day %d, %s, score %d", challenge.day, challenge.mode, score))
end

Events.on("tick", function()
    if Outbreak.phase == "off" then
        release() -- also when it never got going
    end
end)
Events.on("starting", function()
    over = nil
end)
Events.on("ended", release)
Events.on("result", function(result)
    if over ~= nil then
        make_card(over, result)
        over = nil
    end
end)
Events.on("unload", release)

local function live(key: string, label: string, help: string, text: (Challenge) -> string)
    Settings.info({
        tab = TAB,
        key = key,
        label = label,
        help = help,
        has_help = true,
        text = function()
            local day = today()
            local challenge = if day ~= nil then Daily.challenge(day) else nil
            return if challenge ~= nil then text(challenge) else "-"
        end,
    })
end

Settings.action({
    tab = TAB,
    key = "play_daily",
    label = "Play today's challenge",
    help = "Everyone in the world gets the same one, with the same numbers. Your own settings come back afterwards.",
    run = Daily.play,
    closes = true,
})
live("daily_mode", "Today", "The mode. A new challenge starts at midnight UTC.", function(challenge)
    return challenge.mode
end)
for i, set in { "Goofy", "Realistic" } do
    live("daily_twist_" .. i, set, "What is different about it today. Try it yourself under " .. set .. ".", function(challenge)
        for _, entry in challenge.mutators do
            if entry.mutator.set == set then
                return title(entry)
            end
        end
        return "Nothing"
    end)
end
live("daily_best", "Your best today", "Play as often as you like. The best one counts.", function(challenge)
    return tostring((saved(challenge.day)))
end)
live("daily_streak", "Days in a row", "Play at least once a day to keep it going.", function(challenge)
    local _, streak = saved(challenge.day)
    return days(streak)
end)
live("daily_next", "Next one in", "They change at midnight UTC.", function()
    local left = DAY - (Host.clock() :: number) % DAY
    return string.format("%d h %02d min", left // 3600, left % 3600 // 60)
end)
Settings.action({
    tab = TAB,
    key = "daily_card",
    label = "Show my card again",
    help = "The one from your last try since the game started. Take a screenshot to share it.",
    run = function()
        if last_card == nil then
            Notices.say("Play today's challenge first")
        else
            last_card.again = true
            Events.fire("show_card", last_card)
        end
    end,
    closes = true,
})

return Daily
end

parts["core/your_skin"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Real dead skin for you, when you are the zombie. The characters setup makes two people on the player's own PC who have
-- Lucia's and Jason's head, rotten. This puts their face, arms, legs and eyes on you. Your clothes and hair stay.
--
-- What you wore is copied and loaded first, and stays loaded until all of it is back on. That happens when the mode ends,
-- when you get up after dying, when you switch it off, and when the mod unloads. If the game refuses, it is tried again
-- later. What you wore is also written down, and the note stays: after a crash, or should a save ever have kept the skin,
-- you are found wearing it while you are not the zombie, and it comes off.
--
-- One step a frame at most.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Skins = require("@/core/joined_tricks")("core/skins")
local Zombies = require("@/core/zombies")

type Who = { name: string, model: string, copy: string }
type Own = {
    ped: string,
    who: Who,
    ids: { string }, -- what you wore
    skin: { [string]: boolean }, -- the things that are ours
    coll: number, -- the copy of what you wore
    look: string?,
    stage: string, -- "loading yours", "loading skin", "putting on", "on", "take off" or "taking off"
    at: number, -- when that began, or when to look
    tries: number,
    waits: number?, -- since when the copy of what you wore is not there
    new: number?, -- the copy with the dead skin, while that loads
    new_look: string?,
}

local WHO: { Who } = {
    { name = "Lucia", model = "player_story000_00", copy = "gto_skin_rot_bright_lucia" },
    { name = "Jason", model = "player_story000_01", copy = "gto_skin_rot_bright_jason" },
}
local FACE = "face"
local PLACES = { FACE, "hands", "legs", "eyes" }
local KEPT = "your_skin_" -- and the name: what you wore, while the skin is on
local LOADS = 15.0 -- seconds
local LOOK_AFTER = 1.5 -- seconds from a change to the look at what came of it
local TRIES = 3
local EVERY = 0.5
local LEFT_AFTER = 5.0 -- seconds in the game before a skin that was left on is looked for
local LEFT_EVERY = 5.0
local REFUSED_WAIT = 30.0 -- seconds, and longer each time the game refuses to take it off
local REFUSED_LOGGED = 5
local STILL_EVERY = 3.0 -- seconds between looks whether it is still on
local ENOUGH = 0.9 -- of what you wore before has to be back on you first
local AGAIN = 10 -- times a game that it goes on again when the game has taken it off

Settings.switch({ tab = "Your zombie", key = "you_real_skin", label = "Real dead skin", help = "Lucia and Jason look like a Gruesome runner. Needs the characters setup. It comes off when you stop.", default = true })

local cfg = Rules.values
local own: Own? = nil
local rests: { [string]: number } = {} -- by name: the copy you last got back. Things may stay on only while it is loaded
local given_up = false -- until the next game
local agains = 0 -- in this game
local wore, before = 0, "" -- how many things you wore the last time, and what you wore at the last look
local next_try = 0.0
local next_left = LEFT_AFTER
local refused = 0 -- times in a row that it would not come off

local YourSkin = { guest = nil :: any } -- guest: you, as { ped }, while a friend's game has you on the zombies' side

-- What you wear without the dead skin, and whose skin that is. Nil while there is none on you.
function YourSkin.plain(ped: string): ({ string }?, string?)
    local o = own
    if o == nil or o.ped ~= ped or o.stage == "loading yours" or o.stage == "loading skin" then
        return nil, nil
    end
    return o.ids, if o.stage == "on" or o.stage == "putting on" then o.who.copy else nil
end

-- Whether you have it on, so that you need no mist.
function YourSkin.on(): boolean
    return own ~= nil and own.stage == "on"
end

local function who_is(ped: string): Who?
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
    for _, who in WHO do
        if model ~= nil and model == Host.model_hash(who.model) then
            return who
        end
    end
    return nil
end

local function ids_of(items: { any }): { string }
    local out = {}
    for _, item in items do
        table.insert(out, item.id)
    end
    return out
end

local function without(ids: { string }, others: { string }): { string }
    local out = {}
    for _, id in ids do
        if table.find(others, id) == nil then
            table.insert(out, id)
        end
    end
    return out
end

local function load(collection: number): boolean
    return Game.call("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", collection) == true
end

local function look_of(collection: number, look: string?): (string?, boolean)
    if not Game.valid(look) then
        look = Game.call("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "i32->h", collection)
    end
    return look, Game.valid(look) and Game.call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", look) == true
end

local function put_on(ped: string, look: string?)
    Game.call("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", ped, look, false)
end

local function wanted(o: Own?): boolean
    local you = Zombies.you or YourSkin.guest
    if not cfg.you_real_skin or you == nil or not Game.exists(you.ped) or Game.dead(you.ped) then
        return false
    end
    return o == nil or o.ped == you.ped
end

-- You have your own look back. The note stays, for a save that kept the skin.
local function settle(name: string)
    local kept = Host.load(KEPT .. name)
    if type(kept) == "table" and not kept.done then
        kept = table.clone(kept)
        kept.done = true
        Host.save(KEPT .. name, kept)
    end
end

-- For when nothing was changed on you.
local function forget(why: string)
    local o = own :: Own
    if o.new ~= nil then
        Skins.release(o.new)
    end
    Skins.release(o.coll)
    settle(o.who.name)
    own = nil
    given_up = true
    Host.log("your skin: not on, because " .. why)
end

local function begin(ped: string)
    local who = who_is(ped)
    if who == nil then
        given_up = true
        Host.log("your skin: you are not Lucia or Jason, so you get the mist")
        return
    end
    local state, theirs = Skins.someone(who.copy, ped)
    if state == "none" then
        given_up = true
        Host.log(string.format("your skin: there is no %s, so you get the mist", who.copy))
    end
    if state ~= "ready" or Game.in_vehicle(ped) then
        return
    end
    local yours = Skins.wears(ped)
    if agains > 0 then -- the game may still be dressing you, and what is written down now is what you get back
        local now = table.concat(ids_of(yours), " ")
        local same = now == before
        before = now
        if not same or #yours < wore * ENOUGH then
            return
        end
    end
    local skin = {}
    for _, place in PLACES do
        for _, item in Skins.at_place(theirs, place) do
            skin[item.id] = true
        end
    end
    local on_already = false
    for _, item in yours do
        on_already = on_already or skin[item.id] == true
    end
    local collection = if not on_already and #Skins.at_place(yours, FACE) > 0 and #Skins.at_place(theirs, FACE) > 0 then Skins.copy_of(ped) else nil
    if collection == nil or not load(collection) then
        if collection ~= nil then
            Skins.release(collection)
        end
        given_up = true
        Host.log("your skin: not on, because " .. (if on_already then "you wear it already" else "what you wear can't be copied"))
        return
    end
    local ids, list, bare = ids_of(yours), {}, {}
    for _, place in PLACES do
        for _, id in if #Skins.at_place(theirs, place) > 0 then ids_of(Skins.at_place(yours, place)) else {} do
            table.insert(bare, id)
        end
    end
    for id in skin do
        table.insert(list, id)
    end
    own = { ped = ped, who = who, ids = ids, skin = skin, coll = collection, look = nil, stage = "loading yours", at = Game.now, tries = 0 }
    if Host.save(KEPT .. who.name, { before = ids, skin = list, bare = bare, face = ids_of(Skins.at_place(theirs, FACE)) }) == false then
        forget("what you wear could not be written down")
    end
end

-- What you wear, with the dead face, arms, legs and eyes in place of yours.
local function mix(o: Own)
    local collection = Skins.copy_of(o.ped)
    if collection == nil then
        forget("what you wear could not be copied")
        return
    end
    local yours = Skins.wears(o.ped)
    local _, theirs = Skins.someone(o.who.copy, o.ped)
    local face, words, gone = false, {}, {}
    for _, place in PLACES do
        local put = 0
        for _, item in Skins.at_place(theirs, place) do
            put += if Skins.insert(collection, item.id) then 1 else 0
        end
        for _, item in if put > 0 then Skins.at_place(yours, place) else {} do
            Skins.take_out(collection, item.id)
            table.insert(gone, item.id)
        end
        face = face or (place == FACE and put > 0)
        table.insert(words, string.format("%s %d", place, put))
    end
    o.new = collection
    -- The game can throw out clothes that do not go with the new arms.
    for _, id in without(without(ids_of(yours), gone), Skins.things_in(collection)) do
        table.insert(words, id .. (if Skins.insert(collection, id) then " put back" else " fell off"))
    end
    Host.log("your skin: " .. table.concat(words, ", "))
    if not face or not load(collection) then
        forget("the game would not take it")
        return
    end
    o.stage, o.at = "loading skin", Game.now
end

local function wears_it(o: Own, ids: { string }): boolean
    for _, id in ids do
        if o.skin[id] then
            return true
        end
    end
    return false
end

local function all_back(o: Own, words: string)
    if rests[o.who.name] ~= nil then
        Skins.release(rests[o.who.name])
    end
    rests[o.who.name] = o.coll
    settle(o.who.name)
    own = nil
    refused = 0
    Host.log("your skin: " .. words)
end

-- It would not come off for now. The note stays as it is, so that look_for_left goes on from here with a fresh copy, also
-- after a restart.
local function later(o: Own, wait: number, words: string)
    Skins.release(o.coll)
    own = nil
    refused += 1
    next_left = Game.now + wait
    if refused <= REFUSED_LOGGED then
        Host.log("your skin: " .. words)
    end
end

-- Whose body to put it back on: yours, or the new one you got.
local function body(o: Own): string?
    if Game.exists(o.ped) then
        return o.ped
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) and who_is(player) == o.who then
        o.ped = player
        return player
    end
    return nil
end

local function take_off(o: Own)
    o.at = Game.now + EVERY
    local ped = body(o)
    if ped == nil or Game.dead(ped) then
        return -- until you are up again
    end
    local ids = ids_of(Skins.wears(ped))
    if #ids == 0 then
        return
    elseif not wears_it(o, ids) and #without(o.ids, ids) == 0 then
        all_back(o, "off, and all " .. #o.ids .. " things are back")
        return
    elseif not wears_it(o, ids) and o.tries == 0 then
        all_back(o, "the game had dressed you anew, so nothing to take off")
        return
    elseif o.tries >= TRIES and wears_it(o, ids) then
        later(o, REFUSED_WAIT * math.min(refused + 1, 10), "it did not come off, trying again later")
        return
    elseif o.tries >= TRIES then
        all_back(o, string.format("%d of %d things did not come back: %s", #without(o.ids, ids), #o.ids, table.concat(without(o.ids, ids), " ")))
        return
    end
    local loaded
    o.look, loaded = look_of(o.coll, o.look)
    if loaded then
        o.tries, o.waits = o.tries + 1, nil
        put_on(ped, o.look)
        o.at = Game.now + LOOK_AFTER
    elseif Game.now - (o.waits or Game.now) > LOADS then
        later(o, EVERY, "the copy of what you wore is gone, so a new one is made") -- loading a save throws it out
    else
        o.waits = o.waits or Game.now
    end
end

local function go_on(o: Own)
    local want = wanted(o)
    if o.stage == "loading yours" then
        local loaded
        o.look, loaded = look_of(o.coll, o.look)
        if not want then
            forget("you stopped before it was ready")
        elseif loaded then
            mix(o)
        elseif Game.now - o.at > LOADS then
            forget("what you wear did not load in time")
        end
    elseif o.stage == "loading skin" then
        local loaded
        o.new_look, loaded = look_of(o.new :: number, o.new_look)
        if not want or Game.in_vehicle(o.ped) then
            forget("you stopped before it was ready")
        elseif loaded then
            put_on(o.ped, o.new_look)
            Skins.release(o.new :: number)
            o.new = nil
            o.stage, o.at = "putting on", Game.now + LOOK_AFTER
        elseif Game.now - o.at > LOADS then
            forget("it did not load in time")
        end
    elseif o.stage == "putting on" and want then
        if Game.now >= o.at then
            local ids, now, lost = ids_of(Skins.wears(o.ped)), 0, 0
            for _, id in ids do
                now += if o.skin[id] then 1 else 0
            end
            lost = #o.ids - (#ids - now)
            o.stage = if now > 0 then "on" else "take off"
            given_up = given_up or now == 0
            Host.log(string.format("your skin: %s, %d of its things, %d of your %d gone for it", if now > 0 then "on" else "it did not go on", now, lost, #o.ids))
        end
    elseif o.stage == "on" or o.stage == "putting on" then
        if not want then
            o.stage, o.at, o.tries = "take off", 0, 0
        elseif o.stage == "on" and Game.now >= o.at then
            o.at = Game.now + STILL_EVERY
            local ids = ids_of(Skins.wears(o.ped))
            if #ids > 0 and not wears_it(o, ids) then
                agains += 1
                wore, before = #o.ids, ""
                given_up = given_up or agains > AGAIN
                all_back(o, "the game had taken it off after a while, so " .. (if given_up then "it stays off" else "it goes on again"))
            end
        end
    elseif Game.now >= o.at then
        take_off(o)
    end
end

-- You are not the zombie now. The mod may have stopped with the skin on you, or a save may have kept it.
local function look_for_left(player: string)
    local who = who_is(player)
    local kept = if who ~= nil then Host.load(KEPT .. who.name) else nil
    if who == nil or type(kept) ~= "table" or type(kept.before) ~= "table" or type(kept.skin) ~= "table" then
        return
    end
    local skin, now, ids = {}, ids_of(Skins.wears(player)), kept.before
    if #now == 0 then
        return
    end
    for _, id in kept.skin do
        skin[id] = true
    end
    if kept.done then
        -- That was some time ago. Your clothes may have changed since, so only the bare parts come from the note.
        if type(kept.bare) ~= "table" or type(kept.face) ~= "table" or #kept.bare == 0 or #without(kept.face, now) == #kept.face then
            return
        end
        ids = table.clone(kept.bare)
        for _, id in without(now, kept.skin) do
            if table.find(ids, id) == nil then
                table.insert(ids, id)
            end
        end
    end
    local o: Own = { ped = player, who = who, ids = ids, skin = skin, coll = 0, look = nil, stage = "take off", at = 0, tries = 0 }
    if not wears_it(o, now) then
        settle(who.name)
        return
    end
    if refused < REFUSED_LOGGED then
        Host.log("your skin: it was left on, so it comes off now")
    end
    local collection = Skins.copy_of(player)
    if collection == nil then
        return
    end
    for _, id in Skins.things_in(collection) do
        if table.find(o.ids, id) == nil then
            Skins.take_out(collection, id)
        end
    end
    for _, id in without(o.ids, Skins.things_in(collection)) do
        Skins.insert(collection, id)
    end
    if load(collection) then
        o.coll = collection
        own = o
    else
        Skins.release(collection)
    end
end

Events.on("tick", function()
    if own ~= nil then
        go_on(own)
    elseif Game.now >= next_try then
        next_try = Game.now + EVERY
        if wanted(nil) then
            if not given_up then
                begin((Zombies.you or YourSkin.guest).ped)
            end
        elseif Game.now >= next_left then
            next_left = Game.now + LEFT_EVERY
            local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
            if Game.exists(player) and not Game.dead(player) then
                look_for_left(player)
            end
        end
    end
end)

Events.on("ended", function()
    given_up, agains = false, 0
end)

Events.on("unload", function()
    local o = own
    own = nil
    if o == nil or o.stage == "loading yours" or o.stage == "loading skin" then
        if o ~= nil then
            settle(o.who.name)
        end
        return
    end
    -- No time to look what came of it, so the note stays: the next start checks. The copy stays loaded for the same reason.
    if Game.exists(o.ped) and not Game.dead(o.ped) and Game.valid(o.look) then
        put_on(o.ped, o.look)
    end
end)

return YourSkin
end

parts["base/furniture"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout: the furniture there is for a base. See base/furnish.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")

-- Group, name, and the objects to flip through. With `wall` it hangs on one.
local KINDS: { { any } } = {
    { "Seats", "Sofa", "sofa_02a_3s sofa_08a_2s sofa_11a_3s sofa_21a_2s sofa_28a_3s sofa_34a_2s sofa_41a_2s rub_sofa_01a" },
    { "Seats", "Corner sofa", "sofa_38a_l sofa_38b_l sofa_corner_01a sofa_corner_02a sofa_ratan_corner_01a" },
    { "Seats", "Armchair", "chair_arm_06a chair_arm_10a chair_arm_14a chair_arm_19a chair_leather_02a chair_rocking_01a sofa_33a_1s" },
    { "Seats", "Chair", "chair_wood_01a chair_wood_06a chair_modern_01a chair_modern_09a chair_metal_01a chair_dated_01a chair_wicker_01a" },
    { "Seats", "Stool", "chair_stool_01a chair_stool_05a chair_stool_10a chair_stool_16a chair_stool_24a chair_stool_42a" },
    { "Seats", "Camping chair", "chair_camping_01a chair_camping_02a chair_deck_01a chair_fold_01a chair_plastic_01a chair_canvas_01a" },
    { "Seats", "Lounger", "lounger_01a lounger_03a lounger_08a lounger_16a lounger_23a lounger_bed_02a" },
    { "Seats", "Bench", "bench_wood_01b bench_garden_01a bench_01a bench_05a bench_int_03a" },
    { "Tables", "Coffee table", "table_coffee_01a table_coffee_03a table_coffee_09a table_coffee_16a table_coffee_26a table_coffee_34a" },
    { "Tables", "Side table", "table_side_11a table_side_15a table_side_small_01a table_side_small_05a table_side_small_09a table_side_small_14a" },
    { "Tables", "Dining table", "table_dining_02a table_dining_04a table_dining_06a table_dining_09a table_dining_20a table_01a" },
    { "Tables", "Picnic table", "table_picnic_01a table_picnic_03a table_picnic_06a table_garden_03a table_plastic_01a table_barrel_01a" },
    { "Tables", "Desk", "desk_metal_01a desk_office_10a desk_office_12a table_console_02a table_dressing_01a" },
    { "Tables", "Games table", "pool_table_01a table_tennis_01a" },
    { "Tables", "Fridge", "fridge_01a fridge_02a bar_fridge_01a fridge_half_01a fridge_chest_01a" },
    { "Tables", "Grill", "bbq_01a bbq_03a bbq_05a bbq_07a bbq_smoker_01a charcoal_bbq_fireking_01a" },
    { "Tables", "Cooler", "ice_cooler_01a watercooler_01a champagne_cooler_01a" },
    { "Tables", "On the counter", "microwave_01a coffee_machine_02a kettle_01a blender_01a camping_stove_01a grill_sandwich_01a" },
    { "Room", "Bed", "bed_queen_01a bed_ky35_hse1b_01a mattress_double_02a rub_mattress_01a" },
    { "Room", "Tent", "camping_tent_s_01a camping_tent_l_01b homeless_tent_01a homeless_tent_03a" },
    { "Room", "Drawers", "cabinet_drawers_01a cabinet_drawers_04a drawers_unit_01a drawers_mini_02a drawer_plastic_02a" },
    { "Room", "Shelf", "shelf_book_01a shelf_book_02a shelf_metal_01a shelf_storage_01a shelf_plastic_01a int_storage_shelf_01a" },
    { "Room", "Locker", "ld_gunlocker_01a locker_02b tool_topchest_01a rob_safe_reinforced_medium_01a ammo_crate_02a" },
    { "Room", "Cushion", "cushion_02a cushion_03a cushion_04a cushion_05a bedpillow_01b" },
    { "Room", "Floor lamp", "light_floor_01a light_floor_lamp_01a light_floor_arc_01a light_floor_torchiere_05a light_floor_club_shade_02a" },
    { "Room", "Table lamp", "light_table_01a light_table_box_01a light_table_liquid_lamp_01a light_table_urn_02a light_globe_lamp_01a light_pineapple_lamp_01a" },
    { "Room", "Lantern", "light_lantern_01b light_glass_candle_lantern_01a light_garden_01a garden_light_01a floorlight_patio_01a" },
    { "Room", "Candles", "candles_01a candles_03a lamp_candle_01a lamp_salt_01a candle_voodoo_01a" },
    { "Fun", "Television", "tv_01a tv_03a tv_05a tv_08b tv_10a rub_tv_01a" },
    { "Fun", "Music", "stereo_02a stereo_03a speaker_portable_01a speaker_01a radio_01a guitar_amp_02a" },
    { "Fun", "Instrument", "guitar_electric_01a guitar_electric_02a drum_kit_01a piano_keyboard_02a" },
    { "Fun", "Workout", "punching_bag_01a gym_treadmill_01a exercise_bike_01a gym_rack_power_01a dumbbell_01a gym_mat_01a" },
    { "Fun", "Inflatable", "inflatable_flamingo_01a inflatable_alligator_01a inflatable_turtle_01a inflatable_weiner_01a" },
    { "Fun", "Sculpture", "art_sculpture_01a art_sculpture_01b art_sculpture_01c globe_01a excon_halloween_skull_xl_01a" },
    { "Fun", "Clutter", "books_01a books_03a fishing_tacklebox_01a dog_bed_01a cup_mug_usflag_01a clock_grandfather_01a" },
    { "Garden", "Garden figure", "garden_ornament_flamingo_01a gnome_01a gnome_02a gnome_03a garden_ornament_mushroom_01a garden_ornament_windmill_01a" },
    { "Garden", "Parasol", "parasol_beach_01a parasol_beach_02a parasol_beach_03a parasol_01a parasol_05a" },
    { "Garden", "Pot", "pot_01c pot_02b pot_03a pot_roman_01a pot_roman_02a" },
    { "Garden", "Barrel", "barrel_wood_01a barrel_metal_01a barrel_brazier_01a barrel_plastic_01a" },
    { "Garden", "Crate", "crate_wood_02a crate_wood_05a crate_plastic_01a crate_beer_pisswasser_01a crate_plastic_vinyl_01a" },
    { "Garden", "Sandbags", "sandbag_01b sandbag_01c sandbag_01d" },
    { "Walls", "Picture", "house_wallart_03a house_wallart_06b house_wallart_10b house_wallart_13a house_wallart_15a house_wallart_18a", wall = true },
    { "Walls", "Neon sign", "sign_neon_cocktail_01a sign_neon_open_02a sign_neon_patriot_01a sign_neon_benedict_01a", wall = true },
    { "Walls", "Wall clock", "clock_wall_01a clock_wall_01b clock_wall_ecola_01a orn_fish_02a", wall = true },
    { "Walls", "Wall lamp", "light_sconce_barn_01a light_sconce_box_03a light_sconce_shade_05a light_sconce_tube_03a", wall = true },
}
local PREFIX = "prop_am_"

local Furniture = { kinds = KINDS }

local sizes: { [string]: any } = {}

local function valid(name: string): string?
    local model = PREFIX .. name
    return if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then model else nil
end

function Furniture.models(kind: any): { string }
    if kind.models == nil then
        kind.models = {}
        for _, name in string.split(kind[3], " ") do
            table.insert(kind.models, valid(name))
        end
    end
    return kind.models
end

function Furniture.kind(model: string): any
    for _, kind in KINDS do
        if table.find(Furniture.models(kind), model) ~= nil then
            return kind
        end
    end
    return nil
end

function Furniture.name(model: string): string
    local kind = Furniture.kind(model)
    return if kind ~= nil then kind[2] else "Something"
end

-- The box around it, known once it is loaded.
function Furniture.size(model: string): any
    local size = sizes[model]
    if size == nil then
        local low, high = buffer.create(16), buffer.create(16)
        Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", Host.model_hash(model), low, high)
        size = { buffer.readf32(low, 0), buffer.readf32(low, 4), buffer.readf32(low, 8), buffer.readf32(high, 0), buffer.readf32(high, 4), buffer.readf32(high, 8) }
        if size[6] - size[3] > 0 then
            sizes[model] = size
        end
    end
    return size
end

return Furniture
end

parts["core/trial"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Test runs: any mode, started at any point, with short timers and nothing that counts for good. And the guided
-- test, which sets up one thing after the other, asks whether it worked, and writes the answers down.
--
-- What there is to jump to comes from each mode, in `trial`:
--
--   settings  what a test run puts in place of the player's own settings, by key
--   steps     a list of:
--               name   for the panel, and for trial_checks.luau
--               run    (player, try): sets it up. It is called again and again, with try 1, 2, 3 and so on,
--                      until it returns true; or false and why it cannot be done. Travel is waited for
--               needs  the name of the step that has to come before it (optional)
--               have   () whether that one is not needed, because the game is past it (optional)
--   win, lose (player): end it that way (optional)
--
-- The questions are in trial_checks.luau.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/joined_base")("core/rules")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Stage = require("@/core/joined_base")("ui/stage")
local Travel = require("@/core/joined_2")("core/travel")
local UseKey = require("@/core/joined_2")("core/use_key")
local Zombies = require("@/core/zombies")

local Trial = {}

Trial.version = require("@/version").number -- goes on the report. What did not work in an older version is asked again

local TAB = "Test modes"
local START, WIN, LOSE = "From the start", "Win it", "Lose it"
local EVERYTHING = "Everything"
local THINK_EVERY = 0.25
local TOO_LONG = 40.0 -- seconds for one step
local WAITS = 10.0 -- seconds until it says what it is waiting for
local CARD_X, CARD_Y, CARD_W, CARD_H = 24, 124, 660, 214

type Step = {
    name: string,
    run: (string, number) -> (boolean?, string?),
    needs: string?,
    have: (() -> boolean)?,
}
type Check = { group: string, mode: string?, stage: string?, ask: string, id: string }

local cfg = Settings.values
local kit = Host.screens

local on = false -- a test run is going on
local wanted: string? = nil -- the mode that is about to start as one
local queue: { Step } = {} -- what is still to be set up
local tries = 0
local told = false
local since = 0.0 -- when the step at hand began
local problem: string? = nil -- why the last one could not be set up
local last_step = 0 -- its number among the steps of the mode
local next_think = 0.0
local again = 0 -- how often the last one was tried once more

local checks: { Check } = {}
local groups: { string } = {}
type Answer = { says: string, about: string?, version: number? }
local answers: { [string]: Answer } = {}
local older: { [string]: Answer } = {} -- what did not work or was skipped before an update, until it is asked again
local guide: { list: { Check }, at: number, asking: boolean }? = nil

local function name_of(): string?
    local mode = Outbreak.mode :: any
    return if on and mode ~= nil and Outbreak.phase ~= "off" then mode.name else nil
end

local function trial_of(name: string): any
    local mode = Outbreak.called(name)
    return if mode ~= nil then mode.trial else nil
end

-- Jumping ------------------------------------------------------------------------------------------------

local function find_step(trial: any, name: string): (Step?, number)
    if name == WIN or name == LOSE then
        local ending = if name == WIN then trial.win else trial.lose
        if ending == nil then
            return nil, 0
        end
        return {
            name = name,
            run = function(player, try)
                if try == 1 then
                    if Outbreak.phase ~= "off" then
                        Outbreak.phase = "active" -- or there would be no scorecard
                    end
                    ending(player)
                end
                return Outbreak.phase == "off"
            end,
        },
            0
    end
    for i, step in trial.steps do
        if step.name == name then
            return step, i
        end
    end
    return nil, 0
end

local function set_up(mode: string, stage: string?)
    table.clear(queue)
    tries, since, problem = 0, Game.now, nil
    local trial = trial_of(mode)
    if trial == nil or stage == nil or stage == START then
        return
    end
    local step, number = find_step(trial, stage)
    last_step = if number > 0 then number else last_step
    while step ~= nil do
        table.insert(queue, 1, step)
        step = if step.needs ~= nil then (find_step(trial, step.needs)) else nil
    end
end

-- Goes to this point of a mode. A test run of the same mode that is going on carries on from where it is.
function Trial.go(mode: string, stage: string?)
    if name_of() ~= mode or stage == nil or stage == START then
        wanted = mode
        last_step = 0
        Outbreak.play(mode)
    end
    set_up(mode, stage)
end

-- The one after the last one.
function Trial.next()
    local name = name_of()
    local trial = if name ~= nil then trial_of(name) else nil
    if name == nil or trial == nil then
        Notices.say("Start a test run first")
        return
    end
    if problem == nil or again >= 2 then
        again = 0
    else
        again += 1
    end
    local step = trial.steps[if again > 0 then math.max(1, last_step) else last_step + 1]
    if step == nil then
        Notices.say("That was the last stage. Pick Win it or Lose it to see the end")
        return
    end
    Notices.say((if again > 0 then "Once more: " else "Next: ") .. step.name)
    Trial.go(name, step.name)
end

local function hold_rules()
    Rules.force(if on and cfg.test_safe then { bite_damage = 0, harmless = true } else {})
end

Events.on("starting", function()
    local mode = Outbreak.mode :: any
    on = wanted ~= nil and mode ~= nil and mode.name == wanted
    wanted = nil
    Score.practice = on
    if on then
        since = Game.now
        local trial = trial_of(mode.name)
        Settings.fix(if cfg.test_short and trial ~= nil then trial.settings or {} else {})
        hold_rules()
        Host.log("this is a test run")
    end
end)
local function release()
    if on then
        on = false
        Settings.fix({})
        hold_rules()
    end
end
Events.on("ended", release)
Events.on("unload", release)
Events.on("result", function(result)
    result.practice = Score.practice
    if Score.practice then
        result.stays = 40 -- time enough to answer a question about it
    end
end)

local function fail(why: string)
    problem = why
    table.clear(queue)
    Host.log("test: not set up: " .. why)
    if guide == nil then
        Notices.say(why)
    end
end

-- One go at the step at hand.
local function work(player: string)
    local step = queue[1]
    if step == nil or wanted ~= nil or Travel.busy() then
        return
    elseif Outbreak.phase == "off" and step.name ~= WIN and step.name ~= LOSE then
        fail("The mode ended before that")
        return
    end
    if tries == 0 then
        since, told = Game.now, false
        if #queue > 1 and step.have ~= nil and step.have() then
            table.remove(queue, 1)
            return
        end
    end
    tries += 1
    local ran, done, why = pcall(step.run, player, tries)
    if not ran then
        fail("Something went wrong: " .. tostring(done))
    elseif done then
        Host.log("test: " .. step.name)
        table.remove(queue, 1)
        tries = 0
    elseif why ~= nil then
        fail(why)
    elseif Game.now - since > WAITS and not told then
        told = true
        Notices.say("Still waiting for somebody to turn up. It goes faster where people are")
    elseif Game.now - since > TOO_LONG then
        fail(step.name .. " took too long")
    end
end

-- The guided test ------------------------------------------------------------------------------------------

local function id_of(group: string, stage: string?, ask: string): string
    return string.format("%s / %s / %s", group, stage or START, string.sub(ask, 1, 24))
end

local function save()
    Host.save("trial_answers", { version = Trial.version, answers = answers, older = older })
end

local function count(says: string): number
    local n = 0
    for _, check in checks do
        local answer = answers[check.id]
        n += if answer ~= nil and answer.says == says then 1 else 0
    end
    return n
end

-- What was going on, for the report.
local function facts(): string
    local mode = Outbreak.mode :: any
    local words = if mode == nil or Outbreak.phase == "off" then "not running" else string.format("%s: %s, %d zombies", mode.name, mode.status(), #Zombies.list)
    local x, y, z = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if x ~= nil then
        words ..= string.format(", at %.0f %.0f %.0f", x, y, z)
    end
    return if problem ~= nil then words .. ", not set up: " .. problem else words
end

local function characters(): string
    local here, missing = 0, {}
    for _, name in Outbreak.called("Testing").trial.characters do
        for _, model in { Kinds.model_for(name), Kinds.model_for(name .. " Real") } do
            if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
                here += 1
            else
                table.insert(missing, model)
            end
        end
    end
    return string.format("characters: %d in the game%s", here, if #missing > 0 then ", missing " .. table.concat(missing, ", ") else "")
end

-- Writes every answer to vise.log and shows how it went.
function Trial.report()
    local yes, no, skipped = count("yes"), count("no"), count("skipped")
    Host.log(string.format("===== TEST REPORT, version %d =====", Trial.version))
    Host.log(string.format("report: %d yes, %d no, %d skipped, %d not asked yet", yes, no, skipped, #checks - yes - no - skipped))
    if Outbreak.called("Testing") ~= nil then
        Host.log("report: " .. characters())
    end
    local wrong = {}
    for _, says in { "no", "skipped", "yes" } do
        for _, check in checks do
            local answer = answers[check.id]
            if answer ~= nil and answer.says == says then
                Host.log(string.format("report: %s%s | %s | %s | %s%s", string.upper(says), if answer.version ~= Trial.version then " (version " .. tostring(answer.version) .. ")" else "", check.group, check.stage or START, check.ask, if answer.about ~= nil then " | " .. answer.about else ""))
                if says == "no" and wrong[#wrong] ~= check.group then
                    table.insert(wrong, check.group)
                end
            end
        end
    end
    for _, check in checks do
        local answer = older[check.id]
        if answer ~= nil then
            Host.log(string.format("report: %s in version %s, not asked again yet | %s | %s | %s%s", string.upper(answer.says), tostring(answer.version), check.group, check.stage or START, check.ask, if answer.about ~= nil then " | " .. answer.about else ""))
        end
    end
    Host.log("===== END OF THE REPORT =====")
    local stats: { any } = { { "It works", yes }, { "It does not", no }, { "Skipped", skipped }, { "Not asked yet", #checks - yes - no - skipped } }
    for i = 1, math.min(4, #wrong) do
        table.insert(stats, { "Look at", wrong[i] })
    end
    Events.fire("show_card", { title = "Test report", line = "All of it is in vise.log", stats = stats, best_label = "", best = "Now send vise.log", new_best = false, stays = 30, again = true })
end

local function ask_next()
    local g = guide :: any
    g.at += 1
    g.asking = false
    local check = g.list[g.at]
    if check == nil then
        guide = nil
        if on then
            Outbreak.finish("That was the last question. Thank you")
        end
        Trial.report()
        return
    end
    if check.mode ~= nil then
        if name_of() == check.mode and (check.stage == nil or check.stage == START) then
            set_up(check.mode, nil) -- it is on already
        else
            Trial.go(check.mode, check.stage)
        end
    else
        table.clear(queue)
        problem = nil
    end
end

local function answer(says: string)
    local g = guide :: any
    local check: Check = g.list[g.at]
    answers[check.id] = { says = says, about = if says == "yes" and problem == nil then nil else facts(), version = Trial.version }
    older[check.id] = nil
    Host.log(string.format("test: %s | %s | %s | %s", string.upper(says), check.group, check.stage or START, facts()))
    save()
    ask_next()
end

function Trial.guide()
    if guide ~= nil then
        guide = nil
        Notices.say("The guided test has stopped. Start it again to go on from here")
        return
    end
    local list = {}
    for _, check in checks do
        if answers[check.id] == nil and (cfg.guide_what == EVERYTHING or cfg.guide_what == check.group) then
            table.insert(list, check)
        end
    end
    if #list == 0 then
        Notices.say("Every question here has an answer. Start over to ask them again")
        return
    end
    guide = { list = list, at = 0, asking = false }
    ask_next()
end

function Trial.forget()
    for _, check in checks do
        if cfg.guide_what == EVERYTHING or cfg.guide_what == check.group then
            answers[check.id] = nil
            older[check.id] = nil
        end
    end
    save()
    Notices.say("Answers cleared: " .. cfg.guide_what)
end

Events.on("tick", function()
    if (guide ~= nil or on) and (kit == nil or not kit.busy()) then
        local g = guide
        if g ~= nil and g.asking then
            local says = if Host.key_pressed(cfg.yes_key) then "yes" elseif Host.key_pressed(cfg.answer_no_key) then "no" elseif Host.key_pressed(cfg.answer_skip_key) then "skipped" else nil
            if says ~= nil then
                answer(says)
                return
            end
        elseif g == nil and Host.key_pressed(cfg.answer_skip_key) then
            Trial.next()
        end
    end
    if Game.now < next_think then
        return
    end
    next_think = Game.now + THINK_EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    work(player)
    local g = guide
    if g ~= nil and not g.asking and #queue == 0 and wanted == nil and not Travel.busy() then
        g.asking = true
    end
end)

if kit ~= nil then
    Stage.hud(function()
        Stage.card_ends = 0
        if kit.busy() or (guide == nil and not on) then
            return
        end
        local g = guide
        if g == nil then
            kit.draw.rect(CARD_X, CARD_Y, 300, 36, Look.INK)
            kit.draw.text(if #queue > 0 then "TEST: getting there" else "TEST RUN   " .. cfg.answer_skip_key .. " next stage", CARD_X + 14, CARD_Y + 6, { size = 20, face = "bold", color = Look.CREAM })
            return
        end
        local check = g.list[g.at]
        if check == nil then
            return
        end
        Stage.card_ends = CARD_Y + CARD_H
        kit.draw.rect(CARD_X, CARD_Y, CARD_W, CARD_H, Look.INK)
        kit.draw.rect(CARD_X + 6, CARD_Y + 6, CARD_W - 12, CARD_H - 12, Look.CREAM)
        kit.draw.text(string.format("%s, %d of %d", check.group, g.at, #g.list), CARD_X + 24, CARD_Y + 18, { size = 22, face = "heavy", color = Look.RED })
        kit.draw.text(if g.asking then (string.gsub(check.ask, "{do it}", UseKey.name())) else "Getting it ready", CARD_X + 24, CARD_Y + 50, { size = 25, face = "bold", color = Look.INK, wrap = CARD_W - 48 })
        if g.asking then
            kit.draw.text(string.format("%s yes   %s no   %s skip", cfg.yes_key, cfg.answer_no_key, cfg.answer_skip_key), CARD_X + 24, CARD_Y + CARD_H - 48, { size = 26, face = "heavy", color = Look.TEAL })
            if problem ~= nil then
                kit.draw.text("not set up", CARD_X + CARD_W - 24, CARD_Y + CARD_H - 44, { size = 20, face = "bold", color = Look.RED, align = "right" })
            end
        end
    end)
end

-- Whether there is still something being set up.
function Trial.busy(): boolean
    return #queue > 0 or wanted ~= nil or Travel.busy()
end

-- Whether a guided test is on, and what it asks now.
function Trial.asking(): any
    local g = guide
    return if g ~= nil and g.asking then g.list[g.at] else nil
end

-- The panel ------------------------------------------------------------------------------------------------

-- Puts what there is to jump to in the picked mode in the list.
local function list_stages(options: { string })
    table.clear(options)
    table.insert(options, START)
    local trial = trial_of(cfg.test_mode)
    if trial ~= nil then
        for _, step in trial.steps do
            table.insert(options, step.name)
        end
        for _, ending in { WIN, LOSE } do
            if (if ending == WIN then trial.win else trial.lose) ~= nil then
                table.insert(options, ending)
            end
        end
    end
end

-- Takes the answers from an earlier session. After an update, what worked stays answered, and the rest is asked
-- again.
function Trial.recall(saved: any)
    for _, list in if type(saved) == "table" then { saved.older or {}, saved.answers or {} } else {} do
        for id, answer in list do
            if type(answer) == "table" and type(answer.says) == "string" then
                answer.version = answer.version or saved.version
                if answer.version == Trial.version or answer.says == "yes" then
                    answers[id] = answer
                else
                    older[id] = answer
                end
            end
        end
    end
end

local function read_checks()
    local fine, listed = pcall(require("@/core/joined_base"), "trial_checks")
    local list = if fine and type(listed) == "table" then listed :: any else {}
    if not fine then
        Host.problem("trial_checks.luau is broken: " .. tostring(listed))
    end
    local testing = Outbreak.called("Testing")
    local all = if testing ~= nil then table.clone(testing.trial.checks) else {}
    table.move(list, 1, #list, #all + 1, all)
    for _, entry in all :: any do
        local check: Check = { group = entry.group, mode = entry.mode, stage = entry.stage, ask = entry.ask, id = id_of(entry.group, entry.stage, entry.ask) }
        if check.mode ~= nil and not Outbreak.has(check.mode) then
            continue
        end
        table.insert(checks, check)
        if not table.find(groups, check.group) then
            table.insert(groups, check.group)
        end
    end
    Trial.recall(Host.load("trial_answers"))
end

-- Call once, after the modes have loaded.
function Trial.build()
    read_checks()
    local names = {}
    for _, entry in Outbreak.modes do
        if select(2, Outbreak.has(entry.name)) and entry.name ~= "Testing" then
            table.insert(names, entry.name)
        end
    end
    if #names == 0 then
        return
    end
    local what = table.clone(groups)
    table.insert(what, 1, EVERYTHING)
    Settings.action({
        tab = TAB,
        key = "guide_start",
        label = function()
            return if guide == nil then "Guided test" else "Stop the guided test"
        end,
        help = "Sets up one thing after the other and asks if it works. You can stop at any time and go on later.",
        run = Trial.guide,
        closes = true,
    })
    Settings.choice({ tab = TAB, key = "guide_what", label = "Questions about", help = "What the guided test goes through.", default = EVERYTHING, options = what })
    Settings.info({
        tab = TAB,
        key = "guide_done",
        label = "Answered",
        help = "Kept until you start over, also when you close the game.",
        has_help = true,
        text = function()
            return string.format("%d of %d, %d no", count("yes") + count("no") + count("skipped"), #checks, count("no"))
        end,
    })
    Settings.action({ tab = TAB, key = "guide_report", label = "Write the report", help = "Puts all your answers in vise.log, next to the game. Send that file.", run = Trial.report, closes = true })
    Settings.choice({ tab = TAB, key = "test_mode", label = "Mode", help = "For a test run of your own. Nothing in it counts for best scores or unlocks.", default = names[1], options = names })
    local options = { START }
    Settings.choice({ tab = TAB, key = "test_stage", label = "Go to", help = "Where in that mode. The way there is skipped.", default = START, options = options })
    Settings.action({
        tab = TAB,
        key = "test_go",
        label = "Go there",
        help = "Starts the mode when it is not on yet. In a test run, the skip key goes to the next stage.",
        run = function()
            Trial.go(cfg.test_mode, cfg.test_stage)
        end,
        closes = true,
    })
    Settings.switch({ tab = TAB, key = "test_short", label = "Short distances and timers", help = "Off uses your own settings. From the next start.", default = true })
    Settings.switch({ tab = TAB, key = "test_safe", label = "Nothing bites through", help = "Bites, infection and powers do nothing to you or yours in a test run. In a mission once you skip a part of it.", default = true })
    Settings.action({ tab = TAB, key = "guide_forget", label = "Start over", help = "Forgets the answers about what is picked above.", run = Trial.forget })
    Settings.choice({ tab = "Keys", key = "yes_key", label = "Test: it works", help = "Only while the guided test asks you something.", default = "Y", options = { "Y", "U", "J" } })
    -- These two got new names in version 27: N and K were saved as their old defaults, and those are the horn and a camera key.
    Settings.choice({ tab = "Keys", key = "answer_no_key", label = "Test: it does not", help = "Only while the guided test asks you something.", default = "P", options = { "P", "L", "N" } })
    Settings.choice({ tab = "Keys", key = "answer_skip_key", label = "Test: skip", help = "Skips a question. In a test run of your own it goes to the next stage.", default = "O", options = { "O", "I", "K" } })
    list_stages(options)
    Settings.on_change("test_mode", function()
        Settings.set("test_stage", START)
        list_stages(options)
    end)
    Settings.on_change("test_safe", hold_rules)
end

return Trial
end

parts["core/skins"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Real colored skin for ordinary zombies, and rotten skin for the gruesome ones. The game cannot paint a person, but the characters setup makes people
-- with colored skin on the player's own PC. This takes the face, hands and legs of one of those and puts them on
-- the zombie, which keeps its own clothes and hair. addons/sick_skin.luau makes a glow for whoever this
-- cannot help: players without the setup, and a zombie the game refuses to change.
--
-- One step a frame at most, and one zombie at a time.

local Colors = require("@/core/joined_base")("core/colors")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")

-- What is swapped: the slots of an outfit, in the numbers the game uses. Hands and legs have no name that it knows.
-- "head" would be wrong for the face: the eyes and one more piece answer to that too.
local FACE = "face"
local EYES = "eyes"
local PLACES = { FACE, "hands", "legs", EYES }
local BARE = "other skin" -- in case the numbers for hands and legs get no answer: skin that is no part of a head
local HEADS_OWN = { "head", "eyes", "hair", "teeth" }
local SLOTS: { [string]: number } = { [FACE] = Host.hash("heads"), hands = 0x3817131D, legs = 0x44925BFD, [EYES] = Host.hash("eyes") }
local NO_ITEM = "0x0000000000000000"
local MOST_ITEMS = 64
local ROTTEN = "rot"
local AWAY = { 18.0, 32.0, 50.0 } -- metres from you, where the one to copy waits unseen; further off when you are indoors
local STREET_WITHIN = 90.0
local DRESSES = 2.0 -- seconds before its clothes can be read
local LOOK_AGAIN = 1.0
local SHOW_AFTER = 5.0 -- seconds; the game may not dress someone who cannot be seen
local NOT_COMING = 9.0
local LOADS = 15.0 -- seconds a new look gets to load
local CHECK_AFTER = 1.0
local OWN_LOADS = 2.0 -- seconds its own outfit gets for that at most
local FAR = 60.0 -- metres; nobody sees it from further off
local SEARCH_EVERY = 0.25
local GIVE_UP = 3 -- zombies in a row that would not change
local REFUSED_MOST, REFUSED_WAITS = 3, 4.0 -- how often one is tried, and the seconds in between

Settings.switch({ tab = "Colors", key = "real_skin", label = "Color their skin", help = "Needs the characters setup. Without it they glow in their color. Also for the Gruesome look.", default = true })

Settings.number({ tab = "Testing", key = "outfits_kept", label = "Outfits of the dead kept loaded", help = "For finding out what slows the game down. 60 is as in 92d.", unit = "", default = 12, min = 0, max = 60, step = 1, presets = { 0, 12, 60 } })

Settings.switch({ tab = "Colors", key = "dead_eyes", label = "Gruesome eyes too", help = "Clouded for those who walk, red for runners.", default = true })

local NOBODY, RUNNERS, EVERYONE = "Nobody", "Only runners", "Everyone"
Settings.choice({ tab = "Colors", key = "torn_clothes", label = "Gruesome torn clothes", help = "Who gets them. The others keep what they wear, and so do cops.", default = RUNNERS, options = { NOBODY, RUNNERS, EVERYONE } })
if Host.load("worn_clothes") == false and Host.load("torn_clothes") == nil then -- the switch it was before
    Settings.set("torn_clothes", NOBODY)
end

-- The skins are of a standard build, and they come with a body of that build. Clothes cut for a heavier body stand off it
-- like a tube. So those who are built differently keep their own body and clothes, and only their eyes change.
local EVERYONE_GETS_IT, WHERE_IT_FITS, ONLY_EVOLVED = "Everyone", "Where it fits", "Only the evolved"
Settings.choice({ tab = "Colors", key = "skin_body", label = "New skin on the body", help = "Where it fits: heavier people keep their own body until they evolve. Only the evolved: everyone does. For the Gruesome look.", default = WHERE_IT_FITS, options = { WHERE_IT_FITS, ONLY_EVOLVED, EVERYONE_GETS_IT } })
local OTHER_BUILD = {
    "x_aa_fitness_sport_xxl_mid_00", "x_aa_genpoprural_casual_xxl_low_00", "x_aa_genpoprural_casual_xxl_mid_00",
    "x_aa_mudpark_casual_heavy_mid_00", "x_aa_tourist_casual_xxl_low_00", "x_aa_tourist_swim_xxl_low_00",
    "x_aa_tourist_swim_xxl_mid_00", "x_aa_touristbeachwear_casual_xxl_low_00", "x_aa_trailerpark_casual_xxl_low_00",
    "y_aa_touristglam_sexy_heavy_mid_00", "y_aa_touristglam_casual_heavy_mid_00", "x_aa_promotergirl_swim_athletic_mid_00",
    "y_aa_localsexy_swim_athletic_mid_00", "y_aa_touristsexy_swim_athletic_mid_00",
}
local other_build: { [string]: string } = {} -- their names, by what the game calls them

local function model_of(ped: string): string
    if next(other_build) == nil then
        for _, name in OTHER_BUILD do
            for _, sex in { "a_f_", "a_m_" } do
                other_build[string.upper(tostring(Host.model_hash(sex .. name)))] = sex .. name
            end
        end
    end
    return string.upper(tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)))
end

type Item = { id: string, tags: { [string]: boolean } }
type Source = {
    state: string, -- "coming", "dressing", "ready" or "none"
    ped: string?,
    since: number,
    look_at: number,
    seen: boolean,
    items: { Item },
    spare: { [string]: { string } }, -- its own hair and shoes, by kind
    held: string?, -- what keeps its clothes loaded
}
type Job = { z: any, ped: string, name: string, collection: number, look: string?, since: number, repair: number, must: { string }?, mark: string }
type Check = { z: any, ped: string, name: string, mark: string, item: string, at: number, wants: { string }, must: { string }, repair: number }

-- Clothes, by the names of their slots. The game answers to these words.
local KINDS = {
    top = { "tshirts", "shirts", "tanktops", "sweatshirts", "hoodies", "jackets", "basetops", "gilets", "vests", "vest" },
    dress = { "dress", "fullbody" },
    bottom = { "pants", "shorts", "skirts", "basebottoms" },
    shoes = { "shoes", "boots" },
    hair = { "hair" },
}
local SMALL_PIECE = "0x44E21C90" -- ids that start with this can be anything; all others seen so far were clothes

local cfg = Rules.values
local spawner = Host.new_spawner()
local sources: { [string]: Source } = {}
local tags: { [string]: { [string]: boolean } } = {}
local kinds: { [string]: string } = {} -- top, bottom, dress, shoes or hair, for the things that are known
local rags = 0
local done: { [any]: { ped: string, name: string, fine: boolean?, again: number? } } = {} -- `fine` is nil until it was checked
local refused: { [any]: number } = {} -- how often the game would not take a skin's things for this one, which can pass
local holding: { [string]: { request: string?, since: number } } = {} -- by body: what keeps its own outfit loaded
local job: Job? = nil
local check: Check? = nil
local failed = 0 -- in a row
local gave_up = false
local next_search = 0.0
local told_missing = false
local told_no_spot = false

local Skins = {}

function Skins.wanted(z: any): boolean
    return (z.gruesome and not (z.evolved and cfg.sculpted_runners)) or z.color ~= nil
end

-- Outfits -----------------------------------------------------------------------------------------

local function release(collection: number)
    Game.call("MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", collection)
end

-- The game does not say what an item is for. So it goes in a collection of its own, and whether the game takes it
-- out again as a face tells.
local function answers_to(item: string, tag: string | number): boolean
    local collection = Game.call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if collection == nil then
        return false
    end
    local taken = Game.call("MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "i32,u64->b", collection, item) == true
        and Game.call("MISC::_REMOVE_OUTFIT_COLLECTION_ITEMS_WITH_TAG", "i32,u32->b", collection, if type(tag) == "string" then Host.hash(tag) else tag) == true
    release(collection)
    return taken
end

local function tags_of(item: string): { [string]: boolean }
    if tags[item] ~= nil then
        return tags[item]
    end
    local out = {}
    for _, place in PLACES do
        out[place] = answers_to(item, SLOTS[place])
    end
    if not (out[FACE] or out.hands or out.legs) and answers_to(item, "skin") then
        out[BARE] = true
        for _, tag in HEADS_OWN do
            out[BARE] = out[BARE] and not answers_to(item, tag)
        end
    end
    tags[item] = out
    return out
end

local function worn_things(collection: number): { string }
    local ids = {}
    for i = 0, MOST_ITEMS - 1 do
        local id = Game.call("VISE::_GET_OUTFIT_COLLECTION_ITEM", "i32,i32->u64", collection, i)
        if type(id) ~= "string" or id == NO_ITEM then
            break
        end
        table.insert(ids, id)
    end
    return ids
end

local function is_woman(ped: string): boolean
    return Game.call("PED::IS_PED_MALE", "h->b", ped) ~= true
end

local function worn_ids(ped: string): { string }
    local ids = {}
    local collection = Game.call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if collection == nil then
        return ids
    end
    if Game.call("MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", ped, collection) == true then
        ids = worn_things(collection)
    end
    release(collection)
    return ids
end

local function wears(ped: string): { Item }
    local items = {}
    for _, id in worn_ids(ped) do
        table.insert(items, { id = id, tags = tags_of(id) })
    end
    return items
end

-- Finds out which things in a collection are clothes, and empties it of those.
local function sort_out(collection: number, ids: { string })
    local left = ids
    for kind, words in KINDS do
        for _, word in words do
            if Game.call("MISC::_REMOVE_OUTFIT_COLLECTION_ITEMS_WITH_TAG", "i32,u32->b", collection, Host.hash(word)) == true then
                local now = worn_things(collection)
                for _, id in left do
                    if table.find(now, id) == nil then
                        kinds[id] = kind
                    end
                end
                left = now
            end
        end
    end
end

local function learn_clothes(ped: string): { string }
    local ids = {}
    local collection = Game.call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if collection ~= nil then
        if Game.call("MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", ped, collection) == true then
            ids = worn_things(collection)
            sort_out(collection, ids)
        end
        release(collection)
    end
    return ids
end

local function of_kind(ids: { string }, kind: string): { string }
    local out = {}
    for _, id in ids do
        if kinds[id] == kind then
            table.insert(out, id)
        end
    end
    return out
end

-- Whether anyone would see that this is missing.
local function is_clothing(id: string): boolean
    return kinds[id] ~= nil or string.sub(id, 1, #SMALL_PIECE) ~= SMALL_PIECE
end

local function insert(collection: number, id: string): boolean
    return Game.call("MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "i32,u64->b", collection, id) == true
end

local function take_out(collection: number, id: string)
    Game.call("MISC::_REMOVE_OUTFIT_COLLECTION_ITEM", "i32,u32->b", collection, tonumber(string.sub(id, 11), 16))
end

local function at_place(items: { Item }, place: string): { Item }
    local out = {}
    for _, item in items do
        if item.tags[place] then
            table.insert(out, item)
        end
    end
    return out
end

-- Takes out the clothes that answer to none of these words, and says what they were. Small pieces that answer to none stay,
-- and it says how many: nobody knows what they are, and without them a person doesn't get dressed any more.
local function keep_only(collection: number, words: { string | number }): ({ string }, number)
    local others = Game.call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if others == nil then
        return {}, 0
    end
    for _, id in worn_things(collection) do
        insert(others, id)
    end
    for _, word in words do
        Game.call("MISC::_REMOVE_OUTFIT_COLLECTION_ITEMS_WITH_TAG", "i32,u32->b", others, if type(word) == "string" then Host.hash(word) else word)
    end
    local out, stay = {}, 0
    for _, id in worn_things(others) do
        if string.sub(id, 1, #SMALL_PIECE) == SMALL_PIECE then
            stay += 1
        else
            table.insert(out, id)
            take_out(collection, id)
        end
    end
    release(others)
    return out, stay
end

local function copy_of(ped: string): number?
    local collection = Game.call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if collection ~= nil and Game.call("MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", ped, collection) ~= true then
        release(collection)
        return nil
    end
    return collection
end

-- The people to copy ------------------------------------------------------------------------------

local function name_for(z: any, ped: string): string
    local rotten = z.gruesome
    -- Rotten skin comes in two kinds under these names: pale and dry for those who walk, and bloody for runners.
    local strength = if rotten then (if z.evolved then "bright" else "subtle") elseif Colors.is_bright() then "bright" else "subtle"
    local sex = if is_woman(ped) then "woman" else "man"
    return string.format("gto_skin_%s_%s_%s", if rotten then ROTTEN else string.lower(z.color.name), strength, sex)
end

-- The torn clothes this one should wear, if any: "a" and "b" for those who walk, "c" for runners.
-- Officers keep their uniform. By now they are zombies to the game, so only `z.officer` still tells.
local function rags_for(z: any, ped: string): string?
    if not z.gruesome or cfg.torn_clothes == NOBODY or (cfg.torn_clothes == RUNNERS and not z.evolved) or z.officer then
        return nil
    end
    local sex = if is_woman(ped) then "woman" else "man"
    if z.evolved then
        return "gto_skin_worn_c_" .. sex
    end
    if z.rags == nil then
        rags += 1
        z.rags = if rags % 2 == 1 then "a" else "b"
    end
    return "gto_skin_worn_" .. z.rags .. "_" .. sex
end

local function is_rags(name: string): boolean
    return string.find(name, "_worn_", 1, true) ~= nil
end

local function no_use(name: string, s: Source, why: string)
    s.state = "none"
    if s.ped ~= nil then
        Game.delete_ped(s.ped)
        s.ped = nil
    end
    Host.log(string.format("skin: no %s, because %s. They do without", name, why))
end

local function fetch(name: string, player: string)
    local s: Source = { state = "coming", ped = nil, since = Game.now, look_at = 0, seen = false, items = {}, spare = {}, held = nil }
    sources[name] = s
    if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(name)) ~= true then
        s.state = "none"
        if is_rags(name) then
            Host.log(string.format("skin: the game has no %s. They keep their own clothes", name))
        elseif not told_missing then
            told_missing = true
            Host.log(string.format("skin: the game has no %s, so the characters setup with the skin colors is missing or older. They do without", name))
        end
        return
    end
    local x, y, z = nil, 0.0, 0.0
    for _, away in AWAY do
        if x == nil then
            x, y, z = Spots.near(player, away, true)
        end
    end
    if x == nil then
        local px, py, pz = Game.position(player)
        if px ~= nil then
            x, y, z = Spots.street(px, py, pz, STREET_WITHIN)
        end
    end
    if x == nil then
        sources[name] = nil -- nowhere to put it now
        if not told_no_spot then
            told_no_spot = true
            Host.log("skin: no place nearby for the one to copy, so they do without for now")
        end
        return
    end
    Host.log("skin: getting " .. name)
    spawner:spawn_async({ model = name, x = x, y = y, z = z, behavior = "none", timeout_ms = 10000 }, function(ped: string?, problem: string?)
        if ped == nil then
            no_use(name, s, "it did not come: " .. tostring(problem))
            return
        end
        spawner:untrack(ped)
        if sources[name] ~= s then -- the game was over before it came
            Game.delete_ped(ped)
            return
        end
        Game.make_nobody(ped) -- zombies leave it alone
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
        Game.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, false)
        s.ped, s.state, s.since, s.look_at = ped, "dressing", Game.now, Game.now + DRESSES
    end)
end

-- Reads its clothes once it has them, keeps them loaded, and sends it away.
local function learn(name: string, s: Source)
    local ped = s.ped :: string
    if not Game.exists(ped) then
        s.ped = nil
        no_use(name, s, "it was gone too soon")
        return
    end
    s.look_at = Game.now + LOOK_AGAIN
    local ready, late = false, Game.now - s.since > NOT_COMING
    local what = ""
    if is_rags(name) then
        local ids = learn_clothes(ped)
        s.items = {}
        for _, kind in { "top", "bottom" } do
            for _, id in of_kind(ids, kind) do
                table.insert(s.items, { id = id, tags = {} })
            end
        end
        ready = #of_kind(ids, "top") > 0 and #of_kind(ids, "bottom") > 0
        what = string.format("%d of its %d things are for others", #s.items, #ids)
        if late and not ready then
            no_use(name, s, "its clothes are not known")
            return
        end
    else
        s.items = wears(ped)
    end
    local face, bare = #at_place(s.items, FACE) > 0, #at_place(s.items, BARE)
    local all = face and ((#at_place(s.items, "hands") > 0 and #at_place(s.items, "legs") > 0) or bare > 1)
    if ready then
        -- clothes need no more than that
    elseif not all and not (face and late) then
        if late then
            no_use(name, s, string.format("none of the %d things it wears is a face", #s.items))
        elseif Game.now - s.since > SHOW_AFTER and not s.seen then
            s.seen = true
            Game.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, true)
        end
        return
    end
    if not is_rags(name) then
        local ids = learn_clothes(ped)
        s.spare = { hair = of_kind(ids, "hair"), shoes = of_kind(ids, "shoes") }
    end
    local outfit = Game.call("PED::_GET_EQUIPPED_OUTFIT_FOR_PED", "h->u32", ped)
    local held = if outfit ~= nil then Game.call("VISE::_REQUEST_MODEL_OUTFIT", "u64,u32->h", Host.model_hash(name), outfit) else nil
    s.state = "ready"
    if Game.valid(held) then
        s.held = held -- it can go once that has loaded, see send_away. Until then its skin would be unloaded
    end
    if not ready then
        what = string.format("%d things (%d face, %d hands, %d legs, %d other skin)", #s.items, #at_place(s.items, FACE), #at_place(s.items, "hands"), #at_place(s.items, "legs"), bare)
    end
    Host.log(string.format("skin: %s is ready, %s", name, what))
end

-- For core/your_skin.luau: the things of somebody of this name, fetched unseen and kept loaded. The word says how far it is:
-- "ready", "none" (there is no such person), or "wait". Only one at a time is fetched, so ask again later.
function Skins.someone(name: string, player: string): (string, { Item })
    local s = sources[name]
    if s == nil then
        for _, other in sources do
            if other.state == "coming" or other.state == "dressing" then
                return "wait", {}
            end
        end
        fetch(name, player)
        return "wait", {}
    end
    return if s.state == "ready" or s.state == "none" then s.state else "wait", s.items
end

Skins.wears, Skins.at_place, Skins.copy_of, Skins.release = wears, at_place, copy_of, release
Skins.keep_only, Skins.worn_things, Skins.worn_ids = keep_only, worn_things, worn_ids
Skins.insert, Skins.take_out, Skins.things_in = insert, take_out, worn_things

local function send_away(s: Source)
    if s.state == "ready" and s.ped ~= nil and s.held ~= nil and Game.call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", s.held) == true then
        Game.delete_ped(s.ped)
        s.ped = nil
    end
end

-- Loading a save throws out what we keep loaded, and then none of it can be put on anybody.
local function thrown_out(s: Source): boolean
    return s.state == "ready" and s.ped == nil and s.held ~= nil and Game.call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", s.held) ~= true
end

-- The change --------------------------------------------------------------------------------------

local function missed(z: any, ped: string, name: string, why: string)
    done[z] = { ped = ped, name = name, fine = false }
    failed += 1
    Host.log(string.format("skin: could not give one %s: %s. It does without", name, why))
    if failed >= GIVE_UP and not gave_up then
        gave_up = true
        Host.log(string.format("skin: that was %d in a row, so no more tries until the next game", failed))
    end
end

-- Puts a face, hands and so on in a collection, in place of the ones that are there. False if there was nothing to put.
local function swap(collection: number, old: { Item }, new: { Item }): boolean
    local put = {}
    for _, item in new do
        if insert(collection, item.id) then
            put[item.id] = true
        end
    end
    if next(put) == nil then -- never take a face off without another to put on
        return false
    end
    for _, item in old do
        if not put[item.id] then
            take_out(collection, item.id)
        end
    end
    return true
end

-- What somebody wears is thrown out of memory once nobody wears it, and then it cannot go on again. So each keeps the
-- outfit it came with loaded for as long as it is a zombie.
local function hold(ped: string)
    if holding[ped] ~= nil then
        return
    end
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
    local outfit = Game.call("PED::_GET_EQUIPPED_OUTFIT_FOR_PED", "h->u32", ped)
    local request = if model ~= nil and outfit ~= nil then Game.call("VISE::_REQUEST_MODEL_OUTFIT", "u64,u32->h", model, outfit) else nil
    holding[ped] = { request = if Game.valid(request) then request else nil, since = Game.now }
end

local function is_loaded(ped: string): boolean
    local own = holding[ped]
    return own ~= nil and own.request ~= nil and Game.call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", own.request) == true
end

-- Outfits of those who are zombies no longer. Their bodies may lie about for a long time and still wear them, and
-- whether a body is still there can't be asked safely. So the last ones stay: the game keeps those outfits in memory.
local WAITS = 10.0 -- seconds before a change that was broken off is thrown out
local kept: { string } = {}
local broken_off: { { collection: number, at: number } } = {}

local function keep(ped: string)
    local own = holding[ped]
    if own ~= nil and own.request ~= nil then
        table.insert(kept, own.request)
    end
    holding[ped] = nil
end

-- One a frame at most.
local function throw_out()
    if #kept > cfg.outfits_kept then
        Game.call("MISC::_RELEASE_OUTFIT_REQUEST", "h->", table.remove(kept, 1))
    elseif broken_off[1] ~= nil and Game.now - broken_off[1].at >= WAITS then
        release((table.remove(broken_off, 1) :: any).collection)
    end
end

-- For addons/strain.luau. Returns how many there were.
function Skins.let_go_of_kept(): number
    local many = #kept
    for _, request in kept do
        Game.call("MISC::_RELEASE_OUTFIT_REQUEST", "h->", request)
    end
    table.clear(kept)
    return many
end

local function let_go(ped: string)
    local own = holding[ped]
    if own ~= nil and own.request ~= nil then
        Game.call("MISC::_RELEASE_OUTFIT_REQUEST", "h->", own.request)
    end
    holding[ped] = nil
end

local function start(z: any, ped: string, name: string, source: Source, torn: Source?)
    local before = wears(ped)
    local own = learn_clothes(ped)
    local model = model_of(ped)
    local differs = other_build[model] ~= nil
    -- Torn clothes are of the same build as the skin, so with those on, the new body fits everybody.
    local dressed = torn ~= nil and ((#of_kind(own, "top") > 0 and #of_kind(own, "bottom") > 0) or #of_kind(own, "dress") > 0)
    local keeps = not dressed and ((differs and cfg.skin_body ~= EVERYONE_GETS_IT) or (z.gruesome and not z.evolved and cfg.skin_body == ONLY_EVOLVED))
    Host.log(string.format("skin: this one is %s, %s", other_build[model] or model, if keeps then "and keeps its own body" else "and gets a new body"))
    if keeps and differs and not (z.gruesome and cfg.dead_eyes) then -- nothing to change; a colored one glows instead
        done[z] = { ped = ped, name = name, fine = z.gruesome == true }
        return
    end
    local collection = Game.call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if collection == nil then
        missed(z, ped, name, "no room for a new look")
        return
    end
    if Game.call("MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", ped, collection) ~= true then
        release(collection)
        missed(z, ped, name, "what it wears could not be copied")
        return
    end
    local swapped, face = {}, false
    local places = if not keeps then { FACE, "hands", "legs", BARE } elseif differs then {} else { FACE } -- their neck is another one too
    if z.gruesome and cfg.dead_eyes then
        table.insert(places, EYES)
    end
    local mark = if keeps and differs then EYES else FACE
    for _, place in places do
        local old, new = at_place(before, place), at_place(source.items, place)
        local put = #old > 0 and (place ~= BARE or #old == #new) and swap(collection, old, new)
        face = face or (put and place == mark)
        table.insert(swapped, string.format("%s %d of %d for %d", place, if put then #new else 0, #new, #old))
    end
    local tops, bottoms, dresses = of_kind(own, "top"), of_kind(own, "bottom"), of_kind(own, "dress")
    table.insert(swapped, string.format("wears top %d, bottom %d, dress %d, shoes %d, hair %d", #tops, #bottoms, #dresses, #of_kind(own, "shoes"), #of_kind(own, "hair")))
    if torn ~= nil and ((#tops > 0 and #bottoms > 0) or #dresses > 0) then
        local old = {}
        for _, list in { tops, bottoms, dresses } do
            for _, id in list do
                table.insert(old, { id = id, tags = {} })
            end
        end
        table.insert(swapped, if swap(collection, old, torn.items) then "torn clothes" else "no torn clothes")
    else
        -- The game can throw out a shirt that does not go with the new arms.
        local out = worn_things(collection)
        for _, item in before do
            local ours = false
            for _, place in places do
                ours = ours or item.tags[place]
            end
            if not ours and table.find(out, item.id) == nil then
                table.insert(swapped, string.format("%s fell off%s", item.id, if insert(collection, item.id) then " and is put back" else ""))
            end
        end
    end
    local words = table.concat(swapped, ", ")
    if not face then
        release(collection)
        refused[z] = (refused[z] or 0) + 1
        if refused[z] < REFUSED_MOST then
            done[z] = { ped = ped, name = name, fine = false, again = Game.now + REFUSED_WAITS }
            Host.log(string.format("skin: the game would not take %s yet: %s. Once more in %.0f s", name, words, REFUSED_WAITS))
            -- Now and then somebody comes without any clothes, and then nobody sees the body. The game puts its outfit on anew.
            if #tops + #bottoms + #dresses == 0 then
                local outfit = Game.call("PED::_GET_EQUIPPED_OUTFIT_FOR_PED", "h->u32", ped)
                if type(outfit) == "number" and outfit ~= 0 then
                    local taken = Game.call("PED::_SET_PRESET_OUTFIT_FOR_PED", "h,u32->b", ped, outfit)
                    Host.log(string.format("skin: that one wears nothing, so its own outfit 0x%X is put on anew: %s", outfit, tostring(taken)))
                end
            end
            return
        end
        if mark == EYES then -- it is fine as it is
            done[z] = { ped = ped, name = name, fine = true }
            return
        end
        missed(z, ped, name, words)
        return
    end
    Host.log(string.format("skin: giving one %s: %s, own outfit %s", name, words, if is_loaded(ped) then "loaded" elseif holding[ped] ~= nil and holding[ped].request ~= nil then "not loaded" else "unknown"))
    if Game.call("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", collection) ~= true then
        release(collection)
        missed(z, ped, name, "the game would not load it")
        return
    end
    job = { z = z, ped = ped, name = name, collection = collection, look = nil, since = Game.now, repair = 0, mark = mark }
end

local function drop_job()
    if job ~= nil then
        release(job.collection)
        job = nil
    end
end

local function can_change(z: any): boolean
    return Skins.wanted(z) and not z.headless and not z.own_body and not z.hidden and not Zombies.is_lying(z) and Game.exists(z.ped) and not Game.dead(z.ped)
end

local function go_on(j: Job)
    -- One who lost clothes gets them back even while down.
    local fine = if j.z.headless then false elseif j.repair > 0 then Game.exists(j.ped) and not Game.dead(j.ped) else can_change(j.z)
    if not fine or j.z.ped ~= j.ped then
        drop_job()
        return
    end
    j.look = j.look or Game.call("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "i32->h", j.collection)
    if Game.valid(j.look) and Game.call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", j.look) == true then
        local wants = worn_things(j.collection)
        Game.call("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", j.ped, j.look, false)
        local must = j.must
        if must == nil then
            must = {}
            local skin = {}
            for _, item in sources[j.name].items do
                skin[item.id] = true
            end
            for _, id in wants do
                if not skin[id] and is_clothing(id) then
                    table.insert(must, id)
                end
            end
        end
        drop_job()
        done[j.z] = { ped = j.ped, name = j.name, fine = nil }
        check = { z = j.z, ped = j.ped, name = j.name, mark = j.mark, item = at_place(sources[j.name].items, j.mark)[1].id, at = Game.now + CHECK_AFTER, wants = wants, must = must, repair = j.repair }
    elseif Game.now - j.since > LOADS then
        drop_job()
        missed(j.z, j.ped, j.name, "it did not load in time")
    end
end

-- Someone lost clothes when the skin went on. First those go on once more, on top of what is there. Hair and shoes that
-- are still missing then come from whoever the skin is from, whose things are loaded for sure. That is all: only ever add.
-- In the real game taking the skin off again, or putting a whole look back, cost people all their clothes and the head.
local ONCE_MORE, THEIRS = 1, 2

local function repair(c: Check, lost: { string }): boolean
    for step = c.repair + 1, THEIRS do
        local more = {}
        for _, id in lost do
            for _, one in if step == ONCE_MORE then { id } else sources[c.name].spare[kinds[id]] or {} do
                if table.find(more, one) == nil then
                    table.insert(more, one)
                end
            end
        end
        local collection = if #more > 0 then copy_of(c.ped) else nil
        if collection == nil then
            continue
        end
        for _, id in more do
            insert(collection, id)
        end
        if Game.call("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", collection) == true then
            Host.log("skin: " .. (if step == ONCE_MORE then "putting that on once more" else "hair or shoes that go with the new skin instead"))
            job = { z = c.z, ped = c.ped, name = c.name, collection = collection, look = nil, since = Game.now, repair = step, must = c.must, mark = c.mark }
            check = nil
            return true
        end
        release(collection)
    end
    return false
end

local function look_at(c: Check)
    if done[c.z] == nil or c.z.headless or c.z.ped ~= c.ped or not Game.exists(c.ped) then
        check = nil
        return
    end
    local on = worn_ids(c.ped)
    local lost, small = {}, 0
    -- What it had to begin with counts, not what was asked for last: the game can refuse a thing without a word.
    for _, id in c.must do
        local there = table.find(on, id) ~= nil
        for _, one in if c.repair == THEIRS then sources[c.name].spare[kinds[id]] or {} else {} do
            there = there or table.find(on, one) ~= nil
        end
        if not there then
            table.insert(lost, id)
        end
    end
    for _, id in c.wants do
        if not is_clothing(id) and table.find(on, id) == nil then
            small += 1
        end
    end
    local words = {}
    for _, id in lost do
        table.insert(words, string.format("%s (%s)", id, kinds[id] or "clothes"))
    end
    if #lost + small > 0 then
        Host.log(string.format("skin: a %s did not keep on: %s and %d small pieces", if is_woman(c.ped) then "woman" else "man", if #lost > 0 then table.concat(words, " ") else "no clothes", small))
        if #lost > 0 and repair(c, lost) then
            return
        end
    end
    check = nil
    if table.find(on, c.item) == nil then
        missed(c.z, c.ped, c.name, "it did not put it on")
        return
    end
    failed = 0
    done[c.z].fine = true
    Host.log("skin: one is now " .. c.name .. (if #lost > 0 then ", without " .. table.concat(words, " ") else ""))
end

-- The closest one that has the wrong skin for its color, and the skin it needs.
local function next_one(player: string): (any, string?, Source?)
    local px, py, pz = Game.position(player)
    if px == nil then
        return nil, nil, nil
    end
    local fetching = false -- one at a time
    for _, s in sources do
        fetching = fetching or s.state == "coming" or s.state == "dressing"
    end
    -- Before anyone evolves, so that a runner has its blood when it screams.
    if not fetching and Zombies.list[1] ~= nil and not cfg.sculpted_runners then
        for _, z in Zombies.list do
            if z.gruesome and not z.evolved and Game.exists(z.ped) then
                local name = string.gsub(name_for(z, z.ped), "subtle", "bright")
                if sources[name] ~= nil and rags_for(z, z.ped) ~= nil then
                    name = if is_woman(z.ped) then "gto_skin_worn_c_woman" else "gto_skin_worn_c_man"
                end
                if sources[name] == nil and done[z] ~= nil then
                    fetching = true
                    fetch(name, player)
                    break
                end
            end
        end
    end
    local best, best_name, best_torn, best_away = nil, nil, nil, FAR
    for _, z in Zombies.list do
        if not Skins.wanted(z) or z.own_body or Zombies.is_lying(z) or not Game.exists(z.ped) then
            continue
        end
        local x, y, height = Game.position(z.ped)
        local away = if x ~= nil then Game.distance(x, y, height, px, py, pz) else FAR
        if away >= best_away then
            continue
        end
        local name = name_for(z, z.ped)
        local had = done[z]
        if had ~= nil and had.ped == z.ped and had.name == name and (had.again == nil or Game.now < had.again) then
            continue
        end
        local source = sources[name]
        if source == nil then -- also for a hidden one, so that it is there when it shows itself
            if not fetching then
                fetching = true
                fetch(name, player)
            end
        elseif source.state == "ready" and can_change(z) then
            local torn_name = rags_for(z, z.ped)
            local torn = if torn_name ~= nil then sources[torn_name] else nil
            if torn_name == nil or (torn ~= nil and (torn.state == "ready" or torn.state == "none")) then
                best, best_name, best_away = z, name, away
                best_torn = if torn ~= nil and torn.state == "ready" then torn else nil
            elseif torn == nil and not fetching then
                fetching = true
                fetch(torn_name, player)
            end
        end
    end
    return best, best_name, best_torn
end

-- Whether this one has the skin of its color, so that it needs no glow.
function Skins.has(z: any): boolean
    local d = done[z]
    return cfg.real_skin and d ~= nil and d.ped == z.ped and d.fine == true
end

Events.on("tick", function(step)
    spawner:tick(step)
    throw_out()
    for name, s in sources do
        if s.state == "dressing" and Game.now >= s.look_at then
            learn(name, s)
            return
        end
        send_away(s)
        if thrown_out(s) then
            Host.log(string.format("skin: the game let go of %s, so it is fetched again when it is needed", name))
            if job ~= nil and job.name == name then
                drop_job()
            end
            if check ~= nil and check.name == name then
                check = nil
            end
            Game.call("MISC::_RELEASE_OUTFIT_REQUEST", "h->", s.held)
            sources[name] = nil
        end
    end
    if not cfg.real_skin or gave_up then
        drop_job()
        return
    end
    if job ~= nil then
        go_on(job)
    elseif check ~= nil then
        if Game.now >= check.at then
            look_at(check)
        end
    elseif #Zombies.list > 0 and Game.now >= next_search then
        next_search = Game.now + SEARCH_EVERY
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(player) then
            local z, name, torn = next_one(player)
            if z ~= nil then
                hold(z.ped)
                local own = holding[z.ped]
                if own.request == nil or is_loaded(z.ped) or Game.now - own.since > OWN_LOADS then
                    start(z, z.ped, name :: string, sources[name :: string], torn)
                end
            end
        end
    end
end)

Events.on("body_gone", function(z)
    done[z], refused[z] = nil, nil
    if table.find(Zombies.list, z) == nil then
        keep(z.ped)
    end
end)

Events.on("ended", function()
    if job ~= nil then
        table.insert(broken_off, { collection = job.collection, at = Game.now })
        job = nil
    end
    check = nil
    failed, gave_up, told_missing, told_no_spot = 0, false, false, false
    table.clear(done)
    table.clear(refused)
    for ped in holding do
        keep(ped)
    end
    spawner:cleanup("delete")
    for name, s in sources do
        if s.ped ~= nil then
            Game.delete_ped(s.ped)
        end
        if s.held == nil then
            sources[name] = nil
        end
    end
end)

Events.on("unload", function()
    drop_job()
    check = nil
    for ped in holding do
        let_go(ped)
    end
    for _, request in kept do
        Game.call("MISC::_RELEASE_OUTFIT_REQUEST", "h->", request)
    end
    for _, waiting in broken_off do
        release(waiting.collection)
    end
    for _, s in sources do
        if s.ped ~= nil then
            Game.delete_ped(s.ped)
        end
        if s.held ~= nil then
            Game.call("MISC::_RELEASE_OUTFIT_REQUEST", "h->", s.held)
        end
    end
    table.clear(sources)
    spawner:cleanup("delete")
end)

return Skins
end

parts["addons/limbs"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: arms and legs come off zombies you shoot, in the Gruesome look with Blood on Gory. Machetes, explosions and
-- fast vehicles take them off too. One without an arm keeps
-- coming. One without a leg goes down, stays down and does not last long. A headshot finishes one as always, unless the
-- player wants those without a head to keep coming too. Off until the player switches it on.
--
-- The game takes the part off itself. Scripts cannot ask it to, so the plugin of the mod does (plugins/gto-limbs.asi,
-- source in native/). Where that cannot work, nothing comes off and all else stays as it is.
--
-- Never from a child: the game's few are left out by name, and nothing comes off anybody whose legs are not measured to
-- be as long as those of a grown person. There is no setting for that.
--
-- After an idea of Enhanced Gore by HowardTW (MIT).

local Bare = require("@/core/joined_rare")("core/bare_bones")
local Bodies = require("@/core/joined")("core/body_parts")
local Events = require("@/core/joined_base")("core/events")
local Fallen = require("@/core/joined")("core/fallen")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Skins = require("@/core/joined_tricks")("core/skins")
local Zombies = require("@/core/zombies")
require("@/core/joined_2")("core/landed") -- which says where a shot really landed
require("@/core/joined")("core/blows") -- and what blades, explosions and vehicles do

local TELL, SAYS = "gto.limbs", "gto.limbs.says"
local ANSWERS_WITHIN = 5.0
local SHOT_EVERY = 0.05 -- seconds; core/landed.luau already tells each shot only once
local REFUSALS = 3 -- after so many the game is not asked about this zombie any more
local LOGGED = 25 -- lines in each game
local LOOK_EVERY = 0.25
local NEAR = 15.0 -- metres: of who is nearest within that a stand-in is kept ready
local DOWN_MS, DOWN_AGAIN = 3000, 2.5 -- the game keeps nobody down for longer, so it is asked again in time
local FULL = 100000
local HURT, NEARLY_DEAD = 0.5, 0.25 -- parts of its health, for a blade in the neck
local WATCHED, WATCHED_FOR, MOST_AGAIN = 6, 120.0, 8 -- how many without a head at once, seconds, and times for each
local PUSH, LIFT = 200, 80 -- hundredths: how hard what comes off flies, away from you and up

local DOWN, DIES, STAYS_ON = "Brings it down", "Kills it", "Never comes off"
local FINISHES, COMES = "Finishes it", "It keeps coming"

type Limb = Bodies.Limb
local LIMBS = Bodies.LIMBS
local ARMS, LEGS = { LIMBS[1], LIMBS[3] }, { LIMBS[2], LIMBS[4] }
local ONE_SWING = 0.5 -- seconds
local HEAD: Limb = { name = "head", first = 0, leg = false, bones = {}, thick = {}, tip = 0 } -- not one of the arms and legs above

Settings.switch({ tab = "Limbs", key = "limbs", label = "Limbs come off", help = "Arms and legs you shoot. Only in the Gruesome look with Blood on Gory.", default = false })
Settings.switch({ tab = "Limbs", key = "limb_blades", label = "Machetes take off arms", help = "Cleavers too. As many blows as shots.", default = true })
Settings.number({ tab = "Limbs", key = "limb_behead", label = "Machetes take off heads", help = "Chance for each hit, cleavers too. Double on one that is hurt. 100 is every time.", unit = "%", default = 25, min = 0, max = 100, step = 5, presets = { 0, 10, 25, 50, 100 } })
Settings.number({ tab = "Limbs", key = "limb_behead_knife", label = "Big knives take off heads", help = "Only to finish one that is nearly dead. 100 is every time, on any of them.", unit = "%", default = 10, min = 0, max = 100, step = 5, presets = { 0, 10, 25, 50, 100 } })
Settings.switch({ tab = "Limbs", key = "limb_blasts", label = "Explosions take them off", help = "Of whoever is close to one.", default = true })
Settings.switch({ tab = "Limbs", key = "limb_cars", label = "Fast cars take them off", help = "Yours and those of others.", default = true })
Settings.number({ tab = "Limbs", key = "limb_car_speed", label = "How fast a car has to be", help = "The faster it is, the more comes off.", unit = " mph", default = 40, min = 20, max = 120, step = 5, presets = { 30, 40, 60, 80 } })
Settings.number({ tab = "Limbs", key = "limb_shots", label = "Shots to take one off", help = "A hand or a foot takes half as many. A shotgun counts double.", unit = "", default = 2, min = 1, max = 10, step = 1, presets = { 1, 2, 3, 5, 8 } })
Settings.switch({ tab = "Limbs", key = "limb_any", label = "Hits on other limbs help", help = "Each hit on another arm or leg counts half, so a few pistol hits always take one off.", default = true })
Settings.number({ tab = "Limbs", key = "limb_most", label = "Most limbs from one", help = "How many arms and legs one zombie can lose.", unit = "", default = 2, min = 1, max = 4, step = 1, presets = { 1, 2, 3, 4 } })
Settings.choice({ tab = "Limbs", key = "limb_leg", label = "Without a leg", help = "What a lost leg does to a zombie.", default = DOWN, options = { DOWN, DIES, STAYS_ON } })
Settings.number({ tab = "Limbs", key = "limb_lasts", label = "Then it lasts", help = "How long one lives that is down without a leg.", unit = " s", default = 20, min = 5, max = 120, step = 5, presets = { 10, 20, 40, 60 } })
Settings.choice({ tab = "Limbs", key = "limb_head", label = "Shot in the head", help = "Finishes it as set under Difficulty, or takes the head off and it keeps coming.", default = FINISHES, options = { FINISHES, COMES } })

type Lost = { ped: string, shots: { [Limb]: number }, off: { [Limb]: number }, count: number, waits: boolean, refused: number, shot_at: number, cuts: number, down_until: number?, again_at: number, bare: { [Limb]: boolean }, theirs: { [Limb]: boolean }, leg_theirs: boolean? }
type Asked = { z: any, limb: Limb, part: number, at: number, gx: number, gy: number, by_blade: boolean, again: boolean?, bare: boolean? }
type Bare = { z: any, ped: string, since: number, bare_at: number?, times: number, waits: boolean }

local cfg = Rules.values
local lost: { [any]: Lost } = {} -- by zombie
local waiting: { Asked } = {} -- what the plugin has not answered yet, the oldest first
local bare: { Bare } = {} -- those without a head, also once they are dead, the oldest first
local asked_at: number? = nil
local ready, others = false, false
local next_look, next_limb, next_bone = 0.0, 0, 0
local lines, taken = 0, 0

Settings.info({
    tab = "Limbs",
    key = "limbs_state",
    label = "Limbs",
    help = "Whether this game lets arms and legs come off.",
    has_help = true,
    text = function()
        return if ready then "Can come off" elseif others then "Another mod does it" elseif asked_at == nil then "Load a save first" else "Not in this game"
    end,
})

local function note(text: string)
    lines += 1
    if lines <= LOGGED then
        Host.log("limbs: " .. text)
    end
end

local function record(z: any): Lost
    local r = lost[z]
    if r == nil or r.ped ~= z.ped then
        r = { ped = z.ped, shots = {}, off = {}, count = 0, waits = false, refused = 0, shot_at = -math.huge, cuts = 0, down_until = nil, again_at = 0.0, bare = {}, theirs = {}, leg_theirs = nil }
        lost[z] = r
    end
    return r
end

-- Taking off ------------------------------------------------------------------------------------------

local function in_hex(ped: string): string
    return (string.gsub(ped, ".", function(c)
        return string.format("%02x", string.byte(c))
    end))
end

local function player_ped(): string
    return Game.call("PLAYER::PLAYER_PED_ID", "->h")
end

local function take(z: any, limb: Limb, piece: number, dx: number?, dy: number?, by_blade: boolean?, bare: boolean?)
    local r = record(z)
    local x, y = Game.position(z.ped)
    local px, py = Game.position(player_ped())
    local ax, ay = 0.0, 0.0
    if x ~= nil and px ~= nil then
        local far = math.max(0.1, math.sqrt((x - px) ^ 2 + (y - py) ^ 2))
        ax, ay = (x - px) / far, (y - py) / far
    end
    if dx ~= nil and dy ~= nil then
        ax, ay = dx, dy
    end
    local part = limb.first + 3 - piece
    r.waits = true
    if limb == HEAD then
        Fallen.remember(z)
    end
    table.insert(waiting, { z = z, limb = limb, part = part, at = Game.now, gx = ax, gy = ay, by_blade = by_blade == true, bare = bare, r = r })
    Host.tell_plugin(TELL, string.format("take %s %d %d %d %d", in_hex(z.ped), part, math.round(ax * PUSH), math.round(ay * PUSH), LIFT))
end

-- The same, but for some of them only the flesh goes, from the elbow or the knee down, and the bare bones stay on. They have to be
-- in the limb before the game takes it off. Where they don't get in, it comes off as ever.
local function lose(z: any, limb: Limb, piece: number, dx: number?, dy: number?, always: boolean?)
    if piece == 3 and not always or not (if always then Bare.can(z, limb) else Bare.wanted(z, limb)) then
        take(z, limb, piece, dx, dy)
        return
    end
    local r, ped = record(z), z.ped
    r.waits = true
    Bare.spray(ped, limb, 0.35)
    if not z.lame and z.still_until - Game.now < 0.5 and not Game.dead(ped) then
        Zombies.hold(z, 0.6) -- what is left of it makes it stop for a moment
    end
    Bare.put(z, limb, function(worn: boolean)
        if lost[z] ~= r or z.ped ~= ped or not Game.exists(ped) then
            Bare.drop(ped, limb) -- it died meanwhile, whole
            return
        end
        r.waits = false
        if worn then
            take(z, limb, 2, dx, dy, false, true)
        else
            take(z, limb, piece, dx, dy)
        end
    end)
end

local function without_a_leg(z: any, r: Lost)
    if not Game.exists(z.ped) or Game.dead(z.ped) then
        return
    elseif cfg.limb_leg == DIES then
        if not r.leg_theirs then
            Hits.bonus(z, FULL, player_ped())
        end
        return
    end
    Zombies.stagger(z, true)
    z.lame = true
    r.down_until, r.again_at = Game.now + cfg.limb_lasts, 0.0
end

-- It can be dead and forgotten by the time the plugin answers, after your own headshot always.
local function record_of(a: any): Lost?
    local r = lost[a.z]
    if r == nil and a.r ~= nil and a.r.ped == a.z.ped and Game.exists(a.z.ped) then
        r = a.r
    end
    return r
end

local function came_off(a: Asked)
    local r = record_of(a)
    if r == nil then
        return
    end
    local theirs = r.theirs[a.limb] == true
    r.theirs[a.limb] = nil
    r.leg_theirs = r.leg_theirs or a.limb.leg and theirs and r.down_until == nil
    if not theirs then
        Events.fire("gore", a.z, string.format("l %d %d %d %d %d", table.find(LIMBS, a.limb) or 5, a.part, a.gx * 100, a.gy * 100, if a.bare then 1 else 0))
    end
    if a.bare then
        Fallen.paint(a.z.ped, a.part)
        Bare.spray(a.z.ped, a.limb, 0.5)
    else
        if r.bare[a.limb] then -- the rest of it goes, and the bones with it
            r.bare[a.limb] = nil
            Bare.drop(a.z.ped, a.limb)
        end
        Fallen.fall(a.z, a.part, a.gx, a.gy, r.off[a.limb])
    end
    if a.limb == HEAD then
        a.z.headless = true
        table.insert(bare, { z = a.z, ped = a.z.ped, since = Game.now, bare_at = nil, times = 0, waits = false })
        if #bare > WATCHED then
            table.remove(bare, 1)
        end
        Grab.break_hold(a.z.ped, true) -- nothing left to bite with
        if a.by_blade and not theirs and (cfg.limb_head ~= COMES or cfg.head_only) and Game.exists(a.z.ped) and not Game.dead(a.z.ped) then
            Hits.bonus(a.z, FULL, player_ped())
        end
    elseif r.off[a.limb] == nil then
        r.count += 1
    end
    r.off[a.limb] = a.part
    r.shots[a.limb] = nil
    taken += 1
    if a.bare then
        r.bare[a.limb] = true
        note("down to the bone")
        if a.limb.leg and cfg.limb_leg == DIES then
            without_a_leg(a.z, r)
        end
    elseif a.limb.leg and r.down_until == nil then
        without_a_leg(a.z, r)
    end
end

-- The game takes a head out of what somebody wears, and whatever dresses them anew brings it back, in the game itself too.
-- So it is looked at, and comes off again. Nothing falls then, for the head lies there already.
local function keep_bare(b: Bare): boolean
    if Game.now - b.since > WATCHED_FOR or b.times >= MOST_AGAIN or not Game.exists(b.ped) then
        return false
    elseif b.waits then
        return true
    end
    local worn = Skins.wears(b.ped)
    if #worn == 0 then
        return true
    elseif #Skins.at_place(worn, "face") == 0 then
        b.bare_at = b.bare_at or Game.now
    elseif b.bare_at ~= nil then -- only where the game is known to say that it was gone
        note(string.format("a head is back %.1f s after it came off, so it comes off again", Game.now - b.since))
        b.times, b.waits = b.times + 1, true
        table.insert(waiting, { z = b.z, limb = HEAD, part = HEAD.first, at = Game.now, gx = 0, gy = 0, by_blade = false, again = true })
        Host.tell_plugin(TELL, string.format("take %s %d 0 0 0", in_hex(b.ped), HEAD.first))
    end
    return true
end

Host.on_plugin(SAYS, function(text: string)
    local what, number, rest = string.match(text, "^(%a+) (%d+) ?(%w*)$")
    if what == "ready" then
        ready, others = number == "1", number == "2"
        Host.log(if ready then "limbs: the plugin is there, arms and legs can come off" elseif others then "limbs: another mod takes limbs off in this game, so ours leaves that to it" else "limbs: the plugin does not fit this game, or another mod has changed it. Nothing comes off")
        return
    elseif what ~= "took" and what ~= "no" then
        return
    end
    local a = waiting[1]
    if a == nil or tostring(a.part) ~= number then
        return
    end
    table.remove(waiting, 1)
    if a.again then
        for _, b in bare do
            b.waits = b.waits and b.z ~= a.z
        end
        if what == "no" then
            note("a head that is back stays on: " .. rest)
        end
        return
    end
    local r = record_of(a)
    if r ~= nil then
        r.waits = false
    end
    if what == "took" then
        note(string.format("a %s came off, part %s, off now %s", a.limb.name, number, rest))
        came_off(a)
    elseif r ~= nil then
        r.refused += 1
        r.theirs[a.limb] = nil
        if a.limb == HEAD then
            a.z.head_goes = nil
        end
        if a.bare then
            Bare.drop(a.z.ped, a.limb)
        end
        note(string.format("a %s stays on, part %s: %s", a.limb.name, number, rest))
    end
end)

local function can_lose(z: any): Lost?
    if not ready or not cfg.limbs or not z.gruesome or cfg.blood ~= "Gory" or not Game.exists(z.ped) then
        return nil
    end
    local r = record(z)
    return if r.refused < REFUSALS and Bodies.may_break(z) then r else nil
end

Events.on("struck", function(z, head)
    z.headproof = false -- the shot in the head kills, unless what follows says that it does not
    if can_lose(z) == nil then
        return
    end
    Fallen.prepare(z, if head then "head" else nil) -- in case the next one takes something off
    -- Where only the head counts, it has to.
    z.headproof = head and cfg.limb_head == COMES and not cfg.head_only
end)

-- How far a limb is: its own hits, and half of those on the other arms and legs.
local function hits_on(r: Lost, limb: Limb): number
    local sum = r.shots[limb] or 0
    if cfg.limb_any then
        for _, other in LIMBS do
            if other ~= limb then
                sum += (r.shots[other] or 0) / 2
            end
        end
    end
    return sum
end

local told_hits = 0
-- What a shot that landed there counts for, and whether it takes the part off.
local function count(z: any, r: Lost, what: Bodies.Hit, counted: { [Limb]: boolean })
    local limb, piece = what.limb, what.piece
    if limb == nil or counted[limb] or (limb.leg and cfg.limb_leg == STAYS_ON) then
        return
    end
    local part = limb.first + 3 - piece
    if r.bare[limb] and part <= r.off[limb] then -- bare bones: as many shots again, and they are gone too
        counted[limb] = true
        r.shots[limb] = (r.shots[limb] or 0) + Bodies.shot_weight()
        if r.shots[limb] >= cfg.limb_shots then
            r.shots[limb], r.bare[limb] = nil, nil
            Bare.spray(z.ped, limb, 0.2)
            Bare.drop(z.ped, limb)
            note("bare bones are shot off")
            Events.fire("gore", z, "n " .. (table.find(LIMBS, limb) or 1))
            if limb.leg and r.down_until == nil then
                without_a_leg(z, r)
            end
        end
        return
    end
    if r.off[limb] ~= nil and part <= r.off[limb] then
        return -- what was there is gone
    elseif r.off[limb] == nil and r.count >= cfg.limb_most then
        return
    end
    counted[limb] = true
    r.shots[limb] = (r.shots[limb] or 0) + Bodies.shot_weight()
    local needed = if piece == 3 then math.ceil(cfg.limb_shots / 2) else cfg.limb_shots
    local have = hits_on(r, limb)
    told_hits += 1
    if told_hits <= 60 then
        Host.log(string.format("limbs: a hit on the %s, part %d, counts %d: %.1f of %d", limb.name, part, Bodies.shot_weight(), have, needed))
    end
    if have >= needed and not r.waits then
        lose(z, limb, piece)
    else
        Fallen.prepare(z, if limb.leg then "leg" else "arm")
    end
end

Events.on("landed", function(z, hits, head)
    local r = can_lose(z)
    if r == nil or r.waits or Game.now - r.shot_at < SHOT_EVERY then
        return
    end
    r.shot_at = Game.now
    if head then
        if cfg.limb_head ~= COMES or cfg.head_only then
            return
        end
        if r.off[HEAD] == nil then
            r.shots[HEAD] = (r.shots[HEAD] or 0) + Bodies.shot_weight()
            if r.shots[HEAD] >= cfg.limb_shots then
                take(z, HEAD, 3)
            end
        end
        return
    end
    local counted = {} -- a shotgun can hit more than one, but none of them twice
    for _, what in hits do
        count(z, r, what, counted)
    end
end)

-- Blades, explosions and vehicles don't say what they hit. A blade that goes through an arm takes one of the two, the others
-- some of all four, a vehicle more often legs.
local function whole(r: Lost, from: { Limb }): { Limb }
    local list = {}
    for _, limb in from do
        if r.off[limb] == nil and not (limb.leg and cfg.limb_leg == STAYS_ON) then
            table.insert(list, limb)
        end
    end
    return list
end

-- How much of its health is left, from 0 to 1.
local function health_left(z: any): number
    if Game.dead(z.ped) then
        return 0
    end
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped)
    local full = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", z.ped)
    return if type(now) == "number" and type(full) == "number" and full > 0 then math.clamp(now / full, 0, 1) else 1
end

local beheaded_at = -math.huge
Events.on("ended", function()
    beheaded_at = -math.huge
end)

-- One swing goes through several in a crowd, but takes off one head. A machete can do it at any time, best on one that is hurt or has lost an arm or a leg. A big knife only ends it.
local function beheads(z: any, blow: any): boolean
    local set = if blow.neck == "chops" then cfg.limb_behead elseif blow.neck == "cuts" then cfg.limb_behead_knife else 0
    local r = if set > 0 then can_lose(z) else nil
    if r == nil or r.waits or r.off[HEAD] ~= nil then
        return false
    end
    local chance = set
    if set < 100 then
        local left = health_left(z)
        if blow.neck == "chops" then
            chance *= if left <= HURT or r.count > 0 then 2 else 1
        elseif left > NEARLY_DEAD then
            return false
        end
    end
    if Game.now - beheaded_at < ONE_SWING or math.random() * 100 >= chance then
        return false
    end
    beheaded_at = Game.now
    take(z, HEAD, 3, blow.dx, blow.dy, true)
    return true
end

Events.on("blow", function(z, blow)
    if beheads(z, blow) then
        return
    end
    local blade, car = blow.how == "blade", blow.how == "car"
    if blade and not (cfg.limb_blades and blow.heavy) or car and not cfg.limb_cars or blow.how == "blast" and not cfg.limb_blasts then
        return
    end
    local r = can_lose(z)
    if r == nil or r.waits then
        return
    end
    local many = 1
    if blade then
        r.cuts += 1
        if r.cuts < cfg.limb_shots then
            return
        end
        r.cuts = 0
    elseif car then
        many = math.floor(blow.force + math.random())
    elseif blow.force > 1 then
        many = math.random(1, 3)
    end
    many = math.min(many, cfg.limb_most - r.count)
    local arms, legs = whole(r, ARMS), whole(r, LEGS)
    for _ = 1, many do
        local from = if blade then arms elseif #arms == 0 or (#legs > 0 and math.random() < (if car then 0.7 else 0.5)) then legs else arms
        if #from == 0 then
            break
        end
        local limb, piece = table.remove(from, math.random(1, #from)) :: Limb, math.random(1, 2)
        if blow.how == "blast" then
            lose(z, limb, piece, blow.dx, blow.dy)
        else -- what is cut or torn off goes with its bones
            take(z, limb, piece, blow.dx, blow.dy)
        end
    end
end)

-- What a friend did to it, in a co-op game. How it ends is told by the game of whoever did it.
local function shot_off(z: any): boolean
    local r = if cfg.heads_burst and not z.headless and z.size == 1 and not Kinds.is_ours(z.ped) then can_lose(z) else nil
    if r == nil or r.off[HEAD] ~= nil or r.theirs[HEAD] then
        return false
    end
    r.theirs[HEAD] = true -- all of them know it by the word of the headshot
    z.head_goes = Game.now
    take(z, HEAD, 3)
    return true
end
-- Your own headshots do the same while friends are in, so that all of you see the same head go.
function Game.takes_head(z: any): boolean
    return Game.heads_off == true and Game.together() and shot_off(z)
end
Events.on("gore_from", function(z, word)
    if word == "k 1" then -- the game only bursts a head for whoever really shot it, so here it is taken off
        shot_off(z)
        return
    end
    local number, part, gx, gy, down_to_the_bone = string.match(word, "^l (%d) (%d+) (%-?%d+) (%-?%d+) (%d)$")
    local r = if number ~= nil or string.sub(word, 1, 2) == "n " then can_lose(z) else nil
    if r == nil then
        return
    elseif number == nil then
        local limb = LIMBS[tonumber(string.sub(word, 3)) or 0]
        if limb ~= nil and r.bare[limb] then
            r.shots[limb], r.bare[limb] = nil, nil
            Bare.spray(z.ped, limb, 0.2)
            Bare.drop(z.ped, limb)
        end
        return
    end
    local limb = if number == "5" then HEAD else LIMBS[tonumber(number) :: number]
    local piece = if limb ~= nil then limb.first + 3 - (tonumber(part) :: number) else 0
    if limb == nil or piece < 1 or piece > 3 or r.off[limb] ~= nil and tonumber(part) :: number <= r.off[limb] and not r.bare[limb] then
        return
    end
    r.theirs[limb] = true
    local dx, dy = (tonumber(gx) :: number) / 100, (tonumber(gy) :: number) / 100
    if down_to_the_bone == "1" and Bare.can(z, limb) then
        lose(z, limb, 2, dx, dy, true)
    else
        take(z, limb, piece, dx, dy)
    end
end)

-- Without a leg ---------------------------------------------------------------------------------------

local function keep_down(z: any, r: Lost)
    z.still_until = math.max(z.still_until, Game.now + 1)
    if Game.now >= r.again_at then
        r.again_at = Game.now + DOWN_AGAIN
        Game.knock_over(z.ped, DOWN_MS)
    end
    if r.leg_theirs then -- the friend's game ends it, and ours only when that one is gone
        if z.remote or Game.now < r.down_until :: number + 6 then
            return
        end
    end
    if Game.now >= r.down_until :: number then
        r.down_until = nil
        note("one without a leg is over")
        local player = player_ped()
        Hits.bonus(z, FULL, player)
        if not Game.dead(z.ped) then
            Game.kill(z.ped, player)
        end
    end
end

-- To make somebody takes the game longer than to take a limb off. So one is there for whoever is most likely next.
local function get_ready()
    local x, y, height = Game.position(player_ped())
    local best, far = nil, NEAR
    for _, z in Zombies.list do
        local zx, zy, zz = nil, 0.0, 0.0
        if z.gruesome and Game.exists(z.ped) and not Game.dead(z.ped) then
            zx, zy, zz = Game.position(z.ped)
        end
        local away = if zx ~= nil and x ~= nil then Game.distance(x, y, height, zx, zy, zz) else math.huge
        if away < far and can_lose(z) ~= nil then
            best, far = z, away
        end
    end
    if best ~= nil then
        Fallen.prepare(best)
    end
end

Events.on("tick", function()
    if asked_at == nil then
        if (cfg.limbs or cfg.testing_tools) and Game.exists(player_ped()) then -- in the start menu nobody needs it
            asked_at = Game.now
            Host.tell_plugin(TELL, "hello")
        end
    elseif not ready and asked_at ~= math.huge and Game.now - asked_at > ANSWERS_WITHIN then
        asked_at = math.huge
        Host.log("limbs: nothing comes off in this game")
    end
    if Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    if waiting[1] ~= nil and Game.now - waiting[1].at > ANSWERS_WITHIN then -- VISE has stopped the plugin
        ready = false
        table.clear(waiting)
        Host.problem("the plugin for limbs does not answer any more. Nothing comes off")
    end
    if cfg.limb_stay and ready and cfg.limbs then
        get_ready()
    end
    for i = if ready then #bare else 0, 1, -1 do
        if not keep_bare(bare[i]) then
            table.remove(bare, i)
        end
    end
    for z, r in lost do
        if r.down_until ~= nil and Game.exists(z.ped) and not Game.dead(z.ped) then
            keep_down(z, r)
        end
    end
end)

local function forget(z: any)
    lost[z] = nil
end
Events.on("died", forget)
Events.on("removed", forget)

Events.on("started", function()
    lines, taken = 0, 0
end)
Events.on("ended", function()
    if taken > 0 then
        Host.log(string.format("limbs: %d came off", taken))
    end
    table.clear(lost)
    table.clear(waiting)
    table.clear(bare)
end)

-- The zombie nearest to you that can lose something, for the buttons below.
local function nearest_grown(): any
    local x, y, height = Game.position(player_ped())
    local best, far = nil, math.huge
    for _, z in Zombies.list do
        local r = record(z)
        local zx, zy, zz = nil, 0.0, 0.0
        if not r.waits and Game.exists(z.ped) and not Game.dead(z.ped) and Bodies.may_break(z) then
            zx, zy, zz = Game.position(z.ped)
        end
        local away = if zx ~= nil and x ~= nil then Game.distance(x, y, height, zx, zy, zz) else math.huge
        if away < far then
            best, far = z, away
        end
    end
    if not ready or best == nil then
        Host.log("limbs: " .. (if ready then "no zombie near that can lose one" else "the plugin is not ready"))
        return nil
    end
    return best
end

-- For testers: whatever the look and the settings, but never from anybody who is not grown.
Settings.action({
    tab = "Testing",
    key = "limb_now",
    label = "Take a limb off",
    help = "Off the zombie nearest to you. Each time the next one.",
    run = function()
        local best = nearest_grown()
        if best == nil then
            return
        end
        for _ = 1, #LIMBS * 3 do
            next_limb += 1
            local limb, piece = LIMBS[(next_limb - 1) % #LIMBS + 1], 3 - (next_limb - 1) // #LIMBS % 3
            local off = record(best).off[limb]
            if off == nil or limb.first + 3 - piece > off then
                take(best, limb, piece)
                return
            end
        end
    end,
})

Settings.action({
    tab = "Testing",
    key = "bone_now",
    label = "Shoot a limb to the bone",
    help = "Of the zombie nearest to you. Each time the next one, arms and legs in turn.",
    run = function()
        local best = nearest_grown()
        if best == nil then
            return
        end
        for i = 1, #LIMBS do
            local limb = LIMBS[(next_bone + i - 1) % #LIMBS + 1]
            if record(best).off[limb] == nil and Bare.can(best, limb) then
                next_bone += i
                lose(best, limb, 2, nil, nil, true)
                return
            end
        end
        Host.log("limbs: no limb of this one can be shot to the bone, or the models are not in this game")
    end,
})

Settings.action({
    tab = "Testing",
    key = "head_now",
    label = "Take a head off",
    help = "Off the zombie nearest to you. It keeps coming.",
    run = function()
        local best = nearest_grown()
        if best ~= nil and record(best).off[HEAD] == nil then
            take(best, HEAD, 3)
        end
    end,
})

return true
end

parts["addons/guts"] = function()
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
require("@/core/joined_rare")("core/rests")
local Bodies = require("@/core/joined")("core/body_parts")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Heads = require("@/core/joined_screens")("core/heads")
local Hits = require("@/core/joined_screens")("core/hits")
local Holes = require("@/core/joined_2")("core/holes")
local Hollows = require("@/core/joined_2")("core/hollows")
local Host = require("@/host")
local Objects = require("@/core/joined_2")("core/objects")
local Rules = require("@/core/joined_base")("core/rules")
local Notices = require("@/core/joined_base")("ui/notices")
local Settings = require("@/core/joined_base")("core/settings")
local Strands = require("@/core/joined_rare")("core/strands")
local Zombies = require("@/core/zombies")
require("@/core/joined_2")("core/wound_colors") -- or they can stay gray
require("@/core/joined_2")("core/landed") -- which says where a shot really landed

-- Metres. The wound faces ahead, and its middle is on the skin. The guts start at the body and go ahead from there.
local WOUND, WOUND_RIB, PILE = "gto_torn_belly", "gto_torn_belly_rib", "gto_guts"
local BEGUN = { "gto_belly_gash", "gto_belly_open" } -- before it is torn, a first small wound and one half open
local MODELS = { WOUND, WOUND_RIB, PILE, BEGUN[1], BEGUN[2], Strands.LINK }
-- The blood that soaks the clothes: how far from the middle of a wound to the sides and up and down, for the two above and a torn
-- belly, and how many spots.
local SOAKS = { { 0.042, 0.036, 4 }, { 0.082, 0.066, 6 }, { 0.125, 0.110, 9 } }
local SOAKS_EVERY, SPOT_LEAST, SPOT_MOST = 0.18, 0.16, 0.5 -- seconds between two spots, and how large they are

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
Settings.switch({ tab = "Guts", key = "gut_stages", label = "Wounds open bit by bit", help = "A small wound first, then a larger one, until the belly tears. Off: all at once.", default = true, everyday = true })
Settings.number({ tab = "Guts", key = "gut_soak", label = "Blood soaks the clothes", help = "A ring of it around a wound, which spreads for a second or two. 0 is none.", unit = "%", default = 60, min = 0, max = 100, step = 5, presets = { 0, 30, 60, 100 }, everyday = true })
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
    stage: number?, -- which of the two before it is torn
    before: any?, -- the smaller wound, until this one is on
    soaked: number, -- spots of blood round it so far
    soaks_at: number,
}
type Lying = { object: Objects.Object, at: number, heading: number }

local cfg = Rules.values
local shots: { [any]: { ped: string, count: number, at: number } } = {}
local stabs: { [string]: number } = {} -- by body
local torn: { [string]: boolean } = {} -- by body: once is enough
local open: { Open } = {}
local begun: { Open } = {} -- those whose belly is not torn yet
local leaving: { { prop: any, ped: string, gone_at: number } } = {}
local lying: { Lying } = {}
local here: { [string]: boolean } = {} -- the models that this game has
local looked_for_models = -math.huge
local LOOKS_FOR_MODELS = 6 -- then nothing comes any more
local looks_for_models = 0
local told_first: { [string]: number } = {} -- by body: the wounds that friends were told of, although this game has no models
local next_look, lines, next_count = 0.0, 0, 300.0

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
        return if here[WOUND] and here[PILE] and not here[BEGUN[1]] then "Ready, but not the newest ones" elseif here[WOUND] and here[PILE] then "Ready" elseif not wanted() then "Switch it on first" elseif looked_for_models < 0 then "Once a zombie comes" else "Not in this game"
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
        looks_for_models += 1
        if looks_for_models == LOOKS_FOR_MODELS and next(here) == nil then
            Host.log("guts: none of our models is in the game. VISE's file plugins/vise-vfs.asi puts them in, and the setup makes them")
            Notices.warn("Guts can't be shown, their models didn't load. Close the game and run our setup again")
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
    Objects.remove(one.object)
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

local function wound_on(ped: string, inside: boolean, begins: string?): any?
    local model = if begins ~= nil then begins elseif here[WOUND_RIB] and math.random() * 100 < cfg.gut_rib then WOUND_RIB else WOUND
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

-- The smaller wound goes once the larger one is there, or has failed.
local function without_before(one: Open)
    if one.before ~= nil then
        table.insert(leaving, { prop = one.before, ped = one.ped, gone_at = Game.now + TIDY })
        one.before = nil
    end
end

local function take_off(one: Open)
    without_before(one)
    if one.prop ~= nil then
        table.insert(leaving, { prop = one.prop, ped = one.ped, gone_at = Game.now + TIDY })
        one.prop = nil
        if one.stage == nil then
            Hollows.close(one.ped)
            Strands.let_go(one.ped)
        end
    end
end

-- Takes the smaller wound of this one over, for the larger one that comes.
local function taken_over(ped: string): any?
    for i, one in begun do
        if one.ped == ped then
            table.remove(begun, i)
            without_before(one)
            return one.prop
        end
    end
    return nil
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
    if prop.at_rest then -- bent is right for this one, only another bone is not
        if spine_of(one.ped) ~= prop.bone then
            one.again += 1
            note("the wound's bone has another number now, so it is put on again")
            Host.wear_again(prop, spine_of(one.ped))
        end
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
        local size = if one.stage ~= nil then one.stage * 0.3 else 1
        Bleeds.on_bone(one.ped, one.prop, { [Bleeds.FLESH] = FLESH_SIZE * size, [Bleeds.BLOOD] = BLOOD_SIZE * size }, 0, false)
    end
end

-- And a ring of it further out, one spot after another, more of them below, where it runs to.
local function soak(one: Open)
    local ring = SOAKS[one.stage or 3]
    if cfg.gut_soak <= 0 or one.soaked >= ring[3] or Game.now < one.soaks_at or one.prop == nil or not Bleeds.ready() then
        return
    end
    one.soaks_at = Game.now + SOAKS_EVERY
    local share = cfg.gut_soak / 100
    local way = (one.soaked * 0.382 + math.random() * 0.08) * 2 * math.pi -- all round, never two beside each other in a row
    local up = math.sin(way)
    one.soaked += 1
    Bleeds.on_bone(one.ped, one.prop, { [Bleeds.BLOOD] = SPOT_LEAST + (SPOT_MOST - SPOT_LEAST) * share }, 0, false, math.cos(way) * ring[1] * (0.75 + 0.5 * share), up * ring[2] * (0.75 + 0.5 * share) * (if up < 0 then 1.35 else 1))
end

-- Tearing ---------------------------------------------------------------------------------------------

-- A belly that has been hit, but not often enough: `share` is how much of the way it is.
local function begin(z: any, share: number, theirs: boolean?)
    local stage = if share <= 0.5 then 1 else 2
    if not cfg.gut_stages then
        return
    elseif not here[BEGUN[stage]] then
        if not theirs and (told_first[z.ped] or 0) < stage then
            told_first[z.ped] = stage
            Events.fire("gore", z, "g " .. stage)
        end
        return
    end
    for _, one in begun do
        if one.ped == z.ped and one.stage :: number >= stage then
            return
        end
    end
    if not theirs then
        Events.fire("gore", z, "g " .. stage)
    end
    local before = taken_over(z.ped)
    while #begun >= MOST_OPEN do
        take_off(table.remove(begun, 1) :: Open)
    end
    note(if stage == 1 then "a belly has its first wound" else "the wound is half open")
    table.insert(begun, { z = z, ped = z.ped, prop = wound_on(z.ped, false, BEGUN[stage]), at = Game.now, settled = false, painted = false, spilled = true, still = 0, check_at = 0, again = 0, rests = Bodies.unsettled(), stage = stage, before = before, soaked = 0, soaks_at = 0 })
end

local function tear(z: any, below_a_hole: boolean?, theirs: boolean?)
    ask_for_everything()
    if not here[WOUND] then
        if not theirs then -- a friend's game may have them
            torn[z.ped] = true
            Events.fire("gore", z, if below_a_hole then "t 1" else "t 0")
        end
        return
    end
    torn[z.ped] = true
    if not theirs then
        Events.fire("gore", z, if below_a_hole then "t 1" else "t 0")
    end
    note(if below_a_hole then "a belly tears open below a hole" else "a belly tears open")
    if not below_a_hole then -- enough flies already
        spray(z.ped)
    end
    while #open >= (if cfg.hole then math.max(MOST_OPEN, cfg.hole_lined) else MOST_OPEN) do
        take_off(table.remove(open, 1) :: Open)
    end
    table.insert(open, { z = z, ped = z.ped, prop = wound_on(z.ped, Hollows.open(z.ped, cfg.gut_side / 100, UP + cfg.gut_up / 100)), at = Game.now, settled = false, painted = false, spilled = false, still = 0, check_at = 0, again = 0, rests = Bodies.unsettled(), stage = nil, before = taken_over(z.ped), soaked = 0, soaks_at = 0 })
    if cfg.gut_kills == DIES and not theirs and not below_a_hole and not Game.dead(z.ped) then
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
    else
        begin(z, r.count / cfg.gut_shots)
    end
end)

Events.on("blow", function(z, blow)
    if blow.how == "car" or not (if blow.how == "blade" then cfg.gut_blades else cfg.gut_blasts) or not may_tear(z) or not Bodies.may_break(z) then
        return
    elseif blow.how == "blade" then
        stabs[z.ped] = (stabs[z.ped] or 0) + 1
        if stabs[z.ped] < cfg.gut_stabs then
            begin(z, stabs[z.ped] / cfg.gut_stabs)
            return
        end
    end
    stabs[z.ped] = nil
    tear(z)
end)

-- Some of those that are killed lie there torn open, wherever they were hit. Not those that ran out of air.
Events.on("died", function(z, cause)
    shots[z] = nil
    if cause == "shot" and not z.remote and may_tear(z) and math.random() * 100 < cfg.gut_fallen and Bodies.may_break(z) then
        tear(z)
    end
end)

-- A shotgun that goes through a chest leaves the belly open too. It dies of the hole in its own time.
Events.on("holed", function(z, theirs)
    if not theirs and not torn[z.ped] and Game.exists(z.ped) and Bodies.may_break(z) and math.random() * 100 < cfg.hole_guts then
        tear(z, true)
    end
end)

-- What a friend did to it, in a co-op game.
Events.on("gore_from", function(z, word)
    local what, how = string.match(word, "^([gt]) (%d)$")
    if what == nil and string.sub(word, 1, 2) == "o " and cfg.hole and not Hollows.ready() then
        what, how = "t", "0" -- no hole without room in the body, which takes a restart. So its belly tears open instead
    end
    if what == nil or not cfg.guts and how ~= "1" or not z.gruesome or cfg.blood ~= "Gory" or not Game.exists(z.ped) or torn[z.ped] or not Bodies.may_break(z) then
        return
    elseif what == "t" then
        tear(z, how == "1", true)
    else
        ask_for_everything()
        begin(z, if how == "1" then 0 else 1, true)
    end
end)

-- Every frame -----------------------------------------------------------------------------------------

local function follow(one: Open, dt: number)
    local prop = one.prop
    if prop == nil then
        return
    end
    local alive = one.z.ped == one.ped and not Game.dead(one.ped)
    if one.before ~= nil then
        Host.update_worn_prop(one.before, dt, true, one.ped)
    end
    if one.stage ~= nil and not one.settled and type(prop.still_s) == "number" then
        prop.still_s = math.max(prop.still_s, 1) -- small ones need no careful look, so they are there at once
    end
    local fine, problem = Host.update_worn_prop(prop, dt, true, one.ped)
    if not fine then
        Host.problem("guts: " .. tostring(problem))
        one.settled = true
        take_off(one)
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
        soak(one)
        return
    elseif prop:is_worn() then
        one.settled = true
        without_before(one)
        if one.stage == nil and here[Strands.LINK] then
            Strands.hang(one.ped, prop)
        end
        local off, turned = Host.worn_off(prop)
        if off ~= nil and turned ~= nil and not prop.at_rest then
            note(string.format("the wound is on, %.0f cm and %.0f degrees from where it should be", off * 100, turned))
        end
        if not one.painted then
            paint(one)
        end
    elseif Game.now - one.at > (if alive then ON_WITHIN else ON_DEAD_WITHIN) then
        one.settled = true
        note("the wound did not get on")
        take_off(one)
    elseif one.stage == nil and alive and not one.z.lame and one.z.still_until - Game.now < 0.5 then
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
    for ped in told_first do
        if not Game.exists(ped) then
            told_first[ped] = nil
        end
    end
end

local was_on = false

Events.on("tick", function(dt)
    if was_on and not wanted() then -- switched off: all of it goes, also what the button for testers made
        for i = #open, 1, -1 do
            take_off(open[i])
        end
        for i = #begun, 1, -1 do
            take_off(begun[i])
        end
        for i = #lying, 1, -1 do
            take_away(lying[i])
        end
        table.clear(open)
        table.clear(begun)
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
    for i = #begun, 1, -1 do
        local one = begun[i]
        if not wanted() and not cfg.testing_tools or not cfg.gut_stages or not Game.exists(one.ped) then
            take_off(one)
            table.remove(begun, i)
        else
            follow(one, dt)
        end
    end
    Strands.tick(dt, Heads.is_down)
    for i = #leaving, 1, -1 do
        local one = leaving[i]
        Host.update_worn_prop(one.prop, dt, false, if Game.exists(one.ped) then one.ped else Game.NOBODY)
        if Game.now >= one.gone_at and Host.is_tidy(one.prop) then
            table.remove(leaving, i)
        end
    end
    if Game.now >= next_look then
        next_look = Game.now + LOOK_EVERY
        look()
    end
    if Game.now >= next_count then
        next_count = Game.now + 300
        if #open + #begun + #lying + #leaving > 0 then
            Host.log(string.format("counts: %d torn bellies, %d small wounds, guts hang from %d, %d on the ground, %d wounds being taken away", #open, #begun, (Strands.count()), #lying, #leaving))
        end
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
    for _, list in { open, begun } do
        for _, one in list do
            if one.prop ~= nil then
                one.prop:remove("unload")
            end
            if one.before ~= nil then
                one.before:remove("unload")
            end
        end
    end
    for _, one in leaving do
        one.prop:remove("unload")
    end
    for _, one in lying do
        take_away(one)
    end
    table.clear(open)
    table.clear(begun)
    table.clear(leaving)
    table.clear(lying)
    let_go_of_everything()
end)

-- The nearest one that is still whole.
local function nearest(): any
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
    return best
end

-- For testers: whatever the look and the settings, but never from anybody who is not grown.
Settings.action({
    tab = "Testing",
    key = "gut_next",
    label = "One more shot in the belly",
    help = "Of the zombie nearest to you: a small wound, then a larger one, then it tears.",
    run = function()
        ask_for_everything()
        local best = nearest()
        if best == nil or not here[BEGUN[1]] then
            Host.log("guts: " .. (if best == nil then "no zombie near whose belly can tear" else "the smaller wounds are not in this game"))
            return
        end
        for _, one in begun do
            if one.ped == best.ped then
                if one.stage == 2 then
                    tear(best)
                else
                    begin(best, 1)
                end
                return
            end
        end
        begin(best, 0)
    end,
})

Settings.action({
    tab = "Testing",
    key = "gut_now",
    label = "Tear a belly open",
    help = "Of the zombie nearest to you, if it is still whole.",
    run = function()
        ask_for_everything()
        local best = nearest()
        if best == nil or not here[WOUND] then
            Host.log("guts: " .. (if best == nil then "no zombie near whose belly can tear" else "the models are not in this game"))
            return
        end
        tear(best)
    end,
})

return true
end

parts["core/upgrades"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Keepers: what Bob sells for good. Every mode earns Bob Bucks, and what you buy with them is still yours in the next
-- game. The list is `keeps` in bob.luau; this file knows what you have. What the ones that need a moment of their own
-- do is in addons/upgrades.luau. The others are a question here, asked by whoever it concerns.
--
-- Upgrades.level("skin") is how many levels of one count now: none in a test run, in the daily challenge, which is the
-- same for everyone, or while they are switched off.

local Bob = require("@/bob")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")

local KEY = "upgrades" -- one short line: the Bob Bucks, then a letter and a level for each
local TAB = "Keepers"
local MOST = 999999

local Upgrades = {}

Upgrades.GROUP = "Keepers"
Upgrades.UNIT = "Bob Bucks"

-- Set by the add-on. Says whether they are out of this game.
function Upgrades.barred(): boolean
    return false
end

local asked = false

Settings.action({
    tab = TAB,
    key = "keepers_shop",
    label = "See what Bob keeps for you",
    help = "Upgrades that stay yours in every game. In Rounds, Bob has them in his shop too.",
    run = function()
        asked = true
    end,
    closes = true,
})
Settings.info({
    tab = TAB,
    key = "bucks_now",
    label = "Your Bob Bucks",
    text = function()
        return tostring(Upgrades.bucks())
    end,
})
Settings.switch({ tab = TAB, key = "upgrades_on", label = "Keepers work", help = "Off: you play without them. They stay yours. The daily challenge never has them.", default = true })
Settings.number({ tab = TAB, key = "bucks_rate", label = "Bob Bucks you earn", help = "For kills, people saved, time and wins, in every mode.", unit = "%", default = 100, min = 0, max = 500, step = 25, presets = { 0, 50, 100, 200, 500 } })

local cfg = Settings.values

local by_key: { [string]: any } = {}
local rows: { any } = {}
for _, entry in (Bob :: any).keeps do
    by_key[entry.key] = entry
    table.insert(rows, { group = Upgrades.GROUP, keeper = entry, name = entry.name, help = entry.help })
end

local bucks = 0
local levels: { [string]: number } = {}

local function read()
    bucks = 0
    table.clear(levels)
    local text = Host.load(KEY)
    if type(text) ~= "string" then
        return
    end
    bucks = math.clamp(tonumber(string.match(text, "^%d+")) or 0, 0, MOST)
    for _, entry in by_key do
        local saved = tonumber(string.match(text, entry.mark .. "(%d)"))
        levels[entry.key] = math.clamp(saved or 0, 0, #entry.prices)
    end
end

local function write()
    local text = tostring(bucks) .. " "
    for _, row in rows do
        local entry = row.keeper
        if (levels[entry.key] or 0) > 0 then
            text ..= entry.mark .. levels[entry.key]
        end
    end
    Host.save(KEY, text)
end

local function name_rows()
    for _, row in rows do
        local entry = row.keeper
        row.name = if #entry.prices > 1 then string.format("%s  %d/%d", entry.name, levels[entry.key] or 0, #entry.prices) else entry.name
    end
end

-- Reads what is saved. Runs by itself when this file loads.
function Upgrades.load()
    read()
    name_rows()
end
Upgrades.load()

function Upgrades.bucks(): number
    return bucks
end

function Upgrades.earn(amount: number)
    if amount > 0 then
        bucks = math.min(bucks + math.floor(amount), MOST)
        write()
    end
end

-- How many levels you have bought, whether they count now or not.
function Upgrades.owned(key: string): number
    return levels[key] or 0
end

function Upgrades.level(key: string): number
    return if not cfg.upgrades_on or Upgrades.barred() then 0 else levels[key] or 0
end

-- What all levels of one come to: its `each` in bob.luau, times the levels.
function Upgrades.sum(key: string): number
    local entry = by_key[key]
    return if entry == nil then 0 else Upgrades.level(key) * (entry.each or 1)
end

-- What is left of something that one makes less, 0 to 1.
function Upgrades.leaves(key: string): number
    return math.clamp(1 - Upgrades.sum(key) / 100, 0, 1)
end

function Upgrades.entry(key: string): any
    return by_key[key]
end

-- For the shop -------------------------------------------------------------------------------------------

function Upgrades.price(item: any): number | string
    local entry = item.keeper
    return entry.prices[(levels[entry.key] or 0) + 1] or "Yours"
end

function Upgrades.buy(item: any): string
    local entry = item.keeper
    local cost = Upgrades.price(item)
    if type(cost) ~= "number" then
        return "You have all of it. Bob is proud of you"
    elseif bucks < cost then
        return string.format("You are %d Bob Bucks short. Every game earns you some", cost - bucks)
    end
    bucks -= cost
    levels[entry.key] = (levels[entry.key] or 0) + 1
    write()
    name_rows()
    Host.log(string.format("keepers: bought %s, level %d, %d Bob Bucks left", entry.name, levels[entry.key], bucks))
    if not cfg.upgrades_on then
        return "Yours for good, once you switch \"Keepers work\" on again"
    end
    return if entry.starts then "Yours for good, from the next game on" else "Yours for good"
end

function Upgrades.rows(): { any }
    return rows
end

-- These things for sale, and the keepers on a page after them. What the shop asks for with `points` and `unit` goes by
-- the page it shows.
function Upgrades.beside(items: { any }): { any }
    local all = table.clone(items)
    table.move(rows, 1, #rows, #all + 1, all)
    return all
end

function Upgrades.unit(group: string?): string
    return if group == Upgrades.GROUP then Upgrades.UNIT else "points"
end

-- Whether somebody has just asked for the shop in the settings.
function Upgrades.asked(): boolean
    local was = asked
    asked = false
    return was
end

-- Everything goes back, for what it cost.
function Upgrades.sell_all(): number
    local back = 0
    for _, row in rows do
        local entry = row.keeper
        for i = 1, levels[entry.key] or 0 do
            back += entry.prices[i]
        end
    end
    table.clear(levels)
    bucks = math.min(bucks + back, MOST)
    write()
    name_rows()
    return back
end

return Upgrades
end

parts["addons/upgrades"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: pays you Bob Bucks for every game, and gives you what your keepers are for. The list is in bob.luau.

local Bob = require("@/bob")
local Daily = require("@/core/joined_tricks")("core/daily")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Gear = require("@/core/joined")("core/gear")
local Host = require("@/host")
local Infection = require("@/core/joined_rare")("core/infection")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Shots = require("@/core/joined_2")("core/shots")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Upgrades = require("@/core/joined_tricks")("core/upgrades")
local UseKey = require("@/core/joined_2")("core/use_key")

-- What a game pays, before the setting has its say.
local FOR_A_KILL, FOR_AN_EVOLVED = 1, 3
local FOR_SOMEBODY_SAVED = 2
local FOR_A_MINUTE, MINUTES = 5, 20 -- no more than that many of them, so that standing about does not pay
local FOR_A_WIN = 50

local PAYS_EVERY = 60.0 -- seconds; what you have earned until then is yours whatever happens to the game
local SAYS_AFTER = 7.0 -- seconds after the end, when the words about that have been read
local GAVE_AFTER = 9.0 -- seconds into a game
local LOOKS_EVERY = 0.5
local STAMINA = 540 -- ped config flag: never out of breath
local HURT = 0.25 -- of your health, under which the can opens
local SICK = 85 -- how full the infection meter is then
local CAN_HEALS = 0.5 -- of your health
local CAN_REST = 8.0 -- seconds until the next one
local ARMOR_LEVELS = 3
local OWN_KIT = { ["Play as the zombie"] = true, ["Testing"] = true } -- no use for a gun or a can there

local cfg = Settings.values

function Upgrades.barred(): boolean
    return Score.practice or Daily.playing ~= nil
end

local paying = false -- this game pays
local equipped = false -- this game gives you your things
local gave = false
local evolved, wins, bonus, paid = 0, 0, 0, 0
local next_pay, next_look, next_can = 0.0, 0.0, 0.0
local cans = 0
local runner: string? = nil -- who never gets out of breath
local words, words_at = "", math.huge

local function you(): string
    return Game.call("PLAYER::PLAYER_PED_ID", "->h")
end

local function say_later(text: string, after: number)
    words, words_at = text, Game.now + after
end

-- In one of the modes to pick from. The quests hand out what they need themselves.
local function is_listed(name: string?): boolean
    for _, entry in Outbreak.modes do
        if entry.name == name then
            return not OWN_KIT[entry.name]
        end
    end
    return false
end

local function earned(): number
    local minutes = math.min(Score.seconds() // 60, MINUTES)
    local sum = Score.kills * FOR_A_KILL + evolved * (FOR_AN_EVOLVED - FOR_A_KILL) + Score.saved * FOR_SOMEBODY_SAVED + minutes * FOR_A_MINUTE + wins * FOR_A_WIN + bonus
    return math.floor(sum * cfg.bucks_rate / 100 + 0.5)
end

local function pay()
    next_pay = Game.now + PAYS_EVERY
    local more = if paying and not Score.practice then earned() - paid else 0
    if more > 0 then
        paid += more
        Upgrades.earn(more)
        Events.fire("paid", more)
    end
end

-- Your gun and your vest.
local function equip(player: string)
    local got = {}
    local guns = Upgrades.level("gun")
    if guns > 0 then
        local weapon = Upgrades.entry("gun").gives[guns]
        for _, item in Bob.sells :: { any } do
            if item.weapon == weapon then
                -- Where a bullet in the body does not kill them, it is the plain gun without what Bob has done to it.
                local mine = if Shots.proof() then { name = item.name, weapon = item.weapon, gun = item.gun } else item
                local given, answer = Gear.give(mine, player)
                Host.log(string.format("keepers: %s, %s", item.name, answer))
                if given then
                    gave = true
                    table.insert(got, item.name)
                end
            end
        end
    end
    local vest = math.floor(cfg.armor_strength * Upgrades.level("vest") / ARMOR_LEVELS)
    if vest > Gear.armor then
        gave = true
        Gear.armor = vest
        table.insert(got, "body armor")
    end
    if #got > 0 then
        say_later("From Bob, as always: " .. table.concat(got, " and "), GAVE_AFTER)
    end
end

local function catch_breath()
    if runner ~= nil and Game.exists(runner) and Gear.rush() <= 0 then
        Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", runner, STAMINA, false)
    end
    runner = nil
end

local function keep_running(player: string)
    if runner ~= nil and (runner ~= player or Upgrades.level("shoes") == 0) then
        catch_breath()
    end
    if Upgrades.level("shoes") > 0 then
        runner = player
        Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", player, STAMINA, true) -- again and again: adrenaline takes it off when it is over
    end
end

-- Opens by itself when it is nearly over for you.
local function watch_over(player: string)
    if cans >= Upgrades.level("can") or Game.now < next_can then
        return
    end
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
    if type(most) ~= "number" or type(now) ~= "number" or most <= 0 or now <= 0 then
        return
    end
    local sick = Infection.metered() and Infection.level() >= SICK
    if now >= most * HURT and not sick then
        return
    end
    local cleaned = Gear.cleans ~= nil and Gear.cleans()
    local after = math.min(most, now + math.ceil(most * CAN_HEALS))
    if after <= now and not cleaned then
        return
    end
    cans += 1
    next_can = Game.now + CAN_REST
    if after > now then
        Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, after, Game.NOBODY, false, false)
    end
    Sounds.at("pop", player)
    local left = Upgrades.level("can") - cans
    Notices.say(if left > 0 then "Your Emergency Can went off. One more in this game" else "Your Emergency Can went off. That was the last one in this game")
    Host.log(string.format("keepers: emergency can, health %d to %d of %d, infection taken off: %s", now, after, most, tostring(cleaned)))
end

local function open_shop()
    local opened = Shop.open({
        title = Bob.name,
        items = Upgrades.rows(),
        points = Upgrades.bucks,
        unit = function()
            return Upgrades.UNIT
        end,
        price = Upgrades.price,
        buy = Upgrades.buy,
    })
    if not opened then
        Notices.say("This VISE cannot show the shop")
    end
end

Settings.action({
    tab = "Keepers",
    key = "keepers_refund",
    label = "Sell them all back",
    help = "For all the Bob Bucks they cost, so you can pick others. Not while a game is on.",
    run = function()
        if Outbreak.phase ~= "off" then
            Notices.say("End this game first")
            return
        end
        local back = Upgrades.sell_all()
        Host.log(string.format("keepers: sold back for %d", back))
        Notices.say(if back > 0 then string.format("%d Bob Bucks back. No hard feelings", back) else "You have nothing to sell back")
    end,
})
Settings.action({
    tab = "Keepers",
    key = "bucks_gift",
    label = "Get 1,000 Bob Bucks",
    help = "For testing.",
    shown = function()
        return cfg.testing_tools
    end,
    run = function()
        Upgrades.earn(1000)
    end,
})

Events.on("starting", function()
    local mode = Outbreak.mode :: any
    paying = mode ~= nil and mode.name ~= "Testing"
    equipped = mode ~= nil and is_listed(mode.name)
    gave, evolved, wins, bonus, paid, cans = false, 0, 0, 0, 0, 0
    next_pay, next_look, next_can = Game.now + PAYS_EVERY, 0, 0
    words_at = math.huge
end)

Events.on("started", function()
    local player = you()
    if equipped and Game.exists(player) and not Game.dead(player) then
        equip(player)
    end
end)

for _, what in { "killed", "team_killed" } do
    Events.on(what, function(z)
        if z.evolved then
            evolved += 1
        end
    end)
end
-- What one kill is worth, for a friend in a co-op game.
function Upgrades.for_kill(z: any): number
    return (if z.evolved then FOR_AN_EVOLVED else FOR_A_KILL) * cfg.bucks_rate / 100
end

-- What a mode pays on top of that: a chapter of Holdout, a medal in Swarm.
Events.on("bonus", function(n: number)
    bonus += n
end)

-- Something was done that counts for good; see Score.did.
Events.on("did", function(key)
    if string.find(key, "won_", 1, true) == nil or Score.practice then
        return
    elseif paying then
        wins += 1
    else
        Upgrades.earn(FOR_A_WIN * cfg.bucks_rate / 100) -- a quest can be over before it says so
    end
end)

Events.on("ended", function()
    pay()
    if paying and paid > 0 then
        say_later(UseKey.fill(string.format("You earned %d Bob Bucks and have %d. Spend them: {settings}, Extras, Bob's keepers", paid, Upgrades.bucks())), SAYS_AFTER)
        Host.log(string.format("keepers: earned %d Bob Bucks, %d in all", paid, Upgrades.bucks()))
    end
    paying, equipped = false, false
    catch_breath()
    if gave then
        gave = false
        Gear.clear()
    end
end)

Events.on("result", function(result)
    if paid > 0 then
        result.paid = string.format("+%d BOB BUCKS", paid)
    end
end)

Events.on("tick", function()
    if Upgrades.asked() then
        open_shop()
    end
    if Game.now >= words_at then
        words_at = math.huge
        Notices.say(words)
    end
    if Outbreak.phase == "off" or Game.now < next_look then
        return
    end
    next_look = Game.now + LOOKS_EVERY
    if Game.now >= next_pay then
        pay()
    end
    if not equipped then
        return
    end
    local player = you()
    if Game.exists(player) and not Game.dead(player) then
        keep_running(player)
        watch_over(player)
    end
end)

Events.on("unload", function()
    pay()
    catch_breath()
end)

return true
end

parts["core/passengers"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- People who wait at a stop and get on your vehicle. Zombies leave them alone; what goes wrong with them is up
-- to the mode.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Ride = require("@/core/joined_2")("core/ride")
local Settings = require("@/core/joined_base")("core/settings")
local Spots = require("@/core/joined_2")("core/spots")

local GETS_IN_WITHIN = 9.0 -- seconds to walk to the door, then they are simply in
local AT_THE_SIDE = 1.3 -- metres from the bus that count as being there
local RUNS = 2.0
local LOOK_EVERY = 0.5
local TRY_EVERY = 4.0
local NEVER_IN = 4.0 -- seconds of putting somebody in a seat without the game doing it
local STANDING = 10 -- how many can stand in the aisle, behind each other
local FLOOR = 0.3 -- how far up in a bus its floor is, as part of the whole height
local FRONT, BACK = 2.8, 1.2 -- metres kept free at both ends
local FROM_WALL = 0.55 -- metres from the side of the bus to the middle of somebody who sits
-- People sitting on a bench or a chair, for men and women, as the game plays them in the street. The next one is tried
-- when the game doesn't take one.
local SITTING = { 0xD764A948, 0x3168E410, 0xCE2530B4 }
-- What the game has them do on the seats of its buses, for men and women. Only the names; the movement stays in the game.
local BUS_POSES = { [true] = { "male_a", "male_b" }, [false] = { "female_a", "female_b" } }
local POSE_FILE, POSE_CLIP = "ambient@scenarios@vehicle@interior@bus@sit@%s@average@base", "base"
local POSE_LOADS = 6.0 -- seconds
local SETTLES = 0.6 -- seconds after which they are moved until they fit the seat
local ON_CUSHION, ANKLES = 0.12, 0.1 -- metres from the seat up to the hips, and from the floor to the ankles
local FIT_MOST = 1.2 -- metres
local SITS_AFTER = 0.3 -- seconds from letting go of what they did until the pose
local LOOKS_AFTER = 1.5 -- seconds until it must be on
local LOOKS_AGAIN = 3.0
local SLIPS_AFTER = 0.8 -- seconds
local SLIPS = 1.0 -- metres from the place at which somebody is not held any more
local SIT_TRIES = 6 -- then they stand

local MODELS = {
    "a_f_x_aa_tourist_casual_xxl_low_00",
    "a_m_x_aa_sportsfan_casual_mixed_mid_00",
    "a_f_x_aa_golfer_sport_mixed_mid_00",
    "a_m_x_aa_tourist_casual_xxl_low_00",
    "a_f_x_aa_sportsfan_casual_mixed_mid_00",
    "a_m_x_aa_golfer_sport_mixed_mid_00",
    "a_f_x_aa_hospitalpatients_mixed_mixed_mid_00",
    "a_m_x_aa_hospitalpatients_mixed_mixed_mid_00",
}

type Passenger = {
    name: string,
    state: string, -- "coming" (not in the world yet), "waiting", "boarding" or "aboard"
    x: number,
    y: number,
    z: number,
    ped: string?,
    seat: number?,
    stands: number?, -- in the aisle, counted from the front, when the game had no seat
    since: number, -- when the state began
    sits: boolean?, -- on a place next to the aisle instead of in it
    sit_at: number?, -- when to ask for the pose
    look_at: number?, -- when to see whether it is on
    sit_tries: number?,
    sat: boolean?, -- the pose has been on
    pose: string?, -- the file of the pose
    fix: { number }?, -- metres they were moved so that they fit the seat
    fits: boolean?, -- that has been done
    slips: number?, -- how often the bus had to take hold of them again
}

local Passengers = {}

local cfg = Settings.values

Passengers.list = {} :: { Passenger }

local spawner = Host.new_spawner()
local game = 0
local next_look = 0.0

local function ready(p: Passenger, ped: string)
    p.ped, p.state, p.since = ped, "waiting", Game.now
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
    Game.call("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", ped, 0, false)
    Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, 634, true) -- no chatting
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
end

local function bring(p: Passenger, x: number, y: number, z: number, tries: number)
    local this_game = game
    spawner:spawn_async({ model = MODELS[math.random(#MODELS)], x = x, y = y, z = z, behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
        if ped ~= nil then
            spawner:untrack(ped)
        end
        if this_game ~= game or table.find(Passengers.list, p) == nil then
            if ped ~= nil then
                Game.delete_ped(ped)
            end
        elseif ped ~= nil then
            ready(p, ped)
        elseif tries > 1 then
            bring(p, x, y, z, tries - 1)
        else
            Host.problem(p.name .. " could not appear: " .. tostring(problem))
            table.remove(Passengers.list, table.find(Passengers.list, p))
        end
    end)
end

-- Somebody waiting at a place. They get on by themselves once Passengers.board is called.
function Passengers.add(name: string, x: number, y: number, z: number): Passenger
    local px, py, pz = Spots.around(x, y, z, 5)
    if px == nil or math.abs(pz - z) > 1.5 then -- not on a roof over the stop
        px, py, pz = x, y, z
    end
    local p: Passenger = { name = name, state = "coming", x = px, y = py, z = pz, ped = nil, seat = nil, stands = nil, since = Game.now }
    table.insert(Passengers.list, p)
    bring(p, px, py, pz, 3)
    return p
end

-- Where on the bus: 0 is the very front and 1 the back.
function Passengers.part(p: Passenger): number
    return if p.stands ~= nil then p.stands / STANDING else (p.seat or 0) / Passengers.seats()
end

function Passengers.aboard(): { Passenger }
    local list = {}
    for _, p in Passengers.list do
        if p.state == "aboard" then
            table.insert(list, p)
        end
    end
    table.sort(list, function(a, b)
        return Passengers.part(a) < Passengers.part(b)
    end)
    return list
end

function Passengers.seats(): number
    local seats = if Ride.vehicle ~= nil then Game.call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", Ride.vehicle) else nil
    return if type(seats) == "number" and seats > 0 then seats else 3
end

-- "in the front", "in the middle" or "in the back".
function Passengers.where(p: Passenger): string
    local part = Passengers.part(p)
    return if part < 0.34 then "in the front" elseif part < 0.67 then "in the middle" else "in the back"
end

local told: string? = nil -- the vehicle whose seats are in the log

local function tell_seats()
    if told == Ride.vehicle then
        return
    end
    told = Ride.vehicle
    local words = {}
    for seat = -1, Passengers.seats() - 1 do
        table.insert(words, string.format("%d %s", seat, tostring(Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", Ride.vehicle, seat))))
    end
    Host.log(string.format("seats for passengers: %s; free: %s", tostring(Game.call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", Ride.vehicle)), table.concat(words, ", ")))
end

-- The inside of the bus. Its seats are scenery, and the game doesn't say where they are, so lines are dropped onto them from
-- above, a few in every frame.
type Seat = { x: number, y: number, up: number, turn: number }
type Cabin = { vehicle: string, half: number, rear: number, floor: number, seats: { Seat }, lanes: { { x: number, ups: { [number]: number } } }, from: number, to: number, guess: number, floors: { number }, next: number, done: boolean }
local STEP, RAYS, OVER, UNDER = 0.15, 16, 1.6, 0.5 -- metres, lines in a frame, metres above and below where the floor should be
local LOWEST, HIGHEST, SHORTEST, ONE_LONG = 0.28, 0.65, 0.29, 0.75 -- metres: how high a seat is, and how long from front to back
local FLOORS = 6
local LOOKS_UP = 1.25 -- metres above and below the guess in which the floor is looked for
local STEPS_UP = 0.9 -- metres: how much higher than in the middle the floor may be, as at the back of a city bus
local WINDOW, AISLE = 0.4, 0.8 -- metres from the outside of the bus to the middle of somebody at the window, and next to the aisle
local WIDEST = 1.27 -- metres from the middle to the side of a bus, where it can't be felt; its size counts the mirrors
local LEGROOM = 1.3 -- metres from the rear wall within which nobody faces it
local WALL, FLESH = 0.09, 0.08 -- metres: how thick the side is, and how much there is of somebody round a bone
local cabin: Cabin? = nil

-- How far from one place to another a line gets until it meets the bus, both as the bus sees them. Nil when it doesn't.
local function meets(vehicle: string, from: { number }, to: { number }): number?
    local ax, ay, az = Game.call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", vehicle, from[1], from[2], from[3])
    local bx, by, bz = Game.call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", vehicle, to[1], to[2], to[3])
    if type(ax) ~= "number" or type(bx) ~= "number" then
        return nil
    end
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", ax, ay, az, bx, by, bz, 2, Game.NOBODY, 7)
    if type(test) ~= "number" or test == 0 then
        return nil
    end
    local hit, at, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    if Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, at, normal, entity, false) ~= 2 or buffer.readi32(hit, 0) == 0 or buffer.readstring(entity, 0, 16) ~= vehicle then
        return nil
    end
    return Game.distance(ax, ay, az, buffer.readf32(at, 0), buffer.readf32(at, 4), buffer.readf32(at, 8))
end

local function drop(vehicle: string, x: number, y: number, top: number, bottom: number): number?
    local far = meets(vehicle, { x, y, top }, { x, y, bottom })
    return if far ~= nil then top - far else nil
end

-- How far its sides are from its middle: lines from outside, as the size of the model has the mirrors in it.
local function find_sides(c: Cabin)
    local found = {}
    for i = 1, 5 do
        local y = c.from + (c.to - c.from) * i / 6
        for _, side in { -1, 1 } do
            local far = meets(c.vehicle, { side * (c.half + 0.5), y, c.floor + 0.8 }, { side * 0.6, y, c.floor + 0.8 })
            if far ~= nil then
                table.insert(found, c.half + 0.5 - far)
            end
        end
    end
    table.sort(found)
    c.half = if #found >= 3 then found[math.ceil(#found / 2)] else math.min(c.half, WIDEST)
    local rears = {} -- and where its rear wall is, from behind
    for _, x in { -0.6, 0, 0.6 } do
        local far = meets(c.vehicle, { x, c.rear - 0.5, c.floor + 0.8 }, { x, c.rear + 1, c.floor + 0.8 })
        if far ~= nil then
            table.insert(rears, c.rear - 0.5 + far)
        end
    end
    table.sort(rears)
    c.rear = if #rears >= 2 then rears[2] else c.rear
    c.lanes = { { x = 0, ups = {} } } -- the floor along the aisle first
    for _, off in { WINDOW, AISLE } do
        for _, side in { -1, 1 } do
            if c.half - off > 0.2 then
                table.insert(c.lanes, { x = side * (c.half - off), ups = {} })
            end
        end
    end
end

local function open_cabin(vehicle: string): Cabin
    local low, high = buffer.create(16), buffer.create(16)
    Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", vehicle), low, high)
    local bottom, top, half = buffer.readf32(low, 8), buffer.readf32(high, 8), buffer.readf32(high, 0)
    local floor = bottom + (top - bottom) * FLOOR
    return { vehicle = vehicle, half = half, rear = buffer.readf32(low, 4), floor = floor, guess = floor, seats = {}, lanes = {}, from = buffer.readf32(low, 4) + 0.4, to = buffer.readf32(high, 4) - FRONT + 0.4, floors = {}, next = 0, done = false }
end

-- The seats along one line from the back to the front.
local function seats_of(c: Cabin, lane: { x: number, ups: { [number]: number } }, many: number)
    local first: number? = nil
    local floor = c.floor
    for i = 0, many + 1 do -- the first place where the floor was felt counts for what is behind it
        local here = c.lanes[1].ups[i]
        if here ~= nil and here > c.floor - 0.2 and here < c.floor + STEPS_UP then
            floor = here
            break
        end
    end
    for i = 0, many + 1 do
        local up = lane.ups[i]
        local here = c.lanes[1].ups[i]
        if here ~= nil and here > c.floor - 0.2 and here < c.floor + STEPS_UP then
            floor = here
        end
        local sits = up ~= nil and up - floor >= LOWEST and up - floor <= HIGHEST
        if sits and first == nil then
            first = i
        elseif not sits and first ~= nil then
            local from, to = first, i - 1
            first = nil
            local long = (to - from + 1) * STEP
            if long >= SHORTEST then
                local people = math.max(1, math.floor(long / ONE_LONG + 0.35))
                local behind, ahead = 0, 0 -- how high it goes on: that is the back of the seat
                for k = 1, 3 do
                    behind = math.max(behind, lane.ups[from - k] or 0)
                    ahead = math.max(ahead, lane.ups[to + k] or 0)
                end
                for n = 1, people do
                    local at = from + (to - from) * (n - 0.5) / people
                    table.insert(c.seats, { x = lane.x, y = c.from + at * STEP, up = lane.ups[math.floor(at + 0.5)] or up or c.floor + 0.45, turn = if ahead > behind + 0.1 and c.from + at * STEP - c.rear > LEGROOM then math.pi else 0 })
                end
            end
        end
    end
end

local function finish(c: Cabin, many: number)
    local at_windows = {}
    for i, lane in c.lanes do
        if i > 1 then
            seats_of(c, lane, many)
        end
        if i == 3 then
            at_windows = table.clone(c.seats)
        end
    end
    local all = #c.seats
    if #at_windows >= STANDING then
        c.seats = at_windows
    end
    table.sort(c.seats, function(a, b)
        return a.y > b.y
    end)
    local picked = {}
    for i = 1, math.min(STANDING, #c.seats) do -- spread over the whole bus
        table.insert(picked, c.seats[if #c.seats <= STANDING then i else 1 + math.floor((i - 1) * (#c.seats - 1) / (STANDING - 1) + 0.5)])
    end
    c.seats, c.done = picked, true
    Host.log(string.format("bus: %d seats felt, %d of them used, the floor is %.2f m from its middle (%.2f by its size), its side %.2f m, its rear %.2f m", all, #picked, c.floor, c.guess, c.half, c.rear))
    for _, seat in picked do
        Host.log(string.format("bus: a seat %.2f m to the right, %.1f m along, %.2f m up%s", seat.x, seat.y, seat.up - c.floor, if seat.turn ~= 0 then ", facing the rear" else ""))
    end
end

local function look_inside(c: Cabin): boolean
    local many = math.max(0, math.floor((c.to - c.from) / STEP))
    for _ = 1, RAYS do
        local n = c.next
        c.next += 1
        if n < FLOORS then
            local up = drop(c.vehicle, 0, c.from + (c.to - c.from) * (n + 0.5) / FLOORS, c.guess + LOOKS_UP, c.guess - LOOKS_UP)
            if up ~= nil and math.abs(up - c.guess) < 0.6 then
                table.insert(c.floors, up)
            end
            if n == FLOORS - 1 and #c.floors >= 2 then
                table.sort(c.floors)
                c.floor = c.floors[math.ceil(#c.floors / 2)]
            end
            if n == FLOORS - 1 then
                find_sides(c)
            end
        else
            local lane = c.lanes[(n - FLOORS) // (many + 1) + 1]
            if lane == nil then
                finish(c, many)
                return true
            end
            lane.ups[(n - FLOORS) % (many + 1)] = drop(c.vehicle, lane.x, c.from + (n - FLOORS) % (many + 1) * STEP, c.floor + OVER, c.floor - UNDER) :: number
        end
    end
    return false
end

-- The place somebody without a seat of the game has on a seat of the scenery.
local function seat_at(spot: number): Seat?
    return if cabin ~= nil and cabin.done and cabin.vehicle == Ride.vehicle then cabin.seats[spot] else nil
end

local function has_seats(): boolean
    return cabin ~= nil and cabin.done and cabin.vehicle == Ride.vehicle and #cabin.seats >= 2
end

local function free_standing(): number?
    local taken: { [number]: boolean } = {}
    for _, p in Passengers.list do
        if p.stands ~= nil then
            taken[p.stands] = true
        end
    end
    local free = {}
    for i = 1, STANDING do
        if not taken[i] then
            table.insert(free, i)
        end
    end
    if cfg.bus_sit and has_seats() then -- the seats first
        local with_seat = {}
        for _, i in free do
            if seat_at(i) ~= nil then
                table.insert(with_seat, i)
            end
        end
        free = if #with_seat > 0 then with_seat else free
    end
    return if #free > 0 then free[math.random(#free)] else nil
end

-- Where somebody without a seat of the game goes, seen from the middle of the bus: in the aisle behind each other, or in
-- rows of two along the sides.
local function place(spot: number, sits: boolean): (number, number, number, number?)
    local seat = if sits then seat_at(spot) else nil
    if seat ~= nil then
        local inward = cfg.bus_sit_in / 100
        return seat.x - (if seat.x > 0 then inward else -inward), seat.y + cfg.bus_sit_on / 100, (cabin :: Cabin).floor + 1 + cfg.bus_sit_up / 100, seat.turn
    end
    local low, high = buffer.create(16), buffer.create(16)
    Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", Ride.vehicle), low, high)
    local back, bottom = buffer.readf32(low, 4) + BACK, buffer.readf32(low, 8)
    local front, top = buffer.readf32(high, 4) - FRONT, buffer.readf32(high, 8)
    if front < back then
        front, back = 0, 0
    end
    local floor = if cabin ~= nil and cabin.done and cabin.vehicle == Ride.vehicle then cabin.floor else bottom + (top - bottom) * FLOOR
    local z = floor + 1 -- the middle of a body is a metre above its feet
    if not sits then
        return 0, front - (front - back) * (spot - 1) / (STANDING - 1), z
    end
    local rows = STANDING / 2
    local row = math.floor((spot - 1) / 2)
    local half = if cabin ~= nil and cabin.done and cabin.vehicle == Ride.vehicle then cabin.half else math.min(buffer.readf32(high, 0), WIDEST)
    local x = math.max(0, half - FROM_WALL - cfg.bus_sit_in / 100)
    return if spot % 2 == 1 then -x else x, front - (front - back) * row / (rows - 1) + cfg.bus_sit_on / 100, z + cfg.bus_sit_up / 100
end

local function hold(p: Passenger): (number, number)
    local x, y, z, turn = place(p.stands :: number, p.sits == true)
    if p.sits and p.fix ~= nil then
        x, y, z = x + p.fix[1], y + p.fix[2], z + p.fix[3]
    end
    Game.call("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", p.ped, Ride.vehicle, -1, x, y, z, 0, 0, if turn ~= nil and turn ~= 0 then turn * Host.attach_unit() else 0, false, false, false, false, 2)
    return y, z
end

-- The game's buses have few seats that people can use, so the others sit along the sides or stand, held to the bus.
local function stand(p: Passenger): boolean
    local spot = p.stands or free_standing()
    if spot == nil or p.ped == nil then
        return false
    end
    p.seat, p.stands, p.state, p.since = nil, spot, "aboard", Game.now
    p.sits, p.sat, p.sit_tries, p.look_at = cfg.bus_sit and (not has_seats() or seat_at(spot) ~= nil), false, 0, nil
    p.pose, p.fix, p.fits, p.slips = nil, nil, false, 0
    p.sit_at = if p.sits then Game.now + SITS_AFTER else nil
    Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", p.ped, false, false)
    if not p.sits then
        Game.call("TASK::TASK_STAND_STILL", "h,i32->", p.ped, -1)
    end
    local y, z = hold(p)
    Host.log(string.format("%s %s, %.1f m along and %.1f m up", p.name, if p.sits then "gets a place at the side" else "stands in the aisle", y, z))
    Events.fire("got_on", p)
    return true
end

-- Whether they are where they belong. In the real game a sitting pose let go of the bus, and they stayed hanging outside.
local function slipped(p: Passenger): boolean
    local x, y = Game.position(p.ped)
    local bx, by = Game.position(Ride.vehicle)
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", Ride.vehicle)
    if x == nil or bx == nil or type(heading) ~= "number" then
        return false
    end
    local side, ahead = place(p.stands :: number, true)
    if p.fix ~= nil then
        side, ahead = side + p.fix[1], ahead + p.fix[2]
    end
    local wx = bx + side * math.cos(heading) - ahead * math.sin(heading)
    local wy = by + side * math.sin(heading) + ahead * math.cos(heading)
    return Game.distance(x, y, 0, wx, wy, 0) > SLIPS + Ride.speed() * 0.1
end

local function stand_up(p: Passenger, why: string)
    p.sits, p.look_at, p.sit_at = false, nil, nil
    Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", p.ped, false, false)
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", p.ped, -1)
    hold(p)
    Host.log(p.name .. " " .. why .. ", so they stand")
end

local no_pose = false -- the game has the file but doesn't play it

-- The file of a pose for this one: "" while it loads, nil when there is none.
local function pose_for(p: Passenger): string?
    if no_pose then
        return nil
    elseif p.pose == nil then
        local two = BUS_POSES[Game.call("PED::IS_PED_MALE", "h->b", p.ped) ~= false]
        p.pose = string.format(POSE_FILE, two[math.random(#two)])
    end
    local there = Host.clips_ready(p.pose :: string)
    if there == nil then
        p.pose = nil
        return nil
    end
    return if there then p.pose else ""
end

local function bone_at(ped: string, bone: string): (number?, number, number)
    local number = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash(bone))
    if type(number) ~= "number" or number < 0 then
        return nil, 0, 0
    end
    local x, y, z = Game.call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", ped, number)
    if type(x) ~= "number" or (x == 0 and y == 0) then
        return nil, 0, 0
    end
    x, y, z = Game.call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", Ride.vehicle, x, y, z)
    return if type(x) == "number" then x else nil, y or 0, z or 0
end

-- Where the hips are in a pose is the game's business. So it is asked, and they are moved until the hips are over the seat, and on
-- it, or the feet on the floor where no seat was felt.
local OUTER = { "SKEL_L_UpperArm", "SKEL_R_UpperArm", "SKEL_L_Forearm", "SKEL_R_Forearm", "SKEL_L_Hand", "SKEL_R_Hand", "SKEL_L_Thigh", "SKEL_R_Thigh" }
local REARMOST = { "SKEL_Head", "SKEL_Spine3", "SKEL_L_Forearm", "SKEL_R_Forearm", "SKEL_L_Calf", "SKEL_R_Calf", "SKEL_L_Foot", "SKEL_R_Foot" }
local function settle(p: Passenger)
    local x, y, z = place(p.stands :: number, true)
    local hx, hy, hz = bone_at(p.ped :: string, "SKEL_Pelvis")
    if hx == nil then
        return
    end
    local seat, floor = seat_at(p.stands :: number), z - 1
    local rise: number? = if seat ~= nil then floor + (seat.up - (cabin :: Cabin).floor) + ON_CUSHION - hz else nil
    if rise == nil then
        local lowest = math.huge
        for _, bone in { "SKEL_L_Foot", "SKEL_R_Foot" } do
            local fx, _, fz = bone_at(p.ped :: string, bone)
            lowest = if fx ~= nil then math.min(lowest, fz) else lowest
        end
        rise = if lowest < math.huge then floor + ANKLES - lowest else 0
    end
    local fix = p.fix or { 0, 0, 0 }
    local new = { fix[1] + x - hx, fix[2] + y - hy, fix[3] + rise :: number }
    if math.max(math.abs(new[1]), math.abs(new[2]), math.abs(new[3])) > FIT_MOST then
        Host.log(string.format("%s would have to move %.2f %.2f %.2f m to fit the seat, so they stay", p.name, new[1], new[2], new[3]))
        return
    end
    -- Whatever of them is closest to the side of the bus stays inside.
    local side, out = if x < 0 then -1 else 1, -math.huge
    for _, bone in OUTER do
        local bx = bone_at(p.ped :: string, bone)
        out = if bx ~= nil then math.max(out, side * (bx + x - hx)) else out
    end
    local inward = if cabin ~= nil and cabin.done then math.clamp(out + FLESH - (cabin.half - WALL), 0, FIT_MOST) else 0
    new[1] -= side * inward
    local ahead = 0 -- the same for the rear wall
    if cabin ~= nil and cabin.done then
        for _, bone in REARMOST do
            local bx, by = bone_at(p.ped :: string, bone)
            ahead = if bx ~= nil then math.max(ahead, cabin.rear + WALL + FLESH - (by + y - hy)) else ahead
        end
        ahead = math.min(ahead, FIT_MOST)
    end
    new[2] += ahead
    p.fix = new
    hold(p)
    Host.log(string.format("%s sits, moved %.2f %.2f %.2f m to fit %s, %.2f of it to stay inside and %.2f to clear the rear", p.name, new[1], new[2], new[3], if seat ~= nil then "a seat" else "the floor", inward, ahead))
end

-- With the game's own pose for a bus. True when that is looked after.
local function keep_pose(p: Passenger): boolean
    if p.sat and p.pose ~= nil and slipped(p) then
        p.slips = (p.slips or 0) + 1
        if p.slips :: number > 3 then
            stand_up(p, "was not held by the bus any more")
        else
            hold(p)
        end
        return true
    elseif p.sit_at ~= nil and Game.now >= p.sit_at then
        local file = pose_for(p)
        if file == nil then
            return false
        elseif file == "" then
            if Game.now - p.since > POSE_LOADS then
                stand_up(p, "got no pose in time")
            end
            return true
        end
        p.sit_tries = (p.sit_tries or 0) + 1
        p.sit_at, p.look_at = nil, Game.now + SETTLES
        local fine, why = Host.loop_clip(p.ped :: string, file, POSE_CLIP)
        if not fine then
            Host.log(p.name .. " does not take the pose: " .. tostring(why))
        end
        hold(p)
        return true
    elseif p.pose == nil then
        return false
    elseif p.look_at ~= nil and Game.now >= p.look_at then
        p.look_at = Game.now + LOOKS_AGAIN
        if Host.clip_plays(p.ped :: string, p.pose, POSE_CLIP) then
            p.sat = true
            if not p.fits then
                p.fits = true
                settle(p)
            end
        elseif (p.sit_tries or 0) < SIT_TRIES then
            p.look_at, p.sit_at = nil, Game.now + SITS_AFTER
        else
            no_pose = not p.sat
            stand_up(p, "would not sit")
        end
    end
    return true
end

-- Gets somebody to sit, and sees to it that they stay that way.
local function keep_sitting(p: Passenger)
    if keep_pose(p) then
        return
    end
    if p.look_at ~= nil and Game.now - p.since > SLIPS_AFTER and slipped(p) then
        stand_up(p, "was no longer held by the bus")
        return
    end
    if p.sit_at ~= nil and Game.now >= p.sit_at then
        local tries = (p.sit_tries or 0) + 1
        p.sit_tries, p.sit_at, p.look_at = tries, nil, Game.now + LOOKS_AFTER
        -- how long (until told otherwise), whether to play sitting down, and what the game uses when left alone
        Game.call("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", p.ped, SITTING[(tries - 1) % #SITTING + 1], -1, false, 0, -1.0, false)
    elseif p.look_at ~= nil and Game.now >= p.look_at then
        local tries = p.sit_tries or 0
        if Game.call("TASK::PED_HAS_USE_SCENARIO_TASK", "h->b", p.ped) == true then
            if not p.sat then
                Host.log(string.format("%s sits, pose %d", p.name, (tries - 1) % #SITTING + 1))
            end
            p.sat = true
            p.look_at = Game.now + LOOKS_AGAIN
            return
        end
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", p.ped, false, false)
        if tries < SIT_TRIES then
            p.look_at, p.sit_at = nil, Game.now + SITS_AFTER
            return
        end
        stand_up(p, "would not sit")
    end
end

-- Whether somebody has reached the side of the bus.
local function is_beside(ped: string): boolean
    local bus = Ride.vehicle
    local x, y = Game.position(ped)
    local bx, by = Game.position(bus)
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", bus)
    if x == nil or bx == nil or type(heading) ~= "number" then
        return false
    end
    local low, high = buffer.create(16), buffer.create(16)
    Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", bus), low, high)
    local dx, dy = x - bx, y - by
    local aside, along = dx * math.cos(heading) + dy * math.sin(heading), dy * math.cos(heading) - dx * math.sin(heading)
    local off_x = math.max(buffer.readf32(low, 0) - aside, aside - buffer.readf32(high, 0), 0)
    local off_y = math.max(buffer.readf32(low, 4) - along, along - buffer.readf32(high, 4), 0)
    return math.sqrt(off_x ^ 2 + off_y ^ 2) < AT_THE_SIDE
end

-- No seat for this one: they run to the bus, and only then stand in the aisle.
local function run_to_it(p: Passenger): boolean
    local spot = free_standing()
    if spot == nil then
        return false
    end
    p.stands, p.state, p.since = spot, "boarding", Game.now
    Game.call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", p.ped, Ride.vehicle, -1, 1.0, RUNS)
    return true
end

-- The seats a player and the game's own people have left, spread over the whole vehicle.
local function free_seat(): number?
    local taken: { [number]: boolean } = {}
    for _, p in Passengers.list do
        if p.seat ~= nil then
            taken[p.seat] = true
        end
    end
    local free = {}
    for seat = 0, Passengers.seats() - 1 do
        if not taken[seat] and Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", Ride.vehicle, seat) == true then
            table.insert(free, seat)
        end
    end
    return if #free > 0 then free[math.random(#free)] else nil
end

-- Everyone who waits gets on. Returns how many are not in yet, and how many there was no seat for.
function Passengers.board(): (number, number)
    local busy, no_seat = 0, 0
    tell_seats()
    for _, p in Passengers.list do
        if p.state == "waiting" then
            local seat = free_seat()
            if seat == nil then
                no_seat += if run_to_it(p) then 0 else 1
            else
                p.seat, p.state, p.since = seat, "boarding", Game.now
                Game.call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", p.ped, Ride.vehicle, 6000, seat, 2.0, 0)
            end
        end
        if p.state == "boarding" or p.state == "coming" then
            busy += 1
        end
    end
    return busy, no_seat
end

-- Out of the vehicle, on their feet next to it. They are no longer on the list; returns their ped.
function Passengers.put_off(p: Passenger): string?
    local at = table.find(Passengers.list, p)
    if at ~= nil then
        table.remove(Passengers.list, at)
    end
    local ped = p.ped
    if ped == nil or not Game.exists(ped) then
        return nil
    end
    if p.stands ~= nil and p.state == "aboard" then
        Game.call("ENTITY::DETACH_ENTITY", "h,b,b->", ped, true, false)
    end
    local x, y, z = Game.position(ped)
    if Game.in_vehicle(ped) or p.sits then
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
    end
    if x ~= nil then
        local sx, sy, sz = Spots.around(x, y, z, 6)
        if sx ~= nil then
            Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, sx, sy, sz + 1, false, false, false, 0.0)
        end
    end
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, false)
    return ped
end

-- Gives everyone back to the game: they get off and go about their day.
function Passengers.clear()
    game += 1
    cabin, no_pose = nil, false
    for _, p in table.clone(Passengers.list) do
        local ped = Passengers.put_off(p)
        if ped ~= nil then
            Game.release(ped)
        end
    end
    table.clear(Passengers.list)
    spawner:cleanup("delete")
end

Events.on("tick", function(step)
    spawner:tick(step)
    if cfg.bus_sit and #Passengers.list > 0 and Ride.vehicle ~= nil and Game.exists(Ride.vehicle) then
        local bus = Ride.vehicle :: string
        if cabin == nil or cabin.vehicle ~= bus then
            cabin = open_cabin(bus)
        elseif not cabin.done and look_inside(cabin) then
            for _, p in Passengers.list do -- whoever is on already goes to a seat
                if p.state == "aboard" and p.stands ~= nil and p.ped ~= nil and Game.exists(p.ped) then
                    if p.sits and has_seats() and seat_at(p.stands) == nil then
                        stand_up(p, "found no seat left")
                    else
                        p.fix, p.fits = nil, false
                        hold(p)
                    end
                end
            end
        end
    end
    if #Passengers.list == 0 or Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    for _, p in table.clone(Passengers.list) do
        if p.ped ~= nil and not Game.exists(p.ped) then
            if p.state ~= "coming" and Game.now - p.since > TRY_EVERY then -- the game took them away
                p.ped, p.state, p.seat, p.stands, p.since = nil, "coming", nil, nil, Game.now
                local vehicle = Ride.vehicle
                local x, y, z = if vehicle ~= nil and Game.exists(vehicle) then Game.position(vehicle) else p.x, p.y, p.z
                bring(p, x or p.x, y, z, 3)
            end
        elseif p.state == "boarding" and Ride.vehicle ~= nil and p.ped ~= nil then
            if p.seat == nil then
                local arrived = is_beside(p.ped)
                if arrived or Game.now - p.since > GETS_IN_WITHIN then
                    if not arrived then
                        Host.log(p.name .. " did not reach the bus in time, so they are put in it")
                    end
                    stand(p)
                end
            elseif Game.in_vehicle(p.ped) then
                p.state, p.since = "aboard", Game.now
                Events.fire("got_on", p)
            elseif Game.now - p.since > GETS_IN_WITHIN + NEVER_IN and stand(p) then
                continue
            elseif Game.now - p.since > GETS_IN_WITHIN then
                Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p.ped, Ride.vehicle, p.seat)
            end
        elseif p.state == "aboard" and p.sits and p.ped ~= nil and Ride.vehicle ~= nil then
            keep_sitting(p)
        end
    end
end)

-- So that you can see what a change does.
for _, key in { "bus_sit_up", "bus_sit_in", "bus_sit_on" } do
    Settings.on_change(key, function()
        if Ride.vehicle == nil or not Game.exists(Ride.vehicle) then
            return
        end
        for _, p in Passengers.list do
            if p.sits and p.state == "aboard" and p.ped ~= nil and Game.exists(p.ped) then
                hold(p)
            end
        end
    end)
end
Events.on("ended", Passengers.clear)
Events.on("unload", function()
    Passengers.clear()
    for _, two in BUS_POSES do
        for _, who in two do
            Host.drop_clips(string.format(POSE_FILE, who))
        end
    end
end)

return Passengers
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
