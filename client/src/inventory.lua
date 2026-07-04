-- HUD de inventário (~picInventory do frmMain). Grade de slots com ícone +
-- quantidade. A interação (clique/drag) é orquestrada pelo main.lua; este módulo
-- só desenha e faz hit-testing.

local ItemGfx = require("src.itemgfx")
local Skin = require("src.skin")

local COLS, ROWS = 7, 5 -- 35 slots (= MaxInv no servidor)
local CELL = 44

local Inventory = {}
Inventory.__index = Inventory

function Inventory.new()
    local self = setmetatable({}, Inventory)
    self.slots = {}     -- [1..24] = { num, value }
    self.visible = false
    return self
end

function Inventory:setAll(list) self.slots = list end
function Inventory:setSlot(idx1, num, value) self.slots[idx1] = { num = num, value = value } end
function Inventory:toggle() self.visible = not self.visible end

function Inventory:layout()
    local w, h = love.graphics.getDimensions()
    self.w = COLS * CELL + 20
    self.h = ROWS * CELL + 46
    self.x = w - self.w - 16
    self.y = h - self.h - 96
end

function Inventory:cellPos(i)
    return self.x + 10 + ((i - 1) % COLS) * CELL,
           self.y + 38 + math.floor((i - 1) / COLS) * CELL
end

-- índice 1-based do slot sob o cursor, ou nil
function Inventory:hitSlot(mx, my)
    if not self.visible then return nil end
    self:layout()
    for i = 1, COLS * ROWS do
        local cx, cy = self:cellPos(i)
        if mx >= cx and mx < cx + CELL - 4 and my >= cy and my < cy + CELL - 4 then return i end
    end
    return nil
end

-- { num, value } do slot i, ou nil se vazio
function Inventory:itemAt(i)
    local s = self.slots[i]
    if s and s.num and s.num > 0 then return s end
    return nil
end

-- o cursor está sobre o painel? (para consumir cliques no fundo)
function Inventory:inside(mx, my)
    if not self.visible then return false end
    self:layout()
    return mx >= self.x and mx < self.x + self.w and my >= self.y and my < self.y + self.h
end

-- drag = { src, slot, num } do item sendo arrastado (esconde no slot de origem)
function Inventory:draw(drag)
    if not self.visible then return end
    self:layout()
    Skin.panel(self.x, self.y, self.w, self.h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Inventário  (I fecha · arraste p/ mover/equipar · dir. larga)", self.x + 10, self.y + 12)

    for i = 1, COLS * ROWS do
        local cx, cy = self:cellPos(i)
        love.graphics.setColor(0.14, 0.14, 0.2)
        love.graphics.rectangle("fill", cx, cy, CELL - 4, CELL - 4)
        love.graphics.setColor(0.4, 0.4, 0.5)
        love.graphics.rectangle("line", cx, cy, CELL - 4, CELL - 4)
        local s = self.slots[i]
        local hidden = drag and drag.src == "inv" and drag.slot == i
        if s and s.num and s.num > 0 and not hidden then
            if not ItemGfx.draw(s.num, cx + 4, cy + 4, 1) then
                love.graphics.setColor(0.6, 0.55, 0.3)
                love.graphics.rectangle("fill", cx + 6, cy + 6, CELL - 16, CELL - 16)
                love.graphics.setColor(0, 0, 0)
                love.graphics.print(s.num, cx + 8, cy + 9)
            end
            if s.value and s.value > 1 then
                love.graphics.setColor(0, 0, 0, 0.7)
                love.graphics.rectangle("fill", cx + CELL - 22, cy + CELL - 20, 18, 14)
                love.graphics.setColor(1, 1, 0.6)
                love.graphics.print(tostring(s.value), cx + CELL - 20, cy + CELL - 21)
            end
        end
    end
    love.graphics.setColor(1, 1, 1)
    -- tooltip do item sob o mouse (some enquanto arrasta)
    if not drag then
        local mx, my = love.mouse.getPosition()
        local hi = self:hitSlot(mx, my)
        local hs = hi and self:itemAt(hi)
        if hs then
            local text = require("src.tipinfo").item(hs.num)
            if text then require("src.widgets").tooltip(text, mx, my) end
        end
    end
end

return Inventory
