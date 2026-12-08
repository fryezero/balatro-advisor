-- Balatro Advisor v5.0 - HUD, hotkeys, config UI and the background analysis runner
-- Supports both desktop Steamodded (SMODS) and standalone embedded builds (iOS/Android game.love).

if type(sendInfoMessage) ~= "function" then
    function sendInfoMessage(msg, tag) print("[" .. tostring(tag or "INFO") .. "] " .. tostring(msg)) end
end
if type(sendErrorMessage) ~= "function" then
    function sendErrorMessage(msg, tag) print("[" .. tostring(tag or "ERROR") .. "] " .. tostring(msg)) end
end

local is_mobile = (love and love.system and (love.system.getOS() == "iOS" or love.system.getOS() == "Android")) == true
local has_smods = (SMODS and SMODS.current_mod) ~= nil
local mod_path = has_smods and SMODS.current_mod.path or nil

local STANDALONE_CFG_FILE = "balatro_advisor_config.lua"
local function load_standalone_config()
    if love and love.filesystem and love.filesystem.getInfo and love.filesystem.getInfo(STANDALONE_CFG_FILE) then
        local ok, fn = pcall(love.filesystem.load, STANDALONE_CFG_FILE)
        if ok and type(fn) == "function" then
            local ok2, tbl = pcall(fn)
            if ok2 and type(tbl) == "table" then return tbl end
        end
    end
    return { enabled = true, goal_mode = "ANTE8", safe_farm = true, bp_micro = true, space_confirm = true }
end
local function save_config(cfg)
    if has_smods and SMODS.save_mod_config then
        pcall(SMODS.save_mod_config, SMODS.current_mod)
    elseif love and love.filesystem and love.filesystem.write then
        local body = string.format(
            "return { enabled = %s, goal_mode = %q, safe_farm = %s, bp_micro = %s, space_confirm = %s }\n",
            tostring(cfg.enabled ~= false),
            tostring(cfg.goal_mode or "ANTE8"),
            tostring(cfg.safe_farm ~= false),
            tostring(cfg.bp_micro ~= false),
            tostring(cfg.space_confirm ~= false)
        )
        pcall(love.filesystem.write, STANDALONE_CFG_FILE, body)
    end
end

local mod_config = has_smods
    and (SMODS.current_mod.config or { enabled = true, goal_mode = "ANTE8", safe_farm = true, bp_micro = true })
    or load_standalone_config()
if has_smods then SMODS.current_mod.config = mod_config end
if mod_config.enabled == nil then mod_config.enabled = true end
if mod_config.goal_mode == nil then mod_config.goal_mode = "ANTE8" end
if mod_config.safe_farm == nil then mod_config.safe_farm = true end
if mod_config.bp_micro == nil then mod_config.bp_micro = true end
if mod_config.space_confirm == nil then mod_config.space_confirm = true end -- configs saved before this option existed

local function load_mod_file(rel)
    if mod_path and mod_path ~= "" then
        local fn, err = loadfile(mod_path .. rel)
        if fn then return fn() end
        if not (love and love.filesystem and love.filesystem.load) then
            error(err)
        end
    end
    if love and love.filesystem and love.filesystem.load then
        local fn, err = love.filesystem.load("BalatroAdvisor/" .. rel)
        if fn then return fn() end
        error("Failed to load BalatroAdvisor/" .. rel .. ": " .. tostring(err))
    end
    return assert(loadfile((mod_path or "") .. rel))()
end

local FastSim = load_mod_file("fast_sim.lua")
local Engine = load_mod_file("advisor_engine.lua")
local ShopAdvisor = load_mod_file("shop_advisor.lua")
local ConsumableAdvisor = load_mod_file("consumable_advisor.lua")
local PackAdvisor = load_mod_file("pack_advisor.lua")
local BlindAdvisor = load_mod_file("blind_advisor.lua")
local QA = load_mod_file("quick_actions.lua")
local ok_auto, AutoPlay = pcall(load_mod_file, "auto_play.lua")
if not ok_auto then AutoPlay = nil end
local ok_sync, SaveSync = pcall(load_mod_file, "save_sync.lua")
if not ok_sync then SaveSync = nil end

Engine.set_fast_sim(FastSim)
Engine.set_config(mod_config)

BALATRO_ADVISOR = {
    fast_sim = FastSim,
    engine = Engine,
    shop = ShopAdvisor,
    consumable = ConsumableAdvisor,
    pack = PackAdvisor,
    blind = BlindAdvisor,
    quick = QA,
    auto = AutoPlay,
    save_sync = SaveSync,
    config = mod_config,
    result = nil,
    mode = nil, -- "HAND", "BLIND_SELECT", "SHOP", "BUFFOON_PACK", "TAROT_PACK", "PLANET_PACK", "SPECTRAL_PACK", "STANDARD_PACK"
    collapsed = false,
    last_sig = nil,
    co = nil,
    co_sig = nil,
    delay_timer = 0,
    sig_poll_timer = 0,
    hud = nil,
    mobile_dock = nil,
    auto_pill = nil,
    force_mobile_dock = false,
}

local function is_pack_mode(mode)
    return mode == "BUFFOON_PACK"
        or mode == "TAROT_PACK"
        or mode == "PLANET_PACK"
        or mode == "SPECTRAL_PACK"
        or mode == "STANDARD_PACK"
end

local function detect_smods_pack_mode()
    if not G.pack_cards or not G.pack_cards.cards or #G.pack_cards.cards == 0 then
        return nil
    end

    -- 1. Steamodded stores the opened booster card in SMODS.OPENED_BOOSTER
    local kind = SMODS and SMODS.OPENED_BOOSTER
        and SMODS.OPENED_BOOSTER.config
        and SMODS.OPENED_BOOSTER.config.center
        and SMODS.OPENED_BOOSTER.config.center.kind
    if kind == "Buffoon" then return "BUFFOON_PACK" end
    if kind == "Arcana" then return "TAROT_PACK" end
    if kind == "Celestial" then return "PLANET_PACK" end
    if kind == "Spectral" then return "SPECTRAL_PACK" end
    if kind == "Standard" then return "STANDARD_PACK" end

    -- 2. Fallback: infer pack type directly from the cards in G.pack_cards
    local has_joker, has_planet, has_tarot, has_spectral, has_playing = false, false, false, false, false
    for _, c in ipairs(G.pack_cards.cards) do
        local set = c.ability and c.ability.set
        if set == "Joker" then has_joker = true
        elseif set == "Planet" then has_planet = true
        elseif set == "Tarot" then has_tarot = true
        elseif set == "Spectral" then has_spectral = true
        elseif set == "Default" or set == "Enhanced" or (c.base and c.base.id) then has_playing = true
        end
    end
    if has_joker then return "BUFFOON_PACK" end
    if has_tarot then return "TAROT_PACK" end
    if has_spectral then return "SPECTRAL_PACK" end
    if has_planet then return "PLANET_PACK" end
    if has_playing then return "STANDARD_PACK" end
    return nil
end

local function get_active_mode()
    if not G then return nil end
    if G.STATE == G.STATES.SELECTING_HAND then
        if G.hand and G.hand.cards and #G.hand.cards > 0 then
            return "HAND"
        end
    elseif G.STATE == G.STATES.BLIND_SELECT then
        if G.GAME and G.GAME.blind_on_deck and G.GAME.round_resets then
            return "BLIND_SELECT"
        end
    elseif G.STATE == G.STATES.SHOP then
        if (G.shop_jokers and G.shop_jokers.cards)
            or (G.shop_booster and G.shop_booster.cards)
            or (G.shop_vouchers and G.shop_vouchers.cards) then
            return "SHOP"
        end
    elseif G.STATES.SMODS_BOOSTER_OPENED and G.STATE == G.STATES.SMODS_BOOSTER_OPENED then
        return detect_smods_pack_mode()
    elseif G.STATE == G.STATES.BUFFOON_PACK then
        if G.pack_cards and G.pack_cards.cards and #G.pack_cards.cards > 0 then
            return "BUFFOON_PACK"
        end
    elseif G.STATE == G.STATES.TAROT_PACK then
        if G.pack_cards and G.pack_cards.cards and #G.pack_cards.cards > 0 then
            return "TAROT_PACK"
        end
    elseif G.STATE == G.STATES.PLANET_PACK then
        if G.pack_cards and G.pack_cards.cards and #G.pack_cards.cards > 0 then
            return "PLANET_PACK"
        end
    elseif G.STATE == G.STATES.SPECTRAL_PACK then
        if G.pack_cards and G.pack_cards.cards and #G.pack_cards.cards > 0 then
            return "SPECTRAL_PACK"
        end
    elseif G.STATE == G.STATES.STANDARD_PACK then
        if G.pack_cards and G.pack_cards.cards and #G.pack_cards.cards > 0 then
            return "STANDARD_PACK"
        end
    end
    return nil
end

-- Lightweight fingerprint of the current decision state
local function compute_state_signature(mode)
    if not mode then return nil end

    local parts = {
        mode,
        tostring(G.GAME and G.GAME.dollars or 0),
        tostring(G.GAME and G.GAME.round_resets and G.GAME.round_resets.ante or 1),
        tostring(G.jokers and G.jokers.config and G.jokers.config.card_limit or 5),
        tostring(G.consumeables and G.consumeables.config and G.consumeables.config.card_limit or 2),
        tostring(G.consumeables and G.consumeables.cards and #G.consumeables.cards or 0),
    }

    if mode == "HAND" then
        parts[#parts + 1] = tostring(G.GAME and G.GAME.blind and G.GAME.blind.name or "")
        parts[#parts + 1] = tostring(G.GAME and G.GAME.blind and G.GAME.blind.chips or 0)
        parts[#parts + 1] = tostring(G.GAME and G.GAME.chips or 0)
        parts[#parts + 1] = tostring(G.GAME and G.GAME.current_round and G.GAME.current_round.hands_left or 0)
        parts[#parts + 1] = tostring(G.GAME and G.GAME.current_round and G.GAME.current_round.discards_left or 0)
        parts[#parts + 1] = tostring(G.GAME and G.GAME.current_round and G.GAME.current_round.discards_used or 0)
        parts[#parts + 1] = tostring(#(G.deck and G.deck.cards or {}))
        parts[#parts + 1] = "H:"
        for _, c in ipairs(G.hand.cards) do
            parts[#parts + 1] = tostring(c.sort_id or 0)
                .. ":" .. tostring(c.facing or "")
                .. ":" .. tostring(c.base and c.base.id or 0)
                .. ":" .. tostring(c.base and c.base.suit or "")
                .. ":" .. tostring(c.ability and c.ability.effect or "")
                .. ":" .. tostring(c.seal or "")
                .. ":" .. tostring(c.debuff and 1 or 0)
        end
        parts[#parts + 1] = "C:"
        if G.consumeables and G.consumeables.cards then
            for _, c in ipairs(G.consumeables.cards) do
                parts[#parts + 1] = tostring(c.sort_id or 0)
                    .. ":" .. tostring(c.config and c.config.center and c.config.center.key or "")
                    .. ":" .. tostring(c.debuff and 1 or 0)
            end
        end
    elseif mode == "BLIND_SELECT" then
        local rr = G.GAME and G.GAME.round_resets
        parts[#parts + 1] = "BS:"
            .. tostring(G.GAME and G.GAME.blind_on_deck or "")
            .. ":" .. tostring(rr and rr.blind_tags and rr.blind_tags.Small or "")
            .. ":" .. tostring(rr and rr.blind_tags and rr.blind_tags.Big or "")
            .. ":" .. tostring(rr and rr.blind_choices and rr.blind_choices.Boss or "")
            .. ":" .. tostring(rr and rr.boss_rerolled and 1 or 0)
            .. ":" .. tostring(G.GAME and G.GAME.tags and #G.GAME.tags or 0)
            .. ":" .. tostring(G.GAME and G.GAME.skips or 0)
            .. ":" .. tostring(G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_directors_cut and 1 or 0)
            .. ":" .. tostring(G.GAME and G.GAME.used_vouchers and G.GAME.used_vouchers.v_retcon and 1 or 0)
    elseif mode == "SHOP" then
        parts[#parts + 1] = "SJ:"
        if G.shop_jokers and G.shop_jokers.cards then
            for _, c in ipairs(G.shop_jokers.cards) do
                parts[#parts + 1] = tostring(c.sort_id or 0)
                    .. ":" .. tostring(c.cost or 0)
                    .. ":" .. tostring(c.facing or "")
                    .. ":" .. tostring(c.ability and c.ability.set or "")
            end
        end
        parts[#parts + 1] = "SB:"
        if G.shop_booster and G.shop_booster.cards then
            for _, c in ipairs(G.shop_booster.cards) do
                parts[#parts + 1] = tostring(c.sort_id or 0)
                    .. ":" .. tostring(c.cost or 0)
                    .. ":" .. tostring(c.facing or "")
            end
        end
        parts[#parts + 1] = "SV:"
        if G.shop_vouchers and G.shop_vouchers.cards then
            for _, c in ipairs(G.shop_vouchers.cards) do
                parts[#parts + 1] = tostring(c.sort_id or 0)
                    .. ":" .. tostring(c.cost or 0)
                    .. ":" .. tostring(c.facing or "")
            end
        end
    else
        -- Booster pack states
        parts[#parts + 1] = "PC:" .. tostring(G.GAME and G.GAME.pack_choices or 0)
        parts[#parts + 1] = "P:"
        if G.pack_cards and G.pack_cards.cards then
            for _, c in ipairs(G.pack_cards.cards) do
                parts[#parts + 1] = tostring(c.sort_id or 0)
                    .. ":" .. tostring(c.facing or "")
                    .. ":" .. tostring(c.ability and c.ability.set or "")
                    .. ":" .. tostring(c.config and c.config.center and c.config.center.key or "")
                    .. ":" .. tostring(c.base and c.base.id or 0)
                    .. ":" .. tostring(c.seal or "")
            end
        end
        if (mode == "TAROT_PACK" or mode == "SPECTRAL_PACK") and G.hand and G.hand.cards then
            parts[#parts + 1] = "PH:"
            for _, c in ipairs(G.hand.cards) do
                parts[#parts + 1] = tostring(c.sort_id or 0)
                    .. ":" .. tostring(c.facing or "")
                    .. ":" .. tostring(c.base and c.base.id or 0)
                    .. ":" .. tostring(c.base and c.base.suit or "")
                    .. ":" .. tostring(c.ability and c.ability.effect or "")
                    .. ":" .. tostring(c.seal or "")
            end
        end
    end

    parts[#parts + 1] = "J:"
    if G.jokers and G.jokers.cards then
        for _, j in ipairs(G.jokers.cards) do
            parts[#parts + 1] = tostring(j.sort_id or 0)
                .. ":" .. tostring(j.sell_cost or 0)
                .. ":" .. tostring(j.debuff and 1 or 0)
                .. ":" .. tostring(j.ability and j.ability.invis_rounds or 0)
                .. ":" .. tostring(j.ability and j.ability.perish_tally or 0)
        end
    end
    return table.concat(parts, "|")
end

local function is_touch_ui()
    return is_mobile or BALATRO_ADVISOR.force_mobile_dock == true
end

-- Measure open widescreen space to the right of Balatro's G.ROOM_ATTACH (e.g. ~4.0 tiles on iPhone 19.5:9)
local function get_mobile_right_space()
    if not is_touch_ui() then return 0 end
    if not (love and love.graphics and love.graphics.getWidth and G and G.TILESIZE and G.TILESCALE and G.ROOM and G.TILE_W) then
        return 0
    end
    local px_per_tile = G.TILESIZE * G.TILESCALE
    if px_per_tile <= 0 then return 0 end
    local screen_w = love.graphics.getWidth() / px_per_tile
    return screen_w - (G.ROOM.T.x or 0) - G.TILE_W
end

local function use_mobile_side_dock()
    return is_touch_ui() and get_mobile_right_space() >= 2.2
end

function BALATRO_ADVISOR.hide_hud()
    if BALATRO_ADVISOR.hud then
        pcall(function() BALATRO_ADVISOR.hud:remove() end)
        BALATRO_ADVISOR.hud = nil
    end
    if BALATRO_ADVISOR.mobile_dock then
        pcall(function() BALATRO_ADVISOR.mobile_dock:remove() end)
        BALATRO_ADVISOR.mobile_dock = nil
    end
end

-- Panel button text with its hotkey: "[1] ..." for the recommended step, "[2]"/"[4]" for the
-- alternatives, and "[Space] ..." once that button's step is preselected and waiting for confirmation.
-- On touch devices (iOS/Android), tapping an armed button a second time confirms it directly!
local function hk(src, text)
    local a = QA.armed
    if a and a.src == src then
        return (is_touch_ui() and "TAP: " or "[Space] ") .. tostring(a.label or text)
    end
    if is_touch_ui() then return text end
    local k = QA.key_for(src)
    return (k and ("[" .. k .. "] ") or "") .. text
end

local function auto_toggle_button(scale, padding)
    if not AutoPlay then return nil end
    local on = AutoPlay.is_enabled()
    local lbl = on
        and (is_touch_ui() and "STOP AUTO" or "[A] STOP")
        or (is_touch_ui() and "Auto" or "[A] Auto")
    return {
        n = G.UIT.C,
        config = {
            align = "cm",
            colour = on and G.C.RED or G.C.BOOSTER,
            r = 0.1,
            padding = padding or 0.06,
            minw = on and (is_touch_ui() and 1.10 or 0.95) or (is_touch_ui() and 0.72 or 0.85),
            emboss = 0.04,
            button = "advisor_toggle_auto",
            hover = true,
        },
        nodes = {
            { n = G.UIT.T, config = { text = lbl, scale = scale or 0.27, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
        },
    }
end

local function mode_toggle_button(scale, padding)
    if not is_mobile then return nil end
    local is_end = (mod_config.goal_mode == "ENDLESS")
    return {
        n = G.UIT.C,
        config = {
            align = "cm",
            colour = is_end and G.C.PURPLE or G.C.BLUE,
            r = 0.1,
            padding = padding or 0.06,
            minw = 0.85,
            emboss = 0.04,
            button = "advisor_toggle_goal_mode",
            hover = true,
        },
        nodes = {
            { n = G.UIT.T, config = { text = is_end and "Endless" or "Ante8", scale = scale or 0.27, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
        },
    }
end

local function sync_button(scale, padding)
    if not (SaveSync and SaveSync.is_configured()) then return nil end
    return {
        n = G.UIT.C,
        config = {
            align = "cm",
            colour = G.C.GREEN,
            r = 0.1,
            padding = padding or 0.06,
            minw = 0.65,
            emboss = 0.04,
            button = "advisor_sync_now",
            hover = true,
        },
        nodes = {
            { n = G.UIT.T, config = { text = "Sync", scale = scale or 0.27, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
        },
    }
end

-- Button for a recommended step that has no button of its own (reroll, next round, skip, play blind)
local function extra_step_button(scale, padding)
    local step, is_armed = QA.extra_step()
    if not step then return nil end
    local prefix = is_armed and (is_mobile and "TAP: " or "[Space] ") or (is_mobile and "" or "[1] ")
    return {
        n = G.UIT.C,
        config = {
            align = "cm",
            colour = is_armed and G.C.GREEN or G.C.BLUE,
            r = 0.1,
            padding = padding or 0.06,
            minw = 1.2,
            emboss = 0.04,
            button = "advisor_arm_recommended",
            hover = true,
        },
        nodes = {
            { n = G.UIT.T, config = { text = prefix .. step.label, scale = scale or 0.29, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
        },
    }
end

local function build_shop_hud_definition(res)
    local header_color = G.C.GREY
    if res.action == "BUY" or res.action == "PICK" then
        header_color = G.C.GREEN
    elseif res.action == "SWAP" or res.action == "REROLL" then
        header_color = G.C.ORANGE
    elseif res.action == "SELL" then
        header_color = G.C.RED
    elseif res.action == "SKIP" then
        header_color = G.C.BLUE
    end

    local btn_nodes = {}

    if res.buy_card then
        local lbl = hk("buy", res.is_pack and "Focus Pick" or "Focus Buy")
        btn_nodes[#btn_nodes + 1] = {
            n = G.UIT.C,
            config = {
                align = "cm",
                colour = G.C.GREEN,
                r = 0.1,
                padding = 0.06,
                minw = 1.45,
                emboss = 0.04,
                button = "advisor_arm_buy",
                hover = true,
            },
            nodes = {
                { n = G.UIT.T, config = { text = lbl, scale = 0.29, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        }
    end

    if res.sell_card then
        btn_nodes[#btn_nodes + 1] = {
            n = G.UIT.C,
            config = {
                align = "cm",
                colour = G.C.RED,
                r = 0.1,
                padding = 0.06,
                minw = 1.45,
                emboss = 0.04,
                button = "advisor_arm_sell",
                hover = true,
            },
            nodes = {
                { n = G.UIT.T, config = { text = hk("sell", "Focus Sell"), scale = 0.29, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        }
    end

    if res.joker_opt then
        local pfx = is_mobile and "" or "[3] "
        local jlbl = res.joker_opt.phase_label and (pfx .. res.joker_opt.phase_label) or (pfx .. "Sort Jokers")
        btn_nodes[#btn_nodes + 1] = {
            n = G.UIT.C,
            config = {
                align = "cm",
                colour = G.C.ORANGE,
                r = 0.1,
                padding = 0.06,
                minw = 1.35,
                emboss = 0.04,
                button = "advisor_sort_jokers",
                hover = true,
            },
            nodes = {
                { n = G.UIT.T, config = { text = jlbl, scale = 0.29, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        }
    end

    local extra_btn = extra_step_button()
    if extra_btn then btn_nodes[#btn_nodes + 1] = extra_btn end

    local mbtn = mode_toggle_button(0.27, 0.06)
    if mbtn then btn_nodes[#btn_nodes + 1] = mbtn end
    local abtn = auto_toggle_button(0.27, 0.06)
    if abtn then btn_nodes[#btn_nodes + 1] = abtn end
    local sbtn = sync_button(0.27, 0.06)
    if sbtn then btn_nodes[#btn_nodes + 1] = sbtn end

    btn_nodes[#btn_nodes + 1] = {
        n = G.UIT.C,
        config = {
            align = "cm",
            colour = G.C.GREY,
            r = 0.1,
            padding = 0.06,
            minw = is_mobile and 0.65 or 0.50,
            emboss = 0.04,
            button = "advisor_toggle_collapse",
            hover = true,
        },
        nodes = {
            { n = G.UIT.T, config = { text = is_mobile and "Hide" or "[H]", scale = 0.28, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
        },
    }

    local rows = {
        {
            n = G.UIT.R,
            config = { align = "cm", colour = header_color, r = 0.08, padding = 0.05, minw = 5.4 },
            nodes = {
                { n = G.UIT.T, config = { text = res.headline or "Shop Advisor", scale = 0.31, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        },
    }

    if res.subline and res.subline ~= "" then
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.02 },
            nodes = {
                { n = G.UIT.T, config = { text = res.subline, scale = 0.26, colour = G.C.UI.TEXT_LIGHT } },
            },
        }
    end

    if not use_mobile_side_dock() then
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.03 },
            nodes = btn_nodes,
        }
    end

    return {
        n = G.UIT.ROOT,
        config = {
            align = "cm",
            colour = G.C.DYN_UI.DARK,
            outline = 1,
            outline_colour = G.C.DYN_UI.BOSS_MAIN,
            r = 0.14,
            padding = 0.08,
            emboss = 0.05,
        },
        nodes = rows,
    }
end

local function build_pack_hud_definition(res)
    local is_compact = (res.pack_type == "TAROT" or res.pack_type == "SPECTRAL")
    local header_color = G.C.GREEN
    if res.action == "SKIP" then
        header_color = G.C.BLUE
    elseif is_compact then
        header_color = G.C.PURPLE
    end

    local has_targets = res.targets and #res.targets > 0

    if is_compact then
        -- Ultra-compact 2-row layout for Arcana/Spectral packs so it fits cleanly
        -- between G.jokers and the raised G.hand with zero overlap!
        local top_cols = {
            {
                n = G.UIT.C,
                config = { align = "cm", colour = header_color, r = 0.08, padding = 0.045, minw = 3.2 },
                nodes = {
                    { n = G.UIT.T, config = { text = res.headline or "Pack Advisor", scale = 0.28, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
                },
            },
        }

        if not use_mobile_side_dock() then
            if res.action == "PICK" and res.pick_card then
                local lbl = hk("pick", (res.is_death and has_targets) and "Align Death"
                    or (has_targets and "Prep" or "Focus"))
                top_cols[#top_cols + 1] = {
                    n = G.UIT.C,
                    config = {
                        align = "cm",
                        colour = G.C.GREEN,
                        r = 0.08,
                        padding = 0.045,
                        minw = 1.05,
                        emboss = 0.03,
                        button = "advisor_arm_pick",
                        hover = true,
                    },
                    nodes = {
                        { n = G.UIT.T, config = { text = lbl, scale = 0.27, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
                    },
                }
            end

            local extra_btn = extra_step_button(0.27, 0.045)
            if extra_btn then top_cols[#top_cols + 1] = extra_btn end

            local abtn_p = auto_toggle_button(0.25, 0.045)
            if abtn_p then top_cols[#top_cols + 1] = abtn_p end

            top_cols[#top_cols + 1] = {
                n = G.UIT.C,
                config = {
                    align = "cm",
                    colour = G.C.GREY,
                    r = 0.08,
                    padding = 0.045,
                    minw = is_mobile and 0.60 or 0.42,
                    emboss = 0.03,
                    button = "advisor_toggle_collapse",
                    hover = true,
                },
                nodes = {
                    { n = G.UIT.T, config = { text = is_mobile and "Hide" or "[H]", scale = 0.26, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
                },
            }
        end

        local rows = {
            { n = G.UIT.R, config = { align = "cm", padding = 0.02 }, nodes = top_cols },
        }
        if res.subline and res.subline ~= "" then
            rows[#rows + 1] = {
                n = G.UIT.R,
                config = { align = "cm", padding = 0.01 },
                nodes = {
                    { n = G.UIT.T, config = { text = res.subline, scale = 0.24, colour = G.C.UI.TEXT_LIGHT } },
                },
            }
        end

        return {
            n = G.UIT.ROOT,
            config = {
                align = "cm",
                colour = G.C.DYN_UI.DARK,
                outline = 1,
                outline_colour = G.C.DYN_UI.BOSS_MAIN,
                r = 0.12,
                padding = 0.045,
                emboss = 0.04,
            },
            nodes = rows,
        }
    end

    local btn_nodes = {}
    if res.action == "PICK" and res.pick_card then
        local lbl = hk("pick", "Focus Pick")
        btn_nodes[#btn_nodes + 1] = {
            n = G.UIT.C,
            config = {
                align = "cm",
                colour = G.C.GREEN,
                r = 0.1,
                padding = 0.06,
                minw = 1.65,
                emboss = 0.04,
                button = "advisor_arm_pick",
                hover = true,
            },
            nodes = {
                { n = G.UIT.T, config = { text = lbl, scale = 0.29, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        }
    end

    local extra_btn = extra_step_button()
    if extra_btn then btn_nodes[#btn_nodes + 1] = extra_btn end

    local mbtn = mode_toggle_button(0.27, 0.06)
    if mbtn then btn_nodes[#btn_nodes + 1] = mbtn end
    local abtn = auto_toggle_button(0.27, 0.06)
    if abtn then btn_nodes[#btn_nodes + 1] = abtn end
    local sbtn = sync_button(0.27, 0.06)
    if sbtn then btn_nodes[#btn_nodes + 1] = sbtn end

    btn_nodes[#btn_nodes + 1] = {
        n = G.UIT.C,
        config = {
            align = "cm",
            colour = G.C.GREY,
            r = 0.1,
            padding = 0.06,
            minw = is_mobile and 0.65 or 0.50,
            emboss = 0.04,
            button = "advisor_toggle_collapse",
            hover = true,
        },
        nodes = {
            { n = G.UIT.T, config = { text = is_mobile and "Hide" or "[H]", scale = 0.28, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
        },
    }

    local rows = {
        {
            n = G.UIT.R,
            config = { align = "cm", colour = header_color, r = 0.08, padding = 0.05, minw = 5.4 },
            nodes = {
                { n = G.UIT.T, config = { text = res.headline or "Pack Advisor", scale = 0.31, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        },
    }

    if res.subline and res.subline ~= "" then
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.02 },
            nodes = {
                { n = G.UIT.T, config = { text = res.subline, scale = 0.26, colour = G.C.UI.TEXT_LIGHT } },
            },
        }
    end

    if not use_mobile_side_dock() then
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.03 },
            nodes = btn_nodes,
        }
    end

    return {
        n = G.UIT.ROOT,
        config = {
            align = "cm",
            colour = G.C.DYN_UI.DARK,
            outline = 1,
            outline_colour = G.C.DYN_UI.BOSS_MAIN,
            r = 0.14,
            padding = 0.07,
            emboss = 0.05,
        },
        nodes = rows,
    }
end

local function build_blind_select_hud_definition(res)
    local header_color = G.C.GREEN
    if res.action == "SKIP_TAG" then
        header_color = G.C.ORANGE
    elseif res.action == "REROLL_BOSS" or res.action == "WARN_BOSS" then
        header_color = G.C.RED
    end

    local top_cols = {
        {
            n = G.UIT.C,
            config = { align = "cm", colour = header_color, r = 0.08, padding = 0.045, minw = 4.2 },
            nodes = {
                { n = G.UIT.T, config = { text = res.headline or "Blind Advisor", scale = 0.28, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        },
    }
    if not use_mobile_side_dock() then
        if res.joker_opt and res.joker_opt.phase_label then
            top_cols[#top_cols + 1] = {
                n = G.UIT.C,
                config = {
                    align = "cm",
                    colour = G.C.ORANGE,
                    r = 0.08,
                    padding = 0.045,
                    minw = 1.25,
                    emboss = 0.03,
                    button = "advisor_sort_jokers",
                    hover = true,
                },
                nodes = {
                    { n = G.UIT.T, config = { text = (is_mobile and "" or "[3] ") .. res.joker_opt.phase_label, scale = 0.26, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
                },
            }
        end
        local extra_btn = extra_step_button(0.27, 0.045)
        if extra_btn then top_cols[#top_cols + 1] = extra_btn end

        local mbtn_b = mode_toggle_button(0.25, 0.045)
        if mbtn_b then top_cols[#top_cols + 1] = mbtn_b end
        local abtn_b = auto_toggle_button(0.25, 0.045)
        if abtn_b then top_cols[#top_cols + 1] = abtn_b end
        local sbtn_b = sync_button(0.25, 0.045)
        if sbtn_b then top_cols[#top_cols + 1] = sbtn_b end

        top_cols[#top_cols + 1] = {
            n = G.UIT.C,
            config = {
                align = "cm",
                colour = G.C.GREY,
                r = 0.08,
                padding = 0.045,
                minw = is_mobile and 0.60 or 0.42,
                emboss = 0.03,
                button = "advisor_toggle_collapse",
                hover = true,
            },
            nodes = {
                { n = G.UIT.T, config = { text = is_mobile and "Hide" or "[H]", scale = 0.26, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        }
    end

    local rows = {
        { n = G.UIT.R, config = { align = "cm", padding = 0.02 }, nodes = top_cols },
    }
    if res.subline and res.subline ~= "" then
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.01 },
            nodes = {
                { n = G.UIT.T, config = { text = res.subline, scale = 0.24, colour = G.C.UI.TEXT_LIGHT } },
            },
        }
    end

    return {
        n = G.UIT.ROOT,
        config = {
            align = "cm",
            colour = G.C.DYN_UI.DARK,
            outline = 1,
            outline_colour = G.C.DYN_UI.BOSS_MAIN,
            r = 0.12,
            padding = 0.045,
            emboss = 0.04,
        },
        nodes = rows,
    }
end

local function build_hud_definition()
    local res = BALATRO_ADVISOR.result

    if BALATRO_ADVISOR.collapsed then
        return {
            n = G.UIT.ROOT,
            config = { align = "cm", colour = G.C.CLEAR },
            nodes = {
                {
                    n = G.UIT.R,
                    config = {
                        align = "cm",
                        colour = G.C.DYN_UI.MAIN,
                        r = 0.12,
                        padding = 0.08,
                        emboss = 0.04,
                        button = "advisor_toggle_collapse",
                        hover = true,
                    },
                    nodes = {
                        { n = G.UIT.T, config = { text = is_mobile and "Advisor" or "Advisor [H]", scale = 0.33, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
                    },
                },
            },
        }
    end

    if res and res.is_blind_select then
        return build_blind_select_hud_definition(res)
    end
    if res and res.is_shop then
        return build_shop_hud_definition(res)
    end
    if res and res.is_pack then
        return build_pack_hud_definition(res)
    end

    -- Hand selection UI
    local header_color = G.C.BLUE
    local headline = "Analyzing..."
    local cards_line = ""
    local subline = ""
    local bonus_line = ""

    if res and res.error then
        header_color = G.C.RED
        headline = res.error
    elseif res and res.best_play then
        local bp = res.best_play
        local play_cards = bp.ordered_cards or bp.cards
        local cr = res.cons_rec

        if res.action == "USE_CONSUMABLE" and cr then
            header_color = cr.beats_blind and G.C.PURPLE or G.C.RED
            if cr.is_rng_last_resort then
                headline = string.format("LAST RESORT: Use %s (%s)", cr.name, cr.note or "try luck!")
                cards_line = string.format("Without it: %s (%s) < Need %s", bp.hand_name, Engine.format_num(bp.min), Engine.format_num(res.needed))
                subline = is_mobile and "Tap Prep twice to use before playing the final hand!" or "Press [1] then [Space] before playing the final hand!"
            else
                local target_str = (#cr.targets > 0) and (" on " .. Engine.format_cards(cr.targets)) or ""
                local new_score_str = cr.score.min == cr.score.max
                    and Engine.format_num(cr.score.min)
                    or (Engine.format_num(cr.score.min) .. "-" .. Engine.format_num(cr.score.max))
                headline = string.format(
                    "USE %s%s -> %s (%s) - %s",
                    cr.name,
                    target_str,
                    cr.score.hand_name,
                    new_score_str,
                    cr.urgency_reason or "Use now!"
                )
                if cr.is_death and #cr.targets == 2 then
                    cards_line = string.format("Death: [%s] LEFT becomes copy of [%s] RIGHT", Engine.format_cards({ cr.targets[1] }), Engine.format_cards({ cr.targets[2] }))
                elseif #cr.targets > 0 then
                    cards_line = "Then play: " .. Engine.format_cards(cr.score.cards or play_cards)
                else
                    cards_line = "Then play: " .. Engine.format_cards(play_cards)
                end
                subline = string.format(
                    "Without %s: %s (%s)  |  Need: %s",
                    cr.name,
                    bp.hand_name,
                    Engine.format_num(bp.min),
                    Engine.format_num(res.needed)
                )
            end
        elseif (res.action == "FARM_DISCARD" or res.action == "FARM_PLAY") and res.farm_rec then
            header_color = G.C.GOLD
            local verb = (res.action == "FARM_DISCARD") and "FARM DISCARD" or "FARM PLAY"
            headline = string.format("SAFE %s: %s", verb, res.farm_rec.label)
            cards_line = ((res.action == "FARM_DISCARD") and "Farm discard: " or "Farm play: ") .. Engine.format_cards(res.farm_rec.cards)
            subline = string.format(
                "%s  |  Win guaranteed: %s (%s)",
                res.farm_rec.note or "Free value before winning!",
                bp.hand_name,
                Engine.format_num(bp.min)
            )
        elseif res.action == "DISCARD" and res.best_discard then
            header_color = G.C.ORANGE
            headline = string.format(
                "DISCARD %d -> EV ~%s (%s)",
                #res.best_discard.discards,
                Engine.format_num(res.best_discard.avg_ev),
                res.reason
            )
            cards_line = "Discard: " .. Engine.format_cards(res.best_discard.discards)
            subline = string.format(
                "Play now: %s (%s)  |  Need: %s",
                bp.hand_name,
                bp.has_face_down and ("~" .. Engine.format_num(bp.ev)) or Engine.format_num(bp.min),
                Engine.format_num(res.needed)
            )
        elseif res.action == "DIG_PLAY" and res.best_dig then
            header_color = G.C.PURPLE
            headline = string.format(
                "DIG PLAY %d (%s)",
                #res.best_dig.cards,
                res.reason
            )
            cards_line = "Play junk: " .. Engine.format_cards(res.best_dig.cards)
            subline = string.format(
                "Or play %s (%s)  |  Need: %s",
                bp.hand_name,
                bp.has_face_down and ("~" .. Engine.format_num(bp.ev)) or Engine.format_num(bp.min),
                Engine.format_num(res.needed)
            )
        else
            header_color = res.beats_blind and G.C.GREEN or G.C.BLUE
            local score_str
            if bp.has_face_down then
                score_str = "~" .. Engine.format_num(bp.ev)
            elseif bp.min == bp.max then
                score_str = Engine.format_num(bp.min)
            else
                score_str = Engine.format_num(bp.min) .. "-" .. Engine.format_num(bp.max)
            end
            headline = string.format(
                "PLAY: %s (%s) - %s",
                bp.hand_name,
                score_str,
                res.reason
            )
            cards_line = "Cards: " .. Engine.format_cards(play_cards)
            if bp.dumped and #bp.dumped > 0 then
                cards_line = cards_line .. "  (includes " .. Engine.format_cards(bp.dumped) .. " to draw new cards)"
            end
            if res.best_discard then
                subline = string.format(
                    "Alt discard %d (%s): EV ~%s  |  Need: %s",
                    #res.best_discard.discards,
                    res.best_discard.label,
                    Engine.format_num(res.best_discard.avg_ev),
                    Engine.format_num(res.needed)
                )
            else
                subline = string.format("Need: %s", Engine.format_num(res.needed))
            end
        end

        -- Bonus tip line (Boss tip, Joker sort, card order, or non-urgent clutch Tarot option)
        local tips = {}
        if res.clear_p and not res.beats_blind then
            tips[#tips + 1] = string.format("Chance to clear this blind: ~%d%%", math.floor(res.clear_p * 100 + 0.5))
        end
        if res.boss_tip then
            tips[#tips + 1] = res.boss_tip
        end
        if cr and cr.deck_improve then
            local tstr = (#cr.targets > 0) and (" on " .. Engine.format_cards(cr.targets)) or ""
            tips[#tips + 1] = string.format("Deck upgrade: use %s%s (%s)", cr.name, tstr, cr.note or "use now")
        elseif cr and res.action ~= "USE_CONSUMABLE" and not cr.is_rng_last_resort then
            local tstr = (#cr.targets > 0) and (" on " .. Engine.format_cards(cr.targets)) or ""
            tips[#tips + 1] = string.format(
                "Tarot option: %s%s -> %s (%s)",
                cr.name,
                tstr,
                Engine.format_num(cr.score.min),
                cr.beats_blind and "Wins!" or ("+" .. Engine.format_num(cr.gain_ev))
            )
        end
        if res.joker_opt then
            if res.joker_opt.phase_label then
                tips[#tips + 1] = "Phase Micro: " .. res.joker_opt.phase_label
            elseif (res.joker_opt.gain or 0) > 0 then
                tips[#tips + 1] = "Sort Jokers: +" .. Engine.format_num(res.joker_opt.gain)
            end
        end
        if res.card_opt then
            tips[#tips + 1] = "Auto card order: +" .. Engine.format_num(res.card_opt.gain)
        end
        if mod_config.goal_mode == "ENDLESS" then
            tips[#tips + 1] = "[Endless Mode]"
        end
        if #tips > 0 then
            bonus_line = table.concat(tips, "  |  ")
        end
    end

    local btn_nodes = {}

    if res and res.cons_rec then
        local cr = res.cons_rec
        btn_nodes[#btn_nodes + 1] = {
            n = G.UIT.C,
            config = {
                align = "cm",
                colour = cr.urgent and G.C.PURPLE or G.C.BOOSTER,
                r = 0.1,
                padding = 0.07,
                minw = 1.55,
                emboss = 0.04,
                button = "advisor_arm_cons",
                hover = true,
            },
            nodes = {
                { n = G.UIT.T, config = { text = hk("cons", "Prep " .. cr.name), scale = 0.29, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        }
    end

    if res and res.best_play and res.best_play.cards and #res.best_play.cards > 0 then
        local play_lbl = hk("play", (res.action == "FARM_DISCARD" or res.action == "FARM_PLAY") and "Win Now"
            or (res.card_opt and "Best Play +Order" or "Best Play"))
        btn_nodes[#btn_nodes + 1] = {
            n = G.UIT.C,
            config = {
                align = "cm",
                colour = res.action == "PLAY" and G.C.GREEN or G.C.BLUE,
                r = 0.1,
                padding = 0.07,
                minw = 1.45,
                emboss = 0.04,
                button = "advisor_arm_play",
                hover = true,
            },
            nodes = {
                { n = G.UIT.T, config = { text = play_lbl, scale = 0.29, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        }
    end

    if res and (res.action == "FARM_DISCARD" or res.action == "FARM_PLAY") and res.farm_rec then
        local flbl = hk("second", (res.action == "FARM_DISCARD")
            and ("Farm Discard (" .. #res.farm_rec.cards .. ")")
            or ("Farm Play (" .. #res.farm_rec.cards .. ")"))
        btn_nodes[#btn_nodes + 1] = {
            n = G.UIT.C,
            config = {
                align = "cm",
                colour = G.C.GOLD,
                r = 0.1,
                padding = 0.07,
                minw = 1.60,
                emboss = 0.04,
                button = "advisor_arm_second",
                hover = true,
            },
            nodes = {
                { n = G.UIT.T, config = { text = flbl, scale = 0.29, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        }
    elseif res and res.action == "DIG_PLAY" and res.best_dig then
        btn_nodes[#btn_nodes + 1] = {
            n = G.UIT.C,
            config = {
                align = "cm",
                colour = G.C.PURPLE,
                r = 0.1,
                padding = 0.07,
                minw = 1.55,
                emboss = 0.04,
                button = "advisor_arm_second",
                hover = true,
            },
            nodes = {
                { n = G.UIT.T, config = { text = hk("second", "Dig Play (" .. #res.best_dig.cards .. ")"), scale = 0.29, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        }
    elseif res and res.best_discard and res.best_discard.discards and #res.best_discard.discards > 0 and res.discards_left > 0 then
        btn_nodes[#btn_nodes + 1] = {
            n = G.UIT.C,
            config = {
                align = "cm",
                colour = res.action == "DISCARD" and G.C.RED or G.C.MULT,
                r = 0.1,
                padding = 0.07,
                minw = 1.55,
                emboss = 0.04,
                button = "advisor_arm_second",
                hover = true,
            },
            nodes = {
                { n = G.UIT.T, config = { text = hk("second", "Discard (" .. #res.best_discard.discards .. ")"), scale = 0.29, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        }
    end

    if res and res.joker_opt then
        local pfx = is_mobile and "" or "[3] "
        local jlbl = res.joker_opt.phase_label and (pfx .. res.joker_opt.phase_label) or (pfx .. "Sort Jokers")
        btn_nodes[#btn_nodes + 1] = {
            n = G.UIT.C,
            config = {
                align = "cm",
                colour = G.C.ORANGE,
                r = 0.1,
                padding = 0.07,
                minw = 1.35,
                emboss = 0.04,
                button = "advisor_sort_jokers",
                hover = true,
            },
            nodes = {
                { n = G.UIT.T, config = { text = jlbl, scale = 0.29, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        }
    end

    local mbtn_h = mode_toggle_button(0.27, 0.07)
    if mbtn_h then btn_nodes[#btn_nodes + 1] = mbtn_h end
    local abtn_h = auto_toggle_button(0.27, 0.07)
    if abtn_h then btn_nodes[#btn_nodes + 1] = abtn_h end
    local sbtn_h = sync_button(0.27, 0.07)
    if sbtn_h then btn_nodes[#btn_nodes + 1] = sbtn_h end

    btn_nodes[#btn_nodes + 1] = {
        n = G.UIT.C,
        config = {
            align = "cm",
            colour = G.C.GREY,
            r = 0.1,
            padding = 0.07,
            minw = is_mobile and 0.65 or 0.50,
            emboss = 0.04,
            button = "advisor_toggle_collapse",
            hover = true,
        },
        nodes = {
            { n = G.UIT.T, config = { text = is_mobile and "Hide" or "[H]", scale = 0.28, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
        },
    }

    local rows = {
        {
            n = G.UIT.R,
            config = { align = "cm", colour = header_color, r = 0.08, padding = 0.06, minw = 5.6 },
            nodes = {
                { n = G.UIT.T, config = { text = headline, scale = 0.32, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        },
    }

    if cards_line ~= "" then
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.03 },
            nodes = {
                { n = G.UIT.T, config = { text = cards_line, scale = 0.29, colour = G.C.JOKER_GREY } },
            },
        }
    end

    if subline ~= "" then
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.02 },
            nodes = {
                { n = G.UIT.T, config = { text = subline, scale = 0.27, colour = G.C.UI.TEXT_LIGHT } },
            },
        }
    end

    if bonus_line ~= "" then
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.02 },
            nodes = {
                { n = G.UIT.T, config = { text = bonus_line, scale = 0.28, colour = G.C.GOLD } },
            },
        }
    end

    if not use_mobile_side_dock() then
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.04 },
            nodes = btn_nodes,
        }
    end

    return {
        n = G.UIT.ROOT,
        config = {
            align = "cm",
            colour = G.C.DYN_UI.DARK,
            outline = 1,
            outline_colour = G.C.DYN_UI.BOSS_MAIN,
            r = 0.14,
            padding = 0.09,
            emboss = 0.06,
        },
        nodes = rows,
    }
end

-- Build a large, thumb-friendly vertical button for the mobile right-side control dock
local function make_dock_button(label, sublabel, colour, button_fn, width, height, text_scale)
    local text_rows = {
        {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.01 },
            nodes = {
                { n = G.UIT.T, config = { text = label, scale = text_scale or 0.35, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        },
    }
    if sublabel and sublabel ~= "" then
        text_rows[#text_rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.01 },
            nodes = {
                { n = G.UIT.T, config = { text = sublabel, scale = 0.24, colour = G.C.UI.TEXT_LIGHT } },
            },
        }
    end
    return {
        n = G.UIT.C,
        config = {
            align = "cm",
            colour = colour,
            r = 0.14,
            padding = 0.09,
            minw = width,
            minh = height,
            emboss = 0.06,
            button = button_fn,
            hover = true,
        },
        nodes = text_rows,
    }
end

local function trim_dock_label(s, max_len)
    s = tostring(s or "")
    if #s <= max_len then return s end
    return string.sub(s, 1, max_len - 1) .. "."
end

-- Right-side Mobile Thumb Control Dock: large, impossible-to-mis-tap vertical controls
-- living in the open widescreen margin to the right of Balatro's game board.
local function build_mobile_dock_definition(mode, res, dock_w)
    local btn_w = math.max(1.95, dock_w - 0.34)
    local has_sync = (SaveSync and SaveSync.is_configured()) == true
    local rows = {}

    if BALATRO_ADVISOR.collapsed then
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.05 },
            nodes = {
                make_dock_button("Show", "Advisor", G.C.BLUE, "advisor_toggle_collapse", btn_w, 0.90, 0.35),
            },
        }
        if AutoPlay then
            local auto_on = AutoPlay.is_enabled()
            rows[#rows + 1] = {
                n = G.UIT.R,
                config = { align = "cm", padding = 0.05 },
                nodes = {
                    make_dock_button(
                        auto_on and "STOP AUTO" or "Auto: OFF",
                        auto_on and "Playing..." or nil,
                        auto_on and G.C.RED or G.C.BOOSTER,
                        "advisor_toggle_auto",
                        btn_w,
                        auto_on and 0.85 or 0.70,
                        0.32
                    ),
                },
            }
        end
        if has_sync then
            rows[#rows + 1] = {
                n = G.UIT.R,
                config = { align = "cm", padding = 0.05 },
                nodes = {
                    make_dock_button("Sync", nil, G.C.GREEN, "advisor_sync_now", btn_w, 0.68, 0.31),
                },
            }
        end
        return {
            n = G.UIT.ROOT,
            config = {
                align = "cm",
                colour = G.C.DYN_UI.DARK,
                outline = 1,
                outline_colour = G.C.DYN_UI.BOSS_MAIN,
                r = 0.16,
                padding = 0.10,
                emboss = 0.06,
            },
            nodes = rows,
        }
    end

    local actions = {}
    local function add_action(item)
        actions[#actions + 1] = item
    end

    if res and not res.error then
        if mode == "HAND" then
            if res.cons_rec then
                local cr = res.cons_rec
                add_action({
                    primary = (res.action == "USE_CONSUMABLE"),
                    src = "cons",
                    label = trim_dock_label((cr.urgent and "Use " or "Prep ") .. tostring(cr.name or "Item"), 15),
                    colour = cr.urgent and G.C.PURPLE or G.C.BOOSTER,
                    button = "advisor_arm_cons",
                })
            end
            if res.best_play and res.best_play.cards and #res.best_play.cards > 0 then
                local is_play_primary = (res.action == "PLAY")
                    or (res.action ~= "DISCARD" and res.action ~= "USE_CONSUMABLE"
                        and res.action ~= "FARM_DISCARD" and res.action ~= "FARM_PLAY"
                        and res.action ~= "DIG_PLAY")
                local plbl = (res.action == "FARM_DISCARD" or res.action == "FARM_PLAY") and "Win Now"
                    or (res.card_opt and "Play +Order" or "Best Play")
                add_action({
                    primary = is_play_primary,
                    src = "play",
                    label = plbl,
                    colour = (res.action == "PLAY") and G.C.GREEN or G.C.BLUE,
                    button = "advisor_arm_play",
                })
            end
            if (res.action == "FARM_DISCARD" or res.action == "FARM_PLAY") and res.farm_rec then
                local flbl = (res.action == "FARM_DISCARD")
                    and ("Farm Disc (" .. #res.farm_rec.cards .. ")")
                    or ("Farm Play (" .. #res.farm_rec.cards .. ")")
                add_action({
                    primary = true,
                    src = "second",
                    label = flbl,
                    colour = G.C.GOLD,
                    button = "advisor_arm_second",
                })
            elseif res.action == "DIG_PLAY" and res.best_dig then
                add_action({
                    primary = true,
                    src = "second",
                    label = "Dig Play (" .. #res.best_dig.cards .. ")",
                    colour = G.C.PURPLE,
                    button = "advisor_arm_second",
                })
            elseif res.best_discard and res.best_discard.discards and #res.best_discard.discards > 0 and (res.discards_left or 0) > 0 then
                add_action({
                    primary = (res.action == "DISCARD"),
                    src = "second",
                    label = "Discard (" .. #res.best_discard.discards .. ")",
                    colour = (res.action == "DISCARD") and G.C.RED or G.C.MULT,
                    button = "advisor_arm_second",
                })
            end
            if res.joker_opt then
                add_action({
                    primary = false,
                    utility = true,
                    src = nil,
                    label = trim_dock_label(res.joker_opt.phase_label or "Sort Jokers", 15),
                    colour = G.C.ORANGE,
                    button = "advisor_sort_jokers",
                })
            end
        elseif mode == "SHOP" or mode == "BUFFOON_PACK" then
            if res.sell_card then
                add_action({
                    primary = (res.action == "SWAP" or res.action == "SELL"),
                    src = "sell",
                    label = (res.action == "SWAP") and "Sell First" or "Sell Joker",
                    colour = G.C.RED,
                    button = "advisor_arm_sell",
                })
            end
            if res.buy_card then
                add_action({
                    primary = (res.action == "BUY" or (res.is_pack and res.action ~= "SWAP" and res.action ~= "SELL")),
                    src = "buy",
                    label = res.is_pack and "Pick Joker" or "Focus Buy",
                    colour = G.C.GREEN,
                    button = "advisor_arm_buy",
                })
            end
            local step = QA.extra_step()
            if step then
                add_action({
                    primary = (res.action == "REROLL" or res.action == "SKIP" or (not res.buy_card and not res.sell_card)),
                    src = "extra",
                    label = trim_dock_label(step.label or "Continue", 15),
                    colour = G.C.BLUE,
                    button = "advisor_arm_recommended",
                })
            end
            if res.joker_opt then
                add_action({
                    primary = false,
                    utility = true,
                    src = nil,
                    label = trim_dock_label(res.joker_opt.phase_label or "Sort Jokers", 15),
                    colour = G.C.ORANGE,
                    button = "advisor_sort_jokers",
                })
            end
        elseif mode == "BLIND_SELECT" then
            local step = QA.extra_step()
            if step then
                local col = G.C.GREEN
                if res.action == "SKIP_TAG" then col = G.C.ORANGE
                elseif res.action == "REROLL_BOSS" or res.action == "WARN_BOSS" then col = G.C.RED end
                add_action({
                    primary = true,
                    src = "extra",
                    label = trim_dock_label(step.label or "Select Blind", 15),
                    colour = col,
                    button = "advisor_arm_recommended",
                })
            end
            if res.joker_opt and res.joker_opt.phase_label then
                add_action({
                    primary = false,
                    utility = true,
                    src = nil,
                    label = trim_dock_label(res.joker_opt.phase_label, 15),
                    colour = G.C.ORANGE,
                    button = "advisor_sort_jokers",
                })
            end
        else
            -- Arcana / Celestial / Spectral / Standard booster packs
            local has_targets = res.targets and #res.targets > 0
            if res.action == "PICK" and res.pick_card then
                local plbl = (res.is_death and has_targets) and "Align Death"
                    or (has_targets and "Prep Pick" or "Focus Pick")
                add_action({
                    primary = true,
                    src = "pick",
                    label = plbl,
                    colour = G.C.GREEN,
                    button = "advisor_arm_pick",
                })
            end
            local step = QA.extra_step()
            if step then
                add_action({
                    primary = (res.action == "SKIP"),
                    src = "extra",
                    label = trim_dock_label(step.label or "Skip Pack", 15),
                    colour = G.C.BLUE,
                    button = "advisor_arm_recommended",
                })
            end
        end
    end

    -- Promote the #1 recommended (primary) action to the top of the right thumb dock
    local ordered = {}
    for _, a in ipairs(actions) do
        if a.primary then ordered[#ordered + 1] = a end
    end
    for _, a in ipairs(actions) do
        if not a.primary and not a.utility then ordered[#ordered + 1] = a end
    end
    for _, a in ipairs(actions) do
        if not a.primary and a.utility then ordered[#ordered + 1] = a end
    end

    for idx, item in ipairs(ordered) do
        local is_hero = (idx == 1 and item.primary)
        local is_armed = (item.src ~= nil and QA.armed ~= nil and QA.armed.src == item.src)
        local lbl = item.label
        local sub = nil
        local col = item.colour
        if is_armed then
            lbl = "TAP: " .. trim_dock_label(QA.armed.label or item.label, 11)
            sub = "Tap to confirm"
            col = G.C.GREEN
        elseif is_hero then
            sub = "Recommended"
        end
        local h = is_hero and 1.12 or (item.utility and 0.74 or 0.86)
        local sc = is_hero and 0.37 or (item.utility and 0.31 or 0.34)
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.06 },
            nodes = {
                make_dock_button(lbl, sub, col, item.button, btn_w, h, sc),
            },
        }
    end

    -- Dedicated Auto-Play toggle button (big, clear, turns bright red STOP AUTO when active)
    if AutoPlay then
        local auto_on = AutoPlay.is_enabled()
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.05 },
            nodes = {
                make_dock_button(
                    auto_on and "STOP AUTO" or "Auto Play",
                    auto_on and "Tap to take over" or nil,
                    auto_on and G.C.RED or G.C.BOOSTER,
                    "advisor_toggle_auto",
                    btn_w,
                    auto_on and 0.88 or 0.68,
                    auto_on and 0.34 or 0.31
                ),
            },
        }
    end

    -- Utility row: Ante8/Endless + Sync (side by side, big thumb targets)
    local is_end = (mod_config.goal_mode == "ENDLESS")
    local mode_lbl = is_end and "Endless" or "Ante8"
    local mode_col = is_end and G.C.PURPLE or G.C.BLUE
    if has_sync then
        local half_w = (btn_w - 0.10) * 0.5
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.06 },
            nodes = {
                make_dock_button(mode_lbl, nil, mode_col, "advisor_toggle_goal_mode", half_w, 0.68, 0.29),
                { n = G.UIT.C, config = { minw = 0.10 } },
                make_dock_button("Sync", nil, G.C.GREEN, "advisor_sync_now", half_w, 0.68, 0.29),
            },
        }
    else
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.06 },
            nodes = {
                make_dock_button("Mode: " .. mode_lbl, nil, mode_col, "advisor_toggle_goal_mode", btn_w, 0.68, 0.30),
            },
        }
    end

    -- Bottom Hide button (always easy to tap, cleanly separated from Play/Discard)
    rows[#rows + 1] = {
        n = G.UIT.R,
        config = { align = "cm", padding = 0.05 },
        nodes = {
            make_dock_button("Hide", nil, G.C.GREY, "advisor_toggle_collapse", btn_w, 0.60, 0.29),
        },
    }

    return {
        n = G.UIT.ROOT,
        config = {
            align = "cm",
            colour = G.C.DYN_UI.DARK,
            outline = 1,
            outline_colour = G.C.DYN_UI.BOSS_MAIN,
            r = 0.16,
            padding = 0.11,
            emboss = 0.06,
        },
        nodes = rows,
    }
end

function BALATRO_ADVISOR.hide_auto_pill()
    if BALATRO_ADVISOR.auto_pill then
        pcall(function() BALATRO_ADVISOR.auto_pill:remove() end)
        BALATRO_ADVISOR.auto_pill = nil
    end
end

-- Persistent floating STOP AUTO kill-switch while Auto Play is running between decision screens
-- (e.g. during card animations, scoring, or Cash Out) so you can stop Auto at any millisecond!
function BALATRO_ADVISOR.sync_auto_pill()
    local need_pill = AutoPlay and AutoPlay.is_enabled()
        and not BALATRO_ADVISOR.headless
        and not BALATRO_ADVISOR.hud
        and not BALATRO_ADVISOR.mobile_dock
        and G and G.STAGES and G.STAGE == G.STAGES.RUN
        and G.ROOM_ATTACH ~= nil

    if not need_pill then
        BALATRO_ADVISOR.hide_auto_pill()
        return
    end
    if BALATRO_ADVISOR.auto_pill then return end

    local side_dock = use_mobile_side_dock()
    if side_dock and G then
        G.DRAW_HASH_BUFF = math.max(G.DRAW_HASH_BUFF or 2, 8)
    end

    local dock_w = side_dock
        and math.min(2.85, math.max(2.15, get_mobile_right_space() - 0.72))
        or 2.15
    local btn_w = math.max(1.75, dock_w - 0.28)
    local lbl = is_touch_ui() and "STOP AUTO" or "[A] STOP AUTO"
    local def = {
        n = G.UIT.ROOT,
        config = {
            align = "cm",
            colour = G.C.DYN_UI.DARK,
            outline = 1,
            outline_colour = G.C.RED,
            r = 0.16,
            padding = 0.09,
            emboss = 0.06,
        },
        nodes = {
            {
                n = G.UIT.R,
                config = { align = "cm", padding = 0.02 },
                nodes = {
                    make_dock_button(lbl, "Auto Playing...", G.C.RED, "advisor_toggle_auto", btn_w, 0.90, 0.34),
                },
            },
        },
    }

    local box_cfg
    if side_dock then
        local right_space = get_mobile_right_space()
        local x_off = math.max(0.14, (right_space - dock_w - 0.24) * 0.36)
        box_cfg = { align = "cr", offset = { x = x_off, y = 0 }, major = G.ROOM_ATTACH, bond = "Weak" }
    else
        box_cfg = { align = "tri", offset = { x = -0.25, y = 0.25 }, major = G.ROOM_ATTACH, bond = "Weak" }
    end

    local ok, box = pcall(UIBox, { definition = def, config = box_cfg })
    if ok and box then
        BALATRO_ADVISOR.auto_pill = box
    end
end

function BALATRO_ADVISOR.render_hud()
    BALATRO_ADVISOR.hide_hud()
    BALATRO_ADVISOR.hide_auto_pill()
    local mode = get_active_mode()
    if not mode or not G.jokers then return end

    local side_dock = use_mobile_side_dock()

    -- On widescreen mobile, expand Balatro's collision hash margin so touches in the right dock always register
    if side_dock and G then
        G.DRAW_HASH_BUFF = math.max(G.DRAW_HASH_BUFF or 2, 8)
    end

    -- Center info banner (hidden completely when collapsed in mobile side-dock mode for 0% board clutter)
    if not (side_dock and BALATRO_ADVISOR.collapsed) then
        local y_off = 0.42
        if mode == "SHOP" then
            y_off = 0.12
        elseif mode == "BLIND_SELECT" then
            y_off = 0.02
        elseif mode == "TAROT_PACK" or mode == "SPECTRAL_PACK" then
            y_off = -0.05
        elseif is_pack_mode(mode) then
            y_off = 0.25
        end
        BALATRO_ADVISOR.hud = UIBox {
            definition = build_hud_definition(),
            config = {
                align = "bm",
                offset = { x = 0, y = y_off },
                major = G.jokers,
                bond = "Weak",
            },
        }
    end

    -- Right-side Mobile Thumb Control Dock (lives in the open widescreen margin outside G.ROOM_ATTACH)
    if side_dock and G.ROOM_ATTACH then
        local right_space = get_mobile_right_space()
        local dock_w = BALATRO_ADVISOR.collapsed
            and math.min(2.45, math.max(2.00, right_space - 0.90))
            or math.min(3.10, math.max(2.25, right_space - 0.72))
        local x_off = math.max(0.14, (right_space - dock_w - 0.24) * 0.36)
        BALATRO_ADVISOR.mobile_dock = UIBox {
            definition = build_mobile_dock_definition(mode, BALATRO_ADVISOR.result, dock_w),
            config = {
                align = "cr",
                offset = { x = x_off, y = 0 },
                major = G.ROOM_ATTACH,
                bond = "Weak",
            },
        }
    end
end

-- Reorder played cards left-to-right in G.hand.cards when order matters (Hanging Chad / Photograph / Death)
local function apply_card_order_in_hand(ordered_cards)
    if not ordered_cards or #ordered_cards < 2 or not G.hand or not G.hand.cards then return end
    local target_set = {}
    for _, c in ipairs(ordered_cards) do target_set[c] = true end

    local slots = {}
    for i, hc in ipairs(G.hand.cards) do
        if target_set[hc] then slots[#slots + 1] = i end
    end
    if #slots ~= #ordered_cards then return end

    for idx, slot in ipairs(slots) do
        G.hand.cards[slot] = ordered_cards[idx]
    end
    G.hand:set_ranks()
    G.hand:align_cards()
end

local function highlight_cards(card_list)
    if not card_list or not G.hand then return end
    G.hand:unhighlight_all()
    for _, card in ipairs(card_list) do
        for _, hc in ipairs(G.hand.cards) do
            if hc == card then
                if not hc.highlighted then
                    G.hand:add_to_highlighted(hc, true)
                end
                break
            end
        end
    end
    play_sound("cardSlide1")
    G.hand:parse_highlighted()
end

local function focus_card_in_area(card, area)
    if not card or not area or not area.cards then return end
    for _, c in ipairs(area.cards) do
        if c == card then
            area:unhighlight_all()
            area:add_to_highlighted(c, false)
            if c.juice_up then c:juice_up(0.25, 0.25) end
            return
        end
    end
end

-- Hand-mode callbacks
G.FUNCS.advisor_select_play = function(e)
    local res = BALATRO_ADVISOR.result
    if not res or not res.best_play or not res.best_play.cards or not G.hand then return end
    if res.best_play.ordered_cards then
        apply_card_order_in_hand(res.best_play.ordered_cards)
        highlight_cards(res.best_play.ordered_cards)
    else
        highlight_cards(res.best_play.cards)
    end
end

G.FUNCS.advisor_select_discard = function(e)
    local res = BALATRO_ADVISOR.result
    if not res or not res.best_discard or not res.best_discard.discards or not G.hand then return end
    highlight_cards(res.best_discard.discards)
end

G.FUNCS.advisor_select_dig = function(e)
    local res = BALATRO_ADVISOR.result
    if not res or not res.best_dig or not res.best_dig.cards or not G.hand then return end
    highlight_cards(res.best_dig.cards)
end

G.FUNCS.advisor_select_farm = function(e)
    local res = BALATRO_ADVISOR.result
    if not res or not res.farm_rec or not res.farm_rec.cards or not G.hand then return end
    highlight_cards(res.farm_rec.cards)
end

-- Toggle Divvy's Preview live score calculator ON/OFF instantaneously with [P]!
G.FUNCS.advisor_toggle_preview = function(e)
    if not G or not G.SETTINGS or not G.SETTINGS.DV then return end
    G.SETTINGS.DV.preview_score = not G.SETTINGS.DV.preview_score
    if G.HUD and DV and DV.PRE then
        local score_wrap = G.HUD:get_UIE_by_ID("dv_pre_score_wrap")
        local score_node = G.HUD:get_UIE_by_ID("dv_pre_score")
        local manual_btn = G.HUD:get_UIE_by_ID("dv_pre_manual_button")
        if G.SETTINGS.DV.preview_score then
            if not score_node and not manual_btn and score_wrap then
                if G.SETTINGS.DV.manual_preview then
                    G.HUD:add_child(DV.PRE.get_manual_preview_button(), score_wrap)
                else
                    G.HUD:add_child(DV.PRE.get_score_node(), score_wrap)
                    DV.PRE.data = DV.PRE.simulate()
                end
            end
        else
            if score_node and score_node.parent then score_node.parent:remove() end
            if manual_btn and manual_btn.parent then manual_btn.parent:remove() end
        end
        G.HUD:recalculate()
    end
    if G.save_settings then pcall(function() G:save_settings() end) end
    play_sound("button")
end

function BALATRO_ADVISOR.hide_toast()
    if BALATRO_ADVISOR.toast then
        pcall(function() BALATRO_ADVISOR.toast:remove() end)
        BALATRO_ADVISOR.toast = nil
    end
    BALATRO_ADVISOR.toast_until = nil
end

function BALATRO_ADVISOR.show_toast(title, subtitle, accent_colour, duration)
    if BALATRO_ADVISOR.headless or not G or not G.ROOM_ATTACH or not UIBox then return end
    BALATRO_ADVISOR.hide_toast()
    local rows = {
        {
            n = G.UIT.R,
            config = { align = "cm", colour = accent_colour or G.C.BLUE, r = 0.08, padding = 0.06, minw = 4.2 },
            nodes = {
                { n = G.UIT.T, config = { text = title, scale = 0.38, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
            },
        },
    }
    if subtitle and subtitle ~= "" then
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.03 },
            nodes = {
                { n = G.UIT.T, config = { text = subtitle, scale = 0.27, colour = G.C.UI.TEXT_LIGHT } },
            },
        }
    end
    local ok, box = pcall(function()
        return UIBox {
            definition = {
                n = G.UIT.ROOT,
                config = {
                    align = "cm",
                    colour = G.C.DYN_UI.DARK,
                    outline = 1,
                    outline_colour = accent_colour or G.C.BLUE,
                    r = 0.14,
                    padding = 0.08,
                    emboss = 0.06,
                },
                nodes = rows,
            },
            config = {
                instance_type = "POPUP",
                align = "tmi",
                offset = { x = 0, y = 0.35 },
                major = G.ROOM_ATTACH,
                bond = "Weak",
            },
        }
    end)
    if ok and box then
        if box.states and box.states.collide then box.states.collide.can = false end
        pcall(function() box:juice_up(0.12, 0.12) end)
        BALATRO_ADVISOR.toast = box
        local now_t = love and love.timer and love.timer.getTime() or 0
        BALATRO_ADVISOR.toast_until = now_t + (duration or 1.8)
    end
end

G.FUNCS.advisor_sync_now = function(e)
    if not (SaveSync and SaveSync.is_configured()) then return end
    play_sound("button")
    BALATRO_ADVISOR.show_toast("SYNCING STEAM SAVE...", nil, G.C.BLUE, 1.4)
    SaveSync.request_sync("two_way", true)
end

G.FUNCS.advisor_toggle_auto = function(e)
    if not AutoPlay then return end
    play_sound("button")
    if not AutoPlay.is_enabled() and not mod_config.enabled then
        mod_config.enabled = true
        save_config(mod_config)
        BALATRO_ADVISOR.last_sig = nil
    end
    AutoPlay.toggle(is_touch_ui())
end

-- Toggle Strategy Mode: Ante 8 Win <-> Endless High-Score with [M] (or Mode button on mobile)!
G.FUNCS.advisor_toggle_goal_mode = function(e)
    mod_config.goal_mode = (mod_config.goal_mode == "ENDLESS") and "ANTE8" or "ENDLESS"
    Engine.set_config(mod_config)
    save_config(mod_config)
    BALATRO_ADVISOR.last_sig = nil
    play_sound("button")
    if BALATRO_ADVISOR.hud or BALATRO_ADVISOR.mobile_dock then
        BALATRO_ADVISOR.render_hud()
    end
    if mod_config.goal_mode == "ENDLESS" then
        BALATRO_ADVISOR.show_toast("MODE: ENDLESS HIGH-SCORE", is_touch_ui() and "Chasing billions/trillions" or "Chasing billions/trillions  |  [M] to switch", G.C.PURPLE, 1.8)
    else
        BALATRO_ADVISOR.show_toast("MODE: ANTE 8 WIN", is_touch_ui() and "Consistent Ante 8 / Stake wins" or "Consistent Ante 8 / Stake wins  |  [M] to switch", G.C.BLUE, 1.8)
    end
end

G.FUNCS.advisor_cycle_goal_mode = function(args)
    if not args then return end
    mod_config.goal_mode = (args.to_key == 2) and "ENDLESS" or "ANTE8"
    Engine.set_config(mod_config)
    save_config(mod_config)
    BALATRO_ADVISOR.last_sig = nil
end

-- Native Steamodded Mod Config UI (Mods -> Balatro Advisor -> Config)
if has_smods then
SMODS.current_mod.config_tab = function()
    local nodes = {
        create_toggle({
            label = "Enable Balatro Advisor",
            ref_table = mod_config,
            ref_value = "enabled",
            callback = function()
                if not mod_config.enabled then BALATRO_ADVISOR.hide_hud() end
                BALATRO_ADVISOR.last_sig = nil
            end,
        }),
        create_option_cycle({
            label = "Strategy Goal Mode [M]",
            options = { "Ante 8 Win", "Endless High-Score" },
            current_option = (mod_config.goal_mode == "ENDLESS") and 2 or 1,
            opt_callback = "advisor_cycle_goal_mode",
            w = 4.2,
            scale = 0.8,
        }),
        create_toggle({
            label = "[Space] confirms the preselected step",
            ref_table = mod_config,
            ref_value = "space_confirm",
        }),
        create_toggle({
            label = "Safe-to-Farm Pre-Win Advice",
            ref_table = mod_config,
            ref_value = "safe_farm",
            callback = function() BALATRO_ADVISOR.last_sig = nil end,
        }),
        create_toggle({
            label = "Blueprint / Brainstorm Phase Micro",
            ref_table = mod_config,
            ref_value = "bp_micro",
            callback = function() BALATRO_ADVISOR.last_sig = nil end,
        }),
    }
    if G and G.SETTINGS and G.SETTINGS.DV then
        nodes[#nodes + 1] = create_toggle({
            label = "Live Score Calculator [P]",
            ref_table = G.SETTINGS.DV,
            ref_value = "preview_score",
            callback = function()
                -- Toggle already flipped value; sync HUD cleanly
                if G.HUD and DV and DV.PRE then
                    local score_wrap = G.HUD:get_UIE_by_ID("dv_pre_score_wrap")
                    local score_node = G.HUD:get_UIE_by_ID("dv_pre_score")
                    local manual_btn = G.HUD:get_UIE_by_ID("dv_pre_manual_button")
                    if G.SETTINGS.DV.preview_score then
                        if not score_node and not manual_btn and score_wrap then
                            G.HUD:add_child(DV.PRE.get_score_node(), score_wrap)
                            DV.PRE.data = DV.PRE.simulate()
                        end
                    else
                        if score_node and score_node.parent then score_node.parent:remove() end
                        if manual_btn and manual_btn.parent then manual_btn.parent:remove() end
                    end
                    G.HUD:recalculate()
                end
            end,
        })
    end
    return {
        n = G.UIT.ROOT,
        config = { align = "cm", padding = 0.1, r = 0.1, colour = G.C.BLACK },
        nodes = nodes,
    }
end
end

-- Prep consumable: highlights target hand cards (auto-ordering LEFT=victim, RIGHT=source for Death!)
-- AND selects the consumable in G.consumeables so Balatro's native USE button pops out!
G.FUNCS.advisor_prep_consumable = function(e)
    local res = BALATRO_ADVISOR.result
    if not res or not res.cons_rec or not res.cons_rec.consumable then return end
    local cr = res.cons_rec
    if cr.targets and #cr.targets > 0 and G.hand then
        if cr.is_death and #cr.targets == 2 then
            apply_card_order_in_hand(cr.targets)
        end
        highlight_cards(cr.targets)
    end
    if G.consumeables then
        focus_card_in_area(cr.consumable, G.consumeables)
    end
end

-- Shop/Pack-mode callbacks
G.FUNCS.advisor_focus_buy = function(e)
    local res = BALATRO_ADVISOR.result
    if not res or not res.buy_card then return end
    local area = res.buy_area or (res.is_pack and G.pack_cards or G.shop_jokers)
    focus_card_in_area(res.buy_card, area)
end

-- Prep pack pick: highlights target hand cards (auto-ordering LEFT=victim, RIGHT=source for Death!)
-- AND focuses the pack card in G.pack_cards so Balatro's native USE/SELECT button pops out!
G.FUNCS.advisor_prep_pack_pick = function(e)
    local res = BALATRO_ADVISOR.result
    if not res or not res.pick_card then return end
    if res.targets and #res.targets > 0 and G.hand then
        if res.is_death and #res.targets == 2 then
            apply_card_order_in_hand(res.targets)
        end
        highlight_cards(res.targets)
    end
    if G.pack_cards then
        focus_card_in_area(res.pick_card, G.pack_cards)
    end
end

G.FUNCS.advisor_focus_sell = function(e)
    local res = BALATRO_ADVISOR.result
    if not res or not res.sell_card or not G.jokers then return end
    focus_card_in_area(res.sell_card, G.jokers)
end

local function apply_joker_order(joker_opt)
    if not joker_opt or not joker_opt.order or not G.jokers then return end
    if #joker_opt.order ~= #G.jokers.cards then return end

    -- Only apply an exact permutation of the current Jokers: an order that repeats or omits a
    -- Joker would silently remove one from play.
    local present = {}
    for _, j in ipairs(G.jokers.cards) do present[j] = true end
    local seen = {}
    local changed = false
    for i, j in ipairs(joker_opt.order) do
        if not present[j] or seen[j] then return end
        seen[j] = true
        if G.jokers.cards[i] ~= j then changed = true end
    end
    if not changed then return end

    for i, j in ipairs(joker_opt.order) do
        G.jokers.cards[i] = j
    end
    G.jokers:set_ranks()
    G.jokers:align_cards()
    play_sound("cardSlide1")

    if DV and DV.PRE and DV.PRE.add_update_event then
        DV.PRE.add_update_event("immediate")
    end
    BALATRO_ADVISOR.last_sig = nil
end

G.FUNCS.advisor_sort_jokers = function(e)
    local res = BALATRO_ADVISOR.result
    apply_joker_order(res and res.joker_opt)
end

---------------------------------------------------------------------------------------------------
-- [1] preselects the advisor's recommended step, [Space] confirms it (see quick_actions.lua)
---------------------------------------------------------------------------------------------------
QA.init({
    get_mode = get_active_mode,
    signature = compute_state_signature,
    highlight = highlight_cards,
    order_hand = apply_card_order_in_hand,
    focus = focus_card_in_area,
    sort_jokers = apply_joker_order,
    render = function()
        if (BALATRO_ADVISOR.hud or BALATRO_ADVISOR.mobile_dock) and not BALATRO_ADVISOR.headless then
            BALATRO_ADVISOR.render_hud()
        end
    end,
    -- is the advice on screen for the state the game is in right now?
    fresh = function(mode)
        return BALATRO_ADVISOR.result ~= nil
            and BALATRO_ADVISOR.co == nil
            and (BALATRO_ADVISOR.delay_timer or 0) <= 0
            and BALATRO_ADVISOR.result_sig ~= nil
            and BALATRO_ADVISOR.result_sig == compute_state_signature(mode)
    end,
})

if AutoPlay then
    AutoPlay.init({
        qa = QA,
        get_mode = get_active_mode,
        signature = compute_state_signature,
        fresh = function(mode)
            return BALATRO_ADVISOR.result ~= nil
                and BALATRO_ADVISOR.co == nil
                and (BALATRO_ADVISOR.delay_timer or 0) <= 0
                and BALATRO_ADVISOR.result_sig ~= nil
                and BALATRO_ADVISOR.result_sig == compute_state_signature(mode)
        end,
        show_toast = function(title, sub, col, dur)
            BALATRO_ADVISOR.show_toast(title, sub, col, dur)
        end,
        on_toggle = function(enabled)
            if not BALATRO_ADVISOR.headless then
                if BALATRO_ADVISOR.hud or BALATRO_ADVISOR.mobile_dock then
                    BALATRO_ADVISOR.render_hud()
                else
                    BALATRO_ADVISOR.sync_auto_pill()
                end
            end
        end,
    })

    if type(add_round_eval_row) == "function" then
        local orig_add_round_eval_row = add_round_eval_row
        function add_round_eval_row(config)
            AutoPlay.on_round_eval_row(config)
            return orig_add_round_eval_row(config)
        end
    end
end

-- Panel buttons: clicking one preselects its step, exactly like its hotkey.
-- On touch devices (iOS/Android), tapping an already-armed button confirms it directly!
local function arm_or(src, fallback)
    if is_touch_ui() and QA.armed and QA.armed.src == src then
        QA.confirm()
        return
    end
    if not QA.arm_src(src) then fallback() end
end

G.FUNCS.advisor_arm_play = function(e) arm_or("play", G.FUNCS.advisor_select_play) end
G.FUNCS.advisor_arm_second = function(e)
    arm_or("second", function()
        local res = BALATRO_ADVISOR.result
        if res and (res.action == "FARM_DISCARD" or res.action == "FARM_PLAY") and res.farm_rec then
            G.FUNCS.advisor_select_farm()
        elseif res and res.action == "DIG_PLAY" and res.best_dig then
            G.FUNCS.advisor_select_dig()
        elseif res and res.best_discard and (res.discards_left or 0) > 0 then
            G.FUNCS.advisor_select_discard()
        end
    end)
end
G.FUNCS.advisor_arm_cons = function(e) arm_or("cons", G.FUNCS.advisor_prep_consumable) end
G.FUNCS.advisor_arm_buy = function(e) arm_or("buy", G.FUNCS.advisor_focus_buy) end
G.FUNCS.advisor_arm_sell = function(e) arm_or("sell", G.FUNCS.advisor_focus_sell) end
G.FUNCS.advisor_arm_pick = function(e) arm_or("pick", G.FUNCS.advisor_prep_pack_pick) end
G.FUNCS.advisor_arm_recommended = function(e)
    if is_touch_ui() and QA.armed and QA.armed.src == "extra" then
        QA.confirm()
        return
    end
    QA.press("1")
end

G.FUNCS.advisor_toggle_collapse = function(e)
    BALATRO_ADVISOR.collapsed = not BALATRO_ADVISOR.collapsed
    BALATRO_ADVISOR.render_hud()
end

-- Keyboard shortcuts:
--   [1] preselect the advisor's recommended step     [Space] confirm the preselected step
--   [2] preselect the alternative (discard <-> play, sell <-> buy)
--   [3] Sort Jokers / BP Micro    [4] Prep the suggested consumable
--   [H] Hide/Show    [P] Toggle Calculator    [M] Ante8/Endless Mode
local orig_key_press = Controller.key_press_update
function Controller:key_press_update(key, dt)
    orig_key_press(self, key, dt)
    if self.text_input_hook or G.OVERLAY_MENU or G.ACTIVE_MOD_UI then return end

    if key == "p" then
        G.FUNCS.advisor_toggle_preview()
        return
    end
    if key == "m" then
        G.FUNCS.advisor_toggle_goal_mode()
        return
    end
    if key == "a" then
        G.FUNCS.advisor_toggle_auto()
        return
    end

    if not mod_config.enabled then return end
    local mode = get_active_mode()
    if not mode then return end

    if key == "h" then
        G.FUNCS.advisor_toggle_collapse()
    elseif key == "3" then
        G.FUNCS.advisor_sort_jokers()
    elseif key == "1" or key == "2" or (key == "4" and mode == "HAND") then
        QA.press(key)
    elseif key == "space" and mod_config.space_confirm ~= false then
        QA.confirm()
    end
end

-- Full analysis for one decision mode. Runs inside the HUD coroutine (yielding between steps) and
-- is also called directly by the dev harness with yields disabled.
function BALATRO_ADVISOR.analyze_mode(run_mode)
    Engine.reseed()
    if run_mode == "HAND" then
        local res = Engine.analyze()
        local has_cons = G.consumeables and G.consumeables.cards and #G.consumeables.cards > 0
        if res and not res.beats_blind and res.best_play and has_cons then
            local eval_jokers = (res.joker_opt and res.joker_opt.order) or (G.jokers and G.jokers.cards) or {}
            local cr = ConsumableAdvisor.analyze(
                Engine,
                G.hand.cards,
                eval_jokers,
                res.best_play,
                res.needed,
                res.hands_left,
                res.discards_left
            )
            if cr then
                res.cons_rec = cr
                if cr.urgent then
                    res.action = "USE_CONSUMABLE"
                end
            end
        end
        -- No survival use found: is a held Tarot/Planet/Spectral worth using now to
        -- improve the deck for the rest of the run?
        if res and res.best_play and has_cons and not res.cons_rec then
            local protect = {}
            for _, c in ipairs(res.best_play.cards or {}) do protect[c] = true end
            res.cons_rec = PackAdvisor.analyze_held_consumables(Engine, G.hand.cards, { protect = protect })
        end
        return res
    elseif run_mode == "BLIND_SELECT" then
        return BlindAdvisor.analyze(Engine, PackAdvisor)
    elseif run_mode == "SHOP" or run_mode == "BUFFOON_PACK" then
        return ShopAdvisor.analyze(Engine, run_mode, PackAdvisor)
    else
        return PackAdvisor.analyze(Engine, run_mode)
    end
end
BALATRO_ADVISOR.get_active_mode = get_active_mode

-- Cooperative async coroutine driver in Game:update (<2.5ms/frame budget, 10Hz state polling)
local orig_game_update = Game.update
function Game:update(dt)
    orig_game_update(self, dt)

    -- The dev harness drives analysis itself and needs no HUD
    if BALATRO_ADVISOR.headless then return end

    if BALATRO_ADVISOR.toast then
        local now_t = love and love.timer and love.timer.getTime() or 0
        if now_t >= (BALATRO_ADVISOR.toast_until or 0) then
            BALATRO_ADVISOR.hide_toast()
        end
    end

    if SaveSync then
        SaveSync.update(dt, function(msg, col)
            BALATRO_ADVISOR.show_toast(msg, nil, col, 2.2)
        end)
    end

    if AutoPlay then
        AutoPlay.update(dt)
    end

    if not mod_config.enabled then
        if BALATRO_ADVISOR.hud or BALATRO_ADVISOR.mobile_dock then BALATRO_ADVISOR.hide_hud() end
        BALATRO_ADVISOR.hide_auto_pill()
        BALATRO_ADVISOR.co = nil
        return
    end

    local mode = get_active_mode()
    if not mode then
        QA.reset()
        if BALATRO_ADVISOR.hud or BALATRO_ADVISOR.mobile_dock then
            BALATRO_ADVISOR.hide_hud()
        end
        BALATRO_ADVISOR.sync_auto_pill()
        BALATRO_ADVISOR.mode = nil
        BALATRO_ADVISOR.last_sig = nil
        BALATRO_ADVISOR.co = nil
        BALATRO_ADVISOR.co_sig = nil
        BALATRO_ADVISOR.delay_timer = 0
        BALATRO_ADVISOR.sig_poll_timer = 0
        return
    end
    BALATRO_ADVISOR.hide_auto_pill()

    -- Poll state signature at 10Hz instead of every frame
    BALATRO_ADVISOR.sig_poll_timer = BALATRO_ADVISOR.sig_poll_timer - (dt or 0.016)
    if BALATRO_ADVISOR.sig_poll_timer <= 0 or BALATRO_ADVISOR.mode ~= mode then
        BALATRO_ADVISOR.sig_poll_timer = 0.10
        local sig = compute_state_signature(mode)
        QA.on_state(mode, sig)
        if sig and sig ~= BALATRO_ADVISOR.last_sig then
            BALATRO_ADVISOR.mode = mode
            BALATRO_ADVISOR.last_sig = sig
            BALATRO_ADVISOR.co = nil
            BALATRO_ADVISOR.co_sig = sig
            BALATRO_ADVISOR.delay_timer = (mode == "HAND") and 0.10 or 0.20
        end
    end

    QA.update()

    if BALATRO_ADVISOR.delay_timer > 0 then
        BALATRO_ADVISOR.delay_timer = BALATRO_ADVISOR.delay_timer - (dt or 0.016)
        if BALATRO_ADVISOR.delay_timer <= 0 and BALATRO_ADVISOR.co_sig then
            local run_mode = BALATRO_ADVISOR.mode
            BALATRO_ADVISOR.co_frames = 0
            BALATRO_ADVISOR.co_work_ms = 0
            BALATRO_ADVISOR.co = coroutine.create(function()
                return BALATRO_ADVISOR.analyze_mode(run_mode)
            end)
        end
        return
    end

    if BALATRO_ADVISOR.co then
        Engine.reset_frame_budget()
        local t0 = love and love.timer and love.timer.getTime() or 0
        local ok, res = coroutine.resume(BALATRO_ADVISOR.co)
        local t1 = love and love.timer and love.timer.getTime() or 0
        BALATRO_ADVISOR.co_frames = (BALATRO_ADVISOR.co_frames or 0) + 1
        BALATRO_ADVISOR.co_work_ms = (BALATRO_ADVISOR.co_work_ms or 0) + (t1 - t0) * 1000

        if not ok then
            BALATRO_ADVISOR.co = nil
            BALATRO_ADVISOR.result_sig = nil
            BALATRO_ADVISOR.result = { error = "Advisor error (see log)" }
            sendErrorMessage("BalatroAdvisor v5.0 coroutine error: " .. tostring(res), "BalatroAdvisor")
            BALATRO_ADVISOR.render_hud()
        elseif coroutine.status(BALATRO_ADVISOR.co) == "dead" then
            BALATRO_ADVISOR.co = nil
            BALATRO_ADVISOR.result = res
            BALATRO_ADVISOR.result_sig = BALATRO_ADVISOR.co_sig
            if res then
                BALATRO_ADVISOR.render_hud()
            else
                BALATRO_ADVISOR.hide_hud()
            end
            sendInfoMessage(string.format(
                "Advisor %s ready in %.1fms work (%d frames)",
                tostring(BALATRO_ADVISOR.mode),
                BALATRO_ADVISOR.co_work_ms or 0,
                BALATRO_ADVISOR.co_frames or 0
            ), "BalatroAdvisor")
        end
    end
end

sendInfoMessage("Balatro Advisor v5.0 loaded (all 15 decks + Gold Stake + Auto-Endless quadrillion engine + AM-GM multi-copy + FastSim + quick actions)!", "BalatroAdvisor")
