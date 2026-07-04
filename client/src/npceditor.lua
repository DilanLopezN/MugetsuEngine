-- Editor de NPC (fiel ao frmEditor_NPC do VB6): lista de NPCs à esquerda +
-- propriedades (nome, fala, sprite c/ preview, comportamento, level, hp, exp,
-- dano, range, spawn, stats, drop) + Salvar/Deletar.

local W = require("src.widgets")
local Skin = require("src.skin")
local Sprite = require("src.sprite")
local Picker = require("src.picker")
local ItemDB = require("src.itemdb")
local SpellDB = require("src.spelldb")
local ShopDB = require("src.shopdb")

local MAX = 255
local TILE = 32
local LW = 230        -- largura da lista
local ROW = 22

local BEHAVIOURS = {
    [0] = "Ataca a vista", [1] = "Ataca se atacado", [2] = "Amigavel",
    [3] = "Lojista", [4] = "Guarda", [5] = "Subordinado", [6] = "Boss",
}

local NpcEditor = {}
NpcEditor.__index = NpcEditor

-- (de)serialização da definição (mesma ordem do servidor)
function NpcEditor.readDef(b)
    local d = {}
    d.num = b:readInt32(); d.name = b:readString(); d.attackSay = b:readString()
    d.sound = b:readString(); d.sprite = b:readInt32(); d.spawnSecs = b:readInt32()
    d.behaviour = b:readByte(); d.range = b:readInt32()
    d.dropChance = b:readInt32(); d.dropItem = b:readInt32(); d.dropItemValue = b:readInt32()
    d.stat = {}; for i = 1, 5 do d.stat[i] = b:readByte() end
    d.hp = b:readInt32(); d.exp = b:readInt32(); d.animation = b:readInt32()
    d.damage = b:readInt32(); d.level = b:readInt32()
    d.script = b:readByte(); d.attackScript = b:readByte(); d.onSightScript = b:readByte()
    d.spellAnim = b:readInt32(); d.spellCD = b:readInt32(); d.shop = b:readInt32()
    d.castSpells = {}; d.castEvery = {}
    for i = 1, 3 do d.castSpells[i] = b:readInt32(); d.castEvery[i] = b:readInt32() end
    d.castRange = b:readInt32()
    return d
end

function NpcEditor.writeDef(b, d)
    b:writeInt32(d.num); b:writeString(d.name or ""); b:writeString(d.attackSay or "")
    b:writeString(d.sound or ""); b:writeInt32(d.sprite or 0); b:writeInt32(d.spawnSecs or 0)
    b:writeByte(d.behaviour or 0); b:writeInt32(d.range or 0)
    b:writeInt32(d.dropChance or 0); b:writeInt32(d.dropItem or 0); b:writeInt32(d.dropItemValue or 0)
    for i = 1, 5 do b:writeByte((d.stat and d.stat[i]) or 0) end
    b:writeInt32(d.hp or 0); b:writeInt32(d.exp or 0); b:writeInt32(d.animation or 0)
    b:writeInt32(d.damage or 0); b:writeInt32(d.level or 0)
    b:writeByte(d.script or 0); b:writeByte(d.attackScript or 0); b:writeByte(d.onSightScript or 0)
    b:writeInt32(d.spellAnim or 0); b:writeInt32(d.spellCD or 0); b:writeInt32(d.shop or 0)
    for i = 1, 3 do
        b:writeInt32((d.castSpells and d.castSpells[i]) or 0)
        b:writeInt32((d.castEvery and d.castEvery[i]) or 0)
    end
    b:writeInt32(d.castRange or 0)
end

function NpcEditor.new(api)
    local self = setmetatable({}, NpcEditor)
    self.api = api          -- { saveNpc=fn(def) }
    self.defs = {}          -- [num] = def
    self.selected = 1
    self.scroll = 0
    self.loaded = false
    self.cur = { sprite = 0, behaviour = 0 }
    self.previewDir = Sprite.DIR.DOWN -- direção mostrada no preview
    self.dirty = false               -- há edição não salva?
    self.status = "Carregando catálogo..."
    return self
end

local DIR_LABEL = { [Sprite.DIR.DOWN] = "Baixo", [Sprite.DIR.LEFT] = "Esq",
                    [Sprite.DIR.RIGHT] = "Dir", [Sprite.DIR.UP] = "Cima" }
local DIR_CYCLE = { Sprite.DIR.DOWN, Sprite.DIR.LEFT, Sprite.DIR.RIGHT, Sprite.DIR.UP }
function NpcEditor:cyclePreviewDir()
    local i = 1
    for k, v in ipairs(DIR_CYCLE) do if v == self.previewDir then i = k end end
    self.previewDir = DIR_CYCLE[(i % #DIR_CYCLE) + 1]
end

-- recebe o catálogo (S_NPC_DEFS)
-- recebe o catálogo já parseado (o main lê o buffer 1x: alimenta NpcDB + editor)
function NpcEditor:setDefs(map)
    self.defs = map or {}
    self.loaded = true
    self:select(self.selected)
    self.status = "Catálogo carregado."
end

function NpcEditor:select(num)
    self.selected = math.max(1, math.min(MAX, num))
    self:buildUI()
end

----------------------------------------------------------------------
function NpcEditor:buildUI()
    local d = self.defs[self.selected] or { num = self.selected }
    self.cur = { sprite = d.sprite or 0, behaviour = d.behaviour or 0 }
    self.dirty = false
    local ui = W.newManager(); self.ui = ui
    local x1, x2 = LW + 30, LW + 320

    -- navegação (anterior/próximo) no topo
    ui:button(x1 + 230, 8, 30, 24, "<<", function() self:select(self.selected - 1) end)
    ui:button(x1 + 264, 8, 30, 24, ">>", function() self:select(self.selected + 1) end)

    self.fName = ui:field(x1, 70, 250, 24, "Nome", d.name or "")
    self.fSay  = ui:field(x1, 126, 250, 24, "Fala ao atacar", d.attackSay or "")
    self.fSound = ui:field(x1, 182, 208, 24, "Som (arquivo)", d.sound or "")
    ui:button(x1 + 216, 182, 34, 24, "♪", function()
        Picker.openSounds(function(name) self.fSound.value = name; self.dirty = true end)
    end, "Escolher um som da pasta assets/sound")

    local function num(px, yy, label, val)
        return ui:field(px, yy, 90, 22, label, val or 0, true)
    end
    local y = 240
    self.fLevel = num(x1, y, "Level", d.level);  self.fHP = num(x1 + 130, y, "HP", d.hp);          y = y + 52
    self.fExp   = num(x1, y, "EXP", d.exp);       self.fDamage = num(x1 + 130, y, "Dano", d.damage); y = y + 52
    self.fRange = num(x1, y, "Range", d.range);   self.fSpawn = num(x1 + 130, y, "Spawn(s)", d.spawnSecs); y = y + 52
    -- stats
    local st = d.stat or {}
    self.fStr = num(x1, y, "Str", st[1]); self.fEnd = num(x1 + 130, y, "End", st[2]); y = y + 52
    self.fInt = num(x1, y, "Int", st[3]); self.fAgi = num(x1 + 130, y, "Agi", st[4]); y = y + 52
    self.fWill = num(x1, y, "Will", st[5]); y = y + 52
    -- scripts (nº no registry do servidor): morte / ao atacar / ao ver alvo
    self.fScript = num(x1, y, "Script morte", d.script)
    self.fAttackScript = num(x1 + 130, y, "Script atk", d.attackScript); y = y + 52
    self.fOnSight = num(x1, y, "Script visão", d.onSightScript)

    -- coluna 2: comportamento, sprite, drop
    ui:button(x2, 86, 26, 24, "<", function() self:cycleBehaviour(-1) end)
    ui:button(x2 + 224, 86, 26, 24, ">", function() self:cycleBehaviour(1) end)
    ui:button(x2, 142, 26, 24, "<", function() self:cycleSprite(-1) end)
    ui:button(x2 + 224, 142, 26, 24, ">", function() self:cycleSprite(1) end)
    -- girar preview do sprite
    ui:button(x2 + 196, 248, 54, 24, "girar", function() self:cyclePreviewDir() end)

    self.fDropItem   = num(x2, 320, "Drop item", d.dropItem)
    ui:button(x2 + 94, 320, 30, 22, "...", function()
        Picker.openItems(function(n) self.fDropItem.value = tostring(n) end)
    end)
    self.fDropChance = num(x2 + 130, 320, "Chance 1/", d.dropChance)
    self.fDropValue  = num(x2, 372, "Drop qtd", d.dropItemValue)
    self.fShop       = num(x2 + 130, 372, "Loja (lojista)", d.shop)
    ui:button(x2 + 224, 372, 30, 22, "...", function()
        Picker.openShops(function(n) self.fShop.value = tostring(n) end)
    end)

    -- magias do NPC: 3 slots (nº da spell + recarga em ms) + alcance de conjuração
    local cs, ce = d.castSpells or {}, d.castEvery or {}
    self.fSpell, self.fCd = {}, {}
    local my = 446
    for i = 1, 3 do
        self.fSpell[i] = num(x2, my, "Magia " .. i .. " #", cs[i])
        ui:button(x2 + 94, my, 30, 22, "...", (function(field)
            return function() Picker.openSpells(function(n) field.value = tostring(n) end) end
        end)(self.fSpell[i]))
        self.fCd[i]    = num(x2 + 130, my, "recarga ms", ce[i])
        my = my + 50
    end
    self.fCastRange = num(x2, my, "Alcance magia", d.castRange)

    ui:button(x2, 620, 120, 32, "SALVAR", function() self:save() end)
    ui:button(x2 + 134, 620, 120, 32, "Limpar/Deletar", function() self:clearNpc() end)
end

function NpcEditor:cycleBehaviour(dd)
    self.cur.behaviour = (self.cur.behaviour + dd) % 7
    self.dirty = true
end
function NpcEditor:cycleSprite(dd)
    self.cur.sprite = math.max(0, math.min(MAX, self.cur.sprite + dd))
    self.dirty = true
end

function NpcEditor:gather()
    local od = self.defs[self.selected] or {}
    return {
        num = self.selected,
        name = self.fName.value, attackSay = self.fSay.value, sound = self.fSound.value,
        sprite = self.cur.sprite, spawnSecs = W.num(self.fSpawn, 0), behaviour = self.cur.behaviour,
        range = W.num(self.fRange, 0),
        dropChance = W.num(self.fDropChance, 0), dropItem = W.num(self.fDropItem, 0),
        dropItemValue = W.num(self.fDropValue, 0),
        stat = { W.num(self.fStr, 0), W.num(self.fEnd, 0), W.num(self.fInt, 0), W.num(self.fAgi, 0), W.num(self.fWill, 0) },
        hp = W.num(self.fHP, 0), exp = W.num(self.fExp, 0), animation = od.animation or 0,
        damage = W.num(self.fDamage, 0), level = W.num(self.fLevel, 0),
        script = W.num(self.fScript, 0), attackScript = W.num(self.fAttackScript, 0), onSightScript = W.num(self.fOnSight, 0),
        spellAnim = od.spellAnim or 0, spellCD = od.spellCD or 0, shop = W.num(self.fShop, 0),
        castSpells = { W.num(self.fSpell[1], 0), W.num(self.fSpell[2], 0), W.num(self.fSpell[3], 0) },
        castEvery = { W.num(self.fCd[1], 0), W.num(self.fCd[2], 0), W.num(self.fCd[3], 0) },
        castRange = W.num(self.fCastRange, 0),
    }
end

function NpcEditor:save()
    local d = self:gather()
    self.defs[self.selected] = d
    self.api.saveNpc(d)
    self.dirty = false
    self.status = ("NPC %d (%s) salvo!"):format(d.num, d.name)
end

function NpcEditor:clearNpc()
    local d = { num = self.selected, name = "", stat = {0,0,0,0,0} }
    self.defs[self.selected] = d
    self.api.saveNpc(d)
    self:buildUI()
    self.status = ("NPC %d limpo."):format(self.selected)
end

----------------------------------------------------------------------
-- input
----------------------------------------------------------------------
function NpcEditor:inList(mx) return mx < LW end

function NpcEditor:mousepressed(mx, my, btn)
    if self:inList(mx) then
        if btn == 1 and my >= 40 then
            local idx = math.floor((my - 40 + self.scroll) / ROW) + 1
            if idx >= 1 and idx <= MAX then self:select(idx) end
        end
        return
    end
    if self.ui then self.ui:mousepressed(mx, my, btn) end
end

function NpcEditor:wheelmoved(_, dy)
    local mx = love.mouse.getX()
    if self:inList(mx) then
        local _, h = love.graphics.getDimensions()
        local maxScroll = math.max(0, MAX * ROW - (h - 40))
        self.scroll = math.max(0, math.min(self.scroll - dy * ROW * 3, maxScroll))
    end
end

function NpcEditor:textinput(t)
    if self.ui then self.ui:textinput(t); self.dirty = true end
end
function NpcEditor:keypressed(key)
    if self.ui and self.ui.focus then
        self.ui:keypressed(key)
        if key == "backspace" then self.dirty = true end
        return
    end
end

----------------------------------------------------------------------
-- desenho
----------------------------------------------------------------------
function NpcEditor:draw()
    local w, h = love.graphics.getDimensions()
    Skin.screenBg()

    -- lista
    love.graphics.setColor(0.1, 0.1, 0.14)
    love.graphics.rectangle("fill", 0, 0, LW, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("NPCs", 10, 12)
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

    -- títulos / pickers / preview
    local x1, x2 = LW + 30, LW + 320
    love.graphics.print("EDITOR DE NPC  —  NPC #" .. self.selected, x1, 12)
    if self.dirty then
        love.graphics.setColor(1, 0.7, 0.3)
        love.graphics.print("* nao salvo", x1 + 300, 12)
        love.graphics.setColor(1, 1, 1)
    end
    love.graphics.print("Comportamento:", x2, 66)
    love.graphics.setColor(1, 1, 0.6)
    love.graphics.print(BEHAVIOURS[self.cur.behaviour] or "?", x2 + 30, 90)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Sprite: " .. self.cur.sprite, x2, 122)

    -- preview animado do sprite (andando, na direção escolhida)
    love.graphics.setColor(0.3, 0.4, 0.7)
    love.graphics.rectangle("line", x2 + 80, 140, 110, 140)
    love.graphics.setColor(1, 1, 1)
    if self.cur.sprite > 0 then
        Sprite.drawPreview(self.cur.sprite, x2 + 95, 155, 3, self.previewDir, true, love.timer.getTime())
    end
    love.graphics.setColor(0.7, 0.7, 0.85)
    love.graphics.print("Dir: " .. (DIR_LABEL[self.previewDir] or "?"), x2, 252)
    love.graphics.setColor(0.6, 0.9, 1)
    love.graphics.print("Magias (lança no alvo enquanto persegue):", x2, 412)
    love.graphics.setColor(1, 1, 1)

    self.ui:draw()
    -- nome do item de drop + nomes das técnicas escolhidas
    if self.fDropItem then
        love.graphics.setColor(0.7, 0.9, 0.7)
        love.graphics.print(ItemDB.name(W.num(self.fDropItem, 0)), LW + 320, 346)
        love.graphics.print(ShopDB.name(W.num(self.fShop, 0)), LW + 450, 398)
        local my = 446
        for i = 1, 3 do
            if self.fSpell[i] then
                love.graphics.print(SpellDB.name(W.num(self.fSpell[i], 0)), LW + 320 + 226, my + 4)
            end
            my = my + 50
        end
        love.graphics.setColor(1, 1, 1)
    end

    love.graphics.setColor(0.7, 1, 0.7)
    love.graphics.print(self.status, x1, h - 26)
    love.graphics.setColor(0.6, 0.6, 0.75)
    love.graphics.print("Clique num NPC na lista  |  edite  |  SALVAR  |  INSERT/ESC volta", x1, h - 46)
    love.graphics.setColor(1, 1, 1)
    Picker.draw() -- seletor de item por cima do editor
end

return NpcEditor
