-- Caixa de chat: histórico (canto inferior esquerdo) + entrada de texto.
-- Enter abre/envia, Esc cancela. Prefixos: "/g " global, "/p " grupo.

local Chat = {}
Chat.__index = Chat
local Utf8 = require("src.utf8safe")

local MAXLOG = 60     -- linhas guardadas
local SHOWN = 8       -- linhas visíveis
local COLORS = {
    [0] = { 0.9, 0.9, 0.9 }, -- mapa
    [1] = { 0.5, 0.9, 1.0 }, -- global
    [2] = { 1.0, 0.85, 0.4 }, -- sistema
    [3] = { 0.6, 1.0, 0.6 }, -- grupo
    [4] = { 0.9, 0.6, 1.0 }, -- sussurro recebido
    [5] = { 0.75, 0.5, 0.9 }, -- sussurro enviado (eco)
    [6] = { 1.0, 0.7, 0.3 }, -- organização
}
local PREFIX = { [0] = "", [1] = "[G] ", [2] = "* ", [3] = "[P] ", [6] = "[Org] " }

function Chat.new(api)
    local self = setmetatable({}, Chat)
    self.api = api      -- { send = fn(channel, msg) }
    self.lines = {}     -- { channel, name, msg }
    self.active = false
    self.input = ""
    self.channel = 0    -- canal padrão de envio (0=mapa)
    return self
end

function Chat:add(channel, name, msg)
    self.lines[#self.lines + 1] = { channel = channel, name = name, msg = msg }
    while #self.lines > MAXLOG do table.remove(self.lines, 1) end
end

function Chat:open() self.active = true; self.input = "" end

function Chat:submit()
    local txt = self.input
    self.active = false
    self.input = ""
    txt = txt:gsub("^%s+", ""):gsub("%s+$", "")
    if txt == "" then return end
    local ch = self.channel
    if txt:sub(1, 3) == "/g " then ch = 1; txt = txt:sub(4)
    elseif txt:sub(1, 3) == "/p " then ch = 3; txt = txt:sub(4)
    elseif txt:sub(1, 3) == "/o " then ch = 6; txt = txt:sub(4)
    elseif txt:sub(1, 1) == "/" and self.api.command then
        -- comando (admin / utilitário): /tops, /pk, /rank N, /spawn item qtd, ...
        if self.api.command(txt) then return end
    end
    if txt ~= "" then self.api.send(ch, txt) end
end

function Chat:textinput(t)
    if self.active then self.input = Utf8.append(self.input, t, 200) end
end

function Chat:keypressed(key)
    if not self.active then return end
    if key == "backspace" then self.input = Utf8.backspace(self.input) end
end

function Chat:draw()
    local _, h = love.graphics.getDimensions()
    local y0 = h - 110 - SHOWN * 16
    -- histórico (fundo translúcido só quando ativo ou há linhas recentes)
    local n = #self.lines
    local first = math.max(1, n - SHOWN + 1)
    if self.active then
        love.graphics.setColor(0, 0, 0, 0.45)
        love.graphics.rectangle("fill", 8, y0 - 2, 440, SHOWN * 16 + 4)
    end
    local row = 0
    for i = first, n do
        local ln = self.lines[i]
        local col = COLORS[ln.channel] or COLORS[0]
        love.graphics.setColor(col[1], col[2], col[3])
        local txt
        if ln.channel == 4 then txt = "[De " .. ln.name .. "] " .. ln.msg
        elseif ln.channel == 5 then txt = "[Para " .. ln.name .. "] " .. ln.msg
        else txt = (PREFIX[ln.channel] or "") .. (ln.name ~= "" and (ln.name .. ": ") or "") .. ln.msg end
        love.graphics.print(txt, 12, y0 + row * 16)
        row = row + 1
    end
    -- entrada
    if self.active then
        love.graphics.setColor(0, 0, 0, 0.7)
        love.graphics.rectangle("fill", 8, h - 92, 440, 20)
        love.graphics.setColor(1, 1, 0.7)
        self.input = Utf8.clean(self.input)
        love.graphics.print("> " .. self.input .. "_", 12, h - 90)
    end
    love.graphics.setColor(1, 1, 1)
end

return Chat
