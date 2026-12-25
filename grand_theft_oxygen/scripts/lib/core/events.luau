-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What add-ons can listen for. docs/ADDONS.md lists the events.

local Host = require("@/host")

local Events = {}

local handlers: { [string]: { (...any) -> () } } = {}
local from: { [any]: string } = {} -- the file and line each one is in
local strikes: { [any]: number } = {}

local running: { name: string, fn: any }? = nil

function Events.on(name: string, fn: (...any) -> ())
    local list = handlers[name] or {}
    handlers[name] = list
    table.insert(list, fn)
    -- VISE has no `debug`, but an error made to look like the caller's starts with its file and line.
    local _, where = pcall(error, "", 3)
    from[fn] = string.match(tostring(where), "lib/(.-%.luau:%d+)") or tostring(where)
end

local function drop(name: string, fn: any)
    local list = handlers[name]
    local at = table.find(list, fn)
    if at ~= nil then
        table.remove(list, at)
    end
end

-- A handler that fails is logged and dropped, so one broken add-on cannot stop the mod.
function Events.fire(name: string, ...: any)
    local list = handlers[name]
    if list == nil then
        return
    end
    for _, fn in table.clone(list) do
        local outer = running
        running = { name = name, fn = fn }
        local ok, problem = pcall(fn, ...)
        if not ok then
            -- When it took too many steps, the next line already fails as well, and `running` still says who it was.
            Host.problem(string.format("%s failed on '%s' and was dropped: %s", from[fn] or "an add-on", name, tostring(problem)))
            drop(name, fn)
        end
        running = outer
    end
end

-- After VISE has stopped the mod in the middle of a frame: says which add-on was at it. The second time that is
-- the same one, it is dropped.
function Events.stopped()
    if running == nil then
        return
    end
    local name, fn = running.name, running.fn
    running = nil
    strikes[fn] = (strikes[fn] or 0) + 1
    Host.problem(string.format("it was in %s, on '%s'%s", from[fn] or "an add-on", name, if strikes[fn] > 1 then ", which is now dropped" else ""))
    if strikes[fn] > 1 then
        drop(name, fn)
    end
end

return Events
