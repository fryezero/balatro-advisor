local mod = arg[1]
for _, f in ipairs({ "main", "fast_sim", "advisor_engine", "shop_advisor", "consumable_advisor", "pack_advisor", "blind_advisor", "config" }) do
    assert(loadfile(mod .. "/" .. f .. ".lua"))
end
print("syntax ok: 8 files")
local FastSim = assert(loadfile(mod .. "/fast_sim.lua"))()
local function ace(s) return { base = { id = 14, suit = s, nominal = 11 }, ability = { effect = "Base" } } end
local function J(key, ab) return { config = { center = { key = key, rarity = 2 } }, ability = ab, sell_cost = 3 } end
local fails = 0
local function check(name, want, joker, hp, deck_n, start_n)
    local pcs = {}
    for i = 1, deck_n do pcs[i] = { ability = { effect = "Base" } } end
    G = { GAME = { hands = { Pair = { chips = 10, mult = 2, played = 0, level = 1 } }, hands_played = hp,
            starting_deck_size = start_n, current_round = { hands_left = 4, discards_left = 3 } },
          playing_cards = pcs, jokers = { config = { card_limit = 5 } } }
    local env = FastSim.make_env({ joker }, nil, true)
    local r = FastSim.eval({ FastSim.compile_card(ace("Spades")), FastSim.compile_card(ace("Hearts")) }, {}, env)
    local ok = r.ev == want
    if not ok then fails = fails + 1 end
    print(string.format("%-4s %-24s got %s want %s", ok and "ok" or "FAIL", name, r.ev, want))
end
check("no joker", 64, nil, 0, 52, 52)
check("canio x3", 192, J("j_caino", { caino_xmult = 3, extra = 1 }), 0, 52, 52)
check("loyalty firing", 256, J("j_loyalty_card", { extra = { Xmult = 4, every = 5 }, hands_played_at_create = 0 }), 5, 52, 52)
check("loyalty idle", 64, J("j_loyalty_card", { extra = { Xmult = 4, every = 5 }, hands_played_at_create = 0 }), 3, 52, 52)
check("erosion 40-deck, 38 left", 320, J("j_erosion", { extra = 4 }), 0, 38, 40)
check("erosion full 52", 64, J("j_erosion", { extra = 4 }), 0, 52, 52)
os.exit(fails == 0 and 0 or 1)
