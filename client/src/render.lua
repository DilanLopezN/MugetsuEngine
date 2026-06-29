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

local TILE = 32
local AUTO_LAYER = 2
local LOW_FROM, LOW_TO = 1, 4    -- Ground, Autotile, Mask, Mask2
local HIGH_FROM, HIGH_TO = 5, 6  -- Fringe, Fringe2

local Render = { autoAnim = 0, _t = 0 }

function Render.update(dt)
    Render._t = Render._t + dt
    if Render._t >= 0.18 then
        Render._t = Render._t - 0.18
        Render.autoAnim = (Render.autoAnim + 1) % 4
    end
end

-- desenha um tile de uma camada (não-autotile), aplicando a regra (X>0 ou Y>0)
local function drawTileLayer(lay, px, py)
    if lay.tileset <= 0 then return end
    if lay.x == 0 and lay.y == 0 then return end -- (0,0) = vazio (regra Eclipse)
    local ts = Tileset.get(lay.tileset)
    if not ts then return end
    Tileset.useKey(ts)
    Tileset.drawTile(ts, lay.x, lay.y, px, py)
    Tileset.clear()
end

local function clampBounds(map, minX, minY, maxX, maxY)
    return math.max(0, minX or 0), math.max(0, minY or 0),
           math.min(map.maxX, maxX or map.maxX), math.min(map.maxY, maxY or map.maxY)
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

function Render.visibleBounds(cam, map, winW, winH)
    local minX = math.floor(cam.x / TILE) - 1
    local minY = math.floor(cam.y / TILE) - 1
    local maxX = math.floor((cam.x + winW) / TILE) + 1
    local maxY = math.floor((cam.y + winH) / TILE) + 1
    return minX, minY, maxX, maxY
end

Render.TILE = TILE
return Render
