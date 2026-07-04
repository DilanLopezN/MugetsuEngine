-- Quests no cliente: catálogo de defs (S_QUEST_DEFS), log do player (S_QUEST_LOG),
-- painel de missões (tecla J) e diálogo de oferta (S_QUEST_OFFER). Espelha
-- server/quest.go (mesma ordem de serialização).

local ItemDB = require("src.itemdb")

local Quest = {
    MAX_TASKS = 5,
    defs = {},     -- [num] = def
    log = {},      -- lista { num, done, progress[5] }
}

-- tipos de tarefa (== QUEST_TYPE_* do servidor)
Quest.TASK_NONE, Quest.TASK_KILL, Quest.TASK_GATHER, Quest.TASK_TALK, Quest.TASK_LEVEL = 0, 1, 2, 3, 4
Quest.TASK_MAP, Quest.TASK_KILLPLAYER, Quest.TASK_SPELL = 5, 6, 7
local TASK_NAMES = { [0] = "—", "Matar", "Coletar", "Falar com", "Atingir level",
    "Ir ao mapa", "Matar jogadores", "Aprender técnica inata" }

function Quest.setDefs(list) Quest.defs = list or {} end
function Quest.setLog(list) Quest.log = list or {} end
function Quest.get(num) return Quest.defs[num] end

-- descrição legível de uma tarefa + progresso (cur/total)
function Quest.taskLine(task, cur)
    if not task or task.type == Quest.TASK_NONE then return nil end
    local t, tgt, amt = task.type, task.target, task.amount
    local what
    if t == Quest.TASK_KILL then what = "Derrotar inimigo #" .. tgt
    elseif t == Quest.TASK_GATHER then what = "Coletar " .. ItemDB.name(tgt)
    elseif t == Quest.TASK_TALK then what = "Falar com NPC #" .. tgt
    elseif t == Quest.TASK_LEVEL then what = "Chegar ao level " .. amt
    elseif t == Quest.TASK_MAP then what = "Ir ao mapa #" .. tgt
    elseif t == Quest.TASK_KILLPLAYER then what = "Derrotar " .. amt .. " jogador(es)"
    elseif t == Quest.TASK_SPELL then what = "Aprender técnica inata #" .. tgt
    else what = TASK_NAMES[t] or "?" end
    return ("%s  (%d/%d)"):format(what, math.min(cur or 0, amt), amt)
end

----------------------------------------------------------------------
-- (de)serialização da def (mesma ordem do Go writeQuestDef/readQuestDef)
----------------------------------------------------------------------
function Quest.readDef(b)
    local d = { tasks = {} }
    d.num = b:readInt32()
    d.name = b:readString()
    d.desc = b:readString()
    d.offerMsg = b:readString()
    d.progressMsg = b:readString()
    d.completeMsg = b:readString()
    d.repeatable = b:readByte()
    d.reqLevel = b:readInt32()
    d.reqQuest = b:readInt32()
    d.giverNpc = b:readInt32()
    for i = 1, Quest.MAX_TASKS do
        d.tasks[i] = { type = b:readByte(), target = b:readInt32(), amount = b:readInt32() }
    end
    d.rewardExp = b:readInt32()
    d.rewardItem = b:readInt32()
    d.rewardItemQty = b:readInt32()
    d.rewardSpell = b:readInt32()
    d.script = b:readInt32()
    return d
end

function Quest.writeDef(b, d)
    b:writeInt32(d.num)
    b:writeString(d.name or "")
    b:writeString(d.desc or "")
    b:writeString(d.offerMsg or "")
    b:writeString(d.progressMsg or "")
    b:writeString(d.completeMsg or "")
    b:writeByte(d.repeatable or 0)
    b:writeInt32(d.reqLevel or 0)
    b:writeInt32(d.reqQuest or 0)
    b:writeInt32(d.giverNpc or 0)
    for i = 1, Quest.MAX_TASKS do
        local t = d.tasks[i] or { type = 0, target = 0, amount = 0 }
        b:writeByte(t.type or 0); b:writeInt32(t.target or 0); b:writeInt32(t.amount or 0)
    end
    b:writeInt32(d.rewardExp or 0)
    b:writeInt32(d.rewardItem or 0)
    b:writeInt32(d.rewardItemQty or 0)
    b:writeInt32(d.rewardSpell or 0)
    b:writeInt32(d.script or 0)
end

----------------------------------------------------------------------
-- Painel de missões (tecla J)
----------------------------------------------------------------------
local Log = {}
Log.__index = Log
Quest.Log = Log

function Log.new(api)
    return setmetatable({ api = api, visible = false }, Log)
end
function Log:toggle() self.visible = not self.visible end
function Log:close() self.visible = false end

function Log:layout()
    local w, h = love.graphics.getDimensions()
    local pw, ph = 380, 380
    return math.floor((w - pw) / 2), math.floor((h - ph) / 2), pw, ph
end

function Log:mousepressed(mx, my, button)
    if not self.visible then return false end
    local x, y, pw, ph = self:layout()
    if mx < x or mx > x + pw or my < y or my > y + ph then self:close() end
    return true
end

function Log:draw()
    if not self.visible then return end
    local x, y, pw, ph = self:layout()
    love.graphics.setColor(0, 0, 0, 0.5)
    love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
    love.graphics.setColor(0.10, 0.11, 0.16, 0.98)
    love.graphics.rectangle("fill", x, y, pw, ph, 6, 6)
    love.graphics.setColor(0.4, 0.7, 1)
    love.graphics.rectangle("line", x, y, pw, ph, 6, 6)
    love.graphics.print("MISSÕES (J fecha)", x + 16, y + 12)

    local ry = y + 40
    local active = 0
    for _, ql in ipairs(Quest.log) do
        local d = Quest.defs[ql.num]
        if d and not (ql.done and (d.repeatable == 0)) then
            active = active + 1
            local complete = true
            for i = 1, Quest.MAX_TASKS do
                local task = d.tasks[i]
                if task and task.type ~= Quest.TASK_NONE then
                    if (ql.progress[i] or 0) < task.amount then complete = false end
                end
            end
            -- título da quest
            if ql.done then love.graphics.setColor(0.5, 0.9, 0.5)
            elseif complete then love.graphics.setColor(1, 0.9, 0.4)
            else love.graphics.setColor(0.9, 0.9, 0.95) end
            local tag = ql.done and "  [concluída]" or (complete and "  [pronta p/ entregar]" or "")
            love.graphics.print((d.name or ("Quest " .. ql.num)) .. tag, x + 16, ry)
            ry = ry + 17
            -- tarefas
            love.graphics.setColor(0.7, 0.72, 0.8)
            for i = 1, Quest.MAX_TASKS do
                local line = Quest.taskLine(d.tasks[i], ql.progress[i])
                if line then
                    love.graphics.print("  • " .. line, x + 24, ry)
                    ry = ry + 16
                end
            end
            ry = ry + 6
            if ry > y + ph - 24 then break end
        end
    end
    if active == 0 then
        love.graphics.setColor(0.6, 0.6, 0.7)
        love.graphics.print("Nenhuma missão ativa. Fale com NPCs (tecla F).", x + 16, y + 44)
    end
    love.graphics.setColor(1, 1, 1)
end

----------------------------------------------------------------------
-- Diálogo de oferta de missão (S_QUEST_OFFER)
----------------------------------------------------------------------
local Offer = {}
Offer.__index = Offer
Quest.Offer = Offer

function Offer.new(api)
    return setmetatable({ api = api, cur = nil }, Offer) -- api: { accept = fn(num) }
end
function Offer:set(num, name, desc, msg) self.cur = { num = num, name = name, desc = desc, msg = msg } end
function Offer:visible() return self.cur ~= nil end
function Offer:close() self.cur = nil end

function Offer:accept()
    if self.cur then self.api.accept(self.cur.num); self.cur = nil end
end

function Offer:layout()
    local w, h = love.graphics.getDimensions()
    local pw, ph = 460, 200
    return math.floor((w - pw) / 2), math.floor(h * 0.62), pw, ph
end

function Offer:mousepressed(mx, my, button)
    if not self.cur then return false end
    local x, y, pw, ph = self:layout()
    -- botões Aceitar / Recusar
    local by = y + ph - 40
    if my >= by and my <= by + 28 then
        if mx >= x + 20 and mx <= x + 160 then self:accept(); return true
        elseif mx >= x + 180 and mx <= x + 320 then self:close(); return true end
    end
    return true -- consome cliques enquanto o diálogo está aberto
end

function Offer:draw()
    if not self.cur then return end
    local x, y, pw, ph = self:layout()
    love.graphics.setColor(0, 0, 0, 0.4)
    love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
    love.graphics.setColor(0.12, 0.12, 0.18, 0.98)
    love.graphics.rectangle("fill", x, y, pw, ph, 6, 6)
    love.graphics.setColor(1, 0.85, 0.3)
    love.graphics.rectangle("line", x, y, pw, ph, 6, 6)
    love.graphics.print("NOVA MISSÃO: " .. (self.cur.name or ""), x + 16, y + 12)
    love.graphics.setColor(0.85, 0.87, 0.95)
    love.graphics.printf(self.cur.msg ~= "" and self.cur.msg or self.cur.desc, x + 16, y + 38, pw - 32)
    -- botões
    local by = y + ph - 40
    love.graphics.setColor(0.2, 0.5, 0.25)
    love.graphics.rectangle("fill", x + 20, by, 140, 28, 4, 4)
    love.graphics.setColor(0.5, 0.2, 0.2)
    love.graphics.rectangle("fill", x + 180, by, 140, 28, 4, 4)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Aceitar (Y)", x + 50, by + 6)
    love.graphics.print("Recusar (N)", x + 210, by + 6)
end

return Quest
