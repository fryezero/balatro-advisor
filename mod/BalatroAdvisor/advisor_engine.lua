-- Balatro Advisor v3.1 - decision engine
-- Play/discard choices for the current hand, the round solver (chance of clearing the blind), Joker and
-- card ordering, Safe-to-Farm, Blueprint/Brainstorm phase swaps and Boss Blind handling. Scores come
-- from FastSim; Divvy's simulator is only used when a modded Joker is in the lineup.

local Engine = {}
local FastSim = nil
local Config = { enabled = true, goal_mode = "ANTE8", safe_farm = true, bp_micro = true }

-- True when the player explicitly set Endless Mode OR has already won Ante 8 and continued into Endless.
function Engine.is_endless_mode()
    if Config.goal_mode == "ENDLESS" then return true end
    if G and G.GAME then
        if G.GAME.won == true then return true end
        local ante = G.GAME.round_resets and tonumber(G.GAME.round_resets.ante) or 1
        local win_ante = tonumber(G.GAME.win_ante) or 8
        if ante > win_ante then return true end
    end
    return false
end

-- The advisor's own random numbers for its sampling. Seeded from the game state before every
-- analysis, so the same situation always produces the same advice (math.random is shared with the
-- game's visual effects and would make recommendations flicker between identical states).
local rng_state = 1
function Engine.reseed()
    local h = 7
    local function mix(v)
        local s = tostring(v)
        for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483629 end
    end
    if G and G.GAME then
        local cr = G.GAME.current_round or {}
        mix(G.GAME.pseudorandom and G.GAME.pseudorandom.seed or "")
        mix(G.GAME.round or 0); mix(G.GAME.chips or 0); mix(G.GAME.dollars or 0)
        mix(cr.hands_left or 0); mix(cr.discards_left or 0); mix(cr.reroll_cost or 0)
        mix(G.deck and G.deck.cards and #G.deck.cards or 0)
        mix(G.hand and G.hand.cards and #G.hand.cards or 0)
        mix(G.jokers and G.jokers.cards and #G.jokers.cards or 0)
        mix(G.consumeables and G.consumeables.cards and #G.consumeables.cards or 0)
    end
    rng_state = (h % 2147483646) + 1
end
-- Seed the advisor's random stream from an explicit key (e.g. one shop visit), so that every
-- analysis made with that key draws the same sample hands
function Engine.reseed_key(key)
    local h = 7
    local s = tostring(key)
    for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483629 end
    rng_state = (h % 2147483646) + 1
end
-- Same call shapes as Engine.random(n) and Engine.random(a, b)
function Engine.random(a, b)
    rng_state = (rng_state * 48271) % 2147483647
    local u = (rng_state - 1) / 2147483646
    if not a then return u end
    if not b then a, b = 1, a end
    local v = a + math.floor(u * (b - a + 1))
    return (v > b) and b or v
end

function Engine.set_fast_sim(fs)
    FastSim = fs
    Engine.fast_sim = fs
end

function Engine.set_config(cfg)
    if cfg then Config = cfg end
end

function Engine.get_config()
    return Config
end

local SUITS = { "Spades", "Hearts", "Clubs", "Diamonds" }
local SUIT_SHORT = { Spades = "s", Hearts = "h", Clubs = "c", Diamonds = "d" }
local RANK_SHORT = {
    [2] = "2", [3] = "3", [4] = "4", [5] = "5", [6] = "6", [7] = "7",
    [8] = "8", [9] = "9", [10] = "10", [11] = "J", [12] = "Q", [13] = "K", [14] = "A"
}
local STRAIGHT_WINDOWS = {
    {14, 13, 12, 11, 10}, {13, 12, 11, 10, 9}, {12, 11, 10, 9, 8},
    {11, 10, 9, 8, 7}, {10, 9, 8, 7, 6}, {9, 8, 7, 6, 5},
    {8, 7, 6, 5, 4}, {7, 6, 5, 4, 3}, {6, 5, 4, 3, 2}, {14, 5, 4, 3, 2}
}

-- Tight 2.5ms per-frame budget guarantees zero stutter at 60/120fps
local YIELD_BUDGET_SEC = 0.0025
local frame_start_time = 0
local yield_enabled = true
local yield_lock_depth = 0

function Engine.reset_frame_budget()
    frame_start_time = (love and love.timer and love.timer.getTime()) or 0
end

function Engine.set_yield_enabled(enabled)
    yield_enabled = enabled ~= false
end

-- Reference-counted yield lock for temporary live-state mutations (nested-safe!)
function Engine.push_no_yield()
    yield_lock_depth = yield_lock_depth + 1
end

function Engine.pop_no_yield()
    if yield_lock_depth > 0 then yield_lock_depth = yield_lock_depth - 1 end
end

function Engine.maybe_yield()
    if not yield_enabled or yield_lock_depth > 0 then return end
    if not coroutine.running() then return end
    local now = (love and love.timer and love.timer.getTime()) or 0
    if now - frame_start_time >= YIELD_BUDGET_SEC then
        coroutine.yield()
    end
end

function Engine.format_num(n)
    if not n or n ~= n then return "0" end
    if n == math.huge or n >= 1e308 then return "naneinf" end
    if n == -math.huge or n <= -1e308 then return "-naneinf" end
    local sign = n < 0 and "-" or ""
    local a = math.abs(n)
    if a >= 1e12 then
        local exp = math.floor(math.log10(a))
        return string.format("%s%.2fe%d", sign, a / (10 ^ exp), exp)
    end
    a = math.floor(a + 0.5)
    if a >= 1e9 then
        return string.format("%s%.2fB", sign, a / 1e9)
    elseif a >= 1e6 then
        return string.format("%s%.2fM", sign, a / 1e6)
    elseif a >= 1e4 then
        return string.format("%s%.1fK", sign, a / 1e3)
    else
        return sign .. tostring(a)
    end
end

function Engine.format_cards(cards)
    if not cards or #cards == 0 then return "" end
    local hand_pos = nil
    local out = {}
    for _, c in ipairs(cards) do
        if c.facing == "back" then
            if not hand_pos and G and G.hand and G.hand.cards then
                hand_pos = {}
                for i, hc in ipairs(G.hand.cards) do hand_pos[hc] = i end
            end
            local idx = hand_pos and hand_pos[c]
            out[#out + 1] = idx and ("#" .. tostring(idx) .. "(?)") or "??"
        elseif c.ability and c.ability.effect == "Stone Card" then
            out[#out + 1] = "Stn"
        elseif c.base then
            local r = RANK_SHORT[c.base.id] or tostring(c.base.id or "?")
            local s = (c.ability and c.ability.effect == "Wild Card") and "w" or (SUIT_SHORT[c.base.suit] or "?")
            out[#out + 1] = r .. s
        end
    end
    return table.concat(out, " ")
end

-- Gather active Joker metadata once per analysis
function Engine.get_joker_info(jokers_list)
    local info = {
        by_key = {},
        count_by_key = {},
        has_mime = false,
        mime_count = 0,
        has_pareidolia = false,
        has_four_fingers = false,
        has_shortcut = false,
        has_smeared = false,
        has_splash = false,
        has_flower_pot = false,
        has_seeing_double = false,
        has_blueprint = false,
        has_brainstorm = false,
        ride_the_bus_mult = 0,
        obelisk_xmult = 1,
        has_green_joker = false,
        has_delayed_grat = false,
        has_banner = false,
        has_burnt = false,
        has_mail = false,
        mail_count = 0,
        has_castle = false,
        has_hit_the_road = false,
        has_faceless = false,
        has_trading = false,
        has_yorick = false,
        has_square = false,
        has_trousers = false,
        has_wee = false,
        has_runner = false,
        has_hiker = false,
        has_dna = false,
        has_sixth_sense = false,
        has_vampire = false,
        has_baron = false,
        has_shoot_the_moon = false,
        has_order_sensitive = false,
    }
    if not jokers_list then return info end

    local order_jokers = {
        j_hanging_chad = true, j_photograph = true, j_smiley = true, j_scary_face = true,
        j_sock_and_buskin = true, j_triboulet = true, j_fibonacci = true, j_walkie_talkie = true,
        j_even_steven = true, j_odd_todd = true, j_scholar = true, j_bloodstone = true,
        j_arrowhead = true, j_onyx_agate = true, j_greedy_joker = true, j_lusty_joker = true,
        j_wrathful_joker = true, j_gluttenous_joker = true, j_idol = true, j_ancient = true,
        j_hiker = true, j_dusk = true, j_selzer = true, j_hack = true, j_business = true,
        j_midas_mask = true, j_vampire = true, j_wee = true,
    }

    for _, j in ipairs(jokers_list) do
        if not j.debuff and j.config and j.config.center then
            local k = j.config.center.key
            info.by_key[k] = j
            info.count_by_key[k] = (info.count_by_key[k] or 0) + 1
            if k == "j_mime" then info.has_mime = true; info.mime_count = info.mime_count + 1 end
            if k == "j_pareidolia" then info.has_pareidolia = true end
            if k == "j_four_fingers" then info.has_four_fingers = true end
            if k == "j_shortcut" then info.has_shortcut = true end
            if k == "j_smeared" then info.has_smeared = true end
            if k == "j_splash" then info.has_splash = true end
            if k == "j_flower_pot" then info.has_flower_pot = true end
            if k == "j_seeing_double" then info.has_seeing_double = true end
            if k == "j_blueprint" then info.has_blueprint = true end
            if k == "j_brainstorm" then info.has_brainstorm = true end
            if k == "j_ride_the_bus" and j.ability then
                info.ride_the_bus_mult = math.max(info.ride_the_bus_mult, tonumber(j.ability.mult) or 0)
            end
            if k == "j_obelisk" and j.ability then
                info.obelisk_xmult = math.max(info.obelisk_xmult, tonumber(j.ability.x_mult) or 1)
            end
            if k == "j_green_joker" then info.has_green_joker = true end
            if k == "j_delayed_grat" then info.has_delayed_grat = true end
            if k == "j_banner" then info.has_banner = true end
            if k == "j_burnt" then info.has_burnt = true end
            if k == "j_mail" then info.has_mail = true; info.mail_count = info.mail_count + 1 end
            if k == "j_castle" then info.has_castle = true end
            if k == "j_hit_the_road" then info.has_hit_the_road = true end
            if k == "j_faceless" then info.has_faceless = true end
            if k == "j_trading" then info.has_trading = true end
            if k == "j_yorick" then info.has_yorick = true end
            if k == "j_square" then info.has_square = true end
            if k == "j_trousers" then info.has_trousers = true end
            if k == "j_wee" then info.has_wee = true end
            if k == "j_runner" then info.has_runner = true end
            if k == "j_hiker" then info.has_hiker = true end
            if k == "j_dna" then info.has_dna = true end
            if k == "j_sixth_sense" then info.has_sixth_sense = true end
            if k == "j_vampire" then info.has_vampire = true end
            if k == "j_baron" then info.has_baron = true end
            if k == "j_shoot_the_moon" then info.has_shoot_the_moon = true end
            if order_jokers[k] then info.has_order_sensitive = true end
        end
    end
    return info
end

local function is_face_card(card, jinfo)
    if not card or card.debuff then return false end
    if card.ability and card.ability.effect == "Stone Card" then return false end
    if jinfo and jinfo.has_pareidolia then return true end
    local id = card.base and card.base.id
    return id == 11 or id == 12 or id == 13
end

local function would_reset_obelisk(hand_name)
    if not G or not G.GAME or not G.GAME.hands or not G.GAME.hands[hand_name] then return false end
    local play_more_than = G.GAME.hands[hand_name].played or 0
    if play_more_than == 0 then return false end
    for k, v in pairs(G.GAME.hands) do
        local vis = (SMODS and SMODS.is_poker_hand_visible) and SMODS.is_poker_hand_visible(k) or v.visible
        if k ~= hand_name and (v.played or 0) >= play_more_than and vis then
            return false
        end
    end
    return true
end

-- Fast zero-allocation simulation via FastSim (20-50x faster than DV.SIM, with exact RNG EV!)
-- unknown_held: how many face-down cards are also held (their suits and ranks are not known)
function Engine.simulate_fast(played_cards, all_hand_cards, jokers_order, custom_order, discards_left_override, neutral_blind, env_cache, card_cache, unknown_held)
    if not FastSim then
        return Engine.simulate(played_cards, all_hand_cards, jokers_order, custom_order, discards_left_override, neutral_blind)
    end
    if not played_cards or #played_cards == 0 then
        return { min = 0, exact = 0, max = 0, ev = 0, dollars = 0, hand_name = "None", scoring_count = 0, glass_scored = 0, face_scored = false, enhanced_scored = 0, twos_scored = 0 }
    end

    Engine.maybe_yield()

    local env = env_cache or FastSim.make_env(jokers_order or (G.jokers and G.jokers.cards) or {}, discards_left_override, neutral_blind)
    local cache = card_cache or {}
    local function get_cc(c)
        local cc = cache[c]
        if not cc then
            cc = FastSim.compile_card(c)
            cache[c] = cc
        end
        return cc
    end

    local played_set = {}
    local comp_played = {}
    for i, c in ipairs(played_cards) do
        played_set[c] = true
        comp_played[i] = get_cc(c)
    end
    if not custom_order and #comp_played > 1 then
        table.sort(comp_played, function(a, b) return (a.x or 0) < (b.x or 0) end)
    end

    local comp_held = {}
    for _, c in ipairs(all_hand_cards or {}) do
        if not played_set[c] then
            comp_held[#comp_held + 1] = get_cc(c)
        end
    end

    return FastSim.eval(comp_played, comp_held, env, unknown_held)
end

-- Safe, side-effect-free wrapper around DV.SIM.run() (falls back to FastSim if DVPreview is absent;
-- blends FastSim's true mathematical RNG EV when DV.SIM has min ~= max so Lucky/Bloodstone aren't biased!)
-- Scores one play. FastSim is used whenever it models every Joker in the lineup: measured against
-- real game results it is the more accurate of the two (and far faster). Divvy's simulator is kept
-- for lineups that include modded Jokers FastSim does not know.
function Engine.simulate(played_cards, all_hand_cards, jokers_order, custom_order, discards_left_override, neutral_blind)
    if FastSim and (not DV or not DV.SIM or not DV.SIM.run or Config.prefer_dv ~= true and FastSim.covers(jokers_order or (G.jokers and G.jokers.cards))) then
        return Engine.simulate_fast(played_cards, all_hand_cards, jokers_order, custom_order, discards_left_override, neutral_blind)
    end
    if not DV or not DV.SIM or not DV.SIM.run then
        return Engine.simulate_fast(played_cards, all_hand_cards, jokers_order, custom_order, discards_left_override, neutral_blind)
    end
    if not played_cards or #played_cards == 0 then
        return { min = 0, exact = 0, max = 0, ev = 0, dollars = 0, hand_name = "None", scoring_count = 0, glass_scored = 0, face_scored = false, enhanced_scored = 0, twos_scored = 0 }
    end

    Engine.maybe_yield()

    local orig_hand_cards = G.hand.cards
    local orig_highlighted = G.hand.highlighted
    local orig_jokers = G.jokers.cards
    local orig_blind_triggered = G.GAME.blind and G.GAME.blind.triggered
    local orig_blind_disabled = G.GAME.blind and G.GAME.blind.disabled
    local orig_discards_left = G.GAME.current_round and G.GAME.current_round.discards_left

    -- Always coerce highlighted to boolean so nil keys are never skipped on restore
    local saved_hl = {}
    for _, c in ipairs(orig_hand_cards) do saved_hl[c] = (c.highlighted == true) end
    for _, c in ipairs(all_hand_cards) do
        if saved_hl[c] == nil then saved_hl[c] = (c.highlighted == true) end
    end

    local saved_tx = nil
    if custom_order then
        saved_tx = {}
        for i, c in ipairs(played_cards) do
            if c.T then
                saved_tx[c] = c.T.x
                c.T.x = i * 10
            end
        end
    end

    local played_set = {}
    local played_copy = {}
    for i, c in ipairs(played_cards) do
        played_set[c] = true
        played_copy[i] = c
    end

    G.hand.cards = all_hand_cards
    G.hand.highlighted = played_copy
    for _, c in ipairs(all_hand_cards) do
        c.highlighted = played_set[c] == true
    end
    if jokers_order then G.jokers.cards = jokers_order end
    if neutral_blind and G.GAME.blind then G.GAME.blind.disabled = true end
    if discards_left_override ~= nil and G.GAME.current_round then
        G.GAME.current_round.discards_left = discards_left_override
    end

    local ok, res = pcall(DV.SIM.run)
    local hand_name = (DV.SIM.env and DV.SIM.env.scoring_name) or "High Card"
    local scoring_cards = (DV.SIM.env and DV.SIM.env.scoring_cards) or {}
    local glass_scored = 0
    local face_scored = false
    local enhanced_scored = 0
    local twos_scored = 0
    for _, sc in ipairs(scoring_cards) do
        if not sc.debuff then
            local eff = sc.ability and sc.ability.effect
            if eff == "Glass Card" then glass_scored = glass_scored + 1 end
            if eff and eff ~= "Base" and eff ~= "" then enhanced_scored = enhanced_scored + 1 end
            if sc.rank == 11 or sc.rank == 12 or sc.rank == 13 then face_scored = true end
            if sc.rank == 2 and eff ~= "Stone Card" then twos_scored = twos_scored + 1 end
        end
    end
    local scoring_count = #scoring_cards

    -- Always restore original game state
    G.hand.cards = orig_hand_cards
    G.hand.highlighted = orig_highlighted
    G.jokers.cards = orig_jokers
    if G.GAME.blind then
        G.GAME.blind.triggered = orig_blind_triggered
        G.GAME.blind.disabled = orig_blind_disabled
    end
    if discards_left_override ~= nil and G.GAME.current_round then
        G.GAME.current_round.discards_left = orig_discards_left
    end
    for c, was_hl in pairs(saved_hl) do
        c.highlighted = was_hl
    end
    if saved_tx then
        for c, tx in pairs(saved_tx) do c.T.x = tx end
    end

    if not ok or not res or not res.score then
        return { min = 0, exact = 0, max = 0, ev = 0, dollars = 0, hand_name = hand_name, scoring_count = 0, glass_scored = 0, face_scored = false, enhanced_scored = 0, twos_scored = 0 }
    end

    local min_s = tonumber(res.score.min) or 0
    local max_s = tonumber(res.score.max) or min_s
    local exact_s = tonumber(res.score.exact) or min_s
    local dollars = (res.dollars and tonumber(res.dollars.min)) or 0
    local ev_s = (min_s + max_s) * 0.5
    -- When RNG creates a spread (Lucky / Bloodstone / Misprint), use FastSim's true mathematical EV clamped to [min, max]
    if FastSim and max_s > min_s + 0.5 then
        local fr = Engine.simulate_fast(played_cards, all_hand_cards, jokers_order, custom_order, discards_left_override, neutral_blind)
        if fr and fr.ev then
            ev_s = math.max(min_s, math.min(max_s, fr.ev))
            if fr.dollars and fr.dollars > dollars then dollars = fr.dollars end
        end
    end

    return {
        min = min_s,
        exact = exact_s,
        max = max_s,
        ev = ev_s,
        dollars = dollars,
        hand_name = hand_name,
        scoring_count = scoring_count,
        glass_scored = glass_scored,
        face_scored = face_scored,
        enhanced_scored = enhanced_scored,
        twos_scored = twos_scored,
    }
end

local function card_hold_value(card, jinfo, allow_peek)
    local v = 0
    if not card then return -5 end
    if card.facing == "back" and not allow_peek then
        local bname = (G and G.GAME and G.GAME.blind and not G.GAME.blind.disabled and G.GAME.blind.name) or ""
        if bname == "The Mark" and not (jinfo and jinfo.has_pareidolia) then
            if jinfo and jinfo.by_key["j_ride_the_bus"] then return -20 end
            return 6
        end
        return 3
    end
    if card.debuff then return -5 end
    local eff = card.ability and card.ability.effect
    if eff == "Steel Card" then v = v + 35 end
    if eff == "Gold Card" then v = v + 14 end
    if card.seal == "Blue" then v = v + 26 end
    if card.seal == "Red" then v = v + 15 end
    if card.seal == "Gold" then v = v + 10 end
    if card.seal == "Purple" then v = v - 28 end
    if card.edition then
        if card.edition.polychrome then v = v + 25
        elseif card.edition.holo then v = v + 15
        elseif card.edition.foil then v = v + 10 end
    end
    if eff == "Glass Card" or eff == "Mult Card" or eff == "Lucky Card" or eff == "Bonus Card" or eff == "Wild Card" then
        v = v + 8
    end
    if jinfo then
        if jinfo.by_key["j_ride_the_bus"] and is_face_card(card, jinfo) then v = v - 18 end
        if jinfo.has_baron and card.base and card.base.id == 13 then v = v + 45 end
        if jinfo.has_shoot_the_moon and card.base and card.base.id == 12 then v = v + 25 end
        if jinfo.has_mime and (eff == "Steel Card" or eff == "Gold Card" or card.seal == "Blue") then v = v + 22 end
        if jinfo.has_mail and G.GAME and G.GAME.current_round and G.GAME.current_round.mail_card
            and card.base and card.base.id == G.GAME.current_round.mail_card.id then
            v = v - 22
        end
        if jinfo.has_hit_the_road and card.base and card.base.id == 11 then v = v - 24 end
        if jinfo.has_castle and G.GAME and G.GAME.current_round and G.GAME.current_round.castle_card
            and card.base and card.base.suit == G.GAME.current_round.castle_card.suit then
            v = v - 12
        end
    end
    v = v + ((card.base and card.base.nominal) or 0) * 0.4
    return v
end

local function winning_conservation_score(res, played_cards, hand_cards, jinfo)
    local score = 0
    local tags = {}
    local played_set = {}
    for _, c in ipairs(played_cards) do played_set[c] = true end
    local mime_mult = 1 + (jinfo and jinfo.mime_count or 0)

    if (res.glass_scored or 0) > 0 then score = score - 500 * res.glass_scored end
    if jinfo then
        local scores_face = res.face_scored or (jinfo.has_pareidolia and (res.scoring_count or 0) > 0)
        if jinfo.ride_the_bus_mult > 0 and scores_face then
            score = score - 1200 * jinfo.ride_the_bus_mult
        elseif jinfo.by_key["j_ride_the_bus"] and not scores_face then
            score = score + 20
        end
        if jinfo.obelisk_xmult > 1 and would_reset_obelisk(res.hand_name) then
            score = score - 1500 * jinfo.obelisk_xmult
        end
    end

    local held_blue, held_gold = 0, 0
    for _, c in ipairs(hand_cards) do
        if not played_set[c] and not c.debuff then
            if c.seal == "Blue" then held_blue = held_blue + 1 end
            if c.ability and c.ability.effect == "Gold Card" then held_gold = held_gold + 1 end
        end
    end
    score = score + held_blue * 65 * mime_mult + held_gold * 30 * mime_mult + (res.dollars or 0) * 10

    if held_blue > 0 then tags[#tags + 1] = "Blue Seal" end
    if held_gold > 0 then tags[#tags + 1] = "+$" .. tostring(held_gold * 3 * mime_mult) .. " Gold" end
    if (res.dollars or 0) > 0 then tags[#tags + 1] = "+$" .. tostring(res.dollars) end

    if jinfo then
        if jinfo.has_square and #played_cards == 4 then score = score + 40; tags[#tags + 1] = "Square" end
        if jinfo.has_trousers and (res.hand_name == "Two Pair" or res.hand_name == "Full House") then score = score + 40; tags[#tags + 1] = "Trousers" end
        if jinfo.has_wee and (res.twos_scored or 0) > 0 then score = score + 25 * res.twos_scored end
        if jinfo.has_runner and (res.hand_name == "Straight" or res.hand_name == "Straight Flush") then score = score + 35 end
        if jinfo.has_hiker then score = score + 5 * (res.scoring_count or 0) end
        local hpr = (G.GAME and G.GAME.current_round and G.GAME.current_round.hands_played) or 0
        if jinfo.has_dna and hpr == 0 and #played_cards == 1 then score = score + 80; tags[#tags + 1] = "DNA" end
        if jinfo.has_sixth_sense and hpr == 0 and #played_cards == 1 and played_cards[1].base and played_cards[1].base.id == 6 then score = score + 75; tags[#tags + 1] = "6th Sense" end
        if jinfo.has_vampire and (res.enhanced_scored or 0) > 0 then score = score + 20 * res.enhanced_scored end
    end

    -- Boss Blind-aware conservation (The Tooth, The Ox, The Arm)
    local bname = (G and G.GAME and G.GAME.blind and not G.GAME.blind.disabled and G.GAME.blind.name) or ""
    if bname == "The Tooth" then
        score = score - 45 * #played_cards
        if #played_cards <= 2 then tags[#tags + 1] = "saves $ (Tooth)" end
    elseif bname == "The Ox" then
        local mph = G.GAME and G.GAME.current_round and G.GAME.current_round.most_played_poker_hand
        local dollars = (G.GAME and tonumber(G.GAME.dollars)) or 0
        if mph and res.hand_name == mph and dollars >= 6 then
            score = score - 250 * math.min(6, math.floor(dollars / 5) + 1)
        elseif mph and dollars >= 6 then
            tags[#tags + 1] = "saves $" .. tostring(dollars) .. " (Ox)"
        end
    elseif bname == "The Arm" then
        local hdata = G.GAME and G.GAME.hands and G.GAME.hands[res.hand_name]
        local lv = (hdata and hdata.level) or 1
        if lv > 1 then
            score = score - 90 * (lv - 1)
        else
            tags[#tags + 1] = "protects Lv (Arm)"
        end
    end

    -- The Pillar prep: on Small/Big Blind before The Pillar, avoid playing high-value/enhanced/sealed
    -- cards unnecessarily so they remain un-debuffed for the Boss Blind!
    local upcoming_boss = G and G.GAME and G.GAME.round_resets and G.GAME.round_resets.blind_choices and G.GAME.round_resets.blind_choices.Boss
    if upcoming_boss == "bl_pillar" and (bname == "Small Blind" or bname == "Big Blind") then
        local pillar_pen = 0
        for _, c in ipairs(played_cards) do
            if c.seal or c.edition or (c.ability and c.ability.effect and c.ability.effect ~= "Base" and c.ability.effect ~= "") then
                pillar_pen = pillar_pen + 35
            else
                pillar_pen = pillar_pen + 8
            end
        end
        score = score - pillar_pen
        if pillar_pen <= 20 then tags[#tags + 1] = "saves cards (Pillar)" end
    end

    return score, tags
end

local RARE_MOUTH_HANDS = {
    ["Full House"] = true, ["Four of a Kind"] = true, ["Straight Flush"] = true,
    ["Royal Flush"] = true, ["Five of a Kind"] = true, ["Flush House"] = true, ["Flush Five"] = true,
}

local function scaling_reset_penalty(res, jinfo, needed, hands_left)
    if not jinfo then return 0, nil end
    if hands_left <= 1 and res.min >= needed then return 0, nil end
    local penalty, warn = 0, nil
    local scores_face = res.face_scored or (jinfo.has_pareidolia and (res.scoring_count or 0) > 0)
    if jinfo.by_key["j_ride_the_bus"] and scores_face then
        local bm = jinfo.ride_the_bus_mult or 0
        local bus_pen = (bm >= 8) and 0.80 or ((bm >= 4) and 0.65 or ((bm >= 1) and 0.45 or 0.25))
        penalty = math.min(0.85, penalty + bus_pen); warn = "resets Bus!"
    end
    if jinfo.obelisk_xmult >= 1.2 and would_reset_obelisk(res.hand_name) then
        local ob_pen = (jinfo.obelisk_xmult >= 1.6) and 0.78 or 0.50
        penalty = math.min(0.85, penalty + ob_pen); warn = "resets Obelisk!"
    end

    -- Boss Blind-aware play penalties (The Ox, The Mouth, The Arm)
    local bname = (G and G.GAME and G.GAME.blind and not G.GAME.blind.disabled and G.GAME.blind.name) or ""
    if bname == "The Ox" then
        local mph = G.GAME and G.GAME.current_round and G.GAME.current_round.most_played_poker_hand
        local dollars = (G.GAME and tonumber(G.GAME.dollars)) or 0
        if mph and res.hand_name == mph and dollars >= 8 and hands_left >= 2 then
            local ox_pen = (dollars >= 25) and 0.72 or ((dollars >= 15) and 0.55 or 0.35)
            penalty = math.min(0.80, penalty + ox_pen)
            warn = warn or ("The Ox: loses $" .. tostring(dollars) .. "!")
        end
    elseif bname == "The Mouth" then
        local only_hand = G.GAME and G.GAME.blind and G.GAME.blind.only_hand
        if not only_hand and hands_left >= 2 and res.min < needed and RARE_MOUTH_HANDS[res.hand_name] then
            penalty = math.min(0.55, penalty + 0.30)
            warn = warn or ("Mouth: hard to repeat " .. res.hand_name)
        end
    elseif bname == "The Arm" then
        local hdata = G.GAME and G.GAME.hands and G.GAME.hands[res.hand_name]
        local lv = (hdata and hdata.level) or 1
        if lv >= 3 and hands_left >= 2 and res.min < needed then
            penalty = math.min(0.45, penalty + 0.12)
            warn = warn or ("The Arm: -1 Lv to " .. res.hand_name)
        end
    end

    return penalty, warn
end

local REPEATABLE_CARD_SHARP_HANDS = {
    ["High Card"] = 1.36,
    ["Pair"] = 1.38,
    ["Two Pair"] = 1.24,
}

-- Multi-hand tactical multiplier for non-winning plays when hands_left >= 2:
-- 1) Card Sharp: unlocking 3x on a repeatable hand for remaining hands beats a 1-off hand!
-- 2) Permanent Scaling & Cash triggers (Trousers, Runner, Square, Wee, Vampire, Hiker, 6th Sense, Gold Seal/Business/Ticket)
-- 3) Non-winning Glass / Blue Seal / Steel King / Dusk-Acrobat conservation (don't burn irreplaceable cards for tiny chip gains!)
local function non_winning_tactical_mult(res, played_cards, hand_cards, jinfo, needed, hands_left)
    if not res or hands_left < 2 or needed <= 0 then return 1 end
    local mult = 1.0
    local bname = (G and G.GAME and G.GAME.blind and not G.GAME.blind.disabled and G.GAME.blind.name) or ""
    if jinfo then
        -- 1. Card Sharp unlock credit (only when not yet played this round & blind allows repeating!)
        if jinfo.by_key["j_card_sharp"] and bname ~= "The Eye" and bname ~= "The Needle" then
            local hd = G and G.GAME and G.GAME.hands and G.GAME.hands[res.hand_name]
            local ptr = (hd and hd.played_this_round) or 0
            if ptr == 0 then
                local cs_m = REPEATABLE_CARD_SHARP_HANDS[res.hand_name]
                if not cs_m and res.hand_name == "Flush" then
                    -- Flush is easily repeatable on Checkered / Smeared / flush-fixed decks
                    local flush_easy = jinfo.has_smeared or (G and G.GAME and G.GAME.selected_back and G.GAME.selected_back.name == "Checkered Deck")
                    if flush_easy then cs_m = 1.24 end
                end
                if cs_m then mult = mult * cs_m end
            end
        end

        -- 2. Permanent scaling & econ play credit (compounds across the entire run!)
        if jinfo.has_trousers and (res.hand_name == "Two Pair" or res.hand_name == "Full House") then mult = mult * 1.12 end
        if jinfo.has_runner and (res.hand_name == "Straight" or res.hand_name == "Straight Flush") then mult = mult * 1.12 end
        if jinfo.has_square and #played_cards == 4 then mult = mult * 1.10 end
        if jinfo.has_wee and (res.twos_scored or 0) > 0 then mult = mult * (1 + 0.08 * math.min(3, res.twos_scored)) end
        if jinfo.by_key["j_ride_the_bus"] and not (res.face_scored or (jinfo.has_pareidolia and (res.scoring_count or 0) > 0)) then
            mult = mult * 1.05
        end
        if jinfo.has_vampire and (res.enhanced_scored or 0) > 0 then mult = mult * (1 + 0.06 * math.min(3, res.enhanced_scored)) end
        if jinfo.has_hiker and (res.scoring_count or 0) > 0 then mult = mult * (1 + 0.02 * math.min(5, res.scoring_count)) end
        if jinfo.by_key["j_supernova"] then
            local mph_s = G and G.GAME and G.GAME.current_round and G.GAME.current_round.most_played_poker_hand
            if mph_s and res.hand_name == mph_s then mult = mult * 1.12 end
        end
        local hpr = (G and G.GAME and G.GAME.current_round and G.GAME.current_round.hands_played) or 0
        if jinfo.has_sixth_sense and hpr == 0 and #played_cards == 1 and played_cards[1].base and played_cards[1].base.id == 6 then
            mult = mult * 1.28
        end
    end

    -- Immediate cash earned on this play (Gold Seal, Business Card, Golden Ticket, Rough Gem, To Do List)
    if (res.dollars or 0) > 0 then
        mult = mult * (1 + math.min(0.18, res.dollars * 0.025))
    end

    -- 3. Non-winning Glass & Held-Card conservation (avoid wasting Glass / Blue Seal / Steel Kings on non-winning hands!)
    local has_dusk = jinfo and jinfo.by_key["j_dusk"] ~= nil
    if (res.glass_scored or 0) > 0 then
        local g_pen = has_dusk and 0.90 or 0.94
        mult = mult * (g_pen ^ math.min(3, res.glass_scored))
    end
    local played_hold_loss = 0
    for _, c in ipairs(played_cards) do
        if not c.debuff then
            if c.seal == "Blue" then played_hold_loss = played_hold_loss + 0.05 end
            local eff = c.ability and c.ability.effect
            if eff == "Steel Card" then
                played_hold_loss = played_hold_loss + ((jinfo and (jinfo.has_baron or jinfo.has_mime)) and 0.08 or 0.04)
            elseif eff == "Gold Card" and jinfo and jinfo.has_mime then
                played_hold_loss = played_hold_loss + 0.04
            end
            if has_dusk and c.seal == "Red" and res.ev < needed * 0.65 then
                played_hold_loss = played_hold_loss + 0.06
            end
        end
    end
    if played_hold_loss > 0 then
        mult = mult * math.max(0.75, 1 - played_hold_loss)
    end
    return mult
end

local function is_better_play(cand, best, cand_cards, best_cards, hand_cards, jinfo, needed, hands_left)
    if not best then return true end
    local cand_wins = needed > 0 and cand.min >= needed
    local best_wins = needed > 0 and best.min >= needed
    local cp = scaling_reset_penalty(cand, jinfo, needed, hands_left)
    local bp = scaling_reset_penalty(best, jinfo, needed, hands_left)
    -- Don't throw away a stacked Ride the Bus / Obelisk (or The Ox bankroll) just to one-shot
    -- when we have spare hands and a non-resetting play comfortably paces the blind!
    if cand_wins ~= best_wins then
        if hands_left >= 2 and needed > 0 then
            local safe_pace = needed / math.max(1.5, hands_left - 0.5)
            if cand_wins and cp >= 0.60 and bp == 0 and best.ev >= safe_pace then return false end
            if best_wins and bp >= 0.60 and cp == 0 and cand.ev >= safe_pace then return true end
        end
        return cand_wins
    end

    if cand_wins and best_wins then
        local cw = winning_conservation_score(cand, cand_cards, hand_cards, jinfo)
        local bw = winning_conservation_score(best, best_cards, hand_cards, jinfo)
        if math.abs(cw - bw) > 0.5 then return cw > bw end
        if math.abs(cand.ev - best.ev) > 0.5 then return cand.ev > best.ev end
        return #cand_cards < #best_cards
    end

    local cand_eff = cand.ev * (1 - cp) * non_winning_tactical_mult(cand, cand_cards, hand_cards, jinfo, needed, hands_left)
    local best_eff = best.ev * (1 - bp) * non_winning_tactical_mult(best, best_cards, hand_cards, jinfo, needed, hands_left)

    if math.abs(cand_eff - best_eff) > 0.5 then return cand_eff > best_eff end
    if cand.min ~= best.min then return cand.min > best.min end
    if cand.dollars ~= best.dollars then return cand.dollars > best.dollars end

    local function held_sum(played)
        local set = {}
        for _, c in ipairs(played) do set[c] = true end
        local s = 0
        for _, c in ipairs(hand_cards) do
            if not set[c] then s = s + card_hold_value(c, jinfo) end
        end
        return s
    end
    local ch, bh = held_sum(cand_cards), held_sum(best_cards)
    if math.abs(ch - bh) > 0.5 then return ch > bh end
    return #cand_cards < #best_cards
end

-- Smart candidate poker hand generator (produces ~10-24 high-value candidates, or <= 6 in `ultra_fast` mode!)
-- When `allow_face_down` is true (Monte Carlo draws from G.deck / Shop benchmark samples from G.playing_cards),
-- all cards in `hand_cards` are treated as face-up. When false (live G.hand), never peeks at hidden cards,
-- and adds fair face-down play candidates when face-down cards are present (The Mark / The House / The Wheel / The Fish).
function Engine.generate_play_candidates(hand_cards, max_select, forced, jinfo, ultra_fast, allow_face_down)
    local candidates = {}
    local seen = {}
    local limit_cands = ultra_fast and 6 or 36

    local function add_cand(cards)
        if #candidates >= limit_cands then return end
        if #cards < 1 or #cards > max_select then return end
        if forced and #forced > 0 then
            local has = {}
            for _, c in ipairs(cards) do has[c] = true end
            local merged = {}
            for _, c in ipairs(cards) do merged[#merged + 1] = c end
            for _, fc in ipairs(forced) do
                if not has[fc] then
                    if #merged >= max_select then return end
                    merged[#merged + 1] = fc
                    has[fc] = true
                end
            end
            cards = merged
        end
        local ids = {}
        for i, c in ipairs(cards) do ids[i] = c.sort_id or i end
        table.sort(ids)
        local key = table.concat(ids, ",")
        if not seen[key] then
            seen[key] = true
            candidates[#candidates + 1] = cards
        end
    end

    local by_rank = {}
    local by_suit = { Spades = {}, Hearts = {}, Clubs = {}, Diamonds = {} }
    local stones = {}
    local visible = {}
    local face_downs = {}
    local has_glass = false

    for _, c in ipairs(hand_cards) do
        if allow_face_down or c.facing ~= "back" then
            visible[#visible + 1] = c
            local eff = c.ability and c.ability.effect
            if eff == "Glass Card" then has_glass = true end
            if eff == "Stone Card" then
                stones[#stones + 1] = c
            elseif c.base then
                local r = c.base.id
                by_rank[r] = by_rank[r] or {}
                table.insert(by_rank[r], c)
                if eff == "Wild Card" then
                    for _, s in ipairs(SUITS) do table.insert(by_suit[s], c) end
                elseif jinfo and jinfo.has_smeared then
                    if c.base.suit == "Hearts" or c.base.suit == "Diamonds" then
                        table.insert(by_suit["Hearts"], c)
                        table.insert(by_suit["Diamonds"], c)
                    else
                        table.insert(by_suit["Spades"], c)
                        table.insert(by_suit["Clubs"], c)
                    end
                elseif c.base.suit and by_suit[c.base.suit] then
                    table.insert(by_suit[c.base.suit], c)
                end
            end
        else
            face_downs[#face_downs + 1] = c
        end
    end

    -- The Mouth, once locked to a hand type, scores nothing else. The strongest-first search below can
    -- fill its quota with hands that are now worth zero (it never offers a plain Pair when a Full House
    -- is there), so put the simple ways to make the locked type in first.
    do
        local bl = G and G.GAME and G.GAME.blind
        local lock = bl and not bl.disabled and bl.name == "The Mouth" and bl.only_hand
        if lock then
            local groups = {}
            for r, cards in pairs(by_rank) do groups[#groups + 1] = { r = r, cards = cards } end
            table.sort(groups, function(a, b) return a.r > b.r end)
            local function with_at_least(n)
                local out = {}
                for _, g in ipairs(groups) do
                    if #g.cards >= n then out[#out + 1] = g end
                end
                return out
            end
            if lock == "High Card" then
                if groups[1] then add_cand({ groups[1].cards[1] }) end
            elseif lock == "Pair" then
                for i, g in ipairs(with_at_least(2)) do
                    if i > 2 then break end
                    add_cand({ g.cards[1], g.cards[2] })
                    if g.cards[3] then
                        add_cand({ g.cards[1], g.cards[3] })
                        add_cand({ g.cards[2], g.cards[3] })
                    end
                end
            elseif lock == "Two Pair" then
                local ps = with_at_least(2)
                if ps[2] then add_cand({ ps[1].cards[1], ps[1].cards[2], ps[2].cards[1], ps[2].cards[2] }) end
                if ps[3] then add_cand({ ps[1].cards[1], ps[1].cards[2], ps[3].cards[1], ps[3].cards[2] }) end
            elseif lock == "Three of a Kind" then
                local ts = with_at_least(3)
                if ts[1] then add_cand({ ts[1].cards[1], ts[1].cards[2], ts[1].cards[3] }) end
            elseif lock == "Four of a Kind" then
                local qs = with_at_least(4)
                if qs[1] then add_cand({ qs[1].cards[1], qs[1].cards[2], qs[1].cards[3], qs[1].cards[4] }) end
            elseif lock == "Full House" then
                local ts, ps = with_at_least(3), with_at_least(2)
                for _, tg in ipairs(ts) do
                    for _, pg in ipairs(ps) do
                        if pg ~= tg then
                            add_cand({ tg.cards[1], tg.cards[2], tg.cards[3], pg.cards[1], pg.cards[2] })
                            break
                        end
                    end
                    break
                end
            end
        end
    end

    local function card_play_strength(c, avoid_glass)
        local s = (c.base and c.base.nominal or 0)
        if c.debuff then s = s - 40 end
        local eff = c.ability and c.ability.effect
        if eff == "Glass Card" then s = s + (avoid_glass and -40 or 65)
        elseif eff == "Mult Card" then s = s + 18
        elseif eff == "Bonus Card" then s = s + 15
        elseif eff == "Lucky Card" then s = s + 12
        elseif eff == "Steel Card" then s = s - 22 -- keep Steel in hand!
        elseif eff == "Gold Card" then s = s - 10 end
        if c.seal == "Red" then s = s + 35
        elseif c.seal == "Blue" then s = s - 20 -- keep Blue Seal in hand!
        elseif c.seal == "Gold" then s = s + 12 end
        if c.edition then
            if c.edition.polychrome then s = s + 45
            elseif c.edition.holo then s = s + 22
            elseif c.edition.foil then s = s + 12 end
        end
        return s
    end

    local function sort_strength(list, avoid_glass)
        local copy = {}
        for i, c in ipairs(list) do copy[i] = c end
        table.sort(copy, function(a, b) return card_play_strength(a, avoid_glass) > card_play_strength(b, avoid_glass) end)
        return copy
    end

    local sorted_all = sort_strength(visible, false)
    local need_5_pad = (G.GAME and G.GAME.blind and not G.GAME.blind.disabled and G.GAME.blind.name == "The Psychic")
        or (jinfo and jinfo.has_splash) or (#stones > 0)
    local need_4_pad = (jinfo and jinfo.has_square)

    local function pad_to(cards, target_n)
        if #cards >= target_n or target_n > max_select then return nil end
        local used = {}
        local res = {}
        for i, c in ipairs(cards) do res[i] = c; used[c] = true end
        -- Pad with Stones first, then lowest hold-value cards (so we don't dump Steel/Blue Seal!)
        for _, st in ipairs(stones) do
            if not used[st] and #res < target_n then res[#res + 1] = st; used[st] = true end
        end
        local fillers = {}
        for _, c in ipairs(visible) do
            if not used[c] then fillers[#fillers + 1] = c end
        end
        table.sort(fillers, function(a, b)
            if jinfo and jinfo.has_splash then return card_play_strength(a, false) > card_play_strength(b, false) end
            return card_hold_value(a, jinfo) < card_hold_value(b, jinfo)
        end)
        for _, c in ipairs(fillers) do
            if #res < target_n then res[#res + 1] = c end
        end
        return #res == target_n and res or nil
    end

    -- 0. Flush Five & Baron/Mime High-Card Protection (never crowded out by candidate cap!)
    if max_select >= 5 then
        -- Explicit Flush Five candidate whenever any rank has >= 5 cards of the same suit (counting Wilds)
        for r = 14, 2, -1 do
            local rlist = by_rank[r]
            if rlist and #rlist >= 5 then
                local r_by_suit = { Spades = {}, Hearts = {}, Clubs = {}, Diamonds = {} }
                for _, c in ipairs(rlist) do
                    local eff = c.ability and c.ability.effect
                    if eff == "Wild Card" then
                        for _, s in ipairs(SUITS) do r_by_suit[s][#r_by_suit[s] + 1] = c end
                    elseif jinfo and jinfo.has_smeared then
                        if c.base.suit == "Hearts" or c.base.suit == "Diamonds" then
                            r_by_suit.Hearts[#r_by_suit.Hearts + 1] = c
                            r_by_suit.Diamonds[#r_by_suit.Diamonds + 1] = c
                        else
                            r_by_suit.Spades[#r_by_suit.Spades + 1] = c
                            r_by_suit.Clubs[#r_by_suit.Clubs + 1] = c
                        end
                    elseif c.base and c.base.suit and r_by_suit[c.base.suit] then
                        r_by_suit[c.base.suit][#r_by_suit[c.base.suit] + 1] = c
                    end
                end
                for _, s in ipairs(SUITS) do
                    if #r_by_suit[s] >= 5 then
                        local sc = sort_strength(r_by_suit[s], false)
                        add_cand({ sc[1], sc[2], sc[3], sc[4], sc[5] })
                    end
                end
            end
        end
    end

    -- When holding Baron/Mime/Steel cards, ALWAYS include a 1-card play of the LOWEST hold-value card
    -- so we never accidentally play our Red Seal Steel Kings and lose 1.5^6 held Mult!
    do
        local steel_in_hand = 0
        for _, c in ipairs(visible) do
            if c.ability and c.ability.effect == "Steel Card" then steel_in_hand = steel_in_hand + 1 end
        end
        if #visible >= 2 and ((jinfo and (jinfo.has_baron or jinfo.has_mime or jinfo.has_shoot_the_moon)) or steel_in_hand >= 2) then
            local lowest_hold = nil
            local lowest_v = 1e9
            for _, c in ipairs(visible) do
                local hv = card_hold_value(c, jinfo)
                if hv < lowest_v then lowest_v = hv; lowest_hold = c end
            end
            if lowest_hold then
                add_cand({ lowest_hold })
                if need_5_pad then local p = pad_to({ lowest_hold }, max_select); if p then add_cand(p) end end
            end
        end
    end

    -- 0c. Blackboard (3x if all held cards are Spades/Clubs) & Half Joker (+20 Mult on <=3 cards):
    -- Add dedicated triggering candidates BEFORE the ultra_fast 6-candidate cap so shop/outlook sims
    -- accurately see Blackboard 3x and Half Joker +20 Mult!
    if jinfo and jinfo.by_key["j_blackboard"] then
        local reds = {}
        for _, c in ipairs(visible) do
            local eff = c.ability and c.ability.effect
            local suit = c.base and c.base.suit
            local is_black = (eff ~= "Stone Card") and (eff == "Wild Card" or suit == "Spades" or suit == "Clubs")
            if not is_black then reds[#reds + 1] = c end
        end
        if #reds >= 1 and #reds <= max_select then
            add_cand(reds)
            if need_5_pad and #reds < max_select then
                local p = pad_to(reds, max_select)
                if p then add_cand(p) end
            end
        end
    end
    if jinfo and jinfo.by_key["j_half"] and not need_5_pad and max_select >= 1 then
        -- Best <=3 card hand (top Pair/Trips or High Card) for Half Joker +20 Mult
        local best_r_list = nil
        for r = 14, 2, -1 do
            local rl = by_rank[r]
            if rl and #rl >= 2 and (not best_r_list or #rl > #best_r_list) then best_r_list = rl end
        end
        if best_r_list then
            local sc = sort_strength(best_r_list, false)
            local take = {}
            for i = 1, math.min(3, max_select, #sc) do take[i] = sc[i] end
            add_cand(take)
        elseif #visible >= 1 then
            add_cand({ sort_strength(visible, false)[1] })
        end
    end

    -- 0b. Explicit Flush House & Straight Flush candidates (vital on 10-20 card Painted/Serpent/Cryptid hands!)
    if not ultra_fast and max_select >= 5 then
        local str_min_sf = (jinfo and jinfo.has_four_fingers) and 4 or 5
        for _, s in ipairs(SUITS) do
            local slist = by_suit[s]
            if #slist >= str_min_sf then
                local s_by_rank = {}
                for _, c in ipairs(slist) do
                    local r = c.base and c.base.id
                    if r then
                        s_by_rank[r] = s_by_rank[r] or {}
                        s_by_rank[r][#s_by_rank[r] + 1] = c
                    end
                end
                -- Flush House (3 + 2 of same suit!)
                if #slist >= 5 then
                    local s_groups = {}
                    for r = 14, 2, -1 do
                        if s_by_rank[r] and #s_by_rank[r] >= 2 then
                            s_groups[#s_groups + 1] = { r = r, cards = sort_strength(s_by_rank[r], false) }
                        end
                    end
                    table.sort(s_groups, function(a, b)
                        if #a.cards ~= #b.cards then return #a.cards > #b.cards end
                        return a.r > b.r
                    end)
                    if #s_groups >= 2 and #s_groups[1].cards >= 3 and #s_groups[2].cards >= 2 then
                        local g1, g2 = s_groups[1].cards, s_groups[2].cards
                        add_cand({ g1[1], g1[2], g1[3], g2[1], g2[2] })
                    end
                end
                -- Straight Flush (same suit consecutive ranks!)
                for _, w in ipairs(STRAIGHT_WINDOWS) do
                    local sf = {}
                    for _, r in ipairs(w) do
                        if s_by_rank[r] and #s_by_rank[r] > 0 then
                            sf[#sf + 1] = sort_strength(s_by_rank[r], false)[1]
                        end
                    end
                    if #sf >= str_min_sf and #sf <= max_select then
                        add_cand(sf)
                        break
                    end
                end
            end
        end
    end

    -- 1. Flushes (5-card, or 4-card with Four Fingers)
    local flush_min = (jinfo and jinfo.has_four_fingers) and 4 or 5
    for _, suit in ipairs(SUITS) do
        local sc = sort_strength(by_suit[suit], false)
        if #sc >= flush_min then
            local take = {}
            for i = 1, math.min(max_select, #sc) do take[i] = sc[i] end
            add_cand(take)
            if not ultra_fast and has_glass and #sc > flush_min then
                local sc_ng = sort_strength(by_suit[suit], true)
                local t_ng = {}
                for i = 1, math.min(max_select, #sc_ng) do t_ng[i] = sc_ng[i] end
                add_cand(t_ng)
            end
        end
    end

    -- 2. Rank groups: 5oaK, 4oaK, Full House, 3oaK, Two Pair, Pair
    local groups = {}
    for r, list in pairs(by_rank) do
        groups[#groups + 1] = { rank = r, cards = sort_strength(list, false) }
    end
    table.sort(groups, function(a, b)
        if #a.cards ~= #b.cards then return #a.cards > #b.cards end
        return a.rank > b.rank
    end)

    -- Full House & Two Pair
    if #groups >= 2 and #groups[1].cards >= 2 and #groups[2].cards >= 2 then
        local ga, gb = groups[1].cards, groups[2].cards
        local combo = {}
        for k = 1, math.min(3, #ga) do combo[#combo + 1] = ga[k] end
        for k = 1, math.min(max_select - #combo, #gb) do combo[#combo + 1] = gb[k] end
        add_cand(combo)
        if need_5_pad then local p = pad_to(combo, max_select); if p then add_cand(p) end end
    end

    -- Top rank groups (Quads / Trips / Pairs)
    local max_groups = ultra_fast and 2 or 3
    for idx = 1, math.min(#groups, max_groups) do
        local g = groups[idx]
        if #g.cards >= 2 then
            local n = math.min(#g.cards, max_select)
            local sub = {}
            for i = 1, n do sub[i] = g.cards[i] end
            add_cand(sub)
            if need_4_pad and n < 4 then local p = pad_to(sub, 4); if p then add_cand(p) end end
            if need_5_pad and n < max_select then local p = pad_to(sub, max_select); if p then add_cand(p) end end
        end
    end

    -- 3. Straights (5-card, 4-card with Four Fingers, and gapped Straights with Shortcut!)
    local str_min = (jinfo and jinfo.has_four_fingers) and 4 or 5
    local added_str = 0
    for _, w in ipairs(STRAIGHT_WINDOWS) do
        local found = {}
        for _, r in ipairs(w) do
            if by_rank[r] and #by_rank[r] > 0 then
                found[#found + 1] = sort_strength(by_rank[r], false)[1]
            end
        end
        if #found >= str_min and #found <= max_select then
            add_cand(found)
            added_str = added_str + 1
            if added_str >= (ultra_fast and 1 or 2) then break end
        end
    end

    if jinfo and jinfo.has_shortcut then
        -- Find highest gapped straight (adjacent ranks differ by 1 or 2, including Ace-low as 1)
        local ranks_present = {}
        for r, list in pairs(by_rank) do
            if #list > 0 then ranks_present[#ranks_present + 1] = r end
        end
        if by_rank[14] and #by_rank[14] > 0 then ranks_present[#ranks_present + 1] = 1 end
        table.sort(ranks_present, function(a, b) return a > b end)
        local seq = {}
        local best_seq = nil
        for _, r in ipairs(ranks_present) do
            if #seq == 0 or (seq[#seq] - r >= 1 and seq[#seq] - r <= 2) then
                seq[#seq + 1] = r
                if #seq >= str_min then
                    best_seq = {}
                    for i = 1, math.min(max_select, #seq) do best_seq[i] = seq[i] end
                    break
                end
            elseif seq[#seq] ~= r then
                seq = { r }
            end
        end
        if best_seq then
            local found = {}
            local used_ace = false
            for _, r in ipairs(best_seq) do
                local actual_r = (r == 1) and 14 or r
                if actual_r == 14 then
                    if not used_ace then
                        used_ace = true
                        found[#found + 1] = sort_strength(by_rank[14], false)[1]
                    end
                else
                    found[#found + 1] = sort_strength(by_rank[actual_r], false)[1]
                end
            end
            if #found >= str_min and #found <= max_select then
                add_cand(found)
            end
        end
    end

    -- 3b. Flower Pot (all 4 suits in scoring hand) & Seeing Double (Club + non-Club) variants
    if not ultra_fast and jinfo and (jinfo.has_flower_pot or jinfo.has_seeing_double) then
        -- Check 4-suit Straight / Two Pair / Full House / Quads
        if jinfo.has_flower_pot then
            -- Best 4-suit straight if available
            for _, w in ipairs(STRAIGHT_WINDOWS) do
                local has_all = true
                for _, r in ipairs(w) do if not by_rank[r] or #by_rank[r] == 0 then has_all = false; break end end
                if has_all then
                    local pick, seen_s = {}, {}
                    for _, r in ipairs(w) do
                        local chosen = by_rank[r][1]
                        for _, c in ipairs(by_rank[r]) do
                            local s = c.base and c.base.suit
                            if s and not seen_s[s] then chosen = c; break end
                        end
                        if chosen.base and chosen.base.suit then seen_s[chosen.base.suit] = true end
                        pick[#pick + 1] = chosen
                    end
                    add_cand(pick)
                    break
                end
            end
            -- Best 4-suit Two Pair / Full House (pick distinct suits across top 2 rank groups)
            if #groups >= 2 and #groups[1].cards >= 2 and #groups[2].cards >= 2 then
                local pick, seen_s = {}, {}
                local function pick_diverse(cards, want)
                    local taken = {}
                    for _, c in ipairs(cards) do
                        local s = c.base and c.base.suit
                        if #taken < want and s and not seen_s[s] then
                            seen_s[s] = true; taken[#taken + 1] = c
                        end
                    end
                    for _, c in ipairs(cards) do
                        if #taken < want then
                            local dup = false
                            for _, t in ipairs(taken) do if t == c then dup = true; break end end
                            if not dup then taken[#taken + 1] = c end
                        end
                    end
                    for _, t in ipairs(taken) do pick[#pick + 1] = t end
                end
                pick_diverse(groups[1].cards, math.min(3, #groups[1].cards))
                pick_diverse(groups[2].cards, math.min(max_select - #pick, #groups[2].cards))
                add_cand(pick)
            end
        end
        if jinfo.has_seeing_double and #groups >= 1 and #groups[1].cards >= 2 then
            -- Ensure top pair includes a Club + non-Club if possible
            local club_c, other_c = nil, nil
            for _, c in ipairs(groups[1].cards) do
                if c.base and c.base.suit == "Clubs" and not club_c then club_c = c
                elseif not other_c then other_c = c end
            end
            if club_c and other_c then add_cand({ club_c, other_c }) end
        end
    end

    -- 4. Best High Card (always include — crucial for High Card / Baron / Mime / Steel / DNA / 6th Sense / Obelisk!)
    if #sorted_all >= 1 then
        add_cand({ sorted_all[1] })
        if not ultra_fast and has_glass then
            local ng = sort_strength(visible, true)
            if ng[1] ~= sorted_all[1] then add_cand({ ng[1] }) end
        end
        if need_4_pad then local p = pad_to({ sorted_all[1] }, 4); if p then add_cand(p) end end
        if need_5_pad then local p = pad_to({ sorted_all[1] }, max_select); if p then add_cand(p) end end
    end

    -- 5. Ride the Bus safety candidates: full non-face High Card, Pair, Two Pair, 3oaK, Flush & Straight
    -- whenever Ride the Bus is owned (even at +0 Mult so it starts scaling instead of resetting every round!)
    if not ultra_fast and jinfo and jinfo.by_key["j_ride_the_bus"] then
        local non_faces = {}
        local nf_by_suit = { Spades = {}, Hearts = {}, Clubs = {}, Diamonds = {} }
        local nf_by_rank = {}
        for _, c in ipairs(sorted_all) do
            if not is_face_card(c, jinfo) then
                non_faces[#non_faces + 1] = c
                if c.base and c.base.id and not (c.ability and c.ability.effect == "Stone Card") then
                    nf_by_rank[c.base.id] = nf_by_rank[c.base.id] or c
                    if c.ability and c.ability.effect == "Wild Card" then
                        for _, s in ipairs(SUITS) do nf_by_suit[s][#nf_by_suit[s] + 1] = c end
                    elseif c.base.suit and nf_by_suit[c.base.suit] then
                        nf_by_suit[c.base.suit][#nf_by_suit[c.base.suit] + 1] = c
                    end
                end
            end
        end
        if #non_faces >= 1 then
            add_cand({ non_faces[1] })
            local nf_groups = {}
            for _, g in ipairs(groups) do
                if g.rank < 11 or g.rank == 14 then
                    nf_groups[#nf_groups + 1] = g
                end
            end
            if #nf_groups >= 1 and #nf_groups[1].cards >= 2 then
                local g1 = nf_groups[1].cards
                add_cand({ g1[1], g1[2] })
                if #g1 >= 3 then add_cand({ g1[1], g1[2], g1[3] }) end
                if #nf_groups >= 2 and #nf_groups[2].cards >= 2 then
                    local g2 = nf_groups[2].cards
                    add_cand({ g1[1], g1[2], g2[1], g2[2] })
                    if #g1 >= 3 and max_select >= 5 then
                        add_cand({ g1[1], g1[2], g1[3], g2[1], g2[2] })
                    end
                end
            end
            -- Non-face Flush (if 5 non-face cards share a suit, or 4 with Four Fingers)
            local freq = jinfo.has_four_fingers and 4 or 5
            if max_select >= freq then
                for _, s in ipairs(SUITS) do
                    if #nf_by_suit[s] >= freq then
                        local fl = {}
                        for i = 1, math.min(max_select, #nf_by_suit[s]) do fl[i] = nf_by_suit[s][i] end
                        add_cand(fl)
                        break
                    end
                end
            end
            -- Non-face Straight (10-high down to A-5-4-3-2)
            if max_select >= 5 then
                for _, w in ipairs(STRAIGHT_WINDOWS) do
                    local st = {}
                    for _, r in ipairs(w) do
                        if nf_by_rank[r] then st[#st + 1] = nf_by_rank[r] end
                    end
                    if #st == 5 then
                        add_cand(st)
                        break
                    end
                end
            end
        end
    end

    -- 6. Stone cards combo
    if not ultra_fast and #stones > 0 then
        local st = {}
        for i = 1, math.min(#stones, max_select) do st[i] = stones[i] end
        add_cand(st)
    end

    -- 7. Fair face-down play candidates (The Mark / The House / The Wheel / The Fish — ZERO peeking!)
    if not allow_face_down and #face_downs > 0 then
        if not ultra_fast then limit_cands = math.max(limit_cands, 34) end
        -- 7a. Play up to max_select face-down cards (e.g., 4 guaranteed Face Cards on The Mark, or 5 blind cards on The House!)
        if #face_downs >= 2 or #visible == 0 then
            local take = {}
            for i = 1, math.min(max_select, #face_downs) do take[i] = face_downs[i] end
            add_cand(take)
            if need_4_pad and #face_downs >= 4 and #take ~= 4 then
                add_cand({ face_downs[1], face_downs[2], face_downs[3], face_downs[4] })
            end
        end
        -- 7b. Face-down cards + strongest visible card(s) (padded to 4 for Square or up to max_select)
        if #visible >= 1 and #face_downs < max_select then
            local mix = {}
            for _, fd in ipairs(face_downs) do mix[#mix + 1] = fd end
            for _, vc in ipairs(sorted_all) do
                if #mix < max_select then mix[#mix + 1] = vc end
            end
            add_cand(mix)
            if need_4_pad and #mix > 4 then
                add_cand({ mix[1], mix[2], mix[3], mix[4] })
            end
        end
        -- 7c. Top visible pair/trips + remaining face-down cards (Full House / Two Pair chance!)
        if #groups >= 1 and #groups[1].cards >= 2 and #face_downs >= 1 then
            local mix = {}
            for _, vc in ipairs(groups[1].cards) do
                if #mix < max_select then mix[#mix + 1] = vc end
            end
            for _, fd in ipairs(face_downs) do
                if #mix < max_select then mix[#mix + 1] = fd end
            end
            add_cand(mix)
        end
        -- 7d. 1 face-down card + 4 visible same-suit cards (huge on The Mark for Checkered/Flush + Photochad!)
        local f_need = (jinfo and jinfo.has_four_fingers) and 3 or 4
        local extra_fd = Config.fd_extra_cands ~= false
        if extra_fd and max_select >= f_need + 1 and #face_downs >= 1 then
            for _, s in ipairs(SUITS) do
                if #by_suit[s] >= f_need then
                    local mix = { face_downs[1] }
                    for i = 1, f_need do mix[#mix + 1] = by_suit[s][i] end
                    add_cand(mix)
                    break
                end
            end
        end
        -- 7e. Single face-down card High Card (triggers Photochad / Smiley on The Mark even with 1 face-down!)
        if #face_downs >= 1 and (extra_fd or #visible == 0) then
            add_cand({ face_downs[1] })
        end
    end

    return candidates
end

-- Build 100% FAIR unseen card pools for face-down cards in G.hand (NEVER peeks at actual hidden card identity!)
-- Uses only public info: remaining unseen cards (G.deck + face-down hand), Boss Blind rule (The Mark = face cards),
-- and neighbor rank bounds if visible cards are sorted descending by rank (Balatro's default Rank sort).
local function build_fair_unseen_pools(hand_cards, jinfo)
    local unseen_all = {}
    local seen_obj = {}
    if G and G.deck and G.deck.cards then
        for _, c in ipairs(G.deck.cards) do
            if not seen_obj[c] then seen_obj[c] = true; unseen_all[#unseen_all + 1] = c end
        end
    end
    local face_downs = {}
    for _, c in ipairs(hand_cards or {}) do
        if c.facing == "back" then
            face_downs[#face_downs + 1] = c
            if not seen_obj[c] then seen_obj[c] = true; unseen_all[#unseen_all + 1] = c end
        end
    end

    local bname = (G and G.GAME and G.GAME.blind and not G.GAME.blind.disabled and G.GAME.blind.name) or ""
    local is_mark = (bname == "The Mark") and not (jinfo and jinfo.has_pareidolia)

    local unseen_faces = {}
    if is_mark then
        for _, c in ipairs(unseen_all) do
            if c.base and not (c.ability and c.ability.effect == "Stone Card")
                and (c.base.id == 11 or c.base.id == 12 or c.base.id == 13) then
                unseen_faces[#unseen_faces + 1] = c
            end
        end
    end

    -- Check if visible cards in hand_cards are sorted non-increasing by rank (Balatro's default Rank sort)
    local rank_sorted = true
    local prev_r = 99
    local vis_n = 0
    for _, c in ipairs(hand_cards or {}) do
        if c.facing ~= "back" and c.base and not (c.ability and c.ability.effect == "Stone Card") then
            vis_n = vis_n + 1
            if c.base.id > prev_r then rank_sorted = false; break end
            prev_r = c.base.id
        end
    end
    if vis_n < 2 then rank_sorted = false end

    local by_card = {}
    for idx, c in ipairs(hand_cards or {}) do
        if c.facing == "back" then
            local base_pool = (is_mark and #unseen_faces > 0) and unseen_faces or unseen_all
            if rank_sorted then
                local max_r, min_r = 14, 2
                for j = idx - 1, 1, -1 do
                    local lc = hand_cards[j]
                    if lc.facing ~= "back" and lc.base and not (lc.ability and lc.ability.effect == "Stone Card") then
                        max_r = lc.base.id; break
                    end
                end
                for j = idx + 1, #hand_cards do
                    local rc = hand_cards[j]
                    if rc.facing ~= "back" and rc.base and not (rc.ability and rc.ability.effect == "Stone Card") then
                        min_r = rc.base.id; break
                    end
                end
                local filtered = {}
                for _, uc in ipairs(base_pool) do
                    if uc.base and uc.base.id >= min_r and uc.base.id <= max_r then
                        filtered[#filtered + 1] = uc
                    end
                end
                by_card[c] = (#filtered >= #face_downs) and filtered or base_pool
            else
                by_card[c] = base_pool
            end
        end
    end

    return {
        unseen_all = unseen_all,
        unseen_faces = unseen_faces,
        by_card = by_card,
        is_mark = is_mark,
        blind_name = bname,
    }
end

-- Sample one fair random card assignment (without replacement) for a set of face-down cards
local function sample_fair_hidden_map(target_fds, pools, used_map)
    local assign = {}
    local used = used_map or {}
    for _, fd in ipairs(target_fds) do
        local plist = (pools and pools.by_card and pools.by_card[fd]) or (pools and pools.unseen_all) or {}
        local picked = nil
        local n = #plist
        if n > 0 then
            for _ = 1, 12 do
                local cand = plist[Engine.random(1, n)]
                if not used[cand] then picked = cand; break end
            end
            if not picked then
                for _, cand in ipairs(plist) do
                    if not used[cand] then picked = cand; break end
                end
            end
        end
        if not picked and pools and pools.unseen_all then
            for _, cand in ipairs(pools.unseen_all) do
                if not used[cand] then picked = cand; break end
            end
        end
        if picked then
            used[picked] = true
            assign[fd] = picked
        else
            assign[fd] = fd
        end
    end
    return assign, used
end

-- Fairly evaluate a play candidate that contains 1+ face-down cards via Monte Carlo over unseen pools (ZERO peeking!)
local function simulate_fair_play_with_hidden(cand_cards, hand_cards, jokers_order, pools, discards_left_override, neutral_blind, env_cache, card_cache)
    local all_fds = {}
    for _, c in ipairs(hand_cards) do
        if c.facing == "back" then all_fds[#all_fds + 1] = c end
    end

    local SAMPLES = FastSim and 16 or 8
    local sum_ev, sum_dollars = 0, 0
    local min_s, max_s = math.huge, 0
    local hand_counts = {}
    local best_hname, best_hcnt = "High Card", 0
    local ok_n = 0

    for _ = 1, SAMPLES do
        local assign = sample_fair_hidden_map(all_fds, pools)
        local sim_played, sim_hand = {}, {}
        for i, c in ipairs(cand_cards) do sim_played[i] = assign[c] or c end
        for i, c in ipairs(hand_cards) do sim_hand[i] = assign[c] or c end

        local r = FastSim
            and Engine.simulate_fast(sim_played, sim_hand, jokers_order, false, discards_left_override, neutral_blind, env_cache, card_cache)
            or Engine.simulate(sim_played, sim_hand, jokers_order, false, discards_left_override, neutral_blind)
        if r then
            ok_n = ok_n + 1
            sum_ev = sum_ev + r.ev
            sum_dollars = sum_dollars + (r.dollars or 0)
            if r.min < min_s then min_s = r.min end
            if r.max > max_s then max_s = r.max end
            local hn = r.hand_name or "High Card"
            hand_counts[hn] = (hand_counts[hn] or 0) + 1
            if hand_counts[hn] > best_hcnt then best_hcnt = hand_counts[hn]; best_hname = hn end
        end
    end

    if ok_n == 0 then return nil end
    local avg_ev = sum_ev / ok_n
    return {
        min = min_s,
        exact = avg_ev,
        max = max_s,
        ev = avg_ev,
        dollars = sum_dollars / ok_n,
        hand_name = "~" .. best_hname,
        has_face_down = true,
        scoring_count = #cand_cards,
        glass_scored = 0,
        face_scored = pools.is_mark and #cand_cards or 0,
        enhanced_scored = 0,
        twos_scored = 0,
    }
end

-- Generate exhaustive 1..max_select subsets of visible cards (only used when #visible <= 8 with FastSim!)
local function generate_exhaustive_subsets(visible, max_select, forced)
    local n = #visible
    local forced_set = {}
    local base = {}
    for _, fc in ipairs(forced or {}) do
        if fc.facing ~= "back" then
            forced_set[fc] = true
            base[#base + 1] = fc
        end
    end
    local optional = {}
    for i = 1, n do
        if not forced_set[visible[i]] then optional[#optional + 1] = visible[i] end
    end
    local opt_n = #optional
    local max_extra = max_select - #base
    local out = {}
    if #base >= 1 and #base <= max_select then
        local bcopy = {}
        for i = 1, #base do bcopy[i] = base[i] end
        out[#out + 1] = bcopy
    end
    if max_extra < 1 or opt_n == 0 then return out end

    local cur = {}
    for i = 1, #base do cur[i] = base[i] end
    local base_n = #base

    local function rec(start_i, depth)
        for i = start_i, opt_n do
            cur[base_n + depth] = optional[i]
            local snap = {}
            for k = 1, base_n + depth do snap[k] = cur[k] end
            out[#out + 1] = snap
            if depth < max_extra then
                rec(i + 1, depth + 1)
            end
        end
        cur[base_n + depth] = nil
    end
    rec(1, 1)
    return out
end

-- Find the best playable hand (Hybrid: FastSim exhaustive search + DV.SIM Top-3 finalist verification!)
function Engine.find_best_play(hand_cards, jokers_order, ultra_fast, jinfo, needed, hands_left, discards_left_override, neutral_blind, allow_face_down, env_cache, card_cache)
    if not hand_cards or #hand_cards == 0 then return nil end

    jinfo = jinfo or Engine.get_joker_info(jokers_order)
    needed = needed or 0
    hands_left = hands_left or 1

    local max_select = (G.hand and G.hand.config and G.hand.config.highlighted_limit) or 5
    max_select = math.min(max_select, #hand_cards)

    local forced = {}
    local face_down_count = 0
    local visible_only_hand = {}
    for _, c in ipairs(hand_cards) do
        if c.ability and c.ability.forced_selection then
            forced[#forced + 1] = c
        end
        if not allow_face_down and c.facing == "back" then
            face_down_count = face_down_count + 1
        else
            visible_only_hand[#visible_only_hand + 1] = c
        end
    end

    local use_fast = (FastSim ~= nil)
    local env = use_fast and (env_cache or FastSim.make_env(jokers_order or (G.jokers and G.jokers.cards) or {}, discards_left_override, neutral_blind)) or nil
    local ccache = card_cache or {}

    local candidates
    if use_fast and not ultra_fast and not allow_face_down and #visible_only_hand <= 9 and #visible_only_hand >= 1 then
        -- Exhaustive search across every visible subset (218 for 8 cards, 381 for 9) + face-down candidates
        candidates = generate_exhaustive_subsets(visible_only_hand, max_select, forced)
        if face_down_count > 0 then
            local smart_fd = Engine.generate_play_candidates(hand_cards, max_select, forced, jinfo, false, false)
            for _, sc in ipairs(smart_fd) do
                for _, c in ipairs(sc) do
                    if c.facing == "back" then candidates[#candidates + 1] = sc; break end
                end
            end
        end
    else
        candidates = Engine.generate_play_candidates(hand_cards, max_select, forced, jinfo, ultra_fast, allow_face_down)
    end

    local pools = (not allow_face_down and face_down_count > 0) and build_fair_unseen_pools(hand_cards, jinfo) or nil
    local best_res, best_cards = nil, nil
    -- Keep top 3 finalists for exact DV.SIM verification when not ultra_fast!
    local need_dv = DV and DV.SIM and DV.SIM.run
        and (Config.prefer_dv == true or not (FastSim and FastSim.covers(jokers_order or (G.jokers and G.jokers.cards))))
    local finalists = (not ultra_fast and use_fast and need_dv) and {} or nil

    local function push_finalist(res, cards)
        if not finalists then return end
        local inserted = false
        for i = 1, #finalists do
            if is_better_play(res, finalists[i].res, cards, finalists[i].cards, hand_cards, jinfo, needed, hands_left) then
                table.insert(finalists, i, { res = res, cards = cards })
                inserted = true
                break
            end
        end
        if not inserted and #finalists < 3 then
            finalists[#finalists + 1] = { res = res, cards = cards }
        elseif #finalists > 3 then
            finalists[4] = nil
        end
    end

    for _, cand_cards in ipairs(candidates) do
        local res
        if pools then
            local cand_has_fd = false
            for _, c in ipairs(cand_cards) do
                if c.facing == "back" then cand_has_fd = true; break end
            end
            if cand_has_fd then
                res = simulate_fair_play_with_hidden(cand_cards, hand_cards, jokers_order, pools, discards_left_override, neutral_blind, env, ccache)
            else
                res = use_fast
                    and Engine.simulate_fast(cand_cards, visible_only_hand, jokers_order, false, discards_left_override, neutral_blind, env, ccache, face_down_count)
                    or Engine.simulate(cand_cards, visible_only_hand, jokers_order, false, discards_left_override, neutral_blind)
            end
        else
            res = use_fast
                and Engine.simulate_fast(cand_cards, hand_cards, jokers_order, false, discards_left_override, neutral_blind, env, ccache)
                or Engine.simulate(cand_cards, hand_cards, jokers_order, false, discards_left_override, neutral_blind)
        end
        if res then
            if finalists then push_finalist(res, cand_cards) end
            if is_better_play(res, best_res, cand_cards, best_cards, hand_cards, jinfo, needed, hands_left) then
                best_res = res
                best_cards = cand_cards
            end
        end
    end

    -- Verify top 3 finalists with exact DV.SIM.run() so modded/obscure Jokers are 100% exact!
    if finalists and #finalists > 0 then
        local v_best_res, v_best_cards = nil, nil
        for _, fin in ipairs(finalists) do
            local r
            if fin.res.has_face_down then
                r = fin.res
            else
                local h_ref = pools and visible_only_hand or hand_cards
                r = Engine.simulate(fin.cards, h_ref, jokers_order, false, discards_left_override, neutral_blind)
            end
            if r and is_better_play(r, v_best_res, fin.cards, v_best_cards, hand_cards, jinfo, needed, hands_left) then
                v_best_res = r
                v_best_cards = fin.cards
            end
        end
        if v_best_res then
            best_res = v_best_res
            best_cards = v_best_cards
        end
    end

    if not best_res then return nil end

    table.sort(best_cards, function(a, b)
        return ((a.T and a.T.x) or 0) < ((b.T and b.T.x) or 0)
    end)

    best_res.cards = best_cards
    best_res.face_down_count = face_down_count
    if needed > 0 and best_res.min >= needed then
        local _, tags = winning_conservation_score(best_res, best_cards, hand_cards, jinfo)
        best_res.conservation_tags = tags
    end
    local _, warn = scaling_reset_penalty(best_res, jinfo, needed, hands_left)
    best_res.scaling_warn = warn
    return best_res
end

-- Fast O(N) Card-Order Optimizer (<= 8 DV.SIM calls instead of 120!)
-- Tests: (1) each card moved to slot 1 (Hanging Chad / Photograph), (2) +Mult left of xMult (Glass/Polychrome)
function Engine.optimize_card_order(played_cards, hand_cards, jokers_order, jinfo)
    if not played_cards or #played_cards < 2 or #played_cards > 5 then return nil end

    local has_mod = (jinfo and jinfo.has_order_sensitive) or false
    if not has_mod then
        for _, c in ipairs(played_cards) do
            local eff = c.ability and c.ability.effect
            if eff == "Glass Card" or eff == "Mult Card" or eff == "Lucky Card" or c.seal == "Red"
                or (c.edition and (c.edition.polychrome or c.edition.holo)) then
                has_mod = true
                break
            end
        end
    end
    if not has_mod then return nil end

    local base_res = Engine.simulate(played_cards, hand_cards, jokers_order, true)
    if not base_res then return nil end

    local best_order = {}
    for i, c in ipairs(played_cards) do best_order[i] = c end
    local best_res = base_res

    local function ev_better(a, b)
        if not a then return false end
        if not b then return true end
        local eps = math.max(0.5, math.abs(b.ev) * 1e-12)
        if a.ev > b.ev + eps then return true end
        if math.abs(a.ev - b.ev) <= eps then
            local meps = math.max(0.5, math.abs(b.min) * 1e-12)
            return a.min > b.min + meps
        end
        return false
    end

    local function test_order(cand)
        local r = Engine.simulate(cand, hand_cards, jokers_order, true)
        if ev_better(r, best_res) then
            best_res = r
            best_order = cand
        end
    end

    -- 1. Canonical +Mult/Chips left of xMult (Glass/Polychrome/Triboulet/Idol/Bloodstone)
    local has_trib = jinfo and jinfo.by_key and jinfo.by_key["j_triboulet"] ~= nil
    local has_blood = jinfo and jinfo.by_key and jinfo.by_key["j_bloodstone"] ~= nil
    local idol_card = (jinfo and jinfo.by_key and jinfo.by_key["j_idol"]) and G and G.GAME and G.GAME.current_round and G.GAME.current_round.idol_card or nil
    local function mult_phase(c)
        local eff = c.ability and c.ability.effect
        local r_id = c.base and c.base.id
        local suit = c.base and c.base.suit
        local is_x = (eff == "Glass Card") or (c.edition and c.edition.polychrome)
            or (has_trib and (r_id == 12 or r_id == 13))
            or (has_blood and (suit == "Hearts" or eff == "Wild Card"))
            or (idol_card and r_id == idol_card.id and (suit == idol_card.suit or eff == "Wild Card"))
        local is_plus = (eff == "Mult Card") or (eff == "Lucky Card") or (c.edition and c.edition.holo)
        if is_plus and not is_x then return 1 end
        if not is_x then return 2 end
        return 3
    end
    local canonical = {}
    for i, c in ipairs(played_cards) do canonical[i] = c end
    table.sort(canonical, function(a, b) return mult_phase(a) < mult_phase(b) end)
    test_order(canonical)

    -- 2. Try putting each card in position 1 (maximizes Hanging Chad / Photograph!), keeping canonical order for the rest
    for idx = 1, #canonical do
        local cand = { canonical[idx] }
        for j = 1, #canonical do
            if j ~= idx then cand[#cand + 1] = canonical[j] end
        end
        test_order(cand)
    end

    if ev_better(best_res, base_res) then
        return {
            order = best_order,
            score = best_res,
            base_score = base_res,
            gain = best_res.ev - base_res.ev,
        }
    end
    return nil
end

-- Exact Multi-Copy & Large-Board Joker-Order Optimizer:
-- Handles 6-15+ Jokers & multiple Blueprints/Brainstorms with AM-GM optimal trigger/retrigger splits
-- (e.g. Baron+Mime, Triboulet+Sock/Dusk, Idol+Sock/Hack, Photo+Chad) using FastSim search + exact DV.SIM verify!
function Engine.optimize_jokers(best_cards, hand_cards, current_jokers, neutral_blind)
    if not current_jokers or #current_jokers <= 1 or not best_cards or #best_cards == 0 then
        return nil
    end
    -- Amber Acorn: never peek/sort face-down Jokers!
    for _, j in ipairs(current_jokers) do
        if j.facing == "back" then return nil end
    end

    local base_res = Engine.simulate(best_cards, hand_cards, current_jokers, false, nil, neutral_blind)
    if not base_res then return nil end

    local best_order = {}
    for i, j in ipairs(current_jokers) do best_order[i] = j end
    local best_res = base_res
    local n = #current_jokers

    local function ev_better(a, b)
        if not a then return false end
        if not b then return true end
        local eps = math.max(0.5, math.abs(b.ev) * 1e-12)
        if a.ev > b.ev + eps then return true end
        if math.abs(a.ev - b.ev) <= eps then
            local meps = math.max(0.5, math.abs(b.min) * 1e-12)
            return a.min > b.min + meps
        end
        return false
    end

    local function test_order(cand)
        local r = Engine.simulate(best_cards, hand_cards, cand, false, nil, neutral_blind)
        if ev_better(r, best_res) then
            best_res = r
            best_order = cand
            return true
        end
        return false
    end

    -- 1. Canonical sort: +Chips/card-triggers -> +Mult -> xMult / Polychrome
    local TRIGGER_OR_RETRIG = {
        j_baron = true, j_mime = true, j_triboulet = true, j_idol = true, j_photograph = true,
        j_hanging_chad = true, j_sock_and_buskin = true, j_hack = true, j_dusk = true, j_selzer = true,
        j_bloodstone = true, j_ancient = true, j_shoot_the_moon = true,
    }
    local function joker_phase(j)
        local key = j.config and j.config.center and j.config.center.key or ""
        if key == "j_blueprint" or key == "j_brainstorm" then return 2.5 end
        local is_poly = j.edition and j.edition.polychrome
        if TRIGGER_OR_RETRIG[key] and not is_poly then return 1.5 end
        local ab = j.ability or {}
        local xm = tonumber(ab.x_mult) or 1
        local is_xmult = is_poly or xm > 1 or (type(ab.extra) == "table" and (tonumber(ab.extra.Xmult) or tonumber(ab.extra.x_mult) or 1) > 1)
            or key == "j_cavendish" or key == "j_card_sharp" or key == "j_drivers_license" or key == "j_blackboard"
            or key == "j_acrobat" or key == "j_duo" or key == "j_trio" or key == "j_family" or key == "j_order" or key == "j_tribe"
            or key == "j_stencil" or key == "j_hologram" or key == "j_constellation" or key == "j_vampire" or key == "j_obelisk"
            or key == "j_campfire" or key == "j_throwback" or key == "j_glass" or key == "j_lucky_cat" or key == "j_yorick" or key == "j_caino"
        if is_xmult then return 3 end
        local is_plus_mult = (j.edition and j.edition.holo) or (tonumber(ab.mult) or 0) > 0
            or (type(ab.extra) == "table" and (tonumber(ab.extra.mult) or 0) > 0)
            or key == "j_joker" or key == "j_abstract" or key == "j_mystic_summit" or key == "j_misprint"
            or key == "j_supernova" or key == "j_fortune_teller" or key == "j_swashbuckler" or key == "j_bootstraps"
            or key == "j_erosion" or key == "j_green_joker" or key == "j_ride_the_bus" or key == "j_trousers"
            or key == "j_red_card" or key == "j_flash" or key == "j_half" or key == "j_popcorn" or key == "j_gros_michel"
        if is_plus_mult then return 2 end
        return 1
    end

    local canonical = {}
    for i, j in ipairs(current_jokers) do canonical[i] = j end
    table.sort(canonical, function(a, b) return joker_phase(a) < joker_phase(b) end)
    test_order(canonical)

    -- 2. Exact Multi-Copy Assignment Solver for 1..N Blueprints + 1..M Brainstorms!
    local bps, bss, non_copies = {}, {}, {}
    for _, j in ipairs(canonical) do
        local k = j.config and j.config.center and j.config.center.key or ""
        if not j.debuff and k == "j_blueprint" then
            bps[#bps + 1] = j
        elseif not j.debuff and k == "j_brainstorm" then
            bss[#bss + 1] = j
        else
            non_copies[#non_copies + 1] = j
        end
    end

    if (#bps > 0 or #bss > 0) and #non_copies > 0 then
        -- Prioritize distinct non-copy targets (triggers, retriggers, xMult, scaled +Mult/Chips first)
        local function target_prio(j)
            if j.debuff then return -100 end
            local k = j.config and j.config.center and j.config.center.key or ""
            local p = TRIGGER_OR_RETRIG[k] and 100 or 0
            local ph = joker_phase(j)
            if ph >= 3 then p = p + 75
            elseif ph >= 2 then p = p + 40
            else p = p + 15 end
            local ab = j.ability or {}
            p = p + math.min(50, ((tonumber(ab.x_mult) or 1) - 1) * 10)
            p = p + math.min(25, (tonumber(ab.mult) or 0) * 0.5)
            return p
        end
        local cand_targets = {}
        local seen_sig = {}
        local sorted_nc = {}
        for i, j in ipairs(non_copies) do sorted_nc[i] = j end
        table.sort(sorted_nc, function(a, b)
            local pa, pb = target_prio(a), target_prio(b)
            if pa ~= pb then return pa > pb end
            return (a.sort_id or 0) < (b.sort_id or 0)
        end)
        for _, j in ipairs(sorted_nc) do
            if not j.debuff then
                local k = j.config and j.config.center and j.config.center.key or ""
                local ab = j.ability or {}
                local sig = k .. "|" .. tostring(ab.x_mult or "") .. "|" .. tostring(ab.mult or "") .. "|" .. tostring(ab.caino_xmult or "")
                if not seen_sig[sig] then
                    seen_sig[sig] = true
                    cand_targets[#cand_targets + 1] = j
                end
            end
        end
        if #cand_targets == 0 then cand_targets[1] = non_copies[1] end

        -- Build a valid left-to-right Joker ordering realizing a copy assignment:
        -- `bp_assign[i]` = target Joker in `non_copies` that `bps[i]` copies;
        -- `bs_target` = target Joker in `non_copies` placed at slot 1 (copied by ALL `bss`!).
        local function build_copy_layout(bp_assign, bs_target)
            local bp_buckets = {}
            for i = 1, #bps do
                local t = bp_assign[i]
                bp_buckets[t] = bp_buckets[t] or {}
                bp_buckets[t][#bp_buckets[t] + 1] = bps[i]
            end
            local order = {}
            local placed_bs = false
            local function emit_target(t)
                if bp_buckets[t] then
                    for _, bp in ipairs(bp_buckets[t]) do order[#order + 1] = bp end
                    bp_buckets[t] = nil
                end
                order[#order + 1] = t
            end
            -- Slot 1: bs_target (and any Blueprints copying it sit right before it, so slot 1 is BP->bs_target
            -- OR bs_target itself — in BOTH cases Brainstorm copies bs_target!)
            if bs_target and #bss > 0 then
                emit_target(bs_target)
            end
            -- Remaining non_copies in canonical phase order (+Chips/triggers -> +Mult -> xMult)
            -- Insert Brainstorms right after +Mult (before xMult) so copied xMult multiplies all +Mult!
            for _, nc in ipairs(non_copies) do
                if nc ~= bs_target or #bss == 0 then
                    if #bss > 0 and not placed_bs and joker_phase(nc) >= 3 then
                        for _, bs in ipairs(bss) do order[#order + 1] = bs end
                        placed_bs = true
                    end
                    emit_target(nc)
                end
            end
            if #bss > 0 and not placed_bs then
                for _, bs in ipairs(bss) do order[#order + 1] = bs end
            end
            return order
        end

        local card_cache = {}
        local fast_top = {}
        local function eval_layout_fast(ord)
            local r = Engine.fast_sim
                and Engine.simulate_fast(best_cards, hand_cards, ord, false, nil, neutral_blind, nil, card_cache)
                or Engine.simulate(best_cards, hand_cards, ord, false, nil, neutral_blind)
            if not r then return end
            -- Keep top 4 distinct layouts for exact DV.SIM verification
            if #fast_top < 4 or ev_better(r, fast_top[#fast_top].res) then
                fast_top[#fast_top + 1] = { ord = ord, res = r }
                table.sort(fast_top, function(a, b) return ev_better(a.res, b.res) end)
                if #fast_top > 4 then fast_top[5] = nil end
            end
        end

        local n_bp = #bps
        local n_bs = #bss
        -- Cap target list so exact enumeration stays <= 84 layouts (< 0.6ms in FastSim!)
        local max_t = (n_bp <= 1 and 7) or (n_bp == 2 and (n_bs > 0 and 5 or 7)) or (n_bp == 3 and (n_bs > 0 and 4 or 6)) or 4
        local targets = {}
        for i = 1, math.min(max_t, #cand_targets) do targets[i] = cand_targets[i] end

        if n_bp <= 3 then
            -- Exact enumeration over all unordered Blueprint assignments x Brainstorm target!
            local bs_choices = (n_bs > 0) and targets or { false }
            local assign = {}
            local function rec_bp(idx, start_ti)
                if idx > n_bp then
                    for _, bst in ipairs(bs_choices) do
                        eval_layout_fast(build_copy_layout(assign, bst or nil))
                    end
                    return
                end
                for ti = start_ti, #targets do
                    assign[idx] = targets[ti]
                    rec_bp(idx + 1, ti)
                end
            end
            rec_bp(1, 1)
        else
            -- 4+ Blueprints: greedy coordinate ascent over all Blueprints + Brainstorm (2 full passes)
            local assign = {}
            for i = 1, n_bp do assign[i] = targets[1] end
            local bst = (n_bs > 0) and targets[1] or nil
            local cur_ord = build_copy_layout(assign, bst)
            eval_layout_fast(cur_ord)
            for _ = 1, 2 do
                for i = 1, n_bp do
                    local best_t, best_r = assign[i], nil
                    for _, t in ipairs(targets) do
                        assign[i] = t
                        local ord = build_copy_layout(assign, bst)
                        local r = Engine.fast_sim
                            and Engine.simulate_fast(best_cards, hand_cards, ord, false, nil, neutral_blind, nil, card_cache)
                            or Engine.simulate(best_cards, hand_cards, ord, false, nil, neutral_blind)
                        if ev_better(r, best_r) then best_r = r; best_t = t end
                    end
                    assign[i] = best_t
                    eval_layout_fast(build_copy_layout(assign, bst))
                end
                if n_bs > 0 then
                    local best_t, best_r = bst, nil
                    for _, t in ipairs(targets) do
                        local ord = build_copy_layout(assign, t)
                        local r = Engine.fast_sim
                            and Engine.simulate_fast(best_cards, hand_cards, ord, false, nil, neutral_blind, nil, card_cache)
                            or Engine.simulate(best_cards, hand_cards, ord, false, nil, neutral_blind)
                        if ev_better(r, best_r) then best_r = r; best_t = t end
                    end
                    bst = best_t
                    eval_layout_fast(build_copy_layout(assign, bst))
                end
            end
        end

        for _, entry in ipairs(fast_top) do
            test_order(entry.ord)
        end
    end

    -- 3. One quick adjacent-swap pass catches any remaining synergy order (e.g. Polychrome +Mult, Baseball)
    for i = 1, n - 1 do
        local cand = {}
        for k, j in ipairs(best_order) do cand[k] = j end
        cand[i], cand[i + 1] = cand[i + 1], cand[i]
        test_order(cand)
    end

    if ev_better(best_res, base_res) then
        return {
            order = best_order,
            score = best_res,
            base_score = base_res,
            gain = best_res.ev - base_res.ev,
        }
    end
    return nil
end

-- Generate top 9 focused discard candidates
local function generate_discard_candidates(hand_cards, max_discard, jinfo, for_discard)
    local candidates = {}
    local seen = {}

    local function add_discard_list(disc_list, label, extra_bonus)
        if #candidates >= 9 then return end
        local disc_set = {}
        local discards, keeps = {}, {}
        for _, c in ipairs(disc_list) do disc_set[c] = true end
        -- Cerulean Bell: any forced_selection card MUST be included in discards too!
        for _, c in ipairs(hand_cards) do
            if c.ability and c.ability.forced_selection then disc_set[c] = true end
        end
        for _, c in ipairs(hand_cards) do
            if disc_set[c] then discards[#discards + 1] = c else keeps[#keeps + 1] = c end
        end
        if #discards == 0 then return end
        if #discards > max_discard then
            table.sort(discards, function(a, b)
                local fa = (a.ability and a.ability.forced_selection) and 1 or 0
                local fb = (b.ability and b.ability.forced_selection) and 1 or 0
                if fa ~= fb then return fa > fb end
                return card_hold_value(a, jinfo) < card_hold_value(b, jinfo)
            end)
            while #discards > max_discard do
                keeps[#keeps + 1] = table.remove(discards)
            end
        end
        local ids = {}
        for i, c in ipairs(discards) do ids[i] = c.sort_id or i end
        table.sort(ids)
        local key = table.concat(ids, ",")
        if not seen[key] then
            seen[key] = true
            candidates[#candidates + 1] = { discards = discards, keeps = keeps, label = label, extra_bonus = extra_bonus or 0 }
        end
    end

    local function add_keep_set(keep_map, label, extra_bonus)
        local disc = {}
        for _, c in ipairs(hand_cards) do
            if not keep_map[c] then disc[#disc + 1] = c end
        end
        add_discard_list(disc, label, extra_bonus)
    end

    local bname = (G and G.GAME and G.GAME.blind and not G.GAME.blind.disabled and G.GAME.blind.name) or ""
    -- On The Serpent, discarding 1 card ALWAYS draws 3 (+2 net hand size!): add this candidate FIRST
    -- so Flush/Pair/Straight candidates cannot crowd it out of the 5-candidate cap.
    local sorted_val = {}
    for i, c in ipairs(hand_cards) do sorted_val[i] = c end
    table.sort(sorted_val, function(a, b)
        local va, vb = card_hold_value(a, jinfo), card_hold_value(b, jinfo)
        if va ~= vb then return va > vb end
        return (a.sort_id or 0) < (b.sort_id or 0)
    end)
    if bname == "The Serpent" and #sorted_val >= 2 then
        local serp_bonus = (jinfo and (jinfo.has_baron or jinfo.has_mime)) and 0.42 or 0.24
        add_discard_list({ sorted_val[#sorted_val] }, "Serpent +2 hand (disc 1)", serp_bonus)
        if #sorted_val >= 3 and max_discard >= 2 then
            add_discard_list({ sorted_val[#sorted_val], sorted_val[#sorted_val - 1] }, "Serpent +1 hand (disc 2)", 0.14)
        end
    end

    -- 0. Baron / Mime / Steel dig & Flush Five dig (never crowded out!)
    if jinfo and (jinfo.has_baron or jinfo.has_mime or jinfo.has_shoot_the_moon) then
        local keep_bm = {}
        local kept_n = 0
        for _, c in ipairs(hand_cards) do
            if c.facing ~= "back" then
                local r = c.base and c.base.id or 0
                local eff = c.ability and c.ability.effect
                local is_target = (jinfo.has_baron and r == 13)
                    or (jinfo.has_shoot_the_moon and r == 12)
                    or (eff == "Steel Card") or (c.seal == "Blue")
                if is_target then keep_bm[c] = true; kept_n = kept_n + 1 end
            end
        end
        if kept_n >= 1 and kept_n < #hand_cards then
            add_keep_set(keep_bm, jinfo.has_baron and "Keep Kings/Steel, dig" or "Keep Steel/held, dig")
        end
    end
    -- 0b. Triboulet / Sock & Buskin / Glass Face dig: keep Kings/Queens/Red-Seal Glass Faces for 4-5 card mega-hands!
    if jinfo and (jinfo.by_key["j_triboulet"] or jinfo.by_key["j_sock_and_buskin"] or jinfo.by_key["j_idol"]) then
        local keep_tr = {}
        local kept_t = 0
        local is_trib = jinfo.by_key["j_triboulet"] ~= nil
        for _, c in ipairs(hand_cards) do
            if c.facing ~= "back" and not c.debuff then
                local r = c.base and c.base.id or 0
                local eff = c.ability and c.ability.effect
                local is_t = (is_trib and (r == 13 or r == 12))
                    or (not is_trib and (r == 11 or r == 12 or r == 13) and (eff == "Glass Card" or c.seal == "Red" or (c.edition and c.edition.polychrome)))
                if is_t then keep_tr[c] = true; kept_t = kept_t + 1 end
            end
        end
        if kept_t >= 1 and kept_t < #hand_cards then
            add_keep_set(keep_tr, is_trib and "Keep Kings/Queens (Triboulet!)" or "Keep Glass/Red Faces, dig")
        end
    end
    do
        -- Flush Five / Idol dig: if >= 3 cards share BOTH rank and suit, offer keeping them to hit Flush Five!
        local by_rs = {}
        local best_rs, best_rs_n = nil, 2
        for _, c in ipairs(hand_cards) do
            if c.facing ~= "back" and c.base and not (c.ability and c.ability.effect == "Stone Card") then
                local rk = tostring(c.base.id) .. ":" .. tostring(c.base.suit)
                by_rs[rk] = by_rs[rk] or {}
                by_rs[rk][#by_rs[rk] + 1] = c
                if #by_rs[rk] > best_rs_n and #by_rs[rk] < 5 then
                    best_rs = by_rs[rk]; best_rs_n = #by_rs[rk]
                end
            end
        end
        if best_rs then
            local keep_ff = {}
            for _, c in ipairs(best_rs) do keep_ff[c] = true end
            add_keep_set(keep_ff, "Flush Five dig (" .. best_rs_n .. "/5)")
        end
    end

    local by_suit = { Spades = {}, Hearts = {}, Clubs = {}, Diamonds = {} }
    local by_rank = {}
    for _, c in ipairs(hand_cards) do
        if c.facing ~= "back" and c.base and not (c.ability and c.ability.effect == "Stone Card") then
            local r = c.base.id
            by_rank[r] = by_rank[r] or {}
            table.insert(by_rank[r], c)
            if c.ability and c.ability.effect == "Wild Card" then
                for _, s in ipairs(SUITS) do table.insert(by_suit[s], c) end
            elseif c.base.suit and by_suit[c.base.suit] then
                table.insert(by_suit[c.base.suit], c)
            end
        end
    end

    -- Build-aware ordering of Flush / Pair-FH / Straight draws so `build_outlook` (cands=1) simulates
    -- the exact draw this build actually chases (zero extra CPU cost!)
    local function add_flush_draw()
        local best_suit, best_suit_n = nil, 2
        for _, suit in ipairs(SUITS) do
            if #by_suit[suit] > best_suit_n and #by_suit[suit] < 5 then
                best_suit = suit; best_suit_n = #by_suit[suit]
            end
        end
        if best_suit then
            local keep = {}
            for _, c in ipairs(by_suit[best_suit]) do keep[c] = true end
            add_keep_set(keep, best_suit .. " flush draw")
        end
    end

    local groups = {}
    for r = 14, 2, -1 do
        local list = by_rank[r]
        if list and #list >= 2 then groups[#groups + 1] = { rank = r, cards = list } end
    end
    table.sort(groups, function(a, b)
        if #a.cards ~= #b.cards then return #a.cards > #b.cards end
        return a.rank > b.rank
    end)
    local function add_pair_draws()
        if #groups >= 2 then
            local keep2 = {}
            for _, c in ipairs(groups[1].cards) do keep2[c] = true end
            for _, c in ipairs(groups[2].cards) do keep2[c] = true end
            add_keep_set(keep2, "Full House draw")
            local keep1 = {}
            for _, c in ipairs(groups[1].cards) do keep1[c] = true end
            add_keep_set(keep1, #groups[1].cards >= 3 and "4oaK/FH draw" or "Dig keeping high pair")
        elseif #groups == 1 then
            local keep1 = {}
            for _, c in ipairs(groups[1].cards) do keep1[c] = true end
            add_keep_set(keep1, #groups[1].cards >= 3 and "4oaK/FH draw" or "Trips/FH draw")
        end
    end

    local function add_straight_draw()
        for _, w in ipairs(STRAIGHT_WINDOWS) do
            local keep, matched = {}, 0
            for _, r in ipairs(w) do
                if by_rank[r] and #by_rank[r] > 0 then matched = matched + 1; keep[by_rank[r][1]] = true end
            end
            if matched == 4 then
                add_keep_set(keep, "Straight draw")
                break
            end
        end
    end

    local gh = G and G.GAME and G.GAME.hands or {}
    local lv_str = gh["Straight"] and (gh["Straight"].level or 1) or 1
    local lv_flu = gh["Flush"] and (gh["Flush"].level or 1) or 1
    local lv_pair = math.max(gh["Pair"] and (gh["Pair"].level or 1) or 1, gh["Two Pair"] and (gh["Two Pair"].level or 1) or 1, gh["Full House"] and (gh["Full House"].level or 1) or 1)
    local want_straight_first = (jinfo and (jinfo.has_runner or jinfo.has_shortcut or jinfo.by_key["j_order"])) or (lv_str >= 4 and lv_str > lv_flu and lv_str > lv_pair)
    local want_pair_first = (jinfo and (jinfo.has_trousers or jinfo.has_square or jinfo.by_key["j_duo"] or jinfo.by_key["j_trio"] or jinfo.by_key["j_family"] or jinfo.by_key["j_half"])) or (lv_pair >= 4 and lv_pair > lv_flu)
    if want_straight_first then
        add_straight_draw(); add_pair_draws(); add_flush_draw()
    elseif want_pair_first then
        add_pair_draws(); add_flush_draw(); add_straight_draw()
    else
        add_flush_draw(); add_pair_draws(); add_straight_draw()
    end

    -- 4. Discard-triggered Jokers & Purple Seals (independent checks so synergies never shadow each other!)
    if for_discard then
        -- 4a. Purple Seal Tarot generation (when a consumable slot is free!)
        local cons_cards = (G and G.consumeables and G.consumeables.cards) or {}
        local cons_lim = (G and G.consumeables and G.consumeables.config and G.consumeables.config.card_limit) or 2
        if #cons_cards < cons_lim then
            local purples = {}
            for _, c in ipairs(hand_cards) do
                if c.facing ~= "back" and not c.debuff and c.seal == "Purple" then
                    purples[#purples + 1] = c
                end
            end
            if #purples > 0 then
                add_discard_list(purples, "Purple Seal (free Tarot!)", 0.22 * math.min(#purples, cons_lim - #cons_cards))
            end
        end
    end
    if for_discard and jinfo then
        local du = (G.GAME and G.GAME.current_round and G.GAME.current_round.discards_used) or 0
        if jinfo.has_mail and G.GAME and G.GAME.current_round and G.GAME.current_round.mail_card then
            local tid = G.GAME.current_round.mail_card.id
            if by_rank[tid] and #by_rank[tid] > 0 then
                add_discard_list(by_rank[tid], "Mail-In (+$" .. (#by_rank[tid] * 5 * jinfo.mail_count) .. ")", 0.22 * #by_rank[tid])
            end
        end
        if jinfo.has_hit_the_road and by_rank[11] and #by_rank[11] > 0 then
            add_discard_list(by_rank[11], "Hit the Road (+" .. (#by_rank[11] * 0.5) .. "x)", 0.30 * #by_rank[11])
        end
        if jinfo.has_burnt and du == 0 then
            -- Match the build's highest-level hand when available (Flush, Two Pair, Pair/3oaK, or High Card!)
            local mph = G.GAME and G.GAME.current_round and G.GAME.current_round.most_played_poker_hand
            local burnt_done = false
            if mph == "Flush" then
                for _, suit in ipairs(SUITS) do
                    if #by_suit[suit] >= 5 then
                        local fl = {}
                        for i = 1, math.min(max_discard, 5) do fl[i] = by_suit[suit][i] end
                        add_discard_list(fl, "Burnt Joker Flush lvl-up", 0.36)
                        burnt_done = true
                        break
                    end
                end
            elseif mph == "Two Pair" and #groups >= 2 then
                local tp = { groups[1].cards[1], groups[1].cards[2], groups[2].cards[1], groups[2].cards[2] }
                add_discard_list(tp, "Burnt Joker Two Pair lvl-up", 0.36)
                burnt_done = true
            elseif mph == "High Card" and #sorted_val >= 1 then
                add_discard_list({ sorted_val[#sorted_val] }, "Burnt Joker High Card lvl-up", 0.36)
                burnt_done = true
            end
            if not burnt_done then
                if #groups >= 1 then
                    add_discard_list(groups[1].cards, "Burnt Joker lvl-up", 0.35)
                elseif #sorted_val >= 1 then
                    add_discard_list({ sorted_val[#sorted_val] }, "Burnt Joker High Card lvl-up", 0.28)
                end
            end
        end
        if jinfo.has_castle and G.GAME and G.GAME.current_round and G.GAME.current_round.castle_card then
            local csuit = G.GAME.current_round.castle_card.suit
            if csuit and by_suit[csuit] and #by_suit[csuit] > 0 then
                local c_disc = {}
                for _, c in ipairs(by_suit[csuit]) do
                    local eff = c.ability and c.ability.effect
                    local keep_it = (c.seal == "Blue" or c.seal == "Red" or eff == "Steel Card" or eff == "Glass Card"
                        or (jinfo.has_baron and c.base and c.base.id == 13))
                    if not keep_it then c_disc[#c_disc + 1] = c end
                end
                if #c_disc > 0 then
                    add_discard_list(c_disc, "Castle (+" .. (#c_disc * 3) .. " Chips)", math.min(0.24, 0.06 * #c_disc))
                end
            end
        end
        if jinfo.has_faceless then
            local faces = {}
            for _, c in ipairs(hand_cards) do
                if (c.facing ~= "back" and is_face_card(c, jinfo)) or (c.facing == "back" and bname == "The Mark") then
                    faces[#faces + 1] = c
                end
            end
            if #faces >= 3 then add_discard_list(faces, "Faceless (+$5)", 0.18) end
        end
        if jinfo.has_trading and du == 0 and #sorted_val >= 1 then
            local tc_target = sorted_val[#sorted_val]
            local tc_label, tc_bonus = "Trading Card (+$3)", 0.18
            if jinfo.by_key["j_caino"] then
                for i = #sorted_val, 1, -1 do
                    local sc = sorted_val[i]
                    local r = sc.base and sc.base.id or 0
                    local eff = sc.ability and sc.ability.effect
                    local keep_sp = (sc.seal == "Red" or sc.seal == "Blue") or (sc.edition and sc.edition.polychrome) or eff == "Steel Card" or eff == "Glass Card"
                    if r >= 11 and r <= 13 and not keep_sp and sc.facing ~= "back" then
                        tc_target = sc; tc_label = "Trading+Canio (+1x & +$3!)"; tc_bonus = 0.36; break
                    end
                end
            end
            add_discard_list({ tc_target }, tc_label, tc_bonus)
        end
        if jinfo.has_yorick and #sorted_val >= 3 then
            local ydisc = {}
            for i = #sorted_val, math.max(1, #sorted_val - max_discard + 1), -1 do
                ydisc[#ydisc + 1] = sorted_val[i]
            end
            add_discard_list(ydisc, "Yorick (" .. #ydisc .. " discards)", 0.16)
        end
    end

    -- 4b. Face-down card specific discard candidates (The House / The Mark / The Wheel / The Fish)
    local face_downs = {}
    local visible_cards = {}
    for _, c in ipairs(hand_cards) do
        if c.facing == "back" then face_downs[#face_downs + 1] = c
        else visible_cards[#visible_cards + 1] = c end
    end
    if #face_downs > 0 then
        -- Discard face-down cards to flip fresh face-up cards (huge info gain on The House / The Fish / The Wheel!)
        local fd_disc = {}
        for i = 1, math.min(max_discard, #face_downs) do fd_disc[i] = face_downs[i] end
        local flips_face_up = (bname == "The House" or bname == "The Fish" or bname == "The Wheel")
        local info_bonus = (for_discard and flips_face_up) and math.min(0.45, 0.10 * #fd_disc) or 0
        add_discard_list(fd_disc, "Flip " .. #fd_disc .. " face-down", info_bonus)

        -- Keep face-down cards & discard junk visible cards (huge on The Mark where face-down = guaranteed K/Q/J!)
        if #face_downs >= 2 and #visible_cards >= 1 then
            local keep_fd = {}
            for _, fd in ipairs(face_downs) do keep_fd[fd] = true end
            add_keep_set(keep_fd, bname == "The Mark" and "Keep face cards, dig" or "Keep hidden, dig")
        end
    end

    -- 5. Dig 5 weakest cards
    local k_dig = math.min(max_discard, #hand_cards - 1)
    if k_dig >= 1 then
        local keep = {}
        for i = 1, #sorted_val - k_dig do keep[sorted_val[i]] = true end
        add_keep_set(keep, "Dig " .. k_dig .. " cards")
    end

    return candidates
end

-- Exact hypergeometric probability: P(drawing >= r successes in n draws without replacement from N total with K successes)
local function hypergeom_at_least(N, K, n, r)
    if r <= 0 then return 1 end
    if K < r or n < r or N <= 0 then return 0 end
    if n >= N - K + r then return 1 end
    local function comb_ratio(a, b)
        if b < 0 or b > a then return 0 end
        return 1
    end
    -- Compute P(X = x) iteratively for x = 0 .. r-1 and subtract from 1
    local function log_comb(a, b)
        if b < 0 or b > a then return -1e30 end
        if b == 0 or b == a then return 0 end
        if b > a - b then b = a - b end
        local s = 0
        for i = 1, b do s = s + math.log((a - b + i) / i) end
        return s
    end
    local denom = log_comb(N, n)
    local p_less = 0
    for x = 0, r - 1 do
        if x <= K and (n - x) <= (N - K) then
            p_less = p_less + math.exp(log_comb(K, x) + log_comb(N - K, n - x) - denom)
        end
    end
    return math.max(0, math.min(1, 1 - p_less))
end

-- Helper: build a Joker order placing Blueprint/Brainstorm to copy a target Joker `target_j`
function Engine.build_bp_copy_order(current_jokers, target_j)
    if not current_jokers or not target_j or #current_jokers < 2 then return nil end
    local has_bp, has_bs = false, false
    for _, j in ipairs(current_jokers) do
        if not j.debuff and j.facing ~= "back" then
            local k = j.config and j.config.center and j.config.center.key
            if k == "j_blueprint" then has_bp = true end
            if k == "j_brainstorm" then has_bs = true end
        end
    end
    if not has_bp and not has_bs then return nil end

    -- Build clean order: [target_j (slot 1 if Brainstorm present!)] with Blueprint(s) right before target_j
    local bps, others = {}, {}
    for _, j in ipairs(current_jokers) do
        local k = j.config and j.config.center and j.config.center.key
        if j == target_j then
            -- placed explicitly
        elseif k == "j_blueprint" and not j.debuff then
            bps[#bps + 1] = j
        else
            others[#others + 1] = j
        end
    end

    local order = {}
    if has_bs and not has_bp then
        -- Brainstorm copies slot 1 -> put target_j at slot 1!
        order[1] = target_j
        for _, o in ipairs(others) do order[#order + 1] = o end
    elseif has_bp and not has_bs then
        -- Blueprint copies slot to its right -> put BP(s) immediately left of target_j
        for _, bp in ipairs(bps) do order[#order + 1] = bp end
        order[#order + 1] = target_j
        for _, o in ipairs(others) do order[#order + 1] = o end
    else
        -- Both Blueprint AND Brainstorm: put target_j at slot 1? Wait: if BP is slot 1 copying target_j at slot 2,
        -- then Brainstorm copies BP which copies target_j -> BOTH copy target_j!!
        for _, bp in ipairs(bps) do order[#order + 1] = bp end
        order[#order + 1] = target_j
        for _, o in ipairs(others) do order[#order + 1] = o end
    end

    -- Check if already in an equivalent copy configuration
    local changed = false
    for i = 1, #current_jokers do
        if order[i] ~= current_jokers[i] then changed = true; break end
    end
    if not changed then return nil end
    return order
end

-- Safe-to-Farm Pre-Win Engine: when beats_blind == true, find risk-free Discard or Scaling Hand farms!
local function evaluate_safe_farm(hand_cards, best_play, eval_jokers, jinfo, needed, hands_left, discards_left, discards_used)
    if not Config.safe_farm then return nil end
    if best_play and best_play.has_face_down then return nil end
    local blind_name = (G.GAME and G.GAME.blind and not G.GAME.blind.disabled and G.GAME.blind.name) or ""
    -- Never delay winning on The Tooth ($1/card), The Arm (-1 Lv), or The Hook (discards 2 random cards!)
    if blind_name == "The Tooth" or blind_name == "The Arm" or blind_name == "The Hook" then return nil end

    local cons_limit = (G.consumeables and G.consumeables.config and G.consumeables.config.card_limit) or 2
    local free_cons = cons_limit - #(G.consumeables and G.consumeables.cards or {})
    local env_cache = FastSim and FastSim.make_env(eval_jokers, math.max(0, discards_left - 1), false) or nil
    local card_cache = {}

    -- Helper: verify that after removing `used_cards`, the remaining cards STILL guarantee beating the blind!
    local function remaining_still_wins(used_cards, rem_needed, next_discards)
        local u_set = {}
        for _, c in ipairs(used_cards) do u_set[c] = true end
        local rem = {}
        for _, c in ipairs(hand_cards) do
            if not u_set[c] then rem[#rem + 1] = c end
        end
        if #rem == 0 then return false end
        -- Fast check first, then exact DV.SIM check
        local r = Engine.find_best_play(rem, eval_jokers, true, jinfo, rem_needed, math.max(1, hands_left - 1), next_discards, false, false, env_cache, card_cache)
        if not r or r.min < rem_needed then return false end
        local exact = Engine.simulate(r.cards, rem, eval_jokers, false, next_discards, false)
        return exact and exact.min >= rem_needed
    end

    -- 1. FREE DISCARD FARMS (costs $0 normally; on Green Deck each unused discard pays $1, so still
    -- worth it for Burnt/Mail/Trading/Purple/Faceless/Blue Seal, which all beat $1!)
    if discards_left > 0 and not (jinfo.has_delayed_grat and discards_used == 0)
        and not jinfo.has_green_joker and not jinfo.has_banner and not jinfo.by_key["j_ramen"] then
        local farm_disc = nil
        local function try_disc(cards, prio, label, note, bp_target_key)
            if not cards or #cards == 0 then return end
            if farm_disc and prio <= farm_disc.prio then return end
            -- Include Cerulean Bell forced card if present
            local forced_set = {}
            for _, c in ipairs(hand_cards) do if c.ability and c.ability.forced_selection then forced_set[c] = true end end
            local final = {}
            local seen_c = {}
            for _, c in ipairs(cards) do if not seen_c[c] then seen_c[c] = true; final[#final + 1] = c end end
            for fc, _ in pairs(forced_set) do if not seen_c[fc] then seen_c[fc] = true; final[#final + 1] = fc end end
            local max_d = math.min((G.hand and G.hand.config and G.hand.config.highlighted_limit) or 5, #hand_cards)
            if #final > max_d then return end
            if remaining_still_wins(final, needed, discards_left - 1) then
                farm_disc = { kind = "DISCARD", cards = final, prio = prio, label = label, note = note, bp_target_key = bp_target_key }
            end
        end

        -- 1a. Burnt Joker (first discard = FREE permanent +1 Level!)
        if jinfo.has_burnt and discards_used == 0 then
            -- Prefer discarding a card matching a non-winning high-value hand (or single High Card if winning hand uses rest)
            local win_set = {}
            for _, c in ipairs(best_play.cards) do win_set[c] = true end
            local spare = {}
            for _, c in ipairs(hand_cards) do if not win_set[c] and c.facing ~= "back" then spare[#spare + 1] = c end end
            if #spare >= 1 then
                -- Check if spare cards contain a Pair first
                local by_r = {}
                local pair_c = nil
                for _, c in ipairs(spare) do
                    if c.base then
                        by_r[c.base.id] = by_r[c.base.id] or {}
                        table.insert(by_r[c.base.id], c)
                        if #by_r[c.base.id] >= 2 then pair_c = by_r[c.base.id] end
                    end
                end
                if pair_c then
                    try_disc({ pair_c[1], pair_c[2] }, 95, "Burnt Joker (+1 Pair Lv!)", "Free upgrade before winning", "j_burnt")
                else
                    try_disc({ spare[1] }, 88, "Burnt Joker (+1 High Card Lv!)", "Free upgrade before winning", "j_burnt")
                end
            end
        end

        -- 1b. Mail-In Rebate (+$5 per matching rank discarded!)
        if jinfo.has_mail and G.GAME and G.GAME.current_round and G.GAME.current_round.mail_card then
            local mid = G.GAME.current_round.mail_card.id
            local matches = {}
            for _, c in ipairs(hand_cards) do
                if c.facing ~= "back" and c.base and c.base.id == mid and not (c.ability and c.ability.effect == "Stone Card") then
                    matches[#matches + 1] = c
                end
            end
            if #matches >= 1 then
                try_disc(matches, 92 + #matches * 5, "Mail-In Rebate (+$" .. tostring(#matches * 5 * jinfo.mail_count) .. "!)", "Free cash before winning", "j_mail")
            end
        end

        -- 1c. Trading Card (first discard, 1 card -> +$3 & thins deck; feeds Canio +1x on plain face!)
        if jinfo.has_trading and discards_used == 0 then
            local win_set = {}
            for _, c in ipairs(best_play.cards) do win_set[c] = true end
            local weakest, caino_face = nil, nil
            for _, c in ipairs(hand_cards) do
                if not win_set[c] and c.facing ~= "back" then
                    if jinfo.by_key["j_caino"] and c.base and c.base.id >= 11 and c.base.id <= 13 then
                        local eff = c.ability and c.ability.effect
                        local keep_sp = (c.seal == "Red" or c.seal == "Blue") or (c.edition and c.edition.polychrome) or eff == "Steel Card" or eff == "Glass Card"
                        if not keep_sp and (not caino_face or card_hold_value(c, jinfo) < card_hold_value(caino_face, jinfo)) then
                            caino_face = c
                        end
                    end
                    if not weakest or card_hold_value(c, jinfo) < card_hold_value(weakest, jinfo) then weakest = c end
                end
            end
            if caino_face then
                try_disc({ caino_face }, 94, "Trading+Canio (+1x & +$3!)", "Destroy plain face to scale Canio before winning", nil)
            elseif weakest then
                try_disc({ weakest }, 86, "Trading Card (+$3 & thin!)", "Destroy 1 weak card before winning", nil)
            end
        end

        -- 1d. Purple Seals (free Tarot card when consumable slot open!)
        if free_cons > 0 then
            local purples = {}
            for _, c in ipairs(hand_cards) do
                if c.facing ~= "back" and c.seal == "Purple" and not c.debuff then purples[#purples + 1] = c end
            end
            if #purples >= 1 then
                try_disc(purples, 84 + #purples * 4, "Purple Seal (Free Tarot!)", "Discard before winning", nil)
            end
        end

        -- 1e. Faceless Joker (3+ face cards -> +$5!)
        if jinfo.has_faceless then
            local win_set = {}
            for _, c in ipairs(best_play.cards) do win_set[c] = true end
            local faces = {}
            for _, c in ipairs(hand_cards) do
                if not win_set[c] and c.facing ~= "back" and is_face_card(c, jinfo) then faces[#faces + 1] = c end
            end
            if #faces >= 3 then
                try_disc({ faces[1], faces[2], faces[3] }, 82, "Faceless Joker (+$5!)", "Free cash before winning", nil)
            end
        end

        -- 1f. Blue Seal end-of-round dig: if we have an open consumable slot, aren't already holding a Blue
        -- Seal, and our remaining deck has Blue Seals, discard spare junk while still guaranteeing the win!
        if not farm_disc and free_cons > 0 and G.deck and G.deck.cards and #G.deck.cards > 0 then
            local win_set = {}
            for _, c in ipairs(best_play.cards) do win_set[c] = true end
            local held_blue, spare = 0, {}
            for _, c in ipairs(hand_cards) do
                if not win_set[c] and c.facing ~= "back" then
                    if c.seal == "Blue" and not c.debuff then
                        held_blue = held_blue + 1
                    elseif not (c.ability and c.ability.effect == "Gold Card") and c.seal ~= "Blue" then
                        spare[#spare + 1] = c
                    end
                end
            end
            local deck_blue = 0
            for _, dc in ipairs(G.deck.cards) do
                if dc.seal == "Blue" and not dc.debuff then deck_blue = deck_blue + 1 end
            end
            if #spare >= 1 and deck_blue > 0 and free_cons > held_blue then
                table.sort(spare, function(a, b) return card_hold_value(a, jinfo) < card_hold_value(b, jinfo) end)
                local dig = {}
                local max_d = math.min((G.hand and G.hand.config and G.hand.config.highlighted_limit) or 5, #spare)
                for i = 1, max_d do dig[i] = spare[i] end
                try_disc(dig, 78, "Dig for Blue Seal (free Planet!)", "Free discard before winning", nil)
            end
        end

        if farm_disc then return farm_disc end
    end

    -- 2. SAFE SCALING HAND FARMS (hands_left >= 2, worth strictly MORE than $1 hand reward!)
    if hands_left >= 2 and blind_name ~= "The Mouth" and blind_name ~= "The Eye" and blind_name ~= "The Needle" then
        local hp = (G.GAME and G.GAME.current_round and G.GAME.current_round.hands_played) or 0
        local ante = (G.GAME and G.GAME.round_resets and G.GAME.round_resets.ante) or 1
        local win_ante = (G.GAME and tonumber(G.GAME.win_ante)) or 8
        local still_scaling_run = Engine.is_endless_mode() or (ante < win_ante)
        local win_set = {}
        for _, c in ipairs(best_play.cards) do win_set[c] = true end

        local function try_farm_play(cards, prio, label, note, bp_target_key)
            if not cards or #cards == 0 then return nil end
            if blind_name == "The Psychic" and #cards < 5 then return nil end
            local f_res = Engine.simulate(cards, hand_cards, eval_jokers, false)
            if not f_res or f_res.max >= needed then return nil end -- Don't accidentally win the blind!
            if scaling_reset_penalty(f_res, jinfo, needed, hands_left) > 0 then return nil end
            local rem_need = math.max(1, needed - f_res.min)
            if remaining_still_wins(cards, rem_need, discards_left) then
                return { kind = "PLAY", cards = cards, prio = prio, label = label, note = note, bp_target_key = bp_target_key }
            end
            return nil
        end

        -- 2a. DNA (first hand, 1 card -> permanent copy of your best Red Seal / Steel / Glass / Poly / King!)
        if jinfo.has_dna and hp == 0 then
            local best_copy, best_s = nil, 15
            for _, c in ipairs(hand_cards) do
                if c.facing ~= "back" and not c.debuff then
                    local s = card_hold_value(c, jinfo)
                    if c.seal == "Red" then s = s + 40 end
                    if c.ability and (c.ability.effect == "Glass Card" or c.ability.effect == "Steel Card") then s = s + 25 end
                    if c.edition and c.edition.polychrome then s = s + 35 end
                    if s > best_s then best_s = s; best_copy = c end
                end
            end
            if best_copy then
                local r = try_farm_play({ best_copy }, 96, "DNA: Copy " .. Engine.format_cards({ best_copy }) .. "!", "Permanent deck copy before winning", "j_dna")
                if r then return r end
            end
        end

        -- 2b. Sixth Sense (first hand, single 6 + free consumable slot -> FREE Spectral!)
        if jinfo.has_sixth_sense and hp == 0 and free_cons > 0 then
            for _, c in ipairs(hand_cards) do
                if c.facing ~= "back" and c.base and c.base.id == 6 and not (c.ability and c.ability.effect == "Stone Card") then
                    local r = try_farm_play({ c }, 92, "Sixth Sense (Free Spectral!)", "Play single 6 before winning", nil)
                    if r then return r end
                end
            end
        end

        -- 2c. Vagabond ($ <= 4 + free consumable slot -> Free Tarot!)
        local dollars = (G.GAME and tonumber(G.GAME.dollars)) or 0
        if jinfo.by_key["j_vagabond"] and dollars <= 4 and free_cons > 0 then
            local spare = nil
            for _, c in ipairs(hand_cards) do
                if not win_set[c] and c.facing ~= "back" then
                    if not spare or card_hold_value(c, jinfo) < card_hold_value(spare, jinfo) then spare = c end
                end
            end
            if spare then
                local r = try_farm_play({ spare }, 88, "Vagabond (Free Tarot!)", "Farm Tarot before winning", nil)
                if r then return r end
            end
        end

        -- 2d. Gold Seal (+$3 played = net +$2 over $1 hand reward!)
        for _, c in ipairs(hand_cards) do
            if not win_set[c] and c.facing ~= "back" and c.seal == "Gold" and not c.debuff then
                local r = try_farm_play({ c }, 84, "Gold Seal (+$3, net +$2!)", "Play Gold Seal before winning", nil)
                if r then return r end
            end
        end

        -- 2e. Deliberate Scaling Hand Farms (worth far more than $1 hand bonus across Antes 1-7!)
        if still_scaling_run then
            local spare = {}
            for _, c in ipairs(hand_cards) do
                if not win_set[c] and c.facing ~= "back" then spare[#spare + 1] = c end
            end
            table.sort(spare, function(a, b) return card_hold_value(a, jinfo) < card_hold_value(b, jinfo) end)

            -- Vampire (+0.1x per enhanced card eaten!)
            if jinfo.has_vampire then
                for _, c in ipairs(spare) do
                    local eff = c.ability and c.ability.effect
                    if eff and eff ~= "" and eff ~= "Base" and eff ~= "Glass Card" and eff ~= "Steel Card" then
                        local r = try_farm_play({ c }, 87, "Farm Vampire (+0.1x!)", "Feed enhancement before winning", nil)
                        if r then return r end
                    end
                end
            end

            -- Spare Trousers (+2 Mult on Two Pair!)
            if jinfo.has_trousers and #spare >= 4 then
                local by_r = {}
                local pairs_found = {}
                for _, c in ipairs(spare) do
                    if c.base and c.base.id and not (c.ability and c.ability.effect == "Stone Card") then
                        by_r[c.base.id] = by_r[c.base.id] or {}
                        table.insert(by_r[c.base.id], c)
                        if #by_r[c.base.id] == 2 then pairs_found[#pairs_found + 1] = by_r[c.base.id] end
                    end
                end
                if #pairs_found >= 2 then
                    local tp = { pairs_found[1][1], pairs_found[1][2], pairs_found[2][1], pairs_found[2][2] }
                    local r = try_farm_play(tp, 86, "Farm Trousers (+2 Mult!)", "Scale Spare Trousers before winning", nil)
                    if r then return r end
                end
            end

            -- Wee Joker (+8 Chips per 2 played!)
            if jinfo.has_wee then
                local twos = {}
                for _, c in ipairs(spare) do
                    if c.base and c.base.id == 2 and not (c.ability and c.ability.effect == "Stone Card") then
                        twos[#twos + 1] = c
                    end
                end
                if #twos >= 1 then
                    local r = try_farm_play(twos, 85, string.format("Farm Wee (+%d Chips!)", #twos * 8), "Scale Wee Joker before winning", nil)
                    if r then return r end
                end
            end

            -- Square Joker (+4 Chips on any 4-card hand — only when econ is established and hand bonus <= $1!)
            local hand_bonus = (G.GAME and G.GAME.modifiers and tonumber(G.GAME.modifiers.money_per_hand)) or 1
            local can_spend_dollar = (hand_bonus <= 1) and ((dollars >= 20) or ((dollars + hands_left) >= 25))
            if jinfo.has_square and #spare >= 4 and can_spend_dollar then
                local sq = { spare[1], spare[2], spare[3], spare[4] }
                local r = try_farm_play(sq, 82, "Farm Square (+4 Chips!)", "Play 4 spare cards before winning", nil)
                if r then return r end
            end

            -- Green Joker (+1 Mult/hand) & Ride the Bus (+1 Mult/non-face hand):
            -- Only spend a $1 hand for +1 Mult once interest is built (or if BOTH Green + Bus trigger for +2 Mult!)
            local both_gb = jinfo.has_green_joker and (jinfo.by_key["j_ride_the_bus"] ~= nil)
            if (jinfo.has_green_joker or jinfo.by_key["j_ride_the_bus"]) and #spare >= 1 and (can_spend_dollar or both_gb) then
                local pick = nil
                for _, c in ipairs(spare) do
                    if not jinfo.by_key["j_ride_the_bus"] or not is_face_card(c, jinfo) then
                        pick = c; break
                    end
                end
                if pick then
                    local lbl = both_gb and "Farm Green + Bus (+2 Mult!)"
                        or (jinfo.has_green_joker and "Farm Green Joker (+1 Mult!)" or "Farm Ride the Bus (+1 Mult!)")
                    local r = try_farm_play({ pick }, 80, lbl, "Safe scaling hand before winning", nil)
                    if r then return r end
                end
            end

            -- To Do List (+$4 on target hand if achievable from spare cards!)
            local todo_j = jinfo.by_key["j_todo_list"]
            local todo_ht = todo_j and todo_j.ability and todo_j.ability.to_do_poker_hand
            if todo_ht == "High Card" and #spare >= 1 then
                local r = try_farm_play({ spare[1] }, 83, "Farm To Do List (+$4!)", "Play High Card before winning", nil)
                if r then return r end
            end
        end
    end

    return nil
end

-- Lean Monte Carlo Discard Evaluator (40-60 FastSim samples + exact hypergeometric multi-discard expectimax!)
---------------------------------------------------------------------------------------------------
-- Round outlook: the chance of clearing the blind, not just the score of the next hand
---------------------------------------------------------------------------------------------------
-- Samples what a freshly drawn hand is worth with this deck and these Jokers (`base`), and what it is
-- worth after one sensible discard (`improved`). Engine.outlook_p then plays out the rest of the round
-- many times from those samples. It is an estimate: it ignores which cards stay in hand between plays
-- and Jokers that change as the round goes on.
local OUTLOOK_SAMPLES = 24
local OUTLOOK_TRIALS = 320

-- opts.deck: cards to draw from (default: what is left in the deck); opts.neutral_blind: ignore the
-- current blind's effect (used from the shop); opts.samples: number of sampled hands.
function Engine.build_outlook(jokers_order, jinfo, needed, hands_left, discards_left, opts)
    opts = opts or {}
    local deck = opts.deck or (G.deck and G.deck.cards)
    if not FastSim or not deck or #deck < 5 or needed <= 0 then return nil end
    local n_samples = opts.samples or OUTLOOK_SAMPLES
    local neutral = opts.neutral_blind and true or false
    local base_hlim = (G.hand and G.hand.config and G.hand.config.card_limit) or 8
    local hand_size = math.max(1, math.min(base_hlim + (tonumber(opts.hand_size_delta) or 0), #deck))
    local max_discard = math.min((G.hand and G.hand.config and G.hand.config.highlighted_limit) or 5, hand_size)

    -- Deck cards are face-down objects; wrap them so the helpers treat them as known cards without
    -- touching the real ones
    -- opts.debuff(card) marks cards a coming Boss would debuff; opts.blind scores under that Boss
    local pool = {}
    for i, c in ipairs(deck) do
        local proxy = { facing = "front" }
        if opts.debuff and opts.debuff(c) then proxy.debuff = true end
        pool[i] = setmetatable(proxy, { __index = c })
    end
    local pool_n = #pool

    local env_cache = FastSim.make_env(jokers_order, math.max(0, discards_left - 1), neutral, opts.blind)
    -- Live in-round final-hand modeling for Dusk (2x retrigger) & Acrobat (3x Mult):
    -- ONLY in live rounds (`not neutral`), never in shop/forward evaluation so we don't over-buy Acrobat!
    local has_final_joker = (not neutral) and jinfo and (jinfo.by_key["j_dusk"] ~= nil or jinfo.by_key["j_acrobat"] ~= nil) and hands_left >= 2
    local env_final = has_final_joker and FastSim.make_env(jokers_order, math.max(0, discards_left - 1), neutral, opts.blind, 1) or nil
    -- A hand reached by discarding has one discard fewer left (Banner, Mystic Summit care)
    local env_after = env_cache
    if Config.banner_after == true and jinfo and (jinfo.by_key["j_banner"] or jinfo.by_key["j_mystic_summit"]) and discards_left >= 1 then
        env_after = FastSim.make_env(jokers_order, math.max(0, discards_left - 2), neutral, opts.blind)
    end
    local card_cache = {}
    local base, improved = {}, {}
    local final_base, final_improved = has_final_joker and {} or nil, has_final_joker and {} or nil

    -- Own random stream with a fixed number of draws per sample: two lineups evaluated with the same
    -- opts.seed see exactly the same hands and redraws, so their difference is not sampling noise.
    local rs = opts.seed and ((opts.seed % 2147483646) + 1) or Engine.random(1, 2147483646)
    local function rnd(a, b)
        rs = (rs * 48271) % 2147483647
        return a + (rs - 1) % (b - a + 1)
    end
    local shuffle_n = math.min(pool_n, hand_size + max_discard)

    for k = 1, n_samples do
        for j = 1, shuffle_n do
            local r = rnd(j, pool_n)
            pool[j], pool[r] = pool[r], pool[j]
        end
        local hand = {}
        for j = 1, hand_size do hand[j] = pool[j] end
        local r0 = Engine.find_best_play(hand, jokers_order, true, jinfo, needed, hands_left, nil, neutral, true, env_cache, card_cache)
        local s0 = r0 and r0.ev or 0
        local s1 = s0
        local sf0, sf1 = s0, s0
        if env_final then
            local rf0 = Engine.find_best_play(hand, jokers_order, true, jinfo, needed, 1, nil, neutral, true, env_final, card_cache)
            sf0 = rf0 and rf0.ev or s0
            sf1 = sf0
        end
        if pool_n > hand_size then
            local cands = generate_discard_candidates(hand, max_discard, jinfo, true)
            -- opts.cands > 1: try the first few discard ideas and keep the best outcome, which lets the
            -- sample follow what this particular lineup wants to chase (flushes for a flush Joker, ...)
            for ci = 1, math.min(opts.cands or 1, #cands) do
                local cand = cands[ci]
                local new_hand = {}
                for i, kc in ipairs(cand.keeps) do new_hand[i] = kc end
                local draw = math.min(#cand.discards, pool_n - hand_size)
                for j = 1, draw do
                    new_hand[#new_hand + 1] = pool[hand_size + j] -- already shuffled above
                end
                local r1 = Engine.find_best_play(new_hand, jokers_order, true, jinfo, needed, hands_left, nil, neutral, true, env_after, card_cache)
                if r1 and r1.ev > s1 then s1 = r1.ev end
                if env_final then
                    local rf1 = Engine.find_best_play(new_hand, jokers_order, true, jinfo, needed, 1, nil, neutral, true, env_final, card_cache)
                    if rf1 and rf1.ev > sf1 then sf1 = rf1.ev end
                end
            end
        end
        base[k], improved[k] = s0, s1
        if final_base then final_base[k], final_improved[k] = sf0, sf1 end
        Engine.maybe_yield()
    end

    return { base = base, improved = improved, final_base = final_base, final_improved = final_improved, n = n_samples, needed = needed, memo = {}, memo_frac = {} }
end

-- Which sampled hand each simulated round draws: one fixed table per sample count, shared by every
-- outlook, so comparing two outlooks compares their scores and nothing else.
local trial_tables = {}
local TRIAL_HANDS, TRIAL_TRIES = 8, 4
local function trial_table(n)
    local tbl = trial_tables[n]
    if tbl then return tbl end
    tbl = {}
    local s = 20240229
    for i = 1, OUTLOOK_TRIALS * TRIAL_HANDS * TRIAL_TRIES do
        s = (s * 48271) % 2147483647
        tbl[i] = 1 + (s - 1) % n
    end
    trial_tables[n] = tbl
    return tbl
end

-- Chance of scoring `need` more chips with `hands` hands and `discards` discards, each hand freshly drawn.
-- Second result: the average share of `need` that gets scored (capped at 1). Unlike the chance itself it
-- still moves when a target is far out of reach or already certain to be missed, which makes it useful
-- for comparing two lineups in that situation.
function Engine.outlook_p(o, need, hands, discards)
    if need <= 0 then return 1, 1 end
    if hands <= 0 then return 0, 0 end
    local step = math.max(1, o.needed / 60)
    local bucket = math.floor(need / step + 0.5)
    local key = hands * 1000000 + math.min(discards, 9) * 100000 + bucket
    local hit = o.memo[key]
    if hit then return hit, o.memo_frac[key] end

    local base, improved, n = o.base, o.improved, o.n
    local f_base, f_imp = o.final_base, o.final_improved
    local draws = trial_table(n)
    need = bucket * step
    hands = math.min(hands, TRIAL_HANDS)
    local wins, frac_sum = 0, 0
    for t = 1, OUTLOOK_TRIALS do
        local rem, d = need, discards
        local prev_i = -1
        for h = 1, hands do
            local at = ((t - 1) * TRIAL_HANDS + (h - 1)) * TRIAL_TRIES
            local i = draws[at + 1]
            -- Avoid repeating the exact same sampled hand back-to-back within a trial (approximates deck depletion)
            if i == prev_i and n > 1 then i = (i % n) + 1 end
            prev_i = i
            local is_last = (h == hands) and (f_base ~= nil)
            local b_arr = is_last and f_base or base
            local i_arr = is_last and f_imp or improved
            local s = b_arr[i]
            -- discard while this hand is short of the pace needed over the hands that remain
            local pace = rem / (hands - h + 1)
            local tries = 0
            while d > 0 and s < pace and tries < TRIAL_TRIES - 1 do
                d = d - 1
                tries = tries + 1
                local s2 = i_arr[(tries == 1) and i or draws[at + 1 + tries]]
                if s2 > s then s = s2 end
            end
            rem = rem - s
            if rem <= 0 then wins = wins + 1; break end
        end
        frac_sum = frac_sum + ((rem <= 0 or need <= 0) and 1 or (1 - rem / need))
    end
    local p, frac = wins / OUTLOOK_TRIALS, frac_sum / OUTLOOK_TRIALS
    o.memo[key] = p
    o.memo_frac[key] = frac
    return p, frac
end

-- The Mouth: the first hand played locks the whole round to its hand type. For every type the current
-- hand can make, estimate the chance of clearing the blind if the round is locked to it: how often can
-- later hands make that type, and for how much? Returns { [hand_name] = { p, value, res, cards } }.
function Engine.plan_mouth(hand_cards, jokers_order, jinfo, needed, hands_left, discards_left)
    if not FastSim or not G.deck or not G.deck.cards or #G.deck.cards < 5 then return nil end
    local max_select = math.min((G.hand and G.hand.config and G.hand.config.highlighted_limit) or 5, #hand_cards)
    local env = FastSim.make_env(jokers_order, discards_left, false)
    local cache = {}

    local visible, forced = {}, {}
    for _, c in ipairs(hand_cards) do
        if c.facing ~= "back" then visible[#visible + 1] = c end
        if c.ability and c.ability.forced_selection then forced[#forced + 1] = c end
    end
    if #visible == 0 or #visible > 9 then return nil end

    -- best play of each type available right now
    local now = {}
    for _, cand in ipairs(generate_exhaustive_subsets(visible, max_select, forced)) do
        local r = Engine.simulate_fast(cand, hand_cards, jokers_order, false, nil, false, env, cache)
        if r and r.ev > 0 then
            local b = now[r.hand_name]
            if not b or r.ev > b.res.ev then now[r.hand_name] = { res = r, cards = cand } end
        end
    end
    Engine.maybe_yield()

    -- what each type is worth on a freshly drawn hand
    local deck = G.deck.cards
    local hand_size = math.min((G.hand and G.hand.config and G.hand.config.card_limit) or 8, #deck, 8)
    local pool = {}
    for i, c in ipairs(deck) do pool[i] = setmetatable({ facing = "front" }, { __index = c }) end
    local n = 12
    local per_type = {}
    for k = 1, n do
        for j = 1, hand_size do
            local r = Engine.random(j, #pool)
            pool[j], pool[r] = pool[r], pool[j]
        end
        local hand = {}
        for j = 1, hand_size do hand[j] = pool[j] end
        local best = {}
        for _, cand in ipairs(generate_exhaustive_subsets(hand, math.min(max_select, hand_size), {})) do
            local r = Engine.simulate_fast(cand, hand, jokers_order, false, nil, false, env, cache)
            if r and r.ev > (best[r.hand_name] or 0) then best[r.hand_name] = r.ev end
        end
        for name, v in pairs(best) do
            per_type[name] = per_type[name] or {}
            per_type[name][k] = v
        end
        Engine.maybe_yield()
    end

    local out = {}
    for name, play in pairs(now) do
        local arr = per_type[name] or {}
        local base, improved = {}, {}
        for k = 1, n do base[k] = arr[k] or 0 end
        -- a discard is roughly a second chance at making the type
        for k = 1, n do improved[k] = math.max(base[k], base[(k % n) + 1]) end
        local o = { base = base, improved = improved, n = n, needed = needed, memo = {}, memo_frac = {} }
        local p, frac = Engine.outlook_p(o, needed - play.res.ev, hands_left - 1, discards_left)
        out[name] = { p = p, value = p + 0.25 * frac, res = play.res, cards = play.cards }
    end
    return out
end

-- The Eye: no repeat poker hand types this round! Plan which currently-available unplayed hand type
-- maximizes total expected score across remaining hands without wasting flexible types (Pair / High
-- Card) early when a strong rare hand (Full House / Flush / Straight / Two Pair) is already in hand.
function Engine.plan_eye(hand_cards, jokers_order, jinfo, needed, hands_left, discards_left)
    if not FastSim or not G.deck or not G.deck.cards or #G.deck.cards < 5 then return nil end
    local max_select = math.min((G.hand and G.hand.config and G.hand.config.highlighted_limit) or 5, #hand_cards)
    local env = FastSim.make_env(jokers_order, discards_left, false)
    local cache = {}

    local visible, forced = {}, {}
    for _, c in ipairs(hand_cards) do
        if c.facing ~= "back" then visible[#visible + 1] = c end
        if c.ability and c.ability.forced_selection then forced[#forced + 1] = c end
    end
    if #visible == 0 or #visible > 9 then return nil end

    local played_types = {}
    if G.GAME and G.GAME.hands then
        for name, h in pairs(G.GAME.hands) do
            if (h.played_this_round or 0) > 0 then played_types[name] = true end
        end
    end

    local now = {}
    local type_count = 0
    for _, cand in ipairs(generate_exhaustive_subsets(visible, max_select, forced)) do
        local r = Engine.simulate_fast(cand, hand_cards, jokers_order, false, nil, false, env, cache)
        if r and r.ev > 0 and not played_types[r.hand_name] then
            local b = now[r.hand_name]
            if not b then type_count = type_count + 1 end
            if not b or r.ev > b.res.ev then now[r.hand_name] = { res = r, cards = cand } end
        end
    end
    if type_count < 2 then return nil end
    Engine.maybe_yield()

    -- Sample future hands to estimate what each unplayed type scores on later draws
    local deck = G.deck.cards
    local hand_size = math.min((G.hand and G.hand.config and G.hand.config.card_limit) or 8, #deck, 8)
    local pool = {}
    for i, c in ipairs(deck) do pool[i] = setmetatable({ facing = "front" }, { __index = c }) end
    local n = 10
    local samples = {}
    for k = 1, n do
        for j = 1, hand_size do
            local r = Engine.random(j, #pool)
            pool[j], pool[r] = pool[r], pool[j]
        end
        local hand = {}
        for j = 1, hand_size do hand[j] = pool[j] end
        local best = {}
        for _, cand in ipairs(generate_exhaustive_subsets(hand, math.min(max_select, hand_size), {})) do
            local r = Engine.simulate_fast(cand, hand, jokers_order, false, nil, false, env, cache)
            if r and not played_types[r.hand_name] and r.ev > (best[r.hand_name] or 0) then
                best[r.hand_name] = r.ev
            end
        end
        samples[k] = best
        Engine.maybe_yield()
    end

    local out = {}
    local rem_h = math.min(hands_left - 1, 4)
    for open_name, play in pairs(now) do
        -- Simulate remaining hands forbidding `open_name` (and each subsequent played type!)
        local wins, total_sum = 0, 0
                for s = 1, n do
            local used = { [open_name] = true }
            local score = play.res.ev
            for h = 1, rem_h do
                local smp = samples[((s + h - 1) % n) + 1]
                local bh_name, bh_ev = nil, 0
                for _, tn in ipairs({ "Flush Five", "Flush House", "Five of a Kind", "Straight Flush", "Four of a Kind", "Full House", "Flush", "Straight", "Three of a Kind", "Two Pair", "Pair", "High Card" }) do
                    local tv = smp[tn]
                    if tv and not used[tn] and tv > bh_ev then bh_name, bh_ev = tn, tv end
                end
                if bh_name then
                    used[bh_name] = true
                    score = score + bh_ev
                end
            end
            if score >= needed then wins = wins + 1 end
            total_sum = total_sum + math.min(needed, score) / math.max(1, needed)
        end
        local p = wins / n
        local frac = total_sum / n
        out[open_name] = { p = p, value = p + 0.35 * frac, res = play.res, cards = play.cards }
    end
    return out
end

function Engine.evaluate_discards(hand_cards, best_play, jokers_order, jinfo, needed, hands_left, discards_left, outlook)
    if not G.deck or not G.deck.cards or #G.deck.cards == 0 then return nil end
    local deck = G.deck.cards
    local deck_n = #deck
    local max_discard = math.min((G.hand and G.hand.config and G.hand.config.highlighted_limit) or 5, #hand_cards)
    if max_discard < 1 then return nil end

    local candidates = generate_discard_candidates(hand_cards, max_discard, jinfo, true)
    if #candidates == 0 then return nil end

    local has_hand_fd = false
    for _, c in ipairs(hand_cards) do
        if c.facing == "back" then has_hand_fd = true; break end
    end
    local pools = has_hand_fd and build_fair_unseen_pools(hand_cards, jinfo) or nil
    local blind_name = (G.GAME and G.GAME.blind and not G.GAME.blind.disabled and G.GAME.blind.name) or ""
    local is_serpent = (blind_name == "The Serpent")

    local next_discards_left = math.max(0, (discards_left or 1) - 1)
    local is_fatal_hand = (hands_left <= 1 and best_play and best_play.max < needed)
    local SAMPLES = FastSim and (is_fatal_hand and 60 or 40) or (is_fatal_hand and 20 or 12)
    local env_cache = FastSim and FastSim.make_env(jokers_order, next_discards_left, false) or nil
    local card_cache = {}

    local best_disc = nil
    local draw_source = (pools and #pools.unseen_all > 0) and pools.unseen_all or deck
    local pool = {}
    for i = 1, #draw_source do pool[i] = draw_source[i] end
    local pool_n = #pool

    local castle_suit = G.GAME and G.GAME.current_round and G.GAME.current_round.castle_card and G.GAME.current_round.castle_card.suit
    local mail_id = G.GAME and G.GAME.current_round and G.GAME.current_round.mail_card and G.GAME.current_round.mail_card.id

    -- Count remaining deck suits for exact multi-discard hypergeometric flush boost
    local deck_suit_counts = { Spades = 0, Hearts = 0, Clubs = 0, Diamonds = 0 }
    for _, dc in ipairs(draw_source) do
        if dc.base and not (dc.ability and dc.ability.effect == "Stone Card") then
            if dc.ability and dc.ability.effect == "Wild Card" then
                for _, s in ipairs(SUITS) do deck_suit_counts[s] = deck_suit_counts[s] + 1 end
            elseif dc.base.suit and deck_suit_counts[dc.base.suit] then
                deck_suit_counts[dc.base.suit] = deck_suit_counts[dc.base.suit] + 1
            end
        end
    end

    for _, cand in ipairs(candidates) do
        -- On The Serpent, ANY discard draws exactly 3 cards!
        local k = is_serpent and math.min(3, deck_n) or math.min(#cand.discards, deck_n)
        local total_ev, wins, upside_wins, max_seen = 0, 0, 0, 0
        local total_clear, total_clear2 = 0, 0
        local purple_count, hit_road_jacks, castle_matches, mail_matches = 0, 0, 0, 0

        for _, dc in ipairs(cand.discards) do
            if dc.facing ~= "back" then
                if dc.seal == "Purple" then purple_count = purple_count + 1 end
                if jinfo.has_hit_the_road and dc.base and dc.base.id == 11 then hit_road_jacks = hit_road_jacks + 1 end
                if jinfo.has_castle and castle_suit and dc.base and dc.base.suit == castle_suit then castle_matches = castle_matches + 1 end
                if jinfo.has_mail and mail_id and dc.base and dc.base.id == mail_id then mail_matches = mail_matches + 1 end
            end
        end

        local kept_fds = {}
        if has_hand_fd then
            for _, kc in ipairs(cand.keeps) do
                if kc.facing == "back" then kept_fds[#kept_fds + 1] = kc end
            end
        end

        for _ = 1, SAMPLES do
            local sim_hand = {}
            local used = {}
            local assign = (#kept_fds > 0 and pools) and sample_fair_hidden_map(kept_fds, pools, used) or nil
            for i, kc in ipairs(cand.keeps) do
                sim_hand[i] = (assign and assign[kc]) or kc
            end

            local drawn = 0
            local idx = 1
            while drawn < k and idx <= pool_n do
                local r = Engine.random(idx, pool_n)
                pool[idx], pool[r] = pool[r], pool[idx]
                local picked = pool[idx]
                idx = idx + 1
                if not used[picked] then
                    used[picked] = true
                    sim_hand[#sim_hand + 1] = picked
                    drawn = drawn + 1
                end
            end

            -- Pass allow_face_down = true + shared FastSim env/card cache (50x faster!)
            local sim_res = Engine.find_best_play(sim_hand, jokers_order, true, jinfo, needed, hands_left, next_discards_left, false, true, env_cache, card_cache)
            local score = sim_res and sim_res.ev or 0
            local min_score = sim_res and sim_res.min or 0
            local max_score = sim_res and sim_res.max or score

            if hit_road_jacks > 0 then
                local htr = jinfo.by_key["j_hit_the_road"]
                local cur_xm = (htr and htr.ability and tonumber(htr.ability.x_mult)) or 1
                local mult_factor = (cur_xm + 0.5 * hit_road_jacks) / math.max(1, cur_xm)
                score = score * mult_factor
                min_score = min_score * mult_factor
                max_score = max_score * mult_factor
            end

            total_ev = total_ev + score
            local sample_win = (min_score >= needed)
            local sample_upside = (max_score >= needed)
            if outlook then
                -- Apples-to-apples clear_p on the same 1-step outlook scale as play_p (no discard bias!)
                local v = Engine.outlook_p(outlook, needed - score, hands_left - 1, next_discards_left)
                if next_discards_left > 0 then
                    local again = Engine.outlook_p(outlook, needed, hands_left, next_discards_left - 1)
                    if again > v then v = again end
                end
                total_clear = total_clear + v
                local v_rank = v
                if next_discards_left > 0 and not sample_win and idx <= pool_n then
                    -- True 2-step discard rollout used to rank WHICH discard keep-set is best!
                    local cands2 = generate_discard_candidates(sim_hand, max_discard, jinfo, true)
                    local c2 = cands2[1]
                    if c2 and #c2.discards > 0 then
                        local k2 = is_serpent and math.min(3, pool_n - idx + 1) or math.min(#c2.discards, pool_n - idx + 1)
                        if k2 > 0 then
                            local sim_hand2 = {}
                            for i2, kc2 in ipairs(c2.keeps) do sim_hand2[i2] = kc2 end
                            local drawn2, idx2 = 0, idx
                            while drawn2 < k2 and idx2 <= pool_n do
                                local r2 = Engine.random(idx2, pool_n)
                                pool[idx2], pool[r2] = pool[r2], pool[idx2]
                                local p2 = pool[idx2]
                                idx2 = idx2 + 1
                                if not used[p2] then
                                    sim_hand2[#sim_hand2 + 1] = p2
                                    drawn2 = drawn2 + 1
                                end
                            end
                            local res2 = Engine.find_best_play(sim_hand2, jokers_order, true, jinfo, needed, hands_left, math.max(0, next_discards_left - 1), false, true, env_cache, card_cache)
                            local score2 = res2 and res2.ev or 0
                            local min2 = res2 and res2.min or 0
                            local max2 = res2 and res2.max or score2
                            if max2 > max_seen then max_seen = max2 end
                            if min2 >= needed then sample_win = true end
                            if max2 >= needed then sample_upside = true end
                            local v2 = Engine.outlook_p(outlook, needed - score2, hands_left - 1, math.max(0, next_discards_left - 1))
                            if v2 > v_rank then v_rank = v2 end
                        end
                    end
                end
                total_clear2 = total_clear2 + v_rank
            elseif is_fatal_hand and next_discards_left > 0 and not sample_win and idx <= pool_n then
                -- Fatal final hand with 2+ discards: check 2-step rollout for exact rescue win odds
                local cands2 = generate_discard_candidates(sim_hand, max_discard, jinfo, true)
                local c2 = cands2[1]
                if c2 and #c2.discards > 0 then
                    local k2 = is_serpent and math.min(3, pool_n - idx + 1) or math.min(#c2.discards, pool_n - idx + 1)
                    if k2 > 0 then
                        local sim_hand2 = {}
                        for i2, kc2 in ipairs(c2.keeps) do sim_hand2[i2] = kc2 end
                        local drawn2, idx2 = 0, idx
                        while drawn2 < k2 and idx2 <= pool_n do
                            local r2 = Engine.random(idx2, pool_n)
                            pool[idx2], pool[r2] = pool[r2], pool[idx2]
                            local p2 = pool[idx2]
                            idx2 = idx2 + 1
                            if not used[p2] then
                                sim_hand2[#sim_hand2 + 1] = p2
                                drawn2 = drawn2 + 1
                            end
                        end
                        local res2 = Engine.find_best_play(sim_hand2, jokers_order, true, jinfo, needed, hands_left, math.max(0, next_discards_left - 1), false, true, env_cache, card_cache)
                        if res2 then
                            if (res2.max or 0) > max_seen then max_seen = res2.max end
                            if (res2.min or 0) >= needed then sample_win = true end
                            if (res2.max or 0) >= needed then sample_upside = true end
                        end
                    end
                end
            end
            if max_score > max_seen then max_seen = max_score end
            if sample_win then wins = wins + 1 end
            if sample_upside then upside_wins = upside_wins + 1 end
        end
        Engine.maybe_yield()

        local avg_ev = total_ev / SAMPLES
        local win_rate = wins / SAMPLES
        local upside_win_rate = upside_wins / SAMPLES

        -- Multi-discard Expectimax: with 2+ discards left, cumulative win/hit odds across remaining discards!
        local multi_win_rate = win_rate
        if discards_left >= 2 and win_rate > 0 and win_rate < 0.99 then
            multi_win_rate = 1 - ((1 - win_rate) ^ math.min(3, discards_left))
        end
        -- Exact hypergeometric flush-draw credit when holding 3-4 of a suit with 2+ discards left
        local multi_draw_bonus = 0
        if discards_left >= 2 and cand.label and cand.label:find("flush draw") then
            for _, s in ipairs(SUITS) do
                if cand.label:find(s) then
                    local held_s = 0
                    for _, kc in ipairs(cand.keeps) do
                        if kc.facing ~= "back" and kc.base and (kc.base.suit == s or (kc.ability and kc.ability.effect == "Wild Card")) then
                            held_s = held_s + 1
                        end
                    end
                    local need_s = (jinfo.has_four_fingers and 4 or 5) - held_s
                    if need_s >= 1 and need_s <= 2 then
                        local total_draws = math.min(pool_n, k * math.min(3, discards_left))
                        local p_multi = hypergeom_at_least(pool_n, deck_suit_counts[s] or 0, total_draws, need_s)
                        if p_multi >= 0.72 then multi_draw_bonus = 0.10 end
                    end
                end
            end
        end

        local joker_bonus = (cand.extra_bonus or 0) + multi_draw_bonus
            + 0.14 * purple_count + 0.08 * mail_matches + 0.04 * castle_matches
            + (jinfo.has_yorick and 0.02 * k or 0)

        local clear_p = outlook and (total_clear / SAMPLES) or nil
        local clear_p2 = outlook and (total_clear2 / SAMPLES) or nil
        local rank_metric
        if is_fatal_hand and Config.fatal_rank_v2 == true then
            -- win_rate already follows up with a second discard, so it is the chance of winning with the
            -- discards left; compounding it again (multi_win_rate) saturates every option near 100%
            rank_metric = win_rate * 1e15 + upside_win_rate * 1e12 + max_seen * 10 + avg_ev
        elseif is_fatal_hand then
            rank_metric = multi_win_rate * 1e15 + win_rate * 1e13 + upside_win_rate * 1e11 + max_seen * 10 + avg_ev
        elseif clear_p2 then
            -- Use 2-step rollout clear_p2 to rank discard candidates against each other (in 4% steps),
            -- while keeping 1-step clear_p for apples-to-apples comparison against play_p!
            rank_metric = math.floor(clear_p2 * 25 + 0.5) * 1e13 + avg_ev * (1 + joker_bonus)
        else
            rank_metric = avg_ev * (1 + 0.35 * multi_win_rate) * (1 + joker_bonus)
        end

        if not best_disc or rank_metric > best_disc.rank_metric then
            best_disc = {
                discards = cand.discards, keeps = cand.keeps, label = cand.label,
                avg_ev = avg_ev, win_rate = win_rate, multi_win_rate = multi_win_rate,
                upside_win_rate = upside_win_rate, max_seen = max_seen, clear_p = clear_p,
                purple_count = purple_count, joker_bonus = joker_bonus, rank_metric = rank_metric,
            }
        end
    end

    return best_disc
end

-- Lean Play-as-Discard ("DIG PLAY") evaluator (FastSim 20-sample + shared cache!)
function Engine.evaluate_dig_play(hand_cards, best_play, jokers_order, jinfo, needed, hands_left)
    if hands_left < 2 then return nil end
    if not G.deck or not G.deck.cards or #G.deck.cards == 0 then return nil end
    local blind_name = G.GAME and G.GAME.blind and not G.GAME.blind.disabled and G.GAME.blind.name or ""
    if blind_name == "The Mouth" or blind_name == "The Needle" then return nil end

    local deck = G.deck.cards
    local deck_n = #deck
    local max_select = math.min((G.hand and G.hand.config and G.hand.config.highlighted_limit) or 5, #hand_cards)
    if max_select < 1 then return nil end

    local candidates = generate_discard_candidates(hand_cards, max_select, jinfo, false)
    if #candidates == 0 then return nil end

    local has_hand_fd = false
    for _, c in ipairs(hand_cards) do
        if c.facing == "back" then has_hand_fd = true; break end
    end
    local pools = has_hand_fd and build_fair_unseen_pools(hand_cards, jinfo) or nil
    local draw_source = (pools and #pools.unseen_all > 0) and pools.unseen_all or deck
    local pool = {}
    for i = 1, #draw_source do pool[i] = draw_source[i] end
    local pool_n = #pool

    local SAMPLES = FastSim and 20 or 8
    local env_cache = FastSim and FastSim.make_env(jokers_order, nil, false) or nil
    -- Model next hand's exact hands_left (unlocks Dusk 2x & Acrobat 3x when hands_left - 1 == 1!)
    local next_env = (FastSim and (hands_left - 1 == 1) and jinfo and (jinfo.by_key["j_dusk"] or jinfo.by_key["j_acrobat"]))
        and FastSim.make_env(jokers_order, nil, false, nil, 1) or env_cache
    local card_cache = {}
    local best_dig = nil
    local min_dig_cards = (blind_name == "The Serpent") and 1 or 3
    for idx = 1, math.min(#candidates, 4) do
        local cand = candidates[idx]
        if #cand.discards >= min_dig_cards then
            local cand_has_fd = false
            for _, c in ipairs(cand.discards) do if c.facing == "back" then cand_has_fd = true; break end end
            local junk_res = (cand_has_fd and pools)
                and simulate_fair_play_with_hidden(cand.discards, hand_cards, jokers_order, pools, nil, false, env_cache, card_cache)
                or (FastSim and Engine.simulate_fast(cand.discards, hand_cards, jokers_order, false, nil, false, env_cache, card_cache) or Engine.simulate(cand.discards, hand_cards, jokers_order, false))
            if junk_res and scaling_reset_penalty(junk_res, jinfo, needed, hands_left) == 0 then
                local k = (blind_name == "The Serpent") and math.min(3, deck_n) or math.min(#cand.discards, deck_n)
                local rem_needed = math.max(0, needed - junk_res.min)
                local total_next_ev, wins = 0, 0
                local kept_fds = {}
                if has_hand_fd then
                    for _, kc in ipairs(cand.keeps) do
                        if kc.facing == "back" then kept_fds[#kept_fds + 1] = kc end
                    end
                end
                for _ = 1, SAMPLES do
                    local sim_hand = {}
                    local used = {}
                    local assign = (#kept_fds > 0 and pools) and sample_fair_hidden_map(kept_fds, pools, used) or nil
                    for i, kc in ipairs(cand.keeps) do
                        sim_hand[i] = (assign and assign[kc]) or kc
                    end
                    local drawn, p_idx = 0, 1
                    while drawn < k and p_idx <= pool_n do
                        local r = Engine.random(p_idx, pool_n)
                        pool[p_idx], pool[r] = pool[r], pool[p_idx]
                        local picked = pool[p_idx]
                        p_idx = p_idx + 1
                        if not used[picked] then
                            used[picked] = true
                            sim_hand[#sim_hand + 1] = picked
                            drawn = drawn + 1
                        end
                    end
                    local next_res = Engine.find_best_play(sim_hand, jokers_order, true, jinfo, rem_needed, hands_left - 1, nil, false, true, next_env, card_cache)
                    total_next_ev = total_next_ev + (next_res and next_res.ev or 0)
                    if next_res and next_res.min >= rem_needed then wins = wins + 1 end
                end
                local avg_next = total_next_ev / SAMPLES
                local total_2hand = junk_res.ev + avg_next
                local win_rate = wins / SAMPLES
                local metric = total_2hand * (1 + 0.25 * win_rate)
                if not best_dig or metric > best_dig.metric then
                    best_dig = {
                        cards = cand.discards, keeps = cand.keeps, label = cand.label,
                        junk_score = junk_res.ev, next_ev = avg_next,
                        total_2hand = total_2hand, win_rate = win_rate, metric = metric,
                    }
                end
            end
        end
    end

    return best_dig
end

-- Master hand analysis entry point
function Engine.analyze()
    if not G or not G.hand or not G.hand.cards or #G.hand.cards == 0 then return nil end
    if not FastSim and (not DV or not DV.SIM or not DV.SIM.run) then
        return { error = "No scoring simulator loaded" }
    end

    local hand_cards = G.hand.cards
    local current_jokers = (G.jokers and G.jokers.cards) or {}
    local jinfo = Engine.get_joker_info(current_jokers)

    local blind_chips = (G.GAME and G.GAME.blind and tonumber(G.GAME.blind.chips)) or 0
    local current_chips = (G.GAME and tonumber(G.GAME.chips)) or 0
    local needed = math.max(0, blind_chips - current_chips)
    local hands_left = (G.GAME and G.GAME.current_round and G.GAME.current_round.hands_left) or 1
    local discards_left = (G.GAME and G.GAME.current_round and G.GAME.current_round.discards_left) or 0
    local discards_used = (G.GAME and G.GAME.current_round and G.GAME.current_round.discards_used) or 0

    -- 1. Best play with current Joker order (FastSim exhaustive <=218 subsets + DV.SIM Top-3 verify!)
    local best_play = Engine.find_best_play(hand_cards, current_jokers, false, jinfo, needed, hands_left)
    if not best_play then return nil end

    -- 2. Optimize Joker order (skip peeking if best_play contains face-down cards)
    local joker_opt = nil
    local eval_jokers = current_jokers
    if not best_play.has_face_down then
        joker_opt = Engine.optimize_jokers(best_play.cards, hand_cards, current_jokers)
        if joker_opt then
            eval_jokers = joker_opt.order
            local re_play = Engine.find_best_play(hand_cards, eval_jokers, true, jinfo, needed, hands_left)
            if re_play and (re_play.ev > best_play.ev + 0.5 or (re_play.min >= needed and best_play.min < needed)) then
                best_play = re_play
                joker_opt.score = re_play
                joker_opt.gain = re_play.ev - joker_opt.base_score.ev
            end
        end
    end

    -- 3. Optimize played card order (skip if best_play contains face-down cards)
    local card_opt = nil
    if not best_play.has_face_down then
        card_opt = Engine.optimize_card_order(best_play.cards, hand_cards, eval_jokers, jinfo)
        if card_opt then
            best_play.ordered_cards = card_opt.order
            best_play.card_order_gain = card_opt.gain
            best_play.min = card_opt.score.min
            best_play.max = card_opt.score.max
            best_play.ev = card_opt.score.ev
        end
    end

    -- 4. Evaluate discards if needed (40-60 FastSim samples + multi-discard hypergeometric expectimax!)
    local beats_blind = needed > 0 and best_play.min >= needed
    local mouth_tip = nil
    local mouth_lock_p = nil
    do
        local bl = G.GAME and G.GAME.blind
        if bl and not bl.disabled and bl.name == "The Mouth" and not bl.only_hand and not beats_blind and hands_left >= 2
            and Config.mouth_plan ~= false and not best_play.has_face_down then
            local plan = Engine.plan_mouth(hand_cards, eval_jokers, jinfo, needed, hands_left, discards_left)
            if plan then
                local cur = plan[best_play.hand_name]
                local best_name, best_entry = nil, nil
                for _, name in ipairs({ "Flush Five", "Flush House", "Five of a Kind", "Straight Flush", "Four of a Kind", "Full House", "Flush", "Straight", "Three of a Kind", "Two Pair", "Pair", "High Card" }) do
                    local e = plan[name]
                    if e and (not best_entry or e.value > best_entry.value) then best_name, best_entry = name, e end
                end
                if best_entry and best_name ~= best_play.hand_name and best_entry.value >= ((cur and cur.value) or 0) + 0.05 then
                    mouth_tip = string.format("The Mouth: lock in %s (~%d%% to clear, vs ~%d%% opening with %s)", best_name,
                        math.floor(best_entry.p * 100 + 0.5), math.floor(((cur and cur.p) or 0) * 100 + 0.5), best_play.hand_name)
                    local res = best_entry.res
                    local cards = {}
                    for i, c in ipairs(best_entry.cards) do cards[i] = c end
                    table.sort(cards, function(a, b) return ((a.T and a.T.x) or 0) < ((b.T and b.T.x) or 0) end)
                    res.cards = cards
                    res.face_down_count = best_play.face_down_count
                    best_play = res
                    card_opt = nil
                end
                -- True clear probability if we PLAY now on Hand 1 of The Mouth (locking the round to best_play.hand_name!)
                -- so evaluate_discards knows to discard for a Straight/Flush instead of locking Two Pair!
                if plan[best_play.hand_name] then
                    mouth_lock_p = plan[best_play.hand_name].p
                end
            end
        elseif bl and not bl.disabled and bl.name == "The Eye" and not beats_blind and hands_left >= 2
            and Config.eye_plan ~= false and not best_play.has_face_down then
            local plan = Engine.plan_eye(hand_cards, eval_jokers, jinfo, needed, hands_left, discards_left)
            if plan then
                local cur = plan[best_play.hand_name]
                local best_name, best_entry = nil, nil
                for _, name in ipairs({ "Flush Five", "Flush House", "Five of a Kind", "Straight Flush", "Four of a Kind", "Full House", "Flush", "Straight", "Three of a Kind", "Two Pair", "Pair", "High Card" }) do
                    local e = plan[name]
                    if e and (not best_entry or e.value > best_entry.value) then best_name, best_entry = name, e end
                end
                if best_entry and best_name ~= best_play.hand_name and best_entry.value >= ((cur and cur.value) or 0) + 0.06 then
                    mouth_tip = string.format("The Eye: play %s first (~%d%% to clear, saving other types)", best_name,
                        math.floor(best_entry.p * 100 + 0.5))
                    local res = best_entry.res
                    local cards = {}
                    for i, c in ipairs(best_entry.cards) do cards[i] = c end
                    table.sort(cards, function(a, b) return ((a.T and a.T.x) or 0) < ((b.T and b.T.x) or 0) end)
                    res.cards = cards
                    res.face_down_count = best_play.face_down_count
                    best_play = res
                    card_opt = nil
                end
            end
        end
    end
    local best_discard = nil
    local outlook, play_p = nil, nil
    if not beats_blind and hands_left >= 2 and Config.round_solver ~= false then
        outlook = Engine.build_outlook(eval_jokers, jinfo, needed, hands_left, discards_left)
        if outlook then play_p = Engine.outlook_p(outlook, needed - best_play.ev, hands_left - 1, discards_left) end
        if mouth_lock_p ~= nil and play_p ~= nil then
            play_p = math.min(play_p, mouth_lock_p)
        end
    end
    if not beats_blind and discards_left > 0 then
        best_discard = Engine.evaluate_discards(hand_cards, best_play, eval_jokers, jinfo, needed, hands_left, discards_left, outlook)
    end

    -- 5. Evaluate Dig Play when out of discards or protecting discards
    local best_dig = nil
    local blind_name = (G.GAME and G.GAME.blind and not G.GAME.blind.disabled and G.GAME.blind.name) or ""
    local protect_discards = (jinfo.has_delayed_grat and discards_used == 0) or jinfo.has_green_joker or jinfo.has_banner
    local pace = needed / math.max(1, hands_left)
    if not beats_blind and hands_left >= 2 and blind_name ~= "The Hook"
        and (discards_left == 0 or protect_discards) and best_play.ev < pace * 0.85 then
        best_dig = Engine.evaluate_dig_play(hand_cards, best_play, eval_jokers, jinfo, needed, hands_left)
    end

    -- 5b. Boss Blind tactical tips & actionable Boss sells (Luchador disable, Verdant Leaf un-debuff!)
    local boss_tip = mouth_tip
    local boss_sell = nil
    if not beats_blind and blind_name ~= "" then
        local cur_clear = math.max(play_p or 0, (best_discard and best_discard.clear_p) or 0)
        local threatened = (play_p ~= nil) and (cur_clear < 0.72) or (best_play.ev * hands_left < needed * 1.15)
        local luch = jinfo.by_key["j_luchador"]
        if luch and not (luch.ability and luch.ability.eternal) and G.GAME.blind and G.GAME.blind.boss and not G.GAME.blind.disabled then
            boss_tip = "Luchador: Sell to disable " .. blind_name .. "!"
            if threatened or hands_left <= 1 then
                boss_sell = luch
            end
        elseif blind_name == "Verdant Leaf" and not (G.GAME.blind and G.GAME.blind.disabled) and #eval_jokers >= 1 then
            local best_sell, best_un_ev = nil, best_play.ev
            for _, j in ipairs(eval_jokers) do
                if not (j.ability and j.ability.eternal) then
                    local without = {}
                    for _, o in ipairs(eval_jokers) do if o ~= j then without[#without + 1] = o end end
                    local saved_deb = {}
                    Engine.push_no_yield()
                    for _, hc in ipairs(hand_cards) do saved_deb[hc] = hc.debuff; hc.debuff = false end
                    local winfo = Engine.get_joker_info(without)
                    local ok_sim, r = pcall(Engine.find_best_play, hand_cards, without, true, winfo, needed, hands_left, discards_left, false, true)
                    for hc, d in pairs(saved_deb) do hc.debuff = d end
                    Engine.pop_no_yield()
                    if ok_sim and r and r.ev > best_un_ev * 1.25 then
                        best_un_ev = r.ev
                        best_sell = j
                    end
                end
            end
            if best_sell then
                local jn = (best_sell.ability and best_sell.ability.name) or (best_sell.config and best_sell.config.center and best_sell.config.center.name) or "Joker"
                boss_tip = string.format("Verdant Leaf: Sell %s -> un-debuffs hand (~%s)!", jn, Engine.format_num(best_un_ev))
                if (threatened or hands_left <= 1) and best_un_ev > best_play.ev * 1.35 then
                    boss_sell = best_sell
                end
            end
        elseif blind_name == "Crimson Heart" and hands_left >= 2 then
            for _, j in ipairs(eval_jokers) do
                if j.debuff then
                    local jn = (j.ability and j.ability.name) or (j.config and j.config.center and j.config.center.name) or "Joker"
                    boss_tip = "Crimson Heart disabled " .. jn .. " (next hand rotates it)"
                    break
                end
            end
        end
    end

    -- 6. Decision logic (including Safe-to-Farm Pre-Win Engine!)
    local action, reason = "PLAY", ""
    local farm_rec = nil

    if beats_blind then
        farm_rec = evaluate_safe_farm(hand_cards, best_play, eval_jokers, jinfo, needed, hands_left, discards_left, discards_used)
        if farm_rec then
            action = (farm_rec.kind == "DISCARD") and "FARM_DISCARD" or "FARM_PLAY"
            reason = farm_rec.label
        else
            action = "PLAY"
            if best_play.conservation_tags and #best_play.conservation_tags > 0 then
                reason = "Beats blind! (" .. table.concat(best_play.conservation_tags, ", ") .. ")"
            else
                reason = "Beats blind!"
            end
        end
    else
        local discard_ev_threshold = 1.25
        local discard_behind_threshold = 1.12
        if blind_name == "The Hook" then
            discard_ev_threshold = 1.12; discard_behind_threshold = 1.04
        elseif blind_name == "The Serpent" then
            discard_ev_threshold = 1.12; discard_behind_threshold = 1.02
        end
        if jinfo.has_green_joker then discard_ev_threshold = math.max(discard_ev_threshold, 1.40); discard_behind_threshold = math.max(discard_behind_threshold, 1.25) end
        if jinfo.has_delayed_grat and discards_used == 0 then
            discard_ev_threshold = math.max(discard_ev_threshold, 1.45)
            discard_behind_threshold = math.max(discard_behind_threshold, 1.25)
        end
        if (G.GAME and G.GAME.modifiers and tonumber(G.GAME.modifiers.money_per_discard) or 0) >= 1 then
            -- Green Deck pays $1 per unused discard: slightly higher bar for marginal discards
            discard_ev_threshold = math.max(discard_ev_threshold, 1.32)
        end

        local want_discard, discard_reason = false, ""
        -- Round solver: compare the chance of clearing the blind after discarding vs after playing now.
        -- Small differences are within sampling noise and fall through to the rules below.
        local solver_says_play = false
        if play_p and discards_left > 0 and best_discard and best_discard.clear_p then
            local dp = best_discard.clear_p
            if dp >= play_p + 0.04 then
                want_discard = true
                discard_reason = string.format("%s (%d%% vs %d%% to clear)", best_discard.label,
                    math.floor(dp * 100 + 0.5), math.floor(play_p * 100 + 0.5))
            elseif play_p >= dp + 0.10 then
                -- Playing has to be clearly better before it overrides the usual rules: a discard costs
                -- nothing, while a played hand is one of only a few chances to score
                solver_says_play = true
            end
        end
        if not want_discard and not solver_says_play and discards_left > 0 and best_discard then
            local gain_ratio = best_play.ev > 0 and (best_discard.avg_ev / best_play.ev) or 99
            local eff_win_rate = best_discard.multi_win_rate or best_discard.win_rate or 0
            if hands_left <= 1 and best_play.max < needed then
                want_discard = true
                if eff_win_rate > 0 then
                    discard_reason = string.format("MUST DIG: %s (~%d%% win!)", best_discard.label, math.floor(eff_win_rate * 100 + 0.5))
                elseif (best_discard.upside_win_rate or 0) > 0 then
                    discard_reason = string.format("MUST DIG: %s (upside wins!)", best_discard.label)
                else
                    discard_reason = string.format("MUST DIG: %s (playing loses!)", best_discard.label)
                end
            elseif hands_left <= 1 and best_play.min < needed and (eff_win_rate >= 0.25 or gain_ratio >= 1.05) then
                want_discard = true
                discard_reason = string.format("%s (~%d%% safe win)", best_discard.label, math.floor(eff_win_rate * 100 + 0.5))
            elseif eff_win_rate >= 0.45 and best_discard.avg_ev > best_play.ev * 1.06 then
                want_discard = true
                discard_reason = string.format("%s (~%d%% win)", best_discard.label, math.floor(eff_win_rate * 100 + 0.5))
            elseif gain_ratio >= discard_ev_threshold then
                want_discard = true
                discard_reason = string.format("%s (+%d%% EV)", best_discard.label, math.floor((gain_ratio - 1) * 100 + 0.5))
            elseif best_play.ev < pace * 0.85 and gain_ratio >= discard_behind_threshold then
                want_discard = true
                discard_reason = string.format("%s (behind pace)", best_discard.label)
            elseif not protect_discards and best_play.ev < pace * 0.65 and (eff_win_rate >= 0.18 or gain_ratio >= 1.05) then
                want_discard = true
                discard_reason = string.format("%s (far behind pace)", best_discard.label)
            elseif (best_discard.joker_bonus or 0) >= 0.20 and gain_ratio >= 0.95 then
                want_discard = true
                discard_reason = best_discard.label
            end
        end

        local want_dig = false
        if not want_discard and best_dig then
            if best_dig.next_ev >= best_play.ev * 1.65 and best_dig.total_2hand >= best_play.ev * 2.0 then
                want_dig = true
            end
        end

        -- Hand-1 DNA Power Copy (even before beats_blind): DNA adds copies directly into your HAND & DECK!
        -- With Blueprint/Brainstorm + Baron/Steel King, copying on Hand 1 expands hand size by +2/+3 Steel Kings
        -- (5x-130x Hand 2 score!), and in safe rounds it prints permanent Red Seal / Poly / Glass / Steel copies!
        local dna_pre_copy = nil
        local hp_now = (G.GAME and G.GAME.current_round and G.GAME.current_round.hands_played) or 0
        if not want_discard and Config.safe_farm and jinfo.has_dna and hp_now == 0 and hands_left >= 2
            and not best_play.has_face_down
            and blind_name ~= "The Mouth" and blind_name ~= "The Eye" and blind_name ~= "The Needle"
            and blind_name ~= "The Psychic" and blind_name ~= "The Hook" and blind_name ~= "The Arm" then
            local best_god, best_gs = nil, 44
            for _, c in ipairs(hand_cards) do
                if c.facing ~= "back" and not c.debuff then
                    local gs = 0
                    local eff = c.ability and c.ability.effect
                    local rid = c.base and c.base.id or 0
                    if c.seal == "Red" then gs = gs + 45
                    elseif c.seal == "Blue" then gs = gs + 35 end
                    if c.edition and c.edition.polychrome then gs = gs + 40 end
                    if eff == "Steel Card" then gs = gs + 28 + ((jinfo.has_baron and rid == 13) and 35 or 0)
                    elseif eff == "Glass Card" then gs = gs + 26 + ((rid == 12 or rid == 13) and (jinfo.by_key["j_triboulet"] or jinfo.by_key["j_photograph"] or jinfo.by_key["j_sock_and_buskin"]) and 24 or 0)
                    elseif eff == "Gold Card" and jinfo.has_mime then gs = gs + 22 end
                    if jinfo.has_baron and rid == 13 then gs = gs + 20 end
                    if gs > best_gs then best_gs = gs; best_god = c end
                end
            end
            if best_god then
                local has_copy_j = jinfo.has_blueprint or jinfo.has_brainstorm
                local safe_after = outlook and (Engine.outlook_p(outlook, needed, hands_left - 1, discards_left) >= 0.85)
                local baron_hand_boost = has_copy_j and (jinfo.has_baron or jinfo.has_mime)
                    and ((best_god.ability and best_god.ability.effect == "Steel Card") or (jinfo.has_baron and best_god.base and best_god.base.id == 13))
                if safe_after or baron_hand_boost then
                    dna_pre_copy = {
                        kind = "PLAY", cards = { best_god }, prio = 97,
                        label = "DNA: Copy " .. Engine.format_cards({ best_god }) .. (has_copy_j and " (2x+ to hand!)" or " (to hand!)"),
                        note = baron_hand_boost and "Expands hand size with Steel/King copies!" or "Safe Hand-1 deck copy",
                        bp_target_key = "j_dna",
                    }
                end
            end
        end

        if dna_pre_copy then
            farm_rec = dna_pre_copy
            action = "FARM_PLAY"; reason = dna_pre_copy.label
        elseif want_discard then
            action = "DISCARD"; reason = discard_reason
        elseif want_dig then
            action = "DIG_PLAY"; reason = string.format("Keep %s -> next EV ~%s", best_dig.label, Engine.format_num(best_dig.next_ev))
        else
            action = "PLAY"
            if best_play.scaling_warn then reason = "Caution: " .. best_play.scaling_warn
            elseif discards_left == 0 then reason = "No discards left"
            elseif jinfo.has_delayed_grat and discards_used == 0 and best_play.ev >= pace * 0.85 then reason = "Save discards (Delayed Grat)"
            elseif jinfo.has_green_joker and best_play.ev >= pace * 0.85 then reason = "Save Mult (Green Joker)"
            elseif best_play.ev >= pace then reason = "On pace - save discard"
            else reason = "Hold - discard low EV" end
            if solver_says_play and best_discard and best_discard.clear_p then
                reason = string.format("Play now (%d%% vs %d%% to clear)", math.floor(play_p * 100 + 0.5),
                    math.floor(best_discard.clear_p * 100 + 0.5))
            end
        end
    end

    -- 6b. Dump unwanted cards with the play. When this hand will not finish the blind, cards played
    -- alongside it are replaced from the deck for free, so add the cards we would have discarded as long
    -- as the simulated score, hand type and money are unchanged.
    local upcoming_boss = G and G.GAME and G.GAME.round_resets and G.GAME.round_resets.blind_choices and G.GAME.round_resets.blind_choices.Boss
    local pillar_prep = (upcoming_boss == "bl_pillar") and (blind_name == "Small Blind" or blind_name == "Big Blind")
    if action == "PLAY" and not beats_blind and hands_left >= 2 and Config.dump_junk ~= false
        and not best_play.has_face_down and blind_name ~= "The Tooth" and blind_name ~= "The Serpent" and not pillar_prep then
        local max_select = math.min((G.hand and G.hand.config and G.hand.config.highlighted_limit) or 5, #hand_cards)
        if #best_play.cards < max_select and G.deck and G.deck.cards and #G.deck.cards > 0 then
            local junk_src = best_discard and best_discard.discards
            if not junk_src then
                local cands = generate_discard_candidates(hand_cards, max_select, jinfo, true)
                junk_src = cands[1] and cands[1].discards
            end
            if junk_src then
                local in_play = {}
                for _, c in ipairs(best_play.cards) do in_play[c] = true end
                local junk = {}
                for _, c in ipairs(junk_src) do
                    if not in_play[c] and c.facing ~= "back" then junk[#junk + 1] = c end
                end
                table.sort(junk, function(a, b) return card_hold_value(a, jinfo) < card_hold_value(b, jinfo) end)
                local cards, dumped = {}, {}
                for i, c in ipairs(best_play.cards) do cards[i] = c end
                local dump_cap = (jinfo.has_square and #cards <= 4) and math.min(4, max_select) or max_select
                for _, j in ipairs(junk) do
                    if #cards >= dump_cap then break end
                    cards[#cards + 1] = j
                    local r = Engine.simulate(cards, hand_cards, eval_jokers, false)
                    local bus_safe = not (jinfo.by_key["j_ride_the_bus"] and r and r.face_scored and not best_play.face_scored)
                    if r and bus_safe and r.hand_name == best_play.hand_name and r.ev >= best_play.ev - 0.5 and r.min >= best_play.min - 0.5
                        and (r.dollars or 0) >= (best_play.dollars or 0) - 0.01 then
                        dumped[#dumped + 1] = j
                    else
                        cards[#cards] = nil
                    end
                end
                if #dumped > 0 then
                    best_play.cards = cards
                    best_play.dumped = dumped
                    if best_play.ordered_cards then
                        local ordered = {}
                        for i, c in ipairs(best_play.ordered_cards) do ordered[i] = c end
                        for _, c in ipairs(dumped) do ordered[#ordered + 1] = c end
                        best_play.ordered_cards = ordered
                    end
                end
            end
        end
    end

    -- 7. Blueprint / Brainstorm Phase Micro-Swapping!
    local bp_micro_note = nil
    if Config.bp_micro and (jinfo.has_blueprint or jinfo.has_brainstorm) then
        local target_j, phase_label = nil, nil
        if action == "FARM_DISCARD" and farm_rec and farm_rec.bp_target_key then
            target_j = jinfo.by_key[farm_rec.bp_target_key]
            phase_label = (farm_rec.bp_target_key == "j_burnt") and "BP->Burnt (2x Lv!)" or "BP->Mail-In (2x $!)"
        elseif action == "FARM_PLAY" and farm_rec and farm_rec.bp_target_key then
            target_j = jinfo.by_key[farm_rec.bp_target_key]
            phase_label = "BP->DNA (2x copies!)"
        elseif action == "DISCARD" and best_discard then
            local mail_hits = 0
            if jinfo.has_mail and G.GAME and G.GAME.current_round and G.GAME.current_round.mail_card then
                local mid = G.GAME.current_round.mail_card.id
                for _, dc in ipairs(best_discard.discards or {}) do
                    if dc.facing ~= "back" and dc.base and dc.base.id == mid and not (dc.ability and dc.ability.effect == "Stone Card") then
                        mail_hits = mail_hits + 1
                    end
                end
            end
            if jinfo.has_mail and mail_hits >= 2 then
                target_j = jinfo.by_key["j_mail"]; phase_label = "BP->Mail-In (2x $!)"
            elseif jinfo.has_burnt and discards_used == 0 then
                target_j = jinfo.by_key["j_burnt"]; phase_label = "BP->Burnt (2x Lv!)"
            elseif jinfo.has_mail and mail_hits >= 1 then
                target_j = jinfo.by_key["j_mail"]; phase_label = "BP->Mail-In (2x $!)"
            end
        elseif action == "PLAY" and beats_blind and (jinfo.has_mime or jinfo.by_key["j_reserved_parking"]) then
            -- End-of-round winning hand: copy Mime (or Reserved Parking) for 2x-3x Gold Cards, Blue Seals & Parking cash if it STILL wins!
            local played_set = {}
            for _, c in ipairs(best_play.cards) do played_set[c] = true end
            local has_gold_or_blue, held_faces = false, 0
            for _, c in ipairs(hand_cards) do
                if not played_set[c] and not c.debuff then
                    if c.seal == "Blue" or (c.ability and c.ability.effect == "Gold Card") then
                        has_gold_or_blue = true
                    end
                    if is_face_card(c, jinfo) then held_faces = held_faces + 1 end
                end
            end
            local eor_target, eor_label = nil, nil
            if jinfo.has_mime and (has_gold_or_blue or (jinfo.by_key["j_reserved_parking"] and held_faces >= 2)) then
                eor_target = jinfo.by_key["j_mime"]
                eor_label = "BP->Mime (2x Gold/Blue/Parking!)"
            elseif jinfo.by_key["j_reserved_parking"] and held_faces >= 3 then
                eor_target = jinfo.by_key["j_reserved_parking"]
                eor_label = "BP->Parking (2x Held Face $!)"
            end
            if eor_target then
                local eor_order = Engine.build_bp_copy_order(current_jokers, eor_target)
                if eor_order then
                    local check = Engine.simulate(best_play.cards, hand_cards, eor_order, false)
                    if check and check.min >= needed then
                        joker_opt = { order = eor_order, gain = 0, phase_label = eor_label }
                        bp_micro_note = eor_label
                    end
                end
            end
        end

        if target_j then
            local p_order = Engine.build_bp_copy_order(current_jokers, target_j)
            if p_order then
                joker_opt = { order = p_order, gain = 0, phase_label = phase_label }
                bp_micro_note = phase_label
            end
        end
    end

    -- 8. Consumable Slot Hygiene warning (don't waste Purple/Blue Seals when consumable slots are FULL!)
    local cons_limit = (G.consumeables and G.consumeables.config and G.consumeables.config.card_limit) or 2
    local free_cons = cons_limit - #(G.consumeables and G.consumeables.cards or {})
    if free_cons <= 0 and not boss_tip then
        if (action == "DISCARD" and best_discard and (best_discard.purple_count or 0) > 0) then
            boss_tip = "Slots FULL: use/sell a consumable before Purple Seal discard!"
        elseif action == "PLAY" and beats_blind then
            local played_set = {}
            for _, c in ipairs(best_play.cards) do played_set[c] = true end
            for _, c in ipairs(hand_cards) do
                if not played_set[c] and not c.debuff and c.seal == "Blue" then
                    boss_tip = "Slots FULL: free 1 consumable slot for held Blue Seal!"
                    break
                end
            end
        end
    end

    return {
        action = action, reason = reason, needed = needed,
        hands_left = hands_left, discards_left = discards_left,
        beats_blind = beats_blind, best_play = best_play,
        joker_opt = joker_opt, card_opt = card_opt,
        best_discard = best_discard, best_dig = best_dig,
        farm_rec = farm_rec, bp_micro_note = bp_micro_note,
        boss_tip = boss_tip, boss_sell = boss_sell,
        -- chance of clearing the blind if the recommended action is taken (nil when not estimated)
        clear_p = beats_blind and 1 or ((action == "DISCARD" and best_discard and best_discard.clear_p) or play_p),
    }
end

return Engine
