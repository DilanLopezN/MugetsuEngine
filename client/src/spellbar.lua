-- Hotbar de técnicas inatas/spells (~picHotbar do frmMain). Slots horizontais no rodapé
-- com ícone, tecla (1-0), custo de MP e cooldown visual. Lançar = tecla ou clique.

local SpellGfx = require("src.spellgfx")

local CELL = 44
local KEYS = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0" }
local SPELL_TYPE_RETA = 5

local SpellBar = {}
SpellBar.__index = SpellBar

function SpellBar.new(api)
    local self = setmetatable({}, SpellBar)
    self.api = api      -- { cast = fn(slot0) }
    self.spells = {}    -- [1..n] = { num, name, icon, mpCost, cdTime, type }
    self.cdUntil = {}   -- [i] = love.timer.getTime() em que fica pronto
    return self
end

function SpellBar:setSpells(list)
    self.spells = list
    self.cdUntil = {}
end

-- aperta o slot i (1-based): se não estiver em cooldown, lança e inicia o CD local.
function SpellBar:trigger(i)
    local s = self.spells[i]
    if not s then return false end
    local now = love.timer.getTime()
    local recastable = s.type == SPELL_TYPE_RETA and (s.recastTele or 0) ~= 0
    if self.cdUntil[i] and now < self.cdUntil[i] and not recastable then return false end
    self.cdUntil[i] = now + (s.cdTime or 0) / 1000
    self.api.cast(i - 1) -- servidor usa índice 0-based
    return true
end

function SpellBar:layout()
    local w, h = love.graphics.getDimensions()
    local n = math.max(1, #self.spells)
    self.w = n * CELL
    self.x = math.floor((w - self.w) / 2)
    self.y = h - CELL - 8
end

function SpellBar:slotAt(mx, my)
    if #self.spells == 0 then return nil end
    self:layout()
    for i = 1, #self.spells do
        local cx = self.x + (i - 1) * CELL
        if mx >= cx and mx < cx + CELL - 4 and my >= self.y and my < self.y + CELL - 4 then return i end
    end
    return nil
end

function SpellBar:mousepressed(mx, my, btn)
    if btn ~= 1 then return false end
    local i = self:slotAt(mx, my)
    if i then self:trigger(i); return true end
    return false
end

function SpellBar:draw()
    if #self.spells == 0 then return end
    self:layout()
    local now = love.timer.getTime()
    for i, s in ipairs(self.spells) do
        local cx = self.x + (i - 1) * CELL
        love.graphics.setColor(0, 0, 0, 0.72)
        love.graphics.rectangle("fill", cx, self.y, CELL - 4, CELL - 4, 4, 4)
        love.graphics.setColor(0.4, 0.4, 0.55)
        love.graphics.rectangle("line", cx, self.y, CELL - 4, CELL - 4, 4, 4)
        if s.icon and s.icon > 0 then
            if not SpellGfx.draw(s.icon, cx + 4, self.y + 4, CELL - 12) then
                love.graphics.setColor(0.5, 0.4, 0.7)
                love.graphics.rectangle("fill", cx + 6, self.y + 6, CELL - 16, CELL - 16)
            end
        end
        love.graphics.setColor(1, 1, 0.7)
        love.graphics.print(KEYS[i] or "", cx + 3, self.y + 1)
        if s.mpCost and s.mpCost > 0 then
            love.graphics.setColor(0.5, 0.7, 1)
            love.graphics.print(tostring(s.mpCost), cx + CELL - 22, self.y + CELL - 20)
        end
        local until_ = self.cdUntil[i]
        if until_ and now < until_ then
            local dur = math.max(0.01, (s.cdTime or 1) / 1000)
            local ch = (CELL - 4) * math.min(1, (until_ - now) / dur)
            love.graphics.setColor(0, 0, 0, 0.6)
            love.graphics.rectangle("fill", cx, self.y + (CELL - 4) - ch, CELL - 4, ch)
            love.graphics.setColor(1, 1, 1)
            love.graphics.print(string.format("%.1f", until_ - now), cx + 7, self.y + 13)
        end
    end
    love.graphics.setColor(1, 1, 1)
end

return SpellBar
