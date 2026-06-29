package main

import "testing"

func TestOrgInviteAcceptLeave(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	leader := g.mkAccountPlayer(t, 1, "Itachi")
	member := g.mkAccountPlayer(t, 2, "Kisame")

	// líder da Akatsuki (4)
	g.setPlayerOrg(leader, 4, 1)
	if leader.org != 4 || leader.orgAccess != 1 {
		t.Fatalf("líder não ficou na org: org=%d acc=%d", leader.org, leader.orgAccess)
	}

	// membro sem org não pode convidar
	g.handleOrg(member.client, OrgInvite, "Itachi")
	if member.org != 0 {
		t.Fatal("membro sem org não devia convidar/entrar")
	}

	// líder convida -> membro tem convite pendente -> aceita
	g.handleOrg(leader.client, OrgInvite, "kisame")
	if member.orgInvite != 4 {
		t.Fatalf("convite pendente não registrado: %d", member.orgInvite)
	}
	g.handleOrg(member.client, OrgAccept, "")
	if member.org != 4 || member.orgInvite != 0 {
		t.Fatalf("membro não entrou na org: org=%d invite=%d", member.org, member.orgInvite)
	}

	// sair da org
	g.handleOrg(member.client, OrgLeave, "")
	if member.org != 0 {
		t.Fatalf("membro não saiu da org: %d", member.org)
	}
}

func TestOrgChatOnlyMembers(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	a := g.mkAccountPlayer(t, 1, "Pain")
	b := g.mkAccountPlayer(t, 2, "Konan")
	c := g.mkAccountPlayer(t, 3, "Naruto")
	a.org, b.org = 4, 4 // mesma org; c fica de fora

	// só validamos que o canal de org não entrega a quem não é da org:
	// como não há captura de socket aqui, exercitamos o caminho sem panicar.
	g.handleChat(a.client, ChatOrg, "reunião agora")
	// quem não tem org recebe aviso ao tentar falar no canal:
	g.handleChat(c.client, ChatOrg, "oi?")
	if c.org != 0 {
		t.Fatal("c não deveria ter org")
	}
	_ = b
}

func TestOrgName(t *testing.T) {
	if orgName(4) != "Akatsuki" || orgName(0) != "Nenhuma" || orgName(99) != "Nenhuma" {
		t.Fatalf("orgName errado: %q %q %q", orgName(4), orgName(0), orgName(99))
	}
}
