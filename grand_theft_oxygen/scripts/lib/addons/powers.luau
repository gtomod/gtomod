-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: evolved zombies use their kind's special power. This runs the warning, the power and the rest
-- after it. The powers themselves are listed in powers.luau.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Notices = require("@/ui/notices")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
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
    local everyone = table.clone(Zombies.people())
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

local function begin(z: Zombies.Zombie, power: any, target: string, player: string)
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
        dx = 0,
        dy = 1,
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
end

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
        if power == nil or not Game.exists(z.ped) then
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
