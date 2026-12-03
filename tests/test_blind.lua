-- usage: luajit test_blind.lua <mod dir>
-- Tests simulation-driven Boss Blind rerolls and risk-gated Skip Tag decisions.
local mod = arg[1]
local FastSim = assert(loadfile(mod .. "/fast_sim.lua"))()
local Engine = assert(loadfile(mod .. "/advisor_engine.lua"))()
local Pack = assert(loadfile(mod .. "/pack_advisor.lua"))()
local Blind = assert(loadfile(mod .. "/blind_advisor.lua"))()
Engine.set_fast_sim(FastSim)
Engine.set_yield_enabled(false)

local NOM = { [11] = 10, [12] = 10, [13] = 10, [14] = 11 }
local BASE = { ["High Card"] = { 5, 1 }, ["Pair"] = { 10, 2 }, ["Two Pair"] = { 20, 2 }, ["Three of a Kind"] = { 30, 3 },
    ["Straight"] = { 30, 4 }, ["Flush"] = { 35, 4 }, ["Full House"] = { 40, 4 }, ["Four of a Kind"] = { 60, 7 },
    ["Straight Flush"] = { 100, 8 }, ["Five of a Kind"] = { 120, 12 }, ["Flush House"] = { 140, 14 }, ["Flush Five"] = { 160, 16 } }
local AMOUNTS = { 300, 800, 2000, 5000, 11000, 20000, 35000, 50000 }
function get_blind_amount(a) return AMOUNTS[math.max(1, math.min(8, a))] * ((a > 8) and (1.6 ^ (a - 8)) or 1) end

local function J(key, ab, rarity)
    return { config = { center = { key = key, rarity = rarity or 1, name = key } }, ability = ab or {}, sell_cost = 3, facing = "front" }
end

local function setup(o)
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
        jokers = { cards = o.jokers or {}, config = { card_limit = 5 } },
        consumeables = { cards = {}, config = { card_limit = 2 } },
        P_BLINDS = {
            bl_wall = { name = "The Wall", mult = 4 },
            bl_flint = { name = "The Flint", mult = 2 },
            bl_needle = { name = "The Needle", mult = 1 },
            bl_manacle = { name = "The Manacle", mult = 2 },
            bl_hook = { name = "The Hook", mult = 2 },
        },
        P_TAGS = {
            tag_rare = { name = "Rare Tag" },
            tag_investment = { name = "Investment Tag" },
            tag_economy = { name = "Economy Tag" },
            tag_boss = { name = "Boss Tag" },
        },
        GAME = {
            hands = hands, hands_played = 0, unused_discards = 0, skips = 0,
            starting_deck_size = 52, dollars = o.dollars or 25, chips = 0, bankrupt_at = 0, interest_cap = 25,
            blind_on_deck = o.on_deck or "Boss",
            current_round = { hands_left = 4, discards_left = 3, discards_used = 0, hands_played = 0 },
            round_resets = {
                ante = o.ante or 6, hands = 4, discards = 3, boss_rerolled = false,
                blind_choices = { Boss = o.boss or "bl_wall" },
                blind_tags = { Small = o.small_tag or "tag_rare", Big = o.big_tag or "tag_rare" },
            },
            used_vouchers = o.vouchers or {},
            tags = {}, round = 10, pseudorandom = { seed = "BLINDTEST" }, win_ante = 8,
        },
    }
    Engine.set_config({})
    Engine.reseed()
end

local fails = 0
local function check(name, ok, detail)
    if not ok then fails = fails + 1 end
    print(string.format("%-4s %-58s %s", ok and "ok" or "FAIL", name, detail or ""))
end

-- 1. Director's Cut triggers REROLL_BOSS against a lethal Ante 6 The Wall (previously static rules missed it!)
setup({
    on_deck = "Boss", ante = 6, boss = "bl_wall", dollars = 25,
    vouchers = { v_directors_cut = true },
    jokers = { J("j_joker", { mult = 4 }), J("j_abstract", { mult = 6 }) },
})
local r = Blind.analyze(Engine, Pack)
check("Director's Cut rerolls lethal Ante 6 The Wall", r and r.action == "REROLL_BOSS", r and (r.action .. " | " .. tostring(r.subline)))

-- 2. Director's Cut does NOT waste $10 rerolling an Ante 1 Boss we already clear easily
setup({
    on_deck = "Boss", ante = 1, boss = "bl_hook", dollars = 25,
    vouchers = { v_directors_cut = true },
    jokers = { J("j_joker", { mult = 4 }), J("j_cavendish", { extra = { odds = 1000, Xmult = 3 } }) },
})
r = Blind.analyze(Engine, Pack)
check("Director's Cut keeps easy Ante 1 Boss", r and r.action == "PLAY_BLIND", r and (r.action .. " | " .. tostring(r.subline)))

-- 3. Does not skip Ante 1 Big Blind with 0 Jokers for Rare Tag into The Manacle
setup({
    on_deck = "Big", ante = 1, boss = "bl_manacle", big_tag = "tag_rare", dollars = 4,
    jokers = {},
})
r = Blind.analyze(Engine, Pack)
check("refuses risky Ante 1 Big Blind Rare Tag skip with 0 Jokers", r and r.action == "PLAY_BLIND", r and (r.action .. " | " .. tostring(r.headline)))

-- 4. Still skips Ante 1 Small Blind for Investment Tag (+$25 after Boss)
setup({
    on_deck = "Small", ante = 1, boss = "bl_hook", small_tag = "tag_investment", dollars = 4,
    jokers = {},
})
r = Blind.analyze(Engine, Pack)
check("still skips Ante 1 Small Blind for Investment Tag", r and r.action == "SKIP_TAG", r and (r.action .. " | " .. tostring(r.headline)))

-- 5. Values Boss Tag on Big Blind when facing a lethal The Wall (even without static suit/face counter!)
setup({
    on_deck = "Big", ante = 6, boss = "bl_wall", big_tag = "tag_boss", dollars = 10,
    jokers = { J("j_joker", { mult = 4 }) },
})
r = Blind.analyze(Engine, Pack)
check("skips for Boss Tag when facing simulated-lethal The Wall", r and r.action == "SKIP_TAG", r and (r.action .. " | " .. tostring(r.headline)))

-- 6. NEVER skips Ante 1 Big Blind for Boss Tag with 0 Jokers (especially after already skipping Small Blind!)
setup({
    on_deck = "Big", ante = 1, boss = "bl_manacle", big_tag = "tag_boss", dollars = 4,
    jokers = {},
})
G.GAME.round_resets.blind_states = { Small = "Skipped", Big = "Select", Boss = "Upcoming" }
r = Blind.analyze(Engine, Pack)
check("refuses Ante 1 Big Blind Boss Tag double-skip with 0 Jokers", r and r.action == "PLAY_BLIND", r and (r.action .. " | " .. tostring(r.headline)))


-- Ceremonial Dagger
local function dagger_case(food)
    local dagger = J("j_ceremonial", { mult = 6 }, 2)
    local strong = J("j_cavendish", { extra = { Xmult = 3 } }, 1); strong.sell_cost = 2
    local jokers = { dagger, strong }
    if food then jokers[#jokers + 1] = food end
    setup({ on_deck = "Small", ante = 3, boss = "bl_hook", jokers = jokers })
    return Blind.analyze(Engine, Pack), dagger, strong
end
local function order_keys(r)
    local t = {}
    for i, j in ipairs((r and r.joker_opt and r.joker_opt.order) or {}) do t[i] = j.config.center.key end
    return table.concat(t, ",")
end
local expired = J("j_joker", { mult = 4, perishable = true, perish_tally = 0 }); expired.debuff = true
r = dagger_case(expired)
check("Dagger eats an expired Perishable", r and r.joker_opt and r.joker_opt.dagger_food == expired, order_keys(r))
local egg = J("j_egg", { extra = 3 }); egg.sell_cost = 9
r = dagger_case(egg)
check("Dagger eats a grown Egg", r and r.joker_opt and r.joker_opt.dagger_food == egg, order_keys(r))
local weak = J("j_joker", { mult = 4 }); weak.sell_cost = 4
r = dagger_case(weak)
check("Dagger eats plain Joker worth less than +8 Mult", r and r.joker_opt and r.joker_opt.dagger_food == weak, order_keys(r))
local bp = J("j_blueprint", {}, 3); bp.sell_cost = 5
r = dagger_case(bp)
check("Dagger never eats Blueprint (parks far right)", r and r.joker_opt and not r.joker_opt.dagger_food
    and r.joker_opt.order[#r.joker_opt.order].config.center.key == "j_ceremonial", order_keys(r))
local eternal = J("j_joker", { mult = 4, eternal = true }); eternal.sell_cost = 4
r = dagger_case(eternal)
check("Dagger never targets an Eternal Joker", r and not (r.joker_opt and r.joker_opt.dagger_food), order_keys(r))

print(fails == 0 and "ALL BLIND CHECKS PASS" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
