-- SkinRuntime: desenha assets skinados com fallback procedural.
-- Core inicial para temas em assets/gui/themes/<nome>/theme.lua.

local Gfx = require("src.gfx")

local Runtime = {
    themeName = "default",
    theme = nil,
    images = {},
    quads = {},
}

local fallbackColors = {
    panel = { 0.10, 0.11, 0.15, 0.98 },
    panelHi = { 0.16, 0.17, 0.24, 1 },
    border = { 0.34, 0.38, 0.52, 1 },
    btn = { 0.20, 0.22, 0.30, 1 },
    btnHov = { 0.28, 0.32, 0.44, 1 },
    btnAct = { 0.20, 0.45, 0.78, 1 },
    field = { 0.07, 0.08, 0.11, 1 },
    text = { 0.90, 0.92, 0.97, 1 },
}

local function setc(c)
    c = c or { 1, 1, 1, 1 }
    love.graphics.setColor(c[1], c[2], c[3], c[4] or 1)
end

local function loadLua(path)
    if not love or not love.filesystem or not love.filesystem.getInfo(path) then return nil end
    local chunk = love.filesystem.load(path)
    if not chunk then return nil end
    local ok, data = pcall(chunk)
    if ok and type(data) == "table" then return data end
    return nil
end

local function defaultTheme()
    return {
        name = "default",
        basePath = "assets/gui",
        colors = fallbackColors,
        assets = {
            ["fallback.panel"] = { fallback = "panel" },
            ["fallback.button"] = { fallback = "button" },
            ["fallback.field"] = { fallback = "field" },
            ["bar.hp"] = { fallback = "bar", fallbackColor = { 0.8, 0.15, 0.15, 1 } },
            ["bar.ea"] = { fallback = "bar", fallbackColor = { 0.2, 0.4, 0.9, 1 } },
            ["bar.ear"] = { fallback = "bar", fallbackColor = { 0.92, 0.92, 0.98, 1 }, textColor = { 0, 0, 0, 1 } },
            ["bar.exp"] = { fallback = "bar", fallbackColor = { 0.9, 0.8, 0.2, 1 } },
        },
    }
end

function Runtime.loadTheme(name)
    name = name or "default"
    local data = loadLua("assets/gui/themes/" .. name .. "/theme.lua")
    if not data and name ~= "default" then data = loadLua("assets/gui/themes/default/theme.lua") end
    return data or defaultTheme()
end

function Runtime.setTheme(name)
    Runtime.themeName = name or "default"
    Runtime.theme = Runtime.loadTheme(Runtime.themeName)
    Runtime.images, Runtime.quads = {}, {}
end

function Runtime.current()
    if not Runtime.theme then Runtime.setTheme(Runtime.themeName) end
    return Runtime.theme
end

function Runtime.asset(id)
    local theme = Runtime.current()
    return (theme.assets or {})[id] or (theme.assets or {})["fallback.panel"] or { fallback = "panel" }
end

local function assetPath(spec, state)
    if not spec then return nil end
    local path = spec.path
    if spec.states and state and spec.states[state] then path = spec.states[state] end
    if not path then return nil end
    local base = Runtime.current().basePath or "assets/gui"
    if path:match("^assets/") then return path end
    return base .. "/" .. path
end

function Runtime.image(spec, state)
    local path = assetPath(spec, state)
    if not path then return nil end
    if Runtime.images[path] ~= nil then return Runtime.images[path] or nil end
    local rec = Gfx.load(path, { colorKey = spec.colorKey })
    Runtime.images[path] = rec or false
    return rec
end

local function quad(key, x, y, w, h, iw, ih)
    local q = Runtime.quads[key]
    if not q then
        q = love.graphics.newQuad(x, y, w, h, iw, ih)
        Runtime.quads[key] = q
    end
    return q
end

local function drawRec(rec, x, y, w, h)
    if not rec then return false end
    Gfx.useKey(rec)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(rec.image, x, y, 0, w / rec.w, h / rec.h)
    Gfx.clear()
    return true
end

local function drawNine(rec, x, y, w, h, slice)
    if not rec then return false end
    local l = math.min(slice.left or 0, rec.w)
    local t = math.min(slice.top or 0, rec.h)
    local r = math.min(slice.right or 0, rec.w - l)
    local b = math.min(slice.bottom or 0, rec.h - t)
    local cw, ch = math.max(0, rec.w - l - r), math.max(0, rec.h - t - b)
    local dw, dh = math.max(0, w - l - r), math.max(0, h - t - b)
    local path = rec.path or tostring(rec)
    local parts = {
        { 0, 0, l, t, x, y, l, t },
        { l, 0, cw, t, x + l, y, dw, t },
        { rec.w - r, 0, r, t, x + l + dw, y, r, t },
        { 0, t, l, ch, x, y + t, l, dh },
        { l, t, cw, ch, x + l, y + t, dw, dh },
        { rec.w - r, t, r, ch, x + l + dw, y + t, r, dh },
        { 0, rec.h - b, l, b, x, y + t + dh, l, b },
        { l, rec.h - b, cw, b, x + l, y + t + dh, dw, b },
        { rec.w - r, rec.h - b, r, b, x + l + dw, y + t + dh, r, b },
    }
    Gfx.useKey(rec)
    love.graphics.setColor(1, 1, 1)
    for i, p in ipairs(parts) do
        if p[3] > 0 and p[4] > 0 and p[7] > 0 and p[8] > 0 then
            local q = quad(path .. ":" .. i, p[1], p[2], p[3], p[4], rec.w, rec.h)
            love.graphics.draw(rec.image, q, p[5], p[6], 0, p[7] / p[3], p[8] / p[4])
        end
    end
    Gfx.clear()
    return true
end

function Runtime.drawFallback(kind, x, y, w, h, opts)
    opts = opts or {}
    if kind == "button" then
        local state = opts.state or "normal"
        setc(state == "active" and fallbackColors.btnAct or state == "hover" and fallbackColors.btnHov or fallbackColors.btn)
        love.graphics.rectangle("fill", x, y, w, h, 4, 4)
        setc(fallbackColors.border)
        love.graphics.rectangle("line", x, y, w, h, 4, 4)
    elseif kind == "field" then
        setc(fallbackColors.field)
        love.graphics.rectangle("fill", x, y, w, h, 3, 3)
        setc(fallbackColors.border)
        love.graphics.rectangle("line", x, y, w, h, 3, 3)
    elseif kind == "bar" then
        love.graphics.setColor(0, 0, 0, 0.7)
        love.graphics.rectangle("fill", x - 1, y - 1, w + 2, h + 2)
        love.graphics.setColor(0.15, 0.15, 0.15, 1)
        love.graphics.rectangle("fill", x, y, w, h)
        setc(opts.color or { 1, 1, 1, 1 })
        love.graphics.rectangle("fill", x, y, w * math.max(0, math.min(1, opts.frac or 0)), h)
    else
        love.graphics.setColor(0, 0, 0, 0.45)
        love.graphics.rectangle("fill", x + 3, y + 5, w, h, 8, 8)
        setc(fallbackColors.panel)
        love.graphics.rectangle("fill", x, y, w, h, 8, 8)
        setc(fallbackColors.border)
        love.graphics.rectangle("line", x, y, w, h, 8, 8)
    end
    love.graphics.setColor(1, 1, 1)
end

function Runtime.draw(id, x, y, w, h, opts)
    opts = opts or {}
    local spec = Runtime.asset(id)
    local rec = Runtime.image(spec, opts.state)
    local ok = false
    if rec then
        if spec.mode == "nine" and spec.slice then ok = drawNine(rec, x, y, w, h, spec.slice)
        else ok = drawRec(rec, x, y, w, h) end
    end
    if not ok then Runtime.drawFallback(spec.fallback or opts.fallback or "panel", x, y, w, h, opts) end
end

function Runtime.drawBar(id, x, y, w, h, frac, opts)
    opts = opts or {}
    local spec = Runtime.asset(id)
    local rec = Runtime.image(spec, opts.state)
    Runtime.drawFallback("bar", x, y, w, h, { frac = frac, color = spec.fallbackColor or opts.color })
    if rec then
        love.graphics.setScissor(x, y, w * math.max(0, math.min(1, frac or 0)), h)
        Runtime.draw(id, x, y, w, h, { fallback = "bar" })
        love.graphics.setScissor()
    end
    if opts.text and opts.text ~= "" then
        setc(spec.textColor or opts.textColor or fallbackColors.text)
        love.graphics.print(opts.text, x + 4, y + (h - 14) / 2)
        love.graphics.setColor(1, 1, 1)
    end
end

function Runtime.invalidate(id)
    if id then
        local rec = Runtime.image(Runtime.asset(id))
        if rec and rec.path then Gfx.invalidate(rec.path) end
    end
    Runtime.images, Runtime.quads = {}, {}
end

return Runtime
