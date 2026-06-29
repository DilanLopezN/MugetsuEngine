package main

import "testing"

func TestClassDefRoundTrip(t *testing.T) {
	d := &ClassDef{
		Num: 5, Name: "Médico", Desc: "cura", Locked: 1,
		Stats: [5]int32{2, 3, 4, 1, 5}, StartPoints: 7,
		MaleSprites: []int32{10, 11}, FemaleSprites: []int32{20},
		StartItems:  []ClassStartItem{{Item: 2, Value: 5}, {Item: 7, Value: 1}},
		StartSpells: []int32{1, 4},
	}
	b := NewBuffer()
	writeClassDef(b, d)
	got := readClassDef(FromBytes(b.Bytes()))
	if got.Num != 5 || got.Name != "Médico" || got.Locked != 1 || got.StartPoints != 7 ||
		got.Stats[2] != 4 || len(got.MaleSprites) != 2 || got.MaleSprites[1] != 11 ||
		len(got.FemaleSprites) != 1 || len(got.StartItems) != 2 || got.StartItems[0].Value != 5 ||
		len(got.StartSpells) != 2 || got.StartSpells[1] != 4 {
		t.Fatalf("round-trip divergente: %+v", got)
	}
}

func TestApplyClassOnCreate(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)

	// Ninjutsu (2): Int alto, 3 Poções de Chakra (item 7), Bola de Fogo (spell 1)
	def := g.classDefs[2]
	if def == nil {
		t.Fatal("classe 2 não foi semeada")
	}
	ch := &Character{Name: "Sasuke", Sex: SEX_MALE}
	g.applyClass(ch, def, SEX_MALE, 99) // sprite 99 não está na lista -> cai no 1º

	if ch.Stats != def.Stats {
		t.Fatalf("stats da classe não aplicados: %v vs %v", ch.Stats, def.Stats)
	}
	if ch.Sprite != def.MaleSprites[0] {
		t.Fatalf("sprite inválido não caiu p/ o 1º da lista: %d", ch.Sprite)
	}
	if len(ch.Inventory) != 1 || ch.Inventory[0].Num != 7 || ch.Inventory[0].Value != 3 {
		t.Fatalf("itens iniciais errados: %+v", ch.Inventory)
	}
	if len(ch.Spells) != 1 || ch.Spells[0] != 1 {
		t.Fatalf("jutsus iniciais errados: %+v", ch.Spells)
	}

	// sprite válido é respeitado
	g.applyClass(ch, def, SEX_MALE, def.MaleSprites[1])
	if ch.Sprite != def.MaleSprites[1] {
		t.Fatalf("sprite válido não respeitado: %d", ch.Sprite)
	}
}

func TestSaveClassPersists(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.saveClass(&ClassDef{Num: 10, Name: "Inventada", Stats: [5]int32{5, 5, 5, 5, 5}})
	if g.classDefs[10] == nil || g.classDefs[10].Name != "Inventada" {
		t.Fatal("classe não ficou no catálogo")
	}
	loaded, _ := store.LoadAllClasses()
	if loaded[10] == nil || loaded[10].Name != "Inventada" {
		t.Fatal("classe não persistiu no store")
	}
}
