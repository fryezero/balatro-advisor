-- usage: luajit test_endless.lua <mod dir>
-- Unit tests for v4.0.0 Endless & Record-Breaking Intelligence:
-- multi-copy AM-GM Joker ordering, large-number safety, Baron/Flush Five plays,
-- Hand-1 DNA+BP micro, pairwise synergy matrix, Invisible Joker pre-pop,
-- Perkeo tray hygiene, Campfire/Dagger active mechanics, deep deck-fixing (<30 cards),
-- held-card Cryptid & multi-Cryptid bursts, rich-cash rerolling, and Retcon Serpent fishing.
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
local BASE = {
    ["High Card"] = { 5, 1 }, ["Pair"] = { 10, 2 }, ["Two Pair"] = { 20, 2 }, ["Three of a Kind"] = { 30, 3 },
    ["Straight"] = { 30, 4 }, ["Flush"] = { 35, 4 }, ["Full House"] = { 40, 4 }, ["Four of a Kind"] = { 60, 7 },
    ["Straight Flush"] = { 100, 8 }, ["Five of a Kind"] = { 120, 12 }, ["Flush House"] = { 140, 14 }, ["Flush Five"] = { 160, 16 },
}
local AMOUNTS = { 300, 800, 2000, 5000, 11000, 20000, 35000, 50000 }
function get_blind_amount(a)
    if a <= 8 then return AMOUNTS[math.max(1, a)] end
    local e = { [9] = 110000, [10] = 560000, [11] = 7200000, [12] = 300000000, [13] = 47000000000 }
    return e[a] or (50000 * (10 ^ (a - 8)))
end

local next_id = 0
local function J(key, ab, cost, rarity, edition)
    next_id = next_id + 1
    local j = {
        config = { center = { key = key, rarity = rarity or 1, name = key } },
        ability = setmetatable(ab or {}, { __index = { set = "Joker", name = key } }),
        sell_cost = math.floor((cost or 4) / 2), cost = cost or 4,
        facing = "front", sort_id = next_id, edition = edition,
        can_sell_card = function() return true end,
    }
    return j
end
local function C(id, suit, extra)
    next_id = next_id + 1
    local ab = { effect = "Base", bonus = 0, mult = 0, x_mult = 1, h_x_mult = 0, perma_bonus = 0 }
    if extra and extra.effect == "Steel Card" then ab.effect = "Steel Card"; ab.h_x_mult = 1.5 end
    if extra and extra.effect == "Glass Card" then ab.effect = "Glass Card"; ab.x_mult = 2 end
    if extra and extra.effect == "Gold Card" then ab.effect = "Gold Card"; ab.h_dollars = 3 end
    local c = {
        base = { id = id, suit = suit, nominal = NOM[id] or id, value = tostring(id) },
        ability = ab, facing = "front", T = { x = next_id }, sort_id = next_id,
        seal = extra and extra.seal, edition = extra and extra.edition,
    }
    return c
end
local function CONS(key, set, name, extra)
    next_id = next_id + 1
    local ab = { set = set, name = name or key, consumeable = extra and extra.consumeable }
    return {
        config = { center = { key = key, name = name or key, set = set } },
        ability = ab, facing = "front", sort_id = next_id,
        cost = (extra and extra.cost) or 3, sell_cost = 1,
        edition = extra and extra.edition,
        can_sell_card = function() return true end,
        can_use_consumeable = function() return true end,
    }
end
local function make_deck(n_kings_steel, extra_plain)
    local d = {}
    for i = 1, (n_kings_steel or 4) do
        d[#d + 1] = C(13, "Hearts", { effect = "Steel Card", seal = "Red" })
    end
    local suits = { "Spades", "Hearts", "Clubs", "Diamonds" }
    for i = 1, (extra_plain or 20) do
        local r = 2 + ((i - 1) % 9)
        d[#d + 1] = C(r, suits[((i - 1) % 4) + 1])
    end
    return d
end

local setup_n = 0
local function setup(o)
    setup_n = setup_n + 1
    local hands = {}
    for name, v in pairs(BASE) do
        local lv = (o.levels and o.levels[name]) or 1
        hands[name] = {
            chips = v[1] + (lv - 1) * 15, mult = v[2] + (lv - 1) * 2,
            played = (name == (o.main_hand or "High Card")) and 10 or 0,
            level = lv, l_chips = 15, l_mult = 2, visible = true, played_this_round = 0,
        }
    end
    local deck = o.deck or make_deck(8, 20)
    G = {
        deck = { cards = deck }, playing_cards = deck,
        hand = { cards = o.hand or {}, config = { card_limit = o.hand_size or 8, highlighted_limit = 5 } },
        jokers = { cards = o.jokers or {}, config = { card_limit = o.joker_limit or 5 } },
        consumeables = { cards = o.cons or {}, config = { card_limit = o.cons_limit or 2 } },
        shop_jokers = { cards = o.offers or {} }, shop_booster = { cards = o.boosters or {} }, shop_vouchers = { cards = o.vouchers_shop or {} },
        P_BLINDS = {
            bl_hook = { name = "The Hook", mult = 2 },
            bl_wall = { name = "The Wall", mult = 4 },
            bl_serpent = { name = "The Serpent", mult = 2 },
            bl_plant = { name = "The Plant", mult = 2 },
        },
        P_TAGS = { tag_negative = { name = "Negative Tag" }, tag_double = { name = "Double Tag" } },
        P_CENTERS = {
            m_steel = { effect = "Steel Card", name = "Steel Card", config = { h_x_mult = 1.5 } },
            m_glass = { effect = "Glass Card", name = "Glass Card", config = { Xmult = 2, extra = 4 } },
        },
        GAME = {
            hands = hands, hands_played = 0, unused_discards = 0, skips = 0,
            starting_deck_size = #deck, dollars = o.dollars or 25, chips = 0, bankrupt_at = 0, interest_cap = 25,
            selected_back = { name = o.deck_name or "Red Deck" },
            starting_params = { ante_scaling = o.ante_scaling or 1 },
            modifiers = o.modifiers or {},
            stake = o.stake or 1,
            blind_on_deck = o.on_deck or "Small",
            blind = { name = o.blind_name or "Small Blind", chips = o.blind_chips or 1000, disabled = o.blind_disabled == true, boss = o.is_boss == true },
            current_round = {
                hands_left = o.hands or 4, discards_left = o.discards or 3,
                discards_used = o.discards_used or 0, hands_played = o.hands_played or 0,
                reroll_cost = o.reroll_cost or 5, mail_card = o.mail_card,
                most_played_poker_hand = o.main_hand or "High Card",
            },
            round_resets = {
                ante = o.ante or 8, hands = o.hands or 4, discards = o.discards or 3,
                blind_choices = { Boss = o.boss or "bl_hook" },
                blind_tags = { Small = "tag_negative", Big = "tag_double" },
            },
            used_vouchers = o.used_vouchers or {},
            tags = o.tags or {}, round = o.round or (30 + setup_n),
            pseudorandom = { seed = "ENDLESSTEST" }, win_ante = 8,
        },
    }
    Engine.set_config({ goal_mode = o.goal_mode or "ENDLESS", safe_farm = true, bp_micro = true })
    Engine.reseed()
end

local fails = 0
local function check(name, ok, detail)
    if not ok then fails = fails + 1 end
    print(string.format("%-4s %-64s %s", ok and "ok" or "FAIL", name, detail or ""))
end

-- 1. Large-number formatting safety
check("format_num: 1.50B / 3.96e13 / naneinf / NaN",
    Engine.format_num(1.5e9) == "1.50B"
    and Engine.format_num(3.96e13) == "3.96e13"
    and Engine.format_num(math.huge) == "naneinf"
    and Engine.format_num(0 / 0) == "0",
    table.concat({ Engine.format_num(1.5e9), Engine.format_num(3.96e13), Engine.format_num(math.huge) }, " | "))

-- 2. Exact Multi-Copy AM-GM Joker Ordering (2 Blueprints + 1 Brainstorm + Baron + Mime + Joker!)
-- With 5 Red Seal Steel Kings held, each Steel King has base (1 Steel + B Barons) triggers x (1 base + 1 Red Seal + M Mimes) retriggers!
-- Starting bad order: [Joker, BP1, BP2, Baron, Mime, BS] -> BS copies Joker (wasted!), both BPs copy Baron -> (1+3)*3 = 12 triggers/King
-- Optimal AM-GM split: 2 copies on Baron + 1 copy on Mime -> (1+3)*(2+2) = 16 triggers/King -> 1.5^4 = 5.06x per King = 5.06^5 = 3,325x MORE SCORE!!
do
    local k1, k2, k3, k4, k5 = C(13, "Hearts", { effect = "Steel Card", seal = "Red" }),
        C(13, "Spades", { effect = "Steel Card", seal = "Red" }),
        C(13, "Clubs", { effect = "Steel Card", seal = "Red" }),
        C(13, "Diamonds", { effect = "Steel Card", seal = "Red" }),
        C(13, "Hearts", { effect = "Steel Card", seal = "Red" })
    local c3 = C(3, "Clubs")
    local hand = { c3, k1, k2, k3, k4, k5 }
    local j_plain = J("j_joker", { mult = 4 })
    local bp1, bp2 = J("j_blueprint", {}), J("j_blueprint", {})
    local bs = J("j_brainstorm", {})
    local baron = J("j_baron", { extra = 1.5 })
    local mime = J("j_mime", {})
    local bad_jokers = { j_plain, bp1, bp2, baron, mime, bs }
    setup({ hand = hand, jokers = bad_jokers, joker_limit = 6, levels = { ["High Card"] = 10 } })
    local base_r = Engine.simulate({ c3 }, hand, bad_jokers, false)
    local opt = Engine.optimize_jokers({ c3 }, hand, bad_jokers, false)
    local ratio = (opt and base_r and base_r.ev > 0) and (opt.score.ev / base_r.ev) or 0
    check("optimize_jokers: 2 BP + BS + Baron + Mime AM-GM split (>1000x!)",
        opt ~= nil and ratio > 1000,
        string.format("base=%s opt=%s (%.0fx)", Engine.format_num(base_r.ev), opt and Engine.format_num(opt.score.ev) or "nil", ratio))
end

-- 3. Baron/Mime 1-card High Card protection (never plays Pair of Steel Kings over 1 plain 3!)
do
    local k1, k2, k3, k4 = C(13, "Hearts", { effect = "Steel Card", seal = "Red" }),
        C(13, "Spades", { effect = "Steel Card", seal = "Red" }),
        C(13, "Clubs", { effect = "Steel Card", seal = "Red" }),
        C(13, "Diamonds", { effect = "Steel Card", seal = "Red" })
    local c3 = C(3, "Clubs")
    local hand = { k1, k2, k3, k4, c3 }
    local jokers = { J("j_baron", { extra = 1.5 }), J("j_mime", {}) }
    setup({ hand = hand, jokers = jokers, levels = { ["High Card"] = 5, ["Four of a Kind"] = 1 } })
    local bp = Engine.find_best_play(hand, jokers, false, Engine.get_joker_info(jokers), 1e6, 4)
    check("Baron+Mime: plays 1 non-King High Card to keep all 4 Steel Kings",
        bp and #bp.cards == 1 and bp.cards[1] == c3,
        bp and (bp.hand_name .. " (" .. Engine.format_cards(bp.cards) .. ") = " .. Engine.format_num(bp.ev)) or "nil")
end

-- 4. Flush Five candidate generated even when off-suit Polychrome card of same rank exists
do
    local kh1, kh2, kh3, kh4, kh5 = C(13, "Hearts"), C(13, "Hearts"), C(13, "Hearts"), C(13, "Hearts"), C(13, "Hearts")
    local ks_poly = C(13, "Spades", { edition = { polychrome = true } })
    local hand = { ks_poly, kh1, kh2, kh3, kh4, kh5 }
    local jokers = { J("j_triboulet", { extra = 2 }) }
    setup({ hand = hand, jokers = jokers, levels = { ["Flush Five"] = 8, ["Five of a Kind"] = 1 } })
    local bp = Engine.find_best_play(hand, jokers, false, Engine.get_joker_info(jokers), 1e7, 4)
    check("Flush Five: picks 5 Hearts over 4 Hearts + 1 Poly Spade 5oaK",
        bp and bp.hand_name == "Flush Five",
        bp and (bp.hand_name .. " = " .. Engine.format_num(bp.ev)) or "nil")
end

-- 5. Hand-1 DNA + Blueprint hand-size boost with Baron + Steel King (even before beats_blind!)
do
    local rk = C(13, "Hearts", { effect = "Steel Card", seal = "Red" })
    local hand = { rk, C(2, "Spades"), C(4, "Clubs"), C(6, "Diamonds"), C(8, "Hearts"), C(9, "Spades") }
    local jokers = { J("j_baron", { extra = 1.5 }), J("j_blueprint", {}), J("j_dna", {}) }
    setup({ hand = hand, jokers = jokers, blind_chips = 1e9, hands = 4, hands_played = 0, discards = 0 })
    local res = Engine.analyze()
    check("DNA+BP Hand 1: copies Red Seal Steel King into hand before beats_blind",
        res and res.action == "FARM_PLAY" and res.farm_rec and res.farm_rec.cards[1] == rk and res.bp_micro_note and res.bp_micro_note:find("DNA") ~= nil,
        res and (res.action .. " | " .. tostring(res.reason) .. " | " .. tostring(res.bp_micro_note)) or "nil")
end

-- 6. Pairwise Synergy Matrix: Baron strongly buys Mime; Triboulet strongly buys Sock & Buskin
do
    local mime = J("j_mime", {}, 5, 2)
    local plain = J("j_jolly", { t_mult = 8, type = "Pair" }, 3, 1)
    setup({ jokers = { J("j_baron", { extra = 1.5 }) }, offers = { plain, mime }, dollars = 40, ante = 5 })
    local sr = Shop.analyze(Engine, "SHOP", Pack)
    check("Synergy Matrix: Baron buys Mime over Jolly", sr and sr.buy_card == mime, sr and sr.headline)
end

-- 7. Invisible Joker Pre-Pop: sells weak non-core Joker BEFORE popping 2/2 Invisible Joker!
do
    local bp = J("j_blueprint", {}, 10, 3)
    local baron = J("j_baron", { extra = 1.5 }, 8, 3)
    local weak = J("j_jolly", { t_mult = 8, type = "Pair" }, 3, 1)
    local invis = J("j_invisible", { invis_rounds = 2, extra = 2 }, 8, 3)
    setup({ jokers = { bp, baron, weak, invis }, offers = {}, dollars = 30, ante = 5, blind_chips = 5000 })
    local sr = Shop.analyze(Engine, "SHOP", Pack)
    check("Invisible Pre-Pop: sells weak Jolly BEFORE popping Invisible Joker",
        sr and sr.action == "SELL" and sr.sell_card == weak,
        sr and sr.headline or "nil")
end

-- 8. Perkeo Tray Hygiene: sells junk Tower in Shop so Perkeo 100% copies Cryptid!
do
    local cryptid = CONS("c_cryptid", "Spectral", "Cryptid")
    local tower = CONS("c_tower", "Tarot", "The Tower")
    setup({ jokers = { J("j_perkeo", {}, 20, 4), J("j_baron", { extra = 1.5 }, 8, 3) },
        cons = { cryptid, tower }, offers = {}, dollars = 20, ante = 8 })
    local sr = Shop.analyze(Engine, "SHOP", Pack)
    check("Perkeo Tray Hygiene: sells junk Tower to keep Cryptid pure",
        sr and sr.action == "SELL" and sr.sell_card == tower,
        sr and sr.headline or "nil")
end

-- 9. Deep Deck-Fixing: Hanged Man STILL thins below 30 cards (24-card deck) & protects Steel Kings!
do
    local deck24 = make_deck(8, 16) -- 24 cards (< old 30-card floor!)
    local k1 = C(13, "Hearts", { effect = "Steel Card", seal = "Red" })
    local junk1, junk2 = C(3, "Clubs"), C(4, "Diamonds")
    local hand = { k1, junk1, junk2, C(7, "Spades"), C(8, "Hearts") }
    local hm = CONS("c_hanged_man", "Tarot", "The Hanged Man")
    setup({ deck = deck24, hand = hand, jokers = { J("j_baron", { extra = 1.5 }) }, cons = { hm }, ante = 9 })
    local pr = Pack.analyze_held_consumables(Engine, hand, { protect = { [k1] = true } })
    local hit_king = false
    for _, tc in ipairs((pr and pr.targets) or {}) do if tc == k1 then hit_king = true end end
    check("Deep Deck-Fixing: Hanged Man thins 24-card deck (<30) & spares Steel King",
        pr and pr.key == "c_hanged_man" and #pr.targets == 2 and not hit_king,
        pr and (pr.name .. " on " .. Engine.format_cards(pr.targets)) or "nil")
end

-- 10. Held-Card Cryptid & Multi-Cryptid Record Burst (Baron+Mime!)
do
    local rk = C(13, "Hearts", { effect = "Steel Card", seal = "Red" })
    local c3 = C(3, "Clubs")
    local hand = { c3, rk, C(5, "Diamonds"), C(6, "Spades"), C(7, "Clubs") }
    local jokers = { J("j_baron", { extra = 1.5 }), J("j_mime", {}) }
    local cr1 = CONS("c_cryptid", "Spectral", "Cryptid", { edition = { negative = true } })
    local cr2 = CONS("c_cryptid", "Spectral", "Cryptid", { edition = { negative = true } })
    local cr3 = CONS("c_cryptid", "Spectral", "Cryptid", { edition = { negative = true } })
    setup({ hand = hand, jokers = jokers, cons = { cr1, cr2, cr3 }, levels = { ["High Card"] = 10 }, ante = 11 })
    local bp = Engine.find_best_play(hand, jokers, false, Engine.get_joker_info(jokers), 1e7, 1)
    -- Target Blind larger than 1 Cryptid (~200K) but beaten by 3 Cryptids (>10M!)
    local target_need = bp.ev * 200
    local cr = Cons.analyze(Engine, hand, jokers, bp, target_need, 1, 0)
    check("Multi-Cryptid Burst: targets HELD Red Seal Steel King for 3x burst!",
        cr and cr.key == "c_cryptid" and cr.targets and cr.targets[1] == rk and cr.beats_blind,
        cr and (cr.name .. " on " .. Engine.format_cards(cr.targets) .. " -> " .. Engine.format_num(cr.score.ev) .. " (" .. tostring(cr.note) .. ")") or "nil")
end

-- 11. Endless Rich-Cash Reroll Scaling: $200 cash with $18 reroll cost STILL rerolls!
do
    setup({ jokers = { J("j_baron", { extra = 1.5 }), J("j_mime", {}) }, offers = {},
        dollars = 200, reroll_cost = 18, ante = 10, goal_mode = "ENDLESS" })
    local sr = Shop.analyze(Engine, "SHOP", Pack)
    check("Endless Rich Cash: rerolls at $18 cost when holding $200",
        sr and sr.action == "REROLL",
        sr and sr.headline or "nil")
end

-- 12. Retcon Serpent Protection: NEVER rerolls away from The Serpent with Baron+Mime in Endless!
do
    setup({ jokers = { J("j_baron", { extra = 1.5 }), J("j_mime", {}) },
        on_deck = "Boss", boss = "bl_serpent", dollars = 100, ante = 11,
        used_vouchers = { v_retcon = true }, goal_mode = "ENDLESS" })
    local br = Blind.analyze(Engine, Pack)
    check("Retcon Serpent Exploit: keeps The Serpent with Baron+Mime in Endless",
        br and br.action == "PLAY_BLIND" and br.subline:find("SERPENT") ~= nil,
        br and (br.action .. " | " .. br.subline) or "nil")
end

print(fails == 0 and "\nALL ENDLESS / RECORD CHECKS PASS" or string.format("\n%d FAILED", fails))
os.exit(fails == 0 and 0 or 1)
