package main

// Organizações / guildas / clãs (fiel ao OrgRec + ORG_* do NIP). Cada player tem
// uma org (0=nenhuma) e um nível de acesso (0=membro, 1=líder). Líder convida por
// nome; o convidado aceita. Canal de chat próprio (ChatOrg). Persistido no char.

import "strings"

// orgs fixas do NIP (índices fiéis ao modConstants; há buracos de propósito).
var orgNames = map[byte]string{
	1:  "Polícia de Konoha",
	2:  "Hospital",
	3:  "Taka",
	4:  "Akatsuki",
	6:  "Anbu Raiz",
	7:  "Sete Espadachins",
	8:  "Doze Guardiões",
	12: "Free",
	13: "Esquadrão",
	14: "Renegados",
}

func orgName(o byte) string {
	if n, ok := orgNames[o]; ok {
		return n
	}
	return "Nenhuma"
}

// Ações de C_ORG
const (
	OrgLeave  = 0
	OrgInvite = 1
	OrgAccept = 2
)

func (g *Game) handleOrg(c *Client, action byte, name string) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	switch action {
	case OrgLeave:
		if p.org == 0 {
			sysMsg(p, "Você não está em nenhuma organização.")
			return
		}
		old := orgName(p.org)
		g.setPlayerOrg(p, 0, 0)
		sysMsg(p, "Você saiu da org "+old+".")
	case OrgInvite:
		if p.org == 0 || p.orgAccess < 1 {
			sysMsg(p, "Só o líder da organização pode convidar.")
			return
		}
		tp := g.playerByName(strings.TrimSpace(name))
		if tp == nil {
			sysMsg(p, name+" não está online.")
			return
		}
		if tp == p {
			return
		}
		if tp.org != 0 {
			sysMsg(p, tp.name+" já está em uma organização.")
			return
		}
		tp.orgInvite = p.org
		sysMsg(tp, p.name+" convidou você para a org "+orgName(p.org)+". Use /orgaceitar.")
		sysMsg(p, "Convite enviado para "+tp.name+".")
	case OrgAccept:
		if p.orgInvite == 0 {
			sysMsg(p, "Você não tem convite de organização.")
			return
		}
		org := p.orgInvite
		p.orgInvite = 0
		g.setPlayerOrg(p, org, 0) // entra como membro
		sysMsg(p, "Você entrou na org "+orgName(org)+"!")
		// avisa a org
		for _, pl := range g.players {
			if pl.org == org && pl != p {
				sysMsg(pl, p.name+" entrou na organização.")
			}
		}
	}
}

// setPlayerOrg muda org/acesso do player, atualiza a ficha e persiste.
func (g *Game) setPlayerOrg(p *Player, org, access byte) {
	p.org, p.orgAccess = org, access
	p.orgInvite = 0
	g.sendCharInfo(p)
	g.persistPlayer(p)
}
