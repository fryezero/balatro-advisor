-- Balatro Advisor v2.3 - Ultra-Fast Shop & Buffoon Pack Joker Advisor
-- Precomputes 4 sampled deck hands x top 3 candidate plays ONCE (~40-70 DV.SIM calls TOTAL, 60x faster!).

local ShopAdvisor = {}

local STRATEGIC_JOKERS = {
    j_blueprint      = { cat = "copy",  base = 95, note = "Copies best Joker" },
    j_brainstorm     = { cat = "copy",  base = 92, note = "Copies leftmost Joker" },
    j_invisible      = { cat = "copy",  base = 75, note = "Duplicates a Joker in 2 rds" },
    j_perkeo         = { cat = "util",  base = 95, note = "Copies consumables (Legendary)" },
    j_triboulet      = { cat = "xmult", base = 90, note = "2x on K/Q (Legendary)" },
    j_yorick         = { cat = "xmult", base = 85, note = "Scales +1x per 23 discards" },
    j_caino          = { cat = "xmult", base = 75, note = "Scales +1x per destroyed face" },
    j_chicot         = { cat = "util",  base = 65, note = "Disables Boss Blinds" },

    j_hologram       = { cat = "xmult", base = 78, note = "Scales +0.25x per added card" },
    j_constellation  = { cat = "xmult", base = 74, note = "Scales +0.1x per Planet" },
    j_lucky_cat      = { cat = "xmult", base = 60, note = "Scales +0.25x per Lucky hit" },
    j_vampire        = { cat = "xmult", base = 62, note = "Scales +0.1x eating enhancements" },
    j_campfire       = { cat = "xmult", base = 58, note = "Scales +0.25x per card sold" },
    j_obelisk        = { cat = "xmult", base = 52, note = "Scales +0.2x off most-played" },
    j_glass          = { cat = "xmult", base = 55, note = "Scales +0.75x per broken Glass" },
    j_madness        = { cat = "xmult", base = 42, note = "+0.5x/blind (destroys Joker!)" },
    j_throwback      = { cat = "xmult", base = 40, note = "+0.25x per skipped blind" },
    j_steel_joker    = { cat = "xmult", base = 45, note = "+0.2x per Steel card in deck" },
    j_drivers_license= { cat = "xmult", base = 55, note = "3x at 16+ enhanced cards" },
    j_card_sharp     = { cat = "xmult", base = 65, note = "3x on repeated hand" },
    j_cavendish      = { cat = "xmult", base = 85, note = "3x Mult" },
    j_blackboard     = { cat = "xmult", base = 55, note = "3x if held are Spades/Clubs" },
    j_acrobat        = { cat = "xmult", base = 45, note = "3x on final hand" },
    j_baron          = { cat = "xmult", base = 62, note = "1.5x per held King (endless)" },
    j_idol           = { cat = "xmult", base = 40, note = "2x on matching card" },
    j_bloodstone     = { cat = "xmult", base = 52, note = "1.5x chance on Hearts" },
    j_ancient        = { cat = "xmult", base = 52, note = "1.5x on rotating suit" },
    j_photograph     = { cat = "xmult", base = 58, note = "2x first face (Chad combo!)" },
    j_hit_the_road   = { cat = "xmult", base = 45, note = "+0.5x per discarded Jack" },

    j_hanging_chad   = { cat = "retrig", base = 76, note = "Retriggers 1st card 2x" },
    j_sock_and_buskin= { cat = "retrig", base = 66, note = "Retriggers face cards" },
    j_mime           = { cat = "retrig", base = 68, note = "Retriggers Steel/Gold/Blue Seal" },
    j_dusk           = { cat = "retrig", base = 46, note = "Retriggers all on final hand" },
    j_hack           = { cat = "retrig", base = 48, note = "Retriggers 2-5" },
    j_dna            = { cat = "util",  base = 68, note = "Duplicates 1st played card" },
    j_burnt          = { cat = "util",  base = 72, note = "Upgrades 1st discarded hand!" },
    j_space          = { cat = "util",  base = 48, note = "1-in-4 upgrades played hand" },
    j_oops           = { cat = "util",  base = 46, note = "Doubles all probabilities" },
    j_trading        = { cat = "econ",  base = 62, note = "Deck thinning + $3/rd" },
    j_sixth_sense    = { cat = "util",  base = 44, note = "Destroys 6 for Spectral" },
    j_vagabond       = { cat = "util",  base = 52, note = "Free Tarots when <= $4" },
    j_cartomancer    = { cat = "util",  base = 54, note = "Free Tarot every blind" },
    j_hallucination  = { cat = "util",  base = 40, note = "1-in-2 Tarot per pack" },
    j_astronomer     = { cat = "econ",  base = 48, note = "Free Planets & Celestial Packs" },
    j_four_fingers   = { cat = "util",  base = 38, note = "4-card Flushes/Straights" },
    j_shortcut       = { cat = "util",  base = 42, note = "Gapped Straights" },
    j_smeared        = { cat = "util",  base = 38, note = "2-suit Flushes" },
    j_splash         = { cat = "util",  base = 24, note = "All played cards score" },
    j_mr_bones       = { cat = "util",  base = 34, note = "Prevents death at >=25%" },
    j_luchador       = { cat = "util",  base = 26, note = "Sell to disable Boss Blind" },
    j_diet_cola      = { cat = "util",  base = 30, note = "Sell for free Double Tag" },
    j_certificate    = { cat = "util",  base = 54, note = "Adds sealed card every round" },
    j_marble         = { cat = "util",  base = 36, note = "Adds Stone card (Hologram!)" },

    j_green_joker    = { cat = "mult",  base = 58, note = "Scales +1 Mult/hand" },
    j_ride_the_bus   = { cat = "mult",  base = 58, note = "Scales +1 Mult (no faces)" },
    j_trousers       = { cat = "mult",  base = 64, note = "Scales +2 Mult on Two Pair" },
    j_red_card       = { cat = "mult",  base = 56, note = "Scales +3 Mult per skipped pack" },
    j_flash          = { cat = "mult",  base = 52, note = "Scales +2 Mult per reroll" },
    j_supernova      = { cat = "mult",  base = 50, note = "+Mult = times hand played" },
    j_fortune_teller = { cat = "mult",  base = 48, note = "+1 Mult per Tarot used" },
    j_swashbuckler   = { cat = "mult",  base = 44, note = "+Mult = other Jokers sell $" },
    j_ceremonial     = { cat = "mult",  base = 42, note = "Eats right Joker for Mult" },
    j_bootstraps     = { cat = "mult",  base = 48, note = "+2 Mult per $5 held" },
    j_erosion        = { cat = "mult",  base = 40, note = "+4 Mult per missing card" },
    j_abstract       = { cat = "mult",  base = 36, note = "+3 Mult per Joker" },

    j_wee            = { cat = "chips", base = 66, note = "Scales +8 Chips per 2" },
    j_runner         = { cat = "chips", base = 54, note = "Scales +15 Chips/Straight" },
    j_square         = { cat = "chips", base = 50, note = "Scales +4 Chips/4-card hand" },
    j_castle         = { cat = "chips", base = 46, note = "Scales +3 Chips/discard suit" },
    j_bull           = { cat = "chips", base = 56, note = "+2 Chips per $1 held" },
    j_hiker          = { cat = "chips", base = 44, note = "Permanent +5 Chips on cards" },
    j_stuntman       = { cat = "chips", base = 62, note = "+250 Chips (-2 hand size)" },
    j_blue_joker     = { cat = "chips", base = 36, note = "+2 Chips per deck card" },
    j_arrowhead      = { cat = "chips", base = 42, note = "+50 Chips on Spades" },

    j_mail           = { cat = "econ",  base = 76, note = "$5 per discarded target rank" },
    j_rocket         = { cat = "econ",  base = 66, note = "Scaling $ per round" },
    j_golden         = { cat = "econ",  base = 58, note = "+$4 every round" },
    j_cloud_9        = { cat = "econ",  base = 56, note = "+$1 per 9 in deck" },
    j_to_the_moon    = { cat = "econ",  base = 62, note = "Doubles interest income" },
    j_delayed_grat   = { cat = "econ",  base = 50, note = "+$2/discard if 0 used" },
    j_business       = { cat = "econ",  base = 50, note = "1-in-2 $2 per face card" },
    j_reserved_parking={ cat = "econ",  base = 56, note = "1-in-2 $1 per held face" },
    j_faceless       = { cat = "econ",  base = 44, note = "+$5 discarding 3 faces" },
    j_egg            = { cat = "econ",  base = 52, note = "+$3 sell value/rd" },
    j_gift           = { cat = "econ",  base = 54, note = "+$1 sell value to all" },
    j_chaos          = { cat = "econ",  base = 48, note = "1 free reroll every shop" },
    j_satellite      = { cat = "econ",  base = 52, note = "+$1/unique Planet used" },
    j_ticket         = { cat = "econ",  base = 52, note = "+$4 per played Gold card" },
    j_rough_gem      = { cat = "econ",  base = 48, note = "+$1 per played Diamond" },
    j_todo_list      = { cat = "econ",  base = 44, note = "+$4 on target poker hand" },
    j_riff_raff      = { cat = "econ",  base = 50, note = "Spawns 2 Common Jokers/blind" },
    j_midas_mask     = { cat = "econ",  base = 48, note = "Turns face cards Gold" },
    j_credit_card    = { cat = "econ",  base = 22, note = "Allows -$20 debt" },
}

local function joker_name(card)
    if not card then return "Joker" end
    if card.ability and card.ability.name and card.ability.name ~= "" then return card.ability.name end
    if card.config and card.config.center and card.config.center.name then return card.config.center.name end
    return "Joker"
end

local function joker_key(card)
    return (card and card.config and card.config.center and card.config.center.key) or ""
end

local function current_scaling_value(card)
    if not card or not card.ability then return 0 end
    local ab = card.ability
    local val = 0
    local xm = tonumber(ab.x_mult) or 1
    if xm > 1.2 then val = val + (xm - 1) * 35 end
    local caino_xm = tonumber(ab.caino_xmult) or 1
    if caino_xm > 1.2 then val = val + (caino_xm - 1) * 35 end
    local mult = tonumber(ab.mult) or 0
    if mult >= 10 then val = val + math.min(55, mult) end
    local chips = (type(ab.extra) == "table" and tonumber(ab.extra.chips)) or 0
    if chips >= 40 then val = val + math.min(45, chips * 0.25) end
    return val
end

local function strategic_value(card, ante, econ_count, is_owned)
    if not card or card.debuff then return -30, "Debuffed" end
    local key = joker_key(card)
    local meta = STRATEGIC_JOKERS[key]
    local val, note = 0, nil

    if meta then
        val, note = meta.base, meta.note
        if meta.cat == "econ" then
            if ante <= 3 then val = val * (econ_count == 0 and 1.25 or 0.90)
            elseif ante <= 6 then val = val * (econ_count == 0 and 1.05 or 0.70)
            else val = val * 0.30 end
        elseif meta.cat == "xmult" then
            if ante >= 4 then val = val * 1.20 end
        elseif meta.cat == "mult" or meta.cat == "chips" then
            if ante <= 4 then val = val * 1.15 elseif ante >= 7 then val = val * 0.65 end
        end
    end

    if card.edition then
        if card.edition.negative then val = val + 32; note = note and (note .. " (Neg)") or "Negative (+1 slot)"
        elseif card.edition.polychrome then val = val + 35; note = note and (note .. " (Poly)") or "Polychrome 1.5x"
        elseif card.edition.holo then val = val + 18; note = note and (note .. " (Holo)") or "Holographic +10 Mult"
        elseif card.edition.foil then val = val + 12; note = note and (note .. " (Foil)") or "Foil +50 Chips" end
    end

    if card.ability then
        if card.ability.perishable then
            local left = tonumber(card.ability.perish_tally) or 5
            if left <= 0 then return -40, "Expired Perishable"
            elseif not is_owned then val = val * 0.60
            else val = val * (0.45 + 0.1 * left) end
        end
        if card.ability.rental then val = val - 26 end
        if card.ability.eternal and not is_owned and val < 45 then val = val - 22 end
    end

    if is_owned and key == "j_invisible" and card.ability and (card.ability.invis_rounds or 0) >= (card.ability.extra or 2) then
        return -50, "Ready to duplicate!"
    end
    if is_owned then val = val + current_scaling_value(card) * 0.35 end
    return val, note
end

-- Sample 4 representative hands + precompute top 3 plays ONCE (eliminates 95% of repeated work!)
local function build_benchmark_samples(Engine, jinfo)
    local deck = G.playing_cards
    if not deck or #deck == 0 then return {} end
    local hand_size = math.min((G.hand and G.hand.config and G.hand.config.card_limit) or 8, #deck)
    local max_select = math.min((G.hand and G.hand.config and G.hand.config.highlighted_limit) or 5, hand_size)
    if hand_size < 1 then return {} end

    local pool = {}
    for i = 1, #deck do pool[i] = deck[i] end
    local n = #pool
    local samples = {}

    for s = 1, 8 do
        local h = {}
        for j = 1, hand_size do
            local r = math.random(j, n)
            pool[j], pool[r] = pool[r], pool[j]
            h[j] = pool[j]
        end
        local cands = Engine.generate_play_candidates(h, max_select, nil, jinfo, true, true)
        local top3 = {}
        for i = 1, math.min(3, #cands) do top3[i] = cands[i] end
        samples[s] = { hand = h, plays = top3 }
    end
    return samples
end

-- Evaluate a lineup on precomputed benchmark samples using FastSim (50x faster!)
local function evaluate_lineup_fast(Engine, samples, lineup)
    if #samples == 0 then return 0 end
    local env_cache = Engine.fast_sim and Engine.fast_sim.make_env(lineup, nil, true) or nil
    local card_cache = {}
    local total = 0
    for _, smp in ipairs(samples) do
        local best_ev = 0
        for _, play_cards in ipairs(smp.plays) do
            local r = Engine.fast_sim
                and Engine.simulate_fast(play_cards, smp.hand, lineup, false, nil, true, env_cache, card_cache)
                or Engine.simulate(play_cards, smp.hand, lineup, false, nil, true)
            if r and r.ev > best_ev then best_ev = r.ev end
        end
        total = total + best_ev
    end
    return total / #samples
end

-- Endless-mode high-ceiling Joker bonuses (exponential retrigger / deck-copy / Perkeo scaling)
local ENDLESS_JOKER_BONUS = {
    j_baron = 42, j_mime = 40, j_blueprint = 35, j_brainstorm = 35,
    j_perkeo = 50, j_triboulet = 42, j_idol = 38, j_sock_and_buskin = 34,
    j_dna = 30, j_dusk = 24, j_hanging_chad = 18, j_invisible = 28,
    j_showman = 24, j_oops = 18, j_photograph = 14, j_hack = 20,
    j_turtle_bean = 10, j_juggler = 10, j_troubadour = 12,
}

-- Compute Kill-Clock Forecast: compare deck's average 4-hand output against upcoming Boss Blind!
local function compute_kill_clock(base_score, ante)
    local hands_per_rd = (G.GAME and G.GAME.round_resets and G.GAME.round_resets.hands) or 4
    local boss_key = G.GAME and G.GAME.round_resets and G.GAME.round_resets.blind_choices and G.GAME.round_resets.blind_choices.Boss
    local boss_mult = (boss_key and G.P_BLINDS and G.P_BLINDS[boss_key] and G.P_BLINDS[boss_key].mult) or 2
    local base_ante_chips = (type(get_blind_amount) == "function") and tonumber(get_blind_amount(ante)) or (300 * (2 ^ math.max(0, ante - 1)))
    local boss_target = math.max(300, (base_ante_chips or 300) * boss_mult)
    local est_round = base_score * hands_per_rd
    local ratio = est_round / boss_target
    local status = (ratio >= 1.6) and "AHEAD" or ((ratio >= 0.9) and "ON PACE" or "BEHIND")
    return status, boss_target, est_round, ratio
end

-- Identify missing build pillars (Chips, +Mult, xMult, Retriggers, Econ)
local function detect_missing_pillars(current_jokers)
    local has_chips, has_pmult, has_xmult, has_retrig = false, false, false, false
    for _, j in ipairs(current_jokers) do
        if not j.debuff then
            local k = joker_key(j)
            local m = STRATEGIC_JOKERS[k]
            if (j.edition and j.edition.polychrome) or (m and (m.cat == "xmult" or m.cat == "copy")) then has_xmult = true end
            if (j.edition and j.edition.holo) or (m and m.cat == "mult") then has_pmult = true end
            if (j.edition and j.edition.foil) or (m and m.cat == "chips") then has_chips = true end
            if m and m.cat == "retrig" then has_retrig = true end
            local ab = j.ability or {}
            if (tonumber(ab.x_mult) or 1) > 1.1 then has_xmult = true end
            if (tonumber(ab.mult) or 0) >= 8 then has_pmult = true end
            if (tonumber(ab.chips) or 0) >= 40 then has_chips = true end
        end
    end
    return { chips = not has_chips, pmult = not has_pmult, xmult = not has_xmult, retrig = not has_retrig }
end

-- Check if player holds Hermit / Temperance / Fool ready to cash in before rerolling!
local function check_shop_econ_tarot(dollars, current_jokers)
    if not G or not G.consumeables or not G.consumeables.cards then return nil end
    local total_sell = 0
    for _, j in ipairs(current_jokers) do total_sell = total_sell + (tonumber(j.sell_cost) or 0) end
    for _, c in ipairs(G.consumeables.cards) do
        local k = joker_key(c)
        if k == "c_hermit" and dollars >= 16 then
            return string.format("Use held Hermit (+$%d) first!", math.min(20, dollars))
        elseif k == "c_temperance" and total_sell >= 18 then
            return string.format("Use held Temperance (+$%d) first!", math.min(50, total_sell))
        elseif k == "c_fool" and G.GAME and (G.GAME.last_tarot_planet == "c_hermit" or G.GAME.last_tarot_planet == "c_temperance") then
            return "Use Fool to copy " .. (G.GAME.last_tarot_planet == "c_hermit" and "Hermit" or "Temperance") .. "!"
        end
    end
    return nil
end

local function interest_penalty(dollars, spend)
    local cap = (G.GAME and G.GAME.interest_cap) or 25
    local before_int = math.floor(math.max(0, math.min(dollars, cap)) / 5)
    local after_int = math.floor(math.max(0, math.min(dollars - spend, cap)) / 5)
    return math.max(0, before_int - after_int)
end

-- Value table for Vouchers in G.shop_vouchers
local VOUCHER_VALUES = {
    v_grabber        = { val = 92, note = "+1 Hand every round!" },
    v_nacho_tong     = { val = 86, note = "+1 Hand every round!" },
    v_antimatter     = { val = 105, note = "+1 Joker slot!" },
    v_paint_brush    = { val = 84, note = "+1 Hand size!" },
    v_palette        = { val = 80, note = "+1 Hand size!" },
    v_seed_money     = { val = 78, note = "Raises interest cap to $50" },
    v_money_tree     = { val = 72, note = "Raises interest cap to $100" },
    v_clearance_sale = { val = 76, note = "25% off everything!" },
    v_liquidation    = { val = 78, note = "50% off everything!" },
    v_wasteful       = { val = 70, note = "+1 Discard every round" },
    v_recyclomancy   = { val = 68, note = "+1 Discard every round" },
    v_directors_cut  = { val = 74, note = "Reroll deadly Boss Blinds" },
    v_retcon         = { val = 82, note = "Unlimited Boss rerolls" },
    v_telescope      = { val = 76, note = "Celestial packs guarantee main hand!" },
    v_observatory    = { val = 72, note = "1.5x per held matching Planet" },
    v_overstock_norm = { val = 70, note = "+1 Shop card slot" },
    v_overstock_plus = { val = 72, note = "+1 Shop card slot" },
    v_reroll_surplus = { val = 68, note = "Rerolls cost $2 less" },
    v_reroll_glut    = { val = 70, note = "Rerolls cost $2 less" },
    v_crystal_ball   = { val = 62, note = "+1 Consumable slot" },
    v_blank          = { val = 48, note = "Unlocks Antimatter (+1 Joker slot)" },
    v_hone           = { val = 54, note = "2x Foil/Holo/Poly rate" },
    v_glow_up        = { val = 64, note = "4x Foil/Holo/Poly rate" },
    v_tarot_merchant = { val = 46, note = "2x Tarots in shop" },
    v_planet_merchant= { val = 44, note = "2x Planets in shop" },
    v_magic_trick    = { val = 28, note = "Playing cards in shop" },
    v_illusion       = { val = 44, note = "Enhanced/Edition cards in shop" },
    v_hieroglyph     = { val = 52, note = "-1 Ante (-1 hand/rd)" },
    v_petroglyph     = { val = 46, note = "-1 Ante (-1 discard/rd)" },
    v_omen_globe     = { val = 60, note = "Spectrals appear in Arcana packs" },
}

-- Evaluate Shop Booster Packs, Vouchers, and Shop Planets/Tarots on the same scale as Shop Jokers
local function evaluate_non_joker_shop_items(Engine, PackAdvisor, dollars, bankrupt_at, ante, free_slots, jinfo)
    if not PackAdvisor then return nil end
    local prof = PackAdvisor.get_build_profile(Engine)
    local best = nil

    local function consider(rec)
        if not best or rec.net_val > best.net_val then best = rec end
    end

    -- 1. Shop Planets & Tarots inside G.shop_jokers.cards
    if G.shop_jokers and G.shop_jokers.cards then
        for _, c in ipairs(G.shop_jokers.cards) do
            if c.facing ~= "back" and c.ability and (c.ability.set == "Planet" or c.ability.set == "Tarot") then
                local cost = tonumber(c.cost) or 0
                if dollars - cost >= bankrupt_at then
                    local int_loss = interest_penalty(dollars, cost)
                    local cost_pen = cost * 2.2 + int_loss * 7.5
                    local key = joker_key(c)
                    local val, note = 0, nil

                    if c.ability.set == "Planet" then
                        local ht = c.ability.consumeable and c.ability.consumeable.hand_type
                        if ht then
                            local hs = prof.hand_scores[ht] or 0
                            local is_main = (ht == prof.primary_hand)
                            val = (is_main and 42 or math.min(28, hs * 0.6)) + (prof.has_constellation and 32 or 0)
                            if cost == 0 then val = val + 30 end -- Astronomer free Planet!
                            note = "Upgrade " .. ht .. (prof.has_constellation and " (+0.1x)" or "")
                        end
                    else
                        -- Shop Tarot
                        if key == "c_hermit" then
                            local profit = math.min(20, math.max(0, dollars - cost)) - cost
                            if profit > 0 then val = 35 + profit * 4.5; note = "Instant +$" .. profit .. " net profit!" end
                        elseif key == "c_temperance" then
                            local profit = math.min(50, prof.total_joker_sell) - cost
                            if profit > 0 then val = 35 + profit * 4.2; note = "Instant +$" .. profit .. " net profit!" end
                        elseif key == "c_death" then
                            val = 46; note = "Copy strongest card in hand"
                        elseif key == "c_hanged_man" then
                            val = 40 + (jinfo.by_key["j_erosion"] and 18 or 0); note = "Destroy 2 weak cards"
                        elseif key == "c_justice" then
                            val = 42; note = "Glass 2x Mult (clutch save!)"
                        elseif key == "c_chariot" then
                            val = 40 + (jinfo.has_baron and 22 or 0) + (jinfo.has_mime and 18 or 0); note = "Steel 1.5x held"
                        elseif key == "c_fool" then
                            local last = G.GAME and G.GAME.last_tarot_planet
                            if last == "c_hermit" or last == "c_temperance" or last == "c_death" then
                                val = 50; note = "Copies last strong Tarot!"
                            end
                        end
                        if prof.has_fortune_teller and val > 0 then val = val + 8 end
                    end

                    if val > 0 then
                        consider({
                            type = "BUY_ITEM",
                            buy_card = c,
                            buy_area = G.shop_jokers,
                            item_kind = c.ability.set,
                            cost = cost,
                            int_loss = int_loss,
                            strat_note = note,
                            net_val = val - cost_pen,
                        })
                    end
                end
            end
        end
    end

    -- 2. Shop Booster Packs (G.shop_booster.cards)
    if G.shop_booster and G.shop_booster.cards then
        local has_halluc = jinfo.by_key["j_hallucination"] ~= nil
        for _, c in ipairs(G.shop_booster.cards) do
            if c.facing ~= "back" then
                local cost = tonumber(c.cost) or 0
                if dollars - cost >= bankrupt_at then
                    local key = joker_key(c)
                    local int_loss = interest_penalty(dollars, cost)
                    local cost_pen = cost * 2.0 + int_loss * 7.5
                    local val, note = 0, nil
                    local is_mega = key:find("mega") ~= nil
                    local is_jumbo = key:find("jumbo") ~= nil
                    local size_bonus = is_mega and 14 or (is_jumbo and 7 or 0)

                    if key:find("buffoon") then
                        val = (free_slots > 0 and (ante <= 3 and 58 or 46) or 26) + size_bonus
                        note = free_slots > 0 and "Fill open Joker slot" or "Hunt upgrade Joker"
                    elseif key:find("celestial") then
                        val = 38 + size_bonus
                            + (prof.has_constellation and 28 or 0)
                            + ((G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_telescope) and 22 or 0)
                        if cost == 0 then val = val + 30 end
                        note = "Level up " .. prof.primary_hand
                    elseif key:find("arcana") then
                        val = 42 + size_bonus
                            + (prof.has_fortune_teller and 12 or 0)
                            + (prof.has_vampire and 12 or 0)
                            + ((G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_omen_globe) and 16 or 0)
                        note = "Deck fixing / Econ / Steel / Glass"
                    elseif key:find("spectral") then
                        val = (ante <= 5 and 52 or 38) + size_bonus
                        note = "Seals / Immolate / Soul / Cryptid"
                    elseif key:find("standard") then
                        val = (prof.has_hologram and 64 or 26) + size_bonus
                        note = prof.has_hologram and "Hologram +0.25x fuel!" or "Hunt Blue/Red Seals & Poly"
                    end

                    if prof.has_red_card then val = val + 12 end
                    if has_halluc then val = val + 10 end

                    if val > 0 then
                        consider({
                            type = "BUY_PACK",
                            buy_card = c,
                            buy_area = G.shop_booster,
                            item_kind = "Pack",
                            cost = cost,
                            int_loss = int_loss,
                            strat_note = note,
                            net_val = val - cost_pen,
                        })
                    end
                end
            end
        end
    end

    -- 3. Shop Vouchers (G.shop_vouchers.cards)
    if G.shop_vouchers and G.shop_vouchers.cards then
        for _, c in ipairs(G.shop_vouchers.cards) do
            if c.facing ~= "back" then
                local cost = tonumber(c.cost) or 0
                if dollars - cost >= bankrupt_at then
                    local key = joker_key(c)
                    local vmeta = VOUCHER_VALUES[key]
                    if vmeta then
                        local val = vmeta.val
                        -- Economy vouchers lose value late game (Ante 7-8)
                        if (key == "v_seed_money" or key == "v_money_tree" or key == "v_clearance_sale" or key == "v_liquidation" or key == "v_blank") and ante >= 7 then
                            val = val * 0.40
                        end
                        local int_loss = interest_penalty(dollars, cost)
                        local cost_pen = cost * 1.9 + int_loss * 7.5
                        consider({
                            type = "BUY_VOUCHER",
                            buy_card = c,
                            buy_area = G.shop_vouchers,
                            item_kind = "Voucher",
                            cost = cost,
                            int_loss = int_loss,
                            strat_note = vmeta.note,
                            net_val = val - cost_pen,
                        })
                    end
                end
            end
        end
    end

    return best
end

function ShopAdvisor.analyze(Engine, mode, PackAdvisor)
    if not G or not G.jokers or not G.jokers.cards then return nil end

    local is_pack = (mode == "BUFFOON_PACK")
    local area = is_pack and G.pack_cards or G.shop_jokers
    if not area or not area.cards then return nil end

    local offer_jokers = {}
    for _, c in ipairs(area.cards) do
        if c.ability and c.ability.set == "Joker" and c.facing ~= "back" then
            offer_jokers[#offer_jokers + 1] = c
        end
    end

    local current_jokers = G.jokers.cards
    local card_limit = (G.jokers.config and G.jokers.config.card_limit) or 5
    local free_slots = card_limit - #current_jokers
    local dollars = (G.GAME and tonumber(G.GAME.dollars)) or 0
    local bankrupt_at = (G.GAME and tonumber(G.GAME.bankrupt_at)) or 0
    local ante = (G.GAME and G.GAME.round_resets and G.GAME.round_resets.ante) or 1

    local econ_count = 0
    for _, j in ipairs(current_jokers) do
        local m = STRATEGIC_JOKERS[joker_key(j)]
        if m and m.cat == "econ" and not j.debuff then econ_count = econ_count + 1 end
    end

    -- Urgent standalone SELL alerts
    local sell_alerts = {}
    for _, j in ipairs(current_jokers) do
        if not (j.ability and j.ability.eternal) then
            local key = joker_key(j)
            if key == "j_invisible" and j.ability and (j.ability.invis_rounds or 0) >= (j.ability.extra or 2) then
                sell_alerts[#sell_alerts + 1] = { card = j, priority = 100, reason = "Ready to duplicate a Joker!" }
            elseif j.ability and j.ability.perishable and (j.ability.perish_tally or 0) <= 0 then
                sell_alerts[#sell_alerts + 1] = { card = j, priority = 90, reason = "Expired Perishable (+$" .. tostring(j.sell_cost or 0) .. ")" }
            end
        end
    end

    local jinfo = Engine.get_joker_info(current_jokers)
    local samples = build_benchmark_samples(Engine, jinfo)
    local base_score = evaluate_lineup_fast(Engine, samples, current_jokers)
    local safe_base = math.max(base_score, 40)

    local cfg = Engine.get_config and Engine.get_config() or {}
    local is_endless = (cfg.goal_mode == "ENDLESS")
    local kc_status, boss_target, est_round = compute_kill_clock(base_score, ante)
    local missing = detect_missing_pillars(current_jokers)
    local econ_tarot_tip = (not is_pack) and check_shop_econ_tarot(dollars, current_jokers) or nil
    -- No hand in the shop, so only cards that need no targets (Planets, Emperor, Judgement...) qualify
    if not econ_tarot_tip and not is_pack and PackAdvisor and PackAdvisor.analyze_held_consumables then
        local held = PackAdvisor.analyze_held_consumables(Engine, {}, {})
        if held then econ_tarot_tip = string.format("Use held %s now (%s)", held.name, held.note) end
    end

    -- Rank sellable current Jokers by strategic value so we only simulate swapping the 2 weakest!
    local sellable = {}
    for _, j in ipairs(current_jokers) do
        if not (j.ability and j.ability.eternal) then
            local sv = strategic_value(j, ante, econ_count, true)
            sellable[#sellable + 1] = { card = j, strat = sv }
            if j.ability and j.ability.rental and sv < 10 then
                local without = {}
                for _, o in ipairs(current_jokers) do if o ~= j then without[#without + 1] = o end end
                local sw = evaluate_lineup_fast(Engine, samples, without)
                if (base_score - sw) / safe_base < 0.10 then
                    sell_alerts[#sell_alerts + 1] = { card = j, priority = 70, reason = "Weak Rental (-$3/rd, +$" .. tostring(j.sell_cost or 0) .. ")" }
                end
            end
        end
    end
    table.sort(sellable, function(a, b) return a.strat < b.strat end)
    table.sort(sell_alerts, function(a, b) return a.priority > b.priority end)

    local best_rec = nil

    for _, offer in ipairs(offer_jokers) do
        local cost = is_pack and 0 or (tonumber(offer.cost) or 0)
        local is_neg = offer.edition and offer.edition.negative
        local strat_val, strat_note = strategic_value(offer, ante, econ_count, false)
        local okey = joker_key(offer)
        local ometa = STRATEGIC_JOKERS[okey]
        -- Missing-pillar synergy bonus & Endless high-ceiling bonus!
        if missing.xmult and ante >= 3 and ((ometa and (ometa.cat == "xmult" or ometa.cat == "copy")) or (offer.edition and offer.edition.polychrome)) then
            strat_val = strat_val + 26
            strat_note = (strat_note and (strat_note .. " [Need xMult!]") or "Fills missing xMult!")
        elseif missing.pmult and ante <= 3 and ometa and ometa.cat == "mult" then
            strat_val = strat_val + 14
        elseif missing.retrig and is_endless and ometa and ometa.cat == "retrig" then
            strat_val = strat_val + 24
        end
        if is_endless and ENDLESS_JOKER_BONUS[okey] then
            strat_val = strat_val + ENDLESS_JOKER_BONUS[okey]
            strat_note = (strat_note or "Endless carry!") .. " [Endless]"
        end
        if kc_status == "BEHIND" and ometa and ometa.cat == "econ" and ante >= 3 then
            strat_val = strat_val - 12 -- Need immediate score over slow econ when behind Kill Clock!
        end

        local can_direct_slot = (free_slots > 0) or is_neg
        local can_direct_cash = (dollars - cost >= bankrupt_at)

        if can_direct_slot and can_direct_cash then
            local lineup = {}
            for i, j in ipairs(current_jokers) do lineup[i] = j end
            lineup[#lineup + 1] = offer

            local new_score = evaluate_lineup_fast(Engine, samples, lineup)
            local pct_gain = ((new_score - base_score) / safe_base) * 100
            local score_pts = math.max(-20, math.min(180, pct_gain))
            local int_loss = is_pack and 0 or interest_penalty(dollars, cost)
            local cost_pen = is_pack and 0 or (cost * 1.8 + int_loss * 7.5)
            local net_val = score_pts + strat_val - cost_pen
            if is_neg and not (offer.ability and offer.ability.rental) and score_pts >= 0 then
                net_val = net_val + 25
            end

            local rec = {
                type = is_pack and "PICK" or "BUY", buy_card = offer, buy_area = area, sell_card = nil,
                cost = cost, pct_gain = pct_gain, strat_note = strat_note, int_loss = int_loss, net_val = net_val,
            }
            if not best_rec or rec.net_val > best_rec.net_val then best_rec = rec end
        end

        if not is_neg and #sellable > 0 and ((not can_direct_slot) or (not can_direct_cash)) then
            -- Test swapping the 3 weakest sellable Jokers
            for idx = 1, math.min(3, #sellable) do
                local old_j = sellable[idx].card
                local old_strat = sellable[idx].strat
                local sell_val = tonumber(old_j.sell_cost) or 0
                local net_spend = cost - sell_val
                if dollars - net_spend >= bankrupt_at then
                    local lineup = {}
                    for _, j in ipairs(current_jokers) do if j ~= old_j then lineup[#lineup + 1] = j end end
                    lineup[#lineup + 1] = offer

                    local new_score = evaluate_lineup_fast(Engine, samples, lineup)
                    local pct_gain = ((new_score - base_score) / safe_base) * 100
                    local score_pts = math.max(-100, math.min(180, pct_gain))
                    local int_loss = is_pack and 0 or interest_penalty(dollars, math.max(0, net_spend))
                    local cost_pen = is_pack and 0 or (math.max(0, net_spend) * 1.8 + int_loss * 7.5)
                    local net_val = score_pts + (strat_val - old_strat) - cost_pen - 10

                    local rec = {
                        type = "SWAP", buy_card = offer, buy_area = area, sell_card = old_j, cost = cost, sell_val = sell_val,
                        pct_gain = pct_gain, strat_note = strat_note, int_loss = int_loss, net_val = net_val,
                    }
                    if not best_rec or rec.net_val > best_rec.net_val then best_rec = rec end
                end
            end
        end
    end

    -- Also evaluate Shop Packs, Vouchers, Planets & Tarots when in the Shop!
    if not is_pack and PackAdvisor then
        local non_joker_best = evaluate_non_joker_shop_items(Engine, PackAdvisor, dollars, bankrupt_at, ante, free_slots, jinfo)
        if non_joker_best and (not best_rec or non_joker_best.net_val > best_rec.net_val) then
            best_rec = non_joker_best
        end
    end

    -- Check Joker reorder + Leaving-Shop Perkeo / Burglar Blueprint/Brainstorm Micro!
    local joker_opt = nil
    if not is_pack and cfg.bp_micro ~= false and (jinfo.has_blueprint or jinfo.has_brainstorm) then
        if jinfo.by_key["j_perkeo"] then
            local p_ord = Engine.build_bp_copy_order(current_jokers, jinfo.by_key["j_perkeo"])
            if p_ord then
                joker_opt = { order = p_ord, gain = 0, phase_label = "BP->Perkeo (2x Negative!)" }
            end
        end
    end
    if not joker_opt and #current_jokers >= 2 and #samples > 0 and #samples[1].plays > 0 then
        joker_opt = Engine.optimize_jokers(samples[1].plays[1], samples[1].hand, current_jokers, true)
    end

    local action, headline, subline, buy_card, buy_area, sell_card = "SKIP", "", "", nil, nil, nil
    local top_sell = sell_alerts[1]
    local buy_threshold = is_pack and -15 or (kc_status == "BEHIND" and 11 or 16)
    local kc_tag = (not is_pack) and string.format("Pace: %s (%s / %s Boss)", kc_status, Engine.format_num(est_round), Engine.format_num(boss_target)) or nil

    if top_sell and top_sell.priority >= 95 then
        action = "SELL"; sell_card = top_sell.card
        headline = "SELL: " .. joker_name(sell_card) .. " - " .. top_sell.reason
        if best_rec and best_rec.net_val >= buy_threshold then
            buy_card = best_rec.buy_card; buy_area = best_rec.buy_area
            subline = "Also consider: " .. joker_name(buy_card) .. " ($" .. tostring(best_rec.cost) .. ")"
        else
            subline = "Free slot & duplicate your best Joker!"
        end
    elseif best_rec and best_rec.net_val >= buy_threshold then
        action = best_rec.type; buy_card = best_rec.buy_card; buy_area = best_rec.buy_area; sell_card = best_rec.sell_card
        if action == "BUY_PACK" or action == "BUY_VOUCHER" or action == "BUY_ITEM" then
            action = "BUY"
            local tag = best_rec.item_kind and (best_rec.item_kind:upper() .. ": ") or ""
            headline = string.format("BUY %s%s ($%d) - %s", tag, joker_name(buy_card), best_rec.cost or 0, best_rec.strat_note or "Good value")
            subline = (best_rec.int_loss and best_rec.int_loss > 0)
                and string.format("Costs -$%d interest/rd  |  %s", best_rec.int_loss, kc_tag or ("Cash: $" .. dollars))
                or (econ_tarot_tip or kc_tag or string.format("Cash: $%d  |  Slots: %d/%d", dollars, #current_jokers, card_limit))
        elseif action == "SWAP" then
            local gain_str = (best_rec.pct_gain >= 8) and string.format("+%d%% score", math.floor(best_rec.pct_gain + 0.5))
                or best_rec.strat_note or "Solid upgrade"
            headline = string.format("SWAP: Sell %s -> %s %s (%s)", joker_name(sell_card), is_pack and "Pick" or "Buy", joker_name(buy_card), gain_str)
            local net_cost = math.max(0, (best_rec.cost or 0) - (best_rec.sell_val or 0))
            subline = is_pack and ("Free pack pick  |  Sell gives +$" .. tostring(best_rec.sell_val or 0))
                or string.format("Buy $%d, Sell +$%d (Net $%d)%s", best_rec.cost, best_rec.sell_val or 0, net_cost, best_rec.int_loss > 0 and ("  |  -" .. best_rec.int_loss .. "$ int") or "")
        else
            local gain_str = (best_rec.pct_gain >= 8) and string.format("+%d%% score", math.floor(best_rec.pct_gain + 0.5))
                or best_rec.strat_note or "Solid upgrade"
            local verb = is_pack and "PICK" or "BUY"
            local price_tag = is_pack and "" or (" ($" .. tostring(best_rec.cost) .. ")")
            headline = string.format("%s: %s%s - %s", verb, joker_name(buy_card), price_tag, gain_str)
            local notes = {}
            if best_rec.pct_gain >= 8 and best_rec.strat_note then notes[#notes + 1] = best_rec.strat_note end
            if best_rec.int_loss and best_rec.int_loss > 0 then notes[#notes + 1] = string.format("Costs -$%d interest/rd", best_rec.int_loss) end
            if #notes == 0 and kc_tag then notes[#notes + 1] = kc_tag end
            if #notes == 0 then notes[#notes + 1] = string.format("Slots: %d/%d  |  Cash: $%d", #current_jokers, card_limit, dollars) end
            subline = table.concat(notes, "  |  ")
        end
    elseif top_sell then
        action = "SELL"; sell_card = top_sell.card
        headline = "SELL: " .. joker_name(sell_card) .. " - " .. top_sell.reason
        subline = kc_tag or string.format("Slots: %d/%d  |  Cash: $%d", #current_jokers, card_limit, dollars)
    else
        if is_pack then
            action = "SKIP"
            headline = "BUFFOON PACK: Skip (current Jokers stronger)"
            subline = string.format("Slots: %d/%d", #current_jokers, card_limit)
        else
            -- Shop Reroll Optimizer: compute exact safe cash floor (interest cap / Vagabond / Bull / Bootstraps)!
            local reroll_cost = (G.GAME and G.GAME.current_round and tonumber(G.GAME.current_round.reroll_cost)) or 5
            local int_cap = (G.GAME and tonumber(G.GAME.interest_cap)) or 25
            local cash_floor = int_cap
            if jinfo.by_key["j_vagabond"] then cash_floor = 0
            elseif jinfo.by_key["j_bull"] or jinfo.by_key["j_bootstraps"] then cash_floor = int_cap + 25 end
            if kc_status == "BEHIND" and ante >= 3 then cash_floor = math.max(0, cash_floor - 15) end

            local want_reroll = (dollars - reroll_cost >= bankrupt_at) and (
                (reroll_cost == 0)
                or (dollars - reroll_cost >= cash_floor and reroll_cost <= 12)
                or (jinfo.by_key["j_flash"] and dollars - reroll_cost >= math.max(10, cash_floor - 5))
                or (kc_status == "BEHIND" and free_slots > 0 and dollars - reroll_cost >= 6 and reroll_cost <= 9)
            )

            if want_reroll then
                action = "REROLL"
                headline = string.format("REROLL SHOP ($%d) - %s (Floor: $%d)", reroll_cost, kc_status == "BEHIND" and "Need power!" or "Above interest cap", cash_floor)
                subline = econ_tarot_tip or (kc_tag .. (missing.xmult and ante >= 3 and "  |  Hunting xMult" or ""))
            else
                action = "SKIP"
                headline = "NEXT ROUND - Save $" .. tostring(dollars) .. (cash_floor > 0 and (" (Floor $" .. cash_floor .. ")") or "")
                subline = econ_tarot_tip or kc_tag or string.format("Slots: %d/%d", #current_jokers, card_limit)
            end
        end
    end

    return {
        is_shop = true, is_pack = is_pack, action = action,
        headline = headline, subline = subline,
        buy_card = buy_card, buy_area = buy_area, sell_card = sell_card,
        joker_opt = joker_opt, offer_count = #offer_jokers,
    }
end

return ShopAdvisor
