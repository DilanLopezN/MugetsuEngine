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
	ip        string // IP remoto (limite de conexões por IP)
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
	look    *CharLook // aparência em camadas (nil = só sprite numérico)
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
	// transformação ativa (buff temporário; não persiste). Pode vir de uma técnica
	// (SpellTypeTransform) ou do painel legado (K). Os buffs são um SNAPSHOT
	// gravado na ativação, então o combate não depende de catálogo.
	transform      int32   // marcador != 0 = transformado (num da técnica/transform)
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
	ear, maxEar  int32 // EAR (Energia Amaldiçoada Reversa): 3º vital, barra branca; escala com Vontade
	lastAttack   int64     // ms (cooldown de ataque)
	stunnedUntil int64     // ms; enquanto now < isto, não anda/ataca/conjura
	inv          []InvSlot // inventário (tamanho MaxInv)
	// stats do personagem (0=Str 1=End 2=Int 3=Agi 4=Will)
	stats        [5]int32
	points       int32 // pontos livres para distribuir
	hpPoints     int32 // pontos alocados direto em HP máx (persistem)
	eaPoints     int32 // pontos alocados direto em EA máx (persistem)
	earPoints    int32 // pontos alocados direto em EAR máx (persistem)
	refinePoints int32 // refinamento de domínio (persiste; decide colisões de domínio)
	// escudos de domínio (transiente): [índice do dono] = % de redução SÓ contra
	// o dano do domínio daquele dono (domínio simples / colisão de domínios)
	domainShields map[int]int32
	// mapas-arena já enviados como preview (tela dividida da colisão) — evita
	// reenviar o wire do mapa a cada refresh do clash
	sentPreviews map[int32]bool
	// buffs/debuffs configuráveis (Técnica Inata / transformação por spell) e
	// kokusen: acumulativos, não persistem (morte/logout limpam). Ver buff.go.
	buffs               []*ActiveBuff
	kokStacks           int32                 // acúmulos de kokusen
	kokEAPct            int32                 // soma de +% EA máx dos acúmulos
	kokCostPct          int32                 // soma de -% custo de EA dos acúmulos
	kokUntil            int64                 // 0 = sem expiração (até morrer/sair)
	costRamp            map[int32]*rampState  // consumo progressivo por spell (curas)
	lastCastCost        int32                 // custo REALMENTE cobrado no cast atual (p/ refund exato)
	lastCastEarCost     int32                 // idem p/ o custo em EAR do cast atual
	comboHits           map[string][]comboHit // acertos recentes de spell por alvo (combo)
	slowedPct           int32                 // % de desaceleração atual (aura Mugen de inimigos)
	lastStepMs          int64                 // último passo aceito (aplica a desaceleração no servidor)
	targetIdx           int                   // alvo explícito escolhido no cliente (C_TARGET; 0 = nenhum)
	passivePoints       int32                 // pontos livres da árvore de passivas
	passives            []PassiveAlloc        // pontos alocados na árvore
	equip               [4]int32              // equipado: 0=Weapon 1=Armor 2=Helmet 3=Shield (item num ou 0)
	spells              []int32               // spells aprendidas (nums)
	hotbar              [MaxHotbar]HotbarSlot // 12 slots de itens/técnicas (espelha Character.Hotbar)
	spellCD             map[int32]int64       // cooldown por spell num (readyAtMs)
	domain              *ActiveDomain         // Expansão de Domínio ativa (nil = nenhuma)
	domainRecastLockMap int32                 // após vencer/perder embate, não recasta domínio até sair deste mapa
	casting             *PendingCast          // magia em cast time (nil = não conjurando)
	inShop              int32                 // loja aberta no momento (0 = nenhuma)
	inBank              bool                  // true = banco aberto
	bank                []InvSlot             // banco efêmero (convidado sem conta)
	lastChatMs          int64                 // anti-flood do chat
	party               *Party                // grupo (nil = sem grupo)
	partyInviteFrom     *Player               // quem convidou p/ grupo (pendente)
	tradeWith           *Player               // parceiro de troca (nil = sem troca)
	tradeOffer          []TradeOffer          // itens que ofereci (reservados do inventário)
	tradeOK             bool                  // confirmei a troca?
	tradeReqFrom        *Player               // quem me pediu troca (pendente)
	duelWith            *Player               // oponente do duelo em andamento (nil = sem duelo)
	duelReqFrom         *Player               // quem me desafiou (pendente)
	_game               *Game                 // referência ao mundo (p/ acessar itemDefs nos cálculos de stats)
	_account            *Account              // cache rápido da conta (nil = convidado)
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
