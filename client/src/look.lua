-- Aparência composta (criação de personagem): sprite base "crua" tingida pelo
-- tom de pele + camadas de cabelo/olhos/roupa, tudo de assets/sprite_creator/
-- {base,hair,eyes,clothes}. Cada camada é um spritesheet no MESMO formato dos
-- personagens (4 linhas de direção: baixo/esq/dir/cima; colunas = frames de
-- andar) — o recorte usa o grid automático do sprite.lua, então basta os PNGs
-- das camadas casarem com o grid da base p/ encaixarem no corpo.

local Gfx = require("src.gfx")
local Sprite = require("src.sprite")

local Look = {}
Look.DIR = "assets/sprite_creator/"
Look.KINDS = { "base", "hair", "eyes", "clothes" }

-- Tons de pele: multiplicam a COR da base (desenhe as bases claras/neutras —
-- tinta escurece, nunca clareia). Índice 0 = original (sem tinta).
Look.TONES = {
    { name = "Original", 1, 1, 1 },
    { name = "Claro", 1, 0.92, 0.84 },
    { name = "Bronze", 0.96, 0.80, 0.62 },
    { name = "Pardo", 0.84, 0.64, 0.48 },
    { name = "Moreno", 0.68, 0.48, 0.34 },
    { name = "Negro", 0.50, 0.35, 0.26 },
}

local listCache = {}
-- nomes (sem extensão) dos sheets de uma pasta, ordenados; cacheado.
function Look.list(kind)
    if listCache[kind] then return listCache[kind] end
    local out = {}
    local ok, items = pcall(love.filesystem.getDirectoryItems, Look.DIR .. kind)
    for _, f in ipairs(ok and items or {}) do
        local stem = f:match("^(.+)%.[Pp][Nn][Gg]$") or f:match("^(.+)%.[Bb][Mm][Pp]$")
        if stem then out[#out + 1] = stem end
    end
    table.sort(out)
    listCache[kind] = out
    return out
end

function Look.sheet(kind, name)
    if not name or name == "" then return nil end
    return Gfx.load(Look.DIR .. kind .. "/" .. name)
end

function Look.toneColor(tone)
    local t = Look.TONES[(tone or 0) + 1] or Look.TONES[1]
    return t[1], t[2], t[3]
end

-- a entidade usa aparência composta AGORA? Só quando o sprite atual é o "não
-- transformado" do look — transformações trocam o sprite numérico e vencem.
-- Retorna o look ou nil.
function Look.active(e)
    local lk = e and e.look
    if lk and lk.base and lk.base ~= "" and (e.sprite or 1) == (lk.sprite or 1) then
        return lk
    end
    return nil
end

-- desenha UMA camada alinhada ao frame da base (mesma técnica do paperdoll:
-- grid próprio da camada, escala e âncora da base p/ encaixar no corpo).
local function drawLayer(kind, name, col, row, scale, footX, footYb, flip, r, g, b)
    local rec = Look.sheet(kind, name)
    if not rec then return end
    local lyt = Sprite.layout(rec)
    local q = Sprite.quadOf(rec, lyt, math.min(col, lyt.cols - 1), math.min(row, lyt.rows - 1))
    local dw, dh = lyt.fw * scale, lyt.fh * scale
    local px = footX - dw / 2
    Gfx.useKey(rec)
    love.graphics.setColor(r or 1, g or 1, b or 1)
    love.graphics.draw(rec.image, q, flip and (px + dw) or px, footYb - dh, 0, flip and -scale or scale, scale)
    love.graphics.setColor(1, 1, 1)
    Gfx.clear()
end

-- desenha o personagem composto: base (tingida pelo tom) + roupa + olhos +
-- cabelo, com os pés ancorados em (footX, footYb) na escala dada (a da base).
function Look.drawFrame(lk, col, row, scale, footX, footYb, flip)
    local r, g, b = Look.toneColor(lk.tone)
    drawLayer("base", lk.base, col, row, scale, footX, footYb, flip, r, g, b)
    drawLayer("clothes", lk.clothes, col, row, scale, footX, footYb, flip)
    drawLayer("eyes", lk.eyes, col, row, scale, footX, footYb, flip)
    drawLayer("hair", lk.hair, col, row, scale, footX, footYb, flip)
end

-- preview p/ a tela de criação: desenha em (x, y) com zoom extra e retorna a
-- largura/altura desenhadas (nil sem base — chamador mostra fallback).
function Look.drawPreview(lk, x, y, zoom, dir, moving, animTime)
    local rec = Look.sheet("base", lk and lk.base)
    if not rec then return nil end
    local lyt = Sprite.layout(rec)
    local col, row = Sprite.frameIndex(lyt, dir or Sprite.DIR.DOWN, moving or false, false, animTime or 0)
    local s = lyt.scale * (zoom or 1)
    local dw, dh = lyt.fw * s, lyt.fh * s
    Look.drawFrame(lk, col, row, s, x + dw / 2, y + dh, false)
    return dw, dh
end

return Look
