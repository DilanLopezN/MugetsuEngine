package main

import (
	"io"
	"net"
	"testing"
)

// fakeClient cria um *Client funcional sobre um net.Pipe, drenando o outro lado
// (para que send/writePump não bloqueiem). Útil p/ testar lógica de jogo sem TCP.
func fakeClient(t *testing.T) *Client {
	t.Helper()
	c1, c2 := net.Pipe()
	c := newClient(c1)
	go c.writePump()
	go func() { _, _ = io.Copy(io.Discard, c2) }()
	t.Cleanup(func() { c1.Close(); c2.Close() })
	return c
}

func TestRankForLevel(t *testing.T) {
	cases := []struct {
		level int32
		want  byte
	}{{1, RankGrau4}, {99, RankGrau4}, {100, RankGrau3}, {200, RankSemiGrau2},
		{300, RankGrau2}, {400, RankSemiGrau1}, {500, RankGrau1},
		{600, RankGrauEspecial1}, {700, RankGrauEspecial}, {999, RankGrauEspecial}}
	for _, cse := range cases {
		if got := rankForLevel(cse.level); got != cse.want {
			t.Errorf("rankForLevel(%d) = %s, quer %s", cse.level, rankName(got), rankName(cse.want))
		}
	}
	// applyRank não rebaixa rank manual maior.
	p := &Player{level: 5, rank: RankGrauEspecial}
	if p.applyRank() || p.rank != RankGrauEspecial {
		t.Fatalf("applyRank rebaixou o Grau Especial")
	}
}

func TestNipNames(t *testing.T) {
	if vilaName(1) != "Konoha" || vilaName(5) != "Kumo" || vilaName(99) != "Nenhuma" {
		t.Fatalf("vilaName errado: %q %q %q", vilaName(1), vilaName(5), vilaName(99))
	}
	if elementName(1) != "Katon (Fogo)" || elementName(0) != "Nenhum" {
		t.Fatalf("elementName errado")
	}
}

func TestAddElement(t *testing.T) {
	p := &Player{}
	p.addElement(1)
	p.addElement(1) // duplicado: ignora
	p.addElement(3)
	if p.elements[0] != 1 || p.elements[1] != 3 || p.elements[2] != 0 {
		t.Fatalf("elementos errados: %v", p.elements)
	}
}

// mkPlayer cria um Player de teste já registrado no jogo e no mapa.
func (g *Game) mkPlayer(t *testing.T, idx int, x, y int32, dir byte) *Player {
	c := fakeClient(t)
	p := &Player{index: idx, client: c, name: "P" + string(rune('0'+idx)),
		mapNum: 1, x: x, y: y, dir: dir, level: 5, _game: g}
	g.initStats(p, nil)
	g.initInventory(p, nil)
	p.maxHp, p.hp = 100, 100
	g.players[idx] = p
	g.byClient[c] = p
	g.addToMap(p, 1)
	return p
}

func TestPvPMelee(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // zona de PvP (jogo não iniciado: sem race)

	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp) // logo abaixo de A

	g.attack(a.client) // A (5,5) virado p/ baixo acerta (5,6) = B
	if b.hp >= 100 {
		t.Fatalf("PvP não causou dano em B: hp=%d", b.hp)
	}

	// agora um golpe letal -> conta vitória/derrota e respawna B
	b.hp = 1
	a.lastAttack = 0 // ignora cooldown
	g.attack(a.client)
	if a.pvpWins != 1 || b.pvpLosses != 1 {
		t.Fatalf("placar PvP errado: wins=%d losses=%d", a.pvpWins, b.pvpLosses)
	}
}

func TestPvPSpell(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // zona de PvP

	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 7, DirUp) // 2 tiles à frente de A (dentro do range 4)
	a.spells = []int32{1}              // Bola de Fogo (DamageHP, Range 4)
	a.mp = 100

	g.castSpell(a.client, 0)
	if b.hp >= 100 {
		t.Fatalf("magia PvP não causou dano em B: hp=%d", b.hp)
	}

	// golpe letal -> conta vitória/derrota e respawna B
	b.hp = 1
	a.mp = 100
	a.spellCD = nil // ignora cooldown
	g.castSpell(a.client, 0)
	if a.pvpWins != 1 || b.pvpLosses != 1 {
		t.Fatalf("placar PvP por magia errado: wins=%d losses=%d", a.pvpWins, b.pvpLosses)
	}

	// em zona segura a magia não fere outro jogador
	g.world.GetMap(1).Moral = 1
	b.hp = 100
	a.mp = 100
	a.spellCD = nil
	g.castSpell(a.client, 0)
	if b.hp != 100 {
		t.Fatalf("magia feriu jogador em zona segura: hp=%d", b.hp)
	}
}

func TestProjectileHitsPlayer(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // zona de PvP

	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 8, DirUp) // 3 tiles à frente de A (range 6)
	a.spells = []int32{7}              // Shuriken de Vento (Reta)
	a.mp = 100

	g.castSpell(a.client, 0)
	if len(g.projectiles[1]) != 1 {
		t.Fatalf("projétil não foi criado: %d", len(g.projectiles[1]))
	}
	if b.hp != 100 {
		t.Fatalf("projétil acertou no instante do cast (deveria viajar): hp=%d", b.hp)
	}

	// avança o tempo o suficiente p/ o projétil percorrer os 3 tiles até B
	g.projectileTick(nowMs() + int64(projMsPerTile)*10)
	if b.hp >= 100 {
		t.Fatalf("projétil não causou dano em B: hp=%d", b.hp)
	}
	if len(g.projectiles[1]) != 0 {
		t.Fatalf("projétil não foi removido após o acerto: %d", len(g.projectiles[1]))
	}
}

func TestProjectileExpiresOnRange(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0

	a := g.mkPlayer(t, 1, 5, 5, DirRight)
	b := g.mkPlayer(t, 2, 14, 5, DirLeft) // longe (>6 tiles): fora do alcance
	a.spells = []int32{7}
	a.mp = 100

	g.castSpell(a.client, 0)
	g.projectileTick(nowMs() + int64(projMsPerTile)*20)
	if b.hp != 100 {
		t.Fatalf("projétil acertou alvo fora do alcance: hp=%d", b.hp)
	}
	if len(g.projectiles[1]) != 0 {
		t.Fatalf("projétil deveria ter expirado: %d", len(g.projectiles[1]))
	}
}

func TestStunBlocksActions(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0

	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	a.stunnedUntil = nowMs() + 5000 // atordoado

	g.move(a.client, DirRight) // não deve andar
	if a.x != 5 || a.y != 5 {
		t.Fatalf("player atordoado andou: (%d,%d)", a.x, a.y)
	}
	a.lastAttack = 0
	g.attack(a.client) // não deve atacar (não marca cooldown)
	if a.lastAttack != 0 {
		t.Fatalf("player atordoado atacou")
	}

	a.stunnedUntil = 0 // passou o stun
	g.move(a.client, DirRight)
	if a.x != 6 {
		t.Fatalf("player não andou após o stun: x=%d", a.x)
	}
}

func TestSpellStunAndPush(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0

	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp) // adjacente à frente de A
	// spell instantânea de teste com stun + empurrão
	g.spellDefs[50] = &SpellDef{Num: 50, Name: "Teste", Type: SpellTypeDamageHP,
		MPCost: 0, LevelReq: 1, Vital: 5, Range: 1, StunDuration: 2000, IsPush: 1}
	a.spells = []int32{50}
	a.mp = 100

	g.castSpell(a.client, 0)
	if !b.isStunned() {
		t.Fatalf("alvo não foi atordoado pela magia")
	}
	if b.x != 5 || b.y != 7 { // empurrado 1 tile p/ baixo (direção do caster)
		t.Fatalf("alvo não foi empurrado: (%d,%d), queria (5,7)", b.x, b.y)
	}
}

func TestPvPBlockedInSafeZone(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 1 // zona segura: sem PvP

	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	g.attack(a.client)
	if b.hp != 100 {
		t.Fatalf("PvP ocorreu em zona segura: hp=%d", b.hp)
	}
	// mesmo grupo nunca se ataca, mesmo em zona livre
	g.world.GetMap(1).Moral = 0
	party := &Party{}
	a.party, b.party = party, party
	a.lastAttack = 0
	g.attack(a.client)
	if b.hp != 100 {
		t.Fatalf("membro de grupo levou dano: hp=%d", b.hp)
	}
}

func TestAdminAccessGate(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.guestAccess = 0 // garante alvo/sem-permissão independente do env de teste

	admin := g.mkPlayer(t, 1, 5, 5, DirDown)
	admin.access = AccessCreator
	target := g.mkPlayer(t, 2, 6, 5, DirDown)
	target.access = AccessPlayer

	// creator sobe o rank do alvo
	g.adminCmd(admin.client, AdmSetRank, 2, RankJounin, "")
	if target.rank != RankJounin {
		t.Fatalf("admin não setou o rank: %d", target.rank)
	}
	// jogador comum NÃO consegue (sem permissão)
	target.rank = RankGenin
	g.adminCmd(target.client, AdmSetRank, 1, RankKage, "")
	if admin.rank == RankKage {
		t.Fatalf("jogador comum executou comando de admin")
	}
	// spawn item (acesso de mapper) põe item no inventário do próprio admin
	g.adminCmd(admin.client, AdmSpawnItem, 1, 3, "") // item 1 x3
	if g.countItem(admin, 1) != 3 {
		t.Fatalf("spawn item falhou: %d", g.countItem(admin, 1))
	}
}

func TestTopPlayers(t *testing.T) {
	store := NewMemStore()
	mk := func(login, name string, level int32, vila, rank byte) {
		store.CreateAccount(&Account{Login: login, Char: &Character{
			Name: name, Level: level, Vila: vila, Rank: rank}})
	}
	mk("a", "Naruto", 50, 1, RankJounin)
	mk("b", "Sasuke", 80, 1, RankAnbu)
	mk("c", "Sakura", 30, 1, RankChunin)
	tops, err := store.TopPlayers(TopLevel, 20)
	if err != nil {
		t.Fatalf("TopPlayers: %v", err)
	}
	if len(tops) != 3 || tops[0].Name != "Sasuke" || tops[2].Name != "Sakura" {
		t.Fatalf("ranking fora de ordem: %+v", tops)
	}
	if tops[0].Score != 80 {
		t.Fatalf("score do top de level errado: %d", tops[0].Score)
	}
	// limite respeitado
	top1, _ := store.TopPlayers(TopLevel, 1)
	if len(top1) != 1 || top1[0].Level != 80 {
		t.Fatalf("limite do ranking errado: %+v", top1)
	}
}

func TestTopPlayersByKind(t *testing.T) {
	store := NewMemStore()
	store.CreateAccount(&Account{Login: "a", Char: &Character{Name: "Hunter", Level: 10, PKPoints: 2, HeroPoints: 9, PvPWins: 5}})
	store.CreateAccount(&Account{Login: "b", Char: &Character{Name: "Killer", Level: 20, PKPoints: 30, HeroPoints: 0, PvPWins: 1}})

	pk, _ := store.TopPlayers(TopPK, 10)
	if pk[0].Name != "Killer" || pk[0].Score != 30 {
		t.Fatalf("top PK errado: %+v", pk[0])
	}
	hero, _ := store.TopPlayers(TopHero, 10)
	if hero[0].Name != "Hunter" || hero[0].Score != 9 {
		t.Fatalf("top Herói errado: %+v", hero[0])
	}
	pvp, _ := store.TopPlayers(TopPvP, 10)
	if pvp[0].Name != "Hunter" || pvp[0].Score != 5 {
		t.Fatalf("top PvP errado: %+v", pvp[0])
	}
}
