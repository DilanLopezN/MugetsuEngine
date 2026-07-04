-- Layout runtime: carrega manifests de layout e resolve anchors para bounds.

local Layout = { cache = {}, resolved = {} }

local function loadLua(path)
    if not love or not love.filesystem or not love.filesystem.getInfo(path) then return nil end
    local chunk, err = love.filesystem.load(path)
    if not chunk then return nil, err end
    local ok, data = pcall(chunk)
    if ok and type(data) == "table" then return data end
    return nil, data
end

local function copyRect(r)
    if not r then return nil end
    return { x = r.x, y = r.y, w = r.w, h = r.h, skin = r.skin, visible = r.visible }
end

function Layout.load(screenId)
    if Layout.cache[screenId] then return Layout.cache[screenId] end
    local data = loadLua("assets/gui/layouts/" .. tostring(screenId) .. ".lua")
    if not data then data = { version = 1, screen = screenId, elements = {} } end
    Layout.cache[screenId] = data
    return data
end

function Layout.clear(screenId)
    if screenId then
        Layout.cache[screenId] = nil
        Layout.resolved[screenId] = nil
    else
        Layout.cache, Layout.resolved = {}, {}
    end
end

local function anchorOrigin(anchor, sw, sh, w, h)
    if anchor == "top_right" then return sw - w, 0 end
    if anchor == "bottom_left" then return 0, sh - h end
    if anchor == "bottom_right" then return sw - w, sh - h end
    if anchor == "center" then return (sw - w) / 2, (sh - h) / 2 end
    if anchor == "bottom_center" then return (sw - w) / 2, sh - h end
    if anchor == "top_center" then return (sw - w) / 2, 0 end
    if anchor == "center_left" then return 0, (sh - h) / 2 end
    if anchor == "center_right" then return sw - w, (sh - h) / 2 end
    return 0, 0
end

function Layout.resolveNode(node, sw, sh)
    node = node or {}
    local w = tonumber(node.w) or 0
    local h = tonumber(node.h) or 0
    if node.anchor == "stretch" then
        local l = tonumber(node.left) or tonumber(node.x) or 0
        local t = tonumber(node.top) or tonumber(node.y) or 0
        local r = tonumber(node.right) or 0
        local b = tonumber(node.bottom) or 0
        return {
            x = l,
            y = t,
            w = math.max(0, sw - l - r),
            h = math.max(0, sh - t - b),
            skin = node.skin,
            visible = node.visible ~= false,
        }
    end
    local ox, oy = anchorOrigin(node.anchor or "top_left", sw, sh, w, h)
    local x = ox + (tonumber(node.x) or 0)
    local y = oy + (tonumber(node.y) or 0)
    if node.minW then w = math.max(w, tonumber(node.minW) or w) end
    if node.minH then h = math.max(h, tonumber(node.minH) or h) end
    if node.maxW then w = math.min(w, tonumber(node.maxW) or w) end
    if node.maxH then h = math.min(h, tonumber(node.maxH) or h) end
    return { x = math.floor(x + 0.5), y = math.floor(y + 0.5), w = w, h = h, skin = node.skin, visible = node.visible ~= false }
end

function Layout.resolve(screenId, sw, sh)
    if not sw or not sh then sw, sh = love.graphics.getDimensions() end
    local key = tostring(sw) .. "x" .. tostring(sh)
    Layout.resolved[screenId] = Layout.resolved[screenId] or {}
    if Layout.resolved[screenId][key] then return Layout.resolved[screenId][key] end
    local data = Layout.load(screenId)
    local out = {}
    for id, node in pairs(data.elements or {}) do
        out[id] = Layout.resolveNode(node, sw, sh)
    end
    Layout.resolved[screenId][key] = out
    return out
end

function Layout.get(screenId, elementId, sw, sh)
    local r = Layout.resolve(screenId, sw, sh)[elementId]
    return copyRect(r)
end

function Layout.validate(data)
    if type(data) ~= "table" then return false, "layout precisa ser tabela" end
    if type(data.elements) ~= "table" then return false, "layout sem elements" end
    for id, node in pairs(data.elements) do
        if type(id) ~= "string" or type(node) ~= "table" then return false, "elemento invalido" end
        if node.anchor ~= "stretch" and (not tonumber(node.w) or not tonumber(node.h)) then
            return false, "elemento sem w/h: " .. id
        end
    end
    return true
end

return Layout
