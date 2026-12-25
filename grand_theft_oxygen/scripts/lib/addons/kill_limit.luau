-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: a zombie also dies once it has killed enough people.

local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

Settings.switch({ tab = "Victims", key = "limit_on", label = "Kill limit", help = "Off: only the air kills them.", default = true })
Settings.number({ tab = "Victims", key = "kill_limit", label = "Kill limit size", help = "A zombie dies after this many kills.", unit = " kills", default = 10, min = 1, max = 50, step = 1, presets = { 3, 5, 10, 15, 20 } })

local cfg = Rules.values

Zombies.add_rule(function(z)
    return if cfg.limit_on and not z.boss and z.kills >= cfg.kill_limit then "limit" else nil
end)

return true
