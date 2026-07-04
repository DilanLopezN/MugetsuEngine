local W = require("src.widgets")
local Skin = require("src.skin")
local Passive = require("src.passive")
local Utf8 = require("src.utf8safe")

local MAX = 50
local LW = 220
local ROW = 22

local PassiveEditor = {}
PassiveEditor.__index = PassiveEditor

function PassiveEditor.new(api)
    return setmetatable({
        api = api,
        defs = {},
        selected = 1,
        scroll = 0,
        loaded = false,
        dirty = false,
        cur = { kind = 1, spellScoped = 0 },
        status = "Carregando passivas...",
    }, PassiveEditor)
end

function PassiveEditor:setDefs(defs)
    self.defs = defs or {}
    self.loaded = true
    self:select(self.selected)
    self.status = "Catalogo de passivas carregado."
end

function PassiveEditor:select(num)
    self.selected = math.max(1, math.min(MAX, num))
    self:buildUI()
end

function PassiveEditor:buildUI()
    local d = self.defs[self.selected] or { num = self.selected }
    self.cur = { kind = d.kind or 1, spellScoped = d.spellScoped or 0 }
    self.dirty = false
    local ui = W.newManager(); self.ui = ui
    local x = LW + 28

    ui:button(x + 260, 10, 34, 24, "<<", function() self:select(self.selected - 1) end)
    ui:button(x + 300, 10, 34, 24, ">>", function() self:select(self.selected + 1) end)
    self.fName = ui:field(x, 72, 360, 26, "Nome", d.name or "")
    self.fDesc = ui:field(x, 124, 520, 26, "Descricao", d.desc or "")
    local function num(px, yy, label, val) return ui:field(px, yy, 110, 24, label, val or 0, true) end
    self.fValue = num(x, 196, "Valor %", d.valuePct)
    self.fMax = num(x + 132, 196, "Rank max", d.maxRank or 1)
    ui:button(x, 260, 220, 28, "", function()
        self.cur.kind = (self.cur.kind + 1) % 5
        self.dirty = true
    end)
    ui:button(x + 242, 260, 180, 28, "", function()
        self.cur.spellScoped = self.cur.spellScoped ~= 0 and 0 or 1
        self.dirty = true
    end)
    ui:button(x, 330, 120, 32, "Salvar", function() self:save() end)
    ui:button(x + 136, 330, 120, 32, "Limpar", function() self:clear() end)
end

function PassiveEditor:gather()
    return {
        num = self.selected,
        name = self.fName.value,
        desc = self.fDesc.value,
        kind = self.cur.kind,
        valuePct = W.num(self.fValue, 0),
        maxRank = math.max(1, W.num(self.fMax, 1)),
        spellScoped = self.cur.spellScoped,
    }
end

function PassiveEditor:save()
    local d = self:gather()
    self.defs[self.selected] = d
    self.api.savePassive(d)
    self.dirty = false
    self.status = ("Passiva %d salva."):format(d.num)
end

function PassiveEditor:clear()
    local d = { num = self.selected, name = "", desc = "", kind = 0, valuePct = 0, maxRank = 1, spellScoped = 0 }
    self.defs[self.selected] = d
    self.api.savePassive(d)
    self:buildUI()
    self.status = ("Passiva %d limpa."):format(self.selected)
end

function PassiveEditor:inList(mx) return mx < LW end

function PassiveEditor:mousepressed(mx, my, btn)
    if self:inList(mx) then
        if btn == 1 and my >= 40 then
            local idx = math.floor((my - 40 + self.scroll) / ROW) + 1
            if idx >= 1 and idx <= MAX then self:select(idx) end
        end
        return
    end
    if self.ui then self.ui:mousepressed(mx, my, btn) end
end

function PassiveEditor:mousereleased() end
function PassiveEditor:mousemoved() end
function PassiveEditor:textinput(t) if self.ui then self.ui:textinput(t); self.dirty = true end end
function PassiveEditor:keypressed(key)
    if self.ui and self.ui.focus then
        self.ui:keypressed(key)
        if key == "backspace" then self.dirty = true end
    end
end

function PassiveEditor:wheelmoved(_, dy)
    if self:inList(love.mouse.getX()) then
        local _, h = love.graphics.getDimensions()
        local maxScroll = math.max(0, MAX * ROW - (h - 40))
        self.scroll = math.max(0, math.min(self.scroll - dy * ROW * 3, maxScroll))
    end
end

function PassiveEditor:draw()
    local _, h = love.graphics.getDimensions()
    Skin.screenBg()
    Skin.listPanel(0, 0, LW, h, "PASSIVAS")
    love.graphics.setScissor(0, 40, LW, h - 40)
    for i = 1, MAX do
        local ry = 40 + (i - 1) * ROW - self.scroll
        if ry > -ROW and ry < h then
            if i == self.selected then
                love.graphics.setColor(0.25, 0.45, 0.78)
                love.graphics.rectangle("fill", 0, ry, LW, ROW)
            end
            local d = self.defs[i]
            love.graphics.setColor(d and d.name ~= "" and 1 or 0.55, 1, 1)
            love.graphics.print(i .. ": " .. Utf8.clean((d and d.name ~= "" and d.name) or "-"), 8, ry + 3)
        end
    end
    love.graphics.setScissor()
    if not self.loaded then love.graphics.print(self.status, LW + 28, 70); return end

    local x = LW + 28
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("EDITOR DE PASSIVAS #" .. self.selected, x, 16)
    if self.dirty then
        love.graphics.setColor(1, 0.7, 0.3); love.graphics.print("* nao salvo", x + 250, 16)
    end
    self.ui:draw()
    love.graphics.setColor(1, 0.9, 0.5)
    love.graphics.print("Tipo: " .. (Passive.KINDS[self.cur.kind] or "?"), x + 12, 267)
    love.graphics.print(self.cur.spellScoped ~= 0 and "Exige spell: SIM" or "Exige spell: nao", x + 254, 267)
    love.graphics.setColor(0.65, 0.72, 0.9)
    love.graphics.print(self.status, x, h - 26)
    love.graphics.setColor(1, 1, 1)
end

return PassiveEditor
