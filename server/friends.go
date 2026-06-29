package main

// Lista de amigos + sussurro privado (tell). A lista mora no Character
// (persistente); convidados (sem conta) não têm lista. Status online/mapa é
// calculado na hora a partir dos jogadores conectados.

import "strings"

const MaxFriends = 50 // fiel ao MAX_AMIGOS do NIP

// Ações de C_FRIEND
const (
	FriendAdd    = 0
	FriendRemove = 1
	FriendList   = 2
)

// playerByName acha um jogador online pelo nome (case-insensitive). Roda na
// goroutine do jogo. Útil p/ sussurro, amigos e (futuro) convites por nome.
func (g *Game) playerByName(name string) *Player {
	for _, p := range g.players {
		if strings.EqualFold(p.name, name) {
			return p
		}
	}
	return nil
}

func (g *Game) handleFriend(c *Client, action byte, name string) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	if action == FriendList {
		p.send(g.friendsPacket(p))
		return
	}
	if p.account == nil || p.account.Char == nil {
		sysMsg(p, "Convidados não têm lista de amigos.")
		return
	}
	name = strings.TrimSpace(name)
	ch := p.account.Char
	switch action {
	case FriendAdd:
		if !nameLegal(name) {
			sysMsg(p, "Nome de amigo inválido.")
			return
		}
		if strings.EqualFold(name, p.name) {
			sysMsg(p, "Você não pode se adicionar.")
			return
		}
		for _, f := range ch.Friends {
			if strings.EqualFold(f, name) {
				sysMsg(p, name+" já está na sua lista.")
				return
			}
		}
		if len(ch.Friends) >= MaxFriends {
			sysMsg(p, "Lista de amigos cheia.")
			return
		}
		// se estiver online, guarda o nome com a capitalização real
		if tp := g.playerByName(name); tp != nil {
			name = tp.name
		}
		ch.Friends = append(ch.Friends, name)
		sysMsg(p, name+" adicionado aos amigos.")
		g.saveAccountAsync(p.account)
		p.send(g.friendsPacket(p))
	case FriendRemove:
		out := ch.Friends[:0]
		removed := false
		for _, f := range ch.Friends {
			if strings.EqualFold(f, name) {
				removed = true
				continue
			}
			out = append(out, f)
		}
		ch.Friends = out
		if removed {
			sysMsg(p, name+" removido dos amigos.")
			g.saveAccountAsync(p.account)
		}
		p.send(g.friendsPacket(p))
	}
}

// ---- lista de ignorados (mutedPlayers do NIP) ----

// ignores: o player ignora mensagens de `name`? (case-insensitive). Convidado nunca.
func (p *Player) ignores(name string) bool {
	if p.account == nil || p.account.Char == nil {
		return false
	}
	for _, f := range p.account.Char.Ignored {
		if strings.EqualFold(f, name) {
			return true
		}
	}
	return false
}

func (g *Game) handleIgnore(c *Client, action byte, name string) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	if p.account == nil || p.account.Char == nil {
		sysMsg(p, "Convidados não têm lista de ignorados.")
		return
	}
	name = strings.TrimSpace(name)
	ch := p.account.Char
	switch action {
	case FriendAdd: // reusa 0=add
		if !nameLegal(name) || strings.EqualFold(name, p.name) {
			sysMsg(p, "Nome inválido.")
			return
		}
		for _, f := range ch.Ignored {
			if strings.EqualFold(f, name) {
				sysMsg(p, name+" já está ignorado.")
				return
			}
		}
		ch.Ignored = append(ch.Ignored, name)
		sysMsg(p, "Ignorando "+name+".")
		g.saveAccountAsync(p.account)
	case FriendRemove: // reusa 1=remover
		out := ch.Ignored[:0]
		removed := false
		for _, f := range ch.Ignored {
			if strings.EqualFold(f, name) {
				removed = true
				continue
			}
			out = append(out, f)
		}
		ch.Ignored = out
		if removed {
			sysMsg(p, "Não ignora mais "+name+".")
			g.saveAccountAsync(p.account)
		}
	}
}

// handlePrivateMsg entrega um sussurro a um jogador online (pelo nome) e ecoa
// para o remetente. Reaproveita o anti-flood do chat (lastChatMs).
func (g *Game) handlePrivateMsg(c *Client, target, msg string) {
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
	target = strings.TrimSpace(target)
	tp := g.playerByName(target)
	if tp == nil {
		sysMsg(p, target+" não está online.")
		return
	}
	if tp == p {
		sysMsg(p, "Você não pode sussurrar para si mesmo.")
		return
	}
	if !tp.ignores(p.name) { // se o alvo me ignora, não entrega (mas ecoo p/ mim)
		tp.send(chatPacket(ChatTellFrom, p.name, msg))
	}
	p.send(chatPacket(ChatTellTo, tp.name, msg))
	logf("[tell] %s -> %s: %s", p.name, tp.name, msg)
}

// friendsPacket monta a lista de amigos do player com status online + mapa.
func (g *Game) friendsPacket(p *Player) []byte {
	var names []string
	if p.account != nil && p.account.Char != nil {
		names = p.account.Char.Friends
	}
	b := NewBuffer()
	b.WriteInt32(S_FRIENDS)
	b.WriteInt32(int32(len(names)))
	for _, name := range names {
		b.WriteString(name)
		if tp := g.playerByName(name); tp != nil {
			b.WriteByte(1)
			b.WriteInt32(tp.mapNum)
		} else {
			b.WriteByte(0)
			b.WriteInt32(0)
		}
	}
	return frame(b)
}

// notifyFriendsOf reenvia a lista de amigos para todo jogador online que tenha
// `name` como amigo — usado quando alguém entra/sai para atualizar o status
// online/offline em tempo real.
func (g *Game) notifyFriendsOf(name string) {
	for _, p := range g.players {
		if p.account == nil || p.account.Char == nil {
			continue
		}
		for _, f := range p.account.Char.Friends {
			if strings.EqualFold(f, name) {
				p.send(g.friendsPacket(p))
				break
			}
		}
	}
}
