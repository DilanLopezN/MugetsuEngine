package main

// Player = entidade autoritativa no servidor.
// Client = conexão TCP com escrita NÃO-BLOQUEANTE (canal bufferizado + writePump),
// para que um cliente lento nunca trave a goroutine do jogo.

import (
	"encoding/binary"
	"net"
	"sync"
	"sync/atomic"
)

const outQueueSize = 512 // pacotes em fila por cliente antes de dropar

type Client struct {
	conn      net.Conn
	out       chan []byte
	closeOnce sync.Once
	// dead é tocado por 2 goroutines (game via send, writePump via erro de
	// escrita), então precisa ser atômico p/ não dar data race.
	dead atomic.Bool
}

func newClient(conn net.Conn) *Client {
	return &Client{conn: conn, out: make(chan []byte, outQueueSize)}
}

// send enfileira um pacote já enquadrado. Não bloqueia: se a fila encher
// (cliente lento), marca como morto — o loop de leitura vai removê-lo.
func (c *Client) send(framed []byte) {
	if c.dead.Load() {
		return
	}
	select {
	case c.out <- framed:
	default:
		c.dead.Store(true) // fila cheia: derruba na próxima
		c.conn.Close()
	}
}

func (c *Client) close() {
	c.closeOnce.Do(func() {
		close(c.out)
		c.conn.Close()
	})
}

// writePump roda em sua própria goroutine, drenando a fila para o socket.
func (c *Client) writePump() {
	for b := range c.out {
		if _, err := c.conn.Write(b); err != nil {
			c.dead.Store(true)
			c.conn.Close()
			// drena o resto para o range terminar quando close() for chamado
			for range c.out {
			}
			return
		}
	}
}

type Player struct {
	index   int
	client  *Client
	account *Account // nil = convidado
	name    string
	sprite  int32
	mapNum  int32
	x, y    int32
	dir     byte
	// identidade NIP (espelha o Character; vila vem da conta)
	access     byte
	rank       byte
	vila       byte
	elements   [5]byte
	pkMode     bool
	pvpWins    int32
	pvpLosses  int32
	pkPoints   int32 // pontos de PK (matar inocentes)
	heroPoints int32 // pontos de herói (matar PKers)
	vipUntil   int64
	godMode    bool             // invulnerável (NoDamage) — staff/eventos
	invisible  bool             // some dos outros jogadores e da aggro de NPC — staff
	org        byte             // organização/guilda (0=nenhuma)
	orgAccess  byte             // 0=membro, 1=líder
	orgInvite  byte             // convite de org pendente (org p/ a qual fui convidado; 0=nenhum)
	lastPvP    int64            // cooldown de ataque PvP (ms)
	quests     []*QuestProgress // progresso de missões (espelha Character.Quests)
	// transformação ativa (buff temporário; não persiste). Pode vir de um jutsu
	// (SpellTypeTransform) ou do painel legado (K). Os buffs são um SNAPSHOT
	// gravado na ativação, então o combate não depende de catálogo.
	transform      int32   // marcador != 0 = transformado (num do jutsu/transform)
	transformUntil int64   // unix ms em que a transformação acaba
	baseSprite     int32   // sprite original (restaurado ao acabar a transformação)
	transDmgPct    int32   // +% de dano enquanto transformado
	transDef       int32   // +proteção plana enquanto transformado
	pet            *MapNpc // invocação ativa (1 por player; nil = nenhuma)
	petMap         int32   // mapa onde o pet vive (p/ remoção rápida)
	// dojutsu ativo (buff temporário; não persiste): esquiva (Kawarimi) + reflexão
	dojutsu         int32 // num do dojutsu ativo (0 = nenhum)
	dojutsuUntil    int64 // unix ms em que o dojutsu acaba
	dojutsuDodge    int32 // % de esquiva enquanto ativo (snapshot)
	dojutsuReflect  int32 // % de dano melee refletido (snapshot)
	dojutsuBoost    byte  // status que o dojutsu aumenta (0=nenhum,1..5=stat,6=maxHP,7=maxMP)
	dojutsuBoostAmt int32 // quanto aumenta (snapshot)
	dojutsuCD       int64 // unix ms até poder reativar
	// vitals / progressão
	level        int32
	exp          int32
	hp, maxHp    int32
	mp, maxMp    int32
	lastAttack   int64     // ms (cooldown de ataque)
	stunnedUntil int64     // ms; enquanto now < isto, não anda/ataca/conjura
	inv          []InvSlot // inventário (tamanho MaxInv)
	// stats do personagem (0=Str 1=End 2=Int 3=Agi 4=Will)
	stats           [5]int32
	points          int32                 // pontos livres para distribuir
	equip           [4]int32              // equipado: 0=Weapon 1=Armor 2=Helmet 3=Shield (item num ou 0)
	spells          []int32               // spells aprendidas (nums)
	hotbar          [MaxHotbar]HotbarSlot // 12 slots de itens/jutsus (espelha Character.Hotbar)
	spellCD         map[int32]int64       // cooldown por spell num (readyAtMs)
	domain          *ActiveDomain         // Expansão de Domínio ativa (nil = nenhuma)
	casting         *PendingCast          // magia em cast time (nil = não conjurando)
	inShop          int32                 // loja aberta no momento (0 = nenhuma)
	inBank          bool                  // true = banco aberto
	bank            []InvSlot             // banco efêmero (convidado sem conta)
	lastChatMs      int64                 // anti-flood do chat
	party           *Party                // grupo (nil = sem grupo)
	partyInviteFrom *Player               // quem convidou p/ grupo (pendente)
	tradeWith       *Player               // parceiro de troca (nil = sem troca)
	tradeOffer      []TradeOffer          // itens que ofereci (reservados do inventário)
	tradeOK         bool                  // confirmei a troca?
	tradeReqFrom    *Player               // quem me pediu troca (pendente)
	duelWith        *Player               // oponente do duelo em andamento (nil = sem duelo)
	duelReqFrom     *Player               // quem me desafiou (pendente)
	_game           *Game                 // referência ao mundo (p/ acessar itemDefs nos cálculos de stats)
	_account        *Account              // cache rápido da conta (nil = convidado)
}

func (p *Player) send(framed []byte) { p.client.send(framed) }

// frame embrulha a mensagem ([id][payload]) com o prefixo de tamanho.
func frame(b *Buffer) []byte {
	msg := b.Bytes()
	out := make([]byte, 4+len(msg))
	binary.LittleEndian.PutUint32(out[:4], uint32(len(msg)))
	copy(out[4:], msg)
	return out
}
