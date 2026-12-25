-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What the things Bob sells do. The list itself is in bob.luau.

local Bob = require("@/bob")
local Events = require("@/core/events")
local FreshAir = require("@/core/fresh_air")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Hits = require("@/core/hits")
local Host = require("@/host")
local Look = require("@/ui/look")
local Puffs = require("@/ui/puffs")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local BREATH_REACH = 30.0 -- metres
local FOCUS = 0 -- the game keeps focus in this slot
local DROPS_A_FRAME = 2 -- zombies, for the big breath
local FAN = "prop_am_fan_stand_01a"
local FAN_REACH = 6.0
local FAN_LASTS = 45.0
local DOWN_MS = 1500
local STAMINA = 540 -- ped config flag: never out of breath
local ARMOR_TAKES = 0.75 -- of every blow
local LOADS_FOR = 6.0 -- seconds; a gun arrives a few frames after it is bought
local LOADS_EVERY = 0.3
local BOUGHT = 0xE5191663 -- the game's reason for getting ammo
local SPLASH_REST = 0.15 -- seconds between splashes, so a shotgun's pellets make one

local cfg = Rules.values
local Gear = {}

Settings.number({ tab = "Rounds", key = "water_focus", label = "Focus from water", help = "How much of your focus meter one bottle fills.", unit = "%", default = 35, min = 5, max = 100, step = 5, presets = { 20, 35, 50, 100 } })
Settings.number({ tab = "Rounds", key = "food_health", label = "Health from food", help = "How much of your health one bite to eat gives back.", unit = "%", default = 40, min = 5, max = 100, step = 5, presets = { 20, 40, 60, 100 } })

Settings.number({ tab = "Rounds", key = "armor_strength", label = "Body armor takes", help = "How much damage it soaks up before it is worn out.", default = 150, min = 25, max = 500, step = 25, presets = { 100, 150, 250, 500 } })
Settings.number({ tab = "Rounds", key = "adrenaline_seconds", label = "Adrenaline lasts", help = "No zombie can hold you, and bites do half the damage.", unit = " s", default = 30, min = 10, max = 120, step = 5, presets = { 20, 30, 60, 90 } })

Gear.plugs = false -- bites do half the damage
Gear.armor = 0 -- how much harm it still takes

local owned: { [number]: any } = {}
local to_load: { [number]: { since: number, next: number } } = {} -- guns on their way
local rush_until = 0.0
local rush_lasts = 1.0
local rushing: string? = nil -- who has the adrenaline
local next_splash = 0.0
local to_drop: { Zombies.Zombie } = {} -- those the big breath has yet to drop
local logged_focus = false
local fullest = 13.0 -- the most focus seen so far; the meter ends at 13 at first and grows with the story
local whose = "" -- Jason and Lucia each have their own
local next_focus = 0.0

local function cloud(x: number, y: number, z: number, wide: number, count: number)
    for i = 1, count do
        local turn = i / count * math.pi * 2
        Puffs.add({ x = x, y = y, z = z, vx = math.cos(turn) * wide, vy = math.sin(turn) * wide, vz = 0.4, life = 0.7, size = 0.9, thick = 0.7, color = Look.FRESH })
    end
end

local function fill_ammo(player: string, weapon: number): (boolean, string)
    local ammo = Game.call("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", player, weapon)
    if type(ammo) ~= "number" or ammo == 0 then
        return false, "Hold a gun first"
    end
    local most = buffer.create(16)
    if Game.call("WEAPON::GET_MAX_AMMO_BY_TYPE", "h,buf,u32->b", player, most, ammo) ~= true or buffer.readi32(most, 0) <= 0 then
        return false, "Bob has no ammo for that one"
    end
    local full = buffer.readi32(most, 0)
    local now = Game.call("WEAPON::GET_PED_AMMO_BY_TYPE", "h,u32->i32", player, ammo)
    if type(now) == "number" and now >= full then
        return false, "That one is full already"
    end
    Game.call("WEAPON::SET_PED_AMMO_BY_TYPE", "h,u32,i32,u32->", player, ammo, full, BOUGHT)
    return true, "Filled up"
end

-- How much focus there is, or nil when the game does not say.
local function focus_now(player: string): number?
    if not Game.valid(player) then
        return nil
    end
    local now = Game.call("PLAYER::_GET_PLAYER_SPECIAL_ABILITY_METER", "h,i32->f32", player, FOCUS)
    if type(now) ~= "number" or now ~= now then
        return nil
    end
    if player ~= whose then
        whose, fullest = player, 13.0
    end
    fullest = math.max(fullest, now)
    return now
end

-- Puts some in, and says whether there was room for it.
local function add_focus(player: string, percent: number): boolean
    local before = focus_now(player)
    Game.call("PLAYER::_CHANGE_PED_SPECIAL_ABILITY_METER", "h,i32,f32,b,b->", player, FOCUS, fullest * percent / 100, true, false)
    local after = focus_now(player)
    if not logged_focus then
        logged_focus = true
        Host.log(string.format("focus: was %s, now %s, the most seen is %.1f", tostring(before), tostring(after), fullest))
    end
    return before == nil or after == nil or after > before + 0.05 or before < fullest - 0.5
end

-- Water fills part of the game's own focus meter, which slows time while you aim.
local function water(player: string): (boolean, string)
    if Game.call("PLAYER::IS_SPECIAL_ABILITY_ENABLED", "h,i32->b", player, FOCUS) ~= true then
        return false, "You have no focus to fill up yet"
    end
    if not add_focus(player, cfg.water_focus) then
        return false, "Your focus is full"
    end
    return true, "Refreshing. Your head clears"
end

local function food(player: string): (boolean, string)
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
    if type(most) ~= "number" or type(now) ~= "number" or most <= 0 then
        return false, "You cannot eat right now"
    elseif now >= most then
        return false, "You are not hungry"
    end
    local after = math.min(most, now + math.ceil(most * cfg.food_health / 100))
    Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, after, Game.NOBODY, false, false)
    return true, "That hit the spot"
end

local function medicine(player: string): (boolean, string)
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
    if type(most) ~= "number" or type(now) ~= "number" or most <= 0 then
        return false, "Not right now"
    elseif now >= most then
        return false, "There is nothing wrong with you"
    end
    Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, most, Game.NOBODY, false, false)
    return true, "Good as new. Mostly"
end

-- What the last game did to you is not part of the next one.
Settings.switch({ tab = "Options", key = "start_healthy", label = "Start with full health", help = "Heals you when a game begins. Off: you go on with what you have.", default = true })
Events.on("started", function()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Settings.values.start_healthy and Game.exists(player) and not Game.dead(player) and medicine(player) then
        Host.log("you start with full health")
    end
end)

-- All your health and focus at once.
function Gear.second_wind(player: string): (boolean, string)
    local healed = medicine(player)
    local focus = Game.call("PLAYER::IS_SPECIAL_ABILITY_ENABLED", "h,i32->b", player, FOCUS) == true
    focus = focus and add_focus(player, 100)
    return healed or focus, if healed or focus then "Good as new" else "you are fine as you are"
end

-- Ammo for every gun you have used in this game, and for those that Bob sells.
function Gear.refill(player: string): (boolean, string)
    local guns = Hits.guns()
    for _, item in Bob.sells :: { any } do
        if item.gun and table.find(guns, item.weapon) == nil then
            table.insert(guns, item.weapon)
        end
    end
    local filled = 0
    for _, gun in guns do
        if Game.call("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,b->b", player, gun, 0, false) == true and fill_ammo(player, gun) then
            filled += 1
        end
    end
    return filled > 0, if filled > 0 then "Your guns are full" else "your guns are full already"
end

local function calm_down()
    if rushing ~= nil then
        Host.log("adrenaline: over")
        if Game.exists(rushing) then
            Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", rushing, STAMINA, false)
        end
        rushing = nil
    end
    rush_until = 0.0
    Grab.slippery = false
end

local function adrenaline(player: string): (boolean, string)
    if rushing ~= nil then
        return false, "One at a time. Doctor's orders"
    end
    rush_lasts = cfg.adrenaline_seconds
    rushing, rush_until = player, Game.now + rush_lasts
    Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", player, STAMINA, true)
    Grab.free(player)
    Grab.slippery = true
    local focus = "not yours yet"
    if Game.call("PLAYER::IS_SPECIAL_ABILITY_ENABLED", "h,i32->b", player, FOCUS) == true then
        local was = focus_now(player)
        add_focus(player, 100)
        focus = string.format("was %s, now %s", tostring(was), tostring(focus_now(player)))
    end
    Host.log(string.format("adrenaline: works for %d s; focus: %s", rush_lasts, focus))
    return true, "nothing can hold you for " .. rush_lasts .. " seconds"
end

-- How many seconds the adrenaline has left, and how many it had.
function Gear.rush(): (number, number)
    return if rushing ~= nil then math.max(0, rush_until - Game.now) else 0, rush_lasts
end

local function armor(): (boolean, string)
    if Gear.armor >= cfg.armor_strength then
        return false, "Yours is still like new"
    end
    Gear.armor = cfg.armor_strength
    return true, "Snug. Mind the bite marks"
end

-- What is left of a blow from a zombie once your gear has had its share.
function Gear.softens(damage: number): number
    if rushing ~= nil then
        damage *= 0.5
    end
    if Gear.armor > 0 then
        local takes = math.min(damage * ARMOR_TAKES, Gear.armor)
        Gear.armor -= takes
        damage -= takes
    end
    return damage
end

function Gear.big_breath(player: string): (boolean, string)
    local x, y, z = Game.position(player)
    if x == nil then
        return false, "Not here"
    end
    local dropped = 0
    for _, zombie in table.clone(Zombies.list) do
        local zx, zy, zz = nil, 0.0, 0.0
        if Game.exists(zombie.ped) then
            zx, zy, zz = Game.position(zombie.ped)
        end
        if zx ~= nil and not zombie.boss and table.find(to_drop, zombie) == nil and Game.distance(x, y, z, zx, zy, zz) <= BREATH_REACH then
            Grab.break_hold(zombie.ped)
            table.insert(to_drop, zombie)
            dropped += 1
        end
    end
    if dropped == 0 then
        return false, "Keep it until there are zombies about"
    end
    cloud(x, y, z, 9, 14)
    return true, string.format("%d of them down", dropped)
end

local function fan(player: string): (boolean, string)
    local x, y, z = Game.position(player)
    if x == nil or Game.in_vehicle(player) then
        return false, "Not in here"
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0
    FreshAir.open(x - math.sin(heading) * 1.2, y + math.cos(heading) * 1.2, z - 0.9, FAN_REACH, FAN_LASTS, FAN)
    return true, "It is right in front of you"
end

-- Hands over something from the list. Returns whether it worked, and a few words to show.
function Gear.give(item: any, player: string): (boolean, string)
    if item.does == "ammo" then
        return fill_ammo(player, Hits.weapon(player))
    elseif item.does == "water" then
        return water(player)
    elseif item.does == "food" then
        return food(player)
    elseif item.does == "medicine" then
        return medicine(player)
    elseif item.does == "adrenaline" then
        return adrenaline(player)
    elseif item.does == "armor" then
        return armor()
    elseif item.does == "fan" then
        return fan(player)
    elseif item.does == "breath" then
        return Gear.big_breath(player)
    elseif item.does == "plugs" then
        if Gear.plugs then
            return false, "You are wearing them"
        end
        Gear.plugs = true
        return true, "They suit you"
    elseif item.weapon ~= nil then
        -- A new gun can take the place of an old one, so it may be gone again.
        if to_load[item.weapon] ~= nil or (owned[item.weapon] ~= nil and Game.call("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,b->b", player, item.weapon, 0, false) ~= false) then
            return false, "You have it already"
        end
        if not Host.give_weapon(player, item.weapon) then
            return false, "The game would not hand it over"
        end
        owned[item.weapon] = item
        if item.gun then
            to_load[item.weapon] = { since = Game.now, next = Game.now + LOADS_EVERY }
        end
        return true, "All yours"
    end
    return false, "Bob has run out"
end

-- Bob's extras stop working. The weapons themselves are yours to keep.
function Gear.clear()
    table.clear(owned)
    table.clear(to_load)
    table.clear(to_drop)
    Gear.plugs = false
    Gear.armor = 0
    calm_down()
end

Zombies.soften(Gear.softens)

Events.on("tick", function()
    if Game.now >= next_focus or next_focus > Game.now + 5 then
        next_focus = Game.now + 1
        focus_now(Game.call("PLAYER::PLAYER_PED_ID", "->h")) -- so that we know how much fits in
    end
    for _ = 1, math.min(DROPS_A_FRAME, #to_drop) do
        local zombie = table.remove(to_drop, 1) :: Zombies.Zombie
        if table.find(Zombies.list, zombie) ~= nil and Game.exists(zombie.ped) then
            Game.kill(zombie.ped, Game.NOBODY)
        end
    end
    if rushing ~= nil and Game.now >= rush_until then
        calm_down()
    end
    for weapon, load in to_load do
        if Game.now >= load.next then
            load.next = Game.now + LOADS_EVERY
            local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
            local got = Game.exists(player) and Game.call("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,b->b", player, weapon, 0, false) == true
            if got then
                local loaded, words = fill_ammo(player, weapon)
                Host.log(string.format("gun 0x%08X arrived, ammo: %s", weapon, if loaded then "filled" else words))
            end
            if got or Game.now - load.since > LOADS_FOR then
                to_load[weapon] = nil
                if not got then
                    Host.log(string.format("gun 0x%08X did not arrive", weapon))
                end
            end
        end
    end
end)

Events.on("hit", function(z, _, weapon)
    local item = owned[weapon]
    if item == nil then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y, height = Game.position(z.ped)
    if item.damage ~= nil and not Game.dead(z.ped) then
        Hits.bonus(z, item.damage, player)
    end
    if item.knock and not z.boss and not Game.dead(z.ped) then
        Game.knock_over(z.ped, DOWN_MS)
    end
    if item.slow then
        Zombies.stagger(z, true)
    end
    if item.splash == nil or x == nil or Game.now < next_splash then
        return
    end
    next_splash = Game.now + SPLASH_REST
    cloud(x, y, height + 0.3, item.reach, 8)
    for _, other in table.clone(Zombies.list) do
        if other ~= z and Game.exists(other.ped) then
            local ox, oy, oz = Game.position(other.ped)
            if ox ~= nil and Game.distance(x, y, height, ox, oy, oz) <= item.reach then
                Hits.splash(other, item.splash, player)
            end
        end
    end
end)

return Gear
