-- Janela de troca P2P. Sua oferta (clique remove) + oferta do parceiro + seu
-- inventário (clique adiciona). Botões Confirmar/Cancelar. ESC cancela.

local ItemGfx = require("src.itemgfx")
local ItemDB = require("src.itemdb")
local Skin = require("src.skin")

local Trade = {}
Trade.__index = Trade

local ROW = 26
local CELL = 36

function Trade.new(api, inv)
    local self = setmetatable({}, Trade)
    self.api = api  -- { add=fn(invSlot0,amt), remove=fn(offerSlot0), confirm=fn(), cancel=fn() }
    self.inv = inv
    self.visible = false
    self.partner = ""
    self.mine = {}   -- { num, value }
    self.theirs = {}
    self.myOK = false
    self.theirOK = false
    self.req = nil   -- { idx, name } pedido recebido
    return self
end

function Trade:open(partner)
    self.partner = partner
    self.mine, self.theirs = {}, {}
    self.myOK, self.theirOK = false, false
    self.visible = true
end

function Trade:update(mine, theirs, myOK, theirOK)
    self.mine, self.theirs, self.myOK, self.theirOK = mine, theirs, myOK, theirOK
end

function Trade:close()
    self.visible = false
    self.mine, self.theirs = {}, {}
end

function Trade:layout()
    local w, h = love.graphics.getDimensions()
    self.w, self.h = 680, 460
    self.x = math.floor((w - self.w) / 2)
    self.y = math.floor((h - self.h) / 2)
    self.mineX = self.x + 16
    self.theirX = self.x + 350
    self.offerY = self.y + 60
    self.invY = self.y + 250
end

function Trade:offerAt(mx, my)
    for i = 1, #self.mine do
        local ry = self.offerY + (i - 1) * ROW
        if mx >= self.mineX and mx < self.mineX + 300 and my >= ry and my < ry + ROW - 2 then return i end
    end
    return nil
end

function Trade:invAt(mx, my)
    for i = 1, 35 do
        local cx = self.mineX + ((i - 1) % 7) * CELL
        local cy = self.invY + 18 + math.floor((i - 1) / 7) * CELL
        if mx >= cx and mx < cx + CELL - 3 and my >= cy and my < cy + CELL - 3 then return i end
    end
    return nil
end

function Trade:btnConfirm(mx, my) return mx >= self.x + 40 and mx < self.x + 180 and my >= self.y + self.h - 40 and my < self.y + self.h - 12 end
function Trade:btnCancel(mx, my) return mx >= self.x + 220 and mx < self.x + 360 and my >= self.y + self.h - 40 and my < self.y + self.h - 12 end

function Trade:inside(mx, my)
    return mx >= self.x and mx < self.x + self.w and my >= self.y and my < self.y + self.h
end

function Trade:mousepressed(mx, my, btn)
    if not self.visible then return false end
    if not self:inside(mx, my) then return true end -- não fecha por fora (evita cancelar sem querer)
    if btn ~= 1 then return true end
    if self:btnConfirm(mx, my) then self.api.confirm(); return true end
    if self:btnCancel(mx, my) then self.api.cancel(); return true end
    local o = self:offerAt(mx, my)
    if o then self.api.remove(o - 1); return true end
    local i = self:invAt(mx, my)
    if i then
        local it = self.inv.slots[i]
        if it and it.num and it.num > 0 then self.api.add(i - 1, 0) end
        return true
    end
    return true
end

local function drawOffer(list, x, y)
    for i, it in ipairs(list) do
        local ry = y + (i - 1) * ROW
        love.graphics.setColor(0.15, 0.15, 0.2)
        love.graphics.rectangle("fill", x, ry, 300, ROW - 2)
        ItemGfx.draw(it.num, x + 1, ry, 0.7)
        love.graphics.setColor(1, 1, 1)
        local q = (it.value and it.value > 1) and (" x" .. it.value) or ""
        love.graphics.print(ItemDB.name(it.num) .. q, x + 30, ry + 4)
    end
end

function Trade:draw()
    if not self.visible then return end
    self:layout()
    love.graphics.setColor(0, 0, 0, 0.6); love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
    Skin.panel(self.x, self.y, self.w, self.h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Troca com " .. self.partner, self.x + 16, self.y + 14)
    love.graphics.setColor(self.myOK and 0.4 or 0.7, self.myOK and 1 or 0.7, 0.5)
    love.graphics.print("Você " .. (self.myOK and "[CONFIRMOU]" or ""), self.mineX, self.y + 40)
    love.graphics.setColor(self.theirOK and 0.4 or 0.7, self.theirOK and 1 or 0.7, 0.5)
    love.graphics.print(self.partner .. " " .. (self.theirOK and "[CONFIRMOU]" or ""), self.theirX, self.y + 40)
    love.graphics.setColor(1, 1, 1)

    drawOffer(self.mine, self.mineX, self.offerY)
    drawOffer(self.theirs, self.theirX, self.offerY)

    -- seu inventário p/ adicionar
    love.graphics.setColor(0.8, 0.8, 0.6); love.graphics.print("Seu inventário (clique p/ ofertar):", self.mineX, self.invY)
    love.graphics.setColor(1, 1, 1)
    for i = 1, 35 do
        local cx = self.mineX + ((i - 1) % 7) * CELL
        local cy = self.invY + 18 + math.floor((i - 1) / 7) * CELL
        love.graphics.setColor(0.14, 0.14, 0.2); love.graphics.rectangle("fill", cx, cy, CELL - 3, CELL - 3)
        love.graphics.setColor(0.4, 0.4, 0.5); love.graphics.rectangle("line", cx, cy, CELL - 3, CELL - 3)
        local it = self.inv.slots[i]
        if it and it.num and it.num > 0 then
            ItemGfx.draw(it.num, cx + 1, cy + 1, (CELL - 6) / 32)
            if it.value and it.value > 1 then
                love.graphics.setColor(1, 1, 0.6); love.graphics.print(tostring(it.value), cx + CELL - 16, cy + CELL - 15)
            end
        end
    end

    -- botões
    love.graphics.setColor(0.2, 0.5, 0.25); love.graphics.rectangle("fill", self.x + 40, self.y + self.h - 40, 140, 28, 4, 4)
    love.graphics.setColor(0.5, 0.25, 0.25); love.graphics.rectangle("fill", self.x + 220, self.y + self.h - 40, 140, 28, 4, 4)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Confirmar", self.x + 80, self.y + self.h - 34)
    love.graphics.print("Cancelar", self.x + 262, self.y + self.h - 34)
end

return Trade
