-- Modelo de mapa no cliente (espelha world.go: Map / Tile / TileData).
-- LAYERS na ordem do modEnumerations.bas:
--   1 Ground, 2 Autotile, 3 Mask, 4 Mask2, 5 Fringe, 6 Fringe2

local MapData = {}
MapData.__index = MapData

MapData.LAYER_COUNT = 6
MapData.LAYER_NAMES = { "Ground", "Autotile", "Mask", "Mask2", "Fringe", "Fringe2" }
MapData.MAX_MAP_NPCS = 30
MapData.MAX_TILE_ANIM_FRAMES = 64
MapData.MIN_TILE_SCALE = 10
MapData.MAX_TILE_SCALE = 500

-- Tipos de atributo de tile (modConstants.bas)
MapData.ATTR = {
    WALKABLE = 0, BLOCKED = 1, WARP = 2, ITEM = 3, NPCAVOID = 4,
    KEY = 5, KEYOPEN = 6, RESOURCE = 7, DOOR = 8, NPCSPAWN = 9,
    SHOP = 10, BANK = 11, HEAL = 12, TRAP = 13, SLIDE = 14,
    ONCLICK = 15, SCRIPT = 16,
}
MapData.ATTR_NAMES = {
    [0]="Walkable",[1]="Blocked",[2]="Warp",[3]="Item",[4]="NpcAvoid",
    [5]="Key",[6]="KeyOpen",[7]="Resource",[8]="Door",[9]="NpcSpawn",
    [10]="Shop",[11]="Bank",[12]="Heal",[13]="Trap",[14]="Slide",
    [15]="OnClick",[16]="Script",
}

local function newTile()
    local t = { layer = {}, type = 0, data1 = 0, data2 = 0, data3 = 0, dirBlock = 0, animation = 0 }
    for l = 1, MapData.LAYER_COUNT do
        t.layer[l] = { x = 0, y = 0, tileset = 0, fw = 0, fh = 0, animMs = 0, animFrames = {}, scale = 100 }
    end
    return t
end

local function clampScale(scale)
    scale = tonumber(scale) or 100
    if scale <= 0 then return 100 end
    return math.max(MapData.MIN_TILE_SCALE, math.min(MapData.MAX_TILE_SCALE, math.floor(scale)))
end

function MapData.blank(maxX, maxY)
    local m = setmetatable({}, MapData)
    m.name = "Untitled"
    m.music = ""
    m.background = "" -- PNG de fundo (assets/backgrounds), atrás dos tiles
    m.weather = 0
    m.revision = 0
    m.moral = 0
    m.up, m.down, m.left, m.right = 0, 0, 0, 0
    m.bootMap, m.bootX, m.bootY = 0, 0, 0
    m.maxX = maxX or 19
    m.maxY = maxY or 14
    m.npc = {}
    for i = 1, MapData.MAX_MAP_NPCS do m.npc[i] = 0 end
    m.tiles = {}
    for x = 0, m.maxX do
        m.tiles[x] = {}
        for y = 0, m.maxY do
            m.tiles[x][y] = newTile()
        end
    end
    return m
end

-- Redimensiona o mapa preservando os tiles existentes.
function MapData:resize(maxX, maxY)
    maxX = math.max(0, math.min(255, maxX))
    maxY = math.max(0, math.min(255, maxY))
    local old = self.tiles
    local nt = {}
    for x = 0, maxX do
        nt[x] = {}
        for y = 0, maxY do
            if old[x] and old[x][y] then
                nt[x][y] = old[x][y]
            else
                nt[x][y] = newTile()
            end
        end
    end
    self.tiles = nt
    self.maxX = maxX
    self.maxY = maxY
end

-- Lê um mapa de um Buffer (após o id já ter sido lido). Retorna num, map.
function MapData.read(b)
    local num = b:readInt32()
    local m = setmetatable({}, MapData)
    m.name = b:readString()
    m.music = b:readString()
    m.weather = b:readInt32()
    m.revision = b:readInt32()
    m.moral = b:readByte()
    m.up = b:readInt32()
    m.down = b:readInt32()
    m.left = b:readInt32()
    m.right = b:readInt32()
    m.bootMap = b:readInt32()
    m.bootX = b:readByte()
    m.bootY = b:readByte()
    m.maxX = b:readByte()
    m.maxY = b:readByte()
    m.tiles = {}
    for x = 0, m.maxX do
        m.tiles[x] = {}
        for y = 0, m.maxY do
            local t = newTile()
            for l = 1, MapData.LAYER_COUNT do
                t.layer[l].x = b:readInt32()
                t.layer[l].y = b:readInt32()
                t.layer[l].tileset = b:readInt32()
                t.layer[l].fw = b:readInt32()
                t.layer[l].fh = b:readInt32()
                t.layer[l].animMs = b:readInt32()
                t.layer[l].animFrames = {}
                local n = b:readInt32()
                for i = 1, n do
                    local fr = {
                        tileset = b:readInt32(),
                        x = b:readInt32(),
                        y = b:readInt32(),
                        fw = b:readInt32(),
                        fh = b:readInt32(),
                    }
                    if i <= MapData.MAX_TILE_ANIM_FRAMES then
                        t.layer[l].animFrames[i] = fr
                    end
                end
                t.layer[l].scale = clampScale(b:readInt32())
            end
            t.type = b:readByte()
            t.data1 = b:readInt32()
            t.data2 = b:readInt32()
            t.data3 = b:readInt32()
            t.dirBlock = b:readByte()
            t.animation = b:readInt32()
            m.tiles[x][y] = t
        end
    end
    m.npc = {}
    for i = 1, MapData.MAX_MAP_NPCS do
        m.npc[i] = b:readInt32()
    end
    m.background = b:readString()
    return num, m
end

-- Escreve o mapa em um Buffer (após o id já ter sido escrito).
function MapData.write(b, num, m)
    b:writeInt32(num)
    b:writeString(m.name)
    b:writeString(m.music)
    b:writeInt32(m.weather)
    b:writeInt32(m.revision)
    b:writeByte(m.moral)
    b:writeInt32(m.up)
    b:writeInt32(m.down)
    b:writeInt32(m.left)
    b:writeInt32(m.right)
    b:writeInt32(m.bootMap)
    b:writeByte(m.bootX)
    b:writeByte(m.bootY)
    b:writeByte(m.maxX)
    b:writeByte(m.maxY)
    for x = 0, m.maxX do
        for y = 0, m.maxY do
            local t = m.tiles[x][y]
            for l = 1, MapData.LAYER_COUNT do
                b:writeInt32(t.layer[l].x)
                b:writeInt32(t.layer[l].y)
                b:writeInt32(t.layer[l].tileset)
                b:writeInt32(t.layer[l].fw or 0)
                b:writeInt32(t.layer[l].fh or 0)
                b:writeInt32(t.layer[l].animMs or 0)
                local frames = t.layer[l].animFrames or {}
                local n = math.min(#frames, MapData.MAX_TILE_ANIM_FRAMES)
                b:writeInt32(n)
                for i = 1, n do
                    local fr = frames[i] or {}
                    b:writeInt32(fr.tileset or 0)
                    b:writeInt32(fr.x or 0)
                    b:writeInt32(fr.y or 0)
                    b:writeInt32(fr.fw or 0)
                    b:writeInt32(fr.fh or 0)
                end
                b:writeInt32(clampScale(t.layer[l].scale))
            end
            b:writeByte(t.type)
            b:writeInt32(t.data1)
            b:writeInt32(t.data2)
            b:writeInt32(t.data3)
            b:writeByte(t.dirBlock)
            b:writeInt32(t.animation)
        end
    end
    for i = 1, MapData.MAX_MAP_NPCS do
        b:writeInt32(m.npc[i] or 0)
    end
    b:writeString(m.background or "")
end

return MapData
