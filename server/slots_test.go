package main

import (
	"net"
	"os"
	"testing"
	"time"
)

// TestMain dá acesso de staff aos convidados durante os testes (como o start.sh
// faz no dev), para que os testes de editor (que entram como convidado e salvam
// defs) continuem passando com o gate de access level ativo.
func TestMain(m *testing.M) {
	os.Setenv("MUGETSU_GUEST_ACCESS", "5")
	maxConnsPerIP = 0
	ipLimit = &ipLimiter{counts: make(map[string]int)}
	os.Exit(m.Run())
}

// allocSlot deve dar o menor índice livre em 1..MaxPlayers, reutilizar buracos e
// retornar 0 quando o servidor está cheio. Game ocioso (sem Run): acesso direto
// ao estado é seguro.
func TestAllocSlot(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)

	if s := g.allocSlot(); s != 1 {
		t.Fatalf("slot inicial = %d, quer 1", s)
	}
	g.players[1] = &Player{index: 1}
	g.players[2] = &Player{index: 2}
	g.players[3] = &Player{index: 3}
	if s := g.allocSlot(); s != 4 {
		t.Fatalf("próximo slot = %d, quer 4", s)
	}
	// libera o buraco do meio -> deve ser reutilizado
	delete(g.players, 2)
	if s := g.allocSlot(); s != 2 {
		t.Fatalf("slot reutilizado = %d, quer 2", s)
	}
	// lota o servidor -> allocSlot retorna 0
	for i := 1; i <= MaxPlayers; i++ {
		g.players[i] = &Player{index: i}
	}
	if s := g.allocSlot(); s != 0 {
		t.Fatalf("servidor cheio deveria dar 0, deu %d", s)
	}
}

// recomputeHighIndex acha o maior slot em uso após uma saída.
func TestRecomputeHighIndex(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)

	g.players[2] = &Player{index: 2}
	g.players[5] = &Player{index: 5}
	g.highIndex = 5

	delete(g.players, 5)
	g.recomputeHighIndex()
	if g.highIndex != 2 {
		t.Fatalf("highIndex após sair o 5 = %d, quer 2", g.highIndex)
	}
	delete(g.players, 2)
	g.recomputeHighIndex()
	if g.highIndex != 0 {
		t.Fatalf("highIndex vazio = %d, quer 0", g.highIndex)
	}
}

// Integração: ao desconectar, o slot é liberado e reutilizado pela próxima conexão.
func TestSlotReuseOnDisconnect(t *testing.T) {
	store := NewMemStore()
	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7815", game) }()
	time.Sleep(150 * time.Millisecond)

	dialHello := func(name string) (net.Conn, int32) {
		conn, err := net.Dial("tcp", "127.0.0.1:7815")
		if err != nil {
			t.Fatalf("dial: %v", err)
		}
		h := NewBuffer()
		h.WriteInt32(C_HELLO)
		h.WriteInt32(ProtocolVersion)
		h.WriteString(name)
		h.WriteInt32(1)
		sendMsg(t, conn, h)
		return conn, readUntil(t, conn, S_HELLO_OK).ReadInt32()
	}

	connA, idxA := dialHello("A")
	if idxA != 1 {
		t.Fatalf("primeiro slot = %d, quer 1", idxA)
	}
	connA.Close()
	time.Sleep(150 * time.Millisecond) // deixa o servidor processar o cLeave

	connB, idxB := dialHello("B")
	defer connB.Close()
	if idxB != 1 {
		t.Fatalf("slot não reutilizado após desconexão: B = %d, quer 1", idxB)
	}
}
