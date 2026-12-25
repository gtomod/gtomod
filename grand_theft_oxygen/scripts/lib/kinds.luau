-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Grand Theft Oxygen: the kinds of zombie that others evolve into.
--
-- To add one, make its character in the VicePeds importer, save it there under a name, and add a
-- line here with exactly the same name. Nothing else in the mod needs to change. Until the
-- character is installed, that kind uses the placeholder look.
--
--   { name = "Overtime Otis" }
--
-- A kind can have two characters. The Base one is saved under the same name with " Real" after it, such
-- as "Overtime Otis Real". With only one of them installed, that one is used for both of them.
--
-- Everything below is optional:
--
--   chance = 2        turns up twice as often as a kind with 1 (the default)
--   speed = 1.2       20% faster than other evolved zombies
--   health = 1.5      50% tougher
--   bite = 2          bites you twice as hard
--   power = "..."     its special power, one of those in powers.luau
--   extra_air = 15    lives 15 seconds longer (a negative number shortens it)
--   woman = true      which runner the testing mode shows for it in the Gruesome look
--   mouths = { cartoony = 0.1, base = 0.66 }
--                     where the breath comes out: metres above the middle of the body, which is 1.02 above the ground
--   model = "..."     the game's name for the model, for one that was not made with VicePeds
--   realistic = "..." the same for its Base character
--   wears = { ... }   a costume of the game's own props, for as long as its character is not installed. By place:
--                     "head", "body" (around the middle) or "back", each a list, best first. `bottom` and `lie` are explained
--                     in core/wear.luau.

return {
    {
        name = "Overtime Otis",
        mouths = { cartoony = 0.33, base = 0.70 },
        power = "water_burst",
        wears = {
            head = { { model = "prop_am_watercooler_bottle_01a", bottom = 0.5 }, { model = "prop_am_jug_water_01a", bottom = 0.7 } },
            back = { { model = "prop_am_pc_keyboard_01a", bottom = 0.25 } },
        },
    },
    {
        name = "Vacuum Viv",
        mouths = { cartoony = -0.07, base = 0.47 },
        woman = true,
        power = "dust_cloud",
        wears = {
            head = { { model = "prop_am_toiletroll_01a", bottom = 0.73 } },
            back = { { model = "prop_am_vacuum_industrial_01a", bottom = 0.2 }, { model = "prop_am_vacuum_01a", bottom = 0.2 }, { model = "prop_am_tool_vacuum_01a", bottom = 0.2 } },
        },
    },
    {
        name = "Gator Gus",
        power = "belly_bounce",
        wears = {
            head = { { model = "prop_am_wooden_alligator_01a", bottom = 0.75 } },
            back = { { model = "prop_am_inflatable_alligator_01a", bottom = 0.45, biggest = 3.0 } }, -- nearly 3 m of it, standing up behind him
        },
    },
    {
        name = "Taxi Terry",
        power = "road_rage",
        wears = {
            head = { { model = "prop_am_roadcone_01a", bottom = 0.72, highest = 2.0 } },
            back = { { model = "prop_am_tyre_new_01a", bottom = 0.25 }, { model = "prop_am_tyre_new_01b", bottom = 0.25 } },
        },
    },
    {
        name = "Barbecue Barry",
        mouths = { cartoony = 0.10, base = 0.66 },
        power = "fire_burp",
        wears = {
            head = { { model = "prop_am_bbq_01a", bottom = 0.72 }, { model = "prop_am_bbq_02a", bottom = 0.72 }, { model = "prop_am_bbq_08a", bottom = 0.72 }, { model = "prop_am_charcoal_bbq_fireking_01a", bottom = 0.75 } },
            back = { { model = "prop_am_tank_gas_03a", bottom = 0.25 } },
        },
    },
    {
        name = "Whistle Wendy",
        mouths = { cartoony = 0.04, base = 0.57 },
        woman = true,
        power = "whistle",
        wears = {
            head = { { model = "prop_am_beach_bucket_01a", bottom = 0.7 } },
            back = { { model = "prop_am_beach_spade_01a", bottom = 0.25 }, { model = "prop_am_towel_roll_01a", bottom = 0.25 }, { model = "prop_am_boogie_board_01a", bottom = 0.25 } },
        },
    },
    {
        name = "Snorkel Sid",
        power = "belly_slide",
        speed = 1.1,
        wears = {
            head = { { model = "prop_am_boogie_board_01a", bottom = 0.75 } },
            back = { { model = "prop_am_tank_scuba_01a", bottom = 0.25, closer = 0.09 }, { model = "prop_am_tank_scuba_01b", bottom = 0.25, closer = 0.09 } },
        },
    },
}
