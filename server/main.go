package main

// Servidor Mugetsu — ponto de entrada. Conecta no Postgres (persistência),
// pré-carrega os mapas, sobe o ator do mundo e escuta TCP.

import (
	"flag"
	"log"
	"os"
	"os/signal"
	"strconv"
	"syscall"
)

func logf(format string, a ...any) {
	log.Printf(format, a...)
}

// envInt lê um inteiro de uma env var (com default). Usado p/ limites
// configuráveis — a engine nova não herda os tetos fixos do VB6.
func envInt(key string, def int) int {
	if v := os.Getenv(key); v != "" {
		if n, err := strconv.Atoi(v); err == nil && n > 0 {
			return n
		}
	}
	return def
}

const defaultDSN = "postgres://mugetsu:mugetsu@localhost:55432/mugetsu?sslmode=disable"

func main() {
	addr := flag.String("addr", ":7777", "endereco de escuta")
	dsn := flag.String("db", "", "DSN do Postgres (ou env MUGETSU_DB)")
	flag.Parse()

	log.SetFlags(log.Ltime)

	conn := *dsn
	if conn == "" {
		conn = os.Getenv("MUGETSU_DB")
	}
	if conn == "" {
		conn = defaultDSN
	}

	logf("Mugetsu Server iniciando — conectando ao Postgres...")
	store, err := NewPgStore(conn)
	if err != nil {
		log.Fatalf("nao foi possivel conectar ao Postgres: %v\n(suba o banco com: docker compose up -d db)", err)
	}
	defer store.Close()

	world := NewWorld(store)
	world.seedWorld() // popula o mapa inicial com NPCs se o banco estiver vazio
	game := NewGame(world, store)
	go game.Run()

	// encerramento gracioso: ao receber SIGINT/SIGTERM, salva todos os jogadores
	// antes de sair (evita perder progresso ao derrubar o servidor).
	sig := make(chan os.Signal, 1)
	signal.Notify(sig, os.Interrupt, syscall.SIGTERM)
	go func() {
		<-sig
		logf("sinal de encerramento recebido — salvando jogadores...")
		game.Shutdown()
		store.Close()
		os.Exit(0)
	}()

	if err := ListenAndServe(*addr, game); err != nil {
		log.Fatalf("listen: %v", err)
	}
}
