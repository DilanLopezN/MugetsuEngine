package main

// PgStore: persistência em PostgreSQL (pgx/pgxpool). Concorrência-segura
// (pode ser chamado de goroutines worker). Conecta com retry (espera o Docker)
// e migra o schema no boot.

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

const schema = `
CREATE TABLE IF NOT EXISTS accounts (
    login     TEXT PRIMARY KEY,
    pass_hash TEXT NOT NULL,
    salt      TEXT NOT NULL,
    secret    TEXT NOT NULL DEFAULT '',
    char_name TEXT,
    char_data JSONB,
    bank      JSONB
);
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS bank JSONB;
CREATE UNIQUE INDEX IF NOT EXISTS accounts_login_lower ON accounts (lower(login));
CREATE UNIQUE INDEX IF NOT EXISTS accounts_charname_lower ON accounts (lower(char_name)) WHERE char_name IS NOT NULL;
CREATE TABLE IF NOT EXISTS maps (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS npcs (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS items (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS spells (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS animations (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS shops (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS sprites (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS quests (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS classes (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS dojutsus (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS weathers (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS clans (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS passives (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS transforms (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS summons (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS resources (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
CREATE TABLE IF NOT EXISTS crafts (
    num  INT PRIMARY KEY,
    data JSONB NOT NULL
);
`

type PgStore struct {
	pool *pgxpool.Pool
}

func NewPgStore(dsn string) (*PgStore, error) {
	ctx := context.Background()
	var pool *pgxpool.Pool
	var err error
	for i := 0; i < 30; i++ {
		pool, err = pgxpool.New(ctx, dsn)
		if err == nil {
			if err = pool.Ping(ctx); err == nil {
				break
			}
			pool.Close()
		}
		logf("aguardando Postgres... (tentativa %d)", i+1)
		time.Sleep(time.Second)
	}
	if err != nil {
		return nil, err
	}
	s := &PgStore{pool: pool}
	if _, err := pool.Exec(ctx, schema); err != nil {
		return nil, err
	}
	logf("Postgres conectado e schema pronto")
	return s, nil
}

func (s *PgStore) Close() { s.pool.Close() }

func charFields(a *Account) (any, []byte) {
	if a.Char == nil {
		return nil, nil
	}
	data, _ := json.Marshal(a.Char)
	return a.Char.Name, data
}

func bankField(a *Account) []byte {
	if len(a.Bank) == 0 {
		return nil
	}
	data, _ := json.Marshal(a.Bank)
	return data
}

func (s *PgStore) LoadAccount(login string) (*Account, error) {
	ctx := context.Background()
	var a Account
	var charData, bankData []byte
	err := s.pool.QueryRow(ctx,
		`SELECT login, pass_hash, salt, secret, char_data, bank FROM accounts WHERE lower(login)=lower($1)`,
		login).Scan(&a.Login, &a.PassHash, &a.Salt, &a.Secret, &charData, &bankData)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, ErrAccountNotFound
	}
	if err != nil {
		return nil, err
	}
	if len(charData) > 0 {
		var ch Character
		if json.Unmarshal(charData, &ch) == nil {
			a.Char = &ch
		}
	}
	if len(bankData) > 0 {
		var bank []InvSlot
		if json.Unmarshal(bankData, &bank) == nil {
			a.Bank = bank
		}
	}
	return &a, nil
}

func (s *PgStore) CreateAccount(a *Account) error {
	ctx := context.Background()
	charName, charData := charFields(a)
	_, err := s.pool.Exec(ctx,
		`INSERT INTO accounts(login, pass_hash, salt, secret, char_name, char_data, bank)
		 VALUES($1,$2,$3,$4,$5,$6,$7)`,
		a.Login, a.PassHash, a.Salt, a.Secret, charName, charData, bankField(a))
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "23505" {
		return ErrAccountExists
	}
	return err
}

func (s *PgStore) SaveAccount(a *Account) error {
	ctx := context.Background()
	charName, charData := charFields(a)
	_, err := s.pool.Exec(ctx,
		`INSERT INTO accounts(login, pass_hash, salt, secret, char_name, char_data, bank)
		 VALUES($1,$2,$3,$4,$5,$6,$7)
		 ON CONFLICT (login) DO UPDATE SET
		   pass_hash=EXCLUDED.pass_hash, salt=EXCLUDED.salt, secret=EXCLUDED.secret,
		   char_name=EXCLUDED.char_name, char_data=EXCLUDED.char_data, bank=EXCLUDED.bank`,
		a.Login, a.PassHash, a.Salt, a.Secret, charName, charData, bankField(a))
	return err
}

func (s *PgStore) AllCharNames() ([]string, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT char_name FROM accounts WHERE char_name IS NOT NULL`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []string
	for rows.Next() {
		var n string
		if err := rows.Scan(&n); err == nil {
			out = append(out, n)
		}
	}
	return out, rows.Err()
}

func (s *PgStore) TopPlayers(kind byte, limit int) ([]TopEntry, error) {
	field := "level" // whitelist (sem injeção): só chaves conhecidas
	switch kind {
	case TopPvP:
		field = "pvpWins"
	case TopPK:
		field = "pkPoints"
	case TopHero:
		field = "heroPoints"
	}
	ctx := context.Background()
	q := fmt.Sprintf(`
		SELECT char_name,
		       COALESCE((char_data->>'level')::int, 1),
		       COALESCE((char_data->>'vila')::int, 0),
		       COALESCE((char_data->>'rank')::int, 0),
		       COALESCE((char_data->>'%s')::int, 0)
		FROM accounts WHERE char_name IS NOT NULL
		ORDER BY 5 DESC NULLS LAST LIMIT $1`, field)
	rows, err := s.pool.Query(ctx, q, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []TopEntry
	for rows.Next() {
		var e TopEntry
		var vila, rank int32
		if err := rows.Scan(&e.Name, &e.Level, &vila, &rank, &e.Score); err == nil {
			e.Vila, e.Rank = byte(vila), byte(rank)
			out = append(out, e)
		}
	}
	return out, rows.Err()
}

func (s *PgStore) LoadAllMaps() (map[int32]*Map, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM maps`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*Map)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var m Map
		if json.Unmarshal(data, &m) == nil {
			m.normalize()
			out[num] = &m
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveMap(num int32, m *Map) error {
	ctx := context.Background()
	data, err := json.Marshal(m)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO maps(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllNpcs() (map[int32]*NpcDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM npcs`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*NpcDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d NpcDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveNpc(num int32, d *NpcDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO npcs(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllItems() (map[int32]*ItemDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM items`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*ItemDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d ItemDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveItem(num int32, d *ItemDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO items(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllSpells() (map[int32]*SpellDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM spells`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*SpellDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d SpellDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveSpell(num int32, d *SpellDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO spells(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllAnims() (map[int32]*AnimationDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM animations`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*AnimationDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d AnimationDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveAnim(num int32, d *AnimationDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO animations(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllShops() (map[int32]*ShopDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM shops`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*ShopDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d ShopDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveShop(num int32, d *ShopDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO shops(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllQuests() (map[int32]*QuestDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM quests`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*QuestDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d QuestDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveQuest(num int32, d *QuestDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO quests(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllClasses() (map[int32]*ClassDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM classes`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*ClassDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d ClassDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveClass(num int32, d *ClassDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO classes(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllDojutsus() (map[int32]*DojutsuDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM dojutsus`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*DojutsuDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d DojutsuDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveDojutsu(num int32, d *DojutsuDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO dojutsus(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllWeathers() (map[int32]*WeatherDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM weathers`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*WeatherDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d WeatherDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveWeather(num int32, d *WeatherDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO weathers(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllClans() (map[int32]*ClanDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM clans`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*ClanDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d ClanDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveClan(num int32, d *ClanDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO clans(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllPassives() (map[int32]*PassiveDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM passives`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*PassiveDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d PassiveDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SavePassive(num int32, d *PassiveDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO passives(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllTransforms() (map[int32]*TransformDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM transforms`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*TransformDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d TransformDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveTransform(num int32, d *TransformDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO transforms(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllSummons() (map[int32]*SummonDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM summons`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*SummonDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d SummonDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveSummon(num int32, d *SummonDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO summons(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllResources() (map[int32]*ResourceDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM resources`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*ResourceDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d ResourceDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveResource(num int32, d *ResourceDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO resources(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllCrafts() (map[int32]*CraftDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM crafts`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*CraftDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d CraftDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveCraft(num int32, d *CraftDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO crafts(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) LoadAllSprites() (map[int32]*SpriteDef, error) {
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT num, data FROM sprites`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int32]*SpriteDef)
	for rows.Next() {
		var num int32
		var data []byte
		if err := rows.Scan(&num, &data); err != nil {
			continue
		}
		var d SpriteDef
		if json.Unmarshal(data, &d) == nil {
			out[num] = &d
		}
	}
	return out, rows.Err()
}

func (s *PgStore) SaveSprite(num int32, d *SpriteDef) error {
	ctx := context.Background()
	data, err := json.Marshal(d)
	if err != nil {
		return err
	}
	_, err = s.pool.Exec(ctx,
		`INSERT INTO sprites(num, data) VALUES($1,$2)
		 ON CONFLICT (num) DO UPDATE SET data=EXCLUDED.data`, num, data)
	return err
}

func (s *PgStore) DeleteSprite(num int32) error {
	ctx := context.Background()
	_, err := s.pool.Exec(ctx, `DELETE FROM sprites WHERE num=$1`, num)
	return err
}
