-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What the mod remembers between games. VISE stops taking new keys once a script has 256 of them, and there are more
-- settings than that. So all short values (settings, scores) share one key, and only long ones have a key of their own.

local SHARED = "kept" -- a list of texts, one value in a line
local MOST = 3000 -- characters in one of those texts
local LONGEST = 60 -- characters of a text that still counts as short
local HISTORY = "history"
local MEASURED = { "gto_place:", "gto_you:", "gto_yours:", "body_prop_place:" } -- how a prop sits; measured again when it is gone

local Keep = {}
local storage: any = nil
local say: (string) -> () = function() end

local short: { [string]: any } = {}
local order: { string } = {}
local dirty = false
local again_in = 0
local told = false

local function is_short(value: any): boolean
    if type(value) == "string" then
        return #value <= LONGEST and string.find(value, "%c") == nil
    end
    return type(value) == "boolean" or (type(value) == "number" and value == value and math.abs(value) ~= math.huge)
end

local function is_measured(key: string): boolean
    for _, start in MEASURED do
        if string.sub(key, 1, #start) == start then
            return true
        end
    end
    return key == "body_prop_fit" -- its own library reads this one
end

local function put(key: string, value: any)
    if short[key] == nil and value ~= nil then
        table.insert(order, key)
    elseif value == nil and short[key] ~= nil then
        table.remove(order, table.find(order, key) :: number)
    end
    short[key] = value
end

local function to_texts(): { string }
    local texts, lines, size = {}, {}, 0
    for _, key in order do
        local value = short[key]
        local kind = if type(value) == "number" then "n" elseif type(value) == "boolean" then "b" else "s"
        local line = key .. "\t" .. kind .. "\t" .. (if kind == "n" then string.format("%.14g", value) else tostring(value))
        if size + #line > MOST then
            table.insert(texts, table.concat(lines, "\n"))
            lines, size = {}, 0
        end
        table.insert(lines, line)
        size += #line + 1
    end
    table.insert(texts, table.concat(lines, "\n"))
    return texts
end

local function from_texts(texts: { any })
    for _, text in texts do
        for _, line in string.split(tostring(text), "\n") do
            local parts = string.split(line, "\t")
            if #parts == 3 then
                local value: any = parts[3]
                if parts[2] == "n" then
                    value = tonumber(value)
                elseif parts[2] == "b" then
                    value = value == "true"
                end
                put(parts[1], value)
            end
        end
    end
end

local function keys(): { string }
    local ok, list = pcall(storage.keys)
    return if ok and type(list) == "table" then list else {}
end

local function try(key: string, value: any): boolean
    local ok, saved = pcall(storage.set, key, value)
    return ok and saved ~= false
end

-- Saves under a key of its own. When that is refused, what can be missed goes first: how props sit, then the copies
-- that versions before 55 left behind (they are what an older version finds when somebody goes back), then old log lines.
local function write(key: string, value: any): boolean
    if try(key, value) then
        return true
    end
    local measured, copies = {}, {}
    for _, other in keys() do
        if other ~= key and other ~= SHARED and other ~= HISTORY and other ~= "body_prop_fit" then
            if is_measured(other) then
                table.insert(measured, other)
            elseif is_short(storage.get(other)) then
                table.insert(copies, other)
            end
        end
    end
    for _, list in { measured, copies } do
        for i, other in list do
            pcall(storage.remove, other)
            if (i % 8 == 0 or i == #list) and try(key, value) then
                return true
            end
        end
    end
    if key ~= HISTORY then
        pcall(storage.remove, HISTORY)
        return try(key, value)
    end
    return false
end

local function refused(key: string)
    if not told then
        told = true
        say("saving was refused (" .. key .. "), so what you change now may be gone after a restart. Keys in use: " .. #keys())
    end
end

-- The names of all short values, such as settings and scores.
function Keep.short_keys(): { string }
    return table.clone(order)
end

function Keep.load(key: string): any
    if short[key] ~= nil then
        return short[key]
    end
    local value = storage.get(key)
    return if is_short(value) and not is_measured(key) then nil else value -- short ones there are old copies
end

-- Returns false when it was not saved. Short values are written together, once a frame.
function Keep.save(key: string, value: any): boolean
    if value ~= nil and not is_short(value) then
        if short[key] ~= nil then
            put(key, nil)
            dirty = true
        end
        local saved = write(key, value)
        if not saved and key ~= HISTORY then
            refused(key)
        end
        return saved
    end
    if short[key] ~= value then
        put(key, value)
        dirty = true
    end
    local before = storage.get(key)
    if before ~= nil and not is_short(before) then
        pcall(storage.remove, key)
    end
    return true
end

-- Every frame, and when the mod is unloaded.
function Keep.flush()
    if again_in > 0 then
        again_in -= 1
        return
    end
    if dirty then
        dirty = not write(SHARED, to_texts())
        if dirty then
            again_in = 600 -- frames
            refused(SHARED)
        end
    end
end

function Keep.start(where: any, log: (string) -> ())
    storage, say = where, log
    dirty, told, again_in = false, false, 0
    table.clear(short)
    table.clear(order)
    local texts = storage.get(SHARED)
    if type(texts) == "table" then
        from_texts(texts)
        return
    end
    -- From before version 55, when each value had a key of its own.
    for _, key in keys() do
        local value = storage.get(key)
        if is_short(value) and not is_measured(key) then
            put(key, value)
        end
    end
    if #order > 0 then
        dirty = true
        say(#order .. " saved values now share one key")
    end
end

return Keep
