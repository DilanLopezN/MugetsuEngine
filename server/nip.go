package main

// Sistemas específicos do NIP/Jujutsu: identidade do personagem (vila, rank,
// elementos), PvP/PK, VIP, ranking (tops) e comandos de admin. Fiel ao
// modGameLogic.bas (GetVilaName/GetElementName/Rank) e ao admin do VB6.

import "strconv"

// ---- nomes (fiéis ao GetVilaName/GetElementName do VB6) ----
var vilaNames = []string{"Vila da Chuva", "Konoha", "Suna", "Mizu", "Tsuchi", "Kumo"}
var elementNames = []string{"Nenhum", "Katon (Fogo)", "Fuuton (Vento)", "Suiton (Água)", "Doton (Terra)", "Raiton (Trovão)"}

// Ranks de feiticeiro. Índice 0 = sem rank ainda (tratado como Grau 4).
var rankNames = []string{"Nenhum", "Feiticeiro Grau 4", "Feiticeiro Grau 3", "Feiticeiro Semi-Grau 2",
	"Feiticeiro Grau 2", "Feiticeiro Semi-Grau 1", "Feiticeiro Grau 1",
	"Feiticeiro Grau Especial 1", "Feiticeiro Grau Especial"}

const (
	RankGrau4         = 1
	RankGrau3         = 2
	RankSemiGrau2     = 3
	RankGrau2         = 4
	RankSemiGrau1     = 5
	RankGrau1         = 6
	RankGrauEspecial1 = 7
	RankGrauEspecial  = 8

	// aliases antigos mantidos para compatibilidade com testes, saves e comandos.
	RankEstudante = RankGrau4
	RankGenin     = RankGrau3
	RankChunin    = RankSemiGrau2
	RankJounin    = RankGrau2
	RankAnbu      = RankSemiGrau1
	RankSannin    = RankGrau1
	RankKage      = RankGrauEspecial1
	RankDesertor  = RankGrauEspecial
)

func vilaName(v byte) string {
	if int(v) < len(vilaNames) {
		return vilaNames[v]
	}
	return "Nenhuma"
}

// vilaSpawns: ponto de nascimento por vila (0=Chuva..5=Kumo). Hoje todas no mapa
// inicial em tiles distintos; quando houver mapa próprio de cada vila, basta
// trocar o mapa aqui. (Substitui o START_MAP/X/Y(1..4) fixo do VB6.)
var vilaSpawns = map[byte][3]int32{
	0: {1, 5, 5},  // Vila da Chuva
	1: {1, 5, 5},  // Konoha
	2: {1, 9, 5},  // Suna
	3: {1, 13, 5}, // Mizu
	4: {1, 17, 5}, // Tsuchi
	5: {1, 21, 5}, // Kumo
}

// vilaSpawn devolve mapa/x/y de nascimento da vila (fallback = ponto inicial).
func vilaSpawn(vila byte) (int32, int32, int32) {
	if s, ok := vilaSpawns[vila]; ok {
		return s[0], s[1], s[2]
	}
	return StartMap, StartX, StartY
}
func elementName(e byte) string {
	if int(e) < len(elementNames) {
		return elementNames[e]
	}
	return "Nenhum"
}
func rankName(r byte) string {
	if int(r) < len(rankNames) {
		return rankNames[r]
	}
	return "Feiticeiro Grau 4"
}

// rankForLevel: progressão automática de rank a cada 100 níveis.
func rankForLevel(level int32) byte {
	switch {
	case level >= 700:
		return RankGrauEspecial
	case level >= 600:
		return RankGrauEspecial1
	case level >= 500:
		return RankGrau1
	case level >= 400:
		return RankSemiGrau1
	case level >= 300:
		return RankGrau2
	case level >= 200:
		return RankSemiGrau2
	case level >= 100:
		return RankGrau3
	default:
		return RankGrau4
	}
}

// applyRank sobe o rank pelo level sem reduzir um rank já maior. Retorna true se mudou.
func (p *Player) applyRank() bool {
	want := rankForLevel(p.level)
	if want > p.rank {
		p.rank = want
		return true
	}
	return false
}

// ---- init / persistência ----
func (g *Game) initNip(p *Player, acc *Account) {
	if acc != nil && acc.Char != nil {
		ch := acc.Char
		p.access, p.rank, p.vila = ch.Access, ch.Rank, ch.Vila
		p.org, p.orgAccess = ch.Org, ch.OrgAccess
		p.elements = ch.Elements
		p.pkMode, p.pvpWins, p.pvpLosses, p.vipUntil = ch.PKMode, ch.PvPWins, ch.PvPLosses, ch.VIPUntil
		p.pkPoints, p.heroPoints = ch.PKPoints, ch.HeroPoints
		// override de admin por login (env MUGETSU_ADMINS=login1,login2)
		if g.isAdminLogin(acc.Login) {
			p.access = AccessCreator
		}
	} else {
		p.access = g.guestAccess // convidado: 0 por padrão (env MUGETSU_GUEST_ACCESS)
	}
	p.applyRank()
}

// persistPlayer grava o estado vivo do player na conta (async). Convidado: no-op.
func (g *Game) persistPlayer(p *Player) {
	if p.writeToChar() {
		g.saveAccountAsync(p.account)
	}
}

// ---- pacotes ----
func charInfoPacket(p *Player) []byte {
	b := NewBuffer()
	b.WriteInt32(S_CHAR_INFO)
	b.WriteByte(p.access)
	b.WriteByte(p.rank)
	b.WriteByte(p.vila)
	if p.pkMode {
		b.WriteByte(1)
	} else {
		b.WriteByte(0)
	}
	b.WriteInt32(p.pvpWins)
	b.WriteInt32(p.pvpLosses)
	b.WriteInt32(p.vipDaysLeft())
	for i := 0; i < 5; i++ {
		b.WriteByte(p.elements[i])
	}
	b.WriteByte(p.org)
	b.WriteByte(p.orgAccess)
	return frame(b)
}

func (g *Game) sendCharInfo(p *Player) { p.send(charInfoPacket(p)) }

// togglePK liga/desliga o modo PK (intenção de atacar jogadores). O PvP em si
// só rola em mapa de moral livre (canPvP), mas o modo dá feedback ao jogador.
func (g *Game) togglePK(c *Client) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	p.pkMode = !p.pkMode
	if p.pkMode {
		p.send(actionMsgKind("Modo PK LIGADO", p.x, p.y, colRed, ActionMsgStatic))
	} else {
		p.send(actionMsgKind("Modo PK desligado", p.x, p.y, colGreen, ActionMsgStatic))
	}
	g.sendCharInfo(p)
	g.toMap(p.mapNum, playerDataPacket(p), p)
	g.persistPlayer(p)
}

func (p *Player) vipDaysLeft() int32 {
	if p.vipUntil <= 0 {
		return 0
	}
	left := p.vipUntil - nowMs()
	if left <= 0 {
		return 0
	}
	return int32(left / (24 * 3600 * 1000))
}

func topsPacket(kind byte, entries []TopEntry) []byte {
	b := NewBuffer()
	b.WriteInt32(S_TOPS)
	b.WriteByte(kind)
	b.WriteInt32(int32(len(entries)))
	for _, e := range entries {
		b.WriteString(e.Name)
		b.WriteInt32(e.Level)
		b.WriteByte(e.Vila)
		b.WriteByte(e.Rank)
		b.WriteInt32(e.Score)
	}
	return frame(b)
}

func (g *Game) sendTops(c *Client, kind byte) {
	if kind > TopHero {
		kind = TopLevel
	}
	entries, err := g.store.TopPlayers(kind, 20)
	if err != nil {
		c.send(alertPacket("Não foi possível carregar o ranking."))
		return
	}
	c.send(topsPacket(kind, entries))
}

// ---- PvP / PK ----
// canPvP: jogador pode atacar outro? Só em mapa de moral livre (Moral==0), não
// no mesmo grupo, e não a si mesmo.
func (g *Game) canPvP(attacker, target *Player) bool {
	if attacker == target || target == nil {
		return false
	}
	// duelo: os dois oponentes SEMPRE podem se atacar (mesmo em zona segura);
	// quem está em duelo só pode bater no oponente, e ninguém de fora encosta nele.
	if attacker.duelWith != nil || target.duelWith != nil {
		return attacker.duelWith == target
	}
	if attacker.party != nil && attacker.party == target.party {
		return false // mesmo grupo não se ataca
	}
	m := g.world.GetMap(attacker.mapNum)
	return m != nil && m.Moral == 0 // Moral 0 = zona de PvP; 1 = zona segura
}

// damagePlayerPvP aplica dano de PvP; trata bloqueio/morte e win/loss.
func (g *Game) damagePlayerPvP(attacker, target *Player, dmg int32, color int32) {
	if target.godMode {
		return
	}
	if g.playerDodges(target) { // Kawarimi (dojutsu): negou o golpe
		return
	}
	if target.blockHit() {
		g.toMap(target.mapNum, actionMsg("Bloqueou!", target.x, target.y, colCyan), nil)
		return
	}
	dmg -= target.protection()
	if dmg < 1 {
		dmg = 1
	}
	dmg = g.reduceIncoming(target, dmg) // redução do mapa de domínio
	target.hp -= dmg
	g.toMap(target.mapNum, actionMsg("-"+strconv.Itoa(int(dmg)), target.x, target.y, color), nil)
	if target.hp <= 0 {
		g.resolvePvPDeath(attacker, target)
		return
	}
	target.send(vitalsPacket(target))
	g.toMap(target.mapNum, playerVitalsPacket(target), target)
	g.dojutsuReflectTo(target, attacker, dmg) // reflexão (dojutsu) devolve parte do dano
}

// damagePlayerBySpell: dano de magia em PvP. Como o npcSpellDamage, a magia
// ignora METADE da armadura do alvo (técnica fura defesa física). A morte conta
// como abate de PvP (win/loss + respawn na vila), igual ao melee. Retorna true
// só quando o golpe acertou e o alvo continua vivo (libera stun/push em cima).
func (g *Game) damagePlayerBySpell(attacker, target *Player, power int32, color int32) bool {
	if target.godMode {
		return false
	}
	if g.playerDodges(target) { // Kawarimi (técnica ocular): negou a técnica
		return false
	}
	if target.blockHit() {
		g.toMap(target.mapNum, actionMsg("Bloqueou!", target.x, target.y, colCyan), nil)
		return false
	}
	dmg := power - target.protection()/2
	if dmg < 1 {
		dmg = 1
	}
	dmg = g.reduceIncoming(target, dmg) // redução do mapa de domínio
	target.hp -= dmg
	g.toMap(target.mapNum, actionMsg("-"+strconv.Itoa(int(dmg)), target.x, target.y, color), nil)
	if target.hp <= 0 {
		g.resolvePvPDeath(attacker, target)
		return false
	}
	target.send(vitalsPacket(target))
	g.toMap(target.mapNum, playerVitalsPacket(target), target)
	return true
}

func (g *Game) onPvPKill(killer, victim *Player) {
	killer.pvpWins++
	victim.pvpLosses++
	// matar um PKer (criminoso) dá pontos de herói; matar um inocente vira PK.
	if victim.pkPoints > 0 || victim.pkMode {
		killer.heroPoints++
		killer.send(actionMsgKind("+1 Herói", killer.x, killer.y, colYellow, ActionMsgStatic))
	} else {
		killer.pkPoints++
		killer.send(actionMsgKind("+1 PK", killer.x, killer.y, colRed, ActionMsgStatic))
	}
	g.toMap(victim.mapNum, actionMsg(killer.name+" derrotou "+victim.name+"!", victim.x, victim.y, colYellow), nil)
	g.sendCharInfo(killer)
	g.sendCharInfo(victim)
	g.questOnKillPlayer(killer) // tarefas "matar N jogadores"
	g.persistPlayer(killer)
	g.killPlayer(victim) // respawn na vila + cura
	g.persistPlayer(victim)
}

// requireAccess: true se o cliente tem access >= min; senão avisa e retorna false.
// Usado para gatear editores e admin-warp (fecha a brecha de qualquer um salvar defs).
func (g *Game) requireAccess(c *Client, min byte) bool {
	p := g.byClient[c]
	if p == nil {
		return false
	}
	if p.access < min {
		c.send(alertPacket("Sem permissão: precisa de acesso de staff."))
		return false
	}
	return true
}

// ---- comandos de admin ----
func (g *Game) adminCmd(c *Client, action byte, target, value int32, text string) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	// nível mínimo por ação
	var min byte = AccessCreator
	switch action {
	case AdmSpawnItem, AdmWarpMeTo:
		min = AccessMapper
	case AdmKick, AdmSetVila, AdmSetElement, AdmSetRank, AdmSetOrg:
		min = AccessDeveloper
	case AdmSetAccess, AdmSetVIP:
		min = AccessCreator
	case AdmGod, AdmInvis:
		min = AccessMonitor
	}
	if p.access < min {
		c.send(alertPacket("Sem permissão para esse comando."))
		return
	}
	switch action {
	case AdmSpawnItem:
		qty := value
		if qty < 1 {
			qty = 1
		}
		g.giveItem(p, target, qty) // target = itemNum
		p.send(actionMsg("Item "+strconv.Itoa(int(target))+" x"+strconv.Itoa(int(qty)), p.x, p.y, colGreen))
	case AdmWarpMeTo:
		g.warpTo(c, target) // target = mapNum
	case AdmKick:
		if tp := g.players[int(target)]; tp != nil && tp != p {
			tp.send(alertPacket("Você foi expulso por um administrador."))
			tp.client.close()
		}
	case AdmSetAccess:
		if tp := g.players[int(target)]; tp != nil {
			tp.access = byte(value)
			g.afterAdminChange(tp, "Seu acesso agora é "+strconv.Itoa(int(value)))
		}
	case AdmSetRank:
		if tp := g.players[int(target)]; tp != nil {
			tp.rank = byte(value)
			g.afterAdminChange(tp, "Seu rank agora é "+rankName(byte(value)))
		}
	case AdmSetVila:
		if tp := g.players[int(target)]; tp != nil {
			tp.vila = byte(value)
			if tp.account != nil && tp.account.Char != nil {
				tp.account.Char.Vila = byte(value)
			}
			g.afterAdminChange(tp, "Sua vila agora é "+vilaName(byte(value)))
		}
	case AdmSetElement:
		if tp := g.players[int(target)]; tp != nil {
			tp.addElement(byte(value))
			g.afterAdminChange(tp, "Você dominou o elemento "+elementName(byte(value)))
		}
	case AdmSetVIP:
		if tp := g.players[int(target)]; tp != nil {
			tp.vipUntil = nowMs() + int64(value)*24*3600*1000 // value = dias
			g.afterAdminChange(tp, "Você é VIP por "+strconv.Itoa(int(value))+" dias")
		}
	case AdmGod:
		tp := g.players[int(target)]
		if tp == nil {
			tp = p // sem alvo = no próprio admin
		}
		tp.godMode = !tp.godMode
		if tp.godMode {
			tp.send(actionMsgKind("Modo invulnerável LIGADO", tp.x, tp.y, colYellow, ActionMsgStatic))
		} else {
			tp.send(actionMsgKind("Modo invulnerável desligado", tp.x, tp.y, colCyan, ActionMsgStatic))
		}
	case AdmInvis:
		tp := g.players[int(target)]
		if tp == nil {
			tp = p
		}
		g.setInvisible(tp, !tp.invisible)
	case AdmSetOrg:
		if tp := g.players[int(target)]; tp != nil {
			lead := byte(0)
			if byte(value) != 0 {
				lead = 1 // quem o admin coloca vira líder (pode convidar)
			}
			g.setPlayerOrg(tp, byte(value), lead)
			g.afterAdminChange(tp, "Sua organização agora é "+orgName(byte(value)))
		}
	}
}

// setInvisible alterna a invisibilidade: invisível some do mapa (S_PLAYER_LEFT)
// e da aggro de NPC; visível reaparece (S_PLAYER_DATA). O próprio continua se vendo.
func (g *Game) setInvisible(p *Player, on bool) {
	if p.invisible == on {
		return
	}
	p.invisible = on
	if on {
		g.toMap(p.mapNum, playerLeftPacket(p.index), p) // os outros deixam de ver
		p.send(actionMsgKind("Invisível LIGADO", p.x, p.y, colYellow, ActionMsgStatic))
	} else {
		g.toMap(p.mapNum, playerDataPacket(p), p) // reaparece para os outros
		g.toMap(p.mapNum, mapWornEqPacket(p), p)
		p.send(actionMsgKind("Invisível desligado", p.x, p.y, colCyan, ActionMsgStatic))
	}
}

// addElement preenche o 1º slot de elemento livre (ou ignora se já tem).
func (p *Player) addElement(e byte) {
	if e == 0 || e > 5 {
		return
	}
	for i := 0; i < 5; i++ {
		if p.elements[i] == e {
			return
		}
	}
	for i := 0; i < 5; i++ {
		if p.elements[i] == 0 {
			p.elements[i] = e
			return
		}
	}
}

func (g *Game) afterAdminChange(tp *Player, msg string) {
	tp.send(alertPacket(msg))
	g.sendCharInfo(tp)
	g.toMap(tp.mapNum, playerDataPacket(tp), tp) // reflete (ex.: nome PK) p/ o mapa
	g.persistPlayer(tp)
}

// TopEntry: linha do ranking. Score = valor da métrica do ranking pedido.
type TopEntry struct {
	Name  string
	Level int32
	Vila  byte
	Rank  byte
	Score int32
}

// tipos de ranking (C_REQUEST_TOPS [byte tipo] / S_TOPS)
const (
	TopLevel = 0
	TopPvP   = 1
	TopPK    = 2
	TopHero  = 3
)
