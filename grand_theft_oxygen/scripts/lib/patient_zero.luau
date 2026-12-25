-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The zombie that started it all, for the scavenger hunt. Its name and everything else about it is changed here.
--
-- It takes the same words as a kind in kinds.luau, and uses the characters saved in VicePeds under its name
-- (" Real" after it for the Base look). Until those are installed it wears the can in
-- `wears`.

return {
    name = "Patient Zero",
    mouths = { cartoony = 0.11, base = 0.78 },
    power = "belly_bounce",
    speed = 0.95,
    bite = 1.5,
    -- What he turns into on the first hit. The numbers multiply his own.
    big = { name = "Patient Zero Big", power = "stomp", health = 1.5, speed = 1.3, bite = 1.3 },
    -- Its characters, by how many times the size of a person they are. Each needs a second one with " Real" after
    -- it. Until one is installed he keeps his body, with a head far too big for it.
    big_sizes = { [3] = "Patient Zero Big 3", [4] = "Patient Zero Big", [5] = "Patient Zero Big 5" },
    wears = {
        body = { { model = "prop_am_barrel_metal_01a", bottom = -0.4 }, { model = "prop_am_barrel_plastic_01a", bottom = -0.4 }, { model = "prop_am_barrel_plastic_02a", bottom = -0.4 } },
        head = { { model = "prop_am_energy_blackdragon_can_01a", bottom = 0.79 }, { model = "prop_am_beer_logger_can_01a", bottom = 0.79 } },
    },
}
