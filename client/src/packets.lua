-- IDs de pacote (devem bater com protocol.go).
return {
    -- versão de protocolo (enviada em C_HELLO/C_LOGIN/C_NEW_ACCOUNT)
    PROTOCOL_VERSION = 10,
    -- Cliente -> Servidor
    C_HELLO       = 1,  -- [string nome][int32 sprite]
    C_REQUEST_MAP = 2,
    C_SAVE_MAP    = 3,
    C_WARP_MAP    = 4,
    C_MOVE        = 5,  -- [byte dir]
    C_DIR         = 6,  -- [byte dir]
    C_NEW_ACCOUNT = 7,  -- [login][senha][senhaSecreta]
    C_LOGIN       = 8,  -- [login][senha]
    C_ADD_CHAR    = 9,  -- [nome][byte sexo][int32 classe][int32 sprite][byte vila]
    C_USE_CHAR    = 10,
    C_ATTACK       = 11,
    C_REQUEST_NPCS = 12,
    C_SAVE_NPC     = 13,
    C_REQUEST_ITEMS = 14,
    C_SAVE_ITEM    = 15,
    C_DROP_ITEM    = 16, -- [int32 slot][int32 qtd]
    C_USE_ITEM     = 17, -- [int32 slot]
    C_EQUIP        = 18, -- [int32 slot]
    C_UNEQUIP      = 19, -- [byte eqSlot] (0=Weapon 1=Armor 2=Helmet 3=Shield)
    C_USE_STAT_POINT = 20, -- [byte statNum]
    C_MOVE_INV     = 21, -- [int32 from][int32 to] (drag entre slots)
    C_REQUEST_SPELLS = 22, -- abre editor de spell
    C_SAVE_SPELL   = 23, -- salva uma definição de spell
    C_CAST_SPELL   = 24, -- lança a spell aprendida [int32 slot]
    C_REQUEST_ANIMS = 25, -- abre editor de animação
    C_SAVE_ANIM    = 26, -- salva uma definição de animação
    C_REQUEST_SHOPS = 27, -- abre editor de loja
    C_SAVE_SHOP    = 28, -- salva uma definição de loja
    C_INTERACT     = 29, -- interage com NPC à frente (abre loja)
    C_BUY_ITEM     = 30, -- compra trade da loja [int32 tradeSlot]
    C_SELL_ITEM    = 31, -- vende item do inventário [int32 invSlot]
    C_CLOSE_SHOP   = 32, -- fecha a loja
    C_DEPOSIT_ITEM   = 33, -- deposita no banco [int32 invSlot][int32 amount]
    C_WITHDRAW_ITEM  = 34, -- retira do banco [int32 bankSlot][int32 amount]
    C_CHANGE_BANK_SLOTS = 35, -- troca/move slot do banco [int32 old][int32 new]
    C_CLOSE_BANK     = 36, -- fecha o banco
    C_CHAT           = 37, -- [byte canal][string msg]
    C_PARTY_INVITE   = 38, -- [int32 targetIdx]
    C_PARTY_ACCEPT   = 39,
    C_PARTY_DECLINE  = 40,
    C_PARTY_LEAVE    = 41,
    C_TRADE_REQUEST  = 42, -- [int32 targetIdx]
    C_TRADE_ACCEPT   = 43,
    C_TRADE_ADD      = 44, -- [int32 invSlot][int32 amount]
    C_TRADE_REMOVE   = 45, -- [int32 offerSlot]
    C_TRADE_CONFIRM  = 46,
    C_TRADE_CANCEL   = 47,
    C_REQUEST_SPRITES = 48, -- abre editor de sprite (pede defs)
    C_SAVE_SPRITE     = 49, -- salva/limpa a def visual de um sprite
    C_SET_SPRITE      = 50, -- troca a sprite do próprio player [int32 sprite]
    C_ADMIN           = 51, -- comando admin [byte ação][int32 alvo][int32 valor][string txt]
    C_REQUEST_TOPS    = 52, -- pede o ranking [byte tipo]
    C_TOGGLE_PK       = 53, -- liga/desliga modo PK
    C_REQUEST_QUESTS  = 54, -- abre editor de quest (pede catálogo)
    C_SAVE_QUEST      = 55, -- salva uma definição de quest
    C_QUEST_ACCEPT    = 56, -- aceita a quest oferecida [int32 num]
    C_REQUEST_TRANSFORMS = 57, -- pede catálogo de transformações
    C_SAVE_TRANSFORM     = 58, -- salva def de transformação
    C_TRANSFORM          = 59, -- ativa/desativa transformação [int32 num]
    C_REQUEST_SUMMONS    = 60, -- pede catálogo de invocações
    C_SAVE_SUMMON        = 61, -- salva def de invocação
    C_SUMMON             = 62, -- invoca/dispensa pet [int32 num]
    C_REQUEST_RESOURCES  = 63, -- pede catálogo de recursos (editor)
    C_SAVE_RESOURCE      = 64, -- salva def de recurso
    C_REQUEST_CRAFTS     = 65, -- pede catálogo de receitas (janela/editor)
    C_SAVE_CRAFT         = 66, -- salva def de receita
    C_CRAFT              = 67, -- craftar uma receita [int32 num]
    C_DOJUTSU            = 68, -- ativa/desativa dojutsu [int32 num]
    C_FRIEND             = 69, -- amigos [byte ação][string nome] (0=add 1=remove 2=lista)
    C_PRIVATE_MSG        = 70, -- sussurro [string alvo][string msg]
    C_IGNORE             = 71, -- ignorados [byte ação][string nome] (0=add 1=remove)
    C_HOTBAR_CHANGE      = 72, -- atribui slot do hotbar [int32 slot][byte tipo][int32 num]
    C_HOTBAR_USE         = 73, -- aciona slot do hotbar [int32 slot]
    C_ORG                = 74, -- org [byte ação][string nome] (0=sair 1=convidar 2=aceitar)
    C_REQUEST_CLASSES    = 75, -- pede o catálogo de classes (abre editor)
    C_SAVE_CLASS         = 76, -- salva uma definição de classe
    C_DUEL               = 77, -- duelo [byte ação][int32 alvoIdx] (0=desafiar 1=aceitar 2=recusar)
    C_REQUEST_DOJUTSUS   = 78, -- pede o catálogo de dojutsus (abre editor)
    C_SAVE_DOJUTSU       = 79, -- salva uma definição de dojutsu
    C_REQUEST_PASSIVES   = 80, -- pede catálogo/estado da árvore de passivas
    C_SAVE_PASSIVE       = 81, -- salva definição de passiva
    C_ALLOC_PASSIVE      = 82, -- aloca ponto [passiveNum][spellNum]
    C_RESET_PASSIVES     = 83, -- limpa a árvore e reembolsa os pontos
    C_REQUEST_WEATHERS   = 84, -- pede o catálogo de climas customizados
    C_SAVE_WEATHER       = 85, -- salva uma definição de clima (editor)
    C_TARGET             = 86, -- alvo explícito [int32 idx] (>0=player, <0=NPC no slot -idx, 0=limpar)
    C_REQUEST_CLANS      = 87, -- pede o catálogo de clãs (abre editor)
    C_SAVE_CLAN          = 88, -- salva uma definição de clã (editor)
    -- ações de C_ADMIN
    ADM_SET_ACCESS = 0, ADM_SET_RANK = 1, ADM_SET_VILA = 2, ADM_SET_ELEMENT = 3,
    ADM_KICK = 4, ADM_SPAWN_ITEM = 5, ADM_SET_VIP = 6, ADM_WARP_ME_TO = 7,
    ADM_GOD = 8, ADM_INVIS = 9, ADM_SET_ORG = 10,
    -- Servidor -> Cliente
    S_HELLO_OK    = 1,  -- [int32 seuIndex]
    S_MAP_DATA    = 2,
    S_MAP_SAVED   = 3,
    S_ALERT       = 4,
    S_PLAYER_DATA = 5,  -- idx, nome, sprite, map, x, y, dir
    S_PLAYER_MOVE = 6,  -- idx, x, y, dir
    S_PLAYER_DIR  = 7,  -- idx, dir
    S_PLAYER_LEFT = 8,  -- idx
    S_PLAYER_XY   = 9,  -- x, y, dir (sua posição autoritativa)
    S_NEW_CHAR    = 10, -- [int32 nClasses][string nome]...
    S_LOGIN_OK    = 11,
    S_VITALS      = 12, -- hp, maxHp, mp, maxMp, level, exp, nextExp
    S_NPC_DATA    = 13, -- n + n*(slot,sprite,nome,x,y,dir,hp,maxHp)
    S_NPC_MOVE    = 14, -- slot, x, y, dir
    S_NPC_VITALS  = 15, -- slot, hp, maxHp
    S_NPC_DEAD    = 16, -- slot
    S_ATTACK      = 17, -- tipo(0=player,1=npc), idx
    S_PLAYER_VITALS = 18, -- idx, hp, maxHp
    S_ACTION_MSG  = 19, -- txt, x, y, cor
    S_NPC_DEFS    = 20, -- catálogo de NPCs p/ o editor
    S_ITEM_DEFS   = 21, -- catálogo de itens p/ o editor
    S_INVENTORY   = 22, -- inventário completo
    S_INV_SLOT    = 23, -- update de 1 slot
    S_MAP_ITEMS   = 24, -- itens no chão do mapa
    S_MAP_ITEM_SPAWN = 25, -- 1 item apareceu no chão
    S_MAP_ITEM_REMOVE = 26, -- item sumiu do chão
    S_WORN_EQ     = 27, -- [int32 armor][int32 weapon][int32 helmet][int32 shield]
    S_MAP_WORN_EQ = 28, -- [int32 idx][int32 armor][int32 weapon][int32 helmet][int32 shield]
    S_STATS       = 29, -- [int32 str][int32 end][int32 int][int32 agi][int32 will][int32 points]
    S_SPELL_DEFS  = 30, -- catálogo de spells p/ o editor
    S_SPELLS      = 31, -- spells aprendidas (hotbar)
    S_SPELL_CAST  = 32, -- efeito de spell [caster][num][x][y][type][spellAnim][castAnim]
    S_ANIM_DEFS   = 33, -- catálogo de animações
    S_SHOP_DEFS   = 34, -- catálogo de lojas (editor)
    S_OPEN_SHOP   = 35, -- abre a loja
    S_CLOSE_SHOP  = 36, -- fecha a loja
    S_BANK         = 37, -- conteúdo do banco
    S_CLOSE_BANK   = 38, -- fecha o banco
    S_CHAT         = 39, -- [byte canal][string nome][string msg]
    S_PARTY        = 40, -- [int32 n] + n*[idx,nome,hp,maxHp,level]
    S_PARTY_INVITE = 41, -- [int32 fromIdx][string fromName]
    S_PARTY_CLEAR  = 42, -- saiu/desfez o grupo
    S_TRADE_REQUEST = 43, -- [int32 fromIdx][string fromName]
    S_TRADE_OPEN   = 44, -- [string parceiro]
    S_TRADE_UPDATE = 45, -- ofertas + estados de confirmação
    S_TRADE_CLOSE  = 46, -- fecha a troca
    S_SPRITE_DEFS  = 47, -- catálogo de defs visuais de sprite (grade/escala)
    S_DOMAIN_START = 48, -- domínio ativo [caster][anim][place][offX][offY][scale][durMs]
    S_DOMAIN_END   = 49, -- domínio acabou [caster]
    S_SAY          = 50, -- balão de fala [idx][string texto][int32 durMs]
    S_ANIM_ON_ENTITY = 51, -- anim presa a uma entidade (segue ela) [idx][anim]
    S_CHAR_INFO    = 52, -- ficha NIP do próprio player
    S_TOPS         = 53, -- ranking [tipo][n] + n*[nome][level][vila][rank]
    S_QUEST_DEFS   = 54, -- catálogo de quests p/ o editor/log
    S_QUEST_LOG    = 55, -- quests do player [n] + n*[num][done][5x progresso]
    S_QUEST_OFFER  = 56, -- NPC oferecendo uma quest [num][nome][desc][offerMsg]
    S_TRANSFORM_DEFS = 57, -- catálogo de transformações
    S_SUMMON_DEFS    = 58, -- catálogo de invocações
    S_PROJECTILE     = 59, -- projétil lançado [id][ownerIdx][spellNum][startX][startY][dir][range][speedMs][anim]
    S_PROJECTILE_END = 60, -- projétil terminou [id][hitX][hitY][byte hit]
    S_STUNNED        = 61, -- você foi atordoado [int32 durMs]
    S_RESOURCE_DEFS  = 62, -- catálogo de recursos (editor + render)
    S_MAP_RESOURCES  = 63, -- recursos do mapa [n] + n*[slot,defNum,x,y,exhausted]
    S_RESOURCE_STATE = 64, -- 1 recurso mudou [slot][exhausted]
    S_CRAFT_DEFS     = 65, -- catálogo de receitas de craft
    S_DOJUTSU_DEFS   = 66, -- catálogo de dojutsus (painel Especiais)
    S_FRIENDS        = 67, -- lista de amigos [int32 n] + n*[nome][online byte][mapa int32]
    S_HOTBAR         = 68, -- hotbar [12 × (byte tipo)(int32 num)]
    S_CLASS_DEFS     = 69, -- catálogo de classes (editor + criação) [int32 n] + n defs
    S_PASSIVE_DEFS   = 70, -- catálogo de passivas
    S_PASSIVES       = 71, -- pontos/alocações da árvore
    S_DOMAIN_CLASH   = 72, -- colisão de domínios [n]+n*[ownerIdx][nome][arenaMap] (n<2 = limpa)
    S_MAP_PREVIEW    = 73, -- wire de mapa SÓ p/ cenário (arena da tela dividida)
    S_DOMAIN_DUEL    = 74, -- barra do embate [ativo byte] + se 1: [idxA][nomeA][mpA][idxB][nomeB][mpB]
    S_DOMAIN_EXTEND  = 75, -- renova a validade da anim de domínio [idx][remMs] (embate congela)
    S_SLOWED         = 76, -- desaceleração atual (aura Mugen) [pct] — reduz a velocidade de andar
    S_WEATHER_DEFS   = 77, -- catálogo de climas customizados [n] + n defs (mapa usa 100+num)
    S_CLAN_DEFS      = 81, -- catálogo de clãs (editor + criação) [int32 n] + n defs
    S_SPELL_PERSIST_START = 78, -- visual persistente de técnica [owner][spell][anim][place][offX][offY][scale][durMs][finalAnim][fixed][ax][ay]
    S_SPELL_PERSIST_END   = 79, -- encerra visual persistente de técnica [owner][spell]
    S_CAST_BAR            = 80, -- barra de cast do próprio conjurador [int32 durMs][string nome] (0 = esconder)
}
