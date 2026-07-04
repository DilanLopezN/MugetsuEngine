-- Catálogo global de técnicas inatas/spells (num -> def), populado pelo S_SPELL_DEFS no
-- login. Dá nome das magias p/ os seletores (picker) por nome em vez de ID.

local SpellDB = { defs = {} }

function SpellDB.setAll(list) SpellDB.defs = list or {} end
function SpellDB.get(num) return SpellDB.defs[num] end

function SpellDB.name(num)
    if not num or num <= 0 then return "-" end
    local d = SpellDB.defs[num]
    if d and d.name and d.name ~= "" then return d.name end
    return "Técnica Inata " .. num
end

return SpellDB
