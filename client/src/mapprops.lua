-- Janela de propriedades do mapa (frmMapProperties).
-- Nome, música, weather, moral, links N/S/L/O, bootmap/x/y, maxX/maxY.

local W = require("src.widgets")

local MapProps = {}
MapProps.__index = MapProps

function MapProps.new()
    local self = setmetatable({}, MapProps)
    self.visible = false
    self.map = nil
    self.onApply = nil
    return self
end

function MapProps:open(map, onApply)
    self.map = map
    self.onApply = onApply
    self.visible = true
    self:build()
end

function MapProps:close()
    self.visible = false
end

local FW = 90 -- largura dos campos

function MapProps:build()
    local w, h = love.graphics.getDimensions()
    local pw, ph = 460, 430
    self.x = math.floor((w - pw) / 2)
    self.y = math.floor((h - ph) / 2)
    self.w, self.h = pw, ph
    local m = self.map
    local ui = W.newManager()
    self.ui = ui

    local x = self.x + 20
    local y = self.y + 50

    self.fName = ui:field(x, y, 280, 24, "Nome", m.name, false)
    self.fMusic = ui:field(x + 300, y, 110, 24, "Música", m.music, false)
    y = y + 56

    self.fMaxX = ui:field(x, y, FW, 24, "Max X (largura-1)", m.maxX, true)
    self.fMaxY = ui:field(x + 120, y, FW, 24, "Max Y (altura-1)", m.maxY, true)
    self.fWeather = ui:field(x + 240, y, FW, 24, "Weather", m.weather, true)
    y = y + 56

    ui:label(x, y - 18, "Links: Cima / Baixo / Esq / Dir")
    self.fUp = ui:field(x, y, FW, 24, nil, m.up, true)
    self.fDown = ui:field(x + 100, y, FW, 24, nil, m.down, true)
    self.fLeft = ui:field(x + 200, y, FW, 24, nil, m.left, true)
    self.fRight = ui:field(x + 300, y, FW, 24, nil, m.right, true)
    y = y + 50

    self.fBootMap = ui:field(x, y, FW, 24, "Boot Map", m.bootMap, true)
    self.fBootX = ui:field(x + 120, y, FW, 24, "Boot X", m.bootX, true)
    self.fBootY = ui:field(x + 240, y, FW, 24, "Boot Y", m.bootY, true)
    y = y + 56

    -- moral toggle
    self.moral = m.moral
    self.bMoral = ui:button(x, y, 200, 28,
        (self.moral == 1) and "Moral: Seguro (Safe)" or "Moral: Nenhum", function(b)
            self.moral = (self.moral == 1) and 0 or 1
            b.label = (self.moral == 1) and "Moral: Seguro (Safe)" or "Moral: Nenhum"
        end)
    y = y + 50

    ui:button(self.x + pw - 220, self.y + ph - 44, 90, 30, "Cancelar", function()
        self:close()
    end)
    ui:button(self.x + pw - 110, self.y + ph - 44, 90, 30, "Ok", function()
        self:apply()
    end)
end

function MapProps:apply()
    local m = self.map
    m.name = self.fName.value
    m.music = self.fMusic.value
    m.weather = W.num(self.fWeather, 0)
    m.up = W.num(self.fUp, 0)
    m.down = W.num(self.fDown, 0)
    m.left = W.num(self.fLeft, 0)
    m.right = W.num(self.fRight, 0)
    m.bootMap = W.num(self.fBootMap, 0)
    m.bootX = W.num(self.fBootX, 0)
    m.bootY = W.num(self.fBootY, 0)
    m.moral = self.moral
    local nx = math.max(9, math.min(120, W.num(self.fMaxX, m.maxX)))
    local ny = math.max(7, math.min(120, W.num(self.fMaxY, m.maxY)))
    if nx ~= m.maxX or ny ~= m.maxY then m:resize(nx, ny) end
    if self.onApply then self.onApply() end
    self:close()
end

local TITLE_H = 40 -- faixa superior arrastável (barra de título)

-- reposiciona a janela e leva os widgets junto, mantendo tudo dentro da tela
function MapProps:moveTo(nx, ny)
    local w, h = love.graphics.getDimensions()
    nx = math.max(0, math.min(nx, w - self.w))
    ny = math.max(0, math.min(ny, h - self.h))
    local dx, dy = nx - self.x, ny - self.y
    self.x, self.y = nx, ny
    self.ui:moveBy(dx, dy)
end

function MapProps:mousepressed(mx, my, button)
    if not self.visible then return false end
    -- arrastar pela barra de título (acima dos campos)
    if button == 1 and W.inside(mx, my, self.x, self.y, self.w, TITLE_H) then
        self.dragging = true
        self.dragDX, self.dragDY = mx - self.x, my - self.y
        return true
    end
    self.ui:mousepressed(mx, my, button)
    return true
end
function MapProps:mousemoved(mx, my)
    if self.visible and self.dragging then
        self:moveTo(mx - self.dragDX, my - self.dragDY)
    end
end
function MapProps:mousereleased() self.dragging = false end
function MapProps:textinput(t) if self.visible then self.ui:textinput(t) end end
function MapProps:keypressed(key)
    if not self.visible then return false end
    if key == "escape" then self:close(); return true end
    self.ui:keypressed(key)
    return true
end

function MapProps:draw()
    if not self.visible then return end
    local w, h = love.graphics.getDimensions()
    love.graphics.setColor(0, 0, 0, 0.5)
    love.graphics.rectangle("fill", 0, 0, w, h)
    love.graphics.setColor(0.12, 0.12, 0.16, 0.99)
    love.graphics.rectangle("fill", self.x, self.y, self.w, self.h, 6, 6)
    -- barra de título (arrastável)
    love.graphics.setColor(0.18, 0.22, 0.34, 0.99)
    love.graphics.rectangle("fill", self.x, self.y, self.w, TITLE_H, 6, 6)
    love.graphics.setColor(0.3, 0.5, 0.9)
    love.graphics.rectangle("line", self.x, self.y, self.w, self.h, 6, 6)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Propriedades do Mapa", self.x + 20, self.y + 12)
    love.graphics.setColor(0.6, 0.6, 0.75)
    love.graphics.print("(arraste aqui)", self.x + self.w - 110, self.y + 14)
    love.graphics.setColor(1, 1, 1)
    self.ui:draw()
    love.graphics.setColor(1, 1, 1)
end

return MapProps
