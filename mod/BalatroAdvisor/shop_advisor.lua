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
    j_yorick         = { cat = "xmult", base = 96, note = "Scales +1x per 23 discards" },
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
    j_ring_master    = { cat = "util",  base = 20, note = "Allows duplicate Blueprint/Baron/Mime!" },
    j_troubadour     = { cat = "util",  base = 34, note = "+2 Hand size (-1 hand)" },
    j_juggler        = { cat = "util",  base = 28, note = "+1 Hand size" },
    j_turtle_bean    = { cat = "util",  base = 30, note = "+5 Hand size (decays)" },
    j_burglar        = { cat = "util",  base = 44, note = "+3 Hands (BP copies for +6/+9!)" },
    j_shoot_the_moon = { cat = "mult",  base = 42, note = "+13 Mult per held Queen" },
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
    j_mystic_summit  = { cat = "mult",  base = 34, note = "+15 Mult at 0 discards" },
    j_half           = { cat = "mult",  base = 36, note = "+20 Mult on <=3 cards" },

    j_wee            = { cat = "chips", base = 66, note = "Scales +8 Chips per 2" },
    j_runner         = { cat = "chips", base = 62, note = "Scales +15 Chips/Straight" },
    j_square         = { cat = "chips", base = 50, note = "Scales +4 Chips/4-card hand" },
    j_castle         = { cat = "chips", base = 46, note = "Scales +3 Chips/discard suit" },
    j_bull           = { cat = "chips", base = 62, note = "+2 Chips per $1 held" },
    j_hiker          = { cat = "chips", base = 44, note = "Permanent +5 Chips on cards" },
    j_stuntman       = { cat = "chips", base = 62, note = "+250 Chips (-2 hand size)" },
    j_blue_joker     = { cat = "chips", base = 25, note = "+2 Chips per deck card" },
    j_arrowhead      = { cat = "chips", base = 42, note = "+50 Chips on Spades" },
    j_onyx_agate     = { cat = "mult",  base = 42, note = "+7 Mult on Clubs" },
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
    j_credit_card    = { cat = "util",  base = -8, note = "Allows -$20 debt (hurts interest)" },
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
local CONSISTENT_HIGH_STAKE = {
    j_green_joker = 10, j_ride_the_bus = 10, j_supernova = 8, j_card_sharp = 10,
    j_blackboard = 8, j_duo = 8, j_burnt = 10, j_square = 6, j_half = 6,
}
local FRAGILE_HIGH_STAKE = {
    j_order = -10, j_family = -10, j_flower_pot = -12, j_seance = -12,
}
local FACE_DEP_JOKERS = {
    j_photograph = true, j_scary_face = true, j_smiley = true, j_business = true,
    j_reserved_parking = true, j_faceless = true, j_sock_and_buskin = true,
    j_baron = true, j_shoot_the_moon = true, j_triboulet = true, j_caino = true,
    j_midas_mask = true, j_hit_the_road = true,
}
local SCORED_FACE_JOKERS = {
    j_photograph = true, j_scary_face = true, j_smiley = true, j_business = true,
    j_sock_and_buskin = true, j_triboulet = true, j_midas_mask = true, j_pareidolia = true,
}
local CARD_TRIGGER_XMULT = {
    j_photograph = true, j_bloodstone = true, j_ancient = true, j_triboulet = true, j_idol = true,
}
local SUIT_DEP_JOKERS = {
    j_bloodstone = "Hearts", j_lusty_joker = "Hearts",
    j_arrowhead = "Spades", j_wrathful_joker = "Spades",
    j_onyx_agate = "Clubs", j_gluttenous_joker = "Clubs",
    j_rough_gem = "Diamonds", j_greedy_joker = "Diamonds",
}
local HIGH_ECON_RENTAL_OK = {
    j_mail = true, j_golden = true, j_rocket = true, j_cloud_9 = true,
    j_to_the_moon = true, j_delayed_grat = true, j_faceless = true, j_reserved_parking = true,
}

-- Exponential / Endgame core Jokers (never auto-sacrificed before Invisible Joker, and allowed smooth pivot in Endless!)
local EXPONENTIAL_CORE_JOKERS = {
    j_blueprint = true, j_brainstorm = true, j_baron = true, j_mime = true,
    j_triboulet = true, j_idol = true, j_perkeo = true, j_sock_and_buskin = true,
    j_dusk = true, j_hanging_chad = true, j_photograph = true, j_bloodstone = true,
    j_oops = true, j_dna = true, j_invisible = true, j_ring_master = true,
    j_hack = true, j_yorick = true, j_caino = true,
}

-- Hyper-econ engines that stay valuable in Endless Mode (funding $100-$300/round reroll sprees!)
local ENDLESS_HYPER_ECON = {
    j_mail = true, j_ticket = true, j_reserved_parking = true, j_to_the_moon = true,
    j_rocket = true, j_cloud_9 = true, j_chaos = true,
}

-- Linear / bounded xMult Jokers (2x-8x) that become ceiling caps in Endless Ante 8+ once an exponential
-- retrigger/copy core (Baron+Mime, Photo+Chad+Sock, Triboulet/Idol+Sock+BP) is online!
local LINEAR_XMULT_CAP = {
    j_duo = true, j_trio = true, j_family = true, j_order = true, j_tribe = true,
    j_card_sharp = true, j_blackboard = true, j_drivers_license = true, j_ramen = true,
    j_cavendish = true, j_acrobat = true, j_throwback = true, j_baseball = true,
    j_loyalty_card = true, j_seeing_double = true, j_flower_pot = true, j_steel_joker = true,
    j_glass = true, j_lucky_cat = true, j_hologram = true, j_constellation = true,
    j_obelisk = true, j_vampire = true, j_campfire = true,
}

-- Pure flat +Chips / +Mult Jokers that become obsolete (<5% ceiling) in Endless Ante 7+ once xMult + Planets dominate
local FLAT_LINEAR_JOKERS = {
    j_joker = true, j_jolly = true, j_zany = true, j_mad = true, j_crazy = true, j_droll = true,
    j_sly = true, j_wily = true, j_clever = true, j_devious = true, j_crafty = true,
    j_half = true, j_banner = true, j_mystic_summit = true, j_misprint = true, j_abstract = true,
    j_supernova = true, j_green_joker = true, j_ride_the_bus = true, j_trousers = true,
    j_red_card = true, j_flash = true, j_fortune_teller = true, j_swashbuckler = true,
    j_ceremonial = true, j_bootstraps = true, j_erosion = true, j_gros_michel = true,
    j_popcorn = true, j_ice_cream = true, j_blue_joker = true, j_runner = true, j_square = true,
    j_castle = true, j_bull = true, j_hiker = true, j_stuntman = true, j_stone = true,
    j_scary_face = true, j_smiley = true, j_even_steven = true, j_odd_todd = true,
    j_scholar = true, j_fibonacci = true, j_walkie_talkie = true, j_raised_fist = true,
    j_arrowhead = true, j_onyx_agate = true, j_greedy_joker = true, j_lusty_joker = true,
    j_wrathful_joker = true, j_gluttenous_joker = true,
}

-- Perkeo tray priority: higher = better consumable to duplicate endlessly!
local function perkeo_consumable_rank(c, primary_hand, has_observatory, jinfo)
    if not c or c.debuff or c.facing == "back" then return -1 end
    local k = joker_key_of(c)
    local set = c.ability and c.ability.set
    if k == "c_cryptid" then return 100 end
    if set == "Planet" then
        local ht = c.ability.consumeable and c.ability.consumeable.hand_type
        if has_observatory and ht == primary_hand then return 96 end
        if has_observatory then return 55 end
        return 15
    end
    if k == "c_death" then return 88 end
    if k == "c_deja_vu" then return 86 end
    if k == "c_trance" then return 82 end
    if k == "c_chariot" then return (jinfo and (jinfo.has_baron or jinfo.has_mime)) and 85 or 68 end
    if k == "c_temperance" or k == "c_hermit" then return 80 end
    if k == "c_justice" then return 76 end
    if k == "c_hanged_man" then return 74 end
    if k == "c_immolate" or k == "c_aura" or k == "c_ectoplasm" then return 72 end
    if k == "c_fool" then return 64 end
    return 22
end

-- Pairwise Exponential Combo Synergy Matrix (Baron+Mime, Photo+Chad, Triboulet/Idol+Sock/Dusk,
-- Bloodstone+Oops, Perkeo+BP/BS, Midas+Vampire/Ticket, DNA+Hologram/Baron, Showman+Copies!)
local function combo_synergy_bonus(key, jinfo, env_meta, is_owned)
    if not jinfo or not jinfo.by_key then return 0, nil end
    local by = jinfo.by_key
    local cnt = jinfo.count_by_key or {}
    local ds = env_meta and env_meta.deck_stats
    local is_endless = env_meta and env_meta.is_endless
    local function has_other(k)
        if not by[k] then return false end
        if is_owned and k == key then return (cnt[k] or 0) >= 2 end
        return true
    end
    local bonus, reason = 0, nil
    local function add(v, r)
        bonus = bonus + v
        if not reason or v >= 28 then reason = r end
    end

    -- 1. Baron + Mime + Hand Size + DNA + Copy Engine
    if has_other("j_baron") then
        if key == "j_mime" then add(58, "Baron+Mime exponential!")
        elseif key == "j_blueprint" or key == "j_brainstorm" then add(38, "Copies Baron/Mime!")
        elseif key == "j_dna" then add(36, "Prints Steel Kings to hand!")
        elseif key == "j_troubadour" or key == "j_juggler" or key == "j_turtle_bean" then add(32, "+Hand size for Baron!")
        elseif key == "j_invisible" or key == "j_ring_master" then add(28, "Duplicates Baron/Mime!")
        elseif key == "j_reserved_parking" then add(24, "Held-King econ!")
        elseif key == "j_baron" then add(44, "2nd Baron (exponential!)") end
    end
    if has_other("j_mime") then
        local baron_ready = is_endless or (ds and (ds.kings >= 6 or ds.steel >= 3)) or (env_meta and (env_meta.ante or 1) <= 3)
        if key == "j_baron" then add(baron_ready and 58 or 20, "Baron+Mime exponential!")
        elseif key == "j_blueprint" or key == "j_brainstorm" then add(30, "Copies Mime!")
        elseif key == "j_dna" then add(26, "Copies Steel/Gold cards!")
        elseif key == "j_reserved_parking" then add(28, "Mime retriggers Parking $!")
        elseif key == "j_mime" then add(42, "2nd Mime (exponential!)") end
    end
    if ds and ds.steel >= 4 then
        if key == "j_mime" then add(math.min(42, ds.steel * 7), "Retriggers Steel cards!")
        elseif key == "j_baron" and ds.kings >= 4 then add(24, "Steel King synergy!") end
    end

    -- 2. Photograph + Hanging Chad + Face Retrigger Engine
    if has_other("j_photograph") then
        if key == "j_hanging_chad" then add(44, "Photo+Chad 8x combo!")
        elseif key == "j_sock_and_buskin" then add(is_endless and 56 or 38, "Retriggers Photo face!")
        elseif key == "j_dusk" then add(is_endless and 44 or 28, "Retriggers Photo face!")
        elseif key == "j_blueprint" or key == "j_brainstorm" then add(is_endless and 44 or 26, "Copies Photo/Chad!") end
    end
    if has_other("j_hanging_chad") then
        if key == "j_photograph" then add(46, "Photo+Chad 8x combo!")
        elseif key == "j_triboulet" then add(36, "Chad retriggers Triboulet!")
        elseif key == "j_sock_and_buskin" and is_endless and has_other("j_photograph") then add(24, "Photo+Chad+Sock exponential!")
        elseif key == "j_bloodstone" then add(24, "Chad retriggers Hearts!")
        elseif key == "j_glass" and ds and ds.glass >= 1 then add(22, "Chad+Glass scaling!")
        elseif key == "j_lucky_cat" and ds and ds.lucky >= 1 then add(22, "Chad+Lucky Cat!")
        elseif key == "j_wee" then add(22, "Chad retriggers 2s!") end
    end

    -- 3. Triboulet / Idol / Bloodstone + Retrigger Engine (Flush Five Trillions!)
    if has_other("j_triboulet") then
        if key == "j_sock_and_buskin" then add(58, "Triboulet+Sock exponential!")
        elseif key == "j_dusk" then add(44, "Triboulet+Dusk exponential!")
        elseif key == "j_hanging_chad" then add(36, "Triboulet+Chad!")
        elseif key == "j_blueprint" or key == "j_brainstorm" then add(40, "Copies Triboulet/Sock!")
        elseif key == "j_dna" then add(34, "Copies K/Q for Flush Five!")
        elseif key == "j_invisible" or key == "j_ring_master" then add(30, "Duplicates Triboulet/Sock!")
        elseif key == "j_triboulet" then add(48, "2nd Triboulet!") end
    end
    if has_other("j_idol") then
        local fixed = ds and (ds.max_rank / math.max(1, ds.denom) >= 0.20)
        if fixed or is_endless then
            if key == "j_sock_and_buskin" or key == "j_hack" then add(46, "Idol retrigger engine!")
            elseif key == "j_dusk" then add(38, "Idol+Dusk exponential!")
            elseif key == "j_hanging_chad" then add(30, "Idol+Chad!")
            elseif key == "j_dna" then add(34, "Clones Idol card!")
            elseif key == "j_blueprint" or key == "j_brainstorm" then add(38, "Copies Idol/Retrigger!") end
        end
    end
    if has_other("j_sock_and_buskin") then
        if key == "j_triboulet" then add(54, "Triboulet+Sock exponential!")
        elseif key == "j_photograph" then add(36, "Photo+Sock combo!")
        elseif key == "j_bloodstone" then add(28, "Sock retriggers Heart faces!")
        elseif key == "j_midas_mask" or key == "j_ticket" then add(24, "Sock Gold Face econ!")
        elseif key == "j_idol" and ds and ds.max_rank >= 7 then add(36, "Sock+Idol combo!") end
    end
    if has_other("j_bloodstone") then
        if key == "j_oops" then add(52, "Bloodstone+Oops 100% 1.5x!")
        elseif key == "j_sock_and_buskin" or key == "j_dusk" or key == "j_hack" then add(32, "Retriggers Bloodstone!") end
    end
    if has_other("j_oops") then
        if key == "j_bloodstone" then add(50, "Oops+Bloodstone 100%!")
        elseif key == "j_lucky_cat" then add(32, "Oops doubles Lucky hits!")
        elseif key == "j_reserved_parking" or key == "j_space" then add(20, "Oops doubles triggers!") end
    end

    -- 4. Perkeo + Copy / DNA + Hologram / Midas + Vampire/Ticket / Ceremonial Dagger Fodder
    if has_other("j_perkeo") then
        if key == "j_blueprint" or key == "j_brainstorm" then add(44, "Copies Perkeo (2x Negative!)")
        elseif key == "j_baron" or key == "j_mime" then add(28, "Perkeo Cryptid -> Steel Kings!")
        elseif key == "j_invisible" or key == "j_ring_master" then add(30, "Duplicates Perkeo/BP!") end
    end
    if has_other("j_dna") and key == "j_hologram" then add(34, "DNA feeds Hologram +0.25x/rd!") end
    if has_other("j_hologram") then
        if key == "j_dna" then add(36, "Feeds Hologram +0.25x/rd!")
        elseif key == "j_certificate" or key == "j_marble" then add(26, "Feeds Hologram every blind!") end
    end
    if has_other("j_midas_mask") then
        if key == "j_vampire" then add(40, "Midas+Vampire infinite xMult!")
        elseif key == "j_ticket" then add(42, "Midas+Ticket infinite $!") end
    end
    if has_other("j_vampire") and key == "j_midas_mask" then add(38, "Feeds Vampire every hand!") end
    if has_other("j_ceremonial") and env_meta and (env_meta.free_slots or 0) >= 1 and (env_meta.dollars or 0) >= 18 then
        if key == "j_egg" then add(26, "Scales +$3/rd -> +6 Mult/rd for Dagger!")
        elseif key == "j_riff_raff" then add(24, "Spawns free Dagger food every blind!")
        elseif key == "j_gift" then add(16, "Boosts Dagger sacrifice value!") end
    end

    -- 5. Glass deck + Retrigger synergy & Endless Invisible Joker duplication
    if ds and ds.glass >= 3 then
        if key == "j_hanging_chad" or key == "j_sock_and_buskin" or key == "j_dusk" then
            add(is_endless and 38 or 22, "Retriggers Glass 2x cards!")
        end
    end
    if is_endless and key == "j_invisible" then
        local has_dup_target = by["j_blueprint"] or by["j_brainstorm"] or by["j_baron"] or by["j_mime"]
            or by["j_triboulet"] or by["j_idol"] or by["j_perkeo"] or by["j_sock_and_buskin"] or by["j_photograph"]
        if has_dup_target then add(40, "Duplicates Endless exponential carry!") end
    end

    -- 6. Showman (j_ring_master): huge once we own an exponential / copy Joker and are stable!
    if key == "j_ring_master" then
        local has_s_target = by["j_blueprint"] or by["j_brainstorm"] or by["j_baron"] or by["j_mime"]
            or by["j_triboulet"] or by["j_idol"] or by["j_perkeo"] or by["j_sock_and_buskin"] or by["j_photograph"]
        if has_s_target and (is_endless or (env_meta and (env_meta.ante or 1) >= 5)) then
            add(is_endless and 58 or 24, "Unlocks duplicate Blueprint/Baron/Mime!")
        end
    end

    return math.min(95, bonus), reason
end

-- Inspect actual deck composition once per shop visit so Abandoned, Checkered, Erratic, and
-- heavily deck-fixed runs value every face/suit/rank Joker accurately.
local function compute_deck_stats()
    local ds = {
        size = 0, faces = 0, kings = 0, queens = 0, twos = 0, nines = 0, aces = 0, evens = 0, odds = 0, fibs = 0, hacks = 0,
        glass = 0, steel = 0, gold = 0, lucky = 0, stone = 0, enhanced = 0,
        suits = { Spades = 0, Hearts = 0, Clubs = 0, Diamonds = 0 },
        max_rank = 0, suits_present = 0, black_suits = 0, red_suits = 0,
    }
    local ranks = {}
    for _, c in ipairs((G and G.playing_cards) or {}) do
        ds.size = ds.size + 1
        local eff = c.ability and c.ability.effect
        if eff and eff ~= "" and eff ~= "Base" then
            ds.enhanced = ds.enhanced + 1
            if eff == "Glass Card" then ds.glass = ds.glass + 1
            elseif eff == "Steel Card" then ds.steel = ds.steel + 1
            elseif eff == "Gold Card" then ds.gold = ds.gold + 1
            elseif eff == "Lucky Card" then ds.lucky = ds.lucky + 1
            elseif eff == "Stone Card" then ds.stone = ds.stone + 1 end
        end
        if c.base and eff ~= "Stone Card" then
            local id = c.base.id or 0
            if id >= 11 and id <= 13 then ds.faces = ds.faces + 1 end
            if id == 13 then ds.kings = ds.kings + 1 end
            if id == 12 then ds.queens = ds.queens + 1 end
            if id == 2 then ds.twos = ds.twos + 1 end
            if id == 9 then ds.nines = ds.nines + 1 end
            if id == 14 then ds.aces = ds.aces + 1 end
            if id == 2 or id == 4 or id == 6 or id == 8 or id == 10 then ds.evens = ds.evens + 1 end
            if id == 3 or id == 5 or id == 7 or id == 9 or id == 14 then ds.odds = ds.odds + 1 end
            if id == 2 or id == 3 or id == 5 or id == 8 or id == 14 then ds.fibs = ds.fibs + 1 end
            if id >= 2 and id <= 5 then ds.hacks = ds.hacks + 1 end
            if id > 0 then
                ranks[id] = (ranks[id] or 0) + 1
                if ranks[id] > ds.max_rank then ds.max_rank = ranks[id] end
            end
            if eff == "Wild Card" then
                ds.suits.Spades = ds.suits.Spades + 1
                ds.suits.Hearts = ds.suits.Hearts + 1
                ds.suits.Clubs = ds.suits.Clubs + 1
                ds.suits.Diamonds = ds.suits.Diamonds + 1
            elseif c.base.suit and ds.suits[c.base.suit] then
                ds.suits[c.base.suit] = ds.suits[c.base.suit] + 1
            end
        end
    end
    for s, n in pairs(ds.suits) do
        if n > 0 then
            ds.suits_present = ds.suits_present + 1
            if s == "Spades" or s == "Clubs" then ds.black_suits = ds.black_suits + 1
            else ds.red_suits = ds.red_suits + 1 end
        end
    end
    ds.denom = math.max(1, ds.size)
    ds.face_ratio = ds.faces / ds.denom
    return ds
end

local function strategic_value(card, ante, econ_count, is_owned, pace, env_meta)
    if not card or card.debuff then return -30, "Debuffed" end
    local key = joker_key(card)
    local meta = STRATEGIC_JOKERS[key]
    local val, note = 0, nil
    env_meta = env_meta or {}
    local is_plasma = env_meta.is_plasma
    local no_interest = env_meta.no_interest
    local low_discards = env_meta.low_discards
    local rem_antes = env_meta.rem_antes or math.max(1, 9 - ante)
    local free_slots = env_meta.free_slots or 1
    local has_madness = env_meta.has_madness
    local has_pareidolia = env_meta.has_pareidolia
    local joker_limit = env_meta.joker_limit or 5
    local hand_size = env_meta.hand_size or 8
    local hands_per_rd = env_meta.hands_per_rd or 4
    local dollars = env_meta.dollars or 20
    local stake = env_meta.stake or 1
    local ds = env_meta.deck_stats

    if meta then
        val, note = meta.base, meta.note
        if meta.cat == "econ" then
            if ante <= 3 then
                local early_mult = (stake >= 5 and econ_count == 0) and 1.65
                    or ((hands_per_rd <= 3 and econ_count == 0) and 1.45 or (econ_count == 0 and 1.25 or 0.90))
                val = val * early_mult
                -- Ante 1-2 Elite Econ Priority: never let a plain +4 Mult Joker or Eternal Banner beat
                -- an Ante 1-2 Golden Joker (+$4/rd), Rocket, Mail-In Rebate, To the Moon, or Riff-Raff!
                if ante <= 2 and econ_count == 0 and free_slots >= 2 and not env_meta.all_in
                    and (key == "j_golden" or key == "j_rocket" or key == "j_mail" or key == "j_to_the_moon" or key == "j_riff_raff") then
                    val = val + 48
                end
            elseif ante <= 6 then
                val = val * ((stake >= 5 and econ_count == 0) and 1.30 or (econ_count == 0 and 1.05 or 0.70))
            elseif env_meta.is_endless and ENDLESS_HYPER_ECON[key] and pace == "AHEAD" then
                val = val * (econ_count == 0 and 1.25 or 0.65)
            else
                val = val * 0.30
            end
            if joker_limit <= 4 and ante >= 4 then val = val * 0.60 end -- Painted Deck: 4 slots are precious!
            if pace == "BEHIND" then
                -- Antes 1-4 with 0 econ Jokers (especially Gold Stake & Black Deck!): don't crush early
                -- econ Jokers by 0.25x unless literally all-in against a lethal blind!
                if (ante <= 3 or (stake >= 5 and ante == 4)) and econ_count == 0 and not env_meta.all_in then
                    val = val * 0.90
                else
                    val = val * 0.25
                end
            elseif pace == "ON PACE" then
                val = val * ((ante <= 4 and econ_count == 0) and 0.95 or 0.70)
            end
        elseif meta.cat == "xmult" then
            if ante >= 4 then val = val * 1.20 end
        elseif meta.cat == "mult" or meta.cat == "chips" then
            if ante <= 4 then val = val * 1.15 elseif ante >= 7 then val = val * (env_meta.is_endless and 0.40 or 0.65) end
        elseif meta.cat == "util" then
            -- Non-combat generators (Hallucination/Cartomancer/DNA/Certificate/etc.) don't help survive
            -- a lethal Boss right now; discount them when all-in, late-game, or behind in Ante 4+!
            local combat_util = (key == "j_chicot" or key == "j_luchador" or key == "j_mr_bones"
                or key == "j_four_fingers" or key == "j_shortcut" or key == "j_smeared"
                or key == "j_splash" or key == "j_burnt" or key == "j_oops"
                or (env_meta.is_endless and (key == "j_dna" or key == "j_perkeo" or key == "j_ring_master"
                    or key == "j_troubadour" or key == "j_juggler" or key == "j_turtle_bean" or key == "j_burglar" or key == "j_diet_cola")))
            if not combat_util then
                if env_meta.all_in or ante >= 7 then
                    val = val * 0.30
                elseif pace == "BEHIND" and ante >= 4 then
                    val = val * 0.45
                end
            end
        end

        -- Unscaled slow linear scalers offered late have no time left to catch up:
        -- Ante 5-6 when BEHIND (pure flat +Mult/+Chips scalers), Ante 7-8 (non-Endless), or Ante 10+ (Endless).
        if not is_owned and current_scaling_value(card) < 10 then
            local flat_scaler = (key == "j_green_joker" or key == "j_ride_the_bus" or key == "j_trousers"
                or key == "j_runner" or key == "j_square" or key == "j_wee" or key == "j_castle"
                or key == "j_red_card" or key == "j_flash")
            local xmult_scaler = (key == "j_hologram" or key == "j_constellation" or key == "j_obelisk"
                or key == "j_vampire" or key == "j_lucky_cat" or key == "j_glass" or key == "j_yorick"
                or key == "j_caino")
            if (not env_meta.is_endless and ante >= 7) or (env_meta.is_endless and ante >= 10) then
                if flat_scaler or xmult_scaler then
                    val = val * ((env_meta.is_endless or ante >= 8) and 0.20 or 0.55)
                end
            elseif not env_meta.is_endless and ante >= 5 and flat_scaler and (pace == "BEHIND" or stake >= 5) then
                val = val * 0.42
            end
        end

        -- Plasma Deck: FastSim already models exact (Chips + Mult)^2 / 4 scoring! Apply only a gentle
        -- strategic nudge (don't double-count Chips and hoard Blue Joker/Banner in Ante 5-7!).
        if is_plasma then
            if meta.cat == "chips" then
                if ante <= 2 then val = val * 1.15; note = (note or "Chips") .. " [Plasma]"
                elseif ante >= 5 then val = val * 0.75 end
            elseif meta.cat == "mult" and ante <= 3 then
                val = val * 0.75
            elseif (meta.cat == "xmult" or meta.cat == "copy") and ante >= 4 then
                val = val * 1.25; note = (note or "xMult") .. " [Plasma xMult!]"
            end
        end

        -- Blue Stake+ (-1 discard): Pair/High Card consistency outperforms fragile 5-card-only Jokers
        if low_discards then
            if CONSISTENT_HIGH_STAKE[key] then val = val + CONSISTENT_HIGH_STAKE[key] end
            if FRAGILE_HIGH_STAKE[key] then val = val + FRAGILE_HIGH_STAKE[key] end
        end
    end

    -- Green Deck (no interest): To the Moon does nothing!
    if no_interest and key == "j_to_the_moon" then
        return -15, "No interest on Green Deck"
    end

    -- Black Deck (3 hands, 6 slots): Burglar (+3 hands) & Stencil/Abstract shine!
    if hands_per_rd <= 3 and key == "j_burglar" then
        val = math.max(val, 68); note = "+3 Hands (huge on Black Deck!)"
    end
    if joker_limit >= 6 and (key == "j_abstract" or key == "j_stencil") then
        val = val + 12
    end

    -- Painted Deck (4 Joker slots, 10 hand size): hand-held / large-hand Jokers shine, weak flats hurt
    if hand_size >= 10 then
        if key == "j_baron" or key == "j_mime" or key == "j_shoot_the_moon" or key == "j_blackboard" or key == "j_raised_fist" then
            val = val + 12
        end
    end
    if joker_limit <= 4 and not is_owned and free_slots <= 1 and val < 38 and not (meta and (meta.cat == "xmult" or meta.cat == "copy")) then
        val = val - 12
    end

    -- Zodiac Deck (Tarot + Planet Merchant): Constellation / Fortune Teller / Vampire scale faster
    if env_meta.is_zodiac then
        if key == "j_constellation" then val = val + 12
        elseif key == "j_fortune_teller" then val = val + 10
        elseif key == "j_vampire" or key == "j_flash" then val = val + 6 end
    end

    -- Universal Deck-Composition Scaling (Abandoned, Checkered, Erratic & deck-fixed runs!)
    if ds and ds.size > 0 then
        if FACE_DEP_JOKERS[key] and not has_pareidolia then
            if ds.faces == 0 then
                return -25, "No face cards in deck"
            elseif ds.face_ratio < 0.16 then
                val = val * (ds.face_ratio / 0.23)
            elseif ds.face_ratio > 0.32 then
                val = val * math.min(1.40, ds.face_ratio / 0.23)
            end
        elseif key == "j_ride_the_bus" and ds.faces == 0 and not has_pareidolia then
            val = val + 22; note = "Unbreakable +Mult (0 face cards!)"
        end

        local dep_suit = SUIT_DEP_JOKERS[key]
        if dep_suit then
            local sc = ds.suits[dep_suit] or 0
            if sc == 0 then
                return -25, "No " .. dep_suit .. " in deck"
            else
                local ratio = sc / ds.denom
                val = val * math.max(0.25, math.min(1.85, ratio / 0.25))
            end
        elseif key == "j_flower_pot" and ds.suits_present < 4 then
            return -25, "Deck lacks all 4 suits"
        elseif key == "j_seeing_double" and (ds.suits.Clubs or 0) == 0 then
            return -25, "No Clubs in deck"
        elseif key == "j_smeared" and ds.black_suits <= 1 and ds.red_suits <= 1 then
            return -25, "Already 2-suit deck"
        elseif key == "j_blackboard" then
            local black_r = ((ds.suits.Spades or 0) + (ds.suits.Clubs or 0)) / ds.denom
            if black_r >= 0.50 then val = val + 10 elseif black_r < 0.30 then val = val - 15 end
        elseif key == "j_wee" then
            if ds.twos == 0 then return -20, "No 2s in deck" end
            val = val * math.max(0.4, math.min(1.7, ds.twos / 4))
        elseif key == "j_cloud_9" then
            if ds.nines == 0 then return -15, "No 9s in deck" end
            val = val * math.max(0.3, math.min(1.8, ds.nines / 4))
        elseif key == "j_hack" then
            local hr = ds.hacks / ds.denom
            val = val * math.max(0.3, math.min(1.6, hr / 0.31))
        elseif key == "j_fibonacci" then
            local fr = ds.fibs / ds.denom
            val = val * math.max(0.3, math.min(1.5, fr / 0.38))
        elseif (key == "j_trio" or key == "j_family") and ds.max_rank >= 7 then
            val = val + 16
        elseif key == "j_idol" then
            -- Idol picks a random card from the full deck; only strong when heavily deck-fixed!
            local ratio = ds.max_rank / ds.denom
            if ratio >= 0.25 then val = 72
            elseif ds.max_rank >= 8 then val = 46
            else val = 10; note = "Weak without deck-fixing" end
        elseif key == "j_troubadour" then
            -- Troubadour gives +2 hand size at the cost of -1 hand/round (-25% hands!):
            -- only strong with Baron/Mime/Steel deck or >= 5 hands/rd, terrible on 3-hand Black Deck or normal builds!
            if hands_per_rd <= 3 then
                val = -10; note = "-1 hand hurts 3-hand deck"
            elseif env_meta.has_baron_or_mime and ds and (ds.kings >= 7 or ds.steel >= 4) then
                val = 62; note = "+2 Hand size (huge Baron/Steel mult!)"
            elseif not is_owned and hand_size >= 8 then
                val = 14; note = "+2 Hand size (-1 hand/rd)"
            end
        elseif key == "j_ring_master" then
            -- Showman gives 0 scoring: only buy when genuinely AHEAD with cash to reroll for duplicates!
            if pace ~= "AHEAD" or dollars < 30 then
                val = -8; note = "0 score (only buy when AHEAD & rich)"
            end
        elseif key == "j_baron" then
            if ds.kings == 0 then return -25, "No Kings in deck" end
            if ds.kings >= 6 then val = val + math.min(36, (ds.kings - 4) * 7)
            elseif ante >= 6 and hand_size < 10 and not is_owned and not env_meta.is_endless and not env_meta.has_mime then
                val = math.min(val, 24)
            end
        elseif key == "j_glass" then
            local cur_xm = tonumber(card.ability and card.ability.x_mult) or 1
            if cur_xm <= 1.05 and ds.glass == 0 then
                val = (ante >= 6) and 14 or 36
                note = "Needs Glass cards to scale"
            elseif ds.glass >= 2 then
                val = val + math.min(24, ds.glass * 6)
            end
        elseif key == "j_steel_joker" then
            if ds.steel == 0 then
                val = (ante >= 5) and 8 or 20
                note = "0 Steel cards in deck"
            else
                val = 26 + math.min(54, ds.steel * 12)
            end
        elseif key == "j_lucky_cat" then
            local cur_xm = tonumber(card.ability and card.ability.x_mult) or 1
            if cur_xm <= 1.05 and ds.lucky == 0 then
                val = (ante >= 5) and 10 or 26
                note = "Needs Lucky cards to scale"
            elseif ds.lucky >= 2 then
                val = val + math.min(24, ds.lucky * 6)
            end
        elseif key == "j_vampire" then
            local cur_xm = tonumber(card.ability and card.ability.x_mult) or 1
            if cur_xm <= 1.05 and ds.enhanced <= 1 and not env_meta.has_midas then
                val = (ante >= 5) and 14 or 30; note = "Too few enhanced cards to feed Vampire"
            elseif ds.enhanced >= 6 then
                val = val + math.min(24, (ds.enhanced - 4) * 3)
            end
        elseif key == "j_ticket" then
            if ds.gold == 0 then val = 10; note = "0 Gold cards in deck"
            else val = math.min(78, 30 + ds.gold * 12) end
        elseif key == "j_erosion" then
            local missing_c = math.max(0, 52 - ds.size)
            if missing_c == 0 and ante >= 4 then val = 10
            elseif missing_c >= 4 then val = math.min(72, 26 + missing_c * 4) end
        elseif key == "j_ancient" then
            -- Ancient Joker rotates to a random suit every round: unreliable on 4-suit decks with
            -- low discards or 3 hands (Black Deck / Blue Stake+); shines mainly on Checkered/Smeared/2-suit decks!
            if not env_meta.is_endless and ds.suits_present >= 4 then
                val = math.min(val, 22)
                if low_discards or hands_per_rd <= 3 then
                    val = val - 14; note = "Random suit unreliable with low hands/discards"
                end
            end
        elseif key == "j_caino" and is_owned and ante >= 5 then
            local cx = tonumber(card.ability and card.ability.caino_xmult) or 1
            if cx <= 1.1 then
                val = math.min(val, 28); note = "Unscaled 1x Canio (needs destroyed faces)"
            end
        end
    end

    if key == "j_baseball" then
        local uc = env_meta.uncommon_count or 0
        if uc == 0 then val = (ante >= 5) and 12 or 26
        elseif uc >= 2 then val = 55 + math.min(35, (uc - 1) * 18) end
    elseif key == "j_stencil" then
        -- Joker Stencil gives 1x per empty slot (counting itself): with no empty slots it is 1x (dead!)
        local eff_x = is_owned and (1 + math.max(0, free_slots)) or math.max(1, free_slots)
        if eff_x <= 1 then
            val = -10; note = "1x (no empty Joker slots)"
        else
            val = math.max(val, 22 + eff_x * 16)
        end
    elseif key == "j_oops" then
        local has_prob = env_meta.has_prob_synergy or (ds and ((ds.lucky or 0) >= 3 or (ds.glass or 0) >= 2))
        if has_prob then val = 58 else val = 12; note = "Needs Lucky/Bloodstone/Space synergy" end
    elseif key == "j_ramen" and env_meta.has_yorick then
        val = val - 25; note = "Clashes with Yorick discards"
    elseif key == "j_flash" and not is_owned and current_scaling_value(card) == 0 and dollars < 16 and econ_count == 0 and ante <= 3 then
        val = val - 38; note = "0 Mult now (needs cash to reroll)"
    elseif key == "j_red_card" and not is_owned and current_scaling_value(card) == 0 and dollars < 16 and econ_count == 0 and ante <= 3 then
        val = val - 34; note = "0 Mult now (needs cash to skip packs)"
    elseif not is_owned and SCORED_FACE_JOKERS[key] and (env_meta.bus_mult or -1) >= 0 then
        val = val - ((env_meta.bus_mult >= 8) and 48 or 34); note = "Clashes with Ride the Bus!"
    elseif not is_owned and key == "j_ride_the_bus" and env_meta.has_scored_face_carry then
        val = val - 30; note = "Clashes with face-card build"
    end

    if key == "j_drivers_license" then
        local enhanced = (ds and ds.enhanced) or 0
        if not ds then
            for _, pc in ipairs((G and G.playing_cards) or {}) do
                local eff = pc.ability and pc.ability.effect
                if eff and eff ~= "" and eff ~= "Base" then enhanced = enhanced + 1 end
            end
        end
        val = (enhanced >= 16) and 75 or (10 + 3 * enhanced)
        note = (enhanced >= 16) and "3x Mult (16+ enhanced cards)" or string.format("3x only at 16 enhanced cards (%d now)", enhanced)
    end

    if card.edition then
        local is_rental_card = card.ability and card.ability.rental
        if card.edition.negative then
            val = val + (is_rental_card and 8 or 32)
            note = note and (note .. " (Neg)") or "Negative (+1 slot)"
        elseif card.edition.polychrome then val = val + 35; note = note and (note .. " (Poly)") or "Polychrome 1.5x"
        elseif card.edition.holo then val = val + ((is_plasma and ante <= 5) and 10 or 18); note = note and (note .. " (Holo)") or "Holographic +10 Mult"
        elseif card.edition.foil then val = val + ((is_plasma and ante <= 5) and 28 or 12); note = note and (note .. " (Foil)") or "Foil +50 Chips" end
    end

    if card.ability then
        if card.ability.perishable then
            local left = tonumber(card.ability.perish_tally) or 5
            if left <= 0 then return -40, "Expired Perishable"
            elseif not is_owned then
                -- project_joker already models Perishable expiry in forward clear_points! Don't double-penalize
                -- strong 5-round Perishable bridges (especially Econ or Ante 1-3 scoring/Ante 6+ finishers).
                local is_econ_p = meta and meta.cat == "econ"
                val = val * ((ante >= 6 or is_econ_p) and 0.82 or (ante <= 3 and 0.72 or 0.60))
            elseif left <= 1 then
                -- About to expire next round: encourage swapping it out cleanly!
                val = val * 0.25
            else
                val = val * (0.40 + 0.12 * math.min(5, left))
            end
        end
        local TRUE_PERM_SCALERS = {
            j_green_joker = true, j_ride_the_bus = true, j_trousers = true, j_square = true,
            j_wee = true, j_runner = true, j_burnt = true, j_castle = true, j_supernova = true,
            j_bull = true, j_hanging_chad = true, j_sock_and_buskin = true, j_mime = true,
            j_dusk = true, j_hack = true, j_trading = true,
        }
        local ETERNAL_ZERO_SCORE_TRAP = {
            j_juggler = true, j_drunkard = true, j_chaos = true, j_credit_card = true,
            j_cartomancer = true, j_hallucination = true, j_8_ball = true, j_splash = true,
            j_matador = true, j_seance = true, j_diet_cola = true, j_luchador = true,
            j_mr_bones = true, j_turtle_bean = true, j_popcorn = true, j_ice_cream = true,
            j_selzer = true, j_ring_master = true, j_invisible = true,
        }
        local perm_carry = (meta and (meta.cat == "xmult" or meta.cat == "copy"))
            or TRUE_PERM_SCALERS[key] == true
            or (card.edition and card.edition.polychrome)
        local is_xmult_rental_carry = (meta and (meta.cat == "xmult" or meta.cat == "copy"))
            or (card.edition and card.edition.polychrome)
            or key == "j_hanging_chad" or key == "j_sock_and_buskin" or key == "j_mime" or key == "j_dusk"
        if card.ability.rental then
            -- Gold Stake Rental (-$3/rd): true multi-round cost is -$3/rd + lost interest!
            -- CRITICAL EXCEPTION: $1 Rental xMult/Copy carries (Card Sharp, Cavendish, Blackboard, Blueprint,
            -- Hologram, Constellation, Photograph, Trio/Order/Family, Ramen, etc.) in Ante 3+ are the BEST
            -- deals on Gold Stake — never reject a $1 3x carry like a Rental Jolly Joker!
            local rent_pen
            if HIGH_ECON_RENTAL_OK[key] then
                rent_pen = 16
            elseif is_xmult_rental_carry and (ante >= 3 or key == "j_blueprint" or key == "j_brainstorm" or key == "j_photograph") then
                rent_pen = card.ability.eternal and ((dollars >= 10) and 38 or 55) or 18
            elseif card.ability.eternal then
                rent_pen = (perm_carry and dollars >= 18) and 75 or 200
            else
                local emergency_boss = env_meta.before_boss and env_meta.boss_clear_p and env_meta.boss_clear_p < 0.45 and (env_meta.rental_count or 0) == 0
                if emergency_boss then
                    rent_pen = 28 -- Allow 1-round $1 rental to survive a lethal Boss (sell right after!)
                elseif meta then
                    rent_pen = (dollars >= 18) and 40 or 62
                else
                    rent_pen = (dollars >= 18) and 50 or 78
                end
            end
            if not is_owned and not HIGH_ECON_RENTAL_OK[key] then
                local rc = env_meta.rental_count or 0
                local stack_mult = (is_xmult_rental_carry and ante >= 3) and 35 or 95
                if rc >= 1 then rent_pen = rent_pen + rc * stack_mult end
                if dollars <= 4 and not (is_xmult_rental_carry and ante >= 4) then rent_pen = rent_pen + 45 end
            end
            val = val - rent_pen
        end
        if card.ability.eternal and not is_owned then
            local ej = env_meta.eternal_junk_count or 0
            if has_madness then
                val = val + 12
            elseif perm_carry then
                val = val - 4
            elseif ETERNAL_ZERO_SCORE_TRAP[key] then
                val = val - 135 -- NEVER permanently lock a 0-score utility or food Joker!
            elseif meta and meta.cat == "econ" and econ_count == 0 and ej == 0 and ante <= 2 and free_slots >= 3 then
                val = val - 24 -- Allow at most 1 early Eternal Econ if 3+ slots remain
            elseif ej == 0 and ante <= 2 and free_slots >= 3 then
                val = val - 38 -- Allow at most 1 Eternal early scoring bridge in Ante 1-2
            else
                val = val - (75 + ej * 45 + (free_slots <= 1 and 35 or 0))
            end
        end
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

-- Evaluate a lineup on precomputed benchmark samples using FastSim (50x faster!).
-- When `recompute_plays` is true (evaluating a candidate lineup that adds a new Joker), re-select
-- the best play on each sample hand using the new lineup's Joker info so build-defining Jokers
-- (Shortcut, Four Fingers, Smeared, Baron, Trousers, Runner, The Order/Tribe, etc.) are judged on
-- the plays they actually enable rather than plays chosen for the old lineup.
local function evaluate_lineup_fast(Engine, samples, lineup, recompute_plays)
    if #samples == 0 then return 0 end
    local env_cache = Engine.fast_sim and Engine.fast_sim.make_env(lineup, nil, true) or nil
    local card_cache = {}
    local linfo = recompute_plays and Engine.get_joker_info(lineup) or nil
    local total = 0
    for _, smp in ipairs(samples) do
        local best_ev = 0
        if recompute_plays and Engine.fast_sim and Engine.find_best_play then
            local r = Engine.find_best_play(smp.hand, lineup, true, linfo, nil, nil, nil, true, true, env_cache, card_cache)
            if r and r.ev > best_ev then best_ev = r.ev end
        else
            for _, play_cards in ipairs(smp.plays) do
                local r = Engine.fast_sim
                    and Engine.simulate_fast(play_cards, smp.hand, lineup, false, nil, true, env_cache, card_cache)
                    or Engine.simulate(play_cards, smp.hand, lineup, false, nil, true)
                if r and r.ev > best_ev then best_ev = r.ev end
            end
        end
        total = total + best_ev
    end
    return total / #samples
end

-- Endless-mode high-ceiling Joker bonuses (exponential retrigger / deck-copy / Perkeo scaling)
local ENDLESS_JOKER_BONUS = {
    j_baron = 46, j_mime = 44, j_blueprint = 42, j_brainstorm = 42,
    j_perkeo = 56, j_triboulet = 48, j_idol = 42, j_sock_and_buskin = 40,
    j_dna = 34, j_dusk = 30, j_hanging_chad = 24, j_invisible = 34,
    j_ring_master = 32, j_oops = 22, j_photograph = 20, j_hack = 24,
    j_bloodstone = 20, j_turtle_bean = 14, j_juggler = 14, j_troubadour = 18,
    j_burglar = 16, j_diet_cola = 14, j_mail = 14, j_ticket = 12,
}

-- Jokers that grow (or shrink) as a run goes on, with a rough expected change per ante of ordinary
-- play. Note: Campfire resets to 1x after every Boss Blind, so it must NOT be projected permanently!
local SCALING_PER_ANTE = {
    j_green_joker = { mult = 3 }, j_ride_the_bus = { mult = 3 }, j_trousers = { mult = 4 }, j_red_card = { mult = 1.5 },
    j_flash = { mult = 4 }, j_fortune_teller = { mult = 1.5 }, j_ceremonial = { mult = 3 },
    j_popcorn = { mult = -12 },
    j_runner = { chips = 20 }, j_square = { chips = 10 }, j_wee = { chips = 16 }, j_castle = { chips = 9 },
    j_ice_cream = { chips = -25 },
    j_constellation = { x = 0.28 }, j_hologram = { x = 0.36 }, j_obelisk = { x = 0.36 }, j_lucky_cat = { x = 0.12 },
    j_vampire = { x = 0.05 }, j_caino = { x = 0.55 },
    j_yorick = { x = 1.10 }, j_throwback = { x = 0.15 }, j_ramen = { x = -0.15 }, j_glass = { x = 0.12 },
}

-- Build-aware growth adjustment for a scaling Joker
local function build_scaling_delta(key, g, build_ctx)
    if not g or not build_ctx then return g end
    local mult, chips, x = g.mult, g.chips, g.x
    local ph = build_ctx.primary_hand
    if key == "j_constellation" then
        x = (build_ctx.planet_engine and 0.42 or 0.28)
    elseif key == "j_hologram" then
        x = (build_ctx.card_adder and 0.58 or 0.36)
    elseif key == "j_yorick" then
        x = build_ctx.low_discards and 0.75 or ((build_ctx.high_hand_size or (build_ctx.discards or 3) >= 4) and 1.45 or 1.10)
    elseif key == "j_caino" then
        x = ((build_ctx.faces or 12) > 0) and 0.55 or 0
    elseif key == "j_runner" then
        chips = (ph == "Straight" or build_ctx.has_shortcut or build_ctx.has_four_fingers) and 28 or 12
    elseif key == "j_trousers" then
        mult = (ph == "Two Pair" or ph == "Full House") and 6 or 3
    elseif key == "j_vampire" then
        -- Vampire without Midas Mask or enhanced cards scales very slowly (and strips enhancements!)
        x = (build_ctx.has_midas or (build_ctx.enhanced_cards or 0) >= 8) and 0.24 or 0.05
    elseif key == "j_fortune_teller" then
        mult = (build_ctx.tarot_engine and 3.5 or 1.2)
    elseif key == "j_green_joker" or key == "j_ride_the_bus" then
        mult = (ph == "Pair" or ph == "High Card") and 4 or 2.5
    elseif key == "j_square" then
        chips = (ph == "Pair" or ph == "High Card" or ph == "Two Pair") and 12 or 6
    elseif key == "j_flash" then
        mult = (build_ctx.has_econ or (build_ctx.dollars or 0) >= 22) and 4 or ((build_ctx.dollars or 0) >= 14 and 2.2 or 1.0)
    elseif key == "j_red_card" then
        mult = (build_ctx.has_econ or (build_ctx.dollars or 0) >= 20) and 2.0 or 0.7
    end
    return { mult = mult, chips = chips, x = x }
end

-- The same Joker `antes` antes from now (a read-through copy; the real card is not touched).
-- Also models Perishable expiry and temporary food Jokers (Seltzer / Turtle Bean)!
local function project_joker(j, antes, build_ctx, skip_fresh_perish)
    if antes <= 0 then return j end
    local ab = j.ability or {}
    if ab.perishable then
        local left = tonumber(ab.perish_tally) or 5
        -- A fresh 5-round Perishable bought in Ante 6-7 lasts through Ante 8 Boss (with normal pace/1 skip),
        -- and in Ante 1-5 is bought as a 1-2 ante bridge (strategic_value already discounts it; don't let
        -- Ante-8 s_end debuffing crush every Perishable swap via loss_mult=4!).
        if not (skip_fresh_perish and left >= 5) then
            local thresh = (left >= 5 and build_ctx and (build_ctx.ante or 1) >= 6) and (antes * 3 - 2) or (antes * 3 - 1)
            if left <= thresh then
                return setmetatable({ debuff = true }, { __index = j })
            end
        end
    end
    local key = joker_key_of(j)
    if key == "j_selzer" then
        local left = tonumber(ab.extra) or 10
        if left <= antes * 8 then
            return setmetatable({ debuff = true }, { __index = j })
        end
    elseif key == "j_turtle_bean" then
        local h = (type(ab.extra) == "table" and tonumber(ab.extra.h_size)) or 5
        if h <= antes * 3 then
            return setmetatable({ debuff = true }, { __index = j })
        end
    end
    local g = build_scaling_delta(key, SCALING_PER_ANTE[key], build_ctx)
    if not g then return j end
    local nab = setmetatable({}, { __index = ab })
    if g.mult then nab.mult = math.max(0, (tonumber(ab.mult) or 0) + g.mult * antes) end
    if g.x then
        if key == "j_caino" then
            nab.caino_xmult = math.max(1, (tonumber(ab.caino_xmult) or 1) + g.x * antes)
        else
            nab.x_mult = math.max(1, (tonumber(ab.x_mult) or 1) + g.x * antes)
        end
    end
    if g.chips and type(ab.extra) == "table" then
        nab.extra = setmetatable({ chips = math.max(0, (tonumber(ab.extra.chips) or 0) + g.chips * antes) }, { __index = ab.extra })
    end
    return setmetatable({ ability = nab }, { __index = j })
end

local function project_lineup(lineup, antes, build_ctx, skip_fresh_perish)
    local out, changed = {}, false
    for i, j in ipairs(lineup) do
        out[i] = project_joker(j, antes, build_ctx, skip_fresh_perish)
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
    local ante_scaling = (G.GAME and G.GAME.starting_params and tonumber(G.GAME.starting_params.ante_scaling)) or 1
    local base_ante_chips = (type(get_blind_amount) == "function") and tonumber(get_blind_amount(ante)) or (300 * (2 ^ math.max(0, ante - 1)))
    local boss_target = math.max(300, (base_ante_chips or 300) * boss_mult * ante_scaling)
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
    if G and G.GAME and G.GAME.modifiers and G.GAME.modifiers.no_interest then return 0 end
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
local IMMEDIATE_SURVIVAL_VOUCHERS = {
    v_grabber = true, v_nacho_tong = true, v_paint_brush = true, v_palette = true,
    v_wasteful = true, v_recyclomancy = true, v_antimatter = true,
    v_retcon = true, v_hieroglyph = true,
}

-- Evaluate Shop Booster Packs, Vouchers, and Shop Planets/Tarots on the same scale as Shop Jokers
local function evaluate_non_joker_shop_items(Engine, PackAdvisor, dollars, bankrupt_at, ante, free_slots, jinfo, save_penalty, level_points, shop_ctx)
    save_penalty = save_penalty or function() return 0 end
    shop_ctx = shop_ctx or {}
    local tune = Engine.get_config and Engine.get_config() or {}
    local pack_scale = tonumber(tune.pack_scale) or 1
    if not PackAdvisor then return nil end
    local prof = PackAdvisor.get_build_profile(Engine)
    local best = nil
    local kc_status = shop_ctx.kc_status
    local boss_clear_p = shop_ctx.boss_clear_p
    local next_blind_p = shop_ctx.next_blind_p
    local missing_xmult = shop_ctx.missing_xmult
    local no_interest = shop_ctx.no_interest
    local all_in = shop_ctx.all_in
    local before_boss = shop_ctx.before_boss
    local low_income_deck = shop_ctx.low_income_deck == true
    local stake = shop_ctx.stake or 1
    local int_cap_eff = shop_ctx.int_cap or 25
    local n_owned_jokers = #(G.jokers and G.jokers.cards or {})
    -- Interest-First Luxury Gate: stops non-essential $3 Tarots / $4-$6 Packs / $10 Vouchers from
    -- draining cash below interest thresholds in Antes 1-5 (THE #1 cause of Gold Stake, Black Deck,
    -- and White Stake mid-game starvation!). Never blocks Hermit/Temperance/Immolate, free items,
    -- early Buffoon Packs for empty slots, or survival when next blind / Boss is actually at risk!
    local function low_econ_drain_pen(cost, discount)
        if no_interest or all_in or cost <= 0 then return 0 end
        local after = dollars - cost
        local pen = 0
        if low_income_deck then
            if ante <= 2 and n_owned_jokers <= 1 then
                pen = 0 -- Must survive Ante 1-2 on 3-hand Black Deck before banking $20!
            else
                local lux_floor = (ante <= 4) and math.min(int_cap_eff, 20) or math.min(int_cap_eff, 10)
                if after < 5 then
                    pen = 30 + math.max(0, lux_floor - after) * 1.8
                elseif after < 10 and ante <= 4 then
                    pen = 18 + math.max(0, lux_floor - after) * 1.5
                elseif after < lux_floor then
                    pen = (lux_floor - after) * 1.3
                end
            end
        elseif stake >= 5 then
            -- Gold/Orange/Purple/Blue Stake "$25 Interest Sprint":
            -- When we already have at least 1 Joker and are SAFE for the next blind (and Boss if pre-Boss),
            -- sprint to $25 (+$5/rd interest = +$75 over a run!) instead of bleeding $4-$6 packs every shop
            -- down to $0-$5. Whenever the next blind or Boss is threatened (<72%), penalty drops to 0!
            local safe_next = (not next_blind_p or next_blind_p >= 0.72)
                and (not before_boss or not boss_clear_p or boss_clear_p >= 0.72)
            if ante <= 5 and n_owned_jokers >= 1 and safe_next then
                local lux_floor = math.min(int_cap_eff, 25)
                if after < 10 then
                    pen = 24 + math.max(0, lux_floor - after) * 1.4
                elseif after < lux_floor then
                    pen = (lux_floor - after) * 1.1
                end
            elseif after < 5 and ante <= 2 then
                pen = 14
            end
        end
        if discount and after >= 5 then pen = pen * discount end
        return pen
    end

    local function consider(rec)
        if not best or rec.net_val > best.net_val then best = rec end
    end
    -- Endless Luxury Gate: protect Ante 1-6 survival & Joker core! Only apply Endless deck-fixing
    -- & luxury voucher boosts once stabilized (Ante 7+ with xMult, OR Ante 5+ AHEAD with cash >= $22,
    -- OR Ante 7+ crushing Ante 8 with >=95% Boss clear so continuing into Endless starts with a strong deck!).
    local crushing_ante8 = (ante >= 7 and kc_status == "AHEAD" and boss_clear_p and boss_clear_p >= 0.95 and (shop_ctx.xmult_owned or 0) >= 2 and dollars >= 25)
    local endless_luxury = (not all_in) and (
        crushing_ante8
        or (shop_ctx.is_endless and ((ante >= 7 and not missing_xmult) or (kc_status == "AHEAD" and ante >= 5 and dollars >= 22)))
    )

    -- 1. Shop Planets, Tarots & Spectrals (Ghost Deck!) inside G.shop_jokers.cards
    if G.shop_jokers and G.shop_jokers.cards then
        for _, c in ipairs(G.shop_jokers.cards) do
            if c.facing ~= "back" and c.ability and (c.ability.set == "Planet" or c.ability.set == "Tarot" or c.ability.set == "Spectral") then
                local cost = tonumber(c.cost) or 0
                if dollars - cost >= bankrupt_at then
                    local int_loss = interest_penalty(dollars, cost)
                    local key = joker_key(c)
                    local is_clutch = (key == "c_justice" and before_boss and boss_clear_p and boss_clear_p < 0.60)
                    local is_seal_spec = (key == "c_trance" or key == "c_deja_vu")
                    local is_const_pl = (c.ability.set == "Planet" and prof.has_constellation)
                    local drain_p = is_clutch and 0 or low_econ_drain_pen(cost, (is_seal_spec or is_const_pl) and 0.5 or nil)
                    local cost_pen = cost * 2.2 + int_loss * 7.5 + save_penalty(cost) + drain_p
                    local val, note = 0, nil

                    if c.ability.set == "Planet" then
                        local ht = c.ability.consumeable and c.ability.consumeable.hand_type
                        if ht then
                            local hs = prof.hand_scores[ht] or 0
                            local is_main = (ht == prof.primary_hand)
                            local photochad_pl = (is_main and jinfo.by_key["j_photograph"] and jinfo.by_key["j_hanging_chad"]) and 10 or 0
                            local obs_bonus = (is_main and G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_observatory and prof.free_cons_slots > 0) and 40 or 0
                            local base_pv = (is_main and 42 or math.min(28, hs * 0.6)) + (prof.has_constellation and 32 or 0) + photochad_pl + obs_bonus
                            val = base_pv
                            if level_points then
                                -- Never let a 100%-clear current boss zero out long-term main-hand Planet scaling!
                                local sim_pv = level_points(ht) + (is_main and 16 or 0) + (prof.has_constellation and 32 or 0) + obs_bonus
                                val = math.max(base_pv, sim_pv)
                            end
                            if cost == 0 then val = val + 30; cost_pen = 0 end -- Astronomer free Planet!
                            note = "Upgrade " .. ht .. (prof.has_constellation and " (+0.1x)" or (obs_bonus > 0 and " (1.5x Observatory!)" or ""))
                        end
                    elseif c.ability.set == "Spectral" then
                        -- Ghost Deck Shop Spectrals!
                        local can_instant = (key == "c_ectoplasm" or key == "c_ankh" or key == "c_hex" or key == "c_wraith")
                        if prof.free_cons_slots > 0 or can_instant then
                            if key == "c_immolate" and prof.free_cons_slots > 0 then
                                -- +$20 & thins 5 cards (massively net-positive!)
                                val = 78 + (jinfo.by_key["j_erosion"] and 25 or 0) + (endless_luxury and 16 or 0)
                                cost_pen = 0
                                note = "+$20 & thins 5 cards (Ghost Shop!)"
                            elseif key == "c_trance" and prof.free_cons_slots > 0 then
                                val = (ante <= 6 and 76 or 52); cost_pen = cost * 2.0 + int_loss * 5; note = "Blue Seal (free Planet every round!)"
                            elseif key == "c_deja_vu" and prof.free_cons_slots > 0 then
                                val = 74 + (endless_luxury and 26 or 0); cost_pen = cost * 2.0 + int_loss * 5; note = "Red Seal (retriggers best card!)"
                            elseif key == "c_medium" and prof.free_cons_slots > 0 then
                                val = 54; note = "Purple Seal (free Tarot on discard)"
                            elseif key == "c_talisman" and prof.free_cons_slots > 0 then
                                val = 48; note = "Gold Seal (+$3 when played)"
                            elseif key == "c_cryptid" and prof.free_cons_slots > 0 then
                                val = 60 + (prof.has_hologram and 35 or 0) + (endless_luxury and 28 or 0) + (jinfo.by_key["j_perkeo"] and 45 or 0)
                                note = "Create 2 copies of best card"
                            elseif key == "c_aura" and prof.free_cons_slots > 0 then
                                val = 56 + (endless_luxury and 14 or 0); note = "Add Foil/Holo/Polychrome to a card"
                            elseif key == "c_ectoplasm" and prof.uneditioned_jokers > 0 and ((G.hand and G.hand.config and G.hand.config.card_limit) or 8) >= 8 then
                                val = (free_slots <= 0 and 68 or 48) + (endless_luxury and 20 or 0); note = "Negative Joker (+1 slot, -1 hand size)"
                            elseif key == "c_hex" and prof.non_eternal_jokers <= 1 and #(G.jokers and G.jokers.cards or {}) >= 1 and prof.uneditioned_jokers > 0 then
                                val = 72; cost_pen = cost * 2.0; note = "Safe Polychrome 1.5x on solo Joker!"
                            elseif key == "c_ankh" and prof.non_eternal_jokers <= 1 and #(G.jokers and G.jokers.cards or {}) >= 1 and free_slots > 0 then
                                val = 74; cost_pen = cost * 2.0; note = "Safe duplicate of solo Joker!"
                            elseif key == "c_wraith" and free_slots > 0 and dollars <= 6 then
                                val = 58; cost_pen = cost * 1.5; note = "Cheap Rare Joker ($0 left)"
                            elseif (key == "c_familiar" or key == "c_grim" or key == "c_incantation") and prof.has_hologram and prof.free_cons_slots > 0 then
                                val = 64; note = "Hologram fuel (+enhanced cards)"
                            end
                        end
                    elseif prof.free_cons_slots <= 0 and key ~= "c_hermit" and key ~= "c_temperance" then
                        -- No free consumable slot: a Tarot that needs hand targets cannot be bought
                        -- (Hermit and Temperance can still be bought and used on the spot)
                        val = 0
                    else
                        -- Shop Tarot (Hermit/Temperance with positive profit strictly dominate buying first!)
                        if key == "c_hermit" then
                            local profit = math.min(20, math.max(0, dollars - cost)) - cost
                            if profit > 0 then
                                val = 500 + profit * 5.2
                                cost_pen = 0
                                note = "Instant +$" .. profit .. " net profit (use first!)"
                            end
                        elseif key == "c_temperance" then
                            local profit = math.min(50, prof.total_joker_sell) - cost
                            if profit > 0 then
                                val = 500 + profit * 4.8
                                cost_pen = 0
                                note = "Instant +$" .. profit .. " net profit (use first!)"
                            end
                        elseif key == "c_death" then
                            val = 46 + (endless_luxury and 22 or 0); note = "Copy strongest card in hand"
                        elseif key == "c_hanged_man" then
                            val = 42 + (jinfo.by_key["j_erosion"] and 18 or 0) + (jinfo.by_key["j_caino"] and 32 or 0) + (endless_luxury and 20 or 0); note = "Destroy 2 weak cards"
                        elseif key == "c_justice" then
                            local glass_synergy = (jinfo.by_key["j_triboulet"] or jinfo.by_key["j_idol"]
                                or jinfo.by_key["j_sock_and_buskin"] or jinfo.by_key["j_dusk"]
                                or (jinfo.by_key["j_photograph"] and jinfo.by_key["j_hanging_chad"])) and 22 or 0
                            local endless_glass = (shop_ctx.is_endless and (glass_synergy > 0 or ante >= 6)) and 26 or (endless_luxury and 18 or 0)
                            val = 44 + glass_synergy + ((boss_clear_p and boss_clear_p < 0.75) and 14 or 0) + endless_glass
                            if before_boss and boss_clear_p and boss_clear_p < 0.55 then
                                cost_pen = cost * 2.0 -- Clutch Glass before lethal Boss!
                            end
                            note = "Glass 2x Mult (clutch save!)"
                        elseif key == "c_chariot" then
                            local endless_steel = (shop_ctx.is_endless and (jinfo.has_baron or jinfo.has_mime)) and 32 or (endless_luxury and 14 or 0)
                            val = 40 + (jinfo.has_baron and 28 or 0) + (jinfo.has_mime and 24 or 0) + endless_steel; note = "Steel 1.5x held"
                        elseif key == "c_strength" and (jinfo.has_baron or jinfo.by_key["j_triboulet"] or endless_luxury) then
                            val = (jinfo.has_baron or jinfo.by_key["j_triboulet"]) and (shop_ctx.is_endless and 56 or 44) or 28; note = "Rank +1 -> Kings/Queens"
                        elseif key == "c_fool" then
                            local last = G.GAME and G.GAME.last_tarot_planet
                            if last == "c_hermit" or last == "c_temperance" or last == "c_death"
                                or (endless_luxury and (last == "c_hanged_man" or last == "c_chariot" or last == "c_justice")) then
                                val = 54 + (endless_luxury and 14 or 0); note = "Copies last strong Tarot!"
                            end
                        end
                        if prof.has_fortune_teller and val > 0 then val = val + 8 end
                    end

                    -- Active Campfire Fuel: buy cheap $1-$3 consumables to sell (+0.25x each!) before hard Boss or in Endless!
                    local camp_j = jinfo.by_key["j_campfire"]
                    if camp_j and not camp_j.debuff and cost <= 3
                        and (c.ability.set == "Planet" or (c.ability.set == "Tarot" and prof.free_cons_slots > 0))
                        and (all_in or (before_boss and (not boss_clear_p or boss_clear_p < 0.85)) or (shop_ctx.is_endless and ante >= 8 and dollars >= 30))
                        and (dollars - cost >= (all_in and 0 or 12)) then
                        local camp_x = tonumber(camp_j.ability and camp_j.ability.x_mult) or 1
                        if camp_x < 6.0 and val < 36 then
                            val = math.max(val, 36)
                            cost_pen = cost * 1.5
                            note = "Campfire fuel (+0.25x on sell!)"
                        end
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
        local desperate = boss_clear_p and boss_clear_p < 0.55
        for _, c in ipairs(G.shop_booster.cards) do
            if c.facing ~= "back" then
                local cost = tonumber(c.cost) or 0
                if dollars - cost >= bankrupt_at then
                    local key = joker_key(c)
                    local int_loss = interest_penalty(dollars, cost)
                    local is_buffoon = key:find("buffoon") ~= nil
                    local pack_disc = ((key:find("celestial") and (prof.has_constellation or stake >= 5)) or (key:find("standard") and prof.has_hologram)) and 0.5 or nil
                    local buffoon_drain = 0
                    if is_buffoon and not no_interest and not all_in and cost > 0 then
                        if free_slots <= 0 then
                            buffoon_drain = low_econ_drain_pen(cost)
                        elseif (stake >= 5 or low_income_deck) and n_owned_jokers >= 2 and (dollars - cost) < 5 then
                            buffoon_drain = 14
                        end
                    end
                    local cost_pen = cost * 2.0 + int_loss * 7.5 + save_penalty(cost) + (is_buffoon and buffoon_drain or low_econ_drain_pen(cost, pack_disc))
                    local val, note = 0, nil
                    local is_mega = key:find("mega") ~= nil
                    local is_jumbo = key:find("jumbo") ~= nil
                    local size_bonus = is_mega and 14 or (is_jumbo and 7 or 0)

                    if is_buffoon then
                        -- Open Buffoon Packs eagerly when slots are open OR when hunting xMult in Ante 3+
                        val = (free_slots > 0 and (ante <= 3 and 60 or 48) or (missing_xmult and ante >= 3 and 38 or 24)) + size_bonus
                        note = free_slots > 0 and "Fill open Joker slot" or (missing_xmult and "Hunt xMult Joker" or "Hunt upgrade Joker")
                    elseif key:find("celestial") then
                        local photochad_cel = (jinfo.by_key["j_photograph"] and jinfo.by_key["j_hanging_chad"]) and 10 or 0
                        -- Sticker-immune hand leveling is crucial on Purple/Orange/Gold Stake (Ante 3+)!
                        local high_stake_cel = (stake >= 6 and ante >= 3) and 8 or 0
                        val = (desperate and 32 or 38) + size_bonus + photochad_cel + high_stake_cel
                            + (prof.has_constellation and 28 or 0)
                            + ((G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_telescope) and 24 or 0)
                        if cost == 0 then val = val + 30; cost_pen = 0 end
                        note = "Level up " .. prof.primary_hand
                    elseif key:find("arcana") then
                        local endless_arc = (shop_ctx.is_endless and ante >= 6 and dollars >= 22 and kc_status ~= "BEHIND") and 14 or 0
                        val = 42 + size_bonus + ((stake >= 6 and ante >= 3) and 5 or 0) + endless_arc
                            + (prof.has_fortune_teller and 12 or 0)
                            + (prof.has_vampire and 12 or 0)
                            + ((G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_omen_globe) and 16 or 0)
                            + (endless_luxury and 16 or 0)
                            + (desperate and 6 or 0) -- Justice/Chariot/Death can save a lethal Boss
                        note = "Deck fixing / Econ / Steel / Glass"
                    elseif key:find("spectral") then
                        local endless_spec = (shop_ctx.is_endless and ante >= 6 and dollars >= 22 and kc_status ~= "BEHIND") and 18 or 0
                        val = (ante <= 5 and 54 or (endless_luxury and 58 or 38)) + size_bonus + ((stake >= 6 and ante <= 5) and 6 or 0) + endless_spec
                        note = "Seals / Immolate / Soul / Cryptid"
                    elseif key:find("standard") then
                        -- Without Hologram, Standard Packs mostly bloat the deck; only buy when AHEAD & hunting Seals.
                        -- In Endless Ante 8+ with an exponential core (Baron/Mime/Idol/Trib/Photochad+BP), stop
                        -- bloating the deck for Hologram once Hologram >= 4x so Steel/Glass/King draw rate stays pure!
                        local holo_j = jinfo.by_key["j_hologram"]
                        local holo_xm = holo_j and (tonumber(holo_j.ability and holo_j.ability.x_mult) or 1) or 1
                        local stop_holo_bloat = shop_ctx.is_endless and ante >= 7 and holo_xm >= 3.0 and (shop_ctx.exp_core_count or 0) >= 2
                        if prof.has_hologram and not stop_holo_bloat then
                            val = 64 + size_bonus
                            note = "Hologram +0.25x fuel!"
                        elseif prof.is_painted and kc_status == "AHEAD" and ante <= 5 and dollars >= 25 then
                            val = 24 + size_bonus
                            note = "Hunt Seals/Steel (Painted 10-card hand!)"
                        elseif kc_status == "AHEAD" and ante <= 4 and dollars >= 35 then
                            val = 22 + size_bonus * 0.5
                            note = "Hunt Blue/Red Seals (rich)"
                        elseif prof.has_red_card and cost <= 4 and dollars >= 20 and not all_in then
                            val = 22
                            note = "Skip for Red Card (+3 Mult)"
                        else
                            val = 0
                        end
                    end

                    if val > 0 then
                        if prof.has_red_card and not key:find("standard") then val = val + 12 end
                        if has_halluc then val = val + 10 end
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
                        local hands_rd = (G.GAME and G.GAME.round_resets and G.GAME.round_resets.hands) or 4
                        local discards_rd = (G.GAME and G.GAME.round_resets and G.GAME.round_resets.discards) or 3
                        local j_limit = (G.jokers and G.jokers.config and G.jokers.config.card_limit) or 5
                        local c_limit = (G.consumeables and G.consumeables.config and G.consumeables.config.card_limit) or 2
                        if no_interest and (key == "v_seed_money" or key == "v_money_tree") then
                            val = 0 -- Green Deck earns no interest!
                        elseif hands_rd <= 3 and key == "v_hieroglyph" then
                            val = 0 -- NEVER drop Black Deck from 3 hands to 2 hands!
                        elseif discards_rd <= 2 and key == "v_petroglyph" then
                            val = 0 -- NEVER drop Blue/Gold Stake from 2 discards to 1 discard!
                        elseif hands_rd <= 3 and (key == "v_grabber" or key == "v_nacho_tong") then
                            val = val + 24 -- Black Deck: +1 hand is +33% score & +$1/rd!
                        elseif j_limit <= 4 and (key == "v_blank" or key == "v_antimatter") then
                            val = val + 24 -- Painted Deck: extra Joker slot is huge!
                        elseif c_limit <= 1 and key == "v_crystal_ball" then
                            val = val + 18 -- Nebula Deck: doubles consumable slots (1 -> 2)!
                        end
                        -- Perkeo & Endless Voucher Synergy Boosts!
                        if jinfo.by_key["j_perkeo"] then
                            if key == "v_observatory" then val = val + 90
                            elseif key == "v_telescope" then val = val + 34
                            elseif key == "v_omen_globe" then val = val + 36 end
                        end
                        if shop_ctx.is_endless and not all_in then
                            if key == "v_antimatter" then val = val + 32
                            elseif key == "v_retcon" and ante >= 5 then val = val + 34
                            elseif endless_luxury then
                                if key == "v_directors_cut" then val = val + 22
                                elseif key == "v_paint_brush" or key == "v_palette" then
                                    val = val + ((jinfo.has_baron or jinfo.has_mime) and 42 or 20)
                                elseif key == "v_overstock_norm" or key == "v_overstock_plus" or key == "v_reroll_surplus" or key == "v_reroll_glut" or key == "v_clearance_sale" or key == "v_liquidation" then
                                    val = val + 18
                                elseif key == "v_omen_globe" then val = val + 22
                                elseif key == "v_observatory" then val = val + 18
                                elseif key == "v_blank" and dollars >= 25 then val = val + 24 end
                            end
                        end
                        -- Voucher Bankroll Discipline: never burn $10 on Blank while broke, or Seed Money
                        -- before filling $25 interest, or slow luxury Vouchers when hunting xMult on high stakes!
                        if key == "v_blank" and dollars < (endless_luxury and 25 or (j_limit <= 4 and 25 or 35)) then
                            val = 0
                        elseif key == "v_directors_cut" and dollars < 20 and ante <= 4 then
                            val = val * 0.35 -- Needs another $10 to use; don't drain broke early-game!
                        elseif (key == "v_seed_money" or key == "v_money_tree") and dollars < 25 then
                            val = val * 0.35
                        end
                        local is_survival_v = IMMEDIATE_SURVIVAL_VOUCHERS[key] == true
                        -- A Voucher is a long-term upgrade: with fewer than two Jokers early on, the same
                        -- money buys the Joker that gets the run past its first Bosses
                        local n_jokers = #(G.jokers and G.jokers.cards or {})
                        if tune.weak_voucher_guard == true and ante <= 3 and n_jokers <= 1 and dollars < 25 then
                            val = val * 0.35
                        end
                        if key == "v_hieroglyph" and hands_rd <= 4 and (ante >= 5 or (stake >= 3 and ante >= 4)) then
                            val = val * 0.40 -- Dropping from 4 -> 3 hands right before mid/late Bosses costs 25% ceiling!
                        end
                        if not is_survival_v then
                            if not shop_ctx.is_endless then
                                if ante >= 8 then val = val * 0.10
                                elseif ante == 7 then val = val * 0.40 end
                            end
                            if all_in or (before_boss and boss_clear_p and boss_clear_p < 0.60) then
                                val = 0
                            elseif ante >= 6 and (kc_status == "BEHIND" or (boss_clear_p and boss_clear_p < 0.65)) then
                                val = val * 0.25
                            elseif kc_status == "BEHIND" or (stake >= 3 and missing_xmult and ante >= 4) then
                                val = val * 0.45
                            end
                        end
                        if val > 0 then
                            local int_loss = interest_penalty(dollars, cost)
                            local after_v = dollars - cost
                            local v_drain = 0
                            if not no_interest and not all_in then
                                if not is_survival_v then
                                    v_drain = low_econ_drain_pen(cost)
                                    if after_v < 5 then v_drain = math.max(v_drain, 28)
                                    elseif stake >= 3 and after_v < 15 then v_drain = math.max(v_drain, 24) end
                                elseif ante <= 3 and (stake >= 5 or low_income_deck) and after_v < 10 then
                                    -- Even Grabber/Paint Brush shouldn't drain $10 -> $0 in Ante 1-3 on Gold Stake / Black Deck!
                                    v_drain = 28
                                end
                            end
                            local cost_pen = cost * 1.9 + int_loss * 7.5 + save_penalty(cost) + v_drain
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
    -- stable_shop_seed (experiment): the same sample hands for every decision in one shop visit, so the
    -- pace estimate does not flip between AHEAD and BEHIND from one reroll to the next
    local cfg0 = Engine.get_config and Engine.get_config() or {}
    if cfg0.stable_shop_seed == true and Engine.reseed_key then
        Engine.reseed_key(tostring(G.GAME.pseudorandom and G.GAME.pseudorandom.seed) .. ":" .. tostring(G.GAME.round)
            .. ":" .. tostring(#(G.playing_cards or {})) .. ":" .. tostring(mode))
    end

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

    local econ_count, uncommon_count, rental_count, eternal_junk_count = 0, 0, 0, 0
    for _, j in ipairs(current_jokers) do
        local jk = joker_key(j)
        local m = STRATEGIC_JOKERS[jk]
        if m and m.cat == "econ" and not j.debuff then econ_count = econ_count + 1 end
        if not j.debuff and j.config and j.config.center and j.config.center.rarity == 2 then
            uncommon_count = uncommon_count + 1
        end
        if j.ability and j.ability.rental and not HIGH_ECON_RENTAL_OK[jk] then
            rental_count = rental_count + 1
        end
        if j.ability and j.ability.eternal then
            local perm = (m and (m.cat == "xmult" or m.cat == "copy"))
                or (j.edition and j.edition.polychrome)
                or jk == "j_green_joker" or jk == "j_ride_the_bus" or jk == "j_trousers"
                or jk == "j_square" or jk == "j_wee" or jk == "j_runner" or jk == "j_burnt"
                or jk == "j_castle" or jk == "j_supernova" or jk == "j_bull"
                or jk == "j_hanging_chad" or jk == "j_sock_and_buskin" or jk == "j_mime"
                or jk == "j_dusk" or jk == "j_hack" or jk == "j_trading"
            if not perm then eternal_junk_count = eternal_junk_count + 1 end
        end
    end

    -- Urgent standalone SELL alerts
    local sell_alerts = {}
    for _, j in ipairs(current_jokers) do
        if not (j.ability and j.ability.eternal) then
            local key = joker_key(j)
            local is_neg_j = j.edition and j.edition.negative
            if key == "j_invisible" and j.ability and (j.ability.invis_rounds or 0) >= (j.ability.extra or 2) then
                sell_alerts[#sell_alerts + 1] = { card = j, priority = 100, reason = "Ready to duplicate a Joker!" }
            elseif key == "j_madness" and #current_jokers >= 2 and (tonumber(j.ability and j.ability.x_mult) or 1) < 3 then
                sell_alerts[#sell_alerts + 1] = { card = j, priority = 96, reason = "Madness destroys another Joker every blind" }
            elseif j.ability and j.ability.perishable and ((j.ability.perish_tally or 0) <= 0 or j.debuff) then
                sell_alerts[#sell_alerts + 1] = { card = j, priority = is_neg_j and 85 or 96, reason = "Expired Perishable (+$" .. tostring(j.sell_cost or 0) .. ")" }
            end
        end
    end

    local jinfo = Engine.get_joker_info(current_jokers)
    local samples = build_benchmark_samples(Engine, jinfo)
    local base_score = evaluate_lineup_fast(Engine, samples, current_jokers, false)
    local safe_base = math.max(base_score, 40)

    local cfg = Engine.get_config and Engine.get_config() or {}
    local is_endless = (Engine.is_endless_mode and Engine.is_endless_mode()) or (cfg.goal_mode == "ENDLESS")
    local goal_ante = is_endless and (ante + 4) or ((G.GAME and tonumber(G.GAME.win_ante)) or 8)
    local deck_name = (G.GAME and G.GAME.selected_back and G.GAME.selected_back.name) or ""
    local is_plasma = (deck_name == "Plasma Deck")
    local no_interest = (G.GAME and G.GAME.modifiers and G.GAME.modifiers.no_interest) == true
    local stake = (G.GAME and tonumber(G.GAME.stake)) or 1
    local low_discards = ((G.GAME and G.GAME.round_resets and G.GAME.round_resets.discards) or 3) <= 2 or stake >= 5
    local hands_per_rd = (G.GAME and G.GAME.round_resets and G.GAME.round_resets.hands) or 4
    local hand_size = (G.hand and G.hand.config and G.hand.config.card_limit) or 8
    local uv = (G.GAME and G.GAME.used_vouchers) or {}
    local deck_stats = compute_deck_stats()
    local env_meta = {
        ante = ante,
        is_plasma = is_plasma,
        is_endless = is_endless,
        no_interest = no_interest,
        stake = stake,
        low_discards = low_discards,
        rem_antes = math.max(1, goal_ante - ante + 1),
        free_slots = free_slots,
        joker_limit = card_limit,
        hand_size = hand_size,
        hands_per_rd = hands_per_rd,
        dollars = dollars,
        has_madness = jinfo.by_key["j_madness"] ~= nil,
        has_pareidolia = jinfo.has_pareidolia,
        has_midas = jinfo.by_key["j_midas_mask"] ~= nil,
        has_mime = jinfo.has_mime,
        has_baron_or_mime = jinfo.has_baron or jinfo.has_mime,
        has_yorick = jinfo.has_yorick,
        bus_mult = (jinfo.by_key["j_ride_the_bus"] and tonumber(jinfo.by_key["j_ride_the_bus"].ability and jinfo.by_key["j_ride_the_bus"].ability.mult)) or -1,
        has_scored_face_carry = (jinfo.by_key["j_photograph"] or jinfo.by_key["j_triboulet"] or jinfo.by_key["j_sock_and_buskin"]
            or jinfo.by_key["j_smiley"] or jinfo.by_key["j_scary_face"] or jinfo.by_key["j_pareidolia"]) ~= nil,
        has_prob_synergy = (jinfo.by_key["j_bloodstone"] or jinfo.by_key["j_lucky_cat"] or jinfo.by_key["j_space"]
            or jinfo.by_key["j_business"] or jinfo.by_key["j_reserved_parking"] or jinfo.by_key["j_hallucination"]
            or jinfo.by_key["j_8_ball"]) ~= nil,
        is_zodiac = (deck_name == "Zodiac Deck") or (uv.v_tarot_merchant and uv.v_planet_merchant),
        uncommon_count = uncommon_count,
        rental_count = rental_count,
        eternal_junk_count = eternal_junk_count,
        deck_stats = deck_stats,
    }
    -- Build context for build-aware scaling projection
    local build_ctx = {
        ante = ante,
        primary_hand = (PackAdvisor and PackAdvisor.get_build_profile and PackAdvisor.get_build_profile(Engine).primary_hand) or "Pair",
        dollars = dollars,
        has_econ = econ_count > 0,
        low_discards = low_discards,
        discards = (G.GAME and G.GAME.round_resets and G.GAME.round_resets.discards) or 3,
        high_hand_size = hand_size >= 10,
        faces = deck_stats and deck_stats.faces or 12,
        has_shortcut = jinfo.has_shortcut,
        has_four_fingers = jinfo.has_four_fingers,
        has_midas = jinfo.by_key["j_midas_mask"] ~= nil,
        card_adder = (jinfo.by_key["j_marble"] or jinfo.by_key["j_dna"] or jinfo.by_key["j_certificate"]) ~= nil,
        tarot_engine = (jinfo.by_key["j_cartomancer"] or jinfo.by_key["j_vagabond"] or jinfo.by_key["j_hallucination"]) ~= nil,
        planet_engine = (G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_telescope) or (jinfo.by_key["j_astronomer"] ~= nil),
        enhanced_cards = 0,
    }
    do
        local blue_seals, purple_seals, enh_c = 0, 0, 0
        for _, pc in ipairs(G.playing_cards or {}) do
            if pc.seal == "Blue" then blue_seals = blue_seals + 1 end
            if pc.seal == "Purple" then purple_seals = purple_seals + 1 end
            local eff = pc.ability and pc.ability.effect
            if eff and eff ~= "" and eff ~= "Base" then enh_c = enh_c + 1 end
        end
        if blue_seals >= 1 then build_ctx.planet_engine = true end
        if purple_seals >= 1 then build_ctx.tarot_engine = true end
        build_ctx.enhanced_cards = enh_c
    end

    local kc_status, boss_target, est_round = compute_kill_clock(base_score, ante, cfg)

    -- Pace, properly: the chance of actually clearing the coming Bosses with a given set of Jokers and
    -- this deck, playing whole rounds with discards. (The score estimate above plays no discards and
    -- badly underrates most builds.) `forward(lineup)` returns a weighted sum of the chances for this
    -- ante's Boss and the next two, plus the first two chances on their own. Every lineup is judged on
    -- the same sampled hands, so differences between lineups are real.
    local boss_clear_p, next_clear_p, next_blind_p, base_forward = nil, nil, nil, nil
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
        local boss_debuff, boss_blind, hand_size_delta = nil, nil, 0
        if cfg.boss_sim ~= false and cfg.boss_aware ~= false and boss_key then
            local suit = ({ bl_club = "Clubs", bl_goad = "Spades", bl_head = "Hearts", bl_window = "Diamonds" })[boss_key]
            if suit then
                boss_debuff = function(c) return c.base and c.base.suit == suit and not (c.ability and c.ability.effect == "Stone Card") end
            elseif boss_key == "bl_plant" then
                boss_debuff = function(c)
                    if c.ability and c.ability.effect == "Stone Card" then return false end
                    return jinfo.has_pareidolia or (c.base and (c.base.id == 11 or c.base.id == 12 or c.base.id == 13))
                end
            elseif boss_key == "bl_flint" or boss_key == "bl_arm" or boss_key == "bl_hook" or boss_key == "bl_needle" or boss_key == "bl_eye" then
                boss_blind = { name = (G.P_BLINDS[boss_key] and G.P_BLINDS[boss_key].name) or "" }
            elseif boss_key == "bl_manacle" then
                hand_size_delta = -1
            end
            if (boss_debuff or boss_blind or hand_size_delta ~= 0) and boss_key ~= "bl_eye" then factor = 1 end
        end
        if cfg.boss_aware ~= false and boss_key == "bl_needle" then eff_hands = 1 end
        if boss_key == "bl_water" then boss_discards = 0 end
        -- clear_calib: the round model is pessimistic for hard targets (a Boss it gives 10% is beaten
        -- well over half the time), so targets can be scaled down by a calibration factor
        local calib = tonumber(cfg.clear_calib) or 1
        local target0 = boss_target / factor / calib
        local ante_scaling = (G.GAME and G.GAME.starting_params and tonumber(G.GAME.starting_params.ante_scaling)) or 1
        local function ante_boss(a)
            return ((type(get_blind_amount) == "function") and tonumber(get_blind_amount(a)) or (boss_target / math.max(1, ante_scaling) * 0.5 * 2.2 ^ (a - ante))) * 2 * ante_scaling
        end
        local target1, target2 = ante_boss(ante + 1) / calib, ante_boss(ante + 2) / calib
        local seed = Engine.random(1, 2147483646)
        local n_s = tonumber(cfg.shop_outlook_samples) or 16
        local n_c = tonumber(cfg.outlook_cands) or 1
        local w0, w1, w2 = tonumber(cfg.clear_w0) or 1.0, tonumber(cfg.clear_w1) or 0.7, tonumber(cfg.clear_w2) or 0.4
        local mix = tonumber(cfg.clear_frac_mix) or 0.5
        -- the goal's final Boss (only when it is further off than the two antes already covered)
        local goal = is_endless and (ante + 4) or ((G.GAME and tonumber(G.GAME.win_ante)) or 8)
        local antes_to_end = goal - ante
        local end_w = tonumber(cfg.end_weight) or 1.0
        local target_end = (antes_to_end > 2) and (ante_boss(goal) / calib) or nil
        -- Judge a lineup in the order it would actually be played in. Evaluate across up to 3 sample
        -- hands using the candidate lineup's own best play so conditional/copy Jokers aren't mis-ordered
        -- because samples[1].plays[1] happened not to trigger them.
        local function best_order(lineup)
            if cfg.order_lineups == false or #lineup < 2 or not samples[1] then return lineup end
            local linfo = Engine.get_joker_info(lineup)
            local env_c = Engine.fast_sim and Engine.fast_sim.make_env(lineup, nil, true) or nil
            local card_c = {}
            local rep_play, rep_hand, rep_ev = samples[1].plays[1], samples[1].hand, -1
            for si = 1, math.min(3, #samples) do
                local smp = samples[si]
                if Engine.fast_sim and Engine.find_best_play then
                    local bp = Engine.find_best_play(smp.hand, lineup, true, linfo, nil, nil, nil, true, true, env_c, card_c)
                    if bp and bp.cards and bp.ev > rep_ev then
                        rep_play, rep_hand, rep_ev = bp.cards, smp.hand, bp.ev
                    end
                elseif smp.plays[1] then
                    rep_play, rep_hand = smp.plays[1], smp.hand
                    break
                end
            end
            if not rep_play then return lineup end
            local ok, opt = pcall(Engine.optimize_jokers, rep_play, rep_hand, lineup, true)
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
            if boss_debuff or boss_blind or hand_size_delta ~= 0 then
                ob = Engine.build_outlook(lineup, linfo, target0, hands, discards,
                    { deck = G.playing_cards, neutral_blind = not boss_blind, blind = boss_blind, debuff = boss_debuff,
                      hand_size_delta = hand_size_delta, seed = seed, samples = n_s, cands = n_c }) or o
            end
            local p0, f0 = Engine.outlook_p(ob, target0, eff_hands, boss_discards)
            -- one and two antes ahead, with scaling Jokers grown and Perishables expired on schedule
            local o1, o2 = o, o
            if cfg.project_scaling ~= false then
                local l1, l2 = project_lineup(lineup, 1, build_ctx), project_lineup(lineup, 2, build_ctx)
                if l1 ~= lineup then
                    o1 = Engine.build_outlook(l1, Engine.get_joker_info(l1), target0, hands, discards,
                        { deck = G.playing_cards, neutral_blind = true, seed = seed, samples = n_s, cands = n_c }) or o
                end
                if l2 ~= lineup then
                    o2 = Engine.build_outlook(l2, Engine.get_joker_info(l2), target0, hands, discards,
                        { deck = G.playing_cards, neutral_blind = true, seed = seed, samples = n_s, cands = n_c }) or o1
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
                    local le = project_lineup(lineup, antes_to_end, build_ctx, not is_current and ante <= 5)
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
                local bstates_c = G.GAME and G.GAME.round_resets and G.GAME.round_resets.blind_states
                local is_pre_boss = (G.GAME and G.GAME.blind_on_deck == "Boss")
                    or (G.GAME and G.GAME.blind and G.GAME.blind.name == "Big Blind")
                    or (bstates_c and bstates_c.Big == "Defeated" and bstates_c.Boss ~= "Defeated")
                if is_pre_boss then
                    next_blind_p = p0
                else
                    local is_pre_big = (G.GAME and G.GAME.blind and G.GAME.blind.name == "Small Blind")
                        or (bstates_c and bstates_c.Small == "Defeated" and bstates_c.Big ~= "Defeated")
                    local next_mult = is_pre_big and 1.5 or 1.0
                    local base_c = (type(get_blind_amount) == "function") and tonumber(get_blind_amount(ante)) or (boss_target / math.max(1, ante_scaling) * 0.5)
                    next_blind_p = Engine.outlook_p(o, math.max(300, (base_c or 300) * next_mult * ante_scaling) / calib, hands, discards)
                end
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
    local function clear_points(lineup, allow_endless_pivot, allow_hs_xmult_pivot)
        if not forward then return 0 end
        local f, p0, _, s_end = forward(lineup)
        if not f then return 0 end
        local pts = (f - base_forward) * 100 * clear_w
        if s_end and base_s_end and end_points_w ~= 0 then
            -- In Endless Mode, keep continuous log-score ceiling signal active even after beating
            -- current targets (10x peak score = huge reward, never saturates to 0!).
            local end_factor = is_endless and math.max(0.45, 1 - (base_f_end or 0)) or (1 - (base_f_end or 0))
            pts = pts + end_points_w * 60 * math.log(s_end / base_s_end) * end_factor
        end
        -- A change that makes the coming Bosses less likely to be beaten is much worse than the same
        -- sized gain is good: giving up a Joker the build runs on, for money or for "value", is how a
        -- comfortable run dies two rounds later.
        -- Exceptions:
        -- 1) Endless pivot into an exponential core while still safely clearing this Boss (p0 >= 0.65)
        -- 2) High-stake (Blue/Gold) pivot from a flat Joker into a scaling/xMult carry when p0 >= 0.65 & s_end grows!
        local lm = tonumber(cfg.loss_mult) or 4
        if allow_endless_pivot and is_endless and boss_clear_p and boss_clear_p >= 0.78 and p0 and p0 >= 0.65 then
            lm = ante >= 8 and 1.20 or 1.60
        elseif allow_hs_xmult_pivot and stake >= 5 and not is_endless and p0 and p0 >= 0.65
            and s_end and base_s_end and s_end > base_s_end * 1.15 then
            lm = 1.80
        end
        if pts < 0 then pts = pts * lm end
        return pts
    end

    -- Value of one more level of a poker hand, measured the same way (enabled by default, cached per hand type).
    -- The hand table is patched only for the duration of the call, with yields off.
    local level_points = nil
    if forward and cfg.planet_clear ~= false then
        local lp_cache = {}
        level_points = function(hand_type)
            if lp_cache[hand_type] ~= nil then return lp_cache[hand_type] end
            local h = G.GAME.hands and G.GAME.hands[hand_type]
            if not h then return 0 end
            if Engine.push_no_yield then Engine.push_no_yield() else Engine.set_yield_enabled(false) end
            local lv, ch, mu = h.level, h.chips, h.mult
            h.level, h.chips, h.mult = lv + 1, ch + (h.l_chips or 0), mu + (h.l_mult or 0)
            local ok, f = pcall(forward, current_jokers)
            h.level, h.chips, h.mult = lv, ch, mu
            if Engine.pop_no_yield then Engine.pop_no_yield() else Engine.set_yield_enabled(true) end
            local pts = (ok and f) and ((f - base_forward) * 100 * clear_w) or 0
            lp_cache[hand_type] = pts
            return pts
        end
    end

    -- Count xMult/copy & exponential core Jokers owned before setting spend floors
    local xmult_owned, post_xmult_owned, exp_core_count = 0, 0, 0
    for _, j in ipairs(current_jokers) do
        local jk = joker_key(j)
        local m = STRATEGIC_JOKERS[jk]
        if not j.debuff and EXPONENTIAL_CORE_JOKERS[jk] then exp_core_count = exp_core_count + 1 end
        if not j.debuff and ((m and (m.cat == "xmult" or m.cat == "copy")) or (j.edition and j.edition.polychrome)) then
            xmult_owned = xmult_owned + 1
            if not CARD_TRIGGER_XMULT[jk] or (j.edition and j.edition.polychrome) then
                post_xmult_owned = post_xmult_owned + 1
            end
        end
    end

    -- Saving: cash held up to the interest cap earns $1 per $5 every round. Keep save_w = 4 whenever
    -- AHEAD or safely clearing the next blind (so high stakes actually reach $25 interest!), and only
    -- relax save_w on Purple/Orange/Gold Stake when the next blind or Boss is genuinely threatening.
    local safe_for_interest = (kc_status == "AHEAD") or (next_blind_p and next_blind_p >= 0.72)
    local save_w = tonumber(cfg.save_weight) or ((stake >= 6 and not is_endless and not safe_for_interest) and 2.2 or 4)
    local save_floor = 0
    local raw_int_cap = no_interest and 0 or ((G.GAME and tonumber(G.GAME.interest_cap)) or 25)
    -- Late-game (Ante 6+): never freeze $50-$100 for Seed Money / Money Tree in Ante 7+ (or Ante 6 when not AHEAD),
    -- so runs don't die in Ante 7 holding $101 unspent cash!
    local cap_reserve_25 = (ante >= 7) or (not is_endless and ante >= 6)
        or (is_endless and ante >= 6 and (kc_status ~= "AHEAD" or (boss_clear_p and boss_clear_p < 0.94)))
    local int_cap = cap_reserve_25 and math.min(raw_int_cap, 25) or raw_int_cap
    local bstates = G.GAME and G.GAME.round_resets and G.GAME.round_resets.blind_states
    local before_boss = (G.GAME and G.GAME.blind_on_deck == "Boss")
        or (G.GAME and G.GAME.blind and G.GAME.blind.name == "Big Blind")
        or (bstates and bstates.Big == "Defeated" and bstates.Boss ~= "Defeated")
    if save_w > 0 and not is_pack and not no_interest then
        if kc_status == "AHEAD" then
            save_floor = int_cap
        elseif kc_status == "ON PACE" then
            save_floor = math.min(int_cap, (stake >= 5 and safe_for_interest and not before_boss and ante <= 5) and 20 or (tonumber(cfg.save_floor_pace) or 10))
        elseif stake >= 5 and safe_for_interest and not before_boss and ante <= 4 and #current_jokers >= 2 then
            save_floor = math.min(int_cap, 15)
        end
    end
    local goal_win = is_endless and 999 or ((G.GAME and tonumber(G.GAME.win_ante)) or 8)
    local last_ante = ante >= goal_win
    local all_in = false
    -- Only break the bank when facing a lethal NEXT blind (Small, Big, or Boss) or in Ante 6+ doom!
    -- On Blue/Gold Stake (2 discards, steep blinds), a 40-58% Boss or <42% next blind is genuinely lethal!
    local next_doom_p = 0.42
    local preboss_doom_p = (stake >= 5) and (ante >= 4 and 0.58 or 0.48) or (ante >= 4 and (tonumber(cfg.doom_p) or 0.45) or 0.35)
    local boss_danger = boss_clear_p and (
        (before_boss and boss_clear_p < preboss_doom_p)
        or (ante >= 6 and boss_clear_p < 0.30)
        or (ante >= 4 and next_blind_p and next_blind_p < next_doom_p)
        or (ante == 3 and next_blind_p and next_blind_p < (stake >= 5 and 0.35 or 0.20))
    )
    if cfg.all_in ~= false and boss_danger then all_in = true end
    if cfg.last_ante_spend ~= false and last_ante and boss_clear_p and boss_clear_p < 0.97 then all_in = true end
    if all_in then save_floor = 0 end
    env_meta.all_in = all_in
    env_meta.before_boss = before_boss
    env_meta.boss_clear_p = boss_clear_p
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
    -- Long-term value only pays off if the run survives the coming Boss: scale it by how safe that is
    local survival_mult = 1
    if cfg.survival_strat == true and boss_clear_p and not is_endless then
        survival_mult = 0.55 + 0.45 * math.min(1, boss_clear_p / 0.8)
    end
    -- Rank sellable current Jokers by strategic value so we only simulate swapping the 3 weakest!
    local sellable = {}
    local fresh = bought_this_visit(current_jokers, is_pack)
    for _, j in ipairs(current_jokers) do
        if not (j.ability and j.ability.eternal) and not fresh[j] then
            local jk = joker_key(j)
            local sv = strategic_value(j, ante, econ_count, true, pace_for_value, env_meta)
            -- Include active pairwise synergy value of owned Jokers (never sell Mime while owning Baron!),
            -- but never revive a Joker that is dead for this deck (sv <= -15, e.g. Triboulet on Abandoned Deck)!
            if sv > -15 then
                local own_syn = combo_synergy_bonus(jk, jinfo, env_meta, true)
                if own_syn > 0 then sv = sv + own_syn * 0.75 end
            end
            -- Endless Flat-to-Exponential Pivot: once Planet levels + 2+ xMult/copy Jokers dominate in
            -- Endless Ante 7+, pure flat +Chips/+Mult Jokers add <10% ceiling; and in Endless Ante 8+ with
            -- 2+ exponential cores, bounded linear xMults (Duo, Card Sharp, Constellation, Hologram, etc.)
            -- cap our ceiling and should give way to Sock/Dusk/Mime/Baron/Blueprint/Brainstorm/DNA/Showman!
            if is_endless and ante >= (is_plasma and 9 or 7) and xmult_owned >= 2 and FLAT_LINEAR_JOKERS[jk]
                and not (j.edition and j.edition.polychrome) and not (j.edition and j.edition.negative) then
                sv = sv * 0.20
            elseif is_endless and ante >= 8 and exp_core_count >= 2 and LINEAR_XMULT_CAP[jk]
                and not (j.edition and j.edition.negative) then
                sv = sv * 0.42
            end
            sellable[#sellable + 1] = { card = j, strat = sv }
            if j.ability and j.ability.rental and not HIGH_ECON_RENTAL_OK[jk] and (sv < 16 or dollars < 14) then
                local jmeta = STRATEGIC_JOKERS[jk]
                local is_core_j = (jmeta and (jmeta.cat == "xmult" or jmeta.cat == "copy" or jmeta.cat == "retrig"))
                    or (j.edition and j.edition.polychrome)
                    or jk == "j_shortcut" or jk == "j_four_fingers" or jk == "j_smeared" or jk == "j_pareidolia"
                -- NEVER auto-sell an xMult/Copy/Retrigger/Polychrome/Core carry Rental via sell_alerts!
                -- Losing Blackboard(3x) or Sock&Buskin for $1 is instant death.
                if not is_core_j then
                    local without = {}
                    for _, o in ipairs(current_jokers) do if o ~= j then without[#without + 1] = o end end
                    local sw = evaluate_lineup_fast(Engine, samples, without, false)
                    local safe_without = false
                    if forward and #without >= 1 then
                        local _, wp0 = forward(without)
                        if wp0 and wp0 >= 0.68 then safe_without = true end
                    end
                    local max_loss = (dollars <= 0) and 0.35 or ((dollars <= 5) and 0.22 or 0.12)
                    if safe_without or (base_score - sw) / safe_base < max_loss then
                        local prio = (dollars <= 4 or safe_without) and 97 or ((dollars < 10) and 95 or 75)
                        sell_alerts[#sell_alerts + 1] = { card = j, priority = prio, reason = "Draining Rental (-$3/rd, +$" .. tostring(j.sell_cost or 0) .. ")" }
                    end
                end
            elseif sv <= -20 and not (j.edition and j.edition.negative) and not j.edition
                and not jinfo.by_key["j_abstract"] and not jinfo.by_key["j_swashbuckler"] then
                -- Completely dead Joker for this deck (e.g. Soul -> Triboulet on Abandoned Deck, Onyx on Checkered):
                -- sell for cash + open slot!
                local without = {}
                for _, o in ipairs(current_jokers) do if o ~= j then without[#without + 1] = o end end
                local sw = evaluate_lineup_fast(Engine, samples, without, false)
                if (base_score - sw) / safe_base < 0.02 then
                    sell_alerts[#sell_alerts + 1] = { card = j, priority = 92, reason = "Dead for this deck (+$" .. tostring(j.sell_cost or 0) .. ")" }
                end
            elseif jk == "j_diet_cola" and #current_jokers >= 2 and (free_slots <= 0 or (is_endless and ante >= 4)) then
                sell_alerts[#sell_alerts + 1] = { card = j, priority = 93, reason = "Cash out Diet Cola for Double Tag!" }
            end
        end
    end
    -- Invisible Joker Pre-Pop Optimization: when j_invisible is ready (2/2 rounds) and we hold
    -- at least 1 elite carry (Blueprint/Brainstorm/Baron/Mime/Triboulet/etc.) PLUS a weak non-core
    -- sellable Joker whose removal still clears the Boss safely, sell the weak Joker FIRST so
    -- Invisible Joker duplicates our elite carry instead of junk!
    if not is_pack then
        local invis_ready = nil
        for _, j in ipairs(current_jokers) do
            if joker_key(j) == "j_invisible" and not (j.ability and j.ability.eternal)
                and j.ability and (j.ability.invis_rounds or 0) >= (j.ability.extra or 2) then
                invis_ready = j; break
            end
        end
        if invis_ready and #current_jokers >= 3 then
            local has_elite = false
            for _, j in ipairs(current_jokers) do
                if j ~= invis_ready and EXPONENTIAL_CORE_JOKERS[joker_key(j)] then has_elite = true; break end
            end
            if has_elite then
                local weak_cand, weak_sv = nil, 34
                for _, e in ipairs(sellable) do
                    local j = e.card
                    local jk = joker_key(j)
                    if j ~= invis_ready and not EXPONENTIAL_CORE_JOKERS[jk] and not (j.edition and j.edition.negative)
                        and e.strat < weak_sv then
                        local without = {}
                        for _, o in ipairs(current_jokers) do if o ~= j then without[#without + 1] = o end end
                        local safe_rm = true
                        if forward then
                            local _, p0_rm = forward(without)
                            safe_rm = (p0_rm or 0) >= 0.78
                        else
                            local sw = evaluate_lineup_fast(Engine, samples, without, false)
                            safe_rm = (base_score - sw) / safe_base < 0.25
                        end
                        if safe_rm then weak_sv = e.strat; weak_cand = j end
                    end
                end
                if weak_cand then
                    sell_alerts[#sell_alerts + 1] = {
                        card = weak_cand, priority = 101,
                        reason = "Sell weak Joker before Invisible Joker so it copies a carry!",
                    }
                end
            end
        end
    end
    -- Perkeo Tray Hygiene: purge inferior consumables in shop so Perkeo 100% copies Cryptid / Observatory Planet / Death!
    if not is_pack and jinfo.by_key["j_perkeo"] and G.consumeables and G.consumeables.cards and #G.consumeables.cards >= 2 then
        local has_obs = G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_observatory
        local best_rank, best_name = -1, ""
        local ranked = {}
        for _, c in ipairs(G.consumeables.cards) do
            local rk = perkeo_consumable_rank(c, build_ctx.primary_hand, has_obs, jinfo)
            ranked[#ranked + 1] = { card = c, rank = rk }
            if rk > best_rank then best_rank = rk; best_name = joker_name(c) end
        end
        if best_rank >= 70 then
            for _, rc in ipairs(ranked) do
                if rc.card ~= use_consumable and rc.rank >= 0 and rc.rank <= best_rank - 25 then
                    local ok_s, can_s = pcall(function() return rc.card:can_sell_card() end)
                    if ok_s and can_s then
                        sell_alerts[#sell_alerts + 1] = {
                            card = rc.card, priority = 94,
                            reason = "Purge weak consumable so Perkeo copies " .. best_name .. "!",
                        }
                        break
                    end
                end
            end
        end
    end
    -- Active Campfire Charging: sell surplus/low-priority held consumables in shop for +0.25x each!
    if not is_pack and jinfo.by_key["j_campfire"] and not jinfo.by_key["j_perkeo"]
        and G.consumeables and G.consumeables.cards and #G.consumeables.cards >= 1 then
        local camp_j = jinfo.by_key["j_campfire"]
        local camp_x = tonumber(camp_j.ability and camp_j.ability.x_mult) or 1
        local need_charge = camp_x < 6.0 and (all_in or (before_boss and (not boss_clear_p or boss_clear_p < 0.85))
            or (is_endless and ante >= 8 and dollars >= 25))
        if need_charge then
            local has_obs = G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_observatory
            for _, c in ipairs(G.consumeables.cards) do
                local ck = joker_key(c)
                local keep_c = (c == use_consumable) or (c.edition and c.edition.negative)
                    or ck == "c_cryptid" or ck == "c_death" or ck == "c_justice" or ck == "c_chariot"
                    or ck == "c_hermit" or ck == "c_temperance" or ck == "c_deja_vu" or ck == "c_trance"
                    or (has_obs and c.ability and c.ability.set == "Planet" and c.ability.consumeable and c.ability.consumeable.hand_type == build_ctx.primary_hand)
                if not keep_c then
                    local ok_s, can_s = pcall(function() return c:can_sell_card() end)
                    if ok_s and can_s then
                        sell_alerts[#sell_alerts + 1] = {
                            card = c, priority = 93,
                            reason = "Sell for Campfire (+0.25x Mult!)",
                        }
                        break
                    end
                end
            end
        end
    end
    -- Weakest first by what selling actually costs: the score the Joker adds now plus its long-term
    -- value. Ranking by long-term value alone kept a Joker that adds nothing (an econ Joker late on)
    -- out of every swap while scoring Jokers were offered.
    if cfg.swap_by_removal == true and #sellable > 1 and #samples > 0 then
        for _, e in ipairs(sellable) do
            local without = {}
            for _, o in ipairs(current_jokers) do if o ~= e.card then without[#without + 1] = o end end
            local sw = evaluate_lineup_fast(Engine, samples, without, false)
            local loss_pct = math.max(-20, math.min(180, (base_score - sw) / safe_base * 100))
            e.removal = loss_pct + e.strat * survival_mult
        end
        table.sort(sellable, function(a, b)
            if a.removal ~= b.removal then return a.removal < b.removal end
            return (a.card and a.card.sort_id or 0) < (b.card and b.card.sort_id or 0)
        end)
    else
        table.sort(sellable, function(a, b)
            if a.strat ~= b.strat then return a.strat < b.strat end
            return (a.card and a.card.sort_id or 0) < (b.card and b.card.sort_id or 0)
        end)
    end
    table.sort(sell_alerts, function(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        return (a.card and a.card.sort_id or 0) < (b.card and b.card.sort_id or 0)
    end)

    local best_rec = nil
    local considered = {} -- every Joker option weighed, with its arithmetic (for the dev harness trace)

    for _, offer in ipairs(offer_jokers) do
        local cost = is_pack and 0 or (tonumber(offer.cost) or 0)
        local is_neg = offer.edition and offer.edition.negative
        local strat_val, strat_note = strategic_value(offer, ante, econ_count, false, pace_for_value, env_meta)
        strat_val = strat_val * (tonumber(cfg.strat_scale) or 1) * survival_mult
        local okey = joker_key(offer)
        local ometa = STRATEGIC_JOKERS[okey]
        -- Pairwise Exponential Combo Synergy Matrix (Baron+Mime, Photo+Chad, Triboulet+Sock, Bloodstone+Oops, Perkeo+BP, etc.)
        if strat_val > -15 then
            local syn_bonus, syn_reason = combo_synergy_bonus(okey, jinfo, env_meta, false)
            if syn_bonus > 0 then
                strat_val = strat_val + syn_bonus * survival_mult
                strat_note = syn_reason or strat_note
            end
        end
        -- Ceremonial Dagger fodder: cheap $1-$4 Common Jokers with an open slot & surplus cash!
        if jinfo.by_key["j_ceremonial"] and free_slots >= 1 and not all_in and dollars >= 22
            and cost <= 4 and ante <= 6 and kc_status ~= "BEHIND" and not (offer.ability and (offer.ability.eternal or offer.ability.rental)) then
            local sell_g = math.max(1, math.floor(cost / 2))
            if strat_val < 28 then
                strat_val = strat_val + 14 + sell_g * 2
                strat_note = "Dagger food (+" .. tostring(sell_g * 2) .. " permanent Mult!)"
            end
        end
        local offer_xm = math.max(tonumber(offer.ability and offer.ability.x_mult) or 1, tonumber(offer.ability and offer.ability.caino_xmult) or 1)
        local weak_unscaled_xm = (okey == "j_throwback" and offer_xm < 1.5)
            or (ante >= 5 and offer_xm <= 1.1 and (okey == "j_vampire" or okey == "j_glass" or okey == "j_lucky_cat" or okey == "j_caino" or okey == "j_obelisk" or okey == "j_campfire"))
            or (okey == "j_ancient" and not is_endless and (low_discards or hands_per_rd <= 3) and deck_stats and deck_stats.suits_present >= 4)
        local is_active_xmult = ((ometa and (ometa.cat == "xmult" or ometa.cat == "copy") and strat_val >= 22)
            or (offer.edition and offer.edition.polychrome and strat_val >= 10))
            and not (okey == "j_stencil" and free_slots <= 1)
            and not weak_unscaled_xm
        -- Ante 1-2 Zero-Base-Score Guard: don't spend our opening cash on a 1x scaler (Vampire/Obelisk/Hologram/
        -- Constellation/Baron/Sock) or weak 0-score econ card before we have ANY base +Mult/+Chips scoring!
        if not is_pack and ante <= 2 and not is_plasma and cost > 0 and (#current_jokers == 0 or base_score < 220) and missing.pmult and missing.chips then
            if okey == "j_vampire" or okey == "j_obelisk" or okey == "j_constellation" or okey == "j_hologram"
                or okey == "j_glass" or okey == "j_lucky_cat" or okey == "j_steel_joker" or okey == "j_caino"
                or okey == "j_baron" or okey == "j_idol" or okey == "j_sock_and_buskin" then
                if dollars - cost < 12 then
                    strat_val = strat_val - 28
                    strat_note = "1x now (need base Mult/Chips first)"
                end
            elseif #current_jokers == 0 and (okey == "j_reserved_parking" or okey == "j_faceless" or okey == "j_cloud_9" or okey == "j_to_the_moon") and dollars - cost < 4 then
                strat_val = strat_val - 18
                strat_note = "0 score with empty slots & low cash"
            end
        end
        -- Blueprint/Brainstorm with 0 Jokers on 3-hand Black Deck or High Stake: spending last cash on a
        -- 0-score copy card in Ante 1 kills the run before you can buy anything to copy!
        if not is_pack and #current_jokers == 0 and (okey == "j_blueprint" or okey == "j_brainstorm")
            and (hands_per_rd <= 3 or stake >= 5) and dollars - cost < 5 then
            strat_val = strat_val - 55
            strat_note = "Nothing to copy yet (dead in Ante 1!)"
        end
        -- Missing-pillar synergy bonus & Endless high-ceiling bonus!
        -- Synergy-gated Endless bonuses: Retriggers (Dusk/Sock/Hack) & Hand-Size Jokers only get their
        -- massive Endless ceiling bonus when we actually own (or have deck fuel for) a matching trigger!
        local has_card_trigger = (jinfo.by_key["j_photograph"] or jinfo.by_key["j_triboulet"] or jinfo.by_key["j_idol"]
            or jinfo.by_key["j_bloodstone"] or jinfo.by_key["j_ancient"] or jinfo.by_key["j_lucky_cat"]
            or jinfo.by_key["j_wee"] or jinfo.by_key["j_ticket"] or jinfo.by_key["j_midas_mask"]
            or (deck_stats and deck_stats.glass >= 3)) ~= nil
        local has_held_trigger = (jinfo.has_baron or jinfo.has_shoot_the_moon or jinfo.by_key["j_reserved_parking"]
            or (deck_stats and (deck_stats.steel >= 2 or deck_stats.gold >= 3))) ~= nil
        local has_copy_target = (jinfo.by_key["j_blueprint"] or jinfo.by_key["j_brainstorm"] or jinfo.has_baron
            or jinfo.has_mime or jinfo.by_key["j_triboulet"] or jinfo.by_key["j_idol"] or jinfo.by_key["j_perkeo"]
            or jinfo.by_key["j_sock_and_buskin"] or jinfo.by_key["j_photograph"]) ~= nil

        if missing.xmult and ante >= 3 and is_active_xmult then
            strat_val = strat_val + ((stake >= 3 and 38) or (ante >= 5 and 34 or 26))
            strat_note = (strat_note and (strat_note .. " [Need xMult!]") or "Fills missing xMult!")
        elseif post_xmult_owned == 0 and ante >= 4 and is_active_xmult and not CARD_TRIGGER_XMULT[okey] then
            strat_val = strat_val + (stake >= 3 and 28 or 24)
            strat_note = (strat_note and (strat_note .. " [Post-Joker xMult!]") or "Multiplies +Mult Jokers!")
        elseif xmult_owned < 2 and ((stake >= 3 and ante >= 4) or ante >= 5) and is_active_xmult then
            strat_val = strat_val + (stake >= 3 and 22 or 14)
            strat_note = (strat_note and (strat_note .. " [2nd xMult!]") or "Adds 2nd xMult!")
        elseif missing.pmult and ante <= 3 and not is_plasma and ometa and ometa.cat == "mult" then
            strat_val = strat_val + 14
        elseif missing.chips and is_plasma and ante <= 3 and ometa and ometa.cat == "chips" then
            strat_val = strat_val + 12
            strat_note = (strat_note and (strat_note .. " [Plasma Chips!]") or "Plasma Chips carry!")
        elseif missing.retrig and is_endless and ometa and ometa.cat == "retrig"
            and ((okey == "j_mime" and has_held_trigger) or (okey ~= "j_mime" and has_card_trigger)) then
            strat_val = strat_val + 22
        end
        local endless_ready = is_endless and (
            is_plasma and (ante >= 8 and xmult_owned >= 2)
            or (not is_plasma and (ante >= 7 or (ante >= 5 and kc_status == "AHEAD" and xmult_owned >= 1)))
        )
        if is_endless and ENDLESS_JOKER_BONUS[okey] then
            local eb = ENDLESS_JOKER_BONUS[okey]
            -- Gate slow/greedy Endless pieces behind endless_ready so Ante 1-5 survival never gets thrown!
            if okey == "j_dusk" or okey == "j_sock_and_buskin" or okey == "j_hack" then
                eb = (has_card_trigger and (endless_ready or jinfo.by_key["j_photograph"] or jinfo.by_key["j_triboulet"])) and eb or 0
            elseif okey == "j_mime" then
                eb = (endless_ready and has_held_trigger) and eb or ((endless_ready and kc_status == "AHEAD") and 12 or 0)
            elseif okey == "j_troubadour" then
                eb = (endless_ready and hands_per_rd >= 4 and (jinfo.has_baron or jinfo.has_mime) and deck_stats and (deck_stats.kings >= 7 or deck_stats.steel >= 4)) and eb or 0
            elseif okey == "j_juggler" or okey == "j_turtle_bean" then
                eb = (endless_ready and (has_held_trigger or hand_size <= 7)) and eb or 0
            elseif okey == "j_ring_master" then
                eb = (endless_ready and has_copy_target and kc_status == "AHEAD" and dollars >= 30) and eb or 0
            elseif okey == "j_dna" or okey == "j_invisible" or okey == "j_diet_cola" then
                eb = (endless_ready and kc_status ~= "BEHIND" and not all_in) and eb or 0
            elseif okey == "j_baron" or okey == "j_idol" then
                eb = (endless_ready or (deck_stats and (deck_stats.kings >= 7 or deck_stats.max_rank >= 8))) and eb or 0
            end
            if eb > 0 then
                strat_val = strat_val + eb
                strat_note = (strat_note or "Endless carry!") .. " [Endless]"
            end
        end
        -- Black Deck: don't fill slots 5-6 with low-tier flat Jokers while broke (<$18) if not behind!
        if hands_per_rd <= 3 and #current_jokers >= 4 and dollars < 18 and kc_status ~= "BEHIND"
            and strat_val < 34 and not (ometa and (ometa.cat == "xmult" or ometa.cat == "copy" or ometa.cat == "econ")) then
            strat_val = strat_val - 14
        end
        if kc_status == "BEHIND" and ometa and ometa.cat == "econ" and ante >= 3 then
            strat_val = strat_val - 12 -- Need immediate score over slow econ when behind Kill Clock!
        end
        -- xmult_push: tuning knob. Extra value for an xMult-type Joker while the lineup has fewer than two
        if (tonumber(cfg.xmult_push) or 0) ~= 0 and xmult_owned < 2
            and ((ometa and (ometa.cat == "xmult" or ometa.cat == "copy")) or (offer.edition and offer.edition.polychrome)) then
            strat_val = strat_val + tonumber(cfg.xmult_push)
        end
        if okey == "j_madness" and #current_jokers >= 1 then
            local non_eternal = 0
            for _, j in ipairs(current_jokers) do if not (j.ability and j.ability.eternal) then non_eternal = non_eternal + 1 end end
            if non_eternal > 0 then
                -- destroys a random non-eternal Joker every Small and Big Blind
                strat_val = strat_val - 150
                strat_note = "Destroys one of your Jokers every blind"
            end
        end

        local can_direct_slot = (free_slots > 0) or is_neg
        local can_direct_cash = (dollars - cost >= bankrupt_at)

        if can_direct_slot and can_direct_cash then
            local lineup = {}
            for i, j in ipairs(current_jokers) do lineup[i] = j end
            lineup[#lineup + 1] = offer

            local new_score = evaluate_lineup_fast(Engine, samples, lineup, true)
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
            -- Test swapping the 3 weakest eligible sellable Jokers.
            -- CRITICAL: selling a Negative Joker reduces card_limit by 1, so it frees ZERO Joker slots!
            -- Only allow selling a Negative Joker when we ALREADY have a free slot (can_direct_slot) and need cash!
            local elig_sellable = {}
            for _, se in ipairs(sellable) do
                local is_se_neg = se.card and se.card.edition and se.card.edition.negative
                if can_direct_slot or not is_se_neg then
                    elig_sellable[#elig_sellable + 1] = se
                end
            end
            local afforded_one = false
            for idx = 1, math.min(3, #elig_sellable) do
                local old_j = elig_sellable[idx].card
                local old_strat = elig_sellable[idx].strat
                local sell_val = tonumber(old_j.sell_cost) or 0
                local net_spend = cost - sell_val
                if dollars - net_spend >= bankrupt_at then
                    afforded_one = true
                    local lineup = {}
                    for _, j in ipairs(current_jokers) do if j ~= old_j then lineup[#lineup + 1] = j end end
                    lineup[#lineup + 1] = offer

                    local new_score = evaluate_lineup_fast(Engine, samples, lineup, true)
                    local pct_gain = ((new_score - base_score) / safe_base) * 100
                    local score_pts = math.max(-100, math.min(180, pct_gain)) * pct_w + clear_points(lineup, EXPONENTIAL_CORE_JOKERS[okey] == true, false)
                    local int_loss = is_pack and 0 or interest_penalty(dollars, math.max(0, net_spend))
                    local cost_pen = is_pack and 0 or (math.max(0, net_spend) * 1.8 + int_loss * 7.5 + save_penalty(net_spend))
                    local strat_diff = strat_val - old_strat * survival_mult
                    -- Right before a Boss, don't trade away score now for long-term value
                    if cfg.preboss_swap_guard == true and before_boss and score_pts < 0 and strat_diff > 0 then
                        strat_diff = strat_diff * 0.4
                    end
                    local net_val = score_pts + strat_diff - cost_pen - 10

                    local rec = {
                        type = "SWAP", buy_card = offer, buy_area = area, sell_card = old_j, cost = cost, sell_val = sell_val,
                        pct_gain = pct_gain, strat_note = strat_note, int_loss = int_loss, net_val = net_val,
                    }
                    considered[#considered + 1] = string.format("swap %s for %s: net %.0f = score %.0f + value %.0f - %.0f - cost %.0f - 10",
                        joker_key(old_j), okey, net_val, score_pts, strat_val, old_strat, cost_pen)
                    if not best_rec or rec.net_val > best_rec.net_val then best_rec = rec end
                end
            end
            -- If a high-value carry (Blueprint/Brainstorm/xMult) still can't be afforded by selling 1 Joker,
            -- check selling the 2 weakest eligible sellable Jokers so we recommend selling the first one now!
            if not is_pack and not afforded_one and not can_direct_cash and #elig_sellable >= 2 and strat_val >= 60 then
                local j1, j2 = elig_sellable[1].card, elig_sellable[2].card
                local sv1, sv2 = tonumber(j1.sell_cost) or 0, tonumber(j2.sell_cost) or 0
                local net_spend = cost - sv1 - sv2
                if dollars - net_spend >= bankrupt_at then
                    local lineup = {}
                    for _, j in ipairs(current_jokers) do if j ~= j1 and j ~= j2 then lineup[#lineup + 1] = j end end
                    lineup[#lineup + 1] = offer
                    local new_score = evaluate_lineup_fast(Engine, samples, lineup, true)
                    local pct_gain = ((new_score - base_score) / safe_base) * 100
                    local score_pts = math.max(-100, math.min(180, pct_gain)) * pct_w + clear_points(lineup, EXPONENTIAL_CORE_JOKERS[okey] == true, false)
                    local net_val = score_pts + (strat_val - elig_sellable[1].strat - elig_sellable[2].strat) - math.max(0, net_spend) * 1.8 - 18
                    if score_pts >= 10 and net_val >= 25 then
                        local rec = {
                            type = "SWAP", buy_card = offer, buy_area = area, sell_card = j1, cost = cost, sell_val = sv1,
                            pct_gain = pct_gain, strat_note = "Sell 2 weak Jokers to afford " .. joker_name(offer), int_loss = 0, net_val = net_val,
                        }
                        if not best_rec or rec.net_val > best_rec.net_val then best_rec = rec end
                    end
                end
            end
        end
    end

    -- Also evaluate Shop Packs, Vouchers, Planets & Tarots when in the Shop!
    if not is_pack and PackAdvisor then
        local cons_limit = (G.consumeables and G.consumeables.config and G.consumeables.config.card_limit) or 2
        local non_joker_best = evaluate_non_joker_shop_items(Engine, PackAdvisor, dollars, bankrupt_at, ante, free_slots, jinfo, save_penalty, level_points, {
            kc_status = kc_status, boss_clear_p = boss_clear_p, next_blind_p = next_blind_p, missing_xmult = missing.xmult,
            no_interest = no_interest, all_in = all_in, before_boss = before_boss, is_endless = is_endless,
            low_income_deck = (hands_per_rd <= 3) or (cons_limit <= 1), stake = stake, int_cap = int_cap,
            exp_core_count = exp_core_count, xmult_owned = xmult_owned,
        })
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
    -- Empty Joker slots early on are lost power every round: a Joker that scores goes in at a lower bar
    local slot_fill = cfg.slot_fill == true and not is_pack and free_slots >= 2 and ante <= 5
    if slot_fill and best_rec and best_rec.type == "BUY" and best_rec.buy_area == G.shop_jokers
        and best_rec.buy_card and best_rec.buy_card.ability and best_rec.buy_card.ability.set == "Joker"
        and (best_rec.pct_gain or 0) >= 12 then
        buy_threshold = buy_threshold - 8
    end
    -- A plain pack pick into an empty slot is free, so almost anything is worth taking. Swapping an
    -- owned Joker out is not free, and Rental (-$3/rd) pack picks are not free when low on cash!
    if is_pack and best_rec then
        if best_rec.type == "SWAP" and best_rec.net_val < 5 then
            best_rec = nil
        elseif best_rec.type == "PICK" and best_rec.buy_card and best_rec.buy_card.ability then
            local ab = best_rec.buy_card.ability
            local pk = joker_key(best_rec.buy_card)
            local pm = STRATEGIC_JOKERS[pk]
            local is_pk_perm = (pm and (pm.cat == "xmult" or pm.cat == "copy"))
                or (best_rec.buy_card.edition and best_rec.buy_card.edition.polychrome)
                or pk == "j_green_joker" or pk == "j_ride_the_bus" or pk == "j_trousers"
                or pk == "j_square" or pk == "j_wee" or pk == "j_runner" or pk == "j_burnt"
                or pk == "j_hanging_chad" or pk == "j_sock_and_buskin" or pk == "j_mime"
                or pk == "j_dusk" or pk == "j_hack" or pk == "j_trading"
            local is_pk_xmult = (pm and (pm.cat == "xmult" or pm.cat == "copy"))
                or (best_rec.buy_card.edition and best_rec.buy_card.edition.polychrome)
                or pk == "j_hanging_chad" or pk == "j_sock_and_buskin" or pk == "j_mime" or pk == "j_dusk"
            if ab.rental and ab.eternal and not is_pk_xmult and best_rec.net_val < 30 then
                best_rec = nil
            elseif ab.eternal and not is_pk_perm and best_rec.net_val < 28 then
                best_rec = nil -- Never permanently brick a Joker slot with Eternal junk from a Buffoon Pack!
            elseif ab.rental and not HIGH_ECON_RENTAL_OK[pk] and not is_pk_xmult and best_rec.net_val < (dollars < 12 and 24 or 12) then
                best_rec = nil
            end
        end
    end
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
            -- Shop Reroll Optimizer: preserve interest early, spend down right before lethal Ante 5-7 Bosses!
            -- On Green Deck (no_interest), hold $8 (enough to buy a carry Joker after rerolling) instead of $25!
            local reroll_cost = (G.GAME and G.GAME.current_round and tonumber(G.GAME.current_round.reroll_cost)) or 5
            local cash_floor = no_interest and 8 or int_cap
            -- Only keep extra Bull/Bootstraps reserve when we are actually comfortable for the Boss,
            -- and cap at $45 so Seed Money + Bootstraps doesn't freeze rerolling at $75!
            if (jinfo.by_key["j_bull"] or jinfo.by_key["j_bootstraps"]) and (not boss_clear_p or boss_clear_p >= (ante >= 6 and 0.85 or 0.70)) then
                local bull_cap = (ante >= 6 and not is_endless) and 35 or 45
                cash_floor = math.min(bull_cap, (no_interest and 25 or int_cap) + 20)
            end
            if kc_status == "BEHIND" and ante >= 3 then
                -- Keep $25 interest floor intact on safe Small/Big Blind shops in Antes 3-5 (reroll surplus
                -- ABOVE $25!), and only break below $25 right before a threatening Boss, lethal next blind, or Ante 6+!
                if before_boss or ante >= 6 or (next_blind_p and next_blind_p < 0.60) or stake < 5 then
                    cash_floor = math.max(0, cash_floor - 15)
                end
            elseif before_boss and ante >= 3 and stake >= 5 and boss_clear_p and boss_clear_p < 0.72 then
                -- Right before a high-stake Ante 3-7 Boss with shaky odds: don't die with $20-$28 unspent!
                cash_floor = math.min(cash_floor, (xmult_owned < 1 or boss_clear_p < 0.58) and 5 or 15)
            elseif before_boss and ante >= 5 and boss_clear_p and boss_clear_p < 0.80 then
                -- Right before an Ante 5-7 Boss with shaky odds: spend down to $15 (or $10 if <2 xMult)
                cash_floor = math.min(cash_floor, (xmult_owned < 2) and 10 or 15)
            elseif ante >= 6 and ante <= 8 and ((boss_clear_p and boss_clear_p < 0.88) or (next_blind_p and next_blind_p < 0.85)) then
                -- Late-game Ante 6-8 survival: never die with $20-$50 sitting in the bank!
                cash_floor = math.min(cash_floor, 10)
            end
            -- Interest above $25 (Seed Money / Money Tree) is only worth keeping while the run is genuinely AHEAD:
            -- otherwise dying with $50-$100 in the bank is the most common way rich runs are lost.
            if kc_status ~= "AHEAD" then
                cash_floor = math.min(cash_floor, no_interest and 8 or 25)
            end
            if is_endless and ante >= 9 then
                -- Never sit on $50-$100 Seed Money/Money Tree cash in Endless Ante 9+ while hunting Blueprint/Baron/Mime!
                cash_floor = math.min(cash_floor, (boss_clear_p and boss_clear_p < 0.60) and 0 or ((boss_clear_p and boss_clear_p < 0.80) and 15 or 25))
            end
            -- xmult_hunt (opt-in experiment): reroll down to $15 while short of two xMult Jokers in antes 3-6.
            -- Measured 5 points WORSE over 400 paired runs: the lost interest costs more than the finds.
            if cfg.xmult_hunt == true and xmult_owned < 2 and ante >= 3 and ante <= 6 then
                cash_floor = math.min(cash_floor, 15)
            end
            local reroll_cap = (before_boss and ante >= 5 and boss_clear_p and boss_clear_p < 0.75) and 14 or 12
            if is_endless and dollars - cash_floor >= 20 then
                -- Endless rich-cash scaling: never die with $100-$400 unspent because of a $12 reroll cap!
                reroll_cap = math.max(reroll_cap, math.min(45, math.floor((dollars - cash_floor) * 0.40)))
            elseif cfg.excess_cash == true and dollars - cash_floor >= 30 then
                -- plenty of spare cash: keep rerolling past the usual price ceiling
                reroll_cap = math.max(reroll_cap, math.min(20, math.floor((dollars - cash_floor) / 3)))
            end
            if all_in then
                cash_floor = (last_ante or (is_endless and ante >= 9)) and 0 or 5
                reroll_cap = (last_ante or (is_endless and ante >= 9)) and math.max(30, math.min(60, math.floor(dollars * 0.50))) or 16
            end
            -- If we own Director's Cut / Retcon and are about to face a dangerous Boss Blind, keep $10
            -- reserved so BlindAdvisor can actually afford to reroll that Boss!
            local can_boss_reroll = G.GAME and G.GAME.used_vouchers
                and (G.GAME.used_vouchers.v_retcon or (G.GAME.used_vouchers.v_directors_cut and not (G.GAME.round_resets and G.GAME.round_resets.boss_rerolled)))
            if before_boss and can_boss_reroll and boss_clear_p and boss_clear_p < 0.55 then
                cash_floor = math.max(cash_floor, 10)
            end

            -- Leave enough cash to buy a Joker after rerolling when in non-final-ante survival mode
            -- (except when literally about to face a lethal Boss and we have a sellable Joker to bridge the cost!)
            local min_post_reroll = (all_in and not last_ante) and ((before_boss and boss_clear_p and boss_clear_p < 0.30 and #sellable > 0) and 2 or 5) or 0
            local want_reroll = (dollars - reroll_cost >= bankrupt_at) and (
                (reroll_cost == 0)
                -- two or more empty Joker slots: look for Jokers rather than bank interest
                or (slot_fill and reroll_cost <= 8 and dollars - reroll_cost >= 10)
                or (dollars - reroll_cost >= math.max(cash_floor, min_post_reroll) and reroll_cost <= reroll_cap)
                or (jinfo.by_key["j_flash"] and dollars - reroll_cost >= math.max(10, cash_floor - 5))
                or (kc_status == "BEHIND"
                    and (free_slots > 0 or (ante >= 4 and boss_clear_p and boss_clear_p < 0.35))
                    and (stake < 5 or ante >= 4 or #current_jokers <= 1 or (free_slots > 0 and boss_clear_p and boss_clear_p < 0.35) or (next_blind_p and next_blind_p < 0.55))
                    and dollars - reroll_cost >= 6 and reroll_cost <= 9)
            )

            if want_reroll then
                action = "REROLL"
                headline = string.format("REROLL SHOP ($%d) - %s (Floor: $%d)", reroll_cost,
                    all_in and "All in: this Boss needs more power" or (kc_status == "BEHIND" and "Need power!"
                        or ((slot_fill and dollars - reroll_cost < cash_floor) and (free_slots .. " empty Joker slots") or "Above interest cap")), cash_floor)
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
