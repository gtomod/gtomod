-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The mod's page in the VISE Menu, built from the settings list, for players whose game does not show our own settings
-- screen. That menu only has buttons and switches, so a number steps through its presets.
--
-- VISE stops a script that does too much in one go, also while it loads, and menu_bridge.luau goes through every text
-- letter by letter. So the page is put together a few lines a frame, and has no help texts: with them it was also too
-- long for VISE, which then showed no page at all.

local Host = require("@/host")
local Settings = require("@/core/settings")

local Menu = {}

local bridge = Host.new_menu()
local next_sync = 0.0
local A_FRAME = 6 -- lines put in, or brought up to date, a frame
-- Tabs that are only in our own screen, because VISE takes about 180 lines.
local LEFT_OUT = { Testing = true, ["Test modes"] = true, Powers = true, Colors = true, Presets = true, Cans = true, Limbs = true }
local LEFT_OUT_ITEMS = { breeze = true, breeze_price = true, breeze_bad = true, breeze_guns = true, breeze_goes = true, breeze_look = true, wounds_no_stop = true, start_healthy = true, karen = true, karen_every = true, karen_crowd = true, karen_draws = true, karen_bites = true, karen_now = true, roam_stakes = true, roam_lose = true, roam_air = true, roam_first = true, roam_zombies = true, roam_clear = true, roam_radius = true, roam_spread = true, roam_clean = true, roam_full = true, guns_drop = true, roam_empties = true, roam_drivers = true, roam_people = true, roam_cars = true, roam_radio = true, roam_haven = true, roam_haven_for = true, roam_keep = true, roam_marks = true, roam_reset = true, goal_words = true, after_win = true, round_win = true, you_win = true, swarm_first = true, swarm_more = true, swarm_every = true, swarm_speed = true, swarm_faster = true, swarm_tougher = true, swarm_ammo = true, swarm_cans = true, zombie_marks = true, god_notice = true, you_reach = true, you_real_skin = true, hospital_bill = true, grab_turns = true, map_colors = true, crowd_bites = true, hold_rest = true, round_bites = true, fan_turn = true, house_with = true, house_planks = true, land = true, land_radius = true, land_air = true, land_fades = true, land_keep = true, land_marks = true, circle_color = true, land_reset = true, you_speed = true, you_drive = true, fan_place = true, fan_up = true, fan_ahead = true, grab_style = true, moves_apart = true, wrestle_seconds = true, grab_close = true, you_skin = true, you_props = true, you_fear = true, you_freeze = true, you_fight = true, people_fear = true, house_way = true, breath_route = true, breath_marks = true, keep_bought = true, bus_sit = true, bus_sit_up = true, bus_sit_in = true, bus_sit_on = true, bus_route = true, bus_seats = true, bus_clear = true, bus_clear_range = true, bus_count = true, bus_words = true, bus_voice = true, chased_saved = true, last_few = true, bodies_go = true, bodies_stay = true, medics = true, get_up = true, profile_kept = true, can_chance = true, health_bars = true, hold_way = true, menu_mouse = true, menu_mouse_speed = true, menu_mouse_flip = true, menu_view = true, struggle_button = true, menu_wheel = true, mini_share = true, mini_unique = true, grab_holds = true, hold_seconds = true, armor_strength = true, adrenaline_seconds = true, round_start = true, price_late = true, struggle_key = true, struggle_presses = true, tackles = true, tackle_rest = true, real_hits = true, blood_spray = true, head_shots = true, head_shots_evolved = true }

local page: any = nil
local to_add: { Settings.Item } = {}
local stale: { Settings.Item } = {} -- changed, but not on the page yet
local waits: { [string]: boolean } = {} -- the keys of those

local function value_text(item: Settings.Item): string
    local value = Settings.values[item.key]
    local shown = if item.kind == "number" then string.format("%d%s", value, item.unit or "") else value
    return Settings.label(item) .. ": " .. shown
end

local function next_preset(item: Settings.Item): number
    local presets = item.presets or { item.min :: number, item.max :: number }
    for _, preset in presets do
        if preset > Settings.values[item.key] then
            return preset
        end
    end
    return presets[1]
end

local function changed(item: Settings.Item)
    if not waits[item.key] then
        waits[item.key] = true
        table.insert(stale, item)
    end
end

local function add(item: Settings.Item)
    local key = item.key
    if item.kind == "action" then
        -- This menu's own labels are not redrawn as things change, so the start button names both.
        local label = if key == "toggle" then "Start or end the outbreak" else Settings.label(item)
        page:add_action(key, label, "", item.run)
        return
    elseif item.kind == "switch" then
        page:add_toggle(key, Settings.label(item), "", Settings.values[key], function(on)
            Settings.set(key, on)
        end)
    elseif item.kind == "number" or item.kind == "choice" then
        page:add_action(key, value_text(item), "", function()
            if item.kind == "number" then
                Settings.set(key, next_preset(item))
            else
                local options = item.options :: { string }
                Settings.set(key, options[(table.find(options, Settings.values[key]) or 0) % #options + 1])
            end
        end)
    else
        return
    end
    Settings.on_change(key, function()
        changed(item)
    end)
end

-- Call once, after everything has registered its settings. The lines follow in Menu.tick.
function Menu.build()
    page = bridge:add_menu("grand_theft_oxygen", "Grand Theft Oxygen", "Zombie outbreak that dies out in our air.")
    page:add_action("reset", "Reset all settings", "", Settings.reset)
    for _, item in Settings.items do
        if not LEFT_OUT[item.tab] and not LEFT_OUT_ITEMS[item.key] then
            table.insert(to_add, item)
        end
    end
end

function Menu.tick(now: number)
    for _ = 1, math.min(A_FRAME, #to_add) do
        add(table.remove(to_add, 1) :: Settings.Item)
    end
    if #to_add > 0 then
        return
    end
    for _ = 1, math.min(A_FRAME, #stale) do
        local item = table.remove(stale, 1) :: Settings.Item
        waits[item.key] = nil
        if item.kind == "switch" then
            page:set_toggle(item.key, Settings.values[item.key])
        else
            page:set_label(item.key, value_text(item))
        end
    end
    bridge:poll()
    if bridge:is_dirty() and now >= next_sync then
        next_sync = now + 0.25
        bridge:sync(false)
    end
end

return Menu
