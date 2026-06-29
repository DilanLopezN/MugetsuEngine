-- Editor de Recursos como um MINI editor de mapa: o recurso é um stamp 4x4 com
-- camadas MÁSCARA (abaixo das entidades) e FRINGE (acima — passa por trás) +
-- BLOQUEIO, em dois estados (Vivo/Morto). Seleciona tiles no tileset (arrastar p/
-- multi-tile, igual ao editor de mapa) e pinta no canvas. Origem = célula que
-- casa com o tile RESOURCE no mapa.

local W = require("src.widgets")
local Tileset = require("src.tileset")
local Picker = require("src.picker")
local ItemDB = require("src.itemdb")

local ResourceEditor = {}
ResourceEditor.__index = ResourceEditor

local MAX = 100
local GRID = 8                        -- grade do stamp (cabe uma árvore inteira)
local TILE = 32
local CELL = 32                       -- tamanho da célula no canvas (1:1)
local CX, CY = 280, 150               -- canvas (8*32 = 256)
local TSX, TSY, TSW, TSH = 560, 150, 256, 360 -- painel do tileset
ResourceEditor.GRID = GRID

local function emptyCell()
    return { maskSet = 0, maskX = 0, maskY = 0, fringeSet = 0, fringeX = 0, fringeY = 0, block = 0 }
end
local function emptyStamp()
    local c = {}
    for i = 1, GRID * GRID do c[i] = emptyCell() end
    return c
end

function ResourceEditor.readStamp(b)
    local c = {}
    for i = 1, GRID * GRID do
        c[i] = {
            maskSet = b:readInt32(), maskX = b:readInt32(), maskY = b:readInt32(),
            fringeSet = b:readInt32(), fringeX = b:readInt32(), fringeY = b:readInt32(),
            block = b:readByte(),
        }
    end
    return c
end
function ResourceEditor.writeStamp(b, c)
    for i = 1, GRID * GRID do
        local x = c and c[i] or emptyCell()
        b:writeInt32(x.maskSet or 0); b:writeInt32(x.maskX or 0); b:writeInt32(x.maskY or 0)
        b:writeInt32(x.fringeSet or 0); b:writeInt32(x.fringeX or 0); b:writeInt32(x.fringeY or 0)
        b:writeByte(x.block or 0)
    end
end

function ResourceEditor.readDef(b)
    local d = {}
    d.num = b:readInt32(); d.name = b:readString()
    d.originX = b:readInt32(); d.originY = b:readInt32()
    d.hp = b:readInt32(); d.toolItem = b:readInt32()
    d.dropItem = b:readInt32(); d.dropAmount = b:readInt32(); d.respawnSecs = b:readInt32()
    d.alive = ResourceEditor.readStamp(b)
    d.dead = ResourceEditor.readStamp(b)
    return d
end
function ResourceEditor.writeDef(b, d)
    b:writeInt32(d.num); b:writeString(d.name or "")
    b:writeInt32(d.originX or 0); b:writeInt32(d.originY or 0)
    b:writeInt32(d.hp or 1); b:writeInt32(d.toolItem or 0)
    b:writeInt32(d.dropItem or 0); b:writeInt32(d.dropAmount or 1); b:writeInt32(d.respawnSecs or 30)
    ResourceEditor.writeStamp(b, d.alive)
    ResourceEditor.writeStamp(b, d.dead)
end

function ResourceEditor.new(api)
    local self = setmetatable({}, ResourceEditor)
    self.api = api
    self.defs = {}
    self.sel = 1
    self.status = "Carregando recursos..."
    self.tilesetNum = 1
    self.maxTileset = math.max(1, Tileset.count())
    self.palScroll, self.palScrollX = 0, 0
    self.tilesel = { x = 0, y = 0, w = 1, h = 1 }
    self.palSelecting = false
    self.state = "alive"  -- "alive" | "dead"
    self.layer = "mask"   -- "mask" | "fringe" | "block"
    self.originMode = false
    self.cur = {}
    return self
end

function ResourceEditor:setDefs(map)
    self.defs = map or {}
    self.status = "Catálogo de recursos carregado."
    self:select(self.sel)
end

function ResourceEditor:select(num)
    if num < 1 then num = MAX elseif num > MAX then num = 1 end
    self.sel = num
    local d = self.defs[num] or { num = num }
    self.cur = {
        originX = d.originX or 0, originY = d.originY or 1,
        alive = d.alive or emptyStamp(), dead = d.dead or emptyStamp(),
    }
    self.originMode = false

    self.ui = W.newManager()
    local x1 = 20
    local function f(px, yy, wd, label, v) return self.ui:field(px, yy, wd, 24, label, v or 0, true) end
    self.fName = self.ui:field(x1, 84, 250, 24, "Nome", d.name or "")
    self.fHP = f(x1, 150, 110, "Vida (golpes)", d.hp == 0 and 5 or d.hp)
    self.fTool = f(x1, 210, 110, "Ferramenta", d.toolItem)
    self.ui:button(x1 + 116, 210, 28, 24, "...", function()
        Picker.openItems(function(n) self.fTool.value = tostring(n) end)
    end)
    self.fDrop = f(x1, 270, 110, "Dropa item", d.dropItem)
    self.ui:button(x1 + 116, 270, 28, 24, "...", function()
        Picker.openItems(function(n) self.fDrop.value = tostring(n) end)
    end)
    self.fAmt = f(x1, 330, 110, "Qtd/golpe", d.dropAmount == 0 and 1 or d.dropAmount)
    self.fResp = f(x1, 390, 110, "Respawn (s)", d.respawnSecs == 0 and 30 or d.respawnSecs)
    self.ui:button(x1, 440, 90, 28, "< Ant.", function() self:select(self.sel - 1) end)
    self.ui:button(x1 + 96, 440, 90, 28, "Próx. >", function() self:select(self.sel + 1) end)
    self.ui:button(x1, 478, 186, 30, "Salvar recurso", function() self:save() end)

    -- controles do canvas (estado / camada / origem)
    self.bState = self.ui:button(CX, 120, 120, 26, "", function() self:cycState() end)
    self.bLayer = self.ui:button(CX + 128, 120, 150, 26, "", function() self:cycLayer() end)
    self.bOrigin = self.ui:button(CX, CY + GRID * CELL + 10, 180, 26, "", function()
        self.originMode = not self.originMode; self:refreshLabels()
    end)
    -- seletor de tileset
    self.ui:button(TSX, TSY - 34, 26, 22, "<", function() self:changeTileset(-1) end)
    self.ui:button(TSX + 150, TSY - 34, 26, 22, ">", function() self:changeTileset(1) end)
    self:refreshLabels()
end

function ResourceEditor:refreshLabels()
    if self.bState then self.bState.label = "Estado: " .. (self.state == "alive" and "VIVO" or "MORTO") end
    if self.bLayer then
        local n = (self.layer == "mask" and "Máscara") or (self.layer == "fringe" and "Fringe") or "Bloqueio"
        self.bLayer.label = "Camada: " .. n
    end
    if self.bOrigin then
        self.bOrigin.label = (self.originMode and "Clique a ORIGEM..." or
            ("Origem: %d,%d"):format(self.cur.originX or 0, self.cur.originY or 0))
    end
end

function ResourceEditor:cycState()
    self.state = (self.state == "alive") and "dead" or "alive"; self:refreshLabels()
end
function ResourceEditor:cycLayer()
    self.layer = (self.layer == "mask" and "fringe") or (self.layer == "fringe" and "block") or "mask"
    self:refreshLabels()
end

function ResourceEditor:changeTileset(d)
    self.tilesetNum = math.max(1, math.min(self.maxTileset, self.tilesetNum + d))
    self.palScroll, self.palScrollX = 0, 0
end
function ResourceEditor:clampPalScroll()
    local ts = Tileset.get(self.tilesetNum)
    if not ts then self.palScroll, self.palScrollX = 0, 0; return end
    self.palScroll = math.max(0, math.min(self.palScroll, math.max(0, ts.h - TSH)))
    self.palScrollX = math.max(0, math.min(self.palScrollX, math.max(0, ts.w - TSW)))
end

function ResourceEditor:inTileset(mx, my) return mx >= TSX and mx < TSX + TSW and my >= TSY and my < TSY + TSH end
function ResourceEditor:inCanvas(mx, my) return mx >= CX and mx < CX + GRID * CELL and my >= CY and my < CY + GRID * CELL end
function ResourceEditor:canvasCell(mx, my)
    return math.floor((mx - CX) / CELL), math.floor((my - CY) / CELL)
end

-- seleção retangular no tileset (igual ao editor de mapa)
function ResourceEditor:tilesetSel(mx, my, isStart)
    local ts = Tileset.get(self.tilesetNum)
    if not ts then return end
    local tx = math.max(0, math.min(math.floor((mx - TSX + self.palScrollX) / TILE), ts.cols - 1))
    local ty = math.max(0, math.min(math.floor((my - TSY + self.palScroll) / TILE), ts.rows - 1))
    if isStart then
        self.tilesel = { x = tx, y = ty, w = 1, h = 1 }; self._ax, self._ay = tx, ty
    else
        local ax, ay = self._ax or tx, self._ay or ty
        self.tilesel.x, self.tilesel.y = math.min(ax, tx), math.min(ay, ty)
        self.tilesel.w, self.tilesel.h = math.abs(tx - ax) + 1, math.abs(ty - ay) + 1
    end
end

function ResourceEditor:paintCell(cx, cy)
    if cx < 0 or cy < 0 or cx >= GRID or cy >= GRID then return end
    if self.originMode then
        self.cur.originX, self.cur.originY = cx, cy
        self.originMode = false; self:refreshLabels(); return
    end
    local st = self.cur[self.state]
    if self.layer == "block" then
        local c = st[cy * GRID + cx + 1]; c.block = (c.block ~= 0) and 0 or 1; return
    end
    for dx = 0, self.tilesel.w - 1 do
        for dy = 0, self.tilesel.h - 1 do
            local gx, gy = cx + dx, cy + dy
            if gx < GRID and gy < GRID then
                local c = st[gy * GRID + gx + 1]
                if self.layer == "mask" then
                    c.maskSet, c.maskX, c.maskY = self.tilesetNum, self.tilesel.x + dx, self.tilesel.y + dy
                else
                    c.fringeSet, c.fringeX, c.fringeY = self.tilesetNum, self.tilesel.x + dx, self.tilesel.y + dy
                end
            end
        end
    end
end

function ResourceEditor:eraseCell(cx, cy)
    if cx < 0 or cy < 0 or cx >= GRID or cy >= GRID then return end
    local c = self.cur[self.state][cy * GRID + cx + 1]
    if self.layer == "block" then c.block = 0
    elseif self.layer == "mask" then c.maskSet, c.maskX, c.maskY = 0, 0, 0
    else c.fringeSet, c.fringeX, c.fringeY = 0, 0, 0 end
end

function ResourceEditor:gather()
    return {
        num = self.sel, name = self.fName.value,
        originX = self.cur.originX, originY = self.cur.originY,
        hp = W.num(self.fHP, 1), toolItem = W.num(self.fTool, 0),
        dropItem = W.num(self.fDrop, 0), dropAmount = W.num(self.fAmt, 1), respawnSecs = W.num(self.fResp, 30),
        alive = self.cur.alive, dead = self.cur.dead,
    }
end

function ResourceEditor:save()
    local d = self:gather()
    self.defs[d.num] = d
    if self.api.saveResource then self.api.saveResource(d) end
    self.status = "Recurso " .. d.num .. " salvo."
end

-- desenha um tile do tileset escalado em (px,py) com tamanho dado
local function drawTile(set, tx, ty, px, py, size)
    if not set or set <= 0 or not Tileset.exists(set) then return end
    local ts = Tileset.get(set); if not ts then return end
    Tileset.useKey(ts)
    local q = love.graphics.newQuad(tx * TILE, ty * TILE, TILE, TILE, ts.w, ts.h)
    love.graphics.draw(ts.image, q, px, py, 0, size / TILE, size / TILE)
    Tileset.clear()
end

function ResourceEditor:draw()
    love.graphics.clear(0.05, 0.05, 0.08)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print(("Editor de Recursos  —  #%d   (ESC sai)"):format(self.sel), 20, 18)
    love.graphics.setColor(0.8, 0.85, 1); love.graphics.print(self.status, 20, 40)
    love.graphics.setColor(0.65, 0.7, 0.85)
    love.graphics.print("Pinte o stamp como no editor de mapa. LMB pinta / RMB apaga.", CX, CY + GRID * CELL + 44)
    love.graphics.print("Camadas: Máscara=baixo, Fringe=passa por trás, Bloqueio=colisão.", CX, CY + GRID * CELL + 60)
    love.graphics.setColor(1, 1, 1)
    if self.ui then self.ui:draw() end

    -- canvas (estado atual): máscara, fringe, bloqueio, origem
    local st = self.cur[self.state]
    for gy = 0, GRID - 1 do
        for gx = 0, GRID - 1 do
            local px, py = CX + gx * CELL, CY + gy * CELL
            love.graphics.setColor(0.08, 0.08, 0.11); love.graphics.rectangle("fill", px, py, CELL, CELL)
            local c = st[gy * GRID + gx + 1]
            love.graphics.setColor(1, 1, 1)
            drawTile(c.maskSet, c.maskX, c.maskY, px, py, CELL)
            drawTile(c.fringeSet, c.fringeX, c.fringeY, px, py, CELL)
            if c.block ~= 0 then
                love.graphics.setColor(1, 0.2, 0.2, 0.85)
                love.graphics.rectangle("line", px + 1, py + 1, CELL - 2, CELL - 2)
                love.graphics.line(px + 2, py + 2, px + CELL - 2, py + CELL - 2)
            end
            love.graphics.setColor(0.3, 0.3, 0.4); love.graphics.rectangle("line", px, py, CELL, CELL)
            if gx == self.cur.originX and gy == self.cur.originY then
                love.graphics.setColor(1, 0.9, 0.2)
                love.graphics.print("O", px + 2, py + 2)
            end
        end
    end

    -- nomes dos itens (ferramenta/drop)
    love.graphics.setColor(0.7, 0.9, 0.7)
    love.graphics.print(ItemDB.name(W.num(self.fTool, 0)), 20, 236)
    love.graphics.print(ItemDB.name(W.num(self.fDrop, 0)), 20, 296)
    love.graphics.setColor(1, 1, 1)

    -- painel do tileset
    love.graphics.print(("Tileset %d/%d"):format(self.tilesetNum, self.maxTileset), TSX + 32, TSY - 32)
    love.graphics.setColor(0.05, 0.05, 0.07); love.graphics.rectangle("fill", TSX, TSY, TSW, TSH)
    local ts = Tileset.get(self.tilesetNum)
    if ts then
        love.graphics.setScissor(TSX, TSY, TSW, TSH)
        Tileset.useKey(ts); love.graphics.setColor(1, 1, 1)
        love.graphics.draw(ts.image, TSX - self.palScrollX, TSY - self.palScroll)
        Tileset.clear()
        love.graphics.setColor(1, 1, 0, 0.9)
        love.graphics.rectangle("line", TSX + self.tilesel.x * TILE - self.palScrollX,
            TSY + self.tilesel.y * TILE - self.palScroll, self.tilesel.w * TILE, self.tilesel.h * TILE)
        love.graphics.setScissor()
    end
    love.graphics.setColor(0.3, 0.4, 0.7); love.graphics.rectangle("line", TSX, TSY, TSW, TSH)
    love.graphics.setColor(0.6, 0.6, 0.75)
    love.graphics.print("Arraste p/ multi-tile  |  roda rola (Shift=lado)", TSX, TSY + TSH + 8)
    love.graphics.setColor(1, 1, 1)

    Picker.draw()
end

function ResourceEditor:mousepressed(x, y, btn)
    if self:inTileset(x, y) and btn == 1 then
        self:tilesetSel(x, y, true); self.palSelecting = true; return
    end
    if self:inCanvas(x, y) then
        local cx, cy = self:canvasCell(x, y)
        if btn == 2 then self:eraseCell(cx, cy) else self:paintCell(cx, cy) end
        self.painting = (btn == 1)
        return
    end
    if self.ui then self.ui:mousepressed(x, y, btn) end
end

function ResourceEditor:mousemoved(x, y, _, _)
    if self.palSelecting then self:tilesetSel(x, y, false) end
    if self.painting and self:inCanvas(x, y) then
        local cx, cy = self:canvasCell(x, y); self:paintCell(cx, cy)
    end
end

function ResourceEditor:mousereleased(_, _, _)
    self.palSelecting = false; self.painting = false
end

function ResourceEditor:wheelmoved(_, dy)
    if love.keyboard.isDown("lshift", "rshift") then
        self.palScrollX = self.palScrollX - dy * TILE * 2
    else
        self.palScroll = self.palScroll - dy * TILE * 2
    end
    self:clampPalScroll()
end

function ResourceEditor:textinput(t) if self.ui then self.ui:textinput(t) end end
function ResourceEditor:keypressed(key) if self.ui then return self.ui:keypressed(key) end end

return ResourceEditor
