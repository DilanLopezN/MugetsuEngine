-- Catálogo global de NPCs (num -> def), populado pelo S_NPC_DEFS no login.
-- Dá nome dos NPCs p/ os seletores (picker) por nome em vez de ID.

local NpcDB = { defs = {} }

function NpcDB.setAll(list) NpcDB.defs = list or {} end
function NpcDB.get(num) return NpcDB.defs[num] end

function NpcDB.name(num)
    if not num or num <= 0 then return "-" end
    local d = NpcDB.defs[num]
    if d and d.name and d.name ~= "" then return d.name end
    return "NPC " .. num
end

return NpcDB
