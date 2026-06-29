-- Textos de dano/exp flutuantes (S_ACTION_MSG). Três modos (fiel ao ACTIONMSG_*):
--  0 SCROLL  = sobe e some (mundo)
--  1 STATIC  = fica parado no tile e some (mundo)
--  2 SCREEN  = anúncio grande no centro da tela (screen-space)

local Floaters = { list = {}, screen = {} }

local COLORS = {
    [2]  = {0.3, 1, 0.3},   -- verde (exp)
    [4]  = {1, 0.3, 0.3},   -- vermelho (dano recebido)
    [11] = {0.4, 0.9, 1},   -- ciano (level up)
    [14] = {1, 1, 0.4},     -- amarelo (dano causado)
    [15] = {1, 1, 1},       -- branco
}

function Floaters.add(text, tileX, tileY, color, kind)
    kind = kind or 0
    local col = COLORS[color] or {1, 1, 1}
    if kind == 2 then -- SCREEN: anúncio central
        Floaters.screen[#Floaters.screen + 1] = { text = text, t = 2.2, color = col }
        return
    end
    Floaters.list[#Floaters.list + 1] = {
        text = text, x = tileX * 32 + 16, y = tileY * 32,
        t = 1.2, color = col, static = (kind == 1),
    }
end

function Floaters.update(dt)
    for i = #Floaters.list, 1, -1 do
        local f = Floaters.list[i]
        f.t = f.t - dt
        if not f.static then f.y = f.y - 26 * dt end -- SCROLL sobe; STATIC fica
        if f.t <= 0 then table.remove(Floaters.list, i) end
    end
    for i = #Floaters.screen, 1, -1 do
        local f = Floaters.screen[i]
        f.t = f.t - dt
        if f.t <= 0 then table.remove(Floaters.screen, i) end
    end
end

-- desenhado em coords de MUNDO (após a câmera)
function Floaters.draw()
    local font = love.graphics.getFont()
    for _, f in ipairs(Floaters.list) do
        local a = math.min(1, f.t)
        local tw = font:getWidth(f.text)
        love.graphics.setColor(0, 0, 0, a * 0.7)
        love.graphics.print(f.text, f.x - tw / 2 + 1, f.y + 1)
        love.graphics.setColor(f.color[1], f.color[2], f.color[3], a)
        love.graphics.print(f.text, f.x - tw / 2, f.y)
    end
    love.graphics.setColor(1, 1, 1, 1)
end

-- desenhado em coords de TELA (no passe de HUD); anúncios grandes empilhados
function Floaters.drawScreen()
    if #Floaters.screen == 0 then return end
    local sw, sh = love.graphics.getDimensions()
    local font = love.graphics.getFont()
    local sc = 2.4
    for i, f in ipairs(Floaters.screen) do
        local a = math.min(1, f.t)
        local tw = font:getWidth(f.text) * sc
        local x = (sw - tw) / 2
        local y = sh * 0.28 + (i - 1) * 36
        love.graphics.setColor(0, 0, 0, a * 0.7)
        love.graphics.print(f.text, x + 2, y + 2, 0, sc, sc)
        love.graphics.setColor(f.color[1], f.color[2], f.color[3], a)
        love.graphics.print(f.text, x, y, 0, sc, sc)
    end
    love.graphics.setColor(1, 1, 1, 1)
end

return Floaters
