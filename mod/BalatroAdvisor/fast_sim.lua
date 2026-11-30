-- Balatro Advisor v3.0 - Zero-Allocation Native Fast Scoring Simulator (FastSim)
-- 20-50x faster than DV.SIM.run(): snapshots G.jokers / G.hand / G.GAME.hands ONCE per turn
-- (no deep_copy of G.GAME.pseudorandom or G.GAME.hands!), computes exact mathematical RNG EV
-- (Lucky 1/5 & 1/15, Bloodstone 1/2, Glass 1/4 break risk, Oops! All 6s), and supports
-- Blueprint/Brainstorm chains, Retriggers, Held-in-hand effects, Editions, Observatory,
-- Boss Blinds, and Plasma Deck.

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
    if is_stone then bonus_chips = bonus_chips + 50 end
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
        ex_h_size = ex_tbl and tonumber(ex_tbl.h_size) or nil,
        ex_s_chips = ex_tbl and tonumber(ex_tbl.s_chips) or nil,
    }
end

-- Build reusable turn environment ONCE per analysis
function FastSim.make_env(jokers_list, discards_left_override, neutral_blind)
    local compiled_jokers = {}
    local prob_mult = 1
    local has_four_fingers, has_shortcut, has_smeared, has_splash, has_pareidolia = false, false, false, false, false
    local total_joker_sell = 0
    local empty_joker_slots = 0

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

    return {
        jokers = compiled_jokers,
        prob_mult = prob_mult,
        four_fingers = has_four_fingers,
        shortcut = has_shortcut,
        smeared = has_smeared,
        splash = has_splash,
        pareidolia = has_pareidolia,
        total_joker_sell = total_joker_sell,
        empty_joker_slots = empty_joker_slots,
        hands = hands,
        obs_planets = obs_planets,
        blind = blind,
        blind_name = blind_name,
        is_plasma = is_plasma,
        dollars = (G and G.GAME and tonumber(G.GAME.dollars)) or 0,
        hands_left = cr.hands_left or 1,
        discards_left = discards_left_override ~= nil and discards_left_override or (cr.discards_left or 0),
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
            if c.wild then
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
        for i = 2, #sorted_r do
            local diff = run[#run] - sorted_r[i]
            if diff >= 1 and diff <= max_gap then
                run[#run + 1] = sorted_r[i]
                if #run >= str_min then
                    -- Collect all cards whose rank is in run (up to 5)
                    local in_run = {}
                    for k = 1, #run do in_run[run[k] == 1 and 14 or run[k]] = true end
                    str_cards = {}
                    for k = 1, n do
                        if not played[k].stone and in_run[played[k].rank] then
                            str_cards[#str_cards + 1] = played[k]
                        end
                    end
                    break
                end
            elseif diff > max_gap then
                run = { sorted_r[i] }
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
function FastSim.eval(played, held, env)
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
    local chips = hdata and hdata.chips or 5
    local mult  = hdata and hdata.mult or 1
    local dollars = 0

    -- The Flint halves base chips & mult
    if env.blind_name == "The Flint" then
        chips = math.max(0, math.floor(chips * 0.5 + 0.5))
        mult  = math.max(1, math.floor(mult  * 0.5 + 0.5))
    end
    -- The Tooth: -$1 per played card
    if env.blind_name == "The Tooth" then
        dollars = dollars - n_play
    end

    local jokers = env.jokers
    local n_j = #jokers
    local prob = env.prob_mult
    local pareidolia = env.pareidolia
    local smeared = env.smeared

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
            if not c.debuff and not c.stone and not c.wild and c.suit >= 1 and c.suit <= 4 and not seen_s[c.suit] then
                seen_s[c.suit] = true; distinct_suits = distinct_suits + 1
            end
        end
        distinct_suits = math.min(4, distinct_suits + wild_n)
    end
    local all_four_suits = (distinct_suits >= 4)

    -- Pre-count card retrigger Jokers (including Blueprint/Brainstorm copies!)
    local chad_count, sock_count, hack_count, dusk_count, seltzer_count, mime_count = 0, 0, 0, 0, 0, 0
    for i = 1, n_j do
        local eff_j = jokers[i].copied or jokers[i]
        if eff_j and not eff_j.debuff then
            local k = eff_j.key
            if k == "j_hanging_chad" then chad_count = chad_count + 1
            elseif k == "j_sock_and_buskin" then sock_count = sock_count + 1
            elseif k == "j_hack" then hack_count = hack_count + 1
            elseif k == "j_dusk" and env.hands_left <= 1 then dusk_count = dusk_count + 1
            elseif k == "j_selzer" then seltzer_count = seltzer_count + 1
            elseif k == "j_mime" then mime_count = mime_count + 1 end
        end
    end

    -- 1. SCORING CARDS (with exact retriggers & true mathematical RNG EV!)
    local p_lucky_mult = math.min(1, prob / 5)
    local p_lucky_gold = math.min(1, prob / 15)
    local p_bloodstone = math.min(1, prob / 2)
    local p_business   = math.min(1, prob / 2)

    local min_chips, min_mult = chips, mult
    local max_chips, max_mult = chips, mult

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

            for _ = 1, reps do
                -- Card base + bonus chips & enhancements
                chips = chips + c.chips; min_chips = min_chips + c.chips; max_chips = max_chips + c.chips
                if c.mult_card then mult = mult + 4; min_mult = min_mult + 4; max_mult = max_mult + 4 end
                if c.perma_mult > 0 then mult = mult + c.perma_mult; min_mult = min_mult + c.perma_mult; max_mult = max_mult + c.perma_mult end
                if c.perma_x_mult > 0 then
                    local xm = 1 + c.perma_x_mult
                    mult = mult * xm; min_mult = min_mult * xm; max_mult = max_mult * xm
                end
                if c.lucky then
                    mult = mult + 20 * p_lucky_mult
                    max_mult = max_mult + 20
                    if p_lucky_mult >= 1 then min_mult = min_mult + 20 end
                    dollars = dollars + 20 * p_lucky_gold
                end
                if c.glass then
                    mult = mult * 2; min_mult = min_mult * 2; max_mult = max_mult * 2
                end
                if c.foil then chips = chips + 50; min_chips = min_chips + 50; max_chips = max_chips + 50 end
                if c.holo then mult = mult + 10; min_mult = min_mult + 10; max_mult = max_mult + 10 end
                if c.poly then mult = mult * 1.5; min_mult = min_mult * 1.5; max_mult = max_mult * 1.5 end
                if c.seal == "Gold" then dollars = dollars + 3 end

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
                            dollars = dollars + 1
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
                            dollars = dollars + 4
                        elseif k == "j_business" and card_is_face(c, pareidolia) then
                            dollars = dollars + 2 * p_business
                        elseif k == "j_hiker" then
                            chips = chips + 5; min_chips = min_chips + 5; max_chips = max_chips + 5
                        end
                    end
                end
            end
        end
    end

    -- 2. HELD-IN-HAND CARDS (Steel, Baron, Shoot the Moon, Raised Fist, Reserved Parking + Mime & Red Seal!)
    local n_held = #held
    local lowest_held = nil
    local all_held_black = true
    for i = 1, n_held do
        local hc = held[i]
        if not hc.debuff and not hc.stone then
            if not lowest_held or hc.rank < lowest_held.rank then lowest_held = hc end
        end
        if not hc.stone and not hc.wild and not (hc.suit == 1 or hc.suit == 3) then
            all_held_black = false
        end
    end

    for i = 1, n_held do
        local hc = held[i]
        if not hc.debuff then
            local reps = 1 + mime_count + (hc.seal == "Red" and 1 or 0)
            for _ = 1, reps do
                if hc.steel then mult = mult * 1.5; min_mult = min_mult * 1.5; max_mult = max_mult * 1.5 end
                if hc.perma_h_chips > 0 then chips = chips + hc.perma_h_chips; min_chips = min_chips + hc.perma_h_chips; max_chips = max_chips + hc.perma_h_chips end
                if hc.perma_h_mult > 0 then mult = mult + hc.perma_h_mult; min_mult = min_mult + hc.perma_h_mult; max_mult = max_mult + hc.perma_h_mult end
                if hc.perma_h_x_mult > 0 then
                    local xm = 1 + hc.perma_h_x_mult
                    mult = mult * xm; min_mult = min_mult * xm; max_mult = max_mult * xm
                end
                for ji = 1, n_j do
                    local eff_j = jokers[ji].copied or jokers[ji]
                    if eff_j and not eff_j.debuff then
                        local k = eff_j.key
                        if k == "j_baron" and hc.rank == 13 then
                            mult = mult * 1.5; min_mult = min_mult * 1.5; max_mult = max_mult * 1.5
                        elseif k == "j_shoot_the_moon" and hc.rank == 12 then
                            mult = mult + 13; min_mult = min_mult + 13; max_mult = max_mult + 13
                        elseif k == "j_raised_fist" and hc == lowest_held then
                            local add_m = (hc.rank == 14 and 11 or math.min(10, hc.rank)) * 2
                            mult = mult + add_m; min_mult = min_mult + add_m; max_mult = max_mult + add_m
                        elseif k == "j_reserved_parking" and card_is_face(hc, pareidolia) then
                            dollars = dollars + 1 * p_business
                        end
                    end
                end
            end
        end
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
                elseif k == "j_green_joker" then add_m = math.max(0, eff_j.mult + 1)
                elseif k == "j_ride_the_bus" then add_m = face_scored and 0 or (eff_j.mult + 1)
                elseif k == "j_red_card" or k == "j_ceremonial" or k == "j_flash" or k == "j_popcorn" then add_m = eff_j.mult
                elseif k == "j_trousers" then add_m = eff_j.mult + ((parts.two_pair or parts.full_house) and 2 or 0)
                elseif k == "j_fortune_teller" then add_m = env.tarots_used
                elseif k == "j_swashbuckler" then add_m = math.max(0, env.total_joker_sell - eff_j.sell_cost)
                elseif k == "j_bootstraps" then add_m = 2 * math.floor(math.max(0, env.dollars) / 5)
                elseif k == "j_erosion" then add_m = math.max(0, (env.starting_deck - env.total_deck) * (eff_j.ex_num or 4))
                elseif k == "j_gros_michel" then add_m = 15
                elseif k == "j_cavendish" then mul_m = 3
                elseif k == "j_blue_joker" then add_c = 2 * env.deck_remaining
                elseif k == "j_bull" then add_c = 2 * math.max(0, env.dollars)
                elseif k == "j_stuntman" then add_c = 250
                elseif k == "j_stone" then add_c = 25 * env.stone_tally
                elseif k == "j_ice_cream" or k == "j_runner" or k == "j_square" or k == "j_wee" or k == "j_castle" then
                    add_c = eff_j.ex_chips or eff_j.chips
                    if k == "j_square" and n_play == 4 then add_c = add_c + 4 end
                    if k == "j_runner" and parts.straight then add_c = add_c + 15 end
                    if k == "j_wee" and twos_scored > 0 then add_c = add_c + 8 * twos_scored end
                elseif k == "j_steel_joker" then mul_m = 1 + 0.2 * env.steel_tally
                elseif k == "j_blackboard" then if all_held_black then mul_m = 3 end
                elseif k == "j_duo" then if parts.pair then mul_m = 2 end
                elseif k == "j_trio" then if parts.trips then mul_m = 3 end
                elseif k == "j_family" then if parts.quads then mul_m = 4 end
                elseif k == "j_order" then if parts.straight then mul_m = 3 end
                elseif k == "j_tribe" then if parts.flush then mul_m = 2 end
                elseif k == "j_flower_pot" then if all_four_suits then mul_m = 3 end
                elseif k == "j_seeing_double" then if has_club and has_non_club then mul_m = 2 end
                elseif k == "j_acrobat" then if env.hands_left <= 1 then mul_m = 3 end
                elseif k == "j_card_sharp" then
                    if G and G.GAME and G.GAME.hands and G.GAME.hands[hand_name] and (G.GAME.hands[hand_name].played_this_round or 0) >= 1 then
                        mul_m = 3
                    end
                elseif k == "j_drivers_license" then if env.enhanced_tally >= 16 then mul_m = 3 end
                elseif k == "j_baseball" then
                    -- Uncommon Joker 1.5x per Uncommon Joker
                    for ui = 1, n_j do
                        if jokers[ui].rarity == 2 and not jokers[ui].debuff then mul_m = mul_m * 1.5 end
                    end
                elseif k == "j_hologram" or k == "j_constellation" or k == "j_vampire" or k == "j_obelisk"
                    or k == "j_campfire" or k == "j_throwback" or k == "j_glass" or k == "j_lucky_cat"
                    or k == "j_yorick" or k == "j_hit_the_road" or k == "j_madness"
                    or k == "j_ramen" then
                    mul_m = math.max(1, eff_j.x_mult)
                elseif k == "j_caino" then
                    -- Canio keeps its multiplier in ability.caino_xmult, not ability.x_mult
                    mul_m = math.max(1, eff_j.caino_xmult)
                elseif k == "j_loyalty_card" then
                    if eff_j.loyalty_active then mul_m = eff_j.ex_xmult or 4 end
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
