-- Unit tests for Auto-Play Mode controller (mod/BalatroAdvisor/auto_play.lua)
local mod_dir = arg[1] or "mod/BalatroAdvisor"
local Auto = assert(loadfile(mod_dir .. "/auto_play.lua"))()

local function check(name, cond, detail)
    if not cond then
        error("FAIL: " .. name .. (detail and (" (" .. tostring(detail) .. ")") or ""))
    end
    print(string.format("ok   %-58s %s", name, detail or ""))
end

local function make_env()
    local log = { press = 0, confirm = 0, cash_out = 0, toasts = {}, toggles = {} }
    local state = { mode = "HAND", sig = "sig1", fresh = true, qa_ready = true, armed = nil, press_ok = true, confirm_ok = true }
    G = {
        STAGE = 2,
        STAGES = { MAIN_MENU = 1, RUN = 2 },
        STATE = 1,
        STATES = { SELECTING_HAND = 1, ROUND_EVAL = 8, GAME_OVER = 4 },
        GAME = { won = false, STOP_USE = 0 },
        SETTINGS = { paused = false },
        CONTROLLER = { locked = false },
        E_MANAGER = { queues = { base = {} } },
        C = { GREEN = 1, ORANGE = 2, RED = 3, GOLD = 4 },
        FUNCS = {
            cash_out = function() log.cash_out = log.cash_out + 1; G.STATE = 5 end,
            toggle_shop = function() log.toggle_shop = (log.toggle_shop or 0) + 1 end,
        },
        round_eval = { get_UIE_by_ID = function(_, id) return id == "cash_out_button" and {} or nil end },
    }
    local qa = {
        armed = nil,
        ready = function() return state.qa_ready end,
        disarm = function() state.armed = nil end,
        press = function(k)
            log.press = log.press + 1
            if state.press_ok then state.armed = { key = k } end
            return state.press_ok
        end,
        arm_src = function() return false end,
        confirm = function()
            log.confirm = log.confirm + 1
            state.armed = nil
            return state.confirm_ok
        end,
    }
    setmetatable(qa, { __index = function(_, k) if k == "armed" then return state.armed end end })
    Auto.init({
        qa = qa,
        get_mode = function() return state.mode end,
        signature = function() return state.sig end,
        fresh = function() return state.fresh end,
        show_toast = function(t, s) log.toasts[#log.toasts + 1] = tostring(t) .. "|" .. tostring(s or "") end,
        on_toggle = function(v) log.toggles[#log.toggles + 1] = v end,
    })
    Auto.set_enabled(false)
    Auto.saw_win_overlay = false
    Auto.cash_ready = false
    return state, log, qa
end

local function tick(n, dt)
    for _ = 1, n do Auto.update(dt or 0.1) end
end

-- 1. Refuses to enable outside a run
do
    local _, log = make_env()
    G.STAGE = G.STAGES.MAIN_MENU
    local on = Auto.toggle(false)
    check("Refuses to enable on Main Menu", on == false and not Auto.is_enabled())
end

-- 2. Two-phase arm -> visual beat -> confirm cadence
do
    local state, log = make_env()
    Auto.toggle(false)
    check("Starts enabled inside a run", Auto.is_enabled())
    tick(2, 0.1) -- 0.2s < ARM_DELAY (0.28s)
    check("Waits settle delay before arming", log.press == 0 and log.confirm == 0)
    tick(2, 0.1) -- crosses 0.28s -> arms
    check("Arms [1] after settle delay", log.press == 1 and log.confirm == 0 and state.armed ~= nil)
    tick(2, 0.1) -- 0.2s < CONFIRM_DELAY (0.34s)
    check("Waits visual beat before confirming", log.confirm == 0)
    tick(2, 0.1) -- crosses 0.34s -> confirms
    check("Confirms armed step after beat", log.confirm == 1 and state.armed == nil)
end

-- 3. Pauses hands-off during blocking events or pause menu
do
    local _, log = make_env()
    Auto.toggle(false)
    G.E_MANAGER.queues.base = { { blocking = true, complete = false } }
    tick(10, 0.1)
    check("Hands-off while blocking event is running", log.press == 0 and log.confirm == 0)
    G.E_MANAGER.queues.base = {}
    G.SETTINGS.paused = true
    tick(10, 0.1)
    check("Hands-off while paused", log.press == 0 and log.confirm == 0)
end

-- 4. Automatically clicks Cash Out on ROUND_EVAL once tally finishes
do
    local state, log = make_env()
    state.mode = nil
    G.STATE = G.STATES.ROUND_EVAL
    Auto.toggle(false)
    Auto.on_round_eval_row({ name = "bottom" })
    tick(6, 0.1)
    check("Clicks Cash Out on ROUND_EVAL", log.cash_out == 1)
end

-- 5. Auto-pauses cleanly on Ante 8 Victory overlay, allows re-enabling in Endless
do
    local _, log = make_env()
    Auto.toggle(false)
    G.GAME.won = true
    G.OVERLAY_MENU = {}
    tick(1, 0.1)
    check("Auto-pauses on Ante 8 Victory overlay", not Auto.is_enabled())
    G.OVERLAY_MENU = nil
    Auto.toggle(false)
    tick(1, 0.1)
    check("Stays ON when re-enabled for Endless", Auto.is_enabled())
end

-- 6. Auto-pauses on Game Over and Main Menu
do
    make_env()
    Auto.toggle(false)
    G.STATE = G.STATES.GAME_OVER
    tick(1, 0.1)
    check("Auto-pauses on Game Over", not Auto.is_enabled())

    make_env()
    Auto.toggle(false)
    G.STAGE = G.STAGES.MAIN_MENU
    tick(1, 0.1)
    check("Auto-pauses on leaving run to Main Menu", not Auto.is_enabled())
end

-- 7. Stuck watchdog pauses safely if state never advances
do
    local state, log = make_env()
    state.press_ok = false
    Auto.toggle(false)
    tick(30, 0.1)
    check("Stuck watchdog pauses Auto safely", not Auto.is_enabled() and log.press >= 3)
end

print("\nALL AUTO-PLAY CHECKS PASS")
