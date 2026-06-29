-- Janela de loja (~frmMain picShop). Esquerda: itens à venda (clique compra).
-- Direita: seu inventário (clique vende pelo BuyRate da loja). Abre ao falar com
-- um NPC lojista; ESC ou clicar fora fecha.

local ItemGfx = require("src.itemgfx")
local ItemDB = require("src.itemdb")
local Skin = require("src.skin")

local Shop = {}
Shop.__index = Shop

local ROW = 34
local CELL = 40

function Shop.new(api, inv)
    local self = setmetatable({}, Shop)
    self.api = api  -- { buy = fn(tradeSlot0), sell = fn(invSlot0), close = fn() }
    self.inv = inv  -- HUD de inventário (lê .slots p/ a aba vender)
    self.visible = false
    self.name = ""
    self.buyRate = 100
    self.trades = {} -- lista de { item, itemValue, costItem, costValue } não-vazios
    return self
end

function Shop:open(num, name, buyRate, trades)
    self.name = name
    self.buyRate = buyRate
    self.trades = {}
    for _, t in ipairs(trades) do
        if t.item and t.item > 0 then self.trades[#self.trades + 1] = t end
    end
    self.visible = true
end

function Shop:close()
    if self.visible then
        self.visible = false
        self.api.close()
    end
end

function Shop:layout()
    local w, h = love.graphics.getDimensions()
    self.w, self.h = 660, 440
    self.x = math.floor((w - self.w) / 2)
    self.y = math.floor((h - self.h) / 2)
    self.buyX = self.x + 16
    self.sellX = self.x + 360
    self.listY = self.y + 70
end

-- linha de compra sob o cursor (1-based) ou nil
function Shop:buyAt(mx, my)
    for i = 1, #self.trades do
        local ry = self.listY + (i - 1) * ROW
        if mx >= self.buyX and mx < self.buyX + 320 and my >= ry and my < ry + ROW - 2 then return i end
    end
    return nil
end

-- slot do inventário (aba vender) sob o cursor (1-based) ou nil
function Shop:sellAt(mx, my)
    for i = 1, 35 do
        local cx = self.sellX + ((i - 1) % 7) * CELL
        local cy = self.listY + math.floor((i - 1) / 7) * CELL
        if mx >= cx and mx < cx + CELL - 4 and my >= cy and my < cy + CELL - 4 then return i end
    end
    return nil
end

function Shop:inside(mx, my)
    return mx >= self.x and mx < self.x + self.w and my >= self.y and my < self.y + self.h
end

function Shop:mousepressed(mx, my, btn)
    if not self.visible then return false end
    if not self:inside(mx, my) then self:close(); return true end
    if btn ~= 1 then return true end
    local b = self:buyAt(mx, my)
    if b then self.api.buy(b - 1); return true end
    local s = self:sellAt(mx, my)
    if s then
        local it = self.inv.slots[s]
        if it and it.num and it.num > 0 then self.api.sell(s - 1) end
        return true
    end
    return true
end

function Shop:draw()
    if not self.visible then return end
    self:layout()
    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
    Skin.panel(self.x, self.y, self.w, self.h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print(("%s   (paga %d%% ao vender)"):format(self.name, self.buyRate), self.x + 16, self.y + 16)
    love.graphics.setColor(0.7, 0.9, 1); love.graphics.print("COMPRAR", self.buyX, self.y + 46)
    love.graphics.setColor(1, 0.85, 0.5); love.graphics.print("VENDER (seu inventário)", self.sellX, self.y + 46)
    love.graphics.setColor(0.6, 0.6, 0.7); love.graphics.print("ESC fecha", self.x + self.w - 80, self.y + 16)

    local mx, my = love.mouse.getPosition()
    -- coluna comprar
    for i, t in ipairs(self.trades) do
        local ry = self.listY + (i - 1) * ROW
        local hov = mx >= self.buyX and mx < self.buyX + 320 and my >= ry and my < ry + ROW - 2
        love.graphics.setColor(hov and 0.25 or 0.15, hov and 0.3 or 0.15, hov and 0.4 or 0.2)
        love.graphics.rectangle("fill", self.buyX, ry, 320, ROW - 2)
        ItemGfx.draw(t.item, self.buyX + 2, ry + 1, 0.9)
        love.graphics.setColor(1, 1, 1)
        local qty = (t.itemValue and t.itemValue > 1) and (" x" .. t.itemValue) or ""
        love.graphics.print(ItemDB.name(t.item) .. qty, self.buyX + 36, ry + 2)
        love.graphics.setColor(1, 0.9, 0.5)
        love.graphics.print(("%d %s"):format(t.costValue, ItemDB.name(t.costItem)), self.buyX + 36, ry + 16)
        love.graphics.setColor(1, 1, 1)
    end
    if #self.trades == 0 then
        love.graphics.setColor(0.6, 0.6, 0.6); love.graphics.print("(loja vazia)", self.buyX, self.listY)
        love.graphics.setColor(1, 1, 1)
    end

    -- grade vender (inventário)
    for i = 1, 35 do
        local cx = self.sellX + ((i - 1) % 7) * CELL
        local cy = self.listY + math.floor((i - 1) / 7) * CELL
        love.graphics.setColor(0.14, 0.14, 0.2)
        love.graphics.rectangle("fill", cx, cy, CELL - 4, CELL - 4)
        love.graphics.setColor(0.4, 0.4, 0.5)
        love.graphics.rectangle("line", cx, cy, CELL - 4, CELL - 4)
        local it = self.inv.slots[i]
        if it and it.num and it.num > 0 then
            ItemGfx.draw(it.num, cx + 2, cy + 2, 0.9)
            if it.value and it.value > 1 then
                love.graphics.setColor(1, 1, 0.6)
                love.graphics.print(tostring(it.value), cx + CELL - 18, cy + CELL - 18)
            end
        end
    end
    -- tooltip de preço de venda do slot sob o cursor
    local s = self:sellAt(mx, my)
    if s then
        local it = self.inv.slots[s]
        if it and it.num and it.num > 0 then
            local unit = math.floor(ItemDB.price(it.num) * self.buyRate / 100)
            love.graphics.setColor(1, 1, 0.7)
            love.graphics.print(("Vender %s: +%d cada"):format(ItemDB.name(it.num), unit), self.sellX, self.y + self.h - 30)
            love.graphics.setColor(1, 1, 1)
        end
    end
    love.graphics.setColor(1, 1, 1)
end

return Shop
