-- usage: luajit test_analyze.lua <mod dir>
-- Runs the full hand analysis on a stubbed game state: catches runtime errors in the decision code
-- and checks a few behaviours that should always hold.
local mod = arg[1]
local FastSim = assert(loadfile(mod .. "/fast_sim.lua"))()
local Engine = assert(loadfile(mod .. "/advisor_engine.lua"))()
Engine.set_fast_sim(FastSim)
Engine.set_yield_enabled(false)

local NOM = { [11] = 10, [12] = 10, [13] = 10, [14] = 11 }
local BASE = { ["High Card"] = { 5, 1 }, ["Pair"] = { 10, 2 }, ["Two Pair"] = { 20, 2 }, ["Three of a Kind"] = { 30, 3 },
    ["Straight"] = { 30, 4 }, ["Flush"] = { 35, 4 }, ["Full House"] = { 40, 4 }, ["Four of a Kind"] = { 60, 7 },
    ["Straight Flush"] = { 100, 8 }, ["Five of a Kind"] = { 120, 12 }, ["Flush House"] = { 140, 14 }, ["Flush Five"] = { 160, 16 } }

local function setup(o)
    local hands = {}
    for name, v in pairs(BASE) do
        hands[name] = { chips = v[1], mult = v[2], played = 0, level = 1, l_chips = 10, l_mult = 1, visible = true, played_this_round = 0 }
    end
    local all, deck, hand = {}, {}, {}
    local want = {}
    for _, h in ipairs(o.hand) do want[h] = true end
    local x = 0
    for _, s in ipairs({ "Spades", "Hearts", "Clubs", "Diamonds" }) do
        for id = 2, 14 do
            x = x + 1
            local name = tostring(id) .. s:sub(1, 1)
            local c = { base = { id = id, suit = s, nominal = NOM[id] or id, value = tostring(id) }, ability = { effect = "Base" }, facing = "back", T = { x = x }, name = name }
            all[#all + 1] = c
            if want[name] then c.facing = "front"; hand[#hand + 1] = c else deck[#deck + 1] = c end
        end
    end
    assert(#hand == #o.hand, "hand card names must look like 14S, 7H, 10C")
    G = {
        deck = { cards = deck }, playing_cards = all,
        hand = { cards = hand, config = { card_limit = 8, highlighted_limit = 5 } },
        jokers = { cards = o.jokers or {}, config = { card_limit = 5 } },
        consumeables = { cards = {}, config = { card_limit = 2 } },
        GAME = { hands = hands, hands_played = 0, starting_deck_size = 52, dollars = 4, chips = 0,
            blind = { name = o.blind or "Small Blind", chips = o.needed or 300 },
            current_round = { hands_left = o.hands_left or 4, discards_left = o.discards_left or 3, discards_used = 0, hands_played = 0 },
            round_resets = { ante = 1 }, used_vouchers = {}, round = 1, pseudorandom = { seed = "TEST" } },
    }
    Engine.reseed()
end

local fails = 0
local function check(name, ok, detail)
    if not ok then fails = fails + 1 end
    print(string.format("%-4s %-58s %s", ok and "ok" or "FAIL", name, detail or ""))
end
local function names(cards)
    local out = {}
    for i, c in ipairs(cards or {}) do out[i] = c.name end
    table.sort(out)
    return table.concat(out, " ")
end

-- 1. A hand that already beats the blind is simply played
setup({ hand = { "14S", "14H", "14C", "14D", "13S", "7H", "5C", "2D" }, needed = 300 })
local r = Engine.analyze()
check("four Aces vs 300: play and win", r and r.action == "PLAY" and r.beats_blind, r and (r.best_play.hand_name .. " " .. r.best_play.min))

-- 2. A weak hand with discards available and a big target: dig, do not play
setup({ hand = { "2S", "4H", "7C", "9D", "11S", "13H", "3C", "6D" }, needed = 600 })
r = Engine.analyze()
check("junk hand, 3 discards, 600 needed: discard", r and r.action == "DISCARD", r and (r.action .. " | " .. tostring(r.reason)))
check("a chance of clearing is reported", r and type(r.clear_p) == "number" and r.clear_p >= 0 and r.clear_p <= 1, r and string.format("%.0f%%", (r.clear_p or -1) * 100))

-- 3. No discards left, a pair that will not finish the blind: the play should carry junk along
setup({ hand = { "13S", "13H", "2C", "4D", "7S", "9H", "3C", "6D" }, needed = 150, discards_left = 0 })
r = Engine.analyze()
local played = r and r.best_play and r.best_play.cards or {}
check("pair of Kings, no discards, 150 needed: play the Pair", r and r.best_play.hand_name == "Pair" and r.action == "PLAY", r and r.action)
check("... and throws unwanted cards in with it", r and r.action == "PLAY" and #played > 2 and #(r.best_play.dumped or {}) > 0, names(played))
local kept_kings = 0
for _, c in ipairs(played) do if c.base.id == 13 then kept_kings = kept_kings + 1 end end
check("... both Kings are in the play", kept_kings == 2)

-- 4. Final hand: nothing is dumped (there is no next draw to improve)
setup({ hand = { "13S", "13H", "2C", "4D", "7S", "9H", "3C", "6D" }, needed = 2000, discards_left = 0, hands_left = 1 })
r = Engine.analyze()
check("final hand: no cards dumped", r and #(r.best_play.dumped or {}) == 0, r and names(r.best_play.cards))

-- 5. The Mouth locks the round to the first hand type played. Opening with a Full House that cannot
--    be repeated loses; a type that can be made again should be chosen instead.
local function J(key, ab) return { config = { center = { key = key, rarity = 1 } }, ability = ab or {}, sell_cost = 2 } end
setup({ hand = { "11S", "11D", "10S", "10C", "10D", "7S", "4H", "2S" }, needed = 1700, blind = "The Mouth",
    jokers = { J("j_jolly", { t_mult = 8, type = "Pair" }) } })
r = Engine.analyze()
check("The Mouth: does not open with an unrepeatable Full House", r and r.best_play.hand_name ~= "Full House",
    r and (r.best_play.hand_name .. " | " .. tostring(r.boss_tip)))

-- 6. The Mouth already locked to Pair, nine cards in hand including a Full House: the legal play is
--    a Pair, never a zero-scoring hand
setup({ hand = { "7S", "7C", "2S", "2H", "2D", "12D", "6H", "10H", "13C" }, needed = 5000, blind = "The Mouth", discards_left = 0 })
G.GAME.blind.only_hand = "Pair"
r = Engine.analyze()
check("The Mouth locked to Pair with 9 cards: plays a Pair", r and r.best_play.hand_name == "Pair" and r.best_play.ev > 0,
    r and (r.best_play.hand_name .. " " .. tostring(r.best_play.ev) .. " | " .. names(r.best_play.cards)))

-- 7. Deliberate safe scaling-hand farm: Green Joker with guaranteed winning hand + spare card farms +1 Mult first when econ is built
setup({ hand = { "14S", "14H", "14C", "14D", "13S", "7H", "5C", "2D" }, needed = 300, hands_left = 4, discards_left = 0,
    jokers = { J("j_green_joker", { mult = 5, extra = { hand_add = 1, discard_sub = 1 } }) } })
G.GAME.dollars = 25
r = Engine.analyze()
check("Green Joker safe pre-win scaling farm plays 1 spare card first", r and r.action == "FARM_PLAY" and r.farm_rec and #r.farm_rec.cards == 1,
    r and (r.action .. " | " .. tostring(r.reason)))

-- 8. The Serpent: discarding 1 card (+2 net hand size) is generated and prioritized on a weak hand
setup({ hand = { "2S", "4H", "7C", "9D", "11S", "13H", "3C", "6D" }, needed = 1200, blind = "The Serpent", hands_left = 3, discards_left = 2 })
r = Engine.analyze()
check("The Serpent: recommends discarding to grow hand size", r and r.action == "DISCARD" and r.best_discard ~= nil,
    r and (r.action .. " | " .. tostring(r.reason)))

-- 9. The Eye: plan_eye runs cleanly and never picks an already-played hand type
setup({ hand = { "14S", "14H", "13S", "13H", "13C", "7D", "5C", "2D" }, needed = 2000, blind = "The Eye", hands_left = 3, discards_left = 0,
    jokers = { J("j_jolly", { t_mult = 8, type = "Pair" }) } })
G.GAME.hands["Full House"].played_this_round = 1
r = Engine.analyze()
check("The Eye: skips already-played Full House type", r and r.best_play and r.best_play.hand_name ~= "Full House",
    r and (r.best_play and r.best_play.hand_name or "nil"))

-- 10. Regression: ConsumableAdvisor must NEVER yield while live G.hand cards or G.GAME.hands are patched!
-- (Previously eval_patched_hand yielded inside with_patched_cards; abandoning the coroutine left a
--  corrupted Glass card in G.hand with ability.extra = nil, crashing SMODS.pseudorandom_probability.)
local Cons = assert(loadfile(mod .. "/consumable_advisor.lua"))()
setup({ hand = { "14S", "14H", "13S", "12H", "11C", "7D", "5C", "2D" }, needed = 500, hands_left = 1, discards_left = 0 })
local base_center = { key = "c_base", name = "Default Base", effect = "Base", config = {} }
for _, c in ipairs(G.hand.cards) do c.config = { center = base_center } end
G.P_CENTERS = {
    m_glass = { key = "m_glass", name = "Glass Card", effect = "Glass Card", config = { Xmult = 2, extra = 4 } },
    m_steel = { key = "m_steel", name = "Steel Card", effect = "Steel Card", config = { h_x_mult = 1.5 } },
}
G.consumeables.cards = {
    { config = { center = { key = "c_justice", name = "Justice" } }, ability = { set = "Tarot", name = "Justice" }, facing = "front" },
    { config = { center = { key = "c_chariot", name = "The Chariot" } }, ability = { set = "Tarot", name = "The Chariot" }, facing = "front" },
    { config = { center = { key = "c_mercury", name = "Mercury" } }, ability = { set = "Planet", name = "Mercury", consumeable = { hand_type = "Pair" } }, facing = "front" },
}
local base_play = Engine.find_best_play(G.hand.cards, {}, false, Engine.get_joker_info({}), 500, 1)
local fake_t = 0
love = { timer = { getTime = function() fake_t = fake_t + 0.01; return fake_t end } }
Engine.set_yield_enabled(true)
local co = coroutine.create(function()
    return Cons.analyze(Engine, G.hand.cards, {}, base_play, 500, 1, 0)
end)
local yields, leaked_card, leaked_hand = 0, false, false
while coroutine.status(co) ~= "dead" do
    Engine.reset_frame_budget()
    local ok_co, res_co = coroutine.resume(co)
    assert(ok_co, tostring(res_co))
    if coroutine.status(co) == "suspended" then
        yields = yields + 1
        for _, c in ipairs(G.hand.cards) do
            if c.config.center ~= base_center or c.ability.effect ~= "Base" then leaked_card = true end
        end
        if G.GAME.hands["Pair"].level ~= 1 then leaked_hand = true end
    end
end
Engine.set_yield_enabled(false)
love = nil
check("ConsumableAdvisor never yields with patched G.hand or hands", yields >= 1 and not leaked_card and not leaked_hand,
    string.format("yields=%d leaked_card=%s leaked_hand=%s", yields, tostring(leaked_card), tostring(leaked_hand)))

-- 11. Ride the Bus (+0 Mult): generates & picks non-face Two Pair (10s+9s) so no face card scores!
setup({ hand = { "13S", "13H", "10S", "10H", "9C", "9D", "3C", "2D" }, needed = 500, hands_left = 4, discards_left = 0,
    jokers = { J("j_ride_the_bus", { mult = 0, extra = 1 }) } })
r = Engine.analyze()
check("Ride the Bus (+0 Mult): picks non-face Two Pair (face_scored=false)", r and r.best_play and not r.best_play.face_scored,
    r and (tostring(r.best_play.hand_name) .. ": " .. names(r.best_play.cards)))

-- 12. Boss Sell: recommends selling Luchador when facing lethal Boss Blind
local luch = J("j_luchador", {})
setup({ hand = { "13S", "13H", "12S", "12H", "11C", "11D", "13C", "12D" }, needed = 15000, hands_left = 1, discards_left = 0,
    blind = "The Plant", jokers = { luch, J("j_photograph", { extra = 2 }), J("j_hanging_chad", { extra = 2 }) } })
G.GAME.blind.boss = true
for _, c in ipairs(G.hand.cards) do c.debuff = true end
r = Engine.analyze()
check("Boss Sell: recommends selling Luchador on lethal The Plant", r and r.boss_sell == luch, r and tostring(r.boss_tip))

-- 13. Boss Sell: recommends selling weakest non-eternal Joker on Verdant Leaf when cards debuffed
local weak_leaf = J("j_golden", { extra = 4 })
weak_leaf.sell_cost = 3
local carry_leaf = J("j_cavendish", { extra = { odds = 1000, Xmult = 3 } })
carry_leaf.sell_cost = 2
setup({ hand = { "14S", "14H", "14C", "13S", "13H", "9D", "7C", "5D" }, needed = 1000, hands_left = 1, discards_left = 0,
    blind = "Verdant Leaf", jokers = { weak_leaf, carry_leaf } })
G.GAME.blind.boss = true
for _, c in ipairs(G.hand.cards) do c.debuff = true end
r = Engine.analyze()
check("Boss Sell: sells weakest Joker on Verdant Leaf to un-debuff", r and r.boss_sell == weak_leaf, r and tostring(r.boss_tip))

-- 14. Cerulean Bell forced_selection: ConsumableAdvisor respects forced card on 1-target Tarots
setup({ hand = { "14S", "14H", "13S", "12H", "10C", "7D", "5C", "2D" }, needed = 500, hands_left = 1, discards_left = 0, blind = "Cerulean Bell" })
G.hand.cards[8].ability.forced_selection = true
G.P_CENTERS = { m_glass = { key = "m_glass", name = "Glass Card", effect = "Glass Card", config = { Xmult = 2, extra = 4 } } }
G.consumeables.cards = { { config = { center = { key = "c_justice", name = "Justice" } }, ability = { set = "Tarot", name = "Justice" }, facing = "front" } }
local cb_play = Engine.find_best_play(G.hand.cards, {}, false, Engine.get_joker_info({}), 500, 1)
local cb_rec = Cons.analyze(Engine, G.hand.cards, {}, cb_play, 500, 1, 0)
local cb_ok = (cb_rec == nil) or (cb_rec.targets and #cb_rec.targets == 1 and cb_rec.targets[1] == G.hand.cards[8])
check("Cerulean Bell: ConsumableAdvisor respects forced_selection", cb_ok, cb_rec and (cb_rec.name .. " on " .. names(cb_rec.targets)) or "nil (safe)")

-- 15. Junk-dump (6b) guard: never dumps a 5th card when holding Square Joker
setup({ hand = { "14S", "14H", "13S", "13H", "9C", "7D", "4C", "2D" }, needed = 5000, hands_left = 3, discards_left = 0,
    jokers = { J("j_square", { extra = { chips = 16, chip_mod = 4 } }) } })
r = Engine.analyze()
check("Junk-dump guard: never dumps 5th card with Square Joker", r and r.best_play and #r.best_play.cards <= 4,
    r and (tostring(#r.best_play.cards) .. " cards: " .. names(r.best_play.cards)))

os.exit(fails == 0 and 0 or 1)
