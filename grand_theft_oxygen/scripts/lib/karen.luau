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
    -- What she says to them: the words, the recording in assets/sounds and how many seconds it takes. The zombies wait until
    -- then. None comes twice until all have had a turn.
    lines = {
        { "You're too close, I'm uncomfortable!", "karen_snooty", 2.0 },
        { "Excuse me, is somebody in charge here?", "karen_charge", 2.7 },
        { "I pay taxes! You people just moan.", "karen_taxes", 2.7 },
        { "That's my air you're breathing! Get your own.", "karen_air", 2.4 },
        { "I'm not yelling! I'm raising a concern.", "karen_concern", 2.6 },
        { "Don't touch me! This jacket's dry clean only.", "karen_jacket", 2.9 },
    },
    -- When the first of them bites her and she has more to go.
    bitten = {
        { "This is going in my review!", "karen_bitten_1", 1.4 },
        { "I want your name! And your teeth out of my arm!", "karen_bitten_2", 2.3 },
        { "This is unacceptable!", "karen_bitten_3", 1.3 },
    },
}
