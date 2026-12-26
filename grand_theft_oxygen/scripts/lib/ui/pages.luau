-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- How the settings are spread over the panel: a few pages, and on them the groups that settings name as their `tab`.
-- A group that is not in here, such as one of a new add-on, gets a place under Extras by itself.

local Settings = require("@/core/settings")
local modes = require("@/modes")

-- One line on a page. An "item" is a setting; a "group" opens the settings that name it as their tab.
export type Row = {
    kind: string, -- "item", "group", "heading" or "reset"
    label: string,
    help: string,
    item: Settings.Item?,
    tab: string?,
    count: number?,
}
type Group = { tab: string, label: string, help: string }
type Page = { name: string, groups: { Group }, tools: boolean? }

local PLAY = { "toggle", "mode", "preset", "look", "blood" } -- keys; the picked mode's own settings come after them
-- What a line says on top of its help.
local ALSO = { toggle = "status", look = "look_has" }
-- Modes whose settings go by another name.
local TAB_OF_MODE = { ["Play as the zombie"] = "Your zombie", ["Scavenger hunt"] = "Hunt" }
local ELSEWHERE = { marks = "Colors" } -- registered for Play, but shown with the colors
local TESTING = "Testing" -- the mode, and its page

local PAGES: { Page } = {
    { name = "Play", groups = {} },
    {
        name = "Zombies",
        groups = {
            { tab = "Zombies", label = "Speed, health and bites", help = "How fast and tough they are, how they bite, and what bullets do to them." },
            { tab = "Grabs", label = "Grabs", help = "How they get hold of you and of others, for how long, and how you break free." },
            { tab = "Air", label = "Air and evolving", help = "How long they last in our air, and when they evolve." },
            { tab = "Victims", label = "Their victims", help = "How many of the people they catch turn, and how many zombies there can be." },
            { tab = "Bodies", label = "Bodies", help = "How many can lie about, and who comes to take them away." },
            { tab = "Limbs", label = "Losing limbs", help = "Arms, legs and heads that come off when you shoot them. Off to begin with." },
            { tab = "Guts", label = "Torn bellies", help = "Bellies that tear open when you shoot them, and guts on the ground. Off to begin with." },
            { tab = "Powers", label = "Special powers", help = "What evolved zombies can do." },
            { tab = "Colors", label = "How they stand out", help = "Things on their heads or skin colors, and what each color means." },
            { tab = "Police", label = "Police and radio", help = "Who comes to help, and when they come for you." },
        },
    },
    {
        name = "Extras",
        groups = {
            { tab = "Daily", label = "Daily challenge", help = "The same for everyone, new every day." },
            { tab = "Goofy twists", label = "Goofy twists", help = "Silly rules that you can add to any mode." },
            { tab = "Realistic twists", label = "Realistic twists", help = "Serious rules that you can add to any mode." },
            { tab = "Cans", label = "Power-up cans", help = "What zombies leave behind in Rounds and Swarm. How often is with the mode itself." },
            { tab = "Karen", label = "Krabby Karen", help = "She has a complaint about the zombies. How often, and how it ends." },
            { tab = "Photo", label = "Photo mode", help = "Stops the world and lets you fly around it." },
            { tab = "Unlocks", label = "Unlocks", help = "What you can earn, and what you have on." },
        },
    },
    {
        name = "Options",
        groups = {
            { tab = "Display", label = "Sound and screen", help = "What you see and hear." },
            { tab = "Keys", label = "Keys", help = "Which key does what." },
            { tab = "Presets", label = "My own presets", help = "Save how you like it, and share it with a code." },
            { tab = "About", label = "About", help = "Who made this, and where to find us." },
        },
    },
    {
        name = "Testing",
        tools = true,
        groups = {
            { tab = "Test modes", label = "Guided test and test runs", help = "The mod asks you what works, and jumps to each stage of a mode." },
            { tab = TESTING, label = "Show things", help = "Any zombie, color, power or kind of blood, in front of you." },
        },
    },
}

local Pages = {}

Settings.switch({ tab = "Options", key = "testing_tools", label = "Testing tools", help = "Adds a Testing page with the test buttons and the guided test. For testers.", default = false })

local cfg = Settings.values
local by_tab: { [string]: { Settings.Item } } = {}

-- Call once, after everything has registered its settings.
function Pages.build()
    table.clear(by_tab)
    local placed: { [string]: boolean } = { Play = true, Options = true }
    for _, page in PAGES do
        for _, group in page.groups do
            placed[group.tab] = true
        end
    end
    for _, name in Pages.modes(true) do
        placed[TAB_OF_MODE[name] or name] = true
    end
    for _, item in Settings.items do
        local tab = ELSEWHERE[item.key] or item.tab
        if by_tab[tab] == nil then
            by_tab[tab] = {}
        end
        table.insert(by_tab[tab], if ELSEWHERE[item.key] ~= nil then 1 else #by_tab[tab] + 1, item)
        if not placed[tab] then
            placed[tab] = true
            table.insert(PAGES[3].groups, { tab = tab, label = tab, help = "" })
        end
    end
end

-- The names of the pages that can be opened now.
function Pages.names(): { string }
    local names = {}
    for _, page in PAGES do
        if not page.tools or cfg.testing_tools then
            table.insert(names, page.name)
        end
    end
    return names
end

-- The modes to choose from. The one for testing is only among them with the testing tools, or when it is picked.
function Pages.modes(all: boolean?): { string }
    local names = {}
    for _, name in (Settings.item("mode") :: any).options do
        if name ~= TESTING or all or cfg.testing_tools or cfg.mode == TESTING then
            table.insert(names, name)
        end
    end
    return names
end

local function line(item: Settings.Item): Row
    return { kind = "item", label = "", help = item.help, item = item }
end

local function settings_of(tab: string): { Row }
    local list = {}
    for _, item in by_tab[tab] or {} do
        table.insert(list, line(item))
    end
    return list
end

-- What a group holds.
function Pages.group(tab: string): { Row }
    return settings_of(tab)
end

-- What is on a page.
function Pages.rows(name: string): { Row }
    local list: { Row } = {}
    if name == "Play" then
        for _, key in PLAY do
            local item = Settings.item(key)
            if item ~= nil then
                table.insert(list, line(item))
            end
        end
        local own = settings_of(TAB_OF_MODE[cfg.mode] or cfg.mode)
        if #own > 0 and cfg.mode ~= TESTING then
            table.insert(list, { kind = "heading", label = cfg.mode, help = "" })
            table.move(own, 1, #own, #list + 1, list)
        end
        local shown = {}
        for _, key in PLAY do
            shown[key] = true
        end
        for _, key in ALSO do
            shown[key] = true
        end
        for _, item in by_tab.Play or {} do -- a new one
            if not shown[item.key] then
                table.insert(list, #PLAY + 1, line(item))
            end
        end
        return list
    end
    for _, page in PAGES do
        if page.name == name then
            for _, group in page.groups do
                local count = 0
                for _, item in by_tab[group.tab] or {} do
                    count += if item.kind == "info" then 0 else 1
                end
                if by_tab[group.tab] ~= nil then
                    table.insert(list, { kind = "group", label = group.label, help = group.help, tab = group.tab, count = count })
                end
            end
        end
    end
    if name == "Options" then
        table.insert(list, { kind = "reset", label = "Reset everything", help = "Back to the values the mod came with. Your own presets stay." })
        for _, item in by_tab.Options do
            table.insert(list, line(item))
        end
    end
    return list
end

-- The label and the help of a line, as they are now.
function Pages.label(row: Row): string
    return if row.item ~= nil then Settings.label(row.item) else row.label
end

function Pages.help(row: Row): string
    local item = row.item
    if item ~= nil and item.key == "mode" then
        return Pages.about(cfg.mode)
    end
    local also = if item ~= nil and ALSO[item.key] ~= nil then Settings.item(ALSO[item.key]) else nil
    if also == nil then
        return row.help
    end
    return row.help .. "\n" .. Settings.label(also) .. ": " .. (also.text :: () -> string)()
end

-- What a mode is, in one line.
function Pages.about(name: string): string
    for _, mode in modes do
        if mode.name == name then
            local words = string.gsub(mode.about or "", "{([%w_]+)}", function(key)
                return tostring(cfg[key])
            end)
            return (string.gsub(words, "%f[%d]1 (%a+)s%f[%A]", "1 %1")) -- "1 night", not "1 nights"
        end
    end
    return ""
end

-- Every tab name and where it went, for the guides and the tests: the page, then the group unless it is under its mode.
function Pages.groups(): { { page: string, tab: string, label: string } }
    local list = {}
    for _, page in PAGES do
        for _, group in page.groups do
            table.insert(list, { page = page.name, tab = group.tab, label = group.label })
        end
    end
    return list
end

return Pages
