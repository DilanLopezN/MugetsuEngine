-- Painel de Técnicas Especiais (painel do personagem, tecla I): transformações (Modo Sábio/Bijuu),
-- invocações (pets) e técnicas oculares (Sharingan/Byakugan). Lista o que o player pode
-- usar e ativa com clique. Espelha server/transform.go, summon.go e dojutsu.go.

local Special = {}
Special.__index = Special

-- (de)serialização das defs (só os campos que o painel mostra/usa)
function Special.readTransform(b)
    local d = {}
    d.num = b:readInt32(); d.name = b:readString(); d.sprite = b:readInt32()
    d.durationMs = b:readInt32(); d.mpCost = b:readInt32(); d.reqLevel = b:readInt32()
    d.dmgPercent = b:readInt32(); d.defBonus = b:readInt32(); d.hpHeal = b:readInt32(); d.animation = b:readInt32()
    return d
end
function Special.readSummon(b)
    local d = {}
    d.num = b:readInt32(); d.name = b:readString(); d.sprite = b:readInt32()
    d.hp = b:readInt32(); d.damage = b:readInt32(); d.level = b:readInt32(); d.range = b:readInt32()
    d.durationMs = b:readInt32(); d.mpCost = b:readInt32(); d.reqLevel = b:readInt32()
    return d
end
function Special.readDojutsu(b)
    local d = {}
    d.num = b:readInt32(); d.name = b:readString()
    d.durationMs = b:readInt32(); d.mpCost = b:readInt32(); d.reqLevel = b:readInt32()
    d.dodgePct = b:readInt32(); d.reflectPct = b:readInt32(); d.anim = b:readInt32()
    d.cdTime = b:readInt32(); d.boostKind = b:readByte(); d.boostAmount = b:readInt32()
    return d
end

-- serialização do dojutsu p/ salvar (MESMA ordem do writeDojutsuDef no servidor)
function Special.writeDojutsu(b, d)
    b:writeInt32(d.num); b:writeString(d.name or "")
    b:writeInt32(d.durationMs or 0); b:writeInt32(d.mpCost or 0); b:writeInt32(d.reqLevel or 0)
    b:writeInt32(d.dodgePct or 0); b:writeInt32(d.reflectPct or 0); b:writeInt32(d.anim or 0)
    b:writeInt32(d.cdTime or 0); b:writeByte(d.boostKind or 0); b:writeInt32(d.boostAmount or 0)
end

-- colunas do painel (genérico): cada uma lista um catálogo e ativa via api[kind]
local COLS = {
    { key = "transforms", kind = "transform", title = "Transformações", color = { 1, 0.8, 0.4 }, off = "Desativar trans." },
    { key = "summons",    kind = "summon",    title = "Invocações",     color = { 0.5, 0.9, 1 }, off = "Dispensar pet" },
    { key = "dojutsus",   kind = "dojutsu",   title = "Técnica Ocular", color = { 0.9, 0.5, 0.5 }, off = "Desativar téc. ocular" },
}

function Special.new(api)
    -- api: { transform = fn(num), summon = fn(num), dojutsu = fn(num) }
    return setmetatable({ api = api, visible = false, transforms = {}, summons = {}, dojutsus = {} }, Special)
end

local function fillList(self, key, list)
    self[key] = {}
    for _, d in pairs(list) do if d.name ~= "" then self[key][#self[key] + 1] = d end end
    table.sort(self[key], function(a, b) return a.num < b.num end)
end
function Special:setTransforms(list) fillList(self, "transforms", list) end
function Special:setSummons(list) fillList(self, "summons", list) end
function Special:setDojutsus(list) fillList(self, "dojutsus", list) end

function Special:toggle() self.visible = not self.visible end
function Special:close() self.visible = false end

function Special:layout()
    local w, h = love.graphics.getDimensions()
    local pw, ph = 620, 440
    return math.floor((w - pw) / 2), math.floor((h - ph) / 2), pw, ph
end

function Special:colGeom()
    local x, y, pw = self:layout()
    local n = #COLS
    local colW = (pw - 16 * (n + 1)) / n
    return x, y, colW
end

-- linhas clicáveis sob o layout atual
function Special:rows()
    local x, y, colW = self:colGeom()
    local rows = {}
    for ci, col in ipairs(COLS) do
        local cx = x + 16 + (ci - 1) * (colW + 16)
        for i, d in ipairs(self[col.key]) do
            local ry = y + 72 + (i - 1) * 40
            rows[#rows + 1] = { x = cx, y = ry, w = colW, h = 34, kind = col.kind, num = d.num }
        end
        rows[#rows + 1] = { x = cx, y = y + 380, w = colW, h = 30, kind = col.kind, num = 0, off = true }
    end
    return rows
end

function Special:mousepressed(mx, my, button)
    if not self.visible then return false end
    local x, y, pw, ph = self:layout()
    if mx < x or mx > x + pw or my < y or my > y + ph then self:close(); return true end
    for _, r in ipairs(self:rows()) do
        if mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h then
            local fn = self.api[r.kind]
            if fn then fn(r.num) end
            return true
        end
    end
    return true
end

function Special:draw()
    if not self.visible then return end
    local x, y, pw, ph = self:layout()
    local _, _, colW = self:colGeom()
    love.graphics.setColor(0, 0, 0, 0.5)
    love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
    love.graphics.setColor(0.10, 0.11, 0.16, 0.98)
    love.graphics.rectangle("fill", x, y, pw, ph, 6, 6)
    love.graphics.setColor(0.9, 0.5, 0.9)
    love.graphics.rectangle("line", x, y, pw, ph, 6, 6)
    love.graphics.print("TÉCNICAS ESPECIAIS  (K fecha)", x + 16, y + 12)

    local mx, my = love.mouse.getPosition()
    for ci, col in ipairs(COLS) do
        local cx = x + 16 + (ci - 1) * (colW + 16)
        love.graphics.setColor(col.color[1], col.color[2], col.color[3])
        love.graphics.print(col.title, cx, y + 44)
        for i, d in ipairs(self[col.key]) do
            local ry = y + 72 + (i - 1) * 40
            local hover = mx >= cx and mx <= cx + colW and my >= ry and my <= ry + 34
            love.graphics.setColor(hover and 0.25 or 0.16, 0.17, hover and 0.3 or 0.22)
            love.graphics.rectangle("fill", cx, ry, colW, 34, 3, 3)
            love.graphics.setColor(0.95, 0.95, 1)
            love.graphics.print(d.name, cx + 8, ry + 3)
            love.graphics.setColor(0.6, 0.7, 0.9)
            love.graphics.print(("EA %d   Lv %d"):format(d.mpCost or 0, d.reqLevel or 0), cx + 8, ry + 18)
        end
        -- botão off da coluna
        love.graphics.setColor(0.4, 0.2, 0.2)
        love.graphics.rectangle("fill", cx, y + 380, colW, 30, 3, 3)
        love.graphics.setColor(1, 0.85, 0.85)
        love.graphics.print(col.off, cx + 8, y + 387)
    end
    love.graphics.setColor(1, 1, 1)
end

return Special
