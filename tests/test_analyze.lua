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

os.exit(fails == 0 and 0 or 1)
