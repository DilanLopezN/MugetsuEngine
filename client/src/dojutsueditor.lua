-- Editor de Técnica Ocular (INSERT -> Técnica Ocular): lista 1..20 + propriedades.
-- Técnica Ocular = MUDANÇA DE STATUS: escolhe qual atributo/HP/MP aumenta enquanto ativo
-- (+ esquiva/reflexão opcionais). Serialização via Special.writeDojutsu.

local W = require("src.widgets")
local Skin = require("src.skin")
local Special = require("src.special")

local MAX = 20
local LW = 210
local ROW = 22

local BOOST_NAMES = { [0] = "Nenhum", "Força (Str)", "Resistência (End)", "Inteligência (Int)",
    "Agilidade (Agi)", "Vontade (Will)", "HP máximo", "EA máxima" }

local DojutsuEditor = {}
DojutsuEditor.__index = DojutsuEditor

function DojutsuEditor.new(api)
    local self = setmetatable({}, DojutsuEditor)
    self.api = api -- { saveDojutsu = fn(def) }
    self.defs = {}
    self.selected = 1
    self.scroll = 0
    self.loaded = false
    self.dirty = false
    self.cur = { boostKind = 0 }
    self.status = "Carregando catálogo..."
    return self
end

function DojutsuEditor:setDefs(defs)
    self.defs = defs or {}
    self.loaded = true
    self:select(self.selected)
    self.status = "Catálogo de técnicas oculares carregado."
end

function DojutsuEditor:select(num)
    self.selected = math.max(1, math.min(MAX, num))
    self:buildUI()
end

function DojutsuEditor:buildUI()
    local d = self.defs[self.selected] or { num = self.selected }
    self.cur.boostKind = d.boostKind or 0
    self.dirty = false
    local ui = W.newManager(); self.ui = ui
    local x1 = LW + 24

    ui:button(x1 + 200, 8, 30, 24, "<<", function() self:select(self.selected - 1) end)
    ui:button(x1 + 234, 8, 30, 24, ">>", function() self:select(self.selected + 1) end)

    self.fName = ui:field(x1, 54, 240, 24, "Nome", d.name or "")

    local function num(px, yy, label, val) return ui:field(px, yy, 100, 22, label, val or 0, true) end
    local y = 120
    self.fDur = num(x1, y, "Duração (ms)", d.durationMs); self.fMP = num(x1 + 130, y, "Custo EA", d.mpCost); y = y + 52
    self.fLvl = num(x1, y, "Level req", d.reqLevel); self.fCD = num(x1 + 130, y, "Recarga (ms)", d.cdTime); y = y + 52
    self.fAnim = num(x1, y, "Animação", d.anim); y = y + 52

    -- mudança de STATUS: tipo (botão cicla) + quantidade
    self.bBoost = ui:button(x1, y, 240, 26, "", function()
        self.cur.boostKind = (self.cur.boostKind + 1) % 8; self.dirty = true
    end)
    self.fBoostAmt = num(x1 + 260, y - 2, "Quantidade", d.boostAmount); y = y + 56

    -- extras opcionais (combate)
    self.fDodge = num(x1, y, "Esquiva %", d.dodgePct); self.fReflect = num(x1 + 130, y, "Reflexão %", d.reflectPct); y = y + 56

    ui:button(x1, y, 120, 30, "Salvar", function() self:save() end)
    ui:button(x1 + 130, y, 120, 30, "Limpar", function() self:clear() end)
end

function DojutsuEditor:gather()
    return {
        num = self.selected, name = self.fName.value,
        durationMs = W.num(self.fDur, 0), mpCost = W.num(self.fMP, 0), reqLevel = W.num(self.fLvl, 0),
        cdTime = W.num(self.fCD, 0), anim = W.num(self.fAnim, 0),
        boostKind = self.cur.boostKind, boostAmount = W.num(self.fBoostAmt, 0),
        dodgePct = W.num(self.fDodge, 0), reflectPct = W.num(self.fReflect, 0),
    }
end

function DojutsuEditor:save()
    local d = self:gather()
    self.defs[self.selected] = d
    self.api.saveDojutsu(d)
    self.dirty = false
    self.status = ("Técnica ocular %d (%s) salva!"):format(d.num, d.name)
end

function DojutsuEditor:clear()
    local d = { num = self.selected, name = "" }
    self.defs[self.selected] = d
    self.api.saveDojutsu(d)
    self:buildUI()
    self.status = ("Técnica ocular %d limpa."):format(self.selected)
end

function DojutsuEditor:inList(mx) return mx < LW end

function DojutsuEditor:mousepressed(mx, my, btn)
    if self:inList(mx) then
        if btn == 1 and my >= 40 then
            local idx = math.floor((my - 40 + self.scroll) / ROW) + 1
            if idx >= 1 and idx <= MAX then self:select(idx) end
        end
        return
    end
    if self.ui then self.ui:mousepressed(mx, my, btn) end
end

function DojutsuEditor:mousereleased() end
function DojutsuEditor:mousemoved() end

function DojutsuEditor:wheelmoved(_, dy)
    if self:inList(love.mouse.getX()) then
        local _, h = love.graphics.getDimensions()
        local maxScroll = math.max(0, MAX * ROW - (h - 40))
        self.scroll = math.max(0, math.min(self.scroll - dy * ROW * 3, maxScroll))
    end
end

function DojutsuEditor:textinput(t) if self.ui then self.ui:textinput(t); self.dirty = true end end
function DojutsuEditor:keypressed(key)
    if self.ui and self.ui.focus then
        self.ui:keypressed(key)
        if key == "backspace" then self.dirty = true end
    end
end

function DojutsuEditor:draw()
    local w, h = love.graphics.getDimensions()
    Skin.screenBg()
    love.graphics.setColor(0.1, 0.1, 0.14)
    love.graphics.rectangle("fill", 0, 0, LW, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("TÉCNICAS OCULARES", 10, 12)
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

    local x1 = LW + 24
    love.graphics.print("EDITOR DE TÉCNICA OCULAR  —  #" .. self.selected, x1, 12)
    if self.dirty then
        love.graphics.setColor(1, 0.7, 0.3); love.graphics.print("* nao salvo", x1 + 300, 12); love.graphics.setColor(1, 1, 1)
    end
    love.graphics.setColor(0.6, 0.9, 1)
    love.graphics.print("Técnica ocular = mudança de status (escolha o que aumenta)", x1, 90)
    love.graphics.setColor(1, 1, 1)

    self.ui:draw()

    -- rótulo do toggle de status (DEPOIS do ui:draw p/ o botão não cobrir)
    if self.bBoost then
        love.graphics.setColor(1, 0.9, 0.5)
        love.graphics.print("Aumenta: " .. (BOOST_NAMES[self.cur.boostKind] or "?"),
            self.bBoost.x + 8, self.bBoost.y + 6)
        love.graphics.setColor(1, 1, 1)
    end
end

return DojutsuEditor
