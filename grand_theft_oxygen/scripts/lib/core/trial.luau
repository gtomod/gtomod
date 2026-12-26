-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Test runs: any mode, started at any point, with short timers and nothing that counts for good. And the guided
-- test, which sets up one thing after the other, asks whether it worked, and writes the answers down.
--
-- What there is to jump to comes from each mode, in `trial`:
--
--   settings  what a test run puts in place of the player's own settings, by key
--   steps     a list of:
--               name   for the panel, and for trial_checks.luau
--               run    (player, try): sets it up. It is called again and again, with try 1, 2, 3 and so on,
--                      until it returns true; or false and why it cannot be done. Travel is waited for
--               needs  the name of the step that has to come before it (optional)
--               have   () whether that one is not needed, because the game is past it (optional)
--   win, lose (player): end it that way (optional)
--
-- The questions are in trial_checks.luau.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/rules")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")
local Stage = require("@/ui/stage")
local Travel = require("@/core/joined_2")("core/travel")
local UseKey = require("@/core/joined_2")("core/use_key")
local Zombies = require("@/core/zombies")

local Trial = {}

Trial.version = require("@/version").number -- goes on the report. What did not work in an older version is asked again

local TAB = "Test modes"
local START, WIN, LOSE = "From the start", "Win it", "Lose it"
local EVERYTHING = "Everything"
local THINK_EVERY = 0.25
local TOO_LONG = 40.0 -- seconds for one step
local WAITS = 10.0 -- seconds until it says what it is waiting for
local CARD_X, CARD_Y, CARD_W, CARD_H = 24, 124, 660, 214

export type Step = {
    name: string,
    run: (string, number) -> (boolean?, string?),
    needs: string?,
    have: (() -> boolean)?,
}
type Check = { group: string, mode: string?, stage: string?, ask: string, id: string }

local cfg = Settings.values
local kit = Host.screens

local on = false -- a test run is going on
local wanted: string? = nil -- the mode that is about to start as one
local queue: { Step } = {} -- what is still to be set up
local tries = 0
local told = false
local since = 0.0 -- when the step at hand began
local problem: string? = nil -- why the last one could not be set up
local last_step = 0 -- its number among the steps of the mode
local next_think = 0.0
local again = 0 -- how often the last one was tried once more

local checks: { Check } = {}
local groups: { string } = {}
type Answer = { says: string, about: string?, version: number? }
local answers: { [string]: Answer } = {}
local older: { [string]: Answer } = {} -- what did not work or was skipped before an update, until it is asked again
local guide: { list: { Check }, at: number, asking: boolean }? = nil

local function name_of(): string?
    local mode = Outbreak.mode :: any
    return if on and mode ~= nil and Outbreak.phase ~= "off" then mode.name else nil
end

local function trial_of(name: string): any
    local mode = Outbreak.called(name)
    return if mode ~= nil then mode.trial else nil
end

-- Jumping ------------------------------------------------------------------------------------------------

local function find_step(trial: any, name: string): (Step?, number)
    if name == WIN or name == LOSE then
        local ending = if name == WIN then trial.win else trial.lose
        if ending == nil then
            return nil, 0
        end
        return {
            name = name,
            run = function(player, try)
                if try == 1 then
                    if Outbreak.phase ~= "off" then
                        Outbreak.phase = "active" -- or there would be no scorecard
                    end
                    ending(player)
                end
                return Outbreak.phase == "off"
            end,
        },
            0
    end
    for i, step in trial.steps do
        if step.name == name then
            return step, i
        end
    end
    return nil, 0
end

local function set_up(mode: string, stage: string?)
    table.clear(queue)
    tries, since, problem = 0, Game.now, nil
    local trial = trial_of(mode)
    if trial == nil or stage == nil or stage == START then
        return
    end
    local step, number = find_step(trial, stage)
    last_step = if number > 0 then number else last_step
    while step ~= nil do
        table.insert(queue, 1, step)
        step = if step.needs ~= nil then (find_step(trial, step.needs)) else nil
    end
end

-- Goes to this point of a mode. A test run of the same mode that is going on carries on from where it is.
function Trial.go(mode: string, stage: string?)
    if name_of() ~= mode or stage == nil or stage == START then
        wanted = mode
        last_step = 0
        Outbreak.play(mode)
    end
    set_up(mode, stage)
end

-- The one after the last one.
function Trial.next()
    local name = name_of()
    local trial = if name ~= nil then trial_of(name) else nil
    if name == nil or trial == nil then
        Notices.say("Start a test run first")
        return
    end
    if problem == nil or again >= 2 then
        again = 0
    else
        again += 1
    end
    local step = trial.steps[if again > 0 then math.max(1, last_step) else last_step + 1]
    if step == nil then
        Notices.say("That was the last stage. Pick Win it or Lose it to see the end")
        return
    end
    Notices.say((if again > 0 then "Once more: " else "Next: ") .. step.name)
    Trial.go(name, step.name)
end

local function hold_rules()
    Rules.force(if on and cfg.test_safe then { bite_damage = 0, harmless = true } else {})
end

Events.on("starting", function()
    local mode = Outbreak.mode :: any
    on = wanted ~= nil and mode ~= nil and mode.name == wanted
    wanted = nil
    Score.practice = on
    if on then
        since = Game.now
        local trial = trial_of(mode.name)
        Settings.fix(if cfg.test_short and trial ~= nil then trial.settings or {} else {})
        hold_rules()
        Host.log("this is a test run")
    end
end)
local function release()
    if on then
        on = false
        Settings.fix({})
        hold_rules()
    end
end
Events.on("ended", release)
Events.on("unload", release)
Events.on("result", function(result)
    result.practice = Score.practice
    if Score.practice then
        result.stays = 40 -- time enough to answer a question about it
    end
end)

local function fail(why: string)
    problem = why
    table.clear(queue)
    Host.log("test: not set up: " .. why)
    if guide == nil then
        Notices.say(why)
    end
end

-- One go at the step at hand.
local function work(player: string)
    local step = queue[1]
    if step == nil or wanted ~= nil or Travel.busy() then
        return
    elseif Outbreak.phase == "off" and step.name ~= WIN and step.name ~= LOSE then
        fail("The mode ended before that")
        return
    end
    if tries == 0 then
        since, told = Game.now, false
        if #queue > 1 and step.have ~= nil and step.have() then
            table.remove(queue, 1)
            return
        end
    end
    tries += 1
    local ran, done, why = pcall(step.run, player, tries)
    if not ran then
        fail("Something went wrong: " .. tostring(done))
    elseif done then
        Host.log("test: " .. step.name)
        table.remove(queue, 1)
        tries = 0
    elseif why ~= nil then
        fail(why)
    elseif Game.now - since > WAITS and not told then
        told = true
        Notices.say("Still waiting for somebody to turn up. It goes faster where people are")
    elseif Game.now - since > TOO_LONG then
        fail(step.name .. " took too long")
    end
end

-- The guided test ------------------------------------------------------------------------------------------

local function id_of(group: string, stage: string?, ask: string): string
    return string.format("%s / %s / %s", group, stage or START, string.sub(ask, 1, 24))
end

local function save()
    Host.save("trial_answers", { version = Trial.version, answers = answers, older = older })
end

local function count(says: string): number
    local n = 0
    for _, check in checks do
        local answer = answers[check.id]
        n += if answer ~= nil and answer.says == says then 1 else 0
    end
    return n
end

-- What was going on, for the report.
local function facts(): string
    local mode = Outbreak.mode :: any
    local words = if mode == nil or Outbreak.phase == "off" then "not running" else string.format("%s: %s, %d zombies", mode.name, mode.status(), #Zombies.list)
    local x, y, z = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if x ~= nil then
        words ..= string.format(", at %.0f %.0f %.0f", x, y, z)
    end
    return if problem ~= nil then words .. ", not set up: " .. problem else words
end

local function characters(): string
    local here, missing = 0, {}
    for _, name in Outbreak.called("Testing").trial.characters do
        for _, model in { Kinds.model_for(name), Kinds.model_for(name .. " Real") } do
            if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
                here += 1
            else
                table.insert(missing, model)
            end
        end
    end
    return string.format("characters: %d in the game%s", here, if #missing > 0 then ", missing " .. table.concat(missing, ", ") else "")
end

-- Writes every answer to vise.log and shows how it went.
function Trial.report()
    local yes, no, skipped = count("yes"), count("no"), count("skipped")
    Host.log(string.format("===== TEST REPORT, version %d =====", Trial.version))
    Host.log(string.format("report: %d yes, %d no, %d skipped, %d not asked yet", yes, no, skipped, #checks - yes - no - skipped))
    if Outbreak.called("Testing") ~= nil then
        Host.log("report: " .. characters())
    end
    local wrong = {}
    for _, says in { "no", "skipped", "yes" } do
        for _, check in checks do
            local answer = answers[check.id]
            if answer ~= nil and answer.says == says then
                Host.log(string.format("report: %s%s | %s | %s | %s%s", string.upper(says), if answer.version ~= Trial.version then " (version " .. tostring(answer.version) .. ")" else "", check.group, check.stage or START, check.ask, if answer.about ~= nil then " | " .. answer.about else ""))
                if says == "no" and wrong[#wrong] ~= check.group then
                    table.insert(wrong, check.group)
                end
            end
        end
    end
    for _, check in checks do
        local answer = older[check.id]
        if answer ~= nil then
            Host.log(string.format("report: %s in version %s, not asked again yet | %s | %s | %s%s", string.upper(answer.says), tostring(answer.version), check.group, check.stage or START, check.ask, if answer.about ~= nil then " | " .. answer.about else ""))
        end
    end
    Host.log("===== END OF THE REPORT =====")
    local stats: { any } = { { "It works", yes }, { "It does not", no }, { "Skipped", skipped }, { "Not asked yet", #checks - yes - no - skipped } }
    for i = 1, math.min(4, #wrong) do
        table.insert(stats, { "Look at", wrong[i] })
    end
    Events.fire("show_card", { title = "Test report", line = "All of it is in vise.log", stats = stats, best_label = "", best = "Now send vise.log", new_best = false, stays = 30, again = true })
end

local function ask_next()
    local g = guide :: any
    g.at += 1
    g.asking = false
    local check = g.list[g.at]
    if check == nil then
        guide = nil
        if on then
            Outbreak.finish("That was the last question. Thank you")
        end
        Trial.report()
        return
    end
    if check.mode ~= nil then
        if name_of() == check.mode and (check.stage == nil or check.stage == START) then
            set_up(check.mode, nil) -- it is on already
        else
            Trial.go(check.mode, check.stage)
        end
    else
        table.clear(queue)
        problem = nil
    end
end

local function answer(says: string)
    local g = guide :: any
    local check: Check = g.list[g.at]
    answers[check.id] = { says = says, about = if says == "yes" and problem == nil then nil else facts(), version = Trial.version }
    older[check.id] = nil
    Host.log(string.format("test: %s | %s | %s | %s", string.upper(says), check.group, check.stage or START, facts()))
    save()
    ask_next()
end

function Trial.guide()
    if guide ~= nil then
        guide = nil
        Notices.say("The guided test has stopped. Start it again to go on from here")
        return
    end
    local list = {}
    for _, check in checks do
        if answers[check.id] == nil and (cfg.guide_what == EVERYTHING or cfg.guide_what == check.group) then
            table.insert(list, check)
        end
    end
    if #list == 0 then
        Notices.say("Every question here has an answer. Start over to ask them again")
        return
    end
    guide = { list = list, at = 0, asking = false }
    ask_next()
end

function Trial.forget()
    for _, check in checks do
        if cfg.guide_what == EVERYTHING or cfg.guide_what == check.group then
            answers[check.id] = nil
            older[check.id] = nil
        end
    end
    save()
    Notices.say("Answers cleared: " .. cfg.guide_what)
end

Events.on("tick", function()
    if (guide ~= nil or on) and (kit == nil or not kit.busy()) then
        local g = guide
        if g ~= nil and g.asking then
            local says = if Host.key_pressed(cfg.yes_key) then "yes" elseif Host.key_pressed(cfg.answer_no_key) then "no" elseif Host.key_pressed(cfg.answer_skip_key) then "skipped" else nil
            if says ~= nil then
                answer(says)
                return
            end
        elseif g == nil and Host.key_pressed(cfg.answer_skip_key) then
            Trial.next()
        end
    end
    if Game.now < next_think then
        return
    end
    next_think = Game.now + THINK_EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    work(player)
    local g = guide
    if g ~= nil and not g.asking and #queue == 0 and wanted == nil and not Travel.busy() then
        g.asking = true
    end
end)

if kit ~= nil then
    Stage.hud(function()
        Stage.card_ends = 0
        if kit.busy() or (guide == nil and not on) then
            return
        end
        local g = guide
        if g == nil then
            kit.draw.rect(CARD_X, CARD_Y, 300, 36, Look.INK)
            kit.draw.text(if #queue > 0 then "TEST: getting there" else "TEST RUN   " .. cfg.answer_skip_key .. " next stage", CARD_X + 14, CARD_Y + 6, { size = 20, face = "bold", color = Look.CREAM })
            return
        end
        local check = g.list[g.at]
        if check == nil then
            return
        end
        Stage.card_ends = CARD_Y + CARD_H
        kit.draw.rect(CARD_X, CARD_Y, CARD_W, CARD_H, Look.INK)
        kit.draw.rect(CARD_X + 6, CARD_Y + 6, CARD_W - 12, CARD_H - 12, Look.CREAM)
        kit.draw.text(string.format("%s, %d of %d", check.group, g.at, #g.list), CARD_X + 24, CARD_Y + 18, { size = 22, face = "heavy", color = Look.RED })
        kit.draw.text(if g.asking then (string.gsub(check.ask, "{do it}", UseKey.name())) else "Getting it ready", CARD_X + 24, CARD_Y + 50, { size = 25, face = "bold", color = Look.INK, wrap = CARD_W - 48 })
        if g.asking then
            kit.draw.text(string.format("%s yes   %s no   %s skip", cfg.yes_key, cfg.answer_no_key, cfg.answer_skip_key), CARD_X + 24, CARD_Y + CARD_H - 48, { size = 26, face = "heavy", color = Look.TEAL })
            if problem ~= nil then
                kit.draw.text("not set up", CARD_X + CARD_W - 24, CARD_Y + CARD_H - 44, { size = 20, face = "bold", color = Look.RED, align = "right" })
            end
        end
    end)
end

-- Whether there is still something being set up.
function Trial.busy(): boolean
    return #queue > 0 or wanted ~= nil or Travel.busy()
end

-- Whether a guided test is on, and what it asks now.
function Trial.asking(): any
    local g = guide
    return if g ~= nil and g.asking then g.list[g.at] else nil
end

-- The panel ------------------------------------------------------------------------------------------------

-- Puts what there is to jump to in the picked mode in the list.
local function list_stages(options: { string })
    table.clear(options)
    table.insert(options, START)
    local trial = trial_of(cfg.test_mode)
    if trial ~= nil then
        for _, step in trial.steps do
            table.insert(options, step.name)
        end
        for _, ending in { WIN, LOSE } do
            if (if ending == WIN then trial.win else trial.lose) ~= nil then
                table.insert(options, ending)
            end
        end
    end
end

-- Takes the answers from an earlier session. After an update, what worked stays answered, and the rest is asked
-- again.
function Trial.recall(saved: any)
    for _, list in if type(saved) == "table" then { saved.older or {}, saved.answers or {} } else {} do
        for id, answer in list do
            if type(answer) == "table" and type(answer.says) == "string" then
                answer.version = answer.version or saved.version
                if answer.version == Trial.version or answer.says == "yes" then
                    answers[id] = answer
                else
                    older[id] = answer
                end
            end
        end
    end
end

local function read_checks()
    local fine, listed = pcall(require, "@/trial_checks")
    local list = if fine and type(listed) == "table" then listed :: any else {}
    if not fine then
        Host.problem("trial_checks.luau is broken: " .. tostring(listed))
    end
    local testing = Outbreak.called("Testing")
    local all = if testing ~= nil then table.clone(testing.trial.checks) else {}
    table.move(list, 1, #list, #all + 1, all)
    for _, entry in all :: any do
        local check: Check = { group = entry.group, mode = entry.mode, stage = entry.stage, ask = entry.ask, id = id_of(entry.group, entry.stage, entry.ask) }
        if check.mode ~= nil and Outbreak.called(check.mode) == nil then
            continue
        end
        table.insert(checks, check)
        if not table.find(groups, check.group) then
            table.insert(groups, check.group)
        end
    end
    Trial.recall(Host.load("trial_answers"))
end

-- Call once, after the modes have loaded.
function Trial.build()
    read_checks()
    local names = {}
    for _, entry in Outbreak.modes do
        if trial_of(entry.name) ~= nil and entry.name ~= "Testing" then
            table.insert(names, entry.name)
        end
    end
    if #names == 0 then
        return
    end
    local what = table.clone(groups)
    table.insert(what, 1, EVERYTHING)
    Settings.action({
        tab = TAB,
        key = "guide_start",
        label = function()
            return if guide == nil then "Guided test" else "Stop the guided test"
        end,
        help = "Sets up one thing after the other and asks if it works. You can stop at any time and go on later.",
        run = Trial.guide,
        closes = true,
    })
    Settings.choice({ tab = TAB, key = "guide_what", label = "Questions about", help = "What the guided test goes through.", default = EVERYTHING, options = what })
    Settings.info({
        tab = TAB,
        key = "guide_done",
        label = "Answered",
        help = "Kept until you start over, also when you close the game.",
        has_help = true,
        text = function()
            return string.format("%d of %d, %d no", count("yes") + count("no") + count("skipped"), #checks, count("no"))
        end,
    })
    Settings.action({ tab = TAB, key = "guide_report", label = "Write the report", help = "Puts all your answers in vise.log, next to the game. Send that file.", run = Trial.report, closes = true })
    Settings.choice({ tab = TAB, key = "test_mode", label = "Mode", help = "For a test run of your own. Nothing in it counts for best scores or unlocks.", default = names[1], options = names })
    local options = { START }
    Settings.choice({ tab = TAB, key = "test_stage", label = "Go to", help = "Where in that mode. The way there is skipped.", default = START, options = options })
    Settings.action({
        tab = TAB,
        key = "test_go",
        label = "Go there",
        help = "Starts the mode when it is not on yet. In a test run, the skip key goes to the next stage.",
        run = function()
            Trial.go(cfg.test_mode, cfg.test_stage)
        end,
        closes = true,
    })
    Settings.switch({ tab = TAB, key = "test_short", label = "Short distances and timers", help = "Off uses your own settings. From the next start.", default = true })
    Settings.switch({ tab = TAB, key = "test_safe", label = "Nothing bites through", help = "Bites and powers do not hurt you, or whoever is with you, in a test run.", default = true })
    Settings.action({ tab = TAB, key = "guide_forget", label = "Start over", help = "Forgets the answers about what is picked above.", run = Trial.forget })
    Settings.choice({ tab = "Keys", key = "yes_key", label = "Test: it works", help = "Only while the guided test asks you something.", default = "Y", options = { "Y", "U", "J" } })
    -- These two got new names in version 27: N and K were saved as their old defaults, and those are the horn and a camera key.
    Settings.choice({ tab = "Keys", key = "answer_no_key", label = "Test: it does not", help = "Only while the guided test asks you something.", default = "P", options = { "P", "L", "N" } })
    Settings.choice({ tab = "Keys", key = "answer_skip_key", label = "Test: skip", help = "Skips a question. In a test run of your own it goes to the next stage.", default = "O", options = { "O", "I", "K" } })
    list_stages(options)
    Settings.on_change("test_mode", function()
        Settings.set("test_stage", START)
        list_stages(options)
    end)
    Settings.on_change("test_safe", hold_rules)
end

return Trial
