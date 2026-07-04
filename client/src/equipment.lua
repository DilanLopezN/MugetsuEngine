-- HUD de equipamento (~picCharacter do frmMain). 4 slots (Arma, Armadura,
-- Capacete, Escudo na ordem do enum do servidor) + stats com pontos alocáveis.
-- Fica ACIMA do HUD de inventário (alinhado a ele). Interação (drag/desequipar)
-- é orquestrada pelo main.lua; aqui só desenho + hit-testing.

local ItemGfx = require("src.itemgfx")
local Skin = require("src.skin")

local SLOTS = 4
local CELL = 44

local Eq = {}
Eq.__index = Eq

-- ordem ENUM do servidor: Weapon(0) Armor(1) Helmet(2) Shield(3)
Eq.NAMES = { "Arma", "Armadura", "Capacete", "Escudo" }
-- 6-9 são pseudo-stats: pontos DIRETO em HP/EA/refinamento/EAR
-- (servidor 5, 6, 7 e 8); Ref decide colisões de domínio
Eq.STAT_NAMES = { "For", "End", "Int", "Agi", "Von", "HP+", "EA+", "Ref", "EAR+" }
Eq.NSTATS = 9

function Eq.new(api, inv)
    local self = setmetatable({}, Eq)
    self.api = api  -- { useStatPoint = fn(statNum0) }  (desequip/equip via drag no main)
    self.inv = inv  -- HUD de inventário, p/ alinhar acima dele
    self.slots = { 0, 0, 0, 0 } -- [1..4] = item num (ordem enum)
    self.stats = { 0, 0, 0, 0, 0, 0, 0, 0, 0 }
    self.points = 0
    self.visible = false
    return self
end

function Eq:toggle() self.visible = not self.visible end

function Eq:layout()
    self.inv:layout() -- garante geometria atual do inventário
    self.w = self.inv.w
    self.x = self.inv.x
    self.h = 184 -- 4 linhas de stats (5 atributos + HP/EA/Ref/EAR + pontos)
    self.y = self.inv.y - self.h - 10 -- logo acima do inventário
    self.statY = self.y + 88
end

-- slots de equipamento: 4 horizontais
function Eq:cellPos(i)
    return self.x + 10 + (i - 1) * CELL, self.y + 26
end

function Eq:hitSlot(mx, my)
    if not self.visible then return nil end
    self:layout()
    for i = 1, SLOTS do
        local cx, cy = self:cellPos(i)
        if mx >= cx and mx < cx + CELL - 4 and my >= cy and my < cy + CELL - 4 then return i end
    end
    return nil
end

function Eq:itemAt(i)
    local n = self.slots[i]
    if n and n > 0 then return n end
    return nil
end

-- células de stat: 3 colunas x 2 linhas
function Eq:statCellPos(i)
    local col = (i - 1) % 3
    local row = math.floor((i - 1) / 3)
    local cw = (self.w - 20) / 3
    return self.x + 10 + col * cw, self.statY + row * 22, cw
end

-- índice 1-9 do stat sob o cursor (envia stat-1 ao servidor; 9=EAR), ou nil
function Eq:statAt(mx, my)
    if not self.visible then return nil end
    self:layout()
    for i = 1, Eq.NSTATS do
        local sx, sy, cw = self:statCellPos(i)
        if mx >= sx and mx < sx + cw and my >= sy and my < sy + 20 then return i end
    end
    return nil
end

function Eq:inside(mx, my)
    if not self.visible then return false end
    self:layout()
    return mx >= self.x and mx < self.x + self.w and my >= self.y and my < self.y + self.h
end

function Eq:draw(drag)
    if not self.visible then return end
    self:layout()
    Skin.panel(self.x, self.y, self.w, self.h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Equipamento  (E fecha · arraste p/ desequipar)", self.x + 10, self.y + 6)

    for i = 1, SLOTS do
        local cx, cy = self:cellPos(i)
        love.graphics.setColor(0.16, 0.14, 0.22)
        love.graphics.rectangle("fill", cx, cy, CELL - 4, CELL - 4)
        love.graphics.setColor(0.45, 0.4, 0.6)
        love.graphics.rectangle("line", cx, cy, CELL - 4, CELL - 4)
        local num = self.slots[i]
        local hidden = drag and drag.src == "eq" and drag.slot == i
        if num and num > 0 and not hidden then
            if not ItemGfx.draw(num, cx + 4, cy + 4, 1) then
                love.graphics.setColor(0.6, 0.55, 0.3)
                love.graphics.rectangle("fill", cx + 6, cy + 6, CELL - 16, CELL - 16)
                love.graphics.setColor(0, 0, 0)
                love.graphics.print(num, cx + 8, cy + 9)
            end
        end
        love.graphics.setColor(0.55, 0.55, 0.6)
        love.graphics.printf(Eq.NAMES[i], cx - 4, cy + CELL - 2, CELL + 4, "center")
    end

    -- stats (3 col x 4 linhas) + pontos; HP+/EA+/EAR+ = pontos alocados direto no vital
    for i = 1, Eq.NSTATS do
        local sx, sy, cw = self:statCellPos(i)
        local has = self.points > 0
        love.graphics.setColor(0.8, 0.8, 0.85)
        love.graphics.print(Eq.STAT_NAMES[i] .. ": " .. tostring(self.stats[i] or 0), sx, sy)
        if has then
            love.graphics.setColor(0.4, 0.9, 0.4)
            love.graphics.print("[+]", sx + cw - 28, sy)
        end
    end
    -- pontos (célula livre após EAR)
    local px, py = self:statCellPos(10)
    love.graphics.setColor(self.points > 0 and 0.9 or 0.55, 0.9, 0.4)
    love.graphics.print("Pontos: " .. tostring(self.points), px, py)
    love.graphics.setColor(1, 1, 1)
    -- tooltip: item equipado ou explicação do stat sob o mouse
    if not drag then
        local mx, my = love.mouse.getPosition()
        local hi = self:hitSlot(mx, my)
        local text
        if hi and self.slots[hi] and self.slots[hi] > 0 then
            text = require("src.tipinfo").item(self.slots[hi])
        else
            local st = self:statAt(mx, my)
            if st then text = require("src.tipinfo").stat(st) end
        end
        if text then require("src.widgets").tooltip(text, mx, my) end
    end
end

return Eq
