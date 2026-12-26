-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: somebody you have unlocked comes along when a mode starts. They ride with you, spray clean air at
-- zombies that get close, and go down when bitten too often. Lose them and they are back the next time.

local Companion = require("@/core/joined")("core/companion")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/settings")
local Unlocks = require("@/core/joined_2")("core/unlocks")

local NOBODY = "Nobody"

Settings.choice({ tab = "Unlocks", key = "friend", label = "Who comes along", help = "From the next start. Not in Escort or when you are the zombie.", default = NOBODY, options = { NOBODY } })
Settings.number({ tab = "Unlocks", key = "friend_bites", label = "Bites they survive", help = "Then they go down, and you have 45 seconds to help them up.", default = 6, min = 1, max = 20, step = 1, presets = { 2, 4, 6, 10 } })

local DOWN_FOR = 45

local by_name: { [string]: Unlocks.Unlock } = {}
local along = false

Unlocks.each(function(unlock, open)
    if unlock.friend ~= nil then
        by_name[unlock.name] = unlock
        Settings.allow("friend", unlock.name, open)
    end
end)

Events.on("started", function()
    local unlock = by_name[Settings.values.friend]
    local mode = Outbreak.mode :: any
    if unlock == nil or mode.alone or table.find(unlock.not_in or {}, mode.name) ~= nil then
        return
    end
    local x, y, z = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if x == nil then
        return
    end
    along = true
    local friend = unlock.friend
    Companion.open({ name = friend.name, stand_ins = friend.stand_ins, says = friend.says, bites = Settings.values.friend_bites, down_for = DOWN_FOR, talks = true }, x, y, z)
    Companion.follow()
end)

local function leave()
    if along then
        along = false
        Companion.close()
    end
end

Events.on("companion_gone", function()
    if along then
        Notices.say(Settings.values.friend .. " has had enough. Back next time")
        leave()
    end
end)
Events.on("companion_down", function()
    if along then
        Notices.say(string.format("%s is down. Stand next to them within %d seconds", Settings.values.friend, DOWN_FOR))
    end
end)
Events.on("ended", leave)
Events.on("unload", leave)

return true
