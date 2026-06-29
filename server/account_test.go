package main

import "testing"

// garante que snapshot() é cópia PROFUNDA: mutar o original não afeta o snapshot
// (é isso que torna o save assíncrono livre de race).
func TestAccountSnapshotIsDeep(t *testing.T) {
	acc := &Account{Login: "x", Bank: []InvSlot{{Num: 1, Value: 1}}, Char: &Character{
		Name: "X", Inventory: []InvSlot{{Num: 5, Value: 5}}, Spells: []int32{7},
		Quests: []QuestProgress{{Num: 2}}, Stats: [5]int32{1, 2, 3, 4, 5}}}
	snap := acc.snapshot()

	// muta tudo no original
	acc.Char.Name = "Y"
	acc.Char.Inventory[0] = InvSlot{Num: 99, Value: 99}
	acc.Char.Spells[0] = 99
	acc.Char.Quests[0].Num = 99
	acc.Char.Stats[0] = 99
	acc.Bank[0] = InvSlot{Num: 99, Value: 99}

	if snap.Char.Name != "X" || snap.Char.Inventory[0].Num != 5 || snap.Char.Spells[0] != 7 ||
		snap.Char.Quests[0].Num != 2 || snap.Char.Stats[0] != 1 || snap.Bank[0].Num != 1 {
		t.Fatalf("snapshot não isolou o original: %+v / bank %+v", snap.Char, snap.Bank)
	}
}
