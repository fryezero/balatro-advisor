-- usage: luajit test_held.lua <mod dir>
local mod = arg[1]
local Engine = assert(loadfile(mod .. "/advisor_engine.lua"))()
local Pack = assert(loadfile(mod .. "/pack_advisor.lua"))()
local NOM = { [11] = 10, [12] = 10, [13] = 10, [14] = 11 }
local function card(id, suit, extra)
    local c = { base = { id = id, suit = suit, nominal = NOM[id] or id }, ability = { effect = "Base" }, facing = "front" }
    for k, v in pairs(extra or {}) do c[k] = v end
    return c
end
local function J(key, ab) return { config = { center = { key = key, rarity = 1 } }, ability = ab or {}, sell_cost = 3 } end
local function T(key, name, set, cons) return { config = { center = { key = key, name = name } }, ability = { set = set or "Tarot", name = name, consumeable = cons }, facing = "front" } end

local function setup(o)
    local deck = {}
    for _, s in ipairs({ "Spades", "Hearts", "Clubs", "Diamonds" }) do
        for id = 2, 14 do deck[#deck + 1] = card(id, s) end
    end
    local hands = { ["Flush"] = { played = o.flush_played or 0, level = 1, visible = true }, ["Pair"] = { played = o.pair_played or 3, level = 1, visible = true },
        ["High Card"] = { played = 1, level = 1, visible = true } }
    G = {
        playing_cards = deck, hand = { cards = o.hand or {}, config = { card_limit = 8 } },
        jokers = { cards = o.jokers or {}, config = { card_limit = 5 } },
        consumeables = { cards = o.cons, config = { card_limit = o.cons_limit or 2 } },
        GAME = { hands = hands, dollars = o.dollars or 12, round_resets = { ante = o.ante or 3 }, used_vouchers = o.vouchers or {},
            last_tarot_planet = o.last },
    }
end
local fails = 0
local function check(name, want_key, o)
    setup(o)
    local r = Pack.analyze_held_consumables(Engine, o.hand or {}, { protect = o.protect or {} })
    local got = r and r.key or nil
    local ok = got == want_key
    if not ok then fails = fails + 1 end
    print(string.format("%-4s %-46s -> %s", ok and "ok" or "FAIL", name,
        r and (r.name .. ((#r.targets > 0) and (" on " .. Engine.format_cards(r.targets)) or "") .. "  [" .. r.note .. "]") or "hold (nil)"))
    return r
end

-- 1. The screenshot: heart flush is the best play, Ride the Bus owned, holding Lovers + Death
local Ah, Ad, Jc, h9, h7, h6, c4, h3, d3 = card(14, "Hearts"), card(14, "Diamonds"), card(11, "Clubs"), card(9, "Hearts"), card(7, "Hearts"),
    card(6, "Hearts"), card(4, "Clubs"), card(3, "Hearts"), card(3, "Diamonds")
local hand = { Ah, Ad, Jc, h9, h7, h6, c4, h3, d3 }
local protect = { [Ah] = true, [h9] = true, [h7] = true, [h6] = true, [h3] = true }
local death, lovers = T("c_death", "Death"), T("c_lovers", "The Lovers")
local r = check("screenshot: Lovers + Death, flush build, Bus", "c_death",
    { hand = hand, protect = protect, cons = { lovers, death }, jokers = { J("j_ride_the_bus", { mult = 6 }) }, flush_played = 9 })
assert(r.targets[2] == Ah and not protect[r.targets[1]], "Death must copy the Ace onto an unprotected card")
check("screenshot with only Lovers held", "c_lovers", { hand = hand, protect = protect, cons = { lovers }, flush_played = 9 })
check("Lovers but not a flush build", nil, { hand = hand, protect = protect, cons = { lovers }, flush_played = 0 })

-- 2. Planets
local mars = T("c_mars", "Mars", "Planet", { hand_type = "Four of a Kind" })
check("Planet, no Observatory", "c_mars", { hand = hand, cons = { mars } })
check("Planet with Observatory", nil, { hand = hand, cons = { mars }, vouchers = { v_observatory = true } })
check("Planet in the shop (no hand)", "c_mars", { cons = { mars } })

-- 3. Money
check("Hermit at $12", nil, { hand = hand, cons = { T("c_hermit", "The Hermit") }, dollars = 12 })
check("Hermit at $25", "c_hermit", { hand = hand, cons = { T("c_hermit", "The Hermit") }, dollars = 25 })

-- 4. Enhancement needs a worthwhile target
local junk = { card(2, "Clubs"), card(3, "Diamonds"), card(4, "Spades"), card(5, "Clubs"), card(2, "Diamonds") }
check("Empress, hand of low junk", nil, { hand = junk, cons = { T("c_empress", "The Empress") } })
check("Empress, Aces in hand", "c_empress", { hand = hand, cons = { T("c_empress", "The Empress") } })
check("Hanged Man, junk outside the best play", "c_hanged_man", { hand = hand, protect = protect, cons = { T("c_hanged_man", "The Hanged Man") } })
check("Death in the shop (no hand)", nil, { cons = { death } })

-- 5. Slots and Perkeo
check("Emperor, both slots full", nil, { hand = hand, cons = { T("c_emperor", "The Emperor"), T("c_star", "The Star") }, flush_played = 0 })
check("Emperor, one slot free", "c_emperor", { hand = hand, cons = { T("c_emperor", "The Emperor") } })
check("Perkeo with a single consumable", nil, { hand = hand, cons = { mars }, jokers = { J("j_perkeo") } })
check("Wheel of Fortune, plain Jokers", "c_wheel_of_fortune", { hand = hand, cons = { T("c_wheel_of_fortune", "The Wheel of Fortune") }, jokers = { J("j_joker") } })
check("Wheel of Fortune, no Jokers", nil, { hand = hand, cons = { T("c_wheel_of_fortune", "The Wheel of Fortune") } })

-- 6. Boss-prep holding: hold Justice (Glass) on Small Blind when The Wall is this Ante's Boss!
setup({ hand = hand, cons = { T("c_justice", "Justice") } })
G.GAME.blind = { name = "Small Blind", boss = false }
G.GAME.round_resets.blind_choices = { Boss = "bl_wall" }
local held_j = Pack.analyze_held_consumables(Engine, hand, { protect = {} })
if held_j ~= nil then fails = fails + 1 end
print(string.format("%-4s %-46s -> %s", held_j == nil and "ok" or "FAIL", "Justice held on Small Blind before The Wall", held_j and held_j.name or "hold (nil)"))

-- 7. Standard Pack skips plain deck-bloat card when not holding Hologram
setup({ hand = {}, cons = {} })
G.pack_cards = { cards = { card(7, "Clubs"), card(5, "Diamonds") } }
local sp = Pack.analyze(Engine, "STANDARD_PACK")
if not (sp and sp.action == "SKIP") then fails = fails + 1 end
print(string.format("%-4s %-46s -> %s", (sp and sp.action == "SKIP") and "ok" or "FAIL", "Standard Pack skips plain bloat without Hologram", sp and sp.action or "nil"))

-- 8. Death target-quality scaling: $20 Hermit beats Death on plain cards, but Red Seal Poly beats Hermit
local plain_hand = { card(14, "Spades"), card(9, "Hearts"), card(4, "Clubs"), card(2, "Diamonds") }
setup({ hand = plain_hand, cons = {}, dollars = 20 })
local p_hermit = T("c_hermit", "The Hermit")
local p_death = T("c_death", "Death")
G.pack_cards = { cards = { p_hermit, p_death } }
local ap1 = Pack.analyze(Engine, "TAROT_PACK")
if not (ap1 and ap1.pick_card == p_hermit) then fails = fails + 1 end
print(string.format("%-4s %-46s -> %s", (ap1 and ap1.pick_card == p_hermit) and "ok" or "FAIL", "Arcana Pack: $20 Hermit beats Death on plain hand", ap1 and ap1.headline or "nil"))

local god_card = card(13, "Hearts"); god_card.seal = "Red"; god_card.edition = { polychrome = true }
setup({ hand = { god_card, card(2, "Clubs"), card(3, "Diamonds"), card(4, "Spades") }, cons = {}, dollars = 20 })
G.pack_cards = { cards = { p_hermit, p_death } }
local ap2 = Pack.analyze(Engine, "TAROT_PACK")
if not (ap2 and ap2.pick_card == p_death) then fails = fails + 1 end
print(string.format("%-4s %-46s -> %s", (ap2 and ap2.pick_card == p_death) and "ok" or "FAIL", "Arcana Pack: Death on Red Seal Poly beats Hermit", ap2 and ap2.headline or "nil"))

-- 9. Soul smart sell: sells plain Joker ($2) instead of $1 Rental Blueprint when slots are full
local bp_j = { config = { center = { key = "j_blueprint", name = "Blueprint" } }, ability = { set = "Joker", name = "Blueprint", rental = true }, sell_cost = 1 }
local weak_j = { config = { center = { key = "j_joker", name = "Joker" } }, ability = { set = "Joker", name = "Joker" }, sell_cost = 2 }
setup({ hand = plain_hand, cons = {}, jokers = { bp_j, weak_j } })
G.jokers.config = { card_limit = 2 }
local soul = { config = { center = { key = "c_soul", name = "The Soul" } }, ability = { set = "Spectral", name = "The Soul" }, facing = "front" }
G.pack_cards = { cards = { soul } }
local sp_soul = Pack.analyze(Engine, "TAROT_PACK")
if not (sp_soul and sp_soul.sell_card == weak_j) then fails = fails + 1 end
print(string.format("%-4s %-46s -> %s", (sp_soul and sp_soul.sell_card == weak_j) and "ok" or "FAIL", "Soul sells weak Joker instead of $1 Blueprint", sp_soul and sp_soul.sell_card and sp_soul.sell_card.ability.name or "nil"))

-- 10. Unplayed rare hand (Lv.2 Straight Flush, played=0) must not hijack primary_hand from Pair (played=3)
setup({ hand = plain_hand, cons = {} })
G.GAME.hands["Pair"].played = 3
G.GAME.hands["Straight Flush"] = { played = 0, level = 2, visible = true }
local prof = Pack.get_build_profile(Engine)
if not (prof and prof.primary_hand == "Pair") then fails = fails + 1 end
print(string.format("%-4s %-46s -> %s", (prof and prof.primary_hand == "Pair") and "ok" or "FAIL", "Lv.2 unplayed Straight Flush doesn't hijack Pair", prof and prof.primary_hand or "nil"))

print(fails == 0 and "ALL PASS" or (fails .. " FAILED")); os.exit(fails == 0 and 0 or 1)
