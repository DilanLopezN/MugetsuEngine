-- Tilesets reaproveitados do client original. Aceita .png/.bmp/.jpg/etc. via Gfx.

local Gfx = require("src.gfx")

local Tileset = {
    TILE = 32,
    cache = {},   -- [num] = { rec, cols, rows }
    dir = "assets/tilesets/",
}

function Tileset.init() end -- compat (Gfx.init é chamado no main)

function Tileset.exists(num)
    return Gfx.exists(Tileset.dir .. num)
end

function Tileset.get(num)
    if Tileset.cache[num] then return Tileset.cache[num] end
    local rec = Gfx.load(Tileset.dir .. num)
    if not rec then return nil end
    local ts = {
        image = rec.image, w = rec.w, h = rec.h, key = rec.key, rec = rec,
        cols = math.floor(rec.w / Tileset.TILE),
        rows = math.floor(rec.h / Tileset.TILE),
    }
    Tileset.cache[num] = ts
    return ts
end

function Tileset.count()
    local n = 0
    while Tileset.exists(n + 1) do n = n + 1 end
    return n
end

function Tileset.useKey(ts) Gfx.useKey(ts.rec) end
function Tileset.clear() Gfx.clear() end

local quad = nil
function Tileset.drawTile(ts, tx, ty, px, py)
    if not quad then
        quad = love.graphics.newQuad(0, 0, Tileset.TILE, Tileset.TILE, ts.w, ts.h)
    end
    quad:setViewport(tx * Tileset.TILE, ty * Tileset.TILE, Tileset.TILE, Tileset.TILE, ts.w, ts.h)
    love.graphics.draw(ts.image, quad, px, py)
end

return Tileset
