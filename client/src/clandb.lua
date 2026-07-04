-- Catálogo global de clãs (num -> def), populado pelo S_CLAN_DEFS no login.
-- Substitui o conceito antigo de "vila": o byte vila do personagem referencia
-- um clã deste catálogo. Dá o nome do clã p/ a ficha, o ranking e a criação.

local ClanDB = { defs = {} }

function ClanDB.setAll(list) ClanDB.defs = list or {} end
function ClanDB.get(num) return ClanDB.defs[num] end

function ClanDB.name(num)
    local d = ClanDB.defs[num]
    if d and d.name and d.name ~= "" then return d.name end
    return "Sem clã"
end

-- lista dos clãs válidos (com nome) p/ o seletor de criação: { {num, name}, ... }
function ClanDB.options()
    local out = {}
    for num, d in pairs(ClanDB.defs) do
        if d and d.name and d.name ~= "" then out[#out + 1] = { num = num, name = d.name } end
    end
    table.sort(out, function(a, b) return a.num < b.num end)
    return out
end

return ClanDB
