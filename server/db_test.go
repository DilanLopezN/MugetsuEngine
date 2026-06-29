package main

import (
	"net"
	"os"
	"testing"
	"time"
)

// Teste de integração contra um Postgres real. Só roda se MUGETSU_DB estiver
// setado (ex.: docker compose up -d db). Caso contrário é pulado.
func TestPgStore(t *testing.T) {
	dsn := os.Getenv("MUGETSU_DB")
	if dsn == "" {
		t.Skip("MUGETSU_DB não setado — pulando teste de Postgres")
	}
	store, err := NewPgStore(dsn)
	if err != nil {
		t.Fatalf("conectar: %v", err)
	}
	defer store.Close()

	login := "test_" + newSalt()[:8]

	// cria conta
	acc := newAccountRecord(login, "senha123", "ramen")
	if err := store.CreateAccount(acc); err != nil {
		t.Fatalf("CreateAccount: %v", err)
	}
	// duplicada deve falhar
	if err := store.CreateAccount(newAccountRecord(login, "x", "")); err != ErrAccountExists {
		t.Fatalf("esperava ErrAccountExists, veio %v", err)
	}

	// adiciona personagem e salva
	acc.Char = &Character{Name: "Char_" + login[5:], Sprite: 7, Map: 1, X: 3, Y: 4, Level: 1}
	if err := store.SaveAccount(acc); err != nil {
		t.Fatalf("SaveAccount: %v", err)
	}

	// recarrega e confere
	loaded, err := store.LoadAccount(login)
	if err != nil {
		t.Fatalf("LoadAccount: %v", err)
	}
	if !loaded.checkPassword("senha123") {
		t.Fatalf("senha não confere")
	}
	if loaded.Char == nil || loaded.Char.Sprite != 7 || loaded.Char.X != 3 || loaded.Char.Y != 4 {
		t.Fatalf("char não persistiu: %+v", loaded.Char)
	}

	// nomes de char
	names, _ := store.AllCharNames()
	found := false
	for _, n := range names {
		if n == acc.Char.Name {
			found = true
		}
	}
	if !found {
		t.Fatalf("nome de char não apareceu em AllCharNames")
	}

	// mapas
	m := BlankMap()
	m.Name = "MapaTeste"
	m.Tiles[2][2].Type = 2
	m.Tiles[2][2].Data1 = 5
	if err := store.SaveMap(99, m); err != nil {
		t.Fatalf("SaveMap: %v", err)
	}
	maps, err := store.LoadAllMaps()
	if err != nil {
		t.Fatalf("LoadAllMaps: %v", err)
	}
	if mm := maps[99]; mm == nil || mm.Name != "MapaTeste" || mm.Tiles[2][2].Data1 != 5 {
		t.Fatalf("mapa 99 não persistiu corretamente: %+v", maps[99])
	}
}

// Servidor INTEIRO contra o Postgres real: registra/loga/cria char via TCP e
// confere que o personagem foi persistido no banco. Gated por MUGETSU_DB.
func TestServerWithPostgres(t *testing.T) {
	dsn := os.Getenv("MUGETSU_DB")
	if dsn == "" {
		t.Skip("MUGETSU_DB não setado — pulando")
	}
	store, err := NewPgStore(dsn)
	if err != nil {
		t.Fatalf("conectar: %v", err)
	}
	defer store.Close()

	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7801", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7801")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	login := "srv_" + newSalt()[:8]
	charName := "C" + login[4:]

	reg := NewBuffer()
	reg.WriteInt32(C_NEW_ACCOUNT)
	reg.WriteInt32(ProtocolVersion)
	reg.WriteString(login)
	reg.WriteString("senha123")
	reg.WriteString("ramen")
	sendMsg(t, conn, reg)
	readUntil(t, conn, S_ALERT)

	lg := NewBuffer()
	lg.WriteInt32(C_LOGIN)
	lg.WriteInt32(ProtocolVersion)
	lg.WriteString(login)
	lg.WriteString("senha123")
	sendMsg(t, conn, lg)
	readUntil(t, conn, S_NEW_CHAR)

	add := NewBuffer()
	add.WriteInt32(C_ADD_CHAR)
	add.WriteString(charName)
	add.WriteByte(0)
	add.WriteInt32(1)
	add.WriteInt32(9)
	add.WriteByte(2)
	sendMsg(t, conn, add)
	readUntil(t, conn, S_HELLO_OK)

	// dá tempo do save assíncrono (worker) gravar no banco
	time.Sleep(300 * time.Millisecond)

	acc, err := store.LoadAccount(login)
	if err != nil {
		t.Fatalf("conta não persistiu: %v", err)
	}
	if acc.Char == nil || acc.Char.Name != charName || acc.Char.Sprite != 9 {
		t.Fatalf("personagem não persistiu no banco: %+v", acc.Char)
	}
}
