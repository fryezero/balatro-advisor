-- Balatro Advisor v2.4 - Booster Pack Opening Advisor
-- Supports Arcana (Tarot), Celestial (Planet), Spectral, and Standard Packs!
-- Runs in <1ms (zero stutter) using build-aware deck/Joker/hand analysis,
-- and provides 1-click target card highlighting (including Death LEFT/RIGHT ordering!).

local PackAdvisor = {}

local SUITS = { "Spades", "Hearts", "Clubs", "Diamonds" }

local function card_name(card)
    if not card then return "Card" end
    if card.ability and card.ability.name and card.ability.name ~= "" then return card.ability.name end
    if card.config and card.config.center and card.config.center.name then return card.config.center.name end
    return "Card"
end

local function card_key(card)
    return (card and card.config and card.config.center and card.config.center.key) or ""
end

-- Analyze the player's current build (primary poker hand, dominant suit, dominant rank, key Jokers)
function PackAdvisor.get_build_profile(Engine)
    local jokers = (G.jokers and G.jokers.cards) or {}
    local jinfo = Engine.get_joker_info(jokers)
    local ante = (G.GAME and G.GAME.round_resets and G.GAME.round_resets.ante) or 1
    local dollars = (G.GAME and tonumber(G.GAME.dollars)) or 0

    -- Find primary poker hands (forward-looking: weight level + current Joker synergies over stale early plays!)
    local hand_scores = {}
    local hands = (G.GAME and G.GAME.hands) or {}
    local low_discards = ((G.GAME and G.GAME.round_resets and G.GAME.round_resets.discards) or 3) <= 2 or ((G.GAME and tonumber(G.GAME.stake)) or 1) >= 5
    for name, h in pairs(hands) do
        local vis = (SMODS and SMODS.is_poker_hand_visible) and SMODS.is_poker_hand_visible(name) or h.visible
        if vis then
            -- Cap played count contribution so early-ante Flushes don't lock the profile after a Pair/High Card pivot.
            -- Also prevent an accidental off-build Lv.2 pick from a Celestial Pack (played <= 2, lv == 2) from
            -- hijacking primary_hand away from the hand you actually play every round!
            local played_n = tonumber(h.played) or 0
            local lv_n = tonumber(h.level) or 1
            local rare_unplayed = (played_n == 0) and (name == "Straight Flush" or name == "Four of a Kind"
                or name == "Five of a Kind" or name == "Flush House" or name == "Flush Five")
            local accidental_lv = (played_n == 0 and lv_n <= 4) or (lv_n == 2 and played_n <= 2)
            local lv_w = rare_unplayed and 4 or (accidental_lv and 5 or 18)
            local has_supernova = jinfo.by_key["j_supernova"] ~= nil
            local play_score = has_supernova and (played_n * 7.5) or (math.min(played_n, 12) * 5.5 + math.max(0, played_n - 12) * 1.8)
            local s = play_score + (lv_n - 1) * lv_w
            -- Joker build hints
            if jinfo.has_trousers and (name == "Two Pair" or name == "Full House") then s = s + 34 end
            if (jinfo.has_runner or jinfo.has_shortcut or jinfo.by_key["j_order"]) and (name == "Straight" or name == "Straight Flush") then s = s + 34 end
            if (jinfo.has_smeared or jinfo.by_key["j_tribe"] or jinfo.by_key["j_bloodstone"] or jinfo.by_key["j_arrowhead"] or jinfo.by_key["j_onyx_agate"] or jinfo.by_key["j_rough_gem"]) and (name == "Flush" or name == "Flush House" or name == "Flush Five") then s = s + 30 end
            if (jinfo.has_baron or jinfo.has_mime or jinfo.by_key["j_stuntman"] or jinfo.has_green_joker or jinfo.by_key["j_ride_the_bus"] or jinfo.by_key["j_card_sharp"] or jinfo.by_key["j_blackboard"] or jinfo.by_key["j_burnt"]) and (name == "High Card" or name == "Pair") then
                -- Only add Pair/HC pivot bonus strongly when a dedicated Pair/HC engine is present (or multiple scalers)
                local pair_engines = (jinfo.has_baron and 1 or 0) + (jinfo.has_mime and 1 or 0) + (jinfo.by_key["j_stuntman"] and 1 or 0)
                    + (jinfo.has_green_joker and 1 or 0) + (jinfo.by_key["j_ride_the_bus"] and 1 or 0)
                    + (jinfo.by_key["j_card_sharp"] and 1 or 0) + (jinfo.by_key["j_blackboard"] and 1 or 0) + (jinfo.by_key["j_burnt"] and 1 or 0)
                s = s + math.min(54, 18 + (pair_engines - 1) * 16)
            end
            if jinfo.by_key["j_duo"] and name == "Pair" then s = s + 22 end
            if jinfo.by_key["j_trio"] and name == "Three of a Kind" then s = s + 26 end
            if jinfo.by_key["j_family"] and name == "Four of a Kind" then s = s + 30 end
            if jinfo.by_key["j_triboulet"] then
                -- Triboulet (2x per K/Q scored!) wants 4-5 card K/Q hands, NEVER 1-card High Card!
                if name == "Flush Five" or name == "Five of a Kind" or name == "Four of a Kind" or name == "Full House" then s = s + 36
                elseif name == "Two Pair" then s = s + 18
                elseif name == "High Card" then s = s - 24 end
            end
            if jinfo.has_square and (name == "Pair" or name == "Two Pair" or name == "Four of a Kind") then s = s + 14 end
            if jinfo.by_key["j_half"] and (name == "Pair" or name == "Three of a Kind" or name == "High Card") then s = s + 18 end
            if low_discards and not jinfo.by_key["j_triboulet"] then
                -- Blue/Purple/Orange/Gold Stake (-1 discard): commit cleanly to repeatable hands (Pair/Two Pair/High Card)
                -- unless a dedicated Flush/Straight Joker or Checkered Deck is active!
                local is_chk = (G.GAME and G.GAME.selected_back and G.GAME.selected_back.name == "Checkered Deck")
                local dedicated_str = jinfo.has_runner or jinfo.has_shortcut or jinfo.by_key["j_order"] or jinfo.has_four_fingers
                local dedicated_flu = is_chk or jinfo.has_smeared or jinfo.by_key["j_tribe"] or jinfo.by_key["j_bloodstone"] or jinfo.by_key["j_arrowhead"] or jinfo.by_key["j_onyx_agate"] or jinfo.by_key["j_rough_gem"]
                if not dedicated_str and not dedicated_flu then
                    if name == "Pair" then s = s + 14
                    elseif name == "Two Pair" or name == "High Card" then s = s + 8
                    elseif name == "Full House" then s = s - 8
                    elseif name == "Straight" then s = s - 6 end
                end
            end
            -- Nebula Deck / Telescope: guarantee alignment with the most-played hand that Telescope spawns!
            if G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_telescope
                and G.GAME.current_round and G.GAME.current_round.most_played_poker_hand == name then
                s = s + 18
            end
            hand_scores[name] = s
        end
    end

    local CANONICAL_HAND_ORDER = {
        "Flush Five", "Flush House", "Five of a Kind", "Straight Flush",
        "Four of a Kind", "Full House", "Flush", "Straight",
        "Three of a Kind", "Two Pair", "Pair", "High Card",
    }
    local function pick_best_hand(scores)
        local best_name, best_score = "Pair", -1
        for _, name in ipairs(CANONICAL_HAND_ORDER) do
            local s = scores[name]
            if s and s > best_score then best_name = name; best_score = s end
        end
        return best_name, best_score
    end

    local primary_hand, primary_score = pick_best_hand(hand_scores)

    -- Analyze deck composition (suit bias, rank bias, and single god-card target identity!)
    local suit_counts = { Spades = 0, Hearts = 0, Clubs = 0, Diamonds = 0 }
    local rank_counts = {}
    local deck_size = 0
    local god_rank, god_suit, god_score = nil, nil, 0
    if G.playing_cards then
        for _, c in ipairs(G.playing_cards) do
            deck_size = deck_size + 1
            if c.base and not (c.ability and c.ability.effect == "Stone Card") then
                if c.base.suit and suit_counts[c.base.suit] then
                    suit_counts[c.base.suit] = suit_counts[c.base.suit] + 1
                end
                if c.base.id then
                    rank_counts[c.base.id] = (rank_counts[c.base.id] or 0) + 1
                end
                -- Track the single strongest special card in the deck (Red Seal / Poly / Steel King / Glass Face)
                local gs = (c.seal == "Red" and 60 or 0) + ((c.edition and c.edition.polychrome) and 50 or 0)
                local eff = c.ability and c.ability.effect
                if eff == "Steel Card" then gs = gs + 30 elseif eff == "Glass Card" then gs = gs + 28 end
                if c.base.id == 13 and (jinfo.has_baron or jinfo.by_key["j_triboulet"]) then gs = gs + 35 end
                if c.base.id == 12 and jinfo.by_key["j_triboulet"] then gs = gs + 30 end
                if gs > god_score then god_score = gs; god_rank = c.base.id; god_suit = c.base.suit end
            end
        end
    end

    -- Secret-Hand Scaling Pivot: once Flush Five / Five of a Kind / Flush House is unlocked & deck-fixed
    -- (>= 7 of a rank or Triboulet/Idol/Sock+Glass), pivot Planet/Telescope priority to Eris/Planet X/Ceres!
    local max_r_cnt, glass_cnt = 0, 0
    for _, cnt in pairs(rank_counts) do if cnt > max_r_cnt then max_r_cnt = cnt end end
    for _, c in ipairs(deck or {}) do
        if c.ability and c.ability.effect == "Glass Card" then glass_cnt = glass_cnt + 1 end
    end
    local retrig_glass_endless = (Engine.is_endless_mode and Engine.is_endless_mode())
        and (jinfo.by_key["j_sock_and_buskin"] or jinfo.by_key["j_dusk"]) and glass_cnt >= 4
    if max_r_cnt >= 7 or jinfo.by_key["j_triboulet"] or jinfo.by_key["j_idol"] or retrig_glass_endless then
        local big = (max_r_cnt >= 7 or retrig_glass_endless)
        if hand_scores["Flush Five"] then hand_scores["Flush Five"] = hand_scores["Flush Five"] + (big and 38 or 20) end
        if hand_scores["Five of a Kind"] then hand_scores["Five of a Kind"] = hand_scores["Five of a Kind"] + (big and 30 or 14) end
        if hand_scores["Flush House"] then hand_scores["Flush House"] = hand_scores["Flush House"] + (big and 22 or 10) end
        if retrig_glass_endless and hand_scores["Four of a Kind"] then
            hand_scores["Four of a Kind"] = hand_scores["Four of a Kind"] + 16
        end
        primary_hand, primary_score = pick_best_hand(hand_scores)
    end

    local dom_suit, dom_suit_n = "Spades", 0
    for _, s in ipairs(SUITS) do
        local bonus = 0
        if s == "Hearts" and (jinfo.by_key["j_bloodstone"] or jinfo.by_key["j_lusty_joker"]) then bonus = 8 end
        if s == "Spades" and (jinfo.by_key["j_arrowhead"] or jinfo.by_key["j_wrathful_joker"]) then bonus = 8 end
        if s == "Clubs" and (jinfo.by_key["j_onyx_agate"] or jinfo.by_key["j_gluttenous_joker"] or jinfo.by_key["j_blackboard"]) then bonus = 8 end
        if s == "Diamonds" and (jinfo.by_key["j_rough_gem"] or jinfo.by_key["j_greedy_joker"]) then bonus = 8 end
        if suit_counts[s] + bonus > dom_suit_n then
            dom_suit = s
            dom_suit_n = suit_counts[s] + bonus
        end
    end

    local dom_rank, dom_rank_n = 14, 0
    for r = 14, 2, -1 do
        local cnt = rank_counts[r]
        if cnt then
            local bonus = 0
            if r == 13 and (jinfo.has_baron or jinfo.by_key["j_triboulet"]) then bonus = 10 end
            if r == 12 and (jinfo.has_shoot_the_moon or jinfo.by_key["j_triboulet"]) then bonus = 8 end
            if r == 2 and jinfo.has_wee then bonus = 10 end
            if r == 14 and jinfo.by_key["j_scholar"] then bonus = 6 end
            if cnt + bonus > dom_rank_n then
                dom_rank = r
                dom_rank_n = cnt + bonus
            end
        end
    end

    local non_eternal_jokers = 0
    local uneditioned_jokers = 0
    local total_joker_sell = 0
    for _, j in ipairs(jokers) do
        if not (j.ability and j.ability.eternal) then non_eternal_jokers = non_eternal_jokers + 1 end
        if not j.edition then uneditioned_jokers = uneditioned_jokers + 1 end
        total_joker_sell = total_joker_sell + (tonumber(j.sell_cost) or 0)
    end
    local joker_limit = (G.jokers and G.jokers.config and G.jokers.config.card_limit) or 5
    local free_joker_slots = joker_limit - #jokers

    local cons_limit = (G.consumeables and G.consumeables.config and G.consumeables.config.card_limit) or 2
    local free_cons_slots = cons_limit - #(G.consumeables and G.consumeables.cards or {})

    local deck_name = (G.GAME and G.GAME.selected_back and G.GAME.selected_back.name) or ""
    local is_plasma = (deck_name == "Plasma Deck")
    local is_painted = (deck_name == "Painted Deck") or (((G.hand and G.hand.config and G.hand.config.card_limit) or 8) >= 10)
    local cfg = Engine.get_config and Engine.get_config() or {}
    local is_endless = (Engine.is_endless_mode and Engine.is_endless_mode()) or (cfg.goal_mode == "ENDLESS")

    return {
        jinfo = jinfo,
        ante = ante,
        dollars = dollars,
        deck_name = deck_name,
        is_plasma = is_plasma,
        is_painted = is_painted,
        is_endless = is_endless,
        hand_scores = hand_scores,
        primary_hand = primary_hand,
        suit_counts = suit_counts,
        rank_counts = rank_counts,
        deck_size = deck_size,
        dom_suit = dom_suit,
        dom_rank = dom_rank,
        god_rank = (god_score >= 60) and god_rank or nil,
        god_suit = (god_score >= 60) and god_suit or nil,
        has_red_card = jinfo.by_key["j_red_card"] ~= nil,
        has_hologram = jinfo.by_key["j_hologram"] ~= nil,
        has_constellation = jinfo.by_key["j_constellation"] ~= nil,
        has_fortune_teller = jinfo.by_key["j_fortune_teller"] ~= nil,
        has_vampire = jinfo.has_vampire,
        non_eternal_jokers = non_eternal_jokers,
        uneditioned_jokers = uneditioned_jokers,
        total_joker_sell = total_joker_sell,
        free_joker_slots = free_joker_slots,
        free_cons_slots = free_cons_slots,
    }
end

-- Score how good a playing card is to UPGRADE/KEEP/COPY in the player's build
local function build_score_raw(card, prof)
    local s = 0
    local eff = card.ability and card.ability.effect
    local r = card.base and card.base.id or 0
    local suit = card.base and card.base.suit or ""

    -- Seals (Blue Seal is #1 for Ante 8 scaling; Red Seal is #1 for Endless & Baron/Triboulet/Photochad!)
    local exp_retrig = prof.is_endless or prof.jinfo.has_baron or prof.jinfo.has_mime
        or prof.jinfo.by_key["j_triboulet"] or prof.jinfo.by_key["j_idol"]
        or (prof.jinfo.by_key["j_photograph"] and prof.jinfo.by_key["j_hanging_chad"])
    if card.seal == "Blue" then s = s + (prof.is_endless and prof.ante >= 8 and 52 or 64)
    elseif card.seal == "Red" then s = s + (exp_retrig and 78 or 58)
    elseif card.seal == "Purple" then s = s + 40
    elseif card.seal == "Gold" then s = s + 26 end

    -- Editions
    if card.edition then
        if card.edition.polychrome then s = s + (prof.is_endless and 68 or 55)
        elseif card.edition.holo then s = s + ((prof.is_plasma and prof.ante <= 5) and 22 or 30)
        elseif card.edition.foil then s = s + ((prof.is_plasma and prof.ante <= 5) and 38 or 18) end
    end

    -- Enhancements (Plasma Deck values Bonus/Stone chips much higher early; Painted/Endless/Baron boosts Steel & Glass!)
    if eff == "Glass Card" then s = s + (exp_retrig and 48 or 30)
    elseif eff == "Steel Card" then s = s + ((prof.jinfo.has_baron or prof.jinfo.has_mime) and 56 or (prof.is_painted and 42 or (prof.is_endless and 42 or 32)))
    elseif eff == "Gold Card" then s = s + ((prof.is_painted or prof.jinfo.has_mime) and 28 or 18)
    elseif eff == "Lucky Card" then s = s + 14
    elseif eff == "Bonus Card" then s = s + ((prof.is_plasma and prof.ante <= 5) and 28 or 12)
    elseif eff == "Mult Card" or eff == "Wild Card" then s = s + 12
    elseif eff == "Stone Card" then s = s + ((prof.is_plasma and prof.ante <= 5) and 32 or 10) end

    -- Build & Joker synergies
    local ji = prof.jinfo
    if r == 13 and (ji.has_baron or ji.by_key["j_triboulet"] or ji.by_key["j_sock_and_buskin"]) then s = s + 26 end
    if r == 12 and (ji.has_shoot_the_moon or ji.by_key["j_triboulet"] or ji.by_key["j_sock_and_buskin"]) then s = s + 22 end
    if (r == 11 or r == 12 or r == 13) and (ji.by_key["j_photograph"] or ji.by_key["j_smiley"] or ji.by_key["j_scary_face"] or ji.by_key["j_business"] or ji.by_key["j_reserved_parking"]) then s = s + 16 end
    if r == 2 and ji.has_wee then s = s + 28 end
    if r == 14 and ji.by_key["j_scholar"] then s = s + 16 end
    if (r == 2 or r == 3 or r == 4 or r == 5) and ji.by_key["j_hack"] then s = s + 16 end
    if (r == 14 or r == 2 or r == 3 or r == 5 or r == 8) and ji.by_key["j_fibonacci"] then s = s + 12 end
    if suit == prof.dom_suit and (prof.primary_hand == "Flush" or prof.primary_hand == "Flush House" or prof.primary_hand == "Flush Five" or prof.suit_counts[prof.dom_suit] >= 16) then
        s = s + 14
    end
    if r == prof.dom_rank and (prof.rank_counts[prof.dom_rank] or 0) >= 5 then
        s = s + 12
    end
    if prof.god_rank and r == prof.god_rank then
        s = s + 16
        if prof.god_suit and suit == prof.god_suit then s = s + 10 end
    end
    -- Penalize face cards as soon as Ride the Bus is owned (even at +0 Mult!) so Hanged Man/Death remove faces
    if ji.by_key["j_ride_the_bus"] and (r == 11 or r == 12 or r == 13) then s = s - 28 end

    s = s + ((card.base and card.base.nominal) or 0) * 0.6
    return s
end

local function playing_card_build_score(card, prof)
    if not card or card.facing == "back" then return -10 end
    return build_score_raw(card, prof)
end

-- Helper: pick best upgrade targets in G.hand.cards for a given enhancement/seal/tarot
local function pick_hand_targets(hand_cards, prof, count, mode)
    local visible = {}
    for _, c in ipairs(hand_cards or {}) do
        if c.facing ~= "back" then visible[#visible + 1] = c end
    end
    if #visible == 0 then return {} end

    local scored = {}
    for _, c in ipairs(visible) do
        local base_s = playing_card_build_score(c, prof)
        local eff = c.ability and c.ability.effect
        local has_enh = eff and eff ~= "Base" and eff ~= ""
        local r = c.base and c.base.id or 0
        local suit = c.base and c.base.suit or ""
        local prio = base_s

        if mode == "weakest" then
            -- Lowest value cards first (for Hanged Man / Death victim / Purple Seal)
            prio = -base_s
        elseif mode == "unenhanced_best" then
            -- Prefer upgrading strong unenhanced cards (don't overwrite Glass/Steel/Gold!)
            if has_enh then prio = prio - 40 end
        elseif mode == "steel" then
            -- Best card to HOLD in hand (King for Baron, Red Seal, Polychrome; allow upgrading cheap Bonus/Mult/Lucky!)
            if eff == "Steel Card" or eff == "Glass Card" or eff == "Stone Card" then prio = prio - 90
            elseif eff == "Gold Card" and not prof.jinfo.has_baron then prio = prio - 45
            elseif has_enh then prio = prio - 12 end
            if c.seal == "Red" then prio = prio + 48 end
            if c.edition and c.edition.polychrome then prio = prio + 32 end
            if prof.jinfo.has_baron and r == 13 then prio = prio + 65 end
            if prof.god_rank and r == prof.god_rank then prio = prio + 22 end
        elseif mode == "glass" then
            -- Best card to PLAY & retrigger (Red Seal, Polychrome, Face for Photo/Chad/Sock/Triboulet; allow upgrading cheap enh!)
            if eff == "Steel Card" or eff == "Glass Card" or eff == "Stone Card" then prio = prio - 95
            elseif has_enh then prio = prio - 12 end
            if c.seal == "Red" then prio = prio + 52 end
            if c.edition and c.edition.polychrome then prio = prio + 35 end
            if prof.god_rank and r == prof.god_rank then prio = prio + 24 end
            if (r == 11 or r == 12 or r == 13) and (prof.jinfo.by_key["j_photograph"] or prof.jinfo.by_key["j_sock_and_buskin"] or prof.jinfo.by_key["j_triboulet"]) then
                prio = prio + 30
            end
        elseif mode == "seal_best" then
            -- Best unsealed card (for Red Seal / Blue Seal / Gold Seal)
            if c.seal then prio = prio - 80 end
        elseif mode == "edition_best" then
            -- Best uneditioned card (for Aura)
            if c.edition then prio = prio - 80 end
        elseif mode == "strength" then
            -- Upgrade cards 1 rank below dom_rank (e.g., Q -> K for Baron!) or most common rank in deck
            local nr = (r >= 14) and 2 or (r + 1)
            prio = (prof.rank_counts[nr] or 0) * 10
            if nr == 13 and (prof.jinfo.has_baron or prof.jinfo.by_key["j_triboulet"]) then prio = prio + 60 end
            if nr == 12 and (prof.jinfo.has_shoot_the_moon or prof.jinfo.by_key["j_triboulet"]) then prio = prio + 40 end
            if nr == 14 then prio = prio + 15 end
            if prof.jinfo.by_key["j_ride_the_bus"] then
                if nr == 11 then prio = -120 -- NEVER turn a 10 into a Jack (face card!)
                elseif r == 13 then prio = prio + 45 end -- Turn King into Ace (removes a face card!)
            end
            if eff == "Stone Card" then prio = -100 end
        elseif mode == "suit_Spades" or mode == "suit_Hearts" or mode == "suit_Clubs" or mode == "suit_Diamonds" then
            local target_suit = mode:sub(6)
            if suit == target_suit or eff == "Wild Card" or eff == "Stone Card" then
                prio = -200
            else
                prio = base_s + 20 + ((prof.god_rank and r == prof.god_rank) and 35 or 0)
            end
        end

        scored[#scored + 1] = { card = c, prio = prio }
    end

    table.sort(scored, function(a, b)
        if a.prio ~= b.prio then return a.prio > b.prio end
        return (a.card.sort_id or 0) < (b.card.sort_id or 0)
    end)
    local out = {}
    for i = 1, math.min(count, #scored) do
        if scored[i].prio > -150 then
            out[#out + 1] = scored[i].card
        end
    end
    return out
end

-- Average best-play score over sample hands from the deck, optionally with one hand type levelled up.
-- The same hands are used for every call (fixed seed), so differences between Planets are not noise.
local function planet_sim_gains(Engine, hand_types)
    local deck = G.playing_cards
    if not Engine.find_best_play or not Engine.fast_sim or not deck or #deck < 8 or not G.GAME.hands then return nil end
    local cfg = Engine.get_config and Engine.get_config() or {}
    -- opt-in: measured slightly worse than the build heuristic (400 paired runs), kept for experiments
    if cfg.planet_sim ~= true then return nil end
    local jokers = (G.jokers and G.jokers.cards) or {}
    local jinfo = Engine.get_joker_info(jokers)
    local hsz = math.min((G.hand and G.hand.config and G.hand.config.card_limit) or 8, #deck)
    local rs = 7919
    local function rnd(a, b)
        rs = (rs * 48271) % 2147483647
        return a + (rs - 1) % (b - a + 1)
    end
    local pool = {}
    for i, c in ipairs(deck) do pool[i] = setmetatable({ facing = "front" }, { __index = c }) end
    local hands = {}
    for k = 1, 14 do
        for j = 1, hsz do
            local r = rnd(j, #pool)
            pool[j], pool[r] = pool[r], pool[j]
        end
        local h = {}
        for j = 1, hsz do h[j] = pool[j] end
        hands[k] = h
    end
    if Engine.push_no_yield then Engine.push_no_yield() end
    local function avg()
        local env = Engine.fast_sim.make_env(jokers, nil, true)
        local cc, sum = {}, 0
        for _, h in ipairs(hands) do
            local r = Engine.find_best_play(h, jokers, true, jinfo, nil, nil, nil, true, true, env, cc)
            sum = sum + math.log(math.max(1, r and r.ev or 0))
        end
        return sum / #hands
    end
    local ok, base = pcall(avg)
    local gains = {}
    if ok then
        for _, ht in ipairs(hand_types) do
            local h = G.GAME.hands[ht]
            if h and gains[ht] == nil then
                local lv, ch, mu = h.level, h.chips, h.mult
                h.level, h.chips, h.mult = lv + 1, ch + (h.l_chips or 0), mu + (h.l_mult or 0)
                local ok2, v = pcall(avg)
                h.level, h.chips, h.mult = lv, ch, mu
                -- average % increase in score (log scale)
                gains[ht] = ok2 and (math.exp(v - base) - 1) * 100 or 0
            end
        end
    end
    if Engine.pop_no_yield then Engine.pop_no_yield() end
    return ok and gains or nil
end

-- ============================================================
-- 1. CELESTIAL PACK (Planets)
-- ============================================================
local function analyze_planet_pack(Engine, pack_cards, prof)
    local best = nil
    local offered = {}
    for _, c in ipairs(pack_cards) do
        local ht = c.ability and c.ability.consumeable and c.ability.consumeable.hand_type
        if ht then offered[#offered + 1] = ht end
    end
    -- Simulated value of each offered Planet: how much it raises the score of hands drawn from this
    -- deck with these Jokers. Ties and near-ties fall back to the build heuristic below.
    local sim = planet_sim_gains(Engine, offered)
    for _, c in ipairs(pack_cards) do
        local key = card_key(c)
        if key == "c_black_hole" then
            best = { card = c, score = 200, note = "Upgrades ALL hands +1 Lv!", targets = {} }
            break
        end
        local ht = c.ability and c.ability.consumeable and c.ability.consumeable.hand_type
        if ht then
            local h = G.GAME and G.GAME.hands and G.GAME.hands[ht]
            local s = (prof.hand_scores[ht] or 0) + (prof.has_constellation and 20 or 0)
            if sim and sim[ht] then s = sim[ht] * 4 + s * 0.25 end
            local note = string.format("%s Lv.%d -> %d (+%dC, +%dM)",
                ht, (h and h.level or 1), (h and h.level or 1) + 1,
                (h and h.l_chips or 0), (h and h.l_mult or 0))
            if not best or s > best.score then
                best = { card = c, score = s, note = note, hand_type = ht, targets = {} }
            end
        end
    end

    -- Check Red Card skip (if best planet isn't a build hand)
    if prof.has_red_card and (not best or best.score < 16) then
        return {
            is_pack = true, pack_type = "PLANET", action = "SKIP",
            headline = "SKIP PACK -> +3 Mult (Red Card)",
            subline = best and ("Offered " .. card_name(best.card) .. " doesn't match your build (" .. prof.primary_hand .. ")") or "Take Red Card scaling",
            pick_card = best and best.card, targets = {},
        }
    end

    if best then
        return {
            is_pack = true, pack_type = "PLANET", action = "PICK",
            headline = "PICK: " .. card_name(best.card) .. " - " .. best.note,
            subline = "Primary build hand: " .. prof.primary_hand .. (prof.has_constellation and "  |  +0.1x Constellation" or ""),
            pick_card = best.card, targets = {},
        }
    end
    return nil
end

-- ============================================================
-- 2. STANDARD PACK (Playing Cards)
-- ============================================================
local function analyze_standard_pack(Engine, pack_cards, prof)
    local best = nil
    for _, c in ipairs(pack_cards) do
        local s = playing_card_build_score(c, prof)
        local traits = {}
        if c.seal then traits[#traits + 1] = c.seal .. " Seal" end
        if c.edition then
            if c.edition.polychrome then traits[#traits + 1] = "Poly"
            elseif c.edition.holo then traits[#traits + 1] = "Holo"
            elseif c.edition.foil then traits[#traits + 1] = "Foil" end
        end
        local eff = c.ability and c.ability.effect
        if eff and eff ~= "Base" and eff ~= "" then traits[#traits + 1] = eff:gsub(" Card", "") end
        local label = Engine.format_cards({ c })
        local note = (#traits > 0) and table.concat(traits, " + ") or "Plain card"

        if not best or s > best.score then
            best = { card = c, score = s, label = label, note = note, has_special = (#traits > 0) }
        end
    end

    -- Skip weak/plain deck-bloat cards unless holding Hologram (+0.25x per added card!).
    -- In Endless Ante 8+ with an exponential core, stop adding plain bloat for Hologram once >= 4x!
    local holo_j = prof.jinfo.by_key["j_hologram"]
    local holo_xm = holo_j and (tonumber(holo_j.ability and holo_j.ability.x_mult) or 1) or 1
    local has_exp_e = prof.jinfo.has_baron or prof.jinfo.has_mime or prof.jinfo.by_key["j_triboulet"]
        or prof.jinfo.by_key["j_idol"] or prof.jinfo.by_key["j_sock_and_buskin"]
        or (prof.jinfo.by_key["j_photograph"] and prof.jinfo.by_key["j_hanging_chad"])
    local holo_add_any = prof.has_hologram and not (prof.is_endless and prof.ante >= 8 and holo_xm >= 4.0 and has_exp_e)
    local skip_threshold = holo_add_any and -50 or (prof.is_endless and 54 or (prof.has_red_card and 42 or 34))
    if not best or (not holo_add_any and best.score < skip_threshold) then
        local skip_reason = prof.has_red_card and "SKIP -> +3 Mult (Red Card)" or "SKIP STANDARD PACK - Avoid deck bloat"
        return {
            is_pack = true, pack_type = "STANDARD", action = "SKIP",
            headline = skip_reason,
            subline = best and ("Best offered: " .. best.label .. " (" .. best.note .. ") - not worth diluting deck") or "No strong cards",
            pick_card = best and best.card, targets = {},
        }
    end

    local holo_tag = prof.has_hologram and " (+0.25x Hologram!)" or ""
    return {
        is_pack = true, pack_type = "STANDARD", action = "PICK",
        headline = string.format("PICK: %s (%s)%s", best.label, best.note, holo_tag),
        subline = string.format("Deck size: %d  |  Primary: %s", prof.deck_size, prof.primary_hand),
        pick_card = best.card, targets = {},
    }
end

-- ============================================================
-- 3. ARCANA & SPECTRAL PACKS (Tarots & Spectrals with Hand Targets!)
-- ============================================================
-- Long-term (deck/build) value of one Tarot or Spectral card, with the hand cards it should target.
-- Used for Arcana/Spectral pack picks and for consumables already held.
local function score_tarot_or_spectral(Engine, c, prof, hand_cards, is_spectral, is_endless)
    do
        local key = card_key(c)
        local score = 10
        local note = ""
        local targets = {}
        local is_death = false

        if key == "c_soul" then
            score = prof.free_joker_slots > 0 and 200 or (prof.non_eternal_jokers > 0 and 150 or 5)
            note = prof.free_joker_slots > 0 and "LEGENDARY JOKER!" or "LEGENDARY JOKER! (Sell 1 Joker first)"
        elseif key == "c_black_hole" then
            score = 185; note = "Upgrades ALL hands +1 Lv!"
        elseif key == "c_immolate" then
            score = (prof.ante <= 6 and 92 or 65) + (prof.jinfo.by_key["j_erosion"] and 25 or 0)
            note = "+$20 & thins 5 cards"
        elseif key == "c_trance" then
            targets = pick_hand_targets(hand_cards, prof, 1, "seal_best")
            score = #targets > 0 and (prof.ante <= 6 and 100 or 86) or 5
            note = "Blue Seal (free Planet/rd!)"
        elseif key == "c_deja_vu" then
            targets = pick_hand_targets(hand_cards, prof, 1, "seal_best")
            score = #targets > 0 and 95 or 5
            note = "Red Seal (retriggers card!)"
        elseif key == "c_talisman" then
            targets = pick_hand_targets(hand_cards, prof, 1, "seal_best")
            score = #targets > 0 and 62 or 5
            note = "Gold Seal (+$3 when played)"
        elseif key == "c_medium" then
            targets = pick_hand_targets(hand_cards, prof, 1, "weakest")
            score = #targets > 0 and 68 or 5
            note = "Purple Seal (free Tarot on discard)"
        elseif key == "c_cryptid" then
            targets = pick_hand_targets(hand_cards, prof, 1, "best")
            score = (#targets > 0 and (78 + (prof.has_hologram and 35 or 0))) or 5
            note = "Create 2 copies of best card!"
        elseif key == "c_aura" then
            targets = pick_hand_targets(hand_cards, prof, 1, "edition_best")
            score = #targets > 0 and 74 or 5
            note = "Add Foil/Holo/Polychrome"
        elseif key == "c_ectoplasm" then
            local hlim = (G.hand and G.hand.config and G.hand.config.card_limit) or 8
            local needs_hand_size = (prof.primary_hand == "Straight" or prof.primary_hand == "Flush"
                or prof.primary_hand == "Full House" or prof.primary_hand == "Straight Flush"
                or prof.primary_hand == "Flush House" or prof.primary_hand == "Flush Five")
            if prof.uneditioned_jokers <= 0 then
                score = 2; note = "All Jokers already have editions"
            elseif prof.is_painted and hlim >= 9 then
                score = 95; note = "Negative Joker (+1 slot on Painted Deck!)"
            elseif needs_hand_size and hlim <= 8 and not is_endless then
                score = 18; note = "-1 hand size hurts " .. prof.primary_hand .. " draws"
            else
                score = (prof.free_joker_slots <= 0 and hlim >= 7) and 76 or (hlim >= 8 and 52 or 15)
                note = "Negative Joker (-1 hand size)"
            end
        elseif key == "c_ankh" then
            if prof.non_eternal_jokers <= 1 and #(G.jokers and G.jokers.cards or {}) >= 1 then
                score = 88; note = "Duplicates your Joker safely!"
            else
                score = -20; note = "WARNING: Destroys other Jokers!"
            end
        elseif key == "c_hex" then
            if prof.uneditioned_jokers <= 0 then
                score = 2; note = "No Joker without an edition"
            elseif prof.non_eternal_jokers <= 1 and #(G.jokers and G.jokers.cards or {}) >= 1 then
                score = 82; note = "Polychrome 1.5x safely!"
            else
                score = -20; note = "WARNING: Destroys other Jokers!"
            end
        elseif key == "c_wraith" then
            -- needs an empty Joker slot, and costs all your cash
            score = (prof.free_joker_slots > 0) and ((prof.dollars <= 6) and 68 or (prof.dollars <= 12 and 35 or -10)) or -10
            note = "Rare Joker (sets cash to $0!)"
        elseif key == "c_sigil" then
            score = (prof.primary_hand == "Flush" or prof.ante <= 3) and 58 or 28
            note = "All hand cards -> 1 suit"
        elseif key == "c_ouija" then
            score = 6; note = "All -> 1 rank, but -1 hand size for the rest of the run"
        elseif key == "c_familiar" or key == "c_grim" or key == "c_incantation" then
            if key == "c_familiar" and (prof.jinfo.by_key["j_ride_the_bus"] or prof.deck_name == "Abandoned Deck") then
                score = 4; note = "Adds face cards (hurts Bus / Abandoned Deck)"
            else
                score = 38 + (prof.has_hologram and 45 or 0)
                note = prof.has_hologram and "Hologram fuel (+enhanced cards)" or "Adds enhanced cards"
            end
        -- Tarots
        elseif key == "c_hermit" then
            local gain = math.min(20, math.max(0, prof.dollars))
            score = gain * 4.5
            note = string.format("Instant +$%d!", gain)
        elseif key == "c_temperance" then
            local gain = math.min(50, prof.total_joker_sell)
            score = gain * 4.2
            note = string.format("Instant +$%d!", gain)
        elseif key == "c_death" then
            local best_src = pick_hand_targets(hand_cards, prof, 1, "best")
            local best_vic = pick_hand_targets(hand_cards, prof, 1, "weakest")
            if #best_src == 1 and #best_vic == 1 and best_src[1] ~= best_vic[1] then
                targets = { best_vic[1], best_src[1] } -- LEFT = victim, RIGHT = source
                is_death = true
                -- Scale Death by actual target card quality: S-tier on Seals/Editions/Glass/Steel (80-103),
                -- modest (~53) when merely copying a plain card so Hermit/Temperance/Hanged Man/Justice win!
                local src_s = math.max(0, playing_card_build_score(best_src[1], prof))
                score = 48 + math.min(55, src_s * 0.75)
                note = "Copy " .. Engine.format_cards({ best_src[1] }) .. " onto " .. Engine.format_cards({ best_vic[1] })
            else
                score = 10; note = "Need 2 cards in hand"
            end
        elseif key == "c_hanged_man" then
            if prof.jinfo.by_key["j_caino"] then
                -- Canio (+1x Mult per destroyed face card!): prioritize destroying plain Face Cards (J/Q/K)!
                local face_t = {}
                for _, tc in ipairs(hand_cards or {}) do
                    local r = tc.base and tc.base.id or 0
                    local eff = tc.ability and tc.ability.effect
                    local keep_sp = (tc.seal == "Red" or tc.seal == "Blue")
                        or (tc.edition and tc.edition.polychrome)
                        or (eff == "Steel Card" or eff == "Glass Card")
                    if r >= 11 and r <= 13 and not keep_sp and not tc.debuff and tc.facing ~= "back" then
                        face_t[#face_t + 1] = tc
                        if #face_t >= 2 then break end
                    end
                end
                if #face_t > 0 then
                    targets = face_t
                    if #targets < 2 then
                        for _, wk in ipairs(pick_hand_targets(hand_cards, prof, 2, "weakest")) do
                            if wk ~= targets[1] then targets[#targets + 1] = wk; break end
                        end
                    end
                    score = 72 + #face_t * 38 + (prof.jinfo.by_key["j_erosion"] and 20 or 0)
                    note = string.format("Feed Canio +%dx Mult (destroy %d face%s!)", #face_t, #face_t, #face_t > 1 and "s" or "")
                else
                    targets = pick_hand_targets(hand_cards, prof, 2, "weakest")
                    score = #targets > 0 and (68 + (prof.jinfo.by_key["j_erosion"] and 25 or 0)) or 5
                    note = "Destroy " .. #targets .. " weak cards (thin deck!)"
                end
            else
                targets = pick_hand_targets(hand_cards, prof, 2, "weakest")
                score = #targets > 0 and (68 + (prof.jinfo.by_key["j_erosion"] and 25 or 0)) or 5
                note = "Destroy " .. #targets .. " weak cards (thin deck!)"
            end
        elseif key == "c_justice" then
            targets = pick_hand_targets(hand_cards, prof, 1, "glass")
            local glass_syn = (prof.jinfo.by_key["j_triboulet"] or prof.jinfo.by_key["j_idol"]
                or prof.jinfo.by_key["j_sock_and_buskin"] or prof.jinfo.by_key["j_dusk"]
                or (prof.jinfo.by_key["j_photograph"] and prof.jinfo.by_key["j_hanging_chad"])) and 24 or 0
            score = #targets > 0 and (66 + glass_syn) or 5
            note = "Glass 2x Mult"
        elseif key == "c_chariot" then
            targets = pick_hand_targets(hand_cards, prof, 1, "steel")
            score = #targets > 0 and (64 + (prof.jinfo.has_baron and 28 or 0) + (prof.jinfo.has_mime and 24 or 0)) or 5
            note = "Steel 1.5x held in hand"
        elseif key == "c_devil" then
            targets = pick_hand_targets(hand_cards, prof, 1, "unenhanced_best")
            score = #targets > 0 and (prof.ante <= 5 and 54 or 32) or 5
            note = "Gold Card (+$3 held)"
        elseif key == "c_empress" then
            targets = pick_hand_targets(hand_cards, prof, 2, "unenhanced_best")
            score = #targets > 0 and (prof.ante <= 4 and 54 or 34) + (prof.has_vampire and 20 or 0) or 5
            note = "+4 Mult on 2 cards"
        elseif key == "c_heirophant" then
            targets = pick_hand_targets(hand_cards, prof, 2, "unenhanced_best")
            score = #targets > 0 and ((prof.is_plasma and prof.ante <= 5) and 68 or (prof.ante <= 4 and 50 or 32)) + (prof.has_vampire and 20 or 0) or 5
            note = "+30 Chips on 2 cards"
        elseif key == "c_magician" then
            targets = pick_hand_targets(hand_cards, prof, 2, "unenhanced_best")
            score = #targets > 0 and (46 + (prof.jinfo.by_key["j_lucky_cat"] and 45 or 0) + (prof.jinfo.by_key["j_oops"] and 25 or 0)) or 5
            note = "Lucky (+20M / +$20 chance)"
        elseif key == "c_strength" then
            targets = pick_hand_targets(hand_cards, prof, 2, "strength")
            score = #targets > 0 and (52 + (prof.jinfo.has_baron and 24 or 0)) or 5
            note = "Rank +1 on 2 cards"
        elseif key == "c_star" or key == "c_moon" or key == "c_sun" or key == "c_world" then
            local smap = { c_star = "Diamonds", c_moon = "Clubs", c_sun = "Hearts", c_world = "Spades" }
            local sname = smap[key]
            targets = pick_hand_targets(hand_cards, prof, 3, "suit_" .. sname)
            local is_dom = (sname == prof.dom_suit)
            local suit_absent = (prof.suit_counts[sname] or 0) == 0
            local wants_black = prof.jinfo.by_key["j_blackboard"] and (sname == "Spades" or sname == "Clubs")
            if #targets == 0 then
                score = 5
            elseif suit_absent and not wants_black and not prof.jinfo.by_key["j_flower_pot"] and not (sname == "Clubs" and prof.jinfo.by_key["j_seeing_double"]) then
                score = 8 -- Don't introduce an absent suit into Checkered Deck!
            else
                score = (is_dom and 60 or 26) + (wants_black and 18 or 0)
            end
            note = "Convert 3 cards -> " .. sname
        elseif key == "c_lovers" then
            targets = pick_hand_targets(hand_cards, prof, 1, "unenhanced_best")
            score = #targets > 0 and 30 or 5
            note = "Wild suit"
        elseif key == "c_tower" then
            targets = pick_hand_targets(hand_cards, prof, 1, "weakest")
            local plasma_stone = (prof.is_plasma and prof.ante <= 5) and 32 or 0
            score = #targets > 0 and (28 + plasma_stone + (prof.jinfo.by_key["j_stone"] and 35 or 0)) or 5
            note = "Stone +50 Chips"
        elseif key == "c_emperor" then
            -- the cards it creates need free consumable slots
            score = prof.free_cons_slots >= 2 and 62 or (prof.free_cons_slots == 1 and 44 or 2)
            note = "2 random Tarots"
        elseif key == "c_high_priestess" then
            score = prof.free_cons_slots >= 2 and (54 + (prof.has_constellation and 30 or 0)) or (prof.free_cons_slots == 1 and 30 or 2)
            note = "2 random Planets"
        elseif key == "c_fool" then
            local last = G.GAME and G.GAME.last_tarot_planet
            if last and last ~= "" and last ~= "c_fool" and prof.free_cons_slots >= 1 then
                score = (last == "c_hermit" or last == "c_temperance" or last == "c_death") and 76 or 52
                note = "Copies last Tarot/Planet"
            else
                score = 5; note = "No previous Tarot/Planet"
            end
        elseif key == "c_judgement" then
            score = prof.free_joker_slots > 0 and (prof.ante <= 3 and 58 or 38) or 8
            note = "Spawns a random Joker"
        elseif key == "c_wheel_of_fortune" then
            score = prof.uneditioned_jokers > 0 and 34 or 2
            note = prof.uneditioned_jokers > 0 and "1-in-4 Joker edition" or "All Jokers already have editions"
        end

        if prof.has_fortune_teller and not is_spectral then score = score + 8 end
        -- Endless mode prioritizes Red Seal, Cryptid, Ectoplasm, Death, Hanged Man, Chariot (Steel), Justice (Glass),
        -- Strength (Q->K for Baron/Triboulet), and God-Suit unification (for Flush Five & 100% Idol lock)!
        if is_endless then
            local has_retrig_face = (prof.jinfo.by_key["j_triboulet"] or prof.jinfo.by_key["j_idol"]
                or prof.jinfo.by_key["j_sock_and_buskin"] or prof.jinfo.by_key["j_dusk"]
                or (prof.jinfo.by_key["j_photograph"] and prof.jinfo.by_key["j_hanging_chad"])) ~= nil
            if key == "c_deja_vu" then score = score + 38 -- #1 Spectral in Endless (beats Blue Seal!)
            elseif key == "c_cryptid" or key == "c_ectoplasm" then score = score + 26
            elseif key == "c_chariot" and (prof.jinfo.has_baron or prof.jinfo.has_mime) then score = score + 38
            elseif key == "c_justice" and has_retrig_face then score = score + 32
            elseif key == "c_strength" and (prof.jinfo.has_baron or prof.jinfo.by_key["j_triboulet"]) and #targets > 0 then score = score + 28
            elseif key == "c_death" or key == "c_hanged_man" or key == "c_chariot" or key == "c_justice" then score = score + 16
            elseif (key == "c_sun" or key == "c_world" or key == "c_star" or key == "c_moon") and prof.god_suit and #targets > 0 then
                local smap_e = { c_star = "Diamonds", c_moon = "Clubs", c_sun = "Hearts", c_world = "Spades" }
                if smap_e[key] == prof.god_suit then score = score + 24 end
            end
        end

        return score, note, targets, is_death
    end
end

local function analyze_tarot_or_spectral_pack(Engine, pack_cards, prof, is_spectral)
    local hand_cards = (G.hand and G.hand.cards) or {}
    local cfg = Engine.get_config and Engine.get_config() or {}
    local is_endless = (Engine.is_endless_mode and Engine.is_endless_mode()) or (cfg.goal_mode == "ENDLESS")
    local best = nil

    for _, c in ipairs(pack_cards) do
        local score, note, targets, is_death = score_tarot_or_spectral(Engine, c, prof, hand_cards, is_spectral, is_endless)
        if not best or score > best.score then
            best = { card = c, score = score, note = note, targets = targets, is_death = is_death }
        end
    end

    -- Check Red Card skip (or skip if only dangerous Spectrals like Ankh/Hex/Wraith!)
    if not best or best.score < (prof.has_red_card and 35 or 10) then
        return {
            is_pack = true, pack_type = is_spectral and "SPECTRAL" or "TAROT", action = "SKIP",
            headline = prof.has_red_card and "SKIP PACK -> +3 Mult (Red Card)" or "SKIP PACK - Avoid downside",
            subline = best and ("Offered " .. card_name(best.card) .. ": " .. best.note) or "No safe/useful cards",
            pick_card = best and best.card, targets = {},
        }
    end

    local tstr = (#best.targets > 0) and (" on " .. Engine.format_cards(best.targets)) or ""
    local sub = best.note
    if best.is_death and #best.targets == 2 then
        sub = string.format("Death: [%s] LEFT -> copy of [%s] RIGHT", Engine.format_cards({ best.targets[1] }), Engine.format_cards({ best.targets[2] }))
    elseif #best.targets > 0 then
        sub = best.note .. "  |  [1] highlights targets & card"
    end

    -- The Soul needs an empty Joker slot: pick the weakest non-core Joker to sell (never blindly
    -- sacrifice a $1 Rental xMult or scaled Blueprint/Green Joker just because sell_cost is low!)
    local sell_card = nil
    if card_key(best.card) == "c_soul" and prof.free_joker_slots <= 0 then
        local CORE_KEEP = {
            j_blueprint = true, j_brainstorm = true, j_triboulet = true, j_yorick = true, j_caino = true,
            j_hologram = true, j_constellation = true, j_cavendish = true, j_card_sharp = true,
            j_blackboard = true, j_obelisk = true, j_vampire = true, j_baron = true, j_photograph = true,
            j_hanging_chad = true, j_baseball = true, j_duo = true, j_trio = true, j_family = true,
        }
        local best_keep_score = 1e9
        for _, j in ipairs((G.jokers and G.jokers.cards) or {}) do
            if not (j.ability and j.ability.eternal) and not (j.edition and j.edition.negative) then
                local jk = card_key(j)
                local ab = j.ability or {}
                local ks = (tonumber(j.sell_cost) or 0)
                if j.debuff or (ab.perishable and (ab.perish_tally or 0) <= 0) then ks = -100 end
                if CORE_KEEP[jk] then ks = ks + 120 end
                if (tonumber(ab.x_mult) or 1) > 1.2 then ks = ks + (tonumber(ab.x_mult) - 1) * 60 end
                if (tonumber(ab.mult) or 0) >= 12 then ks = ks + math.min(80, tonumber(ab.mult) * 2) end
                if j.edition and j.edition.polychrome then ks = ks + 50 end
                if ks < best_keep_score then
                    best_keep_score = ks
                    sell_card = j
                end
            end
        end
        if sell_card then sub = "Sell " .. card_name(sell_card) .. " first to make room for the Legendary" end
    end

    return {
        is_pack = true,
        pack_type = is_spectral and "SPECTRAL" or "TAROT",
        action = "PICK",
        sell_card = sell_card,
        headline = string.format("USE: %s%s", card_name(best.card), tstr),
        subline = sub,
        pick_card = best.card,
        targets = best.targets,
        is_death = best.is_death,
    }
end

-- ============================================================
-- 5. HELD CONSUMABLES: use now to improve the deck?
-- ============================================================
-- A consumable sitting in a slot does nothing and blocks new ones, so the default is "use it as soon
-- as it has a good target". This returns the best held card to use right now, or nil to keep holding.
-- `opts.protect` is a set of hand cards that must not be destroyed or changed (the current best play).

-- Cards that need no hand targets
local HELD_FREE_USE = {
    c_hermit = true, c_temperance = true, c_emperor = true, c_high_priestess = true, c_judgement = true,
    c_wheel_of_fortune = true, c_fool = true, c_black_hole = true, c_soul = true, c_hex = true, c_ankh = true,
    c_ectoplasm = true, c_wraith = true,
}
local GOOD_FOOL_TARGETS = {
    c_hermit = true, c_temperance = true, c_death = true, c_hanged_man = true, c_chariot = true,
    c_justice = true, c_emperor = true, c_high_priestess = true, c_judgement = true, c_empress = true,
    c_heirophant = true, c_magician = true, c_devil = true, c_strength = true,
}
local LOVERS_SYNERGY_JOKERS = {
    "j_ancient", "j_flower_pot", "j_seeing_double", "j_vampire", "j_drivers_license", "j_fortune_teller",
    "j_bloodstone", "j_arrowhead", "j_onyx_agate", "j_rough_gem",
    "j_lusty_joker", "j_wrathful_joker", "j_gluttenous_joker", "j_greedy_joker",
}
-- Cards that only add to their target, so any hand card may be chosen
local HELD_ADDITIVE = {
    c_justice = "enhance", c_empress = "enhance", c_heirophant = "enhance", c_magician = "enhance",
    c_devil = "enhance", c_chariot = "enhance",
    c_deja_vu = "seal", c_trance = "seal", c_talisman = "seal", c_medium = "seal_any",
    c_aura = "edition", c_cryptid = "copy",
}
local HELD_SUIT = { c_star = "Diamonds", c_moon = "Clubs", c_sun = "Hearts", c_world = "Spades" }
local SUIT_JOKERS = {
    Hearts = { "j_bloodstone", "j_lusty_joker" }, Spades = { "j_arrowhead", "j_wrathful_joker" },
    Clubs = { "j_onyx_agate", "j_gluttenous_joker", "j_blackboard" }, Diamonds = { "j_rough_gem", "j_greedy_joker" },
}

local function is_unenhanced(card)
    local eff = card.ability and card.ability.effect
    return not eff or eff == "" or eff == "Base"
end

function PackAdvisor.analyze_held_consumables(Engine, hand_cards, opts)
    if not G or not G.consumeables or not G.consumeables.cards or #G.consumeables.cards == 0 then return nil end
    opts = opts or {}
    local protect = opts.protect or {}
    local held = G.consumeables.cards
    local prof = PackAdvisor.get_build_profile(Engine)
    local ji = prof.jinfo
    local cfg = Engine.get_config and Engine.get_config() or {}
    local is_endless = (Engine.is_endless_mode and Engine.is_endless_mode()) or (cfg.goal_mode == "ENDLESS")

    -- Perkeo copies a held consumable when leaving the shop: protect ALL copies of our best Perkeo target
    -- (Cryptid > Observatory Planet > Death > Deja Vu > Chariot/Temperance/Hermit), while still allowing
    -- inferior junk consumables to be used so Perkeo 100% duplicates the S-tier target!
    local perkeo_protect_key = nil
    if ji.by_key["j_perkeo"] then
        if #held <= 1 then return nil end
        local has_obs_p = G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_observatory
        local function pk_rank(c)
            local k = card_key(c)
            local set = c.ability and c.ability.set
            if k == "c_cryptid" then return 100 end
            if set == "Planet" then
                local ht = c.ability.consumeable and c.ability.consumeable.hand_type
                if has_obs_p and ht == prof.primary_hand then return 96 end
                if has_obs_p then return 55 end
                return 15
            end
            if k == "c_death" then return 88 end
            if k == "c_deja_vu" then return 86 end
            if k == "c_trance" then return 82 end
            if k == "c_chariot" then return (ji.has_baron or ji.has_mime) and 85 or 68 end
            if k == "c_temperance" or k == "c_hermit" then return 80 end
            if k == "c_justice" then return 76 end
            if k == "c_hanged_man" then return 74 end
            return 22
        end
        local best_rk = -1
        for _, hc in ipairs(held) do
            local rk = pk_rank(hc)
            if rk > best_rk then best_rk = rk; perkeo_protect_key = card_key(hc) end
        end
    end

    local visible, alterable = {}, {}
    local forced_card = nil -- Cerulean Bell keeps one card selected at all times
    for _, c in ipairs(hand_cards or {}) do
        if c.ability and c.ability.forced_selection then forced_card = c end
        if c.facing ~= "back" then
            visible[#visible + 1] = c
            if not protect[c] then alterable[#alterable + 1] = c end
        end
    end

    -- How good is a card relative to the rest of the deck? (quantiles of the build score)
    local deck_scores = {}
    for _, pc in ipairs(G.playing_cards or {}) do deck_scores[#deck_scores + 1] = build_score_raw(pc, prof) end
    table.sort(deck_scores)
    local function quantile(p)
        if #deck_scores == 0 then return 0 end
        return deck_scores[math.max(1, math.min(#deck_scores, math.ceil(p * #deck_scores)))]
    end
    local q30, q50, q60, q75 = quantile(0.30), quantile(0.50), quantile(0.60), quantile(0.75)

    local flush_build = prof.primary_hand:find("Flush") ~= nil
    local function suit_matters(suit)
        if flush_build or (prof.suit_counts[suit] or 0) >= 16 then return true end
        for _, k in ipairs(SUIT_JOKERS[suit] or {}) do
            if ji.by_key[k] then return true end
        end
        return false
    end

    local has_observatory = G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_observatory
    -- Boss-prep holding: when a hard score-wall Boss is upcoming this Ante and we are currently on
    -- Small/Big Blind (or in shop), hold clutch burst consumables (Justice / Chariot / Fool->Justice)
    -- for the Boss fight rather than burning them on an easy Small Blind!
    local upcoming_boss = G.GAME and G.GAME.round_resets and G.GAME.round_resets.blind_choices and G.GAME.round_resets.blind_choices.Boss
    local cur_bname = (G.GAME and G.GAME.blind and G.GAME.blind.name) or ""
    local on_boss = G.GAME and G.GAME.blind and G.GAME.blind.boss
    local scary_boss = (upcoming_boss == "bl_wall" or upcoming_boss == "bl_final_vessel"
        or upcoming_boss == "bl_needle" or upcoming_boss == "bl_flint" or upcoming_boss == "bl_plant")
    local save_burst_for_boss = scary_boss and (not on_boss) and (cur_bname == "Small Blind" or cur_bname == "Big Blind" or cur_bname == "")
    local best = nil

    for _, c in ipairs(held) do
        if not c.debuff and c.facing ~= "back" and (not perkeo_protect_key or card_key(c) ~= perkeo_protect_key) then
            local key = card_key(c)
            local set = c.ability and c.ability.set
            local score, note, targets, is_death = 0, "", {}, false
            local ok = false

            -- Using a card frees its own slot (a Negative one takes its extra slot with it)
            local own_slot = (c.edition and c.edition.negative) and 0 or 1
            local saved_free = prof.free_cons_slots
            prof.free_cons_slots = saved_free + own_slot

            if save_burst_for_boss and (key == "c_justice" or (key == "c_chariot" and saved_free >= 1)
                or (key == "c_fool" and saved_free >= 1 and G.GAME and (G.GAME.last_tarot_planet == "c_justice" or G.GAME.last_tarot_planet == "c_chariot"))) then
                -- Hold burst Tarot for the upcoming scary Boss Blind!
                ok = false
            elseif set == "Planet" then
                local ht = c.ability.consumeable and c.ability.consumeable.hand_type
                if ht and not has_observatory then
                    ok = true
                    score = (ht == prof.primary_hand) and 70 or 50
                    note = "Level up " .. ht .. "; holding it gains nothing"
                end
            elseif HELD_FREE_USE[key] then
                score, note = score_tarot_or_spectral(Engine, c, prof, visible, set == "Spectral", is_endless)
                if key == "c_hermit" then
                    ok = prof.dollars >= 20 or (saved_free <= 0 and prof.dollars >= 16)
                    note = "+$" .. tostring(math.min(20, prof.dollars)) .. ", earns interest sooner"
                elseif key == "c_temperance" then
                    ok = prof.total_joker_sell >= 10
                elseif key == "c_emperor" or key == "c_high_priestess" then
                    local clim = (G.consumeables and G.consumeables.config and G.consumeables.config.card_limit) or 2
                    ok = prof.free_cons_slots >= 2 or (clim <= 1 and prof.free_cons_slots >= 1)
                elseif key == "c_judgement" or key == "c_soul" then
                    ok = prof.free_joker_slots > 0 and (type(c.can_use_consumeable) ~= "function" or c:can_use_consumeable())
                elseif key == "c_wheel_of_fortune" then
                    ok = prof.uneditioned_jokers > 0
                    note = "1-in-4 Joker edition; nothing to wait for"
                elseif key == "c_hex" then
                    -- Ghost Deck starting Hex (or shop Hex): fire immediately once we have 1 safe uneditioned Joker!
                    local jcards = (G.jokers and G.jokers.cards) or {}
                    ok = prof.non_eternal_jokers <= 1 and #jcards >= 1 and prof.uneditioned_jokers >= 1
                        and (type(c.can_use_consumeable) ~= "function" or c:can_use_consumeable())
                    if ok then score = 95; note = "Free Polychrome 1.5x safely (0 Jokers destroyed)!" end
                elseif key == "c_ankh" then
                    local jcards = (G.jokers and G.jokers.cards) or {}
                    ok = prof.non_eternal_jokers <= 1 and #jcards >= 1 and prof.free_joker_slots >= 1
                        and (type(c.can_use_consumeable) ~= "function" or c:can_use_consumeable())
                    if ok then score = 92; note = "Duplicate solo Joker safely!" end
                elseif key == "c_ectoplasm" then
                    local hlim = (G.hand and G.hand.config and G.hand.config.card_limit) or 8
                    ok = prof.uneditioned_jokers >= 1 and hlim >= 7
                        and (type(c.can_use_consumeable) ~= "function" or c:can_use_consumeable())
                    if ok then score = (prof.is_painted and 95 or 84); note = "Negative Joker (+1 slot, -1 hand size)" end
                elseif key == "c_wraith" then
                    ok = prof.free_joker_slots >= 1 and prof.dollars <= 6
                        and (type(c.can_use_consumeable) ~= "function" or c:can_use_consumeable())
                    if ok then score = 74; note = "Rare Joker (sets cash to $0)" end
                elseif key == "c_fool" then
                    local last = G.GAME and G.GAME.last_tarot_planet
                    if last and last ~= "" and last ~= "c_fool" and prof.free_cons_slots >= 1 then
                        local last_center = G.P_CENTERS and G.P_CENTERS[last]
                        local is_good_planet = last_center and last_center.set == "Planet"
                            and (prof.has_constellation or (last_center.config and last_center.config.hand_type == prof.primary_hand))
                        -- Magic Deck starts with 2 Fools: don't waste them on junk Tarots unless slots are full!
                        ok = GOOD_FOOL_TARGETS[last] == true or is_good_planet or saved_free <= 0
                    end
                else
                    ok = true
                end
                if ok then score = math.max(score, 40) end
            elseif HELD_ADDITIVE[key] then
                local kind = HELD_ADDITIVE[key]
                score, note, targets = score_tarot_or_spectral(Engine, c, prof, visible, set == "Spectral", is_endless)
                local floor = (kind == "copy" and q75) or (kind == "seal" and q60) or q50
                local kept = {}
                for _, tc in ipairs(targets) do
                    local good = build_score_raw(tc, prof) >= floor
                    local teff = tc.ability and tc.ability.effect
                    if kind == "enhance" then
                        if key == "c_justice" or key == "c_chariot" then
                            -- Allow Glass/Steel to UPGRADE cheap enhancements (Bonus/Mult/Lucky/Wild, or Gold for Baron!)
                            -- on top cards like Red Seal / Polychrome Kings & Faces!
                            local protected = (teff == "Glass Card" or teff == "Steel Card" or teff == "Stone Card")
                                or (teff == "Gold Card" and not (key == "c_chariot" and ji.has_baron))
                            good = good and not protected
                        else
                            good = good and is_unenhanced(tc)
                        end
                    elseif kind == "seal" then good = good and not tc.seal
                    elseif kind == "seal_any" then good = not tc.seal
                    elseif kind == "edition" then good = good and not tc.edition end
                    if good then kept[#kept + 1] = tc end
                end
                targets = kept
                ok = #targets > 0
            elseif HELD_SUIT[key] then
                local suit = HELD_SUIT[key]
                -- NEVER convert cards into a suit that is currently debuffed by the active Boss Blind!
                local debuffed_suit = ({ ["The Club"] = "Clubs", ["The Goad"] = "Spades", ["The Head"] = "Hearts", ["The Window"] = "Diamonds" })[cur_bname]
                -- The deck's biggest suit, counting ties (a fresh deck has no single dominant suit)
                local is_top_suit = suit == prof.dom_suit
                    or (prof.suit_counts[suit] or 0) >= (prof.suit_counts[prof.dom_suit] or 0)
                if suit ~= debuffed_suit and is_top_suit and suit_matters(suit) then
                    score, note, targets = score_tarot_or_spectral(Engine, c, prof, alterable, false, is_endless)
                    ok = #targets > 0
                end
            elseif key == "c_lovers" then
                -- Wild helps Flush builds AND suit/enhancement Jokers (Ancient, Flower Pot, Seeing Double,
                -- Vampire, Driver's License, Fortune Teller, Bloodstone, Arrowhead, Onyx Agate, Rough Gem...)
                local lovers_joker = false
                for _, lk in ipairs(LOVERS_SYNERGY_JOKERS) do
                    if ji.by_key[lk] then lovers_joker = true; break end
                end
                if flush_build or lovers_joker then
                    local any_suit_ok = (ji.by_key["j_vampire"] or ji.by_key["j_drivers_license"] or ji.by_key["j_fortune_teller"] or ji.by_key["j_ancient"] or ji.by_key["j_flower_pot"]) ~= nil
                    local pick, pick_s = nil, nil
                    for _, tc in ipairs(alterable) do
                        local s = build_score_raw(tc, prof)
                        local suit_ok = any_suit_ok or (tc.base and tc.base.suit ~= prof.dom_suit)
                        if is_unenhanced(tc) and suit_ok and (not pick or s > pick_s) then
                            pick, pick_s = tc, s
                        end
                    end
                    if pick then
                        ok, score, targets = true, 45, { pick }
                        note = flush_build and "Wild: fits a flush of any suit" or "Wild: triggers suit/enhancement Joker"
                    end
                end
            elseif key == "c_tower" then
                if ji.by_key["j_stone"] or (prof.is_plasma and prof.ante <= 5) then
                    score, note, targets = score_tarot_or_spectral(Engine, c, prof, alterable, false, is_endless)
                    local kept = {}
                    for _, tc in ipairs(targets) do
                        if is_unenhanced(tc) and build_score_raw(tc, prof) <= q30 then kept[#kept + 1] = tc end
                    end
                    targets = kept
                    ok = #targets > 0
                end
            elseif key == "c_strength" then
                score, note, targets = score_tarot_or_spectral(Engine, c, prof, alterable, false, is_endless)
                local kept = {}
                for _, tc in ipairs(targets) do
                    local r = tc.base and tc.base.id or 0
                    local nr = (r >= 14) and 2 or (r + 1)
                    local joins_bigger = (prof.rank_counts[nr] or 0) >= (prof.rank_counts[r] or 0)
                    local synergy = (nr == 13 and (ji.has_baron or ji.by_key["j_triboulet"]))
                        or (nr == 12 and (ji.has_shoot_the_moon or ji.by_key["j_triboulet"]))
                    if r > 0 and (joins_bigger or synergy) then kept[#kept + 1] = tc end
                end
                targets = kept
                ok = #targets > 0
            elseif key == "c_death" then
                local src = pick_hand_targets(visible, prof, 1, "best")[1]
                local vic = pick_hand_targets(alterable, prof, 1, "weakest")[1]
                if src and vic and src ~= vic then
                    local ss, vs = build_score_raw(src, prof), build_score_raw(vic, prof)
                    local min_q = (is_endless or ji.has_baron or ji.by_key["j_idol"] or ji.by_key["j_triboulet"]) and q50 or q60
                    local min_gap = (is_endless or ji.has_baron or ji.by_key["j_idol"] or ji.by_key["j_triboulet"]) and 8 or 12
                    if ss >= min_q and ss - vs >= min_gap then
                        ok, is_death = true, true
                        targets = { vic, src } -- LEFT = victim, RIGHT = source
                        score = 78 + math.min(35, ss * 0.45)
                        note = "Turn " .. Engine.format_cards({ vic }) .. " into a copy of " .. Engine.format_cards({ src })
                    end
                end
            elseif key == "c_hanged_man" then
                -- Deep Deck-Fixing: remove the 30-card wall! Thin down to 14 cards in Endless / Baron / Idol / Triboulet
                -- (and down to 22 cards in standard Ante 8 runs!) so we draw 100% Steel Kings / Flush Five / Idol targets!
                local has_caino = ji.by_key["j_caino"] ~= nil
                local deep_thin = is_endless or ji.has_baron or ji.by_key["j_idol"] or ji.by_key["j_triboulet"] or ji.by_key["j_erosion"] or has_caino
                local min_deck = deep_thin and 14 or 22
                local cut_q = deep_thin and q50 or q30
                local face_hits = 0
                if has_caino then
                    -- Canio (+1x Mult per destroyed face card!): destroy plain face cards FIRST!
                    for _, tc in ipairs(alterable) do
                        local r = tc.base and tc.base.id or 0
                        local eff = tc.ability and tc.ability.effect
                        local keep_sp = (tc.seal == "Red" or tc.seal == "Blue")
                            or (tc.edition and tc.edition.polychrome)
                            or (eff == "Steel Card" or eff == "Glass Card")
                        if r >= 11 and r <= 13 and not keep_sp and prof.deck_size - #targets > min_deck then
                            targets[#targets + 1] = tc
                            face_hits = face_hits + 1
                            if #targets >= 2 then break end
                        end
                    end
                end
                if #targets < 2 then
                    local weakest = pick_hand_targets(alterable, prof, 2, "weakest")
                    for _, tc in ipairs(weakest) do
                        local already = false
                        for _, ex in ipairs(targets) do if ex == tc then already = true; break end end
                        if not already then
                            local r = tc.base and tc.base.id or 0
                            local eff = tc.ability and tc.ability.effect
                            local keep_special = (tc.seal == "Red" or tc.seal == "Blue")
                                or (tc.edition and tc.edition.polychrome)
                                or (eff == "Steel Card" or eff == "Glass Card")
                                or (ji.has_baron and r == 13)
                                or (prof.god_rank and r == prof.god_rank)
                            if not keep_special and build_score_raw(tc, prof) <= cut_q and prof.deck_size - #targets > min_deck then
                                targets[#targets + 1] = tc
                                if #targets >= 2 then break end
                            end
                        end
                    end
                end
                if #targets > 0 then
                    ok = true
                    score = 68 + face_hits * 36 + (ji.by_key["j_erosion"] and 25 or 0) + (deep_thin and 14 or 0)
                    note = face_hits > 0
                        and string.format("Feed Canio +%dx Mult (destroy %d face%s!)", face_hits, face_hits, face_hits > 1 and "s" or "")
                        or ("Destroy " .. #targets .. " weak card" .. (#targets > 1 and "s" or "") .. " to thin the deck")
                end
            elseif key == "c_immolate" then
                local h_left = (G.GAME and G.GAME.current_round and tonumber(G.GAME.current_round.hands_left)) or 0
                if #(hand_cards or {}) >= 6 and h_left >= 2 and prof.deck_size > 18
                    and (type(c.can_use_consumeable) ~= "function" or c:can_use_consumeable()) then
                    ok = true
                    score = 94 + (ji.by_key["j_erosion"] and 25 or 0) + (ji.by_key["j_caino"] and 28 or 0)
                    note = "+$20 & thins 5 cards!"
                end
            elseif key == "c_familiar" or key == "c_grim" or key == "c_incantation" then
                local h_left = (G.GAME and G.GAME.current_round and tonumber(G.GAME.current_round.hands_left)) or 0
                local safe_fam = (key ~= "c_familiar") or (not ji.by_key["j_ride_the_bus"] and prof.deck_name ~= "Abandoned Deck")
                if prof.has_hologram and safe_fam and #(hand_cards or {}) >= 5 and h_left >= 2
                    and (type(c.can_use_consumeable) ~= "function" or c:can_use_consumeable()) then
                    ok = true
                    score = 72
                    note = "Hologram +0.25x fuel (+enhanced cards)"
                end
            end

            prof.free_cons_slots = saved_free

            if ok and forced_card and #targets > 0 then
                local has_forced = false
                for _, tc in ipairs(targets) do
                    if tc == forced_card then has_forced = true; break end
                end
                if not has_forced then ok = false end
            end

            if ok and (not best or score > best.score) then
                best = {
                    consumable = c, name = card_name(c), key = key, targets = targets, note = note,
                    is_death = is_death, score = score,
                }
            end
        end
    end

    if not best then return nil end
    return {
        consumable = best.consumable, name = best.name, key = best.key, targets = best.targets,
        note = best.note, is_death = best.is_death, value = best.score,
        deck_improve = true, urgent = false,
    }
end

function PackAdvisor.analyze(Engine, mode)
    if not G or not G.pack_cards or not G.pack_cards.cards or #G.pack_cards.cards == 0 then
        return nil
    end

    local pack_cards = {}
    for _, c in ipairs(G.pack_cards.cards) do
        if c.facing ~= "back" then pack_cards[#pack_cards + 1] = c end
    end
    if #pack_cards == 0 then return nil end

    local prof = PackAdvisor.get_build_profile(Engine)

    if mode == "PLANET_PACK" then
        return analyze_planet_pack(Engine, pack_cards, prof)
    elseif mode == "STANDARD_PACK" then
        return analyze_standard_pack(Engine, pack_cards, prof)
    elseif mode == "SPECTRAL_PACK" then
        return analyze_tarot_or_spectral_pack(Engine, pack_cards, prof, true)
    elseif mode == "TAROT_PACK" then
        return analyze_tarot_or_spectral_pack(Engine, pack_cards, prof, false)
    end
    return nil
end

return PackAdvisor
