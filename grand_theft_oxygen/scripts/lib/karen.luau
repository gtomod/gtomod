-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Krabby Karen: the name, the stand-ins and what she says. All of it is changed here; what she does is in
-- addons/karen.luau.
--
-- Uses the character saved in VicePeds as "Krabby Karen" ("Krabby Karen Real" for the Base look). Until that is
-- installed, one of the game's own people stands in.

return {
    name = "Krabby Karen",
    stand_ins = { "a_f_x_aa_daywearcountryclubcasual_mixed_mixed_high_00", "a_f_x_aa_golfer_sport_mixed_mid_00" },
    line = "You're too close, I'm uncomfortable!",
    -- Recordings of that line in assets/sounds, one picked at random, and how many seconds each takes. The zombies wait until then.
    takes = { { "karen_snooty.wav", 2.0 } },
}
