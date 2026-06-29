-- Janela de banco (~frmMain picBank). Esquerda: 99 slots do banco (clique retira).
-- Direita: seu inventário (clique deposita). Abre ao interagir num tile de banco;
-- ESC/clique-fora fecha. Clique = stack inteiro; clique-direito = 1 unidade.

local ItemGfx = require("src.itemgfx")
local ItemDB = require("src.itemdb")
local Skin = require("src.skin")

local Bank = {}
Bank.__index = Bank

local CELL = 34
local BCOLS, BROWS = 9, 11 -- 99 slots
local ICOLS, IROWS = 7, 5  -- 35 (inventário)

function Bank.new(api, inv)
    local self = setmetatable({}, Bank)
    self.api = api  -- { deposit = fn(invSlot0, amount), withdraw = fn(bankSlot0, amount), close = fn() }
    self.inv = inv  -- HUD de inventário
    self.visible = false
    self.slots = {} -- [1..99] = { num, value }
    return self
end

function Bank:setAll(list) self.slots = list end

function Bank:close()
    if self.visible then
        self.visible = false
        self.api.close()
    end
end

function Bank:layout()
    local w, h = love.graphics.getDimensions()
    self.w, self.h = 720, 470
    self.x = math.floor((w - self.w) / 2)
    self.y = math.floor((h - self.h) / 2)
    self.bankX = self.x + 16
    self.invX = self.x + 16 + BCOLS * CELL + 30
    self.gridY = self.y + 60
end

function Bank:bankAt(mx, my)
    for i = 1, BCOLS * BROWS do
        local cx = self.bankX + ((i - 1) % BCOLS) * CELL
        local cy = self.gridY + math.floor((i - 1) / BCOLS) * CELL
        if mx >= cx and mx < cx + CELL - 3 and my >= cy and my < cy + CELL - 3 then return i end
    end
    return nil
end

function Bank:invAt(mx, my)
    for i = 1, ICOLS * IROWS do
        local cx = self.invX + ((i - 1) % ICOLS) * CELL
        local cy = self.gridY + math.floor((i - 1) / ICOLS) * CELL
        if mx >= cx and mx < cx + CELL - 3 and my >= cy and my < cy + CELL - 3 then return i end
    end
    return nil
end

function Bank:inside(mx, my)
    return mx >= self.x and mx < self.x + self.w and my >= self.y and my < self.y + self.h
end

function Bank:mousepressed(mx, my, btn)
    if not self.visible then return false end
    if not self:inside(mx, my) then self:close(); return true end
    local amount = (btn == 2) and 1 or 0 -- 0 = stack inteiro; dir. = 1
    local bs = self:bankAt(mx, my)
    if bs then
        local it = self.slots[bs]
        if it and it.num and it.num > 0 then self.api.withdraw(bs - 1, amount) end
        return true
    end
    local is = self:invAt(mx, my)
    if is then
        local it = self.inv.slots[is]
        if it and it.num and it.num > 0 then self.api.deposit(is - 1, amount) end
        return true
    end
    return true
end

local function drawGrid(slots, x, y, cols, rows)
    for i = 1, cols * rows do
        local cx = x + ((i - 1) % cols) * CELL
        local cy = y + math.floor((i - 1) / cols) * CELL
        love.graphics.setColor(0.14, 0.14, 0.2)
        love.graphics.rectangle("fill", cx, cy, CELL - 3, CELL - 3)
        love.graphics.setColor(0.38, 0.38, 0.5)
        love.graphics.rectangle("line", cx, cy, CELL - 3, CELL - 3)
        local it = slots[i]
        if it and it.num and it.num > 0 then
            ItemGfx.draw(it.num, cx + 1, cy + 1, (CELL - 6) / 32)
            if it.value and it.value > 1 then
                love.graphics.setColor(1, 1, 0.6)
                love.graphics.print(tostring(it.value), cx + CELL - 16, cy + CELL - 15)
            end
        end
    end
    love.graphics.setColor(1, 1, 1)
end

function Bank:draw()
    if not self.visible then return end
    self:layout()
    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
    Skin.panel(self.x, self.y, self.w, self.h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("BANCO", self.x + 16, self.y + 16)
    love.graphics.setColor(0.7, 0.9, 1); love.graphics.print("Banco (clique retira)", self.bankX, self.y + 42)
    love.graphics.setColor(1, 0.85, 0.5); love.graphics.print("Inventário (clique deposita)", self.invX, self.y + 42)
    love.graphics.setColor(0.6, 0.6, 0.7); love.graphics.print("ESC fecha · dir.=1", self.x + self.w - 150, self.y + 16)

    drawGrid(self.slots, self.bankX, self.gridY, BCOLS, BROWS)
    drawGrid(self.inv.slots, self.invX, self.gridY, ICOLS, IROWS)

    -- tooltip do slot sob o cursor
    local mx, my = love.mouse.getPosition()
    local bs, is = self:bankAt(mx, my), self:invAt(mx, my)
    local it = (bs and self.slots[bs]) or (is and self.inv.slots[is])
    if it and it.num and it.num > 0 then
        love.graphics.setColor(1, 1, 0.8)
        love.graphics.print(ItemDB.name(it.num), self.bankX, self.y + self.h - 26)
        love.graphics.setColor(1, 1, 1)
    end
end

return Bank
