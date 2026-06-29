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

function Manager:button(x, y, w, h, label, onClick)
    local b = { kind = "button", x = x, y = y, w = w, h = h, label = label,
                onClick = onClick, active = false, enabled = true }
    self.items[#self.items + 1] = b
    return b
end

function Manager:field(x, y, w, h, label, value, numeric, password)
    local f = { kind = "field", x = x, y = y, w = w, h = h, label = label,
                value = Utf8.clean(tostring(value or "")), numeric = numeric or false,
                password = password or false }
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
            return true
        end
    end
    return false
end

function Manager:textinput(t)
    local f = self.focus
    if not f then return end
    if f.numeric then
        if t:match("[%d%-]") then f.value = Utf8.append(f.value, t) end
    else
        f.value = Utf8.append(f.value, t, 60)
    end
end

function Manager:keypressed(key)
    local f = self.focus
    if not f then return false end
    if key == "backspace" then
        f.value = Utf8.backspace(f.value)
        return true
    elseif key == "return" or key == "tab" then
        self.focus = nil
        return true
    end
    return false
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
            it.value = Utf8.clean(it.value)
            local shown = it.password and string.rep("*", Utf8.len(it.value)) or it.value
            love.graphics.setScissor(it.x, it.y, it.w, it.h)
            Skin.setColor(Skin.col.text)
            love.graphics.print(shown .. (foc and "_" or ""), it.x + 6, it.y + (it.h - 14) / 2)
            love.graphics.setScissor()
        elseif it.kind == "label" then
            Skin.setColor(Skin.col.text)
            love.graphics.print(it.text, it.x, it.y)
        end
    end
    love.graphics.setColor(1, 1, 1)
end

-- helpers de valor
function W.num(field, default)
    local n = tonumber(field.value)
    if n == nil then return default or 0 end
    return math.floor(n)
end

return W
