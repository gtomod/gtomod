-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: a message, once per game, and a line in the log when bites do not take any health from you, because of god mode in a trainer, say. How
-- hard a mode felt then says nothing about its difficulty.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Settings = require("@/core/settings")

local LOOK_AFTER = 0.3 -- seconds: long enough for the bite to count, too short to heal
local SURE_AFTER = 4 -- bites without any harm

local MOST = 0.8 -- of all bites

local before: number? = nil
local look_at = 0.0
local bites, harmless = 0, 0
local said = false
local shown = false -- since the game started

Settings.switch({ tab = "Display", key = "god_notice", label = "Say when god mode is on", help = "Once per game, when bites take no health from you.", default = true })

local function health(player: string): number
    return Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player) or 0
end

Events.on("started", function()
    before, bites, harmless, said = nil, 0, 0, false
end)

Events.on("bites_you", function(_, player)
    if before == nil and Game.exists(player) then
        before = health(player)
        look_at = Game.now + LOOK_AFTER
    end
end)

Events.on("tick", function()
    if before == nil or Game.now < look_at then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) then
        bites += 1
        if health(player) >= before then
            harmless += 1
        end
    end
    before = nil
    if harmless >= SURE_AFTER and harmless >= bites * MOST and not said then
        said = true
        Host.log(string.format("%d bites took no health from the player: god mode, or armor", harmless))
        if Settings.values.god_notice and not shown then
            shown = true
            Notices.say("Zombies can't hurt you. Is god mode on?")
        end
    end
end)

Events.on("ended", function()
    if bites > 0 then
        Host.log(string.format("the player was bitten %d times, %d of them without losing health", bites, harmless))
    end
end)

return true
