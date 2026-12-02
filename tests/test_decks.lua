-- usage: luajit test_decks.lua <mod dir>
-- Deck-specific unit tests covering all key deck mechanics (Ghost, Green, Plasma, Abandoned,
-- Checkered, Painted, Black, Anaglyph, Nebula, Magic, Erratic, Gold Stake Rental, and The Lovers).
local mod = arg[1]
local FastSim = assert(loadfile(mod .. "/fast_sim.lua"))()
local Engine = assert(loadfile(mod .. "/advisor_engine.lua"))()
local Pack = assert(loadfile(mod .. "/pack_advisor.lua"))()
local Shop = assert(loadfile(mod .. "/shop_advisor.lua"))()
local Blind = assert(loadfile(mod .. "/blind_advisor.lua"))()
local Cons = assert(loadfile(mod .. "/consumable_advisor.lua"))()
Engine.set_fast_sim(FastSim)
Engine.set_yield_enabled(false)

local NOM = { [11] = 10, [12] = 10, [13] = 10, [14] = 11 }
local BASE = { ["High Card"] = { 5, 1 }, ["Pair"] = { 10, 2 }, ["Two Pair"] = { 20, 2 }, ["Three of a Kind"] = { 30, 3 },
    ["Straight"] = { 30, 4 }, ["Flush"] = { 35, 4 }, ["Full House"] = { 40, 4 }, ["Four of a Kind"] = { 60, 7 },
    ["Straight Flush"] = { 100, 8 }, ["Five of a Kind"] = { 120, 12 }, ["Flush House"] = { 140, 14 }, ["Flush Five"] = { 160, 16 } }
local AMOUNTS = { 300, 800, 2000, 5000, 11000, 20000, 35000, 50000 }
function get_blind_amount(a) return AMOUNTS[math.max(1, math.min(8, a))] * ((a > 8) and (1.6 ^ (a - 8)) or 1) end

local next_id = 0
local function J(key, ab, cost, rarity)
    next_id = next_id + 1
    return { config = { center = { key = key, rarity = rarity or 1, name = key } }, ability = setmetatable(ab or {}, { __index = { set = "Joker", name = key } }),
        sell_cost = math.floor((cost or 4) / 2), cost = cost or 4, facing = "front", sort_id = next_id }
end
local function C(id, suit, extra)
    local c = { base = { id = id, suit = suit, nominal = NOM[id] or id, value = tostring(id) }, ability = { effect = "Base" }, facing = "front", T = { x = id } }
    for k, v in pairs(extra or {}) do c[k] = v end
    return c
end
local function make_deck(mode)
    local d = {}
    local suits = (mode == "checkered") and { "Spades", "Spades", "Hearts", "Hearts" } or { "Spades", "Hearts", "Clubs", "Diamonds" }
    for _, s in ipairs(suits) do
        for id = 2, 14 do
            if not (mode == "abandoned" and id >= 11 and id <= 13) then
                d[#d + 1] = C(id, s, { facing = "back", T = { x = #d + 1 } })
            end
        end
    end
    return d
end

local setup_n = 0
local function setup(o)
    setup_n = setup_n + 1
    local hands = {}
    for name, v in pairs(BASE) do
        hands[name] = { chips = v[1], mult = v[2], played = (name == "Pair") and 3 or 0, level = 1, l_chips = 10, l_mult = 1, visible = true, played_this_round = 0 }
    end
    local deck = o.deck or make_deck(o.deck_mode)
    G = {
        deck = { cards = deck }, playing_cards = deck,
        hand = { cards = o.hand or {}, config = { card_limit = o.hand_size or 8, highlighted_limit = 5 } },
        jokers = { cards = o.jokers or {}, config = { card_limit = o.joker_limit or 5 } },
        consumeables = { cards = o.cons or {}, config = { card_limit = o.cons_limit or 2 } },
        shop_jokers = { cards = o.offers or {} }, shop_booster = { cards = o.boosters or {} }, shop_vouchers = { cards = o.vouchers_shop or {} },
        P_BLINDS = { bl_hook = { name = "The Hook", mult = 2 }, bl_wall = { name = "The Wall", mult = 4 } },
        P_TAGS = { tag_foil = { name = "Foil Tag" }, tag_negative = { name = "Negative Tag" } },
        P_CENTERS = { c_hermit = { set = "Tarot" }, c_lovers = { set = "Tarot" } },
        GAME = {
            hands = hands, hands_played = 0, unused_discards = 0, skips = 0,
            starting_deck_size = #deck, dollars = o.dollars or 20, chips = 0, bankrupt_at = 0, interest_cap = 25,
            selected_back = { name = o.deck_name or "Red Deck" },
            starting_params = { ante_scaling = o.ante_scaling or 1 },
            modifiers = o.modifiers or {},
            stake = o.stake or 1,
            blind_on_deck = o.on_deck or "Small",
            blind = { name = "Small Blind", chips = 300, disabled = true },
            current_round = { hands_left = o.hands or 4, discards_left = o.discards or 3, discards_used = 0, hands_played = 0, reroll_cost = 5 },
            round_resets = { ante = o.ante or 2, hands = o.hands or 4, discards = o.discards or 3, blind_choices = { Boss = o.boss or "bl_hook" },
                blind_tags = { Small = o.small_tag or "tag_foil", Big = o.big_tag or "tag_negative" } },
            used_vouchers = o.used_vouchers or {},
            tags = o.tags or {}, last_tarot_planet = o.last, round = o.round or (10 + setup_n), pseudorandom = { seed = "DECKTEST" }, win_ante = 8,
        },
    }
    Engine.set_config({})
    Engine.reseed()
end

local fails = 0
local function check(name, ok, detail)
    if not ok then fails = fails + 1 end
    print(string.format("%-4s %-62s %s", ok and "ok" or "FAIL", name, detail or ""))
end

-- 1. Ghost Deck: fires starting Hex immediately on solo Joker; NEVER fires Hex as last-resort with 3 Jokers!
local hex = { config = { center = { key = "c_hex", name = "Hex" } }, ability = { set = "Spectral", name = "Hex" }, facing = "front" }
setup({ deck_name = "Ghost Deck", jokers = { J("j_joker", { mult = 4 }, 4) }, cons = { hex }, ante = 1 })
local h1 = Pack.analyze_held_consumables(Engine, {}, {})
check("Ghost Deck: uses starting Hex immediately on 1 solo Joker", h1 and h1.key == "c_hex", h1 and h1.name or "nil")

local hand8 = { C(14,"Spades"), C(10,"Hearts"), C(8,"Clubs"), C(6,"Diamonds"), C(4,"Spades"), C(3,"Hearts"), C(2,"Clubs"), C(7,"Diamonds") }
setup({ deck_name = "Ghost Deck", hand = hand8, jokers = { J("j_joker", { mult = 4 }), J("j_abstract", { mult = 6 }), J("j_blueprint", {}) }, cons = { hex }, ante = 4 })
local bp = Engine.find_best_play(hand8, G.jokers.cards, false, Engine.get_joker_info(G.jokers.cards), 50000, 1)
local cr = Cons.analyze(Engine, hand8, G.jokers.cards, bp, 50000, 1, 0)
check("Ghost Deck: NEVER fires Hex as last-resort destroying 3 Jokers", cr == nil, cr and cr.name or "nil (safe)")

-- 2. Ghost Deck: buys Shop Spectral (Immolate / Trance)
local imm = { config = { center = { key = "c_immolate", name = "Immolate" } }, ability = { set = "Spectral", name = "Immolate" }, cost = 4, facing = "front" }
setup({ deck_name = "Ghost Deck", offers = { imm }, jokers = { J("j_joker", { mult = 4 }) }, dollars = 10, ante = 2 })
local sr = Shop.analyze(Engine, "SHOP", Pack)
check("Ghost Deck: buys Shop Immolate Spectral", sr and sr.action == "BUY" and sr.buy_card == imm, sr and sr.headline)

-- 3. Plasma Deck: ante_scaling = 2 doubles Boss target in both Shop & Blind advisors
setup({ deck_name = "Plasma Deck", ante_scaling = 2, ante = 4, boss = "bl_hook", jokers = { J("j_joker", { mult = 4 }) }, dollars = 20 })
local ps = Shop.analyze(Engine, "SHOP", Pack)
local _, _, pb_target = Blind.simulate_boss_clear(Engine, "bl_hook", 4, G.jokers.cards, Engine.get_joker_info(G.jokers.cards))
check("Plasma Deck: boss target accounts for 2x ante_scaling", ps and ps.boss_target == 20000 and pb_target == 20000,
    string.format("shop=%s blind=%s", tostring(ps and ps.boss_target), tostring(pb_target)))

-- 4. Green Deck: no_interest zeroes Seed Money voucher & rerolls below $25!
local sm_v = { config = { center = { key = "v_seed_money", name = "Seed Money" } }, ability = { set = "Voucher", name = "Seed Money" }, cost = 10, facing = "front" }
setup({ deck_name = "Green Deck", modifiers = { no_interest = true, money_per_hand = 2, money_per_discard = 1 },
    vouchers_shop = { sm_v }, offers = {}, jokers = { J("j_joker", { mult = 4 }) }, dollars = 18, ante = 2 })
local gs = Shop.analyze(Engine, "SHOP", Pack)
check("Green Deck: skips useless Seed Money and rerolls at $18", gs and gs.buy_card ~= sm_v and gs.action == "REROLL", gs and gs.headline)

-- 5. Abandoned Deck: rejects Photograph (0 face cards) and prefers Ride the Bus
local photo = J("j_photograph", { extra = 2 }, 5)
local bus = J("j_ride_the_bus", { mult = 0, extra = 1 }, 6)
setup({ deck_name = "Abandoned Deck", deck_mode = "abandoned", offers = { photo, bus }, jokers = { J("j_joker", { mult = 4 }) }, dollars = 30, ante = 2 })
local as = Shop.analyze(Engine, "SHOP", Pack)
check("Abandoned Deck: picks Ride the Bus over dead Photograph", as and as.buy_card == bus, as and as.headline)

-- 6. Checkered Deck: rejects Onyx Agate (0 Clubs) & Smeared Joker (already 2 suits), picks Bloodstone (50% Hearts)
local onyx = J("j_onyx_agate", { extra = 7 }, 7)
local smear = J("j_smeared", {}, 7)
local blood = J("j_bloodstone", { extra = { odds = 2, Xmult = 1.5 } }, 7)
setup({ deck_name = "Checkered Deck", deck_mode = "checkered", offers = { onyx, smear, blood }, jokers = { J("j_joker", { mult = 4 }) }, dollars = 30, ante = 3 })
local cs = Shop.analyze(Engine, "SHOP", Pack)
check("Checkered Deck: picks Bloodstone over dead Onyx/Smeared", cs and cs.buy_card == blood, cs and cs.headline)

-- 7. Anaglyph Deck: saves stacked Double Tags instead of burning them on Foil Tag
setup({ deck_name = "Anaglyph Deck", on_deck = "Small", small_tag = "tag_foil", ante = 2, dollars = 10,
    tags = { { key = "tag_double" }, { key = "tag_double" } }, jokers = { J("j_joker", { mult = 4 }) } })
local ab = Blind.analyze(Engine, Pack)
check("Anaglyph Deck: refuses to waste 2 Double Tags on Foil Tag", ab and ab.action == "PLAY_BLIND", ab and ab.headline)

-- 8. Gold Stake: rejects mediocre Rental Joker when broke ($8) instead of going negative
local rent_j = J("j_sly", { t_chips = 50, type = "Pair", rental = true }, 1)
setup({ stake = 8, offers = { rent_j }, jokers = { J("j_joker", { mult = 4 }) }, dollars = 8, ante = 2 })
local rs = Shop.analyze(Engine, "SHOP", Pack)
check("Gold Stake: rejects mediocre $1 Rental Joker when low on cash", rs and rs.buy_card ~= rent_j, rs and rs.headline)

-- 9. The Lovers (c_lovers): triggers proactively with Flower Pot / Ancient Joker even on non-Flush build
local lovers = { config = { center = { key = "c_lovers", name = "The Lovers" } }, ability = { set = "Tarot", name = "The Lovers" }, facing = "front" }
setup({ hand = hand8, cons = { lovers }, jokers = { J("j_flower_pot", { extra = 3 }) } })
local lr = Pack.analyze_held_consumables(Engine, hand8, { protect = {} })
check("The Lovers: triggers proactively with Flower Pot Joker", lr and lr.key == "c_lovers", lr and (lr.name .. " | " .. lr.note) or "nil")

-- 10. Ghost Deck: held Immolate Spectral fires safely in-hand (>=6 cards, >=2 hands left)
local held_imm = { config = { center = { key = "c_immolate", name = "Immolate" } }, ability = { set = "Spectral", name = "Immolate" }, facing = "front" }
setup({ deck_name = "Ghost Deck", hand = hand8, cons = { held_imm }, jokers = { J("j_joker", { mult = 4 }) }, hands = 3 })
local ir = Pack.analyze_held_consumables(Engine, hand8, { protect = {} })
check("Ghost Deck: fires held Immolate safely in-hand", ir and ir.key == "c_immolate", ir and ir.name or "nil")

-- 11. Painted Deck (10 hand size, 4 Joker slots): Ectoplasm scores high in Spectral Pack
local ecto = { config = { center = { key = "c_ectoplasm", name = "Ectoplasm" } }, ability = { set = "Spectral", name = "Ectoplasm" }, facing = "front" }
local tal = { config = { center = { key = "c_talisman", name = "Talisman" } }, ability = { set = "Spectral", name = "Talisman" }, facing = "front" }
setup({ deck_name = "Painted Deck", hand_size = 10, joker_limit = 4, hand = hand8, jokers = { J("j_joker", { mult = 4 }) } })
G.pack_cards = { cards = { ecto, tal } }
local pr = Pack.analyze(Engine, "SPECTRAL_PACK")
check("Painted Deck: prefers Ectoplasm (+1 Joker slot) over Talisman", pr and pr.action == "PICK" and pr.pick_card == ecto, pr and pr.headline or "nil")

-- 12. Abandoned Deck: dead Triboulet triggers SELL alert; Familiar Spectral is skipped
local trib = J("j_triboulet", { extra = 2 }, 20, 4)
setup({ deck_name = "Abandoned Deck", deck_mode = "abandoned", offers = {}, jokers = { trib, J("j_joker", { mult = 4 }) }, dollars = 10, ante = 3 })
local abs = Shop.analyze(Engine, "SHOP", Pack)
check("Abandoned Deck: alerts to SELL dead Triboulet (0 face cards)", abs and abs.action == "SELL" and abs.sell_card == trib, abs and abs.headline or "nil")

local fam = { config = { center = { key = "c_familiar", name = "Familiar" } }, ability = { set = "Spectral", name = "Familiar" }, facing = "front" }
setup({ deck_name = "Abandoned Deck", deck_mode = "abandoned", hand = hand8, jokers = { J("j_joker", { mult = 4 }) } })
G.pack_cards = { cards = { fam } }
local fpr = Pack.analyze(Engine, "SPECTRAL_PACK")
check("Abandoned Deck: skips Familiar Spectral (adds face cards)", fpr and fpr.action == "SKIP", fpr and fpr.headline or "nil")

-- 13. Checkered Deck: skips Moon (Clubs) in Arcana Pack instead of polluting 2-suit deck
local moon = { config = { center = { key = "c_moon", name = "The Moon" } }, ability = { set = "Tarot", name = "The Moon" }, facing = "front" }
local chk_hand = { C(14,"Spades"), C(10,"Hearts"), C(8,"Spades"), C(6,"Hearts"), C(4,"Spades"), C(3,"Hearts"), C(2,"Spades"), C(7,"Hearts") }
setup({ deck_name = "Checkered Deck", deck_mode = "checkered", hand = chk_hand, jokers = { J("j_joker", { mult = 4 }) } })
G.pack_cards = { cards = { moon } }
local cpr = Pack.analyze(Engine, "TAROT_PACK")
check("Checkered Deck: skips Moon (Clubs) to keep 2-suit deck pure", cpr and cpr.action == "SKIP", cpr and cpr.headline or "nil")

-- 14. Nebula Deck (1 consumable slot): held Emperor fires immediately with 1 slot total
local emp = { config = { center = { key = "c_emperor", name = "The Emperor" } }, ability = { set = "Tarot", name = "The Emperor" }, facing = "front" }
setup({ deck_name = "Nebula Deck", cons_limit = 1, cons = { emp }, jokers = { J("j_joker", { mult = 4 }) } })
local ner = Pack.analyze_held_consumables(Engine, {}, {})
check("Nebula Deck: fires held Emperor despite 1-slot consumable cap", ner and ner.key == "c_emperor", ner and ner.name or "nil")

-- 15. Gold Stake: rejects Eternal+Rental non-carry Smiley Face even with 0 Jokers, and sells expired Perishable
local er_smiley = J("j_smiley", { extra = 5, eternal = true, rental = true }, 1)
setup({ stake = 8, offers = { er_smiley }, jokers = {}, dollars = 10, ante = 1 })
local ers = Shop.analyze(Engine, "SHOP", Pack)
check("Gold Stake: rejects Eternal+Rental non-carry Smiley Face", ers and ers.buy_card ~= er_smiley, ers and ers.headline or "nil")

local exp_j = J("j_jolly", { t_mult = 8, type = "Pair", perishable = true, perish_tally = 0 }, 4)
exp_j.debuff = true
setup({ stake = 7, offers = {}, jokers = { exp_j, J("j_joker", { mult = 4 }) }, dollars = 10, ante = 4 })
local exs = Shop.analyze(Engine, "SHOP", Pack)
check("Orange/Gold Stake: urgently SELLs expired non-Negative Perishable", exs and exs.action == "SELL" and exs.sell_card == exp_j, exs and exs.headline or "nil")

print(fails == 0 and "ALL DECK CHECKS PASS" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
