-- Balatro Advisor - Two-Way LAN Steam Save Sync + Pre-Seed & iOS Files App Support
-- Runs all network I/O inside a non-blocking love.thread so gameplay never hitches.
-- Completely dormant on desktop installs unless BalatroAdvisor/sync_config.lua or
-- balatro_advisor_sync.lua is present.

local M = {}

local STATE_FILE = "balatro_advisor_sync_state.lua"
local USER_CONFIG_FILE = "balatro_advisor_sync.lua"
local EMBED_CONFIG_FILE = "BalatroAdvisor/sync_config.lua"
local SEED_DIR = "BalatroAdvisor/seed_save"
local SEED_MANIFEST_FILE = SEED_DIR .. "/seed_manifest.lua"

local SLOTS = { "1", "2", "3" }
local FILE_NAMES = { "profile.jkr", "meta.jkr", "save.jkr" }

local REQ_CHAN_NAME = "advisor_save_sync_req"
local RES_CHAN_NAME = "advisor_save_sync_res"

-- Pure LuaJIT bit CRC32 (matches Python zlib.crc32 bit-for-bit)
local crc32_table = nil
local function build_crc32_table()
    local bit = require("bit")
    local bxor, rshift, band = bit.bxor, bit.rshift, bit.band
    local tbl = {}
    for i = 0, 255 do
        local c = i
        for _ = 1, 8 do
            if band(c, 1) ~= 0 then
                c = bxor(rshift(c, 1), 0xEDB88320)
            else
                c = rshift(c, 1)
            end
        end
        tbl[i] = c
    end
    return tbl
end

local function crc32_hex(data)
    if not data then return "00000000" end
    local ok, bit = pcall(require, "bit")
    if not ok or not bit then return "00000000" end
    if not crc32_table then crc32_table = build_crc32_table() end
    local bxor, rshift, band = bit.bxor, bit.rshift, bit.band
    local c = 0xFFFFFFFF
    for i = 1, #data do
        local b = string.byte(data, i)
        c = bxor(rshift(c, 8), crc32_table[band(bxor(c, b), 0xFF)])
    end
    c = bxor(c, 0xFFFFFFFF)
    if c < 0 then c = c + 4294967296 end
    return string.format("%08x", c)
end
M.crc32_hex = crc32_hex

local function load_lua_table(path)
    if not (love and love.filesystem and love.filesystem.getInfo and love.filesystem.getInfo(path)) then
        return nil
    end
    local ok, fn = pcall(love.filesystem.load, path)
    if not ok or type(fn) ~= "function" then return nil end
    local ok2, tbl = pcall(fn)
    if ok2 and type(tbl) == "table" then return tbl end
    return nil
end

local function serialize_state(tbl)
    local lines = { "return {" }
    local keys = {}
    for k in pairs(tbl) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local v = tbl[k]
        if type(v) == "table" then
            lines[#lines + 1] = string.format(
                "  [%q] = { crc = %q, size = %d, local_mtime = %.3f, server_mtime = %.3f },",
                tostring(k),
                tostring(v.crc or ""),
                tonumber(v.size) or 0,
                tonumber(v.local_mtime) or 0,
                tonumber(v.server_mtime) or 0
            )
        end
    end
    lines[#lines + 1] = "}\n"
    return table.concat(lines, "\n")
end

-- Locate <Container>/Documents/BalatroSave on iOS (for optional Files-app manual backup/import)
local function get_ios_documents_dir()
    if not (love and love.system and love.system.getOS and love.system.getOS() == "iOS") then
        return nil
    end
    if not (love.filesystem and love.filesystem.getSaveDirectory) then return nil end
    local save_dir = love.filesystem.getSaveDirectory()
    if type(save_dir) ~= "string" then return nil end
    local root = save_dir:match("^(.-)/Library/")
    if not root or root == "" then return nil end
    return root .. "/Documents/BalatroSave"
end

local function ensure_native_dir(path)
    local ok_ffi, ffi = pcall(require, "ffi")
    if not ok_ffi or not ffi then return false end
    pcall(ffi.cdef, "int mkdir(const char *path, unsigned short mode);")
    pcall(ffi.C.mkdir, path, 0x1ED) -- 0755
    return true
end

local function read_native_file(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    return data
end

local function write_native_file(path, data)
    local f = io.open(path, "wb")
    if not f then return false end
    f:write(data)
    f:close()
    return true
end

function M.mirror_to_ios_documents()
    local docs = get_ios_documents_dir()
    if not docs or not (love and love.filesystem) then return end
    ensure_native_dir(docs)
    for _, slot in ipairs(SLOTS) do
        local slot_dir = docs .. "/" .. slot
        for _, fname in ipairs(FILE_NAMES) do
            local rel = slot .. "/" .. fname
            if love.filesystem.getInfo(rel) then
                local data = love.filesystem.read(rel)
                if data and #data > 0 then
                    ensure_native_dir(slot_dir)
                    write_native_file(slot_dir .. "/" .. fname, data)
                end
            elseif fname == "save.jkr" then
                pcall(os.remove, slot_dir .. "/" .. fname)
            end
        end
    end
end

-- Run BEFORE G:start_up() in main.lua so first launch natively loads the pre-seeded Steam save!
function M.bootstrap_before_startup()
    if not (love and love.filesystem) then return false end
    local seeded = false

    -- 1. First-launch pre-seed from game.love/BalatroAdvisor/seed_save/
    if not love.filesystem.getInfo("1/profile.jkr") and love.filesystem.getInfo(SEED_DIR .. "/1/profile.jkr") then
        local seed_manifest = load_lua_table(SEED_MANIFEST_FILE) or {}
        local state = load_lua_table(STATE_FILE) or {}
        for _, slot in ipairs(SLOTS) do
            for _, fname in ipairs(FILE_NAMES) do
                local rel = slot .. "/" .. fname
                local src = SEED_DIR .. "/" .. rel
                if love.filesystem.getInfo(src) then
                    local data = love.filesystem.read(src)
                    if data and #data > 0 then
                        love.filesystem.createDirectory(slot)
                        love.filesystem.write(rel, data)
                        local info = love.filesystem.getInfo(rel)
                        local meta = seed_manifest[rel] or {}
                        state[rel] = {
                            crc = meta.crc or crc32_hex(data),
                            size = #data,
                            local_mtime = (info and info.modtime) or os.time(),
                            server_mtime = meta.mtime or 0,
                        }
                        seeded = true
                    end
                end
            end
        end
        if seeded then
            pcall(love.filesystem.write, STATE_FILE, serialize_state(state))
            pcall(M.mirror_to_ios_documents)
            print("[BalatroAdvisor] Imported pre-seeded Steam save into save directory.")
        end
    end

    -- 2. Optional iOS Files-app drop-in import (<Container>/Documents/BalatroSave/1/profile.jkr)
    local docs = get_ios_documents_dir()
    if docs then
        local docs_state = load_lua_table("balatro_advisor_docs_import.lua") or {}
        local changed = false
        for _, slot in ipairs(SLOTS) do
            local ppath = docs .. "/" .. slot .. "/profile.jkr"
            local pdata = read_native_file(ppath)
            if pdata and #pdata > 0 then
                local pcrc = crc32_hex(pdata)
                local cur = love.filesystem.getInfo(slot .. "/profile.jkr") and love.filesystem.read(slot .. "/profile.jkr") or nil
                local cur_crc = cur and crc32_hex(cur) or nil
                if pcrc ~= cur_crc and pcrc ~= docs_state[slot .. "/profile.jkr"] then
                    love.filesystem.createDirectory(slot)
                    love.filesystem.write(slot .. "/profile.jkr", pdata)
                    docs_state[slot .. "/profile.jkr"] = pcrc
                    for _, fname in ipairs({ "meta.jkr", "save.jkr" }) do
                        local fdata = read_native_file(docs .. "/" .. slot .. "/" .. fname)
                        if fdata and #fdata > 0 then
                            love.filesystem.write(slot .. "/" .. fname, fdata)
                            docs_state[slot .. "/" .. fname] = crc32_hex(fdata)
                        end
                    end
                    changed = true
                    seeded = true
                    print("[BalatroAdvisor] Imported save slot " .. slot .. " from iOS Documents/BalatroSave.")
                end
            end
        end
        if changed then
            local lines = { "return {" }
            for k, v in pairs(docs_state) do
                lines[#lines + 1] = string.format("  [%q] = %q,", tostring(k), tostring(v))
            end
            lines[#lines + 1] = "}\n"
            pcall(love.filesystem.write, "balatro_advisor_docs_import.lua", table.concat(lines, "\n"))
        end
    end

    return seeded
end

-- Background love.thread worker source (self-contained, zero main-thread blocking)
local WORKER_CODE = [===[
require("love.filesystem")
local ok_http, http = pcall(require, "socket.http")
local ok_ltn12, ltn12 = pcall(require, "ltn12")
local ok_bit, bit = pcall(require, "bit")

local req_chan = love.thread.getChannel("advisor_save_sync_req")
local res_chan = love.thread.getChannel("advisor_save_sync_res")

local STATE_FILE = "balatro_advisor_sync_state.lua"
local SLOTS = { "1", "2", "3" }
local FILE_NAMES = { "profile.jkr", "meta.jkr", "save.jkr" }

local crc32_table = nil
local function crc32_hex(data)
    if not data or not ok_bit or not bit then return "00000000" end
    if not crc32_table then
        local bxor, rshift, band = bit.bxor, bit.rshift, bit.band
        crc32_table = {}
        for i = 0, 255 do
            local c = i
            for _ = 1, 8 do
                if band(c, 1) ~= 0 then
                    c = bxor(rshift(c, 1), 0xEDB88320)
                else
                    c = rshift(c, 1)
                end
            end
            crc32_table[i] = c
        end
    end
    local bxor, rshift, band = bit.bxor, bit.rshift, bit.band
    local c = 0xFFFFFFFF
    for i = 1, #data do
        c = bxor(rshift(c, 8), crc32_table[band(bxor(c, string.byte(data, i)), 0xFF)])
    end
    c = bxor(c, 0xFFFFFFFF)
    if c < 0 then c = c + 4294967296 end
    return string.format("%08x", c)
end

local function load_state()
    if not love.filesystem.getInfo(STATE_FILE) then return {} end
    local ok, fn = pcall(love.filesystem.load, STATE_FILE)
    if not ok or type(fn) ~= "function" then return {} end
    local ok2, tbl = pcall(fn)
    return (ok2 and type(tbl) == "table") and tbl or {}
end

local function save_state(tbl)
    local lines = { "return {" }
    local keys = {}
    for k in pairs(tbl) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local v = tbl[k]
        if type(v) == "table" then
            lines[#lines + 1] = string.format(
                "  [%q] = { crc = %q, size = %d, local_mtime = %.3f, server_mtime = %.3f },",
                tostring(k),
                tostring(v.crc or ""),
                tonumber(v.size) or 0,
                tonumber(v.local_mtime) or 0,
                tonumber(v.server_mtime) or 0
            )
        end
    end
    lines[#lines + 1] = "}\n"
    pcall(love.filesystem.write, STATE_FILE, table.concat(lines, "\n"))
end

local function http_request(method, url, token, body, extra_headers, timeout)
    http.TIMEOUT = timeout or 1.8
    local resp_chunks = {}
    local headers = {
        ["X-Sync-Token"] = token or "",
        ["Connection"] = "close",
    }
    if extra_headers then
        for k, v in pairs(extra_headers) do headers[k] = v end
    end
    local source = nil
    if body ~= nil then
        headers["Content-Length"] = tostring(#body)
        headers["Content-Type"] = "application/octet-stream"
        source = ltn12.source.string(body)
    end
    local ok, code, resp_headers = http.request({
        url = url,
        method = method,
        headers = headers,
        source = source,
        sink = ltn12.sink.table(resp_chunks),
    })
    if not ok then
        return nil, tostring(code or "network_error"), nil, nil
    end
    local norm_headers = {}
    if type(resp_headers) == "table" then
        for k, v in pairs(resp_headers) do
            norm_headers[string.lower(tostring(k))] = tostring(v)
        end
    end
    return tonumber(code) or 0, table.concat(resp_chunks), norm_headers
end

local function parse_manifest(text)
    local server_time = os.time()
    local balatro_open = false
    local files = {}
    for line in string.gmatch(text or "", "[^\r\n]+") do
        local parts = {}
        for part in string.gmatch(line, "[^\t]+") do
            parts[#parts + 1] = part
        end
        if parts[1] == "SERVER_TIME" then
            server_time = tonumber(parts[2]) or server_time
        elseif parts[1] == "BALATRO_OPEN" then
            balatro_open = (parts[2] == "1")
        elseif parts[1] == "FILE" and parts[2] then
            files[parts[2]] = {
                size = tonumber(parts[3]) or 0,
                mtime = tonumber(parts[4]) or 0,
                crc = string.lower(parts[5] or ""),
            }
        end
    end
    return server_time, balatro_open, files
end

local function scan_local()
    local files = {}
    for _, slot in ipairs(SLOTS) do
        for _, fname in ipairs(FILE_NAMES) do
            local rel = slot .. "/" .. fname
            local info = love.filesystem.getInfo(rel)
            if info and info.type == "file" then
                local data = love.filesystem.read(rel)
                if data and #data > 0 then
                    files[rel] = {
                        size = #data,
                        mtime = tonumber(info.modtime) or os.time(),
                        crc = crc32_hex(data),
                        data = data,
                    }
                end
            end
        end
    end
    return files
end

local last_good_host = nil

local function run_sync(job)
    if not ok_http or not ok_ltn12 then
        return { status = "error", detail = "socket.http unavailable", manual = job.manual }
    end

    local hosts = {}
    if last_good_host then hosts[#hosts + 1] = last_good_host end
    for _, h in ipairs(job.hosts or {}) do
        if h and h ~= "" and h ~= last_good_host then
            hosts[#hosts + 1] = h
        end
    end
    if #hosts == 0 then
        return { status = "offline", detail = "no hosts configured", manual = job.manual }
    end

    local port = tonumber(job.port) or 18765
    local token = tostring(job.token or "")
    local timeout = tonumber(job.timeout) or 1.8
    local base_url, active_host, manifest_body, manifest_code = nil, nil, nil, nil
    local last_err = "unreachable"

    for _, host in ipairs(hosts) do
        local cand_url = string.format("http://%s:%d", host, port)
        local code, body = http_request("GET", cand_url .. "/manifest", token, nil, nil, timeout)
        if code == 200 then
            base_url = cand_url
            active_host = host
            manifest_body = body
            manifest_code = code
            last_good_host = host
            break
        elseif code == 401 then
            return { status = "error", detail = "sync token mismatch (401)", manual = job.manual }
        else
            last_err = tostring(body or code or "timeout")
        end
    end

    if not base_url then
        return { status = "offline", detail = last_err, manual = job.manual }
    end

    local server_time, balatro_open, remote = parse_manifest(manifest_body)
    local clock_offset = server_time - os.time()
    local local_files = scan_local()
    local state = load_state()

    local in_run = job.in_run == true
    local allow_pull = (not in_run) and (job.mode ~= "push_only")
    local pulled, pushed, deleted_local, deleted_remote = {}, {}, {}, {}
    local mac_open_blocked = false
    local last_sync_err = nil

    local function do_pull(rel, rem)
        local code, body, hdrs = http_request("GET", base_url .. "/file/" .. rel, token, nil, nil, timeout * 2)
        if code ~= 200 or not body or #body == 0 then
            last_sync_err = "GET " .. rel .. " failed (" .. tostring(code) .. ")"
            return false
        end
        local got_crc = crc32_hex(body)
        local exp_crc = (hdrs and hdrs["x-file-crc32"]) or rem.crc
        if exp_crc and exp_crc ~= "" and got_crc ~= exp_crc then
            last_sync_err = "CRC mismatch downloading " .. rel
            return false
        end
        local slot = rel:match("^([123])/")
        if slot then love.filesystem.createDirectory(slot) end
        local ok_w = love.filesystem.write(rel, body)
        if not ok_w then
            last_sync_err = "Failed writing " .. rel
            return false
        end
        local info = love.filesystem.getInfo(rel)
        state[rel] = {
            crc = got_crc,
            size = #body,
            local_mtime = (info and info.modtime) or os.time(),
            server_mtime = tonumber(hdrs and hdrs["x-file-mtime"]) or rem.mtime,
        }
        pulled[#pulled + 1] = rel
        return true
    end

    local function do_push(rel, loc)
        if balatro_open and not job.force then
            mac_open_blocked = true
            return false
        end
        local url = base_url .. "/file/" .. rel .. (job.force and "?force=1" or "")
        local code, body, hdrs = http_request("PUT", url, token, loc.data, {
            ["X-File-CRC32"] = loc.crc,
        }, timeout * 2)
        if code == 409 then
            mac_open_blocked = true
            return false
        end
        if code ~= 200 then
            last_sync_err = "PUT " .. rel .. " failed (" .. tostring(code) .. ": " .. tostring(body) .. ")"
            return false
        end
        state[rel] = {
            crc = loc.crc,
            size = loc.size,
            local_mtime = loc.mtime,
            server_mtime = tonumber(hdrs and hdrs["x-file-mtime"]) or server_time,
        }
        pushed[#pushed + 1] = rel
        return true
    end

    local function do_delete_remote(rel)
        if balatro_open and not job.force then
            mac_open_blocked = true
            return false
        end
        local url = base_url .. "/file/" .. rel .. (job.force and "?force=1" or "")
        local code = http_request("DELETE", url, token, nil, nil, timeout * 2)
        if code == 409 then
            mac_open_blocked = true
            return false
        end
        if code == 200 then
            state[rel] = nil
            deleted_remote[#deleted_remote + 1] = rel
            return true
        end
        return false
    end

    for _, slot in ipairs(SLOTS) do
        local profile_dir_action = nil -- "pulled" or "pushed" for slot's profile.jkr
        for _, fname in ipairs(FILE_NAMES) do
            local rel = slot .. "/" .. fname
            local loc = local_files[rel]
            local rem = remote[rel]
            local base = state[rel]

            if loc and rem then
                if loc.crc == rem.crc and loc.size == rem.size then
                    state[rel] = {
                        crc = loc.crc,
                        size = loc.size,
                        local_mtime = loc.mtime,
                        server_mtime = rem.mtime,
                    }
                else
                    local loc_changed = (not base) or (loc.crc ~= base.crc)
                    local rem_changed = (not base) or (rem.crc ~= base.crc)
                    local action = nil
                    if loc_changed and not rem_changed then
                        action = "push"
                    elseif rem_changed and not loc_changed then
                        action = "pull"
                    else
                        local adj_loc_mtime = loc.mtime + clock_offset
                        if rem.mtime > adj_loc_mtime + 1.0 then
                            action = "pull"
                        else
                            action = "push"
                        end
                    end

                    if action == "pull" then
                        if allow_pull then
                            if do_pull(rel, rem) and fname == "profile.jkr" then
                                profile_dir_action = "pulled"
                            end
                        end
                    else
                        if do_push(rel, loc) and fname == "profile.jkr" then
                            profile_dir_action = "pushed"
                        end
                    end
                end
            elseif loc and not rem then
                if fname == "save.jkr" then
                    if base and base.crc == loc.crc then
                        -- Mac finished & deleted save.jkr while iPhone was untouched
                        if allow_pull then
                            love.filesystem.remove(rel)
                            state[rel] = nil
                            deleted_local[#deleted_local + 1] = rel
                        end
                    elseif (not base) and profile_dir_action == "pulled" then
                        -- Mac profile was newer and has no active run
                        if allow_pull then
                            love.filesystem.remove(rel)
                            state[rel] = nil
                            deleted_local[#deleted_local + 1] = rel
                        end
                    else
                        do_push(rel, loc)
                    end
                else
                    do_push(rel, loc)
                end
            elseif rem and not loc then
                if fname == "save.jkr" then
                    if base and base.crc == rem.crc then
                        -- iPhone finished & deleted save.jkr while Mac was untouched
                        do_delete_remote(rel)
                    elseif (not base) and profile_dir_action == "pushed" then
                        -- iPhone profile was newer and has no active run
                        do_delete_remote(rel)
                    elseif allow_pull then
                        do_pull(rel, rem)
                    end
                else
                    if allow_pull then
                        do_pull(rel, rem)
                    end
                end
            else
                state[rel] = nil
            end
        end
    end

    save_state(state)

    local total_changes = #pulled + #pushed + #deleted_local + #deleted_remote
    local status = "up_to_date"
    if mac_open_blocked and total_changes == 0 then
        status = "mac_open"
    elseif last_sync_err and total_changes == 0 then
        status = "error"
    elseif total_changes > 0 then
        status = "synced"
    end

    return {
        status = status,
        host = active_host,
        pulled = pulled,
        pushed = pushed,
        deleted_local = deleted_local,
        deleted_remote = deleted_remote,
        mac_open = mac_open_blocked,
        detail = last_sync_err,
        manual = job.manual,
    }
end

while true do
    local job = req_chan:demand()
    if type(job) ~= "table" or job.cmd == "stop" then
        break
    end
    local ok, res = pcall(run_sync, job)
    if ok and type(res) == "table" then
        res_chan:push(res)
    else
        res_chan:push({ status = "error", detail = tostring(res), manual = job.manual })
    end
end
]===]

local config = nil
local worker_thread = nil
local in_flight = false
local queued_mode = nil
local queued_manual = false
local debounce_timer = 0
local last_focus_sync_time = -100
local last_status_text = nil
local last_stage = nil
local last_state = nil
local last_run_won = false
local hooks_installed = false

local function load_sync_config()
    -- User override in save dir takes precedence over embedded build-time config
    local cfg = load_lua_table(USER_CONFIG_FILE) or load_lua_table(EMBED_CONFIG_FILE)
    if type(cfg) == "table" and type(cfg.hosts) == "table" and #cfg.hosts > 0 then
        return cfg
    end
    return nil
end

function M.is_configured()
    if config == nil then
        config = load_sync_config() or false
    end
    return config ~= false
end

function M.get_status_text()
    return last_status_text
end

local function ensure_worker()
    if not (love and love.thread) then return false end
    if worker_thread and worker_thread:isRunning() then return true end
    local ok, th = pcall(love.thread.newThread, WORKER_CODE)
    if not ok or not th then return false end
    worker_thread = th
    worker_thread:start()
    return true
end

local function is_in_active_run()
    return G and G.STAGES and G.STAGE == G.STAGES.RUN
end

local function dispatch_sync(mode, manual)
    if not M.is_configured() then return false end
    if not ensure_worker() then return false end
    if in_flight then
        -- Coalesce overlapping requests into one follow-up sync
        queued_mode = (mode == "two_way" or queued_mode == "two_way") and "two_way" or mode
        queued_manual = queued_manual or (manual == true)
        return true
    end
    in_flight = true
    local req_chan = love.thread.getChannel(REQ_CHAN_NAME)
    req_chan:push({
        mode = mode or "two_way",
        manual = manual == true,
        hosts = config.hosts,
        port = config.port or 18765,
        token = config.token or "",
        timeout = config.timeout or 1.8,
        in_run = is_in_active_run(),
    })
    return true
end

function M.request_sync(mode, manual)
    if not M.is_configured() then return false end
    return dispatch_sync(mode or "two_way", manual == true)
end

function M.schedule_sync(delay_s, mode)
    if not M.is_configured() then return end
    local d = tonumber(delay_s) or 1.8
    if debounce_timer <= 0 or d < debounce_timer then
        debounce_timer = d
    end
    queued_mode = (mode == "two_way" or queued_mode == "two_way") and "two_way" or (mode or "two_way")
end

-- Safely hot-reload Balatro's active profile & unlocks when newer Mac saves are pulled on Splash/Main Menu
local function hot_reload_profile()
    if not G or is_in_active_run() then return false end
    local prof = (G.SETTINGS and G.SETTINGS.profile) or 1
    G.SAVED_GAME = nil
    if G.PROFILES and G.PROFILES[prof] then
        G.PROFILES[prof] = {}
    end
    G.DISCOVER_TALLIES = nil
    G.PROGRESS = nil
    if G.load_profile then pcall(G.load_profile, G, prof) end
    if G.init_item_prototypes then pcall(G.init_item_prototypes, G) end
    if type(set_profile_progress) == "function" then pcall(set_profile_progress) end
    if type(set_discover_tallies) == "function" then pcall(set_discover_tallies) end
    return true
end

local function handle_sync_result(res, show_toast_fn)
    local pulled_n = res.pulled and #res.pulled or 0
    local pushed_n = res.pushed and #res.pushed or 0
    local del_loc_n = res.deleted_local and #res.deleted_local or 0
    local del_rem_n = res.deleted_remote and #res.deleted_remote or 0

    if pulled_n > 0 or del_loc_n > 0 then
        hot_reload_profile()
        pcall(M.mirror_to_ios_documents)
    elseif pushed_n > 0 or del_rem_n > 0 then
        pcall(M.mirror_to_ios_documents)
    end

    local toast_msg = nil
    local toast_col = nil
    local in_quiet_gameplay = is_in_active_run()
        and (not G or not G.STATES or G.STATE ~= G.STATES.GAME_OVER)
        and (not G or not G.GAME or not G.GAME.won)
    local allow_auto_toast = (res.manual == true) or (not in_quiet_gameplay)

    if res.status == "synced" then
        if pulled_n > 0 and pushed_n == 0 then
            last_status_text = "Pulled"
            if allow_auto_toast then
                toast_msg = string.format("STEAM SAVE SYNCED FROM MAC (%d)", pulled_n)
                toast_col = G and G.C and G.C.GREEN
            end
        elseif pushed_n > 0 and pulled_n == 0 then
            last_status_text = "Saved"
            if res.manual then
                toast_msg = "PROGRESS SYNCED TO MAC STEAM"
                toast_col = G and G.C and G.C.BLUE
            elseif allow_auto_toast then
                toast_msg = "MATCH SYNCED TO MAC STEAM"
                toast_col = G and G.C and G.C.BLUE
            end
        elseif pulled_n > 0 and pushed_n > 0 then
            last_status_text = "Synced"
            if allow_auto_toast then
                toast_msg = string.format("SYNCED WITH MAC (%d IN / %d OUT)", pulled_n, pushed_n)
                toast_col = G and G.C and G.C.GREEN
            end
        elseif del_loc_n > 0 or del_rem_n > 0 then
            last_status_text = "Synced"
            if allow_auto_toast then
                toast_msg = "MATCH SYNCED TO MAC STEAM"
                toast_col = G and G.C and G.C.BLUE
            end
        end
    elseif res.status == "mac_open" then
        last_status_text = "Mac Open"
        if allow_auto_toast then
            toast_msg = "CLOSE BALATRO ON MAC TO SYNC"
            toast_col = G and G.C and G.C.ORANGE
        end
    elseif res.status == "up_to_date" then
        last_status_text = "Synced"
        if res.manual then
            toast_msg = "STEAM SAVE UP TO DATE"
            toast_col = G and G.C and G.C.GREEN
        end
    elseif res.status == "offline" then
        last_status_text = "Offline"
        if res.manual then
            toast_msg = "MAC SYNC SERVER OFFLINE"
            toast_col = G and G.C and G.C.GREY
        end
    elseif res.status == "error" then
        last_status_text = "Error"
        if res.manual then
            toast_msg = "SYNC ERROR: " .. tostring(res.detail or "unknown")
            toast_col = G and G.C and G.C.RED
        end
    end

    if toast_msg and type(show_toast_fn) == "function" then
        pcall(show_toast_fn, toast_msg, toast_col)
    end
    print(string.format(
        "[BalatroAdvisor:Sync] status=%s host=%s pulled=%d pushed=%d del_loc=%d del_rem=%d detail=%s",
        tostring(res.status),
        tostring(res.host or "-"),
        pulled_n,
        pushed_n,
        del_loc_n,
        del_rem_n,
        tostring(res.detail or "-")
    ))
end

function M.install_hooks()
    if hooks_installed or not M.is_configured() then return end
    hooks_installed = true

    -- Sync when returning to or leaving the app on iOS
    if love then
        local orig_focus = love.focus
        love.focus = function(focused)
            if orig_focus then orig_focus(focused) end
            local now = (love.timer and love.timer.getTime()) or os.time()
            if focused then
                if now - last_focus_sync_time >= 5.0 then
                    last_focus_sync_time = now
                    M.request_sync("two_way", false)
                end
            else
                -- App going to background: push latest progress immediately before iOS suspends
                M.request_sync("push_only", false)
            end
        end
    end

    -- Trigger initial background two-way sync on launch (unless a sync was already triggered)
    if not in_flight then
        M.request_sync("two_way", false)
    end
end

function M.update(dt, show_toast_fn)
    if not M.is_configured() then return end
    if not hooks_installed then M.install_hooks() end

    -- 1. Poll background worker result channel (non-blocking)
    if love and love.thread then
        local res_chan = love.thread.getChannel(RES_CHAN_NAME)
        local res = res_chan:pop()
        if res then
            in_flight = false
            handle_sync_result(res, show_toast_fn)
            if queued_mode then
                local m = queued_mode
                local man = queued_manual
                queued_mode = nil
                queued_manual = false
                dispatch_sync(m, man)
            end
        end
    end

    -- 2. Sync cleanly after a match ends (Game Over, Ante 8 Win, or returning to Main Menu)
    --    Never spam syncs or toasts during active hands/discards/shops; app backgrounding
    --    (love.focus(false)) handles silent mid-run handoff if you switch to your Mac mid-match.
    if G and G.STATES and G.STATE ~= last_state then
        if G.STATE == G.STATES.GAME_OVER then
            M.schedule_sync(2.0, "two_way")
        end
        last_state = G.STATE
    end

    local run_won = (G and G.GAME and G.GAME.won) == true
    if run_won and not last_run_won then
        M.schedule_sync(2.0, "push_only")
    end
    last_run_won = run_won

    if G and G.STAGES and G.STAGE ~= last_stage then
        if last_stage == G.STAGES.RUN and G.STAGE == G.STAGES.MAIN_MENU then
            M.schedule_sync(1.5, "two_way")
        end
        last_stage = G.STAGE
    end

    -- 3. Debounced sync dispatch
    if debounce_timer > 0 then
        debounce_timer = debounce_timer - (dt or 0.016)
        if debounce_timer <= 0 then
            debounce_timer = 0
            local m = queued_mode or "two_way"
            queued_mode = nil
            dispatch_sync(m, false)
        end
    end
end

return M
