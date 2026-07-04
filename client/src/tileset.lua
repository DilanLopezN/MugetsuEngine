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
function Tileset.drawTile(ts, tx, ty, px, py, scale)
    if not quad then
        quad = love.graphics.newQuad(0, 0, Tileset.TILE, Tileset.TILE, ts.w, ts.h)
    end
    quad:setViewport(tx * Tileset.TILE, ty * Tileset.TILE, Tileset.TILE, Tileset.TILE, ts.w, ts.h)
    love.graphics.draw(ts.image, quad, px, py, 0, scale or 1, scale or 1)
end

function Tileset.drawRegion(ts, sx, sy, sw, sh, px, py, dw, dh)
    sw, sh = math.max(1, sw or Tileset.TILE), math.max(1, sh or Tileset.TILE)
    if not quad then
        quad = love.graphics.newQuad(0, 0, sw, sh, ts.w, ts.h)
    end
    quad:setViewport(sx, sy, sw, sh, ts.w, ts.h)
    love.graphics.draw(ts.image, quad, px, py, 0, (dw or sw) / sw, (dh or sh) / sh)
end

local ANIM_PACK = 100000000

function Tileset.encodeAnim(frames, frameMs, stepX, stepY)
    frames = math.max(1, math.min(99, math.floor(frames or 1)))
    frameMs = math.max(1, math.floor(frameMs or 180))
    stepX = math.max(-16, math.min(16, math.floor(stepX or 1)))
    stepY = math.max(-16, math.min(16, math.floor(stepY or 0)))
    local packed = ANIM_PACK + frames * 1000000 + (stepX + 128) * 1000 + (stepY + 128)
    return -packed, -frameMs
end

function Tileset.decodeAnim(frameW, frameH)
    local raw = math.floor(-(frameW or -1))
    local frames, stepX, stepY = raw, 1, 0
    if raw >= ANIM_PACK then
        local payload = raw - ANIM_PACK
        frames = math.floor(payload / 1000000)
        local rem = payload - frames * 1000000
        stepX = math.floor(rem / 1000) - 128
        stepY = (rem % 1000) - 128
    end
    return math.max(1, math.min(99, frames)), math.max(1, -(frameH or -180)), stepX, stepY
end

function Tileset.drawAnimatedTile(ts, tx, ty, frames, frameMs, t, px, py, stepX, stepY, scale)
    frames = math.max(1, frames or 1)
    frameMs = math.max(1, frameMs or 180)
    stepX = stepX == nil and 1 or stepX
    stepY = stepY == nil and 0 or stepY
    local frame = math.floor(((t or 0) * 1000) / frameMs) % frames
    local fx = math.max(0, math.min(ts.cols - 1, tx + frame * stepX))
    local fy = math.max(0, math.min(ts.rows - 1, ty + frame * stepY))
    Tileset.drawTile(ts, fx, fy, px, py, scale)
end

return Tileset
