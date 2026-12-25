-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What the dispatcher says in Last Bus Out: a file name in assets/cues and the words, the order first. One of each at
-- random. art/make_radio.py records them.

return {
    ahead = {
        { "bus_ahead", "Stop coming up. Pull over and wait for them." },
        { "bus_ahead_2", "Pull over at this stop. Nobody has exact change." },
        { "bus_ahead_3", "Pull over here. Survivors. Probably." },
    },
    fight = {
        { "bus_fight", "Get out and fight! Zombies at the stop!" },
        { "bus_fight_2", "Get out and fight! They do not have tickets!" },
        { "bus_fight_3", "Get out and fight! Honking is not helping!" },
    },
    board = {
        { "bus_board", "Keep them covered! They are getting on." },
        { "bus_board_2", "Cover the survivors! One of them brought luggage." },
        { "bus_board_3", "Cover them! They are boarding. Slowly." },
    },
    clear = {
        { "bus_clear", "Stop is clear! They are getting on." },
        { "bus_clear_2", "All clear! Tell them to hurry. They will not." },
        { "bus_clear_3", "That was the last one! They are getting on now." },
    },
    go = {
        { "bus_go", "Get back in and drive! Everyone is on." },
        { "bus_go_2", "Get back in and drive! Nobody else has a license." },
        { "bus_go_3", "Back on the bus and drive! Everyone is on but you." },
    },
    last = {
        { "bus_last", "Get them out of the city! That was the last stop." },
        { "bus_last_2", "Drive out of the city! No more stops. Not even for snacks." },
    },
}
