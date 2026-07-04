package main

// Camada de persistência. A engine usa a interface Store; em produção é Postgres
// (PgStore, db.go), nos testes é em memória (MemStore). Isso permite rodar os
// testes sem um banco rodando.

import (
	"errors"
	"sort"
	"strings"
	"sync"
)

var ErrAccountExists = errors.New("Essa conta já existe.")
var ErrAccountNotFound = errors.New("Conta não encontrada.")

type Store interface {
	LoadAccount(login string) (*Account, error)
	CreateAccount(a *Account) error
	SaveAccount(a *Account) error
	AllCharNames() ([]string, error)
	TopPlayers(kind byte, limit int) ([]TopEntry, error) // ranking (0=level,1=pvp,2=pk,3=hero)

	LoadAllMaps() (map[int32]*Map, error)
	SaveMap(num int32, m *Map) error

	LoadAllNpcs() (map[int32]*NpcDef, error)
	SaveNpc(num int32, d *NpcDef) error

	LoadAllItems() (map[int32]*ItemDef, error)
	SaveItem(num int32, d *ItemDef) error

	LoadAllSpells() (map[int32]*SpellDef, error)
	SaveSpell(num int32, d *SpellDef) error

	LoadAllAnims() (map[int32]*AnimationDef, error)
	SaveAnim(num int32, d *AnimationDef) error

	LoadAllShops() (map[int32]*ShopDef, error)
	SaveShop(num int32, d *ShopDef) error

	LoadAllQuests() (map[int32]*QuestDef, error)
	SaveQuest(num int32, d *QuestDef) error

	LoadAllClasses() (map[int32]*ClassDef, error)
	SaveClass(num int32, d *ClassDef) error
	LoadAllClans() (map[int32]*ClanDef, error)
	SaveClan(num int32, d *ClanDef) error

	LoadAllDojutsus() (map[int32]*DojutsuDef, error)
	SaveDojutsu(num int32, d *DojutsuDef) error

	LoadAllWeathers() (map[int32]*WeatherDef, error)
	SaveWeather(num int32, d *WeatherDef) error

	LoadAllPassives() (map[int32]*PassiveDef, error)
	SavePassive(num int32, d *PassiveDef) error

	LoadAllTransforms() (map[int32]*TransformDef, error)
	SaveTransform(num int32, d *TransformDef) error

	LoadAllSummons() (map[int32]*SummonDef, error)
	SaveSummon(num int32, d *SummonDef) error

	LoadAllResources() (map[int32]*ResourceDef, error)
	SaveResource(num int32, d *ResourceDef) error

	LoadAllCrafts() (map[int32]*CraftDef, error)
	SaveCraft(num int32, d *CraftDef) error

	LoadAllSprites() (map[int32]*SpriteDef, error)
	SaveSprite(num int32, d *SpriteDef) error
	DeleteSprite(num int32) error

	Close()
}

// ---- MemStore: implementação em memória (testes / fallback) ----
type MemStore struct {
	mu         sync.Mutex
	accounts   map[string]*Account
	maps       map[int32]*Map
	npcs       map[int32]*NpcDef
	items      map[int32]*ItemDef
	spells     map[int32]*SpellDef
	anims      map[int32]*AnimationDef
	shops      map[int32]*ShopDef
	quests     map[int32]*QuestDef
	transforms map[int32]*TransformDef
	summons    map[int32]*SummonDef
	resources  map[int32]*ResourceDef
	crafts     map[int32]*CraftDef
	sprites    map[int32]*SpriteDef
	classes    map[int32]*ClassDef
	clans      map[int32]*ClanDef
	dojutsus   map[int32]*DojutsuDef
	passives   map[int32]*PassiveDef
	weathers   map[int32]*WeatherDef
}

func NewMemStore() *MemStore {
	return &MemStore{accounts: make(map[string]*Account), maps: make(map[int32]*Map),
		npcs: make(map[int32]*NpcDef), items: make(map[int32]*ItemDef), spells: make(map[int32]*SpellDef),
		anims: make(map[int32]*AnimationDef), shops: make(map[int32]*ShopDef),
		quests: make(map[int32]*QuestDef), sprites: make(map[int32]*SpriteDef),
		transforms: make(map[int32]*TransformDef), summons: make(map[int32]*SummonDef),
		resources: make(map[int32]*ResourceDef), crafts: make(map[int32]*CraftDef),
		classes: make(map[int32]*ClassDef), dojutsus: make(map[int32]*DojutsuDef),
		clans:    make(map[int32]*ClanDef),
		passives: make(map[int32]*PassiveDef)}
}

func (s *MemStore) LoadAccount(login string) (*Account, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if a, ok := s.accounts[strings.ToLower(login)]; ok {
		return a, nil
	}
	return nil, ErrAccountNotFound
}

func (s *MemStore) CreateAccount(a *Account) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	key := strings.ToLower(a.Login)
	if _, ok := s.accounts[key]; ok {
		return ErrAccountExists
	}
	s.accounts[key] = a
	return nil
}

func (s *MemStore) SaveAccount(a *Account) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.accounts[strings.ToLower(a.Login)] = a
	return nil
}

func (s *MemStore) AllCharNames() ([]string, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	var out []string
	for _, a := range s.accounts {
		if a.Char != nil {
			out = append(out, a.Char.Name)
		}
	}
	return out, nil
}

func (s *MemStore) TopPlayers(kind byte, limit int) ([]TopEntry, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	var out []TopEntry
	for _, a := range s.accounts {
		if a.Char == nil {
			continue
		}
		ch := a.Char
		out = append(out, TopEntry{Name: ch.Name, Level: ch.Level, Vila: ch.Vila, Rank: ch.Rank,
			Score: topScore(ch, kind)})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Score > out[j].Score })
	if len(out) > limit {
		out = out[:limit]
	}
	return out, nil
}

// topScore = valor da métrica de ranking de um personagem.
func topScore(ch *Character, kind byte) int32 {
	switch kind {
	case TopPvP:
		return ch.PvPWins
	case TopPK:
		return ch.PKPoints
	case TopHero:
		return ch.HeroPoints
	default:
		return ch.Level
	}
}

func (s *MemStore) LoadAllMaps() (map[int32]*Map, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*Map, len(s.maps))
	for k, v := range s.maps {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveMap(num int32, m *Map) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.maps[num] = m
	return nil
}

func (s *MemStore) LoadAllNpcs() (map[int32]*NpcDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*NpcDef, len(s.npcs))
	for k, v := range s.npcs {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveNpc(num int32, d *NpcDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.npcs[num] = d
	return nil
}

func (s *MemStore) LoadAllItems() (map[int32]*ItemDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*ItemDef, len(s.items))
	for k, v := range s.items {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveItem(num int32, d *ItemDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.items[num] = d
	return nil
}

func (s *MemStore) LoadAllSpells() (map[int32]*SpellDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*SpellDef, len(s.spells))
	for k, v := range s.spells {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveSpell(num int32, d *SpellDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.spells[num] = d
	return nil
}

func (s *MemStore) LoadAllAnims() (map[int32]*AnimationDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*AnimationDef, len(s.anims))
	for k, v := range s.anims {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveAnim(num int32, d *AnimationDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.anims[num] = d
	return nil
}

func (s *MemStore) LoadAllShops() (map[int32]*ShopDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*ShopDef, len(s.shops))
	for k, v := range s.shops {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveShop(num int32, d *ShopDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.shops[num] = d
	return nil
}

func (s *MemStore) LoadAllQuests() (map[int32]*QuestDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*QuestDef, len(s.quests))
	for k, v := range s.quests {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveQuest(num int32, d *QuestDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.quests[num] = d
	return nil
}

func (s *MemStore) LoadAllClasses() (map[int32]*ClassDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*ClassDef, len(s.classes))
	for k, v := range s.classes {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveClass(num int32, d *ClassDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.classes[num] = d
	return nil
}

func (s *MemStore) LoadAllClans() (map[int32]*ClanDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*ClanDef, len(s.clans))
	for k, v := range s.clans {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveClan(num int32, d *ClanDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.clans == nil {
		s.clans = make(map[int32]*ClanDef)
	}
	s.clans[num] = d
	return nil
}

func (s *MemStore) LoadAllDojutsus() (map[int32]*DojutsuDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*DojutsuDef, len(s.dojutsus))
	for k, v := range s.dojutsus {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveDojutsu(num int32, d *DojutsuDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.dojutsus[num] = d
	return nil
}

func (s *MemStore) LoadAllWeathers() (map[int32]*WeatherDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*WeatherDef, len(s.weathers))
	for k, v := range s.weathers {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveWeather(num int32, d *WeatherDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.weathers == nil {
		s.weathers = make(map[int32]*WeatherDef)
	}
	s.weathers[num] = d
	return nil
}

func (s *MemStore) LoadAllPassives() (map[int32]*PassiveDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*PassiveDef, len(s.passives))
	for k, v := range s.passives {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SavePassive(num int32, d *PassiveDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.passives[num] = d
	return nil
}

func (s *MemStore) LoadAllTransforms() (map[int32]*TransformDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*TransformDef, len(s.transforms))
	for k, v := range s.transforms {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveTransform(num int32, d *TransformDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.transforms[num] = d
	return nil
}

func (s *MemStore) LoadAllSummons() (map[int32]*SummonDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*SummonDef, len(s.summons))
	for k, v := range s.summons {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveSummon(num int32, d *SummonDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.summons[num] = d
	return nil
}

func (s *MemStore) LoadAllResources() (map[int32]*ResourceDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*ResourceDef, len(s.resources))
	for k, v := range s.resources {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveResource(num int32, d *ResourceDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.resources[num] = d
	return nil
}

func (s *MemStore) LoadAllCrafts() (map[int32]*CraftDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*CraftDef, len(s.crafts))
	for k, v := range s.crafts {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveCraft(num int32, d *CraftDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.crafts[num] = d
	return nil
}

func (s *MemStore) LoadAllSprites() (map[int32]*SpriteDef, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make(map[int32]*SpriteDef, len(s.sprites))
	for k, v := range s.sprites {
		out[k] = v
	}
	return out, nil
}

func (s *MemStore) SaveSprite(num int32, d *SpriteDef) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.sprites[num] = d
	return nil
}

func (s *MemStore) DeleteSprite(num int32) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	delete(s.sprites, num)
	return nil
}

func (s *MemStore) Close() {}
