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

local BOSS_ROUND_FACTOR = {
    bl_eye = 0.65,
    bl_mouth = 0.70,
    bl_flint = 0.55,
    bl_plant = 0.85, bl_club = 0.80, bl_goad = 0.80, bl_window = 0.80, bl_head = 0.80,
    bl_pillar = 0.85,
    bl_manacle = 0.90,
    bl_psychic = 0.95,
    bl_arm = 0.90,
    bl_hook = 0.92, bl_fish = 0.92, bl_house = 0.90, bl_wheel = 0.90, bl_mark = 0.90,
    bl_final_bell = 0.85, bl_final_heart = 0.80, bl_final_leaf = 0.60, bl_final_acorn = 0.90,
}

local function deterministic_seed(ante, boss_key)
    local s = tostring(G and G.GAME and G.GAME.pseudorandom and G.GAME.pseudorandom.seed or "BAL") .. ":" .. tostring(ante) .. ":" .. tostring(boss_key or "")
    local h = 2166136261
    for i = 1, #s do
        h = ((h * 16777619) + s:byte(i)) % 2147483646
    end
    return math.max(1, h)
end

-- Jokers whose worth is not in the score of the hand they are played with: money, slots, hands,
-- rule changes, copies, future growth. Ceremonial Dagger never eats these unless they are dead.
local DAGGER_KEEP = {
    j_blueprint = true, j_brainstorm = true, j_chicot = true, j_mr_bones = true, j_luchador = true,
    j_showman = true, j_four_fingers = true, j_shortcut = true, j_smeared = true, j_pareidolia = true,
    j_splash = true, j_ring_master = true, j_astronomer = true, j_cartomancer = true, j_hallucination = true,
    j_vagabond = true, j_superposition = true, j_seance = true, j_sixth_sense = true, j_dna = true,
    j_certificate = true, j_marble = true, j_riff_raff = true, j_perkeo = true, j_midas_mask = true,
    j_vampire = true, j_burglar = true, j_juggler = true, j_drunkard = true, j_troubadour = true,
    j_merry_andy = true, j_turtle_bean = true, j_oops = true, j_credit_card = true, j_chaos = true,
    j_diet_cola = true, j_invisible = true, j_matador = true, j_gift = true, j_swashbuckler = true,
    j_space = true, j_burnt = true, j_hit_the_road = true, j_cavendish = true, j_gros_michel = true,
    j_trading = true, j_8_ball = true, j_hiker = true, j_to_do_list = true, j_todo_list = true,
}

-- Mean best-play score of a lineup over sampled hands from the deck (same hands for every lineup)
local function lineup_strength(Engine, lineup, ante, boss_key)
    if not Engine.build_outlook or not G.playing_cards or #G.playing_cards < 5 then return nil end
    local linfo = Engine.get_joker_info(lineup)
    local ob = Engine.build_outlook(lineup, linfo, 1e12, 4, 0, {
        deck = G.playing_cards, neutral_blind = true, seed = deterministic_seed(ante, "dagger" .. tostring(boss_key)),
        samples = 12, cands = 0,
    })
    if not ob then return nil end
    local sum = 0
    for i = 1, ob.n do sum = sum + math.log(math.max(1, ob.base[i])) end
    return sum / ob.n
end

-- The Joker Ceremonial Dagger should eat this blind, or nil. Returns { card, name, gain }.
function BlindAdvisor.pick_dagger_food(Engine, dagger, others, prof, ante, boss_key)
    local function joker_key(j) return j.config and j.config.center and j.config.center.key end
    local dagger_mult = tonumber(dagger.ability and dagger.ability.mult) or 0
    local function fed(j)
        local gain = 2 * (tonumber(j.sell_cost) or 0)
        local ab = setmetatable({ mult = dagger_mult + gain }, { __index = dagger.ability })
        return setmetatable({ ability = ab }, { __index = dagger }), gain
    end
    local function name_of(j)
        return tostring((j.ability and j.ability.name) or (j.config and j.config.center and j.config.center.name) or "Joker")
    end

    local cands = {}
    for _, j in ipairs(others) do
        local ab = j.ability or {}
        local key = joker_key(j)
        local eternal = ab.eternal
        local expired = ab.perishable and (tonumber(ab.perish_tally) or 1) <= 0
        if not eternal and (tonumber(j.sell_cost) or 0) >= 1 then
            if expired or (j.debuff and ab.perishable) then
                cands[#cands + 1] = { card = j, free = true }
            elseif key == "j_egg" then
                -- an Egg is grown to be cashed in; once it is worth a few dollars Dagger turns it into Mult
                if (tonumber(j.sell_cost) or 0) >= math.max(6, 2 * ante) or ante >= 7 then cands[#cands + 1] = { card = j, free = true } end
            elseif not DAGGER_KEEP[key] and not SCALING_JOKERS[key] and not ECON_JOKERS[key] then
                cands[#cands + 1] = { card = j, free = false }
            end
        end
    end
    if #cands == 0 then return nil end

    -- current strength: Dagger left of its food is irrelevant to scoring order, so compare lineups
    -- with Dagger in the same place
    local cur = lineup_strength(Engine, (function() local t = {}; for i, j in ipairs(others) do t[i] = j end; t[#t + 1] = dagger; return t end)(), ante, boss_key)
    if not cur then return nil end
    local best = nil
    for _, c in ipairs(cands) do
        local lineup = {}
        for _, j in ipairs(others) do
            if j ~= c.card then lineup[#lineup + 1] = j end
        end
        local fd, gain = fed(c.card)
        lineup[#lineup + 1] = fd
        local s = lineup_strength(Engine, lineup, ante, boss_key)
        -- a Joker that adds nothing to the score is free food; otherwise Dagger must score more with
        -- the extra Mult than the eaten Joker did (log scale: 0.02 = about 2% higher scores)
        if s and (s - cur) >= (c.free and -0.05 or 0.02) then
            local margin = s - cur
            if not best or margin > best.margin then
                best = { card = c.card, name = name_of(c.card), gain = gain, margin = margin }
            end
        end
    end
    return best
end

-- Simulate actual probability of clearing the upcoming Boss Blind using Engine.build_outlook
function BlindAdvisor.simulate_boss_clear(Engine, boss_key, ante, jokers, jinfo)
    if not Engine or not Engine.build_outlook or not Engine.outlook_p then return nil, nil, nil end
    if not G or not G.playing_cards or #G.playing_cards < 5 then return nil, nil, nil end

    local boss_def = boss_key and G.P_BLINDS and G.P_BLINDS[boss_key]
    local boss_mult = (boss_def and tonumber(boss_def.mult)) or 2
    local ante_scaling = (G.GAME and G.GAME.starting_params and tonumber(G.GAME.starting_params.ante_scaling)) or 1
    local base_ante_chips = (type(get_blind_amount) == "function") and tonumber(get_blind_amount(ante)) or (300 * (2 ^ math.max(0, ante - 1)))
    local boss_target = math.max(300, (base_ante_chips or 300) * boss_mult * ante_scaling)

    local hands = (G.GAME and G.GAME.round_resets and G.GAME.round_resets.hands) or 4
    local discards = (G.GAME and G.GAME.round_resets and G.GAME.round_resets.discards) or 3
    local eff_hands, boss_discards = hands, discards
    local factor = (boss_key and BOSS_ROUND_FACTOR[boss_key]) or 1
    local boss_debuff, boss_blind, hand_size_delta = nil, nil, 0

    if boss_key then
        local suit = ({ bl_club = "Clubs", bl_goad = "Spades", bl_head = "Hearts", bl_window = "Diamonds" })[boss_key]
        if suit then
            boss_debuff = function(c) return c.base and c.base.suit == suit and not (c.ability and c.ability.effect == "Stone Card") end
        elseif boss_key == "bl_plant" then
            local has_par = jinfo and jinfo.has_pareidolia
            boss_debuff = function(c)
                if c.ability and c.ability.effect == "Stone Card" then return false end
                return has_par or (c.base and (c.base.id == 11 or c.base.id == 12 or c.base.id == 13))
            end
        elseif boss_key == "bl_flint" or boss_key == "bl_arm" or boss_key == "bl_hook" or boss_key == "bl_needle" or boss_key == "bl_eye" then
            boss_blind = { name = (boss_def and boss_def.name) or "" }
        elseif boss_key == "bl_manacle" then
            hand_size_delta = -1
        end
        if (boss_debuff or boss_blind or hand_size_delta ~= 0) and boss_key ~= "bl_eye" then factor = 1 end
        if boss_key == "bl_needle" then eff_hands = 1 end
        if boss_key == "bl_water" then boss_discards = 0 end
    end

    local lineup = jokers or {}
    if #lineup >= 2 and Engine.optimize_jokers then
        -- Use a quick sample hand to ensure Jokers are in optimal order for the boss estimate
        local sample_h = {}
        local hsz = math.min((G.hand and G.hand.config and G.hand.config.card_limit) or 8, #G.playing_cards)
        for i = 1, hsz do
            sample_h[i] = setmetatable({ facing = "front" }, { __index = G.playing_cards[i] })
        end
        local bp = Engine.find_best_play and Engine.find_best_play(sample_h, lineup, true, jinfo, boss_target, eff_hands, boss_discards, true, true)
        if bp and bp.cards then
            local ok, opt = pcall(Engine.optimize_jokers, bp.cards, sample_h, lineup, true)
            if ok and opt and opt.order and #opt.order == #lineup then lineup = opt.order end
        end
    end

    local linfo = Engine.get_joker_info(lineup)
    local target_adj = boss_target / factor
    local ob = Engine.build_outlook(lineup, linfo, target_adj, hands, discards, {
        deck = G.playing_cards,
        neutral_blind = not boss_blind,
        blind = boss_blind,
        debuff = boss_debuff,
        hand_size_delta = hand_size_delta,
        seed = deterministic_seed(ante, boss_key),
        samples = 16,
        cands = 1,
    })
    if not ob then return nil, nil, boss_target end
    local p0, f0 = Engine.outlook_p(ob, target_adj, eff_hands, boss_discards)
    return p0, f0, boss_target
end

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

-- S-tier tags worth cashing stacked Double Tags (Anaglyph Deck!) on
local ANAGLYPH_CASHOUT_TAGS = {
    tag_negative = true, tag_polychrome = true, tag_investment = true, tag_economy = true, tag_voucher = true,
    tag_charm = true, tag_ethereal = true, tag_orbital = true, tag_handy = true, tag_garbage = true, tag_skip = true,
}

-- Value a specific Skip Tag in equivalent "shop+round points" (baseline cost of skipping is ~35-55 pts)
local function evaluate_tag(tag_key, blind_type, prof, boss_key, boss_threat, double_tags)
    local tag_def = G and G.P_TAGS and G.P_TAGS[tag_key]
    local name = (tag_def and tag_def.name) or tag_key or "Tag"
    local ante = prof.ante
    local dollars = prof.dollars
    local free_slots = prof.free_joker_slots
    local deck_name = (G and G.GAME and G.GAME.selected_back and G.GAME.selected_back.name) or ""
    local stake = (G and G.GAME and tonumber(G.GAME.stake)) or 1
    local is_anaglyph = (deck_name == "Anaglyph Deck")
    local is_painted = (deck_name == "Painted Deck")
    local is_endless_t = prof.is_endless == true
    -- Only multiply Double Tag payoff for S-tier stackable tags; on Anaglyph Endless with >=2 Double Tags,
    -- HOLD them for god-tier Negative/Voucher/Ethereal/Economy tags instead of wasting on Charm/Foil/Handy!
    local ANAGLYPH_ENDLESS_GOD_TAGS = {
        tag_negative = true, tag_voucher = true, tag_ethereal = true, tag_economy = true,
    }
    local good_stack = ANAGLYPH_CASHOUT_TAGS[tag_key] == true
    if is_anaglyph and is_endless_t and ante >= 6 and double_tags >= 2 then
        good_stack = ANAGLYPH_ENDLESS_GOD_TAGS[tag_key] == true
        if tag_key == "tag_economy" and dollars < 32 then good_stack = false end
    end
    local mult = good_stack and (1 + math.min(4, double_tags) * 0.80) or 1

    local val = 0
    local note = ""

    if tag_key == "tag_investment" then
        -- +$25 after defeating Boss Blind! Insane in Ante 1-2!
        val = (ante <= 2 and 78 or (ante <= 4 and 54 or 38)) * mult
        note = "+$25 after Boss!"
    elseif tag_key == "tag_negative" then
        -- Free Negative Joker (+1 Joker slot! Extra huge on Painted Deck & Anaglyph Endless!)
        val = (ante >= 2 and 66 or 58) * mult
        if free_slots <= 0 then val = val + 12 end
        if is_painted then val = val + 16 end
        if is_anaglyph and is_endless_t and double_tags >= 2 then val = val + 38 end
        note = "Free Negative Joker (+1 slot!)"
    elseif tag_key == "tag_polychrome" then
        val = ((ante <= 3 and 52 or 34) + (free_slots > 0 and 8 or -16)) * mult
        note = "Free Polychrome (1.5x) Joker"
    elseif tag_key == "tag_rare" then
        -- Random Rare in Ante 1-2 often doesn't score immediately (57% WR in benchmarks vs 70% avg)
        val = ((ante <= 2 and 38 or 34) + (free_slots > 0 and 6 or -18)) * mult
        note = "Free Rare Joker in next shop (high variance)"
    elseif tag_key == "tag_holo" then
        val = (ante == 1 and 56 or (ante == 2 and 40 or 18)) * mult
        note = "Free Holographic (+10M) Joker"
    elseif tag_key == "tag_foil" then
        val = (ante == 1 and ((deck_name == "Plasma Deck") and 66 or 50) or (ante == 2 and ((deck_name == "Plasma Deck") and 48 or 34) or 16)) * mult
        note = "Free Foil (+50C) Joker"
    elseif tag_key == "tag_uncommon" then
        val = (ante == 1 and blind_type == "Small" and 34 or 20) * mult
        note = "Free Uncommon Joker"
    elseif tag_key == "tag_coupon" then
        -- Next shop initial cards & packs are FREE!
        local broke_bonus = (dollars <= 8) and 14 or 0
        val = ((ante <= 2 and 44 or 30) + broke_bonus) * mult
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
        val = (32 + (prof.has_constellation and 20 or 0) + ((G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_telescope) and 14 or 0)) * mult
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
        val = (gain * 2.1) * (gain >= 12 and mult or 1)
        note = string.format("Instant +$%d ($1/hand played)", gain)
    elseif tag_key == "tag_garbage" then
        local gain = (G.GAME and G.GAME.unused_discards or 0) * 1
        val = (gain * 2.1) * (gain >= 12 and mult or 1)
        note = string.format("Instant +$%d ($1/unused discard)", gain)
    elseif tag_key == "tag_skip" then
        local skips = (G.GAME and G.GAME.skips or 0) + 1
        local gain = skips * 5
        val = (gain * 2.0) * (gain >= 15 and mult or 1)
        note = string.format("Instant +$%d ($5 x %d skips)", gain, skips)
    elseif tag_key == "tag_orbital" then
        local orb_hand = G.GAME and G.GAME.orbital_choices and G.GAME.orbital_choices[ante] and G.GAME.orbital_choices[ante][blind_type]
        if orb_hand and orb_hand == prof.primary_hand then
            val = 66 * mult
            note = "+3 Levels to " .. orb_hand .. " (MAIN HAND!)"
        elseif orb_hand and (prof.hand_scores[orb_hand] or 0) >= 14 then
            val = 44 * (double_tags >= 1 and 1 or mult)
            note = "+3 Levels to " .. orb_hand
        else
            val = 14
            note = "+3 Levels to " .. tostring(orb_hand or "off-build hand")
        end
    elseif tag_key == "tag_voucher" then
        val = (dollars >= 14 and 46 or 20) * mult
        note = dollars >= 14 and "Extra Voucher in next shop" or "Extra Voucher (need $10 to buy)"
    elseif tag_key == "tag_boss" then
        local has_reroll = G.GAME and G.GAME.used_vouchers and (G.GAME.used_vouchers.v_retcon or (G.GAME.used_vouchers.v_directors_cut and not G.GAME.round_resets.boss_rerolled))
        local has_disable = prof.jinfo.by_key["j_chicot"] or prof.jinfo.by_key["j_luchador"]
        local num_j = #(G.jokers and G.jokers.cards or {})
        -- Never skip Ante 1 or with 0 Jokers just to reroll a 600-chip Boss into another 600-chip Boss!
        if boss_threat == "DANGER" and ante >= 2 and num_j >= 1 and not has_reroll and not has_disable then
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
        val = ((dollars >= 22 or prof.jinfo.by_key["j_flash"]) and 44 or 16)
        note = "Rerolls start at $0 next shop"
    elseif tag_key == "tag_top_up" then
        val = (ante == 1 and free_slots >= 2 and dollars <= 6) and 40 or 14
        note = "2 random Common Jokers"
    else
        val = 25
        note = name
    end

    -- Anaglyph / Double Tag protection: don't burn stacked Double Tags on mediocre tags!
    if double_tags >= 1 and not good_stack and tag_key ~= "tag_double" and tag_key ~= "tag_boss" then
        val = val - (is_anaglyph and 22 or 16) * math.min(3, double_tags)
        note = note .. " (saves Double Tag!)"
    end

    -- Gold/Orange Stake: Joker-generating tags can roll Rental/Perishable, making them slightly riskier,
    -- but keep Ante 1 Small Blind skip viable since Small Blind pays $0!
    if stake >= 7 and (tag_key == "tag_rare" or tag_key == "tag_uncommon" or tag_key == "tag_polychrome" or tag_key == "tag_holo" or tag_key == "tag_foil") then
        val = val - 10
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
    local jokers_now = (G.jokers and G.jokers.cards) or {}
    local boss_clear_p, _, boss_target = BlindAdvisor.simulate_boss_clear(Engine, boss_key, ante, jokers_now, prof.jinfo)

    local has_chicot = prof.jinfo.by_key["j_chicot"] ~= nil
    local has_luchador = prof.jinfo.by_key["j_luchador"] ~= nil
    local can_reroll_boss = ((dollars - bankrupt_at) >= 10)
        and G.GAME.used_vouchers
        and (G.GAME.used_vouchers["v_retcon"]
            or (G.GAME.used_vouchers["v_directors_cut"] and not G.GAME.round_resets.boss_rerolled))

    -- Upgrade boss_threat from simulated clear probability so Director's Cut / Retcon rerolls
    -- actually fire against lethal Walls, Flints, Needles, Eyes, Manacles, etc.
    -- Only reroll when odds are genuinely risky (<55% for DC, <65% for Retcon) so we don't reroll a
    -- 70%-clear Boss into something worse (like The Wall or The Plant)!
    -- In Endless Mode (Ante 9+) with Retcon & Baron/Mime: NEVER reroll away from The Serpent
    -- (discard 1 -> draw 3 = 14+ Steel Kings in hand!), and reroll aggressively out of hard bosses!
    local cfg = Engine.get_config and Engine.get_config() or {}
    local is_endless = (Engine.is_endless_mode and Engine.is_endless_mode()) or (cfg.goal_mode == "ENDLESS")
    local has_retcon = G.GAME.used_vouchers and G.GAME.used_vouchers["v_retcon"]
    local serpent_exploit = is_endless and boss_key == "bl_serpent" and (prof.jinfo.has_baron or prof.jinfo.has_mime)
    -- In Endless with Retcon + $20+, actively reroll hard counter bosses (The Plant for face builds, The Psychic
    -- for Baron High Card!) while preserving The Serpent for Baron/Mime mega-hands!
    local endless_hard_counter = is_endless and has_retcon and dollars >= 20 and (
        (boss_key == "bl_plant" and (prof.jinfo.has_baron or prof.jinfo.by_key["j_triboulet"] or prof.jinfo.by_key["j_photograph"] or prof.jinfo.by_key["j_sock_and_buskin"] or prof.jinfo.has_pareidolia))
        or (boss_key == "bl_psychic" and (prof.jinfo.has_baron or prof.jinfo.has_mime) and prof.primary_hand == "High Card")
    )
    local reroll_p_thresh = (has_retcon and is_endless and ante >= 9 and dollars >= 30) and 0.80
        or (has_retcon and 0.65 or 0.55)
    if boss_clear_p ~= nil and not has_chicot then
        local pct = math.floor(boss_clear_p * 100 + 0.5)
        if serpent_exploit then
            boss_threat = "LOW"
            boss_note = string.format("THE SERPENT + Baron/Mime! Discard 1 -> draw 3 for mega hand! (~%d%% base)", pct)
        elseif endless_hard_counter or boss_clear_p < reroll_p_thresh then
            boss_threat = "DANGER"
            boss_note = string.format("~%d%% to clear %s (%s)", pct, boss_name, boss_note)
        elseif boss_threat == "LOW" then
            boss_note = string.format("~%d%% to clear | %s", pct, boss_note)
        end
    end

    -- Blind-Enter Blueprint/Brainstorm Micro: copy Burglar (+6 Hands!), Certificate, Marble, or Riff-Raff!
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

    -- Ceremonial Dagger destroys the Joker to its right when a blind is selected and gains twice that
    -- Joker's sell value as permanent Mult. Feed it a Joker that is worth less than that, otherwise
    -- park it at the far right so it eats nothing (the in-hand sort moves it back for scoring).
    do
        local dagger = prof.jinfo.by_key["j_ceremonial"]
        local base = (joker_opt and joker_opt.order) or (G.jokers and G.jokers.cards) or {}
        if dagger and not dagger.debuff and #base >= 2 then
            local others = {}
            for _, j in ipairs(base) do
                if j ~= dagger then others[#others + 1] = j end
            end
            local food = (cfg.dagger_feed ~= false) and BlindAdvisor.pick_dagger_food(Engine, dagger, others, prof, ante, boss_key) or nil
            local order = {}
            for _, j in ipairs(others) do
                if j ~= (food and food.card) then order[#order + 1] = j end
            end
            order[#order + 1] = dagger
            if food then order[#order + 1] = food.card end
            local changed = false
            for i, j in ipairs(order) do
                if base[i] ~= j then changed = true end
            end
            if #order == #base and (changed or food) then
                local label = food and string.format("Dagger eats %s (+%d Mult)", food.name, food.gain)
                    or "Dagger far right (protects Jokers)"
                joker_opt = { order = order, gain = 0, phase_label = label, dagger_food = food and food.card or nil }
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
                boss_clear_p = boss_clear_p,
                boss_target = boss_target,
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
            boss_clear_p = boss_clear_p,
            boss_target = boss_target,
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

    local no_interest = G.GAME and G.GAME.modifiers and G.GAME.modifiers.no_interest
    local interest_cap = (G.GAME and G.GAME.interest_cap) or 25
    local round_interest = no_interest and 0 or math.floor(math.max(0, math.min(dollars, interest_cap)) / 5)
    local blind_reward = (blind_type == "Small") and 3 or 4
    -- On Red Stake+, Small Blind gives $0 base reward!
    if blind_type == "Small" and (G.GAME.modifiers and G.GAME.modifiers.no_blind_reward and G.GAME.modifiers.no_blind_reward.Small) then
        blind_reward = 0
        -- Ante 1 Small Blind on Red Stake+ pays only $2-$3 from hands: elite Tags (Investment/Coupon/Holo/Foil/Poly/Buffoon) are huge!
        if ante == 1 and (tag_key == "tag_investment" or tag_key == "tag_coupon" or tag_key == "tag_holo"
            or tag_key == "tag_foil" or tag_key == "tag_polychrome" or tag_key == "tag_buffoon") then
            tag_val = tag_val + 8
        end
    end
    -- Green Deck pays $2/remaining hand + $1/remaining discard (~+$4 extra cash for playing a blind!)
    local green_bonus = 0
    if no_interest then
        local mph = (G.GAME.modifiers and tonumber(G.GAME.modifiers.money_per_hand)) or 1
        local mpd = (G.GAME.modifiers and tonumber(G.GAME.modifiers.money_per_discard)) or 0
        green_bonus = math.max(0, (mph - 1) * 2 + mpd * 2) * 1.4
    end

    -- Base cost of giving up 1 shop + 1 round of cash/interest/scaling
    local play_value = 34
        + (blind_reward + round_interest) * 1.4
        + green_bonus
        + econ_loss * 1.3
        + scaling_count * 7.5

    -- Black Deck (-1 hand): early shops & tempo are critical; avoid skipping in Antes 1-3 unless
    -- Investment, Boss, or Ante 1 Small Blind Holo/Foil (instant scoring solves Black Deck Ante 1-2!)
    local hands_per_rd = (G.GAME and G.GAME.round_resets and G.GAME.round_resets.hands) or 4
    local stake = (G.GAME and tonumber(G.GAME.stake)) or 1
    local black_ok_tag = (tag_key == "tag_investment" or tag_key == "tag_boss"
        or (ante == 1 and blind_type == "Small" and (tag_key == "tag_holo" or tag_key == "tag_foil")))
    if hands_per_rd <= 3 and ante <= 3 and not black_ok_tag then
        play_value = play_value + 12
    end
    -- Orange/Gold Stake (Ante 2+): Joker skip tags can roll Rental/Perishable/Eternal junk, and every
    -- skipped blind throws away +$5 interest + shop rerolls + scaling! Keep Ante 1 Small Blind skips open
    -- ($0 reward) and preserve high-upside Investment/Boss/Ethereal/Polychrome/Charm tags, while discouraging
    -- low-value Ante 2+ skips (Standard/Buffoon/Foil/Holo/Coupon/etc.).
    local gold_ok_tag = (tag_key == "tag_investment" or tag_key == "tag_boss" or tag_key == "tag_polychrome"
        or tag_key == "tag_ethereal" or tag_key == "tag_charm")
    if stake >= 7 and ante >= 2 and not gold_ok_tag then
        play_value = play_value + 14
    end

    -- Yellow Deck starts at $14 (already earning $2/rd interest!): Ante 1 Small Blind is worth playing
    -- unless offered Investment Tag or another huge tag
    if ante == 1 and blind_type == "Small" and dollars < 10 then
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
    -- Avoid skipping BOTH Small and Big Blind in the same Ante (zero shops!) unless guaranteed safe or elite Tag
    local bstates = G.GAME and G.GAME.round_resets and G.GAME.round_resets.blind_states
    if blind_type == "Big" and bstates and bstates.Small == "Skipped" then
        if #jokers == 0 then
            play_value = play_value + 80 -- NEVER enter Boss with 0 Jokers and 0 shops!
        elseif tag_key ~= "tag_investment" and tag_key ~= "tag_boss" and tag_key ~= "tag_negative"
            and (not boss_clear_p or boss_clear_p < 0.85) then
            play_value = play_value + 28
        end
    end
    -- Boss-survival skip gate: don't skip a shop when your current build is already behind the Boss,
    -- especially on Big Blind (no more shops before facing the Boss!).
    if boss_clear_p ~= nil and tag_key ~= "tag_boss" then
        local helps_boss_directly = (tag_key == "tag_juggle" and (boss_key == "bl_manacle" or boss_key == "bl_wall" or boss_key == "bl_final_vessel"))
        local immediate_pack_or_lv = (tag_key == "tag_charm" or tag_key == "tag_ethereal" or tag_key == "tag_meteor"
            or tag_key == "tag_buffoon" or tag_key == "tag_orbital")
        if not helps_boss_directly then
            if blind_type == "Big" and boss_clear_p < 0.65 and not immediate_pack_or_lv then
                -- Post-Boss tags (Economy/Handy/Garbage/Investment/Voucher/Negative/Rare/Coupon) give ZERO
                -- power against the lethal Boss immediately ahead — never skip Big Blind to die rich!
                play_value = play_value + 150
            elseif blind_type == "Big" and boss_clear_p < 0.78 then
                play_value = play_value + (0.78 - boss_clear_p) * 85
            elseif blind_type == "Small" and boss_clear_p < 0.65 then
                -- Ante 1 Small Blind still gets Big Blind + shop before Boss, so soften gate for Investment/Cash
                local weight = (ante == 1 and (tag_key == "tag_investment" or tag_key == "tag_holo" or tag_key == "tag_foil")) and 28 or 55
                play_value = play_value + (0.65 - boss_clear_p) * weight
            end
        end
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

    -- Endless mode values Negative / Voucher / Double / Ethereal higher — ONCE stabilized (Ante 6+ and safe
    -- for the Boss, or cashing stacked Double Tags on Negative Tag!), so we never throw Ante 1-5 survival!
    if is_endless and (tag_key == "tag_negative" or tag_key == "tag_voucher" or tag_key == "tag_double" or tag_key == "tag_ethereal") then
        local safe_endless_skip = (ante >= 6 and (not boss_clear_p or boss_clear_p >= 0.80))
            or (tag_key == "tag_negative" and double_tags >= 2 and (not boss_clear_p or boss_clear_p >= 0.72))
        if safe_endless_skip then
            tag_val = tag_val + ((tag_key == "tag_negative" or tag_key == "tag_voucher") and 16 or 12)
        end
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
            boss_clear_p = boss_clear_p,
            boss_target = boss_target,
        }
    else
        local reason = (scaling_count >= 2) and "Keep scaling Jokers & shop"
            or (round_interest >= 4 and "Collect interest + shop")
            or (boss_clear_p and boss_clear_p < 0.70 and "Need shop to beat Boss")
            or "Shop & econ beat " .. tag_name
        return {
            is_blind_select = true,
            action = "PLAY_BLIND",
            headline = string.format("PLAY %s BLIND - %s", blind_type:upper(), reason),
            subline = string.format("Tag: %s (%s)%s", tag_name, tag_note, boss_warn),
            joker_opt = joker_opt,
            boss_clear_p = boss_clear_p,
            boss_target = boss_target,
        }
    end
end

return BlindAdvisor
