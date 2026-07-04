-- Editor de Quest (~frmEditor_Quest): lista 1..255 à esquerda + propriedades
-- (nome, descrição, falas, requisitos, 5 tarefas, recompensas) + Salvar/Limpar.
-- Usa Quest.readDef/writeDef p/ serialização (mesma ordem do servidor).

local W = require("src.widgets")
local Skin = require("src.skin")
local Quest = require("src.quest")
local Picker = require("src.picker")
local ItemDB = require("src.itemdb")
local NpcDB = require("src.npcdb")
local SpellDB = require("src.spelldb")

local MAX = 255
local LW = 230
local ROW = 22

local TASK_NAMES = { [0] = "Nenhuma", "Matar NPC", "Coletar item", "Falar c/ NPC", "Atingir level",
    "Ir ao mapa", "Matar jogadores", "Aprender técnica inata" }

local QuestEditor = {}
QuestEditor.__index = QuestEditor

function QuestEditor.new(api)
    local self = setmetatable({}, QuestEditor)
    self.api = api        -- { saveQuest = fn(def) }
    self.defs = {}
    self.selected = 1
    self.scroll = 0
    self.loaded = false
    self.dirty = false
    self.cur = { taskType = {} }
    self.status = "Carregando catálogo..."
    return self
end

-- recebe o catálogo já desserializado (tabela [num]=def) do main.lua
function QuestEditor:setDefs(defs)
    self.defs = defs or {}
    self.loaded = true
    self:select(self.selected)
    self.status = "Catálogo de quests carregado."
end

function QuestEditor:select(num)
    self.selected = math.max(1, math.min(MAX, num))
    self:buildUI()
end

function QuestEditor:buildUI()
    local d = self.defs[self.selected] or { num = self.selected, tasks = {} }
    self.dirty = false
    self.cur = { repeatable = d.repeatable or 0, taskType = {} }
    for i = 1, Quest.MAX_TASKS do
        self.cur.taskType[i] = (d.tasks[i] and d.tasks[i].type) or 0
    end
    local ui = W.newManager(); self.ui = ui
    local x1, x2 = LW + 30, LW + 360

    ui:button(x1 + 250, 8, 30, 24, "<<", function() self:select(self.selected - 1) end)
    ui:button(x1 + 284, 8, 30, 24, ">>", function() self:select(self.selected + 1) end)

    -- coluna 1: textos e requisitos
    self.fName = ui:field(x1, 56, 300, 24, "Nome", d.name or "")
    self.fDesc = ui:field(x1, 108, 300, 24, "Descrição (resumo)", d.desc or "")
    self.fOffer = ui:field(x1, 160, 300, 24, "Fala ao oferecer", d.offerMsg or "")
    self.fComplete = ui:field(x1, 212, 300, 24, "Fala ao concluir", d.completeMsg or "")

    local function num(px, yy, label, val)
        return ui:field(px, yy, 100, 22, label, val or 0, true)
    end
    self.fReqLevel = num(x1, 280, "Req. level", d.reqLevel)
    self.fReqQuest = num(x1 + 130, 280, "Req. quest #", d.reqQuest)
    self.fGiver = num(x1, 332, "NPC giver #", d.giverNpc)
    ui:button(x1 + 102, 332, 26, 22, "...", function()
        Picker.openNpcs(function(n) self.fGiver.value = tostring(n) end)
    end)
    self.bRepeat = { x = x1 + 134, y = 332 }
    ui:button(x1 + 134, 332, 126, 22, "", function() self:toggleRepeat() end) -- label desenhado no draw

    -- recompensas
    self.fRExp = num(x1, 404, "Recompensa EXP", d.rewardExp)
    self.fRItem = num(x1 + 130, 404, "Item #", d.rewardItem)
    ui:button(x1 + 232, 404, 26, 22, "...", function()
        Picker.openItems(function(n) self.fRItem.value = tostring(n) end)
    end)
    self.fRItemQty = num(x1, 456, "Item qtd", d.rewardItemQty)
    self.fRSpell = num(x1 + 130, 456, "Técnica #", d.rewardSpell)
    ui:button(x1 + 232, 456, 26, 22, "...", function()
        Picker.openSpells(function(n) self.fRSpell.value = tostring(n) end)
    end)
    self.fScript = num(x1, 508, "Script ao concluir #", d.script)

    -- coluna 2: 5 tarefas
    self.fTarget, self.fAmount = {}, {}
    for i = 1, Quest.MAX_TASKS do
        local ty = 56 + (i - 1) * 88
        ui:button(x2, ty, 24, 22, "<", (function(k) return function() self:cycleTask(k, -1) end end)(i))
        ui:button(x2 + 250, ty, 24, 22, ">", (function(k) return function() self:cycleTask(k, 1) end end)(i))
        self.fTarget[i] = num(x2, ty + 38, "Alvo (npc/item)", d.tasks[i] and d.tasks[i].target)
        -- seletor do alvo conforme o tipo da tarefa (npc p/ matar/falar, item p/ coletar)
        ui:button(x2 + 102, ty + 38, 26, 22, "...", (function(field, k)
            return function()
                local tt = self.cur.taskType[k]
                if tt == Quest.TASK_KILL or tt == Quest.TASK_TALK then
                    Picker.openNpcs(function(n) field.value = tostring(n) end)
                elseif tt == Quest.TASK_GATHER then
                    Picker.openItems(function(n) field.value = tostring(n) end)
                elseif tt == Quest.TASK_SPELL then
                    Picker.openSpells(function(n) field.value = tostring(n) end)
                end
            end
        end)(self.fTarget[i], i))
        self.fAmount[i] = num(x2 + 130, ty + 38, "Quantidade", d.tasks[i] and d.tasks[i].amount)
    end

    ui:button(x2, 560, 120, 32, "SALVAR", function() self:save() end)
    ui:button(x2 + 134, 560, 120, 32, "Limpar", function() self:clear() end)
end

function QuestEditor:toggleRepeat()
    self.cur.repeatable = (self.cur.repeatable == 0) and 1 or 0
    self.dirty = true
end
function QuestEditor:cycleTask(i, d)
    self.cur.taskType[i] = (self.cur.taskType[i] + d) % 8
    self.dirty = true
end

function QuestEditor:gather()
    local tasks = {}
    for i = 1, Quest.MAX_TASKS do
        tasks[i] = { type = self.cur.taskType[i], target = W.num(self.fTarget[i], 0), amount = W.num(self.fAmount[i], 0) }
    end
    return {
        num = self.selected,
        name = self.fName.value, desc = self.fDesc.value,
        offerMsg = self.fOffer.value, progressMsg = "", completeMsg = self.fComplete.value,
        repeatable = self.cur.repeatable,
        reqLevel = W.num(self.fReqLevel, 0), reqQuest = W.num(self.fReqQuest, 0),
        giverNpc = W.num(self.fGiver, 0), tasks = tasks,
        rewardExp = W.num(self.fRExp, 0), rewardItem = W.num(self.fRItem, 0),
        rewardItemQty = W.num(self.fRItemQty, 0), rewardSpell = W.num(self.fRSpell, 0),
        script = W.num(self.fScript, 0),
    }
end

function QuestEditor:save()
    local d = self:gather()
    self.defs[self.selected] = d
    self.api.saveQuest(d)
    self.dirty = false
    self.status = ("Quest %d (%s) salva!"):format(d.num, d.name)
end

function QuestEditor:clear()
    local d = { num = self.selected, name = "", tasks = {} }
    self.defs[self.selected] = d
    self.api.saveQuest(d)
    self:buildUI()
    self.status = ("Quest %d limpa."):format(self.selected)
end

----------------------------------------------------------------------
function QuestEditor:inList(mx) return mx < LW end

function QuestEditor:mousepressed(mx, my, btn)
    if self:inList(mx) then
        if btn == 1 and my >= 40 then
            local idx = math.floor((my - 40 + self.scroll) / ROW) + 1
            if idx >= 1 and idx <= MAX then self:select(idx) end
        end
        return
    end
    if self.ui then self.ui:mousepressed(mx, my, btn) end
end

function QuestEditor:mousereleased() end
function QuestEditor:mousemoved() end

function QuestEditor:wheelmoved(_, dy)
    if self:inList(love.mouse.getX()) then
        local _, h = love.graphics.getDimensions()
        local maxScroll = math.max(0, MAX * ROW - (h - 40))
        self.scroll = math.max(0, math.min(self.scroll - dy * ROW * 3, maxScroll))
    end
end

function QuestEditor:textinput(t)
    if self.ui then self.ui:textinput(t); self.dirty = true end
end
function QuestEditor:keypressed(key)
    if self.ui and self.ui.focus then
        self.ui:keypressed(key)
        if key == "backspace" then self.dirty = true end
    end
end

----------------------------------------------------------------------
function QuestEditor:draw()
    local w, h = love.graphics.getDimensions()
    Skin.screenBg()

    -- lista
    love.graphics.setColor(0.1, 0.1, 0.14)
    love.graphics.rectangle("fill", 0, 0, LW, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("QUESTS", 10, 12)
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
    love.graphics.print("EDITOR DE QUEST  —  Quest #" .. self.selected, x1, 12)
    if self.dirty then
        love.graphics.setColor(1, 0.7, 0.3); love.graphics.print("* nao salvo", x1 + 320, 12); love.graphics.setColor(1, 1, 1)
    end
    -- títulos das tarefas + tipo atual
    love.graphics.setColor(0.6, 0.9, 1)
    love.graphics.print("TAREFAS (até 5):", x2, 36)
    love.graphics.setColor(1, 1, 1)
    for i = 1, Quest.MAX_TASKS do
        local ty = 56 + (i - 1) * 88
        love.graphics.setColor(1, 1, 0.6)
        love.graphics.print(("%d) %s"):format(i, TASK_NAMES[self.cur.taskType[i]] or "?"), x2 + 30, ty + 4)
        love.graphics.setColor(1, 1, 1)
    end

    self.ui:draw()

    -- rótulo do toggle repetível: DEPOIS do ui:draw (senão o botão pinta por cima)
    if self.bRepeat then
        love.graphics.setColor(0.85, 0.85, 0.95)
        love.graphics.print("Repetível: " .. (self.cur.repeatable == 1 and "SIM" or "não"), self.bRepeat.x + 10, self.bRepeat.y + 4)
        love.graphics.setColor(1, 1, 1)
    end

    -- nomes resolvidos (giver/recompensas/alvos das tarefas)
    love.graphics.setColor(0.7, 0.9, 0.7)
    if self.fGiver then love.graphics.print(NpcDB.name(W.num(self.fGiver, 0)), x1, 358) end
    if self.fRItem then love.graphics.print(ItemDB.name(W.num(self.fRItem, 0)), x1 + 130, 430) end
    if self.fRSpell then love.graphics.print(SpellDB.name(W.num(self.fRSpell, 0)), x1 + 130, 482) end
    for i = 1, Quest.MAX_TASKS do
        local ty = 56 + (i - 1) * 88
        local tt = self.cur.taskType[i]
        local nm
        if tt == Quest.TASK_KILL or tt == Quest.TASK_TALK then nm = NpcDB.name(W.num(self.fTarget[i], 0))
        elseif tt == Quest.TASK_GATHER then nm = ItemDB.name(W.num(self.fTarget[i], 0))
        elseif tt == Quest.TASK_SPELL then nm = SpellDB.name(W.num(self.fTarget[i], 0))
        elseif tt == Quest.TASK_MAP then nm = "Mapa " .. W.num(self.fTarget[i], 0) end
        if nm then love.graphics.print(nm, x2 + 130, ty + 62) end
    end
    love.graphics.setColor(1, 1, 1)

    love.graphics.setColor(0.7, 1, 0.7)
    love.graphics.print(self.status, x1, h - 26)
    love.graphics.setColor(0.6, 0.6, 0.75)
    love.graphics.print("Clique numa quest  |  o NPC giver oferece/entrega ao interagir (F)  |  INSERT/ESC volta", x1, h - 46)
    love.graphics.setColor(1, 1, 1)
    Picker.draw() -- seletor por cima do editor
end

return QuestEditor
