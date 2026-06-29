-- Catálogo global de Recursos (num -> def), populado pelo S_RESOURCE_DEFS.
-- Dá nome dos recursos p/ o seletor (picker) por nome no editor de mapa.

local ResourceDB = { defs = {} }

function ResourceDB.setAll(list) ResourceDB.defs = list or {} end
function ResourceDB.get(num) return ResourceDB.defs[num] end

function ResourceDB.name(num)
    if not num or num <= 0 then return "-" end
    local d = ResourceDB.defs[num]
    if d and d.name and d.name ~= "" then return d.name end
    return "Recurso " .. num
end

return ResourceDB
