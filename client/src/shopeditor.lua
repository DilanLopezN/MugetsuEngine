-- Editor de Loja (fiel ao frmEditor_Shop do VB6): lista 1..255 + Nome + BuyRate
-- + tabela de trades (Item / Qtd / Item-custo / Preço). Espelha os outros editores.

local W = require("src.widgets")
local ItemDB = require("src.itemdb")
local Picker = require("src.picker")

local MAX = 255
local MAXTRADES = 30 -- = MaxTrades no servidor (DEVE bater senão dessincroniza a leitura)
local LW = 230
local ROW = 22

local ShopEditor = {}
ShopEditor.__index = ShopEditor

-- (de)serialização — MESMA ordem do servidor (writeShopDef/readShopDef)
function ShopEditor.readDef(b)
    local d = { trades = {} }
    d.num = b:readInt32(); d.name = b:readString(); d.buyRate = b:readInt32()
    for i = 1, MAXTRADES do
        d.trades[i] = { item = b:readInt32(), itemValue = b:readInt32(), costItem = b:readInt32(), costValue = b:readInt32() }
    end
    return d
end

function ShopEditor.writeDef(b, d)
    b:writeInt32(d.num); b:writeString(d.name or ""); b:writeInt32(d.buyRate or 0)
    for i = 1, MAXTRADES do
        local t = (d.trades and d.trades[i]) or {}
        b:writeInt32(t.item or 0); b:writeInt32(t.itemValue or 0); b:writeInt32(t.costItem or 0); b:writeInt32(t.costValue or 0)
    end
end

function ShopEditor.new(api)
    local self = setmetatable({}, ShopEditor)
    self.api = api      -- { saveShop = fn(def) }
    self.defs = {}
    self.selected = 1
    self.scroll = 0
    self.loaded = false
    self.dirty = false
    self.status = "Carregando catálogo..."
    return self
end

function ShopEditor:onDefs(b)
    local n = b:readInt32()
    self.defs = {}
    for _ = 1, n do
        local d = ShopEditor.readDef(b)
        self.defs[d.num] = d
    end
    self.loaded = true
    self:select(self.selected)
    self.status = "Catálogo carregado."
end

function ShopEditor:select(num)
    self.selected = math.max(1, math.min(MAX, num))
    self:buildUI()
end

function ShopEditor:buildUI()
    local d = self.defs[self.selected] or { num = self.selected, trades = {} }
    self.dirty = false
    local ui = W.newManager(); self.ui = ui
    local x1 = LW + 30

    ui:button(x1 + 230, 8, 30, 24, "<<", function() self:select(self.selected - 1) end)
    ui:button(x1 + 264, 8, 30, 24, ">>", function() self:select(self.selected + 1) end)
    self.fName = ui:field(x1, 64, 280, 24, "Nome", d.name or "")
    self.fBuyRate = ui:field(x1 + 300, 64, 90, 24, "Paga % ao comprar", d.buyRate or 0, true)

    -- trades em colunas de 10 (MAXTRADES=30 -> 3 colunas)
    self.tr = {}
    local yBase = 150
    for i = 1, MAXTRADES do
        local col = math.floor((i - 1) / 10)
        local row = (i - 1) % 10
        local x = x1 + col * 380
        local y = yBase + row * 44
        local t = (d.trades and d.trades[i]) or {}
        self.tr[i] = {
            item = ui:field(x + 18, y, 44, 20, nil, t.item or 0, true),
            qty = ui:field(x + 90, y, 40, 20, nil, t.itemValue or 0, true),
            citem = ui:field(x + 136, y, 44, 20, nil, t.costItem or 0, true),
            cval = ui:field(x + 208, y, 54, 20, nil, t.costValue or 0, true),
        }
        ui:button(x + 64, y, 22, 20, "...", (function(field)
            return function() Picker.openItems(function(n) field.value = tostring(n) end) end
        end)(self.tr[i].item))
        ui:button(x + 182, y, 22, 20, "...", (function(field)
            return function() Picker.openItems(function(n) field.value = tostring(n) end) end
        end)(self.tr[i].citem))
    end

    ui:button(x1, 660, 120, 30, "SALVAR", function() self:save() end)
    ui:button(x1 + 134, 660, 130, 30, "Limpar/Deletar", function() self:clearShop() end)
end

function ShopEditor:gather()
    local trades = {}
    for i = 1, MAXTRADES do
        local r = self.tr[i]
        trades[i] = { item = W.num(r.item, 0), itemValue = W.num(r.qty, 0), costItem = W.num(r.citem, 0), costValue = W.num(r.cval, 0) }
    end
    return { num = self.selected, name = self.fName.value, buyRate = W.num(self.fBuyRate, 0), trades = trades }
end

function ShopEditor:save()
    local d = self:gather()
    self.defs[self.selected] = d
    self.api.saveShop(d)
    self.dirty = false
    self.status = ("Loja %d (%s) salva!"):format(d.num, d.name)
end

function ShopEditor:clearShop()
    self.defs[self.selected] = { num = self.selected, name = "", trades = {} }
    self.api.saveShop({ num = self.selected, name = "", trades = {} })
    self:buildUI()
    self.status = ("Loja %d limpa."):format(self.selected)
end

----------------------------------------------------------------------
function ShopEditor:inList(mx) return mx < LW end

function ShopEditor:mousepressed(mx, my, btn)
    if self:inList(mx) then
        if btn == 1 and my >= 40 then
            local idx = math.floor((my - 40 + self.scroll) / ROW) + 1
            if idx >= 1 and idx <= MAX then self:select(idx) end
        end
        return
    end
    if self.ui then self.ui:mousepressed(mx, my, btn) end
end

function ShopEditor:wheelmoved(_, dy)
    local mx = love.mouse.getX()
    if self:inList(mx) then
        local _, h = love.graphics.getDimensions()
        local maxScroll = math.max(0, MAX * ROW - (h - 40))
        self.scroll = math.max(0, math.min(self.scroll - dy * ROW * 3, maxScroll))
    end
end

function ShopEditor:textinput(t) if self.ui then self.ui:textinput(t); self.dirty = true end end
function ShopEditor:keypressed(key)
    if self.ui and self.ui.focus then
        self.ui:keypressed(key)
        if key == "backspace" then self.dirty = true end
    end
end

----------------------------------------------------------------------
function ShopEditor:draw()
    local w, h = love.graphics.getDimensions()
    love.graphics.clear(0.1, 0.08, 0.06)

    love.graphics.setColor(0.14, 0.11, 0.09)
    love.graphics.rectangle("fill", 0, 0, LW, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Lojas", 10, 12)
    love.graphics.setScissor(0, 40, LW, h - 40)
    for i = 1, MAX do
        local ry = 40 + (i - 1) * ROW - self.scroll
        if ry > -ROW and ry < h then
            if i == self.selected then
                love.graphics.setColor(0.6, 0.45, 0.2); love.graphics.rectangle("fill", 0, ry, LW, ROW)
            end
            local d = self.defs[i]
            local nm = (d and d.name ~= "" and d.name) or "-"
            love.graphics.setColor(d and d.name ~= "" and 1 or 0.5, 1, 1)
            love.graphics.print(i .. ": " .. nm, 8, ry + 3)
        end
    end
    love.graphics.setScissor()
    love.graphics.setColor(1, 1, 1)

    if not self.loaded then love.graphics.print(self.status, LW + 30, 60); return end

    local x1 = LW + 30
    love.graphics.print("EDITOR DE LOJA  —  #" .. self.selected, x1, 12)
    if self.dirty then
        love.graphics.setColor(1, 0.7, 0.3); love.graphics.print("* nao salvo", x1 + 250, 12); love.graphics.setColor(1, 1, 1)
    end

    -- cabeçalhos das colunas de trade
    love.graphics.setColor(0.7, 0.7, 0.8)
    for col = 0, 2 do
        local x = x1 + col * 380
        love.graphics.print("#  Item     Qtd  Pag.Item     Preço", x, 130)
    end
    love.graphics.setColor(1, 1, 1)
    for i = 1, MAXTRADES do
        local col = math.floor((i - 1) / 10)
        local row = (i - 1) % 10
        local x = x1 + col * 380
        local y = 150 + row * 44
        love.graphics.setColor(0.6, 0.6, 0.7)
        love.graphics.print(i .. ":", x, y + 2)
        -- nome do item à venda (do catálogo), abaixo da linha
        local r = self.tr[i]
        local itnum = r and W.num(r.item, 0) or 0
        if itnum > 0 then
            love.graphics.setColor(0.6, 0.8, 1)
            love.graphics.print(ItemDB.name(itnum), x + 18, y + 22)
        end
        local costNum = r and W.num(r.citem, 0) or 0
        if costNum > 0 then
            love.graphics.setColor(0.8, 0.75, 1)
            love.graphics.print(ItemDB.name(costNum), x + 136, y + 22)
        end
        love.graphics.setColor(1, 1, 1)
    end

    self.ui:draw()

    love.graphics.setColor(0.7, 1, 0.7); love.graphics.print(self.status, x1, h - 24)
    love.graphics.setColor(0.6, 0.6, 0.75)
    love.graphics.print("Trade: vende [Item] x[Qtd] cobrando [Pag.Item] x[Preço]  |  vincule a loja a um NPC lojista  |  INSERT/ESC volta", x1, h - 44)
    love.graphics.setColor(1, 1, 1)
    Picker.draw()
end

return ShopEditor
