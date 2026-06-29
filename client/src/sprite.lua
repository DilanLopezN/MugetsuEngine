-- Personagens/NPCs. Centraliza a leitura do spritesheet para o player, menu e
-- editores aceitarem os mesmos formatos e o mesmo ritmo de animacao.
--
-- O recorte e o TAMANHO de exibição vêm de uma "def" por número de sprite
-- (Sprite.defs[num] = {cols, rows, displayH}), sincronizada pelo servidor e
-- editada no spriteeditor.lua. Quando não há def, tudo é automático: a grade é
-- deduzida pelo tamanho da imagem e a escala é 1, exceto para spritesheets
-- gigantes (frame > 4 tiles), que caem para ~3 tiles para não cobrir a tela.

local Gfx = require("src.gfx")

local Sprite = {
    dir = "assets/characters/",
    TILE = 32,
    frameTime = 0.08,
    defs = {},          -- [num] = { num, cols, rows, displayH }
}

-- frame muito alto (em px) a partir do qual o modo automático reduz a exibição,
-- e a altura-alvo usada nesse caso. Mantém sprites legados (<=128px) intactos.
local AUTO_SHRINK_ABOVE = 128
local AUTO_TARGET_H = 96

local DIR_UP, DIR_DOWN, DIR_LEFT, DIR_RIGHT = 0, 1, 2, 3
local DIR_ROW = { [DIR_DOWN] = 0, [DIR_LEFT] = 1, [DIR_RIGHT] = 2, [DIR_UP] = 3 }

----------------------------------------------------------------------
-- Catálogo de defs (vem do servidor; ver main.lua / spriteeditor.lua)
----------------------------------------------------------------------
function Sprite.setDefs(list) Sprite.defs = list or {} end
function Sprite.getDef(num) return num and Sprite.defs[num] or nil end

-- chave de um quadro (col,row) na tabela de offsets por frame
function Sprite.frameKey(col, row) return col .. ":" .. row end

-- o quadro (col,row) está espelhado na horizontal? (ajuste por frame)
function Sprite.frameFlipX(layout, col, row)
    local fo = layout and layout.frameOff and layout.frameOff[Sprite.frameKey(col, row)]
    return fo ~= nil and fo.flipX == true
end

function Sprite.load(num)
    if not num or num <= 0 then return nil end
    return Gfx.load(Sprite.dir .. num)
end

-- grade automática (sem def): 4x4 legado, 3x4 comum, ou imagem única.
local function autoCols(w)
    if w >= Sprite.TILE * 4 then return 4 end
    if w >= Sprite.TILE * 3 then return 3 end
    return 1
end
local function autoRows(h)
    return h >= Sprite.TILE * 4 and 4 or 1
end

-- parâmetros de animação automáticos: por padrão TODAS as colunas são frames de
-- caminhada (ex.: sheet 4x4 = 4 frames de andar), parado na 1ª coluna, e a ÚLTIMA
-- coluna também serve como pose de ATAQUE (mostrada ao atacar parado).
local function autoIdle(cols)  return 0 end
local function autoWalk(cols)  return cols >= 2 and cols or 0 end
local function autoAttack(cols) return cols >= 2 and (cols - 1) or -1 end

-- coluna da animação de andar: ciclo LINEAR sobre n colunas (0,1,...,n-1, repete).
local function walkCol(n, animTime, frameTime)
    if n <= 1 then return 0 end
    return math.floor((animTime or 0) / frameTime) % n
end

-- Layout do sprite: usa a def (campos auto = -1/0) com fallback pelo tamanho.
-- Retorna { cols, rows, fw, fh, scale, idleCol, walkFrames, frameTime, attackCol }.
function Sprite.layout(rec, num)
    if not rec then return nil end
    local def = Sprite.getDef(num)
    local cols = (def and def.cols and def.cols > 0) and def.cols or autoCols(rec.w)
    local rows = (def and def.rows and def.rows > 0) and def.rows or autoRows(rec.h)
    cols = math.max(1, math.min(cols, rec.w))
    rows = math.max(1, math.min(rows, rec.h))
    -- tamanho do quadro: explícito na def, ou derivado (sheet / cols|rows)
    local fw = (def and def.frameW and def.frameW > 0) and def.frameW or math.max(1, math.floor(rec.w / cols))
    local fh = (def and def.frameH and def.frameH > 0) and def.frameH or math.max(1, math.floor(rec.h / rows))
    local spacingX = (def and def.spacingX) or 0
    local spacingY = (def and def.spacingY) or 0

    local displayH
    if def and def.displayH and def.displayH > 0 then
        displayH = def.displayH
    elseif fh > AUTO_SHRINK_ABOVE then
        displayH = AUTO_TARGET_H
    else
        displayH = fh
    end

    local idleCol   = (def and def.idleCol and def.idleCol >= 0) and def.idleCol or autoIdle(cols)
    local walkFrames = (def and def.walkFrames and def.walkFrames > 0) and def.walkFrames or autoWalk(cols)
    local frameMs   = (def and def.frameMs and def.frameMs > 0) and def.frameMs or (Sprite.frameTime * 1000)
    local attackCol = (def and def.attackCol and def.attackCol >= 0) and def.attackCol or autoAttack(cols)

    return {
        cols = cols, rows = rows, fw = fw, fh = fh, scale = displayH / fh,
        idleCol = idleCol, walkFrames = walkFrames, frameTime = frameMs / 1000, attackCol = attackCol,
        offsetX = (def and def.offsetX) or 0, offsetY = (def and def.offsetY) or 0,
        spacingX = spacingX, spacingY = spacingY,
        frameOff = (def and def.frameOff) or nil, -- [ "col:row" ] = { dx, dy }
    }
end

-- coluna/linha do frame atual dada a direção e o estado (pura, sem rec).
function Sprite.frameIndex(layout, dir, moving, attacking, animTime)
    local row = DIR_ROW[dir] or 0
    if row >= layout.rows then row = 0 end

    local cols = layout.cols
    local col
    local ac = layout.attackCol
    -- prioridade do MOVIMENTO: andando usa o ciclo de caminhada (a última coluna
    -- "entra" no andar); parado + atacando mostra a pose de ataque; senão, parado.
    if moving and (layout.walkFrames or 0) > 0 then
        col = walkCol(math.min(layout.walkFrames, cols), animTime, layout.frameTime or Sprite.frameTime)
    elseif attacking and ac and ac >= 0 and ac < cols then
        col = ac
    else
        col = layout.idleCol or 0
    end
    if col >= cols then col = cols - 1 end
    if col < 0 then col = 0 end
    return col, row
end

-- Quad de um (col,row) num layout/imagem. Aplica offset global + espaço entre
-- quadros (passo = frame + spacing) + ajuste fino por quadro (frameOff).
function Sprite.quadOf(rec, layout, col, row)
    local x = (layout.offsetX or 0) + col * (layout.fw + (layout.spacingX or 0))
    local y = (layout.offsetY or 0) + row * (layout.fh + (layout.spacingY or 0))
    local fo = layout.frameOff and layout.frameOff[Sprite.frameKey(col, row)]
    if fo then x = x + (fo.dx or 0); y = y + (fo.dy or 0) end
    return love.graphics.newQuad(math.floor(x + 0.5), math.floor(y + 0.5), layout.fw, layout.fh, rec.w, rec.h)
end

-- Conveniência: layout + frame + quad. Retorna quad, layout, col, row.
function Sprite.quad(rec, dir, moving, attacking, animTime, num)
    local layout = Sprite.layout(rec, num)
    if not layout then return nil end
    local col, row = Sprite.frameIndex(layout, dir, moving, attacking, animTime)
    return Sprite.quadOf(rec, layout, col, row), layout, col, row
end

-- Preview do sprite `num`. `zoom` é um fator EXTRA por cima da escala da def
-- (UI), default 1. Retorna largura/altura desenhadas (já com escala) ou nil.
function Sprite.drawPreview(num, x, y, zoom, dir, moving, animTime)
    local rec = Sprite.load(num)
    if not rec then return nil end
    local quad, layout, col, row = Sprite.quad(rec, dir or DIR_DOWN, moving or false, false, animTime or 0, num)
    if not quad then return nil end
    local s = layout.scale * (zoom or 1)
    local flip = Sprite.frameFlipX(layout, col, row)
    Gfx.useKey(rec)
    love.graphics.draw(rec.image, quad, flip and (x + layout.fw * s) or x, y, 0, flip and -s or s, s)
    Gfx.clear()
    return layout.fw * s, layout.fh * s
end

Sprite.DIR = { UP = DIR_UP, DOWN = DIR_DOWN, LEFT = DIR_LEFT, RIGHT = DIR_RIGHT }
return Sprite
