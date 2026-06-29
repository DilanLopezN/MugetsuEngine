package main

// Recursos coletáveis (árvore, pedra, etc.) como um STAMP multi-tile, desenhado
// igual a um pedaço de mapa: cada célula tem uma camada MASK (abaixo das
// entidades), uma camada FRINGE (acima — o jogador passa por trás) e BLOCK
// (colisão). Dois estados: VIVO e ESGOTADO (muda o stamp ao acabar a vida).
// O recurso é ancorado num tile com atributo RESOURCE (Data1 = num da def); a
// célula OriginX/OriginY do stamp casa com esse tile.

import "strconv"

const (
	MaxResources = 100
	ResGrid      = 8 // grade do stamp: ResGrid x ResGrid tiles (cabe uma árvore inteira)
)

// ResCell = uma célula do stamp: tile mask (baixo) + tile fringe (cima) + block.
type ResCell struct {
	MaskSet   int32 `json:"maskSet"`
	MaskX     int32 `json:"maskX"`
	MaskY     int32 `json:"maskY"`
	FringeSet int32 `json:"fringeSet"`
	FringeX   int32 `json:"fringeX"`
	FringeY   int32 `json:"fringeY"`
	Block     byte  `json:"block"`
}

type ResStamp struct {
	Cells [ResGrid * ResGrid]ResCell `json:"cells"` // índice = cy*ResGrid + cx
}

// ResourceDef = definição editável de um recurso coletável.
type ResourceDef struct {
	Num         int32    `json:"num"`
	Name        string   `json:"name"`
	OriginX     int32    `json:"originX"` // célula do stamp que casa com o tile RESOURCE
	OriginY     int32    `json:"originY"`
	HP          int32    `json:"hp"`         // golpes p/ derrubar
	ToolItem    int32    `json:"toolItem"`   // item necessário p/ coletar (0 = mãos)
	DropItem    int32    `json:"dropItem"`   // item ganho por golpe
	DropAmount  int32    `json:"dropAmount"` // qtd por golpe
	RespawnSecs int32    `json:"respawnSecs"`
	Alive       ResStamp `json:"alive"`
	Dead        ResStamp `json:"dead"`
}

// MapResource = instância de um recurso vivo num mapa (anchor = x,y).
type MapResource struct {
	slot        int32
	defNum      int32
	mapNum      int32
	x, y        int32
	hp          int32
	exhausted   bool
	respawnAtMs int64
}

func defaultResourceDefs() map[int32]*ResourceDef {
	d := &ResourceDef{Num: 1, Name: "Árvore", OriginX: 0, OriginY: 1,
		HP: 5, ToolItem: 10, DropItem: 9, DropAmount: 1, RespawnSecs: 30}
	// stamp padrão de exemplo (tileset 2): copa em cima (fringe), tronco embaixo
	// (mask + block). Ajuste tudo visualmente no editor de recurso.
	d.Alive.Cells[0*ResGrid+0] = ResCell{FringeSet: 2, FringeX: 1, FringeY: 1}     // copa (cima)
	d.Alive.Cells[1*ResGrid+0] = ResCell{MaskSet: 2, MaskX: 1, MaskY: 2, Block: 1} // tronco (baixo, bloqueia)
	d.Dead.Cells[1*ResGrid+0] = ResCell{MaskSet: 2, MaskX: 2, MaskY: 2}            // toco
	return map[int32]*ResourceDef{1: d}
}

func (g *Game) resourceMaxHP(defNum int32) int32 {
	if d := g.resourceDefs[defNum]; d != nil && d.HP > 0 {
		return d.HP
	}
	return 1
}

// ---- (de)serialização (MESMA ordem no Lua) ----
func writeResStamp(b *Buffer, s *ResStamp) {
	for i := 0; i < ResGrid*ResGrid; i++ {
		c := &s.Cells[i]
		b.WriteInt32(c.MaskSet)
		b.WriteInt32(c.MaskX)
		b.WriteInt32(c.MaskY)
		b.WriteInt32(c.FringeSet)
		b.WriteInt32(c.FringeX)
		b.WriteInt32(c.FringeY)
		b.WriteByte(c.Block)
	}
}

func readResStamp(b *Buffer) ResStamp {
	var s ResStamp
	for i := 0; i < ResGrid*ResGrid; i++ {
		c := &s.Cells[i]
		c.MaskSet = b.ReadInt32()
		c.MaskX = b.ReadInt32()
		c.MaskY = b.ReadInt32()
		c.FringeSet = b.ReadInt32()
		c.FringeX = b.ReadInt32()
		c.FringeY = b.ReadInt32()
		c.Block = b.ReadByte()
	}
	return s
}

func writeResourceDef(b *Buffer, d *ResourceDef) {
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteInt32(d.OriginX)
	b.WriteInt32(d.OriginY)
	b.WriteInt32(d.HP)
	b.WriteInt32(d.ToolItem)
	b.WriteInt32(d.DropItem)
	b.WriteInt32(d.DropAmount)
	b.WriteInt32(d.RespawnSecs)
	writeResStamp(b, &d.Alive)
	writeResStamp(b, &d.Dead)
}

func readResourceDef(b *Buffer) *ResourceDef {
	d := &ResourceDef{}
	d.Num = b.ReadInt32()
	d.Name = b.ReadString()
	d.OriginX = b.ReadInt32()
	d.OriginY = b.ReadInt32()
	d.HP = b.ReadInt32()
	d.ToolItem = b.ReadInt32()
	d.DropItem = b.ReadInt32()
	d.DropAmount = b.ReadInt32()
	d.RespawnSecs = b.ReadInt32()
	d.Alive = readResStamp(b)
	d.Dead = readResStamp(b)
	return d
}

func (g *Game) resourceDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_RESOURCE_DEFS)
	// só os definidos (a grade 8×8 × 100 slots vazios seria enorme); o cliente
	// trata slots ausentes como vazios no editor.
	var n int32
	for i := int32(1); i <= MaxResources; i++ {
		if g.resourceDefs[i] != nil {
			n++
		}
	}
	b.WriteInt32(n)
	for i := int32(1); i <= MaxResources; i++ {
		if d := g.resourceDefs[i]; d != nil {
			writeResourceDef(b, d)
		}
	}
	return frame(b)
}

func (g *Game) mapResourcesPacket(mapNum int32) []byte {
	b := NewBuffer()
	b.WriteInt32(S_MAP_RESOURCES)
	list := g.mapResources[mapNum]
	b.WriteInt32(int32(len(list)))
	for _, r := range list {
		b.WriteInt32(r.slot)
		b.WriteInt32(r.defNum)
		b.WriteInt32(r.x)
		b.WriteInt32(r.y)
		if r.exhausted {
			b.WriteByte(1)
		} else {
			b.WriteByte(0)
		}
	}
	return frame(b)
}

func resourceStatePacket(slot int32, exhausted bool) []byte {
	b := NewBuffer()
	b.WriteInt32(S_RESOURCE_STATE)
	b.WriteInt32(slot)
	if exhausted {
		b.WriteByte(1)
	} else {
		b.WriteByte(0)
	}
	return frame(b)
}

func (g *Game) saveResource(d *ResourceDef) {
	if d == nil || d.Num < 1 || d.Num > MaxResources {
		return
	}
	g.resourceDefs[d.Num] = d
	_ = g.store.SaveResource(d.Num, d)
}

// ---- spawn / colisão ----
func packXY(x, y int32) int64 { return int64(x)<<32 | int64(uint32(y)) }

func (g *Game) spawnMapResources(mapNum int32) {
	if g.resourceSpawnedMaps[mapNum] {
		return
	}
	g.resourceSpawnedMaps[mapNum] = true
	m := g.world.GetMap(mapNum)
	if m == nil {
		return
	}
	var list []*MapResource
	var slot int32
	for x := 0; x <= int(m.MaxX); x++ {
		for y := 0; y <= int(m.MaxY); y++ {
			t := m.Tiles[x][y]
			if t.Type == AttrResource && t.Data1 > 0 && g.resourceDefs[t.Data1] != nil {
				slot++
				list = append(list, &MapResource{
					slot: slot, defNum: t.Data1, mapNum: mapNum,
					x: int32(x), y: int32(y), hp: g.resourceMaxHP(t.Data1),
				})
			}
		}
	}
	if list != nil {
		g.mapResources[mapNum] = list
		logf("mapa %d: %d recursos spawnados", mapNum, len(list))
	}
	g.rebuildResourceBlocks(mapNum)
}

// rebuildResourceBlocks recalcula as células bloqueadas pelos recursos vivos do
// mapa (overlay de colisão), conforme o estado (vivo/esgotado) de cada um.
func (g *Game) rebuildResourceBlocks(mapNum int32) {
	set := make(map[int64]bool)
	for _, r := range g.mapResources[mapNum] {
		def := g.resourceDefs[r.defNum]
		if def == nil {
			continue
		}
		st := &def.Alive
		if r.exhausted {
			st = &def.Dead
		}
		for cy := int32(0); cy < ResGrid; cy++ {
			for cx := int32(0); cx < ResGrid; cx++ {
				if st.Cells[cy*ResGrid+cx].Block != 0 {
					set[packXY(r.x-def.OriginX+cx, r.y-def.OriginY+cy)] = true
				}
			}
		}
	}
	if len(set) == 0 {
		delete(g.resBlocked, mapNum)
	} else {
		g.resBlocked[mapNum] = set
	}
}

func (g *Game) resourceBlocked(mapNum, x, y int32) bool {
	s := g.resBlocked[mapNum]
	return s != nil && s[packXY(x, y)]
}

// resourceOccupies: o tile (x,y) faz parte do stamp VIVO do recurso? (p/ coletar)
func (g *Game) resourceOccupies(r *MapResource, x, y int32) bool {
	def := g.resourceDefs[r.defNum]
	if def == nil {
		return false
	}
	cx, cy := x-r.x+def.OriginX, y-r.y+def.OriginY
	if cx < 0 || cy < 0 || cx >= ResGrid || cy >= ResGrid {
		return false
	}
	c := def.Alive.Cells[cy*ResGrid+cx]
	return c.Block != 0 || c.MaskSet > 0 || c.FringeSet > 0
}

// resourceAt: recurso vivo cujo stamp ocupa o tile (x,y) (qualquer célula).
func (g *Game) resourceAt(mapNum, x, y int32) *MapResource {
	for _, r := range g.mapResources[mapNum] {
		if !r.exhausted && g.resourceOccupies(r, x, y) {
			return r
		}
	}
	return nil
}

func (g *Game) hasTool(p *Player, num int32) bool {
	if num <= 0 {
		return true
	}
	if p.equip[EqWeapon] == num {
		return true
	}
	return g.countItem(p, num) > 0
}

// harvestResource = um golpe num recurso: checa ferramenta, dá o drop, reduz a
// vida e, ao esgotar, troca o stamp (gráfico/colisão) e agenda o respawn.
func (g *Game) harvestResource(p *Player, r *MapResource) {
	def := g.resourceDefs[r.defNum]
	if def == nil || r.exhausted {
		return
	}
	if !g.hasTool(p, def.ToolItem) {
		name := "ferramenta"
		if td := g.itemDefs[def.ToolItem]; td != nil && td.Name != "" {
			name = td.Name
		}
		p.send(actionMsg("Precisa de: "+name, p.x, p.y, colRed))
		return
	}
	if def.DropItem > 0 {
		amt := def.DropAmount
		if amt < 1 {
			amt = 1
		}
		if g.giveItem(p, def.DropItem, amt) {
			nm := ""
			if id := g.itemDefs[def.DropItem]; id != nil {
				nm = " " + id.Name
			}
			p.send(actionMsg("+"+strconv.Itoa(int(amt))+nm, r.x, r.y, colGreen))
		} else {
			g.spawnMapItem(r.mapNum, def.DropItem, amt, r.x, r.y) // inventário cheio: cai no chão
		}
	}
	r.hp--
	if r.hp <= 0 {
		r.exhausted = true
		secs := def.RespawnSecs
		if secs < 1 {
			secs = 30
		}
		r.respawnAtMs = nowMs() + int64(secs)*1000
		g.toMap(r.mapNum, resourceStatePacket(r.slot, true), nil)
		g.rebuildResourceBlocks(r.mapNum) // o stamp esgotado pode bloquear diferente
	}
}

// resourceTick regenera recursos esgotados cujo timer venceu.
func (g *Game) resourceTick(now int64) {
	for mapNum, list := range g.mapResources {
		respawned := false
		for _, r := range list {
			if r.exhausted && now >= r.respawnAtMs {
				r.exhausted = false
				r.hp = g.resourceMaxHP(r.defNum)
				g.toMap(r.mapNum, resourceStatePacket(r.slot, false), nil)
				respawned = true
			}
		}
		if respawned {
			g.rebuildResourceBlocks(mapNum)
		}
	}
}
