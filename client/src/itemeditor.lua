-- Editor de Item (fiel ao frmEditor_Item do VB6): lista 1..255 à esquerda +
-- propriedades (nome, desc, som, tipo, pic, data1-3, requisitos, bônus, stats,
-- raridade, bind) + Salvar/Limpar. Espelha a estrutura do npceditor.lua.

local W = require("src.widgets")
local Skin = require("src.skin")
local ItemGfx = require("src.itemgfx")
local Picker = require("src.picker")

local MAX = 255
local LW = 230  -- largura da lista
local ROW = 22

local ITEM_TYPES = {
    [0] = "Nenhum", [1] = "Arma", [2] = "Armadura", [3] = "Capacete",
    [4] = "Escudo", [5] = "Consumível", [6] = "Chave", [7] = "Moeda",
    [8] = "Magia", [9] = "Script",
}
local NTYPES = 10
local BIND = { [0] = "Nenhum", [1] = "Ao pegar", [2] = "Ao equipar" }
local NBIND = 3
local RARITY = { [0] = "Comum", [1] = "Incomum", [2] = "Raro", [3] = "Épico", [4] = "Lendário" }
local NRARITY = 5
-- dica do significado de Data1-3 por tipo (fiel ao uso do Eclipse/NIP)
local DATA_HINT = {
    [1] = "Dano / -- / --",
    [2] = "Defesa / -- / --",
    [3] = "Defesa / -- / --",
    [4] = "Defesa / -- / --",
    [5] = "Efeito / valor / --",
    [6] = "-- / -- / --",
}

local ItemEditor = {}
ItemEditor.__index = ItemEditor

-- (de)serialização — MESMA ordem do servidor (writeItemDef/readItemDef em item.go)
function ItemEditor.readDef(b)
    local d = {}
    d.num = b:readInt32(); d.name = b:readString(); d.desc = b:readString(); d.sound = b:readString()
    d.pic = b:readInt32(); d.type = b:readByte()
    d.data1 = b:readInt32(); d.data2 = b:readInt32(); d.data3 = b:readInt32()
    d.classReq = b:readInt32(); d.accessReq = b:readInt32(); d.levelReq = b:readInt32()
    d.price = b:readInt32()
    d.addStat = {}; for i = 1, 5 do d.addStat[i] = b:readByte() end
    d.statReq = {}; for i = 1, 5 do d.statReq[i] = b:readByte() end
    d.rarity = b:readByte(); d.speed = b:readInt32(); d.handed = b:readInt32(); d.bindType = b:readByte()
    d.animation = b:readInt32(); d.paperdoll = b:readInt32()
    d.addHp = b:readInt32(); d.addMp = b:readInt32(); d.addExp = b:readInt32()
    d.castSpell = b:readInt32(); d.instaCast = b:readByte(); d.stunDuration = b:readInt32()
    return d
end

function ItemEditor.writeDef(b, d)
    b:writeInt32(d.num); b:writeString(d.name or ""); b:writeString(d.desc or ""); b:writeString(d.sound or "")
    b:writeInt32(d.pic or 0); b:writeByte(d.type or 0)
    b:writeInt32(d.data1 or 0); b:writeInt32(d.data2 or 0); b:writeInt32(d.data3 or 0)
    b:writeInt32(d.classReq or 0); b:writeInt32(d.accessReq or 0); b:writeInt32(d.levelReq or 0)
    b:writeInt32(d.price or 0)
    for i = 1, 5 do b:writeByte((d.addStat and d.addStat[i]) or 0) end
    for i = 1, 5 do b:writeByte((d.statReq and d.statReq[i]) or 0) end
    b:writeByte(d.rarity or 0); b:writeInt32(d.speed or 0); b:writeInt32(d.handed or 0); b:writeByte(d.bindType or 0)
    b:writeInt32(d.animation or 0); b:writeInt32(d.paperdoll or 0)
    b:writeInt32(d.addHp or 0); b:writeInt32(d.addMp or 0); b:writeInt32(d.addExp or 0)
    b:writeInt32(d.castSpell or 0); b:writeByte(d.instaCast or 0); b:writeInt32(d.stunDuration or 0)
end

function ItemEditor.new(api)
    local self = setmetatable({}, ItemEditor)
    self.api = api      -- { saveItem = fn(def) }
    self.defs = {}
    self.selected = 1
    self.scroll = 0
    self.loaded = false
    self.dirty = false
    self.cur = { type = 0, rarity = 0, bindType = 0 }
    self.status = "Carregando catálogo..."
    return self
end

function ItemEditor:onDefs(b)
    local n = b:readInt32()
    local list = {}
    for _ = 1, n do
        local d = ItemEditor.readDef(b)
        list[d.num] = d
    end
    self:setDefs(list)
end

-- recebe a lista já parseada (compartilhada com o catálogo global ItemDB)
function ItemEditor:setDefs(list)
    self.defs = list
    self.loaded = true
    self:select(self.selected)
    self.status = "Catálogo carregado."
end

function ItemEditor:select(num)
    self.selected = math.max(1, math.min(MAX, num))
    self:buildUI()
end

----------------------------------------------------------------------
function ItemEditor:buildUI()
    local d = self.defs[self.selected] or { num = self.selected }
    self.cur = { type = d.type or 0, rarity = d.rarity or 0, bindType = d.bindType or 0 }
    self.dirty = false
    local ui = W.newManager(); self.ui = ui
    local x1, x2 = LW + 30, LW + 360

    ui:button(x1 + 230, 8, 30, 24, "<<", function() self:select(self.selected - 1) end, "Item anterior")
    ui:button(x1 + 264, 8, 30, 24, ">>", function() self:select(self.selected + 1) end, "Próximo item")

    self.fName = ui:field(x1, 70, 280, 24, "Nome", d.name or "", false, false,
        "Nome do item (aparece no jogo e nos seletores)")
    self.fDesc = ui:field(x1, 126, 280, 24, "Descrição", d.desc or "", false, false,
        "Texto de ajuda mostrado ao jogador")
    self.fSound = ui:field(x1, 182, 232, 24, "Som (arquivo)", d.sound or "", false, false,
        "Som tocado ao usar/equipar. Clique em ♪ para escolher da pasta de sons")
    ui:button(x1 + 240, 182, 40, 24, "♪", function()
        Picker.openSounds(function(name) self.fSound.value = name; self.dirty = true end)
    end, "Escolher um som da pasta assets/sound")

    local function num(px, yy, label, val, tip)
        return ui:field(px, yy, 90, 22, label, val or 0, true, false, tip)
    end
    local y = 240
    self.fPrice = num(x1, y, "Preço", d.price, "Preço base de compra/venda")
    self.fLevelReq = num(x1 + 130, y, "Level req", d.levelReq, "Level mínimo para usar/equipar"); y = y + 52
    self.fClassReq = num(x1, y, "Classe req", d.classReq, "Classe exigida (0 = qualquer)")
    self.fAddHp = num(x1 + 130, y, "+HP", d.addHp, "Bônus de HP máximo ao equipar"); y = y + 52
    self.fAddMp = num(x1, y, "+EA", d.addMp, "Bônus de EA máxima ao equipar")
    self.fAddExp = num(x1 + 130, y, "+EXP", d.addExp, "EXP concedida ao usar (consumível)"); y = y + 52
    -- stats de bônus (Add_Stat)
    local as = d.addStat or {}
    self.fStr = num(x1, y, "+Str", as[1], "Bônus de Força ao equipar")
    self.fEnd = num(x1 + 130, y, "+End", as[2], "Bônus de Endurance ao equipar"); y = y + 52
    self.fInt = num(x1, y, "+Int", as[3], "Bônus de Inteligência ao equipar")
    self.fAgi = num(x1 + 130, y, "+Agi", as[4], "Bônus de Agilidade ao equipar"); y = y + 52
    self.fWill = num(x1, y, "+Will", as[5], "Bônus de Vontade ao equipar")

    -- coluna 2: tipo / pic / data1-3 / raridade / bind
    ui:button(x2, 86, 26, 24, "<", function() self:cycleType(-1) end, "Tipo anterior")
    ui:button(x2 + 224, 86, 26, 24, ">", function() self:cycleType(1) end, "Próximo tipo de item")
    -- pic/ícone: setas + campo numérico (digite p/ pular) + preview desenhado no draw
    ui:button(x2, 150, 26, 24, "<", function() self:cyclePic(-1) end, "Ícone anterior")
    ui:button(x2 + 224, 150, 26, 24, ">", function() self:cyclePic(1) end, "Próximo ícone")
    self.fPic = ui:field(x2 + 32, 150, 70, 24, nil, d.pic or 0, true, false,
        "Digite o número do ícone para pular direto (assets/items/N)")

    self.fData1 = num(x2, 220, "Data1", d.data1, "Valor 1 — significado depende do tipo (veja a dica)")
    self.fData2 = num(x2 + 130, 220, "Data2", d.data2, "Valor 2 — significado depende do tipo")
    self.fData3 = num(x2, 272, "Data3", d.data3, "Valor 3 — significado depende do tipo")
    self.fHanded = num(x2 + 130, 272, "Mãos (1/2)", d.handed, "Arma: 1 = uma mão, 2 = duas mãos")

    ui:button(x2, 360, 26, 24, "<", function() self:cycleRarity(-1) end, "Raridade anterior")
    ui:button(x2 + 224, 360, 26, 24, ">", function() self:cycleRarity(1) end, "Próxima raridade")
    ui:button(x2, 416, 26, 24, "<", function() self:cycleBind(-1) end, "Vínculo anterior")
    ui:button(x2 + 224, 416, 26, 24, ">", function() self:cycleBind(1) end, "Próximo tipo de vínculo")

    ui:button(x2, 620, 120, 32, "SALVAR", function() self:save() end, "Salva o item no servidor")
    ui:button(x2 + 134, 620, 120, 32, "Limpar/Deletar", function() self:clearItem() end,
        "Apaga a definição deste item (vira slot vazio)")
end

-- pic é lido do campo numérico fPic (digitável), com fallback ao def salvo
function ItemEditor:picValue()
    local d = self.defs[self.selected]
    local base = (d and d.pic) or 0
    if self.fPic then return math.max(0, W.num(self.fPic, base)) end
    return base
end

function ItemEditor:cycleType(dd) self.cur.type = (self.cur.type + dd) % NTYPES; self.dirty = true end
function ItemEditor:cyclePic(dd)
    local v = math.max(0, self:picValue() + dd)
    if self.fPic then self.fPic.value = tostring(v) end
    self.dirty = true
end
function ItemEditor:cycleRarity(dd) self.cur.rarity = (self.cur.rarity + dd) % NRARITY; self.dirty = true end
function ItemEditor:cycleBind(dd) self.cur.bindType = (self.cur.bindType + dd) % NBIND; self.dirty = true end

function ItemEditor:gather()
    local od = self.defs[self.selected] or {}
    return {
        num = self.selected,
        name = self.fName.value, desc = self.fDesc.value, sound = self.fSound.value,
        pic = self:picValue(), type = self.cur.type,
        data1 = W.num(self.fData1, 0), data2 = W.num(self.fData2, 0), data3 = W.num(self.fData3, 0),
        classReq = W.num(self.fClassReq, 0), accessReq = od.accessReq or 0, levelReq = W.num(self.fLevelReq, 0),
        price = W.num(self.fPrice, 0),
        addStat = { W.num(self.fStr, 0), W.num(self.fEnd, 0), W.num(self.fInt, 0), W.num(self.fAgi, 0), W.num(self.fWill, 0) },
        statReq = od.statReq or { 0, 0, 0, 0, 0 },
        rarity = self.cur.rarity, speed = od.speed or 0, handed = W.num(self.fHanded, 0), bindType = self.cur.bindType,
        animation = od.animation or 0, paperdoll = od.paperdoll or 0,
        addHp = W.num(self.fAddHp, 0), addMp = W.num(self.fAddMp, 0), addExp = W.num(self.fAddExp, 0),
        castSpell = od.castSpell or 0, instaCast = od.instaCast or 0, stunDuration = od.stunDuration or 0,
    }
end

function ItemEditor:save()
    local d = self:gather()
    self.defs[self.selected] = d
    self.api.saveItem(d)
    self.dirty = false
    self.status = ("Item %d (%s) salvo!"):format(d.num, d.name)
end

function ItemEditor:clearItem()
    local d = { num = self.selected, name = "", addStat = { 0, 0, 0, 0, 0 }, statReq = { 0, 0, 0, 0, 0 } }
    self.defs[self.selected] = d
    self.api.saveItem(d)
    self:buildUI()
    self.status = ("Item %d limpo."):format(self.selected)
end

----------------------------------------------------------------------
function ItemEditor:inList(mx) return mx < LW end

function ItemEditor:mousepressed(mx, my, btn)
    if self:inList(mx) then
        if btn == 1 and my >= 40 then
            local idx = math.floor((my - 40 + self.scroll) / ROW) + 1
            if idx >= 1 and idx <= MAX then self:select(idx) end
        end
        return
    end
    if self.ui then self.ui:mousepressed(mx, my, btn) end
end

function ItemEditor:wheelmoved(_, dy)
    local mx = love.mouse.getX()
    if self:inList(mx) then
        local _, h = love.graphics.getDimensions()
        local maxScroll = math.max(0, MAX * ROW - (h - 40))
        self.scroll = math.max(0, math.min(self.scroll - dy * ROW * 3, maxScroll))
    end
end

function ItemEditor:textinput(t)
    if self.ui then self.ui:textinput(t); self.dirty = true end
end
function ItemEditor:keypressed(key)
    if self.ui and self.ui.focus then
        self.ui:keypressed(key)
        if key == "backspace" then self.dirty = true end
    end
end

----------------------------------------------------------------------
function ItemEditor:draw()
    local w, h = love.graphics.getDimensions()
    Skin.screenBg()

    -- lista
    love.graphics.setColor(0.1, 0.1, 0.14)
    love.graphics.rectangle("fill", 0, 0, LW, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Itens", 10, 12)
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

    if not self.loaded then
        love.graphics.print(self.status, LW + 30, 60)
        return
    end

    local x1, x2 = LW + 30, LW + 360
    love.graphics.print("EDITOR DE ITEM  —  ITEM #" .. self.selected, x1, 12)
    if self.dirty then
        love.graphics.setColor(1, 0.7, 0.3)
        love.graphics.print("* nao salvo", x1 + 330, 12)
        love.graphics.setColor(1, 1, 1)
    end

    -- tipo
    love.graphics.print("Tipo:", x2, 66)
    love.graphics.setColor(1, 1, 0.6)
    love.graphics.print(ITEM_TYPES[self.cur.type] or "?", x2 + 34, 90)
    love.graphics.setColor(1, 1, 1)
    -- ícone (pic): rótulo + preview ao lado do campo numérico
    love.graphics.print("Ícone (pic):", x2, 130)
    local pv = self:picValue()
    local bxx, byy, bs = x2 + 138, 145, 34
    love.graphics.setColor(0.06, 0.06, 0.09)
    love.graphics.rectangle("fill", bxx, byy, bs, bs)
    love.graphics.setColor(0.3, 0.5, 0.9, 0.7)
    love.graphics.rectangle("line", bxx, byy, bs, bs)
    love.graphics.setColor(1, 1, 1)
    if not ItemGfx.draw(pv, bxx + 1, byy + 1, 1) then
        love.graphics.setColor(0.5, 0.5, 0.6)
        love.graphics.print("?", bxx + bs / 2 - 3, byy + bs / 2 - 8)
        love.graphics.setColor(1, 1, 1)
    end
    -- dica de data por tipo
    love.graphics.setColor(0.7, 0.7, 0.85)
    love.graphics.print("Data1/2/3 = " .. (DATA_HINT[self.cur.type] or "depende do tipo"), x2, 196)
    love.graphics.setColor(1, 1, 1)
    -- raridade
    love.graphics.print("Raridade:", x2, 340)
    love.graphics.setColor(1, 1, 0.6)
    love.graphics.print(RARITY[self.cur.rarity] or "?", x2 + 30, 364)
    love.graphics.setColor(1, 1, 1)
    -- bind
    love.graphics.print("Vínculo (bind):", x2, 396)
    love.graphics.setColor(1, 1, 0.6)
    love.graphics.print(BIND[self.cur.bindType] or "?", x2 + 30, 420)
    love.graphics.setColor(1, 1, 1)

    self.ui:draw()

    love.graphics.setColor(0.7, 1, 0.7)
    love.graphics.print(self.status, x1, h - 26)
    love.graphics.setColor(0.6, 0.6, 0.75)
    love.graphics.print("Clique num item  |  edite  |  SALVAR  |  INSERT/ESC volta", x1, h - 46)
    love.graphics.setColor(1, 1, 1)
    Picker.draw() -- seletor de som por cima do editor
end

return ItemEditor
