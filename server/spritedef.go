package main

// Definição visual de um spritesheet de personagem/NPC (assets/characters/N.*).
// Não guarda a imagem — só COMO recortá-la e em que TAMANHO desenhá-la, para que
// spritesheets grandes (ex. 1254x1254) sejam exibidos no tamanho certo sem
// redimensionar/estragar o arquivo. Sincronizado com todos os clientes para que
// todos vejam os personagens do mesmo jeito.
//
// Campos "automáticos" deixam o cliente deduzir pelo tamanho/grade da imagem:
//
//	Cols/Rows   = grade de quadros (colunas por linha / linhas de direção); 0 = auto
//	DisplayH    = altura na TELA de 1 quadro, em px; 0 = auto (limitado a ~3 tiles)
//	WalkFrames  = quantas colunas a animação de andar percorre (ping-pong); 0 = auto
//	FrameMs     = ms por quadro da animação; 0 = auto (80ms)
//	IdleCol     = coluna mostrada parado; -1 = auto
//	AttackCol   = coluna do ataque; -1 = auto/sem ataque
//	OffsetX/Y   = deslocamento (px) da origem do recorte na imagem, p/ alinhar a
//	              grade quando o sheet não começa exatamente em (0,0)
//	FrameW/H    = tamanho (px) de 1 quadro; 0 = auto (sheet / cols ou rows)
//	SpacingX/Y  = espaço (px) entre quadros vizinhos (sheets com gaps); 0 = sem gap
//
// Ajuste fino do recorte de UM quadro específico (col,row), em px. Permite
// encaixar poses que não caíram exatamente na célula da grade (comum em sheets
// gerados por IA).
type FrameOffset struct {
	Col   int32 `json:"col"`
	Row   int32 `json:"row"`
	DX    int32 `json:"dx"`
	DY    int32 `json:"dy"`
	FlipX int32 `json:"flipX"` // 1 = espelha o quadro na horizontal
}

type SpriteDef struct {
	Num          int32         `json:"num"`
	Cols         int32         `json:"cols"`
	Rows         int32         `json:"rows"`
	DisplayH     int32         `json:"displayH"`
	WalkFrames   int32         `json:"walkFrames"`
	FrameMs      int32         `json:"frameMs"`
	IdleCol      int32         `json:"idleCol"`
	AttackCol    int32         `json:"attackCol"`
	OffsetX      int32         `json:"offsetX"`
	OffsetY      int32         `json:"offsetY"`
	FrameW       int32         `json:"frameW"`
	FrameH       int32         `json:"frameH"`
	SpacingX     int32         `json:"spacingX"`
	SpacingY     int32         `json:"spacingY"`
	FrameOffsets []FrameOffset `json:"frameOffsets,omitempty"`
}

// def "vazia" = tudo automático (volta ao modo auto / apaga do banco)
func (d *SpriteDef) isAuto() bool {
	return d.Cols == 0 && d.Rows == 0 && d.DisplayH == 0 &&
		d.WalkFrames == 0 && d.FrameMs == 0 && d.IdleCol < 0 && d.AttackCol < 0 &&
		d.OffsetX == 0 && d.OffsetY == 0 &&
		d.FrameW == 0 && d.FrameH == 0 && d.SpacingX == 0 && d.SpacingY == 0 &&
		len(d.FrameOffsets) == 0
}

const MaxSprites = 1000

// (de)serialização — MESMA ordem do cliente (spriteeditor.lua readDef/writeDef).
func writeSpriteDef(b *Buffer, d *SpriteDef) {
	b.WriteInt32(d.Num)
	b.WriteInt32(d.Cols)
	b.WriteInt32(d.Rows)
	b.WriteInt32(d.DisplayH)
	b.WriteInt32(d.WalkFrames)
	b.WriteInt32(d.FrameMs)
	b.WriteInt32(d.IdleCol)
	b.WriteInt32(d.AttackCol)
	b.WriteInt32(d.OffsetX)
	b.WriteInt32(d.OffsetY)
	b.WriteInt32(d.FrameW)
	b.WriteInt32(d.FrameH)
	b.WriteInt32(d.SpacingX)
	b.WriteInt32(d.SpacingY)
	b.WriteInt32(int32(len(d.FrameOffsets)))
	for _, fo := range d.FrameOffsets {
		b.WriteInt32(fo.Col)
		b.WriteInt32(fo.Row)
		b.WriteInt32(fo.DX)
		b.WriteInt32(fo.DY)
		b.WriteInt32(fo.FlipX)
	}
}

func readSpriteDef(b *Buffer) *SpriteDef {
	d := &SpriteDef{}
	d.Num = b.ReadInt32()
	d.Cols = b.ReadInt32()
	d.Rows = b.ReadInt32()
	d.DisplayH = b.ReadInt32()
	d.WalkFrames = b.ReadInt32()
	d.FrameMs = b.ReadInt32()
	d.IdleCol = b.ReadInt32()
	d.AttackCol = b.ReadInt32()
	d.OffsetX = b.ReadInt32()
	d.OffsetY = b.ReadInt32()
	d.FrameW = b.ReadInt32()
	d.FrameH = b.ReadInt32()
	d.SpacingX = b.ReadInt32()
	d.SpacingY = b.ReadInt32()
	n := b.ReadInt32()
	if n > 0 && n <= 4096 {
		d.FrameOffsets = make([]FrameOffset, 0, n)
		for i := int32(0); i < n; i++ {
			d.FrameOffsets = append(d.FrameOffsets, FrameOffset{
				Col: b.ReadInt32(), Row: b.ReadInt32(), DX: b.ReadInt32(), DY: b.ReadInt32(), FlipX: b.ReadInt32(),
			})
		}
	}
	return d
}

// catálogo completo (editor + render no cliente). Manda só os números que têm
// def salva (lista esparsa) — a maioria dos sprites usa o modo automático.
func (g *Game) spriteDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_SPRITE_DEFS)
	b.WriteInt32(int32(len(g.spriteDefs)))
	for _, d := range g.spriteDefs {
		writeSpriteDef(b, d)
	}
	return frame(b)
}

func (g *Game) saveSprite(d *SpriteDef) {
	if d == nil || d.Num < 1 || d.Num > MaxSprites {
		return
	}
	// def "vazia" (tudo automático) = apagar a definição (volta ao modo auto)
	if d.isAuto() {
		delete(g.spriteDefs, d.Num)
		num := d.Num
		store := g.store
		go func() {
			if err := store.DeleteSprite(num); err != nil {
				logf("erro apagando sprite def %d: %v", num, err)
			}
		}()
		logf("sprite def %d removida (auto)", d.Num)
		return
	}
	if existing := g.spriteDefs[d.Num]; existing != nil {
		*existing = *d
	} else {
		g.spriteDefs[d.Num] = d
	}
	cp := *g.spriteDefs[d.Num]
	store := g.store
	go func() {
		if err := store.SaveSprite(cp.Num, &cp); err != nil {
			logf("erro salvando sprite def %d: %v", cp.Num, err)
		}
	}()
	logf("sprite def %d salva (cols=%d rows=%d displayH=%d)", d.Num, d.Cols, d.Rows, d.DisplayH)
}
