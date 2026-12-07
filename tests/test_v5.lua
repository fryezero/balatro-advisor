-- usage: luajit test_v5.lua <mod dir>
-- Unit tests for v5.0.0 Intelligence, Determinism, Gold Stake, and Auto-Endless upgrades.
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
    return {
        config = { center = { key = key, rarity = rarity or 1, name = key } },
        ability = setmetatable(ab or {}, { __index = { set = "Joker", name = key } }),
        sell_cost = math.floor((cost or 4) / 2), cost = cost or 4,
        facing = "front", sort_id = next_id, edition = edition,
        can_sell_card = function() return true end,
    }
end
local function C(id, suit, extra)
    next_id = next_id + 1
    local ab = { effect = (extra and extra.effect) or "Base", bonus = 0, mult = 0, x_mult = 1, h_x_mult = 0, perma_bonus = 0 }
    if ab.effect == "Steel Card" then ab.h_x_mult = 1.5
    elseif ab.effect == "Glass Card" then ab.x_mult = 2
    elseif ab.effect == "Bonus Card" then ab.bonus = 30
    elseif ab.effect == "Mult Card" then ab.mult = 4 end
    return {
        base = { id = id, suit = suit, nominal = NOM[id] or id, value = tostring(id) },
        ability = ab, facing = "front", T = { x = next_id }, sort_id = next_id,
        seal = extra and extra.seal, edition = extra and extra.edition,
    }
end
local function CONS(key, set, name, extra)
    next_id = next_id + 1
    return {
        config = { center = { key = key, name = name or key, set = set } },
        ability = { set = set, name = name or key, consumeable = extra and extra.consumeable },
        facing = "front", sort_id = next_id,
        cost = (extra and extra.cost) or 3, sell_cost = 1,
        edition = extra and extra.edition,
        can_sell_card = function() return true end,
        can_use_consumeable = function() return true end,
    }
end
local function std_deck()
    local d = {}
    local suits = { "Spades", "Hearts", "Clubs", "Diamonds" }
    for _, s in ipairs(suits) do
        for r = 2, 14 do d[#d + 1] = C(r, s) end
    end
    return d
end

local setup_n = 0
local function setup(o)
    setup_n = setup_n + 1
    local hands = {}
    for name, v in pairs(BASE) do
        local lv = (o.levels and o.levels[name]) or 1
        local pl = (o.played and o.played[name]) or ((name == (o.main_hand or "Pair")) and 10 or 0)
        hands[name] = {
            chips = v[1] + (lv - 1) * 15, mult = v[2] + (lv - 1) * 2,
            played = pl, level = lv, l_chips = 15, l_mult = 2, visible = true, played_this_round = 0,
        }
    end
    local deck = o.deck or std_deck()
    G = {
        deck = { cards = deck }, playing_cards = deck,
        hand = { cards = o.hand or {}, config = { card_limit = o.hand_size or 8, highlighted_limit = 5 } },
        jokers = { cards = o.jokers or {}, config = { card_limit = o.joker_limit or 5 } },
        consumeables = { cards = o.cons or {}, config = { card_limit = o.cons_limit or 2 } },
        shop_jokers = { cards = o.offers or {} }, shop_booster = { cards = o.boosters or {} }, shop_vouchers = { cards = o.vouchers_shop or {} },
        P_BLINDS = {
            bl_hook = { name = "The Hook", mult = 2 },
            bl_wall = { name = "The Wall", mult = 4 },
            bl_plant = { name = "The Plant", mult = 2 },
            bl_head = { name = "The Head", mult = 2 },
            bl_mouth = { name = "The Mouth", mult = 2 },
            bl_serpent = { name = "The Serpent", mult = 2 },
        },
        P_TAGS = {
            tag_negative = { name = "Negative Tag" },
            tag_double = { name = "Double Tag" },
            tag_charm = { name = "Charm Tag" },
            tag_economy = { name = "Economy Tag" },
        },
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
            won = o.won == true,
            win_ante = o.win_ante or 8,
            blind_on_deck = o.on_deck or "Small",
            blind = { name = o.blind_name or "Small Blind", chips = o.blind_chips or 1000, disabled = o.blind_disabled == true, boss = o.is_boss == true, only_hand = o.only_hand },
            current_round = {
                hands_left = o.hands or 4, discards_left = o.discards or 3,
                hands_played = o.hands_played or 0, discards_used = o.discards_used or 0,
                reroll_cost = o.reroll_cost or 5,
                most_played_poker_hand = o.main_hand or "Pair",
                castle_card = { suit = "Hearts" },
            },
            round_resets = {
                ante = o.ante or 4, hands = o.max_hands or o.hands or 4, discards = o.max_discards or o.discards or 3,
                blind_choices = { Boss = o.boss_key or "bl_hook" },
                blind_tags = o.blind_tags or { Small = "tag_charm", Big = "tag_economy" },
                blind_states = o.blind_states or { Small = "Upcoming", Big = "Upcoming", Boss = "Upcoming" },
                boss_rerolled = false,
            },
            used_vouchers = o.used_vouchers or {},
            tags = o.tags or {},
            pseudorandom = { seed = "V5T" .. tostring(setup_n) },
            round = o.round or 10,
        },
    }
    Engine.set_config({ goal_mode = o.goal_mode or "ANTE8", safe_farm = true, bp_micro = true })
    Engine.reseed()
end

local fails = 0
local function check(name, cond, detail)
    if cond then
        io.write(string.format("ok   %-64s %s\n", name, detail or ""))
    else
        fails = fails + 1
        io.write(string.format("FAIL %-64s %s\n", name, detail or ""))
    end
end

-- 1. FastSim: Mystic Summit forward-sim (+15 Mult when is_future_sim=true and no Banner/Delayed Grat)
do
    local ms = J("j_mystic_summit", { mult = 15, extra = { mult = 15, d_remaining = 0 } }, 5)
    setup({ jokers = { ms }, discards = 3 })
    local c1, c2 = C(14, "Spades"), C(14, "Hearts")
    local r_live = Engine.simulate_fast({ c1, c2 }, { c1, c2 }, { ms }, false, nil, false)
    local r_fut = Engine.simulate_fast({ c1, c2 }, { c1, c2 }, { ms }, false, nil, true)
    check("FastSim: Mystic Summit scores +15 Mult in future_sim",
        r_live.ev < r_fut.ev and r_fut.ev == (10 + 11 + 11) * (2 + 15),
        string.format("live=%d fut=%d", r_live.ev, r_fut.ev))
end

-- 2. FastSim: hands_left_override = 1 activates Acrobat 3x in live outlook
do
    local ac = J("j_acrobat", { extra = 3 }, 6, 2)
    setup({ jokers = { ac }, hands = 3 })
    local c1, c2 = C(14, "Spades"), C(14, "Hearts")
    local env3 = FastSim.make_env({ ac }, nil, false, nil, 3)
    local env1 = FastSim.make_env({ ac }, nil, false, nil, 1)
    local r3 = Engine.simulate_fast({ c1, c2 }, { c1, c2 }, { ac }, false, nil, false, env3)
    local r1 = Engine.simulate_fast({ c1, c2 }, { c1, c2 }, { ac }, false, nil, false, env1)
    check("FastSim: hands_left_override=1 triggers Acrobat 3x",
        r1.ev == r3.ev * 3, string.format("h3=%d h1=%d", r3.ev, r1.ev))
end

-- 3. Auto-Endless Mode: Engine.is_endless_mode() flips true when G.GAME.won or ante > win_ante
do
    setup({ ante = 5, won = false, goal_mode = "ANTE8" })
    local m1 = Engine.is_endless_mode()
    setup({ ante = 8, won = true, goal_mode = "ANTE8" })
    local m2 = Engine.is_endless_mode()
    setup({ ante = 9, won = false, goal_mode = "ANTE8" })
    local m3 = Engine.is_endless_mode()
    check("Engine.is_endless_mode auto-activates after Ante 8 win",
        (not m1) and m2 and m3, string.format("a5=%s won=%s a9=%s", tostring(m1), tostring(m2), tostring(m3)))
end

-- 4. AdvisorEngine: Blackboard 3x candidate generated in ultra_fast mode
do
    local bb = J("j_blackboard", { extra = 3 }, 6, 2)
    local hand = { C(13, "Hearts"), C(12, "Diamonds"), C(11, "Hearts"), C(9, "Spades"), C(8, "Clubs"), C(7, "Spades"), C(6, "Clubs"), C(2, "Spades") }
    setup({ jokers = { bb }, hand = hand })
    local ji = Engine.get_joker_info({ bb })
    local cands = Engine.generate_play_candidates(hand, 5, nil, ji, true, true)
    local found_clear = false
    for _, play in ipairs(cands) do
        local reds = 0
        for _, c in ipairs(play) do
            if c.base.suit == "Hearts" or c.base.suit == "Diamonds" then reds = reds + 1 end
        end
        if reds == 3 then found_clear = true; break end
    end
    check("Engine ultra_fast: generates Blackboard red-clearing candidate", found_clear, "cands=" .. #cands)
end

-- 5. AdvisorEngine: Trading Card + Canio safe-farm destroys plain face card
do
    local tc = J("j_trading", {}, 6, 2)
    local ca = J("j_caino", { caino_xmult = 2, extra = 1 }, 20, 4)
    local hand = { C(14, "Spades"), C(14, "Hearts"), C(14, "Clubs"), C(12, "Diamonds"), C(3, "Clubs"), C(4, "Spades"), C(5, "Hearts"), C(6, "Diamonds") }
    setup({ jokers = { tc, ca }, hand = hand, blind_chips = 150, hands = 4, discards = 3, discards_used = 0 })
    local res = Engine.analyze(hand, { tc, ca })
    local fc = res and res.farm_rec and res.farm_rec.cards
    local destroys_q = res and res.action == "FARM_DISCARD" and fc and #fc == 1 and fc[1].base.id == 12
    check("Engine Safe-Farm: Trading Card + Canio destroys plain Queen",
        destroys_q, res and (res.action .. " | " .. tostring(res.reason)) or "nil")
end

-- 6. ShopAdvisor: Negative Joker is NEVER selected as sell_card for SWAP when free_slots == 0
do
    local neg_j = J("j_joker", { mult = 4 }, 4, 1, { negative = true })
    local weak = J("j_jolly", { t_mult = 8, type = "Pair" }, 3, 1)
    local c1 = J("j_abstract", { extra = 3 }, 4, 1)
    local c2 = J("j_blue_joker", { extra = 2 }, 5, 1)
    local c3 = J("j_card_sharp", { extra = { Xmult = 3 } }, 6, 2)
    local c4 = J("j_cavendish", { extra = { Xmult = 3, odds = 1000 } }, 4, 1)
    local offer = J("j_blueprint", {}, 10, 3)
    -- 6 jokers in 6 slots (5 base + 1 negative -> free_slots = 0)
    setup({ jokers = { neg_j, weak, c1, c2, c3, c4 }, joker_limit = 6, offers = { offer }, dollars = 30, ante = 5 })
    local rec = Shop.analyze(Engine, Pack, false)
    local sold_neg = rec and rec.sell_card == neg_j
    check("ShopAdvisor: never sells Negative Joker to free a slot on SWAP",
        not sold_neg, rec and (rec.action .. " sell=" .. tostring(rec.sell_card and rec.sell_card.config.center.key)) or "nil")
end

-- 7. ShopAdvisor: Gold Stake sell_alerts NEVER auto-sells Rental Blackboard (3x carry!)
do
    local r_bb = J("j_blackboard", { extra = 3, rental = true }, 1, 2)
    local r_jolly = J("j_jolly", { t_mult = 8, type = "Pair", rental = true }, 1, 1)
    setup({ jokers = { r_bb, r_jolly }, dollars = 2, stake = 8, ante = 4 })
    local rec = Shop.analyze(Engine, Pack, false)
    local sold_bb = rec and rec.action == "SELL" and rec.sell_card == r_bb
    check("Gold Stake: sell_alerts never auto-sells Rental Blackboard",
        not sold_bb, rec and (rec.action .. " " .. tostring(rec.headline)) or "nil")
end

-- 8. ShopAdvisor: Gold Stake rejects Eternal zero-score trap (Eternal Juggler)
do
    local ej = J("j_juggler", { h_size = 1, eternal = true }, 4, 1)
    local j1 = J("j_abstract", { extra = 3 }, 4, 1)
    setup({ jokers = { j1 }, offers = { ej }, dollars = 20, stake = 8, ante = 3 })
    local rec = Shop.analyze(Engine, Pack, false)
    check("Gold Stake: rejects Eternal zero-score Juggler trap",
        rec and rec.buy_card ~= ej, rec and (rec.action .. " " .. tostring(rec.headline)) or "nil")
end

-- 9. ShopAdvisor: Black Deck Ante 1 with 0 Jokers skips Blueprint if it drains cash <$5
do
    local bp = J("j_blueprint", {}, 10, 3)
    setup({ jokers = {}, offers = { bp }, dollars = 10, deck_name = "Black Deck", hands = 3, max_hands = 3, ante = 1, joker_limit = 6 })
    local rec = Shop.analyze(Engine, Pack, false)
    check("Black Deck Ante 1: skips 0-score Blueprint when it drains to $0",
        rec and rec.buy_card ~= bp, rec and (rec.action .. " " .. tostring(rec.headline)) or "nil")
end

-- 10. PackAdvisor: Anti-hijack prevents unplayed Lv.3 Flush from overriding played Pair
do
    setup({
        main_hand = "Pair",
        levels = { ["Pair"] = 2, ["Flush"] = 3 },
        played = { ["Pair"] = 14, ["Flush"] = 0 },
    })
    local prof = Pack.get_build_profile(Engine)
    check("PackAdvisor: unplayed Lv.3 Flush does not hijack played Pair",
        prof.primary_hand == "Pair", "primary=" .. tostring(prof.primary_hand))
end

-- 11. PackAdvisor: Canio + Hanged Man targets plain Face Cards over low junk
do
    local ca = J("j_caino", { caino_xmult = 1, extra = 1 }, 20, 4)
    local hand = { C(13, "Hearts"), C(12, "Spades"), C(2, "Clubs"), C(3, "Diamonds"), C(4, "Hearts"), C(5, "Spades") }
    local hm = CONS("c_hanged_man", "Tarot", "The Hanged Man")
    setup({ jokers = { ca }, hand = hand, cons = { hm }, ante = 4 })
    local held = Pack.analyze_held_consumables(Engine, hand, {})
    local hits_faces = held and held.targets and #held.targets == 2
        and held.targets[1].base.id >= 11 and held.targets[2].base.id >= 11
    check("PackAdvisor: Canio + held Hanged Man destroys plain face cards",
        hits_faces, held and (held.name .. " -> " .. tostring(held.note)) or "nil")
end

-- 12. PackAdvisor: Held Chariot upgrades cheap Bonus Card on Red Seal King!
do
    local baron = J("j_baron", { extra = 1.5 }, 8, 3)
    local k_bonus_red = C(13, "Hearts", { effect = "Bonus Card", seal = "Red" })
    local hand = { k_bonus_red, C(2, "Clubs"), C(3, "Diamonds"), C(4, "Spades"), C(5, "Hearts") }
    local chariot = CONS("c_chariot", "Tarot", "The Chariot")
    setup({ jokers = { baron }, hand = hand, cons = { chariot }, goal_mode = "ENDLESS", ante = 9 })
    local held = Pack.analyze_held_consumables(Engine, hand, {})
    local upgraded = held and held.targets and held.targets[1] == k_bonus_red
    check("PackAdvisor: Chariot upgrades Bonus Red-Seal King to Steel",
        upgraded, held and (held.name .. " -> " .. tostring(held.note)) or "nil")
end

-- 13. PackAdvisor: Suit Tarot never converts cards into active Boss's debuffed suit (The Head = Hearts)
do
    local hand = { C(14, "Spades"), C(13, "Spades"), C(12, "Clubs"), C(11, "Clubs"), C(10, "Diamonds") }
    local sun = CONS("c_sun", "Tarot", "The Sun")
    setup({ hand = hand, cons = { sun }, main_hand = "Flush", boss_key = "bl_head", blind_name = "The Head", is_boss = true })
    local held = Pack.analyze_held_consumables(Engine, hand, {})
    check("PackAdvisor: The Sun does not convert into The Head's debuffed Hearts",
        held == nil, held and held.name or "held=nil (safe)")
end

-- 14. BlindAdvisor: Anaglyph Endless holds 2+ Double Tags for Negative Tag instead of Charm Tag
do
    local bp = J("j_blueprint", {}, 10, 3)
    local ph = J("j_photograph", { extra = 2 }, 5, 1)
    local ch = J("j_hanging_chad", { extra = 2 }, 4, 1)
    setup({
        jokers = { bp, ph, ch }, deck_name = "Anaglyph Deck", goal_mode = "ENDLESS", ante = 8,
        on_deck = "Small", blind_tags = { Small = "tag_charm", Big = "tag_negative" },
        tags = { { key = "tag_double", name = "Double Tag" }, { key = "tag_double", name = "Double Tag" } },
    })
    local rec = Blind.analyze(Engine, Pack)
    check("BlindAdvisor: Anaglyph Endless holds Double Tags past Charm Tag",
        rec and rec.action == "PLAY_BLIND", rec and (rec.action .. " " .. tostring(rec.headline)) or "nil")
end

print("\n" .. (fails == 0 and "ALL V5.0.0 CHECKS PASS" or (fails .. " V5.0.0 CHECKS FAILED")))
os.exit(fails == 0 and 0 or 1)
