-- usage: luajit test_shop.lua <mod dir>
-- Runs the shop analysis on a stubbed game state: catches runtime errors in the valuation code and
-- checks a few choices that should never be wrong.
local mod = arg[1]
local FastSim = assert(loadfile(mod .. "/fast_sim.lua"))()
local Engine = assert(loadfile(mod .. "/advisor_engine.lua"))()
local Shop = assert(loadfile(mod .. "/shop_advisor.lua"))()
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

local function setup(o)
    local hands = {}
    for name, v in pairs(BASE) do
        hands[name] = { chips = v[1], mult = v[2], played = (name == "Pair") and 5 or 0, level = 1, l_chips = 10, l_mult = 1, visible = true, played_this_round = 0 }
    end
    local deck = {}
    for _, s in ipairs({ "Spades", "Hearts", "Clubs", "Diamonds" }) do
        for id = 2, 14 do
            deck[#deck + 1] = { base = { id = id, suit = s, nominal = NOM[id] or id, value = tostring(id) }, ability = { effect = "Base" }, facing = "back", T = { x = #deck } }
        end
    end
    for _, j in ipairs(o.offers) do j.ability.set = "Joker" end
    G = {
        deck = { cards = deck }, playing_cards = deck,
        hand = { cards = {}, config = { card_limit = 8, highlighted_limit = 5 } },
        jokers = { cards = o.jokers or {}, config = { card_limit = 5 } },
        consumeables = { cards = {}, config = { card_limit = 2 } },
        shop_jokers = { cards = o.offers }, shop_booster = { cards = {} }, shop_vouchers = { cards = {} },
        P_BLINDS = { bl_hook = { name = "The Hook", mult = 2 }, bl_club = { name = "The Club", mult = 2 }, bl_wall = { name = "The Wall", mult = 4 } },
        GAME = { hands = hands, hands_played = 0, starting_deck_size = 52, dollars = o.dollars or 20, chips = 0, bankrupt_at = 0, interest_cap = 25,
            blind = { name = "Small Blind", chips = 300, disabled = true },
            current_round = { hands_left = 4, discards_left = 3, discards_used = 0, hands_played = 0, reroll_cost = 5 },
            round_resets = { ante = o.ante or 2, hands = 4, discards = 3, blind_choices = { Boss = o.boss or "bl_hook" } },
            used_vouchers = {}, round = 3, pseudorandom = { seed = "SHOP" }, win_ante = 8 },
    }
    Engine.set_config(o.config or {})
    Engine.reseed()
end

local fails = 0
local function check(name, ok, detail)
    if not ok then fails = fails + 1 end
    print(string.format("%-4s %-56s %s", ok and "ok" or "FAIL", name, detail or ""))
end
local function key_of(c) return c and c.config.center.key or "nil" end

-- 1. An obviously strong Joker with a free slot and plenty of cash is bought
local cav = J("j_cavendish", { extra = { odds = 1000, Xmult = 3 } }, 4)
setup({ offers = { cav, J("j_credit_card", { extra = 20 }, 1) }, jokers = { J("j_joker", { mult = 4 }, 2) }, dollars = 40, ante = 3 })
local r = Shop.analyze(Engine, "SHOP", nil)
check("buys Cavendish (3x Mult) over Credit Card", r and (r.action == "BUY") and r.buy_card == cav, r and (r.action .. " " .. key_of(r.buy_card) .. " | " .. tostring(r.headline)))
check("reports a chance to clear the Boss", r and type(r.boss_clear_p) == "number" and r.boss_clear_p >= 0 and r.boss_clear_p <= 1,
    r and string.format("boss %.0f%%, next ante %.0f%%", (r.boss_clear_p or -1) * 100, (r.next_clear_p or -1) * 100))

-- 2. Madness is not bought into an existing lineup (it destroys a Joker every blind)
local mad = J("j_madness", { x_mult = 1, extra = 0.5 }, 7)
setup({ offers = { mad }, jokers = { J("j_joker", { mult = 4 }, 2), J("j_jolly", { t_mult = 8, type = "Pair" }, 3) }, dollars = 40, ante = 3 })
r = Shop.analyze(Engine, "SHOP", nil)
check("does not buy Madness with other Jokers owned", r and r.buy_card ~= mad, r and (r.action .. " | " .. tostring(r.headline)))

-- 3. A scaling Joker with nothing on it yet still has value because of where it will be later
local green = J("j_green_joker", { mult = 0, extra = { hand_add = 1, discard_sub = 1 } }, 4)
setup({ offers = { green }, jokers = { J("j_joker", { mult = 4 }, 2) }, dollars = 40, ante = 2 })
r = Shop.analyze(Engine, "SHOP", nil)
check("buys a fresh Green Joker with a free slot", r and r.buy_card == green and r.action == "BUY", r and (r.action .. " | " .. tostring(r.headline)))

-- 4. The same state analysed twice gives the same advice
setup({ offers = { cav }, jokers = { J("j_joker", { mult = 4 }, 2) }, dollars = 40, ante = 3 })
local a = Shop.analyze(Engine, "SHOP", nil)
Engine.reseed()
local b = Shop.analyze(Engine, "SHOP", nil)
check("advice is repeatable for the same state", a and b and a.action == b.action and a.buy_card == b.buy_card and a.boss_clear_p == b.boss_clear_p)

-- 5. Each simulated-boss code path runs
for _, boss in ipairs({ "bl_club", "bl_wall", "bl_hook" }) do
    setup({ offers = { cav }, jokers = { J("j_joker", { mult = 4 }, 2) }, dollars = 40, ante = 3, boss = boss })
    local ok, res = pcall(Shop.analyze, Engine, "SHOP", nil)
    check("shop analysis runs against " .. boss, ok and res ~= nil, ok and "" or tostring(res))
end

-- 6. A candidate Joker is judged in the slot it would actually be played in. Blueprint appended on the
--    far right copies nothing; placed left of Cavendish it copies a 3x.
local function score_part(res, key)
    for _, line in ipairs(res.considered or {}) do
        if line:find(key, 1, true) then return tonumber(line:match("score (%-?%d+)")) end
    end
end
local function blueprint_score(order_lineups)
    local bp = J("j_blueprint", {}, 10, 3)
    setup({ offers = { bp }, jokers = { J("j_cavendish", { extra = { odds = 1000, Xmult = 3 } }, 4) }, dollars = 60, ante = 5,
        config = { order_lineups = order_lineups } })
    local res = Shop.analyze(Engine, "SHOP", nil)
    return score_part(res, "j_blueprint") or -999, res
end
local with_order = blueprint_score(nil)
local without_order = blueprint_score(false)
check("Blueprint is valued for what it will copy", with_order > without_order + 10, string.format("score part %d in best order vs %d appended on the right", with_order, without_order))

os.exit(fails == 0 and 0 or 1)
