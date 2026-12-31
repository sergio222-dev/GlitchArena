-- The objects of the game's catalog identified so far, by their GimmickID name, as seen
-- with F11 (dev_gimmick_browser.lua shows these names next to the codes). Add one line per
-- object once you know what it is: what it looks like, and anything worth knowing before
-- placing it (big, noisy, crashes when used...).
--
-- folder: the folder of its file in the catalog (F10's list), to find its page again.

return {
    Gm04_014 = { name = "Explosive barrel", folder = "Prefab",
        note = "explodes when thrown, unless made unbreakable. Gm04_014_30 does the same" },
    Gm51_296 = { name = "Chest", folder = "Prefab" },
    Gm50_000_11 = { name = "Crate", folder = "Prefab" },
    Gm50_000_99 = { name = "Crate", folder = "Prefab" },
    Gm50_041_31 = { name = "Jar", folder = "BarTest" },
    Gm80_001 = { name = "Treasure chest", folder = "Prefab" },
    Gm80_009_01 = { name = "Stone", folder = "Prefab", note = "can be picked up and thrown" },
    Gm80_042_00_02 = { name = "Ox cart", folder = "Oxcart", note = "worth using" },
    Gm62_100 = { name = "Pillar", folder = "Breakable", note = "for the falling rock, see scripts/dev_rock_test.lua" },
    Gm80_019_01 = { name = "Big rock", folder = "Prefab", note = "for the falling rock" },
    Gm80_076 = { name = "Ladder", folder = "Prefab",
        note = "does not work as expected: a floor appears halfway up the ladder" },
    Gm80_076_01 = { name = "Ladder", folder = "Prefab" },
    Gm80_083 = { name = "Ladder", folder = "Prefab" },
    Gm80_089 = { name = "Ladder", folder = "Prefab",
        note = "comes 1 m long; mech_objects.lua makes it longer (`top`)" },
    Gm80_089_01 = { name = "Ladder", folder = "Prefab" },
    Gm80_097 = { name = "Chest", folder = "Prefab", note = "the closet's, see dev_dresser.lua" },
    Gm80_217 = { name = "The wolf's cover", folder = "Breakable", note = "see scripts/mech_pillars.lua" },
    Gm81_103 = { name = "Violet column of light", folder = "Prefab",
        note = "looks good for a boss mechanic" },
    Gm83_128_30 = { name = "Dark orb with an aura", folder = "Prefab" },
    Gm83_139 = { name = "Tent", folder = "Camp" },
}
