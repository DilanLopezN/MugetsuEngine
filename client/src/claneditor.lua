-- Editor de Clãs (INSERT -> Clã): substitui o antigo conceito de vila. Cada clã
-- define um bônus de atributos iniciais, técnicas de clã concedidas na criação e
-- o ponto de spawn/respawn (mapa/x/y). Serialização espelha server/clandef.go.

local W = require("src.widgets")
local Skin = require("src.skin")
local Picker = require("src.picker")
local SpellDB = require("src.spelldb")

local MAX = 50
local LW = 210
local ROW = 22
local SPELL_SLOTS = 6

local ClanEditor = {}
ClanEditor.__index = ClanEditor

----------------------------------------------------------------------
-- serialização (mesma ordem do writeClanDef/readClanDef em Go)
----------------------------------------------------------------------
function ClanEditor.readDef(b)
    local d = { stats = {}, spells = {} }
    d.num = b:readInt32()
    d.name = b:readString()
    d.desc = b:readString()
    for i = 1, 5 do d.stats[i] = b:readInt32() end
    local n = b:readInt32()
    for i = 1, n do d.spells[i] = b:readInt32() end
    d.startMap = b:readInt32()
    d.startX = b:readInt32()
    d.startY = b:readInt32()
    return d
end

function ClanEditor.writeDef(b, d)
    b:writeInt32(d.num)
    b:writeString(d.name or "")
    b:writeString(d.desc or "")
    for i = 1, 5 do b:writeInt32((d.stats and d.stats[i]) or 0) end
    local spells = d.spells or {}
    b:writeInt32(#spells)
    for _, s in ipairs(spells) do b:writeInt32(s) end
    b:writeInt32(d.startMap or 0)
    b:writeInt32(d.startX or 0)
    b:writeInt32(d.startY or 0)
end

----------------------------------------------------------------------
function ClanEditor.new(api)
    local self = setmetatable({}, ClanEditor)
    self.api = api -- { saveClan = fn(def) }
    self.defs = {}
    self.selected = 1
    self.scroll = 0
    self.loaded = false
    self.dirty = false
    self.status = "Carregando catálogo..."
    return self
end

function ClanEditor:setDefs(defs)
    self.defs = defs or {}
    self.loaded = true
    self:select(self.selected)
    self.status = "Catálogo de clãs carregado."
end

function ClanEditor:select(num)
    self.selected = math.max(1, math.min(MAX, num))
    self:buildUI()
end

function ClanEditor:buildUI()
    local d = self.defs[self.selected] or { num = self.selected }
    self.dirty = false
    local ui = W.newManager(); self.ui = ui
    local x1, x2 = LW + 24, LW + 320

    ui:button(x1 + 240, 8, 30, 24, "<<", function() self:select(self.selected - 1) end, "Clã anterior")
    ui:button(x1 + 274, 8, 30, 24, ">>", function() self:select(self.selected + 1) end, "Próximo clã")

    self.fName = ui:field(x1, 54, 270, 24, "Nome do clã", d.name or "", false, false,
        "Nome que aparece na ficha, no ranking e na criação (ex.: Clã Gojo). VAZIO = clã desativado")
    self.fDesc = ui:field(x1, 110, 270, 24, "Descrição", d.desc or "", false, false,
        "Texto curto sobre o clã")

    local function num(px, yy, label, val, tip) return ui:field(px, yy, 90, 22, label, val or 0, true, false, tip) end
    local st = d.stats or {}
    local y = 176
    self.fStr = num(x1, y, "Str +", st[1], "Bônus de Força somado aos atributos iniciais da classe")
    self.fEnd = num(x1 + 120, y, "End +", st[2], "Bônus de Endurance"); y = y + 52
    self.fInt = num(x1, y, "Int +", st[3], "Bônus de Inteligência")
    self.fAgi = num(x1 + 120, y, "Agi +", st[4], "Bônus de Agilidade"); y = y + 52
    self.fWill = num(x1, y, "Will +", st[5], "Bônus de Vontade")

    -- spawn/respawn do clã
    y = y + 62
    self.fMap = num(x1, y, "Mapa spawn", d.startMap, "Mapa onde os membros nascem e renascem ao morrer")
    self.fX = num(x1 + 120, y, "X", d.startX, "Coluna do tile de spawn")
    self.fY = num(x1 + 216, y, "Y", d.startY, "Linha do tile de spawn")

    -- coluna 2: técnicas de clã (concedidas na criação)
    self.fSpell = {}
    local spells = d.spells or {}
    for i = 1, SPELL_SLOTS do
        local sy = 54 + (i - 1) * 44
        self.fSpell[i] = num(x2, sy, "Técnica " .. i, spells[i], "Técnica de clã concedida ao criar o personagem (0 = vazio)")
        ui:button(x2 + 94, sy, 26, 22, "...", (function(f) return function()
            Picker.openSpells(function(n) f.value = tostring(n); self.dirty = true end)
        end end)(self.fSpell[i]), "Escolher a técnica pelo nome")
    end

    ui:button(x1, 470, 110, 30, "Salvar", function() self:save() end, "Salva o clã no servidor")
    ui:button(x1 + 120, 470, 110, 30, "Limpar", function() self:clear() end, "Apaga a definição deste clã")
end

function ClanEditor:gather()
    local spells = {}
    for i = 1, SPELL_SLOTS do
        local s = W.num(self.fSpell[i], 0)
        if s > 0 then spells[#spells + 1] = s end
    end
    return {
        num = self.selected, name = self.fName.value, desc = self.fDesc.value,
        stats = { W.num(self.fStr, 0), W.num(self.fEnd, 0), W.num(self.fInt, 0), W.num(self.fAgi, 0), W.num(self.fWill, 0) },
        spells = spells,
        startMap = W.num(self.fMap, 0), startX = W.num(self.fX, 0), startY = W.num(self.fY, 0),
    }
end

function ClanEditor:save()
    local d = self:gather()
    self.defs[self.selected] = d
    self.api.saveClan(d)
    self.dirty = false
    self.status = ("Clã %d (%s) salvo!"):format(d.num, d.name)
end

function ClanEditor:clear()
    local d = { num = self.selected, name = "" }
    self.defs[self.selected] = d
    self.api.saveClan(d)
    self:buildUI()
    self.status = ("Clã %d limpo."):format(self.selected)
end

----------------------------------------------------------------------
function ClanEditor:inList(mx) return mx < LW end

function ClanEditor:mousepressed(mx, my, btn)
    if self:inList(mx) then
        if btn == 1 and my >= 40 then
            local idx = math.floor((my - 40 + self.scroll) / ROW) + 1
            if idx >= 1 and idx <= MAX then self:select(idx) end
        end
        return
    end
    if self.ui then self.ui:mousepressed(mx, my, btn) end
end

function ClanEditor:mousereleased() end
function ClanEditor:mousemoved() end

function ClanEditor:wheelmoved(_, dy)
    if self:inList(love.mouse.getX()) then
        local _, h = love.graphics.getDimensions()
        local maxScroll = math.max(0, MAX * ROW - (h - 40))
        self.scroll = math.max(0, math.min(self.scroll - dy * ROW * 3, maxScroll))
    end
end

function ClanEditor:textinput(t)
    if self.ui then self.ui:textinput(t); self.dirty = true end
end
function ClanEditor:keypressed(key)
    if self.ui and self.ui.focus then
        self.ui:keypressed(key)
        if key == "backspace" then self.dirty = true end
    end
end

----------------------------------------------------------------------
function ClanEditor:draw()
    local w, h = love.graphics.getDimensions()
    Skin.screenBg()
    -- lista
    love.graphics.setColor(0.1, 0.1, 0.14)
    love.graphics.rectangle("fill", 0, 0, LW, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("CLÃS", 10, 12)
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

    local x1, x2 = LW + 24, LW + 320
    love.graphics.print("EDITOR DE CLÃ  —  Clã #" .. self.selected, x1, 12)
    if self.dirty then
        love.graphics.setColor(1, 0.7, 0.3); love.graphics.print("* nao salvo", x1 + 300, 12); love.graphics.setColor(1, 1, 1)
    end
    love.graphics.setColor(0.6, 0.9, 1)
    love.graphics.print("ATRIBUTOS INICIAIS (bônus somado à classe)", x1, 154)
    love.graphics.print("SPAWN / RESPAWN", x1, 314)
    love.graphics.print("TÉCNICAS DE CLÃ", x2, 36)
    love.graphics.setColor(1, 1, 1)

    self.ui:draw()

    -- nomes resolvidos das técnicas
    love.graphics.setColor(0.7, 0.9, 0.7)
    for i, f in pairs(self.fSpell or {}) do
        local s = W.num(f, 0)
        if s > 0 then love.graphics.print(SpellDB.name(s), x2 + 128, f.y + 4) end
    end
    love.graphics.setColor(0.7, 1, 0.7)
    love.graphics.print(self.status, x1, h - 26)
    love.graphics.setColor(0.6, 0.6, 0.75)
    love.graphics.print("Clique num clã  |  edite  |  Salvar  |  INSERT/ESC volta", x1, h - 46)
    love.graphics.setColor(1, 1, 1)
    Picker.draw()
end

return ClanEditor
