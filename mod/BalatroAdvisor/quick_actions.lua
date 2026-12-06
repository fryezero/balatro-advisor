-- Balatro Advisor - two-key flow: [1] preselects the advisor's recommended step, [Space] confirms it.
--
-- A "step" is one press of a game button: play, discard, use a consumable, buy, sell, pick from a
-- pack, reroll, leave the shop, skip a pack, or select / skip / reroll a blind. Preselecting a step
-- "arms" it; Space then presses the game's own button for it. A step stays armed only while the game
-- state it was chosen for is unchanged, so Space can never act on advice for an earlier state.

local QA = {
    armed = nil, -- the step Space will confirm
    want = nil,  -- a key pressed while the advice was still being worked out
    block = nil, -- the card the last confirmed step consumed, until it has left its area
}

local D = nil -- helpers supplied by main.lua (see QA.init)

-- deps: get_mode(), signature(mode), highlight(cards), order_hand(cards), focus(card, area),
--       sort_jokers(joker_opt), render(), fresh(mode)
function QA.init(deps)
    D = deps
end

local function now()
    return (love and love.timer and love.timer.getTime()) or os.clock()
end

local function sound(name)
    if play_sound then pcall(play_sound, name) end
end

local function in_area(card, area)
    for _, c in ipairs((area and area.cards) or {}) do
        if c == card then return true end
    end
    return false
end

local function can(card, method)
    local ok, r = pcall(function() return card[method](card) end)
    return (ok and r) and true or false
end

-- Stands in for the UI element the game's button callbacks expect
local function fake_button(card, id)
    return { config = { ref_table = card, id = id }, UIBox = card and card.children and card.children.use_button }
end

local function spendable()
    return (G.GAME.dollars or 0) - (G.GAME.bankrupt_at or 0)
end

local function affordable(card)
    local cost = card.cost or 0
    return cost <= 0 or cost <= spendable()
end

local function card_name(card)
    local c = card and card.config and card.config.center
    local name = (card and card.ability and card.ability.name) or (c and c.name) or "card"
    return tostring(name)
end

local function is_negative(card)
    return (card.edition and card.edition.negative) and true or false
end

local function shop_area_of(card)
    if in_area(card, G.shop_jokers) then return G.shop_jokers end
    if in_area(card, G.shop_booster) then return G.shop_booster end
    if in_area(card, G.shop_vouchers) then return G.shop_vouchers end
    return nil
end

-- "buy" or "buy_and_use" (the game's two shop buttons), or nil when there is no room for the card
local function shop_buy_id(card)
    local set = card.ability and card.ability.set
    if set == "Joker" then
        return (is_negative(card) or #G.jokers.cards < G.jokers.config.card_limit) and "buy" or nil
    elseif card.ability and card.ability.consumeable then
        if is_negative(card) or #G.consumeables.cards < G.consumeables.config.card_limit then return "buy" end
        return can(card, "can_use_consumeable") and "buy_and_use" or nil
    end
    return "buy" -- playing cards go to the deck
end

local function blind_option()
    local on_deck = G.GAME and G.GAME.blind_on_deck
    local opt = on_deck and G.blind_select_opts and G.blind_select_opts[string.lower(on_deck)]
    return opt, on_deck
end

local function select_blind_button()
    local opt = blind_option()
    return opt and opt:get_UIE_by_ID("select_blind_button") or nil
end

local function skip_blind_button()
    local opt, on_deck = blind_option()
    local tag = opt and opt:get_UIE_by_ID("tag_" .. tostring(on_deck))
    return tag and tag.children and tag.children[2] or nil
end

---------------------------------------------------------------------------------------------------
-- Is the game waiting for input?
---------------------------------------------------------------------------------------------------
local function ready()
    if not G or not G.GAME then return false end
    if G.OVERLAY_MENU or (G.SETTINGS and G.SETTINGS.paused) then return false end
    if G.CONTROLLER and G.CONTROLLER.locked then return false end
    if G.GAME.STOP_USE and G.GAME.STOP_USE > 0 then return false end
    if G.play and G.play.cards and #G.play.cards > 0 then return false end
    if G.screenwipe then return false end
    return true
end
QA.ready = ready

-- A sold, bought or used card stays in its area while it animates out, and for that moment the
-- advice on screen still refers to it. Hold the next preselect until it is really gone.
local function blocked()
    local b = QA.block
    if not b then return false end
    local age = now() - b.t
    if age < 0.15 then return true end
    if b.card and age < 3 and in_area(b.card, b.area) then return true end
    QA.block = nil
    return false
end

---------------------------------------------------------------------------------------------------
-- Which steps does the current advice offer?
--   k1     = candidates for [1], best first (a later one is used when an earlier one is impossible)
--   k2     = the alternative on [2]
--   k4     = the held consumable on [4] (hand only)
--   by_src = every step that has its own panel button, by button name
-- A step's src names the panel button it belongs to; "extra" means it has no button of its own.
---------------------------------------------------------------------------------------------------
local function hand_options(res)
    local bp = res.best_play
    if not bp or not bp.cards or #bp.cards == 0 then return nil end
    local play = { kind = "play", src = "play", cards = bp.ordered_cards or bp.cards, ordered = bp.ordered_cards ~= nil, label = "Play Hand" }

    local second = nil
    if res.action == "FARM_DISCARD" and res.farm_rec then
        second = { kind = "discard", src = "second", cards = res.farm_rec.cards, label = "Discard" }
    elseif res.action == "FARM_PLAY" and res.farm_rec then
        second = { kind = "play", src = "second", cards = res.farm_rec.cards, label = "Play Hand" }
    elseif res.action == "DIG_PLAY" and res.best_dig then
        second = { kind = "play", src = "second", cards = res.best_dig.cards, label = "Play Hand" }
    elseif res.best_discard and res.best_discard.discards and #res.best_discard.discards > 0 and (res.discards_left or 0) > 0 then
        second = { kind = "discard", src = "second", cards = res.best_discard.discards, label = "Discard" }
    end
    if second and (not second.cards or #second.cards == 0) then second = nil end

    local cons = nil
    local cr = res.cons_rec
    if cr and cr.consumable and in_area(cr.consumable, G.consumeables) then
        cons = { kind = "use", src = "cons", card = cr.consumable, targets = cr.targets, is_death = cr.is_death,
            area = G.consumeables, label = "Use " .. tostring(cr.name or card_name(cr.consumable)) }
    end

    local second_recommended = second and (res.action == "DISCARD" or res.action == "FARM_DISCARD"
        or res.action == "FARM_PLAY" or res.action == "DIG_PLAY")
    local primary = second_recommended and second or play
    local other = (primary == play) and second or play

    local k1 = {}
    if res.boss_sell and in_area(res.boss_sell, G.jokers) then
        k1[#k1 + 1] = { kind = "sell", src = "extra", card = res.boss_sell, label = "Sell " .. card_name(res.boss_sell) }
    end
    local cons_recommended = cons and (res.action == "USE_CONSUMABLE" or cr.deck_improve)
    if cons_recommended then k1[#k1 + 1] = cons end
    k1[#k1 + 1] = primary
    -- the recommended step is scored with the recommended Joker order, so apply both together
    for _, s in ipairs(k1) do s.sort = res.joker_opt end

    return { k1 = k1, k2 = cons_recommended and primary or other, k4 = cons,
        by_src = { play = play, second = second, cons = cons } }
end

local function shop_options(res, mode)
    local a = res.action
    local k1 = {}
    local sell_area = res.sell_card and ((in_area(res.sell_card, G.jokers) and G.jokers) or (in_area(res.sell_card, G.consumeables) and G.consumeables)) or nil
    local sell = sell_area
        and { kind = "sell", src = "sell", card = res.sell_card, area = sell_area, label = "Sell " .. card_name(res.sell_card) } or nil
    local buy = nil
    local primary = nil

    if mode == "BUFFOON_PACK" then
        if res.buy_card and in_area(res.buy_card, G.pack_cards) then
            buy = { kind = "pick", src = "buy", card = res.buy_card, area = G.pack_cards, label = "Pick " .. card_name(res.buy_card) }
        end
        if (a == "SELL" or a == "SWAP") and sell then
            primary = sell
        elseif (a == "PICK" or a == "BUY" or a == "SWAP") and buy then
            primary = buy
        elseif a == "SKIP" then
            primary = { kind = "skip_pack", src = "extra", label = "Skip Pack" }
        end
    else
        local uc = res.use_consumable
        if uc and in_area(uc, G.consumeables) then
            k1[#k1 + 1] = { kind = "use", src = "extra", card = uc, targets = {}, area = G.consumeables, label = "Use " .. card_name(uc) }
        end
        local area = res.buy_card and shop_area_of(res.buy_card)
        if area then
            local set = res.buy_card.ability and res.buy_card.ability.set
            local verb = (set == "Booster" and "Open ") or (set == "Voucher" and "Redeem ") or "Buy "
            buy = { kind = "buy", src = "buy", card = res.buy_card, area = area, label = verb .. card_name(res.buy_card) }
        end
        if (a == "SELL" or a == "SWAP") and sell then
            primary = sell
        elseif (a == "BUY" or a == "SWAP") and buy then
            primary = buy
        elseif a == "REROLL" then
            primary = { kind = "reroll", src = "extra", label = "Reroll" }
        elseif a == "SKIP" then
            -- a recommended Joker order matters when leaving (it is the order the next blind starts with)
            primary = { kind = "leave", src = "extra", label = "Next Round", sort = res.joker_opt }
        end
    end

    if primary then k1[#k1 + 1] = primary end
    local k2 = nil
    if primary == sell then k2 = buy elseif primary == buy then k2 = sell else k2 = sell or buy end
    return { k1 = k1, k2 = k2, by_src = { buy = buy, sell = sell } }
end

local function pack_options(res)
    local k1 = {}
    local pick = nil
    local pc = res.pick_card
    if res.action == "PICK" and pc and in_area(pc, G.pack_cards) then
        if res.sell_card and in_area(res.sell_card, G.jokers) then
            -- some picks need a free Joker slot first
            k1[#k1 + 1] = { kind = "sell", src = "extra", card = res.sell_card, label = "Sell " .. card_name(res.sell_card) }
        end
        local set = pc.ability and pc.ability.set
        if set == "Tarot" or set == "Spectral" or set == "Planet" then
            pick = { kind = "use", src = "pick", card = pc, targets = res.targets or {}, is_death = res.is_death,
                area = G.pack_cards, label = "Use " .. card_name(pc) }
        else
            pick = { kind = "pick", src = "pick", card = pc, area = G.pack_cards, label = "Pick " .. card_name(pc) }
        end
        k1[#k1 + 1] = pick
    elseif res.action == "SKIP" then
        k1[#k1 + 1] = { kind = "skip_pack", src = "extra", label = "Skip Pack" }
    end
    return { k1 = k1, by_src = { pick = pick } }
end

local function blind_options(res)
    local _, on_deck = blind_option()
    local step = nil
    if res.action == "SKIP_TAG" and on_deck ~= "Boss" then
        step = { kind = "skip_blind", src = "extra", label = "Skip Blind" }
    elseif res.action == "REROLL_BOSS" then
        step = { kind = "reroll_boss", src = "extra", label = "Reroll Boss" }
    elseif res.action == "PLAY_BLIND" or res.action == "WARN_BOSS" then -- WARN_BOSS = play it, with a warning
        step = { kind = "select_blind", src = "extra", label = "Play Blind" }
    end
    if step then step.sort = res.joker_opt end
    return { k1 = { step }, by_src = {} }
end

function QA.options(mode, res)
    if not mode or not res or res.error then return nil end
    if mode == "HAND" then
        if res.is_shop or res.is_pack or res.is_blind_select then return nil end
        return hand_options(res)
    elseif mode == "BLIND_SELECT" then
        return res.is_blind_select and blind_options(res) or nil
    elseif mode == "SHOP" or mode == "BUFFOON_PACK" then
        return res.is_shop and shop_options(res, mode) or nil
    end
    return (res.is_pack and not res.is_shop) and pack_options(res) or nil
end

local function current_options()
    if not D then return nil end
    return QA.options(D.get_mode(), BALATRO_ADVISOR and BALATRO_ADVISOR.result)
end

-- Which key preselects the panel button `src`? Returns "1", "2", "4" or nil.
function QA.key_for(src)
    local o = current_options()
    if not o then return nil end
    if o.k1[1] and o.k1[1].src == src then return "1" end
    if o.k2 and o.k2.src == src then return "2" end
    if o.k4 and o.k4.src == src then return "4" end
    return nil
end

-- The recommended step, when it has no panel button of its own (reroll, next round, skip...)
function QA.extra_step()
    if QA.armed and QA.armed.src == "extra" then return QA.armed, true end
    local o = current_options()
    local first = o and o.k1[1]
    if first and first.src == "extra" then return first, false end
    return nil, false
end

---------------------------------------------------------------------------------------------------
-- Preselect, check, confirm
---------------------------------------------------------------------------------------------------
local function prep(step)
    if step.sort then D.sort_jokers(step.sort) end
    local k = step.kind
    if k == "play" then
        if step.ordered then D.order_hand(step.cards) end
        D.highlight(step.cards)
    elseif k == "discard" then
        D.highlight(step.cards)
    elseif k == "use" then
        if step.targets and #step.targets > 0 and G.hand then
            if step.is_death and #step.targets == 2 then D.order_hand(step.targets) end
            D.highlight(step.targets)
        end
        D.focus(step.card, step.area)
    elseif k == "sell" then
        D.focus(step.card, step.area or G.jokers)
    elseif k == "buy" or k == "pick" then
        D.focus(step.card, step.area)
    end
end

local function unprep(step)
    local c = step.card
    if c and c.highlighted and c.area and c.area.remove_from_highlighted then
        pcall(function() c.area:remove_from_highlighted(c) end)
    end
end

-- Would the game's own button for this step be enabled right now?
local function allowed(step)
    local k = step.kind
    if k == "play" then
        local n = G.hand and G.hand.highlighted and #G.hand.highlighted or 0
        local limit = (G.hand and G.hand.config and G.hand.config.highlighted_limit) or 5
        return n > 0 and n <= limit and not (G.GAME.blind and G.GAME.blind.block_play)
    elseif k == "discard" then
        local n = G.hand and G.hand.highlighted and #G.hand.highlighted or 0
        return n > 0 and (G.GAME.current_round.discards_left or 0) > 0
    elseif k == "use" then
        return in_area(step.card, step.area) and can(step.card, "can_use_consumeable")
    elseif k == "sell" then
        return in_area(step.card, step.area or G.jokers) and can(step.card, "can_sell_card")
    elseif k == "buy" then
        if not in_area(step.card, step.area) or not affordable(step.card) then return false end
        return step.area ~= G.shop_jokers or shop_buy_id(step.card) ~= nil
    elseif k == "pick" then
        if not in_area(step.card, G.pack_cards) then return false end
        local c = step.card
        return (c.ability and c.ability.set ~= "Joker") or is_negative(c) or #G.jokers.cards < G.jokers.config.card_limit
    elseif k == "reroll" then
        local cost = G.GAME.current_round.reroll_cost or 5
        return G.shop ~= nil and (cost == 0 or spendable() - cost >= 0)
    elseif k == "leave" then
        return G.shop ~= nil
    elseif k == "skip_pack" then
        return (G.pack_cards and G.pack_cards.cards and G.pack_cards.cards[1]) and true or false
    elseif k == "select_blind" then
        return select_blind_button() ~= nil
    elseif k == "skip_blind" then
        return skip_blind_button() ~= nil
    elseif k == "reroll_boss" then
        local v = G.GAME.used_vouchers or {}
        return spendable() - 10 >= 0
            and (v.v_retcon or (v.v_directors_cut and not G.GAME.round_resets.boss_rerolled)) and true or false
    end
    return false
end

local function commit(step)
    local k = step.kind
    if k == "play" then
        G.FUNCS.play_cards_from_highlighted()
    elseif k == "discard" then
        G.FUNCS.discard_cards_from_highlighted()
    elseif k == "use" or k == "pick" then
        G.FUNCS.use_card(fake_button(step.card))
    elseif k == "sell" then
        G.FUNCS.sell_card(fake_button(step.card))
    elseif k == "buy" then
        if step.area == G.shop_jokers then
            G.FUNCS.buy_from_shop(fake_button(step.card, shop_buy_id(step.card)))
        else
            G.FUNCS.use_card(fake_button(step.card)) -- open a pack / redeem a voucher
        end
    elseif k == "reroll" then
        G.FUNCS.reroll_shop()
    elseif k == "leave" then
        G.FUNCS.toggle_shop()
    elseif k == "skip_pack" then
        G.FUNCS.skip_booster()
    elseif k == "select_blind" then
        G.FUNCS.select_blind(select_blind_button())
    elseif k == "skip_blind" then
        G.FUNCS.skip_blind(skip_blind_button())
    elseif k == "reroll_boss" then
        G.FUNCS.reroll_boss()
    end
end

function QA.disarm(silent)
    if not QA.armed then return end
    QA.armed = nil
    if not silent and D then D.render() end
end

function QA.reset()
    QA.armed = nil
    QA.want = nil
end

-- Preselect the first workable step of `list`. Returns true when one is armed.
local function try_arm(list, mode)
    local sorted = false
    for _, step in ipairs(list) do
        local sort = step.sort
        if sorted then step.sort = nil end
        prep(step)
        step.sort = sort
        sorted = sorted or (sort ~= nil)
        if allowed(step) then
            step.mode = mode
            step.sig = D.signature(mode)
            QA.armed = step
            return true
        end
        unprep(step)
    end
    return false
end

local function arm_list(list, mode)
    QA.armed = nil
    local ok = (list and #list > 0) and try_arm(list, mode) or false
    if not ok then sound("cancel")
    elseif QA.armed.kind ~= "play" and QA.armed.kind ~= "discard" then sound("button") end
    D.render()
    return ok
end

local function can_arm_now(mode)
    return ready() and not blocked() and D.fresh(mode)
end

-- [1], [2] or [4] was pressed
function QA.press(key)
    if not D then return false end
    local mode = D.get_mode()
    if not mode then return false end
    if not can_arm_now(mode) then
        -- the advice is still being worked out: preselect as soon as it is ready
        QA.want = { key = key, mode = mode, t = now() }
        return false
    end
    QA.want = nil
    local o = QA.options(mode, BALATRO_ADVISOR.result)
    if not o then return false end
    local list = nil
    if key == "1" then list = o.k1
    elseif key == "2" then list = o.k2 and { o.k2 }
    elseif key == "4" then list = o.k4 and { o.k4 }
    end
    if not list or #list == 0 then return false end
    return arm_list(list, mode)
end

-- A panel button was clicked. Returns false when nothing could be armed (caller falls back to
-- its plain highlight).
function QA.arm_src(src)
    if not D then return false end
    local mode = D.get_mode()
    if not mode or not can_arm_now(mode) then return false end
    local o = QA.options(mode, BALATRO_ADVISOR.result)
    local step = o and o.by_src and o.by_src[src]
    if not step then return false end
    return arm_list({ step }, mode)
end

-- [Space]: press the game's button for the armed step
function QA.confirm()
    local a = QA.armed
    if not a or not D then return false end
    local mode = D.get_mode()
    if mode ~= a.mode or D.signature(mode) ~= a.sig then
        QA.disarm()
        return false
    end
    if not ready() then return false end -- mid-animation: keep it armed
    if not allowed(a) then
        sound("cancel")
        return false
    end
    QA.armed = nil
    QA.block = { card = a.card, area = a.card and (a.area or a.card.area), t = now() }
    commit(a)
    D.render()
    return true
end

-- Called whenever the HUD re-reads the game state: drop a step whose state has moved on
function QA.on_state(mode, sig)
    local a = QA.armed
    if a and (a.mode ~= mode or a.sig ~= sig) then QA.disarm() end
end

-- Called every frame
function QA.update()
    local w = QA.want
    if not w or not D then return end
    local mode = D.get_mode()
    if mode ~= w.mode or now() - w.t > 2.5 then
        QA.want = nil
        return
    end
    if can_arm_now(mode) then
        QA.want = nil
        QA.press(w.key)
    end
end

return QA
