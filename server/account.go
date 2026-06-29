package main

// Modelo de conta/personagem + hashing de senha. A persistência fica na camada
// Store (store.go / db.go). Melhoria sobre o VB6 (texto puro): SHA-256 + salt.

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
)

const (
	StartMap   = 1
	StartX     = 5
	StartY     = 5
	minNameLen = 3
)

type Character struct {
	Name      string    `json:"name"`
	Sex       byte      `json:"sex"`
	Class     int32     `json:"class"`
	Sprite    int32     `json:"sprite"`
	Vila      byte      `json:"vila"`
	Elemento  byte      `json:"elemento"`
	Level     int32     `json:"level"`
	Exp       int32     `json:"exp"`
	HP        int32     `json:"hp"`
	MP        int32     `json:"mp"`
	Map       int32     `json:"map"`
	X         int32     `json:"x"`
	Y         int32     `json:"y"`
	Dir       byte      `json:"dir"`
	Inventory []InvSlot `json:"inventory,omitempty"`
	// Stats: 0=Str 1=End 2=Int 3=Agi 4=Will (ordem Stats do modEnumerations)
	Stats     [5]int32 `json:"stats"`
	Points    int32    `json:"points"`
	Equipment [4]int32 `json:"equipment"`        // 0=Weapon 1=Armor 2=Helmet 3=Shield
	Spells    []int32  `json:"spells,omitempty"` // spells aprendidas (nums)
	// --- identidade NIP (Naruto) ---
	Access     byte                  `json:"access"`               // 0=jogador, 2=monitor..5=creator
	Org        byte                  `json:"org,omitempty"`        // organização/guilda (0=nenhuma)
	OrgAccess  byte                  `json:"orgAccess,omitempty"`  // 0=membro, 1=líder
	Rank       byte                  `json:"rank"`                 // rank ninja (1=Estudante..8=Desertor)
	Elements   [5]byte               `json:"elements"`             // até 5 elementos (1=Katon..5=Raiton)
	PKMode     bool                  `json:"pkMode,omitempty"`     // modo PK ligado (ataca jogadores)
	PvPWins    int32                 `json:"pvpWins,omitempty"`    // vitórias em PvP
	PvPLosses  int32                 `json:"pvpLosses,omitempty"`  // derrotas em PvP
	PKPoints   int32                 `json:"pkPoints,omitempty"`   // pontos de PK (matar inocentes)
	HeroPoints int32                 `json:"heroPoints,omitempty"` // pontos de herói (matar PKers)
	VIPUntil   int64                 `json:"vipUntil,omitempty"`   // unix ms até quando é VIP (0=não)
	Quests     []QuestProgress       `json:"quests,omitempty"`     // progresso de missões
	Friends    []string              `json:"friends,omitempty"`    // lista de amigos (até MaxFriends nomes)
	Ignored    []string              `json:"ignored,omitempty"`    // lista de ignorados (não recebo chat deles)
	Hotbar     [MaxHotbar]HotbarSlot `json:"hotbar,omitempty"`     // 12 slots de itens/jutsus
}

type Account struct {
	Login    string     `json:"login"`
	PassHash string     `json:"passHash"`
	Salt     string     `json:"salt"`
	Secret   string     `json:"secret"`
	Char     *Character `json:"char,omitempty"`
	Bank     []InvSlot  `json:"bank,omitempty"` // 99 slots do banco (MaxBank)
}

func (a *Account) checkPassword(pass string) bool {
	return hashPassword(pass, a.Salt) == a.PassHash
}

// snapshot devolve uma cópia PROFUNDA (campos mutáveis: Char + slices + Bank),
// segura para um save assíncrono marshalar enquanto o ator continua mutando o
// Account original. Evita data race nos saves em goroutine.
func (a *Account) snapshot() *Account {
	cp := *a
	if a.Bank != nil {
		cp.Bank = append([]InvSlot(nil), a.Bank...)
	}
	if a.Char != nil {
		ch := *a.Char // copia campos de valor + arrays (Stats/Equipment/Elements)
		ch.Inventory = append([]InvSlot(nil), a.Char.Inventory...)
		ch.Spells = append([]int32(nil), a.Char.Spells...)
		ch.Quests = append([]QuestProgress(nil), a.Char.Quests...) // QuestProgress = tudo valor
		ch.Friends = append([]string(nil), a.Char.Friends...)
		ch.Ignored = append([]string(nil), a.Char.Ignored...)
		cp.Char = &ch
	}
	return &cp
}

func hashPassword(pass, salt string) string {
	h := sha256.Sum256([]byte(salt + ":" + pass))
	return hex.EncodeToString(h[:])
}

func newSalt() string {
	b := make([]byte, 16)
	_, _ = rand.Read(b)
	return hex.EncodeToString(b)
}

// nome de conta/char legal: letras, números e _
func nameLegal(s string) bool {
	if len(s) < minNameLen || len(s) > 20 {
		return false
	}
	for _, r := range s {
		ok := (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z') ||
			(r >= '0' && r <= '9') || r == '_'
		if !ok {
			return false
		}
	}
	return true
}

// cria um Account novo (com salt+hash); a persistência é responsabilidade do Store.
func newAccountRecord(login, pass, secret string) *Account {
	salt := newSalt()
	return &Account{Login: login, Salt: salt, PassHash: hashPassword(pass, salt), Secret: secret}
}
