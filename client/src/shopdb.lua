-- Catálogo global de Lojas (num -> def), populado pelo S_SHOP_DEFS.
-- Dá nome das lojas p/ o seletor (picker) por nome no editor de mapa.

local ShopDB = { defs = {} }

function ShopDB.setAll(list) ShopDB.defs = list or {} end
function ShopDB.get(num) return ShopDB.defs[num] end

function ShopDB.name(num)
    if not num or num <= 0 then return "-" end
    local d = ShopDB.defs[num]
    if d and d.name and d.name ~= "" then return d.name end
    return "Loja " .. num
end

return ShopDB
