-- Janela de Craft do jogador: lista as receitas, mostra ingredientes e um botão
-- "Criar" por receita. O servidor valida materiais/nível e entrega o resultado.

local ItemDB = require("src.itemdb")
local ItemGfx = require("src.itemgfx")
local Skin = require("src.skin")

local Craft = {}
Craft.__index = Craft

local ROW = 56

function Craft.new(api)
    local self = setmetatable({}, Craft)
    self.api = api -- { craft = fn(num) }
    self.list = {} -- receitas válidas, em ordem
    self.visible = false
    self.w, self.h = 380, 420
    return self
end

function Craft:setDefs(map)
    self.list = {}
    for _, d in pairs(map or {}) do
        if d.name and d.name ~= "" and (d.outItem or 0) > 0 then
            self.list[#self.list + 1] = d
        end
    end
    table.sort(self.list, function(a, b) return a.num < b.num end)
end

function Craft:toggle() self.visible = not self.visible end

function Craft:layout()
    local sw, sh = love.graphics.getDimensions()
    self.x = math.floor((sw - self.w) / 2)
    self.y = math.floor((sh - self.h) / 2)
end

-- ingredientes de uma receita como texto "2x Madeira, 1x Pedra"
local function ingText(d)
    local parts = {}
    for _, ig in ipairs(d.ing or {}) do
        if (ig.item or 0) > 0 and (ig.amount or 0) > 0 then
            parts[#parts + 1] = ig.amount .. "x " .. ItemDB.name(ig.item)
        end
    end
    if #parts == 0 then return "(sem ingredientes)" end
    return table.concat(parts, ", ")
end

function Craft:draw()
    if not self.visible then return end
    self:layout()
    local x, y, w, h = self.x, self.y, self.w, self.h
    Skin.panel(x, y, w, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Fabricação (Craft)   —   C/ESC fecha", x + 14, y + 12)

    local ry = y + 44
    for _, d in ipairs(self.list) do
        -- linha da receita
        love.graphics.setColor(0.16, 0.16, 0.2)
        love.graphics.rectangle("fill", x + 10, ry, w - 20, ROW - 8, 4, 4)
        -- ícone do resultado
        love.graphics.setColor(1, 1, 1)
        if not ItemGfx.draw(d.outItem, x + 16, ry + 6, 1) then
            love.graphics.setColor(0.8, 0.7, 0.3)
            love.graphics.rectangle("fill", x + 18, ry + 8, 28, 28)
            love.graphics.setColor(1, 1, 1)
        end
        love.graphics.print((d.outAmount or 1) .. "x " .. ItemDB.name(d.outItem), x + 54, ry + 6)
        love.graphics.setColor(0.75, 0.8, 0.9)
        love.graphics.print(ingText(d), x + 54, ry + 24)
        -- botão criar
        local bx, bw = x + w - 86, 70
        love.graphics.setColor(0.2, 0.5, 0.3)
        love.graphics.rectangle("fill", bx, ry + 10, bw, 26, 4, 4)
        love.graphics.setColor(1, 1, 1)
        love.graphics.rectangle("line", bx, ry + 10, bw, 26, 4, 4)
        love.graphics.print("Criar", bx + 18, ry + 16)
        d._bx, d._by, d._bw, d._bh = bx, ry + 10, bw, 26
        ry = ry + ROW
    end
    love.graphics.setColor(1, 1, 1)
end

function Craft:mousepressed(mx, my, btn)
    if not self.visible or btn ~= 1 then return false end
    for _, d in ipairs(self.list) do
        if d._bx and mx >= d._bx and mx < d._bx + d._bw and my >= d._by and my < d._by + d._bh then
            if self.api.craft then self.api.craft(d.num) end
            return true
        end
    end
    -- clique dentro do painel é consumido (não vaza p/ o mundo)
    return mx >= self.x and mx < self.x + self.w and my >= self.y and my < self.y + self.h
end

return Craft
