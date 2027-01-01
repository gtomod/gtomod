-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Grand Theft Oxygen: the game modes, in the order the panel offers them. The names can be changed here
-- at any time; the first one is what a new player gets.
--
-- To add one, put its file in the modes folder and give it a line here. The file returns a table:
--
--   rules    what it puts in place of the settings, by key; see core/rules.luau (optional)
--   start    runs when it begins, with your ped
--   scanned  runs about once a second, with your ped, after Zombies.people() has been refreshed (optional)
--   thought  runs four times a second, with your ped, after the zombies have moved (optional)
--   stop     runs when it is over, however it ended (optional)
--   alone    true: no unlocked friend comes along (optional)
--   status   a few words for the panel
--   goal     what you have to do to win, in a few words; shown large when it begins (optional)
--   card     the small scorecard: { title = "Round 3", stats = { { "Points", 400 }, ... } }, up to four
--   result   the big one at the end, or nil for none (optional):
--            { title, line, stats (up to eight), best (words), new_best (true or false) }
--
-- `about` says what the mode is, in one line, for the panel; {round_win} there is the value of that setting. A line can also have `daily`: false keeps the mode out of the daily challenge, and a list of keys from
-- mutators.luau says which of those go with it there.
--
-- `length` and `saved` stand before that line: how long a game of it goes on, and what of it stays for the next one (nothing when
-- it is left out). `group` is where the menu and the phone have it, and `place` its place there when that is not its place here.
--
-- core/score.luau counts kills, headshots, rescues and time for all of them, and keeps best scores.
-- Events.fire("gain", "+100  kill") pops up over the small card.
--
-- A mode ends itself with Outbreak.finish("what to tell the player").

return {
    { name = "Outbreak", length = "Quick", group = "Survive", about = "Stop an outbreak before too many people are lost.", load = function() return require("@/core/joined_modes")("modes/outbreak") end },
    { name = "Rounds", length = "Medium", group = "Survive", about = "Clear round {round_win} to win. Kills earn points for Bob's shop.", load = function() return require("@/core/joined_modes")("modes/rounds") end },
    { name = "Swarm", length = "Quick", group = "Survive", about = "They rush you and never stop. See how long you last.", load = function() return require("@/core/joined_modes")("modes/swarm") end },
    { name = "Play as the zombie", length = "Medium", saved = "your land is saved", group = "Free play", about = "Bite people before the air gets you. Own {you_win}% of a district to win.", daily = { "big_heads", "moon_gravity", "poppers", "night_shift", "storm", "no_warning" }, load = function() return require("@/core/joined_modes")("modes/zombie") end },
    { name = "Scavenger hunt", length = "Medium", group = "Missions", place = 7.5, about = "Follow the clues to the first zombie and take it down.", load = function() return require("@/core/joined_base")("modes/hunt") end },
    { name = "Last Breath", length = "Quick", group = "Survive", about = "The air is bad all over town. Get to {breath_pockets} pockets of fresh air to win.", load = function() return require("@/core/joined_base")("modes/last_breath") end },
    { name = "Escort", length = "Medium", group = "Missions", about = "Help Dr. Gale Force make the cure and set it free.", daily = false, load = function() return require("@/core/joined_modes")("modes/escort") end },
    { name = "Clean-Up Crew", length = "Medium", group = "Missions", about = "Drive a van with a giant fan and blow out {crew_goal} outbreaks.", daily = { "big_heads", "poppers", "storm", "night_shift", "runners", "no_warning" }, load = function() return require("@/core/joined_base")("modes/cleanup") end },
    { name = "Safehouse", length = "Quick", group = "Survive", about = "Board up a building and hold it for {house_nights} nights.", daily = { "big_heads", "moon_gravity", "poppers", "coffee", "storm", "runners", "hardy", "head_only" }, load = function() return require("@/core/joined_base")("modes/safehouse") end },
    { name = "Holdout", length = "Long", saved = "your base is saved", group = "Survive", about = "A base of your own that stays. Build it up, hold it at night, clean the air.", daily = false, load = function() return require("@/core/joined_base")("modes/holdout_rows") end },
    { name = "Last Bus Out", length = "Medium", group = "Missions", about = "Pick people up and get them out. One may be infected.", daily = { "big_heads", "moon_gravity", "poppers", "coffee", "storm", "night_shift", "runners", "hardy" }, load = function() return require("@/core/joined_modes")("modes/last_bus") end },
    { name = "Take Back Leonida", length = "Long", saved = "zombie land is saved", group = "Free play", place = 1, about = "Zombies take land with every bite. Clear it, place by place.", daily = false, load = function() return require("@/core/joined_modes")("modes/free_roam") end },
    -- For trying things out. Take this line out for a version without it.
    { name = "Testing", about = "For trying things out. The buttons are on the Testing page.", daily = false, load = function() return require("@/core/joined_modes")("modes/testing") end },
}
