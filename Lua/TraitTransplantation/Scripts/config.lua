return {
    TABLE_ID = "MOD_TraitTransplantation_Table",
    LANGUAGE = "auto",
    ALLOW_CROSS_SPECIES = false, -- Allow passive swaps between Pals of different species.
    SPECIES_PREFIXES_IGNORED = { "BOSS_" },
    CHAT_MESSAGES = true,
    REFRESH_AFTER_SWAP = true,
    SIDE_EFFECTS = true,
    SANITY_DROP = 30,
    SICKNESS = "DepressionSprain",
    DEBUG_FREE_COSTS = false, -- Make surgery and table construction free for testing.
    FEE_GOLD = 50000, -- Gold charged per swap. Set to 0 for free surgery.
    BUILD_REFINED_INGOT_COUNT = 30, -- Set a build material count to 0 to remove it from the recipe.
    BUILD_HIGH_QUALITY_CLOTH_COUNT = 20,
    BUILD_CORROSIVE_SOLVENT_COUNT = 10,
    TILE_WIDTH = 260,
    TILE_HEIGHT = 40,
    TILE_COLUMNS = 2,
    PAL_ROW_WIDTH = 290,
    PANEL_WIDTH = 1000,
    LOG_TEXT_NAMES = false,
    PROBE_LOG = false,
}
