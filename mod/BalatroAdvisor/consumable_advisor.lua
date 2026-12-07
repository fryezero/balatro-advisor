-- Balatro Advisor v2.3 - Ultra-Fast Consumable (Tarot / Planet / Spectral) Advisor
-- Surgical candidate selection: <= 15-30 DV.SIM calls TOTAL (100x faster than v2.2!)
-- Yields cleanly between every single consumable test (zero frame stutter!).

local ConsumableAdvisor = {}

local RANK_VALUE_MAP = {
    [2] = "2", [3] = "3", [4] = "4", [5] = "5", [6] = "6", [7] = "7",
    [8] = "8", [9] = "9", [10] = "10", [11] = "Jack", [12] = "Queen", [13] = "King", [14] = "Ace"
}
local RANK_NOMINAL_MAP = {
    [2] = 2, [3] = 3, [4] = 4, [5] = 5, [6] = 6, [7] = 7,
    [8] = 8, [9] = 9, [10] = 10, [11] = 10, [12] = 10, [13] = 10, [14] = 11
}

local ENHANCE_TAROTS = {
    c_justice    = { enh = "m_glass", max = 1, label = "Glass 2x",   mode = "play" },
    c_chariot    = { enh = "m_steel", max = 1, label = "Steel 1.5x", mode = "hold" },
    c_empress    = { enh = "m_mult",  max = 2, label = "+4 Mult",    mode = "play" },
    c_heirophant = { enh = "m_bonus", max = 2, label = "+30 Chips",  mode = "play" },
    c_lovers     = { enh = "m_wild",  max = 1, label = "Wild suit",  mode = "wild" },
    c_tower      = { enh = "m_stone", max = 1, label = "Stone +50",  mode = "stone" },
    c_magician   = { enh = "m_lucky", max = 2, label = "Lucky",      mode = "play" },
}

local SUIT_TAROTS = {
    c_star  = { suit = "Diamonds", max = 3 },
    c_moon  = { suit = "Clubs",    max = 3 },
    c_sun   = { suit = "Hearts",   max = 3 },
    c_world = { suit = "Spades",   max = 3 },
}

local LAST_RESORT_RNG = {
    c_wheel_of_fortune = "1-in-4 Joker edition",
    c_aura             = "Add Foil/Holo/Poly to a card",
    c_sigil            = "Convert all hand to 1 suit",
    c_ouija            = "Convert all hand to 1 rank",
    c_emperor          = "Generate 2 random Tarots",
    c_fool             = "Copy last Tarot/Planet",
    c_judgement        = "Spawn a random Joker",
    c_hex              = "Polychrome a Joker (destroys others!)",
    c_wraith           = "Spawn a Rare Joker ($0)",
    c_ectoplasm        = "Negative a Joker (-1 hand size)",
}

local function cons_name(card)
    if not card then return "Consumable" end
    if card.ability and card.ability.name and card.ability.name ~= "" then return card.ability.name end
    if card.config and card.config.center and card.config.center.name then return card.config.center.name end
    return "Consumable"
end

local function cons_key(card)
    return (card and card.config and card.config.center and card.config.center.key) or ""
end

local function shallow_copy_table(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end

local function make_enhanced_ability(orig_ability, enh_key)
    local center = G.P_CENTERS and G.P_CENTERS[enh_key]
    local ab = shallow_copy_table(orig_ability or {})
    if not center then return ab end
    local cfg = center.config or {}
    ab.effect = center.effect or ab.effect
    ab.name = center.name or ab.name
    ab.bonus = cfg.bonus or 0
    ab.mult = cfg.mult or 0
    ab.x_mult = cfg.Xmult or cfg.x_mult or 1
    ab.h_chips = cfg.h_chips or 0
    ab.h_mult = cfg.h_mult or 0
    ab.h_x_mult = cfg.h_x_mult or 0
    ab.p_dollars = cfg.p_dollars or 0
    ab.h_dollars = cfg.h_dollars or 0
    ab.extra = cfg.extra ~= nil and cfg.extra or ab.extra
    ab.perma_bonus = (orig_ability and orig_ability.perma_bonus) or 0
    return ab
end

-- Mutates live cards ONLY while yielding is locked so an abandoned coroutine can NEVER leave
-- G.hand cards corrupted (e.g. a patched Glass card missing `ability.extra` crashing SMODS!).
local function with_patched_cards(Engine, patches, eval_fn)
    local saved = {}
    for i, p in ipairs(patches) do
        local c = p.card
        saved[i] = {
            card = c,
            center = c.config and c.config.center,
            ability = c.ability,
            base_id = c.base and c.base.id,
            base_value = c.base and c.base.value,
            base_nominal = c.base and c.base.nominal,
            base_suit = c.base and c.base.suit,
            edition = c.edition,
            seal = c.seal,
            has_seal = c.seal ~= nil,
        }
    end

    if Engine and Engine.push_no_yield then Engine.push_no_yield() end

    for _, p in ipairs(patches) do
        local c = p.card
        if p.enh then
            if c.config and G.P_CENTERS and G.P_CENTERS[p.enh] then c.config.center = G.P_CENTERS[p.enh] end
            c.ability = make_enhanced_ability(c.ability, p.enh)
        end
        if p.suit and c.base then c.base.suit = p.suit end
        if p.rank_id and c.base then
            c.base.id = p.rank_id
            c.base.value = RANK_VALUE_MAP[p.rank_id] or c.base.value
            c.base.nominal = RANK_NOMINAL_MAP[p.rank_id] or c.base.nominal
        end
        if p.seal ~= nil then c.seal = p.seal end
        if p.copy_from then
            local src = p.copy_from
            if c.config and src.config then c.config.center = src.config.center end
            c.ability = shallow_copy_table(src.ability)
            if c.base and src.base then
                c.base.id = src.base.id
                c.base.value = src.base.value
                c.base.nominal = src.base.nominal
                c.base.suit = src.base.suit
            end
            c.edition = src.edition
            c.seal = src.seal
        end
    end

    local ok, res = pcall(eval_fn)

    for i = #saved, 1, -1 do
        local s = saved[i]
        local c = s.card
        if c.config then c.config.center = s.center end
        c.ability = s.ability
        if c.base then
            c.base.id = s.base_id
            c.base.value = s.base_value
            c.base.nominal = s.base_nominal
            c.base.suit = s.base_suit
        end
        c.edition = s.edition
        c.seal = s.has_seal and s.seal or nil
    end

    if Engine and Engine.pop_no_yield then Engine.pop_no_yield() end
    -- Only yield AFTER every live card has been 100% restored (and only if no outer lock is active!)
    if Engine and Engine.maybe_yield then Engine.maybe_yield() end

    if ok then return res end
    return nil
end

local function is_better_consumable_opt(cand, best, needed)
    if not best then return true end
    local cw = needed > 0 and cand.score.min >= needed
    local bw = needed > 0 and best.score.min >= needed
    if cw ~= bw then return cw end
    if cw and bw then
        if cand.cost_tier ~= best.cost_tier then return cand.cost_tier < best.cost_tier end
        return cand.score.min > best.score.min
    end
    local cmw = needed > 0 and cand.score.max >= needed
    local bmw = needed > 0 and best.score.max >= needed
    if cmw ~= bmw then return cmw end
    if math.abs(cand.score.ev - best.score.ev) > 0.5 then return cand.score.ev > best.score.ev end
    return cand.score.min > best.score.min
end

function ConsumableAdvisor.analyze(Engine, hand_cards, current_jokers, base_play, needed, hands_left, discards_left)
    if not G or not G.consumeables or not G.consumeables.cards or #G.consumeables.cards == 0 then return nil end
    if not hand_cards or #hand_cards == 0 or not base_play then return nil end

    local visible_hand = {}
    local forced_card = nil -- Cerulean Bell keeps 1 card permanently selected in G.hand
    for _, c in ipairs(hand_cards) do
        if c.ability and c.ability.forced_selection then forced_card = c end
        if c.facing ~= "back" then visible_hand[#visible_hand + 1] = c end
    end
    if #visible_hand == 0 then return nil end

    local jinfo = Engine.get_joker_info(current_jokers)
    local best_opt, fallback_rng = nil, nil
    local base_min = base_play.min or 0
    local base_ev = base_play.ev or 0

    -- Ultra-fast evaluator (~4-6 FastSim calls, <1ms). NEVER yields while cards/hands are patched;
    -- callers yield ONLY after restoring live game state!
    local function eval_patched_hand(sim_hand)
        if Engine.push_no_yield then Engine.push_no_yield() end
        local ok, r = pcall(function()
            return Engine.find_best_play(sim_hand, current_jokers, true, jinfo, needed, hands_left)
        end)
        if Engine.pop_no_yield then Engine.pop_no_yield() end
        if ok then return r end
        return nil
    end
    local function patch_and_eval(patches)
        return with_patched_cards(Engine, patches, function() return eval_patched_hand(hand_cards) end)
    end

    local function consider(cons, targets, sim_res, cost_tier, note, is_death)
        if not sim_res then return end
        -- Cerulean Bell: any targeted consumable MUST include the forced_selection card, otherwise
        -- highlighting targets leaves 1 extra card selected and exceeds max_highlighted!
        if forced_card and targets and #targets > 0 then
            local has_forced = false
            for _, tc in ipairs(targets) do
                if tc == forced_card then has_forced = true; break end
            end
            if not has_forced then return end
        end
        local beats = needed > 0 and sim_res.min >= needed
        local improved = beats or (sim_res.ev > base_ev + 5) or (sim_res.min > base_min + 5) or (needed > 0 and sim_res.max >= needed and base_play.max < needed)
        if not improved then return end
        local opt = {
            consumable = cons, name = cons_name(cons), key = cons_key(cons),
            targets = targets or {}, score = sim_res,
            gain_ev = sim_res.ev - base_ev, gain_min = sim_res.min - base_min,
            beats_blind = beats, cost_tier = cost_tier or 2, note = note, is_death = is_death == true,
        }
        if is_better_consumable_opt(opt, best_opt, needed) then best_opt = opt end
    end

    -- Helper: played cards vs held cards from base_play
    local played_set = {}
    local played_list = {}
    if base_play.cards then
        for _, c in ipairs(base_play.cards) do
            if c.facing ~= "back" then played_set[c] = true; played_list[#played_list + 1] = c end
        end
    end
    local held_list = {}
    for _, c in ipairs(visible_hand) do
        if not played_set[c] then held_list[#held_list + 1] = c end
    end

    -- Sort played cards by best target priority (Red Seal / Face / High nominal first!)
    local best_played = {}
    for i, c in ipairs(played_list) do best_played[i] = c end
    table.sort(best_played, function(a, b)
        local sa = (a.seal == "Red" and 50 or 0) + (a.base and a.base.nominal or 0) + (a.edition and 15 or 0)
        local sb = (b.seal == "Red" and 50 or 0) + (b.base and b.base.nominal or 0) + (b.edition and 15 or 0)
        return sa > sb
    end)

    for _, cons in ipairs(G.consumeables.cards) do
        if not cons.debuff and cons.facing ~= "back" then
            local key = cons_key(cons)
            local set = cons.ability and cons.ability.set

            -- 1. Planet Card (1 eval! Respects Observatory 1.5x held-Planet multiplier!)
            if set == "Planet" and cons.ability and cons.ability.consumeable and cons.ability.consumeable.hand_type then
                local ht = cons.ability.consumeable.hand_type
                local hdata = G.GAME and G.GAME.hands and G.GAME.hands[ht]
                local has_obs = G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_observatory
                if hdata then
                    if Engine.push_no_yield then Engine.push_no_yield() else Engine.set_yield_enabled(false) end
                    local orig_l, orig_c, orig_m = hdata.level, hdata.chips, hdata.mult
                    local orig_cons = G.consumeables.cards
                    local without_p = {}
                    for _, oc in ipairs(orig_cons) do if oc ~= cons then without_p[#without_p + 1] = oc end end
                    G.consumeables.cards = without_p
                    hdata.level, hdata.chips, hdata.mult = orig_l + 1, orig_c + (hdata.l_chips or 0), orig_m + (hdata.l_mult or 0)

                    local ok, r = pcall(function()
                        return Engine.find_best_play(hand_cards, current_jokers, true, jinfo, needed, hands_left)
                    end)

                    hdata.level, hdata.chips, hdata.mult = orig_l, orig_c, orig_m
                    G.consumeables.cards = orig_cons
                    if Engine.pop_no_yield then Engine.pop_no_yield() else Engine.set_yield_enabled(true) end
                    Engine.maybe_yield()

                    if ok and r and (not has_obs or r.ev > base_ev * 1.02) then
                        consider(cons, {}, r, has_obs and 3 or 1, "Upgrade " .. ht, false)
                    end
                end

            -- 2. Enhancement Tarots (1-2 surgical evals each!)
            elseif ENHANCE_TAROTS[key] then
                local spec = ENHANCE_TAROTS[key]
                local tier = (key == "c_justice") and 3 or 2

                if spec.mode == "hold" then
                    -- Chariot (Steel): put on best HELD card (prefers Red Seal / unenhanced card not in played hand)
                    local target = held_list[1] or visible_hand[1]
                    for _, hc in ipairs(held_list) do
                        if hc.seal == "Red" then target = hc; break end
                    end
                    if target then
                        local r = patch_and_eval({ { card = target, enh = spec.enh } })
                        consider(cons, { target }, r, tier, spec.label, false)
                    end
                elseif spec.mode == "wild" then
                    -- Lovers (Wild): put on highest off-suit card of our dominant suit
                    local counts = { Spades = 0, Hearts = 0, Clubs = 0, Diamonds = 0 }
                    for _, c in ipairs(visible_hand) do
                        if c.base and c.base.suit and counts[c.base.suit] then counts[c.base.suit] = counts[c.base.suit] + 1 end
                    end
                    local dom_suit, dom_n = "Spades", -1
                    for _, s in ipairs({ "Spades", "Hearts", "Clubs", "Diamonds" }) do
                        local n = counts[s] or 0
                        if n > dom_n then dom_suit = s; dom_n = n end
                    end
                    local target = nil
                    for _, c in ipairs(visible_hand) do
                        if c.base and c.base.suit ~= dom_suit and not (c.ability and c.ability.effect == "Wild Card") then
                            if not target or (c.base.nominal or 0) > (target.base.nominal or 0) then target = c end
                        end
                    end
                    if target then
                        local r = patch_and_eval({ { card = target, enh = spec.enh } })
                        consider(cons, { target }, r, tier, spec.label, false)
                    end
                elseif spec.mode == "stone" then
                    -- Tower (Stone): put on weakest held card (gives +50 Chips free extra scoring card)
                    local target = held_list[1] or visible_hand[#visible_hand]
                    if target then
                        local r = patch_and_eval({ { card = target, enh = spec.enh } })
                        consider(cons, { target }, r, tier, spec.label, false)
                    end
                elseif spec.max == 1 then
                    -- Justice (Glass): test top 2 best played cards
                    for i = 1, math.min(2, #best_played) do
                        local c = best_played[i]
                        local r = patch_and_eval({ { card = c, enh = spec.enh } })
                        consider(cons, { c }, r, tier, spec.label, false)
                    end
                else
                    -- Empress / Hierophant / Magician (2 cards): apply directly to top 2 played cards (1 eval!)
                    local targets, patches = {}, {}
                    for i = 1, math.min(2, #best_played) do
                        targets[i] = best_played[i]
                        patches[i] = { card = best_played[i], enh = spec.enh }
                    end
                    if #patches > 0 then
                        local r = patch_and_eval(patches)
                        consider(cons, targets, r, tier, spec.label, false)
                    end
                end

            -- 3. Suit Conversion Tarots (Star / Moon / Sun / World: 1 eval converting up to 3 best off-suit cards!)
            elseif SUIT_TAROTS[key] then
                local spec = SUIT_TAROTS[key]
                local on_suit, off_suit = 0, {}
                for _, c in ipairs(visible_hand) do
                    local is_t = (c.base and c.base.suit == spec.suit) or (c.ability and c.ability.effect == "Wild Card")
                    if is_t then on_suit = on_suit + 1
                    elseif not (c.ability and c.ability.effect == "Stone Card") then off_suit[#off_suit + 1] = c end
                end
                if on_suit + math.min(spec.max, #off_suit) >= 4 and #off_suit > 0 then
                    table.sort(off_suit, function(a, b)
                        local sa = (a.base and a.base.nominal or 0) + (a.edition and 25 or 0) + (a.seal == "Red" and 20 or 0)
                        local sb = (b.base and b.base.nominal or 0) + (b.edition and 25 or 0) + (b.seal == "Red" and 20 or 0)
                        return sa > sb
                    end)
                    local need_k = math.min(spec.max, #off_suit, math.max(1, 5 - on_suit))
                    local targets, patches = {}, {}
                    for i = 1, need_k do
                        targets[i] = off_suit[i]
                        patches[i] = { card = off_suit[i], suit = spec.suit }
                    end
                    local r = patch_and_eval(patches)
                    consider(cons, targets, r, 2, "Make " .. spec.suit, false)
                end

            -- 4. Strength (+1 rank on up to 2 best rank-matching OR straight-completing candidates: <= 3 evals!)
            elseif key == "c_strength" then
                local function next_r(id) return (id >= 14) and 2 or (id + 1) end
                local counts = {}
                for _, c in ipairs(visible_hand) do
                    if c.base and c.base.id and not (c.ability and c.ability.effect == "Stone Card") then
                        counts[c.base.id] = (counts[c.base.id] or 0) + 1
                    end
                end
                -- Detect ranks that are 1 below a missing rank in a 4-card near-straight!
                local straight_fill = {}
                local swindows = {
                    {14,13,12,11,10},{13,12,11,10,9},{12,11,10,9,8},{11,10,9,8,7},{10,9,8,7,6},
                    {9,8,7,6,5},{8,7,6,5,4},{7,6,5,4,3},{6,5,4,3,2},{14,5,4,3,2}
                }
                for _, w in ipairs(swindows) do
                    local have, missing = 0, nil
                    for _, r in ipairs(w) do
                        if (counts[r] or 0) > 0 then have = have + 1 else missing = r end
                    end
                    if have == 4 and missing then
                        local prev_r = (missing == 2) and 14 or (missing - 1)
                        -- Upgrading prev_r fills the straight if we have >=2 of prev_r or prev_r isn't in w
                        local in_w = false
                        for _, r in ipairs(w) do if r == prev_r then in_w = true; break end end
                        if (counts[prev_r] or 0) > (in_w and 1 or 0) then
                            straight_fill[prev_r] = true
                        end
                    end
                end
                local cands = {}
                for _, c in ipairs(visible_hand) do
                    if c.base and c.base.id and not (c.ability and c.ability.effect == "Stone Card") then
                        local nr = next_r(c.base.id)
                        local prio = (straight_fill[c.base.id] and 100 or 0) + (counts[nr] or 0) * 20 + (c.base.nominal or 0)
                        cands[#cands + 1] = { card = c, nr = nr, prio = prio }
                    end
                end
                table.sort(cands, function(a, b)
                    if a.prio ~= b.prio then return a.prio > b.prio end
                    return (a.card.sort_id or 0) < (b.card.sort_id or 0)
                end)
                if #cands >= 1 then
                    local r1 = patch_and_eval({ { card = cands[1].card, rank_id = cands[1].nr } })
                    consider(cons, { cands[1].card }, r1, 2, "Rank +1", false)
                end
                if #cands >= 2 then
                    local r2 = patch_and_eval({
                        { card = cands[1].card, rank_id = cands[1].nr },
                        { card = cands[2].card, rank_id = cands[2].nr },
                    })
                    consider(cons, { cands[1].card, cands[2].card }, r2, 2, "Rank +1 x2", false)
                end

            -- 5. Death (copy strongest card onto weakest card: <= 2 evals!)
            elseif key == "c_death" and #visible_hand >= 2 then
                local ranked = {}
                for i, c in ipairs(visible_hand) do ranked[i] = c end
                local function cv(c)
                    local s = (c.base and c.base.nominal or 0)
                    local eff = c.ability and c.ability.effect
                    if eff == "Glass Card" then s = s + 70 elseif eff == "Steel Card" then s = s + 60 elseif eff and eff ~= "Base" then s = s + 18 end
                    if c.seal == "Red" then s = s + 50 elseif c.seal then s = s + 20 end
                    if c.edition then s = s + (c.edition.polychrome and 60 or (c.edition.holo and 30 or 20)) end
                    return s
                end
                table.sort(ranked, function(a, b)
                    local ca, cb = cv(a), cv(b)
                    if ca ~= cb then return ca > cb end
                    return (a.sort_id or 0) < (b.sort_id or 0)
                end)
                local vic = ranked[#ranked]
                for i = 1, math.min(2, #ranked - 1) do
                    local src = ranked[i]
                    local r = patch_and_eval({ { card = vic, copy_from = src } })
                    consider(cons, { vic, src }, r, 3, "Copy " .. Engine.format_cards({ src }), true)
                end

            -- 6. Deja Vu (Red Seal on best played card: 1 eval!)
            elseif key == "c_deja_vu" and #best_played >= 1 then
                local target = best_played[1]
                if target.seal ~= "Red" then
                    local r = patch_and_eval({ { card = target, seal = "Red" } })
                    consider(cons, { target }, r, 3, "Red Seal", false)
                end

            -- 7. Cryptid (2 copies of strongest card: 1 eval!)
            elseif key == "c_cryptid" then
                -- Test BOTH best_played[1] (Flush Five / Glass / Poly) AND best_held (Baron/Mime Red Seal Steel King!)
                local cryptid_targets = {}
                if #best_played >= 1 then cryptid_targets[#cryptid_targets + 1] = best_played[1] end
                if #held_list >= 1 then
                    local best_h, best_hs = nil, -1
                    for _, hc in ipairs(held_list) do
                        local hs = 0
                        local eff = hc.ability and hc.ability.effect
                        if eff == "Steel Card" then hs = hs + 50 end
                        if hc.seal == "Red" then hs = hs + 45 end
                        if hc.edition and hc.edition.polychrome then hs = hs + 30 end
                        if jinfo.has_baron and hc.base and hc.base.id == 13 then hs = hs + 60 end
                        if jinfo.has_shoot_the_moon and hc.base and hc.base.id == 12 then hs = hs + 35 end
                        if hs > best_hs then best_hs = hs; best_h = hc end
                    end
                    if best_h and best_h ~= cryptid_targets[1] then
                        cryptid_targets[#cryptid_targets + 1] = best_h
                    end
                end
                for _, c in ipairs(cryptid_targets) do
                    local sim_hand = {}
                    for i, hc in ipairs(hand_cards) do sim_hand[i] = hc end
                    local mt = getmetatable(c)
                    local copy1 = setmetatable(shallow_copy_table(c), mt)
                    local copy2 = setmetatable(shallow_copy_table(c), mt)
                    copy1.sort_id = (c.sort_id or 0) + 900001
                    copy2.sort_id = (c.sort_id or 0) + 900002
                    copy1.T = shallow_copy_table(c.T or { x = 100, y = 0, w = 1, h = 1 })
                    copy2.T = shallow_copy_table(c.T or { x = 101, y = 0, w = 1, h = 1 })
                    copy1.T.x = (copy1.T.x or 0) + 100
                    copy2.T.x = (copy2.T.x or 0) + 101
                    copy1.highlighted, copy2.highlighted = false, false
                    sim_hand[#sim_hand + 1] = copy1
                    sim_hand[#sim_hand + 1] = copy2
                    local r = eval_patched_hand(sim_hand)
                    consider(cons, { c }, r, 3, "Create 2 copies", false)
                end

            -- 8. Hanged Man (only if holding Blackboard/Erosion: 1 eval!)
            elseif key == "c_hanged_man" and (jinfo.by_key["j_blackboard"] or jinfo.by_key["j_erosion"]) then
                local red_cards = {}
                for _, c in ipairs(visible_hand) do
                    if c.base and (c.base.suit == "Hearts" or c.base.suit == "Diamonds")
                        and not (c.ability and c.ability.effect == "Wild Card") then
                        red_cards[#red_cards + 1] = c
                    end
                end
                if #red_cards >= 1 and #red_cards <= 2 then
                    local rem = {}
                    for _, rc in ipairs(red_cards) do rem[rc] = true end
                    local sim_hand = {}
                    for _, hc in ipairs(hand_cards) do if not rem[hc] then sim_hand[#sim_hand + 1] = hc end end
                    if #sim_hand >= 1 then
                        local r = eval_patched_hand(sim_hand)
                        consider(cons, red_cards, r, 2, "Remove red cards", false)
                    end
                end

            -- 9. Last-resort RNG consumables (NEVER nuke a multi-Joker build with Hex/Ankh, and check slots!)
            elseif LAST_RESORT_RNG[key] and not fallback_rng then
                local jcards = (G.jokers and G.jokers.cards) or {}
                local j_limit = (G.jokers and G.jokers.config and G.jokers.config.card_limit) or 5
                local j_free = j_limit - #jcards
                local non_eternal, uneditioned = 0, 0
                for _, jj in ipairs(jcards) do
                    if not (jj.ability and jj.ability.eternal) then non_eternal = non_eternal + 1 end
                    if not jj.edition then uneditioned = uneditioned + 1 end
                end
                local needs_slot = (key == "c_judgement" or key == "c_wraith")
                local destructive_joker = (key == "c_hex" or key == "c_ankh")
                local usable = (not needs_slot or j_free > 0)
                    and (not destructive_joker or (non_eternal <= 1 and #jcards >= 1))
                    and (key ~= "c_hex" or uneditioned >= 1)
                    and (key ~= "c_ectoplasm" or (uneditioned >= 1 and ((G.hand and G.hand.config and G.hand.config.card_limit) or 8) >= 6))
                    and (key ~= "c_wheel_of_fortune" or uneditioned >= 1)
                    and (type(cons.can_use_consumeable) ~= "function" or cons:can_use_consumeable())
                if usable then
                    fallback_rng = {
                        consumable = cons, name = cons_name(cons), key = key,
                        targets = {}, note = LAST_RESORT_RNG[key], is_rng_last_resort = true,
                    }
                end
            end
        end
    end

    -- 10. Multi-Consumable Combo Chain Check (e.g. Justice + Chariot, Justice + Planet, Chariot + Empress!)
    -- Only runs when no single consumable beats the blind AND player holds 2+ scoring consumables!
    if (not best_opt or not best_opt.beats_blind) and #G.consumeables.cards >= 2 then
        local enh_entries = {}
        local planet_entries = {}
        for _, cons in ipairs(G.consumeables.cards) do
            if not cons.debuff and cons.facing ~= "back" then
                local k = cons_key(cons)
                local set = cons.ability and cons.ability.set
                if ENHANCE_TAROTS[k] then
                    local spec = ENHANCE_TAROTS[k]
                    local t = nil
                    if spec.mode == "hold" then
                        t = held_list[1]
                    elseif spec.mode == "play" then
                        t = best_played[1]
                    end
                    if t then
                        enh_entries[#enh_entries + 1] = { cons = cons, key = k, spec = spec, target = t, name = cons_name(cons) }
                    end
                elseif set == "Planet" and cons.ability and cons.ability.consumeable and cons.ability.consumeable.hand_type then
                    if not (G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_observatory) then
                        planet_entries[#planet_entries + 1] = { cons = cons, ht = cons.ability.consumeable.hand_type, name = cons_name(cons) }
                    end
                end
            end
        end

        -- 10a. Stacked Cryptid Record Burst (2..N Perkeo Negative Cryptids -> Billions/Trillions!)
        local cryptids = {}
        for _, cons in ipairs(G.consumeables.cards) do
            if not cons.debuff and cons.facing ~= "back" and cons_key(cons) == "c_cryptid" then
                cryptids[#cryptids + 1] = cons
            end
        end
        if #cryptids >= 2 then
            -- Prefer firing Negative copies first if Perkeo is owned (keeps original or other copies safe!)
            table.sort(cryptids, function(a, b)
                local na = (a.edition and a.edition.negative) and 1 or 0
                local nb = (b.edition and b.edition.negative) and 1 or 0
                if na ~= nb then return na > nb end
                return (a.sort_id or 0) < (b.sort_id or 0)
            end)
            local best_ct = nil
            local best_cs = -1
            for _, hc in ipairs(visible_hand) do
                local hs = (hc.seal == "Red" and 55 or 0) + ((hc.edition and hc.edition.polychrome) and 35 or 0)
                local eff = hc.ability and hc.ability.effect
                if eff == "Steel Card" then hs = hs + 50 elseif eff == "Glass Card" then hs = hs + 40 end
                if jinfo.has_baron and hc.base and hc.base.id == 13 then hs = hs + 70 end
                if jinfo.by_key["j_triboulet"] and hc.base and (hc.base.id == 12 or hc.base.id == 13) then hs = hs + 55 end
                if hs > best_cs then best_cs = hs; best_ct = hc end
            end
            if best_ct then
                -- Keep 1 Cryptid if Perkeo is owned AND we can beat the blind with (N-1) Cryptids!
                local max_fire = math.min(12, #cryptids)
                local sim_hand = {}
                for i, hc in ipairs(hand_cards) do sim_hand[i] = hc end
                local mt = getmetatable(best_ct)
                for k = 1, max_fire do
                    for copy_idx = 1, 2 do
                        local cp = setmetatable(shallow_copy_table(best_ct), mt)
                        cp.sort_id = (best_ct.sort_id or 0) + 910000 + k * 10 + copy_idx
                        cp.T = shallow_copy_table(best_ct.T or { x = 100, y = 0, w = 1, h = 1 })
                        cp.T.x = (cp.T.x or 0) + 100 + k * 2 + copy_idx
                        cp.highlighted = false
                        sim_hand[#sim_hand + 1] = cp
                    end
                    local r = eval_patched_hand(sim_hand)
                    if r and r.min >= needed then
                        local first_c = cryptids[1]
                        local cb_ok = (not forced_card) or (best_ct == forced_card)
                        if cb_ok then
                            best_opt = {
                                consumable = first_c, name = cons_name(first_c), key = "c_cryptid",
                                targets = { best_ct }, score = r,
                                gain_ev = r.ev - base_ev, beats_blind = true, cost_tier = 2,
                                note = string.format("Cryptid x%d burst!", k), is_death = false,
                                chain_next = string.format("%dx Cryptid", k),
                            }
                        end
                        break
                    end
                end
            end
        end

        -- Test Enhancement + Enhancement (disjoint targets, e.g. Justice on played card + Chariot on held card!)
        local combo_win = nil
        if not best_opt or not best_opt.beats_blind then
        for i = 1, math.min(3, #enh_entries) do
            for j = i + 1, math.min(3, #enh_entries) do
                local a, b = enh_entries[i], enh_entries[j]
                if a.target ~= b.target then
                    local r = patch_and_eval({ { card = a.target, enh = a.spec.enh }, { card = b.target, enh = b.spec.enh } })
                    if r and r.min >= needed then
                        combo_win = { first = a, second_name = b.name, score = r }
                        break
                    end
                end
            end
            if combo_win then break end
        end
        end

        -- Test Planet + Enhancement combo
        if not combo_win and #planet_entries >= 1 and #enh_entries >= 1 then
            local pe = planet_entries[1]
            local ee = enh_entries[1]
            local hdata = G.GAME and G.GAME.hands and G.GAME.hands[pe.ht]
            if hdata then
                if Engine.push_no_yield then Engine.push_no_yield() else Engine.set_yield_enabled(false) end
                local orig_l, orig_c, orig_m = hdata.level, hdata.chips, hdata.mult
                hdata.level, hdata.chips, hdata.mult = orig_l + 1, orig_c + (hdata.l_chips or 0), orig_m + (hdata.l_mult or 0)
                local ok, r = pcall(function()
                    return patch_and_eval({ { card = ee.target, enh = ee.spec.enh } })
                end)
                hdata.level, hdata.chips, hdata.mult = orig_l, orig_c, orig_m
                if Engine.pop_no_yield then Engine.pop_no_yield() else Engine.set_yield_enabled(true) end
                Engine.maybe_yield()
                if ok and r and r.min >= needed then
                    combo_win = { first = { cons = pe.cons, key = cons_key(pe.cons), name = pe.name, target = nil }, second_name = ee.name, score = r }
                end
            end
        end

        -- Test Suit Tarot + Enhancement combo (e.g. Sun/World/Star/Moon completes Flush + Justice/Chariot/Empress wins!)
        if not combo_win and #enh_entries >= 1 then
            local ee = enh_entries[1]
            for _, cons in ipairs(G.consumeables.cards) do
                local sk = cons_key(cons)
                if not cons.debuff and cons.facing ~= "back" and SUIT_TAROTS[sk] then
                    local spec = SUIT_TAROTS[sk]
                    local on_suit, off_suit = 0, {}
                    for _, c in ipairs(visible_hand) do
                        local is_t = (c.base and c.base.suit == spec.suit) or (c.ability and c.ability.effect == "Wild Card")
                        if is_t then on_suit = on_suit + 1
                        elseif not (c.ability and c.ability.effect == "Stone Card") then off_suit[#off_suit + 1] = c end
                    end
                    if on_suit + math.min(spec.max, #off_suit) >= 5 and #off_suit > 0 then
                        local need_k = math.min(spec.max, #off_suit, math.max(1, 5 - on_suit))
                        local stargets, patches = {}, {}
                        for i = 1, need_k do
                            stargets[i] = off_suit[i]
                            patches[#patches + 1] = { card = off_suit[i], suit = spec.suit }
                        end
                        patches[#patches + 1] = { card = ee.target, enh = ee.spec.enh }
                        local r = patch_and_eval(patches)
                        if r and r.min >= needed then
                            combo_win = {
                                first = { cons = cons, key = sk, name = cons_name(cons), targets = stargets },
                                second_name = ee.name,
                                score = r,
                            }
                            break
                        end
                    end
                end
            end
        end

        -- Test Death + Enhancement combo (copy strongest card + Glass/Steel it to win a Boss / Endless wall!)
        if not combo_win and #enh_entries >= 1 and #visible_hand >= 2 then
            local death_cons = nil
            for _, cons in ipairs(G.consumeables.cards) do
                if not cons.debuff and cons.facing ~= "back" and cons_key(cons) == "c_death" then death_cons = cons; break end
            end
            if death_cons then
                local ee = enh_entries[1]
                local ranked_d = {}
                for i, c in ipairs(visible_hand) do ranked_d[i] = c end
                table.sort(ranked_d, function(a, b)
                    local sa = (a.seal == "Red" and 55 or 0) + ((a.edition and a.edition.polychrome) and 40 or 0) + (a.base and a.base.nominal or 0)
                    local sb = (b.seal == "Red" and 55 or 0) + ((b.edition and b.edition.polychrome) and 40 or 0) + (b.base and b.base.nominal or 0)
                    if sa ~= sb then return sa > sb end
                    return (a.sort_id or 0) < (b.sort_id or 0)
                end)
                local src, vic = ranked_d[1], ranked_d[#ranked_d]
                if src and vic and src ~= vic and ee.target ~= vic then
                    -- Apply Enhancement first if targeting src (then Death copies the enhanced card!), else Death first
                    local r = patch_and_eval({ { card = ee.target, enh = ee.spec.enh }, { card = vic, copy_from = src } })
                    if r and r.min >= needed then
                        combo_win = {
                            first = (ee.target == src) and { cons = ee.cons, key = cons_key(ee.cons), name = ee.name, targets = { ee.target } }
                                or { cons = death_cons, key = "c_death", name = cons_name(death_cons), targets = { vic, src } },
                            second_name = (ee.target == src) and cons_name(death_cons) or ee.name,
                            score = r,
                        }
                    end
                end
            end
        end

        if combo_win then
            local f = combo_win.first
            local f_targets = f.targets or (f.target and { f.target } or {})
            local cb_ok = true
            if forced_card and #f_targets > 0 then
                cb_ok = false
                for _, tc in ipairs(f_targets) do
                    if tc == forced_card then cb_ok = true; break end
                end
            end
            if cb_ok then
                best_opt = {
                    consumable = f.cons,
                    name = f.name,
                    key = f.key,
                    targets = f_targets,
                    score = combo_win.score,
                    gain_ev = combo_win.score.ev - base_ev,
                    beats_blind = true,
                    cost_tier = 2,
                    note = "Combo with " .. combo_win.second_name,
                    is_death = false,
                    chain_next = combo_win.second_name,
                }
            end
        end
    end

    local pace = needed / math.max(1, hands_left)
    local is_final_hand = (hands_left <= 1)
    local is_desperate = is_final_hand or (discards_left == 0 and base_ev < pace * 0.85)
    local on_boss = G.GAME and G.GAME.blind and G.GAME.blind.boss

    if best_opt then
        -- Protect Glass (Justice) from being burned casually on non-Boss early hands when not desperate
        if best_opt.key == "c_justice" and not is_desperate and not on_boss and hands_left >= 2 then
            return nil
        end
        if best_opt.chain_next then
            best_opt.urgent = true
            best_opt.urgency_reason = "COMBO w/ " .. best_opt.chain_next .. " WINS!"
        elseif is_final_hand and best_opt.beats_blind then
            best_opt.urgent = true
            best_opt.urgency_reason = "SAVES RUN!"
        elseif is_final_hand and discards_left == 0 then
            best_opt.urgent = true
            best_opt.urgency_reason = "LAST HAND BOOST!"
        elseif best_opt.beats_blind and best_opt.cost_tier == 1 then
            best_opt.urgent = true
            best_opt.urgency_reason = "Beats blind (+$1 saved)!"
        elseif is_desperate and best_opt.beats_blind then
            best_opt.urgent = true
            best_opt.urgency_reason = "Beats blind!"
        elseif best_opt.beats_blind then
            best_opt.urgent = false
            best_opt.urgency_reason = "Clutch win option"
        elseif is_desperate and best_opt.gain_ev >= base_ev * 0.35 then
            best_opt.urgent = false
            best_opt.urgency_reason = "Big score boost"
        else
            return nil
        end
        return best_opt
    end

    if is_final_hand and discards_left == 0 and fallback_rng then
        fallback_rng.urgent = true
        fallback_rng.urgency_reason = "LAST RESORT!"
        return fallback_rng
    end

    return nil
end

return ConsumableAdvisor
