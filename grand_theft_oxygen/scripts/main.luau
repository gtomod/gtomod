-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Grand Theft Oxygen: an open-world zombie outbreak for GTA VI (needs VISE 0.9.5 or newer).
--
-- A few people near you turn. They hunt whoever is closest, you included. Some of the people
-- they catch turn too. Human air is poison to them, as it was to the Martians in War of the
-- Worlds: every zombie weakens with each breath and drops dead when its time runs out, so an
-- outbreak burns itself out instead of emptying the map. One that lasts long enough evolves, and
-- then the air takes it as well.
--
-- HOME starts the mode picked in the settings, and HOME again ends it. END opens the settings, where
-- both keys can be changed too.
--
--   lib/kinds.luau    the kinds of zombie; add one here
--   lib/addons.luau   the add-ons; add one here
--   lib/modes.luau    the game modes; add one here
--   lib/host.luau     everything that talks to VISE
--   lib/version.luau  the number of this version
--   lib/core/         the zombies, and what the modes share
--   lib/ui/           the settings panel, the VISE Menu page and messages
--
-- docs/ADDONS.md in the project explains how to add something new.

local Host = require("@/host")
local History = require("@/core/joined")("core/history") -- first, so that it sees every line
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Grab = require("@/core/joined_extras_2")("core/grab")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Pause = require("@/core/joined_2")("core/pause")
local Photo = require("@/core/joined_tricks")("core/photo")
local Gore = require("@/core/joined")("core/gore")
local Presets = require("@/core/joined_screens")("core/presets")
local Power: any = nil -- last, once all the settings are in
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Trial = require("@/core/joined_tricks")("core/trial")
local Zombies = require("@/core/zombies")
local Menu = require("@/core/joined_screens")("ui/menu")
local Mouse = require("@/core/joined_screens")("ui/mouse")
local Moves = require("@/core/joined_screens")("core/moves")
local Notices = require("@/core/joined_base")("ui/notices")
local Panel = require("@/core/joined_base")("ui/panel")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local View = require("@/core/joined_2")("core/view")

local FIGHT_NEAR = 6.0 -- metres; with a zombie this close you can hit out while the shop is open

Host.log(string.format("Grand Theft Oxygen version %d%s, VISE %s", require("@/version").number, require("@/version").letter, Host.vise_version()))

local ok, addons = pcall(require, "@/addons")
if not ok or type(addons) ~= "table" then
    Host.problem("addons.luau is broken, so no add-ons loaded: " .. tostring(addons))
    addons = {}
end
for _, addon in addons do
    local loaded, problem = pcall(addon.load)
    if not loaded then
        Host.problem(string.format("add-on '%s' did not load: %s", tostring(addon.name), tostring(problem)))
    end
end

Outbreak.load_modes()
Power = require("@/core/joined_extras_2")("core/power")
Trial.build()
Presets.build()
Gore.build()
Menu.build()
Panel.build()

-- Two parts that VISE counts and stops separately, so that the zombies can never take the menu down with them.
Host.every_frame("menu", function(dt: number)
    Host.new_frame()
    History.tick(dt)
    Settings.tick(dt)
    Host.flush()
    if Power.runs() then
        Moves.watch()
        Host.keep_ears()
        Sounds.tick()
    end
    if Host.game_ready() then
        Pause.no_phone(Panel.is_open() or Photo.on() or Shop.is_open())
    end
    if Photo.on() then -- the world stands still, and so does our clock
        Pause.shopping(false, false)
        if Host.game_ready() then
            Pause.stand_still()
            Photo.tick()
            Puffs.tick()
            Panel.draw(dt)
        end
        if Game.together() then -- but not for your friends: the world and the clock go on
            Game.now += math.clamp(dt, 0.0, 0.25)
        end
        return
    end
    local left, up = View.tick(Panel.is_open())
    if Panel.is_open() then
        Mouse.sample(left, up)
    end
    if Pause.on() then -- the settings are open: only they go on
        local real = Pause.tick(Panel.is_open())
        if Host.game_ready() and Pause.on() then
            Panel.tick(real)
            if not Panel.is_open() then
                Pause.release()
            end
            return
        end
    end
    local step = math.clamp(dt, 0.0, 0.25)
    Game.now += step
    Notices.tick(step)
    if Power.runs() then
        Grab.watch()
        if Host.key_pressed(Settings.values.start_key) then
            Outbreak.toggle()
        end
    end
    if not Host.game_ready() then
        return
    end
    if Power.runs() then
        Photo.listen()
    end
    Menu.tick(Game.now)
    Panel.tick(dt)
    Pause.tick(Panel.is_open())
    local shopping = Shop.is_open()
    Pause.shopping(shopping, shopping and Zombies.any_near(FIGHT_NEAR))
end, function()
    View.release()
    Pause.shopping(false, false)
    Pause.release()
    Events.stopped()
end)

Host.every_frame("zombies", function(dt: number)
    Pause.watch()
    View.watch()
    Moves.watch()
    if (Photo.on() and not Game.together()) or Pause.on() or not Host.game_ready() then
        return
    end
    local step = math.clamp(dt, 0.0, 0.25)
    if Power.tick(step) then
        Outbreak.tick(step)
        Puffs.tick()
    end
end, Outbreak.stopped)
Host.add_later(2)

Host.on_draw(function()
    if Panel.busy() or Photo.on() then
        return -- this text would sit on top of the panel
    end
    Notices.draw()
    if Power.runs() then
        Events.fire("draw")
    end
end)

Host.on_unload(function()
    Zombies.clear(true)
    Events.fire("unload")
    History.save()
    Host.flush()
end, true)

Host.log(Settings.summary())
Host.log("ready, press " .. Settings.values.start_key .. " to start an outbreak")
