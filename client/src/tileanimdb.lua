-- Catálogo local de presets de tiles animados para o editor de mapa.
-- O preset facilita pintar; ao aplicar no mapa, os frames são copiados para o tile.

local MAX_FRAMES = 64
local TILE = 32

local TileAnimDB = { defs = {}, path = "tile_anims.dat", _list = {}, _dirty = true }

local function cleanName(s)
    s = tostring(s or ""):gsub("[|\n\r]", " ")
    if s == "" then return "Animado" end
    return s
end

local function copyFrames(frames)
    local out = {}
    for _, fr in ipairs(frames or {}) do
        if #out >= MAX_FRAMES then break end
        local fw = math.floor(fr.fw or fr.w or 0)
        local fh = math.floor(fr.fh or fr.h or 0)
        out[#out + 1] = {
            tileset = math.floor(fr.tileset or 0),
            x = math.floor(fr.x or 0),
            y = math.floor(fr.y or 0),
            fw = fw > 0 and fw or TILE,
            fh = fh > 0 and fh or TILE,
        }
    end
    return out
end

function TileAnimDB.load()
    TileAnimDB.defs = {}
    TileAnimDB._list = {}
    TileAnimDB._dirty = true
    if not love.filesystem.getInfo(TileAnimDB.path) then return end
    local data = love.filesystem.read(TileAnimDB.path) or ""
    for line in data:gmatch("[^\r\n]+") do
        local num, name, ms, frames = line:match("^(%d+)|([^|]*)|(%d+)|(.*)$")
        num, ms = tonumber(num), tonumber(ms)
        if num and ms then
            local def = { num = num, name = cleanName(name), ms = ms, frames = {} }
            for part in tostring(frames or ""):gmatch("[^,]+") do
                if #def.frames >= MAX_FRAMES then break end
                local ts, x, y, fw, fh = part:match("^(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+)$")
                if ts then
                    def.frames[#def.frames + 1] = {
                        tileset = tonumber(ts),
                        x = tonumber(x),
                        y = tonumber(y),
                        fw = math.max(1, tonumber(fw) or TILE),
                        fh = math.max(1, tonumber(fh) or TILE),
                    }
                else
                    ts, x, y = part:match("^(%-?%d+):(%-?%d+):(%-?%d+)$")
                    if ts then
                        def.frames[#def.frames + 1] = {
                            tileset = tonumber(ts),
                            x = (tonumber(x) or 0) * TILE,
                            y = (tonumber(y) or 0) * TILE,
                            fw = TILE,
                            fh = TILE,
                        }
                    end
                end
            end
            if #def.frames > 0 then TileAnimDB.defs[num] = def end
        end
    end
end

function TileAnimDB.save()
    local nums = {}
    for n in pairs(TileAnimDB.defs) do nums[#nums + 1] = n end
    table.sort(nums)
    local lines = {}
    for _, n in ipairs(nums) do
        local d = TileAnimDB.defs[n]
        local parts = {}
        for _, fr in ipairs(d.frames or {}) do
            parts[#parts + 1] = ("%d:%d:%d:%d:%d"):format(fr.tileset or 0, fr.x or 0, fr.y or 0, fr.fw or TILE, fr.fh or TILE)
        end
        lines[#lines + 1] = ("%d|%s|%d|%s"):format(n, cleanName(d.name), d.ms or 180, table.concat(parts, ","))
    end
    love.filesystem.write(TileAnimDB.path, table.concat(lines, "\n"))
end

function TileAnimDB.nextNum()
    local n = 1
    while TileAnimDB.defs[n] do n = n + 1 end
    return n
end

function TileAnimDB.set(def)
    if not def then return end
    local num = math.max(1, math.floor(def.num or TileAnimDB.nextNum()))
    TileAnimDB.defs[num] = {
        num = num,
        name = cleanName(def.name),
        ms = math.max(30, math.floor(def.ms or 180)),
        frames = copyFrames(def.frames),
    }
    TileAnimDB._dirty = true
    TileAnimDB.save()
end

function TileAnimDB.delete(num)
    TileAnimDB.defs[num] = nil
    TileAnimDB._dirty = true
    TileAnimDB.save()
end

function TileAnimDB.list()
    if TileAnimDB._dirty then
        local out = {}
        for _, d in pairs(TileAnimDB.defs) do out[#out + 1] = d end
        table.sort(out, function(a, b) return a.num < b.num end)
        TileAnimDB._list = out
        TileAnimDB._dirty = false
    end
    return TileAnimDB._list
end

function TileAnimDB.copy(def)
    if not def then return nil end
    return { num = def.num, name = def.name, ms = def.ms, frames = copyFrames(def.frames) }
end

TileAnimDB.load()

return TileAnimDB
