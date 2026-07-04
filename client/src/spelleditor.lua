-- Editor de Técnica Inata/Spell (fiel ao frmEditor_Spell do VB6), organizado em
-- ABAS para não virar um paredão de campos: Geral / Combate / Domínio /
-- Buff & Trans / Kokusen. Todo campo tem tooltip (mouse em cima explica).

local W = require("src.widgets")
local SpellGfx = require("src.spellgfx")
local Anim = require("src.anim")
local SpellDB = require("src.spelldb")
local Picker = require("src.picker")

local MAX_COMBO = 16 -- = MaxComboSpells no servidor

local MAX = 350 -- = MaxSpells no servidor
local LW = 230
local ROW = 22

local TYPES = {
    [0] = "Dano HP", [1] = "Dano EA", [2] = "Cura HP", [3] = "Cura EA",
    [4] = "Teleporte", [5] = "Reta", [6] = "Script", [7] = "Invocação", [8] = "Área",
    [9] = "Domínio", [10] = "Dash", [11] = "Transformação", [12] = "Técnica Inata",
    [13] = "Kokusen", [14] = "Dom. Simples", [15] = "Alvo",
    [16] = "Dano EAR", [17] = "Cura EAR",
}
local NTYPES = 18

-- o que cada tipo faz (mostrado no painel de ajuda da aba Combate)
local TYPE_DESC = {
    [0] = "Dano direto no primeiro alvo à frente (até Alcance tiles). Vital + stat base/3. Combina com: DoT (Duração+Intervalo), respingo AoE, Empurra/Atrai, Stun, Execução % e Vida alvo %.",
    [1] = "Igual ao Dano HP, mas queima a EA (chakra) do alvo em vez da vida — inclusive o DoT (Duração+Intervalo) drena EA por tique.",
    [2] = "Cura (Vital + stat base/3). Duração+Intervalo viram regeneração ao longo do tempo. Com Alcance > 0 e um ALIADO marcado (clique nele), a cura vai NELE; senão cura o próprio conjurador. Aceita consumo progressivo (aba Geral).",
    [3] = "Recupera EA. Mesmas opções da Cura HP (inclusive curar o aliado marcado com Alcance > 0).",
    [4] = "Teleporta o conjurador para Mapa/X/Y (aba Geral, painel Warp).",
    [5] = "PROJÉTIL em linha reta: viaja tile a tile até acertar o 1º alvo, parede ou esgotar o Alcance. Proj ms = velocidade. Forma Linha = vários lado a lado (Raio = meia-largura). Recast TP = teleporta até o projétil (Azul). Aceita DoT (veneno na flecha) e AoE (EXPLODE no impacto).",
    [6] = "Dispara um efeito programado em Go (id no campo Script da aba Domínio). Para mecânicas únicas de boss/evento.",
    [7] = "Invoca o NPC Nº do campo Especial (aba Geral) como pet que te segue e luta (1 por vez).",
    [8] = "Dano em ÁREA geométrica: Forma Cone (à frente), Círculo (em volta) ou Linha, com Alcance/Raio. Cada alvo na área toma o dano cheio. Empurra joga cada alvo PARA FORA (na direção conjurador→alvo).",
    [9] = "EXPANSÃO DE DOMÍNIO: zona de 20s fixos que buffa o dono, causa dano por tick e amplifica suas magias (aba Domínio). Pode teleportar p/ uma arena (Mapa/X/Y). Colide com outros domínios pelo REFINAMENTO (empate = embate de EA).",
    [10] = "DASH: avança em linha reta até Alcance tiles. Com Vital > 0 ATRAVESSA entidades ferindo cada uma (dano cheio + stun/knock/DoT); a anim vira RASTRO (toca em cada tile). 'Dano ao passar' arma o rastro por Rastro ms — quem pisar detona. Sem Vital, para em entidade (dash clássico).",
    [11] = "TRANSFORMAÇÃO: troca o sprite do personagem (aba Buff & Trans) e aplica os % de buff enquanto durar (Duração ms). Re-cast desativa. Sem campos próprios, usa o catálogo legado via Especial.",
    [12] = "TÉCNICA INATA: buff em si mesmo OU debuff no inimigo (aba Buff & Trans): % de HP/EA máx, custo, dano e atributos. O debuff tenta primeiro o alvo MARCADO (clique) e cai no 'à frente'. A aura MUGEN (lentidão em raio) também entra aqui.",
    [13] = "KOKUSEN: dano normal com chance 1/N de acerto verdadeiro — acumula +% EA máx e -% custo, e a chance melhora a cada acerto (aba Kokusen). Morte zera os acúmulos.",
    [14] = "DOMÍNIO SIMPLES: contramedida a domínio inimigo. Com MAIS EA que o dono, ROMPE o domínio (todos voltam); com menos, ganha redução de dano só contra aquele domínio (Dano -% da aba Domínio; 0 = 45%). Não funciona com o próprio domínio ativo.",
    [15] = "ALVO: acerta o alvo SELECIONADO (clique no jogador/NPC no jogo; clique no chão desmarca) em QUALQUER direção, dentro do Alcance. Sem alvo válido, devolve o custo. Combina com: DoT, respingo AoE, Empurra/Atrai, Stun, Execução % e Vida alvo %.",
    [16] = "Igual ao Dano EA, mas queima a EAR do alvo. Em NPC sem EAR, cai em dano de vida.",
    [17] = "Recupera EAR. Usa as mesmas regras das outras curas: em si mesmo ou no aliado marcado quando Alcance > 0.",
}
local TELE_MODES = { [0] = "Não teleporta", [1] = "Teleporta -> anim", [2] = "Anim -> teleporta" }
local PLACES = { [0] = "Local: atrás", [1] = "Local: área", [2] = "Local: saindo" }
local STATS = {
    [0] = "Nenhum (Int)", [1] = "Força", [2] = "Endurance", [3] = "Inteligência",
    [4] = "Agilidade", [5] = "Vontade", [6] = "HP máx (÷10)", [7] = "EA máx (÷10)",
    [8] = "Refinamento", [9] = "EAR máx (÷10)",
}
local NSTATS = 10
local DIRS = { [0] = "Cima", [1] = "Baixo", [2] = "Esq", [3] = "Dir" }
local SHAPES = { [0] = "Padrão", [1] = "Linha", [2] = "Cone", [3] = "Círculo" }
local NSHAPES = 4

local TABS = {
    { id = "geral", label = "Geral" },
    { id = "combate", label = "Combate" },
    { id = "dominio", label = "Domínio" },
    { id = "buff", label = "Buff & Trans" },
    { id = "kokusen", label = "Kokusen" },
}

local SpellEditor = {}
SpellEditor.__index = SpellEditor

-- (de)serialização — MESMA ordem do servidor (writeSpellDef/readSpellDef em spell.go)
function SpellEditor.readDef(b)
    local d = {}
    d.num = b:readInt32(); d.name = b:readString(); d.desc = b:readString(); d.sound = b:readString()
    d.type = b:readByte(); d.mpCost = b:readInt32(); d.levelReq = b:readInt32(); d.classReq = b:readInt32()
    d.castTime = b:readInt32(); d.cdTime = b:readInt32(); d.icon = b:readInt32()
    d.map = b:readInt32(); d.x = b:readInt32(); d.y = b:readInt32(); d.dir = b:readByte()
    d.vital = b:readInt32(); d.duration = b:readInt32(); d.interval = b:readInt32(); d.range = b:readInt32()
    d.isAoE = b:readByte(); d.aoe = b:readInt32(); d.castAnim = b:readInt32(); d.spellAnim = b:readInt32(); d.stunDuration = b:readInt32()
    d.accessReq = b:readInt32(); d.baseStat = b:readByte(); d.reqTrans = b:readByte(); d.reqDojutsu = b:readByte()
    d.reqVila = b:readByte(); d.isPush = b:readByte(); d.petNum = b:readInt32()
    d.domainAnim = b:readInt32(); d.domainDur = b:readInt32(); d.domainPlace = b:readByte()
    d.domainOffX = b:readInt32(); d.domainOffY = b:readInt32(); d.domainScale = b:readInt32()
    d.domainStat = b:readInt32(); d.domainDot = b:readInt32(); d.domainTickMs = b:readInt32()
    d.domainSpellPct = b:readInt32(); d.domainScript = b:readInt32(); d.domainTeleMode = b:readByte()
    d.domainFinalAnim = b:readInt32(); d.domainFixed = b:readByte(); d.domainTickAnim = b:readInt32()
    d.say = b:readString()
    d.projSpeed = b:readInt32()
    d.shape = b:readByte()
    d.requireDomain = b:readInt32()
    d.requireInata = b:readInt32()
    d.domainDmgReduce = b:readInt32()
    d.recastTele = b:readByte()
    d.buffTarget = b:readByte(); d.buffDurMs = b:readInt32()
    d.buffHPPct = b:readInt32(); d.buffMPPct = b:readInt32(); d.buffCostPct = b:readInt32()
    d.buffDmgPct = b:readInt32(); d.buffStatPct = b:readInt32(); d.transSprite = b:readInt32()
    d.costRampPct = b:readInt32(); d.costRampReset = b:readInt32()
    d.comboOn = b:readByte(); d.comboSpell1 = b:readInt32(); d.comboSpell2 = b:readInt32()
    d.comboSpell3 = b:readInt32(); d.comboTimeMs = b:readInt32(); d.comboCritPct = b:readInt32()
    d.kokChance = b:readInt32(); d.kokChanceStep = b:readInt32(); d.kokEAPct = b:readInt32()
    d.kokCostPct = b:readInt32(); d.kokDurMs = b:readInt32(); d.kokMaxStacks = b:readInt32()
    d.kokAnim = b:readInt32()
    d.mpCostPct = b:readInt32(); d.vitalPct = b:readInt32()
    d.comboSpells = {}
    local n = b:readInt32()
    for _ = 1, math.min(n, 256) do
        local s = b:readInt32()
        if s > 0 and #d.comboSpells < MAX_COMBO then d.comboSpells[#d.comboSpells + 1] = s end
    end
    d.executePct = b:readInt32()
    d.isPull = b:readByte()
    d.auraSlowPct = b:readInt32()
    d.pullTiles = b:readInt32()
    d.dashTrail = b:readByte()
    d.dashTrailMs = b:readInt32()
    d.earCost = b:readInt32()
    return d
end

function SpellEditor.writeDef(b, d)
    b:writeInt32(d.num); b:writeString(d.name or ""); b:writeString(d.desc or ""); b:writeString(d.sound or "")
    b:writeByte(d.type or 0); b:writeInt32(d.mpCost or 0); b:writeInt32(d.levelReq or 0); b:writeInt32(d.classReq or 0)
    b:writeInt32(d.castTime or 0); b:writeInt32(d.cdTime or 0); b:writeInt32(d.icon or 0)
    b:writeInt32(d.map or 0); b:writeInt32(d.x or 0); b:writeInt32(d.y or 0); b:writeByte(d.dir or 0)
    b:writeInt32(d.vital or 0); b:writeInt32(d.duration or 0); b:writeInt32(d.interval or 0); b:writeInt32(d.range or 0)
    b:writeByte(d.isAoE or 0); b:writeInt32(d.aoe or 0); b:writeInt32(d.castAnim or 0); b:writeInt32(d.spellAnim or 0); b:writeInt32(d.stunDuration or 0)
    b:writeInt32(d.accessReq or 0); b:writeByte(d.baseStat or 0); b:writeByte(d.reqTrans or 0); b:writeByte(d.reqDojutsu or 0)
    b:writeByte(d.reqVila or 0); b:writeByte(d.isPush or 0); b:writeInt32(d.petNum or 0)
    b:writeInt32(d.domainAnim or 0); b:writeInt32(d.domainDur or 0); b:writeByte(d.domainPlace or 0)
    b:writeInt32(d.domainOffX or 0); b:writeInt32(d.domainOffY or 0); b:writeInt32(d.domainScale or 0)
    b:writeInt32(d.domainStat or 0); b:writeInt32(d.domainDot or 0); b:writeInt32(d.domainTickMs or 0)
    b:writeInt32(d.domainSpellPct or 0); b:writeInt32(d.domainScript or 0); b:writeByte(d.domainTeleMode or 0)
    b:writeInt32(d.domainFinalAnim or 0); b:writeByte(d.domainFixed or 0); b:writeInt32(d.domainTickAnim or 0)
    b:writeString(d.say or "")
    b:writeInt32(d.projSpeed or 0)
    b:writeByte(d.shape or 0)
    b:writeInt32(d.requireDomain or 0)
    b:writeInt32(d.requireInata or 0)
    b:writeInt32(d.domainDmgReduce or 0)
    b:writeByte(d.recastTele or 0)
    b:writeByte(d.buffTarget or 0); b:writeInt32(d.buffDurMs or 0)
    b:writeInt32(d.buffHPPct or 0); b:writeInt32(d.buffMPPct or 0); b:writeInt32(d.buffCostPct or 0)
    b:writeInt32(d.buffDmgPct or 0); b:writeInt32(d.buffStatPct or 0); b:writeInt32(d.transSprite or 0)
    b:writeInt32(d.costRampPct or 0); b:writeInt32(d.costRampReset or 0)
    b:writeByte(d.comboOn or 0); b:writeInt32(d.comboSpell1 or 0); b:writeInt32(d.comboSpell2 or 0)
    b:writeInt32(d.comboSpell3 or 0); b:writeInt32(d.comboTimeMs or 0); b:writeInt32(d.comboCritPct or 0)
    b:writeInt32(d.kokChance or 0); b:writeInt32(d.kokChanceStep or 0); b:writeInt32(d.kokEAPct or 0)
    b:writeInt32(d.kokCostPct or 0); b:writeInt32(d.kokDurMs or 0); b:writeInt32(d.kokMaxStacks or 0)
    b:writeInt32(d.kokAnim or 0)
    b:writeInt32(d.mpCostPct or 0); b:writeInt32(d.vitalPct or 0)
    local combo = d.comboSpells or {}
    b:writeInt32(#combo)
    for _, s in ipairs(combo) do b:writeInt32(s) end
    b:writeInt32(d.executePct or 0)
    b:writeByte(d.isPull or 0)
    b:writeInt32(d.auraSlowPct or 0)
    b:writeInt32(d.pullTiles or 0)
    b:writeByte(d.dashTrail or 0)
    b:writeInt32(d.dashTrailMs or 0)
    b:writeInt32(d.earCost or 0)
    return d
end

function SpellEditor.new(api)
    local self = setmetatable({}, SpellEditor)
    self.api = api
    self.defs = {}
    self.selected = 1
    self.scroll = 0
    self.loaded = false
    self.dirty = false
    self.cur = {}
    self.tab = "geral"
    self.status = "Carregando catálogo..."
    return self
end

-- recebe o catálogo já parseado (o main lê o buffer 1x: alimenta SpellDB + editor)
function SpellEditor:setDefs(map)
    self.defs = map or {}
    self.loaded = true
    self:select(self.selected)
    self.status = "Catálogo carregado."
end

function SpellEditor:select(num)
    self.selected = math.max(1, math.min(MAX, num))
    self:buildUI()
end

-- valores cicláveis (com fallback ao def salvo)
local function val(self, key, field)
    if self.cur[key] ~= nil then return self.cur[key] end
    local d = self.defs[self.selected]
    return (d and d[field]) or 0
end
function SpellEditor:iconV()
    if self.fIcon then return math.max(0, W.num(self.fIcon, val(self, "icon", "icon"))) end
    return val(self, "icon", "icon")
end
function SpellEditor:castAnimV() return val(self, "castAnim", "castAnim") end
function SpellEditor:spellAnimV() return val(self, "spellAnim", "spellAnim") end
function SpellEditor:domainAnimV() return val(self, "domainAnim", "domainAnim") end
function SpellEditor:domainFinalAnimV() return val(self, "domainFinalAnim", "domainFinalAnim") end
function SpellEditor:domainTickAnimV() return val(self, "domainTickAnim", "domainTickAnim") end
function SpellEditor:kokAnimV() return val(self, "kokAnim", "kokAnim") end

-- helper de botão liga/desliga (padrão dos editores)
local function toggle(ui, x, y, w, label, cur, key, self, tip)
    local function txt() return label .. ": " .. (self.cur[key] ~= 0 and "SIM" or "não") end
    self.cur[key] = cur or 0
    return ui:button(x, y, w, 26, txt(), function(bt)
        self.cur[key] = self.cur[key] ~= 0 and 0 or 1
        bt.label = txt(); self.dirty = true
    end, tip)
end

----------------------------------------------------------------------
function SpellEditor:buildUI()
    local d = self.defs[self.selected] or { num = self.selected }
    self.cur = {
        type = d.type or 0, baseStat = d.baseStat or 0, dir = d.dir or 0, shape = d.shape or 0,
        icon = nil, castAnim = nil, spellAnim = nil, domainAnim = nil, domainFinalAnim = nil,
        domainTickAnim = nil, kokAnim = nil,
        domainPlace = d.domainPlace or 0, domainTeleMode = d.domainTeleMode or 0, domainFixed = d.domainFixed or 0,
        domainOffX = d.domainOffX or 0, domainOffY = d.domainOffY or 0,
    }
    self.dirty = false
    local x1, x2, x3 = LW + 30, LW + 470, LW + 830

    -- ---- barra comum: navegação + abas + salvar ----
    local ui = W.newManager(); self.uiCommon = ui
    ui:button(x1 + 250, 8, 34, 24, "<<", function() self:select(self.selected - 1) end, "Spell anterior")
    ui:button(x1 + 288, 8, 34, 24, ">>", function() self:select(self.selected + 1) end, "Próxima spell")
    ui:button(x3 + 112, 8, 110, 30, "SALVAR", function() self:save() end,
        "Salva a spell no servidor (persiste no banco)")
    ui:button(x3 + 232, 8, 130, 30, "Limpar", function() self:clearSpell() end,
        "Apaga a definição desta spell (vira slot vazio)")
    self.tabBtns = {}
    for i, t in ipairs(TABS) do
        self.tabBtns[t.id] = ui:button(x1 + (i - 1) * 128, 44, 120, 26, t.label, function()
            self.tab = t.id
        end, "Aba " .. t.label)
    end

    local mgr = {}
    self.uiTabs = mgr

    -- ================= aba GERAL =================
    local g = W.newManager(); mgr.geral = g
    local function num(uu, px, yy, label, v, tip, ww)
        return uu:field(px, yy, ww or 104, 24, label, v or 0, true, false, tip)
    end
    self.fName = g:field(x1, 110, 390, 26, "Nome", d.name or "", false, false,
        "Nome da técnica (aparece no jogo e nos seletores)")
    self.fDesc = g:field(x1, 160, 390, 26, "Descrição", d.desc or "", false, false,
        "Texto de ajuda mostrado ao jogador")
    self.fSound = g:field(x1, 210, 150, 24, "Som", d.sound or "", false, false,
        "Arquivo de som tocado ao lançar. Clique em ♪ para escolher da pasta de sons")
    g:button(x1 + 156, 210, 40, 24, "♪", function()
        Picker.openSounds(function(name) self.fSound.value = name; self.dirty = true end)
    end, "Escolher um som da pasta assets/sound")
    self.fSay = g:field(x1 + 204, 210, 186, 24, "Fala", d.say or "", false, false,
        "Balão de fala mostrado sobre o personagem durante o cast time")
    local y = 300
    self.fMP = num(g, x1, y, "EA", d.mpCost, "Custo FIXO de EA (chakra) para lançar")
    self.fCostPct = num(g, x1 + 122, y, "Custo % EA", d.mpCostPct,
        "Custo PERCENTUAL: soma % da sua EA MÁXIMA ao custo fixo. Ex.: 2 = +2% da EA total por cast", 90)
    self.fEAR = num(g, x1 + 244, y, "EAR", d.earCost, "Custo FIXO de EAR para lançar", 70)
    self.fLevel = num(g, x1 + 316, y, "Level", d.levelReq, "Level mínimo para usar", 60)
    self.fClass = num(g, x1, y + 34, "Classe", d.classReq, "Classe exigida (0 = qualquer uma)", 90)
    y = y + 54
    self.fAccess = num(g, x1, y, "Acesso", d.accessReq, "Nível de acesso staff exigido (0 = jogadores)")
    self.fCast = num(g, x1 + 122, y, "Cast ms", d.castTime, "Tempo de conjuração em ms (0 = instantâneo)")
    self.fCD = num(g, x1 + 244, y, "Recarga", d.cdTime, "Cooldown em ms até poder lançar de novo")
    -- consumo progressivo (curas)
    y = y + 62
    toggle(g, x1, y, 170, "Consumo prog.", (d.costRampPct or 0) > 0 and 1 or 0, "rampOn", self,
        "Consumo progressivo: cada cast dentro da janela custa +% de EA. Pensado para Cura HP/EA (spam de cura fica caro)")
    self.fRampPct = num(g, x1 + 186, y, "+% por cast", d.costRampPct,
        "Percentual somado ao custo a cada cast consecutivo. Ex.: custo 10 com 50% => 10, 15, 20...")
    self.fRampReset = num(g, x1 + 308, y, "Reset ms", d.costRampReset,
        "Tempo sem castar para o custo voltar ao normal (0 = 10000 ms)", 90)
    -- visual
    g:button(x2, 122, 26, 24, "<", function() self:cycSel("icon", -1) end, "Ícone anterior")
    g:button(x2 + 272, 122, 26, 24, ">", function() self:cycSel("icon", 1) end, "Próximo ícone")
    self.fIcon = num(g, x2 + 64, 122, "Ícone nº", d.icon, "Digite o número do ícone direto para pular a lista", 76)
    g:button(x2, 216, 26, 24, "<", function() self:cycSel("castAnim", -1) end, "Animação de conjuração anterior")
    g:button(x2 + 272, 216, 26, 24, ">", function() self:cycSel("castAnim", 1) end,
        "Animação mostrada no conjurador durante o cast")
    g:button(x2, 318, 26, 24, "<", function() self:cycSel("spellAnim", -1) end, "Animação de efeito anterior")
    g:button(x2 + 272, 318, 26, 24, ">", function() self:cycSel("spellAnim", 1) end,
        "Animação mostrada no alvo/projétil quando a técnica acerta")
    -- warp + requisitos
    self.fWMap = num(g, x3, 122, "Mapa", d.map, "Teleporte: mapa de destino (só tipo Teleporte)")
    self.fWX = num(g, x3 + 122, 122, "X", d.x, "Teleporte: coluna de destino")
    self.fWY = num(g, x3 + 244, 122, "Y", d.y, "Teleporte: linha de destino")
    g:button(x3, 178, 26, 24, "<", function() self:cyc("dir", -1, 4) end, "Direção anterior")
    g:button(x3 + 162, 178, 26, 24, ">", function() self:cyc("dir", 1, 4) end,
        "Direção que o personagem encara ao chegar no teleporte")
    self.fReqTrans = num(g, x3, 260, "Trans", d.reqTrans,
        "Exige estar na transformação Nº do catálogo p/ usar (0 = não exige)")
    self.fReqDoj = num(g, x3 + 122, 260, "Modo inato", d.reqDojutsu,
        "Exige o modo inato (catálogo legado) Nº ativo p/ usar (0 = não exige)")
    self.fReqVila = num(g, x3 + 244, 260, "Vila", d.reqVila, "Vila exigida (0 = qualquer)")
    self.fPet = num(g, x3, 314, "Especial", d.petNum,
        "Invocação: Nº do NPC invocado. Transformação/Técnica Inata SEM campos próprios: Nº do catálogo legado")

    -- ================= aba COMBATE =================
    local c = W.newManager(); mgr.combate = c
    c:button(x1, 122, 26, 24, "<", function() self:cyc("type", -1, NTYPES) end,
        "Tipo anterior — a explicação do tipo atual aparece no painel à direita")
    c:button(x1 + 272, 122, 26, 24, ">", function() self:cyc("type", 1, NTYPES) end,
        "Próximo tipo — a explicação do tipo atual aparece no painel à direita")
    c:button(x1, 180, 26, 24, "<", function() self:cyc("baseStat", -1, NSTATS) end, "Escala anterior")
    c:button(x1 + 272, 180, 26, 24, ">", function() self:cyc("baseStat", 1, NSTATS) end,
        "O que escala o Vital: atributos somam atributo÷3; HP/EA/EAR máx somam ÷10; Refinamento soma 1 por ponto. Ex.: Vital 10 + EA máx 500 = 60 de dano")
    c:button(x1, 238, 26, 24, "<", function() self:cyc("shape", -1, NSHAPES) end, "Forma anterior")
    c:button(x1 + 272, 238, 26, 24, ">", function() self:cyc("shape", 1, NSHAPES) end,
        "Geometria do efeito: Linha lança projéteis lado a lado (Reta), Cone/Círculo mudam a área (Área)")
    toggle(c, x1, 296, 120, "AoE", d.isAoE, "isAoE", self,
        "Respinga metade do dano nos alvos ao redor do ponto de impacto (raio = campo Raio). Vale p/ dano instantâneo, Reta (explode no impacto) e Alvo. O empurrão do respingo sai do impacto p/ fora")
    -- Empurra e Atrai são mutuamente exclusivos (ligar um desliga o outro)
    self.cur.isPush, self.cur.isPull = d.isPush or 0, d.isPull or 0
    local function knockTxt()
        self.bPush.label = "Empurra: " .. (self.cur.isPush ~= 0 and "SIM" or "não")
        self.bPull.label = "Atrai: " .. (self.cur.isPull ~= 0 and "SIM" or "não")
    end
    self.bPush = c:button(x1 + 130, 296, 128, 26, "", function()
        self.cur.isPush = self.cur.isPush ~= 0 and 0 or 1
        if self.cur.isPush ~= 0 then self.cur.isPull = 0 end
        knockTxt(); self.dirty = true
    end, "EMPURRA o alvo ao acertar — o campo Tiles diz quantos (0 = 1; exclusivo com Atrai). Direção: golpe à frente = direção encarada; área/respingo/alvo marcado = PARA FORA do conjurador/impacto")
    self.bPull = c:button(x1 + 266, 296, 128, 26, "", function()
        self.cur.isPull = self.cur.isPull ~= 0 and 0 or 1
        if self.cur.isPull ~= 0 then self.cur.isPush = 0 end
        knockTxt(); self.dirty = true
    end, "ATRAI o alvo em direção ao conjurador ao acertar — o campo Tiles diz quantos tiles (0 = 1; exclusivo com Empurra)")
    knockTxt()
    local cy = 366
    self.fVital = num(c, x1, cy, "Vital", d.vital, "Dano ou cura base da técnica", 90)
    self.fVitalPct = num(c, x1 + 100, cy, "Vida alvo %", d.vitalPct,
        "Dano PERCENTUAL: soma % da vida MÁXIMA do inimigo a cada acerto. Ex.: 5 = +5% do HP máx do alvo (não vale p/ o respingo AoE)", 90)
    self.fRange = num(c, x1 + 200, cy, "Alcance", d.range,
        "Alcance em tiles (Reta = distância do projétil). Cura: > 0 permite curar o ALIADO marcado (clique nele)", 84)
    self.fAoe = num(c, x1 + 294, cy, "Raio", d.aoe, "Raio do respingo AoE / meia-largura da forma Linha", 84)
    cy = cy + 54
    self.fStun = num(c, x1, cy, "Stun", d.stunDuration, "Atordoa o alvo por N ms ao acertar (0 = não)", 84)
    self.fExecPct = num(c, x1 + 94, cy, "Execução %", d.executePct,
        "EXECUÇÃO: se o alvo estiver com X% de vida ou MENOS, este golpe mata na hora (fura esquiva/bloqueio/proteção). Ex.: 10 = executa abaixo de 10% do HP máx. 0 = desligado", 90)
    self.fDur = num(c, x1 + 194, cy, "Duração", d.duration,
        "Dano/Cura: liga DoT/HoT por N ms (metade do vital por tique) — vale também p/ Reta e Alvo; Dano EA drena EA por tique. Também é a duração do domínio", 84)
    self.fInterval = num(c, x1 + 288, cy, "Intervalo", d.interval, "Intervalo entre tiques do DoT/HoT (ms)", 84)
    cy = cy + 54
    self.fProjSpeed = num(c, x1, cy, "Proj ms", d.projSpeed,
        "Velocidade do projétil (Reta): ms por tile. 0 = 90. Maior = mais lento", 84)
    self.fReqDomain = num(c, x1 + 94, cy, "Domínio", d.requireDomain,
        "Só pode ser lançada dentro do domínio Nº (0 = sem exigência)", 84)
    self.fReqInata = num(c, x1 + 188, cy, "Inata", d.requireInata,
        "Só pode ser lançada com a Técnica Inata Nº ativa (0 = sem exigência)", 84)
    cy = cy + 54
    self.fPullTiles = num(c, x1, cy, "Tiles", d.pullTiles,
        "EMPURRA/ATRAI: quantos tiles o alvo é deslocado no acerto (0 = 1, teto 12). Empurra: na direção do golpe; Atrai: em direção ao conjurador (ex.: acerta a 10 tiles com 5 → termina a 5 de você). Para em parede/entidade", 84)
    toggle(c, x1 + 188, cy, 112, "Recast TP", d.recastTele, "recastTele", self,
        "Reta: apertar de novo com o projétil em voo TELETRANSPORTA o conjurador até ele (ex.: Azul), sem custo extra")
    cy = cy + 54
    toggle(c, x1, cy, 128, "Dano ao passar", d.dashTrail, "dashTrail", self,
        "DASH: os tiles do rastro ficam ARMADOS — outro player que pisar neles dentro da janela toma o dano do dash (cada tile detona 1 vez). A anim da spell toca em cada tile percorrido (rastro)")
    self.fDashMs = num(c, x1 + 138, cy, "Rastro ms", d.dashTrailMs,
        "Por quanto tempo o rastro do dash fica armado (0 = 2000 ms)", 90)
    -- combo: lista incremental (adiciona pelo seletor, sem digitar IDs)
    toggle(c, x2, 122, 150, "Combo", d.comboOn, "comboOn", self,
        "Liga o combo: acertar TODAS as spells da lista no mesmo alvo dentro da janela faz o golpe que fecha sair crítico")
    self.fComboTime = num(c, x2, 192, "Janela ms", d.comboTimeMs,
        "Tempo máximo entre o 1º e o último acerto (0 = 4000 ms)")
    self.fComboCrit = num(c, x2 + 122, 192, "Crítico +%", d.comboCritPct,
        "Bônus de dano do golpe que fecha o combo (0 = 50, ou seja x1.5)")
    c:button(x2 + 244, 192, 74, 24, "+ Spell", function()
        if #self.comboList >= MAX_COMBO then self.status = "Combo cheio (máx " .. MAX_COMBO .. ")."; return end
        Picker.openSpells(function(spellNum)
            if spellNum and spellNum > 0 then
                for _, s in ipairs(self.comboList) do
                    if s == spellNum then return end -- sem duplicadas
                end
                self.comboList[#self.comboList + 1] = spellNum
                self.dirty = true
            end
        end)
    end, "Adiciona uma técnica ao combo escolhendo pelo NOME (sem digitar ID). Clique no [x] de uma linha p/ remover")
    -- monta a lista atual: incremental (comboSpells) ou os 3 campos legados
    self.comboList = {}
    for _, s in ipairs(d.comboSpells or {}) do self.comboList[#self.comboList + 1] = s end
    if #self.comboList == 0 then
        for _, s in ipairs({ d.comboSpell1 or 0, d.comboSpell2 or 0, d.comboSpell3 or 0 }) do
            if s > 0 then self.comboList[#self.comboList + 1] = s end
        end
    end

    -- ================= aba DOMÍNIO =================
    local dm = W.newManager(); mgr.dominio = dm
    local dy = 122
    self.fDomDur = num(dm, x1, dy, "Duração", d.domainDur,
        "IGNORADO: todo domínio dura 20 segundos FIXOS (padrão do jogo, reservado p/ features futuras). Durante um embate de domínios a expiração congela")
    self.fDomScale = num(dm, x1 + 122, dy, "Escala %", d.domainScale, "Escala da animação de permanência (100 = 1x)")
    self.fDomReduce = num(dm, x1 + 244, dy, "Dano -%", d.domainDmgReduce,
        "Domínio: redução de dano p/ quem está no mapa do domínio (campo Mapa). Dom. Simples: redução recebida contra o domínio inimigo ao PERDER o duelo de EA (0 = 45)")
    dm:button(x1 + 366, dy, 26, 24, "<", function() self:cycSel("domainAnim", -1) end, "Anim de permanência anterior")
    dm:button(x1 + 396, dy, 26, 24, ">", function() self:cycSel("domainAnim", 1) end,
        "Animação que fica em tela enquanto o domínio dura")
    self.bDomPlace = dm:button(x1, dy + 54, 150, 26,
        PLACES[self.cur.domainPlace or 0] or PLACES[0], function(bt)
        self.cur.domainPlace = ((self.cur.domainPlace or 0) + 1) % 3
        bt.label = PLACES[self.cur.domainPlace]; self.dirty = true
    end, "Onde a animação aparece: ATRÁS do dono (abaixo dele), ÁREA (por cima, centrada nele) ou SAINDO dele (por cima, elevada — impressão de sair do corpo)")
    dm:button(x1 + 168, dy + 54, 26, 24, "<", function() self:cycSel("domainFinalAnim", -1) end, "Anim final anterior")
    dm:button(x1 + 198, dy + 54, 26, 24, ">", function() self:cycSel("domainFinalAnim", 1) end,
        "Animação que assume quando a de permanência termina")
    self.bDomFollow = dm:button(x1 + 242, dy + 54, 150, 26,
        (self.cur.domainFixed ~= 0) and "Segue: NÃO (fixa)" or "Segue: SIM", function(bt)
        self.cur.domainFixed = self.cur.domainFixed ~= 0 and 0 or 1
        bt.label = self.cur.domainFixed ~= 0 and "Segue: NÃO (fixa)" or "Segue: SIM"; self.dirty = true
    end, "A animação segue o dono ao andar, ou fica fixa onde o domínio começou")
    local dy2 = dy + 124
    self.fDomStat = num(dm, x1, dy2, "Atrib +", d.domainStat, "Bônus somado a cada atributo do dono enquanto ativo")
    self.fDomDot = num(dm, x1 + 122, dy2, "Dano/tick", d.domainDot, "Dano por tique nos oponentes dentro do domínio")
    self.fDomTick = num(dm, x1 + 244, dy2, "Tick ms", d.domainTickMs, "Intervalo entre tiques de dano (ms)")
    self.fDomPct = num(dm, x1 + 366, dy2, "Magia +%", d.domainSpellPct,
        "As OUTRAS magias do dono causam +% de dano enquanto o domínio está ativo")
    local dy3 = dy2 + 54
    self.fDomScript = num(dm, x1, dy3, "Script", d.domainScript, "Id de script Go p/ efeitos únicos (0 = nenhum)")
    self.bDomTele = dm:button(x1 + 122, dy3, 190, 26,
        TELE_MODES[self.cur.domainTeleMode] or "?", function(bt)
        self.cur.domainTeleMode = (self.cur.domainTeleMode + 1) % 3
        bt.label = TELE_MODES[self.cur.domainTeleMode] or "?"; self.dirty = true
    end, "Teleporte do domínio (usa Mapa/X/Y da aba Geral): antes ou depois da animação")
    dm:button(x1 + 324, dy3, 26, 24, "<", function() self:cycSel("domainTickAnim", -1) end, "Anim de tique anterior")
    dm:button(x1 + 354, dy3, 26, 24, ">", function() self:cycSel("domainTickAnim", 1) end,
        "Animação tocada a cada tique de dano")
    dm:button(x1 + 392, dy3, 26, 24, "<", function() self.cur.domainOffX = self.cur.domainOffX - 2; self.dirty = true end, "Anim 2px p/ esquerda")
    dm:button(x1 + 422, dy3, 26, 24, ">", function() self.cur.domainOffX = self.cur.domainOffX + 2; self.dirty = true end, "Anim 2px p/ direita")
    dm:button(x1 + 452, dy3, 26, 24, "^", function() self.cur.domainOffY = self.cur.domainOffY - 2; self.dirty = true end, "Anim 2px p/ cima")
    dm:button(x1 + 482, dy3, 26, 24, "v", function() self.cur.domainOffY = self.cur.domainOffY + 2; self.dirty = true end, "Anim 2px p/ baixo")

    -- ================= aba BUFF & TRANS =================
    local bf = W.newManager(); mgr.buff = bf
    toggle(bf, x1, 122, 190, "Alvo: inimigo", d.buffTarget, "buffTarget", self,
        "NÃO = buff em si mesmo. SIM = debuff no inimigo à frente (dentro do Alcance). Para enfraquecer, use percentuais NEGATIVOS")
    self.fBuffDur = num(bf, x1 + 210, 122, "Duração ms", d.buffDurMs,
        "Quanto tempo o buff/debuff/transformação dura (0 = 10000 ms)")
    local by = 192
    self.fBuffHP = num(bf, x1, by, "HP máx %", d.buffHPPct,
        "Muda o HP máximo do alvo em % enquanto durar. Ex.: 50 = +50%; -30 = -30%")
    self.fBuffMP = num(bf, x1 + 122, by, "EA máx %", d.buffMPPct,
        "Muda a EA máxima do alvo em % enquanto durar")
    self.fBuffCost = num(bf, x1 + 244, by, "Custo EA %", d.buffCostPct,
        "Muda o custo de EA das spells do alvo. -70 = as técnicas dele gastam 70% MENOS")
    by = by + 54
    self.fBuffDmg = num(bf, x1, by, "Dano %", d.buffDmgPct,
        "Muda o dano causado pelo alvo em % (melee e técnicas). Debuff em NPC usa só este campo")
    self.fBuffStat = num(bf, x1 + 122, by, "Atributos %", d.buffStatPct,
        "Muda os 5 atributos (For/End/Int/Agi/Von) do alvo em %")
    self.fAuraSlow = num(bf, x1 + 244, by, "Mugen: lentidão %", d.auraSlowPct,
        "AURA MUGEN: enquanto o buff durar, players inimigos dentro do raio (campo Raio da aba Combate) a partir do portador andam X% mais devagar. Use com Alvo: em si + Duração ms. Ex.: 60 = -60% de velocidade", 120)
    -- transformação
    self.fTransSprite = num(bf, x2, 122, "Sprite", d.transSprite,
        "Transformação: sprite do personagem enquanto durar (assets/characters/N). 0 = mantém o atual")

    -- ================= aba KOKUSEN =================
    local kk = W.newManager(); mgr.kokusen = kk
    local ky = 122
    self.fKokChance = num(kk, x1, ky, "Chance 1/N", d.kokChance,
        "Chance do acerto verdadeiro: 1 em N por cast. Ex.: 5 = em média 1 a cada 5 casts (0 = 5)")
    self.fKokStep = num(kk, x1 + 122, ky, "Passo", d.kokChanceStep,
        "Quanto o N diminui por acerto acumulado (a chance MELHORA). Ex.: N=5 e passo 1: 1/5, 1/4, 1/3... (0 = 1)")
    self.fKokMax = num(kk, x1 + 244, ky, "Máx acúm.", d.kokMaxStacks,
        "Teto de acúmulos do buff (0 = sem limite)")
    ky = ky + 54
    self.fKokEA = num(kk, x1, ky, "EA máx +%", d.kokEAPct,
        "Cada acerto soma +% de EA máxima. Ex.: 20 = EA vai a 120% no 1º acerto, 140% no 2º... (0 = 20)")
    self.fKokCost = num(kk, x1 + 122, ky, "Custo -%", d.kokCostPct,
        "Cada acerto reduz o custo de EA de TODAS as spells em % (acumulativo). Ex.: 5")
    self.fKokDur = num(kk, x1 + 244, ky, "Duração ms", d.kokDurMs,
        "Validade do buff acumulado; renovada a cada acerto (0 = dura até morrer/sair)")
    ky = ky + 54
    kk:button(x1, ky, 26, 24, "<", function() self:cycSel("kokAnim", -1) end, "Animação anterior")
    kk:button(x1 + 152, ky, 26, 24, ">", function() self:cycSel("kokAnim", 1) end,
        "Animação extra tocada no personagem quando o acerto verdadeiro acontece")
end

function SpellEditor:cyc(key, dd, mod)
    self.cur[key] = ((self.cur[key] or 0) + dd) % mod; self.dirty = true
end
function SpellEditor:cycSel(key, dd)
    local cur
    if key == "icon" then cur = self:iconV()
    elseif key == "castAnim" then cur = self:castAnimV()
    elseif key == "domainAnim" then cur = self:domainAnimV()
    elseif key == "domainFinalAnim" then cur = self:domainFinalAnimV()
    elseif key == "domainTickAnim" then cur = self:domainTickAnimV()
    elseif key == "kokAnim" then cur = self:kokAnimV()
    else cur = self:spellAnimV() end
    self.cur[key] = math.max(0, cur + dd)
    if key == "icon" and self.fIcon then self.fIcon.value = tostring(self.cur[key]) end
    self.dirty = true
end

function SpellEditor:gather()
    return {
        num = self.selected, name = self.fName.value, desc = self.fDesc.value, sound = self.fSound.value,
        type = self.cur.type, mpCost = W.num(self.fMP, 0), earCost = W.num(self.fEAR, 0),
        levelReq = W.num(self.fLevel, 0),
        classReq = W.num(self.fClass, 0), castTime = W.num(self.fCast, 0), cdTime = W.num(self.fCD, 0),
        icon = self:iconV(), map = W.num(self.fWMap, 0), x = W.num(self.fWX, 0), y = W.num(self.fWY, 0),
        dir = self.cur.dir, vital = W.num(self.fVital, 0), duration = W.num(self.fDur, 0), interval = W.num(self.fInterval, 0),
        range = W.num(self.fRange, 0), isAoE = self.cur.isAoE, aoe = W.num(self.fAoe, 0),
        castAnim = self:castAnimV(), spellAnim = self:spellAnimV(), stunDuration = W.num(self.fStun, 0),
        accessReq = W.num(self.fAccess, 0), baseStat = self.cur.baseStat, reqTrans = W.num(self.fReqTrans, 0),
        reqDojutsu = W.num(self.fReqDoj, 0), reqVila = W.num(self.fReqVila, 0), isPush = self.cur.isPush,
        petNum = W.num(self.fPet, 0),
        domainAnim = self:domainAnimV(), domainDur = W.num(self.fDomDur, 0), domainPlace = self.cur.domainPlace,
        domainOffX = self.cur.domainOffX, domainOffY = self.cur.domainOffY, domainScale = W.num(self.fDomScale, 0),
        domainStat = W.num(self.fDomStat, 0), domainDot = W.num(self.fDomDot, 0), domainTickMs = W.num(self.fDomTick, 0),
        domainSpellPct = W.num(self.fDomPct, 0), domainScript = W.num(self.fDomScript, 0), domainTeleMode = self.cur.domainTeleMode,
        domainFinalAnim = self:domainFinalAnimV(),
        domainFixed = self.cur.domainFixed, domainTickAnim = self:domainTickAnimV(),
        say = self.fSay.value,
        projSpeed = W.num(self.fProjSpeed, 0), shape = self.cur.shape, requireDomain = W.num(self.fReqDomain, 0),
        requireInata = W.num(self.fReqInata, 0),
        domainDmgReduce = W.num(self.fDomReduce, 0),
        recastTele = self.cur.recastTele,
        buffTarget = self.cur.buffTarget, buffDurMs = W.num(self.fBuffDur, 0),
        buffHPPct = W.num(self.fBuffHP, 0), buffMPPct = W.num(self.fBuffMP, 0),
        buffCostPct = W.num(self.fBuffCost, 0), buffDmgPct = W.num(self.fBuffDmg, 0),
        buffStatPct = W.num(self.fBuffStat, 0), transSprite = W.num(self.fTransSprite, 0),
        costRampPct = self.cur.rampOn ~= 0 and W.num(self.fRampPct, 0) or 0,
        costRampReset = W.num(self.fRampReset, 0),
        mpCostPct = W.num(self.fCostPct, 0), vitalPct = W.num(self.fVitalPct, 0),
        comboOn = self.cur.comboOn,
        -- lista incremental + espelho nos 3 campos legados (compat)
        comboSpells = { unpack(self.comboList) },
        comboSpell1 = self.comboList[1] or 0, comboSpell2 = self.comboList[2] or 0,
        comboSpell3 = self.comboList[3] or 0,
        comboTimeMs = W.num(self.fComboTime, 0),
        comboCritPct = W.num(self.fComboCrit, 0),
        kokChance = W.num(self.fKokChance, 0), kokChanceStep = W.num(self.fKokStep, 0),
        kokEAPct = W.num(self.fKokEA, 0), kokCostPct = W.num(self.fKokCost, 0),
        kokDurMs = W.num(self.fKokDur, 0), kokMaxStacks = W.num(self.fKokMax, 0),
        kokAnim = self:kokAnimV(),
        executePct = W.num(self.fExecPct, 0),
        isPull = self.cur.isPull,
        auraSlowPct = W.num(self.fAuraSlow, 0),
        pullTiles = W.num(self.fPullTiles, 0),
        dashTrail = self.cur.dashTrail, dashTrailMs = W.num(self.fDashMs, 0),
    }
end

function SpellEditor:save()
    local d = self:gather()
    self.defs[self.selected] = d
    self.api.saveSpell(d)
    self.dirty = false
    self.status = ("Spell %d (%s) salva!"):format(d.num, d.name)
end

function SpellEditor:clearSpell()
    self.defs[self.selected] = { num = self.selected, name = "" }
    self.api.saveSpell({ num = self.selected, name = "" })
    self:buildUI()
    self.status = ("Spell %d limpa."):format(self.selected)
end

----------------------------------------------------------------------
function SpellEditor:inList(mx) return mx < LW end

function SpellEditor:activeUI() return self.uiTabs and self.uiTabs[self.tab] end

function SpellEditor:mousepressed(mx, my, btn)
    if self:inList(mx) then
        if btn == 1 and my >= 40 then
            local idx = math.floor((my - 40 + self.scroll) / ROW) + 1
            if idx >= 1 and idx <= MAX then self:select(idx) end
        end
        return
    end
    -- arrastar a anim de permanência no frame view (só na aba Domínio)
    local b = self.fvBox
    if btn == 1 and self.tab == "dominio" and b and mx >= b.x and mx < b.x + b.w and my >= b.y and my < b.y + b.h then
        self.fvDrag = true
        return
    end
    -- [x] das linhas do combo (aba Combate)
    if btn == 1 and self.tab == "combate" then
        for i, r in ipairs(self.comboRects or {}) do
            if mx >= r.x and mx < r.x + r.w and my >= r.y and my < r.y + r.h then
                table.remove(self.comboList, i)
                self.dirty = true
                return
            end
        end
    end
    -- clique limpa o foco de TODOS os managers (evita digitação em campo escondido)
    if self.uiCommon then self.uiCommon.focus = nil end
    for _, m in pairs(self.uiTabs or {}) do m.focus = nil end
    if self.uiCommon and self.uiCommon:mousepressed(mx, my, btn) then return end
    local ui = self:activeUI()
    if ui then ui:mousepressed(mx, my, btn) end
end

function SpellEditor:mousemoved(_, _, dx, dy)
    if self.fvDrag then
        self.cur.domainOffX = (self.cur.domainOffX or 0) + (dx or 0)
        self.cur.domainOffY = (self.cur.domainOffY or 0) + (dy or 0)
        self.dirty = true
    end
end

function SpellEditor:mousereleased(_, _, btn)
    if btn == 1 then self.fvDrag = false end
end

function SpellEditor:wheelmoved(_, dy)
    local mx = love.mouse.getX()
    if self:inList(mx) then
        local _, h = love.graphics.getDimensions()
        local maxScroll = math.max(0, MAX * ROW - (h - 40))
        self.scroll = math.max(0, math.min(self.scroll - dy * ROW * 3, maxScroll))
    end
end

function SpellEditor:focusedUI()
    if self.uiCommon and self.uiCommon.focus then return self.uiCommon end
    local ui = self:activeUI()
    if ui and ui.focus then return ui end
    return nil
end

function SpellEditor:textinput(t)
    local ui = self:focusedUI()
    if ui then ui:textinput(t); self.dirty = true end
end

function SpellEditor:keypressed(key)
    local ui = self:focusedUI()
    if ui then
        ui:keypressed(key)
        if key == "backspace" then self.dirty = true end
    end
end

----------------------------------------------------------------------
local function label(txt, x, y, r, g, bl)
    love.graphics.setColor(r or 0.7, g or 0.7, bl or 0.8)
    love.graphics.print(txt, x, y)
    love.graphics.setColor(1, 1, 1)
end

local function panel(x, y, ww, hh, title)
    love.graphics.setColor(0.095, 0.09, 0.13, 0.95)
    love.graphics.rectangle("fill", x - 12, y - 22, ww, hh, 5, 5)
    love.graphics.setColor(0.22, 0.22, 0.32)
    love.graphics.rectangle("line", x - 12, y - 22, ww, hh, 5, 5)
    label(title, x, y - 16, 0.72, 0.82, 1)
end

function SpellEditor:draw()
    local w, h = love.graphics.getDimensions()
    love.graphics.clear(0.08, 0.07, 0.11)

    love.graphics.setColor(0.11, 0.1, 0.15)
    love.graphics.rectangle("fill", 0, 0, LW, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Técnicas Inatas", 10, 12)
    love.graphics.setScissor(0, 40, LW, h - 40)
    for i = 1, MAX do
        local ry = 40 + (i - 1) * ROW - self.scroll
        if ry > -ROW and ry < h then
            if i == self.selected then
                love.graphics.setColor(0.35, 0.25, 0.7); love.graphics.rectangle("fill", 0, ry, LW, ROW)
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

    local x1, x2, x3 = LW + 30, LW + 470, LW + 830
    local tname = TYPES[self.cur.type] or "?"
    love.graphics.print(("EDITOR DE TÉCNICA INATA  —  #%d  [%s]"):format(self.selected, tname), x1, 12)
    if self.dirty then label("* nao salvo", x1 + 420, 12, 1, 0.7, 0.3) end
    local t = love.timer.getTime()

    -- realce da aba ativa
    for id, bt in pairs(self.tabBtns or {}) do bt.active = (id == self.tab) end

    if self.tab == "geral" then
        panel(x1, 96, 420, 170, "Identificação")
        panel(x1, 286, 420, 190, "Custos e tempo")
        panel(x2, 96, 330, 300, "Visual")
        panel(x3, 96, 390, 280, "Warp e requisitos")
        label("Ícone", x2 + 36, 116)
        if self:iconV() > 0 then SpellGfx.draw(self:iconV(), x2 + 214, 118, 28) end
        label("Cast", x2 + 36, 210); label(Anim.name(self:castAnimV()), x2 + 86, 220, 0.8, 1, 0.8)
        love.graphics.setColor(0.3, 0.3, 0.45); love.graphics.rectangle("line", x2 + 122, 244, 58, 58); love.graphics.setColor(1, 1, 1)
        if self:castAnimV() > 0 then Anim.draw(self:castAnimV(), x2 + 151, 273, t, 0.7) end
        label("Spell", x2 + 36, 312); label(Anim.name(self:spellAnimV()), x2 + 86, 322, 0.8, 1, 0.8)
        love.graphics.setColor(0.3, 0.3, 0.45); love.graphics.rectangle("line", x2 + 190, 300, 58, 58); love.graphics.setColor(1, 1, 1)
        if self:spellAnimV() > 0 then Anim.draw(self:spellAnimV(), x2 + 219, 329, t, 0.7) end
        label("Direção", x3 + 36, 172); label(DIRS[self.cur.dir] or "?", x3 + 76, 182, 0.8, 0.8, 1)
        label("Warp/Direção valem p/ Teleporte e teleporte do Domínio", x3, 214, 0.55, 0.55, 0.7)
    elseif self.tab == "combate" then
        panel(x1, 96, 420, 480, "Efeito e alcance")
        local rows = #self.comboList
        panel(x2, 96, 330, 200 + math.max(1, rows) * 22, "Combo (crítico ao fechar)")
        label("Tipo", x1 + 36, 116); label(tname, x1 + 82, 126, 0.7, 0.9, 1)
        label("Stat base", x1 + 36, 174); label(STATS[self.cur.baseStat] or "?", x1 + 112, 184, 0.7, 0.9, 1)
        label("Forma", x1 + 36, 232); label(SHAPES[self.cur.shape] or "?", x1 + 96, 242, 0.7, 0.9, 1)
        -- lista incremental do combo: nome + [x] p/ remover
        self.comboRects = {}
        local ly = 236
        if rows == 0 then
            label("(vazio — use \"+ Spell\" p/ adicionar)", x2, ly, 0.55, 0.55, 0.7)
        end
        for i, spellNum in ipairs(self.comboList) do
            local ry = ly + (i - 1) * 22
            label(("%d. %s (#%d)"):format(i, SpellDB.name(spellNum), spellNum), x2, ry, 0.85, 0.9, 1)
            love.graphics.setColor(0.75, 0.3, 0.3)
            love.graphics.rectangle("line", x2 + 282, ry, 20, 18, 3, 3)
            love.graphics.print("x", x2 + 288, ry + 1)
            love.graphics.setColor(1, 1, 1)
            self.comboRects[i] = { x = x2 + 282, y = ry, w = 20, h = 18 }
        end
        label("Acertar TODAS no mesmo alvo dentro da janela", x2, ly + math.max(1, rows) * 22 + 6, 0.55, 0.55, 0.7)
        label("dá o crítico no golpe que fecha.", x2, ly + math.max(1, rows) * 22 + 22, 0.55, 0.55, 0.7)
        -- painel de ajuda do TIPO atual (muda junto com o seletor de tipo)
        local hy = math.min(96 + 200 + math.max(1, rows) * 22 + 40, 620)
        panel(x2, hy, 330, 170, "O que o tipo \"" .. tname .. "\" faz")
        love.graphics.setColor(0.78, 0.82, 0.95)
        love.graphics.printf(TYPE_DESC[self.cur.type] or "", x2, hy + 2, 306)
        love.graphics.setColor(1, 1, 1)
    elseif self.tab == "dominio" then
        local domActive = (self.cur.type == 9)
        local inataVisual = (self.cur.type == 12)
        panel(x1, 96, 1188, 300, "Domínio")
        local msg = "(tipo atual não é Domínio — campos ignorados)"
        if domActive then msg = "ATIVO para este tipo"
        elseif inataVisual then msg = "Técnica Inata usa Anim/Local/Offset/Escala/Duração como visual persistente" end
        label(msg, x1 + 86, 80, (domActive or inataVisual) and 0.8 or 0.5, 0.7, (domActive or inataVisual) and 1 or 0.6)
        label("Perm: " .. Anim.name(self:domainAnimV()), x1 + 430, 104, 0.8, 1, 0.8)
        label("Final: " .. Anim.name(self:domainFinalAnimV()), x1 + 168, 160, 0.8, 1, 0.8)
        label("Tick: " .. Anim.name(self:domainTickAnimV()), x1 + 324, 284, 0.8, 1, 0.8)
        label(("Offset %d,%d"):format(self.cur.domainOffX, self.cur.domainOffY), x1 + 512, 284, 0.7, 0.8, 0.9)
        -- frame view: posiciona a anim de permanência relativa ao personagem (arraste)
        local fvx, fvy, fvw, fvh = x3, 420, 330, 166
        self.fvBox = { x = fvx, y = fvy, w = fvw, h = fvh }
        love.graphics.setColor(0.12, 0.12, 0.18); love.graphics.rectangle("fill", fvx, fvy, fvw, fvh)
        label("Frame view (arraste p/ posicionar a anim)", fvx + 6, fvy - 16, 0.7, 0.7, 0.85)
        local cx, cy = fvx + fvw / 2, fvy + fvh * 0.66
        local dscale = (W.num(self.fDomScale, 100) > 0 and W.num(self.fDomScale, 100) or 100) / 100
        local da = self:domainAnimV()
        love.graphics.setScissor(fvx, fvy, fvw, fvh)
        if da > 0 and Anim.exists(da) then
            -- Local "saindo": mesma elevação de 1 tile (32px) usada no jogo
            local lift = (self.cur.domainPlace == 2) and 32 or 0
            Anim.draw(da, cx + self.cur.domainOffX, cy + self.cur.domainOffY - lift, t, dscale)
        end
        love.graphics.setColor(0.3, 0.7, 1, 0.85); love.graphics.rectangle("fill", cx - 11, cy - 38, 22, 38)
        love.graphics.setColor(1, 1, 1)
        love.graphics.setScissor()
        love.graphics.setColor(self.fvDrag and 1 or 0.4, 0.7, 1, 0.9); love.graphics.rectangle("line", fvx, fvy, fvw, fvh)
        love.graphics.setColor(1, 1, 1)
        label(("escala %d%%  %s"):format(
            W.num(self.fDomScale, 100), TELE_MODES[self.cur.domainTeleMode] or ""), fvx, fvy + fvh + 4, 0.7, 0.8, 0.9)
    elseif self.tab == "buff" then
        local ok = self.cur.type == 12 or self.cur.type == 11
        panel(x1, 96, 420, 280, "Buff / Debuff (Técnica Inata)")
        panel(x2, 96, 330, 170, "Transformação")
        label(ok and "Valem p/ os tipos Técnica Inata e Transformação"
            or "(use com o tipo Técnica Inata ou Transformação)", x1, 80, 0.55, 0.7, ok and 0.9 or 0.6)
        label("Percentuais com sinal: + fortalece, - enfraquece.", x1, 342, 0.55, 0.55, 0.7)
        label("Sprite trocado durante a transformação;", x2, 170, 0.55, 0.55, 0.7)
        label("os % da esquerda valem enquanto durar.", x2, 186, 0.55, 0.55, 0.7)
        label("Re-cast da transformação desativa na hora.", x2, 202, 0.55, 0.55, 0.7)
    elseif self.tab == "kokusen" then
        local ok = self.cur.type == 13
        panel(x1, 96, 420, 300, "Kokusen (acerto verdadeiro)")
        label(ok and "ATIVO para este tipo" or "(mude o Tipo p/ Kokusen na aba Combate)",
            x1, 80, ok and 0.8 or 0.5, 0.7, ok and 1 or 0.6)
        label("Anim do acerto: " .. Anim.name(self:kokAnimV()), x1 + 34, 236, 0.8, 1, 0.8)
        label("Dano normal em todo cast (campo Vital, aba Combate).", x1, 320, 0.55, 0.55, 0.7)
        label("No acerto verdadeiro: buff acumulativo de EA e a", x1, 336, 0.55, 0.55, 0.7)
        label("chance do próximo melhora. Morte zera os acúmulos.", x1, 352, 0.55, 0.55, 0.7)
    end

    self.uiCommon:draw()
    local ui = self:activeUI()
    if ui then ui:draw() end

    love.graphics.setColor(0.7, 1, 0.7); love.graphics.print(self.status, x1, h - 26)
    label("Mouse em cima de um campo mostra a ajuda de cada opção  |  INSERT/ESC volta", x1, h - 46, 0.6, 0.6, 0.75)
    love.graphics.setColor(1, 1, 1)
    Picker.draw() -- seletor de spell (combo) por cima do editor
end

return SpellEditor
