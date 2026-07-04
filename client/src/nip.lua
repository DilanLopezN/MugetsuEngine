-- Sistemas NIP/Jujutsu no cliente: nomes (vila/elemento/rank), ficha do próprio player
-- (S_CHAR_INFO) e o painel de Ranking (S_TOPS). Espelha o server/nip.go.

local Nip = {}

-- o byte "vila" agora referencia um CLÃ do catálogo (ClanDB). Mantemos o nome do
-- campo por compat de wire/persistência, mas o nome exibido vem do catálogo de clãs.
local ClanDB = require("src.clandb")
Nip.elements = { [0] = "Nenhum", "Katon (Fogo)", "Fuuton (Vento)", "Suiton (Água)", "Doton (Terra)", "Raiton (Trovão)" }
Nip.ranks = { [0] = "-", "Feiticeiro Grau 4", "Feiticeiro Grau 3", "Feiticeiro Semi-Grau 2",
    "Feiticeiro Grau 2", "Feiticeiro Semi-Grau 1", "Feiticeiro Grau 1",
    "Feiticeiro Grau Especial 1", "Feiticeiro Grau Especial" }
Nip.rankShort = { [0] = "-", "G4", "G3", "Semi G2", "G2", "Semi G1", "G1", "Esp 1", "Especial" }
Nip.access = { [0] = "Jogador", [2] = "Monitor", [3] = "Mapper", [4] = "Developer", [5] = "Creator" }
-- orgs fixas (índices fiéis ao server/org.go)
Nip.orgs = { [1] = "Polícia de Konoha", [2] = "Hospital", [3] = "Taka", [4] = "Akatsuki",
    [6] = "Anbu Raiz", [7] = "Sete Espadachins", [8] = "Doze Guardiões",
    [12] = "Free", [13] = "Esquadrão", [14] = "Renegados" }

-- nome do clã (antiga "vila"): vem do catálogo carregado no login.
function Nip.vilaName(v) return ClanDB.name(v) end
Nip.clanName = Nip.vilaName
function Nip.elementName(e) return Nip.elements[e] or "Nenhum" end
function Nip.rankName(r) return Nip.ranks[r] or "Feiticeiro Grau 4" end
function Nip.shortRankName(r) return Nip.rankShort[r] or "G4" end
function Nip.accessName(a) return Nip.access[a] or ("Acesso " .. tostring(a)) end
function Nip.orgName(o) return Nip.orgs[o] or "Nenhuma" end

-- ficha do próprio jogador (preenchida pelo S_CHAR_INFO)
Nip.char = { access = 0, rank = 1, vila = 0, pk = false, pvpWins = 0, pvpLosses = 0, vipDays = 0, elements = {} }

function Nip.setCharInfo(t) Nip.char = t end
function Nip.isStaff() return (Nip.char.access or 0) >= 3 end

-- lista dos elementos dominados (nomes), ignorando vazios
function Nip.elementList()
    local out = {}
    for _, e in ipairs(Nip.char.elements or {}) do
        if e and e > 0 then out[#out + 1] = Nip.elementName(e) end
    end
    return out
end

----------------------------------------------------------------------
-- Painel de Ranking (Tops) — aberto pela tecla O ou "/tops"
----------------------------------------------------------------------
local Tops = {}
Tops.__index = Tops
Nip.Tops = Tops

-- abas do ranking (índice = tipo no servidor: 0=Level 1=PvP 2=PK 3=Herói)
Tops.TABS = { { k = 0, label = "Level", col = "Lv" }, { k = 1, label = "PvP", col = "Vit" },
    { k = 2, label = "PK", col = "PK" }, { k = 3, label = "Herói", col = "Pts" } }

function Tops.new(api)
    return setmetatable({ api = api, visible = false, entries = {}, kind = 0 }, Tops)
end

function Tops:request() if self.api and self.api.request then self.api.request(self.kind) end end
function Tops:open()
    self.visible = true
    self:request()
end
function Tops:close() self.visible = false end
function Tops:toggle() if self.visible then self:close() else self:open() end end
function Tops:setData(kind, entries) self.kind = kind or 0; self.entries = entries or {} end

function Tops:layout()
    local w, h = love.graphics.getDimensions()
    local pw, ph = 380, 440
    return math.floor((w - pw) / 2), math.floor((h - ph) / 2), pw, ph
end

function Tops:tabRects(x, y, pw)
    local rects, tw = {}, math.floor((pw - 28) / #Tops.TABS)
    for i, t in ipairs(Tops.TABS) do
        rects[i] = { x = x + 14 + (i - 1) * tw, y = y + 36, w = tw - 4, h = 24, tab = t }
    end
    return rects
end

function Tops:mousepressed(mx, my, button)
    if not self.visible then return false end
    local x, y, pw, ph = self:layout()
    -- clique numa aba troca o ranking
    for _, r in ipairs(self:tabRects(x, y, pw)) do
        if mx >= r.x and mx < r.x + r.w and my >= r.y and my < r.y + r.h then
            self.kind = r.tab.k; self:request(); return true
        end
    end
    if mx < x or mx > x + pw or my < y or my > y + ph then self:close() end
    return true
end

function Tops:draw()
    if not self.visible then return end
    local x, y, pw, ph = self:layout()
    love.graphics.setColor(0, 0, 0, 0.55)
    love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
    love.graphics.setColor(0.10, 0.10, 0.15, 0.98)
    love.graphics.rectangle("fill", x, y, pw, ph, 6, 6)
    love.graphics.setColor(0.85, 0.7, 0.2)
    love.graphics.rectangle("line", x, y, pw, ph, 6, 6)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("RANKING", x + 16, y + 12)
    -- abas
    for _, r in ipairs(self:tabRects(x, y, pw)) do
        local sel = (r.tab.k == self.kind)
        love.graphics.setColor(sel and 0.25 or 0.16, sel and 0.45 or 0.16, sel and 0.7 or 0.2)
        love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 3, 3)
        love.graphics.setColor(1, 1, sel and 0.7 or 1)
        love.graphics.printf(r.tab.label, r.x, r.y + 5, r.w, "center")
    end
    local colName = Tops.TABS[self.kind + 1] and Tops.TABS[self.kind + 1].col or "Pts"
    love.graphics.setColor(0.6, 0.6, 0.7)
    love.graphics.print(("%-3s %-16s %-5s %-6s %s"):format("#", "Nome", colName, "Clã", "Rank"), x + 16, y + 68)
    love.graphics.line(x + 14, y + 84, x + pw - 14, y + 84)
    for i, e in ipairs(self.entries) do
        local ry = y + 88 + (i - 1) * 17
        if ry > y + ph - 18 then break end
        if i == 1 then love.graphics.setColor(1, 0.85, 0.3)
        elseif i == 2 then love.graphics.setColor(0.8, 0.8, 0.85)
        elseif i == 3 then love.graphics.setColor(0.8, 0.55, 0.3)
        else love.graphics.setColor(0.85, 0.85, 0.9) end
        local line = ("%-3d %-16s %-5d %-6s %s"):format(i, (e.name or ""):sub(1, 16),
            e.score or 0, Nip.vilaName(e.vila), Nip.shortRankName(e.rank))
        love.graphics.print(line, x + 16, ry)
    end
    love.graphics.setColor(0.5, 0.5, 0.6)
    love.graphics.print("(clique numa aba; clique fora ou O p/ fechar)", x + 16, y + ph - 20)
    love.graphics.setColor(1, 1, 1)
end

return Nip
