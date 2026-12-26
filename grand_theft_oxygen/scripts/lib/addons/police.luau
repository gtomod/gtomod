-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: the police. Killing a zombie is not a crime, and when zombies kill people a few officers turn
-- up and go for the zombies, not for you. Officers can be bitten and turn like anyone else.

local Conduct = require("@/core/joined")("core/conduct")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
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
