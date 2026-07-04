-- Hotbar de 12 slots (~picHotbar do frmMain): guarda ITENS e TÉCNICAS INATAS, persistido
-- no servidor. Teclas 1-9,0,-,= acionam; clique aciona; arrastar um item do
-- inventário atribui; clique-direito limpa. Substitui a antiga spellbar.

local SpellGfx = require("src.spellgfx")
local ItemGfx = require("src.itemgfx")
local SpellDB = require("src.spelldb")

local CELL = 44
local KEYS = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "=" }
local N = 12

-- tipos (== HotbarEmpty/Item/Spell do servidor)
local T_EMPTY, T_ITEM, T_SPELL = 0, 1, 2
local SPELL_TYPE_RETA = 5

local Hotbar = {}
Hotbar.__index = Hotbar

function Hotbar.new(api)
    local self = setmetatable({}, Hotbar)
    self.api = api    -- { use=fn(slot0), assign=fn(slot0,type,num) }
    self.slots = {}   -- [1..12] = { type, num }
    self.cdUntil = {} -- [i] = tempo em que fica pronto (cooldown local de técnica)
    self.spells = {}  -- [spellNum] = dados aprendidos enviados pelo servidor
    for i = 1, N do self.slots[i] = { type = T_EMPTY, num = 0 } end
    return self
end

function Hotbar:setSlots(list)
    for i = 1, N do self.slots[i] = list[i] or { type = T_EMPTY, num = 0 } end
end

function Hotbar:setSpells(list)
    self.spells = {}
    for _, s in ipairs(list or {}) do
        if s.num and s.num > 0 then self.spells[s.num] = s end
    end
end

function Hotbar:trigger(i)
    local s = self.slots[i]
    if not s or s.type == T_EMPTY then return false end
    local now = love.timer.getTime()
    local def = nil
    local recastable = false
    if s.type == T_SPELL then
        def = self.spells[s.num] or SpellDB.get(s.num)
        -- flag "Recast TP" do editor: o aperto passa mesmo em cooldown, para o
        -- servidor teleportar até o projétil em voo
        recastable = def and def.type == SPELL_TYPE_RETA and (def.recastTele or 0) ~= 0
    end
    local onCd = self.cdUntil[i] and now < self.cdUntil[i]
    if onCd and not recastable then return false end
    if s.type == T_SPELL and not onCd then
        -- recast (azul) não gasta cooldown no servidor; só inicia o CD local no cast inicial
        local cd = def and def.cdTime or 0
        if cd > 0 then self.cdUntil[i] = now + cd / 1000 end
    end
    self.api.use(i - 1) -- servidor 0-based
    return true
end

function Hotbar:layout()
    local w, h = love.graphics.getDimensions()
    self.w = N * CELL
    self.x = math.floor((w - self.w) / 2)
    self.y = h - CELL - 8
end

function Hotbar:slotAt(mx, my)
    self:layout()
    for i = 1, N do
        local cx = self.x + (i - 1) * CELL
        if mx >= cx and mx < cx + CELL - 4 and my >= self.y and my < self.y + CELL - 4 then return i end
    end
    return nil
end

-- clique: esq aciona / arrasta-solta (tratado no main via assign), dir limpa
function Hotbar:mousepressed(mx, my, btn)
    local i = self:slotAt(mx, my)
    if not i then return false end
    if btn == 2 then
        self.api.assign(i - 1, T_EMPTY, 0) -- limpa
        return true
    end
    if btn == 1 then self:trigger(i); return true end
    return false
end

-- chamado pelo main quando um item do inventário é solto num slot
function Hotbar:assignItem(i, itemNum)
    self.api.assign(i - 1, T_ITEM, itemNum)
end

function Hotbar:assignSpell(i, spellNum)
    self.api.assign(i - 1, T_SPELL, spellNum)
end

function Hotbar:draw()
    self:layout()
    local now = love.timer.getTime()
    for i = 1, N do
        local s = self.slots[i]
        local cx = self.x + (i - 1) * CELL
        love.graphics.setColor(0, 0, 0, 0.72)
        love.graphics.rectangle("fill", cx, self.y, CELL - 4, CELL - 4, 4, 4)
        love.graphics.setColor(0.4, 0.4, 0.55)
        love.graphics.rectangle("line", cx, self.y, CELL - 4, CELL - 4, 4, 4)
        if s.type == T_ITEM and s.num > 0 then
            if not ItemGfx.draw(s.num, cx + 4, self.y + 4, 1) then
                love.graphics.setColor(0.7, 0.6, 0.3)
                love.graphics.rectangle("fill", cx + 6, self.y + 6, CELL - 16, CELL - 16)
            end
        elseif s.type == T_SPELL and s.num > 0 then
            local def = SpellDB.get(s.num)
            local icon = def and def.icon or 0
            if not SpellGfx.draw(icon, cx + 4, self.y + 4, CELL - 12) then
                love.graphics.setColor(0.5, 0.4, 0.7)
                love.graphics.rectangle("fill", cx + 6, self.y + 6, CELL - 16, CELL - 16)
            end
        end
        love.graphics.setColor(1, 1, 0.7)
        love.graphics.print(KEYS[i] or "", cx + 3, self.y + 1)
        local until_ = self.cdUntil[i]
        if until_ and now < until_ then
            local def = self.spells[s.num] or SpellDB.get(s.num)
            local dur = math.max(0.01, (def and def.cdTime or 1000) / 1000)
            local ch = (CELL - 4) * math.min(1, (until_ - now) / dur)
            love.graphics.setColor(0, 0, 0, 0.6)
            love.graphics.rectangle("fill", cx, self.y + (CELL - 4) - ch, CELL - 4, ch)
            love.graphics.setColor(1, 1, 1)
            love.graphics.print(string.format("%.1f", until_ - now), cx + 7, self.y + 13)
        end
    end
    love.graphics.setColor(1, 1, 1)
    -- tooltip do slot sob o mouse: técnica ganha o card GRANDE (ícone ampliado
    -- + descrição); item continua no tooltip de texto
    local mx, my = love.mouse.getPosition()
    local hi = self:slotAt(mx, my)
    if hi then
        local TipInfo = require("src.tipinfo")
        local s = self.slots[hi]
        if s.type == T_SPELL and TipInfo.drawSpellCard(s.num, mx, my) then
            return
        end
        local text = TipInfo.hotbar(s)
        if text then require("src.widgets").tooltip(text, mx, my) end
    end
end

-- mapeia tecla -> índice do slot (1..12) ou nil
function Hotbar.keyIndex(key)
    for i = 1, N do if KEYS[i] == key then return i end end
    return nil
end

return Hotbar
