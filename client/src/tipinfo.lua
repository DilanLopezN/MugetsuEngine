-- Tooltips de jogo (picItemDesc/picSpellDesc do NIP): compõe o texto de ajuda
-- de um ITEM ou de uma TÉCNICA a partir dos catálogos (ItemDB/SpellDB) para as
-- janelas do HUD (inventário, equipamento, hotbar, painel do personagem).

local ItemDB = require("src.itemdb")
local SpellDB = require("src.spelldb")

local TipInfo = {}

local ITEM_TYPES = {
    [0] = "Item", [1] = "Arma", [2] = "Armadura", [3] = "Capacete",
    [4] = "Escudo", [5] = "Consumível", [6] = "Chave", [7] = "Moeda",
    [8] = "Magia", [9] = "Script",
}
local RARITY = { [0] = "Comum", [1] = "Incomum", [2] = "Raro", [3] = "Épico", [4] = "Lendário" }
local STAT_NAMES = { "For", "End", "Int", "Agi", "Von" }
local SPELL_TYPES = {
    [0] = "Dano HP", [1] = "Dano EA", [2] = "Cura HP", [3] = "Cura EA",
    [4] = "Teleporte", [5] = "Projétil", [6] = "Script", [7] = "Invocação",
    [8] = "Área", [9] = "Domínio", [10] = "Dash", [11] = "Transformação",
    [12] = "Técnica Inata", [13] = "Kokusen", [14] = "Domínio Simples",
    [15] = "Alvo",
}

-- texto do tooltip de um item (nil se o catálogo ainda não tem o item)
function TipInfo.item(num)
    if not num or num <= 0 then return nil end
    local d = ItemDB.get and ItemDB.get(num) or (ItemDB.defs or {})[num]
    if not d or not d.name or d.name == "" then return nil end
    local out = { d.name }
    local kind = ITEM_TYPES[d.type or 0] or "Item"
    local rare = (d.rarity or 0) > 0 and (" · " .. (RARITY[d.rarity] or "")) or ""
    out[#out + 1] = kind .. rare
    if d.desc and d.desc ~= "" then out[#out + 1] = d.desc end
    if d.type == 1 and (d.data1 or 0) > 0 then out[#out + 1] = "Dano +" .. d.data1 end
    if (d.type == 2 or d.type == 3 or d.type == 4) and (d.data2 or 0) > 0 then
        out[#out + 1] = "Defesa +" .. d.data2
    end
    local stats = {}
    for i = 1, 5 do
        local v = d.addStat and d.addStat[i] or 0
        if v ~= 0 then stats[#stats + 1] = STAT_NAMES[i] .. " +" .. v end
    end
    if #stats > 0 then out[#out + 1] = table.concat(stats, "  ") end
    if (d.addHp or 0) ~= 0 then out[#out + 1] = "HP +" .. d.addHp end
    if (d.addMp or 0) ~= 0 then out[#out + 1] = "EA +" .. d.addMp end
    if (d.castSpell or 0) > 0 then out[#out + 1] = "Ensina/lança: " .. SpellDB.name(d.castSpell) end
    if (d.levelReq or 0) > 0 then out[#out + 1] = "Level mínimo " .. d.levelReq end
    if (d.price or 0) > 0 then out[#out + 1] = "Preço: " .. d.price end
    return table.concat(out, "\n")
end

-- linhas numéricas de uma técnica (custo/vital/alcance/execução/recarga) —
-- compartilhadas pelo tooltip de texto e pelo card grande com ícone.
local function spellStatLines(d, out)
    local cost = {}
    if (d.mpCost or 0) > 0 then cost[#cost + 1] = d.mpCost .. " EA" end
    if (d.mpCostPct or 0) > 0 then cost[#cost + 1] = "+" .. d.mpCostPct .. "% da EA máx" end
    if #cost > 0 then out[#out + 1] = "Custo: " .. table.concat(cost, " ") end
    if (d.vital or 0) > 0 then
        local v = "Vital: " .. d.vital
        if (d.vitalPct or 0) > 0 then v = v .. " +" .. d.vitalPct .. "% da vida do alvo" end
        out[#out + 1] = v
    end
    if (d.range or 0) > 0 then out[#out + 1] = "Alcance: " .. d.range end
    if (d.executePct or 0) > 0 then out[#out + 1] = "Executa abaixo de " .. d.executePct .. "% de vida" end
    if (d.cdTime or 0) > 0 then out[#out + 1] = ("Recarga: %.1fs"):format(d.cdTime / 1000) end
    return out
end

-- texto do tooltip de uma técnica inata (spell)
function TipInfo.spell(num)
    if not num or num <= 0 then return nil end
    local d = SpellDB.get(num)
    if not d or not d.name or d.name == "" then return nil end
    local out = { d.name }
    out[#out + 1] = SPELL_TYPES[d.type or 0] or "Técnica"
    if d.desc and d.desc ~= "" then out[#out + 1] = d.desc end
    spellStatLines(d, out)
    return table.concat(out, "\n")
end

-- Card GRANDE de técnica: ícone ampliado + nome + tipo + descrição + números,
-- ancorado no mouse e preso à tela. Usado no hover da hotbar e da lista de
-- técnicas do painel do personagem (tecla I). Retorna true se desenhou.
function TipInfo.drawSpellCard(num, mx, my)
    if not num or num <= 0 then return false end
    local d = SpellDB.get(num)
    if not d or not d.name or d.name == "" then return false end
    local SpellGfx = require("src.spellgfx")
    local font = love.graphics.getFont()
    local icon, pad = 64, 10
    local cw = 360
    local textW = cw - icon - pad * 3
    local body = {}
    if d.desc and d.desc ~= "" then body[#body + 1] = d.desc end
    spellStatLines(d, body)
    local bodyText = table.concat(body, "\n")
    local _, lines = font:getWrap(bodyText, textW)
    local headH = font:getHeight() * 2 + 4 -- nome + tipo
    local textH = headH + #lines * font:getHeight()
    local ch = math.max(icon, textH) + pad * 2
    local sw, sh = love.graphics.getDimensions()
    local bx = math.max(4, math.min(mx + 16, sw - cw - 8))
    local by = math.max(4, math.min(my + 18, sh - ch - 8))

    love.graphics.setColor(0.07, 0.07, 0.1, 0.97)
    love.graphics.rectangle("fill", bx, by, cw, ch, 6, 6)
    love.graphics.setColor(0.5, 0.55, 0.75)
    love.graphics.rectangle("line", bx, by, cw, ch, 6, 6)
    -- ícone ampliado
    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", bx + pad, by + pad, icon, icon, 4, 4)
    love.graphics.setColor(1, 1, 1)
    if not SpellGfx.draw(d.icon or 0, bx + pad, by + pad, icon) then
        love.graphics.setColor(0.5, 0.4, 0.7)
        love.graphics.rectangle("fill", bx + pad + 4, by + pad + 4, icon - 8, icon - 8)
    end
    local tx = bx + pad * 2 + icon
    love.graphics.setColor(1, 0.95, 0.6)
    love.graphics.print(d.name, tx, by + pad)
    love.graphics.setColor(0.6, 0.75, 1)
    love.graphics.print(SPELL_TYPES[d.type or 0] or "Técnica", tx, by + pad + font:getHeight())
    love.graphics.setColor(0.92, 0.93, 1)
    love.graphics.printf(bodyText, tx, by + pad + headH, textW)
    love.graphics.setColor(1, 1, 1)
    return true
end

-- tooltip do slot de hotbar ({type=1 item, 2 spell})
function TipInfo.hotbar(slot)
    if not slot then return nil end
    if slot.type == 1 then return TipInfo.item(slot.num) end
    if slot.type == 2 then return TipInfo.spell(slot.num) end
    return nil
end

-- explicação dos stats alocáveis (painel de status; índice 1..9)
local STAT_TIPS = {
    "Força: dano físico (melee) e chance de crítico",
    "Endurance: proteção física e HP máximo",
    "Inteligência: EA máxima e escala padrão das técnicas",
    "Agilidade: (reservado p/ esquiva/velocidade)",
    "Vontade: (reservado p/ resistências)",
    "HP+: cada ponto soma +15 de HP máximo",
    "EA+: cada ponto soma +10 de EA máxima",
    "Ref: refinamento de domínio — decide colisões de domínio (>20% sobrepõe; <5% empate → embate de EA) e pode escalar técnicas",
    "EAR+: cada ponto soma +10 de EAR máxima",
}

function TipInfo.stat(i)
    return STAT_TIPS[i]
end

return TipInfo
