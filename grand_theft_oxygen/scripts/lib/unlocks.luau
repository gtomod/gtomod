-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Grand Theft Oxygen: what can be unlocked, and how. To add something, give it a line here.
--
--   name    what it is called; each one needs a name of its own
--   how     what to do for it, as the panel puts it
--   goal    a saved key that has to be there, such as "won_hunt". With `least`, the number it has to reach.
--           Score.did and Score.best in core/score.luau save these.
--
-- and what you get, any of:
--
--   wears   things for you to wear, by place: "head", "body" (around the middle) or "back". Each is a list, best
--           first; the first one this game has and that is not too big is used. It is picked under the first of
--           these places, and the others come with it. `bottom` is explained in core/wear.luau.
--   friend  somebody who comes along: { name, stand_ins, says }, like scientist.luau
--   kind    a kind of zombie, like the lines in kinds.luau
--
-- `not_in` lists the modes a friend or a kind stays out of. A mode with `alone = true` has no friends in it.

local Bob = require("@/bob")
local PatientZero = require("@/core/joined_base")("patient_zero")
local Scientist = require("@/core/joined_base")("scientist")

return {
    { name = "City Saver Hard Hat", how = "Save the city in Outbreak.", goal = "won_outbreak", wears = { head = { { model = "prop_am_hardhat_01a", bottom = 0.67 } } } },

    { name = "Survivor's Pineapple", how = "Reach round 5 in Rounds.", goal = "best_round", least = 5, wears = { head = { { model = "prop_am_pineapple_01a", bottom = 0.77 } } } },
    { name = "Round 10 Helmet", how = "Reach round 10 in Rounds.", goal = "best_round", least = 10, wears = { head = { { model = "prop_am_football_helmet_01a", bottom = 0.52 } } } },
    { name = Bob.name, how = "Reach round 15 in Rounds. He comes along in the other modes.", goal = "best_round", least = 15, friend = Bob, not_in = { "Rounds" } },

    { name = "Welding Mask", how = "Win Rounds.", goal = "won_rounds", wears = { head = { { model = "prop_am_helmet_welding_01a", bottom = 0.5 } } } },

    { name = "Beach Bucket", how = "Last 3 minutes in Swarm.", goal = "best_swarm", least = 180, wears = { head = { { model = "prop_am_beach_bucket_01a", bottom = 0.74 }, { model = "prop_am_bucket_02a", bottom = 0.74 } } } },
    { name = "Victory Cake", how = "Last 5 minutes in Swarm.", goal = "best_swarm", least = 300, wears = { head = { { model = "prop_am_plate_cake_01a", bottom = 0.79 } } } },
    { name = "Swarm Trophy", how = "Last 10 minutes in Swarm.", goal = "best_swarm", least = 600, wears = { head = { { model = "prop_am_trophy_generic_03a", bottom = 0.77 } } } },

    { name = "Garden Gnome", how = "Evolve in Play as the zombie.", goal = "evolved_yourself", wears = { head = { { model = "prop_am_gnome_01a", bottom = 0.77 }, { model = "prop_am_gnome_02a", bottom = 0.77 } } } },
    { name = "Pet Alligator", how = "Score 3000 in Play as the zombie.", goal = "best_zombie", least = 3000, wears = { back = { { model = "prop_am_wooden_alligator_01a", bottom = 0.25 }, { model = "prop_am_inflatable_turtle_01a", bottom = 0.25 } } } },

    { name = "Big Fish", how = "Win Play as the zombie.", goal = "won_zombie", wears = { head = { { model = "prop_am_trophy_fish_01a", bottom = 0.76 }, { model = "prop_am_trophy_fish_02a", bottom = 0.76 } } } },

    { name = "Crystal Ball", how = "Score 1000 in Scavenger hunt.", goal = "best_hunt", least = 1000, wears = { head = { { model = "prop_am_orn_crystal_ball_01a", bottom = 0.78 } } } },
    { name = PatientZero.name, how = "Win Scavenger hunt. Zombies can evolve into him, and so can you.", goal = "won_hunt", kind = PatientZero, not_in = { "Scavenger hunt" } },

    { name = "Flamingo Float", how = "Score 1200 in Last Breath.", goal = "best_last_breath", least = 1200, wears = { body = { { model = "prop_am_inflatable_flamingo_01b", bottom = 0.0 }, { model = "prop_am_inflatable_floatie_01a", bottom = 0.0 }, { model = "prop_am_flamingo_drink_float_01a", bottom = 0.0 } } } },
    { name = "Spare Air", how = "Win Last Breath.", goal = "won_last_breath", wears = { back = { { model = "prop_am_tank_scuba_01a", bottom = 0.25, closer = 0.09 }, { model = "prop_am_tank_scuba_01b", bottom = 0.25, closer = 0.09 } } } },

    { name = "Roof Cone", how = "Win Escort the easy way, from the roof.", goal = "escort_won_easy", wears = { head = { { model = "prop_am_roadcone_01a", bottom = 0.72, highest = 2.0 } } } },
    { name = Scientist.name, how = "Win Escort the medium way, with the plane. He comes along in the other modes.", goal = "escort_won_medium", friend = Scientist },
    { name = "Fan Hat", how = "Win Clean-Up Crew.", goal = "won_cleanup", wears = { head = { { model = "prop_am_fan_floor_01a", bottom = 0.72 }, { model = "prop_am_fan_03a", bottom = 0.72 } } } },
    { name = "Burglar Alarm", how = "Win Safehouse.", goal = "won_safehouse", wears = { head = { { model = "prop_am_alarm_exterior_01a", bottom = 0.74 }, { model = "prop_am_alarm_exterior_02a", bottom = 0.74 } } } },
    { name = "Holdout Toolbox", how = "Win a chapter in Holdout.", goal = "won_holdout", wears = { back = { { model = "prop_am_toolbox_01a", bottom = 0.25 }, { model = "prop_am_boombox_01a", bottom = 0.25 } } } },
    { name = "Last Bus Backpack", how = "Win Last Bus Out.", goal = "won_last_bus", wears = { back = { { model = "prop_am_backpack_01a", bottom = 0.25 }, { model = "prop_am_backpack_01b", bottom = 0.25 } } } },
    { name = "Beach Ball", how = "Win Take Back Leonida.", goal = "won_roam", wears = { head = { { model = "prop_am_beachball_01a", bottom = 0.74 } } } },
    -- Like Patient Zero's own: a can with a person in it, and a small one on top.
    {
        name = "Patient Zero's Can",
        how = "Win Escort the hard way, at the Vice Breeze factory.",
        goal = "escort_won_hard",
        wears = PatientZero.wears,
    },
    { name = "Hardcore Antlers", how = "Win any mode on Hardcore, reach round 10 or last 10 minutes in Swarm there.", goal = "beat_hardcore", wears = { head = { { model = "prop_am_trophy_deer_antler_02a", bottom = 0.74 }, { model = "prop_am_trophy_deer_01a", bottom = 0.7 }, { model = "prop_am_orn_crystal_ball_01a", bottom = 0.78 } } } },
    { name = "I Had Fun Dyin", how = "Win any mode on Have Fun Dyin, reach round 10 or last 10 minutes in Swarm there.", goal = "beat_have_fun_dyin", wears = { head = { { model = "prop_am_excon_halloween_skull_xl_01a", bottom = 0.7 }, { model = "prop_am_trophy_generic_03a", bottom = 0.77 } }, back = { { model = "prop_am_excon_coffin_01a", bottom = 0.25 }, { model = "prop_am_tank_scuba_01a", bottom = 0.25, closer = 0.09 } } } },
    { name = "Dale's Can", how = "Finish The Bad Can.", goal = "won_bad_can", wears = { head = { { model = "prop_am_energy_blackdragon_can_01a", bottom = 0.79 }, { model = "prop_am_beer_logger_can_01a", bottom = 0.79 } } } },
    { name = "Six O'Clock Radio", how = "Finish The Loop.", goal = "won_loop", wears = { head = { { model = "prop_am_radio_01a", bottom = 0.77 }, { model = "prop_am_boombox_01a", bottom = 0.77 } } } },
    { name = "Breezy's Spare Fan", how = "Finish The Other Side.", goal = "won_other_side", wears = { back = { { model = "prop_am_fan_floor_01a", bottom = 0.25 }, { model = "prop_am_fan_03a", bottom = 0.25 } } } },
}
