-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: arms and legs come off zombies you shoot, in the Gruesome look with Blood on Gory. One without an arm keeps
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

local Bodies = require("@/core/joined")("core/body_parts")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Hits = require("@/core/hits")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")
require("@/core/joined")("core/landed") -- which says where a shot really landed

local TELL, SAYS = "gto.limbs", "gto.limbs.says"
local ANSWERS_WITHIN = 5.0
local SHOT_EVERY = 0.05 -- seconds; core/landed.luau already tells each shot only once
local REFUSALS = 3 -- after so many the game is not asked about this zombie any more
local LOGGED = 25 -- lines in each game
local LOOK_EVERY = 0.25
local DOWN_MS, DOWN_AGAIN = 3000, 2.5 -- the game keeps nobody down for longer, so it is asked again in time
local FULL = 100000
local PUSH, LIFT = 200, 80 -- hundredths: how hard what comes off flies, away from you and up

local DOWN, DIES, STAYS_ON = "Brings it down", "Kills it", "Never comes off"
local FINISHES, COMES = "Finishes it", "It keeps coming"

type Limb = Bodies.Limb
local LIMBS = Bodies.LIMBS
local HEAD: Limb = { name = "head", first = 0, leg = false, bones = {}, thick = {}, tip = 0 } -- not one of the arms and legs above

Settings.switch({ tab = "Limbs", key = "limbs", label = "Limbs come off", help = "Arms and legs you shoot. Only in the Gruesome look with Blood on Gory.", default = false })
Settings.number({ tab = "Limbs", key = "limb_shots", label = "Shots to take one off", help = "A hand or a foot takes half as many. A shotgun counts double.", unit = "", default = 2, min = 1, max = 10, step = 1, presets = { 1, 2, 3, 5, 8 } })
Settings.number({ tab = "Limbs", key = "limb_most", label = "Most limbs from one", help = "How many arms and legs one zombie can lose.", unit = "", default = 2, min = 1, max = 4, step = 1, presets = { 1, 2, 3, 4 } })
Settings.choice({ tab = "Limbs", key = "limb_leg", label = "Without a leg", help = "What a lost leg does to a zombie.", default = DOWN, options = { DOWN, DIES, STAYS_ON } })
Settings.number({ tab = "Limbs", key = "limb_lasts", label = "Then it lasts", help = "How long one lives that is down without a leg.", unit = " s", default = 20, min = 5, max = 120, step = 5, presets = { 10, 20, 40, 60 } })
Settings.choice({ tab = "Limbs", key = "limb_head", label = "Shot in the head", help = "Finishes it as set under Zombies, or takes the head off and it keeps coming.", default = FINISHES, options = { FINISHES, COMES } })

type Lost = { ped: string, shots: { [Limb]: number }, off: { [Limb]: number }, count: number, waits: boolean, refused: number, shot_at: number, down_until: number?, again_at: number }
type Asked = { z: any, limb: Limb, part: number, at: number }

local cfg = Rules.values
local lost: { [any]: Lost } = {} -- by zombie
local waiting: { Asked } = {} -- what the plugin has not answered yet, the oldest first
local asked_at: number? = nil
local ready = false
local next_look, next_limb = 0.0, 0
local lines, taken = 0, 0

Settings.info({
    tab = "Limbs",
    key = "limbs_state",
    label = "Limbs",
    help = "Whether this game lets arms and legs come off.",
    has_help = true,
    text = function()
        return if ready then "Can come off" elseif asked_at == nil then "Load a save first" else "Not in this game"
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
        r = { ped = z.ped, shots = {}, off = {}, count = 0, waits = false, refused = 0, shot_at = -math.huge, down_until = nil, again_at = 0.0 }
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

local function take(z: any, limb: Limb, piece: number)
    local r = record(z)
    local x, y = Game.position(z.ped)
    local px, py = Game.position(player_ped())
    local ax, ay = 0.0, 0.0
    if x ~= nil and px ~= nil then
        local far = math.max(0.1, math.sqrt((x - px) ^ 2 + (y - py) ^ 2))
        ax, ay = (x - px) / far, (y - py) / far
    end
    local part = limb.first + 3 - piece
    r.waits = true
    table.insert(waiting, { z = z, limb = limb, part = part, at = Game.now })
    Host.tell_plugin(TELL, string.format("take %s %d %d %d %d", in_hex(z.ped), part, math.round(ax * PUSH), math.round(ay * PUSH), LIFT))
end

local function without_a_leg(z: any, r: Lost)
    if not Game.exists(z.ped) or Game.dead(z.ped) then
        return
    elseif cfg.limb_leg == DIES then
        Hits.bonus(z, FULL, player_ped())
        return
    end
    Zombies.stagger(z, true)
    z.lame = true
    r.down_until, r.again_at = Game.now + cfg.limb_lasts, 0.0
end

local function came_off(a: Asked)
    local r = lost[a.z]
    if r == nil then
        return
    end
    if a.limb == HEAD then
        a.z.headless = true
        Grab.break_hold(a.z.ped, true) -- nothing left to bite with
    elseif r.off[a.limb] == nil then
        r.count += 1
    end
    r.off[a.limb] = a.part
    r.shots[a.limb] = nil
    taken += 1
    if a.limb.leg and r.down_until == nil then
        without_a_leg(a.z, r)
    end
end

Host.on_plugin(SAYS, function(text: string)
    local what, number, rest = string.match(text, "^(%a+) (%d+) ?(%w*)$")
    if what == "ready" then
        ready = number == "1"
        Host.log(if ready then "limbs: the plugin is there, arms and legs can come off" else "limbs: the plugin does not fit this game, or another mod has changed it. Nothing comes off")
        return
    elseif what ~= "took" and what ~= "no" then
        return
    end
    local a = waiting[1]
    if a == nil or tostring(a.part) ~= number then
        return
    end
    table.remove(waiting, 1)
    local r = lost[a.z]
    if r ~= nil then
        r.waits = false
    end
    if what == "took" then
        note(string.format("a %s came off, part %s, off now %s", a.limb.name, number, rest))
        came_off(a)
    elseif r ~= nil then
        r.refused += 1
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
    -- Where only the head counts, it has to.
    z.headproof = head and cfg.limb_head == COMES and not cfg.head_only
end)

-- What a shot that landed there counts for, and whether it takes the part off.
local function count(z: any, r: Lost, what: Bodies.Hit, counted: { [Limb]: boolean })
    local limb, piece = what.limb, what.piece
    if limb == nil or counted[limb] or (limb.leg and cfg.limb_leg == STAYS_ON) then
        return
    end
    local part = limb.first + 3 - piece
    if r.off[limb] ~= nil and part <= r.off[limb] then
        return -- what was there is gone
    elseif r.off[limb] == nil and r.count >= cfg.limb_most then
        return
    end
    counted[limb] = true
    r.shots[limb] = (r.shots[limb] or 0) + Bodies.shot_weight()
    local needed = if piece == 3 then math.ceil(cfg.limb_shots / 2) else cfg.limb_shots
    if r.shots[limb] >= needed and not r.waits then
        take(z, limb, piece)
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

-- Without a leg ---------------------------------------------------------------------------------------

local function keep_down(z: any, r: Lost)
    z.still_until = math.max(z.still_until, Game.now + 1)
    if Game.now >= r.again_at then
        r.again_at = Game.now + DOWN_AGAIN
        Game.knock_over(z.ped, DOWN_MS)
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
