-- Janela de Opções (picOptions do NIP): volume de música/efeitos, mudo e tela
-- cheia. Singleton (como o Picker). Persistida em options.cfg no save dir do
-- LÖVE; F10 abre/fecha. Aplicada no boot via Options.load().

local Audio = require("src.audio")
local Skin = require("src.skin")
local W = require("src.widgets")

local Options = { visible = false, fullscreen = false, minimap = true }

local function save()
    local t = ("music=%d\nsfx=%d\nmuted=%d\nfullscreen=%d\nminimap=%d\n"):format(
        math.floor((Audio.musicVol or 0.5) * 100 + 0.5),
        math.floor((Audio.sfxVol or 0.8) * 100 + 0.5),
        Audio.muted and 1 or 0, Options.fullscreen and 1 or 0, Options.minimap and 1 or 0)
    love.filesystem.write("options.cfg", t)
end

-- carrega e APLICA as opções (chamar 1x no boot)
function Options.load()
    local txt = love.filesystem.read("options.cfg")
    if txt then
        for line in txt:gmatch("[^\r\n]+") do
            local k, v = line:match("^(%w+)=(%-?%d+)")
            v = tonumber(v)
            if k == "music" and v then Audio.musicVol = math.max(0, math.min(100, v)) / 100 end
            if k == "sfx" and v then Audio.sfxVol = math.max(0, math.min(100, v)) / 100 end
            if k == "muted" then Audio.muted = (v == 1) end
            if k == "fullscreen" then Options.fullscreen = (v == 1) end
            if k == "minimap" then Options.minimap = (v == 1) end
        end
    end
    if Options.fullscreen then love.window.setFullscreen(true, "desktop") end
end

function Options.toggle()
    Options.visible = not Options.visible
end

local function geom()
    local sw, sh = love.graphics.getDimensions()
    local w, h = 340, 288
    return math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h
end

-- linhas: label, valor atual, e as áreas clicáveis [-] [+] (calculadas no draw)
local rows = {}

local function applyMusic()
    if Audio.curSource then Audio.curSource:setVolume(Audio.muted and 0 or Audio.musicVol) end
end

function Options.draw()
    if not Options.visible then return end
    local x, y, w, h = geom()
    local sw, sh = love.graphics.getDimensions()
    love.graphics.setColor(0, 0, 0, 0.5)
    love.graphics.rectangle("fill", 0, 0, sw, sh)
    Skin.panel(x, y, w, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Opções  (F10 fecha)", x + 14, y + 8)

    rows = {}
    local function row(i, label, value, kind)
        local ry = y + 40 + (i - 1) * 44
        love.graphics.setColor(0.85, 0.87, 0.95)
        love.graphics.print(label, x + 16, ry + 4)
        love.graphics.setColor(1, 1, 0.85)
        love.graphics.print(value, x + 150, ry + 4)
        local bx1, bx2 = x + w - 100, x + w - 56
        for bi, bx in ipairs({ bx1, bx2 }) do
            love.graphics.setColor(0.2, 0.2, 0.3)
            love.graphics.rectangle("fill", bx, ry, 38, 24, 4, 4)
            love.graphics.setColor(0.5, 0.55, 0.75)
            love.graphics.rectangle("line", bx, ry, 38, 24, 4, 4)
            love.graphics.setColor(1, 1, 1)
            love.graphics.print(kind == "toggle" and (bi == 1 and "" or "↺") or (bi == 1 and "-" or "+"),
                bx + 15, ry + 4)
        end
        rows[#rows + 1] = { y = ry, minus = bx1, plus = bx2, kind = kind, id = i }
    end
    row(1, "Música", math.floor((Audio.musicVol or 0) * 100 + 0.5) .. "%")
    row(2, "Efeitos", math.floor((Audio.sfxVol or 0) * 100 + 0.5) .. "%")
    row(3, "Mudo (M)", Audio.muted and "SIM" or "não", "toggle")
    row(4, "Tela cheia (F11)", Options.fullscreen and "SIM" or "não", "toggle")
    row(5, "Minimapa", Options.minimap and "SIM" or "não", "toggle")
    love.graphics.setColor(0.6, 0.62, 0.75)
    love.graphics.print("As opções são salvas automaticamente.", x + 16, y + h - 24)
    love.graphics.setColor(1, 1, 1)
end

function Options.mousepressed(mx, my, btn)
    if not Options.visible then return false end
    if btn ~= 1 then return true end
    local x, y, w, h = geom()
    for _, r in ipairs(rows) do
        for side, bx in pairs({ minus = r.minus, plus = r.plus }) do
            if mx >= bx and mx < bx + 38 and my >= r.y and my < r.y + 24 then
                local d = (side == "plus") and 0.1 or -0.1
                if r.id == 1 then
                    Audio.musicVol = math.max(0, math.min(1, (Audio.musicVol or 0.5) + d))
                    applyMusic()
                elseif r.id == 2 then
                    Audio.sfxVol = math.max(0, math.min(1, (Audio.sfxVol or 0.8) + d))
                elseif r.id == 3 then
                    Audio.setMuted(not Audio.muted)
                elseif r.id == 4 then
                    Options.fullscreen = not Options.fullscreen
                    love.window.setFullscreen(Options.fullscreen, "desktop")
                elseif r.id == 5 then
                    Options.minimap = not Options.minimap
                end
                save()
                return true
            end
        end
    end
    -- clique fora fecha
    if mx < x or mx > x + w or my < y or my > y + h then Options.visible = false end
    return true
end

-- sincroniza o estado (ex.: F11/M mudam fora da janela) e persiste
function Options.syncFullscreen(fs)
    Options.fullscreen = fs
    save()
end

function Options.persist()
    save()
end

return Options
