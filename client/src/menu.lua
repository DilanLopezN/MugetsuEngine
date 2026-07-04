-- Telas de entrada (~frmMenu): login, criar conta, criar personagem.
-- Usa o sistema de widgets. Envia pacotes via api injetada pelo main.

local W = require("src.widgets")
local Sprite = require("src.sprite")
local Look = require("src.look")
local Gfx = require("src.gfx")
local ClanDB = require("src.clandb")

local Menu = {}
Menu.__index = Menu

function Menu.new(api)
    local self = setmetatable({}, Menu)
    self.api = api
    self.state = "login" -- "login" | "register" | "charcreate"
    self.message = ""
    self.classes = { "Corpo a Corpo", "Técnica Inata", "Controle Mental" }
    -- escolhas da criação. Índices das camadas: base 1..n; cabelo/olhos/roupa
    -- 0 = "nenhum"; tone é o índice da paleta Look.TONES (0 = original).
    self.cc = { sex = 0, classIdx = 0, sprite = 1, vilaIdx = 0,
        baseIdx = 1, toneIdx = 0, hairIdx = 0, eyesIdx = 0, clothesIdx = 0,
        previewDir = Sprite.DIR.DOWN }
    -- camadas disponíveis nos assets (cacheado pelo Look). Sem base nenhuma,
    -- a tela cai no modo legado de sprite numérica.
    self.layers = { base = Look.list("base"), hair = Look.list("hair"),
        eyes = Look.list("eyes"), clothes = Look.list("clothes") }
    self:build()
    return self
end

-- aparência montada a partir das escolhas atuais (nil no modo sprite legado)
function Menu:curLook()
    local L = self.layers
    if #L.base == 0 then return nil end
    local base = L.base[math.min(self.cc.baseIdx, #L.base)]
    return {
        base = base, tone = self.cc.toneIdx,
        hair = L.hair[self.cc.hairIdx] or "",
        eyes = L.eyes[self.cc.eyesIdx] or "",
        clothes = L.clothes[self.cc.clothesIdx] or "",
    }
end

function Menu:setMessage(m) self.message = m or "" end

function Menu:setClasses(list)
    if list and #list > 0 then self.classes = list end
    self.cc.classIdx = 0
    self:resetSprite()
    self.state = "charcreate"
    self:build()
end

----------------------------------------------------------------------
function Menu:build()
    local w, h = love.graphics.getDimensions()
    local ui = W.newManager()
    self.ui = ui
    local cx = math.floor(w / 2)

    if self.state == "login" then
        local y = h/2 - 80
        self.fLogin = ui:field(cx - 110, y, 220, 26, "Conta", "")
        self.fPass = ui:field(cx - 110, y + 64, 220, 26, "Senha", "", false, true)
        ui:button(cx - 110, y + 120, 220, 32, "Entrar", function() self:doLogin() end)
        ui:button(cx - 110, y + 158, 105, 30, "Criar Conta", function()
            self.state = "register"; self.message = ""; self:build()
        end)
        ui:button(cx + 5, y + 158, 105, 30, "Convidado", function()
            self.api.guest("Ninja" .. love.math.random(100, 9999), 1)
        end)

    elseif self.state == "register" then
        local y = h/2 - 100
        self.fLogin = ui:field(cx - 110, y, 220, 26, "Conta", "")
        self.fPass = ui:field(cx - 110, y + 64, 220, 26, "Senha", "", false, true)
        self.fSecret = ui:field(cx - 110, y + 128, 220, 26, "Senha secreta", "", false, true)
        ui:button(cx - 110, y + 184, 105, 32, "Registrar", function() self:doRegister() end)
        ui:button(cx + 5, y + 184, 105, 32, "Voltar", function()
            self.state = "login"; self.message = ""; self:build()
        end)

    elseif self.state == "charcreate" then
        local y = h/2 - 190
        self.ccY = y -- âncora usada pelo draw() p/ alinhar os rótulos
        self.fName = ui:field(cx - 230, y, 220, 26, "Nome do ninja", self.fName and self.fName.value or "")
        -- sexo
        ui:button(cx - 230, y + 56, 105, 28, "Sexo: " .. (self.cc.sex == 0 and "M" or "F"),
            function(b) self:cycleSex()
                b.label = "Sexo: " .. (self.cc.sex == 0 and "M" or "F") end)
        -- classe (herda técnicas/atributos; o visual é montado nas camadas)
        ui:button(cx - 230, y + 92, 30, 28, "<", function() self:cycleClass(-1) end)
        ui:button(cx - 50, y + 92, 30, 28, ">", function() self:cycleClass(1) end)
        -- vila
        ui:button(cx - 230, y + 128, 30, 28, "<", function() self:cycleVila(-1) end)
        ui:button(cx - 50, y + 128, 30, 28, ">", function() self:cycleVila(1) end)
        if #self.layers.base > 0 then
            -- montagem por camadas: corpo, tom de pele, cabelo, olhos, roupa
            local rows = {
                { "baseIdx", 1 },   -- corpo: 1..n
                { "toneIdx", 0 },   -- tom: 0..#TONES-1 (paleta fixa)
                { "hairIdx", 0 },   -- 0 = nenhum
                { "eyesIdx", 0 },
                { "clothesIdx", 0 },
            }
            for i, r in ipairs(rows) do
                local ry = y + 128 + i * 36
                ui:button(cx - 230, ry, 30, 28, "<", function() self:cycleLayer(r[1], -1) end)
                ui:button(cx - 50, ry, 30, 28, ">", function() self:cycleLayer(r[1], 1) end)
            end
            ui:button(cx + 40, y + 264, 110, 28, "Girar", function()
                self.cc.previewDir = (self.cc.previewDir + 1) % 4
            end)
            ui:button(cx - 230, y + 356, 220, 34, "Criar personagem", function() self:doAddChar() end)
        else
            -- modo legado (sem assets em sprite_creator/base): sprite numérica
            ui:button(cx - 230, y + 164, 30, 28, "<", function() self:cycleSprite(-1) end)
            ui:button(cx - 50, y + 164, 30, 28, ">", function() self:cycleSprite(1) end)
            ui:button(cx - 230, y + 210, 220, 34, "Criar personagem", function() self:doAddChar() end)
        end
    end
end

-- anda numa camada: base é 1..n; as demais incluem 0 = "nenhum"; tom usa a
-- paleta fixa do Look. Tudo com wrap.
function Menu:cycleLayer(key, d)
    local cc = self.cc
    if key == "toneIdx" then
        cc.toneIdx = (cc.toneIdx + d) % #Look.TONES
        return
    end
    local kind = ({ baseIdx = "base", hairIdx = "hair", eyesIdx = "eyes", clothesIdx = "clothes" })[key]
    local n = #self.layers[kind]
    if n == 0 then return end
    if key == "baseIdx" then
        cc.baseIdx = ((cc.baseIdx - 1 + d) % n) + 1
    else
        cc[key] = (cc[key] + d) % (n + 1) -- 0..n (0 = nenhum)
    end
end

-- classe atual (string no fallback OU def vinda do servidor)
function Menu:curClass() return self.classes[self.cc.classIdx + 1] end
local function className(c) return (type(c) == "table" and c.name) or c or "?" end
-- lista de sprites permitidos da classe p/ o sexo (nil = livre 1..30)
function Menu:spriteList()
    local c = self:curClass()
    if type(c) ~= "table" then return nil end
    local list = (self.cc.sex == 0) and c.maleSprites or c.femaleSprites
    if list and #list > 0 then return list end
    return nil
end
-- coloca o sprite no 1º válido da classe/sexo (ou 1 se livre)
function Menu:resetSprite()
    local list = self:spriteList()
    self.cc.sprite = list and list[1] or 1
end

function Menu:cycleClass(d)
    self.cc.classIdx = (self.cc.classIdx + d) % #self.classes
    self:resetSprite()
end
-- lista de clãs disponíveis (do catálogo enviado com a tela de criação)
function Menu:clanList()
    local list = ClanDB.options()
    if #list == 0 then list = { { num = 1, name = "Clã 1" } } end
    return list
end
function Menu:curClan()
    local list = self:clanList()
    return list[(self.cc.vilaIdx % #list) + 1] or list[1]
end
function Menu:cycleVila(d)
    self.cc.vilaIdx = (self.cc.vilaIdx + d) % #self:clanList()
end
function Menu:cycleSex()
    self.cc.sex = 1 - self.cc.sex
    self:resetSprite()
end
function Menu:cycleSprite(d)
    local list = self:spriteList()
    if list then -- anda dentro da lista da classe
        local pos = 1
        for i, s in ipairs(list) do if s == self.cc.sprite then pos = i break end end
        pos = ((pos - 1 + d) % #list) + 1
        self.cc.sprite = list[pos]
    else -- livre 1..30
        self.cc.sprite = self.cc.sprite + d
        if self.cc.sprite < 1 then self.cc.sprite = 30 end
        if self.cc.sprite > 30 then self.cc.sprite = 1 end
    end
end

----------------------------------------------------------------------
function Menu:doLogin()
    self.message = ""
    self.api.login(self.fLogin.value, self.fPass.value)
end
function Menu:doRegister()
    self.message = ""
    self.api.register(self.fLogin.value, self.fPass.value, self.fSecret.value)
end
function Menu:doAddChar()
    self.message = ""
    local c = self:curClass()
    local classNum = (type(c) == "table" and c.num) or (self.cc.classIdx + 1)
    -- com camadas manda a aparência (a classe entra só com técnicas/atributos);
    -- sem assets de base cai no modo sprite numérica legado
    local clan = self:curClan()
    self.api.addChar(self.fName.value, self.cc.sex, classNum, self.cc.sprite,
        (clan and clan.num) or 1, self:curLook())
end

----------------------------------------------------------------------
function Menu:mousepressed(x, y, btn) self.ui:mousepressed(x, y, btn) end
function Menu:textinput(t) self.ui:textinput(t) end
function Menu:keypressed(key)
    if key == "return" then
        if self.state == "login" then self:doLogin()
        elseif self.state == "register" then self:doRegister()
        elseif self.state == "charcreate" then self:doAddChar() end
        return
    end
    self.ui:keypressed(key)
end

----------------------------------------------------------------------
-- fundo skinado do menu (assets do client original); cacheado, com fallback.
function Menu:background()
    if self._bg == nil then
        self._bg = Gfx.load("assets/gui/menu/BackGround", { colorKey = false }) or false
    end
    return self._bg or nil
end

function Menu:draw()
    local w, h = love.graphics.getDimensions()
    love.graphics.clear(0.06, 0.07, 0.10)
    local bg = self:background()
    if bg then
        love.graphics.setColor(1, 1, 1)
        love.graphics.draw(bg.image, 0, 0, 0, w / bg.w, h / bg.h)
        love.graphics.setColor(0, 0, 0, 0.5) -- escurece p/ legibilidade dos campos
        love.graphics.rectangle("fill", 0, 0, w, h)
    end
    love.graphics.setColor(0.5, 0.7, 1)
    love.graphics.printf("M U G E T S U", 0, h/2 - 150, w, "center")
    love.graphics.setColor(0.6, 0.6, 0.7)
    local subtitle = ({ login = "Entre na sua conta", register = "Crie sua conta",
                        charcreate = "Crie seu personagem" })[self.state]
    love.graphics.printf(subtitle, 0, h/2 - 128, w, "center")
    love.graphics.setColor(1, 1, 1)

    local cx = math.floor(w / 2)
    if self.state == "charcreate" then
        local y = self.ccY or (h/2 - 190)
        local cls = self:curClass()
        love.graphics.print("Classe: " .. className(cls), cx - 192, y + 98)
        love.graphics.print("Clã: " .. ((self:curClan() and self:curClan().name) or "?"), cx - 192, y + 134)
        if #self.layers.base > 0 then
            -- rótulos das camadas (alinhados às setas do build)
            local L = self.layers
            local none = "(nenhum)"
            local tone = Look.TONES[self.cc.toneIdx + 1]
            local labels = {
                "Corpo: " .. (L.base[math.min(self.cc.baseIdx, #L.base)] or "?"),
                "Pele: " .. (tone and tone.name or "?"),
                "Cabelo: " .. (L.hair[self.cc.hairIdx] or none),
                "Olhos: " .. (L.eyes[self.cc.eyesIdx] or none),
                "Roupa: " .. (L.clothes[self.cc.clothesIdx] or none),
            }
            for i, txt in ipairs(labels) do
                love.graphics.print(txt, cx - 192, y + 134 + i * 36)
            end
            -- a classe dá técnicas/atributos, não o visual
            love.graphics.setColor(0.65, 0.7, 0.85)
            local desc = (type(cls) == "table" and cls.desc and cls.desc ~= "" and cls.desc)
                or "A classe define técnicas e atributos iniciais — o visual é seu."
            love.graphics.printf(desc, cx - 230, y + 320, 220)
            love.graphics.setColor(1, 1, 1)
            -- preview ANIMADO (andando) da aparência montada; "Girar" muda a direção
            local lk = self:curLook()
            local t = love.timer.getTime()
            local pw, ph = Look.drawPreview(lk, cx + 60, y + 60, 3, self.cc.previewDir, true, t)
            if pw and ph then
                love.graphics.setColor(0.3, 0.4, 0.7)
                love.graphics.rectangle("line", cx + 40, y + 40, math.max(pw + 40, 110), ph + 40)
                love.graphics.setColor(1, 1, 1)
            end
        else
            love.graphics.print("Sprite: " .. self.cc.sprite, cx - 192, y + 170)
            -- preview do sprite (frame parado, virado pra baixo)
            local pw, ph = Sprite.drawPreview(self.cc.sprite, cx + 40, y + 40, 2, Sprite.DIR.DOWN)
            if pw and ph then
                love.graphics.setColor(0.3, 0.4, 0.7)
                love.graphics.rectangle("line", cx + 30, y + 30, pw + 20, ph + 20)
                love.graphics.setColor(1, 1, 1)
            end
        end
    end

    self.ui:draw()

    if self.message ~= "" then
        love.graphics.setColor(1, 0.6, 0.4)
        love.graphics.printf(self.message, 0, h - 60, w, "center")
        love.graphics.setColor(1, 1, 1)
    end
end

return Menu
