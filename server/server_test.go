package main

import (
	"encoding/binary"
	"io"
	"net"
	"os"
	"testing"
	"time"
)

func readMsg(t *testing.T, conn net.Conn) *Buffer {
	t.Helper()
	conn.SetReadDeadline(time.Now().Add(2 * time.Second))
	hdr := make([]byte, 4)
	if _, err := io.ReadFull(conn, hdr); err != nil {
		t.Fatalf("read header: %v", err)
	}
	n := binary.LittleEndian.Uint32(hdr)
	msg := make([]byte, n)
	if _, err := io.ReadFull(conn, msg); err != nil {
		t.Fatalf("read body: %v", err)
	}
	return FromBytes(msg)
}

// lê mensagens descartando outras até achar o pacote desejado
func readUntil(t *testing.T, conn net.Conn, want int32) *Buffer {
	t.Helper()
	for i := 0; i < 50; i++ {
		b := readMsg(t, conn)
		if b.ReadInt32() == want {
			return b
		}
	}
	t.Fatalf("não recebeu o pacote %d", want)
	return nil
}

func sendMsg(t *testing.T, conn net.Conn, b *Buffer) {
	t.Helper()
	conn.Write(frame(b))
}

func TestMultiplayerAndEditor(t *testing.T) {
	store := NewMemStore()
	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7798", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7798")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	// HELLO (nome + sprite) -> recebe mapa 1
	hello := NewBuffer()
	hello.WriteInt32(C_HELLO)
	hello.WriteInt32(ProtocolVersion)
	hello.WriteString("Tester")
	hello.WriteInt32(1)
	sendMsg(t, conn, hello)

	b := readUntil(t, conn, S_MAP_DATA)
	num, m := ReadMap(b)
	if num != 1 || int(m.MaxX) != DefaultMaxX || int(m.MaxY) != DefaultMaxY {
		t.Fatalf("mapa inicial errado: num=%d %dx%d", num, m.MaxX, m.MaxY)
	}

	// edita e salva
	m.Tiles[3][4].Layer[0] = TileData{X: 1, Y: 2, Tileset: 5}
	m.Tiles[3][4].Type = 2 // Warp
	m.Tiles[3][4].Data1 = 7
	m.Tiles[3][4].Data2 = 8
	m.Tiles[3][4].Data3 = 9
	m.Tiles[5][5].DirBlock = 6
	m.Background = "vila.png" // PNG de fundo (assets/backgrounds)
	save := NewBuffer()
	save.WriteInt32(C_SAVE_MAP)
	WriteMap(save, 1, m)
	sendMsg(t, conn, save)

	readUntil(t, conn, S_MAP_SAVED)

	// após salvar, o servidor reenvia o mapa para o mapa -> confere persistência
	b2 := readUntil(t, conn, S_MAP_DATA)
	_, m2 := ReadMap(b2)
	tile := m2.Tiles[3][4]
	if tile.Layer[0].Tileset != 5 || tile.Type != 2 ||
		tile.Data1 != 7 || tile.Data2 != 8 || tile.Data3 != 9 {
		t.Fatalf("tile não persistiu: %+v type=%d d=%d/%d/%d",
			tile.Layer[0], tile.Type, tile.Data1, tile.Data2, tile.Data3)
	}
	if m2.Tiles[5][5].DirBlock != 6 {
		t.Fatalf("dirBlock não persistiu: %d", m2.Tiles[5][5].DirBlock)
	}
	if m2.Background != "vila.png" {
		t.Fatalf("background não persistiu: %q", m2.Background)
	}
}

// Combate: NPC spawna de um tile NpcSpawn; o jogador ataca até matar.
func TestCombat(t *testing.T) {
	store := NewMemStore()
	// mapa 1 com um NPC (Aldeao=3, passivo) logo acima do spawn do jogador (5,5)
	m := BlankMap()
	m.Tiles[5][4].Type = AttrNpcSpawn
	m.Tiles[5][4].Data1 = 3
	_ = store.SaveMap(1, m)

	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7802", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7802")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	h := NewBuffer()
	h.WriteInt32(C_HELLO)
	h.WriteInt32(ProtocolVersion)
	h.WriteString("Lutador")
	h.WriteInt32(1)
	sendMsg(t, conn, h)

	readUntil(t, conn, S_VITALS)
	nd := readUntil(t, conn, S_NPC_DATA)
	if n := nd.ReadInt32(); n != 1 {
		t.Fatalf("esperava 1 NPC spawnado, veio %d", n)
	}

	// vira pra cima (NPC está em 5,4)
	d := NewBuffer()
	d.WriteInt32(C_DIR)
	d.WriteByte(DirUp)
	sendMsg(t, conn, d)

	// ataca várias vezes (cooldown ~550ms; Aldeao 30hp, dano 10 -> 3 golpes)
	for i := 0; i < 6; i++ {
		atk := NewBuffer()
		atk.WriteInt32(C_ATTACK)
		sendMsg(t, conn, atk)
		time.Sleep(620 * time.Millisecond)
	}

	dead := readUntil(t, conn, S_NPC_DEAD)
	if slot := dead.ReadInt32(); slot != 1 {
		t.Fatalf("NPC morto errado: slot %d", slot)
	}
}

// Fluxo de conta: registrar -> login (sem char) -> criar char -> entrar no jogo.
func TestAccountFlow(t *testing.T) {
	store := NewMemStore()
	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7800", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7800")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	// registra
	reg := NewBuffer()
	reg.WriteInt32(C_NEW_ACCOUNT)
	reg.WriteInt32(ProtocolVersion)
	reg.WriteString("hokage")
	reg.WriteString("senha123")
	reg.WriteString("ramen")
	sendMsg(t, conn, reg)
	readUntil(t, conn, S_ALERT) // "Conta criada..."

	// login -> sem char -> S_NEW_CHAR
	login := NewBuffer()
	login.WriteInt32(C_LOGIN)
	login.WriteInt32(ProtocolVersion)
	login.WriteString("hokage")
	login.WriteString("senha123")
	sendMsg(t, conn, login)
	nc := readUntil(t, conn, S_NEW_CHAR)
	if n := nc.ReadInt32(); n != int32(len(defaultClassDefs())) {
		t.Fatalf("esperava %d classes, veio %d", len(defaultClassDefs()), n)
	}

	// cria personagem -> entra no jogo (S_HELLO_OK + S_MAP_DATA)
	add := NewBuffer()
	add.WriteInt32(C_ADD_CHAR)
	add.WriteString("Naruto")
	add.WriteByte(0)  // sexo
	add.WriteInt32(1) // classe
	add.WriteInt32(7) // sprite
	add.WriteByte(1)  // vila
	sendMsg(t, conn, add)
	idx := readUntil(t, conn, S_HELLO_OK).ReadInt32()
	if idx < 1 {
		t.Fatalf("index inválido: %d", idx)
	}
	readUntil(t, conn, S_MAP_DATA)

	// reconecta e loga de novo -> agora tem char -> entra direto (sem S_NEW_CHAR)
	conn.Close()
	time.Sleep(50 * time.Millisecond)
	conn2, _ := net.Dial("tcp", "127.0.0.1:7800")
	defer conn2.Close()
	l2 := NewBuffer()
	l2.WriteInt32(C_LOGIN)
	l2.WriteInt32(ProtocolVersion)
	l2.WriteString("hokage")
	l2.WriteString("senha123")
	sendMsg(t, conn2, l2)
	readUntil(t, conn2, S_HELLO_OK) // entrou direto com o char existente
}

// Dois jogadores no mesmo mapa: um vê o movimento do outro.
func TestTwoPlayersSeeEachOther(t *testing.T) {
	store := NewMemStore()
	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7799", game) }()
	time.Sleep(150 * time.Millisecond)

	join := func(name string) net.Conn {
		c, err := net.Dial("tcp", "127.0.0.1:7799")
		if err != nil {
			t.Fatalf("dial: %v", err)
		}
		h := NewBuffer()
		h.WriteInt32(C_HELLO)
		h.WriteInt32(ProtocolVersion)
		h.WriteString(name)
		h.WriteInt32(1)
		sendMsg(t, c, h)
		return c
	}

	a := join("A")
	readUntil(t, a, S_PLAYER_XY)   // A entrou
	readUntil(t, a, S_PLAYER_DATA) // dados do próprio A (auto-echo)
	b := join("B")                 // B entra; A deve receber S_PLAYER_DATA de B
	readUntil(t, b, S_PLAYER_XY)

	// A recebe os dados de B (mesmo mapa)
	bData := readUntil(t, a, S_PLAYER_DATA)
	bData.ReadInt32() // idx
	if name := bData.ReadString(); name != "B" {
		t.Fatalf("A devia ver o jogador B, viu %q", name)
	}

	// B anda; A deve receber S_PLAYER_MOVE
	mv := NewBuffer()
	mv.WriteInt32(C_MOVE)
	mv.WriteByte(DirDown)
	sendMsg(t, b, mv)

	movePkt := readUntil(t, a, S_PLAYER_MOVE)
	movePkt.ReadInt32() // idx
	movePkt.ReadInt32() // x
	y := movePkt.ReadInt32()
	if y != 6 { // começou em y=5, andou pra baixo
		t.Fatalf("movimento errado: y=%d (esperado 6)", y)
	}

	a.Close()
	b.Close()
}

// Editor de NPC: pede o catálogo, salva uma definição alterada e confirma que
// ela persiste num novo pedido. Espelha o fluxo do npceditor.lua.
func TestNpcEditor(t *testing.T) {
	store := NewMemStore()
	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7803", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7803")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	h := NewBuffer()
	h.WriteInt32(C_HELLO)
	h.WriteInt32(ProtocolVersion)
	h.WriteString("Admin")
	h.WriteInt32(1)
	sendMsg(t, conn, h)

	readCatalog := func() map[int32]*NpcDef {
		req := NewBuffer()
		req.WriteInt32(C_REQUEST_NPCS)
		sendMsg(t, conn, req)
		b := readUntil(t, conn, S_NPC_DEFS)
		n := b.ReadInt32()
		if n != MaxNpcs {
			t.Fatalf("catálogo deveria ter %d slots, veio %d", MaxNpcs, n)
		}
		defs := make(map[int32]*NpcDef, n)
		for i := int32(0); i < n; i++ {
			d := readNpcDef(b)
			defs[d.Num] = d
		}
		return defs
	}

	// catálogo inicial traz os defaults semeados (1=Bandido)
	defs := readCatalog()
	if d := defs[1]; d == nil || d.Name != "Bandido" || d.Sprite != 15 {
		t.Fatalf("npc 1 inicial errado: %+v", d)
	}

	// salva uma nova definição no slot 7
	nd := &NpcDef{
		Num: 7, Name: "Inimigo Teste", Sprite: 20, HP: 123, Damage: 9,
		Range: 4, Behaviour: NpcGuard, Exp: 55, SpawnSecs: 8, Level: 3,
		Stat: [5]byte{1, 2, 3, 4, 5}, DropItem: 2, DropChance: 10, DropItemValue: 3,
	}
	save := NewBuffer()
	save.WriteInt32(C_SAVE_NPC)
	writeNpcDef(save, nd)
	sendMsg(t, conn, save)

	// pede de novo: a alteração tem que estar lá
	defs = readCatalog()
	got := defs[7]
	if got == nil {
		t.Fatalf("npc 7 não voltou no catálogo")
	}
	if got.Name != "Inimigo Teste" || got.Sprite != 20 || got.HP != 123 ||
		got.Behaviour != NpcGuard || got.Stat != ([5]byte{1, 2, 3, 4, 5}) ||
		got.DropItem != 2 {
		t.Fatalf("npc 7 não persistiu: %+v", got)
	}

	// e foi gravado no store (save é assíncrono: dá um tempinho)
	var stored map[int32]*NpcDef
	for i := 0; i < 20; i++ {
		stored, _ = store.LoadAllNpcs()
		if stored[7] != nil && stored[7].Name == "Inimigo Teste" {
			break
		}
		time.Sleep(25 * time.Millisecond)
	}
	if stored[7] == nil || stored[7].Name != "Inimigo Teste" {
		t.Fatalf("npc 7 não foi persistido no store: %+v", stored[7])
	}
}

// Editor de itens: pede o catálogo, salva uma definição e confirma persistência.
func TestItemEditor(t *testing.T) {
	store := NewMemStore()
	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7804", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7804")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	h := NewBuffer()
	h.WriteInt32(C_HELLO)
	h.WriteInt32(ProtocolVersion)
	h.WriteString("Admin")
	h.WriteInt32(1)
	sendMsg(t, conn, h)
	readUntil(t, conn, S_ITEM_DEFS) // drena o catálogo enviado no login

	readCatalog := func() map[int32]*ItemDef {
		req := NewBuffer()
		req.WriteInt32(C_REQUEST_ITEMS)
		sendMsg(t, conn, req)
		b := readUntil(t, conn, S_ITEM_DEFS)
		n := b.ReadInt32()
		if n != MaxItems {
			t.Fatalf("catálogo deveria ter %d slots, veio %d", MaxItems, n)
		}
		defs := make(map[int32]*ItemDef, n)
		for i := int32(0); i < n; i++ {
			d := readItemDef(b)
			defs[d.Num] = d
		}
		return defs
	}

	// catálogo inicial traz os defaults semeados (1=Kunai)
	defs := readCatalog()
	if d := defs[1]; d == nil || d.Name != "Kunai" || d.Type != ItemTypeWeapon {
		t.Fatalf("item 1 inicial errado: %+v", d)
	}

	// salva uma nova definição no slot 9 (poção que cura HP/MP e exige level)
	nd := &ItemDef{
		Num: 9, Name: "Pílula do Soldado", Desc: "Recupera tudo.", Pic: 12,
		Type: ItemTypeConsume, AddHP: 200, AddMP: 100, Price: 500, LevelReq: 5,
		Rarity: 3, AddStat: [5]byte{2, 0, 0, 1, 0}, StatReq: [5]byte{0, 0, 0, 0, 0},
	}
	save := NewBuffer()
	save.WriteInt32(C_SAVE_ITEM)
	writeItemDef(save, nd)
	sendMsg(t, conn, save)

	// pede de novo: a alteração tem que estar lá (round-trip de rede completo)
	defs = readCatalog()
	got := defs[9]
	if got == nil {
		t.Fatalf("item 9 não voltou no catálogo")
	}
	if got.Name != "Pílula do Soldado" || got.AddHP != 200 || got.AddMP != 100 ||
		got.Type != ItemTypeConsume || got.LevelReq != 5 || got.Rarity != 3 ||
		got.AddStat != ([5]byte{2, 0, 0, 1, 0}) {
		t.Fatalf("item 9 não persistiu: %+v", got)
	}

	// e foi gravado no store (save assíncrono)
	var stored map[int32]*ItemDef
	for i := 0; i < 20; i++ {
		stored, _ = store.LoadAllItems()
		if stored[9] != nil && stored[9].Name == "Pílula do Soldado" {
			break
		}
		time.Sleep(25 * time.Millisecond)
	}
	if stored[9] == nil || stored[9].Name != "Pílula do Soldado" {
		t.Fatalf("item 9 não foi persistido no store: %+v", stored[9])
	}
}

// Ciclo completo de itens: NPC dropa -> cai no chão -> player anda e pega ->
// larga (C_DROP_ITEM) -> re-pega -> usa (C_USE_ITEM, ganha EXP).
func TestInventoryAndDrop(t *testing.T) {
	store := NewMemStore()
	// item 7: pergaminho consumível que dá EXP
	_ = store.SaveItem(7, &ItemDef{Num: 7, Name: "Pergaminho", Type: ItemTypeConsume, AddEXP: 30})
	// NPC 5: passivo, 1 HP, dropa o item 7 com chance 1/1 (garantido)
	_ = store.SaveNpc(5, &NpcDef{Num: 5, Name: "Saco", Sprite: 17, HP: 1, Behaviour: NpcFriendly,
		Exp: 0, SpawnSecs: 60, DropItem: 7, DropChance: 1, DropItemValue: 1})
	// mapa 1 com spawn do NPC 5 logo acima do player (5,4)
	m := BlankMap()
	m.Tiles[5][4].Type = AttrNpcSpawn
	m.Tiles[5][4].Data1 = 5
	_ = store.SaveMap(1, m)

	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7805", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7805")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	h := NewBuffer()
	h.WriteInt32(C_HELLO)
	h.WriteInt32(ProtocolVersion)
	h.WriteString("Coletor")
	h.WriteInt32(1)
	sendMsg(t, conn, h)

	// inventário inicial: tamanho MaxInv, tudo vazio
	inv := readUntil(t, conn, S_INVENTORY)
	if n := inv.ReadInt32(); n != MaxInv {
		t.Fatalf("inventário deveria ter %d slots, veio %d", MaxInv, n)
	}
	for i := 0; i < MaxInv; i++ {
		if num := inv.ReadInt32(); num != 0 {
			t.Fatalf("slot %d deveria estar vazio, veio num=%d", i, num)
		}
		inv.ReadInt32() // value
	}
	readUntil(t, conn, S_NPC_DATA) // NPC spawnou

	// vira pra cima e mata o NPC (1 golpe)
	dir := NewBuffer()
	dir.WriteInt32(C_DIR)
	dir.WriteByte(DirUp)
	sendMsg(t, conn, dir)
	atk := NewBuffer()
	atk.WriteInt32(C_ATTACK)
	sendMsg(t, conn, atk)

	// o drop caiu no chão (na posição do NPC: 5,4)
	sp := readUntil(t, conn, S_MAP_ITEM_SPAWN)
	dropSlot := sp.ReadInt32()
	if num, val, ix, iy := sp.ReadInt32(), sp.ReadInt32(), sp.ReadInt32(), sp.ReadInt32(); num != 7 || val != 1 || ix != 5 || iy != 4 {
		t.Fatalf("drop errado: num=%d val=%d em (%d,%d)", num, val, ix, iy)
	}
	_ = dropSlot

	// anda pra cima (5,5 -> 5,4) e pega o item
	moveUp := func() {
		mv := NewBuffer()
		mv.WriteInt32(C_MOVE)
		mv.WriteByte(DirUp)
		sendMsg(t, conn, mv)
	}
	moveUp()
	slot := readUntil(t, conn, S_INV_SLOT)
	if idx, num, val := slot.ReadInt32(), slot.ReadInt32(), slot.ReadInt32(); idx != 0 || num != 7 || val != 1 {
		t.Fatalf("pickup errado: slot %d num=%d val=%d", idx, num, val)
	}
	readUntil(t, conn, S_MAP_ITEM_REMOVE) // sumiu do chão

	// larga o item (slot 0): esvazia o slot e cai de novo no chão
	drop := NewBuffer()
	drop.WriteInt32(C_DROP_ITEM)
	drop.WriteInt32(0)
	drop.WriteInt32(1)
	sendMsg(t, conn, drop)
	empt := readUntil(t, conn, S_INV_SLOT)
	if idx, num := empt.ReadInt32(), empt.ReadInt32(); idx != 0 || num != 0 {
		t.Fatalf("após largar, slot 0 deveria estar vazio: idx=%d num=%d", idx, num)
	}
	readUntil(t, conn, S_MAP_ITEM_SPAWN) // caiu de novo em (5,4)

	// sai do tile e volta pra re-pegar
	mvD := NewBuffer()
	mvD.WriteInt32(C_MOVE)
	mvD.WriteByte(DirDown)
	sendMsg(t, conn, mvD)
	moveUp()
	slot2 := readUntil(t, conn, S_INV_SLOT)
	if _, num, _ := slot2.ReadInt32(), slot2.ReadInt32(), slot2.ReadInt32(); num != 7 {
		t.Fatalf("re-pickup falhou: num=%d", num)
	}
	readUntil(t, conn, S_MAP_ITEM_REMOVE)

	// usa o item: ganha 30 de EXP e o slot esvazia
	use := NewBuffer()
	use.WriteInt32(C_USE_ITEM)
	use.WriteInt32(0)
	sendMsg(t, conn, use)
	vit := readUntil(t, conn, S_VITALS)
	vit.ReadInt32() // hp
	vit.ReadInt32() // maxHp
	vit.ReadInt32() // mp
	vit.ReadInt32() // maxMp
	vit.ReadInt32() // level
	if exp := vit.ReadInt32(); exp != 30 {
		t.Fatalf("após usar pergaminho, exp deveria ser 30, veio %d", exp)
	}
	gone := readUntil(t, conn, S_INV_SLOT)
	if idx, num := gone.ReadInt32(), gone.ReadInt32(); idx != 0 || num != 0 {
		t.Fatalf("após usar, slot 0 deveria estar vazio: idx=%d num=%d", idx, num)
	}
}

// Equipar (drag p/ slot de equip), mover item entre slots (drag) e desequipar.
func TestEquipAndMoveInv(t *testing.T) {
	os.Setenv("MUGETSU_DEBUG_ITEMS", "1") // convidado começa com Kunai(0)/Poções(1)/Ryo(2)
	defer os.Unsetenv("MUGETSU_DEBUG_ITEMS")
	store := NewMemStore()
	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7806", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7806")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	h := NewBuffer()
	h.WriteInt32(C_HELLO)
	h.WriteInt32(ProtocolVersion)
	h.WriteString("Equipador")
	h.WriteInt32(1)
	sendMsg(t, conn, h)

	// lê os itens de debug que vão chegando (robusto à ordem dos slots)
	type invItem struct{ num, val int32 }
	inv := map[int32]invItem{}
	for i := 0; i < 100; i++ {
		b := readMsg(t, conn)
		if b.ReadInt32() == S_INV_SLOT {
			idx, num, val := b.ReadInt32(), b.ReadInt32(), b.ReadInt32()
			inv[idx] = invItem{num, val}
			if num == 3 { // Ryo é o último item dado pelo hook de debug
				break
			}
		}
	}
	kunaiSlot, potionSlot := int32(-1), int32(-1)
	for idx, it := range inv {
		if it.num == 1 {
			kunaiSlot = idx // Kunai (arma)
		}
		if it.num == 2 && it.val == 5 {
			potionSlot = idx // 5 Poções de Vida
		}
	}
	if kunaiSlot < 0 || potionSlot < 0 {
		t.Fatalf("itens de debug não chegaram: kunai=%d potion=%d", kunaiSlot, potionSlot)
	}

	// equipa a Kunai -> S_WORN_EQ com weapon=1
	eq := NewBuffer()
	eq.WriteInt32(C_EQUIP)
	eq.WriteInt32(kunaiSlot)
	sendMsg(t, conn, eq)
	we := readUntil(t, conn, S_WORN_EQ)
	armor, weapon := we.ReadInt32(), we.ReadInt32()
	if weapon != 1 || armor != 0 {
		t.Fatalf("equipar Kunai falhou: armor=%d weapon=%d", armor, weapon)
	}

	// move as Poções -> slot 10 (vazio): swap
	mv := NewBuffer()
	mv.WriteInt32(C_MOVE_INV)
	mv.WriteInt32(potionSlot)
	mv.WriteInt32(10)
	sendMsg(t, conn, mv)
	var srcNum, s10Num, s10Val int32 = -1, -1, -1
	for i := 0; i < 80 && (srcNum < 0 || s10Num < 0); i++ {
		b := readMsg(t, conn)
		if b.ReadInt32() == S_INV_SLOT {
			idx, num, val := b.ReadInt32(), b.ReadInt32(), b.ReadInt32()
			if idx == potionSlot {
				srcNum = num
			} else if idx == 10 {
				s10Num, s10Val = num, val
			}
		}
	}
	if srcNum != 0 {
		t.Fatalf("após mover, slot de origem deveria esvaziar (num=%d)", srcNum)
	}
	if s10Num != 2 || s10Val != 5 {
		t.Fatalf("após mover, slot 10 deveria ter 5 Poções (num=%d val=%d)", s10Num, s10Val)
	}

	// desequipa a arma (eqSlot 0 = Weapon) -> S_WORN_EQ com weapon=0
	un := NewBuffer()
	un.WriteInt32(C_UNEQUIP)
	un.WriteByte(EqWeapon)
	sendMsg(t, conn, un)
	we2 := readUntil(t, conn, S_WORN_EQ)
	we2.ReadInt32() // armor
	if w := we2.ReadInt32(); w != 0 {
		t.Fatalf("desequipar weapon falhou: weapon=%d", w)
	}
}

// Editor de spells: pede o catálogo, salva uma definição e confere persistência.
func TestSpellEditor(t *testing.T) {
	store := NewMemStore()
	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7807", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7807")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	h := NewBuffer()
	h.WriteInt32(C_HELLO)
	h.WriteInt32(ProtocolVersion)
	h.WriteString("Mestre")
	h.WriteInt32(1)
	sendMsg(t, conn, h)

	readCatalog := func() map[int32]*SpellDef {
		req := NewBuffer()
		req.WriteInt32(C_REQUEST_SPELLS)
		sendMsg(t, conn, req)
		b := readUntil(t, conn, S_SPELL_DEFS)
		n := b.ReadInt32()
		if n != MaxSpells {
			t.Fatalf("catálogo deveria ter %d slots, veio %d", MaxSpells, n)
		}
		defs := make(map[int32]*SpellDef, n)
		for i := int32(0); i < n; i++ {
			d := readSpellDef(b)
			defs[d.Num] = d
		}
		return defs
	}

	defs := readCatalog()
	if d := defs[1]; d == nil || d.Name != "Bola de Fogo" || d.Type != SpellTypeDamageHP {
		t.Fatalf("spell 1 inicial errada: %+v", d)
	}

	nd := &SpellDef{Num: 20, Name: "Chidori", Desc: "Lança elétrica.", Type: SpellTypeDamageHP,
		MPCost: 30, LevelReq: 8, Vital: 70, Range: 1, Icon: 30, CDTime: 5000, IsAoE: 1, AoE: 1,
		Shape: SpellShapeCone, RequireDomain: 6, RequireInata: 12}
	save := NewBuffer()
	save.WriteInt32(C_SAVE_SPELL)
	writeSpellDef(save, nd)
	sendMsg(t, conn, save)

	defs = readCatalog()
	got := defs[20]
	if got == nil || got.Name != "Chidori" || got.Vital != 70 || got.Type != SpellTypeDamageHP ||
		got.MPCost != 30 || got.IsAoE != 1 || got.AoE != 1 || got.Shape != SpellShapeCone ||
		got.RequireDomain != 6 || got.RequireInata != 12 {
		t.Fatalf("spell 20 não persistiu: %+v", got)
	}
}

// Lançar spell: a Bola de Fogo (slot 0) causa dano no NPC à frente e gasta MP.
func TestCastSpell(t *testing.T) {
	store := NewMemStore()
	// NPC 5: passivo, HP alto (não morre num golpe), no tile acima do player (5,4)
	_ = store.SaveNpc(5, &NpcDef{Num: 5, Name: "Boneco", Sprite: 17, HP: 100, Behaviour: NpcFriendly, SpawnSecs: 60})
	m := BlankMap()
	m.Moral = 0 // zona perigosa: técnicas liberadas p/ o teste de cast
	m.Tiles[5][4].Type = AttrNpcSpawn
	m.Tiles[5][4].Data1 = 5
	_ = store.SaveMap(1, m)

	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7808", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7808")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	h := NewBuffer()
	h.WriteInt32(C_HELLO)
	h.WriteInt32(ProtocolVersion)
	h.WriteString("Ninja")
	h.WriteInt32(1)
	sendMsg(t, conn, h)

	// recebe a lista de spells aprendidas (iniciais: 1=Bola de Fogo, 2=Cura)
	sp := readUntil(t, conn, S_SPELLS)
	if n := sp.ReadInt32(); n < 1 {
		t.Fatalf("deveria ter aprendido spells iniciais, veio %d", n)
	}
	if first := sp.ReadInt32(); first != 1 {
		t.Fatalf("primeira spell deveria ser 1 (Bola de Fogo), veio %d", first)
	}

	// vira pra cima (NPC está em 5,4) e lança a Bola de Fogo (slot 0)
	d := NewBuffer()
	d.WriteInt32(C_DIR)
	d.WriteByte(DirUp)
	sendMsg(t, conn, d)
	cast := NewBuffer()
	cast.WriteInt32(C_CAST_SPELL)
	cast.WriteInt32(0)
	sendMsg(t, conn, cast)

	// NPC tomou dano: HP de 100 -> 80 (Vital 20 + Int/3=0)
	nv := readUntil(t, conn, S_NPC_VITALS)
	nv.ReadInt32() // slot
	if hp := nv.ReadInt32(); hp != 80 {
		t.Fatalf("NPC deveria ter 80 HP após a Bola de Fogo, veio %d", hp)
	}

	// efeito visual broadcast da spell 1 (com o nº da animação no fim)
	sc := readUntil(t, conn, S_SPELL_CAST)
	sc.ReadInt32() // casterIdx
	if num := sc.ReadInt32(); num != 1 {
		t.Fatalf("S_SPELL_CAST deveria ser da spell 1, veio %d", num)
	}
	sc.ReadInt32() // x
	sc.ReadInt32() // y
	sc.ReadByte()  // type
	if anim := sc.ReadInt32(); anim != 1 {
		t.Fatalf("S_SPELL_CAST deveria carregar a animação 1 (Bola de Fogo), veio %d", anim)
	}
}

// Editor de animações: pede o catálogo, salva e confere persistência.
func TestAnimEditor(t *testing.T) {
	store := NewMemStore()
	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7809", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7809")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	h := NewBuffer()
	h.WriteInt32(C_HELLO)
	h.WriteInt32(ProtocolVersion)
	h.WriteString("Animador")
	h.WriteInt32(1)
	sendMsg(t, conn, h)
	readUntil(t, conn, S_ANIM_DEFS) // drena o catálogo enviado automaticamente no login

	readCatalog := func() map[int32]*AnimationDef {
		req := NewBuffer()
		req.WriteInt32(C_REQUEST_ANIMS)
		sendMsg(t, conn, req)
		b := readUntil(t, conn, S_ANIM_DEFS)
		n := b.ReadInt32()
		if n != MaxAnimations {
			t.Fatalf("catálogo deveria ter %d slots, veio %d", MaxAnimations, n)
		}
		defs := make(map[int32]*AnimationDef, n)
		for i := int32(0); i < n; i++ {
			d := readAnimationDef(b)
			defs[d.Num] = d
		}
		return defs
	}

	defs := readCatalog()
	if d := defs[1]; d == nil || d.Name != "Explosão de Fogo" || d.Sprite[0] != 100 {
		t.Fatalf("animação 1 inicial errada: %+v", d)
	}

	nd := &AnimationDef{Num: 30, Name: "Rasengan FX", Sound: "ras.wav",
		Scale: 75, Sprite: [2]int32{120, 121}, Frames: [2]int32{6, 3}, LoopCount: [2]int32{1, 2}, LoopTime: [2]int32{60, 80}}
	save := NewBuffer()
	save.WriteInt32(C_SAVE_ANIM)
	writeAnimationDef(save, nd)
	sendMsg(t, conn, save)

	defs = readCatalog()
	got := defs[30]
	if got == nil || got.Name != "Rasengan FX" || got.Sprite[0] != 120 || got.Sprite[1] != 121 ||
		got.Frames[0] != 6 || got.LoopTime[1] != 80 || got.Scale != 75 {
		t.Fatalf("animação 30 não persistiu: %+v", got)
	}
}

// Editor de lojas: pede o catálogo, salva e confere persistência.
func TestShopEditor(t *testing.T) {
	store := NewMemStore()
	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7810", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7810")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	h := NewBuffer()
	h.WriteInt32(C_HELLO)
	h.WriteInt32(ProtocolVersion)
	h.WriteString("Dono")
	h.WriteInt32(1)
	sendMsg(t, conn, h)

	readCatalog := func() map[int32]*ShopDef {
		req := NewBuffer()
		req.WriteInt32(C_REQUEST_SHOPS)
		sendMsg(t, conn, req)
		b := readUntil(t, conn, S_SHOP_DEFS)
		n := b.ReadInt32()
		if n != MaxShops {
			t.Fatalf("catálogo deveria ter %d slots, veio %d", MaxShops, n)
		}
		defs := make(map[int32]*ShopDef, n)
		for i := int32(0); i < n; i++ {
			d := readShopDef(b)
			defs[d.Num] = d
		}
		return defs
	}

	defs := readCatalog()
	if d := defs[1]; d == nil || d.Name != "Loja Ninja" || d.Trades[0].Item != 1 {
		t.Fatalf("loja 1 inicial errada: %+v", d)
	}

	nd := &ShopDef{Num: 5, Name: "Mercadinho", BuyRate: 70}
	nd.Trades[0] = ShopTrade{Item: 2, ItemValue: 3, CostItem: 3, CostValue: 50}
	save := NewBuffer()
	save.WriteInt32(C_SAVE_SHOP)
	writeShopDef(save, nd)
	sendMsg(t, conn, save)

	defs = readCatalog()
	got := defs[5]
	if got == nil || got.Name != "Mercadinho" || got.BuyRate != 70 ||
		got.Trades[0].Item != 2 || got.Trades[0].ItemValue != 3 || got.Trades[0].CostValue != 50 {
		t.Fatalf("loja 5 não persistiu: %+v", got)
	}
}

// Loja: abrir via NPC lojista, comprar (gasta Ryo) e vender (ganha Ryo).
func TestShopBuySell(t *testing.T) {
	os.Setenv("MUGETSU_DEBUG_ITEMS", "1")
	defer os.Unsetenv("MUGETSU_DEBUG_ITEMS")
	store := NewMemStore()
	// NPC 5 = lojista da loja 1, em (5,4) acima do player
	_ = store.SaveNpc(5, &NpcDef{Num: 5, Name: "Vendedor", Sprite: 17, HP: 30, Behaviour: NpcShopkeeper, Shop: 1, SpawnSecs: 60})
	m := BlankMap()
	m.Tiles[5][4].Type = AttrNpcSpawn
	m.Tiles[5][4].Data1 = 5
	_ = store.SaveMap(1, m)

	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7811", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7811")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	hi := NewBuffer()
	hi.WriteInt32(C_HELLO)
	hi.WriteInt32(ProtocolVersion)
	hi.WriteString("Comprador")
	hi.WriteInt32(1)
	sendMsg(t, conn, hi)

	// lê o inventário de debug (acha o slot do Ryo, item 3 = 250)
	type invItem struct{ num, val int32 }
	inv := map[int32]invItem{}
	ryoSlot := int32(-1)
	for i := 0; i < 120; i++ {
		b := readMsg(t, conn)
		if b.ReadInt32() == S_INV_SLOT {
			idx, num, val := b.ReadInt32(), b.ReadInt32(), b.ReadInt32()
			inv[idx] = invItem{num, val}
			if num == 3 {
				ryoSlot = idx
				break
			}
		}
	}
	if ryoSlot < 0 || inv[ryoSlot].val != 250 {
		t.Fatalf("Ryo de debug não chegou (slot=%d)", ryoSlot)
	}

	// vira pro NPC e interage -> abre a loja
	dir := NewBuffer()
	dir.WriteInt32(C_DIR)
	dir.WriteByte(DirUp)
	sendMsg(t, conn, dir)
	it := NewBuffer()
	it.WriteInt32(C_INTERACT)
	sendMsg(t, conn, it)

	op := readUntil(t, conn, S_OPEN_SHOP)
	op.ReadInt32() // shopNum
	if name := op.ReadString(); name != "Loja Ninja" {
		t.Fatalf("loja aberta errada: %q", name)
	}
	op.ReadInt32()                         // buyRate
	op.ReadInt32()                         // nTrades
	if item := op.ReadInt32(); item != 1 { // trade 0 = Kunai
		t.Fatalf("trade 0 deveria ser Kunai(1), veio %d", item)
	}

	// compra o trade 0 (Kunai por 10 Ryo) -> Ryo 250 -> 240
	buy := NewBuffer()
	buy.WriteInt32(C_BUY_ITEM)
	buy.WriteInt32(0)
	sendMsg(t, conn, buy)
	var ryoAfterBuy int32 = -1
	for i := 0; i < 80 && ryoAfterBuy < 0; i++ {
		b := readMsg(t, conn)
		if b.ReadInt32() == S_INV_SLOT {
			idx, _, val := b.ReadInt32(), b.ReadInt32(), b.ReadInt32()
			if idx == ryoSlot {
				ryoAfterBuy = val
			}
		}
	}
	if ryoAfterBuy != 240 {
		t.Fatalf("após comprar Kunai, Ryo deveria ser 240, veio %d", ryoAfterBuy)
	}

	// vende a Poção de Vida (item 2, price 25, buyRate 50 -> +12 por unidade * 5 = 62)
	// acha o slot das 5 poções
	potSlot := int32(-1)
	for idx, x := range inv {
		if x.num == 2 && x.val == 5 {
			potSlot = idx
		}
	}
	if potSlot < 0 {
		t.Fatalf("poções de debug não encontradas")
	}
	sell := NewBuffer()
	sell.WriteInt32(C_SELL_ITEM)
	sell.WriteInt32(potSlot)
	sendMsg(t, conn, sell)
	var ryoAfterSell, potAfter int32 = -1, -1
	for i := 0; i < 80 && (ryoAfterSell < 0 || potAfter < 0); i++ {
		b := readMsg(t, conn)
		if b.ReadInt32() == S_INV_SLOT {
			idx, num, val := b.ReadInt32(), b.ReadInt32(), b.ReadInt32()
			if idx == ryoSlot {
				ryoAfterSell = val
			} else if idx == potSlot {
				potAfter = num // deve esvaziar (num 0)
			}
		}
	}
	// 25 * 5 * 50 / 100 = 62
	if ryoAfterSell != 240+62 {
		t.Fatalf("após vender 5 poções, Ryo deveria ser %d, veio %d", 240+62, ryoAfterSell)
	}
	if potAfter != 0 {
		t.Fatalf("slot das poções deveria esvaziar após vender (num=%d)", potAfter)
	}
}

// Banco: abrir via tile BANK, depositar e retirar (com itens de debug).
func TestBank(t *testing.T) {
	os.Setenv("MUGETSU_DEBUG_ITEMS", "1")
	defer os.Unsetenv("MUGETSU_DEBUG_ITEMS")
	store := NewMemStore()
	m := BlankMap()
	m.Tiles[5][4].Type = AttrBank // tile de banco acima do player
	_ = store.SaveMap(1, m)

	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7812", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7812")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	// registra + login + cria char -> entra (com itens de debug)
	reg := NewBuffer()
	reg.WriteInt32(C_NEW_ACCOUNT)
	reg.WriteInt32(ProtocolVersion)
	reg.WriteString("banker")
	reg.WriteString("senha123")
	reg.WriteString("segredo")
	sendMsg(t, conn, reg)
	readUntil(t, conn, S_ALERT)
	login := NewBuffer()
	login.WriteInt32(C_LOGIN)
	login.WriteInt32(ProtocolVersion)
	login.WriteString("banker")
	login.WriteString("senha123")
	sendMsg(t, conn, login)
	readUntil(t, conn, S_NEW_CHAR)
	add := NewBuffer()
	add.WriteInt32(C_ADD_CHAR)
	add.WriteString("Gaara")
	add.WriteByte(0)
	add.WriteInt32(1)
	add.WriteInt32(7)
	add.WriteByte(1)
	sendMsg(t, conn, add)
	readUntil(t, conn, S_HELLO_OK)

	// acha o slot do Ryo (item 3 = 250) nos itens de debug
	ryoSlot := int32(-1)
	for i := 0; i < 120 && ryoSlot < 0; i++ {
		b := readMsg(t, conn)
		if b.ReadInt32() == S_INV_SLOT {
			idx, num, _ := b.ReadInt32(), b.ReadInt32(), b.ReadInt32()
			if num == 3 {
				ryoSlot = idx
			}
		}
	}
	if ryoSlot < 0 {
		t.Fatalf("Ryo de debug não chegou")
	}

	// vira pra cima e interage com o tile de banco -> S_BANK (99 vazios)
	dir := NewBuffer()
	dir.WriteInt32(C_DIR)
	dir.WriteByte(DirUp)
	sendMsg(t, conn, dir)
	it := NewBuffer()
	it.WriteInt32(C_INTERACT)
	sendMsg(t, conn, it)
	bk := readUntil(t, conn, S_BANK)
	if n := bk.ReadInt32(); n != MaxBank {
		t.Fatalf("banco deveria ter %d slots, veio %d", MaxBank, n)
	}

	readBankSlot0 := func() (int32, int32) {
		b := readUntil(t, conn, S_BANK)
		b.ReadInt32()                       // n
		return b.ReadInt32(), b.ReadInt32() // slot 0
	}

	// deposita 100 Ryo
	dep := NewBuffer()
	dep.WriteInt32(C_DEPOSIT_ITEM)
	dep.WriteInt32(ryoSlot)
	dep.WriteInt32(100)
	sendMsg(t, conn, dep)
	if num, val := readBankSlot0(); num != 3 || val != 100 {
		t.Fatalf("após depositar, banco slot 0 deveria ser Ryo x100, veio num=%d val=%d", num, val)
	}

	// retira 40 -> banco fica com 60
	wd := NewBuffer()
	wd.WriteInt32(C_WITHDRAW_ITEM)
	wd.WriteInt32(0)
	wd.WriteInt32(40)
	sendMsg(t, conn, wd)
	if num, val := readBankSlot0(); num != 3 || val != 60 {
		t.Fatalf("após retirar 40, banco slot 0 deveria ser Ryo x60, veio num=%d val=%d", num, val)
	}

	// persistência: o banco foi salvo na conta
	var acc *Account
	for i := 0; i < 20; i++ {
		acc, _ = store.LoadAccount("banker")
		if acc != nil && len(acc.Bank) > 0 && acc.Bank[0].Num == 3 {
			break
		}
		time.Sleep(25 * time.Millisecond)
	}
	if acc == nil || len(acc.Bank) == 0 || acc.Bank[0].Num != 3 || acc.Bank[0].Value != 60 {
		t.Fatalf("banco não persistiu na conta: %+v", acc != nil && len(acc.Bank) > 0)
	}
}

// Chat: mensagem no canal mapa chega aos dois jogadores; global também.
func TestChatAndParty(t *testing.T) {
	store := NewMemStore()
	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7813", game) }()
	time.Sleep(150 * time.Millisecond)

	join := func(name string) net.Conn {
		c, err := net.Dial("tcp", "127.0.0.1:7813")
		if err != nil {
			t.Fatalf("dial: %v", err)
		}
		h := NewBuffer()
		h.WriteInt32(C_HELLO)
		h.WriteInt32(ProtocolVersion)
		h.WriteString(name)
		h.WriteInt32(1)
		sendMsg(t, c, h)
		readUntil(t, c, S_PLAYER_XY)
		return c
	}
	a := join("Aragami")
	b := join("Byak")

	// A manda chat no mapa -> B recebe
	ch := NewBuffer()
	ch.WriteInt32(C_CHAT)
	ch.WriteByte(ChatMap)
	ch.WriteString("ola mundo")
	sendMsg(t, a, ch)
	got := readUntil(t, b, S_CHAT)
	got.ReadByte() // canal
	if name := got.ReadString(); name != "Aragami" {
		t.Fatalf("chat veio de %q", name)
	}
	if msg := got.ReadString(); msg != "ola mundo" {
		t.Fatalf("msg errada: %q", msg)
	}

	// A convida B p/ grupo
	idxA := 1 // A é o 1º a entrar
	// descobre idx de B: A recebeu S_PLAYER_DATA de B; mas simplificamos: B é idx 2
	inv := NewBuffer()
	inv.WriteInt32(C_PARTY_INVITE)
	inv.WriteInt32(2) // idx de B
	sendMsg(t, a, inv)
	_ = idxA
	pinv := readUntil(t, b, S_PARTY_INVITE)
	pinv.ReadInt32() // fromIdx
	if from := pinv.ReadString(); from != "Aragami" {
		t.Fatalf("convite veio de %q", from)
	}

	// B aceita -> ambos recebem S_PARTY com 2 membros
	acc := NewBuffer()
	acc.WriteInt32(C_PARTY_ACCEPT)
	sendMsg(t, b, acc)
	pp := readUntil(t, a, S_PARTY)
	if n := pp.ReadInt32(); n != 2 {
		t.Fatalf("grupo deveria ter 2 membros, veio %d", n)
	}
}

// Troca P2P: A pede -> B aceita -> A oferece Ryo -> ambos confirmam -> B recebe.
func TestTradeP2P(t *testing.T) {
	os.Setenv("MUGETSU_DEBUG_ITEMS", "1")
	defer os.Unsetenv("MUGETSU_DEBUG_ITEMS")
	store := NewMemStore()
	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7814", game) }()
	time.Sleep(150 * time.Millisecond)

	join := func(name string) (net.Conn, int32) {
		c, err := net.Dial("tcp", "127.0.0.1:7814")
		if err != nil {
			t.Fatalf("dial: %v", err)
		}
		h := NewBuffer()
		h.WriteInt32(C_HELLO)
		h.WriteInt32(ProtocolVersion)
		h.WriteString(name)
		h.WriteInt32(1)
		sendMsg(t, c, h)
		// acha o slot do Ryo (debug)
		ryo := int32(-1)
		for i := 0; i < 120 && ryo < 0; i++ {
			b := readMsg(t, c)
			if b.ReadInt32() == S_INV_SLOT {
				idx, num, _ := b.ReadInt32(), b.ReadInt32(), b.ReadInt32()
				if num == 3 {
					ryo = idx
				}
			}
		}
		if ryo < 0 {
			t.Fatalf("%s não recebeu Ryo de debug", name)
		}
		return c, ryo
	}
	a, ryoA := join("Doador")
	b, _ := join("Recebedor")

	// A pede troca a B (idx 2)
	req := NewBuffer()
	req.WriteInt32(C_TRADE_REQUEST)
	req.WriteInt32(2)
	sendMsg(t, a, req)
	readUntil(t, b, S_TRADE_REQUEST)

	// B aceita -> ambos S_TRADE_OPEN
	acc := NewBuffer()
	acc.WriteInt32(C_TRADE_ACCEPT)
	sendMsg(t, b, acc)
	readUntil(t, a, S_TRADE_OPEN)
	readUntil(t, b, S_TRADE_OPEN)
	readUntil(t, b, S_TRADE_UPDATE) // drena o update inicial (ofertas vazias)

	// A oferece 100 Ryo (slot do Ryo = 6 com os itens de debug; usa C_TRADE_ADD)
	// descobre o slot do Ryo de A relendo? simplificamos: debug põe Ryo no último slot.
	// Em vez de adivinhar, A oferece a partir do slot que tem Ryo: varremos 0..23 não dá aqui.
	// Os itens de debug: Kunai(0),Colete(1),Bandana(2),Protetor(3),Poções(4),PoçõesChakra(5),Ryo(6)
	add := NewBuffer()
	add.WriteInt32(C_TRADE_ADD)
	add.WriteInt32(ryoA) // slot real do Ryo
	add.WriteInt32(100)
	sendMsg(t, a, add)
	// B recebe update mostrando a oferta de A (theirs = 1 item: Ryo 100)
	upd := readUntil(t, b, S_TRADE_UPDATE)
	nMine := upd.ReadInt32() // a oferta de B (vazia)
	for i := int32(0); i < nMine*2; i++ {
		upd.ReadInt32()
	}
	nTheirs := upd.ReadInt32()
	if nTheirs != 1 {
		t.Fatalf("B deveria ver 1 item ofertado por A, veio %d", nTheirs)
	}
	if num, val := upd.ReadInt32(), upd.ReadInt32(); num != 3 || val != 100 {
		t.Fatalf("oferta de A errada: num=%d val=%d", num, val)
	}

	// ambos confirmam -> troca executa, B recebe Ryo
	for _, conn := range []net.Conn{a, b} {
		cf := NewBuffer()
		cf.WriteInt32(C_TRADE_CONFIRM)
		sendMsg(t, conn, cf)
	}
	// B deve receber o Ryo (S_INV_SLOT num 3, value 350) e o S_TRADE_CLOSE.
	got := false
	for i := 0; i < 40 && !got; i++ {
		msg := readMsg(t, b)
		if msg.ReadInt32() == S_INV_SLOT {
			_, num, val := msg.ReadInt32(), msg.ReadInt32(), msg.ReadInt32()
			if num == 3 && val >= 350 {
				got = true
			}
		}
	}
	if !got {
		t.Fatalf("B não recebeu os 100 Ryo da troca")
	}
}
