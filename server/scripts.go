package main

// Framework de scripts (porta moderna dos modScripted*.bas): cada "script" é uma
// função Go registrada por NÚMERO (espelha o `Select Case Script` do VB6). Os
// gatilhos (item tipo Script, tile SCRIPT, e futuramente NPC OnSight/OnAttack,
// Spell SCRIPT, Quest start/end) chamam runScript(num, arg).
//
// Por que Go e não Lua embarcado: mantém o servidor com um binário único e
// type-safe; novos scripts são funções aqui. Se um dia for preciso conteúdo
// editável em runtime, este registry vira a fronteira p/ um interpretador.

type ScriptFn func(g *Game, p *Player, arg int32)

var scriptRegistry = map[int32]ScriptFn{
	// 1 — cura total (HP + MP)
	1: func(g *Game, p *Player, arg int32) {
		p.hp, p.mp = p.maxHp, p.maxMp
		p.send(vitalsPacket(p))
		g.toMap(p.mapNum, playerVitalsPacket(p), p)
		g.toMap(p.mapNum, actionMsg("Curado!", p.x, p.y, colGreen), nil)
	},
	// 2 — dá Ryo (item 3). arg = quantidade (default 100)
	2: func(g *Game, p *Player, arg int32) {
		n := arg
		if n <= 0 {
			n = 100
		}
		g.giveItem(p, 3, n)
	},
	// 3 — mensagem de sistema ao jogador (ex.: placa/aviso)
	3: func(g *Game, p *Player, arg int32) {
		sysMsg(p, "Você ativou um script misterioso...")
	},
}

// runScript executa o script `num` para o jogador `p` (no-op se não existir).
// Roda na goroutine do jogo (sem locks).
func (g *Game) runScript(p *Player, num, arg int32) {
	if p == nil || num <= 0 {
		return
	}
	if fn := scriptRegistry[num]; fn != nil {
		fn(g, p, arg)
	}
}
