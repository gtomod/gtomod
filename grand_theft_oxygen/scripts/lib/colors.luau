-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Grand Theft Oxygen: the colors zombies can have before they evolve. To add one, give it a line here.
--
--   name    one word; each one needs its own
--   title   what the panel calls it
--   help    one line for the panel
--   tip     what the game says when the first one shows up
--   share   how many of them there are, compared with the others. It is only the default, the player can change it
--   skin    the light cast over them, and what their skin will be: red, green and blue from 0 to 255
--   pale, deep   their breath, with all their air and nearly without
--
-- and what makes it different. Everything is optional:
--
--   traits  multiplies what every zombie has: speed, health, bite, spread (how often its victims turn) and lasts
--           (how long the air takes)
--   worth   points for killing it, on top of the usual
--   load    a file in the colors folder with its trick. It returns a table with any of: start(z), hit(z),
--           frame(z), which runs a few times a second. It can put its own things in z.trick.

return {
    {
        name = "Green",
        title = "Green runner",
        help = "Fast, and more of its victims turn. Goes down easily, and the air gets it soon.",
        tip = "Green ones are fast and spread it, but the air gets them soon",
        share = 35,
        skin = { 70, 255, 60 },
        pale = { 150, 232, 120 },
        deep = { 62, 190, 52 },
        traits = { speed = 1.25, health = 0.6, spread = 1.6, lasts = 0.8 },
    },
    {
        name = "Purple",
        title = "Purple brute",
        help = "Slow and tough, bites hard, and lasts longer in the air.",
        tip = "Purple ones are slow, but tough. Stay out of their reach",
        share = 25,
        skin = { 175, 40, 255 },
        pale = { 178, 120, 232 },
        deep = { 146, 58, 220 },
        traits = { speed = 0.8, health = 1.8, bite = 1.6, lasts = 1.35 },
    },
    {
        name = "Blue",
        title = "Blue breath holder",
        help = "The air hardly touches it, so somebody has to kill it.",
        tip = "Blue ones hold their breath. Don't wait for the air",
        share = 10,
        skin = { 40, 110, 255 },
        pale = { 150, 190, 245 },
        deep = { 50, 100, 225 },
        traits = { health = 0.9, lasts = 4 },
    },
    {
        name = "Red",
        title = "Red hothead",
        help = "Gets faster every time you hit it, so finish it quickly.",
        tip = "Red ones get faster with every hit. Finish them quickly",
        share = 15,
        skin = { 255, 40, 30 },
        pale = { 240, 150, 130 },
        deep = { 225, 50, 40 },
        traits = { health = 1.3, bite = 1.2 },
        load = function() return require("@/core/joined_tricks")("colors/hothead") end,
    },
    {
        name = "Gray",
        title = "Gray sleeper",
        help = "Looks and walks like anybody, until it is right next to someone.",
        tip = "Gray ones look like anybody, until they are next to you",
        share = 10,
        skin = { 190, 200, 210 },
        pale = { 205, 205, 210 },
        deep = { 130, 132, 140 },
        traits = { speed = 0.75, bite = 1.3 },
        load = function() return require("@/core/joined_tricks")("colors/sleeper") end,
    },
    {
        name = "Gold",
        title = "Gold jackpot",
        help = "Rare, and it runs away from you. Kill it for 500 points.",
        tip = "A gold one! It runs away. Kill it for 500 points",
        share = 5,
        skin = { 255, 190, 20 },
        pale = { 250, 225, 130 },
        deep = { 240, 180, 30 },
        traits = { speed = 1.35, health = 0.7 },
        worth = 500,
        load = function() return require("@/core/joined_tricks")("colors/jackpot") end,
    },
}
