-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The difficulty choice on the Play page, the presets you save yourself, and the codes to share them. The numbers of
-- the ones that come with the mod are in presets.luau.

local Events = require("@/core/events")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Settings = require("@/core/settings")

local ok, listed = pcall(require, "@/presets")
if not ok or type(listed) ~= "table" then
    Host.problem("presets.luau is broken, so there is only one difficulty: " .. tostring(listed))
    listed = { names = { "Mid" }, middle = "Mid", values = {} }
end

type Values = { [string]: any }

local TAB = "Presets"
local CUSTOM = "Custom"
local MOST_OWN = 8
local LONGEST_NAME = 14
local SURE_FOR = 5.0 -- seconds to press again before deleting is forgotten

local MIDDLE: string = listed.middle
local kit = Host.screens

local Presets = {}

Presets.changes = 0 -- goes up whenever something a preset covers is changed; core/score.luau goes by it

local items: { Settings.Item } = {} -- what the presets cover, in the order of presets.luau
local built_in: { [string]: Values } = {}
local own: { { name: string, values: string } } = {}
local parsed: { [string]: Values } = {}
local applying = false
local sure_until = -1.0
local sure_of = ""
local now = 0.0

local saved = Host.load("own_presets")
if type(saved) == "table" then
    for _, entry in ipairs(saved) do
        if type(entry) == "table" and type(entry.name) == "string" and type(entry.values) == "string" and #own < MOST_OWN then
            table.insert(own, { name = entry.name, values = entry.values })
        end
    end
end

-- Values as text --------------------------------------------------------------------------------------

local function to_text(values: Values): string
    local parts = {}
    for _, item in items do
        table.insert(parts, item.key .. "=" .. tostring(values[item.key]))
    end
    return table.concat(parts, ";")
end

-- Whatever is missing or no longer allowed gets its default.
local function from_text(text: string): Values
    local found: { [string]: string } = {}
    for key, value in string.gmatch(text, "([%w_]+)=([^;]*)") do
        found[key] = value
    end
    local values = {}
    for _, item in items do
        local word: any = found[item.key]
        if item.kind == "number" then
            word = tonumber(word)
        elseif item.kind == "switch" then
            word = if word == "true" then true elseif word == "false" then false else nil
        end
        values[item.key] = if Settings.fits(item, word) then word else item.default
    end
    return values
end

local function picked(): Values
    local values = {}
    for _, item in items do
        values[item.key] = Settings.picked(item.key)
    end
    return values
end

local function find_own(name: string): number?
    for i, entry in own do
        if entry.name == name then
            return i
        end
    end
    return nil
end

local function values_of(name: string): Values?
    if built_in[name] ~= nil then
        return built_in[name]
    end
    if parsed[name] == nil then
        local at = find_own(name)
        local text = if at ~= nil then own[at].values elseif name == CUSTOM then Host.load("custom_preset") else nil
        if type(text) == "string" then
            parsed[name] = from_text(text)
        end
    end
    return parsed[name]
end

local function same(a: Values, b: Values): boolean
    for _, item in items do
        if a[item.key] ~= b[item.key] then
            return false
        end
    end
    return true
end

-- Which one is on --------------------------------------------------------------------------------------

local current = MIDDLE

function Presets.current(): string
    return if Settings.is_fixed("preset") then MIDDLE else current
end

-- For keeping scores apart: "custom" for everything that did not come with the mod.
function Presets.score_key(): string
    local name = Presets.current()
    return if built_in[name] ~= nil then name else CUSTOM
end

local function show(name: string)
    current = name
    if name == CUSTOM then
        Settings.allow("preset", CUSTOM, true)
    end
    if Settings.picked("preset") ~= name then
        applying = true
        Settings.set("preset", name)
        applying = false
    end
end

-- After a change by hand: the name of the preset this is now.
local function look_again()
    local values = picked()
    local shown = values_of(current)
    if current ~= CUSTOM and shown ~= nil and same(values, shown) then
        show(current)
        return
    end
    for _, name in listed.names do
        if same(values, built_in[name]) then
            show(name)
            return
        end
    end
    for _, entry in own do
        if same(values, values_of(entry.name) :: Values) then
            show(entry.name)
            return
        end
    end
    show(CUSTOM)
end

local function use(values: Values)
    applying = true
    for _, item in items do
        if Settings.picked(item.key) ~= values[item.key] then
            Settings.set(item.key, values[item.key])
        end
    end
    applying = false
    Presets.changes += 1
end

local function pick(name: string)
    if applying or name == current then
        return
    end
    if current == CUSTOM then -- so that you can go back to it
        parsed[CUSTOM] = picked()
        Host.save("custom_preset", to_text(parsed[CUSTOM]))
    end
    local values = values_of(name)
    if values ~= nil then
        current = name
        use(values)
        Host.log("preset: " .. name)
    end
end

local function keep(name: string, values: Values)
    local at = find_own(name)
    local entry = { name = name, values = to_text(values) }
    if at ~= nil then
        own[at] = entry
    else
        table.insert(own, entry)
    end
    parsed[name] = table.clone(values)
    Settings.allow("preset", name, true)
    if not Host.save("own_presets", own) then
        Notices.say("There was no room to save it")
        return
    end
    Notices.say("Saved as " .. name)
end

-- Your own ---------------------------------------------------------------------------------------------

local function free_name(): string
    for i = 1, MOST_OWN + 1 do
        local name = "My preset " .. i
        if find_own(name) == nil then
            return name
        end
    end
    return "My preset"
end

-- Asks for a name and hands it on. Without a keyboard on the screen it is "My preset 1" and so on.
local function ask_name(title: string, start: string, fn: (string) -> ())
    local function done(text: string)
        local name = string.gsub(string.gsub(text, "[^%w '%-%.,]", ""), "^%s*(.-)%s*$", "%1")
        if name == "" then
            name = free_name()
        end
        if built_in[name] ~= nil or name == CUSTOM then
            Notices.say(name .. " is taken. Pick another name")
        elseif find_own(name) == nil and #own >= MOST_OWN then
            Notices.say(string.format("You have %d already. Delete one first", MOST_OWN))
        else
            fn(name)
        end
    end
    if kit == nil or kit.keyboard == nil then
        done(start)
        return
    end
    kit.keyboard({ title = title, value = start, max = LONGEST_NAME, on_done = done }):open()
end

local function save_mine()
    ask_name("Name your preset", if find_own(current) ~= nil then current else free_name(), function(name)
        keep(name, picked())
        show(name)
    end)
end

local function delete_mine()
    local at = find_own(current)
    if at == nil then
        Notices.say("Pick one of your own presets first")
    elseif now > sure_until or sure_of ~= current then
        sure_until, sure_of = now + SURE_FOR, current
    else
        sure_until = -1
        local name = current
        table.remove(own, at)
        parsed[name] = nil
        Host.save("own_presets", own)
        look_again()
        Settings.allow("preset", name, false)
        Notices.say(name .. " is gone. Its values are still on")
    end
end

-- Codes -------------------------------------------------------------------------------------------------
--
-- Which preset of the mod it is closest to, then what is different. Five bits a letter, without the letters that
-- look like numbers.

local CODE = 3 -- see presets.luau
local PLACES = { [2] = 7, [3] = 8 } -- bits for the number of a line, by the CODE of the code; 2 is from before version 63
local LETTERS = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
local CHECK = 1024

local function steps_of(item: Settings.Item): number
    if item.kind == "number" then
        return math.round((item.max :: number - item.min :: number) / item.step :: number)
    end
    return 1
end

local function width(most: number): number
    local bits = 1
    while 2 ^ bits <= most do
        bits += 1
    end
    return bits
end

local function check_of(bits: { number }): number
    local sum = 7
    for _, bit in bits do
        sum = (sum * 33 + bit + 1) % 65521
    end
    return sum % CHECK
end

local function put(bits: { number }, value: number, count: number)
    for i = count - 1, 0, -1 do
        table.insert(bits, bit32.extract(value, i))
    end
end

function Presets.encode(values: Values): string
    local base, different = 1, nil :: { number }?
    for i, name in listed.names do
        local list = {}
        for at, item in items do
            if values[item.key] ~= built_in[name][item.key] then
                table.insert(list, at)
            end
        end
        if different == nil or #list < #different then
            base, different = i, list
        end
    end
    local bits: { number } = {}
    put(bits, CODE, 4)
    put(bits, base, 4)
    put(bits, #(different :: { number }), PLACES[CODE])
    for _, at in different :: { number } do
        local item = items[at]
        local value = values[item.key]
        put(bits, at, PLACES[CODE])
        put(bits, if item.kind == "number" then math.round((value - item.min :: number) / item.step :: number) elseif value then 1 else 0, width(steps_of(item)))
    end
    put(bits, check_of(bits), 10)
    while #bits % 5 ~= 0 do
        table.insert(bits, 0)
    end
    local letters = {}
    for i = 1, #bits, 5 do
        local n = bits[i] * 16 + bits[i + 1] * 8 + bits[i + 2] * 4 + bits[i + 3] * 2 + bits[i + 4]
        table.insert(letters, string.sub(LETTERS, n + 1, n + 1))
    end
    return (string.gsub(table.concat(letters), "(....)", "%1-"):gsub("%-$", ""))
end

-- The values in a code, or nil and what is wrong with it.
function Presets.decode(code: string): (Values?, string?)
    local text = string.upper(code):gsub("[^%w]", ""):gsub("O", "0"):gsub("[IL]", "1")
    local bits: { number } = {}
    for letter in string.gmatch(text, ".") do
        local at = string.find(LETTERS, letter, 1, true)
        if at == nil then
            return nil, "That code has a letter that is never used"
        end
        put(bits, at - 1, 5)
    end
    local next_bit = 1
    local function take(count: number): number
        local value = 0
        for _ = 1, count do
            value = value * 2 + (bits[next_bit] or 0)
            next_bit += 1
        end
        return value
    end
    local wrong = "That code is not right. Check each letter"
    if #bits < 25 then
        return nil, wrong
    end
    local made_for = take(4)
    local base = listed.names[take(4)]
    local places = PLACES[made_for]
    local count = if places ~= nil then take(places) else 0
    if places == nil then
        return nil, "That code is for another version of the mod, or not right"
    elseif base == nil or count > #items then
        return nil, wrong
    end
    local values = table.clone(built_in[base])
    for _ = 1, count do
        local item = items[take(places)]
        if item == nil then
            return nil, wrong
        end
        local step = take(width(steps_of(item)))
        if item.kind == "number" then
            values[item.key] = item.min :: number + step * item.step :: number
        else
            values[item.key] = step == 1
        end
        if not Settings.fits(item, values[item.key]) then
            return nil, wrong
        end
    end
    local covered = table.move(bits, 1, next_bit - 1, 1, {})
    if next_bit + 9 > #bits or take(10) ~= check_of(covered) then
        return nil, wrong
    end
    return values, nil
end

local playing = false
Events.on("started", function()
    playing = true
end)
Events.on("ended", function()
    playing = false
end)

local function show_code()
    local code = Presets.encode(picked())
    Host.log(string.format("code for %s: %s", current, code))
    if playing then -- the card has no room now
        Notices.say(if #code <= 40 then "Code: " .. code else "The code is in vise.log. Or look again when this is over")
        return
    end
    local rows = {}
    local groups = string.split(code, "-")
    local per_row = math.max(3, math.ceil(#groups / 7))
    for i = 1, #groups, per_row do
        table.insert(rows, { if i == 1 then "Code" else "", table.concat(groups, "-", i, math.min(#groups, i + per_row - 1)) })
    end
    Events.fire("show_card", { title = current, line = "Your friend types this under Presets", stats = rows, best_label = "", best = "It is in vise.log too", new_best = false, stays = 60, again = true })
end

local function enter_code()
    if kit == nil or kit.keyboard == nil then
        Notices.say("This VISE has nothing to type with")
        return
    end
    kit.keyboard({
        title = "Type the code",
        max = 200,
        on_done = function(text: string)
            local values, problem = Presets.decode(text)
            if values == nil then
                Notices.say(problem :: string)
                return
            end
            if current == CUSTOM then
                parsed[CUSTOM] = picked()
                Host.save("custom_preset", to_text(parsed[CUSTOM]))
            end
            use(values)
            look_again()
            Notices.say("The code worked: " .. current .. ". Save it to keep it")
        end,
    }):open()
end

-- The panel ---------------------------------------------------------------------------------------------

local options = table.clone(listed.names)
for _, entry in own do
    if table.find(options, entry.name) == nil then
        table.insert(options, entry.name)
    end
end
Settings.choice({ tab = "Play", key = "preset", label = "Difficulty", help = "Sets how hard every mode is. Change anything by hand and it says Custom. Save your own under Presets.", default = MIDDLE, options = options })

Settings.info({ tab = TAB, key = "preset_now", label = "In use", text = Presets.current })
Settings.action({ tab = TAB, key = "preset_save", label = "Save as my own", help = "Keeps how hard everything is set now, for all modes. Keys, looks and twists are not part of it.", run = save_mine })
Settings.action({
    tab = TAB,
    key = "preset_delete",
    label = function()
        return if now <= sure_until and sure_of == current then "Press again to delete " .. current else "Delete this one"
    end,
    help = "Only works on a preset you saved yourself. Pick it on the Play page first.",
    run = delete_mine,
})
Settings.action({ tab = TAB, key = "preset_code", label = "Show its code", help = "A friend who types it plays with exactly the same difficulty. It is also written to vise.log, to copy it from.", run = show_code, closes = true })
Settings.action({ tab = TAB, key = "preset_enter", label = "Type a code", help = "From a friend, or from somewhere online. Capitals and dashes do not matter.", run = enter_code })
Settings.on_change("preset", pick)

-- Call once, after everything has registered its settings.
function Presets.build()
    for _, line in listed.values do
        local item = Settings.item(line[1])
        if item == nil or (item.kind ~= "number" and item.kind ~= "switch") then
            Host.problem(string.format("presets.luau has '%s', which is not a setting it can use", tostring(line[1])))
            continue
        end
        table.insert(items, item)
    end
    for i, name in listed.names do
        local values = {}
        for _, line in listed.values do
            local item = Settings.item(line[1])
            if item ~= nil then
                local column = if name == MIDDLE then nil elseif i < (table.find(listed.names, MIDDLE) :: number) then i + 1 else i
                local value = if column ~= nil then line[column] else nil
                values[item.key] = if value ~= nil then value else item.default
            end
        end
        built_in[name] = values
    end
    for _, item in items do
        Settings.on_change(item.key, function()
            if not applying then
                Presets.changes += 1
                look_again()
            end
        end)
    end
    current = Settings.picked("preset")
    -- A change by hand always makes it Custom. So when one that came with the mod is on and the values differ, an update
    -- has changed its numbers.
    if built_in[current] ~= nil and Host.load("preset") == current and not same(picked(), built_in[current]) then
        use(built_in[current])
        Host.log("preset: " .. current .. " has new numbers in this version")
    end
    look_again()
end

Events.on("tick", function(step)
    now += step
end)

return Presets
