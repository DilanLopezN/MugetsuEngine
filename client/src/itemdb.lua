-- Catálogo global de itens (num -> def), populado pelo S_ITEM_DEFS no login.
-- Dá nome/ícone/preço dos itens p/ o inventário, a loja, etc.

local ItemDB = { defs = {} }

function ItemDB.setAll(list) ItemDB.defs = list end
function ItemDB.get(num) return ItemDB.defs[num] end

function ItemDB.name(num)
    if not num or num <= 0 then return "-" end
    local d = ItemDB.defs[num]
    if d and d.name and d.name ~= "" then return d.name end
    return "Item " .. num
end

function ItemDB.icon(num)
    local d = ItemDB.defs[num]
    return (d and d.pic) or 0
end

function ItemDB.price(num)
    local d = ItemDB.defs[num]
    return (d and d.price) or 0
end

return ItemDB
