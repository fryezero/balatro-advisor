-- Balatro Advisor v2.3 - Ultra-Fast Shop & Buffoon Pack Joker Advisor
-- Precomputes 4 sampled deck hands x top 3 candidate plays ONCE (~40-70 DV.SIM calls TOTAL, 60x faster!).

local ShopAdvisor = {}

local function joker_key_of(card)
    return (card and card.config and card.config.center and card.config.center.key) or ""
end

local STRATEGIC_JOKERS = {
    j_blueprint      = { cat = "copy",  base = 95, note = "Copies best Joker" },
    j_brainstorm     = { cat = "copy",  base = 92, note = "Copies leftmost Joker" },
    j_invisible      = { cat = "copy",  base = 75, note = "Duplicates a Joker in 2 rds" },
    j_perkeo         = { cat = "util",  base = 95, note = "Copies consumables (Legendary)" },
    j_triboulet      = { cat = "xmult", base = 90, note = "2x on K/Q (Legendary)" },
    j_yorick         = { cat = "xmult", base = 85, note = "Scales +1x per 23 discards" },
    j_caino          = { cat = "xmult", base = 75, note = "Scales +1x per destroyed face" },
    j_chicot         = { cat = "util",  base = 65, note = "Disables Boss Blinds" },

    j_hologram       = { cat = "xmult", base = 82, note = "Scales +0.25x per added card" },
    j_constellation  = { cat = "xmult", base = 85, note = "Scales +0.1x per Planet" },
    j_lucky_cat      = { cat = "xmult", base = 60, note = "Scales +0.25x per Lucky hit" },
    j_vampire        = { cat = "xmult", base = 62, note = "Scales +0.1x eating enhancements" },
    j_campfire       = { cat = "xmult", base = 58, note = "Scales +0.25x per card sold" },
    j_obelisk        = { cat = "xmult", base = 60, note = "Scales +0.2x off most-played" },
    j_glass          = { cat = "xmult", base = 55, note = "Scales +0.75x per broken Glass" },
    j_madness        = { cat = "xmult", base = 42, note = "+0.5x/blind (destroys Joker!)" },
    j_throwback      = { cat = "xmult", base = 40, note = "+0.25x per skipped blind" },
    j_steel_joker    = { cat = "xmult", base = 45, note = "+0.2x per Steel card in deck" },
    j_drivers_license= { cat = "xmult", base = 12, note = "3x at 16+ enhanced cards" },
    j_card_sharp     = { cat = "xmult", base = 65, note = "3x on repeated hand" },
    j_cavendish      = { cat = "xmult", base = 85, note = "3x Mult" },
    j_blackboard     = { cat = "xmult", base = 62, note = "3x if held are Spades/Clubs" },
    j_acrobat        = { cat = "xmult", base = 45, note = "3x on final hand" },
    j_baron          = { cat = "xmult", base = 62, note = "1.5x per held King (endless)" },
    j_idol           = { cat = "xmult", base = 40, note = "2x on matching card" },
    j_bloodstone     = { cat = "xmult", base = 52, note = "1.5x chance on Hearts" },
    j_ancient        = { cat = "xmult", base = 40, note = "1.5x on rotating suit" },
    j_photograph     = { cat = "xmult", base = 58, note = "2x first face (Chad combo!)" },
    j_hit_the_road   = { cat = "xmult", base = 45, note = "+0.5x per discarded Jack" },
    j_duo            = { cat = "xmult", base = 45, note = "2x if hand contains a Pair" },
    j_trio           = { cat = "xmult", base = 35, note = "3x if hand contains Three of a Kind" },
    j_family         = { cat = "xmult", base = 20, note = "4x if hand contains Four of a Kind" },
    j_order          = { cat = "xmult", base = 30, note = "3x if hand contains a Straight" },
    j_tribe          = { cat = "xmult", base = 40, note = "2x if hand contains a Flush" },
    j_stencil        = { cat = "xmult", base = 30, note = "1x per empty Joker slot" },
    j_loyalty_card   = { cat = "xmult", base = 35, note = "4x every 6th hand" },
    j_ramen          = { cat = "xmult", base = 40, note = "2x, loses 0.01x per discarded card" },
    j_flower_pot     = { cat = "xmult", base = 25, note = "3x with all four suits scoring" },
    j_seeing_double  = { cat = "xmult", base = 35, note = "2x with a Club and another suit scoring" },
    j_baseball       = { cat = "xmult", base = 50, note = "1.5x per Uncommon Joker" },

    j_hanging_chad   = { cat = "retrig", base = 76, note = "Retriggers 1st card 2x" },
    j_sock_and_buskin= { cat = "retrig", base = 35, note = "Retriggers face cards" },
    j_mime           = { cat = "retrig", base = 35, note = "Retriggers Steel/Gold/Blue Seal" },
    j_dusk           = { cat = "retrig", base = 46, note = "Retriggers all on final hand" },
    j_hack           = { cat = "retrig", base = 48, note = "Retriggers 2-5" },
    j_dna            = { cat = "util",  base = 45, note = "Duplicates 1st played card" },
    j_burnt          = { cat = "util",  base = 72, note = "Upgrades 1st discarded hand!" },
    j_space          = { cat = "util",  base = 48, note = "1-in-4 upgrades played hand" },
    j_oops           = { cat = "util",  base = 46, note = "Doubles all probabilities" },
    j_trading        = { cat = "econ",  base = 62, note = "Deck thinning + $3/rd" },
    j_sixth_sense    = { cat = "util",  base = 44, note = "Destroys 6 for Spectral" },
    j_vagabond       = { cat = "util",  base = 22, note = "Free Tarots when <= $4" },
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

    j_green_joker    = { cat = "mult",  base = 66, note = "Scales +1 Mult/hand" },
    j_ride_the_bus   = { cat = "mult",  base = 58, note = "Scales +1 Mult (no faces)" },
    j_trousers       = { cat = "mult",  base = 80, note = "Scales +2 Mult on Two Pair" },
    j_red_card       = { cat = "mult",  base = 56, note = "Scales +3 Mult per skipped pack" },
    j_flash          = { cat = "mult",  base = 62, note = "Scales +2 Mult per reroll" },
    j_supernova      = { cat = "mult",  base = 50, note = "+Mult = times hand played" },
    j_fortune_teller = { cat = "mult",  base = 48, note = "+1 Mult per Tarot used" },
    j_swashbuckler   = { cat = "mult",  base = 38, note = "+Mult = other Jokers sell $" },
    j_ceremonial     = { cat = "mult",  base = 42, note = "Eats right Joker for Mult" },
    j_bootstraps     = { cat = "mult",  base = 48, note = "+2 Mult per $5 held" },
    j_erosion        = { cat = "mult",  base = 40, note = "+4 Mult per missing card" },
    j_abstract       = { cat = "mult",  base = 36, note = "+3 Mult per Joker" },

    j_wee            = { cat = "chips", base = 66, note = "Scales +8 Chips per 2" },
    j_runner         = { cat = "chips", base = 62, note = "Scales +15 Chips/Straight" },
    j_square         = { cat = "chips", base = 50, note = "Scales +4 Chips/4-card hand" },
    j_castle         = { cat = "chips", base = 46, note = "Scales +3 Chips/discard suit" },
    j_bull           = { cat = "chips", base = 62, note = "+2 Chips per $1 held" },
    j_hiker          = { cat = "chips", base = 44, note = "Permanent +5 Chips on cards" },
    j_stuntman       = { cat = "chips", base = 62, note = "+250 Chips (-2 hand size)" },
    j_blue_joker     = { cat = "chips", base = 25, note = "+2 Chips per deck card" },
    j_arrowhead      = { cat = "chips", base = 42, note = "+50 Chips on Spades" },
    j_raised_fist    = { cat = "mult",  base = 45, note = "+2x the rank of the lowest held card" },
    j_fibonacci      = { cat = "mult",  base = 40, note = "+8 Mult on A, 2, 3, 5, 8" },

    j_mail           = { cat = "econ",  base = 76, note = "$5 per discarded target rank" },
    j_rocket         = { cat = "econ",  base = 66, note = "Scaling $ per round" },
    j_golden         = { cat = "econ",  base = 62, note = "+$4 every round" },
    j_cloud_9        = { cat = "econ",  base = 56, note = "+$1 per 9 in deck" },
    j_to_the_moon    = { cat = "econ",  base = 62, note = "Doubles interest income" },
    j_delayed_grat   = { cat = "econ",  base = 50, note = "+$2/discard if 0 used" },
    j_business       = { cat = "econ",  base = 40, note = "1-in-2 $2 per face card" },
    j_reserved_parking={ cat = "econ",  base = 56, note = "1-in-2 $1 per held face" },
    j_faceless       = { cat = "econ",  base = 44, note = "+$5 discarding 3 faces" },
    j_egg            = { cat = "econ",  base = 52, note = "+$3 sell value/rd" },
    j_gift           = { cat = "econ",  base = 54, note = "+$1 sell value to all" },
    j_chaos          = { cat = "econ",  base = 48, note = "1 free reroll every shop" },
    j_satellite      = { cat = "econ",  base = 52, note = "+$1/unique Planet used" },
    j_ticket         = { cat = "econ",  base = 52, note = "+$4 per played Gold card" },
    j_rough_gem      = { cat = "econ",  base = 48, note = "+$1 per played Diamond" },
    j_todo_list      = { cat = "econ",  base = 35, note = "+$4 on target poker hand" },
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

-- pace: "AHEAD" / "ON PACE" / "BEHIND" when known. A money Joker is only worth a slot while the run
-- can afford to carry it; when the coming Boss is in doubt, that slot is needed for score.
local function strategic_value(card, ante, econ_count, is_owned, pace)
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
            if pace == "BEHIND" then val = val * 0.25
            elseif pace == "ON PACE" then val = val * 0.7 end
        elseif meta.cat == "xmult" then
            if ante >= 4 then val = val * 1.20 end
        elseif meta.cat == "mult" or meta.cat == "chips" then
            if ante <= 4 then val = val * 1.15 elseif ante >= 7 then val = val * 0.65 end
        end
    end

    if key == "j_drivers_license" then
        local enhanced = 0
        for _, pc in ipairs((G and G.playing_cards) or {}) do
            local eff = pc.ability and pc.ability.effect
            if eff and eff ~= "" and eff ~= "Base" then enhanced = enhanced + 1 end
        end
        val = (enhanced >= 16) and 75 or (10 + 3 * enhanced)
        note = (enhanced >= 16) and "3x Mult (16+ enhanced cards)" or string.format("3x only at 16 enhanced cards (%d now)", enhanced)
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

    local cfg = Engine.get_config and Engine.get_config() or {}
    for s = 1, (tonumber(cfg.bench_samples) or 8) do
        local h = {}
        for j = 1, hand_size do
            local r = Engine.random(j, n)
            pool[j], pool[r] = pool[r], pool[j]
            h[j] = pool[j]
        end
        local cands = Engine.generate_play_candidates(h, max_select, nil, jinfo, true, true)
        local top3 = {}
        for i = 1, math.min(tonumber(cfg.bench_plays) or 3, #cands) do top3[i] = cands[i] end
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

-- Jokers that grow (or shrink) as a run goes on, with a rough expected change per ante of ordinary
-- play. Used to judge a lineup against the Bosses one and two antes ahead as it will be then, rather
-- than as it is today: a fresh Green Joker or Constellation adds nothing now and a lot later.
local SCALING_PER_ANTE = {
    j_green_joker = { mult = 2 }, j_ride_the_bus = { mult = 3 }, j_trousers = { mult = 3 }, j_red_card = { mult = 1 },
    j_flash = { mult = 4 }, j_popcorn = { mult = -12 },
    j_runner = { chips = 20 }, j_square = { chips = 8 }, j_wee = { chips = 16 }, j_castle = { chips = 9 }, j_ice_cream = { chips = -25 },
    j_constellation = { x = 0.2 }, j_hologram = { x = 0.25 }, j_obelisk = { x = 0.3 }, j_lucky_cat = { x = 0.1 },
    j_yorick = { x = 0.2 }, j_throwback = { x = 0.15 }, j_ramen = { x = -0.15 }, j_glass = { x = 0.1 },
}

-- The same Joker `antes` antes from now (a read-through copy; the real card is not touched)
local function project_joker(j, antes)
    local g = SCALING_PER_ANTE[joker_key_of(j)]
    if not g or antes <= 0 then return j end
    local ab = j.ability or {}
    local nab = setmetatable({}, { __index = ab })
    if g.mult then nab.mult = math.max(0, (tonumber(ab.mult) or 0) + g.mult * antes) end
    if g.x then nab.x_mult = math.max(1, (tonumber(ab.x_mult) or 1) + g.x * antes) end
    if g.chips and type(ab.extra) == "table" then
        nab.extra = setmetatable({ chips = math.max(0, (tonumber(ab.extra.chips) or 0) + g.chips * antes) }, { __index = ab.extra })
    end
    return setmetatable({ ability = nab }, { __index = j })
end

local function project_lineup(lineup, antes)
    local out, changed = {}, false
    for i, j in ipairs(lineup) do
        out[i] = project_joker(j, antes)
        if out[i] ~= j then changed = true end
    end
    return changed and out or lineup
end

-- How much of a normal round's score survives each Boss Blind's effect (1 = unaffected)
local BOSS_ROUND_FACTOR = {
    bl_eye = 0.65,      -- no hand type twice
    bl_mouth = 0.70,    -- one hand type only
    bl_flint = 0.55,    -- base chips and mult halved
    bl_plant = 0.85, bl_club = 0.80, bl_goad = 0.80, bl_window = 0.80, bl_head = 0.80, -- debuffed cards
    bl_pillar = 0.85,   -- cards played this ante are debuffed
    bl_manacle = 0.90,  -- -1 hand size
    bl_psychic = 0.95,  -- must play 5 cards
    bl_arm = 0.90,      -- played hand loses a level
    bl_hook = 0.92, bl_fish = 0.92, bl_house = 0.90, bl_wheel = 0.90, bl_mark = 0.90,
    bl_final_bell = 0.85, bl_final_heart = 0.80, bl_final_leaf = 0.60, bl_final_acorn = 0.90,
}

-- Compute Kill-Clock Forecast: compare deck's average 4-hand output against upcoming Boss Blind!
local function compute_kill_clock(base_score, ante, tune)
    tune = tune or {}
    local hands_per_rd = (G.GAME and G.GAME.round_resets and G.GAME.round_resets.hands) or 4
    local boss_key = G.GAME and G.GAME.round_resets and G.GAME.round_resets.blind_choices and G.GAME.round_resets.blind_choices.Boss
    local boss_mult = (boss_key and G.P_BLINDS and G.P_BLINDS[boss_key] and G.P_BLINDS[boss_key].mult) or 2
    local base_ante_chips = (type(get_blind_amount) == "function") and tonumber(get_blind_amount(ante)) or (300 * (2 ^ math.max(0, ante - 1)))
    local boss_target = math.max(300, (base_ante_chips or 300) * boss_mult)
    local est_round = base_score * hands_per_rd
    -- The estimate assumes a plain blind. Scale it for what the coming Boss actually does to a round.
    -- Rough factors; they only decide how urgently to look for more power.
    if tune.boss_aware ~= false and boss_key then
        local f = BOSS_ROUND_FACTOR[boss_key]
        if boss_key == "bl_needle" then
            f = 1.6 / math.max(1, hands_per_rd) -- one hand only, but every discard goes into it
        end
        if f then est_round = est_round * f end
    end
    local ratio = est_round / boss_target
    local status = (ratio >= (tonumber(tune.ahead_ratio) or 1.6)) and "AHEAD" or ((ratio >= (tonumber(tune.pace_ratio) or 0.9)) and "ON PACE" or "BEHIND")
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
            return string.format("Use held Hermit (+$%d) first!", math.min(20, dollars)), c
        elseif k == "c_temperance" and total_sell >= 18 then
            return string.format("Use held Temperance (+$%d) first!", math.min(50, total_sell)), c
        elseif k == "c_fool" and G.GAME and (G.GAME.last_tarot_planet == "c_hermit" or G.GAME.last_tarot_planet == "c_temperance") then
            return "Use Fool to copy " .. (G.GAME.last_tarot_planet == "c_hermit" and "Hermit" or "Temperance") .. "!", c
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
local function evaluate_non_joker_shop_items(Engine, PackAdvisor, dollars, bankrupt_at, ante, free_slots, jinfo, save_penalty, level_points)
    save_penalty = save_penalty or function() return 0 end
    local tune = Engine.get_config and Engine.get_config() or {}
    local pack_scale = tonumber(tune.pack_scale) or 1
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
                    local cost_pen = cost * 2.2 + int_loss * 7.5 + save_penalty(cost)
                    local key = joker_key(c)
                    local val, note = 0, nil

                    if c.ability.set == "Planet" then
                        local ht = c.ability.consumeable and c.ability.consumeable.hand_type
                        if ht then
                            local hs = prof.hand_scores[ht] or 0
                            local is_main = (ht == prof.primary_hand)
                            val = (is_main and 42 or math.min(28, hs * 0.6)) + (prof.has_constellation and 32 or 0)
                            if level_points then
                                -- measured: how much one more level of this hand improves the chances
                                -- of clearing the coming Bosses, plus a little for the long run
                                val = level_points(ht) + (is_main and 12 or 0) + (prof.has_constellation and 32 or 0)
                            end
                            if cost == 0 then val = val + 30 end -- Astronomer free Planet!
                            note = "Upgrade " .. ht .. (prof.has_constellation and " (+0.1x)" or "")
                        end
                    elseif prof.free_cons_slots <= 0 and key ~= "c_hermit" and key ~= "c_temperance" then
                        -- No free consumable slot: a Tarot that needs hand targets cannot be bought
                        -- (Hermit and Temperance can still be bought and used on the spot)
                        val = 0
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
                    local cost_pen = cost * 2.0 + int_loss * 7.5 + save_penalty(cost)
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
                            net_val = val * pack_scale - cost_pen,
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
                        local cost_pen = cost * 1.9 + int_loss * 7.5 + save_penalty(cost)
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

-- Jokers owned when this shop visit began. Anything else was bought during the visit and is not
-- offered as a sell candidate: re-evaluating after every purchase otherwise leads to buying a Joker
-- and selling it again moments later at a loss.
local visit = { key = nil, owned = {} }
local function bought_this_visit(current_jokers, is_pack)
    local key = tostring(G.GAME and G.GAME.pseudorandom and G.GAME.pseudorandom.seed) .. ":" .. tostring(G.GAME and G.GAME.round)
    if visit.key ~= key then
        visit.key = key
        visit.owned = {}
        for _, j in ipairs(current_jokers) do visit.owned[j] = true end
    end
    local fresh = {}
    for _, j in ipairs(current_jokers) do
        if not visit.owned[j] then fresh[j] = true end
    end
    return fresh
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
            elseif key == "j_madness" and #current_jokers >= 2 and (tonumber(j.ability and j.ability.x_mult) or 1) < 3 then
                sell_alerts[#sell_alerts + 1] = { card = j, priority = 96, reason = "Madness destroys another Joker every blind" }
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
    local kc_status, boss_target, est_round = compute_kill_clock(base_score, ante, cfg)

    -- Pace, properly: the chance of actually clearing the coming Bosses with a given set of Jokers and
    -- this deck, playing whole rounds with discards. (The score estimate above plays no discards and
    -- badly underrates most builds.) `forward(lineup)` returns a weighted sum of the chances for this
    -- ante's Boss and the next two, plus the first two chances on their own. Every lineup is judged on
    -- the same sampled hands, so differences between lineups are real.
    local boss_clear_p, next_clear_p, base_forward = nil, nil, nil
    local base_s_end, base_f_end = nil, nil
    local forward, clear_curve = nil, nil
    if cfg.pace_model ~= "score" and Engine.build_outlook and G.playing_cards and #G.playing_cards >= 5 then
        local hands = (G.GAME.round_resets and G.GAME.round_resets.hands) or 4
        local discards = (G.GAME.round_resets and G.GAME.round_resets.discards) or 3
        local boss_key = G.GAME.round_resets and G.GAME.round_resets.blind_choices and G.GAME.round_resets.blind_choices.Boss
        local factor = (cfg.boss_aware ~= false and boss_key and BOSS_ROUND_FACTOR[boss_key]) or 1
        local eff_hands, boss_discards = hands, discards
        -- Bosses whose effect can simply be simulated on the sampled hands (instead of a rough factor):
        -- the ones that debuff a suit or face cards, and the ones FastSim models by name
        local boss_debuff, boss_blind = nil, nil
        if cfg.boss_sim ~= false and cfg.boss_aware ~= false and boss_key then
            local suit = ({ bl_club = "Clubs", bl_goad = "Spades", bl_head = "Hearts", bl_window = "Diamonds" })[boss_key]
            if suit then
                boss_debuff = function(c) return c.base and c.base.suit == suit and not (c.ability and c.ability.effect == "Stone Card") end
            elseif boss_key == "bl_plant" then
                boss_debuff = function(c) return c.base and (c.base.id == 11 or c.base.id == 12 or c.base.id == 13) end
            elseif boss_key == "bl_flint" or boss_key == "bl_arm" or boss_key == "bl_hook" then
                boss_blind = { name = (G.P_BLINDS[boss_key] and G.P_BLINDS[boss_key].name) or "" }
            end
            if boss_debuff or boss_blind then factor = 1 end
        end
        if cfg.boss_aware ~= false and boss_key == "bl_needle" then eff_hands = 1 end
        if boss_key == "bl_water" then boss_discards = 0 end
        -- clear_calib: the round model is pessimistic for hard targets (a Boss it gives 10% is beaten
        -- well over half the time), so targets can be scaled down by a calibration factor
        local calib = tonumber(cfg.clear_calib) or 1
        local target0 = boss_target / factor / calib
        local function ante_boss(a)
            return ((type(get_blind_amount) == "function") and tonumber(get_blind_amount(a)) or (boss_target * 0.5 * 2.2 ^ (a - ante))) * 2
        end
        local target1, target2 = ante_boss(ante + 1) / calib, ante_boss(ante + 2) / calib
        local seed = Engine.random(1, 2147483646)
        local n_s = tonumber(cfg.shop_outlook_samples) or 16
        local n_c = tonumber(cfg.outlook_cands) or 1
        local w0, w1, w2 = tonumber(cfg.clear_w0) or 1.0, tonumber(cfg.clear_w1) or 0.7, tonumber(cfg.clear_w2) or 0.4
        local mix = tonumber(cfg.clear_frac_mix) or 0.5
        -- the goal's final Boss (only when it is further off than the two antes already covered)
        local goal = (cfg.goal_mode == "ENDLESS") and (ante + 4) or ((G.GAME and tonumber(G.GAME.win_ante)) or 8)
        local antes_to_end = goal - ante
        local end_w = tonumber(cfg.end_weight) or 1.0
        local target_end = (antes_to_end > 2) and (ante_boss(goal) / calib) or nil
        -- Judge a lineup in the order it would actually be played in. The advisor re-sorts Jokers every
        -- hand, so a new Joker must not be scored where it happens to be appended: Blueprint on the far
        -- right copies nothing, and a +Mult Joker to the right of the xMult Jokers adds almost nothing.
        local function best_order(lineup)
            if cfg.order_lineups == false or #lineup < 2 or not samples[1] or not samples[1].plays[1] then return lineup end
            local ok, opt = pcall(Engine.optimize_jokers, samples[1].plays[1], samples[1].hand, lineup, true)
            if ok and opt and opt.order and #opt.order == #lineup then return opt.order end
            return lineup
        end
        forward = function(lineup_in)
            local is_current = (lineup_in == current_jokers)
            local lineup = best_order(lineup_in)
            local linfo = Engine.get_joker_info(lineup)
            local o = Engine.build_outlook(lineup, linfo, target0, hands, discards,
                { deck = G.playing_cards, neutral_blind = true, seed = seed, samples = n_s, cands = n_c })
            if not o then return nil end
            -- this ante's Boss on hands as that Boss leaves them; later antes on plain hands
            local ob = o
            if boss_debuff or boss_blind then
                ob = Engine.build_outlook(lineup, linfo, target0, hands, discards,
                    { deck = G.playing_cards, neutral_blind = not boss_blind, blind = boss_blind, debuff = boss_debuff, seed = seed, samples = n_s, cands = n_c }) or o
            end
            local p0, f0 = Engine.outlook_p(ob, target0, eff_hands, boss_discards)
            -- one and two antes ahead, with scaling Jokers grown to where they should be by then
            local o1, o2 = o, o
            if cfg.project_scaling ~= false then
                local l1, l2 = project_lineup(lineup, 1), project_lineup(lineup, 2)
                if l1 ~= lineup then
                    o1 = Engine.build_outlook(l1, Engine.get_joker_info(l1), target0, hands, discards,
                        { deck = G.playing_cards, neutral_blind = true, seed = seed, samples = n_s, cands = n_c }) or o
                    o2 = Engine.build_outlook(l2, Engine.get_joker_info(l2), target0, hands, discards,
                        { deck = G.playing_cards, neutral_blind = true, seed = seed, samples = n_s, cands = n_c }) or o
                end
            end
            local p1, f1 = Engine.outlook_p(o1, target1, hands, discards)
            local p2, f2 = Engine.outlook_p(o2, target2, hands, discards)
            -- The long game. The nearer chances all read 100% once a run is comfortable and stop telling
            -- lineups apart, so also measure raw strength at the end of the run: the typical hand score of
            -- this lineup grown to the final ante (`s_end`), and the share of the final Boss's target it
            -- would reach (`f_end`, which says how much more strength is still needed).
            local f_end, s_end = 0, nil
            if end_w ~= 0 and target_end then
                local oe = o2
                if cfg.project_scaling ~= false and antes_to_end > 2 then
                    local le = project_lineup(lineup, antes_to_end)
                    if le ~= lineup then
                        oe = Engine.build_outlook(le, Engine.get_joker_info(le), target0, hands, discards,
                            { deck = G.playing_cards, neutral_blind = true, seed = seed, samples = n_s, cands = n_c }) or o2
                    end
                end
                local _, fe = Engine.outlook_p(oe, target_end, hands, discards)
                f_end = fe
                local sum = 0
                for i = 1, oe.n do sum = sum + oe.improved[i] end
                s_end = math.max(1, sum / oe.n)
            end
            -- Blend the chance of clearing with the share of the target reached: the share keeps
            -- telling lineups apart when a Boss is out of reach for all of them
            if is_current then
                -- for calibrating the estimate: the same chance against easier versions of the target
                clear_curve = { Engine.outlook_p(ob, target0 / 1.25, eff_hands, boss_discards), Engine.outlook_p(ob, target0 / 1.5, eff_hands, boss_discards),
                    Engine.outlook_p(ob, target0 / 2, eff_hands, boss_discards) }
            end
            return w0 * (p0 * (1 - mix) + f0 * mix) + w1 * (p1 * (1 - mix) + f1 * mix) + w2 * (p2 * (1 - mix) + f2 * mix),
                p0, p1, s_end, f_end
        end
        base_forward, boss_clear_p, next_clear_p, base_s_end, base_f_end = forward(current_jokers)
        if base_forward then
            -- AHEAD means comfortable for this Boss and already in decent shape for the next ante:
            -- blinds roughly double every ante, so being safe now says little about later.
            local ahead_p, pace_p, next_p = tonumber(cfg.ahead_p) or 0.90, tonumber(cfg.pace_p) or 0.55, tonumber(cfg.next_p) or 0.50
            if boss_clear_p < pace_p then kc_status = "BEHIND"
            elseif boss_clear_p >= ahead_p and next_clear_p >= next_p then kc_status = "AHEAD"
            else kc_status = "ON PACE" end
        else
            forward = nil
        end
    end
    -- How much a lineup's better (or worse) chances are worth, in the same points as everything else
    local clear_w = tonumber(cfg.clear_weight) or 1.0
    local pct_w = tonumber(cfg.pct_weight) or (forward and 0.3 or 1)
    -- Strength grows by multiplying, so the endgame part is scored on a log scale (doubling the typical
    -- hand is worth the same wherever you start), and counts for less the closer the lineup already is
    -- to beating the final Boss.
    local end_points_w = tonumber(cfg.end_weight) or 1.0
    local function clear_points(lineup)
        if not forward then return 0 end
        local f, _, _, s_end = forward(lineup)
        if not f then return 0 end
        local pts = (f - base_forward) * 100 * clear_w
        if s_end and base_s_end and end_points_w ~= 0 then
            pts = pts + end_points_w * 60 * math.log(s_end / base_s_end) * (1 - (base_f_end or 0))
        end
        -- A change that makes the coming Bosses less likely to be beaten is much worse than the same
        -- sized gain is good: giving up a Joker the build runs on, for money or for "value", is how a
        -- comfortable run dies two rounds later.
        if pts < 0 then pts = pts * (tonumber(cfg.loss_mult) or 4) end
        return pts
    end

    -- Value of one more level of a poker hand, measured the same way (used for Planets when enabled).
    -- The hand table is patched only for the duration of the call, with yields off.
    local level_points = nil
    if forward and cfg.planet_clear == true then
        level_points = function(hand_type)
            local h = G.GAME.hands and G.GAME.hands[hand_type]
            if not h then return 0 end
            Engine.set_yield_enabled(false)
            local lv, ch, mu = h.level, h.chips, h.mult
            h.level, h.chips, h.mult = lv + 1, ch + (h.l_chips or 0), mu + (h.l_mult or 0)
            local ok, f = pcall(forward, current_jokers)
            h.level, h.chips, h.mult = lv, ch, mu
            Engine.set_yield_enabled(true)
            if not ok or not f then return 0 end
            return (f - base_forward) * 100 * clear_w
        end
    end

    -- Saving: cash held up to the interest cap earns $1 per $5 every round. When the build is keeping
    -- pace, spending that dips into the reserve is charged extra, so only strong buys go through.
    local save_w = tonumber(cfg.save_weight) or 4
    local save_floor = 0
    if save_w > 0 and not is_pack then
        local int_cap = (G.GAME and tonumber(G.GAME.interest_cap)) or 25
        if kc_status == "AHEAD" then save_floor = int_cap
        elseif kc_status == "ON PACE" then save_floor = math.min(int_cap, tonumber(cfg.save_floor_pace) or 10) end
    end
    -- Two situations where holding cash is pointless: the coming Boss will probably end the run
    -- (money is worth nothing then), or this is the last ante of the goal and it is not yet safe.
    local goal_ante = (cfg.goal_mode == "ENDLESS") and 999 or ((G.GAME and tonumber(G.GAME.win_ante)) or 8)
    local last_ante = ante >= goal_ante
    -- Off by default: measured over 200 seeded runs it lost more than it saved (the cash it burns on
    -- expensive rerolls is missed in the rounds after the scare). Kept as a switch for experiments.
    local all_in = false
    if cfg.all_in == true and boss_clear_p and boss_clear_p < (tonumber(cfg.doom_p) or 0.30) then all_in = true end
    -- The last ante of the goal is different: nothing bought with the leftover cash will ever matter
    -- once its Boss is beaten, so there is no reason to hold any while that Boss is still in doubt.
    if cfg.last_ante_spend ~= false and last_ante and boss_clear_p and boss_clear_p < 0.97 then all_in = true end
    if all_in then save_floor = 0 end
    local function save_penalty(spend)
        if save_floor <= 0 or spend <= 0 then return 0 end
        local after = dollars - spend
        return math.max(0, math.min(spend, save_floor - after)) * save_w
    end
    local missing = detect_missing_pillars(current_jokers)
    -- use_consumable: the held card the tip refers to (the HUD shows the tip; the dev harness uses the card)
    local econ_tarot_tip, use_consumable = nil, nil
    if not is_pack then econ_tarot_tip, use_consumable = check_shop_econ_tarot(dollars, current_jokers) end
    -- No hand in the shop, so only cards that need no targets (Planets, Emperor, Judgement...) qualify
    if not econ_tarot_tip and not is_pack and PackAdvisor and PackAdvisor.analyze_held_consumables then
        local held = PackAdvisor.analyze_held_consumables(Engine, {}, {})
        if held then
            econ_tarot_tip = string.format("Use held %s now (%s)", held.name, held.note)
            use_consumable = held.consumable
        end
    end

    local pace_for_value = (cfg.econ_by_pace ~= false and boss_clear_p ~= nil) and kc_status or nil
    -- Rank sellable current Jokers by strategic value so we only simulate swapping the 2 weakest!
    local sellable = {}
    local fresh = bought_this_visit(current_jokers, is_pack)
    for _, j in ipairs(current_jokers) do
        if not (j.ability and j.ability.eternal) and not fresh[j] then
            local sv = strategic_value(j, ante, econ_count, true, pace_for_value)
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
    local considered = {} -- every Joker option weighed, with its arithmetic (for the dev harness trace)
    local xmult_owned = 0
    for _, j in ipairs(current_jokers) do
        local m = STRATEGIC_JOKERS[joker_key(j)]
        if not j.debuff and ((m and (m.cat == "xmult" or m.cat == "copy")) or (j.edition and j.edition.polychrome)) then
            xmult_owned = xmult_owned + 1
        end
    end

    for _, offer in ipairs(offer_jokers) do
        local cost = is_pack and 0 or (tonumber(offer.cost) or 0)
        local is_neg = offer.edition and offer.edition.negative
        local strat_val, strat_note = strategic_value(offer, ante, econ_count, false, pace_for_value)
        strat_val = strat_val * (tonumber(cfg.strat_scale) or 1)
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
        -- xmult_push: tuning knob. Extra value for an xMult-type Joker while the lineup has fewer than two
        -- (runs that reach the later antes without multiplicative Jokers rarely survive them).
        if (tonumber(cfg.xmult_push) or 0) ~= 0 and xmult_owned < 2
            and ((ometa and (ometa.cat == "xmult" or ometa.cat == "copy")) or (offer.edition and offer.edition.polychrome)) then
            strat_val = strat_val + tonumber(cfg.xmult_push)
        end
        if okey == "j_madness" and #current_jokers >= 1 then
            -- destroys a random Joker every Small and Big Blind: it eats the build it is bought into
            strat_val = strat_val - 150
            strat_note = "Destroys one of your Jokers every blind"
        end

        local can_direct_slot = (free_slots > 0) or is_neg
        local can_direct_cash = (dollars - cost >= bankrupt_at)

        if can_direct_slot and can_direct_cash then
            local lineup = {}
            for i, j in ipairs(current_jokers) do lineup[i] = j end
            lineup[#lineup + 1] = offer

            local new_score = evaluate_lineup_fast(Engine, samples, lineup)
            local pct_gain = ((new_score - base_score) / safe_base) * 100
            local score_pts = math.max(-20, math.min(180, pct_gain)) * pct_w + clear_points(lineup)
            local int_loss = is_pack and 0 or interest_penalty(dollars, cost)
            local cost_pen = is_pack and 0 or (cost * 1.8 + int_loss * 7.5 + save_penalty(cost))
            local net_val = score_pts + strat_val - cost_pen
            if is_neg and not (offer.ability and offer.ability.rental) and score_pts >= 0 then
                net_val = net_val + 25
            end

            local rec = {
                type = is_pack and "PICK" or "BUY", buy_card = offer, buy_area = area, sell_card = nil,
                cost = cost, pct_gain = pct_gain, strat_note = strat_note, int_loss = int_loss, net_val = net_val,
            }
            considered[#considered + 1] = string.format("buy %s: net %.0f = score %.0f + value %.0f - cost %.0f", okey, net_val, score_pts, strat_val, cost_pen)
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
                    local score_pts = math.max(-100, math.min(180, pct_gain)) * pct_w + clear_points(lineup)
                    local int_loss = is_pack and 0 or interest_penalty(dollars, math.max(0, net_spend))
                    local cost_pen = is_pack and 0 or (math.max(0, net_spend) * 1.8 + int_loss * 7.5 + save_penalty(net_spend))
                    local net_val = score_pts + (strat_val - old_strat) - cost_pen - 10

                    local rec = {
                        type = "SWAP", buy_card = offer, buy_area = area, sell_card = old_j, cost = cost, sell_val = sell_val,
                        pct_gain = pct_gain, strat_note = strat_note, int_loss = int_loss, net_val = net_val,
                    }
                    considered[#considered + 1] = string.format("swap %s for %s: net %.0f = score %.0f + value %.0f - %.0f - cost %.0f - 10",
                        joker_key(old_j), okey, net_val, score_pts, strat_val, old_strat, cost_pen)
                    if not best_rec or rec.net_val > best_rec.net_val then best_rec = rec end
                end
            end
        end
    end

    -- Also evaluate Shop Packs, Vouchers, Planets & Tarots when in the Shop!
    if not is_pack and PackAdvisor then
        local non_joker_best = evaluate_non_joker_shop_items(Engine, PackAdvisor, dollars, bankrupt_at, ante, free_slots, jinfo, save_penalty, level_points)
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
    local buy_threshold = is_pack and -15 or ((kc_status == "BEHIND" and 11 or 16) + (tonumber(cfg.buy_threshold_shift) or 0))
    -- A pack pick into an empty slot is free, so almost anything is worth taking. Swapping an owned
    -- Joker out for a pack Joker is not free: it has to be a real improvement.
    if is_pack and best_rec and best_rec.type == "SWAP" and best_rec.net_val < 5 then best_rec = nil end
    local kc_tag = (not is_pack) and string.format("Pace: %s (%s / %s Boss)", kc_status, Engine.format_num(est_round), Engine.format_num(boss_target)) or nil
    if kc_tag and boss_clear_p then
        kc_tag = string.format("Boss %s: ~%d%% to clear (next ante ~%d%%)", Engine.format_num(boss_target),
            math.floor(boss_clear_p * 100 + 0.5), math.floor((next_clear_p or 0) * 100 + 0.5))
    end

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
            -- (Vagabond used to zero this floor, to stay under $4 for its free Tarots. Runs that did so
            -- had no money when a Joker worth buying appeared and lost far more often than average.)
            if jinfo.by_key["j_bull"] or jinfo.by_key["j_bootstraps"] then cash_floor = int_cap + 25 end
            if kc_status == "BEHIND" and ante >= 3 then cash_floor = math.max(0, cash_floor - 15) end
            local reroll_cap = 12
            if all_in then cash_floor = 0; reroll_cap = 30 end

            local want_reroll = (dollars - reroll_cost >= bankrupt_at) and (
                (reroll_cost == 0)
                or (dollars - reroll_cost >= cash_floor and reroll_cost <= reroll_cap)
                or (jinfo.by_key["j_flash"] and dollars - reroll_cost >= math.max(10, cash_floor - 5))
                or (kc_status == "BEHIND" and free_slots > 0 and dollars - reroll_cost >= 6 and reroll_cost <= 9)
            )

            if want_reroll then
                action = "REROLL"
                headline = string.format("REROLL SHOP ($%d) - %s (Floor: $%d)", reroll_cost,
                    all_in and "All in: this Boss needs more power" or (kc_status == "BEHIND" and "Need power!" or "Above interest cap"), cash_floor)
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
        joker_opt = joker_opt, offer_count = #offer_jokers, use_consumable = use_consumable,
        -- pace estimate: expected round score with the current Jokers vs the coming Boss Blind
        kc_status = kc_status, est_round = est_round, boss_target = boss_target,
        boss_clear_p = boss_clear_p, next_clear_p = next_clear_p, clear_curve = clear_curve, all_in = all_in,
        considered = considered, buy_threshold = buy_threshold,
    }
end

return ShopAdvisor
