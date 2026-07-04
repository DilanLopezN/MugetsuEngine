-- Skin: aparência consistente da UI (painéis, títulos, divisórias, fontes).
-- Tema escuro com acento laranja "ninja". Usado pelo HUD, janelas e editores.
-- É procedural (não depende dos JPGs do client antigo, que têm slots fixos),
-- então fica coeso em qualquer resolução.

local Skin = { ACCENT = { 0.95, 0.6, 0.2 } }

-- paleta
Skin.col = {
    panel   = { 0.10, 0.11, 0.15, 0.98 },
    panelHi = { 0.16, 0.17, 0.24, 1 },
    border  = { 0.34, 0.38, 0.52, 1 },
    title   = { 1, 1, 1 },
    label   = { 0.62, 0.68, 0.84 },
    text    = { 0.90, 0.92, 0.97 },
    field   = { 0.07, 0.08, 0.11, 1 },
    fieldF  = { 0.12, 0.13, 0.18, 1 },
    btn     = { 0.20, 0.22, 0.30 },
    btnHov  = { 0.28, 0.32, 0.44 },
    btnAct  = { 0.20, 0.45, 0.78 },
}

function Skin.init()
    Skin.base  = love.graphics.newFont(13)
    Skin.small = love.graphics.newFont(11)
    Skin.big   = love.graphics.newFont(18)
    local ok, Runtime = pcall(require, "src.ui.skinruntime")
    if ok and Runtime and Runtime.setTheme then
        Runtime.setTheme(os.getenv("MUGETSU_UI_THEME") or Skin.theme or "default")
    end
    return Skin.base
end

local function setc(c) love.graphics.setColor(c[1], c[2], c[3], c[4] or 1) end
Skin.setColor = setc

-- painel skinado. Se title for dado, desenha a barra de título + linha de acento.
-- Retorna o Y onde o conteúdo deve começar.
function Skin.panel(x, y, w, h, title)
    love.graphics.setColor(0, 0, 0, 0.45)
    love.graphics.rectangle("fill", x + 3, y + 5, w, h, 8, 8) -- sombra
    setc(Skin.col.panel)
    love.graphics.rectangle("fill", x, y, w, h, 8, 8)
    if title then
        setc(Skin.col.panelHi)
        love.graphics.rectangle("fill", x, y, w, 26, 8, 8)
        love.graphics.rectangle("fill", x, y + 16, w, 10) -- quadra a base da barra
        setc(Skin.ACCENT)
        love.graphics.rectangle("fill", x, y + 26, w, 2)
        setc(Skin.col.title)
        love.graphics.print(title, x + 12, y + 6)
    end
    setc(Skin.col.border)
    love.graphics.rectangle("line", x, y, w, h, 8, 8)
    love.graphics.setColor(1, 1, 1)
    return title and (y + 34) or (y + 10)
end

-- fundo de tela inteira p/ editores (gradiente vertical sutil)
function Skin.screenBg()
    local w, h = love.graphics.getDimensions()
    love.graphics.setColor(0.06, 0.06, 0.09)
    love.graphics.rectangle("fill", 0, 0, w, h)
    love.graphics.setColor(0.09, 0.10, 0.14, 0.7)
    love.graphics.rectangle("fill", 0, 0, w, h / 2)
    love.graphics.setColor(1, 1, 1)
end

-- painel da lista lateral (editores). Retorna Y do 1º item.
function Skin.listPanel(x, y, w, h, title)
    setc(Skin.col.panelHi)
    love.graphics.rectangle("fill", x, y, w, h)
    setc(Skin.ACCENT)
    love.graphics.rectangle("fill", x, y + 28, w, 2)
    setc(Skin.col.border)
    love.graphics.line(x + w, y, x + w, y + h)
    setc(Skin.col.title)
    love.graphics.print(title or "", x + 10, y + 8)
    love.graphics.setColor(1, 1, 1)
    return y + 34
end

function Skin.divider(x, y, w)
    setc(Skin.col.border)
    love.graphics.line(x, y, x + w, y)
    love.graphics.setColor(1, 1, 1)
end

-- título de seção (cabeçalho de coluna nos editores)
function Skin.sectionTitle(text, x, y)
    setc(Skin.ACCENT)
    love.graphics.print(text, x, y)
    love.graphics.setColor(1, 1, 1)
end

function Skin.label(text, x, y)
    local f = love.graphics.getFont()
    love.graphics.setFont(Skin.small)
    setc(Skin.col.label)
    love.graphics.print(text, x, y)
    love.graphics.setFont(f)
    love.graphics.setColor(1, 1, 1)
end

return Skin
