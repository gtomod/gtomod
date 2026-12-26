-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The questions of the guided test, in the order they are asked. The ones about each zombie come first and are
-- made in modes/testing.luau.
--
--   group  what it is about; one of them can be tested by itself
--   mode   the mode to be in, or nil when it does not matter (optional)
--   stage  a step of that mode, "Win it" or "Lose it"; none is from the start (optional)
--   ask    a question where yes means that it works, short enough for three lines

return {
    { group = "Outbreak", mode = "Outbreak", stage = "Zombies around you", ask = "Did a few people turn, with purple breath, silly hats and a colored circle on the ground?" },
    { group = "Outbreak", mode = "Outbreak", ask = "Do the zombies grab people and bite them, with no guns and no punching?" },
    { group = "Outbreak", mode = "Outbreak", ask = "Shoot one in the body, then in the head. Does the first only slow it and the second kill it?" },
    { group = "Outbreak", mode = "Outbreak", ask = "Is the outbreak on your map, with a circle around it?" },
    { group = "Outbreak", mode = "Outbreak", stage = "One of them evolves", ask = "Did one of them turn into one of our characters?" },
    { group = "Outbreak", mode = "Outbreak", stage = "Win it", ask = "Did they all drop, and does a big card say City saved?" },
    { group = "Outbreak", mode = "Outbreak", stage = "Lose it", ask = "Is there a big scorecard that says City lost?" },

    { group = "Rounds", mode = "Rounds", stage = "Round 1", ask = "Do zombies come at you from all sides, and do you get points for killing them?" },
    { group = "Rounds", mode = "Rounds", stage = "Bob's shop, with 10,000 points", ask = "Is Bob on your map in his yellow raincoat, and does his shop open when you walk up to him?" },
    { group = "Rounds", mode = "Rounds", ask = "Buy a weapon, a water and some food. Do you get all three?" },
    { group = "Rounds", mode = "Rounds", stage = "The power-up cans", ask = "Are there five colored cans, and does each one work?" },
    { group = "Rounds", mode = "Rounds", stage = "The Vice Breeze machine, with 10,000 points", ask = "Is there a machine with purple smoke on your map, and does something fall out when you put points in?" },
    { group = "Rounds", mode = "Rounds", stage = "Round 10", ask = "Are there clearly more of them now, tougher and with evolved ones?" },
    { group = "Rounds", mode = "Rounds", stage = "The last round before the win", ask = "Kill the last one. Does it say YOU WIN, and ask if you want to play on?" },
    { group = "Rounds", mode = "Rounds", stage = "Lose it", ask = "Is there a big scorecard that says Round 10?" },

    { group = "Swarm", mode = "Swarm", stage = "The rush", ask = "Do a lot of them run at you at once, and do more keep coming?" },
    { group = "Swarm", mode = "Swarm", stage = "3 minutes", ask = "Does it say 3 MINUTES, and are there more of them now?" },
    { group = "Swarm", mode = "Swarm", stage = "Lose it", ask = "Is there a big scorecard that says how long you lasted?" },

    { group = "Play as the zombie", mode = "Play as the zombie", ask = "Walk up to somebody and bite them. Does it work, and does it give you air?" },
    { group = "Play as the zombie", mode = "Play as the zombie", ask = "Do the people you bite turn, and hunt others for you?" },
    { group = "Play as the zombie", mode = "Play as the zombie", stage = "You evolve", ask = "Did you evolve, and does the key for your power do something?" },
    { group = "Play as the zombie", mode = "Play as the zombie", stage = "Nearly out of air", ask = "Is there a warning, and a can on your map that gives you air?" },
    { group = "Play as the zombie", mode = "Play as the zombie", stage = "One bite from winning", ask = "Bite somebody. Does it say YOU WIN, and ask if you want to play on?" },
    { group = "Play as the zombie", mode = "Play as the zombie", stage = "Lose it", ask = "Did you fall over? Does a big card say The air got you?" },

    { group = "Scavenger hunt", mode = "Scavenger hunt", stage = "The next clue", ask = "You are close to a clue. Can you find it, and does it tell you which way to go?" },
    { group = "Scavenger hunt", mode = "Scavenger hunt", stage = "The next clue", ask = "The next clue. Can you do this one too?" },
    { group = "Scavenger hunt", mode = "Scavenger hunt", stage = "The next clue", ask = "One more clue. Does the circle on the map get smaller?" },
    { group = "Scavenger hunt", mode = "Scavenger hunt", stage = "Patient Zero", ask = "Is Patient Zero here? Hit him. Does he grow, and do the others rush you?" },
    { group = "Scavenger hunt", mode = "Scavenger hunt", stage = "Patient Zero, nearly dead", ask = "Kill him now. Do all the others drop, with a card that says City saved?" },

    { group = "Last Breath", mode = "Last Breath", ask = "Is the air purple, and is there a pocket of fresh air on your map?" },
    { group = "Last Breath", mode = "Last Breath", stage = "The next pocket of fresh air", ask = "You are in the pocket. Do you breathe in again, and is the purple gone in here?" },
    { group = "Last Breath", mode = "Last Breath", stage = "Out of breath", ask = "Do you slowly lose health?" },
    { group = "Last Breath", mode = "Last Breath", stage = "Win it", ask = "Is there a scorecard that says You can breathe?" },
    { group = "Last Breath", mode = "Last Breath", stage = "Lose it", ask = "Did you fall over without dying, with a card that says Out of breath?" },

    { group = "Escort", mode = "Escort", stage = "Find the scientist", ask = "Is Dr. Gale Force here, and does he follow you and talk?" },
    { group = "Escort", mode = "Escort", stage = "Find the scientist", ask = "Get in a car. Does he get in with you, and out again?" },
    { group = "Escort", mode = "Escort", stage = "The next ingredient", ask = "An ingredient is close. Can you get it, with him next to you?" },
    { group = "Escort", mode = "Escort", stage = "The next ingredient", ask = "The next ingredient. Can you get this one too?" },
    { group = "Escort", mode = "Escort", stage = "Hold the lab", ask = "Does he mix the cure while zombies come for you both?" },
    { group = "Escort", mode = "Escort", stage = "Pick an ending", ask = "Is there a list of three endings to pick from? Close it to answer." },
    { group = "Escort", mode = "Escort", stage = "Ending: the roof", ask = "Are you both on a roof, or on the street in front of the lab, with a tank that sprays?" },
    { group = "Escort", mode = "Escort", stage = "Ending: the crop duster", ask = "Get in the plane. Are you in the air, and does it spray a circle when you fly low? It is fine to skip this one." },
    { group = "Escort", mode = "Escort", stage = "Ending: the factory", ask = "Are you at the factory, with zombies to clear?" },
    { group = "Escort", mode = "Escort", stage = "Win it", ask = "Is there a scorecard that says City cured?" },

    { group = "Clean-Up Crew", mode = "Clean-Up Crew", stage = "The van", ask = "Get in the van. Is there a big fan, or a row of fans, on its roof?" },
    { group = "Clean-Up Crew", mode = "Clean-Up Crew", stage = "The closest outbreak", ask = "Drive at the zombies. Does the fan blow them away, and does the horn send them flying?" },
    { group = "Clean-Up Crew", mode = "Clean-Up Crew", stage = "This outbreak is cleared", ask = "Did it say that the outbreak is blown out, and is there another one on your map?" },
    { group = "Clean-Up Crew", mode = "Clean-Up Crew", stage = "Win it", ask = "Is there a scorecard that says Spotless?" },

    { group = "Safehouse", mode = "Safehouse", stage = "The closest store", ask = "Can you go into this store? Go in now if you can." },
    { group = "Safehouse", mode = "Safehouse", stage = "Day, with 8 boards", ask = "Face a door or window and press {do it}. Do planks go up across it?" },
    { group = "Safehouse", mode = "Safehouse", stage = "Night", ask = "Is it dark, and do zombies stop at your boards and break them?" },
    { group = "Safehouse", mode = "Safehouse", stage = "Stale air", ask = "Is there a warning about stale air, with purple puffs around you?" },
    { group = "Safehouse", mode = "Safehouse", stage = "Morning", ask = "Is it light again, with all the zombies gone and new boards on your map?" },
    { group = "Safehouse", mode = "Safehouse", stage = "Win it", ask = "Is there a scorecard that says Still standing, and are the boards gone?" },

    { group = "Last Bus Out", mode = "Last Bus Out", stage = "The bus", ask = "Is there a bus? Get in and drive. Does it go?" },
    { group = "Last Bus Out", mode = "Last Bus Out", stage = "The next stop", ask = "Wait here. Do people walk to the bus and stand inside it?" },
    { group = "Last Bus Out", mode = "Last Bus Out", stage = "Somebody coughs", ask = "Did you hear a cough, and does {do it} open a list of who is on the bus? Close it to answer." },
    { group = "Last Bus Out", mode = "Last Bus Out", stage = "The infected one turns", ask = "Did somebody on the bus turn into a zombie?" },
    { group = "Last Bus Out", mode = "Last Bus Out", stage = "Win it", ask = "Is there a scorecard that says Last bus out?" },

    { group = "Free Roam", mode = "Free Roam", stage = "Zombie land", ask = "Are there circles of zombie land on your map, and zombies around you?" },
    { group = "Free Roam", mode = "Free Roam", stage = "One kill from clearing it", ask = "Kill one. Does it say that this place is clean, and is its circle gone?" },
    { group = "Free Roam", mode = "Free Roam", stage = "The city falls", ask = "Wait a minute. Are there fewer drivers, and does the radio send you to a place that is on your map?" },
    { group = "Free Roam", mode = "Free Roam", stage = "The last piece of land", ask = "Kill two. Does it say YOU WIN, and ask if you want to play on?" },
    { group = "Free Roam", mode = "Free Roam", stage = "Lose it", ask = "Is there a big scorecard that says City lost?" },

    { group = "Extras", ask = "Press End. Does the settings screen open and close, and can you change something?" },
    { group = "Extras", ask = "Hold PAGE DOWN. Can you fly and turn the camera, and get back with PAGE DOWN?" },
    { group = "Extras", mode = "Outbreak", stage = "Zombies around you", ask = "Open Extras, Goofy twists and switch on Big heads. Do the zombies get big heads?" },
    { group = "Extras", ask = "Does Extras, Daily challenge show a challenge for today?" },
    { group = "Extras", ask = "Did the game run smoothly during all of this?" },
}
