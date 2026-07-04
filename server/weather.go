package main

// Climas CUSTOMIZADOS (catálogo editável pelo editor de Clima do cliente).
// O clima de um mapa é um int32 (Map.Weather): 0..8 são os climas embutidos
// (limpo/chuva/neve/neblina/tempestade/cinzas/pétalas/nuvens/pássaros);
// os customizados ocupam 100+Num (weatherKindBase). O servidor só guarda e
// distribui as definições — quem simula/desenha é o cliente (weather.lua).

const (
	MaxWeatherDefs  = 50
	weatherKindBase = 100 // Map.Weather = weatherKindBase + WeatherDef.Num
)

type WeatherDef struct {
	Num  int32  `json:"num"`
	Name string `json:"name"`
	// forma da partícula: 0 = linha (chuva), 1 = círculo (neve/cinzas),
	// 2 = elipse girando (pétalas/folhas)
	Shape    byte  `json:"shape"`
	Count    int32 `json:"count"`    // quantidade de partículas (teto 500)
	SpeedMin int32 `json:"speedMin"` // queda px/s
	SpeedMax int32 `json:"speedMax"`
	WindMin  int32 `json:"windMin"` // deriva horizontal px/s (com sinal)
	WindMax  int32 `json:"windMax"`
	Sway     int32 `json:"sway"` // balanço senoidal (px)
	SizeMin  int32 `json:"sizeMin"`
	SizeMax  int32 `json:"sizeMax"`
	Spin     int32 `json:"spin"` // rotação (x0.1 rad/s) p/ Shape 2
	// cor da partícula (0-255) + alfa (0-100)
	R        byte  `json:"r"`
	G        byte  `json:"g"`
	B        byte  `json:"b"`
	AlphaMin int32 `json:"alphaMin"`
	AlphaMax int32 `json:"alphaMax"`
	// tinta de tela (ambiência, 0-255) + alfa (0-100)
	TintR     byte  `json:"tintR"`
	TintG     byte  `json:"tintG"`
	TintB     byte  `json:"tintB"`
	TintA     int32 `json:"tintA"`
	Fog       byte  `json:"fog"`       // 1 = camada de névoa
	Lightning byte  `json:"lightning"` // 1 = flashes de relâmpago
	Clouds    byte  `json:"clouds"`    // 1 = nuvens passando
	Birds     byte  `json:"birds"`     // 1 = pássaros passando
	// cor das nuvens (0-255). 0,0,0 = padrão (branco levemente azulado)
	CloudR byte `json:"cloudR"`
	CloudG byte `json:"cloudG"`
	CloudB byte `json:"cloudB"`
}

func writeWeatherDef(b *Buffer, d *WeatherDef) {
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteByte(d.Shape)
	b.WriteInt32(d.Count)
	b.WriteInt32(d.SpeedMin)
	b.WriteInt32(d.SpeedMax)
	b.WriteInt32(d.WindMin)
	b.WriteInt32(d.WindMax)
	b.WriteInt32(d.Sway)
	b.WriteInt32(d.SizeMin)
	b.WriteInt32(d.SizeMax)
	b.WriteInt32(d.Spin)
	b.WriteByte(d.R)
	b.WriteByte(d.G)
	b.WriteByte(d.B)
	b.WriteInt32(d.AlphaMin)
	b.WriteInt32(d.AlphaMax)
	b.WriteByte(d.TintR)
	b.WriteByte(d.TintG)
	b.WriteByte(d.TintB)
	b.WriteInt32(d.TintA)
	b.WriteByte(d.Fog)
	b.WriteByte(d.Lightning)
	b.WriteByte(d.Clouds)
	b.WriteByte(d.Birds)
	b.WriteByte(d.CloudR)
	b.WriteByte(d.CloudG)
	b.WriteByte(d.CloudB)
}

func readWeatherDef(b *Buffer) *WeatherDef {
	d := &WeatherDef{}
	d.Num = b.ReadInt32()
	d.Name = b.ReadString()
	d.Shape = b.ReadByte()
	d.Count = b.ReadInt32()
	d.SpeedMin = b.ReadInt32()
	d.SpeedMax = b.ReadInt32()
	d.WindMin = b.ReadInt32()
	d.WindMax = b.ReadInt32()
	d.Sway = b.ReadInt32()
	d.SizeMin = b.ReadInt32()
	d.SizeMax = b.ReadInt32()
	d.Spin = b.ReadInt32()
	d.R = b.ReadByte()
	d.G = b.ReadByte()
	d.B = b.ReadByte()
	d.AlphaMin = b.ReadInt32()
	d.AlphaMax = b.ReadInt32()
	d.TintR = b.ReadByte()
	d.TintG = b.ReadByte()
	d.TintB = b.ReadByte()
	d.TintA = b.ReadInt32()
	d.Fog = b.ReadByte()
	d.Lightning = b.ReadByte()
	d.Clouds = b.ReadByte()
	d.Birds = b.ReadByte()
	d.CloudR = b.ReadByte()
	d.CloudG = b.ReadByte()
	d.CloudB = b.ReadByte()
	if d.Count > 500 {
		d.Count = 500 // sanidade: partícula demais mata FPS do cliente
	}
	return d
}

func (g *Game) weatherDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_WEATHER_DEFS)
	b.WriteInt32(MaxWeatherDefs)
	for i := int32(1); i <= MaxWeatherDefs; i++ {
		d := g.weatherDefs[i]
		if d == nil {
			d = &WeatherDef{Num: i}
		}
		writeWeatherDef(b, d)
	}
	return frame(b)
}

func (g *Game) saveWeather(d *WeatherDef) {
	if d == nil || d.Num < 1 || d.Num > MaxWeatherDefs {
		return
	}
	g.weatherDefs[d.Num] = d
	_ = g.store.SaveWeather(d.Num, d)
}
