-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Knows what in unlocks.luau has been earned. The add-ons that hand things out register for them with
-- Unlocks.each, and their choices in the panel only offer what is there.

local Host = require("@/host")
local Settings = require("@/core/settings")

export type Unlock = {
    name: string,
    how: string,
    goal: string,
    least: number?,
    wears: { [string]: { any } }?,
    friend: any?,
    not_in: { string }?,
    kind: any?,
}

local Unlocks = {}

Unlocks.list = {} :: { Unlock }

local ok, listed = pcall(require, "@/unlocks")
if not ok or type(listed) ~= "table" then
    Host.problem("unlocks.luau is missing or broken, so there is nothing to unlock: " .. tostring(listed))
    listed = {}
end
local seen: { [string]: boolean } = {}
for i, entry in ipairs(listed :: any) do
    if type(entry) ~= "table" or type(entry.name) ~= "string" or type(entry.goal) ~= "string" or seen[entry.name] then
        Host.log(string.format("skipped line %d in unlocks.luau: it needs a goal and a name of its own", i))
        continue
    end
    seen[entry.name] = true
    table.insert(Unlocks.list, entry)
end

Settings.switch({ tab = "Unlocks", key = "all_unlocked", label = "Unlock everything", help = "For trying things out. What you have earned stays yours when you switch it off.", default = false })

-- How far along you are, and how far it is. For something that is done or not, that is 0 or 1 of 1.
function Unlocks.progress(unlock: Unlock): (number, number)
    local saved = Host.load(unlock.goal)
    if unlock.least == nil then
        return if saved == true then 1 else 0, 1
    end
    return if type(saved) == "number" then math.min(saved, unlock.least) else 0, unlock.least
end

function Unlocks.earned(unlock: Unlock): boolean
    local have, need = Unlocks.progress(unlock)
    return have >= need
end

function Unlocks.open(unlock: Unlock): boolean
    return Settings.values.all_unlocked or Unlocks.earned(unlock)
end

local watchers: { (Unlock, boolean) -> () } = {}

-- Calls this for every unlock now, and again whenever that may have changed, with whether it is open.
function Unlocks.each(fn: (Unlock, boolean) -> ())
    table.insert(watchers, fn)
    for _, unlock in Unlocks.list do
        fn(unlock, Unlocks.open(unlock))
    end
end

function Unlocks.refresh()
    for _, fn in watchers do
        for _, unlock in Unlocks.list do
            fn(unlock, Unlocks.open(unlock))
        end
    end
end
Settings.on_change("all_unlocked", Unlocks.refresh)

return Unlocks
