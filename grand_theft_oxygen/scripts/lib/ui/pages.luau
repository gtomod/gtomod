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
type Page = { name: string, about: string?, groups: { Group }, tools: boolean? } -- `about` stands above its groups

local PLAY = { "toggle", "mode", "choose_page", "preset", "gore", "sounds_on" } -- keys; the picked mode's own settings come after them
-- What a line says on top of its help.
local ALSO = { toggle = "status", look = "look_has", gore = "gore_has" }
-- Modes whose settings go by another name.
local TAB_OF_MODE = { ["Play as the zombie"] = "Your zombie", ["Scavenger hunt"] = "Hunt" }
-- Settings that are shown in another group than the one they name, in this order and before that group's own. So what only
-- changes the look is never among what makes it harder, whichever file it is in.
local MOVED: { [string]: { string } } = {
    Zombies = { "color_power" },
    Style = { "look", "blood", "real_hits", "blood_spray", "heads_burst", "sick_skin", "show_breath", "silly_heads", "silly_backs", "costumes", "sculpted_runners", "runner_lean" },
    Colors = { "marks" },
    ["Fog looks"] = { "fog_clouds", "fog_ring", "fog_car", "fog_road", "fog_dark", "fog_haze" },
    Sounds = { "sounds_on", "sound_volume", "sound_set", "zombie_voices", "voices_volume", "breathing", "bite_volume", "horde_volume", "sound_walls", "heart_volume", "heart_below" },
    Radio = { "radio_text", "radio_voice", "radio_volume", "radio_often" },
    Map = { "show_blips", "zombie_marks", "show_area", "show_ring", "map_colors", "circle_color", "show_finder" },
}
local TESTING = "Testing" -- the mode, and its page

local PAGES: { Page } = {
    { name = "Play", groups = {} },
    {
        name = "Difficulty",
        about = "Changes the game: how hard it is",
        groups = {
            { tab = "Presets", label = "My own presets", help = "Save all your settings under a name of yours, up to 8 times, and switch between them." },
            { tab = "Zombies", label = "Speed, health and bites", help = "How fast and tough they are, how they bite, and what bullets do to them." },
            { tab = "Combat", label = "Combat and infection", help = "Whether blows and grapples may infect you, which ends the game, or Classic: they grab and bite." },
            { tab = "Grabs", label = "Grabs", help = "How they get hold of you and of others, for how long, and how you break free." },
            { tab = "Air", label = "Air and evolving", help = "How long they last in our air, and when they evolve." },
            { tab = "Victims", label = "Victims and how many", help = "How many of the people they catch turn, and how many zombies there can be." },
            { tab = "Powers", label = "Special powers", help = "What evolved zombies can do." },
            { tab = "Nights", label = "Nights, gunshots and fog", help = "What darkness, noise and Vice Breeze fog do to them. How thick the fog looks is under Looks." },
            { tab = "Police", label = "Police", help = "Who comes to help, and when they come for you." },
        },
    },
    {
        name = "Looks",
        about = "Changes what you see",
        groups = {
            { tab = "Style", label = "Style, blood and costumes", help = "Cartoony or gruesome, how much blood, and what they wear." },
            { tab = "Colors", label = "How they stand out", help = "Things on their heads or skin colors, and what each color means." },
            { tab = "Limbs", label = "Losing limbs and heads", help = "Shots, blades, explosions and cars take them off. It also counts in the fight: without a leg they go down." },
            { tab = "Guts", label = "Torn bellies and chest holes", help = "Shots, blades and explosions open them up. It also counts in the fight: how it goes on is set here." },
            { tab = "Fog looks", label = "How the fog looks", help = "How thick and dark it is. When it comes is under Difficulty." },
            { tab = "Bodies", label = "Bodies on the ground", help = "How many can lie about, and who comes to take them away." },
        },
    },
    {
        name = "Sound and screen",
        groups = {
            { tab = "Sounds", label = "Voices and sounds", help = "What you hear from them and from yourself, and how loud." },
            { tab = "Your voice", label = "Lucia's and Jason's voices", help = "What the one you play says out loud, and how often." },
            { tab = "Which sounds", label = "Pick single sounds", help = "One recording for bites, growls, screams and the rest, or none. You hear what you pick." },
            { tab = "Radio", label = "Police radio", help = "What it says, with which voice, and how often." },
            { tab = "Map", label = "Marks on the map", help = "Zombies, the outbreak, and the arrow to the nearest one." },
            { tab = "Display", label = "On the screen", help = "Scorecards, health bars and messages." },
        },
    },
    {
        name = "Extras",
        groups = {
            { tab = "Daily", label = "Daily challenge", help = "The same for everyone, new every day." },
            { tab = "Goofy twists", label = "Goofy twists", help = "Silly rules that you can add to any mode." },
            { tab = "Realistic twists", label = "Realistic twists", help = "Serious rules that you can add to any mode." },
            { tab = "Cans", label = "Power-up cans", help = "What zombies leave behind in Rounds and Swarm. How often is with the mode itself." },
            { tab = "Rare", label = "Rare zombies", help = "Hazmat, torn-up, burnt, Bloodthirsty and Gorethax: which come, how rare, fire and lost limbs." },
            { tab = "Karen", label = "Krabby Karen", help = "She has a complaint about the zombies. How often, and how it ends." },
            { tab = "Photo", label = "Photo mode", help = "Stops the world and lets you fly around it." },
            { tab = "Unlocks", label = "Unlocks", help = "What you can earn, and what you have on." },
        },
    },
    {
        name = "Options",
        groups = {
            { tab = "Keys", label = "Keys", help = "Which key does what." },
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

local extras = PAGES[1] -- where a new add-on's settings go
for _, page in PAGES do
    if page.name == "Extras" then
        extras = page
    end
end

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
    local moved: { [string]: string } = {}
    for tab, keys in MOVED do
        by_tab[tab] = {}
        for _, key in keys do
            local item = Settings.item(key)
            if item ~= nil then
                moved[key] = tab
                table.insert(by_tab[tab], item)
            end
        end
    end
    for _, item in Settings.items do
        local tab = item.tab
        if by_tab[tab] == nil then
            by_tab[tab] = {}
        end
        if moved[item.key] == nil then
            table.insert(by_tab[tab], item)
        end
        if not placed[tab] then
            placed[tab] = true
            table.insert(extras.groups, { tab = tab, label = tab, help = "" })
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
        if item.shown == nil or item.shown() then
            table.insert(list, line(item))
        end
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
            if page.about ~= nil then
                table.insert(list, { kind = "heading", label = page.about, help = "" })
            end
            for _, group in page.groups do
                local count = 0
                for _, item in by_tab[group.tab] or {} do
                    count += if item.kind == "info" or (item.shown ~= nil and not item.shown()) then 0 else 1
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
