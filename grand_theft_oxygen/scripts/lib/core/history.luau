-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Our own lines from vise.log, kept for the last few times the game was played. VISE empties vise.log at every
-- start of the game, so after a crash and a restart it no longer says what happened. "Collect the logs" in the
-- download makes a text file of them.

local Host = require("@/host")

local KEY = "history"
local SESSIONS = 5
local FIRST, LAST = 1500, 3500 -- characters of one session that are kept: from its start, and from its end
local WAIT = 2.0 -- seconds after a new line, so that a burst of them is saved in one go
local REST = 10.0 -- seconds between saves
local REST_IN_TROUBLE = 1.0 -- the same after something went wrong, in case the game crashes next

local History = {}

local before: { string } = {}
local first, last = "", ""
local cut = false -- something between the two was left out
local dirty_for: number? = nil
local since_save = REST
local trouble = false

local function add(text: string, problem: boolean)
    trouble = trouble or problem
    local line = string.sub(Host.stamp(), -8) .. " " .. (string.gsub(text, "[%c]", " ")) .. "\n"
    if not cut and #first + #line <= FIRST and last == "" then
        first ..= line
    else
        last ..= line
        if #last > LAST then
            cut = true
            local from = string.find(last, "\n", #last - LAST, true) or 0
            last = string.sub(last, from + 1)
        end
    end
    dirty_for = dirty_for or 0
end

function History.save()
    local sessions = table.clone(before)
    table.insert(sessions, first .. (if cut then "(left out)\n" else "") .. last)
    local fine, saved = pcall(Host.save, KEY, sessions)
    if (not fine or not saved) and #before > 0 then
        table.remove(before, 1) -- too much in all, so the oldest goes; the next save tries again
    else
        dirty_for = nil
    end
    since_save = 0
    trouble = false
end

-- Every frame, with the seconds since the last one.
function History.tick(dt: number)
    since_save += dt
    if dirty_for ~= nil then
        dirty_for += dt
        if (dirty_for >= WAIT and since_save >= REST) or (trouble and since_save >= REST_IN_TROUBLE) then
            History.save()
        end
    end
end

local kept = Host.load(KEY)
if type(kept) == "table" then
    for i = math.max(1, #kept - SESSIONS + 2), #kept do
        if type(kept[i]) == "string" then
            table.insert(before, kept[i])
        end
    end
end
first = string.format("%s, version %d, VISE %s\n", Host.stamp(), require("@/version").number, Host.vise_version())
Host.logged = add

return History
