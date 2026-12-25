-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What the scorecards count for every mode: your kills, the people you save, the time, and best scores.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Hits = require("@/core/hits")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Presets = require("@/core/presets")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local Score = {}

Score.kills = 0
Score.melee = 0
Score.headshots = 0
Score.easy = false -- something is on that makes it easier, so nothing counts for good
Score.practice = false -- a test run, so nothing counts for good either
Score.last = 0 -- the score the mode came up with at the end
Score.extra = 0 -- points for special ones, which count in every mode
Score.saved = 0 -- people who got away because of you
Score.freed = 0 -- those of them that a zombie had hold of, which is what counts for points

local CLOSE_CALL = 12.0 -- metres between a zombie and whoever it is after, for its death to save them

Settings.switch({ tab = "Victims", key = "chased_saved", label = "Chased ones count as saved", help = "Kill a zombie that is close behind somebody. Points are only for those it had hold of.", default = true })

local began = 0.0
local level, level_changes = "", 0 -- the preset it began with
local rescued: { [string]: boolean } = {}

Events.on("starting", function()
    Score.kills, Score.melee, Score.headshots, Score.saved = 0, 0, 0, 0
    Score.easy, Score.last, Score.extra, Score.freed = false, 0, 0, 0
    began = Game.now
    level, level_changes = Presets.score_key(), Presets.changes
    table.clear(rescued)
end)

function Score.seconds(): number
    return math.floor(Game.now - began)
end

-- The same as "2:05".
function Score.time(): string
    local seconds = Score.seconds()
    return string.format("%d:%02d", seconds // 60, seconds % 60)
end

-- The preset this counts for. Changing something on the way makes it Custom.
function Score.level(): string
    return if Presets.changes == level_changes then level else "Custom"
end

local function number(key: string): number?
    local saved = Host.load(key)
    return if type(saved) == "number" then saved else nil
end

-- Compares a result with the best one on this preset, and saves it when it is better. Returns the best so far and
-- whether this one beat it. The best of all presets is kept under the key itself, for unlocks.luau.
function Score.best(key: string, value: number): (number, boolean)
    local own = key .. "@" .. Score.level()
    if number(key .. "@Mid") == nil and number(key) ~= nil then
        Host.save(key .. "@Mid", number(key)) -- from before there were presets
    end
    local before = number(own) or 0
    Score.last = value
    if value > before and not Score.easy and not Score.practice then
        Host.save(own, value)
        if value > (number(key) or 0) then
            Host.save(key, value)
        end
        return value, true
    end
    return before, false
end

-- A mode was won, or as good as that. The two hard presets have something to unlock.
function Score.beat_it()
    if Score.easy or Score.practice then
        return
    end
    local on = Score.level()
    if on == "Hardcore" or on == "Have Fun Dyin" then
        Host.save("beat_hardcore", true)
    end
    if on == "Have Fun Dyin" then
        Host.save("beat_have_fun_dyin", true)
    end
end

-- Remembers for good that something was done, such as "won_hunt". unlocks.luau goes by these.
function Score.did(key: string)
    if not Score.easy and not Score.practice then
        Host.save(key, true)
        if string.find(key, "won_", 1, true) ~= nil then
            Score.beat_it()
        end
    end
end

local function save(ped: string): boolean
    if rescued[ped] or Zombies.is_zombie(ped) then
        return false
    end
    rescued[ped] = true
    Score.saved += 1
    return true
end

-- Somebody it was about to catch.
local function save_chased(z)
    local target = z.target
    if not Settings.values.chased_saved or target == nil or table.find(Zombies.people(), target) == nil or not Game.exists(target) or Game.dead(target) then
        return
    end
    local x, y, height = Game.position(z.ped)
    local tx, ty, tz = Game.position(target)
    if x ~= nil and tx ~= nil and Game.distance(x, y, height, tx, ty, tz) <= CLOSE_CALL then
        save(target)
    end
end

Events.on("died", function(z, cause)
    if cause ~= "shot" then
        return
    end
    local kill = Hits.kill(z, Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if kill ~= nil then
        Score.kills += 1
        Score.melee += if kill.melee then 1 else 0
        Score.headshots += if kill.headshot then 1 else 0
        save_chased(z)
        Events.fire("killed", z, kill)
        if z.worth > 0 then
            Score.extra += z.worth
            Notices.say(string.format("Jackpot! %d points", z.worth))
        end
    end
end)
Events.on("result", function(result)
    result.level = Score.level()
end)
local freed: { [string]: boolean } = {}
Events.on("starting", function()
    table.clear(freed)
end)
Events.on("saved", function(ped)
    save(ped)
    if not freed[ped] and not Zombies.is_zombie(ped) then
        freed[ped] = true
        Score.freed += 1
    end
end)

return Score
