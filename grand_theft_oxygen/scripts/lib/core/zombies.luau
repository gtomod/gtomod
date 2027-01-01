-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The zombies themselves: turning, chasing, biting, evolving and dying.

local Host = require("@/host")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Kinds = require("@/core/joined_base")("core/kinds")
local Notices = require("@/core/joined_base")("ui/notices")
local Ride = require("@/core/joined_2")("core/ride")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Shield = require("@/core/joined_2")("core/shield")
local Shots = require("@/core/joined_2")("core/shots")
local Sounds = require("@/core/joined_screens")("ui/sounds")

local LOSE_RADIUS = 220.0 -- a zombie this far from you dies, so none linger off screen; a mode can change it
local NOT_CLOSER = 6.0 -- metres the first zombies keep from you
local LISTED = 50.0 -- metres: about as far as the game lists people around someone
local LATE_FROM_YOU = 15.0 -- metres
local LOOKOUTS = 5 -- people far out from whom to look further
local MOST_MORE = 100 -- people that may add
local YOU_FIRST = 0.15 -- with the hunt_you rule, how much closer than you someone has to be to be worth a stop
local BITE_RANGE = 1.8
local BITE_RANGE_SETTLED = 2.6 -- a bench or table keeps the zombie further off
local SCARE_RANGE = 7.0 -- people sitting down get up and run when a zombie is this close
local TURN_FREEZE = 2.5 -- seconds a new zombie stands still before it lurches off
local LIES_FOR = { 5.0, 15.0 } -- seconds from the last bite until a victim gets up, at least and at most
local STIRS_FOR = 3.0 -- the last seconds of that, in which it twitches and coughs
local TWITCH_EVERY, TWITCH = 0.6, 0.9 -- seconds between twitches, and how hard, in metres a second
local DOWN_EVERY = 2.0 -- seconds between telling the game that it stays down
local GETS_UP_IN = 2.0 -- seconds it takes to get to its feet
local THINS = 0.75 -- the germ gets weaker: a victim passes it on this much less often than the one who bit it
local DISARM_EVERY = 0.5 -- seconds between looks at whether one of them has a gun in its hands
local BITE_EVERY = 1.5 -- seconds between bites when they punch instead of grabbing
local GRAB_EVERY = 4.5 -- seconds from one grab to the next
local CLAWS_EVERY = 2.0 -- seconds between the blows of all those around you while one holds you
local CLAWS = 0.3 -- of a bite
local BITE_DAMAGE_NPC = 10
local EVOLVED_SPEED = 1.2 -- multiplies its movement rate
local HUNTERS_PER_VICTIM = 3
local GUARDED_FIRST = 0.1 -- the same for someone a mode looks after, so they need you
local HUNTERS_PER_GUARDED = 2
local SPEED_FRESH = 1.05 -- movement rate when it has just turned
local SPEED_DYING = 0.6 -- movement rate as the air finishes it
local REELS_FOR = 1.0 -- seconds a bullet slows a zombie down
local REELING = 0.3 -- its movement rate while it does
local RETASK_EVERY = 4.0
local RUN_CHECK = 1.0 -- seconds between looks at whether a zombie running at someone is getting closer
local CALLED_ONLY = 0.0001 -- the same when nobody else will do, not even you right in front of it
local CALLED_FIRST = 0.02 -- how much closer than it is someone they were called to seems
local CALLED_SPEED = 1.35 -- multiplies their movement rate on the way there
local STUCK = 3 -- looks without getting closer before the game's own fighting takes over
local PULLERS = 5.0 -- metres from you: close enough to have pulled you out
local FULLER = 1.0 -- seconds longer it stays with a victim for each one it has had
local LETS_GO_AT = 5.0 -- metres; you this close are more interesting than what it is busy with
local SEES_A_BITE, SEE_IT, FLEE_PERCENT = 14.0, 8, 75 -- metres, how many people at most, and how many of those run
-- From how many metres off people run from a zombie that comes at them, and how many of a hundred do. The rest notice too late.
local FEARS = { ["Calm"] = { 4.0, 25 }, ["Normal"] = { SCARE_RANGE, 50 }, ["Scared"] = { 14.0, 80 }, ["Terrified"] = { 25.0, 95 }, ["On sight"] = { 25.0, 95 } }

-- Who comes shambling in when a mode needs more zombies than there are people.
local STRANGERS = {
    "a_m_x_aa_hospitalpatients_mixed_mixed_mid_00",
    "a_f_x_aa_hospitalpatients_mixed_mixed_mid_00",
    "a_m_x_aa_sportsfan_casual_mixed_mid_00",
    "a_f_x_aa_sportsfan_casual_mixed_mid_00",
    "a_m_x_aa_tourist_casual_xxl_low_00",
    "a_f_x_aa_tourist_casual_xxl_low_00",
    "a_m_x_aa_golfer_sport_mixed_mid_00",
    "a_f_x_aa_golfer_sport_mixed_mid_00",
    "a_m_x_aa_scubadiving_mixed_mixed_mid_00",
}

-- The same for the Gruesome look: people whose clothes are worn, stained and torn to begin with.
local WORN_OUT = {
    "a_m_x_aa_vagrant_mixed_mixed_low_00",
    "a_f_x_aa_vagrant_mixed_mixed_low_00",
    "a_m_x_aa_homelesseccentric_mixed_mixed_low_00",
}

-- And when the others keep their own clothes: everybody, so that they do not all look like the same three.
local ANYBODY = table.clone(STRANGERS)
for _, model in WORN_OUT do
    table.insert(ANYBODY, model)
end

local GROUP = Host.hash("GRAND_THEFT_OXYGEN")
local GROUP_COP = 0xA49E591C
local WEAPON_UNARMED = 0xA2719263
local RELATION_RESPECT = 1
local RELATION_HATE = 5
local NO_MELEE = 25 -- the game's PCF_DisableMelee

-- What sets some apart from the others: each multiplies what a zombie has.
export type Traits = { speed: number, health: number, bite: number, spread: number, lasts: number }

export type Zombie = {
    ped: string, -- changes when the zombie gets a new body
    health: number, -- what the person had before turning
    kind: Kinds.Kind?, -- set once it has evolved
    age: number, -- seconds since it turned
    breathed: number, -- seconds of air it has used up
    air_use: number, -- how fast it uses them: 0.5 makes it last twice as long
    evolved: boolean,
    own_body: boolean, -- it has the model of its kind, not the body of the person it was
    officer: boolean, -- it was a police officer
    kills: number,
    head_hits: number, -- shots in the head that did not kill it
    speed: number, -- multiplies its movement rate
    bite: number, -- multiplies the damage you take
    spread: number, -- multiplies the chance that its victims turn
    strain: number, -- the same, from 1 for the first ones down with every bite; see THINS
    disarm_at: number, -- when to look at its hands next
    extra_air: number, -- seconds added to its life
    lasts: number, -- multiplies how long it lives
    lungs: number, -- from -1 to 1: whether it lasts shorter or longer than the others
    color: any?, -- green or purple, see core/colors.luau
    traits: Traits?, -- what that gave it, until it evolves
    gruesome: boolean, -- rotten, without silly things or colors, slow until it evolves; see the Gruesome look
    hidden: boolean, -- nothing gives it away yet: no breath, no light, no mark on the map
    flees: boolean, -- runs from you instead of after people
    worth: number, -- points for killing it, on top of the usual
    boss: boolean, -- a mode's special one: bullets hurt it, the air does not, and it never gives up
    staggers: boolean, -- it has its drunken walk
    legs: number?, -- from 0 to 1, for who runs at night; see addons/nights.luau
    runs: boolean?, -- it does, as fast as it can
    lame: boolean?, -- it has lost a leg and stays down, see addons/limbs.luau
    headproof: boolean?, -- the last shot in the head does not kill it
    headless: boolean?,
    slow_until: number, -- it reels from a bullet until then; see Zombies.stagger
    called_to: string?, -- who the others have been called to, and until when; see Zombies.call
    called_until: number,
    called_only: boolean?, -- and goes for nobody else meanwhile
    lies_until: number?, -- a victim on the ground that is about to turn gets up then
    down_at: number, -- when the game was last told that it stays down
    twitch_at: number, -- when it twitches next
    dressed_at: number?, -- it is getting to its feet, and gets its things then
    busy_until: number, -- it is still busy with its last victim
    still_until: number, -- it stands still until Game.now gets here; see Zombies.hold
    target: string?,
    target_settled: boolean, -- the target was sitting down when it was last sent after it
    target_distance: number, -- how far off the target was then
    stuck: number, -- how many looks in a row it got no closer
    ran: boolean?, -- it was last sent running, not fighting
    tasked_at: number,
    bite_at: number,
    bulletproof: boolean, -- a special one that bullets do not hurt either
    size: number, -- times that of a person
    most_air: number?, -- lasts this many seconds, whatever the settings say
    remote: boolean?, -- it is run by another player's game, and only shown here; see core/shared_city in shared_city.luau
    loan: boolean?, -- that one goes for you, so for now its mind is ours
}

local cfg = Rules.values

local function percent(tab: string, key: string, label: string, help: string, default: number, min: number, max: number, step: number, presets: { number }, was: number?)
    Settings.number({ tab = tab, key = key, label = label, help = help, unit = "%", default = default, was = was, min = min, max = max, step = step, presets = presets })
end

Settings.number({ tab = "Air", key = "air_seconds", label = "Air kills them after", help = "How long a zombie lives.", unit = " s", default = 120, was = 80, min = 10, max = 600, step = 10, presets = { 30, 60, 90, 120, 180, 300, 600 } })
Settings.number({ tab = "Air", key = "air_varies", label = "That varies by", help = "", unit = "%", default = 30, min = 0, max = 60, step = 5, presets = { 0, 15, 30, 45, 60 } })
Settings.number({ tab = "Air", key = "evolve_seconds", label = "Evolves after", help = "Only happens if the air has not killed it first. 0 means never.", unit = " s", default = 70, was = 90, min = 0, max = 600, step = 10, presets = { 0, 30, 70, 90, 120, 180 } })
Settings.number({ tab = "Air", key = "evolve_extra", label = "Extra time after evolving", help = "Added to its life when it evolves.", unit = " s", default = 30, min = 0, max = 300, step = 5, presets = { 0, 15, 30, 60, 120 } })
percent("Victims", "turn_percent", "Chance a victim turns", "The ones they turn pass it on a bit less often. Higher indoors, see Air.", 30, 0, 100, 1, { 0, 10, 20, 30, 40, 60, 100 }, 15)
Settings.switch({ tab = "Victims", key = "slow_rise", label = "Victims rise slowly", help = "They lie still, twitch, cough and get up. Until then anything finishes them off.", default = true })
Settings.switch({ tab = "Combat", key = "own_people", label = "Your people stay friendly", help = "Hit someone of your base, Bob or whoever comes along by accident, and they are neither hurt nor angry.", default = true })
Settings.switch({ tab = "Victims", key = "guns_drop", label = "They drop their gun", help = "Whoever turns drops it, and you can pick it up. Not while you are a zombie.", default = true })
Settings.number({ tab = "Victims", key = "max_zombies", label = "Most at once", help = "More than 24 can slow the game down, and it may not have room for as many as you ask for.", default = 20, was = 16, min = 1, max = 150, step = 1, presets = { 8, 16, 24, 50, 100, 150 } })
percent("Zombies", "speed_percent", "Zombie speed", "They slow down from here as the air gets to them.", 100, 50, 200, 5, { 60, 80, 100, 120, 150 })
percent("Zombies", "health_percent", "Zombie health", "Applies to people who turn from now on.", 100, 10, 500, 10, { 50, 100, 150, 200, 300 })
Settings.number({ tab = "Zombies", key = "bite_damage", label = "Bite damage to you", help = "Health you lose to one bite.", default = 25, min = 0, max = 100, step = 1, presets = { 0, 6, 12, 25, 50 } })
Settings.number({ tab = "Zombies", key = "bites_to_kill", label = "Bites to kill a person", help = "Evolved zombies need one fewer. A grab lasts until it has had them all.", default = 1, min = 1, max = 10, step = 1, presets = { 1, 2, 3, 5 } })
Settings.switch({ tab = "Grabs", key = "grabs", label = "Grab and bite", help = "Off makes them punch, as they did before.", default = true })
Settings.switch({ tab = "Grabs", key = "crowd_bites", label = "Others claw at you", help = "While one holds you, the ones next to it hurt you a little too.", default = false, was = true })
Settings.switch({ tab = "Grabs", key = "grab_reach", label = "Reach with their arms", help = "Switch this off if their arms look wrong while they bite.", default = true })
Settings.number({ tab = "Victims", key = "feed_seconds", label = "Busy with a victim for", help = "Until you come close.", unit = " s", default = 10, was = 6, min = 0, max = 30, step = 1, presets = { 0, 3, 6, 10, 20 } })
Settings.switch({ tab = "Victims", key = "bite_panic", label = "People run from a bite", help = "Those who see it get up and run.", default = true })
Settings.number({ tab = "Zombies", key = "notice_range", label = "Notice people within", help = "How far they look for someone to chase.", unit = " m", default = 45, min = 5, max = 80, step = 5, presets = { 15, 30, 45, 60, 80 } })

Settings.choice({ tab = "Victims", key = "people_fear", label = "How scared people are", help = "More scared means fewer victims. On sight: whoever sees one runs at once.", default = "Normal", options = { "Calm", "Normal", "Scared", "Terrified", "On sight" } })

local Zombies = {}

Zombies.list = {} :: { Zombie }
Zombies.ON_SIGHT = "On sight" -- of "How scared people are"; core/fear.luau looks after that
Zombies.you = nil :: Zombie? -- you, in a mode where you are one of them; never in the list
Zombies.stats = { turned = 0, evolved = 0, killed = 0, deaths = {} :: { [string]: number } }

local is_zombie: { [string]: boolean } = {}
local bites: { [string]: { count: number, at: number } } = {}
local people: { string } = {}
local counted: { [string]: boolean } = {} -- deaths already counted, so a power and a punch are not two
local recruits: { [string]: boolean } = {}
local guarded: { [string]: (Zombie) -> () } = {} -- what a bite does to someone a mode looks after
local equals: { [string]: boolean } = {} -- other players: as good as you
local scared: { [string]: number } = {}
local settled_seen: { [string]: string } = {}
local rules: { (Zombie) -> string? } = {}
local scan_turn = 0
local group_ready = false
local EVOLVES_EVERY = 0.4 -- seconds from one that evolves by itself to the next
local next_evolves = 0.0
local evolve_next = false
local told_armed = false
local spawner = Host.new_spawner()

-- Adds a way for zombies to die. The function gets each zombie a few times a second and returns a
-- short name for the cause, or nil to let it live.
function Zombies.add_rule(rule: (Zombie) -> string?)
    table.insert(rules, rule)
end

-- Evolves the next zombie that has not evolved yet.
function Zombies.evolve_one()
    evolve_next = #Zombies.list > 0
end

-- The people near you that a zombie could go for, as of the last scan.
-- Whether one stands within so many metres of you.
function Zombies.any_near(metres: number): boolean
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y, z = nil, 0.0, 0.0
    if Game.exists(player) then
        x, y, z = Game.position(player)
    end
    if x == nil then
        return false
    end
    for _, zombie in Zombies.list do
        if zombie.ped ~= player and Game.exists(zombie.ped) then
            local zx, zy, zz = Game.position(zombie.ped)
            if zx ~= nil and Game.distance(x, y, z, zx, zy, zz) <= metres then
                return true
            end
        end
    end
    return false
end

function Zombies.people(): { string }
    return people
end

-- Lets zombies go for someone a script owns, such as the police an add-on sends. With `on_bite` they are as
-- keen on them as on you, and a bite runs that instead of killing or turning them. `equal` is another player.
function Zombies.add_target(ped: string, on_bite: ((Zombie) -> ())?, equal: boolean?)
    recruits[ped] = true
    equals[ped] = equal
    guarded[ped] = on_bite :: any
end

function Zombies.remove_target(ped: string)
    recruits[ped] = nil
    guarded[ped] = nil
    equals[ped] = nil
    local at = table.find(people, ped)
    if at ~= nil then
        table.remove(people, at)
    end
end

-- Keeps a zombie standing still for some seconds from now.
function Zombies.hold(z: Zombie, seconds: number)
    z.still_until = math.max(z.still_until, Game.now + seconds)
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", z.ped, math.floor(seconds * 1000))
end

-- Sends every other zombie within so many metres of this one after the same person, and in a hurry. Returns
-- how many heard it.
function Zombies.call(caller: Zombie, target: string, metres: number, seconds: number): number
    local x, y, height = Game.position(caller.ped)
    return if x ~= nil then Zombies.lure(x, y, height, target, metres, seconds, caller) else 0
end

-- The same for a noise at a spot.
function Zombies.lure(x: number, y: number, height: number, target: string, metres: number, seconds: number, caller: Zombie?): number
    local heard = 0
    for _, z in Zombies.list do
        if z ~= caller and Game.exists(z.ped) then
            local zx, zy, zz = Game.position(z.ped)
            if zx ~= nil and Game.distance(x, y, height, zx, zy, zz) <= metres then
                z.called_to, z.called_until, z.called_only = target, Game.now + seconds, false
                heard += 1
            end
        end
    end
    return heard
end

-- A bullet that does not kill it still knocks it back a step. `lets_go` also frees whoever it has hold of.
function Zombies.stagger(z: Zombie, lets_go: boolean)
    z.slow_until = Game.now + REELS_FOR
    if lets_go then
        Grab.break_hold(z.ped, true)
    end
end

-- One line for vise.log on the people who were sitting down or busy, and why any were left alone.
function Zombies.settled_report(): string
    local fair, owned = 0, 0
    for _, why in settled_seen do
        if why == "fair" then
            fair += 1
        else
            owned += 1
        end
    end
    return string.format("%d sitting or busy people could be chased, %d were left alone (story or scripted)", fair, owned)
end

-- Somebody who was a person when we looked last turns out to be nobody.
Events.on("nobody", function(ped)
    local i = table.find(people, ped)
    if i ~= nil then
        table.remove(people, i)
    end
    for _, z in Zombies.list do
        if z.target == ped then
            z.target = nil
        end
    end
end)

local LOOKS_FOR, MOST_LOOKS = 24, 3 -- with so many more of them one more looks around at a time, and at most

local SORTS_AT_ONCE = 12 -- people in one frame
local to_sort: { string } = {} -- those near who have yet to be looked at
local sorted: { string }? = nil -- the bystanders so far, while a look around is spread over some frames
local look_after: () -> ()

local function sort_out(player: string, into: { string }, most: number)
    for _ = 1, most do
        local ped = table.remove(to_sort)
        if ped == nil then
            break
        elseif is_zombie[ped] then
            continue
        end
        local fair = Game.is_bystander(ped, player)
        if fair then
            table.insert(into, ped)
        end
        if settled_seen[ped] == nil and ped ~= player and Game.exists(ped) and Game.is_settled(ped) then
            settled_seen[ped] = if fair then "fair" else "left"
        end
    end
end

-- Looks around you every time, and around one zombie in turn, so a pack that has run ahead of
-- you still finds people. True when it is done; with `bit_by_bit` Zombies.scan_on may have to go on with it.
function Zombies.scan(player: string, bit_by_bit: boolean?): boolean
    local found: { [string]: boolean } = {}
    Game.add_people_near(player, found)
    for _ = 1, math.min(#Zombies.list, math.max(cfg.scan_zombies or 1, math.min(MOST_LOOKS, math.ceil(#Zombies.list / LOOKS_FOR)))) do
        scan_turn = scan_turn % #Zombies.list + 1
        local around = Zombies.list[scan_turn].ped
        if Game.exists(around) then
            Game.add_people_near(around, found)
        end
    end
    table.clear(to_sort)
    for ped in found do
        table.insert(to_sort, ped)
    end
    if bit_by_bit and Game.saves_work and #people > 0 then
        sorted = {}
        return false
    end
    sorted = nil
    table.clear(people)
    sort_out(player, people, #to_sort)
    look_after()
    return true
end

-- Whether a look around is still being worked out. Then Zombies.scan_on goes on with it.
function Zombies.is_scanning(): boolean
    return sorted ~= nil
end

-- True when it is done. Until then everybody goes by the look before.
function Zombies.scan_on(player: string): boolean
    local list = sorted
    if list == nil then
        return true
    end
    sort_out(player, list, SORTS_AT_ONCE)
    if #to_sort > 0 then
        return false
    end
    sorted = nil
    table.clear(people)
    for _, ped in list do
        if not is_zombie[ped] and not Game.is_nobody(ped) then
            table.insert(people, ped)
        end
    end
    look_after()
    return true
end

look_after = function()
    for ped in recruits do
        if not Game.exists(ped) or Game.dead(ped) then
            recruits[ped] = nil
            guarded[ped] = nil
            equals[ped] = nil
        elseif not is_zombie[ped] and not table.find(people, ped) then
            table.insert(people, ped)
        end
    end
    for ped, at in scared do
        if Game.now - at > 30.0 then
            scared[ped] = nil
        end
    end
    for ped, wound in bites do
        if Game.now - wound.at > 30.0 then
            bites[ped] = nil
        end
    end
end

-- Add-ons put props and marks on in "body_ready" and take them off
-- in "body_gone".
local function dress(z: Zombie)
    z.staggers = false -- not until it sets off: props can only be lined up on a body that keeps still
    Events.fire("body_ready", z)
end

-- How zombies and your own group feel about each other.
local function feel_about_you(player: string, relation: number)
    local yours = Game.call("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", player)
    if type(yours) == "number" and yours ~= 0 then
        Game.call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "u32,u32,u32->", relation, GROUP, yours)
        Game.call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "u32,u32,u32->", relation, yours, GROUP)
    end
end

-- While you are on their side without being one of them: they look for somebody else.
local spares_you = false
function Zombies.spare_you(player: string?, on: boolean)
    spares_you = on
    if player ~= nil then
        feel_about_you(player, if on then RELATION_RESPECT else RELATION_HATE)
    end
    if on then
        for _, z in Zombies.list do
            if z.target == player then
                z.target = nil
                z.tasked_at = -100.0
            end
        end
    end
end

function Zombies.prepare(player: string)
    if group_ready then
        return
    end
    group_ready = true
    Game.call("PED::ADD_RELATIONSHIP_GROUP", "u32,buf->b", GROUP, buffer.create(16))
    Game.call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "u32,u32,u32->", RELATION_RESPECT, GROUP, GROUP)
    Game.call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "u32,u32,u32->", RELATION_HATE, GROUP, GROUP_COP)
    Game.call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "u32,u32,u32->", RELATION_HATE, GROUP_COP, GROUP)
    feel_about_you(player, RELATION_HATE)
end

-- Every zombie, you included when you are one.
function Zombies.everyone(): { Zombie }
    if Zombies.you == nil then
        return Zombies.list
    end
    local all = table.clone(Zombies.list)
    table.insert(all, Zombies.you)
    return all
end

-- How many seconds of air a zombie gets in all.
function Zombies.lifespan(z: Zombie): number
    if z.most_air ~= nil then
        return z.most_air
    end
    return cfg.air_seconds * (1 + z.lungs * cfg.air_varies / 100) * z.lasts + z.extra_air + (if z.evolved then cfg.evolve_extra else 0)
end

-- `part` is how much of it is left, from 0 to 1.
--
-- Somebody with little health left falls down in this game and stays there. A special one should not, so it gets RESERVE on
-- top, and is dead once only that is left; see core/hits.luau.
local RESERVE = 200
Zombies.many, Zombies.tougher = 1, 1 -- more with a third and a fourth player, see core/calls
function Zombies.crowd(n: number): number
    return math.ceil(n * Zombies.many - 0.001)
end
-- Where friends fight in places of their own, as x and y: those around them are not left behind. Modes that allow it fill this.
Zombies.also_at = {} :: { { x: number, y: number } }
local function near_a_friend(x: number, y: number): boolean
    for _, place in Zombies.also_at do
        if Game.distance(x, y, 0, place.x, place.y, 0) <= (cfg.lose_radius or LOSE_RADIUS) then
            return true
        end
    end
    return false
end
local LEAST_HEALTH = 15 -- with 10 the game takes somebody for knocked out
local function set_health(ped: string, health: number, part: number?, special: boolean?)
    local full = math.max(LEAST_HEALTH, math.floor(health * cfg.health_percent / 100 * Zombies.tougher))
    local reserve = if special then RESERVE else 0
    Game.call("ENTITY::SET_ENTITY_MAX_HEALTH", "h,i32->", ped, full + reserve)
    Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", ped, reserve + math.max(1, math.floor(full * (part or 1))), Game.NOBODY, false, false)
end

function Zombies.reserve(z: Zombie): number
    return if z.boss then RESERVE else 0
end

-- How much of its health a zombie has left, from 0 to 1.
function Zombies.health_left(z: Zombie): number
    local full = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", z.ped)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped)
    local reserve = Zombies.reserve(z)
    return if type(full) == "number" and type(now) == "number" and full > reserve then math.clamp((now - reserve) / (full - reserve), 0, 1) else 1
end

function Zombies.set_health_left(z: Zombie, part: number)
    local full = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", z.ped)
    if type(full) == "number" then
        local reserve = Zombies.reserve(z)
        Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", z.ped, reserve + math.max(1, math.floor((full - reserve) * part)), Game.NOBODY, false, false)
    end
end

-- Gives a zombie these traits in place of the ones it had, or none. It keeps its wounds.
function Zombies.set_traits(z: Zombie, traits: Traits?)
    local old: Traits = z.traits or { speed = 1, health = 1, bite = 1, spread = 1, lasts = 1 }
    local new: Traits = traits or { speed = 1, health = 1, bite = 1, spread = 1, lasts = 1 }
    if old.health ~= new.health then
        local part = Zombies.health_left(z)
        z.health *= new.health / old.health
        set_health(z.ped, z.health, part, z.boss)
    end
    z.speed *= new.speed / old.speed
    z.bite *= new.bite / old.bite
    z.spread *= new.spread / old.spread
    z.lasts *= new.lasts / old.lasts
    z.traits = traits
    if traits == nil then
        z.color, z.hidden, z.flees, z.worth = nil, false, false, 0
    end
end

local function set_proofs(ped: string, boss: boolean)
    Shield.set(ped, Shots.proof() and not boss)
end

local GUNS_TOLD = 6 -- lines in the log
local guns_told = 0
local LIES_AFTER = 3.0 -- seconds
local last_gun: { gun: string, at: number }? = nil

-- For the log: whether the last one that fell still lies there a moment later, and where.
local function follow_gun()
    local g = last_gun
    if g == nil or Game.now - g.at < LIES_AFTER then
        return
    end
    last_gun = nil
    local x, y, z = nil, 0.0, 0.0
    if Game.exists(g.gun) then
        x, y, z = Game.position(g.gun)
    end
    Host.log(if x ~= nil then string.format("that gun lies at %.0f %.0f %.1f", x, y, z) else "that gun is gone already")
end

-- Somebody who turns has no more use for a gun, so it falls to the ground. Zombies never use one.
local function drop_gun(ped: string)
    if not cfg.guns_drop or Zombies.you ~= nil then
        return
    end
    local function is_gun(weapon: any): boolean
        return type(weapon) == "number" and weapon ~= 0 and weapon ~= WEAPON_UNARMED and Game.call("WEAPON::IS_WEAPON_MELEE_WEAPON", "u32->b", weapon) ~= true
    end
    local gun = Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", ped)
    local where = "in the hand"
    if not is_gun(gun) then
        gun, where = Game.call("WEAPON::GET_BEST_PED_WEAPON", "h,b,b->u32", ped, false, false), "put away"
        if not is_gun(gun) then
            return
        end
        Game.call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", ped, gun, true, 0, false, false, 0)
    end
    local dropped = Game.call("WEAPON::MAKE_PED_DROP_WEAPON", "h,b,i32,b,b->h", ped, false, 0, false, false)
    local fell = Game.valid(dropped)
    if not fell then
        Game.call("WEAPON::SET_PED_DROPS_INVENTORY_WEAPON", "h,u32->", ped, gun)
    end
    guns_told += 1
    if guns_told <= GUNS_TOLD then
        Host.log(string.format("a gun, 0x%08X, %s: %s", gun, where, if fell then "dropped" else "asked for the other way"))
        if fell then
            last_gun = { gun = dropped, at = Game.now }
        end
    end
end

-- Takes the game's melee away from a ped, or gives it back. It seems to work both ways: nobody can swing at someone
-- without it either. So a zombie only goes without while the game's own fighting moves it, and not near you.
function Zombies.can_melee(ped: string, on: boolean)
    Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, NO_MELEE, not on)
end

-- The game's own fighting. With "Grab and bite" on it may only walk or drive, never punch.
local function fight(z: Zombie, target: string)
    local you = target == Game.call("PLAYER::PLAYER_PED_ID", "->h")
    Zombies.can_melee(z.ped, you or not cfg.grabs)
    Game.fight(z.ped, target)
end

-- Makes a ped behave like a zombie. Used for people who turn and for the models they evolve into.
-- At about a third of its health the game keeps somebody on the ground as badly hurt. Not a zombie.
function Zombies.no_wounds(ped: string)
    Game.call("PED::SET_PED_CAN_BE_INCAPACITATED", "h,b->", ped, false)
    Game.call("PED::DISABLE_PED_INJURED_ON_GROUND_BEHAVIOUR", "h->", ped)
end

local function rewire(ped: string, boss: boolean)
    Game.keep_borrowed(ped)
    -- Owning the ped stops the game from despawning it mid-chase. Zombies.drop() hands it back.
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
    if Game.is_settled(ped) then
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false) -- off the chair
    else
        Game.call("TASK::CLEAR_PED_TASKS", "h,b->", ped, false)
    end
    Game.disarm(ped) -- so that nobody shoots once they have turned
    Game.call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", ped, GROUP)
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
    Game.call("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", ped, 0, false)
    Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, 7, true) -- shooting zombies is not a crime
    Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, 634, true) -- no chatting
    if cfg.wounds_no_stop then
        Zombies.no_wounds(ped)
    end
    Zombies.can_melee(ped, true)
    set_proofs(ped, boss)
    Game.call("PED::_SET_HEALTH_RECHARGE_MULTIPLIER", "h,f32->", ped, 0.0) -- wounds stay
    for attribute, on in
        {
            [7] = true, -- always fight
            [8] = false, -- never flee
            [23] = true, -- fight armed people bare-handed
            [38] = false, -- flinch when shot
            [43] = true, -- no fleeing from combat
            [65] = false, -- no fleeing in vehicles
            [102] = false, -- no cover
            [115] = false, -- no driving
        }
    do
        Game.call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, attribute, on)
    end
end

local BODY_WAITS = 8 -- seconds for a new body to arrive
local BODY_TRIES = 4
local BODY_RESTS = 2.0 -- seconds between tries
local BODY_NEAR = 30.0 -- metres: a body that came too late is not further off than this
local again: { { z: Zombie, kind: Kinds.Kind, from: string, try: number, at: number } } = {}

-- Everyone near a zombie or you who is not a zombie. The zombie's own list leaves people out while it is busy,
-- and a body that another zombie just got must not be taken for this one's.
local function strangers_near(z: Zombie): { string }
    local near: { [string]: boolean } = {}
    if Game.exists(z.ped) then
        Game.add_people_near(z.ped, near)
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) then
        Game.add_people_near(player, near)
        near[player] = nil
    end
    local list = {}
    for ped in near do
        if not is_zombie[ped] then
            table.insert(list, ped)
        end
    end
    return list
end

-- A body that was asked for and came after we had stopped waiting.
local function late_body(z: Zombie, model: string): string?
    local x, y, height = Game.position(z.ped)
    local wanted = string.upper(tostring(Host.model_hash(model)))
    for _, ped in strangers_near(z) do
        if Game.exists(ped) and not Game.dead(ped) and string.upper(tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped))) == wanted then
            local px, py, pz = Game.position(ped)
            if x ~= nil and px ~= nil and Game.distance(x, y, height, px, py, pz) < BODY_NEAR then
                return ped
            end
        end
    end
    return nil
end

local function move_into(z: Zombie, kind: Kinds.Kind, ped: string, keeps_wounds: boolean?)
    local part = if keeps_wounds then Zombies.health_left(z) else 1
    local old = z.ped
    local ox, oy, oz = Game.position(old)
    if ox ~= nil then
        Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, ox, oy, oz, false, false, false, 0.0)
    end
    Events.fire("body_gone", z)
    is_zombie[old] = nil
    is_zombie[ped] = true
    z.ped = ped
    z.own_body = true
    z.target = nil
    Game.delete_ped(old)
    rewire(ped, z.boss and not z.bulletproof)
    set_health(ped, z.health * kind.health, part, z.boss)
    dress(z)
end

-- `from` is the body it had when the new one was asked for.
local function still_wants(z: Zombie, kind: Kinds.Kind, from: string): boolean
    return z.ped == from and is_zombie[from] == true and Game.exists(from) and not Game.dead(from) and z.kind == kind
end

-- Swaps a zombie's body for its kind's model. The old body carries on until the new one has
-- arrived. In a busy street the game now and then never makes it, so it is asked again. After BODY_TRIES the old
-- one stays. `keeps_wounds` is for one that is being fought already.
local function change_body(z: Zombie, kind: Kinds.Kind, keeps_wounds: boolean?, try: number?)
    local from = z.ped
    local x, y, height = Game.position(from)
    local model = Kinds.installed(kind)
    if x == nil or model == nil then
        Events.fire("no_body", z)
        return
    end
    spawner:spawn_async({
        model = model,
        x = x,
        y = y,
        z = height,
        heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", z.ped),
        behavior = "none",
        timeout_ms = BODY_WAITS * 1000,
        async_candidates = function(): { string }
            return strangers_near(z)
        end,
    }, function(ped: string?, problem: string?)
        if ped == nil then
            local tries = try or 1
            Host.log(string.format("%s did not come, try %d of %d, %d others near: %s", kind.name, tries, BODY_TRIES, #strangers_near(z), tostring(problem)))
            if still_wants(z, kind, from) then
                if tries == 1 and not z.own_body then
                    Events.fire("no_body", z) -- the costume, for as long as it takes
                end
                table.insert(again, { z = z, kind = kind, from = from, try = tries + 1, at = Game.now + BODY_RESTS })
            end
            return
        end
        spawner:untrack(ped)
        if not still_wants(z, kind, from) then
            Game.delete_ped(ped) -- it died, or turned into something else, while its new body was loading
            return
        end
        move_into(z, kind, ped, keeps_wounds)
        if try ~= nil then
            Host.log(string.format("%s came on try %d", kind.name, try))
        end
    end)
end

local function try_again()
    for i = #again, 1, -1 do
        local a = again[i]
        if Game.now >= a.at then
            table.remove(again, i)
            if still_wants(a.z, a.kind, a.from) then
                local model = Kinds.installed(a.kind)
                local late = if model ~= nil then late_body(a.z, model) else nil
                if late ~= nil then
                    Host.log(a.kind.name .. " came late")
                    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", late, true, true)
                    move_into(a.z, a.kind, late, true)
                elseif a.try <= BODY_TRIES then
                    change_body(a.z, a.kind, true, a.try)
                end
                return -- the others in the next frames
            end
        end
    end
end

-- How much higher the head of this one is than a person's.
function Zombies.taller(z: Zombie): number
    return (z.size - 1) * 1.75
end

-- Where one stands: x, y, the height of its feet, and how tall it is. A big one is still moved about by a body the
-- size of a person, so its middle is as far off the ground as anyone's.
function Zombies.outline(z: Zombie): (number?, number, number, number)
    local x, y, height = Game.position(z.ped)
    return x, y, height - 1, 1.83 * z.size
end

-- Turns one that has evolved into something bigger, with all its health back. It keeps its body when the
-- game does not have the character of this kind. True when a new body is on its way.
function Zombies.transform(z: Zombie, kind: Kinds.Kind): boolean
    if (z :: any).rare ~= nil then
        return false
    end
    z.kind = kind
    z.speed *= kind.speed
    z.bite *= kind.bite
    set_health(z.ped, z.health * kind.health, 1, z.boss)
    if Kinds.installed(kind) == nil then
        return false
    end
    change_body(z, kind, true)
    return true
end

-- Rotten, whatever the Look says. For the testing mode.
function Zombies.make_gruesome(z: Zombie)
    Zombies.set_traits(z, nil)
    z.gruesome = true
end

-- One of rare.luau: a body and traits of its own from the start. It never evolves into anything else.
function Zombies.become_rare(z: Zombie, kind: Kinds.Kind)
    Zombies.set_traits(z, nil)
    z.gruesome, z.evolved, z.kind = false, true, kind
    z.speed *= kind.speed
    z.bite *= kind.bite
    set_health(z.ped, z.health * kind.health, 1, z.boss)
    change_body(z, kind)
end

-- The first of a name is said at once. Those that follow soon after come together in the next message.
local EVOLVED_EVERY = 25.0 -- seconds
local evolved_at: { [string]: number } = {}
local evolved_since: { [string]: number } = {}
local function tell_evolved(name: string)
    if Game.now - (evolved_at[name] or -math.huge) < EVOLVED_EVERY then
        evolved_since[name] = (evolved_since[name] or 0) + 1
        return
    end
    local more = evolved_since[name] or 0
    evolved_at[name], evolved_since[name] = Game.now, 0
    Notices.say(if more > 0 then string.format("%d more have evolved", more + 1) else name .. " has evolved", "evolved " .. name)
end

-- Into this kind, or one of its own choosing.
function Zombies.evolve(z: Zombie, into: Kinds.Kind?)
    if (z :: any).rare ~= nil then
        return
    end
    local kind = into
    if kind == nil then
        if z.gruesome then
            local alive = {}
            for _, other in Zombies.list do
                if other.evolved and other.kind ~= nil then
                    alive[other.kind.name] = true
                end
            end
            kind = Kinds.mini_boss(alive) or Kinds.runner(Game.call("PED::IS_PED_MALE", "h->b", z.ped) == false)
        else
            kind = Kinds.pick()
        end
    end
    if kind ~= nil then
        kind = Kinds.in_a_look(kind)
        z.gruesome = kind.gruesome
    end
    Zombies.set_traits(z, nil) -- from here on it is what its kind makes it
    z.evolved = true
    z.kind = kind
    Zombies.stats.evolved += 1
    if kind ~= nil then
        z.speed *= kind.speed
        z.bite *= kind.bite
        z.extra_air += kind.extra_air
        set_health(z.ped, z.health * kind.health, 1, z.boss)
    end
    Events.fire("body_gone", z) -- anything worn or marked is redone for the evolved look
    dress(z)
    z.head_hits = 0
    Events.fire("evolved", z)
    if kind == nil then
        tell_evolved("One of them")
        return
    end
    tell_evolved(if kind.gruesome then "A runner" else kind.name)
    if Kinds.keeps_body(kind) then
        Events.fire("no_body", z)
        return
    end
    change_body(z, kind)
end

local function new_zombie(ped: string, health: number, officer: boolean): Zombie
    return {
        ped = ped,
        health = health,
        kind = nil,
        age = 0.0,
        breathed = 0.0,
        air_use = 1,
        evolved = false,
        own_body = false,
        officer = officer,
        kills = 0,
        head_hits = 0,
        speed = 1,
        bite = 1,
        spread = 1,
        strain = 1,
        disarm_at = Game.now + DISARM_EVERY,
        extra_air = 0,
        lasts = 1,
        lungs = math.random() * 2 - 1,
        color = nil,
        traits = nil,
        gruesome = false,
        hidden = false,
        flees = false,
        worth = 0,
        boss = false,
        staggers = false,
        slow_until = 0.0,
        called_to = nil,
        called_until = 0.0,
        lies_until = nil,
        down_at = -100.0,
        twitch_at = 0.0,
        dressed_at = nil,
        busy_until = 0.0,
        still_until = 0.0,
        target = nil,
        target_settled = false,
        target_distance = 0.0,
        stuck = 0,
        tasked_at = -100.0,
        bite_at = Game.now + 1.0,
        bulletproof = false,
        size = 1,
        most_air = nil,
    }
end

-- One that another player's game runs. This one shows it, and can kill it; whoever asked for it moves it, and says how it is.
export type Look = { health: number, kind: Kinds.Kind?, evolved: boolean, gruesome: boolean, own_body: boolean, boss: boolean, runs: boolean, hidden: boolean, size: number, color: any? }
local function take_look(z: Zombie, look: Look)
    local kind = look.kind
    z.kind, z.evolved, z.gruesome, z.own_body, z.hidden = kind, look.evolved, look.gruesome, look.own_body, look.hidden
    z.boss, z.runs, z.size, z.color = look.boss, look.runs, look.size, look.color
    z.speed, z.bite = if kind ~= nil then kind.speed else 1, if kind ~= nil then kind.bite else 1
    Game.call("ENTITY::SET_ENTITY_MAX_HEALTH", "h,i32->", z.ped, look.health)
    Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", z.ped, look.health, Game.NOBODY, false, false)
    set_proofs(z.ped, z.boss)
    dress(z)
    if z.evolved and not z.own_body then
        Events.fire("no_body", z)
    end
end

function Zombies.from_afar(ped: string, look: Look): Zombie
    rewire(ped, false)
    local z = new_zombie(ped, look.health, false)
    z.remote, z.most_air = true, 1000000
    is_zombie[ped] = true
    recruits[ped], bites[ped] = nil, nil
    table.insert(Zombies.list, z)
    take_look(z, look)
    Events.fire("became", z)
    return z
end

-- It has evolved, or the like, and kept its body.
function Zombies.looks_now(z: Zombie, look: Look)
    local part = Zombies.health_left(z)
    Events.fire("body_gone", z)
    take_look(z, look)
    Zombies.set_health_left(z, part)
end

-- Whether it is a victim that has not got up yet.
function Zombies.is_lying(z: Zombie): boolean
    return z.lies_until ~= nil
end

local function has_turned(z: Zombie)
    Zombies.stats.turned += 1
    Events.fire("turned", z)
end

-- One frame of a victim on the ground: still at first, then it stirs, then it is one of them.
local function lie(z: Zombie, up_at: number)
    if Game.now >= up_at then
        z.lies_until = nil
        z.dressed_at = Game.now + GETS_UP_IN
        set_proofs(z.ped, false)
        Zombies.hold(z, GETS_UP_IN + TURN_FREEZE)
        return
    end
    if Game.now - z.down_at > DOWN_EVERY then
        z.down_at = Game.now
        Game.knock_over(z.ped, math.floor(math.min(up_at - Game.now, DOWN_EVERY + 0.5) * 1000))
    end
    if up_at - Game.now < STIRS_FOR and Game.now >= z.twitch_at then
        z.twitch_at = Game.now + TWITCH_EVERY * (0.6 + math.random() * 0.8)
        Game.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", z.ped, (math.random() - 0.5) * TWITCH, (math.random() - 0.5) * TWITCH, TWITCH)
        Events.fire("stirs", z)
    end
end

-- Makes someone one of them. `slowly` is for a victim, who lies there for a while first. Without
-- `gruesome`, the Look decides.
-- `new` is somebody the mod has just put there, whose gun would come from nowhere.
function Zombies.turn(ped: string, slowly: boolean?, gruesome: boolean?, new: boolean?): Zombie
    local health = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped)
    if type(health) ~= "number" or health <= 0 then
        health = 200
    end
    local officer = Game.is_cop(ped)
    if not new then
        drop_gun(ped)
    end
    rewire(ped, false)
    set_health(ped, health)
    local z = new_zombie(ped, health, officer)
    if gruesome == nil then
        gruesome = Kinds.turns_gruesome()
    end
    z.gruesome = gruesome == true
    is_zombie[ped] = true
    recruits[ped] = nil
    bites[ped] = nil
    table.insert(Zombies.list, z)
    if slowly then
        z.lies_until = Game.now + LIES_FOR[1] + math.random() * (LIES_FOR[2] - LIES_FOR[1])
        z.still_until = z.lies_until :: number
        set_proofs(ped, true)
        Events.fire("lies", z)
        return z
    end
    Zombies.hold(z, TURN_FREEZE)
    dress(z)
    has_turned(z)
    return z
end

-- Makes you one of them, with this much air. The others leave you alone. Zombies.clear undoes it.
function Zombies.become(player: string, air: number): Zombie
    local z = new_zombie(player, 200, false)
    z.most_air = air
    is_zombie[player] = true
    Zombies.you = z
    feel_about_you(player, RELATION_RESPECT)
    return z
end

-- Adds the people around those furthest from you, because the game lists only the ones close to somebody.
local function look_further(px: number, py: number, pz: number, player: string)
    local far: { { ped: string, d: number, side: number } } = {}
    local known: { [string]: boolean } = {}
    for _, ped in people do
        known[ped] = true
        local x, y, z = nil, 0.0, 0.0
        if Game.exists(ped) then
            x, y, z = Game.position(ped)
        end
        if x ~= nil then
            table.insert(far, { ped = ped, d = Game.distance(x, y, z, px, py, pz), side = math.floor((math.atan2(y - py, x - px) / (2 * math.pi) % 1) * LOOKOUTS) })
        end
    end
    table.sort(far, function(a, b)
        return a.d > b.d
    end)
    local looked: { [number]: boolean } = {}
    local found: { [string]: boolean } = {}
    for _, one in far do -- the furthest one on every side
        if not looked[one.side] then
            looked[one.side] = true
            Game.add_people_near(one.ped, found)
        end
    end
    local more = 0
    for ped in found do
        if more >= MOST_MORE then
            break
        elseif not known[ped] and not is_zombie[ped] then
            more += 1
            if Game.is_bystander(ped, player) then
                table.insert(people, ped)
            end
        end
    end
end

-- Turns up to `count` people around you, and says how many it found. The closest ones, or with `within` larger than
-- the game's own list, the closest one and others all over that many metres.
function Zombies.infect_near(player: string, count: number, within: number?): number
    local px, py, pz = Game.position(player)
    if px == nil then
        return 0
    end
    if within ~= nil and within > LISTED then
        look_further(px, py, pz, player)
    end
    local near: { { ped: string, d: number } } = {}
    for _, ped in people do
        local x, y, z = nil, 0.0, 0.0
        if not is_zombie[ped] and guarded[ped] == nil and Game.exists(ped) and not Game.dead(ped) then
            x, y, z = Game.position(ped)
        end
        if x ~= nil then
            local d = Game.distance(x, y, z, px, py, pz)
            if d > NOT_CLOSER and d < (within or math.huge) then
                table.insert(near, { ped = ped, d = d })
            end
        end
    end
    table.sort(near, function(a, b)
        return a.d < b.d
    end)
    local turned = math.min(#near, count)
    local wide = within ~= nil and within > LISTED
    for i = 1, turned do
        Zombies.turn(near[if wide then math.floor((i - 1) * #near / turned) + 1 else i].ped)
    end
    return turned
end

-- Turns somebody who is within so many metres of this place, but not right next to you. False when there is nobody.
function Zombies.infect_around(player: string, x: number, y: number, z: number, within: number): boolean
    local px, py, pz = Game.position(player)
    local fit = {}
    for _, ped in people do
        local x2, y2, z2 = nil, 0.0, 0.0
        if not is_zombie[ped] and guarded[ped] == nil and Game.exists(ped) and not Game.dead(ped) then
            x2, y2, z2 = Game.position(ped)
        end
        if x2 ~= nil and px ~= nil and Game.distance(x, y, z, x2, y2, z2) < within and Game.distance(px, py, pz, x2, y2, z2) > LATE_FROM_YOU then
            table.insert(fit, ped)
        end
    end
    if #fit == 0 then
        return false
    end
    Zombies.turn(fit[math.random(#fit)])
    return true
end

-- Brings in a zombie that was nobody around here, as one of the people the game has about. `on_ready` gets
-- the zombie, or nil when it could not appear. Without `gruesome`, the Look decides.
-- With `woman` it is a woman or a man, and not whoever comes.
local REFUSALS, ASKS_AGAIN = 3, 20.0 -- in a row, and then seconds until the next try
local refused, refused_until = 0, -math.huge
Zombies.refusals = 0 -- for the log
Zombies.limit = math.huge -- lower once VISE had to stop us

-- Whether the game had no room for the last few. Whoever keeps sending more should wait.
function Zombies.no_room(): boolean
    return #Zombies.list >= Zombies.limit or not Game.room("zombie") or (Game.now < refused_until and refused_until - Game.now <= ASKS_AGAIN)
end

function Zombies.spawn(x: number, y: number, z: number, on_ready: (Zombie?) -> (), gruesome: boolean?, woman: boolean?)
    if gruesome == nil then
        gruesome = Kinds.turns_gruesome()
    end
    local all = if not gruesome then STRANGERS elseif Settings.values.torn_clothes == "Everyone" then WORN_OUT else ANYBODY
    local bodies = all
    if woman ~= nil then
        bodies = {}
        for _, model in all do
            if (string.find(model, "^a_f_") ~= nil) == woman then
                table.insert(bodies, model)
            end
        end
    end
    spawner:spawn_async({
        model = bodies[math.random(#bodies)],
        x = x,
        y = y,
        z = z,
        heading = math.random() * math.pi * 2,
        behavior = "none",
        timeout_ms = 8000,
    }, function(ped: string?, problem: string?)
        if ped == nil then
            Zombies.refusals += 1
            refused += 1
            if refused <= REFUSALS then
                Host.problem("a zombie could not appear: " .. tostring(problem))
            end
            if refused >= REFUSALS then
                refused_until = Game.now + ASKS_AGAIN
                Host.log(string.format("crowd: the game made none %d times in a row, with %d zombies there. The next try is in %.0f s", refused, #Zombies.list, ASKS_AGAIN))
            end
            on_ready(nil)
            return
        end
        refused, refused_until = 0, -math.huge
        spawner:untrack(ped)
        if is_zombie[ped] then -- it found one that was already here
            on_ready(nil)
            return
        end
        on_ready(Zombies.turn(ped, false, gruesome, true))
    end)
end

-- Makes a zombie the mode's special one, with this many times its health.
function Zombies.crown(z: Zombie, health: number, bulletproof: boolean?)
    Zombies.set_traits(z, nil)
    z.boss = true
    z.bulletproof = bulletproof == true
    z.health *= health
    z.extra_air = math.huge
    set_proofs(z.ped, not z.bulletproof)
    set_health(z.ped, z.health, 1, true)
end

-- The bodies add-on puts a function here that takes a body over, and says so with true. Without it the game gets them.
Zombies.keep_body = nil :: ((string) -> boolean)?

local function let_go_of(ped: string)
    local keep = Zombies.keep_body
    if keep == nil or not Game.exists(ped) or not Game.room("extra") or not keep(ped) then
        Game.release(ped)
    end
end

-- Stops tracking a zombie and gives the body back to the game to clean up.
local function drop(index: number)
    local z = table.remove(Zombies.list, index) :: Zombie
    is_zombie[z.ped] = nil
    Events.fire("body_gone", z)
    let_go_of(z.ped)
end

-- Takes a zombie away, body and all, as if it had never been there.
function Zombies.remove(z: Zombie)
    local index = table.find(Zombies.list, z)
    if index == nil then
        return
    end
    table.remove(Zombies.list, index)
    is_zombie[z.ped] = nil
    Grab.break_hold(z.ped)
    Events.fire("body_gone", z)
    Events.fire("removed", z)
    Game.delete_ped(z.ped)
end

-- The air has every one of them at once, apart from a mode's special one.
function Zombies.gasp()
    for _, z in Zombies.list do
        if not z.boss then
            z.breathed = math.huge
        end
    end
end

-- Kills the zombie and counts what killed it.
local function finish(index: number, cause: string)
    local z = Zombies.list[index]
    Zombies.stats.deaths[cause] = (Zombies.stats.deaths[cause] or 0) + 1
    if not Game.dead(z.ped) then
        Game.kill(z.ped, Game.NOBODY)
    end
    Events.fire("died", z, cause)
    drop(index)
end

-- Those of an outbreak that is over. Killing and letting go of a whole crowd in one frame is hard on the game, and it
-- has crashed right after that, so they drop a few at a time.
local DROPS_A_FRAME = 2
local LIES_FIRST = 1.0 -- seconds between dropping one and leaving the body to the game
local leaving: { { ped: string, dropped_at: number? } } = {}
local left = 0 -- how many there were

local function drop_next(at_once: boolean?)
    if #leaving == 0 then
        return
    end
    local drops, let_go = if at_once then math.huge else DROPS_A_FRAME, if at_once then math.huge else 1
    for i = #leaving, 1, -1 do
        local body = leaving[i]
        if body.dropped_at == nil and drops > 0 then
            drops -= 1
            body.dropped_at = Game.now
            if Game.exists(body.ped) then
                Game.kill(body.ped, Game.NOBODY)
            end
            if i == 1 then
                Host.log("ending: all of them are down")
            end
        end
        if body.dropped_at ~= nil and let_go > 0 and (at_once or Game.now - body.dropped_at >= LIES_FIRST) then
            let_go -= 1
            table.remove(leaving, i)
            is_zombie[body.ped] = nil
            if at_once then
                Game.release(body.ped)
            else
                let_go_of(body.ped)
            end
        end
    end
    if #leaving == 0 then
        Host.log(string.format("ending: let go of all %d", left))
    end
end

-- True until the last one of an outbreak that is over has been let go.
function Zombies.is_ending(): boolean
    return #leaving > 0
end

-- Drops every zombie and forgets the outbreak. `at_once` is for when there is no next frame.
function Zombies.clear(at_once: boolean?)
    Grab.clear()
    if Zombies.you ~= nil then
        local ped = Zombies.you.ped
        Zombies.you = nil
        is_zombie[ped] = nil
        if Game.exists(ped) then
            feel_about_you(ped, RELATION_HATE)
        end
    end
    spawner:cleanup("delete")
    for i = #Zombies.list, 1, -1 do
        local z = table.remove(Zombies.list, i) :: Zombie
        Events.fire("body_gone", z)
        table.insert(leaving, { ped = z.ped })
    end
    left = #leaving
    if left > 0 then
        Host.log(string.format("ending: %d to drop", left))
    end
    if at_once then
        drop_next(true)
    end
    table.clear(again)
    table.clear(bites)
    table.clear(counted)
    table.clear(people)
    table.clear(recruits)
    table.clear(guarded)
    table.clear(equals)
    table.clear(scared)
end

function Zombies.reset_stats()
    Zombies.stats = { turned = 0, evolved = 0, killed = 0, deaths = {} }
    table.clear(settled_seen)
end

-- How it goes up to someone, as the game counts it: 1 is a walk, 2 a run and 3 a sprint.
local function gait(z: Zombie): number
    return if z.runs then 3.0 elseif not z.gruesome then 2.0 elseif z.evolved then 3.0 else 1.0
end

-- Runs a zombie right up to someone without the game's own fighting, so that it grabs and never
-- punches. Fighting still takes over for a while when it is getting nowhere, unless `never_fights`.
local function run_at(z: Zombie, target: string, distance: number, never_fights: boolean?)
    local since = Game.now - z.tasked_at
    if z.target == target then
        if since < RUN_CHECK or (z.stuck >= STUCK and since < RETASK_EVERY) then
            return
        end
        if z.stuck >= STUCK or never_fights then
            z.stuck = 0
        elseif distance > BITE_RANGE and distance > z.target_distance - 0.5 then
            z.stuck += 1
        else
            z.stuck = 0
        end
    else
        z.stuck = 0
    end
    z.target = target
    z.target_distance = distance
    z.tasked_at = Game.now
    if z.stuck >= STUCK then
        fight(z, target)
        return
    end
    Zombies.can_melee(z.ped, true)
    Game.call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", z.ped, target, -1, 0.7, gait(z))
    Game.call("PED::SET_PED_KEEP_TASK", "h,b->", z.ped, true)
end

-- Another way for them to fight you, from core/infection.luau. Nobody uses it while its setting is off.
-- `runs` says whether one this far off runs up to you by itself; else the game's own fighting moves it.
type Combat = { fits: (Zombie) -> boolean, meets: (Zombie, string) -> (), tackled: (Zombie, string) -> (), runs: (Zombie, number) -> boolean }
Zombies.other_combat = nil :: Combat?
Zombies.ours_at = -math.huge -- when the mod itself last hurt you, so that this is not taken for a blow of the game's

local function other_combat(z: Zombie, target: string): Combat?
    local other = Zombies.other_combat
    return if other ~= nil and target == Game.call("PLAYER::PLAYER_PED_ID", "->h") and other.fits(z) then other else nil
end

local function chase(z: Zombie, target: string, settled: boolean, distance: number)
    -- The game's own fighting pulls people out of their cars.
    local safe = cfg.car_is_safe and (Game.in_vehicle(target) or Ride.is_beside(target))
        or (target == Game.call("PLAYER::PLAYER_PED_ID", "->h") and Grab.shut_in(target, z.ped))
    if safe then
        Ride.keep_out(z.ped)
    end
    local other = other_combat(z, target)
    if safe or (not Game.in_vehicle(target) and ((other == nil and cfg.grabs) or (other ~= nil and other.runs(z, distance)))) then
        run_at(z, target, distance, safe)
        z.ran = true
        return
    end
    if z.ran then -- it has got there, and does not wait for its next turn
        z.ran = nil
        z.stuck = 0
        z.tasked_at = -100.0
    end
    local same = z.target == target and z.target_settled == settled
    if same and Game.now - z.tasked_at < RETASK_EVERY then
        return
    end
    -- The game's own fighting does not always start against someone sitting down, so walk up to them,
    -- and to anyone it is getting no closer to.
    local walk = settled or (same and distance > BITE_RANGE and distance > z.target_distance - 1.0)
    z.target_settled = settled
    z.target_distance = distance
    if walk then
        z.target = target
        z.tasked_at = Game.now
        Game.call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", z.ped, target, -1, 1.0, gait(z))
        Game.call("PED::SET_PED_KEEP_TASK", "h,b->", z.ped, true)
        return
    end
    if same and Game.call("PED::IS_PED_IN_COMBAT", "h,h->b", z.ped, target) == true then
        z.tasked_at = Game.now
        return
    end
    z.target = target
    z.tasked_at = Game.now
    fight(z, target)
end

-- Someone sitting down gets up and runs when a zombie comes close. If they are still there a moment
-- later they are put on their feet.
local function scare(z: Zombie, target: string)
    local at = scared[target]
    if at == nil then
        scared[target] = Game.now
        Game.scare_up(target, z.ped, false)
    elseif Game.now - at > 2.0 then
        scared[target] = Game.now
        Game.scare_up(target, z.ped, true)
    end
end

-- Being run at does not worry people the way the game's own fighting does, so some are told to run. The
-- police stand their ground.
local function panic(z: Zombie, target: string)
    if scared[target] == nil and guarded[target] == nil then
        scared[target] = Game.now
        if math.random() * 100 < FEARS[cfg.people_fear][2] and not Game.is_cop(target) then
            Game.scare_up(target, z.ped, false)
        end
    end
end

local softener: ((number) -> number)? = nil
Zombies.spare = nil :: ((string, number) -> number)? -- a quest puts one here: what is left of the harm to somebody
Zombies.on_quest = nil :: (() -> boolean)? -- and this: whether you are on one, with its own way of going down

-- What takes some of the harm that zombies do to you, such as body armor: gets the damage and returns what is left.
function Zombies.soften(fn: (number) -> number)
    softener = fn
end

local next_claw = 0.0

-- One bite is half of what the setting says, because a hold has two of them, and so has a tackle with its blow.
local function hurt_player(z: Zombie, player: string, share: number)
    local full = cfg.bite_damage * z.bite * share
    local damage = math.floor((if softener ~= nil then softener(full) else full) + 0.5)
    if damage > 0 then
        Events.fire("bites_you", z, player)
    end
    if Zombies.spare ~= nil then
        damage = Zombies.spare(player, damage)
    end
    Zombies.ours_at = Game.now
    Game.call("PED::APPLY_DAMAGE_TO_PED", "h,i32,i32,h,b,u32->", player, damage, 0, z.ped, false, WEAPON_UNARMED)
end

local function bites_needed(z: Zombie): number
    return if z.evolved then math.max(1, cfg.bites_to_kill - 1) else cfg.bites_to_kill
end

-- The last bite: the victim either turns or drops. `percent` is the chance to turn, in place of the setting.
local function finish_off(z: Zombie, target: string, percent: number?)
    if guarded[target] ~= nil then -- also when it was you who bit
        guarded[target](z)
        return
    end
    bites[target] = nil
    z.kills += 1
    z.target = nil
    Zombies.stats.killed += 1
    Events.fire("bitten", z, target)
    local chance = percent or cfg.turn_percent
    if #Zombies.list < math.min(cfg.max_zombies, Zombies.limit) and Game.room("zombie") and math.random() * 100 < chance * z.spread * z.strain then
        Zombies.turn(target, cfg.slow_rise).strain = if chance >= 100 then 1 else z.strain * THINS
    else
        Game.kill(target, z.ped)
        if Zombies.keep_body ~= nil then
            Zombies.keep_body(target)
        end
    end
end

Zombies.finish_off = finish_off

-- Counts a death as this zombie's, for the kill limit and the numbers on screen.
function Zombies.credit(z: Zombie, victim: string)
    if victim ~= Game.NOBODY and not is_zombie[victim] and not counted[victim] then
        counted[victim] = true
        z.kills += 1
        Zombies.stats.killed += 1
        Events.fire("bitten", z, victim)
    end
end

-- Somebody a script put there or looks after, such as the police we send or Dr. Gale Force. They have a mind of their own.
function Zombies.is_cast(ped: string): boolean
    return recruits[ped] == true
end

function Zombies.is_zombie(ped: string): boolean
    return is_zombie[ped] == true
end

-- Damage that is not a bite, such as a special power. Nobody turns from it.
function Zombies.hurt(z: Zombie, ped: string, damage: number)
    if softener ~= nil and ped == Game.call("PLAYER::PLAYER_PED_ID", "->h") then
        damage = math.floor(softener(damage) + 0.5)
    end
    if Zombies.spare ~= nil then
        damage = Zombies.spare(ped, damage)
    end
    if ped == Game.call("PLAYER::PLAYER_PED_ID", "->h") then
        Zombies.ours_at = Game.now
    end
    Game.call("PED::APPLY_DAMAGE_TO_PED", "h,i32,i32,h,b,u32->", ped, damage, 0, z.ped, false, WEAPON_UNARMED)
end

-- After a victim it has had enough for a moment, and whoever saw it runs. Not in the modes where they are all after you.
local function had_one(z: Zombie, victim: string)
    if cfg.hunt_you or z.boss then
        return
    end
    if cfg.feed_seconds > 0 then
        local seconds = cfg.feed_seconds + (z.kills - 1) * FULLER
        z.busy_until = Game.now + seconds
        Zombies.hold(z, seconds)
        Events.fire("feeds", z)
    end
    if not cfg.bite_panic then
        return
    end
    local x, y, height = Game.position(z.ped)
    local saw = 0
    for _, ped in people do
        if saw >= SEE_IT or x == nil then
            break
        elseif ped ~= victim and scared[ped] == nil and guarded[ped] == nil and not is_zombie[ped] and Game.exists(ped) and not Game.dead(ped) and not Grab.is_held(ped) then
            local px, py, pz = Game.position(ped)
            if px ~= nil and Game.distance(x, y, height, px, py, pz) < SEES_A_BITE then
                saw += 1
                if math.random() * 100 < FLEE_PERCENT and not Game.is_cop(ped) then
                    scared[ped] = Game.now
                    Game.scare_up(ped, z.ped, false)
                end
            end
        end
    end
end

local function grab(z: Zombie, target: string, player: string)
    local yours = target == player
    Grab.start(z.ped, target, yours, if yours or guarded[target] ~= nil then 1 else bites_needed(z), function()
        Sounds.at("bite", z.ped)
        Events.fire("teeth", z, target)
        if yours then
            hurt_player(z, player, 0.5)
        end
    end, function()
        z.tasked_at = -100.0 -- off after the next one straight away
        if yours then
            return
        elseif guarded[target] ~= nil then
            guarded[target](z)
        elseif not is_zombie[target] then
            finish_off(z, target)
            had_one(z, target)
        end
    end, nil, nil, nil, nil, guarded[target] ~= nil)
    Events.fire("grabbed", z, target)
end

-- It has run you over: that hurts, and it holds you down for a last bite.
function Zombies.tackled(z: Zombie, player: string)
    local other = other_combat(z, player)
    if other ~= nil then
        z.bite_at = Game.now + GRAB_EVERY
        other.tackled(z, player)
        return
    end
    hurt_player(z, player, 0.5)
    z.bite_at = Game.now + GRAB_EVERY
    if not cfg.grabs or not Grab.can_hold(player, player, z.ped) then
        return
    end
    Grab.start(z.ped, player, true, 1, function()
        Sounds.at("bite", z.ped)
        Events.fire("teeth", z, player)
        hurt_player(z, player, 0.5)
    end, function()
        z.tasked_at = -100.0
    end, false, true)
    Events.fire("grabbed", z, player)
end

local function bite(z: Zombie, target: string, player: string)
    if z.size > 1 then
        return -- its hands are up there somewhere; it has a power for this
    elseif Game.call("PED::IS_PED_RAGDOLL", "h->b", z.ped) == true then
        return -- it lies on the ground, and would let go at once
    elseif target == player and cfg.car_is_safe and Ride.is_beside(player) then
        return -- let them get in
    elseif target == player and Grab.shut_in(player, z.ped) then
        return -- it is outside
    elseif z.headless then -- nothing to bite with, but it still has its hands
        z.bite_at = Game.now + BITE_EVERY
        if target == player then
            hurt_player(z, player, CLAWS)
        elseif guarded[target] == nil then
            Game.damage(target, BITE_DAMAGE_NPC, z.ped)
        end
        return
    end
    local other = other_combat(z, target)
    if other ~= nil then
        z.bite_at = Game.now + 0.5
        other.meets(z, player)
        return
    end
    if cfg.grabs then
        if Grab.can_hold(target, player, z.ped) then
            z.bite_at = Game.now + GRAB_EVERY
            grab(z, target, player)
        elseif target == player and cfg.crowd_bites and Grab.is_held(player) and not Grab.is_holding(z.ped) and Game.now >= next_claw then
            next_claw = Game.now + CLAWS_EVERY
            z.bite_at = Game.now + BITE_EVERY
            hurt_player(z, player, CLAWS)
        end
        return
    end
    z.bite_at = Game.now + BITE_EVERY
    if target == player then
        hurt_player(z, player, 1)
        return
    elseif guarded[target] ~= nil then
        guarded[target](z)
        return
    end
    local wound = bites[target] or { count = 0, at = Game.now }
    wound.count += 1
    wound.at = Game.now
    bites[target] = wound
    if wound.count < bites_needed(z) then
        Game.call("PED::APPLY_DAMAGE_TO_PED", "h,i32,i32,h,b,u32->", target, BITE_DAMAGE_NPC, 0, z.ped, false, WEAPON_UNARMED)
        return
    end
    finish_off(z, target)
    had_one(z, target)
end

-- Something it does before it goes after someone. A habit that returns true has taken over for now.
local habits: { (Zombie, string, number) -> boolean } = {}
function Zombies.add_habit(habit: (Zombie, string, number) -> boolean)
    table.insert(habits, habit)
end

local function follows_a_habit(z: Zombie, target: string, distance: number): boolean
    for _, habit in habits do
        if habit(z, target, distance) then
            return true
        end
    end
    return false
end

function Zombies.is_grabbing(z: Zombie): boolean
    return Grab.is_holding(z.ped)
end

-- Counts a victim the zombie beat to death with the game's own melee, between bites.
local function count_melee_kill(z: Zombie)
    local target = z.target
    if target == nil or is_zombie[target] or not Game.exists(target) or not Game.dead(target) then
        return
    end
    z.target = nil
    bites[target] = nil
    if Game.call("PED::GET_PED_SOURCE_OF_DEATH", "h->h", target) == z.ped then
        Zombies.credit(z, target)
    end
end

-- What kills this zombie now, if anything.
local function cause_of_death(z: Zombie): string?
    for _, rule in rules do
        local ok, cause = pcall(rule, z)
        if ok and type(cause) == "string" then
            return cause
        elseif not ok then
            Host.problem("a rule failed and was dropped: " .. tostring(cause))
            table.remove(rules, table.find(rules, rule))
            return nil
        end
    end
    return nil
end

local LOOKS_FAR = 200.0 -- metres

type Prey = { ped: string, x: number, y: number, z: number, hunters: number }
local THINK_AT_ONCE = 24 -- zombies in one frame. With more of them the others have their turn in the next frames
local waiting: { Zombie } = {} -- those that this round has yet to come to, the last one first
local round_prey: { Prey } = {}

-- Whether some still wait for their turn. Then Zombies.think goes on with them.
function Zombies.is_thinking(): boolean
    return #waiting > 0
end

-- One round of decisions for every zombie: die, evolve, chase or bite.
function Zombies.think(player: string)
    local px, py, pz = Game.position(player)
    if px == nil then
        return
    end
    if cfg.car_is_safe and Grab.is_held(player) and Ride.is_beside(player) then
        Grab.free(player)
    end
    if cfg.car_is_safe and Ride.was_pulled_out(player) and not Game.dead(player) and (Game.call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", player) or 0) == 0 then
        for _, z in Zombies.list do
            local x, y, height = Game.position(z.ped)
            if x ~= nil and Game.distance(x, y, height, px, py, pz) < PULLERS then
                Ride.put_back(player)
                break
            end
        end
    end
    local prey: { Prey } = {}
    local goes_on = #waiting > 0
    if goes_on then -- those of the frame before, where they are now
        for _, p in round_prey do
            if (p.ped == player or not is_zombie[p.ped]) and Game.exists(p.ped) and not Game.dead(p.ped) then
                local x, y, z = Game.position(p.ped)
                if x ~= nil then
                    p.x, p.y, p.z = x, y, z
                    table.insert(prey, p)
                end
            end
        end
    else
        waiting = table.clone(Zombies.list)
    end
    round_prey = prey
    for _, ped in if goes_on then {} else people do
        if not is_zombie[ped] and Game.exists(ped) and not Game.dead(ped) then
            local x, y, z = Game.position(ped)
            if x ~= nil then
                table.insert(prey, { ped = ped, x = x, y = y, z = z, hunters = 0 })
            end
        end
    end
    if not goes_on and not Game.dead(player) and not is_zombie[player] and not spares_you then
        table.insert(prey, { ped = player, x = px, y = py, z = pz, hunters = 0 })
    end

    for _ = 1, THINK_AT_ONCE do
        local z = table.remove(waiting)
        if z == nil then
            break
        end
        local i = table.find(Zombies.list, z)
        if i == nil then -- gone since the round began
            continue
        end
        if not Game.exists(z.ped) then
            drop(i)
            continue
        end
        if Game.dead(z.ped) then
            finish(i, "shot")
            continue
        end
        if z.remote and not z.loan then
            continue -- its own game does the thinking
        end
        count_melee_kill(z)
        if Game.now >= z.disarm_at then
            z.disarm_at = Game.now + DISARM_EVERY
            local held = Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", z.ped)
            if type(held) == "number" and held ~= 0 and held ~= WEAPON_UNARMED then
                if not told_armed then
                    told_armed = true
                    Host.log(string.format("one of them still held weapon 0x%08X, taking it away", held))
                end
                Game.disarm(z.ped)
            end
        end
        local x, y, zz = Game.position(z.ped)
        local lost = not z.remote and x ~= nil and Game.distance(x, y, zz, px, py, pz) > (cfg.lose_radius or LOSE_RADIUS) and not near_a_friend(x, y)
        local cause = if lost then (if z.boss or cfg.lose_radius ~= nil then "lost" else "air") elseif z.remote then nil else cause_of_death(z)
        if cause ~= nil then
            finish(i, cause)
            continue
        end
        if x == nil then
            continue
        end
        -- One at a time: ten at once made the game stand still for half a second.
        if not z.evolved and not z.remote and z.lies_until == nil and (evolve_next or (cfg.evolve_seconds > 0 and z.age >= cfg.evolve_seconds and Game.now >= next_evolves)) then
            evolve_next = false
            next_evolves = Game.now + EVOLVES_EVERY
            Zombies.evolve(z)
        end
        if Game.now < z.busy_until and not Game.dead(player) and Game.distance(x, y, zz, px, py, pz) < LETS_GO_AT then
            z.busy_until, z.still_until = 0.0, math.min(z.still_until, Game.now)
        end
        if Game.now < z.still_until or Grab.is_holding(z.ped) then
            continue
        end

        if z.flees then
            if Game.now - z.tasked_at > RETASK_EVERY then
                z.tasked_at = Game.now
                Game.call("TASK::TASK_FLEE_PED", "h,h,i32,u64->", z.ped, player, 0, 0)
            end
            continue
        end

        local best, best_distance = nil, if cfg.hunt_you or z.remote then math.huge elseif cfg.look_far then math.max(LOOKS_FAR, cfg.notice_range) else cfg.notice_range
        for _, p in prey do
            if z.remote and p.ped ~= player then
                continue
            end
            local you = z.remote or cfg.hunt_you and (p.ped == player or equals[p.ped] == true)
            local looked_after = guarded[p.ped] ~= nil and not equals[p.ped]
            local called = z.called_to == p.ped and Game.now < z.called_until
            if (you or called or p.hunters < (if looked_after then HUNTERS_PER_GUARDED else HUNTERS_PER_VICTIM)) and not is_zombie[p.ped] then
                local d = Game.distance(x, y, zz, p.x, p.y, p.z)
                -- Sticking with the current victim stops a zombie dithering between two people.
                local weighted = (if p.ped == z.target then d * 0.6 else d) * (if called then (if z.called_only then CALLED_ONLY else CALLED_FIRST) elseif you then YOU_FIRST elseif looked_after then GUARDED_FIRST else 1)
                if weighted < best_distance then
                    best, best_distance = p, weighted
                end
            end
        end
        if best ~= nil then
            best.hunters += 1
            local d = Game.distance(x, y, if z.size > 1 then best.z else zz, best.x, best.y, best.z)
            if follows_a_habit(z, best.ped, d) then
                continue
            end
            local settled = best.ped ~= player and Game.is_settled(best.ped)
            chase(z, best.ped, settled, d)
            if d <= FEARS[cfg.people_fear][1] and not Grab.is_held(best.ped) then
                if settled then
                    scare(z, best.ped)
                elseif cfg.grabs and best.ped ~= player then
                    panic(z, best.ped)
                end
            end
            if d <= (if settled then BITE_RANGE_SETTLED else BITE_RANGE) and Game.now >= z.bite_at and not Game.in_vehicle(best.ped) and not Game.dead(best.ped) then
                bite(z, best.ped, player)
            end
        elseif Game.now - z.tasked_at > RETASK_EVERY then
            z.target = nil
            z.tasked_at = Game.now
            Game.call("TASK::TASK_WANDER_STANDARD", "h,f32,i32->", z.ped, 10.0, 0)
        end
    end
end

-- Runs every frame, whether or not there is an outbreak.
function Zombies.tick(step: number)
    follow_gun()
    spawner:tick(step)
    drop_next()
    try_again()
    Grab.tick()
    for _, z in table.clone(Zombies.list) do
        if z.lies_until ~= nil then
            if Game.exists(z.ped) and not Game.dead(z.ped) then
                lie(z, z.lies_until)
            end
            continue
        elseif z.dressed_at ~= nil and Game.now >= z.dressed_at then
            z.dressed_at = nil
            if Game.exists(z.ped) then
                dress(z)
                has_turned(z)
            end
        end
        z.age += step
        z.breathed += step * z.air_use
        if Game.exists(z.ped) then
            if not z.staggers and not z.hidden and Game.now >= z.still_until then
                z.staggers = true
                local drunk = if z.runs then 0.2 elseif z.gruesome then (if z.evolved then 0 else 1) elseif z.evolved then 0.4 else 0.9
                Game.call("PED::_SET_PED_DRUNKNESS", "h,b,f32->", z.ped, drunk > 0, drunk)
            end
            local air_left = math.clamp(1.0 - z.breathed / Zombies.lifespan(z), 0.0, 1.0)
            local rate = SPEED_DYING + (SPEED_FRESH - SPEED_DYING) * air_left
            if Game.now < z.slow_until then
                rate *= REELING
            elseif Game.now < z.called_until then
                rate *= CALLED_SPEED
            end
            rate *= z.speed * cfg.speed_percent / 100 * (if z.evolved then EVOLVED_SPEED else 1)
            if z.gruesome then
                rate *= (if z.evolved or z.runs then cfg.runner_speed else cfg.shamble_speed) / 100
            end
            -- The game forgets this every frame.
            Game.call("PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", z.ped, rate)
        end
    end
end

local function redo_proofs()
    for _, z in Zombies.list do
        if Game.exists(z.ped) then
            set_proofs(z.ped, z.boss or z.lies_until ~= nil)
        end
    end
end
Shield.on_change(redo_proofs)

Zombies.add_rule(function(z)
    return if z.breathed >= Zombies.lifespan(z) then "air" else nil
end)

-- Parts that have nothing to do with zombies: the joined files are full, and this one has room.
local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}
function Zombies.part(name: string): any
    if made[name] == nil then
        made[name] = parts[name]()
        parts[name] = nil
    end
    return made[name]
end

parts["base/camp_host"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout with friends: what their games know about your camp, and what they may do in it. Holdout itself runs in the host's
-- game alone, so that tells how the camp stands, and a friend's game sends a wish when they want something: see base/camp_guest.
-- Whatever they wish for is looked at here before it is done. One thing at a time, as events:
--   host to friends  "camp off", "camp <road><in><stash><furnish><night> <numbers>|<boarded up doors>", "cgive <what>",
--                    "cdeco <count of changes> <n> <of> <model> <x> <y> <z> <heading> <up>"
--   a friend to host "cwant <what>", "cback <what>" (it was no use to them), "clist", "cput <piece> [<where it was>]", "ctake <x> <y> <z>"

local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")

Settings.switch({ tab = "Friends in Holdout", key = "holdout_friends_in", label = "Friends can go into your RV", help = "In a game together. They walk around in there, as you do.", default = true })
Settings.switch({ tab = "Friends in Holdout", key = "holdout_friends_stash", label = "Friends can use your stash", help = "They eat, take meds and fill their guns from it.", default = true })
Settings.switch({ tab = "Friends in Holdout", key = "holdout_friends_furnish", label = "Friends can furnish your base", help = "With your wood. They put things down, move them and take them away.", default = false })

local cfg = Settings.values
local EVERY, FORGOTTEN = 0.25, 1.5 -- seconds
local AGAIN = 0.15 -- seconds between two wishes of one friend
local HOME, ARM = 30.0, 9.0 -- metres: from the base, and from them to a piece
local SAME = 0.1 -- metres
local AT_ONCE = 3 -- pieces told in a frame
local GOODS = { eat = "food", meds = "meds", ammo = "ammo" }
local DID = { eat = "ate something", meds = "took meds", ammo = "filled their guns" }

local Camp = {}

local now: any = nil -- what Holdout gave us last
local seen_at, next_think = -math.huge, 0.0
local last = "" -- what was told
local count, pieces, changes = -1, nil :: any, 0
local wished: { [number]: number } = {}
local paid: { [number]: string } = {} -- by slot: the last thing they got, as it may be no use to them
local rested: { [number]: any } = {} -- by slot: the day they last had a rest
local to_tell: { { slot: number, text: string } } = {}

local function there(): boolean
    return now ~= nil and Game.now - seen_at < FORGOTTEN
end

-- Every frame of a base that stands. `o`: b, part, most, pay, gain, save.
function Camp.tick(o: any)
    now, seen_at = o, Game.now
end

local function facts(): string
    local b = now.b
    local s = b.stash
    local function yes(on: any): string
        return if on then "1" else "0"
    end
    local doors = {}
    for i = 1, math.min(#b.walls, 20) do
        table.insert(doors, string.format("%.1f,%.1f", b.walls[i].x, b.walls[i].y))
    end
    local furnish = cfg.holdout_friends_furnish and cfg.holdout_furnish ~= "Off"
    return string.format("camp %s%s%s%s%s%s %.2f %.2f %.2f %.4f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %d %d %d %d %d %d %d %.1f|%s",
        yes(b.rv), yes(b.road), yes(b.rv and cfg.holdout_friends_in and cfg.holdout_rv_in ~= "Off"), yes(cfg.holdout_friends_stash), yes(furnish), yes(now.part ~= "day"),
        b.vx or 0, b.vy or 0, b.vz or 0, b.vh or 0, b.yard or 0, b.yw or 0, b.yl or 0, b.sx, b.sy, b.sz, b.x, b.y, b.z,
        s.food, s.meds, s.ammo, s.wood, #b.deco, now.most, changes, b.ys or 0, table.concat(doors, ";"))
end

local function friend(slot: number): any
    for _, m in require("@/core/shared_city")("core/roles").others() do
        if m.slot == slot then
            return m
        end
    end
    return nil
end

local function find(x: number, y: number, z: number): number?
    for i, p in now.b.deco do
        if math.abs(p.x - x) < SAME and math.abs(p.y - y) < SAME and math.abs(p.z - z) < SAME then
            return i
        end
    end
    return nil
end

local function numbers(text: string): { number }
    local all = {}
    for word in string.gmatch(text, "%S+") do
        local n = tonumber(word)
        if n == nil or n ~= n or math.abs(n) > 100000 then
            return {}
        end
        table.insert(all, n)
    end
    return all
end

local function put(m: any, text: string): string?
    local b = now.b
    local model, rest = string.match(text, "^([%w_]+) (.+)$")
    local n = numbers(rest or "")
    local kind = if model ~= nil then require("@/core/joined_tricks")("base/furniture").kind(model) else nil
    if kind == nil or (#n ~= 5 and #n ~= 8) then
        return "That did not work"
    end
    local p = { model = model, x = n[1], y = n[2], z = n[3], heading = n[4], up = math.clamp(n[5], -3, 6) }
    local old = if #n == 8 then find(n[6], n[7], n[8]) else nil
    if #n == 8 and (old == nil or b.deco[old].model ~= model) then
        return "Somebody else has it"
    elseif old == nil and #b.deco >= now.most then
        return string.format("%d pieces is the most. Take something away first", now.most)
    elseif Game.distance(p.x, p.y, p.z, m.x, m.y, m.z) > ARM or Game.distance(p.x, p.y, 0, b.x, b.y, 0) > HOME then
        return "Too far away"
    end
    local why = require("@/core/joined_missions")("base/furnish_place").wrong(b, p, kind.wall == true, m.x, m.y, m.z)
    if why ~= nil then
        return why
    elseif old == nil and not now.pay("wood", 1) then
        return "No wood left. Bring some home"
    end
    if old ~= nil then
        table.remove(b.deco, old)
    end
    table.insert(b.deco, p)
    Host.log(string.format("holdout: slot %d put %s at %.1f %.1f %.1f, %d pieces", m.slot, model, p.x, p.y, p.z, #b.deco))
    return nil
end

local function want(m: any, what: string): string?
    local b = now.b
    if what == "rest" then
        if not (b.rv and cfg.holdout_friends_in) then
            return "The host keeps the RV shut"
        elseif now.part ~= "day" or #require("@/core/zombies").list > 0 then
            return "Not with them around"
        elseif rested[m.slot] == b.day then
            return "You had your rest today"
        end
        rested[m.slot] = b.day
    else
        local good = GOODS[what]
        if good == nil then
            return nil
        elseif not cfg.holdout_friends_stash then
            return "The host keeps the stash shut"
        elseif b.road then
            return "Not on the road"
        elseif not now.pay(good, 1) then
            return "No " .. good .. " left"
        end
        paid[m.slot] = what
        Events.fire("gain", m.name .. " " .. DID[what])
    end
    Coop.tell(m.slot, "cgive " .. what)
    now.save()
    return nil
end

Coop.on("event", function(slot: number, text: string)
    local what, rest = string.match(text, "^(c%l+) ?(.*)$")
    if what == nil or Coop.state ~= "hosting" or not there() then
        return
    end
    local b = now.b
    if what == "cback" then
        if paid[slot] == rest then
            paid[slot] = nil
            now.gain(GOODS[rest], 1)
        end
        return
    elseif what ~= "cwant" and what ~= "clist" and what ~= "cput" and what ~= "ctake" then
        return
    end
    local which = slot * 2 + (if what == "clist" then 1 else 0)
    if Game.now < (wished[which] or 0) then
        return
    end
    wished[which] = Game.now + AGAIN
    local m = friend(slot)
    if m == nil or Game.distance(m.x, m.y, 0, b.x, b.y, 0) > HOME then
        return
    end
    local says: string? = nil
    if what == "cwant" then
        says = want(m, rest)
    elseif what == "clist" then
        for i = #to_tell, 1, -1 do
            if to_tell[i].slot == slot then
                table.remove(to_tell, i)
            end
        end
        if #b.deco == 0 then
            table.insert(to_tell, { slot = slot, text = string.format("cdeco %d 0 0", changes) })
        end
        for i, p in b.deco do
            table.insert(to_tell, { slot = slot, text = string.format("cdeco %d %d %d %s %.3f %.3f %.3f %.4f %.2f", changes, i, #b.deco, p.model, p.x, p.y, p.z, p.heading, p.up) })
        end
    elseif not cfg.holdout_friends_furnish or cfg.holdout_furnish == "Off" then
        says = "The host does the furniture alone"
    elseif now.part ~= "day" or b.road then
        says = "Not now"
    else
        if what == "cput" then
            says = put(m, rest)
        else
            local n = numbers(rest)
            local i = if #n == 3 then find(n[1], n[2], n[3]) else nil
            if i == nil then
                says = "Somebody else has it"
            else
                table.remove(b.deco, i)
                now.gain("wood", 1)
            end
        end
        if says == nil then
            changes += 1
            now.save()
        end
    end
    if says ~= nil then
        require("@/core/shared_city")("core/roles").say(slot, says)
    end
end)
Coop.on("joined", function()
    last = "" -- everybody hears it once more
end)
Coop.on("left", function(slot: number)
    paid[slot], rested[slot] = nil, nil
end)

Events.on("tick", function()
    if Coop.state ~= "hosting" then
        last = ""
        table.clear(to_tell)
        return
    end
    for _ = 1, math.min(AT_ONCE, #to_tell) do
        local one = table.remove(to_tell, 1) :: any
        Coop.tell(one.slot, one.text)
    end
    if Game.now < next_think then
        return
    end
    next_think = Game.now + EVERY
    if not there() then
        now = nil
        table.clear(to_tell)
        if last ~= "" and last ~= "camp off" then
            last = "camp off"
            Coop.tell(nil, last)
        end
        return
    end
    if #now.b.deco ~= count or now.b.deco ~= pieces then -- the host put something down, or took it up
        count, pieces = #now.b.deco, now.b.deco
        changes += 1
    end
    local text = facts()
    if text ~= last then
        last = text
        Coop.tell(nil, text)
    end
end)

return Camp
end

parts["base/camp_guest"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Holdout at a friend's: you go in and out of the host's RV, use the stash and furnish the base, as far as the host lets you.
-- Your game has its own copy of the RV and hears how the camp stands; see base/camp_host for what goes to and fro.

local City = require("@/core/shared_city")("core/shared_city")
local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")

local AT_STASH, AT_DOOR, FLOOR = 2.6, 2.0, 3.0 -- metres
local HOME = 25.0
local RV_WITHIN = 3.0 -- metres from where the host has it
local LOOKS_EVERY, ASKS_EVERY = 0.15, 1.0 -- seconds
local GIVES = { eat = "food", meds = "medicine" }

local Guest = {}

local camp: any = nil -- how the host's stands
local copy: any = nil -- of the RV
local next_rv, next_look, next_ask = 0.0, 0.0, 0.0
local here: any = nil
local dark = 0.0
local coming: { any }, known = {}, -1 -- the furniture that is on its way, and up to which change we have it
local shown = false

-- All of these are only read once there is a camp.
local function Indoors(): any
    return require("@/core/joined_rare")("base/indoors")
end
local function Furnish(): any
    return require("@/core/shared_city")("base/furnish")
end
local function Yard(): any
    return require("@/core/joined_holdout")("base/yard")
end
local function Shop(): any
    return require("@/core/joined_screens")("ui/shop")
end
local function say(text: string)
    require("@/core/joined_base")("ui/notices").say(text)
end
local function hint(now: any)
    require("@/core/joined_base")("base/hints").set(now)
end

local function free_rv()
    if City.keeps ~= nil then
        City.keeps = nil
        if copy ~= nil then
            copy.glides = nil -- it is no longer held, whatever it was before
        end
    end
end

local function over()
    if camp == nil then
        return
    end
    camp, here, known = nil, nil, -1
    Indoors().clear()
    Furnish().clear()
    free_rv()
    copy = nil
    hint(nil)
    if shown then
        shown = false
        Shop().close()
    end
end

local function hear_camp(text: string)
    if text == "off" then
        over()
        return
    end
    local flags, rest, doors = string.match(text, "^([01]+) ([^|]+)|(.*)$")
    local n = {}
    for word in string.gmatch(rest or "", "%S+") do
        table.insert(n, tonumber(word) or 0)
    end
    if flags == nil or #flags ~= 6 or #n ~= 21 then
        return
    end
    local function on(i: number): boolean
        return string.sub(flags, i, i) == "1"
    end
    if camp == nil then
        camp = { theirs = true, deco = {}, stash = {} }
        Host.log("holdout: the host has a camp")
    end
    local c = camp
    c.rv, c.road, c.may_in, c.may_stash, c.may_furnish, c.night = on(1), on(2), on(3), on(4), on(5), on(6)
    c.vx, c.vy, c.vz, c.vh, c.yard, c.yw, c.yl = n[1], n[2], n[3], n[4], n[5], n[6], n[7]
    c.sx, c.sy, c.sz, c.x, c.y, c.z = n[8], n[9], n[10], n[11], n[12], n[13]
    c.stash.food, c.stash.meds, c.stash.ammo, c.stash.wood = n[14], n[15], n[16], n[17]
    c.many, c.most, c.changes, c.ys = n[18], n[19], n[20], n[21]
    c.walls = {}
    for x, y in string.gmatch(doors, "(%-?[%d%.]+),(%-?[%d%.]+)") do
        table.insert(c.walls, { x = tonumber(x), y = tonumber(y) })
    end
end

local function hear_piece(text: string)
    local change, i, of, rest = string.match(text, "^(%d+) (%d+) (%d+) ?(.*)$")
    if change == nil or camp == nil then
        return
    elseif tonumber(i) :: number <= 1 then
        coming = {}
    end
    local model, x, y, z, heading, up = string.match(rest :: string, "^(%S+) (%S+) (%S+) (%S+) (%S+) (%S+)$")
    if model ~= nil then
        table.insert(coming, { model = model, x = tonumber(x) or 0, y = tonumber(y) or 0, z = tonumber(z) or 0, heading = tonumber(heading) or 0, up = tonumber(up) or 0 })
    end
    if i == of then
        camp.deco, known = coming, tonumber(change) :: number
        coming = {}
    end
end

local function get(what: string)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) or Game.dead(player) then
        return
    end
    local Gear = require("@/core/joined")("core/gear")
    local ok, words = true, "Better"
    if what == "rest" then
        local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
        if type(most) == "number" then
            dark = 1.6
            Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", player, most, Game.NOBODY, false, false)
        end
    elseif what == "ammo" then
        ok, words = Gear.refill(player)
    elseif GIVES[what] ~= nil then
        ok, words = Gear.give({ does = GIVES[what] }, player)
        words = if ok then (if what == "eat" then "Not bad" else "Better") else words
    else
        return
    end
    if not ok then
        Coop.tell(0, "cback " .. what)
    end
    say(words)
end

Coop.on("event", function(slot: number, text: string)
    if slot ~= 0 or Coop.state ~= "guest" then
        return
    end
    local what, rest = string.match(text, "^(c%l+) ?(.*)$")
    if what == "camp" then
        hear_camp(rest)
    elseif what == "cdeco" then
        hear_piece(rest)
    elseif what == "cgive" then
        get(rest)
    end
end)
Coop.on("over", over)
Coop.on("ready", over)

-- The list ---------------------------------------------------------------------------------------------

local function open_list(items: { any }, title: string)
    shown = true
    Shop().open({
        title = title,
        items = items,
        price = function(item: any): string
            return if item.good ~= nil and camp ~= nil then string.format("1 %s, there are %d", item.good, camp.stash[item.good]) else item.price or ""
        end,
        buy = function(item: any): string
            return if camp ~= nil then item.run() else ""
        end,
    })
end

local function furnish_list()
    Coop.tell(0, "clist")
    next_ask = Game.now + ASKS_EVERY
    open_list(Furnish().items(camp), "Furnish the base")
end

local function open_stash()
    local items = {}
    local function add(name: string, good: string, what: string, help: string)
        table.insert(items, { group = "Stash", name = name, good = good, help = help, run = function()
            if camp.stash[good] < 1 then
                return "There is none left"
            end
            Coop.tell(0, "cwant " .. what)
            return ""
        end })
    end
    if camp.may_stash then
        add("Eat something", "food", "eat", "Some health back")
        add("Take meds", "meds", "meds", "Health back, most germs gone")
        add("Fill your guns", "ammo", "ammo", "All of them, to the top")
    end
    if camp.may_furnish then
        table.insert(items, { group = "Stash", name = "Furnish the base", price = string.format("%d of %d", camp.many, camp.most), help = "Sofas, lamps, tables, signs: 1 wood each, and you put them where you like", run = function()
            if camp.night then
                return "Not at night"
            end
            furnish_list()
            return ""
        end })
    end
    open_list(items, "The stash")
end

-- What the key does -----------------------------------------------------------------------------------

local function facing(x: number, y: number, tx: number, ty: number, reach: number, least: number, close: number?): boolean
    local dx, dy = tx - x, ty - y
    local away = math.sqrt(dx * dx + dy * dy)
    if away > reach then
        return false
    end
    local _, _, heading = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    heading = heading or 0
    return (-math.sin(heading) * dx + math.cos(heading) * dy) / math.max(away, 0.01) > (if close ~= nil and away < 1.2 then close elseif close == nil and away < 1 then 0.3 else least)
end

local function what_here(player: string, x: number, y: number, z: number): any
    local c = camp
    local stash = if c.may_stash or c.may_furnish then "Open the stash" else nil
    local I = Indoors()
    if I.is_in() then
        local what, at = I.look(player)
        if what == "leave" then
            return { kind = "out", key = true, spot = at, text = if Yard().active(c) then "Step out into the yard" else "Step outside" }
        elseif what == "stash" and stash ~= nil then
            return { kind = "stash", key = true, spot = at, text = stash }
        elseif what == "rest" and not c.night then
            local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
            local health = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
            if type(most) == "number" and type(health) == "number" and health < most * 0.98 then
                return { kind = "rest", key = true, spot = at, text = "Rest", more = "All your health back, once a day" }
            end
        end
        return nil
    elseif Game.in_vehicle(player) or c.road then
        return nil
    elseif stash ~= nil and math.abs(z - c.sz) < FLOOR and facing(x, y, c.sx, c.sy, AT_STASH, 0.6) then
        return { kind = "stash", key = true, spot = { x = c.sx, y = c.sy, z = c.sz }, text = stash }
    end
    local dx, dy, dz = I.door()
    if dx ~= nil then
        if Yard().active(c) then
            dx, dy = Yard().at(c, c.yw, 0.02)
        end
        if math.abs(z - dz) < 2 and facing(x, y, dx, dy, AT_DOOR, 0.5, 0.1) then
            return { kind = "in", key = true, spot = { x = dx, y = dy, z = dz }, text = "Go inside" }
        end
    end
    return nil
end

local function step_out(player: string)
    Indoors().leave("by the door", true)
    if Yard().active(camp) then
        local x, y = Yard().door(camp)
        local floor = require("@/core/joined_2")("core/spots").under(x, y, camp.z + 0.5)
        local z = if floor ~= nil and math.abs(floor + 1 - camp.z) < 1.5 then floor + 1 else camp.z
        Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", player, x, y, z, false, false, false, 0.0)
    end
end

-- The "Do it" key, before the host's game is asked what it does. True when it was for us.
function Guest.press(): boolean
    if camp == nil then
        return false
    elseif Furnish().on then
        Furnish().press()
        return true
    elseif here == nil then
        return Indoors().is_in()
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local kind = here.kind
    here, next_look = nil, 0
    if kind == "in" then
        if Indoors().enter(player) then
            dark = 0.9
        end
    elseif kind == "out" then
        dark = 0.9
        step_out(player)
    elseif kind == "rest" then
        Coop.tell(0, "cwant rest")
    else
        open_stash()
    end
    return true
end

-- Every frame -----------------------------------------------------------------------------------------

-- Our copy of the host's RV.
local function look_for_rv()
    if Game.now < next_rv then
        return
    end
    next_rv = Game.now + 0.5
    if copy ~= nil and City.copies[copy.id] == copy and copy.vehicle ~= nil and Game.exists(copy.vehicle) then
        return
    end
    free_rv()
    copy = nil
    for _, one in City.copies do
        if one.car and one.vehicle ~= nil and math.abs(one.x - camp.vx) < RV_WITHIN and math.abs(one.y - camp.vy) < RV_WITHIN and Indoors().is_one(one.vehicle) then
            copy = one
            return
        end
    end
end

-- A piece of furniture for the host: `p` is where it goes, `old` where it was. One of the two may be missing.
local function send(p: any, old: any)
    if p == nil then
        Coop.tell(0, string.format("ctake %.3f %.3f %.3f", old.x, old.y, old.z))
        return
    end
    local text = string.format("cput %s %.3f %.3f %.3f %.4f %.2f", p.model, p.x, p.y, p.z, p.heading, p.up)
    Coop.tell(0, if old ~= nil then text .. string.format(" %.3f %.3f %.3f", old.x, old.y, old.z) else text)
end

Events.on("tick", function(step: number)
    dark = math.max(0, dark - (step or 0))
    if camp == nil then
        return
    elseif Coop.state ~= "guest" then
        over()
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y, z
    if Game.exists(player) then
        x, y, z = Game.position(player)
    end
    if x == nil then
        return
    end
    local c, I, F = camp, Indoors(), Furnish()
    local down = require("@/core/joined_extras_2")("core/down").since ~= nil
    local home = Game.distance(x, y, 0, c.x, c.y, 0) <= HOME
    if home or I.is_in() then
        look_for_rv()
    end
    local was = I.is_in()
    I.tick(player, c.rv and not c.road and c.may_in and not down and copy ~= nil, x, y, if copy ~= nil then copy.vehicle else Game.NOBODY)
    if I.is_in() and copy ~= nil then
        City.keeps = copy.vehicle -- it stays as it is, with you in it
    elseif City.keeps ~= nil then
        free_rv()
    end
    if was and not I.is_in() then
        here = nil
    end
    c.send = send
    F.most = c.most
    F.tick(c, player, home and not c.road and c.may_furnish, home and not c.night and c.may_furnish and not down and not I.is_in() and not Game.in_vehicle(player) and not Game.dead(player))
    if F.on and known ~= c.changes and Game.now >= next_ask then
        next_ask = Game.now + ASKS_EVERY
        Coop.tell(0, "clist")
    end
    if Game.now >= next_look then
        next_look = Game.now + LOOKS_EVERY
        here = if home and not down and not Game.dead(player) then what_here(player, x, y, z) else nil
        if here ~= nil then
            local dx, dy = x - here.spot.x, y - here.spot.y
            local share = math.min(1, 0.25 / math.max(math.sqrt(dx * dx + dy * dy), 0.01))
            here.prompt = { text = here.text, x = here.spot.x + dx * share, y = here.spot.y + dy * share, z = here.spot.z }
        end
    end
    hint(if not Settings.values.holdout_hints then nil elseif F.on then F.says() else here)
end)
Events.on("unload", over)

if Host.screens ~= nil then
    local kit = Host.screens
    require("@/core/joined_base")("ui/stage").hud(function()
        if dark > 0 then
            kit.draw.rect(0, 0, kit.draw.width(), 1080, { 0, 0, 0, math.min(1, dark) })
        end
    end)
end

return Guest
end


parts["core/turned"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Nobody helped you up in time: you turn. The zombies leave you alone, and you go for your own team with your teeth, until the round
-- or the night is over, or your time is. They can knock you down for a while. The host decides whether it is played like that; without
-- it you wake up next to a friend, as core/down has it.
--
--   host to all  "turule <0 or 1> <seconds>"
--   to all       "turned <0, 1 or 2>"   0: human again, 2: knocked down
--   to one       "tbite"                from somebody who has turned, and "thurt <percent>" to them, see core/friendly
--   host to all  "turover"              the round or the night is over

local City = require("@/core/shared_city")("core/shared_city")
local Coop = require("@/core/joined_extras_2")("core/coop")
local Down = require("@/core/joined_extras_2")("core/down")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Host = require("@/host")
local Infection = require("@/core/joined_rare")("core/infection")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Stage = require("@/core/joined_base")("ui/stage")
local StandIn = require("@/core/joined_quests")("core/stand_in")
local UseKey = require("@/core/joined_2")("core/use_key")
local YourSkin = require("@/core/joined_tricks")("core/your_skin")

local REACH, BITE, AGAIN = 2.3, 25, 2.5 -- metres, percent of their health, seconds
local LIFE, LIES, FALLS_EVERY = 100, 8.0, 1.5 -- percent, seconds, seconds
local SILENT = 5.0
local BARE = 0xA2719263
local NO_HANDS = { "ATTACK", "ATTACK2", "AIM", "MELEE_ATTACK", "MELEE_ATTACK_LIGHT", "MELEE_ATTACK_HEAVY", "SELECT_WEAPON", "ENTER", "VEH_ENTER" }

local Turned = { on = true, time = 90.0 } -- the host's say
Turned.since = nil :: number? -- you
Turned.others = {} :: { [number]: number } -- by slot: 1, or 2 while they lie there
local own = { on = true, time = 90.0 }
local asked = false
local who: string? = nil -- your body
local life, lies_until, next_bite, next_fall, next_puff = LIFE, 0.0, 0.0, 0.0, 0.0
local prey: any = nil

local function game_on(): boolean
    return City.runs() or Outbreak.phase ~= "off" and not (Outbreak.mode :: any).apart -- far off nobody is there to hunt
end
-- Whether it is played like that now.
function Turned.may(): boolean
    return Turned.on and Down.on and not Down.horde and not StandIn.calm and game_on() and not (Zombies.on_quest ~= nil and Zombies.on_quest())
end

local function humans(): number
    local n = 0
    for slot, body in StandIn.list do
        if Turned.others[slot] == nil and body.flags % 2 == 0 and Game.now - body.heard_at < SILENT then
            n += 1
        end
    end
    return n
end

local function tell(slot: number?)
    if Turned.since ~= nil then
        Coop.tell(slot, if lies_until > Game.now then "turned 2" else "turned 1")
    end
end

-- From core/down, once nobody has come. True: it is done, and you don't wake up next to a friend.
function Turned.begin(player: string): boolean
    if Turned.since ~= nil or Down.calm or not Turned.may() or humans() == 0 then
        return false
    end
    Down.up(player, "nobody came, so you turn")
    Host.step("step: you turn, and hunt your team")
    Turned.since, who, life, lies_until, next_bite = Game.now, player, LIFE, 0.0, Game.now + AGAIN
    Down.calm, Down.turned, Infection.rests = true, true, true
    Grab.spares = player
    YourSkin.guest = { ped = player }
    Zombies.spare_you(player, true)
    tell(nil)
    Sounds.at("growl_man", player)
    Notices.warn("Nobody came. You have turned, so get your team! Go up to them and press " .. UseKey.name())
    return true
end

function Turned.stop(why: string, beside: boolean?)
    if Turned.since == nil then
        return
    end
    Host.log(string.format("coop: you are human again after %.0f s, %s", Game.now - Turned.since, why))
    local player = who
    Turned.since, who, prey, lies_until = nil, nil, nil, 0.0
    Down.calm, Down.turned, Infection.rests = false, false, false
    Grab.spares = nil
    YourSkin.guest = nil
    local there = player ~= nil and Game.exists(player)
    Zombies.spare_you(if there then player else nil, false)
    Coop.tell(nil, "turned 0")
    if there and not Game.dead(player :: string) then
        Infection.ease(50, 3)
        if beside and humans() > 0 then
            StandIn.go_to(true)
        end
        Notices.say("You are human again. Your team has you back")
    end
end

function Turned.hit(_: number, percent: number)
    local player = who
    if Turned.since == nil or player == nil or lies_until > Game.now then
        return
    end
    life -= math.clamp(percent, 0, LIFE)
    if life <= 0 then
        life, lies_until, next_fall = LIFE, Game.now + LIES, 0.0
        Host.log("coop: turned, and knocked down")
        Notices.say("They knocked you down. You get up again in a moment")
        tell(nil)
    end
end

Down.turn = Turned.begin
Down.turned_hit = Turned.hit
Down.or_else = function(): string
    return if Turned.may() and humans() > 0 then ", or you turn" else ""
end

local function look_for_prey(player: string)
    prey = nil
    local x, y, z = Game.position(player)
    local near = REACH
    for slot, body in StandIn.list do
        if x ~= nil and body.ped ~= nil and body.flags == 0 and Turned.others[slot] == nil and Game.exists(body.ped) then
            local bx, by, bz = Game.position(body.ped)
            local away = if bx ~= nil then Game.distance(x, y, z, bx, by, bz) else math.huge
            if away < near then
                prey, near = body, away
            end
        end
    end
end

local function hunt(player: string)
    if Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", player) ~= BARE then
        Game.call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", player, BARE, true, 0, false, false, 0)
    end
    for _, action in NO_HANDS do
        Game.call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, Host.hash("INPUT_" .. action), true)
    end
    if lies_until > 0 then
        if Game.now < lies_until then
            prey = nil
            if Game.now >= next_fall then
                next_fall = Game.now + FALLS_EVERY
                Game.knock_over(player, 2500)
            end
            return
        end
        lies_until = 0.0
        tell(nil)
    end
    look_for_prey(player)
    if prey ~= nil and Game.now >= next_bite and UseKey.pressed() then
        next_bite = Game.now + AGAIN
        Sounds.at("bite", player)
        Coop.tell(prey.slot, "tbite")
        Host.step("step: you bite slot " .. prey.slot)
    end
end

local function bitten_by(slot: number)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Turned.others[slot] == nil or Turned.since ~= nil or Down.since ~= nil or not Game.exists(player) or Game.dead(player) then
        return
    end
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    if type(most) ~= "number" or most <= 0 then
        return
    end
    local body = StandIn.list[slot]
    local harm = most * BITE / 100
    if Zombies.spare ~= nil then
        harm = Zombies.spare(player, harm) -- you go down instead of dying
    end
    Sounds.at("bite", player)
    Notices.say((if body ~= nil then body.name else "A friend") .. " bites you! Shoot them, and they fall")
    if harm >= 1 then
        Game.damage(player, harm, if body ~= nil and body.ped ~= nil and Game.exists(body.ped) then body.ped else Game.NOBODY)
    end
end

-- Keeps what the others need to know on their bodies here, which come and go.
local function mark_them()
    local some = false
    for slot, body in StandIn.list do
        local how = Turned.others[slot]
        body.turned, body.floored = how ~= nil, how == 2
        some = some or how ~= nil
    end
    Down.some_turned = some
end

local function tell_rule(slot: number?)
    if Coop.state == "hosting" then
        Coop.tell(slot, string.format("turule %d %d", if Turned.on then 1 else 0, Turned.time))
    end
end

Coop.on("event", function(slot: number, text: string)
    local what, rest = string.match(text, "^(%l+) ?(.*)$")
    if what == "turned" then
        local n = tonumber(rest)
        local was = Turned.others[slot]
        Turned.others[slot] = if n == 1 or n == 2 then n else nil
        mark_them()
        local body = StandIn.list[slot]
        if body ~= nil and n == 1 and was == nil then
            Notices.warn(body.name .. " has turned! Shoot them to keep them off you")
        elseif body ~= nil and n == 0 and was ~= nil then
            Notices.say(body.name .. " is human again")
        end
    elseif what == "tbite" then
        bitten_by(slot)
    elseif slot == 0 and Coop.state == "guest" then
        if what == "turule" then
            local on, seconds = string.match(rest, "^([01]) (%d+)$")
            if on ~= nil then
                Turned.on, Turned.time = on == "1", math.clamp(tonumber(seconds) :: number, 10, 900)
            end
        elseif what == "turover" then
            Turned.stop("the round is over", true)
        end
    end
end)
Coop.on("bodies", function(options: any)
    if type(options.turn) == "boolean" and type(options.turn_for) == "number" then
        local new = own.on ~= options.turn or own.time ~= options.turn_for
        own.on, own.time = options.turn, options.turn_for
        if Coop.state ~= "guest" then
            Turned.on, Turned.time = own.on, own.time
            if new or not asked then
                tell_rule(nil)
            end
        end
        asked = true
    end
end)
Coop.on("ready", function()
    table.clear(Turned.others)
    Turned.on, Turned.time = own.on, own.time
end)
Coop.on("joined", function(slot: number)
    Turned.others[slot] = nil
    tell_rule(slot)
    tell(slot)
end)
Coop.on("left", function(slot: number)
    Turned.others[slot] = nil
end)
Coop.on("over", function()
    Turned.stop("co-op is over")
    table.clear(Turned.others)
    Turned.on, Turned.time = own.on, own.time
    Down.some_turned = false
end)

local function round_over()
    if Coop.state == "hosting" then
        Coop.tell(nil, "turover")
        Turned.stop("the round is over", true)
    end
end
Events.on("round", round_over)
Events.on("morning", round_over)
Events.on("started", function() -- still down from before: a new game begins on your feet, not with you turned at once
    if Down.since ~= nil then
        Down.up(Game.call("PLAYER::PLAYER_PED_ID", "->h"), "a new game begins")
    end
end)
Events.on("unload", function()
    Turned.stop("switched off")
end)

Events.on("tick", function()
    if not Coop.is_on() then
        return
    end
    mark_them()
    if Down.some_turned or Turned.since ~= nil then
        if Game.now >= next_puff then -- what gives them away, also in a game without the dead skin
            next_puff = Game.now + 0.3
            local peds = { if Turned.since ~= nil then who else nil }
            for _, body in StandIn.list do
                if body.turned and body.ped ~= nil and Game.exists(body.ped) then
                    table.insert(peds, body.ped)
                end
            end
            for _, ped in peds do
                local x, y, z = Game.position(ped :: string)
                if x ~= nil then
                    Puffs.add({ x = x, y = y, z = z + 0.7, vz = 0.3, life = 1.4, size = 0.45, thick = 0.6, color = Look.BREATH_DEEP })
                end
            end
        end
    end
    if Turned.since == nil then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) or player ~= who or Game.dead(player) then
        Turned.stop("you died")
    elseif not game_on() or not Turned.on then
        Turned.stop("the game is over")
    elseif Game.now - Turned.since >= Turned.time then
        Turned.stop("your time was over", true)
    elseif next(StandIn.list) == nil then
        Turned.stop("nobody else is here any more")
    else
        hunt(player)
    end
end)

if Host.screens ~= nil then
    local kit = Host.screens
    Stage.hud(function()
        if Turned.since == nil or kit.busy() then
            return
        end
        local mid = kit.draw.width() / 2
        kit.draw.text(string.format("YOU HAVE TURNED. GET YOUR TEAM: %d", math.max(0, math.ceil(Turned.time - (Game.now - (Turned.since :: number))))), mid, 800, { size = 26, face = "heavy", color = Look.RED, align = "center" })
        if prey ~= nil and Game.now >= next_bite then
            kit.draw.text(UseKey.name() .. "  BITE " .. string.upper(prey.name), mid, 752, { size = 30, face = "heavy", color = Look.YELLOW, align = "center" })
        end
    end)
end

return Turned
end

parts["core/door"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What the co-op mod needs to ask you, and the controller's buttons for marks and shouts. Somebody knocks at your game: a line on the
-- screen says who, and a key lets them in. Saying no is on the Co-op page. And a list to pick from, for what has to be read first.

local Calls = require("@/core/shared_city")("core/calls")
local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Stage = require("@/core/joined_base")("ui/stage")
local UseKey = require("@/core/joined_2")("core/use_key")

local LET = "LB and D-pad up"
local PADS: { [string]: string } = { ["LB and D-pad right"] = "DPAD_RIGHT", ["LB and D-pad up"] = "DPAD_UP", ["LB and D-pad left"] = "DPAD_LEFT", ["LB and X"] = "X", ["LB and Y"] = "Y" }

local Door = { key = "PAGEUP", ping_pad = "LB and D-pad right", shout_pad = "LB and D-pad up" }
Door.name = "" -- who waits. "": nobody
Door.more = 0 -- and so many behind them

Coop.on("door", function(name: any, more: any)
    local new = if type(name) == "string" then name else ""
    if new ~= "" and new ~= Door.name then
        Notices.answer()
        Notices.say(new .. " wants to join your game")
    end
    Door.name, Door.more = new, tonumber(more) or 0
end)
Coop.on("over", function()
    Door.name = ""
end)
Coop.on("bodies", function(options: any)
    for _, what in { "ping_pad", "shout_pad" } do
        if type(options[what]) == "string" then
            (Door :: any)[what] = options[what]
        end
    end
    if type(options.let_key) == "string" then
        Door.key = options.let_key
    end
end)

-- Something to read before it goes on: "ask" with what it is about, and its words. The answer goes back as "answer".
Coop.on("ask", function(about: any, words: any)
    if type(words) ~= "table" then
        return
    end
    local function answer(yes: boolean)
        Coop.ask("answer", about, yes)
    end
    if Host.screens == nil then
        Notices.warn(tostring(words.help))
        answer(true)
        return
    end
    Shop.open({
        title = tostring(words.title),
        items = { { name = tostring(words.yes), help = tostring(words.help), yes = true }, { name = tostring(words.no), help = tostring(words.help), yes = false } },
        fresh = true,
        price = function(): string
            return ""
        end,
        buy = function(item: any): string
            Shop.close()
            answer(item.yes)
            return ""
        end,
    })
end)

local function chord(name: string): boolean
    local button = PADS[name]
    return button ~= nil and Host.button_held("LB") and Host.button_pressed(button)
end

Events.on("tick", function()
    if Host.screens ~= nil and Host.screens.busy() or Host.phone_has_keys then
        return
    end
    if Host.button_held("LB") and Host.button_held("DPAD_UP") then
        Game.call("PAD::_DEBOUNCE_CONTROL_ACTION", "i32,u32->", 0, Host.hash("INPUT_PHONE")) -- or that one alone takes out the phone
    end
    if Door.name ~= "" and (Host.key_pressed(Door.key) and Settings.values.start_key ~= Door.key or chord(LET)) then
        Host.log("door: you let them in")
        Coop.ask("press", "coop_let_1")
        Door.name = ""
        return
    end
    if not Coop.is_on() then
        return
    end
    if Calls.pings and chord(Door.ping_pad) then
        Calls.ping()
    end
    if Calls.shouts and chord(Door.shout_pad) then
        Calls.pick(string.gsub(Door.shout_pad, "LB and ", "LB + ") :: string)
    end
end)

if Host.screens ~= nil then
    local kit = Host.screens
    Stage.hud(function()
        if Door.name == "" or kit.busy() then
            return
        end
        local key = if UseKey.on_pad() then LET elseif Settings.values.start_key == Door.key then nil else Door.key
        local first = Door.name .. " wants to join" .. if Door.more > 0 then string.format(", and %d more", Door.more) else ""
        local second = (if key ~= nil then (if key == "PAGEUP" then "PAGE UP" else key) .. " lets them in. " else "") .. "More: " .. tostring(Settings.values.panel_key) .. ", Play, Co-op"
        local wide = math.max(kit.draw.measure(first, 30, "heavy"), kit.draw.measure(second, 20, "bold")) + 48
        local x = kit.draw.width() / 2 - wide / 2
        kit.draw.rect(x, 96, wide, 92, Look.INK)
        kit.draw.rect(x + 5, 101, wide - 10, 82, Look.CREAM)
        kit.draw.text(first, x + wide / 2, 108, { size = 30, face = "heavy", color = Look.INK, align = "center" })
        kit.draw.text(second, x + wide / 2, 150, { size = 20, face = "bold", color = Look.INK, align = "center" })
    end)
end

return Door
end

return Zombies
