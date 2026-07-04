-- Minimapa (picSSMap do NIP): um retrato pequeno do mapa atual com os tiles
-- pintados por atributo (parede/warp/cura/etc.) + pontos vivos p/ o jogador,
-- players remotos e NPCs. Ativável/desativável na janela de Opções (F10).
--
-- O fundo (tiles) é rasterizado 1px/tile num Canvas cacheado por mapa e só
-- redesenhado quando o mapa muda; a cada frame só desenhamos os pontos.

local MapData = require("src.mapdata")

local Minimap = {}

local BOX = 148   -- lado máximo da caixa do minimapa (px)
local PAD = 12    -- margem até a borda da tela
local ATTR = MapData.ATTR

-- cor de fundo de cada tile por atributo (o resto = chão andável)
local function tileColor(t)
    local a = t.type or 0
    if a == ATTR.BLOCKED then return 0.14, 0.14, 0.18 end
    if a == ATTR.WARP then return 0.30, 0.50, 0.92 end
    if a == ATTR.HEAL then return 0.25, 0.75, 0.35 end
    if a == ATTR.RESOURCE or a == ATTR.DOOR then return 0.45, 0.34, 0.20 end
    if a == ATTR.SHOP or a == ATTR.BANK then return 0.70, 0.62, 0.25 end
    if a == ATTR.TRAP then return 0.65, 0.20, 0.20 end
    -- chão: mais claro se tem algum tile de solo desenhado, mais escuro se vazio
    local ground = t.layer and t.layer[1] and (t.layer[1].tileset or 0) > 0
    if ground then return 0.26, 0.36, 0.26 end
    return 0.16, 0.18, 0.16
end

-- (re)constrói o canvas do mapa `num` (1px por tile)
function Minimap:build(map, num)
    if not map then return end
    local w, h = map.maxX + 1, map.maxY + 1
    if w < 1 or h < 1 then return end
    local canvas = love.graphics.newCanvas(w, h)
    canvas:setFilter("nearest", "nearest")
    local prev = love.graphics.getCanvas()
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0.10, 0.11, 0.13, 1)
    for x = 0, map.maxX do
        local col = map.tiles[x]
        for y = 0, map.maxY do
            local t = col and col[y]
            if t then
                love.graphics.setColor(tileColor(t))
                love.graphics.rectangle("fill", x, y, 1, 1)
            end
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setCanvas(prev)
    self.canvas = canvas
    self.mapNum = num
    self.mapRef = map
    self.tilesW, self.tilesH = w, h
end

-- geometria da caixa na tela (canto inferior direito) e a escala tile->px
function Minimap:geom()
    local sw, sh = love.graphics.getDimensions()
    local tw, th = self.tilesW or 1, self.tilesH or 1
    local scale = math.min(BOX / tw, BOX / th)
    local dw, dh = tw * scale, th * scale
    local x = sw - dw - PAD
    local y = sh - dh - PAD
    return x, y, dw, dh, scale
end

local function dot(mx, my, r, g, b, size)
    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", mx - size / 2 - 1, my - size / 2 - 1, size + 2, size + 2)
    love.graphics.setColor(r, g, b, 1)
    love.graphics.rectangle("fill", mx - size / 2, my - size / 2, size, size)
end

-- desenha o minimapa. `map` = mapa atual, `num` = seu número, mais as coleções
-- de entidades. Não faz nada se o mapa ainda não carregou.
function Minimap:draw(map, num, localP, remotes, npcs)
    if not map or not map.tiles then return end
    if self.mapRef ~= map or self.mapNum ~= num or not self.canvas then
        self:build(map, num)
    end
    if not self.canvas then return end
    local x, y, dw, dh, scale = self:geom()

    -- moldura + fundo do canvas
    love.graphics.setColor(0, 0, 0, 0.5)
    love.graphics.rectangle("fill", x - 3, y - 3, dw + 6, dh + 6, 4, 4)
    love.graphics.setColor(1, 1, 1, 0.92)
    love.graphics.draw(self.canvas, x, y, 0, scale, scale)
    love.graphics.setColor(0.45, 0.55, 0.75, 0.9)
    love.graphics.rectangle("line", x - 3, y - 3, dw + 6, dh + 6, 4, 4)

    love.graphics.setScissor(x, y, dw, dh)
    -- NPCs (vermelho)
    for _, e in pairs(npcs or {}) do
        if e and e.x then dot(x + (e.x + 0.5) * scale, y + (e.y + 0.5) * scale, 0.9, 0.3, 0.3, 3) end
    end
    -- players remotos (ciano)
    for _, e in pairs(remotes or {}) do
        if e and e.x then dot(x + (e.x + 0.5) * scale, y + (e.y + 0.5) * scale, 0.35, 0.85, 0.95, 3) end
    end
    -- eu (amarelo, um pouco maior)
    if localP and localP.x then
        dot(x + (localP.x + 0.5) * scale, y + (localP.y + 0.5) * scale, 1, 0.9, 0.25, 4)
    end
    love.graphics.setScissor()
    love.graphics.setColor(1, 1, 1, 1)
end

return Minimap
