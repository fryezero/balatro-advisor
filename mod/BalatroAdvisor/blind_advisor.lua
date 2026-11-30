-- Balatro Advisor v2.6 - Blind Select & Skip Tag Advisor
-- Evaluates whether to SKIP for the offered Tag vs PLAY the Small/Big Blind,
-- and analyzes upcoming Boss Blind threats + Director's Cut / Retcon rerolls!
-- Pure analytical (<1ms, zero stutter).

local BlindAdvisor = {}

local SCALING_JOKERS = {
    j_green_joker = true, j_ride_the_bus = true, j_square = true, j_runner = true,
    j_wee = true, j_trousers = true, j_ceremonial = true, j_red_card = true,
    j_hologram = true, j_constellation = true, j_fortune_teller = true, j_vampire = true,
    j_obelisk = true, j_campfire = true, j_madness = true, j_egg = true, j_gift = true,
    j_rocket = true, j_burnt = true, j_space = true, j_dna = true, j_sixth_sense = true,
    j_trading = true, j_vagabond = true, j_perkeo = true, j_castle = true, j_yorick = true,
    j_caino = true, j_hit_the_road = true, j_flash = true, j_lucky_cat = true,
}

local ECON_JOKERS = {
    j_golden = 4, j_cloud_9 = 4, j_rocket = 5, j_to_the_moon = 5,
    j_mail = 5, j_business = 3, j_reserved_parking = 4, j_delayed_grat = 4,
    j_egg = 3, j_gift = 3, j_todo_list = 4, j_satellite = 3, j_rough_gem = 4,
    j_faceless = 4, j_ticket = 4, j_midas_mask = 3,
}

local BOSS_TIPS = {
    bl_psychic     = "Must play 5 cards every hand!",
    bl_serpent     = "Tip: Discard 1 card -> draw 3 (+2 hand size!)",
    bl_ox          = "Avoid your most-played hand or lose all $!",
    bl_tooth       = "Costs $1 per card played - play minimal cards",
    bl_arm         = "Downgrades played hand -1 Lv (use Lv.1 if possible)",
    bl_mouth       = "Only 1 hand type allowed - lock a repeatable hand!",
    bl_eye         = "No repeat hand types - diversify hands",
    bl_hook        = "Playing discards 2 random cards - use discards first!",
    bl_house       = "First hand face-down - discard 5 to flip cards up!",
    bl_mark        = "Face cards drawn face-down (guaranteed K/Q/J)",
    bl_fish        = "Cards drawn after play are face-down (discards flip up)",
    bl_water       = "0 discards - use low hands as Dig Plays if needed",
    bl_needle      = "Only 1 hand - use all discards to build max score!",
    bl_wall        = "4x chips - save Tarots/Glass for burst",
    bl_final_vessel= "6x chips - maximize xMult & Glass/Steel!",
    bl_final_leaf  = "All cards debuffed until you sell 1 Joker!",
    bl_final_bell  = "1 card forced every play/discard",
    bl_final_heart = "Random Joker disabled each hand",
    bl_final_acorn = "Jokers flipped & shuffled - track xMult position!",
    bl_flint       = "Base Chips & Mult halved - rely on Jokers/enhancements",
    bl_pillar      = "Cards played earlier this Ante are debuffed!",
}

local function count_double_tags()
    local n = 0
    if G and G.GAME and G.GAME.tags then
        for _, t in ipairs(G.GAME.tags) do
            if t and (t.key == "tag_double" or t.name == "Double Tag") then
                n = n + 1
            end
        end
    end
    return n
end

-- Assess how dangerous a Boss Blind is to the player's current build
function BlindAdvisor.assess_boss_threat(boss_key, prof)
    if not boss_key or not G or not G.P_BLINDS or not G.P_BLINDS[boss_key] then
        return "LOW", "Manageable boss"
    end
    local ji = prof.jinfo
    local dom_suit = prof.dom_suit
    local dom_suit_ratio = (prof.deck_size > 0) and ((prof.suit_counts[dom_suit] or 0) / prof.deck_size) or 0.25
    local is_flush_build = (prof.primary_hand == "Flush" or prof.primary_hand == "Flush House" or prof.primary_hand == "Flush Five" or dom_suit_ratio >= 0.36)

    -- Hard counters!
    if boss_key == "bl_plant" then
        local face_dep = ji.has_baron or ji.has_shoot_the_moon or ji.by_key["j_triboulet"]
            or ji.by_key["j_sock_and_buskin"] or ji.by_key["j_photograph"]
            or ji.by_key["j_scary_face"] or ji.by_key["j_smiley"] or ji.has_pareidolia
        if face_dep then return "DANGER", "The Plant debuffs ALL face cards!" end
    elseif (boss_key == "bl_head" and dom_suit == "Hearts" and (is_flush_build or ji.by_key["j_bloodstone"]))
        or (boss_key == "bl_goad" and dom_suit == "Spades" and (is_flush_build or ji.by_key["j_arrowhead"]))
        or (boss_key == "bl_club" and dom_suit == "Clubs" and (is_flush_build or ji.by_key["j_onyx_agate"]))
        or (boss_key == "bl_window" and dom_suit == "Diamonds" and (is_flush_build or ji.by_key["j_rough_gem"])) then
        return "DANGER", (G.P_BLINDS[boss_key].name or "Boss") .. " debuffs your main suit (" .. dom_suit .. ")!"
    elseif boss_key == "bl_final_leaf" then
        if prof.non_eternal_jokers <= 0 then
            return "DANGER", "Verdant Leaf: no sellable Joker!"
        end
        return "CAUTION", BOSS_TIPS.bl_final_leaf
    elseif boss_key == "bl_needle" then
        if #(G.jokers and G.jokers.cards or {}) <= 2 and prof.ante >= 3 then
            return "DANGER", "The Needle: only 1 hand to beat blind!"
        end
        return "CAUTION", BOSS_TIPS.bl_needle
    elseif boss_key == "bl_water" then
        if ji.has_yorick or ji.has_hit_the_road or ji.has_burnt or ji.has_mail then
            return "CAUTION", "The Water: 0 discards (disables discard Jokers)"
        end
        return "CAUTION", BOSS_TIPS.bl_water
    elseif boss_key == "bl_ox" and prof.dollars >= 20 then
        local mph = G.GAME and G.GAME.current_round and G.GAME.current_round.most_played_poker_hand or prof.primary_hand
        return "CAUTION", "The Ox: avoid " .. tostring(mph) .. " ($" .. tostring(prof.dollars) .. " at risk!)"
    elseif boss_key == "bl_pillar" then
        return "CAUTION", BOSS_TIPS.bl_pillar
    end

    return "LOW", BOSS_TIPS[boss_key] or (G.P_BLINDS[boss_key].name or "Boss Blind")
end

-- Value a specific Skip Tag in equivalent "shop+round points" (baseline cost of skipping is ~35-55 pts)
local function evaluate_tag(tag_key, blind_type, prof, boss_key, boss_threat, double_tags)
    local tag_def = G and G.P_TAGS and G.P_TAGS[tag_key]
    local name = (tag_def and tag_def.name) or tag_key or "Tag"
    local ante = prof.ante
    local dollars = prof.dollars
    local free_slots = prof.free_joker_slots
    local mult = 1 + math.min(2, double_tags) * 0.75 -- existing Double Tag boosts skip payoff!

    local val = 0
    local note = ""

    if tag_key == "tag_investment" then
        -- +$25 after defeating Boss Blind! Insane in Ante 1-2!
        val = (ante <= 2 and 78 or (ante <= 4 and 54 or 38)) * mult
        note = "+$25 after Boss!"
    elseif tag_key == "tag_negative" then
        -- Free Negative Joker (+1 Joker slot!)
        val = (ante >= 2 and 66 or 58) * mult
        if free_slots <= 0 then val = val + 12 end
        note = "Free Negative Joker (+1 slot!)"
    elseif tag_key == "tag_polychrome" then
        val = ((ante <= 3 and 58 or 36) + (free_slots > 0 and 10 or -15)) * mult
        note = "Free Polychrome (1.5x) Joker"
    elseif tag_key == "tag_rare" then
        val = ((ante <= 2 and 56 or 38) + (free_slots > 0 and 8 or -18)) * mult
        note = "Free Rare Joker in next shop"
    elseif tag_key == "tag_holo" then
        val = (ante == 1 and 56 or (ante == 2 and 40 or 18)) * mult
        note = "Free Holographic (+10M) Joker"
    elseif tag_key == "tag_foil" then
        val = (ante == 1 and 50 or (ante == 2 and 34 or 16)) * mult
        note = "Free Foil (+50C) Joker"
    elseif tag_key == "tag_uncommon" then
        val = (ante == 1 and blind_type == "Small" and 44 or 24) * mult
        note = "Free Uncommon Joker"
    elseif tag_key == "tag_coupon" then
        -- Next shop initial cards & packs are FREE!
        local broke_bonus = (dollars <= 10) and 16 or 0
        val = ((ante <= 2 and 52 or 34) + broke_bonus) * mult
        note = "Next shop cards & packs FREE!"
    elseif tag_key == "tag_charm" then
        -- Free Mega Arcana Pack (pick 2 of 5, chance of Soul!)
        val = (ante == 1 and blind_type == "Small" and 54 or 38) * mult
        if prof.has_fortune_teller then val = val + 10 end
        note = "Free Mega Arcana Pack (2 picks)"
    elseif tag_key == "tag_ethereal" then
        val = 46 * mult
        note = "Free Spectral Pack (Seals/Soul)"
    elseif tag_key == "tag_buffoon" then
        val = ((ante <= 2 and free_slots >= 2) and 52 or (free_slots >= 1 and 32 or 10)) * mult
        note = "Free Mega Buffoon Pack (2 Jokers)"
    elseif tag_key == "tag_meteor" then
        val = (32 + (prof.has_constellation and 20 or 0)) * mult
        note = "Free Mega Celestial Pack (2 Planets)"
    elseif tag_key == "tag_standard" then
        val = (prof.has_hologram and 64 or 16) * mult
        note = prof.has_hologram and "Mega Standard (+0.5x Hologram!)" or "Mega Standard (risk of deck bloat)"
    elseif tag_key == "tag_economy" then
        local gain = math.min(40, math.max(0, dollars))
        val = (gain * 2.1) * mult
        note = string.format("Instant +$%d (doubles cash!)", gain)
    elseif tag_key == "tag_handy" then
        local gain = (G.GAME and G.GAME.hands_played or 0) * 1
        val = (gain * 2.1) * mult
        note = string.format("Instant +$%d ($1/hand played)", gain)
    elseif tag_key == "tag_garbage" then
        local gain = (G.GAME and G.GAME.unused_discards or 0) * 1
        val = (gain * 2.1) * mult
        note = string.format("Instant +$%d ($1/unused discard)", gain)
    elseif tag_key == "tag_skip" then
        local skips = (G.GAME and G.GAME.skips or 0) + 1
        local gain = skips * 5
        val = (gain * 2.0) * mult
        note = string.format("Instant +$%d ($5 x %d skips)", gain, skips)
    elseif tag_key == "tag_orbital" then
        local orb_hand = G.GAME and G.GAME.orbital_choices and G.GAME.orbital_choices[ante] and G.GAME.orbital_choices[ante][blind_type]
        if orb_hand and orb_hand == prof.primary_hand then
            val = 66 * mult
            note = "+3 Levels to " .. orb_hand .. " (MAIN HAND!)"
        elseif orb_hand and (prof.hand_scores[orb_hand] or 0) >= 14 then
            val = 44 * mult
            note = "+3 Levels to " .. orb_hand
        else
            val = 14 * mult
            note = "+3 Levels to " .. tostring(orb_hand or "off-build hand")
        end
    elseif tag_key == "tag_voucher" then
        val = (dollars >= 14 and 46 or 20) * mult
        note = dollars >= 14 and "Extra Voucher in next shop" or "Extra Voucher (need $10 to buy)"
    elseif tag_key == "tag_boss" then
        local has_reroll = G.GAME and G.GAME.used_vouchers and (G.GAME.used_vouchers.v_retcon or (G.GAME.used_vouchers.v_directors_cut and not G.GAME.round_resets.boss_rerolled))
        local has_disable = prof.jinfo.by_key["j_chicot"] or prof.jinfo.by_key["j_luchador"]
        if boss_threat == "DANGER" and not has_reroll and not has_disable then
            val = 85
            note = "Rerolls deadly Boss Blind!"
        else
            val = 8
            note = "Rerolls Boss (current boss is fine)"
        end
    elseif tag_key == "tag_double" then
        -- Check if Small Blind -> peek Big Blind tag!
        local big_tag = (blind_type == "Small") and G.GAME and G.GAME.round_resets and G.GAME.round_resets.blind_tags and G.GAME.round_resets.blind_tags.Big
        if big_tag == "tag_investment" or big_tag == "tag_negative" or big_tag == "tag_economy" or big_tag == "tag_polychrome" or big_tag == "tag_charm" or big_tag == "tag_ethereal" then
            val = 54
            note = "Doubles Big Blind's " .. ((G.P_TAGS[big_tag] and G.P_TAGS[big_tag].name) or "Tag") .. "!"
        else
            val = 28
            note = "Duplicates your next Tag"
        end
    elseif tag_key == "tag_juggle" then
        val = (blind_type == "Big" and (boss_key == "bl_manacle" or boss_key == "bl_wall" or boss_key == "bl_final_vessel" or prof.jinfo.has_baron)) and 52 or 22
        note = "+3 hand size next round"
    elseif tag_key == "tag_d_six" then
        val = ((dollars >= 22 or prof.jinfo.by_key["j_flash"]) and 44 or 16) * mult
        note = "Rerolls start at $0 next shop"
    elseif tag_key == "tag_top_up" then
        val = (ante == 1 and free_slots >= 2 and dollars <= 6) and 40 or 14
        note = "2 random Common Jokers"
    else
        val = 25 * mult
        note = name
    end

    -- Throwback Joker: +0.25x Mult per skip!
    if prof.jinfo.by_key["j_throwback"] then
        val = val + 26
        note = note .. " (+0.25x Throwback!)"
    end

    return val, name, note
end

function BlindAdvisor.analyze(Engine, PackAdvisor)
    if not G or not G.GAME or not G.GAME.blind_on_deck or not G.GAME.round_resets then return nil end

    local blind_type = G.GAME.blind_on_deck -- "Small", "Big", or "Boss"
    local prof = PackAdvisor.get_build_profile(Engine)
    local ante = prof.ante
    local dollars = prof.dollars
    local bankrupt_at = (G.GAME and tonumber(G.GAME.bankrupt_at)) or 0
    local boss_key = G.GAME.round_resets.blind_choices and G.GAME.round_resets.blind_choices.Boss
    local boss_def = boss_key and G.P_BLINDS and G.P_BLINDS[boss_key]
    local boss_name = (boss_def and boss_def.name) or "Boss Blind"
    local boss_threat, boss_note = BlindAdvisor.assess_boss_threat(boss_key, prof)

    local has_chicot = prof.jinfo.by_key["j_chicot"] ~= nil
    local has_luchador = prof.jinfo.by_key["j_luchador"] ~= nil
    local can_reroll_boss = ((dollars - bankrupt_at) >= 10)
        and G.GAME.used_vouchers
        and (G.GAME.used_vouchers["v_retcon"]
            or (G.GAME.used_vouchers["v_directors_cut"] and not G.GAME.round_resets.boss_rerolled))

    -- Blind-Enter Blueprint/Brainstorm Micro: copy Burglar (+6 Hands!), Certificate, Marble, or Riff-Raff!
    local cfg = Engine.get_config and Engine.get_config() or {}
    local joker_opt = nil
    if cfg.bp_micro ~= false and (prof.jinfo.has_blueprint or prof.jinfo.has_brainstorm) then
        local current_jokers = (G.jokers and G.jokers.cards) or {}
        local enter_targets = {
            { key = "j_burglar", label = "BP->Burglar (+Hands!)" },
            { key = "j_certificate", label = "BP->Certificate (2x Seal!)" },
            { key = "j_marble", label = "BP->Marble (2x Stone!)" },
            { key = "j_riff_raff", label = "BP->Riff-Raff (4x Jokers!)" },
        }
        for _, et in ipairs(enter_targets) do
            local tj = prof.jinfo.by_key[et.key]
            if tj and not tj.debuff then
                if et.key ~= "j_riff_raff" or prof.free_joker_slots >= 2 then
                    local ord = Engine.build_bp_copy_order(current_jokers, tj)
                    if ord then
                        joker_opt = { order = ord, gain = 0, phase_label = et.label }
                        break
                    end
                end
            end
        end
    end

    -- Ceremonial Dagger destroys the Joker to its right when a blind is selected. Park it at the far
    -- right so it eats nothing (the in-hand sort moves it back for scoring afterwards).
    do
        local dagger = prof.jinfo.by_key["j_ceremonial"]
        local base = (joker_opt and joker_opt.order) or (G.jokers and G.jokers.cards) or {}
        if dagger and not dagger.debuff and #base >= 2 and base[#base] ~= dagger then
            local order = {}
            for _, j in ipairs(base) do
                if j ~= dagger then order[#order + 1] = j end
            end
            order[#order + 1] = dagger
            if #order == #base then
                joker_opt = { order = order, gain = 0, phase_label = "Dagger far right (protects Jokers)" }
            end
        end
    end

    -- BOSS BLIND ON DECK
    if blind_type == "Boss" then
        if boss_threat == "DANGER" and not has_chicot and not has_luchador and can_reroll_boss then
            return {
                is_blind_select = true,
                action = "REROLL_BOSS",
                headline = "REROLL BOSS ($10): " .. boss_name,
                subline = boss_note .. "  |  Use Reroll Boss button!",
                joker_opt = joker_opt,
            }
        end

        local extra = ""
        if has_chicot then
            extra = "  |  Chicot disables boss!"
        elseif has_luchador and boss_threat ~= "LOW" then
            extra = "  |  Sell Luchador in-round to disable!"
        end

        return {
            is_blind_select = true,
            action = (boss_threat == "DANGER" and not has_chicot) and "WARN_BOSS" or "PLAY_BLIND",
            headline = "PLAY BOSS: " .. boss_name,
            subline = boss_note .. extra,
            joker_opt = joker_opt,
        }
    end

    -- SMALL OR BIG BLIND ON DECK: Compare SKIP (Tag) vs PLAY (Shop + Econ + Scaling)
    local tag_key = G.GAME.round_resets.blind_tags and G.GAME.round_resets.blind_tags[blind_type]
    local double_tags = count_double_tags()
    local tag_val, tag_name, tag_note = evaluate_tag(tag_key, blind_type, prof, boss_key, boss_threat, double_tags)

    -- Compute opportunity cost of skipping this blind!
    local jokers = (G.jokers and G.jokers.cards) or {}
    local scaling_count = 0
    local econ_loss = 0
    for _, j in ipairs(jokers) do
        local k = j.config and j.config.center and j.config.center.key or ""
        if SCALING_JOKERS[k] then scaling_count = scaling_count + 1 end
        if ECON_JOKERS[k] then econ_loss = econ_loss + ECON_JOKERS[k] end
    end

    local interest_cap = (G.GAME and G.GAME.interest_cap) or 25
    local round_interest = math.floor(math.max(0, math.min(dollars, interest_cap)) / 5)
    local blind_reward = (blind_type == "Small") and 3 or 4
    -- On Red Stake+, Small Blind gives $0 base reward!
    if blind_type == "Small" and (G.GAME.modifiers and G.GAME.modifiers.no_blind_reward and G.GAME.modifiers.no_blind_reward.Small) then
        blind_reward = 0
    end

    -- Base cost of giving up 1 shop + 1 round of cash/interest/scaling
    local play_value = 34
        + (blind_reward + round_interest) * 1.4
        + econ_loss * 1.3
        + scaling_count * 7.5

    -- Ante 1 Small Blind is the cheapest blind to skip (you start with $4, 0 interest, 0 scaling Jokers!)
    if ante == 1 and blind_type == "Small" then
        play_value = play_value - 12
    end
    -- Skipping the Big Blind with no Jokers at all means facing the Boss without having seen a shop
    if blind_type == "Big" and #jokers == 0 then
        play_value = play_value + 30
    end
    -- If Big Blind and you have very few Jokers on Ante >= 2, skipping risks dying to the Boss!
    if blind_type == "Big" and ante >= 2 and #jokers <= 1 then
        play_value = play_value + 14
    end
    -- Don't skip if you have a perishable Joker? Actually skipping PRESERVES perishable rounds!
    local perishable_n = 0
    for _, j in ipairs(jokers) do
        if j.ability and j.ability.perishable and (j.ability.perish_tally or 0) > 0 then
            perishable_n = perishable_n + 1
        end
    end
    if perishable_n > 0 then
        play_value = play_value - perishable_n * 4
    end

    -- Endless mode values Negative / Voucher / Double / Ethereal / Charm higher!
    if cfg.goal_mode == "ENDLESS" and (tag_key == "tag_negative" or tag_key == "tag_voucher" or tag_key == "tag_double" or tag_key == "tag_ethereal") then
        tag_val = tag_val + 14
    end

    -- skip_bias: tuning knob, positive values make skipping rarer
    play_value = play_value + (tonumber(cfg.skip_bias) or 0)
    local want_skip = (tag_val >= play_value + 4)
    local boss_warn = (boss_threat == "DANGER") and ("  |  Boss ALERT: " .. boss_name .. "!") or ("  |  Boss: " .. boss_name)

    if want_skip then
        local dbl_str = (double_tags > 0) and " (x" .. tostring(double_tags + 1) .. " w/ Double Tag!)" or ""
        return {
            is_blind_select = true,
            action = "SKIP_TAG",
            headline = string.format("SKIP %s -> %s%s", blind_type:upper(), tag_name, dbl_str),
            subline = tag_note .. boss_warn,
            joker_opt = joker_opt,
        }
    else
        local reason = (scaling_count >= 2) and "Keep scaling Jokers & shop"
            or (round_interest >= 4 and "Collect interest + shop")
            or "Shop & econ beat " .. tag_name
        return {
            is_blind_select = true,
            action = "PLAY_BLIND",
            headline = string.format("PLAY %s BLIND - %s", blind_type:upper(), reason),
            subline = string.format("Tag: %s (%s)%s", tag_name, tag_note, boss_warn),
            joker_opt = joker_opt,
        }
    end
end

return BlindAdvisor
