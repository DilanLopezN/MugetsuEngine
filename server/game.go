package main

// Game = ator único do mundo. UMA goroutine (Run) é dona de TODO o estado dos
// jogadores e processa comandos vindos das conexões + um tick fixo. Sem locks,
// sem races. Broadcast por mapa (interest management) = O(jogadores no mapa).

import (
	"os"
	"strconv"
	"strings"
	"time"
)

const (
	tickRate     = 30 // Hz (reservado p/ NPC/regen/timers futuros)
	cmdQueueSize = 4096
)

// MaxPlayers = teto de slots simultâneos. NÃO é mais o cap fixo de 200 do VB6 —
// a engine nova escala bem (mapa de slots + highIndex), então o default é alto e
// configurável via MUGETSU_MAX_PLAYERS. allocSlot só varre isto no connect.
var MaxPlayers = envInt("MUGETSU_MAX_PLAYERS", 1000)

// ---- comandos enviados pelas conexões para a goroutine do jogo ----
type cmdKind int

const (
	cJoin cmdKind = iota // convidado
	cMove
	cDir
	cReqMap
	cSaveMap
	cWarpMap
	cLeave
	cNewAccount
	cLogin
	cAddChar
	cUseChar
	cLoginResult   // resultado do worker de login
	cAccountResult // resultado do worker de criação de conta
	cAttack
	cReqNpcs
	cSaveNpc
	cReqItems
	cSaveItem
	cDropItem
	cUseItem
	cEquip
	cUnequip
	cUseStatPoint
	cMoveInv
	cReqSpells
	cSaveSpell
	cCastSpell
	cReqAnims
	cSaveAnim
	cReqShops
	cSaveShop
	cReqSprites
	cSaveSprite
	cSetSprite
	cAdmin         // comando de admin (gated por access level)
	cReqTops       // pede o ranking
	cTogglePK      // liga/desliga modo PK
	cReqQuests     // abre editor de quest
	cSaveQuest     // salva uma definição de quest
	cQuestAccept   // aceita a quest oferecida
	cReqTransforms // pede catálogo de transformações
	cSaveTransform // salva def de transformação
	cTransform     // ativa/desativa transformação
	cReqSummons    // pede catálogo de invocações
	cSaveSummon    // salva def de invocação
	cSummon        // invoca/dispensa pet
	cReqResources  // pede catálogo de recursos (editor)
	cSaveResource  // salva def de recurso
	cReqCrafts     // pede catálogo de receitas (janela/editor de craft)
	cSaveCraft     // salva def de receita
	cCraft         // craftar uma receita
	cDojutsu       // ativa/desativa dojutsu
	cShutdown      // encerramento gracioso: salva todos os jogadores
	cInteract
	cBuyItem
	cSellItem
	cCloseShop
	cDeposit
	cWithdraw
	cChangeBankSlots
	cCloseBank
	cChat
	cPartyInvite
	cPartyAccept
	cPartyDecline
	cPartyLeave
	cTradeRequest
	cTradeAccept
	cTradeAdd
	cTradeRemove
	cTradeConfirm
	cTradeCancel
	cFriend
	cPrivateMsg
	cIgnore
	cHotbarChange
	cHotbarUse
	cOrg
	cReqClasses
	cSaveClass
	cReqClans
	cSaveClan
	cDuel
	cReqDojutsus
	cSaveDojutsu
	cReqWeathers
	cSaveWeather
	cTarget
	cReqPassives
	cSavePassive
	cAllocPassive
	cResetPassives
)

type command struct {
	kind         cmdKind
	c            *Client
	dir          byte
	mapNum       int32
	name         string
	sprite       int32
	raw          []byte
	npcDef       *NpcDef
	itemDef      *ItemDef
	spellDef     *SpellDef
	animDef      *AnimationDef
	shopDef      *ShopDef
	questDef     *QuestDef
	classDef     *ClassDef
	clanDef      *ClanDef
	dojutsuDef   *DojutsuDef
	weatherDef   *WeatherDef
	passiveDef   *PassiveDef
	transformDef *TransformDef
	summonDef    *SummonDef
	resourceDef  *ResourceDef
	craftDef     *CraftDef
	spriteDef    *SpriteDef
	invSlot      int32
	amount       int32
	login        string
	pass         string
	secret       string
	sex          byte
	class        int32
	vila         byte
	look         *CharLook // aparência em camadas (criação de personagem)
	eqSlot       byte          // slot de equipamento (0-3) / canal de chat
	admAction    byte          // ação de C_ADMIN
	message      string        // texto do chat
	acc          *Account      // resultado de worker (login)
	ok           bool          // resultado de worker
	errMsg       string        // resultado de worker
	done         chan struct{} // sinaliza fim do processamento (ex.: shutdown)
}

type Game struct {
	world               *World
	store               Store
	cmds                chan command
	players             map[int]*Player
	byClient            map[*Client]*Player
	sessions            map[*Client]*Account // logado, ainda não no jogo
	onlineLogins        map[string]bool      // evita login duplicado
	charNames           map[string]bool      // nomes de char em uso (lower)
	mapPlayers          map[int32]map[*Player]struct{}
	npcDefs             map[int32]*NpcDef        // catálogo de NPCs (do DB)
	itemDefs            map[int32]*ItemDef       // catálogo de itens (do DB)
	spellDefs           map[int32]*SpellDef      // catálogo de spells (do DB)
	mapDmgReduce        map[int32]int32          // índice: mapa de domínio → % de redução (evita varrer o catálogo a cada dano)
	comboIndex          map[int32][]*SpellDef    // índice: spellNum → combos que a incluem (evita varrer o catálogo a cada acerto)
	animDefs            map[int32]*AnimationDef  // catálogo de animações (do DB)
	shopDefs            map[int32]*ShopDef       // catálogo de lojas (do DB)
	questDefs           map[int32]*QuestDef      // catálogo de quests (do DB)
	classDefs           map[int32]*ClassDef      // catálogo de classes jogáveis (do DB)
	clanDefs            map[int32]*ClanDef       // catálogo de clãs (spawn/atributos/técnicas; substitui vila)
	transformDefs       map[int32]*TransformDef  // catálogo de transformações
	summonDefs          map[int32]*SummonDef     // catálogo de invocações
	spriteDefs          map[int32]*SpriteDef     // defs visuais de sprite (grade/escala; do DB)
	resourceDefs        map[int32]*ResourceDef   // catálogo de recursos coletáveis
	craftDefs           map[int32]*CraftDef      // catálogo de receitas de craft
	dojutsuDefs         map[int32]*DojutsuDef    // catálogo de dojutsus (em memória)
	weatherDefs         map[int32]*WeatherDef    // catálogo de climas customizados (editor de Clima)
	passiveDefs         map[int32]*PassiveDef    // árvore de passivas
	mapNpcs             map[int32][]*MapNpc      // NPCs vivos por mapa
	mapResources        map[int32][]*MapResource // recursos vivos por mapa
	resBlocked          map[int32]map[int64]bool // overlay de colisão dos recursos (por mapa)
	resourceSpawnedMaps map[int32]bool           // mapas já com recursos spawnados
	itemSpawnedMaps     map[int32]bool           // mapas já com itens de tile (AttrItem) spawnados
	spawnedMaps         map[int32]bool           // mapas já com NPCs spawnados
	mapItems            map[int32][]*MapItem     // itens no chão por mapa
	mapItemSeq          map[int32]int32          // contador de slot id por mapa
	projectiles         map[int32][]*Projectile  // projéteis em voo por mapa (SpellTypeReta)
	dashTrails          map[int32][]*dashTrailTile // rastros de dash armados por mapa ("dano ao passar")
	projSeq             int32                    // contador de id de projétil
	effects             []*StatusEffect          // DoT/HoT ativos (dano/cura ao longo do tempo)
	clashDuels          []*ClashDuel             // embates de domínio em andamento (desempate por EA)
	lastNpcMs           int64
	lastRegenMs         int64
	lastPartyMs         int64
	lastAutosaveMs      int64
	highIndex           int             // maior slot de jogador em uso (otimiza loops/broadcast)
	summonSeq           int32           // contador de slot p/ pets invocados (10000+)
	guestAccess         byte            // access level dado a convidados (env MUGETSU_GUEST_ACCESS)
	adminLogins         map[string]bool // logins que viram Creator no login (env MUGETSU_ADMINS)
}

func (g *Game) isAdminLogin(login string) bool {
	return g.adminLogins[strings.ToLower(login)]
}

func NewGame(world *World, store Store) *Game {
	g := &Game{
		world:               world,
		store:               store,
		cmds:                make(chan command, cmdQueueSize),
		players:             make(map[int]*Player),
		byClient:            make(map[*Client]*Player),
		sessions:            make(map[*Client]*Account),
		onlineLogins:        make(map[string]bool),
		charNames:           make(map[string]bool),
		mapPlayers:          make(map[int32]map[*Player]struct{}),
		mapNpcs:             make(map[int32][]*MapNpc),
		spawnedMaps:         make(map[int32]bool),
		mapItems:            make(map[int32][]*MapItem),
		mapItemSeq:          make(map[int32]int32),
		projectiles:         make(map[int32][]*Projectile),
		dashTrails:          make(map[int32][]*dashTrailTile),
		mapResources:        make(map[int32][]*MapResource),
		resBlocked:          make(map[int32]map[int64]bool),
		resourceSpawnedMaps: make(map[int32]bool),
		itemSpawnedMaps:     make(map[int32]bool),
	}
	if names, err := store.AllCharNames(); err == nil {
		for _, n := range names {
			g.charNames[strings.ToLower(n)] = true
		}
	}
	// catálogo de NPCs (semeia os padrões na 1ª vez)
	g.npcDefs, _ = store.LoadAllNpcs()
	if g.npcDefs == nil {
		g.npcDefs = make(map[int32]*NpcDef)
	}
	if len(g.npcDefs) == 0 {
		g.npcDefs = defaultNpcDefs()
		for num, d := range g.npcDefs {
			_ = store.SaveNpc(num, d)
		}
		logf("catálogo de NPCs semeado (%d)", len(g.npcDefs))
	} else {
		logf("%d definições de NPC carregadas", len(g.npcDefs))
	}
	// catálogo de itens: garante que os itens BASE existam (merge não-destrutivo,
	// não sobrescreve edições do usuário). Necessário p/ o sistema de equipamento
	// ter armaduras/capacetes/etc. disponíveis mesmo em bancos antigos.
	g.itemDefs, _ = store.LoadAllItems()
	if g.itemDefs == nil {
		g.itemDefs = make(map[int32]*ItemDef)
	}
	seeded := 0
	for num, d := range defaultItemDefs() {
		if g.itemDefs[num] == nil {
			g.itemDefs[num] = d
			_ = store.SaveItem(num, d)
			seeded++
		}
	}
	if seeded > 0 {
		logf("itens base adicionados (%d); total %d", seeded, len(g.itemDefs))
	} else {
		logf("%d definições de item carregadas", len(g.itemDefs))
	}
	// catálogo de spells: merge não-destrutivo (garante as técnicas base)
	g.spellDefs, _ = store.LoadAllSpells()
	if g.spellDefs == nil {
		g.spellDefs = make(map[int32]*SpellDef)
	}
	spSeeded := 0
	for num, d := range defaultSpellDefs() {
		if g.spellDefs[num] == nil {
			g.spellDefs[num] = d
			_ = store.SaveSpell(num, d)
			spSeeded++
		}
	}
	g.rebuildSpellIndexes() // índices de combate (dmgReduce por mapa, combos)
	if spSeeded > 0 {
		logf("spells base adicionadas (%d); total %d", spSeeded, len(g.spellDefs))
	} else {
		logf("%d definições de spell carregadas", len(g.spellDefs))
	}
	// catálogo de animações: merge não-destrutivo
	g.animDefs, _ = store.LoadAllAnims()
	if g.animDefs == nil {
		g.animDefs = make(map[int32]*AnimationDef)
	}
	anSeeded := 0
	for num, d := range defaultAnimationDefs() {
		if g.animDefs[num] == nil {
			g.animDefs[num] = d
			_ = store.SaveAnim(num, d)
			anSeeded++
		}
	}
	if anSeeded > 0 {
		logf("animações base adicionadas (%d); total %d", anSeeded, len(g.animDefs))
	} else {
		logf("%d definições de animação carregadas", len(g.animDefs))
	}
	// catálogo de lojas: merge não-destrutivo
	g.shopDefs, _ = store.LoadAllShops()
	if g.shopDefs == nil {
		g.shopDefs = make(map[int32]*ShopDef)
	}
	shSeeded := 0
	for num, d := range defaultShopDefs() {
		if g.shopDefs[num] == nil {
			g.shopDefs[num] = d
			_ = store.SaveShop(num, d)
			shSeeded++
		}
	}
	if shSeeded > 0 {
		logf("lojas base adicionadas (%d); total %d", shSeeded, len(g.shopDefs))
	} else {
		logf("%d definições de loja carregadas", len(g.shopDefs))
	}
	// catálogo de quests: merge não-destrutivo (garante a quest base)
	g.questDefs, _ = store.LoadAllQuests()
	if g.questDefs == nil {
		g.questDefs = make(map[int32]*QuestDef)
	}
	qSeeded := 0
	for num, d := range defaultQuestDefs() {
		if g.questDefs[num] == nil {
			g.questDefs[num] = d
			_ = store.SaveQuest(num, d)
			qSeeded++
		}
	}
	if qSeeded > 0 {
		logf("quests base adicionadas (%d); total %d", qSeeded, len(g.questDefs))
	} else {
		logf("%d definições de quest carregadas", len(g.questDefs))
	}
	// catálogo de classes jogáveis (merge não-destrutivo)
	g.classDefs, _ = store.LoadAllClasses()
	if g.classDefs == nil {
		g.classDefs = make(map[int32]*ClassDef)
	}
	cSeeded := 0
	for num, d := range defaultClassDefs() {
		if g.classDefs[num] == nil {
			g.classDefs[num] = d
			_ = store.SaveClass(num, d)
			cSeeded++
		}
	}
	logf("%d definições de classe (%d novas)", len(g.classDefs), cSeeded)
	// catálogo de clãs (merge não-destrutivo; substitui o conceito de vila)
	g.clanDefs, _ = store.LoadAllClans()
	if g.clanDefs == nil {
		g.clanDefs = make(map[int32]*ClanDef)
	}
	clSeeded := 0
	for num, d := range defaultClanDefs() {
		if g.clanDefs[num] == nil {
			g.clanDefs[num] = d
			_ = store.SaveClan(num, d)
			clSeeded++
		}
	}
	logf("%d definicoes de cla (%d novas)", len(g.clanDefs), clSeeded)
	// catálogo de transformações (merge não-destrutivo)
	g.transformDefs, _ = store.LoadAllTransforms()
	if g.transformDefs == nil {
		g.transformDefs = make(map[int32]*TransformDef)
	}
	for num, d := range defaultTransformDefs() {
		if g.transformDefs[num] == nil {
			g.transformDefs[num] = d
			_ = store.SaveTransform(num, d)
		}
	}
	logf("%d definições de transformação carregadas", len(g.transformDefs))
	// catálogo de invocações (merge não-destrutivo)
	g.summonDefs, _ = store.LoadAllSummons()
	if g.summonDefs == nil {
		g.summonDefs = make(map[int32]*SummonDef)
	}
	for num, d := range defaultSummonDefs() {
		if g.summonDefs[num] == nil {
			g.summonDefs[num] = d
			_ = store.SaveSummon(num, d)
		}
	}
	logf("%d definições de invocação carregadas", len(g.summonDefs))
	// catálogo de recursos coletáveis (merge não-destrutivo)
	g.resourceDefs, _ = store.LoadAllResources()
	if g.resourceDefs == nil {
		g.resourceDefs = make(map[int32]*ResourceDef)
	}
	for num, d := range defaultResourceDefs() {
		if g.resourceDefs[num] == nil {
			g.resourceDefs[num] = d
			_ = store.SaveResource(num, d)
		}
	}
	logf("%d definições de recurso carregadas", len(g.resourceDefs))
	// catálogo de receitas de craft (merge não-destrutivo)
	g.craftDefs, _ = store.LoadAllCrafts()
	if g.craftDefs == nil {
		g.craftDefs = make(map[int32]*CraftDef)
	}
	for num, d := range defaultCraftDefs() {
		if g.craftDefs[num] == nil {
			g.craftDefs[num] = d
			_ = store.SaveCraft(num, d)
		}
	}
	logf("%d definições de craft carregadas", len(g.craftDefs))
	// catálogo de climas customizados (editor de Clima)
	g.weatherDefs, _ = store.LoadAllWeathers()
	if g.weatherDefs == nil {
		g.weatherDefs = make(map[int32]*WeatherDef)
	}
	logf("%d climas customizados carregados", len(g.weatherDefs))
	// catálogo de dojutsus (DB + merge não-destrutivo dos defaults)
	g.dojutsuDefs, _ = store.LoadAllDojutsus()
	if g.dojutsuDefs == nil {
		g.dojutsuDefs = make(map[int32]*DojutsuDef)
	}
	for num, d := range defaultDojutsuDefs() {
		if g.dojutsuDefs[num] == nil {
			g.dojutsuDefs[num] = d
			_ = store.SaveDojutsu(num, d)
		}
	}
	// árvore de passivas (EA/HP/cooldown), editável e expansível
	g.passiveDefs, _ = store.LoadAllPassives()
	if g.passiveDefs == nil {
		g.passiveDefs = make(map[int32]*PassiveDef)
	}
	for num, d := range defaultPassiveDefs() {
		if g.passiveDefs[num] == nil {
			g.passiveDefs[num] = d
			_ = store.SavePassive(num, d)
		}
	}
	// defs visuais de sprite (grade/escala): só o que o usuário definiu; o resto
	// fica em modo automático no cliente. Sem seed.
	g.spriteDefs, _ = store.LoadAllSprites()
	if g.spriteDefs == nil {
		g.spriteDefs = make(map[int32]*SpriteDef)
	}
	logf("%d definições de sprite carregadas", len(g.spriteDefs))
	// admin/acesso via env (config simples; vira options.ini depois)
	g.adminLogins = make(map[string]bool)
	for _, name := range strings.Split(os.Getenv("MUGETSU_ADMINS"), ",") {
		if n := strings.TrimSpace(strings.ToLower(name)); n != "" {
			g.adminLogins[n] = true
		}
	}
	if v, err := strconv.Atoi(os.Getenv("MUGETSU_GUEST_ACCESS")); err == nil && v >= 0 && v <= AccessCreator {
		g.guestAccess = byte(v)
	}
	return g
}

func (g *Game) post(c command) { g.cmds <- c }

func (g *Game) Run() {
	ticker := time.NewTicker(time.Second / tickRate)
	defer ticker.Stop()
	for {
		select {
		case c := <-g.cmds:
			g.handle(c)
		case <-ticker.C:
			g.tick()
		}
	}
}

func (g *Game) tick() {
	g.combatTick() // IA de NPC, regen, respawn (com throttle interno)
}

func (g *Game) handle(c command) {
	switch c.kind {
	case cJoin:
		g.join(c.c, c.name, c.sprite)
	case cMove:
		g.move(c.c, c.dir)
	case cDir:
		g.face(c.c, c.dir)
	case cReqMap:
		g.warpTo(c.c, c.mapNum)
	case cWarpMap: // teleporte de admin
		if g.requireAccess(c.c, AccessMapper) {
			g.warpTo(c.c, c.mapNum)
		}
	case cSaveMap:
		if g.requireAccess(c.c, AccessMapper) {
			b := FromBytes(c.raw)
			num, m := ReadMap(b)
			g.saveMap(c.c, num, m)
		}
	case cLeave:
		g.leave(c.c)
	case cNewAccount:
		g.newAccount(c.c, c.login, c.pass, c.secret)
	case cLogin:
		g.login(c.c, c.login, c.pass)
	case cAddChar:
		g.addChar(c.c, c.name, c.sex, c.class, c.sprite, c.vila, c.look)
	case cUseChar:
		g.useChar(c.c)
	case cLoginResult:
		g.loginResult(c.c, c.acc, c.ok, c.login)
	case cAccountResult:
		c.c.send(alertPacket(c.errMsg))
	case cAttack:
		g.attack(c.c)
	case cReqNpcs:
		c.c.send(g.npcDefsPacket())
	case cSaveNpc:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.saveNpc(c.npcDef)
		}
	case cReqItems:
		c.c.send(g.itemDefsPacket())
	case cSaveItem:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.saveItem(c.itemDef)
		}
	case cDropItem:
		g.dropItem(c.c, c.invSlot, c.amount)
	case cUseItem:
		g.useItem(c.c, c.invSlot)
	case cEquip:
		g.equipItem(c.c, c.invSlot)
	case cUnequip:
		g.unequipItem(c.c, c.eqSlot)
	case cUseStatPoint:
		g.useStatPoint(c.c, c.eqSlot)
	case cMoveInv:
		g.moveInv(c.c, c.invSlot, c.amount)
	case cReqSpells:
		c.c.send(g.spellDefsPacket())
	case cSaveSpell:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.saveSpell(c.spellDef)
		}
	case cCastSpell:
		g.castSpell(c.c, c.invSlot)
	case cReqAnims:
		c.c.send(g.animDefsPacket())
	case cSaveAnim:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.saveAnim(c.animDef)
		}
	case cReqShops:
		c.c.send(g.shopDefsPacket())
	case cSaveShop:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.saveShop(c.shopDef)
		}
	case cReqSprites:
		c.c.send(g.spriteDefsPacket())
	case cSaveSprite:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.saveSprite(c.spriteDef)
			g.broadcast(g.spriteDefsPacket()) // todos veem o novo tamanho na hora
		}
	case cSetSprite:
		g.setSprite(c.c, c.sprite)
	case cAdmin:
		g.adminCmd(c.c, c.admAction, c.invSlot, c.amount, c.message)
	case cReqTops:
		g.sendTops(c.c, c.eqSlot)
	case cTogglePK:
		g.togglePK(c.c)
	case cReqQuests:
		c.c.send(g.questDefsPacket())
	case cSaveQuest:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.saveQuest(c.questDef)
			g.broadcast(g.questDefsPacket()) // todos veem o catálogo novo
		}
	case cQuestAccept:
		g.startQuest(c.c, c.invSlot)
	case cReqTransforms:
		c.c.send(g.transformDefsPacket())
	case cSaveTransform:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.saveTransform(c.transformDef)
			g.broadcast(g.transformDefsPacket())
		}
	case cTransform:
		g.doTransform(c.c, c.invSlot)
	case cReqSummons:
		c.c.send(g.summonDefsPacket())
	case cSaveSummon:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.saveSummon(c.summonDef)
			g.broadcast(g.summonDefsPacket())
		}
	case cSummon:
		g.doSummon(c.c, c.invSlot)
	case cReqResources:
		c.c.send(g.resourceDefsPacket())
	case cSaveResource:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.saveResource(c.resourceDef)
			g.broadcast(g.resourceDefsPacket()) // todos veem o novo gráfico/stats
		}
	case cReqCrafts:
		c.c.send(g.craftDefsPacket())
	case cSaveCraft:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.saveCraft(c.craftDef)
			g.broadcast(g.craftDefsPacket())
		}
	case cCraft:
		g.doCraft(c.c, c.invSlot)
	case cDojutsu:
		g.doDojutsu(c.c, c.invSlot)
	case cShutdown:
		g.saveAllPlayers()
		if c.done != nil {
			close(c.done)
		}
	case cInteract:
		g.interact(c.c)
	case cBuyItem:
		g.buyItem(c.c, c.invSlot)
	case cSellItem:
		g.sellItem(c.c, c.invSlot)
	case cCloseShop:
		g.closeShop(c.c)
	case cDeposit:
		g.depositItem(c.c, c.invSlot, c.amount)
	case cWithdraw:
		g.withdrawItem(c.c, c.invSlot, c.amount)
	case cChangeBankSlots:
		g.changeBankSlots(c.c, c.invSlot, c.amount)
	case cCloseBank:
		g.closeBank(c.c)
	case cChat:
		g.handleChat(c.c, c.eqSlot, c.message)
	case cPartyInvite:
		g.partyInvite(c.c, c.invSlot)
	case cPartyAccept:
		g.partyAccept(c.c)
	case cPartyDecline:
		g.partyDecline(c.c)
	case cPartyLeave:
		g.partyLeave(c.c)
	case cTradeRequest:
		g.tradeRequest(c.c, c.invSlot)
	case cTradeAccept:
		g.tradeAccept(c.c)
	case cTradeAdd:
		g.tradeAdd(c.c, c.invSlot, c.amount)
	case cTradeRemove:
		g.tradeRemove(c.c, c.invSlot)
	case cTradeConfirm:
		g.tradeConfirm(c.c)
	case cTradeCancel:
		g.tradeCancel(c.c)
	case cFriend:
		g.handleFriend(c.c, c.eqSlot, c.name)
	case cPrivateMsg:
		g.handlePrivateMsg(c.c, c.name, c.message)
	case cIgnore:
		g.handleIgnore(c.c, c.eqSlot, c.name)
	case cHotbarChange:
		g.hotbarChange(c.c, c.invSlot, c.eqSlot, c.amount)
	case cHotbarUse:
		g.hotbarUse(c.c, c.invSlot)
	case cOrg:
		g.handleOrg(c.c, c.eqSlot, c.name)
	case cReqClasses:
		c.c.send(g.classDefsPacket())
	case cSaveClass:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.saveClass(c.classDef)
			g.broadcast(g.classDefsPacket()) // todos veem o catálogo novo
		}
	case cReqClans:
		c.c.send(g.clanDefsPacket())
	case cSaveClan:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.saveClan(c.clanDef)
			g.broadcast(g.clanDefsPacket()) // todos veem o catálogo novo
		}
	case cDuel:
		switch c.eqSlot {
		case DuelChallenge:
			g.duelChallenge(c.c, c.invSlot)
		case DuelAccept:
			g.duelAccept(c.c)
		case DuelDecline:
			g.duelDecline(c.c)
		}
	case cReqDojutsus:
		c.c.send(g.dojutsuDefsPacket())
	case cSaveDojutsu:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.saveDojutsu(c.dojutsuDef)
			g.broadcast(g.dojutsuDefsPacket())
		}
	case cReqWeathers:
		c.c.send(g.weatherDefsPacket())
	case cSaveWeather:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.saveWeather(c.weatherDef)
			g.broadcast(g.weatherDefsPacket()) // todos veem o clima novo na hora
		}
	case cTarget:
		if p := g.byClient[c.c]; p != nil {
			p.targetIdx = int(c.invSlot) // validado no USO (targetOf)
		}
	case cReqPassives:
		c.c.send(g.passiveDefsPacket())
		if p := g.byClient[c.c]; p != nil {
			p.send(g.passivesPacket(p))
		}
	case cSavePassive:
		if g.requireAccess(c.c, AccessDeveloper) {
			g.savePassive(c.passiveDef)
			g.broadcast(g.passiveDefsPacket())
		}
	case cAllocPassive:
		g.allocPassive(c.c, c.invSlot, c.amount)
	case cResetPassives:
		g.resetPassives(c.c)
	}
}

// saveNpc atualiza a definição (em memória, p/ os NPCs vivos verem) e persiste.
func (g *Game) saveNpc(d *NpcDef) {
	if d == nil || d.Num < 1 || d.Num > MaxNpcs {
		return
	}
	if existing := g.npcDefs[d.Num]; existing != nil {
		*existing = *d // muta no lugar (NPCs vivos referenciam este ponteiro)
	} else {
		g.npcDefs[d.Num] = d
	}
	cp := *g.npcDefs[d.Num]
	store := g.store
	go func() {
		if err := store.SaveNpc(cp.Num, &cp); err != nil {
			logf("erro salvando npc %d: %v", cp.Num, err)
		}
	}()
	logf("NPC %d (%s) salvo", d.Num, d.Name)
}

// saveItem atualiza a definição do item (em memória) e persiste de forma async.
func (g *Game) saveItem(d *ItemDef) {
	if d == nil || d.Num < 1 || d.Num > MaxItems {
		return
	}
	if existing := g.itemDefs[d.Num]; existing != nil {
		*existing = *d // muta no lugar
	} else {
		g.itemDefs[d.Num] = d
	}
	cp := *g.itemDefs[d.Num]
	store := g.store
	go func() {
		if err := store.SaveItem(cp.Num, &cp); err != nil {
			logf("erro salvando item %d: %v", cp.Num, err)
		}
	}()
	logf("item %d (%s) salvo", d.Num, d.Name)
}

// ---- conta / login / personagem ----
// O acesso ao banco roda em goroutines WORKER (não bloqueia o loop do jogo);
// o resultado volta como comando.

func (g *Game) newAccount(c *Client, login, pass, secret string) {
	if !nameLegal(login) {
		c.send(alertPacket("Nome de conta inválido (3-20, letras/números/_)."))
		return
	}
	if len(pass) < minNameLen {
		c.send(alertPacket("Senha muito curta (mínimo 3)."))
		return
	}
	store := g.store
	go func() {
		msg := "Conta criada! Agora faça login."
		if err := store.CreateAccount(newAccountRecord(login, pass, secret)); err != nil {
			msg = err.Error()
		} else {
			logf("conta criada: %s", login)
		}
		g.post(command{kind: cAccountResult, c: c, errMsg: msg})
	}()
}

func (g *Game) login(c *Client, login, pass string) {
	if g.byClient[c] != nil || g.sessions[c] != nil {
		return // já logado nesta conexão
	}
	if g.onlineLogins[strings.ToLower(login)] {
		c.send(alertPacket("Esta conta já está online."))
		return
	}
	store := g.store
	go func() {
		acc, err := store.LoadAccount(login)
		ok := err == nil && acc.checkPassword(pass)
		g.post(command{kind: cLoginResult, c: c, acc: acc, ok: ok, login: login})
	}()
}

func (g *Game) loginResult(c *Client, acc *Account, ok bool, login string) {
	if g.byClient[c] != nil || g.sessions[c] != nil {
		return
	}
	if !ok {
		c.send(alertPacket("Login ou senha incorretos."))
		return
	}
	if g.onlineLogins[strings.ToLower(login)] {
		c.send(alertPacket("Esta conta já está online."))
		return
	}
	g.sessions[c] = acc
	c.send(loginOkPacket())
	if acc.Char != nil {
		g.enterGameFromChar(c, acc)
	} else {
		c.send(g.newCharPacket())
		c.send(g.clanDefsPacket()) // tela de criação escolhe o clã pelo catálogo
	}
	logf("login: %s", acc.Login)
}

// sanitizeLook valida a aparência vinda do cliente: nomes de arquivo simples
// (sem separador de caminho, tamanho limitado) e tom dentro da paleta. Retorna
// nil se a base for inválida (o personagem cai no modo sprite numérico).
func sanitizeLook(l *CharLook) *CharLook {
	if l == nil {
		return nil
	}
	clean := func(s string) string {
		if len(s) > 40 || strings.ContainsAny(s, "/\\") || strings.Contains(s, "..") {
			return ""
		}
		return s
	}
	l.Base, l.Hair, l.Eyes, l.Clothes = clean(l.Base), clean(l.Hair), clean(l.Eyes), clean(l.Clothes)
	if l.Base == "" {
		return nil
	}
	if l.Tone < 0 || l.Tone > 15 {
		l.Tone = 0
	}
	return l
}

func (g *Game) addChar(c *Client, name string, sex byte, class, sprite int32, vila byte, look *CharLook) {
	acc := g.sessions[c]
	if acc == nil || acc.Char != nil {
		return
	}
	if !nameLegal(name) {
		c.send(alertPacket("Nome inválido (3-20, letras/números/_)."))
		return
	}
	if g.charNames[strings.ToLower(name)] {
		c.send(alertPacket("Esse nome de personagem já existe."))
		return
	}
	// classe: precisa existir e ser selecionável; senão usa a 1ª válida
	def := g.classDefs[class]
	if def == nil || def.Name == "" || def.Locked != 0 {
		class = g.firstValidClass()
		def = g.classDefs[class]
	}
	sm, sx, sy := g.clanSpawn(vila) // nasce no ponto do clã (vila = id do clã)
	acc.Char = &Character{
		Name: name, Sex: sex, Class: class, Vila: vila,
		Level: 1, Map: sm, X: sx, Y: sy, Dir: DirDown,
	}
	if def != nil { // aplica stats/sprite/itens/técnicas da classe
		g.applyClass(acc.Char, def, sex, sprite)
	} else {
		acc.Char.Sprite = sprite
	}
	// clã: soma bônus de atributos, concede técnicas de clã e fixa o spawn
	g.applyClan(acc.Char, vila)
	// aparência em camadas: a classe entra SÓ com magias/atributos/itens — a
	// sprite da classe é descartada e o visual vem das camadas (base+tom+etc).
	if l := sanitizeLook(look); l != nil {
		acc.Char.Sprite = 1 // numérico neutro; l.Sprite marca o "não transformado"
		l.Sprite = 1
		acc.Char.Look = l
	}
	g.charNames[strings.ToLower(name)] = true
	g.saveAccountAsync(acc)
	logf("personagem criado: %s (conta %s)", name, acc.Login)
	g.enterGameFromChar(c, acc)
}

func (g *Game) useChar(c *Client) {
	if acc := g.sessions[c]; acc != nil && acc.Char != nil && g.byClient[c] == nil {
		g.enterGameFromChar(c, acc)
	}
}

func (g *Game) saveAccountAsync(acc *Account) {
	snap := acc.snapshot() // cópia no ator: a goroutine marshala sem race
	store := g.store
	go func() {
		if err := store.SaveAccount(snap); err != nil {
			logf("erro salvando conta %s: %v", snap.Login, err)
		}
	}()
}

// saveAllPlayers persiste todos os jogadores logados de forma SÍNCRONA. Roda na
// goroutine do jogo (durante o shutdown), então não há mutação concorrente do
// estado — seguro serializar direto.
func (g *Game) saveAllPlayers() {
	n := 0
	for _, p := range g.players {
		if p.writeToChar() {
			if err := g.store.SaveAccount(p.account); err != nil {
				logf("erro salvando conta %s no shutdown: %v", p.account.Login, err)
			} else {
				n++
			}
		}
	}
	logf("shutdown: %d jogador(es) salvos", n)
}

// Shutdown pede ao ator que salve todos os jogadores e espera concluir (com
// timeout de segurança). Chamado pelo handler de sinal (SIGINT/SIGTERM).
func (g *Game) Shutdown() {
	done := make(chan struct{})
	g.post(command{kind: cShutdown, done: done})
	select {
	case <-done:
	case <-time.After(5 * time.Second):
		logf("shutdown: timeout ao salvar jogadores")
	}
}

// ---- interest management ----
func (g *Game) addToMap(p *Player, mapNum int32) {
	set := g.mapPlayers[mapNum]
	if set == nil {
		set = make(map[*Player]struct{})
		g.mapPlayers[mapNum] = set
	}
	set[p] = struct{}{}
}

func (g *Game) removeFromMap(p *Player) {
	if set := g.mapPlayers[p.mapNum]; set != nil {
		delete(set, p)
		if len(set) == 0 {
			delete(g.mapPlayers, p.mapNum)
		}
	}
}

// envia para todos no mapa (opcionalmente menos um)
func (g *Game) toMap(mapNum int32, framed []byte, except *Player) {
	for p := range g.mapPlayers[mapNum] {
		if p != except {
			p.client.send(framed)
		}
	}
}

// envia o mesmo pacote (já enquadrado) p/ todos os jogadores no mundo.
func (g *Game) broadcast(framed []byte) {
	for _, p := range g.players {
		p.client.send(framed)
	}
}

// ---- handlers ----

// join = entrada de CONVIDADO (efêmero, sem conta/persistência).
func (g *Game) join(c *Client, name string, sprite int32) {
	if g.byClient[c] != nil {
		return
	}
	if name == "" {
		name = "Convidado"
	}
	if sprite <= 0 {
		sprite = 1
	}
	g.enterGame(c, nil, name, sprite, StartMap, StartX, StartY, DirDown, nil)
}

func (g *Game) enterGameFromChar(c *Client, acc *Account) {
	ch := acc.Char
	// volta na última posição salva, EXCETO se o último mapa era zona perigosa
	// (Moral 0): nesse caso nasce no ponto do clã (evita reaparecer em pleno PvP).
	mapNum, x, y, dir := ch.Map, ch.X, ch.Y, ch.Dir
	if m := g.world.GetMap(mapNum); m == nil || m.Moral == 0 {
		mapNum, x, y = g.clanSpawn(ch.Vila)
		dir = DirDown
	}
	if g.enterGame(c, acc, ch.Name, ch.Sprite, mapNum, x, y, dir, ch.Look) {
		g.onlineLogins[strings.ToLower(acc.Login)] = true
	}
}

// setSprite troca a sprite do próprio player (cosmético) e avisa o mapa.
// O cliente valida se a sprite existe nos assets; aqui só garantimos >= 1.
func (g *Game) setSprite(c *Client, sprite int32) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	if sprite < 1 {
		sprite = 1
	}
	if p.sprite == sprite {
		return
	}
	p.sprite = sprite
	// persiste no personagem (contas; convidado é efêmero)
	if p.account != nil && p.account.Char != nil {
		p.account.Char.Sprite = sprite
		g.saveAccountAsync(p.account)
	}
	// o próprio e todos no mapa passam a ver a nova sprite
	p.send(playerDataPacket(p))
	g.toMap(p.mapNum, playerDataPacket(p), p)
}

// allocSlot retorna o menor índice livre em 1..MaxPlayers (0 = servidor cheio).
func (g *Game) allocSlot() int {
	for i := 1; i <= MaxPlayers; i++ {
		if g.players[i] == nil {
			return i
		}
	}
	return 0
}

// enterGame cria o Player no mundo e sincroniza interesse (guest ou de conta).
// Retorna false se não houver slot livre (servidor cheio).
func (g *Game) enterGame(c *Client, acc *Account, name string, sprite, mapNum, x, y int32, dir byte, look *CharLook) bool {
	idx := g.allocSlot()
	if idx == 0 {
		c.send(alertPacket("Servidor cheio. Tente novamente mais tarde."))
		return false
	}
	name = strings.TrimSpace(name)
	if name == "" {
		name = "Player"
	}
	if sprite < 1 {
		sprite = 1
	}
	if mapNum < 1 || mapNum > MaxMaps {
		mapNum = StartMap
	}
	if !validDir(dir) {
		dir = DirDown
	}
	m := g.world.GetMap(mapNum)
	if x < 0 || x > int32(m.MaxX) {
		x = StartX
		if x > int32(m.MaxX) {
			x = int32(m.MaxX)
		}
	}
	if y < 0 || y > int32(m.MaxY) {
		y = StartY
		if y > int32(m.MaxY) {
			y = int32(m.MaxY)
		}
	}
	p := &Player{index: idx, client: c, account: acc,
		name: name, sprite: sprite, look: look, mapNum: mapNum, x: x, y: y, dir: dir,
		_game: g, _account: acc}
	g.initVitals(p, acc)
	g.initStats(p, acc)
	g.initInventory(p, acc)
	g.initSpells(p, acc)
	g.unlockClassSpells(p, false)
	g.initHotbar(p, acc) // 12 slots de itens/técnicas
	g.initNip(p, acc)    // identidade NIP: vila, rank, elementos, acesso, PvP, VIP
	g.initQuests(p, acc) // progresso de missões
	g.initPassives(p, acc)
	g.recalcVitals(p) // HP/MP finais baseados nos stats
	g.players[idx] = p
	if idx > g.highIndex {
		g.highIndex = idx
	}
	g.byClient[c] = p
	g.addToMap(p, p.mapNum)

	p.send(helloOk(idx))
	p.send(mapDataPacket(p.mapNum, g.world.GetMap(p.mapNum)))
	p.send(playerXY(p))
	p.send(playerDataPacket(p)) // o próprio jogador aprende seu nome/sprite
	p.send(vitalsPacket(p))
	g.sendWornEq(p)            // equipamento visual
	g.sendStats(p)             // stats + pontos
	p.send(g.itemDefsPacket()) // catálogo de itens (nomes/ícones p/ inventário e loja)
	p.send(inventoryPacket(p))
	p.send(g.spellsPacket(p))       // spells aprendidas (livro)
	p.send(hotbarPacket(p))         // hotbar (12 slots de itens/técnicas)
	p.send(g.animDefsPacket())      // catálogo de animações (preview/playback)
	p.send(g.spriteDefsPacket())    // defs visuais de sprite (grade/escala)
	g.sendCharInfo(p)               // ficha NIP (vila/rank/elementos/acesso/PvP/VIP)
	p.send(g.questDefsPacket())     // catálogo de quests (nomes/tarefas p/ o log)
	p.send(g.questLogPacket(p))     // progresso de missões do player
	p.send(g.transformDefsPacket()) // catálogo de transformações
	p.send(g.summonDefsPacket())    // catálogo de invocações
	p.send(g.resourceDefsPacket())  // catálogo de recursos (gráficos p/ render)
	p.send(g.craftDefsPacket())     // catálogo de receitas de craft
	p.send(g.dojutsuDefsPacket())   // catálogo de dojutsus (painel Especiais)
	p.send(g.weatherDefsPacket())   // catálogo de climas customizados
	p.send(g.clanDefsPacket())      // catálogo de clãs (nomes p/ ficha/ranking + editor)
	p.send(g.passiveDefsPacket())   // catálogo de passivas
	p.send(g.passivesPacket(p))     // pontos/alocações da árvore
	p.send(g.friendsPacket(p))      // lista de amigos com status online
	// NPC/Spell são pedidos pelo cliente ao entrar (C_REQUEST_NPCS/SPELLS) p/
	// popular os catálogos globais (NpcDB/SpellDB) usados nos seletores por nome.
	g.spawnMapItems(p.mapNum) // itens de tile (AttrItem) no chão
	p.send(g.mapItemsPacket(p.mapNum))
	for other := range g.mapPlayers[p.mapNum] {
		if other != p && !other.invisible {
			c.send(playerDataPacket(other))
			p.send(mapWornEqPacket(other)) // vê equip dos outros
		}
	}
	g.toMap(p.mapNum, playerDataPacket(p), p)
	g.toMap(p.mapNum, mapWornEqPacket(p), p) // outros veem teu equip
	// NPCs do mapa
	g.spawnMapNpcs(p.mapNum)
	if npcs := g.mapNpcs[p.mapNum]; npcs != nil {
		p.send(npcDataPacket(npcs))
	}
	// recursos coletáveis do mapa
	g.spawnMapResources(p.mapNum)
	p.send(g.mapResourcesPacket(p.mapNum))
	g.notifyFriendsOf(p.name) // amigos online veem que entrei
	logf("%s entrou (slot %d) no mapa %d (%d online)", name, idx, p.mapNum, len(g.players))
	g.applyDebugHooks(p)
	return true
}

// applyDebugHooks: itens/loja/banco de exemplo via env (p/ testes e smoke).
func (g *Game) applyDebugHooks(p *Player) {
	if os.Getenv("MUGETSU_DEBUG_ITEMS") != "" {
		g.giveItem(p, 1, 1)   // Kunai (arma)
		g.giveItem(p, 4, 1)   // Colete Ninja (armadura)
		g.giveItem(p, 5, 1)   // Bandana de Ferro (capacete)
		g.giveItem(p, 6, 1)   // Protetor de Braço (escudo)
		g.giveItem(p, 2, 5)   // 5 Poções de Vida
		g.giveItem(p, 7, 3)   // 3 Poções de Chakra
		g.giveItem(p, 3, 250) // 250 Ryo
		p.points = 5
		g.sendStats(p)
	}
	if os.Getenv("MUGETSU_OPEN_SHOP") != "" {
		g.openShop(p, 1)
	}
	if os.Getenv("MUGETSU_OPEN_BANK") != "" {
		g.openBank(p)
	}
}

// walkStepMs: tempo base de 1 passo no cliente (WALK_SPEED 160px/s ÷ 32px).
// Usado só para aplicar a desaceleração da aura Mugen no lado do servidor.
const walkStepMs = 200

func (g *Game) move(c *Client, dir byte) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	if !validDir(dir) {
		p.send(playerXY(p))
		return
	}
	if p.isStunned() { // atordoado: trava no lugar e corrige o cliente
		p.send(playerXY(p))
		return
	}
	// aura Mugen: desacelerado, o passo tem intervalo mínimo maior (o cliente é
	// avisado via S_SLOWED e anda devagar; isto é a garantia do lado do servidor)
	now := nowMs()
	if pct := g.updateSlowState(p); pct > 0 {
		min := int64(walkStepMs*(100+pct)/100) * 9 / 10 // 10% de folga p/ jitter
		if now-p.lastStepMs < min {
			p.send(playerXY(p))
			return
		}
	}
	if p.inShop > 0 { // andar fecha a loja
		p.inShop = 0
		p.send(closeShopPacket())
	}
	if p.inBank { // andar fecha o banco
		p.inBank = false
		p.send(closeBankPacket())
	}
	p.dir = dir
	m := g.world.GetMap(p.mapNum)
	nx, ny := TargetTile(int(p.x), int(p.y), dir)

	// fora da borda: warpa se houver link
	if !m.InBounds(nx, ny) {
		if link := m.LinkFor(dir); link > 0 {
			nm := g.world.GetMap(link)
			ex, ey := int(p.x), int(p.y)
			switch dir {
			case DirUp:
				ey = int(nm.MaxY)
			case DirDown:
				ey = 0
			case DirLeft:
				ex = int(nm.MaxX)
			case DirRight:
				ex = 0
			}
			g.warp(p, link, ex, ey)
		} else {
			if !p.invisible {
				g.toMap(p.mapNum, playerDirPacket(p), p)
			}
		}
		return
	}
	// colisão (parede), recurso (stamp) ou domínio de outro jogador: corrige o cliente
	if m.Blocked(int(p.x), int(p.y), dir, nx, ny) || g.resourceBlocked(p.mapNum, int32(nx), int32(ny)) ||
		g.domainBlocked(p, p.mapNum, int32(nx), int32(ny)) {
		p.send(playerXY(p))
		if !p.invisible {
			g.toMap(p.mapNum, playerDirPacket(p), p)
		}
		return
	}
	// tranca (Key): só passa com o item-chave (Data1); Data2==1 consome ao passar
	if m.InBounds(nx, ny) {
		if t := m.Tiles[nx][ny]; t.Type == AttrKey && t.Data1 > 0 {
			if g.countItem(p, t.Data1) <= 0 {
				nm := "uma chave"
				if def := g.itemDefs[t.Data1]; def != nil {
					nm = def.Name
				}
				p.send(actionMsg("Trancado! Precisa de "+nm, p.x, p.y, colRed))
				p.send(playerXY(p))
				if !p.invisible {
					g.toMap(p.mapNum, playerDirPacket(p), p)
				}
				return
			}
			if t.Data2 == 1 {
				g.removeItemNum(p, t.Data1, 1)
				p.send(actionMsg("Destrancou!", p.x, p.y, colGreen))
			}
		}
	}
	p.x, p.y = int32(nx), int32(ny)
	p.lastStepMs = now // cadência do passo (base da desaceleração do Mugen)

	// efeitos do tile pisado (Warp/Door/Heal/Trap/Slide). Se mudou de posição/
	// mapa (warp/door/slide/morte), ele já tratou o broadcast.
	if g.onStepTile(p, 0) {
		return
	}
	// rastro de dash armado ("dano ao passar"): detona no pisão; morte/warp
	// interrompe o fluxo normal (o kill já cuidou do broadcast)
	if g.checkDashTrail(p) {
		return
	}
	// movimento normal: os outros do mapa animam (invisível não anuncia)
	if !p.invisible {
		g.toMap(p.mapNum, playerMovePacket(p), p)
	}
	// pegou item do chão?
	g.tryPickup(p)
}

func (g *Game) face(c *Client, dir byte) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	if !validDir(dir) {
		return
	}
	if p.isStunned() { // atordoado: nem vira
		return
	}
	p.dir = dir
	g.toMap(p.mapNum, playerDirPacket(p), p)
}

// warp leva o jogador para outro mapa, na posição (x,y), re-sincronizando interesse.
func (g *Game) warp(p *Player, newMap int32, x, y int) {
	old := p.mapNum
	g.cancelDuel(p)              // duelo não atravessa mapas
	g.removePet(p)               // a invocação não acompanha entre mapas (some ao warpar)
	g.removePlayerProjectiles(p) // projéteis em voo não seguem o dono entre mapas
	g.removeFromMap(p)
	g.toMap(old, playerLeftPacket(p.index), p)

	nm := g.world.GetMap(newMap)
	if x < 0 {
		x = 0
	}
	if y < 0 {
		y = 0
	}
	if x > int(nm.MaxX) {
		x = int(nm.MaxX)
	}
	if y > int(nm.MaxY) {
		y = int(nm.MaxY)
	}
	p.mapNum, p.x, p.y = newMap, int32(x), int32(y)
	if p.domainRecastLockMap != 0 && p.domainRecastLockMap != newMap {
		p.domainRecastLockMap = 0
	}
	g.addToMap(p, newMap)

	p.send(mapDataPacket(newMap, nm))
	p.send(playerXY(p))
	p.send(vitalsPacket(p))
	g.sendWornEq(p)
	g.sendStats(p)
	g.spawnMapItems(newMap) // itens de tile (AttrItem) no chão
	p.send(g.mapItemsPacket(newMap))
	for other := range g.mapPlayers[newMap] {
		if other != p && !other.invisible {
			p.client.send(playerDataPacket(other))
			p.client.send(mapWornEqPacket(other))
		}
	}
	if !p.invisible {
		g.toMap(newMap, playerDataPacket(p), p)
		g.toMap(newMap, mapWornEqPacket(p), p)
	}
	g.spawnMapNpcs(newMap)
	if npcs := g.mapNpcs[newMap]; npcs != nil {
		p.send(npcDataPacket(npcs))
	}
	g.spawnMapResources(newMap)
	p.send(g.mapResourcesPacket(newMap))
	// domínio acompanha o dono: reemite a anim de permanência no novo mapa
	if p.domain != nil {
		if rem := p.domain.endsAtMs - nowMs(); rem > 0 {
			p.domain.fixedX, p.domain.fixedY = p.x, p.y // re-ancora a anim no novo mapa
			if def := g.spellDefs[p.domain.spellNum]; def != nil {
				g.toMap(newMap, domainStartPacket(p, def, rem), nil)
			}
		}
	}
	// overlay de colisão de domínios: quem entra no mapa precisa do estado atual
	// (com os previews das arenas); se um DONO de domínio trocou de mapa, os
	// dois mapas mudaram de estado
	g.sendDomainClashState(p, newMap)
	if p.domain != nil && old != newMap {
		g.refreshDomainClash(old)
		g.refreshDomainClash(newMap)
	}
	g.questOnMap(p, newMap) // tarefas "chegar ao mapa"
}

// admin warp / browse de mapa (editor) — move o jogador para o mapa pedido.
func (g *Game) warpTo(c *Client, mapNum int32) {
	p := g.byClient[c]
	if p == nil || mapNum < 1 || mapNum > MaxMaps {
		return
	}
	g.warp(p, mapNum, int(p.x), int(p.y))
}

func (g *Game) saveMap(c *Client, num int32, m *Map) {
	if m == nil || num < 1 || num > MaxMaps {
		return
	}
	if err := g.world.SaveMap(num, m); err != nil {
		logf("erro salvando mapa %d: %v", num, err)
		return
	}
	logf("mapa %d salvo (rev %d)", num, m.Revision)
	// confirma para quem salvou e reenvia o mapa para todos nele (veem a edição)
	out := NewBuffer()
	out.WriteInt32(S_MAP_SAVED)
	out.WriteInt32(num)
	if p := g.byClient[c]; p != nil {
		p.send(frame(out))
	}
	g.toMap(num, mapDataPacket(num, m), nil)
	// re-spawna os NPCs (tiles NpcSpawn podem ter mudado) e reenvia a lista
	delete(g.spawnedMaps, num)
	delete(g.mapNpcs, num)
	g.spawnMapNpcs(num)
	g.toMap(num, npcDataPacket(g.mapNpcs[num]), nil)
	// re-spawna os recursos (tiles RESOURCE podem ter mudado) e reenvia a lista
	delete(g.resourceSpawnedMaps, num)
	delete(g.mapResources, num)
	g.spawnMapResources(num)
	g.toMap(num, g.mapResourcesPacket(num), nil)
	// re-spawna os itens de tile (AttrItem) e reenvia a lista do chão
	delete(g.itemSpawnedMaps, num)
	g.mapItems[num] = nil
	g.spawnMapItems(num)
	g.toMap(num, g.mapItemsPacket(num), nil)
	// invalida o cache de preview desta arena (tela dividida) em todos os
	// players — senão quem já recebeu vê a versão antiga até relogar
	for _, pl := range g.players {
		delete(pl.sentPreviews, num)
	}
}

func (g *Game) leave(c *Client) {
	if acc := g.sessions[c]; acc != nil {
		delete(g.onlineLogins, strings.ToLower(acc.Login))
		delete(g.sessions, c)
	}
	p := g.byClient[c]
	if p == nil {
		c.close()
		return
	}
	g.removeFromParty(p)         // sai do grupo ao desconectar
	g.cancelDuel(p)              // encerra duelo/convite ao desconectar
	g.removePet(p)               // dispensa a invocação ativa
	g.removePlayerProjectiles(p) // encerra projéteis em voo do player
	g.removePlayerEffects(p)     // encerra DoT/HoT do/no player
	// encerra o PRÓPRIO domínio (devolve o oponente teleportado, limpa escudos
	// pareados/embate e o overlay de colisão — senão a arena fica presa p/ todos)
	g.endDomain(p)
	// se p era o TELEPORTADO de um domínio alheio, restaura a posição de origem
	// ANTES de salvar (senão o personagem grava a posição dentro da arena) e
	// desvincula o alvo (o índice pode ser reutilizado por outro login)
	for _, o := range g.players {
		if d := o.domain; d != nil && d.teleported && d.targetIdx == p.index {
			p.mapNum, p.x, p.y = d.tgtMap, d.tgtX, d.tgtY
			d.targetIdx = 0
		}
		if o.targetIdx == p.index {
			o.targetIdx = 0 // alvo explícito: o slot pode ser reutilizado por outro login
		}
	}
	if p.tradeWith != nil {
		g.endTrade(p) // cancela troca em andamento (devolve itens)
	}
	// salva a posição do personagem (persistência)
	if p.writeToChar() {
		g.saveAccountAsync(p.account)
	}
	g.removeFromMap(p)
	g.toMap(p.mapNum, playerLeftPacket(p.index), p)
	delete(g.players, p.index)
	if p.index == g.highIndex {
		g.recomputeHighIndex()
	}
	delete(g.byClient, c)
	c.close()
	g.notifyFriendsOf(p.name) // amigos online veem que saí (já removido = offline)
	logf("%s saiu (slot %d) (%d online)", p.name, p.index, len(g.players))
}

// recomputeHighIndex recalcula o maior slot em uso (após uma saída).
func (g *Game) recomputeHighIndex() {
	g.highIndex = 0
	for i := range g.players {
		if i > g.highIndex {
			g.highIndex = i
		}
	}
}

// writeToChar copia o estado vivo do player para o Character persistente.
// Retorna false se for convidado (sem conta). Deve rodar na goroutine do jogo.
func (p *Player) writeToChar() bool {
	if p.account == nil || p.account.Char == nil {
		return false
	}
	ch := p.account.Char
	ch.Map, ch.X, ch.Y, ch.Dir = p.mapNum, p.x, p.y, p.dir
	// transformação não persiste: salva o sprite ORIGINAL, nunca o da forma
	// transformada (senão a forma "gruda" como base no próximo login). Vale para
	// o catálogo (p.transform) e para transformações por spell (buff com sprite).
	if (p.transform != 0 || p.hasSpriteBuff()) && p.baseSprite > 0 {
		ch.Sprite = p.baseSprite
	} else {
		ch.Sprite = p.sprite
	}
	ch.Level, ch.Exp, ch.HP, ch.MP = p.level, p.exp, p.hp, p.mp
	ch.Ear = p.ear
	ch.Inventory = p.inv
	ch.Stats = p.stats
	ch.Points = p.points
	ch.HpPoints, ch.EaPoints = p.hpPoints, p.eaPoints
	ch.EarPoints = p.earPoints
	ch.RefinePts = p.refinePoints
	ch.Equipment = p.equip
	ch.Spells = p.spells
	ch.Hotbar = p.hotbar
	ch.PassivePoints = p.passivePoints
	ch.Passives = append(ch.Passives[:0], p.passives...)
	// identidade NIP
	ch.Access, ch.Rank, ch.Vila = p.access, p.rank, p.vila
	ch.Org, ch.OrgAccess = p.org, p.orgAccess
	ch.Elements = p.elements
	ch.PKMode, ch.PvPWins, ch.PvPLosses, ch.VIPUntil = p.pkMode, p.pvpWins, p.pvpLosses, p.vipUntil
	ch.PKPoints, ch.HeroPoints = p.pkPoints, p.heroPoints
	ch.Quests = ch.Quests[:0]
	for _, qp := range p.quests {
		ch.Quests = append(ch.Quests, *qp)
	}
	return true
}

// ---- builders de pacote (conta) ----
func alertPacket(msg string) []byte {
	b := NewBuffer()
	b.WriteInt32(S_ALERT)
	b.WriteString(msg)
	return frame(b)
}

func loginOkPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_LOGIN_OK)
	return frame(b)
}

// ---- construtores de pacote (já enquadrados) ----
func helloOk(idx int) []byte {
	b := NewBuffer()
	b.WriteInt32(S_HELLO_OK)
	b.WriteInt32(int32(idx))
	return frame(b)
}

func mapDataPacket(num int32, m *Map) []byte {
	b := NewBuffer()
	b.WriteInt32(S_MAP_DATA)
	WriteMap(b, num, m)
	return frame(b)
}

func playerXY(p *Player) []byte {
	b := NewBuffer()
	b.WriteInt32(S_PLAYER_XY)
	b.WriteInt32(p.x)
	b.WriteInt32(p.y)
	b.WriteByte(p.dir)
	return frame(b)
}

func playerDataPacket(p *Player) []byte {
	b := NewBuffer()
	b.WriteInt32(S_PLAYER_DATA)
	b.WriteInt32(int32(p.index))
	b.WriteString(p.name)
	b.WriteInt32(p.sprite)
	b.WriteInt32(p.mapNum)
	b.WriteInt32(p.x)
	b.WriteInt32(p.y)
	b.WriteByte(p.dir)
	// aparência em camadas NO FIM do wire (compat): o cliente compõe as camadas
	// quando o sprite atual == look.Sprite (transformações vencem sozinhas)
	if p.look != nil {
		b.WriteByte(1)
		b.WriteInt32(p.look.Sprite)
		b.WriteString(p.look.Base)
		b.WriteInt32(p.look.Tone)
		b.WriteString(p.look.Hair)
		b.WriteString(p.look.Eyes)
		b.WriteString(p.look.Clothes)
	} else {
		b.WriteByte(0)
	}
	return frame(b)
}

func playerMovePacket(p *Player) []byte {
	b := NewBuffer()
	b.WriteInt32(S_PLAYER_MOVE)
	b.WriteInt32(int32(p.index))
	b.WriteInt32(p.x)
	b.WriteInt32(p.y)
	b.WriteByte(p.dir)
	return frame(b)
}

func playerDirPacket(p *Player) []byte {
	b := NewBuffer()
	b.WriteInt32(S_PLAYER_DIR)
	b.WriteInt32(int32(p.index))
	b.WriteByte(p.dir)
	return frame(b)
}

func playerLeftPacket(idx int) []byte {
	b := NewBuffer()
	b.WriteInt32(S_PLAYER_LEFT)
	b.WriteInt32(int32(idx))
	return frame(b)
}
