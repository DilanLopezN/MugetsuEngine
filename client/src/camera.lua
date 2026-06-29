-- Câmera. Renderiza o mapa preenchendo a janela inteira.
-- No jogo segue o player (com clamp nas bordas do mapa, estilo Eclipse);
-- no editor faz scroll livre.

local Camera = {}
Camera.__index = Camera

local TILE = 32

function Camera.new()
    return setmetatable({ x = 0, y = 0 }, Camera)
end

-- limita a câmera às bordas do mapa quando o mapa é maior que a tela;
-- se for menor, centraliza.
function Camera:clamp(map, winW, winH)
    local mw = (map.maxX + 1) * TILE
    local mh = (map.maxY + 1) * TILE
    if mw <= winW then
        self.x = math.floor((mw - winW) / 2)
    else
        self.x = math.max(0, math.min(self.x, mw - winW))
    end
    if mh <= winH then
        self.y = math.floor((mh - winH) / 2)
    else
        self.y = math.max(0, math.min(self.y, mh - winH))
    end
end

-- centraliza no ponto (px,py) em pixels do mundo
function Camera:centerOn(px, py, map, winW, winH)
    self.x = math.floor(px - winW / 2)
    self.y = math.floor(py - winH / 2)
    self:clamp(map, winW, winH)
end

-- scroll livre (editor), com clamp folgado
function Camera:scroll(dx, dy, map, winW, winH)
    self.x = self.x + dx
    self.y = self.y + dy
    local mw = (map.maxX + 1) * TILE
    local mh = (map.maxY + 1) * TILE
    self.x = math.max(-64, math.min(self.x, math.max(0, mw - winW) + 64))
    self.y = math.max(-64, math.min(self.y, math.max(0, mh - winH) + 64))
end

function Camera:apply()
    love.graphics.push()
    love.graphics.translate(-math.floor(self.x), -math.floor(self.y))
end

function Camera:reset()
    love.graphics.pop()
end

-- converte mouse (tela) para tile do mapa
function Camera:mouseTile(mx, my)
    return math.floor((mx + self.x) / TILE), math.floor((my + self.y) / TILE)
end

return Camera
