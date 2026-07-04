-- Editor de Classes (INSERT -> Classe): lista 1..50 à esquerda + propriedades
-- (nome, desc, locked, stats iniciais, pontos, sprites M/F, itens e técnicas inatas
-- iniciais). Classe 100% configurável. Serialização espelha server/classdef.go.

local W = require("src.widgets")
local Skin = require("src.skin")
local Picker = require("src.picker")
local ItemDB = require("src.itemdb")
local SpellDB = require("src.spelldb")
local Sprite = require("src.sprite")

local MAX = 50
local LW = 210
local ROW = 22
local SLOTS = 4 -- sprites por sexo / itens mostrados no editor
local SPELL_ROWS = 7

local ClassEditor = {}
ClassEditor.__index = ClassEditor

----------------------------------------------------------------------
-- serialização (mesma ordem do writeClassDef/readClassDef em Go)
----------------------------------------------------------------------
local function readList(b)
    local n = b:readInt32(); local out = {}
    for i = 1, n do out[i] = b:readInt32() end
    return out
end
local function readSpellUnlocks(b, legacy)
    local out = {}
    if b:remaining() >= 4 then
        local n = b:readInt32()
        for i = 1, n do
            out[i] = { spell = b:readInt32(), level = math.max(1, b:readInt32()) }
        end
    end
    if #out == 0 then
        for _, s in ipairs(legacy or {}) do
            if s > 0 then out[#out + 1] = { spell = s, level = 1 } end
        end
    end
    return out
end
local function writeList(b, list)
    list = list or {}
    b:writeInt32(#list)
    for _, v in ipairs(list) do b:writeInt32(v) end
end
local function writeSpellUnlocks(b, list)
    list = list or {}
    b:writeInt32(#list)
    for _, sp in ipairs(list) do
        b:writeInt32(sp.spell or 0)
        b:writeInt32(sp.level or 1)
    end
end

function ClassEditor.readDef(b)
    local d = { stats = {}, maleSprites = {}, femaleSprites = {}, startItems = {}, startSpells = {}, spellUnlocks = {} }
    d.num = b:readInt32()
    d.name = b:readString()
    d.desc = b:readString()
    d.locked = b:readByte()
    for i = 1, 5 do d.stats[i] = b:readInt32() end
    d.startPoints = b:readInt32()
    d.maleSprites = readList(b)
    d.femaleSprites = readList(b)
    local n = b:readInt32()
    for i = 1, n do d.startItems[i] = { item = b:readInt32(), value = b:readInt32() } end
    d.startSpells = readList(b)
    d.spellUnlocks = readSpellUnlocks(b, d.startSpells)
    return d
end

function ClassEditor.writeDef(b, d)
    b:writeInt32(d.num)
    b:writeString(d.name or "")
    b:writeString(d.desc or "")
    b:writeByte(d.locked or 0)
    for i = 1, 5 do b:writeInt32((d.stats and d.stats[i]) or 0) end
    b:writeInt32(d.startPoints or 0)
    writeList(b, d.maleSprites)
    writeList(b, d.femaleSprites)
    local items = d.startItems or {}
    b:writeInt32(#items)
    for _, it in ipairs(items) do b:writeInt32(it.item or 0); b:writeInt32(it.value or 0) end
    writeList(b, d.startSpells)
    writeSpellUnlocks(b, d.spellUnlocks)
end

----------------------------------------------------------------------
function ClassEditor.new(api)
    local self = setmetatable({}, ClassEditor)
    self.api = api -- { saveClass = fn(def) }
    self.defs = {}
    self.selected = 1
    self.scroll = 0
    self.loaded = false
    self.dirty = false
    self.cur = { locked = 0 }
    self.spellPage = 1
    self.spellRows = {}
    self.status = "Carregando catálogo..."
    return self
end

function ClassEditor:setDefs(defs)
    self.defs = defs or {}
    self.loaded = true
    self:select(self.selected)
    self.status = "Catálogo de classes carregado."
end

function ClassEditor:select(num)
    self:syncSpellRowsFromUI()
    self.selected = math.max(1, math.min(MAX, num))
    self.spellPage = 1
    self.spellSource = nil
    self:buildUI()
end

function ClassEditor:loadSpellRows(d)
    local rows = {}
    local src = d.spellUnlocks or {}
    if #src == 0 then
        for _, s in ipairs(d.startSpells or {}) do
            if s > 0 then src[#src + 1] = { spell = s, level = 1 } end
        end
    end
    for _, sp in ipairs(src) do
        rows[#rows + 1] = { spell = sp.spell or sp[1] or 0, level = math.max(1, sp.level or sp[2] or 1) }
    end
    if #rows == 0 then rows[1] = { spell = 0, level = 1 } end
    self.spellRows = rows
end

function ClassEditor:syncSpellRowsFromUI()
    if not self.fSpell then return end
    for i, f in pairs(self.fSpell) do
        self.spellRows[i] = self.spellRows[i] or { spell = 0, level = 1 }
        self.spellRows[i].spell = W.num(f, 0)
    end
    for i, f in pairs(self.fSpellLevel or {}) do
        self.spellRows[i] = self.spellRows[i] or { spell = 0, level = 1 }
        self.spellRows[i].level = math.max(1, W.num(f, 1))
    end
end

function ClassEditor:addSpellRow()
    self:syncSpellRowsFromUI()
    self.spellRows[#self.spellRows + 1] = { spell = 0, level = 1 }
    self.spellPage = math.ceil(#self.spellRows / SPELL_ROWS)
    self:buildUI()
    self.dirty = true
end

function ClassEditor:changeSpellPage(delta)
    self:syncSpellRowsFromUI()
    local pages = math.max(1, math.ceil(#self.spellRows / SPELL_ROWS))
    self.spellPage = math.max(1, math.min(pages, self.spellPage + delta))
    self:buildUI()
end

function ClassEditor:buildUI()
    local d = self.defs[self.selected] or { num = self.selected }
    if self.spellSource ~= self.selected then
        self:loadSpellRows(d)
        self.spellSource = self.selected
    end
    self.cur.locked = d.locked or 0
    self.dirty = false
    local ui = W.newManager(); self.ui = ui
    local x1, x2, x3 = LW + 24, LW + 300, LW + 540

    ui:button(x1 + 200, 8, 30, 24, "<<", function() self:select(self.selected - 1) end)
    ui:button(x1 + 234, 8, 30, 24, ">>", function() self:select(self.selected + 1) end)

    self.fName = ui:field(x1, 54, 230, 24, "Nome", d.name or "")
    self.fDesc = ui:field(x1, 110, 230, 24, "Descrição", d.desc or "")
    self.bLocked = ui:button(x1, 150, 230, 26, "", function()
        self.cur.locked = (self.cur.locked == 1) and 0 or 1; self.dirty = true
    end)

    local function num(px, yy, label, val) return ui:field(px, yy, 90, 22, label, val or 0, true) end
    local st = d.stats or {}
    local y = 210
    self.fStr = num(x1, y, "Str", st[1]); self.fEnd = num(x1 + 120, y, "End", st[2]); y = y + 52
    self.fInt = num(x1, y, "Int", st[3]); self.fAgi = num(x1 + 120, y, "Agi", st[4]); y = y + 52
    self.fWill = num(x1, y, "Will", st[5]); self.fPoints = num(x1 + 120, y, "Pontos", d.startPoints)

    -- coluna 2: sprites M/F (numéricos)
    self.fMale, self.fFemale = {}, {}
    local ms, fs = d.maleSprites or {}, d.femaleSprites or {}
    for i = 1, SLOTS do
        self.fMale[i] = num(x2, 54 + (i - 1) * 44, "Sprite M " .. i, ms[i])
        self.fFemale[i] = num(x2 + 120, 54 + (i - 1) * 44, "Sprite F " .. i, fs[i])
    end

    -- coluna 3: itens iniciais (item#+qty+picker) e técnicas inatas por level
    self.fItem, self.fQty, self.fSpell, self.fSpellLevel = {}, {}, {}, {}
    local sit = d.startItems or {}
    for i = 1, SLOTS do
        local iy = 54 + (i - 1) * 44
        self.fItem[i] = num(x3, iy, "Item " .. i, sit[i] and sit[i].item)
        ui:button(x3 + 94, iy, 26, 22, "...", (function(f) return function()
            Picker.openItems(function(n) f.value = tostring(n) end)
        end end)(self.fItem[i]))
        self.fQty[i] = num(x3 + 130, iy, "Qtd", sit[i] and sit[i].value)
    end
    local pages = math.max(1, math.ceil(#self.spellRows / SPELL_ROWS))
    local base = (self.spellPage - 1) * SPELL_ROWS
    local sy0 = 252
    ui:button(x3, sy0 - 30, 26, 22, "<", function() self:changeSpellPage(-1) end)
    ui:button(x3 + 32, sy0 - 30, 84, 22, "+ Técnica", function() self:addSpellRow() end)
    ui:button(x3 + 122, sy0 - 30, 26, 22, ">", function() self:changeSpellPage(1) end)
    self.spellPageLabel = ("Pag %d/%d"):format(self.spellPage, pages)
    for row = 1, SPELL_ROWS do
        local i = base + row
        if i <= #self.spellRows then
            local sy = sy0 + (row - 1) * 38
            local sp = self.spellRows[i] or {}
            self.fSpell[i] = num(x3, sy, "Técnica " .. i, sp.spell)
            ui:button(x3 + 94, sy, 26, 22, "...", (function(f) return function()
                Picker.openSpells(function(n) f.value = tostring(n) end)
            end end)(self.fSpell[i]))
            self.fSpellLevel[i] = num(x3 + 130, sy, "Lv", sp.level or 1)
            ui:button(x3 + 224, sy, 26, 22, "x", (function(idx) return function()
                self:syncSpellRowsFromUI()
                self.spellRows[idx].spell = 0
                self.spellRows[idx].level = 1
                self:buildUI()
                self.dirty = true
            end end)(i))
        end
    end

    ui:button(x1, 470, 110, 30, "Salvar", function() self:save() end)
    ui:button(x1 + 120, 470, 110, 30, "Limpar", function() self:clear() end)
end

function ClassEditor:gather()
    self:syncSpellRowsFromUI()
    local items = {}
    for i = 1, SLOTS do
        local it, q = W.num(self.fItem[i], 0), W.num(self.fQty[i], 0)
        if it > 0 then items[#items + 1] = { item = it, value = math.max(1, q) } end
    end
    local spells, unlocks = {}, {}
    for _, row in ipairs(self.spellRows or {}) do
        local s = math.floor(row.spell or 0)
        if s > 0 then
            local lv = math.max(1, math.floor(row.level or 1))
            spells[#spells + 1] = s
            unlocks[#unlocks + 1] = { spell = s, level = lv }
        end
    end
    local male, female = {}, {}
    for i = 1, SLOTS do
        local m, f = W.num(self.fMale[i], 0), W.num(self.fFemale[i], 0)
        if m > 0 then male[#male + 1] = m end
        if f > 0 then female[#female + 1] = f end
    end
    return {
        num = self.selected, name = self.fName.value, desc = self.fDesc.value,
        locked = self.cur.locked,
        stats = { W.num(self.fStr, 0), W.num(self.fEnd, 0), W.num(self.fInt, 0), W.num(self.fAgi, 0), W.num(self.fWill, 0) },
        startPoints = W.num(self.fPoints, 0),
        maleSprites = male, femaleSprites = female,
        startItems = items, startSpells = spells, spellUnlocks = unlocks,
    }
end

function ClassEditor:save()
    local d = self:gather()
    self.defs[self.selected] = d
    self.api.saveClass(d)
    self.dirty = false
    self.status = ("Classe %d (%s) salva!"):format(d.num, d.name)
end

function ClassEditor:clear()
    local d = { num = self.selected, name = "" }
    self.defs[self.selected] = d
    self.spellRows = { { spell = 0, level = 1 } }
    self.spellSource = self.selected
    self.api.saveClass(d)
    self:buildUI()
    self.status = ("Classe %d limpa."):format(self.selected)
end

----------------------------------------------------------------------
function ClassEditor:inList(mx) return mx < LW end

function ClassEditor:mousepressed(mx, my, btn)
    if self:inList(mx) then
        if btn == 1 and my >= 40 then
            local idx = math.floor((my - 40 + self.scroll) / ROW) + 1
            if idx >= 1 and idx <= MAX then self:select(idx) end
        end
        return
    end
    if self.ui then self.ui:mousepressed(mx, my, btn) end
end

function ClassEditor:mousereleased() end
function ClassEditor:mousemoved() end

function ClassEditor:wheelmoved(_, dy)
    if self:inList(love.mouse.getX()) then
        local _, h = love.graphics.getDimensions()
        local maxScroll = math.max(0, MAX * ROW - (h - 40))
        self.scroll = math.max(0, math.min(self.scroll - dy * ROW * 3, maxScroll))
    end
end

function ClassEditor:textinput(t)
    if self.ui then self.ui:textinput(t); self.dirty = true end
end
function ClassEditor:keypressed(key)
    if self.ui and self.ui.focus then
        self.ui:keypressed(key)
        if key == "backspace" then self.dirty = true end
    end
end

----------------------------------------------------------------------
function ClassEditor:draw()
    local w, h = love.graphics.getDimensions()
    Skin.screenBg()
    -- lista
    love.graphics.setColor(0.1, 0.1, 0.14)
    love.graphics.rectangle("fill", 0, 0, LW, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("CLASSES", 10, 12)
    love.graphics.setScissor(0, 40, LW, h - 40)
    for i = 1, MAX do
        local ry = 40 + (i - 1) * ROW - self.scroll
        if ry > -ROW and ry < h then
            if i == self.selected then
                love.graphics.setColor(0.2, 0.45, 0.8)
                love.graphics.rectangle("fill", 0, ry, LW, ROW)
            end
            local d = self.defs[i]
            local nm = (d and d.name ~= "" and d.name) or "-"
            love.graphics.setColor(d and d.name ~= "" and 1 or 0.5, 1, 1)
            love.graphics.print(i .. ": " .. nm, 8, ry + 3)
        end
    end
    love.graphics.setScissor()
    love.graphics.setColor(1, 1, 1)

    if not self.loaded then love.graphics.print(self.status, LW + 24, 60); return end

    local x1, x2, x3 = LW + 24, LW + 300, LW + 540
    love.graphics.print("EDITOR DE CLASSE  —  Classe #" .. self.selected, x1, 12)
    if self.dirty then
        love.graphics.setColor(1, 0.7, 0.3); love.graphics.print("* nao salvo", x1 + 300, 12); love.graphics.setColor(1, 1, 1)
    end
    love.graphics.setColor(0.6, 0.9, 1)
    love.graphics.print("SPRITES (M / F)", x2, 36)
    love.graphics.print("ITENS INICIAIS", x3, 36)
    love.graphics.print("TÉCNICAS POR LEVEL", x3, 226)
    if self.spellPageLabel then love.graphics.print(self.spellPageLabel, x3 + 154, 226) end
    love.graphics.setColor(1, 1, 1)

    self.ui:draw()

    -- rótulo do toggle locked: DEPOIS do ui:draw (senão o botão pinta por cima)
    if self.bLocked then
        love.graphics.setColor(self.cur.locked == 1 and 1 or 0.6, 0.8, 0.6)
        love.graphics.print("Selecionável na criação: " .. (self.cur.locked == 1 and "NÃO (bloqueada)" or "sim"),
            self.bLocked.x + 8, self.bLocked.y + 6)
        love.graphics.setColor(1, 1, 1)
    end

    -- preview do 1º sprite masculino + nomes resolvidos de item/técnica
    local sp = W.num(self.fMale[1], 0)
    if sp > 0 then Sprite.drawPreview(sp, x2 + 244, 70, 2, Sprite.DIR.DOWN) end
    love.graphics.setColor(0.7, 0.9, 0.7)
    for i = 1, SLOTS do
        local it = W.num(self.fItem[i], 0)
        if it > 0 then love.graphics.print(ItemDB.name(it), x3 + 168, 54 + (i - 1) * 44 + 4) end
    end
    for _, f in pairs(self.fSpell or {}) do
        local s = W.num(f, 0)
        if s > 0 then love.graphics.print(SpellDB.name(s), x3 + 256, f.y + 4) end
    end
    love.graphics.setColor(1, 1, 1)
    Picker.draw()
end

return ClassEditor
