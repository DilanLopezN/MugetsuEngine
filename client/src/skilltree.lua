-- Painel de habilidades: lista as spells nomeadas do catalogo e permite
-- arrastar uma delas para a hotbar.

local Skin = require("src.skin")
local SpellDB = require("src.spelldb")
local SpellGfx = require("src.spellgfx")
local Utf8 = require("src.utf8safe")

local SkillTree = {}
SkillTree.__index = SkillTree

local ROW_H = 46
local HEAD_H = 24

local TYPE_NAMES = {
    [0] = "Dano HP",
    [1] = "Dano EA",
    [2] = "Cura HP",
    [3] = "Cura EA",
    [4] = "Warp",
    [5] = "Reta",
    [6] = "Script",
    [7] = "Pet",
    [8] = "Area",
    [9] = "Dominio",
    [10] = "Dash",
    [11] = "Transformacao",
    [12] = "Técnica Ocular",
}

local function inside(mx, my, x, y, w, h)
    return mx >= x and mx < x + w and my >= y and my < y + h
end

local function clipped(text, maxW)
    text = Utf8.clean(tostring(text or ""))
    local font = love.graphics.getFont()
    local function width(s)
        local ok, w = pcall(function() return font:getWidth(s) end)
        if ok then return w end
        text = text:gsub("[\128-\255]", "")
        return font:getWidth(text)
    end
    if width(text) <= maxW then return text end
    while text ~= "" and width(text .. "...") > maxW do
        text = Utf8.backspace(text)
    end
    return text .. "..."
end

function SkillTree.new()
    local self = setmetatable({}, SkillTree)
    self.visible = false
    self.known = {}
    self.knownList = {}
    self.scroll = 0
    return self
end

function SkillTree:setKnown(list)
    self.known, self.knownList = {}, list or {}
    for _, s in ipairs(self.knownList) do
        if s.num and s.num > 0 then self.known[s.num] = true end
    end
end

function SkillTree:toggle()
    self.visible = not self.visible
    if self.visible then self.scroll = math.max(0, self.scroll or 0) end
end

function SkillTree:close()
    self.visible = false
end

function SkillTree:layout()
    local sw, sh = love.graphics.getDimensions()
    self.w = math.min(520, math.max(380, sw - 48))
    self.h = math.min(540, math.max(260, sh - 150))
    self.x = 24
    self.y = 54
    self.listX = self.x + 18
    self.listY = self.y + 42
    self.listW = self.w - 36
    self.listH = self.h - 58
end

function SkillTree:spells()
    local out, seen = {}, {}
    for _, s in ipairs(self.knownList) do
        if s.num and s.num > 0 then
            local base = SpellDB.get(s.num) or {}
            out[#out + 1] = {
                num = s.num,
                name = s.name or base.name,
                icon = s.icon or base.icon,
                mpCost = s.mpCost or base.mpCost,
                cdTime = s.cdTime or base.cdTime,
                type = s.type or base.type,
            }
            seen[s.num] = true
        end
    end
    for num, d in pairs(SpellDB.defs or {}) do
        if not seen[num] and d and d.name and d.name ~= "" then
            out[#out + 1] = d
        end
    end
    table.sort(out, function(a, b)
        local ta, tb = a.type or 0, b.type or 0
        if ta ~= tb then return ta < tb end
        return (a.num or 0) < (b.num or 0)
    end)
    return out
end

function SkillTree:contentHeight()
    local total, lastType = 0, nil
    for _, d in ipairs(self:spells()) do
        local typ = d.type or 0
        if typ ~= lastType then total = total + HEAD_H; lastType = typ end
        total = total + ROW_H
    end
    return total
end

function SkillTree:clampScroll()
    self:layout()
    self.scroll = math.max(0, math.min(self.scroll or 0, math.max(0, self:contentHeight() - self.listH)))
end

function SkillTree:wheelmoved(_, dy)
    if not self.visible then return false end
    self.scroll = (self.scroll or 0) - dy * 28
    self:clampScroll()
    return true
end

function SkillTree:spellAt(mx, my)
    if not self.visible then return nil end
    self:layout()
    if not inside(mx, my, self.x, self.y, self.w, self.h) then return nil end
    local y = self.listY - (self.scroll or 0)
    local lastType = nil
    for _, d in ipairs(self:spells()) do
        local typ = d.type or 0
        if typ ~= lastType then
            y = y + HEAD_H
            lastType = typ
        end
        if my >= self.listY and my < self.listY + self.listH and
            inside(mx, my, self.listX + 18, y, self.listW - 18, ROW_H - 6) then
            return d
        end
        y = y + ROW_H
    end
    return nil
end

function SkillTree:mousepressed(mx, my, btn)
    if not self.visible then return nil, false end
    self:layout()
    if not inside(mx, my, self.x, self.y, self.w, self.h) then return nil, false end
    if btn ~= 1 then return nil, true end
    local d = self:spellAt(mx, my)
    if d then
        return {
            src = "spell",
            num = d.num,
            icon = d.icon or 0,
            name = d.name or SpellDB.name(d.num),
        }, true
    end
    return nil, true
end

function SkillTree:draw(drag)
    if not self.visible then return end
    self:clampScroll()
    Skin.panel(self.x, self.y, self.w, self.h, "Habilidades")

    local mx, my = love.mouse.getPosition()
    local y = self.listY - (self.scroll or 0)
    local lastType = nil

    love.graphics.setScissor(self.listX, self.listY, self.listW, self.listH)
    for _, d in ipairs(self:spells()) do
        local typ = d.type or 0
        if typ ~= lastType then
            Skin.setColor(Skin.ACCENT)
            love.graphics.print(TYPE_NAMES[typ] or ("Tipo " .. tostring(typ)), self.listX + 6, y + 4)
            love.graphics.setColor(0.95, 0.6, 0.2, 0.32)
            love.graphics.line(self.listX + 4, y + HEAD_H - 3, self.listX + self.listW - 8, y + HEAD_H - 3)
            y = y + HEAD_H
            lastType = typ
        end

        local rx, ry, rw, rh = self.listX + 18, y, self.listW - 18, ROW_H - 6
        local hov = inside(mx, my, rx, ry, rw, rh)
        local hidden = drag and drag.src == "spell" and drag.num == d.num
        love.graphics.setColor(hov and 0.20 or 0.13, hov and 0.23 or 0.15, hov and 0.30 or 0.21, hidden and 0.45 or 0.96)
        love.graphics.rectangle("fill", rx, ry, rw, rh, 5, 5)
        love.graphics.setColor(self.known[d.num] and 0.35 or 0.55, self.known[d.num] and 0.75 or 0.45, self.known[d.num] and 0.45 or 0.25, 0.95)
        love.graphics.rectangle("line", rx, ry, rw, rh, 5, 5)
        love.graphics.line(self.listX + 8, ry + rh / 2, rx, ry + rh / 2)

        local icon = d.icon or 0
        love.graphics.setColor(1, 1, 1, hidden and 0.35 or 1)
        if icon <= 0 or not SpellGfx.draw(icon, rx + 6, ry + 5, 30) then
            love.graphics.setColor(0.42, 0.33, 0.62, hidden and 0.35 or 1)
            love.graphics.rectangle("fill", rx + 7, ry + 6, 28, 28, 4, 4)
        end

        love.graphics.setColor(0.94, 0.95, 1, hidden and 0.45 or 1)
        love.graphics.print(clipped(d.name or SpellDB.name(d.num), rw - 130), rx + 44, ry + 6)
        love.graphics.setColor(0.62, 0.68, 0.84, hidden and 0.45 or 1)
        love.graphics.print(("#%d  EA %d  CD %.1fs"):format(d.num or 0, d.mpCost or 0, (d.cdTime or 0) / 1000), rx + 44, ry + 23)
        love.graphics.setColor(self.known[d.num] and 0.55 or 0.95, self.known[d.num] and 0.95 or 0.7, self.known[d.num] and 0.58 or 0.35, hidden and 0.45 or 1)
        love.graphics.print(self.known[d.num] and "OK" or "TEST", rx + rw - 44, ry + 15)

        y = y + ROW_H
    end
    love.graphics.setScissor()
    love.graphics.setColor(1, 1, 1)
end

return SkillTree
