-- Editor de CLIMA (INSERT → Clima): cria variações de clima customizadas com
-- PREVIEW AO VIVO. As defs vão pro servidor (C_SAVE_WEATHER) e aparecem no
-- seletor de Clima das Propriedades do Mapa (weather do mapa = 100 + num).

local W = require("src.widgets")
local Weather = require("src.weather")

local MAX = 50 -- = MaxWeatherDefs no servidor
local LW = 230
local ROW = 22
local SHAPES = { [0] = "Linha (chuva)", [1] = "Círculo (neve)", [2] = "Elipse girando (pétala)" }

local WeatherEditor = {}
WeatherEditor.__index = WeatherEditor

-- (de)serialização — MESMA ordem do servidor (writeWeatherDef/readWeatherDef)
function WeatherEditor.readDef(b)
    local d = {}
    d.num = b:readInt32(); d.name = b:readString(); d.shape = b:readByte()
    d.count = b:readInt32()
    d.speedMin = b:readInt32(); d.speedMax = b:readInt32()
    d.windMin = b:readInt32(); d.windMax = b:readInt32()
    d.sway = b:readInt32()
    d.sizeMin = b:readInt32(); d.sizeMax = b:readInt32(); d.spin = b:readInt32()
    d.r = b:readByte(); d.g = b:readByte(); d.b = b:readByte()
    d.alphaMin = b:readInt32(); d.alphaMax = b:readInt32()
    d.tintR = b:readByte(); d.tintG = b:readByte(); d.tintB = b:readByte()
    d.tintA = b:readInt32()
    d.fog = b:readByte(); d.lightning = b:readByte()
    d.clouds = b:readByte(); d.birds = b:readByte()
    d.cloudR = b:readByte(); d.cloudG = b:readByte(); d.cloudB = b:readByte()
    return d
end

function WeatherEditor.writeDef(b, d)
    b:writeInt32(d.num); b:writeString(d.name or ""); b:writeByte(d.shape or 0)
    b:writeInt32(d.count or 0)
    b:writeInt32(d.speedMin or 0); b:writeInt32(d.speedMax or 0)
    b:writeInt32(d.windMin or 0); b:writeInt32(d.windMax or 0)
    b:writeInt32(d.sway or 0)
    b:writeInt32(d.sizeMin or 0); b:writeInt32(d.sizeMax or 0); b:writeInt32(d.spin or 0)
    b:writeByte(d.r or 255); b:writeByte(d.g or 255); b:writeByte(d.b or 255)
    b:writeInt32(d.alphaMin or 0); b:writeInt32(d.alphaMax or 0)
    b:writeByte(d.tintR or 0); b:writeByte(d.tintG or 0); b:writeByte(d.tintB or 0)
    b:writeInt32(d.tintA or 0)
    b:writeByte(d.fog or 0); b:writeByte(d.lightning or 0)
    b:writeByte(d.clouds or 0); b:writeByte(d.birds or 0)
    b:writeByte(d.cloudR or 0); b:writeByte(d.cloudG or 0); b:writeByte(d.cloudB or 0)
end

function WeatherEditor.new(api)
    local self = setmetatable({}, WeatherEditor)
    self.api = api -- { saveWeather = fn(def) }
    self.defs = {}
    self.selected = 1
    self.scroll = 0
    self.loaded = false
    self.dirty = false
    self.cur = {}
    self.status = "Carregando catálogo..."
    return self
end

function WeatherEditor:setDefs(map)
    self.defs = map or {}
    self.loaded = true
    self:select(self.selected)
    self.status = "Catálogo carregado."
end

function WeatherEditor:select(num)
    self.selected = math.max(1, math.min(MAX, num))
    self:buildUI()
end

-- monta a def a partir dos campos ATUAIS (usada pelo preview ao vivo e no salvar)
function WeatherEditor:gather()
    return {
        num = self.selected, name = self.fName.value,
        shape = self.cur.shape,
        count = W.num(self.fCount, 0),
        speedMin = W.num(self.fSpeedMin, 0), speedMax = W.num(self.fSpeedMax, 0),
        windMin = W.num(self.fWindMin, 0), windMax = W.num(self.fWindMax, 0),
        sway = W.num(self.fSway, 0),
        sizeMin = W.num(self.fSizeMin, 0), sizeMax = W.num(self.fSizeMax, 0),
        spin = W.num(self.fSpin, 0),
        r = W.num(self.fR, 255), g = W.num(self.fG, 255), b = W.num(self.fB, 255),
        alphaMin = W.num(self.fAlphaMin, 0), alphaMax = W.num(self.fAlphaMax, 0),
        tintR = W.num(self.fTintR, 0), tintG = W.num(self.fTintG, 0), tintB = W.num(self.fTintB, 0),
        tintA = W.num(self.fTintA, 0),
        fog = self.cur.fog, lightning = self.cur.lightning, clouds = self.cur.clouds, birds = self.cur.birds,
        cloudR = W.num(self.fCloudR, 235), cloudG = W.num(self.fCloudG, 245), cloudB = W.num(self.fCloudB, 255),
    }
end

function WeatherEditor:buildUI()
    local d = self.defs[self.selected] or { num = self.selected }
    self.cur = { shape = d.shape or 0, fog = d.fog or 0, lightning = d.lightning or 0,
        clouds = d.clouds or 0, birds = d.birds or 0 }
    self.dirty = false
    self.sim = nil -- preview re-instancia com os valores novos
    self.simKey = nil
    local ui = W.newManager(); self.ui = ui
    local x1 = LW + 30

    ui:button(x1 + 250, 8, 34, 24, "<<", function() self:select(self.selected - 1) end, "Clima anterior")
    ui:button(x1 + 288, 8, 34, 24, ">>", function() self:select(self.selected + 1) end, "Próximo clima")
    ui:button(x1 + 340, 8, 110, 30, "SALVAR", function() self:save() end,
        "Salva o clima no servidor: ele aparece na hora no seletor de Clima das Propriedades do Mapa")

    local function num(px, py, label, v, tip, ww)
        return ui:field(px, py, ww or 96, 24, label, v or 0, true, false, tip)
    end
    self.fName = ui:field(x1, 70, 300, 26, "Nome", d.name or "", false, false,
        "Nome que aparece no seletor de Clima do mapa. VAZIO = clima desativado (some da lista)")
    ui:button(x1, 130, 26, 24, "<", function()
        self.cur.shape = (self.cur.shape - 1) % 3; self.dirty = true
    end, "Forma anterior")
    ui:button(x1 + 276, 130, 26, 24, ">", function()
        self.cur.shape = (self.cur.shape + 1) % 3; self.dirty = true
    end, "Forma da partícula: Linha cai como chuva; Círculo flutua como neve; Elipse gira como pétala/folha")

    local y = 200
    self.fCount = num(x1, y, "Partículas", d.count or 80,
        "Quantas partículas ao mesmo tempo (chuva usa ~190, neve ~120; teto 500)")
    self.fSpeedMin = num(x1 + 106, y, "Queda mín", d.speedMin or 30, "Velocidade de queda mínima (px/s)")
    self.fSpeedMax = num(x1 + 212, y, "Queda máx", d.speedMax or 70, "Velocidade de queda máxima (px/s)")
    y = y + 52
    self.fWindMin = num(x1, y, "Vento mín", d.windMin or -20,
        "Deriva horizontal mínima (px/s; negativo = esquerda)")
    self.fWindMax = num(x1 + 106, y, "Vento máx", d.windMax or 20, "Deriva horizontal máxima (px/s)")
    self.fSway = num(x1 + 212, y, "Balanço", d.sway or 18,
        "Amplitude do zigue-zague senoidal (px). 0 = cai reto; pétalas usam ~34")
    y = y + 52
    self.fSizeMin = num(x1, y, "Tam. mín", d.sizeMin or 2,
        "Tamanho mínimo (px): raio do círculo/elipse ou comprimento da linha")
    self.fSizeMax = num(x1 + 106, y, "Tam. máx", d.sizeMax or 4, "Tamanho máximo (px)")
    self.fSpin = num(x1 + 212, y, "Giro", d.spin or 20,
        "Rotação da elipse (x0.1 rad/s; só p/ forma Elipse). 20 = giro suave")
    y = y + 52
    self.fR = num(x1, y, "Cor R", d.r or 255, "Cor da partícula: vermelho 0-255", 64)
    self.fG = num(x1 + 74, y, "Cor G", d.g or 255, "Cor da partícula: verde 0-255", 64)
    self.fB = num(x1 + 148, y, "Cor B", d.b or 255, "Cor da partícula: azul 0-255", 64)
    self.fAlphaMin = num(x1 + 222, y, "Alfa mín", d.alphaMin or 40, "Transparência mínima (0-100)", 64)
    self.fAlphaMax = num(x1 + 296, y, "Alfa máx", d.alphaMax or 80, "Transparência máxima (0-100)", 64)
    y = y + 52
    self.fTintR = num(x1, y, "Tinta R", d.tintR or 0,
        "TINTA DE TELA (ambiência por cima do mapa): vermelho 0-255", 64)
    self.fTintG = num(x1 + 74, y, "Tinta G", d.tintG or 0, "Tinta de tela: verde 0-255", 64)
    self.fTintB = num(x1 + 148, y, "Tinta B", d.tintB or 0, "Tinta de tela: azul 0-255", 64)
    self.fTintA = num(x1 + 222, y, "Tinta alfa", d.tintA or 0,
        "Força da tinta de tela (0-100). Tempestade usa ~28; 0 = sem tinta", 64)
    y = y + 56
    local function tog(px, label, key, tip)
        return ui:button(px, y, 150, 26, label .. ": " .. (self.cur[key] ~= 0 and "SIM" or "não"), function(bt)
            self.cur[key] = self.cur[key] ~= 0 and 0 or 1
            bt.label = label .. ": " .. (self.cur[key] ~= 0 and "SIM" or "não")
            self.dirty = true
        end, tip)
    end
    tog(x1, "Névoa", "fog", "Adiciona a camada de névoa rolando (como Neblina/Tempestade)")
    tog(x1 + 160, "Relâmpago", "lightning", "Flashes de relâmpago aleatórios (como Tempestade)")
    tog(x1 + 320, "Nuvens", "clouds", "Adiciona nuvens passando por cima do mapa")
    tog(x1 + 480, "Pássaros", "birds", "Adiciona bandos de pássaros cruzando o céu")
    -- cor das nuvens (0,0,0 salvo antigo = padrão branco azulado)
    local cr, cg, cb = d.cloudR or 0, d.cloudG or 0, d.cloudB or 0
    if cr == 0 and cg == 0 and cb == 0 then cr, cg, cb = 235, 245, 255 end
    y = y + 56
    self.fCloudR = num(x1, y, "Nuvem R", cr, "Cor das nuvens: vermelho 0-255 (só quando Nuvens = SIM)", 64)
    self.fCloudG = num(x1 + 74, y, "Nuvem G", cg, "Cor das nuvens: verde 0-255", 64)
    self.fCloudB = num(x1 + 148, y, "Nuvem B", cb, "Cor das nuvens: azul 0-255", 64)
end

function WeatherEditor:save()
    local d = self:gather()
    self.defs[self.selected] = d
    self.api.saveWeather(d)
    self.dirty = false
    self.status = ("Clima %d (%s) salvo!"):format(d.num, d.name)
end

function WeatherEditor:inList(mx) return mx < LW end

function WeatherEditor:mousepressed(mx, my, btn)
    if self:inList(mx) then
        if btn == 1 and my >= 40 then
            local idx = math.floor((my - 40 + self.scroll) / ROW) + 1
            if idx >= 1 and idx <= MAX then self:select(idx) end
        end
        return
    end
    if self.ui then self.ui:mousepressed(mx, my, btn) end
end

function WeatherEditor:mousereleased() end
function WeatherEditor:mousemoved() end

function WeatherEditor:wheelmoved(_, dy)
    if self:inList(love.mouse.getX()) then
        local _, h = love.graphics.getDimensions()
        local maxScroll = math.max(0, MAX * ROW - (h - 40))
        self.scroll = math.max(0, math.min(self.scroll - dy * ROW * 3, maxScroll))
    end
end

function WeatherEditor:textinput(t)
    if self.ui then self.ui:textinput(t); self.dirty = true end
end

function WeatherEditor:keypressed(key)
    if self.ui and self.ui.focus then
        self.ui:keypressed(key)
        if key == "backspace" then self.dirty = true end
    end
end

local function label(txt, x, y, r, g, b)
    love.graphics.setColor(r or 0.7, g or 0.7, b or 0.8)
    love.graphics.print(txt, x, y)
    love.graphics.setColor(1, 1, 1)
end

function WeatherEditor:draw()
    local w, h = love.graphics.getDimensions()
    love.graphics.clear(0.08, 0.07, 0.11)
    -- lista
    love.graphics.setColor(0.11, 0.1, 0.15)
    love.graphics.rectangle("fill", 0, 0, LW, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Climas customizados", 10, 12)
    love.graphics.setScissor(0, 40, LW, h - 40)
    for i = 1, MAX do
        local ry = 40 + (i - 1) * ROW - self.scroll
        if ry > -ROW and ry < h then
            if i == self.selected then
                love.graphics.setColor(0.35, 0.25, 0.7)
                love.graphics.rectangle("fill", 0, ry, LW, ROW)
            end
            local d = self.defs[i]
            local nm = (d and d.name ~= "" and d.name) or "-"
            love.graphics.setColor(d and d.name ~= "" and 1 or 0.5, 1, 1)
            love.graphics.print(i .. ": " .. nm, 8, ry + 3)
        end
    end
    love.graphics.setScissor()
    love.graphics.setColor(1, 1, 1)
    if not self.loaded then love.graphics.print(self.status, LW + 30, 60); return end

    local x1 = LW + 30
    love.graphics.print("EDITOR DE CLIMA  —  #" .. self.selected .. "  (mapa usa clima " ..
        (Weather.KIND_BASE + self.selected) .. ")", x1, 12)
    if self.dirty then label("* nao salvo", x1 + 460, 12, 1, 0.7, 0.3) end
    label("Forma", x1 + 36, 124)
    label(SHAPES[self.cur.shape] or "?", x1 + 92, 134, 0.7, 0.9, 1)

    -- ---- PREVIEW AO VIVO (usa os valores atuais dos campos) ----
    local pv = { x = x1 + 470, y = 70, w = math.min(430, w - x1 - 500), h = 470 }
    local d = self:gather()
    -- re-instancia o simulador quando os parâmetros mudam (chave barata)
    local key = table.concat({ d.shape, d.count, d.speedMin, d.speedMax, d.windMin, d.windMax,
        d.sway, d.sizeMin, d.sizeMax, d.spin, d.fog, d.lightning, d.clouds, d.birds }, ",")
    if not self.sim or self.simKey ~= key then
        self.sim = Weather.simNew(d, pv.w, pv.h)
        self.simKey = key
    end
    Weather.simUpdate(d, self.sim, math.min(love.timer.getDelta(), 0.05), pv.w, pv.h)
    love.graphics.setColor(0.10, 0.14, 0.10)
    love.graphics.rectangle("fill", pv.x, pv.y, pv.w, pv.h) -- "grama" de fundo
    love.graphics.setColor(0.13, 0.18, 0.13)
    for gx = 0, pv.w, 32 do love.graphics.rectangle("fill", pv.x + gx, pv.y, 1, pv.h) end
    for gy = 0, pv.h, 32 do love.graphics.rectangle("fill", pv.x, pv.y + gy, pv.w, 1) end
    love.graphics.setScissor(pv.x, pv.y, pv.w, pv.h)
    Weather.simDraw(d, self.sim, pv.x, pv.y, pv.w, pv.h)
    love.graphics.setScissor()
    love.graphics.setColor(0.4, 0.7, 1)
    love.graphics.rectangle("line", pv.x, pv.y, pv.w, pv.h)
    label("Preview ao vivo (muda junto com os campos)", pv.x, pv.y - 18, 0.7, 0.8, 0.95)

    self.ui:draw()
    love.graphics.setColor(0.7, 1, 0.7)
    love.graphics.print(self.status, x1, h - 26)
    label("Salve e escolha o clima nas Propriedades do Mapa (botão Clima)  |  INSERT/ESC volta",
        x1, h - 46, 0.6, 0.6, 0.75)
    love.graphics.setColor(1, 1, 1)
end

return WeatherEditor
