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

local setup_n = 0
local function setup(o)
    setup_n = setup_n + 1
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
    for _, j in ipairs(o.offers) do if not j.ability.set then j.ability.set = "Joker" end end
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
            used_vouchers = {}, round = 3, pseudorandom = { seed = "SHOP" .. setup_n }, win_ante = 8 },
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

-- 7. Perishable Joker with 1 round left is projected as expired in future antes (scored much lower than permanent)
local perm_cav = J("j_cavendish", { extra = { odds = 1000, Xmult = 3 } }, 4)
local perish_cav = J("j_cavendish", { extra = { odds = 1000, Xmult = 3 }, perishable = true, perish_tally = 1 }, 4)
setup({ offers = { perm_cav, perish_cav }, jokers = { J("j_joker", { mult = 4 }, 2) }, dollars = 40, ante = 4 })
r = Shop.analyze(Engine, "SHOP", nil)
check("prefers permanent Cavendish over 1-round Perishable", r and r.buy_card == perm_cav, r and (r.action .. " | " .. tostring(r.headline)))

-- 8. Plasma Deck values pure +Chips strongly over flat +Mult in Ante 2
local chips_j = J("j_stuntman", { extra = { chip_mod = 250, h_size = 2 } }, 6)
local mult_j = J("j_abstract", { mult = 6, extra = 3 }, 4)
setup({ offers = { chips_j, mult_j }, jokers = { J("j_joker", { mult = 4 }, 2) }, dollars = 30, ante = 2 })
G.GAME.selected_back = { name = "Plasma Deck" }
r = Shop.analyze(Engine, "SHOP", nil)
check("Plasma Deck Ante 2 chooses Stuntman (+Chips) over Abstract", r and r.buy_card == chips_j, r and (r.action .. " | " .. tostring(r.headline)))

-- 9. Ante 6 facing lethal Wall with $22 unspent: rolls instead of hoarding cash and dying rich
setup({ offers = { J("j_credit_card", { extra = 20 }, 1) }, jokers = { J("j_joker", { mult = 4 }, 2) }, dollars = 22, ante = 6, boss = "bl_wall" })
r = Shop.analyze(Engine, "SHOP", nil)
check("Ante 6 facing lethal Wall with $22 rerolls instead of hoarding", r and r.action == "REROLL", r and (r.action .. " | " .. tostring(r.headline)))

-- 10. Shop Hermit at $20 is sequenced before buying a mediocre Joker (cash-first sequencing)
local Pack = assert(loadfile(mod .. "/pack_advisor.lua"))()
local hermit = { config = { center = { key = "c_hermit", name = "The Hermit" } }, ability = { set = "Tarot", name = "The Hermit" }, cost = 3, facing = "front" }
local ok_j = J("j_jolly", { t_mult = 8, type = "Pair" }, 4)
setup({ offers = { ok_j, hermit }, jokers = { J("j_cavendish", { extra = { odds = 1000, Xmult = 3 } }, 4) }, dollars = 23, ante = 3 })
r = Shop.analyze(Engine, "SHOP", Pack)
check("sequences profitable Shop Hermit before other buys", r and r.action == "BUY" and r.buy_card == hermit, r and (r.action .. " | " .. tostring(r.headline)))

-- 11. Joker Stencil with 0 free slots is 1x (dead) and rejected
local sten = J("j_stencil", {}, 8, 2)
setup({ offers = { sten }, jokers = { J("j_joker", { mult = 4 }), J("j_jolly", { t_mult = 8, type = "Pair" }),
    J("j_sly", { t_chips = 50, type = "Pair" }), J("j_abstract", { extra = 3 }), J("j_banner", { extra = 30 }) }, dollars = 30, ante = 4 })
r = Shop.analyze(Engine, "SHOP", Pack)
check("rejects Joker Stencil when 0 empty slots remain", r and r.buy_card ~= sten, r and (r.action .. " | " .. tostring(r.headline)))

-- 12. Blank voucher is rejected when broke ($15)
local blank_v = { config = { center = { key = "v_blank", name = "Blank" } }, ability = { set = "Voucher", name = "Blank" }, cost = 10, facing = "front" }
setup({ offers = {}, jokers = { J("j_joker", { mult = 4 }) }, dollars = 15, ante = 3 })
G.shop_vouchers.cards = { blank_v }
r = Shop.analyze(Engine, "SHOP", Pack)
check("rejects Blank Voucher when broke ($15)", r and r.buy_card ~= blank_v, r and (r.action .. " | " .. tostring(r.headline)))

-- 13. Ante 8 fresh 1.0x Hologram loses to instant 3x Cavendish
local holo8 = J("j_hologram", { x_mult = 1, extra = 0.25 }, 7, 2)
local cav8 = J("j_cavendish", { extra = { odds = 1000, Xmult = 3 } }, 4)
setup({ offers = { holo8, cav8 }, jokers = { J("j_joker", { mult = 4 }) }, dollars = 30, ante = 8 })
r = Shop.analyze(Engine, "SHOP", Pack)
check("Ante 8 prefers instant 3x Cavendish over fresh 1.0x Hologram", r and r.buy_card == cav8, r and (r.action .. " | " .. tostring(r.headline)))

-- 14. Broke Ante 1 refuses +0 Mult Flash Card in favor of immediate scoring Jolly Joker
local flash1 = J("j_flash", { mult = 0, extra = 2 }, 5, 2)
local jolly1 = J("j_jolly", { t_mult = 8, type = "Pair" }, 3)
setup({ offers = { flash1, jolly1 }, jokers = {}, dollars = 8, ante = 1 })
r = Shop.analyze(Engine, "SHOP", Pack)
check("broke Ante 1 prefers immediate Jolly over +0 Mult Flash Card", r and r.buy_card == jolly1, r and (r.action .. " | " .. tostring(r.headline)))

-- 15. Legendary Yorick is NOT sold for common Blue Joker (proper +1.1x/ante scaling projection)
local yor = J("j_yorick", { x_mult = 1, extra = { xmult = 1, discards = 23 } }, 20, 4)
local bluej = J("j_blue_joker", { extra = 2 }, 5)
setup({ offers = { bluej }, jokers = { yor, J("j_photograph", { extra = 2 }), J("j_hanging_chad", { extra = 2 }), J("j_chicot", {}) }, dollars = 30, ante = 5 })
G.jokers.config.card_limit = 4
r = Shop.analyze(Engine, "SHOP", Pack)
check("does not sell Legendary Yorick for Blue Joker", r and r.sell_card ~= yor, r and (r.action .. " | " .. tostring(r.headline)))

-- 16. Standard Pack without Hologram is NOT bought even when owning Hallucination
local std_p = { config = { center = { key = "p_standard_normal_1", name = "Standard Pack" } }, ability = { set = "Booster", name = "Standard Pack" }, cost = 4, facing = "front" }
setup({ offers = {}, jokers = { J("j_hallucination", { extra = 2 }), J("j_joker", { mult = 4 }) }, dollars = 12, ante = 3 })
G.shop_booster.cards = { std_p }
r = Shop.analyze(Engine, "SHOP", Pack)
check("does not buy Standard Pack without Hologram (even w/ Hallucination)", r and r.buy_card ~= std_p, r and (r.action .. " | " .. tostring(r.headline)))

-- 17. Ride the Bus (+16 Mult) rejects anti-synergy Photograph when offered non-face xMult Duo
local bus_owned = J("j_ride_the_bus", { mult = 16, extra = 1 }, 6)
local photo_off = J("j_photograph", { extra = 2 }, 5)
local duo_off = J("j_duo", { x_mult = 2, type = "Pair" }, 8, 3)
setup({ offers = { photo_off, duo_off }, jokers = { bus_owned }, dollars = 30, ante = 4 })
r = Shop.analyze(Engine, "SHOP", Pack)
check("Ride the Bus (+16) picks Duo over anti-synergy Photograph", r and r.buy_card == duo_off, r and (r.action .. " | " .. tostring(r.headline)))

-- Ante 1 with no Jokers: a scoring Joker beats a $10 Voucher
local crafty = J("j_crafty", { t_chips = 80, type = "Flush" }, 4)
local brush = { config = { center = { key = "v_paint_brush", name = "Paint Brush" } }, ability = { set = "Voucher", name = "Paint Brush" }, cost = 10, facing = "front" }
setup({ offers = { crafty }, jokers = {}, dollars = 10, ante = 1, boss = "bl_hook" })
G.GAME.blind_on_deck = "Big"
G.shop_vouchers.cards = { brush }
r = Shop.analyze(Engine, "SHOP", Pack)
check("Ante 1, no Jokers: buys a Joker over Paint Brush", r and r.buy_card == crafty, r and (r.action .. " | " .. tostring(r.headline)))

-- slot_fill (opt-in): two or more empty Joker slots and spare cash: reroll for Jokers instead of banking interest
setup({ offers = { J("j_credit_card", { extra = 20 }, 1) }, jokers = { J("j_joker", { mult = 4 }, 2), J("j_jolly", { t_mult = 8, type = "Pair" }, 3) }, dollars = 22, ante = 2,
    config = { slot_fill = true } })
r = Shop.analyze(Engine, "SHOP", nil)
check("3 empty slots at ante 2 with $22: rerolls", r and r.action == "REROLL", r and (r.action .. " | " .. tostring(r.headline)))

-- swap_by_removal (opt-in): with slots full, an xMult offer replaces the Joker that adds nothing to
-- the score (an econ Joker), not one of the scoring Jokers
local dg = J("j_delayed_grat", { extra = 2 }, 4)
local photo = J("j_photograph", { extra = 2 }, 5)
setup({ offers = { photo }, jokers = { J("j_smiley", { extra = 5 }, 4), J("j_scary_face", { extra = 30 }, 4), J("j_pareidolia", {}, 5),
    J("j_cavendish", { extra = { odds = 1000, Xmult = 3 } }, 4), dg }, dollars = 30, ante = 5, config = { swap_by_removal = true } })
r = Shop.analyze(Engine, "SHOP", nil)
check("full slots: sells the econ Joker to make room for Photograph", r and r.action == "SWAP" and r.sell_card == dg and r.buy_card == photo,
    r and (r.action .. " sell " .. key_of(r.sell_card) .. " | " .. tostring(r.headline)))
if os.getenv("SHOP_DEBUG") then for _, l in ipairs(r.considered or {}) do print("   ", l) end end

os.exit(fails == 0 and 0 or 1)
