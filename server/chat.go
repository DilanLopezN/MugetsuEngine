package main

// Chat: canais Mapa (quem está no mesmo mapa) e Global (todos). Anti-flood por
// player. Sussurro/party/org virão com os respectivos sistemas.

import "strings"

const (
	ChatMap      = 0
	ChatGlobal   = 1
	ChatSystem   = 2 // mensagens do servidor (sem remetente)
	ChatParty    = 3
	ChatTellFrom = 4 // sussurro recebido (name = quem mandou)
	ChatTellTo   = 5 // sussurro enviado, eco (name = destinatário)
	ChatOrg      = 6 // canal da organização/guilda
)

func (g *Game) handleChat(c *Client, channel byte, msg string) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	msg = strings.TrimSpace(msg)
	if msg == "" {
		return
	}
	if len(msg) > 200 {
		msg = msg[:200]
	}
	now := nowMs()
	if now-p.lastChatMs < 400 { // anti-flood
		return
	}
	p.lastChatMs = now
	out := chatPacket(channel, p.name, msg)
	switch channel {
	case ChatGlobal:
		for _, pl := range g.players {
			if !pl.ignores(p.name) {
				pl.send(out)
			}
		}
	case ChatParty:
		for _, pl := range g.partyMembers(p) {
			if !pl.ignores(p.name) {
				pl.send(out)
			}
		}
	case ChatOrg:
		if p.org == 0 {
			sysMsg(p, "Você não está em nenhuma organização.")
			return
		}
		for _, pl := range g.players {
			if pl.org == p.org && !pl.ignores(p.name) {
				pl.send(out)
			}
		}
	default: // ChatMap — entrega só a quem não me ignora
		for pl := range g.mapPlayers[p.mapNum] {
			if !pl.ignores(p.name) {
				pl.send(out)
			}
		}
	}
	logf("[chat %d] %s: %s", channel, p.name, msg)
}

// sysMsg manda uma mensagem de sistema (sem remetente) a um player.
func sysMsg(p *Player, msg string) {
	p.send(chatPacket(ChatSystem, "", msg))
}

func chatPacket(channel byte, name, msg string) []byte {
	b := NewBuffer()
	b.WriteInt32(S_CHAT)
	b.WriteByte(channel)
	b.WriteString(name)
	b.WriteString(msg)
	return frame(b)
}
