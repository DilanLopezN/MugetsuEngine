-- Mini sistema de GUI retida (botões, campos de texto, labels) para os editores.
-- Cada janela cria um Manager e registra widgets.

local Skin = require("src.skin")
local Utf8 = require("src.utf8safe")

local W = {}

local function inside(mx, my, x, y, w, h)
    return mx >= x and mx < x + w and my >= y and my < y + h
end
W.inside = inside

----------------------------------------------------------------------
-- Manager
----------------------------------------------------------------------
local Manager = {}
Manager.__index = Manager

function W.newManager()
    return setmetatable({ items = {}, focus = nil }, Manager)
end

function Manager:button(x, y, w, h, label, onClick, tip)
    local b = { kind = "button", x = x, y = y, w = w, h = h, label = label,
                onClick = onClick, active = false, enabled = true, tip = tip }
    self.items[#self.items + 1] = b
    return b
end

function Manager:field(x, y, w, h, label, value, numeric, password, tip)
    local clean = Utf8.clean(tostring(value or ""))
    local f = { kind = "field", x = x, y = y, w = w, h = h, label = label,
                value = clean, cursor = #clean, numeric = numeric or false,
                password = password or false, tip = tip, viewStart = 0 }
    self.items[#self.items + 1] = f
    return f
end

function Manager:label(x, y, text)
    local l = { kind = "label", x = x, y = y, text = text }
    self.items[#self.items + 1] = l
    return l
end

-- desloca todos os widgets (usado quando a janela é arrastada)
function Manager:moveBy(dx, dy)
    for _, it in ipairs(self.items) do
        it.x = it.x + dx
        it.y = it.y + dy
    end
end

function Manager:mousepressed(mx, my, button)
    if button ~= 1 then return false end
    self.focus = nil
    for _, it in ipairs(self.items) do
        if it.kind == "button" and it.enabled and inside(mx, my, it.x, it.y, it.w, it.h) then
            if it.onClick then it.onClick(it) end
            return true
        elseif it.kind == "field" and inside(mx, my, it.x, it.y, it.w, it.h) then
            self.focus = it
            it.cursor = W.cursorAt(it, mx)
            return true
        end
    end
    return false
end

function Manager:textinput(t)
    local f = self.focus
    if not f then return end
    if f.numeric then
        if t:match("[%d%-]") then f.value, f.cursor = Utf8.insertAt(f.value, f.cursor or #f.value, t) end
    else
        f.value, f.cursor = Utf8.insertAt(f.value, f.cursor or #f.value, t, f.maxLen or 60)
    end
end

function Manager:keypressed(key)
    local f = self.focus
    if not f then return false end
    f.value = Utf8.clean(f.value)
    f.cursor = Utf8.clampCursor(f.value, f.cursor or #f.value)
    if key == "backspace" then
        f.value, f.cursor = Utf8.deleteBefore(f.value, f.cursor)
        return true
    elseif key == "delete" then
        f.value, f.cursor = Utf8.deleteAt(f.value, f.cursor)
        return true
    elseif key == "left" then
        f.cursor = Utf8.prevCursor(f.value, f.cursor)
        return true
    elseif key == "right" then
        f.cursor = Utf8.nextCursor(f.value, f.cursor)
        return true
    elseif key == "home" then
        f.cursor = 0
        return true
    elseif key == "end" then
        f.cursor = #f.value
        return true
    elseif key == "return" or key == "tab" then
        self.focus = nil
        return true
    end
    return false
end

function W.fieldTextView(field, focused)
    local font = love.graphics.getFont()
    field.value = Utf8.clean(field.value)
    field.cursor = Utf8.clampCursor(field.value, field.cursor or #field.value)
    local raw = field.password and string.rep("*", Utf8.len(field.value)) or field.value
    local maxW = math.max(8, field.w - 14)
    local start = field.viewStart or 0

    if field.scrollTail then
        start = Utf8.clampCursor(field.value, start)
        local beforeCursor = field.value:sub(start + 1, field.cursor)
        while start < field.cursor and font:getWidth(beforeCursor) > maxW do
            start = Utf8.nextCursor(field.value, start)
            beforeCursor = field.value:sub(start + 1, field.cursor)
        end
        while start > 0 and font:getWidth(field.value:sub(start + 1, field.cursor)) < maxW * 0.45 do
            local prev = Utf8.prevCursor(field.value, start)
            if prev == start then break end
            local candidate = field.value:sub(prev + 1, field.cursor)
            if font:getWidth(candidate) > maxW * 0.8 then break end
            start = prev
        end
    else
        start = 0
    end

    local shown = raw:sub(start + 1)
    local cursorText = raw:sub(start + 1, field.cursor)
    field.viewStart = start
    field._cursorX = font:getWidth(cursorText)
    return shown
end

function W.cursorAt(field, mx)
    local font = love.graphics.getFont()
    field.value = Utf8.clean(field.value)
    local start = Utf8.clampCursor(field.value, field.viewStart or 0)
    local target = math.max(0, mx - field.x - 6)
    local pos = start
    while pos < #field.value do
        local nxt = Utf8.nextCursor(field.value, pos)
        local left = font:getWidth(field.value:sub(start + 1, pos))
        local right = font:getWidth(field.value:sub(start + 1, nxt))
        if target < (left + right) / 2 then return pos end
        pos = nxt
    end
    return #field.value
end

function Manager:draw()
    local mx, my = love.mouse.getPosition()
    for _, it in ipairs(self.items) do
        if it.kind == "button" then
            local hov = it.enabled and inside(mx, my, it.x, it.y, it.w, it.h)
            if it.active then Skin.setColor(Skin.col.btnAct)
            elseif not it.enabled then love.graphics.setColor(0.16, 0.16, 0.2)
            elseif hov then Skin.setColor(Skin.col.btnHov)
            else Skin.setColor(Skin.col.btn) end
            love.graphics.rectangle("fill", it.x, it.y, it.w, it.h, 4, 4)
            love.graphics.setColor(it.enabled and 0.45 or 0.3, it.enabled and 0.5 or 0.3, it.enabled and 0.66 or 0.35)
            love.graphics.rectangle("line", it.x, it.y, it.w, it.h, 4, 4)
            love.graphics.setColor(it.enabled and 1 or 0.55, it.enabled and 1 or 0.55, it.enabled and 1 or 0.6)
            local fw = love.graphics.getFont():getWidth(it.label)
            love.graphics.print(it.label, it.x + math.max(4, (it.w - fw) / 2), it.y + (it.h - 14) / 2)
        elseif it.kind == "field" then
            local foc = (self.focus == it)
            Skin.setColor(foc and Skin.col.fieldF or Skin.col.field)
            love.graphics.rectangle("fill", it.x, it.y, it.w, it.h, 3, 3)
            Skin.setColor(foc and Skin.ACCENT or Skin.col.border)
            love.graphics.rectangle("line", it.x, it.y, it.w, it.h, 3, 3)
            if it.label then Skin.label(it.label, it.x + 1, it.y - 15) end
            -- valor recortado à largura do campo (não vaza p/ os vizinhos)
            local shown = W.fieldTextView(it, foc)
            love.graphics.setScissor(it.x, it.y, it.w, it.h)
            Skin.setColor(Skin.col.text)
            local textY = it.y + (it.h - 14) / 2
            love.graphics.print(shown, it.x + 6, textY)
            if foc then
                local cx = it.x + 6 + (it._cursorX or 0)
                love.graphics.line(cx, it.y + 5, cx, it.y + it.h - 5)
            end
            love.graphics.setScissor()
        elseif it.kind == "label" then
            Skin.setColor(Skin.col.text)
            love.graphics.print(it.text, it.x, it.y)
        end
    end
    love.graphics.setColor(1, 1, 1)
    self:drawTooltip(mx, my)
end

-- tooltip do widget sob o cursor (campo `tip`), após uma pausa curta do mouse
function Manager:drawTooltip(mx, my)
    local hover = nil
    for _, it in ipairs(self.items) do
        if it.tip and it.kind ~= "label" and inside(mx, my, it.x, it.y, it.w, it.h) then
            hover = it
            break
        end
    end
    local now = love.timer.getTime()
    if hover ~= self._tipItem then
        self._tipItem, self._tipSince = hover, now
    end
    if not hover or now - (self._tipSince or 0) < 0.35 then return end
    W.tooltip(hover.tip, mx, my)
end

-- desenha uma caixinha de tooltip com quebra de linha, presa à tela
function W.tooltip(text, mx, my)
    local sw, sh = love.graphics.getDimensions()
    local font = love.graphics.getFont()
    local maxW = 280
    local _, lines = font:getWrap(text, maxW)
    local tw = 0
    for _, ln in ipairs(lines) do tw = math.max(tw, font:getWidth(ln)) end
    local th = #lines * font:getHeight() + 10
    local bx = math.min(mx + 16, sw - tw - 18)
    local by = math.min(my + 18, sh - th - 6)
    love.graphics.setColor(0.07, 0.07, 0.1, 0.96)
    love.graphics.rectangle("fill", bx, by, tw + 12, th, 4, 4)
    love.graphics.setColor(0.5, 0.55, 0.75)
    love.graphics.rectangle("line", bx, by, tw + 12, th, 4, 4)
    love.graphics.setColor(0.92, 0.93, 1)
    love.graphics.printf(text, bx + 6, by + 5, maxW)
    love.graphics.setColor(1, 1, 1)
end

-- helpers de valor
function W.num(field, default)
    local n = tonumber(field.value)
    if n == nil then return default or 0 end
    return math.floor(n)
end

return W
