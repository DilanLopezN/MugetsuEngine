-- Editor de Spell/Jutsu (fiel ao frmEditor_Spell do VB6): lista 1..255 +
-- propriedades completas em 3 colunas, incluindo seletores de Cast Anim e Spell
-- Anim (com nome + preview animado do catálogo de animações).

local W = require("src.widgets")
local SpellGfx = require("src.spellgfx")
local Anim = require("src.anim")

local MAX = 350 -- = MaxSpells no servidor
local LW = 230
local ROW = 22

local TYPES = {
    [0] = "Dano HP", [1] = "Dano MP", [2] = "Cura HP", [3] = "Cura MP",
    [4] = "Teleporte", [5] = "Reta", [6] = "Script", [7] = "Invocação", [8] = "Área",
    [9] = "Domínio", [10] = "Dash", [11] = "Transformação", [12] = "Dojutsu",
}
local NTYPES = 13
local TELE_MODES = { [0] = "Não teleporta", [1] = "Teleporta -> anim", [2] = "Anim -> teleporta" }
local STATS = { [0] = "Nenhum (Int)", [1] = "Força", [2] = "Endurance", [3] = "Inteligência", [4] = "Agilidade", [5] = "Vontade" }
local NSTATS = 6
local DIRS = { [0] = "Cima", [1] = "Baixo", [2] = "Esq", [3] = "Dir" }
local SHAPES = { [0] = "Padrão", [1] = "Linha", [2] = "Cone", [3] = "Círculo" }
local NSHAPES = 4

local SpellEditor = {}
SpellEditor.__index = SpellEditor

-- (de)serialização — MESMA ordem do servidor (writeSpellDef/readSpellDef em spell.go)
function SpellEditor.readDef(b)
    local d = {}
    d.num = b:readInt32(); d.name = b:readString(); d.desc = b:readString(); d.sound = b:readString()
    d.type = b:readByte(); d.mpCost = b:readInt32(); d.levelReq = b:readInt32(); d.classReq = b:readInt32()
    d.castTime = b:readInt32(); d.cdTime = b:readInt32(); d.icon = b:readInt32()
    d.map = b:readInt32(); d.x = b:readInt32(); d.y = b:readInt32(); d.dir = b:readByte()
    d.vital = b:readInt32(); d.duration = b:readInt32(); d.interval = b:readInt32(); d.range = b:readInt32()
    d.isAoE = b:readByte(); d.aoe = b:readInt32(); d.castAnim = b:readInt32(); d.spellAnim = b:readInt32(); d.stunDuration = b:readInt32()
    d.accessReq = b:readInt32(); d.baseStat = b:readByte(); d.reqTrans = b:readByte(); d.reqDojutsu = b:readByte()
    d.reqVila = b:readByte(); d.isPush = b:readByte(); d.petNum = b:readInt32()
    d.domainAnim = b:readInt32(); d.domainDur = b:readInt32(); d.domainPlace = b:readByte()
    d.domainOffX = b:readInt32(); d.domainOffY = b:readInt32(); d.domainScale = b:readInt32()
    d.domainStat = b:readInt32(); d.domainDot = b:readInt32(); d.domainTickMs = b:readInt32()
    d.domainSpellPct = b:readInt32(); d.domainScript = b:readInt32(); d.domainTeleMode = b:readByte()
    d.domainFinalAnim = b:readInt32(); d.domainFixed = b:readByte(); d.domainTickAnim = b:readInt32()
    d.say = b:readString()
    d.projSpeed = b:readInt32()
    d.shape = b:readByte()
    d.requireDomain = b:readInt32()
    d.domainDmgReduce = b:readInt32()
    return d
end

function SpellEditor.writeDef(b, d)
    b:writeInt32(d.num); b:writeString(d.name or ""); b:writeString(d.desc or ""); b:writeString(d.sound or "")
    b:writeByte(d.type or 0); b:writeInt32(d.mpCost or 0); b:writeInt32(d.levelReq or 0); b:writeInt32(d.classReq or 0)
    b:writeInt32(d.castTime or 0); b:writeInt32(d.cdTime or 0); b:writeInt32(d.icon or 0)
    b:writeInt32(d.map or 0); b:writeInt32(d.x or 0); b:writeInt32(d.y or 0); b:writeByte(d.dir or 0)
    b:writeInt32(d.vital or 0); b:writeInt32(d.duration or 0); b:writeInt32(d.interval or 0); b:writeInt32(d.range or 0)
    b:writeByte(d.isAoE or 0); b:writeInt32(d.aoe or 0); b:writeInt32(d.castAnim or 0); b:writeInt32(d.spellAnim or 0); b:writeInt32(d.stunDuration or 0)
    b:writeInt32(d.accessReq or 0); b:writeByte(d.baseStat or 0); b:writeByte(d.reqTrans or 0); b:writeByte(d.reqDojutsu or 0)
    b:writeByte(d.reqVila or 0); b:writeByte(d.isPush or 0); b:writeInt32(d.petNum or 0)
    b:writeInt32(d.domainAnim or 0); b:writeInt32(d.domainDur or 0); b:writeByte(d.domainPlace or 0)
    b:writeInt32(d.domainOffX or 0); b:writeInt32(d.domainOffY or 0); b:writeInt32(d.domainScale or 0)
    b:writeInt32(d.domainStat or 0); b:writeInt32(d.domainDot or 0); b:writeInt32(d.domainTickMs or 0)
    b:writeInt32(d.domainSpellPct or 0); b:writeInt32(d.domainScript or 0); b:writeByte(d.domainTeleMode or 0)
    b:writeInt32(d.domainFinalAnim or 0); b:writeByte(d.domainFixed or 0); b:writeInt32(d.domainTickAnim or 0)
    b:writeString(d.say or "")
    b:writeInt32(d.projSpeed or 0)
    b:writeByte(d.shape or 0)
    b:writeInt32(d.requireDomain or 0)
    b:writeInt32(d.domainDmgReduce or 0)
end

function SpellEditor.new(api)
    local self = setmetatable({}, SpellEditor)
    self.api = api
    self.defs = {}
    self.selected = 1
    self.scroll = 0
    self.loaded = false
    self.dirty = false
    self.cur = {}
    self.status = "Carregando catálogo..."
    return self
end

-- recebe o catálogo já parseado (o main lê o buffer 1x: alimenta SpellDB + editor)
function SpellEditor:setDefs(map)
    self.defs = map or {}
    self.loaded = true
    self:select(self.selected)
    self.status = "Catálogo carregado."
end

function SpellEditor:select(num)
    self.selected = math.max(1, math.min(MAX, num))
    self:buildUI()
end

-- valores cicláveis (com fallback ao def salvo)
local function val(self, key, field)
    if self.cur[key] ~= nil then return self.cur[key] end
    local d = self.defs[self.selected]
    return (d and d[field]) or 0
end
function SpellEditor:iconV() return val(self, "icon", "icon") end
function SpellEditor:castAnimV() return val(self, "castAnim", "castAnim") end
function SpellEditor:spellAnimV() return val(self, "spellAnim", "spellAnim") end
function SpellEditor:domainAnimV() return val(self, "domainAnim", "domainAnim") end
function SpellEditor:domainFinalAnimV() return val(self, "domainFinalAnim", "domainFinalAnim") end
function SpellEditor:domainTickAnimV() return val(self, "domainTickAnim", "domainTickAnim") end

----------------------------------------------------------------------
function SpellEditor:buildUI()
    local d = self.defs[self.selected] or { num = self.selected }
    self.cur = {
        type = d.type or 0, baseStat = d.baseStat or 0, isAoE = d.isAoE or 0,
        isPush = d.isPush or 0, dir = d.dir or 0, shape = d.shape or 0,
        icon = nil, castAnim = nil, spellAnim = nil, domainAnim = nil, domainFinalAnim = nil, domainTickAnim = nil,
        domainPlace = d.domainPlace or 0, domainTeleMode = d.domainTeleMode or 0, domainFixed = d.domainFixed or 0,
        domainOffX = d.domainOffX or 0, domainOffY = d.domainOffY or 0,
    }
    self.dirty = false
    local ui = W.newManager(); self.ui = ui
    local x1, x2, x3 = LW + 30, LW + 360, LW + 690

    ui:button(x1 + 230, 8, 30, 24, "<<", function() self:select(self.selected - 1) end)
    ui:button(x1 + 264, 8, 30, 24, ">>", function() self:select(self.selected + 1) end)

    -- coluna 1: textos + números básicos
    self.fName = ui:field(x1, 64, 280, 24, "Nome", d.name or "")
    self.fDesc = ui:field(x1, 112, 280, 24, "Descrição", d.desc or "")
    self.fSound = ui:field(x1, 160, 280, 24, "Som", d.sound or "")
    self.fSay = ui:field(x1, 208, 280, 24, "Say (balão durante o cast)", d.say or "")
    local function num(px, yy, label, v) return ui:field(px, yy, 90, 22, label, v or 0, true) end
    local y = 256
    self.fMP = num(x1, y, "Custo MP", d.mpCost); self.fLevel = num(x1 + 130, y, "Level req", d.levelReq); y = y + 48
    self.fClass = num(x1, y, "Classe req", d.classReq); self.fAccess = num(x1 + 130, y, "Acesso req", d.accessReq); y = y + 48
    self.fCast = num(x1, y, "Cast (ms)", d.castTime); self.fCD = num(x1 + 130, y, "Cooldown ms", d.cdTime); y = y + 48
    self.fVital = num(x1, y, "Vital", d.vital); self.fRange = num(x1 + 130, y, "Alcance", d.range)

    -- coluna 2: tipo / stat-base / ícone / AoE / stun / duração
    ui:button(x2, 70, 24, 22, "<", function() self:cyc("type", -1, NTYPES) end)
    ui:button(x2 + 200, 70, 24, 22, ">", function() self:cyc("type", 1, NTYPES) end)
    ui:button(x2, 122, 24, 22, "<", function() self:cyc("baseStat", -1, NSTATS) end)
    ui:button(x2 + 200, 122, 24, 22, ">", function() self:cyc("baseStat", 1, NSTATS) end)
    ui:button(x2, 174, 24, 22, "<", function() self:cycSel("icon", -1) end)
    ui:button(x2 + 200, 174, 24, 22, ">", function() self:cycSel("icon", 1) end)
    self.bAoe = ui:button(x2, 226, 110, 24, self.cur.isAoE ~= 0 and "AoE: SIM" or "AoE: não", function(bt)
        self.cur.isAoE = self.cur.isAoE ~= 0 and 0 or 1
        bt.label = self.cur.isAoE ~= 0 and "AoE: SIM" or "AoE: não"; self.dirty = true
    end)
    self.fAoe = num(x2 + 130, 228, "Raio AoE", d.aoe)
    self.fStun = num(x2, 282, "Stun ms", d.stunDuration); self.fDur = num(x2 + 130, 282, "Duração", d.duration)
    self.fInterval = num(x2, 330, "Intervalo", d.interval)
    self.fProjSpeed = num(x2, 378, "Vel proj ms", d.projSpeed)
    self.fReqDomain = num(x2 + 130, 378, "Domínio req", d.requireDomain)
    ui:button(x2, 430, 24, 22, "<", function() self:cyc("shape", -1, NSHAPES) end)
    ui:button(x2 + 200, 430, 24, 22, ">", function() self:cyc("shape", 1, NSHAPES) end)
    self.bPush = ui:button(x2 + 130, 328, 110, 24, self.cur.isPush ~= 0 and "Empurra: SIM" or "Empurra: não", function(bt)
        self.cur.isPush = self.cur.isPush ~= 0 and 0 or 1
        bt.label = self.cur.isPush ~= 0 and "Empurra: SIM" or "Empurra: não"; self.dirty = true
    end)

    -- coluna 3: animações + warp + requisitos
    ui:button(x3, 70, 24, 22, "<", function() self:cycSel("castAnim", -1) end)
    ui:button(x3 + 200, 70, 24, 22, ">", function() self:cycSel("castAnim", 1) end)
    ui:button(x3, 158, 24, 22, "<", function() self:cycSel("spellAnim", -1) end)
    ui:button(x3 + 200, 158, 24, 22, ">", function() self:cycSel("spellAnim", 1) end)
    self.fWMap = num(x3, 262, "Warp mapa", d.map); self.fWX = num(x3 + 130, 262, "Warp X", d.x)
    self.fWY = num(x3, 310, "Warp Y", d.y)
    ui:button(x3 + 130, 308, 24, 22, "<", function() self:cyc("dir", -1, 4) end)
    ui:button(x3 + 230, 308, 24, 22, ">", function() self:cyc("dir", 1, 4) end)
    self.fReqTrans = num(x3, 372, "ReqTrans", d.reqTrans); self.fReqDoj = num(x3 + 130, 372, "ReqDojutsu", d.reqDojutsu)
    self.fReqVila = num(x3, 420, "ReqVila", d.reqVila); self.fPet = num(x3 + 130, 420, "Especial #", d.petNum)

    -- ---- painel de DOMÍNIO (só relevante quando Tipo = Domínio) ----
    local dy = 470
    self.fDomDur = num(x1, dy, "Duração ms", d.domainDur)
    self.fDomScale = num(x1 + 130, dy, "Escala %", d.domainScale)
    ui:button(x1 + 260, dy - 2, 26, 22, "<", function() self:cycSel("domainAnim", -1) end)
    ui:button(x1 + 286, dy - 2, 26, 22, ">", function() self:cycSel("domainAnim", 1) end)
    self.bDomPlace = ui:button(x1 + 320, dy - 2, 150, 22,
        self.cur.domainPlace ~= 0 and "Local: área" or "Local: atrás", function(bt)
        self.cur.domainPlace = self.cur.domainPlace ~= 0 and 0 or 1
        bt.label = self.cur.domainPlace ~= 0 and "Local: área" or "Local: atrás"; self.dirty = true
    end)
    -- seletor da anim FINAL (assume quando a de permanência termina)
    ui:button(x1 + 480, dy - 2, 26, 22, "<", function() self:cycSel("domainFinalAnim", -1) end)
    ui:button(x1 + 506, dy - 2, 26, 22, ">", function() self:cycSel("domainFinalAnim", 1) end)
    local dy2 = dy + 50
    self.fDomStat = num(x1, dy2, "Atrib +", d.domainStat)
    self.fDomDot = num(x1 + 130, dy2, "Dano/tick", d.domainDot)
    self.fDomTick = num(x1 + 260, dy2, "Tick ms", d.domainTickMs)
    self.fDomPct = num(x1 + 390, dy2, "Magia +%", d.domainSpellPct)
    -- toggle: anim segue o dono ou fica fixa onde começou
    self.bDomFollow = ui:button(x1 + 520, dy2 - 2, 130, 22,
        self.cur.domainFixed ~= 0 and "Segue: NÃO (fixa)" or "Segue: SIM", function(bt)
        self.cur.domainFixed = self.cur.domainFixed ~= 0 and 0 or 1
        bt.label = self.cur.domainFixed ~= 0 and "Segue: NÃO (fixa)" or "Segue: SIM"; self.dirty = true
    end)
    local dy3 = dy2 + 50
    self.fDomScript = num(x1, dy3, "Script id", d.domainScript)
    self.bDomTele = ui:button(x1 + 130, dy3 - 2, 200, 22,
        TELE_MODES[self.cur.domainTeleMode] or "?", function(bt)
        self.cur.domainTeleMode = (self.cur.domainTeleMode + 1) % 3
        bt.label = TELE_MODES[self.cur.domainTeleMode] or "?"; self.dirty = true
    end)
    -- seletor da anim do DANO DE TICK
    ui:button(x1 + 460, dy3 - 2, 26, 22, "<", function() self:cycSel("domainTickAnim", -1) end)
    ui:button(x1 + 486, dy3 - 2, 26, 22, ">", function() self:cycSel("domainTickAnim", 1) end)
    -- botões de ajuste fino do offset (além do arraste no frame view)
    ui:button(x1 + 340, dy3 - 2, 22, 22, "<", function() self.cur.domainOffX = self.cur.domainOffX - 2; self.dirty = true end)
    ui:button(x1 + 364, dy3 - 2, 22, 22, ">", function() self.cur.domainOffX = self.cur.domainOffX + 2; self.dirty = true end)
    ui:button(x1 + 392, dy3 - 2, 22, 22, "^", function() self.cur.domainOffY = self.cur.domainOffY - 2; self.dirty = true end)
    ui:button(x1 + 416, dy3 - 2, 22, 22, "v", function() self.cur.domainOffY = self.cur.domainOffY + 2; self.dirty = true end)
    local dy4 = dy3 + 50
    self.fDomReduce = num(x1, dy4, "Dano recebido -% (mapa do domínio)", d.domainDmgReduce)

    ui:button(x2, 620, 120, 32, "SALVAR", function() self:save() end)
    ui:button(x2 + 134, 620, 120, 32, "Limpar/Deletar", function() self:clearSpell() end)
end

function SpellEditor:cyc(key, dd, mod)
    self.cur[key] = ((self.cur[key] or 0) + dd) % mod; self.dirty = true
end
function SpellEditor:cycSel(key, dd)
    local cur
    if key == "icon" then cur = self:iconV()
    elseif key == "castAnim" then cur = self:castAnimV()
    elseif key == "domainAnim" then cur = self:domainAnimV()
    elseif key == "domainFinalAnim" then cur = self:domainFinalAnimV()
    elseif key == "domainTickAnim" then cur = self:domainTickAnimV()
    else cur = self:spellAnimV() end
    self.cur[key] = math.max(0, cur + dd); self.dirty = true
end

function SpellEditor:gather()
    local od = self.defs[self.selected] or {}
    return {
        num = self.selected, name = self.fName.value, desc = self.fDesc.value, sound = self.fSound.value,
        type = self.cur.type, mpCost = W.num(self.fMP, 0), levelReq = W.num(self.fLevel, 0),
        classReq = W.num(self.fClass, 0), castTime = W.num(self.fCast, 0), cdTime = W.num(self.fCD, 0),
        icon = self:iconV(), map = W.num(self.fWMap, 0), x = W.num(self.fWX, 0), y = W.num(self.fWY, 0),
        dir = self.cur.dir, vital = W.num(self.fVital, 0), duration = W.num(self.fDur, 0), interval = W.num(self.fInterval, 0),
        range = W.num(self.fRange, 0), isAoE = self.cur.isAoE, aoe = W.num(self.fAoe, 0),
        castAnim = self:castAnimV(), spellAnim = self:spellAnimV(), stunDuration = W.num(self.fStun, 0),
        accessReq = W.num(self.fAccess, 0), baseStat = self.cur.baseStat, reqTrans = W.num(self.fReqTrans, 0),
        reqDojutsu = W.num(self.fReqDoj, 0), reqVila = W.num(self.fReqVila, 0), isPush = self.cur.isPush,
        petNum = W.num(self.fPet, 0),
        domainAnim = self:domainAnimV(), domainDur = W.num(self.fDomDur, 0), domainPlace = self.cur.domainPlace,
        domainOffX = self.cur.domainOffX, domainOffY = self.cur.domainOffY, domainScale = W.num(self.fDomScale, 0),
        domainStat = W.num(self.fDomStat, 0), domainDot = W.num(self.fDomDot, 0), domainTickMs = W.num(self.fDomTick, 0),
        domainSpellPct = W.num(self.fDomPct, 0), domainScript = W.num(self.fDomScript, 0), domainTeleMode = self.cur.domainTeleMode,
        domainFinalAnim = self:domainFinalAnimV(),
        domainFixed = self.cur.domainFixed, domainTickAnim = self:domainTickAnimV(),
        say = self.fSay.value,
        projSpeed = W.num(self.fProjSpeed, 0), shape = self.cur.shape, requireDomain = W.num(self.fReqDomain, 0),
        domainDmgReduce = W.num(self.fDomReduce, 0),
    }
end

function SpellEditor:save()
    local d = self:gather()
    self.defs[self.selected] = d
    self.api.saveSpell(d)
    self.dirty = false
    self.status = ("Spell %d (%s) salva!"):format(d.num, d.name)
end

function SpellEditor:clearSpell()
    self.defs[self.selected] = { num = self.selected, name = "" }
    self.api.saveSpell({ num = self.selected, name = "" })
    self:buildUI()
    self.status = ("Spell %d limpa."):format(self.selected)
end

----------------------------------------------------------------------
function SpellEditor:inList(mx) return mx < LW end

function SpellEditor:mousepressed(mx, my, btn)
    if self:inList(mx) then
        if btn == 1 and my >= 40 then
            local idx = math.floor((my - 40 + self.scroll) / ROW) + 1
            if idx >= 1 and idx <= MAX then self:select(idx) end
        end
        return
    end
    -- arrastar a anim de permanência no frame view
    local b = self.fvBox
    if btn == 1 and b and mx >= b.x and mx < b.x + b.w and my >= b.y and my < b.y + b.h then
        self.fvDrag = true
        return
    end
    if self.ui then self.ui:mousepressed(mx, my, btn) end
end

function SpellEditor:mousemoved(_, _, dx, dy)
    if self.fvDrag then
        self.cur.domainOffX = (self.cur.domainOffX or 0) + (dx or 0)
        self.cur.domainOffY = (self.cur.domainOffY or 0) + (dy or 0)
        self.dirty = true
    end
end

function SpellEditor:mousereleased(_, _, btn)
    if btn == 1 then self.fvDrag = false end
end

function SpellEditor:wheelmoved(_, dy)
    local mx = love.mouse.getX()
    if self:inList(mx) then
        local _, h = love.graphics.getDimensions()
        local maxScroll = math.max(0, MAX * ROW - (h - 40))
        self.scroll = math.max(0, math.min(self.scroll - dy * ROW * 3, maxScroll))
    end
end

function SpellEditor:textinput(t) if self.ui then self.ui:textinput(t); self.dirty = true end end
function SpellEditor:keypressed(key)
    if self.ui and self.ui.focus then
        self.ui:keypressed(key)
        if key == "backspace" then self.dirty = true end
    end
end

----------------------------------------------------------------------
local function label(txt, x, y, r, g, bl)
    love.graphics.setColor(r or 0.7, g or 0.7, bl or 0.8)
    love.graphics.print(txt, x, y)
    love.graphics.setColor(1, 1, 1)
end

function SpellEditor:draw()
    local w, h = love.graphics.getDimensions()
    love.graphics.clear(0.08, 0.07, 0.11)

    love.graphics.setColor(0.11, 0.1, 0.15)
    love.graphics.rectangle("fill", 0, 0, LW, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Spells / Jutsus", 10, 12)
    love.graphics.setScissor(0, 40, LW, h - 40)
    for i = 1, MAX do
        local ry = 40 + (i - 1) * ROW - self.scroll
        if ry > -ROW and ry < h then
            if i == self.selected then
                love.graphics.setColor(0.35, 0.25, 0.7); love.graphics.rectangle("fill", 0, ry, LW, ROW)
            end
            local d = self.defs[i]
            local nm = (d and d.name ~= "" and d.name) or "-"
            love.graphics.setColor(d and d.name ~= "" and 1 or 0.5, 1, 1)
            love.graphics.print(i .. ": " .. nm, 8, ry + 3)
        end
    end
    love.graphics.setScissor()
    love.graphics.setColor(1, 1, 1)

    if not self.loaded then love.graphics.print(self.status, LW + 30, 60); return end

    local x1, x2, x3 = LW + 30, LW + 360, LW + 690
    love.graphics.print("EDITOR DE SPELL  —  #" .. self.selected, x1, 12)
    if self.dirty then label("* nao salvo", x1 + 250, 12, 1, 0.7, 0.3) end
    local t = love.timer.getTime()

    -- coluna 2 rótulos/valores
    label("Tipo:", x2 + 28, 72); label(TYPES[self.cur.type] or "?", x2 + 70, 72, 0.7, 0.9, 1)
    label("Stat base:", x2 + 28, 124); label(STATS[self.cur.baseStat] or "?", x2 + 96, 124, 0.7, 0.9, 1)
    label("Ícone: " .. self:iconV(), x2 + 28, 176)
    if self:iconV() > 0 then SpellGfx.draw(self:iconV(), x2 + 110, 168, 26) end
    label("Forma:", x2 + 28, 432); label(SHAPES[self.cur.shape] or "?", x2 + 82, 432, 0.7, 0.9, 1)

    -- coluna 3: animações com preview
    label("Cast Anim:", x3 + 28, 64); label(Anim.name(self:castAnimV()), x3 + 28, 80, 0.8, 1, 0.8)
    love.graphics.setColor(0.3, 0.3, 0.45); love.graphics.rectangle("line", x3 + 96, 96, 52, 52); love.graphics.setColor(1, 1, 1)
    if self:castAnimV() > 0 then Anim.draw(self:castAnimV(), x3 + 122, 122, t, 0.7) end
    label("Spell Anim:", x3 + 28, 152); label(Anim.name(self:spellAnimV()), x3 + 28, 168, 0.8, 1, 0.8)
    love.graphics.setColor(0.3, 0.3, 0.45); love.graphics.rectangle("line", x3 + 96, 184, 52, 52); love.graphics.setColor(1, 1, 1)
    if self:spellAnimV() > 0 then Anim.draw(self:spellAnimV(), x3 + 122, 210, t, 0.7) end
    label("Dir warp:", x3 + 158, 290); label(DIRS[self.cur.dir] or "?", x3 + 158, 306, 0.8, 0.8, 1)

    -- ---- painel de DOMÍNIO + frame view ----
    local domActive = (self.cur.type == 9)
    label("DOMÍNIO " .. (domActive and "(ATIVO p/ este tipo)" or "(tipo atual não é Domínio)"),
        x1, 452, domActive and 0.8 or 0.5, 0.7, domActive and 1 or 0.6)
    label("Perm: " .. Anim.name(self:domainAnimV()) .. "   Final: " .. Anim.name(self:domainFinalAnimV())
        .. "   Tick: " .. Anim.name(self:domainTickAnimV()), x1 + 250, 452, 0.8, 1, 0.8)

    -- frame view: posiciona a anim de permanência relativa ao personagem (arraste)
    local fvx, fvy, fvw, fvh = x3, 452, 270, 156
    self.fvBox = { x = fvx, y = fvy, w = fvw, h = fvh }
    love.graphics.setColor(0.12, 0.12, 0.18); love.graphics.rectangle("fill", fvx, fvy, fvw, fvh)
    label("Frame view — arraste a anim", fvx + 6, fvy - 16, 0.7, 0.7, 0.85)
    local cx, cy = fvx + fvw / 2, fvy + fvh * 0.66
    local dscale = (W.num(self.fDomScale, 100) > 0 and W.num(self.fDomScale, 100) or 100) / 100
    local da = self:domainAnimV()
    love.graphics.setScissor(fvx, fvy, fvw, fvh)
    if da > 0 and Anim.exists(da) then -- anim por baixo (atrás/área)
        Anim.draw(da, cx + self.cur.domainOffX, cy + self.cur.domainOffY, t, dscale)
    end
    love.graphics.setColor(0.3, 0.7, 1, 0.85); love.graphics.rectangle("fill", cx - 11, cy - 38, 22, 38) -- personagem ref
    love.graphics.setColor(1, 1, 1)
    love.graphics.setScissor()
    love.graphics.setColor(self.fvDrag and 1 or 0.4, 0.7, 1, 0.9); love.graphics.rectangle("line", fvx, fvy, fvw, fvh)
    love.graphics.setColor(1, 1, 1)
    label(("off %d,%d  escala %d%%  %s"):format(self.cur.domainOffX, self.cur.domainOffY,
        W.num(self.fDomScale, 100), TELE_MODES[self.cur.domainTeleMode] or ""), fvx, fvy + fvh + 4, 0.7, 0.8, 0.9)

    self.ui:draw()

    love.graphics.setColor(0.7, 1, 0.7); love.graphics.print(self.status, x1, h - 26)
    label("Cast/Spell Anim escolhem do catálogo de Animações  |  SALVAR  |  INSERT/ESC volta", x1, h - 46, 0.6, 0.6, 0.75)
    love.graphics.setColor(1, 1, 1)
end

return SpellEditor
