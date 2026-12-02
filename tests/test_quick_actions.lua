-- usage: luajit test_quick_actions.lua <mod dir>
-- The [1] preselect / [Space] confirm flow on a stubbed game: which step each kind of advice maps
-- to, and that Space only ever presses a button for the state the step was chosen in.
local mod = arg[1]
local QA = assert(loadfile(mod .. "/quick_actions.lua"))()

local fails = 0
local function check(name, ok, detail)
    if not ok then fails = fails + 1 end
    print(string.format("%-4s %-62s %s", ok and "ok" or "FAIL", name, detail or ""))
end

local calls, state_sig, fresh, mode
local function area(cards)
    local a = { cards = cards or {}, highlighted = {}, config = { card_limit = 5, highlighted_limit = 5 } }
    function a:remove_from_highlighted(c) c.highlighted = false end
    return a
end
local function card(name, o)
    local c = { ability = { name = name, set = "Joker" }, config = { center = { name = name } }, cost = 4 }
    for k, v in pairs(o or {}) do c[k] = v end
    function c:can_sell_card() return not self.eternal end
    function c:can_use_consumeable() return self.usable ~= false end
    return c
end
local function P(n) local t = {}; for i = 1, n do t[i] = { id = i } end; return t end

local function setup()
    calls, state_sig, fresh, mode = {}, "s1", true, "HAND"
    local function rec(name) return function(e) calls[#calls + 1] = { name = name, e = e } end end
    G = {
        GAME = { dollars = 10, bankrupt_at = 0, STOP_USE = 0, current_round = { discards_left = 3, reroll_cost = 5 },
            round_resets = {}, used_vouchers = {}, blind = {}, blind_on_deck = "Small" },
        CONTROLLER = { locked = false }, SETTINGS = {},
        hand = area(P(8)), jokers = area(), consumeables = area(), play = area(),
        shop_jokers = area(), shop_booster = area(), shop_vouchers = area(), pack_cards = area(), shop = {},
        FUNCS = { play_cards_from_highlighted = rec("play"), discard_cards_from_highlighted = rec("discard"), use_card = rec("use"),
            sell_card = rec("sell"), buy_from_shop = rec("buy"), reroll_shop = rec("reroll"), toggle_shop = rec("leave"),
            skip_booster = rec("skip_pack"), select_blind = rec("select_blind"), skip_blind = rec("skip_blind"), reroll_boss = rec("reroll_boss") },
    }
    G.consumeables.config.card_limit = 2
    BALATRO_ADVISOR = { result = nil }
    QA.armed, QA.want, QA.block = nil, nil, nil
    QA.init({
        get_mode = function() return mode end,
        signature = function() return state_sig end,
        highlight = function(cards) G.hand.highlighted = cards end,
        order_hand = function() end,
        focus = function(c) c.highlighted = true end,
        sort_jokers = function(opt) calls[#calls + 1] = { name = "sort" }; state_sig = state_sig .. "+sorted" end,
        render = function() end,
        fresh = function() return fresh end,
    })
end
local function last() return calls[#calls] and calls[#calls].name or "none" end
local function names() local t = {}; for i, c in ipairs(calls) do t[i] = c.name end; return table.concat(t, ",") end

-- Hand: play recommended
setup()
local h = G.hand.cards
BALATRO_ADVISOR.result = { action = "PLAY", best_play = { cards = { h[1], h[2] } }, best_discard = { discards = { h[5], h[6], h[7] } }, discards_left = 3 }
check("PLAY advice: [1] is the play, [2] the discard", QA.key_for("play") == "1" and QA.key_for("second") == "2")
check("Space does nothing before [1]", QA.confirm() == false and #calls == 0)
QA.press("1")
check("[1] highlights the play and arms it", QA.armed and QA.armed.kind == "play" and #G.hand.highlighted == 2)
check("Space plays the hand", QA.confirm() == true and last() == "play" and QA.armed == nil)
check("a second Space does nothing", QA.confirm() == false and #calls == 1)

-- Hand: discard recommended, with a Joker order
setup()
h = G.hand.cards
BALATRO_ADVISOR.result = { action = "DISCARD", best_play = { cards = { h[1] } }, best_discard = { discards = { h[5], h[6] } }, discards_left = 2,
    joker_opt = { order = {} } }
check("DISCARD advice: [1] is the discard, [2] the play", QA.key_for("second") == "1" and QA.key_for("play") == "2")
QA.press("1")
check("[1] applies the Joker order and arms the discard", QA.armed and QA.armed.kind == "discard" and names() == "sort")
check("Space discards (the sort itself does not disarm)", QA.confirm() == true and last() == "discard")
setup()
h = G.hand.cards
BALATRO_ADVISOR.result = { action = "DISCARD", best_play = { cards = { h[1] } }, best_discard = { discards = { h[5] } }, discards_left = 1, joker_opt = { order = {} } }
QA.press("2")
check("[2] arms the play without re-ordering Jokers", QA.armed and QA.armed.kind == "play" and #calls == 0)

-- Hand: state moved on between [1] and Space
setup()
h = G.hand.cards
BALATRO_ADVISOR.result = { action = "PLAY", best_play = { cards = { h[1] } } }
QA.press("1")
state_sig = "s2"
check("Space after the state changed presses nothing", QA.confirm() == false and #calls == 0 and QA.armed == nil)

-- Hand: game busy
setup()
h = G.hand.cards
BALATRO_ADVISOR.result = { action = "PLAY", best_play = { cards = { h[1] } } }
QA.press("1")
G.GAME.STOP_USE = 1
check("Space while the game is busy presses nothing, stays armed", QA.confirm() == false and #calls == 0 and QA.armed ~= nil)
G.GAME.STOP_USE = 0
check("...and works once it is idle again", QA.confirm() == true and last() == "play")

-- Hand: advice not ready yet -> [1] is remembered, then armed
setup()
h = G.hand.cards
BALATRO_ADVISOR.result = { action = "PLAY", best_play = { cards = { h[1] } } }
fresh = false
QA.press("1")
check("[1] while the advice is updating arms nothing yet", QA.armed == nil and QA.want ~= nil)
check("Space meanwhile presses nothing", QA.confirm() == false and #calls == 0)
fresh = true
QA.update()
check("...and preselects as soon as the advice is ready", QA.armed and QA.armed.kind == "play")

-- Hand: urgent consumable first; unusable consumable falls through to the play
setup()
h = G.hand.cards
local tarot = card("The Empress")
G.consumeables.cards = { tarot }
BALATRO_ADVISOR.result = { action = "USE_CONSUMABLE", best_play = { cards = { h[1] } }, cons_rec = { consumable = tarot, targets = { h[2], h[3] }, name = "The Empress" } }
check("USE advice: [1] is the consumable, [2] the play", QA.key_for("cons") == "1" and QA.key_for("play") == "2")
QA.press("1")
check("[1] preps the consumable and its targets", QA.armed and QA.armed.kind == "use" and #G.hand.highlighted == 2 and tarot.highlighted)
check("Space uses it", QA.confirm() == true and last() == "use" and calls[1].e.config.ref_table == tarot)
QA.press("1")
check("[1] right after is held back while the card is still leaving", QA.armed == nil and QA.want ~= nil)
setup()
h = G.hand.cards
tarot = card("The Empress", { usable = false })
G.consumeables.cards = { tarot }
tarot.area = G.consumeables
BALATRO_ADVISOR.result = { action = "USE_CONSUMABLE", best_play = { cards = { h[1] } }, cons_rec = { consumable = tarot, targets = {}, name = "The Empress" } }
QA.press("1")
check("unusable consumable: [1] falls through to the play", QA.armed and QA.armed.kind == "play" and not tarot.highlighted)

-- Hand: a non-urgent consumable is only on [4]
setup()
h = G.hand.cards
tarot = card("Jupiter")
G.consumeables.cards = { tarot }
BALATRO_ADVISOR.result = { action = "PLAY", best_play = { cards = { h[1] } }, cons_rec = { consumable = tarot, targets = {}, name = "Jupiter" } }
check("optional consumable: [1] play, [4] consumable", QA.key_for("play") == "1" and QA.key_for("cons") == "4")
QA.press("4")
check("[4] then Space uses it", QA.armed and QA.armed.kind == "use" and QA.confirm() and last() == "use")

-- Tweaked selection: Space plays what is highlighted, and refuses an empty or oversized selection
setup()
h = G.hand.cards
BALATRO_ADVISOR.result = { action = "PLAY", best_play = { cards = { h[1], h[2] } } }
QA.press("1")
G.hand.highlighted = {}
check("Space with nothing highlighted presses nothing", QA.confirm() == false and #calls == 0)
G.hand.highlighted = { h[1], h[2], h[3], h[4], h[5], h[6] }
check("Space with six cards highlighted presses nothing", QA.confirm() == false and #calls == 0)

-- Shop
setup(); mode = "SHOP"
local offer, owned = card("Blueprint", { cost = 10 }), card("Joker")
G.shop_jokers.cards = { offer }; G.jokers.cards = { owned }
BALATRO_ADVISOR.result = { is_shop = true, action = "BUY", buy_card = offer }
QA.press("1")
check("shop BUY: [1] focuses the card, Space buys it", QA.armed and QA.armed.kind == "buy" and QA.confirm() and last() == "buy"
    and calls[1].e.config.id == "buy")
setup(); mode = "SHOP"
offer = card("Blueprint", { cost = 11 })
G.shop_jokers.cards = { offer }
BALATRO_ADVISOR.result = { is_shop = true, action = "BUY", buy_card = offer }
QA.press("1")
check("shop BUY that cannot be afforded arms nothing", QA.armed == nil and #calls == 0)
setup(); mode = "SHOP"
offer, owned = card("Blueprint"), card("Joker")
G.shop_jokers.cards = { offer }; G.jokers.cards = { owned }
BALATRO_ADVISOR.result = { is_shop = true, action = "SWAP", buy_card = offer, sell_card = owned }
check("shop SWAP: [1] sell first, [2] buy", QA.key_for("sell") == "1" and QA.key_for("buy") == "2")
QA.press("1")
check("shop SWAP: Space sells", QA.armed and QA.armed.kind == "sell" and QA.confirm() and last() == "sell")
setup(); mode = "SHOP"
local pack = card("Buffoon Pack", { cost = 4 }); pack.ability.set = "Booster"
G.shop_booster.cards = { pack }
BALATRO_ADVISOR.result = { is_shop = true, action = "BUY", buy_card = pack }
QA.press("1")
check("shop pack: Space opens it", QA.armed and QA.armed.label == "Open Buffoon Pack" and QA.confirm() and last() == "use")
setup(); mode = "SHOP"
BALATRO_ADVISOR.result = { is_shop = true, action = "REROLL" }
local step = QA.extra_step()
check("shop REROLL shows as its own [1] button", step and step.kind == "reroll")
QA.press("1")
check("shop REROLL: Space rerolls", QA.armed and QA.confirm() and last() == "reroll")
G.GAME.dollars = 4; QA.block = nil
QA.press("1")
check("shop REROLL that cannot be afforded arms nothing", QA.armed == nil)
setup(); mode = "SHOP"
BALATRO_ADVISOR.result = { is_shop = true, action = "SKIP", joker_opt = { order = {} } }
QA.press("1")
check("shop SKIP: [1] orders Jokers, Space leaves", QA.armed and QA.armed.kind == "leave" and QA.confirm() and names() == "sort,leave")
setup(); mode = "SHOP"
local planet = card("Jupiter"); planet.ability.set = "Planet"
G.consumeables.cards = { planet }
BALATRO_ADVISOR.result = { is_shop = true, action = "SKIP", use_consumable = planet }
QA.press("1")
check("shop: a held Planet is used before leaving", QA.armed and QA.armed.kind == "use" and QA.confirm() and last() == "use")

-- Packs
setup(); mode = "BUFFOON_PACK"
offer = card("Blueprint")
G.pack_cards.cards = { offer }
BALATRO_ADVISOR.result = { is_shop = true, is_pack = true, action = "PICK", buy_card = offer }
QA.press("1")
check("Buffoon pack PICK: Space takes the Joker", QA.armed and QA.armed.kind == "pick" and QA.confirm() and last() == "use")
setup(); mode = "BUFFOON_PACK"
offer = card("Blueprint")
G.pack_cards.cards = { offer }; G.jokers.cards = P(5)
BALATRO_ADVISOR.result = { is_shop = true, is_pack = true, action = "PICK", buy_card = offer }
QA.press("1")
check("Buffoon pack PICK with no free slot arms nothing", QA.armed == nil)
setup(); mode = "TAROT_PACK"
h = G.hand.cards
tarot = card("Death"); tarot.ability.set = "Tarot"
G.pack_cards.cards = { tarot }
BALATRO_ADVISOR.result = { is_pack = true, action = "PICK", pick_card = tarot, targets = { h[1], h[2] }, is_death = true }
QA.press("1")
check("Arcana pack PICK: targets highlighted, Space uses the card", QA.armed and QA.armed.kind == "use" and #G.hand.highlighted == 2
    and QA.confirm() and last() == "use")
setup(); mode = "PLANET_PACK"
G.pack_cards.cards = { card("Jupiter") }
BALATRO_ADVISOR.result = { is_pack = true, action = "SKIP" }
QA.press("1")
check("pack SKIP: Space skips the pack", QA.armed and QA.confirm() and last() == "skip_pack")

-- Blind select
local function blind_ui()
    local btn, skip = { id = "select" }, { id = "skip" }
    G.blind_select_opts = { small = { get_UIE_by_ID = function(_, id)
        if id == "select_blind_button" then return btn end
        if id == "tag_Small" then return { children = { {}, skip } } end
    end } }
    return btn, skip
end
setup(); mode = "BLIND_SELECT"
local btn = blind_ui()
BALATRO_ADVISOR.result = { is_blind_select = true, action = "PLAY_BLIND" }
QA.press("1")
check("blind PLAY: Space selects the blind", QA.armed and QA.confirm() and last() == "select_blind" and calls[1].e == btn)
setup(); mode = "BLIND_SELECT"
btn = blind_ui()
BALATRO_ADVISOR.result = { is_blind_select = true, action = "WARN_BOSS" }
QA.press("1")
check("blind WARN_BOSS (play, with a warning): Space selects the blind", QA.armed and QA.confirm() and last() == "select_blind")
setup(); mode = "BLIND_SELECT"
local _, skip = blind_ui()
BALATRO_ADVISOR.result = { is_blind_select = true, action = "SKIP_TAG" }
QA.press("1")
check("blind SKIP: Space skips for the tag", QA.armed and QA.confirm() and last() == "skip_blind" and calls[1].e == skip)
setup(); mode = "BLIND_SELECT"
blind_ui()
BALATRO_ADVISOR.result = { is_blind_select = true, action = "REROLL_BOSS" }
QA.press("1")
check("blind REROLL_BOSS without the voucher arms nothing", QA.armed == nil and #calls == 0)
G.GAME.used_vouchers.v_retcon = true
QA.press("1")
check("blind REROLL_BOSS with Retcon: Space rerolls", QA.armed and QA.confirm() and last() == "reroll_boss")

-- Advice from another screen is never acted on
setup(); mode = "SHOP"
BALATRO_ADVISOR.result = { action = "PLAY", best_play = { cards = { G.hand.cards[1] } } }
QA.press("1")
check("hand advice left over in the shop arms nothing", QA.armed == nil and #calls == 0)

print(fails == 0 and "\nall quick-action checks passed" or ("\n" .. fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
