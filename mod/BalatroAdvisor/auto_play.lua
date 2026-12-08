-- Balatro Advisor - Auto-Play Mode Controller
-- Drives the advisor's recommendations automatically through quick_actions.lua (QA)
-- with smooth two-phase pacing (preselect -> brief visual beat -> confirm), automatic
-- Cash Out handling, and safety auto-pause on Ante 8 Win, Game Over, or stuck states.

local Auto = {
    enabled = false,
    cash_ready = false,
    saw_win_overlay = false,
}

local D = nil -- deps: qa, get_mode, signature, fresh, show_toast, on_toggle

local ARM_DELAY = 0.28
local CONFIRM_DELAY = 0.34
local CASH_OUT_DELAY = 0.45
local MAX_SAME_SIG_ATTEMPTS = 4
local MAX_SHOP_ACTIONS = 28

local phase_timer = 0
local last_sig = nil
local same_sig_attempts = 0
local shop_actions = 0
local in_shop = false
local was_round_eval = false

function Auto.init(deps)
    D = deps
end

local function reset_timers()
    phase_timer = 0
    last_sig = nil
    same_sig_attempts = 0
    shop_actions = 0
    in_shop = false
end

function Auto.is_enabled()
    return Auto.enabled == true
end

function Auto.set_enabled(flag, toast_msg, toast_sub, toast_col)
    local next_val = (flag == true)
    if next_val == Auto.enabled then return Auto.enabled end
    Auto.enabled = next_val
    reset_timers()
    if not next_val and D and D.qa then
        D.qa.disarm(true)
    end
    if D and D.on_toggle then
        pcall(D.on_toggle, next_val)
    end
    if toast_msg and D and D.show_toast then
        pcall(D.show_toast, toast_msg, toast_sub, toast_col, 2.0)
    end
    return Auto.enabled
end

function Auto.toggle(is_touch)
    if not Auto.enabled then
        if not (G and G.STAGES and G.STAGE == G.STAGES.RUN) then
            if D and D.show_toast then
                pcall(D.show_toast, "START A RUN FIRST", "Auto Play works inside a run", G and G.C and G.C.ORANGE, 1.8)
            end
            return false
        end
        if G and G.STATES and G.STATE == G.STATES.GAME_OVER then
            return false
        end
        return Auto.set_enabled(
            true,
            "AUTO PLAY: ON",
            is_touch and "Tap STOP AUTO anytime to take over" or "Press [A] or click STOP AUTO anytime",
            G and G.C and G.C.GREEN
        )
    else
        return Auto.set_enabled(
            false,
            "AUTO PLAY: OFF",
            "Manual control restored",
            G and G.C and G.C.ORANGE
        )
    end
end

function Auto.on_round_eval_row(config)
    if config and config.name == "bottom" then
        Auto.cash_ready = true
    end
end

local function is_event_queue_busy()
    local q = G and G.E_MANAGER and G.E_MANAGER.queues and G.E_MANAGER.queues.base
    if not q then return false end
    for i = 1, #q do
        local ev = q[i]
        if ev and ev.blocking and not ev.complete then
            return true
        end
    end
    return false
end

local function is_game_busy()
    if not G or not G.GAME then return true end
    if G.CONTROLLER and G.CONTROLLER.locked then return true end
    if G.GAME.STOP_USE and G.GAME.STOP_USE > 0 then return true end
    if G.screenwipe then return true end
    if G.play and G.play.cards and #G.play.cards > 0 then return true end
    if is_event_queue_busy() then return true end
    return false
end

local function try_safe_fallback(mode, qa)
    if mode == "HAND" then
        if qa.arm_src("play") then return true end
        if qa.arm_src("second") then return true end
    elseif mode == "SHOP" then
        if G and G.shop and G.FUNCS and G.FUNCS.toggle_shop then
            pcall(G.FUNCS.toggle_shop)
            return true
        end
    elseif mode and mode ~= "BLIND_SELECT" then
        if G and G.pack_cards and G.pack_cards.cards and G.pack_cards.cards[1]
            and G.FUNCS and G.FUNCS.skip_booster then
            pcall(G.FUNCS.skip_booster)
            return true
        end
    end
    return false
end

function Auto.update(dt)
    if not D then return end

    -- Track whether we are on a fresh run (resets win-overlay guard between runs)
    if not (G and G.STAGES and G.STAGE == G.STAGES.RUN) then
        Auto.saw_win_overlay = false
        Auto.cash_ready = false
        was_round_eval = false
        if Auto.enabled then
            Auto.set_enabled(false)
        end
        return
    end

    -- Reset cash_ready cleanly when leaving ROUND_EVAL
    local is_round_eval = (G.STATES and G.STATE == G.STATES.ROUND_EVAL) == true
    if not is_round_eval and was_round_eval then
        Auto.cash_ready = false
    end
    was_round_eval = is_round_eval

    if not Auto.enabled then return end

    -- Auto-pause on Game Over
    if G.STATES and G.STATE == G.STATES.GAME_OVER then
        Auto.set_enabled(false, "AUTO PLAY: OFF", "Run ended", G.C and G.C.RED)
        return
    end

    -- Auto-pause once on Ante 8 Victory overlay so the player can choose Endless or Main Menu
    if G.GAME and G.GAME.won == true and G.OVERLAY_MENU and not Auto.saw_win_overlay then
        Auto.saw_win_overlay = true
        Auto.set_enabled(false, "ANTE 8 WON! AUTO PAUSED", "Click Endless & turn Auto back ON to keep going", G.C and G.C.GOLD)
        return
    end

    -- Hands-off while any overlay, pause screen, or mod config UI is open
    if G.OVERLAY_MENU or G.ACTIVE_MOD_UI or (G.SETTINGS and G.SETTINGS.paused) then
        phase_timer = 0
        return
    end

    -- Wait for all animations and blocking events to finish
    if is_game_busy() then
        phase_timer = 0
        return
    end

    local step_dt = math.min(dt or 0.016, 0.1)

    -- Handle Cash Out screen (ROUND_EVAL)
    if is_round_eval then
        local has_btn = Auto.cash_ready
            or (G.round_eval and G.round_eval.get_UIE_by_ID and G.round_eval:get_UIE_by_ID("cash_out_button") ~= nil)
        if G.round_eval and has_btn and G.FUNCS and G.FUNCS.cash_out then
            phase_timer = phase_timer + step_dt
            if phase_timer >= CASH_OUT_DELAY then
                phase_timer = 0
                Auto.cash_ready = false
                pcall(G.FUNCS.cash_out, { config = {} })
            end
        end
        return
    end

    local mode = D.get_mode()
    if not mode then
        phase_timer = 0
        in_shop = false
        shop_actions = 0
        return
    end

    -- Track per-shop action count so weird infinite-money setups can never loop forever
    if mode == "SHOP" then
        if not in_shop then
            in_shop = true
            shop_actions = 0
        end
    else
        in_shop = false
        shop_actions = 0
    end

    local qa = D.qa
    if not qa or not qa.ready() then
        phase_timer = 0
        return
    end

    -- Wait until advisor analysis matches the live screen state
    if not D.fresh(mode) then
        phase_timer = 0
        return
    end

    local sig = D.signature(mode)
    if sig ~= last_sig then
        last_sig = sig
        same_sig_attempts = 0
        phase_timer = 0
    end

    -- Phase 2: Step is already armed -> brief visual beat -> confirm!
    if qa.armed then
        phase_timer = phase_timer + step_dt
        if phase_timer >= CONFIRM_DELAY then
            phase_timer = 0
            local ok = qa.confirm()
            if ok then
                if mode == "SHOP" then
                    shop_actions = shop_actions + 1
                    if shop_actions >= MAX_SHOP_ACTIONS then
                        if G.shop and G.FUNCS and G.FUNCS.toggle_shop then
                            pcall(G.FUNCS.toggle_shop)
                        end
                        shop_actions = 0
                    end
                end
            else
                same_sig_attempts = same_sig_attempts + 1
                if same_sig_attempts >= MAX_SAME_SIG_ATTEMPTS then
                    Auto.set_enabled(false, "AUTO PAUSED", "Manual step needed", G.C and G.C.ORANGE)
                end
            end
        end
        return
    end

    -- Phase 1: Nothing armed yet -> brief settle beat -> preselect recommended step [1]
    phase_timer = phase_timer + step_dt
    if phase_timer < ARM_DELAY then return end
    phase_timer = 0

    same_sig_attempts = same_sig_attempts + 1
    if same_sig_attempts > MAX_SAME_SIG_ATTEMPTS then
        Auto.set_enabled(false, "AUTO PAUSED", "Manual step needed", G.C and G.C.ORANGE)
        return
    end

    local armed = qa.press("1")
    if not armed and same_sig_attempts >= 2 then
        try_safe_fallback(mode, qa)
    end
end

return Auto
