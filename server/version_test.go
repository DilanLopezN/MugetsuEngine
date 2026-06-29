package main

import (
	"net"
	"testing"
	"time"
)

// Cliente com versão errada recebe S_ALERT e tem a conexão derrubada.
func TestVersionHandshakeRejects(t *testing.T) {
	store := NewMemStore()
	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7831", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7831")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	h := NewBuffer()
	h.WriteInt32(C_HELLO)
	h.WriteInt32(ProtocolVersion + 999) // versão inválida
	h.WriteString("Velho")
	h.WriteInt32(1)
	sendMsg(t, conn, h)

	// deve receber um S_ALERT explicando a incompatibilidade
	b := readUntil(t, conn, S_ALERT)
	if msg := b.ReadString(); msg == "" {
		t.Fatalf("esperava mensagem de alerta de versão")
	}

	// e a conexão deve ser encerrada pelo servidor
	conn.SetReadDeadline(time.Now().Add(time.Second))
	buf := make([]byte, 1)
	if _, err := conn.Read(buf); err == nil {
		t.Fatalf("esperava conexão encerrada após versão incompatível")
	}
}

// Versão correta entra normalmente (recebe o mapa).
func TestVersionHandshakeAccepts(t *testing.T) {
	store := NewMemStore()
	game := NewGame(NewWorld(store), store)
	go game.Run()
	go func() { _ = ListenAndServe("127.0.0.1:7832", game) }()
	time.Sleep(150 * time.Millisecond)

	conn, err := net.Dial("tcp", "127.0.0.1:7832")
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	h := NewBuffer()
	h.WriteInt32(C_HELLO)
	h.WriteInt32(ProtocolVersion)
	h.WriteString("Novo")
	h.WriteInt32(1)
	sendMsg(t, conn, h)

	readUntil(t, conn, S_MAP_DATA) // entrou
}
