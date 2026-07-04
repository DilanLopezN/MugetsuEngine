-- Painel unificado do jogador: inventário, status, hotbar, técnicas inatas e especiais
-- em uma única janela skinada, como ponto de entrada principal pela tecla I.

local Skin = require("src.skin")
local ItemGfx = require("src.itemgfx")
local SpellGfx = require("src.spellgfx")
local SpellDB = require("src.spelldb")
local Nip = require("src.nip")
local Utf8 = require("src.utf8safe")
local Passive = require("src.passive")

local PlayerPanel = {}
PlayerPanel.__index = PlayerPanel

local INV_COLS, INV_ROWS = 7, 5
local INV_CELL = 40
local HOT_CELL = 40
local EQ_CELL = 42
local HOT_KEYS = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "=" }
local TYPE_EMPTY, TYPE_ITEM, TYPE_SPELL = 0, 1, 2

local SPECIAL_COLS = {
    { key = "transforms", title = "Trans", kind = "transform", off = "Off" },
    { key = "summons", title = "Pets", kind = "summon", off = "Off" },
    { key = "dojutsus", title = "Téc. Ocular", kind = "dojutsu", off = "Off" },
}

local function inside(mx, my, x, y, w, h)
    return mx >= x and mx < x + w and my >= y and my < y + h
end

local function clipped(text, maxW)
    text = Utf8.clean(tostring(text or ""))
    local f = love.graphics.getFont()
    local function width(s)
        local ok, w = pcall(function() return f:getWidth(s) end)
        if ok then return w end
        text = text:gsub("[\128-\255]", "")
        return f:getWidth(text)
    end
    if width(text) <= maxW then return text end
    while text ~= "" and width(text .. "...") > maxW do
        text = Utf8.backspace(text)
    end
    return text .. "..."
end

local function section(x, y, w, h, title)
    Skin.setColor(Skin.col.panelHi)
    love.graphics.rectangle("fill", x, y, w, h, 6, 6)
    Skin.setColor(Skin.col.border)
    love.graphics.rectangle("line", x, y, w, h, 6, 6)
    Skin.sectionTitle(title, x + 10, y + 8)
    love.graphics.setColor(1, 1, 1)
end

function PlayerPanel.new(opts)
    return setmetatable({
        visible = false,
        inventory = opts.inventory,
        equipment = opts.equipment,
        hotbar = opts.hotbar,
        special = opts.special,
        skillTree = opts.skillTree,
        state = opts.state,
        actions = opts.actions or {},
        spellScroll = 0,
    }, PlayerPanel)
end

function PlayerPanel:toggle()
    self.visible = not self.visible
    if self.visible and self.actions.requestSpells then self.actions.requestSpells() end
    if self.visible and self.actions.requestPassives then self.actions.requestPassives() end
end

function PlayerPanel:open()
    self.visible = true
    if self.actions.requestSpells then self.actions.requestSpells() end
    if self.actions.requestPassives then self.actions.requestPassives() end
end

function PlayerPanel:close()
    self.visible = false
end

function PlayerPanel:layout()
    local sw, sh = love.graphics.getDimensions()
    self.w = math.min(1180, sw - 32)
    self.h = math.min(720, sh - 56)
    self.x = math.floor((sw - self.w) / 2)
    self.y = math.floor((sh - self.h) / 2)

    local pad, gap = 16, 12
    local cw = self.w - pad * 2
    self.leftW = math.floor(math.min(245, math.max(210, cw * 0.24)))
    self.invW = math.floor(math.min(326, math.max(286, cw * 0.31)))
    self.rightW = cw - self.leftW - self.invW - gap * 2

    self.leftX = self.x + pad
    self.invX = self.leftX + self.leftW + gap
    self.rightX = self.invX + self.invW + gap
    self.topY = self.y + 44
    self.closeRect = { x = self.x + self.w - 34, y = self.y + 8, w = 22, h = 22 }

    self.statusBox = { x = self.leftX, y = self.topY, w = self.leftW, h = 178 }
    self.eqBox = { x = self.leftX, y = self.topY + 190, w = self.leftW, h = 154 }
    self.specialBox = { x = self.leftX, y = self.topY + 356, w = self.leftW, h = self.h - 416 }
    self.invBox = { x = self.invX, y = self.topY, w = self.invW, h = 282 }
    self.hotBox = { x = self.invX, y = self.topY + 294, w = self.invW, h = 118 }
    self.passiveBox = { x = self.rightX, y = self.topY, w = self.rightW, h = 220 }
    self.spellBox = { x = self.rightX, y = self.topY + 232, w = self.rightW, h = self.h - 336 }
end

function PlayerPanel:invSlotPos(i)
    local gridW = INV_COLS * INV_CELL
    local x0 = self.invBox.x + math.floor((self.invBox.w - gridW) / 2)
    return x0 + ((i - 1) % INV_COLS) * INV_CELL, self.invBox.y + 42 + math.floor((i - 1) / INV_COLS) * INV_CELL
end

function PlayerPanel:hitInv(mx, my)
    if not self.visible then return nil end
    self:layout()
    for i = 1, INV_COLS * INV_ROWS do
        local x, y = self:invSlotPos(i)
        if inside(mx, my, x, y, INV_CELL - 4, INV_CELL - 4) then return i end
    end
    return nil
end

function PlayerPanel:eqSlotPos(i)
    local cols = 2
    local x0 = self.eqBox.x + 16
    return x0 + ((i - 1) % cols) * 88, self.eqBox.y + 36 + math.floor((i - 1) / cols) * 54
end

function PlayerPanel:hitEq(mx, my)
    if not self.visible then return nil end
    self:layout()
    for i = 1, 4 do
        local x, y = self:eqSlotPos(i)
        if inside(mx, my, x, y, EQ_CELL - 4, EQ_CELL - 4) then return i end
    end
    return nil
end

-- célula do stat i (1..9 + 10 = "Pontos"): grade 2 colunas x 5 linhas
function PlayerPanel:statCell(i)
    local b = self.statusBox
    local cw = math.floor((b.w - 28) / 2)
    local col = (i - 1) % 2
    local row = math.floor((i - 1) / 2)
    return b.x + 14 + col * cw, b.y + 90 + row * 14, cw - 6, 13
end

function PlayerPanel:statAt(mx, my)
    if not self.visible then return nil end
    self:layout()
    for i = 1, 9 do
        local x, y, w, h = self:statCell(i)
        if inside(mx, my, x, y, w, h) then return i end
    end
    return nil
end

function PlayerPanel:hotSlotPos(i)
    local cols = 6
    local gridW = cols * HOT_CELL
    local x0 = self.hotBox.x + math.floor((self.hotBox.w - gridW) / 2)
    return x0 + ((i - 1) % cols) * HOT_CELL, self.hotBox.y + 42 + math.floor((i - 1) / cols) * HOT_CELL
end

function PlayerPanel:hitHot(mx, my)
    if not self.visible then return nil end
    self:layout()
    for i = 1, 12 do
        local x, y = self:hotSlotPos(i)
        if inside(mx, my, x, y, HOT_CELL - 4, HOT_CELL - 4) then return i end
    end
    return nil
end

function PlayerPanel:spellList()
    local out = {}
    local known = self.skillTree and self.skillTree.knownList or {}
    if known and #known > 0 then
        for _, s in ipairs(known) do
            local base = SpellDB.get(s.num) or {}
            local d = {
                num = s.num,
                name = s.name or base.name,
                icon = s.icon or base.icon,
                mpCost = s.mpCost or base.mpCost,
                cdTime = s.cdTime or base.cdTime,
                type = s.type or base.type,
            }
            if d.num and d.num > 0 then out[#out + 1] = d end
        end
    else
        for _, d in pairs(SpellDB.defs or {}) do
            if d and d.name and d.name ~= "" then out[#out + 1] = d end
        end
    end
    table.sort(out, function(a, b) return (a.num or 0) < (b.num or 0) end)
    return out
end

function PlayerPanel:spellAt(mx, my)
    if not self.visible then return nil end
    self:layout()
    local bx = self.spellBox
    if not inside(mx, my, bx.x, bx.y, bx.w, bx.h) then return nil end
    local listY, rowH = bx.y + 42, 42
    local y = listY - (self.spellScroll or 0)
    for _, d in ipairs(self:spellList()) do
        if my >= listY and my < bx.y + bx.h - 12 and inside(mx, my, bx.x + 12, y, bx.w - 24, rowH - 6) then
            return d
        end
        y = y + rowH
    end
    return nil
end

function PlayerPanel:passiveAt(mx, my)
    if not self.visible then return nil end
    self:layout()
    local b = self.passiveBox
    if not inside(mx, my, b.x, b.y, b.w, b.h) then return nil end
    local y = b.y + 58
    for num = 1, 50 do
        local d = Passive.defs[num]
        if d and d.name and d.name ~= "" then
            if inside(mx, my, b.x + 12, y, b.w - 24, 34) then return d end
            y = y + 38
            if y > b.y + b.h - 12 then break end
        end
    end
    return nil
end

function PlayerPanel:specialAt(mx, my)
    if not self.visible then return nil end
    self:layout()
    local box = self.specialBox
    if not inside(mx, my, box.x, box.y, box.w, box.h) then return nil end
    local colW = math.floor((box.w - 28) / 3)
    for ci, col in ipairs(SPECIAL_COLS) do
        local x = box.x + 10 + (ci - 1) * (colW + 4)
        local list = self.special and self.special[col.key] or {}
        for i, d in ipairs(list) do
            local y = box.y + 42 + (i - 1) * 34
            if inside(mx, my, x, y, colW, 28) then return col.kind, d.num end
        end
        if inside(mx, my, x, box.y + box.h - 34, colW, 24) then return col.kind, 0 end
    end
    return nil
end

function PlayerPanel:inside(mx, my)
    if not self.visible then return false end
    self:layout()
    return inside(mx, my, self.x, self.y, self.w, self.h)
end

function PlayerPanel:mousepressed(mx, my, btn)
    if not self.visible then return nil, false end
    self:layout()
    if inside(mx, my, self.closeRect.x, self.closeRect.y, self.closeRect.w, self.closeRect.h) then
        self:close()
        return nil, true
    end
    if not self:inside(mx, my) then return nil, true end

    local kind, num = self:specialAt(mx, my)
    if kind then
        local fn = self.actions[kind]
        if fn then fn(num) end
        return nil, true
    end

    if btn == 1 then
        local st = self:statAt(mx, my)
        if st and self.equipment.points > 0 then
            if self.actions.useStatPoint then self.actions.useStatPoint(st - 1) end
            return nil, true
        end
        local i = self:hitInv(mx, my)
        if i then
            local s = self.inventory:itemAt(i)
            if s then return { src = "inv", slot = i, num = s.num }, true end
            return nil, true
        end
        local e = self:hitEq(mx, my)
        if e then
            local n = self.equipment:itemAt(e)
            if n then return { src = "eq", slot = e, num = n }, true end
            return nil, true
        end
        local h = self:hitHot(mx, my)
        if h then self.hotbar:trigger(h); return nil, true end
        local b = self.passiveBox
        if inside(mx, my, b.x + b.w - 112, b.y + 24, 98, 22) then
            if self.actions.resetPassives then self.actions.resetPassives() end
            return nil, true
        end
        local pa = self:passiveAt(mx, my)
        if pa then
            local spellNum = pa.spellScoped ~= 0 and (self.selectedSpell or 0) or 0
            if self.actions.allocPassive then self.actions.allocPassive(pa.num, spellNum) end
            return nil, true
        end
        local sp = self:spellAt(mx, my)
        if sp then
            return { src = "spell", num = sp.num, icon = sp.icon or 0, name = sp.name or SpellDB.name(sp.num) }, true
        end
    elseif btn == 2 then
        local i = self:hitInv(mx, my)
        if i then
            if self.inventory:itemAt(i) and self.actions.dropItem then self.actions.dropItem(i - 1) end
            return nil, true
        end
        local e = self:hitEq(mx, my)
        if e then
            if self.equipment:itemAt(e) and self.actions.unequip then self.actions.unequip(e - 1) end
            return nil, true
        end
        local h = self:hitHot(mx, my)
        if h then
            if self.actions.hotbarAssign then self.actions.hotbarAssign(h - 1, TYPE_EMPTY, 0) end
            return nil, true
        end
        local sp = self:spellAt(mx, my)
        if sp then self.selectedSpell = sp.num; return nil, true end
    end
    return nil, true
end

function PlayerPanel:mousereleased(mx, my, btn, drag)
    if not self.visible or btn ~= 1 or not drag then return false end
    self:layout()
    local ti, te, th = self:hitInv(mx, my), self:hitEq(mx, my), self:hitHot(mx, my)
    if drag.src == "inv" then
        if th and self.actions.hotbarAssign then self.actions.hotbarAssign(th - 1, TYPE_ITEM, drag.num)
        elseif te and self.actions.equip then self.actions.equip(drag.slot - 1)
        elseif ti and ti ~= drag.slot and self.actions.moveInv then self.actions.moveInv(drag.slot - 1, ti - 1)
        elseif ti == drag.slot and self.actions.useItem then self.actions.useItem(drag.slot - 1)
        else return false end
    elseif drag.src == "eq" then
        if ti and self.actions.unequip then self.actions.unequip(drag.slot - 1) else return false end
    elseif drag.src == "spell" then
        if th and self.actions.hotbarAssign then self.actions.hotbarAssign(th - 1, TYPE_SPELL, drag.num) else return false end
    end
    return true
end

function PlayerPanel:wheelmoved(_, dy)
    if not self.visible then return false end
    local mx, my = love.mouse.getPosition()
    self:layout()
    if not inside(mx, my, self.spellBox.x, self.spellBox.y, self.spellBox.w, self.spellBox.h) then return false end
    local contentH = #self:spellList() * 42
    local listH = self.spellBox.h - 54
    self.spellScroll = math.max(0, math.min((self.spellScroll or 0) - dy * 28, math.max(0, contentH - listH)))
    return true
end

function PlayerPanel:drawStatus()
    local s = self.state and self.state() or {}
    local vit = s.vit or {}
    local p = s.player or {}
    local ci = s.char or {}
    local b = self.statusBox
    section(b.x, b.y, b.w, b.h, "Status")
    love.graphics.setColor(0.94, 0.82, 0.42)
    love.graphics.print(clipped((p.name or "") .. "  [" .. Nip.rankName(ci.rank) .. "]", b.w - 24), b.x + 12, b.y + 34)
    love.graphics.setColor(0.74, 0.78, 0.9)
    love.graphics.print(("Lv %d  EXP %d/%d"):format(vit.level or 1, vit.exp or 0, vit.nextExp or 0), b.x + 12, b.y + 54)
    love.graphics.print(("HP %d/%d   EA %d/%d   EAR %d/%d"):format(
        vit.hp or 0, vit.maxHp or 0, vit.mp or 0, vit.maxMp or 0, vit.ear or 0, vit.maxEar or 0), b.x + 12, b.y + 72)

    -- stats em 2 colunas (5 atributos + HP+/EA+/EAR+ = pontos direto no vital)
    for i, n in ipairs(self.equipment.STAT_NAMES or {}) do
        local x, y, w = self:statCell(i)
        love.graphics.setColor(0.88, 0.9, 0.96)
        love.graphics.print(("%s: %d"):format(n, self.equipment.stats[i] or 0), x, y)
        if (self.equipment.points or 0) > 0 then
            love.graphics.setColor(0.45, 0.95, 0.5)
            love.graphics.print("+", x + w - 12, y)
        end
    end
    love.graphics.setColor(0.76, 0.8, 0.92)
    local px, py = self:statCell(9)
    love.graphics.print("Pontos: " .. tostring(self.equipment.points or 0), px, py)
    love.graphics.print(("Clã: %s · %s"):format(Nip.vilaName(ci.vila),
        ci.pk and "PvP: PK ativo" or "PvP: normal"), b.x + 12, b.y + b.h - 16)
end

function PlayerPanel:drawPassives()
    local b = self.passiveBox
    section(b.x, b.y, b.w, b.h, "Árvore de habilidades")
    love.graphics.setColor(0.78, 0.84, 0.95)
    love.graphics.print("Pontos: " .. tostring(Passive.points or 0), b.x + 12, b.y + 28)
    love.graphics.setColor(0.20, 0.24, 0.34)
    love.graphics.rectangle("fill", b.x + b.w - 112, b.y + 24, 98, 22, 4, 4)
    love.graphics.setColor(0.95, 0.82, 0.55)
    love.graphics.printf("Redistribuir", b.x + b.w - 112, b.y + 28, 98, "center")
    local target = self.selectedSpell and SpellDB.name(self.selectedSpell) or "clique direito numa técnica"
    love.graphics.setColor(0.78, 0.84, 0.95)
    love.graphics.print("Spell p/ cooldown: " .. clipped(target, b.w - 190), b.x + 12, b.y + 46)
    local y = b.y + 64
    for num = 1, 50 do
        local d = Passive.defs[num]
        if d and d.name and d.name ~= "" then
            if y > b.y + b.h - 42 then break end
            local spellNum = d.spellScoped ~= 0 and (self.selectedSpell or 0) or 0
            local rank = Passive.rank(d.num, spellNum)
            love.graphics.setColor(0.12, 0.15, 0.22)
            love.graphics.rectangle("fill", b.x + 12, y, b.w - 24, 34, 5, 5)
            love.graphics.setColor(0.30, 0.36, 0.50)
            love.graphics.rectangle("line", b.x + 12, y, b.w - 24, 34, 5, 5)
            love.graphics.setColor(0.95, 0.96, 1)
            love.graphics.print(clipped(d.name, b.w - 190), b.x + 22, y + 4)
            love.graphics.setColor(0.64, 0.70, 0.84)
            love.graphics.print((Passive.KINDS[d.kind] or "?") .. " " .. tostring(d.valuePct) .. "%", b.x + 22, y + 18)
            love.graphics.setColor(0.95, 0.72, 0.35)
            love.graphics.print(("Rank %d/%d"):format(rank, d.maxRank or 1), b.x + b.w - 126, y + 9)
            y = y + 38
        end
    end
end

function PlayerPanel:drawEquipment(drag)
    local b = self.eqBox
    section(b.x, b.y, b.w, b.h, "Equipamento")
    for i = 1, 4 do
        local x, y = self:eqSlotPos(i)
        love.graphics.setColor(0.08, 0.09, 0.13)
        love.graphics.rectangle("fill", x, y, EQ_CELL - 4, EQ_CELL - 4, 4, 4)
        Skin.setColor(Skin.col.border)
        love.graphics.rectangle("line", x, y, EQ_CELL - 4, EQ_CELL - 4, 4, 4)
        local num = self.equipment.slots[i]
        local hidden = drag and drag.src == "eq" and drag.slot == i
        if num and num > 0 and not hidden then ItemGfx.draw(num, x + 3, y + 3, 1) end
        love.graphics.setColor(0.65, 0.68, 0.78)
        love.graphics.print(self.equipment.NAMES[i] or "", x + 42, y + 10)
    end
end

function PlayerPanel:drawInventory(drag)
    local b = self.invBox
    section(b.x, b.y, b.w, b.h, "Inventário")
    for i = 1, INV_COLS * INV_ROWS do
        local x, y = self:invSlotPos(i)
        love.graphics.setColor(0.08, 0.09, 0.13)
        love.graphics.rectangle("fill", x, y, INV_CELL - 4, INV_CELL - 4, 4, 4)
        love.graphics.setColor(0.25, 0.28, 0.38)
        love.graphics.rectangle("line", x, y, INV_CELL - 4, INV_CELL - 4, 4, 4)
        local slot = self.inventory.slots[i]
        local hidden = drag and drag.src == "inv" and drag.slot == i
        if slot and slot.num and slot.num > 0 and not hidden then
            if not ItemGfx.draw(slot.num, x + 3, y + 3, 1) then
                love.graphics.setColor(0.65, 0.56, 0.25)
                love.graphics.rectangle("fill", x + 6, y + 6, INV_CELL - 16, INV_CELL - 16, 3, 3)
            end
            if slot.value and slot.value > 1 then
                love.graphics.setColor(0, 0, 0, 0.7)
                love.graphics.rectangle("fill", x + 20, y + 22, 16, 12)
                love.graphics.setColor(1, 0.9, 0.55)
                love.graphics.print(tostring(slot.value), x + 22, y + 20)
            end
        end
    end
end

function PlayerPanel:drawHotbar()
    local b = self.hotBox
    section(b.x, b.y, b.w, b.h, "Barra")
    local now = love.timer.getTime()
    for i = 1, 12 do
        local x, y = self:hotSlotPos(i)
        local slot = self.hotbar.slots[i] or { type = TYPE_EMPTY, num = 0 }
        love.graphics.setColor(0.08, 0.09, 0.13)
        love.graphics.rectangle("fill", x, y, HOT_CELL - 4, HOT_CELL - 4, 4, 4)
        love.graphics.setColor(0.30, 0.34, 0.48)
        love.graphics.rectangle("line", x, y, HOT_CELL - 4, HOT_CELL - 4, 4, 4)
        if slot.type == TYPE_ITEM and slot.num > 0 then
            ItemGfx.draw(slot.num, x + 3, y + 3, 1)
        elseif slot.type == TYPE_SPELL and slot.num > 0 then
            local def = SpellDB.get(slot.num)
            SpellGfx.draw(def and def.icon or 0, x + 3, y + 3, HOT_CELL - 10)
        end
        love.graphics.setColor(1, 0.9, 0.55)
        love.graphics.print(HOT_KEYS[i] or "", x + 3, y + 1)
        local until_ = self.hotbar.cdUntil[i]
        if until_ and now < until_ then
            love.graphics.setColor(0, 0, 0, 0.6)
            love.graphics.rectangle("fill", x, y, HOT_CELL - 4, HOT_CELL - 4, 4, 4)
            love.graphics.setColor(1, 1, 1)
            love.graphics.print(string.format("%.1f", until_ - now), x + 7, y + 12)
        end
    end
end

function PlayerPanel:drawSpells(drag)
    local b = self.spellBox
    section(b.x, b.y, b.w, b.h, "Técnicas Inatas")
    local listY, rowH = b.y + 42, 42
    local mx, my = love.mouse.getPosition()
    love.graphics.setScissor(b.x + 8, listY, b.w - 16, b.h - 54)
    local y = listY - (self.spellScroll or 0)
    for _, d in ipairs(self:spellList()) do
        local rx, ry, rw, rh = b.x + 12, y, b.w - 24, rowH - 6
        local hover = inside(mx, my, rx, ry, rw, rh)
        local hidden = drag and drag.src == "spell" and drag.num == d.num
        love.graphics.setColor(hover and 0.18 or 0.12, hover and 0.22 or 0.15, hover and 0.32 or 0.22, hidden and 0.45 or 1)
        love.graphics.rectangle("fill", rx, ry, rw, rh, 5, 5)
        love.graphics.setColor(0.28, 0.34, 0.48)
        love.graphics.rectangle("line", rx, ry, rw, rh, 5, 5)
        if not SpellGfx.draw(d.icon or 0, rx + 5, ry + 4, 30) then
            love.graphics.setColor(0.42, 0.33, 0.62)
            love.graphics.rectangle("fill", rx + 6, ry + 5, 28, 28, 4, 4)
        end
        love.graphics.setColor(0.94, 0.95, 1, hidden and 0.5 or 1)
        love.graphics.print(clipped(d.name or SpellDB.name(d.num), rw - 132), rx + 42, ry + 5)
        love.graphics.setColor(0.62, 0.68, 0.84, hidden and 0.5 or 1)
        local sel = self.selectedSpell == d.num
        if sel then
            love.graphics.setColor(0.95, 0.72, 0.35)
            love.graphics.print("ALVO", rx + rw - 44, ry + 5)
        end
        love.graphics.setColor(0.62, 0.68, 0.84, hidden and 0.5 or 1)
        love.graphics.print(("#%d  EA %d  CD %.1fs"):format(d.num or 0, d.mpCost or 0, (d.cdTime or 0) / 1000), rx + 42, ry + 21)
        y = y + rowH
    end
    love.graphics.setScissor()
end

function PlayerPanel:drawSpecials()
    local b = self.specialBox
    section(b.x, b.y, b.w, b.h, "Especiais")
    local colW = math.floor((b.w - 28) / 3)
    local mx, my = love.mouse.getPosition()
    for ci, col in ipairs(SPECIAL_COLS) do
        local x = b.x + 10 + (ci - 1) * (colW + 4)
        love.graphics.setColor(0.95, 0.72, 0.35)
        love.graphics.print(col.title, x, b.y + 30)
        local list = self.special and self.special[col.key] or {}
        for i, d in ipairs(list) do
            local y = b.y + 42 + (i - 1) * 34
            if y > b.y + b.h - 42 then break end
            local hov = inside(mx, my, x, y, colW, 28)
            love.graphics.setColor(hov and 0.20 or 0.12, 0.15, hov and 0.28 or 0.20)
            love.graphics.rectangle("fill", x, y, colW, 28, 4, 4)
            love.graphics.setColor(0.92, 0.94, 1)
            love.graphics.print(clipped(d.name or "-", colW - 8), x + 4, y + 6)
        end
        local offY = b.y + b.h - 34
        love.graphics.setColor(0.34, 0.14, 0.14)
        love.graphics.rectangle("fill", x, offY, colW, 24, 4, 4)
        love.graphics.setColor(1, 0.82, 0.82)
        love.graphics.printf(col.off, x, offY + 5, colW, "center")
    end
end

function PlayerPanel:draw(drag)
    if not self.visible then return end
    self:layout()
    love.graphics.setColor(0, 0, 0, 0.44)
    love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
    Skin.panel(self.x, self.y, self.w, self.h, "Personagem")
    Skin.setColor(Skin.col.btn)
    love.graphics.rectangle("fill", self.closeRect.x, self.closeRect.y, self.closeRect.w, self.closeRect.h, 4, 4)
    love.graphics.setColor(1, 0.85, 0.75)
    love.graphics.printf("x", self.closeRect.x, self.closeRect.y + 3, self.closeRect.w, "center")

    self:drawStatus()
    self:drawEquipment(drag)
    self:drawSpecials()
    self:drawInventory(drag)
    self:drawHotbar()
    self:drawPassives()
    self:drawSpells(drag)

    love.graphics.setColor(0.62, 0.68, 0.84)
    love.graphics.print("Arraste itens ou técnicas para a barra. Botão direito limpa/larga.", self.x + 18, self.y + self.h - 24)
    love.graphics.setColor(1, 1, 1)
    if not drag then self:drawHover() end
end

-- tooltip do que está sob o mouse (item/técnica/stat) — picItemDesc/picSpellDesc.
-- Técnicas (lista e slots de técnica da hotbar) usam o card GRANDE com ícone
-- ampliado + descrição; o resto continua no tooltip de texto.
function PlayerPanel:drawHover()
    local TipInfo = require("src.tipinfo")
    local W = require("src.widgets")
    local mx, my = love.mouse.getPosition()
    local sp = self:spellAt(mx, my)
    if sp and TipInfo.drawSpellCard(sp.num, mx, my) then return end
    local text
    local i = self:hitInv(mx, my)
    if i then
        local s = self.inventory:itemAt(i)
        text = s and TipInfo.item(s.num)
    end
    if not text then
        local e = self:hitEq(mx, my)
        if e then text = TipInfo.item(self.equipment:itemAt(e)) end
    end
    if not text then
        local h = self:hitHot(mx, my)
        if h then
            local slot = self.hotbar.slots[h]
            if slot and slot.type == 2 and TipInfo.drawSpellCard(slot.num, mx, my) then return end
            text = TipInfo.hotbar(slot)
        end
    end
    if not text then
        local st = self:statAt(mx, my)
        if st then text = TipInfo.stat(st) end
    end
    if text then W.tooltip(text, mx, my) end
end

return PlayerPanel
