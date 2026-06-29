-- Editor de Receitas de Craft. Define o item de saída (+qtd), nível requerido e
-- até 4 ingredientes (item + qtd). Campos numéricos (use os números dos itens).

local W = require("src.widgets")
local Picker = require("src.picker")
local ItemDB = require("src.itemdb")

local CraftEditor = {}
CraftEditor.__index = CraftEditor

local MAX = 100
local ING = 4 -- ingredientes por receita (igual ao servidor)

function CraftEditor.readDef(b)
    local d = { ing = {} }
    d.num = b:readInt32(); d.name = b:readString()
    d.outItem = b:readInt32(); d.outAmount = b:readInt32(); d.levelReq = b:readInt32()
    for i = 1, ING do d.ing[i] = { item = b:readInt32(), amount = b:readInt32() } end
    return d
end

function CraftEditor.writeDef(b, d)
    b:writeInt32(d.num); b:writeString(d.name or "")
    b:writeInt32(d.outItem or 0); b:writeInt32(d.outAmount or 1); b:writeInt32(d.levelReq or 0)
    for i = 1, ING do
        local ig = (d.ing and d.ing[i]) or {}
        b:writeInt32(ig.item or 0); b:writeInt32(ig.amount or 0)
    end
end

function CraftEditor.new(api)
    local self = setmetatable({}, CraftEditor)
    self.api = api -- { saveCraft = fn(def) }
    self.defs = {}
    self.sel = 1
    self.status = "Carregando receitas..."
    return self
end

function CraftEditor:setDefs(map)
    self.defs = map or {}
    self.status = "Catálogo de receitas carregado."
    self:select(self.sel)
end

function CraftEditor:select(num)
    if num < 1 then num = MAX elseif num > MAX then num = 1 end
    self.sel = num
    local d = self.defs[num] or { num = num, ing = {} }
    d.ing = d.ing or {}
    self.ui = W.newManager()
    local x1 = 60
    local function f(px, yy, wd, label, v) return self.ui:field(px, yy, wd, 24, label, v or 0, true) end
    self.fName = self.ui:field(x1, 80, 260, 24, "Nome da receita", d.name or "")
    self.fOut = f(x1, 140, 110, "Saída: item", d.outItem)
    self.ui:button(x1 + 114, 140, 30, 24, "...", function()
        Picker.openItems(function(n) self.fOut.value = tostring(n) end)
    end)
    self.fOutAmt = f(x1 + 150, 140, 70, "Qtd", d.outAmount == 0 and 1 or d.outAmount)
    self.fLevel = f(x1 + 230, 140, 80, "Level req", d.levelReq)
    self.fIng = {}
    local y = 210
    for i = 1, ING do
        local ig = d.ing[i] or {}
        local fi = f(x1, y, 110, "Ingred " .. i .. ": item", ig.item)
        local fa = f(x1 + 150, y, 70, "Qtd", ig.amount)
        self.fIng[i] = { item = fi, amount = fa }
        self.ui:button(x1 + 114, y, 30, 24, "...", (function(field)
            return function() Picker.openItems(function(n) field.value = tostring(n) end) end
        end)(fi))
        y = y + 48
    end
    self.ui:button(x1, y + 8, 90, 28, "< Anterior", function() self:select(self.sel - 1) end)
    self.ui:button(x1 + 100, y + 8, 90, 28, "Próximo >", function() self:select(self.sel + 1) end)
    self.ui:button(x1 + 200, y + 8, 160, 28, "Salvar receita", function() self:save() end)
end

function CraftEditor:gather()
    local ing = {}
    for i = 1, ING do
        ing[i] = { item = W.num(self.fIng[i].item, 0), amount = W.num(self.fIng[i].amount, 0) }
    end
    return {
        num = self.sel, name = self.fName.value,
        outItem = W.num(self.fOut, 0), outAmount = W.num(self.fOutAmt, 1),
        levelReq = W.num(self.fLevel, 0), ing = ing,
    }
end

function CraftEditor:save()
    local d = self:gather()
    self.defs[d.num] = d
    if self.api.saveCraft then self.api.saveCraft(d) end
    self.status = "Receita " .. d.num .. " salva."
end

function CraftEditor:draw()
    love.graphics.clear(0.05, 0.05, 0.08)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print(("Editor de Craft  —  #%d   (ESC sai)"):format(self.sel), 20, 20)
    love.graphics.setColor(0.8, 0.85, 1); love.graphics.print(self.status, 20, 40)
    love.graphics.setColor(1, 1, 1)
    if self.ui then self.ui:draw() end
    -- nomes resolvidos dos itens (saída + ingredientes)
    love.graphics.setColor(0.7, 0.9, 0.7)
    love.graphics.print("= " .. ItemDB.name(W.num(self.fOut, 0)), 60 + 320, 144)
    local y = 210
    for i = 1, ING do
        love.graphics.print(ItemDB.name(W.num(self.fIng[i].item, 0)), 60 + 230, y + 4)
        y = y + 48
    end
    love.graphics.setColor(1, 1, 1)
    Picker.draw() -- seletor por cima do editor
end

function CraftEditor:mousepressed(x, y, btn) if self.ui then self.ui:mousepressed(x, y, btn) end end
function CraftEditor:textinput(t) if self.ui then self.ui:textinput(t) end end
function CraftEditor:keypressed(key) if self.ui then return self.ui:keypressed(key) end end

return CraftEditor
