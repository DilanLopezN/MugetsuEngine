-- Ícones de spell (assets/spellicons/N.png ou .bmp, ~43x32). Desenha a imagem inteira
-- escalada para caber num quadrado de 'size'. Color-key pelo pixel (0,0).

local Gfx = require("src.gfx")

local SpellGfx = { dir = "assets/spellicons/" }

function SpellGfx.rec(num)
    if not num or num <= 0 then return nil end
    return Gfx.load(SpellGfx.dir .. num)
end

function SpellGfx.invalidate(num)
    if not num or num <= 0 then return end
    for _, ext in ipairs(Gfx.extensions) do
        Gfx.invalidate(SpellGfx.dir .. num .. ext)
    end
    Gfx.invalidate(SpellGfx.dir .. num)
end

-- desenha o ícone num quadrado size x size em (x,y). Retorna true se desenhou.
function SpellGfx.draw(num, x, y, size)
    local rec = SpellGfx.rec(num)
    if not rec then return false end
    size = size or 32
    local sx = size / rec.w
    local sy = size / rec.h
    Gfx.useKey(rec)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(rec.image, x, y, 0, sx, sy)
    Gfx.clear()
    return true
end

return SpellGfx
