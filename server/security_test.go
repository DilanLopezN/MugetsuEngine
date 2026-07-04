package main

import (
	"strings"
	"testing"
)

func TestReadStringTruncatesButKeepsAlignment(t *testing.T) {
	b := NewBuffer()
	long := strings.Repeat("x", maxStringBytes+200)
	b.WriteString(long)
	b.WriteInt32(12345)

	r := FromBytes(b.Bytes())
	got := r.ReadString()
	if len(got) != maxStringBytes {
		t.Fatalf("string truncada com tamanho errado: %d", len(got))
	}
	if next := r.ReadInt32(); next != 12345 {
		t.Fatalf("buffer desalinhou após string longa: %d", next)
	}
}

func TestInvalidDirectionDoesNotMutatePlayer(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)

	g.move(p.client, 99)
	if p.x != 5 || p.y != 5 || p.dir != DirDown {
		t.Fatalf("move inválido alterou player: x=%d y=%d dir=%d", p.x, p.y, p.dir)
	}

	g.face(p.client, 99)
	if p.dir != DirDown {
		t.Fatalf("face inválido alterou direção: %d", p.dir)
	}
}

func TestPasswordCheck(t *testing.T) {
	acc := newAccountRecord("tester", "senha123", "segredo")
	if !acc.checkPassword("senha123") {
		t.Fatalf("senha correta recusada")
	}
	if acc.checkPassword("errada") {
		t.Fatalf("senha errada aceita")
	}
}

func TestTileScaleIsClampedInMapProtocol(t *testing.T) {
	m := BlankMap()
	m.Tiles[0][0].Layer[0].Scale = MaxTileScale + 1000
	m.Tiles[0][0].Layer[1].Scale = 1
	m.Tiles[0][0].Layer[2].Scale = -50
	m.Tiles[0][0].Layer[3].AnimFrames = []TileAnimFrame{
		{Tileset: 2, X: 64, Y: 96, FrameW: 64, FrameH: 32},
	}

	b := NewBuffer()
	WriteMap(b, 1, m)

	_, got := ReadMap(FromBytes(b.Bytes()))
	if got.Tiles[0][0].Layer[0].Scale != MaxTileScale {
		t.Fatalf("escala alta não foi limitada: %d", got.Tiles[0][0].Layer[0].Scale)
	}
	if got.Tiles[0][0].Layer[1].Scale != MinTileScale {
		t.Fatalf("escala baixa positiva não foi limitada: %d", got.Tiles[0][0].Layer[1].Scale)
	}
	if got.Tiles[0][0].Layer[2].Scale != 100 {
		t.Fatalf("escala inválida não voltou ao padrão: %d", got.Tiles[0][0].Layer[2].Scale)
	}
	fr := got.Tiles[0][0].Layer[3].AnimFrames[0]
	if fr.Tileset != 2 || fr.X != 64 || fr.Y != 96 || fr.FrameW != 64 || fr.FrameH != 32 {
		t.Fatalf("frame animado perdeu dimensões: %+v", fr)
	}
}

func TestEnterGameNormalizesBadSpawnState(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	c := fakeClient(t)

	if !g.enterGame(c, nil, "  ", 0, 9999, 9999, -10, 99, nil) {
		t.Fatalf("enterGame falhou")
	}
	p := g.byClient[c]
	if p == nil {
		t.Fatalf("player não foi registrado")
	}
	if p.name != "Player" || p.sprite != 1 || p.mapNum != StartMap || p.x != StartX || p.y != StartY || p.dir != DirDown {
		t.Fatalf("spawn não normalizado: name=%q sprite=%d map=%d x=%d y=%d dir=%d", p.name, p.sprite, p.mapNum, p.x, p.y, p.dir)
	}
}

// Conta sem acesso NÃO salva definições (mesmo gate do dispatcher cSave*) —
// checklist da PARTE 1.4 do PLANO_BUILD_E_ONLINE.md: a barreira real do build
// de jogo é o servidor, não o cliente.
func TestSaveDefsRejectedWithoutAccess(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown) // access 0 (jogador comum)
	hack := &SpellDef{Num: 222, Name: "Hack", Type: SpellTypeDamageHP, Vital: 9999}
	if g.requireAccess(p.client, AccessDeveloper) { // mesmo gate do case cSaveSpell
		g.saveSpell(hack)
	}
	if g.spellDefs[222] != nil {
		t.Fatalf("def foi salva por conta SEM acesso")
	}
	p.access = AccessDeveloper // com acesso passa
	if g.requireAccess(p.client, AccessDeveloper) {
		g.saveSpell(hack)
	}
	if g.spellDefs[222] == nil {
		t.Fatalf("developer deveria conseguir salvar a def")
	}
}

// WeatherDef: round-trip do wire + save no catálogo (editor de Clima).
func TestWeatherDefRoundTripAndSave(t *testing.T) {
	in := &WeatherDef{Num: 3, Name: "Sakura", Shape: 2, Count: 80, SpeedMin: 18, SpeedMax: 46,
		WindMin: 14, WindMax: 52, Sway: 34, SizeMin: 2, SizeMax: 4, Spin: 20,
		R: 250, G: 183, B: 209, AlphaMin: 50, AlphaMax: 90,
		TintR: 255, TintG: 191, TintB: 216, TintA: 4, Clouds: 1, Birds: 1}
	b := NewBuffer()
	writeWeatherDef(b, in)
	out := readWeatherDef(FromBytes(b.Bytes()))
	if *out != *in {
		t.Fatalf("round-trip perdeu campos: %+v != %+v", out, in)
	}
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.saveWeather(in)
	if g.weatherDefs[3] == nil || g.weatherDefs[3].Name != "Sakura" {
		t.Fatalf("clima não entrou no catálogo")
	}
	loaded, _ := store.LoadAllWeathers()
	if loaded[3] == nil {
		t.Fatalf("clima não persistiu no store")
	}
}
