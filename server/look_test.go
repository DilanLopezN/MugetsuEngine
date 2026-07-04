package main

import (
	"testing"
	"time"
)

// Criação com aparência em camadas: herda técnicas/atributos da classe mas NÃO
// a sprite (fica 1 = "não transformado" do look), e o look persiste no Character.
func TestAddCharWithLookInheritsClassButNotSprite(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.classDefs[2] = &ClassDef{Num: 2, Name: "Feiticeiro", Stats: [5]int32{2, 2, 2, 2, 2},
		MaleSprites: []int32{7}, SpellUnlocks: []ClassSpellUnlock{{Level: 1, Spell: 1}}}
	c := fakeClient(t)
	g.sessions[c] = &Account{Login: "conta1"}

	g.addChar(c, "NinjaLook", 0, 2, 7, 1,
		&CharLook{Base: "corpo_m1", Tone: 3, Hair: "espetado", Eyes: "azul", Clothes: "kimono"})

	ch := g.sessions[c].Char
	if ch == nil {
		t.Fatal("personagem não criado")
	}
	if ch.Look == nil || ch.Look.Base != "corpo_m1" || ch.Look.Tone != 3 {
		t.Fatalf("look não persistiu: %+v", ch.Look)
	}
	if ch.Sprite != 1 || ch.Look.Sprite != 1 {
		t.Fatalf("com look a sprite da classe não deve ser herdada: sprite=%d look.sprite=%d",
			ch.Sprite, ch.Look.Sprite)
	}
	if len(ch.Spells) == 0 || ch.Spells[0] != 1 {
		t.Fatalf("técnicas da classe deviam ser herdadas: %v", ch.Spells)
	}
	p := g.byClient[c]
	if p == nil || p.look == nil || p.look.Base != "corpo_m1" {
		t.Fatalf("player em jogo devia carregar o look: %+v", p)
	}
}

// Nomes de arquivo maliciosos ou base vazia derrubam o look inteiro (cai no
// modo sprite numérica com a sprite da classe).
func TestAddCharSanitizesLook(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.classDefs[2] = &ClassDef{Num: 2, Name: "Feiticeiro", Stats: [5]int32{2, 2, 2, 2, 2},
		MaleSprites: []int32{7}}
	c := fakeClient(t)
	g.sessions[c] = &Account{Login: "conta2"}

	g.addChar(c, "NinjaHack", 0, 2, 7, 1, &CharLook{Base: "../fora/do/lugar", Hair: "ok"})

	ch := g.sessions[c].Char
	if ch == nil {
		t.Fatal("personagem não criado")
	}
	if ch.Look != nil {
		t.Fatalf("look com base inválida devia ser descartado: %+v", ch.Look)
	}
	if ch.Sprite != 7 {
		t.Fatalf("sem look a sprite da classe vale: sprite=%d", ch.Sprite)
	}
}

// Camada individual inválida é limpa sem derrubar o look (base continua).
func TestSanitizeLookClearsBadLayerOnly(t *testing.T) {
	l := sanitizeLook(&CharLook{Base: "corpo", Hair: "a/b", Eyes: "olhos", Tone: 99})
	if l == nil {
		t.Fatal("look com base válida não devia ser descartado")
	}
	if l.Hair != "" || l.Eyes != "olhos" {
		t.Fatalf("só a camada inválida devia ser limpa: hair=%q eyes=%q", l.Hair, l.Eyes)
	}
	if l.Tone != 0 {
		t.Fatalf("tom fora da paleta devia voltar a 0: %d", l.Tone)
	}
}

// O playerDataPacket replica a aparência no FIM do wire (compat com o resto).
func TestPlayerDataPacketCarriesLook(t *testing.T) {
	p := &Player{index: 4, name: "Ninja", sprite: 1, mapNum: 1, x: 2, y: 3, dir: DirDown,
		look: &CharLook{Sprite: 1, Base: "corpo_m1", Tone: 2, Hair: "h", Eyes: "e", Clothes: "c"}}
	pkt := playerDataPacket(p)
	b := FromBytes(pkt[4:]) // pula o prefixo de tamanho do frame
	if id := b.ReadInt32(); id != S_PLAYER_DATA {
		t.Fatalf("packet id = %d", id)
	}
	b.ReadInt32()  // idx
	b.ReadString() // nome
	b.ReadInt32()  // sprite
	b.ReadInt32()  // mapa
	b.ReadInt32()  // x
	b.ReadInt32()  // y
	b.ReadByte()   // dir
	if has := b.ReadByte(); has != 1 {
		t.Fatalf("flag de look = %d, quer 1", has)
	}
	if sp, base, tone := b.ReadInt32(), b.ReadString(), b.ReadInt32(); sp != 1 || base != "corpo_m1" || tone != 2 {
		t.Fatalf("look errado no wire: sprite=%d base=%q tone=%d", sp, base, tone)
	}
	if hair, eyes, clothes := b.ReadString(), b.ReadString(), b.ReadString(); hair != "h" || eyes != "e" || clothes != "c" {
		t.Fatalf("camadas erradas no wire: %q %q %q", hair, eyes, clothes)
	}
}

// Autosave periódico (MELHORIAS §4): o combatTick persiste os personagens
// logados a cada autosaveMs — um crash não perde mais que ~2min de progresso.
func TestAutosavePersistsLoggedPlayers(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 7, 9, DirDown)
	p.account = &Account{Login: "auto1", Char: &Character{Name: "P1", Level: 1}}
	g.lastAutosaveMs = 0 // já passou do intervalo: o próximo tick salva

	g.combatTick()

	// o save é assíncrono (snapshot + goroutine): espera aparecer no store
	deadline := time.Now().Add(2 * time.Second)
	for {
		if a, err := store.LoadAccount("auto1"); err == nil && a.Char != nil &&
			a.Char.X == 7 && a.Char.Y == 9 {
			return
		}
		if time.Now().After(deadline) {
			t.Fatal("autosave não persistiu o personagem no store")
		}
		time.Sleep(10 * time.Millisecond)
	}
}
