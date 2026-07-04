package main

// Animações (AnimationDef = porta do AnimationRec do modTypes.bas). Cada animação
// tem 2 camadas; cada camada referencia um spritesheet (animations/N.bmp) com
// Frames quadros em fileira, LoopCount repetições e LoopTime ms por quadro.
// Usadas por spells (CastAnim/SpellAnim), itens e NPCs.

type AnimationDef struct {
	Num       int32    `json:"num"`
	Name      string   `json:"name"`
	Sound     string   `json:"sound"`
	Scale     int32    `json:"scale"` // escala global em % (100 = 1x)
	Sprite    [2]int32 `json:"sprite"`
	Frames    [2]int32 `json:"frames"`
	LoopCount [2]int32 `json:"loopCount"`
	LoopTime  [2]int32 `json:"loopTime"`
	// trava a camada num frame específico após X ms (0 = não trava). HoldFrame
	// é 0-based; usado p/ congelar a animação num quadro depois de tocar.
	HoldFrame [2]int32 `json:"holdFrame"`
	HoldMs    [2]int32 `json:"holdMs"`
	// recorte fino dos frames (como no editor de sprite): margem inicial e espaço
	// entre quadros, em px. Permite alinhar sheets com borda/gaps.
	OffsetX [2]int32 `json:"offsetX"`
	OffsetY [2]int32 `json:"offsetY"`
	Spacing [2]int32 `json:"spacing"`
	// ajuste fino por QUADRO (como no editor de sprite): desloca 1 frame de 1
	// camada. Layer 1-based (1 ou 2, igual ao cliente), Frame 0-based. O servidor
	// só repassa estes valores; o recorte é feito no cliente.
	FrameOffsets []AnimFrameOff `json:"frameOffsets,omitempty"`
}

type AnimFrameOff struct {
	Layer int32 `json:"layer"`
	Frame int32 `json:"frame"`
	DX    int32 `json:"dx"`
	DY    int32 `json:"dy"`
}

const MaxAnimations = 255

func defaultAnimationDefs() map[int32]*AnimationDef {
	return map[int32]*AnimationDef{
		1: {Num: 1, Name: "Explosão de Fogo", Sprite: [2]int32{100, 0}, Frames: [2]int32{4, 0}, LoopCount: [2]int32{1, 0}, LoopTime: [2]int32{70, 0}},
		2: {Num: 2, Name: "Cura", Sprite: [2]int32{50, 0}, Frames: [2]int32{4, 0}, LoopCount: [2]int32{1, 0}, LoopTime: [2]int32{90, 0}},
		3: {Num: 3, Name: "Impacto", Sprite: [2]int32{30, 0}, Frames: [2]int32{4, 0}, LoopCount: [2]int32{1, 0}, LoopTime: [2]int32{55, 0}},
		4: {Num: 4, Name: "Selo de EA", Sprite: [2]int32{70, 0}, Frames: [2]int32{4, 0}, LoopCount: [2]int32{1, 0}, LoopTime: [2]int32{80, 0}},
		5: {Num: 5, Name: "Aura", Sprite: [2]int32{10, 0}, Frames: [2]int32{4, 0}, LoopCount: [2]int32{2, 0}, LoopTime: [2]int32{90, 0}},
	}
}

// (de)serialização — MESMA ordem do cliente (animeditor.lua / anim.lua).
func writeAnimationDef(b *Buffer, d *AnimationDef) {
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteString(d.Sound)
	b.WriteInt32(clampAnimScale(d.Scale))
	for i := 0; i < 2; i++ {
		b.WriteInt32(d.Sprite[i])
		b.WriteInt32(d.Frames[i])
		b.WriteInt32(d.LoopCount[i])
		b.WriteInt32(d.LoopTime[i])
		b.WriteInt32(d.HoldFrame[i])
		b.WriteInt32(d.HoldMs[i])
		b.WriteInt32(d.OffsetX[i])
		b.WriteInt32(d.OffsetY[i])
		b.WriteInt32(d.Spacing[i])
	}
	b.WriteInt32(int32(len(d.FrameOffsets)))
	for _, fo := range d.FrameOffsets {
		b.WriteInt32(fo.Layer)
		b.WriteInt32(fo.Frame)
		b.WriteInt32(fo.DX)
		b.WriteInt32(fo.DY)
	}
}

func readAnimationDef(b *Buffer) *AnimationDef {
	d := &AnimationDef{}
	d.Num = b.ReadInt32()
	d.Name = b.ReadString()
	d.Sound = b.ReadString()
	d.Scale = clampAnimScale(b.ReadInt32())
	for i := 0; i < 2; i++ {
		d.Sprite[i] = b.ReadInt32()
		d.Frames[i] = b.ReadInt32()
		d.LoopCount[i] = b.ReadInt32()
		d.LoopTime[i] = b.ReadInt32()
		d.HoldFrame[i] = b.ReadInt32()
		d.HoldMs[i] = b.ReadInt32()
		d.OffsetX[i] = b.ReadInt32()
		d.OffsetY[i] = b.ReadInt32()
		d.Spacing[i] = b.ReadInt32()
	}
	n := b.ReadInt32()
	if n > 0 && n <= 4096 {
		d.FrameOffsets = make([]AnimFrameOff, 0, n)
		for i := int32(0); i < n; i++ {
			d.FrameOffsets = append(d.FrameOffsets, AnimFrameOff{
				Layer: b.ReadInt32(), Frame: b.ReadInt32(), DX: b.ReadInt32(), DY: b.ReadInt32(),
			})
		}
	}
	return d
}

func clampAnimScale(scale int32) int32 {
	if scale <= 0 {
		return 100
	}
	if scale < 10 {
		return 10
	}
	if scale > 500 {
		return 500
	}
	return scale
}

// catálogo completo (editor + playback no cliente)
func (g *Game) animDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_ANIM_DEFS)
	b.WriteInt32(MaxAnimations)
	for i := int32(1); i <= MaxAnimations; i++ {
		d := g.animDefs[i]
		if d == nil {
			d = &AnimationDef{Num: i}
		}
		writeAnimationDef(b, d)
	}
	return frame(b)
}

func (g *Game) saveAnim(d *AnimationDef) {
	if d == nil || d.Num < 1 || d.Num > MaxAnimations {
		return
	}
	if existing := g.animDefs[d.Num]; existing != nil {
		*existing = *d
	} else {
		g.animDefs[d.Num] = d
	}
	cp := *g.animDefs[d.Num]
	store := g.store
	go func() {
		if err := store.SaveAnim(cp.Num, &cp); err != nil {
			logf("erro salvando animação %d: %v", cp.Num, err)
		}
	}()
	logf("animação %d (%s) salva", d.Num, d.Name)
}
