-- usage: luajit test_jokers.lua <engine.lua> ; exits 1 if the returned order is not a permutation
local Engine = assert(loadfile(arg[1]))()
local function J(key, ab) return { config = { center = { key = key, rarity = 1 } }, ability = ab or {}, sell_cost = 2 } end
local bus, plain, scary, gros, bp = J("j_ride_the_bus", { mult = 6 }), J("j_joker", { mult = 4 }), J("j_scary_face"), J("j_gros_michel", { extra = { mult = 15 } }), J("j_blueprint")
local names = { [bus] = "Bus", [plain] = "Joker", [scary] = "Scary", [gros] = "Gros", [bp] = "BP" }
local value = { [bus] = 6, [plain] = 4, [scary] = 1, [gros] = 15, [bp] = 0 }
G = { jokers = { cards = {} }, hand = { cards = {} }, GAME = {} }
DV = nil
-- Score = sum of each slot's effect; Blueprint copies the Joker to its right (chains resolve)
Engine.simulate = function(_, _, order)
    local total = 0
    for i = 1, #order do
        local k = i
        while order[k] == bp do k = k + 1 end
        total = total + (order[k] and value[order[k]] or 0)
    end
    return { ev = total, min = total, max = total }
end
local current = { gros, bus, plain, scary, bp } -- Blueprint just bought: last slot
local opt = Engine.optimize_jokers({ {} }, {}, current)
local order = opt and opt.order or current
local seen, out, dup = {}, {}, false
for i, j in ipairs(order) do out[i] = names[j]; if seen[j] then dup = true end; seen[j] = true end
print((dup or #order ~= 5) and "FAIL duplicate/missing:" or "ok   permutation:", table.concat(out, ", "), "score " .. (opt and opt.score.ev or "-"))
os.exit((dup or #order ~= 5) and 1 or 0)
