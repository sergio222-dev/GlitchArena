-- The people who live in the room, for every player. F2 writes this file (hub_people.lua, M.save).
-- id: the game's; spot: yaw in degrees, 0 towards +z; outfit: what they wear instead of their own, by
-- part: a style of coop/forge/human_styles.lua ("None" for nothing), its variant and its dyes;
-- pose: the action of the game they are kept in, none for just standing.

return {
    {
        id = "ch310002",
        name = "Wilhelmina",
        outfit = {
            facewear = {
                style = "Facewear_303",
            },
            helm = {
                style = "Helm_416",
            },
            mantle = {
                style = "Mantle_434",
            },
            tops = {
                style = "Tops_925",
            },
        },
        pose = "IdleCrossArms01",
        spot = {
            x = 725.41,
            y = 79.95,
            yaw = 120,
            z = 2054.22,
        },
    },
    {
        id = "ch310006",
        name = "Brant",
        outfit = {
            mantle = {
                style = "Mantle_315",
            },
            pants = {
                style = "Pants_210",
            },
            tops = {
                style = "Tops_015",
            },
        },
        pose = "IdleCrossArms01",
        spot = {
            x = 734.542,
            y = 80.024,
            yaw = -1.238,
            z = 2052.493,
        },
    },
}
