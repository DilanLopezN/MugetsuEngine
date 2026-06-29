-- Ícones de item (assets/items/N.png ou .bmp). Cada arquivo é 64x32 (2 células 32x32);
-- usamos a primeira célula como ícone. Color-key pelo pixel (0,0) via Gfx.

local Gfx = require("src.gfx")

local ItemGfx = { dir = "assets/items/", SIZE = 32 }
local quadCache = {}

function ItemGfx.rec(num)
    if not num or num <= 0 then return nil end
    return Gfx.load(ItemGfx.dir .. num)
end

-- desenha o ícone (1ª célula) em x,y com a escala dada. Retorna true se desenhou.
function ItemGfx.draw(num, x, y, scale)
    local rec = ItemGfx.rec(num)
    if not rec then return false end
    scale = scale or 1
    local sz = math.min(ItemGfx.SIZE, rec.w, rec.h)
    local q = quadCache[num]
    if not q then
        q = love.graphics.newQuad(0, 0, sz, sz, rec.w, rec.h)
        quadCache[num] = q
    end
    Gfx.useKey(rec)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(rec.image, q, x, y, 0, scale, scale)
    Gfx.clear()
    return true
end

return ItemGfx
