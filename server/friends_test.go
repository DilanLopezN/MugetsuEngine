package main

import (
	"strings"
	"testing"
)

// mkAccountPlayer cria um Player COM conta (diferente do mkPlayer convidado),
// registrado no jogo e no mapa, para exercitar a persistência de amigos.
func (g *Game) mkAccountPlayer(t *testing.T, idx int, name string) *Player {
	t.Helper()
	c := fakeClient(t)
	acc := &Account{Login: strings.ToLower(name), Char: &Character{Name: name}}
	p := &Player{index: idx, client: c, account: acc, _account: acc,
		name: name, mapNum: 1, x: 5, y: 5, dir: DirDown, level: 5, _game: g}
	g.initStats(p, nil)
	g.initInventory(p, nil)
	p.maxHp, p.hp = 100, 100
	g.players[idx] = p
	g.byClient[c] = p
	g.addToMap(p, 1)
	return p
}

// lê o último S_FRIENDS recebido por uma conexão fake exige TCP; aqui testamos
// a lógica direto (handlers rodam síncronos), inspecionando o Character.
func TestFriendsAddRemove(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)

	a := g.mkAccountPlayer(t, 1, "Naruto")
	b := g.mkAccountPlayer(t, 2, "Sasuke")

	// add por nome (capitalização real preservada quando online)
	g.handleFriend(a.client, FriendAdd, "sasuke")
	if len(a.account.Char.Friends) != 1 || a.account.Char.Friends[0] != "Sasuke" {
		t.Fatalf("amigo não adicionado/capitalizado: %v", a.account.Char.Friends)
	}

	// duplicado é ignorado
	g.handleFriend(a.client, FriendAdd, "Sasuke")
	if len(a.account.Char.Friends) != 1 {
		t.Fatalf("duplicado adicionado: %v", a.account.Char.Friends)
	}

	// não pode adicionar a si mesmo
	g.handleFriend(a.client, FriendAdd, "Naruto")
	if len(a.account.Char.Friends) != 1 {
		t.Fatalf("auto-adição aceita: %v", a.account.Char.Friends)
	}

	// amigo offline também pode ser adicionado (por nome)
	g.handleFriend(a.client, FriendAdd, "Kakashi")
	if len(a.account.Char.Friends) != 2 {
		t.Fatalf("amigo offline não adicionado: %v", a.account.Char.Friends)
	}

	// remover (case-insensitive)
	g.handleFriend(a.client, FriendRemove, "SASUKE")
	if len(a.account.Char.Friends) != 1 || a.account.Char.Friends[0] != "Kakashi" {
		t.Fatalf("remoção errada: %v", a.account.Char.Friends)
	}

	_ = b
}

func TestFriendsMax(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	a := g.mkAccountPlayer(t, 1, "Hokage")
	for i := 0; i < MaxFriends+5; i++ {
		g.handleFriend(a.client, FriendAdd, "Amigo"+string(rune('A'+i%26))+string(rune('0'+i/26)))
	}
	if len(a.account.Char.Friends) != MaxFriends {
		t.Fatalf("limite de amigos não respeitado: %d", len(a.account.Char.Friends))
	}
}

func TestFriendsGuestRejected(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	// convidado: sem conta
	guest := g.mkPlayer(t, 1, 5, 5, DirDown)
	g.handleFriend(guest.client, FriendAdd, "Alguem")
	// não deve panicar nem criar lista; nada para checar além de sobreviver
	if guest.account != nil {
		t.Fatalf("convidado não deveria ter conta")
	}
}

func TestFriendsPacketOnlineStatus(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	a := g.mkAccountPlayer(t, 1, "Gaara")
	online := g.mkAccountPlayer(t, 2, "Temari")
	a.account.Char.Friends = []string{"Temari", "Kankuro"} // 1 online, 1 offline

	pkt := g.friendsPacket(a)
	buf := FromBytes(pkt)
	buf.ReadInt32() // pula o prefixo de tamanho do frame
	if buf.ReadInt32() != S_FRIENDS {
		t.Fatalf("pacote errado")
	}
	n := buf.ReadInt32()
	if n != 2 {
		t.Fatalf("esperava 2 amigos no pacote, veio %d", n)
	}
	name1 := buf.ReadString()
	on1 := buf.ReadByte()
	map1 := buf.ReadInt32()
	if name1 != "Temari" || on1 != 1 || map1 != online.mapNum {
		t.Fatalf("status online errado: %s on=%d map=%d", name1, on1, map1)
	}
	name2 := buf.ReadString()
	on2 := buf.ReadByte()
	if name2 != "Kankuro" || on2 != 0 {
		t.Fatalf("status offline errado: %s on=%d", name2, on2)
	}
}

func TestPrivateMsgDelivery(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	a := g.mkAccountPlayer(t, 1, "Itachi")
	b := g.mkAccountPlayer(t, 2, "Shisui")

	// destinatário online: entrega + eco (não panica; canais corretos)
	g.handlePrivateMsg(a.client, "shisui", "ola")

	// destinatário inexistente: manda system msg de erro ao remetente (não panica)
	b.lastChatMs = 0
	g.handlePrivateMsg(a.client, "Ninguem", "eco")

	// não pode sussurrar para si mesmo
	a.lastChatMs = 0
	g.handlePrivateMsg(a.client, "Itachi", "eu")

	_ = b
}

func TestIgnoreList(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	a := g.mkAccountPlayer(t, 1, "Neji")

	if a.ignores("Hinata") {
		t.Fatal("não devia ignorar antes de adicionar")
	}
	g.handleIgnore(a.client, FriendAdd, "hinata")
	if !a.ignores("Hinata") {
		t.Fatal("ignore não aplicado (case-insensitive)")
	}
	g.handleIgnore(a.client, FriendRemove, "HINATA")
	if a.ignores("Hinata") {
		t.Fatal("unignore não removeu")
	}
}

func TestGodModeBlocksDamage(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // zona de PvP
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	b.godMode = true

	g.damagePlayerPvP(a, b, 50, colRed)
	if b.hp != 100 {
		t.Fatalf("godMode não bloqueou o dano: hp=%d", b.hp)
	}
	b.godMode = false
	g.damagePlayerPvP(a, b, 50, colRed)
	if b.hp >= 100 {
		t.Fatalf("sem godMode o dano deveria aplicar: hp=%d", b.hp)
	}
}

func TestPlayerByName(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkAccountPlayer(t, 1, "Jiraiya")
	if g.playerByName("jiraiya") != p {
		t.Fatalf("playerByName case-insensitive falhou")
	}
	if g.playerByName("Orochimaru") != nil {
		t.Fatalf("playerByName achou jogador inexistente")
	}
}
