package main

// Camada de rede: aceita conexões e, para cada uma, roda uma goroutine de
// LEITURA que desenquadra pacotes e os transforma em comandos para a goroutine
// do jogo. A ESCRITA fica no writePump do Client (não-bloqueante).

import (
	"encoding/binary"
	"io"
	"net"
	"sync"
)

const maxPacket = 10 * 1024 * 1024

// Anti-flood por conexão (janela de 1s). Valores generosos para uso legítimo —
// um humano manda dezenas de pacotes/s no pico; isto só corta floods/bots.
const (
	maxPacketsPerSec = 300
	maxBytesPerSec   = 4 * 1024 * 1024
)

// ---- limite de conexões por IP (anti-abuso; MUGETSU_MAX_PER_IP, 0 = sem limite) ----

var maxConnsPerIP = envInt("MUGETSU_MAX_PER_IP", 4)

type ipLimiter struct {
	mu     sync.Mutex
	counts map[string]int
}

var ipLimit = &ipLimiter{counts: make(map[string]int)}

func ipOf(conn net.Conn) string {
	host, _, err := net.SplitHostPort(conn.RemoteAddr().String())
	if err != nil {
		return conn.RemoteAddr().String()
	}
	return host
}

// acquire: true se o IP ainda tem vaga (e reserva); false = recusar a conexão.
func (l *ipLimiter) acquire(ip string) bool {
	if maxConnsPerIP <= 0 {
		return true
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.counts[ip] >= maxConnsPerIP {
		return false
	}
	l.counts[ip]++
	return true
}

func (l *ipLimiter) release(ip string) {
	if maxConnsPerIP <= 0 {
		return
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.counts[ip] <= 1 {
		delete(l.counts, ip)
	} else {
		l.counts[ip]--
	}
}

func ListenAndServe(addr string, game *Game) error {
	ln, err := net.Listen("tcp", addr)
	if err != nil {
		return err
	}
	logf("escutando em %s", addr)
	for {
		conn, err := ln.Accept()
		if err != nil {
			logf("accept: %v", err)
			continue
		}
		ip := ipOf(conn)
		if !ipLimit.acquire(ip) { // IP no teto de conexões: recusa na porta
			logf("conexão recusada (limite por IP): %s", ip)
			_ = conn.Close()
			continue
		}
		if tcp, ok := conn.(*net.TCPConn); ok {
			tcp.SetNoDelay(true)
		}
		c := newClient(conn)
		c.ip = ip
		go c.writePump()
		go readLoop(c, game)
	}
}

func readLoop(c *Client, game *Game) {
	defer game.post(command{kind: cLeave, c: c})
	if c.ip != "" {
		defer ipLimit.release(c.ip) // libera a vaga do IP quando a conexão morre
	}

	header := make([]byte, 4)
	winStart := nowMs() // início da janela de rate limit
	var pkts, bytesIn int
	for {
		if _, err := io.ReadFull(c.conn, header); err != nil {
			return
		}
		length := binary.LittleEndian.Uint32(header)
		if length == 0 || length > maxPacket {
			return
		}
		// rate limit (janela deslizante de 1s; readLoop é único leitor desta
		// conexão, então contadores locais bastam — sem locks).
		now := nowMs()
		if now-winStart >= 1000 {
			winStart, pkts, bytesIn = now, 0, 0
		}
		pkts++
		bytesIn += int(length) + 4
		if pkts > maxPacketsPerSec || bytesIn > maxBytesPerSec {
			logf("anti-flood: derrubando %v (pkts=%d bytes=%d em <1s)", c.conn.RemoteAddr(), pkts, bytesIn)
			return
		}
		msg := make([]byte, length)
		if _, err := io.ReadFull(c.conn, msg); err != nil {
			return
		}
		if !dispatch(c, game, msg) {
			return
		}
	}
}

// dispatch parseia 1 pacote e posta o comando. Retorna false p/ encerrar.
func dispatch(c *Client, game *Game, msg []byte) bool {
	b := FromBytes(msg)
	id := b.ReadInt32()
	switch id {
	case C_HELLO:
		if !checkClientVersion(c, b.ReadInt32()) {
			return false
		}
		name := b.ReadString()
		sprite := b.ReadInt32()
		game.post(command{kind: cJoin, c: c, name: name, sprite: sprite})
	case C_MOVE:
		game.post(command{kind: cMove, c: c, dir: b.ReadByte()})
	case C_DIR:
		game.post(command{kind: cDir, c: c, dir: b.ReadByte()})
	case C_REQUEST_MAP:
		game.post(command{kind: cReqMap, c: c, mapNum: b.ReadInt32()})
	case C_WARP_MAP:
		game.post(command{kind: cWarpMap, c: c, mapNum: b.ReadInt32()})
	case C_SAVE_MAP:
		game.post(command{kind: cSaveMap, c: c, raw: msg[4:]})
	case C_NEW_ACCOUNT:
		if !checkClientVersion(c, b.ReadInt32()) {
			return false
		}
		game.post(command{kind: cNewAccount, c: c,
			login: b.ReadString(), pass: b.ReadString(), secret: b.ReadString()})
	case C_LOGIN:
		if !checkClientVersion(c, b.ReadInt32()) {
			return false
		}
		game.post(command{kind: cLogin, c: c, login: b.ReadString(), pass: b.ReadString()})
	case C_ADD_CHAR:
		cmd := command{kind: cAddChar, c: c, name: b.ReadString(),
			sex: b.ReadByte(), class: b.ReadInt32(), sprite: b.ReadInt32(), vila: b.ReadByte()}
		if b.ReadByte() != 0 { // aparência em camadas (criação nova; 0 = só sprite)
			cmd.look = &CharLook{Base: b.ReadString(), Tone: b.ReadInt32(),
				Hair: b.ReadString(), Eyes: b.ReadString(), Clothes: b.ReadString()}
		}
		game.post(cmd)
	case C_USE_CHAR:
		game.post(command{kind: cUseChar, c: c})
	case C_ATTACK:
		game.post(command{kind: cAttack, c: c})
	case C_REQUEST_NPCS:
		game.post(command{kind: cReqNpcs, c: c})
	case C_SAVE_NPC:
		game.post(command{kind: cSaveNpc, c: c, npcDef: readNpcDef(b)})
	case C_REQUEST_ITEMS:
		game.post(command{kind: cReqItems, c: c})
	case C_SAVE_ITEM:
		game.post(command{kind: cSaveItem, c: c, itemDef: readItemDef(b)})
	case C_DROP_ITEM:
		game.post(command{kind: cDropItem, c: c, invSlot: b.ReadInt32(), amount: b.ReadInt32()})
	case C_USE_ITEM:
		game.post(command{kind: cUseItem, c: c, invSlot: b.ReadInt32()})
	case C_EQUIP:
		game.post(command{kind: cEquip, c: c, invSlot: b.ReadInt32()})
	case C_UNEQUIP:
		game.post(command{kind: cUnequip, c: c, eqSlot: b.ReadByte()})
	case C_USE_STAT_POINT:
		game.post(command{kind: cUseStatPoint, c: c, eqSlot: b.ReadByte()})
	case C_MOVE_INV:
		game.post(command{kind: cMoveInv, c: c, invSlot: b.ReadInt32(), amount: b.ReadInt32()})
	case C_REQUEST_SPELLS:
		game.post(command{kind: cReqSpells, c: c})
	case C_SAVE_SPELL:
		game.post(command{kind: cSaveSpell, c: c, spellDef: readSpellDef(b)})
	case C_CAST_SPELL:
		game.post(command{kind: cCastSpell, c: c, invSlot: b.ReadInt32()})
	case C_REQUEST_ANIMS:
		game.post(command{kind: cReqAnims, c: c})
	case C_SAVE_ANIM:
		game.post(command{kind: cSaveAnim, c: c, animDef: readAnimationDef(b)})
	case C_REQUEST_SHOPS:
		game.post(command{kind: cReqShops, c: c})
	case C_SAVE_SHOP:
		game.post(command{kind: cSaveShop, c: c, shopDef: readShopDef(b)})
	case C_REQUEST_SPRITES:
		game.post(command{kind: cReqSprites, c: c})
	case C_SAVE_SPRITE:
		game.post(command{kind: cSaveSprite, c: c, spriteDef: readSpriteDef(b)})
	case C_SET_SPRITE:
		game.post(command{kind: cSetSprite, c: c, sprite: b.ReadInt32()})
	case C_ADMIN:
		game.post(command{kind: cAdmin, c: c, admAction: b.ReadByte(),
			invSlot: b.ReadInt32(), amount: b.ReadInt32(), message: b.ReadString()})
	case C_REQUEST_TOPS:
		game.post(command{kind: cReqTops, c: c, eqSlot: b.ReadByte()})
	case C_TOGGLE_PK:
		game.post(command{kind: cTogglePK, c: c})
	case C_REQUEST_QUESTS:
		game.post(command{kind: cReqQuests, c: c})
	case C_SAVE_QUEST:
		game.post(command{kind: cSaveQuest, c: c, questDef: readQuestDef(b)})
	case C_QUEST_ACCEPT:
		game.post(command{kind: cQuestAccept, c: c, invSlot: b.ReadInt32()})
	case C_REQUEST_TRANSFORMS:
		game.post(command{kind: cReqTransforms, c: c})
	case C_SAVE_TRANSFORM:
		game.post(command{kind: cSaveTransform, c: c, transformDef: readTransformDef(b)})
	case C_TRANSFORM:
		game.post(command{kind: cTransform, c: c, invSlot: b.ReadInt32()})
	case C_REQUEST_SUMMONS:
		game.post(command{kind: cReqSummons, c: c})
	case C_SAVE_SUMMON:
		game.post(command{kind: cSaveSummon, c: c, summonDef: readSummonDef(b)})
	case C_SUMMON:
		game.post(command{kind: cSummon, c: c, invSlot: b.ReadInt32()})
	case C_REQUEST_RESOURCES:
		game.post(command{kind: cReqResources, c: c})
	case C_SAVE_RESOURCE:
		game.post(command{kind: cSaveResource, c: c, resourceDef: readResourceDef(b)})
	case C_REQUEST_CRAFTS:
		game.post(command{kind: cReqCrafts, c: c})
	case C_SAVE_CRAFT:
		game.post(command{kind: cSaveCraft, c: c, craftDef: readCraftDef(b)})
	case C_CRAFT:
		game.post(command{kind: cCraft, c: c, invSlot: b.ReadInt32()})
	case C_DOJUTSU:
		game.post(command{kind: cDojutsu, c: c, invSlot: b.ReadInt32()})
	case C_INTERACT:
		game.post(command{kind: cInteract, c: c})
	case C_BUY_ITEM:
		game.post(command{kind: cBuyItem, c: c, invSlot: b.ReadInt32()})
	case C_SELL_ITEM:
		game.post(command{kind: cSellItem, c: c, invSlot: b.ReadInt32()})
	case C_CLOSE_SHOP:
		game.post(command{kind: cCloseShop, c: c})
	case C_DEPOSIT_ITEM:
		game.post(command{kind: cDeposit, c: c, invSlot: b.ReadInt32(), amount: b.ReadInt32()})
	case C_WITHDRAW_ITEM:
		game.post(command{kind: cWithdraw, c: c, invSlot: b.ReadInt32(), amount: b.ReadInt32()})
	case C_CHANGE_BANK_SLOTS:
		game.post(command{kind: cChangeBankSlots, c: c, invSlot: b.ReadInt32(), amount: b.ReadInt32()})
	case C_CLOSE_BANK:
		game.post(command{kind: cCloseBank, c: c})
	case C_CHAT:
		game.post(command{kind: cChat, c: c, eqSlot: b.ReadByte(), message: b.ReadString()})
	case C_PARTY_INVITE:
		game.post(command{kind: cPartyInvite, c: c, invSlot: b.ReadInt32()})
	case C_PARTY_ACCEPT:
		game.post(command{kind: cPartyAccept, c: c})
	case C_PARTY_DECLINE:
		game.post(command{kind: cPartyDecline, c: c})
	case C_PARTY_LEAVE:
		game.post(command{kind: cPartyLeave, c: c})
	case C_TRADE_REQUEST:
		game.post(command{kind: cTradeRequest, c: c, invSlot: b.ReadInt32()})
	case C_TRADE_ACCEPT:
		game.post(command{kind: cTradeAccept, c: c})
	case C_TRADE_ADD:
		game.post(command{kind: cTradeAdd, c: c, invSlot: b.ReadInt32(), amount: b.ReadInt32()})
	case C_TRADE_REMOVE:
		game.post(command{kind: cTradeRemove, c: c, invSlot: b.ReadInt32()})
	case C_TRADE_CONFIRM:
		game.post(command{kind: cTradeConfirm, c: c})
	case C_TRADE_CANCEL:
		game.post(command{kind: cTradeCancel, c: c})
	case C_FRIEND:
		game.post(command{kind: cFriend, c: c, eqSlot: b.ReadByte(), name: b.ReadString()})
	case C_PRIVATE_MSG:
		game.post(command{kind: cPrivateMsg, c: c, name: b.ReadString(), message: b.ReadString()})
	case C_IGNORE:
		game.post(command{kind: cIgnore, c: c, eqSlot: b.ReadByte(), name: b.ReadString()})
	case C_HOTBAR_CHANGE:
		game.post(command{kind: cHotbarChange, c: c, invSlot: b.ReadInt32(), eqSlot: b.ReadByte(), amount: b.ReadInt32()})
	case C_HOTBAR_USE:
		game.post(command{kind: cHotbarUse, c: c, invSlot: b.ReadInt32()})
	case C_ORG:
		game.post(command{kind: cOrg, c: c, eqSlot: b.ReadByte(), name: b.ReadString()})
	case C_REQUEST_CLASSES:
		game.post(command{kind: cReqClasses, c: c})
	case C_SAVE_CLASS:
		game.post(command{kind: cSaveClass, c: c, classDef: readClassDef(b)})
	case C_REQUEST_CLANS:
		game.post(command{kind: cReqClans, c: c})
	case C_SAVE_CLAN:
		game.post(command{kind: cSaveClan, c: c, clanDef: readClanDef(b)})
	case C_DUEL:
		game.post(command{kind: cDuel, c: c, eqSlot: b.ReadByte(), invSlot: b.ReadInt32()})
	case C_REQUEST_DOJUTSUS:
		game.post(command{kind: cReqDojutsus, c: c})
	case C_SAVE_DOJUTSU:
		game.post(command{kind: cSaveDojutsu, c: c, dojutsuDef: readDojutsuDef(b)})
	case C_REQUEST_WEATHERS:
		game.post(command{kind: cReqWeathers, c: c})
	case C_SAVE_WEATHER:
		game.post(command{kind: cSaveWeather, c: c, weatherDef: readWeatherDef(b)})
	case C_TARGET:
		game.post(command{kind: cTarget, c: c, invSlot: b.ReadInt32()})
	case C_REQUEST_PASSIVES:
		game.post(command{kind: cReqPassives, c: c})
	case C_SAVE_PASSIVE:
		game.post(command{kind: cSavePassive, c: c, passiveDef: readPassiveDef(b)})
	case C_ALLOC_PASSIVE:
		game.post(command{kind: cAllocPassive, c: c, invSlot: b.ReadInt32(), amount: b.ReadInt32()})
	case C_RESET_PASSIVES:
		game.post(command{kind: cResetPassives, c: c})
	default:
		// id desconhecido: ignora
	}
	return true
}

// checkClientVersion valida a versão de protocolo enviada nos pacotes de entrada.
// Em divergência, avisa e pede p/ derrubar a conexão (retorna false).
func checkClientVersion(c *Client, ver int32) bool {
	if ver != ProtocolVersion {
		// escrita SÍNCRONA: a conexão é derrubada logo em seguida, então o alert
		// precisa sair antes de fechar (a fila assíncrona não daria tempo).
		_, _ = c.conn.Write(alertPacket("Versão do cliente incompatível. Atualize o jogo."))
		logf("conexão recusada %v: versão %d (servidor %d)", c.conn.RemoteAddr(), ver, ProtocolVersion)
		return false
	}
	return true
}
