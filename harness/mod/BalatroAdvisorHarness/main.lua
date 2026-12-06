-- Balatro Advisor Harness: a dev-only autopilot that plays seeded runs by following the advisor's
-- recommendations and records how each run went.
--
-- It does nothing unless BALATRO_HARNESS_CONFIG points at a Lua config file, and it is only ever
-- installed into the sandboxed HOME created by harness/run.sh (no Steam, separate saves).

local cfg_path = os.getenv("BALATRO_HARNESS_CONFIG")
if not cfg_path then return end

local ok_cfg, CFG = pcall(dofile, cfg_path)
if not ok_cfg or type(CFG) ~= "table" then
    sendErrorMessage("Harness: cannot read config " .. tostring(cfg_path) .. ": " .. tostring(CFG), "Harness")
    return
end

CFG.seeds = CFG.seeds or {}
CFG.stake = CFG.stake or 1
CFG.deck = CFG.deck or "Red Deck"
CFG.speed = CFG.speed or 64          -- G.SETTINGS.GAMESPEED
CFG.steps = CFG.steps or 6           -- Game:update calls per rendered frame
CFG.pumps = CFG.pumps or 0           -- extra event-queue passes after each Game:update (cheap; see driver)
CFG.step_dt = CFG.step_dt or 0.045
CFG.settle = CFG.settle or 2         -- quiet ticks required before acting
CFG.stuck_seconds = CFG.stuck_seconds or 25
CFG.draw_every = CFG.draw_every or 0 -- 0 = never draw
CFG.win_ante = CFG.win_ante or 8
CFG.endless = CFG.endless or false
CFG.max_ante = CFG.max_ante or (CFG.endless and 16 or 8)

local H = {
    run_idx = 0,
    phase = "boot",
    stable = 0,
    last_progress = love.timer.getTime(),
    last_state_key = nil,
    run = nil,
    totals = { runs = 0, wins = 0, stuck = 0, hands = 0, adv_mismatch = 0, fast_mismatch = 0, errors = 0 },
}
BALATRO_HARNESS = H

---------------------------------------------------------------------------------------------------
-- Output
---------------------------------------------------------------------------------------------------
local function json(v, depth)
    depth = depth or 0
    local t = type(v)
    if t == "nil" then return "null" end
    if t == "boolean" then return v and "true" or "false" end
    if t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return "null" end
        if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
        return string.format("%.6g", v)
    end
    if t == "string" then
        return '"' .. v:gsub('[%c"\\]', function(c)
            if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" elseif c == "\n" then return "\\n" end
            return string.format("\\u%04x", c:byte())
        end) .. '"'
    end
    if t == "table" then
        if depth > 8 then return '"<deep>"' end
        if #v > 0 or next(v) == nil then
            local out = {}
            for i = 1, #v do out[i] = json(v[i], depth + 1) end
            return "[" .. table.concat(out, ",") .. "]"
        end
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = tostring(k) end
        table.sort(keys)
        local out = {}
        for _, k in ipairs(keys) do out[#out + 1] = json(k) .. ":" .. json(v[k], depth + 1) end
        return "{" .. table.concat(out, ",") .. "}"
    end
    return '"<' .. t .. '>"'
end

local function emit(rec)
    if not CFG.out then return end
    local f = io.open(CFG.out, "a")
    if f then
        f:write(json(rec), "\n")
        f:close()
    end
end

local function log(msg)
    sendInfoMessage("[harness] " .. msg, "Harness")
end

---------------------------------------------------------------------------------------------------
-- Describing game objects
---------------------------------------------------------------------------------------------------
local RANKS = { [10] = "T", [11] = "J", [12] = "Q", [13] = "K", [14] = "A" }
local function card_str(c)
    if not c or not c.base then return "?" end
    local s = (RANKS[c.base.id] or tostring(c.base.id or "?")) .. ((c.base.suit or "?"):sub(1, 1):lower())
    local eff = c.ability and c.ability.effect
    if eff and eff ~= "" and eff ~= "Base" then s = s .. "+" .. eff:gsub(" Card", ""):lower() end
    if c.seal then s = s .. "+" .. c.seal:lower() .. "seal" end
    if c.edition then
        s = s .. "+" .. ((c.edition.polychrome and "poly") or (c.edition.holo and "holo") or (c.edition.foil and "foil") or (c.edition.negative and "neg") or "ed")
    end
    if c.debuff then s = s .. "+debuff" end
    if c.facing == "back" then s = s .. "+facedown" end
    local ab = c.ability or {}
    if (ab.perma_bonus or 0) ~= 0 then s = s .. "+pb" .. tostring(ab.perma_bonus) end
    return s
end

local function cards_str(list)
    local out = {}
    for i, c in ipairs(list or {}) do out[i] = card_str(c) end
    return out
end

local function center_key(c)
    return (c and c.config and c.config.center and c.config.center.key) or "?"
end

local function joker_str(j)
    local s = center_key(j)
    local ab = j.ability or {}
    local bits = {}
    if (tonumber(ab.mult) or 0) ~= 0 then bits[#bits + 1] = "m" .. tostring(ab.mult) end
    if (tonumber(ab.x_mult) or 1) ~= 1 then bits[#bits + 1] = "x" .. tostring(ab.x_mult) end
    if (tonumber(ab.t_mult) or 0) ~= 0 then bits[#bits + 1] = "tm" .. tostring(ab.t_mult) end
    if (tonumber(ab.t_chips) or 0) ~= 0 then bits[#bits + 1] = "tc" .. tostring(ab.t_chips) end
    if type(ab.extra) == "number" then bits[#bits + 1] = "e" .. tostring(ab.extra) end
    if type(ab.extra) == "table" then
        for _, k in ipairs({ "chips", "mult", "Xmult", "s_mult", "s_chips", "chip_mod" }) do
            if ab.extra[k] then bits[#bits + 1] = k .. tostring(ab.extra[k]) end
        end
    end
    if j.edition then
        bits[#bits + 1] = (j.edition.polychrome and "poly") or (j.edition.holo and "holo") or (j.edition.foil and "foil") or (j.edition.negative and "neg") or "ed"
    end
    if j.debuff then bits[#bits + 1] = "debuff" end
    if #bits > 0 then s = s .. "(" .. table.concat(bits, ",") .. ")" end
    return s
end

local function jokers_str()
    local out = {}
    for i, j in ipairs((G.jokers and G.jokers.cards) or {}) do out[i] = joker_str(j) end
    return out
end

local function keys_of(area)
    local out = {}
    for i, c in ipairs((area and area.cards) or {}) do out[i] = center_key(c) end
    return out
end

---------------------------------------------------------------------------------------------------
-- Run lifecycle
---------------------------------------------------------------------------------------------------
local function note_error(kind, detail)
    H.totals.errors = H.totals.errors + 1
    if H.run then
        H.run.errors = H.run.errors or {}
        if #H.run.errors < 40 then
            H.run.errors[#H.run.errors + 1] = { kind = kind, detail = tostring(detail), round = G.GAME and G.GAME.round, state = tostring(G.STATE) }
        end
    end
    log("ERROR " .. kind .. ": " .. tostring(detail))
end

local function finish_all()
    H.phase = "done"
    emit({ type = "summary", label = CFG.label, totals = H.totals })
    log(string.format("DONE runs=%d wins=%d stuck=%d hands=%d adv_mismatch=%d fast_mismatch=%d errors=%d",
        H.totals.runs, H.totals.wins, H.totals.stuck, H.totals.hands, H.totals.adv_mismatch, H.totals.fast_mismatch, H.totals.errors))
    love.event.quit()
end

-- With a shared queue directory every instance works through the same seed list and claims a seed by
-- renaming its token file (atomic), so fast instances pick up the slack of slow ones.
local function claim_next_seed()
    while true do
        H.run_idx = H.run_idx + 1
        local seed = CFG.seeds[H.run_idx]
        if not seed then return nil end
        if not CFG.queue_dir then return seed end
        if os.rename(CFG.queue_dir .. "/" .. seed, CFG.queue_dir .. "/" .. seed .. ".taken") then return seed end
    end
end

local function start_next_run()
    local seed = claim_next_seed()
    if not seed then return finish_all() end
    H.seed = seed
    H.phase = "starting"
    H.start_requested = love.timer.getTime()
    H.last_progress = love.timer.getTime()
    H.pending_hand = nil
    H.wait_gone = nil
    H.visit = {}
    if G.GAME then G.GAME.viewed_back = Back(get_deck_from_name(CFG.deck)) end
    G.FUNCS.start_run(nil, { stake = CFG.stake, seed = seed })
end

local function begin_run_record()
    H.run = {
        type = "run", label = CFG.label, seed = H.seed, deck = CFG.deck, stake = CFG.stake,
        hands = 0, discards = 0, adv_mismatch = 0, fast_mismatch = 0, shop_buys = 0, rerolls = 0, skips = 0,
        consumables_used = 0, best_hand = 0, best_hand_ante = 0, best_hand_name = "",
        t0 = love.timer.getTime(), blinds = {}, timeline = {}, rounds = {},
        bought = {}, tags = {}, picked = {},
    }
end

local function finish_run(outcome)
    local r = H.run
    if not r then return start_next_run() end
    r.outcome = outcome
    r.won = (outcome == "win" or outcome == "endless_cap" or r.won_ante8 == true or (G.GAME and G.GAME.won == true))
    r.ante = G.GAME and G.GAME.round_resets and G.GAME.round_resets.ante or 0
    r.round = G.GAME and G.GAME.round or 0
    r.dollars = G.GAME and G.GAME.dollars or 0
    r.blind = G.GAME and G.GAME.blind and G.GAME.blind.name or ""
    -- Blinds cleared or skipped before the run ended (24 = beat the ante-8 boss; uncapped in endless)
    local pos = ({ Small = 0, Big = 1, Boss = 2 })[G.GAME and G.GAME.blind_on_deck or "Small"] or 0
    r.blind_type = G.GAME and G.GAME.blind_on_deck or ""
    if CFG.endless then
        r.progress = (outcome == "endless_cap") and (CFG.max_ante * 3) or ((math.max(1, r.ante) - 1) * 3 + pos)
    else
        r.progress = r.won and (CFG.win_ante * 3) or math.min(CFG.win_ante * 3, (math.max(1, r.ante) - 1) * 3 + pos)
    end
    local gs_hand = G.GAME and G.GAME.round_scores and G.GAME.round_scores.hand and G.GAME.round_scores.hand.amt
    if type(gs_hand) == "table" and to_number then gs_hand = to_number(gs_hand) end
    gs_hand = tonumber(gs_hand) or 0
    if gs_hand > (r.best_hand or 0) then r.best_hand = gs_hand end
    r.blind_chips = G.GAME and G.GAME.blind and G.GAME.blind.chips or 0
    if type(r.blind_chips) == "table" and to_number then r.blind_chips = to_number(r.blind_chips) end
    r.chips = G.GAME and G.GAME.chips or 0
    if type(r.chips) == "table" and to_number then r.chips = to_number(r.chips) end
    r.jokers = jokers_str()
    r.deck_size = G.playing_cards and #G.playing_cards or 0
    -- hand levels and how often each hand was played (only hands that were levelled or played)
    r.hand_levels = {}
    for name, h in pairs((G.GAME and G.GAME.hands) or {}) do
        if (h.level or 1) > 1 or (h.played or 0) > 0 then
            r.hand_levels[name] = { l = h.level or 1, p = h.played or 0 }
        end
    end
    local enh = {}
    for _, c in ipairs(G.playing_cards or {}) do
        local e = c.ability and c.ability.effect
        if e and e ~= "Base" and e ~= "" then enh[e] = (enh[e] or 0) + 1 end
        if c.seal then enh[c.seal .. " Seal"] = (enh[c.seal .. " Seal"] or 0) + 1 end
        if c.edition then enh.edition = (enh.edition or 0) + 1 end
    end
    r.deck_mods = enh
    r.held = keys_of(G.consumeables)
    r.seconds = love.timer.getTime() - r.t0
    r.t0 = nil
    r.last_round_noted = nil
    emit(r)
    H.totals.runs = H.totals.runs + 1
    if r.won then H.totals.wins = H.totals.wins + 1 end
    if outcome == "stuck" then H.totals.stuck = H.totals.stuck + 1 end
    log(string.format("run %d/%d seed=%s %s ante=%d round=%d hands=%d mismatches=%d/%d %.1fs",
        H.run_idx, #CFG.seeds, tostring(r.seed), outcome, r.ante, r.round, r.hands, r.adv_mismatch, r.fast_mismatch, r.seconds))
    H.run = nil
    start_next_run()
end

---------------------------------------------------------------------------------------------------
-- Quiescence: is the game waiting for input?
---------------------------------------------------------------------------------------------------
local function busy()
    if G.CONTROLLER and G.CONTROLLER.locked then return true end
    if G.GAME and G.GAME.STOP_USE and G.GAME.STOP_USE > 0 then return true end
    if G.screenwipe then return true end
    local q = G.E_MANAGER and G.E_MANAGER.queues and G.E_MANAGER.queues.base
    if q then
        for i = 1, #q do
            local ev = q[i]
            if ev.blocking and not ev.complete then return true end
        end
    end
    return false
end

---------------------------------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------------------------------
-- A sold or used card stays in its area until its dissolve animation ends, and that is a non-blocking
-- event the quiet check cannot see. Hold the next decision until the card is really gone.
local function wait_until_gone(card, area)
    H.wait_gone = { card = card, area = area, ticks = 0 }
end

local function fake_button(card, id)
    return { config = { ref_table = card, id = id }, UIBox = card and card.children and card.children.use_button }
end

local function highlight(cards)
    G.hand:unhighlight_all()
    for _, c in ipairs(cards) do
        for _, hc in ipairs(G.hand.cards) do
            if hc == c then
                -- a Cerulean Bell forced card stays highlighted through unhighlight_all
                if not hc.highlighted then G.hand:add_to_highlighted(hc, true) end
                break
            end
        end
    end
end

local function in_area(card, area)
    for _, c in ipairs((area and area.cards) or {}) do
        if c == card then return true end
    end
    return false
end

local function apply_joker_order(res)
    if not res or not res.joker_opt or not res.joker_opt.order then return end
    local prev = BALATRO_ADVISOR.result
    BALATRO_ADVISOR.result = res
    G.FUNCS.advisor_sort_jokers()
    BALATRO_ADVISOR.result = prev
end

-- Returns true if the consumable was used
local function use_consumable(card, targets, is_death, why)
    if not card or not in_area(card, G.consumeables) and not in_area(card, G.pack_cards) then return false end
    if G.hand and G.hand.cards then
        if targets and #targets > 0 then
            local prev = BALATRO_ADVISOR.result
            BALATRO_ADVISOR.result = { cons_rec = { consumable = card, targets = targets, is_death = is_death } }
            G.FUNCS.advisor_prep_consumable()
            BALATRO_ADVISOR.result = prev
        else
            G.hand:unhighlight_all()
        end
    end
    local ok, can = pcall(function() return card:can_use_consumeable() end)
    if not ok or not can then
        if G.hand then G.hand:unhighlight_all() end
        return false
    end
    if H.run then
        H.run.consumables_used = H.run.consumables_used + 1
        if CFG.trace then emit({ type = "use", seed = H.seed, round = G.GAME.round, card = center_key(card), targets = cards_str(targets), why = why }) end
    end
    wait_until_gone(card, card.area)
    G.FUNCS.use_card(fake_button(card))
    return true
end

local function analyze(mode)
    local Engine = BALATRO_ADVISOR.engine
    Engine.set_yield_enabled(false)
    local t0 = love.timer.getTime()
    local ok, res = pcall(BALATRO_ADVISOR.analyze_mode, mode)
    if H.run then
        H.run.analyze_s = (H.run.analyze_s or 0) + (love.timer.getTime() - t0)
        H.run.decisions = (H.run.decisions or 0) + 1
    end
    Engine.set_yield_enabled(true)
    if not ok then
        note_error("advisor_crash_" .. mode, res)
        return nil
    end
    return res
end

-- Compare what the advisor predicted for the hand just played against what the game scored
local function note_round_end()
    if not H.run or not G.GAME.blind then return end
    local key = tostring(G.GAME.round)
    if H.run.last_round_noted == key then return end
    H.run.last_round_noted = key
    -- the blind's own fields are cleared once it is beaten, so use what was seen while playing it
    local seen = H.visit.blind or {}
    H.run.rounds[#H.run.rounds + 1] = {
        a = seen.ante or G.GAME.round_resets.ante, b = seen.name or G.GAME.blind.name, need = seen.need or G.GAME.blind.chips, got = G.GAME.chips,
        hl = G.GAME.current_round.hands_left, dl = G.GAME.current_round.discards_left,
    }
end

local function settle_pending_hand()
    local p = H.pending_hand
    if not p then return end
    if (G.GAME.hands_played or 0) <= p.hands_played_before then return end
    H.pending_hand = nil
    local actual = SMODS and SMODS.last_hand_score
    if type(actual) == "table" and to_number then actual = to_number(actual) end
    actual = tonumber(actual)
    if not actual then return end
    actual = (actual < 1e15) and math.floor(actual) or actual
    H.totals.hands = H.totals.hands + 1
    if H.run and actual > (H.run.best_hand or 0) then
        H.run.best_hand = actual
        H.run.best_hand_ante = p.ante or (G.GAME and G.GAME.round_resets and G.GAME.round_resets.ante) or 0
        H.run.best_hand_name = p.hand_name or ""
    end
    local tol = function(x) return math.max(1, math.abs(x) * 1e-9) end
    local adv_bad = actual < p.pred_min - tol(p.pred_min) or actual > p.pred_max + tol(p.pred_max)
    local fast_bad = p.fast_min and (actual < p.fast_min - tol(p.fast_min) or actual > p.fast_max + tol(p.fast_max))
    if adv_bad then
        H.totals.adv_mismatch = H.totals.adv_mismatch + 1
        if H.run then H.run.adv_mismatch = H.run.adv_mismatch + 1 end
    end
    if fast_bad then
        H.totals.fast_mismatch = H.totals.fast_mismatch + 1
        if H.run then H.run.fast_mismatch = H.run.fast_mismatch + 1 end
    end
    if adv_bad or fast_bad or CFG.trace then
        p.type = "hand"
        p.actual = actual
        p.adv_bad = adv_bad or nil
        p.fast_bad = fast_bad or nil
        p.hands_played_before = nil
        emit(p)
    end
end

local function play_cards(cards, res, kind)
    highlight(cards)
    if #G.hand.highlighted == 0 then
        note_error("nothing_highlighted", kind)
        return false
    end
    local Engine = BALATRO_ADVISOR.engine
    local bp = res and res.best_play
    local pred = nil
    if kind == "PLAY" and bp then
        pred = bp
    else
        Engine.set_yield_enabled(false)
        local ok, r = pcall(Engine.simulate, cards, G.hand.cards, G.jokers.cards, false)
        Engine.set_yield_enabled(true)
        pred = ok and r or nil
    end
    local fast = nil
    if Engine.fast_sim then
        local ok, r = pcall(Engine.simulate_fast, cards, G.hand.cards, G.jokers.cards, false)
        fast = ok and r or nil
    end
    local held = {}
    local set = {}
    for _, c in ipairs(cards) do set[c] = true end
    for _, c in ipairs(G.hand.cards) do
        if not set[c] then held[#held + 1] = c end
    end
    if pred then
        H.pending_hand = {
            seed = H.seed, round = G.GAME.round, ante = G.GAME.round_resets.ante, blind = G.GAME.blind and G.GAME.blind.name,
            kind = kind, hand_name = pred.hand_name, pred_min = pred.min or 0, pred_max = pred.max or pred.min or 0, pred_ev = pred.ev,
            fast_min = fast and fast.min, fast_max = fast and fast.max, fast_ev = fast and fast.ev, fast_hand = fast and fast.hand_name,
            played = cards_str(cards), held = cards_str(held), jokers = jokers_str(),
            hands_left = G.GAME.current_round.hands_left, discards_left = G.GAME.current_round.discards_left,
            dollars = G.GAME.dollars, deck = G.GAME.selected_back and G.GAME.selected_back.name,
            hands_played_before = G.GAME.hands_played or 0,
        }
    end
    if H.run then H.run.hands = H.run.hands + 1 end
    G.FUNCS.play_cards_from_highlighted()
    return true
end

local function discard_cards(cards, why)
    highlight(cards)
    if #G.hand.highlighted == 0 or (G.GAME.current_round.discards_left or 0) <= 0 then return false end
    if H.run then H.run.discards = H.run.discards + 1 end
    if CFG.trace and H.run then
        emit({ type = "discard", seed = H.seed, round = G.GAME.round, blind = G.GAME.blind and G.GAME.blind.name,
            hand = cards_str(G.hand.cards), discards = cards_str(cards), why = why,
            hands_left = G.GAME.current_round.hands_left, discards_left = G.GAME.current_round.discards_left,
            chips = G.GAME.chips, need = G.GAME.blind and G.GAME.blind.chips })
    end
    G.FUNCS.discard_cards_from_highlighted()
    return true
end

local function fallback_play()
    -- Advisor gave nothing usable: play the first cards so the run keeps moving, and record it
    local cards = {}
    for i = 1, math.min(5, #G.hand.cards) do cards[i] = G.hand.cards[i] end
    return play_cards(cards, nil, "FALLBACK")
end

local function act_hand()
    settle_pending_hand()
    if G.GAME.blind and (G.GAME.blind.chips or 0) > 0 then
        H.visit.blind = { name = G.GAME.blind.name, need = G.GAME.blind.chips, ante = G.GAME.round_resets.ante }
    end
    local res = analyze("HAND")
    if not res or res.error or not res.best_play then
        note_error("no_hand_advice", res and res.error or "nil")
        return fallback_play()
    end

    local key = string.format("%s|%s|%s|%d", tostring(G.GAME.round), tostring(G.GAME.current_round.hands_left),
        tostring(G.GAME.current_round.discards_left), #G.consumeables.cards)
    if H.visit.hand_key ~= key then
        H.visit.hand_key = key
        H.visit.sorted = false
        H.visit.cons_tried = {}
        H.visit.boss_sell_tried = {}
    end

    -- 0. Boss-saving Joker sell (Luchador to disable lethal Boss, or weakest Joker on Verdant Leaf!)
    local bs = res.boss_sell
    if bs and in_area(bs, G.jokers) and not (H.visit.boss_sell_tried and H.visit.boss_sell_tried[bs]) then
        H.visit.boss_sell_tried = H.visit.boss_sell_tried or {}
        H.visit.boss_sell_tried[bs] = true
        local ok, can = pcall(function() return bs:can_sell_card() end)
        if ok and can then
            wait_until_gone(bs, G.jokers)
            G.FUNCS.sell_card(fake_button(bs))
            return true
        end
    end

    -- 1. Joker order (once per decision point)
    if res.joker_opt and not H.visit.sorted then
        H.visit.sorted = true
        apply_joker_order(res)
        return true
    end

    -- 2. Consumables: urgent ones, and deck upgrades
    local cr = res.cons_rec
    if cr and cr.consumable and not H.visit.cons_tried[cr.consumable] and (res.action == "USE_CONSUMABLE" or cr.deck_improve) then
        H.visit.cons_tried[cr.consumable] = true
        if use_consumable(cr.consumable, cr.targets, cr.is_death, cr.deck_improve and "deck" or "urgent") then return true end
        note_error("cannot_use_consumable", center_key(cr.consumable))
    end

    -- 3. Play / discard
    local action = res.action
    if action == "DISCARD" and res.best_discard and discard_cards(res.best_discard.discards, res.reason) then return true end
    if action == "FARM_DISCARD" and res.farm_rec and discard_cards(res.farm_rec.cards) then return true end
    if action == "FARM_PLAY" and res.farm_rec then return play_cards(res.farm_rec.cards, res, "FARM_PLAY") end
    if action == "DIG_PLAY" and res.best_dig then return play_cards(res.best_dig.cards, res, "DIG_PLAY") end
    local cards = res.best_play.ordered_cards or res.best_play.cards
    if res.best_play.ordered_cards then
        -- apply the advisor's left-to-right order the same way its [1] button does
        local prev = BALATRO_ADVISOR.result
        BALATRO_ADVISOR.result = res
        G.FUNCS.advisor_select_play()
        BALATRO_ADVISOR.result = prev
    end
    return play_cards(cards, res, "PLAY")
end

local function act_blind_select()
    local res = analyze("BLIND_SELECT")
    local on_deck = G.GAME.blind_on_deck
    if CFG.trace and H.run and res then
        local k = "bs_traced_" .. tostring(G.GAME.round) .. tostring(on_deck)
        if not H.visit[k] then
            H.visit[k] = true
            emit({ type = "blind", seed = H.seed, round = G.GAME.round, ante = G.GAME.round_resets.ante, on_deck = on_deck,
                action = res.action, headline = res.headline, subline = res.subline, boss_p = res.boss_clear_p, dollars = G.GAME.dollars,
                jokers = keys_of(G.jokers) })
        end
    end
    local opt = G.blind_select_opts and G.blind_select_opts[string.lower(on_deck or "")]
    if not opt then return false end
    if res and res.joker_opt and not H.visit["bs_sorted_" .. tostring(G.GAME.round) .. on_deck] then
        H.visit["bs_sorted_" .. tostring(G.GAME.round) .. on_deck] = true
        apply_joker_order(res)
        return true
    end
    if res and res.action == "SKIP_TAG" and on_deck ~= "Boss" then
        local tag = opt:get_UIE_by_ID("tag_" .. on_deck)
        local btn = tag and tag.children and tag.children[2]
        if btn then
            if H.run then
                H.run.skips = H.run.skips + 1
                local tag_key = G.GAME.round_resets.blind_tags and G.GAME.round_resets.blind_tags[on_deck]
                H.run.tags[#H.run.tags + 1] = tostring(tag_key) .. "@" .. tostring(G.GAME.round_resets.ante)
            end
            G.FUNCS.skip_blind(btn)
            return true
        end
    end
    if res and res.action == "REROLL_BOSS" then
        local rk = "boss_rerolls_" .. tostring(G.GAME.round)
        local used = H.visit[rk] or 0
        local max_rerolls = (G.GAME.used_vouchers and G.GAME.used_vouchers["v_retcon"]) and 6 or 1
        if used < max_rerolls then
            H.visit[rk] = used + 1
            local ok = pcall(G.FUNCS.reroll_boss)
            if ok then return true end
        end
    end
    local btn = opt:get_UIE_by_ID("select_blind_button")
    if not btn then return false end
    if H.run then
        H.run.blinds[#H.run.blinds + 1] = ((on_deck == "Boss") and "X" or on_deck:sub(1, 1)) .. tostring(G.GAME.round_resets.ante)
        -- Snapshot of the run's shape each time a blind is entered: ante, blind, cash, Jokers, blind size
        H.run.timeline[#H.run.timeline + 1] = {
            a = G.GAME.round_resets.ante, b = on_deck:sub(1, 2), d = G.GAME.dollars, j = #G.jokers.cards,
            jk = keys_of(G.jokers), c = #G.consumeables.cards, pace = H.visit.pace, bp = H.visit.boss_p, np = H.visit.next_p, curve = H.visit.curve,

        }
    end
    G.FUNCS.select_blind(btn)
    return true
end

local function affordable(card)
    return (card.cost or 0) <= 0 or (card.cost or 0) <= (G.GAME.dollars - G.GAME.bankrupt_at)
end

local function leave_shop()
    H.visit.shop_actions = 0
    H.visit.shop_round = nil
    G.FUNCS.toggle_shop()
    return true
end

local function act_shop()
    if H.visit.shop_round ~= G.GAME.round then
        H.visit.shop_round = G.GAME.round
        H.visit.shop_actions = 0
        H.visit.shop_sorted = false
        H.visit.shop_failed = {}
        H.visit.sell_tried = {}
    end
    H.visit.shop_actions = H.visit.shop_actions + 1
    local max_shop_acts = CFG.endless and 120 or 50
    if H.visit.shop_actions > max_shop_acts then
        note_error("shop_action_limit", "")
        return leave_shop()
    end

    local res = analyze("SHOP")
    if not res then return leave_shop() end
    if CFG.trace then
        emit({ type = "shop", seed = H.seed, round = G.GAME.round, n = H.visit.shop_actions, action = res.action, dollars = G.GAME.dollars,
            buy = res.buy_card and center_key(res.buy_card), sell = res.sell_card and center_key(res.sell_card),
            jokers = keys_of(G.jokers), headline = res.headline, considered = res.considered, threshold = res.buy_threshold,
            status = res.kc_status, offers = keys_of(G.shop_jokers) })
    end
    if res.est_round and res.boss_target and res.boss_target > 0 then
        H.visit.pace = res.est_round / res.boss_target -- the advisor's own pace estimate, logged at the next blind
    end
    H.visit.boss_p, H.visit.next_p, H.visit.curve = res.boss_clear_p, res.next_clear_p, res.clear_curve

    -- Held consumables that need no hand (Planets, Hermit, Emperor...)
    local uc = res.use_consumable
    if uc and not H.visit.shop_failed[uc] then
        H.visit.shop_failed[uc] = true
        if use_consumable(uc, {}, false, "shop") then return true end
    end

    local action = res.action
    if action == "SELL" or action == "SWAP" then
        local sc = res.sell_card
        local sc_area = (sc and in_area(sc, G.jokers) and G.jokers)
            or (sc and in_area(sc, G.consumeables) and G.consumeables)
        if sc and sc_area and not H.visit.sell_tried[sc] then
            H.visit.sell_tried[sc] = true
            local ok, can = pcall(function() return sc:can_sell_card() end)
            if not (ok and can) then
                note_error("cannot_sell", center_key(sc) .. " ok=" .. tostring(ok) .. " can=" .. tostring(can)
                    .. " locked=" .. tostring(G.CONTROLLER.locked) .. " stop_use=" .. tostring(G.GAME.STOP_USE)
                    .. " play=" .. tostring(G.play and #G.play.cards) .. " area=" .. tostring(sc.area and sc.area.config.type))
            end
            if ok and can then
                wait_until_gone(sc, sc_area)
                G.FUNCS.sell_card(fake_button(sc))
                return true
            end
        end
        if action == "SELL" then return leave_shop() end
    end

    if action == "BUY" or action == "SWAP" then
        local bc = res.buy_card
        if bc and not H.visit.shop_failed[bc] and affordable(bc) then
            H.visit.shop_failed[bc] = true
            if in_area(bc, G.shop_jokers) then
                local negative = bc.edition and bc.edition.negative
                local has_space
                if bc.ability.set == "Joker" then
                    has_space = negative or #G.jokers.cards < G.jokers.config.card_limit
                elseif bc.ability.consumeable then
                    has_space = negative or #G.consumeables.cards < G.consumeables.config.card_limit
                else
                    has_space = true -- playing cards go to the deck
                end
                local id = "buy"
                if not has_space and bc.ability.consumeable then
                    -- same as the game's "Buy & Use" button
                    local ok, can = pcall(function() return bc:can_use_consumeable() end)
                    if ok and can then has_space, id = true, "buy_and_use" end
                end
                if has_space then
                    if H.run then
                        H.run.shop_buys = H.run.shop_buys + 1
                        H.run.bought[#H.run.bought + 1] = center_key(bc) .. "@" .. tostring(G.GAME.round_resets.ante)
                    end
                    if CFG.trace then emit({ type = "buy", seed = H.seed, round = G.GAME.round, card = center_key(bc), cost = bc.cost, why = res.headline }) end
                    G.FUNCS.buy_from_shop(fake_button(bc, id))
                    return true
                end
            elseif in_area(bc, G.shop_booster) or in_area(bc, G.shop_vouchers) then
                if H.run then
                    H.run.shop_buys = H.run.shop_buys + 1
                    H.run.bought[#H.run.bought + 1] = center_key(bc) .. "@" .. tostring(G.GAME.round_resets.ante)
                end
                if CFG.trace then emit({ type = "buy", seed = H.seed, round = G.GAME.round, card = center_key(bc), cost = bc.cost, why = res.headline }) end
                G.FUNCS.use_card(fake_button(bc))
                return true
            end
        end
        note_error("cannot_buy", (bc and (center_key(bc) .. " cost " .. tostring(bc.cost)) or "nil") .. " $" .. tostring(G.GAME.dollars)
            .. " jokers " .. #G.jokers.cards .. "/" .. G.jokers.config.card_limit .. " cons " .. #G.consumeables.cards .. "/" .. G.consumeables.config.card_limit
            .. " action " .. tostring(action)
            .. (res.sell_card and (" sell " .. center_key(res.sell_card) .. " in_jokers=" .. tostring(in_area(res.sell_card, G.jokers))
                .. " tried=" .. tostring(H.visit.sell_tried[res.sell_card] == true)
                .. " eternal=" .. tostring(res.sell_card.ability and res.sell_card.ability.eternal == true)) or "")
            .. (bc and (" buy_tried=" .. tostring(H.visit.shop_failed[bc] == true)) or ""))
        return leave_shop()
    end

    if action == "REROLL" then
        local cost = G.GAME.current_round.reroll_cost or 5
        if cost == 0 or (G.GAME.dollars - G.GAME.bankrupt_at) - cost >= 0 then
            if H.run then H.run.rerolls = H.run.rerolls + 1 end
            G.FUNCS.reroll_shop()
            return true
        end
    end

    if res.joker_opt and not H.visit.shop_sorted then
        H.visit.shop_sorted = true
        apply_joker_order(res)
        return true
    end
    return leave_shop()
end

local function act_pack(mode)
    local pack_key = tostring(G.GAME.round) .. ":" .. tostring(G.GAME.pack_choices) .. ":" .. tostring(#G.pack_cards.cards)
    if H.visit.pack_key ~= pack_key then
        H.visit.pack_key = pack_key
        H.visit.pack_tries = 0
    end
    H.visit.pack_tries = H.visit.pack_tries + 1
    if H.visit.pack_tries > 3 then
        G.FUNCS.skip_booster()
        return true
    end

    local res = analyze(mode)
    if CFG.trace then
        emit({ type = "pack", seed = H.seed, round = G.GAME.round, mode = mode, cards = keys_of(G.pack_cards),
            action = res and res.action, pick = res and (res.pick_card or res.buy_card) and center_key(res.pick_card or res.buy_card),
            sell = res and res.sell_card and center_key(res.sell_card), headline = res and res.headline, jokers = #G.jokers.cards })
    end
    if not res then
        G.FUNCS.skip_booster()
        return true
    end

    if mode == "BUFFOON_PACK" then
        if (res.action == "SELL" or res.action == "SWAP") and res.sell_card and in_area(res.sell_card, G.jokers) then
            local ok, can = pcall(function() return res.sell_card:can_sell_card() end)
            if ok and can then
                wait_until_gone(res.sell_card, G.jokers)
                G.FUNCS.sell_card(fake_button(res.sell_card))
                return true
            end
        end
        local bc = res.buy_card
        -- in a pack the advisor's "buy" is called PICK
        if (res.action == "PICK" or res.action == "BUY" or res.action == "SWAP") and bc and in_area(bc, G.pack_cards) then
            local limit = (bc.ability.card_limit or 0) - (bc.ability.extra_slots_used or 0)
            if #G.jokers.cards < G.jokers.config.card_limit + limit then
                if H.run then H.run.picked[#H.run.picked + 1] = center_key(bc) .. "@" .. tostring(G.GAME.round_resets.ante) end
                G.FUNCS.use_card(fake_button(bc))
                return true
            end
        end
        G.FUNCS.skip_booster()
        return true
    end

    if res.action == "PICK" and res.pick_card and in_area(res.pick_card, G.pack_cards) then
        local pc = res.pick_card
        if res.sell_card and in_area(res.sell_card, G.jokers) then
            local ok, can = pcall(function() return res.sell_card:can_sell_card() end)
            if ok and can then
                wait_until_gone(res.sell_card, G.jokers)
                G.FUNCS.sell_card(fake_button(res.sell_card))
                return true
            end
        end
        local set = pc.ability and pc.ability.set
        if set == "Tarot" or set == "Spectral" or set == "Planet" then
            if use_consumable(pc, res.targets or {}, res.is_death, "pack") then return true end
            note_error("cannot_use_pack_card", center_key(pc))
        else
            G.FUNCS.use_card(fake_button(pc))
            return true
        end
    end
    G.FUNCS.skip_booster()
    return true
end

local function act()
    local S = G.STATES
    if G.STATE == S.ROUND_EVAL then
        settle_pending_hand()
        note_round_end()
        -- The Cash Out button lives in its own UIBox; it exists once the final ("bottom") row was queued
        -- and the event queue has drained (act() only runs when the game is quiet).
        if G.round_eval and H.cash_ready then
            H.cash_ready = false
            G.FUNCS.cash_out({ config = {} })
            return true
        end
        return false
    end
    local mode = BALATRO_ADVISOR.get_active_mode()
    if mode == "HAND" then return act_hand() end
    if mode == "BLIND_SELECT" then return act_blind_select() end
    if mode == "SHOP" then return act_shop() end
    if mode then return act_pack(mode) end
    return false
end

-- Key mode: play the way a person using the hotkeys would. [1] preselects the advisor's step from
-- its on-screen panel, [Space] confirms it. Where the hotkeys offer no step the normal autopilot
-- takes over for that decision, and the run record counts how often that happened.
local function press_key(key)
    G.CONTROLLER:key_press_update(key, 0)
end

local function act_keys()
    if G.STATE == G.STATES.ROUND_EVAL then return act() end
    local mode = BALATRO_ADVISOR.get_active_mode()
    if not mode then return false end
    local QA = BALATRO_ADVISOR.quick
    local K = H.keys_state
    if not K then K = { waits = 0 }; H.keys_state = K end
    local r = H.run
    if r and not r.keys then r.keys = { confirmed = 0, fallback = 0, kinds = {}, fallbacks = {} } end

    if QA.armed then
        local step = QA.armed
        press_key("space")
        if not QA.armed then
            K.waits, K.no_step = 0, 0
            if r then
                r.keys.confirmed = r.keys.confirmed + 1
                r.keys.kinds[step.kind] = (r.keys.kinds[step.kind] or 0) + 1
                if step.kind == "play" then r.hands = r.hands + 1 end
                if step.kind == "discard" then r.discards = r.discards + 1 end
            end
            if step.card then wait_until_gone(step.card, step.area or step.card.area) end
            return true
        end
    elseif not QA.want then
        press_key("1")
        if QA.armed then
            K.no_step = 0
        elseif not QA.want then
            -- the advice is on screen and the hotkeys have nothing to offer for it
            K.no_step = (K.no_step or 0) + 1
        end
    end

    K.waits = K.waits + 1
    if (K.no_step or 0) >= 3 or K.waits > 3000 then
        local res = BALATRO_ADVISOR.result
        if r then
            r.keys.fallback = r.keys.fallback + 1
            if #r.keys.fallbacks < 30 then
                r.keys.fallbacks[#r.keys.fallbacks + 1] = mode .. ":" .. tostring(res and res.action) .. ((K.waits > 3000) and ":timeout" or "")
            end
        end
        K.waits, K.no_step = 0, 0
        return act()
    end
    return false
end

---------------------------------------------------------------------------------------------------
-- Driver
---------------------------------------------------------------------------------------------------
local function setup_once()
    H.setup = true
    -- With hud = true the advisor's own on-screen panel and background analysis keep running too, which
    -- exercises the code a player actually sees (the autopilot still decides from its own analysis)
    BALATRO_ADVISOR.headless = not (CFG.hud or CFG.keys)
    -- Experiment switches: copied onto the advisor's config table (same table the engine reads)
    for k, v in pairs(CFG.overrides or {}) do BALATRO_ADVISOR.config[k] = v end
    G.STEAM = nil
    G.F_NO_ACHIEVEMENTS = true
    G.SETTINGS.GAMESPEED = CFG.speed
    G.SETTINGS.tutorial_complete = true
    G.SETTINGS.tutorial_progress = nil
    G.SETTINGS.reduced_motion = true
    G.SETTINGS.SOUND.volume = 0
    G.FPS_CAP = 100000
    if G.SETTINGS.DV then G.SETTINGS.DV.preview_score = false end
    pcall(love.window.setMode, CFG.window_w or 480, CFG.window_h or 270, { fullscreen = false, vsync = 0, resizable = true })
    pcall(love.window.setTitle, "Balatro Advisor Harness " .. tostring(CFG.label or ""))
    if CFG.minimize then pcall(love.window.minimize) end
    emit({ type = "start", label = CFG.label, seeds = #CFG.seeds, deck = CFG.deck, stake = CFG.stake })
end

local function tick()
    if H.phase == "done" then return end
    if not G or not G.STAGES or not BALATRO_ADVISOR then return end
    if CFG.jit and not H.jit_on then H.jit_on = true; jit.on() end
    if not H.setup then setup_once() end
    G.SETTINGS.GAMESPEED = CFG.speed

    if H.phase == "boot" then
        if G.STAGE == G.STAGES.MAIN_MENU and G.STATE == G.STATES.MENU and not G.screenwipe then start_next_run() end
        return
    end

    local now = love.timer.getTime()
    if H.phase == "starting" then
        if G.STAGE == G.STAGES.RUN and G.GAME and G.GAME.pseudorandom and G.GAME.pseudorandom.seed == H.seed
            and G.STATE == G.STATES.BLIND_SELECT then
            H.phase = "running"
            H.stable = 0
            H.last_progress = now
            begin_run_record()
        elseif now - H.start_requested > 40 then
            note_error("run_did_not_start", H.seed)
            start_next_run()
        end
        return
    end

    if G.STAGE ~= G.STAGES.RUN or not G.GAME then return end

    if G.GAME.won then
        if not CFG.endless then
            settle_pending_hand()
            return finish_run("win")
        end
        if H.run then H.run.won_ante8 = true end
        if G.OVERLAY_MENU and G.FUNCS and G.FUNCS.exit_overlay_menu then
            pcall(G.FUNCS.exit_overlay_menu)
            return
        end
        if G.GAME.round_resets and (G.GAME.round_resets.ante or 1) > CFG.max_ante then
            settle_pending_hand()
            note_round_end()
            return finish_run("endless_cap")
        end
    end
    if G.STATE == G.STATES.GAME_OVER then
        settle_pending_hand()
        note_round_end()
        return finish_run("loss")
    end

    -- watchdog
    local state_key = tostring(G.STATE) .. "|" .. tostring(G.GAME.round) .. "|" .. tostring(G.GAME.chips)
        .. "|" .. tostring(G.GAME.current_round.hands_left) .. "|" .. tostring(G.GAME.current_round.discards_left)
        .. "|" .. tostring(G.GAME.dollars) .. "|" .. tostring(G.hand and #G.hand.cards or 0)
    if state_key ~= H.last_state_key then
        H.last_state_key = state_key
        H.last_progress = now
    elseif now - H.last_progress > CFG.stuck_seconds then
        local why = {}
        if G.CONTROLLER and G.CONTROLLER.locked then
            for k, v in pairs(G.CONTROLLER.locks or {}) do
                if v then why[#why + 1] = "lock:" .. tostring(k) end
            end
        end
        if G.GAME.STOP_USE and G.GAME.STOP_USE > 0 then why[#why + 1] = "stop_use=" .. tostring(G.GAME.STOP_USE) end
        if G.screenwipe then why[#why + 1] = "screenwipe" end
        if G.SETTINGS.paused then why[#why + 1] = "paused" end
        local q = G.E_MANAGER.queues.base
        why[#why + 1] = "events=" .. tostring(#q)
        for i = 1, math.min(3, #q) do
            local ev = q[i]
            why[#why + 1] = string.format("ev%d(%s,%s,delay=%s,blocking=%s,start=%s)", i, tostring(ev.trigger), tostring(ev.timer),
                tostring(ev.delay), tostring(ev.blocking), tostring(ev.start_timer))
        end
        why[#why + 1] = "complete=" .. tostring(G.STATE_COMPLETE) .. " round_eval=" .. tostring(G.round_eval ~= nil)
            .. " cash_btn=" .. tostring(G.round_eval and G.round_eval:get_UIE_by_ID("cash_out_button") ~= nil)
            .. " acts=" .. tostring(H.act_count) .. " last_act=" .. tostring(H.last_act)
        why[#why + 1] = "TOTAL=" .. tostring(G.TIMERS.TOTAL) .. " REAL=" .. tostring(G.TIMERS.REAL)
        note_error("stuck", state_key .. " mode=" .. tostring(BALATRO_ADVISOR.get_active_mode()) .. " " .. table.concat(why, " "))
        return finish_run("stuck")
    end

    if busy() then
        H.stable = 0
        return
    end
    if H.wait_gone then
        local w = H.wait_gone
        w.ticks = w.ticks + 1
        local still_there = false
        for _, c in ipairs((w.area and w.area.cards) or {}) do
            if c == w.card then still_there = true; break end
        end
        if still_there and w.ticks < 400 then return end
        H.wait_gone = nil
    end
    H.stable = H.stable + 1
    if H.stable < CFG.settle then return end
    H.stable = 0

    local ok, err = pcall(CFG.keys and act_keys or act)
    H.act_count = (H.act_count or 0) + 1
    H.last_act = tostring(G.STATE) .. ":" .. tostring(err)
    if not ok then note_error("act_crash", err) end
end

local orig_add_round_eval_row = add_round_eval_row
function add_round_eval_row(config)
    if config and config.name == "bottom" then H.cash_ready = true end
    return orig_add_round_eval_row(config)
end

local orig_update = Game.update
local in_update = false
function Game:update(dt)
    if in_update then return orig_update(self, dt) end
    in_update = true
    for _ = 1, CFG.steps do
        orig_update(self, CFG.step_dt)
        -- Most of a run is the game working through queued events one per update. A full update also
        -- moves every on-screen object, which nothing here needs, so run the event queue a few extra
        -- times on its own, advancing the same clocks a full update would.
        for _ = 1, CFG.pumps do
            if G.SETTINGS.paused or not G.E_MANAGER then break end
            G.TIMERS.REAL = G.TIMERS.REAL + CFG.step_dt
            G.TIMERS.TOTAL = G.TIMERS.TOTAL + CFG.step_dt * (G.SPEEDFACTOR or 1)
            G.E_MANAGER:update(CFG.step_dt)
        end
    end
    if H.run then H.run.updates = (H.run.updates or 0) + CFG.steps end
    in_update = false
    local ok, err = pcall(tick)
    if not ok then sendErrorMessage("[harness] tick crash: " .. tostring(err), "Harness") end
end

if CFG.draw_every ~= 1 then
    local orig_draw = love.draw
    local frame = 0
    love.draw = function()
        frame = frame + 1
        if CFG.draw_every > 1 and frame % CFG.draw_every == 0 then orig_draw() end
    end
end

log("loaded: " .. tostring(#CFG.seeds) .. " seeds, deck " .. tostring(CFG.deck) .. ", stake " .. tostring(CFG.stake))
