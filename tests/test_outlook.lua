-- usage: luajit test_outlook.lua <mod dir>
-- Sanity checks for the round solver: it must run on a plain deck and behave monotonically.
local mod = arg[1]
local FastSim = assert(loadfile(mod .. "/fast_sim.lua"))()
local Engine = assert(loadfile(mod .. "/advisor_engine.lua"))()
Engine.set_fast_sim(FastSim)
Engine.set_yield_enabled(false)
Engine.reseed()

local NOM = { [11] = 10, [12] = 10, [13] = 10, [14] = 11 }
local BASE = { ["High Card"] = { 5, 1 }, ["Pair"] = { 10, 2 }, ["Two Pair"] = { 20, 2 }, ["Three of a Kind"] = { 30, 3 },
    ["Straight"] = { 30, 4 }, ["Flush"] = { 35, 4 }, ["Full House"] = { 40, 4 }, ["Four of a Kind"] = { 60, 7 },
    ["Straight Flush"] = { 100, 8 }, ["Five of a Kind"] = { 120, 12 }, ["Flush House"] = { 140, 14 }, ["Flush Five"] = { 160, 16 } }
local hands = {}
for name, v in pairs(BASE) do
    hands[name] = { chips = v[1], mult = v[2], played = 0, level = 1, l_chips = 10, l_mult = 1, visible = true, played_this_round = 0 }
end
local deck = {}
for _, s in ipairs({ "Spades", "Hearts", "Clubs", "Diamonds" }) do
    for id = 2, 14 do
        deck[#deck + 1] = { base = { id = id, suit = s, nominal = NOM[id] or id, value = tostring(id) }, ability = { effect = "Base" }, facing = "back", T = { x = #deck } }
    end
end
G = {
    deck = { cards = deck }, playing_cards = deck,
    hand = { cards = {}, config = { card_limit = 8, highlighted_limit = 5 } },
    jokers = { cards = {}, config = { card_limit = 5 } },
    consumeables = { cards = {}, config = { card_limit = 2 } },
    GAME = { hands = hands, hands_played = 0, starting_deck_size = 52, dollars = 4, blind = { name = "Small Blind", chips = 300 },
        current_round = { hands_left = 4, discards_left = 3, discards_used = 0, hands_played = 0 }, round_resets = { ante = 1 }, used_vouchers = {} },
}

local fails = 0
local function check(name, ok, detail)
    if not ok then fails = fails + 1 end
    print(string.format("%-4s %-52s %s", ok and "ok" or "FAIL", name, detail or ""))
end

local jinfo = Engine.get_joker_info({})
local o = Engine.build_outlook({}, jinfo, 300, 4, 3)
check("outlook builds on a plain 52-card deck", o ~= nil and #o.base == o.n)
local avg0, avg1 = 0, 0
for i = 1, o.n do avg0 = avg0 + o.base[i]; avg1 = avg1 + o.improved[i] end
avg0, avg1 = avg0 / o.n, avg1 / o.n
check("a discard never lowers a sampled hand", avg1 >= avg0, string.format("fresh hand ~%d, after one discard ~%d", avg0, avg1))
check("nothing left to score is certain", Engine.outlook_p(o, 0, 1, 0) == 1)
check("no hands left is hopeless", Engine.outlook_p(o, 100, 0, 3) == 0)

local p_small = Engine.outlook_p(o, 300, 4, 3)
local p_big = Engine.outlook_p(o, 800, 4, 3)
local p_huge = Engine.outlook_p(o, 5000, 4, 3)
check("small blind with no Jokers is likely", p_small >= 0.6, string.format("%.0f%%", p_small * 100))
check("harder targets are less likely", p_small >= p_big and p_big >= p_huge, string.format("300: %.0f%%  800: %.0f%%  5000: %.0f%%", p_small * 100, p_big * 100, p_huge * 100))
check("more hands help", Engine.outlook_p(o, 600, 4, 0) >= Engine.outlook_p(o, 600, 2, 0),
    string.format("4 hands %.0f%% vs 2 hands %.0f%%", Engine.outlook_p(o, 600, 4, 0) * 100, Engine.outlook_p(o, 600, 2, 0) * 100))
check("discards help", Engine.outlook_p(o, 600, 3, 3) >= Engine.outlook_p(o, 600, 3, 0),
    string.format("3 discards %.0f%% vs none %.0f%%", Engine.outlook_p(o, 600, 3, 3) * 100, Engine.outlook_p(o, 600, 3, 0) * 100))
os.exit(fails == 0 and 0 or 1)
