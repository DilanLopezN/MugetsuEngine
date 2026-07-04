-- Editor local para serviços com IA. Gera ícones, animações, spritesheets e
-- tilesets via ai_services e salva nos diretórios de assets usados pela engine.

local W = require("src.widgets")
local Skin = require("src.skin")
local SpellGfx = require("src.spellgfx")
local ItemGfx = require("src.itemgfx")
local Gfx = require("src.gfx")
local Tileset = require("src.tileset")

local AIHelp = {}
AIHelp.__index = AIHelp

local MAX_ICONS = 8
local MAX_ANIMS = 6
local MAX_SPRITES = 6
local MAX_TILESETS = 4
local MAX_ITEMS = 8
local MAX_GUI = 6
local DEFAULT_ICON_PROMPT = "icone de tecnica azul, energia concentrada"
local DEFAULT_ANIM_PROMPT = "explosao de chakra azul em 6 frames, energia circular crescente"
local DEFAULT_SPRITE_PROMPT = "personagem ninja adolescente, corpo base neutro, roupa simples"
local DEFAULT_TILESET_PROMPT = "tileset top-down de vila ninja com grama, terra, pedra, agua, caminhos e decoracoes"
local DEFAULT_ITEM_PROMPT = "icone de item RPG, talisma amaldiçoado brilhante, inventario 2D"
local DEFAULT_GUI_PROMPT = "painel de interface RPG anime, moldura escura elegante, botoes e ornamentos discretos"
local ICON_DIR = "assets/spellicons"
local ANIM_DIR = "assets/animations"
local SPRITE_DIR = "assets/characters"
local TILESET_DIR = "assets/tilesets"
local ITEM_DIR = "assets/items"
local GUI_DIR = "assets/gui/main"

local THREAD_CODE = [[
local req = love.thread.getChannel("aihelp_req")
local res = love.thread.getChannel("aihelp_res")
local okHttp, http = pcall(require, "socket.http")
local okLtn12, ltn12 = pcall(require, "ltn12")
if okHttp and http then http.TIMEOUT = 300 end
while true do
    local job = req:demand()
    if type(job) == "table" and job.quit then break end
    if not (okHttp and okLtn12) then
        res:push({ ok = false, tag = job and job.tag, error = "LuaSocket nao esta disponivel neste cliente LÖVE." })
    else
        local chunks = {}
        local ok, result, code = pcall(http.request, {
            url = job.url,
            method = "POST",
            headers = {
                ["Content-Type"] = "application/json",
                ["Content-Length"] = tostring(#job.body),
            },
            source = ltn12.source.string(job.body),
            sink = ltn12.sink.table(chunks),
        })
        if not ok then
            res:push({ ok = false, tag = job.tag, error = tostring(result) })
        else
            local status = tonumber(code) or 0
            if status == 0 and result == nil then
                res:push({ ok = false, tag = job.tag, error = tostring(code or "falha de conexao") })
            else
                res:push({ ok = status >= 200 and status < 300, tag = job.tag, code = status, body = table.concat(chunks) })
            end
        end
    end
end
]]

local function esc(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\r", "\\r")
    return s
end

local function sanitizeSpritePrompt(s)
    s = tostring(s or "")
    local original = s
    s = s:gsub("[Ss]em%s+roupas?", "base manequim com body suit neutro")
    s = s:gsub("%f[%a][Nn]u%f[%A]", "base manequim com body suit neutro")
    s = s:gsub("%f[%a][Nn]ua%f[%A]", "base manequim com body suit neutro")
    s = s:gsub("%f[%a][Pp]elad[ao]%f[%A]", "base manequim com body suit neutro")
    s = s:gsub("[Oo]rgaos?%s+sexuais", "sem detalhes anatomicos")
    s = s:gsub("[Óó]rg[aã]os?%s+sexuais", "sem detalhes anatomicos")
    s = s:gsub("[Gg]enitais", "sem detalhes anatomicos")
    return s, s ~= original
end

local function jsonValue(body, key)
    local raw = (body or ""):match('"' .. key .. '"%s*:%s*"(.-)"')
    if not raw then return nil end
    raw = raw:gsub("\\n", "\n"):gsub("\\r", "\r"):gsub('\\"', '"'):gsub("\\\\", "\\")
    return raw
end

local function jsonValues(body, key)
    local out = {}
    for raw in tostring(body or ""):gmatch('"' .. key .. '"%s*:%s*"(.-)"') do
        raw = raw:gsub("\\n", "\n"):gsub("\\r", "\r"):gsub('\\"', '"'):gsub("\\\\", "\\")
        out[#out + 1] = raw
    end
    return out
end

local function writeFile(path, bytes)
    local f = io.open(path, "wb")
    if not f then return false end
    f:write(bytes)
    f:close()
    return true
end

local function maxAssetNum(dir)
    local maxNum = 0
    local ok, items = pcall(love.filesystem.getDirectoryItems, dir)
    if ok and items then
        for _, name in ipairs(items) do
            local n = tonumber(name:match("^(%d+)%.%w+$"))
            if n and n > maxNum then maxNum = n end
        end
    end
    return maxNum
end

local function nextAssetNum(dir, rows)
    local maxNum = maxAssetNum(dir)
    for _, row in ipairs(rows or {}) do
        local n = tonumber(row.num)
        if n and n > maxNum then maxNum = n end
    end
    return tostring(maxNum + 1)
end

local function saveAssetBytes(dir, num, bytes)
    local rel = ("%s/%d.png"):format(dir, num)
    local tried = {}
    local function try(path)
        if not path or tried[path] then return nil end
        tried[path] = true
        if writeFile(path, bytes) then return path end
        return nil
    end

    local source = love.filesystem.getSource and love.filesystem.getSource() or nil
    if source and source ~= "" and not source:match("%.love$") then
        local p = try(source .. "/" .. rel)
        if p then return true, p end
    end

    local base = love.filesystem.getSourceBaseDirectory and love.filesystem.getSourceBaseDirectory() or nil
    if base and base ~= "" then
        local p = try(base .. "/" .. rel) or try(base .. "/client/" .. rel)
        if p then return true, p end
    end

    pcall(love.filesystem.createDirectory, "assets")
    pcall(love.filesystem.createDirectory, dir)
    local ok = pcall(love.filesystem.write, rel, bytes)
    if ok then return true, "save/" .. rel end
    return false, "Nao consegui escrever em " .. dir .. "."
end

local function imageFromBase64(b64)
    local ok, bytes = pcall(love.data.decode, "string", "base64", b64)
    if not ok or not bytes then return nil, nil, "Nao consegui decodificar a imagem." end
    local okImg, img = pcall(function()
        local fd = love.filesystem.newFileData(bytes, "ai_asset.png")
        local im = love.graphics.newImage(fd)
        im:setFilter("linear", "linear")
        return im
    end)
    if not okImg then return nil, nil, "A IA retornou dados que nao viraram imagem." end
    return bytes, img, nil
end

local function syncRows(rows, rowFields, mode)
    for i, fields in ipairs(rowFields or {}) do
        if rows[i] then
            rows[i].num = fields.num.value or rows[i].num
            rows[i].prompt = fields.prompt.value or rows[i].prompt
            if mode == "animations" then
                rows[i].frames = fields.frames.value or rows[i].frames
            elseif mode == "sprites" then
                rows[i].kind = fields.kind.value or rows[i].kind
                rows[i].cols = fields.cols.value or rows[i].cols
                rows[i].rows = fields.rows.value or rows[i].rows
                rows[i].frameW = fields.frameW.value or rows[i].frameW
                rows[i].frameH = fields.frameH.value or rows[i].frameH
                rows[i].zoom = fields.zoom.value or rows[i].zoom
            elseif mode == "tilesets" then
                rows[i].cols = fields.cols.value or rows[i].cols
                rows[i].rows = fields.rows.value or rows[i].rows
                rows[i].tile = fields.tile.value or rows[i].tile
            end
        end
    end
end

local function collectRows(rows, rowFields, mode)
    syncRows(rows, rowFields, mode)
    local items, pendingRows = {}, {}
    for i, row in ipairs(rows) do
        local prompt = row.prompt or ""
        if prompt:gsub("%s+", "") ~= "" then
            if mode == "animations" then
                local frames = math.max(2, math.min(12, tonumber(row.frames) or 6))
                row.frames = tostring(frames)
                items[#items + 1] = ('{"prompt":"%s","frames":%d}'):format(esc(prompt), frames)
            elseif mode == "sprites" then
                local cols = math.max(1, math.min(12, tonumber(row.cols) or 4))
                local sheetRows = math.max(1, math.min(8, tonumber(row.rows) or 4))
                local frameW = math.max(16, math.min(256, tonumber(row.frameW) or 64))
                local frameH = math.max(16, math.min(256, tonumber(row.frameH) or 64))
                local safePrompt, changed = sanitizeSpritePrompt(prompt)
                row.cols, row.rows = tostring(cols), tostring(sheetRows)
                row.frameW, row.frameH = tostring(frameW), tostring(frameH)
                items[#items + 1] = ('{"prompt":"%s","kind":"%s","cols":%d,"rows":%d,"frameW":%d,"frameH":%d}'):format(
                    esc(safePrompt), esc(row.kind or "completo"), cols, sheetRows, frameW, frameH)
                if changed then row.status = "prompt adaptado" end
            elseif mode == "tilesets" then
                local cols = math.max(4, math.min(64, tonumber(row.cols) or 32))
                local sheetRows = math.max(4, math.min(64, tonumber(row.rows) or 32))
                local tile = 32
                row.cols, row.rows, row.tile = tostring(cols), tostring(sheetRows), tostring(tile)
                items[#items + 1] = ('{"prompt":"%s","cols":%d,"rows":%d,"tileSize":%d}'):format(esc(prompt), cols, sheetRows, tile)
            else
                items[#items + 1] = ('{"prompt":"%s"}'):format(esc(prompt))
            end
            pendingRows[#pendingRows + 1] = i
            if row.status ~= "prompt adaptado" then row.status = "na fila" end
        else
            row.status = "sem prompt"
        end
    end
    return items, pendingRows
end

function AIHelp.new(api)
    local self = setmetatable({}, AIHelp)
    self.api = api or {}
    self.req = love.thread.getChannel("aihelp_req")
    self.res = love.thread.getChannel("aihelp_res")
    self.thread = love.thread.newThread(THREAD_CODE)
    self.thread:start()
    self.status = "Servico local esperado em http://127.0.0.1:8787."
    self.busy = false
    self.tab = "icons"
    self.rows = {
        { num = nextAssetNum(ICON_DIR), prompt = DEFAULT_ICON_PROMPT, status = "vazio" },
    }
    self.animRows = {
        { num = nextAssetNum(ANIM_DIR), frames = "6", prompt = DEFAULT_ANIM_PROMPT, status = "vazio" },
    }
    self.spriteRows = {
        { num = nextAssetNum(SPRITE_DIR), kind = "completo", cols = "4", rows = "4", frameW = "64", frameH = "64", zoom = "100", prompt = DEFAULT_SPRITE_PROMPT, status = "vazio" },
    }
    self.tilesetRows = {
        { num = nextAssetNum(TILESET_DIR), cols = "32", rows = "32", tile = "32", prompt = DEFAULT_TILESET_PROMPT, status = "vazio" },
    }
    self.itemRows = {
        { num = nextAssetNum(ITEM_DIR), prompt = DEFAULT_ITEM_PROMPT, status = "vazio" },
    }
    self.guiRows = {
        { num = nextAssetNum(GUI_DIR), prompt = DEFAULT_GUI_PROMPT, status = "vazio" },
    }
    self:buildUI()
    return self
end

function AIHelp:switchTab(tab)
    self:syncFields()
    self.tab = tab
    self:buildUI()
end

function AIHelp:syncFields()
    syncRows(self.rows, self.rowFields or {}, "icons")
    syncRows(self.animRows, self.animFields or {}, "animations")
    syncRows(self.spriteRows, self.spriteFields or {}, "sprites")
    syncRows(self.tilesetRows, self.tilesetFields or {}, "tilesets")
    syncRows(self.itemRows, self.itemFields or {}, "items")
    syncRows(self.guiRows, self.guiFields or {}, "gui")
end

function AIHelp:addIconRow()
    if #self.rows >= MAX_ICONS then self.status = ("Limite de %d icones por lote."):format(MAX_ICONS); return end
    self.rows[#self.rows + 1] = { num = nextAssetNum(ICON_DIR, self.rows), prompt = "", status = "vazio" }
    self:buildUI()
end

function AIHelp:removeIconRow()
    if #self.rows <= 1 then self.status = "Mantenha pelo menos 1 icone."; return end
    self.rows[#self.rows] = nil
    self:buildUI()
end

function AIHelp:addAnimRow()
    if #self.animRows >= MAX_ANIMS then self.status = ("Limite de %d animacoes por lote."):format(MAX_ANIMS); return end
    self.animRows[#self.animRows + 1] = { num = nextAssetNum(ANIM_DIR, self.animRows), frames = "6", prompt = "", status = "vazio" }
    self:buildUI()
end

function AIHelp:removeAnimRow()
    if #self.animRows <= 1 then self.status = "Mantenha pelo menos 1 animacao."; return end
    self.animRows[#self.animRows] = nil
    self:buildUI()
end

function AIHelp:addSpriteRow()
    if #self.spriteRows >= MAX_SPRITES then self.status = ("Limite de %d sprites por lote."):format(MAX_SPRITES); return end
    self.spriteRows[#self.spriteRows + 1] = { num = nextAssetNum(SPRITE_DIR, self.spriteRows), kind = "completo", cols = "4", rows = "4", frameW = "64", frameH = "64", zoom = "100", prompt = "", status = "vazio" }
    self:buildUI()
end

function AIHelp:removeSpriteRow()
    if #self.spriteRows <= 1 then self.status = "Mantenha pelo menos 1 sprite."; return end
    self.spriteRows[#self.spriteRows] = nil
    self:buildUI()
end

function AIHelp:addTilesetRow()
    if #self.tilesetRows >= MAX_TILESETS then self.status = ("Limite de %d tilesets por lote."):format(MAX_TILESETS); return end
    self.tilesetRows[#self.tilesetRows + 1] = { num = nextAssetNum(TILESET_DIR, self.tilesetRows), cols = "32", rows = "32", tile = "32", prompt = "", status = "vazio" }
    self:buildUI()
end

function AIHelp:removeTilesetRow()
    if #self.tilesetRows <= 1 then self.status = "Mantenha pelo menos 1 tileset."; return end
    self.tilesetRows[#self.tilesetRows] = nil
    self:buildUI()
end

function AIHelp:addItemRow()
    if #self.itemRows >= MAX_ITEMS then self.status = ("Limite de %d itens por lote."):format(MAX_ITEMS); return end
    self.itemRows[#self.itemRows + 1] = { num = nextAssetNum(ITEM_DIR, self.itemRows), prompt = "", status = "vazio" }
    self:buildUI()
end

function AIHelp:removeItemRow()
    if #self.itemRows <= 1 then self.status = "Mantenha pelo menos 1 item."; return end
    self.itemRows[#self.itemRows] = nil
    self:buildUI()
end

function AIHelp:addGuiRow()
    if #self.guiRows >= MAX_GUI then self.status = ("Limite de %d imagens de GUI por lote."):format(MAX_GUI); return end
    self.guiRows[#self.guiRows + 1] = { num = nextAssetNum(GUI_DIR, self.guiRows), prompt = "", status = "vazio" }
    self:buildUI()
end

function AIHelp:removeGuiRow()
    if #self.guiRows <= 1 then self.status = "Mantenha pelo menos 1 imagem de GUI."; return end
    self.guiRows[#self.guiRows] = nil
    self:buildUI()
end

function AIHelp:setSpriteZoom(row, delta)
    local z = tonumber(row.zoom) or 100
    z = math.max(25, math.min(500, z + delta))
    row.zoom = tostring(z)
    self:buildUI()
end

function AIHelp:buildUI()
    local w, h = love.graphics.getDimensions()
    self.x, self.y = 44, 54
    self.w, self.h = math.min(1100, w - 88), math.min(660, h - 98)
    local x, y = self.x + 24, self.y + 68
    self.ui = W.newManager()
    self.rowFields, self.animFields, self.spriteFields, self.tilesetFields = {}, {}, {}, {}
    self.itemFields, self.guiFields = {}, {}

    self.ui:button(self.x + self.w - 112, self.y + 18, 84, 28, "Fechar", function() self:close() end)

    local bIcons = self.ui:button(x, y, 108, 28, "Icones", function() self:switchTab("icons") end)
    local bAnims = self.ui:button(x + 116, y, 128, 28, "Animacoes", function() self:switchTab("animations") end)
    local bSprites = self.ui:button(x + 252, y, 108, 28, "Sprites", function() self:switchTab("sprites") end)
    local bTilesets = self.ui:button(x + 368, y, 118, 28, "Tilesets", function() self:switchTab("tilesets") end)
    local bItems = self.ui:button(x + 494, y, 96, 28, "Items", function() self:switchTab("items") end)
    local bGui = self.ui:button(x + 598, y, 82, 28, "GUI", function() self:switchTab("gui") end)
    bIcons.active = self.tab == "icons"
    bAnims.active = self.tab == "animations"
    bSprites.active = self.tab == "sprites"
    bTilesets.active = self.tab == "tilesets"
    bItems.active = self.tab == "items"
    bGui.active = self.tab == "gui"

    local serviceY = y + 44
    self.fUrl = self.ui:field(x, serviceY, 360, 28, "Servico", self.fUrl and self.fUrl.value or "http://127.0.0.1:8787", false)

    if self.tab == "animations" then
        self:buildAnimationTab(x, serviceY + 58)
    elseif self.tab == "sprites" then
        self:buildSpriteTab(x, serviceY + 58)
    elseif self.tab == "tilesets" then
        self:buildTilesetTab(x, serviceY + 58)
    elseif self.tab == "items" then
        self:buildItemTab(x, serviceY + 58)
    elseif self.tab == "gui" then
        self:buildGuiTab(x, serviceY + 58)
    else
        self:buildIconTab(x, serviceY + 58)
    end
end

function AIHelp:close()
    self:syncFields()
    if self.api.close then self.api.close(self) end
end

function AIHelp:buildIconTab(x, rowY)
    self.ui:button(x + 382, rowY - 58, 86, 28, "+ Icone", function() self:syncFields(); self:addIconRow() end)
    self.ui:button(x + 476, rowY - 58, 86, 28, "- Icone", function() self:syncFields(); self:removeIconRow() end)

    for i, row in ipairs(self.rows) do
        local fy = rowY + (i - 1) * 50
        local fNum = self.ui:field(x, fy, 64, 28, ("N %d"):format(i), row.num or tostring(i), true)
        local promptW = math.max(220, math.min(560, self.w - 456))
        local fPrompt = self.ui:field(x + 78, fy, promptW, 28, "Prompt do icone", row.prompt or "", false)
        fPrompt.maxLen = 1600
        fPrompt.scrollTail = true
        self.rowFields[i] = { num = fNum, prompt = fPrompt }
    end

    local btnY = rowY + #self.rows * 50 + 10
    self.ui:button(x, btnY, 132, 30, "Gerar todos", function() self:generateIcons() end)
    self.ui:button(x + 144, btnY, 132, 30, "Salvar todos", function() self:saveIcons() end)
    self.previewBox = { x = self.x + self.w - 352, y = rowY - 58, w = 310, h = 394 }
end

function AIHelp:buildAnimationTab(x, rowY)
    self.ui:button(x + 382, rowY - 58, 110, 28, "+ Anim", function() self:syncFields(); self:addAnimRow() end)
    self.ui:button(x + 500, rowY - 58, 110, 28, "- Anim", function() self:syncFields(); self:removeAnimRow() end)

    for i, row in ipairs(self.animRows) do
        local fy = rowY + (i - 1) * 54
        local fNum = self.ui:field(x, fy, 64, 28, ("N %d"):format(i), row.num or tostring(i), true)
        local fFrames = self.ui:field(x + 78, fy, 64, 28, "Frames", row.frames or "6", true)
        local promptW = math.max(220, math.min(520, self.w - 540))
        local fPrompt = self.ui:field(x + 156, fy, promptW, 28, "Prompt da animacao", row.prompt or "", false)
        fPrompt.maxLen = 1800
        fPrompt.scrollTail = true
        self.animFields[i] = { num = fNum, frames = fFrames, prompt = fPrompt }
    end

    local btnY = rowY + #self.animRows * 54 + 10
    self.ui:button(x, btnY, 146, 30, "Gerar animacoes", function() self:generateAnimations() end)
    self.ui:button(x + 158, btnY, 146, 30, "Salvar todas", function() self:saveAnimations() end)
    self.previewBox = { x = self.x + self.w - 374, y = rowY - 58, w = 334, h = 432 }
end

function AIHelp:buildSpriteTab(x, rowY)
    self.ui:button(x + 382, rowY - 58, 110, 28, "+ Sprite", function() self:syncFields(); self:addSpriteRow() end)
    self.ui:button(x + 500, rowY - 58, 110, 28, "- Sprite", function() self:syncFields(); self:removeSpriteRow() end)

    for i, row in ipairs(self.spriteRows) do
        local fy = rowY + (i - 1) * 66
        local fNum = self.ui:field(x, fy, 54, 26, ("N %d"):format(i), row.num or tostring(i), true)
        local fKind = self.ui:field(x + 64, fy, 90, 26, "Tipo", row.kind or "completo", false)
        local fCols = self.ui:field(x + 164, fy, 42, 26, "Cols", row.cols or "4", true)
        local fRows = self.ui:field(x + 216, fy, 42, 26, "Rows", row.rows or "4", true)
        local fFrameW = self.ui:field(x + 268, fy, 50, 26, "FW", row.frameW or "64", true)
        local fFrameH = self.ui:field(x + 328, fy, 50, 26, "FH", row.frameH or "64", true)
        self.ui:button(x + 388, fy, 22, 26, "-", function() self:syncFields(); self:setSpriteZoom(row, -25) end)
        local fZoom = self.ui:field(x + 414, fy, 48, 26, "Zoom", row.zoom or "100", true)
        self.ui:button(x + 466, fy, 22, 26, "+", function() self:syncFields(); self:setSpriteZoom(row, 25) end)
        local promptW = math.max(220, math.min(360, self.w - 730))
        local fPrompt = self.ui:field(x + 502, fy, promptW, 26, "Prompt do sprite", row.prompt or "", false)
        fPrompt.maxLen = 2000
        fPrompt.scrollTail = true
        fKind.maxLen = 32
        fKind.scrollTail = true
        self.spriteFields[i] = { num = fNum, kind = fKind, cols = fCols, rows = fRows, frameW = fFrameW, frameH = fFrameH, zoom = fZoom, prompt = fPrompt }
    end

    local btnY = rowY + #self.spriteRows * 66 + 10
    self.ui:button(x, btnY, 132, 30, "Gerar sprites", function() self:generateSprites() end)
    self.ui:button(x + 144, btnY, 132, 30, "Salvar todos", function() self:saveSprites() end)
    self.previewBox = { x = self.x + self.w - 374, y = rowY - 58, w = 334, h = 432 }
end

function AIHelp:buildTilesetTab(x, rowY)
    self.ui:button(x + 382, rowY - 58, 110, 28, "+ Tileset", function() self:syncFields(); self:addTilesetRow() end)
    self.ui:button(x + 500, rowY - 58, 110, 28, "- Tileset", function() self:syncFields(); self:removeTilesetRow() end)

    for i, row in ipairs(self.tilesetRows) do
        local fy = rowY + (i - 1) * 58
        local fNum = self.ui:field(x, fy, 58, 28, ("N %d"):format(i), row.num or tostring(i), true)
        local fCols = self.ui:field(x + 72, fy, 52, 28, "Cols", row.cols or "32", true)
        local fRows = self.ui:field(x + 138, fy, 52, 28, "Rows", row.rows or "32", true)
        local fTile = self.ui:field(x + 204, fy, 52, 28, "Tile", row.tile or "32", true)
        local promptW = math.max(260, math.min(560, self.w - 610))
        local fPrompt = self.ui:field(x + 270, fy, promptW, 28, "Prompt do tileset", row.prompt or "", false)
        fPrompt.maxLen = 2000
        fPrompt.scrollTail = true
        self.tilesetFields[i] = { num = fNum, cols = fCols, rows = fRows, tile = fTile, prompt = fPrompt }
    end

    local btnY = rowY + #self.tilesetRows * 58 + 10
    self.ui:button(x, btnY, 142, 30, "Gerar tilesets", function() self:generateTilesets() end)
    self.ui:button(x + 154, btnY, 132, 30, "Salvar todos", function() self:saveTilesets() end)
    self.previewBox = { x = self.x + self.w - 374, y = rowY - 58, w = 334, h = 432 }
end

function AIHelp:buildItemTab(x, rowY)
    self.ui:button(x + 382, rowY - 58, 86, 28, "+ Item", function() self:syncFields(); self:addItemRow() end)
    self.ui:button(x + 476, rowY - 58, 86, 28, "- Item", function() self:syncFields(); self:removeItemRow() end)

    for i, row in ipairs(self.itemRows) do
        local fy = rowY + (i - 1) * 50
        local fNum = self.ui:field(x, fy, 64, 28, ("N %d"):format(i), row.num or tostring(i), true)
        local promptW = math.max(220, math.min(560, self.w - 456))
        local fPrompt = self.ui:field(x + 78, fy, promptW, 28, "Prompt do item", row.prompt or "", false)
        fPrompt.maxLen = 1600
        fPrompt.scrollTail = true
        self.itemFields[i] = { num = fNum, prompt = fPrompt }
    end

    local btnY = rowY + #self.itemRows * 50 + 10
    self.ui:button(x, btnY, 132, 30, "Gerar items", function() self:generateItems() end)
    self.ui:button(x + 144, btnY, 132, 30, "Salvar todos", function() self:saveItems() end)
    self.previewBox = { x = self.x + self.w - 352, y = rowY - 58, w = 310, h = 394 }
end

function AIHelp:buildGuiTab(x, rowY)
    self.ui:button(x + 382, rowY - 58, 86, 28, "+ GUI", function() self:syncFields(); self:addGuiRow() end)
    self.ui:button(x + 476, rowY - 58, 86, 28, "- GUI", function() self:syncFields(); self:removeGuiRow() end)

    for i, row in ipairs(self.guiRows) do
        local fy = rowY + (i - 1) * 54
        local fNum = self.ui:field(x, fy, 64, 28, ("N %d"):format(i), row.num or tostring(i), true)
        local promptW = math.max(260, math.min(600, self.w - 476))
        local fPrompt = self.ui:field(x + 78, fy, promptW, 28, "Prompt da GUI", row.prompt or "", false)
        fPrompt.maxLen = 2000
        fPrompt.scrollTail = true
        self.guiFields[i] = { num = fNum, prompt = fPrompt }
    end

    local btnY = rowY + #self.guiRows * 54 + 10
    self.ui:button(x, btnY, 132, 30, "Gerar GUI", function() self:generateGui() end)
    self.ui:button(x + 144, btnY, 132, 30, "Salvar todos", function() self:saveGui() end)
    self.previewBox = { x = self.x + self.w - 374, y = rowY - 58, w = 334, h = 432 }
end

function AIHelp:baseUrl()
    local base = (self.fUrl.value or ""):gsub("/+$", "")
    if base == "" then self.status = "Informe a URL do ai_services."; return nil end
    return base
end

function AIHelp:generateIcons()
    if self.busy then return end
    local icons, pending = collectRows(self.rows, self.rowFields, "icons")
    if #icons == 0 then self.status = "Digite pelo menos 1 prompt de icone."; return end
    local base = self:baseUrl()
    if not base then return end
    local body = ('{"size":"1024x1024","outputFormat":"png","icons":[%s]}'):format(table.concat(icons, ","))
    self.busy = true
    self.pendingKind = "icons"
    self.pendingRows = pending
    self.status = ("Gerando %d icone(s)..."):format(#icons)
    self.req:push({ tag = "icons", url = base .. "/icons/generate-batch", body = body })
end

function AIHelp:generateAnimations()
    if self.busy then return end
    local animations, pending = collectRows(self.animRows, self.animFields, "animations")
    if #animations == 0 then self.status = "Digite pelo menos 1 prompt de animacao."; return end
    local base = self:baseUrl()
    if not base then return end
    local body = ('{"size":"1536x1024","outputFormat":"png","animations":[%s]}'):format(table.concat(animations, ","))
    self.busy = true
    self.pendingKind = "animations"
    self.pendingRows = pending
    self.status = ("Gerando %d animacao(oes)..."):format(#animations)
    self.req:push({ tag = "animations", url = base .. "/animations/generate-batch", body = body })
end

function AIHelp:generateSprites()
    if self.busy then return end
    local sprites, pending = collectRows(self.spriteRows, self.spriteFields, "sprites")
    if #sprites == 0 then self.status = "Digite pelo menos 1 prompt de sprite."; return end
    local base = self:baseUrl()
    if not base then return end
    local body = ('{"size":"1536x1024","outputFormat":"png","sprites":[%s]}'):format(table.concat(sprites, ","))
    self.busy = true
    self.pendingKind = "sprites"
    self.pendingRows = pending
    self.status = ("Gerando %d sprite(s)..."):format(#sprites)
    self.req:push({ tag = "sprites", url = base .. "/sprites/generate-batch", body = body })
end

function AIHelp:generateTilesets()
    if self.busy then return end
    local tilesets, pending = collectRows(self.tilesetRows, self.tilesetFields, "tilesets")
    if #tilesets == 0 then self.status = "Digite pelo menos 1 prompt de tileset."; return end
    local base = self:baseUrl()
    if not base then return end
    local body = ('{"outputFormat":"png","tilesets":[%s]}'):format(table.concat(tilesets, ","))
    self.busy = true
    self.pendingKind = "tilesets"
    self.pendingRows = pending
    self.status = ("Gerando %d tileset(s)..."):format(#tilesets)
    self.req:push({ tag = "tilesets", url = base .. "/tilesets/generate-batch", body = body })
end

function AIHelp:generateItems()
    if self.busy then return end
    local items, pending = collectRows(self.itemRows, self.itemFields, "items")
    if #items == 0 then self.status = "Digite pelo menos 1 prompt de item."; return end
    local base = self:baseUrl()
    if not base then return end
    local body = ('{"size":"1024x1024","outputFormat":"png","items":[%s]}'):format(table.concat(items, ","))
    self.busy = true
    self.pendingKind = "items"
    self.pendingRows = pending
    self.status = ("Gerando %d item(ns)..."):format(#items)
    self.req:push({ tag = "items", url = base .. "/items/generate-batch", body = body })
end

function AIHelp:generateGui()
    if self.busy then return end
    local gui, pending = collectRows(self.guiRows, self.guiFields, "gui")
    if #gui == 0 then self.status = "Digite pelo menos 1 prompt de GUI."; return end
    local base = self:baseUrl()
    if not base then return end
    local body = ('{"size":"1536x1024","outputFormat":"png","gui":[%s]}'):format(table.concat(gui, ","))
    self.busy = true
    self.pendingKind = "gui"
    self.pendingRows = pending
    self.status = ("Gerando %d imagem(ns) de GUI..."):format(#gui)
    self.req:push({ tag = "gui", url = base .. "/gui/generate-batch", body = body })
end

function AIHelp:receive(msg)
    self.busy = false
    if not msg.ok then
        self.status = "Erro ao gerar: " .. tostring(msg.error or msg.body or ("HTTP " .. tostring(msg.code or "?")))
        if self.api.notify then self.api.notify("AI Helper: erro ao gerar.") end
        return
    end

    local b64s = jsonValues(msg.body, "imageBase64")
    if #b64s == 0 then
        self.status = jsonValue(msg.body, "error") or "Resposta sem imageBase64."
        return
    end

    local rows = self.rows
    if self.pendingKind == "animations" then rows = self.animRows
    elseif self.pendingKind == "sprites" then rows = self.spriteRows end
    if self.pendingKind == "tilesets" then rows = self.tilesetRows end
    if self.pendingKind == "items" then rows = self.itemRows end
    if self.pendingKind == "gui" then rows = self.guiRows end
    local okCount, firstErr = 0, nil
    for i, b64 in ipairs(b64s) do
        local rowIndex = self.pendingRows and self.pendingRows[i] or i
        local row = rows[rowIndex]
        if row then
            local bytes, img, err = imageFromBase64(b64)
            if bytes and img then
                row.bytes = bytes
                row.preview = img
                row.status = "preview pronto"
                okCount = okCount + 1
            else
                row.status = "erro"
                firstErr = firstErr or err
            end
        end
    end

    if okCount > 0 then
        self.status = ("%d preview(s) pronto(s). Revise os numeros e salve."):format(okCount)
        if self.api.notify then self.api.notify("AI Helper: preview pronto.") end
    else
        self.status = firstErr or "A IA retornou dados que nao viraram imagem."
        if self.api.notify then self.api.notify("AI Helper: resposta invalida.") end
    end
end

function AIHelp:saveIcons()
    syncRows(self.rows, self.rowFields, "icons")
    local saved, lastWhere = 0, nil
    for _, row in ipairs(self.rows) do
        if row.bytes then
            local num = math.max(1, tonumber(row.num) or 1)
            local ok, where = saveAssetBytes(ICON_DIR, num, row.bytes)
            if ok then
                SpellGfx.invalidate(num)
                row.status = "salvo"
                saved = saved + 1
                lastWhere = where
            else
                row.status = "erro ao salvar"
                self.status = where
                return
            end
        end
    end
    if saved == 0 then self.status = "Gere pelo menos 1 icone antes de salvar."
    elseif saved == 1 then self.status = ("1 icone salvo em %s."):format(lastWhere or ICON_DIR)
    else self.status = ("%d icones salvos em %s."):format(saved, ICON_DIR) end
end

function AIHelp:saveAnimations()
    syncRows(self.animRows, self.animFields, "animations")
    local saved, lastWhere = 0, nil
    for _, row in ipairs(self.animRows) do
        if row.bytes then
            local num = math.max(1, tonumber(row.num) or 1)
            local ok, where = saveAssetBytes(ANIM_DIR, num, row.bytes)
            if ok then
                Gfx.invalidate(ANIM_DIR .. "/" .. num)
                Gfx.invalidate(ANIM_DIR .. "/" .. num .. ".png")
                row.status = "salvo"
                saved = saved + 1
                lastWhere = where
            else
                row.status = "erro ao salvar"
                self.status = where
                return
            end
        end
    end
    if saved == 0 then self.status = "Gere pelo menos 1 animacao antes de salvar."
    elseif saved == 1 then self.status = ("1 animacao salva em %s."):format(lastWhere or ANIM_DIR)
    else self.status = ("%d animacoes salvas em %s."):format(saved, ANIM_DIR) end
end

function AIHelp:saveSprites()
    syncRows(self.spriteRows, self.spriteFields, "sprites")
    local saved, lastWhere = 0, nil
    for _, row in ipairs(self.spriteRows) do
        if row.bytes then
            local num = math.max(1, tonumber(row.num) or 1)
            local ok, where = saveAssetBytes(SPRITE_DIR, num, row.bytes)
            if ok then
                Gfx.invalidate(SPRITE_DIR .. "/" .. num)
                Gfx.invalidate(SPRITE_DIR .. "/" .. num .. ".png")
                row.status = "salvo"
                saved = saved + 1
                lastWhere = where
            else
                row.status = "erro ao salvar"
                self.status = where
                return
            end
        end
    end
    if saved == 0 then self.status = "Gere pelo menos 1 sprite antes de salvar."
    elseif saved == 1 then self.status = ("1 sprite salvo em %s."):format(lastWhere or SPRITE_DIR)
    else self.status = ("%d sprites salvos em %s."):format(saved, SPRITE_DIR) end
end

function AIHelp:saveTilesets()
    syncRows(self.tilesetRows, self.tilesetFields, "tilesets")
    local saved, lastWhere = 0, nil
    for _, row in ipairs(self.tilesetRows) do
        if row.bytes then
            local num = math.max(1, tonumber(row.num) or 1)
            local ok, where = saveAssetBytes(TILESET_DIR, num, row.bytes)
            if ok then
                Gfx.invalidate(TILESET_DIR .. "/" .. num)
                Gfx.invalidate(TILESET_DIR .. "/" .. num .. ".png")
                Tileset.cache[num] = nil
                row.status = "salvo"
                saved = saved + 1
                lastWhere = where
            else
                row.status = "erro ao salvar"
                self.status = where
                return
            end
        end
    end
    if saved == 0 then self.status = "Gere pelo menos 1 tileset antes de salvar."
    elseif saved == 1 then self.status = ("1 tileset salvo em %s."):format(lastWhere or TILESET_DIR)
    else self.status = ("%d tilesets salvos em %s."):format(saved, TILESET_DIR) end
end

function AIHelp:saveItems()
    syncRows(self.itemRows, self.itemFields, "items")
    local saved, lastWhere = 0, nil
    for _, row in ipairs(self.itemRows) do
        if row.bytes then
            local num = math.max(1, tonumber(row.num) or 1)
            local ok, where = saveAssetBytes(ITEM_DIR, num, row.bytes)
            if ok then
                ItemGfx.invalidate(num)
                row.status = "salvo"
                saved = saved + 1
                lastWhere = where
            else
                row.status = "erro ao salvar"
                self.status = where
                return
            end
        end
    end
    if saved == 0 then self.status = "Gere pelo menos 1 item antes de salvar."
    elseif saved == 1 then self.status = ("1 item salvo em %s."):format(lastWhere or ITEM_DIR)
    else self.status = ("%d items salvos em %s."):format(saved, ITEM_DIR) end
end

function AIHelp:saveGui()
    syncRows(self.guiRows, self.guiFields, "gui")
    local saved, lastWhere = 0, nil
    for _, row in ipairs(self.guiRows) do
        if row.bytes then
            local num = math.max(1, tonumber(row.num) or 1)
            local ok, where = saveAssetBytes(GUI_DIR, num, row.bytes)
            if ok then
                Gfx.invalidate(GUI_DIR .. "/" .. num)
                Gfx.invalidate(GUI_DIR .. "/" .. num .. ".png")
                row.status = "salvo"
                saved = saved + 1
                lastWhere = where
            else
                row.status = "erro ao salvar"
                self.status = where
                return
            end
        end
    end
    if saved == 0 then self.status = "Gere pelo menos 1 imagem de GUI antes de salvar."
    elseif saved == 1 then self.status = ("1 imagem de GUI salva em %s."):format(lastWhere or GUI_DIR)
    else self.status = ("%d imagens de GUI salvas em %s."):format(saved, GUI_DIR) end
end

function AIHelp:update()
    while true do
        local msg = self.res:pop()
        if not msg then break end
        self:receive(msg)
    end
end

function AIHelp:mousepressed(x, y, btn) self.ui:mousepressed(x, y, btn) end
function AIHelp:mousereleased() end
function AIHelp:mousemoved() end
function AIHelp:wheelmoved() end
function AIHelp:textinput(t) self.ui:textinput(t) end

function AIHelp:keypressed(key)
    if key == "return" or key == "kpenter" then
        if self.ui.focus then
            if self.tab == "animations" then self:generateAnimations()
            elseif self.tab == "sprites" then self:generateSprites()
            elseif self.tab == "tilesets" then self:generateTilesets()
            elseif self.tab == "items" then self:generateItems()
            elseif self.tab == "gui" then self:generateGui()
            else self:generateIcons() end
            return true
        end
    end
    return self.ui:keypressed(key)
end

function AIHelp:resize()
    self:syncFields()
    self:buildUI()
end

function AIHelp:drawExistingAsset(dir, row, x, y, w, h, cols, rows)
    local num = tonumber(row and row.num)
    if not num or num <= 0 then return end
    local rec = Gfx.load(dir .. "/" .. num)
    if not rec then return end
    love.graphics.setColor(0.02, 0.02, 0.03, 0.92)
    love.graphics.rectangle("fill", x, y, w, h, 3, 3)
    love.graphics.setColor(0.9, 0.72, 0.25, 0.95)
    love.graphics.rectangle("line", x, y, w, h, 3, 3)

    local fw, fh = rec.w, rec.h
    local q = nil
    if cols and rows then
        fw = math.max(1, math.floor(rec.w / math.max(1, cols)))
        fh = math.max(1, math.floor(rec.h / math.max(1, rows)))
        q = love.graphics.newQuad(0, 0, fw, fh, rec.w, rec.h)
    end
    local s = math.min((w - 6) / fw, (h - 6) / fh)
    Gfx.useKey(rec)
    love.graphics.setColor(1, 1, 1)
    if q then
        love.graphics.draw(rec.image, q, x + (w - fw * s) / 2, y + (h - fh * s) / 2, 0, s, s)
    else
        love.graphics.draw(rec.image, x + (w - rec.w * s) / 2, y + (h - rec.h * s) / 2, 0, s, s)
    end
    Gfx.clear()
end

function AIHelp:drawImagePreview(row, x, y, size, dir)
    love.graphics.setColor(0.04, 0.04, 0.06)
    love.graphics.rectangle("fill", x, y, size, size, 4, 4)
    love.graphics.setColor(0.3, 0.42, 0.7)
    love.graphics.rectangle("line", x, y, size, size, 4, 4)
    if row.preview then
        local iw, ih = row.preview:getDimensions()
        local s = math.min((size - 10) / iw, (size - 10) / ih)
        love.graphics.setColor(1, 1, 1)
        love.graphics.draw(row.preview, x + (size - iw * s) / 2, y + (size - ih * s) / 2, 0, s, s)
    else
        love.graphics.setColor(0.55, 0.58, 0.72)
        love.graphics.printf("Preview", x, y + size / 2 - 8, size, "center")
    end
    self:drawExistingAsset(dir or ICON_DIR, row, x + 4, y + 4, 26, 26)
end

function AIHelp:drawAnimationPreview(row, x, y, w, h)
    love.graphics.setColor(0.04, 0.04, 0.06)
    love.graphics.rectangle("fill", x, y, w, h, 4, 4)
    love.graphics.setColor(0.3, 0.42, 0.7)
    love.graphics.rectangle("line", x, y, w, h, 4, 4)
    if not row.preview then
        love.graphics.setColor(0.55, 0.58, 0.72)
        love.graphics.printf("Preview", x, y + h / 2 - 8, w, "center")
        self:drawExistingAsset(ANIM_DIR, row, x + 4, y + 4, 26, 26, tonumber(row.frames) or 6, 1)
        return
    end

    local iw, ih = row.preview:getDimensions()
    local frames = math.max(1, tonumber(row.frames) or 6)
    local fw = math.max(1, math.floor(iw / frames))
    local frame = math.floor(love.timer.getTime() * 8) % frames
    local q = love.graphics.newQuad(frame * fw, 0, fw, ih, iw, ih)
    local s = math.min((w - 12) / fw, (h - 12) / ih)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(row.preview, q, x + (w - fw * s) / 2, y + (h - ih * s) / 2, 0, s, s)
    self:drawExistingAsset(ANIM_DIR, row, x + 4, y + 4, 26, 26, frames, 1)
end

function AIHelp:drawSpritePreview(row, x, y, w, h)
    love.graphics.setColor(0.04, 0.04, 0.06)
    love.graphics.rectangle("fill", x, y, w, h, 4, 4)
    love.graphics.setColor(0.3, 0.42, 0.7)
    love.graphics.rectangle("line", x, y, w, h, 4, 4)
    if not row.preview then
        love.graphics.setColor(0.55, 0.58, 0.72)
        love.graphics.printf("Preview", x, y + h / 2 - 8, w, "center")
        self:drawExistingAsset(SPRITE_DIR, row, x + 4, y + 4, 26, 26, tonumber(row.cols) or 4, tonumber(row.rows) or 4)
        return
    end

    local iw, ih = row.preview:getDimensions()
    local cols = math.max(1, tonumber(row.cols) or 4)
    local sheetRows = math.max(1, tonumber(row.rows) or 4)
    local fw = math.max(1, math.floor(iw / cols))
    local fh = math.max(1, math.floor(ih / sheetRows))
    local col = math.floor(love.timer.getTime() * 8) % cols
    local rowIdx = 0
    local q = love.graphics.newQuad(col * fw, rowIdx * fh, fw, fh, iw, ih)
    local zoom = math.max(25, math.min(500, tonumber(row.zoom) or 100)) / 100
    local s = math.min((w - 12) / fw, (h - 12) / fh) * zoom
    love.graphics.setColor(1, 1, 1)
    love.graphics.setScissor(x, y, w, h)
    love.graphics.draw(row.preview, q, x + (w - fw * s) / 2, y + (h - fh * s) / 2, 0, s, s)
    love.graphics.setScissor()
    self:drawExistingAsset(SPRITE_DIR, row, x + 4, y + 4, 26, 26, cols, sheetRows)
end

function AIHelp:drawTilesetPreview(row, x, y, w, h)
    love.graphics.setColor(0.04, 0.04, 0.06)
    love.graphics.rectangle("fill", x, y, w, h, 4, 4)
    love.graphics.setColor(0.3, 0.42, 0.7)
    love.graphics.rectangle("line", x, y, w, h, 4, 4)
    if not row.preview then
        love.graphics.setColor(0.55, 0.58, 0.72)
        love.graphics.printf("Preview", x, y + h / 2 - 8, w, "center")
        self:drawExistingAsset(TILESET_DIR, row, x + 4, y + 4, 34, 34)
        return
    end

    local iw, ih = row.preview:getDimensions()
    local s = math.min((w - 10) / iw, (h - 10) / ih)
    local dx, dy = x + (w - iw * s) / 2, y + (h - ih * s) / 2
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(row.preview, dx, dy, 0, s, s)

    local tile = math.max(1, tonumber(row.tile) or 32)
    local step = tile * s
    if step >= 4 then
        love.graphics.setColor(1, 1, 1, 0.18)
        local cols = math.floor(iw / tile)
        local rows = math.floor(ih / tile)
        for c = 0, cols do
            local gx = dx + c * step
            love.graphics.line(gx, dy, gx, dy + rows * step)
        end
        for r = 0, rows do
            local gy = dy + r * step
            love.graphics.line(dx, gy, dx + cols * step, gy)
        end
    end
    self:drawExistingAsset(TILESET_DIR, row, x + 4, y + 4, 34, 34)
end

function AIHelp:drawGuiPreview(row, x, y, w, h)
    love.graphics.setColor(0.04, 0.04, 0.06)
    love.graphics.rectangle("fill", x, y, w, h, 4, 4)
    love.graphics.setColor(0.3, 0.42, 0.7)
    love.graphics.rectangle("line", x, y, w, h, 4, 4)
    if not row.preview then
        love.graphics.setColor(0.55, 0.58, 0.72)
        love.graphics.printf("Preview", x, y + h / 2 - 8, w, "center")
        self:drawExistingAsset(GUI_DIR, row, x + 4, y + 4, 34, 34)
        return
    end
    local iw, ih = row.preview:getDimensions()
    local s = math.min((w - 10) / iw, (h - 10) / ih)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(row.preview, x + (w - iw * s) / 2, y + (h - ih * s) / 2, 0, s, s)
    self:drawExistingAsset(GUI_DIR, row, x + 4, y + 4, 34, 34)
end

function AIHelp:drawPreviewPanel()
    local box = self.previewBox
    Skin.setColor(Skin.col.field)
    love.graphics.rectangle("fill", box.x, box.y, box.w, box.h, 4, 4)
    Skin.setColor(Skin.col.border)
    love.graphics.rectangle("line", box.x, box.y, box.w, box.h, 4, 4)
    local title = self.tab == "animations" and "Previews animados"
        or (self.tab == "sprites" and "Previews de sprites"
        or (self.tab == "tilesets" and "Previews de tilesets"
        or (self.tab == "items" and "Previews de items"
        or (self.tab == "gui" and "Previews de GUI" or "Previews gerados"))))
    Skin.label(title, box.x + 10, box.y + 8)

    if self.tab == "animations" then
        for i, row in ipairs(self.animRows) do
            local py = box.y + 32 + (i - 1) * 64
            self:drawAnimationPreview(row, box.x + 10, py, 96, 54)
            love.graphics.setColor(0.78, 0.82, 0.95)
            love.graphics.print(("#%s %sf %s"):format(row.num or tostring(i), row.frames or "?", row.status or ""), box.x + 116, py + 18)
        end
    elseif self.tab == "sprites" then
        for i, row in ipairs(self.spriteRows) do
            local py = box.y + 32 + (i - 1) * 64
            self:drawSpritePreview(row, box.x + 10, py, 96, 54)
            love.graphics.setColor(0.78, 0.82, 0.95)
            love.graphics.print(("#%s %s %sx%s z%s%% %s"):format(row.num or tostring(i), row.kind or "", row.cols or "?", row.rows or "?", row.zoom or "100", row.status or ""), box.x + 116, py + 18)
        end
    elseif self.tab == "tilesets" then
        for i, row in ipairs(self.tilesetRows) do
            local py = box.y + 32 + (i - 1) * 88
            self:drawTilesetPreview(row, box.x + 10, py, 120, 74)
            love.graphics.setColor(0.78, 0.82, 0.95)
            love.graphics.print(("#%s %sx%s t%s %s"):format(row.num or tostring(i), row.cols or "?", row.rows or "?", row.tile or "32", row.status or ""), box.x + 140, py + 28)
        end
    elseif self.tab == "items" then
        local tile = 92
        for i, row in ipairs(self.itemRows) do
            local col = (i - 1) % 3
            local line = math.floor((i - 1) / 3)
            local px = box.x + 10 + col * (tile + 8)
            local py = box.y + 32 + line * (tile + 34)
            self:drawImagePreview(row, px, py, tile, ITEM_DIR)
            love.graphics.setColor(0.78, 0.82, 0.95)
            love.graphics.print(("#%s %s"):format(row.num or tostring(i), row.status or ""), px, py + tile + 6)
        end
    elseif self.tab == "gui" then
        for i, row in ipairs(self.guiRows) do
            local py = box.y + 32 + (i - 1) * 88
            self:drawGuiPreview(row, box.x + 10, py, 120, 74)
            love.graphics.setColor(0.78, 0.82, 0.95)
            love.graphics.print(("#%s %s"):format(row.num or tostring(i), row.status or ""), box.x + 140, py + 28)
        end
    else
        local tile = 92
        for i, row in ipairs(self.rows) do
            local col = (i - 1) % 3
            local line = math.floor((i - 1) / 3)
            local px = box.x + 10 + col * (tile + 8)
            local py = box.y + 32 + line * (tile + 34)
            self:drawImagePreview(row, px, py, tile)
            love.graphics.setColor(0.78, 0.82, 0.95)
            love.graphics.print(("#%s %s"):format(row.num or tostring(i), row.status or ""), px, py + tile + 6)
        end
    end
end

function AIHelp:draw()
    love.graphics.clear(0.07, 0.07, 0.1)
    Skin.panel(self.x, self.y, self.w, self.h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("AI Helper", self.x + 24, self.y + 24)
    love.graphics.setColor(0.7, 0.74, 0.9)
    love.graphics.print(self.status or "", self.x + 24, self.y + self.h - 38)

    self:drawPreviewPanel()
    self.ui:draw()
    love.graphics.setColor(1, 1, 1)
end

return AIHelp
