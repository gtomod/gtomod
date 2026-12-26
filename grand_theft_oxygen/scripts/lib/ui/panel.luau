-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The mod's own settings screen, built from the settings list. What is on which page is in pages.luau. A page has
-- settings and groups; a group opens in place of the page. It covers the left of the screen only.
--
-- The card, the lettering and Otis are one picture, assets/panel.png, made from art/panel.svg. The
-- game shows about 400 pieces a frame, shared by every mod, and each letter is one piece.

local Events = require("@/core/events")
local Fit = require("@/core/joined_screens")("ui/fit")
local Gore = require("@/core/joined")("core/gore")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Mouse = require("@/core/joined_screens")("ui/mouse")
local Makers = require("@/makers")
local Pages = require("@/ui/pages")
local Settings = require("@/core/settings")

local UI = Host.screens

local OPEN_PAD = { "LB", "DPAD_DOWN" }
local SHOWN = 8 -- rows on screen at once; more than that scroll
local SURE_FOR = 3.0 -- seconds to press again before a reset is forgotten

-- Layout on a screen 1080 high.
local CARD_X, CARD_Y, CARD_W, CARD_H = 30, 20, 840, 1000
local LEFT, RIGHT = CARD_X + 48, CARD_X + 792
local TABS_Y = CARD_Y + 262
local ROWS_Y = CARD_Y + 326
local ROW_H = 62
local PICK_H = 39 -- a line in the list of modes, or less when there are many of them
local PICK_W = 470
local HELP_Y = CARD_Y + 856
local HINTS_Y = CARD_Y + 938
local SLIDER_W = 190
local SCROLLS_EVERY = 0.22 -- seconds, while the pointer rests on one of the small triangles
local BAR_X, BAR_W = RIGHT + 18, 14 -- shows where you are in a long list, and can be dragged
local BAR_TOP, BAR_H = ROWS_Y + 4, SHOWN * ROW_H - 8
local SIGN_X, SIGN_Y, SIGN_W, SIGN_H = CARD_X + CARD_W + 6, CARD_Y + 326, 270, 236 -- what it is rated, beside the card
local GAP = 24 -- between a label and its value
local VALUE_ROOM = 520 -- the most a value may take, so that its label can still be read

local Panel = {}

if UI ~= nil then
    Settings.choice({ tab = "Keys", key = "panel_key", label = "Open this panel", help = "On a pad, hold LB and press D-pad down.", default = "END", options = { "END", "PAGEDOWN", "PAUSE", "NUMPAD1", "NUMPAD2", "F9" } })
    Settings.switch({ tab = "Keys", key = "mods_page", label = "List of all mods", help = "VISE's own page, on F7 or LB and RB. It gets in the way of your items. From the next start on.", default = false })
end

local page = "Play" -- the open page
local group: { tab: string, label: string }? = nil -- the group open on it
local list: { Pages.Row } = {} -- what is on it now
local selected = 1
local first = 1 -- the row at the top of the list
local before = { selected = 1, first = 1 } -- on the page, while a group is open
local picking: number? = nil -- the line the list of modes is on, while it is open
local TAB_KEYS = { Q = -1, E = 1 }
local KEYS_REST = 0.25 -- seconds
local keys_rest = 0.0
local sure_left = 0.0
local tabs_at: { { x: number, w: number, name: string? } } = {} -- where the names of the pages were drawn; no name is the arrow back
local values_at: { [number]: number } = {} -- where the value of each line starts
local scroll_wait = 0.0
local went_there = false -- it was the mouse that brought the pointer onto one of them: one that lies there from before scrolls nothing
local sliding: Settings.Item? = nil -- the slider you hold

local dragging = false -- you hold the scroll bar

local screen: any = { is_open = false }
local open = false

-- How high a line in the list of modes is, so that all of them end above the help.
local function pick_height(top: number, count: number): number
    return math.min(PICK_H, math.floor((HELP_Y - 12 - top) / count))
end

local function can_select(row: Pages.Row): boolean
    local item = row.item
    return row.kind ~= "heading" and (item == nil or item.kind ~= "info" or item.has_help == true)
end

-- Picking a mode, or switching the testing tools, changes what there is.
local function refresh()
    if table.find(Pages.names(), page) == nil then -- the testing tools were switched off in the VISE Menu
        page, group, picking = "Play", nil, nil
        selected, first = 1, 1
    end
    list = if group ~= nil then Pages.group(group.tab) else Pages.rows(page)
    selected = math.clamp(selected, 1, math.max(1, #list))
end

local function move(by: number)
    for _ = 1, #list do
        selected = (selected - 1 + by) % #list + 1
        if can_select(list[selected]) then
            break
        end
    end
    first = math.clamp(first, math.max(1, selected - SHOWN + 1), selected)
    -- A line that can't be picked, such as a heading, shows with the one below it.
    if first == selected and first > 1 and not can_select(list[first - 1]) then
        first -= 1
    end
end

local function to_top()
    refresh()
    selected, first = 0, 1
    move(1)
end

local function open_page(by: number)
    local names = Pages.names()
    page = names[((table.find(names, page) or 1) - 1 + by) % #names + 1]
    group, picking = nil, nil
    to_top()
end

local function open_group(row: Pages.Row)
    before.selected, before.first = selected, first
    group = { tab = row.tab :: string, label = row.label }
    to_top()
end

local function close_group()
    group = nil
    selected, first = before.selected, before.first
    refresh()
end

local function change(item: Settings.Item, by: number)
    local value = Settings.values[item.key]
    if item.kind == "number" then
        local min, step = item.min :: number, item.step :: number
        -- Lands on whole steps, also from a preset that is between two.
        local moved = min + math.round((value + by * step - min) / step) * step
        Settings.set(item.key, math.clamp(moved, min, item.max :: number))
    elseif item.kind == "switch" then
        Settings.set(item.key, not value)
    elseif item.kind == "choice" then
        local options = if item.key == "mode" then Pages.modes() else item.options :: { string }
        Settings.set(item.key, options[((table.find(options, value) or 1) - 1 + by) % #options + 1])
    end
end

-- Q and E, straight from the keyboard. VODKA can also have them as buttons of a controller: E as the D-pad's right and
-- Q as RB, say, a frame or so late. That would change a setting, or undo the tab change. So while one of them is down,
-- and shortly after, everything sideways that does not come from the keyboard is left alone.
local function tab_keys(dt: number): (number, boolean)
    keys_rest = math.max(0, keys_rest - dt)
    local by = 0
    for key, way in TAB_KEYS do
        if Host.key_pressed(key) then
            by = way
        end
        if by == way or Host.key_held(key) then
            keys_rest = KEYS_REST
        end
    end
    return by, keys_rest > 0
end

-- The list of modes, while it is open.
local function pick_mode(input: any)
    local modes = Pages.modes()
    local at = math.min(picking :: number, #modes)
    if input.pressed("back") then
        picking = nil
    elseif input.pressed("up") then
        picking = (at - 2) % #modes + 1
    elseif input.pressed("down") then
        picking = at % #modes + 1
    elseif input.pressed("accept") then
        Settings.set("mode", modes[at])
        picking = nil
    end
end

-- Enter on a line. Returning false closes the screen.
local function accept(row: Pages.Row): boolean
    local item = row.item
    if row.kind == "group" then
        open_group(row)
    elseif row.kind == "reset" then
        if sure_left > 0 then
            sure_left = 0
            Settings.reset()
        else
            sure_left = SURE_FOR
        end
    elseif item == nil then
        return true
    elseif item.kind == "action" then
        (item.run :: () -> ())()
        return not item.closes
    elseif item.key == "mode" then
        picking = table.find(Pages.modes(), Settings.values.mode) or 1
    elseif item.kind ~= "number" then
        change(item, 1)
    end
    return true
end

local function go_back(): boolean
    if picking ~= nil then
        picking = nil
    elseif group ~= nil then
        close_group()
    else
        return false
    end
    return true
end

local function slide_to(item: Settings.Item, x: number)
    local min, max, step = item.min :: number, item.max :: number, item.step :: number
    local part = math.clamp((x - (RIGHT - 130 - SLIDER_W) - 3) / (SLIDER_W - 6), 0, 1)
    local value = math.clamp(min + math.round(part * (max - min) / step) * step, min, max)
    if value ~= Settings.values[item.key] then
        Settings.set(item.key, value)
    end
end

-- The rows move by one, and the pointer stays where it is.
local function scroll(by: number)
    local to = math.clamp(first + by, 1, math.max(1, #list - SHOWN + 1))
    if to ~= first then
        first = to
        selected = math.clamp(selected, first, math.min(#list, first + SHOWN - 1))
        if not can_select(list[selected]) then
            selected = if selected < first + SHOWN - 1 and selected < #list then selected + 1 else selected - 1
        end
    end
end

-- Where the block on the scroll bar is, and how high.
local function bar(): (number, number)
    local high = math.max(40, BAR_H * SHOWN / #list)
    return BAR_TOP + (BAR_H - high) * (first - 1) / math.max(1, #list - SHOWN), high
end

local function drag()
    local _, high = bar()
    local part = math.clamp((Mouse.y - BAR_TOP - high / 2) / (BAR_H - high), 0, 1)
    scroll(1 + math.round(part * (#list - SHOWN)) - first)
end

-- What the pointer is on and does. The first answer is whether that was all for this frame, the second stays false
-- only when the screen has to close.
local function point(dt: number): (boolean, boolean)
    if not Mouse.held() then
        sliding, dragging = nil, false
    end
    if Mouse.wheel() ~= 0 then
        if picking ~= nil then
            picking = math.clamp(picking + Mouse.wheel(), 1, #Pages.modes())
        else
            scroll(Mouse.wheel() * Settings.values.menu_wheel)
        end
    end
    if Mouse.went_back() then
        return true, go_back()
    elseif not Mouse.shown() then
        return false, true
    end
    local clicked = Mouse.clicked()
    if sliding ~= nil then
        slide_to(sliding, Mouse.x)
        return true, true
    end
    if dragging and #list > SHOWN then
        drag()
        return true, true
    end
    if clicked and Mouse.is_in(LEFT - 14, HINTS_Y - 12, RIGHT - LEFT + 28, 46) then
        if Mouse.x > (LEFT + RIGHT) / 2 or group ~= nil or picking ~= nil then
            return true, go_back()
        end
    end
    if clicked and picking == nil then
        for _, tab in tabs_at do
            if Mouse.is_in(tab.x, TABS_Y - 8, tab.w, 50) then
                if tab.name == nil then
                    close_group()
                elseif tab.name ~= page then
                    page = tab.name :: string
                    to_top()
                end
                return true, true
            end
        end
    end
    if picking ~= nil then
        local modes = Pages.modes()
        local top = ROWS_Y + (selected - first + 1) * ROW_H + 4
        local high = pick_height(top, #modes)
        if Mouse.is_in(RIGHT - PICK_W, top, PICK_W, #modes * high) then
            local at = math.clamp(math.floor((Mouse.y - top) / high) + 1, 1, #modes)
            if Mouse.moved or clicked then
                picking = at
            end
            if clicked then
                Settings.set("mode", modes[at])
                picking = nil
            end
        elseif clicked then
            picking = nil
        end
        return clicked, true
    end
    if clicked and #list > SHOWN and Mouse.is_in(BAR_X - 12, BAR_TOP, BAR_W + 24, BAR_H) then
        dragging = true
        drag()
        return true, true
    end
    scroll_wait = math.max(0, scroll_wait - dt)
    local by = if Mouse.is_in(CARD_X + 340, ROWS_Y - 24, 160, 24) then -1 elseif Mouse.is_in(CARD_X + 340, ROWS_Y + SHOWN * ROW_H, 160, 28) then 1 else 0
    went_there = by ~= 0 and (went_there or Mouse.moved)
    if by ~= 0 then
        if clicked or (went_there and scroll_wait <= 0) then
            scroll_wait = SCROLLS_EVERY
            scroll(by)
        end
        return clicked, true
    end
    if not Mouse.is_in(LEFT - 14, ROWS_Y, RIGHT - LEFT + 28, SHOWN * ROW_H) then
        return false, true
    end
    local i = first + math.floor((Mouse.y - ROWS_Y) / ROW_H)
    local row = list[i]
    if row == nil or not can_select(row) or not (Mouse.moved or clicked) then
        return false, true
    end
    if selected ~= i then
        selected = i
        sure_left = 0
    end
    if not clicked then
        return false, true
    end
    local item = row.item
    if item ~= nil and item.kind == "number" then
        if Mouse.x >= RIGHT - 142 - SLIDER_W and Mouse.x <= RIGHT - 118 then
            sliding = item
            slide_to(item, Mouse.x)
        end
    elseif item ~= nil and item.kind == "choice" and item.key ~= "mode" and Mouse.x < (values_at[i] or 0) + 34 and Mouse.x >= (values_at[i] or 0) - 12 then
        change(item, -1)
    else
        return true, accept(row)
    end
    return true, true
end

local mouse_broke = false

-- The same, but a fault in it costs only the mouse.
local function pointer(dt: number): (boolean, boolean)
    if mouse_broke then
        return false, true
    end
    local worked, all, stay = pcall(function(): (boolean, boolean)
        Mouse.tick(dt, UI.draw.width())
        return point(dt)
    end)
    if not worked then
        mouse_broke = true
        Mouse.hide()
        went_there = false
        Host.problem("the mouse is off in the settings: " .. tostring(all))
        return false, true
    end
    return all :: boolean, stay :: boolean
end

-- One frame of input. Returning false closes the screen.
function screen:update(dt: number): boolean
    local input = UI.input
    refresh()
    local all, on_screen = pointer(dt)
    if all then
        refresh()
        return on_screen
    end
    if Mouse.has_the_say() then
        input.pressed("accept")
        input.pressed("back")
        return true
    end
    sure_left = math.max(0, sure_left - dt)
    local by, only_keys = tab_keys(dt)
    refresh()
    if by == -1 or (not only_keys and input.pressed("tab_left")) then
        if picking ~= nil then
            picking = nil
        elseif group ~= nil then -- a second way back: other tools on a PC use Backspace too
            close_group()
        else
            open_page(-1)
        end
        return true
    elseif by == 1 or (not only_keys and input.pressed("tab_right")) then
        open_page(1)
        return true
    elseif picking ~= nil then
        pick_mode(input)
        refresh()
        return true
    elseif input.pressed("back") then
        if group == nil then
            return false
        end
        close_group()
        return true
    elseif input.pressed("up") then
        move(-1)
        sure_left, went_there = 0, false
    elseif input.pressed("down") then
        move(1)
        sure_left, went_there = 0, false
    end
    local row = list[selected]
    if row == nil then
        return true
    end
    local stay = true
    if input.pressed("left") and not only_keys then
        if row.item ~= nil then
            change(row.item, -1)
        end
    elseif input.pressed("right") and not only_keys then
        if row.item ~= nil then
            change(row.item, 1)
        end
    elseif input.pressed("accept") then
        stay = accept(row)
    end
    refresh()
    return stay
end

-- Drawing -----------------------------------------------------------------------------------------

local function words(text: string, x: number, y: number, size: number, face: string, color: { number }, more: any?)
    local options = more or {}
    options.size, options.face, options.color = size, face, color
    UI.draw.text(text, x, y, options)
end

-- Who made it. Not with the testing tools: its letters go to their tab, because the game shows only so many.
local function draw_makers(x: number, y: number)
    if not Settings.values.testing_tools then
        words("(by " .. Makers .. ")", x, y, 18, "bold", Look.INK)
    end
end

local function draw_card()
    local draw = UI.draw
    local card = draw.picture("@/assets/panel.png")
    if card ~= nil then
        draw.image(card, CARD_X, CARD_Y, CARD_W, CARD_H)
        draw_makers(LEFT + 312, CARD_Y + 192)
        return
    end
    draw.rect(CARD_X + 16, CARD_Y + 92, 808, 892, Look.INK)
    draw.rect(CARD_X + 24, CARD_Y + 100, 792, 146, Look.YELLOW)
    draw.rect(CARD_X + 24, CARD_Y + 252, 792, 724, Look.CREAM)
    words("GRAND THEFT OXYGEN", LEFT, CARD_Y + 146, 58, "heavy", Look.INK)
    draw_makers(LEFT + 4, CARD_Y + 212)
end

-- The names of the pages, or that of the open group with an arrow back.
local function draw_tabs()
    table.clear(tabs_at)
    if group ~= nil then
        UI.draw.shape("chevron_left", LEFT, TABS_Y + 5, 20, 24, Look.INK)
        local w = UI.draw.measure(group.label, 26, "heavy")
        UI.draw.rect(LEFT + 32, TABS_Y - 4, w + 24, 42, Look.INK)
        words(group.label, LEFT + 44, TABS_Y, 26, "heavy", Look.YELLOW)
        table.insert(tabs_at, { x = LEFT - 12, w = w + 68 })
        return
    end
    local names = Pages.names()
    local apart = if #names > 5 then 26 else 44
    local size = Fit.size(table.concat(names, ""), 26, "heavy", RIGHT - LEFT - apart * (#names - 1))
    local x = LEFT
    for _, name in names do
        local w = UI.draw.measure(name, size, "heavy")
        if name == page then
            UI.draw.rect(x - 12, TABS_Y - 4, w + 24, 42, Look.INK)
        end
        words(name, x, TABS_Y + (26 - size) / 2, size, "heavy", if name == page then Look.YELLOW else Look.INK)
        table.insert(tabs_at, { x = x - apart / 2, w = w + apart, name = name })
        x += w + apart
    end
end

-- Words that end at x, made smaller when they are too wide. Returns how wide they came out.
local function ending_at(text: string, x: number, mid: number, room: number, color: { number }): number
    local size, wide = Fit.size(text, 28, "heavy", room)
    words(text, x, mid - 17 * size / 28, size, "heavy", color, { align = "right" })
    return wide
end

-- Returns where it starts, seen from the left; the label has the room up to there.
local function draw_value(item: Settings.Item, mid: number): number
    local draw = UI.draw
    local value = Settings.values[item.key]
    if item.kind == "number" then
        local min, max = item.min :: number, item.max :: number
        local text = string.format(if value % 1 == 0 then "%d%s" else "%g%s", value, item.unit or "")
        ending_at(text, RIGHT - 12, mid, 106, Look.INK)
        local x = RIGHT - 130 - SLIDER_W
        local filled = (SLIDER_W - 6) * (value - min) / (max - min)
        draw.rect(x, mid - 11, SLIDER_W, 22, Look.INK)
        draw.rect(x + 3, mid - 8, SLIDER_W - 6, 16, Look.SAND)
        draw.rect(x + 3, mid - 8, filled, 16, Look.RED)
        return x
    elseif item.kind == "switch" then
        local x = RIGHT - 82
        draw.rect(x, mid - 17, 70, 34, Look.INK)
        draw.rect(x + 3, mid - 14, 64, 28, if value then Look.TEAL else Look.SAND)
        draw.rect(if value then x + 39 else x + 3, mid - 14, 28, 28, Look.INK)
        draw.rect(if value then x + 42 else x + 3, mid - 14, 25, 28, Look.CREAM)
        return x - 14 - ending_at(if value then "On" else "Off", x - 14, mid, 60, Look.INK)
    elseif item.key == "mode" then
        local w = ending_at(value, RIGHT - 44, mid, VALUE_ROOM - 80, Look.INK)
        draw.shape("tri_down", RIGHT - 36, mid - 8, 26, 16, Look.INK)
        return RIGHT - 44 - w
    elseif item.kind == "choice" then
        local w = ending_at(value, RIGHT - 44, mid, VALUE_ROOM - 80, Look.INK)
        draw.shape("chevron_right", RIGHT - 34, mid - 12, 24, 24, Look.INK)
        draw.shape("chevron_left", RIGHT - 54 - w - 24, mid - 12, 24, 24, Look.INK)
        return RIGHT - 78 - w
    elseif item.kind == "info" then
        return RIGHT - 12 - ending_at((item.text :: () -> string)(), RIGHT - 12, mid, VALUE_ROOM, Look.BLUE)
    end
    return RIGHT
end

local function draw_row(row: Pages.Row, y: number, chosen: boolean, at: number?)
    local draw = UI.draw
    local mid = y + ROW_H / 2
    if row.kind == "heading" then
        words(row.label, LEFT + 4, mid - 10, 26, "heavy", Look.BLUE)
        draw.rect(LEFT, y + ROW_H - 8, RIGHT - LEFT, 3, Look.BLUE)
        return
    end
    if chosen then
        draw.rect(LEFT - 14, y, RIGHT - LEFT + 28, ROW_H, Look.INK)
        draw.rect(LEFT - 10, y + 4, RIGHT - LEFT + 20, ROW_H - 8, Look.YELLOW)
    end
    local label = Pages.label(row)
    local ends = RIGHT
    if row.item ~= nil then
        ends = draw_value(row.item, mid)
        if at ~= nil then
            values_at[at] = ends
        end
    elseif row.kind == "group" then
        draw.shape("chevron_right", RIGHT - 34, mid - 12, 24, 24, Look.INK)
        ends = RIGHT - 44 - ending_at(if row.count == 0 then "" else tostring(row.count), RIGHT - 44, mid, 80, Look.INK)
    elseif sure_left > 0 then
        ends = RIGHT - 12 - ending_at("Press again", RIGHT - 12, mid, 300, Look.RED)
    end
    local size = Fit.size(label, 28, "bold", ends - GAP - LEFT - 4)
    words(label, LEFT + 4, mid - 17 * size / 28, size, "bold", Look.INK)
end

local function draw_rows()
    local draw = UI.draw
    for i = first, math.min(#list, first + SHOWN - 1) do
        draw_row(list[i], ROWS_Y + (i - first) * ROW_H, i == selected, i)
    end
    if first > 1 then
        draw.shape("tri_down", CARD_X + 408, ROWS_Y - 16, 24, 14, Look.INK, 180)
    end
    if first + SHOWN - 1 < #list then
        draw.shape("tri_down", CARD_X + 408, ROWS_Y + SHOWN * ROW_H + 2, 24, 14, Look.INK)
    end
    if #list > SHOWN then
        local y, high = bar()
        draw.rect(BAR_X, BAR_TOP, BAR_W, BAR_H, Look.SAND)
        draw.rect(BAR_X, y, BAR_W, high, if dragging then Look.RED else Look.INK)
    end
end

-- The list of modes hangs below its line. The lines it would cover are left out: the game shows only so many letters.
local function draw_modes(at: number)
    local draw = UI.draw
    local y = ROWS_Y
    for i = first, selected do
        draw_row(list[i], y, i == selected)
        y += ROW_H
    end
    local modes = Pages.modes()
    local x = RIGHT - PICK_W
    local high = pick_height(y + 4, #modes)
    draw.rect(x - 4, y, PICK_W + 8, #modes * high + 8, Look.INK)
    draw.rect(x, y + 4, PICK_W, #modes * high, Look.CREAM)
    for i, name in modes do
        local top = y + 4 + (i - 1) * high
        if i == at then
            draw.rect(x, top, PICK_W, high, Look.YELLOW)
        end
        words(name, x + 20, top + (high - 27) / 2, 25, "bold", Look.INK)
    end
end

local SIGNS = { Look.TEAL, Look.BLUE, Look.YELLOW, Look.FIRE, Look.RED }

-- Our own sign for how bloody it is, while that line is picked.
local function draw_sign()
    local level, word = Gore.level()
    if level == nil then
        return
    end
    local draw, middle = UI.draw, SIGN_X + SIGN_W / 2
    draw.rect(SIGN_X, SIGN_Y, SIGN_W, SIGN_H, Look.INK)
    draw.rect(SIGN_X + 7, SIGN_Y + 7, SIGN_W - 14, SIGN_H - 14, Look.CREAM)
    draw.rect(SIGN_X + 7, SIGN_Y + 58, SIGN_W - 14, 88, SIGNS[level])
    words("RATED", middle, SIGN_Y + 18, 28, "heavy", Look.INK, { align = "center" })
    words(string.upper(word), middle, SIGN_Y + 70, 60, "heavy", if SIGNS[level] == Look.YELLOW then Look.INK else Look.CREAM, { align = "center" })
    words("by the GTO", middle, SIGN_Y + 154, 24, "bold", Look.INK, { align = "center" })
    for i = 1, #SIGNS do
        draw.rect(middle - 92 + (i - 1) * 38, SIGN_Y + 194, 32, 14, if i <= level then SIGNS[level] else Look.SAND)
    end
end

function screen:draw(on_top: boolean)
    draw_card()
    draw_tabs()
    local row = list[selected]
    local help = if row ~= nil then Pages.help(row) else ""
    if picking ~= nil then
        draw_modes(picking)
        help = Pages.about(Pages.modes()[picking] or "")
    else
        draw_rows()
        if row ~= nil and row.item ~= nil and row.item.key == "gore" then
            draw_sign()
        end
    end
    words(help, LEFT, HELP_Y, 25, "plain", Look.INK, { wrap = RIGHT - LEFT })
    if on_top then
        local input = UI.input
        local left, right = input.name("tab_left"), input.name("tab_right")
        local inside = picking ~= nil or group ~= nil
        words(if inside then left .. "  back" else left .. " / " .. right .. "  pages", LEFT, HINTS_Y, 22, "heavy", Look.INK)
        words(input.name("back") .. (if inside then "  back" else "  close"), RIGHT, HINTS_Y, 22, "heavy", Look.INK, { align = "right" })
        if not mouse_broke then
            Mouse.draw(UI.draw)
        end
    end
end

function screen:_opened()
    self.is_open = true
    sure_left = 0
    picking, sliding, dragging = nil, nil, false
    Mouse.reset()
    went_there = false
    refresh()
end

function screen:_closed()
    self.is_open = false
end

function screen:open()
    UI.focus(self)
end

-- Call once, after everything has registered its settings.
function Panel.build()
    if UI == nil then
        return
    end
    Pages.build()
    to_top()
    UI.open_with(screen, { pad = OPEN_PAD })
    -- This also takes F7 and LB + RB for the page with all mods, over the first-person view of the runners and the game's own
    -- items (226). Without it other mods still have that page.
    if Settings.values.mods_page then
        UI.register("Grand Theft Oxygen", screen, { desc = "Zombie outbreak that dies out in our air." })
    end
end

-- True while the settings are open, also when something they opened, such as a keyboard, lies over them.
function Panel.is_open(): boolean
    open = UI ~= nil and UI.busy() and (open or UI.is_open(screen))
    return open
end

-- True while the panel, or anything else drawn with the kit, is on screen.
function Panel.busy(): boolean
    return UI ~= nil and UI.busy()
end

-- For add-ons, such as the app on the phone: opens the panel as soon as nothing else is on the screen.
local asked = false
Events.on("open_settings", function()
    asked = true
end)

function Panel.tick(dt: number)
    if UI == nil then
        return
    end
    if Host.key_pressed(Settings.values.panel_key) then
        UI.toggle_open(screen)
        asked = false
    elseif asked and not UI.busy() and not Host.phone_is_out() then -- the list it was asked for in has closed
        asked = false
        UI.toggle_open(screen)
    end
    UI.tick(dt)
end

-- Only what is drawn over the game, without the key that opens the panel.
function Panel.draw(dt: number)
    if UI ~= nil then
        UI.tick(dt)
    end
end

return Panel
