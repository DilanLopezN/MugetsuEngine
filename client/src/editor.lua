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

local TILE = 32
local PANEL_W = 280
-- área do tileset dentro do painel
local TS_X, TS_Y, TS_W, TS_H = 12, 84, 256, 288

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
    self.mode = "paint"     -- "paint" | "attr"
    self.attr = MapData.ATTR.BLOCKED
    self.sel = { x = 0, y = 0, w = 1, h = 1 }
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

    -- toggle modo (Camadas / Atributos / Bloqueio)
    local my = TS_Y + TS_H + 8 -- abaixo do tileset
    self.bPaint = ui:button(x, my, 82, 26, "Camadas", function() self.mode = "paint"; self:buildUI() end)
    self.bAttr = ui:button(x + 86, my, 82, 26, "Atribs", function() self.mode = "attr"; self:buildUI() end)
    self.bBlock = ui:button(x + 172, my, 84, 26, "Bloqueio", function() self.mode = "block"; self:buildUI() end)
    self.bPaint.active = (self.mode == "paint")
    self.bAttr.active = (self.mode == "attr")
    self.bBlock.active = (self.mode == "block")

    local gy = my + 34
    self.ctxButtons = {}
    if self.mode == "paint" then
        for i = 1, MapData.LAYER_COUNT do
            local col = (i - 1) % 2
            local row = math.floor((i - 1) / 2)
            local b = ui:button(x + col * 132, gy + row * 30, 124, 26, MapData.LAYER_NAMES[i],
                (function(idx) return function() self.layer = idx end end)(i))
            b.active = (self.layer == i)
            self.ctxButtons[i] = b
        end
        gy = gy + 3 * 30 + 6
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
end

-- limita o scroll do tileset às bordas da imagem (após trocar de tileset/scroll)
function Editor:clampPalScroll()
    local ts = Tileset.get(self.tilesetNum)
    if not ts then self.palScroll, self.palScrollX = 0, 0; return end
    self.palScroll  = math.max(0, math.min(self.palScroll,  math.max(0, ts.h - TS_H)))
    self.palScrollX = math.max(0, math.min(self.palScrollX, math.max(0, ts.w - TS_W)))
end

function Editor:save()
    self.api.saveMap(self.mapNum, self.map); self.status = "Salvando..."
end

function Editor:fillLayer()
    if self.mode ~= "paint" then return end
    for x = 0, self.map.maxX do for y = 0, self.map.maxY do
        local lay = self.map.tiles[x][y].layer[self.layer]
        lay.tileset = self.tilesetNum; lay.x = self.sel.x; lay.y = self.sel.y
    end end
end

function Editor:clearLayer()
    if self.mode == "paint" then
        for x = 0, self.map.maxX do for y = 0, self.map.maxY do
            local lay = self.map.tiles[x][y].layer[self.layer]
            lay.tileset = 0; lay.x = 0; lay.y = 0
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
    return lmx >= TS_X and lmx < TS_X + TS_W and my >= TS_Y and my < TS_Y + TS_H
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
    for dx = 0, self.sel.w - 1 do
        for dy = 0, self.sel.h - 1 do
            local px, py = tx + dx, ty + dy
            if px <= self.map.maxX and py <= self.map.maxY then
                local lay = self.map.tiles[px][py].layer[self.layer]
                lay.tileset = self.tilesetNum
                lay.x = self.sel.x + dx
                lay.y = self.sel.y + dy
            end
        end
    end
end

function Editor:eraseAt(tx, ty)
    if self.mode == "attr" then
        self.map.tiles[tx][ty].type = 0
        return
    end
    local lay = self.map.tiles[tx][ty].layer[self.layer]
    lay.tileset = 0; lay.x = 0; lay.y = 0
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
    if self.mode == "paint" then
        for i, b in ipairs(self.ctxButtons) do b.active = (self.layer == i) end
    else
        for i, b in ipairs(self.ctxButtons) do b.active = (self.attr == ATTR_LIST[i][1]) end
    end
    if self.bPaint then self.bPaint.active = (self.mode == "paint") end
    if self.bAttr then self.bAttr.active = (self.mode == "attr") end
    if self.bBlock then self.bBlock.active = (self.mode == "block") end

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
        if self:inTileset(mx, my) and button == 1 then
            self:tilesetClick(mx, my, true); self.palSelecting = true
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
    if button == 3 then self.panning = false; self.palPanning = false end
    if button == 1 then self.painting = false; self.palSelecting = false; self.panelDrag = false end
    if button == 2 then self.erasing = false end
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
    if self.palSelecting then self:tilesetClick(mx, my, false) end
end

function Editor:wheelmoved(dx, dy)
    local mx, my = love.mouse.getPosition()
    if self:inTileset(mx, my) then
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

function Editor:tilesetClick(mx, my, isStart)
    local ts = Tileset.get(self.tilesetNum)
    if not ts then return end
    mx = mx - self.px -- painel pode estar arrastado
    local tx = math.floor((mx - TS_X + self.palScrollX) / TILE)
    local ty = math.floor((my - TS_Y + self.palScroll) / TILE)
    tx = math.max(0, math.min(tx, ts.cols - 1))
    ty = math.max(0, math.min(ty, ts.rows - 1))
    if isStart then
        self.sel.x, self.sel.y, self.sel.w, self.sel.h = tx, ty, 1, 1
        self._ax, self._ay = tx, ty
    else
        local ax, ay = self._ax or tx, self._ay or ty
        self.sel.x, self.sel.y = math.min(ax, tx), math.min(ay, ty)
        self.sel.w, self.sel.h = math.abs(tx - ax) + 1, math.abs(ty - ay) + 1
    end
end

function Editor:textinput(t)
    self.ui:textinput(t)
end

function Editor:keypressed(key)
    -- se um campo está focado, as teclas vão pro campo (não pros atalhos)
    if self.ui.focus then self.ui:keypressed(key); return end
    if key >= "1" and key <= "6" then self.layer = tonumber(key)
    elseif key == "tab" then
        self.mode = (self.mode == "paint" and "attr") or (self.mode == "attr" and "block") or "paint"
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
        local w = (self.mode == "paint") and self.sel.w or 1
        local h = (self.mode == "paint") and self.sel.h or 1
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
    if ts.h > TS_H then -- vertical (lado direito)
        local barH = math.max(16, TS_H * (TS_H / ts.h))
        local barY = TS_Y + (TS_H - barH) * (self.palScroll / (ts.h - TS_H))
        love.graphics.setColor(1, 1, 1, 0.12)
        love.graphics.rectangle("fill", TS_X + TS_W - thick, TS_Y, thick, TS_H)
        love.graphics.setColor(0.5, 0.7, 1, 0.8)
        love.graphics.rectangle("fill", TS_X + TS_W - thick, barY, thick, barH)
    end
    if ts.w > TS_W then -- horizontal (parte de baixo)
        local barW = math.max(16, TS_W * (TS_W / ts.w))
        local barX = TS_X + (TS_W - barW) * (self.palScrollX / (ts.w - TS_W))
        love.graphics.setColor(1, 1, 1, 0.12)
        love.graphics.rectangle("fill", TS_X, TS_Y + TS_H - thick, TS_W, thick)
        love.graphics.setColor(0.5, 0.7, 1, 0.8)
        love.graphics.rectangle("fill", barX, TS_Y + TS_H - thick, barW, thick)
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

    -- tileset view
    love.graphics.setColor(0.05, 0.05, 0.07)
    love.graphics.rectangle("fill", TS_X, TS_Y, TS_W, TS_H)
    local ts = Tileset.get(self.tilesetNum)
    if ts then
        love.graphics.setScissor(self.px + TS_X, TS_Y, TS_W, TS_H) -- scissor é em coords de tela
        Tileset.useKey(ts)
        love.graphics.setColor(1,1,1)
        love.graphics.draw(ts.image, TS_X - self.palScrollX, TS_Y - self.palScroll)
        Tileset.clear()
        -- seleção
        love.graphics.setColor(1, 1, 0, 0.9)
        love.graphics.rectangle("line",
            TS_X + self.sel.x*TILE - self.palScrollX, TS_Y + self.sel.y*TILE - self.palScroll,
            self.sel.w*TILE, self.sel.h*TILE)
        love.graphics.setColor(1,1,1)
        love.graphics.setScissor()
        -- barras de rolagem (indicam que há mais tileset fora da área)
        self:drawPalScrollbars(ts)
    end
    love.graphics.setColor(0.3,0.4,0.7)
    love.graphics.rectangle("line", TS_X, TS_Y, TS_W, TS_H)
    love.graphics.setColor(1,1,1)

    -- botões
    self.ui:draw()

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
    love.graphics.print("LMB pinta  RMB apaga  MMB/WASD move o mapa  INSERT/ESC menu", 12, h - 22)
    love.graphics.print("Tileset: roda rola; Shift+roda ou MMB arrasta de lado", 12, h - 8)
    love.graphics.setColor(1,1,1)
    love.graphics.pop()
end

Editor.PANEL_W = PANEL_W
return Editor
