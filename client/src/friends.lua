-- Janela de Amigos (tecla G): lista os amigos com status online (verde) /
-- offline (cinza) + mapa, botão de sussurrar (@) e remover (x) por linha, e um
-- campo para adicionar amigo pelo nome. Tudo validado/persistido no servidor.

local Skin = require("src.skin")
local Utf8 = require("src.utf8safe")

local Friends = {}
Friends.__index = Friends

local ROW = 30

function Friends.new(api)
    -- api = { add=fn(name), remove=fn(name), whisper=fn(name), request=fn() }
    local self = setmetatable({}, Friends)
    self.api = api
    self.list = {} -- { {name, online(bool), map} }
    self.visible = false
    self.input = ""
    self.w, self.h = 340, 400
    return self
end

function Friends:setList(list) self.list = list or {} end

function Friends:toggle()
    self.visible = not self.visible
    if self.visible then
        self.input = ""
        if self.api.request then self.api.request() end
    end
end

function Friends:close() self.visible = false end

function Friends:layout()
    local sw, sh = love.graphics.getDimensions()
    self.x = math.floor((sw - self.w) / 2)
    self.y = math.floor((sh - self.h) / 2)
end

function Friends:draw()
    if not self.visible then return end
    self:layout()
    local x, y, w, h = self.x, self.y, self.w, self.h
    Skin.panel(x, y, w, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Amigos   —   G/ESC fecha", x + 14, y + 12)

    local online = 0
    for _, f in ipairs(self.list) do if f.online then online = online + 1 end end
    love.graphics.setColor(0.7, 0.8, 0.9)
    love.graphics.print(("%d amigos  •  %d online"):format(#self.list, online), x + 14, y + 30)

    local ry = y + 52
    for _, f in ipairs(self.list) do
        love.graphics.setColor(0.16, 0.16, 0.2)
        love.graphics.rectangle("fill", x + 10, ry, w - 20, ROW - 4, 4, 4)
        -- bolinha de status
        if f.online then love.graphics.setColor(0.4, 0.9, 0.4) else love.graphics.setColor(0.5, 0.5, 0.5) end
        love.graphics.circle("fill", x + 22, ry + (ROW - 4) / 2, 5)
        -- nome
        local c = f.online and 1 or 0.6
        love.graphics.setColor(c, c, c)
        love.graphics.print(f.name, x + 36, ry + 5)
        -- botões: remover (x) à direita, sussurrar (@) à esquerda dele (só online)
        local bw = 24
        local rbx = x + w - 36
        local wbx = rbx - (bw + 4)
        if f.online then
            love.graphics.setColor(0.55, 0.65, 0.8)
            love.graphics.printf("Mapa " .. tostring(f.map), x + 130, ry + 5, wbx - (x + 130) - 6, "right")
            love.graphics.setColor(0.2, 0.4, 0.6)
            love.graphics.rectangle("fill", wbx, ry + 2, bw, ROW - 8, 3, 3)
            love.graphics.setColor(1, 1, 1)
            love.graphics.print("@", wbx + 7, ry + 4)
            f._wbx, f._wby, f._wbw, f._wbh = wbx, ry + 2, bw, ROW - 8
        else
            f._wbx = nil
        end
        love.graphics.setColor(0.5, 0.2, 0.2)
        love.graphics.rectangle("fill", rbx, ry + 2, bw, ROW - 8, 3, 3)
        love.graphics.setColor(1, 1, 1)
        love.graphics.print("x", rbx + 8, ry + 4)
        f._rbx, f._rby, f._rbw, f._rbh = rbx, ry + 2, bw, ROW - 8
        ry = ry + ROW
    end

    -- campo de adicionar + botão
    local iy = y + h - 40
    love.graphics.setColor(0.08, 0.08, 0.1)
    love.graphics.rectangle("fill", x + 10, iy, w - 110, 26)
    love.graphics.setColor(1, 0.9, 0.5)
    love.graphics.rectangle("line", x + 10, iy, w - 110, 26)
    if self.input == "" then
        love.graphics.setColor(0.5, 0.5, 0.55)
        love.graphics.print("nome do amigo...", x + 16, iy + 6)
    else
        love.graphics.setColor(1, 1, 1)
        love.graphics.print(self.input .. "_", x + 16, iy + 6)
    end
    local abx = x + w - 92
    love.graphics.setColor(0.2, 0.5, 0.3)
    love.graphics.rectangle("fill", abx, iy, 82, 26, 4, 4)
    love.graphics.setColor(1, 1, 1)
    love.graphics.rectangle("line", abx, iy, 82, 26, 4, 4)
    love.graphics.print("Adicionar", abx + 8, iy + 6)
    self._abx, self._aby, self._abw, self._abh = abx, iy, 82, 26
    love.graphics.setColor(1, 1, 1)
end

function Friends:doAdd()
    local name = (self.input or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name ~= "" and self.api.add then self.api.add(name) end
    self.input = ""
end

local function hit(o, px, py, pw, ph, mx, my)
    return o and px and mx >= px and mx < px + pw and my >= py and my < py + ph
end

function Friends:mousepressed(mx, my, btn)
    if not self.visible or btn ~= 1 then return false end
    if hit(true, self._abx, self._aby, self._abw, self._abh, mx, my) then
        self:doAdd(); return true
    end
    for _, f in ipairs(self.list) do
        if hit(f._wbx, f._wbx, f._wby, f._wbw, f._wbh, mx, my) then
            if self.api.whisper then self.api.whisper(f.name) end
            return true
        end
        if hit(f._rbx, f._rbx, f._rby, f._rbw, f._rbh, mx, my) then
            if self.api.remove then self.api.remove(f.name) end
            return true
        end
    end
    -- clique dentro do painel não vaza p/ o mundo
    return mx >= self.x and mx < self.x + self.w and my >= self.y and my < self.y + self.h
end

function Friends:textinput(t)
    if not self.visible then return end
    if #self.input < 20 and t:match("[%w_]") then self.input = Utf8.append(self.input, t, 20) end
end

-- consome o teclado enquanto a janela está aberta (return/backspace; o resto é
-- engolido para não disparar movimento/técnica/atalhos por baixo).
function Friends:keypressed(key)
    if not self.visible then return false end
    if key == "backspace" then self.input = Utf8.backspace(self.input)
    elseif key == "return" or key == "kpenter" then self:doAdd() end
    return true
end

return Friends
