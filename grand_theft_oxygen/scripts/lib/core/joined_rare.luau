-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The rare zombies in one file, because VISE takes 256 files at most.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["rare"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Grand Theft Oxygen: the rare zombies of the Gruesome look. They turn up among the others now and then, in a body of their
-- own that the characters setup makes. One whose body is not in the game never comes.
--
--   name      as its character is called; the model is found by it, as in kinds.luau
--   key       the start of its settings
--   percent   so many of a hundred zombies are one of these (a setting)
--   after     seconds before the first one can come, and in Rounds from which round on
--   round     in Rounds it always comes in every round that this goes into (a setting)
--   most      how many at once (a setting), and many: from how many on its setting warns. A guess, no PC has shown it yet
--   speed, health, bite   as in kinds.luau
--   thick     how thick its arms and legs are, times a person's
--   mouth     where its breath comes out: metres above the middle of the body
--   tough     so many times the shots take a limb off
--   whole     nothing comes off before it has only this part of its health left
--   halves    it can be blown in half
--   boss      with a health bar and a word before it comes. It leaves after `stays` seconds.
--   burns     it is on fire
--
-- Its model needs the cuts for limbs that come off: see split.py beside the models.
--
-- Models, all CC BY 4.0, changed by us: "Zombie Hazmat" by LxNazarov, "Zombie {DRAFT}" by AspectStudios, "Zombie: The Burnt"
-- by CatBYTE Studio (K3NMA), "Bloodthirsty Zombie Monster" by ItsKrish7, "GORETHAX // The Chainbound Devourer" by Atahan3D.

return {
    { name = "Hazmat Zombie", key = "hazmat", label = "Hazmat suit", percent = 3.25, most = 3, many = 8, after = 0, from_round = 2, speed = 0.8, health = 1.5, bite = 1, thick = 1.3, mouth = 0.62 },
    { name = "Torn Up Zombie", key = "torn", label = "Torn-up one", percent = 3.25, most = 3, many = 5, after = 0, from_round = 2, speed = 1, health = 1.2, bite = 1.2, thick = 1.1, mouth = 0.62, halves = true },
    { name = "Burnt Zombie", key = "burnt", label = "Burnt one", percent = 2.25, most = 2, many = 8, after = 30, from_round = 3, speed = 0.9, health = 1.2, bite = 1, thick = 0.9, mouth = 0.62, burns = true },
    { name = "Bloodthirsty Zombie", key = "blood", label = "Bloodthirsty", percent = 1.75, most = 5, many = 8, after = 90, from_round = 5, speed = 1.05, health = 4, bite = 1.6, thick = 1.9, mouth = 0.8, tough = 2, halves = true },
    { name = "Gorethax", key = "gorethax", label = "Gorethax", percent = 1.25, most = 1, many = 4, after = 180, from_round = 8, round = 10, speed = 0.7, health = 12, bite = 2, thick = 3.2, mouth = 0.8, tough = 2, whole = 0.3, boss = true, stays = 240 },
}
end

parts["addons/rare"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: rare zombies with a body of their own, in the Gruesome look. Who there is stands in rare.luau.
--
-- For each zombie that turns, dice are thrown for each of them. The next zombie that you don't see then gets that body; when
-- there is none for a while, one is brought in from out of your sight. So nobody changes before your eyes, unless the player
-- wants many of them.
--
-- The burnt one is on fire. The game's own fire never took on him while he was protected from it, it would hurt him, and it is
-- hard to see on a person. So he wears flames that are only an effect: the game's torch, on a few of his bones. That one is known
-- to work from Kerosene by ACDevkit (MIT). Never play an effect whose name is only a guess (bug 101).
-- You burn with the game's own fire, for a short time and never to death, and with the same flames.

local Bodies = require("@/core/joined")("core/body_parts")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Look = require("@/core/joined_screens")("ui/look")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Shield = require("@/core/joined_2")("core/shield")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")

local TAB = "Rare"
local IN_MODES = { Outbreak = true, Rounds = true, Swarm = true, ["Free Roam"] = true }
local THINK_EVERY = 0.25
local OUT_OF_SIGHT = 18.0 -- metres
local WAITS = 12.0 -- seconds for one that you don't see, then one is brought in
local AWAY = 35.0 -- metres
local MOST_WAITING = 2
local MOST = 150 -- as many as there can be zombies: "Most at once" under Victims
local PLENTY = 10 -- percent. From there on one becomes it as soon as it turns, seen or not, and from the start
local WORD_AGAIN = 60.0 -- seconds between two words about a boss
local AHEAD, ALL_AHEAD, BESIDE_YOU = 5.0, 8.0, 2.7 -- metres, for those that are put in front of you
local HOLD_AGAIN = 3.0 -- seconds
local ROOM = 1.6 -- times the usual between two of them, when all are shown side by side
local MOST_FLAMES = 8 -- how many burn with the game's fire at once. The others glow
local WARNED = 6.0 -- seconds between the word and the boss
local AGAIN = 10.0 -- seconds, when there was no place for one
local ARRIVES = 12.0 -- seconds until one that never came is written off

local FLAMES, OWN, GLOW, OFF = "Flames", "The game's own fire", "Glow and smoke", "Off"
local EFFECTS_IN, FLAME = "core", "ent_amb_fire_torch"
local BURNING_BONES = { -- and which lost parts take each away, by the numbers of cuts.luau
    { bone = "SKEL_Spine3", gone = { 15 } },
    { bone = "SKEL_Pelvis", gone = { 16 } },
    { bone = "SKEL_Head", gone = { 1, 15 } },
    { bone = "SKEL_L_Forearm", gone = { 4, 5, 15 } },
    { bone = "SKEL_R_Forearm", gone = { 7, 8, 15 } },
    { bone = "SKEL_L_Thigh", gone = { 11, 16 } },
    { bone = "SKEL_R_Thigh", gone = { 14, 16 } },
}
local IN_FULL, FEWER = 3, 3 -- so many of them burn all over; the others on so many bones, the first ones above
local BURNS_ON = 8.0 -- seconds, after he is dead
local ALIGHT_AGAIN = 3.0 -- seconds
local BESIDE = 4.0 -- metres
local HOT = 0.25 -- of your health: with less than that you are put out at once
local HURT_LATELY = 0.6 -- seconds
local TRACED = 12 -- lines in the log

local List = require("@/core/joined_rare")("rare") :: { any }
local cfg = Settings.values

Settings.switch({ tab = TAB, key = "rare", label = "Rare zombies", help = "Now and then one with a body of its own. Only in the Gruesome look.", default = true })
Settings.info({
    tab = TAB,
    key = "rare_has",
    label = "Their characters",
    help = "The characters setup adds them.",
    has_help = true,
    text = function(): string
        local missing = 0
        for _, one in List do
            missing += if Kinds.installed(one.kind) == nil then 1 else 0
        end
        return if missing == 0 then "all in the game" elseif missing == #List then "not in the game" else string.format("%d of %d missing", missing, #List)
    end,
})
local show: ({ any }) -> ()
Settings.action({
    tab = TAB,
    key = "rare_show_all",
    label = "Show all five",
    help = "They stand still in front of you, for a good look. No game has to be running.",
    closes = true,
    run = function()
        show(List)
    end,
})
for _, one in List do
    one.kind = Kinds.make({ name = one.name, realistic = Kinds.model_for(one.name), speed = one.speed, health = one.health, bite = one.bite, mouths = { cartoony = one.mouth, base = one.mouth } })
    Kinds.own(one.kind)
    Settings.switch({ tab = TAB, key = "rare_" .. one.key, label = one.label, help = "Off, it never comes.", default = true })
    local often = "rare_" .. one.key .. "_percent"
    Settings.number({
        tab = TAB,
        key = often,
        label = function(): string
            local percent = cfg[often]
            return one.label .. ": " .. (if percent > 0 then string.format("about 1 in %d", math.round(100 / percent)) else "never")
        end,
        help = (if one.boss then "At 0% he only comes in his rounds, see below." else "How many of the zombies are one of these. 0% is never.")
            .. " Over 100% in all, they share: two at 100% are half and half.",
        unit = "%",
        default = one.percent,
        min = 0,
        max = 100,
        step = 0.25,
        presets = { 0, 1, 2, 5, 10, 25, 50, 100 },
    })
    local most = "rare_" .. one.key .. "_most"
    Settings.number({
        tab = TAB,
        key = most,
        label = function(): string
            return one.label .. ": most at once" .. (if cfg[most] > one.many then ", may slow the game" else "")
        end,
        help = string.format('More than %d can slow the game down on some PCs. "Most at once" under Victims counts for all zombies together.', one.many),
        unit = "",
        default = one.most,
        min = 1,
        max = MOST,
        step = 1,
        presets = { 1, 2, 3, 5, 10, 24, MOST },
    })
end
Settings.number({ tab = TAB, key = "rare_boss_round", label = "Gorethax comes in every", help = "Only in Rounds: every round that this goes into. 0 leaves it to chance.", unit = " rounds", default = 10, min = 0, max = 50, step = 1, presets = { 0, 5, 10, 20 } })
Settings.number({ tab = TAB, key = "rare_boss_health", label = "Gorethax: his health", help = "Times that of an ordinary zombie.", unit = "x", default = 12, min = 2, max = 50, step = 1, presets = { 6, 12, 20, 40 } })
Settings.choice({ tab = TAB, key = "rare_fire", label = "The burnt one burns with", help = "Flames are only an effect. The game's own fire is harder to see, and he may throw himself about.", default = FLAMES, options = { FLAMES, OWN, GLOW, OFF } })
Settings.number({ tab = TAB, key = "rare_flame_size", label = "How big his flames are", help = "Smaller ones cost less.", unit = "x", default = 1.5, min = 0.25, max = 3, step = 0.25, presets = { 0.5, 1, 1.5, 2 } })
Settings.switch({ tab = TAB, key = "rare_fire_you", label = "He sets you on fire", help = "When he holds you for too long. Break free in time and nothing happens.", default = true })
Settings.number({ tab = TAB, key = "rare_fire_after", label = "On fire after", help = "So long he has to hold you.", unit = " s", default = 1.5, min = 0, max = 5, step = 0.5, presets = { 0.5, 1.5, 3 } })
Settings.number({ tab = TAB, key = "rare_fire_for", label = "You burn for", help = "Then it goes out. It also goes out before it kills you.", unit = " s", default = 2.5, min = 0.5, max = 10, step = 0.5, presets = { 1, 2.5, 5 } })

type Wish = { one: any, since: number, at: number, coming: number?, asked: boolean, says: boolean, plenty: boolean }
local wishes: { Wish } = {}
local began, round = 0.0, 0
local next_think = 0.0
local game = 0
local word_at = -math.huge
local ready_to_be: { [any]: boolean } = {} -- turned a moment ago
local lines = 0

local function note(text: string)
    lines += 1
    if lines <= 40 then
        Host.log("rare: " .. text)
    end
end

local function player_ped(): string
    return Game.call("PLAYER::PLAYER_PED_ID", "->h")
end

local function about(): boolean
    local mode = Outbreak.mode
    return cfg.rare and Kinds.gruesome() and Outbreak.phase ~= "off" and mode ~= nil and IN_MODES[mode.name] == true
end

-- How many of this one there are, with those that are on their way.
local function count(one: any): number
    local n = 0
    for _, z in Zombies.list do
        n += if z.rare == one then 1 else 0
    end
    for _, wish in wishes do
        n += if wish.one == one then 1 else 0
    end
    return n
end

local function has_room(one: any): boolean
    return count(one) < cfg["rare_" .. one.key .. "_most"]
end

local function share_of(one: any): number
    return if cfg["rare_" .. one.key] then cfg["rare_" .. one.key .. "_percent"] else 0
end

-- With many bosses only the first of them is worth a word.
local function may_say(): boolean
    if Game.now - word_at < WORD_AGAIN then
        return false
    end
    word_at = Game.now
    return true
end

local function wish_for(one: any, asked: boolean, plenty: boolean?)
    local says = one.boss and not plenty and (asked or may_say())
    if says then
        Notices.say("The ground shakes. Something big is on its way")
        Sounds.at("stomp", player_ped())
    end
    table.insert(wishes, { one = one, since = Game.now, at = Game.now + (if says then WARNED else 0), asked = asked, says = says, plenty = plenty == true })
    note(one.name .. " is on its way")
end

local function become(z: any, one: any, says: boolean)
    if one.boss then
        Zombies.crown(z, cfg.rare_boss_health, false)
        z.extra_air = one.stays
    end
    z.rare = one
    local kind = table.clone(one.kind)
    if one.boss then
        kind.health = 1 -- it has got it from the crown
    end
    Zombies.become_rare(z, kind)
    if says then
        Notices.say(one.name .. " is here. Aim for the head, or keep away from him")
    end
end

local function sees(z: any): boolean
    local x, y, height = Game.position(z.ped)
    local px, py, pz = Game.position(player_ped())
    if x == nil or px == nil then
        return true
    end
    return Game.distance(x, y, height, px, py, pz) < OUT_OF_SIGHT or Game.call("CAMERA::IS_SPHERE_VISIBLE", "v3,f32->b", x, y, height, 1.5) == true
end

local function fits(z: any): boolean
    return z.rare == nil and z.gruesome and not z.evolved and not z.boss and not z.officer and not z.hidden and not z.flees and not Zombies.is_lying(z) and Game.exists(z.ped) and not Game.dead(z.ped) and not Grab.is_holding(z.ped)
end

local function bring(wish: Wish)
    local x, y, height = Spots.near(player_ped(), AWAY, true)
    if x == nil then
        wish.at = Game.now + AGAIN
        return
    end
    wish.coming = Game.now
    local this_game = game
    Zombies.spawn(x, y, height, function(z)
        if this_game ~= game then
            return
        end
        local i = table.find(wishes, wish)
        if z ~= nil and i ~= nil then
            table.remove(wishes, i)
            become(z, wish.one, wish.says)
        else
            wish.coming, wish.at = nil, Game.now + AGAIN
        end
    end, true)
end

local function grant()
    for i = #wishes, 1, -1 do
        local wish = wishes[i]
        if wish.coming ~= nil then
            if Game.now - wish.coming > ARRIVES then
                table.remove(wishes, i)
            end
        elseif Game.now >= wish.at then
            local got = nil
            for z in ready_to_be do
                if got == nil and fits(z) and not sees(z) then
                    got = z
                end
            end
            if got ~= nil then
                ready_to_be[got] = nil
                table.remove(wishes, i)
                become(got, wish.one, wish.says)
            elseif wish.asked or not wish.plenty and (wish.one.boss or Game.now - wish.since > WAITS) then
                bring(wish)
            end
        end
    end
end

Events.on("turned", function(z)
    if not about() or z.rare ~= nil or not z.gruesome then
        return
    end
    ready_to_be[z] = true
    local all, might = 0, {}
    for _, one in List do
        local share = share_of(one)
        local early = if Outbreak.mode.name == "Rounds" then round < one.from_round else Game.now - began < one.after
        if share > 0 and (share >= PLENTY or Outbreak.phase == "active" and not early and #wishes < MOST_WAITING) and has_room(one) and Kinds.installed(one.kind) ~= nil then
            all += share
            table.insert(might, one)
        end
    end
    local dice = math.random() * math.max(100, all)
    for _, one in might do
        dice -= share_of(one)
        if dice < 0 then
            if share_of(one) < PLENTY then
                wish_for(one, false)
            elseif fits(z) then
                ready_to_be[z] = nil
                become(z, one, one.boss and may_say())
            else
                wish_for(one, false, true)
            end
            return
        end
    end
end)

Events.on("round", function(number)
    round = number
    for _, one in List do
        local every = cfg.rare_boss_round
        if one.round ~= nil and every > 0 and number % every == 0 and about() and cfg["rare_" .. one.key] and has_room(one) and Kinds.installed(one.kind) ~= nil then
            wish_for(one, false)
        end
    end
end)

local told = 0

-- Fire ------------------------------------------------------------------------------------------------

type Fire = { ped: string, lit_at: number, health: number?, held_at: number?, looked: number }
local fires: { [any]: Fire } = {}
local you_burn: number? = nil -- since when
local you_wear: string? = nil -- your body then

local function light(ped: string)
    Game.call("FIRE::START_ENTITY_FIRE", "h,f32,i32,i32->", ped, 0.0, 0, 0)
end

-- The flames that somebody wears.
type Worn = { ped: string, off: any, size: number, on: number, handles: { [string]: number }, ends: number? }
local worn: { [string]: Worn } = {}
local flames_fail = false
local in_vain = 0 -- how often the game gave none

local function take_off(ped: string)
    local w = worn[ped]
    if w ~= nil then
        worn[ped] = nil
        for _, handle in w.handles do
            Game.call("GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32,b->", handle, false)
        end
    end
end

local function is_gone(off: any, parts: { number }): boolean
    for _, part in parts do
        if off ~= nil and off[part] then
            return true
        end
    end
    return false
end

-- `off` is what he has lost, as cuts.luau keeps it.
local function wear_flames(ped: string, off: any, on: number)
    if flames_fail or not Game.exists(ped) then
        return
    elseif Game.call("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "u32->b", Host.hash(EFFECTS_IN)) ~= true then
        Game.call("STREAMING::REQUEST_NAMED_PTFX_ASSET", "u32->", Host.hash(EFFECTS_IN))
        return
    end
    if worn[ped] ~= nil and worn[ped].size ~= cfg.rare_flame_size then
        take_off(ped)
    end
    local w = worn[ped] or { ped = ped, off = off, size = cfg.rare_flame_size, on = on, handles = {}, ends = nil }
    worn[ped] = w
    w.off, w.on = off, on
    for i, one in BURNING_BONES do
        local handle = w.handles[one.bone]
        if i > on or is_gone(off, one.gone) then
            if handle ~= nil then
                w.handles[one.bone] = nil
                Game.call("GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32,b->", handle, false)
            end
        elseif handle == nil or Game.call("GRAPHICS::DOES_PARTICLE_FX_LOOPED_EXIST", "i32->b", handle) == false then
            w.handles[one.bone] = nil
            local bone = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, Host.signed_hash(one.bone))
            if type(bone) == "number" and bone >= 0 then
                Game.call("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", Host.hash(EFFECTS_IN))
                local new = Game.call("GRAPHICS::_START_PTFX_LOOPED_ON_ENTITY_BONE", "u32,h,i32,v3,v3,f32,b,b,b,b,i32->i32", Host.hash(FLAME), ped, bone, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, w.size, false, false, false, false, 0)
                if type(new) == "number" and new > 0 then
                    w.handles[one.bone] = new
                    if told < TRACED then
                        told += 1
                        note(string.format("flames on %s, number %d", one.bone, new))
                    end
                elseif new == nil then
                    flames_fail = true -- the game doesn't know the call, and it is in the log already
                    return
                else
                    in_vain += 1
                    if in_vain >= TRACED then
                        flames_fail = true
                        note("the game gives no flames, so he gets smoke and glow")
                    end
                end
            end
        end
    end
end

local function put_out(ped: string)
    if Game.exists(ped) then
        Game.call("FIRE::STOP_ENTITY_FIRE", "h,b,b->", ped, true, true)
    end
end

local function burning(ped: string): boolean
    return Game.call("FIRE::IS_ENTITY_ON_FIRE", "h->b", ped) == true
end

local function health_of(ped: string): number?
    local health = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    return if type(health) == "number" then health else nil
end

local function put_you_out()
    if you_burn ~= nil then
        you_burn = nil
        put_out(player_ped())
        for ped in table.clone(worn) do
            if ped == you_wear then
                take_off(ped)
            end
        end
        you_wear = nil
    end
end

-- Whoever caught it only by standing beside one of them.
local function spare_the_others(spots: { { number } })
    if #spots == 0 then
        return
    end
    local function spare(ped: string)
        if not Game.exists(ped) or not burning(ped) then
            return
        end
        local px, py, pz = Game.position(ped)
        for _, spot in spots do
            if px ~= nil and Game.distance(spot[1], spot[2], spot[3], px, py, pz) < BESIDE then
                put_out(ped)
                return
            end
        end
    end
    local meant = {}
    for _, other in Zombies.list do
        if other.rare ~= nil and other.rare.burns then
            meant[other.ped] = true
        else
            spare(other.ped)
        end
    end
    for _, ped in Zombies.people() do
        if not meant[ped] then
            spare(ped)
        end
    end
    if you_burn == nil then
        spare(player_ped())
    end
end

-- So long he has to hold you. In infection combat he lets go sooner by himself, so there it is half of that.
local function holds_for(): number
    local brief = (Grab :: any).is_brief
    if brief ~= nil and brief() then
        return math.min(cfg.rare_fire_after, (cfg.inf_hold or 1) / 2)
    end
    return cfg.rare_fire_after
end

-- Gives where it is, if it burns.
local function tend(z: any, flames: boolean, number: number): { number }?
    local fire = fires[z]
    if fire == nil or fire.ped ~= z.ped then
        if fire ~= nil then
            take_off(fire.ped)
            Shield.fireproof[fire.ped] = nil
        end
        fire = { ped = z.ped, lit_at = -math.huge, health = nil, held_at = nil, looked = 0 }
        fires[z] = fire
    end
    local f = fire :: Fire
    local proof = if cfg.rare_fire == OWN then nil else true
    if Shield.fireproof[z.ped] ~= proof then
        Shield.fireproof[z.ped] = proof
        Shield.set_again(z)
    end
    if cfg.rare_fire == FLAMES and flames then
        wear_flames(z.ped, z.off_parts, if number <= IN_FULL then #BURNING_BONES else FEWER)
    else
        take_off(z.ped)
    end
    flames = flames and cfg.rare_fire == OWN
    local on = burning(z.ped)
    if not flames then
        if on then
            put_out(z.ped)
        end
    elseif not on and Game.now - f.lit_at > ALIGHT_AGAIN then
        f.lit_at = Game.now
        light(z.ped)
        if told < TRACED then
            told += 1
            note(string.format("the burnt one is lit, health %s", tostring(health_of(z.ped))))
        end
    end
    -- What the fire takes from him he gets back. What you do to him counts.
    local health = health_of(z.ped)
    if health ~= nil and f.health ~= nil and health < f.health and on and not Hits.lately(z, HURT_LATELY) then
        Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", z.ped, f.health, Game.NOBODY, false, false)
        if told < TRACED then
            told += 1
            note(string.format("the fire took %d health from the burnt one", f.health - health))
        end
    else
        f.health = health
    end
    -- You
    local _, by = Grab.on_you()
    if by ~= z.ped or not cfg.rare_fire_you or cfg.rare_fire == OFF or Rules.values.harmless then
        f.held_at = nil
    else
        f.held_at = f.held_at or Game.now
        if you_burn == nil and Game.now - (f.held_at :: number) >= holds_for() then
            you_burn = Game.now
            f.held_at = Game.now + cfg.rare_fire_for -- a second time only after that
            you_wear = player_ped()
            light(player_ped())
            if cfg.rare_fire == FLAMES then
                wear_flames(player_ped(), nil, #BURNING_BONES)
            end
            Notices.say("You are on fire! Get away from him")
        end
    end
    local x, y, height = Game.position(z.ped)
    return if on and x ~= nil then { x, y, height } else nil
end

local function tend_you()
    if you_burn == nil then
        return
    end
    local ped = player_ped()
    local now, full = health_of(ped), Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped)
    local low = now ~= nil and type(full) == "number" and now < full * HOT
    if Game.now - you_burn >= cfg.rare_fire_for or low or Game.dead(ped) then
        put_you_out()
    end
end

local function smoulder(z: any)
    local x, y, height = Game.position(z.ped)
    if x == nil then
        return
    end
    Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x, y, height + 0.2, 255, 110, 20, 4.0, 5.0 + 2.0 * math.sin(Game.now * 11))
    local bare = cfg.rare_fire == FLAMES and (worn[z.ped] == nil or next(worn[z.ped].handles) == nil) -- then the puffs have to do it
    if cfg.rare_fire ~= OWN and math.random() < (if bare then 0.3 else 0.12) then
        Puffs.add({ x = x + (math.random() - 0.5) * 0.5, y = y + (math.random() - 0.5) * 0.5, z = height + math.random() * 0.8, vz = 0.7, life = 1.0, size = 0.35, thick = 0.6, color = if math.random() < (if bare then 0.2 else 0.5) then Look.SMOKE else Look.FLAME })
    end
end

local watch_flames: () -> ()
Events.on("tick", function()
    tend_you()
    if Outbreak.phase == "off" then
        return
    end
    local thinks = Game.now >= next_think
    if thinks then
        watch_flames()
        next_think = Game.now + THINK_EVERY
        if about() or #wishes > 0 then
            grant()
        end
    end
    local spots, lit = {}, 0
    for _, z in Zombies.list do
        if thinks and z.rare ~= nil and z.own_body and Shield.apart[z.ped] == nil then
            Shield.apart[z.ped] = true
        end
        if z.rare ~= nil and z.rare.burns and z.own_body and Game.exists(z.ped) and not Game.dead(z.ped) then
            lit += 1
            if thinks then
                table.insert(spots, tend(z, lit <= MOST_FLAMES, lit))
            end
            if cfg.rare_fire ~= OFF and lit <= MOST_FLAMES then
                smoulder(z)
            end
        end
    end
    spare_the_others(spots)
end)

local function gone(z: any)
    ready_to_be[z] = nil
    Shield.apart[z.ped] = nil
    local fire = fires[z]
    if fire ~= nil then
        fires[z] = nil
        Shield.fireproof[fire.ped] = nil
        put_out(fire.ped)
        if worn[fire.ped] ~= nil then
            worn[fire.ped].ends = Game.now + BURNS_ON
        end
    end
end
Events.on("died", gone)
Events.on("removed", gone)

function watch_flames()
    for ped, w in table.clone(worn) do
        if not Game.exists(ped) or (w.ends ~= nil and Game.now >= w.ends) then
            take_off(ped)
        elseif w.ends ~= nil then
            wear_flames(ped, w.off, w.on) -- a limb can still come off him
        end
    end
end

Events.on("starting", function() -- before the first ones turn
    game += 1
    began, round, lines, told, word_at = Game.now, 0, 0, 0, -math.huge
    flames_fail, in_vain = false, 0
end)
Events.on("ended", function()
    game += 1
    put_you_out()
    for z in table.clone(fires) do
        gone(z)
    end
    for ped in table.clone(worn) do
        take_off(ped)
    end
    table.clear(Shield.fireproof)
    table.clear(Shield.apart)
    table.clear(wishes)
    table.clear(ready_to_be)
end)
Host.on_unload(function()
    put_you_out()
    for ped in table.clone(worn) do
        take_off(ped)
    end
end)

-- To look at them -----------------------------------------------------------------------------------------

local function testing(): boolean
    return Outbreak.phase == "off" or (Outbreak.mode ~= nil and Outbreak.mode.name == "Testing")
end

-- Those that were put in front of you while another game runs. In the Testing mode the mode itself keeps them.
local placed: { [any]: number } = {} -- when it was told to stand still

local function put_there(which: { any })
    local ped = player_ped()
    local x, y, height = Game.position(ped)
    if x == nil then
        return
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0.0
    local fx, fy = -math.sin(heading), math.cos(heading)
    local this_game = game
    for i, one in which do
        local side = (i - (#which + 1) / 2) * BESIDE_YOU
        local ahead = if #which > 1 then ALL_AHEAD else AHEAD
        local sx, sy = x + fx * ahead + fy * side, y + fy * ahead - fx * side
        local ground = Spots.under(sx, sy, height + 1.5)
        Zombies.spawn(sx, sy, if ground ~= nil and math.abs(ground - height) < 4 then ground + 1 else height, function(z)
            if z == nil then
                return
            elseif this_game ~= game or Outbreak.phase == "off" then
                Zombies.remove(z)
                return
            end
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", z.ped, math.atan2(-(x - sx), y - sy))
            placed[z] = -math.huge
            become(z, one, false)
        end, true)
    end
end

local function keep_still()
    for z, at in placed do
        if table.find(Zombies.list, z) == nil then
            placed[z] = nil
        elseif cfg.rare_still and Game.now - at > HOLD_AGAIN then
            placed[z] = Game.now
            Zombies.hold(z, HOLD_AGAIN * 2)
        elseif not cfg.rare_still and at > 0 then
            placed[z] = -math.huge
            z.still_until = math.min(z.still_until, Game.now)
        end
    end
end
Events.on("tick", keep_still)
Events.on("ended", function()
    table.clear(placed)
end)

-- In front of you. With no game running the Testing mode does it: there nothing else goes on, and nobody can hurt you.
function show(which: { any })
    local there, these, missing = {}, {}, {}
    for _, one in which do
        if Kinds.installed(one.kind) ~= nil then
            local kind = table.clone(one.kind)
            kind.gruesome = true
            kind.room = if #which > 1 then ROOM else nil
            kind.become = function(z: any)
                become(z, one, false)
            end
            table.insert(there, one)
            table.insert(these, kind)
        else
            table.insert(missing, one.name)
        end
    end
    if #missing > 0 then
        Notices.say(table.concat(missing, ", ") .. (if #missing == 1 then " is" else " are") .. " not in the game. Run the characters setup")
    end
    if #these > 0 and testing() then
        Outbreak.show_these(these)
    elseif #these > 0 then
        put_there(there)
    end
end

local function picked(): any
    for _, one in List do
        if one.label == cfg.rare_pick then
            return one
        end
    end
    return List[1]
end

local names = {}
for _, one in List do
    table.insert(names, one.label)
end
Settings.choice({ tab = TAB, key = "rare_pick", label = "Which one", help = "For the two lines below.", default = names[1], options = names })
Settings.action({
    tab = TAB,
    key = "rare_put",
    label = "Put it in front of me",
    help = "It stands still, for a good look. No game has to be running.",
    closes = true,
    run = function()
        show({ picked() })
    end,
})
Settings.action({
    tab = TAB,
    key = "rare_now",
    label = "Bring that one now",
    help = "While a game is running: it comes from out of your sight, and fights.",
    closes = true,
    run = function()
        local one = picked()
        if testing() then
            show({ one })
        elseif Kinds.installed(one.kind) == nil then
            Notices.say(one.label .. " is not in the game. Run the characters setup")
        else
            wish_for(one, true)
        end
    end,
})
Settings.switch({ tab = TAB, key = "rare_still", label = "Keep them still", help = "Those that you put in front of you. Off lets them loose.", default = true })
for from, to in { rare_still = "test_freeze", test_freeze = "rare_still" } do -- the Testing mode has the same switch
    Settings.on_change(from, function(on)
        if cfg[to] ~= on then
            Settings.set(to, on)
        end
    end)
end
Settings.action({
    tab = TAB,
    key = "rare_away",
    label = "Take them away",
    help = "Those that you put in front of you. A game that is running goes on.",
    closes = true,
    run = function()
        for z in table.clone(placed) do
            Zombies.remove(z)
        end
        table.clear(placed)
        if Outbreak.phase ~= "off" and testing() then
            Outbreak.finish("All gone")
        end
    end,
})

-- How thick the parts of these are, for where a shot hit.
for _, one in List do
    Bodies.wider(one.kind.model, one.thick)
end

return true
end

parts["addons/cuts"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: arms, legs and heads come off the rare zombies of rare.luau, and some of them are blown in half.
--
-- The game's own way to take a limb off knows only its own people. The models of these are cut already, with both ends closed,
-- and the plugin (plugins/gto-bodies.asi, source in native/gto-cuts.c) hides what is off, in every frame. What comes off flies
-- away as with the others: core/fallen.luau. The plugin takes a limb off whomever it is told, so only these are ever named.
--
-- How many shots it takes, what a lost leg does and how long things lie there is set with the limbs of the others.

local Bleeds = require("@/core/joined")("core/bleeds")
local Bodies = require("@/core/joined")("core/body_parts")
local Events = require("@/core/events")
local Fallen = require("@/core/joined")("core/fallen")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local TELL, SAYS = "gto.cuts", "gto.cuts.says"
local TAB = "Rare"
local HEAD, UPPER, LOWER = 1, 15, 16 -- the plugin's numbers; arms and legs are those of core/body_parts.luau
local FULL = 100000
local ANSWERS_WITHIN = 5.0 -- seconds
local LATELY = 0.7 -- seconds between a hit and the death it brings
local HEAVY = 2 -- what a shotgun counts for
local DOWN_MS, DOWN_AGAIN = 3000, 2.5
local FEW = 0.35 -- of its health: with less than that a shotgun can tear one in half
local LOGGED = 60

Settings.switch({ tab = TAB, key = "rare_limbs", label = "Their limbs come off", help = "Arms, legs and heads. Needs Blood on Gory.", default = true })
Settings.number({ tab = TAB, key = "rare_head", label = "Heads come off", help = "Chance when a shot in the head kills one. A shotgun or a sniper rifle always does it.", unit = "%", default = 50, min = 0, max = 100, step = 5, presets = { 0, 25, 50, 100 } })
Settings.number({ tab = TAB, key = "rare_halves", label = "Blown in half", help = "Chance for the torn-up one and Bloodthirsty, by an explosion or a shotgun in the body.", unit = "%", default = 60, min = 0, max = 100, step = 5, presets = { 0, 30, 60, 100 } })

local cfg = Rules.values

type Body = { ped: string, shots: { [string]: number }, off: { [number]: boolean }, count: number, body_at: number, head_at: number, down_until: number?, again_at: number, dx: number, dy: number }
type Asked = { z: any, hex: string, part: number, at: number, dx: number, dy: number, gone: number? }
local bodies: { [any]: Body } = {}
local waiting: { Asked } = {}
local ready, asked = false, false
local lines, taken = 0, 0

local function note(text: string)
    lines += 1
    if lines <= LOGGED then
        Host.log("cuts: " .. text)
    end
end

local function in_hex(ped: string): string
    return (string.gsub(ped, ".", function(c)
        return string.format("%02x", string.byte(c))
    end))
end

local function player_ped(): string
    return Game.call("PLAYER::PLAYER_PED_ID", "->h")
end

local function body_of(z: any): Body
    local b = bodies[z]
    if b == nil or b.ped ~= z.ped then
        b = { ped = z.ped, shots = {}, off = {}, count = 0, body_at = -math.huge, head_at = -math.huge, down_until = nil, again_at = 0.0, dx = 0.0, dy = 0.0 }
        bodies[z] = b
        z.off_parts = b.off -- also for rare.luau
    end
    return b :: Body
end

-- Whether anything may come off this one now. A dead one too, as long as it lies there.
local function may(z: any): boolean
    return ready and Bodies.has_cuts(z) and cfg.blood == "Gory" and Game.exists(z.ped)
end

-- A boss keeps everything until he is nearly done.
local function gives(z: any): boolean
    if not may(z) then
        return false
    end
    local whole = z.rare.whole
    return (whole == nil or Game.dead(z.ped) or Zombies.health_left(z) <= whole)
end

local function is_off(b: Body, part: number): boolean
    if b.off[part] then
        return true
    elseif part == HEAD or part == 4 or part == 5 or part == 7 or part == 8 then
        return b.off[UPPER] == true or (part == 4 or part == 7) and b.off[part + 1] == true
    elseif part == UPPER or part == LOWER then
        return b.off[UPPER] == true or b.off[LOWER] == true
    end
    return b.off[LOWER] == true or (part == 10 or part == 13) and b.off[part + 1] == true
end

local function away_from_you(z: any): (number, number)
    local x, y = Game.position(z.ped)
    local px, py = Game.position(player_ped())
    if x == nil or px == nil then
        return 1, 0
    end
    local far = math.max(0.1, math.sqrt((x - px) ^ 2 + (y - py) ^ 2))
    return (x - px) / far, (y - py) / far
end

local function take(z: any, part: number, dx: number?, dy: number?)
    local b = body_of(z)
    if is_off(b, part) then
        return
    end
    local gone = nil
    if (part == 5 or part == 8 or part == 11 or part == 14) and b.off[part - 1] then
        gone = part - 1
    end
    local ax, ay = away_from_you(z)
    local missing = {}
    for off in b.off do
        table.insert(missing, off)
    end
    z.cut_off = missing -- what the half that flies doesn't have either
    b.off[part] = true
    table.insert(waiting, { z = z, hex = in_hex(z.ped), part = part, at = Game.now, dx = dx or ax, dy = dy or ay, gone = gone })
    Host.tell_plugin(TELL, string.format("off %s %d", in_hex(z.ped), part))
end

local function finish(z: any)
    if Game.exists(z.ped) and not Game.dead(z.ped) then
        Hits.bonus(z, FULL, player_ped())
    end
end

local function came_off(a: Asked)
    local z = a.z
    taken += 1
    if not Game.exists(z.ped) then
        return
    end
    Fallen.fall(z, a.part, a.dx, a.dy, a.gone)
    Fallen.paint(z.ped, a.part)
    local spot = Bodies.bone(z.ped, if a.part == HEAD then "SKEL_Neck0" elseif a.part >= UPPER then "SKEL_Spine1" else Bodies.cut_at(a.part))
    if spot ~= nil and Bleeds.ready() then
        Bleeds.at(Bleeds.FLESH, spot.x, spot.y, spot.z, 0.3, math.atan2(a.dy, a.dx), if a.part >= UPPER then 0.9 else 0.45)
    end
    if a.part == HEAD or a.part == UPPER or a.part == LOWER then
        z.headless = z.headless or a.part ~= LOWER
        Grab.break_hold(z.ped, true)
        finish(z)
        return
    end
    local b = body_of(z)
    b.count += 1
    if a.part >= 9 and not Game.dead(z.ped) then
        if z.boss or cfg.limb_leg == "Kills it" then
            finish(z)
        else
            z.lame = true
            Zombies.stagger(z, true)
            b.down_until, b.again_at = b.down_until or Game.now + cfg.limb_lasts, 0.0
        end
    end
end

Host.on_plugin(SAYS, function(text: string)
    local fits = string.match(text, "^ready (%d)$")
    if fits ~= nil then
        ready = fits == "1"
        Host.log("cuts: " .. (if ready then "the rare zombies can lose limbs" else "nothing comes off the rare zombies in this game"))
        return
    elseif text == "fault" then
        ready = false
        table.clear(waiting)
        Host.log("cuts: the plugin has stopped, nothing more comes off")
        return
    end
    local what, hex, rest = string.match(text, "^(%a+) (%x+) (.+)$")
    if what == "shares" then
        note("part " .. rest .. ": its helper bone has no place of its own in this game, a ring of skin may stay")
        return
    elseif what ~= "off" and what ~= "no" then
        return
    end
    local part = if what == "off" then tonumber(string.match(rest, "^(%d+)")) else nil
    for i, a in waiting do
        if a.hex == hex and (what == "no" or a.part == part) then
            table.remove(waiting, i)
            if what == "off" then
                note(string.format("part %s is off a %s", rest, a.z.rare.name))
                came_off(a)
            else
                note(string.format("part %d stays on: %s", a.part, rest))
                body_of(a.z).off[a.part] = nil
            end
            return
        end
    end
end)

local function in_two(z: any, dx: number?, dy: number?): boolean
    if not z.rare.halves or math.random() * 100 >= cfg.rare_halves then
        return false
    end
    take(z, if math.random() < 0.5 then UPPER else LOWER, dx, dy)
    return true
end

Events.on("struck", function(z, head)
    if gives(z) then
        Bleeds.ask("cuts")
        Fallen.prepare(z, "arm")
        if head then
            body_of(z).head_at = Game.now
        end
    end
end)

Events.on("landed", function(z, hits, head)
    if not may(z) then
        return
    end
    local b, weight = body_of(z), Bodies.shot_weight()
    if head then
        b.head_at = Game.now
        return
    end
    if not gives(z) then
        return
    end
    local counted = {}
    for _, hit in hits do
        local limb = hit.limb
        if limb == nil then
            if weight >= HEAVY and not counted.body then
                counted.body = true
                b.body_at = Game.now
                if Zombies.health_left(z) < FEW and in_two(z) then
                    return
                end
            end
        elseif not counted[limb.name] and b.count < cfg.limb_most and not (limb.leg and cfg.limb_leg == "Never comes off") then
            counted[limb.name] = true
            b.shots[limb.name] = (b.shots[limb.name] or 0) + weight
            local part = limb.first + (if hit.piece == 1 then 2 else 1)
            if b.shots[limb.name] >= cfg.limb_shots * (z.rare.tough or 1) and not is_off(b, part) then
                b.shots[limb.name] = 0
                take(z, part)
            end
        end
    end
end)

local ARMS, LEGS = { 4, 5, 7, 8 }, { 10, 11, 13, 14 }
local function one_of(b: Body, parts: { number }): number?
    local left = {}
    for _, part in parts do
        if not is_off(b, part) then
            table.insert(left, part)
        end
    end
    return if #left > 0 then left[math.random(#left)] else nil
end

Events.on("blow", function(z, blow)
    if not may(z) then
        return
    end
    local b = body_of(z)
    b.dx, b.dy = blow.dx or 0, blow.dy or 0
    local dead = Game.dead(z.ped)
    if blow.how == "blast" then
        b.body_at = Game.now
        if not cfg.limb_blasts or not gives(z) or in_two(z, blow.dx, blow.dy) then
            return
        end
        for _ = 1, math.random(1, 2) do
            local part = one_of(b, if math.random() < 0.5 then ARMS else LEGS)
            if part ~= nil and b.count < cfg.limb_most then
                take(z, part, blow.dx, blow.dy)
            end
        end
        if dead and math.random() < 0.3 then
            take(z, HEAD, blow.dx, blow.dy)
        end
    elseif not gives(z) then
        return
    elseif blow.how == "car" then
        local part = one_of(b, LEGS)
        if cfg.limb_cars and part ~= nil and b.count < cfg.limb_most then
            take(z, part, blow.dx, blow.dy)
        end
    elseif blow.how == "blade" and cfg.limb_blades then
        if blow.neck ~= nil and not z.boss and math.random() * 100 < (if blow.neck == "chops" then cfg.limb_behead else cfg.limb_behead_knife) then
            take(z, HEAD)
        elseif blow.heavy then
            b.shots.blade = (b.shots.blade or 0) + 1
            local part = one_of(b, ARMS)
            if b.shots.blade >= cfg.limb_shots * (z.rare.tough or 1) and part ~= nil and b.count < cfg.limb_most then
                b.shots.blade = 0
                take(z, part)
            end
        end
    end
end)

Events.on("killed", function(z, kill)
    if not may(z) then
        return
    end
    local b = body_of(z)
    if kill.headshot or Game.now - b.head_at < LATELY then
        if Bodies.shot_weight() >= HEAVY or math.random() * 100 < cfg.rare_head then
            take(z, HEAD)
        end
    elseif Game.now - b.body_at < LATELY then
        in_two(z, if b.dx ~= 0 then b.dx else nil, if b.dx ~= 0 then b.dy else nil)
    end
end)

Events.on("tick", function()
    if not asked and cfg.rare_limbs and Game.exists(player_ped()) then
        asked = true
        Host.tell_plugin(TELL, "hello")
    end
    for i = #waiting, 1, -1 do
        if Game.now - waiting[i].at > ANSWERS_WITHIN then
            table.remove(waiting, i)
            note("the plugin does not answer")
        end
    end
    for z, b in bodies do
        if b.down_until ~= nil and Game.exists(z.ped) and not Game.dead(z.ped) then
            if Game.now >= b.down_until then
                b.down_until = nil
                finish(z)
            elseif Game.now >= b.again_at then
                b.again_at = Game.now + DOWN_AGAIN
                Game.knock_over(z.ped, DOWN_MS)
            end
        end
    end
end)

-- A body that was let go of can still be drawn, so the plugin forgets it by itself.
Events.on("removed", function(z)
    bodies[z] = nil
end)
Events.on("ended", function()
    if taken > 0 then
        Host.log(string.format("cuts: %d came off", taken))
    end
    Bleeds.let_go("cuts")
    table.clear(bodies)
    table.clear(waiting)
    lines, taken = 0, 0
end)

-- For testers.
local ORDER = { 4, 10, 8, 14, HEAD }
local HALVES = { UPPER, LOWER }
local function nearest(can: (any) -> boolean): any
    local x, y, height = Game.position(player_ped())
    local best, near = nil, math.huge
    for _, z in Zombies.list do
        local zx, zy, zz = nil, 0.0, 0.0
        if may(z) and can(z) then
            zx, zy, zz = Game.position(z.ped)
        end
        local far = if x ~= nil and zx ~= nil then Game.distance(x, y, height, zx, zy, zz) else math.huge
        if far < near then
            best, near = z, far
        end
    end
    if best == nil then
        Notices.say(if cfg.blood ~= "Gory" then "Set Blood to Gory first" elseif not cfg.rare_limbs then 'Switch "Their limbs come off" on first' elseif not ready then "Limbs can't come off in this game version. See vise.log" else "No rare zombie near that can lose it")
    end
    return best
end
Settings.action({
    tab = TAB,
    key = "rare_cut_now",
    label = "Take a limb off one",
    help = "For trying it out. The nearest rare zombie: left forearm, left shin, right arm, right leg, head.",
    run = function()
        local z = nearest(function(z)
            return not is_off(body_of(z), HEAD)
        end)
        for _, part in if z ~= nil then ORDER else {} do
            if not is_off(body_of(z), part) then
                take(z, part)
                return
            end
        end
    end,
})
Settings.action({
    tab = TAB,
    key = "rare_half_now",
    label = "Blow one in half",
    help = "For trying it out. The nearest torn-up one or Bloodthirsty.",
    run = function()
        local z = nearest(function(z)
            return z.rare.halves == true and not is_off(body_of(z), UPPER)
        end)
        if z ~= nil then
            take(z, HALVES[math.random(2)])
        end
    end,
})

return true
end

parts["core/infection"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Infection combat, the other way zombies can fight you. The settings pick it; without that nothing in here does anything.
--
-- Those who have just turned hit and kick with the game's own fighting. How much a blow hurts matters little: each one
-- that lands may infect you, and whoever is infected turns and loses. Those who have evolved get hold of you as well.
-- That is up to the game when it does so by itself, and then its own ways to get free count. When it doesn't, there is a short
-- hold of ours that ends by itself, with no keys to press. Every hold ends in one of three ways: nothing, a scratch, or a bite.
--
-- A blow you block or step away from never lands, so it can't infect you. Armor makes it less likely, blows from
-- behind and a crowd around you more.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Gear = require("@/core/joined")("core/gear")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Stage = require("@/ui/stage")
local UseKey = require("@/core/joined_2")("core/use_key")
local Zombies = require("@/core/zombies")

local TAB = "Combat"
local CLASSIC, INFECTION = "Classic", "Infection"
local AUTO, GAME, OURS = "Automatic", "Only the game's own", "Only the mod's"
local ARMS_LENGTH = 3.5 -- metres: from further off it was no blow
local CROWD = 3.0 -- metres in which others count as around you
local CROWD_MOST = 4 -- as many of them at most
local SAME_BLOW = 0.35 -- seconds in which one zombie lands one blow
local NOT_A_BLOW = 0.15 -- seconds after harm by the mod itself
local FLOOR = 0.2 -- of your health; blows take you no lower
local BEHIND = -0.35 -- the cosine of the angle from which on it is behind you
local COUGHS = 3.0 -- seconds from one of your coughs to the next
local SURELY_DEAD = 1.5 -- seconds after which you should be
local SAYS_FOR = 2.5
local BITTEN_FOR = 1.5
local FLASH_FOR, FLASH = 0.6, 0.35 -- seconds it takes to go, and how thick it is at first
local HARM_SHOWS = 0.3 -- seconds after which a scratch has to have cost you health
local LANDS_AFTER = 0.35 -- seconds into a swing at which it hits whoever is still there
local SWING_LASTS = 1.2 -- seconds after which it is the next one
local SWING_REACH = 1.4 -- metres
local UNFELT = 3 -- swings in a row that did nothing, after which one point of harm tells whether god mode is on
local A_MOMENT = 1.1 -- seconds from one look at who is within reach to the next, at most
local LOGGED = 30 -- blows and holds written to vise.log in each game
local MANY = 100000
local LONGEST_BITE = 6.0 -- seconds after which no hold of ours can still be going
local TOLD = "told_infection"
local GETS_UP = 8.0 -- seconds in which nothing infects you after a mission has put you back

Settings.choice({ tab = TAB, key = "combat", label = "Combat", help = "Infection: they hit and grapple, and each time may infect you. Then you lose. Classic: they grab and bite.", default = INFECTION, options = { CLASSIC, INFECTION } })
local function percent(key: string, label: string, help: string, default: number, most: number, presets: { number }, was: number?)
    Settings.number({ tab = TAB, key = key, label = label, help = help, unit = "%", default = default, was = was, min = 0, max = most, step = 1, presets = presets })
end
percent("inf_hit", "A blow infects you", "The chance for each blow that lands. One you block or dodge never counts.", 4, 100, { 0, 2, 4, 7, 15 })
percent("inf_bite", "A grapple infects you", "The chance that it ends in a bite.", 15, 100, { 0, 5, 15, 30, 50 })
percent("inf_scratch", "A grapple scratches you", "The chance that it only hurts. What is left of 100 is getting away unharmed.", 35, 100, { 0, 15, 25, 35, 50 }, 25)
Settings.number({ tab = TAB, key = "inf_scratch_harm", label = "Damage of a scratch", help = "Health you lose to it.", default = 12, min = 0, max = 100, step = 1, presets = { 0, 6, 12, 25 } })
percent("inf_harm", "Damage of a blow", "How much of the game's own damage is left.", 25, 100, { 0, 25, 50, 100 })
Settings.switch({ tab = TAB, key = "inf_deadly", label = "Damage can kill you", help = "Off: blows and scratches leave you a bit of health, so only an infection ends it.", default = false })
Settings.choice({ tab = TAB, key = "inf_grapple", label = "Who grapples how", help = "Automatic: the mod's short hold, until the game grapples you by itself. Then only the game's.", default = AUTO, options = { AUTO, GAME, OURS } })
Settings.number({ tab = TAB, key = "inf_rest", label = "Time between grapples", help = "The mod's own, from one to the next, whichever zombie does it.", unit = " s", default = 4, was = 8, min = 2, max = 60, step = 1, presets = { 4, 8, 15, 30 } })
Settings.number({ tab = TAB, key = "inf_hold", label = "The mod's hold lasts", help = "Until you are free, or it bites. There is nothing to press.", unit = " s", default = 1, min = 0.5, max = 4, step = 0.5, presets = { 0.5, 1, 2, 3 } })
Settings.number({ tab = TAB, key = "inf_escape", label = "Time to get free", help = "Out of the game's own grapple faster than this, and it does nothing to you.", unit = " s", default = 1.5, min = 0, max = 6, step = 0.5, presets = { 0, 1, 1.5, 3 } })
Settings.choice({ tab = TAB, key = "inf_blows", label = "Who hits how", help = "Automatic: one that stands before you without hitting strikes by itself. Step back or block.", default = AUTO, options = { AUTO, GAME } })
Settings.number({ tab = TAB, key = "inf_every", label = "Time between blows", help = "For each zombie that strikes by itself. In a crowd there is one every half of that.", unit = " s", default = 3, min = 1, max = 15, step = 0.5, presets = { 1.5, 3, 5, 8 } })
percent("inf_behind", "More likely from behind", "Added to the chance to be infected.", 50, 200, { 0, 50, 100 })
percent("inf_crowd", "More likely in a crowd", "Added for each other zombie right next to you, four at most.", 10, 100, { 0, 10, 25, 50 }, 25)
percent("inf_armor", "Less likely with armor", "Taken off that chance while Bob's armor lasts.", 50, 100, { 0, 50, 75, 100 })
Settings.number({ tab = TAB, key = "inf_time", label = "Time until you turn", help = "Once you are infected. There is no cure.", unit = " s", default = 10, min = 0, max = 300, step = 5, presets = { 0, 10, 30, 60, 180 } })
Settings.number({ tab = TAB, key = "inf_saves", label = "Infections you get over", help = "How many in each game do nothing to you.", default = 0, min = 0, max = 10, step = 1, presets = { 0, 1, 2, 3 } })
Settings.switch({ tab = TAB, key = "inf_leaps", label = "They leap at you too", help = "The tackles of Classic. Off here, whatever Tackles says.", default = false })
Settings.switch({ tab = TAB, key = "inf_says", label = "Say how it went", help = "A few words on the screen, from when one gets hold of you to how it ends.", default = true })
Settings.switch({ tab = TAB, key = "inf_flash", label = "Flash when it hurts", help = "The screen goes red for a moment after a bite, and orange after a scratch.", default = true })
Settings.switch({ tab = TAB, key = "inf_god", label = "Blows count in god mode", help = "The game says nothing about blows then, so a swing from close up counts as one.", default = true })

local cfg = Rules.values
local Infection = {}

type Theirs = { z: Zombies.Zombie, since: number, rolled: boolean }
local infected: { at: number, till: number, z: Zombies.Zombie? }? = nil
local turned_at: number? = nil -- when you turned, until that is known to have worked
local saves = 0 -- how many you have got over
local next_grab, last_near = 0.0, -math.huge
local next_cough = 0.0
local spared_until = -math.huge
local health: number? = nil -- yours, in the frame before
local blow_at: { [Zombies.Zombie]: number } = {}
local theirs: Theirs? = nil -- a grapple of the game's own
local game_grapples = false -- it has been seen to do that, since the mod was loaded
local logged = 0
local blows, holds = 0, 0
local title, words, says_until = "", "", -math.huge
local tone: { number }? = nil -- the color of those words
local flash: { number }?, flash_at = nil, -math.huge
local bitten_until = -math.huge -- so long it says how you were infected, before the time you have left
local caught = ""
local hold: { at: number, till: number }? = nil -- the mod's own, while it lasts
local expects: { health: number, at: number }? = nil -- what a scratch should have left you
local close_for = 0.0 -- seconds one of them was within reach of you
local told_god = false
local god = false -- harm took nothing from you, so the game says nothing about blows either
local reach: { [Zombies.Zombie]: number } = {} -- when they were last right in front of you
type Swing = { at: number, seen: boolean }
local swings: { [Zombies.Zombie]: Swing } = {}
local WINDS_UP = 0.45 -- seconds from when you can see it strike until it lands
local PULLS_BACK = 0.25 -- seconds its arm stays out after that
local STRIKE_REACH = 1.6 -- metres; further off than that when it lands, and it misses
local STRIKE_HARM = 20 -- health, before "Damage of a blow"
local FIRST_WAIT = 0.6 -- seconds one that has just got to you waits at least
local GETS_CLOSE, FOLLOWS_FROM = 1.8, 2.3 -- metres: nearer than the first the game's own fighting takes over, until you are further than the second
local SHOULDER, SHOULDER_UP = 0.15, 0.35 -- metres from the middle of your body to where it strikes
local RIGHT_ARM, LEFT_ARM = 4, 3 -- as the game counts them
type Strike = { lands: number, landed: boolean, left: boolean }
local strikes: { [Zombies.Zombie]: Strike } = {} -- those of the mod's own that are going on
local came: { [Zombies.Zombie]: number } = {} -- when they got to you, or last struck
local next_strike, struck, missed, blocked = 0.0, 0, 0, 0
local nameless = 0 -- times you lost health up close and the game named nobody
local swung, unfelt = 0, 0 -- all of them, and those in a row that the game said nothing about

local function log(text: string)
    if logged < LOGGED then
        logged += 1
        Host.log("infection: " .. text)
    end
end

local function you(): string
    return Game.call("PLAYER::PLAYER_PED_ID", "->h")
end

-- Whether the settings ask for it, and you are somebody who can be infected.
function Infection.on(): boolean
    return cfg.combat == INFECTION and Zombies.you == nil
end

local function fits(z: Zombies.Zombie): boolean
    return Infection.on() and z.size <= 1 and not z.headless
end

local function say(big: string, small: string, seconds: number, color: { number }?)
    title, words, says_until, tone = big, small, Game.now + seconds, color
end

local function flashes(color: { number })
    flash, flash_at = color, Game.now
end

local function health_of(ped: string): number?
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    return if type(now) == "number" then now else nil
end

local function lowest(player: string): number
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    return if cfg.inf_deadly or type(most) ~= "number" then 0 else math.ceil(most * FLOOR)
end

local function from_behind(z: Zombies.Zombie, player: string): boolean
    local x, y = Game.position(z.ped)
    local px, py = Game.position(player)
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player)
    if x == nil or px == nil or type(heading) ~= "number" then
        return false
    end
    local dx, dy = x - px, y - py
    return (dx * -math.sin(heading) + dy * math.cos(heading)) / math.max(math.sqrt(dx * dx + dy * dy), 0.01) < BEHIND
end

local function near(player: string, within: number, but: Zombies.Zombie?): { Zombies.Zombie }
    local list = {}
    local px, py, pz = Game.position(player)
    if px == nil then
        return list
    end
    for _, z in Zombies.list do
        if z ~= but and z.lies_until == nil and Game.exists(z.ped) and not Game.dead(z.ped) then
            local x, y, height = Game.position(z.ped)
            if x ~= nil and Game.distance(x, y, height, px, py, pz) <= within then
                table.insert(list, z)
            end
        end
    end
    return list
end

-- The chance to be infected by this one now, in percent.
function Infection.odds(z: Zombies.Zombie, player: string, chance: number): number
    local more = 1 + (if from_behind(z, player) then cfg.inf_behind / 100 else 0)
    more += math.min(#near(player, CROWD, z), CROWD_MOST) * cfg.inf_crowd / 100
    if Gear.armor > 0 then
        more *= 1 - cfg.inf_armor / 100
    end
    return math.clamp(chance * more * z.bite, 0, 100) -- some kinds bite worse than others
end

local function rolls(chance: number): boolean
    return math.random() * 100 < chance
end

local function turn(player: string)
    local by = if infected ~= nil and infected.z ~= nil and Game.exists(infected.z.ped) then infected.z.ped else Game.NOBODY
    infected = nil
    say("YOU TURNED", "One of them now", 5)
    Host.log("infection: you turned")
    if Zombies.spare ~= nil and Zombies.spare(player, MANY) <= 0 then
        spared_until = Game.now + GETS_UP
        return -- a quest takes it from here
    end
    turned_at = Game.now
    Zombies.ours_at = Game.now
    Game.kill(player, by)
end

function Infection.infect(z: Zombies.Zombie?, how: string)
    local player = you()
    if infected ~= nil or turned_at ~= nil or Game.now < spared_until or not Infection.on() or Outbreak.phase == "off" or not Game.exists(player) or Game.dead(player) then
        return
    elseif cfg.harmless then
        say("INFECTED", "But they can't hurt you in this test", 3)
        return
    end
    Host.log("infection: infected by " .. how)
    flashes(Look.RED)
    caught = if how == "a bite" then "BITTEN" else "INFECTED"
    local answer = { handled = false, title = "INFECTED", words = "" }
    Events.fire("infected_you", answer) -- a mode with germs of its own takes it from here
    if answer.handled then
        say(answer.title, answer.words, 4)
    elseif saves < cfg.inf_saves then
        saves += 1
        local left = cfg.inf_saves - saves
        say("INFECTED", if left > 0 then string.format("You get over it. %d more like that", left) else "You get over it. The next one is the end", 4)
    else
        infected = { at = Game.now, till = Game.now + cfg.inf_time, z = z }
        bitten_until = Game.now + math.min(BITTEN_FOR, cfg.inf_time / 2)
        next_cough = Game.now
    end
end

-- Whether harm that leaves you this much says anything about god mode: not with armor, nor when a quest catches you as you go down.
local function tells(player: string, left: number): boolean
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    return Gear.armor <= 0 and type(most) == "number" and left > most * FLOOR
end

-- Damage by a scratch, down to where it stops.
local function scratch(z: Zombies.Zombie, player: string)
    local now = health_of(player)
    if now == nil or cfg.harmless then
        return
    end
    local harm = math.min(cfg.inf_scratch_harm, math.max(now - math.max(lowest(player), if cfg.inf_deadly then 0 else 1), 0))
    if harm > 0 then
        expects = if tells(player, now - harm) then { health = now, at = Game.now + HARM_SHOWS } else nil
        Zombies.hurt(z, player, harm)
    end
end

-- A scratch that costs nothing: god mode, in all likelihood. Then the game doesn't tell about blows either.
local function watch_harm(player: string)
    local one = expects
    if one == nil or Game.now < one.at then
        return
    end
    expects = nil
    local now = health_of(player)
    if now ~= nil and now >= one.health then
        log("harm took no health from you: god mode?")
        god = true
        if cfg.god_notice and not told_god then
            told_god = true
            Notices.say("God mode is on. " .. (if cfg.inf_god then "They can still infect you" else "Only a bite can infect you then"))
        end
    else
        god = false
    end
end

local function outcome(z: Zombies.Zombie, player: string): string
    local bite = Infection.odds(z, player, cfg.inf_bite)
    local roll = math.random() * 100
    return if roll < bite then "bite" elseif roll < bite + cfg.inf_scratch * z.bite then "scratch" else "nothing"
end

local function apply(z: Zombies.Zombie, player: string, what: string)
    if what == "bite" then
        Infection.infect(z, "a bite")
        return
    elseif what == "scratch" then
        scratch(z, player)
        flashes(Look.FIRE)
        Sounds.at("hit", player)
    end
    if cfg.inf_says and infected == nil then
        if what == "scratch" then
            say("SCRATCHED", "It hurts, but you are not infected", SAYS_FOR, Look.FIRE)
        else
            say("PUSHED IT OFF", "No bite, no scratch", SAYS_FOR, Look.GOOD)
        end
    end
end

-- It is right in front of you. The blows are up to the game; this is for the hold.
local function meets(z: Zombies.Zombie, player: string)
    if Game.now - last_near > cfg.inf_rest then -- the game's own fighting gets a chance to begin first
        next_grab = math.max(next_grab, Game.now + cfg.inf_rest / 2)
    end
    reach[z] = Game.now
    close_for += math.min(Game.now - last_near, A_MOMENT)
    last_near = Game.now
    if not z.evolved or cfg.inf_grapple == GAME or (cfg.inf_grapple == AUTO and game_grapples) then
        return
    elseif Game.now < next_grab or theirs ~= nil or infected ~= nil or turned_at ~= nil or not cfg.grabs then
        return
    elseif not Grab.can_hold(player, player) or Game.call("PED::IS_PED_RAGDOLL", "h->b", player) == true then
        return
    end
    next_grab = Game.now + cfg.inf_hold + cfg.inf_rest
    local what = outcome(z, player)
    local done = false
    holds += 1
    log(string.format("the mod's hold: %s", what))
    local function once()
        hold = nil
        if not done then
            done = true
            apply(z, player, what)
        end
    end
    local function broken(hurt: boolean)
        hold = nil
        if done then
            return
        end
        done = true
        log("something ended the hold, so no " .. (if what == "nothing" then "harm" else what))
        if cfg.inf_says and Outbreak.phase ~= "off" then
            say(if hurt then "YOU FOUGHT IT OFF" else "IT LOST ITS GRIP", "No bite, no scratch", SAYS_FOR, Look.GOOD)
        end
    end
    hold = { at = Game.now, till = Game.now + cfg.inf_hold + LONGEST_BITE }
    -- Hurt it before its teeth are in, and nothing happens to you.
    Grab.start(z.ped, player, true, 1, function()
        Sounds.at("bite", z.ped)
        Events.fire("teeth", z, player)
        once()
    end, function()
        z.tasked_at = -100.0
    end, false, false, nil, nil, nil, { bites = what == "bite", seconds = cfg.inf_hold, on_free = once, on_broken = broken })
    Events.fire("grabbed", z, player)
end

-- Whether it runs up to you by itself. Right in front of you the game's own fighting has it.
local function runs(z: Zombies.Zombie, distance: number): boolean
    return cfg.inf_blows == AUTO and distance > (if z.ran then GETS_CLOSE else FOLLOWS_FROM)
end

local function tackled(z: Zombies.Zombie, player: string)
    apply(z, player, outcome(z, player))
end

Zombies.other_combat = {
    fits = fits,
    meets = meets,
    tackled = tackled,
    runs = runs,
}
Rules.also("tackles", function(on)
    return on and (cfg.combat ~= INFECTION or cfg.inf_leaps)
end)

-- A grapple of the game's own: seen, never started. Get free soon enough and it does nothing.
local function watch_grapple(player: string)
    local held = Game.call("PED::GET_PED_IS_BEING_GRAPPLED", "h->b", player) == true
    local one = theirs
    if one == nil then
        if not held then
            return
        end
        for _, z in near(player, ARMS_LENGTH) do
            if fits(z) and Game.call("PED::GET_PED_IS_GRAPPLING", "h->b", z.ped) == true then
                theirs = { z = z, since = Game.now, rolled = false }
                if not game_grapples then
                    game_grapples = true
                    Host.log("infection: the game grapples by itself")
                end
                log(string.format("the game's grapple begins, evolved %s, state %s", tostring(z.evolved), tostring(Game.call("PED::GET_PED_GRAPPLE_STATE", "h->i32", player))))
                return
            end
        end
        return
    end
    if held and not one.rolled and Game.now - one.since >= cfg.inf_escape then
        one.rolled = true
        local what = outcome(one.z, player)
        holds += 1
        log("the game's grapple: " .. what)
        apply(one.z, player, what)
    end
    if not held then
        log(string.format("the game's grapple ends after %.1f s", Game.now - one.since))
        theirs = nil
        if not one.rolled and cfg.inf_says and infected == nil then
            say("CLOSE CALL", "You got away in time", SAYS_FOR)
        end
    end
end

local function landed(by: Zombies.Zombie, player: string, how: string)
    blows += 1
    local chance = Infection.odds(by, player, cfg.inf_hit)
    log(string.format("a blow, %s, %.1f%% to infect", how, chance))
    if rolls(chance) then
        Infection.infect(by, "a blow")
    end
end

local function turned_to(z: Zombies.Zombie, x: number, y: number, px: number, py: number): boolean
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", z.ped)
    local dx, dy = px - x, py - y
    return type(heading) == "number" and (dx * -math.sin(heading) + dy * math.cos(heading)) / math.max(math.sqrt(dx * dx + dy * dy), 0.01) > 0.3
end

-- Finds out whose blow has just landed, gives you back what it took too much, and rolls.
local function watch_blows(player: string)
    local now = health_of(player)
    local before = health
    health = now
    local fell = now ~= nil and before ~= nil and now < before and Game.now - Zombies.ours_at >= NOT_A_BLOW
    if now == nil or (not fell and Game.call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ANY_PED", "h->b", player) ~= true) then
        return
    end
    local by = nil
    for _, z in near(player, ARMS_LENGTH) do
        if Game.call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", player, z.ped, true, true) == true then
            by = z
            break
        end
    end
    if by == nil and fell then
        for z in swings do
            by = z
        end
        if next(reach) ~= nil and nameless < 5 then
            nameless += 1
            log(string.format("%d to %d health up close, and the game names nobody; one of them swings: %s", before or 0, now, tostring(by ~= nil)))
        end
    end
    Game.call("ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", player)
    if by == nil or now <= 0 or not fits(by) or Game.now - Zombies.ours_at < NOT_A_BLOW then
        return
    end
    if before ~= nil and before > now then
        local left = if cfg.harmless then before else math.floor(before - (before - now) * cfg.inf_harm / 100 + 0.5)
        left = math.max(left, math.min(before, lowest(player)))
        if left > now then
            Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, left, Game.NOBODY, false, false)
            health = left
        end
    end
    if Game.now - (blow_at[by] or -math.huge) < SAME_BLOW then
        return
    end
    blow_at[by] = Game.now
    god, unfelt = false, 0
    if theirs ~= nil then
        return -- part of a grapple, which has a roll of its own
    end
    landed(by, player, string.format("%s to %s health", tostring(before), tostring(now)))
end

-- With god mode on the game says nothing about blows. Then a swing counts when it is turned to you and you are still
-- right there as it lands. It only looks at those who have got to you.
local function watch_swings(player: string)
    if not cfg.inf_god or cfg.harmless or theirs ~= nil or Game.now < spared_until then
        return
    end
    for z, at in reach do
        if Game.now - at > A_MOMENT * 1.5 or not fits(z) or not Game.exists(z.ped) or Game.dead(z.ped) then
            reach[z], swings[z] = nil, nil
            continue
        end
        local swing = swings[z]
        local still = Game.call("PED::IS_PED_PERFORMING_MELEE_ACTION", "h,i32,u32->b", z.ped, 0, 0) == true
        if swing == nil or swing.seen then
            if not still then
                swings[z] = nil
            elseif swing == nil or Game.now - swing.at >= SWING_LASTS then
                swings[z] = { at = Game.now, seen = false }
            end
        elseif Game.now - swing.at >= LANDS_AFTER then
            swing.seen = true
            swung += 1
            local x, y, height = Game.position(z.ped)
            local px, py, pz = Game.position(player)
            local felt = Game.now - (blow_at[z] or -math.huge) <= LANDS_AFTER + SAME_BLOW
            if felt or x == nil or px == nil or Game.distance(x, y, height, px, py, pz) > SWING_REACH or not turned_to(z, x, y, px, py) then
                continue
            elseif god then
                landed(z, player, "seen, in god mode")
            else
                unfelt += 1
                local now = health_of(player)
                if unfelt >= UNFELT and expects == nil and now ~= nil and tells(player, now - 1) then
                    unfelt = 0
                    expects = { health = now, at = Game.now + HARM_SHOWS }
                    Zombies.hurt(z, player, 1)
                end
            end
        end
    end
end

Events.on("tick", function()
    if turned_at ~= nil and Game.now - turned_at >= SURELY_DEAD then
        turned_at = nil
        if Outbreak.phase ~= "off" and not Game.dead(you()) then -- god mode; it is lost all the same
            Outbreak.finish("You were infected and turned, so this one is lost", true)
        end
    end
    if Outbreak.phase == "off" or not Infection.on() then
        infected, theirs, health = nil, nil, nil
        return
    end
    local player = you()
    if not Game.exists(player) or Game.dead(player) then
        infected, theirs, health = nil, nil, nil
        return
    end
    if infected ~= nil then
        if Game.now >= infected.till then
            turn(player)
            return
        elseif Game.now >= next_cough then
            next_cough = Game.now + COUGHS
            Sounds.at("cough", player, 0.8)
        end
    end
    if turned_at == nil then
        watch_harm(player)
        watch_grapple(player)
        watch_blows(player)
        watch_swings(player)
    end
end)

local function forget()
    infected, turned_at, theirs, health = nil, nil, nil, nil
    hold, expects, bitten_until = nil, nil, -math.huge
    table.clear(blow_at)
    table.clear(reach)
    table.clear(swings)
    table.clear(strikes)
    table.clear(came)
end

Events.on("started", function()
    forget()
    saves, logged, blows, holds, close_for = 0, 0, 0, 0, 0
    swung, unfelt, flash, god = 0, 0, nil, false
    next_strike, struck, missed, blocked, nameless = 0, 0, 0, 0, 0
    next_grab, last_near, says_until = 0, -math.huge, -math.huge
    if Infection.on() and Host.load(TOLD) ~= true and (Outbreak.mode == nil or Outbreak.mode.name ~= "Play as the zombie") then
        Host.save(TOLD, true)
        Notices.say(UseKey.fill("They can infect you now, and then you lose. Change it: {settings}, Difficulty, Combat and infection"))
    end
end)
Events.on("ended", function()
    if blows + holds > 0 or close_for > 0 then
        Host.log(string.format("infection: %d blows (%d the mod's own, %d more missed, %d blocked) of %d swings and %d grapples in this game, one of them within reach for %.0f s, god mode %s, the game grapples by itself: %s", blows, struck, missed, blocked, swung, holds, close_for, tostring(god), tostring(game_grapples)))
    end
    forget()
end)
for _, gone in { "died", "removed" } do
    Events.on(gone, function(z)
        blow_at[z], reach[z], swings[z], strikes[z], came[z] = nil, nil, nil, nil, nil
        if theirs ~= nil and theirs.z == z then
            theirs = nil
        end
    end)
end

-- One of the mod's own strikes: it turns to you, its arm comes at you, and it lands if you are still there.
local function strike(z: Zombies.Zombie, one: Strike, player: string)
    local x, y, height = Game.position(z.ped)
    local px, py, pz = Game.position(player)
    if x == nil or px == nil then
        strikes[z] = nil
        return
    end
    local dx, dy = px - x, py - y
    local far = math.max(math.sqrt(dx * dx + dy * dy), 0.01)
    if far <= STRIKE_REACH * 1.5 then
        local side = if one.left then SHOULDER else -SHOULDER
        Game.call("PED::SET_IK_TARGET", "h,i32,h,i32,v3,i32,i32,i32->", z.ped, if one.left then LEFT_ARM else RIGHT_ARM, Game.NOBODY, -1, px - dy / far * side, py + dx / far * side, pz + SHOULDER_UP, 0, 150, 200)
    end
    if one.landed or Game.now < one.lands then
        return
    end
    one.landed = true
    if Game.distance(x, y, height, px, py, pz) > STRIKE_REACH or not turned_to(z, x, y, px, py) then
        missed += 1
        return
    elseif Game.call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, Host.hash("INPUT_MELEE_BLOCK")) == true and not from_behind(z, player) then
        blocked += 1
        return
    end
    struck += 1
    Sounds.at("hit", player)
    local now = health_of(player)
    if now ~= nil and not cfg.harmless then
        local harm = math.floor(math.min(STRIKE_HARM * cfg.inf_harm / 100, math.max(now - lowest(player), 0)) + 0.5)
        if harm > 0 then
            Zombies.hurt(z, player, harm)
        end
    end
    landed(z, player, "the mod's")
end

local function watch_strikes(player: string)
    for z, one in strikes do
        if Game.now > one.lands + PULLS_BACK or not Game.exists(z.ped) or Game.dead(z.ped) or Game.call("PED::IS_PED_RAGDOLL", "h->b", z.ped) == true then
            strikes[z] = nil
        end
    end
    local free = cfg.inf_blows == AUTO and theirs == nil and not Grab.is_held(player) and Game.now >= spared_until and not Game.in_vehicle(player)
    if not free then
        table.clear(strikes)
        return
    end
    local best, longest = nil, 0.0
    for z, at in reach do
        if Game.now - at > A_MOMENT * 1.5 or not fits(z) or not Game.exists(z.ped) or Game.dead(z.ped) then
            reach[z], swings[z], came[z] = nil, nil, nil
            continue
        end
        local since = came[z]
        if since == nil then
            since = Game.now - cfg.inf_every + FIRST_WAIT
            came[z] = since
        end
        since = math.max(since, blow_at[z] or -math.huge)
        local waited = Game.now - since
        if waited >= cfg.inf_every and waited > longest and strikes[z] == nil and swings[z] == nil then
            best, longest = z, waited
        end
    end
    if best ~= nil and Game.now >= next_strike and Game.call("PED::IS_PED_RAGDOLL", "h->b", best.ped) ~= true and Game.call("PED::IS_PED_RAGDOLL", "h->b", player) ~= true then
        next_strike = Game.now + cfg.inf_every / 2
        came[best] = Game.now
        strikes[best] = { lands = Game.now + WINDS_UP, landed = false, left = math.random() < 0.5 }
        local x, y = Game.position(best.ped)
        local px, py = Game.position(player)
        if x ~= nil and px ~= nil then
            Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", best.ped, math.atan2(x - px, py - y))
        end
    end
    for z, one in strikes do
        strike(z, one, player)
    end
end
Events.on("tick", function()
    if Outbreak.phase ~= "off" and turned_at == nil and Infection.on() then
        local player = you()
        if Game.exists(player) and not Game.dead(player) then
            watch_strikes(player)
        end
    end
end)

-- What stands on the screen now: large, small, whether you are infected, and a color for the large words.
function Infection.sign(): (string?, string, boolean, { number }?)
    if infected ~= nil and Game.now < bitten_until and caught ~= "INFECTED" then
        return caught, "You are infected", true
    elseif infected ~= nil then
        return "INFECTED", string.format("You turn in %d s", math.max(math.ceil(infected.till - Game.now), 0)), true
    elseif Game.now < says_until then
        return title, words, false, tone
    elseif hold ~= nil and cfg.inf_says and Game.now < hold.till then
        return "IT HAS YOU", "Trying to push it off", false
    end
    return nil, "", false
end

local WIDE, HIGH = 460, 88
local TOP = 560 -- from the top of a screen that is 1080 high, above the sign for a grab
local kit = Host.screens
if kit ~= nil then
    Stage.hud(function()
        local since = Game.now - flash_at
        if cfg.inf_flash and flash ~= nil and since < FLASH_FOR and not kit.busy() then
            kit.draw.rect(0, 0, kit.draw.width(), 1080, { flash[1], flash[2], flash[3], FLASH * (1 - since / FLASH_FOR) })
        end
        local big, small, bad, color = Infection.sign()
        if big == nil or kit.busy() then
            return
        end
        local middle = kit.draw.width() / 2
        kit.draw.rect(middle - WIDE / 2, TOP, WIDE, HIGH, if bad then Look.RED else Look.INK)
        kit.draw.text(big, middle, TOP + 8, { size = 34, face = "heavy", color = if bad then Look.CREAM else color or Look.YELLOW, align = "center" })
        kit.draw.text(small, middle, TOP + 50, { size = 22, face = "bold", color = Look.CREAM, align = "center" })
    end)
else
    Events.on("draw", function()
        local big, small = Infection.sign()
        if big ~= nil then
            Host.box(24, 168, 640, 42, Look.INK, 8)
            Host.text(38, 177, big .. " " .. small, Look.YELLOW, 22)
        end
    end)
end

return Infection
end

parts["core/own_prompt"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The game's own button prompts, with our words. Two of them:
--
--   "here": for what the "Do it" key does where you are. It hangs on a body or at a place, shows while you face it, and the
--           game picks the button for it, for a keyboard or a controller. OwnPrompt.offer(...)
--   "free": for getting away from a zombie that has you. It is on the screen wherever you look. OwnPrompt.free()
--
-- Both are asked for again and again, and go away by themselves when nobody does. Our own keys always work as well, and our
-- own line comes back whenever the game's prompt may not be there: the game doesn't say whether it draws one, and shows only
-- one at a time. So a kind of prompt that nobody has pressed yet never takes our line away.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Settings = require("@/core/settings")

local KEPT = "own_prompts"
local STAYS = 0.6 -- seconds after it was last asked for
local AGAIN = 2.0 -- seconds until the next try when the game made none
local LOOKS = 0.5 -- seconds between two looks whether the game still has it
local SAME = 0.6 -- metres it may be off before it is put elsewhere
local MOVES_EVERY = 0.4 -- seconds between two such moves
local COVERS = { here = 4.0, free = 1.2 } -- seconds it stands in for our own line, which then comes back
local LOGGED = 12 -- lines in the log for each kind

Settings.switch({ tab = "Keys", key = "own_prompts", label = "The game's own buttons", help = "On what you look at, and to break free. Your keys work as well. Off: only our line.", default = true })

export type Offer = { text: string, ped: string?, x: number?, y: number?, z: number? }

local OwnPrompt = {}

local cfg = Settings.values
local proven: { [string]: boolean } = {} -- the kinds that somebody has pressed, in any game so far
local kept = Host.load(KEPT)
if type(kept) == "table" then
    for kind, yes in kept do
        proven[tostring(kind)] = yes == true
    end
end

type Made = { id: number, kind: string, text: string, ped: string?, x: number, y: number, z: number, since: number, moved: number }

local wanted: Offer?, wanted_till = nil, 0.0
local here: Made? = nil
local next_try, next_check = 0.0, 0.0
local pressed = false

local free: number? = nil
local free_till, free_since, free_next = 0.0, 0.0, 0.0

local lines: { [string]: number } = {}
local function note(kind: string, words: string)
    lines[kind] = (lines[kind] or 0) + 1
    if lines[kind] <= LOGGED then
        Host.log("prompts: " .. words)
    end
end

local WHERE = { body = "on a body", place = "at a place", free = "to break free" }

local function works(kind: string)
    note("pressed " .. kind, string.format("the game's own was pressed, %s", WHERE[kind]))
    if not proven[kind] then
        proven[kind] = true
        Host.save(KEPT, proven)
    end
end

local function busy(): boolean
    return Host.phone_has_keys or Host.phone_is_out() or (Host.screens ~= nil and Host.screens.busy())
end

-- What you look at -------------------------------------------------------------------------------------

-- Every frame, or at least twice a second, for as long as the key does this. The last one to ask gets it.
function OwnPrompt.offer(offer: Offer)
    wanted, wanted_till = offer, Game.now + STAYS
end

local function forget()
    if here ~= nil then
        Host.remove_prompt(here.id)
        here = nil
    end
end

local function make(o: Offer)
    local text = string.upper(o.text)
    local kind = if o.ped ~= nil then "body" else "place"
    local id, problem
    if o.ped ~= nil then
        id, problem = Host.new_prompt(o.ped, text)
    else
        id, problem = Host.new_prompt_at(o.x or 0, o.y or 0, o.z or 0, text)
    end
    if id == nil or problem ~= nil then -- a button without words says nothing, so then it is our line
        if id ~= nil then
            Host.remove_prompt(id)
        end
        next_try = Game.now + AGAIN
        note("none", "none of the game's own, so our line: " .. tostring(problem or "this VISE has none"))
        return
    end
    here = { id = id, kind = kind, text = text, ped = o.ped, x = o.x or 0, y = o.y or 0, z = o.z or 0, since = Game.now, moved = Game.now }
    next_check = Game.now + LOOKS
    note("made " .. kind, string.format("asked the game for \"%s\", %s", text, WHERE[kind]))
end

local function look_after_here()
    pressed = false
    local o = wanted
    if o == nil or Game.now > wanted_till or not cfg.own_prompts or Game.now < free_till or busy() then
        wanted = nil
        forget()
        return
    end
    local h = here
    if h ~= nil then
        if Host.prompt_pressed(h.id) then
            pressed = true
            h.since = Game.now
            works(h.kind)
            return
        end
        local off = if o.ped ~= nil then 0 else Game.distance(h.x, h.y, h.z, o.x or 0, o.y or 0, o.z or 0)
        if h.ped ~= o.ped or (off > SAME and Game.now - h.moved >= MOVES_EVERY) then
            forget()
        elseif Game.now >= next_check then
            next_check = Game.now + LOOKS
            if not Host.prompt_exists(h.id) then
                note("gone", "the game dropped it, so it is made again")
                forget()
                next_try = Game.now + LOOKS
            end
        end
    end
    h = here
    if h == nil then
        if Game.now >= next_try then
            make(o)
        end
    elseif h.text ~= string.upper(o.text) then
        h.text, h.since = string.upper(o.text), Game.now
        if not Host.prompt_text(h.id, h.text) then
            forget()
        end
    end
end

-- True for one frame when the prompt on what you look at was pressed. core/use_key.luau asks, so it counts as "Do it".
function OwnPrompt.pressed(): boolean
    return pressed
end

-- For the log: "Do it" was pressed with our key although the game's prompt should have been there.
function OwnPrompt.key_used()
    if here ~= nil then
        note("key", string.format("your key was used with the game's own up for %.1f s, %s", Game.now - here.since, WHERE[here.kind]))
    end
end

-- Getting away -----------------------------------------------------------------------------------------

local function forget_free()
    if free ~= nil then
        Host.hide_screen_prompt(free)
        free = nil
    end
end

-- Every frame while one press gets you away. True when the game's prompt for it was pressed.
function OwnPrompt.free(): boolean
    if Game.now > free_till then
        free_since = Game.now
    end
    free_till = Game.now + STAYS
    if not cfg.own_prompts or busy() then
        forget_free()
        return false
    end
    if free == nil then
        if Game.now >= free_next then
            local id, problem = Host.new_screen_prompt("BREAK FREE")
            free = id
            free_next = Game.now + AGAIN
            note(if id ~= nil then "made free" else "none free", if id ~= nil then "asked the game for \"BREAK FREE\"" else "none of the game's own to break free, so our sign: " .. tostring(problem))
        end
        return false
    elseif Host.screen_prompt_pressed(free) then
        works("free")
        return true
    end
    return false
end

-- Whether the game's own prompt stands in for our line right now. `slot` is "here" or "free".
function OwnPrompt.covers(slot: string): boolean
    if slot == "free" then
        return free ~= nil and proven.free == true and Game.now - free_since < COVERS.free
    end
    local h = here
    -- One on a body has been seen in the game: Bob has had his since the first version of Rounds.
    return h ~= nil and (h.kind == "body" or proven[h.kind] == true) and Game.now - h.since < COVERS.here
end

Events.on("tick", function()
    if free ~= nil and Game.now > free_till then
        forget_free()
    end
    look_after_here()
end)

Events.on("unload", function()
    forget()
    forget_free()
end)

return OwnPrompt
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
