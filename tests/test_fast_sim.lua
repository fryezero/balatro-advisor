-- usage: luajit test_fast_sim.lua <mod dir>
-- Every expected value here was checked against the game's own scoring (source or harness logs).
local mod = arg[1]
for _, f in ipairs({ "main", "fast_sim", "advisor_engine", "shop_advisor", "consumable_advisor", "pack_advisor", "blind_advisor", "config" }) do
    assert(loadfile(mod .. "/" .. f .. ".lua"))
end
print("syntax ok: 8 files")
local FastSim = assert(loadfile(mod .. "/fast_sim.lua"))()

local NOM = { [11] = 10, [12] = 10, [13] = 10, [14] = 11 }
local function card(id, suit, extra)
    local c = { base = { id = id, suit = suit, nominal = NOM[id] or id }, ability = { effect = "Base" } }
    for k, v in pairs(extra or {}) do c[k] = v end
    return c
end
local function stone() return { base = { id = 2, suit = "Diamonds", nominal = 2 }, ability = { effect = "Stone Card", bonus = 50 } } end
local function J(key, ab, rarity) return { config = { center = { key = key, rarity = rarity or 1 } }, ability = ab or {}, sell_cost = 3 } end

local fails = 0
local function check(name, want, o)
    o = o or {}
    local pcs = {}
    for i = 1, (o.deck_n or 52) do pcs[i] = { ability = { effect = "Base" } } end
    local hands = {
        ["Pair"] = { chips = 10, mult = 2, played = 0, level = 1, l_chips = 15, l_mult = 1, visible = true },
        ["High Card"] = { chips = 5, mult = 1, played = 0, level = 1, l_chips = 10, l_mult = 1, visible = true },
        ["Three of a Kind"] = { chips = 30, mult = 3, played = 0, level = 1, l_chips = 20, l_mult = 2, visible = true },
        ["Straight"] = { chips = 30, mult = 4, played = 0, level = 1, l_chips = 30, l_mult = 3, visible = true },
    }
    for name_, h in pairs(o.hands or {}) do
        for k, v in pairs(h) do hands[name_][k] = v end
    end
    G = { GAME = { hands = hands, hands_played = o.hands_played or 0, starting_deck_size = o.start_n or 52, dollars = o.dollars or 0,
            current_round = { hands_left = 4, discards_left = 3, most_played_poker_hand = o.most_played }, blind = o.blind },
          playing_cards = pcs, jokers = { config = { card_limit = 5 } } }
    local env = FastSim.make_env(o.jokers or {}, nil, o.blind == nil)
    local played, held = {}, {}
    for i, c in ipairs(o.played or { card(14, "Spades"), card(14, "Hearts") }) do played[i] = FastSim.compile_card(c) end
    for i, c in ipairs(o.held or {}) do held[i] = FastSim.compile_card(c) end
    local r = FastSim.eval(played, held, env)
    local got = r[o.field or "ev"]
    local ok = got == want
    if not ok then fails = fails + 1 end
    print(string.format("%-4s %-52s got %s want %s", ok and "ok" or "FAIL", name, got, want))
end

check("pair of aces, no joker", 64)
check("Canio x3", 192, { jokers = { J("j_caino", { caino_xmult = 3, extra = 1 }) } })
local loyalty = { extra = { Xmult = 4, every = 5 }, hands_played_at_create = 0 }
local small = { name = "Small Blind" }
check("Loyalty Card on its firing hand", 256, { jokers = { J("j_loyalty_card", loyalty) }, hands_played = 5, blind = small })
check("Loyalty Card otherwise", 64, { jokers = { J("j_loyalty_card", loyalty) }, hands_played = 3, blind = small })
BALATRO_ADVISOR = { config = { future_ev = true } }
check("Loyalty Card in a forward estimate (future_ev): x4 one hand in six", 96, { jokers = { J("j_loyalty_card", loyalty) }, hands_played = 3 })
BALATRO_ADVISOR = nil
check("Erosion, 40-card deck with 38 left", 320, { jokers = { J("j_erosion", { extra = 4 }) }, deck_n = 38, start_n = 40 })
check("Erosion, full 52", 64, { jokers = { J("j_erosion", { extra = 4 }) } })

-- Hiker's +5 lands after the card scores, so it only shows on a retrigger
check("Hiker adds nothing on the first trigger", 64, { jokers = { J("j_hiker", { extra = 5 }) } })
check("Hiker counts on a Red Seal retrigger", (10 + 11 + 16 + 11) * 2,
    { jokers = { J("j_hiker", { extra = 5 }) }, played = { card(14, "Spades", { seal = "Red" }), card(14, "Hearts") } })

-- A Stone Card is worth 50 chips, not 100
check("Stone card scores 50 chips", 5 + 11 + 50, { played = { card(14, "Spades"), stone() } })

-- Obelisk updates before scoring
local function obelisk(x) return J("j_obelisk", { x_mult = x, extra = 0.2 }) end
check("Obelisk gains first when hand is not most played", math.floor(32 * 2 * 1.6),
    { jokers = { obelisk(1.4) }, hands = { ["Pair"] = { played = 3 }, ["High Card"] = { played = 5 } } })
check("Obelisk still gains on a tie after this play", math.floor(32 * 2 * 1.6),
    { jokers = { obelisk(1.4) }, hands = { ["Pair"] = { played = 4 }, ["High Card"] = { played = 5 } } })
check("Obelisk resets when hand becomes most played", 64,
    { jokers = { obelisk(1.4) }, hands = { ["Pair"] = { played = 5 }, ["High Card"] = { played = 5 } } })

-- The Arm drops the played hand one level before scoring
check("The Arm removes one level", 64,
    { blind = { name = "The Arm" }, hands = { ["Pair"] = { chips = 25, mult = 3, level = 2 } } })
check("The Arm cannot go below level 1", 64, { blind = { name = "The Arm" } })

-- Vampire strips enhancements from scoring cards and gains x0.1 for each, before anything scores
check("Vampire eats Glass and Bonus, gains x0.2", math.floor(60 * (3 * (1 + 0.1 * 2))),
    { jokers = { J("j_vampire", { x_mult = 1, extra = 0.1 }) },
      played = { card(10, "Spades", { ability = { effect = "Glass Card" } }), card(10, "Clubs", { ability = { effect = "Bonus Card", bonus = 30 } }), card(10, "Diamonds") } })
-- Midas Mask turns scoring face cards Gold first, so their old enhancement is gone
check("Midas Mask replaces a Mult card's enhancement", 15,
    { jokers = { J("j_midas_mask") }, played = { card(11, "Hearts", { ability = { effect = "Mult Card" } }) } })

-- Raised Fist: lowest held card, right-most on ties, nothing if that card is debuffed
check("Raised Fist: debuffed lowest card gives nothing", 64,
    { jokers = { J("j_raised_fist") }, held = { card(2, "Hearts", { debuff = true }), card(10, "Spades") } })
check("Raised Fist: right-most of tied lowest cards", 32 * (2 * 1.5 + 20),
    { jokers = { J("j_raised_fist") }, held = { card(10, "Spades"), card(10, "Clubs", { ability = { effect = "Steel Card" } }) } })

-- Baseball Card multiplies right after each Uncommon Joker, not at its own position
check("Baseball Card applies at the Uncommon Joker's turn", 32 * (2 * 1.5 + 4),
    { jokers = { J("j_four_fingers", {}, 2), J("j_joker", { mult = 4 }), J("j_baseball", { extra = 1.5 }, 3) } })

-- Money that changes before or during scoring feeds Bull and Bootstraps
check("Bull counts a Gold Seal's $3 earned this hand", (32 + 22) * 2,
    { jokers = { J("j_bull", { extra = 2 }) }, dollars = 8, played = { card(14, "Spades", { seal = "Gold" }), card(14, "Hearts") } })
check("The Tooth's charge lowers Bootstraps", 32 * (2 + 2),
    { jokers = { J("j_bootstraps", { extra = { mult = 2, dollars = 5 } }) }, dollars = 10, blind = { name = "The Tooth" } })
check("The Ox empties cash before Bull counts it", 64,
    { jokers = { J("j_bull", { extra = 2 }) }, dollars = 30, blind = { name = "The Ox" }, most_played = "Pair" })
check("The Hook's forced discard costs Green Joker 1, then +1", 32 * (2 + 3),
    { jokers = { J("j_green_joker", { mult = 3, extra = { hand_add = 1, discard_sub = 1 } }) }, blind = { name = "The Hook" },
      held = { card(5, "Hearts"), card(6, "Hearts"), card(7, "Hearts") } })

-- The Hook takes two random held cards, so a held Steel card may or may not still be there
local hook_held = { card(5, "Hearts"), card(6, "Hearts"), card(13, "Spades", { ability = { effect = "Steel Card" } }) }
check("The Hook: worst case loses the Steel card", 64, { field = "min", blind = { name = "The Hook" }, held = hook_held })
check("The Hook: best case keeps the Steel card", 96, { field = "max", blind = { name = "The Hook" }, held = hook_held })
check("The Hook: expected value averages the three pairs", math.floor(32 * (2 * 1.5 + 2 + 2) / 3), { blind = { name = "The Hook" }, held = hook_held })

check("The Hook can turn Blackboard on by taking the red card", 192,
    { field = "max", blind = { name = "The Hook" }, jokers = { J("j_blackboard", { extra = 3 }) },
      held = { card(5, "Hearts"), card(6, "Spades"), card(13, "Spades") } })
-- To Do List pays before scoring; Bull sees the money
check("To Do List's payout feeds Bull the same hand", (32 + 2 * 4) * 2,
    { jokers = { J("j_todo_list", { extra = { dollars = 4, poker_hand = "Pair" }, to_do_poker_hand = "Pair" }), J("j_bull", { extra = 2 }) }, dollars = 0 })
-- A debuffed Wild card is just its printed suit
check("debuffed Wild card does not complete a flush", "Pair",
    { field = "hand_name", played = { card(14, "Clubs", { ability = { effect = "Wild Card" }, debuff = true }), card(5, "Diamonds"), card(4, "Diamonds"), card(2, "Diamonds"), card(2, "Diamonds") } })

-- Lucky Cat grows while the hand scores
check("Lucky Cat best case includes this hand's hit", math.floor(32 * (2 + 20) * 1.25),
    { field = "max", jokers = { J("j_lucky_cat", { x_mult = 1, extra = 0.25 }) },
      played = { card(14, "Spades", { ability = { effect = "Lucky Card" } }), card(14, "Hearts") } })

-- Four Fingers: a full 5-card straight still scores all five cards
check("Four Fingers scores all 5 cards of a 5-card straight", (30 + 7 + 8 + 9 + 10 + 10) * 4,
    { jokers = { J("j_four_fingers", {}, 2) },
      played = { card(7, "Hearts"), card(8, "Clubs"), card(9, "Spades"), card(10, "Clubs"), card(11, "Diamonds") } })

-- Space Joker may level the hand up first
check("Space Joker best case is one level higher", (10 + 15 + 22) * (2 + 1), { field = "max", jokers = { J("j_space", { extra = 4 }) } })
check("Space Joker worst case is unchanged", 64, { field = "min", jokers = { J("j_space", { extra = 4 }) } })

-- Wee Joker gains for every time a 2 scores
check("Wee Joker counts retriggers of a 2", (5 + 2 + 2 + 16) * 1,
    { jokers = { J("j_wee", { extra = { chips = 0, chip_mod = 8 } }) }, played = { card(2, "Hearts", { seal = "Red" }) } })
-- DNA copies a single first-hand card into the hand, where Steel then counts
check("DNA's copy is held when the hand scores", math.floor((5 + 10) * 1.5),
    { jokers = { J("j_dna") }, played = { card(13, "Spades", { ability = { effect = "Steel Card" } }) } })
check("DNA's copy also grows Hologram before the hand scores", math.floor((5 + 10) * 1.25),
    { jokers = { J("j_dna"), J("j_hologram", { x_mult = 1, extra = 0.25 }) }, played = { card(13, "Spades") } })
-- Space Joker's level-up happens before The Flint halves the hand
check("Space Joker then The Flint (25x3 halves to 13x2)", (13 + 22) * 2, { field = "max", jokers = { J("j_space", { extra = 4 }) }, blind = { name = "The Flint" } })

-- Blackboard: a held Stone card is not a Spade or Club
check("Blackboard fires with only black cards held", 192, { jokers = { J("j_blackboard", { extra = 3 }) }, held = { card(13, "Spades") } })
check("Blackboard is broken by a held Stone card", 64, { jokers = { J("j_blackboard", { extra = 3 }) }, held = { card(13, "Spades"), stone() } })

os.exit(fails == 0 and 0 or 1)
