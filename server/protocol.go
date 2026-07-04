package main

// Protocolo de rede — porta direta do clsBuffer.cls (VB6) para Go.
//
// Enquadramento na conexão (TCP):
//   [uint32 LE tamanho][ mensagem... ]
// onde "mensagem" = [uint32 LE id][ payload ]  e  tamanho = len(mensagem).
//
// Todos os números são little-endian (como o CopyMemory do VB6).
// Strings = [int32 LE tamanho][bytes UTF-8].

import (
	"encoding/binary"
	"math"
)

// ProtocolVersion = versão do contrato de rede. O cliente envia nos pacotes de
// entrada (C_HELLO/C_LOGIN/C_NEW_ACCOUNT); o servidor recusa versões diferentes
// (anti-cliente-falso/desatualizado, espelha CLIENT_MAJOR/MINOR/REVISION do NIP).
const ProtocolVersion int32 = 10

// ---- IDs de pacote (vão crescer até cobrir todo o modEnumerations.bas) ----

// Cliente -> Servidor
const (
	C_HELLO              = 1  // convidado: entra direto [string nome][int32 sprite]
	C_REQUEST_MAP        = 2  // pede um mapa   [int32 mapNum]
	C_SAVE_MAP           = 3  // salva o mapa   [map binario]
	C_WARP_MAP           = 4  // admin warp     [int32 mapNum]
	C_MOVE               = 5  // tenta andar    [byte dir]
	C_DIR                = 6  // muda de direção sem andar [byte dir]
	C_NEW_ACCOUNT        = 7  // [string login][string senha][string senhaSecreta]
	C_LOGIN              = 8  // [string login][string senha]
	C_ADD_CHAR           = 9  // [string nome][byte sexo][int32 classe][int32 sprite][byte vila][byte temLook] + se 1: [string base][int32 tom][string cabelo][string olhos][string roupa]
	C_USE_CHAR           = 10 // entra no jogo com o char existente
	C_ATTACK             = 11 // ataca na direção que está virado
	C_REQUEST_NPCS       = 12 // pede o catálogo de NPCs (abre editor)
	C_SAVE_NPC           = 13 // salva uma definição de NPC
	C_REQUEST_ITEMS      = 14 // pede o catálogo de itens (abre editor)
	C_SAVE_ITEM          = 15 // salva uma definição de item
	C_DROP_ITEM          = 16 // larga item do inventário [int32 slot][int32 qtd]
	C_USE_ITEM           = 17 // usa/consome item do inventário [int32 slot]
	C_EQUIP              = 18 // equipa item do inventário [int32 slot]
	C_UNEQUIP            = 19 // desequipa [byte eqSlot] (0=Weapon 1=Armor 2=Helmet 3=Shield)
	C_USE_STAT_POINT     = 20 // aloca ponto de stat [byte statNum]
	C_MOVE_INV           = 21 // move/troca item entre slots do inventário [int32 from][int32 to]
	C_REQUEST_SPELLS     = 22 // pede o catálogo de spells (abre editor)
	C_SAVE_SPELL         = 23 // salva uma definição de spell
	C_CAST_SPELL         = 24 // lança a spell aprendida [int32 slot]
	C_REQUEST_ANIMS      = 25 // pede o catálogo de animações (abre editor)
	C_SAVE_ANIM          = 26 // salva uma definição de animação
	C_REQUEST_SHOPS      = 27 // pede o catálogo de lojas (abre editor)
	C_SAVE_SHOP          = 28 // salva uma definição de loja
	C_INTERACT           = 29 // interage com o que está à frente (abre loja de NPC lojista)
	C_BUY_ITEM           = 30 // compra um trade da loja [int32 tradeSlot]
	C_SELL_ITEM          = 31 // vende um item do inventário [int32 invSlot]
	C_CLOSE_SHOP         = 32 // fecha a loja
	C_DEPOSIT_ITEM       = 33 // deposita item no banco [int32 invSlot][int32 amount]
	C_WITHDRAW_ITEM      = 34 // retira item do banco [int32 bankSlot][int32 amount]
	C_CHANGE_BANK_SLOTS  = 35 // troca/move slot do banco [int32 old][int32 new]
	C_CLOSE_BANK         = 36 // fecha o banco
	C_CHAT               = 37 // [byte canal][string msg]
	C_PARTY_INVITE       = 38 // convida p/ grupo [int32 targetIdx]
	C_PARTY_ACCEPT       = 39 // aceita convite de grupo
	C_PARTY_DECLINE      = 40 // recusa convite de grupo
	C_PARTY_LEAVE        = 41 // sai do grupo
	C_TRADE_REQUEST      = 42 // pede troca [int32 targetIdx]
	C_TRADE_ACCEPT       = 43 // aceita pedido de troca
	C_TRADE_ADD          = 44 // oferece item [int32 invSlot][int32 amount]
	C_TRADE_REMOVE       = 45 // tira item da oferta [int32 offerSlot]
	C_TRADE_CONFIRM      = 46 // confirma a troca
	C_TRADE_CANCEL       = 47 // cancela a troca
	C_REQUEST_SPRITES    = 48 // pede o catálogo de defs de sprite (abre editor)
	C_SAVE_SPRITE        = 49 // salva/limpa a def visual de um sprite
	C_SET_SPRITE         = 50 // troca a sprite do próprio player [int32 sprite]
	C_ADMIN              = 51 // comando admin [byte ação][int32 alvoIdx][int32 valor][string txt]
	C_REQUEST_TOPS       = 52 // pede o ranking (tops) [byte tipo]
	C_TOGGLE_PK          = 53 // liga/desliga o modo PK (ataque a jogadores)
	C_REQUEST_QUESTS     = 54 // pede o catálogo de quests (abre editor)
	C_SAVE_QUEST         = 55 // salva uma definição de quest
	C_QUEST_ACCEPT       = 56 // aceita a quest oferecida [int32 num]
	C_REQUEST_TRANSFORMS = 57 // pede o catálogo de transformações
	C_SAVE_TRANSFORM     = 58 // salva uma definição de transformação
	C_TRANSFORM          = 59 // ativa/desativa uma transformação [int32 num] (0 = desativar)
	C_REQUEST_SUMMONS    = 60 // pede o catálogo de invocações
	C_SAVE_SUMMON        = 61 // salva uma definição de invocação
	C_SUMMON             = 62 // invoca/dispensa um pet [int32 num] (0 = dispensar)
	C_REQUEST_RESOURCES  = 63 // pede o catálogo de recursos (abre editor)
	C_SAVE_RESOURCE      = 64 // salva uma definição de recurso
	C_REQUEST_CRAFTS     = 65 // pede o catálogo de receitas (abre janela/editor de craft)
	C_SAVE_CRAFT         = 66 // salva uma definição de receita
	C_CRAFT              = 67 // craftar uma receita [int32 num]
	C_DOJUTSU            = 68 // ativa/desativa um dojutsu [int32 num] (0 = desativar)
	C_FRIEND             = 69 // amigos [byte ação][string nome] (0=add 1=remover 2=pedir lista)
	C_PRIVATE_MSG        = 70 // sussurro privado [string alvo][string msg]
	C_IGNORE             = 71 // lista de ignorados [byte ação][string nome] (0=add 1=remover)
	C_HOTBAR_CHANGE      = 72 // atribui slot do hotbar [int32 slot][byte tipo][int32 num]
	C_HOTBAR_USE         = 73 // aciona slot do hotbar [int32 slot]
	C_ORG                = 74 // org [byte ação][string nome] (0=sair 1=convidar 2=aceitar)
	C_REQUEST_CLASSES    = 75 // pede o catálogo de classes (abre editor)
	C_SAVE_CLASS         = 76 // salva uma definição de classe
	C_DUEL               = 77 // duelo [byte ação][int32 alvoIdx] (0=desafiar 1=aceitar 2=recusar)
	C_REQUEST_DOJUTSUS   = 78 // pede o catálogo de dojutsus (abre editor)
	C_SAVE_DOJUTSU       = 79 // salva uma definição de dojutsu
	C_REQUEST_PASSIVES   = 80 // pede catálogo/estado da árvore de passivas
	C_SAVE_PASSIVE       = 81 // salva uma definição de passiva
	C_ALLOC_PASSIVE      = 82 // aloca ponto [int32 passiveNum][int32 spellNum]
	C_RESET_PASSIVES     = 83 // limpa a árvore e reembolsa ranks gastos
	C_REQUEST_WEATHERS   = 84 // pede o catálogo de climas customizados
	C_SAVE_WEATHER       = 85 // salva uma definição de clima (editor)
	C_TARGET             = 86 // alvo explícito [int32 idx] (>0 = player, <0 = NPC no slot -idx, 0 = limpar) — spells tipo Alvo
	C_REQUEST_CLANS      = 87 // pede o catálogo de clãs (abre editor)
	C_SAVE_CLAN          = 88 // salva uma definição de clã (editor)
)

// Ações de C_ADMIN (modGameEditors/admin do NIP). Gated por access level.
const (
	AdmSetAccess  = 0  // [alvoIdx][nível]
	AdmSetRank    = 1  // [alvoIdx][rank]
	AdmSetVila    = 2  // [alvoIdx][vila]
	AdmSetElement = 3  // [alvoIdx][elemento] (preenche o 1º slot livre)
	AdmKick       = 4  // [alvoIdx]
	AdmSpawnItem  = 5  // [itemNum][qtd] (no próprio admin)
	AdmSetVIP     = 6  // [alvoIdx][dias]
	AdmWarpMeTo   = 7  // [mapNum] (warp do admin)
	AdmGod        = 8  // [alvoIdx] alterna invulnerabilidade (NoDamage) do alvo
	AdmInvis      = 9  // [alvoIdx] alterna invisibilidade do alvo
	AdmSetOrg     = 10 // [alvoIdx][org] define a organização do alvo (orgAccess=líder)
)

// Servidor -> Cliente
const (
	S_HELLO_OK            = 1  // [int32 seuIndex]
	S_MAP_DATA            = 2  // [int32 mapNum][map binario]
	S_MAP_SAVED           = 3  // [int32 mapNum]
	S_ALERT               = 4  // [string msg]
	S_PLAYER_DATA         = 5  // [int32 idx][string nome][int32 sprite][int32 map][int32 x][int32 y][byte dir]
	S_PLAYER_MOVE         = 6  // [int32 idx][int32 x][int32 y][byte dir]
	S_PLAYER_DIR          = 7  // [int32 idx][byte dir]
	S_PLAYER_LEFT         = 8  // [int32 idx]
	S_PLAYER_XY           = 9  // sua posição autoritativa [int32 x][int32 y][byte dir]
	S_NEW_CHAR            = 10 // logou sem personagem -> criar [int32 nClasses][string nome]...
	S_LOGIN_OK            = 11 // login aceito (aguarde entrada no jogo ou criação)
	S_VITALS              = 12 // seus vitals [int32 hp][int32 maxHp][int32 mp][int32 maxMp][int32 level][int32 exp][int32 nextExp]
	S_NPC_DATA            = 13 // lista de NPCs do mapa: [int32 n] + n*[slot,sprite,nome,x,y,dir,hp,maxHp]
	S_NPC_MOVE            = 14 // [int32 slot][int32 x][int32 y][byte dir]
	S_NPC_VITALS          = 15 // [int32 slot][int32 hp][int32 maxHp]
	S_NPC_DEAD            = 16 // [int32 slot]
	S_ATTACK              = 17 // alguém atacou [byte tipo(0=player,1=npc)][int32 idx]
	S_PLAYER_VITALS       = 18 // hp de outro player (barra) [int32 idx][int32 hp][int32 maxHp]
	S_ACTION_MSG          = 19 // dano flutuante [string txt][int32 x][int32 y][int32 cor]
	S_NPC_DEFS            = 20 // catálogo de NPCs p/ o editor [int32 n] + n defs
	S_ITEM_DEFS           = 21 // catálogo de itens p/ o editor [int32 n] + n defs
	S_INVENTORY           = 22 // inventário completo [int32 n] + n*[int32 num][int32 value]
	S_INV_SLOT            = 23 // update de 1 slot [int32 idx][int32 num][int32 value]
	S_MAP_ITEMS           = 24 // itens no chão do mapa [int32 n] + n*[slot,num,value,x,y]
	S_MAP_ITEM_SPAWN      = 25 // 1 item caiu/apareceu [slot,num,value,x,y]
	S_MAP_ITEM_REMOVE     = 26 // item sumiu do chão [int32 slot]
	S_WORN_EQ             = 27 // teu equipamento [int32 armor][int32 weapon][int32 helmet][int32 shield]
	S_MAP_WORN_EQ         = 28 // equipamento de outro player [int32 idx][int32 armor][int32 weapon][int32 helmet][int32 shield]
	S_STATS               = 29 // teus stats [int32 str][int32 end][int32 int][int32 agi][int32 will][int32 points][int32 hpPts][int32 eaPts][int32 refinePts]
	S_SPELL_DEFS          = 30 // catálogo de spells p/ o editor [int32 n] + n defs
	S_SPELLS              = 31 // spells aprendidas [int32 n] + n*[num,nome,icon,mpCost,cdTime,type,recastTele]
	S_SPELL_CAST          = 32 // efeito de spell [casterIdx][spellNum][x][y][type][spellAnim][castAnim]
	S_ANIM_DEFS           = 33 // catálogo de animações [int32 n] + n defs
	S_SHOP_DEFS           = 34 // catálogo de lojas p/ o editor [int32 n] + n defs
	S_OPEN_SHOP           = 35 // abre a loja [int32 num][string nome][int32 buyRate][int32 n] + n trades
	S_CLOSE_SHOP          = 36 // fecha a loja
	S_BANK                = 37 // conteúdo do banco [int32 n=99] + n*[int32 num][int32 value]
	S_CLOSE_BANK          = 38 // fecha o banco
	S_CHAT                = 39 // [byte canal][string nome][string msg]
	S_PARTY               = 40 // grupo: [int32 n] + n*[idx,nome,hp,maxHp,level]
	S_PARTY_INVITE        = 41 // convite recebido [int32 fromIdx][string fromName]
	S_PARTY_CLEAR         = 42 // saiu/desfez o grupo
	S_TRADE_REQUEST       = 43 // pedido recebido [int32 fromIdx][string fromName]
	S_TRADE_OPEN          = 44 // abre a troca [string parceiro]
	S_TRADE_UPDATE        = 45 // ofertas: [n mine]+itens [n theirs]+itens [byte myOK][byte theirOK]
	S_TRADE_CLOSE         = 46 // fecha a troca
	S_SPRITE_DEFS         = 47 // catálogo de defs visuais de sprite [int32 n] + n defs
	S_DOMAIN_START        = 48 // domínio ativo [casterIdx][anim][place byte][offX][offY][scale][durMs][finalAnim]
	S_DOMAIN_END          = 49 // domínio acabou [casterIdx]
	S_SAY                 = 50 // balão de fala [idx][string texto][int32 durMs]
	S_ANIM_ON_ENTITY      = 51 // anim presa a uma entidade (segue ela) [int32 idx][int32 anim]
	S_CHAR_INFO           = 52 // ficha NIP do próprio player [access][rank][vila][pk][int32 pvpW][int32 pvpL][int32 vipDias][5x byte elemento]
	S_TOPS                = 53 // ranking [byte tipo][int32 n] + n*[string nome][int32 level][byte vila][byte rank]
	S_QUEST_DEFS          = 54 // catálogo de quests p/ o editor [int32 n] + n defs
	S_QUEST_LOG           = 55 // quests do player [int32 n] + n*[num][done][5x progresso]
	S_QUEST_OFFER         = 56 // NPC oferecendo uma quest [int32 num][nome][desc][offerMsg]
	S_TRANSFORM_DEFS      = 57 // catálogo de transformações [int32 n] + n defs
	S_SUMMON_DEFS         = 58 // catálogo de invocações [int32 n] + n defs
	S_PROJECTILE          = 59 // projétil lançado [int32 id][int32 ownerIdx][int32 spellNum][int32 startX][int32 startY][byte dir][int32 range][int32 speedMs][int32 anim]
	S_PROJECTILE_END      = 60 // projétil terminou [int32 id][int32 hitX][int32 hitY][byte hit]
	S_STUNNED             = 61 // você foi atordoado [int32 durMs]
	S_RESOURCE_DEFS       = 62 // catálogo de recursos (editor + render) [int32 n] + n defs
	S_MAP_RESOURCES       = 63 // recursos do mapa [int32 n] + n*[slot,defNum,x,y,byte exhausted]
	S_RESOURCE_STATE      = 64 // 1 recurso mudou [int32 slot][byte exhausted]
	S_CRAFT_DEFS          = 65 // catálogo de receitas de craft [int32 n] + n defs
	S_DOJUTSU_DEFS        = 66 // catálogo de dojutsus [int32 n] + n defs
	S_FRIENDS             = 67 // lista de amigos [int32 n] + n*[string nome][byte online][int32 mapa]
	S_HOTBAR              = 68 // hotbar [12 × (byte tipo)(int32 num)]
	S_CLASS_DEFS          = 69 // catálogo de classes (editor + criação) [int32 n] + n defs
	S_PASSIVE_DEFS        = 70 // catálogo de passivas [int32 n] + n defs
	S_PASSIVES            = 71 // estado da árvore [points][n]+[passive,rank,spell]
	S_DOMAIN_CLASH        = 72 // colisão de domínios no mapa [int32 n] + n*[int32 ownerIdx][string nome][int32 arenaMap] (n<2 = sem colisão)
	S_MAP_PREVIEW         = 73 // dados de um mapa SÓ para renderização (arena de domínio na tela dividida) [wire de mapa]
	S_DOMAIN_DUEL         = 74 // barra do embate de domínios [byte ativo] + se 1: [idxA][nomeA][mpA][idxB][nomeB][mpB]
	S_DOMAIN_EXTEND       = 75 // renova a validade da anim de domínio no cliente [int32 idx][int32 remMs] (embate congela a contagem)
	S_SLOWED              = 76 // desaceleração atual (aura Mugen) [int32 pct] — o cliente reduz a velocidade de andar
	S_WEATHER_DEFS        = 77 // catálogo de climas customizados [int32 n] + n defs (mapa usa weather = 100+num)
	S_SPELL_PERSIST_START = 78 // visual persistente de técnica [owner][spell][anim][place][offX][offY][scale][durMs][finalAnim][fixed][ax][ay]
	S_SPELL_PERSIST_END   = 79 // encerra visual persistente de técnica [owner][spell]
	S_CAST_BAR            = 80 // barra de cast do PRÓPRIO conjurador [int32 durMs][string nome] (durMs 0 = esconder)
	S_CLAN_DEFS           = 81 // catálogo de clãs (editor + criação) [int32 n] + n defs
)

// Access levels (fiel ao modConstants: ADMIN_*). 0/1 = jogador comum.
const (
	AccessPlayer    = 0
	AccessMonitor   = 2
	AccessMapper    = 3
	AccessDeveloper = 4
	AccessCreator   = 5
)

const MaxNpcs = 255

// Comportamento de NPC (fiel ao modConstants do VB6)
const (
	NpcAttackOnSight      = 0
	NpcAttackWhenAttacked = 1
	NpcFriendly           = 2
	NpcShopkeeper         = 3
	NpcGuard              = 4
	NpcSubordinado        = 5
	NpcBoss               = 6
)

// Tipo de atacante (S_ATTACK)
const (
	AttackerPlayer = 0
	AttackerNpc    = 1
)

// atributo NpcSpawn (modConstants) — já temos os outros em world.go
const AttrNpcSpawn = 9
const AttrBank = 11 // TILE_TYPE_BANK — abre o banco ao interagir

// Stats do personagem (ordem fiel ao modEnumerations.bas)
const (
	StatStr   = 0
	StatEnd   = 1
	StatInt   = 2
	StatAgi   = 3
	StatWill  = 4
	StatCount = 5
)

// Slots de equipamento (ordem fiel ao Equipment enum: Weapon=1, Armor=2, Helmet=3, Shield=4)
const (
	EqWeapon = 0
	EqArmor  = 1
	EqHelmet = 2
	EqShield = 3
	EqCount  = 4
)

// Direções e atributos relevantes p/ movimento (espelham o cliente)
const (
	DirUp    = 0
	DirDown  = 1
	DirLeft  = 2
	DirRight = 3
)

func validDir(dir byte) bool {
	return dir <= DirRight
}

const (
	AttrWalkable = 0
	AttrBlocked  = 1
	AttrWarp     = 2
	AttrItem     = 3 // item no chão [Data1=item][Data2=qtd] (spawna ao carregar o mapa)
	AttrNpcAvoid = 4 // NPCs não pisam aqui (jogador anda normal)
	AttrKey      = 5 // tranca: só passa com o item [Data1] (Data2=1 consome)
	AttrKeyOpen  = 6 // par do KEY (abre passagem) — pendente
	AttrResource = 7
	AttrDoor     = 8
	AttrShop     = 10 // abre a loja [Data1] ao interagir (F)
	AttrHeal     = 12
	AttrTrap     = 13
	AttrSlide    = 14
	AttrOnClick  = 15 // roda script ao clicar (precisa de clique no tile no cliente)
	AttrScript   = 16 // roda script ao pisar [Data1=nº do script][Data2=arg]
)

const maxStringBytes = 4096

// Buffer de escrita/leitura (equivalente ao clsBuffer).
type Buffer struct {
	data []byte
	read int
}

func NewBuffer() *Buffer         { return &Buffer{data: make([]byte, 0, 64)} }
func FromBytes(b []byte) *Buffer { return &Buffer{data: b} }

func (b *Buffer) Bytes() []byte { return b.data }

func (b *Buffer) WriteByte(v byte) { b.data = append(b.data, v) }

func (b *Buffer) WriteInt16(v int16) {
	var t [2]byte
	binary.LittleEndian.PutUint16(t[:], uint16(v))
	b.data = append(b.data, t[:]...)
}

func (b *Buffer) WriteInt32(v int32) {
	var t [4]byte
	binary.LittleEndian.PutUint32(t[:], uint32(v))
	b.data = append(b.data, t[:]...)
}

func (b *Buffer) WriteFloat32(v float32) {
	var t [4]byte
	binary.LittleEndian.PutUint32(t[:], math.Float32bits(v))
	b.data = append(b.data, t[:]...)
}

func (b *Buffer) WriteString(s string) {
	raw := []byte(s)
	b.WriteInt32(int32(len(raw)))
	b.data = append(b.data, raw...)
}

func (b *Buffer) ReadByte() byte {
	if b.read >= len(b.data) {
		return 0
	}
	v := b.data[b.read]
	b.read++
	return v
}

func (b *Buffer) ReadInt16() int16 {
	if b.read+2 > len(b.data) {
		return 0
	}
	v := int16(binary.LittleEndian.Uint16(b.data[b.read:]))
	b.read += 2
	return v
}

func (b *Buffer) ReadInt32() int32 {
	if b.read+4 > len(b.data) {
		return 0
	}
	v := int32(binary.LittleEndian.Uint32(b.data[b.read:]))
	b.read += 4
	return v
}

func (b *Buffer) ReadString() string {
	n := int(b.ReadInt32())
	if n <= 0 || b.read+n > len(b.data) {
		if n > 0 {
			b.read = len(b.data)
		}
		return ""
	}
	end := b.read + n
	readEnd := end
	if n > maxStringBytes {
		readEnd = b.read + maxStringBytes
	}
	s := string(b.data[b.read:readEnd])
	b.read += n
	return s
}

// Length restante para leitura.
func (b *Buffer) Remaining() int { return len(b.data) - b.read }
