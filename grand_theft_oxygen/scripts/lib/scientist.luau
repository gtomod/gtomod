-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The scientist you look after in the Escort mode: the name, the stand-ins and what gets said. All of it is
-- changed here.
--
-- Uses the character saved in VicePeds as "Dr Gale Force" ("Dr Gale Force Real" for the Base look).
-- Until that is installed, one of the game's own people stands in.
--
-- Each list below is for one moment; one line is picked at random.

return {
    name = "Dr. Gale Force",
    stand_ins = { "g_m_m_cmp_grlab_00", "a_m_x_aa_golfer_sport_mixed_mid_00" },

    says = {
        found = { "Finally. Somebody who still breathes properly", "You're not here to eat me? Excellent start" },
        idle = {
            "I told them canned air was a bad idea. I told them twice",
            "Don't worry about the smell. That one is me",
            "In through the nose, out through the mouth. It really annoys them",
            "I left the gas on at home. The good gas, luckily",
            "Statistically, one of us makes it. I like my odds",
        },
        ride = { "Shotgun! The seat, not the weapon", "I get carsick. Just so you know" },
        ingredient = { "Perfect. Don't lick your fingers", "That goes in last. Or first. I'll remember", "Beautiful. Smells like victory and feet" },
        bitten = { "Ow! I have a doctorate!", "It bit my good arm!", "Get it off, get it off!" },
        down = { "I'll just lie here for a bit", "Tell my fan I loved it" },
        up = { "I saw a light. It was a vending machine", "Never better. Which way is up?" },
        mixing = { "Shaken, not stirred. No, wait. Stirred", "Nobody sneeze" },
        ready = { "It works! Now, how do we get this into the air?" },
        release = { "Hold them off. Science takes a minute", "Open wide, Leonida" },
        won = { "Breathe in, everybody. That's the good stuff" },
    },
}
