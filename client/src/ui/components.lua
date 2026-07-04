-- Componentes UI skinados. Core inicial: wrappers leves sobre SkinRuntime.

local Skin = require("src.ui.skinruntime")
local Layout = require("src.ui.layout")

local UI = {}

local function bounds(screen, id, x, y, w, h)
    if screen and id then
        local r = Layout.get(screen, id)
        if r then return r.x, r.y, r.w, r.h, r.skin end
    end
    return x, y, w, h, nil
end

function UI.panel(id, x, y, w, h, opts)
    opts = opts or {}
    local skin = opts.skin or id or "fallback.panel"
    Skin.draw(skin, x, y, w, h, { fallback = "panel" })
    if opts.title then
        love.graphics.setColor(1, 1, 1)
        love.graphics.print(opts.title, x + 12, y + 6)
    end
end

function UI.layoutPanel(screen, id, opts)
    opts = opts or {}
    local x, y, w, h, skin = bounds(screen, id)
    if not x then return nil end
    UI.panel(skin or id, x, y, w, h, opts)
    return { x = x, y = y, w = w, h = h }
end

function UI.button(id, x, y, w, h, opts)
    opts = opts or {}
    Skin.draw(opts.skin or id or "fallback.button", x, y, w, h, {
        fallback = "button",
        state = opts.state,
    })
    if opts.text then
        love.graphics.setColor(1, 1, 1)
        local fw = love.graphics.getFont():getWidth(opts.text)
        love.graphics.print(opts.text, x + math.max(4, (w - fw) / 2), y + (h - 14) / 2)
    end
end

function UI.field(id, x, y, w, h, opts)
    opts = opts or {}
    Skin.draw(opts.skin or id or "fallback.field", x, y, w, h, {
        fallback = "field",
        state = opts.focused and "focused" or "normal",
    })
end

function UI.slot(id, x, y, w, h, opts)
    opts = opts or {}
    Skin.draw(opts.skin or id or "fallback.field", x, y, w, h, {
        fallback = "field",
        state = opts.active and "active" or "normal",
    })
end

function UI.bar(id, x, y, w, h, value, maxValue, opts)
    opts = opts or {}
    local frac = (tonumber(value) or 0) / math.max(1, tonumber(maxValue) or 1)
    Skin.drawBar(opts.skin or id, x, y, w, h, frac, opts)
end

return UI
