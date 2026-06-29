package main

import "testing"

func TestDuelFlow(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 1 // ZONA SEGURA: duelo deve funcionar mesmo assim

	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp) // logo abaixo de A

	// fora de duelo, em zona segura, não há PvP
	if g.canPvP(a, b) {
		t.Fatal("não deveria haver PvP em zona segura sem duelo")
	}

	// desafio -> aceitar
	g.duelChallenge(a.client, int32(b.index))
	if b.duelReqFrom != a {
		t.Fatalf("convite de duelo não registrado")
	}
	g.duelAccept(b.client)
	if a.duelWith != b || b.duelWith != a {
		t.Fatalf("duelo não iniciou: a=%v b=%v", a.duelWith, b.duelWith)
	}
	// agora os dois podem se atacar (mas não terceiros)
	if !g.canPvP(a, b) {
		t.Fatal("duelistas deveriam poder se atacar")
	}
	c := g.mkPlayer(t, 3, 5, 4, DirDown)
	if g.canPvP(a, c) || g.canPvP(c, a) {
		t.Fatal("quem está em duelo não interage com terceiros")
	}

	// golpe letal encerra o duelo (sem ir pra vila, sem contar PvP)
	b.hp = 1
	a.lastAttack = 0
	g.attack(a.client) // A (5,5) virado p/ baixo acerta B (5,6)
	if a.duelWith != nil || b.duelWith != nil {
		t.Fatal("duelo não foi encerrado")
	}
	if b.hp != b.maxHp {
		t.Fatalf("perdedor não foi curado (foi pra vila?): hp=%d", b.hp)
	}
	if b.mapNum != 1 {
		t.Fatalf("perdedor não deveria ir pra vila no duelo: mapa=%d", b.mapNum)
	}
	if a.pvpWins != 0 || b.pvpLosses != 0 {
		t.Fatalf("duelo não deve contar como PvP: wins=%d losses=%d", a.pvpWins, b.pvpLosses)
	}
}

func TestDuelCancelOnLeave(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	g.duelChallenge(a.client, int32(b.index))
	g.duelAccept(b.client)
	g.cancelDuel(a)
	if a.duelWith != nil || b.duelWith != nil {
		t.Fatal("cancelDuel não limpou os dois lados")
	}
}
