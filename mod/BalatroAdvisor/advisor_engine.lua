-- Balatro Advisor v2.3 - Ultra-Fast Strategy Engine
-- Designed for <2.5ms/frame budget (ZERO frame stutter) while keeping exact DV.SIM scoring:
--   - Smart poker-hand candidate generator (~12-22 plays instead of 218 brute-force subsets)
--   - Fast O(N) card-order & Joker-order optimization (~6-12 sims instead of 120! permutations)
--   - Lean Monte Carlo discard & dig-play evaluation (top 5 candidates x 6 draws x top 4 plays)
--   - Full v2.0 strategy: Glass/Blue Seal/Gold conservation, Ride the Bus & Obelisk protection,
--     accurate discards_left-1 for Banner/Mystic Summit, Burnt/Mail-In/Hit the Road/Castle/Green/Delayed Grat.

local Engine = {}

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

function Engine.reset_frame_budget()
    frame_start_time = (love and love.timer and love.timer.getTime()) or 0
end

function Engine.set_yield_enabled(enabled)
    yield_enabled = enabled ~= false
end

function Engine.maybe_yield()
    if not yield_enabled then return end
    if not coroutine.running() then return end
    local now = (love and love.timer and love.timer.getTime()) or 0
    if now - frame_start_time >= YIELD_BUDGET_SEC then
        coroutine.yield()
    end
end

function Engine.format_num(n)
    if not n then return "0" end
    n = math.floor(n + 0.5)
    if n >= 1e12 then
        local exp = math.floor(math.log10(n))
        return string.format("%.2fe%d", n / (10 ^ exp), exp)
    elseif n >= 1e9 then
        return string.format("%.2fB", n / 1e9)
    elseif n >= 1e6 then
        return string.format("%.2fM", n / 1e6)
    elseif n >= 1e4 then
        return string.format("%.1fK", n / 1e3)
    else
        return tostring(n)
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

-- Safe, side-effect-free wrapper around DV.SIM.run()
function Engine.simulate(played_cards, all_hand_cards, jokers_order, custom_order, discards_left_override, neutral_blind)
    if not DV or not DV.SIM or not DV.SIM.run then return nil end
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
            if jinfo and jinfo.ride_the_bus_mult >= 4 then return -20 end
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
    if jinfo.ride_the_bus_mult >= 4 and scores_face then
        penalty = penalty + 0.45; warn = "resets Bus!"
    end
    if jinfo.obelisk_xmult >= 1.6 and would_reset_obelisk(res.hand_name) then
        penalty = penalty + 0.55; warn = "resets Obelisk!"
    end

    -- Boss Blind-aware play penalties (The Ox, The Mouth, The Arm)
    local bname = (G and G.GAME and G.GAME.blind and not G.GAME.blind.disabled and G.GAME.blind.name) or ""
    if bname == "The Ox" then
        local mph = G.GAME and G.GAME.current_round and G.GAME.current_round.most_played_poker_hand
        local dollars = (G.GAME and tonumber(G.GAME.dollars)) or 0
        if mph and res.hand_name == mph and dollars >= 8 and hands_left >= 2 then
            penalty = math.min(0.60, penalty + 0.35)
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

local function is_better_play(cand, best, cand_cards, best_cards, hand_cards, jinfo, needed, hands_left)
    if not best then return true end
    local cand_wins = needed > 0 and cand.min >= needed
    local best_wins = needed > 0 and best.min >= needed
    if cand_wins ~= best_wins then return cand_wins end

    if cand_wins and best_wins then
        local cw = winning_conservation_score(cand, cand_cards, hand_cards, jinfo)
        local bw = winning_conservation_score(best, best_cards, hand_cards, jinfo)
        if math.abs(cw - bw) > 0.5 then return cw > bw end
        if math.abs(cand.ev - best.ev) > 0.5 then return cand.ev > best.ev end
        return #cand_cards < #best_cards
    end

    local cp = scaling_reset_penalty(cand, jinfo, needed, hands_left)
    local bp = scaling_reset_penalty(best, jinfo, needed, hands_left)
    local cand_eff = cand.ev * (1 - cp)
    local best_eff = best.ev * (1 - bp)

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
    local limit_cands = ultra_fast and 6 or 28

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

    -- 5. Ride the Bus safety candidate (best non-face play if Bus mult >= 4)
    if not ultra_fast and jinfo and jinfo.ride_the_bus_mult >= 4 then
        local non_faces = {}
        for _, c in ipairs(sorted_all) do
            if not is_face_card(c, jinfo) then non_faces[#non_faces + 1] = c end
        end
        if #non_faces >= 1 then
            add_cand({ non_faces[1] })
            -- Also check best non-face pair
            for _, g in ipairs(groups) do
                if g.rank < 11 or g.rank == 14 then
                    if #g.cards >= 2 then
                        add_cand({ g.cards[1], g.cards[2] })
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
        -- 7d. If all cards are face-down (The House Turn 1), also allow a 1-card probe
        if #visible == 0 and #face_downs >= 1 then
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
                local cand = plist[math.random(1, n)]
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
local function simulate_fair_play_with_hidden(cand_cards, hand_cards, jokers_order, pools, discards_left_override, neutral_blind)
    local all_fds = {}
    for _, c in ipairs(hand_cards) do
        if c.facing == "back" then all_fds[#all_fds + 1] = c end
    end

    local SAMPLES = 8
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

        local r = Engine.simulate(sim_played, sim_hand, jokers_order, false, discards_left_override, neutral_blind)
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

-- Find the best playable hand (fast, smart, zero-stutter!)
function Engine.find_best_play(hand_cards, jokers_order, ultra_fast, jinfo, needed, hands_left, discards_left_override, neutral_blind, allow_face_down)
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

    local candidates = Engine.generate_play_candidates(hand_cards, max_select, forced, jinfo, ultra_fast, allow_face_down)
    local pools = (not allow_face_down and face_down_count > 0) and build_fair_unseen_pools(hand_cards, jinfo) or nil
    local best_res, best_cards = nil, nil

    for _, cand_cards in ipairs(candidates) do
        local res
        if pools then
            local cand_has_fd = false
            for _, c in ipairs(cand_cards) do
                if c.facing == "back" then cand_has_fd = true; break end
            end
            if cand_has_fd then
                res = simulate_fair_play_with_hidden(cand_cards, hand_cards, jokers_order, pools, discards_left_override, neutral_blind)
            else
                -- Pure visible play: pass visible_only_hand so we don't peek at hidden held Steel/Baron cards
                res = Engine.simulate(cand_cards, visible_only_hand, jokers_order, false, discards_left_override, neutral_blind)
            end
        else
            res = Engine.simulate(cand_cards, hand_cards, jokers_order, false, discards_left_override, neutral_blind)
        end
        if res and is_better_play(res, best_res, cand_cards, best_cards, hand_cards, jinfo, needed, hands_left) then
            best_res = res
            best_cards = cand_cards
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

    local function test_order(cand)
        local r = Engine.simulate(cand, hand_cards, jokers_order, true)
        if r and (r.ev > best_res.ev + 0.5 or (math.abs(r.ev - best_res.ev) <= 0.5 and r.min > best_res.min)) then
            best_res = r
            best_order = cand
        end
    end

    -- 1. Canonical +Mult/Chips left of xMult (Glass/Polychrome)
    local function mult_phase(c)
        local eff = c.ability and c.ability.effect
        local is_x = (eff == "Glass Card") or (c.edition and c.edition.polychrome)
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

    if best_res.ev > base_res.ev + 0.5 or best_res.min > base_res.min then
        return {
            order = best_order,
            score = best_res,
            base_score = base_res,
            gain = best_res.ev - base_res.ev,
        }
    end
    return nil
end

-- Fast O(N) Joker-Order Optimizer (<= 14 DV.SIM calls instead of 120!)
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

    local function test_order(cand)
        local r = Engine.simulate(best_cards, hand_cards, cand, false, nil, neutral_blind)
        if r and (r.ev > best_res.ev + 0.5 or (math.abs(r.ev - best_res.ev) <= 0.5 and r.min > best_res.min)) then
            best_res = r
            best_order = cand
            return true
        end
        return false
    end

    -- 1. Canonical sort: +Chips/other -> +Mult -> xMult / Polychrome
    local function joker_phase(j)
        local key = j.config and j.config.center and j.config.center.key or ""
        if key == "j_blueprint" or key == "j_brainstorm" then return 2.5 end
        local is_poly = j.edition and j.edition.polychrome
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

    -- 2. Single-pass targeted placement for Blueprint / Brainstorm & adjacent swaps
    local jinfo = Engine.get_joker_info(current_jokers)
    if jinfo.has_blueprint then
        for bp_i = 1, n do
            local k = best_order[bp_i].config and best_order[bp_i].config.center and best_order[bp_i].config.center.key
            if k == "j_blueprint" then
                local bp = best_order[bp_i]
                for target_slot = 1, n - 1 do
                    if target_slot ~= bp_i then
                        local cand = {}
                        for i, j in ipairs(best_order) do cand[i] = j end
                        table.remove(cand, bp_i)
                        table.insert(cand, target_slot, bp)
                        test_order(cand)
                    end
                end
                break
            end
        end
    end

    if jinfo.has_brainstorm then
        for src = 2, n do
            local cand = {}
            for i, j in ipairs(best_order) do cand[i] = j end
            local item = table.remove(cand, src)
            table.insert(cand, 1, item)
            test_order(cand)
        end
    end

    -- 3. One quick adjacent-swap pass catches any remaining synergy order
    for i = 1, n - 1 do
        local cand = {}
        for k, j in ipairs(best_order) do cand[k] = j end
        cand[i], cand[i + 1] = cand[i + 1], cand[i]
        test_order(cand)
    end

    if best_res.ev > base_res.ev + 0.5 or best_res.min > base_res.min then
        return {
            order = best_order,
            score = best_res,
            base_score = base_res,
            gain = best_res.ev - base_res.ev,
        }
    end
    return nil
end

-- Generate top 5 focused discard candidates
local function generate_discard_candidates(hand_cards, max_discard, jinfo, for_discard)
    local candidates = {}
    local seen = {}

    local function add_discard_list(disc_list, label, extra_bonus)
        if #candidates >= 5 then return end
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

    -- 1. Best Flush draw (suit with most cards, 3-4)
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

    -- 2. Best Pair / Trips / Two Pair draw
    local groups = {}
    for r, list in pairs(by_rank) do
        if #list >= 2 then groups[#groups + 1] = { rank = r, cards = list } end
    end
    table.sort(groups, function(a, b)
        if #a.cards ~= #b.cards then return #a.cards > #b.cards end
        return a.rank > b.rank
    end)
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

    -- 3. Best 4-card Straight draw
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

    -- 4. Top discard-triggered Joker candidate
    local bname = (G and G.GAME and G.GAME.blind and not G.GAME.blind.disabled and G.GAME.blind.name) or ""
    if for_discard and jinfo then
        local du = (G.GAME and G.GAME.current_round and G.GAME.current_round.discards_used) or 0
        if jinfo.has_mail and G.GAME and G.GAME.current_round and G.GAME.current_round.mail_card then
            local tid = G.GAME.current_round.mail_card.id
            if by_rank[tid] and #by_rank[tid] > 0 then
                add_discard_list(by_rank[tid], "Mail-In (+$" .. (#by_rank[tid] * 5 * jinfo.mail_count) .. ")", 0.22 * #by_rank[tid])
            end
        elseif jinfo.has_hit_the_road and by_rank[11] and #by_rank[11] > 0 then
            add_discard_list(by_rank[11], "Hit the Road (+" .. (#by_rank[11] * 0.5) .. "x)", 0.30 * #by_rank[11])
        elseif jinfo.has_burnt and du == 0 and #groups >= 1 then
            add_discard_list(groups[1].cards, "Burnt Joker lvl-up", 0.35)
        elseif jinfo.has_faceless then
            local faces = {}
            for _, c in ipairs(hand_cards) do
                if (c.facing ~= "back" and is_face_card(c, jinfo)) or (c.facing == "back" and bname == "The Mark") then
                    faces[#faces + 1] = c
                end
            end
            if #faces >= 3 then add_discard_list(faces, "Faceless (+$5)", 0.18) end
        elseif jinfo.has_trading and du == 0 then
            local low = {}
            for i, c in ipairs(hand_cards) do low[i] = c end
            table.sort(low, function(a, b) return card_hold_value(a, jinfo) < card_hold_value(b, jinfo) end)
            if #low >= 1 then add_discard_list({ low[1] }, "Trading Card (+$3)", 0.18) end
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

    -- 4c. Boss Blind special discard candidates (The Serpent: discard 1 -> draw 3 = +2 hand size!)
    local sorted_val = {}
    for i, c in ipairs(hand_cards) do sorted_val[i] = c end
    table.sort(sorted_val, function(a, b) return card_hold_value(a, jinfo) > card_hold_value(b, jinfo) end)

    if bname == "The Serpent" and #sorted_val >= 2 then
        -- Discarding 1 card on The Serpent ALWAYS draws 3 cards (+2 net hand size!)
        add_discard_list({ sorted_val[#sorted_val] }, "Serpent +2 hand (disc 1)", 0.22)
        if #sorted_val >= 3 and max_discard >= 2 then
            add_discard_list({ sorted_val[#sorted_val], sorted_val[#sorted_val - 1] }, "Serpent +1 hand (disc 2)", 0.12)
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

-- Lean Monte Carlo Discard Evaluator (properly evaluates drawn G.deck cards + fair hidden-card sampling + The Serpent draw-3!)
function Engine.evaluate_discards(hand_cards, best_play, jokers_order, jinfo, needed, hands_left, discards_left)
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
    local SAMPLES = is_fatal_hand and 20 or 12
    local best_disc = nil
    local draw_source = (pools and #pools.unseen_all > 0) and pools.unseen_all or deck
    local pool = {}
    for i = 1, #draw_source do pool[i] = draw_source[i] end
    local pool_n = #pool

    local castle_suit = G.GAME and G.GAME.current_round and G.GAME.current_round.castle_card and G.GAME.current_round.castle_card.suit
    local mail_id = G.GAME and G.GAME.current_round and G.GAME.current_round.mail_card and G.GAME.current_round.mail_card.id

    for _, cand in ipairs(candidates) do
        -- On The Serpent, ANY discard draws exactly 3 cards!
        local k = is_serpent and math.min(3, deck_n) or math.min(#cand.discards, deck_n)
        local total_ev, wins, upside_wins, max_seen = 0, 0, 0, 0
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
                local r = math.random(idx, pool_n)
                pool[idx], pool[r] = pool[r], pool[idx]
                local picked = pool[idx]
                idx = idx + 1
                if not used[picked] then
                    used[picked] = true
                    sim_hand[#sim_hand + 1] = picked
                    drawn = drawn + 1
                end
            end

            -- Pass allow_face_down = true because drawn G.deck cards have facing=="back" in memory while in deck!
            local sim_res = Engine.find_best_play(sim_hand, jokers_order, true, jinfo, needed, hands_left, next_discards_left, false, true)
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
            if max_score > max_seen then max_seen = max_score end
            if min_score >= needed then wins = wins + 1 end
            if max_score >= needed then upside_wins = upside_wins + 1 end
        end

        local avg_ev = total_ev / SAMPLES
        local win_rate = wins / SAMPLES
        local upside_win_rate = upside_wins / SAMPLES
        local joker_bonus = (cand.extra_bonus or 0)
            + 0.14 * purple_count + 0.08 * mail_matches + 0.04 * castle_matches
            + (jinfo.has_yorick and 0.02 * k or 0)

        local rank_metric
        if is_fatal_hand then
            -- Final hand and current play LOSES 100% -> maximize win probability first, then ceiling score!
            rank_metric = win_rate * 1e15 + upside_win_rate * 1e12 + max_seen * 10 + avg_ev
        else
            rank_metric = avg_ev * (1 + 0.35 * win_rate) * (1 + joker_bonus)
        end

        if not best_disc or rank_metric > best_disc.rank_metric then
            best_disc = {
                discards = cand.discards, keeps = cand.keeps, label = cand.label,
                avg_ev = avg_ev, win_rate = win_rate, upside_win_rate = upside_win_rate,
                max_seen = max_seen, purple_count = purple_count,
                joker_bonus = joker_bonus, rank_metric = rank_metric,
            }
        end
    end

    return best_disc
end

-- Lean Play-as-Discard ("DIG PLAY") evaluator (properly evaluates drawn G.deck cards!)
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

    local SAMPLES = 8
    local best_dig = nil
    for idx = 1, math.min(#candidates, 2) do
        local cand = candidates[idx]
        if #cand.discards >= 3 then
            local cand_has_fd = false
            for _, c in ipairs(cand.discards) do if c.facing == "back" then cand_has_fd = true; break end end
            local junk_res = (cand_has_fd and pools)
                and simulate_fair_play_with_hidden(cand.discards, hand_cards, jokers_order, pools, nil, false)
                or Engine.simulate(cand.discards, hand_cards, jokers_order, false)
            if junk_res and scaling_reset_penalty(junk_res, jinfo, needed, hands_left) == 0 then
                local k = math.min(#cand.discards, deck_n)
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
                        local r = math.random(p_idx, pool_n)
                        pool[p_idx], pool[r] = pool[r], pool[p_idx]
                        local picked = pool[p_idx]
                        p_idx = p_idx + 1
                        if not used[picked] then
                            used[picked] = true
                            sim_hand[#sim_hand + 1] = picked
                            drawn = drawn + 1
                        end
                    end
                    local next_res = Engine.find_best_play(sim_hand, jokers_order, true, jinfo, rem_needed, hands_left - 1, nil, false, true)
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
    if not DV or not DV.SIM or not DV.SIM.run then return { error = "DVPreview simulator not loaded" } end

    local hand_cards = G.hand.cards
    local current_jokers = (G.jokers and G.jokers.cards) or {}
    local jinfo = Engine.get_joker_info(current_jokers)

    local blind_chips = (G.GAME and G.GAME.blind and tonumber(G.GAME.blind.chips)) or 0
    local current_chips = (G.GAME and tonumber(G.GAME.chips)) or 0
    local needed = math.max(0, blind_chips - current_chips)
    local hands_left = (G.GAME and G.GAME.current_round and G.GAME.current_round.hands_left) or 1
    local discards_left = (G.GAME and G.GAME.current_round and G.GAME.current_round.discards_left) or 0
    local discards_used = (G.GAME and G.GAME.current_round and G.GAME.current_round.discards_used) or 0

    -- 1. Best play with current Joker order (~12-28 DV.SIM calls)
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

    -- 4. Evaluate discards if needed (~120 DV.SIM calls max)
    local beats_blind = needed > 0 and best_play.min >= needed
    local best_discard = nil
    if not beats_blind and discards_left > 0 then
        best_discard = Engine.evaluate_discards(hand_cards, best_play, eval_jokers, jinfo, needed, hands_left, discards_left)
    end

    -- 5. Evaluate Dig Play when out of discards or protecting discards (~30 DV.SIM calls max)
    local best_dig = nil
    local blind_name = (G.GAME and G.GAME.blind and not G.GAME.blind.disabled and G.GAME.blind.name) or ""
    local protect_discards = (jinfo.has_delayed_grat and discards_used == 0) or jinfo.has_green_joker or jinfo.has_banner
    local pace = needed / math.max(1, hands_left)
    if not beats_blind and hands_left >= 2 and blind_name ~= "The Hook"
        and (discards_left == 0 or protect_discards) and best_play.ev < pace * 0.85 then
        best_dig = Engine.evaluate_dig_play(hand_cards, best_play, eval_jokers, jinfo, needed, hands_left)
    end

    -- 5b. Boss Blind tactical tips (Verdant Leaf, Crimson Heart, Luchador disable!)
    local boss_tip = nil
    if not beats_blind and blind_name ~= "" then
        if jinfo.by_key["j_luchador"] and G.GAME.blind and G.GAME.blind.boss and not G.GAME.blind.disabled then
            boss_tip = "Luchador: Sell to disable " .. blind_name .. "!"
        elseif blind_name == "Verdant Leaf" and #eval_jokers >= 1 then
            -- Find weakest non-Eternal Joker to sell & un-debuff all cards!
            local best_sell, best_un_ev = nil, best_play.ev
            for _, j in ipairs(eval_jokers) do
                if not (j.ability and j.ability.eternal) then
                    local without = {}
                    for _, o in ipairs(eval_jokers) do if o ~= j then without[#without + 1] = o end end
                    -- Simulate with cards un-debuffed (neutral_blind = true simulates no Verdant Leaf debuff!)
                    local saved_deb = {}
                    for _, hc in ipairs(hand_cards) do saved_deb[hc] = hc.debuff; hc.debuff = false end
                    local r = Engine.simulate(best_play.cards, hand_cards, without, false, nil, true)
                    for hc, d in pairs(saved_deb) do hc.debuff = d end
                    if r and r.ev > best_un_ev * 1.25 then
                        best_un_ev = r.ev
                        best_sell = j
                    end
                end
            end
            if best_sell then
                local jn = (best_sell.ability and best_sell.ability.name) or (best_sell.config and best_sell.config.center and best_sell.config.center.name) or "Joker"
                boss_tip = string.format("Verdant Leaf: Sell %s -> un-debuffs hand (~%s)!", jn, Engine.format_num(best_un_ev))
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

    -- 6. Decision logic
    local action, reason = "PLAY", ""

    if beats_blind then
        action = "PLAY"
        if best_play.conservation_tags and #best_play.conservation_tags > 0 then
            reason = "Beats blind! (" .. table.concat(best_play.conservation_tags, ", ") .. ")"
        else
            reason = "Beats blind!"
        end
    else
        local discard_ev_threshold = 1.25
        local discard_behind_threshold = 1.12
        if blind_name == "The Hook" then
            -- Playing discards 2 random held cards -> strongly prefer spending discards first!
            discard_ev_threshold = 1.12; discard_behind_threshold = 1.04
        elseif blind_name == "The Serpent" then
            -- Discarding 1 card draws 3 (+2 hand size!) -> huge EV upside!
            discard_ev_threshold = 1.12; discard_behind_threshold = 1.02
        end
        if jinfo.has_green_joker then discard_ev_threshold = math.max(discard_ev_threshold, 1.40); discard_behind_threshold = math.max(discard_behind_threshold, 1.25) end
        if jinfo.has_delayed_grat and discards_used == 0 then
            discard_ev_threshold = math.max(discard_ev_threshold, 1.45)
            discard_behind_threshold = math.max(discard_behind_threshold, 1.25)
        end

        local want_discard, discard_reason = false, ""
        if discards_left > 0 and best_discard then
            local gain_ratio = best_play.ev > 0 and (best_discard.avg_ev / best_play.ev) or 99
            if hands_left <= 1 and best_play.max < needed then
                -- FINAL HAND & playing now = 100% guaranteed loss! ALWAYS discard to fish for outs!
                want_discard = true
                if best_discard.win_rate > 0 then
                    discard_reason = string.format("MUST DIG: %s (~%d%% win!)", best_discard.label, math.floor(best_discard.win_rate * 100 + 0.5))
                elseif (best_discard.upside_win_rate or 0) > 0 then
                    discard_reason = string.format("MUST DIG: %s (upside wins!)", best_discard.label)
                else
                    discard_reason = string.format("MUST DIG: %s (playing loses!)", best_discard.label)
                end
            elseif hands_left <= 1 and best_play.min < needed and (best_discard.win_rate >= 0.25 or gain_ratio >= 1.05) then
                -- Final hand where current play only wins by lucky RNG, and discarding improves win odds
                want_discard = true
                discard_reason = string.format("%s (~%d%% safe win)", best_discard.label, math.floor(best_discard.win_rate * 100 + 0.5))
            elseif best_discard.win_rate >= 0.40 and best_discard.avg_ev > best_play.ev * 1.08 then
                want_discard = true
                discard_reason = string.format("%s (~%d%% win)", best_discard.label, math.floor(best_discard.win_rate * 100 + 0.5))
            elseif gain_ratio >= discard_ev_threshold then
                want_discard = true
                discard_reason = string.format("%s (+%d%% EV)", best_discard.label, math.floor((gain_ratio - 1) * 100 + 0.5))
            elseif best_play.ev < pace * 0.85 and gain_ratio >= discard_behind_threshold then
                want_discard = true
                discard_reason = string.format("%s (behind pace)", best_discard.label)
            elseif not protect_discards and best_play.ev < pace * 0.65 and (best_discard.win_rate >= 0.15 or gain_ratio >= 1.05) then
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

        if want_discard then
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
        end
    end

    return {
        action = action, reason = reason, needed = needed,
        hands_left = hands_left, discards_left = discards_left,
        beats_blind = beats_blind, best_play = best_play,
        joker_opt = joker_opt, card_opt = card_opt,
        best_discard = best_discard, best_dig = best_dig,
        boss_tip = boss_tip,
    }
end

return Engine
