-- Autotiling — port direto do BltAutotile / isAutotileMatch do modDirectDraw7.bas.
-- Renderiza 4 quadrantes de 16x16 por tile, escolhidos pela vizinhança.
-- Autotile animado: tileset com largura 384 (4 frames de 96px) usa autoAnim.

local Tileset = require("src.tileset")
local MapData = require("src.mapdata")

local Auto = {}
local AUTO = 2 -- índice da camada Autotile (MapData.LAYER_NAMES[2])

-- regra de match: fora do mapa = casa; senão mesmo X/Y/Tileset na camada autotile
local function match(map, x1, y1, x2, y2)
    if x1 < 0 or x1 > map.maxX or x2 < 0 or x2 > map.maxX
        or y1 < 0 or y1 > map.maxY or y2 < 0 or y2 > map.maxY then
        return true
    end
    local a = map.tiles[x1][y1].layer[AUTO]
    local b = map.tiles[x2][y2].layer[AUTO]
    return a.x == b.x and a.y == b.y and a.tileset == b.tileset
end

-- desenha um tile autotile na posição de mundo (x*32, y*32)
function Auto.drawTile(map, x, y, autoAnim)
    local lay = map.tiles[x][y].layer[AUTO]
    local setNum = lay.tileset
    if setNum <= 0 then return end
    local ts = Tileset.get(setNum)
    if not ts then return end

    local bTop = lay.y * 32
    local bLeft = lay.x * 32
    if ts.w == 384 then bLeft = (autoAnim or 0) * 96 end

    local img, quad = ts.image, Auto._quad(ts)
    Tileset.useKey(ts)

    local function blt(srcL, srcT, dstX, dstY)
        quad:setViewport(srcL, srcT, 16, 16, ts.w, ts.h)
        love.graphics.draw(img, quad, dstX, dstY)
    end

    local m = match
    -- ###### top left ######
    local rL, rT = bLeft + 0, bTop + 32
    if m(map, x, y, x-1, y) then
        rL, rT = bLeft + 64, bTop + 32
        if m(map, x, y, x+1, y) then rL, rT = bLeft + 32, bTop + 32 end
    end
    if m(map, x, y, x, y-1) then
        rL, rT = bLeft + 0, bTop + 96
        if m(map, x, y, x, y+1) then rL, rT = bLeft + 0, bTop + 64 end
    end
    if m(map, x, y, x-1, y) and m(map, x, y, x, y-1) then
        rL, rT = bLeft + 64, bTop + 0
        if m(map, x, y, x-1, y-1) then rL, rT = bLeft + 64, bTop + 96 end
    end
    if (m(map,x,y,x-1,y) and m(map,x,y,x,y-1) and m(map,x,y,x,y+1) and m(map,x,y,x-1,y-1) and m(map,x,y,x-1,y+1))
        or (m(map,x,y,x-1,y) and m(map,x,y,x+1,y) and m(map,x,y,x,y-1) and m(map,x,y,x+1,y-1) and m(map,x,y,x-1,y-1)) then
        rL, rT = bLeft + 32, bTop + 64
    end
    blt(rL, rT, x*32, y*32)

    -- ###### top right ######
    rL, rT = bLeft + 80, bTop + 32
    if m(map, x, y, x+1, y) then
        rL, rT = bLeft + 16, bTop + 32
        if m(map, x, y, x-1, y) then rL, rT = bLeft + 48, bTop + 32 end
    end
    if m(map, x, y, x, y-1) then
        rL, rT = bLeft + 80, bTop + 96
        if m(map, x, y, x, y+1) then rL, rT = bLeft + 80, bTop + 64 end
    end
    if m(map, x, y, x+1, y) and m(map, x, y, x, y-1) then
        rL, rT = bLeft + 80, bTop + 0
        if m(map, x, y, x+1, y-1) then rL, rT = bLeft + 16, bTop + 96 end
    end
    if (m(map,x,y,x+1,y) and m(map,x,y,x,y-1) and m(map,x,y,x,y+1) and m(map,x,y,x+1,y-1) and m(map,x,y,x+1,y+1))
        or (m(map,x,y,x-1,y) and m(map,x,y,x+1,y) and m(map,x,y,x,y-1) and m(map,x,y,x+1,y-1) and m(map,x,y,x-1,y-1)) then
        rL, rT = bLeft + 48, bTop + 64
    end
    blt(rL, rT, x*32 + 16, y*32)

    -- ###### bottom left ######
    rL, rT = bLeft + 0, bTop + 112
    if m(map, x, y, x-1, y) then
        rL, rT = bLeft + 64, bTop + 112
        if m(map, x, y, x+1, y) then rL, rT = bLeft + 32, bTop + 112 end
    end
    if m(map, x, y, x, y+1) then
        rL, rT = bLeft + 0, bTop + 48
        if m(map, x, y, x, y-1) then rL, rT = bLeft + 0, bTop + 80 end
    end
    if m(map, x, y, x-1, y) and m(map, x, y, x, y+1) then
        rL, rT = bLeft + 64, bTop + 16
        if m(map, x, y, x-1, y+1) then rL, rT = bLeft + 64, bTop + 48 end
    end
    if (m(map,x,y,x-1,y) and m(map,x,y,x,y-1) and m(map,x,y,x,y+1) and m(map,x,y,x-1,y-1) and m(map,x,y,x-1,y+1))
        or (m(map,x,y,x-1,y) and m(map,x,y,x+1,y) and m(map,x,y,x,y+1) and m(map,x,y,x+1,y+1) and m(map,x,y,x-1,y+1)) then
        rL, rT = bLeft + 64, bTop + 80
    end
    blt(rL, rT, x*32, y*32 + 16)

    -- ###### bottom right ######
    rL, rT = bLeft + 80, bTop + 112
    if m(map, x, y, x+1, y) then
        rL, rT = bLeft + 16, bTop + 112
        if m(map, x, y, x-1, y) then rL, rT = bLeft + 48, bTop + 112 end
    end
    if m(map, x, y, x, y+1) then
        rL, rT = bLeft + 80, bTop + 48
        if m(map, x, y, x, y-1) then rL, rT = bLeft + 80, bTop + 80 end
    end
    if m(map, x, y, x+1, y) and m(map, x, y, x, y+1) then
        rL, rT = bLeft + 80, bTop + 16
        if m(map, x, y, x+1, y+1) then rL, rT = bLeft + 16, bTop + 48 end
    end
    if (m(map,x,y,x+1,y) and m(map,x,y,x,y-1) and m(map,x,y,x,y+1) and m(map,x,y,x+1,y-1) and m(map,x,y,x+1,y+1))
        or (m(map,x,y,x-1,y) and m(map,x,y,x+1,y) and m(map,x,y,x,y+1) and m(map,x,y,x+1,y+1) and m(map,x,y,x-1,y+1)) then
        rL, rT = bLeft + 48, bTop + 80
    end
    blt(rL, rT, x*32 + 16, y*32 + 16)

    Tileset.clear()
end

local _quads = setmetatable({}, { __mode = "k" })
function Auto._quad(ts)
    if not _quads[ts] then
        _quads[ts] = love.graphics.newQuad(0, 0, 16, 16, ts.w, ts.h)
    end
    return _quads[ts]
end

return Auto
