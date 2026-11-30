return {
    TABLE_ID = "MOD_TraitTransplantation_Table",
    SPECIES_PREFIXES_IGNORED = { "BOSS_" },
    CHAT_MESSAGES = true,
    REFRESH_AFTER_SWAP = true,
    REFRESH_SETUP_SKILLS = true,
    SIDE_EFFECTS = true,
    SANITY_DROP = 30,
    SICKNESS = "DepressionSprain",
    FEE_GOLD = 50000,
    PAYMENT_CHECK_MS = 1500,
    TILE_WIDTH = 230,
    TILE_HEIGHT = 40,
    TILE_COLUMNS = 2,
    PAL_ROW_WIDTH = 290,
    PROMPT_TEXTS = {
        ["Pal Surgery Table"] = "Trait Transplantation Table\u{2122}",
        ["Surgical Table Menu"] = "Transplant Traits",
    },
    SCREEN_TEXTS = {
        ["Pal Operating Table"] = "Trait Transplantation Table\u{2122}",
        ["You can perform surgeries to implant passive skills and switch gender."] =
            "Strap both Pals in, extract every trait from the donor and transplant them into your favourite. It will remain MOSTLY the same Pal.",
        ["Transfer Passive"] = "Transplant Traits",
        ["Change which passive?"] = "Click a slot to choose the donor",
    },
    LOG_TEXT_NAMES = false,
    PROBE_LOG = false,
}
