-- Telas de entrada (~frmMenu): login, criar conta, criar personagem.
-- Usa o sistema de widgets. Envia pacotes via api injetada pelo main.

local W = require("src.widgets")
local Sprite = require("src.sprite")
local Gfx = require("src.gfx")

-- nomes alinhados com server/nip.go (vila 1..5; vila 0 = "Vila da Chuva", não escolhível)
local VILAS = { "Konoha", "Suna", "Mizu", "Tsuchi", "Kumo" }

local Menu = {}
Menu.__index = Menu

function Menu.new(api)
    local self = setmetatable({}, Menu)
    self.api = api
    self.state = "login" -- "login" | "register" | "charcreate"
    self.message = ""
    self.classes = { "Taijutsu", "Ninjutsu", "Genjutsu" }
    self.cc = { sex = 0, classIdx = 0, sprite = 1, vilaIdx = 0 } -- escolhas da criação
    self:build()
    return self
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
        local y = h/2 - 130
        self.fName = ui:field(cx - 230, y, 220, 26, "Nome do ninja", "")
        -- sexo
        ui:button(cx - 230, y + 56, 105, 28, "Sexo: " .. (self.cc.sex == 0 and "M" or "F"),
            function(b) self:cycleSex()
                b.label = "Sexo: " .. (self.cc.sex == 0 and "M" or "F") end)
        -- classe
        ui:button(cx - 230, y + 92, 30, 28, "<", function() self:cycleClass(-1) end)
        ui:button(cx - 50, y + 92, 30, 28, ">", function() self:cycleClass(1) end)
        -- vila
        ui:button(cx - 230, y + 128, 30, 28, "<", function() self:cycleVila(-1) end)
        ui:button(cx - 50, y + 128, 30, 28, ">", function() self:cycleVila(1) end)
        -- sprite
        ui:button(cx - 230, y + 164, 30, 28, "<", function() self:cycleSprite(-1) end)
        ui:button(cx - 50, y + 164, 30, 28, ">", function() self:cycleSprite(1) end)
        -- criar
        ui:button(cx - 230, y + 210, 220, 34, "Criar personagem", function() self:doAddChar() end)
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
function Menu:cycleVila(d)
    self.cc.vilaIdx = (self.cc.vilaIdx + d) % #VILAS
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
    self.api.addChar(self.fName.value, self.cc.sex, classNum, self.cc.sprite, self.cc.vilaIdx + 1)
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
        local y = h/2 - 130
        love.graphics.print("Classe: " .. className(self:curClass()), cx - 192, y + 98)
        love.graphics.print("Vila: " .. (VILAS[self.cc.vilaIdx + 1] or "?"), cx - 192, y + 134)
        love.graphics.print("Sprite: " .. self.cc.sprite, cx - 192, y + 170)
        -- preview do sprite (frame parado, virado pra baixo)
        local pw, ph = Sprite.drawPreview(self.cc.sprite, cx + 40, y + 40, 2, Sprite.DIR.DOWN)
        if pw and ph then
            love.graphics.setColor(0.3, 0.4, 0.7)
            love.graphics.rectangle("line", cx + 30, y + 30, pw + 20, ph + 20)
            love.graphics.setColor(1, 1, 1)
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
