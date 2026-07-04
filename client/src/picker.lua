-- Seletor reutilizável: um popup com lista pesquisável de {num, name} para
-- escolher um item/npc/etc. pelo NOME em vez de decorar IDs. Singleton (só um
-- aberto por vez). O chamador faz Picker.openItems(cb) e recebe o num escolhido.

local ItemDB = require("src.itemdb")
local NpcDB = require("src.npcdb")
local SpellDB = require("src.spelldb")
local ShopDB = require("src.shopdb")
local ResourceDB = require("src.resourcedb")
local Utf8 = require("src.utf8safe")

local Picker = {
    active = false, title = "", entries = {}, filtered = {},
    onPick = nil, scroll = 0, query = "",
}

local ROWH, VISIBLE = 22, 14

function Picker.refilter()
    local q = Picker.query:lower()
    Picker.filtered = {}
    for _, e in ipairs(Picker.entries) do
        if q == "" or tostring(e.num) == q or e.name:lower():find(q, 1, true) then
            Picker.filtered[#Picker.filtered + 1] = e
        end
    end
    Picker.scroll = 0
end

-- entries = { {num=, name=}, ... }
function Picker.open(title, entries, onPick)
    Picker.active = true
    Picker.title = title or "Escolher"
    Picker.entries = entries or {}
    Picker.onPick = onPick
    Picker.query = ""
    Picker.refilter()
end

-- monta a lista a partir de um catálogo {num -> def} usando def.name
function Picker.openCatalog(title, defs, onPick)
    local entries = { { num = 0, name = "(nenhum)" } }
    for num, d in pairs(defs or {}) do
        if d and d.name and d.name ~= "" then
            entries[#entries + 1] = { num = num, name = d.name }
        end
    end
    table.sort(entries, function(a, b) return a.num < b.num end)
    Picker.open(title, entries, onPick)
end

function Picker.openItems(onPick)
    Picker.openCatalog("Escolher item", ItemDB.defs, onPick)
end

function Picker.openNpcs(onPick)
    Picker.openCatalog("Escolher NPC", NpcDB.defs, onPick)
end

function Picker.openSpells(onPick)
    Picker.openCatalog("Escolher técnica inata", SpellDB.defs, onPick)
end

function Picker.openShops(onPick)
    Picker.openCatalog("Escolher loja", ShopDB.defs, onPick)
end

function Picker.openResources(onPick)
    Picker.openCatalog("Escolher recurso", ResourceDB.defs, onPick)
end

-- seletor de SOM: lista os arquivos de assets/sound. onPick recebe o NOME do
-- arquivo (com extensão), que é o que os editores guardam no campo "Som".
function Picker.openSounds(onPick)
    local entries = { { num = "", name = "(nenhum)", value = "" } }
    local exts = { wav = true, ogg = true, mp3 = true }
    for _, f in ipairs(love.filesystem.getDirectoryItems("assets/sound")) do
        local ext = f:match("%.([%w]+)$")
        if ext and exts[ext:lower()] then
            entries[#entries + 1] = { num = "♪", name = f, value = f }
        end
    end
    table.sort(entries, function(a, b) return a.name:lower() < b.name:lower() end)
    Picker.open("Escolher som", entries, onPick)
end

function Picker.close() Picker.active = false; Picker.onPick = nil end

local function geom()
    local sw, sh = love.graphics.getDimensions()
    local w = 360
    local h = 70 + VISIBLE * ROWH + 10
    return math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h
end

function Picker.draw()
    if not Picker.active then return end
    local x, y, w, h = geom()
    love.graphics.setColor(0, 0, 0, 0.6); love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
    love.graphics.setColor(0.12, 0.12, 0.17, 0.99); love.graphics.rectangle("fill", x, y, w, h, 6, 6)
    love.graphics.setColor(0.4, 0.6, 0.9); love.graphics.rectangle("line", x, y, w, h, 6, 6)
    love.graphics.setColor(1, 1, 1); love.graphics.print(Picker.title .. "   (ESC fecha)", x + 12, y + 10)
    -- caixa de busca
    love.graphics.setColor(0.08, 0.08, 0.1); love.graphics.rectangle("fill", x + 12, y + 32, w - 24, 24)
    love.graphics.setColor(1, 0.9, 0.4); love.graphics.rectangle("line", x + 12, y + 32, w - 24, 24)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Buscar: " .. Picker.query .. "_", x + 18, y + 37)
    -- lista
    local ly = y + 64
    if #Picker.filtered == 0 then
        love.graphics.setColor(0.8, 0.75, 0.55)
        love.graphics.print("Nenhum cadastro encontrado. Aguarde o catálogo carregar ou limpe a busca.", x + 16, ly + 8)
    else
        for i = 1, VISIBLE do
            local e = Picker.filtered[i + Picker.scroll]
            if not e then break end
            local ry = ly + (i - 1) * ROWH
            local mx, my = love.mouse.getPosition()
            if mx >= x + 12 and mx < x + w - 12 and my >= ry and my < ry + ROWH then
                love.graphics.setColor(0.25, 0.3, 0.45); love.graphics.rectangle("fill", x + 12, ry, w - 24, ROWH)
            end
            love.graphics.setColor(0.7, 0.7, 0.8); love.graphics.print(e.num, x + 16, ry + 4)
            love.graphics.setColor(1, 1, 1); love.graphics.print(e.name, x + 56, ry + 4)
        end
    end
    if #Picker.filtered > VISIBLE then
        love.graphics.setColor(0.6, 0.6, 0.7)
        love.graphics.print(("%d-%d / %d  (scroll)"):format(Picker.scroll + 1,
            math.min(Picker.scroll + VISIBLE, #Picker.filtered), #Picker.filtered), x + 12, y + h - 18)
    end
    love.graphics.setColor(1, 1, 1)
end

function Picker.mousepressed(mx, my, btn)
    if not Picker.active then return false end
    if btn ~= 1 then return true end
    local x, y, w, h = geom()
    local ly = y + 64
    for i = 1, VISIBLE do
        local e = Picker.filtered[i + Picker.scroll]
        if e then
            local ry = ly + (i - 1) * ROWH
            if mx >= x + 12 and mx < x + w - 12 and my >= ry and my < ry + ROWH then
                local cb = Picker.onPick
                Picker.close()
                if cb then cb(e.value ~= nil and e.value or e.num) end
                return true
            end
        end
    end
    -- clique fora do painel fecha
    if mx < x or mx > x + w or my < y or my > y + h then Picker.close() end
    return true
end

function Picker.wheelmoved(dy)
    if not Picker.active then return false end
    Picker.scroll = math.max(0, math.min(Picker.scroll - dy, math.max(0, #Picker.filtered - VISIBLE)))
    return true
end

function Picker.textinput(t)
    if not Picker.active then return false end
    Picker.query = Utf8.append(Picker.query, t)
    Picker.refilter()
    return true
end

function Picker.keypressed(key)
    if not Picker.active then return false end
    if key == "escape" then Picker.close()
    elseif key == "backspace" then Picker.query = Utf8.backspace(Picker.query); Picker.refilter()
    elseif key == "return" or key == "kpenter" then
        local e = Picker.filtered[1 + Picker.scroll]
        local cb = Picker.onPick
        Picker.close()
        if e and cb then cb(e.value ~= nil and e.value or e.num) end
    end
    return true
end

return Picker
