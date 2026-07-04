-- Render do mapa (camadas). Assume que a câmera já foi aplicada.
--
-- Ordem fiel ao Render_Graphics do Eclipse:
--   1) camadas BAIXAS  (Ground, Autotile, Mask, Mask2)  -> BltMapTile
--   2) entidades (player, npcs, itens) ordenadas por Y
--   3) camadas de CIMA (Fringe, Fringe2)                 -> BltMapFringeTile
-- Assim uma árvore no Fringe2 cobre o personagem (efeito de passar por trás).
--
-- Regra do Eclipse: um tile normal só desenha se Tileset>0 E (X>0 OU Y>0).
-- O tile (0,0) de cada tileset é tratado como vazio/transparente.

local Tileset = require("src.tileset")
local MapData = require("src.mapdata")
local Auto = require("src.autotile")
local Anim = require("src.anim")
local Backgrounds = require("src.backgrounds")

local TILE = 32
local AUTO_LAYER = 2
local LOW_FROM, LOW_TO = 1, 4    -- Ground, Autotile, Mask, Mask2
local HIGH_FROM, HIGH_TO = 5, 6  -- Fringe, Fringe2

local Render = { autoAnim = 0, _t = 0, _autoT = 0 }

local function tileScale(lay)
    local scale = tonumber(lay.scale) or 100
    if scale <= 0 then scale = 100 end
    scale = math.max(MapData.MIN_TILE_SCALE, math.min(MapData.MAX_TILE_SCALE, scale))
    return scale / 100
end

function Render.update(dt)
    Render._t = Render._t + dt
    Render._autoT = Render._autoT + dt
    while Render._autoT >= 0.18 do
        Render._autoT = Render._autoT - 0.18
        Render.autoAnim = (Render.autoAnim + 1) % 4
    end
end

-- desenha um tile de uma camada (não-autotile), aplicando a regra (X>0 ou Y>0)
local function drawTileLayer(lay, px, py)
    if lay.tileset <= 0 then return end
    local customFrame = lay.fw and lay.fw > 0 and lay.fh and lay.fh > 0
    local animatedFrame = lay.fw and lay.fw < 0
    local animFrames = lay.animFrames
    local hasFrameAnim = animFrames and #animFrames > 0
    local scale = tileScale(lay)
    if not customFrame and not animatedFrame and not hasFrameAnim and lay.x == 0 and lay.y == 0 then return end -- (0,0) = vazio (regra Eclipse)
    if hasFrameAnim then
        local frameMs = math.max(1, lay.animMs or 180)
        local idx = (math.floor((Render._t * 1000) / frameMs) % #animFrames) + 1
        local fr = animFrames[idx] or animFrames[1]
        local fts = Tileset.get(fr.tileset or lay.tileset)
        if fts then
            Tileset.useKey(fts)
            if fr.fw and fr.fw > 0 and fr.fh and fr.fh > 0 then
                Tileset.drawRegion(fts, fr.x or lay.x, fr.y or lay.y, fr.fw, fr.fh, px, py, fr.fw * scale, fr.fh * scale)
            else
                Tileset.drawTile(fts, fr.x or lay.x, fr.y or lay.y, px, py, scale)
            end
            Tileset.clear()
        end
    else
        local ts = Tileset.get(lay.tileset)
        if not ts then return end
        Tileset.useKey(ts)
        if animatedFrame then
            local frames, frameMs, stepX, stepY = Tileset.decodeAnim(lay.fw, lay.fh)
            Tileset.drawAnimatedTile(ts, lay.x, lay.y, frames, frameMs, Render._t, px, py, stepX, stepY, scale)
        elseif customFrame then
            Tileset.drawRegion(ts, lay.x, lay.y, lay.fw, lay.fh, px, py, TILE * scale, TILE * scale)
        else
            Tileset.drawTile(ts, lay.x, lay.y, px, py, scale)
        end
        Tileset.clear()
    end
end

local function clampBounds(map, minX, minY, maxX, maxY)
    return math.max(0, minX or 0), math.max(0, minY or 0),
           math.min(map.maxX, maxX or map.maxX), math.min(map.maxY, maxY or map.maxY)
end

-- PNG de fundo do mapa (assets/backgrounds), atrás de TODAS as camadas
function Render.drawBackground(map)
    Backgrounds.draw(map)
end

-- ---- colisão de domínios: tela dividida de verdade ----
-- Quando 2+ domínios ficam abertos no mesmo mapa (diferença de refinamento
-- ≤20%), o servidor manda S_DOMAIN_CLASH e a tela se divide em fatias, uma por
-- domínio: cada fatia mostra a ARENA daquele domínio (S_MAP_PREVIEW) como
-- cenário, centralizada, com a luta real (todos no MESMO mapa jogável) e a
-- animação do domínio da fatia desenhadas por cima, também centralizadas.

local clashOwners = nil
local previewMaps = {} -- [num] = MapData (arenas recebidas via S_MAP_PREVIEW)
local CLASH_COLORS = {
    { 0.55, 0.2, 0.9 }, { 0.9, 0.25, 0.2 }, { 0.2, 0.7, 0.95 },
    { 0.3, 0.9, 0.4 }, { 0.95, 0.6, 0.2 },
}

function Render.setDomainClash(list)
    if list and #list >= 2 then clashOwners = list else clashOwners = nil end
end

function Render.setPreviewMap(num, m)
    previewMaps[num] = m
end

function Render.previewMap(num)
    if num and num > 0 then return previewMaps[num] end
    return nil
end

-- lista das fatias do clash ({idx, name, mapNum}) ou nil se não há colisão
function Render.clashSlices()
    return clashOwners
end

-- ---- embate de domínios (empate de refinamento): barra de consumo de EA ----
-- O servidor consome EA crescente de cada lado; a barra única pende pro lado
-- de quem tem mais EA. Quem zerar primeiro perde o domínio.

local domainDuel = nil

function Render.setDomainDuel(d)
    domainDuel = d
end

function Render.drawDomainDuel(w)
    local d = domainDuel
    if not d then return end
    -- alinha os lados da barra com as fatias da tela dividida (esq = fatia 1)
    local aName, aMp, bName, bMp = d.aName, d.aMp, d.bName, d.bMp
    if clashOwners and clashOwners[1] and clashOwners[1].idx == d.bIdx then
        aName, aMp, bName, bMp = bName, bMp, aName, aMp
    end
    local bw, bh = math.floor(w * 0.46), 20
    local bx, by = math.floor((w - bw) / 2), 64
    local total = (aMp or 0) + (bMp or 0)
    local frac = total > 0 and (aMp or 0) / total or 0.5
    local split = math.floor(bw * frac)
    love.graphics.setColor(0, 0, 0, 0.7)
    love.graphics.rectangle("fill", bx - 3, by - 3, bw + 6, bh + 6, 4, 4)
    love.graphics.setColor(0.55, 0.25, 0.95) -- lado esquerdo (fatia 1)
    love.graphics.rectangle("fill", bx, by, split, bh)
    love.graphics.setColor(0.95, 0.3, 0.2) -- lado direito (fatia 2)
    love.graphics.rectangle("fill", bx + split, by, bw - split, bh)
    local t = love.timer.getTime()
    love.graphics.setColor(1, 1, 1, 0.65 + 0.35 * math.sin(t * 6)) -- divisor pulsante
    love.graphics.rectangle("fill", bx + split - 2, by - 5, 4, bh + 10)
    local font = love.graphics.getFont()
    love.graphics.setColor(1, 1, 1)
    love.graphics.print(("%s  %d EA"):format(aName or "?", aMp or 0), bx, by - 18)
    local rt = ("%d EA  %s"):format(bMp or 0, bName or "?")
    love.graphics.print(rt, bx + bw - font:getWidth(rt), by - 18)
    local title = "EMBATE DE DOMÍNIOS"
    love.graphics.setColor(0, 0, 0, 0.8)
    love.graphics.print(title, bx + (bw - font:getWidth(title)) / 2 + 1, by + 4)
    love.graphics.setColor(1, 0.95, 0.6)
    love.graphics.print(title, bx + (bw - font:getWidth(title)) / 2, by + 3)
    love.graphics.setColor(1, 1, 1)
end

-- desenhado em ESPAÇO DE TELA (depois do camera:reset), antes da UI
function Render.drawDomainClash(w, h)
    if not clashOwners then return end
    local n = #clashOwners
    local sw = w / n
    local t = love.timer.getTime()
    local pulse = 0.10 + 0.05 * math.sin(t * 2)
    for i, o in ipairs(clashOwners) do
        local c = CLASH_COLORS[(i - 1) % #CLASH_COLORS + 1]
        local x = (i - 1) * sw
        love.graphics.setColor(c[1], c[2], c[3], pulse)
        love.graphics.rectangle("fill", x, 0, sw, h)
        local label = "Domínio de " .. (o.name or "?")
        local fw = love.graphics.getFont():getWidth(label)
        love.graphics.setColor(0, 0, 0, 0.55)
        love.graphics.rectangle("fill", x + (sw - fw) / 2 - 8, 34, fw + 16, 22, 4, 4)
        love.graphics.setColor(math.min(1, c[1] * 1.4), math.min(1, c[2] * 1.4), math.min(1, c[3] * 1.4))
        love.graphics.print(label, x + (sw - fw) / 2, 38)
        if i > 1 then -- divisor pulsante entre as faixas
            love.graphics.setColor(1, 1, 1, 0.3 + 0.2 * math.sin(t * 3))
            love.graphics.rectangle("fill", x - 2, 0, 4, h)
        end
    end
    love.graphics.setColor(1, 1, 1)
end

-- camadas baixas (abaixo das entidades)
function Render.drawLower(map, minX, minY, maxX, maxY)
    minX, minY, maxX, maxY = clampBounds(map, minX, minY, maxX, maxY)
    for l = LOW_FROM, LOW_TO do
        if l == AUTO_LAYER then
            for x = minX, maxX do
                for y = minY, maxY do
                    Auto.drawTile(map, x, y, Render.autoAnim)
                end
            end
        else
            for x = minX, maxX do
                local col = map.tiles[x]
                for y = minY, maxY do
                    drawTileLayer(col[y].layer[l], x * TILE, y * TILE)
                end
            end
        end
    end
end

-- camadas de cima / fringe (acima das entidades)
function Render.drawUpper(map, minX, minY, maxX, maxY)
    minX, minY, maxX, maxY = clampBounds(map, minX, minY, maxX, maxY)
    for l = HIGH_FROM, HIGH_TO do
        for x = minX, maxX do
            local col = map.tiles[x]
            for y = minY, maxY do
                drawTileLayer(col[y].layer[l], x * TILE, y * TILE)
            end
        end
    end
end

function Render.drawMapAnimations(map, minX, minY, maxX, maxY)
    minX, minY, maxX, maxY = clampBounds(map, minX, minY, maxX, maxY)
    for x = minX, maxX do
        local col = map.tiles[x]
        for y = minY, maxY do
            local anim = col[y].animation or 0
            if anim > 0 then
                Anim.draw(anim, x * TILE + TILE / 2, y * TILE + TILE / 2, Render._t, 1)
            end
        end
    end
end

function Render.visibleBounds(cam, map, winW, winH)
    local minX = math.floor(cam.x / TILE) - 1
    local minY = math.floor(cam.y / TILE) - 1
    local maxX = math.floor((cam.x + winW) / TILE) + 1
    local maxY = math.floor((cam.y + winH) / TILE) + 1
    return minX, minY, maxX, maxY
end

Render.TILE = TILE
return Render
