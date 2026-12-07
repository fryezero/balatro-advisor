-- Balatro Advisor v3.1 - FastSim, the advisor's own scoring engine
-- Snapshots Jokers, cards and hand levels once per analysis and scores a play without touching game
-- state. Returns the guaranteed, expected and best-case score. Covers every vanilla Joker,
-- enhancement, edition, seal and Boss Blind effect; tests/test_fast_sim.lua pins the behaviour that was
-- checked against the game's source or against scores the game actually produced.

local FastSim = {}

local RANK_CHIPS = {
    [2] = 2, [3] = 3, [4] = 4, [5] = 5, [6] = 6, [7] = 7, [8] = 8,
    [9] = 9, [10] = 10, [11] = 10, [12] = 10, [13] = 10, [14] = 11,
}

local SUIT_BIT = { Spades = 1, Hearts = 2, Clubs = 4, Diamonds = 8 }
local SUIT_ID  = { Spades = 1, Hearts = 2, Clubs = 3, Diamonds = 4 }

local FIB_RANKS = { [2] = true, [3] = true, [5] = true, [8] = true, [14] = true }
local ODD_RANKS = { [3] = true, [5] = true, [7] = true, [9] = true, [14] = true }
local EVEN_RANKS = { [2] = true, [4] = true, [6] = true, [8] = true, [10] = true }
local HACK_RANKS = { [2] = true, [3] = true, [4] = true, [5] = true }

local function card_is_face(c, pareidolia)
    if c.stone then return false end
    if pareidolia then return true end
    return c.rank >= 11 and c.rank <= 13
end

local function card_has_suit(c, suit_id, smeared)
    if c.stone or c.debuff then return false end
    if c.wild then return true end
    if c.suit == suit_id then return true end
    if smeared then
        -- Spades(1) <-> Clubs(3), Hearts(2) <-> Diamonds(4)
        if (suit_id == 1 or suit_id == 3) and (c.suit == 1 or c.suit == 3) then return true end
        if (suit_id == 2 or suit_id == 4) and (c.suit == 2 or c.suit == 4) then return true end
    end
    return false
end

-- Every vanilla Joker. FastSim models all of these; anything else (a modded Joker) is unknown to it.
local VANILLA_JOKERS = {}
for key in ([[
j_8_ball j_abstract j_acrobat j_ancient j_arrowhead j_astronomer j_banner j_baron j_baseball
j_blackboard j_bloodstone j_blue_joker j_blueprint j_bootstraps j_brainstorm j_bull j_burglar
j_burnt j_business j_caino j_campfire j_card_sharp j_cartomancer j_castle j_cavendish j_ceremonial
j_certificate j_chaos j_chicot j_clever j_cloud_9 j_constellation j_crafty j_crazy j_credit_card
j_delayed_grat j_devious j_diet_cola j_dna j_drivers_license j_droll j_drunkard j_duo j_dusk j_egg
j_erosion j_even_steven j_faceless j_family j_fibonacci j_flash j_flower_pot j_fortune_teller
j_four_fingers j_gift j_glass j_gluttenous_joker j_golden j_greedy_joker j_green_joker j_gros_michel
j_hack j_half j_hallucination j_hanging_chad j_hiker j_hit_the_road j_hologram j_ice_cream j_idol
j_invisible j_joker j_jolly j_juggler j_loyalty_card j_luchador j_lucky_cat j_lusty_joker j_mad
j_madness j_mail j_marble j_matador j_merry_andy j_midas_mask j_mime j_misprint j_mr_bones
j_mystic_summit j_obelisk j_odd_todd j_onyx_agate j_oops j_order j_pareidolia j_perkeo j_photograph
j_popcorn j_raised_fist j_ramen j_red_card j_reserved_parking j_ride_the_bus j_riff_raff
j_ring_master j_rocket j_rough_gem j_runner j_satellite j_scary_face j_scholar j_seance
j_seeing_double j_selzer j_shoot_the_moon j_shortcut j_sixth_sense j_sly j_smeared j_smiley
j_sock_and_buskin j_space j_splash j_square j_steel_joker j_stencil j_stone j_stuntman j_supernova
j_superposition j_swashbuckler j_throwback j_ticket j_to_the_moon j_todo_list j_trading j_tribe
j_triboulet j_trio j_troubadour j_trousers j_turtle_bean j_vagabond j_vampire j_walkie_talkie j_wee
j_wily j_wrathful_joker j_yorick j_zany
]]):gmatch("%S+") do VANILLA_JOKERS[key] = true end

-- True when every Joker in the list is one FastSim models exactly
function FastSim.covers(jokers_list)
    for _, j in ipairs(jokers_list or {}) do
        local key = j.config and j.config.center and j.config.center.key
        if not key or not VANILLA_JOKERS[key] then return false end
    end
    return true
end

-- Snapshot a live Card object once into a flat numeric table (zero allocations during sim loop!)
function FastSim.compile_card(card)
    if not card then return nil end
    local ab = card.ability or {}
    local eff = ab.effect or ""
    local ed = card.edition or {}
    local base = card.base or {}
    local is_stone = (eff == "Stone Card")
    local rank = is_stone and 0 or (base.id or 0)
    local suit = is_stone and 0 or (SUIT_ID[base.suit] or 0)
    local nom = is_stone and 0 or (base.nominal or RANK_CHIPS[rank] or 0)
    local bonus_chips = (tonumber(ab.bonus) or 0) + (tonumber(ab.perma_bonus) or 0)
    -- A Stone Card's 50 chips are already in ability.bonus (see Card:get_chip_bonus)
    if is_stone and (tonumber(ab.bonus) or 0) == 0 then bonus_chips = bonus_chips + 50 end
    local perma_mult = tonumber(ab.perma_mult) or 0
    local perma_x_mult = tonumber(ab.perma_x_mult) or 0
    local perma_h_chips = tonumber(ab.perma_h_chips) or 0
    local perma_h_mult = tonumber(ab.perma_h_mult) or 0
    local perma_h_x_mult = tonumber(ab.perma_h_x_mult) or 0
    local perma_reps = tonumber(ab.perma_repetitions) or 0

    return {
        ref = card,
        rank = rank,
        suit = suit,
        chips = nom + bonus_chips,
        -- What the card is worth with its enhancement removed (Vampire) or replaced (Midas Mask)
        plain_chips = (tonumber(base.nominal) or RANK_CHIPS[base.id or 0] or 0) + (tonumber(ab.perma_bonus) or 0),
        real_rank = base.id or 0,
        real_suit = SUIT_ID[base.suit] or 0,
        stone = is_stone,
        wild = (eff == "Wild Card"),
        glass = (eff == "Glass Card"),
        steel = (eff == "Steel Card"),
        gold = (eff == "Gold Card"),
        lucky = (eff == "Lucky Card"),
        mult_card = (eff == "Mult Card"),
        bonus_card = (eff == "Bonus Card"),
        enhanced = (eff ~= "" and eff ~= "Base"),
        seal = card.seal, -- "Red", "Blue", "Gold", "Purple", or nil
        foil = ed.foil and true or false,
        holo = ed.holo and true or false,
        poly = ed.polychrome and true or false,
        debuff = card.debuff and true or false,
        perma_mult = perma_mult,
        perma_x_mult = perma_x_mult,
        perma_h_chips = perma_h_chips,
        perma_h_mult = perma_h_mult,
        perma_h_x_mult = perma_h_x_mult,
        perma_reps = perma_reps,
        x = (card.T and card.T.x) or 0,
    }
end

-- Snapshot a live Joker object once into a flat table
function FastSim.compile_joker(j)
    if not j then return nil end
    local key = (j.config and j.config.center and j.config.center.key) or ""
    local ab = j.ability or {}
    local ed = j.edition or {}
    local ex = ab.extra
    local ex_num = type(ex) == "number" and ex or nil
    local ex_tbl = type(ex) == "table" and ex or nil

    -- Loyalty Card fires when the game's recomputed countdown equals `every`;
    -- G.GAME.hands_played only increments after the hand is scored.
    local loyalty_active = false
    if key == "j_loyalty_card" and ex_tbl and tonumber(ex_tbl.every) then
        local every = tonumber(ex_tbl.every)
        local hp = (G and G.GAME and tonumber(G.GAME.hands_played)) or 0
        local created = tonumber(ab.hands_played_at_create) or 0
        loyalty_active = ((every - 1 - (hp - created)) % (every + 1)) == every
    end

    return {
        ref = j,
        key = key,
        debuff = j.debuff and true or false,
        rarity = (j.config and j.config.center and j.config.center.rarity) or 1,
        sell_cost = tonumber(j.sell_cost) or 0,
        foil = ed.foil and true or false,
        holo = ed.holo and true or false,
        poly = ed.polychrome and true or false,
        t_mult = tonumber(ab.t_mult) or 0,
        t_chips = tonumber(ab.t_chips) or 0,
        mult = tonumber(ab.mult) or 0,
        chips = tonumber(ab.chips) or 0,
        x_mult = tonumber(ab.x_mult) or 1,
        caino_xmult = tonumber(ab.caino_xmult) or 1,
        loyalty_active = loyalty_active,
        c_mult = tonumber(ab.c_mult) or 0,
        ex_num = ex_num,
        ex_chips = ex_tbl and (tonumber(ex_tbl.chips) or tonumber(ex_tbl.chip_mod)) or nil,
        ex_mult = ex_tbl and (tonumber(ex_tbl.mult) or tonumber(ex_tbl.mult_mod)) or nil,
        ex_xmult = ex_tbl and (tonumber(ex_tbl.Xmult) or tonumber(ex_tbl.x_mult) or tonumber(ex_tbl.xmult)) or nil,
        ex_odds = ex_tbl and tonumber(ex_tbl.odds) or nil,
        ex_dollars = ex_tbl and tonumber(ex_tbl.dollars) or nil,
        ex_type = ab.type,
        todo_hand = ab.to_do_poker_hand,
        ex_h_size = ex_tbl and tonumber(ex_tbl.h_size) or nil,
        ex_s_chips = ex_tbl and tonumber(ex_tbl.s_chips) or nil,
    }
end

-- Build reusable turn environment ONCE per analysis
-- blind_override: score as if this blind were active (a table with at least `name`), used to judge a
-- lineup against a Boss before facing it
function FastSim.make_env(jokers_list, discards_left_override, neutral_blind, blind_override, hands_left_override)
    local compiled_jokers = {}
    local prob_mult = 1
    local has_four_fingers, has_shortcut, has_smeared, has_splash, has_pareidolia = false, false, false, false, false
    local total_joker_sell = 0
    local empty_joker_slots = 0
    local has_card_changers = false

    for _, j in ipairs(jokers_list or {}) do
        local cj = FastSim.compile_joker(j)
        compiled_jokers[#compiled_jokers + 1] = cj
        if not cj.debuff then
            if cj.key == "j_oops" then prob_mult = prob_mult * 2 end
            if cj.key == "j_four_fingers" then has_four_fingers = true end
            if cj.key == "j_shortcut" then has_shortcut = true end
            if cj.key == "j_smeared" then has_smeared = true end
            if cj.key == "j_splash" then has_splash = true end
            if cj.key == "j_pareidolia" then has_pareidolia = true end
            if cj.key == "j_midas_mask" or cj.key == "j_vampire" then has_card_changers = true end
        end
        total_joker_sell = total_joker_sell + cj.sell_cost
    end

    local j_limit = (G and G.jokers and G.jokers.config and G.jokers.config.card_limit) or 5
    empty_joker_slots = math.max(0, j_limit - #compiled_jokers)

    -- Pre-resolve Blueprint/Brainstorm effective targets (cycle-safe!)
    local n_j = #compiled_jokers
    local function resolve_joker(idx, depth)
        if depth > n_j or idx < 1 or idx > n_j then return nil end
        local cj = compiled_jokers[idx]
        if not cj or cj.debuff then return nil end
        if cj.key == "j_blueprint" then
            return resolve_joker(idx + 1, depth + 1)
        elseif cj.key == "j_brainstorm" then
            if idx == 1 then return nil end
            return resolve_joker(1, depth + 1)
        end
        return cj
    end
    for i = 1, n_j do
        local cj = compiled_jokers[i]
        if cj.key == "j_blueprint" or cj.key == "j_brainstorm" then
            cj.copied = resolve_joker(i, 1)
        end
    end

    -- Snapshot poker hand base chips/mult/played
    local hands = {}
    if G and G.GAME and G.GAME.hands then
        for hname, h in pairs(G.GAME.hands) do
            hands[hname] = {
                chips = tonumber(h.chips) or 0,
                mult = tonumber(h.mult) or 1,
                played = tonumber(h.played) or 0,
                level = tonumber(h.level) or 1,
                l_chips = tonumber(h.l_chips) or 0,
                l_mult = tonumber(h.l_mult) or 0,
                visible = h.visible and true or false,
            }
        end
    end

    -- Observatory held Planets
    local obs_planets = {}
    if G and G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_observatory
        and G.consumeables and G.consumeables.cards then
        for _, c in ipairs(G.consumeables.cards) do
            if not c.debuff and c.ability and c.ability.set == "Planet"
                and c.ability.consumeable and c.ability.consumeable.hand_type then
                local ht = c.ability.consumeable.hand_type
                obs_planets[ht] = (obs_planets[ht] or 0) + 1
            end
        end
    end

    local blind = (not neutral_blind and G and G.GAME and G.GAME.blind and not G.GAME.blind.disabled) and G.GAME.blind or nil
    if blind_override then blind = blind_override end
    local blind_name = blind and blind.name or ""
    local cr = (G and G.GAME and G.GAME.current_round) or {}

    local deck_remaining = (G and G.deck and G.deck.cards and #G.deck.cards) or 0
    local total_deck = (G and G.playing_cards and #G.playing_cards) or 52
    local stone_tally, steel_tally = 0, 0
    if G and G.playing_cards then
        for _, pc in ipairs(G.playing_cards) do
            local eff = pc.ability and pc.ability.effect
            if eff == "Stone Card" then stone_tally = stone_tally + 1
            elseif eff == "Steel Card" then steel_tally = steel_tally + 1 end
        end
    end
    local enhanced_tally = 0
    if G and G.playing_cards then
        for _, pc in ipairs(G.playing_cards) do
            local eff = pc.ability and pc.ability.effect
            if eff and eff ~= "" and eff ~= "Base" then enhanced_tally = enhanced_tally + 1 end
        end
    end

    local is_plasma = G and G.GAME and G.GAME.selected_back and G.GAME.selected_back.name == "Plasma Deck"

    local is_future_sim = (neutral_blind == true) or (blind_override ~= nil)
    local eff_hands_left = cr.hands_left or 1
    local eff_discards_left = discards_left_override ~= nil and discards_left_override or (cr.discards_left or 0)
    if is_future_sim then
        eff_hands_left = (blind_name == "The Needle") and 1 or ((G and G.GAME and G.GAME.round_resets and G.GAME.round_resets.hands) or 4)
        if discards_left_override == nil then
            local base_d = (G and G.GAME and G.GAME.round_resets and G.GAME.round_resets.discards) or 3
            -- Never inflate 0-discard runs, but cap stale full discards (e.g. 3/3 after an easy Big Blind)
            -- so Banner doesn't assume zero discards will be used against The Wall / The Water!
            eff_discards_left = (blind_name == "The Water") and 0 or math.min(eff_discards_left, math.max(0, base_d - 1))
            -- If the lineup has Mystic Summit (+15 Mult at 0 discards) and not Banner/Delayed Grat, model 0 discards!
            local has_ms, has_keep_d = false, false
            for _, cj in ipairs(compiled_jokers) do
                if not cj.debuff then
                    if cj.key == "j_mystic_summit" then has_ms = true
                    elseif cj.key == "j_banner" or cj.key == "j_delayed_grat" then has_keep_d = true end
                end
            end
            if has_ms and not has_keep_d then eff_discards_left = 0 end
        end
    end
    if hands_left_override ~= nil then
        eff_hands_left = hands_left_override
    end
    local card_sharp_blocked = (blind_name == "The Needle" or blind_name == "The Eye")
    -- future_ev (opt-in): expected values for Card Sharp, Acrobat and Loyalty Card and a mid-round deck
    -- count for Blue Joker in shop / forward estimates. Better on the tuning seeds, 4 points worse on
    -- fresh ones (the advisor started buying Acrobat and Loyalty Card far more often), so off by default.
    local adv_cfg = BALATRO_ADVISOR and BALATRO_ADVISOR.config
    local future_ev = is_future_sim and adv_cfg ~= nil and adv_cfg.future_ev == true
    if future_ev then
        -- Shop / Blind Select: every card is back in the deck. During a round the deck holds the cards
        -- not yet drawn, on average about a hand and a half fewer (Blue Joker counts these).
        local hsz = (G and G.hand and G.hand.config and G.hand.config.card_limit) or 8
        deck_remaining = math.max(0, deck_remaining - hsz - 7)
    end

    return {
        jokers = compiled_jokers,
        prob_mult = prob_mult,
        four_fingers = has_four_fingers,
        shortcut = has_shortcut,
        smeared = has_smeared,
        splash = has_splash,
        pareidolia = has_pareidolia,
        has_card_changers = has_card_changers,
        total_joker_sell = total_joker_sell,
        empty_joker_slots = empty_joker_slots,
        hands = hands,
        obs_planets = obs_planets,
        blind = blind,
        blind_name = blind_name,
        card_sharp_blocked = card_sharp_blocked,
        -- shop / forward estimates score a hand with no round history: Card Sharp's x3 then applies
        -- to the hands after the first of a type, roughly half of them over a round
        card_sharp_future = future_ev,
        is_plasma = is_plasma,
        dollars = (G and G.GAME and tonumber(G.GAME.dollars)) or 0,
        hands_left = eff_hands_left,
        discards_left = eff_discards_left,
        discards_used = cr.discards_used or 0,
        hands_played_round = cr.hands_played or 0,
        deck_remaining = deck_remaining,
        total_deck = total_deck,
        starting_deck = (G and G.GAME and tonumber(G.GAME.starting_deck_size)) or 52,
        stone_tally = stone_tally,
        steel_tally = steel_tally,
        enhanced_tally = enhanced_tally,
        tarots_used = (G and G.GAME and G.GAME.consumeable_usage_total and G.GAME.consumeable_usage_total.tarot) or 0,
        ancient_suit = cr.ancient_card and SUIT_ID[cr.ancient_card.suit] or 0,
        idol_rank = cr.idol_card and cr.idol_card.id or 0,
        idol_suit = cr.idol_card and SUIT_ID[cr.idol_card.suit] or 0,
        most_played = cr.most_played_poker_hand,
    }
end

-- Ultra-fast poker hand evaluator (returns hand_name, scoring_list, parts_flags)
-- `parts` flags: flush, straight, pair, two_pair, trips, quads, full_house
local function evaluate_poker_hand(played, env)
    local n = #played
    if n == 0 then return "High Card", {}, {} end

    -- Count non-stone cards by rank & suit
    local rank_cards = {}
    local rank_list = {}
    local suit_cards = { {}, {}, {}, {} }
    local non_stone_n = 0

    for i = 1, n do
        local c = played[i]
        if not c.stone and c.rank > 0 then
            non_stone_n = non_stone_n + 1
            local r = c.rank
            local rc = rank_cards[r]
            if not rc then
                rc = { c }
                rank_cards[r] = rc
                rank_list[#rank_list + 1] = r
            else
                rc[#rc + 1] = c
            end
            if c.wild and not c.debuff then
                for s = 1, 4 do suit_cards[s][#suit_cards[s] + 1] = c end
            elseif env.smeared then
                if c.suit == 1 or c.suit == 3 then
                    suit_cards[1][#suit_cards[1] + 1] = c
                    suit_cards[3][#suit_cards[3] + 1] = c
                elseif c.suit == 2 or c.suit == 4 then
                    suit_cards[2][#suit_cards[2] + 1] = c
                    suit_cards[4][#suit_cards[4] + 1] = c
                end
            elseif c.suit >= 1 and c.suit <= 4 then
                suit_cards[c.suit][#suit_cards[c.suit] + 1] = c
            end
        end
    end

    -- Sort rank groups by (count desc, rank desc)
    local groups = {}
    for i = 1, #rank_list do
        local r = rank_list[i]
        groups[i] = { r = r, cards = rank_cards[r], n = #rank_cards[r] }
    end
    table.sort(groups, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.r > b.r
    end)

    local g1 = groups[1]
    local g2 = groups[2]
    local c1 = g1 and g1.n or 0
    local c2 = g2 and g2.n or 0

    -- Check Flush
    local flush_min = env.four_fingers and 4 or 5
    local flush_cards = nil
    for s = 1, 4 do
        if #suit_cards[s] >= flush_min then
            flush_cards = suit_cards[s]
            break
        end
    end
    local is_flush = (flush_cards ~= nil)

    -- Check Straight
    local str_min = env.four_fingers and 4 or 5
    local str_cards = nil
    if #rank_list >= str_min then
        local sorted_r = {}
        for i = 1, #rank_list do sorted_r[i] = rank_list[i] end
        if rank_cards[14] then sorted_r[#sorted_r + 1] = 1 end
        table.sort(sorted_r, function(a, b) return a > b end)

        local max_gap = env.shortcut and 2 or 1
        local run = { sorted_r[1] }
        local best_run = nil
        for i = 2, #sorted_r + 1 do
            local diff = sorted_r[i] and (run[#run] - sorted_r[i]) or 99
            if diff >= 1 and diff <= max_gap then
                run[#run + 1] = sorted_r[i]
            elseif diff > max_gap then
                -- The run ended: every rank in it scores (a 5-card straight scores 5 cards even
                -- when Four Fingers only needs 4)
                if #run >= str_min and (not best_run or #run > #best_run) then best_run = run end
                run = { sorted_r[i] }
            end
        end
        if best_run then
            local in_run = {}
            for k = 1, #best_run do in_run[best_run[k] == 1 and 14 or best_run[k]] = true end
            str_cards = {}
            for k = 1, n do
                if not played[k].stone and in_run[played[k].rank] then
                    str_cards[#str_cards + 1] = played[k]
                end
            end
        end
    end
    local is_straight = (str_cards ~= nil)

    local parts = {
        flush = is_flush,
        straight = is_straight,
        pair = (c1 >= 2),
        two_pair = (c1 >= 2 and c2 >= 2),
        trips = (c1 >= 3),
        quads = (c1 >= 4),
        full_house = (c1 >= 3 and c2 >= 2),
    }

    local hand_name = "High Card"
    local scoring = {}

    if c1 >= 5 and is_flush then
        hand_name = "Flush Five"; scoring = g1.cards
    elseif c1 >= 3 and c2 >= 2 and is_flush then
        hand_name = "Flush House"
        for i = 1, #g1.cards do scoring[#scoring + 1] = g1.cards[i] end
        for i = 1, #g2.cards do scoring[#scoring + 1] = g2.cards[i] end
    elseif c1 >= 5 then
        hand_name = "Five of a Kind"; scoring = g1.cards
    elseif is_flush and is_straight then
        hand_name = "Straight Flush"
        -- Union of flush and straight cards
        local inc = {}
        for _, c in ipairs(flush_cards) do inc[c] = true end
        for _, c in ipairs(str_cards) do inc[c] = true end
        for i = 1, n do if inc[played[i]] then scoring[#scoring + 1] = played[i] end end
    elseif c1 >= 4 then
        hand_name = "Four of a Kind"; scoring = g1.cards
    elseif c1 >= 3 and c2 >= 2 then
        hand_name = "Full House"
        for i = 1, #g1.cards do scoring[#scoring + 1] = g1.cards[i] end
        for i = 1, #g2.cards do scoring[#scoring + 1] = g2.cards[i] end
    elseif is_flush then
        hand_name = "Flush"; scoring = flush_cards
    elseif is_straight then
        hand_name = "Straight"; scoring = str_cards
    elseif c1 >= 3 then
        hand_name = "Three of a Kind"; scoring = g1.cards
    elseif c1 >= 2 and c2 >= 2 then
        hand_name = "Two Pair"
        for i = 1, #g1.cards do scoring[#scoring + 1] = g1.cards[i] end
        for i = 1, #g2.cards do scoring[#scoring + 1] = g2.cards[i] end
    elseif c1 >= 2 then
        hand_name = "Pair"; scoring = g1.cards
    elseif g1 then
        hand_name = "High Card"; scoring = { g1.cards[1] }
    end

    -- Add Stone cards (always score) and Splash (all played cards score) in played order
    local sc_set = {}
    for i = 1, #scoring do sc_set[scoring[i]] = true end
    local ordered_scoring = {}
    for i = 1, n do
        local c = played[i]
        if sc_set[c] or c.stone or env.splash then
            ordered_scoring[#ordered_scoring + 1] = c
        end
    end

    return hand_name, ordered_scoring, parts
end

-- Evaluate a compiled play against compiled held cards using exact mathematical EV!
-- `played` and `held` are arrays of compiled card tables (in left-to-right order).
-- unknown_held: number of face-down cards held as well; nothing is assumed about them
function FastSim.eval(played, held, env, unknown_held)
    local n_play = #played
    if n_play == 0 then return nil end

    local hand_name, scoring, parts = evaluate_poker_hand(played, env)

    -- Boss Blind debuffed hand checks (The Psychic, The Eye, The Mouth)
    if env.blind then
        if env.blind_name == "The Psychic" and n_play < 5 then
            return { min = 0, exact = 0, max = 0, ev = 0, dollars = 0, hand_name = hand_name, scoring_count = 0, glass_scored = 0, face_scored = false, enhanced_scored = 0, twos_scored = 0 }
        end
        if env.blind_name == "The Eye" and env.blind.hands and env.blind.hands[hand_name] then
            return { min = 0, exact = 0, max = 0, ev = 0, dollars = 0, hand_name = hand_name, scoring_count = 0, glass_scored = 0, face_scored = false, enhanced_scored = 0, twos_scored = 0 }
        end
        if env.blind_name == "The Mouth" and env.blind.only_hand and env.blind.only_hand ~= hand_name then
            return { min = 0, exact = 0, max = 0, ev = 0, dollars = 0, hand_name = hand_name, scoring_count = 0, glass_scored = 0, face_scored = false, enhanced_scored = 0, twos_scored = 0 }
        end
    end

    local hdata = env.hands[hand_name]
    -- Base chips and mult of the hand, `extra_levels` above its current level (Space Joker).
    -- Game order: The Arm takes a level off, Jokers may add levels, then The Flint halves the result.
    local function base_for(extra_levels)
        local c = hdata and hdata.chips or 5
        local m = hdata and hdata.mult or 1
        if hdata then
            local lv = extra_levels
            if env.blind_name == "The Arm" and hdata.level > 1 then lv = lv - 1 end
            c = math.max(0, c + lv * hdata.l_chips)
            m = math.max(1, m + lv * hdata.l_mult)
        end
        if env.blind_name == "The Flint" then
            c = math.max(0, math.floor(c * 0.5 + 0.5))
            m = math.max(1, math.floor(m * 0.5 + 0.5))
        end
        return c, m
    end
    local chips, mult = base_for(0)
    -- Money gained or lost during this hand: expected, and the guaranteed / best-case amounts
    local dollars, dollars_min, dollars_max = 0, 0, 0
    -- The Tooth: -$1 per played card
    if env.blind_name == "The Tooth" then
        dollars = dollars - n_play; dollars_min = dollars_min - n_play; dollars_max = dollars_max - n_play
    end
    -- The Ox empties your wallet when you play your most played hand
    local cash0 = env.dollars
    if env.blind_name == "The Ox" and env.most_played == hand_name then cash0 = 0 end
    -- To Do List pays out before the hand scores, so Bull and Bootstraps already see the money
    for ji = 1, #env.jokers do
        local eff_j = env.jokers[ji].copied or env.jokers[ji]
        if eff_j and not eff_j.debuff and eff_j.key == "j_todo_list" and eff_j.todo_hand == hand_name then
            local pay = eff_j.ex_dollars or 4
            dollars = dollars + pay; dollars_min = dollars_min + pay; dollars_max = dollars_max + pay
        end
    end

    local jokers = env.jokers
    local n_j = #jokers
    local prob = env.prob_mult
    local pareidolia = env.pareidolia
    local smeared = env.smeared

    -- Jokers that change the scoring cards before anything is counted, in Joker order (the originals
    -- only; Blueprint cannot copy this part):
    --   Midas Mask turns scoring face cards Gold; Vampire strips every enhancement and gains from it.
    local pre_x = nil -- extra xMult a Joker picked up before scoring
    if env.has_card_changers then
        local changed = nil
        for ji = 1, n_j do
            local j = jokers[ji]
            if not j.debuff and (j.key == "j_midas_mask" or j.key == "j_vampire") then
                local eaten = 0
                for i = 1, #scoring do
                    local c = scoring[i]
                    local hit = false
                    if not c.debuff then
                        if j.key == "j_midas_mask" then hit = card_is_face(c, pareidolia) and not c.gold
                        else hit = c.enhanced end
                    end
                    if hit then
                        if not changed then
                            changed = {}
                            for k = 1, #scoring do changed[k] = scoring[k] end
                            scoring = changed
                        end
                        local to_gold = (j.key == "j_midas_mask")
                        local nc = {}
                        for k, v in pairs(c) do nc[k] = v end
                        nc.glass, nc.steel, nc.lucky, nc.mult_card, nc.bonus_card, nc.wild, nc.stone = false, false, false, false, false, false, false
                        nc.gold, nc.enhanced = to_gold, to_gold
                        nc.chips, nc.rank, nc.suit = c.plain_chips, c.real_rank, c.real_suit
                        scoring[i] = nc
                        eaten = eaten + 1
                    end
                end
                if j.key == "j_vampire" and eaten > 0 then
                    pre_x = pre_x or {}
                    pre_x[j] = eaten * (j.ex_num or 0.1)
                end
            end
        end
    end

    -- Pre-check metadata for played/scoring cards
    local n_sc = #scoring
    local glass_scored, enhanced_scored, twos_scored = 0, 0, 0
    local face_scored = false
    local first_face_card = nil
    local has_club, has_non_club = false, false
    local suit_mask = 0
    local wild_n = 0

    for i = 1, n_sc do
        local c = scoring[i]
        if not c.debuff then
            if c.glass then glass_scored = glass_scored + 1 end
            if c.enhanced then enhanced_scored = enhanced_scored + 1 end
            if c.rank == 2 then twos_scored = twos_scored + 1 end
            if card_is_face(c, pareidolia) then
                face_scored = true
                if not first_face_card then first_face_card = c end
            end
            if not c.stone then
                if c.wild then
                    wild_n = wild_n + 1
                    has_club = true; has_non_club = true
                else
                    if c.suit == 3 or (smeared and c.suit == 1) then has_club = true else has_non_club = true end
                    if c.suit >= 1 and c.suit <= 4 then
                        suit_mask = suit_mask + (SUIT_BIT[({ "Spades", "Hearts", "Clubs", "Diamonds" })[c.suit]] or 0)
                    end
                end
            end
        end
    end

    -- Check Flower Pot (all 4 suits in scoring hand)
    local distinct_suits = 0
    do
        local seen_s = { false, false, false, false }
        for i = 1, n_sc do
            local c = scoring[i]
            if not c.stone and not c.wild and c.suit >= 1 and c.suit <= 4 and not seen_s[c.suit] then
                seen_s[c.suit] = true; distinct_suits = distinct_suits + 1
            end
        end
        distinct_suits = math.min(4, distinct_suits + wild_n)
    end
    local all_four_suits = (distinct_suits >= 4)

    -- Pre-count card retrigger Jokers (including Blueprint/Brainstorm copies!)
    local chad_count, sock_count, hack_count, dusk_count, seltzer_count, mime_count = 0, 0, 0, 0, 0, 0
    local space_count, baseball_count, dna_count, held_joker_count = 0, 0, 0, 0
    for i = 1, n_j do
        local eff_j = jokers[i].copied or jokers[i]
        if eff_j and not eff_j.debuff then
            local k = eff_j.key
            if k == "j_hanging_chad" then chad_count = chad_count + 1
            elseif k == "j_sock_and_buskin" then sock_count = sock_count + 1
            elseif k == "j_hack" then hack_count = hack_count + 1
            elseif k == "j_dusk" and env.hands_left <= 1 then dusk_count = dusk_count + 1
            elseif k == "j_selzer" then seltzer_count = seltzer_count + 1
            elseif k == "j_mime" then mime_count = mime_count + 1
            elseif k == "j_space" then space_count = space_count + 1
            elseif k == "j_baseball" then baseball_count = baseball_count + 1
            elseif k == "j_dna" then dna_count = dna_count + 1
            elseif k == "j_baron" or k == "j_shoot_the_moon" or k == "j_raised_fist" then held_joker_count = held_joker_count + 1 end
        end
    end

    -- 1. SCORING CARDS (with exact retriggers & true mathematical RNG EV!)
    local p_lucky_mult = math.min(1, prob / 5)
    local p_lucky_gold = math.min(1, prob / 15)
    local p_bloodstone = math.min(1, prob / 2)
    local p_business   = math.min(1, prob / 2)

    local min_chips, min_mult = chips, mult
    local max_chips, max_mult = chips, mult

    -- Space Joker: each one has a 1-in-4 chance to level the hand up before it scores
    if space_count > 0 and hdata then
        local p_space = math.min(1, prob / 4)
        max_chips, max_mult = base_for(space_count)
        chips = chips + (max_chips - chips) * p_space
        mult = mult + (max_mult - mult) * p_space
        if p_space >= 1 then min_chips = max_chips; min_mult = max_mult end
    end

    local twos_triggers = 0 -- Wee Joker grows every time a 2 scores, retriggers included

    local lucky_triggers = 0 -- for Lucky Cat, which grows as Lucky cards hit during this hand

    for i = 1, n_sc do
        local c = scoring[i]
        if not c.debuff then
            local reps = 1 + c.perma_reps
            if c.seal == "Red" then reps = reps + 1 end
            if i == 1 and chad_count > 0 then reps = reps + 2 * chad_count end
            if sock_count > 0 and card_is_face(c, pareidolia) then reps = reps + sock_count end
            if hack_count > 0 and HACK_RANKS[c.rank] then reps = reps + hack_count end
            if dusk_count > 0 then reps = reps + dusk_count end
            if seltzer_count > 0 then reps = reps + seltzer_count end

            local hiker_gain = 0 -- chips Hiker has added to this card so far during this hand
            if c.rank == 2 then twos_triggers = twos_triggers + reps end
            for _ = 1, reps do
                -- Card base + bonus chips & enhancements
                local cc = c.chips + hiker_gain
                chips = chips + cc; min_chips = min_chips + cc; max_chips = max_chips + cc
                if c.mult_card then mult = mult + 4; min_mult = min_mult + 4; max_mult = max_mult + 4 end
                if c.perma_mult > 0 then mult = mult + c.perma_mult; min_mult = min_mult + c.perma_mult; max_mult = max_mult + c.perma_mult end
                if c.perma_x_mult > 0 then
                    local xm = 1 + c.perma_x_mult
                    mult = mult * xm; min_mult = min_mult * xm; max_mult = max_mult * xm
                end
                if c.lucky then
                    lucky_triggers = lucky_triggers + 1
                    mult = mult + 20 * p_lucky_mult
                    max_mult = max_mult + 20
                    if p_lucky_mult >= 1 then min_mult = min_mult + 20 end
                    dollars = dollars + 20 * p_lucky_gold; dollars_max = dollars_max + 20
                    if p_lucky_gold >= 1 then dollars_min = dollars_min + 20 end
                end
                if c.glass then
                    mult = mult * 2; min_mult = min_mult * 2; max_mult = max_mult * 2
                end
                if c.foil then chips = chips + 50; min_chips = min_chips + 50; max_chips = max_chips + 50 end
                if c.holo then mult = mult + 10; min_mult = min_mult + 10; max_mult = max_mult + 10 end
                if c.poly then mult = mult * 1.5; min_mult = min_mult * 1.5; max_mult = max_mult * 1.5 end
                if c.seal == "Gold" then dollars = dollars + 3; dollars_min = dollars_min + 3; dollars_max = dollars_max + 3 end

                -- On-scored Joker triggers (in Joker order, including Blueprint/Brainstorm!)
                for ji = 1, n_j do
                    local eff_j = jokers[ji].copied or jokers[ji]
                    if eff_j and not eff_j.debuff then
                        local k = eff_j.key
                        if k == "j_photograph" and c == first_face_card then
                            mult = mult * 2; min_mult = min_mult * 2; max_mult = max_mult * 2
                        elseif k == "j_triboulet" and (c.rank == 12 or c.rank == 13) then
                            mult = mult * 2; min_mult = min_mult * 2; max_mult = max_mult * 2
                        elseif k == "j_idol" and c.rank == env.idol_rank and card_has_suit(c, env.idol_suit, smeared) then
                            mult = mult * 2; min_mult = min_mult * 2; max_mult = max_mult * 2
                        elseif k == "j_ancient" and card_has_suit(c, env.ancient_suit, smeared) then
                            mult = mult * 1.5; min_mult = min_mult * 1.5; max_mult = max_mult * 1.5
                        elseif k == "j_bloodstone" and card_has_suit(c, 2, smeared) then
                            local xm_ev = 1 + 0.5 * p_bloodstone
                            mult = mult * xm_ev
                            max_mult = max_mult * 1.5
                            if p_bloodstone >= 1 then min_mult = min_mult * 1.5 end
                        elseif k == "j_arrowhead" and card_has_suit(c, 1, smeared) then
                            chips = chips + 50; min_chips = min_chips + 50; max_chips = max_chips + 50
                        elseif k == "j_onyx_agate" and card_has_suit(c, 3, smeared) then
                            mult = mult + 7; min_mult = min_mult + 7; max_mult = max_mult + 7
                        elseif k == "j_rough_gem" and card_has_suit(c, 4, smeared) then
                            dollars = dollars + 1; dollars_min = dollars_min + 1; dollars_max = dollars_max + 1
                        elseif k == "j_greedy_joker" and card_has_suit(c, 4, smeared) then
                            mult = mult + 3; min_mult = min_mult + 3; max_mult = max_mult + 3
                        elseif k == "j_lusty_joker" and card_has_suit(c, 2, smeared) then
                            mult = mult + 3; min_mult = min_mult + 3; max_mult = max_mult + 3
                        elseif k == "j_wrathful_joker" and card_has_suit(c, 1, smeared) then
                            mult = mult + 3; min_mult = min_mult + 3; max_mult = max_mult + 3
                        elseif k == "j_gluttenous_joker" and card_has_suit(c, 3, smeared) then
                            mult = mult + 3; min_mult = min_mult + 3; max_mult = max_mult + 3
                        elseif k == "j_fibonacci" and FIB_RANKS[c.rank] then
                            mult = mult + 8; min_mult = min_mult + 8; max_mult = max_mult + 8
                        elseif k == "j_even_steven" and EVEN_RANKS[c.rank] then
                            mult = mult + 4; min_mult = min_mult + 4; max_mult = max_mult + 4
                        elseif k == "j_odd_todd" and ODD_RANKS[c.rank] then
                            chips = chips + 31; min_chips = min_chips + 31; max_chips = max_chips + 31
                        elseif k == "j_scholar" and c.rank == 14 then
                            chips = chips + 20; min_chips = min_chips + 20; max_chips = max_chips + 20
                            mult = mult + 4; min_mult = min_mult + 4; max_mult = max_mult + 4
                        elseif k == "j_scary_face" and card_is_face(c, pareidolia) then
                            chips = chips + 30; min_chips = min_chips + 30; max_chips = max_chips + 30
                        elseif k == "j_smiley" and card_is_face(c, pareidolia) then
                            mult = mult + 5; min_mult = min_mult + 5; max_mult = max_mult + 5
                        elseif k == "j_walkie_talkie" and (c.rank == 10 or c.rank == 4) then
                            chips = chips + 10; min_chips = min_chips + 10; max_chips = max_chips + 10
                            mult = mult + 4; min_mult = min_mult + 4; max_mult = max_mult + 4
                        elseif k == "j_ticket" and c.gold then
                            dollars = dollars + 4; dollars_min = dollars_min + 4; dollars_max = dollars_max + 4
                        elseif k == "j_business" and card_is_face(c, pareidolia) then
                            dollars = dollars + 2 * p_business; dollars_max = dollars_max + 2
                            if p_business >= 1 then dollars_min = dollars_min + 2 end
                        elseif k == "j_hiker" then
                            -- The +5 is added to the card after it scores, so it only counts from the
                            -- card's next trigger (a retrigger this hand, or later hands)
                            hiker_gain = hiker_gain + (eff_j.ex_num or 5)
                        end
                    end
                end
            end
        end
    end

    -- DNA: if the first hand of the round is a single card, a copy joins the hand before scoring
    local cards_added = 0 -- playing cards added to the deck before this hand scores (Hologram counts them)
    if dna_count > 0 and n_play == 1 and env.hands_played_round == 0 then
        local with_copy = {}
        for i = 1, #held do with_copy[i] = held[i] end
        for _ = 1, dna_count do with_copy[#with_copy + 1] = played[1] end
        held = with_copy
        cards_added = dna_count
    end

    -- 2. HELD-IN-HAND CARDS (Steel, Baron, Shoot the Moon, Raised Fist, Reserved Parking + Mime & Red Seal!)
    local n_held = #held
    -- Raised Fist uses the lowest-ranked held card, the right-most on ties, even if it is debuffed
    -- (then it gives nothing). Blackboard needs every held card to be a Spade or Club: a Stone card
    -- breaks it, a Wild counts unless debuffed.
    local all_held_black = true
    local held_matters = false
    local non_black_held = 0
    for i = 1, n_held do
        local hc = held[i]
        local black
        if hc.stone then black = false
        elseif hc.wild and not hc.debuff then black = true
        else
            local s = hc.wild and hc.real_suit or hc.suit
            black = (s == 1 or s == 3)
        end
        if not black then all_held_black = false; non_black_held = non_black_held + 1 end
        if hc.steel or hc.perma_h_mult > 0 or hc.perma_h_x_mult > 0 then held_matters = true end
    end
    -- The Hook discards 2 random held cards before the hand scores
    local hook_discards = (env.blind_name == "The Hook") and math.min(2, n_held) or 0
    -- Chance that every card still held is black once The Hook has taken its two (for Blackboard)
    local p_black = all_held_black and 1 or 0
    if hook_discards >= n_held then
        p_black = 1
    elseif hook_discards == 2 and non_black_held > 0 then
        local pairs_total = n_held * (n_held - 1) / 2
        local good = (non_black_held == 1) and (n_held - 1) or ((non_black_held == 2) and 1 or 0)
        p_black = good / pairs_total
    end
    -- Face-down held cards could be any suit: each is black about half the time
    if unknown_held and unknown_held > 0 then p_black = p_black * (0.5 ^ unknown_held) end

    -- What the held cards do to Mult, as "mult * A + B", optionally with two of them gone (The Hook).
    -- Also returns the chips and expected dollars they add.
    local function held_effect(skip_a, skip_b)
        local low = nil
        for i = 1, n_held do
            if i ~= skip_a and i ~= skip_b then
                local hc = held[i]
                if not hc.stone and (not low or hc.rank <= low.rank) then low = hc end
            end
        end
        local A, B, add_c, add_d = 1, 0, 0, 0
        for i = 1, n_held do
            local hc = held[i]
            if i ~= skip_a and i ~= skip_b and not hc.debuff then
                local reps = 1 + mime_count + (hc.seal == "Red" and 1 or 0)
                for _ = 1, reps do
                    if hc.steel then A = A * 1.5; B = B * 1.5 end
                    if hc.perma_h_chips > 0 then add_c = add_c + hc.perma_h_chips end
                    if hc.perma_h_mult > 0 then B = B + hc.perma_h_mult end
                    if hc.perma_h_x_mult > 0 then
                        local xm = 1 + hc.perma_h_x_mult
                        A = A * xm; B = B * xm
                    end
                    for ji = 1, n_j do
                        local eff_j = jokers[ji].copied or jokers[ji]
                        if eff_j and not eff_j.debuff then
                            local k = eff_j.key
                            if k == "j_baron" and hc.rank == 13 then
                                A = A * 1.5; B = B * 1.5
                            elseif k == "j_shoot_the_moon" and hc.rank == 12 then
                                B = B + 13
                            elseif k == "j_raised_fist" and hc == low then
                                B = B + (hc.rank == 14 and 11 or math.min(10, hc.rank)) * 2
                            elseif k == "j_reserved_parking" and card_is_face(hc, pareidolia) then
                                add_d = add_d + 1 * p_business
                            end
                        end
                    end
                end
            end
        end
        return A, B, add_c, add_d
    end

    if hook_discards >= n_held then
        -- every held card is discarded: nothing in hand contributes
    elseif hook_discards == 2 and (held_matters or held_joker_count > 0) then
        -- Which two cards The Hook takes is random: average over every pair for the expected score,
        -- and take the worst and best pair for the range
        local sum, lo, hi, pairs_n = 0, math.huge, -math.huge, 0
        for a = 1, n_held - 1 do
            for b = a + 1, n_held do
                local A, B = held_effect(a, b)
                sum = sum + (mult * A + B)
                lo = math.min(lo, min_mult * A + B)
                hi = math.max(hi, max_mult * A + B)
                pairs_n = pairs_n + 1
            end
        end
        mult, min_mult, max_mult = sum / pairs_n, lo, hi
    else
        local A, B, add_c, add_d = held_effect(nil, nil)
        mult = mult * A + B; min_mult = min_mult * A + B; max_mult = max_mult * A + B
        if add_c ~= 0 then chips = chips + add_c; min_chips = min_chips + add_c; max_chips = max_chips + add_c end
        dollars = dollars + add_d
        if p_business >= 1 then dollars_min = dollars_min + add_d end
        dollars_max = dollars_max + ((p_business > 0) and (add_d / p_business) or 0)
    end

    -- 3. GLOBAL JOKER EFFECTS (exact left-to-right order + Foil/Holo/Poly + Blueprint/Brainstorm!)
    for i = 1, n_j do
        local j = jokers[i]
        if not j.debuff then
            if j.foil then chips = chips + 50; min_chips = min_chips + 50; max_chips = max_chips + 50 end
            if j.holo then mult = mult + 10; min_mult = min_mult + 10; max_mult = max_mult + 10 end

            local eff_j = j.copied or j
            if eff_j and not eff_j.debuff then
                local k = eff_j.key
                local add_c, add_m, mul_m = 0, 0, 1

                if k == "j_joker" then add_m = 4
                elseif k == "j_jolly" then if parts.pair then add_m = 8 end
                elseif k == "j_zany" then if parts.trips then add_m = 12 end
                elseif k == "j_mad" then if parts.two_pair then add_m = 10 end
                elseif k == "j_crazy" then if parts.straight then add_m = 12 end
                elseif k == "j_droll" then if parts.flush then add_m = 10 end
                elseif k == "j_sly" then if parts.pair then add_c = 50 end
                elseif k == "j_wily" then if parts.trips then add_c = 100 end
                elseif k == "j_clever" then if parts.two_pair then add_c = 80 end
                elseif k == "j_devious" then if parts.straight then add_c = 100 end
                elseif k == "j_crafty" then if parts.flush then add_c = 80 end
                elseif k == "j_half" then if n_play <= 3 then add_m = 20 end
                elseif k == "j_stencil" then
                    local st_n = env.empty_joker_slots
                    for si = 1, n_j do if jokers[si].key == "j_stencil" then st_n = st_n + 1 end end
                    mul_m = math.max(1, st_n)
                elseif k == "j_banner" then add_c = 30 * env.discards_left
                elseif k == "j_mystic_summit" then if env.discards_left == 0 then add_m = 15 end
                elseif k == "j_misprint" then
                    -- Exact EV = 11.5 (uniform 0..23), min=0, max=23
                    mult = mult + 11.5; max_mult = max_mult + 23
                elseif k == "j_abstract" then add_m = 3 * n_j
                elseif k == "j_supernova" then add_m = (hdata and hdata.played or 0) + 1
                elseif k == "j_green_joker" then
                    -- loses 1 per discard action (The Hook's forced discard is one action), then +1 for the hand
                    add_m = math.max(0, eff_j.mult - (hook_discards > 0 and 1 or 0)) + 1
                elseif k == "j_ride_the_bus" then add_m = face_scored and 0 or (eff_j.mult + 1)
                elseif k == "j_red_card" or k == "j_ceremonial" or k == "j_flash" or k == "j_popcorn" then add_m = eff_j.mult
                elseif k == "j_trousers" then add_m = eff_j.mult + ((parts.two_pair or parts.full_house) and 2 or 0)
                elseif k == "j_fortune_teller" then add_m = env.tarots_used
                elseif k == "j_swashbuckler" then add_m = math.max(0, env.total_joker_sell - eff_j.sell_cost)
                elseif k == "j_bootstraps" then
                    mult = mult + 2 * math.floor(math.max(0, cash0 + dollars) / 5)
                    min_mult = min_mult + 2 * math.floor(math.max(0, cash0 + dollars_min) / 5)
                    max_mult = max_mult + 2 * math.floor(math.max(0, cash0 + dollars_max) / 5)
                elseif k == "j_erosion" then add_m = math.max(0, (env.starting_deck - env.total_deck) * (eff_j.ex_num or 4))
                elseif k == "j_gros_michel" then add_m = 15
                elseif k == "j_cavendish" then mul_m = 3
                elseif k == "j_blue_joker" then add_c = 2 * env.deck_remaining
                elseif k == "j_bull" then
                    chips = chips + 2 * math.max(0, cash0 + dollars)
                    min_chips = min_chips + 2 * math.max(0, cash0 + dollars_min)
                    max_chips = max_chips + 2 * math.max(0, cash0 + dollars_max)
                elseif k == "j_stuntman" then add_c = 250
                elseif k == "j_stone" then add_c = 25 * env.stone_tally
                elseif k == "j_ice_cream" or k == "j_runner" or k == "j_square" or k == "j_wee" or k == "j_castle" then
                    add_c = eff_j.ex_chips or eff_j.chips
                    if k == "j_square" and n_play == 4 then add_c = add_c + 4 end
                    if k == "j_runner" and parts.straight then add_c = add_c + 15 end
                    if k == "j_wee" and twos_triggers > 0 then add_c = add_c + 8 * twos_triggers end
                elseif k == "j_steel_joker" then mul_m = 1 + 0.2 * env.steel_tally
                elseif k == "j_blackboard" then
                    if p_black >= 1 then
                        mul_m = 3
                    elseif p_black > 0 then
                        -- depends on which cards The Hook discards
                        mult = mult * (1 + 2 * p_black); max_mult = max_mult * 3
                    end
                elseif k == "j_duo" then if parts.pair then mul_m = 2 end
                elseif k == "j_trio" then if parts.trips then mul_m = 3 end
                elseif k == "j_family" then if parts.quads then mul_m = 4 end
                elseif k == "j_order" then if parts.straight then mul_m = 3 end
                elseif k == "j_tribe" then if parts.flush then mul_m = 2 end
                elseif k == "j_flower_pot" then if all_four_suits then mul_m = 3 end
                elseif k == "j_seeing_double" then if has_club and has_non_club then mul_m = 2 end
                elseif k == "j_acrobat" then
                    if env.card_sharp_future then
                        -- forward estimate: x3 on the final hand of each round, about one hand in three
                        mul_m = 1.6
                    elseif env.hands_left <= 1 then
                        mul_m = 3
                    end
                elseif k == "j_card_sharp" then
                    if not env.card_sharp_blocked and G and G.GAME and G.GAME.hands and G.GAME.hands[hand_name] and (G.GAME.hands[hand_name].played_this_round or 0) >= 1 then
                        mul_m = 3
                    elseif not env.card_sharp_blocked and env.card_sharp_future then
                        mul_m = 2
                    end
                elseif k == "j_drivers_license" then if env.enhanced_tally >= 16 then mul_m = 3 end
                elseif k == "j_baseball" then
                    -- applied below, right after each Uncommon Joker takes its turn
                elseif k == "j_vampire" then
                    mul_m = math.max(1, eff_j.x_mult + ((pre_x and pre_x[eff_j]) or 0))
                elseif k == "j_ramen" then
                    mul_m = math.max(1, eff_j.x_mult - hook_discards * (eff_j.ex_num or 0.01))
                elseif k == "j_obelisk" then
                    -- Updated before scoring: resets to x1 if this hand is (now) the most played,
                    -- otherwise gains its step first
                    local played_now = (hdata and hdata.played or 0) + 1
                    local reset = true
                    for hn, hd in pairs(env.hands) do
                        if hn ~= hand_name and hd.visible and hd.played >= played_now then reset = false; break end
                    end
                    mul_m = reset and 1 or math.max(1, eff_j.x_mult + (eff_j.ex_num or 0.2))
                elseif k == "j_lucky_cat" then
                    -- +0.25x for every Lucky card that hits while this hand scores
                    local step = eff_j.ex_num or 0.25
                    local p_hit = 1 - (1 - p_lucky_mult) * (1 - p_lucky_gold)
                    local base_x = math.max(1, eff_j.x_mult)
                    mult = mult * (base_x + step * lucky_triggers * p_hit)
                    max_mult = max_mult * (base_x + step * lucky_triggers)
                    min_mult = min_mult * ((p_hit >= 1) and (base_x + step * lucky_triggers) or base_x)
                elseif k == "j_hologram" then
                    mul_m = math.max(1, eff_j.x_mult + (eff_j.ex_num or 0.25) * cards_added)
                elseif k == "j_constellation"
                    or k == "j_campfire" or k == "j_throwback" or k == "j_glass"
                    or k == "j_yorick" or k == "j_hit_the_road" or k == "j_madness"
                    then
                    mul_m = math.max(1, eff_j.x_mult)
                elseif k == "j_caino" then
                    -- Canio keeps its multiplier in ability.caino_xmult, not ability.x_mult
                    mul_m = math.max(1, eff_j.caino_xmult)
                elseif k == "j_loyalty_card" then
                    if env.card_sharp_future then
                        -- forward estimate: x4 every sixth hand, whatever the counter says right now
                        mul_m = 1 + ((eff_j.ex_xmult or 4) - 1) / 6
                    elseif eff_j.loyalty_active then
                        mul_m = eff_j.ex_xmult or 4
                    end
                else
                    -- Generic fallback for modded / remaining vanilla Jokers using ability.chips / mult / x_mult
                    if eff_j.chips > 0 then add_c = eff_j.chips end
                    if eff_j.mult > 0 then add_m = eff_j.mult end
                    if eff_j.x_mult > 1 then mul_m = eff_j.x_mult end
                end

                if add_c ~= 0 then chips = chips + add_c; min_chips = min_chips + add_c; max_chips = max_chips + add_c end
                if add_m ~= 0 then mult = mult + add_m; min_mult = min_mult + add_m; max_mult = max_mult + add_m end
                if mul_m ~= 1 then mult = mult * mul_m; min_mult = min_mult * mul_m; max_mult = max_mult * mul_m end
            end
        end

        -- Baseball Card: x1.5 right after each Uncommon Joker's own effect, before that Joker's Polychrome
        if baseball_count > 0 and j.rarity == 2 then
            local bm = 1.5 ^ baseball_count
            mult = mult * bm; min_mult = min_mult * bm; max_mult = max_mult * bm
        end

        if not j.debuff then
            if j.poly then mult = mult * 1.5; min_mult = min_mult * 1.5; max_mult = max_mult * 1.5 end
        end
    end

    -- 4. OBSERVATORY PLANET 1.5x MULTIPLIERS
    local obs_n = env.obs_planets[hand_name] or 0
    if obs_n > 0 then
        local om = 1.5 ^ obs_n
        mult = mult * om; min_mult = min_mult * om; max_mult = max_mult * om
    end

    -- 5. PLASMA DECK BALANCING
    local function finalize(c, m)
        if env.is_plasma then
            local avg = math.floor((c + m) * 0.5)
            return avg * avg
        end
        return math.floor(c * m)
    end

    local ev_s  = finalize(chips, mult)
    local min_s = finalize(min_chips, min_mult)
    local max_s = finalize(max_chips, max_mult)

    return {
        min = min_s,
        exact = ev_s,
        max = max_s,
        ev = ev_s,
        dollars = dollars,
        hand_name = hand_name,
        scoring_count = n_sc,
        glass_scored = glass_scored,
        face_scored = face_scored,
        enhanced_scored = enhanced_scored,
        twos_scored = twos_scored,
    }
end

return FastSim
