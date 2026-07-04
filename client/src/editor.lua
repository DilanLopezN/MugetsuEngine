-- Editor de mapa (frmEditor_Map). Painel à ESQUERDA com os tilesets e controles
-- (camadas, atributos, propriedades, salvar). O mapa preenche o resto da tela.

local Tileset = require("src.tileset")
local MapData = require("src.mapdata")
local W = require("src.widgets")
local Picker = require("src.picker")
local NpcDB = require("src.npcdb")
local ItemDB = require("src.itemdb")
local ShopDB = require("src.shopdb")
local ResourceDB = require("src.resourcedb")
local TileAnimDB = require("src.tileanimdb")

local TILE = 32
local AUTO_LAYER = 2
local PANEL_W = 360
local MAX_TILE_ANIM_FRAMES = 64
-- área do tileset dentro do painel
local TS_X, TS_Y = 12, 84

local function tsW() return PANEL_W - TS_X * 2 end
local function tsH()
    local _, h = love.graphics.getDimensions()
    return math.max(252, math.min(420, h - 388))
end

-- atributos expostos como botões (modConstants)
local ATTR_LIST = {
    { MapData.ATTR.WALKABLE, "Andável" }, { MapData.ATTR.BLOCKED, "Bloqueio" },
    { MapData.ATTR.WARP, "Warp" }, { MapData.ATTR.ITEM, "Item" },
    { MapData.ATTR.NPCAVOID, "NpcAvoid" }, { MapData.ATTR.NPCSPAWN, "NpcSpawn" },
    { MapData.ATTR.RESOURCE, "Recurso" }, { MapData.ATTR.SHOP, "Loja" },
    { MapData.ATTR.BANK, "Banco" }, { MapData.ATTR.HEAL, "Cura" },
    { MapData.ATTR.TRAP, "Armadilha" }, { MapData.ATTR.SLIDE, "Deslize" },
    { MapData.ATTR.KEY, "Chave" }, { MapData.ATTR.KEYOPEN, "Abre" },
    { MapData.ATTR.DOOR, "Porta" }, { MapData.ATTR.ONCLICK, "OnClick" },
    { MapData.ATTR.SCRIPT, "Script" },
}

-- campos de dados por atributo (posição = Data1, Data2, Data3) — fiel ao modGameEditors
local A = MapData.ATTR
local ATTR_FIELDS = {
    [A.WARP]     = { "Mapa", "X", "Y" },
    [A.DOOR]     = { "Mapa", "X", "Y" },
    [A.ITEM]     = { "Item", "Qtd" },
    [A.KEY]      = { "Item chave", "Tira 0/1" },
    [A.KEYOPEN]  = { "Abre X", "Abre Y" },
    [A.RESOURCE] = { "Recurso" },
    [A.NPCSPAWN] = { "NPC", "Dir 0-3" },
    [A.SHOP]     = { "Loja" },
    [A.HEAL]     = { "Tipo 1HP/2MP", "Qtd" },
    [A.TRAP]     = { "Dano" },
    [A.SLIDE]    = { "Dir 0-3" },
    [A.ONCLICK]  = { "Script" },
    [A.SCRIPT]   = { "Script" },
}

-- seletor por nome por campo de atributo (igual aos outros editores):
-- [atributo] = { [índiceDoCampo] = "npc"|"item"|"shop"|"resource" }
local ATTR_PICKERS = {
    [A.NPCSPAWN] = { [1] = "npc" },
    [A.ITEM]     = { [1] = "item" },
    [A.KEY]      = { [1] = "item" },
    [A.SHOP]     = { [1] = "shop" },
    [A.RESOURCE] = { [1] = "resource" },
}
local PICKER_OPEN = {
    npc = function(cb) Picker.openNpcs(cb) end,
    item = function(cb) Picker.openItems(cb) end,
    shop = function(cb) Picker.openShops(cb) end,
    resource = function(cb) Picker.openResources(cb) end,
}
local PICKER_NAME = {
    npc = function(n) return NpcDB.name(n) end,
    item = function(n) return ItemDB.name(n) end,
    shop = function(n) return ShopDB.name(n) end,
    resource = function(n) return ResourceDB.name(n) end,
}

local Editor = {}
Editor.__index = Editor

function Editor.new(api)
    local self = setmetatable({}, Editor)
    self.api = api          -- { saveMap, warp, openProps }
    self.map = nil
    self.camera = nil
    self.mapNum = 1
    self.layer = 1
    self.tilesetNum = 1
    self.maxTileset = math.max(1, Tileset.count())
    self.mode = "paint"     -- "paint" | "animpaint" | "tileedit" | "attr" | "block" | "mapanim"
    self.attr = MapData.ATTR.BLOCKED
    self.sel = { x = 0, y = 0, w = TILE, h = TILE }
    self.frameMode = "grid"  -- "grid" = 32x32, "free" = retângulo em pixels
    self.animPick = 1
    self.animScroll = 0
    self.tileAnimEdit = { num = TileAnimDB.nextNum(), name = "Animado", ms = 180, frames = {} }
    self.tileAnimFrame = 1
    self.tileScale = 100
    self.mapAnim = 1
    self.palScroll = 0       -- deslocamento vertical do tileset
    self.palScrollX = 0      -- deslocamento horizontal do tileset
    self.palPanning = false  -- arrastando dentro do tileset (botão do meio)
    self.painting, self.erasing, self.palSelecting = false, false, false
    self.attrDataByType = {} -- [type] = {d1,d2,d3} lembrado entre pinturas
    self.attrFields = {}
    self.showGrid, self.showAttrs = true, true
    self.px = 0              -- deslocamento X do painel (arrastável pela barra de título)
    self.panelDrag = false
    self.status = ""
    self:buildUI()
    return self
end

----------------------------------------------------------------------
-- construção dos botões do painel
----------------------------------------------------------------------
function Editor:buildUI()
    local ui = W.newManager()
    self.ui = ui
    local x = 12
    local w, h = love.graphics.getDimensions()

    -- seletor de tileset
    ui:button(x, 52, 26, 24, "<", function() self:changeTileset(-1) end)
    ui:button(x + 230, 52, 26, 24, ">", function() self:changeTileset(1) end)

    -- abas do editor
    local my = TS_Y + tsH() + 8 -- abaixo do tileset
    self.bPaint = ui:button(x, my, 48, 26, "Tiles", function() self.mode = "paint"; self:buildUI() end)
    self.bAnimPaint = ui:button(x + 52, my, 62, 26, "Anim.", function() self.mode = "animpaint"; self:buildUI() end)
    self.bTileEdit = ui:button(x + 118, my, 64, 26, "Ed.Tile", function() self.mode = "tileedit"; self:buildUI() end)
    self.bAttr = ui:button(x + 186, my, 52, 26, "Atribs", function() self.mode = "attr"; self:buildUI() end)
    self.bBlock = ui:button(x + 242, my, 48, 26, "Bloq", function() self.mode = "block"; self:buildUI() end)
    self.bAnim = ui:button(x + 294, my, 38, 26, "FX", function() self.mode = "mapanim"; self:buildUI() end)
    self.bPaint.active = (self.mode == "paint")
    self.bAnimPaint.active = (self.mode == "animpaint")
    self.bTileEdit.active = (self.mode == "tileedit")
    self.bAttr.active = (self.mode == "attr")
    self.bBlock.active = (self.mode == "block")
    self.bAnim.active = (self.mode == "mapanim")

    local gy = my + 34
    self.ctxButtons = {}
    if self.mode == "paint" then
        for i = 1, MapData.LAYER_COUNT do
            local col = (i - 1) % 2
            local row = math.floor((i - 1) / 2)
            local b = ui:button(x + col * 132, gy + row * 30, 124, 26, MapData.LAYER_NAMES[i],
                (function(idx) return function() self:setLayer(idx) end end)(i))
            b.active = (self.layer == i)
            self.ctxButtons[i] = b
        end
        gy = gy + 3 * 30 + 6
        self.bFrameGrid = ui:button(x, gy, 124, 24, "Frame 32x32", function() self:setFrameMode("grid") end)
        self.bFrameFree = ui:button(x + 132, gy, 124, 24, "Frame livre", function() self:setFrameMode("free") end)
        self.bFrameGrid.active = (self.frameMode == "grid")
        self.bFrameFree.active = (self.frameMode == "free")
        gy = gy + 30
        self.fTileScale = ui:field(x, gy, 84, 24, "Escala %", self:tileScaleLabel())
        ui:label(x + 96, gy + 6, "100 normal, 150 maior")
        gy = gy + 30
    elseif self.mode == "animpaint" then
        self:buildAnimPaintUI(ui, x, gy)
    elseif self.mode == "tileedit" then
        self:buildTileEditUI(ui, x, gy)
    elseif self.mode == "attr" then
        -- atributos em 3 colunas (cabe sem empurrar os campos de dados p/ fora)
        for i, a in ipairs(ATTR_LIST) do
            local col = (i - 1) % 3
            local row = math.floor((i - 1) / 3)
            local b = ui:button(x + col * 88, gy + row * 26, 84, 23, a[2],
                (function(v) return function() self.attr = v; self:buildUI() end end)(a[1]))
            b.active = (self.attr == a[1])
            self.ctxButtons[i] = b
        end
        -- campos de dados (Data1/2/3) em posição FIXA no rodapé, sempre visíveis
        self.attrFields = {}
        self.attrDy = nil
        local spec = ATTR_FIELDS[self.attr]
        if spec then
            local data = self.attrDataByType[self.attr] or {}
            local dy = h - 168
            self.attrDy = dy
            ui:label(x, dy, "Dados do atributo (ao pintar):")
            local picks = ATTR_PICKERS[self.attr]
            for i, lbl in ipairs(spec) do
                local fx = x + (i - 1) * 88
                local kind = picks and picks[i]
                local fw = kind and 58 or 84
                self.attrFields[i] = ui:field(fx, dy + 18, fw, 22, lbl, data[i] or 0, true)
                if kind then -- botão "..." abre o seletor por nome
                    ui:button(fx + 60, dy + 18, 24, 22, "...", (function(field)
                        return function() PICKER_OPEN[kind](function(n) field.value = tostring(n) end) end
                    end)(self.attrFields[i]))
                end
            end
        end
    elseif self.mode == "mapanim" then
        ui:label(x, gy, "Animação do catálogo no mapa")
        self.fMapAnim = ui:field(x, gy + 20, 84, 24, "Anim", self.mapAnim, true)
        ui:button(x + 90, gy + 20, 26, 24, "-", function()
            self.mapAnim = math.max(0, W.num(self.fMapAnim, self.mapAnim) - 1)
            self.fMapAnim.value = tostring(self.mapAnim)
        end)
        ui:button(x + 120, gy + 20, 26, 24, "+", function()
            self.mapAnim = W.num(self.fMapAnim, self.mapAnim) + 1
            self.fMapAnim.value = tostring(self.mapAnim)
        end)
        ui:label(x, gy + 50, "LMB pinta, RMB limpa.")
    else -- block
        ui:label(x, gy, "Clique nas bordas do tile")
        ui:label(x, gy + 16, "para bloquear direções.")
        ui:label(x, gy + 32, "RMB limpa o tile.")
    end

    -- ações
    local ay = h - 100
    ui:button(x, ay, 124, 26, "Propriedades", function() self.api.openProps(self.map) end)
    ui:button(x + 132, ay, 124, 26, "Preencher", function() self:fillLayer() end)
    ui:button(x, ay + 30, 124, 26, "Limpar camada", function() self:clearLayer() end)
    ui:button(x + 132, ay + 30, 124, 26, "SALVAR (F2)", function() self:save() end)
end

----------------------------------------------------------------------
function Editor:changeTileset(d)
    self.tilesetNum = math.max(1, math.min(self.maxTileset, self.tilesetNum + d))
    self.palScroll, self.palScrollX = 0, 0
    self:clampSelection()
end

function Editor:setFrameMode(mode)
    self.frameMode = mode
    if mode == "grid" then self:snapSelectionToGrid() else self:clampSelection() end
    self:buildUI()
end

function Editor:setLayer(idx)
    self.layer = idx
    self:clampSelection()
end

function Editor:usesGridFrame()
    return self.frameMode == "grid" or (self.mode ~= "tileedit" and self.layer == AUTO_LAYER)
end

function Editor:syncPaintOptions()
    if self.fTileScale then
        self.tileScale = self:readTileScale(self.fTileScale)
        self.fTileScale.value = self:tileScaleLabel()
    end
    if self.fMapAnim then
        self.mapAnim = math.max(0, W.num(self.fMapAnim, self.mapAnim))
        self.fMapAnim.value = tostring(self.mapAnim)
    end
end

function Editor:tileScaleFactor()
    return math.max(10, math.min(500, self.tileScale or 100)) / 100
end

function Editor:tileScaleLabel()
    return ("%d%%"):format(math.floor(self.tileScale or 100))
end

function Editor:readTileScale(field)
    local s = tostring(field and field.value or "")
    local n = tonumber(s:match("%-?%d+")) or self.tileScale or 100
    return math.max(10, math.min(500, math.floor(n)))
end

function Editor:selectedAnimDef()
    return TileAnimDB.defs[self.animPick]
end

function Editor:buildAnimPaintUI(ui, x, gy)
    ui:label(x, gy, "Tiles animados salvos")
    gy = gy + 20
    local defs = TileAnimDB.list()
    if #defs == 0 then
        ui:label(x, gy, "Nenhum preset. Use Ed.Tile.")
    else
        ui:label(x, gy, "Clique no preview acima para escolher.")
    end
    gy = gy + 28
    for i = 1, MapData.LAYER_COUNT do
        local col = (i - 1) % 2
        local row = math.floor((i - 1) / 2)
        local b = ui:button(x + col * 132, gy + row * 30, 124, 26, MapData.LAYER_NAMES[i],
            (function(idx) return function() self:setLayer(idx) end end)(i))
        b.active = (self.layer == i)
        self.ctxButtons[i] = b
    end
    gy = gy + 96
    self.fTileScale = ui:field(x, gy, 84, 24, "Escala %", self:tileScaleLabel())
    ui:label(x + 96, gy + 6, "aplica ao pintar")
    gy = gy + 30
    ui:button(x, gy, 112, 24, "Editar atual", function()
        local d = self:selectedAnimDef()
        if d then
            self.tileAnimEdit = TileAnimDB.copy(d)
            self.tileAnimFrame = 1
            self:syncSelectionFromTileAnimFrame()
            self.mode = "tileedit"
            self:buildUI()
        end
    end)
end

function Editor:buildTileEditUI(ui, x, gy)
    local d = self.tileAnimEdit
    ui:label(x, gy, "Editor de tiles animados")
    gy = gy + 20
    self.fTileAnimNum = ui:field(x, gy, 54, 22, "ID", d.num, true)
    self.fTileAnimMs = ui:field(x + 64, gy, 62, 22, "ms", d.ms or 180, true)
    ui:button(x + 136, gy, 70, 22, "Novo", function() self:newTileAnim() end)
    ui:button(x + 214, gy, 82, 22, "Salvar", function() self:saveTileAnim() end)
    gy = gy + 30
    self.fTileAnimName = ui:field(x, gy, 206, 22, "Nome", d.name or "")
    ui:button(x + 214, gy, 82, 22, "Usar", function()
        if self:saveTileAnim() then
            self.animPick = self.tileAnimEdit.num
            self.mode = "animpaint"
            self:buildUI()
        end
    end)
    gy = gy + 34
    self.bFrameGrid = ui:button(x, gy, 104, 24, "Grade 32", function() self:setFrameMode("grid") end)
    self.bFrameFree = ui:button(x + 112, gy, 104, 24, "Livre", function() self:setFrameMode("free") end)
    self.bFrameGrid.active = (self.frameMode == "grid")
    self.bFrameFree.active = (self.frameMode == "free")
    gy = gy + 32
    ui:button(x, gy, 72, 24, "< Frame", function() self:stepTileAnimFrame(-1) end)
    ui:button(x + 80, gy, 72, 24, "Frame >", function() self:stepTileAnimFrame(1) end)
    ui:button(x + 160, gy, 72, 24, "+ Frame", function() self:addTileAnimFrame() end)
    ui:button(x + 240, gy, 72, 24, "Remover", function() self:removeTileAnimFrame() end)
    gy = gy + 32
    ui:button(x, gy, 136, 24, "Aplicar seleção", function() self:applySelectionToTileAnimFrame() end)
    ui:button(x + 148, gy, 82, 24, "Excluir", function() self:deleteTileAnim() end)
end

function Editor:syncTileAnimEdit()
    local d = self.tileAnimEdit
    if self.fTileAnimNum then d.num = math.max(1, math.floor(W.num(self.fTileAnimNum, d.num or 1))) end
    if self.fTileAnimName then d.name = self.fTileAnimName.value or d.name or "Animado" end
    if self.fTileAnimMs then d.ms = math.max(30, W.num(self.fTileAnimMs, d.ms or 180)) end
    d.frames = d.frames or {}
end

function Editor:newTileAnim()
    self.tileAnimEdit = { num = TileAnimDB.nextNum(), name = "Animado", ms = 180, frames = {} }
    self.tileAnimFrame = 1
    self.sel.x, self.sel.y, self.sel.w, self.sel.h = 0, 0, TILE, TILE
    self.status = "Novo tile animado."
    self:buildUI()
end

function Editor:saveTileAnim()
    self:syncTileAnimEdit()
    if #(self.tileAnimEdit.frames or {}) == 0 then
        self.status = "Adicione pelo menos 1 frame clicando no tileset."
        return false
    end
    self.tileAnimEdit.num = math.max(1, math.floor(self.tileAnimEdit.num or TileAnimDB.nextNum()))
    TileAnimDB.set(self.tileAnimEdit)
    self.tileAnimEdit = TileAnimDB.copy(TileAnimDB.defs[self.tileAnimEdit.num])
    self.animPick = self.tileAnimEdit.num
    self.tileAnimFrame = math.max(1, math.min(self.tileAnimFrame, #(self.tileAnimEdit.frames or {})))
    self.status = ("Tile animado %d salvo."):format(self.tileAnimEdit.num)
    return true
end

function Editor:deleteTileAnim()
    self:syncTileAnimEdit()
    TileAnimDB.delete(self.tileAnimEdit.num)
    self:newTileAnim()
    self.status = "Tile animado excluído."
end

function Editor:addTileAnimFrame()
    self:syncTileAnimEdit()
    local frames = self.tileAnimEdit.frames
    if #frames >= MAX_TILE_ANIM_FRAMES then
        self.status = ("Limite de %d frames por tile animado."):format(MAX_TILE_ANIM_FRAMES)
        return
    end
    frames[#frames + 1] = self:frameFromSelection()
    self.tileAnimFrame = #frames
    self.status = "Novo frame criado com a seleção atual."
end

function Editor:removeTileAnimFrame()
    self:syncTileAnimEdit()
    local frames = self.tileAnimEdit.frames
    if #frames > 0 then table.remove(frames, self.tileAnimFrame) end
    self.tileAnimFrame = math.max(1, math.min(self.tileAnimFrame, math.max(1, #frames)))
end

function Editor:stepTileAnimFrame(delta)
    self:syncTileAnimEdit()
    local n = math.max(1, #(self.tileAnimEdit.frames or {}))
    self.tileAnimFrame = math.max(1, math.min(n, self.tileAnimFrame + delta))
    self:syncSelectionFromTileAnimFrame()
end

function Editor:frameFromSelection()
    self:clampSelection()
    return {
        tileset = self.tilesetNum,
        x = math.floor(self.sel.x + 0.5),
        y = math.floor(self.sel.y + 0.5),
        fw = math.max(1, math.floor(self.sel.w + 0.5)),
        fh = math.max(1, math.floor(self.sel.h + 0.5)),
    }
end

function Editor:applySelectionToTileAnimFrame()
    self:syncTileAnimEdit()
    local frames = self.tileAnimEdit.frames
    if #frames == 0 then
        self.tileAnimFrame = 1
    else
        self.tileAnimFrame = math.max(1, math.min(self.tileAnimFrame, #frames))
    end
    frames[self.tileAnimFrame] = self:frameFromSelection()
    local fr = frames[self.tileAnimFrame]
    self.status = ("Frame %d = tileset %d  %dx%d"):format(self.tileAnimFrame, fr.tileset, fr.fw, fr.fh)
end

function Editor:syncSelectionFromTileAnimFrame()
    local frames = self.tileAnimEdit and self.tileAnimEdit.frames or nil
    local fr = frames and frames[self.tileAnimFrame]
    if not fr then return end
    if fr.tileset and fr.tileset > 0 then
        self.tilesetNum = math.max(1, math.min(fr.tileset, self.maxTileset))
    end
    self.sel.x = math.floor(fr.x or 0)
    self.sel.y = math.floor(fr.y or 0)
    self.sel.w = math.max(1, math.floor(fr.fw or TILE))
    self.sel.h = math.max(1, math.floor(fr.fh or TILE))
    if self.sel.x % TILE ~= 0 or self.sel.y % TILE ~= 0 or self.sel.w % TILE ~= 0 or self.sel.h % TILE ~= 0 then
        self.frameMode = "free"
    end
    self:clampPalScroll()
    self:clampSelection()
end

function Editor:writeLayerFromAnim(lay, def)
    if not def or not def.frames or #def.frames == 0 then return end
    local first = def.frames[1]
    lay.tileset = first.tileset or 0
    lay.x = first.x or 0
    lay.y = first.y or 0
    lay.fw = first.fw or 0
    lay.fh = first.fh or 0
    lay.scale = self.tileScale or 100
    lay.animMs = def.ms or 180
    lay.animFrames = {}
    for i, fr in ipairs(def.frames) do
        if i > MAX_TILE_ANIM_FRAMES then break end
        lay.animFrames[i] = { tileset = fr.tileset or 0, x = fr.x or 0, y = fr.y or 0, fw = fr.fw or 0, fh = fr.fh or 0 }
    end
end

function Editor:pickAnimFromPalette(mx, my)
    local lmx = mx - self.px
    local col = math.floor((lmx - TS_X) / 44)
    local row = math.floor((my - TS_Y + (self.animScroll or 0)) / 54)
    local cols = math.max(1, math.floor(tsW() / 44))
    if col < 0 or col >= cols or row < 0 then return end
    local idx = row * cols + col + 1
    local d = TileAnimDB.list()[idx]
    if d then
        self.animPick = d.num
        self.status = ("Tile animado selecionado: %d - %s"):format(d.num, d.name or "")
    end
end

function Editor:drawAnimPreview(def, x, y, size)
    if not def or not def.frames or #def.frames == 0 then return end
    local frameMs = math.max(1, def.ms or 180)
    local idx = (math.floor((love.timer.getTime() * 1000) / frameMs) % #def.frames) + 1
    local fr = def.frames[idx] or def.frames[1]
    local ts = Tileset.get(fr.tileset or 0)
    if not ts then return end
    Tileset.useKey(ts)
    love.graphics.push()
    love.graphics.translate(x, y)
    local fw = (fr.fw and fr.fw > 0) and fr.fw or TILE
    local fh = (fr.fh and fr.fh > 0) and fr.fh or TILE
    local sc = (size or TILE) / math.max(fw, fh)
    love.graphics.scale(sc, sc)
    if fr.fw and fr.fw > 0 and fr.fh and fr.fh > 0 then
        Tileset.drawRegion(ts, fr.x or 0, fr.y or 0, fw, fh, 0, 0, fw, fh)
    else
        Tileset.drawTile(ts, fr.x or 0, fr.y or 0, 0, 0)
    end
    love.graphics.pop()
    Tileset.clear()
end

function Editor:drawAnimPalette()
    local defs = TileAnimDB.list()
    local cols = math.max(1, math.floor(tsW() / 44))
    local mx, my = love.mouse.getPosition()
    for i, d in ipairs(defs) do
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        local x = TS_X + col * 44
        local y = TS_Y + row * 54 - (self.animScroll or 0)
        if y > TS_Y - 54 and y < TS_Y + tsH() then
            local hov = mx - self.px >= x and mx - self.px < x + 40 and my >= y and my < y + 50
            love.graphics.setColor(d.num == self.animPick and 0.22 or (hov and 0.16 or 0.08), 0.16, d.num == self.animPick and 0.32 or 0.20)
            love.graphics.rectangle("fill", x, y, 40, 50, 4, 4)
            love.graphics.setColor(d.num == self.animPick and 0.9 or 0.35, 0.75, 1)
            love.graphics.rectangle("line", x, y, 40, 50, 4, 4)
            love.graphics.setColor(1, 1, 1)
            self:drawAnimPreview(d, x + 4, y + 4, 32)
            love.graphics.setColor(0.85, 0.86, 0.95)
            love.graphics.print(tostring(d.num), x + 4, y + 35)
        end
    end
end

-- limita o scroll do tileset às bordas da imagem (após trocar de tileset/scroll)
function Editor:clampPalScroll()
    local ts = Tileset.get(self.tilesetNum)
    if not ts then self.palScroll, self.palScrollX = 0, 0; return end
    local vw, vh = tsW(), tsH()
    self.palScroll  = math.max(0, math.min(self.palScroll,  math.max(0, ts.h - vh)))
    self.palScrollX = math.max(0, math.min(self.palScrollX, math.max(0, ts.w - vw)))
end

function Editor:clampSelection()
    local ts = Tileset.get(self.tilesetNum)
    if not ts then self.sel.x, self.sel.y, self.sel.w, self.sel.h = 0, 0, TILE, TILE; return end
    if self:usesGridFrame() then
        local maxW = math.max(TILE, math.floor(ts.w / TILE) * TILE)
        local maxH = math.max(TILE, math.floor(ts.h / TILE) * TILE)
        self.sel.w = math.max(TILE, math.min(math.ceil(self.sel.w / TILE) * TILE, maxW))
        self.sel.h = math.max(TILE, math.min(math.ceil(self.sel.h / TILE) * TILE, maxH))
        self.sel.x = math.max(0, math.min(math.floor(self.sel.x / TILE) * TILE, maxW - self.sel.w))
        self.sel.y = math.max(0, math.min(math.floor(self.sel.y / TILE) * TILE, maxH - self.sel.h))
        return
    end
    self.sel.w = math.max(1, math.min(math.floor(self.sel.w + 0.5), ts.w))
    self.sel.h = math.max(1, math.min(math.floor(self.sel.h + 0.5), ts.h))
    self.sel.x = math.max(0, math.min(math.floor(self.sel.x + 0.5), ts.w - self.sel.w))
    self.sel.y = math.max(0, math.min(math.floor(self.sel.y + 0.5), ts.h - self.sel.h))
end

function Editor:snapSelectionToGrid()
    self:clampSelection()
end

function Editor:selectionCells()
    return math.max(1, math.ceil(self.sel.w / TILE)), math.max(1, math.ceil(self.sel.h / TILE))
end

function Editor:writeLayerFromSelection(lay, dx, dy)
    lay.tileset = self.tilesetNum
    lay.scale = self.tileScale or 100
    lay.animMs = 0
    lay.animFrames = {}
    if self:usesGridFrame() then
        lay.x = math.floor((self.sel.x + dx * TILE) / TILE)
        lay.y = math.floor((self.sel.y + dy * TILE) / TILE)
        lay.fw = 0
        lay.fh = 0
        return
    end
    local sx = self.sel.x + dx * TILE
    local sy = self.sel.y + dy * TILE
    lay.x = sx
    lay.y = sy
    lay.fw = math.max(1, math.min(TILE, self.sel.x + self.sel.w - sx))
    lay.fh = math.max(1, math.min(TILE, self.sel.y + self.sel.h - sy))
end

function Editor:save()
    self.api.saveMap(self.mapNum, self.map); self.status = "Salvando..."
end

function Editor:fillLayer()
    if self.mode ~= "paint" then return end
    self:syncPaintOptions()
    for x = 0, self.map.maxX do for y = 0, self.map.maxY do
        local lay = self.map.tiles[x][y].layer[self.layer]
        self:writeLayerFromSelection(lay, 0, 0)
    end end
end

function Editor:clearLayer()
    if self.mode == "paint" or self.mode == "animpaint" then
        for x = 0, self.map.maxX do for y = 0, self.map.maxY do
            local lay = self.map.tiles[x][y].layer[self.layer]
            lay.tileset = 0; lay.x = 0; lay.y = 0; lay.fw = 0; lay.fh = 0; lay.animMs = 0; lay.animFrames = {}; lay.scale = 100
        end end
    elseif self.mode == "tileedit" then
        self.status = "Ed.Tile edita presets; use Remover ou Excluir."
    elseif self.mode == "mapanim" then
        for x = 0, self.map.maxX do for y = 0, self.map.maxY do
            self.map.tiles[x][y].animation = 0
        end end
    else
        for x = 0, self.map.maxX do for y = 0, self.map.maxY do
            self.map.tiles[x][y].type = 0
        end end
    end
end

----------------------------------------------------------------------
-- regiões
----------------------------------------------------------------------
function Editor:inPanel(mx) return mx >= self.px and mx < self.px + PANEL_W end
function Editor:inTileset(mx, my)
    local lmx = mx - self.px
    return lmx >= TS_X and lmx < TS_X + tsW() and my >= TS_Y and my < TS_Y + tsH()
end

function Editor:mouseTile()
    local mx, my = love.mouse.getPosition()
    if self:inPanel(mx) then return nil end
    local tx, ty = self.camera:mouseTile(mx, my)
    if tx < 0 or ty < 0 or tx > self.map.maxX or ty > self.map.maxY then return nil end
    return tx, ty
end

----------------------------------------------------------------------
-- pintura
----------------------------------------------------------------------
function Editor:paintAt(tx, ty)
    if self.mode == "mapanim" then
        self:syncPaintOptions()
        self.map.tiles[tx][ty].animation = self.mapAnim
        return
    end
    if self.mode == "animpaint" then
        if self.layer == AUTO_LAYER then
            self.status = "Tiles animados usam Ground, Mask ou Fringe; Autotile é automático."
            return
        end
        self:syncPaintOptions()
        local def = self:selectedAnimDef()
        if not def then self.status = "Escolha um tile animado salvo."; return end
        self:writeLayerFromAnim(self.map.tiles[tx][ty].layer[self.layer], def)
        return
    end
    if self.mode == "attr" then
        local t = self.map.tiles[tx][ty]
        t.type = self.attr
        local d1 = self.attrFields[1] and W.num(self.attrFields[1], 0) or 0
        local d2 = self.attrFields[2] and W.num(self.attrFields[2], 0) or 0
        local d3 = self.attrFields[3] and W.num(self.attrFields[3], 0) or 0
        t.data1, t.data2, t.data3 = d1, d2, d3
        self.attrDataByType[self.attr] = { d1, d2, d3 } -- lembra para os próximos
        return
    end
    self:syncPaintOptions()
    local cellsW, cellsH = self:selectionCells()
    for dx = 0, cellsW - 1 do
        for dy = 0, cellsH - 1 do
            local px, py = tx + dx, ty + dy
            if px <= self.map.maxX and py <= self.map.maxY then
                local lay = self.map.tiles[px][py].layer[self.layer]
                self:writeLayerFromSelection(lay, dx, dy)
            end
        end
    end
end

function Editor:eraseAt(tx, ty)
    if self.mode == "mapanim" then
        self.map.tiles[tx][ty].animation = 0
        return
    end
    if self.mode == "attr" then
        self.map.tiles[tx][ty].type = 0
        return
    end
    local lay = self.map.tiles[tx][ty].layer[self.layer]
    lay.tileset = 0; lay.x = 0; lay.y = 0; lay.fw = 0; lay.fh = 0; lay.animMs = 0; lay.animFrames = {}; lay.scale = 100
end

-- bloqueio direcional (DirBlock) — bit (dir+1)
local function hasBit(v, bit) return math.floor((v or 0) / bit) % 2 == 1 end

function Editor:toggleBlock(tx, ty, dir)
    local t = self.map.tiles[tx][ty]
    local bit = 2 ^ (dir + 1)
    if hasBit(t.dirBlock, bit) then t.dirBlock = t.dirBlock - bit else t.dirBlock = t.dirBlock + bit end
end

-- tile + aresta mais próxima do clique (0=up,1=down,2=left,3=right)
function Editor:blockEdgeAt(mx, my)
    if self:inPanel(mx) then return nil end
    local tx, ty = self.camera:mouseTile(mx, my)
    if tx < 0 or ty < 0 or tx > self.map.maxX or ty > self.map.maxY then return nil end
    local lx = (mx + self.camera.x) - tx * TILE
    local ly = (my + self.camera.y) - ty * TILE
    local dU, dD, dL, dR = ly, TILE - ly, lx, TILE - lx
    local m = math.min(dU, dD, dL, dR)
    local dir = (m == dU and 0) or (m == dD and 1) or (m == dL and 2) or 3
    return tx, ty, dir
end

----------------------------------------------------------------------
-- update / input
----------------------------------------------------------------------
function Editor:update(dt)
    -- atualiza estados ativos dos botões de contexto
    if self.mode == "paint" or self.mode == "animpaint" then
        for i, b in ipairs(self.ctxButtons) do b.active = (self.layer == i) end
    elseif self.mode == "attr" then
        for i, b in ipairs(self.ctxButtons) do b.active = (self.attr == ATTR_LIST[i][1]) end
    end
    if self.bPaint then self.bPaint.active = (self.mode == "paint") end
    if self.bAnimPaint then self.bAnimPaint.active = (self.mode == "animpaint") end
    if self.bTileEdit then self.bTileEdit.active = (self.mode == "tileedit") end
    if self.bAttr then self.bAttr.active = (self.mode == "attr") end
    if self.bBlock then self.bBlock.active = (self.mode == "block") end
    if self.bAnim then self.bAnim.active = (self.mode == "mapanim") end
    if self.bFrameGrid then self.bFrameGrid.active = (self.frameMode == "grid") end
    if self.bFrameFree then self.bFrameFree.active = (self.frameMode == "free") end

    if self.painting then
        local tx, ty = self:mouseTile(); if tx then self:paintAt(tx, ty) end
    elseif self.erasing then
        local tx, ty = self:mouseTile(); if tx then self:eraseAt(tx, ty) end
    end
end

function Editor:mousepressed(mx, my, button)
    -- botão do meio dentro do tileset = arrastar a visualização do tileset
    if button == 3 and self:inTileset(mx, my) then self.palPanning = true; return end
    if button == 3 then self.panning = true; return end -- botão do meio = arrastar o mapa
    if self:inPanel(mx) then
        if button == 1 and my < 48 then -- barra de título: arrasta o painel
            self.panelDrag = true; return
        end
        if self.mode == "animpaint" and self:inTileset(mx, my) and button == 1 then
            self:pickAnimFromPalette(mx, my); return
        end
        if self:inTileset(mx, my) and (button == 1 or button == 2) then
            self:startTilesetSelection(mx, my, button == 2); self.palSelecting = true
        else
            self.ui:mousepressed(mx - self.px, my, button) -- painel pode estar arrastado
        end
        return
    end
    self.ui.focus = nil -- clicou no mapa: solta o foco dos campos
    if self.mode == "block" then
        if button == 1 then
            local tx, ty, dir = self:blockEdgeAt(mx, my)
            if tx then self:toggleBlock(tx, ty, dir) end
        elseif button == 2 then
            local tx, ty = self:mouseTile(); if tx then self.map.tiles[tx][ty].dirBlock = 0 end
        end
        return
    end
    if button == 1 then
        self.painting = true; local tx, ty = self:mouseTile(); if tx then self:paintAt(tx, ty) end
    elseif button == 2 then
        self.erasing = true; local tx, ty = self:mouseTile(); if tx then self:eraseAt(tx, ty) end
    end
end

function Editor:mousereleased(_, _, button)
    local wasSelecting = self.palSelecting
    if button == 3 then self.panning = false; self.palPanning = false end
    if button == 1 or button == 2 then
        self.painting = false; self.palSelecting = false; self.panelDrag = false
        self.palSelectMode = nil; self._resize = nil
    end
    if button == 2 then self.erasing = false end
    if wasSelecting and self.mode == "tileedit" and (button == 1 or button == 2) then
        self:applySelectionToTileAnimFrame()
    end
end

function Editor:mousemoved(mx, my, dmx, dmy)
    if self.palPanning then -- arrastando dentro do tileset (botão do meio)
        self.palScrollX = self.palScrollX - (dmx or 0)
        self.palScroll  = self.palScroll  - (dmy or 0)
        self:clampPalScroll()
        return
    end
    if self.panelDrag then -- arrastando o painel pela barra de título
        local w = love.graphics.getWidth()
        self.px = math.max(-(PANEL_W - 60), math.min(self.px + (dmx or 0), w - 60))
        return
    end
    if self.panning and self.camera and self.map then
        local w, h = love.graphics.getDimensions()
        self.camera:scroll(-(dmx or 0), -(dmy or 0), self.map, w, h) -- mapa segue o mouse
        return
    end
    if self.palSelecting then self:updateTilesetSelection(mx, my) end
end

function Editor:wheelmoved(dx, dy)
    local mx, my = love.mouse.getPosition()
    if self:inTileset(mx, my) then
        if self.mode == "animpaint" then
            local cols = math.max(1, math.floor(tsW() / 44))
            local rows = math.ceil(#TileAnimDB.list() / cols)
            local maxScroll = math.max(0, rows * 54 - tsH())
            self.animScroll = math.max(0, math.min((self.animScroll or 0) - dy * 54, maxScroll))
            return
        end
        -- Shift (ou a roda horizontal do mouse) rola na horizontal; senão, vertical
        local shift = love.keyboard.isDown("lshift", "rshift")
        if shift or (dx ~= 0 and dy == 0) then
            self.palScrollX = self.palScrollX - (dy + dx) * 64
        else
            self.palScroll = self.palScroll - dy * 64
        end
        self:clampPalScroll()
    end
end

function Editor:tilesetPointAt(mx, my)
    local ts = Tileset.get(self.tilesetNum)
    if not ts then return nil end
    mx = mx - self.px -- painel pode estar arrastado
    local tx = math.floor(mx - TS_X + self.palScrollX)
    local ty = math.floor(my - TS_Y + self.palScroll)
    tx = math.max(0, math.min(tx, ts.w))
    ty = math.max(0, math.min(ty, ts.h))
    return tx, ty, ts.w, ts.h
end

function Editor:tilesetTileAt(mx, my)
    local ts = Tileset.get(self.tilesetNum)
    if not ts then return nil end
    mx = mx - self.px -- painel pode estar arrastado
    local cols = math.max(1, math.floor(ts.w / TILE))
    local rows = math.max(1, math.floor(ts.h / TILE))
    local tx = math.floor((mx - TS_X + self.palScrollX) / TILE)
    local ty = math.floor((my - TS_Y + self.palScroll) / TILE)
    tx = math.max(0, math.min(tx, cols - 1))
    ty = math.max(0, math.min(ty, rows - 1))
    return tx, ty, cols, rows
end

function Editor:selectionScreenRect()
    return TS_X + self.sel.x - self.palScrollX,
           TS_Y + self.sel.y - self.palScroll,
           self.sel.w,
           self.sel.h
end

function Editor:startTilesetSelection(mx, my, forceResize)
    if self:usesGridFrame() then return self:startGridSelection(mx, my, forceResize) end
    local tx, ty = self:tilesetPointAt(mx, my)
    if not tx then return end
    local shift = love.keyboard.isDown("lshift", "rshift")
    if forceResize or shift then
        self.palSelectMode = "resize"
        self._resize = {
            left = false, right = true, top = false, bottom = true,
            x = self.sel.x, y = self.sel.y, w = self.sel.w, h = self.sel.h,
        }
        self.status = "Tileset: redimensionando seleção"
        return
    end
    local lmx = mx - self.px
    local sx, sy, sw, sh = self:selectionScreenRect()
    local insideSel = lmx >= sx and lmx < sx + sw and my >= sy and my < sy + sh
    local edge = 12
    local nearSel = lmx >= sx - edge and lmx <= sx + sw + edge and my >= sy - edge and my <= sy + sh + edge
    if nearSel then
        local left = math.abs(lmx - sx) <= edge
        local right = math.abs(lmx - (sx + sw)) <= edge
        local top = math.abs(my - sy) <= edge
        local bottom = math.abs(my - (sy + sh)) <= edge
        if left or right or top or bottom then
            self.palSelectMode = "resize"
            self._resize = {
                left = left, right = right, top = top, bottom = bottom,
                x = self.sel.x, y = self.sel.y, w = self.sel.w, h = self.sel.h,
            }
            self.status = "Tileset: redimensionando seleção"
        elseif insideSel then
            self.palSelectMode = "move"
            self._moveOffX, self._moveOffY = tx - self.sel.x, ty - self.sel.y
            self.status = "Tileset: movendo seleção"
        else
            self.palSelectMode = "new"
            self.sel.x, self.sel.y, self.sel.w, self.sel.h = tx, ty, 1, 1
            self._ax, self._ay = tx, ty
            self.status = "Tileset: criando seleção"
        end
        return
    end
    self.palSelectMode = "new"
    self.sel.x, self.sel.y, self.sel.w, self.sel.h = tx, ty, 1, 1
    self._ax, self._ay = tx, ty
    self.status = "Tileset: criando seleção"
end

function Editor:updateTilesetSelection(mx, my)
    if self:usesGridFrame() then return self:updateGridSelection(mx, my) end
    local tx, ty, maxW, maxH = self:tilesetPointAt(mx, my)
    if not tx then return end
    if self.palSelectMode == "move" then
        self.sel.x = math.max(0, math.min(tx - (self._moveOffX or 0), maxW - self.sel.w))
        self.sel.y = math.max(0, math.min(ty - (self._moveOffY or 0), maxH - self.sel.h))
    elseif self.palSelectMode == "resize" and self._resize then
        local r = self._resize
        local x1, y1 = r.x, r.y
        local x2, y2 = r.x + r.w, r.y + r.h
        if r.left then x1 = tx end
        if r.right then x2 = tx end
        if r.top then y1 = ty end
        if r.bottom then y2 = ty end
        self.sel.x, self.sel.y = math.min(x1, x2), math.min(y1, y2)
        self.sel.w, self.sel.h = math.max(1, math.abs(x2 - x1)), math.max(1, math.abs(y2 - y1))
    else
        local ax, ay = self._ax or tx, self._ay or ty
        self.sel.x, self.sel.y = math.min(ax, tx), math.min(ay, ty)
        self.sel.w, self.sel.h = math.max(1, math.abs(tx - ax)), math.max(1, math.abs(ty - ay))
    end
    self:clampSelection()
    if self.palSelectMode == "resize" then
        self.status = ("Tileset: seleção %dx%d px"):format(self.sel.w, self.sel.h)
    end
end

function Editor:startGridSelection(mx, my, forceResize)
    local tx, ty = self:tilesetTileAt(mx, my)
    if not tx then return end
    local shift = love.keyboard.isDown("lshift", "rshift")
    if forceResize or shift then
        self.palSelectMode = "resize"
        self._resize = {
            left = false, right = true, top = false, bottom = true,
            x = math.floor(self.sel.x / TILE), y = math.floor(self.sel.y / TILE),
            w = math.max(1, math.floor(self.sel.w / TILE)), h = math.max(1, math.floor(self.sel.h / TILE)),
        }
        self.status = "Tileset: redimensionando seleção 32x32"
        return
    end
    local lmx = mx - self.px
    local sx, sy, sw, sh = self:selectionScreenRect()
    local insideSel = lmx >= sx and lmx < sx + sw and my >= sy and my < sy + sh
    local edge = 12
    local nearSel = lmx >= sx - edge and lmx <= sx + sw + edge and my >= sy - edge and my <= sy + sh + edge
    if nearSel then
        local left = math.abs(lmx - sx) <= edge
        local right = math.abs(lmx - (sx + sw)) <= edge
        local top = math.abs(my - sy) <= edge
        local bottom = math.abs(my - (sy + sh)) <= edge
        if left or right or top or bottom then
            self.palSelectMode = "resize"
            self._resize = {
                left = left, right = right, top = top, bottom = bottom,
                x = math.floor(self.sel.x / TILE), y = math.floor(self.sel.y / TILE),
                w = math.max(1, math.floor(self.sel.w / TILE)), h = math.max(1, math.floor(self.sel.h / TILE)),
            }
            self.status = "Tileset: redimensionando seleção 32x32"
        elseif insideSel then
            self.palSelectMode = "move"
            self._moveOffX, self._moveOffY = tx - math.floor(self.sel.x / TILE), ty - math.floor(self.sel.y / TILE)
            self.status = "Tileset: movendo seleção 32x32"
        else
            self.palSelectMode = "new"
            self.sel.x, self.sel.y, self.sel.w, self.sel.h = tx * TILE, ty * TILE, TILE, TILE
            self._ax, self._ay = tx, ty
            self.status = "Tileset: criando seleção 32x32"
        end
        return
    end
    self.palSelectMode = "new"
    self.sel.x, self.sel.y, self.sel.w, self.sel.h = tx * TILE, ty * TILE, TILE, TILE
    self._ax, self._ay = tx, ty
    self.status = "Tileset: criando seleção 32x32"
end

function Editor:updateGridSelection(mx, my)
    local tx, ty, cols, rows = self:tilesetTileAt(mx, my)
    if not tx then return end
    local selW, selH = math.max(1, math.floor(self.sel.w / TILE)), math.max(1, math.floor(self.sel.h / TILE))
    if self.palSelectMode == "move" then
        self.sel.x = math.max(0, math.min(tx - (self._moveOffX or 0), cols - selW)) * TILE
        self.sel.y = math.max(0, math.min(ty - (self._moveOffY or 0), rows - selH)) * TILE
    elseif self.palSelectMode == "resize" and self._resize then
        local r = self._resize
        local x1, y1 = r.x, r.y
        local x2, y2 = r.x + r.w - 1, r.y + r.h - 1
        if r.left then x1 = tx end
        if r.right then x2 = tx end
        if r.top then y1 = ty end
        if r.bottom then y2 = ty end
        self.sel.x, self.sel.y = math.min(x1, x2) * TILE, math.min(y1, y2) * TILE
        self.sel.w, self.sel.h = (math.abs(x2 - x1) + 1) * TILE, (math.abs(y2 - y1) + 1) * TILE
    else
        local ax, ay = self._ax or tx, self._ay or ty
        self.sel.x, self.sel.y = math.min(ax, tx) * TILE, math.min(ay, ty) * TILE
        self.sel.w, self.sel.h = (math.abs(tx - ax) + 1) * TILE, (math.abs(ty - ay) + 1) * TILE
    end
    self:clampSelection()
    if self.palSelectMode == "resize" then
        self.status = ("Tileset: seleção %dx%d tiles"):format(self.sel.w / TILE, self.sel.h / TILE)
    end
end

function Editor:textinput(t)
    self.ui:textinput(t)
end

function Editor:keypressed(key)
    -- se um campo está focado, as teclas vão pro campo (não pros atalhos)
    if self.ui.focus then self.ui:keypressed(key); return end
    if key >= "1" and key <= "6" then self:setLayer(tonumber(key))
    elseif key == "tab" then
        self.mode = (self.mode == "paint" and "animpaint")
            or (self.mode == "animpaint" and "tileedit")
            or (self.mode == "tileedit" and "attr")
            or (self.mode == "attr" and "block")
            or (self.mode == "block" and "mapanim")
            or "paint"
        self:buildUI()
    elseif key == "g" then self.showGrid = not self.showGrid
    elseif key == "b" then self.showAttrs = not self.showAttrs
    elseif key == "." or key == "]" then self:changeTileset(1)
    elseif key == "," or key == "[" then self:changeTileset(-1)
    elseif key == "f" then self:fillLayer()
    elseif key == "f2" then self:save()
    elseif key == "kp+" or key == "=" then self.api.warp(self.mapNum + 1)
    elseif key == "kp-" or key == "-" then self.api.warp(self.mapNum - 1)
    end
end

----------------------------------------------------------------------
-- desenho no mundo (câmera aplicada)
----------------------------------------------------------------------
local ATTR_COLOR = {
    [1]={1,0,0},[2]={0,0.6,1},[9]={1,0.6,0},[10]={1,1,0},
    [11]={0,1,0.4},[12]={0,1,0},[13]={0.7,0,0.7},
}
function Editor:drawWorld()
    local map = self.map
    if self.showAttrs then
        for x = 0, map.maxX do for y = 0, map.maxY do
            local tile = map.tiles[x][y]
            local t = tile.type
            if t ~= 0 then
                local c = ATTR_COLOR[t] or {1,1,1}
                love.graphics.setColor(c[1], c[2], c[3], 0.45)
                love.graphics.rectangle("fill", x*TILE, y*TILE, TILE, TILE)
                love.graphics.setColor(1,1,1,0.9)
                local lbl = (MapData.ATTR_NAMES[t] or "?"):sub(1,1)
                if tile.data1 and tile.data1 > 0 then lbl = lbl .. tile.data1 end
                love.graphics.print(lbl, x*TILE+5, y*TILE+9)
                love.graphics.setColor(1,1,1,1)
            end
        end end
    end
    if self.mode == "mapanim" then
        for x = 0, map.maxX do for y = 0, map.maxY do
            local anim = map.tiles[x][y].animation or 0
            if anim > 0 then
                love.graphics.setColor(0.4, 0.8, 1, 0.35)
                love.graphics.rectangle("fill", x*TILE, y*TILE, TILE, TILE)
                love.graphics.setColor(0.8, 0.95, 1, 1)
                love.graphics.print("A" .. anim, x*TILE + 4, y*TILE + 9)
            end
        end end
        love.graphics.setColor(1,1,1,1)
    end
    if self.showGrid then
        love.graphics.setColor(1,1,1,0.08)
        for x = 0, map.maxX + 1 do love.graphics.line(x*TILE, 0, x*TILE, (map.maxY+1)*TILE) end
        for y = 0, map.maxY + 1 do love.graphics.line(0, y*TILE, (map.maxX+1)*TILE, y*TILE) end
        love.graphics.setColor(1,1,1,1)
    end
    -- bloqueio direcional (bordas vermelhas) no modo block
    if self.mode == "block" then
        love.graphics.setLineWidth(3); love.graphics.setColor(1,0,0,0.9)
        for x = 0, map.maxX do for y = 0, map.maxY do
            local db = map.tiles[x][y].dirBlock
            if db and db > 0 then
                local px, py = x*TILE, y*TILE
                if hasBit(db, 2) then love.graphics.line(px, py, px+TILE, py) end          -- up
                if hasBit(db, 4) then love.graphics.line(px, py+TILE, px+TILE, py+TILE) end -- down
                if hasBit(db, 8) then love.graphics.line(px, py, px, py+TILE) end           -- left
                if hasBit(db, 16) then love.graphics.line(px+TILE, py, px+TILE, py+TILE) end -- right
            end
        end end
        love.graphics.setLineWidth(1); love.graphics.setColor(1,1,1,1)
    end
    love.graphics.setColor(0.3,0.6,1,0.6)
    love.graphics.rectangle("line", 0, 0, (map.maxX+1)*TILE, (map.maxY+1)*TILE)
    love.graphics.setColor(1,1,1,1)
    local tx, ty = self:mouseTile()
    if tx then
        local w, h = 1, 1
        if self.mode == "paint" then w, h = self:selectionCells() end
        if self.mode == "paint" or self.mode == "animpaint" then
            local sc = self:tileScaleFactor()
            w, h = w * sc, h * sc
        end
        love.graphics.setColor(1,1,0,0.8)
        love.graphics.rectangle("line", tx*TILE, ty*TILE, w*TILE, h*TILE)
        love.graphics.setColor(1,1,0,0.95)
        love.graphics.print(("%d,%d"):format(tx, ty), tx*TILE + 2, ty*TILE - 15)
        love.graphics.setColor(1,1,1,1)
    end
end

----------------------------------------------------------------------
-- barras de rolagem do tileset (desenhadas em coords do painel)
----------------------------------------------------------------------
function Editor:drawPalScrollbars(ts)
    local thick = 4
    local vw, vh = tsW(), tsH()
    if ts.h > vh then -- vertical (lado direito)
        local barH = math.max(16, vh * (vh / ts.h))
        local barY = TS_Y + (vh - barH) * (self.palScroll / (ts.h - vh))
        love.graphics.setColor(1, 1, 1, 0.12)
        love.graphics.rectangle("fill", TS_X + vw - thick, TS_Y, thick, vh)
        love.graphics.setColor(0.5, 0.7, 1, 0.8)
        love.graphics.rectangle("fill", TS_X + vw - thick, barY, thick, barH)
    end
    if ts.w > vw then -- horizontal (parte de baixo)
        local barW = math.max(16, vw * (vw / ts.w))
        local barX = TS_X + (vw - barW) * (self.palScrollX / (ts.w - vw))
        love.graphics.setColor(1, 1, 1, 0.12)
        love.graphics.rectangle("fill", TS_X, TS_Y + vh - thick, vw, thick)
        love.graphics.setColor(0.5, 0.7, 1, 0.8)
        love.graphics.rectangle("fill", barX, TS_Y + vh - thick, barW, thick)
    end
    love.graphics.setColor(1, 1, 1)
end

----------------------------------------------------------------------
-- desenho do painel (espaço de tela)
----------------------------------------------------------------------
function Editor:drawUI()
    local w, h = love.graphics.getDimensions()
    love.graphics.push()
    love.graphics.translate(self.px, 0) -- painel arrastável (offset horizontal)
    -- painel
    love.graphics.setColor(0.1, 0.1, 0.13, 0.97)
    love.graphics.rectangle("fill", 0, 0, PANEL_W, h)
    love.graphics.setColor(0.3, 0.4, 0.7)
    love.graphics.line(PANEL_W, 0, PANEL_W, h)
    -- barra de título (arraste daqui p/ mover o painel)
    love.graphics.setColor(self.panelDrag and 0.3 or 0.2, 0.25, 0.4, 0.95)
    love.graphics.rectangle("fill", 0, 0, PANEL_W, 48)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("EDITOR DE MAPA", 12, 8)
    love.graphics.setColor(0.6, 0.6, 0.8)
    love.graphics.print("(arraste a barra)", PANEL_W - 116, 8)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print(("Mapa %d  (%dx%d)"):format(self.mapNum, self.map.maxX+1, self.map.maxY+1), 12, 28)
    -- coordenada do tile sob o mouse (X,Y)
    do
        local mx, my = love.mouse.getPosition()
        if not self:inPanel(mx) and self.camera then
            local tx, ty = self.camera:mouseTile(mx, my)
            local inside = (tx >= 0 and ty >= 0 and tx <= self.map.maxX and ty <= self.map.maxY)
            love.graphics.setColor(inside and 0.7 or 0.5, 1, inside and 0.7 or 0.5)
            love.graphics.print(("Mouse: %d, %d"):format(tx, ty), 150, 28)
            love.graphics.setColor(1, 1, 1)
        end
    end
    love.graphics.print(("Tileset %d/%d"):format(self.tilesetNum, self.maxTileset), 46, 56)
    local frameLabel = self:usesGridFrame()
        and ("32x32 %dx%d"):format(self.sel.w / TILE, self.sel.h / TILE)
        or ("Livre %dx%dpx"):format(self.sel.w, self.sel.h)
    love.graphics.print(frameLabel, 150, 56)

    -- tileset view
    local vw, vh = tsW(), tsH()
    love.graphics.setColor(0.05, 0.05, 0.07)
    love.graphics.rectangle("fill", TS_X, TS_Y, vw, vh)
    local ts = Tileset.get(self.tilesetNum)
    if self.mode == "animpaint" then
        love.graphics.setScissor(self.px + TS_X, TS_Y, vw, vh)
        self:drawAnimPalette()
        love.graphics.setScissor()
    elseif ts then
        love.graphics.setScissor(self.px + TS_X, TS_Y, vw, vh) -- scissor é em coords de tela
        Tileset.useKey(ts)
        love.graphics.setColor(1,1,1)
        love.graphics.draw(ts.image, TS_X - self.palScrollX, TS_Y - self.palScroll)
        Tileset.clear()
        if self.mode == "tileedit" then
            local d = self.tileAnimEdit
            for i, fr in ipairs(d.frames or {}) do
                if fr.tileset == self.tilesetNum then
                    local legacy = not (fr.fw and fr.fw > 0 and fr.fh and fr.fh > 0)
                    local sx = TS_X + (legacy and (fr.x or 0) * TILE or (fr.x or 0)) - self.palScrollX
                    local sy = TS_Y + (legacy and (fr.y or 0) * TILE or (fr.y or 0)) - self.palScroll
                    local fw = legacy and TILE or fr.fw
                    local fh = legacy and TILE or fr.fh
                    love.graphics.setColor(i == self.tileAnimFrame and 1 or 0.2, i == self.tileAnimFrame and 0.75 or 0.8, 0.2, 0.95)
                    love.graphics.rectangle("line", sx, sy, fw, fh)
                    love.graphics.print(tostring(i), sx + 3, sy + 2)
                end
            end
        end
        if self.mode ~= "animpaint" then
            -- seleção
            local sx, sy, sw, sh = self:selectionScreenRect()
            love.graphics.setColor(1, 1, 0, 0.9)
            love.graphics.rectangle("line", sx, sy, sw, sh)
            local function handle(cx, cy)
                love.graphics.setColor(0, 0, 0, 0.85)
                love.graphics.rectangle("fill", cx - 4, cy - 4, 8, 8)
                love.graphics.setColor(1, 1, 0, 1)
                love.graphics.rectangle("line", cx - 4, cy - 4, 8, 8)
            end
            handle(sx, sy); handle(sx + sw, sy); handle(sx, sy + sh); handle(sx + sw, sy + sh)
            handle(sx + sw / 2, sy); handle(sx + sw / 2, sy + sh)
            handle(sx, sy + sh / 2); handle(sx + sw, sy + sh / 2)
        end
        love.graphics.setColor(1,1,1)
        love.graphics.setScissor()
        -- barras de rolagem (indicam que há mais tileset fora da área)
        self:drawPalScrollbars(ts)
    end
    love.graphics.setColor(0.3,0.4,0.7)
    love.graphics.rectangle("line", TS_X, TS_Y, vw, vh)
    love.graphics.setColor(1,1,1)

    -- botões
    self.ui:draw()

    if self.mode == "tileedit" then
        local d = self.tileAnimEdit
        love.graphics.setColor(0.7, 0.9, 1)
        love.graphics.print(("Preset #%d  Frame %d/%d  Sel %dx%d"):format(d.num or 0, self.tileAnimFrame, #(d.frames or {}), self.sel.w, self.sel.h), 12, h - 92)
        love.graphics.setColor(1, 1, 1)
        self:drawAnimPreview(d, PANEL_W - 54, h - 98, 40)
    elseif self.mode == "animpaint" then
        local d = self:selectedAnimDef()
        love.graphics.setColor(0.7, 0.9, 1)
        love.graphics.print(d and ("Pintando: #" .. d.num .. " " .. (d.name or "")) or "Sem tile animado selecionado", 12, h - 92)
        love.graphics.setColor(1, 1, 1)
        if d then self:drawAnimPreview(d, PANEL_W - 54, h - 98, 40) end
    end

    -- nome resolvido do alvo do atributo (NPC/Item/Loja/Recurso) — facilitador
    if self.attrDy and self.mode == "attr" then
        local picks = ATTR_PICKERS[self.attr]
        local kind = picks and picks[1]
        if kind and self.attrFields[1] then
            local n = tonumber(self.attrFields[1].value) or 0
            love.graphics.setColor(0.7, 0.95, 0.7)
            love.graphics.print("» " .. PICKER_NAME[kind](n), 12, self.attrDy + 44)
            love.graphics.setColor(1, 1, 1)
        end
    end

    -- status / ajuda
    love.graphics.setColor(0.7,1,0.7)
    love.graphics.print(self.status, 12, h - 40)
    love.graphics.setColor(0.6,0.6,0.75)
    if self.mode == "tileedit" then
        love.graphics.print("Arraste no tileset: soltar grava o frame atual  |  MMB move o tileset", 12, h - 22)
        love.graphics.print("Salvar cria o preset; Anim. pinta o preset salvo no mapa", 12, h - 8)
    else
        love.graphics.print("LMB pinta  RMB apaga  MMB/WASD move o mapa  INSERT/ESC menu", 12, h - 22)
        love.graphics.print("Ed.Tile cria frames; Anim. escolhe o preset salvo para pintar no mapa", 12, h - 8)
    end
    love.graphics.setColor(1,1,1)
    love.graphics.pop()
end

Editor.PANEL_W = PANEL_W
return Editor
