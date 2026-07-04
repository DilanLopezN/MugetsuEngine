package main

// Modelo do mundo — porta de modTypes.bas (MapRec / TileRec / TileDataRec).
// Os mapas ficam em memória (carregados do Store no boot); o save vai para o
// Store de forma assíncrona. A serialização p/ a rede é binária e idêntica ao
// MapCache_Create do servidor VB6 original.

import (
	"fmt"
)

const (
	MaxMaps           = 300
	MaxMapNpcs        = 30
	LayerCount        = 6 // Ground, Autotile, Mask, Mask2, Fringe, Fringe2
	MaxTileAnimFrames = 64
	MinTileScale      = 10
	MaxTileScale      = 500
	DefaultMaxX       = 39 // mapa novo já preenche a tela (40x22 tiles)
	DefaultMaxY       = 21
	// Moral do mapa: zona segura (sem PvP, sem técnicas) x zona perigosa (libera).
	MoralDanger = 0 // PvP e técnicas liberados
	MoralSafe   = 1 // zona segura: sem PvP e sem uso de técnicas (padrão)
)

type TileData struct {
	X          int32           `json:"x"`
	Y          int32           `json:"y"`
	Tileset    int32           `json:"tileset"` // 0 = vazio
	FrameW     int32           `json:"frameW,omitempty"`
	FrameH     int32           `json:"frameH,omitempty"`
	AnimMs     int32           `json:"animMs,omitempty"`
	AnimFrames []TileAnimFrame `json:"animFrames,omitempty"`
	Scale      int32           `json:"scale,omitempty"`
}

type TileAnimFrame struct {
	Tileset int32 `json:"tileset"`
	X       int32 `json:"x"`
	Y       int32 `json:"y"`
	FrameW  int32 `json:"frameW,omitempty"`
	FrameH  int32 `json:"frameH,omitempty"`
}

type Tile struct {
	Layer     [LayerCount]TileData `json:"layer"`
	Type      byte                 `json:"type"`
	Data1     int32                `json:"data1"`
	Data2     int32                `json:"data2"`
	Data3     int32                `json:"data3"`
	DirBlock  byte                 `json:"dirBlock"`
	Animation int32                `json:"animation"`
}

type Map struct {
	Name     string `json:"name"`
	Music    string `json:"music"`
	// Background: PNG de alta qualidade desenhado ATRÁS dos tiles, esticado
	// para cobrir o mapa inteiro. Nome do arquivo em client/assets/backgrounds
	// (com ou sem .png). Vazio = sem fundo.
	Background string `json:"background,omitempty"`
	Weather    int32  `json:"weather"`
	Revision int32  `json:"revision"`
	Moral    byte   `json:"moral"`
	Up       int32  `json:"up"`
	Down     int32  `json:"down"`
	Left     int32  `json:"left"`
	Right    int32  `json:"right"`
	BootMap  int32  `json:"bootMap"`
	BootX    byte   `json:"bootX"`
	BootY    byte   `json:"bootY"`
	MaxX     byte   `json:"maxX"`
	MaxY     byte   `json:"maxY"`
	// Tiles[x][y]
	Tiles [][]Tile          `json:"tiles"`
	Npc   [MaxMapNpcs]int32 `json:"npc"`
}

// World guarda os mapas em memória. Acessado SÓ pela goroutine do jogo
// (modelo ator) — por isso não precisa de mutex. O save vai pro Store assíncrono.
type World struct {
	maps  map[int32]*Map
	store Store
}

// NewWorld pré-carrega todos os mapas persistidos do Store (boot).
func NewWorld(store Store) *World {
	maps, err := store.LoadAllMaps()
	if err != nil {
		logf("erro carregando mapas: %v", err)
		maps = make(map[int32]*Map)
	}
	if maps == nil {
		maps = make(map[int32]*Map)
	}
	logf("%d mapas carregados", len(maps))
	return &World{maps: maps, store: store}
}

func BlankMap() *Map {
	m := &Map{
		Name:  "Untitled",
		MaxX:  DefaultMaxX,
		MaxY:  DefaultMaxY,
		Moral: MoralSafe, // por padrão todo mapa novo é zona segura (sem PvP/técnicas)
	}
	m.allocTiles()
	return m
}

func (m *Map) allocTiles() {
	w := int(m.MaxX) + 1
	h := int(m.MaxY) + 1
	m.Tiles = make([][]Tile, w)
	for x := 0; x < w; x++ {
		m.Tiles[x] = make([]Tile, h)
	}
}

// Garante que o array de tiles corresponde a MaxX/MaxY (após edição/resize).
func (m *Map) normalize() {
	w := int(m.MaxX) + 1
	h := int(m.MaxY) + 1
	if len(m.Tiles) != w {
		old := m.Tiles
		m.Tiles = make([][]Tile, w)
		for x := 0; x < w; x++ {
			m.Tiles[x] = make([]Tile, h)
			if x < len(old) {
				copy(m.Tiles[x], old[x])
			}
		}
		return
	}
	for x := 0; x < w; x++ {
		if len(m.Tiles[x]) != h {
			row := make([]Tile, h)
			copy(row, m.Tiles[x])
			m.Tiles[x] = row
		}
	}
}

func clampTileScale(scale int32) int32 {
	if scale <= 0 {
		return 100
	}
	if scale < MinTileScale {
		return MinTileScale
	}
	if scale > MaxTileScale {
		return MaxTileScale
	}
	return scale
}

func (m *Map) normalizeTileScales() {
	for x := 0; x <= int(m.MaxX); x++ {
		for y := 0; y <= int(m.MaxY); y++ {
			for l := 0; l < LayerCount; l++ {
				m.Tiles[x][y].Layer[l].Scale = clampTileScale(m.Tiles[x][y].Layer[l].Scale)
			}
		}
	}
}

// ---- colisão / movimento (espelha CheckDirection / isDirBlocked) ----

func (m *Map) InBounds(x, y int) bool {
	return x >= 0 && y >= 0 && x <= int(m.MaxX) && y <= int(m.MaxY)
}

// tile alvo ao andar em dir a partir de (x,y)
func TargetTile(x, y int, dir byte) (int, int) {
	switch dir {
	case DirUp:
		return x, y - 1
	case DirDown:
		return x, y + 1
	case DirLeft:
		return x - 1, y
	case DirRight:
		return x + 1, y
	}
	return x, y
}

// bit (dir+1) setado no DirBlock = bloqueado naquela direção
func dirBlocked(db byte, dir byte) bool {
	return db&(1<<(dir+1)) != 0
}

// pode sair de (fromX,fromY) em dir e entrar em (tx,ty)?
func (m *Map) Blocked(fromX, fromY int, dir byte, tx, ty int) bool {
	if !m.InBounds(tx, ty) {
		return true
	}
	if dirBlocked(m.Tiles[fromX][fromY].DirBlock, dir) {
		return true
	}
	// AttrResource NÃO bloqueia sozinho: a colisão do recurso vem do overlay do
	// stamp (células BLOCK), tratado fora via Game.resourceBlocked.
	return m.Tiles[tx][ty].Type == AttrBlocked
}

// mapa vizinho ligado naquela direção (0 = nenhum)
func (m *Map) LinkFor(dir byte) int32 {
	switch dir {
	case DirUp:
		return m.Up
	case DirDown:
		return m.Down
	case DirLeft:
		return m.Left
	case DirRight:
		return m.Right
	}
	return 0
}

// GetMap retorna o mapa da memória (todos pré-carregados no boot); se nunca
// existiu, cria em branco já em memória.
func (w *World) GetMap(num int32) *Map {
	if m, ok := w.maps[num]; ok {
		return m
	}
	m := BlankMap()
	m.Name = fmt.Sprintf("Map %d", num)
	w.maps[num] = m
	return m
}

// seedWorld popula um mapa inicial com NPCs quando o banco está vazio (1ª vez),
// pra engine já vir jogável. Some assim que o mapa for editado/salvo.
func (w *World) seedWorld() {
	if len(w.maps) > 0 {
		return
	}
	m := BlankMap()
	m.Name = "Vila Inicial"
	place := func(x, y int, npc int32) {
		m.Tiles[x][y].Type = AttrNpcSpawn
		m.Tiles[x][y].Data1 = npc
	}
	place(8, 5, 1)  // Bandido
	place(11, 7, 2) // Lobo
	place(6, 9, 2)  // Lobo
	place(14, 10, 1)
	place(9, 12, 3) // Aldeao
	w.maps[1] = m
	_ = w.store.SaveMap(1, m)
	logf("mundo semeado: mapa 1 (Vila Inicial) com NPCs")
}

// SaveMap atualiza o mapa em memória (na goroutine do jogo) e persiste no Store
// de forma ASSÍNCRONA — o loop do jogo não bloqueia em I/O.
func (w *World) SaveMap(num int32, m *Map) error {
	m.normalize()
	m.normalizeTileScales()
	m.Revision++
	w.maps[num] = m
	store := w.store
	go func() {
		if err := store.SaveMap(num, m); err != nil {
			logf("erro persistindo mapa %d: %v", num, err)
		}
	}()
	return nil
}

// ---- Serialização binária para a rede (idêntica ao MapCache_Create) ----

func WriteMap(b *Buffer, num int32, m *Map) {
	b.WriteInt32(num)
	b.WriteString(m.Name)
	b.WriteString(m.Music)
	b.WriteInt32(m.Weather)
	b.WriteInt32(m.Revision)
	b.WriteByte(m.Moral)
	b.WriteInt32(m.Up)
	b.WriteInt32(m.Down)
	b.WriteInt32(m.Left)
	b.WriteInt32(m.Right)
	b.WriteInt32(m.BootMap)
	b.WriteByte(m.BootX)
	b.WriteByte(m.BootY)
	b.WriteByte(m.MaxX)
	b.WriteByte(m.MaxY)

	for x := 0; x <= int(m.MaxX); x++ {
		for y := 0; y <= int(m.MaxY); y++ {
			t := &m.Tiles[x][y]
			for l := 0; l < LayerCount; l++ {
				b.WriteInt32(t.Layer[l].X)
				b.WriteInt32(t.Layer[l].Y)
				b.WriteInt32(t.Layer[l].Tileset)
				b.WriteInt32(t.Layer[l].FrameW)
				b.WriteInt32(t.Layer[l].FrameH)
				b.WriteInt32(t.Layer[l].AnimMs)
				n := len(t.Layer[l].AnimFrames)
				if n > MaxTileAnimFrames {
					n = MaxTileAnimFrames
				}
				b.WriteInt32(int32(n))
				for i := 0; i < n; i++ {
					fr := t.Layer[l].AnimFrames[i]
					b.WriteInt32(fr.Tileset)
					b.WriteInt32(fr.X)
					b.WriteInt32(fr.Y)
					b.WriteInt32(fr.FrameW)
					b.WriteInt32(fr.FrameH)
				}
				b.WriteInt32(clampTileScale(t.Layer[l].Scale))
			}
			b.WriteByte(t.Type)
			b.WriteInt32(t.Data1)
			b.WriteInt32(t.Data2)
			b.WriteInt32(t.Data3)
			b.WriteByte(t.DirBlock)
			b.WriteInt32(t.Animation)
		}
	}
	for i := 0; i < MaxMapNpcs; i++ {
		b.WriteInt32(m.Npc[i])
	}
	b.WriteString(m.Background)
}

func ReadMap(b *Buffer) (int32, *Map) {
	num := b.ReadInt32()
	m := &Map{}
	m.Name = b.ReadString()
	m.Music = b.ReadString()
	m.Weather = b.ReadInt32()
	m.Revision = b.ReadInt32()
	m.Moral = b.ReadByte()
	m.Up = b.ReadInt32()
	m.Down = b.ReadInt32()
	m.Left = b.ReadInt32()
	m.Right = b.ReadInt32()
	m.BootMap = b.ReadInt32()
	m.BootX = b.ReadByte()
	m.BootY = b.ReadByte()
	m.MaxX = b.ReadByte()
	m.MaxY = b.ReadByte()
	m.allocTiles()

	for x := 0; x <= int(m.MaxX); x++ {
		for y := 0; y <= int(m.MaxY); y++ {
			t := &m.Tiles[x][y]
			for l := 0; l < LayerCount; l++ {
				t.Layer[l].X = b.ReadInt32()
				t.Layer[l].Y = b.ReadInt32()
				t.Layer[l].Tileset = b.ReadInt32()
				t.Layer[l].FrameW = b.ReadInt32()
				t.Layer[l].FrameH = b.ReadInt32()
				t.Layer[l].AnimMs = b.ReadInt32()
				n := b.ReadInt32()
				if n > 0 {
					remaining := b.Remaining() - 4 // reserva o Scale da camada
					if remaining < 0 {
						remaining = 0
					}
					available := int32(remaining / 20)
					if n > available {
						n = available
					}
					keep := n
					if keep > MaxTileAnimFrames {
						keep = MaxTileAnimFrames
					}
					t.Layer[l].AnimFrames = make([]TileAnimFrame, 0, keep)
					for i := int32(0); i < n; i++ {
						fr := TileAnimFrame{
							Tileset: b.ReadInt32(),
							X:       b.ReadInt32(),
							Y:       b.ReadInt32(),
							FrameW:  b.ReadInt32(),
							FrameH:  b.ReadInt32(),
						}
						if i < keep {
							t.Layer[l].AnimFrames = append(t.Layer[l].AnimFrames, fr)
						}
					}
				}
				t.Layer[l].Scale = clampTileScale(b.ReadInt32())
			}
			t.Type = b.ReadByte()
			t.Data1 = b.ReadInt32()
			t.Data2 = b.ReadInt32()
			t.Data3 = b.ReadInt32()
			t.DirBlock = b.ReadByte()
			t.Animation = b.ReadInt32()
		}
	}
	for i := 0; i < MaxMapNpcs; i++ {
		m.Npc[i] = b.ReadInt32()
	}
	m.Background = b.ReadString()
	return num, m
}
